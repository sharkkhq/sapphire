#!/usr/bin/env python3
"""Data-driven x86 general-purpose (16/32/64-bit) ISA audit harness for Sapphire.

Enumerates instruction forms x operand widths x addressing modes x CPU modes,
checks:
  1. Encoding parity against llvm-mc (primary) and GNU as (secondary).
  2. Decoding parity via `sapphire disasm` on oracle-produced bytes.
  3. Round-trip parity (`sapphire disasm --format asm` -> `sapphire build` == oracle bytes).
  4. Explicit rejection of architecturally invalid instruction forms.

Uses batched invocations with binary-search bisection on failure for speed.
"""

from __future__ import annotations

import argparse
import os
import random
import re
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Sequence, Set, Tuple

from x86_accept import (
    AcceptStats,
    BaseForm,
    default_adjudicator,
    ky_to_oracle_intel,
    run_differential_acceptance,
)


SAPPHIRE_BIN = "./sapphire"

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
    ky_asm: str               # Sapphire Intel syntax (single instruction or small snippet)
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
    """Convert Sapphire NASM-style syntax to llvm-mc / GNU as Intel syntax."""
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


def sapphire_assemble(bits: int, lines: Sequence[str], tmpdir: str, tag: str = "a") -> Tuple[Optional[bytes], str]:
    src = os.path.join(tmpdir, f"{tag}.asm")
    out = os.path.join(tmpdir, f"{tag}.bin")
    with open(src, "w") as f:
        f.write(f"bits {bits}\n")
        for ln in lines:
            f.write(ln + "\n")
    rc, stdout, stderr = run_cmd([SAPPHIRE_BIN, "build", "--target", "x86", src, "-o", out])
    if rc != 0:
        return None, (stderr or stdout).strip()
    with open(out, "rb") as f:
        return f.read(), ""


