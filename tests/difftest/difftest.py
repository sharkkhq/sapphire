#!/usr/bin/env python3
"""Differential-execution test harness for Sapphire portable assembly migration.

Parses a .spec file describing a routine, its argument/buffer layout, compared
outputs, and hand-written + generated test vectors. Generates freestanding
(libc-free) Sapphire assembly drivers for sysv_x64 and aapcs64 with:
  - 64 KiB RW + 64 KiB PROT_NONE guard-page regions for every buffer/string
  - Full callee-saved register canary checking (rbx/rbp/r12-r15; x19-x29)
  - SP preservation checking (with recovery so results still flush)
  - Canonical little-endian binary result serialization flushed per vector

`pin_state <buffer> [bytes]` optionally zero-extends each initializer to the
specified size and checks it against the fixture's sapphire.ST_SIZE at assembly.

Runs sysv_x64 (NATIVE on x86_64) and aapcs64 (EMULATED via qemu-aarch64 on
x86_64), diffs every vector's outputs, checks ABI invariants and optional
expected values, and supports "reference" mode (aapcs64 runs original src/
routine while sysv_x64 runs the portable conversion).
"""

from __future__ import annotations

import argparse
import concurrent.futures
import copy
import os
import platform
import random
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import gen_env

MAGIC = 0x5446444B  # "KDFT"
HDR_FMT = "<IIQQQQ"  # magic, vec_idx, ret0, ret1, sp_delta, clobber_mask
HDR_SIZE = struct.calcsize(HDR_FMT)  # 40 bytes

GUARD_PAGE_SIZE = 65536
REGION_SIZE = 131072

X64_CALLEE_SAVED = [
    ("rbx", 0x1122334455667701),
    ("rbp", 0x1122334455667702),
    ("r12", 0x1122334455667703),
    ("r13", 0x1122334455667704),
    ("r14", 0x1122334455667705),
    ("r15", 0x1122334455667706),
]

A64_CALLEE_SAVED = [
    ("x19", 0x1122334455667701),
    ("x20", 0x1122334455667702),
    ("x21", 0x1122334455667703),
    ("x22", 0x1122334455667704),
    ("x23", 0x1122334455667705),
    ("x24", 0x1122334455667706),
    ("x25", 0x1122334455667707),
    ("x26", 0x1122334455667708),
    ("x27", 0x1122334455667709),
    ("x28", 0x112233445566770A),
    ("x29", 0x112233445566770B),
]

X64_ARG_REGS = ["rdi", "rsi", "rdx", "rcx", "r8", "r9"]
A64_ARG_REGS = ["x0", "x1", "x2", "x3", "x4", "x5"]


@dataclass
class ParamDecl:
    name: str
    kind: str  # u64 | cstr | buf | outbuf | struct
    is_aux: bool = False
    slot_idx: int = -1  # index into buffer slots (-1 for u64)


@dataclass
class CompareItem:
    kind: str  # ret0 | ret1 | mem
    buf_name: str = ""
    start: int = 0
    end: Optional[int] = None  # None = to end of buffer


@dataclass
class PtrPatch:
    offset: int
    target_buf: str
    addend: int = 0


@dataclass
class BufInit:
    data: bytes
    patches: List[PtrPatch] = field(default_factory=list)


@dataclass
class TestVector:
    name: str
    u64_vals: Dict[str, int] = field(default_factory=dict)
    buf_inits: Dict[str, BufInit] = field(default_factory=dict)
    expect_ret0: Optional[int] = None
    expect_ret1: Optional[int] = None
    expect_ret0_cstr: Optional[bytes] = None
    expect_mem: Dict[Tuple[str, int, Optional[int]], bytes] = field(default_factory=dict)


@dataclass
class Spec:
    path: Path
    routine: str = ""
    source: str = ""
    ref_aapcs64: str = ""  # "src/sys.asm:strlen" or file path
    ref_entry: str = ""    # optional alternate entry label in reference mode
    ref_wrap: str = ""     # optional adapter file appended in reference mode
    ref_consts: List[str] = field(default_factory=list)
    preambles: List[str] = field(default_factory=list)
    pin_state: str = ""
    state_size: int = 0
    args: List[ParamDecl] = field(default_factory=list)
    auxs: List[ParamDecl] = field(default_factory=list)
    compares: List[CompareItem] = field(default_factory=list)
    vectors: List[TestVector] = field(default_factory=list)

    def all_buf_slots(self) -> List[ParamDecl]:
        return [p for p in self.args + self.auxs if p.kind != "u64"]

    def param_by_name(self, name: str) -> Optional[ParamDecl]:
        for p in self.args + self.auxs:
            if p.name == name:
                return p
        return None


# ---------------------------------------------------------------------------
# Spec parsing
# ---------------------------------------------------------------------------

def tokenize_line(line: str) -> List[str]:
    """Split a spec line into whitespace-separated tokens, respecting quotes."""
    tokens: List[str] = []
    i = 0
    n = len(line)
    while i < n:
        while i < n and line[i].isspace():
            i += 1
        if i >= n or line[i] == "#":
            break
        start = i
        buf: List[str] = []
        in_quote = False
        while i < n:
            ch = line[i]
            if in_quote:
                if ch == "\\" and i + 1 < n:
                    buf.append(ch)
                    buf.append(line[i + 1])
                    i += 2
                    continue
                if ch == '"':
                    in_quote = False
                buf.append(ch)
                i += 1
            else:
                if ch.isspace():
                    break
                if ch == "#":
                    i = n
                    break
                if ch == '"':
                    in_quote = True
                buf.append(ch)
                i += 1
        if in_quote:
            raise ValueError(f"unterminated quote in line: {line!r}")
        if buf:
            tokens.append("".join(buf))
    return tokens


def unescape_quoted(s: str) -> bytes:
    assert len(s) >= 2 and s[0] == '"' and s[-1] == '"'
    inner = s[1:-1]
    out = bytearray()
    i = 0
    while i < len(inner):
        ch = inner[i]
        if ch == "\\" and i + 1 < len(inner):
            nxt = inner[i + 1]
            if nxt == "n":
                out.append(10)
                i += 2
            elif nxt == "r":
                out.append(13)
                i += 2
            elif nxt == "t":
                out.append(9)
                i += 2
            elif nxt == "0":
                out.append(0)
                i += 2
            elif nxt == "\\":
                out.append(ord("\\"))
                i += 2
            elif nxt == '"':
                out.append(ord('"'))
                i += 2
            elif nxt == "x" and i + 3 < len(inner):
                out.append(int(inner[i + 2 : i + 4], 16))
                i += 4
            else:
                raise ValueError(f"unknown escape \\{nxt} in {s!r}")
        else:
            out.append(ord(ch))
            i += 1
    return bytes(out)


def parse_int(s: str) -> int:
    s = s.strip()
    if len(s) == 3 and s[0] == "'" and s[2] == "'":
        return ord(s[1])
    val = int(s, 0)
    return val & 0xFFFFFFFFFFFFFFFF


def parse_bytes_expr(expr: str) -> bytes:
    expr = expr.strip()
    if expr.startswith('"') and expr.endswith('"'):
        return unescape_quoted(expr)
    m = re.fullmatch(r"hex\(([0-9a-fA-F_]*)\)", expr)
    if m:
        h = m.group(1).replace("_", "")
        if len(h) % 2 != 0:
            raise ValueError(f"odd-length hex literal: {expr}")
        return bytes.fromhex(h)
    m = re.fullmatch(r"zero\((\d+)\)", expr)
    if m:
        return bytes(int(m.group(1)))
    m = re.fullmatch(r"fill\((\d+),([^)]+)\)", expr)
    if m:
        cnt = int(m.group(1))
        b = parse_int(m.group(2)) & 0xFF
        return bytes([b]) * cnt
    m = re.fullmatch(r"repeat\(([^,]+),(\d+)\)", expr)
    if m:
        b = parse_int(m.group(1)) & 0xFF
        cnt = int(m.group(2))
        return bytes([b]) * cnt
    raise ValueError(f"invalid bytes expression: {expr!r}")


