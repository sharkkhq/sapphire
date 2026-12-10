#!/usr/bin/env python3
"""Differential operand-acceptance audit engine for Sapphire x86 (GP & FP/SIMD).

Given the valid instruction-form matrix from x86_gp.py or x86_simd.py, generates
systematic operand perturbations across 5 classes:
  1. imm_boundary    : boundary values for every immediate operand
  2. reg_swap        : register class / width swaps for every register operand
  3. mem_size_swap   : memory size keyword swaps (none/byte/word/dword/fword/qword/tword/oword/yword/zword)
  4. mem_addr_perturb: displacement boundaries, invalid scales, invalid base/index combos
  5. op_kind_swap    : register <-> memory <-> immediate operand-kind swaps

Requires Sapphire to accept iff the oracle (llvm-mc, cross-checked against GNU as
and adjudicated per Intel SDM / documented Sapphire rules) accepts, with byte-identical
output when both accept.
"""

from __future__ import annotations

import concurrent.futures
import os
import re
import subprocess
import tempfile
from dataclasses import dataclass
from typing import Callable, Dict, List, Optional, Sequence, Set, Tuple

SAPPHIRE_BIN = "./sapphire"

LLVM_TRIPLE = {
    16: "i386-unknown-unknown-code16",
    32: "i386",
    64: "x86_64",
}

ENCODING_RE = re.compile(r"#\s*encoding:\s*\[([^\]]+)\]")
LLVM_ERR_LINE_RE = re.compile(r"<stdin>:(\d+):\d+:\s*error:")

IMM_BOUNDARIES = [
    "-0x80000001", "-0x80000000",
    "-0x10000", "-0x8001", "-0x8000",
    "-0x100", "-0x81", "-0x80", "-1",
    "0",
    "0x7f", "0x80", "0xff", "0x100",
    "0x7fff", "0x8000", "0xffff", "0x10000",
    "0x7fffffff", "0x80000000", "0xffffffff", "0x100000000",
    "0x5851f42d4c957f2d",
]

IMM_BOUNDARIES_QUICK = [
    "-0x80000001", "-0x80000000",
    "-0x8001", "-0x8000",
    "-0x81", "-0x80", "-1",
    "0",
    "0x7f", "0x80", "0xff", "0x100",
    "0x7fff", "0x8000", "0xffff", "0x10000",
    "0x7fffffff", "0x80000000", "0xffffffff", "0x100000000",
    "0x5851f42d4c957f2d",
]

DISP_BOUNDARIES = [
    "-0x80000001", "-0x80000000",
    "-0x8001", "-0x8000",
    "-0x81", "-0x80", "-1",
    "0x7f", "0x80",
    "0x7fff", "0x8000",
    "0x7fffffff", "0x80000000", "0xffffffff", "0x100000000",
]

MEM_SIZE_SWAPS: List[Tuple[str, str]] = [
    ("", ""),
    ("byte", "byte ptr"),
    ("word", "word ptr"),
    ("dword", "dword ptr"),
    ("fword", "fword ptr"),
    ("qword", "qword ptr"),
    ("tword", "tbyte ptr"),
    ("oword", "xmmword ptr"),
    ("yword", "ymmword ptr"),
    ("zword", "zmmword ptr"),
]

# Representative registers for register class/width swaps
REG_SWAPS_GP = [
    "cl", "ah", "spl", "r8b",
    "cx", "ecx", "rcx", "r8",
    "ds", "cs", "cr0", "dr0",
    "mm0", "xmm0", "ymm0", "zmm0", "k1", "st(1)",
]

REG_SWAPS_SIMD = [
    "cl", "cx", "ecx", "rcx", "r8",
    "ds", "cr0",
    "mm0", "xmm0", "xmm8", "xmm16",
    "ymm0", "ymm8", "zmm0", "zmm16",
    "k1", "st(1)",
]

_MEM_SZ_RE = re.compile(
    r"^(byte|word|dword|fword|qword|tword|tbyte|oword|xmmword|yword|ymmword|zword|zmmword)\s+(?:ptr\s+)?(.*)$",
    re.I,
)
_IMM_RE = re.compile(r"^-?(?:0x[0-9a-fA-F]+|\d+)$")

_PREFIXES = {"lock", "rep", "repe", "repz", "repne", "repnz"}


@dataclass(frozen=True)
class BaseForm:
    category: str
    mnemonic: str
    bits: int
    ky_asm: str
    oracle_asm: str


@dataclass(frozen=True)
class PerturbCase:
    pclass: str       # imm_boundary, reg_swap, mem_size_swap, mem_addr_perturb, op_kind_swap
    category: str
    mnemonic: str
    bits: int
    ky_asm: str
    oracle_asm: str
    base_asm: str


@dataclass
class AcceptFailure:
    kind: str         # ky_acc_oracle_rej, ky_rej_oracle_acc, byte_diff
    pclass: str
    category: str
    mnemonic: str
    bits: int
    ky_asm: str
    oracle_asm: str
    detail: str


@dataclass
class AcceptStats:
    total: int = 0
    accepted_both: int = 0
    rejected_both: int = 0
    adjudicated: int = 0
    failed: int = 0
    per_class: Dict[str, Dict[str, int]] = None  # type: ignore[assignment]
    by_tag: Dict[str, int] = None  # type: ignore[assignment]

    def __post_init__(self) -> None:
        if self.per_class is None:
            self.per_class = {}
        if self.by_tag is None:
            self.by_tag = {}

    def bump(self, pclass: str, bucket: str, tag: Optional[str] = None) -> None:
        d = self.per_class.setdefault(pclass, {
            "total": 0, "accepted_both": 0, "rejected_both": 0, "adjudicated": 0, "failed": 0,
        })
        d["total"] += 1
        d[bucket] += 1
        self.total += 1
        setattr(self, bucket, getattr(self, bucket) + 1)
        if tag is not None:
            self.by_tag[tag] = self.by_tag.get(tag, 0) + 1


# ---------------------------------------------------------------------------
# Syntax helpers
# ---------------------------------------------------------------------------