def sapphire_disasm(bits: int, data: bytes, tmpdir: str, tag: str = "d") -> Tuple[Optional[str], str]:
    inp = os.path.join(tmpdir, f"{tag}.bin")
    out = os.path.join(tmpdir, f"{tag}.asm")
    with open(inp, "wb") as f:
        f.write(data)
    rc, stdout, stderr = run_cmd(
        [SAPPHIRE_BIN, "disasm", "--target", "x86", "--bits", str(bits), "--format", "asm", inp, "-o", out]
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


def llvm_disasm_batch(bits: int, blobs: List[bytes]) -> Optional[List[str]]:
    """Disassemble concatenated oracle-valid instruction bytes via llvm-mc."""
    if not blobs:
        return []
    triple = LLVM_TRIPLE[bits]
    all_bytes = b"".join(blobs)
    hex_str = " ".join(f"0x{b:02x}" for b in all_bytes)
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
    if len(lines) != len(blobs):
        return None
    return lines


# ---------------------------------------------------------------------------
# Disassembly text-parity normalization (explicit & documented)
# ---------------------------------------------------------------------------

_SIZE_WORDS = ("byte", "word", "dword", "fword", "qword", "tword", "oword", "xmmword")

_MNEM_CANON = {
    "retn": "ret",
    "icebp": "int1",
    "sal": "shl",
    "xlat": "xlatb",
    "repe": "rep",
    "repz": "rep",
    "repnz": "repne",
    "jz": "je", "jnz": "jne", "jc": "jb", "jnae": "jb",
    "jnc": "jae", "jnb": "jae", "jna": "jbe", "jnbe": "ja",
    "jpe": "jp", "jpo": "jnp", "jnge": "jl", "jnl": "jge",
    "jng": "jle", "jnle": "jg",
    "setz": "sete", "setnz": "setne", "setc": "setb", "setnae": "setb",
    "setnc": "setae", "setnb": "setae", "setna": "setbe", "setnbe": "seta",
    "setpe": "setp", "setpo": "setnp", "setnge": "setl", "setnl": "setge",
    "setng": "setle", "setnle": "setg",
    "cmovz": "cmove", "cmovnz": "cmovne", "cmovc": "cmovb", "cmovnae": "cmovb",
    "cmovnc": "cmovae", "cmovnb": "cmovae", "cmovna": "cmovbe", "cmovnbe": "cmova",
    "cmovpe": "cmovp", "cmovpo": "cmovnp", "cmovnge": "cmovl", "cmovnl": "cmovge",
    "cmovng": "cmovle", "cmovnle": "cmovg",
    "loopz": "loope", "loopnz": "loopne",
    "movabs": "mov",
}


def _norm_int_tok(m: re.Match) -> str:
    s = m.group(0).lower()
    neg = s.startswith("-")
    core = s[1:] if neg else s
    val = int(core, 16) if core.startswith("0x") else int(core, 10)
    if neg:
        val = -val
    # Canonicalize small negative / signed representation consistently
    if val < 0:
        return f"-0x{-val:x}"
    return f"0x{val:x}"


def _norm_operand(op: str, strip_mem_size: bool = False) -> str:
    s = op.strip().lower()
    # Strip `ptr` and `short`/`near` hints
    s = re.sub(r"\bptr\b", "", s)
    s = re.sub(r"\b(short|near)\b", "", s)
    # Normalize xmmword -> oword
    s = re.sub(r"\bxmmword\b", "oword", s)
    if strip_mem_size:
        s = re.sub(r"\b(byte|word|dword|fword|qword|tword|oword|yword|ymmword|zword|zmmword)\b", "", s)
    # Collapse whitespace
    s = re.sub(r"\s+", " ", s).strip()
    # Normalize seg:[expr] -> [seg:expr]
    s = re.sub(r"\b([cdefgs]s)\s*:\s*\[([^\]]+)\]", r"[\1:\2]", s)
    # Inside [...], normalize spacing, scale*reg -> reg*scale, and + -N -> - N
    def _norm_mem(mm: re.Match) -> str:
        inner = mm.group(1).strip()
        # Separate optional seg:
        seg = ""
        sm = re.match(r"^([cdefgs]s)\s*:\s*(.*)$", inner)
        if sm:
            seg = sm.group(1) + ":"
            inner = sm.group(2).strip()
        # Normalize `4*rcx` -> `rcx*4`
        inner = re.sub(r"\b([1248])\s*\*\s*([a-z0-9]+)\b", r"\2*\1", inner)
        # Remove `*1`
        inner = re.sub(r"\*1\b", "", inner)
        # Normalize integers inside memory expr
        inner = re.sub(r"(?<![a-z0-9_])(?:0x[0-9a-f]+|\d+)(?![a-z0-9_])", _norm_int_tok, inner)
        # Normalize +/- spacing (keep leading unary `-0x...` attached when no base/index precedes it)
        inner = re.sub(r"\s*\+\s*", " + ", inner)
        inner = re.sub(r"\s*-\s*", " - ", inner)
        inner = re.sub(r"^\s*-\s+", "-", inner)
        inner = inner.replace("+ -0x", "- 0x")
        # Remove `+ 0x0` or `- 0x0` when there is a base/index
        inner = re.sub(r"\s*[+-]\s*0x0$", "", inner)
        inner = re.sub(r"\s+", " ", inner).strip()
        return f"[{seg}{inner}]"

    s = re.sub(r"\[([^\]]+)\]", _norm_mem, s)
    # Normalize standalone immediate integers (not part of reg names like r8, r12d)
    if not s.startswith("["):
        s = re.sub(r"(?<![a-z0-9_])-?(?:0x[0-9a-f]+|\d+)(?![a-z0-9_])", _norm_int_tok, s)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def normalize_dis_line(line: str, bits: int = 64, insn_len: int = 0) -> str:
    """Normalize a single disassembly line for semantic text-parity comparison.

    Every rule here corresponds to a documented Sapphire-vs-LLVM formatting difference
    recorded in docs/isa-coverage/x86-gp.md.
    """
    s = line.strip().lower()
    s = re.sub(r"\s+", " ", s)
    # Handle prefixes (lock, rep, repe, repz, repne, repnz)
    pfx: List[str] = []
    while True:
        parts = s.split(" ", 1)
        head = parts[0]
        if head in ("lock", "rep", "repe", "repz", "repne", "repnz"):
            pfx.append(_MNEM_CANON.get(head, head))
            s = parts[1].strip() if len(parts) > 1 else ""
        else:
            break
    if not s:
        return " ".join(pfx)
    # Split mnemonic and operands
    parts = s.split(" ", 1)
    mnem = parts[0]
    rest = parts[1].strip() if len(parts) > 1 else ""

    # Handle `jmp far` / `call far` -> `ljmp` / `lcall`
    if mnem == "jmp" and rest.startswith("far "):
        mnem = "ljmp"
        rest = rest[4:].strip()
    elif mnem == "call" and rest.startswith("far "):
        mnem = "lcall"
        rest = rest[4:].strip()

    # Handle `jmp seg:off` / `call seg:off` <-> `ljmp seg, off` / `lcall seg, off`
    if mnem in ("jmp", "call") and ":" in rest and "[" not in rest:
        mnem = "l" + mnem
        seg_s, off_s = rest.split(":", 1)
        rest = f"{seg_s.strip()}, {off_s.strip()}"

    # Canonicalize mode-dependent flag/iret/pusha/popa/dt aliases
    if mnem in ("iret", "iretw", "iretd", "iretq"):
        if (bits == 16 and mnem == "iretw") or (bits in (32, 64) and mnem == "iretd"):
            mnem = "iret"
    elif mnem in ("pushf", "pushfw", "pushfd", "pushfq"):
        if (bits == 16 and mnem == "pushfw") or (bits == 32 and mnem == "pushfd") or (bits == 64 and mnem == "pushfq"):
            mnem = "pushf"
    elif mnem in ("popf", "popfw", "popfd", "popfq"):
        if (bits == 16 and mnem == "popfw") or (bits == 32 and mnem == "popfd") or (bits == 64 and mnem == "popfq"):
            mnem = "popf"
    elif mnem in ("pusha", "pushaw", "pushad", "pushal"):
        if mnem == "pushal":
            mnem = "pushad"
        if (bits == 16 and mnem == "pushaw") or (bits == 32 and mnem == "pushad"):
            mnem = "pusha"
    elif mnem in ("popa", "popaw", "popad", "popal"):
        if mnem == "popal":
            mnem = "popad"
        if (bits == 16 and mnem == "popaw") or (bits == 32 and mnem == "popad"):
            mnem = "popa"
    elif mnem in ("sgdtw", "sgdtd"):
        mnem = "sgdt"
    elif mnem in ("sidtw", "sidtd"):
        mnem = "sidt"
    elif mnem in ("lgdtw", "lgdtd"):
        mnem = "lgdt"
    elif mnem in ("lidtw", "lidtd"):
        mnem = "lidt"

    mnem = _MNEM_CANON.get(mnem, mnem)

    # Zero-operand string mnemonics: LLVM prints explicit operands (`movsb byte ptr es:[di], ...`)
    if re.match(r"^(movs|stos|lods|cmps|scas|ins|outs)[bwdq]?$", mnem) and rest:
        if mnem[-1] not in "bwdq":
            sz_sfx = "b"
            if "qword" in rest:
                sz_sfx = "q"
            elif "dword" in rest:
                sz_sfx = "d"
            elif "word" in rest:
                sz_sfx = "w"
            mnem = mnem + sz_sfx
        rest = ""
    elif mnem == "xlatb" and rest:
        rest = ""

    # Normalize operands
    if rest:
        raw_ops = [o.strip() for o in rest.split(",")]
        has_reg = any(
            "[" not in o and not re.match(r"^-?(?:0x[0-9a-f]+|\d+)$", o.strip())
            and not re.match(r"^(short|near|far)\b", o.strip())
            for o in raw_ops
        )
        strip_sz = has_reg and mnem not in ("movzx", "movsx", "movsxd", "crc32")
        if mnem in ("sgdt", "sidt", "lgdt", "lidt", "invlpg", "clflush", "clflushopt", "clwb",
                    "cmpxchg8b", "cmpxchg16b", "invpcid", "invept", "invvpid", "bound",
                    "lds", "les", "lfs", "lgs", "lss", "ljmp", "lcall", "lea",
                    "vmxon", "vmclear", "vmptrld", "vmptrst", "rstorssp", "clrssbsy",
                    "movdir64b", "enqcmd", "enqcmds",
                    "fxsave", "fxrstor", "xsave", "xrstor", "xsaveopt",
                    "xsavec", "xsaves", "xrstors"):
            strip_sz = True
        norm_ops = [_norm_operand(o, strip_mem_size=strip_sz) for o in raw_ops]
        # Shift/rotate by 1: Sapphire emits explicit `, 0x1`, LLVM omits `, 1`
        if mnem in ("rol", "ror", "rcl", "rcr", "shl", "shr", "sar") and len(norm_ops) == 1:
            norm_ops.append("0x1")
        # Normalize `[ds:...]` -> `[...]` in 64-bit mode (DS is ignored in 64-bit mode)
        if bits == 64:
            for i, op in enumerate(norm_ops):
                norm_ops[i] = re.sub(r"\[ds:", "[", op)
        # Convert Sapphire `[rel 0xTARGET]` / `[seg:rel 0xTARGET]` to `[rip +/- 0xDISP]` using exact insn_len (at PC=0)
        if insn_len > 0:
            def _rel_to_rip(rm: re.Match) -> str:
                seg = rm.group(1) or ""
                tgt = int(rm.group(2), 16)
                if tgt >= (1 << 63):
                    tgt -= (1 << 64)
                disp = tgt - insn_len
                if disp == 0:
                    return f"[{seg}rip]"
                if disp > 0:
                    return f"[{seg}rip + 0x{disp:x}]"
                return f"[{seg}rip - 0x{-disp:x}]"
            for i, op in enumerate(norm_ops):
                norm_ops[i] = re.sub(r"\[([cdefgs]s:)?rel\s+(0x[0-9a-f]+)\]", _rel_to_rip, op)
                norm_ops[i] = re.sub(r"\[([cdefgs]s:)?eip\b", r"[\1rip", norm_ops[i])
        # Canonicalize commutative operand order for `test` (m,r) and `xchg` (r,r / m,r)
        if mnem == "test" and len(norm_ops) == 2:
            if norm_ops[0].startswith("[") and not norm_ops[1].startswith("[") and not norm_ops[1].startswith("0x") and not norm_ops[1].startswith("-0x"):
                norm_ops = [norm_ops[1], norm_ops[0]]
        elif mnem == "xchg" and len(norm_ops) == 2:
            norm_ops = sorted(norm_ops)
        # For `aam 0xa` / `aad 0xa`, canonicalize to `aam` / `aad`
        if mnem in ("aam", "aad") and norm_ops == ["0xa"]:
            norm_ops = []
        # For signed-extended 64-bit immediates
        if len(norm_ops) >= 2 and norm_ops[-1].startswith("0x") and len(norm_ops[-1]) >= 10:
            v = int(norm_ops[-1], 16)
            if v >= (1 << 63):
                norm_ops[-1] = f"-0x{(1 << 64) - v:x}"
        rest = ", ".join(norm_ops)

    out = " ".join(pfx + ([mnem] if not rest else [f"{mnem} {rest}"]))
    return out


def dis_text_matches(ky_line: str, llvm_line: str, bits: int, insn_len: int = 0) -> bool:
    """Compare normalized Sapphire disassembly line against llvm-mc disassembly line."""
    nk = normalize_dis_line(ky_line, bits, insn_len=insn_len)
    nl = normalize_dis_line(llvm_line, bits, insn_len=insn_len)
    if nk == nl:
        return True
    # Documented LLVM 23 quirks vs Intel SDM:
    # 1. 16-bit 98/99: LLVM i386-code16 prints cwde/cdq; Intel SDM & objdump -m i8086 confirm cbw/cwd
    if bits == 16 and ((nk == "cbw" and nl == "cwde") or (nk == "cwd" and nl == "cdq")):
        return True
    # 1b. mcommit (F3 0F 01 FA): LLVM 23 lacks mcommit and prints monitorx; AMD APM & GNU objdump confirm mcommit
    if nk == "mcommit" and nl == "monitorx":
        return True
    # 1c. 16-bit vmclear (66 0F C7 /6): LLVM 23 i386-code16 prints vmptrld; Intel SDM & GNU objdump confirm vmclear
    if bits == 16 and nk.startswith("vmclear ") and nl == "vmptrld " + nk[8:]:
        return True
    # 2. Far indirect FF /5 and FF /3: LLVM/objdump omit `far` (`jmp [esi]` / `jmp fword [rsi]` vs Sapphire `jmp far [esi]`)
    if (nk.startswith("ljmp [") and (nl == nk[1:] or re.sub(r"\b(dword|fword|tword) ", "", nl) == nk[1:])) or \
       (nk.startswith("lcall [") and (nl == nk[1:] or re.sub(r"\b(dword|fword|tword) ", "", nl) == nk[1:])):
        return True
    # 3. `mov sreg, r16` (8E /r without 66): LLVM prints `mov ds, eax`, Sapphire prints `mov ds, ax`
    if nk.startswith("mov ") and nl.startswith("mov "):
        m1 = re.match(r"^mov ([cdefgs]s), ([a-z0-9]+)$", nk)
        m2 = re.match(r"^mov ([cdefgs]s), e([a-z0-9]+)$", nl)
        if m1 and m2 and m1.group(1) == m2.group(1) and m1.group(2) == m2.group(2):
            return True
    # 4. `lar/lsl r32/r64, r32/r64/r16`: LLVM prints 16-bit src reg (`lar rax, cx`), Sapphire prints `lar rax, rcx`
    if (nk.startswith("lar ") and nl.startswith("lar ")) or (nk.startswith("lsl ") and nl.startswith("lsl ")):
        m1 = re.match(r"^(lar|lsl) ([a-z0-9]+), [er]([a-z0-9]+)$", nk)
        m2 = re.match(r"^(lar|lsl) ([a-z0-9]+), ([a-z0-9]+)$", nl)
        if m1 and m2 and m1.group(1) == m2.group(1) and m1.group(2) == m2.group(2) and m1.group(3) == m2.group(3):
            return True
    # 5. Signed vs unsigned immediate equivalence for 8/16/32/64-bit immediates (incl. inside `[seg:addr]`)
    toks_k = re.split(r"([,\s\[\]:]+)", nk)
    toks_l = re.split(r"([,\s\[\]:]+)", nl)
    if len(toks_k) == len(toks_l):
        ok = True
        for tk, tl in zip(toks_k, toks_l):
            if tk == tl:
                continue
            if re.match(r"^-?0x[0-9a-f]+$", tk) and re.match(r"^-?0x[0-9a-f]+$", tl):
                vk = int(tk, 16)
                vl = int(tl, 16)
                if any((vk & m) == (vl & m) for m in (0xff, 0xffff, 0xffffffff, 0xffffffffffffffff)):
                    continue
            ok = False
            break
        if ok:
            return True
    return False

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
        # Additional SDM GP/system ops
        add("sys", "smsw", bits, "smsw ax")
        add("sys", "smsw", bits, "smsw eax")
        add("sys", "smsw", bits, f"smsw word {m}")
        add("sys", "lmsw", bits, "lmsw ax")
        add("sys", "lmsw", bits, f"lmsw word {m}")
        add("sys", "clflush", bits, f"clflush {m}")
        add("sys", "clflushopt", bits, f"clflushopt {m}")
        add("sys", "clwb", bits, f"clwb {m}")
        add("sys", "monitor", bits, "monitor")
        add("sys", "mwait", bits, "mwait")
        add("sys", "clac", bits, "clac")
        add("sys", "stac", bits, "stac")
        add("sys", "endbr64", bits, "endbr64")
        add("sys", "endbr32", bits, "endbr32")
        add("sys", "ud1", bits, "ud1 eax, ecx")
        add("sys", "ud1", bits, f"ud1 eax, {m}")
        if bits == 64:
            add("sys", "smsw", 64, "smsw rax")
            add("sys", "invpcid", 64, f"invpcid rax, oword {m}",
                llvm=f"invpcid rax, xmmword ptr {m}")
            add("sys", "rdpid", 64, "rdpid rax")
            add("sys", "rdpid", 64, "rdpid r11")
            add("sys", "ud1", 64, "ud1 rax, rcx")
        elif bits == 32:
            add("sys", "invpcid", 32, f"invpcid eax, oword {m}",
                llvm=f"invpcid eax, xmmword ptr {m}")
            add("sys", "rdpid", 32, "rdpid eax")
        # Far pointer loads: lfs, lgs, lss (all modes); lds, les (16/32-bit only)
        for mn in ("lfs", "lgs", "lss"):
            add("legacy", mn, bits, f"{mn} ax, {m}")
            add("legacy", mn, bits, f"{mn} eax, {m}")
            if bits == 64:
                add("legacy", mn, 64, f"{mn} rax, {m}")
        # xlat / xlatb (all modes)
        add("legacy", "xlatb", bits, "xlatb")
        add("legacy", "xlat", bits, "xlat", llvm="xlatb")
        # Legacy 16/32-bit-only instructions
        if bits in (16, 32):
            for mn in ("aaa", "aas", "daa", "das", "salc", "aam", "aad",
                       "pusha", "popa", "pushaw", "popaw", "pushad", "popad"):
                add("legacy", mn, bits, mn)
            add("legacy", "aam", bits, "aam 16")
            add("legacy", "aad", bits, "aad 16")
            add("legacy", "bound", bits, f"bound ax, {m}")
            add("legacy", "bound", bits, f"bound eax, {m}")
            add("legacy", "arpl", bits, "arpl cx, dx")
            add("legacy", "arpl", bits, f"arpl {m}, dx")
            for mn in ("lds", "les"):
                add("legacy", mn, bits, f"{mn} ax, {m}")
                add("legacy", mn, bits, f"{mn} eax, {m}")

    # -----------------------------------------------------------------------
    # 15b. BMI1 / BMI2 / ADX (32-bit and 64-bit, reg and mem)
    # -----------------------------------------------------------------------
    for bits in (32, 64):
        m = mem_for(bits)
        ws = [4, 8] if bits == 64 else [4]
        for w in ws:
            r1 = "eax" if w == 4 else "rax"
            r2 = "ecx" if w == 4 else "rcx"
            r3 = "edx" if w == 4 else "rdx"
            sk = SIZE_KW[w]
            # BMI1 2-op
            for mn in ("blsi", "blsmsk", "blsr"):
                add("bmi_adx", mn, bits, f"{mn} {r1}, {r2}")
                add("bmi_adx", mn, bits, f"{mn} {r1}, {sk} {m}")
            # BMI1/BMI2 3-op pattern A: r, r, r/m
            for mn in ("andn", "mulx", "pdep", "pext"):
                add("bmi_adx", mn, bits, f"{mn} {r1}, {r2}, {r3}")
                add("bmi_adx", mn, bits, f"{mn} {r1}, {r2}, {sk} {m}")
            # BMI1/BMI2 3-op pattern B: r, r/m, r
            for mn in ("bextr", "bzhi", "shlx", "sarx", "shrx"):
                add("bmi_adx", mn, bits, f"{mn} {r1}, {r2}, {r3}")
                add("bmi_adx", mn, bits, f"{mn} {r1}, {sk} {m}, {r3}")
            # BMI2 rorx r, r/m, imm8
            add("bmi_adx", "rorx", bits, f"rorx {r1}, {r2}, 5")
            add("bmi_adx", "rorx", bits, f"rorx {r1}, {sk} {m}, 7")
            # ADX
            for mn in ("adcx", "adox"):
                add("bmi_adx", mn, bits, f"{mn} {r1}, {r2}")
                add("bmi_adx", mn, bits, f"{mn} {r1}, {sk} {m}")
        if bits == 64:
            add("bmi_adx", "andn", 64, "andn r8, r9, r10")
            add("bmi_adx", "bextr", 64, "bextr r11, [r12 + r13*4 + 8], r14")
            add("bmi_adx", "rorx", 64, "rorx r15, r8, 13")
            add("bmi_adx", "adcx", 64, "adcx r8, r15")
            add("bmi_adx", "adox", 64, "adox r12, [r13 + 8]")

    # -----------------------------------------------------------------------
    # 15c. MOFFS short forms A0-A3 (all modes + address-size override + movabs)
    # -----------------------------------------------------------------------
    for bits in (16, 32):
        add("moffs", "mov", bits, "mov al, [0x1234]", llvm="mov al, byte ptr [0x1234]")
        add("moffs", "mov", bits, "mov ax, [0x1234]", llvm="mov ax, word ptr [0x1234]")
        add("moffs", "mov", bits, "mov eax, [0x1234]", llvm="mov eax, dword ptr [0x1234]")
        add("moffs", "mov", bits, "mov [0x1234], al", llvm="mov byte ptr [0x1234], al")
        add("moffs", "mov", bits, "mov [0x1234], ax", llvm="mov word ptr [0x1234], ax")
        add("moffs", "mov", bits, "mov [0x1234], eax", llvm="mov dword ptr [0x1234], eax")
        add("moffs", "mov", bits, "mov al, [fs:0x1234]", llvm="mov al, byte ptr fs:[0x1234]")
    # 64-bit movabs moffs64
    add("moffs", "movabs", 64, "movabs al, [0x1122334455667788]",
        llvm="movabs al, byte ptr [0x1122334455667788]")
    add("moffs", "movabs", 64, "movabs ax, [0x1122334455667788]",
        llvm="movabs ax, word ptr [0x1122334455667788]")
    add("moffs", "movabs", 64, "movabs eax, [0x1122334455667788]",
        llvm="movabs eax, dword ptr [0x1122334455667788]")
    add("moffs", "movabs", 64, "movabs rax, [0x1122334455667788]",
        llvm="movabs rax, qword ptr [0x1122334455667788]")
    add("moffs", "movabs", 64, "movabs [0x1122334455667788], al",
        llvm="movabs byte ptr [0x1122334455667788], al")
    add("moffs", "movabs", 64, "movabs [0x1122334455667788], rax",
        llvm="movabs qword ptr [0x1122334455667788], rax")
    add("moffs", "movabs", 64, "movabs rax, [gs:0x1122334455667788]",
        llvm="movabs rax, qword ptr gs:[0x1122334455667788]")

    # -----------------------------------------------------------------------
    # 15d. Kernel / Hypervisor System Extensions (VMX, SVM, TSX, CET, PKU, UINTR, etc.)
    # -----------------------------------------------------------------------
    for bits in (16, 32, 64):
        m = mem_for(bits)
        # Zero-op system extensions legal in all modes
        for mn in (
            "vmxoff", "vmlaunch", "vmresume", "vmcall", "vmfunc",
            "vmrun", "vmload", "vmsave", "vmmcall", "stgi", "clgi", "skinit", "invlpga",
            "xend", "xtest", "saveprevssp", "setssbsy",
            "rdpkru", "wrpkru", "wbnoinvd", "rsm", "serialize",
            "getsec", "invlpgb", "tlbsync", "rdpru", "mcommit", "clzero",
            "monitorx", "mwaitx",
        ):
            add("sys_hv", mn, bits, mn)
        # TSX xbegin / xabort / hreset
        add("sys_hv", "xbegin", bits, "xbegin L0\nnop\nL0:", llvm="xbegin L0\nnop\nL0:",
            has_label=True, skip_dis=True)
        add("sys_hv", "xabort", bits, "xabort 0x42")
        add("sys_hv", "hreset", bits, "hreset 0")
        # VMX 1-op mem
        for mn in ("vmxon", "vmclear", "vmptrld", "vmptrst"):
            add("sys_hv", mn, bits, f"{mn} qword {m}")
        # CET 1-op mem
        add("sys_hv", "rstorssp", bits, f"rstorssp {m}")
        add("sys_hv", "clrssbsy", bits, f"clrssbsy {m}")
        # CET 32-bit reg/mem & waitpkg
        add("sys_hv", "incsspd", bits, "incsspd eax")
        add("sys_hv", "rdsspd", bits, "rdsspd eax")
        add("sys_hv", "wrssd", bits, f"wrssd dword {m}, eax")
        add("sys_hv", "wrussd", bits, f"wrussd dword {m}, eax")
        add("sys_hv", "umwait", bits, "umwait eax")
        add("sys_hv", "tpause", bits, "tpause eax")
        add("sys_hv", "movdiri", bits, f"movdiri dword {m}, eax")
        if bits == 32:
            add("sys_hv", "vmread", 32, "vmread eax, ecx")
            add("sys_hv", "vmread", 32, f"vmread dword {m}, ecx")
            add("sys_hv", "vmwrite", 32, "vmwrite eax, ecx")
            add("sys_hv", "vmwrite", 32, f"vmwrite eax, dword {m}")
            add("sys_hv", "invept", 32, f"invept eax, oword {m}", llvm=f"invept eax, xmmword ptr {m}")
            add("sys_hv", "invvpid", 32, f"invvpid eax, oword {m}", llvm=f"invvpid eax, xmmword ptr {m}")
            add("sys_hv", "movdir64b", 32, f"movdir64b eax, {m}")
            add("sys_hv", "enqcmd", 32, f"enqcmd eax, {m}")
            add("sys_hv", "enqcmds", 32, f"enqcmds eax, {m}")
            add("sys_hv", "umonitor", 32, "umonitor eax")
            add("sys_hv", "vmrun", 32, "vmrun eax")
            add("sys_hv", "vmload", 32, "vmload eax")
            add("sys_hv", "vmsave", 32, "vmsave eax")
            add("sys_hv", "skinit", 32, "skinit eax")
            add("sys_hv", "invlpga", 32, "invlpga eax, ecx")
        elif bits == 64:
            add("sys_hv", "vmread", 64, "vmread rax, rcx")
            add("sys_hv", "vmread", 64, f"vmread qword {m}, rcx")
            add("sys_hv", "vmwrite", 64, "vmwrite rax, rcx")
            add("sys_hv", "vmwrite", 64, f"vmwrite rax, qword {m}")
            add("sys_hv", "invept", 64, f"invept rax, oword {m}", llvm=f"invept rax, xmmword ptr {m}")
            add("sys_hv", "invvpid", 64, f"invvpid rax, oword {m}", llvm=f"invvpid rax, xmmword ptr {m}")
            add("sys_hv", "incsspq", 64, "incsspq rax")
            add("sys_hv", "rdsspq", 64, "rdsspq rax")
            add("sys_hv", "wrssq", 64, f"wrssq qword {m}, rax")
            add("sys_hv", "wrussq", 64, f"wrussq qword {m}, rax")
            add("sys_hv", "movdiri", 64, f"movdiri qword {m}, rax")
            add("sys_hv", "movdir64b", 64, f"movdir64b rax, {m}")
            add("sys_hv", "enqcmd", 64, f"enqcmd rax, {m}")
            add("sys_hv", "enqcmds", 64, f"enqcmds rax, {m}")
            add("sys_hv", "umonitor", 64, "umonitor rax")
            add("sys_hv", "vmrun", 64, "vmrun rax")
            add("sys_hv", "vmload", 64, "vmload rax")
            add("sys_hv", "vmsave", 64, "vmsave rax")
            add("sys_hv", "skinit", 64, "skinit eax")
            add("sys_hv", "invlpga", 64, "invlpga rax, ecx")
            # UINTR (64-bit only)
            for mn in ("uiret", "testui", "clui", "stui"):
                add("sys_hv", mn, 64, mn)
            add("sys_hv", "senduipi", 64, "senduipi rax")
            add("sys_hv", "senduipi", 64, "senduipi r11")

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
    add_inv("inv_imm", 64, "xabort 0x100", "xabort imm8 overflow")
    add_inv("inv_imm", 64, "hreset 0x100", "hreset imm8 overflow")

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
        add_inv("inv_mode64_in_32", b, "uiret", f"uiret in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "testui", f"testui in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "clui", f"clui in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "stui", f"stui in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "senduipi eax", f"senduipi in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "incsspq rax", f"incsspq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "rdsspq rax", f"rdsspq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "wrssq [esi], eax", f"wrssq in {b}-bit mode")
        add_inv("inv_mode64_in_32", b, "wrussq [esi], eax", f"wrussq in {b}-bit mode")

    # Forms invalid in 64-bit mode
    for s in (
        "push cs", "push ds", "push es", "push ss",
        "pop ds", "pop es", "pop ss",
        "into",
        "push eax", "pop eax",
        "pushfd", "popfd",
        "jmp 0x1234:0x5678", "call 0x1234:0x5678",
        "aaa", "aas", "daa", "das", "salc",
        "aam", "aam 16", "aad", "aad 16",
        "pusha", "popa", "pushaw", "popaw", "pushad", "popad",
        "bound eax, [rsi]", "arpl cx, dx",
        "lds eax, [rsi]", "les eax, [rsi]",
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

    # 2. Assemble with Sapphire
    ky_bytes, kerr = sapphire_assemble(c.bits, [c.ky_asm], tmpdir, "one")
    if ky_bytes is None:
        return Failure("encode", c.category, c.bits, c.ky_asm,
                       f"sapphire rejected valid form: {kerr} (oracle={llvm_expected.hex()})")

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
        dis_src, derr = sapphire_disasm(c.bits, oracle_bytes, tmpdir, "dis1")
        if dis_src is None:
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"sapphire disasm failed on {oracle_bytes.hex()}: {derr}")
        # Check for unknown `db 0x...` lines
        dis_lines = [ln.strip() for ln in dis_src.splitlines()
                     if ln.strip() and not ln.strip().startswith(";") and not ln.strip().lower().startswith("bits ")]
        if any(re.match(r"^(db|byte)\s+0x", ln, re.I) for ln in dis_lines):
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"sapphire disasm emitted raw byte(s) for {oracle_bytes.hex()}: {dis_lines}")
        # Disassembly text-parity check against llvm-mc --disassemble
        llvm_dis = llvm_disasm(c.bits, oracle_bytes)
        if llvm_dis is not None and len(llvm_dis) == 1 and len(dis_lines) == 1:
            if not dis_text_matches(dis_lines[0], llvm_dis[0], c.bits, insn_len=len(oracle_bytes)):
                return Failure(
                    "dis_text", c.category, c.bits, c.ky_asm,
                    f"ky_dis=`{dis_lines[0]}` (norm=`{normalize_dis_line(dis_lines[0], c.bits, len(oracle_bytes))}`) "
                    f"!= llvm_dis=`{llvm_dis[0]}` (norm=`{normalize_dis_line(llvm_dis[0], c.bits, len(oracle_bytes))}`) "
                    f"for {oracle_bytes.hex()}"
                )
        # Round-trip re-assemble
        rt_bytes, rerr = sapphire_assemble(c.bits, dis_lines, tmpdir, "rt1")
        if rt_bytes is None:
            return Failure("roundtrip", c.category, c.bits, c.ky_asm,
                           f"re-assemble failed on {dis_lines}: {rerr} (orig={oracle_bytes.hex()})")
        if rt_bytes != oracle_bytes:
            return Failure("roundtrip", c.category, c.bits, c.ky_asm,
                           f"rt={rt_bytes.hex()} != orig={oracle_bytes.hex()} (dis={dis_lines})")
    elif c.has_label and len(oracle_bytes) > 0:
        # Also verify disasm does not emit raw bytes for branch/loop snippets and round-trips cleanly
        dis_src, derr = sapphire_disasm(c.bits, oracle_bytes, tmpdir, "dis_lbl")
        if dis_src is None:
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"sapphire disasm failed on snippet {oracle_bytes.hex()}: {derr}")
        dis_lines = [ln.strip() for ln in dis_src.splitlines()
                     if ln.strip() and not ln.strip().startswith(";") and not ln.strip().lower().startswith("bits ")]
        if any(re.match(r"^(db|byte)\s+0x", ln, re.I) for ln in dis_lines):
            return Failure("dis", c.category, c.bits, c.ky_asm,
                           f"sapphire disasm emitted raw byte(s) for snippet {oracle_bytes.hex()}: {dis_lines}")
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
        ky_all, _ = sapphire_assemble(bits, [c.ky_asm for c in batch], tmpdir, "batch")
        if ky_all == expected_all:
            # Encoding passed for entire batch! Now test batch dis + roundtrip!
            dis_src, derr = sapphire_disasm(bits, expected_all, tmpdir, "batch_dis")
            if dis_src is not None:
                dis_lines = [
                    ln.strip() for ln in dis_src.splitlines()
                    if ln.strip() and not ln.strip().startswith(";")
                    and not ln.strip().lower().startswith("bits ")
                ]
                has_db = any(re.match(r"^(db|byte)\s+0x", ln, re.I) for ln in dis_lines)
                if not has_db and len(dis_lines) == len(batch):
                    rt_all, _ = sapphire_assemble(bits, dis_lines, tmpdir, "batch_rt")
                    if rt_all == expected_all:
                        # Also verify batch disassembly text parity against llvm-mc!
                        llvm_dis_lines = llvm_disasm_batch(bits, llvm_res)  # type: ignore[arg-type]
                        if llvm_dis_lines is not None and len(llvm_dis_lines) == len(dis_lines):
                            if all(dis_text_matches(k, l, bits, insn_len=len(b)) for k, l, b in zip(dis_lines, llvm_dis_lines, llvm_res)):  # type: ignore[arg-type]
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


