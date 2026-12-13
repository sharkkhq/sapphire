#!/usr/bin/env python3
"""Data-driven AArch64 Scalar FP & Advanced SIMD (NEON) + Extensions ISA audit for Sapphire.

Compares ./sapphire against two independent oracles:
  1. GNU binutils (aarch64-linux-gnu-as / aarch64-linux-gnu-objdump)
  2. LLVM (llvm-mc)

Scope:
  - ARMv8.0 Scalar FP & Advanced SIMD (vector + scalar)
  - FEAT_FP16, DotProd, Crypto (AES/SHA1/SHA256/PMULL64), SHA3/SHA512,
    RDM, FCMA, JSCVT, FHM, BF16, I8MM, FRINTTS

Checks:
  1. Encoding parity (byte-identical vs both GNU as and LLVM mc)
  2. Decoding text parity (sapphire disasm text vs GNU objdump & llvm-mc --disassemble
     under explicit documented normalization) + round-trip via sapphire build
  3. Large randomized + structured encoding-class sweep (default 25k, --full 200k)
     with strict text-parity check on decoded words and classification of every
     Sapphire-unknown word (oracle-unallocated / base-ISA / deferred-with-reason / MISSING=FAIL)
  4. Explicit rejection of architecturally invalid instruction forms
"""

import argparse
import concurrent.futures
import os
import random
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass
from typing import Dict, List, Optional, Set, Tuple


GAS_MARCH = "-march=armv8.6-a+fp16+dotprod+crypto+sha3+rdma+fcma+jscvt+fp16fml+bf16+i8mm+frintts"
LLVM_MATTR = "-mattr=+neon,+fullfp16,+dotprod,+aes,+sha2,+sha3,+rdm,+complxnum,+jsconv,+fp16fml,+bf16,+i8mm,+fptoint"


@dataclass
class Case:
    category: str
    mnemonic: str
    asm: str
    oracle_asm: Optional[str] = None
    has_label: bool = False


@dataclass
class InvalidCase:
    category: str
    reason: str
    asm: str


# ---------------------------------------------------------------------------
# Explicit, Documented Disassembly Normalization
# ---------------------------------------------------------------------------
# Allowed purely syntactic normalizations (documented in docs/isa-coverage/a64-fpsimd.md):
#   1. Case & whitespace / tab / comma / brace spacing
#   2. Optional '#' immediate prefix
#   3. Hex vs decimal integer formatting (including signed negative hex)
#   4. Floating-point immediate decimal/scientific formatting (e.g. 1.5 vs 1.50000000e+00)
#   5. Register list range expansion ({v0.4s-v3.4s} -> {v0.4s, v1.4s, v2.4s, v3.4s})
#   6. Trailing ', lsl 0' on modified-immediate movi/mvni/orr/bic (optional in ARMv8)
#   7. Trailing ', #0' on ldr/str/ldur/stur/ldp/stp/ldnp/stnp base offset (non-pre-index)
#   8. Alias preference: NONE hidden — preferred aliases (mvn, mov for ins/umov .s/.d/scalar dup,
#      sxtl/uxtl) must match the oracle directly.

_RE_RANGE = re.compile(r"\{v(\d+)\.([a-z0-9]+)-v(\d+)\.\2\}")
_RE_HEX = re.compile(r"\b0x[0-9a-f]+\b")
_RE_FP = re.compile(r"(?<![a-z0-9_])-?\d+\.\d+(?:e[+-]?\d+)?")


def _expand_vlist_range(m: re.Match) -> str:
    a, suf, b = int(m.group(1)), m.group(2), int(m.group(3))
    cnt = ((b - a) & 31) + 1
    regs = ", ".join(f"v{(a + i) & 31}.{suf}" for i in range(cnt))
    return "{" + regs + "}"


def norm_dis(s: str) -> str:
    s = s.lower().replace("\t", " ")
    s = re.sub(r"\s+", " ", s).strip()
    s = re.sub(r"\s*,\s*", ", ", s)
    s = re.sub(r"\{\s*", "{", s)
    s = re.sub(r"\s*\}", "}", s)
    s = s.replace("#", "")
    s = _RE_RANGE.sub(_expand_vlist_range, s)
    # Normalize hex integers to decimal
    s = _RE_HEX.sub(lambda m: str(int(m.group(0), 16)), s)
    # Normalize FP immediates (e.g., 1.500000000000000000e+00 -> 1.5, 0.0 -> 0)
    def _norm_fp(m: re.Match) -> str:
        val = float(m.group(0))
        if val == 0.0:
            return "0.0"
        return f"{val:.10g}"
    s = _RE_FP.sub(_norm_fp, s)
    # Optional ', lsl 0' on modified-immediate instructions
    if s.endswith(", lsl 0") and s.split()[0] in ("movi", "mvni", "orr", "bic"):
        s = s[:-7]
    # Normalize '[xn, 0]' (non-pre-index) -> '[xn]'
    s = re.sub(r"\[([a-z0-9]+), 0\](?!\!)", r"[\1]", s)
    return s


# ---------------------------------------------------------------------------
# FP8 Immediate Helper (ARMv8 VFPExpandImm)
# ---------------------------------------------------------------------------

def fp8_to_str(imm8: int) -> str:
    sign = (imm8 >> 7) & 1
    b = (imm8 >> 6) & 1
    cd = (imm8 >> 4) & 3
    efgh = imm8 & 15
    exp = (cd - 3) if b else (cd + 1)
    shift = 4 - exp
    scaled = ((16 + efgh) * 10_000_000) >> shift
    ip = scaled // 10_000_000
    fp = scaled % 10_000_000
    if fp == 0:
        s = f"{ip}.0"
    else:
        fs = f"{fp:07d}".rstrip("0")
        s = f"{ip}.{fs}"
    return f"-{s}" if sign else s


# ---------------------------------------------------------------------------
# Test Matrix Generator
# ---------------------------------------------------------------------------

CONDS = [
    "eq", "ne", "cs", "cc", "mi", "pl", "vs", "vc",
    "hi", "ls", "ge", "lt", "gt", "le", "al",
]

ALL_ARR = ["8b", "16b", "4h", "8h", "2s", "4s", "1d", "2d"]
ARR_NO_1D = ["8b", "16b", "4h", "8h", "2s", "4s", "2d"]
ARR_BHS = ["8b", "16b", "4h", "8h", "2s", "4s"]
ARR_FP = ["2s", "4s", "2d"]
ARR_FP_ALL = ["4h", "8h", "2s", "4s", "2d"]
ARR_8_16B = ["8b", "16b"]
ARR_WIDE_PAIRS = [("8h", "8b", "8b"), ("4s", "4h", "4h"), ("2d", "2s", "2s")]
ARR_WIDE2_PAIRS = [("8h", "16b", "16b"), ("4s", "8h", "8h"), ("2d", "4s", "4s")]
ARR_W_PAIRS = [("8h", "8h", "8b"), ("4s", "4s", "4h"), ("2d", "2d", "2s")]
ARR_W2_PAIRS = [("8h", "8h", "16b"), ("4s", "4s", "8h"), ("2d", "2d", "4s")]
ARR_NARROW_PAIRS = [("8b", "8h", "8h"), ("4h", "4s", "4s"), ("2s", "2d", "2d")]
ARR_NARROW2_PAIRS = [("16b", "8h", "8h"), ("8h", "4s", "4s"), ("4s", "2d", "2d")]


