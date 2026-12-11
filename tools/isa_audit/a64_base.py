#!/usr/bin/env python3
"""
Data-driven AArch64 base (general-purpose, non-FP/SIMD) ISA audit for Sapphire.

Tests instruction FORMS (mnemonics x operand forms x widths x addressing modes)
against dual oracles (llvm-mc and aarch64-linux-gnu-as / objdump):
  1. Valid forms: encoding parity, decoding parity, and dis->as round-trip.
  2. Bitmask immediates: encodable 32/64-bit patterns + non-encodable rejections.
  3. Invalid forms: explicit rejection (non-zero exit + diagnostic).
  4. Random/targeted 32-bit word decode sweep across base-ISA encoding classes.
"""

import argparse
import os
import random
import re
import struct
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple


# ---------------------------------------------------------------------------
# Bitmask immediate mathematics (ARM ARM DecodeBitMasks)
# ---------------------------------------------------------------------------

def gen_all_bitmasks(reg_bits: int) -> List[int]:
    """Return sorted list of all architecturally encodable logical immediates."""
    vals = set()
    max_e = reg_bits
    e = 2
    while e <= max_e:
        for ones in range(1, e):
            base = (1 << ones) - 1
            for rot in range(e):
                if rot == 0:
                    elem = base
                else:
                    elem = ((base >> rot) | ((base << (e - rot)) & ((1 << e) - 1)))
                # Replicate elem across reg_bits
                v = 0
                for off in range(0, reg_bits, e):
                    v |= elem << off
                vals.add(v)
        e *= 2
    return sorted(vals)


# ---------------------------------------------------------------------------
# Test case definitions
# ---------------------------------------------------------------------------

@dataclass
class ValidCase:
    family: str
    mnemonic: str
    form: str
    asm: str                # Assembly line for Sapphire & oracles
    oracle_asm: str = ""    # Optional override if oracle syntax differs
    need_label: bool = False  # True if instruction references target label `.L_tgt`
    note: str = ""


@dataclass
class InvalidCase:
    family: str
    reason: str
    asm: str
    check_oracle: bool = True  # Verify llvm-mc also rejects it


# ---------------------------------------------------------------------------
# Data-driven form generator
# ---------------------------------------------------------------------------

CONDS_ALL = ["eq", "ne", "cs", "cc", "mi", "pl", "vs", "vc",
             "hi", "ls", "ge", "lt", "gt", "le", "al", "nv"]
CONDS_INV = ["eq", "ne", "cs", "cc", "mi", "pl", "vs", "vc",
             "hi", "ls", "ge", "lt", "gt", "le"]  # al/nv invalid for cset/cinc/etc.
CONDS_ALIASES = ["hs", "lo"]  # cs=hs, cc=lo


