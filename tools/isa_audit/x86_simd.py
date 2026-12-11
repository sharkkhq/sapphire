#!/usr/bin/env python3
"""Data-driven x86 FP/SIMD instruction-form audit harness for Sapphire.

Tests instruction FORMS (mnemonics x operand combinations x widths x addressing
modes x CPU modes) against llvm-mc and GNU as/objdump oracles:
  1. Encoding parity (byte-identical to oracles)
  2. Decoding parity (sapphire disasm on oracle bytes matches llvm-mc semantically)
  3. Round-trip parity (sapphire build on sapphire disasm output reproduces oracle bytes)
  4. Negative rejection (architecturally invalid forms fail with non-zero exit)
"""

from __future__ import annotations

import argparse
import concurrent.futures
import os
import re
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple

from x86_accept import (
    AcceptStats,
    BaseForm,
    default_adjudicator,
    run_differential_acceptance,
)
from x86_simd_norm import normalize_disasm, run_decode_sweep, run_llvm_mc_disasm_batch

SAPPHIRE = os.environ.get("SAPPHIRE", "./sapphire")

# ---------------------------------------------------------------------------
# Addressing modes per CPU mode (sapphire_syntax, gas_llvm_syntax, tag)
# ---------------------------------------------------------------------------

ADDR_MODES_64_CORE: List[Tuple[str, str, str]] = [
    ("[rdi]", "[rdi]", "base"),
    ("[rdi + 0x10]", "[rdi + 0x10]", "disp8"),
    ("[rdi + 0x1234]", "[rdi + 0x1234]", "disp32"),
    ("[rsp]", "[rsp]", "rsp_base"),
    ("[rsp + 0x10]", "[rsp + 0x10]", "rsp_disp8"),
    ("[rbp]", "[rbp]", "rbp_base"),
    ("[r12 + 0x20]", "[r12 + 0x20]", "r12_disp8"),
    ("[r13]", "[r13]", "r13_base"),
    ("[rdi + rax*4 + 0x10]", "[rdi + rax*4 + 0x10]", "sib_s4"),
    ("[r8 + r9*8 + 0x100]", "[r8 + r9*8 + 0x100]", "rex_xb_s8"),
    ("[rax*2 + 0x40]", "[rax*2 + 0x40]", "nobase_s2"),
    ("[edi + 0x10]", "[edi + 0x10]", "addr32_67"),
]

ADDR_MODES_64_QUICK: List[Tuple[str, str, str]] = [
    ("[rdi]", "[rdi]", "base"),
    ("[r8 + r9*8 + 0x10]", "[r8 + r9*8 + 0x10]", "rex_xb_s8"),
]

SIZE_KW = {
    1: ("byte", "byte ptr"),
    2: ("word", "word ptr"),
    4: ("dword", "dword ptr"),
    8: ("qword", "qword ptr"),
    16: ("xmmword", "xmmword ptr"),
    32: ("ymmword", "ymmword ptr"),
    64: ("zmmword", "zmmword ptr"),
}


@dataclass(frozen=True)
class FormCase:
    mnemonic: str
    family: str
    bits: int
    ky_asm: str
    oracle_asm: str
    tag: str


@dataclass(frozen=True)
class NegCase:
    mnemonic: str
    bits: int
    ky_asm: str
    reason: str


def fmt_mem(mem_ky: str, mem_or: str, sz: Optional[int], explicit: bool) -> Tuple[str, str]:
    if not explicit or sz is None:
        return mem_ky, mem_or
    k_kw, o_kw = SIZE_KW[sz]
    return f"{k_kw} {mem_ky}", f"{o_kw} {mem_or}"


# ---------------------------------------------------------------------------
# Declarative Instruction Form Definitions
# ---------------------------------------------------------------------------