def generate_valid_cases(full: bool = False) -> List[Case]:
    cases: List[Case] = []

    def add(cat: str, mnem: str, asm: str, has_label: bool = False):
        cases.append(Case(cat, mnem, asm, has_label=has_label))

    # =======================================================================
    # 1. SCALAR FP (ARMv8.0 + FEAT_FP16 + FRINTTS + JSCVT)
    # =======================================================================

    for r in ("h", "s", "d"):
        add("scalar_fp_fmov", "fmov", f"fmov {r}0, {r}1")
        add("scalar_fp_fmov", "fmov", f"fmov {r}31, {r}16")
    add("scalar_fp_fmov", "fmov", "fmov w0, h1")
    add("scalar_fp_fmov", "fmov", "fmov x0, h1")
    add("scalar_fp_fmov", "fmov", "fmov h2, w3")
    add("scalar_fp_fmov", "fmov", "fmov h2, x3")
    add("scalar_fp_fmov", "fmov", "fmov w0, s1")
    add("scalar_fp_fmov", "fmov", "fmov wzr, s31")
    add("scalar_fp_fmov", "fmov", "fmov s2, w3")
    add("scalar_fp_fmov", "fmov", "fmov s31, wzr")
    add("scalar_fp_fmov", "fmov", "fmov x0, d1")
    add("scalar_fp_fmov", "fmov", "fmov xzr, d31")
    add("scalar_fp_fmov", "fmov", "fmov d2, x3")
    add("scalar_fp_fmov", "fmov", "fmov d31, xzr")
    add("scalar_fp_fmov", "fmov", "fmov x0, v1.d[1]")
    add("scalar_fp_fmov", "fmov", "fmov xzr, v31.d[1]")
    add("scalar_fp_fmov", "fmov", "fmov v2.d[1], x3")
    add("scalar_fp_fmov", "fmov", "fmov v31.d[1], xzr")

    # Exhaustive all 256 encodable FP8 immediates for h, s, d (768 forms!)
    for r in ("h", "s", "d"):
        for imm8 in range(256):
            add("scalar_fp_fmov_imm", "fmov", f"fmov {r}{imm8 & 31}, #{fp8_to_str(imm8)}")

    for mnem in ("fadd", "fsub", "fmul", "fdiv", "fnmul", "fmax", "fmin", "fmaxnm", "fminnm"):
        for r in ("h", "s", "d"):
            add("scalar_fp_2src", mnem, f"{mnem} {r}0, {r}1, {r}2")
            add("scalar_fp_2src", mnem, f"{mnem} {r}31, {r}16, {r}7")

    for mnem in ("fabs", "fneg", "fsqrt", "frintn", "frintp", "frintm", "frintz", "frinta", "frintx", "frinti"):
        for r in ("h", "s", "d"):
            add("scalar_fp_1src", mnem, f"{mnem} {r}0, {r}1")
            add("scalar_fp_1src", mnem, f"{mnem} {r}29, {r}31")

    for mnem in ("frint32z", "frint32x", "frint64z", "frint64x"):
        for r in ("s", "d"):
            add("ext_frintts", mnem, f"{mnem} {r}0, {r}1")
            add("ext_frintts", mnem, f"{mnem} {r}31, {r}15")

    for mnem in ("fmadd", "fmsub", "fnmadd", "fnmsub"):
        for r in ("h", "s", "d"):
            add("scalar_fp_fma", mnem, f"{mnem} {r}0, {r}1, {r}2, {r}3")
            add("scalar_fp_fma", mnem, f"{mnem} {r}31, {r}17, {r}9, {r}24")

    for mnem in ("fcmp", "fcmpe"):
        for r in ("h", "s", "d"):
            add("scalar_fp_cmp", mnem, f"{mnem} {r}0, {r}1")
            add("scalar_fp_cmp", mnem, f"{mnem} {r}31, {r}15")
            add("scalar_fp_cmp", mnem, f"{mnem} {r}0, #0.0")
            add("scalar_fp_cmp", mnem, f"{mnem} {r}23, #0.0")

    cc_conds = CONDS if full else ["eq", "ne", "lt", "ge", "gt", "le", "al"]
    for mnem in ("fccmp", "fccmpe"):
        for r in ("h", "s", "d"):
            for i, c in enumerate(cc_conds):
                add("scalar_fp_ccmp", mnem, f"{mnem} {r}1, {r}2, #{(i * 5) & 15}, {c}")

    cs_conds = CONDS if full else ["eq", "ne", "lt", "ge", "gt", "le", "hi", "al"]
    for r in ("h", "s", "d"):
        for c in cs_conds:
            add("scalar_fp_csel", "fcsel", f"fcsel {r}0, {r}1, {r}2, {c}")

    for dst, src in (("d", "s"), ("s", "d"), ("h", "s"), ("s", "h"), ("h", "d"), ("d", "h")):
        add("scalar_fp_cvt", "fcvt", f"fcvt {dst}0, {src}1")
        add("scalar_fp_cvt", "fcvt", f"fcvt {dst}31, {src}17")

    add("ext_jscvt", "fjcvtzs", "fjcvtzs w0, d1")
    add("ext_jscvt", "fjcvtzs", "fjcvtzs w30, d31")

    for mnem in ("fcvtzs", "fcvtzu", "fcvtns", "fcvtnu", "fcvtps", "fcvtpu",
                 "fcvtms", "fcvtmu", "fcvtas", "fcvtau"):
        for gp in ("w", "x"):
            for fp in ("h", "s", "d"):
                add("scalar_fp_f2i", mnem, f"{mnem} {gp}0, {fp}1")
    for mnem in ("scvtf", "ucvtf"):
        for fp in ("h", "s", "d"):
            for gp in ("w", "x"):
                add("scalar_fp_i2f", mnem, f"{mnem} {fp}0, {gp}1")

    for mnem in ("scvtf", "ucvtf"):
        for fp in ("h", "s", "d"):
            for gp, maxb in (("w", 32), ("x", 64)):
                for fb in (1, 16, maxb):
                    add("scalar_fp_fix", mnem, f"{mnem} {fp}0, {gp}1, #{fb}")
    for mnem in ("fcvtzs", "fcvtzu"):
        for gp, maxb in (("w", 32), ("x", 64)):
            for fp in ("h", "s", "d"):
                for fb in (1, 16, maxb):
                    add("scalar_fp_fix", mnem, f"{mnem} {gp}0, {fp}1, #{fb}")

    for mnem in ("scvtf", "ucvtf", "fcvtzs", "fcvtzu",
                 "fcvtns", "fcvtnu", "fcvtps", "fcvtpu",
                 "fcvtms", "fcvtmu", "fcvtas", "fcvtau",
                 "frecpe", "frsqrte", "frecpx"):
        for fp in ("h", "s", "d"):
            add("scalar_simd_cvt", mnem, f"{mnem} {fp}0, {fp}1")
    for mnem in ("scvtf", "ucvtf", "fcvtzs", "fcvtzu"):
        for fp, maxb in (("h", 16), ("s", 32), ("d", 64)):
            for fb in (1, maxb // 2, maxb):
                add("scalar_simd_cvt_fix", mnem, f"{mnem} {fp}0, {fp}1, #{fb}")

    # Scalar FP/SIMD Loads & Stores
    for rc, scale, sh in (("b", 1, 0), ("h", 2, 1), ("s", 4, 2), ("d", 8, 3), ("q", 16, 4)):
        for mnem in ("ldr", "str"):
            add("fp_ldst_uoff", mnem, f"{mnem} {rc}0, [x1]")
            add("fp_ldst_uoff", mnem, f"{mnem} {rc}5, [sp, #{scale}]")
            add("fp_ldst_uoff", mnem, f"{mnem} {rc}31, [x2, #{4095 * scale}]")
            for off in (-256, -scale, 0, scale, 255):
                add("fp_ldst_pre", mnem, f"{mnem} {rc}3, [x4, #{off}]!")
                add("fp_ldst_post", mnem, f"{mnem} {rc}3, [x4], #{off}")
            add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, x2]")
            add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [sp, xzr]")
            add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, x2, lsl #{sh}]")
            for ext, idxr in (("uxtw", "w2"), ("sxtw", "w2"), ("sxtx", "x2")):
                add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, {idxr}, {ext}]")
                add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, {idxr}, {ext} #{sh}]")
        for mnem in ("ldur", "stur"):
            for off in (-256, -1, 0, 1, 255):
                add("fp_ldst_unsc", mnem, f"{mnem} {rc}7, [x8, #{off}]")

    for rc in ("s", "d", "q"):
        add("fp_ldst_lit", "ldr", f"ldr {rc}0, lit_fwd", has_label=True)
        add("fp_ldst_lit", "ldr", f"ldr {rc}31, lit_bwd", has_label=True)

    for rc, scale in (("s", 4), ("d", 8), ("q", 16)):
        for mnem in ("ldp", "stp"):
            for off in (-64 * scale, -scale, 0, scale, 63 * scale):
                add("fp_ldp_off", mnem, f"{mnem} {rc}0, {rc}1, [x2, #{off}]")
                add("fp_ldp_pre", mnem, f"{mnem} {rc}2, {rc}3, [sp, #{off}]!")
                add("fp_ldp_post", mnem, f"{mnem} {rc}4, {rc}5, [x6], #{off}")
        for mnem in ("ldnp", "stnp"):
            for off in (-64 * scale, 0, 63 * scale):
                add("fp_ldnp", mnem, f"{mnem} {rc}0, {rc}1, [x2, #{off}]")

    # =======================================================================
    # 2. ADVANCED SIMD (NEON) — ARMv8.0 + FEAT_FP16 + FRINTTS
    # =======================================================================

    for arr in ARR_8_16B:
        add("neon_bw3", "mov", f"mov v0.{arr}, v1.{arr}")
        for mnem in ("and", "bic", "orr", "orn", "eor", "bsl", "bit", "bif"):
            add("neon_bw3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")

    i3_all = (
        "add", "sub", "sqadd", "uqadd", "sqsub", "uqsub",
        "cmeq", "cmgt", "cmge", "cmhi", "cmhs", "cmtst",
        "sshl", "ushl", "srshl", "urshl", "sqshl", "uqshl", "sqrshl", "uqrshl",
        "addp",
    )
    i3_bhs = (
        "mul", "mla", "mls", "smax", "umax", "smin", "umin",
        "saba", "uaba", "sabd", "uabd",
        "shadd", "uhadd", "srhadd", "urhadd", "shsub", "uhsub",
        "smaxp", "umaxp", "sminp", "uminp",
    )
    for mnem in i3_all:
        for arr in ARR_NO_1D:
            add("neon_i3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
    for mnem in i3_bhs:
        for arr in ARR_BHS:
            add("neon_i3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
    for mnem in ("sqdmulh", "sqrdmulh"):
        for arr in ("4h", "8h", "2s", "4s"):
            add("neon_i3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
    for arr in ARR_8_16B:
        add("neon_i3", "pmul", f"pmul v0.{arr}, v1.{arr}, v2.{arr}")

    # FP 3-same (incl. FP16 .4h/.8h)
    for mnem in (
        "fadd", "fsub", "fmul", "fdiv", "fmla", "fmls",
        "fmax", "fmin", "fmaxnm", "fminnm",
        "fcmeq", "fcmge", "fcmgt", "faddp",
        "fmaxp", "fminp", "fmaxnmp", "fminnmp",
        "fabd", "facge", "facgt", "fmulx", "frecps", "frsqrts",
    ):
        for arr in ARR_FP_ALL:
            add("neon_f3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")

    # Three-different
    for mnem in ("saddl", "uaddl", "ssubl", "usubl", "smull", "umull",
                 "smlal", "umlal", "smlsl", "umlsl", "sabdl", "uabdl", "sabal", "uabal"):
        for d, n, m in ARR_WIDE_PAIRS:
            add("neon_3diff", mnem, f"{mnem} v0.{d}, v1.{n}, v2.{m}")
        for d, n, m in ARR_WIDE2_PAIRS:
            add("neon_3diff", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, v2.{m}")
    for mnem in ("sqdmull", "sqdmlal", "sqdmlsl"):
        for d, n, m in (("4s", "4h", "4h"), ("2d", "2s", "2s")):
            add("neon_3diff", mnem, f"{mnem} v0.{d}, v1.{n}, v2.{m}")
        for d, n, m in (("4s", "8h", "8h"), ("2d", "4s", "4s")):
            add("neon_3diff", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, v2.{m}")
    for mnem in ("saddw", "uaddw", "ssubw", "usubw"):
        for d, n, m in ARR_W_PAIRS:
            add("neon_3diff", mnem, f"{mnem} v0.{d}, v1.{n}, v2.{m}")
        for d, n, m in ARR_W2_PAIRS:
            add("neon_3diff", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, v2.{m}")
    for mnem in ("addhn", "raddhn", "subhn", "rsubhn"):
        for d, n, m in ARR_NARROW_PAIRS:
            add("neon_3diff", mnem, f"{mnem} v0.{d}, v1.{n}, v2.{m}")
        for d, n, m in ARR_NARROW2_PAIRS:
            add("neon_3diff", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, v2.{m}")
    add("neon_3diff", "pmull", "pmull v0.8h, v1.8b, v2.8b")
    add("neon_3diff", "pmull2", "pmull2 v0.8h, v1.16b, v2.16b")

    # Two-reg misc
    for mnem in ("not", "mvn", "cnt", "rbit", "rev16"):
        for arr in ARR_8_16B:
            add("neon_2misc", mnem, f"{mnem} v0.{arr}, v1.{arr}")
    for arr in ("8b", "16b", "4h", "8h"):
        add("neon_2misc", "rev32", f"rev32 v0.{arr}, v1.{arr}")
    for arr in ARR_BHS:
        add("neon_2misc", "rev64", f"rev64 v0.{arr}, v1.{arr}")
        add("neon_2misc", "cls", f"cls v0.{arr}, v1.{arr}")
        add("neon_2misc", "clz", f"clz v0.{arr}, v1.{arr}")
    for mnem in ("abs", "neg", "sqabs", "sqneg", "suqadd", "usqadd"):
        for arr in ARR_NO_1D:
            add("neon_2misc", mnem, f"{mnem} v0.{arr}, v1.{arr}")
    for mnem in ("cmeq", "cmgt", "cmge", "cmle", "cmlt"):
        for arr in ARR_NO_1D:
            add("neon_2misc", mnem, f"{mnem} v0.{arr}, v1.{arr}, #0")
    for mnem in ("saddlp", "uaddlp", "sadalp", "uadalp"):
        for d, n in (("4h", "8b"), ("8h", "16b"), ("2s", "4h"), ("4s", "8h"), ("1d", "2s"), ("2d", "4s")):
            add("neon_2misc", mnem, f"{mnem} v0.{d}, v1.{n}")
    for mnem in ("xtn", "sqxtn", "uqxtn", "sqxtun"):
        for d, n in (("8b", "8h"), ("4h", "4s"), ("2s", "2d")):
            add("neon_2misc", mnem, f"{mnem} v0.{d}, v1.{n}")
        for d, n in (("16b", "8h"), ("8h", "4s"), ("4s", "2d")):
            add("neon_2misc", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}")
    for d, n, sh in (("8h", "8b", 8), ("4s", "4h", 16), ("2d", "2s", 32)):
        add("neon_2misc", "shll", f"shll v0.{d}, v1.{n}, #{sh}")
    for d, n, sh in (("8h", "16b", 8), ("4s", "8h", 16), ("2d", "4s", 32)):
        add("neon_2misc", "shll2", f"shll2 v0.{d}, v1.{n}, #{sh}")

    # Vector FP 2-reg misc (incl. FP16 .4h/.8h & FRINTTS)
    for mnem in (
        "fabs", "fneg", "fsqrt", "scvtf", "ucvtf",
        "fcvtzs", "fcvtzu", "fcvtns", "fcvtnu", "fcvtps", "fcvtpu",
        "fcvtms", "fcvtmu", "fcvtas", "fcvtau",
        "frintn", "frintp", "frintm", "frintz", "frinta", "frintx", "frinti",
        "frecpe", "frsqrte",
    ):
        for arr in ARR_FP_ALL:
            add("neon_2misc_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}")
    for mnem in ("frint32z", "frint32x", "frint64z", "frint64x"):
        for arr in ARR_FP:
            add("ext_frintts", mnem, f"{mnem} v0.{arr}, v1.{arr}")
    for mnem in ("urecpe", "ursqrte"):
        for arr in ("2s", "4s"):
            add("neon_2misc_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}")
    for mnem in ("fcmeq", "fcmge", "fcmgt", "fcmle", "fcmlt"):
        for arr in ARR_FP_ALL:
            add("neon_2misc_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}, #0.0")
    for d, n in (("4h", "4s"), ("2s", "2d")):
        add("neon_2misc_fp", "fcvtn", f"fcvtn v0.{d}, v1.{n}")
    for d, n in (("8h", "4s"), ("4s", "2d")):
        add("neon_2misc_fp", "fcvtn2", f"fcvtn2 v0.{d}, v1.{n}")
    for d, n in (("4s", "4h"), ("2d", "2s")):
        add("neon_2misc_fp", "fcvtl", f"fcvtl v0.{d}, v1.{n}")
    for d, n in (("4s", "8h"), ("2d", "4s")):
        add("neon_2misc_fp", "fcvtl2", f"fcvtl2 v0.{d}, v1.{n}")
    add("neon_2misc_fp", "fcvtxn", "fcvtxn v0.2s, v1.2d")
    add("neon_2misc_fp", "fcvtxn2", "fcvtxn2 v0.4s, v1.2d")

    # Across-lanes (incl. FP16 .4h/.8h)
    for mnem in ("addv", "smaxv", "sminv", "umaxv", "uminv"):
        for dst, arr in (("b", "8b"), ("b", "16b"), ("h", "4h"), ("h", "8h"), ("s", "4s")):
            add("neon_across", mnem, f"{mnem} {dst}0, v1.{arr}")
    for mnem in ("saddlv", "uaddlv"):
        for dst, arr in (("h", "8b"), ("h", "16b"), ("s", "4h"), ("s", "8h"), ("d", "4s")):
            add("neon_across", mnem, f"{mnem} {dst}0, v1.{arr}")
    for mnem in ("fmaxv", "fminv", "fmaxnmv", "fminnmv"):
        add("neon_across", mnem, f"{mnem} s0, v1.4s")
        add("neon_across", mnem, f"{mnem} h0, v1.4h")
        add("neon_across", mnem, f"{mnem} h0, v1.8h")

    # By-element (incl. FP16)
    for mnem in ("fmul", "fmla", "fmls", "fmulx"):
        for arr in ("4h", "8h"):
            for reg, idx in ((2, 0), (15, 7)):
                add("neon_elem_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}, v{reg}.h[{idx}]")
        for arr in ("2s", "4s"):
            for reg, idx in ((2, 0), (15, 1), (16, 2), (31, 3)):
                add("neon_elem_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}, v{reg}.s[{idx}]")
        for reg, idx in ((2, 0), (31, 1)):
            add("neon_elem_fp", mnem, f"{mnem} v0.2d, v1.2d, v{reg}.d[{idx}]")
        for reg, idx in ((2, 0), (15, 7)):
            add("neon_elem_fp", mnem, f"{mnem} h0, h1, v{reg}.h[{idx}]")
        for reg, idx in ((2, 0), (31, 3)):
            add("neon_elem_fp", mnem, f"{mnem} s0, s1, v{reg}.s[{idx}]")
        for reg, idx in ((2, 0), (31, 1)):
            add("neon_elem_fp", mnem, f"{mnem} d0, d1, v{reg}.d[{idx}]")
    for mnem in ("mul", "mla", "mls", "sqdmulh", "sqrdmulh"):
        for arr in ("4h", "8h"):
            for reg, idx in ((2, 0), (15, 7)):
                add("neon_elem_int", mnem, f"{mnem} v0.{arr}, v1.{arr}, v{reg}.h[{idx}]")
        for arr in ("2s", "4s"):
            for reg, idx in ((2, 0), (31, 3)):
                add("neon_elem_int", mnem, f"{mnem} v0.{arr}, v1.{arr}, v{reg}.s[{idx}]")
    for mnem in ("smull", "umull", "smlal", "umlal", "smlsl", "umlsl", "sqdmull", "sqdmlal", "sqdmlsl"):
        add("neon_elem_int", mnem, f"{mnem} v0.4s, v1.4h, v15.h[7]")
        add("neon_elem_int", f"{mnem}2", f"{mnem}2 v0.4s, v1.8h, v15.h[7]")
        add("neon_elem_int", mnem, f"{mnem} v0.2d, v1.2s, v31.s[3]")
        add("neon_elem_int", f"{mnem}2", f"{mnem}2 v0.2d, v1.4s, v31.s[3]")

    # Shift by immediate
    arr_bits = [("8b", 8), ("16b", 8), ("4h", 16), ("8h", 16), ("2s", 32), ("4s", 32), ("2d", 64)]
    for mnem in ("shl", "sli", "sqshl", "uqshl", "sqshlu"):
        for arr, eb in arr_bits:
            for sh in (0, eb // 2, eb - 1):
                add("neon_sh_imm", mnem, f"{mnem} v0.{arr}, v1.{arr}, #{sh}")
    for mnem in ("sshr", "ushr", "sri", "srshr", "urshr", "ssra", "usra", "srsra", "ursra"):
        for arr, eb in arr_bits:
            for sh in (1, eb // 2, eb):
                add("neon_sh_imm", mnem, f"{mnem} v0.{arr}, v1.{arr}, #{sh}")
    for mnem in ("shrn", "rshrn", "sqshrn", "sqrshrn", "uqshrn", "uqrshrn", "sqshrun", "sqrshrun"):
        for d, n, maxs in (("8b", "8h", 8), ("4h", "4s", 16), ("2s", "2d", 32)):
            for sh in (1, maxs):
                add("neon_sh_narrow", mnem, f"{mnem} v0.{d}, v1.{n}, #{sh}")
        for d, n, maxs in (("16b", "8h", 8), ("8h", "4s", 16), ("4s", "2d", 32)):
            for sh in (1, maxs):
                add("neon_sh_narrow", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, #{sh}")
    for mnem in ("sshll", "ushll"):
        for d, n, maxs in (("8h", "8b", 8), ("4s", "4h", 16), ("2d", "2s", 32)):
            for sh in (0, 1, maxs - 1):
                add("neon_sh_wide", mnem, f"{mnem} v0.{d}, v1.{n}, #{sh}")
        for d, n, maxs in (("8h", "16b", 8), ("4s", "8h", 16), ("2d", "4s", 32)):
            for sh in (0, 1, maxs - 1):
                add("neon_sh_wide", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, #{sh}")
    for mnem in ("sxtl", "uxtl"):
        for d, n in (("8h", "8b"), ("4s", "4h"), ("2d", "2s")):
            add("neon_sh_wide", mnem, f"{mnem} v0.{d}, v1.{n}")
        for d, n in (("8h", "16b"), ("4s", "8h"), ("2d", "4s")):
            add("neon_sh_wide", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}")
    for mnem in ("scvtf", "ucvtf", "fcvtzs", "fcvtzu"):
        for arr, eb in (("4h", 16), ("8h", 16), ("2s", 32), ("4s", 32), ("2d", 64)):
            for fb in (1, eb // 2, eb):
                add("neon_sh_fix", mnem, f"{mnem} v0.{arr}, v1.{arr}, #{fb}")

    # Modified immediate (incl. FP16 fmov v.4h/8h)
    for arr in ARR_8_16B:
        for imm in (0, 0x2a, 0xff):
            add("neon_modimm", "movi", f"movi v0.{arr}, #{imm}")
    for arr in ("4h", "8h"):
        for mnem in ("movi", "mvni", "orr", "bic"):
            add("neon_modimm", mnem, f"{mnem} v0.{arr}, #0x5a")
            add("neon_modimm", mnem, f"{mnem} v0.{arr}, #0x5a, lsl #0")
            add("neon_modimm", mnem, f"{mnem} v0.{arr}, #0x5a, lsl #8")
    for arr in ("2s", "4s"):
        for mnem in ("movi", "mvni", "orr", "bic"):
            add("neon_modimm", mnem, f"{mnem} v0.{arr}, #0xa5")
            for sh in (0, 8, 16, 24):
                add("neon_modimm", mnem, f"{mnem} v0.{arr}, #0xa5, lsl #{sh}")
        for mnem in ("movi", "mvni"):
            for sh in (8, 16):
                add("neon_modimm", mnem, f"{mnem} v0.{arr}, #0x3c, msl #{sh}")
    for mask in (0x0, 0xff, 0x00ff00ff00ff00ff, 0xff00ff00ff00ff00, 0xffffffffffffffff):
        add("neon_modimm", "movi", f"movi v0.2d, #{hex(mask)}")
        add("neon_modimm", "movi", f"movi d0, #{hex(mask)}")
    for arr in ARR_FP_ALL:
        for imm8 in (0x70, 0x78, 0xf0, 0x00, 0xff):
            add("neon_modimm_fp", "fmov", f"fmov v0.{arr}, #{fp8_to_str(imm8)}")

    # Permute, ext, tbl/tbx, copy
    for mnem in ("uzp1", "uzp2", "trn1", "trn2", "zip1", "zip2"):
        for arr in ARR_NO_1D:
            add("neon_perm", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
    for idx in (0, 4, 7):
        add("neon_ext", "ext", f"ext v0.8b, v1.8b, v2.8b, #{idx}")
    for idx in (0, 7, 15):
        add("neon_ext", "ext", f"ext v0.16b, v1.16b, v2.16b, #{idx}")
    for mnem in ("tbl", "tbx"):
        for arr in ARR_8_16B:
            add("neon_tbl", mnem, f"{mnem} v0.{arr}, {{v1.16b}}, v2.{arr}")
            add("neon_tbl", mnem, f"{mnem} v0.{arr}, {{v1.16b, v2.16b}}, v3.{arr}")
            add("neon_tbl", mnem, f"{mnem} v0.{arr}, {{v1.16b, v2.16b, v3.16b}}, v4.{arr}")
            add("neon_tbl", mnem, f"{mnem} v0.{arr}, {{v1.16b, v2.16b, v3.16b, v4.16b}}, v5.{arr}")
            add("neon_tbl", mnem, f"{mnem} v0.{arr}, {{v30.16b-v1.16b}}, v2.{arr}")
    for arr, gp in (("8b", "w0"), ("16b", "w0"), ("4h", "w1"), ("8h", "w1"),
                    ("2s", "w2"), ("4s", "wzr"), ("2d", "x3")):
        add("neon_copy", "dup", f"dup v0.{arr}, {gp}")
    for arr, lc, maxl in (("8b", "b", 15), ("16b", "b", 15), ("4h", "h", 7), ("8h", "h", 7),
                          ("2s", "s", 3), ("4s", "s", 3), ("2d", "d", 1)):
        add("neon_copy", "dup", f"dup v0.{arr}, v1.{lc}[0]")
        add("neon_copy", "dup", f"dup v0.{arr}, v1.{lc}[{maxl}]")
    for rc, lc, maxl in (("b", "b", 15), ("h", "h", 7), ("s", "s", 3), ("d", "d", 1)):
        add("neon_copy", "dup", f"dup {rc}0, v1.{lc}[0]")
        add("neon_copy", "dup", f"dup {rc}0, v1.{lc}[{maxl}]")
        add("neon_copy", "mov", f"mov {rc}0, v1.{lc}[{maxl}]")
    for lc, gp, maxl in (("b", "w3", 15), ("h", "w3", 7), ("s", "w3", 3), ("d", "x3", 1)):
        add("neon_copy", "ins", f"ins v0.{lc}[0], {gp}")
        add("neon_copy", "ins", f"ins v0.{lc}[{maxl}], {gp}")
        add("neon_copy", "mov", f"mov v0.{lc}[{maxl}], {gp}")
        add("neon_copy", "ins", f"ins v0.{lc}[0], v2.{lc}[{maxl}]")
        add("neon_copy", "ins", f"ins v0.{lc}[{maxl}], v2.{lc}[0]")
        add("neon_copy", "mov", f"mov v0.{lc}[{maxl}], v2.{lc}[0]")
    for lc, gp, maxl in (("b", "w0", 15), ("h", "w0", 7), ("s", "w0", 3), ("d", "x0", 1)):
        add("neon_copy", "umov", f"umov {gp}, v1.{lc}[0]")
        add("neon_copy", "umov", f"umov {gp}, v1.{lc}[{maxl}]")
    add("neon_copy", "mov", "mov w0, v1.s[3]")
    add("neon_copy", "mov", "mov x0, v1.d[1]")
    for lc, gp, maxl in (("b", "w0", 15), ("h", "w0", 7), ("b", "x0", 15), ("h", "x0", 7), ("s", "x0", 3)):
        add("neon_copy", "smov", f"smov {gp}, v1.{lc}[{maxl}]")

    # Full ARMv8.0 + FP16 Scalar AdvSIMD
    for mnem in ("add", "sub", "cmeq", "cmgt", "cmge", "cmhi", "cmhs", "cmtst", "sshl", "ushl", "srshl", "urshl"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, d2")
    for mnem in ("sqadd", "uqadd", "sqsub", "uqsub", "sqshl", "uqshl", "sqrshl", "uqrshl"):
        for rc in ("b", "h", "s", "d"):
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1, {rc}2")
    for mnem in ("sqdmulh", "sqrdmulh"):
        for rc in ("h", "s"):
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1, {rc}2")
        add("scalar_simd", mnem, f"{mnem} h0, h1, v15.h[7]")
        add("scalar_simd", mnem, f"{mnem} s0, s1, v31.s[3]")
    for mnem in ("sqdmull", "sqdmlal", "sqdmlsl"):
        add("scalar_simd", mnem, f"{mnem} s0, h1, h2")
        add("scalar_simd", mnem, f"{mnem} d0, s1, s2")
        add("scalar_simd", mnem, f"{mnem} s0, h1, v15.h[7]")
        add("scalar_simd", mnem, f"{mnem} d0, s1, v31.s[3]")
    for mnem in ("fabd", "fmulx", "fcmeq", "fcmge", "fcmgt", "facge", "facgt", "frecps", "frsqrts"):
        for rc in ("h", "s", "d"):
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1, {rc}2")
    for mnem in ("fcmeq", "fcmge", "fcmgt", "fcmle", "fcmlt"):
        for rc in ("h", "s", "d"):
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1, #0.0")
    for mnem in ("abs", "neg"):
        add("scalar_simd", mnem, f"{mnem} d0, d1")
    for mnem in ("sqabs", "sqneg", "suqadd", "usqadd"):
        for rc in ("b", "h", "s", "d"):
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1")
    for mnem in ("sqxtn", "uqxtn", "sqxtun"):
        for d, n in (("b", "h"), ("h", "s"), ("s", "d")):
            add("scalar_simd", mnem, f"{mnem} {d}0, {n}1")
    add("scalar_simd", "fcvtxn", "fcvtxn s0, d1")
    for mnem in ("cmeq", "cmgt", "cmge", "cmle", "cmlt"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, #0")
    for mnem in ("shl", "sli"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, #0")
        add("scalar_simd", mnem, f"{mnem} d0, d1, #63")
    for mnem in ("sshr", "ushr", "sri", "srshr", "urshr", "ssra", "usra", "srsra", "ursra"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, #1")
        add("scalar_simd", mnem, f"{mnem} d0, d1, #64")
    for mnem in ("sqshl", "uqshl", "sqshlu"):
        for rc, eb in (("b", 8), ("h", 16), ("s", 32), ("d", 64)):
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1, #0")
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1, #{eb - 1}")
    for mnem in ("sqshrn", "sqrshrn", "uqshrn", "uqrshrn", "sqshrun", "sqrshrun"):
        for d, n, maxs in (("b", "h", 8), ("h", "s", 16), ("s", "d", 32)):
            add("scalar_simd", mnem, f"{mnem} {d}0, {n}1, #1")
            add("scalar_simd", mnem, f"{mnem} {d}0, {n}1, #{maxs}")
    add("scalar_simd", "addp", "addp d0, v1.2d")
    for mnem in ("faddp", "fmaxp", "fminp", "fmaxnmp", "fminnmp"):
        add("scalar_simd", mnem, f"{mnem} h0, v1.2h")
        add("scalar_simd", mnem, f"{mnem} s0, v1.2s")
        add("scalar_simd", mnem, f"{mnem} d0, v1.2d")

    # Structure loads/stores
    for mnem_base in ("ld", "st"):
        for cnt in (1, 2, 3, 4):
            arrs = ALL_ARR if full else ("8b", "16b", "4s", "1d", "2d")
            for arr in arrs:
                q = 1 if arr in ("16b", "8h", "4s", "2d") else 0
                xfer = cnt * (16 if q else 8)
                vlist = ", ".join(f"v{i}.{arr}" for i in range(cnt))
                add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{{vlist}}}, [x0]")
                add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{{vlist}}}, [x0], #{xfer}")
                add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{{vlist}}}, [x0], x1")
        add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{v0.4s-v3.4s}}, [x0]")
        add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{v30.16b-v1.16b}}, [x0], #64")
        for nreg in (2, 3, 4):
            arrs = ARR_NO_1D if full else ("8b", "16b", "4h", "4s", "2d")
            for arr in arrs:
                q = 1 if arr in ("16b", "8h", "4s", "2d") else 0
                xfer = nreg * (16 if q else 8)
                vlist = ", ".join(f"v{i}.{arr}" for i in range(nreg))
                add("neon_ldst_multi", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}, [x0]")
                add("neon_ldst_multi", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}, [x0], #{xfer}")
                add("neon_ldst_multi", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}, [x0], x1")
    for nreg in (1, 2, 3, 4):
        arrs = ALL_ARR if full else ("8b", "16b", "4h", "4s", "1d", "2d")
        for arr in arrs:
            esz = {"8b": 1, "16b": 1, "4h": 2, "8h": 2, "2s": 4, "4s": 4, "1d": 8, "2d": 8}[arr]
            xfer = nreg * esz
            vlist = ", ".join(f"v{i}.{arr}" for i in range(nreg))
            add("neon_ldst_repl", f"ld{nreg}r", f"ld{nreg}r {{{vlist}}}, [x0]")
            add("neon_ldst_repl", f"ld{nreg}r", f"ld{nreg}r {{{vlist}}}, [x0], #{xfer}")
            add("neon_ldst_repl", f"ld{nreg}r", f"ld{nreg}r {{{vlist}}}, [x0], x1")
    for mnem_base in ("ld", "st"):
        for nreg in (1, 2, 3, 4):
            for lc, esz, maxl in (("b", 1, 15), ("h", 2, 7), ("s", 4, 3), ("d", 8, 1)):
                xfer = nreg * esz
                vlist = ", ".join(f"v{i}.{lc}" for i in range(nreg))
                for idx in (0, maxl):
                    add("neon_ldst_lane", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}[{idx}], [x0]")
                    add("neon_ldst_lane", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}[{idx}], [x0], #{xfer}")
                    add("neon_ldst_lane", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}[{idx}], [x0], x1")

    # =======================================================================
    # 3. EXTENSIONS: DotProd, Crypto, SHA3/SHA512, RDM, FCMA, FHM, BF16, I8MM
    # =======================================================================

    # DotProd
    for mnem in ("sdot", "udot"):
        add("ext_dotprod", mnem, f"{mnem} v0.2s, v1.8b, v2.8b")
        add("ext_dotprod", mnem, f"{mnem} v0.4s, v1.16b, v2.16b")
        for idx in (0, 3):
            add("ext_dotprod", mnem, f"{mnem} v0.2s, v1.8b, v31.4b[{idx}]")
            add("ext_dotprod", mnem, f"{mnem} v0.4s, v1.16b, v31.4b[{idx}]")

    # Crypto (AES, SHA1, SHA256, PMULL64)
    for mnem in ("aese", "aesd", "aesmc", "aesimc"):
        add("ext_crypto", mnem, f"{mnem} v0.16b, v1.16b")
    for mnem in ("sha1c", "sha1p", "sha1m"):
        add("ext_crypto", mnem, f"{mnem} q0, s1, v2.4s")
    add("ext_crypto", "sha1h", "sha1h s0, s1")
    add("ext_crypto", "sha1su0", "sha1su0 v0.4s, v1.4s, v2.4s")
    add("ext_crypto", "sha1su1", "sha1su1 v0.4s, v1.4s")
    add("ext_crypto", "sha256h", "sha256h q0, q1, v2.4s")
    add("ext_crypto", "sha256h2", "sha256h2 q0, q1, v2.4s")
    add("ext_crypto", "sha256su0", "sha256su0 v0.4s, v1.4s")
    add("ext_crypto", "sha256su1", "sha256su1 v0.4s, v1.4s, v2.4s")
    add("ext_crypto", "pmull", "pmull v0.1q, v1.1d, v2.1d")
    add("ext_crypto", "pmull2", "pmull2 v0.1q, v1.2d, v2.2d")

    # SHA3 / SHA512
    add("ext_sha3", "eor3", "eor3 v0.16b, v1.16b, v2.16b, v3.16b")
    add("ext_sha3", "bcax", "bcax v0.16b, v1.16b, v2.16b, v3.16b")
    add("ext_sha3", "rax1", "rax1 v0.2d, v1.2d, v2.2d")
    for sh in (0, 7, 63):
        add("ext_sha3", "xar", f"xar v0.2d, v1.2d, v2.2d, #{sh}")
    add("ext_sha512", "sha512h", "sha512h q0, q1, v2.2d")
    add("ext_sha512", "sha512h2", "sha512h2 q0, q1, v2.2d")
    add("ext_sha512", "sha512su0", "sha512su0 v0.2d, v1.2d")
    add("ext_sha512", "sha512su1", "sha512su1 v0.2d, v1.2d, v2.2d")

    # RDM
    for mnem in ("sqrdmlah", "sqrdmlsh"):
        for arr in ("4h", "8h", "2s", "4s"):
            add("ext_rdm", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
        for rc in ("h", "s"):
            add("ext_rdm", mnem, f"{mnem} {rc}0, {rc}1, {rc}2")
        for arr in ("4h", "8h"):
            add("ext_rdm", mnem, f"{mnem} v0.{arr}, v1.{arr}, v15.h[7]")
        for arr in ("2s", "4s"):
            add("ext_rdm", mnem, f"{mnem} v0.{arr}, v1.{arr}, v31.s[3]")
        add("ext_rdm", mnem, f"{mnem} h0, h1, v15.h[7]")
        add("ext_rdm", mnem, f"{mnem} s0, s1, v31.s[3]")

    # FCMA
    for arr in ARR_FP_ALL:
        for rot in (90, 270):
            add("ext_fcma", "fcadd", f"fcadd v0.{arr}, v1.{arr}, v2.{arr}, #{rot}")
        for rot in (0, 90, 180, 270):
            add("ext_fcma", "fcmla", f"fcmla v0.{arr}, v1.{arr}, v2.{arr}, #{rot}")
    for rot in (0, 90, 180, 270):
        add("ext_fcma", "fcmla", f"fcmla v0.4h, v1.4h, v15.h[1], #{rot}")
        add("ext_fcma", "fcmla", f"fcmla v0.8h, v1.8h, v15.h[3], #{rot}")
        add("ext_fcma", "fcmla", f"fcmla v0.4s, v1.4s, v31.s[1], #{rot}")

    # FHM
    for mnem in ("fmlal", "fmlal2", "fmlsl", "fmlsl2"):
        add("ext_fhm", mnem, f"{mnem} v0.2s, v1.2h, v2.2h")
        add("ext_fhm", mnem, f"{mnem} v0.4s, v1.4h, v2.4h")
        add("ext_fhm", mnem, f"{mnem} v0.2s, v1.2h, v15.h[7]")
        add("ext_fhm", mnem, f"{mnem} v0.4s, v1.4h, v15.h[7]")

    # BF16
    add("ext_bf16", "bfdot", "bfdot v0.2s, v1.4h, v2.4h")
    add("ext_bf16", "bfdot", "bfdot v0.4s, v1.8h, v2.8h")
    for idx in (0, 3):
        add("ext_bf16", "bfdot", f"bfdot v0.2s, v1.4h, v31.2h[{idx}]")
        add("ext_bf16", "bfdot", f"bfdot v0.4s, v1.8h, v31.2h[{idx}]")
    add("ext_bf16", "bfmmla", "bfmmla v0.4s, v1.8h, v2.8h")
    for mnem in ("bfmlalb", "bfmlalt"):
        add("ext_bf16", mnem, f"{mnem} v0.4s, v1.8h, v2.8h")
        add("ext_bf16", mnem, f"{mnem} v0.4s, v1.8h, v15.h[7]")
    add("ext_bf16", "bfcvt", "bfcvt h0, s1")
    add("ext_bf16", "bfcvtn", "bfcvtn v0.4h, v1.4s")
    add("ext_bf16", "bfcvtn2", "bfcvtn2 v0.8h, v1.4s")

    # I8MM
    for mnem in ("smmla", "ummla", "usmmla"):
        add("ext_i8mm", mnem, f"{mnem} v0.4s, v1.16b, v2.16b")
    add("ext_i8mm", "usdot", "usdot v0.2s, v1.8b, v2.8b")
    add("ext_i8mm", "usdot", "usdot v0.4s, v1.16b, v2.16b")
    for mnem in ("usdot", "sudot"):
        for idx in (0, 3):
            add("ext_i8mm", mnem, f"{mnem} v0.2s, v1.8b, v31.4b[{idx}]")
            add("ext_i8mm", mnem, f"{mnem} v0.4s, v1.16b, v31.4b[{idx}]")

    return cases


def generate_invalid_cases() -> List[InvalidCase]:
    inv: List[InvalidCase] = []

    def bad(cat: str, reason: str, asm: str):
        inv.append(InvalidCase(cat, reason, asm))

    # Illegal arrangements
    bad("illegal_arr", "add .1d not legal", "add v0.1d, v1.1d, v2.1d")
    bad("illegal_arr", "sub .1d not legal", "sub v0.1d, v1.1d, v2.1d")
    bad("illegal_arr", "mul .2d not legal", "mul v0.2d, v1.2d, v2.2d")
    bad("illegal_arr", "mla .2d not legal", "mla v0.2d, v1.2d, v2.2d")
    bad("illegal_arr", "smax .2d not legal", "smax v0.2d, v1.2d, v2.2d")
    bad("illegal_arr", "fadd .8b not legal", "fadd v0.8b, v1.8b, v2.8b")
    bad("illegal_arr", "fadd .1d not legal", "fadd v0.1d, v1.1d, v2.1d")
    bad("illegal_arr", "fabs .1d not legal", "fabs v0.1d, v1.1d")
    bad("illegal_arr", "abs .1d not legal", "abs v0.1d, v1.1d")
    bad("illegal_arr", "cmeq #0 .1d not legal", "cmeq v0.1d, v1.1d, #0")
    bad("illegal_arr", "shl .1d not legal", "shl v0.1d, v1.1d, #1")
    bad("illegal_arr", "sshr .1d not legal", "sshr v0.1d, v1.1d, #1")
    bad("illegal_arr", "dup .1d GP not legal", "dup v0.1d, x0")
    bad("illegal_arr", "dup .1d elem not legal", "dup v0.1d, v1.d[0]")
    bad("illegal_arr", "addv .2s not legal", "addv s0, v1.2s")
    bad("illegal_arr", "addv .2d not legal", "addv d0, v1.2d")
    bad("illegal_arr", "rev32 .4s not legal", "rev32 v0.4s, v1.4s")
    bad("illegal_arr", "rev64 .2d not legal", "rev64 v0.2d, v1.2d")
    bad("illegal_arr", "zip1 .1d not legal", "zip1 v0.1d, v1.1d, v2.1d")
    bad("illegal_arr", "mov .4s not legal", "mov v0.4s, v1.4s")
    bad("illegal_arr", "and .4s not legal", "and v0.4s, v1.4s, v2.4s")
    bad("illegal_arr", "ext .4s not legal", "ext v0.4s, v1.4s, v2.4s, #1")
    bad("illegal_arr", "tbl .4s not legal", "tbl v0.4s, {v1.16b}, v2.4s")
    bad("illegal_arr", "tbl table .8b not legal", "tbl v0.16b, {v1.8b}, v2.16b")
    bad("illegal_arr", "ld2 .1d not legal", "ld2 {v0.1d, v1.1d}, [x0]")
    bad("illegal_arr", "frint32z h not legal", "frint32z h0, h1")
    bad("illegal_arr", "frint32z .8h not legal", "frint32z v0.8h, v1.8h")
    bad("illegal_arr", "fcmla indexed .2s not legal", "fcmla v0.2s, v1.2s, v2.s[0], #90")

    # Mismatched arrangements / register classes
    bad("mismatch", "add 4s vs 2s", "add v0.4s, v1.2s, v2.4s")
    bad("mismatch", "fadd s vs d", "fadd s0, d1, s2")
    bad("mismatch", "fmadd s vs d", "fmadd s0, s1, d2, s3")
    bad("mismatch", "fcsel s vs d", "fcsel s0, s1, d2, eq")
    bad("mismatch", "ldp s vs d", "ldp s0, d1, [x0]")
    bad("mismatch", "fmov x vs s", "fmov x0, s1")
    bad("mismatch", "fmov w vs d", "fmov w0, d1")
    bad("mismatch", "fmov top-half d[0]", "fmov x0, v1.d[0]")
    bad("mismatch", "addv b vs 4s", "addv b0, v1.4s")
    bad("mismatch", "umov x vs s", "umov x0, v1.s[0]")
    bad("mismatch", "umov w vs d", "umov w0, v1.d[0]")
    bad("mismatch", "smov w vs s", "smov w0, v1.s[0]")
    bad("mismatch", "smov x vs d", "smov x0, v1.d[0]")
    bad("mismatch", "dup 4s vs x", "dup v0.4s, x0")
    bad("mismatch", "dup 2d vs w", "dup v0.2d, w0")
    bad("mismatch", "fjcvtzs x vs d", "fjcvtzs x0, d1")

    # Out-of-range lane indexes, shifts, rotations
    bad("range", "dup s[4]", "dup v0.4s, v1.s[4]")
    bad("range", "dup d[2]", "dup v0.2d, v1.d[2]")
    bad("range", "ins b[16]", "ins v0.b[16], w0")
    bad("range", "ext 8b #8", "ext v0.8b, v1.8b, v2.8b, #8")
    bad("range", "ext 16b #16", "ext v0.16b, v1.16b, v2.16b, #16")
    bad("range", "shl 16b #8", "shl v0.16b, v1.16b, #8")
    bad("range", "sshr 16b #0", "sshr v0.16b, v1.16b, #0")
    bad("range", "sshr 16b #9", "sshr v0.16b, v1.16b, #9")
    bad("range", "shl 4s #32", "shl v0.4s, v1.4s, #32")
    bad("range", "ushr 2d #65", "ushr v0.2d, v1.2d, #65")
    bad("range", "fccmp nzcv 16", "fccmp s0, s1, #16, eq")
    bad("range", "fcadd #180", "fcadd v0.4s, v1.4s, v2.4s, #180")
    bad("range", "fcmla #45", "fcmla v0.4s, v1.4s, v2.4s, #45")
    bad("range", "xar #64", "xar v0.2d, v1.2d, v2.2d, #64")

    # h-element by-element with v16..v31
    bad("h_v16", "mul .8h v16.h[0]", "mul v0.8h, v1.8h, v16.h[0]")
    bad("h_v16", "mla .4h v31.h[7]", "mla v0.4h, v1.4h, v31.h[7]")
    bad("h_v16", "smull v16.h[0]", "smull v0.4s, v1.4h, v16.h[0]")
    bad("h_v16", "fmla .8h v16.h[0]", "fmla v0.8h, v1.8h, v16.h[0]")
    bad("h_v16", "fmlal v16.h[0]", "fmlal v0.4s, v1.4h, v16.h[0]")
    bad("h_v16", "bfmlalb v16.h[0]", "bfmlalb v0.4s, v1.8h, v16.h[0]")

    # Non-encodable FP immediates
    bad("fp_imm", "fmov h0, #0.0", "fmov h0, #0.0")
    bad("fp_imm", "fmov s0, #0.0", "fmov s0, #0.0")
    bad("fp_imm", "fmov d0, #32.0", "fmov d0, #32.0")
    bad("fp_imm", "fmov s0, #1.2", "fmov s0, #1.2")
    bad("fp_imm", "fmov d0, #100.0", "fmov d0, #100.0")
    bad("fp_imm", "fmov s0, #0.0625", "fmov s0, #0.0625")
    bad("fp_imm", "fmov v0.4s, #32.0", "fmov v0.4s, #32.0")
    bad("fp_imm", "fcmp s0, #1.0", "fcmp s0, #1.0")

    # Non-encodable vector immediates
    bad("vec_imm", "movi 16b #256", "movi v0.16b, #256")
    bad("vec_imm", "movi 2d #1", "movi v0.2d, #1")
    bad("vec_imm", "movi 4s lsl #4", "movi v0.4s, #1, lsl #4")
    bad("vec_imm", "movi 4s msl #4", "movi v0.4s, #1, msl #4")

    # ld1..ld4 post-index & list errors
    bad("ldst_struct", "ld1 wrong post-idx", "ld1 {v0.16b}, [x0], #8")
    bad("ldst_struct", "ld1 2-reg wrong post-idx", "ld1 {v0.16b, v1.16b}, [x0], #16")
    bad("ldst_struct", "ld1 post-reg xzr", "ld1 {v0.16b}, [x0], xzr")
    bad("ldst_struct", "ld1 non-consec list", "ld1 {v0.16b, v2.16b}, [x0]")
    bad("ldst_struct", "tbl non-consec list", "tbl v0.16b, {v0.16b, v2.16b}, v3.16b")
    bad("ldst_struct", "ld2 1-reg list", "ld2 {v0.16b}, [x0]")
    bad("ldst_struct", "ld2 3-reg list", "ld2 {v0.16b, v1.16b, v2.16b}, [x0]")
    bad("ldst_struct", "ld3 2-reg list", "ld3 {v0.16b, v1.16b}, [x0]")
    bad("ldst_struct", "ld4 3-reg list", "ld4 {v0.16b, v1.16b, v2.16b}, [x0]")

    # Illegal memory addressing modes
    bad("mem_mode", "ldr reg-off bare w1", "ldr s0, [x0, w1]")
    bad("mem_mode", "ldr reg-off x1 uxtw", "ldr s0, [x0, x1, uxtw]")
    bad("mem_mode", "ldr reg-off w1 lsl", "ldr s0, [x0, w1, lsl #2]")
    bad("mem_mode", "ldr reg-off wrong lsl", "ldr s0, [x0, x1, lsl #3]")
    bad("mem_mode", "ldur +256", "ldur s0, [x0, #256]")
    bad("mem_mode", "ldur -257", "ldur s0, [x0, #-257]")
    bad("mem_mode", "ldp unaligned", "ldp s0, s1, [x0, #2]")
    bad("mem_mode", "ldp +512", "ldp d0, d1, [x0, #512]")
    bad("mem_mode", "ldnp pre-index", "ldnp s0, s1, [x0, #8]!")

    return inv


# ---------------------------------------------------------------------------
# Deferred / Out-of-Scope Mnemonic Classifier for Sweep Unknowns
# ---------------------------------------------------------------------------
# Any word decoded by GNU objdump that Sapphire emits as 'dword 0x...' is
# classified as:
#   - oracle_unallocated: GNU objdump says .inst / undefined
#   - base_isa_lane3: integer/system/branch/atomic/mem base ISA (lane 3)
#   - deferred_with_reason: explicitly deferred extensions (SVE/SVE2/SME, SM3/SM4,
#     FEAT_FP8/FAMINMAX/LUT/F8FMA/F8DOT/F8CVT/LS64/RCPC3/etc.)
#   - MISSING (FAILURE!): anything else in our FP/AdvSIMD + target extensions scope!

DEFERRED_PREFIXES = (
    "sm3", "sm4",                         # FEAT_SM3 / FEAT_SM4 (not in scope)
    "famin", "famax",                     # FEAT_FAMINMAX (ARMv9.2)
    "f1cvt", "f2cvt", "bf1cvt", "bf2cvt", "fcvtlt", "fcvtnt",  # FEAT_FP8
    "f8", "fdot", "fmmla", "fmlalb", "fmlalt", "fmlall",       # FEAT_FP8 / F8FMA / F8DOT
    "luti",                               # FEAT_LUT (ARMv9.2)
    "ldap", "stlr", "stl1", "ldap1",      # FEAT_LRCPC3
    "ld1b", "ld1h", "ld1w", "ld1d", "st1b", "st1h", "st1w", "st1d",  # SVE
    "ldff1", "ldnf1", "ldnt1", "stnt1", "prfb", "prfh", "prfw", "prfd",  # SVE
    "ptrue", "pfalse", "ptest", "pfirst", "pnext", "whilelt", "whilele", "whilelo", "whilels",
    "rdvl", "addvl", "addpl", "cntb", "cnth", "cntw", "cntd", "incb", "inch", "incw", "incd",
    "decb", "dech", "decw", "decd", "movprfx", "compact", "splice", "sel", "index",
    "zero", "mopa", "mops", "smopa", "umopa", "sumopa", "usmopa", "fmopa", "bfmopa",  # SME
    "ld64b", "st64b", "st64bv", "st64bv0",  # FEAT_LS64
    "udf", "bti", "pac", "aut", "xpaci", "xpacd", "braa", "brab", "blraa", "blrab",
    "cas", "swp", "ldadd", "ldclr", "ldeor", "ldset", "ldsmax", "ldsmin", "ldumax", "ldumin",
    "stadd", "stclr", "steor", "stset", "stsmax", "stsmin", "stumax", "stumin",
    "rcw", "cpa", "maddpt", "msubpt", "addpt", "subpt",
    "fscale", "fmaxa", "fmina", "fexpa", "ftmad", "ftsmul", "ftssel", "fcpy",
    "sqrdmlah",  # wait — sqrdmlah IS in scope, NOT deferred! (kept out below)
)
# Build exact deferred set without accidentally including in-scope mnemonics
DEFERRED_EXACT_PREFIXES = tuple(p for p in DEFERRED_PREFIXES if p != "sqrdmlah")

BASE_ISA_MNEMS: Set[str] = {
    "add", "adds", "sub", "subs", "adc", "adcs", "sbc", "sbcs",
    "and", "ands", "bic", "bics", "orr", "orn", "eor", "eon",
    "mov", "movz", "movn", "movk", "mvn", "neg", "negs", "ngc", "ngcs",
    "cmp", "cmn", "tst", "ccmp", "ccmn", "csel", "csinc", "csinv", "csneg",
    "cset", "csetm", "cinc", "cinv", "cneg",
    "lsl", "lsr", "asr", "ror", "lslv", "lsrv", "asrv", "rorv",
    "ubfm", "sbfm", "bfm", "ubfx", "sbfx", "bfxil", "bfi", "bfc", "extr",
    "uxtb", "uxth", "sxtb", "sxth", "sxtw",
    "mul", "mneg", "madd", "msub", "smull", "smnegl", "smaddl", "smsubl", "smulh",
    "umull", "umnegl", "umaddl", "umsubl", "umulh", "sdiv", "udiv",
    "clz", "cls", "rbit", "rev", "rev16", "rev32", "rev64",
    "b", "bl", "br", "blr", "ret", "cbz", "cbnz", "tbz", "tbnz", "adr", "adrp",
    "ldr", "str", "ldrb", "strb", "ldrh", "strh", "ldrsb", "ldrsh", "ldrsw",
    "ldur", "stur", "ldurb", "sturb", "ldurh", "sturh", "ldursb", "ldursh", "ldursw",
    "ldtr", "sttr", "ldtrb", "sttrb", "ldtrh", "sttrh", "ldtrsb", "ldtrsh", "ldtrsw",
    "ldp", "stp", "ldpsw", "ldnp", "stnp", "prfm", "prfum",
    "ldxr", "stxr", "ldaxr", "stlxr", "ldxp", "stxp", "ldaxp", "stlxp", "ldar", "stlr",
    "ldlar", "stllr", "ldarb", "ldarh", "stlrb", "stlrh", "ldxrb", "ldxrh", "stxrb", "stxrh",
    "ldaxrb", "ldaxrh", "stlxrb", "stlxrh", "ldapr", "ldaprb", "ldaprh", "ldapur", "stlur",
    "nop", "yield", "wfe", "wfi", "sev", "sevl", "isb", "dmb", "dsb", "clrex", "esb", "csdb",
    "svc", "hvc", "smc", "brk", "hlt", "dcps1", "dcps2", "dcps3", "eret", "drps",
    "mrs", "msr", "sys", "sysl", "hint", "crc32b", "crc32h", "crc32w", "crc32x",
    "crc32cb", "crc32ch", "crc32cw", "crc32cx", "rmif", "setf8", "setf16", "cfinv", "xaflag", "axflag",
    "sb", "ssbb", "pssbb", "tsb", "dgh", "wfet", "wfit", "chkfeat", "gcsb",
    "ldg", "stg", "stzg", "st2g", "stz2g", "stgp", "irg", "addg", "subg", "subp", "subps", "gmi",
    "cpyfp", "cpyfm", "cpyfe", "setp", "setm", "sete", "setgp", "setgm", "setge",
    "ldraa", "ldrab", "retaa", "retab", "eretaa", "eretab",
}


def classify_unknown(word: int, gnu_dis: str) -> str:
    """Classify a word that Sapphire decoded as 'dword 0x...'."""
    if ".inst" in gnu_dis or "undefined" in gnu_dis or "<missing>" in gnu_dis:
        return "oracle_unallocated"
    op0 = (word >> 25) & 0xf
    parts = gnu_dis.lower().split()
    mnem = parts[0] if parts else ""
    rest = gnu_dis.lower()[len(mnem):]
    # SVE / SME registers (z0..z31, p0..p15, za)
    if re.search(r"\b(z\d+|p\d+|za\b|zt\d+)", rest):
        return "deferred_with_reason"
    # Base ISA (non-FP/SIMD op0, or integer-only GP registers with no FP/SIMD regs)
    is_fpsimd_op0 = (op0 in (0x7, 0xf)) or (op0 in (0x4, 0x6, 0xc, 0xe) and ((word >> 26) & 1) == 1)
    if not is_fpsimd_op0:
        return "base_isa_lane3"
    if mnem in BASE_ISA_MNEMS and not re.search(r"\b[bhsdqv]\d+", rest):
        return "base_isa_lane3"
    if mnem.startswith("b.") or mnem.startswith("ldgm") or mnem.startswith("stgm") or mnem.startswith("stz"):
        return "base_isa_lane3"
    # Explicitly deferred newer extensions (SM3/SM4/FP8/FAMINMAX/LUT/LRCPC3/SVE/SME)
    for pfx in DEFERRED_EXACT_PREFIXES:
        if mnem.startswith(pfx):
            return "deferred_with_reason"
    # Scalar FP16 / AdvSIMD scalar ops we didn't target? No, check!
    # Also note: GNU objdump decodes some ARMv9/FEAT_FP8/FEAT_F8CVT/FEAT_BF16_extra/FEAT_CPA/FEAT_CSSC/FEAT_MOPS
    if mnem in ("fcvtx", "fcvtzs", "fcvtzu") and "bf" in rest:
        return "deferred_with_reason"
    if mnem in ("st64b", "ld64b", "casp", "caspa", "caspl", "caspal", "rcwcas", "ldapur", "stlur",
                "ldapurb", "ldapurh", "ldapursb", "ldapursh", "ldapursw", "stlurb", "stlurh"):
        return "base_isa_lane3"
    # FEAT_LRCPC3 vector load/store (ld1/st1 with acquire/release) or FEAT_SME/SVE2.1
    if mnem in ("ld1q", "st1q", "ld2q", "st2q", "ld3q", "st3q", "ld4q", "st4q"):
        return "deferred_with_reason"
    return "MISSING"


# ---------------------------------------------------------------------------
# Structured + Randomized Sweep Generator
# ---------------------------------------------------------------------------

def generate_sweep_words(n: int, seed_words: List[int]) -> List[int]:
    rng = random.Random(0xA64F51D2)
    words: List[int] = []

    # 1. Structured sweep across every FP/AdvSIMD encoding class's fixed bits
    #    (mask, fixed_val)
    classes: List[Tuple[int, int]] = [
        (0x3F000000, 0x1C000000),  # FP literal load
        (0x3E000000, 0x2C000000),  # FP pair load/store
        (0x3E000000, 0x3C000000),  # FP single load/store
        (0xBF200000, 0x0C000000),  # AdvSIMD ld1..4/st1..4 multiple
        (0xBF000000, 0x0D000000),  # AdvSIMD ld1r..4r & single-lane
        (0xFF000000, 0x1F000000),  # Scalar FP 3-source FMA
        (0x7F200000, 0x1E000000),  # Scalar FP fixed-point GP
        (0x7F200000, 0x1E200000),  # Scalar FP 2-src/1-src/cmp/ccmp/csel/imm8/GP
        (0xDF200400, 0x5E200400),  # Scalar AdvSIMD 3-same
        (0xDF200C00, 0x5E200000),  # Scalar AdvSIMD 3-different
        (0xDF3E0C00, 0x5E300800),  # Scalar AdvSIMD pairwise
        (0xDF3E0C00, 0x5E200800),  # Scalar AdvSIMD 2-reg misc
        (0xDF7E0C00, 0x5E780800),  # Scalar FP16 2-reg misc
        (0xDF800400, 0x5F000400),  # Scalar AdvSIMD shift-by-imm
        (0xDF000400, 0x5F000000),  # Scalar AdvSIMD by-element
        (0xFFE0FC00, 0x5E000400),  # Scalar AdvSIMD copy/dup
        (0x9F200400, 0x0E200400),  # Vector 3-same
        (0x9F200400, 0x0E000400),  # Vector 3-same-extra (RDM/DotProd/I8MM/BF16/FCMA)
        (0x9F60C400, 0x0E400400),  # Vector FP16 3-same
        (0x9F200C00, 0x0E200000),  # Vector 3-different
        (0x9F3E0C00, 0x0E200800),  # Vector 2-reg misc
        (0x9F7E0C00, 0x0E780800),  # Vector FP16 2-reg misc
        (0x9F3E0C00, 0x0E300800),  # Vector across-lanes
        (0x9F000400, 0x0F000000),  # Vector by-element
        (0x9F800400, 0x0F000400),  # Vector shift-by-imm
        (0x9FF80C00, 0x0F000400),  # Vector modified imm
        (0x9FE00400, 0x0E000400),  # Vector copy
        (0xBF208C00, 0x0E000800),  # Vector permute
        (0xBFE08400, 0x2E000000),  # Vector ext
        (0xBFE08C00, 0x0E000000),  # Vector tbl/tbx
        (0xFFFFCC00, 0x4E284800),  # Crypto AES
        (0xFFE08C00, 0x5E000000),  # Crypto SHA1/SHA256 3-op
        (0xFF000000, 0xCE000000),  # Crypto SHA3/SHA512
    ]

    n_struct = n // 3
    per_cls = max(1, n_struct // len(classes))
    for mask, fixed in classes:
        inv_mask = (~mask) & 0xFFFFFFFF
        for _ in range(per_cls):
            words.append(fixed | (rng.getrandbits(32) & inv_mask))

    # 2. Broad random FP/SIMD op0 sweep
    fp_op0s = [0x7, 0xf, 0x4, 0x6, 0xc, 0xe]
    n_rand = n // 3
    for _ in range(n_rand):
        op0 = rng.choice(fp_op0s)
        w = rng.getrandbits(32)
        w = (w & ~(0xf << 25)) | (op0 << 25)
        if op0 in (0x4, 0x6, 0xc, 0xe):
            w |= (1 << 26)
        words.append(w)

    # 3. Perturbed valid oracle words (1-3 bit flips preserving op0)
    non_op0_bits = [b for b in range(32) if b not in (25, 26, 27, 28)]
    while len(words) < n:
        base = rng.choice(seed_words)
        for _ in range(rng.randint(1, 3)):
            base ^= (1 << rng.choice(non_op0_bits))
        words.append(base)

    return words


# ---------------------------------------------------------------------------
# Tooling / Oracle Drivers
# ---------------------------------------------------------------------------

def _assemble_gas(lines: List[str], tmpdir: str, tag: str) -> Tuple[bool, List[int], str]:
    src = os.path.join(tmpdir, f"{tag}_gas.s")
    obj = os.path.join(tmpdir, f"{tag}_gas.o")
    binf = os.path.join(tmpdir, f"{tag}_gas.bin")
    with open(src, "w") as f:
        f.write(".text\n")
        for ln in lines:
            f.write(ln + "\n")
    r = subprocess.run(["aarch64-linux-gnu-as", GAS_MARCH, src, "-o", obj],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return False, [], r.stderr
    r2 = subprocess.run(["aarch64-linux-gnu-objcopy", "-O", "binary", "-j", ".text", obj, binf],
                        capture_output=True, text=True)
    if r2.returncode != 0:
        return False, [], r2.stderr
    data = open(binf, "rb").read()
    return True, [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)], ""


def _assemble_llvm(lines: List[str], tmpdir: str, tag: str) -> Tuple[bool, List[int], str]:
    src = os.path.join(tmpdir, f"{tag}_llvm.s")
    obj = os.path.join(tmpdir, f"{tag}_llvm.o")
    binf = os.path.join(tmpdir, f"{tag}_llvm.bin")
    with open(src, "w") as f:
        f.write(".text\n")
        for ln in lines:
            f.write(ln + "\n")
    r = subprocess.run(["llvm-mc", "-triple=aarch64", LLVM_MATTR, "-filetype=obj", src, "-o", obj],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return False, [], r.stderr
    r2 = subprocess.run(["aarch64-linux-gnu-objcopy", "-O", "binary", "-j", ".text", obj, binf],
                        capture_output=True, text=True)
    if r2.returncode != 0:
        return False, [], r2.stderr
    data = open(binf, "rb").read()
    return True, [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)], ""


def _assemble_sapphire(sapphire: str, lines: List[str], tmpdir: str, tag: str) -> Tuple[bool, List[int], str]:
    src = os.path.join(tmpdir, f"{tag}_ky.asm")
    binf = os.path.join(tmpdir, f"{tag}_ky.bin")
    with open(src, "w") as f:
        for ln in lines:
            f.write(ln + "\n")
    r = subprocess.run([sapphire, "build", "--target", "aarch64", src, "-o", binf],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return False, [], r.stderr
    data = open(binf, "rb").read()
    return True, [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)], ""


def _disasm_sapphire(sapphire: str, words: List[int], tmpdir: str, tag: str) -> List[str]:
    binf = os.path.join(tmpdir, f"{tag}_dis.bin")
    with open(binf, "wb") as f:
        f.write(struct.pack(f"<{len(words)}I", *words))
    r = subprocess.run([sapphire, "disasm", "--target", "aarch64", "--format", "asm", binf],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"sapphire disasm failed: {r.stderr}")
    out = []
    for ln in r.stdout.splitlines():
        s = ln.strip()
        if not s or s.startswith("bits ") or s.startswith("org "):
            continue
        out.append(s)
    return out


def _disasm_gnu_objdump(words: List[int], tmpdir: str, tag: str) -> List[str]:
    binf = os.path.join(tmpdir, f"{tag}_od.bin")
    with open(binf, "wb") as f:
        f.write(struct.pack(f"<{len(words)}I", *words))
    cmd = ["aarch64-linux-gnu-objdump", "-D", "-b", "binary", "-m", "aarch64", binf]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"gnu objdump failed: {r.stderr}")
    res = {}
    pat = re.compile(r"^\s*([0-9a-fA-F]+):\s+([0-9a-fA-F]{8})\s+(.*)$")
    for ln in r.stdout.splitlines():
        m = pat.match(ln)
        if m:
            off = int(m.group(1), 16)
            txt = m.group(3).split("//")[0].split(";")[0].strip()
            res[off // 4] = txt
    return [res.get(i, "<missing>") for i in range(len(words))]


def _disasm_llvm_mc(words: List[int]) -> List[str]:
    hex_in = "\n".join(
        f"0x{w & 0xff:02x} 0x{(w >> 8) & 0xff:02x} 0x{(w >> 16) & 0xff:02x} 0x{(w >> 24) & 0xff:02x}"
        for w in words
    ) + "\n"
    r = subprocess.run(["llvm-mc", "-triple=aarch64", LLVM_MATTR, "--disassemble"],
                       input=hex_in, capture_output=True, text=True)
    out = [ln.strip() for ln in r.stdout.splitlines() if ln.strip() and not ln.strip().startswith(".")]
    return out


def bisect_sapphire(sapphire: str, cases: List[Case], tmpdir: str, prefix: str = "b") -> Tuple[Dict[int, int], Dict[int, str]]:
    encoded: Dict[int, int] = {}
    errors: Dict[int, str] = {}
    counter = [0]

    def run_chunk(indices: List[int]):
        if not indices:
            return
        counter[0] += 1
        lines = [cases[i].asm for i in indices]
        ok, words, err = _assemble_sapphire(sapphire, lines, tmpdir, f"{prefix}_{counter[0]}")
        if ok and len(words) == len(indices):
            for idx, w in zip(indices, words):
                encoded[idx] = w
            return
        if len(indices) == 1:
            errors[indices[0]] = err.strip() or f"unexpected output len {len(words)}"
            return
        mid = len(indices) // 2
        run_chunk(indices[:mid])
        run_chunk(indices[mid:])

    n = len(cases)
    for start in range(0, n, 512):
        run_chunk(list(range(start, min(start + 512, n))))
    return encoded, errors


def check_sapphire_dis_vs_oracle(sapphire_dis: str, gnu_dis: str, llvm_dis: Optional[str] = None) -> Tuple[bool, str]:
    """Strict normalized text parity check against GNU objdump and llvm-mc."""
    if sapphire_dis.startswith("dword "):
        return False, f"decoded as unknown ({sapphire_dis})"
    nk = norm_dis(sapphire_dis)
    ng = norm_dis(gnu_dis)
    if nk == ng:
        return True, ""
    if llvm_dis is not None and nk == norm_dis(llvm_dis):
        return True, ""
    return False, f"text mismatch: ky={sapphire_dis!r} ({nk!r}) vs gnu={gnu_dis!r} ({ng!r})" + (
        f" / llvm={llvm_dis!r}" if llvm_dis is not None else ""
    )


# ---------------------------------------------------------------------------
# Differential Operand Acceptance Phase
# ---------------------------------------------------------------------------

@dataclass
class PerturbCase:
    pclass: str   # imm_bound, lane_idx, arr_swap, reg_swap, reg_list, mem_offset, lit_range
    asm: str


# Explicit adjudicated disagreements between llvm-mc and Sapphire (Arm ARM DDI 0487).
# All rules are documented in docs/isa-coverage/a64-fpsimd.md.
def _is_adj_fmov_zero(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok or gas_ok:
        return False
    return bool(re.match(r"^fmov\s+[hsd]\d+,\s*#0\.0$", asm))


def _is_adj_cvtf_fbits_oob(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok or gas_ok:
        return False
    m = re.match(r"^[su]cvtf\s+[hsd]\d+,\s*([wx])\d+,\s*#(-?\d+)$", asm)
    if not m:
        return False
    w = 32 if m.group(1) == "w" else 64
    fb = int(m.group(2))
    return fb < 1 or fb > w


def _is_adj_ext_oob(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok or gas_ok:
        return False
    m = re.match(r"^ext\s+v\d+\.(8b|16b),\s*v\d+\.\1,\s*v\d+\.\1,\s*#(-?\d+)$", asm)
    if not m:
        return False
    hi = 7 if m.group(1) == "8b" else 15
    v = int(m.group(2))
    return v < 0 or v > hi


def _is_adj_struct_post_xzr(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok or gas_ok:
        return False
    return bool(re.match(r"^(?:ld|st)[1-4]r?\s+\{[^}]+\}(?:\[\d+\])?,\s*\[[^\]]+\],\s*xzr$", asm))


def _is_adj_fp_ldnp_unpred(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok:
        return False
    m = re.match(r"^ldnp\s+([sdq]\d+),\s*([sdq]\d+),", asm)
    return bool(m and m.group(1) == m.group(2))


ADJUDICATED_ACCEPT_RULES: List[Tuple[str, object]] = [
    ("arm_arm_fmov_zero_not_fp8", _is_adj_fmov_zero),
    ("arm_arm_cvtf_fbits_range", _is_adj_cvtf_fbits_oob),
    ("arm_arm_ext_imm_range", _is_adj_ext_oob),
    ("arm_arm_struct_post_no_xzr", _is_adj_struct_post_xzr),
    ("arm_arm_fp_ldnp_unpred", _is_adj_fp_ldnp_unpred),
]


def _batch_probe_llvm_fpsimd(lines: List[str]) -> Tuple[List[bool], Dict[int, str]]:
    """Fast batch acceptance probe using `llvm-mc -show-encoding`."""
    n = len(lines)
    if n == 0:
        return [], {}
    accepted = [True] * n
    errs: Dict[int, str] = {}
    chunk_sz = 2000
    for start in range(0, n, chunk_sz):
        sub = lines[start:start + chunk_sz]
        r = subprocess.run(
            ["llvm-mc", "-triple=aarch64", LLVM_MATTR, "-show-encoding"],
            input=".text\n" + "\n".join(sub) + "\n",
            capture_output=True, text=True
        )
        for eln in r.stderr.splitlines():
            m = re.match(r"^<stdin>:(\d+):\d+:\s*error:\s*(.*)$", eln)
            if m:
                idx = (int(m.group(1)) - 2) + start  # line 1 is `.text`
                if start <= idx < start + len(sub):
                    accepted[idx] = False
                    if idx not in errs:
                        errs[idx] = m.group(2).strip()
    return accepted, errs


def _batch_probe_sapphire_fpsimd(sapphire: str, lines: List[str], tmpdir: str) -> Tuple[List[bool], Dict[int, str]]:
    """
    Fast batch acceptance probe using `./sapphire build --target aarch64`.
    Iterates on surviving lines per chunk so pass-2 errors are caught even
    when pass-1 parse errors exist in the same chunk.
    """
    n = len(lines)
    if n == 0:
        return [], {}
    accepted = [True] * n
    errs: Dict[int, str] = {}
    chunk_sz = 2000
    run_id = 0
    for start in range(0, n, chunk_sz):
        active = list(range(start, min(start + chunk_sz, n)))
        while active:
            run_id += 1
            sfile = os.path.join(tmpdir, f"acc_p_{run_id}.asm")
            binf = os.path.join(tmpdir, f"acc_p_{run_id}.bin")
            with open(sfile, "w") as f:
                f.write("\n".join(lines[i] for i in active) + "\n")
            r = subprocess.run(
                [sapphire, "build", "--target", "aarch64", sfile, "-o", binf],
                capture_output=True, text=True
            )
            if r.returncode < 0 or r.returncode >= 128:
                raise RuntimeError(f"sapphire CRASHED (rc={r.returncode}) on fpsimd probe batch {run_id}")
            if r.returncode == 0:
                break
            bad_pos: Set[int] = set()
            for eln in (r.stderr + "\n" + r.stdout).splitlines():
                m = re.match(r"^.*?:(\d+):\s*error:\s*(.*)$", eln)
                if m:
                    pos = int(m.group(1)) - 1  # 1-based line numbers, no header
                    if 0 <= pos < len(active):
                        bad_pos.add(pos)
                        orig_idx = active[pos]
                        accepted[orig_idx] = False
                        if orig_idx not in errs:
                            errs[orig_idx] = m.group(2).strip()
            if not bad_pos:
                sub_cases = [Case("probe", "", lines[i]) for i in active]
                _, sub_errs = bisect_sapphire(sapphire, sub_cases, tmpdir, f"acc_b_{run_id}")
                for k, orig_idx in enumerate(active):
                    if k in sub_errs:
                        accepted[orig_idx] = False
                        errs[orig_idx] = sub_errs[k]
                break
            active = [active[pos] for pos in range(len(active)) if pos not in bad_pos]
    return accepted, errs


def _probe_gas_fpsimd_single(asm: str, tmpdir: str, tag: str) -> bool:
    ok, _, _ = _assemble_gas([asm], tmpdir, tag)
    return ok


_RE_VARR = re.compile(r"\bv(\d+)\.(16b|8b|8h|4h|4s|2s|2d|1d|1q)\b")
_RE_VELEM = re.compile(r"\bv(\d+)\.(4b|2h|b|h|s|d)\[(\d+)\]")
_RE_SCALAR_FP = re.compile(r"\b([bhsdq])(\d+)\b")
_RE_GP = re.compile(r"\b(x(?:30|[12]\d|\d)|w(?:30|[12]\d|\d)|xzr|wzr|sp|wsp)\b")
_RE_INT_IMM = re.compile(r"#(-?(?:0x[0-9a-fA-F]+|\d+))(?![.\d])")
_RE_FP_IMM = re.compile(r"#(-?\d+\.\d+(?:e[+-]?\d+)?)")
_RE_VLIST = re.compile(r"\{([^}]+)\}(?:\[(\d+)\])?")
_RE_MEM = re.compile(r"\[([^,\]]+)(?:,\s*#(-?(?:0x[0-9a-fA-F]+|\d+)))?\](!)?(?:,\s*#(-?(?:0x[0-9a-fA-F]+|\d+)))?")

_ARR_SWAPS_FAST = {
    "8b": ["16b", "4h", "1d"],
    "16b": ["8b", "8h", "2d"],
    "4h": ["8h", "8b", "2s"],
    "8h": ["4h", "16b", "4s"],
    "2s": ["4s", "4h", "1d"],
    "4s": ["2s", "8h", "2d"],
    "1d": ["2d", "2s", "8b"],
    "2d": ["1d", "4s", "16b"],
    "1q": ["2d", "16b", "1d"],
}
_ARR_SWAPS_FULL = {
    a: [x for x in ("8b", "16b", "4h", "8h", "2s", "4s", "1d", "2d") if x != a]
    for a in ("8b", "16b", "4h", "8h", "2s", "4s", "1d", "2d", "1q")
}
_ELEM_MAX_LANE = {"b": 15, "h": 7, "s": 3, "d": 1, "4b": 3, "2h": 3}


def generate_acceptance_perturbations(valid_cases: List[Case], full: bool = False) -> List[PerturbCase]:
    seen: Set[str] = set()
    out: List[PerturbCase] = []

    def add(pclass: str, asm: str):
        if asm in seen:
            return
        seen.add(asm)
        out.append(PerturbCase(pclass, asm))

    arr_swaps = _ARR_SWAPS_FULL if full else _ARR_SWAPS_FAST

    # ------------------------------------------------------------------
    # A. Systematic perturbations applied to EVERY valid form
    # ------------------------------------------------------------------
    for vc in valid_cases:
        if vc.has_label:
            continue
        # Skip the 768 exhaustive FP8 imm cases except 6 representatives (covered in B1)
        if vc.category == "scalar_fp_fmov_imm" and not vc.asm.endswith(("#0.125", "#1.0", "#-31.0")):
            continue
        line = vc.asm.strip()
        parts = line.split(None, 1)
        if len(parts) < 2:
            continue
        mn, ops = parts[0], parts[1]

        # 1. Vector arrangement swaps at every vN.arr position
        for m in _RE_VARR.finditer(ops):
            vnum, arr = m.group(1), m.group(2)
            s, e = m.start(), m.end()
            for na in arr_swaps.get(arr, ()):
                add("arr_swap", f"{mn} {ops[:s]}v{vnum}.{na}{ops[e:]}")
            # Also swap vector -> scalar dN/sN
            add("arr_swap", f"{mn} {ops[:s]}d{vnum}{ops[e:]}")

        # 2. Vector element lane index & v16 restriction & element-size swaps
        for m in _RE_VELEM.finditer(ops):
            vnum, el, idx_s = int(m.group(1)), m.group(2), int(m.group(3))
            s, e = m.start(), m.end()
            max_l = _ELEM_MAX_LANE[el]
            for ni in sorted(set([-1, 0, max_l, max_l + 1, idx_s + 1])):
                if ni != idx_s:
                    add("lane_idx", f"{mn} {ops[:s]}v{vnum}.{el}[{ni}]{ops[e:]}")
            if vnum < 16:
                add("reg_swap", f"{mn} {ops[:s]}v16.{el}[{idx_s}]{ops[e:]}")
            for nel in ("b", "h", "s", "d"):
                if nel != el:
                    add("arr_swap", f"{mn} {ops[:s]}v{vnum}.{nel}[0]{ops[e:]}")

        # 3. Scalar FP register width swaps (b/h/s/d/q)
        for m in _RE_SCALAR_FP.finditer(ops):
            kind, rnum = m.group(1), m.group(2)
            if int(rnum) > 31:
                continue
            s, e = m.start(), m.end()
            for nk in ("b", "h", "s", "d", "q"):
                if nk != kind:
                    add("reg_swap", f"{mn} {ops[:s]}{nk}{rnum}{ops[e:]}")

        # 4. GP register swaps (W<->X, SP<->ZR)
        for m in _RE_GP.finditer(ops):
            tok = m.group(1)
            s, e = m.start(), m.end()
            if tok == "sp":
                sws = ["xzr", "wsp"]
            elif tok == "wsp":
                sws = ["wzr", "sp"]
            elif tok == "xzr":
                sws = ["sp", "wzr"]
            elif tok == "wzr":
                sws = ["wsp", "xzr"]
            elif tok.startswith("x"):
                sws = [f"w{tok[1:]}", "sp", "xzr"]
            else:
                sws = [f"x{tok[1:]}", "wsp", "wzr"]
            for sw in sws:
                add("reg_swap", f"{mn} {ops[:s]}{sw}{ops[e:]}")

        # 5. Register list perturbations ({v0.8b, ...}[i])
        lm = _RE_VLIST.search(ops)
        if lm:
            inner = lm.group(1)
            lane_s = lm.group(2)
            s, e = lm.start(), lm.end()
            items = [x.strip() for x in inner.split(",")]
            if items:
                m0 = re.match(r"v(\d+)\.([a-z0-9]+)$", items[0])
                if m0:
                    r0, suf = int(m0.group(1)), m0.group(2)
                    lsuf = f"[{lane_s}]" if lane_s is not None else ""
                    # Non-consecutive list (skip 1)
                    if len(items) >= 2:
                        bad_nc = ", ".join(f"v{(r0 + 2 * k) & 31}.{suf}" for k in range(len(items)))
                        add("reg_list", f"{mn} {ops[:s]}{{{bad_nc}}}{lsuf}{ops[e:]}")
                        # Mismatched arrangement in list
                        other_suf = "16b" if suf != "16b" else "8b"
                        if suf in ("b", "h", "s", "d"):
                            other_suf = "h" if suf != "h" else "b"
                        bad_mm = f"{items[0]}, v{(r0 + 1) & 31}.{other_suf}" + (
                            ", " + ", ".join(items[2:]) if len(items) > 2 else ""
                        )
                        add("reg_list", f"{mn} {ops[:s]}{{{bad_mm}}}{lsuf}{ops[e:]}")
                    # 5-register list (always invalid)
                    five = ", ".join(f"v{(r0 + k) & 31}.{suf}" for k in range(5))
                    add("reg_list", f"{mn} {ops[:s]}{{{five}}}{lsuf}{ops[e:]}")
                    # Lane out-of-bounds if single-lane struct load/store
                    if lane_s is not None and suf in _ELEM_MAX_LANE:
                        ml = _ELEM_MAX_LANE[suf]
                        add("lane_idx", f"{mn} {ops[:s]}{{{inner}}}[{ml + 1}]{ops[e:]}")
                        add("lane_idx", f"{mn} {ops[:s]}{{{inner}}}[-1]{ops[e:]}")

        # 6. Integer immediate boundary perturbations
        for m in _RE_INT_IMM.finditer(ops):
            try:
                v = int(m.group(1), 0)
            except ValueError:
                continue
            s, e = m.start(), m.end()
            for nv in sorted(set([v - 1, v + 1, -1, 0])):
                if nv != v:
                    add("imm_bound", f"{mn} {ops[:s]}#{nv}{ops[e:]}")

        # 7. FP immediate perturbations
        for m in _RE_FP_IMM.finditer(ops):
            s, e = m.start(), m.end()
            for nf in ("0.0", "0.1", "1.03125", "3.0", "32.0"):
                add("imm_bound", f"{mn} {ops[:s]}#{nf}{ops[e:]}")

        # 8. Memory addressing perturbations
        mm = _RE_MEM.search(ops)
        if mm:
            base = mm.group(1).strip()
            s, e = mm.start(), mm.end()
            if not mm.group(3) and mm.group(4) is None:
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #8]!{ops[e:]}")
                add("mem_offset", f"{mn} {ops[:s]}[{base}], #8{ops[e:]}")
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #-257]{ops[e:]}")
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #1]{ops[e:]}")

    # ------------------------------------------------------------------
    # B. Targeted exhaustive boundary generators
    # ------------------------------------------------------------------

    # B1. FP8 immediates (scalar h/s/d & vector 4h/8h/2s/4s/2d)
    fp8_edges = ["0.0", "-0.0", "0.0625", "0.1", "0.125", "-0.125", "1.0", "1.03125",
                 "1.0625", "1.9375", "1.96875", "2.0", "3.0", "31.0", "-31.0", "31.5", "32.0", "-32.0"]
    for dst in ("h0", "s0", "d0", "v0.4h", "v0.8h", "v0.2s", "v0.4s", "v0.2d"):
        for fv in fp8_edges:
            add("imm_bound", f"fmov {dst}, #{fv}")
    for r in ("h0", "s0", "d0"):
        for fv in ("0.0", "-0.0", "1.0", "0.5"):
            add("imm_bound", f"fcmp {r}, #{fv}")
            add("imm_bound", f"fcmpe {r}, #{fv}")
    for mn in ("fcmeq", "fcmgt", "fcmge", "fcmle", "fcmlt"):
        for dst in ("s0", "d0", "v0.4s", "v0.2d"):
            for fv in ("0.0", "1.0", "-1.0"):
                add("imm_bound", f"{mn} {dst}, {dst}, #{fv}")

    # B2. Vector & scalar shift amounts per element size
    for mn in ("shl", "sli", "sqshl", "uqshl", "sqshlu"):
        for arr, w in (("8b", 8), ("16b", 8), ("4h", 16), ("8h", 16), ("2s", 32), ("4s", 32), ("2d", 64)):
            for sh in (-1, 0, 1, w - 1, w, w + 1):
                add("imm_bound", f"{mn} v0.{arr}, v1.{arr}, #{sh}")
        for sc, w in (("b", 8), ("h", 16), ("s", 32), ("d", 64)):
            for sh in (-1, 0, 1, w - 1, w, w + 1):
                add("imm_bound", f"{mn} {sc}0, {sc}1, #{sh}")
    for mn in ("sshr", "ushr", "sri", "srshr", "urshr", "ssra", "usra", "srsra", "ursra"):
        for arr, w in (("8b", 8), ("16b", 8), ("4h", 16), ("8h", 16), ("2s", 32), ("4s", 32), ("2d", 64)):
            for sh in (-1, 0, 1, w - 1, w, w + 1):
                add("imm_bound", f"{mn} v0.{arr}, v1.{arr}, #{sh}")
        for sh in (-1, 0, 1, 63, 64, 65):
            add("imm_bound", f"{mn} d0, d1, #{sh}")
    for mn in ("shrn", "rshrn", "sqshrn", "sqrshrn", "uqshrn", "uqrshrn", "sqshrun", "sqrshrun"):
        for da, sa, w in (("8b", "8h", 8), ("4h", "4s", 16), ("2s", "2d", 32)):
            for sh in (-1, 0, 1, w, w + 1):
                add("imm_bound", f"{mn} v0.{da}, v1.{sa}, #{sh}")
                add("imm_bound", f"{mn}2 v0.{da.replace('8b','16b').replace('4h','8h').replace('2s','4s')}, v1.{sa}, #{sh}")
    for mn in ("sshll", "ushll"):
        for da, sa, w in (("8h", "8b", 8), ("4s", "4h", 16), ("2d", "2s", 32)):
            for sh in (-1, 0, 1, w - 1, w):
                add("imm_bound", f"{mn} v0.{da}, v1.{sa}, #{sh}")
                add("imm_bound", f"{mn}2 v0.{da}, v1.{sa.replace('8b','16b').replace('4h','8h').replace('2s','4s')}, #{sh}")
    # Fixed-point conversions fbits
    for mn in ("scvtf", "ucvtf"):
        for fp, gp, w in (("h0", "w1", 32), ("s0", "w1", 32), ("d0", "w1", 32),
                          ("h0", "x1", 64), ("s0", "x1", 64), ("d0", "x1", 64),
                          ("h0", "h1", 16), ("s0", "s1", 32), ("d0", "d1", 64),
                          ("v0.4h", "v1.4h", 16), ("v0.4s", "v1.4s", 32), ("v0.2d", "v1.2d", 64)):
            for fb in (-1, 0, 1, w, w + 1):
                add("imm_bound", f"{mn} {fp}, {gp}, #{fb}")
    for mn in ("fcvtzs", "fcvtzu"):
        for gp, fp, w in (("w0", "h1", 32), ("w0", "s1", 32), ("w0", "d1", 32),
                          ("x0", "h1", 64), ("x0", "s1", 64), ("x0", "d1", 64),
                          ("h0", "h1", 16), ("s0", "s1", 32), ("d0", "d1", 64),
                          ("v0.4h", "v1.4h", 16), ("v0.4s", "v1.4s", 32), ("v0.2d", "v1.2d", 64)):
            for fb in (-1, 0, 1, w, w + 1):
                add("imm_bound", f"{mn} {gp}, {fp}, #{fb}")
    # EXT / XAR / FCADD / FCMLA
    for sh in (-1, 0, 7, 8, 15, 16):
        add("imm_bound", f"ext v0.8b, v1.8b, v2.8b, #{sh}")
        add("imm_bound", f"ext v0.16b, v1.16b, v2.16b, #{sh}")
    for sh in (-1, 0, 63, 64):
        add("imm_bound", f"xar v0.2d, v1.2d, v2.2d, #{sh}")
    for rot in (-90, 0, 45, 90, 180, 270, 360):
        add("imm_bound", f"fcadd v0.4s, v1.4s, v2.4s, #{rot}")
        add("imm_bound", f"fcmla v0.4s, v1.4s, v2.4s, #{rot}")
        add("imm_bound", f"fcmla v0.4s, v1.4s, v2.s[0], #{rot}")

    # B3. MOVI / MVNI / ORR / BIC modified-immediate boundaries
    for mn in ("movi", "mvni", "orr", "bic"):
        for arr in ("8b", "16b", "4h", "8h", "2s", "4s"):
            for imm in (-1, 0, 1, 255, 256):
                add("imm_bound", f"{mn} v0.{arr}, #{imm}")
            for sh in (-8, 0, 4, 8, 16, 24, 32):
                add("imm_bound", f"{mn} v0.{arr}, #1, lsl #{sh}")
            for sh in (0, 8, 16, 24):
                add("imm_bound", f"{mn} v0.{arr}, #1, msl #{sh}")
    for dst in ("v0.2d", "d0"):
        for v in (0, 1, 0xff, 0x00ff00ff00ff00ff, 0x00fe00ff00ff00ff, 0xffffffffffffffff, 0x123456789abcdef0):
            add("imm_bound", f"movi {dst}, #{hex(v)}")

    # B4. FP Load/Store offsets (b/h/s/d/q single, unscaled, pair, reg-offset)
    for r, sz in (("b0", 1), ("h0", 2), ("s0", 4), ("d0", 8), ("q0", 16)):
        max_sc = 4095 * sz
        for mn in ("ldr", "str"):
            for off in sorted(set([-257, -256, -sz, -1, 0, 1, sz - 1, sz, 255, 256, 257,
                                   max_sc - sz, max_sc - 1, max_sc, max_sc + 1, max_sc + sz])):
                add("mem_offset", f"{mn} {r}, [x1, #{off}]")
            for off in (-257, -256, -1, 0, 1, 255, 256):
                add("mem_offset", f"{mn} {r}, [x1, #{off}]!")
                add("mem_offset", f"{mn} {r}, [x1], #{off}")
            for ext, rm in (("lsl", "x2"), ("uxtw", "w2"), ("sxtw", "w2"), ("sxtx", "x2")):
                for amt in (0, 1, 2, 3, 4, 5):
                    add("mem_offset", f"{mn} {r}, [x1, {rm}, {ext} #{amt}]")
        for mn in ("ldur", "stur"):
            for off in (-257, -256, -1, 0, 1, 255, 256):
                add("mem_offset", f"{mn} {r}, [x1, #{off}]")
            add("mem_offset", f"{mn} {r}, [x1, #8]!")
            add("mem_offset", f"{mn} {r}, [x1], #8")
    for r0, r1, sz in (("s0", "s1", 4), ("d0", "d1", 8), ("q0", "q1", 16)):
        lo, hi = -64 * sz, 63 * sz
        for mn, has_wb in (("ldp", True), ("stp", True), ("ldnp", False), ("stnp", False)):
            for off in sorted(set([lo - sz, lo, lo + sz, -sz, -1, 0, 1, sz // 2, sz, hi, hi + 1, hi + sz])):
                add("mem_offset", f"{mn} {r0}, {r1}, [x2, #{off}]")
                if has_wb or off in (0, sz):
                    add("mem_offset", f"{mn} {r0}, {r1}, [x2, #{off}]!")
                    add("mem_offset", f"{mn} {r0}, {r1}, [x2], #{off}")
            add("reg_swap", f"{mn} {r0}, {r0}, [x2]")

    # B5. Structure load/store post-index immediate & list edges
    for mn, nregs, arr, bytes_tot in [
        ("ld1", 1, "16b", 16), ("ld1", 2, "16b", 32), ("ld1", 3, "16b", 48), ("ld1", 4, "16b", 64),
        ("ld1", 1, "8b", 8), ("ld2", 2, "16b", 32), ("ld3", 3, "16b", 48), ("ld4", 4, "16b", 64),
        ("st1", 1, "16b", 16), ("st2", 2, "8b", 16), ("st3", 3, "8b", 24), ("st4", 4, "8b", 32),
        ("ld1r", 1, "16b", 1), ("ld2r", 2, "8h", 4), ("ld3r", 3, "4s", 12), ("ld4r", 4, "2d", 32),
    ]:
        vlist = ", ".join(f"v{i}.{arr}" for i in range(nregs))
        for off in (bytes_tot - 1, bytes_tot, bytes_tot + 1, 0, bytes_tot * 2):
            add("mem_offset", f"{mn} {{{vlist}}}, [x0], #{off}")
        add("reg_list", f"{mn} {{{vlist}}}, [x0], xzr")
        add("reg_list", f"{mn} {{{vlist}}}, [x0], sp")
        add("reg_list", f"{mn} {{{vlist}}}, [x0], w1")

    return out


def _run_fp_literal_range_acceptance(sapphire: str, tmpdir: str) -> Tuple[int, Dict[str, int], List[str]]:
    specs = [
        ("ldr s0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("ldr d0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("ldr q0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
    ]
    st = {"acc_both": 0, "rej_both": 0, "byte_mm": 0, "ky_only": 0, "ora_only": 0, "adj": 0}
    issues: List[str] = []
    base_org = 0x20000000
    idx = 0
    for prefix, deltas in specs:
        for delta in deltas:
            idx += 1
            kf = os.path.join(tmpdir, f"fplit_{idx}.asm")
            ko = os.path.join(tmpdir, f"fplit_{idx}.bin")
            with open(kf, "w") as f:
                f.write(f"bits 64\norg 0x{base_org:x}\ntgt = 0x{base_org + delta:x}\n{prefix}tgt\n")
            rk = subprocess.run([sapphire, "build", "--target", "aarch64", kf, "-o", ko],
                                capture_output=True, text=True)
            if rk.returncode < 0 or rk.returncode >= 128:
                st["ky_only"] += 1
                issues.append(f"KY-CRASH [lit_range] {prefix}delta={delta}: rc={rk.returncode}")
                continue
            ky_ok = (rk.returncode == 0)
            ky_b = open(ko, "rb").read() if ky_ok else None

            sign = "+" if delta >= 0 else "-"
            mo = os.path.join(tmpdir, f"fplit_{idx}.o")
            mr = os.path.join(tmpdir, f"fplit_{idx}_mc.bin")
            rm = subprocess.run(
                ["llvm-mc", "-triple=aarch64", LLVM_MATTR, "-filetype=obj", "-o", mo],
                input=f".text\n{prefix}. {sign} {abs(delta)}\n",
                capture_output=True, text=True
            )
            ora_ok = (rm.returncode == 0)
            ora_b = None
            if ora_ok:
                subprocess.run(["aarch64-linux-gnu-objcopy", "-O", "binary", "-j", ".text", mo, mr],
                               capture_output=True)
                if os.path.exists(mr):
                    ora_b = open(mr, "rb").read()

            desc = f"{prefix}. {sign} {abs(delta)}"
            if ky_ok and ora_ok:
                if ky_b != ora_b:
                    st["byte_mm"] += 1
                    issues.append(f"BYTE-MM  [lit_range] {desc}: ky={ky_b.hex() if ky_b else None} llvm={ora_b.hex() if ora_b else None}")
                else:
                    st["acc_both"] += 1
            elif (not ky_ok) and (not ora_ok):
                st["rej_both"] += 1
            elif ky_ok and not ora_ok:
                st["ky_only"] += 1
                issues.append(f"KY-ACC   [lit_range] {desc}: ky={ky_b.hex()}")
            else:
                st["ora_only"] += 1
                issues.append(f"KY-REJ   [lit_range] {desc}: ky_err={rk.stderr.splitlines()[0] if rk.stderr else ''}")
    return st["byte_mm"] + st["ky_only"] + st["ora_only"], st, issues


def run_differential_acceptance_fpsimd(sapphire: str, valid_cases: List[Case], tmpdir: str,
                                       full: bool = False, verbose: bool = False) -> Tuple[int, Dict[str, Dict[str, int]], List[str]]:
    perturbs = generate_acceptance_perturbations(valid_cases, full=full)
    if not full and len(perturbs) > 14000:
        by_cls: Dict[str, List[PerturbCase]] = {}
        for p in perturbs:
            by_cls.setdefault(p.pclass, []).append(p)
        sampled: List[PerturbCase] = []
        for cls, items in sorted(by_cls.items()):
            cap = 4000 if cls in ("arr_swap", "reg_swap") else 2500
            if len(items) > cap:
                step = len(items) / cap
                sampled.extend(items[int(i * step)] for i in range(cap))
            else:
                sampled.extend(items)
        perturbs = sampled

    lines = [p.asm for p in perturbs]
    ora_ok, ora_err = _batch_probe_llvm_fpsimd(lines)
    ky_ok, ky_err = _batch_probe_sapphire_fpsimd(sapphire, lines, tmpdir)

    class_stats: Dict[str, Dict[str, int]] = {}
    def get_st(cls: str) -> Dict[str, int]:
        return class_stats.setdefault(cls, {"acc_both": 0, "rej_both": 0, "byte_mm": 0, "ky_only": 0, "ora_only": 0, "adj": 0})

    issues: List[str] = []

    # Verify byte-identity for accepted-both in chunks
    both_idx = [i for i in range(len(perturbs)) if ora_ok[i] and ky_ok[i]]
    for start in range(0, len(both_idx), 2000):
        sub_i = both_idx[start:start + 2000]
        sub_lines = [perturbs[i].asm for i in sub_i]
        ok_l, lw, _ = _assemble_llvm(sub_lines, tmpdir, f"acc_eq_l_{start}")
        ok_k, kw, _ = _assemble_sapphire(sapphire, sub_lines, tmpdir, f"acc_eq_k_{start}")
        if ok_l and ok_k and len(lw) == len(sub_i) and len(kw) == len(sub_i):
            for k, i in enumerate(sub_i):
                if kw[k] != lw[k]:
                    get_st(perturbs[i].pclass)["byte_mm"] += 1
                    issues.append(f"BYTE-MM  [{perturbs[i].pclass}] {perturbs[i].asm}: ky=0x{kw[k]:08x} llvm=0x{lw[k]:08x}")
                else:
                    get_st(perturbs[i].pclass)["acc_both"] += 1
        else:
            # Bisect if chunk failed
            sub_cases = [Case(perturbs[i].pclass, "", perturbs[i].asm) for i in sub_i]
            k_enc, k_err = bisect_sapphire(sapphire, sub_cases, tmpdir, f"acc_eq_bk_{start}")
            for k, i in enumerate(sub_i):
                if k in k_err:
                    ky_ok[i] = False
                    ky_err[i] = k_err[k]
                else:
                    ok1, lw1, _ = _assemble_llvm([perturbs[i].asm], tmpdir, f"acc_eq_l1_{i}")
                    if not ok1:
                        ora_ok[i] = False
                    elif k_enc[k] != lw1[0]:
                        get_st(perturbs[i].pclass)["byte_mm"] += 1
                        issues.append(f"BYTE-MM  [{perturbs[i].pclass}] {perturbs[i].asm}: ky=0x{k_enc[k]:08x} llvm=0x{lw1[0]:08x}")
                    else:
                        get_st(perturbs[i].pclass)["acc_both"] += 1

    gas_idx = 0
    for i, p in enumerate(perturbs):
        if ora_ok[i] and ky_ok[i]:
            continue
        st = get_st(p.pclass)
        if (not ora_ok[i]) and (not ky_ok[i]):
            st["rej_both"] += 1
            continue
        gas_idx += 1
        gas_ok = _probe_gas_fpsimd_single(p.asm, tmpdir, f"acc_g_{gas_idx}")
        adjudicated = False
        for tag, pred in ADJUDICATED_ACCEPT_RULES:
            if pred(p.asm, ky_ok[i], ora_ok[i], gas_ok):
                st["adj"] += 1
                adjudicated = True
                break
        if adjudicated:
            continue
        if ky_ok[i] and not ora_ok[i]:
            st["ky_only"] += 1
            issues.append(
                f"KY-ACC   [{p.pclass}] {p.asm:52s} | llvm=REJ gas={'ACC' if gas_ok else 'REJ'} | llvm_err={ora_err.get(i, '')[:55]}"
            )
        else:
            st["ora_only"] += 1
            issues.append(
                f"KY-REJ   [{p.pclass}] {p.asm:52s} | llvm=ACC gas={'ACC' if gas_ok else 'REJ'} | ky_err={ky_err.get(i, '')[:55]}"
            )

    lit_fails, lit_st, lit_issues = _run_fp_literal_range_acceptance(sapphire, tmpdir)
    class_stats["lit_range"] = lit_st
    issues.extend(lit_issues)

    total_fails = sum(st["byte_mm"] + st["ky_only"] + st["ora_only"] for st in class_stats.values())
    return total_fails, class_stats, issues


# ---------------------------------------------------------------------------
# Main Audit Runner
# ---------------------------------------------------------------------------

def run_audit(args) -> int:
    t0 = time.time()
    sapphire = args.sapphire
    cases = generate_valid_cases(full=args.full)
    invalids = generate_invalid_cases()

    plain_cases = [c for c in cases if not c.has_label]
    label_cases = [c for c in cases if c.has_label]

    tmpdir = tempfile.mkdtemp(prefix="a64_fpsimd_", dir="/tmp/opencode" if os.path.isdir("/tmp/opencode") else None)
    try:
        if args.only_accept:
            acc_fails, acc_stats, acc_issues = run_differential_acceptance_fpsimd(
                sapphire, cases, tmpdir, full=args.full, verbose=args.verbose
            )
            elapsed = time.time() - t0
            tot_p = sum(s["acc_both"] + s["rej_both"] + s["byte_mm"] + s["ky_only"] + s["ora_only"] + s["adj"]
                        for s in acc_stats.values())
            print(f"=== AArch64 FP/SIMD Differential Acceptance ({'FULL' if args.full else 'DEFAULT'}, {tot_p} cases) [{elapsed:.2f}s] ===")
            for cls in sorted(acc_stats):
                s = acc_stats[cls]
                print(
                    f"  [{cls:10s}] acc_both={s['acc_both']:5d}  rej_both={s['rej_both']:5d}  "
                    f"byte_mm={s['byte_mm']:3d}  ky_only={s['ky_only']:4d}  ora_only={s['ora_only']:4d}  adj={s['adj']:3d}"
                )
            if acc_issues:
                lim = len(acc_issues) if args.verbose else 80
                print(f"  --- Mismatches ({len(acc_issues)}, showing {min(len(acc_issues), lim)}) ---")
                for ln in acc_issues[:lim]:
                    print("    " + ln)
            return 1 if acc_fails else 0

        # ---- 1. Oracle Assembly (GNU as + LLVM mc) ----
        plain_lines = [c.oracle_asm or c.asm for c in plain_cases]
        ok_g, gas_words, err_g = _assemble_gas(plain_lines, tmpdir, "plain")
        if not ok_g:
            print("FATAL: GNU as failed on generated valid cases:\n" + err_g, file=sys.stderr)
            return 2
        ok_l, llvm_words, err_l = _assemble_llvm(plain_lines, tmpdir, "plain")
        if not ok_l:
            print("FATAL: llvm-mc failed on generated valid cases:\n" + err_l, file=sys.stderr)
            return 2

        oracle_disagreements = []
        for i, (gw, lw) in enumerate(zip(gas_words, llvm_words)):
            if gw != lw:
                oracle_disagreements.append((plain_cases[i].asm, gw, lw))

        lbl_lines = ["lit_bwd:", "nop"] + [c.asm for c in label_cases] + ["lit_fwd:", "nop"]
        ok_gl, gas_lbl_w, err_gl = _assemble_gas(lbl_lines, tmpdir, "lbl")
        ok_ll, llvm_lbl_w, err_ll = _assemble_llvm(lbl_lines, tmpdir, "lbl")
        if not ok_gl or not ok_ll:
            print(f"FATAL: oracle failed on labeled cases: {err_gl} {err_ll}", file=sys.stderr)
            return 2
        gas_lbl_w = gas_lbl_w[1:-1]
        llvm_lbl_w = llvm_lbl_w[1:-1]

        # ---- 2. Sapphire Assembly + Encoding Parity ----
        ky_enc, ky_err = bisect_sapphire(sapphire, plain_cases, tmpdir, "enc")

        ok_kl, ky_lbl_w, _ = _assemble_sapphire(sapphire, lbl_lines, tmpdir, "lbl")
        ky_lbl_enc: Dict[int, int] = {}
        ky_lbl_err: Dict[int, str] = {}
        if ok_kl and len(ky_lbl_w) == len(label_cases) + 2:
            for i, w in enumerate(ky_lbl_w[1:-1]):
                ky_lbl_enc[i] = w
        else:
            for i, c in enumerate(label_cases):
                ok1, w1, e1 = _assemble_sapphire(sapphire, ["lit_bwd:", "nop", c.asm, "lit_fwd:", "nop"], tmpdir, f"lbl_{i}")
                if ok1 and len(w1) == 3:
                    ky_lbl_enc[i] = w1[1]
                else:
                    ky_lbl_err[i] = e1.strip()

        enc_pass = 0
        enc_mismatch: List[Tuple[Case, int, int]] = []
        enc_fail: List[Tuple[Case, str]] = []
        for i, c in enumerate(plain_cases):
            if i in ky_err:
                enc_fail.append((c, ky_err[i]))
            elif ky_enc[i] != gas_words[i]:
                enc_mismatch.append((c, ky_enc[i], gas_words[i]))
            else:
                enc_pass += 1
        for i, c in enumerate(label_cases):
            if i in ky_lbl_err:
                enc_fail.append((c, ky_lbl_err[i]))
            elif ky_lbl_enc[i] != gas_lbl_w[i]:
                enc_mismatch.append((c, ky_lbl_enc[i], gas_lbl_w[i]))
            else:
                enc_pass += 1

        # ---- 3. Decoding Text Parity & Round-Trip on Oracle Bytes ----
        all_oracle_words = gas_words + gas_lbl_w
        all_cases = plain_cases + label_cases
        ky_dis_lines = _disasm_sapphire(sapphire, all_oracle_words, tmpdir, "oracle_dis")
        gnu_dis_lines = _disasm_gnu_objdump(all_oracle_words, tmpdir, "oracle_dis")
        llvm_dis_plain = _disasm_llvm_mc(gas_words)
        if len(ky_dis_lines) != len(all_oracle_words) or len(llvm_dis_plain) != len(gas_words):
            print(f"FATAL: disasm line count mismatch ky={len(ky_dis_lines)} llvm={len(llvm_dis_plain)}", file=sys.stderr)
            return 2

        dis_unknown: List[Tuple[Case, int, str]] = []
        dis_text_fail: List[Tuple[Case, int, str]] = []
        rt_indices: List[int] = []
        text_pass = 0
        for i, dl in enumerate(ky_dis_lines):
            if dl.startswith("dword "):
                dis_unknown.append((all_cases[i], all_oracle_words[i], dl))
                continue
            if all_cases[i].has_label:
                # Literal ldr: compare against GNU objdump (both emit PC-relative hex address)
                ok_t, msg_t = check_sapphire_dis_vs_oracle(dl, gnu_dis_lines[i], None)
                if ok_t:
                    text_pass += 1
                else:
                    dis_text_fail.append((all_cases[i], all_oracle_words[i], msg_t))
                continue
            ok_t, msg_t = check_sapphire_dis_vs_oracle(dl, gnu_dis_lines[i], llvm_dis_plain[i])
            if ok_t:
                text_pass += 1
            else:
                dis_text_fail.append((all_cases[i], all_oracle_words[i], msg_t))
            rt_indices.append(i)

        rt_cases = [Case(all_cases[i].category, all_cases[i].mnemonic, ky_dis_lines[i]) for i in rt_indices]
        rt_ky_enc, rt_ky_err = bisect_sapphire(sapphire, rt_cases, tmpdir, "rt_ky")

        rt_pass = 0
        dis_rt_fail: List[Tuple[Case, int, str, str]] = []
        for j, orig_i in enumerate(rt_indices):
            w = all_oracle_words[orig_i]
            if j in rt_ky_err:
                dis_rt_fail.append((all_cases[orig_i], w, ky_dis_lines[orig_i], f"sapphire re-asm err: {rt_ky_err[j]}"))
            elif rt_ky_enc[j] != w:
                dis_rt_fail.append((all_cases[orig_i], w, ky_dis_lines[orig_i],
                                    f"sapphire re-asm mismatch: got 0x{rt_ky_enc[j]:08x}, exp 0x{w:08x}"))
            else:
                rt_pass += 1
        rt_pass += len(label_cases) - sum(1 for c, _, _ in dis_unknown if c.has_label)

        # ---- 4. Large Structured + Randomized Word Sweep ----
        sweep_n = args.sweep
        sweep_words = generate_sweep_words(sweep_n, gas_words)
        sw_ky_dis = _disasm_sapphire(sapphire, sweep_words, tmpdir, "sw_ky")
        sw_gnu_dis = _disasm_gnu_objdump(sweep_words, tmpdir, "sw_gnu")

        sw_decoded = 0
        sw_wrong: List[Tuple[int, str, str, str]] = []
        sw_cls_counts: Dict[str, int] = {
            "oracle_unallocated": 0,
            "base_isa_lane3": 0,
            "deferred_with_reason": 0,
            "MISSING": 0,
        }
        sw_missing_cand: List[Tuple[int, str]] = []
        sw_text_mismatch_idx: List[int] = []

        for i, (w, kd, gd) in enumerate(zip(sweep_words, sw_ky_dis, sw_gnu_dis)):
            if kd.startswith("dword "):
                cls = classify_unknown(w, gd)
                sw_cls_counts[cls] += 1
                if cls == "MISSING":
                    sw_missing_cand.append((w, gd))
                continue
            sw_decoded += 1
            if ".inst" in gd or "undefined" in gd or "<missing>" in gd:
                sw_wrong.append((w, kd, gd, "sapphire decoded UNALLOCATED word"))
                continue
            ok_t, msg_t = check_sapphire_dis_vs_oracle(kd, gd, None)
            if not ok_t:
                sw_text_mismatch_idx.append(i)

        # Cross-check MISSING candidates against llvm-mc with our exact target LLVM_MATTR:
        # words rejected by llvm-mc under LLVM_MATTR are either newer ARMv9.5+ extensions
        # (e.g. FEAT_LSFE/LSUI/FPRCVT/FP8) or GNU objdump lax-mask unallocated encodings.
        sw_missing: List[Tuple[int, str]] = []
        if sw_missing_cand:
            hex_in = "\n".join(
                f"0x{w & 0xff:02x} 0x{(w >> 8) & 0xff:02x} 0x{(w >> 16) & 0xff:02x} 0x{(w >> 24) & 0xff:02x}"
                for w, _ in sw_missing_cand
            ) + "\n"
            r_lm = subprocess.run(["llvm-mc", "-triple=aarch64", LLVM_MATTR, "--disassemble"],
                                  input=hex_in, capture_output=True, text=True)
            # Parse which lines had warnings (invalid under LLVM_MATTR)
            bad_lines: Set[int] = set()
            for eln in r_lm.stderr.splitlines():
                m_ln = re.match(r"<stdin>:(\d+):", eln)
                if m_ln:
                    bad_lines.add(int(m_ln.group(1)) - 1)
            sw_cls_counts["MISSING"] = 0
            for idx_c, (w, gd) in enumerate(sw_missing_cand):
                if idx_c in bad_lines:
                    sw_cls_counts["deferred_with_reason"] += 1
                else:
                    sw_cls_counts["MISSING"] += 1
                    sw_missing.append((w, gd))

        # Second-chance check against llvm-mc --disassemble for any sweep words where
        # GNU objdump syntax differs slightly (e.g. range syntax or minor formatting)
        if sw_text_mismatch_idx:
            mm_words = [sweep_words[i] for i in sw_text_mismatch_idx]
            mm_llvm = _disasm_llvm_mc(mm_words)
            if len(mm_llvm) == len(mm_words):
                for idx, ld in zip(sw_text_mismatch_idx, mm_llvm):
                    ok_t, msg_t = check_sapphire_dis_vs_oracle(sw_ky_dis[idx], sw_gnu_dis[idx], ld)
                    if not ok_t:
                        sw_wrong.append((sweep_words[idx], sw_ky_dis[idx], sw_gnu_dis[idx], msg_t))
            else:
                for idx in sw_text_mismatch_idx:
                    sw_wrong.append((sweep_words[idx], sw_ky_dis[idx], sw_gnu_dis[idx], "text mismatch vs gnu"))

        # ---- 5. Invalid Instruction Rejection Tests ----
        def test_one_invalid(idx_inv: Tuple[int, InvalidCase]) -> Tuple[int, bool, str]:
            idx, ic = idx_inv
            src = os.path.join(tmpdir, f"inv_{idx}.asm")
            binf = os.path.join(tmpdir, f"inv_{idx}.bin")
            with open(src, "w") as f:
                f.write(ic.asm + "\n")
            r = subprocess.run([sapphire, "build", "--target", "aarch64", src, "-o", binf],
                               capture_output=True, text=True)
            if r.returncode != 0 and (r.stderr.strip() or r.stdout.strip()):
                return idx, True, ""
            return idx, False, f"rc={r.returncode} stderr={r.stderr.strip()!r}"

        inv_pass = 0
        inv_fail: List[Tuple[InvalidCase, str]] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
            for idx, ok, msg in ex.map(test_one_invalid, enumerate(invalids)):
                if ok:
                    inv_pass += 1
                else:
                    inv_fail.append((invalids[idx], msg))

        # ---- 5b. Differential Operand Acceptance ----
        acc_fails, acc_stats, acc_issues = run_differential_acceptance_fpsimd(
            sapphire, cases, tmpdir, full=args.full, verbose=args.verbose
        )

        # ---- 6. Summary & Reporting ----
        elapsed = time.time() - t0
        total_valid = len(all_cases)
        tot_acc = sum(s["acc_both"] + s["rej_both"] + s["byte_mm"] + s["ky_only"] + s["ora_only"] + s["adj"]
                      for s in acc_stats.values())
        print(f"=== AArch64 FP/SIMD ISA Audit ({'FULL' if args.full else 'DEFAULT'}) [{elapsed:.2f}s] ===")
        print(f"Oracle disagreements (GNU as vs LLVM mc): {len(oracle_disagreements)}")
        print(f"Encoding parity : {enc_pass}/{total_valid} pass, {len(enc_mismatch)} mismatch, {len(enc_fail)} assemble-fail")
        print(f"Disasm text     : {text_pass}/{total_valid} pass, {len(dis_unknown)} unknown(dword), {len(dis_text_fail)} text-mismatch")
        print(f"Disasm roundtrip: {rt_pass}/{total_valid} pass, {len(dis_rt_fail)} rt-fail")
        print(
            f"Sweep ({sweep_n}w) : {sw_decoded} decoded ({len(sw_wrong)} WRONG) | unknowns: "
            f"unalloc={sw_cls_counts['oracle_unallocated']}, base_isa={sw_cls_counts['base_isa_lane3']}, "
            f"deferred={sw_cls_counts['deferred_with_reason']}, MISSING={sw_cls_counts['MISSING']}"
        )
        print(f"Invalid rejects : {inv_pass}/{len(invalids)} rejected, {len(inv_fail)} wrongly-accepted")
        print(f"Diff acceptance : {tot_acc} cases, {acc_fails} failures")
        for cls in sorted(acc_stats):
            s = acc_stats[cls]
            print(
                f"  [{cls:10s}] acc_both={s['acc_both']:5d}  rej_both={s['rej_both']:5d}  "
                f"byte_mm={s['byte_mm']:3d}  ky_only={s['ky_only']:4d}  ora_only={s['ora_only']:4d}  adj={s['adj']:3d}"
            )

        if args.verbose or args.report:
            if oracle_disagreements:
                print("\n--- Oracle Disagreements ---")
                for asm, gw, lw in oracle_disagreements[:20]:
                    print(f"  {asm}: gas=0x{gw:08x} llvm=0x{lw:08x}")
            if enc_mismatch:
                print(f"\n--- Encoding Mismatches ({len(enc_mismatch)}) ---")
                for c, got, exp in enc_mismatch[:30]:
                    print(f"  [{c.category}] {c.asm}: got=0x{got:08x} exp=0x{exp:08x}")
            if enc_fail:
                print(f"\n--- Assemble Failures ({len(enc_fail)}) ---")
                for c, e in enc_fail[:30]:
                    print(f"  [{c.category}] {c.asm} -> {e.splitlines()[0] if e else ''}")
            if dis_unknown:
                print(f"\n--- Disasm Unknowns ({len(dis_unknown)}) ---")
                for c, w, dl in dis_unknown[:30]:
                    print(f"  [{c.category}] {c.asm} (0x{w:08x}) -> {dl}")
            if dis_text_fail:
                print(f"\n--- Disasm Text Mismatches ({len(dis_text_fail)}) ---")
                for c, w, msg in dis_text_fail[:30]:
                    print(f"  [{c.category}] {c.asm} (0x{w:08x}): {msg}")
            if dis_rt_fail:
                print(f"\n--- Disasm Round-Trip Failures ({len(dis_rt_fail)}) ---")
                for c, w, dl, msg in dis_rt_fail[:30]:
                    print(f"  [{c.category}] {c.asm} (0x{w:08x}) -> {dl!r}: {msg}")
            if sw_wrong:
                print(f"\n--- Sweep WRONG Decodes ({len(sw_wrong)}) ---")
                for w, kd, gd, msg in sw_wrong[:30]:
                    print(f"  0x{w:08x}: ky={kd!r} | gnu={gd!r} ({msg})")
            if sw_missing:
                by_m: Dict[str, List[Tuple[int, str]]] = {}
                for w, gd in sw_missing:
                    m = gd.split()[0] if gd else "?"
                    by_m.setdefault(m, []).append((w, gd))
                print(f"\n--- Sweep MISSING Instructions ({len(sw_missing)} across {len(by_m)} mnemonics) ---")
                for m, items in sorted(by_m.items(), key=lambda kv: -len(kv[1]))[:30]:
                    print(f"  {m} ({len(items)}): ex 0x{items[0][0]:08x} = {items[0][1]!r}")
            if inv_fail:
                print(f"\n--- Invalid Forms Wrongly Accepted ({len(inv_fail)}) ---")
                for ic, msg in inv_fail:
                    print(f"  [{ic.category}] {ic.asm} ({ic.reason}): {msg}")
            if acc_issues:
                print(f"\n--- Differential Acceptance Mismatches ({len(acc_issues)}) ---")
                for ln in acc_issues[:60]:
                    print("  " + ln)

        failed = bool(
            enc_mismatch or enc_fail or dis_unknown or dis_text_fail or dis_rt_fail
            or sw_wrong or sw_missing or inv_fail or acc_fails
        )
        return 1 if failed else 0
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser(description="AArch64 FP/SIMD ISA audit for Sapphire")
    ap.add_argument("--sapphire", default="./sapphire", help="Path to sapphire binary")
    ap.add_argument("--full", action="store_true", help="Exhaustive mode (200k sweep + full diff acceptance)")
    ap.add_argument("--sweep", type=int, default=25000, help="Number of words to sweep (default 25000)")
    ap.add_argument("--only-accept", action="store_true", help="Run only differential operand acceptance phase")
    ap.add_argument("-v", "--verbose", action="store_true", help="Show failure details")
    ap.add_argument("--report", action="store_true", help="Show detailed report")
    args = ap.parse_args()
    if args.full and args.sweep == 25000:
        args.sweep = 200000
    sys.exit(run_audit(args))


if __name__ == "__main__":
    main()
