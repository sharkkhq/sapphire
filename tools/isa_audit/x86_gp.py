#!/usr/bin/env python3
"""Data-driven x86 general-purpose (16/32/64-bit) ISA audit harness for Kyogre.

Enumerates instruction forms x operand widths x addressing modes x CPU modes,
checks:
  1. Encoding parity against llvm-mc (primary) and GNU as (secondary).
  2. Decoding parity via `kyogre dis` on oracle-produced bytes.
  3. Round-trip parity (`kyogre dis --source` -> `kyogre as` == oracle bytes).
  4. Explicit rejection of architecturally invalid instruction forms.

Uses batched invocations with binary-search bisection on failure for speed.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Sequence, Tuple


KYOGRE_BIN = "./kyogre"

LLVM_TRIPLE = {
    16: "i386-unknown-unknown-code16",
    32: "i386",
    64: "x86_64",
}

OBJDUMP_ARCH = {
    16: "i8086",
    32: "i386",
    64: "i386:x86-64",
}

CC_CANONICAL = [
    "o", "no", "b", "ae", "e", "ne", "be", "a",
    "s", "ns", "p", "np", "l", "ge", "le", "g",
]

CC_ALL_ALIASES = [
    "o", "no",
    "b", "c", "nae",
    "ae", "nb", "nc",
    "e", "z",
    "ne", "nz",
    "be", "na",
    "a", "nbe",
    "s", "ns",
    "p", "pe",
    "np", "po",
    "l", "nge",
    "ge", "nl",
    "le", "ng",
    "g", "nle",
]

SIZE_KW = {1: "byte", 2: "word", 4: "dword", 8: "qword", 16: "oword"}


@dataclass
class Case:
    category: str
    mnemonic: str
    bits: int
    ky_asm: str               # Kyogre Intel syntax (single instruction or small snippet)
    llvm_asm: Optional[str] = None  # If None, derived automatically from ky_asm
    gas_asm: Optional[str] = None   # If None, derived automatically from llvm_asm
    has_label: bool = False   # Uses local label `L0:` / `L1:` (uses object/binary oracle)
    skip_dis: bool = False    # Skip standalone single-insn dis check (e.g., label snippet)
    note: str = ""


@dataclass
class InvalidCase:
    category: str
    bits: int
    ky_asm: str
    reason: str


def ky_to_intel_ptr(asm: str) -> str:
    """Convert Kyogre NASM-style syntax to llvm-mc / GNU as Intel syntax."""
    s = asm
    # Handle [seg:expr] -> seg:[expr]
    s = re.sub(r"\[(es|cs|ss|ds|fs|gs):([^\]]+)\]", r"\1:[\2]", s, flags=re.I)
    # Handle [abs expr] -> [expr]
    s = re.sub(r"\[abs\s+([^\]]+)\]", r"[\1]", s, flags=re.I)
    # Handle [rel expr] -> [rip + expr]
    s = re.sub(r"\[rel\s+([^\]]+)\]", r"[rip + \1]", s, flags=re.I)
    # Handle size keywords before '[' or seg:'['
    s = re.sub(
        r"\b(byte|word|dword|fword|qword|tword|oword|xmmword)\s+(?=(?:[cdefgs]s:)?\[)",
        lambda m: f"{'xmmword' if m.group(1).lower() == 'oword' else m.group(1)} ptr ",
        s,
        flags=re.I,
    )
    # Handle `jmp far [mem]` -> `ljmp fword/dword ptr [mem]` (handled per-case when needed)
    return s


def run_cmd(cmd: Sequence[str], inp: Optional[str] = None) -> Tuple[int, str, str]:
    p = subprocess.run(cmd, input=inp, text=True, capture_output=True)
    return p.returncode, p.stdout, p.stderr


def run_cmd_bytes(cmd: Sequence[str], inp: Optional[bytes] = None) -> Tuple[int, bytes, str]:
    p = subprocess.run(cmd, input=inp, capture_output=True)
    return p.returncode, p.stdout, p.stderr.decode("utf-8", errors="replace")


# ---------------------------------------------------------------------------
# Oracle wrappers
# ---------------------------------------------------------------------------

ENCODING_RE = re.compile(r"#\s*encoding:\s*\[([^\]]+)\]")


def llvm_assemble_batch(bits: int, insns: List[str]) -> Optional[List[Optional[bytes]]]:
    """Assemble a list of single-line Intel instructions with llvm-mc --show-encoding.

    Returns a list of `bytes` (or None if an entry had symbolic fixups),
    or None if llvm-mc returned non-zero.
    """
    if not insns:
        return []
    triple = LLVM_TRIPLE[bits]
    # Add a sentinel nop or assemble line-by-line? llvm-mc emits 1 output line per instruction.
    src = "\n".join(insns) + "\n"
    rc, out, err = run_cmd(
        [
            "llvm-mc",
            f"-triple={triple}",
            "-x86-asm-syntax=intel",
            "-output-asm-variant=1",
            "--show-encoding",
        ],
        src,
    )
    if rc != 0:
        return None
    results: List[Optional[bytes]] = []
    for line in out.splitlines():
        m = ENCODING_RE.search(line)
        if not m:
            continue
        toks = [t.strip() for t in m.group(1).split(",") if t.strip()]
        raw = bytearray()
        symbolic = False
        for t in toks:
            if t.startswith("0x") or t.startswith("0X"):
                try:
                    raw.append(int(t, 16))
                except ValueError:
                    symbolic = True
                    break
            else:
                symbolic = True
                break
        results.append(None if symbolic else bytes(raw))
    if len(results) != len(insns):
        return None
    return results


def llvm_assemble_one(bits: int, asm: str) -> Tuple[Optional[bytes], str]:
    """Assemble a single instruction (or snippet with labels) via llvm-mc -filetype=obj + objcopy."""
    triple = LLVM_TRIPLE[bits]
    with tempfile.TemporaryDirectory(prefix="isa_llvm_") as d:
        obj = os.path.join(d, "t.o")
        raw = os.path.join(d, "t.bin")
        p = subprocess.run(
            [
                "llvm-mc",
                f"-triple={triple}",
                "-x86-asm-syntax=intel",
                "-filetype=obj",
                "-o",
                obj,
            ],
            input=asm + "\n",
            text=True,
            capture_output=True,
        )
        if p.returncode != 0:
            return None, p.stderr.strip()
        p2 = subprocess.run(
            ["objcopy", "-O", "binary", "-j", ".text", obj, raw],
            capture_output=True,
            text=True,
        )
        if p2.returncode != 0:
            return None, p2.stderr.strip()
        with open(raw, "rb") as f:
            return f.read(), ""


def gas_assemble_one(bits: int, asm: str) -> Tuple[Optional[bytes], str]:
    """Assemble a single instruction (or snippet) with GNU as + objcopy."""
    hdr = f".intel_syntax noprefix\n.code{bits}\n.text\n"
    march = "--64" if bits == 64 else "--32"
    with tempfile.TemporaryDirectory(prefix="isa_gas_") as d:
        sfile = os.path.join(d, "t.s")
        ofile = os.path.join(d, "t.o")
        bfile = os.path.join(d, "t.bin")
        with open(sfile, "w") as f:
            f.write(hdr + asm + "\n")
        p = subprocess.run(["as", march, sfile, "-o", ofile], capture_output=True, text=True)
        if p.returncode != 0:
            return None, p.stderr.strip()
        p2 = subprocess.run(
            ["objcopy", "-O", "binary", "-j", ".text", ofile, bfile],
            capture_output=True,
            text=True,
        )
        if p2.returncode != 0:
            return None, p2.stderr.strip()
        with open(bfile, "rb") as f:
            return f.read(), ""


def kyogre_assemble(bits: int, lines: Sequence[str], tmpdir: str, tag: str = "a") -> Tuple[Optional[bytes], str]:
    src = os.path.join(tmpdir, f"{tag}.asm")
    out = os.path.join(tmpdir, f"{tag}.bin")
    with open(src, "w") as f:
        f.write(f"bits {bits}\n")
        for ln in lines:
            f.write(ln + "\n")
    rc, stdout, stderr = run_cmd([KYOGRE_BIN, "as", "--arch", "x86", src, "-o", out])
    if rc != 0:
        return None, (stderr or stdout).strip()
    with open(out, "rb") as f:
        return f.read(), ""


def kyogre_disasm(bits: int, data: bytes, tmpdir: str, tag: str = "d") -> Tuple[Optional[str], str]:
    inp = os.path.join(tmpdir, f"{tag}.bin")
    out = os.path.join(tmpdir, f"{tag}.asm")
    with open(inp, "wb") as f:
        f.write(data)
    rc, stdout, stderr = run_cmd(
        [KYOGRE_BIN, "dis", "--arch", "x86", "--bits", str(bits), "--source", inp, "-o", out]
    )
    if rc != 0:
        return None, (stderr or stdout).strip()
    with open(out, "r") as f:
        return f.read(), ""


def llvm_disasm(bits: int, data: bytes) -> Optional[List[str]]:
    triple = LLVM_TRIPLE[bits]
    hex_str = " ".join(f"0x{b:02x}" for b in data)
    rc, out, err = run_cmd(
        [
            "llvm-mc",
            f"-triple={triple}",
            "-output-asm-variant=1",
            "--disassemble",
        ],
        hex_str + "\n",
    )
    if rc != 0:
        return None
    lines = [ln.strip() for ln in out.splitlines() if ln.strip() and not ln.strip().startswith(".")]
    return lines


# ---------------------------------------------------------------------------
# Case generation
# ---------------------------------------------------------------------------

def gen_cases(full: bool = False) -> Tuple[List[Case], List[InvalidCase]]:
    cases: List[Case] = []
    invalids: List[InvalidCase] = []

    def add(cat: str, mnem: str, bits: int, ky: str, llvm: Optional[str] = None,
            gas: Optional[str] = None, has_label: bool = False, skip_dis: bool = False, note: str = ""):
        cases.append(Case(cat, mnem, bits, ky, llvm, gas, has_label, skip_dis, note))

    def add_inv(cat: str, bits: int, ky: str, reason: str):
        invalids.append(InvalidCase(cat, bits, ky, reason))

    # Representative registers per width and mode
    def regs_for(bits: int, width: int) -> Tuple[str, str]:
        """Return (dst_reg, src_reg) pair (non-accumulator) for width."""
        if width == 1:
            return ("cl", "dl")
        if width == 2:
            return ("cx", "dx")
        if width == 4:
            return ("ecx", "edx")
        return ("rcx", "rdx")

    def acc_for(width: int) -> str:
        return {1: "al", 2: "ax", 4: "eax", 8: "rax"}[width]

    def mem_for(bits: int) -> str:
        if bits == 16:
            return "[bx + si]"
        if bits == 32:
            return "[esi]"
        return "[rsi]"

    def widths_for(bits: int, allow8: bool = True) -> List[int]:
        ws = [1, 2, 4] if allow8 else [2, 4]
        if bits == 64:
            ws.append(8)
        return ws

    # -----------------------------------------------------------------------
    # 1. ALU Group 1: add, or, adc, sbb, and, sub, xor, cmp
    # -----------------------------------------------------------------------
    alu_ops = ["add", "or", "adc", "sbb", "and", "sub", "xor", "cmp"]
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for op in alu_ops:
            for w in widths_for(bits):
                r1, r2 = regs_for(bits, w)
                acc = acc_for(w)
                sk = SIZE_KW[w]
                add("alu", op, bits, f"{op} {r1}, {r2}")
                add("alu", op, bits, f"{op} {r1}, {m}")
                add("alu", op, bits, f"{op} {m}, {r2}")
                # Immediates: small imm8, negative imm8, full-width imm
                add("alu", op, bits, f"{op} {r1}, 5")
                add("alu", op, bits, f"{op} {r1}, -1")
                add("alu", op, bits, f"{op} {acc}, 0x7f")
                add("alu", op, bits, f"{op} {sk} {m}, 5")
                if w >= 2:
                    big = "0x1234" if w == 2 else "0x123456"
                    add("alu", op, bits, f"{op} {acc}, {big}")
                    add("alu", op, bits, f"{op} {r1}, {big}")
                    add("alu", op, bits, f"{op} {sk} {m}, {big}")
            # Special 8-bit registers: high bytes (ah/bh/ch/dh) and 64-bit REX low/ext
            if op in ("add", "xor", "cmp") or full:
                add("alu", op, bits, f"{op} ah, bh")
                add("alu", op, bits, f"{op} ch, 0x10")
                add("alu", op, bits, f"{op} {m}, dh")
                if bits == 64:
                    add("alu", op, 64, f"{op} spl, dil")
                    add("alu", op, 64, f"{op} bpl, sil")
                    add("alu", op, 64, f"{op} r8b, r15b")
                    add("alu", op, 64, f"{op} r8w, r15w")
                    add("alu", op, 64, f"{op} r8d, r15d")
                    add("alu", op, 64, f"{op} r8, r15")
                    add("alu", op, 64, f"{op} r12, [r13 + r14*4 + 8]")

    # -----------------------------------------------------------------------
    # 2. Unary: not, neg, inc, dec
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for op in ("not", "neg", "inc", "dec"):
            for w in widths_for(bits):
                r1, _ = regs_for(bits, w)
                acc = acc_for(w)
                sk = SIZE_KW[w]
                add("unary", op, bits, f"{op} {r1}")
                add("unary", op, bits, f"{op} {acc}")
                add("unary", op, bits, f"{op} {sk} {m}")
            add("unary", op, bits, f"{op} ah")
            if bits == 64:
                add("unary", op, 64, f"{op} spl")
                add("unary", op, 64, f"{op} r8b")
                add("unary", op, 64, f"{op} r9w")
                add("unary", op, 64, f"{op} r10d")
                add("unary", op, 64, f"{op} r11")

    # -----------------------------------------------------------------------
    # 3. TEST
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for w in widths_for(bits):
            r1, r2 = regs_for(bits, w)
            acc = acc_for(w)
            sk = SIZE_KW[w]
            add("test", "test", bits, f"test {r1}, {r2}")
            add("test", "test", bits, f"test {m}, {r2}")
            add("test", "test", bits, f"test {r1}, {m}")
            add("test", "test", bits, f"test {acc}, 0x55")
            add("test", "test", bits, f"test {r1}, 0x55")
            add("test", "test", bits, f"test {sk} {m}, 0x55")
            if w >= 2:
                big = "0x1234" if w == 2 else "0x12345678"
                add("test", "test", bits, f"test {acc}, {big}")
                add("test", "test", bits, f"test {r1}, {big}")
                add("test", "test", bits, f"test {sk} {m}, {big}")
        if bits == 64:
            add("test", "test", 64, "test r8b, spl")
            add("test", "test", 64, "test r12, r15")

    # -----------------------------------------------------------------------
    # 4. MUL / IMUL / DIV / IDIV
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for op in ("mul", "div", "idiv", "imul"):
            for w in widths_for(bits):
                r1, _ = regs_for(bits, w)
                sk = SIZE_KW[w]
                add("mul_div", op, bits, f"{op} {r1}")
                add("mul_div", op, bits, f"{op} {sk} {m}")
        # IMUL 2-op and 3-op (16/32/64)
        for w in widths_for(bits, allow8=False):
            r1, r2 = regs_for(bits, w)
            sk = SIZE_KW[w]
            add("mul_div", "imul", bits, f"imul {r1}, {r2}")
            add("mul_div", "imul", bits, f"imul {r1}, {m}")
            add("mul_div", "imul", bits, f"imul {r1}, {r2}, 7")
            add("mul_div", "imul", bits, f"imul {r1}, {r2}, -5")
            add("mul_div", "imul", bits, f"imul {r1}, {m}, 7")
            big = "0x1234" if w == 2 else "0x123456"
            add("mul_div", "imul", bits, f"imul {r1}, {r2}, {big}")
            add("mul_div", "imul", bits, f"imul {r1}, {m}, {big}")
            # 2-op imul r, imm (shorthand for imul r, r, imm)
            add("mul_div", "imul", bits, f"imul {r1}, 7")
            add("mul_div", "imul", bits, f"imul {r1}, {big}")
        if bits == 64:
            add("mul_div", "imul", 64, "imul r8, r9")
            add("mul_div", "imul", 64, "imul r8, [r9 + r10*8], 0x12345")

    # -----------------------------------------------------------------------
    # 5. Shifts & Rotates: rol, ror, rcl, rcr, shl, sal, shr, sar, shld, shrd
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for op in ("rol", "ror", "rcl", "rcr", "shl", "sal", "shr", "sar"):
            for w in widths_for(bits):
                r1, _ = regs_for(bits, w)
                # Avoid cl as dst when shifting by cl, use dl/dx/edx/rdx
                dst = {1: "dl", 2: "dx", 4: "edx", 8: "rdx"}[w]
                sk = SIZE_KW[w]
                add("shifts", op, bits, f"{op} {dst}, 1")
                add("shifts", op, bits, f"{op} {dst}, cl")
                add("shifts", op, bits, f"{op} {dst}, 3")
                add("shifts", op, bits, f"{op} {sk} {m}, 1")
                add("shifts", op, bits, f"{op} {sk} {m}, cl")
                add("shifts", op, bits, f"{op} {sk} {m}, 5")
        # Double-precision shifts: shld / shrd
        for op in ("shld", "shrd"):
            for w in widths_for(bits, allow8=False):
                r1, r2 = regs_for(bits, w)
                add("shifts", op, bits, f"{op} {r2}, {r1}, 4")
                add("shifts", op, bits, f"{op} {r2}, {r1}, cl")
                add("shifts", op, bits, f"{op} {m}, {r1}, 4")
                add("shifts", op, bits, f"{op} {m}, {r1}, cl")

    # -----------------------------------------------------------------------
    # 6. Bit ops: bt, bts, btr, btc, bsf, bsr, popcnt, lzcnt, tzcnt
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for op in ("bt", "bts", "btr", "btc"):
            for w in widths_for(bits, allow8=False):
                r1, r2 = regs_for(bits, w)
                sk = SIZE_KW[w]
                add("bit_ops", op, bits, f"{op} {r1}, {r2}")
                add("bit_ops", op, bits, f"{op} {m}, {r2}")
                add("bit_ops", op, bits, f"{op} {r1}, 3")
                add("bit_ops", op, bits, f"{op} {sk} {m}, 3")
        for op in ("bsf", "bsr", "popcnt", "lzcnt", "tzcnt"):
            for w in widths_for(bits, allow8=False):
                r1, r2 = regs_for(bits, w)
                add("bit_ops", op, bits, f"{op} {r1}, {r2}")
                add("bit_ops", op, bits, f"{op} {r1}, {m}")

    # -----------------------------------------------------------------------
    # 7. MOV family: mov, movabs, movzx, movsx, movsxd, sreg/cr/dr moves
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for w in widths_for(bits):
            r1, r2 = regs_for(bits, w)
            sk = SIZE_KW[w]
            add("mov", "mov", bits, f"mov {r1}, {r2}")
            add("mov", "mov", bits, f"mov {r1}, {m}")
            add("mov", "mov", bits, f"mov {m}, {r2}")
            imm = {1: "0x42", 2: "0x1234", 4: "0x12345678", 8: "0x12345678"}[w]
            add("mov", "mov", bits, f"mov {r1}, {imm}")
            add("mov", "mov", bits, f"mov {sk} {m}, {imm}")
            if w == 8:
                add("mov", "mov", bits, f"mov {r1}, -1")
                add("mov", "mov", bits, f"mov {sk} {m}, -1")
                add("mov", "mov", bits, f"mov {r1}, 0x1122334455667788",
                    llvm=f"movabs {r1}, 0x1122334455667788")
                add("mov", "movabs", bits, f"movabs {r1}, 0x1122334455667788")
                add("mov", "movabs", bits, f"movabs r15, 0xdeadbeefcafebabe")
        # 8-bit special regs
        add("mov", "mov", bits, "mov ah, bl")
        add("mov", "mov", bits, "mov ch, 0x7f")
        if bits == 64:
            add("mov", "mov", 64, "mov spl, dil")
            add("mov", "mov", 64, "mov r8b, 0xaa")
            add("mov", "mov", 64, "mov r15, r8")
        # movzx / movsx
        for op in ("movzx", "movsx"):
            add("mov", op, bits, f"{op} cx, dl")
            add("mov", op, bits, f"{op} cx, byte {m}")
            add("mov", op, bits, f"{op} ecx, dl")
            add("mov", op, bits, f"{op} ecx, byte {m}")
            add("mov", op, bits, f"{op} ecx, dx")
            add("mov", op, bits, f"{op} ecx, word {m}")
            if bits == 64:
                add("mov", op, 64, f"{op} rcx, dl")
                add("mov", op, 64, f"{op} rcx, byte {m}")
                add("mov", op, 64, f"{op} rcx, dx")
                add("mov", op, 64, f"{op} rcx, word {m}")
                add("mov", op, 64, f"{op} r8, spl")
                add("mov", op, 64, f"{op} r8, r15w")
        # movsxd (64-bit)
        if bits == 64:
            add("mov", "movsxd", 64, "movsxd rax, ecx")
            add("mov", "movsxd", 64, f"movsxd rax, dword {m}")
            add("mov", "movsxd", 64, "movsxd r12, r13d")
        # Segment register moves
        add("mov", "mov", bits, "mov ax, ds")
        add("mov", "mov", bits, "mov ds, ax")
        add("mov", "mov", bits, f"mov word {m}, es")
        add("mov", "mov", bits, f"mov fs, word {m}")
        # Control and debug register moves (32/64)
        if bits == 32:
            add("mov", "mov", 32, "mov eax, cr0")
            add("mov", "mov", 32, "mov cr3, ecx")
            add("mov", "mov", 32, "mov edx, dr0")
            add("mov", "mov", 32, "mov dr7, ebx")
        elif bits == 64:
            add("mov", "mov", 64, "mov rax, cr0")
            add("mov", "mov", 64, "mov cr3, rcx")
            add("mov", "mov", 64, "mov rax, cr8")
            add("mov", "mov", 64, "mov cr8, r9")
            add("mov", "mov", 64, "mov rdx, dr0")
            add("mov", "mov", 64, "mov dr7, r11")

    # -----------------------------------------------------------------------
    # 8. LEA
    # -----------------------------------------------------------------------
    add("lea", "lea", 16, "lea ax, [bx + si + 8]")
    add("lea", "lea", 16, "lea cx, [bp + di + 0x1234]")
    add("lea", "lea", 32, "lea eax, [ebx + ecx*4 + 8]")
    add("lea", "lea", 32, "lea edx, [esp + 0x20]")
    add("lea", "lea", 64, "lea rax, [rbx + rcx*4 + 8]")
    add("lea", "lea", 64, "lea eax, [rbx + rcx*8 + 0x100]")
    add("lea", "lea", 64, "lea r8, [r12 + r13*2 + 16]")
    add("lea", "lea", 64, "lea rdx, [rip + 0x20]")

    # -----------------------------------------------------------------------
    # 9. XCHG, CMPXCHG, CMPXCHG8B/16B, XADD, BSWAP
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for w in widths_for(bits):
            r1, r2 = regs_for(bits, w)
            acc = acc_for(w)
            add("atomic", "xchg", bits, f"xchg {r1}, {r2}")
            add("atomic", "xchg", bits, f"xchg {acc}, {r1}")
            add("atomic", "xchg", bits, f"xchg {r1}, {acc}")
            add("atomic", "xchg", bits, f"xchg {m}, {r2}")
            add("atomic", "xchg", bits, f"xchg {r2}, {m}")
            add("atomic", "cmpxchg", bits, f"cmpxchg {r1}, {r2}")
            add("atomic", "cmpxchg", bits, f"cmpxchg {m}, {r2}")
            add("atomic", "xadd", bits, f"xadd {r1}, {r2}")
            add("atomic", "xadd", bits, f"xadd {m}, {r2}")
        add("atomic", "cmpxchg8b", bits, f"cmpxchg8b qword {m}")
        if bits == 64:
            add("atomic", "cmpxchg16b", 64, f"cmpxchg16b oword {m}",
                llvm=f"cmpxchg16b xmmword ptr {m}")
        # bswap
        add("atomic", "bswap", bits, "bswap eax")
        add("atomic", "bswap", bits, "bswap ecx")
        if bits == 64:
            add("atomic", "bswap", 64, "bswap rax")
            add("atomic", "bswap", 64, "bswap r8d")
            add("atomic", "bswap", 64, "bswap r15")

    # -----------------------------------------------------------------------
    # 10. Condition codes: CMOVcc, SETcc, Jcc
    # -----------------------------------------------------------------------
    cc_list = CC_ALL_ALIASES if full else CC_CANONICAL
    for bits in (16, 32, 64):
        m = mem_for(bits)
        # Test all aliases at least once in 64-bit mode
        for cc in (CC_ALL_ALIASES if bits == 64 else cc_list):
            add("cond", f"set{cc}", bits, f"set{cc} al")
            if cc in ("e", "ne", "l", "g") or full:
                add("cond", f"set{cc}", bits, f"set{cc} byte {m}")
                if bits == 64:
                    add("cond", f"set{cc}", 64, f"set{cc} spl")
                    add("cond", f"set{cc}", 64, f"set{cc} r8b")
            for w in widths_for(bits, allow8=False):
                if not full and w == 2 and cc not in ("e", "ne"):
                    continue
                r1, r2 = regs_for(bits, w)
                add("cond", f"cmov{cc}", bits, f"cmov{cc} {r1}, {r2}")
                if cc in ("e", "ne", "b", "ge") or full:
                    add("cond", f"cmov{cc}", bits, f"cmov{cc} {r1}, {m}")
            # Jcc short (forward to label)
            add("cond", f"j{cc}", bits,
                f"j{cc} L0\nnop\nL0:",
                llvm=f"j{cc} L0\nnop\nL0:",
                has_label=True, skip_dis=True)
        # Jcc near (force >127 bytes displacement using 130 nops)
        pad = "\n".join(["nop"] * 130)
        add("cond", "je_near", bits,
            f"je L0\n{pad}\nL0:",
            llvm=f"je L0\n{pad}\nL0:",
            has_label=True, skip_dis=True)
        add("cond", "jne_near", bits,
            f"jne L0\n{pad}\nL0:",
            llvm=f"jne L0\n{pad}\nL0:",
            has_label=True, skip_dis=True)

    # -----------------------------------------------------------------------
    # 11. Control flow: jmp, call, ret/retf, loop/jcxz, enter/leave, int/iret
    # -----------------------------------------------------------------------
    pad = "\n".join(["nop"] * 130)
    for bits in (16, 32, 64):
        m = mem_for(bits)
        # jmp short & near
        add("ctrl", "jmp", bits, f"jmp L0\nnop\nL0:", llvm=f"jmp L0\nnop\nL0:",
            has_label=True, skip_dis=True)
        add("ctrl", "jmp", bits, f"jmp L0\n{pad}\nL0:", llvm=f"jmp L0\n{pad}\nL0:",
            has_label=True, skip_dis=True)
        # call near
        add("ctrl", "call", bits, f"call L0\nnop\nL0:", llvm=f"call L0\nnop\nL0:",
            has_label=True, skip_dis=True)
        # indirect jmp / call
        def_r = {16: "ax", 32: "eax", 64: "rax"}[bits]
        def_sk = {16: "word", 32: "dword", 64: "qword"}[bits]
        add("ctrl", "jmp", bits, f"jmp {def_r}")
        add("ctrl", "jmp", bits, f"jmp {def_sk} {m}")
        add("ctrl", "call", bits, f"call {def_r}")
        add("ctrl", "call", bits, f"call {def_sk} {m}")
        if bits == 64:
            add("ctrl", "jmp", 64, "jmp r11")
            add("ctrl", "call", 64, "call r12")
        # Far direct jmp/call in 16/32-bit
        if bits == 16:
            add("ctrl", "jmp_far", 16, "jmp 0x1234:0x5678",
                llvm="ljmp 0x1234, 0x5678", gas="jmp 0x1234:0x5678")
            add("ctrl", "call_far", 16, "call 0x1234:0x5678",
                llvm="lcall 0x1234, 0x5678", gas="call 0x1234:0x5678")
        elif bits == 32:
            add("ctrl", "jmp_far", 32, "jmp 0x0008:0x12345678",
                llvm="ljmp 0x0008, 0x12345678", gas="jmp 0x0008:0x12345678")
            add("ctrl", "call_far", 32, "call 0x0008:0x12345678",
                llvm="lcall 0x0008, 0x12345678", gas="call 0x0008:0x12345678")
        # Far indirect jmp/call
        if bits == 16:
            add("ctrl", "ljmp", 16, f"ljmp dword {m}", llvm=f"ljmp dword ptr {m}")
            add("ctrl", "lcall", 16, f"lcall dword {m}", llvm=f"lcall dword ptr {m}")
        else:
            add("ctrl", "ljmp", bits, f"ljmp fword {m}", llvm=f"ljmp fword ptr {m}",
                gas=f"jmp far ptr {m}")
            add("ctrl", "lcall", bits, f"lcall fword {m}", llvm=f"lcall fword ptr {m}",
                gas=f"call far ptr {m}")
        # ret / retf
        add("ctrl", "ret", bits, "ret")
        add("ctrl", "ret", bits, "ret 8")
        add("ctrl", "ret", bits, "ret 0x100")
        add("ctrl", "retf", bits, "retf")
        add("ctrl", "retf", bits, "retf 16")
        if bits == 64:
            add("ctrl", "retfq", 64, "retfq")
        # loop / loope / loopne / j*cxz
        for lop in ("loop", "loope", "loopz", "loopne", "loopnz"):
            add("ctrl", lop, bits, f"L0:\nnop\n{lop} L0", llvm=f"L0:\nnop\n{lop} L0",
                has_label=True, skip_dis=True)
        if bits == 16:
            add("ctrl", "jcxz", 16, "jcxz L0\nnop\nL0:", llvm="jcxz L0\nnop\nL0:",
                has_label=True, skip_dis=True)
        elif bits == 32:
            add("ctrl", "jecxz", 32, "jecxz L0\nnop\nL0:", llvm="jecxz L0\nnop\nL0:",
                has_label=True, skip_dis=True)
        else:
            add("ctrl", "jrcxz", 64, "jrcxz L0\nnop\nL0:", llvm="jrcxz L0\nnop\nL0:",
                has_label=True, skip_dis=True)
            add("ctrl", "jecxz", 64, "jecxz L0\nnop\nL0:", llvm="jecxz L0\nnop\nL0:",
                has_label=True, skip_dis=True)
        # enter / leave
        add("ctrl", "enter", bits, "enter 16, 0")
        add("ctrl", "enter", bits, "enter 0x100, 2")
        add("ctrl", "leave", bits, "leave")
        # int / int3 / into / iret
        add("ctrl", "int", bits, "int 0x80")
        add("ctrl", "int", bits, "int 3", note="explicit_cd03")
        add("ctrl", "int3", bits, "int3")
        add("ctrl", "int1", bits, "int1")
        if bits in (16, 32):
            add("ctrl", "into", bits, "into")
        add("ctrl", "iret", bits, "iret")
        add("ctrl", "iretd", bits, "iretd")
        if bits == 64:
            add("ctrl", "iretq", 64, "iretq")

    # -----------------------------------------------------------------------
    # 12. Stack: push, pop, pushf/popf, lahf/sahf
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        # push/pop reg
        add("stack", "push", bits, "push ax")
        add("stack", "pop", bits, "pop ax")
        add("stack", "push", bits, f"push word {m}")
        add("stack", "pop", bits, f"pop word {m}")
        if bits in (16, 32):
            add("stack", "push", bits, "push eax")
            add("stack", "pop", bits, "pop eax")
            add("stack", "push", bits, f"push dword {m}")
            add("stack", "pop", bits, f"pop dword {m}")
        else:
            add("stack", "push", 64, "push rax")
            add("stack", "pop", 64, "pop rax")
            add("stack", "push", 64, "push r12")
            add("stack", "pop", 64, "pop r13")
            add("stack", "push", 64, f"push qword {m}")
            add("stack", "pop", 64, f"pop qword {m}")
        # push imm
        add("stack", "push", bits, "push 5")
        add("stack", "push", bits, "push -1")
        add("stack", "push", bits, "push 0x1234" if bits == 16 else "push 0x123456")
        # segment regs
        if bits in (16, 32):
            for sr in ("es", "cs", "ss", "ds", "fs", "gs"):
                add("stack", "push", bits, f"push {sr}")
            for sr in ("es", "ss", "ds", "fs", "gs"):
                add("stack", "pop", bits, f"pop {sr}")
        else:
            for sr in ("fs", "gs"):
                add("stack", "push", 64, f"push {sr}")
                add("stack", "pop", 64, f"pop {sr}")
        # flags
        add("stack", "pushf", bits, "pushf")
        add("stack", "popf", bits, "popf")
        if bits in (16, 32):
            add("stack", "pushfd", bits, "pushfd")
            add("stack", "popfd", bits, "popfd")
        else:
            add("stack", "pushfq", 64, "pushfq")
            add("stack", "popfq", 64, "popfq")
        add("stack", "lahf", bits, "lahf")
        add("stack", "sahf", bits, "sahf")

    # -----------------------------------------------------------------------
    # 13. String ops + rep/repe/repne
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        for base in ("movs", "stos", "lods", "cmps", "scas"):
            for sfx in ("b", "w", "d") + (("q",) if bits == 64 else ()):
                mn = base + sfx
                add("string", mn, bits, mn)
        for base in ("ins", "outs"):
            for sfx in ("b", "w", "d"):
                mn = base + sfx
                add("string", mn, bits, mn)
        add("string", "rep", bits, "rep movsb")
        add("string", "rep", bits, "rep stosd")
        add("string", "repe", bits, "repe cmpsb")
        add("string", "repne", bits, "repne scasb")
        if bits == 64:
            add("string", "rep", 64, "rep movsq")
            add("string", "rep", 64, "rep stosq")

    # -----------------------------------------------------------------------
    # 14. I/O: in, out
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        for reg in ("al", "ax", "eax"):
            add("io", "in", bits, f"in {reg}, 0x60")
            add("io", "in", bits, f"in {reg}, dx")
            add("io", "out", bits, f"out 0x60, {reg}")
            add("io", "out", bits, f"out dx, {reg}")

    # -----------------------------------------------------------------------
    # 15. System / Privileged / Misc / Sign-ext / CRC32 / MOVBE / RDRAND
    # -----------------------------------------------------------------------
    z_all = [
        "nop", "pause", "hlt", "cli", "sti", "cld", "std", "clc", "stc", "cmc",
        "cpuid", "rdtsc", "rdtscp", "rdmsr", "wrmsr", "rdpmc", "wbinvd", "invd",
        "clts", "ud2", "xgetbv", "xsetbv", "lfence", "mfence", "sfence",
        "cbw", "cwde", "cwd", "cdq",
    ]
    z_64 = ["syscall", "sysret", "sysretq", "swapgs", "cdqe", "cqo"]
    z_32 = ["sysenter", "sysexit"]
    for bits in (16, 32, 64):
        m = mem_for(bits)
        for mn in z_all:
            add("sys", mn, bits, mn)
        if bits == 64:
            for mn in z_64:
                add("sys", mn, 64, mn)
        if bits in (32, 64):
            for mn in z_32:
                add("sys", mn, bits, mn)
        # 1-op system mem
        for mn in ("sgdt", "sidt", "lgdt", "lidt", "invlpg"):
            add("sys", mn, bits, f"{mn} {m}")
        for mn in ("sldt", "str", "lldt", "ltr", "verr", "verw"):
            add("sys", mn, bits, f"{mn} ax")
            add("sys", mn, bits, f"{mn} word {m}")
        # lar / lsl
        for mn in ("lar", "lsl"):
            add("sys", mn, bits, f"{mn} ax, cx")
            add("sys", mn, bits, f"{mn} eax, ecx")
            add("sys", mn, bits, f"{mn} eax, word {m}")
            if bits == 64:
                add("sys", mn, 64, f"{mn} rax, rcx")
        # fsgsbase (64-bit)
        if bits == 64:
            for mn in ("rdfsbase", "rdgsbase", "wrfsbase", "wrgsbase"):
                add("sys", mn, 64, f"{mn} eax")
                add("sys", mn, 64, f"{mn} rax")
                add("sys", mn, 64, f"{mn} r12")
        # rdrand / rdseed
        for mn in ("rdrand", "rdseed"):
            add("sys", mn, bits, f"{mn} ax")
            add("sys", mn, bits, f"{mn} eax")
            if bits == 64:
                add("sys", mn, 64, f"{mn} rax")
                add("sys", mn, 64, f"{mn} r11")
        # movbe
        add("sys", "movbe", bits, f"movbe ax, {m}")
        add("sys", "movbe", bits, f"movbe {m}, ax")
        add("sys", "movbe", bits, f"movbe eax, {m}")
        add("sys", "movbe", bits, f"movbe {m}, eax")
        if bits == 64:
            add("sys", "movbe", 64, f"movbe rax, {m}")
            add("sys", "movbe", 64, f"movbe {m}, rax")
        # crc32
        add("sys", "crc32", bits, "crc32 eax, cl")
        add("sys", "crc32", bits, f"crc32 eax, byte {m}")
        add("sys", "crc32", bits, "crc32 eax, cx")
        add("sys", "crc32", bits, f"crc32 eax, word {m}")
        add("sys", "crc32", bits, "crc32 eax, ecx")
        add("sys", "crc32", bits, f"crc32 eax, dword {m}")
        if bits == 64:
            add("sys", "crc32", 64, "crc32 rax, cl")
            add("sys", "crc32", 64, f"crc32 rax, byte {m}")
            add("sys", "crc32", 64, "crc32 rax, rcx")
            add("sys", "crc32", 64, f"crc32 rax, qword {m}")
        # multi-byte nop r/m
        add("sys", "nop_rm", bits, "nop ax")
        add("sys", "nop_rm", bits, "nop eax")
        add("sys", "nop_rm", bits, f"nop dword {m}")
        if bits == 64:
            add("sys", "nop_rm", 64, "nop rax")
            add("sys", "nop_rm", 64, f"nop qword {m}")

    # -----------------------------------------------------------------------
    # 16. Memory addressing modes (per CPU mode)
    # -----------------------------------------------------------------------
    # 64-bit addressing modes
    addr64 = [
        "[rax]", "[rax + 0x10]", "[rax - 0x10]", "[rax + 0x1234]",
        "[rax + rcx]", "[rax + rcx*2]", "[rax + rcx*4 + 0x10]", "[rax + rcx*8 + 0x12345]",
        "[rcx*4 + 0x10]", "[rcx*8 - 0x20]",
        "[rsp]", "[rsp + 8]", "[rsp + rcx*4 + 8]",
        "[r12]", "[r12 + 8]", "[r12 + r13*4 + 8]",
        "[rbp]", "[rbp + 8]", "[rbp - 8]",
        "[r13]", "[r13 + 8]", "[r13 + r14*2]",
        "[r8 + r15*8 + 0x10]",
        "[rip + 0x10]", "[rip - 0x10]",
        "[abs 0x1234]",
        # 32-bit addressing override (0x67) in 64-bit mode
        "[eax]", "[eax + ecx*4 + 8]", "[esp + 4]", "[ebp]", "[ebp + 8]",
        # Segment overrides
        "[fs:rax + 8]", "[gs:0x28]", "[es:rbx]",
    ]
    for am in addr64:
        # Note: [gs:0x28] in llvm-mc is gs:[0x28] -> disp32 SIB or direct? Let's test!
        llvm_am = ky_to_intel_ptr(f"mov rdx, {am}")
        add("addr_mode", "mov", 64, f"mov rdx, {am}", llvm=llvm_am)

    # 32-bit addressing modes
    addr32 = [
        "[eax]", "[eax + 0x10]", "[eax - 0x10]", "[eax + 0x1234]",
        "[eax + ecx]", "[eax + ecx*2]", "[eax + ecx*4 + 0x10]", "[eax + ecx*8 + 0x12345]",
        "[ecx*4 + 0x10]",
        "[esp]", "[esp + 8]", "[esp + ecx*4 + 8]",
        "[ebp]", "[ebp + 8]", "[ebp - 8]",
        "[0x1234]",
        # 16-bit addressing override (0x67) in 32-bit mode
        "[bx + si]", "[bp + di + 8]",
        # Segment overrides
        "[fs:eax + 8]", "[gs:0x14]", "[es:ebx]",
    ]
    for am in addr32:
        add("addr_mode", "mov", 32, f"mov edx, {am}")

    # 16-bit addressing modes
    addr16 = [
        "[bx + si]", "[bx + di]", "[bp + si]", "[bp + di]",
        "[si]", "[di]", "[bp]", "[bx]",
        "[bx + si + 0x10]", "[bx + di - 0x10]", "[bp + si + 0x1234]", "[bp + 8]",
        "[0x1234]",
        # 32-bit addressing override (0x67) in 16-bit mode
        "[eax]", "[eax + ecx*4 + 8]",
        # Segment overrides
        "[es:bx + si]", "[ds:0x100]", "[ss:bp + 4]",
    ]
    for am in addr16:
        add("addr_mode", "mov", 16, f"mov dx, {am}")

    # -----------------------------------------------------------------------
    # 17. Prefixes: LOCK on legal memory-dest instructions
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        sk = {16: "word", 32: "dword", 64: "qword"}[bits]
        r = {16: "cx", 32: "ecx", 64: "rcx"}[bits]
        for op in ("add", "adc", "and", "or", "sbb", "sub", "xor"):
            add("prefix", f"lock_{op}", bits, f"lock {op} {m}, {r}")
            add("prefix", f"lock_{op}", bits, f"lock {op} {sk} {m}, 1")
        for op in ("inc", "dec", "not", "neg"):
            add("prefix", f"lock_{op}", bits, f"lock {op} {sk} {m}")
        for op in ("bts", "btr", "btc"):
            add("prefix", f"lock_{op}", bits, f"lock {op} {m}, {r}")
            add("prefix", f"lock_{op}", bits, f"lock {op} {sk} {m}, 3")
        add("prefix", "lock_xadd", bits, f"lock xadd {m}, {r}")
        add("prefix", "lock_cmpxchg", bits, f"lock cmpxchg {m}, {r}")
        add("prefix", "lock_xchg", bits, f"lock xchg {m}, {r}")
        add("prefix", "lock_cmpxchg8b", bits, f"lock cmpxchg8b qword {m}")
        if bits == 64:
            add("prefix", "lock_cmpxchg16b", 64, f"lock cmpxchg16b oword {m}",
                llvm=f"lock cmpxchg16b xmmword ptr {m}")

    # -----------------------------------------------------------------------
    # 18. Invalid forms (MUST be rejected with non-zero exit)
    # -----------------------------------------------------------------------
    # Mem-to-mem
    for bits in (16, 32, 64):
        m = mem_for(bits)
        add_inv("inv_mem2mem", bits, f"add {m}, {m}", "mem-to-mem add")
        add_inv("inv_mem2mem", bits, f"mov {m}, {m}", "mem-to-mem mov")
        add_inv("inv_mem2mem", bits, f"cmp {m}, {m}", "mem-to-mem cmp")
        add_inv("inv_mem2mem", bits, f"xchg {m}, {m}", "mem-to-mem xchg")

    # AH/BH/CH/DH with REX-requiring operands (64-bit)
    add_inv("inv_rex_hi8", 64, "mov ah, r8b", "AH with REX.B/R register")
    add_inv("inv_rex_hi8", 64, "mov r8b, bh", "BH with REX.R register")
    add_inv("inv_rex_hi8", 64, "add ch, spl", "CH with REX-only SPL")
    add_inv("inv_rex_hi8", 64, "xor dh, dil", "DH with REX-only DIL")
    add_inv("inv_rex_hi8", 64, "mov [r8], ah", "AH with REX.B memory base")
    add_inv("inv_rex_hi8", 64, "add [rax + r9], bh", "BH with REX.X memory index")

    # RSP/ESP as SIB index
    add_inv("inv_sib", 64, "mov rax, [rax + rsp*2]", "rsp as scaled index")
    add_inv("inv_sib", 64, "mov rax, [rsp + rsp]", "rsp as index with rsp base")
    add_inv("inv_sib", 32, "mov eax, [eax + esp*4]", "esp as scaled index")
    add_inv("inv_sib", 32, "mov eax, [esp + esp]", "esp as index with esp base")

    # Invalid scale
    add_inv("inv_scale", 64, "mov rax, [rax + rcx*3]", "scale 3 invalid")
    add_inv("inv_scale", 64, "mov rax, [rax + rcx*5]", "scale 5 invalid")
    add_inv("inv_scale", 64, "mov rax, [rax + rcx*16]", "scale 16 invalid")
    add_inv("inv_scale", 32, "mov eax, [eax + ecx*3]", "scale 3 invalid (32-bit)")

    # Operand size mismatch
    add_inv("inv_size", 64, "add rax, eax", "64-bit vs 32-bit")
    add_inv("inv_size", 64, "mov eax, ax", "32-bit vs 16-bit")
    add_inv("inv_size", 64, "mov ax, al", "16-bit vs 8-bit")
    add_inv("inv_size", 64, "cmp r8d, r9w", "32-bit vs 16-bit ext")
    add_inv("inv_size", 64, "xchg eax, ax", "xchg size mismatch")
    add_inv("inv_size", 32, "add eax, bx", "32-bit vs 16-bit (32-bit mode)")
    add_inv("inv_size", 16, "mov ax, bl", "16-bit vs 8-bit (16-bit mode)")

    # Immediate too wide
    add_inv("inv_imm", 64, "mov al, 0x100", "imm8 overflow")
    add_inv("inv_imm", 64, "add al, 0x200", "imm8 overflow in add")
    add_inv("inv_imm", 64, "mov ax, 0x10000", "imm16 overflow")
    add_inv("inv_imm", 64, "mov eax, 0x100000000", "imm32 overflow")
    add_inv("inv_imm", 64, "int 0x100", "int imm8 overflow")
    add_inv("inv_imm", 64, "ret 0x10000", "ret imm16 overflow")
    add_inv("inv_imm", 64, "shl rax, 0x100", "shift imm8 overflow")

    # 64-bit-only forms in 16/32-bit mode
    for b in (16, 32):
        add_inv("inv_mode64_in_32", b, "mov rax, rbx", f"64-bit reg in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "add r8d, r9d", f"r8d in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "mov spl, dil", f"spl/dil in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "movsxd rax, eax", f"movsxd in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "cdqe", f"cdqe in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "cqo", f"cqo in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "iretq", f"iretq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "swapgs", f"swapgs in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "pushfq", f"pushfq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "popfq", f"popfq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "movsq", f"movsq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "stosq", f"stosq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "lodsq", f"lodsq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "rdfsbase rax", f"rdfsbase in {b}-bit mode")

    # Forms invalid in 64-bit mode
    for s in (
        "push cs", "push ds", "push es", "push ss",
        "pop ds", "pop es", "pop ss",
        "into",
        "push eax", "pop eax",
        "pushfd", "popfd",
        "jmp 0x1234:0x5678", "call 0x1234:0x5678",
    ):
        add_inv("inv_in_64", 64, s, f"illegal in 64-bit mode: {s}")

    # LOCK on non-lockable or register-destination forms
    for s in (
        "lock mov [rax], rbx",
        "lock lea rax, [rbx]",
        "lock nop",
        "lock push qword [rax]",
        "lock add rax, rbx",
        "lock inc rax",
        "lock neg rax",
        "lock xadd rax, rbx",
        "lock cmpxchg rax, rbx",
        "lock bt qword [rax], 3",
        "lock bts rax, 3",
    ):
        add_inv("inv_lock", 64, s, f"illegal lock: {s}")

    # Invalid operand classes / widths
    for s, why in (
        ("mov cs, ax", "mov to CS illegal"),
        ("pop cs", "pop CS illegal"),
        ("lea rax, rbx", "lea src must be mem"),
        ("bswap al", "bswap 8-bit illegal"),
        ("bswap ax", "bswap 16-bit undefined/illegal"),
        ("setz eax", "setcc requires 8-bit operand"),
        ("imul al, bl", "imul 2-op requires 16/32/64-bit"),
        ("push al", "push 8-bit illegal"),
        ("pop al", "pop 8-bit illegal"),
        ("bt al, bl", "bt 8-bit illegal"),
        ("bsf al, bl", "bsf 8-bit illegal"),
        ("add [rax], 1", "ambiguous memory size"),
        ("mov [rax], 0", "ambiguous memory size"),
        ("inc [rax]", "ambiguous memory size"),
        ("not [rax]", "ambiguous memory size"),
        ("shl [rax], 1", "ambiguous memory size"),
    ):
        add_inv("inv_operand", 64, s, why)

    return cases, invalids


# ---------------------------------------------------------------------------
# Runner with batching + bisection
# ---------------------------------------------------------------------------

@dataclass
class Failure:
    kind: str  # "encode", "dis", "roundtrip", "invalid_accepted", "oracle_err"
    category: str
    bits: int
    ky_asm: str
    detail: str


def check_single_case(c: Case, tmpdir: str, llvm_expected: Optional[bytes]) -> Optional[Failure]:
    # 1. Get oracle bytes if not already provided
    llvm_src = c.llvm_asm if c.llvm_asm is not None else ky_to_intel_ptr(c.ky_asm)
    if llvm_expected is None:
        llvm_expected, lerr = llvm_assemble_one(c.bits, llvm_src)
        if llvm_expected is None:
            # Try GNU as as fallback oracle
            gas_src = c.gas_asm if c.gas_asm is not None else llvm_src
            gas_b, gerr = gas_assemble_one(c.bits, gas_src)
            if gas_b is None:
                return Failure("oracle_err", c.category, c.bits, c.ky_asm,
                               f"llvm-mc: {lerr} | gas: {gerr}")
            llvm_expected = gas_b

    # 2. Assemble with Kyogre
    ky_bytes, kerr = kyogre_assemble(c.bits, [c.ky_asm], tmpdir, "one")
    if ky_bytes is None:
        return Failure("encode", c.category, c.bits, c.ky_asm,
                       f"kyogre rejected valid form: {kerr} (oracle={llvm_expected.hex()})")

    # 3. Compare bytes against llvm-mc; if mismatch, also check GNU as
    oracle_bytes = llvm_expected
    if ky_bytes != llvm_expected:
        if c.note == "explicit_cd03" and ky_bytes == b"\xcd\x03":
            # Intel SDM Vol. 2A: `int 3` = CD 03 (explicit INT imm8, NASM convention);
            # `int3` = CC (tested separately).
            oracle_bytes = ky_bytes
        else:
            gas_src = c.gas_asm if c.gas_asm is not None else llvm_src
            gas_b, gerr = gas_assemble_one(c.bits, gas_src)
            if gas_b is not None and ky_bytes == gas_b:
                # Matches GNU as (documented oracle disagreement; e.g. mov ds, ax or ljmp fword)
                oracle_bytes = gas_b
            else:
                gas_info = f" gas={gas_b.hex()}" if gas_b is not None else f" gas_err={gerr}"
                return Failure(
                    "encode", c.category, c.bits, c.ky_asm,
                    f"ky={ky_bytes.hex()} != llvm={llvm_expected.hex()}{gas_info}"
                )

    # 4. Disassembly + round-trip check on oracle bytes
    if not c.skip_dis and len(oracle_bytes) > 0:
        dis_src, derr = kyogre_disasm(c.bits, oracle_bytes, tmpdir, "dis1")
        if dis_src is None:
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"kyogre dis failed on {oracle_bytes.hex()}: {derr}")
        # Check for unknown `db 0x...` lines
        dis_lines = [ln.strip() for ln in dis_src.splitlines()
                     if ln.strip() and not ln.strip().startswith(";") and not ln.strip().lower().startswith("bits ")]
        if any(re.match(r"^(db|byte)\s+0x", ln, re.I) for ln in dis_lines):
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"kyogre dis emitted raw byte(s) for {oracle_bytes.hex()}: {dis_lines}")
        # Round-trip re-assemble
        rt_bytes, rerr = kyogre_assemble(c.bits, dis_lines, tmpdir, "rt1")
        if rt_bytes is None:
            return Failure("roundtrip", c.category, c.bits, c.ky_asm,
                           f"re-assemble failed on {dis_lines}: {rerr} (orig={oracle_bytes.hex()})")
        if rt_bytes != oracle_bytes:
            # Allow alternate encoding on roundtrip ONLY if llvm-mc disassembles both to identical insn
            d_orig = llvm_disasm(c.bits, oracle_bytes)
            d_rt = llvm_disasm(c.bits, rt_bytes)
            if d_orig is None or d_orig != d_rt:
                return Failure("roundtrip", c.category, c.bits, c.ky_asm,
                               f"rt={rt_bytes.hex()} != orig={oracle_bytes.hex()} (dis={dis_lines})")
    elif c.has_label and len(oracle_bytes) > 0:
        # Also verify disasm does not emit raw bytes for branch/loop snippets and round-trips cleanly
        dis_src, derr = kyogre_disasm(c.bits, oracle_bytes, tmpdir, "dis_lbl")
        if dis_src is None:
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"kyogre dis failed on snippet {oracle_bytes.hex()}: {derr}")
        dis_lines = [ln.strip() for ln in dis_src.splitlines()
                     if ln.strip() and not ln.strip().startswith(";") and not ln.strip().lower().startswith("bits ")]
        if any(re.match(r"^(db|byte)\s+0x", ln, re.I) for ln in dis_lines):
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"kyogre dis emitted raw byte(s) for snippet {oracle_bytes.hex()}: {dis_lines}")
    return None


def run_batch_with_bisect(
    bits: int,
    batch: List[Case],
    tmpdir: str,
    failures: List[Failure],
) -> int:
    """Run a batch of single-line (no-label) cases. Returns count of cases processed."""
    if not batch:
        return 0
    llvm_lines = [c.llvm_asm if c.llvm_asm is not None else ky_to_intel_ptr(c.ky_asm) for c in batch]
    llvm_res = llvm_assemble_batch(bits, llvm_lines)

    if llvm_res is not None and all(b is not None for b in llvm_res):
        expected_all = b"".join(llvm_res)  # type: ignore[arg-type]
        ky_all, _ = kyogre_assemble(bits, [c.ky_asm for c in batch], tmpdir, "batch")
        if ky_all == expected_all:
            # Encoding passed for entire batch! Now test batch dis + roundtrip!
            dis_src, derr = kyogre_disasm(bits, expected_all, tmpdir, "batch_dis")
            if dis_src is not None:
                dis_lines = [
                    ln.strip() for ln in dis_src.splitlines()
                    if ln.strip() and not ln.strip().startswith(";")
                    and not ln.strip().lower().startswith("bits ")
                ]
                has_db = any(re.match(r"^(db|byte)\s+0x", ln, re.I) for ln in dis_lines)
                if not has_db:
                    rt_all, _ = kyogre_assemble(bits, dis_lines, tmpdir, "batch_rt")
                    if rt_all == expected_all:
                        return len(batch)

    # Mismatch or error -> bisect!
    if len(batch) == 1:
        exp = llvm_res[0] if (llvm_res is not None and len(llvm_res) == 1) else None
        fail = check_single_case(batch[0], tmpdir, exp)
        if fail is not None:
            failures.append(fail)
        return 1

    mid = len(batch) // 2
    run_batch_with_bisect(bits, batch[:mid], tmpdir, failures)
    run_batch_with_bisect(bits, batch[mid:], tmpdir, failures)
    return len(batch)


def main() -> int:
    ap = argparse.ArgumentParser(description="Kyogre x86 GP ISA audit harness")
    ap.add_argument("--full", action="store_true", help="Run exhaustive mode")
    ap.add_argument("--quick", action="store_true", help="Run quick mode (default)")
    ap.add_argument("--category", type=str, default="", help="Filter by category substring")
    ap.add_argument("--bits", type=int, default=0, help="Filter by CPU mode (16/32/64)")
    ap.add_argument("--max-show", type=int, default=80, help="Max failures to print")
    ap.add_argument("--summary-only", action="store_true", help="Print counts per category only")
    args = ap.parse_args()

    cases, invalids = gen_cases(full=args.full)
    if args.category:
        cases = [c for c in cases if args.category in c.category or args.category in c.mnemonic]
        invalids = [c for c in invalids if args.category in c.category]
    if args.bits:
        cases = [c for c in cases if c.bits == args.bits]
        invalids = [c for c in invalids if c.bits == args.bits]

    failures: List[Failure] = []
    with tempfile.TemporaryDirectory(prefix="ky_isa_x86_gp_") as tmpdir:
        # Group single-line no-label cases by bits for batching
        for bits in (16, 32, 64):
            batchable = [c for c in cases if c.bits == bits and not c.has_label and not c.skip_dis]
            BATCH_SIZE = 128
            for i in range(0, len(batchable), BATCH_SIZE):
                run_batch_with_bisect(bits, batchable[i:i + BATCH_SIZE], tmpdir, failures)

            # Label / snippet cases individually
            snippets = [c for c in cases if c.bits == bits and (c.has_label or c.skip_dis)]
            for c in snippets:
                fail = check_single_case(c, tmpdir, None)
                if fail is not None:
                    failures.append(fail)

        # Invalid cases (must be rejected with non-zero exit)
        inv_pass = 0
        for ic in invalids:
            out_bytes, err = kyogre_assemble(ic.bits, [ic.ky_asm], tmpdir, "inv")
            if out_bytes is not None:
                failures.append(Failure(
                    "invalid_accepted", ic.category, ic.bits, ic.ky_asm,
                    f"expected rejection ({ic.reason}), but assembled to {out_bytes.hex()}"
                ))
            else:
                inv_pass += 1

    # Summary
    total_valid = len(cases)
    total_inv = len(invalids)
    by_kind: Dict[str, int] = {}
    by_cat: Dict[str, int] = {}
    for f in failures:
        by_kind[f.kind] = by_kind.get(f.kind, 0) + 1
        by_cat[f.category] = by_cat.get(f.category, 0) + 1

    valid_failed = sum(1 for f in failures if f.kind != "invalid_accepted")
    valid_passed = total_valid - valid_failed
    print(f"=== x86 GP ISA Audit ({'FULL' if args.full else 'QUICK'}) ===")
    print(f"Valid forms:   {valid_passed}/{total_valid} passed ({valid_failed} failed)")
    print(f"Invalid forms: {inv_pass}/{total_inv} rejected ({total_inv - inv_pass} wrongly accepted)")
    if by_kind:
        print("Failures by kind:", ", ".join(f"{k}={v}" for k, v in sorted(by_kind.items())))
        print("Failures by category:", ", ".join(f"{k}={v}" for k, v in sorted(by_cat.items())))

    if not args.summary_only and failures:
        print(f"\n--- First {min(len(failures), args.max_show)} failures ---")
        for f in failures[:args.max_show]:
            asm_disp = f.ky_asm.replace("\n", " ; ")
            if len(asm_disp) > 60:
                asm_disp = asm_disp[:57] + "..."
            print(f"[{f.kind}] ({f.bits}b, {f.category}) `{asm_disp}` -> {f.detail}")

    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