# ---------------------------------------------------------------------------
# Systematic Decode Sweep (16/32/64-bit)
# ---------------------------------------------------------------------------

# Mnemonics belonging to Lane 2 (x87, MMX, SSE, AVX, AVX2, AVX-512, FMA, AES, SHA, etc.)
_SIMD_X87_PREFIXES = (
    "f", "v", "p", "movap", "movup", "movhp", "movlp", "movlh", "movhl",
    "movnt", "movdq", "movss", "movsd", "movshdup", "movsldup", "movddup",
    "movmsk", "movd", "movq", "addp", "adds", "subp", "subs", "mulp", "muls",
    "divp", "divs", "sqrtp", "sqrts", "rcpp", "rcps", "rsqrt", "maxp", "maxs",
    "minp", "mins", "andp", "andnp", "orp", "xorp", "cmpp", "cmps", "comis",
    "ucomis", "cvt", "shufp", "unpck", "hadd", "hsub", "addsub", "blend",
    "dpps", "dppd", "round", "insertp", "extractp", "lddqu", "maskmov",
    "ldmxcsr", "stmxcsr", "emms", "femms", "aes", "sha", "gf2p8", "pclmul",
    "kadd", "kand", "kmov", "knot", "kor", "kshift", "ktest", "kunpck", "kxnor", "kxor",
    "tile", "tdp", "ldtile", "sttile", "prefetch", "wait", "fwait", "xsave", "xrstor",
    "fxsave", "fxrstor", "mxcsr", "mpsadbw", "phminposuw", "ptest", "pcmp",
    "crc32",  # handled in GP, won't hit unknown
)