def parse_struct_expr(expr: str) -> BufInit:
    """Parse comma-separated struct fields: u64(...), u32(...), u16(...), u8(...), hex(...)."""
    data = bytearray()
    patches: List[PtrPatch] = []
    # Split on commas outside parentheses
    parts: List[str] = []
    depth = 0
    cur: List[str] = []
    for ch in expr:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
    if cur:
        parts.append("".join(cur).strip())

    for part in parts:
        m = re.fullmatch(r"u64\(@ptr:([A-Za-z_][A-Za-z0-9_]*)(?:([+-]\d+))?\)", part)
        if m:
            patches.append(PtrPatch(offset=len(data), target_buf=m.group(1), addend=int(m.group(2) or "0")))
            data.extend(b"\x00" * 8)
            continue
        m = re.fullmatch(r"u(8|16|32|64)\(([^)]+)\)", part)
        if m:
            bits = int(m.group(1))
            val = parse_int(m.group(2))
            fmt = {8: "<B", 16: "<H", 32: "<I", 64: "<Q"}[bits]
            mask = (1 << bits) - 1
            data.extend(struct.pack(fmt, val & mask))
            continue
        data.extend(parse_bytes_expr(part))
    return BufInit(data=bytes(data), patches=patches)


def parse_mem_ref(s: str) -> Tuple[str, int, Optional[int]]:
    m = re.fullmatch(r"([A-Za-z_][A-Za-z0-9_]*)(?:\[(\d+):(\d*)\])?", s)
    if not m:
        raise ValueError(f"invalid memory reference: {s!r}")
    name = m.group(1)
    start = int(m.group(2)) if m.group(2) is not None else 0
    end = int(m.group(3)) if (m.group(3) is not None and m.group(3) != "") else None
    return name, start, end


def generate_vectors(spec: Spec, opts: Dict[str, str]) -> List[TestVector]:
    count = int(opts.get("count", "16"))
    seed = int(opts.get("seed", "42"))
    max_len = int(opts.get("max_len", "64"))
    preset = opts.get("preset", "")
    rng = random.Random(seed)
    out: List[TestVector] = []

    arg_kinds = [a.kind for a in spec.args]

    if preset == "bb_push_u8" or (
        len(spec.args) == 2
        and spec.args[0].kind == "struct"
        and spec.args[1].kind == "u64"
        and len(spec.auxs) == 1
        and spec.auxs[0].kind == "outbuf"
    ):
        bb_name = spec.args[0].name
        val_name = spec.args[1].name
        data_name = spec.auxs[0].name
        for i in range(count):
            cap = rng.randint(1, max(2, max_len))
            if i == 0:
                cap, cur_len, val = 1, 0, 0xFF
            elif i == 1:
                cap, cur_len, val = 16, 15, 0x80
            elif i == 2:
                cap, cur_len, val = 8, 3, 0xDEADBEEF000000A5
            else:
                cur_len = rng.randint(0, cap - 1)
                val = rng.getrandbits(64) if (i % 3 == 0) else rng.randint(0, 255)
            init_bytes = bytes(rng.randint(0, 255) for _ in range(cap))
            bb_data = struct.pack("<QQQ", 0, cur_len, cap)
            vec = TestVector(
                name=f"gen_{i}",
                u64_vals={val_name: val},
                buf_inits={
                    bb_name: BufInit(data=bb_data, patches=[PtrPatch(0, data_name, 0)]),
                    data_name: BufInit(data=init_bytes),
                },
            )
            out.append(vec)
        return out

    if arg_kinds == ["cstr"]:
        cname = spec.args[0].name
        for i in range(count):
            length = rng.randint(0, max_len)
            raw = bytes(rng.randint(1, 255) for _ in range(length)) + b"\x00"
            out.append(
                TestVector(
                    name=f"gen_{i}_len{length}",
                    buf_inits={cname: BufInit(data=raw)},
                )
            )
        return out

    if arg_kinds == ["cstr", "cstr"]:
        a_name, b_name = spec.args[0].name, spec.args[1].name
        for i in range(count):
            length = rng.randint(0, max_len)
            raw_a = bytearray(rng.randint(1, 255) for _ in range(length))
            kind = i % 4
            if kind == 0:
                # Equal
                raw_b = bytearray(raw_a)
                tag = "eq"
            elif kind == 1 and length > 0:
                # 1-byte mutation at random position
                raw_b = bytearray(raw_a)
                pos = rng.randint(0, length - 1)
                raw_b[pos] = ((raw_b[pos] % 255) + 1)
                tag = "diff1"
            elif kind == 2:
                # Prefix (b shorter or longer)
                cut = rng.randint(0, length)
                raw_b = bytearray(raw_a[:cut]) if rng.random() < 0.5 else bytearray(raw_a) + bytes([rng.randint(1, 255)])
                tag = "prefix"
            else:
                len_b = rng.randint(0, max_len)
                raw_b = bytearray(rng.randint(1, 255) for _ in range(len_b))
                tag = "rand"
            out.append(
                TestVector(
                    name=f"gen_{i}_{tag}",
                    buf_inits={
                        a_name: BufInit(data=bytes(raw_a) + b"\x00"),
                        b_name: BufInit(data=bytes(raw_b) + b"\x00"),
                    },
                )
            )
        return out

    # Generic fallback for arbitrary u64/cstr/buf/outbuf
    for i in range(count):
        vec = TestVector(name=f"gen_{i}")
        for p in spec.args + spec.auxs:
            if p.kind == "u64":
                vec.u64_vals[p.name] = rng.getrandbits(64)
            elif p.kind == "cstr":
                length = rng.randint(0, max_len)
                vec.buf_inits[p.name] = BufInit(data=bytes(rng.randint(1, 255) for _ in range(length)) + b"\x00")
            else:
                length = rng.randint(1, max(1, max_len))
                vec.buf_inits[p.name] = BufInit(data=bytes(rng.randint(0, 255) for _ in range(length)))
        out.append(vec)
    return out