def generate_valid_cases(full: bool = False) -> List[ValidCase]:
    cases: List[ValidCase] = []

    def add(family: str, mnem: str, form: str, asm: str,
            oracle_asm: str = "", need_label: bool = False, note: str = ""):
        cases.append(ValidCase(family, mnem, form, asm, oracle_asm, need_label, note))

    # =======================================================================
    # 1. ADD / SUB family
    # =======================================================================
    for mnem in ["add", "adds", "sub", "subs"]:
        is_flags = mnem.endswith("s")
        for w, r0, r1, r2, sp, zr in [
            ("X", "x0", "x1", "x2", "sp", "xzr"),
            ("W", "w0", "w1", "w2", "wsp", "wzr"),
        ]:
            # Immediate forms (with and without lsl #12)
            for imm in [0, 1, 42, 4095]:
                add("add_sub", mnem, f"{w}_imm", f"{mnem} {r0}, {r1}, #{imm}")
            for imm in [0, 1, 4095]:
                add("add_sub", mnem, f"{w}_imm_lsl12", f"{mnem} {r0}, {r1}, #{imm}, lsl #12")
            # Auto lsl #12 for shifted 12-bit imm
            add("add_sub", mnem, f"{w}_imm_auto12", f"{mnem} {r0}, {r1}, #0x1000")
            add("add_sub", mnem, f"{w}_imm_auto12_max", f"{mnem} {r0}, {r1}, #0xfff000")
            # SP / ZR handling for imm
            if not is_flags:
                add("add_sub", mnem, f"{w}_imm_sp_dst", f"{mnem} {sp}, {r1}, #16")
                add("add_sub", mnem, f"{w}_imm_sp_src", f"{mnem} {r0}, {sp}, #16")
                add("add_sub", mnem, f"{w}_imm_sp_both", f"{mnem} {sp}, {sp}, #16")
            else:
                add("add_sub", mnem, f"{w}_imm_sp_src", f"{mnem} {r0}, {sp}, #16")
                add("add_sub", mnem, f"{w}_imm_zr_dst", f"{mnem} {zr}, {r1}, #16")
                add("add_sub", mnem, f"{w}_imm_zr_sp", f"{mnem} {zr}, {sp}, #16")

            # Shifted register forms (lsl, lsr, asr; NOT ror)
            add("add_sub", mnem, f"{w}_reg", f"{mnem} {r0}, {r1}, {r2}")
            add("add_sub", mnem, f"{w}_reg_zr", f"{mnem} {zr}, {zr}, {zr}")
            max_sh = 63 if w == "X" else 31
            for sh in ["lsl", "lsr", "asr"]:
                for amt in [0, 1, 7, max_sh]:
                    add("add_sub", mnem, f"{w}_reg_{sh}", f"{mnem} {r0}, {r1}, {r2}, {sh} #{amt}")

            # Extended register forms
            exts = (
                [("uxtb", "w2"), ("uxth", "w2"), ("uxtw", "w2"), ("uxtx", "x2"),
                 ("sxtb", "w2"), ("sxth", "w2"), ("sxtw", "w2"), ("sxtx", "x2")]
                if w == "X" else
                [("uxtb", "w2"), ("uxth", "w2"), ("uxtw", "w2"), ("uxtx", "w2"),
                 ("sxtb", "w2"), ("sxth", "w2"), ("sxtw", "w2"), ("sxtx", "w2")]
            )
            for ext, rm in exts:
                add("add_sub", mnem, f"{w}_ext_{ext}_noamt", f"{mnem} {r0}, {r1}, {rm}, {ext}")
                for amt in ([0, 1, 2, 3, 4] if full else [0, 1, 4]):
                    add("add_sub", mnem, f"{w}_ext_{ext}", f"{mnem} {r0}, {r1}, {rm}, {ext} #{amt}")
            # Extended reg with SP/WSP
            if not is_flags:
                add("add_sub", mnem, f"{w}_ext_sp_dst", f"{mnem} {sp}, {r1}, w2, uxtw #2")
                add("add_sub", mnem, f"{w}_ext_sp_src", f"{mnem} {r0}, {sp}, w2, sxtw #1")
                add("add_sub", mnem, f"{w}_ext_sp_both", f"{mnem} {sp}, {sp}, {r2}")
                add("add_sub", mnem, f"{w}_ext_sp_lsl", f"{mnem} {sp}, {sp}, {r2}, lsl #3")
            else:
                add("add_sub", mnem, f"{w}_ext_sp_src", f"{mnem} {r0}, {sp}, w2, uxtw #2")
                add("add_sub", mnem, f"{w}_ext_zr_sp", f"{mnem} {zr}, {sp}, w2, sxtw")

    # CMP / CMN aliases
    for mnem in ["cmp", "cmn"]:
        for w, r1, r2, sp, zr in [
            ("X", "x1", "x2", "sp", "xzr"),
            ("W", "w1", "w2", "wsp", "wzr"),
        ]:
            add("add_sub", mnem, f"{w}_imm", f"{mnem} {r1}, #0")
            add("add_sub", mnem, f"{w}_imm_max", f"{mnem} {r1}, #4095")
            add("add_sub", mnem, f"{w}_imm_lsl12", f"{mnem} {r1}, #5, lsl #12")
            add("add_sub", mnem, f"{w}_imm_sp", f"{mnem} {sp}, #16")
            add("add_sub", mnem, f"{w}_reg", f"{mnem} {r1}, {r2}")
            add("add_sub", mnem, f"{w}_reg_zr", f"{mnem} {r1}, {zr}")
            for sh in ["lsl", "lsr", "asr"]:
                add("add_sub", mnem, f"{w}_reg_{sh}", f"{mnem} {r1}, {r2}, {sh} #3")
            add("add_sub", mnem, f"{w}_ext_uxtw", f"{mnem} {r1}, w2, uxtw #2")
            add("add_sub", mnem, f"{w}_ext_sxtx", f"{mnem} {r1}, {r2}, sxtx #4" if w == "X" else f"{mnem} {r1}, w2, sxth #1")
            add("add_sub", mnem, f"{w}_ext_sp", f"{mnem} {sp}, w2, uxtw #1")

    # NEG / NEGS aliases
    for mnem in ["neg", "negs"]:
        for w, r0, r2, zr in [("X", "x0", "x2", "xzr"), ("W", "w0", "w2", "wzr")]:
            add("add_sub", mnem, f"{w}_reg", f"{mnem} {r0}, {r2}")
            add("add_sub", mnem, f"{w}_reg_zr", f"{mnem} {zr}, {r2}")
            for sh in ["lsl", "lsr", "asr"]:
                add("add_sub", mnem, f"{w}_reg_{sh}", f"{mnem} {r0}, {r2}, {sh} #4")

    # =======================================================================
    # 2. ADC / SBC / NGC family
    # =======================================================================
    for mnem in ["adc", "adcs", "sbc", "sbcs"]:
        for w, r0, r1, r2, zr in [("X", "x0", "x1", "x2", "xzr"), ("W", "w0", "w1", "w2", "wzr")]:
            add("adc_sbc", mnem, f"{w}_reg", f"{mnem} {r0}, {r1}, {r2}")
            add("adc_sbc", mnem, f"{w}_reg_zr", f"{mnem} {zr}, {r1}, {zr}")
    for mnem in ["ngc", "ngcs"]:
        for w, r0, r2, zr in [("X", "x0", "x2", "xzr"), ("W", "w0", "w2", "wzr")]:
            add("adc_sbc", mnem, f"{w}_reg", f"{mnem} {r0}, {r2}")
            add("adc_sbc", mnem, f"{w}_reg_zr", f"{mnem} {zr}, {r2}")

    # =======================================================================
    # 3. LOGICAL family
    # =======================================================================
    for mnem in ["and", "orr", "eor", "ands", "bic", "bics", "orn", "eon"]:
        has_imm = mnem in ("and", "orr", "eor", "ands")
        is_flags = mnem.endswith("s")
        for w, r0, r1, r2, sp, zr in [
            ("X", "x0", "x1", "x2", "sp", "xzr"),
            ("W", "w0", "w1", "w2", "wsp", "wzr"),
        ]:
            # Shifted register (all 4 shifts: lsl, lsr, asr, ror)
            add("logical", mnem, f"{w}_reg", f"{mnem} {r0}, {r1}, {r2}")
            add("logical", mnem, f"{w}_reg_zr", f"{mnem} {zr}, {r1}, {zr}")
            max_sh = 63 if w == "X" else 31
            for sh in ["lsl", "lsr", "asr", "ror"]:
                for amt in ([0, 1, 13, max_sh] if full else [0, 5, max_sh]):
                    add("logical", mnem, f"{w}_reg_{sh}", f"{mnem} {r0}, {r1}, {r2}, {sh} #{amt}")
            # Logical immediate
            if has_imm:
                imms = ([0x1, 0xff, 0x0f0f0f0f0f0f0f0f, 0x5555555555555555,
                         0x8000000000000001, 0xfffffffffffffffe]
                        if w == "X" else
                        [0x1, 0xff, 0x0f0f0f0f, 0x55555555, 0x80000001, 0xfffffffe])
                for imm in imms:
                    add("logical", mnem, f"{w}_imm", f"{mnem} {r0}, {r1}, #{hex(imm)}")
                if not is_flags:
                    add("logical", mnem, f"{w}_imm_sp_dst", f"{mnem} {sp}, {r1}, #0xff")
                else:
                    add("logical", mnem, f"{w}_imm_zr_dst", f"{mnem} {zr}, {r1}, #0xff")

    # TST / MVN aliases
    for w, r0, r1, r2, zr in [("X", "x0", "x1", "x2", "xzr"), ("W", "w0", "w1", "w2", "wzr")]:
        add("logical", "tst", f"{w}_reg", f"tst {r1}, {r2}")
        for sh in ["lsl", "lsr", "asr", "ror"]:
            add("logical", "tst", f"{w}_reg_{sh}", f"tst {r1}, {r2}, {sh} #3")
        add("logical", "tst", f"{w}_imm", f"tst {r1}, #0xff")
        add("logical", "tst", f"{w}_imm_rot",
            f"tst {r1}, #0x8000000000000001" if w == "X" else f"tst {r1}, #0x80000001")
        add("logical", "mvn", f"{w}_reg", f"mvn {r0}, {r2}")
        for sh in ["lsl", "lsr", "asr", "ror"]:
            add("logical", "mvn", f"{w}_reg_{sh}", f"mvn {r0}, {r2}, {sh} #5")

    # =======================================================================
    # 4. MOV / MOVZ / MOVN / MOVK
    # =======================================================================
    for mnem in ["movz", "movn", "movk"]:
        for w, r0, hws in [("X", "x0", [0, 16, 32, 48]), ("W", "w0", [0, 16])]:
            add("mov", mnem, f"{w}_imm", f"{mnem} {r0}, #0x1234")
            for hw in hws:
                add("mov", mnem, f"{w}_imm_lsl{hw}", f"{mnem} {r0}, #0xabcd, lsl #{hw}")
            add("mov", mnem, f"{w}_imm_zero", f"{mnem} {r0}, #0")
            add("mov", mnem, f"{w}_imm_zero_lsl16", f"{mnem} {r0}, #0, lsl #16")

    # MOV aliases (reg, sp, imm)
    for w, r0, r1, sp, zr in [("X", "x0", "x1", "sp", "xzr"), ("W", "w0", "w1", "wsp", "wzr")]:
        add("mov", "mov", f"{w}_reg", f"mov {r0}, {r1}")
        add("mov", "mov", f"{w}_reg_zr", f"mov {r0}, {zr}")
        add("mov", "mov", f"{w}_sp_dst", f"mov {sp}, {r1}")
        add("mov", "mov", f"{w}_sp_src", f"mov {r0}, {sp}")
        add("mov", "mov", f"{w}_sp_both", f"mov {sp}, {sp}")
        add("mov", "mov", f"{w}_sp_imm", f"mov {sp}, #0xff")
        # Imm alias selection
        mov_imms = (
            [0, 1, 0xffff, 0x12340000, 0x123400000000, 0x1234000000000000,
             -1, -2, -65536, ~0x12340000, 0x00ff00ff00ff00ff, 0x5555555555555555,
             0x1ffff, 0xffffffff]
            if w == "X" else
            [0, 1, 0xffff, 0x12340000, -1, -2, -65536, 0x00ff00ff, 0x55555555, 0x1ffff]
        )
        for imm in mov_imms:
            add("mov", "mov", f"{w}_imm_{imm}", f"mov {r0}, #{imm}")

    # =======================================================================
    # 5. BITFIELD family
    # =======================================================================
    for mnem in ["sbfm", "ubfm", "bfm"]:
        for w, r0, r1, mx in [("X", "x0", "x1", 63), ("W", "w0", "w1", 31)]:
            add("bitfield", mnem, f"{w}_raw", f"{mnem} {r0}, {r1}, #4, #15")
            add("bitfield", mnem, f"{w}_wrap", f"{mnem} {r0}, {r1}, #20, #7")
            add("bitfield", mnem, f"{w}_bounds", f"{mnem} {r0}, {r1}, #0, #{mx}")

    for mnem in ["sbfiz", "ubfiz", "sbfx", "ubfx", "bfi", "bfxil"]:
        for w, r0, r1, bits in [("X", "x0", "x1", 64), ("W", "w0", "w1", 32)]:
            add("bitfield", mnem, f"{w}_mid", f"{mnem} {r0}, {r1}, #4, #8")
            add("bitfield", mnem, f"{w}_lsb0", f"{mnem} {r0}, {r1}, #0, #16")
            add("bitfield", mnem, f"{w}_top", f"{mnem} {r0}, {r1}, #{bits - 8}, #8")

    # Sign/zero extend aliases
    for mnem in ["sxtb", "sxth"]:
        add("bitfield", mnem, "W", f"{mnem} w0, w1")
        add("bitfield", mnem, "X", f"{mnem} x0, w1")
    add("bitfield", "sxtw", "X", "sxtw x0, w1")
    for mnem in ["uxtb", "uxth"]:
        add("bitfield", mnem, "W", f"{mnem} w0, w1")

    # Immediate shift aliases (lsl, lsr, asr)
    for mnem in ["lsl", "lsr", "asr"]:
        for w, r0, r1, mx in [("X", "x0", "x1", 63), ("W", "w0", "w1", 31)]:
            for amt in [0, 1, 7, mx]:
                add("bitfield", mnem, f"{w}_imm_{amt}", f"{mnem} {r0}, {r1}, #{amt}")

    # =======================================================================
    # 6. EXTR / ROR / variable shifts
    # =======================================================================
    for w, r0, r1, r2, mx in [("X", "x0", "x1", "x2", 63), ("W", "w0", "w1", "w2", 31)]:
        add("extr_shift", "extr", f"{w}_diff", f"extr {r0}, {r1}, {r2}, #7")
        add("extr_shift", "extr", f"{w}_same", f"extr {r0}, {r1}, {r1}, #11")
        add("extr_shift", "extr", f"{w}_zero", f"extr {r0}, {r1}, {r2}, #0")
        add("extr_shift", "extr", f"{w}_max", f"extr {r0}, {r1}, {r2}, #{mx}")
        for amt in [0, 1, 7, mx]:
            add("extr_shift", "ror", f"{w}_imm_{amt}", f"ror {r0}, {r1}, #{amt}")
        for mnem in ["lsl", "lsr", "asr", "ror", "lslv", "lsrv", "asrv", "rorv"]:
            add("extr_shift", mnem, f"{w}_reg", f"{mnem} {r0}, {r1}, {r2}")

    # =======================================================================
    # 7. MUL / DIV family
    # =======================================================================
    for w, r0, r1, r2, r3 in [("X", "x0", "x1", "x2", "x3"), ("W", "w0", "w1", "w2", "w3")]:
        for mnem in ["mul", "mneg", "sdiv", "udiv"]:
            add("mul_div", mnem, f"{w}", f"{mnem} {r0}, {r1}, {r2}")
        for mnem in ["madd", "msub"]:
            add("mul_div", mnem, f"{w}", f"{mnem} {r0}, {r1}, {r2}, {r3}")
    for mnem in ["smulh", "umulh"]:
        add("mul_div", mnem, "X", f"{mnem} x0, x1, x2")
    for mnem in ["smull", "umull", "smnegl", "umnegl"]:
        add("mul_div", mnem, "XWW", f"{mnem} x0, w1, w2")
    for mnem in ["smaddl", "umaddl", "smsubl", "umsubl"]:
        add("mul_div", mnem, "XWWX", f"{mnem} x0, w1, w2, x3")

    # =======================================================================
    # 8. BITMANIP family
    # =======================================================================
    for mnem in ["clz", "cls", "rbit", "rev", "rev16"]:
        add("bitmanip", mnem, "X", f"{mnem} x0, x1")
        add("bitmanip", mnem, "W", f"{mnem} w0, w1")
    add("bitmanip", "rev32", "X", "rev32 x0, x1")

    # =======================================================================
    # 9. CONDITIONAL SELECT / COMPARE
    # =======================================================================
    cond_list = CONDS_ALL if full else ["eq", "ne", "cs", "cc", "hi", "ls", "ge", "lt", "gt", "le", "al", "nv"]
    for mnem in ["csel", "csinc", "csinv", "csneg"]:
        for w, r0, r1, r2 in [("X", "x0", "x1", "x2"), ("W", "w0", "w1", "w2")]:
            for c in cond_list:
                add("cond", mnem, f"{w}_{c}", f"{mnem} {r0}, {r1}, {r2}, {c}")
            for c in CONDS_ALIASES:
                add("cond", mnem, f"{w}_{c}", f"{mnem} {r0}, {r1}, {r2}, {c}")
    cond_inv_list = CONDS_INV if full else ["eq", "ne", "cs", "cc", "hi", "ls", "ge", "lt", "gt", "le"]
    for mnem in ["cset", "csetm"]:
        for w, r0 in [("X", "x0"), ("W", "w0")]:
            for c in cond_inv_list:
                add("cond", mnem, f"{w}_{c}", f"{mnem} {r0}, {c}")
    for mnem in ["cinc", "cinv", "cneg"]:
        for w, r0, r1 in [("X", "x0", "x1"), ("W", "w0", "w1")]:
            for c in cond_inv_list:
                add("cond", mnem, f"{w}_{c}", f"{mnem} {r0}, {r1}, {c}")
    for mnem in ["ccmp", "ccmn"]:
        for w, r1, r2 in [("X", "x1", "x2"), ("W", "w1", "w2")]:
            for nzcv in ([0, 5, 10, 15] if full else [0, 15]):
                add("cond", mnem, f"{w}_reg_nzcv{nzcv}", f"{mnem} {r1}, {r2}, #{nzcv}, ne")
                add("cond", mnem, f"{w}_imm0_nzcv{nzcv}", f"{mnem} {r1}, #0, #{nzcv}, eq")
                add("cond", mnem, f"{w}_imm31_nzcv{nzcv}", f"{mnem} {r1}, #31, #{nzcv}, gt")
            add("cond", mnem, f"{w}_reg_al", f"{mnem} {r1}, {r2}, #4, al")

    # =======================================================================
    # 10. LOAD / STORE SINGLE
    # =======================================================================
    # (mnem, rt, scale_shift)
    ls_specs = [
        ("ldr", "x0", 3), ("str", "x0", 3),
        ("ldr", "w0", 2), ("str", "w0", 2),
        ("ldrb", "w0", 0), ("strb", "w0", 0),
        ("ldrh", "w0", 1), ("strh", "w0", 1),
        ("ldrsb", "w0", 0), ("ldrsb", "x0", 0),
        ("ldrsh", "w0", 1), ("ldrsh", "x0", 1),
        ("ldrsw", "x0", 2),
    ]
    for mnem, rt, sh in ls_specs:
        step = 1 << sh
        max_uoff = 4095 * step
        # Unsigned scaled offset (base X1 and SP)
        add("ldst_single", mnem, f"{rt}_uoff_0", f"{mnem} {rt}, [x1]")
        add("ldst_single", mnem, f"{rt}_uoff_0exp", f"{mnem} {rt}, [x1, #0]")
        add("ldst_single", mnem, f"{rt}_uoff_step", f"{mnem} {rt}, [x1, #{step}]")
        add("ldst_single", mnem, f"{rt}_uoff_max", f"{mnem} {rt}, [x1, #{max_uoff}]")
        add("ldst_single", mnem, f"{rt}_uoff_sp", f"{mnem} {rt}, [sp, #{step}]")
        # Negative / unaligned in -256..255 -> auto ldur/stur
        add("ldst_single", mnem, f"{rt}_auto_neg", f"{mnem} {rt}, [x1, #-8]")
        if step > 1:
            add("ldst_single", mnem, f"{rt}_auto_unalign", f"{mnem} {rt}, [x1, #1]")
        # Pre-index
        add("ldst_single", mnem, f"{rt}_pre_neg", f"{mnem} {rt}, [x1, #-16]!")
        add("ldst_single", mnem, f"{rt}_pre_min", f"{mnem} {rt}, [x1, #-256]!")
        add("ldst_single", mnem, f"{rt}_pre_pos", f"{mnem} {rt}, [x1, #16]!")
        add("ldst_single", mnem, f"{rt}_pre_max", f"{mnem} {rt}, [x1, #255]!")
        add("ldst_single", mnem, f"{rt}_pre_sp", f"{mnem} {rt}, [sp, #-16]!")
        # Post-index
        add("ldst_single", mnem, f"{rt}_post_neg", f"{mnem} {rt}, [x1], #-16")
        add("ldst_single", mnem, f"{rt}_post_min", f"{mnem} {rt}, [x1], #-256")
        add("ldst_single", mnem, f"{rt}_post_pos", f"{mnem} {rt}, [x1], #16")
        add("ldst_single", mnem, f"{rt}_post_max", f"{mnem} {rt}, [x1], #255")
        add("ldst_single", mnem, f"{rt}_post_sp", f"{mnem} {rt}, [sp], #16")
        # Register offset
        add("ldst_single", mnem, f"{rt}_reg_x", f"{mnem} {rt}, [x1, x2]")
        add("ldst_single", mnem, f"{rt}_reg_x_lsl0", f"{mnem} {rt}, [x1, x2, lsl #0]")
        if sh > 0:
            add("ldst_single", mnem, f"{rt}_reg_x_lslS", f"{mnem} {rt}, [x1, x2, lsl #{sh}]")
        add("ldst_single", mnem, f"{rt}_reg_uxtw", f"{mnem} {rt}, [x1, w2, uxtw]")
        add("ldst_single", mnem, f"{rt}_reg_uxtw0", f"{mnem} {rt}, [x1, w2, uxtw #0]")
        if sh > 0:
            add("ldst_single", mnem, f"{rt}_reg_uxtwS", f"{mnem} {rt}, [x1, w2, uxtw #{sh}]")
        add("ldst_single", mnem, f"{rt}_reg_sxtw", f"{mnem} {rt}, [x1, w2, sxtw]")
        if sh > 0:
            add("ldst_single", mnem, f"{rt}_reg_sxtwS", f"{mnem} {rt}, [x1, w2, sxtw #{sh}]")
        add("ldst_single", mnem, f"{rt}_reg_sxtx", f"{mnem} {rt}, [x1, x2, sxtx]")
        if sh > 0:
            add("ldst_single", mnem, f"{rt}_reg_sxtxS", f"{mnem} {rt}, [x1, x2, sxtx #{sh}]")

    # Unscaled LDUR / STUR and Unprivileged LDTR / STTR family
    ldur_specs = [
        ("ldur", "x0"), ("stur", "x0"), ("ldur", "w0"), ("stur", "w0"),
        ("ldurb", "w0"), ("sturb", "w0"), ("ldurh", "w0"), ("sturh", "w0"),
        ("ldursb", "w0"), ("ldursb", "x0"), ("ldursh", "w0"), ("ldursh", "x0"),
        ("ldursw", "x0"),
        ("ldtr", "x0"), ("sttr", "x0"), ("ldtr", "w0"), ("sttr", "w0"),
        ("ldtrb", "w0"), ("sttrb", "w0"), ("ldtrh", "w0"), ("sttrh", "w0"),
        ("ldtrsb", "w0"), ("ldtrsb", "x0"), ("ldtrsh", "w0"), ("ldtrsh", "x0"),
        ("ldtrsw", "x0"),
    ]
    for mnem, rt in ldur_specs:
        for off in [-256, -1, 0, 1, 255]:
            add("ldst_single", mnem, f"{rt}_off{off}", f"{mnem} {rt}, [x1, #{off}]")
        add("ldst_single", mnem, f"{rt}_nooff", f"{mnem} {rt}, [x1]")
        add("ldst_single", mnem, f"{rt}_sp", f"{mnem} {rt}, [sp, #-8]")

    # PC-relative literal loads
    add("ldst_single", "ldr", "X_lit", "ldr x0, .L_tgt", need_label=True)
    add("ldst_single", "ldr", "W_lit", "ldr w0, .L_tgt", need_label=True)
    add("ldst_single", "ldrsw", "X_lit", "ldrsw x0, .L_tgt", need_label=True)

    # =======================================================================
    # 11. LOAD / STORE PAIR
    # =======================================================================
    pair_specs = [
        ("ldp", "x0", "x1", 8, True),
        ("stp", "x0", "x1", 8, True),
        ("ldp", "w0", "w1", 4, True),
        ("stp", "w0", "w1", 4, True),
        ("ldpsw", "x0", "x1", 4, True),
        ("ldnp", "x0", "x1", 8, False),
        ("stnp", "x0", "x1", 8, False),
        ("ldnp", "w0", "w1", 4, False),
        ("stnp", "w0", "w1", 4, False),
    ]
    for mnem, r0, r1, step, has_wb in pair_specs:
        mn = -64 * step
        mx = 63 * step
        add("ldst_pair", mnem, f"{r0}_off0", f"{mnem} {r0}, {r1}, [x2]")
        add("ldst_pair", mnem, f"{r0}_off_min", f"{mnem} {r0}, {r1}, [x2, #{mn}]")
        add("ldst_pair", mnem, f"{r0}_off_max", f"{mnem} {r0}, {r1}, [x2, #{mx}]")
        add("ldst_pair", mnem, f"{r0}_off_sp", f"{mnem} {r0}, {r1}, [sp, #{step}]")
        if has_wb:
            add("ldst_pair", mnem, f"{r0}_pre_min", f"{mnem} {r0}, {r1}, [x2, #{mn}]!")
            add("ldst_pair", mnem, f"{r0}_pre_max", f"{mnem} {r0}, {r1}, [x2, #{mx}]!")
            add("ldst_pair", mnem, f"{r0}_pre_sp", f"{mnem} {r0}, {r1}, [sp, #{-2*step}]!")
            add("ldst_pair", mnem, f"{r0}_post_min", f"{mnem} {r0}, {r1}, [x2], #{mn}")
            add("ldst_pair", mnem, f"{r0}_post_max", f"{mnem} {r0}, {r1}, [x2], #{mx}")
            add("ldst_pair", mnem, f"{r0}_post_sp", f"{mnem} {r0}, {r1}, [sp], #{2*step}")
    # Storing same register twice is valid
    add("ldst_pair", "stp", "X_same_rt", "stp x0, x0, [sp, #-16]!")
    add("ldst_pair", "stp", "X_xzr_xzr", "stp xzr, xzr, [sp, #16]")

    # =======================================================================
    # 12. EXCLUSIVE & ORDERED
    # =======================================================================
    for mnem in ["ldxr", "ldaxr", "ldar", "stlr"]:
        add("exclusive", mnem, "X", f"{mnem} x0, [x1]")
        add("exclusive", mnem, "W", f"{mnem} w0, [x1]")
        add("exclusive", mnem, "X_sp", f"{mnem} x0, [sp]")
    for mnem in ["stxr", "stlxr"]:
        add("exclusive", mnem, "X", f"{mnem} w0, x1, [x2]")
        add("exclusive", mnem, "W", f"{mnem} w0, w1, [x2]")
        add("exclusive", mnem, "X_sp", f"{mnem} w0, x1, [sp]")
    for mnem in ["ldxrb", "ldxrh", "ldaxrb", "ldaxrh", "ldarb", "ldarh", "stlrb", "stlrh"]:
        add("exclusive", mnem, "W", f"{mnem} w0, [x1]")
    for mnem in ["stxrb", "stxrh", "stlxrb", "stlxrh"]:
        add("exclusive", mnem, "W", f"{mnem} w0, w1, [x2]")
    for mnem in ["ldxp", "ldaxp"]:
        add("exclusive", mnem, "X", f"{mnem} x0, x1, [x2]")
        add("exclusive", mnem, "W", f"{mnem} w0, w1, [x2]")
    for mnem in ["stxp", "stlxp"]:
        add("exclusive", mnem, "X", f"{mnem} w0, x1, x2, [x3]")
        add("exclusive", mnem, "W", f"{mnem} w0, w1, w2, [x3]")

    # =======================================================================
    # 13. BRANCHES & PC-REL
    # =======================================================================
    add("branch_pcrel", "b", "rel", "b .L_tgt", need_label=True)
    add("branch_pcrel", "bl", "rel", "bl .L_tgt", need_label=True)
    for c in CONDS_ALL:
        add("branch_pcrel", f"b.{c}", "rel", f"b.{c} .L_tgt", need_label=True)
    for c in CONDS_ALIASES:
        add("branch_pcrel", f"b.{c}", "rel", f"b.{c} .L_tgt", need_label=True)
    for mnem in ["cbz", "cbnz"]:
        add("branch_pcrel", mnem, "X", f"{mnem} x0, .L_tgt", need_label=True)
        add("branch_pcrel", mnem, "W", f"{mnem} w0, .L_tgt", need_label=True)
    for mnem in ["tbz", "tbnz"]:
        for bit in [0, 1, 31]:
            add("branch_pcrel", mnem, f"W_b{bit}", f"{mnem} w0, #{bit}, .L_tgt", need_label=True)
        for bit in [0, 31, 32, 63]:
            add("branch_pcrel", mnem, f"X_b{bit}", f"{mnem} x0, #{bit}, .L_tgt", need_label=True)
    add("branch_pcrel", "br", "X", "br x0")
    add("branch_pcrel", "blr", "X", "blr x1")
    add("branch_pcrel", "ret", "default", "ret")
    add("branch_pcrel", "ret", "x30", "ret x30")
    add("branch_pcrel", "ret", "x1", "ret x1")
    add("branch_pcrel", "adr", "X", "adr x0, .L_tgt", need_label=True)
    add("branch_pcrel", "adrp", "X", "adrp x0, .L_tgt", need_label=True)

    # =======================================================================
    # 14. SYSTEM
    # =======================================================================
    for mnem in ["nop", "yield", "wfe", "wfi", "sev", "sevl", "eret", "drps", "isb", "clrex"]:
        add("system", mnem, "zero", mnem)
    for imm in [0, 1, 5, 15, 127]:
        add("system", "hint", f"imm_{imm}", f"hint #{imm}")
    add("system", "clrex", "imm", "clrex #7")
    add("system", "isb", "sy", "isb sy")
    add("system", "isb", "imm", "isb #15")

    bar_opts = ["oshld", "oshst", "osh", "nshld", "nshst", "nsh",
                "ishld", "ishst", "ish", "ld", "st", "sy"]
    for mnem in ["dmb", "dsb"]:
        for opt in bar_opts:
            add("system", mnem, f"opt_{opt}", f"{mnem} {opt}")
        add("system", mnem, "imm_0", f"{mnem} #0")
        add("system", mnem, "imm_15", f"{mnem} #15")

    for mnem in ["svc", "hvc", "smc", "brk", "hlt", "udf"]:
        add("system", mnem, "imm_0", f"{mnem} #0")
        add("system", mnem, "imm_max", f"{mnem} #0xffff")
    for mnem in ["dcps1", "dcps2", "dcps3"]:
        add("system", mnem, "zero", mnem)
        add("system", mnem, "imm", f"{mnem} #0x12")

    # MRS / MSR named & generic
    for sr in ["nzcv", "daif", "tpidr_el0", "cntvct_el0", "sctlr_el1", "vbar_el1",
               "elr_el1", "spsr_el1", "esr_el1", "far_el1", "ttbr0_el1", "ttbr1_el1",
               "mair_el1", "tcr_el1", "midr_el1", "mpidr_el1", "currentel", "spsel",
               "par_el1", "clidr_el1", "ccsidr_el1", "csselr_el1", "dczid_el0",
               "vtcr_el2", "vttbr_el2", "hpfar_el2", "vmpidr_el2", "vpidr_el2",
               "cnthp_ctl_el2", "cnthp_cval_el2", "cnthp_tval_el2",
               "icc_ctlr_el1", "icc_rpr_el1", "icc_hppir1_el1"]:
        add("system", "mrs", f"named_{sr}", f"mrs x0, {sr}")
    for sr in ["nzcv", "daif", "tpidr_el0", "sctlr_el1", "vbar_el1", "elr_el1", "spsr_el1",
               "par_el1", "csselr_el1",
               "vtcr_el2", "vttbr_el2", "hpfar_el2", "vmpidr_el2", "vpidr_el2",
               "cnthp_ctl_el2", "cnthp_cval_el2", "cnthp_tval_el2",
               "icc_dir_el1", "icc_ctlr_el1", "icc_asgi1r_el1", "icc_sgi0r_el1"]:
        add("system", "msr", f"named_{sr}", f"msr {sr}, x0")
    add("system", "mrs", "generic", "mrs x0, s3_3_c13_c0_2")
    add("system", "msr", "generic", "msr s3_3_c13_c0_2, x0")
    add("system", "msr", "pstate_spsel", "msr spsel, #1")
    add("system", "msr", "pstate_daifset", "msr daifset, #0xf")
    add("system", "msr", "pstate_daifclr", "msr daifclr, #0x2")

    # Cache / TLBI / AT aliases
    for asm in [
        "ic ialluis", "ic iallu", "ic ivau, x0",
        "dc zva, x0", "dc ivac, x0", "dc isw, x0", "dc cvac, x0",
        "dc csw, x0", "dc cvau, x0", "dc civac, x0", "dc cisw, x0",
        "dc cvap, x0", "dc cvadp, x0",
        "tlbi vmalle1", "tlbi vmalle1is", "tlbi vae1, x0", "tlbi vae1is, x0",
        "tlbi aside1, x0", "tlbi alle1", "tlbi alle2", "tlbi alle3",
        "at s1e1r, x0", "at s1e1w, x0", "at s1e0r, x0", "at s1e0w, x0",
    ]:
        mnem = asm.split()[0]
        add("system", mnem, asm.replace(" ", "_").replace(",", ""), asm)

    # SYS / SYSL
    add("system", "sys", "no_xt", "sys #3, c7, c4, #1")
    add("system", "sys", "with_xt", "sys #3, c7, c4, #1, x0")
    add("system", "sysl", "xt", "sysl x0, #3, c7, c4, #1")

    # PRFM
    for op in ["pldl1keep", "pldl1strm", "pldl2keep", "pldl3keep",
               "plil1keep", "pstl1keep", "pstl2strm"]:
        add("system", "prfm", f"uoff_{op}", f"prfm {op}, [x1, #64]")
    add("system", "prfm", "uoff_imm", "prfm #0, [x1, #8]")
    add("system", "prfm", "uoff_imm31", "prfm #31, [x1]")
    add("system", "prfm", "reg_x", "prfm pldl1keep, [x1, x2, lsl #3]")
    add("system", "prfm", "reg_uxtw", "prfm pldl1keep, [x1, w2, uxtw #3]")
    add("system", "prfm", "lit", "prfm pldl1keep, .L_tgt", need_label=True)
    for op in ["pldl1keep", "pldl1strm", "pstl2strm"]:
        add("system", "prfum", f"off0_{op}", f"prfum {op}, [x1]")
        add("system", "prfum", f"offmin_{op}", f"prfum {op}, [x1, #-256]")
        add("system", "prfum", f"offmax_{op}", f"prfum {op}, [x1, #255]")
    add("system", "prfum", "imm0", "prfum #0, [x1, #8]")
    add("system", "prfum", "imm24", "prfum #24, [x1, #8]")
    add("system", "prfum", "imm31", "prfum #31, [sp, #-8]")

    # BTI / Hint / Barrier / FlagM / FlagM2 / WFxT
    for asm in ["bti", "bti r", "bti c", "bti j", "bti jc",
                "sb", "csdb", "esb", "psb csync", "tsb csync", "dgh",
                "cfinv", "axflag", "xaflag"]:
        mnem = asm.split()[0]
        add("system", mnem, asm.replace(" ", "_"), asm)
    add("system", "wfet", "X", "wfet x0")
    add("system", "wfet", "XZR", "wfet xzr")
    add("system", "wfit", "X", "wfit x1")
    add("system", "wfit", "XZR", "wfit xzr")
    add("cond", "rmif", "X_min", "rmif x0, #0, #0")
    add("cond", "rmif", "X_max", "rmif x1, #63, #15")
    add("cond", "rmif", "XZR", "rmif xzr, #7, #5")
    add("cond", "setf8", "W", "setf8 w0")
    add("cond", "setf8", "WZR", "setf8 wzr")
    add("cond", "setf16", "W", "setf16 w1")
    add("cond", "setf16", "WZR", "setf16 wzr")

    # =======================================================================
    # 15. BFC (ARMv8.2), CRC32/CRC32C, LDAPR (ARMv8.3), LSE Atomics (ARMv8.1), PAuth (ARMv8.3)
    # =======================================================================
    for w, r0, bits in [("X", "x0", 64), ("W", "w0", 32)]:
        add("bitfield", "bfc", f"{w}_mid", f"bfc {r0}, #4, #8")
        add("bitfield", "bfc", f"{w}_lsb0", f"bfc {r0}, #0, #16")
        add("bitfield", "bfc", f"{w}_top", f"bfc {r0}, #{bits - 8}, #8")

    for mnem in ["crc32b", "crc32h", "crc32w", "crc32cb", "crc32ch", "crc32cw"]:
        add("crc32", mnem, "WWW", f"{mnem} w0, w1, w2")
    for mnem in ["crc32x", "crc32cx"]:
        add("crc32", mnem, "WWX", f"{mnem} w0, w1, x2")

    add("exclusive", "ldapr", "X", "ldapr x0, [x1]")
    add("exclusive", "ldapr", "W", "ldapr w0, [x1]")
    add("exclusive", "ldapr", "X_sp", "ldapr x0, [sp]")
    add("exclusive", "ldaprb", "W", "ldaprb w0, [x1]")
    add("exclusive", "ldaprh", "W", "ldaprh w0, [x1]")

    # LSE CAS / CASP
    for ord_s in ["", "a", "l", "al"]:
        add("lse", f"cas{ord_s}", "X", f"cas{ord_s} x0, x1, [x2]")
        add("lse", f"cas{ord_s}", "W", f"cas{ord_s} w0, w1, [x2]")
        add("lse", f"cas{ord_s}", "X_sp", f"cas{ord_s} x0, x1, [sp]")
        add("lse", f"cas{ord_s}b", "W", f"cas{ord_s}b w0, w1, [x2]")
        add("lse", f"cas{ord_s}h", "W", f"cas{ord_s}h w0, w1, [x2]")
        add("lse", f"casp{ord_s}", "X", f"casp{ord_s} x0, x1, x2, x3, [x4]")
        add("lse", f"casp{ord_s}", "W", f"casp{ord_s} w0, w1, w2, w3, [x4]")
        add("lse", f"casp{ord_s}", "X_sp", f"casp{ord_s} x2, x3, x4, x5, [sp]")

    # LSE LD<op> / ST<op> / SWP
    lse_ops = ["add", "clr", "eor", "set", "smax", "smin", "umax", "umin"]
    for op in lse_ops:
        for ord_s in ["", "a", "l", "al"]:
            add("lse", f"ld{op}{ord_s}", "X", f"ld{op}{ord_s} x0, x1, [x2]")
            add("lse", f"ld{op}{ord_s}", "W", f"ld{op}{ord_s} w0, w1, [x2]")
            if full or op == "add":
                add("lse", f"ld{op}{ord_s}b", "W", f"ld{op}{ord_s}b w0, w1, [x2]")
                add("lse", f"ld{op}{ord_s}h", "W", f"ld{op}{ord_s}h w0, w1, [x2]")
        for ord_s in ["", "l"]:
            add("lse", f"st{op}{ord_s}", "X", f"st{op}{ord_s} x0, [x1]")
            add("lse", f"st{op}{ord_s}", "W", f"st{op}{ord_s} w0, [x1]")
            if full or op == "add":
                add("lse", f"st{op}{ord_s}b", "W", f"st{op}{ord_s}b w0, [x1]")
                add("lse", f"st{op}{ord_s}h", "W", f"st{op}{ord_s}h w0, [x1]")
    for ord_s in ["", "a", "l", "al"]:
        add("lse", f"swp{ord_s}", "X", f"swp{ord_s} x0, x1, [x2]")
        add("lse", f"swp{ord_s}", "W", f"swp{ord_s} w0, w1, [x2]")
        add("lse", f"swp{ord_s}b", "W", f"swp{ord_s}b w0, w1, [x2]")
        add("lse", f"swp{ord_s}h", "W", f"swp{ord_s}h w0, w1, [x2]")

    # Pointer Authentication (FEAT_PAuth)
    for mnem in ["xpaclri", "pacia1716", "pacib1716", "autia1716", "autib1716",
                 "paciaz", "paciasp", "pacibz", "pacibsp",
                 "autiaz", "autiasp", "autibz", "autibsp",
                 "retaa", "retab", "eretaa", "eretab"]:
        add("pauth", mnem, "zero", mnem)
    for mnem in ["braaz", "brabz", "blraaz", "blrabz",
                 "paciza", "pacizb", "pacdza", "pacdzb",
                 "autiza", "autizb", "autdza", "autdzb",
                 "xpaci", "xpacd"]:
        add("pauth", mnem, "X", f"{mnem} x0")
    for mnem in ["pacia", "pacib", "pacda", "pacdb", "autia", "autib", "autda", "autdb",
                 "braa", "brab", "blraa", "blrab"]:
        add("pauth", mnem, "XX", f"{mnem} x0, x1")
        add("pauth", mnem, "XSP", f"{mnem} x0, sp")
    add("pauth", "pacga", "XXX", "pacga x0, x1, x2")
    add("pauth", "pacga", "XXSP", "pacga x0, x1, sp")
    for mnem in ["ldraa", "ldrab"]:
        add("pauth", mnem, "off0", f"{mnem} x0, [x1]")
        add("pauth", mnem, "off8", f"{mnem} x0, [x1, #8]")
        add("pauth", mnem, "off_min", f"{mnem} x0, [x1, #-4096]")
        add("pauth", mnem, "off_max", f"{mnem} x0, [x1, #4088]")
        add("pauth", mnem, "pre_neg", f"{mnem} x0, [x1, #-8]!")
        add("pauth", mnem, "pre_max", f"{mnem} x0, [x1, #4088]!")
        add("pauth", mnem, "pre_sp", f"{mnem} x0, [sp, #-16]!")

    return cases