# Core GP mnemonics that MUST be decoded by sapphire disasm (missing => FAILURE!)
_CORE_GP_MNEMS = {
    "add", "or", "adc", "sbb", "and", "sub", "xor", "cmp", "test",
    "not", "neg", "inc", "dec", "mul", "imul", "div", "idiv",
    "rol", "ror", "rcl", "rcr", "shl", "sal", "shr", "sar", "shld", "shrd",
    "bt", "bts", "btr", "btc", "bsf", "bsr", "popcnt", "lzcnt", "tzcnt",
    "mov", "movabs", "movzx", "movsx", "movsxd", "lea",
    "xchg", "cmpxchg", "xadd", "cmpxchg8b", "cmpxchg16b", "bswap",
    "jmp", "ljmp", "call", "lcall", "ret", "retn", "retf", "retfq",
    "loop", "loope", "loopz", "loopne", "loopnz", "jcxz", "jecxz", "jrcxz",
    "enter", "leave", "int", "int3", "int1", "icebp", "into",
    "iret", "iretw", "iretd", "iretq",
    "push", "pop", "pushf", "popf", "pushfw", "popfw", "pushfd", "popfd", "pushfq", "popfq",
    "lahf", "sahf", "pusha", "popa", "pushaw", "popaw", "pushad", "popad",
    "movsb", "movsw", "movsd", "movsq", "stosb", "stosw", "stosd", "stosq",
    "lodsb", "lodsw", "lodsd", "lodsq", "cmpsb", "cmpsw", "cmpsd", "cmpsq",
    "scasb", "scasw", "scasd", "scasq", "insb", "insw", "insd", "outsb", "outsw", "outsd",
    "in", "out", "nop", "pause", "hlt", "cli", "sti", "cld", "std", "clc", "stc", "cmc",
    "cbw", "cwde", "cdqe", "cwd", "cdq", "cqo",
    "cpuid", "rdtsc", "rdtscp", "rdmsr", "wrmsr", "rdpmc", "wbinvd", "invd", "clts",
    "swapgs", "syscall", "sysret", "sysretq", "sysenter", "sysexit", "sysexitq",
    "xgetbv", "xsetbv", "ud2", "ud1", "ud0", "lfence", "mfence", "sfence",
    "sgdt", "sidt", "lgdt", "lidt", "invlpg", "sldt", "str", "lldt", "ltr",
    "verr", "verw", "lar", "lsl", "smsw", "lmsw",
    "rdfsbase", "rdgsbase", "wrfsbase", "wrgsbase", "rdrand", "rdseed", "rdpid",
    "movbe", "clflush", "clflushopt", "clwb", "monitor", "mwait", "clac", "stac",
    "endbr64", "endbr32", "invpcid",
    "aaa", "aas", "daa", "das", "aam", "aad", "salc", "bound", "arpl",
    "lds", "les", "lfs", "lgs", "lss", "xlat", "xlatb",
    "andn", "bextr", "blsi", "blsmsk", "blsr", "bzhi", "mulx", "pdep", "pext",
    "rorx", "sarx", "shlx", "shrx", "adcx", "adox",
    # Round-3 kernel/hypervisor extensions (VMX, SVM, TSX, CET, PKU, UINTR, etc.)
    "vmxon", "vmxoff", "vmclear", "vmptrld", "vmptrst", "vmread", "vmwrite",
    "vmlaunch", "vmresume", "vmcall", "vmfunc", "invept", "invvpid",
    "vmrun", "vmload", "vmsave", "vmmcall", "stgi", "clgi", "skinit", "invlpga",
    "xbegin", "xend", "xabort", "xtest",
    "incsspd", "incsspq", "rdsspd", "rdsspq", "saveprevssp", "rstorssp",
    "wrssd", "wrssq", "wrussd", "wrussq", "setssbsy", "clrssbsy",
    "rdpkru", "wrpkru", "wbnoinvd", "rsm", "serialize",
    "movdiri", "movdir64b", "enqcmd", "enqcmds", "umonitor", "umwait", "tpause",
    "getsec", "invlpgb", "tlbsync", "rdpru", "mcommit", "clzero",
    "monitorx", "mwaitx", "hreset",
    "uiret", "testui", "clui", "stui", "senduipi",
}
for _cc in CC_ALL_ALIASES:
    _CORE_GP_MNEMS.add("j" + _cc)
    _CORE_GP_MNEMS.add("set" + _cc)
    _CORE_GP_MNEMS.add("cmov" + _cc)