def ky_to_oracle_intel(asm: str) -> str:
    """Translate a Sapphire NASM-style instruction to llvm-mc/gas Intel syntax."""
    s = asm
    # Handle [seg:expr] -> seg:[expr]
    s = re.sub(r"\[(es|cs|ss|ds|fs|gs):([^\]]+)\]", r"\1:[\2]", s, flags=re.I)
    # Handle [abs expr] -> [expr]
    s = re.sub(r"\[abs\s+([^\]]+)\]", r"[\1]", s, flags=re.I)
    # Handle [rel expr] -> [rip + expr]
    s = re.sub(r"\[rel\s+([^\]]+)\]", r"[rip + \1]", s, flags=re.I)
    # Handle size keywords before '[' or seg:'['
    def _kw_sub(m: re.Match) -> str:
        kw = m.group(1).lower()
        mp = {
            "oword": "xmmword",
            "yword": "ymmword",
            "zword": "zmmword",
            "tword": "tbyte",
        }
        return f"{mp.get(kw, kw)} ptr "
    s = re.sub(
        r"\b(byte|word|dword|fword|qword|tword|oword|xmmword|yword|ymmword|zword|zmmword)\s+(?=(?:[cdefgs]s:)?\[)",
        _kw_sub,
        s,
        flags=re.I,
    )
    return s


def split_insn(asm: str) -> Optional[Tuple[str, str, List[str]]]:
    """Split single-line instruction into (prefix_str, mnemonic, operands)."""
    s = asm.strip()
    if not s or "\n" in s or ":" in s and "[" not in s:
        # Skip multi-line label snippets and far seg:off direct forms
        return None
    parts = s.split()
    pfx: List[str] = []
    idx = 0
    while idx < len(parts) and parts[idx].lower() in _PREFIXES:
        pfx.append(parts[idx].lower())
        idx += 1
    if idx >= len(parts):
        return None
    mnem = parts[idx].lower()
    rest = " ".join(parts[idx + 1:]).strip()
    if not rest:
        return (" ".join(pfx), mnem, [])
    # Split operands by comma (no commas inside brackets in x86 Intel syntax)
    ops = [o.strip() for o in rest.split(",")]
    return (" ".join(pfx), mnem, ops)


def join_insn(pfx: str, mnem: str, ops: Sequence[str]) -> str:
    head = f"{pfx} {mnem}" if pfx else mnem
    if not ops:
        return head
    return f"{head} {', '.join(ops)}"


def classify_reg(tok: str) -> str:
    t = tok.strip().lower()
    if t in ("al", "cl", "dl", "bl"):
        return "gp8"
    if t in ("ah", "ch", "dh", "bh"):
        return "gp8h"
    if t in ("spl", "bpl", "sil", "dil"):
        return "gp8_rex"
    if re.match(r"^r(8|9|1[0-5])b$", t):
        return "gp8_ext"
    if t in ("ax", "cx", "dx", "bx", "sp", "bp", "si", "di"):
        return "gp16"
    if re.match(r"^r(8|9|1[0-5])w$", t):
        return "gp16_ext"
    if t in ("eax", "ecx", "edx", "ebx", "esp", "ebp", "esi", "edi"):
        return "gp32"
    if re.match(r"^r(8|9|1[0-5])d$", t):
        return "gp32_ext"
    if t in ("rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi"):
        return "gp64"
    if re.match(r"^r(8|9|1[0-5])$", t):
        return "gp64_ext"
    if t in ("es", "cs", "ss", "ds", "fs", "gs"):
        return "seg"
    if re.match(r"^cr\d+$", t):
        return "cr"
    if re.match(r"^dr\d+$", t):
        return "dr"
    if re.match(r"^mm[0-7]$", t):
        return "mm"
    if re.match(r"^xmm\d+$", t):
        n = int(t[3:])
        return "xmm_evex" if n >= 16 else ("xmm_ext" if n >= 8 else "xmm")
    if re.match(r"^ymm\d+$", t):
        n = int(t[3:])
        return "ymm_evex" if n >= 16 else ("ymm_ext" if n >= 8 else "ymm")
    if re.match(r"^zmm\d+$", t):
        return "zmm"
    if re.match(r"^k[0-7]$", t):
        return "k"
    if re.match(r"^st(\([0-7]\)|[0-7])?$", t):
        return "st"
    return "other"


def classify_operand(op: str) -> Tuple[str, str]:
    """Return (kind, detail): kind in {'imm', 'mem', 'reg'}."""
    s = op.strip()
    if "[" in s and "]" in s:
        m = _MEM_SZ_RE.match(s)
        sz = m.group(1).lower() if m else "none"
        return ("mem", sz)
    if _IMM_RE.match(s):
        return ("imm", "imm")
    return ("reg", classify_reg(s))


def strip_mem_size(op: str) -> Tuple[str, str]:
    """Return (size_kw, bracket_expr) for a memory operand."""
    s = op.strip()
    m = _MEM_SZ_RE.match(s)
    if m:
        return (m.group(1).lower(), m.group(2).strip())
    return ("", s)


def default_mem_for_bits(bits: int) -> str:
    return {16: "[bx + si]", 32: "[esi]", 64: "[rsi]"}[bits]


def default_reg_for_bits(bits: int, is_simd: bool = False) -> str:
    if is_simd:
        return "xmm1"
    return {16: "cx", 32: "ecx", 64: "rcx"}[bits]


# ---------------------------------------------------------------------------
# Perturbation generator
# ---------------------------------------------------------------------------