GENERAL_SIMD_SPECS: List[Tuple[str, str, set]] = [
    # Moves
    ("movaps", "SSE", {"2op", "256", "store"}),
    ("movapd", "SSE2", {"2op", "256", "store"}),
    ("movups", "SSE", {"2op", "256", "store"}),
    ("movupd", "SSE2", {"2op", "256", "store"}),
    ("movdqa", "SSE2", {"2op", "256", "store"}),
    ("movdqu", "SSE2", {"2op", "256", "store"}),
    ("movss", "SSE", {"2op", "store", "scalar_mov", "mem_sz=4"}),
    ("movsd", "SSE2", {"2op", "store", "scalar_mov", "mem_sz=8"}),
    ("movhlps", "SSE", {"reg_only_src"}),
    ("movlhps", "SSE", {"reg_only_src"}),
    ("movlps", "SSE", {"store", "mem_only_src", "mem_sz=8"}),
    ("movlpd", "SSE2", {"store", "mem_only_src", "mem_sz=8"}),
    ("movhps", "SSE", {"store", "mem_only_src", "mem_sz=8"}),
    ("movhpd", "SSE2", {"store", "mem_only_src", "mem_sz=8"}),
    # Non-temporal stores & loads
    ("movntps", "SSE", {"2op", "256", "store_only"}),
    ("movntpd", "SSE2", {"2op", "256", "store_only"}),
    ("movntdq", "SSE2", {"2op", "256", "store_only"}),
    ("movntdqa", "SSE4.1", {"2op", "256", "mem_only_src"}),
    # SSE3 FP moves & addsub
    ("movddup", "SSE3", {"2op", "256", "mem_sz=8"}),
    ("movsldup", "SSE3", {"2op", "256"}),
    ("movshdup", "SSE3", {"2op", "256"}),
    ("addsubps", "SSE3", {"256"}),
    ("addsubpd", "SSE3", {"256"}),
    # Packed & Scalar FP ALU
    ("addps", "SSE", {"256"}),
    ("addpd", "SSE2", {"256"}),
    ("addss", "SSE", {"mem_sz=4"}),
    ("addsd", "SSE2", {"mem_sz=8"}),
    ("subps", "SSE", {"256"}),
    ("subpd", "SSE2", {"256"}),
    ("subss", "SSE", {"mem_sz=4"}),
    ("subsd", "SSE2", {"mem_sz=8"}),
    ("mulps", "SSE", {"256"}),
    ("mulpd", "SSE2", {"256"}),
    ("mulss", "SSE", {"mem_sz=4"}),
    ("mulsd", "SSE2", {"mem_sz=8"}),
    ("divps", "SSE", {"256"}),
    ("divpd", "SSE2", {"256"}),
    ("divss", "SSE", {"mem_sz=4"}),
    ("divsd", "SSE2", {"mem_sz=8"}),
    ("minps", "SSE", {"256"}),
    ("minpd", "SSE2", {"256"}),
    ("minss", "SSE", {"mem_sz=4"}),
    ("minsd", "SSE2", {"mem_sz=8"}),
    ("maxps", "SSE", {"256"}),
    ("maxpd", "SSE2", {"256"}),
    ("maxss", "SSE", {"mem_sz=4"}),
    ("maxsd", "SSE2", {"mem_sz=8"}),
    ("sqrtps", "SSE", {"2op", "256"}),
    ("sqrtpd", "SSE2", {"2op", "256"}),
    ("sqrtss", "SSE", {"mem_sz=4"}),
    ("sqrtsd", "SSE2", {"mem_sz=8"}),
    ("rsqrtps", "SSE", {"2op", "256"}),
    ("rsqrtss", "SSE", {"mem_sz=4"}),
    ("rcpps", "SSE", {"2op", "256"}),
    ("rcpss", "SSE", {"mem_sz=4"}),
    ("andps", "SSE", {"256"}),
    ("andpd", "SSE2", {"256"}),
    ("andnps", "SSE", {"256"}),
    ("andnpd", "SSE2", {"256"}),
    ("orps", "SSE", {"256"}),
    ("orpd", "SSE2", {"256"}),
    ("xorps", "SSE", {"256"}),
    ("xorpd", "SSE2", {"256"}),
    ("ucomiss", "SSE", {"2op", "mem_sz=4"}),
    ("ucomisd", "SSE2", {"2op", "mem_sz=8"}),
    ("comiss", "SSE", {"2op", "mem_sz=4"}),
    ("comisd", "SSE2", {"2op", "mem_sz=8"}),
    ("cmpps", "SSE", {"imm", "256"}),
    ("cmppd", "SSE2", {"imm", "256"}),
    ("cmpss", "SSE", {"imm", "mem_sz=4"}),
    ("cmpsd", "SSE2", {"imm", "mem_sz=8"}),
    ("shufps", "SSE", {"imm", "256"}),
    ("shufpd", "SSE2", {"imm", "256"}),
    ("unpcklps", "SSE", {"256"}),
    ("unpcklpd", "SSE2", {"256"}),
    ("unpckhps", "SSE", {"256"}),
    ("unpckhpd", "SSE2", {"256"}),
    ("haddps", "SSE3", {"256"}),
    ("haddpd", "SSE3", {"256"}),
    ("hsubps", "SSE3", {"256"}),
    ("hsubpd", "SSE3", {"256"}),
    ("roundps", "SSE4.1", {"imm", "2op", "256"}),
    ("roundpd", "SSE4.1", {"imm", "2op", "256"}),
    ("roundss", "SSE4.1", {"imm", "mem_sz=4"}),
    ("roundsd", "SSE4.1", {"imm", "mem_sz=8"}),
    ("blendps", "SSE4.1", {"imm", "256"}),
    ("blendpd", "SSE4.1", {"imm", "256"}),
    ("dpps", "SSE4.1", {"imm", "256"}),
    ("dppd", "SSE4.1", {"imm"}),
    # Conversions
    ("cvtss2sd", "SSE2", {"mem_sz=4"}),
    ("cvtsd2ss", "SSE2", {"mem_sz=8"}),
    ("cvtps2pd", "SSE2", {"2op", "256", "hsrc"}),
    ("cvtpd2ps", "SSE2", {"2op", "256", "hdst"}),
    ("cvtdq2ps", "SSE2", {"2op", "256"}),
    ("cvtps2dq", "SSE2", {"2op", "256"}),
    ("cvttps2dq", "SSE2", {"2op", "256"}),
    ("cvtdq2pd", "SSE2", {"2op", "256", "hsrc"}),
    ("cvtpd2dq", "SSE2", {"2op", "256", "hdst"}),
    ("cvttpd2dq", "SSE2", {"2op", "256", "hdst"}),
    # Packed Integer ALU, Compare, Min/Max, Shuffle, Blend, Pack/Unpack
    ("paddb", "SSE2", {"256"}),
    ("paddw", "SSE2", {"256"}),
    ("paddd", "SSE2", {"256"}),
    ("paddq", "SSE2", {"256"}),
    ("psubb", "SSE2", {"256"}),
    ("psubw", "SSE2", {"256"}),
    ("psubd", "SSE2", {"256"}),
    ("psubq", "SSE2", {"256"}),
    ("paddsb", "SSE2", {"256"}),
    ("paddsw", "SSE2", {"256"}),
    ("paddusb", "SSE2", {"256"}),
    ("paddusw", "SSE2", {"256"}),
    ("psubsb", "SSE2", {"256"}),
    ("psubsw", "SSE2", {"256"}),
    ("psubusb", "SSE2", {"256"}),
    ("psubusw", "SSE2", {"256"}),
    ("pavgb", "SSE2", {"256"}),
    ("pavgw", "SSE2", {"256"}),
    ("pmullw", "SSE2", {"256"}),
    ("pmulhw", "SSE2", {"256"}),
    ("pmulhuw", "SSE2", {"256"}),
    ("pmuludq", "SSE2", {"256"}),
    ("pmaddwd", "SSE2", {"256"}),
    ("pmulld", "SSE4.1", {"256"}),
    ("pmuldq", "SSE4.1", {"256"}),
    ("pmulhrsw", "SSSE3", {"256"}),
    ("pmaddubsw", "SSSE3", {"256"}),
    ("phaddw", "SSSE3", {"256"}),
    ("phaddd", "SSSE3", {"256"}),
    ("phaddsw", "SSSE3", {"256"}),
    ("phsubw", "SSSE3", {"256"}),
    ("phsubd", "SSSE3", {"256"}),
    ("phsubsw", "SSSE3", {"256"}),
    ("psignb", "SSSE3", {"256"}),
    ("psignw", "SSSE3", {"256"}),
    ("psignd", "SSSE3", {"256"}),
    ("phminposuw", "SSE4.1", {"2op"}),
    ("mpsadbw", "SSE4.1", {"imm", "256"}),
    ("insertps", "SSE4.1", {"imm", "mem_sz=4"}),
    ("pmovsxbw", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=8"}),
    ("pmovsxbd", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=4"}),
    ("pmovsxbq", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=2"}),
    ("pmovsxwd", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=8"}),
    ("pmovsxwq", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=4"}),
    ("pmovsxdq", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=8"}),
    ("pmovzxbw", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=8"}),
    ("pmovzxbd", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=4"}),
    ("pmovzxbq", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=2"}),
    ("pmovzxwd", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=8"}),
    ("pmovzxwq", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=4"}),
    ("pmovzxdq", "SSE4.1", {"2op", "256", "hsrc", "mem_sz=8"}),
    ("pcmpestrm", "SSE4.2", {"imm", "2op"}),
    ("pcmpestri", "SSE4.2", {"imm", "2op"}),
    ("pcmpistrm", "SSE4.2", {"imm", "2op"}),
    ("pcmpistri", "SSE4.2", {"imm", "2op"}),
    ("pand", "SSE2", {"256"}),
    ("pandn", "SSE2", {"256"}),
    ("por", "SSE2", {"256"}),
    ("pxor", "SSE2", {"256"}),
    ("pcmpeqb", "SSE2", {"256"}),
    ("pcmpeqw", "SSE2", {"256"}),
    ("pcmpeqd", "SSE2", {"256"}),
    ("pcmpeqq", "SSE4.1", {"256"}),
    ("pcmpgtb", "SSE2", {"256"}),
    ("pcmpgtw", "SSE2", {"256"}),
    ("pcmpgtd", "SSE2", {"256"}),
    ("pcmpgtq", "SSE4.2", {"256"}),
    ("pminub", "SSE2", {"256"}),
    ("pmaxub", "SSE2", {"256"}),
    ("pminsw", "SSE2", {"256"}),
    ("pmaxsw", "SSE2", {"256"}),
    ("pminsb", "SSE4.1", {"256"}),
    ("pminsd", "SSE4.1", {"256"}),
    ("pminuw", "SSE4.1", {"256"}),
    ("pminud", "SSE4.1", {"256"}),
    ("pmaxsb", "SSE4.1", {"256"}),
    ("pmaxsd", "SSE4.1", {"256"}),
    ("pmaxuw", "SSE4.1", {"256"}),
    ("pmaxud", "SSE4.1", {"256"}),
    ("pabsb", "SSSE3", {"2op", "256"}),
    ("pabsw", "SSSE3", {"2op", "256"}),
    ("pabsd", "SSSE3", {"2op", "256"}),
    ("pshufb", "SSSE3", {"256"}),
    ("ptest", "SSE4.1", {"2op", "256"}),
    ("punpcklbw", "SSE2", {"256"}),
    ("punpcklwd", "SSE2", {"256"}),
    ("punpckldq", "SSE2", {"256"}),
    ("punpcklqdq", "SSE2", {"256"}),
    ("punpckhbw", "SSE2", {"256"}),
    ("punpckhwd", "SSE2", {"256"}),
    ("punpckhdq", "SSE2", {"256"}),
    ("punpckhqdq", "SSE2", {"256"}),
    ("packsswb", "SSE2", {"256"}),
    ("packuswb", "SSE2", {"256"}),
    ("packssdw", "SSE2", {"256"}),
    ("packusdw", "SSE4.1", {"256"}),
    ("pshufd", "SSE2", {"imm", "2op", "256"}),
    ("pshuflw", "SSE2", {"imm", "2op", "256"}),
    ("pshufhw", "SSE2", {"imm", "2op", "256"}),
    ("palignr", "SSSE3", {"imm", "256"}),
    ("pblendw", "SSE4.1", {"imm", "256"}),
    ("psadbw", "SSE2", {"256"}),
    # AVX2 VEX-only
    ("pblendd", "AVX2", {"imm", "256", "vexonly"}),
    ("psrlvd", "AVX2", {"256", "vexonly"}),
    ("psrlvq", "AVX2", {"256", "vexonly"}),
    ("psravd", "AVX2", {"256", "vexonly"}),
    ("psllvd", "AVX2", {"256", "vexonly"}),
    ("psllvq", "AVX2", {"256", "vexonly"}),
    # F16C, AES-NI, PCLMULQDQ, misc SSE/AVX
    ("cvtph2ps", "F16C", {"2op", "256", "hsrc", "vexonly"}),
    ("aesimc", "AES", {"2op"}),
    ("aesenc", "AES", set()),
    ("aesenclast", "AES", set()),
    ("aesdec", "AES", set()),
    ("aesdeclast", "AES", set()),
    ("aeskeygenassist", "AES", {"imm", "2op"}),
    ("pclmulqdq", "PCLMUL", {"imm"}),
    ("lddqu", "SSE3", {"2op", "256", "mem_only_src"}),
    ("maskmovdqu", "SSE2", {"2op", "reg_only_src"}),
    ("testps", "AVX", {"2op", "256", "vexonly"}),
    ("testpd", "AVX", {"2op", "256", "vexonly"}),
    # SHA-NI
    ("sha256msg1", "SHA", {"2op", "novex"}),
    ("sha256msg2", "SHA", {"2op", "novex"}),
]

SHIFT_SPECS: List[Tuple[str, bool]] = [
    ("psllw", False), ("pslld", False), ("psllq", False),
    ("psrlw", False), ("psrld", False), ("psrlq", False),
    ("psraw", False), ("psrad", False),
    ("pslldq", True), ("psrldq", True),
]


def _get_mem_sz(flags: set, default_sz: int) -> int:
    for f in flags:
        if f.startswith("mem_sz="):
            return int(f.split("=")[1])
    return default_sz


def generate_positive_cases(full: bool = False) -> List[FormCase]:
    cases: List[FormCase] = []
    mem64 = ADDR_MODES_64_CORE if full else ADDR_MODES_64_QUICK

    # 1. General SSE + VEX table instructions
    for mn, fam, flags in GENERAL_SIMD_SPECS:
        has_imm = "imm" in flags
        is_2op = "2op" in flags
        allow_256 = "256" in flags
        has_store = "store" in flags
        store_only = "store_only" in flags
        novex = "novex" in flags
        vexonly = "vexonly" in flags
        hdst = "hdst" in flags
        hsrc = "hsrc" in flags
        mem_only_src = "mem_only_src" in flags
        reg_only_src = "reg_only_src" in flags
        scalar_mov = "scalar_mov" in flags
        imm_suf = ", 0x01" if (has_imm and mn == "pclmulqdq") else (", 0x03" if has_imm else "")
        mem_sz_128 = _get_mem_sz(flags, 8 if hsrc else 16)

        # --- Legacy SSE (64-bit) ---
        if not vexonly:
            if store_only:
                for mk, mo, mtag in mem64[:2]:
                    cases.append(FormCase(mn, fam, 64, f"{mn} {mk}, xmm4", f"{mn} {mo}, xmm4", f"sse_mr_{mtag}"))
                cases.append(FormCase(mn, fam, 64, f"{mn} [r12 + 0x10], xmm11", f"{mn} [r12 + 0x10], xmm11", "sse_mr_hi"))
            else:
                if not mem_only_src:
                    cases.append(FormCase(mn, fam, 64, f"{mn} xmm0, xmm1{imm_suf}", f"{mn} xmm0, xmm1{imm_suf}", "sse_rr_lo"))
                    cases.append(FormCase(mn, fam, 64, f"{mn} xmm8, xmm15{imm_suf}", f"{mn} xmm8, xmm15{imm_suf}", "sse_rr_hi"))
                if not reg_only_src:
                    for mk, mo, mtag in (ADDR_MODES_64_CORE if (full or mn in ("addps", "movdqu", "paddd")) else mem64[:2]):
                        cases.append(FormCase(mn, fam, 64, f"{mn} xmm2, {mk}{imm_suf}", f"{mn} xmm2, {mo}{imm_suf}", f"sse_rm_{mtag}"))
                    ek, eo = fmt_mem("[rdi + 0x10]", "[rdi + 0x10]", mem_sz_128, True)
                    cases.append(FormCase(mn, fam, 64, f"{mn} xmm3, {ek}{imm_suf}", f"{mn} xmm3, {eo}{imm_suf}", "sse_rm_szkw"))
                if has_store:
                    for mk, mo, mtag in mem64[:2]:
                        cases.append(FormCase(mn, fam, 64, f"{mn} {mk}, xmm4", f"{mn} {mo}, xmm4", f"sse_mr_{mtag}"))
                    cases.append(FormCase(mn, fam, 64, f"{mn} [r12 + 0x10], xmm11", f"{mn} [r12 + 0x10], xmm11", "sse_mr_hi"))

            # Legacy SSE (32-bit & 16-bit representative)
            if full or mn in ("movaps", "movdqu", "movss", "movsd", "addps", "paddd", "pshufd", "roundsd", "movlps", "movhlps", "movntdq"):
                if store_only:
                    cases.append(FormCase(mn, fam, 32, f"{mn} [eax + 0x10], xmm3", f"{mn} [eax + 0x10], xmm3", "sse32_mr"))
                else:
                    if not mem_only_src:
                        cases.append(FormCase(mn, fam, 32, f"{mn} xmm0, xmm1{imm_suf}", f"{mn} xmm0, xmm1{imm_suf}", "sse32_rr"))
                        cases.append(FormCase(mn, fam, 16, f"{mn} xmm0, xmm1{imm_suf}", f"{mn} xmm0, xmm1{imm_suf}", "sse16_rr"))
                    if not reg_only_src:
                        cases.append(FormCase(mn, fam, 32, f"{mn} xmm2, [eax + ecx*4 + 0x10]{imm_suf}", f"{mn} xmm2, [eax + ecx*4 + 0x10]{imm_suf}", "sse32_rm"))
                        cases.append(FormCase(mn, fam, 16, f"{mn} xmm2, [bx + si + 0x10]{imm_suf}", f"{mn} xmm2, [bx + si + 0x10]{imm_suf}", "sse16_rm"))
                    if has_store:
                        cases.append(FormCase(mn, fam, 32, f"{mn} [esp + 0x10], xmm3", f"{mn} [esp + 0x10], xmm3", "sse32_mr"))

        if novex:
            continue

        vmn = "v" + mn
        vfam = "AVX2" if (allow_256 and mn.startswith("p")) else "AVX"

        # --- VEX 128-bit ---
        if store_only:
            for mk, mo, mtag in mem64[:2]:
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} {mk}, xmm4", f"{vmn} {mo}, xmm4", f"vex128_mr_{mtag}"))
        elif scalar_mov:
            cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm0, xmm1, xmm2", f"{vmn} xmm0, xmm1, xmm2", "vex128_rrr_lo"))
            cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm8, xmm9, xmm15", f"{vmn} xmm8, xmm9, xmm15", "vex128_rrr_hi"))
            for mk, mo, mtag in mem64[:2]:
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm2, {mk}", f"{vmn} xmm2, {mo}", f"vex128_rm_{mtag}"))
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} {mk}, xmm4", f"{vmn} {mo}, xmm4", f"vex128_mr_{mtag}"))
        elif is_2op:
            if not mem_only_src:
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm0, xmm1{imm_suf}", f"{vmn} xmm0, xmm1{imm_suf}", "vex128_rr_lo"))
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm8, xmm15{imm_suf}", f"{vmn} xmm8, xmm15{imm_suf}", "vex128_rr_hi"))
            if not reg_only_src:
                for mk, mo, mtag in mem64[:2]:
                    ek, eo = fmt_mem(mk, mo, 16 if hdst else None, hdst)
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm2, {ek}{imm_suf}", f"{vmn} xmm2, {eo}{imm_suf}", f"vex128_rm_{mtag}"))
            if has_store:
                for mk, mo, mtag in mem64[:2]:
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} {mk}, xmm4", f"{vmn} {mo}, xmm4", f"vex128_mr_{mtag}"))
        else:
            if not mem_only_src:
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm0, xmm1, xmm2{imm_suf}", f"{vmn} xmm0, xmm1, xmm2{imm_suf}", "vex128_rrr_lo"))
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm8, xmm9, xmm15{imm_suf}", f"{vmn} xmm8, xmm9, xmm15{imm_suf}", "vex128_rrr_hi"))
            if not reg_only_src:
                for mk, mo, mtag in mem64[:2]:
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm2, xmm3, {mk}{imm_suf}", f"{vmn} xmm2, xmm3, {mo}{imm_suf}", f"vex128_rrm_{mtag}"))
            if has_store:
                for mk, mo, mtag in mem64[:2]:
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} {mk}, xmm4", f"{vmn} {mo}, xmm4", f"vex128_mr_{mtag}"))

        # --- VEX 256-bit ---
        if allow_256:
            if store_only:
                for mk, mo, mtag in mem64[:2]:
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} {mk}, ymm4", f"{vmn} {mo}, ymm4", f"vex256_mr_{mtag}"))
            elif is_2op:
                if hdst:
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm0, ymm1{imm_suf}", f"{vmn} xmm0, ymm1{imm_suf}", "vex256_hdst_rr_lo"))
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm8, ymm15{imm_suf}", f"{vmn} xmm8, ymm15{imm_suf}", "vex256_hdst_rr_hi"))
                    ek, eo = fmt_mem("[rdi + 0x20]", "[rdi + 0x20]", 32, True)
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} xmm2, {ek}{imm_suf}", f"{vmn} xmm2, {eo}{imm_suf}", "vex256_hdst_rm"))
                elif hsrc:
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm0, xmm1{imm_suf}", f"{vmn} ymm0, xmm1{imm_suf}", "vex256_hsrc_rr_lo"))
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm8, xmm15{imm_suf}", f"{vmn} ymm8, xmm15{imm_suf}", "vex256_hsrc_rr_hi"))
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm2, [rdi + 0x10]{imm_suf}", f"{vmn} ymm2, [rdi + 0x10]{imm_suf}", "vex256_hsrc_rm"))
                else:
                    if not mem_only_src:
                        cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm0, ymm1{imm_suf}", f"{vmn} ymm0, ymm1{imm_suf}", "vex256_rr_lo"))
                        cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm8, ymm15{imm_suf}", f"{vmn} ymm8, ymm15{imm_suf}", "vex256_rr_hi"))
                    for mk, mo, mtag in mem64[:2]:
                        cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm2, {mk}{imm_suf}", f"{vmn} ymm2, {mo}{imm_suf}", f"vex256_rm_{mtag}"))
                    if has_store:
                        for mk, mo, mtag in mem64[:2]:
                            cases.append(FormCase(vmn, vfam, 64, f"{vmn} {mk}, ymm4", f"{vmn} {mo}, ymm4", f"vex256_mr_{mtag}"))
            else:
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm0, ymm1, ymm2{imm_suf}", f"{vmn} ymm0, ymm1, ymm2{imm_suf}", "vex256_rrr_lo"))
                cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm8, ymm9, ymm15{imm_suf}", f"{vmn} ymm8, ymm9, ymm15{imm_suf}", "vex256_rrr_hi"))
                for mk, mo, mtag in (ADDR_MODES_64_CORE if (full or mn in ("addps", "paddd")) else mem64[:2]):
                    cases.append(FormCase(vmn, vfam, 64, f"{vmn} ymm2, ymm3, {mk}{imm_suf}", f"{vmn} ymm2, ymm3, {mo}{imm_suf}", f"vex256_rrm_{mtag}"))

            if full or mn in ("addps", "paddd", "movdqu", "pshufd", "psllvd"):
                if store_only:
                    cases.append(FormCase(vmn, vfam, 32, f"{vmn} [eax + 0x20], ymm3", f"{vmn} [eax + 0x20], ymm3", "vex32_256_mr"))
                elif is_2op and not hdst and not hsrc and not mem_only_src:
                    cases.append(FormCase(vmn, vfam, 32, f"{vmn} ymm0, ymm1{imm_suf}", f"{vmn} ymm0, ymm1{imm_suf}", "vex32_256_rr"))
                    cases.append(FormCase(vmn, vfam, 32, f"{vmn} ymm2, [eax + 0x20]{imm_suf}", f"{vmn} ymm2, [eax + 0x20]{imm_suf}", "vex32_256_rm"))
                elif not is_2op:
                    cases.append(FormCase(vmn, vfam, 32, f"{vmn} ymm0, ymm1, ymm2{imm_suf}", f"{vmn} ymm0, ymm1, ymm2{imm_suf}", "vex32_256_rrr"))
                    cases.append(FormCase(vmn, vfam, 32, f"{vmn} ymm2, ymm3, [eax + ecx*4 + 0x20]{imm_suf}", f"{vmn} ymm2, ymm3, [eax + ecx*4 + 0x20]{imm_suf}", "vex32_256_rrm"))

    # SHA256RNDS2 & SSE4.1/AVX variable blends & PCLMUL pseudo-mnemonics & F16C vcvtps2ph & vmaskmov*
    cases.extend([
        FormCase("sha256rnds2", "SHA", 64, "sha256rnds2 xmm1, xmm2", "sha256rnds2 xmm1, xmm2, xmm0", "rr_2op"),
        FormCase("sha256rnds2", "SHA", 64, "sha256rnds2 xmm1, xmm2, xmm0", "sha256rnds2 xmm1, xmm2, xmm0", "rr_3op"),
        FormCase("sha256rnds2", "SHA", 64, "sha256rnds2 xmm8, [rdi + 0x10], xmm0", "sha256rnds2 xmm8, [rdi + 0x10], xmm0", "rm_3op"),
        # SSE4.1 legacy variable blends (2-op and 3-op implicit xmm0)
        FormCase("pblendvb", "SSE4.1", 64, "pblendvb xmm1, xmm2, xmm0", "pblendvb xmm1, xmm2, xmm0", "rr_3op"),
        FormCase("pblendvb", "SSE4.1", 64, "pblendvb xmm1, [rdi + 0x10], xmm0", "pblendvb xmm1, xmmword ptr [rdi + 0x10], xmm0", "rm_3op"),
        FormCase("blendvps", "SSE4.1", 64, "blendvps xmm1, xmm2, xmm0", "blendvps xmm1, xmm2, xmm0", "rr_3op"),
        FormCase("blendvps", "SSE4.1", 64, "blendvps xmm8, [r8 + 0x10], xmm0", "blendvps xmm8, xmmword ptr [r8 + 0x10], xmm0", "rm_3op"),
        FormCase("blendvpd", "SSE4.1", 64, "blendvpd xmm1, xmm2, xmm0", "blendvpd xmm1, xmm2, xmm0", "rr_3op"),
        FormCase("blendvpd", "SSE4.1", 64, "blendvpd xmm9, [rdi], xmm0", "blendvpd xmm9, xmmword ptr [rdi], xmm0", "rm_3op"),
        # VEX 4-op variable blends
        FormCase("vblendvps", "AVX", 64, "vblendvps xmm1, xmm2, xmm3, xmm4", "vblendvps xmm1, xmm2, xmm3, xmm4", "x_rrrr"),
        FormCase("vblendvps", "AVX", 64, "vblendvps ymm1, ymm2, [rdi + 0x20], ymm15", "vblendvps ymm1, ymm2, ymmword ptr [rdi + 0x20], ymm15", "y_rrmr"),
        FormCase("vblendvpd", "AVX", 64, "vblendvpd xmm8, xmm9, xmm10, xmm11", "vblendvpd xmm8, xmm9, xmm10, xmm11", "x_rrrr_hi"),
        FormCase("vblendvpd", "AVX", 64, "vblendvpd ymm1, ymm2, ymm3, ymm4", "vblendvpd ymm1, ymm2, ymm3, ymm4", "y_rrrr"),
        FormCase("vpblendvb", "AVX", 64, "vpblendvb xmm1, xmm2, xmm3, xmm4", "vpblendvb xmm1, xmm2, xmm3, xmm4", "x_rrrr"),
        FormCase("vpblendvb", "AVX2", 64, "vpblendvb ymm1, ymm2, [r12 + 0x20], ymm12", "vpblendvb ymm1, ymm2, ymmword ptr [r12 + 0x20], ymm12", "y_rrmr"),
        FormCase("vblendvps", "AVX", 32, "vblendvps ymm1, ymm2, ymm3, ymm4", "vblendvps ymm1, ymm2, ymm3, ymm4", "m32_y"),
        # F16C vcvtps2ph
        FormCase("vcvtps2ph", "F16C", 64, "vcvtps2ph xmm0, xmm1, 3", "vcvtps2ph xmm0, xmm1, 3", "xx"),
        FormCase("vcvtps2ph", "F16C", 64, "vcvtps2ph xmm0, ymm1, 3", "vcvtps2ph xmm0, ymm1, 3", "xy"),
        FormCase("vcvtps2ph", "F16C", 64, "vcvtps2ph qword [rdi + 8], xmm2, 0", "vcvtps2ph qword ptr [rdi + 8], xmm2, 0", "m64x"),
        FormCase("vcvtps2ph", "F16C", 64, "vcvtps2ph xmmword [r8 + 0x10], ymm9, 4", "vcvtps2ph xmmword ptr [r8 + 0x10], ymm9, 4", "m128y"),
        # PCLMULQDQ pseudo-mnemonics
        FormCase("pclmullqlqdq", "PCLMUL", 64, "pclmullqlqdq xmm0, xmm1", "pclmullqlqdq xmm0, xmm1", "sse_rr"),
        FormCase("pclmulhqlqdq", "PCLMUL", 64, "pclmulhqlqdq xmm0, [rdi]", "pclmulhqlqdq xmm0, xmmword ptr [rdi]", "sse_rm"),
        FormCase("pclmullqhqdq", "PCLMUL", 64, "pclmullqhqdq xmm8, xmm9", "pclmullqhqdq xmm8, xmm9", "sse_rr_hi"),
        FormCase("pclmulhqhqdq", "PCLMUL", 64, "pclmulhqhqdq xmm0, xmm1", "pclmulhqhqdq xmm0, xmm1", "sse_rr"),
        FormCase("vpclmullqlqdq", "PCLMUL", 64, "vpclmullqlqdq xmm0, xmm1, xmm2", "vpclmullqlqdq xmm0, xmm1, xmm2", "vex_rrr"),
        FormCase("vpclmulhqhqdq", "PCLMUL", 64, "vpclmulhqhqdq xmm8, xmm9, [rdi]", "vpclmulhqhqdq xmm8, xmm9, xmmword ptr [rdi]", "vex_rrm"),
        # AVX/AVX2 masked moves
        FormCase("vmaskmovps", "AVX", 64, "vmaskmovps xmm0, xmm1, [rdi + 0x10]", "vmaskmovps xmm0, xmm1, xmmword ptr [rdi + 0x10]", "ld128"),
        FormCase("vmaskmovps", "AVX", 64, "vmaskmovps [rdi + 0x20], ymm1, ymm2", "vmaskmovps ymmword ptr [rdi + 0x20], ymm1, ymm2", "st256"),
        FormCase("vmaskmovpd", "AVX", 64, "vmaskmovpd ymm8, ymm9, [r8 + 0x20]", "vmaskmovpd ymm8, ymm9, ymmword ptr [r8 + 0x20]", "ld256_hi"),
        FormCase("vmaskmovpd", "AVX", 64, "vmaskmovpd [rdi], xmm1, xmm2", "vmaskmovpd xmmword ptr [rdi], xmm1, xmm2", "st128"),
        FormCase("vpmaskmovd", "AVX2", 64, "vpmaskmovd ymm0, ymm1, [rdi]", "vpmaskmovd ymm0, ymm1, ymmword ptr [rdi]", "ld256"),
        FormCase("vpmaskmovd", "AVX2", 64, "vpmaskmovd [rdi], xmm1, xmm2", "vpmaskmovd xmmword ptr [rdi], xmm1, xmm2", "st128"),
        FormCase("vpmaskmovq", "AVX2", 64, "vpmaskmovq xmm0, xmm1, [rdi]", "vpmaskmovq xmm0, xmm1, xmmword ptr [rdi]", "ld128"),
        FormCase("vpmaskmovq", "AVX2", 64, "vpmaskmovq [r12 + 0x20], ymm9, ymm10", "vpmaskmovq ymmword ptr [r12 + 0x20], ymm9, ymm10", "st256_hi"),
        # clflush & movnti
        FormCase("clflush", "SSE2", 64, "clflush [rdi + 0x40]", "clflush byte ptr [rdi + 0x40]", "m64"),
        FormCase("clflush", "SSE2", 32, "clflush [eax + 0x40]", "clflush byte ptr [eax + 0x40]", "m32"),
        FormCase("movnti", "SSE2", 64, "movnti [rdi + 4], eax", "movnti dword ptr [rdi + 4], eax", "m32_r32"),
        FormCase("movnti", "SSE2", 64, "movnti [r12 + 8], r15", "movnti qword ptr [r12 + 8], r15", "m64_r64"),
        FormCase("movnti", "SSE2", 32, "movnti [eax + 4], ecx", "movnti dword ptr [eax + 4], ecx", "m32_r32_32"),
    ])

    # MMX comprehensive suite (64/32/16-bit)
    mmx_alu = [
        "paddb", "paddw", "paddd", "paddq", "psubb", "psubw", "psubd", "psubq",
        "paddsb", "paddsw", "paddusb", "paddusw", "psubsb", "psubsw", "psubusb", "psubusw",
        "pavgb", "pavgw", "pmullw", "pmulhw", "pmulhuw", "pmuludq", "pmaddwd",
        "pmulhrsw", "pmaddubsw", "phaddw", "phaddd", "phaddsw", "phsubw", "phsubd", "phsubsw",
        "psignb", "psignw", "psignd", "pabsb", "pabsw", "pabsd", "pshufb",
        "pand", "pandn", "por", "pxor", "pcmpeqb", "pcmpeqw", "pcmpeqd",
        "pcmpgtb", "pcmpgtw", "pcmpgtd", "pminub", "pmaxub", "pminsw", "pmaxsw",
        "punpcklbw", "punpcklwd", "punpckldq", "punpckhbw", "punpckhwd", "punpckhdq",
        "packsswb", "packuswb", "packssdw", "psadbw",
    ]
    for mn in mmx_alu:
        cases.append(FormCase(mn, "MMX", 64, f"{mn} mm0, mm1", f"{mn} mm0, mm1", "mm_rr"))
        if mn in ("punpcklbw", "punpcklwd", "punpckldq"):
            cases.append(FormCase(mn, "MMX", 64, f"{mn} mm2, dword [rdi + 8]", f"{mn} mm2, dword ptr [rdi + 8]", "mm_rm"))
        else:
            cases.append(FormCase(mn, "MMX", 64, f"{mn} mm2, qword [rdi + 8]", f"{mn} mm2, qword ptr [rdi + 8]", "mm_rm"))
    cases.extend([
        FormCase("emms", "MMX", 64, "emms", "emms", "m64"),
        FormCase("emms", "MMX", 32, "emms", "emms", "m32"),
        FormCase("emms", "MMX", 16, "emms", "emms", "m16"),
        FormCase("palignr", "MMX", 64, "palignr mm0, mm1, 4", "palignr mm0, mm1, 4", "mm_rri"),
        FormCase("palignr", "MMX", 64, "palignr mm2, qword [rdi + 8], 2", "palignr mm2, qword ptr [rdi + 8], 2", "mm_rmi"),
        FormCase("pshufw", "MMX", 64, "pshufw mm0, mm1, 0x1b", "pshufw mm0, mm1, 0x1b", "mm_rri"),
        FormCase("pshufw", "MMX", 64, "pshufw mm2, qword [rdi + 8], 0xe4", "pshufw mm2, qword ptr [rdi + 8], 0xe4", "mm_rmi"),
        FormCase("movntq", "MMX", 64, "movntq qword [rdi + 8], mm3", "movntq qword ptr [rdi + 8], mm3", "m64_mm"),
        FormCase("maskmovq", "MMX", 64, "maskmovq mm0, mm1", "maskmovq mm0, mm1", "mm_mm"),
        FormCase("movd", "MMX", 64, "movd mm0, eax", "movd mm0, eax", "mm_r32"),
        FormCase("movd", "MMX", 64, "movd eax, mm0", "movd eax, mm0", "r32_mm"),
        FormCase("movd", "MMX", 64, "movd mm1, dword [rdi + 4]", "movd mm1, dword ptr [rdi + 4]", "mm_m32"),
        FormCase("movd", "MMX", 64, "movd dword [rdi + 4], mm1", "movd dword ptr [rdi + 4], mm1", "m32_mm"),
        FormCase("movq", "MMX", 64, "movq mm0, mm1", "movq mm0, mm1", "mm_mm"),
        FormCase("movq", "MMX", 64, "movq mm0, rax", "movq mm0, rax", "mm_r64"),
        FormCase("movq", "MMX", 64, "movq rax, mm0", "movq rax, mm0", "r64_mm"),
        FormCase("movq", "MMX", 64, "movq mm2, qword [rdi + 8]", "movq mm2, qword ptr [rdi + 8]", "mm_m64"),
        FormCase("movq", "MMX", 64, "movq qword [rdi + 8], mm2", "movq qword ptr [rdi + 8], mm2", "m64_mm"),
        FormCase("movq", "MMX", 32, "movq mm0, qword [eax + 8]", "movq mm0, qword ptr [eax + 8]", "m32_mm_m64"),
        FormCase("movq2dq", "MMX", 64, "movq2dq xmm0, mm1", "movq2dq xmm0, mm1", "x_mm"),
        FormCase("movdq2q", "MMX", 64, "movdq2q mm0, xmm1", "movdq2q mm0, xmm1", "mm_x"),
        FormCase("pmovmskb", "MMX", 64, "pmovmskb eax, mm0", "pmovmskb eax, mm0", "r32_mm"),
        FormCase("pextrw", "MMX", 64, "pextrw eax, mm1, 2", "pextrw eax, mm1, 2", "r32_mm_i"),
        FormCase("pinsrw", "MMX", 64, "pinsrw mm0, eax, 3", "pinsrw mm0, eax, 3", "mm_r32_i"),
        FormCase("pinsrw", "MMX", 64, "pinsrw mm0, word [rdi + 2], 1", "pinsrw mm0, word ptr [rdi + 2], 1", "mm_m16_i"),
        FormCase("cvtpi2ps", "MMX", 64, "cvtpi2ps xmm0, mm1", "cvtpi2ps xmm0, mm1", "x_mm"),
        FormCase("cvtpi2ps", "MMX", 64, "cvtpi2ps xmm0, qword [rdi]", "cvtpi2ps xmm0, qword ptr [rdi]", "x_m64"),
        FormCase("cvtpi2pd", "MMX", 64, "cvtpi2pd xmm0, mm1", "cvtpi2pd xmm0, mm1", "x_mm"),
        FormCase("cvttps2pi", "MMX", 64, "cvttps2pi mm0, xmm1", "cvttps2pi mm0, xmm1", "mm_x"),
        FormCase("cvtps2pi", "MMX", 64, "cvtps2pi mm0, qword [rdi]", "cvtps2pi mm0, qword ptr [rdi]", "mm_m64"),
        FormCase("cvttpd2pi", "MMX", 64, "cvttpd2pi mm0, xmm1", "cvttpd2pi mm0, xmm1", "mm_x"),
        FormCase("cvtpd2pi", "MMX", 64, "cvtpd2pi mm0, xmmword [rdi]", "cvtpd2pi mm0, xmmword ptr [rdi]", "mm_m128"),
    ])
    for mn in ("psllw", "pslld", "psllq", "psrlw", "psrld", "psrlq", "psraw", "psrad"):
        cases.append(FormCase(mn, "MMX", 64, f"{mn} mm0, 5", f"{mn} mm0, 5", "mm_imm"))
        cases.append(FormCase(mn, "MMX", 64, f"{mn} mm0, mm1", f"{mn} mm0, mm1", "mm_mm"))
        cases.append(FormCase(mn, "MMX", 64, f"{mn} mm2, qword [rdi]", f"{mn} mm2, qword ptr [rdi]", "mm_m64"))

    # x87 FPU comprehensive suite (64-, 32-, and 16-bit modes)
    x87_0op = [
        "fnop", "fchs", "fabs", "ftst", "fxam",
        "fld1", "fldl2t", "fldl2e", "fldpi", "fldlg2", "fldln2", "fldz",
        "f2xm1", "fyl2x", "fptan", "fpatan", "fxtract", "fprem1", "fdecstp", "fincstp",
        "fprem", "fyl2xp1", "fsqrt", "fsincos", "frndint", "fscale", "fsin", "fcos",
        "fcompp", "fucompp", "fnclex", "fninit",
    ]
    for mn in x87_0op:
        cases.append(FormCase(mn, "x87", 64, mn, mn, "x87_64"))
        cases.append(FormCase(mn, "x87", 32, mn, mn, "x87_32"))
        cases.append(FormCase(mn, "x87", 16, mn, mn, "x87_16"))
    # Wait-prefixed (finit/fclex/fstcw/fstsw/fstenv/fsave) - note llvm-mc emits 2 lines (`wait` + `fn*`),
    # so test their encodings in all 3 modes (separate from 1-to-1 disasm stream or tested with fn* + wait).
    for bits, mem_ky, mem_or in [
        (64, "[rdi + 0x10]", "[rdi + 0x10]"),
        (32, "[eax + 0x10]", "[eax + 0x10]"),
        (16, "[bx + si + 0x10]", "[bx + si + 0x10]"),
    ]:
        # Memory load/store/arith/integer/BCD/control
        for mn, sz in [
            ("fld", 4), ("fld", 8), ("fld", 10),
            ("fst", 4), ("fst", 8),
            ("fstp", 4), ("fstp", 8), ("fstp", 10),
            ("fbld", 10), ("fbstp", 10),
            ("fild", 2), ("fild", 4), ("fild", 8),
            ("fist", 2), ("fist", 4),
            ("fistp", 2), ("fistp", 4), ("fistp", 8),
            ("fisttp", 2), ("fisttp", 4), ("fisttp", 8),
            ("fadd", 4), ("fadd", 8), ("fmul", 4), ("fmul", 8),
            ("fcom", 4), ("fcom", 8), ("fcomp", 4), ("fcomp", 8),
            ("fsub", 4), ("fsub", 8), ("fsubr", 4), ("fsubr", 8),
            ("fdiv", 4), ("fdiv", 8), ("fdivr", 4), ("fdivr", 8),
            ("fiadd", 2), ("fiadd", 4), ("fimul", 2), ("fimul", 4),
            ("ficom", 2), ("ficom", 4), ("ficomp", 2), ("ficomp", 4),
            ("fisub", 2), ("fisub", 4), ("fisubr", 2), ("fisubr", 4),
            ("fidiv", 2), ("fidiv", 4), ("fidivr", 2), ("fidivr", 4),
            ("fldcw", 2), ("fnstcw", 2), ("fnstsw", 2),
        ]:
            k_kw = {2: "word", 4: "dword", 8: "qword", 10: "tword"}[sz]
            o_kw = {2: "word ptr", 4: "dword ptr", 8: "qword ptr", 10: "tbyte ptr"}[sz]
            cases.append(FormCase(mn, "x87", bits, f"{mn} {k_kw} {mem_ky}", f"{mn} {o_kw} {mem_or}", f"m{bits}_sz{sz}"))
        for mn in ("fldenv", "fnstenv", "frstor", "fnsave"):
            cases.append(FormCase(mn, "x87", bits, f"{mn} {mem_ky}", f"{mn} {mem_or}", f"m{bits}_env"))
        cases.append(FormCase("fnstsw", "x87", bits, "fnstsw ax", "fnstsw ax", f"m{bits}_ax"))
        # Register st(i) forms (1-op, 2-op both orders, reversed, pop, fcmovcc, fcomi*)
        for mn in ("fld", "fst", "fstp", "fxch", "fcom", "fcomp", "fucom", "fucomp", "ffree", "ffreep"):
            cases.append(FormCase(mn, "x87", bits, f"{mn} st(3)", f"{mn} st(3)", f"m{bits}_st3"))
        for mn in ("fadd", "fmul", "fsub", "fsubr", "fdiv", "fdivr"):
            cases.append(FormCase(mn, "x87", bits, f"{mn} st(0), st(2)", f"{mn} st(0), st(2)", f"m{bits}_st0_2"))
            cases.append(FormCase(mn, "x87", bits, f"{mn} st(2), st(0)", f"{mn} st(2), st(0)", f"m{bits}_st2_0"))
        for mn in ("faddp", "fmulp", "fsubp", "fsubrp", "fdivp", "fdivrp"):
            cases.append(FormCase(mn, "x87", bits, f"{mn} st(2), st(0)", f"{mn} st(2), st(0)", f"m{bits}_pop2"))
        for mn in ("fcomi", "fcomip", "fucomi", "fucomip",
                   "fcmovb", "fcmove", "fcmovbe", "fcmovu",
                   "fcmovnb", "fcmovne", "fcmovnbe", "fcmovnu"):
            cases.append(FormCase(mn, "x87", bits, f"{mn} st(0), st(5)", f"{mn} st(0), st(5)", f"m{bits}_st0_5"))
        cases.append(FormCase("wait", "x87", bits, "wait", "wait", f"m{bits}_wait"))

    # 2. Packed integer shifts
    for mn, imm_only in SHIFT_SPECS:
        cases.append(FormCase(mn, "SSE2", 64, f"{mn} xmm0, 5", f"{mn} xmm0, 5", "sse_imm_lo"))
        cases.append(FormCase(mn, "SSE2", 64, f"{mn} xmm12, 7", f"{mn} xmm12, 7", "sse_imm_hi"))
        cases.append(FormCase(mn, "SSE2", 32, f"{mn} xmm1, 3", f"{mn} xmm1, 3", "sse32_imm"))
        vmn = "v" + mn
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm0, xmm1, 5", f"{vmn} xmm0, xmm1, 5", "vex128_imm_lo"))
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm8, xmm15, 7", f"{vmn} xmm8, xmm15, 7", "vex128_imm_hi"))
        cases.append(FormCase(vmn, "AVX2", 64, f"{vmn} ymm0, ymm1, 5", f"{vmn} ymm0, ymm1, 5", "vex256_imm_lo"))
        cases.append(FormCase(vmn, "AVX2", 64, f"{vmn} ymm8, ymm15, 7", f"{vmn} ymm8, ymm15, 7", "vex256_imm_hi"))
        if not imm_only:
            cases.append(FormCase(mn, "SSE2", 64, f"{mn} xmm0, xmm1", f"{mn} xmm0, xmm1", "sse_rr"))
            cases.append(FormCase(mn, "SSE2", 64, f"{mn} xmm2, [rdi + 0x10]", f"{mn} xmm2, [rdi + 0x10]", "sse_rm"))
            cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm0, xmm1, xmm2", f"{vmn} xmm0, xmm1, xmm2", "vex128_rrr"))
            cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm2, xmm3, [rdi + 0x10]", f"{vmn} xmm2, xmm3, [rdi + 0x10]", "vex128_rrm"))
            cases.append(FormCase(vmn, "AVX2", 64, f"{vmn} ymm0, ymm1, xmm2", f"{vmn} ymm0, ymm1, xmm2", "vex256_rrx"))
            cases.append(FormCase(vmn, "AVX2", 64, f"{vmn} ymm8, ymm9, [r8 + 0x10]", f"{vmn} ymm8, ymm9, [r8 + 0x10]", "vex256_rrm"))

    # 3. GP <-> XMM conversions
    for mn, fam in [("cvtsi2ss", "SSE"), ("cvtsi2sd", "SSE2")]:
        cases.append(FormCase(mn, fam, 64, f"{mn} xmm0, eax", f"{mn} xmm0, eax", "sse_r32"))
        cases.append(FormCase(mn, fam, 64, f"{mn} xmm8, r12d", f"{mn} xmm8, r12d", "sse_r32_hi"))
        cases.append(FormCase(mn, fam, 64, f"{mn} xmm0, rax", f"{mn} xmm0, rax", "sse_r64"))
        cases.append(FormCase(mn, fam, 64, f"{mn} xmm9, r15", f"{mn} xmm9, r15", "sse_r64_hi"))
        cases.append(FormCase(mn, fam, 64, f"{mn} xmm0, dword [rdi + 4]", f"{mn} xmm0, dword ptr [rdi + 4]", "sse_m32"))
        cases.append(FormCase(mn, fam, 64, f"{mn} xmm0, qword [rdi + 8]", f"{mn} xmm0, qword ptr [rdi + 8]", "sse_m64"))
        cases.append(FormCase(mn, fam, 32, f"{mn} xmm0, eax", f"{mn} xmm0, eax", "sse32_r32"))
        vmn = "v" + mn
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm0, xmm1, eax", f"{vmn} xmm0, xmm1, eax", "vex_r32"))
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm8, xmm9, r12", f"{vmn} xmm8, xmm9, r12", "vex_r64_hi"))
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm0, xmm1, dword [rdi + 4]", f"{vmn} xmm0, xmm1, dword ptr [rdi + 4]", "vex_m32"))
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} xmm0, xmm1, qword [rdi + 8]", f"{vmn} xmm0, xmm1, qword ptr [rdi + 8]", "vex_m64"))

    for mn, fam, msz in [
        ("cvttss2si", "SSE", 4), ("cvtss2si", "SSE", 4),
        ("cvttsd2si", "SSE2", 8), ("cvtsd2si", "SSE2", 8),
    ]:
        ek, eo = fmt_mem("[rdi + 8]", "[rdi + 8]", msz, True)
        cases.append(FormCase(mn, fam, 64, f"{mn} eax, xmm0", f"{mn} eax, xmm0", "sse_r32"))
        cases.append(FormCase(mn, fam, 64, f"{mn} r12d, xmm9", f"{mn} r12d, xmm9", "sse_r32_hi"))
        cases.append(FormCase(mn, fam, 64, f"{mn} rax, xmm0", f"{mn} rax, xmm0", "sse_r64"))
        cases.append(FormCase(mn, fam, 64, f"{mn} r15, xmm12", f"{mn} r15, xmm12", "sse_r64_hi"))
        cases.append(FormCase(mn, fam, 64, f"{mn} rax, {ek}", f"{mn} rax, {eo}", "sse_m"))
        cases.append(FormCase(mn, fam, 32, f"{mn} eax, xmm0", f"{mn} eax, xmm0", "sse32_r32"))
        vmn = "v" + mn
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} eax, xmm0", f"{vmn} eax, xmm0", "vex_r32"))
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} r12, xmm15", f"{vmn} r12, xmm15", "vex_r64_hi"))
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} eax, {ek}", f"{vmn} eax, {eo}", "vex_m"))

    # 4. Mask extraction
    for mn, fam in [("pmovmskb", "SSE2"), ("movmskps", "SSE"), ("movmskpd", "SSE2")]:
        cases.append(FormCase(mn, fam, 64, f"{mn} eax, xmm0", f"{mn} eax, xmm0", "sse_r32"))
        cases.append(FormCase(mn, fam, 64, f"{mn} r12d, xmm15", f"{mn} r12d, xmm15", "sse_r32_hi"))
        cases.append(FormCase(mn, fam, 32, f"{mn} eax, xmm0", f"{mn} eax, xmm0", "sse32_r32"))
        vmn = "v" + mn
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} eax, xmm0", f"{vmn} eax, xmm0", "vex128_r32"))
        cases.append(FormCase(vmn, "AVX", 64, f"{vmn} r11d, ymm14", f"{vmn} r11d, ymm14", "vex256_r32_hi"))

    # 5. movd / movq / vmovd / vmovq
    for pfx in ("", "v"):
        fam = "AVX" if pfx else "SSE2"
        cases.append(FormCase(f"{pfx}movd", fam, 64, f"{pfx}movd xmm0, eax", f"{pfx}movd xmm0, eax", "xr32"))
        cases.append(FormCase(f"{pfx}movd", fam, 64, f"{pfx}movd xmm9, r12d", f"{pfx}movd xmm9, r12d", "xr32_hi"))
        cases.append(FormCase(f"{pfx}movd", fam, 64, f"{pfx}movd eax, xmm0", f"{pfx}movd eax, xmm0", "r32x"))
        cases.append(FormCase(f"{pfx}movd", fam, 64, f"{pfx}movd xmm2, [rdi + 4]", f"{pfx}movd xmm2, dword ptr [rdi + 4]", "xm32"))
        cases.append(FormCase(f"{pfx}movd", fam, 64, f"{pfx}movd [rdi + 4], xmm2", f"{pfx}movd dword ptr [rdi + 4], xmm2", "m32x"))
        cases.append(FormCase(f"{pfx}movd", fam, 32, f"{pfx}movd xmm0, eax", f"{pfx}movd xmm0, eax", "m32_xr32"))
        cases.append(FormCase(f"{pfx}movq", fam, 64, f"{pfx}movq xmm0, xmm1", f"{pfx}movq xmm0, xmm1", "xx"))
        cases.append(FormCase(f"{pfx}movq", fam, 64, f"{pfx}movq xmm8, xmm15", f"{pfx}movq xmm8, xmm15", "xx_hi"))
        cases.append(FormCase(f"{pfx}movq", fam, 64, f"{pfx}movq xmm0, rax", f"{pfx}movq xmm0, rax", "xr64"))
        cases.append(FormCase(f"{pfx}movq", fam, 64, f"{pfx}movq rax, xmm0", f"{pfx}movq rax, xmm0", "r64x"))
        cases.append(FormCase(f"{pfx}movq", fam, 64, f"{pfx}movq xmm2, [rdi + 8]", f"{pfx}movq xmm2, qword ptr [rdi + 8]", "xm64"))
        cases.append(FormCase(f"{pfx}movq", fam, 64, f"{pfx}movq [rdi + 8], xmm2", f"{pfx}movq qword ptr [rdi + 8], xmm2", "m64x"))
        cases.append(FormCase(f"{pfx}movq", fam, 32, f"{pfx}movq xmm0, xmm1", f"{pfx}movq xmm0, xmm1", "m32_xx"))
        cases.append(FormCase(f"{pfx}movq", fam, 32, f"{pfx}movq xmm0, [eax + 8]", f"{pfx}movq xmm0, qword ptr [eax + 8]", "m32_xm64"))
        cases.append(FormCase(f"{pfx}movq", fam, 32, f"{pfx}movq [eax + 8], xmm0", f"{pfx}movq qword ptr [eax + 8], xmm0", "m32_m64x"))

    # 6. pextr* / extractps / pinsr*
    for pfx in ("", "v"):
        fam = "AVX" if pfx else "SSE4.1"
        for mn, reg, msz in [
            ("pextrb", "eax", 1), ("pextrw", "eax", 2),
            ("pextrd", "eax", 4), ("pextrq", "rax", 8),
            ("extractps", "eax", 4),
        ]:
            ek, eo = fmt_mem("[rdi + 4]", "[rdi + 4]", msz, True)
            cases.append(FormCase(f"{pfx}{mn}", fam, 64, f"{pfx}{mn} {reg}, xmm1, 1", f"{pfx}{mn} {reg}, xmm1, 1", "reg"))
            cases.append(FormCase(f"{pfx}{mn}", fam, 64, f"{pfx}{mn} {ek}, xmm2, 1", f"{pfx}{mn} {eo}, xmm2, 1", "mem"))
        for mn, reg, msz in [
            ("pinsrb", "eax", 1), ("pinsrw", "eax", 2),
            ("pinsrd", "eax", 4), ("pinsrq", "rax", 8),
        ]:
            ek, eo = fmt_mem("[rdi + 4]", "[rdi + 4]", msz, True)
            if pfx:
                cases.append(FormCase(f"v{mn}", fam, 64, f"v{mn} xmm0, xmm1, {reg}, 1", f"v{mn} xmm0, xmm1, {reg}, 1", "reg"))
                cases.append(FormCase(f"v{mn}", fam, 64, f"v{mn} xmm0, xmm1, {ek}, 1", f"v{mn} xmm0, xmm1, {eo}, 1", "mem"))
            else:
                cases.append(FormCase(mn, fam, 64, f"{mn} xmm0, {reg}, 1", f"{mn} xmm0, {reg}, 1", "reg"))
                cases.append(FormCase(mn, fam, 64, f"{mn} xmm0, {ek}, 1", f"{mn} xmm0, {eo}, 1", "mem"))

    # 7. FMA3 (60 mnemonics: vfmadd/vfmsub/vfnmadd/vfnmsub x 3 x 4 + vfmaddsub/vfmsubadd x 3 x 2)
    for base in ("vfmadd", "vfmsub", "vfnmadd", "vfnmsub"):
        for order in ("132", "213", "231"):
            for suf in ("ps", "pd", "ss", "sd"):
                mn = f"{base}{order}{suf}"
                is_sc = suf in ("ss", "sd")
                cases.append(FormCase(mn, "FMA3", 64, f"{mn} xmm0, xmm1, xmm2", f"{mn} xmm0, xmm1, xmm2", "fma128_rr"))
                cases.append(FormCase(mn, "FMA3", 64, f"{mn} xmm8, xmm9, [r12 + 0x10]", f"{mn} xmm8, xmm9, [r12 + 0x10]", "fma128_rm"))
                if not is_sc:
                    cases.append(FormCase(mn, "FMA3", 64, f"{mn} ymm0, ymm1, ymm2", f"{mn} ymm0, ymm1, ymm2", "fma256_rr"))
                    cases.append(FormCase(mn, "FMA3", 64, f"{mn} ymm8, ymm9, [rdi + rax*4 + 0x20]", f"{mn} ymm8, ymm9, [rdi + rax*4 + 0x20]", "fma256_rm"))
    for base in ("vfmaddsub", "vfmsubadd"):
        for order in ("132", "213", "231"):
            for suf in ("ps", "pd"):
                mn = f"{base}{order}{suf}"
                cases.append(FormCase(mn, "FMA3", 64, f"{mn} xmm0, xmm1, xmm2", f"{mn} xmm0, xmm1, xmm2", "fma128_rr"))
                cases.append(FormCase(mn, "FMA3", 64, f"{mn} ymm8, ymm9, [rdi + 0x20]", f"{mn} ymm8, ymm9, [rdi + 0x20]", "fma256_rm"))

    # 8. AVX / AVX2 Broadcasts, Permutes, Insert/Extract
    for mn, allow_xmm, msz in [
        ("vbroadcastss", True, 4), ("vbroadcastsd", False, 8),
        ("vpbroadcastb", True, 1), ("vpbroadcastw", True, 2),
        ("vpbroadcastd", True, 4), ("vpbroadcastq", True, 8),
    ]:
        ek, eo = fmt_mem("[rdi + 8]", "[rdi + 8]", msz, True)
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm0, xmm1", f"{mn} ymm0, xmm1", "y_x"))
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm8, xmm15", f"{mn} ymm8, xmm15", "y_x_hi"))
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm2, {ek}", f"{mn} ymm2, {eo}", "y_m"))
        if allow_xmm:
            cases.append(FormCase(mn, "AVX2", 64, f"{mn} xmm0, xmm1", f"{mn} xmm0, xmm1", "x_x"))
            cases.append(FormCase(mn, "AVX2", 64, f"{mn} xmm2, {ek}", f"{mn} xmm2, {eo}", "x_m"))
    for mn in ("vbroadcastf128", "vbroadcasti128"):
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm0, [rdi + 0x10]", f"{mn} ymm0, xmmword ptr [rdi + 0x10]", "y_m128"))
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm9, [r12 + 0x20]", f"{mn} ymm9, xmmword ptr [r12 + 0x20]", "y_m128_hi"))

    for mn in ("vpermq", "vpermpd"):
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm0, ymm1, 0x4e", f"{mn} ymm0, ymm1, 0x4e", "rr"))
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm8, [rdi + 0x20], 0x1b", f"{mn} ymm8, [rdi + 0x20], 0x1b", "rm"))
    for mn in ("vpermd", "vpermps"):
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm0, ymm1, ymm2", f"{mn} ymm0, ymm1, ymm2", "rrr"))
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm8, ymm9, [rdi + 0x20]", f"{mn} ymm8, ymm9, [rdi + 0x20]", "rrm"))
    for mn in ("vpermilps", "vpermilpd"):
        cases.append(FormCase(mn, "AVX", 64, f"{mn} xmm0, xmm1, 0x1b", f"{mn} xmm0, xmm1, 0x1b", "x_imm"))
        cases.append(FormCase(mn, "AVX", 64, f"{mn} ymm8, [rdi + 0x20], 0x05", f"{mn} ymm8, [rdi + 0x20], 0x05", "y_m_imm"))
        cases.append(FormCase(mn, "AVX", 64, f"{mn} xmm0, xmm1, xmm2", f"{mn} xmm0, xmm1, xmm2", "x_reg"))
        cases.append(FormCase(mn, "AVX", 64, f"{mn} ymm8, ymm9, [r8 + 0x20]", f"{mn} ymm8, ymm9, [r8 + 0x20]", "y_m_reg"))
    for mn in ("vperm2i128", "vperm2f128"):
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm0, ymm1, ymm2, 0x21", f"{mn} ymm0, ymm1, ymm2, 0x21", "rrr"))
        cases.append(FormCase(mn, "AVX2", 64, f"{mn} ymm8, ymm9, [rdi + 0x20], 0x03", f"{mn} ymm8, ymm9, [rdi + 0x20], 0x03", "rrm"))
    for mn in ("vinserti128", "vinsertf128"):
        cases.append(FormCase(mn, "AVX", 64, f"{mn} ymm0, ymm1, xmm2, 1", f"{mn} ymm0, ymm1, xmm2, 1", "rrx"))
        cases.append(FormCase(mn, "AVX", 64, f"{mn} ymm8, ymm9, [rdi + 0x10], 1", f"{mn} ymm8, ymm9, [rdi + 0x10], 1", "rrm"))
    for mn in ("vextracti128", "vextractf128"):
        cases.append(FormCase(mn, "AVX", 64, f"{mn} xmm0, ymm1, 1", f"{mn} xmm0, ymm1, 1", "xy"))
        cases.append(FormCase(mn, "AVX", 64, f"{mn} [rdi + 0x10], ymm9, 1", f"{mn} [rdi + 0x10], ymm9, 1", "my"))

    # 9. AVX2 VSIB Gathers (all 8 mnemonics x widths x scales x addressing modes)
    cases.extend([
        FormCase("vpgatherdd", "AVX2", 64, "vpgatherdd xmm0, [rdi + xmm1*4 + 0x10], xmm2", "vpgatherdd xmm0, dword ptr [rdi + xmm1*4 + 0x10], xmm2", "x_s4"),
        FormCase("vpgatherdd", "AVX2", 64, "vpgatherdd ymm0, [rdi + ymm4*4 + 0x10], ymm2", "vpgatherdd ymm0, dword ptr [rdi + ymm4*4 + 0x10], ymm2", "y_idx4"),
        FormCase("vpgatherdd", "AVX2", 64, "vpgatherdd xmm0, [xmm1*4 + 0x20], xmm2", "vpgatherdd xmm0, dword ptr [xmm1*4 + 0x20], xmm2", "nobase"),
        FormCase("vpgatherdq", "AVX2", 64, "vpgatherdq xmm0, [rdi + xmm1*8], xmm2", "vpgatherdq xmm0, qword ptr [rdi + xmm1*8], xmm2", "x_s8"),
        FormCase("vpgatherdq", "AVX2", 64, "vpgatherdq ymm8, [r8 + xmm9*8 + 0x20], ymm10", "vpgatherdq ymm8, qword ptr [r8 + xmm9*8 + 0x20], ymm10", "y_xidx_hi"),
        FormCase("vpgatherqd", "AVX2", 64, "vpgatherqd xmm0, [rdi + xmm1*4], xmm2", "vpgatherqd xmm0, dword ptr [rdi + xmm1*4], xmm2", "x_xidx"),
        FormCase("vpgatherqd", "AVX2", 64, "vpgatherqd xmm0, [r12 + ymm13*2 + 0x100], xmm2", "vpgatherqd xmm0, dword ptr [r12 + ymm13*2 + 0x100], xmm2", "x_yidx_s2"),
        FormCase("vpgatherqq", "AVX2", 64, "vpgatherqq ymm0, [edi + ymm1*8 + 0x10], ymm2", "vpgatherqq ymm0, qword ptr [edi + ymm1*8 + 0x10], ymm2", "addr32_67"),
        FormCase("vgatherdps", "AVX2", 64, "vgatherdps xmm0, [rdi + xmm1*1], xmm2", "vgatherdps xmm0, dword ptr [rdi + xmm1*1], xmm2", "x_s1"),
        FormCase("vgatherdps", "AVX2", 64, "vgatherdps ymm8, [rbp + ymm9*4], ymm10", "vgatherdps ymm8, dword ptr [rbp + ymm9*4], ymm10", "y_rbp0"),
        FormCase("vgatherdpd", "AVX2", 64, "vgatherdpd ymm0, [r8 + xmm9*8], ymm2", "vgatherdpd ymm0, qword ptr [r8 + xmm9*8], ymm2", "y_xidx"),
        FormCase("vgatherqps", "AVX2", 64, "vgatherqps xmm0, [rdi + ymm1*4 + 0x10], xmm2", "vgatherqps xmm0, dword ptr [rdi + ymm1*4 + 0x10], xmm2", "x_yidx"),
        FormCase("vgatherqpd", "AVX2", 64, "vgatherqpd ymm8, [rbp + ymm9*8], ymm10", "vgatherqpd ymm8, qword ptr [rbp + ymm9*8], ymm10", "y_rbp_hi"),
        FormCase("vgatherdps", "AVX2", 32, "vgatherdps ymm0, [eax + ymm1*4 + 0x10], ymm2", "vgatherdps ymm0, dword ptr [eax + ymm1*4 + 0x10], ymm2", "m32_y"),
    ])

    # 10. Control (ldmxcsr/stmxcsr/vldmxcsr/vstmxcsr), prefetches, vzeroupper, vzeroall, fences
    for mn, fam in [
        ("ldmxcsr", "SSE"), ("stmxcsr", "SSE"),
        ("vldmxcsr", "AVX"), ("vstmxcsr", "AVX"),
    ]:
        cases.append(FormCase(mn, fam, 64, f"{mn} [rdi + 4]", f"{mn} dword ptr [rdi + 4]", "m64"))
        cases.append(FormCase(mn, fam, 64, f"{mn} dword [r12 + 8]", f"{mn} dword ptr [r12 + 8]", "m64_szkw"))
        cases.append(FormCase(mn, fam, 32, f"{mn} [eax + 4]", f"{mn} dword ptr [eax + 4]", "m32"))
    for mn in ("prefetchnta", "prefetcht0", "prefetcht1", "prefetcht2", "prefetchw"):
        cases.append(FormCase(mn, "SSE", 64, f"{mn} [rdi + 0x40]", f"{mn} byte ptr [rdi + 0x40]", "m64"))
        cases.append(FormCase(mn, "SSE", 64, f"{mn} [r8 + r9*4 + 0x10]", f"{mn} byte ptr [r8 + r9*4 + 0x10]", "m64_sib"))
        cases.append(FormCase(mn, "SSE", 32, f"{mn} [eax + 0x40]", f"{mn} byte ptr [eax + 0x40]", "m32"))
    for mn, fam in [
        ("vzeroupper", "AVX"), ("vzeroall", "AVX"),
        ("lfence", "SSE2"), ("mfence", "SSE2"), ("sfence", "SSE"),
    ]:
        cases.append(FormCase(mn, fam, 64, mn, mn, "m64"))
        cases.append(FormCase(mn, fam, 32, mn, mn, "m32"))

    # 11. SSE4.2 crc32
    cases.extend([
        FormCase("crc32", "SSE4.2", 64, "crc32 eax, bl", "crc32 eax, bl", "r32_r8"),
        FormCase("crc32", "SSE4.2", 64, "crc32 eax, bx", "crc32 eax, bx", "r32_r16"),
        FormCase("crc32", "SSE4.2", 64, "crc32 eax, ebx", "crc32 eax, ebx", "r32_r32"),
        FormCase("crc32", "SSE4.2", 64, "crc32 rax, bl", "crc32 rax, bl", "r64_r8"),
        FormCase("crc32", "SSE4.2", 64, "crc32 rax, rbx", "crc32 rax, rbx", "r64_r64"),
        FormCase("crc32", "SSE4.2", 64, "crc32 r12d, byte [rdi + 1]", "crc32 r12d, byte ptr [rdi + 1]", "r32_m8"),
        FormCase("crc32", "SSE4.2", 64, "crc32 r12d, word [rdi + 2]", "crc32 r12d, word ptr [rdi + 2]", "r32_m16"),
        FormCase("crc32", "SSE4.2", 64, "crc32 r12d, dword [rdi + 4]", "crc32 r12d, dword ptr [rdi + 4]", "r32_m32"),
        FormCase("crc32", "SSE4.2", 64, "crc32 r12, byte [rdi + 1]", "crc32 r12, byte ptr [rdi + 1]", "r64_m8"),
        FormCase("crc32", "SSE4.2", 64, "crc32 r12, qword [rdi + 8]", "crc32 r12, qword ptr [rdi + 8]", "r64_m64"),
        FormCase("crc32", "SSE4.2", 32, "crc32 eax, ebx", "crc32 eax, ebx", "m32_r32_r32"),
    ])

    # 12. FXSAVE / XSAVE family
    for mn in ("fxsave", "fxrstor", "xsave", "xrstor", "xsaveopt", "xrstors", "xsavec", "xsaves"):
        cases.append(FormCase(mn, "XSAVE", 64, f"{mn} [rdi]", f"{mn} [rdi]", "m64"))
        cases.append(FormCase(mn, "XSAVE", 64, f"{mn} [r12 + 0x40]", f"{mn} [r12 + 0x40]", "m64_sib"))
        cases.append(FormCase(mn, "XSAVE", 32, f"{mn} [eax + 0x40]", f"{mn} [eax + 0x40]", "m32"))
        mn64 = mn + "64"
        cases.append(FormCase(mn64, "XSAVE", 64, f"{mn64} [rdi + 0x40]", f"{mn64} [rdi + 0x40]", "m64"))

    # 13. AVX-512 subset currently implemented (EVEX 512-bit moves + kmovw/kmovq)
    for mn in ("vmovdqu64", "vmovdqu32", "vmovdqa64", "vmovdqa32", "vmovups", "vmovaps"):
        cases.append(FormCase(mn, "AVX512", 64, f"{mn} zmm0, zmm1", f"{mn} zmm0, zmm1", "rr_lo"))
        cases.append(FormCase(mn, "AVX512", 64, f"{mn} zmm16, zmm31", f"{mn} zmm16, zmm31", "rr_hi"))
        cases.append(FormCase(mn, "AVX512", 64, f"{mn} zmm20, [rdi + 0x40]", f"{mn} zmm20, [rdi + 0x40]", "rm_disp8x64"))
        cases.append(FormCase(mn, "AVX512", 64, f"{mn} zmm20, [rdi + 0x10]", f"{mn} zmm20, [rdi + 0x10]", "rm_disp32"))
        cases.append(FormCase(mn, "AVX512", 64, f"{mn} [r12 + 0x80], zmm25", f"{mn} [r12 + 0x80], zmm25", "mr_disp8x64"))
    cases.extend([
        FormCase("kmovw", "AVX512", 64, "kmovw k1, k2", "kmovw k1, k2", "kk"),
        FormCase("kmovw", "AVX512", 64, "kmovw k1, eax", "kmovw k1, eax", "kr32"),
        FormCase("kmovw", "AVX512", 64, "kmovw eax, k1", "kmovw eax, k1", "r32k"),
        FormCase("kmovw", "AVX512", 64, "kmovw k1, [rdi]", "kmovw k1, word ptr [rdi]", "km"),
        FormCase("kmovw", "AVX512", 64, "kmovw [rdi], k1", "kmovw word ptr [rdi], k1", "mk"),
        FormCase("kmovq", "AVX512", 64, "kmovq k1, k2", "kmovq k1, k2", "kk"),
        FormCase("kmovq", "AVX512", 64, "kmovq k1, rax", "kmovq k1, rax", "kr64"),
        FormCase("kmovq", "AVX512", 64, "kmovq rax, k1", "kmovq rax, k1", "r64k"),
    ])

    return cases