def parse_spec(path: Path) -> Spec:
    spec = Spec(path=path)
    text = path.read_text(encoding="utf-8")
    for lineno, raw_line in enumerate(text.splitlines(), 1):
        tokens = tokenize_line(raw_line)
        if not tokens:
            continue
        cmd = tokens[0]
        try:
            if cmd == "routine":
                spec.routine = tokens[1]
            elif cmd == "source":
                spec.source = tokens[1]
            elif cmd == "ref_aapcs64":
                spec.ref_aapcs64 = tokens[1]
            elif cmd == "ref_entry":
                spec.ref_entry = tokens[1]
            elif cmd == "ref_wrap":
                spec.ref_wrap = tokens[1]
            elif cmd == "ref_const":
                spec.ref_consts.append(" ".join(tokens[1:]))
            elif cmd == "preamble":
                spec.preambles.append(" ".join(tokens[1:]))
            elif cmd == "pin_state":
                spec.pin_state = tokens[1]
                if len(tokens) > 2:
                    spec.state_size = parse_int(tokens[2])
                    if len(tokens) != 3 or not 0 < spec.state_size <= GUARD_PAGE_SIZE:
                        raise ValueError("expected pin_state <buffer> [state bytes]")
            elif cmd == "arg":
                name, kind = tokens[1], tokens[2]
                if kind not in ("u64", "cstr", "buf", "outbuf", "struct"):
                    raise ValueError(f"unsupported arg kind {kind!r}")
                if len(spec.args) >= 6:
                    raise ValueError("at most 6 arguments (arg0..arg5) supported")
                spec.args.append(ParamDecl(name=name, kind=kind, is_aux=False))
            elif cmd == "aux":
                name, kind = tokens[1], tokens[2]
                if kind not in ("cstr", "buf", "outbuf", "struct"):
                    raise ValueError(f"unsupported aux kind {kind!r}")
                spec.auxs.append(ParamDecl(name=name, kind=kind, is_aux=True))
            elif cmd == "compare":
                what = tokens[1]
                if what in ("ret0", "ret1", "ret0_cstr", "stderr"):
                    spec.compares.append(CompareItem(kind=what))
                elif what == "mem":
                    bname, start, end = parse_mem_ref(tokens[2])
                    spec.compares.append(CompareItem(kind="mem", buf_name=bname, start=start, end=end))
                else:
                    raise ValueError(f"unknown compare target {what!r}")
            elif cmd == "case":
                vec = TestVector(name=tokens[1])
                i = 2
                while i < len(tokens):
                    tok = tokens[i]
                    if tok == "expect":
                        i += 1
                        if i >= len(tokens):
                            raise ValueError("missing expression after 'expect'")
                        ek, ev = tokens[i].split("=", 1)
                        if ek == "ret0":
                            vec.expect_ret0 = parse_int(ev)
                        elif ek == "ret1":
                            vec.expect_ret1 = parse_int(ev)
                        elif ek == "ret0_cstr":
                            vec.expect_ret0_cstr = parse_bytes_expr(ev)
                        elif ek.startswith("mem:"):
                            mref = parse_mem_ref(ek[4:])
                            vec.expect_mem[mref] = parse_bytes_expr(ev)
                        else:
                            raise ValueError(f"unknown expect target {ek!r}")
                        i += 1
                        continue
                    if "=" not in tok:
                        raise ValueError(f"expected key=value, got {tok!r}")
                    k, v = tok.split("=", 1)
                    decl = spec.param_by_name(k)
                    if decl is None:
                        raise ValueError(f"unknown parameter {k!r}")
                    if decl.kind == "u64":
                        vec.u64_vals[k] = parse_int(v)
                    elif decl.kind == "cstr":
                        vec.buf_inits[k] = BufInit(data=parse_bytes_expr(v) + b"\x00")
                    elif decl.kind in ("buf", "outbuf"):
                        vec.buf_inits[k] = BufInit(data=parse_bytes_expr(v))
                    elif decl.kind == "struct":
                        vec.buf_inits[k] = parse_struct_expr(v)
                    i += 1
                # Validate all params provided
                for p in spec.args + spec.auxs:
                    if p.kind == "u64" and p.name not in vec.u64_vals:
                        raise ValueError(f"case {vec.name!r} missing u64 param {p.name!r}")
                    if p.kind != "u64" and p.name not in vec.buf_inits:
                        raise ValueError(f"case {vec.name!r} missing buffer param {p.name!r}")
                spec.vectors.append(vec)
            elif cmd == "generate":
                opts: Dict[str, str] = {}
                for tok in tokens[1:]:
                    k, v = tok.split("=", 1)
                    opts[k] = v
                spec.vectors.extend(generate_vectors(spec, opts))
            else:
                raise ValueError(f"unknown directive {cmd!r}")
        except Exception as e:
            raise ValueError(f"{path}:{lineno}: {e}") from e

    # Assign buffer slot indices
    for idx, p in enumerate(spec.all_buf_slots()):
        p.slot_idx = idx

    if not spec.routine:
        raise ValueError(f"{path}: missing 'routine'")
    if not spec.source:
        raise ValueError(f"{path}: missing 'source'")
    if not spec.vectors:
        raise ValueError(f"{path}: no test vectors declared")
    # Preserve each initializer's offsets and keep the guard immediately after State.
    if spec.state_size:
        for vec in spec.vectors:
            state = vec.buf_inits[spec.pin_state]
            if len(state.data) > spec.state_size:
                raise ValueError(f"{path}: {vec.name} initializer exceeds pinned state size")
            state.data = state.data.ljust(spec.state_size, b"\x00")
    return spec


# ---------------------------------------------------------------------------
# Reference AArch64 routine extractor
# ---------------------------------------------------------------------------