def generate_perturbations(
    forms: Sequence[BaseForm],
    suite: str,       # "gp" or "simd"
    full: bool,
) -> List[PerturbCase]:
    """Generate systematic operand perturbations from the valid form matrix."""
    out: List[PerturbCase] = []
    seen: Set[Tuple[int, str]] = set()

    def emit(pclass: str, bf: BaseForm, ky_ops: Sequence[str], pfx: str, mnem: str,
             or_ops: Optional[Sequence[str]] = None) -> None:
        ky_asm = join_insn(pfx, mnem, ky_ops)
        key = (bf.bits, ky_asm.lower())
        if key in seen:
            return
        seen.add(key)
        if or_ops is not None:
            or_asm = join_insn(pfx, mnem, or_ops)
        else:
            or_asm = ky_to_oracle_intel(ky_asm)
        out.append(PerturbCase(
            pclass=pclass,
            category=bf.category,
            mnemonic=bf.mnemonic,
            bits=bf.bits,
            ky_asm=ky_asm,
            oracle_asm=or_asm,
            base_asm=bf.ky_asm,
        ))

    # Deduplicate base forms by (bits, pfx, mnem, operand_shape_signature)
    # so we perturb every distinct instruction form without redundant addressing-mode duplicates.
    shape_seen: Set[Tuple] = set()
    unique_forms: List[Tuple[BaseForm, str, str, List[str], List[Tuple[str, str]]]] = []
    for bf in forms:
        sp = split_insn(bf.ky_asm)
        if sp is None:
            continue
        pfx, mnem, ops = sp
        if not ops:
            continue
        sig = tuple(classify_operand(o) for o in ops)
        # Preserve accumulator vs non-accumulator distinction in GP (al/ax/eax/rax have special short encodings)
        acc_sig = tuple(
            (k, d + ("_acc" if o.lower() in ("al", "ax", "eax", "rax") else ""))
            for o, (k, d) in zip(ops, sig)
        )
        shape_key = (bf.bits, pfx, mnem, acc_sig)
        if shape_key in shape_seen:
            continue
        shape_seen.add(shape_key)
        unique_forms.append((bf, pfx, mnem, ops, list(sig)))

    reg_swaps = REG_SWAPS_GP if suite == "gp" else REG_SWAPS_SIMD
    imm_vals = IMM_BOUNDARIES if full else IMM_BOUNDARIES_QUICK

    # In --quick mode, keep ALL immediate-bearing forms (fast & critical),
    # and sample reg/mem/kind perturbations across representative forms per (category, bits, mnem).
    cat_bits_counts: Dict[Tuple[str, int], int] = {}
    mnem_bits_seen: Set[Tuple[str, int, str]] = set()

    for bf, pfx, mnem, ops, sig in unique_forms:
        has_imm = any(k == "imm" for k, _ in sig)
        # 1. Immediate boundary perturbations (ALWAYS run on all imm-bearing forms, quick & full!)
        if has_imm:
            for oi, (k, _) in enumerate(sig):
                if k != "imm":
                    continue
                for iv in imm_vals:
                    new_ops = list(ops)
                    new_ops[oi] = iv
                    emit("imm_boundary", bf, new_ops, pfx, mnem)

        # Sampling filter for non-immediate perturbations in --quick mode
        if not full:
            # Test at least 1 form per (mnemonic, bits, operand_kinds_tuple) up to a cap per category
            kind_sig = "".join(k[0] for k, _ in sig)
            mkey = (mnem, bf.bits, kind_sig)
            if mkey in mnem_bits_seen:
                continue
            mnem_bits_seen.add(mkey)
            ckey = (bf.category, bf.bits)
            cnt = cat_bits_counts.get(ckey, 0)
            # Cap per (category, bits) in quick mode to keep default runtime fast
            cap = 20 if suite == "gp" else 12
            if cnt >= cap:
                continue
            cat_bits_counts[ckey] = cnt + 1

        # 2. Register class / width swaps
        swaps_this = reg_swaps if full else reg_swaps[:10]
        for oi, (k, _) in enumerate(sig):
            if k != "reg":
                continue
            cur = ops[oi].strip().lower()
            for r in swaps_this:
                if r == cur:
                    continue
                new_ops = list(ops)
                new_ops[oi] = r
                emit("reg_swap", bf, new_ops, pfx, mnem)

        # 3. Memory size keyword swaps
        for oi, (k, _) in enumerate(sig):
            if k != "mem":
                continue
            cur_sz, bracket = strip_mem_size(ops[oi])
            # Skip [abs ...] / [rel ...] for generic size swap? No, size keywords apply there too!
            for k_kw, o_kw in MEM_SIZE_SWAPS:
                if k_kw == cur_sz:
                    continue
                new_ops = list(ops)
                new_ops[oi] = f"{k_kw} {bracket}" if k_kw else bracket
                # Build oracle ops directly to preserve exact ptr translation
                or_ops = [ky_to_oracle_intel(o) for o in ops]
                or_bracket = ky_to_oracle_intel(bracket)
                or_ops[oi] = f"{o_kw} {or_bracket}" if o_kw else or_bracket
                emit("mem_size_swap", bf, new_ops, pfx, mnem, or_ops=or_ops)

        # 5. Operand-kind swaps (reg <-> mem <-> imm)
        dm = default_mem_for_bits(bf.bits)
        dr = default_reg_for_bits(bf.bits, is_simd=(suite == "simd"))
        for oi, (k, d) in enumerate(sig):
            if k == "reg":
                # reg -> mem (unsized + sized)
                for m_cand in (dm, f"dword {dm}" if bf.bits != 16 else f"word {dm}"):
                    new_ops = list(ops)
                    new_ops[oi] = m_cand
                    emit("op_kind_swap", bf, new_ops, pfx, mnem)
                # reg -> imm
                new_ops = list(ops)
                new_ops[oi] = "1"
                emit("op_kind_swap", bf, new_ops, pfx, mnem)
            elif k == "mem":
                # mem -> reg
                new_ops = list(ops)
                new_ops[oi] = dr
                emit("op_kind_swap", bf, new_ops, pfx, mnem)
                # mem -> imm
                new_ops = list(ops)
                new_ops[oi] = "1"
                emit("op_kind_swap", bf, new_ops, pfx, mnem)
            elif k == "imm":
                # imm -> reg (cl, ecx/rcx, xmm0)
                for rc in ("cl", dr):
                    new_ops = list(ops)
                    new_ops[oi] = rc
                    emit("op_kind_swap", bf, new_ops, pfx, mnem)
                # imm -> mem
                new_ops = list(ops)
                new_ops[oi] = dm
                emit("op_kind_swap", bf, new_ops, pfx, mnem)

    # 4. Displacement boundaries, scale values, invalid base/index combos
    # Apply to representative memory-taking forms in each mode (16/32/64)
    if suite == "gp":
        addr_templates: List[Tuple[int, str, str, str, str]] = [
            # (bits, category, mnemonic, prefix_before_mem, suffix_after_mem)
            (64, "addr_mode", "mov", "mov rax, ", ""),
            (64, "addr_mode", "mov", "mov ", ", rax"),
            (64, "addr_mode", "lea", "lea rax, ", ""),
            (64, "addr_mode", "add", "add qword ", ", 1"),
            (32, "addr_mode", "mov", "mov eax, ", ""),
            (32, "addr_mode", "lea", "lea eax, ", ""),
            (32, "addr_mode", "add", "add dword ", ", 1"),
            (16, "addr_mode", "mov", "mov ax, ", ""),
            (16, "addr_mode", "lea", "lea ax, ", ""),
            (16, "addr_mode", "add", "add word ", ", 1"),
        ]
    else:
        addr_templates = [
            (64, "SSE", "movups", "movups xmm0, ", ""),
            (64, "AVX", "vaddps", "vaddps ymm0, ymm1, ", ""),
            (64, "AVX512", "vmovups", "vmovups zmm0, ", ""),
            (64, "x87", "fld", "fld dword ", ""),
            (32, "SSE", "movups", "movups xmm0, ", ""),
            (16, "SSE", "movups", "movups xmm0, ", ""),
        ]

    for bits, cat, mnem, pre, suf in addr_templates:
        bf = BaseForm(cat, mnem, bits, f"{pre}{default_mem_for_bits(bits)}{suf}", "")
        base_r = {16: "bx", 32: "eax", 64: "rax"}[bits]
        idx_r = {16: "si", 32: "ecx", 64: "rcx"}[bits]
        # Displacements with base register
        for dv in DISP_BOUNDARIES:
            if dv.startswith("-"):
                mem = f"[{base_r} - {dv[1:]}]"
            else:
                mem = f"[{base_r} + {dv}]"
            ky_asm = f"{pre}{mem}{suf}"
            key = (bits, ky_asm.lower())
            if key not in seen:
                seen.add(key)
                out.append(PerturbCase("mem_addr_perturb", cat, mnem, bits, ky_asm, ky_to_oracle_intel(ky_asm), bf.ky_asm))
        # Bare [disp]
        for dv in ("-0x80000001", "-0x80000000", "-1", "0x7fffffff", "0x80000000", "0xffffffff", "0x100000000"):
            mem = f"[{dv}]"
            ky_asm = f"{pre}{mem}{suf}"
            key = (bits, ky_asm.lower())
            if key not in seen:
                seen.add(key)
                out.append(PerturbCase("mem_addr_perturb", cat, mnem, bits, ky_asm, ky_to_oracle_intel(ky_asm), bf.ky_asm))
        # Scales (32/64-bit)
        if bits in (32, 64):
            for sc in (1, 2, 3, 4, 5, 8, 16):
                mem = f"[{base_r} + {idx_r}*{sc}]"
                ky_asm = f"{pre}{mem}{suf}"
                key = (bits, ky_asm.lower())
                if key not in seen:
                    seen.add(key)
                    out.append(PerturbCase("mem_addr_perturb", cat, mnem, bits, ky_asm, ky_to_oracle_intel(ky_asm), bf.ky_asm))
        # Invalid base/index combos
        if bits == 64:
            bad_mems = [
                "[rax + rsp*2]", "[rsp + rsp]", "[rax + ecx]", "[rip + rax]",
                "[rip + rcx*2]", "[rdi + xmm1*4]", "[bx + si]",
            ]
        elif bits == 32:
            bad_mems = [
                "[eax + esp*4]", "[esp + esp]", "[eax + cx]", "[bx + ecx]",
                "[ax + si]", "[bx + bp]", "[si + di]",
            ]
        else:
            bad_mems = [
                "[ax + si]", "[bx + bp]", "[si + di]", "[bx + si*2]",
                "[eax + esp*4]", "[esp + esp]",
            ]
        for mem in bad_mems:
            ky_asm = f"{pre}{mem}{suf}"
            key = (bits, ky_asm.lower())
            if key not in seen:
                seen.add(key)
                out.append(PerturbCase("mem_addr_perturb", cat, mnem, bits, ky_asm, ky_to_oracle_intel(ky_asm), bf.ky_asm))

    # VSIB-specific addressing perturbations in SIMD
    if suite == "simd":
        bf_g = BaseForm("AVX2", "vgatherdps", 64, "vgatherdps xmm0, [rdi + xmm1*4], xmm2", "")
        vsib_mems = [
            "[rdi + xmm1*1]", "[rdi + xmm1*2]", "[rdi + xmm1*3]", "[rdi + xmm1*4]",
            "[rdi + xmm1*5]", "[rdi + xmm1*8]", "[rdi + xmm1*16]",
            "[rdi + rax*4]", "[rdi]", "[rdi + xmm1*4 + 0x7f]",
            "[rdi + xmm1*4 + 0x80]", "[rdi + xmm1*4 + 0x7fffffff]",
            "[rdi + xmm1*4 + 0x100000000]", "[rdi + xmm1*4 - 0x80000001]",
        ]
        for mem in vsib_mems:
            ky_asm = f"vgatherdps xmm0, dword {mem}, xmm2"
            key = (64, ky_asm.lower())
            if key not in seen:
                seen.add(key)
                out.append(PerturbCase("mem_addr_perturb", "AVX2", "vgatherdps", 64, ky_asm, ky_to_oracle_intel(ky_asm), bf_g.ky_asm))

    return out