def generate_negative_cases() -> List[NegCase]:
    return [
        # YMM with SSE-only mnemonics
        NegCase("addps", 64, "addps ymm0, ymm1", "ymm with SSE mnemonic"),
        NegCase("movaps", 64, "movaps ymm0, ymm1", "ymm with SSE mnemonic"),
        NegCase("paddd", 64, "paddd ymm0, ymm1", "ymm with SSE mnemonic"),
        NegCase("pshufd", 64, "pshufd ymm0, ymm1, 0", "ymm with SSE mnemonic"),
        NegCase("vaddss", 64, "vaddss ymm0, ymm1, ymm2", "ymm with scalar VEX"),
        NegCase("vfmadd231ss", 64, "vfmadd231ss ymm0, ymm1, ymm2", "ymm with scalar FMA3"),
        NegCase("vdppd", 64, "vdppd ymm0, ymm1, ymm2, 0x31", "ymm with 128-only vdppd"),
        # Mismatched vector sizes
        NegCase("vaddps", 64, "vaddps ymm0, xmm1, ymm2", "mismatched vector sizes"),
        NegCase("vaddps", 64, "vaddps ymm0, ymm1, xmm2", "mismatched vector sizes"),
        NegCase("vaddps", 64, "vaddps xmm0, ymm1, xmm2", "mismatched vector sizes"),
        NegCase("vmovaps", 64, "vmovaps ymm0, xmm1", "mismatched vector sizes"),
        NegCase("vfmadd231ps", 64, "vfmadd231ps ymm0, xmm1, ymm2", "mismatched FMA3 sizes"),
        # Memory where only register is legal / register where only memory is legal
        NegCase("movmskps", 64, "movmskps [rdi], xmm0", "mem dst on movmskps"),
        NegCase("movmskps", 64, "movmskps eax, [rdi]", "mem src on movmskps"),
        NegCase("pmovmskb", 64, "pmovmskb [rdi], xmm0", "mem dst on pmovmskb"),
        NegCase("pmovmskb", 64, "pmovmskb eax, [rdi]", "mem src on pmovmskb"),
        NegCase("movhlps", 64, "movhlps xmm0, [rdi]", "mem src on movhlps"),
        NegCase("movlhps", 64, "movlhps xmm0, [rdi]", "mem src on movlhps"),
        NegCase("movlps", 64, "movlps xmm0, xmm1", "reg src on movlps"),
        NegCase("movlpd", 64, "movlpd xmm0, xmm1", "reg src on movlpd"),
        NegCase("movhps", 64, "movhps xmm0, xmm1", "reg src on movhps"),
        NegCase("movhpd", 64, "movhpd xmm0, xmm1", "reg src on movhpd"),
        NegCase("movntps", 64, "movntps xmm0, [rdi]", "load form on store-only movntps"),
        NegCase("movntdqa", 64, "movntdqa xmm0, xmm1", "reg src on mem-only movntdqa"),
        NegCase("vmovss", 64, "vmovss xmm0, xmm1", "2-op reg-reg vmovss is illegal"),
        NegCase("vmovsd", 64, "vmovsd xmm0, xmm1", "2-op reg-reg vmovsd is illegal"),
        NegCase("ldmxcsr", 64, "ldmxcsr eax", "reg on ldmxcsr"),
        NegCase("prefetcht0", 64, "prefetcht0 eax", "reg on prefetcht0"),
        NegCase("prefetchw", 64, "prefetchw eax", "reg on prefetchw"),
        NegCase("vbroadcastf128", 64, "vbroadcastf128 ymm0, xmm1", "reg src on vbroadcastf128"),
        # Wrong memory size keyword
        NegCase("addps", 64, "addps xmm0, byte [rdi]", "byte size on addps"),
        NegCase("addps", 64, "addps xmm0, dword [rdi]", "dword size on addps"),
        NegCase("vaddps", 64, "vaddps ymm0, ymm1, xmmword [rdi]", "xmmword size on 256-bit vaddps"),
        NegCase("addss", 64, "addss xmm0, qword [rdi]", "qword size on scalar ss"),
        NegCase("addsd", 64, "addsd xmm0, dword [rdi]", "dword size on scalar sd"),
        NegCase("movd", 64, "movd xmm0, qword [rdi]", "qword size on movd"),
        NegCase("movq", 64, "movq xmm0, dword [rdi]", "dword size on movq"),
        NegCase("ldmxcsr", 64, "ldmxcsr qword [rdi]", "qword size on ldmxcsr"),
        # Wrong GPR width on movd/movq/pextr/pinsr/cvt
        NegCase("movd", 64, "movd xmm0, rax", "r64 on movd"),
        NegCase("movq", 64, "movq xmm0, eax", "r32 on movq"),
        NegCase("pextrb", 64, "pextrb al, xmm0, 0", "r8 on pextrb"),
        NegCase("pextrb", 64, "pextrb ax, xmm0, 0", "r16 on pextrb"),
        NegCase("pextrd", 64, "pextrd rax, xmm0, 0", "r64 on pextrd"),
        NegCase("pextrq", 64, "pextrq eax, xmm0, 0", "r32 on pextrq"),
        NegCase("pinsrb", 64, "pinsrb xmm0, al, 0", "r8 on pinsrb"),
        NegCase("pinsrd", 64, "pinsrd xmm0, rax, 0", "r64 on pinsrd"),
        NegCase("pinsrq", 64, "pinsrq xmm0, eax, 0", "r32 on pinsrq"),
        NegCase("cvtsi2sd", 64, "cvtsi2sd xmm0, ax", "r16 on cvtsi2sd"),
        NegCase("cvtsd2si", 64, "cvtsd2si ax, xmm0", "r16 on cvtsd2si"),
        # Out-of-range imm8
        NegCase("pshufd", 64, "pshufd xmm0, xmm1, 256", "imm8 > 255"),
        NegCase("pshufd", 64, "pshufd xmm0, xmm1, -129", "imm8 < -128"),
        NegCase("shufps", 64, "shufps xmm0, xmm1, 300", "imm8 > 255"),
        NegCase("pextrb", 64, "pextrb eax, xmm0, 256", "imm8 > 255"),
        NegCase("vpermq", 64, "vpermq ymm0, ymm1, 256", "imm8 > 255"),
        # VSIB gather architectural restrictions
        NegCase("vgatherdps", 64, "vgatherdps xmm0, [rdi + rax*4], xmm2", "non-vector index in VSIB"),
        NegCase("vgatherdps", 64, "vgatherdps xmm0, [rdi], xmm2", "missing vector index in VSIB"),
        NegCase("vgatherdps", 64, "vgatherdps xmm0, [rdi + xmm0*4], xmm2", "dst==index overlap in gather"),
        NegCase("vgatherdps", 64, "vgatherdps xmm0, [rdi + xmm1*4], xmm0", "dst==mask overlap in gather"),
        NegCase("vgatherdps", 64, "vgatherdps xmm0, [rdi + xmm1*4], xmm1", "index==mask overlap in gather"),
        NegCase("vgatherdpd", 64, "vgatherdpd ymm0, [rdi + ymm1*8], ymm2", "ymm index on vgatherdpd (needs xmm)"),
        NegCase("vgatherqps", 64, "vgatherqps ymm0, [rdi + ymm1*4], ymm2", "ymm dst on vgatherqps (needs xmm)"),
        # 64-bit forms / extended regs in 32-bit mode
        NegCase("addps", 32, "addps xmm8, xmm0", "xmm8 in 32-bit mode"),
        NegCase("vaddps", 32, "vaddps ymm0, ymm8, ymm1", "ymm8 in 32-bit mode"),
        NegCase("cvtsi2sd", 32, "cvtsi2sd xmm0, rax", "r64 in 32-bit mode"),
        NegCase("movq", 32, "movq xmm0, rax", "r64 in 32-bit mode"),
        NegCase("pextrq", 32, "pextrq rax, xmm0, 0", "pextrq in 32-bit mode"),
        NegCase("fxsave64", 32, "fxsave64 [eax]", "fxsave64 in 32-bit mode"),
        # xmm16+ without AVX-512
        NegCase("addps", 64, "addps xmm16, xmm0", "xmm16 without AVX-512"),
        # vbroadcastsd to xmm (illegal)
        NegCase("vbroadcastsd", 64, "vbroadcastsd xmm0, [rdi]", "vbroadcastsd to xmm"),
        # Legacy-only SHA with VEX prefix / VEX-only AVX2 without v-prefix
        NegCase("vsha256msg1", 64, "vsha256msg1 xmm0, xmm1", "VEX on SHA-NI"),
        NegCase("psllvd", 64, "psllvd xmm0, xmm1", "non-VEX on AVX2-only vpsllvd"),
        NegCase("pblendd", 64, "pblendd xmm0, xmm1, 1", "non-VEX on AVX2-only vpblendd"),
        # x87 invalid forms
        NegCase("fld", 64, "fld [rdi]", "ambiguous size on x87 fld"),
        NegCase("fld", 64, "fld word [rdi]", "word size illegal on x87 fld"),
        NegCase("fst", 64, "fst tword [rdi]", "tword illegal on x87 fst (only fstp)"),
        NegCase("fadd", 64, "fadd st(1), st(2)", "neither operand st(0) on x87 fadd"),
        NegCase("faddp", 64, "faddp st(0), st(2)", "wrong operand order on x87 faddp"),
        NegCase("fnstsw", 64, "fnstsw bx", "only ax allowed on fnstsw reg"),
        NegCase("fcmovb", 64, "fcmovb st(2), st(0)", "dst must be st(0) on fcmovb"),
        # MMX invalid forms
        NegCase("pslldq", 64, "pslldq mm0, 1", "pslldq has no MMX form"),
        NegCase("vaddps", 64, "vaddps mm0, mm1, mm2", "MMX with VEX"),
        NegCase("pshufw", 64, "pshufw xmm0, xmm1, 1", "xmm on MMX-only pshufw"),
        NegCase("movq2dq", 64, "movq2dq mm0, xmm1", "wrong reg order on movq2dq"),
        NegCase("movdq2q", 64, "movdq2q xmm0, mm1", "wrong reg order on movdq2q"),
        # Variable blends / F16C invalid forms
        NegCase("blendvps", 64, "blendvps xmm1, xmm2, xmm3", "legacy blendvps 3rd op must be xmm0"),
        NegCase("vblendvps", 64, "vblendvps ymm0, ymm1, ymm2, xmm3", "mismatched mask size on vblendvps"),
        NegCase("vblendvps", 32, "vblendvps xmm0, xmm1, xmm2, xmm8", "xmm8 mask in 32-bit mode"),
        NegCase("cvtph2ps", 64, "cvtph2ps xmm0, xmm1", "non-VEX on F16C vcvtph2ps"),
        # Invalid EVEX / AVX-512 subset forms
        NegCase("vmovups", 64, "vmovups zmm0, dword [rdi]", "dword size on 512-bit zmm load"),
        NegCase("vmovdqu64", 64, "vmovdqu64 xmmword [rdi], zmm0", "xmmword size on 512-bit zmm store"),
        NegCase("vmovups", 32, "vmovups zmm0, zmm1", "EVEX zmm in 32-bit mode"),
        NegCase("kmovw", 64, "kmovw k1, rax", "r64 on kmovw"),
        NegCase("kmovq", 32, "kmovq k1, rax", "kmovq in 32-bit mode"),
    ]