def _extract_mnem(dis_line: str) -> str:
    s = dis_line.strip().lower()
    s = re.sub(r"\s+", " ", s)
    while True:
        parts = s.split(" ", 1)
        if parts[0] in ("lock", "rep", "repe", "repz", "repne", "repnz",
                        "data16", "data32", "addr16", "addr32", "rex", "rex.w",
                        "rex.b", "rex.x", "rex.r", "rex.wb", "rex.wr", "rex.wx",
                        "rex.wrb", "rex.wrx", "rex.wxb", "rex.wrxb", "rex.rb",
                        "rex.rx", "rex.xb", "rex.rxb", "cs", "ds", "es", "fs", "gs", "ss",
                        "notrack", "bnd", "xacquire", "xrelease"):
            s = parts[1].strip() if len(parts) > 1 else ""
        else:
            break
    if not s:
        return ""
    return s.split(" ", 1)[0]


def _classify_unknown(probe: bytes, oracle_line: str) -> str:
    """Classify a probe that sapphire disasm emitted as `byte 0x...`."""
    if not oracle_line:
        return "oracle_invalid"
    low = oracle_line.strip().lower()
    if "(bad)" in low or low.startswith(".byte") or low.startswith("data") or low.startswith("rex"):
        return "oracle_invalid"
    mn = _extract_mnem(low)
    if not mn:
        return "oracle_invalid"
    # Check if x87 (D8..DF) or SIMD/VEX/EVEX
    if mn in ("nop", "xchg") and any(p in low for p in ("xmm", "ymm", "zmm", "mm0", "mm1", "st(")):
        return "simd_x87"
    if any(r in low for r in ("xmm", "ymm", "zmm", "st(", "mm0", "mm1", "mm2", "mm3", "mm4", "mm5", "mm6", "mm7", "k0", "k1", "k2")):
        return "simd_x87"
    if mn not in _CORE_GP_MNEMS:
        if any(mn.startswith(p) for p in _SIMD_X87_PREFIXES) or probe[0] in range(0xD8, 0xE0) or probe[0] == 0x9B:
            return "simd_x87"
        return "deferred"
    # APX REX2 (0xD5 prefix in 64-bit mode, registers r16..r31) is deferred
    if re.search(r"\br(1[6-9]|2[0-9]|3[01])[bwd]?\b", low):
        return "deferred"
    return "missing_gp"