def extract_ref_aapcs64(root: Path, ref_spec: str, ref_consts: List[str], ref_wrap: str = "") -> str:
    """Extract a routine from src/*.asm (path:label) or read a standalone file."""
    wrap = ("\n" + (root / ref_wrap).read_text(encoding="utf-8") + "\n") if ref_wrap else ""
    if ":" not in ref_spec:
        body = (root / ref_spec).read_text(encoding="utf-8")
        prefix = "\n".join(ref_consts) + ("\n" if ref_consts else "")
        return prefix + body + wrap

    rel_path, label = ref_spec.rsplit(":", 1)
    lines = (root / rel_path).read_text(encoding="utf-8").splitlines()
    label_re = re.compile(rf"^{re.escape(label)}:\s*(//.*)?$")
    top_label_re = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*:\s*(//.*)?$")

    start_idx = None
    for idx, ln in enumerate(lines):
        if label_re.match(ln):
            start_idx = idx
            break
    if start_idx is None:
        raise ValueError(f"label {label!r} not found in {rel_path}")

    collected: List[str] = [lines[start_idx]]
    do_depth = 0
    for idx in range(start_idx + 1, len(lines)):
        ln = lines[idx]
        stripped = ln.strip()
        if do_depth == 0 and top_label_re.match(ln):
            break
        # Track scoped `do ... end`, `if ... end`, `while ... end`, `frame ... end`, `repeat ... until`
        code_part = stripped.split("//", 1)[0].strip()
        first_word = code_part.split()[0] if code_part else ""
        if first_word in ("do", "if", "while", "repeat", "frame"):
            do_depth += 1
        elif first_word in ("end", "until"):
            if do_depth > 0:
                do_depth -= 1
        collected.append(ln)

    # Strip trailing blank lines, comments, and `align ...` directives
    while collected:
        st = collected[-1].strip()
        if not st or st.startswith("//") or st.startswith("align "):
            collected.pop()
        else:
            break

    out_lines: List[str] = []
    if ref_consts:
        out_lines.extend(ref_consts)
        out_lines.append("")
    out_lines.extend(collected)
    out_lines.append("")
    return "\n".join(out_lines)


# ---------------------------------------------------------------------------
# Freestanding driver generators (sysv_x64 & aapcs64)
# ---------------------------------------------------------------------------

def emit_byte_directives(data: bytes) -> List[str]:
    lines: List[str] = []
    for off in range(0, len(data), 16):
        chunk = data[off : off + 16]
        lines.append("    byte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return lines


def gen_driver_x64(spec: Spec, target_mod: str = "target_impl") -> str:
    buf_slots = spec.all_buf_slots()
    n_regions = len(buf_slots)
    mem_compares = [c for c in spec.compares if c.kind in ("mem", "ret0_cstr")]
    has_cstr_cmp = any(c.kind == "ret0_cstr" for c in spec.compares)
    slot_by_name = {p.name: p.slot_idx for p in buf_slots}

    L: List[str] = []
    a = L.append

    a("// Auto-generated freestanding x86-64 differential test driver")
    a('import "std/abi/elf64.asm" as elf')
    a('import "std/abi/linux.asm" as lsys')
    a('import "std/os/linux.asm" as linux')
    a("")
    a("bits 64")
    a("org 0x400000")
    a("")
    a(f"GUARD_PAGE_SIZE = {GUARD_PAGE_SIZE}")
    a(f"REGION_SIZE     = {REGION_SIZE}")
    a("")
    a("ehdr:")
    a("    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3")
    a("    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE")
    a("    fill 8, 0")
    a("    word elf.ET_EXEC")
    a("    word elf.EM_X86_64")
    a("    dword elf.EV_CURRENT")
    a("    qword _start")
    a("    qword phdr - ehdr")
    a("    qword 0")
    a("    dword 0")
    a("    word elf.Elf64Ehdr.SIZE")
    a("    word elf.Elf64Phdr.SIZE")
    a("    word 2")
    a("    word 0, 0, 0")
    a("assert $ - ehdr == elf.Elf64Ehdr.SIZE")
    a("")
    a("phdr:")
    a("    dword elf.PT_LOAD")
    a("    dword elf.PF_R | elf.PF_W | elf.PF_X")
    a("    qword 0")
    a("    qword ehdr")
    a("    qword ehdr")
    a("    qword file_end - ehdr")
    a("    qword file_end - ehdr")
    a("    qword 0x1000")
    a("    dword elf.PT_GNU_STACK")
    a("    dword elf.PF_R | elf.PF_W")
    a("    qword 0, 0, 0, 0, 0, 16")
    a("assert $ - phdr == 2 * elf.Elf64Phdr.SIZE")
    a("")

    # Helpers
    a("// memcpy_bytes(rdi=dst, rsi=src, rdx=len)")
    a("memcpy_bytes:")
    a("    test rdx, rdx")
    a("    jz .done")
    a(".loop:")
    a("    movzx eax, byte [rsi]")
    a("    mov byte [rdi], al")
    a("    add rsi, 1")
    a("    add rdi, 1")
    a("    sub rdx, 1")
    a("    jnz .loop")
    a(".done:")
    a("    ret")
    a("")

    if n_regions > 0:
        a("// alloc_guard_region() -> rax = guard_addr (RW page ends at guard_addr)")
        a("alloc_guard_region:")
        a("    mov edi, REGION_SIZE")
        a("    mov esi, lsys.PROT_READ | lsys.PROT_WRITE")
        a("    call linux.mmap_anon")
        a("    test rax, rax")
        a("    jle .fail_mmap")
        a("    lea rdi, [rax + GUARD_PAGE_SIZE]")
        a("    mov qword [rel tmp_guard], rdi")
        a("    mov esi, GUARD_PAGE_SIZE")
        a("    xor edx, edx")
        a("    mov eax, lsys.SYS_MPROTECT")
        a("    syscall")
        a("    test rax, rax")
        a("    jnz .fail_mprot")
        a("    mov rax, qword [rel tmp_guard]")
        a("    ret")
        a(".fail_mmap:")
        a("    mov edi, 2")
        a("    jmp linux.exit")
        a(".fail_mprot:")
        a("    mov edi, 2")
        a("    jmp linux.exit")
        a("")

    if mem_compares:
        a("// emit_mem(rdi=ptr, rsi=len)")
        a("emit_mem:")
        a("    mov qword [rel emit_ptr], rdi")
        a("    mov qword [rel emit_len], rsi")
        a("    mov dword [rel emit_len32], esi")
        a("    mov edi, lsys.STDOUT")
        a("    lea rsi, [rel emit_len32]")
        a("    mov edx, 4")
        a("    call linux.write_all")
        a("    mov rdx, qword [rel emit_len]")
        a("    test rdx, rdx")
        a("    jz .done")
        a("    mov edi, lsys.STDOUT")
        a("    mov rsi, qword [rel emit_ptr]")
        a("    call linux.write_all")
        a(".done:")
        a("    ret")
        a("")

    if has_cstr_cmp:
        a("emit_cstr:")
        a("    mov rdi, qword [rel res_ret0]")
        a("    xor esi, esi")
        a("    test rdi, rdi")
        a("    jz .go")
        a(".lp:")
        a("    cmp byte [rdi + rsi], 0")
        a("    je .go")
        a("    add rsi, 1")
        a("    jmp .lp")
        a(".go:")
        a("    jmp emit_mem")
        a("")

    # run_checked: preserves rdi..r9 into target_impl.<routine>, checks SP & callee-saved
    a("run_checked:")
    a("    pop r10")
    a("    mov qword [rel tramp_ret], r10")
    for reg, canary in X64_CALLEE_SAVED:
        if spec.pin_state and reg == "r15":
            a("    mov r15, qword [rel pin_state_ptr]")
        else:
            a(f"    mov {reg}, 0x{canary:016x}")
    a("    mov qword [rel saved_sp], rsp")
    a(f"    call {target_mod}.{spec.routine}")
    a("    mov qword [rel res_ret0], rax")
    a("    mov qword [rel res_ret1], rdx")
    a("    mov rax, rsp")
    a("    sub rax, qword [rel saved_sp]")
    a("    mov qword [rel res_sp_delta], rax")
    a("    mov rsp, qword [rel saved_sp]")
    a("    xor ecx, ecx")
    for bit, (reg, canary) in enumerate(X64_CALLEE_SAVED):
        if spec.pin_state and reg == "r15":
            a("    mov rdx, qword [rel pin_state_ptr]")
        else:
            a(f"    mov rdx, 0x{canary:016x}")
        a(f"    cmp {reg}, rdx")
        a(f"    je .ok_{reg}")
        a(f"    or ecx, {1 << bit}")
        a(f".ok_{reg}:")
    a("    mov qword [rel res_clobber], rcx")
    a("    mov edi, lsys.STDOUT")
    a("    lea rsi, [rel res_hdr]")
    a(f"    mov edx, {HDR_SIZE}")
    a("    call linux.write_all")
    a("    mov r10, qword [rel tramp_ret]")
    a("    jmp r10")
    a("")

    # _start
    a("_start:")
    a("    and rsp, -16")
    for s in range(n_regions):
        a("    call alloc_guard_region")
        a(f"    mov qword [rel region_guards + {s * 8}], rax")
    a("")

    for vi, vec in enumerate(spec.vectors):
        a(f"    // --- vector {vi}: {vec.name} ---")
        a(f"    mov dword [rel res_vec_idx], {vi}")
        # 1. Populate all buffer slots
        for p in buf_slots:
            bi = vec.buf_inits[p.name]
            sz = len(bi.data)
            a(f"    mov rdi, qword [rel region_guards + {p.slot_idx * 8}]")
            if sz > 0:
                a(f"    sub rdi, {sz}")
                a(f"    lea rsi, [rel vdata_{vi}_{p.slot_idx}]")
                a(f"    mov rdx, {sz}")
                a("    call memcpy_bytes")
        # 2. Apply any @ptr patches
        for p in buf_slots:
            bi = vec.buf_inits[p.name]
            if not bi.patches:
                continue
            sz = len(bi.data)
            a(f"    mov rdi, qword [rel region_guards + {p.slot_idx * 8}]")
            if sz > 0:
                a(f"    sub rdi, {sz}")
            for patch in bi.patches:
                tslot = slot_by_name[patch.target_buf]
                tsz = len(vec.buf_inits[patch.target_buf].data)
                a(f"    mov rax, qword [rel region_guards + {tslot * 8}]")
                net = -tsz + patch.addend
                if net < 0:
                    a(f"    sub rax, {-net}")
                elif net > 0:
                    a(f"    add rax, {net}")
                a(f"    mov qword [rdi + {patch.offset}], rax")
        # 3. Load pin_state_ptr (if configured) and argument registers
        if spec.pin_state:
            pslot = slot_by_name[spec.pin_state]
            psz = len(vec.buf_inits[spec.pin_state].data)
            a(f"    mov rax, qword [rel region_guards + {pslot * 8}]")
            if psz > 0:
                a(f"    sub rax, {psz}")
            a("    mov qword [rel pin_state_ptr], rax")
        for ai, p in enumerate(spec.args):
            reg = X64_ARG_REGS[ai]
            if p.kind == "u64":
                val = vec.u64_vals[p.name]
                a(f"    mov {reg}, 0x{val:x}")
            else:
                sz = len(vec.buf_inits[p.name].data)
                a(f"    mov {reg}, qword [rel region_guards + {p.slot_idx * 8}]")
                if sz > 0:
                    a(f"    sub {reg}, {sz}")
        # 4. Invoke checked
        a("    call run_checked")
        # 5. Emit compared memory slices / ret0_cstr
        for mc in mem_compares:
            if mc.kind == "ret0_cstr":
                a("    call emit_cstr")
                continue
            tslot = slot_by_name[mc.buf_name]
            tsz = len(vec.buf_inits[mc.buf_name].data)
            end = tsz if mc.end is None else min(mc.end, tsz)
            slice_len = max(0, end - mc.start)
            a(f"    mov rdi, qword [rel region_guards + {tslot * 8}]")
            net = -tsz + mc.start
            if net < 0:
                a(f"    sub rdi, {-net}")
            elif net > 0:
                a(f"    add rdi, {net}")
            a(f"    mov rsi, {slice_len}")
            a("    call emit_mem")
        a("")

    a("    xor edi, edi")
    a("    jmp linux.exit")
    a("")
    a("emit linux.text")
    a("")
    a("align 16")
    a(f'include "target_impl.asm" as {target_mod}' if target_mod != "target_impl" else 'include "target_impl.asm"')
    a("")

    # Static state
    a("align 8")
    a("tramp_ret:    qword 0")
    a("saved_sp:     qword 0")
    a("pin_state_ptr: qword 0")
    a("tmp_guard:    qword 0")
    a("emit_ptr:     qword 0")
    a("emit_len:     qword 0")
    a("emit_len32:   dword 0")
    a("align 8")
    a("res_hdr:")
    a(f"res_magic:    dword 0x{MAGIC:08x}")
    a("res_vec_idx:  dword 0")
    a("res_ret0:     qword 0")
    a("res_ret1:     qword 0")
    a("res_sp_delta: qword 0")
    a("res_clobber:  qword 0")
    a(f"assert $ - res_hdr == {HDR_SIZE}")
    if n_regions > 0:
        a("region_guards:")
        a(f"    fill {n_regions * 8}, 0")
    a("")

    # Vector initial data blobs
    for vi, vec in enumerate(spec.vectors):
        for p in buf_slots:
            bi = vec.buf_inits[p.name]
            if bi.data:
                a(f"vdata_{vi}_{p.slot_idx}:")
                L.extend(emit_byte_directives(bi.data))
    a("")
    a("file_end:")
    return "\n".join(L) + "\n"


def a64_add_imm(L: List[str], dst: str, src: str, delta: int, tmp: str = "x11") -> None:
    if delta == 0:
        if dst != src:
            L.append(f"    mov {dst}, {src}")
    elif 0 < delta <= 4095:
        L.append(f"    add {dst}, {src}, {delta}")
    elif -4095 <= delta < 0:
        L.append(f"    sub {dst}, {src}, {-delta}")
    elif delta > 0:
        L.append(f"    movi {tmp}, {delta}")
        L.append(f"    add {dst}, {src}, {tmp}")
    else:
        L.append(f"    movi {tmp}, {-delta}")
        L.append(f"    sub {dst}, {src}, {tmp}")


def gen_driver_a64(spec: Spec, entry_label: str = "", target_mod: str = "target_impl") -> str:
    buf_slots = spec.all_buf_slots()
    n_regions = len(buf_slots)
    mem_compares = [c for c in spec.compares if c.kind in ("mem", "ret0_cstr")]
    has_cstr_cmp = any(c.kind == "ret0_cstr" for c in spec.compares)
    slot_by_name = {p.name: p.slot_idx for p in buf_slots}

    L: List[str] = []
    a = L.append

    a("// Auto-generated freestanding AArch64 differential test driver")
    a('import "std/abi/elf64.asm" as elf')
    a('import "std/abi/linux.asm" as lsys')
    a('import "std/os/linux.asm" as linux')
    a("")
    a("org 0x400000")
    a("")
    a(f"GUARD_PAGE_SIZE = {GUARD_PAGE_SIZE}")
    a(f"REGION_SIZE     = {REGION_SIZE}")
    a("")
    a("ehdr:")
    a("    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3")
    a("    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE")
    a("    fill 8, 0")
    a("    word elf.ET_EXEC")
    a("    word elf.EM_AARCH64")
    a("    dword elf.EV_CURRENT")
    a("    qword _start")
    a("    qword phdr - ehdr")
    a("    qword 0")
    a("    dword 0")
    a("    word elf.Elf64Ehdr.SIZE")
    a("    word elf.Elf64Phdr.SIZE")
    a("    word 2")
    a("    word 0, 0, 0")
    a("assert $ - ehdr == elf.Elf64Ehdr.SIZE")
    a("")
    a("phdr:")
    a("    dword elf.PT_LOAD")
    a("    dword elf.PF_R | elf.PF_W | elf.PF_X")
    a("    qword 0")
    a("    qword ehdr")
    a("    qword ehdr")
    a("    qword file_end - ehdr")
    a("    qword file_end - ehdr")
    a("    qword 0x1000")
    a("    dword elf.PT_GNU_STACK")
    a("    dword elf.PF_R | elf.PF_W")
    a("    qword 0, 0, 0, 0, 0, 16")
    a("assert $ - phdr == 2 * elf.Elf64Phdr.SIZE")
    a("")
    a("align 4")

    # Helpers
    a("// memcpy_bytes(x0=dst, x1=src, x2=len)")
    a("memcpy_bytes:")
    a("    cbz x2, .done")
    a(".loop:")
    a("    ldrb w3, [x1]")
    a("    strb w3, [x0]")
    a("    add x1, x1, 1")
    a("    add x0, x0, 1")
    a("    sub x2, x2, 1")
    a("    cbnz x2, .loop")
    a(".done:")
    a("    ret")
    a("")

    def adr_sym(reg: str, sym: str) -> None:
        a(f"    adrp {reg}, {sym}")
        a(f"    add {reg}, {reg}, ({sym}) & 0xfff")

    if n_regions > 0:
        a("// alloc_guard_region() -> x0 = guard_addr")
        a("alloc_guard_region:")
        a("    stp x29, x30, [sp, -16]!")
        a("    movi x0, REGION_SIZE")
        a("    mov x1, lsys.PROT_READ | lsys.PROT_WRITE")
        a("    bl linux.mmap_anon")
        a("    cmp x0, 0")
        a("    b.le .fail")
        a("    movi x1, GUARD_PAGE_SIZE")
        a("    add x0, x0, x1")
        adr_sym("x9", "tmp_guard")
        a("    str x0, [x9]")
        a("    mov x2, 0")
        a("    mov x8, lsys.SYS_MPROTECT")
        a("    svc 0")
        a("    cbnz x0, .fail")
        adr_sym("x9", "tmp_guard")
        a("    ldr x0, [x9]")
        a("    ldp x29, x30, [sp], 16")
        a("    ret")
        a(".fail:")
        a("    mov x0, 2")
        a("    b linux.exit")
        a("")

    if mem_compares:
        a("// emit_mem(x0=ptr, x1=len)")
        a("emit_mem:")
        a("    stp x29, x30, [sp, -16]!")
        adr_sym("x9", "emit_ptr")
        a("    str x0, [x9]")
        adr_sym("x9", "emit_len")
        a("    str x1, [x9]")
        adr_sym("x9", "emit_len32")
        a("    str w1, [x9]")
        a("    mov x0, lsys.STDOUT")
        adr_sym("x1", "emit_len32")
        a("    mov x2, 4")
        a("    bl linux.write_all")
        adr_sym("x9", "emit_len")
        a("    ldr x2, [x9]")
        a("    cbz x2, .done")
        a("    mov x0, lsys.STDOUT")
        adr_sym("x9", "emit_ptr")
        a("    ldr x1, [x9]")
        a("    bl linux.write_all")
        a(".done:")
        a("    ldp x29, x30, [sp], 16")
        a("    ret")
        a("")

    if has_cstr_cmp:
        a("emit_cstr:")
        a("    stp x29, x30, [sp, -16]!")
        adr_sym("x9", "res_ret0")
        a("    ldr x0, [x9]")
        a("    mov x1, 0")
        a("    cbz x0, .go")
        a(".lp:")
        a("    ldrb w2, [x0, x1]")
        a("    cbz w2, .go")
        a("    add x1, x1, 1")
        a("    b .lp")
        a(".go:")
        a("    bl emit_mem")
        a("    ldp x29, x30, [sp], 16")
        a("    ret")
        a("")

    # run_checked: preserves x0..x5 into target_impl.<routine>, checks SP & callee-saved
    a("run_checked:")
    adr_sym("x9", "tramp_ret")
    a("    str x30, [x9]")
    for reg, canary in A64_CALLEE_SAVED:
        if spec.pin_state and reg == "x28":
            adr_sym("x9", "pin_state_ptr")
            a("    ldr x28, [x9]")
        else:
            a(f"    movi {reg}, 0x{canary:016x}")
    a("    mov x9, sp")
    adr_sym("x10", "saved_sp")
    a("    str x9, [x10]")
    a(f"    bl {target_mod}.{entry_label or spec.routine}")
    adr_sym("x9", "res_ret0")
    a("    str x0, [x9]")
    adr_sym("x9", "res_ret1")
    a("    str x1, [x9]")
    a("    mov x10, sp")
    adr_sym("x9", "saved_sp")
    a("    ldr x11, [x9]")
    a("    sub x10, x10, x11")
    adr_sym("x9", "res_sp_delta")
    a("    str x10, [x9]")
    a("    mov sp, x11")
    a("    mov x10, 0")
    for bit, (reg, canary) in enumerate(A64_CALLEE_SAVED):
        if spec.pin_state and reg == "x28":
            adr_sym("x9", "pin_state_ptr")
            a("    ldr x11, [x9]")
        else:
            a(f"    movi x11, 0x{canary:016x}")
        a(f"    cmp {reg}, x11")
        a(f"    b.eq .ok_{reg}")
        a(f"    mov x12, {1 << bit}")
        a("    orr x10, x10, x12")
        a(f".ok_{reg}:")
    adr_sym("x9", "res_clobber")
    a("    str x10, [x9]")
    a("    mov x0, lsys.STDOUT")
    adr_sym("x1", "res_hdr")
    a(f"    mov x2, {HDR_SIZE}")
    a("    bl linux.write_all")
    adr_sym("x9", "tramp_ret")
    a("    ldr x30, [x9]")
    a("    ret")
    a("")

    # _start
    a("_start:")
    for s in range(n_regions):
        a("    bl alloc_guard_region")
        adr_sym("x9", "region_guards")
        a(f"    str x0, [x9, {s * 8}]")
    a("")

    for vi, vec in enumerate(spec.vectors):
        a(f"    // --- vector {vi}: {vec.name} ---")
        adr_sym("x9", "res_vec_idx")
        a(f"    movi x10, {vi}")
        a("    str w10, [x9]")
        # 1. Populate all buffer slots
        for p in buf_slots:
            bi = vec.buf_inits[p.name]
            sz = len(bi.data)
            if sz > 0:
                adr_sym("x9", "region_guards")
                a(f"    ldr x0, [x9, {p.slot_idx * 8}]")
                a64_add_imm(L, "x0", "x0", -sz)
                adr_sym("x1", f"vdata_{vi}_{p.slot_idx}")
                a(f"    movi x2, {sz}")
                a("    bl memcpy_bytes")
        # 2. Apply any @ptr patches
        for p in buf_slots:
            bi = vec.buf_inits[p.name]
            if not bi.patches:
                continue
            sz = len(bi.data)
            adr_sym("x9", "region_guards")
            a(f"    ldr x12, [x9, {p.slot_idx * 8}]")
            a64_add_imm(L, "x12", "x12", -sz)
            for patch in bi.patches:
                tslot = slot_by_name[patch.target_buf]
                tsz = len(vec.buf_inits[patch.target_buf].data)
                a(f"    ldr x10, [x9, {tslot * 8}]")
                a64_add_imm(L, "x10", "x10", -tsz + patch.addend)
                a(f"    str x10, [x12, {patch.offset}]")
        # 3. Load pin_state_ptr (if configured) and argument registers
        if spec.pin_state:
            pslot = slot_by_name[spec.pin_state]
            psz = len(vec.buf_inits[spec.pin_state].data)
            adr_sym("x9", "region_guards")
            a(f"    ldr x10, [x9, {pslot * 8}]")
            a64_add_imm(L, "x10", "x10", -psz)
            adr_sym("x9", "pin_state_ptr")
            a("    str x10, [x9]")
        for ai, p in enumerate(spec.args):
            reg = A64_ARG_REGS[ai]
            if p.kind == "u64":
                val = vec.u64_vals[p.name]
                a(f"    movi {reg}, 0x{val:x}")
            else:
                sz = len(vec.buf_inits[p.name].data)
                adr_sym("x9", "region_guards")
                a(f"    ldr {reg}, [x9, {p.slot_idx * 8}]")
                a64_add_imm(L, reg, reg, -sz)
        # 4. Invoke checked
        a("    bl run_checked")
        # 5. Emit compared memory slices / ret0_cstr
        for mc in mem_compares:
            if mc.kind == "ret0_cstr":
                a("    bl emit_cstr")
                continue
            tslot = slot_by_name[mc.buf_name]
            tsz = len(vec.buf_inits[mc.buf_name].data)
            end = tsz if mc.end is None else min(mc.end, tsz)
            slice_len = max(0, end - mc.start)
            adr_sym("x9", "region_guards")
            a(f"    ldr x0, [x9, {tslot * 8}]")
            a64_add_imm(L, "x0", "x0", -tsz + mc.start)
            a(f"    movi x1, {slice_len}")
            a("    bl emit_mem")
        a("")

    a("    mov x0, 0")
    a("    b linux.exit")
    a("")
    a("emit linux.text")
    a("")
    a("align 4")
    a(f'include "target_impl.asm" as {target_mod}' if target_mod != "target_impl" else 'include "target_impl.asm"')
    a("")

    # Static state
    a("align 8")
    a("tramp_ret:    qword 0")
    a("saved_sp:     qword 0")
    a("pin_state_ptr: qword 0")
    a("tmp_guard:    qword 0")
    a("emit_ptr:     qword 0")
    a("emit_len:     qword 0")
    a("emit_len32:   dword 0")
    a("align 8")
    a("res_hdr:")
    a(f"res_magic:    dword 0x{MAGIC:08x}")
    a("res_vec_idx:  dword 0")
    a("res_ret0:     qword 0")
    a("res_ret1:     qword 0")
    a("res_sp_delta: qword 0")
    a("res_clobber:  qword 0")
    a(f"assert $ - res_hdr == {HDR_SIZE}")
    if n_regions > 0:
        a("region_guards:")
        a(f"    fill {n_regions * 8}, 0")
    a("")

    # Vector initial data blobs
    for vi, vec in enumerate(spec.vectors):
        for p in buf_slots:
            bi = vec.buf_inits[p.name]
            if bi.data:
                a(f"vdata_{vi}_{p.slot_idx}:")
                L.extend(emit_byte_directives(bi.data))
    a("")
    a("file_end:")
    return "\n".join(L) + "\n"


# ---------------------------------------------------------------------------
# Execution & canonical result decoding
# ---------------------------------------------------------------------------

@dataclass
class VectorResult:
    vec_idx: int
    ret0: int
    ret1: int
    sp_delta: int
    clobber_mask: int
    mem_slices: List[bytes]


@dataclass
class TargetRun:
    abi: str
    mode_label: str  # NATIVE | EMULATED
    rc: int
    records: List[VectorResult]
    stderr: str
    decode_error: str = ""


def resolve_runner(abi: str) -> Tuple[List[str], str]:
    host = platform.machine()
    if abi == "sysv_x64":
        if host == "x86_64":
            return [], "NATIVE"
        q = shutil.which("qemu-x86_64") or shutil.which("qemu-x86_64-static")
        if q:
            return [q], "EMULATED"
        raise RuntimeError(f"no x86-64 runner available on host {host}")
    else:
        if host == "aarch64":
            return [], "NATIVE"
        q = shutil.which("qemu-aarch64") or shutil.which("qemu-aarch64-static")
        if q:
            return [q], "EMULATED"
        raise RuntimeError(f"no AArch64 runner available on host {host}")


def decode_stream(raw: bytes, num_mem_compares: int) -> Tuple[List[VectorResult], str]:
    records: List[VectorResult] = []
    pos = 0
    n = len(raw)
    while pos < n:
        if pos + HDR_SIZE > n:
            return records, f"truncated header at offset {pos} ({n - pos} bytes left)"
        magic, vec_idx, ret0, ret1, sp_delta, clobber_mask = struct.unpack_from(HDR_FMT, raw, pos)
        if magic != MAGIC:
            return records, f"bad magic 0x{magic:08x} at offset {pos}"
        pos += HDR_SIZE
        slices: List[bytes] = []
        for _ in range(num_mem_compares):
            if pos + 4 > n:
                return records, f"truncated mem_len at offset {pos}"
            (mlen,) = struct.unpack_from("<I", raw, pos)
            pos += 4
            if pos + mlen > n:
                return records, f"truncated mem_bytes ({mlen} bytes) at offset {pos}"
            slices.append(raw[pos : pos + mlen])
            pos += mlen
        records.append(VectorResult(vec_idx, ret0, ret1, sp_delta, clobber_mask, slices))
    return records, ""


def build_and_run(
    root: Path,
    sapphire_bin: Path,
    spec: Spec,
    abi: str,
    impl_text: str,
    stage_dir: Path,
    env_root: Path,
    entry_label: str = "",
) -> TargetRun:
    runner, mode_label = resolve_runner(abi)
    stage_dir.mkdir(parents=True, exist_ok=True)
    if re.search(r'(?m)^\s*(?:import|include(?:\s+once)?)\s+"[^"]*_env\.asm"\s+as\s+sapphire\b', impl_text):
        impl_text = impl_text.rstrip("\n") + "\n\nemit sapphire.abi_registry\n"
    if spec.state_size:
        impl_text += f"\nassert sapphire.ST_SIZE == {spec.state_size}\n"
    (stage_dir / "target_impl.asm").write_text(impl_text, encoding="utf-8")
    target_mod = "target_impl"
    if spec.source.startswith("src/"):
        stem = Path(spec.source).stem
        code_only = re.sub(r"//.*", "", impl_text)
        if not re.search(rf'\bas\s+{re.escape(stem)}\b', code_only):
            target_mod = stem
    driver_src = gen_driver_x64(spec, target_mod) if abi == "sysv_x64" else gen_driver_a64(spec, entry_label, target_mod)
    driver_path = stage_dir / f"driver_{abi}.asm"
    driver_path.write_text(driver_src, encoding="utf-8")
    bin_path = stage_dir / f"driver_{abi}"

    asm = subprocess.run(
        [str(sapphire_bin), "build", "--target", abi, "-I", str(stage_dir), "-I", str(env_root), "-I", str(root), "-I", str(root / "src"), str(driver_path), "-o", str(bin_path)],
        capture_output=True,
        text=True,
    )
    if asm.returncode != 0:
        raise RuntimeError(f"assembly failed for {abi}:\n{asm.stderr}{asm.stdout}")
    os.chmod(bin_path, 0o755)

    # Run with ulimit -c 0 so guard-page SIGSEGV tests never dump core
    cmd = ["bash", "-c", 'ulimit -c 0 2>/dev/null || true; exec "$@"', "--", *runner, str(bin_path)]
    proc = subprocess.run(cmd, capture_output=True)
    mem_count = sum(1 for c in spec.compares if c.kind in ("mem", "ret0_cstr"))
    records, dec_err = decode_stream(proc.stdout, mem_count)
    return TargetRun(
        abi=abi,
        mode_label=mode_label,
        rc=proc.returncode,
        records=records,
        stderr=proc.stderr.decode("utf-8", errors="replace"),
        decode_error=dec_err,
    )


def format_clobbers(abi: str, mask: int) -> str:
    regs = X64_CALLEE_SAVED if abi == "sysv_x64" else A64_CALLEE_SAVED
    names = [name for bit, (name, _) in enumerate(regs) if mask & (1 << bit)]
    return ", ".join(names) if names else f"0x{mask:x}"


def signed_i64(u: int) -> int:
    return u - (1 << 64) if u >= (1 << 63) else u


def sig_desc(rc: int) -> str:
    if rc == 139 or rc == -11:
        return "SIGSEGV (exit 139 — guard-page overrun / memory fault)"
    if rc == 132 or rc == -4:
        return "SIGILL (exit 132)"
    if rc == 135 or rc == -7:
        return "SIGBUS (exit 135)"
    return f"exit {rc}"


def _isolate_wf_tmp(spec: Spec, stage: Path) -> Spec:
    """Replace shared /tmp/opencode/ky_difftest_wf.tmp with a per-run path in stage."""
    needle = b"/tmp/opencode/ky_difftest_wf.tmp"
    found = any(
        needle in bi.data
        for vec in spec.vectors
        for bi in vec.buf_inits.values()
    )
    if not found:
        return spec
    repl = str(stage / "wf.tmp").encode("utf-8")
    spec_copy = copy.copy(spec)
    new_vecs: List[Vector] = []
    for vec in spec.vectors:
        v_copy = copy.copy(vec)
        new_inits = {}
        for k, bi in vec.buf_inits.items():
            if needle in bi.data:
                new_inits[k] = BufInit(data=bi.data.replace(needle, repl), patches=bi.patches)
            else:
                new_inits[k] = bi
        v_copy.buf_inits = new_inits
        new_vecs.append(v_copy)
    spec_copy.vectors = new_vecs
    return spec_copy


def run_diff_mode(
    root: Path,
    sapphire_bin: Path,
    spec: Spec,
    mode: str,
    verbose: bool,
    env_root: Optional[Path] = None,
    quiet: bool = False,
) -> Tuple[bool, str]:
    portable_body = (root / spec.source).read_text(encoding="utf-8")
    prefix = "\n".join(spec.preambles) + ("\n" if spec.preambles else "")
    portable_text = prefix + portable_body
    a64_entry = ""
    if mode == "reference":
        if not spec.ref_aapcs64:
            raise ValueError(f"{spec.path}: --mode reference requires 'ref_aapcs64' in spec")
        a64_text = extract_ref_aapcs64(root, spec.ref_aapcs64, spec.ref_consts, spec.ref_wrap)
        a64_desc = f"ref={spec.ref_aapcs64}"
        a64_entry = spec.ref_entry
    else:
        a64_text = portable_text
        a64_desc = f"portable={spec.source}"

    tmp_base = Path("/tmp/opencode") if Path("/tmp/opencode").is_dir() else Path(tempfile.gettempdir())
    with tempfile.TemporaryDirectory(prefix="ky_difftest_", dir=tmp_base) as td:
        stage = Path(td)
        if env_root is None:
            local_env = stage / "env"
            gen_env.materialize_all(root, local_env)
        else:
            local_env = env_root
        run_spec = _isolate_wf_tmp(spec, stage)
        x64_run = build_and_run(root, sapphire_bin, run_spec, "sysv_x64", portable_text, stage / "x64", local_env)
        a64_run = build_and_run(root, sapphire_bin, run_spec, "aapcs64", a64_text, stage / "a64", local_env, a64_entry)

    out_lines: List[str] = []
    out_lines.append(
        f"=== difftest [{spec.routine}] mode={mode} "
        f"(sysv_x64 {x64_run.mode_label}: {spec.source} vs aapcs64 {a64_run.mode_label}: {a64_desc}) ==="
    )

    mem_compares = [c for c in spec.compares if c.kind in ("mem", "ret0_cstr")]
    cmp_ret0 = any(c.kind == "ret0" for c in spec.compares)
    cmp_ret1 = any(c.kind == "ret1" for c in spec.compares)
    cmp_stderr = any(c.kind == "stderr" for c in spec.compares)

    passed = 0
    failed = 0
    n_vecs = len(spec.vectors)

    for i, vec in enumerate(spec.vectors):
        reasons: List[str] = []
        xr = x64_run.records[i] if i < len(x64_run.records) else None
        ar = a64_run.records[i] if i < len(a64_run.records) else None

        if xr is None:
            if i == len(x64_run.records) and x64_run.rc != 0:
                reasons.append(f"sysv_x64 crashed: {sig_desc(x64_run.rc)}")
            else:
                reasons.append(f"sysv_x64 missing record (driver {sig_desc(x64_run.rc)})")
        if ar is None:
            if i == len(a64_run.records) and a64_run.rc != 0:
                reasons.append(f"aapcs64 crashed: {sig_desc(a64_run.rc)}")
            else:
                reasons.append(f"aapcs64 missing record (driver {sig_desc(a64_run.rc)})")

        if xr is not None:
            if xr.sp_delta != 0:
                reasons.append(f"sysv_x64 SP imbalance: delta={signed_i64(xr.sp_delta):+d} bytes")
            if xr.clobber_mask != 0:
                reasons.append(f"sysv_x64 clobbered callee-saved: {format_clobbers('sysv_x64', xr.clobber_mask)}")
        if ar is not None:
            if ar.sp_delta != 0:
                reasons.append(f"aapcs64 SP imbalance: delta={signed_i64(ar.sp_delta):+d} bytes")
            if ar.clobber_mask != 0:
                reasons.append(f"aapcs64 clobbered callee-saved: {format_clobbers('aapcs64', ar.clobber_mask)}")

        if xr is not None and ar is not None:
            if cmp_ret0 and xr.ret0 != ar.ret0:
                reasons.append(f"ret0 mismatch: sysv_x64=0x{xr.ret0:x} ({xr.ret0}) vs aapcs64=0x{ar.ret0:x} ({ar.ret0})")
            if cmp_ret1 and xr.ret1 != ar.ret1:
                reasons.append(f"ret1 mismatch: sysv_x64=0x{xr.ret1:x} ({xr.ret1}) vs aapcs64=0x{ar.ret1:x} ({ar.ret1})")
            for mi, mc in enumerate(mem_compares):
                xm = xr.mem_slices[mi]
                am = ar.mem_slices[mi]
                if xm != am:
                    if mc.kind == "ret0_cstr":
                        reasons.append(f"ret0_cstr mismatch: sysv_x64={xm!r} vs aapcs64={am!r}")
                    else:
                        reasons.append(
                            f"mem {mc.buf_name}[{mc.start}:{mc.end or ''}] mismatch: "
                            f"sysv_x64={xm.hex()} vs aapcs64={am.hex()}"
                        )
            if vec.expect_ret0_cstr is not None:
                cidx = next((mi for mi, mc in enumerate(mem_compares) if mc.kind == "ret0_cstr"), None)
                if cidx is None:
                    reasons.append("expect ret0_cstr not in compare list")
                else:
                    xm = xr.mem_slices[cidx]
                    am = ar.mem_slices[cidx]
                    if xm != vec.expect_ret0_cstr or am != vec.expect_ret0_cstr:
                        reasons.append(
                            f"expect ret0_cstr={vec.expect_ret0_cstr!r}, got sysv_x64={xm!r} aapcs64={am!r}"
                        )
            if vec.expect_ret0 is not None:
                if xr.ret0 != vec.expect_ret0 or ar.ret0 != vec.expect_ret0:
                    reasons.append(
                        f"expect ret0=0x{vec.expect_ret0:x}, got sysv_x64=0x{xr.ret0:x} aapcs64=0x{ar.ret0:x}"
                    )
            if vec.expect_ret1 is not None:
                if xr.ret1 != vec.expect_ret1 or ar.ret1 != vec.expect_ret1:
                    reasons.append(
                        f"expect ret1=0x{vec.expect_ret1:x}, got sysv_x64=0x{xr.ret1:x} aapcs64=0x{ar.ret1:x}"
                    )
            for (bname, st, en), exp_bytes in vec.expect_mem.items():
                matched_idx = None
                for mi, mc in enumerate(mem_compares):
                    if mc.buf_name == bname and mc.start == st and mc.end == en:
                        matched_idx = mi
                        break
                if matched_idx is None:
                    reasons.append(f"expect mem:{bname}[{st}:{en or ''}] not in compare list")
                else:
                    xm = xr.mem_slices[matched_idx]
                    am = ar.mem_slices[matched_idx]
                    if xm != exp_bytes or am != exp_bytes:
                        reasons.append(
                            f"expect mem:{bname}[{st}:{en or ''}]={exp_bytes.hex()}, "
                            f"got sysv_x64={xm.hex()} aapcs64={am.hex()}"
                        )

        if reasons:
            failed += 1
            out_lines.append(f"  FAIL [{i:02d}] {vec.name}: {'; '.join(reasons)}")
            # If one target crashed, stop spamming missing-record lines for subsequent vectors
            if (xr is None and x64_run.rc != 0) or (ar is None and a64_run.rc != 0):
                remaining = n_vecs - i - 1
                if remaining > 0:
                    out_lines.append(f"  (aborted remaining {remaining} vector(s) after crash)")
                break
        else:
            passed += 1
            if verbose:
                out_lines.append(f"  PASS [{i:02d}] {vec.name}")

    if x64_run.decode_error:
        failed += 1
        out_lines.append(f"  FAIL sysv_x64 stream decode: {x64_run.decode_error}")
    if a64_run.decode_error:
        failed += 1
        out_lines.append(f"  FAIL aapcs64 stream decode: {a64_run.decode_error}")
    if cmp_stderr and x64_run.stderr != a64_run.stderr:
        failed += 1
        out_lines.append(f"  FAIL stderr mismatch:\n    sysv_x64={x64_run.stderr!r}\n    aapcs64 ={a64_run.stderr!r}")
    if failed == 0 and (x64_run.rc != 0 or a64_run.rc != 0):
        failed += 1
        out_lines.append(f"  FAIL non-zero driver exit: sysv_x64={x64_run.rc} aapcs64={a64_run.rc}")

    status = "PASS" if failed == 0 else "FAIL"
    out_lines.append(f"  {status}: {passed}/{n_vecs} vectors matched ({mode})")
    rendered = "\n".join(out_lines)
    if not quiet or failed > 0:
        print(rendered, flush=True)
    return failed == 0, rendered


def _run_spec_file(
    spec_path: Path,
    root: Path,
    sapphire_bin: Path,
    mode_arg: Optional[str],
    verbose: bool,
    env_root: Optional[Path],
    quiet: bool,
) -> Tuple[Path, bool, str]:
    spec = parse_spec(spec_path)
    if mode_arg is None:
        modes = ["portable", "reference"] if spec.ref_aapcs64 else ["portable"]
    elif mode_arg == "both":
        modes = ["portable", "reference"] if spec.ref_aapcs64 else ["portable"]
    else:
        modes = [mode_arg]
    ok = True
    chunks: List[str] = []
    for m in modes:
        passed, text = run_diff_mode(root, sapphire_bin, spec, m, verbose, env_root=env_root, quiet=quiet)
        if not passed:
            ok = False
            chunks.append(text)
    return spec_path, ok, "\n".join(chunks)


def main() -> int:
    ap = argparse.ArgumentParser(description="Sapphire portable assembly differential test runner")
    ap.add_argument("specs", nargs="+", type=Path, help="Path(s) to .spec file(s)")
    ap.add_argument("--mode", choices=["portable", "reference", "both"], default=None)
    ap.add_argument("--sapphire", type=Path, default=Path("./sapphire"))
    ap.add_argument("--root", type=Path, default=Path("."))
    ap.add_argument("--env-root", type=Path, default=None, help="Pre-materialized gen_env directory")
    ap.add_argument("-j", "--jobs", type=int, default=0, help="Parallel workers (default: 1 for 1 spec, else cpu_count)")
    ap.add_argument("-q", "--quiet", action="store_true", help="Print only summary and failures")
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args()

    root = args.root.resolve()
    sapphire_bin = (root / args.sapphire) if not args.sapphire.is_absolute() else args.sapphire

    if len(args.specs) == 1 and args.jobs <= 1:
        _, ok, _ = _run_spec_file(
            args.specs[0], root, sapphire_bin, args.mode, args.verbose, args.env_root, args.quiet
        )
        return 0 if ok else 1

    jobs = args.jobs if args.jobs > 0 else min(os.cpu_count() or 4, 24)
    tmp_base = Path("/tmp/opencode") if Path("/tmp/opencode").is_dir() else Path(tempfile.gettempdir())
    with tempfile.TemporaryDirectory(prefix="ky_difftest_env_", dir=tmp_base) as env_td:
        env_root = args.env_root
        if env_root is None:
            env_root = Path(env_td) / "env"
            gen_env.materialize_all(root, env_root)
        passed = 0
        failed_specs: List[Tuple[Path, str]] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
            futs = [
                ex.submit(
                    _run_spec_file, sp, root, sapphire_bin, args.mode, args.verbose, env_root, args.quiet
                )
                for sp in args.specs
            ]
            for fut in concurrent.futures.as_completed(futs):
                sp, ok, err_text = fut.result()
                if ok:
                    passed += 1
                else:
                    failed_specs.append((sp, err_text))
        total = len(args.specs)
        if args.quiet or failed_specs:
            print(
                f"  difftest specs ({args.mode or 'both'}, jobs={jobs}): "
                f"{passed}/{total} passed, {len(failed_specs)} failed",
                flush=True,
            )
        if failed_specs:
            for sp, _ in sorted(failed_specs):
                print(f"  FAILED SPEC: {sp}", flush=True)
            return 1
        return 0


if __name__ == "__main__":
    sys.exit(main())