# ---------------------------------------------------------------------------
# Oracle & Sapphire Runners
# ---------------------------------------------------------------------------

def run_llvm_mc_encode(bits: int, insns: List[str]) -> Dict[int, Optional[bytes]]:
    triple = {64: "x86_64", 32: "i386", 16: "i386-unknown-unknown-code16"}[bits]
    src = "\n".join(insns) + "\n"
    p = subprocess.run(
        ["llvm-mc", f"-triple={triple}", "-x86-asm-syntax=intel",
         "-output-asm-variant=1", "--show-encoding"],
        input=src, text=True, capture_output=True,
    )
    res: Dict[int, Optional[bytes]] = {}
    if p.returncode != 0:
        for i, line in enumerate(insns):
            p1 = subprocess.run(
                ["llvm-mc", f"-triple={triple}", "-x86-asm-syntax=intel",
                 "-output-asm-variant=1", "--show-encoding"],
                input=line + "\n", text=True, capture_output=True,
            )
            m = re.search(r"encoding:\s*\[([^\]]+)\]", p1.stdout)
            res[i] = bytes(int(x.strip(), 16) for x in m.group(1).split(",")) if (p1.returncode == 0 and m) else None
        return res
    idx = 0
    for line in p.stdout.splitlines():
        m = re.search(r"encoding:\s*\[([^\]]+)\]", line)
        if m:
            res[idx] = bytes(int(x.strip(), 16) for x in m.group(1).split(","))
            idx += 1
    assert idx == len(insns), f"llvm-mc count mismatch: got {idx}, expected {len(insns)}"
    return res


