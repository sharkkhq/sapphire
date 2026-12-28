#!/usr/bin/env python3
"""Dual-forge release publisher for GitHub Actions and Gitea Actions.

Zero third-party dependencies (Python 3 stdlib only). Automatically detects
whether it is running on GitHub (`https://github.com`) or a Gitea/Forgejo
instance (e.g. `https://git.thesparkcloud.net`), creates or updates the release
for `--tag`, and idempotently uploads all release artifacts.
"""

from __future__ import annotations

import argparse
import json
import mimetypes
import os
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def git_release_notes(tag: str) -> str:
    try:
        prev = subprocess.check_output(
            ["git", "describe", "--tags", "--abbrev=0", f"{tag}^"],
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        rev_range = f"{prev}..{tag}"
    except Exception:
        rev_range = "-n 30"

    cmd = ["git", "log", "--no-merges", "--pretty=format:- %s (%h)"]
    if rev_range.startswith("-n"):
        cmd.extend(["-n", "30", "HEAD"])
    else:
        cmd.append(rev_range)
    try:
        changes = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, text=True).strip()
    except Exception:
        changes = ""

    header = (
        f"## Sapphire {tag}\n\n"
        "Multi-ABI release bundles (`linux-x86_64`, `linux-aarch64`, `darwin-arm64`, "
        "`ruby-x86_64`, `ruby-aarch64`) and native Defogger (`windows-x86_64.zip`) "
        "with `SHA256SUMS`. The Windows ZIP also contains the executable checksum.\n"
    )
    if changes:
        return f"{header}\n### Changes\n{changes}\n"
    return header


class ForgeClient:
    def __init__(self, server_url: str, repo: str, token: str, is_github: bool) -> None:
        self.server_url = server_url.rstrip("/")
        self.repo = repo
        self.token = token
        self.is_github = is_github
        if is_github:
            self.api_base = os.environ.get("GITHUB_API_URL", "https://api.github.com").rstrip("/")
            self.auth_header = f"Bearer {token}"
        else:
            self.api_base = f"{self.server_url}/api/v1"
            self.auth_header = f"token {token}"

    def _req(
        self,
        method: str,
        url: str,
        data: bytes | None = None,
        content_type: str = "application/json",
    ) -> tuple[int, dict | list | None]:
        headers = {
            "Authorization": self.auth_header,
            "Accept": "application/json",
            "User-Agent": "sapphire-release-publisher/1.0",
        }
        if data is not None:
            headers["Content-Type"] = content_type
        if self.is_github:
            headers["X-GitHub-Api-Version"] = "2022-11-28"
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                raw = resp.read()
                if not raw:
                    return resp.status, None
                return resp.status, json.loads(raw.decode("utf-8"))
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", errors="replace")
            if e.code == 404:
                return 404, None
            raise RuntimeError(f"{method} {url} failed ({e.code}): {body}") from e

    def get_release_by_tag(self, tag: str) -> dict | None:
        qtag = urllib.parse.quote(tag, safe="")
        url = f"{self.api_base}/repos/{self.repo}/releases/tags/{qtag}"
        status, data = self._req("GET", url)
        if status == 404 or not isinstance(data, dict):
            return None
        return data

    def ensure_release(self, tag: str, title: str, body: str, prerelease: bool) -> dict:
        existing = self.get_release_by_tag(tag)
        payload = {
            "tag_name": tag,
            "name": title,
            "body": body,
            "draft": False,
            "prerelease": prerelease,
        }
        encoded = json.dumps(payload).encode("utf-8")
        if existing is not None:
            rel_id = existing["id"]
            url = f"{self.api_base}/repos/{self.repo}/releases/{rel_id}"
            _, updated = self._req("PATCH", url, data=encoded)
            assert isinstance(updated, dict)
            print(f"Updated existing release id={rel_id} for tag {tag}")
            return updated

        url = f"{self.api_base}/repos/{self.repo}/releases"
        _, created = self._req("POST", url, data=encoded)
        assert isinstance(created, dict)
        print(f"Created release id={created['id']} for tag {tag}")
        return created

    def delete_existing_asset(self, release: dict, asset_name: str) -> None:
        rel_id = release["id"]
        assets = release.get("assets") or []
        for a in assets:
            if a.get("name") == asset_name:
                aid = a["id"]
                if self.is_github:
                    url = f"{self.api_base}/repos/{self.repo}/releases/assets/{aid}"
                else:
                    url = f"{self.api_base}/repos/{self.repo}/releases/{rel_id}/assets/{aid}"
                self._req("DELETE", url)
                print(f"  Removed stale asset {asset_name} (id={aid})")

    def upload_asset(self, release: dict, path: Path) -> None:
        name = path.name
        self.delete_existing_asset(release, name)
        raw = path.read_bytes()
        ctype = mimetypes.guess_type(name)[0] or "application/octet-stream"
        qname = urllib.parse.quote(name, safe="")
        if self.is_github:
            upload_base = release["upload_url"].split("{", 1)[0]
            url = f"{upload_base}?name={qname}"
            self._req("POST", url, data=raw, content_type=ctype)
        else:
            rel_id = release["id"]
            url = f"{self.api_base}/repos/{self.repo}/releases/{rel_id}/assets?name={qname}"
            # Gitea expects multipart/form-data field `attachment`
            boundary = "----SapphireReleaseUploadBoundary7MA4YWxkTrZu0gW"
            mp = (
                f"--{boundary}\r\n"
                f'Content-Disposition: form-data; name="attachment"; filename="{name}"\r\n'
                f"Content-Type: {ctype}\r\n\r\n"
            ).encode("utf-8") + raw + f"\r\n--{boundary}--\r\n".encode("utf-8")
            self._req("POST", url, data=mp, content_type=f"multipart/form-data; boundary={boundary}")
        print(f"  Uploaded {name} ({len(raw)} bytes)")