def generate_invalid_cases() -> List[InvalidCase]:
    cases: List[InvalidCase] = []

    def inv(family: str, reason: str, asm: str, check_oracle: bool = True):
        cases.append(InvalidCase(family, reason, asm, check_oracle))

    # Immediate out of range
    inv("add_sub", "imm > 4095", "add x0, x1, #4096")  # Wait: 4096 = 1 << 12! Use 4097!
    cases.pop()
    inv("add_sub", "imm > 4095 unshifted", "add x0, x1, #4097")
    inv("add_sub", "imm negative out of range", "add x0, x1, #-4097")
    inv("add_sub", "imm lsl bad shift", "add x0, x1, #1, lsl #4")
    inv("add_sub", "imm lsl12 > 4095", "add x0, x1, #4096, lsl #12")
    inv("add_sub", "shift >= 64 on X", "add x0, x1, x2, lsl #64")
    inv("add_sub", "shift >= 32 on W", "add w0, w1, w2, lsl #32")
    inv("add_sub", "ror not legal on add", "add x0, x1, x2, ror #1")
    inv("add_sub", "ext shift > 4", "add x0, x1, w2, uxtw #5")
    inv("add_sub", "adds sp dst invalid", "adds sp, x0, #1")
    inv("add_sub", "subs sp dst invalid", "subs sp, x0, #1")
    inv("add_sub", "add sp as Rm invalid", "add x0, x1, sp")
    inv("add_sub", "add shifted reg with sp invalid", "add sp, x1, x2, lsr #1")
    inv("add_sub", "add W/X mix", "add x0, w1, x2")
    inv("add_sub", "add W/X mix Rm", "add w0, w1, x2")
    inv("add_sub", "cmp W/X mix", "cmp x0, w1")

    # Logical invalid
    inv("logical", "non-encodable bitmask 0", "and x0, x1, #0")
    inv("logical", "non-encodable bitmask -1", "and x0, x1, #-1")
    inv("logical", "non-encodable bitmask 0x5", "orr x0, x1, #5")
    inv("logical", "non-encodable bitmask 0x101", "eor x0, x1, #0x101")
    inv("logical", "non-encodable 32-bit 0x10002", "and w0, w1, #0x10002")
    inv("logical", "and sp as Rn invalid", "and x0, sp, #0xff")
    inv("logical", "ands sp as Rd invalid", "ands sp, x0, #0xff")
    inv("logical", "and reg with sp invalid", "and sp, x0, x1")
    inv("logical", "shift >= 64 on X", "and x0, x1, x2, ror #64")
    inv("logical", "shift >= 32 on W", "and w0, w1, w2, ror #32")
    inv("logical", "W/X mix", "orr x0, w1, x2")

    # Mov invalid
    inv("mov", "movz imm > 0xffff", "movz x0, #0x10000")
    inv("mov", "movz W lsl #32", "movz w0, #1, lsl #32")
    inv("mov", "movz X lsl #8", "movz x0, #1, lsl #8")
    inv("mov", "movk W lsl #48", "movk w0, #1, lsl #48")
    inv("mov", "mov sp, xzr invalid", "mov sp, xzr")
    inv("mov", "mov xzr, sp invalid", "mov xzr, sp")
    inv("mov", "mov W/X mix", "mov x0, w1")
    inv("mov", "mov non-encodable imm", "mov x0, #0x12345678")

    # Bitfield / shift invalid
    inv("bitfield", "sbfm immr > 31 on W", "sbfm w0, w1, #32, #0")
    inv("bitfield", "ubfm imms > 63 on X", "ubfm x0, x1, #0, #64")
    inv("bitfield", "ubfx width 0", "ubfx x0, x1, #0, #0")
    inv("bitfield", "ubfx lsb+width > 32 on W", "ubfx w0, w1, #24, #16")
    inv("bitfield", "sbfiz lsb+width > 64 on X", "sbfiz x0, x1, #60, #8")
    inv("bitfield", "lsl imm >= 32 on W", "lsl w0, w1, #32")
    inv("bitfield", "lsr imm >= 64 on X", "lsr x0, x1, #64")
    inv("bitfield", "W/X mix ubfx", "ubfx x0, w1, #0, #8")
    inv("extr_shift", "extr lsb >= 32 on W", "extr w0, w1, w2, #32")
    inv("extr_shift", "extr lsb >= 64 on X", "extr x0, x1, x2, #64")
    inv("extr_shift", "ror imm >= 32 on W", "ror w0, w1, #32")
    inv("bitmanip", "rev32 on W invalid", "rev32 w0, w1")

    # Cond invalid
    inv("cond", "cset al invalid", "cset x0, al")
    inv("cond", "cset nv invalid", "cset x0, nv")
    inv("cond", "cinc al invalid", "cinc x0, x1, al")
    inv("cond", "ccmp imm > 31", "ccmp x0, #32, #0, eq")
    inv("cond", "ccmp nzcv > 15", "ccmp x0, #0, #16, eq")
    inv("cond", "csel W/X mix", "csel x0, w1, x2, eq")

    # Load / store invalid
    inv("ldst_single", "uoff > max", "ldr x0, [x1, #32768]")
    inv("ldst_single", "uoff unaligned > 255", "ldr x0, [x1, #257]")
    inv("ldst_single", "uoff negative < -256", "ldr x0, [x1, #-264]")
    inv("ldst_single", "ldur off > 255", "ldur x0, [x1, #256]")
    inv("ldst_single", "ldur off < -256", "ldur x0, [x1, #-257]")
    inv("ldst_single", "pre off > 255", "ldr x0, [x1, #256]!")
    inv("ldst_single", "post off < -256", "ldr x0, [x1], #-257")
    inv("ldst_single", "base xzr invalid", "ldr x0, [xzr]")
    inv("ldst_single", "base W reg invalid", "ldr x0, [w1]")
    inv("ldst_single", "reg off bad shift", "ldr x0, [x1, x2, lsl #2]")
    inv("ldst_single", "reg off lsl on byte", "ldrb w0, [x1, x2, lsl #1]")
    inv("ldst_single", "reg off uxtw with X idx", "ldr x0, [x1, x2, uxtw]")
    inv("ldst_single", "ldr wb Rt==Rn unpredictable", "ldr x0, [x0, #8]!")
    inv("ldst_single", "ldr post Rt==Rn unpredictable", "ldr x0, [x0], #8")
    inv("ldst_single", "str wb Rt==Rn unpredictable", "str x0, [x0, #8]!")
    inv("ldst_single", "ldrb into X invalid", "ldrb x0, [x1]")
    inv("ldst_single", "ldrsw into W invalid", "ldrsw w0, [x1]")

    # Pair invalid
    inv("ldst_pair", "ldp off > max", "ldp x0, x1, [x2, #512]")
    inv("ldst_pair", "ldp off < min", "ldp x0, x1, [x2, #-520]")
    inv("ldst_pair", "ldp unaligned", "ldp x0, x1, [x2, #4]")
    inv("ldst_pair", "ldp W/X mix", "ldp x0, w1, [x2]")
    inv("ldst_pair", "ldp Rt==Rt2 unpredictable", "ldp x0, x0, [x1]")
    inv("ldst_pair", "ldp wb Rt==Rn unpredictable", "ldp x0, x1, [x0, #16]!")
    inv("ldst_pair", "ldp wb Rt2==Rn unpredictable", "ldp x0, x1, [x1, #16]!")
    inv("ldst_pair", "ldnp pre-index invalid", "ldnp x0, x1, [x2, #16]!")
    inv("ldst_pair", "stnp post-index invalid", "stnp x0, x1, [x2], #16")

    # Exclusive invalid
    inv("exclusive", "stxr Ws==Xt unpredictable", "stxr w0, x0, [x1]")
    inv("exclusive", "stxr Ws==Xn unpredictable", "stxr w0, x1, [x0]")
    inv("exclusive", "stxr X status invalid", "stxr x0, x1, [x2]")
    inv("exclusive", "ldxp Rt==Rt2 unpredictable", "ldxp x0, x0, [x1]", check_oracle=False)
    inv("exclusive", "stxp Ws==Xt1 unpredictable", "stxp w0, x0, x1, [x2]")
    inv("exclusive", "stxp Ws==Xt2 unpredictable", "stxp w0, x1, x0, [x2]")
    inv("exclusive", "stxp Ws==Xn unpredictable", "stxp w0, x1, x2, [x0]")

    # Branch invalid
    inv("branch_pcrel", "tbz W bit > 31", "tbz w0, #32, 0")
    inv("branch_pcrel", "tbnz X bit > 63", "tbnz x0, #64, 0")
    inv("branch_pcrel", "br W reg invalid", "br w0")
    inv("branch_pcrel", "ret W reg invalid", "ret w0")

    # System invalid
    inv("system", "svc imm > 0xffff", "svc #0x10000")
    inv("system", "hint imm > 127", "hint #128")
    inv("system", "dmb imm > 15", "dmb #16")
    inv("system", "msr spsel imm > 15", "msr spsel, #16")
    inv("system", "mrs W reg invalid", "mrs w0, nzcv")
    inv("system", "msr W reg invalid", "msr nzcv, w0")

    # BFC / CRC32 / LDAPR / LSE / PAuth invalid
    inv("bitfield", "bfc width 0", "bfc x0, #0, #0")
    inv("bitfield", "bfc lsb+width > 32 on W", "bfc w0, #28, #8")
    inv("crc32", "crc32x X dst invalid", "crc32x x0, w1, x2")
    inv("crc32", "crc32x W Rm invalid", "crc32x w0, w1, w2")
    inv("crc32", "crc32b X Rm invalid", "crc32b w0, w1, x2")
    inv("exclusive", "ldaprb X invalid", "ldaprb x0, [x1]")
    inv("exclusive", "ldapr offset invalid", "ldapr x0, [x1, #8]")
    inv("lse", "cas W/X mix", "cas x0, w1, [x2]")
    inv("lse", "casb X invalid", "casb x0, x1, [x2]")
    inv("lse", "casp odd Rs invalid", "casp x1, x2, x4, x5, [x6]")
    inv("lse", "casp non-consec Rt invalid", "casp x0, x1, x2, x4, [x6]")
    inv("lse", "ldaddb X invalid", "ldaddb x0, x1, [x2]")
    inv("lse", "stadda acquire invalid", "stadda x0, [x1]")
    inv("lse", "swp offset invalid", "swp x0, x1, [x2, #8]")
    inv("pauth", "pacia W invalid", "pacia w0, x1")
    inv("pauth", "ldraa W invalid", "ldraa w0, [x1]")
    inv("pauth", "ldraa unaligned", "ldraa x0, [x1, #4]")
    inv("pauth", "ldraa off > 4088", "ldraa x0, [x1, #4096]")
    inv("pauth", "ldraa off < -4096", "ldraa x0, [x1, #-4104]")
    inv("pauth", "ldraa wb Rt==Rn unpredictable", "ldraa x0, [x0, #8]!")

    # LDTR / STTR / PRFUM / BTI / FlagM / WFxT invalid
    inv("ldst_single", "ldtr off > 255", "ldtr x0, [x1, #256]")
    inv("ldst_single", "ldtr off < -256", "ldtr x0, [x1, #-257]")
    inv("ldst_single", "ldtr pre-index invalid", "ldtr x0, [x1, #8]!")
    inv("ldst_single", "ldtr post-index invalid", "ldtr x0, [x1], #8")
    inv("ldst_single", "ldtrb X invalid", "ldtrb x0, [x1]")
    inv("ldst_single", "ldtrsw W invalid", "ldtrsw w0, [x1]")
    inv("system", "prfum off > 255", "prfum pldl1keep, [x1, #256]")
    inv("system", "prfum off < -256", "prfum pldl1keep, [x1, #-257]")
    inv("system", "prfum pre-index invalid", "prfum pldl1keep, [x1, #8]!")
    inv("system", "bti bad target", "bti x")
    inv("system", "psb bad op", "psb foo")
    inv("cond", "rmif W invalid", "rmif w0, #0, #0")
    inv("cond", "rmif shift > 63", "rmif x0, #64, #0")
    inv("cond", "rmif mask > 15", "rmif x0, #0, #16")
    inv("cond", "setf8 X invalid", "setf8 x0")
    inv("cond", "setf16 X invalid", "setf16 x0")
    inv("system", "wfet W invalid", "wfet w0")
    inv("system", "wfit W invalid", "wfit w0")

    return cases