def run_gas_encode(bits: int, insns: List[str]) -> Dict[int, Optional[bytes]]:
    hdr = {64: ".intel_syntax noprefix\n.text\n",
           32: ".intel_syntax noprefix\n.code32\n.text\n",
           16: ".intel_syntax noprefix\n.code16\n.text\n"}[bits]
    as_flag = "--64" if bits == 64 else "--32"
    od_m = {64: "i386:x86-64", 32: "i386", 16: "i8086"}[bits]
    with tempfile.TemporaryDirectory(dir="/tmp/opencode" if os.path.isdir("/tmp/opencode") else None) as d:
        s = os.path.join(d, "t.s")
        o = os.path.join(d, "t.o")
        body = "".join(f"L{i}:\n\t{ins}\n" for i, ins in enumerate(insns))
        with open(s, "w") as f:
            f.write(hdr + body)
        p = subprocess.run(["as", as_flag, s, "-o", o], text=True, capture_output=True)
        if p.returncode != 0:
            return {i: None for i in range(len(insns))}
        p2 = subprocess.run(["objdump", "-d", "-m", od_m, "-M", "intel", "--insn-width=16", o],
                            text=True, capture_output=True)
        res: Dict[int, Optional[bytes]] = {}
        cur: Optional[int] = None
        buf = bytearray()
        for line in p2.stdout.splitlines():
            ml = re.match(r"^[0-9a-fA-F]+\s+<L(\d+)>:", line)
            if ml:
                if cur is not None:
                    res[cur] = bytes(buf)
                cur = int(ml.group(1))
                buf = bytearray()
                continue
            mi = re.match(r"^\s*[0-9a-fA-F]+:\s+((?:[0-9a-fA-F]{2}\s+)+)", line)
            if mi and cur is not None:
                buf.extend(bytes.fromhex(mi.group(1)))
        if cur is not None:
            res[cur] = bytes(buf)
        return res