# ---------------------------------------------------------------------------
# Batched Oracle & Sapphire Runners
# ---------------------------------------------------------------------------

def _llvm_mc_chunk(bits: int, insns: List[str]) -> Dict[int, Optional[bytes]]:
    """Run llvm-mc on a batch of instructions that may contain BOTH valid and invalid lines.

    Returns {local_idx: bytes_or_None}. Uses error line numbers from stderr to align
    accepted lines with stdout encodings; bisects on any ambiguity.
    """
    if not insns:
        return {}
    triple = LLVM_TRIPLE[bits]
    src = "\n".join(insns) + "\n"
    p = subprocess.run(
        [
            "llvm-mc",
            f"-triple={triple}",
            "-x86-asm-syntax=intel",
            "-output-asm-variant=1",
            "--show-encoding",
        ],
        input=src,
        text=True,
        capture_output=True,
    )
    err_lines: Set[int] = set()
    for ln in p.stderr.splitlines():
        m = LLVM_ERR_LINE_RE.search(ln)
        if m:
            err_lines.add(int(m.group(1)) - 1)  # 0-based

    encs: List[Optional[bytes]] = []
    for ln in p.stdout.splitlines():
        m = ENCODING_RE.search(ln)
        if not m:
            continue
        toks = [t.strip() for t in m.group(1).split(",") if t.strip()]
        try:
            encs.append(bytes(int(t, 16) for t in toks))
        except ValueError:
            encs.append(None)

    valid_indices = [i for i in range(len(insns)) if i not in err_lines]
    if len(valid_indices) == len(encs) and (p.returncode == 0 or len(err_lines) > 0):
        res: Dict[int, Optional[bytes]] = {i: None for i in err_lines}
        for vi, enc in zip(valid_indices, encs):
            res[vi] = enc
        return res

    # Ambiguity (e.g. a single line produced 2 encodings or a silent failure) -> bisect!
    if len(insns) == 1:
        if p.returncode == 0 and encs and all(e is not None for e in encs):
            return {0: b"".join(encs)}  # type: ignore[arg-type]
        return {0: None}

    mid = len(insns) // 2
    left = _llvm_mc_chunk(bits, insns[:mid])
    right = _llvm_mc_chunk(bits, insns[mid:])
    res = dict(left)
    for k, v in right.items():
        res[mid + k] = v
    return res