def generate_sweep_probes(bits: int, full: bool) -> List[bytes]:
    """Generate systematic decode sweep byte probes for 16/32/64-bit mode."""
    probes: List[bytes] = []
    seen: Set[bytes] = set()

    def add_p(b: bytes):
        if len(b) > 15:
            b = b[:15]
        if b not in seen:
            seen.add(b)
            probes.append(b)

    # Representative ModRM + SIB + disp tails (covering mod=0/1/2/3, SIB, no-base, RIP, disp8/32)
    modrm_tails = [
        bytes([0xC1]),                                  # mod=3, reg=0, rm=1
        bytes([0x06]),                                  # mod=0, rm=6 ([rsi]/[esi]/[disp16])
        bytes([0x40, 0x10]),                            # mod=1, rm=0, disp8=+0x10
        bytes([0x80, 0x78, 0x56, 0x34, 0x12]),          # mod=2, rm=0, disp32
        bytes([0x04, 0x8E]),                            # mod=0, SIB [rsi+rcx*4]
        bytes([0x05, 0x10, 0x00, 0x00, 0x00]),          # mod=0, rm=5 ([rip+0x10]/[disp32])
    ]
    if full:
        modrm_tails.extend([
            bytes([0xC8]),                              # mod=3, reg=1, rm=0
            bytes([0xD0]),                              # mod=3, reg=2, rm=0
            bytes([0xD8]),                              # mod=3, reg=3, rm=0
            bytes([0xE0]),                              # mod=3, reg=4, rm=0
            bytes([0xE8]),                              # mod=3, reg=5, rm=0
            bytes([0xF0]),                              # mod=3, reg=6, rm=0
            bytes([0xF8]),                              # mod=3, reg=7, rm=0
            bytes([0x44, 0x24, 0x08]),                  # [rsp+8]
            bytes([0x04, 0x8D, 0x10, 0x00, 0x00, 0x00]),  # [rcx*4+0x10] no-base
            bytes([0x45, 0xF0]),                        # [rbp-0x10]
        ])

    # 1. Every 1-byte opcode (0x00..0xFF) with representative tails & prefixes
    imm_pad = bytes([0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88])
    pfx_sets = [b"", b"\x66"]
    if bits == 64:
        pfx_sets.append(b"\x48")
        if full:
            pfx_sets.extend([b"\x49", b"\x67", b"\x64"])
    elif full:
        pfx_sets.extend([b"\x67", b"\x64"])

    for op in range(256):
        # Skip pure prefix bytes alone as primary opcode in the basic loop (covered by prefixed probes)
        if op in (0x26, 0x2E, 0x36, 0x3E, 0x64, 0x65, 0x66, 0x67, 0xF0, 0xF2, 0xF3, 0x0F):
            continue
        if bits == 64 and 0x40 <= op <= 0x4F:
            continue
        for pfx in pfx_sets:
            # One reg-reg + imm tail and one mem tail
            add_p(pfx + bytes([op]) + modrm_tails[0] + imm_pad[:8])
            if full or op in (0x00, 0x01, 0x80, 0x81, 0x83, 0x88, 0x89, 0x8A, 0x8B, 0x8D,
                              0x8F, 0xC6, 0xC7, 0xD0, 0xD1, 0xF6, 0xF7, 0xFE, 0xFF):
                for t in modrm_tails[1:]:
                    add_p(pfx + bytes([op]) + t + imm_pad[:4])

    # 2. Every 0F-map opcode (0x00..0xFF) with representative prefixes
    for op2 in range(256):
        if op2 in (0x38, 0x3A):
            continue
        add_p(bytes([0x0F, op2]) + modrm_tails[0] + imm_pad[:4])
        add_p(bytes([0x0F, op2]) + modrm_tails[1] + imm_pad[:4])
        if bits == 64:
            add_p(bytes([0x48, 0x0F, op2]) + modrm_tails[0] + imm_pad[:4])
        if full:
            add_p(bytes([0x66, 0x0F, op2]) + modrm_tails[0] + imm_pad[:4])
            add_p(bytes([0xF3, 0x0F, op2]) + modrm_tails[0] + imm_pad[:4])
            add_p(bytes([0xF2, 0x0F, op2]) + modrm_tails[0] + imm_pad[:4])

    # 3. GP/system 0F 38 / 0F 3A opcodes (movbe, crc32, adcx, adox, invept, invvpid, invpcid, wrss, wruss, movdir*, enqcmd*, hreset)
    for pfx in (b"", b"\x66", b"\xF2", b"\xF3"):
        for op3 in (0x80, 0x81, 0x82, 0xF0, 0xF1, 0xF5, 0xF6, 0xF8, 0xF9):
            add_p(pfx + bytes([0x0F, 0x38, op3]) + modrm_tails[1])
            add_p(pfx + bytes([0x0F, 0x38, op3]) + modrm_tails[0])
            if bits == 64:
                add_p(pfx + bytes([0x48, 0x0F, 0x38, op3]) + modrm_tails[0])
    add_p(b"\xF3\x0F\x3A\xF0\xC0\x00")

    # 4. Deterministic seeded random byte sequences
    rng = random.Random(0x5836_0000 + bits)
    n_rand = 1200 if full else 250
    for _ in range(n_rand):
        add_p(bytes(rng.getrandbits(8) for _ in range(15)))

    return probes


def _parse_sapphire_listing(listing: str) -> Dict[int, Tuple[int, str]]:
    """Parse `sapphire disasm` listing (`00000000:  <insn>`) into {offset: (length, text)}."""
    entries: List[Tuple[int, str]] = []
    for ln in listing.splitlines():
        m = re.match(r"^([0-9a-fA-F]+):\s+(.*)$", ln.strip())
        if m:
            entries.append((int(m.group(1), 16), m.group(2).strip()))
    out: Dict[int, Tuple[int, str]] = {}
    for i, (off, txt) in enumerate(entries):
        nxt = entries[i + 1][0] if i + 1 < len(entries) else off + 1
        out[off] = (nxt - off, txt)
    return out


