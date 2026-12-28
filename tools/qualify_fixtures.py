#!/usr/bin/env python3
"""Pin, stage and verify external qualification fixtures.

Staging is the only step that may use the network. Verification and
materialization read the local store only, so ``tools/qualify.py`` can run
them after it has isolated itself from the network.

Usage:
    python3 tools/qualify_fixtures.py stage [--store DIR] [--only ID ...]
    python3 tools/qualify_fixtures.py verify [--store DIR] [--json]
    python3 tools/qualify_fixtures.py digest --git-dir DIR --commit REV
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path
from typing import Dict, List, Optional

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "tools" / "qualify_fixtures.json"
DEFAULT_STORE = ROOT / ".cache" / "qualify" / "fixtures"
SCHEMA = 1


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_manifest(path: Path = MANIFEST) -> dict:
    data = json.loads(path.read_text())
    if data.get("schema") != SCHEMA:
        raise ValueError(f"{path}: unsupported fixture schema {data.get('schema')!r}")
    seen = set()
    for fx in data["fixtures"]:
        fid = fx["id"]
        if fid in seen or "/" in fid or fid.startswith("."):
            raise ValueError(f"{path}: bad or duplicate fixture id {fid!r}")
        seen.add(fid)
        if fx["kind"] == "git":
            for key in ("url", "commit", "tree", "content_sha256"):
                if not fx.get(key):
                    raise ValueError(f"{path}: git fixture {fid} lacks {key}")
        elif fx["kind"] == "file":
            if not fx.get("path"):
                raise ValueError(f"{path}: file fixture {fid} lacks path")
            if fx.get("required") and not fx.get("sha256"):
                raise ValueError(f"{path}: required fixture {fid} must be pinned")
        else:
            raise ValueError(f"{path}: fixture {fid} has unknown kind {fx['kind']!r}")
    return data


def _git(git_dir: Path, *args: str, binary: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", f"--git-dir={git_dir}", *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=not binary,
        check=False,
    )


def archive_digest(tar_bytes: bytes) -> str:
    """Digest of regular files and symlinks, independent of Git's SHA-1."""
    lines = []
    with tarfile.open(fileobj=io.BytesIO(tar_bytes)) as tar:
        for m in tar.getmembers():
            if m.isdir() or m.name == "pax_global_header":
                continue
            if m.issym():
                body = m.linkname.encode()
                kind = "l"
            elif m.isfile():
                body = tar.extractfile(m).read()
                kind = "x" if m.mode & 0o111 else "-"
            else:
                raise ValueError(f"unsupported archive member {m.name}")
            lines.append(f"{kind} {hashlib.sha256(body).hexdigest()} {m.name}\n")
    return hashlib.sha256("".join(sorted(lines, key=lambda s: s.split(" ", 2)[2])).encode()).hexdigest()


def git_archive(git_dir: Path, commit: str) -> bytes:
    p = _git(git_dir, "archive", "--format=tar", commit, binary=True)
    if p.returncode != 0:
        raise RuntimeError(p.stderr.decode(errors="replace").strip())
    return p.stdout


def _verify_git(fx: dict, store: Path) -> dict:
    git_dir = store / f"{fx['id']}.git"
    out = {"commit": fx["commit"], "tree": fx["tree"], "store": str(git_dir)}
    if not git_dir.is_dir():
        return {**out, "status": "missing", "detail": "not staged"}
    p = _git(git_dir, "rev-parse", "--verify", f"{fx['commit']}^{{commit}}")
    if p.returncode != 0 or p.stdout.strip() != fx["commit"]:
        return {**out, "status": "mismatch", "detail": "pinned commit absent from store"}
    p = _git(git_dir, "rev-parse", f"{fx['commit']}^{{tree}}")
    if p.stdout.strip() != fx["tree"]:
        return {**out, "status": "mismatch", "detail": f"tree {p.stdout.strip()} != pinned {fx['tree']}"}
    p = _git(git_dir, "fsck", "--full", "--strict", "--no-dangling", "--no-progress")
    if p.returncode != 0:
        return {**out, "status": "mismatch", "detail": "git fsck failed: " + p.stderr.strip()[-400:]}
    digest = archive_digest(git_archive(git_dir, fx["commit"]))
    out["content_sha256"] = digest
    if digest != fx["content_sha256"]:
        return {**out, "status": "mismatch", "detail": f"content {digest} != pinned {fx['content_sha256']}"}
    return {**out, "status": "ok"}