def _sapphire_assemble_batch(bits: int, insns: List[str], tmpdir: str) -> Tuple[bool, Dict[int, bytes], str]:
    asm = os.path.join(tmpdir, "batch.asm")
    out = os.path.join(tmpdir, "batch.bin")
    lst = os.path.join(tmpdir, "batch.lst")
    with open(asm, "w") as f:
        f.write(f"bits {bits}\n")
        for ins in insns:
            f.write(ins + "\n")
    p = subprocess.run(
        [SAPPHIRE, "build", "--target", "x86", "--list", lst, asm, "-o", out],
        text=True, capture_output=True,
    )
    if p.returncode != 0:
        return False, {}, p.stderr.strip()
    raw = open(out, "rb").read()
    entries: List[Tuple[int, int]] = []  # (offset, idx)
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
    return True, res, ""


def run_sapphire_encode_bisect(bits: int, insns: List[str]) -> Tuple[Dict[int, bytes], Dict[int, str]]:
    ok_map: Dict[int, bytes] = {}
    err_map: Dict[int, str] = {}
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    with tempfile.TemporaryDirectory(dir=base_dir) as tmpdir:
        def solve(indices: List[int]) -> None:
            if not indices:
                return
            sub = [insns[i] for i in indices]
            ok, bmap, err = _sapphire_assemble_batch(bits, sub, tmpdir)
            if ok:
                for local_i, global_i in enumerate(indices):
                    if local_i in bmap:
                        ok_map[global_i] = bmap[local_i]
                    else:
                        err_map[global_i] = "missing from listing"
                return
            if len(indices) == 1:
                err_map[indices[0]] = err.splitlines()[0] if err else "assemble failed"
                return
            mid = len(indices) // 2
            solve(indices[:mid])
            solve(indices[mid:])

        solve(list(range(len(insns))))
    return ok_map, err_map