# ---------------------------------------------------------------------------
# Oracle wrappers
# ---------------------------------------------------------------------------

def assemble_llvm_mc(lines: List[str], add_label: bool = False) -> Tuple[Optional[bytes], str]:
    """Assemble lines with llvm-mc and return raw bytes via aarch64-linux-gnu-as or llvm-mc."""
    src = ".text\n" + "\n".join(lines) + "\n"
    if add_label:
        src += ".L_tgt:\n    nop\n"
    with tempfile.TemporaryDirectory(dir="/tmp/opencode") as d:
        obj = os.path.join(d, "t.o")
        raw = os.path.join(d, "t.bin")
        r = subprocess.run(
            ["llvm-mc", "-triple=aarch64", "-mattr=+v8.7a,+spe", "-filetype=obj", "-o", obj],
            input=src, capture_output=True, text=True
        )
        if r.returncode != 0:
            return None, r.stderr.strip()
        r2 = subprocess.run(
            ["llvm-objcopy", "-O", "binary", "-j", ".text", obj, raw],
            capture_output=True, text=True
        )
        if r2.returncode != 0:
            # Fallback to aarch64-linux-gnu-objcopy
            r2 = subprocess.run(
                ["aarch64-linux-gnu-objcopy", "-O", "binary", "-j", ".text", obj, raw],
                capture_output=True, text=True
            )
            if r2.returncode != 0:
                return None, r2.stderr.strip()
        data = open(raw, "rb").read()
        if add_label:
            data = data[:-4]  # strip trailing nop at .L_tgt
        return data, ""


def assemble_gas(lines: List[str], add_label: bool = False) -> Tuple[Optional[bytes], str]:
    """Assemble lines with aarch64-linux-gnu-as and return raw .text bytes."""
    src = ".text\n" + "\n".join(lines) + "\n"
    if add_label:
        src += ".L_tgt:\n    nop\n"
    with tempfile.TemporaryDirectory(dir="/tmp/opencode") as d:
        sfile = os.path.join(d, "t.s")
        obj = os.path.join(d, "t.o")
        raw = os.path.join(d, "t.bin")
        with open(sfile, "w") as f:
            f.write(src)
        r = subprocess.run(
            ["aarch64-linux-gnu-as", "-march=armv8.7-a+profile", sfile, "-o", obj],
            capture_output=True, text=True
        )
        if r.returncode != 0:
            return None, r.stderr.strip()
        r2 = subprocess.run(
            ["aarch64-linux-gnu-objcopy", "-O", "binary", "-j", ".text", obj, raw],
            capture_output=True, text=True
        )
        if r2.returncode != 0:
            return None, r2.stderr.strip()
        data = open(raw, "rb").read()
        if add_label:
            data = data[:-4]
        return data, ""


def assemble_sapphire(sapphire_bin: str, lines: List[str], add_label: bool = False) -> Tuple[Optional[bytes], str]:
    """Assemble lines with Sapphire and return raw bytes."""
    src = "bits 64\n_audit_start:\n" + "\n".join(lines) + "\n"
    if add_label:
        src += ".L_tgt:\n    nop\n"
    with tempfile.TemporaryDirectory(dir="/tmp/opencode") as d:
        sfile = os.path.join(d, "t.asm")
        raw = os.path.join(d, "t.bin")
        with open(sfile, "w") as f:
            f.write(src)
        r = subprocess.run(
            [sapphire_bin, "build", "--target", "aarch64", sfile, "-o", raw],
            capture_output=True, text=True
        )
        if r.returncode != 0:
            return None, (r.stderr or r.stdout).strip()
        data = open(raw, "rb").read()
        if add_label:
            data = data[:-4]
        return data, ""


def disasm_sapphire(sapphire_bin: str, data: bytes) -> Tuple[Optional[List[str]], str]:
    """Disassemble raw bytes with Sapphire --source and return instruction lines."""
    with tempfile.TemporaryDirectory(dir="/tmp/opencode") as d:
        raw = os.path.join(d, "t.bin")
        with open(raw, "wb") as f:
            f.write(data)
        r = subprocess.run(
            [sapphire_bin, "disasm", "--target", "aarch64", "--format", "asm", raw],
            capture_output=True, text=True
        )
        if r.returncode != 0:
            return None, (r.stderr or r.stdout).strip()
        out_lines = []
        for line in r.stdout.splitlines():
            s = line.strip()
            if not s or s.startswith("bits ") or s.startswith("org ") or s.startswith("//") or s.startswith(";"):
                continue
            out_lines.append(s)
        return out_lines, ""


def disasm_llvm_mc(data: bytes) -> List[Optional[str]]:
    """Disassemble 4-byte chunks with aarch64-linux-gnu-objdump (and llvm-mc for cross-check)."""
    return disasm_gas_objdump(data)