def run_llvm_mc_all(bits: int, insns: List[str], chunk_size: int = 500) -> Dict[int, Optional[bytes]]:
    res: Dict[int, Optional[bytes]] = {}
    chunks = [(i, insns[i:i + chunk_size]) for i in range(0, len(insns), chunk_size)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        futs = [(off, ex.submit(_llvm_mc_chunk, bits, ch)) for off, ch in chunks]
        for off, fut in futs:
            sub = fut.result()
            for k, v in sub.items():
                res[off + k] = v
    return res


def gas_check_one(bits: int, oracle_asm: str, fatal_warnings: bool = True) -> Tuple[Optional[bytes], str]:
    """Assemble a single instruction with GNU as (optionally --fatal-warnings)."""
    hdr = {
        64: ".intel_syntax noprefix\n.text\n",
        32: ".intel_syntax noprefix\n.code32\n.text\n",
        16: ".intel_syntax noprefix\n.code16\n.text\n",
    }[bits]
    as_flag = "--64" if bits == 64 else "--32"
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    with tempfile.TemporaryDirectory(dir=base_dir) as d:
        sfile = os.path.join(d, "t.s")
        ofile = os.path.join(d, "t.o")
        bfile = os.path.join(d, "t.bin")
        with open(sfile, "w") as f:
            f.write(hdr + oracle_asm + "\n")
        cmd = ["as", as_flag]
        if fatal_warnings:
            cmd.append("--fatal-warnings")
        cmd.extend([sfile, "-o", ofile])
        p = subprocess.run(cmd, text=True, capture_output=True)
        if p.returncode != 0:
            return None, (p.stderr or p.stdout).strip()
        p2 = subprocess.run(["objcopy", "-O", "binary", "-j", ".text", ofile, bfile],
                            text=True, capture_output=True)
        if p2.returncode != 0:
            return None, p2.stderr.strip()
        return open(bfile, "rb").read(), ""


def _sapphire_batch_list(bits: int, insns: List[str], tmpdir: str, tag: str) -> Tuple[bool, Dict[int, bytes], str, Optional[int]]:
    asm = os.path.join(tmpdir, f"{tag}.asm")
    out = os.path.join(tmpdir, f"{tag}.bin")
    lst = os.path.join(tmpdir, f"{tag}.lst")
    with open(asm, "w") as f:
        f.write(f"bits {bits}\n")
        for ins in insns:
            f.write(ins + "\n")
    p = subprocess.run(
        [SAPPHIRE_BIN, "build", "--target", "x86", "--list", lst, asm, "-o", out],
        text=True,
        capture_output=True,
    )
    if p.returncode != 0:
        err = (p.stderr or p.stdout).strip()
        # Try to extract 1-based line number (line 1 is `bits N`, so insn index = line - 2)
        m = re.search(r":(\d+):\s*error:", err)
        err_idx = (int(m.group(1)) - 2) if m else None
        return False, {}, err, err_idx
    raw = open(out, "rb").read()
    entries: List[Tuple[int, int]] = []
    with open(lst) as f:
        for line in f:
            m = re.match(r"^([0-9a-fA-F]{16})\s+.*?:(\d+)\)\s*$", line)
            if m:
                off = int(m.group(1), 16)
                idx = int(m.group(2)) - 2
                if 0 <= idx < len(insns):
                    entries.append((off, idx))
    res: Dict[int, bytes] = {}
    for k, (off, idx) in enumerate(entries):
        end = entries[k + 1][0] if k + 1 < len(entries) else len(raw)
        res[idx] = raw[off:end]
    return True, res, "", None


def run_sapphire_accepted_batch(bits: int, insns: List[str]) -> Tuple[Dict[int, bytes], Dict[int, str]]:
    """Fast batched Sapphire encoder for instructions expected to mostly succeed."""
    ok_map: Dict[int, bytes] = {}
    err_map: Dict[int, str] = {}
    if not insns:
        return ok_map, err_map
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None

    def run_chunk(chunk_id: int, indices: List[int]) -> Tuple[Dict[int, bytes], Dict[int, str]]:
        lok: Dict[int, bytes] = {}
        lerr: Dict[int, str] = {}
        with tempfile.TemporaryDirectory(dir=base_dir) as tmpdir:
            def solve(idxs: List[int]) -> None:
                if not idxs:
                    return
                sub = [insns[i] for i in idxs]
                ok, bmap, err, err_idx = _sapphire_batch_list(bits, sub, tmpdir, f"c{chunk_id}")
                if ok:
                    for li, gi in enumerate(idxs):
                        if li in bmap:
                            lok[gi] = bmap[li]
                        else:
                            lerr[gi] = "missing from listing"
                    return
                if len(idxs) == 1:
                    lerr[idxs[0]] = err.splitlines()[0] if err else "assemble failed"
                    return
                # If Sapphire pinpointed the exact failing line, record it and retry the rest!
                if err_idx is not None and 0 <= err_idx < len(idxs):
                    lerr[idxs[err_idx]] = err.splitlines()[0] if err else "assemble failed"
                    rem = idxs[:err_idx] + idxs[err_idx + 1:]
                    solve(rem)
                    return
                mid = len(idxs) // 2
                solve(idxs[:mid])
                solve(idxs[mid:])
            solve(indices)
        return lok, lerr

    CHUNK = 256
    chunks = [(ci, list(range(i, min(i + CHUNK, len(insns)))))
              for ci, i in enumerate(range(0, len(insns), CHUNK))]
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        for lok, lerr in ex.map(lambda a: run_chunk(*a), chunks):
            ok_map.update(lok)
            err_map.update(lerr)
    return ok_map, err_map


def run_sapphire_rejected_parallel(bits: int, insns: List[str]) -> Dict[int, Optional[bytes]]:
    """Run Sapphire on instructions expected to be rejected. Returns {idx: bytes_if_accepted_else_None}."""
    if not insns:
        return {}
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    results: Dict[int, Optional[bytes]] = {}
    with tempfile.TemporaryDirectory(dir=base_dir) as tmpdir:
        def check_one(item: Tuple[int, str]) -> Tuple[int, Optional[bytes]]:
            idx, ins = item
            asm = os.path.join(tmpdir, f"r{idx}.asm")
            out = os.path.join(tmpdir, f"r{idx}.bin")
            with open(asm, "w") as f:
                f.write(f"bits {bits}\n{ins}\n")
            p = subprocess.run(
                [SAPPHIRE_BIN, "build", "--target", "x86", asm, "-o", out],
                text=True,
                capture_output=True,
            )
            if p.returncode != 0:
                return idx, None
            b = open(out, "rb").read() if os.path.exists(out) else b""
            return idx, b

        with concurrent.futures.ThreadPoolExecutor(max_workers=16) as ex:
            for idx, b in ex.map(check_one, enumerate(insns)):
                results[idx] = b
    return results


# ---------------------------------------------------------------------------
# Documented SDM / Sapphire Adjudications (narrow, exact predicates)
# ---------------------------------------------------------------------------

_UNSIGNED_IMM8_MNEMS = {
    "in", "out", "int", "rol", "ror", "rcl", "rcr", "shl", "sal", "shr", "sar",
    "shld", "shrd", "bt", "bts", "btr", "btc", "rorx", "aam", "aad", "xabort", "hreset",
}
_UNSIGNED_IMM16_MNEMS = {"ret", "retn", "retf", "retfq"}


def _parse_int(s: str) -> Optional[int]:
    s = s.strip().lower()
    if not _IMM_RE.match(s):
        return None
    return int(s, 0)


def _is_out_of_range_imm(pc: PerturbCase) -> bool:
    """Return True iff the perturbed immediate in `pc` is strictly outside Sapphire's
    documented no-silent-truncation range for this instruction."""
    sp = split_insn(pc.ky_asm)
    if sp is None:
        return False
    _, mnem, ops = sp
    imm_vals = [_parse_int(o) for o in ops if _IMM_RE.match(o.strip())]
    if not imm_vals or any(v is None for v in imm_vals):
        return False
    # enter imm16, imm8 -> both unsigned [0, 65535] and [0, 255]
    if mnem == "enter" and len(imm_vals) == 2:
        v0, v1 = imm_vals[0], imm_vals[1]
        assert v0 is not None and v1 is not None
        return not (0 <= v0 <= 0xFFFF and 0 <= v1 <= 0xFF)
    v = imm_vals[-1]
    assert v is not None
    if mnem in _UNSIGNED_IMM8_MNEMS:
        return not (0 <= v <= 0xFF)
    if mnem in _UNSIGNED_IMM16_MNEMS:
        return not (0 <= v <= 0xFFFF)
    # Determine operand width from destination operand (or CPU mode for push)
    if mnem == "push":
        if pc.bits == 16:
            return not (-0x8000 <= v <= 0xFFFF)
        if pc.bits == 32:
            return not (-0x80000000 <= v <= 0xFFFFFFFF)
        return not (-0x80000000 <= v <= 0x7FFFFFFF)
    if ops:
        k0, d0 = classify_operand(ops[0])
        if k0 == "reg":
            if d0 in ("gp8", "gp8h", "gp8_rex", "gp8_ext"):
                return not (-0x80 <= v <= 0xFF)
            if d0 in ("gp16", "gp16_ext"):
                return not (-0x8000 <= v <= 0xFFFF)
            if d0 in ("gp32", "gp32_ext"):
                return not (-0x80000000 <= v <= 0xFFFFFFFF)
            if d0 in ("gp64", "gp64_ext"):
                if mnem in ("mov", "movabs"):
                    return False  # mov r64, imm64 accepts full 64-bit
                return not (-0x80000000 <= v <= 0x7FFFFFFF)
        elif k0 == "mem":
            if d0 == "byte":
                return not (-0x80 <= v <= 0xFF)
            if d0 == "word":
                return not (-0x8000 <= v <= 0xFFFF)
            if d0 == "dword":
                return not (-0x80000000 <= v <= 0xFFFFFFFF)
            if d0 == "qword":
                return not (-0x80000000 <= v <= 0x7FFFFFFF)
    return False


_EVEX_IMPLEMENTED_MNEMS = {"vmovdqu64", "vmovdqu32", "vmovdqa64", "vmovdqa32", "vmovups", "vmovaps"}


def _is_out_of_range_disp(pc: PerturbCase) -> bool:
    """Return True iff the numeric displacement inside [...] is strictly outside the
    addressing mode's representable displacement width."""
    m = re.search(r"\[([^\]]+)\]", pc.ky_asm)
    if not m:
        return False
    inner = m.group(1)
    # Extract signed displacement literal (ignore scale *N)
    dm = re.search(r"(?:^|([+-])\s*)(0x[0-9a-fA-F]+|\d+)(?!\s*\*)", inner)
    if not dm:
        # Handle bare negative `[-0x...]`
        dm2 = re.match(r"^\s*(-(?:0x[0-9a-fA-F]+|\d+))\s*$", inner)
        if not dm2:
            return False
        v = int(dm2.group(1), 0)
    else:
        sign = -1 if dm.group(1) == "-" else 1
        v = sign * int(dm.group(2), 0)
    if pc.bits == 16 and not re.search(r"\be[abcds][xip]\b", inner, re.I):
        return not (-0x8000 <= v <= 0xFFFF)
    if pc.bits == 32 or (pc.bits == 64 and re.search(r"\be[abcds][xip]\b", inner, re.I)):
        return not (-0x80000000 <= v <= 0xFFFFFFFF)
    return not (-0x80000000 <= v <= 0x7FFFFFFF)


def default_adjudicator(
    pc: PerturbCase,
    kb: Optional[bytes],
    lb: Optional[bytes],
    gb: Optional[bytes],
    gerr: str,
) -> Optional[str]:
    """Return a short adjudication tag if the disagreement is a documented SDM/Sapphire rule."""
    sp = split_insn(pc.ky_asm)
    pfx = sp[0] if sp else ""
    mnem = sp[1] if sp else pc.mnemonic
    ops = sp[2] if sp else []

    # 1. Deferred EVEX extensions (APX NDD, AVX-512F/VL beyond 64-bit 6 ZMM moves, AVX10.2) emitted by llvm-mc (0x62)
    if kb is None and lb is not None and len(lb) > 0 and lb[0] == 0x62:
        has_zmm = any("zmm" in o.lower() for o in ops)
        if not (pc.bits == 64 and has_zmm and mnem in _EVEX_IMPLEMENTED_MNEMS):
            return "deferred_evex"

    # 2. Sapphire no-silent-truncation policy for out-of-range immediates (any perturbation class)
    if kb is None and lb is not None and _is_out_of_range_imm(pc):
        return "imm_no_truncation"

    # 3. Displacement overflow / [rip + reg] / mov rax, [imm64] -> movabs
    if pc.pclass == "mem_addr_perturb" and kb is None and lb is not None:
        if gb is None:
            return "disp_no_truncation_or_rip_idx"
        if mnem == "mov" and pc.bits == 64 and len(lb) == 10 and lb[:2] in (b"\x48\xa1", b"\x48\xa3"):
            return "mov_moffs64_requires_movabs"
        if _is_out_of_range_disp(pc):
            return "disp_no_truncation"

    # 4. Sapphire matches GNU as exactly where llvm-mc disagrees (SDM-adjudicated)
    if kb is not None and lb is None and gb is not None and kb == gb:
        if mnem in ("invlpg", "clflush", "clflushopt", "clwb", "rstorssp", "clrssbsy",
                    "bound", "movsxd", "cvtsi2ss", "cvtsi2sd", "vcvtsi2ss", "vcvtsi2sd"):
            return "matches_gas_sdm"
    if kb is not None and lb is None and mnem in ("invlpg", "clflush", "clflushopt", "clwb"):
        return "untyped_mem_m_sdm"
    if kb is not None and lb is not None and gb is not None and kb == gb:
        return "matches_gas_encoding"

    # 5. Sapphire flat-binary direct immediate jmp/call target
    if mnem in ("jmp", "call") and len(ops) == 1 and _IMM_RE.match(ops[0]) and kb is not None and lb is None:
        return "direct_imm_target"

    # 6. Deliberate Sapphire / SDM rejections where llvm-mc is overly permissive
    if kb is None and lb is not None:
        # LOCK on register destination is #UD per Intel SDM Vol. 2A
        if pfx == "lock" and ops and classify_operand(ops[0])[0] == "reg":
            return "lock_reg_dst_ud"
        # VSIB gather dst/index/mask register overlap is #UD per Intel SDM Vol. 2C
        if mnem.startswith(("vgather", "vpgather")):
            regs = re.findall(r"\b[xyz]mm\d+\b", pc.ky_asm.lower())
            if len(regs) == 3 and len(set(regs)) < 3:
                return "vgather_reg_overlap_ud"
        # MOV CS, r/m is #UD per Intel SDM
        if mnem == "mov" and ops and ops[0].lower() == "cs":
            return "mov_cs_ud"
        # TPAUSE / UMWAIT require r32 per Intel SDM & GNU as
        if mnem in ("tpause", "umwait") and gb is None:
            return "waitpkg_r32_sdm"
        # AMD TBM bextr imm form (deferred)
        if mnem == "bextr" and len(ops) == 3 and _IMM_RE.match(ops[2]):
            return "deferred_tbm_bextr"
        # Explicit size required on ambiguous memory operands
        if mnem in ("push", "pop", "movzx", "movsx") and any(classify_operand(o) == ("mem", "none") for o in ops):
            return "explicit_mem_size_required"
        # x87 environment/state structs (m14/m28/m94/m108) reject scalar size keywords in Sapphire
        if mnem in ("fldenv", "fnstenv", "frstor", "fnsave") and ops and classify_operand(ops[0])[1] != "none":
            return "x87_env_unsized_only"
        # Invalid memory size keywords accepted by llvm-mc on jmp/call/ljmp/lcall/rstorssp/clrssbsy/bound
        if mnem in ("jmp", "call", "ljmp", "lcall", "rstorssp", "clrssbsy", "bound") and gb is None:
            return "llvm_mem_sz_quirk"
        # 64-bit jmp/call word/dword [mem] (16-bit near indirect is N.S. in 64-bit; far m16:16 requires ljmp/lcall)
        if mnem in ("jmp", "call") and pc.bits == 64 and ops and ops[0].lower().startswith(("word ", "dword ")):
            return "jmp_call_64_size_sdm"
        # llvm-mc parses `movsd [m], [m]` as string instruction `a5`/`66 a5` with warnings
        if mnem == "movsd" and lb in (b"\xa5", b"\x66\xa5"):
            return "llvm_movsd_string_alias"
        # Intel SDM separates [v]movd (r32) and [v]movq (r64)
        if mnem in ("movd", "vmovd") and any(classify_operand(o)[1] in ("gp64", "gp64_ext") for o in ops):
            return "movd_requires_r32"

    # 7. Oracle disagreement on encoding bytes (ONLY when gas rejects or disagrees with llvm-mc;
    #    any case where lb == gb != kb is a hard parity failure, never adjudicated).
    if kb is not None and lb is not None and gb is None:
        if mnem in ("jmp", "call", "ljmp", "lcall"):
            return "far_ind_sdm_encoding"

    return None


# ---------------------------------------------------------------------------
# Differential Acceptance Runner
# ---------------------------------------------------------------------------

AdjudicatorFn = Callable[[PerturbCase, Optional[bytes], Optional[bytes], Optional[bytes], str], Optional[str]]


def run_differential_acceptance(
    forms: Sequence[BaseForm],
    suite: str,
    full: bool,
    adjudicator: Optional[AdjudicatorFn] = None,
) -> Tuple[AcceptStats, List[AcceptFailure]]:
    """Run differential acceptance phase on all perturbed forms."""
    perturbs = generate_perturbations(forms, suite=suite, full=full)
    stats = AcceptStats()
    failures: List[AcceptFailure] = []

    by_bits: Dict[int, List[PerturbCase]] = {16: [], 32: [], 64: []}
    for pc in perturbs:
        by_bits[pc.bits].append(pc)

    for bits in (64, 32, 16):
        group = by_bits[bits]
        if not group:
            continue
        or_insns = [pc.oracle_asm for pc in group]
        llvm_res = run_llvm_mc_all(bits, or_insns)

        acc_indices = [i for i in range(len(group)) if llvm_res.get(i) is not None]
        rej_indices = [i for i in range(len(group)) if llvm_res.get(i) is None]

        # 1. Batch-check oracle-accepted cases in Sapphire
        acc_ky_insns = [group[i].ky_asm for i in acc_indices]
        ky_acc_bytes, ky_acc_errs = run_sapphire_accepted_batch(bits, acc_ky_insns)

        for li, gi in enumerate(acc_indices):
            pc = group[gi]
            lb = llvm_res[gi]
            kb = ky_acc_bytes.get(li)
            if kb is not None and kb == lb:
                stats.bump(pc.pclass, "accepted_both")
                continue
            # Disagreement! Cross-check GNU as (with --fatal-warnings)
            gb, gerr = gas_check_one(bits, pc.oracle_asm, fatal_warnings=True)
            if kb is not None and gb is not None and kb == gb:
                # Matches GNU as (documented oracle encoding disagreement)
                tag = adjudicator(pc, kb, lb, gb, gerr) if adjudicator is not None else None
                if tag is not None:
                    stats.bump(pc.pclass, "adjudicated", tag=tag)
                    continue
            if kb is None:
                # Sapphire rejected, llvm-mc accepted
                tag = adjudicator(pc, None, lb, gb, gerr) if adjudicator is not None else None
                if tag is not None:
                    stats.bump(pc.pclass, "adjudicated", tag=tag)
                    continue
                stats.bump(pc.pclass, "failed")
                ginfo = f"gas_fw={gb.hex()}" if gb is not None else f"gas_fw=REJ({gerr.splitlines()[0] if gerr else ''})"
                failures.append(AcceptFailure(
                    "ky_rej_oracle_acc", pc.pclass, pc.category, pc.mnemonic, bits,
                    pc.ky_asm, pc.oracle_asm,
                    f"ky=REJ({ky_acc_errs.get(li, '?')}) vs llvm={lb.hex() if lb else '?'} | {ginfo}"
                ))
            else:
                # Both accepted, bytes differ. Hard invariant: if llvm-mc and GNU as agree
                # (lb == gb), never allow an adjudication to mask the parity failure!
                tag = None
                if not (gb is not None and lb == gb) and adjudicator is not None:
                    tag = adjudicator(pc, kb, lb, gb, gerr)
                if tag is not None:
                    stats.bump(pc.pclass, "adjudicated", tag=tag)
                    continue
                stats.bump(pc.pclass, "failed")
                ginfo = f"gas_fw={gb.hex()}" if gb is not None else f"gas_fw=REJ"
                failures.append(AcceptFailure(
                    "byte_diff", pc.pclass, pc.category, pc.mnemonic, bits,
                    pc.ky_asm, pc.oracle_asm,
                    f"ky={kb.hex()} != llvm={lb.hex() if lb else '?'} | {ginfo}"
                ))

        # 2. Parallel-check oracle-rejected cases in Sapphire
        rej_ky_insns = [group[i].ky_asm for i in rej_indices]
        ky_rej_res = run_sapphire_rejected_parallel(bits, rej_ky_insns)

        for li, gi in enumerate(rej_indices):
            pc = group[gi]
            kb = ky_rej_res.get(li)
            if kb is None:
                stats.bump(pc.pclass, "rejected_both")
                continue
            # Sapphire accepted something llvm-mc rejected! Cross-check GNU as!
            gb, gerr = gas_check_one(bits, pc.oracle_asm, fatal_warnings=True)
            tag = adjudicator(pc, kb, None, gb, gerr) if adjudicator is not None else None
            if tag is not None:
                stats.bump(pc.pclass, "adjudicated", tag=tag)
                continue
            stats.bump(pc.pclass, "failed")
            ginfo = f"gas_fw={gb.hex()}" if gb is not None else "gas_fw=REJ"
            failures.append(AcceptFailure(
                "ky_acc_oracle_rej", pc.pclass, pc.category, pc.mnemonic, bits,
                pc.ky_asm, pc.oracle_asm,
                f"ky=ACC({kb.hex()}) vs llvm=REJ | {ginfo}"
            ))

    return stats, failures