def run_sapphire_dis_and_rt(bits: int, chunks: List[Tuple[int, bytes]]) -> Tuple[Dict[int, str], Dict[int, bytes], Dict[int, str]]:
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    dis_map: Dict[int, str] = {}
    rt_bytes: Dict[int, bytes] = {}
    rt_errs: Dict[int, str] = {}
    if not chunks:
        return dis_map, rt_bytes, rt_errs

    offsets: Dict[int, int] = {}
    blob = bytearray()
    for idx, b in chunks:
        offsets[len(blob)] = idx
        blob.extend(b)

    with tempfile.TemporaryDirectory(dir=base_dir) as tmpdir:
        binf = os.path.join(tmpdir, "oracle.bin")
        with open(binf, "wb") as f:
            f.write(blob)
        p = subprocess.run(
            [SAPPHIRE, "disasm", "--target", "x86", "--bits", str(bits), binf],
            text=True, capture_output=True,
        )
        for line in p.stdout.splitlines():
            m = re.match(r"^([0-9a-fA-F]+):\s+(.*)$", line)
            if m:
                off = int(m.group(1), 16)
                if off in offsets:
                    dis_map[offsets[off]] = m.group(2).strip()

    rt_indices: List[int] = []
    rt_insns: List[str] = []
    for idx, _ in chunks:
        d = dis_map.get(idx, "")
        if not d or d.startswith("byte ") or d.startswith("db "):
            rt_errs[idx] = f"disasm failed/db: {d!r}"
        else:
            rt_indices.append(idx)
            rt_insns.append(d)

    if rt_insns:
        ok_m, err_m = run_sapphire_encode_bisect(bits, rt_insns)
        for local_i, global_i in enumerate(rt_indices):
            if local_i in ok_m:
                rt_bytes[global_i] = ok_m[local_i]
            elif local_i in err_m:
                rt_errs[global_i] = f"rt asm err: {err_m[local_i]} (from `{rt_insns[local_i]}`)"

    return dis_map, rt_bytes, rt_errs


def test_riprel_cases() -> Tuple[int, List[str]]:
    """Test RIP-relative addressing with Sapphire's `[rel target]` syntax vs GNU as."""
    insns = [
        "movdqu xmm2, [rel tgt]",
        "addps xmm2, [rel tgt]",
        "vaddps ymm2, ymm3, [rel tgt]",
        "paddd xmm2, [rel tgt]",
        "vpaddd ymm2, ymm3, [rel tgt]",
        "vfmadd231ps ymm0, ymm1, [rel tgt]",
    ]
    gas_insns = [s.replace("[rel tgt]", "[rip + tgt]") for s in insns]
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    with tempfile.TemporaryDirectory(dir=base_dir) as d:
        k_asm = os.path.join(d, "riprel_test.asm")
        k_bin = os.path.join(d, "riprel_test.bin")
        k_dis = os.path.join(d, "riprel_dis.asm")
        k_rt = os.path.join(d, "riprel_rt.bin")
        with open(k_asm, "w") as f:
            f.write("bits 64\n" + "\n".join(insns) + "\ntgt:\n\tnop\n")
        p = subprocess.run([SAPPHIRE, "build", "--target", "x86", k_asm, "-o", k_bin], text=True, capture_output=True)
        if p.returncode != 0:
            return 0, [f"RIP-rel sapphire assemble failed: {p.stderr.strip()}"]
        g_s = os.path.join(d, "rip.s")
        g_o = os.path.join(d, "rip.o")
        g_bin = os.path.join(d, "rip_gas.bin")
        with open(g_s, "w") as f:
            f.write(".intel_syntax noprefix\n.text\n" + "\n".join(gas_insns) + "\ntgt:\n\tnop\n")
        p2 = subprocess.run(["as", "--64", g_s, "-o", g_o], text=True, capture_output=True)
        if p2.returncode != 0:
            return 0, [f"RIP-rel gas failed: {p2.stderr.strip()}"]
        subprocess.run(["objcopy", "-O", "binary", "-j", ".text", g_o, g_bin], check=True)
        kb = open(k_bin, "rb").read()
        gb = open(g_bin, "rb").read()
        errs: List[str] = []
        if kb != gb:
            errs.append(f"RIP-rel encoding mismatch: ky={kb.hex(' ')} vs gas={gb.hex(' ')}")
        subprocess.run([SAPPHIRE, "disasm", "--target", "x86", "--bits", "64", "--format", "asm", k_bin, "-o", k_dis], check=True)
        p3 = subprocess.run([SAPPHIRE, "build", "--target", "x86", k_dis, "-o", k_rt], text=True, capture_output=True)
        if p3.returncode != 0 or open(k_rt, "rb").read() != kb:
            errs.append(f"RIP-rel round-trip mismatch: {p3.stderr.strip()}")
        return (len(insns) if not errs else 0), errs