def _parse_objdump_listing(listing: str) -> Dict[int, Tuple[int, str]]:
    """Parse GNU `objdump -D -b binary -M intel` into {offset: (length, text)},
    including multi-line wrapped byte continuations (> 7 bytes)."""
    out: Dict[int, Tuple[int, str]] = {}
    last_off: Optional[int] = None
    for ln in listing.splitlines():
        m = re.match(r"^\s*([0-9a-fA-F]+):\s+((?:[0-9a-fA-F]{2}\s+)+)\s*(.*)$", ln)
        if not m:
            continue
        off = int(m.group(1), 16)
        b_cnt = len(m.group(2).split())
        txt = m.group(3).strip()
        txt = re.sub(r"\s*#.*$", "", txt).strip()
        if not txt and last_off is not None and off == last_off + out[last_off][0]:
            # Continuation line of previous instruction (>7 bytes)
            prev_len, prev_txt = out[last_off]
            out[last_off] = (prev_len + b_cnt, prev_txt)
        else:
            out[off] = (b_cnt, txt)
            last_off = off
    return out


def _strip_redundant_objdump_pfx(txt: str) -> str:
    """Strip objdump's architectural ignored-prefix annotations (data16/data32/addr16/addr32/
    ignored segment/rep/rex prefixes, default `ds:` on absolute mem, and `riz*scale` zero-index)."""
    s = txt.strip().lower()
    s = re.sub(r"\s+", " ", s)
    # Strip ignored leading prefix tokens emitted by objdump
    while True:
        m = re.match(r"^(data16|data32|addr16|addr32|rex(?:\.[wrxb]+)?|es|cs|ss|ds|fs|gs|notrack|bnd)\s+(.*)$", s)
        if m:
            s = m.group(2).strip()
            continue
        m = re.match(r"^(repz|repnz|rep|repe|repne)\s+(.+)$", s)
        if m:
            rest_head = m.group(2).split(" ", 1)[0]
            if not re.match(r"^(movs[bwdq]?|stos[bwdq]?|lods[bwdq]?|cmps[bwdq]?|scas[bwdq]?|ins[bwd]?|outs[bwd]?|pause)$", rest_head):
                s = m.group(2).strip()
                continue
        break
    # Normalize objdump `ds:0x1234` -> `[0x1234]` and `fs:0x1234` -> `[fs:0x1234]`
    s = re.sub(r"\bds:(0x[0-9a-f]+)\b", r"[\1]", s)
    s = re.sub(r"\b([cefgs]s):(0x[0-9a-f]+)\b", r"[\1:\2]", s)
    # Normalize `riz*N` / `eiz*N` (SIB zero-index encoding)
    s = re.sub(r"\+\s*[re]iz(?:\*[1248])?\b", "", s)
    s = re.sub(r"\b[re]iz(?:\*[1248])?\s*\+\s*", "", s)
    # Normalize `enterd`/`enterw` -> `enter`, `leaved`/`leavew` -> `leave`, `calld`/`callw` -> `call`, `jmpd`/`jmpw` -> `jmp`, `j<cc>d`/`j<cc>w` -> `j<cc>`, `sysretd`/`sysexitd` -> `sysret`/`sysexit`
    s = re.sub(r"^(enter|leave|call|jmp|sysret|sysexit|xbegin)[dw]\b", r"\1", s)
    s = re.sub(r"^(j(?:no|nb|nc|ne|na|ns|np|nl|ng|ae|be|pe|po|ge|le|[obceasplg]))[dw]\b", r"\1", s)
    # Normalize GNU objdump historical quirk `arpl ecx, eax` (66 63) -> `arpl cx, ax` (Intel SDM: ARPL is 16-bit only)
    if s.startswith("arpl "):
        s = re.sub(r"\be([abcd]x|[sb]p|[sd]i)\b", r"\1", s)
    # Normalize `66 90` (`xchg ax, ax` / `xchg eax, eax`) -> `nop`
    if s in ("xchg ax,ax", "xchg eax,eax", "xchg ax, ax", "xchg eax, eax"):
        s = "nop"
    return s


def _llvm_dis_one_with_len(bits: int, probe: bytes) -> Tuple[Optional[int], Optional[str]]:
    """Disassemble the first instruction of `probe` via llvm-mc --disassemble --show-encoding."""
    triple = LLVM_TRIPLE[bits]
    hex_str = " ".join(f"0x{b:02x}" for b in probe)
    rc, out, err = run_cmd(
        [
            "llvm-mc",
            f"-triple={triple}",
            "-output-asm-variant=1",
            "--disassemble",
            "--show-encoding",
        ],
        hex_str + "\n",
    )
    # If the very first byte is invalid, llvm-mc emits a warning before any instruction
    if "invalid instruction encoding" in err and not out.strip():
        return None, None
    # Check if warning occurred at offset 0 (first line of stderr mentions invalid encoding
    # and stdout either empty or decoded bytes don't start with probe[0])
    for ln in out.splitlines():
        m = ENCODING_RE.search(ln)
        if not m:
            continue
        toks = [t.strip() for t in m.group(1).split(",") if t.strip()]
        try:
            enc = bytes(int(t, 16) for t in toks)
        except ValueError:
            return None, None
        if not probe.startswith(enc):
            # llvm-mc skipped invalid leading byte(s)
            return None, None
        txt = ln[:m.start()].strip()
        return len(enc), txt
    return None, None


def run_decode_sweep(
    bits: int,
    full: bool,
    tmpdir: str,
) -> Tuple[Dict[str, int], List[Failure]]:
    """Run systematic decode sweep for `bits` mode.

    Returns (counts_dict, failures_list).
    """
    probes = generate_sweep_probes(bits, full)
    SLOT = 32
    buf = bytearray()
    for p in probes:
        buf.extend(p)
        buf.extend(b"\x90" * (SLOT - len(p)))

    bin_path = os.path.join(tmpdir, f"sweep_{bits}.bin")
    with open(bin_path, "wb") as f:
        f.write(buf)

    # 1. Batch sapphire disasm (listing mode)
    rc_k, out_k, err_k = run_cmd([SAPPHIRE_BIN, "disasm", "--target", "x86", "--bits", str(bits), bin_path])
    if rc_k != 0:
        return {}, [Failure("sweep_err", "sweep", bits, "", f"sapphire disasm failed: {err_k}")]
    ky_map = _parse_sapphire_listing(out_k)

    # 2. Batch GNU objdump (listing mode)
    rc_o, out_o, err_o = run_cmd(
        ["objdump", "-D", "-b", "binary", "-m", OBJDUMP_ARCH[bits], "-M", "intel", bin_path]
    )
    if rc_o != 0:
        return {}, [Failure("sweep_err", "sweep", bits, "", f"objdump failed: {err_o}")]
    obj_map = _parse_objdump_listing(out_o)

    counts = {
        "total": len(probes),
        "decoded_match": 0,
        "unk_oracle_invalid": 0,
        "unk_simd_x87": 0,
        "unk_deferred": 0,
        "unk_missing_gp": 0,
        "mismatch_len_or_text": 0,
    }
    failures: List[Failure] = []

    for idx, probe in enumerate(probes):
        off = idx * SLOT
        ky_entry = ky_map.get(off)
        obj_entry = obj_map.get(off)
        if ky_entry is None:
            continue
        k_len, k_txt = ky_entry
        is_unk = bool(re.match(r"^(db|byte)\s+0x", k_txt, re.I))

        if is_unk:
            o_txt = obj_entry[1] if obj_entry is not None else ""
            cls = _classify_unknown(probe, o_txt)
            # Double-check potential missing_gp against llvm-mc (in case objdump decoded something invalid
            # or a non-canonical prefix combo)
            if cls == "missing_gp":
                l_len, l_txt = _llvm_dis_one_with_len(bits, probe)
                if l_len is None or l_txt is None:
                    cls = "oracle_invalid"
                else:
                    cls = _classify_unknown(probe, l_txt)
            if cls == "oracle_invalid":
                counts["unk_oracle_invalid"] += 1
            elif cls == "simd_x87":
                counts["unk_simd_x87"] += 1
            elif cls == "deferred":
                counts["unk_deferred"] += 1
            else:
                counts["unk_missing_gp"] += 1
                failures.append(Failure(
                    "sweep_missing_gp", "sweep", bits, probe.hex(),
                    f"sapphire emitted `{k_txt}`, oracle decoded `{o_txt}`"
                ))
        else:
            # Sapphire decoded an instruction! Length AND normalized text MUST match oracle!
            # If this is a Lane-2 SIMD/x87 instruction decoded by x86_simd.asm, count under unk_simd_x87
            k_mn = _extract_mnem(k_txt)
            if k_mn not in _CORE_GP_MNEMS and (
                any(k_mn.startswith(p) for p in _SIMD_X87_PREFIXES)
                or any(r in k_txt.lower() for r in ("xmm", "ymm", "zmm", "st(", "mm0", "k0"))
            ):
                counts["unk_simd_x87"] += 1
                continue

            matched = False
            def _shift_ky_to_zero(txt: str) -> str:
                if off == 0:
                    return txt
                def _sub_off(m: re.Match) -> str:
                    v = int(m.group(2), 16) - off
                    if bits == 16:
                        v &= 0xffff
                    elif bits == 32:
                        v &= 0xffffffff
                    else:
                        v &= 0xffffffffffffffff
                    return f"{m.group(1)}0x{v:x}"
                r = re.sub(r"(\[(?:[cdefgs]s:)?rel\s+)(0x[0-9a-fA-F]+)", _sub_off, txt)
                if re.match(r"^(j[a-z]+|call|loop[a-z]*)\s+", r, re.I) and "[" not in r and ":" not in r:
                    r = re.sub(r"(\s)(0x[0-9a-fA-F]+)$", _sub_off, r)
                return r

            k_txt_z = _shift_ky_to_zero(k_txt)
            if obj_entry is not None:
                o_len, o_txt = obj_entry
                o_clean = _strip_redundant_objdump_pfx(o_txt)
                if k_len == o_len:
                    if dis_text_matches(k_txt, o_txt, bits, insn_len=k_len) or \
                       dis_text_matches(k_txt, o_clean, bits, insn_len=k_len) or \
                       dis_text_matches(k_txt_z, _strip_redundant_objdump_pfx(o_txt), bits, insn_len=k_len):
                        matched = True
            if not matched:
                # Cross-check against llvm-mc (primary oracle)
                l_len, l_txt = _llvm_dis_one_with_len(bits, probe)
                if l_len is not None and l_txt is not None:
                    if k_len == l_len and (
                        dis_text_matches(k_txt_z, l_txt, bits, insn_len=k_len)
                        or dis_text_matches(k_txt_z, _strip_redundant_objdump_pfx(l_txt), bits, insn_len=k_len)
                    ):
                        matched = True
            if matched:
                counts["decoded_match"] += 1
            else:
                counts["mismatch_len_or_text"] += 1
                l_len, l_txt = _llvm_dis_one_with_len(bits, probe)
                o_info = f"obj=({obj_entry[0]}B, `{obj_entry[1]}`)" if obj_entry else "obj=None"
                l_info = f"llvm=({l_len}B, `{l_txt}`)" if l_len else "llvm=INVALID"
                failures.append(Failure(
                    "sweep_mismatch", "sweep", bits, probe[:max(k_len, l_len or 4)].hex(),
                    f"ky=({k_len}B, `{k_txt}`) != {l_info} | {o_info}"
                ))

    return counts, failures


