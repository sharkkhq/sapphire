#!/usr/bin/env python3
"""Byte-identity sweep comparing OLD vs NEW sapphire binaries over a fixed corpus.

Compares exit codes, stdout/stderr, and all emitted artifacts (-o, --map, --list,
--defogger, --deps, expand, disasm outputs, check/advise outputs, negative diagnostics)
in parallel. Caches OLD outputs under .cache/identity_sweep/ keyed by
(old_bin_sha256, transitive_input_hashes, flags) so repeat runs only execute NEW.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CORPUS = ROOT / "tools" / "identity_corpus.json"
DEFAULT_CACHE = ROOT / ".cache" / "identity_sweep"

_INC_RE = re.compile(r'^\s*(?:include(?:\s+once)?|import)\s+"([^"]+)"', re.M)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


class DepHasher:
    """Memoized transitive input file hasher for cache keys."""

    def __init__(self, root: Path) -> None:
        self.root = root
        self._file_sha: Dict[Path, str] = {}
        self._file_incs: Dict[Path, List[str]] = {}

    def _get_sha_and_incs(self, p: Path) -> Tuple[str, List[str]]:
        rp = p.resolve()
        if rp not in self._file_sha:
            data = rp.read_bytes()
            self._file_sha[rp] = hashlib.sha256(data).hexdigest()
            try:
                text = data.decode("utf-8", errors="ignore")
                self._file_incs[rp] = _INC_RE.findall(text)
            except Exception:
                self._file_incs[rp] = []
        return self._file_sha[rp], self._file_incs[rp]

    def hash_tree(self, entry_file: Path, include_dirs: List[Path]) -> str:
        visited: Set[Path] = set()
        records: List[Tuple[str, str]] = []
        stack: List[Path] = [entry_file.resolve()]
        while stack:
            cur = stack.pop()
            if cur in visited or not cur.is_file():
                continue
            visited.add(cur)
            digest, incs = self._get_sha_and_incs(cur)
            try:
                rel = str(cur.relative_to(self.root))
            except ValueError:
                rel = str(cur)
            records.append((rel, digest))
            for inc in incs:
                candidates = [cur.parent / inc] + [d / inc for d in include_dirs]
                for cand in candidates:
                    if cand.is_file():
                        stack.append(cand.resolve())
                        break
        records.sort()
        h = hashlib.sha256()
        for rel, dig in records:
            h.update(rel.encode("utf-8"))
            h.update(b":")
            h.update(dig.encode("ascii"))
            h.update(b"\n")
        return h.hexdigest()


def _extract_include_dirs(root: Path, flags: List[str]) -> List[Path]:
    dirs: List[Path] = [root]
    i = 0
    while i < len(flags):
        if flags[i] == "-I" and i + 1 < len(flags):
            dirs.append((root / flags[i + 1]).resolve())
            i += 2
        elif flags[i].startswith("-I") and len(flags[i]) > 2:
            dirs.append((root / flags[i][2:]).resolve())
            i += 1
        else:
            i += 1
    return dirs


def _normalize_bytes(data: bytes, tmp_dir: Path) -> bytes:
    return data.replace(str(tmp_dir).encode("utf-8"), b"<TMP>")


def _run_entry(binary: Path, root: Path, entry: dict, tmp_dir: Path) -> dict:
    """Execute one corpus entry and return normalized (rc, stdout, stderr, artifacts)."""
    kind = entry["kind"]
    flags = list(entry.get("flags", []))
    inp = entry.get("input", "")
    expect_fail = bool(entry.get("expect_fail", False))

    artifacts_spec: Dict[str, Path] = {}
    cmd: List[str] = [str(binary)]

    if kind in ("build", "as"):
        cmd.append("build")
        cmd.extend(flags)
        out_bin = tmp_dir / "out.bin"
        artifacts_spec["out.bin"] = out_bin
        for extra in entry.get("artifacts", []):
            if extra == "map":
                p = tmp_dir / "out.map"
                cmd.extend(["--map", str(p)])
                artifacts_spec["out.map"] = p
            elif extra == "list":
                p = tmp_dir / "out.list"
                cmd.extend(["--list", str(p)])
                artifacts_spec["out.list"] = p
            elif extra == "defogger":
                p = tmp_dir / "out.defogger"
                cmd.extend(["--defogger", str(p)])
                artifacts_spec["out.defogger"] = p
            elif extra in ("deps", "depfile"):
                p = tmp_dir / "out.d"
                cmd.extend(["--deps", str(p)])
                artifacts_spec["out.d"] = p
        cmd.extend([inp, "-o", str(out_bin)])
        p = subprocess.run(cmd, cwd=root, capture_output=True)
    elif kind == "expand":
        cmd.append("expand")
        cmd.extend(flags)
        out_exp = tmp_dir / "out.asm"
        artifacts_spec["out.asm"] = out_exp
        cmd.extend([inp, "-o", str(out_exp)])
        p = subprocess.run(cmd, cwd=root, capture_output=True)
    elif kind == "check":
        cmd.append("check")
        cmd.extend(flags)
        cmd.append(inp)
        p = subprocess.run(cmd, cwd=root, capture_output=True)
    elif kind == "advise":
        cmd.append("advise")
        cmd.extend(flags)
        cmd.append(inp)
        p = subprocess.run(cmd, cwd=root, capture_output=True)
    elif kind in ("disasm", "dis"):
        # First assemble the input (using entry["build_flags"]) into tmp_dir/in.bin, then disasm it.
        # Assembling with `binary` tests build+disasm end-to-end; if `build` already matched, any diff is `disasm`.
        as_bin = tmp_dir / "dis_in.bin"
        build_flags = list(entry.get("build_flags", entry.get("as_flags", [])))
        as_cmd = [str(binary), "build"] + build_flags + [inp, "-o", str(as_bin)]
        p_as = subprocess.run(as_cmd, cwd=root, capture_output=True)
        if p_as.returncode != 0:
            return {
                "rc": p_as.returncode,
                "stdout_sha": hashlib.sha256(_normalize_bytes(p_as.stdout, tmp_dir)).hexdigest(),
                "stderr_sha": hashlib.sha256(_normalize_bytes(p_as.stderr, tmp_dir)).hexdigest(),
                "stderr_head": _normalize_bytes(p_as.stderr, tmp_dir).decode("utf-8", errors="replace")[:400],
                "artifacts": {},
                "stage_err": "build_failed",
            }
        dis_out = tmp_dir / "dis.asm"
        cmd = [str(binary), "disasm"] + flags + [str(as_bin), "-o", str(dis_out)]
        artifacts_spec["dis.asm"] = dis_out
        p = subprocess.run(cmd, cwd=root, capture_output=True)
    elif kind == "cli":
        cli_args = [a.replace("<TMP>", str(tmp_dir)) for a in entry.get("args", [])]
        cmd = [str(binary)] + cli_args
        for extra in entry.get("artifacts", []):
            artifacts_spec[extra] = tmp_dir / extra
        p = subprocess.run(cmd, cwd=root, capture_output=True)
    else:
        raise ValueError(f"Unknown corpus kind: {kind}")

    norm_stdout = _normalize_bytes(p.stdout, tmp_dir)
    norm_stderr = _normalize_bytes(p.stderr, tmp_dir)

    art_hashes: Dict[str, List[object]] = {}
    for name, path in artifacts_spec.items():
        if path.is_file():
            raw = _normalize_bytes(path.read_bytes(), tmp_dir)
            art_hashes[name] = [len(raw), hashlib.sha256(raw).hexdigest()]
        else:
            art_hashes[name] = [-1, ""]

    return {
        "rc": p.returncode,
        "expect_fail": expect_fail,
        "stdout_len": len(norm_stdout),
        "stdout_sha": hashlib.sha256(norm_stdout).hexdigest(),
        "stderr_len": len(norm_stderr),
        "stderr_sha": hashlib.sha256(norm_stderr).hexdigest(),
        "stderr_head": norm_stderr.decode("utf-8", errors="replace")[:400],
        "artifacts": art_hashes,
    }


def _cache_key(old_sha: str, input_sha: str, entry: dict) -> str:
    payload = json.dumps(
        {
            "v": 2,
            "old_sha": old_sha,
            "input_sha": input_sha,
            "id": entry["id"],
            "kind": entry["kind"],
            "input": entry.get("input", ""),
            "args": entry.get("args", []),
            "flags": entry.get("flags", []),
            "build_flags": entry.get("build_flags", entry.get("as_flags", [])),
            "artifacts": entry.get("artifacts", []),
            "expect_fail": bool(entry.get("expect_fail", False)),
        },
        sort_keys=True,
    ).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


def _compare_one(
    entry: dict,
    old_bin: Path,
    new_bin: Path,
    old_sha: str,
    input_sha: str,
    cache_dir: Path,
    use_cache: bool,
    tmp_base: Path,
) -> Tuple[str, bool, bool, str]:
    """Return (id, ok, cache_hit, message)."""
    eid = entry["id"]
    key = _cache_key(old_sha, input_sha, entry)
    cpath = cache_dir / f"{key}.json"
    cache_hit = False

    old_res: Optional[dict] = None
    if use_cache and cpath.is_file():
        try:
            old_res = json.loads(cpath.read_text(encoding="utf-8"))
            cache_hit = True
        except Exception:
            old_res = None

    if old_res is None:
        with tempfile.TemporaryDirectory(prefix="id_old_", dir=tmp_base) as td:
            old_res = _run_entry(old_bin, ROOT, entry, Path(td))
        if use_cache:
            cache_dir.mkdir(parents=True, exist_ok=True)
            tmp_c = cache_dir / f"{key}.{os.getpid()}.tmp"
            tmp_c.write_text(json.dumps(old_res, sort_keys=True), encoding="utf-8")
            tmp_c.replace(cpath)

    with tempfile.TemporaryDirectory(prefix="id_new_", dir=tmp_base) as td:
        new_res = _run_entry(new_bin, ROOT, entry, Path(td))

    expect_fail = bool(entry.get("expect_fail", False))
    diffs: List[str] = []

    if expect_fail:
        if old_res["rc"] == 0 or new_res["rc"] == 0:
            diffs.append(f"expected non-zero exit: old={old_res['rc']} new={new_res['rc']}")
    else:
        if old_res["rc"] != 0 or new_res["rc"] != 0:
            diffs.append(
                f"unexpected non-zero exit: old={old_res['rc']} new={new_res['rc']} "
                f"(new stderr={new_res.get('stderr_head', '')!r})"
            )

    if old_res["rc"] != new_res["rc"]:
        diffs.append(f"rc mismatch: old={old_res['rc']} new={new_res['rc']}")
    if old_res["stdout_sha"] != new_res["stdout_sha"]:
        diffs.append(f"stdout mismatch: old={old_res['stdout_len']}B new={new_res['stdout_len']}B")
    if old_res["stderr_sha"] != new_res["stderr_sha"]:
        diffs.append(
            f"stderr mismatch: old={old_res['stderr_len']}B new={new_res['stderr_len']}B "
            f"(old={old_res.get('stderr_head','')[:120]!r} vs new={new_res.get('stderr_head','')[:120]!r})"
        )

    all_arts = sorted(set(old_res["artifacts"].keys()) | set(new_res["artifacts"].keys()))
    for a in all_arts:
        ov = old_res["artifacts"].get(a)
        nv = new_res["artifacts"].get(a)
        if ov != nv:
            diffs.append(f"artifact {a} mismatch: old={ov} new={nv}")

    if diffs:
        return eid, False, cache_hit, f"FAIL {eid}: " + "; ".join(diffs)
    return eid, True, cache_hit, f"PASS {eid}"


def main() -> int:
    ap = argparse.ArgumentParser(description="Sapphire OLD vs NEW byte-identity sweep")
    ap.add_argument("--old", required=True, type=Path, help="Path to baseline OLD sapphire binary")
    ap.add_argument("--new", type=Path, default=ROOT / "sapphire", help="Path to candidate NEW sapphire binary")
    ap.add_argument("--corpus", type=Path, default=DEFAULT_CORPUS, help="Corpus JSON manifest")
    ap.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE, help="Cache directory for OLD outputs")
    ap.add_argument("--no-cache", action="store_true", help="Disable OLD output cache")
    ap.add_argument("--all", action="store_true", help="Run full corpus (default: fast representative sample)")
    ap.add_argument("--filter", type=str, default="", help="Substring filter on entry IDs")
    ap.add_argument("-j", "--jobs", type=int, default=min(os.cpu_count() or 4, 24))
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args()

    old_bin = args.old.resolve()
    new_bin = args.new.resolve()
    if not old_bin.is_file():
        print(f"ERROR: OLD binary not found: {old_bin}", file=sys.stderr)
        return 2
    if not new_bin.is_file():
        print(f"ERROR: NEW binary not found: {new_bin}", file=sys.stderr)
        return 2

    corpus = json.loads(args.corpus.read_text(encoding="utf-8"))
    if not args.all:
        entries = [e for e in corpus if e.get("sample", False)]
    else:
        entries = list(corpus)
    if args.filter:
        entries = [e for e in entries if args.filter in e["id"]]
    if not entries:
        print("ERROR: no corpus entries selected", file=sys.stderr)
        return 2

    t0 = time.monotonic()
    old_sha = sha256_file(old_bin)
    hasher = DepHasher(ROOT)
    input_shas: Dict[str, str] = {}
    for e in entries:
        inp = e.get("input", "")
        if inp:
            inc_dirs = _extract_include_dirs(ROOT, list(e.get("flags", [])) + list(e.get("build_flags", e.get("as_flags", []))))
            input_shas[e["id"]] = hasher.hash_tree(ROOT / inp, inc_dirs)
        else:
            input_shas[e["id"]] = ""

    tmp_base = Path("/tmp/opencode") if Path("/tmp/opencode").is_dir() else Path(tempfile.gettempdir())
    hits = 0
    passed = 0
    failures: List[str] = []

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as ex:
        futs = [
            ex.submit(
                _compare_one,
                e,
                old_bin,
                new_bin,
                old_sha,
                input_shas[e["id"]],
                args.cache_dir,
                not args.no_cache,
                tmp_base,
            )
            for e in entries
        ]
        for fut in concurrent.futures.as_completed(futs):
            eid, ok, hit, msg = fut.result()
            if hit:
                hits += 1
            if ok:
                passed += 1
                if args.verbose:
                    print(f"  {msg} ({'cached' if hit else 'fresh'})", flush=True)
            else:
                failures.append(msg)
                print(f"  {msg}", flush=True)

    dt = time.monotonic() - t0
    mode = "all" if args.all else "sample"
    print(
        f"identity_sweep ({mode}, jobs={args.jobs}): "
        f"{passed}/{len(entries)} identical, {len(failures)} diffs, "
        f"cache_hits={hits}/{len(entries)}, wall={dt:.2f}s",
        flush=True,
    )
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
