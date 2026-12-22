#!/usr/bin/env python3
"""Keep co-located Hydro sources and generated std/*.asm modules in sync.

Every ``std/**/*.hydro`` file is compiled reproducibly with ``./hydro`` into
its sibling ``std/**/*.asm``.  Metadata in ``// @hydro-input`` records the
canonical source path and exact BLAKE3-256 digest.

Usage:
  python3 tools/sync_hydro_std.py --check   # fast freshness gate (no writes)
  python3 tools/sync_hydro_std.py --sync    # recompile stale/missing outputs

Zero third-party Python dependencies.  A pure-Python BLAKE3 implementation is
included; if the host provides ``libblake3`` it is used as an optional fast
path (same digest, verified against the pure-Python reference).
"""

from __future__ import annotations

import ctypes
import os
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

ROOT = Path(__file__).resolve().parent.parent
STD = ROOT / "std"
HYDRO_SUFFIX = ".hydro"
ASM_SUFFIX = ".asm"

# ---------------------------------------------------------------------------
# Pure-Python BLAKE3 (standard single-threaded spec: 1024-byte chunks, CV
# stack parent chaining, 7 rounds, IV / MSG_PERM schedule)
# ---------------------------------------------------------------------------

_IV = (
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
)
_MSG_PERM = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
_CHUNK_START = 1
_CHUNK_END = 2
_PARENT = 4
_ROOT = 8
_M32 = 0xFFFFFFFF


def _rotr32(x: int, n: int) -> int:
    return ((x >> n) | (x << (32 - n))) & _M32


def _compress(cv: Sequence[int], block_words: Sequence[int], counter: int,
              block_len: int, flags: int) -> List[int]:
    s = list(cv) + list(_IV[:4]) + [
        counter & _M32, (counter >> 32) & _M32, block_len, flags,
    ]
    m = list(block_words)
    for r in range(7):
        # Column step.
        s[0] = (s[0] + s[4] + m[0]) & _M32
        s[12] = _rotr32(s[12] ^ s[0], 16)
        s[8] = (s[8] + s[12]) & _M32
        s[4] = _rotr32(s[4] ^ s[8], 12)
        s[0] = (s[0] + s[4] + m[1]) & _M32
        s[12] = _rotr32(s[12] ^ s[0], 8)
        s[8] = (s[8] + s[12]) & _M32
        s[4] = _rotr32(s[4] ^ s[8], 7)

        s[1] = (s[1] + s[5] + m[2]) & _M32
        s[13] = _rotr32(s[13] ^ s[1], 16)
        s[9] = (s[9] + s[13]) & _M32
        s[5] = _rotr32(s[5] ^ s[9], 12)
        s[1] = (s[1] + s[5] + m[3]) & _M32
        s[13] = _rotr32(s[13] ^ s[1], 8)
        s[9] = (s[9] + s[13]) & _M32
        s[5] = _rotr32(s[5] ^ s[9], 7)

        s[2] = (s[2] + s[6] + m[4]) & _M32
        s[14] = _rotr32(s[14] ^ s[2], 16)
        s[10] = (s[10] + s[14]) & _M32
        s[6] = _rotr32(s[6] ^ s[10], 12)
        s[2] = (s[2] + s[6] + m[5]) & _M32
        s[14] = _rotr32(s[14] ^ s[2], 8)
        s[10] = (s[10] + s[14]) & _M32
        s[6] = _rotr32(s[6] ^ s[10], 7)

        s[3] = (s[3] + s[7] + m[6]) & _M32
        s[15] = _rotr32(s[15] ^ s[3], 16)
        s[11] = (s[11] + s[15]) & _M32
        s[7] = _rotr32(s[7] ^ s[11], 12)
        s[3] = (s[3] + s[7] + m[7]) & _M32
        s[15] = _rotr32(s[15] ^ s[3], 8)
        s[11] = (s[11] + s[15]) & _M32
        s[7] = _rotr32(s[7] ^ s[11], 7)

        # Diagonal step.
        s[0] = (s[0] + s[5] + m[8]) & _M32
        s[15] = _rotr32(s[15] ^ s[0], 16)
        s[10] = (s[10] + s[15]) & _M32
        s[5] = _rotr32(s[5] ^ s[10], 12)
        s[0] = (s[0] + s[5] + m[9]) & _M32
        s[15] = _rotr32(s[15] ^ s[0], 8)
        s[10] = (s[10] + s[15]) & _M32
        s[5] = _rotr32(s[5] ^ s[10], 7)

        s[1] = (s[1] + s[6] + m[10]) & _M32
        s[12] = _rotr32(s[12] ^ s[1], 16)
        s[11] = (s[11] + s[12]) & _M32
        s[6] = _rotr32(s[6] ^ s[11], 12)
        s[1] = (s[1] + s[6] + m[11]) & _M32
        s[12] = _rotr32(s[12] ^ s[1], 8)
        s[11] = (s[11] + s[12]) & _M32
        s[6] = _rotr32(s[6] ^ s[11], 7)

        s[2] = (s[2] + s[7] + m[12]) & _M32
        s[13] = _rotr32(s[13] ^ s[2], 16)
        s[8] = (s[8] + s[13]) & _M32
        s[7] = _rotr32(s[7] ^ s[8], 12)
        s[2] = (s[2] + s[7] + m[13]) & _M32
        s[13] = _rotr32(s[13] ^ s[2], 8)
        s[8] = (s[8] + s[13]) & _M32
        s[7] = _rotr32(s[7] ^ s[8], 7)

        s[3] = (s[3] + s[4] + m[14]) & _M32
        s[14] = _rotr32(s[14] ^ s[3], 16)
        s[9] = (s[9] + s[14]) & _M32
        s[4] = _rotr32(s[4] ^ s[9], 12)
        s[3] = (s[3] + s[4] + m[15]) & _M32
        s[14] = _rotr32(s[14] ^ s[3], 8)
        s[9] = (s[9] + s[14]) & _M32
        s[4] = _rotr32(s[4] ^ s[9], 7)

        if r < 6:
            m = [m[i] for i in _MSG_PERM]
    for i in range(8):
        s[i] ^= s[i + 8]
        s[i + 8] ^= cv[i]
    return s