def test_x87_wait_prefixed() -> Tuple[int, List[str]]:
    """Test wait-prefixed x87 instructions (finit/fclex/fstcw/fstsw/fstenv/fsave/fwait) in 16/32/64-bit."""
    errs: List[str] = []
    total = 0
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    for bits, mem_ky, mem_gas, as_hdr, as_flag in [
        (64, "[rdi + 0x10]", "[rdi + 0x10]", ".intel_syntax noprefix\n.text\n", "--64"),
        (32, "[eax + 0x10]", "[eax + 0x10]", ".intel_syntax noprefix\n.code32\n.text\n", "--32"),
        (16, "[bx + si + 0x10]", "[bx + si + 0x10]", ".intel_syntax noprefix\n.code16\n.text\n", "--32"),
    ]:
        ky_insns = [
            "fwait", "finit", "fclex",
            f"fstcw word {mem_ky}", f"fstsw word {mem_ky}", "fstsw ax",
            f"fstenv {mem_ky}", f"fsave {mem_ky}",
        ]
        gas_insns = [
            "fwait", "finit", "fclex",
            f"fstcw word ptr {mem_gas}", f"fstsw word ptr {mem_gas}", "fstsw ax",
            f"fstenv {mem_gas}", f"fsave {mem_gas}",
        ]
        with tempfile.TemporaryDirectory(dir=base_dir) as d:
            k_asm = os.path.join(d, "x87w.asm")
            k_bin = os.path.join(d, "x87w.bin")
            k_dis = os.path.join(d, "x87w_dis.asm")
            k_rt = os.path.join(d, "x87w_rt.bin")
            with open(k_asm, "w") as f:
                f.write(f"bits {bits}\n" + "\n".join(ky_insns) + "\n")
            p = subprocess.run([SAPPHIRE, "build", "--target", "x86", k_asm, "-o", k_bin], text=True, capture_output=True)
            if p.returncode != 0:
                errs.append(f"[bits={bits}] x87 wait-prefixed sapphire build failed: {p.stderr.strip()}")
                continue
            g_s = os.path.join(d, "x87w.s")
            g_o = os.path.join(d, "x87w.o")
            g_bin = os.path.join(d, "x87w_gas.bin")
            with open(g_s, "w") as f:
                f.write(as_hdr + "\n".join(gas_insns) + "\n")
            p2 = subprocess.run(["as", as_flag, g_s, "-o", g_o], text=True, capture_output=True)
            if p2.returncode != 0:
                errs.append(f"[bits={bits}] x87 wait-prefixed gas failed: {p2.stderr.strip()}")
                continue
            subprocess.run(["objcopy", "-O", "binary", "-j", ".text", g_o, g_bin], check=True)
            kb = open(k_bin, "rb").read()
            gb = open(g_bin, "rb").read()
            if kb != gb:
                errs.append(f"[bits={bits}] x87 wait-prefixed mismatch: ky={kb.hex(' ')} vs gas={gb.hex(' ')}")
                continue
            subprocess.run([SAPPHIRE, "disasm", "--target", "x86", "--bits", str(bits), "--format", "asm", k_bin, "-o", k_dis], check=True)
            p3 = subprocess.run([SAPPHIRE, "build", "--target", "x86", k_dis, "-o", k_rt], text=True, capture_output=True)
            if p3.returncode != 0 or open(k_rt, "rb").read() != kb:
                errs.append(f"[bits={bits}] x87 wait-prefixed round-trip mismatch: {p3.stderr.strip()}")
                continue
            total += len(ky_insns)
    return total, errs


def check_negative_cases(negs: List[NegCase]) -> Tuple[int, List[Tuple[NegCase, str]]]:
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    passed = 0
    failures: List[Tuple[NegCase, str]] = []

    def test_one(nc: NegCase) -> Tuple[NegCase, bool, str]:
        with tempfile.TemporaryDirectory(dir=base_dir) as d:
            asm = os.path.join(d, "neg.asm")
            out = os.path.join(d, "neg.bin")
            with open(asm, "w") as f:
                f.write(f"bits {nc.bits}\n{nc.ky_asm}\n")
            p = subprocess.run([SAPPHIRE, "build", "--target", "x86", asm, "-o", out],
                               text=True, capture_output=True)
            if p.returncode != 0:
                return nc, True, ""
            b = open(out, "rb").read() if os.path.exists(out) else b""
            return nc, False, f"silently encoded as {b.hex(' ')}"

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        for nc, ok, msg in ex.map(test_one, negs):
            if ok:
                passed += 1
            else:
                failures.append((nc, msg))
    return passed, failures


def main() -> int:
    ap = argparse.ArgumentParser(description="Sapphire x86 FP/SIMD ISA audit")
    ap.add_argument("--full", action="store_true", help="Exhaustive addressing-mode matrix")
    ap.add_argument("--verbose", "-v", action="store_true", help="Print all failures")
    ap.add_argument("--max-show", type=int, default=60, help="Max failures to print")
    ap.add_argument("--no-accept", action="store_true", help="Skip differential operand acceptance phase")
    ap.add_argument("--accept-only", action="store_true", help="Run differential operand acceptance phase only")
    args = ap.parse_args()

    cases = generate_positive_cases(full=args.full)
    negs = generate_negative_cases()

    enc_pass = enc_fail = dis_pass = dis_fail = txt_pass = txt_fail = rt_pass = rt_fail = oracle_disagree = 0
    enc_failures: List[str] = []
    dis_failures: List[str] = []
    txt_failures: List[str] = []
    rt_failures: List[str] = []
    oracle_diffs: List[str] = []
    rip_pass = x87w_pass = neg_pass = neg_fail = 0
    neg_failures: List[Tuple[NegCase, str]] = []
    sweep_counts: Dict[str, int] = {
        "probes": 0, "matched": 0, "oracle_invalid": 0, "gp_lane1": 0,
        "deferred": 0, "redundant_pfx": 0, "mismatch": 0, "missing": 0,
    }
    sweep_failures: List[str] = []
    sweep_fail = 0

    if not args.accept_only:
        by_bits: Dict[int, List[Tuple[int, FormCase]]] = {16: [], 32: [], 64: []}
        for i, c in enumerate(cases):
            by_bits[c.bits].append((i, c))

        for bits in (64, 32, 16):
            group = by_bits[bits]
            if not group:
                continue
            ky_insns = [c.ky_asm for _, c in group]
            or_insns = [c.oracle_asm for _, c in group]

            llvm_bytes = run_llvm_mc_encode(bits, or_insns)
            gas_bytes = run_gas_encode(bits, or_insns)
            ky_bytes, ky_errs = run_sapphire_encode_bisect(bits, ky_insns)

            dis_chunks: List[Tuple[int, bytes]] = []
            for local_i, (_, c) in enumerate(group):
                lb = llvm_bytes.get(local_i)
                gb = gas_bytes.get(local_i)
                if lb is None:
                    enc_fail += 1
                    enc_failures.append(f"[bits={bits}] ORACLE(llvm-mc) rejected `{c.oracle_asm}`")
                    continue
                if gb is not None and gb != lb:
                    oracle_disagree += 1
                    oracle_diffs.append(
                        f"[bits={bits}] {c.mnemonic} ({c.tag}): `{c.oracle_asm}` llvm={lb.hex(' ')} gas={gb.hex(' ')}"
                    )
                dis_chunks.append((local_i, lb))

                kb = ky_bytes.get(local_i)
                if kb is None:
                    enc_fail += 1
                    enc_failures.append(
                        f"[bits={bits}] ENC-ERR {c.mnemonic} ({c.tag}): `{c.ky_asm}` -> {ky_errs.get(local_i, '?')} (oracle={lb.hex(' ')})"
                    )
                elif kb != lb:
                    enc_fail += 1
                    enc_failures.append(
                        f"[bits={bits}] ENC-DIFF {c.mnemonic} ({c.tag}): `{c.ky_asm}` ky={kb.hex(' ')} vs llvm={lb.hex(' ')}"
                    )
                else:
                    enc_pass += 1

            dis_map, rt_bytes, rt_errs = run_sapphire_dis_and_rt(bits, dis_chunks)
            oracle_dis_list = run_llvm_mc_disasm_batch(bits, [b for _, b in dis_chunks])
            for chunk_k, (local_i, lb) in enumerate(dis_chunks):
                _, c = group[local_i]
                d = dis_map.get(local_i, "")
                od = oracle_dis_list[chunk_k] or ""
                if not d or d.startswith("byte ") or d.startswith("db "):
                    dis_fail += 1
                    dis_failures.append(
                        f"[bits={bits}] DIS-FAIL {c.mnemonic} ({c.tag}): bytes={lb.hex(' ')} (for `{c.ky_asm}`) -> `{d}`"
                    )
                else:
                    dis_pass += 1
                    nd = normalize_disasm(d, bits=bits)
                    nod = normalize_disasm(od, bits=bits)
                    if nd != nod:
                        txt_fail += 1
                        txt_failures.append(
                            f"[bits={bits}] TXT-DIFF {c.mnemonic} ({c.tag}): ky=`{d}` (norm=`{nd}`) vs oracle=`{od}` (norm=`{nod}`)"
                        )
                    else:
                        txt_pass += 1
                rb = rt_bytes.get(local_i)
                if rb is None:
                    rt_fail += 1
                    rt_failures.append(
                        f"[bits={bits}] RT-ERR {c.mnemonic} ({c.tag}): `{c.ky_asm}` dis=`{d}` -> {rt_errs.get(local_i, '?')}"
                    )
                elif rb != lb:
                    rt_fail += 1
                    rt_failures.append(
                        f"[bits={bits}] RT-DIFF {c.mnemonic} ({c.tag}): `{c.ky_asm}` dis=`{d}` rt={rb.hex(' ')} vs oracle={lb.hex(' ')}"
                    )
                else:
                    rt_pass += 1

        rip_pass, rip_errs = test_riprel_cases()
        if rip_errs:
            enc_fail += len(rip_errs)
            enc_failures.extend(rip_errs)
        else:
            enc_pass += rip_pass
            dis_pass += rip_pass
            txt_pass += rip_pass
            rt_pass += rip_pass

        x87w_pass, x87w_errs = test_x87_wait_prefixed()
        if x87w_errs:
            enc_fail += len(x87w_errs)
            enc_failures.extend(x87w_errs)
        else:
            enc_pass += x87w_pass
            dis_pass += x87w_pass
            txt_pass += x87w_pass
            rt_pass += x87w_pass

        neg_pass, neg_failures = check_negative_cases(negs)
        neg_fail = len(neg_failures)

        sweep_counts, sweep_failures = run_decode_sweep(full=args.full)
        sweep_fail = sweep_counts["mismatch"] + sweep_counts["missing"]

    accept_stats: Optional[AcceptStats] = None
    accept_failures: List[str] = []
    accept_fail = 0
    if not args.no_accept:
        acc_forms = [BaseForm(c.family, c.mnemonic, c.bits, c.ky_asm, c.oracle_asm) for c in cases]
        accept_stats, acc_fails = run_differential_acceptance(
            acc_forms, suite="simd", full=args.full, adjudicator=default_adjudicator
        )
        accept_fail = len(acc_fails)
        accept_failures = [
            f"[bits={af.bits}] {af.kind.upper()} {af.pclass} {af.mnemonic}: `{af.ky_asm}` -> {af.detail}"
            for af in acc_fails
        ]

    total_pos = 0 if args.accept_only else (len(cases) + rip_pass + x87w_pass)
    print(f"=== Sapphire x86 FP/SIMD ISA Audit ({'FULL' if args.full else 'DEFAULT'}) ===")
    if not args.accept_only:
        print(f"Positive forms tested : {total_pos}")
        print(f"  Encoding parity     : {enc_pass} pass, {enc_fail} fail")
        print(f"  Disassembly decode  : {dis_pass} pass, {dis_fail} fail")
        print(f"  Disasm text parity  : {txt_pass} pass, {txt_fail} fail")
        print(f"  Round-trip parity   : {rt_pass} pass, {rt_fail} fail")
        print(f"  Oracle disagreements: {oracle_disagree}")
        print(f"Negative forms tested : {len(negs)}")
        print(f"  Rejected correctly  : {neg_pass} pass, {neg_fail} fail")
        print(f"Decode sweep probes   : {sweep_counts['probes']}")
        print(f"  Matched oracle      : {sweep_counts['matched']}")
        print(f"  Oracle-invalid      : {sweep_counts['oracle_invalid']}")
        print(f"  GP (lane 1)         : {sweep_counts['gp_lane1']}")
        print(f"  Deferred extensions : {sweep_counts['deferred']}")
        print(f"  Redundant legacy pfx: {sweep_counts['redundant_pfx']}")
        print(f"  Mismatch/Overdecode : {sweep_counts['mismatch']}")
        print(f"  MISSING (in scope)  : {sweep_counts['missing']}")
    if accept_stats is not None:
        print(f"Diff acceptance cases : {accept_stats.total}")
        print(f"  Accepted both       : {accept_stats.accepted_both}")
        print(f"  Rejected both       : {accept_stats.rejected_both}")
        print(f"  Adjudicated         : {accept_stats.adjudicated}")
        print(f"  Failed              : {accept_stats.failed}")
        for pcls, d in sorted(accept_stats.per_class.items()):
            print(
                f"    {pcls:18s}: total={d['total']:6d}, "
                f"acc={d['accepted_both']:5d}, rej={d['rejected_both']:6d}, "
                f"adj={d['adjudicated']:4d}, fail={d['failed']}"
            )
        if accept_stats.by_tag:
            tags_str = ", ".join(f"{t}={c}" for t, c in sorted(accept_stats.by_tag.items(), key=lambda kv: (-kv[1], kv[0])))
            print(f"  Adjudication tags   : {tags_str}")

    limit = None if args.verbose else args.max_show
    def show(title: str, items: List[str]) -> None:
        if not items:
            return
        print(f"\n--- {title} ({len(items)}) ---")
        for s in (items if limit is None else items[:limit]):
            print("  " + s)
        if limit is not None and len(items) > limit:
            print(f"  ... ({len(items) - limit} more; use --verbose to see all)")

    show("Oracle Disagreements", oracle_diffs)
    show("Encoding Failures", enc_failures)
    show("Disassembly Failures", dis_failures)
    show("Disassembly Text Parity Failures", txt_failures)
    show("Round-Trip Failures", rt_failures)
    show("Negative Rejection Failures", [
        f"[bits={nc.bits}] NEG-ACCEPTED {nc.mnemonic} ({nc.reason}): `{nc.ky_asm}` -> {msg}"
        for nc, msg in neg_failures
    ])
    show("Decode Sweep Failures", sweep_failures)
    show("Differential Acceptance Failures", accept_failures)

    total_fail = enc_fail + dis_fail + txt_fail + rt_fail + neg_fail + sweep_fail + accept_fail
    return 0 if total_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