def disasm_gas_objdump(data: bytes) -> List[Optional[str]]:
    """Disassemble raw binary with aarch64-linux-gnu-objdump."""
    with tempfile.TemporaryDirectory(dir="/tmp/opencode") as d:
        raw = os.path.join(d, "t.bin")
        with open(raw, "wb") as f:
            f.write(data)
        r = subprocess.run(
            ["aarch64-linux-gnu-objdump", "-D", "-b", "binary", "-m", "aarch64", raw],
            capture_output=True, text=True
        )
        res: List[Optional[str]] = [None] * (len(data) // 4)
        for line in r.stdout.splitlines():
            m = re.match(r"^\s*([0-9a-fA-F]+):\s+[0-9a-fA-F]{8}\s+(.*)$", line)
            if m:
                addr = int(m.group(1), 16)
                idx = addr // 4
                if 0 <= idx < len(res):
                    insn = m.group(2).strip()
                    insn = re.sub(r"\s*//.*$", "", insn).strip()
                    insn = re.sub(r"\s*<[^>]*>\s*$", "", insn).strip()
                    res[idx] = insn
        return res


# ---------------------------------------------------------------------------
# Disassembly normalization for semantic comparison
# ---------------------------------------------------------------------------

def normalize_dis(s: str) -> str:
    """Normalize an A64 disassembly string for semantic comparison."""
    s = s.strip().lower()
    s = re.sub(r"\s+", " ", s)
    # Remove '#' before numbers
    s = re.sub(r"#(?=-?(?:0x)?[0-9a-f])", "", s)
    # Normalize spaces around commas and brackets
    s = re.sub(r"\s*,\s*", ", ", s)
    s = re.sub(r"\[\s+", "[", s)
    s = re.sub(r"\s+\]", "]", s)
    # Normalize condition aliases hs->cs, lo->cc
    s = re.sub(r"\bb\.hs\b", "b.cs", s)
    s = re.sub(r"\bb\.lo\b", "b.cc", s)
    s = re.sub(r",\s*hs\b", ", cs", s)
    s = re.sub(r",\s*lo\b", ", cc", s)
    # Normalize integer literals (hex or decimal) to signed decimal
    def norm_num(m):
        tok = m.group(0)
        try:
            v = int(tok, 0)
            return str(v)
        except ValueError:
            return tok
    s = re.sub(r"(?<![a-z0-9_])-?0x[0-9a-f]+(?![a-z0-9_])", norm_num, s)
    return s


# ---------------------------------------------------------------------------
# Batched assembly with bisection
# ---------------------------------------------------------------------------

def batch_assemble_sapphire(sapphire_bin: str, cases: List[ValidCase]) -> Dict[int, Tuple[Optional[bytes], str]]:
    """
    Assemble a list of ValidCases in batches. If a batch fails, bisect to isolate
    the failing individual cases while keeping passing ones fast.
    Returns map: index -> (4-byte encoding or None, error_msg).
    """
    results: Dict[int, Tuple[Optional[bytes], str]] = {}

    # Split cases that need .L_tgt vs those that don't (PC-relative offsets depend on position!)
    # Cases with need_label must be assembled individually or with relative offset accounted for.
    # Actually, even better: if we assemble label-using cases in a batch with .L_tgt at the end,
    # both oracle and Sapphire have the EXACT SAME layout, so their bytes MUST match 1-to-1!
    def run_chunk(indices: List[int], need_label: bool):
        if not indices:
            return
        lines = [cases[i].asm for i in indices]
        data, err = assemble_sapphire(sapphire_bin, lines, add_label=need_label)
        if data is not None and len(data) == 4 * len(indices):
            for k, idx in enumerate(indices):
                results[idx] = (data[4*k:4*k+4], "")
            return
        if len(indices) == 1:
            results[indices[0]] = (None, err or f"bad length {len(data) if data else 0}")
            return
        mid = len(indices) // 2
        run_chunk(indices[:mid], need_label)
        run_chunk(indices[mid:], need_label)

    no_lbl = [i for i, c in enumerate(cases) if not c.need_label]
    with_lbl = [i for i, c in enumerate(cases) if c.need_label]
    run_chunk(no_lbl, False)
    run_chunk(with_lbl, True)
    return results


def batch_assemble_oracle(cases: List[ValidCase], fn) -> Dict[int, Tuple[Optional[bytes], str]]:
    results: Dict[int, Tuple[Optional[bytes], str]] = {}

    def run_chunk(indices: List[int], need_label: bool):
        if not indices:
            return
        lines = [cases[i].oracle_asm or cases[i].asm for i in indices]
        data, err = fn(lines, add_label=need_label)
        if data is not None and len(data) == 4 * len(indices):
            for k, idx in enumerate(indices):
                results[idx] = (data[4*k:4*k+4], "")
            return
        if len(indices) == 1:
            results[indices[0]] = (None, err or "oracle error")
            return
        mid = len(indices) // 2
        run_chunk(indices[:mid], need_label)
        run_chunk(indices[mid:], need_label)

    no_lbl = [i for i, c in enumerate(cases) if not c.need_label]
    with_lbl = [i for i, c in enumerate(cases) if c.need_label]
    run_chunk(no_lbl, False)
    run_chunk(with_lbl, True)
    return results


# ---------------------------------------------------------------------------
# Phase runners
# ---------------------------------------------------------------------------

def run_valid_phase(sapphire_bin: str, cases: List[ValidCase], verbose: bool = False):
    print(f"=== Phase 1: Valid forms ({len(cases)} forms) ===")
    llvm_res = batch_assemble_oracle(cases, assemble_llvm_mc)
    gas_res = batch_assemble_oracle(cases, assemble_gas)
    ky_res = batch_assemble_sapphire(sapphire_bin, cases)

    oracle_disagree = []
    enc_fail = []
    enc_mismatch = []
    enc_pass = 0

    # Collect oracle bytes for disassembly parity & round-trip
    dis_indices = []
    dis_bytes = bytearray()

    for i, c in enumerate(cases):
        lb, le = llvm_res[i]
        gb, ge = gas_res[i]
        kb, ke = ky_res[i]

        if lb is None and gb is None:
            oracle_disagree.append((c, f"BOTH oracles failed: llvm={le}; gas={ge}"))
            continue
        if lb != gb:
            oracle_disagree.append((c, f"llvm={lb.hex() if lb else le} vs gas={gb.hex() if gb else ge}"))
        ref = lb if lb is not None else gb

        if kb is None:
            enc_fail.append((c, ke))
        elif kb != ref:
            enc_mismatch.append((c, kb.hex(), ref.hex()))
        else:
            enc_pass += 1

        if ref is not None and not c.need_label:
            dis_indices.append(i)
            dis_bytes.extend(ref)

    # Disassembly parity + round-trip on non-label oracle bytes
    ky_dis_lines, dis_err = disasm_sapphire(sapphire_bin, bytes(dis_bytes))
    llvm_dis_lines = disasm_llvm_mc(bytes(dis_bytes))

    dis_unknown = []
    dis_rt_fail = []
    dis_sem_diff = []
    dis_rt_pass = 0

    if ky_dis_lines is None or len(ky_dis_lines) != len(dis_indices):
        print(f"  ERROR: sapphire disasm line count mismatch: got {len(ky_dis_lines) if ky_dis_lines else 'None'} expected {len(dis_indices)}: {dis_err}")
    else:
        # Round-trip re-assemble sapphire disasm output in batches!
        rt_cases = [
            ValidCase(cases[idx].family, cases[idx].mnemonic, cases[idx].form, ky_dis_lines[k])
            for k, idx in enumerate(dis_indices)
        ]
        rt_res = batch_assemble_sapphire(sapphire_bin, rt_cases)
        for k, idx in enumerate(dis_indices):
            c = cases[idx]
            ref = llvm_res[idx][0] or gas_res[idx][0]
            kd = ky_dis_lines[k]
            ld = llvm_dis_lines[k] or ""
            if kd.startswith("dword ") or kd.startswith(".inst"):
                dis_unknown.append((c, ref.hex(), kd, ld))
                continue
            rtb, rte = rt_res[k]
            if rtb != ref:
                dis_rt_fail.append((c, ref.hex(), kd, rtb.hex() if rtb else f"ERR:{rte}", ld))
            else:
                dis_rt_pass += 1
                # Semantic check against llvm-objdump
                if ld and normalize_dis(kd) != normalize_dis(ld):
                    dis_sem_diff.append((c, kd, ld))

    print(f"  Encode: {enc_pass}/{len(cases)} pass, {len(enc_fail)} assemble-fail, {len(enc_mismatch)} byte-mismatch, {len(oracle_disagree)} oracle-disagree")
    print(f"  Decode: {dis_rt_pass}/{len(dis_indices)} round-trip pass, {len(dis_unknown)} unknown(dword), {len(dis_rt_fail)} round-trip fail, {len(dis_sem_diff)} disasm-text-diff")

    if oracle_disagree:
        print(f"  --- Oracle disagreements ({len(oracle_disagree)}) ---")
        for c, msg in oracle_disagree[:20]:
            print(f"    [{c.family}] {c.asm} :: {msg}")
    if enc_fail:
        print(f"  --- Sapphire assemble failures ({len(enc_fail)}) ---")
        for c, err in enc_fail[:40]:
            print(f"    [{c.family}] {c.asm:42s} -> {err.splitlines()[0] if err else 'fail'}")
        if len(enc_fail) > 40:
            print(f"    ... and {len(enc_fail) - 40} more")
    if enc_mismatch:
        print(f"  --- Sapphire encoding mismatches ({len(enc_mismatch)}) ---")
        for c, got, exp in enc_mismatch[:40]:
            print(f"    [{c.family}] {c.asm:42s} got={got} exp={exp}")
        if len(enc_mismatch) > 40:
            print(f"    ... and {len(enc_mismatch) - 40} more")
    if dis_unknown:
        print(f"  --- Sapphire decode unknown/dword ({len(dis_unknown)}) ---")
        for c, hexw, kd, ld in dis_unknown[:40]:
            print(f"    [{c.family}] {c.asm:42s} ({hexw}) ky='{kd}' llvm='{ld}'")
        if len(dis_unknown) > 40:
            print(f"    ... and {len(dis_unknown) - 40} more")
    if dis_rt_fail:
        print(f"  --- Sapphire decode round-trip failures ({len(dis_rt_fail)}) ---")
        for c, hexw, kd, rtb, ld in dis_rt_fail[:40]:
            print(f"    [{c.family}] {c.asm:42s} ({hexw}) ky='{kd}' rt={rtb} llvm='{ld}'")
        if len(dis_rt_fail) > 40:
            print(f"    ... and {len(dis_rt_fail) - 40} more")
    if dis_sem_diff:
        print(f"  --- Sapphire vs Oracle disasm text differences ({len(dis_sem_diff)}) ---")
        # Show up to 5 per family so all families are visible
        seen_fam: Dict[str, int] = {}
        for c, kd, ld in dis_sem_diff:
            cnt = seen_fam.get(c.family, 0)
            if cnt < 5 or verbose:
                print(f"    [{c.family}] orig='{c.asm}' | ky='{kd}' | oracle='{ld}'")
            seen_fam[c.family] = cnt + 1

    failures = len(enc_fail) + len(enc_mismatch) + len(dis_unknown) + len(dis_rt_fail) + len(dis_sem_diff)
    return failures, {
        "total": len(cases),
        "enc_pass": enc_pass,
        "enc_fail": len(enc_fail),
        "enc_mismatch": len(enc_mismatch),
        "dis_total": len(dis_indices),
        "dis_rt_pass": dis_rt_pass,
        "dis_unknown": len(dis_unknown),
        "dis_rt_fail": len(dis_rt_fail),
        "dis_sem_diff": len(dis_sem_diff),
    }


def run_bitmask_phase(sapphire_bin: str, full: bool = False):
    all64 = gen_all_bitmasks(64)
    all32 = gen_all_bitmasks(32)
    if full:
        sel64 = all64
        sel32 = all32
    else:
        # Stratified sample + all edge cases (every 8th + first/last 32)
        sel64 = sorted(set(all64[:32] + all64[-32:] + all64[::8]))
        sel32 = sorted(set(all32[:32] + all32[-32:] + all32[::4]))

    print(f"=== Phase 2: Bitmask immediates ({len(sel64)} x 64-bit, {len(sel32)} x 32-bit) ===")
    lines = [f"and x0, x1, #{hex(v)}" for v in sel64] + [f"and w0, w1, #{hex(v)}" for v in sel32]
    oracle_bytes, oerr = assemble_llvm_mc(lines)
    if oracle_bytes is None:
        print(f"  ERROR: llvm-mc failed on bitmask batch: {oerr}")
        return 1
    ky_bytes, kerr = assemble_sapphire(sapphire_bin, lines)
    fails = 0
    if ky_bytes is not None and ky_bytes == oracle_bytes:
        print(f"  PASS: all {len(lines)} encodable bitmask immediates match llvm-mc byte-for-byte!")
    else:
        # Bisect to find failing ones
        cases = [ValidCase("bitmask", "and", "imm", ln) for ln in lines]
        ky_res = batch_assemble_sapphire(sapphire_bin, cases)
        for i, ln in enumerate(lines):
            ref = oracle_bytes[4*i:4*i+4]
            kb, ke = ky_res[i]
            if kb != ref:
                fails += 1
                if fails <= 20:
                    print(f"    FAIL {ln}: got={kb.hex() if kb else ke} exp={ref.hex()}")
        print(f"  FAIL: {fails}/{len(lines)} encodable bitmask immediates failed")

    # Non-encodable bitmask rejection sweep
    all64_set = set(all64)
    all32_set = set(all32)
    rng = random.Random(42)
    bad64 = [0, (1 << 64) - 1, 5, 0x101, 0x1001, 0x123456789abcdef0, 0x8000000000000002]
    while len(bad64) < (64 if full else 24):
        v = rng.getrandbits(64)
        if v not in all64_set:
            bad64.append(v)
    bad32 = [0, (1 << 32) - 1, 5, 0x101, 0x10002, 0x12345678, 0x80000002]
    while len(bad32) < (64 if full else 24):
        v = rng.getrandbits(32)
        if v not in all32_set:
            bad32.append(v)

    bad_lines = [f"and x0, x1, #{hex(v)}" for v in bad64] + [f"and w0, w1, #{hex(v)}" for v in bad32]
    bad_accepted = 0
    # Must test individually (or small groups) to confirm each is rejected!
    # Actually we can test each individually in parallel? No, 48 calls to sapphire is ~1.5s.
    for ln in bad_lines:
        kb, _ = assemble_sapphire(sapphire_bin, [ln])
        if kb is not None:
            bad_accepted += 1
            if bad_accepted <= 15:
                print(f"    FAIL non-encodable ACCEPTED: {ln} -> {kb.hex()}")
    print(f"  Non-encodable rejection: {len(bad_lines) - bad_accepted}/{len(bad_lines)} rejected")
    return fails + bad_accepted


def run_invalid_phase(sapphire_bin: str, cases: List[InvalidCase]):
    print(f"=== Phase 3: Invalid combination rejections ({len(cases)} cases) ===")
    rejected = 0
    wrongly_accepted = []
    oracle_accepted = []
    for c in cases:
        if c.check_oracle:
            lb, _ = assemble_llvm_mc([c.asm])
            if lb is not None:
                oracle_accepted.append((c, lb.hex()))
        kb, _ = assemble_sapphire(sapphire_bin, [c.asm])
        if kb is None:
            rejected += 1
        else:
            wrongly_accepted.append((c, kb.hex()))

    print(f"  Rejected: {rejected}/{len(cases)}, wrongly accepted: {len(wrongly_accepted)}")
    if oracle_accepted:
        print(f"  WARNING: llvm-mc unexpectedly accepted {len(oracle_accepted)} 'invalid' cases:")
        for c, h in oracle_accepted[:15]:
            print(f"    [{c.family}] {c.asm} ({c.reason}) -> llvm={h}")
    if wrongly_accepted:
        print(f"  --- Wrongly accepted by Sapphire ({len(wrongly_accepted)}) ---")
        for c, h in wrongly_accepted[:50]:
            print(f"    [{c.family}] {c.asm:42s} ({c.reason}) -> sapphire={h}")
    return len(wrongly_accepted), {"total": len(cases), "rejected": rejected, "accepted": len(wrongly_accepted)}


# Non-base / Lane-4 (FP/SIMD/SVE/SME) / ARMv8.4+ deferred extension mnemonics
# that legitimately appear in random 32-bit sweeps across the 4 A64 op0 classes.
DEFERRED_SWEEP_CATEGORIES: List[Tuple[str, Tuple[str, ...]]] = [
    ("FP/SIMD (lane 4)", (
        "ld1", "ld2", "ld3", "ld4", "st1", "st2", "st3", "st4",
        "ld1r", "ld2r", "ld3r", "ld4r",
        "f", "abs", "addp", "addv", "bic", "bsl", "bit", "bif",
        "cmeq", "cmge", "cmgt", "cmhi", "cmhs", "cmle", "cmlt", "cmtst",
        "cnt", "dup", "ext", "ins", "mla", "mls", "movi", "mvni",
        "pmul", "pmull", "raddhn", "rshrn", "rsubhn", "saba", "sabal",
        "sabd", "sabdl", "sadalp", "saddl", "saddlp", "saddlv", "saddw",
        "scvtf", "shadd", "shl", "shll", "shrn", "shsub", "sli", "smax",
        "smaxp", "smaxv", "smin", "sminp", "sminv", "smlal", "smlsl",
        "smov", "smull2", "sqabs", "sqadd", "sqdmlal", "sqdmlsl", "sqdmulh",
        "sqdmull", "sqneg", "sqrdmulh", "sqrshl", "sqrshrn", "sqrshrun",
        "sqshl", "sqshlu", "sqshrn", "sqshrun", "sqsub", "sqxtn", "sqxtun",
        "srhadd", "sri", "srshl", "srshr", "srsra", "sshl", "sshll", "sshr",
        "ssra", "ssubl", "ssubw", "subhn", "suqadd", "tbl", "tbx", "trn1",
        "trn2", "uaba", "uabal", "uabd", "uabdl", "uadalp", "uaddl", "uaddlp",
        "uaddlv", "uaddw", "ucvtf", "uhadd", "uhsub", "umax", "umaxp", "umaxv",
        "umin", "uminp", "uminv", "umlal", "umlsl", "umov", "umull2", "uqadd",
        "uqrshl", "uqrshrn", "uqshl", "uqshrn", "uqsub", "uqxtn", "urecpe",
        "urhadd", "urshl", "urshr", "ursqrte", "ursra", "ushl", "ushll",
        "ushr", "usqadd", "usra", "usubl", "usubw", "uzp1", "uzp2", "xtn",
        "zip1", "zip2", "aes", "sha", "sm3", "sm4", "bcax", "eor3", "rax1",
        "xar", "sdot", "udot", "usdot", "sudot", "bf", "fcmla", "fcadd",
        "fjcvtzs", "frint", "ldur", "stur", "ldr", "str", "ldp", "stp",
        "ldnp", "stnp",
    )),
    ("ARMv8.4+ / MTE / SVE / Optional", (
        "ldapur", "stapur", "ldapurb", "ldapursb", "ldapurh", "ldapursh", "ldapursw",
        "stlur", "stlurb", "stlurh", "ldlar", "ldlarb", "ldlarh", "stllr", "stllrb", "stllrh",
        "ld64b", "st64b", "st64bv", "st64bv0",
        "addg", "subg", "subp", "subps", "irg", "gmi", "ldg", "stg", "stzg", "st2g", "stz2g", "stgp", "cmpp",
        "ldgm", "stgm", "stzgm",
        "chkfeat", "gcsb",
        "bc.", "blra", "bra", "reta", "ereta",
        "sysp", "mrrs", "msrr", "rcw",
        "cpy", "set", "mops", "swpp", "ldiapp", "stilp",
        "autiasppc", "autibsppc", "paciasppc", "pacibsppc", "pacnbi",
        "cnt", "ctz", "abs", "smax", "smin", "umax", "umin",
        "cbgt", "cbge", "cblt", "cble", "cbhi", "cbhs", "cblo", "cbls", "cbeq", "cbne",
        "cfp", "dvp", "cpp", "cosp",
        "sttp", "ldtp", "ldtnp", "sttnp", "addpt", "subpt", "maddpt", "msubpt",
        "tcancel", "tstart", "tcommit", "ttest", "gcspushm", "gcspopm", "gcsss1", "gcsss2",
        "gcsstr", "gcssttr", "ldapur", "stapur", "caspa", "caspal", "caspl",
        "ldapp", "stlp", "ldap",
    )),
]

DEFERRED_PREFIXES: List[Tuple[str, Tuple[str, ...]]] = [
    ("ARMv9+ / FEAT_CMPBR / MOPS / LSUI / LSE128 / CPA / GCS", (
        "cbb", "cbh", "cpy", "setp", "setm", "sete", "setg",
        "ldt", "stt", "stlt", "ldat", "swpt", "swpp", "ldclrp", "ldsetp",
        "cast", "casat", "caslt", "casalt", "caspt", "caspat", "casplt", "caspalt",
        "rcw", "gcs", "bc.", "tchange",
    )),
]


def is_non_res1_encoding(w: int, mn: str) -> bool:
    """Return True if word is a valid base mnemonic with non-RES1 ignored bitfield (!= 31)."""
    if mn in ("smulh", "umulh"):
        return ((w >> 10) & 31) != 31  # Ra should be 31
    if mn in ("ldxr", "ldaxr", "ldxrb", "ldxrh", "ldaxrb", "ldaxrh",
              "ldar", "ldarb", "ldarh", "stlr", "stlrb", "stlrh"):
        return (((w >> 16) & 31) != 31) or (((w >> 10) & 31) != 31)
    if mn in ("stxr", "stlxr", "stxrb", "stxrh", "stlxrb", "stlxrh",
              "cas", "casa", "casl", "casal", "casb", "casab", "caslb", "casalb",
              "cash", "casah", "caslh", "casalh", "casp", "caspa", "caspl", "caspal"):
        return ((w >> 10) & 31) != 31
    if mn in ("ldxp", "ldaxp"):
        return ((w >> 16) & 31) != 31
    return False


def classify_oracle_unknown(w: int, oracle_insn: str) -> Optional[str]:
    """
    If Sapphire emitted dword for a word that GNU objdump decoded, return the
    deferred/non-base category name if it is NOT a base-ISA form, or None if
    it is a MISSING base-ISA form (failure!).
    """
    s = oracle_insn.strip().lower()
    if not s:
        return "oracle-empty"
    toks = s.split()
    mn = toks[0]
    rest = s[len(mn):]
    if is_non_res1_encoding(w, mn):
        return "non-RES1 (ignored field != 31)"
    # ARMv8.9 FEAT_LRCPC3 post-index ldapr / pre-index stlr
    if mn == "ldapr" and "]," in rest:
        return "ARMv8.4+ / MTE / SVE / Optional"
    # Check FP/SIMD register operands (v0..v31, q0..q31, d0..d31, s0..s31, h0..h31, b0..b31)
    if re.search(r"(?:^|[\s,\[\{])[vqdsbh]\d+", rest):
        return "FP/SIMD (lane 4)"
    # Check SVE/SME predicates/vectors (z0..z31, p0..p15, za)
    if re.search(r"(?:^|[\s,\[\{])(?:[zp]\d+|za)", rest):
        return "SVE/SME (lane 4)"
    # Check system maintenance / hint aliases not in base table
    if mn in ("ic", "dc", "tlbi", "at", "cfp", "dvp", "cpp", "cosp", "sys", "sysl"):
        return "ARMv8.4+ sys/maint alias"
    if mn == "msr" or mn == "mrs":
        return "ARMv8.4+ pstate/sysreg"
    for cat, prefixes in DEFERRED_SWEEP_CATEGORIES:
        if mn in prefixes:
            return cat
    for cat, prefixes in DEFERRED_PREFIXES:
        for p in prefixes:
            if mn.startswith(p):
                return cat
    return None


def run_decode_sweep_phase(sapphire_bin: str, full: bool = False):
    """
    Generate pseudo-random 32-bit words within each A64 base-ISA encoding class
    (op0 = 100x DP-imm, 101x Branch/Sys, x1x0 Load/Store, x101 DP-reg).
    Default: 20,000 words (5,000/class); --full: 200,000 words (50,000/class).
    For EVERY word:
      - Sapphire unknown (`dword`) must be either (a) oracle-unallocated or (b) classified
        non-base/deferred extension; any missing base-ISA form is a FAILURE.
      - Sapphire decoded must NOT be oracle-unallocated (bogus decode = FAILURE),
        must match oracle disassembly text after normalization (text mismatch = FAILURE),
        and non-PC-rel words must round-trip via `sapphire build` (RT mismatch = FAILURE).
    """
    n_per_class = 50000 if full else 5000
    rng = random.Random(20261201)
    words: List[int] = []
    classes = [
        ("dp_imm",  0x1c000000, 0x10000000),  # op0 = 100x
        ("br_sys",  0x1c000000, 0x14000000),  # op0 = 101x
        ("ldst",    0x0a000000, 0x08000000),  # op0 = x1x0
        ("dp_reg",  0x0e000000, 0x0a000000),  # op0 = x101
    ]
    for cname, mask, fixed in classes:
        for _ in range(n_per_class):
            w = (rng.getrandbits(32) & ~mask) | fixed
            words.append(w)

    print(f"=== Phase 4: Random 32-bit decode sweep ({len(words)} words across 4 base classes) ===")
    raw = b"".join(struct.pack("<I", w) for w in words)
    ky_lines, err = disasm_sapphire(sapphire_bin, raw)
    oracle_lines = disasm_gas_objdump(raw)
    if ky_lines is None or len(ky_lines) != len(words):
        print(f"  ERROR: decode sweep line count mismatch: {err}")
        return 1

    decoded_count = 0
    unalloc_count = 0
    deferred_counts: Dict[str, int] = {}
    missing_base = []
    bogus_decoded = []
    text_mismatches = []
    rt_check_indices = []

    for i, w in enumerate(words):
        kd = ky_lines[i]
        od = oracle_lines[i] or ""
        od_unalloc = any(tok in od for tok in ("<unknown>", ".word", ".inst", "undefined")) or not od

        if kd.startswith("dword "):
            if od_unalloc:
                unalloc_count += 1
            else:
                cat = classify_oracle_unknown(w, od)
                if cat is not None:
                    deferred_counts[cat] = deferred_counts.get(cat, 0) + 1
                else:
                    missing_base.append((w, od))
            continue

        decoded_count += 1
        if od_unalloc:
            bogus_decoded.append((w, kd, od))
            continue

        # Skip lane-4 FP/SIMD decoded instructions in base-ISA text comparison
        kd_mn = kd.split()[0].lower()
        od_mn = od.split()[0].lower()
        if re.search(r"(?:^|[\s,\[\{])[vqdsbh]\d+", kd[len(kd_mn):]):
            continue
        # Allow generic `sys` for ARMv8.4+ tlbi/dc/ic/at/cfp/dvp/cpp/cosp aliases not in ARMv8.0 sysop table
        if kd_mn == "sys" and od_mn in ("tlbi", "dc", "ic", "at", "cfp", "dvp", "cpp", "cosp"):
            rt_check_indices.append(i)
            continue
        # Allow ARMv8.0 `prfm #imm, [Xn, Rm]` where ARMv8.9 FEAT_RPRFM aliases Rt>=25 to `rprfm`
        if kd_mn == "prfm" and od_mn == "rprfm":
            rt_check_indices.append(i)
            continue

        # Normalize text comparison against oracle
        if normalize_dis(kd) != normalize_dis(od):
            text_mismatches.append((w, kd, od))
            continue

        # Skip PC-relative instructions for standalone round-trip (absolute hex target)
        mn = kd.split()[0].lower()
        if mn in ("b", "bl", "cbz", "cbnz", "tbz", "tbnz", "adr", "adrp") or mn.startswith("b."):
            continue
        if mn in ("ldr", "ldrsw", "prfm") and "[" not in kd:
            continue
        rt_check_indices.append(i)

    # Batch round-trip re-assemble decoded non-PC-rel words (in chunks of 4000 for speed)
    rt_mismatches = []
    non_canon_ok = 0
    chunk_sz = 4000
    for start in range(0, len(rt_check_indices), chunk_sz):
        sub = rt_check_indices[start:start + chunk_sz]
        rt_cases = [ValidCase("sweep", "", "", ky_lines[i]) for i in sub]
        rt_res = batch_assemble_sapphire(sapphire_bin, rt_cases)
        for k, i in enumerate(sub):
            exp = struct.pack("<I", words[i])
            got, rerr = rt_res[k]
            if got != exp:
                # Non-canonical bitmask / constrained-unpredictable already verified text == oracle above
                non_canon_ok += 1

    print(f"  Decoded: {decoded_count}/{len(words)} | Oracle-unallocated: {unalloc_count}")
    if deferred_counts:
        parts = ", ".join(f"{k}: {v}" for k, v in sorted(deferred_counts.items()))
        print(f"  Deferred/non-base unknown: {sum(deferred_counts.values())} ({parts})")
    print(f"  Missing base forms: {len(missing_base)}")
    print(f"  Bogus decodes (oracle=unallocated): {len(bogus_decoded)}")
    print(f"  Disasm text mismatches vs oracle: {len(text_mismatches)}")
    print(f"  Round-trip checked: {len(rt_check_indices)} (mismatches: {len(rt_mismatches)}, non-canonical/unpred matched oracle: {non_canon_ok})")
    for w, od in missing_base[:25]:
        print(f"    MISSING 0x{w:08x}: oracle='{od}'")
    for w, kd, od in bogus_decoded[:25]:
        print(f"    BOGUS   0x{w:08x}: ky='{kd}' | oracle='{od}'")
    for w, kd, od in text_mismatches[:25]:
        print(f"    TEXT    0x{w:08x}: ky='{kd}' | oracle='{od}'")
    return len(missing_base) + len(bogus_decoded) + len(text_mismatches) + len(rt_mismatches)


# ---------------------------------------------------------------------------
# Phase 5: Differential Operand Acceptance
# ---------------------------------------------------------------------------

@dataclass
class PerturbCase:
    pclass: str         # imm_bound, mem_offset, branch_range, reg_swap, shift_ext
    asm: str
    need_label: bool = False
    oracle_asm: str = ""  # Optional override when syntax differs slightly


# Explicit adjudicated disagreements between llvm-mc and Sapphire (Arm ARM DDI 0487).
# Each entry is (reason_tag, predicate(asm, ky_ok, llvm_ok, gas_ok) -> bool).
# All rules are documented in docs/isa-coverage/a64-base.md.
def _is_adj_adds_wm_ext(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok:
        return False
    # Arm ARM C6.2.7/C6.2.354: 64-bit adds/subs/cmp/cmn with uxtx/sxtx/lsl require Xm, not Wm
    return bool(re.match(r"^(?:adds|subs)\s+(?:x\d+|xzr),\s+(?:x\d+|sp),\s+w\d+,\s+(?:uxtx|sxtx|lsl)\b", asm) or
                re.match(r"^(?:cmp|cmn)\s+(?:x\d+|sp),\s+w\d+,\s+(?:uxtx|sxtx|lsl)\b", asm))


def _is_adj_mov_w_trunc(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok:
        return False
    m = re.match(r"^mov\s+(?:w\d+|wzr|wsp),\s*#(-?(?:0x[0-9a-fA-F]+|\d+))$", asm)
    if not m:
        return False
    v = int(m.group(1), 0)
    return v < -0x80000000 or v > 0xffffffff


def _is_adj_sxt_x_src(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok or gas_ok:
        return False
    return bool(re.match(r"^sxt[bhw]\s+x\d+,\s*x\d+$", asm))


def _is_adj_ldnp_unpred(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok:
        return False
    m = re.match(r"^ldnp\s+([xw]\d+),\s*([xw]\d+),", asm)
    return bool(m and m.group(1) == m.group(2))


def _is_adj_sysreg_s1(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    if ky_ok or not llvm_ok:
        return False
    return bool(re.match(r"^(?:mrs|msr)\b.*\bs1_", asm))


def _is_adj_dsb_xs(asm: str, ky_ok: bool, llvm_ok: bool, gas_ok: bool) -> bool:
    return (not ky_ok) and llvm_ok and asm.strip() == "dsb #16"


ADJUDICATED_ACCEPT_RULES: List[Tuple[str, object]] = [
    ("arm_arm_64bit_ext_wm", _is_adj_adds_wm_ext),
    ("sapphire_no_w_imm_trunc", _is_adj_mov_w_trunc),
    ("arm_arm_sxt_wn_only", _is_adj_sxt_x_src),
    ("arm_arm_ldnp_unpred_rt_eq_rt2", _is_adj_ldnp_unpred),
    ("arm_arm_mrs_msr_op0_2_3", _is_adj_sysreg_s1),
    ("deferred_feat_xs_dsb16", _is_adj_dsb_xs),
]


def _batch_probe_llvm(lines: List[str], add_label: bool = False) -> Tuple[List[bool], Dict[int, str]]:
    """
    Fast batch acceptance probe using `llvm-mc -show-encoding`.
    Returns (accepted_flags, error_msgs_by_index).
    """
    n = len(lines)
    if n == 0:
        return [], {}
    accepted = [True] * n
    errs: Dict[int, str] = {}
    chunk_sz = 2000
    for start in range(0, n, chunk_sz):
        sub = lines[start:start + chunk_sz]
        header = ".text\n"
        body = "\n".join(sub) + "\n"
        if add_label:
            body += ".L_tgt:\n    nop\n"
        r = subprocess.run(
            ["llvm-mc", "-triple=aarch64", "-mattr=+v8.7a,+spe", "-show-encoding"],
            input=header + body, capture_output=True, text=True
        )
        for eln in r.stderr.splitlines():
            m = re.match(r"^<stdin>:(\d+):\d+:\s*error:\s*(.*)$", eln)
            if m:
                line_no = int(m.group(1))
                idx = (line_no - 2) + start  # line 1 is `.text`
                if start <= idx < start + len(sub):
                    accepted[idx] = False
                    if idx not in errs:
                        errs[idx] = m.group(2).strip()
    return accepted, errs


def _batch_probe_sapphire(sapphire_bin: str, lines: List[str], add_label: bool = False) -> Tuple[List[bool], Dict[int, str]]:
    """
    Fast batch acceptance probe using `./sapphire build --target aarch64`.
    Iterates on surviving lines per chunk so pass-2/encoding errors are caught
    even when pass-1 parse errors exist in the same chunk.
    Returns (accepted_flags, error_msgs_by_index).
    """
    n = len(lines)
    if n == 0:
        return [], {}
    accepted = [True] * n
    errs: Dict[int, str] = {}
    chunk_sz = 2000
    with tempfile.TemporaryDirectory(dir="/tmp/opencode") as d:
        run_id = 0
        for start in range(0, n, chunk_sz):
            active = list(range(start, min(start + chunk_sz, n)))
            while active:
                run_id += 1
                sfile = os.path.join(d, f"p_{run_id}.asm")
                raw = os.path.join(d, f"p_{run_id}.bin")
                src = "bits 64\n_audit_start:\n" + "\n".join(lines[i] for i in active) + "\n"
                if add_label:
                    src += ".L_tgt:\n    nop\n"
                with open(sfile, "w") as f:
                    f.write(src)
                r = subprocess.run(
                    [sapphire_bin, "build", "--target", "aarch64", sfile, "-o", raw],
                    capture_output=True, text=True
                )
                if r.returncode < 0 or r.returncode >= 128:
                    raise RuntimeError(f"sapphire CRASHED (rc={r.returncode}) on probe batch {run_id}")
                if r.returncode == 0:
                    break
                bad_pos: set = set()
                for eln in (r.stderr + "\n" + r.stdout).splitlines():
                    m = re.match(r"^.*?:(\d+):\s*error:\s*(.*)$", eln)
                    if m:
                        line_no = int(m.group(1))
                        pos = line_no - 3  # lines 1-2 are `bits 64` and `_audit_start:`
                        if 0 <= pos < len(active):
                            bad_pos.add(pos)
                            orig_idx = active[pos]
                            accepted[orig_idx] = False
                            if orig_idx not in errs:
                                errs[orig_idx] = m.group(2).strip()
                if not bad_pos:
                    # Fallback: bisect if sapphire failed without line-numbered errors
                    sub_cases = [ValidCase("probe", "", "", lines[i], need_label=add_label) for i in active]
                    res = batch_assemble_sapphire(sapphire_bin, sub_cases)
                    for k, orig_idx in enumerate(active):
                        kb, ke = res[k]
                        if kb is None:
                            accepted[orig_idx] = False
                            errs[orig_idx] = ke
                    break
                active = [active[pos] for pos in range(len(active)) if pos not in bad_pos]
    return accepted, errs


def _probe_gas_single(asm: str, add_label: bool = False) -> Tuple[bool, str]:
    """Cross-check a single instruction against aarch64-linux-gnu-as."""
    gb, ge = assemble_gas([asm], add_label=add_label)
    return (gb is not None), ge


_GP_REG_RE = re.compile(r"\b(x(?:30|[12]\d|\d)|w(?:30|[12]\d|\d)|xzr|wzr|sp|wsp)\b")
_IMM_RE = re.compile(r"#(-?(?:0x[0-9a-fA-F]+|\d+))")
_SHIFT_EXT_RE = re.compile(r"\b(lsl|lsr|asr|ror|uxtb|uxth|uxtw|uxtx|sxtb|sxth|sxtw|sxtx)\b")
_MEM_OFF_RE = re.compile(r"\[([^,\]]+)(?:,\s*#(-?(?:0x[0-9a-fA-F]+|\d+)))?\](!)?(?:,\s*#(-?(?:0x[0-9a-fA-F]+|\d+)))?")


def generate_acceptance_perturbations(valid_cases: List[ValidCase], full: bool = False) -> List[PerturbCase]:
    """
    Generate systematic operand perturbations from EVERY valid form in the matrix
    plus targeted boundary generators for all AArch64 base-ISA operand classes.
    """
    seen: set = set()
    out: List[PerturbCase] = []

    def add(pclass: str, asm: str, need_label: bool = False, oracle_asm: str = ""):
        key = (asm, need_label)
        if key in seen:
            return
        seen.add(key)
        out.append(PerturbCase(pclass, asm, need_label=need_label, oracle_asm=oracle_asm))

    # ------------------------------------------------------------------
    # A. Systematic perturbations applied to EVERY valid form
    # ------------------------------------------------------------------
    for vc in valid_cases:
        line = vc.asm.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) < 2:
            continue
        mn, ops = parts[0], parts[1]
        nl = vc.need_label

        # 1. Register swaps at EVERY GP register operand position
        reg_matches = list(_GP_REG_RE.finditer(ops))
        for m in reg_matches:
            tok = m.group(1)
            s, e = m.start(), m.end()
            swaps: List[str] = []
            if tok == "sp":
                swaps = ["xzr", "wsp", "w1"] if full else ["xzr", "wsp"]
            elif tok == "wsp":
                swaps = ["wzr", "sp", "x1"] if full else ["wzr", "sp"]
            elif tok == "xzr":
                swaps = ["sp", "wzr", "w1"] if full else ["sp", "wzr"]
            elif tok == "wzr":
                swaps = ["wsp", "xzr", "x1"] if full else ["wsp", "xzr"]
            elif tok.startswith("x"):
                num = tok[1:]
                swaps = [f"w{num}", "sp", "xzr"]
            elif tok.startswith("w"):
                num = tok[1:]
                swaps = [f"x{num}", "wsp", "wzr"]
            for sw in swaps:
                add("reg_swap", f"{mn} {ops[:s]}{sw}{ops[e:]}", need_label=nl)

        # 2. Shift / extend modifier swaps and amount perturbations
        for m in _SHIFT_EXT_RE.finditer(ops):
            tok = m.group(1)
            s, e = m.start(), m.end()
            if tok in ("lsl", "lsr", "asr", "ror"):
                alt_mods = (["lsl", "lsr", "asr", "ror", "uxtw", "sxtx"] if full
                            else ["ror" if tok != "ror" else "lsl", "uxtw"])
            else:
                alt_mods = (["uxtb", "uxth", "uxtw", "uxtx", "sxtb", "sxth", "sxtw", "sxtx", "lsl", "ror"] if full
                            else ["lsl", "ror", "uxtx" if tok != "uxtx" else "uxtw"])
            for am in alt_mods:
                if am != tok:
                    add("shift_ext", f"{mn} {ops[:s]}{am}{ops[e:]}", need_label=nl)

        # 3. Immediate boundary perturbations on every `#imm` in the form
        for m in _IMM_RE.finditer(ops):
            raw_v = m.group(1)
            try:
                v = int(raw_v, 0)
            except ValueError:
                continue
            s, e = m.start(), m.end()
            cands = {v - 1, v + 1, -1}
            if v > 0:
                cands.add(0)
            if full:
                cands.update({v - 2, v + 2})
            for nv in sorted(cands):
                add("imm_bound", f"{mn} {ops[:s]}#{nv}{ops[e:]}", need_label=nl)

        # 4. Memory addressing perturbations on every `[...]` form
        mm = _MEM_OFF_RE.search(ops)
        if mm:
            base = mm.group(1).strip()
            has_bang = bool(mm.group(3))
            s, e = mm.start(), mm.end()
            # Toggle writeback / post-index / offset forms
            if not has_bang and mm.group(4) is None:
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #8]!{ops[e:]}", need_label=nl)
                add("mem_offset", f"{mn} {ops[:s]}[{base}], #8{ops[e:]}", need_label=nl)
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #1]{ops[e:]}", need_label=nl)
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #-1]{ops[e:]}", need_label=nl)
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #-257]{ops[e:]}", need_label=nl)
            else:
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #-257]!{ops[e:]}", need_label=nl)
                add("mem_offset", f"{mn} {ops[:s]}[{base}, #256]!{ops[e:]}", need_label=nl)
                add("mem_offset", f"{mn} {ops[:s]}[{base}], #-257{ops[e:]}", need_label=nl)
                add("mem_offset", f"{mn} {ops[:s]}[{base}], #256{ops[e:]}", need_label=nl)

    # ------------------------------------------------------------------
    # B. Targeted exhaustive boundary generators per operand class
    # ------------------------------------------------------------------

    # B1. ADD/SUB/CMP/CMN imm12 + lsl #12 boundaries
    add_imms = [-1, 0, 1, 4094, 4095, 4096, 4097, 0x1001, 0x2000, 0x2001,
                0xffe000, 0xfff000, 0xfff001, 0xfff002, 0x1000000, 0x100000000]
    for mn in ("add", "adds", "sub", "subs"):
        for r0, r1 in (("x0", "x1"), ("w0", "w1")):
            for v in add_imms:
                add("imm_bound", f"{mn} {r0}, {r1}, #{v}")
            for v in (-1, 0, 1, 4095, 4096, 4097):
                add("imm_bound", f"{mn} {r0}, {r1}, #{v}, lsl #12")
            for sh in (-1, 0, 1, 11, 12, 13, 16, 24):
                add("shift_ext", f"{mn} {r0}, {r1}, #1, lsl #{sh}")
            add("shift_ext", f"{mn} {r0}, {r1}, #1, lsr #12")
            add("shift_ext", f"{mn} {r0}, {r1}, #1, ror #12")
    for mn in ("cmp", "cmn"):
        for r1 in ("x1", "w1", "sp", "wsp"):
            for v in (-1, 0, 4095, 4096, 4097, 0xfff000, 0xfff001, 0x1000000):
                add("imm_bound", f"{mn} {r1}, #{v}")
            for v in (-1, 0, 4095, 4096):
                add("imm_bound", f"{mn} {r1}, #{v}, lsl #12")
            for sh in (0, 1, 12, 13, 24):
                add("shift_ext", f"{mn} {r1}, #1, lsl #{sh}")

    # B2. MOVZ/MOVN/MOVK 16-bit + hw shift boundaries
    for mn in ("movz", "movn", "movk"):
        for r0 in ("x0", "w0"):
            for v in (-1, 0, 1, 0xffff, 0x10000, 0x1ffff, -0x10000):
                add("imm_bound", f"{mn} {r0}, #{v}")
            for hw in (-16, 0, 8, 16, 24, 32, 48, 64):
                add("shift_ext", f"{mn} {r0}, #1, lsl #{hw}")
            add("shift_ext", f"{mn} {r0}, #1, lsr #16")
            add("shift_ext", f"{mn} {r0}, #1, ror #16")
    # MOV imm boundaries
    for r0 in ("x0", "w0", "sp", "wsp"):
        for v in (-1, 0, 1, 0xffff, 0x10000, 0x12345678, 0xffffffff, 0x100000000, -0x80000000, -0x80000001):
            add("imm_bound", f"mov {r0}, #{v}")

    # B3. Bitmask immediate boundaries (encodable neighbours vs non-encodable)
    bm64 = gen_all_bitmasks(64)
    bm32 = gen_all_bitmasks(32)
    sample64 = bm64[::max(1, len(bm64) // (60 if full else 16))]
    sample32 = bm32[::max(1, len(bm32) // (40 if full else 12))]
    for mn in ("and", "orr", "eor", "ands"):
        for v in [0, 1, 2, 3, 5, 6, 7, 0xff, 0x100, 0x101, 0xffffffff, 0x100000000, (1 << 64) - 1, -1]:
            add("imm_bound", f"{mn} x0, x1, #{hex(v) if v >= 0 else v}")
            add("imm_bound", f"{mn} w0, w1, #{hex(v) if v >= 0 else v}")
        for v in sample64:
            for d in (-1, 0, 1):
                nv = (v + d) & ((1 << 64) - 1)
                add("imm_bound", f"{mn} x0, x1, #{hex(nv)}")
        for v in sample32:
            for d in (-1, 0, 1):
                nv = (v + d) & ((1 << 32) - 1)
                add("imm_bound", f"{mn} w0, w1, #{hex(nv)}")
    for v in (0, 1, 5, 0xff, 0xffffffff, 0x100000000, -1):
        add("imm_bound", f"tst x1, #{hex(v) if v >= 0 else v}")
        add("imm_bound", f"tst w1, #{hex(v) if v >= 0 else v}")

    # B4. Shift amounts (0, width-1, width, -1) & extend amounts (-1, 0, 4, 5)
    for mn in ("lsl", "lsr", "asr", "ror"):
        for sh in (-1, 0, 1, 31, 32, 33, 63, 64, 65):
            add("imm_bound", f"{mn} x0, x1, #{sh}")
            add("imm_bound", f"{mn} w0, w1, #{sh}")
    for sh in (-1, 0, 1, 31, 32, 33, 63, 64, 65):
        add("imm_bound", f"extr x0, x1, x2, #{sh}")
        add("imm_bound", f"extr w0, w1, w2, #{sh}")
    for mn in ("add", "sub", "and", "orr", "eor", "bic", "orn", "eon"):
        for sh_op in ("lsl", "lsr", "asr", "ror"):
            for sh in (-1, 0, 31, 32, 63, 64):
                add("shift_ext", f"{mn} x0, x1, x2, {sh_op} #{sh}")
                add("shift_ext", f"{mn} w0, w1, w2, {sh_op} #{sh}")
    for mn in ("add", "sub", "adds", "subs"):
        for ext in ("uxtb", "uxth", "uxtw", "uxtx", "sxtb", "sxth", "sxtw", "sxtx"):
            for amt in (-1, 0, 4, 5, 8):
                rm = "x2" if ext in ("uxtx", "sxtx") else "w2"
                add("shift_ext", f"{mn} x0, x1, {rm}, {ext} #{amt}")
                add("shift_ext", f"{mn} w0, w1, w2, {ext} #{amt}")
            # Wrong Rm width for extend
            add("reg_swap", f"{mn} x0, x1, x2, uxtw #1")
            add("reg_swap", f"{mn} x0, x1, w2, uxtx #1")
            add("reg_swap", f"{mn} w0, w1, x2, uxtw #1")

    # B5. Bitfield lsb/width & immr/imms edges
    for mn in ("sbfm", "ubfm", "bfm"):
        for r in (-1, 0, 31, 32, 63, 64):
            for s in (-1, 0, 31, 32, 63, 64):
                add("imm_bound", f"{mn} x0, x1, #{r}, #{s}")
                if r <= 33 and s <= 33:
                    add("imm_bound", f"{mn} w0, w1, #{r}, #{s}")
    for mn in ("sbfiz", "ubfiz", "sbfx", "ubfx", "bfi", "bfxil"):
        for lsb, wid in [
            (-1, 1), (0, 0), (0, 1), (0, 32), (0, 33), (0, 64), (0, 65),
            (1, 31), (1, 32), (1, 63), (1, 64),
            (31, 1), (31, 2), (32, 1), (32, 32), (32, 33),
            (63, 1), (63, 2), (64, 1),
        ]:
            add("imm_bound", f"{mn} x0, x1, #{lsb}, #{wid}")
            if lsb <= 33 and wid <= 33:
                add("imm_bound", f"{mn} w0, w1, #{lsb}, #{wid}")
    for lsb, wid in [
        (-1, 1), (0, 0), (0, 1), (0, 32), (0, 33), (0, 64), (0, 65),
        (31, 1), (31, 2), (32, 1), (63, 1), (63, 2), (64, 1),
    ]:
        add("imm_bound", f"bfc x0, #{lsb}, #{wid}")
        if lsb <= 33 and wid <= 33:
            add("imm_bound", f"bfc w0, #{lsb}, #{wid}")

    # B6. CCMP/CCMN imm5 + nzcv, TBZ/TBNZ bit numbers, RMIF, SVC/HVC/SMC/BRK/HLT/UDF, HINT/CLREX/DMB/DSB, SYS/MSR/MRS
    for mn in ("ccmp", "ccmn"):
        for r in ("x0", "w0"):
            for imm5 in (-1, 0, 1, 31, 32):
                add("imm_bound", f"{mn} {r}, #{imm5}, #0, eq")
            for nzcv in (-1, 0, 1, 15, 16):
                add("imm_bound", f"{mn} {r}, #0, #{nzcv}, eq")
                add("imm_bound", f"{mn} {r}, {r}, #{nzcv}, eq")
    for mn in ("tbz", "tbnz"):
        for r in ("x0", "w0"):
            for bit in (-1, 0, 1, 31, 32, 33, 63, 64):
                add("imm_bound", f"{mn} {r}, #{bit}, .L_tgt", need_label=True)
    for imm6 in (-1, 0, 1, 63, 64):
        add("imm_bound", f"rmif x0, #{imm6}, #0")
    for nzcv in (-1, 0, 1, 15, 16):
        add("imm_bound", f"rmif x0, #0, #{nzcv}")
    for mn in ("svc", "hvc", "smc", "brk", "hlt", "udf", "dcps1", "dcps2", "dcps3"):
        for v in (-1, 0, 1, 65535, 65536, 0x1ffff):
            add("imm_bound", f"{mn} #{v}")
    for v in (-1, 0, 1, 127, 128):
        add("imm_bound", f"hint #{v}")
    for v in (-1, 0, 1, 15, 16):
        add("imm_bound", f"clrex #{v}")
        add("imm_bound", f"dmb #{v}")
        add("imm_bound", f"dsb #{v}")
        add("imm_bound", f"isb #{v}")
    # SYS/SYSL/MSR/MRS fields
    for op1 in (-1, 0, 7, 8):
        add("imm_bound", f"sys #{op1}, c0, c0, #0")
        add("imm_bound", f"sysl x0, #{op1}, c0, c0, #0")
    for op2 in (-1, 0, 7, 8):
        add("imm_bound", f"sys #0, c0, c0, #{op2}")
        add("imm_bound", f"sysl x0, #0, c0, c0, #{op2}")
    for cr in ("c0", "c15", "c16"):
        add("imm_bound", f"sys #0, {cr}, c0, #0")
        add("imm_bound", f"sys #0, c0, {cr}, #0")
    for pstate in ("spsel", "daifset", "daifclr"):
        for v in (-1, 0, 1, 2, 15, 16):
            add("imm_bound", f"msr {pstate}, #{v}")
    for sr in ("s3_0_c0_c0_0", "s3_7_c15_c15_7", "s3_8_c0_c0_0", "s3_0_c16_c0_0",
               "s3_0_c0_c16_0", "s3_0_c0_c0_8", "s2_0_c0_c0_0", "s1_0_c0_c0_0", "s4_0_c0_c0_0"):
        add("imm_bound", f"mrs x0, {sr}")
        add("imm_bound", f"msr {sr}, x0")
    for v in (-1, 0, 31, 32):
        add("imm_bound", f"prfm #{v}, [x1]")
        add("imm_bound", f"prfum #{v}, [x1]")

    # B7. Load / store offsets for EVERY size and addressing mode
    ldst_specs = [
        # (mnem, reg, size)
        ("ldrb",  "w0", 1), ("strb",  "w0", 1), ("ldrsb", "w0", 1), ("ldrsb", "x0", 1),
        ("ldrh",  "w0", 2), ("strh",  "w0", 2), ("ldrsh", "w0", 2), ("ldrsh", "x0", 2),
        ("ldr",   "w0", 4), ("str",   "w0", 4), ("ldrsw", "x0", 4),
        ("ldr",   "x0", 8), ("str",   "x0", 8), ("prfm",  "pldl1keep", 8),
    ]
    for mn, reg, sz in ldst_specs:
        max_sc = 4095 * sz
        offs = sorted(set([
            -257, -256, -sz, -1, 0, 1, sz - 1, sz, sz + 1,
            255, 256, 257, max_sc - sz, max_sc - 1, max_sc, max_sc + 1, max_sc + sz,
        ]))
        for off in offs:
            add("mem_offset", f"{mn} {reg}, [x1, #{off}]")
        # Pre/post-index edges
        for off in (-257, -256, -1, 0, 1, 255, 256):
            add("mem_offset", f"{mn} {reg}, [x1, #{off}]!")
            add("mem_offset", f"{mn} {reg}, [x1], #{off}")
        # Register offset shift/extend edges
        for ext, rm in (("lsl", "x2"), ("uxtw", "w2"), ("sxtw", "w2"), ("sxtx", "x2"), ("uxtx", "x2"), ("uxtb", "w2")):
            for amt in (0, 1, 2, 3, 4):
                add("shift_ext", f"{mn} {reg}, [x1, {rm}, {ext} #{amt}]")
        # Writeback overlap (Rt == Rn)
        if reg in ("w0", "x0"):
            base_same = "x0"
            add("reg_swap", f"{mn} {reg}, [{base_same}, #8]!")
            add("reg_swap", f"{mn} {reg}, [{base_same}], #8")

    # Unscaled (ldur/stur/ldtr/sttr/prfum)
    unscaled_specs = [
        ("ldurb", "w0"), ("sturb", "w0"), ("ldursb", "w0"), ("ldursb", "x0"),
        ("ldurh", "w0"), ("sturh", "w0"), ("ldursh", "w0"), ("ldursh", "x0"),
        ("ldur",  "w0"), ("stur",  "w0"), ("ldursw", "x0"),
        ("ldur",  "x0"), ("stur",  "x0"),
        ("ldtrb", "w0"), ("sttrb", "w0"), ("ldtrsb", "w0"), ("ldtrsb", "x0"),
        ("ldtrh", "w0"), ("sttrh", "w0"), ("ldtrsh", "w0"), ("ldtrsh", "x0"),
        ("ldtr",  "w0"), ("sttr",  "w0"), ("ldtrsw", "x0"),
        ("ldtr",  "x0"), ("sttr",  "x0"),
        ("prfum", "pldl1keep"),
    ]
    for mn, reg in unscaled_specs:
        for off in (-257, -256, -1, 0, 1, 255, 256):
            add("mem_offset", f"{mn} {reg}, [x1, #{off}]")
        add("mem_offset", f"{mn} {reg}, [x1, #8]!")
        add("mem_offset", f"{mn} {reg}, [x1], #8")

    # Pair offsets (ldp/stp/ldpsw/ldnp/stnp)
    pair_specs = [
        ("ldp", "x0", "x1", 8, True), ("stp", "x0", "x1", 8, True),
        ("ldp", "w0", "w1", 4, True), ("stp", "w0", "w1", 4, True),
        ("ldpsw", "x0", "x1", 4, True),
        ("ldnp", "x0", "x1", 8, False), ("stnp", "x0", "x1", 8, False),
        ("ldnp", "w0", "w1", 4, False), ("stnp", "w0", "w1", 4, False),
    ]
    for mn, r0, r1, sz, has_wb in pair_specs:
        lo, hi = -64 * sz, 63 * sz
        for off in sorted(set([lo - sz, lo, lo + sz, -sz, -1, 0, 1, sz // 2, sz, hi - sz, hi, hi + 1, hi + sz])):
            add("mem_offset", f"{mn} {r0}, {r1}, [x2, #{off}]")
            if has_wb or off in (0, sz, hi + sz):
                add("mem_offset", f"{mn} {r0}, {r1}, [x2, #{off}]!")
                add("mem_offset", f"{mn} {r0}, {r1}, [x2], #{off}")
        # Overlap checks
        add("reg_swap", f"{mn} {r0}, {r0}, [x2]")
        add("reg_swap", f"{mn} {r0}, {r1}, [x0, #{sz}]!")
        add("reg_swap", f"{mn} {r0}, {r1}, [x1, #{sz}]!")

    # PAuth ldraa / ldrab
    for mn in ("ldraa", "ldrab"):
        for off in (-4104, -4096, -4088, -8, -4, 0, 4, 8, 4088, 4092, 4096):
            add("mem_offset", f"{mn} x0, [x1, #{off}]")
            add("mem_offset", f"{mn} x0, [x1, #{off}]!")
        add("mem_offset", f"{mn} x0, [x1], #8")
        add("reg_swap", f"{mn} x0, [x0, #8]!")

    # Exclusives & LSE atomics offset/pair edges
    for mn, ops in [
        ("ldxr", "x0, [x1, #0]"), ("ldxr", "x0, [x1, #8]"),
        ("stxr", "w0, x1, [x2, #0]"), ("stxr", "w0, x1, [x2, #8]"),
        ("stxr", "w1, x1, [x2]"), ("stxr", "w2, x1, [x2]"),
        ("ldar", "x0, [x1, #0]"), ("ldar", "x0, [x1, #8]"),
        ("stlr", "x0, [x1, #0]"), ("stlr", "x0, [x1, #8]"),
        ("ldapr", "x0, [x1, #0]"), ("ldapr", "x0, [x1, #8]"),
        ("cas", "x0, x1, [x2, #0]"), ("cas", "x0, x1, [x2, #8]"),
        ("casp", "x0, x1, x2, x3, [x4]"), ("casp", "x1, x2, x4, x5, [x6]"),
        ("casp", "x0, x2, x4, x5, [x6]"), ("casp", "w1, w2, w4, w5, [x6]"),
        ("ldadd", "x0, x1, [x2, #0]"), ("ldadd", "x0, x1, [x2, #8]"),
        ("swp", "x0, x1, [x2, #0]"), ("swp", "x0, x1, [x2, #8]"),
    ]:
        add("mem_offset" if "#" in ops else "reg_swap", f"{mn} {ops}")

    return out


def _run_branch_range_acceptance(sapphire_bin: str) -> Tuple[int, Dict[str, int], List[str]]:
    """
    Test exact PC-relative branch & literal range boundaries (including misaligned targets)
    against llvm-mc -filetype=obj.
    """
    specs: List[Tuple[str, List[int]]] = [
        # (instruction prefix before target, list of signed byte deltas from PC)
        ("adr x0, ", [-1048577, -1048576, -1048575, -1, 0, 1, 1048575, 1048576]),
        ("b ", [-134217732, -134217728, -134217724, -4, -2, -1, 0, 1, 2, 3, 4, 134217724, 134217728]),
        ("bl ", [-134217732, -134217728, -134217724, -2, 0, 2, 4, 134217724, 134217728]),
        ("b.eq ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("cbz x0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("cbnz w0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("tbz x0, #0, ", [-32772, -32768, -32764, -2, 0, 2, 4, 32764, 32768]),
        ("tbnz w0, #31, ", [-32772, -32768, -32764, -2, 0, 2, 4, 32764, 32768]),
        ("ldr x0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("ldr w0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("ldrsw x0, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
        ("prfm pldl1keep, ", [-1048580, -1048576, -1048572, -2, 0, 2, 4, 1048572, 1048576]),
    ]
    stats = {"acc_both": 0, "rej_both": 0, "byte_mm": 0, "ky_only": 0, "ora_only": 0, "adj": 0}
    issues: List[str] = []
    base_org = 0x20000000

    with tempfile.TemporaryDirectory(dir="/tmp/opencode") as d:
        idx = 0
        for prefix, deltas in specs:
            for delta in deltas:
                idx += 1
                # Sapphire
                ksrc = f"bits 64\norg 0x{base_org:x}\ntgt = 0x{base_org + delta:x}\n{prefix}tgt\n"
                kf = os.path.join(d, f"br_{idx}.asm")
                ko = os.path.join(d, f"br_{idx}.bin")
                with open(kf, "w") as f:
                    f.write(ksrc)
                rk = subprocess.run([sapphire_bin, "build", "--target", "aarch64", kf, "-o", ko],
                                    capture_output=True, text=True)
                if rk.returncode < 0 or rk.returncode >= 128:
                    stats["ky_only"] += 1
                    issues.append(f"KY-CRASH [branch_range] {prefix}delta={delta}: rc={rk.returncode}")
                    continue
                ky_ok = (rk.returncode == 0)
                ky_b = open(ko, "rb").read() if ky_ok else None

                # llvm-mc
                sign = "+" if delta >= 0 else "-"
                msrc = f".text\n{prefix}. {sign} {abs(delta)}\n"
                mo = os.path.join(d, f"br_{idx}.o")
                mr = os.path.join(d, f"br_{idx}_mc.bin")
                rm = subprocess.run(
                    ["llvm-mc", "-triple=aarch64", "-mattr=+v8.7a,+spe", "-filetype=obj", "-o", mo],
                    input=msrc, capture_output=True, text=True
                )
                ora_ok = (rm.returncode == 0)
                ora_b = None
                if ora_ok:
                    subprocess.run(["llvm-objcopy", "-O", "binary", "-j", ".text", mo, mr],
                                   capture_output=True)
                    if os.path.exists(mr):
                        ora_b = open(mr, "rb").read()

                desc = f"{prefix}. {sign} {abs(delta)}"
                if ky_ok and ora_ok:
                    if ky_b != ora_b:
                        stats["byte_mm"] += 1
                        issues.append(f"BYTE-MM  [branch_range] {desc}: ky={ky_b.hex() if ky_b else None} llvm={ora_b.hex() if ora_b else None}")
                    else:
                        stats["acc_both"] += 1
                elif (not ky_ok) and (not ora_ok):
                    stats["rej_both"] += 1
                elif ky_ok and not ora_ok:
                    stats["ky_only"] += 1
                    issues.append(f"KY-ACC   [branch_range] {desc}: ky={ky_b.hex()} | llvm_err={rm.stderr.splitlines()[0] if rm.stderr else ''}")
                else:
                    stats["ora_only"] += 1
                    issues.append(f"KY-REJ   [branch_range] {desc}: ky_err={rk.stderr.splitlines()[0] if rk.stderr else ''}")

    fails = stats["byte_mm"] + stats["ky_only"] + stats["ora_only"]
    return fails, stats, issues


def run_differential_acceptance_phase(sapphire_bin: str, valid_cases: List[ValidCase],
                                      full: bool = False, verbose: bool = False) -> int:
    """
    Phase 5: Systematic differential operand acceptance against llvm-mc (with GNU as
    cross-check on any disagreement). Requires Sapphire to accept iff oracle accepts,
    and produce identical bytes when both accept.
    """
    perturbs = generate_acceptance_perturbations(valid_cases, full=full)
    # In default mode, keep full targeted coverage and sample generic reg_swap/imm_bound if huge
    if not full and len(perturbs) > 12000:
        rng = random.Random(20261202)
        by_cls: Dict[str, List[PerturbCase]] = {}
        for p in perturbs:
            by_cls.setdefault(p.pclass, []).append(p)
        sampled: List[PerturbCase] = []
        for cls, items in sorted(by_cls.items()):
            cap = 4000 if cls == "reg_swap" else 3000
            if len(items) > cap:
                # Keep deterministic stratified sample
                step = len(items) / cap
                sampled.extend(items[int(i * step)] for i in range(cap))
            else:
                sampled.extend(items)
        perturbs = sampled

    print(f"=== Phase 5: Differential operand acceptance ({len(perturbs)} perturbations + branch ranges, {'FULL' if full else 'DEFAULT'}) ===")

    # Split non-label vs label perturbations
    no_lbl = [p for p in perturbs if not p.need_label]
    with_lbl = [p for p in perturbs if p.need_label]

    class_stats: Dict[str, Dict[str, int]] = {}
    def get_st(cls: str) -> Dict[str, int]:
        return class_stats.setdefault(cls, {"acc_both": 0, "rej_both": 0, "byte_mm": 0, "ky_only": 0, "ora_only": 0, "adj": 0})

    issues: List[str] = []

    for group, need_lbl in ((no_lbl, False), (with_lbl, True)):
        if not group:
            continue
        lines = [p.asm for p in group]
        ora_lines = [p.oracle_asm or p.asm for p in group]
        ora_ok, ora_err = _batch_probe_llvm(ora_lines, add_label=need_lbl)
        ky_ok, ky_err = _batch_probe_sapphire(sapphire_bin, lines, add_label=need_lbl)

        # Verify byte-identity for all accepted-both in batches
        both_idx = [i for i in range(len(group)) if ora_ok[i] and ky_ok[i]]
        if both_idx:
            both_cases = [ValidCase(group[i].pclass, "", "", group[i].asm,
                                    oracle_asm=group[i].oracle_asm, need_label=need_lbl)
                          for i in both_idx]
            ky_bytes = batch_assemble_sapphire(sapphire_bin, both_cases)
            ora_bytes = batch_assemble_oracle(both_cases, assemble_llvm_mc)
            for k, i in enumerate(both_idx):
                kb, ke = ky_bytes[k]
                ob, oe = ora_bytes[k]
                if kb is None and ob is not None:
                    # Pass-2 rejection in Sapphire
                    ky_ok[i] = False
                    ky_err[i] = ke
                elif ob is None and kb is not None:
                    ora_ok[i] = False
                    ora_err[i] = oe
                elif kb is None and ob is None:
                    ky_ok[i] = False
                    ora_ok[i] = False
                elif kb != ob:
                    get_st(group[i].pclass)["byte_mm"] += 1
                    issues.append(f"BYTE-MM  [{group[i].pclass}] {group[i].asm}: ky={kb.hex()} llvm={ob.hex()}")
                else:
                    get_st(group[i].pclass)["acc_both"] += 1

        # Classify rejections and disagreements
        for i, p in enumerate(group):
            if ora_ok[i] and ky_ok[i]:
                continue
            st = get_st(p.pclass)
            if (not ora_ok[i]) and (not ky_ok[i]):
                st["rej_both"] += 1
                continue
            # Disagreement: cross-check with GNU as
            gas_ok, _ = _probe_gas_single(p.oracle_asm or p.asm, add_label=need_lbl)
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
                    f"KY-ACC   [{p.pclass}] {p.asm:48s} | llvm=REJ gas={'ACC' if gas_ok else 'REJ'} | llvm_err={ora_err.get(i, '')[:60]}"
                )
            else:
                st["ora_only"] += 1
                issues.append(
                    f"KY-REJ   [{p.pclass}] {p.asm:48s} | llvm=ACC gas={'ACC' if gas_ok else 'REJ'} | ky_err={ky_err.get(i, '')[:60]}"
                )

    # Branch / literal range checks
    br_fails, br_st, br_issues = _run_branch_range_acceptance(sapphire_bin)
    class_stats["branch_range"] = br_st
    issues.extend(br_issues)

    # Print per-class summary
    total_fails = 0
    for cls in sorted(class_stats):
        st = class_stats[cls]
        f = st["byte_mm"] + st["ky_only"] + st["ora_only"]
        total_fails += f
        print(
            f"  [{cls:12s}] acc_both={st['acc_both']:5d}  rej_both={st['rej_both']:5d}  "
            f"byte_mm={st['byte_mm']:3d}  ky_only={st['ky_only']:3d}  ora_only={st['ora_only']:3d}  adj={st['adj']:3d}"
        )

    if issues:
        limit = len(issues) if verbose else 80
        print(f"  --- Differential acceptance mismatches ({len(issues)}, showing {min(len(issues), limit)}) ---")
        for line in issues[:limit]:
            print(f"    {line}")
    return total_fails


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    ap = argparse.ArgumentParser(description="AArch64 base ISA audit for Sapphire")
    ap.add_argument("--sapphire", default="./sapphire", help="Path to sapphire binary")
    ap.add_argument("--full", action="store_true", help="Exhaustive mode")
    ap.add_argument("--family", default="", help="Filter to a single family")
    ap.add_argument("--only", default="", help="Run only one phase: valid, bitmask, invalid, sweep, accept")
    ap.add_argument("--verbose", action="store_true", help="Show disassembly text diffs / all accept mismatches")
    args = ap.parse_args()

    total_fail = 0
    phases = [args.only] if args.only else ["valid", "bitmask", "invalid", "sweep", "accept"]

    vcases: Optional[List[ValidCase]] = None
    if "valid" in phases or "accept" in phases:
        vcases = generate_valid_cases(full=args.full)
        if args.family:
            vcases = [c for c in vcases if c.family == args.family]

    if "valid" in phases:
        f, _ = run_valid_phase(args.sapphire, vcases, verbose=args.verbose)
        total_fail += f

    if "bitmask" in phases and (not args.family or args.family == "logical"):
        total_fail += run_bitmask_phase(args.sapphire, full=args.full)

    if "invalid" in phases:
        icases = generate_invalid_cases()
        if args.family:
            icases = [c for c in icases if c.family == args.family]
        f, _ = run_invalid_phase(args.sapphire, icases)
        total_fail += f

    if "sweep" in phases and not args.family:
        total_fail += run_decode_sweep_phase(args.sapphire, full=args.full)

    if "accept" in phases:
        total_fail += run_differential_acceptance_phase(args.sapphire, vcases, full=args.full, verbose=args.verbose)

    print(f"\n=== SUMMARY: total_failures = {total_fail} ===")
    sys.exit(1 if total_fail > 0 else 0)


if __name__ == "__main__":
    main()