def _verify_file(fx: dict, store: Path) -> dict:
    staged = store / fx["id"] / Path(fx["path"]).name
    host = Path(fx["path"])
    pin = fx.get("sha256")
    out = {"path": fx["path"], "pinned_sha256": pin, "store": str(staged)}
    host_sha = sha256_file(host) if host.is_file() else None
    out["host_sha256"] = host_sha
    if not staged.is_file():
        return {**out, "status": "missing", "detail": f"{host} absent on host" if host_sha is None else "not staged"}
    staged_sha = sha256_file(staged)
    out["staged_sha256"] = staged_sha
    if pin and staged_sha != pin:
        return {**out, "status": "mismatch", "detail": "staged copy does not match pin"}
    # Suites read the host path directly; the staged copy proves it is unchanged.
    if host_sha is None:
        return {**out, "status": "missing", "detail": f"{host} absent on host"}
    if host_sha != staged_sha:
        return {**out, "status": "mismatch", "detail": f"{host} changed after staging"}
    if not pin:
        return {**out, "status": "unpinned", "detail": "no pin in manifest; evidence is host-specific"}
    return {**out, "status": "ok"}


def verify(manifest: dict, store: Path) -> List[dict]:
    """Verify the local store without network access."""
    lock_path = store / "lock.json"
    lock = json.loads(lock_path.read_text()) if lock_path.is_file() else {}
    results = []
    for fx in manifest["fixtures"]:
        fn = _verify_git if fx["kind"] == "git" else _verify_file
        try:
            r = fn(fx, store)
        except Exception as e:  # noqa: BLE001 - every failure is a verdict
            r = {"status": "mismatch", "detail": f"{type(e).__name__}: {e}"}
        r.update(
            id=fx["id"],
            kind=fx["kind"],
            required=bool(fx.get("required")),
            suites=fx.get("suites", []),
            staged_at=lock.get(fx["id"], {}).get("staged_at"),
        )
        results.append(r)
    return results


def stage(manifest: dict, store: Path, only: Optional[List[str]] = None) -> List[dict]:
    """Fetch and copy fixtures into the store. This may use the network."""
    import time

    store.mkdir(parents=True, exist_ok=True)
    lock_path = store / "lock.json"
    lock: Dict[str, dict] = json.loads(lock_path.read_text()) if lock_path.is_file() else {}
    for fx in manifest["fixtures"]:
        if only and fx["id"] not in only:
            continue
        if fx["kind"] == "git":
            git_dir = store / f"{fx['id']}.git"
            if not git_dir.is_dir():
                subprocess.run(["git", "init", "--quiet", "--bare", str(git_dir)], check=True)
            if _git(git_dir, "cat-file", "-e", f"{fx['commit']}^{{commit}}").returncode != 0:
                subprocess.run(
                    ["git", f"--git-dir={git_dir}", "fetch", "--quiet", "--depth=1", fx["url"], fx["commit"]],
                    check=True,
                )
        else:
            src = Path(fx["path"])
            dst = store / fx["id"] / src.name
            if src.is_file():
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, dst)
            elif dst.exists():
                dst.unlink()
        lock[fx["id"]] = {"staged_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    lock_path.write_text(json.dumps(lock, indent=2, sort_keys=True) + "\n")
    return verify(manifest, store)


def materialize(fx: dict, store: Path, dest: Path) -> Path:
    """Extract a verified git fixture into dest."""
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    data = git_archive(store / f"{fx['id']}.git", fx["commit"])
    if archive_digest(data) != fx["content_sha256"]:
        raise RuntimeError(f"{fx['id']}: content changed after verification")
    with tarfile.open(fileobj=io.BytesIO(data)) as tar:
        for m in tar.getmembers():
            if m.name.startswith("/") or ".." in Path(m.name).parts:
                raise RuntimeError(f"{fx['id']}: unsafe archive member {m.name}")
        tar.extractall(dest)
    return dest


def blocking(results: List[dict]) -> List[dict]:
    return [r for r in results if r["required"] and r["status"] != "ok"]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("stage", "verify"):
        p = sub.add_parser(name)
        p.add_argument("--store", type=Path, default=DEFAULT_STORE)
        p.add_argument("--manifest", type=Path, default=MANIFEST)
        p.add_argument("--json", action="store_true")
        if name == "stage":
            p.add_argument("--only", action="append")
    p = sub.add_parser("digest", help="Print the content_sha256 pin for a commit")
    p.add_argument("--git-dir", type=Path, required=True)
    p.add_argument("--commit", required=True)
    args = ap.parse_args()

    if args.cmd == "digest":
        print(archive_digest(git_archive(args.git_dir, args.commit)))
        return 0
    manifest = load_manifest(args.manifest)
    store = args.store.resolve()
    results = stage(manifest, store, args.only) if args.cmd == "stage" else verify(manifest, store)
    if args.json:
        print(json.dumps(results, indent=2))
    else:
        for r in results:
            tag = "required" if r["required"] else "optional"
            print(f"  {r['status']:9s} {tag:8s} {r['id']:28s} {r.get('detail', '')}")
    bad = blocking(results)
    if bad:
        print(f"error: {len(bad)} required fixture(s) unavailable: {', '.join(r['id'] for r in bad)}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
