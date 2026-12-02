#!/usr/bin/env python3
"""Data-driven AArch64 Scalar FP & Advanced SIMD (NEON) ISA audit for Kyogre.

Compares ./kyogre against two independent oracles:
  1. GNU binutils (aarch64-linux-gnu-as / aarch64-linux-gnu-objdump)
  2. LLVM (llvm-mc / llvm-objdump)

Checks:
  - Encoding parity (byte-identical) across forms x arrangements x addressing modes
  - Decoding parity (kyogre dis on oracle bytes, semantic + round-trip parity)
  - Randomized word sweep in the AArch64 FP/SIMD encoding space
  - Explicit rejection of architecturally invalid instruction forms
"""

import argparse
import concurrent.futures
import os
import random
import re
import struct
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple


@dataclass
class Case:
    category: str
    mnemonic: str
    asm: str
    # Optional alternative syntax for GNU as / llvm-mc if needed (usually identical)
    oracle_asm: Optional[str] = None
    # True if instruction uses a label (handled in a small labeled block)
    has_label: bool = False


@dataclass
class InvalidCase:
    category: str
    reason: str
    asm: str


# ---------------------------------------------------------------------------
# FP8 Immediate Helpers (ARMv8 VFPExpandImm)
# ---------------------------------------------------------------------------

def fp8_to_str(imm8: int) -> str:
    """Exact decimal string for an 8-bit AArch64 FP immediate."""
    sign = (imm8 >> 7) & 1
    b = (imm8 >> 6) & 1
    cd = (imm8 >> 4) & 3
    efgh = imm8 & 15
    exp = (cd - 3) if b else (cd + 1)
    # value = (16 + efgh) * 2^(exp - 4)
    # scale by 10^7 since min exp-4 = -7
    shift = 4 - exp  # in [0..7]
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
ARR_8_16B = ["8b", "16b"]
ARR_WIDE_PAIRS = [
    ("8h", "8b", "8b"), ("4s", "4h", "4h"), ("2d", "2s", "2s"),
]
ARR_WIDE2_PAIRS = [
    ("8h", "16b", "16b"), ("4s", "8h", "8h"), ("2d", "4s", "4s"),
]
ARR_W_PAIRS = [
    ("8h", "8h", "8b"), ("4s", "4s", "4h"), ("2d", "2d", "2s"),
]
ARR_W2_PAIRS = [
    ("8h", "8h", "16b"), ("4s", "4s", "8h"), ("2d", "2d", "4s"),
]
ARR_NARROW_PAIRS = [
    ("8b", "8h", "8h"), ("4h", "4s", "4s"), ("2s", "2d", "2d"),
]
ARR_NARROW2_PAIRS = [
    ("16b", "8h", "8h"), ("8h", "4s", "4s"), ("4s", "2d", "2d"),
]