def _words(data: bytes) -> List[int]:
    return list(struct.unpack("<16I", data.ljust(64, b"\x00")))


def _chunk_output(chunk: bytes, counter: int) -> Tuple[List[int], List[int], int, int, int]:
    """Return (cv, last_block_words, counter, block_len, flags) for a chunk."""
    n = len(chunk)
    n_blocks = max(1, (n + 63) // 64)
    cv = list(_IV)
    for b in range(n_blocks - 1):
        off = b * 64
        blk = chunk[off:off + 64]
        flags = _CHUNK_START if b == 0 else 0
        cv = _compress(cv, _words(blk), counter, len(blk), flags)[:8]
    last_off = (n_blocks - 1) * 64
    last = chunk[last_off:n]
    flags = _CHUNK_END | (_CHUNK_START if n_blocks == 1 else 0)
    return cv, _words(last), counter, len(last), flags


def _output_cv(out: Tuple[List[int], List[int], int, int, int]) -> List[int]:
    cv, words, counter, block_len, flags = out
    return _compress(cv, words, counter, block_len, flags)[:8]


def _parent_output(left: Sequence[int], right: Sequence[int]) -> Tuple[List[int], List[int], int, int, int]:
    return list(_IV), list(left) + list(right), 0, 64, _PARENT


def _blake3_pure(data: bytes) -> bytes:
    n = len(data)
    if n <= 1024:
        cv, words, counter, block_len, flags = _chunk_output(data, 0)
        root = _compress(cv, words, counter, block_len, flags | _ROOT)[:8]
        return struct.pack("<8I", *root)

    n_chunks = (n + 1023) // 1024
    cv_stack: List[List[int]] = []
    for i in range(n_chunks - 1):
        chunk = data[i * 1024:(i + 1) * 1024]
        cv = _output_cv(_chunk_output(chunk, i))
        total = i + 1
        while (total & 1) == 0:
            cv = _output_cv(_parent_output(cv_stack.pop(), cv))
            total >>= 1
        cv_stack.append(cv)

    last_chunk = data[(n_chunks - 1) * 1024:]
    out = _chunk_output(last_chunk, n_chunks - 1)
    for left in reversed(cv_stack):
        out = _parent_output(left, _output_cv(out))
    cv, words, counter, block_len, flags = out
    root = _compress(cv, words, counter, block_len, flags | _ROOT)[:8]
    return struct.pack("<8I", *root)


# Optional native fast path (libblake3 from the host OS).  The pure-Python
# implementation above remains the fallback and the canonical reference.
_LIBBLAKE3 = None
for _libname in ("libblake3.so.0", "libblake3.so", "libblake3.dylib"):
    try:
        _cand = ctypes.CDLL(_libname)
        _cand.blake3_hasher_init.argtypes = [ctypes.c_void_p]
        _cand.blake3_hasher_update.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t]
        _cand.blake3_hasher_finalize.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t]
        _LIBBLAKE3 = _cand
        break
    except Exception:
        _LIBBLAKE3 = None