def main() -> int:
    ap = argparse.ArgumentParser(description="Publish release assets to GitHub or Gitea")
    ap.add_argument("--tag", required=True, help="Release tag (e.g. v0.1.0)")
    ap.add_argument("--title", default="", help="Release title (defaults to Sapphire <tag>)")
    ap.add_argument("--notes-file", default="", help="Optional markdown file for release notes")
    ap.add_argument("--prerelease", action="store_true", help="Mark release as prerelease")
    ap.add_argument("--server-url", default=os.environ.get("GITHUB_SERVER_URL", "https://github.com"))
    ap.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    ap.add_argument("--token", default=os.environ.get("RELEASE_TOKEN") or os.environ.get("GITHUB_TOKEN", ""))
    ap.add_argument("--dry-run", action="store_true", help="Print plan without making API calls")
    ap.add_argument("assets", nargs="+", help="Artifact files to upload")
    args = ap.parse_args()

    asset_paths = [Path(a) for a in args.assets]
    for p in asset_paths:
        if not p.is_file():
            print(f"error: asset not found: {p}", file=sys.stderr)
            return 2

    if args.tag == 'v2.0.0':
        from release_gate import validate_assets
        try:
            validate_assets(args.tag, asset_paths)
        except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError) as error:
            print(f"error: release gate failed: {error}", file=sys.stderr)
            return 2

    is_github = urllib.parse.urlparse(args.server_url).hostname in ("github.com", "api.github.com")
    prerelease = args.prerelease or ("-" in args.tag)
    title = args.title or f"Sapphire {args.tag}"
    body = Path(args.notes_file).read_text(encoding="utf-8") if args.notes_file else git_release_notes(args.tag)

    if args.dry_run:
        forge = "github" if is_github else "gitea"
        print(f"[dry-run] forge={forge} server={args.server_url} repo={args.repo} tag={args.tag} prerelease={prerelease}")
        for p in asset_paths:
            print(f"  asset: {p} ({p.stat().st_size} bytes)")
        return 0

    if not args.repo:
        print("error: --repo or GITHUB_REPOSITORY is required", file=sys.stderr)
        return 2
    if not args.token:
        print("error: --token or GITHUB_TOKEN/RELEASE_TOKEN is required", file=sys.stderr)
        return 2

    client = ForgeClient(args.server_url, args.repo, args.token, is_github)
    rel = client.ensure_release(args.tag, title, body, prerelease)
    for p in asset_paths:
        client.upload_asset(rel, p)
    print(f"Published {len(asset_paths)} asset(s) to {args.server_url}/{args.repo} ({args.tag})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