def main() -> int:
    ap = argparse.ArgumentParser(description="Sapphire x86 GP ISA audit harness")
    ap.add_argument("--full", action="store_true", help="Run exhaustive mode")
    ap.add_argument("--quick", action="store_true", help="Run quick mode (default)")
    ap.add_argument("--category", type=str, default="", help="Filter by category substring")
    ap.add_argument("--bits", type=int, default=0, help="Filter by CPU mode (16/32/64)")
    ap.add_argument("--max-show", type=int, default=80, help="Max failures to print")
    ap.add_argument("--summary-only", action="store_true", help="Print counts per category only")
    ap.add_argument("--no-sweep", action="store_true", help="Skip decode sweep")
    ap.add_argument("--sweep-only", action="store_true", help="Run decode sweep only")
    ap.add_argument("--no-accept", action="store_true", help="Skip differential operand acceptance phase")
    ap.add_argument("--accept-only", action="store_true", help="Run differential operand acceptance phase only")
    args = ap.parse_args()

    cases, invalids = gen_cases(full=args.full)
    if args.category:
        cases = [c for c in cases if args.category in c.category or args.category in c.mnemonic]
        invalids = [c for c in invalids if args.category in c.category]
    if args.bits:
        cases = [c for c in cases if c.bits == args.bits]
        invalids = [c for c in invalids if c.bits == args.bits]

    failures: List[Failure] = []
    sweep_totals: Dict[str, int] = {
        "total": 0, "decoded_match": 0, "unk_oracle_invalid": 0,
        "unk_simd_x87": 0, "unk_deferred": 0, "unk_missing_gp": 0,
        "mismatch_len_or_text": 0,
    }
    accept_stats: Optional[AcceptStats] = None
    inv_pass = 0
    with tempfile.TemporaryDirectory(prefix="ky_isa_x86_gp_") as tmpdir:
        if not args.sweep_only and not args.accept_only:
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
            for ic in invalids:
                out_bytes, err = sapphire_assemble(ic.bits, [ic.ky_asm], tmpdir, "inv")
                if out_bytes is not None:
                    failures.append(Failure(
                        "invalid_accepted", ic.category, ic.bits, ic.ky_asm,
                        f"expected rejection ({ic.reason}), but assembled to {out_bytes.hex()}"
                    ))
                else:
                    inv_pass += 1

        # Systematic decode sweep (unless filtered to a specific form category or --no-sweep)
        if not args.no_sweep and not args.accept_only and not args.category:
            sweep_modes = [args.bits] if args.bits else [16, 32, 64]
            for bits in sweep_modes:
                sc, sf = run_decode_sweep(bits, args.full, tmpdir)
                for k, v in sc.items():
                    sweep_totals[k] = sweep_totals.get(k, 0) + v
                failures.extend(sf)

    # Differential operand acceptance phase
    if not args.no_accept and not args.sweep_only:
        acc_forms = [
            BaseForm(c.category, c.mnemonic, c.bits, c.ky_asm,
                     c.llvm_asm if c.llvm_asm is not None else ky_to_oracle_intel(c.ky_asm))
            for c in cases if not c.has_label
        ]
        accept_stats, acc_fails = run_differential_acceptance(
            acc_forms, suite="gp", full=args.full, adjudicator=default_adjudicator
        )
        for af in acc_fails:
            failures.append(Failure(
                f"accept_{af.kind}", f"{af.pclass}:{af.category}", af.bits, af.ky_asm, af.detail
            ))

    # Summary
    total_valid = 0 if (args.sweep_only or args.accept_only) else len(cases)
    total_inv = 0 if (args.sweep_only or args.accept_only) else len(invalids)
    by_kind: Dict[str, int] = {}
    by_cat: Dict[str, int] = {}
    for f in failures:
        by_kind[f.kind] = by_kind.get(f.kind, 0) + 1
        by_cat[f.category] = by_cat.get(f.category, 0) + 1

    valid_failed = sum(
        1 for f in failures
        if f.kind not in ("invalid_accepted", "sweep_missing_gp", "sweep_mismatch", "sweep_err")
        and not f.kind.startswith("accept_")
    )
    valid_passed = total_valid - valid_failed
    print(f"=== x86 GP ISA Audit ({'FULL' if args.full else 'QUICK'}) ===")
    if not args.sweep_only and not args.accept_only:
        print(f"Valid forms:   {valid_passed}/{total_valid} passed ({valid_failed} failed)")
        print(f"Invalid forms: {inv_pass}/{total_inv} rejected ({total_inv - inv_pass} wrongly accepted)")
    if sweep_totals["total"] > 0:
        print(
            f"Decode sweep:  {sweep_totals['total']} probes -> "
            f"decoded_match={sweep_totals['decoded_match']}, "
            f"unk_invalid={sweep_totals['unk_oracle_invalid']}, "
            f"unk_simd_x87={sweep_totals['unk_simd_x87']}, "
            f"unk_deferred={sweep_totals['unk_deferred']}, "
            f"unk_missing_gp={sweep_totals['unk_missing_gp']}, "
            f"mismatch={sweep_totals['mismatch_len_or_text']}"
        )
    if accept_stats is not None:
        print(
            f"Diff accept:   {accept_stats.total} perturbations -> "
            f"accepted_both={accept_stats.accepted_both}, "
            f"rejected_both={accept_stats.rejected_both}, "
            f"adjudicated={accept_stats.adjudicated}, "
            f"failed={accept_stats.failed}"
        )
        for pcls, d in sorted(accept_stats.per_class.items()):
            print(
                f"  {pcls:18s}: total={d['total']:5d}, "
                f"accepted_both={d['accepted_both']:5d}, "
                f"rejected_both={d['rejected_both']:5d}, "
                f"adjudicated={d['adjudicated']:4d}, "
                f"failed={d['failed']}"
            )
        if accept_stats.by_tag:
            tags_str = ", ".join(f"{t}={c}" for t, c in sorted(accept_stats.by_tag.items(), key=lambda kv: (-kv[1], kv[0])))
            print(f"  Adjudication tags : {tags_str}")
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