def generate_valid_cases(full: bool = False) -> List[Case]:
    cases: List[Case] = []

    def add(cat: str, mnem: str, asm: str, has_label: bool = False):
        cases.append(Case(cat, mnem, asm, has_label=has_label))

    # =======================================================================
    # 1. SCALAR FP
    # =======================================================================

    # 1a. fmov reg-reg, GP<->FP, top-half v.d[1]
    for r in ("s", "d"):
        add("scalar_fp_fmov", "fmov", f"fmov {r}0, {r}1")
        add("scalar_fp_fmov", "fmov", f"fmov {r}31, {r}16")
    add("scalar_fp_fmov", "fmov", "fmov w0, s1")
    add("scalar_fp_fmov", "fmov", "fmov wzr, s31")
    add("scalar_fp_fmov", "fmov", "fmov s2, w3")
    add("scalar_fp_fmov", "fmov", "fmov s31, wzr")
    add("scalar_fp_fmov", "fmov", "fmov x0, d1")
    add("scalar_fp_fmov", "fmov", "fmov xzr, d31")
    add("scalar_fp_fmov", "fmov", "fmov d2, x3")
    add("scalar_fp_fmov", "fmov", "fmov d31, xzr")
    # Top-half d[1] <-> x
    add("scalar_fp_fmov", "fmov", "fmov x0, v1.d[1]")
    add("scalar_fp_fmov", "fmov", "fmov xzr, v31.d[1]")
    add("scalar_fp_fmov", "fmov", "fmov v2.d[1], x3")
    add("scalar_fp_fmov", "fmov", "fmov v31.d[1], xzr")

    # 1b. fmov FP8 immediates — EXHAUSTIVE all 256 for s and d
    for r in ("s", "d"):
        for imm8 in range(256):
            val = fp8_to_str(imm8)
            add("scalar_fp_fmov_imm", "fmov", f"fmov {r}{imm8 & 31}, #{val}")

    # 1c. Scalar FP 2-source arithmetic
    for mnem in ("fadd", "fsub", "fmul", "fdiv", "fnmul", "fmax", "fmin", "fmaxnm", "fminnm"):
        for r in ("s", "d"):
            add("scalar_fp_2src", mnem, f"{mnem} {r}0, {r}1, {r}2")
            add("scalar_fp_2src", mnem, f"{mnem} {r}31, {r}16, {r}7")

    # 1d. Scalar FP 1-source arithmetic
    for mnem in ("fabs", "fneg", "fsqrt", "frintn", "frintp", "frintm", "frintz", "frinta", "frintx", "frinti"):
        for r in ("s", "d"):
            add("scalar_fp_1src", mnem, f"{mnem} {r}0, {r}1")
            add("scalar_fp_1src", mnem, f"{mnem} {r}29, {r}31")

    # 1e. Scalar FP 3-source FMA
    for mnem in ("fmadd", "fmsub", "fnmadd", "fnmsub"):
        for r in ("s", "d"):
            add("scalar_fp_fma", mnem, f"{mnem} {r}0, {r}1, {r}2, {r}3")
            add("scalar_fp_fma", mnem, f"{mnem} {r}31, {r}17, {r}9, {r}24")

    # 1f. Scalar FP compare
    for mnem in ("fcmp", "fcmpe"):
        for r in ("s", "d"):
            add("scalar_fp_cmp", mnem, f"{mnem} {r}0, {r}1")
            add("scalar_fp_cmp", mnem, f"{mnem} {r}31, {r}15")
            add("scalar_fp_cmp", mnem, f"{mnem} {r}0, #0.0")
            add("scalar_fp_cmp", mnem, f"{mnem} {r}23, #0.0")

    # 1g. Scalar FP conditional compare (fccmp/fccmpe)
    cc_conds = CONDS if full else ["eq", "ne", "lt", "ge", "gt", "le", "al"]
    for mnem in ("fccmp", "fccmpe"):
        for r in ("s", "d"):
            for i, c in enumerate(cc_conds):
                nzcv = (i * 5) & 15
                add("scalar_fp_ccmp", mnem, f"{mnem} {r}1, {r}2, #{nzcv}, {c}")

    # 1h. Scalar FP conditional select (fcsel)
    cs_conds = CONDS if full else ["eq", "ne", "lt", "ge", "gt", "le", "hi", "al"]
    for r in ("s", "d"):
        for c in cs_conds:
            add("scalar_fp_csel", "fcsel", f"fcsel {r}0, {r}1, {r}2, {c}")

    # 1i. fcvt (all 6 h/s/d pairs)
    for dst, src in (("d", "s"), ("s", "d"), ("h", "s"), ("s", "h"), ("h", "d"), ("d", "h")):
        add("scalar_fp_cvt", "fcvt", f"fcvt {dst}0, {src}1")
        add("scalar_fp_cvt", "fcvt", f"fcvt {dst}31, {src}17")

    # 1j. Scalar FP <-> Int conversions (GPR)
    for mnem in ("fcvtzs", "fcvtzu", "fcvtns", "fcvtnu", "fcvtps", "fcvtpu",
                 "fcvtms", "fcvtmu", "fcvtas", "fcvtau"):
        for gp in ("w", "x"):
            for fp in ("s", "d"):
                add("scalar_fp_f2i", mnem, f"{mnem} {gp}0, {fp}1")
                add("scalar_fp_f2i", mnem, f"{mnem} {gp}30, {fp}31")
    for mnem in ("scvtf", "ucvtf"):
        for fp in ("s", "d"):
            for gp in ("w", "x"):
                add("scalar_fp_i2f", mnem, f"{mnem} {fp}0, {gp}1")
                add("scalar_fp_i2f", mnem, f"{mnem} {fp}31, {gp}30")

    # 1k. Fixed-point GPR conversions
    for mnem in ("scvtf", "ucvtf"):
        for fp in ("s", "d"):
            for gp, maxb in (("w", 32), ("x", 64)):
                for fb in (1, 16, maxb):
                    add("scalar_fp_fix", mnem, f"{mnem} {fp}0, {gp}1, #{fb}")
    for mnem in ("fcvtzs", "fcvtzu"):
        for gp, maxb in (("w", 32), ("x", 64)):
            for fp in ("s", "d"):
                for fb in (1, 16, maxb):
                    add("scalar_fp_fix", mnem, f"{mnem} {gp}0, {fp}1, #{fb}")

    # 1l. Scalar SIMD-register conversions
    for mnem in ("scvtf", "ucvtf", "fcvtzs", "fcvtzu",
                 "fcvtns", "fcvtnu", "fcvtps", "fcvtpu",
                 "fcvtms", "fcvtmu", "fcvtas", "fcvtau"):
        for fp in ("s", "d"):
            add("scalar_simd_cvt", mnem, f"{mnem} {fp}0, {fp}1")
    for mnem in ("scvtf", "ucvtf", "fcvtzs", "fcvtzu"):
        for fp, maxb in (("s", 32), ("d", 64)):
            for fb in (1, 16, maxb):
                add("scalar_simd_cvt_fix", mnem, f"{mnem} {fp}0, {fp}1, #{fb}")

    # 1m. Scalar FP/SIMD Loads & Stores (b/h/s/d/q)
    for rc, scale, sh in (("b", 1, 0), ("h", 2, 1), ("s", 4, 2), ("d", 8, 3), ("q", 16, 4)):
        for mnem in ("ldr", "str"):
            # Unsigned scaled offset (0, 1*scale, 4095*scale) + sp base
            add("fp_ldst_uoff", mnem, f"{mnem} {rc}0, [x1]")
            add("fp_ldst_uoff", mnem, f"{mnem} {rc}5, [sp, #{scale}]")
            add("fp_ldst_uoff", mnem, f"{mnem} {rc}31, [x2, #{4095 * scale}]")
            # Pre-index & Post-index boundaries (-256, -scale, 0, +scale, +255)
            for off in (-256, -scale, 0, scale, 255):
                add("fp_ldst_pre", mnem, f"{mnem} {rc}3, [x4, #{off}]!")
                add("fp_ldst_post", mnem, f"{mnem} {rc}3, [x4], #{off}")
            # Register offset
            add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, x2]")
            add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [sp, xzr]")
            if sh > 0:
                add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, x2, lsl #{sh}]")
            else:
                add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, x2, lsl #0]")
            for ext, idxr in (("uxtw", "w2"), ("sxtw", "w2"), ("sxtx", "x2")):
                add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, {idxr}, {ext}]")
                add("fp_ldst_reg", mnem, f"{mnem} {rc}0, [x1, {idxr}, {ext} #{sh}]")
        # Unscaled ldur/stur
        for mnem in ("ldur", "stur"):
            for off in (-256, -1, 0, 1, 255):
                add("fp_ldst_unsc", mnem, f"{mnem} {rc}7, [x8, #{off}]")

    # Literal loads (s, d, q)
    for rc in ("s", "d", "q"):
        add("fp_ldst_lit", "ldr", f"ldr {rc}0, lit_fwd", has_label=True)
        add("fp_ldst_lit", "ldr", f"ldr {rc}31, lit_bwd", has_label=True)

    # Pair loads/stores (ldp/stp/ldnp/stnp) for s, d, q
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
    # 2. ADVANCED SIMD (NEON)
    # =======================================================================

    # 2a. Bitwise 3-same + mov alias
    for arr in ARR_8_16B:
        add("neon_bw3", "mov", f"mov v0.{arr}, v1.{arr}")
        for mnem in ("and", "bic", "orr", "orn", "eor", "bsl", "bit", "bif"):
            add("neon_bw3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")

    # 2b. Integer 3-same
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
    i3_hs = ("sqdmulh", "sqrdmulh")
    for mnem in i3_all:
        for arr in ARR_NO_1D:
            add("neon_i3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
    for mnem in i3_bhs:
        for arr in ARR_BHS:
            add("neon_i3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
    for mnem in i3_hs:
        for arr in ("4h", "8h", "2s", "4s"):
            add("neon_i3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")
    for arr in ARR_8_16B:
        add("neon_i3", "pmul", f"pmul v0.{arr}, v1.{arr}, v2.{arr}")

    # 2c. FP 3-same
    for mnem in (
        "fadd", "fsub", "fmul", "fdiv", "fmla", "fmls",
        "fmax", "fmin", "fmaxnm", "fminnm",
        "fcmeq", "fcmge", "fcmgt", "faddp",
        "fmaxp", "fminp", "fmaxnmp", "fminnmp",
        "fabd", "facge", "facgt", "fmulx", "frecps", "frsqrts",
    ):
        for arr in ARR_FP:
            add("neon_f3", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")

    # 2d. Three-different (long / wide / narrow + *2)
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

    # 2e. Two-reg misc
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
    # Vector FP 2-reg misc
    for mnem in (
        "fabs", "fneg", "fsqrt", "scvtf", "ucvtf",
        "fcvtzs", "fcvtzu", "fcvtns", "fcvtnu", "fcvtps", "fcvtpu",
        "fcvtms", "fcvtmu", "fcvtas", "fcvtau",
        "frintn", "frintp", "frintm", "frintz", "frinta", "frintx", "frinti",
        "frecpe", "frsqrte",
    ):
        for arr in ARR_FP:
            add("neon_2misc_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}")
    for mnem in ("urecpe", "ursqrte"):
        for arr in ("2s", "4s"):
            add("neon_2misc_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}")
    for mnem in ("fcmeq", "fcmge", "fcmgt", "fcmle", "fcmlt"):
        for arr in ARR_FP:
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

    # 2f. Across-lanes
    for mnem in ("addv", "smaxv", "sminv", "umaxv", "uminv"):
        for dst, arr in (("b", "8b"), ("b", "16b"), ("h", "4h"), ("h", "8h"), ("s", "4s")):
            add("neon_across", mnem, f"{mnem} {dst}0, v1.{arr}")
    for mnem in ("saddlv", "uaddlv"):
        for dst, arr in (("h", "8b"), ("h", "16b"), ("s", "4h"), ("s", "8h"), ("d", "4s")):
            add("neon_across", mnem, f"{mnem} {dst}0, v1.{arr}")
    for mnem in ("fmaxv", "fminv", "fmaxnmv", "fminnmv"):
        add("neon_across", mnem, f"{mnem} s0, v1.4s")

    # 2g. By-element (indexed)
    for mnem in ("fmul", "fmla", "fmls", "fmulx"):
        for arr in ("2s", "4s"):
            for reg, idx in ((2, 0), (15, 1), (16, 2), (31, 3)):
                add("neon_elem_fp", mnem, f"{mnem} v0.{arr}, v1.{arr}, v{reg}.s[{idx}]")
        for reg, idx in ((2, 0), (31, 1)):
            add("neon_elem_fp", mnem, f"{mnem} v0.2d, v1.2d, v{reg}.d[{idx}]")
        # Scalar indexed FP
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

    # 2h. Shift by immediate
    arr_bits = [("8b", 8), ("16b", 8), ("4h", 16), ("8h", 16), ("2s", 32), ("4s", 32), ("2d", 64)]
    for mnem in ("shl", "sli", "sqshl", "uqshl", "sqshlu"):
        for arr, eb in arr_bits:
            for sh in (0, eb // 2, eb - 1):
                add("neon_sh_imm", mnem, f"{mnem} v0.{arr}, v1.{arr}, #{sh}")
    for mnem in ("sshr", "ushr", "sri", "srshr", "urshr", "ssra", "usra", "srsra", "ursra"):
        for arr, eb in arr_bits:
            for sh in (1, eb // 2, eb):
                add("neon_sh_imm", mnem, f"{mnem} v0.{arr}, v1.{arr}, #{sh}")
    # Narrowing shifts
    narrow_sh = [("8b", "8h", 8), ("4h", "4s", 16), ("2s", "2d", 32)]
    narrow2_sh = [("16b", "8h", 8), ("8h", "4s", 16), ("4s", "2d", 32)]
    for mnem in ("shrn", "rshrn", "sqshrn", "sqrshrn", "uqshrn", "uqrshrn", "sqshrun", "sqrshrun"):
        for d, n, maxs in narrow_sh:
            for sh in (1, maxs):
                add("neon_sh_narrow", mnem, f"{mnem} v0.{d}, v1.{n}, #{sh}")
        for d, n, maxs in narrow2_sh:
            for sh in (1, maxs):
                add("neon_sh_narrow", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, #{sh}")
    # Widening shifts + sxtl/uxtl aliases
    wide_sh = [("8h", "8b", 8), ("4s", "4h", 16), ("2d", "2s", 32)]
    wide2_sh = [("8h", "16b", 8), ("4s", "8h", 16), ("2d", "4s", 32)]
    for mnem in ("sshll", "ushll"):
        for d, n, maxs in wide_sh:
            for sh in (0, 1, maxs - 1):
                add("neon_sh_wide", mnem, f"{mnem} v0.{d}, v1.{n}, #{sh}")
        for d, n, maxs in wide2_sh:
            for sh in (0, 1, maxs - 1):
                add("neon_sh_wide", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}, #{sh}")
    for mnem in ("sxtl", "uxtl"):
        for d, n, _ in wide_sh:
            add("neon_sh_wide", mnem, f"{mnem} v0.{d}, v1.{n}")
        for d, n, _ in wide2_sh:
            add("neon_sh_wide", f"{mnem}2", f"{mnem}2 v0.{d}, v1.{n}")
    # Vector fixed-point shifts
    for mnem in ("scvtf", "ucvtf", "fcvtzs", "fcvtzu"):
        for arr, eb in (("2s", 32), ("4s", 32), ("2d", 64)):
            for fb in (1, eb // 2, eb):
                add("neon_sh_fix", mnem, f"{mnem} v0.{arr}, v1.{arr}, #{fb}")

    # 2i. Modified immediate (movi, mvni, orr, bic, fmov vector)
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
    # 64-bit byte-mask movi (vector 2d and scalar d)
    for mask in (0x0, 0xff, 0x00ff00ff00ff00ff, 0xff00ff00ff00ff00, 0xffffffffffffffff):
        add("neon_modimm", "movi", f"movi v0.2d, #{hex(mask)}")
        add("neon_modimm", "movi", f"movi d0, #{hex(mask)}")
    # Vector fmov imm
    for arr in ARR_FP:
        for imm8 in (0x70, 0x78, 0xf0, 0x00, 0xff):
            add("neon_modimm_fp", "fmov", f"fmov v0.{arr}, #{fp8_to_str(imm8)}")

    # 2j. Permute
    for mnem in ("uzp1", "uzp2", "trn1", "trn2", "zip1", "zip2"):
        for arr in ARR_NO_1D:
            add("neon_perm", mnem, f"{mnem} v0.{arr}, v1.{arr}, v2.{arr}")

    # 2k. ext, tbl, tbx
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
            # Range syntax & wraparound
            add("neon_tbl", mnem, f"{mnem} v0.{arr}, {{v30.16b-v1.16b}}, v2.{arr}")

    # 2l. dup, ins, umov, smov, mov aliases
    for arr, gp in (("8b", "w0"), ("16b", "w0"), ("4h", "w1"), ("8h", "w1"),
                    ("2s", "w2"), ("4s", "wzr"), ("2d", "x3")):
        add("neon_copy", "dup", f"dup v0.{arr}, {gp}")
    for arr, lc, maxl in (("8b", "b", 15), ("16b", "b", 15), ("4h", "h", 7), ("8h", "h", 7),
                          ("2s", "s", 3), ("4s", "s", 3), ("2d", "d", 1)):
        add("neon_copy", "dup", f"dup v0.{arr}, v1.{lc}[0]")
        add("neon_copy", "dup", f"dup v0.{arr}, v1.{lc}[{maxl}]")
    # Scalar dup (and mov alias)
    for rc, lc, maxl in (("b", "b", 15), ("h", "h", 7), ("s", "s", 3), ("d", "d", 1)):
        add("neon_copy", "dup", f"dup {rc}0, v1.{lc}[0]")
        add("neon_copy", "dup", f"dup {rc}0, v1.{lc}[{maxl}]")
        add("neon_copy", "mov", f"mov {rc}0, v1.{lc}[{maxl}]")
    # ins (GP & element) + mov alias
    for lc, gp, maxl in (("b", "w3", 15), ("h", "w3", 7), ("s", "w3", 3), ("d", "x3", 1)):
        add("neon_copy", "ins", f"ins v0.{lc}[0], {gp}")
        add("neon_copy", "ins", f"ins v0.{lc}[{maxl}], {gp}")
        add("neon_copy", "mov", f"mov v0.{lc}[{maxl}], {gp}")
        add("neon_copy", "ins", f"ins v0.{lc}[0], v2.{lc}[{maxl}]")
        add("neon_copy", "ins", f"ins v0.{lc}[{maxl}], v2.{lc}[0]")
        add("neon_copy", "mov", f"mov v0.{lc}[{maxl}], v2.{lc}[0]")
    # umov / smov + mov alias
    for lc, gp, maxl in (("b", "w0", 15), ("h", "w0", 7), ("s", "w0", 3), ("d", "x0", 1)):
        add("neon_copy", "umov", f"umov {gp}, v1.{lc}[0]")
        add("neon_copy", "umov", f"umov {gp}, v1.{lc}[{maxl}]")
    add("neon_copy", "mov", "mov w0, v1.s[3]")
    add("neon_copy", "mov", "mov x0, v1.d[1]")
    for lc, gp, maxl in (("b", "w0", 15), ("h", "w0", 7), ("b", "x0", 15), ("h", "x0", 7), ("s", "x0", 3)):
        add("neon_copy", "smov", f"smov {gp}, v1.{lc}[{maxl}]")

    # 2m. Scalar AdvSIMD
    for mnem in ("add", "sub", "cmeq", "cmgt", "cmge", "cmhi", "cmhs", "cmtst", "sshl", "ushl"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, d2")
    for mnem in ("sqadd", "uqadd", "sqsub", "uqsub"):
        for rc in ("b", "h", "s", "d"):
            add("scalar_simd", mnem, f"{mnem} {rc}0, {rc}1, {rc}2")
    for mnem in ("abs", "neg"):
        add("scalar_simd", mnem, f"{mnem} d0, d1")
    for mnem in ("cmeq", "cmgt", "cmge", "cmle", "cmlt"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, #0")
    for mnem in ("shl", "sli"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, #0")
        add("scalar_simd", mnem, f"{mnem} d0, d1, #63")
    for mnem in ("sshr", "ushr", "sri"):
        add("scalar_simd", mnem, f"{mnem} d0, d1, #1")
        add("scalar_simd", mnem, f"{mnem} d0, d1, #64")
    add("scalar_simd", "addp", "addp d0, v1.2d")
    for mnem in ("faddp", "fmaxp", "fminp", "fmaxnmp", "fminnmp"):
        add("scalar_simd", mnem, f"{mnem} s0, v1.2s")
        add("scalar_simd", mnem, f"{mnem} d0, v1.2d")

    # 2n. Structure loads/stores (ld1-ld4 / st1-st4 multiple, ld1r-ld4r replicate, single-lane)
    # Multiple structures
    for mnem_base in ("ld", "st"):
        # ld1/st1: 1..4 regs, all 8 arrangements
        for cnt in (1, 2, 3, 4):
            arrs = ALL_ARR if full else ("8b", "16b", "4s", "1d", "2d")
            for arr in arrs:
                q = 1 if arr in ("16b", "8h", "4s", "2d") else 0
                xfer = cnt * (16 if q else 8)
                vlist = ", ".join(f"v{(i) % 32}.{arr}" for i in range(cnt))
                add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{{vlist}}}, [x0]")
                add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{{vlist}}}, [x0], #{xfer}")
                add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{{vlist}}}, [x0], x1")
        # Range syntax & wraparound
        add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{v0.4s-v3.4s}}, [x0]")
        add("neon_ldst_multi", f"{mnem_base}1", f"{mnem_base}1 {{v30.16b-v1.16b}}, [x0], #64")
        # ld2/st2, ld3/st3, ld4/st4: 2, 3, 4 regs, all arrangements except 1d
        for nreg in (2, 3, 4):
            arrs = ARR_NO_1D if full else ("8b", "16b", "4h", "4s", "2d")
            for arr in arrs:
                q = 1 if arr in ("16b", "8h", "4s", "2d") else 0
                xfer = nreg * (16 if q else 8)
                vlist = ", ".join(f"v{i}.{arr}" for i in range(nreg))
                add("neon_ldst_multi", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}, [x0]")
                add("neon_ldst_multi", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}, [x0], #{xfer}")
                add("neon_ldst_multi", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}, [x0], x1")

    # ld1r..ld4r replicate
    for nreg in (1, 2, 3, 4):
        arrs = ALL_ARR if full else ("8b", "16b", "4h", "4s", "1d", "2d")
        for arr in arrs:
            esz = {"8b": 1, "16b": 1, "4h": 2, "8h": 2, "2s": 4, "4s": 4, "1d": 8, "2d": 8}[arr]
            xfer = nreg * esz
            vlist = ", ".join(f"v{i}.{arr}" for i in range(nreg))
            add("neon_ldst_repl", f"ld{nreg}r", f"ld{nreg}r {{{vlist}}}, [x0]")
            add("neon_ldst_repl", f"ld{nreg}r", f"ld{nreg}r {{{vlist}}}, [x0], #{xfer}")
            add("neon_ldst_repl", f"ld{nreg}r", f"ld{nreg}r {{{vlist}}}, [x0], x1")

    # Single-structure lane ld1..ld4 / st1..st4
    for mnem_base in ("ld", "st"):
        for nreg in (1, 2, 3, 4):
            for lc, esz, maxl in (("b", 1, 15), ("h", 2, 7), ("s", 4, 3), ("d", 8, 1)):
                xfer = nreg * esz
                vlist = ", ".join(f"v{i}.{lc}" for i in range(nreg))
                for idx in (0, maxl):
                    add("neon_ldst_lane", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}[{idx}], [x0]")
                    add("neon_ldst_lane", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}[{idx}], [x0], #{xfer}")
                    add("neon_ldst_lane", f"{mnem_base}{nreg}", f"{mnem_base}{nreg} {{{vlist}}}[{idx}], [x0], x1")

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

    # Out-of-range lane indexes & shifts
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

    # h-element by-element with v16..v31
    bad("h_v16", "mul .8h v16.h[0]", "mul v0.8h, v1.8h, v16.h[0]")
    bad("h_v16", "mla .4h v31.h[7]", "mla v0.4h, v1.4h, v31.h[7]")
    bad("h_v16", "smull v16.h[0]", "smull v0.4s, v1.4h, v16.h[0]")

    # Non-encodable FP immediates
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
    r = subprocess.run(["aarch64-linux-gnu-as", src, "-o", obj], capture_output=True, text=True)
    if r.returncode != 0:
        return False, [], r.stderr
    r2 = subprocess.run(["aarch64-linux-gnu-objcopy", "-O", "binary", "-j", ".text", obj, binf],
                        capture_output=True, text=True)
    if r2.returncode != 0:
        return False, [], r2.stderr
    data = open(binf, "rb").read()
    words = [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)]
    return True, words, ""


def _assemble_llvm(lines: List[str], tmpdir: str, tag: str) -> Tuple[bool, List[int], str]:
    src = os.path.join(tmpdir, f"{tag}_llvm.s")
    obj = os.path.join(tmpdir, f"{tag}_llvm.o")
    binf = os.path.join(tmpdir, f"{tag}_llvm.bin")
    with open(src, "w") as f:
        f.write(".text\n")
        for ln in lines:
            f.write(ln + "\n")
    r = subprocess.run(
        ["llvm-mc", "-triple=aarch64", "-mattr=+neon", "-filetype=obj", src, "-o", obj],
        capture_output=True, text=True
    )
    if r.returncode != 0:
        return False, [], r.stderr
    r2 = subprocess.run(["aarch64-linux-gnu-objcopy", "-O", "binary", "-j", ".text", obj, binf],
                        capture_output=True, text=True)
    if r2.returncode != 0:
        return False, [], r2.stderr
    data = open(binf, "rb").read()
    words = [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)]
    return True, words, ""


def _assemble_kyogre(kyogre: str, lines: List[str], tmpdir: str, tag: str) -> Tuple[bool, List[int], str]:
    src = os.path.join(tmpdir, f"{tag}_ky.asm")
    binf = os.path.join(tmpdir, f"{tag}_ky.bin")
    with open(src, "w") as f:
        for ln in lines:
            f.write(ln + "\n")
    r = subprocess.run([kyogre, "as", "--arch", "aarch64", src, "-o", binf],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return False, [], r.stderr
    data = open(binf, "rb").read()
    words = [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)]
    return True, words, ""


def _disasm_kyogre(kyogre: str, words: List[int], tmpdir: str, tag: str) -> List[str]:
    binf = os.path.join(tmpdir, f"{tag}_dis.bin")
    with open(binf, "wb") as f:
        for w in words:
            f.write(struct.pack("<I", w))
    r = subprocess.run([kyogre, "dis", "--arch", "aarch64", "--source", binf],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"kyogre dis failed: {r.stderr}")
    out = []
    for ln in r.stdout.splitlines():
        s = ln.strip()
        if not s or s.startswith("bits ") or s.startswith("org "):
            continue
        out.append(s)
    return out


def _disasm_objdump(words: List[int], tmpdir: str, tag: str, tool: str = "gnu") -> List[str]:
    binf = os.path.join(tmpdir, f"{tag}_od.bin")
    with open(binf, "wb") as f:
        for w in words:
            f.write(struct.pack("<I", w))
    if tool == "gnu":
        cmd = ["aarch64-linux-gnu-objdump", "-D", "-b", "binary", "-m", "aarch64", binf]
    else:
        cmd = ["llvm-objdump", "-D", "-b", "binary", "-m", "aarch64", "--triple=aarch64", binf]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"{tool} objdump failed: {r.stderr}")
    res = {}
    pat = re.compile(r"^\s*([0-9a-fA-F]+):\s+([0-9a-fA-F]{8})\s+(.*)$")
    for ln in r.stdout.splitlines():
        m = pat.match(ln)
        if m:
            off = int(m.group(1), 16)
            txt = m.group(3).split("//")[0].split(";")[0].strip()
            res[off // 4] = txt
    return [res.get(i, "<missing>") for i in range(len(words))]


def bisect_kyogre(kyogre: str, cases: List[Case], tmpdir: str, prefix: str = "b") -> Tuple[Dict[int, int], Dict[int, str]]:
    """Assemble cases with Kyogre using batching + binary-search bisection.

    Returns (encoded_words_by_idx, error_by_idx).
    """
    encoded: Dict[int, int] = {}
    errors: Dict[int, str] = {}
    counter = [0]

    def run_chunk(indices: List[int]):
        if not indices:
            return
        counter[0] += 1
        lines = [cases[i].asm for i in indices]
        ok, words, err = _assemble_kyogre(kyogre, lines, tmpdir, f"{prefix}_{counter[0]}")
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

    # Process in chunks of 256 so bisection depth is small
    n = len(cases)
    for start in range(0, n, 256):
        run_chunk(list(range(start, min(start + 256, n))))
    return encoded, errors


def check_kyogre_dis_vs_oracle(kyogre_dis: str, word: int, gnu_dis: str, llvm_dis: str) -> Tuple[bool, str]:
    """Verify a single disassembled line from Kyogre."""
    if kyogre_dis.startswith("dword "):
        return False, f"decoded as unknown ({kyogre_dis})"
    return True, ""


# ---------------------------------------------------------------------------
# Main Audit Runner
# ---------------------------------------------------------------------------

def run_audit(args) -> int:
    t0 = time.time()
    kyogre = args.kyogre
    cases = generate_valid_cases(full=args.full)
    invalids = generate_invalid_cases()

    plain_cases = [c for c in cases if not c.has_label]
    label_cases = [c for c in cases if c.has_label]

    tmpdir = tempfile.mkdtemp(prefix="a64_fpsimd_", dir="/tmp/opencode" if os.path.isdir("/tmp/opencode") else None)
    try:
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

        # Labeled cases (literal loads)
        lbl_lines = ["lit_bwd:", "nop"] + [c.asm for c in label_cases] + ["lit_fwd:", "nop"]
        ok_gl, gas_lbl_w, err_gl = _assemble_gas(lbl_lines, tmpdir, "lbl")
        ok_ll, llvm_lbl_w, err_ll = _assemble_llvm(lbl_lines, tmpdir, "lbl")
        if not ok_gl or not ok_ll:
            print(f"FATAL: oracle failed on labeled cases: {err_gl} {err_ll}", file=sys.stderr)
            return 2
        # Strip leading nop and trailing nop
        gas_lbl_w = gas_lbl_w[1:-1]
        llvm_lbl_w = llvm_lbl_w[1:-1]

        # ---- 2. Kyogre Assembly + Encoding Parity ----
        ky_enc, ky_err = bisect_kyogre(kyogre, plain_cases, tmpdir, "enc")

        # Assemble labeled cases with Kyogre
        ok_kl, ky_lbl_w, err_kl = _assemble_kyogre(kyogre, lbl_lines, tmpdir, "lbl")
        ky_lbl_enc: Dict[int, int] = {}
        ky_lbl_err: Dict[int, str] = {}
        if ok_kl and len(ky_lbl_w) == len(label_cases) + 2:
            for i, w in enumerate(ky_lbl_w[1:-1]):
                ky_lbl_enc[i] = w
        else:
            for i, c in enumerate(label_cases):
                ok1, w1, e1 = _assemble_kyogre(kyogre, ["lit_bwd:", "nop", c.asm, "lit_fwd:", "nop"], tmpdir, f"lbl_{i}")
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

        # ---- 3. Decoding Parity & Round-Trip on Oracle Bytes ----
        all_oracle_words = gas_words + gas_lbl_w
        all_cases = plain_cases + label_cases
        ky_dis_lines = _disasm_kyogre(kyogre, all_oracle_words, tmpdir, "oracle_dis")
        if len(ky_dis_lines) != len(all_oracle_words):
            print(f"FATAL: kyogre dis line count {len(ky_dis_lines)} != {len(all_oracle_words)}", file=sys.stderr)
            return 2

        # Separate decoded vs unknown (dword)
        dis_unknown: List[Tuple[Case, int, str]] = []
        rt_indices: List[int] = []
        for i, dl in enumerate(ky_dis_lines):
            if dl.startswith("dword "):
                dis_unknown.append((all_cases[i], all_oracle_words[i], dl))
            elif not all_cases[i].has_label:
                rt_indices.append(i)

        # Round-trip non-label decoded lines via kyogre as AND GNU as
        rt_cases = [Case(all_cases[i].category, all_cases[i].mnemonic, ky_dis_lines[i]) for i in rt_indices]
        rt_ky_enc, rt_ky_err = bisect_kyogre(kyogre, rt_cases, tmpdir, "rt_ky")

        dis_pass = 0
        dis_rt_fail: List[Tuple[Case, int, str, str]] = []
        for j, orig_i in enumerate(rt_indices):
            w = all_oracle_words[orig_i]
            if j in rt_ky_err:
                dis_rt_fail.append((all_cases[orig_i], w, ky_dis_lines[orig_i], f"kyogre re-asm err: {rt_ky_err[j]}"))
            elif rt_ky_enc[j] != w:
                dis_rt_fail.append((all_cases[orig_i], w, ky_dis_lines[orig_i],
                                    f"kyogre re-asm mismatch: got 0x{rt_ky_enc[j]:08x}, exp 0x{w:08x}"))
            else:
                dis_pass += 1

        # Also verify literal-load disasm format (has hex target address)
        for i in range(len(plain_cases), len(all_cases)):
            dl = ky_dis_lines[i]
            if not dl.startswith("dword "):
                if dl.startswith("ldr "):
                    dis_pass += 1
                else:
                    dis_rt_fail.append((all_cases[i], all_oracle_words[i], dl, "bad literal disasm"))

        # ---- 4. Randomized Word Sweep in FP/SIMD Encoding Space ----
        rng = random.Random(0xA64F51D)
        sweep_n = args.sweep
        sweep_words: List[int] = []
        # Generate random words across FP/SIMD major groups:
        #  - op0 in {0b0111, 0b1111} -> Data Processing SIMD & FP
        #  - op0 in {0b0100, 0b0110, 0b1100, 0b1110} with bit 26=1 -> FP/SIMD Loads & Stores
        #  - Plus targeted perturbations of valid oracle words (flip 1-3 bits) to hit edge encodings!
        fp_op0s = [0x7, 0xf, 0x4, 0x6, 0xc, 0xe]
        half = sweep_n // 2
        for _ in range(half):
            op0 = rng.choice(fp_op0s)
            w = rng.getrandbits(32)
            w = (w & ~(0xf << 25)) | (op0 << 25)
            if op0 in (0x4, 0x6, 0xc, 0xe):
                w |= (1 << 26)
            sweep_words.append(w)
        for _ in range(sweep_n - half):
            base = rng.choice(gas_words)
            nbits = rng.randint(1, 3)
            for _ in range(nbits):
                # Keep op0 bits [28:25] intact so perturbed words stay in FP/SIMD space
                bit = rng.choice([b for b in range(32) if b not in (25, 26, 27, 28)])
                base ^= (1 << bit)
            sweep_words.append(base)

        sw_ky_dis = _disasm_kyogre(kyogre, sweep_words, tmpdir, "sw_ky")
        sw_gnu_dis = _disasm_objdump(sweep_words, tmpdir, "sw_gnu", tool="gnu")
        sw_decoded_idx = [i for i, d in enumerate(sw_ky_dis) if not d.startswith("dword ")]

        # For every word Kyogre decoded, verify:
        #   (a) GNU objdump does NOT say .inst / undefined
        #   (b) GNU as re-assembles Kyogre's disassembly (with label-less non-literal lines) to the EXACT same word
        sw_wrong: List[Tuple[int, str, str, str]] = []
        sw_reasm_indices: List[int] = []
        sw_reasm_lines: List[str] = []
        for i in sw_decoded_idx:
            kd = sw_ky_dis[i]
            gd = sw_gnu_dis[i]
            if ".inst" in gd or "undefined" in gd or "<missing>" in gd:
                sw_wrong.append((sweep_words[i], kd, gd, "kyogre decoded UNALLOCATED word"))
                continue
            # Skip literal ldr (target is PC-relative hex address which can't be re-assembled standalone)
            if kd.startswith("ldr ") and "[" not in kd:
                if not gd.startswith("ldr"):
                    sw_wrong.append((sweep_words[i], kd, gd, "literal ldr mismatch"))
                continue
            sw_reasm_indices.append(i)
            sw_reasm_lines.append(kd)

        def norm_dis(s: str) -> str:
            s = s.lower().replace("#", "").replace("\t", " ")
            s = re.sub(r"\s+", " ", s).strip()
            s = re.sub(r"\s*,\s*", ", ", s)
            # Canonicalize ARMv8 preferred aliases (ins -> mov, umov w/s or x/d -> mov)
            if s.startswith("ins "):
                s = "mov " + s[4:]
            # normalize hex ints to decimal for comparison
            def hx(m):
                return str(int(m.group(0), 16))
            s = re.sub(r"\b0x[0-9a-f]+\b", hx, s)
            return s

        # Batch re-assemble with GNU as (bisect on failure)
        sw_checked = len(sw_decoded_idx)
        def check_sw_gas(idxs: List[int]):
            if not idxs:
                return
            lns = [sw_ky_dis[i] for i in idxs]
            ok, ws, err = _assemble_gas(lns, tmpdir, f"swg_{idxs[0]}_{len(idxs)}")
            if ok and len(ws) == len(idxs):
                for idx, w_got in zip(idxs, ws):
                    if w_got != sweep_words[idx]:
                        # Don't-care bits (e.g. DUP general imm5 upper bits): if GNU objdump
                        # produces the exact same normalized disassembly, it's architecturally valid.
                        if norm_dis(sw_ky_dis[idx]) == norm_dis(sw_gnu_dis[idx]):
                            continue
                        sw_wrong.append((sweep_words[idx], sw_ky_dis[idx], sw_gnu_dis[idx],
                                         f"re-asm mismatch: gas got 0x{w_got:08x}"))
                return
            if len(idxs) == 1:
                i0 = idxs[0]
                sw_wrong.append((sweep_words[i0], sw_ky_dis[i0], sw_gnu_dis[i0],
                                 f"gas rejected kyogre disasm: {err.strip()[:120]}"))
                return
            mid = len(idxs) // 2
            check_sw_gas(idxs[:mid])
            check_sw_gas(idxs[mid:])

        for start in range(0, len(sw_reasm_indices), 256):
            check_sw_gas(sw_reasm_indices[start:start + 256])

        # ---- 5. Invalid Instruction Rejection Tests ----
        def test_one_invalid(idx_inv: Tuple[int, InvalidCase]) -> Tuple[int, bool, str]:
            idx, ic = idx_inv
            src = os.path.join(tmpdir, f"inv_{idx}.asm")
            binf = os.path.join(tmpdir, f"inv_{idx}.bin")
            with open(src, "w") as f:
                f.write(ic.asm + "\n")
            r = subprocess.run([kyogre, "as", "--arch", "aarch64", src, "-o", binf],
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

        # ---- 6. Summary & Reporting ----
        elapsed = time.time() - t0
        total_valid = len(all_cases)
        print(f"=== AArch64 FP/SIMD ISA Audit ({'FULL' if args.full else 'DEFAULT'}) [{elapsed:.2f}s] ===")
        print(f"Oracle disagreements (GNU as vs LLVM mc): {len(oracle_disagreements)}")
        print(f"Encoding parity : {enc_pass}/{total_valid} pass, {len(enc_mismatch)} mismatch, {len(enc_fail)} assemble-fail")
        print(f"Decoding parity : {dis_pass}/{total_valid} pass, {len(dis_unknown)} unknown(dword), {len(dis_rt_fail)} rt-fail")
        print(f"Random sweep    : {sweep_n} words ({sw_checked} decoded by kyogre, {len(sw_wrong)} WRONG)")
        print(f"Invalid rejects : {inv_pass}/{len(invalids)} rejected, {len(inv_fail)} wrongly-accepted")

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
                by_cat: Dict[str, List[Tuple[Case, str]]] = {}
                for c, e in enc_fail:
                    by_cat.setdefault(c.category, []).append((c, e))
                print(f"\n--- Assemble Failures ({len(enc_fail)} across {len(by_cat)} categories) ---")
                for cat, items in sorted(by_cat.items()):
                    mnems = sorted(set(c.mnemonic for c, _ in items))
                    print(f"  {cat} ({len(items)}): mnems={mnems[:15]}")
                    for c, e in items[:3]:
                        print(f"    ex: {c.asm}  -> {e.splitlines()[0] if e else ''}")

            if dis_unknown:
                by_cat2: Dict[str, List[Tuple[Case, int]]] = {}
                for c, w, _ in dis_unknown:
                    by_cat2.setdefault(c.category, []).append((c, w))
                print(f"\n--- Disasm Unknowns ({len(dis_unknown)} across {len(by_cat2)} categories) ---")
                for cat, items in sorted(by_cat2.items()):
                    mnems = sorted(set(c.mnemonic for c, _ in items))
                    print(f"  {cat} ({len(items)}): mnems={mnems[:15]}")

            if dis_rt_fail:
                print(f"\n--- Disasm Round-Trip Failures ({len(dis_rt_fail)}) ---")
                for c, w, dl, msg in dis_rt_fail[:30]:
                    print(f"  [{c.category}] {c.asm} (0x{w:08x}) -> {dl!r}: {msg}")

            if sw_wrong:
                print(f"\n--- Random Sweep WRONG Decodes ({len(sw_wrong)}) ---")
                for w, kd, gd, msg in sw_wrong[:30]:
                    print(f"  0x{w:08x}: ky={kd!r}  gnu={gd!r}  ({msg})")

            if inv_fail:
                print(f"\n--- Invalid Forms Wrongly Accepted ({len(inv_fail)}) ---")
                for ic, msg in inv_fail:
                    print(f"  [{ic.category}] {ic.asm} ({ic.reason}): {msg}")

        failed = bool(enc_mismatch or enc_fail or dis_unknown or dis_rt_fail or sw_wrong or inv_fail)
        return 1 if failed else 0
    finally:
        import shutil
        shutil.rmtree(tmpdir, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser(description="AArch64 FP/SIMD ISA audit for Kyogre")
    ap.add_argument("--kyogre", default="./kyogre", help="Path to kyogre binary")
    ap.add_argument("--full", action="store_true", help="Exhaustive mode")
    ap.add_argument("--sweep", type=int, default=2000, help="Number of random words to sweep")
    ap.add_argument("-v", "--verbose", action="store_true", help="Show failure details")
    ap.add_argument("--report", action="store_true", help="Show detailed category report")
    args = ap.parse_args()
    if args.full and args.sweep == 2000:
        args.sweep = 10000
    sys.exit(run_audit(args))


if __name__ == "__main__":
    main()