class _Blake3Hasher(ctypes.Structure):
    _fields_ = [("_buf", ctypes.c_uint64 * 256)]


def blake3(data: bytes) -> bytes:
    if _LIBBLAKE3 is None:
        return _blake3_pure(data)
    hasher = _Blake3Hasher()
    _LIBBLAKE3.blake3_hasher_init(ctypes.byref(hasher))
    if data:
        buf = ctypes.create_string_buffer(data, len(data))
        _LIBBLAKE3.blake3_hasher_update(ctypes.byref(hasher), buf, len(data))
    out = ctypes.create_string_buffer(32)
    _LIBBLAKE3.blake3_hasher_finalize(ctypes.byref(hasher), out, 32)
    return out.raw


def blake3_hex(data: bytes) -> str:
    return blake3(data).hex()


# ---------------------------------------------------------------------------
# Metadata parsing & discovery
# ---------------------------------------------------------------------------

_HEX_CHARS = frozenset(b"0123456789abcdefABCDEF")
_RE_IMPORT = re.compile(r'^[ \t]*import[ \t]+"([^"]+)"')


def rel_posix(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


_RE_HYDRO_TOOL = re.compile(rb"^[ \t]*// @hydro-tool ", re.M)
_RE_TOOL_VERSION = re.compile(rb"^[ \t]*// @hydro-tool ver=([^ ]+)", re.M)


def have_hydro_tool(data: bytes) -> bool:
    return _RE_HYDRO_TOOL.search(data) is not None


def parse_hydro_inputs(data: bytes) -> List[Tuple[str, str, str, str]]:
    out: List[Tuple[str, str, str, str]] = []
    needle = b"@hydro-input "
    pos = 0
    while True:
        idx = data.find(needle, pos)
        if idx < 0:
            break
        line_start = data.rfind(b"\n", 0, idx) + 1
        line_end = data.find(b"\n", idx)
        if line_end < 0:
            line_end = len(data)
        pos = line_end + 1
        line = data[line_start:line_end].lstrip()
        if not line.startswith(b"//"):
            continue
        fields = line.split()
        if len(fields) < 6 or fields[1] != b"@hydro-input":
            continue
        kv = {}
        for tok in fields[2:]:
            if b"=" in tok:
                key, val = tok.split(b"=", 1)
                kv[key] = val
        kind = kv.get(b"kind")
        path = kv.get(b"path")
        ver = kv.get(b"ver")
        digest = kv.get(b"blake3")
        if kind is None or path is None or ver is None or digest is None:
            continue
        if len(digest) != 64 or not all(c in _HEX_CHARS for c in digest):
            continue
        out.append((
            kind.decode("ascii", "ignore"),
            path.decode("ascii", "ignore"),
            ver.decode("ascii", "ignore"),
            digest.decode("ascii", "ignore").lower(),
        ))
    return out


def discover_hydro() -> List[Path]:
    return sorted(STD.rglob("*" + HYDRO_SUFFIX))


def discover_asm() -> List[Path]:
    return sorted(STD.rglob("*" + ASM_SUFFIX))


def parse_imports(path: Path) -> List[str]:
    out: List[str] = []
    try:
        lines = path.read_text("utf-8").splitlines()
    except Exception:
        return out
    for line in lines:
        stripped = line.lstrip()
        if stripped.startswith("//"):
            continue
        m = _RE_IMPORT.match(line)
        if m:
            out.append(m.group(1))
    return out


def _normalize_rel(base_dir: str, target: str) -> str:
    parts = []
    if target.startswith("/"):
        return target
    combined = (base_dir + "/" + target) if base_dir else target
    for part in combined.split("/"):
        if part == "" or part == ".":
            continue
        if part == "..":
            if parts:
                parts.pop()
            continue
        parts.append(part)
    return "/".join(parts)


def resolve_import(src_rel: str, target: str, known: set) -> Optional[str]:
    """Resolve a Hydro import target to a known std-relative path."""
    candidates: List[str] = []
    if target.startswith("."):
        candidates.append(_normalize_rel(os.path.dirname(src_rel), target))
    if not target.startswith("/"):
        candidates.append(_normalize_rel("", target))
    if not target.startswith("."):
        candidates.append(_normalize_rel(os.path.dirname(src_rel), target))
    for cand in candidates:
        if cand in known:
            return cand
    return None


def topo_order(hydro_files: Sequence[Path]) -> List[Path]:
    """Topological compile order from .hydro/.asm import edges (Kahn)."""
    by_rel = {rel_posix(p): p for p in hydro_files}
    src_set = set(by_rel)
    dst_to_src: Dict[str, str] = {
        rel[:-len(HYDRO_SUFFIX)] + ASM_SUFFIX: rel for rel in src_set
    }
    known = src_set | set(dst_to_src)

    deps: Dict[str, set] = {rel: set() for rel in src_set}
    for rel, p in by_rel.items():
        for imp in parse_imports(p):
            resolved = resolve_import(rel, imp, known)
            if resolved is None:
                continue
            dep_rel = resolved if resolved in src_set else dst_to_src[resolved]
            if dep_rel != rel:
                deps[rel].add(dep_rel)

    dependents: Dict[str, List[str]] = {rel: [] for rel in src_set}
    indegree: Dict[str, int] = {rel: len(deps[rel]) for rel in src_set}
    for rel, ds in deps.items():
        for d in ds:
            dependents[d].append(rel)

    ready = sorted(rel for rel, deg in indegree.items() if deg == 0)
    order: List[str] = []
    while ready:
        rel = ready.pop(0)
        order.append(rel)
        for nxt in dependents[rel]:
            indegree[nxt] -= 1
            if indegree[nxt] == 0:
                ready.append(nxt)
                ready.sort()
    if len(order) != len(src_set):
        cycle_nodes = sorted(rel for rel, deg in indegree.items() if deg > 0)
        raise RuntimeError("import cycle detected among: " + ", ".join(cycle_nodes))
    return [by_rel[rel] for rel in order]


def extract_hydro_entry(inputs: Iterable[Tuple[str, str, str, str]],
                        path: str) -> Optional[Tuple[str, str, str, str]]:
    for entry in inputs:
        if entry[0] == "hydro" and entry[1] == path:
            return entry
    return None


def non_comment_lines(data: bytes) -> List[bytes]:
    return [ln for ln in data.splitlines() if not ln.lstrip().startswith(b"//")]


def check_freshness() -> List[str]:
    errors: List[str] = []
    hydro_files = discover_hydro()
    asm_files = discover_asm()

    # 1. Every std/**/*.hydro has a sibling .asm.
    for hp in hydro_files:
        ap = hp.with_suffix(ASM_SUFFIX)
        if not ap.is_file():
            errors.append(f"missing asm for {rel_posix(hp)} (expected {rel_posix(ap)})")

    # 2. Every std/**/*.asm with // @hydro-tool has a sibling .hydro.
    asm_data_cache: Dict[str, bytes] = {}
    for ap in asm_files:
        data = ap.read_bytes()
        if not have_hydro_tool(data):
            continue
        rel_asm = rel_posix(ap)
        asm_data_cache[rel_asm] = data
        hp = ap.with_suffix(HYDRO_SUFFIX)
        if not hp.is_file():
            errors.append(f"orphan hydro-tool asm {rel_asm} has no sibling {rel_posix(hp)}")

    # 3. Old out-of-tree Hydro source directories must stay empty of .hydro.
    for stale_dir in (ROOT / "tools" / "formats", ROOT / "tools" / "bifrost"):
        if stale_dir.is_dir():
            for extra in sorted(stale_dir.rglob("*" + HYDRO_SUFFIX)):
                errors.append(f"non-colocated hydro source: {rel_posix(extra)}")

    # 4. Verify sibling @hydro-input path and ALL recorded @hydro-input BLAKE3 digests (primary + transitive imports).
    digest_cache: Dict[str, Optional[str]] = {}

    def cached_digest(rel_path: str) -> Optional[str]:
        if rel_path not in digest_cache:
            target = ROOT / rel_path
            if not target.is_file():
                digest_cache[rel_path] = None
            else:
                raw = asm_data_cache.get(rel_path)
                if raw is None:
                    raw = target.read_bytes()
                digest_cache[rel_path] = blake3_hex(raw)
        return digest_cache[rel_path]

    for hp in hydro_files:
        rel_h = rel_posix(hp)
        ap = hp.with_suffix(ASM_SUFFIX)
        if not ap.is_file():
            continue
        rel_a = rel_posix(ap)
        data = asm_data_cache.get(rel_a)
        if data is None:
            data = ap.read_bytes()
        if not have_hydro_tool(data):
            errors.append(f"stale {rel_a}: missing // @hydro-tool provenance (source {rel_h})")
            continue
        inputs = parse_hydro_inputs(data)
        entry = extract_hydro_entry(inputs, rel_h)
        if entry is None:
            recorded = [e[1] for e in inputs if e[0] == "hydro"]
            errors.append(
                f"stale {rel_a}: @hydro-input path mismatch (expected {rel_h}, recorded {', '.join(recorded) or '<none>'})"
            )
            continue
        for kind, dep_path, _ver, rec_hex in inputs:
            cur_hex = cached_digest(dep_path)
            if cur_hex is None:
                errors.append(f"stale {rel_a}: missing @hydro-input {kind} dependency {dep_path}")
            elif cur_hex != rec_hex:
                errors.append(
                    f"stale {rel_a}: {dep_path} blake3 mismatch (recorded {rec_hex}, current {cur_hex})"
                )

    return errors


def compile_and_sync() -> int:
    hydro_bin = os.environ.get("HYDRO", str(ROOT / "hydro"))
    sapphire_bin = os.environ.get("SAPPHIRE", str(ROOT / "sapphire"))
    if not Path(hydro_bin).exists():
        print(f"error: hydro compiler not found at {hydro_bin} (run: make hydro)", file=sys.stderr)
        return 1

    hydro_files = discover_hydro()
    try:
        ordered = topo_order(hydro_files)
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    changed: List[str] = []
    with tempfile.TemporaryDirectory(prefix="sync_hydro_std.") as td:
        for idx, hp in enumerate(ordered):
            rel_h = rel_posix(hp)
            ap = hp.with_suffix(ASM_SUFFIX)
            rel_a = rel_posix(ap)
            tmp_out = Path(td) / f"{idx:04d}.asm"
            proc = subprocess.run(
                [hydro_bin, "compile", "--reproducible", rel_h, "-o", str(tmp_out)],
                cwd=str(ROOT),
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            if proc.returncode != 0:
                sys.stderr.write(proc.stderr)
                sys.stderr.write(proc.stdout)
                print(f"error: hydro compile failed for {rel_h}", file=sys.stderr)
                return 1
            new_data = tmp_out.read_bytes()

            need_write = False
            if not ap.is_file():
                need_write = True
            else:
                old_data = ap.read_bytes()
                old_inputs = parse_hydro_inputs(old_data)
                new_inputs = parse_hydro_inputs(new_data)
                if not have_hydro_tool(old_data) or old_inputs != new_inputs:
                    need_write = True
                elif _RE_TOOL_VERSION.findall(old_data) != _RE_TOOL_VERSION.findall(new_data):
                    # The tool version participates in reproducible builds even
                    # when the generated instructions remain byte-identical.
                    need_write = True
                elif non_comment_lines(old_data) != non_comment_lines(new_data):
                    need_write = True

            if need_write:
                ap.parent.mkdir(parents=True, exist_ok=True)
                ap.write_bytes(new_data)
                changed.append(rel_a)

    if changed:
        print(f"sync-hydro-std: updated {len(changed)} .asm file(s) from {len(ordered)} .hydro sources")
        if not Path(sapphire_bin).exists():
            print(f"error: sapphire not found at {sapphire_bin} (run: make sapphire)", file=sys.stderr)
            return 1
        proc = subprocess.run(
            [sapphire_bin, "std-manifest", "--write"],
            cwd=str(ROOT),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        if proc.returncode != 0:
            sys.stderr.write(proc.stderr)
            sys.stderr.write(proc.stdout)
            print("error: sapphire std-manifest --write failed", file=sys.stderr)
            return 1
    else:
        print(f"sync-hydro-std: {len(ordered)} pair(s) already fresh (no changes)")
    return 0


def main(argv: Sequence[str]) -> int:
    if len(argv) != 2 or argv[1] not in ("--check", "--sync"):
        print("Usage: tools/sync_hydro_std.py [--check | --sync]", file=sys.stderr)
        return 2
    if argv[1] == "--check":
        errors = check_freshness()
        if errors:
            print("error: Hydro std freshness check failed:", file=sys.stderr)
            for err in errors:
                print(f"  {err}", file=sys.stderr)
            print("Run: make sync-hydro-std", file=sys.stderr)
            return 1
        pair_count = len(discover_hydro())
        print(f"check-hydro-std: {pair_count} co-located .hydro/.asm pair(s) fresh")
        return 0
    return compile_and_sync()


if __name__ == "__main__":
    sys.exit(main(sys.argv))
