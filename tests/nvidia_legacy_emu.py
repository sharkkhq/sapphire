#!/usr/bin/env python3
"""Independent NVIDIA Pre-Volta 64-Bit SASS Decoder, Static Silicon Linter & 32-Lane CRS Warp Emulator.

Supports all three pre-Volta 64-bit binary ISAs:
  - SM30 (Kepler A: GK104/106/107)      — 6-bit GPRs (RZ=63),  7+1 64B bundles [4..60]
  - SM32..37 (Kepler B: GK20A/110/208)  — 8-bit GPRs (RZ=255), 7+1 64B bundles [2..58]
  - SM50..62 (Maxwell & Pascal)         — 8-bit GPRs (RZ=255), 3+1 32B bundles (21b/slot)

Cross-calibrated directly against Mesa NAK (sm20.rs, sm32.rs, sm50.rs, sm30_instr_latencies.rs).
"""

import math
import struct

MASK32 = 0xFFFFFFFF
MASK64 = 0xFFFFFFFFFFFFFFFF


def bits(val, lo, hi):
    """Extract inclusive bitfield [hi:lo] (note: lo <= hi)."""
    return (val >> lo) & ((1 << (hi - lo + 1)) - 1)


def sext(val, width):
    sign = 1 << (width - 1)
    val &= (1 << width) - 1
    return val - (1 << width) if (val & sign) else val


def u32_to_f32(u):
    return struct.unpack("<f", struct.pack("<I", u & MASK32))[0]


def f32_to_u32(f):
    try:
        return struct.unpack("<I", struct.pack("<f", f))[0]
    except OverflowError:
        return 0x7F800000 if f > 0 else 0xFF800000


def f16_to_f32_bits(h):
    return f32_to_u32(struct.unpack("<e", struct.pack("<H", h & 0xFFFF))[0])


def f32_to_f16_bits(u):
    f = u32_to_f32(u)
    try:
        return struct.unpack("<H", struct.pack("<e", f))[0]
    except OverflowError:
        return 0x7C00 if f > 0 else 0xFC00


def isa_of_sm(sm):
    if sm == 30:
        return "sm30"
    if 32 <= sm <= 37:
        return "sm35"
    if 50 <= sm <= 62:
        return "sm50"
    raise ValueError(f"Unsupported pre-Volta SM {sm}")


def decode_sched(code, off, sm):
    """Extract scheduling control info for instruction at byte offset `off`."""
    isa = isa_of_sm(sm)
    if isa == "sm50":
        assert off % 32 != 0, f"Offset 0x{off:x} points at SM50 SCHI header!"
        hdr_off = (off // 32) * 32
        slot = (off - hdr_off) // 8 - 1
        hdr = struct.unpack_from("<Q", code, hdr_off)[0]
        assert (hdr >> 63) == 0, f"SM50 SCHI bit 63 set at 0x{hdr_off:x}"
        ctrl = (hdr >> (slot * 21)) & 0x1FFFFF
        return {
            "stall": bits(ctrl, 0, 3),
            "yield": bits(ctrl, 4, 4),
            "wr_bar": bits(ctrl, 5, 7),
            "rd_bar": bits(ctrl, 8, 10),
            "wt_mask": bits(ctrl, 11, 16),
            "reuse": bits(ctrl, 17, 20),
            "raw": ctrl,
        }
    else:
        assert off % 64 != 0, f"Offset 0x{off:x} points at Kepler SCHI header!"
        hdr_off = (off // 64) * 64
        slot = (off - hdr_off) // 8 - 1
        hdr = struct.unpack_from("<Q", code, hdr_off)[0]
        if isa == "sm30":
            assert bits(hdr, 0, 3) == 0x7 and bits(hdr, 60, 63) == 0x2, f"Bad SM30 SCHI 0x{hdr:016x}"
            sb = (hdr >> (4 + slot * 8)) & 0xFF
        else:
            assert bits(hdr, 0, 1) == 0x0 and bits(hdr, 58, 63) == 0x2, f"Bad SM35 SCHI 0x{hdr:016x}"
            sb = (hdr >> (2 + slot * 8)) & 0xFF
        return {"sched_byte": sb, "delay": (sb & 0x1F) + 1 if (sb & 0xE0) == 0x20 else 0, "raw": sb}


def decode_insn(code, off, sm):
    """Decode one 64-bit SASS instruction at `off` into a canonical dict."""
    w = struct.unpack_from("<Q", code, off)[0]
    isa = isa_of_sm(sm)
    sched = decode_sched(code, off, sm)

    if isa == "sm30":
        return _decode_sm30(w, off, sched)
    elif isa == "sm35":
        return _decode_sm35(w, off, sched)
    else:
        return _decode_sm50(w, off, sm, sched)


def _decode_sm30(w, off, sched):
    unit = bits(w, 0, 2)
    opc = bits(w, 58, 63)
    pred = bits(w, 10, 12)
    pinv = bits(w, 13, 13)
    dst = bits(w, 14, 19)
    s0 = bits(w, 20, 25)
    s1 = bits(w, 26, 31)
    form = bits(w, 46, 47)
    base = {"off": off, "w": w, "pred": pred, "pinv": pinv, "sched": sched, "rz": 63, "isa": "sm30"}

    if unit == 4 and opc == 0x10:
        if bits(w, 4, 4):
            return {**base, "mnem": "SYNC"}
        return {**base, "mnem": "NOP"}
    if unit == 7 and opc == 0x20:
        return {**base, "mnem": "EXIT"}
    if unit == 7 and opc == 0x10:
        return {**base, "mnem": "BRA", "target": off + 8 + sext(bits(w, 26, 49), 24)}
    if unit == 7 and opc == 0x18:
        return {**base, "mnem": "SSY", "target": off + 8 + sext(bits(w, 26, 49), 24)}
    if unit == 7 and opc == 0x1A:
        return {**base, "mnem": "PBK", "target": off + 8 + sext(bits(w, 26, 49), 24)}
    if unit == 7 and opc == 0x2A:
        return {**base, "mnem": "BRK"}
    if unit == 4 and opc == 0x14:
        return {**base, "mnem": "BAR"}
    if unit == 5 and opc == 0x38:
        return {**base, "mnem": "MEMBAR", "scope": bits(w, 5, 6)}
    if unit == 6 and opc == 0x3C:
        return {**base, "mnem": "TEXDEPBAR", "left": bits(w, 26, 31)}
    if unit == 4 and opc == 0x0B:
        return {**base, "mnem": "S2R", "dst": dst, "sr": bits(w, 26, 35)}
    if unit == 4 and opc == 0x0A:
        quad = bits(w, 5, 8)
        if form == 1:
            return {**base, "mnem": "MOV_CB0", "dst": dst, "cb_off": bits(w, 26, 41), "quad": quad}
        return {**base, "mnem": "MOV_REG", "dst": dst, "src": s1, "quad": quad}
    if unit == 2 and opc == 0x06:
        return {**base, "mnem": "MOV32I", "dst": dst, "imm": bits(w, 26, 57), "quad": bits(w, 5, 8)}
    if unit == 2 and (opc in (0x02, 0x03)):
        return {**base, "mnem": "IADD32I", "dst": dst, "s0": s0, "imm": bits(w, 26, 57)}
    if unit == 3 and opc == 0x12:
        cc = bits(w, 48, 48)
        x = bits(w, 6, 6)
        neg1 = bits(w, 8, 8)
        if form == 1:
            return {**base, "mnem": "IADD_CB0", "dst": dst, "s0": s0, "cb_off": bits(w, 26, 41), "cc": cc, "x": x}
        return {**base, "mnem": "IADD", "dst": dst, "s0": s0, "s1": s1, "neg1": neg1, "cc": cc, "x": x}
    if unit == 3 and opc == 0x14:
        return {**base, "mnem": "IMUL", "dst": dst, "s0": s0, "s1": s1}
    if unit == 2 and opc == 0x0E:
        return {**base, "mnem": "LOP32I", "dst": dst, "s0": s0, "imm": bits(w, 26, 57), "op": bits(w, 6, 7)}
    if unit == 3 and opc == 0x1A:
        return {**base, "mnem": "LOP", "dst": dst, "s0": s0, "s1": s1, "op": bits(w, 6, 7)}
    if unit == 3 and opc == 0x18:
        return {**base, "mnem": "SHL", "dst": dst, "s0": s0, "s1": s1, "is_imm": form == 3}
    if unit == 3 and opc == 0x16:
        return {**base, "mnem": "SHR", "dst": dst, "s0": s0, "s1": s1, "is_imm": form == 3, "signed": bits(w, 5, 5)}
    if unit == 4 and opc == 0x09:
        return {**base, "mnem": "PRMT", "dst": dst, "s0": s0, "s1": bits(w, 49, 54), "sel": bits(w, 26, 41)}
    if unit == 3 and opc == 0x02:
        return {**base, "mnem": "IMNMX", "dst": dst, "s0": s0, "s1": s1, "is_max": bits(w, 52, 52), "signed": bits(w, 5, 5)}
    if unit == 3 and opc == 0x06:
        return {**base, "mnem": "ISETP", "pdst": bits(w, 17, 19), "s0": s0, "s1": s1, "cmp": bits(w, 55, 57), "signed": bits(w, 5, 5)}
    if unit == 0 and opc == 0x08:
        return {**base, "mnem": "FSETP", "pdst": bits(w, 17, 19), "s0": s0, "s1": s1, "cmp": bits(w, 55, 58)}
    if unit == 4 and opc == 0x08:
        return {**base, "mnem": "SEL", "dst": dst, "s0": s0, "s1": bits(w, 26, 44) if form == 3 else s1, "is_imm": form == 3, "cpred": bits(w, 49, 51), "cinv": bits(w, 52, 52)}
    if unit == 0 and opc == 0x14:
        return {**base, "mnem": "FADD", "dst": dst, "s0": s0, "s1": s1, "abs0": bits(w, 7, 7), "neg1": bits(w, 8, 8), "neg0": bits(w, 9, 9), "sat": bits(w, 49, 49)}
    if unit == 0 and opc == 0x16:
        return {**base, "mnem": "FMUL", "dst": dst, "s0": s0, "s1": s1}
    if unit == 0 and opc == 0x0C:
        return {**base, "mnem": "FFMA", "dst": dst, "s0": s0, "s1": s1, "s2": bits(w, 49, 54), "neg_ab": bits(w, 9, 9)}
    if unit == 0 and opc == 0x02:
        return {**base, "mnem": "FMNMX", "dst": dst, "s0": s0, "s1": s1, "is_max": bits(w, 52, 52)}
    if unit == 0 and opc == 0x18:
        return {**base, "mnem": "RRO", "dst": dst, "src": s1, "op": bits(w, 5, 5)}
    if unit == 0 and opc == 0x32:
        return {**base, "mnem": "MUFU", "dst": dst, "src": s0, "op": bits(w, 26, 29)}
    if unit == 4 and opc == 0x04:
        return {**base, "mnem": "F2F", "dst": dst, "src": s1, "dst_sz": bits(w, 20, 21), "src_sz": bits(w, 23, 24), "rnd": bits(w, 49, 50), "int_rnd": bits(w, 7, 7), "hi": bits(w, 56, 56)}
    if unit == 4 and opc == 0x05:
        return {**base, "mnem": "F2I", "dst": dst, "src": s1, "signed": bits(w, 7, 7), "rnd": bits(w, 49, 50)}
    if unit == 4 and opc == 0x06:
        return {**base, "mnem": "I2F", "dst": dst, "src": s1, "signed": bits(w, 9, 9)}
    if unit == 5 and opc == 0x21:
        return {**base, "mnem": "LDG", "dst": dst, "addr": s0, "cop": bits(w, 8, 9)}
    if unit == 5 and opc == 0x25:
        return {**base, "mnem": "STG", "data": dst, "addr": s0, "cop": bits(w, 8, 9)}
    if unit == 5 and opc == 0x30 and bits(w, 56, 56):
        return {**base, "mnem": "LDS", "dst": dst, "addr": s0}
    if unit == 5 and opc == 0x32 and bits(w, 56, 56):
        return {**base, "mnem": "STS", "data": dst, "addr": s0}
    if unit == 5 and (opc in (0x15, 0x1D)):
        op = bits(w, 5, 8)
        typ = bits(w, 9, 9) | (bits(w, 59, 61) << 1)
        return {**base, "mnem": "ATOM", "dst": bits(w, 43, 48), "addr": s0, "data": dst, "op": op, "typ": typ, "cas_hi": bits(w, 49, 54)}
    if unit == 0 and opc == 0x30:
        return {**base, "mnem": "IPA", "dst": dst, "attr": bits(w, 32, 41)}
    if unit == 5 and (opc in (0x22, 0x23)):
        return {**base, "mnem": "SHFL", "dst": dst, "src": s0, "lane": bits(w, 26, 30), "c": bits(w, 42, 54), "op": bits(w, 55, 56)}
    if unit == 6 and opc == 0x20:
        return {**base, "mnem": "TEX", "dst": dst, "s0": s0, "s1": s1}
    raise ValueError(f"Unknown SM30 insn at 0x{off:x}: 0x{w:016x} (unit={unit} opc=0x{opc:02x})")


def _decode_sm35(w, off, sched):
    fu = bits(w, 0, 1)
    opc = bits(w, 52, 63)
    pred = bits(w, 18, 20)
    pinv = bits(w, 21, 21)
    dst = bits(w, 2, 9)
    s0 = bits(w, 10, 17)
    s1 = bits(w, 23, 30)
    base = {"off": off, "w": w, "pred": pred, "pinv": pinv, "sched": sched, "rz": 255, "isa": "sm35"}

    if fu == 2 and opc == 0x858:
        if bits(w, 22, 22):
            return {**base, "mnem": "SYNC"}
        return {**base, "mnem": "NOP"}
    if fu == 0 and opc == 0x180:
        return {**base, "mnem": "EXIT"}
    if fu == 0 and opc == 0x120:
        return {**base, "mnem": "BRA", "target": off + 8 + sext(bits(w, 23, 46), 24)}
    if fu == 0 and opc == 0x148:
        return {**base, "mnem": "SSY", "target": off + 8 + sext(bits(w, 23, 46), 24)}
    if fu == 0 and opc == 0x150:
        return {**base, "mnem": "PBK", "target": off + 8 + sext(bits(w, 23, 46), 24)}
    if fu == 0 and opc == 0x1A0:
        return {**base, "mnem": "BRK"}
    if fu == 2 and opc == 0x854:
        return {**base, "mnem": "BAR"}
    if fu == 2 and opc == 0x7CC:
        return {**base, "mnem": "MEMBAR", "scope": bits(w, 10, 11)}
    if fu == 2 and opc == 0x770:
        return {**base, "mnem": "TEXDEPBAR", "left": bits(w, 23, 28)}
    if fu == 2 and opc == 0x864:
        return {**base, "mnem": "S2R", "dst": dst, "sr": s1}
    if fu == 2 and opc == 0xE4C:
        return {**base, "mnem": "MOV_REG", "dst": dst, "src": s1, "quad": bits(w, 42, 45)}
    if fu == 2 and opc == 0x64C:
        return {**base, "mnem": "MOV_CB0", "dst": dst, "cb_off": bits(w, 23, 36) << 2, "quad": bits(w, 42, 45)}
    if fu == 2 and (opc & 0xFF8) == 0x740:
        return {**base, "mnem": "MOV32I", "dst": dst, "imm": bits(w, 23, 54), "quad": bits(w, 14, 17)}
    if fu == 1 and (opc & 0xFF8) == 0x400:
        return {**base, "mnem": "IADD32I", "dst": dst, "s0": s0, "imm": bits(w, 23, 54)}
    if fu == 2 and opc == 0x608:
        return {**base, "mnem": "IADD_CB0", "dst": dst, "s0": s0, "cb_off": bits(w, 23, 36) << 2, "cc": bits(w, 50, 50), "x": bits(w, 46, 46)}
    if fu == 2 and opc == 0xE08:
        return {**base, "mnem": "IADD", "dst": dst, "s0": s0, "s1": s1, "neg1": bits(w, 51, 51), "cc": bits(w, 50, 50), "x": bits(w, 46, 46)}
    if fu == 2 and opc == 0xE1C:
        return {**base, "mnem": "IMUL", "dst": dst, "s0": s0, "s1": s1}
    if fu == 0 and (opc & 0xFC0) == 0x200:
        return {**base, "mnem": "LOP32I", "dst": dst, "s0": s0, "imm": bits(w, 23, 54), "op": bits(w, 56, 57)}
    if fu == 2 and opc == 0xE20:
        return {**base, "mnem": "LOP", "dst": dst, "s0": s0, "s1": s1, "op": bits(w, 44, 45)}
    if fu == 1 and opc == 0xC24:
        return {**base, "mnem": "SHL", "dst": dst, "s0": s0, "s1": s1, "is_imm": True}
    if fu == 2 and opc == 0xE24:
        return {**base, "mnem": "SHL", "dst": dst, "s0": s0, "s1": s1, "is_imm": False}
    if fu == 1 and opc == 0xC14:
        return {**base, "mnem": "SHR", "dst": dst, "s0": s0, "s1": s1, "is_imm": True, "signed": bits(w, 51, 51)}
    if fu == 2 and opc == 0xE14:
        return {**base, "mnem": "SHR", "dst": dst, "s0": s0, "s1": s1, "is_imm": False, "signed": bits(w, 51, 51)}
    if fu == 1 and opc == 0xB60:
        return {**base, "mnem": "PRMT", "dst": dst, "s0": s0, "s1": bits(w, 42, 49), "sel": bits(w, 23, 38)}
    if fu == 2 and opc == 0xE10:
        return {**base, "mnem": "IMNMX", "dst": dst, "s0": s0, "s1": s1, "is_max": bits(w, 45, 45), "signed": bits(w, 51, 51)}
    if fu == 2 and (opc & 0xFF8) == 0xDB0:
        return {**base, "mnem": "ISETP", "pdst": bits(w, 5, 7), "s0": s0, "s1": s1, "cmp": bits(w, 52, 54), "signed": bits(w, 51, 51)}
    if fu == 2 and (opc & 0xFF8) == 0xDD8:
        return {**base, "mnem": "FSETP", "pdst": bits(w, 5, 7), "s0": s0, "s1": s1, "cmp": bits(w, 51, 54)}
    if fu == 1 and opc == 0xC50:
        return {**base, "mnem": "SEL", "dst": dst, "s0": s0, "s1": bits(w, 23, 41), "is_imm": True, "cpred": bits(w, 42, 44), "cinv": bits(w, 45, 45)}
    if fu == 2 and opc == 0xE50:
        return {**base, "mnem": "SEL", "dst": dst, "s0": s0, "s1": s1, "is_imm": False, "cpred": bits(w, 42, 44), "cinv": bits(w, 45, 45)}
    if fu == 2 and (opc & 0xFFD) == 0xE2C:
        return {**base, "mnem": "FADD", "dst": dst, "s0": s0, "s1": s1, "neg1": bits(w, 48, 48), "abs0": bits(w, 49, 49), "neg0": bits(w, 51, 51), "sat": bits(w, 53, 53)}
    if fu == 2 and opc == 0xE34:
        return {**base, "mnem": "FMUL", "dst": dst, "s0": s0, "s1": s1}
    if fu == 2 and opc == 0xCC0:
        return {**base, "mnem": "FFMA", "dst": dst, "s0": s0, "s1": s1, "s2": bits(w, 42, 49), "neg_ab": bits(w, 51, 51)}
    if fu == 2 and opc == 0xE30:
        return {**base, "mnem": "FMNMX", "dst": dst, "s0": s0, "s1": s1, "is_max": bits(w, 45, 45)}
    if fu == 2 and opc == 0xE48:
        return {**base, "mnem": "RRO", "dst": dst, "src": s1, "op": bits(w, 42, 42)}
    if fu == 2 and opc == 0x840:
        return {**base, "mnem": "MUFU", "dst": dst, "src": s0, "op": bits(w, 23, 26)}
    if fu == 2 and opc == 0xE54:
        return {**base, "mnem": "F2F", "dst": dst, "src": s1, "dst_sz": bits(w, 10, 11), "src_sz": bits(w, 12, 13), "rnd": bits(w, 42, 43), "hi": bits(w, 44, 44), "int_rnd": bits(w, 45, 45)}
    if fu == 2 and opc == 0xE58:
        return {**base, "mnem": "F2I", "dst": dst, "src": s1, "signed": bits(w, 14, 14), "rnd": bits(w, 42, 43)}
    if fu == 2 and opc == 0xE5C:
        return {**base, "mnem": "I2F", "dst": dst, "src": s1, "signed": bits(w, 15, 15)}
    if fu == 0 and (opc & 0xE7F) == 0xC48:
        return {**base, "mnem": "LDG", "dst": dst, "addr": s0, "cop": bits(w, 59, 60)}
    if fu == 0 and (opc & 0xE7F) == 0xE48:
        return {**base, "mnem": "STG", "data": dst, "addr": s0, "cop": bits(w, 59, 60)}
    if fu == 2 and (opc & 0xFFC) == 0x7A4:
        return {**base, "mnem": "LDS", "dst": dst, "addr": s0}
    if fu == 2 and (opc & 0xFFC) == 0x7AC:
        return {**base, "mnem": "STS", "data": dst, "addr": s0}
    if fu == 2 and (opc & 0xF80) == 0x680:
        return {**base, "mnem": "ATOM", "dst": dst, "addr": s0, "data": s1, "op": bits(w, 55, 58), "typ": bits(w, 52, 54)}
    if fu == 2 and opc == 0x778:
        return {**base, "mnem": "ATOM", "dst": dst, "addr": s0, "data": s1, "op": 9, "typ": 0}
    if fu == 2 and (opc & 0xFF9) == 0x748:
        return {**base, "mnem": "IPA", "dst": dst, "attr": bits(w, 31, 41), "freq": bits(w, 53, 54)}
    if fu == 2 and (opc & 0xFFC) == 0x788:
        return {**base, "mnem": "SHFL", "dst": dst, "src": s0, "lane": bits(w, 23, 27), "c": bits(w, 37, 49), "op": bits(w, 33, 34)}
    if fu == 2 and opc == 0x7D8:
        return {**base, "mnem": "TEX", "dst": dst, "s0": s0, "s1": s1}
    raise ValueError(f"Unknown SM35 insn at 0x{off:x}: 0x{w:016x} (fu={fu} opc=0x{opc:03x})")


def _decode_sm50(w, off, sm, sched):
    opc = bits(w, 48, 63)
    pred = bits(w, 16, 18)
    pinv = bits(w, 19, 19)
    dst = bits(w, 0, 7)
    s0 = bits(w, 8, 15)
    s1 = bits(w, 20, 27)
    base = {"off": off, "w": w, "pred": pred, "pinv": pinv, "sched": sched, "rz": 255, "isa": "sm50", "sm": sm}

    if opc == 0x50B0:
        return {**base, "mnem": "NOP"}
    if opc == 0xE300:
        return {**base, "mnem": "EXIT"}
    if opc == 0xF0F8:
        return {**base, "mnem": "SYNC"}
    if opc == 0xE240:
        return {**base, "mnem": "BRA", "target": off + 8 + sext(bits(w, 20, 43), 24)}
    if opc == 0xE290:
        return {**base, "mnem": "SSY", "target": off + 8 + sext(bits(w, 20, 43), 24)}
    if opc == 0xE2A0:
        return {**base, "mnem": "PBK", "target": off + 8 + sext(bits(w, 20, 43), 24)}
    if opc == 0xE340:
        return {**base, "mnem": "BRK"}
    if opc == 0xF0A8:
        return {**base, "mnem": "BAR"}
    if opc == 0xEF98:
        return {**base, "mnem": "MEMBAR", "scope": bits(w, 8, 9)}
    if opc == 0xF0C8:
        return {**base, "mnem": "S2R", "dst": dst, "sr": s1}
    if opc == 0x5C98:
        return {**base, "mnem": "MOV_REG", "dst": dst, "src": s1, "quad": bits(w, 39, 42)}
    if opc == 0x4C98:
        return {**base, "mnem": "MOV_CB0", "dst": dst, "cb_off": bits(w, 20, 33) << 2, "quad": bits(w, 39, 42)}
    if (opc & 0xFFF0) == 0x0100:
        return {**base, "mnem": "MOV32I", "dst": dst, "imm": bits(w, 20, 51), "quad": bits(w, 12, 15)}
    if (opc & 0xFFF0) == 0x1C00:
        return {**base, "mnem": "IADD32I", "dst": dst, "s0": s0, "imm": bits(w, 20, 51)}
    if opc == 0x4C10:
        return {**base, "mnem": "IADD_CB0", "dst": dst, "s0": s0, "cb_off": bits(w, 20, 33) << 2, "cc": bits(w, 47, 47), "x": bits(w, 43, 43)}
    if (opc & 0xFFFC) == 0x5C10:
        return {**base, "mnem": "IADD", "dst": dst, "s0": s0, "s1": s1, "neg1": bits(w, 48, 48), "cc": bits(w, 47, 47), "x": bits(w, 43, 43)}
    if opc == 0x5C38:
        return {**base, "mnem": "IMUL", "dst": dst, "s0": s0, "s1": s1}
    if (opc & 0xFF00) == 0x0400:
        return {**base, "mnem": "LOP32I", "dst": dst, "s0": s0, "imm": bits(w, 20, 51), "op": bits(w, 53, 54)}
    if (opc & 0xFFF8) == 0x5C40:
        return {**base, "mnem": "LOP", "dst": dst, "s0": s0, "s1": s1, "op": bits(w, 41, 42)}
    if opc in (0x3848, 0x5C48):
        return {**base, "mnem": "SHL", "dst": dst, "s0": s0, "s1": s1, "is_imm": opc == 0x3848}
    if (opc & 0xFFFE) in (0x3828, 0x5C28):
        return {**base, "mnem": "SHR", "dst": dst, "s0": s0, "s1": s1, "is_imm": (opc & 0xFFFE) == 0x3828, "signed": bits(w, 48, 48)}
    if opc == 0x36C0:
        return {**base, "mnem": "PRMT", "dst": dst, "s0": s0, "s1": bits(w, 39, 46), "sel": bits(w, 20, 35)}
    if (opc & 0xFFFE) == 0x5C20:
        return {**base, "mnem": "IMNMX", "dst": dst, "s0": s0, "s1": s1, "is_max": bits(w, 42, 42), "signed": bits(w, 48, 48)}
    if (opc & 0xFFF0) == 0x5B60:
        return {**base, "mnem": "ISETP", "pdst": bits(w, 3, 5), "s0": s0, "s1": s1, "cmp": bits(w, 49, 51), "signed": bits(w, 48, 48)}
    if (opc & 0xFFF0) == 0x5BB0:
        return {**base, "mnem": "FSETP", "pdst": bits(w, 3, 5), "s0": s0, "s1": s1, "cmp": bits(w, 48, 51)}
    if opc in (0x38A0, 0x5CA0):
        return {**base, "mnem": "SEL", "dst": dst, "s0": s0, "s1": bits(w, 20, 38) if opc == 0x38A0 else s1, "is_imm": opc == 0x38A0, "cpred": bits(w, 39, 41), "cinv": bits(w, 42, 42)}
    if (opc & 0xFFF8) == 0x5C58:
        return {**base, "mnem": "FADD", "dst": dst, "s0": s0, "s1": s1, "neg1": bits(w, 45, 45), "abs0": bits(w, 46, 46), "neg0": bits(w, 48, 48), "sat": bits(w, 50, 50)}
    if opc == 0x5C68:
        return {**base, "mnem": "FMUL", "dst": dst, "s0": s0, "s1": s1}
    if (opc & 0xFFFE) == 0x5980:
        return {**base, "mnem": "FFMA", "dst": dst, "s0": s0, "s1": s1, "s2": bits(w, 39, 46), "neg_ab": bits(w, 48, 48)}
    if opc == 0x5C60:
        return {**base, "mnem": "FMNMX", "dst": dst, "s0": s0, "s1": s1, "is_max": bits(w, 42, 42)}
    if opc == 0x5C90:
        return {**base, "mnem": "RRO", "dst": dst, "src": s1, "op": bits(w, 39, 39)}
    if opc == 0x5080:
        return {**base, "mnem": "MUFU", "dst": dst, "src": s0, "op": bits(w, 20, 23)}
    if opc == 0x5CA8:
        return {**base, "mnem": "F2F", "dst": dst, "src": s1, "dst_sz": bits(w, 8, 9), "src_sz": bits(w, 10, 11), "rnd": bits(w, 39, 40), "hi": bits(w, 41, 41), "int_rnd": bits(w, 42, 42)}
    if opc == 0x5CB0:
        return {**base, "mnem": "F2I", "dst": dst, "src": s1, "signed": bits(w, 12, 12), "rnd": bits(w, 39, 40)}
    if opc == 0x5CB8:
        return {**base, "mnem": "I2F", "dst": dst, "src": s1, "signed": bits(w, 13, 13)}
    if opc == 0xEED4:
        return {**base, "mnem": "LDG", "dst": dst, "addr": s0}
    if opc == 0xEEDC:
        return {**base, "mnem": "STG", "data": dst, "addr": s0}
    if opc == 0xEF4C:
        return {**base, "mnem": "LDS", "dst": dst, "addr": s0}
    if opc == 0xEF5C:
        return {**base, "mnem": "STS", "data": dst, "addr": s0}
    if (opc & 0xFF00) == 0xED00:
        return {**base, "mnem": "ATOM", "dst": dst, "addr": s0, "data": s1, "op": bits(w, 52, 55), "typ": bits(w, 49, 51)}
    if opc == 0xEEF1:
        return {**base, "mnem": "ATOM", "dst": dst, "addr": s0, "data": s1, "op": 9, "typ": 0}
    if (opc & 0xFF3C) == 0xE000:
        return {**base, "mnem": "IPA", "dst": dst, "attr": bits(w, 28, 37), "freq": bits(w, 54, 55)}
    if (opc & 0xFFF8) == 0xEF10:
        return {**base, "mnem": "SHFL", "dst": dst, "src": s0, "lane": bits(w, 20, 24), "c": bits(w, 34, 46), "op": bits(w, 30, 31)}
    if opc == 0xDEB8:
        return {**base, "mnem": "TEX", "dst": dst, "s0": s0, "s1": s1}
    raise ValueError(f"Unknown SM50 insn at 0x{off:x}: 0x{w:016x} (opc=0x{opc:04x})")


def iter_insns(code, sm):
    isa = isa_of_sm(sm)
    step = 32 if isa == "sm50" else 64
    for b in range(0, len(code), step):
        for off in range(b + 8, min(b + step, len(code)), 8):
            yield decode_insn(code, off, sm)


def lint_shader(code, sm):
    """Strict static silicon hazard, alignment, scoreboard, and bundle linter."""
    assert len(code) > 0 and len(code) % 128 == 0, f"Code size {len(code)} not 128B aligned"
    isa = isa_of_sm(sm)
    step = 32 if isa == "sm50" else 64
    insns = list(iter_insns(code, sm))
    var_w_mnems = {"S2R", "IMUL", "LDG", "LDS", "ATOM", "MUFU", "RRO", "F2F", "F2I", "I2F", "SHFL", "IPA", "TEX"}
    pending_bars = 0
    saw_tex_need_bar = False
    prev_mnem = None

    for ins in insns:
        m = ins["mnem"]
        sc = ins["sched"]

        # 1. Branch targets must never land on a SCHI header!
        if m in ("BRA", "SSY", "PBK"):
            t = ins["target"]
            assert 0 <= t < len(code) and (t % 8 == 0), f"{m} OOB target 0x{t:x}"
            assert t % step != 0, f"{m} target 0x{t:x} lands on SCHI header!"

        # 2. MOV quad_lanes must be 0xF!
        if m in ("MOV_REG", "MOV_CB0", "MOV32I"):
            assert ins["quad"] == 0xF, f"{m} quad_lanes={ins['quad']} != 0xf at 0x{ins['off']:x}"

        # 3. 64-bit even-register-pair alignment, SM30 ATOM src2=RZ, BAR preceded by MEMBAR.GL, & 4-aligned TEX
        if m in ("LDG", "STG", "ATOM"):
            assert (ins["addr"] & 1) == 0, f"{m} odd 64-bit addr R{ins['addr']} at 0x{ins['off']:x}"
        if m in ("LDG", "STG") and isa != "sm50":
            assert ins["cop"] == 1, f"Kepler {m} missing .CG (cop=1) at 0x{ins['off']:x}"
        if m == "ATOM":
            if ins["op"] == 9:
                assert (ins["data"] & 1) == 0, f"ATOM.CAS odd packed data R{ins['data']} at 0x{ins['off']:x}"
                if isa == "sm30":
                    assert ins["cas_hi"] == ins["data"] + 1, "SM30 ATOM.CAS cas_hi mismatch"
            elif isa == "sm30":
                assert ins["cas_hi"] == 63, f"SM30 ATOM non-CAS src2={ins['cas_hi']} != RZ(63) at 0x{ins['off']:x}"
        if m == "BAR":
            assert prev_mnem == "MEMBAR", f"BAR not immediately preceded by MEMBAR.GL at 0x{ins['off']:x}"
        if m == "TEX":
            assert (ins["dst"] & 3) == 0, f"TEX unaligned dst R{ins['dst']}"
            if isa != "sm50":
                assert (ins["s0"] & 3) == 0, f"Kepler TEX unaligned s0 R{ins['s0']}"

        # 4. SM50 MUFU.SQRT legality
        if m == "MUFU" and ins["op"] == 8:
            assert sm >= 52, f"MUFU.SQRT illegal on SM{sm} at 0x{ins['off']:x}"

        # 5. ISA-specific scheduling & scoreboard verification
        if isa == "sm50":
            assert (sc["wt_mask"] & pending_bars) == pending_bars, (
                f"SM50 scoreboard hazard at 0x{ins['off']:x} ({m}): pending=0x{pending_bars:x} wt=0x{sc['wt_mask']:x}"
            )
            pending_bars = 0
            if m in var_w_mnems:
                assert sc["wr_bar"] < 6, f"SM50 var-latency {m} missing wr_bar at 0x{ins['off']:x}"
                pending_bars |= 1 << sc["wr_bar"]
            if m in ("LDG", "STG", "LDS", "STS", "ATOM", "TEX"):
                assert sc["rd_bar"] < 6, f"SM50 mem {m} missing rd_bar at 0x{ins['off']:x}"
                pending_bars |= 1 << sc["rd_bar"]
            if m == "BAR":
                assert sc["yield"] == 1, "SM50 BAR missing yield=1"
        else:
            if m == "IADD_CB0" and ins["cc"]:
                assert sc["delay"] >= 13, f"Kepler IADD.CC carry delay {sc['delay']} < 13 at 0x{ins['off']:x}"
            if m in ("LDG", "LDS", "ATOM", "TEX", "MEMBAR"):
                assert sc["delay"] >= 24, f"Kepler {m} delay {sc['delay']} < 24 at 0x{ins['off']:x}"
            if m == "EXIT":
                assert sc["delay"] >= 15, f"Kepler EXIT delay {sc['delay']} < 15 at 0x{ins['off']:x}"
            if m == "SYNC":
                assert sc["sched_byte"] == 0x00, f"Kepler SYNC sched_byte 0x{sc['sched_byte']:02x} != 0x00"
            if m == "TEX":
                saw_tex_need_bar = True
            elif m == "TEXDEPBAR":
                assert sc["sched_byte"] == 0xC2, f"Kepler TEXDEPBAR sched_byte 0x{sc['sched_byte']:02x} != 0xc2"
                saw_tex_need_bar = False
            elif saw_tex_need_bar:
                raise AssertionError(f"Kepler TEX not immediately followed by TEXDEPBAR before {m} at 0x{ins['off']:x}")
        prev_mnem = m
    return insns


def _cmp_vals(a, b, cmp_op, kind):
    if kind == "u32":
        a, b = a & MASK32, b & MASK32
    elif kind == "s32":
        a, b = sext(a, 32), sext(b, 32)
    else:
        a, b = u32_to_f32(a), u32_to_f32(b)
        if math.isnan(a) or math.isnan(b):
            return False
    return {1: a < b, 2: a == b, 3: a <= b, 4: a > b, 5: a != b, 6: a >= b}[cmp_op]


def run_cta(code, sm, block_dim, cta_id, cb0, global_mem, shared_size=4096, max_steps=200000):
    """Execute one CTA on the 32-lane CRS warp emulator (verifies CRS non-leak & barrier sync)."""
    lint_shader(code, sm)
    isa = isa_of_sm(sm)
    step = 32 if isa == "sm50" else 64
    rz = 63 if isa == "sm30" else 255
    bx, by, bz = block_dim
    total_threads = bx * by * bz
    nwarps = (total_threads + 31) // 32
    shared_mem = bytearray(max(shared_size, 4096))

    def next_pc(pc):
        nxt = pc + 8
        if nxt % step == 0:
            nxt += 8
        return nxt

    # Build per-warp state
    warps = []
    for w_idx in range(nwarps):
        active = 0
        tids = []
        for l in range(32):
            tid_lin = w_idx * 32 + l
            if tid_lin < total_threads:
                active |= 1 << l
                tx = tid_lin % bx
                ty = (tid_lin // bx) % by
                tz = tid_lin // (bx * by)
                tids.append((tx, ty, tz))
            else:
                tids.append((0, 0, 0))
        warps.append({
            "pc": 8,  # first instruction after initial SCHI
            "active": active,
            "regs": [[0] * 256 for _ in range(32)],
            "preds": [[False] * 8 for _ in range(32)],
            "cc": [0] * 32,
            "crs": [],  # hardware convergence stack: (kind, target_pc, mask)
            "max_crs": 0,
            "tids": tids,
            "exited": False,
            "at_bar": False,
        })

    # Pre-decode instruction map by byte offset
    imap = {ins["off"]: ins for ins in iter_insns(code, sm)}

    def get_r(w, l, r):
        return 0 if r == rz else (w["regs"][l][r] & MASK32)

    def set_r(w, l, r, v):
        if r != rz:
            w["regs"][l][r] = v & MASK32

    def get_p(w, l, p, inv):
        v = True if p == 7 else w["preds"][l][p]
        return (not v) if inv else v

    def read_gmem(addr):
        return struct.unpack_from("<I", global_mem["buf"], addr - global_mem["base"])[0]

    def write_gmem(addr, v):
        struct.pack_into("<I", global_mem["buf"], addr - global_mem["base"], v & MASK32)

    steps = 0
    while any(not w["exited"] for w in warps):
        # Release barrier when all non-exited warps arrive
        if all(w["exited"] or w["at_bar"] for w in warps):
            for w in warps:
                w["at_bar"] = False
        progressed = False
        for w in warps:
            if w["exited"] or w["at_bar"]:
                continue
            progressed = True
            steps += 1
            if steps > max_steps:
                raise RuntimeError(f"Warp infinite loop at pc=0x{w['pc']:x}")
            ins = imap[w["pc"]]
            m = ins["mnem"]
            act = w["active"]

            # Compute predicated lane mask
            pmask = 0
            for l in range(32):
                if (act & (1 << l)) and get_p(w, l, ins["pred"], ins["pinv"]):
                    pmask |= 1 << l

            if m == "EXIT":
                # Active predicated lanes exit
                rem = act & ~pmask
                if rem == 0:
                    if w["crs"]:
                        raise AssertionError(f"CRS leak at EXIT! Remaining stack: {w['crs']}")
                    w["exited"] = True
                else:
                    w["active"] = rem
                    w["pc"] = next_pc(w["pc"])
                continue

            if m == "BAR":
                w["at_bar"] = True
                w["pc"] = next_pc(w["pc"])
                continue

            if m == "SSY":
                w["crs"].append(("SSY", ins["target"], act))
                w["max_crs"] = max(w["max_crs"], len(w["crs"]))
                assert len(w["crs"]) <= 16, f"CRS overflow: {len(w['crs'])}"
                w["pc"] = next_pc(w["pc"])
                continue

            if m == "PBK":
                w["crs"].append(("PBK", ins["target"], act, 0))  # (kind, target, orig_mask, broken_mask)
                w["max_crs"] = max(w["max_crs"], len(w["crs"]))
                assert len(w["crs"]) <= 16, f"CRS overflow: {len(w['crs'])}"
                w["pc"] = next_pc(w["pc"])
                continue

            if m == "BRA":
                taken = pmask
                ntaken = act & ~taken
                if taken == 0:
                    w["pc"] = next_pc(w["pc"])
                elif ntaken == 0:
                    w["pc"] = ins["target"]
                else:
                    # Divergent branch: push taken path on CRS, execute fallthrough first
                    w["crs"].append(("DIV", ins["target"], taken))
                    w["active"] = ntaken
                    w["pc"] = next_pc(w["pc"])
                continue

            if m == "SYNC":
                # Reconverge: if top of CRS is DIV, switch to deferred path; else pop SSY!
                assert w["crs"], f"SYNC with empty CRS at 0x{w['pc']:x}!"
                top = w["crs"][-1]
                if top[0] == "DIV":
                    w["crs"].pop()
                    w["active"] = top[2]
                    w["pc"] = top[1]
                elif top[0] == "SSY":
                    w["crs"].pop()
                    w["active"] = top[2]
                    w["pc"] = top[1]
                else:
                    raise AssertionError(f"SYNC encountered unexpected CRS entry {top}")
                continue

            if m == "BRK":
                # Predicated lanes break out of innermost PBK loop
                if pmask == 0:
                    w["pc"] = next_pc(w["pc"])
                    continue
                # Find innermost PBK entry
                idx = len(w["crs"]) - 1
                while idx >= 0 and w["crs"][idx][0] != "PBK":
                    idx -= 1
                assert idx >= 0, f"BRK with no matching PBK at 0x{w['pc']:x}"
                kind, tgt, orig_mask, brk_mask = w["crs"][idx]
                brk_mask |= pmask
                rem = act & ~pmask
                if rem != 0:
                    w["crs"][idx] = (kind, tgt, orig_mask, brk_mask)
                    w["active"] = rem
                    w["pc"] = next_pc(w["pc"])
                else:
                    # Check if any DIV entries above PBK remain; if not, pop PBK and jump to tgt with orig_mask!
                    if idx == len(w["crs"]) - 1:
                        w["crs"].pop()
                        w["active"] = orig_mask
                        w["pc"] = tgt
                    else:
                        w["crs"][idx] = (kind, tgt, orig_mask, brk_mask)
                        top = w["crs"].pop()
                        w["active"] = top[2]
                        w["pc"] = top[1]
                continue

            # Regular per-lane execution
            for l in range(32):
                if not (pmask & (1 << l)):
                    continue
                if m in ("NOP", "TEXDEPBAR", "MEMBAR"):
                    pass
                elif m == "S2R":
                    sr = ins["sr"]
                    tx, ty, tz = w["tids"][l]
                    val = {0x00: l, 0x21: tx, 0x22: ty, 0x23: tz, 0x25: cta_id[0], 0x26: cta_id[1], 0x27: cta_id[2]}[sr]
                    set_r(w, l, ins["dst"], val)
                elif m == "MOV_REG":
                    set_r(w, l, ins["dst"], get_r(w, l, ins["src"]))
                elif m == "MOV32I":
                    set_r(w, l, ins["dst"], ins["imm"])
                elif m == "MOV_CB0":
                    val = struct.unpack_from("<I", cb0, ins["cb_off"])[0]
                    set_r(w, l, ins["dst"], val)
                elif m == "IADD32I":
                    set_r(w, l, ins["dst"], get_r(w, l, ins["s0"]) + ins["imm"])
                elif m == "IADD_CB0":
                    a = get_r(w, l, ins["s0"])
                    b = struct.unpack_from("<I", cb0, ins["cb_off"])[0]
                    cin = w["cc"][l] if ins["x"] else 0
                    s = a + b + cin
                    if ins["cc"]:
                        w["cc"][l] = 1 if (s > MASK32) else 0
                    set_r(w, l, ins["dst"], s)
                elif m == "IADD":
                    a = get_r(w, l, ins["s0"])
                    b = get_r(w, l, ins["s1"])
                    s = (a - b) if ins["neg1"] else (a + b)
                    set_r(w, l, ins["dst"], s)
                elif m == "IMUL":
                    set_r(w, l, ins["dst"], get_r(w, l, ins["s0"]) * get_r(w, l, ins["s1"]))
                elif m == "LOP32I":
                    a, b, op = get_r(w, l, ins["s0"]), ins["imm"], ins["op"]
                    set_r(w, l, ins["dst"], a & b if op == 0 else (a | b if op == 1 else a ^ b))
                elif m == "LOP":
                    a, b, op = get_r(w, l, ins["s0"]), get_r(w, l, ins["s1"]), ins["op"]
                    set_r(w, l, ins["dst"], a & b if op == 0 else (a | b if op == 1 else a ^ b))
                elif m == "SHL":
                    a = get_r(w, l, ins["s0"])
                    sh = (ins["s1"] if ins["is_imm"] else get_r(w, l, ins["s1"])) & 31
                    set_r(w, l, ins["dst"], a << sh)
                elif m == "SHR":
                    a = get_r(w, l, ins["s0"])
                    sh = (ins["s1"] if ins["is_imm"] else get_r(w, l, ins["s1"])) & 31
                    res = (sext(a, 32) >> sh) if ins["signed"] else (a >> sh)
                    set_r(w, l, ins["dst"], res)
                elif m == "PRMT":
                    a = get_r(w, l, ins["s0"])
                    b = get_r(w, l, ins["s1"])
                    bs = [(a >> (8 * i)) & 0xFF for i in range(4)] + [(b >> (8 * i)) & 0xFF for i in range(4)]
                    res = 0
                    for i in range(4):
                        sel_i = (ins["sel"] >> (4 * i)) & 0x7
                        res |= bs[sel_i] << (8 * i)
                    set_r(w, l, ins["dst"], res)
                elif m == "IMNMX":
                    a = get_r(w, l, ins["s0"])
                    b = get_r(w, l, ins["s1"])
                    if ins["signed"]:
                        sa, sb = sext(a, 32), sext(b, 32)
                        res = max(sa, sb) if ins["is_max"] else min(sa, sb)
                    else:
                        res = max(a, b) if ins["is_max"] else min(a, b)
                    set_r(w, l, ins["dst"], res)
                elif m == "ISETP":
                    res = _cmp_vals(get_r(w, l, ins["s0"]), get_r(w, l, ins["s1"]), ins["cmp"], "s32" if ins["signed"] else "u32")
                    if ins["pdst"] < 7:
                        w["preds"][l][ins["pdst"]] = res
                elif m == "FSETP":
                    res = _cmp_vals(get_r(w, l, ins["s0"]), get_r(w, l, ins["s1"]), ins["cmp"], "f32")
                    if ins["pdst"] < 7:
                        w["preds"][l][ins["pdst"]] = res
                elif m == "SEL":
                    cond = get_p(w, l, ins["cpred"], ins["cinv"])
                    v0 = get_r(w, l, ins["s0"])
                    v1 = ins["s1"] if ins["is_imm"] else get_r(w, l, ins["s1"])
                    set_r(w, l, ins["dst"], v0 if cond else v1)
                elif m == "FADD":
                    a = u32_to_f32(get_r(w, l, ins["s0"]))
                    b = u32_to_f32(get_r(w, l, ins["s1"]))
                    if ins["abs0"]:
                        a = abs(a)
                    if ins["neg0"]:
                        a = -a
                    if ins["neg1"]:
                        b = -b
                    r = a + b
                    if ins["sat"]:
                        r = 0.0 if (math.isnan(r) or r < 0.0) else (1.0 if r > 1.0 else r)
                    set_r(w, l, ins["dst"], f32_to_u32(r))
                elif m == "FMUL":
                    r = u32_to_f32(get_r(w, l, ins["s0"])) * u32_to_f32(get_r(w, l, ins["s1"]))
                    set_r(w, l, ins["dst"], f32_to_u32(r))
                elif m == "FFMA":
                    a = u32_to_f32(get_r(w, l, ins["s0"]))
                    b = u32_to_f32(get_r(w, l, ins["s1"]))
                    c = u32_to_f32(get_r(w, l, ins["s2"]))
                    p = -(a * b) if ins["neg_ab"] else (a * b)
                    set_r(w, l, ins["dst"], f32_to_u32(p + c))
                elif m == "FMNMX":
                    a = u32_to_f32(get_r(w, l, ins["s0"]))
                    b = u32_to_f32(get_r(w, l, ins["s1"]))
                    r = max(a, b) if ins["is_max"] else min(a, b)
                    set_r(w, l, ins["dst"], f32_to_u32(r))
                elif m == "RRO":
                    # Range reduction pass-through (radian/exp2 semantics preserved into MUFU)
                    set_r(w, l, ins["dst"], get_r(w, l, ins["src"]))
                elif m == "MUFU":
                    x = u32_to_f32(get_r(w, l, ins["src"]))
                    op = ins["op"]
                    if op == 0:
                        r = math.cos(x)
                    elif op == 1:
                        r = math.sin(x)
                    elif op == 2:
                        r = math.pow(2.0, x)
                    elif op == 3:
                        r = math.log2(x) if x > 0 else float("nan")
                    elif op == 4:
                        r = float("inf") if x == 0.0 else (1.0 / x)
                    elif op == 5:
                        if x == 0.0:
                            r = float("-inf") if math.copysign(1.0, x) < 0 else float("inf")
                        elif math.isinf(x) and x > 0:
                            r = 0.0
                        elif x < 0:
                            r = float("nan")
                        else:
                            r = 1.0 / math.sqrt(x)
                    elif op == 8:
                        r = x if x == 0.0 else (math.sqrt(x) if x > 0 else float("nan"))
                    else:
                        raise ValueError(f"Unknown MUFU op {op}")
                    set_r(w, l, ins["dst"], f32_to_u32(r))
                elif m == "F2F":
                    u = get_r(w, l, ins["src"])
                    if ins["src_sz"] == 1 and ins["dst_sz"] == 2:
                        h = (u >> 16) if ins["hi"] else (u & 0xFFFF)
                        set_r(w, l, ins["dst"], f16_to_f32_bits(h))
                    elif ins["src_sz"] == 2 and ins["dst_sz"] == 1:
                        set_r(w, l, ins["dst"], f32_to_f16_bits(u))
                    elif ins["int_rnd"]:
                        x = u32_to_f32(u)
                        r = math.floor(x) if ins["rnd"] == 1 else math.trunc(x)
                        set_r(w, l, ins["dst"], f32_to_u32(r))
                    else:
                        set_r(w, l, ins["dst"], u)
                elif m == "F2I":
                    x = u32_to_f32(get_r(w, l, ins["src"]))
                    if ins["signed"]:
                        v = int(math.trunc(x))
                        v = max(-0x80000000, min(0x7FFFFFFF, v))
                    else:
                        v = 0 if x <= 0 else min(0xFFFFFFFF, int(math.trunc(x)))
                    set_r(w, l, ins["dst"], v)
                elif m == "I2F":
                    u = get_r(w, l, ins["src"])
                    v = float(sext(u, 32) if ins["signed"] else u)
                    set_r(w, l, ins["dst"], f32_to_u32(v))
                elif m == "LDG":
                    a = get_r(w, l, ins["addr"]) | (get_r(w, l, ins["addr"] + 1) << 32)
                    set_r(w, l, ins["dst"], read_gmem(a))
                elif m == "STG":
                    a = get_r(w, l, ins["addr"]) | (get_r(w, l, ins["addr"] + 1) << 32)
                    write_gmem(a, get_r(w, l, ins["data"]))
                elif m == "LDS":
                    off_s = get_r(w, l, ins["addr"])
                    set_r(w, l, ins["dst"], struct.unpack_from("<I", shared_mem, off_s)[0])
                elif m == "STS":
                    off_s = get_r(w, l, ins["addr"])
                    struct.pack_into("<I", shared_mem, off_s, get_r(w, l, ins["data"]))
                elif m == "ATOM":
                    a = get_r(w, l, ins["addr"]) | (get_r(w, l, ins["addr"] + 1) << 32)
                    old = read_gmem(a)
                    op = ins["op"]
                    if op == 0:
                        is_f32 = (ins["typ"] == 0xD) if isa == "sm30" else (ins["typ"] == 3)
                        if is_f32:
                            nv = f32_to_u32(u32_to_f32(old) + u32_to_f32(get_r(w, l, ins["data"])))
                        else:
                            nv = (old + get_r(w, l, ins["data"])) & MASK32
                        write_gmem(a, nv)
                    elif op == 9:
                        exp = get_r(w, l, ins["data"])
                        des = get_r(w, l, ins["data"] + 1)
                        if old == exp:
                            write_gmem(a, des)
                    set_r(w, l, ins["dst"], old)
                elif m == "SHFL":
                    pass  # handled warp-wide below
                elif m in ("IPA", "TEX"):
                    pass
                else:
                    raise ValueError(f"Unhandled op {m}")

            if m == "SHFL":
                snap = [get_r(w, l, ins["src"]) for l in range(32)]
                for l in range(32):
                    if pmask & (1 << l):
                        src_l = l ^ ins["lane"]  # BFLY
                        set_r(w, l, ins["dst"], snap[src_l])

            w["pc"] = next_pc(w["pc"])

        if not progressed:
            raise RuntimeError("Deadlock at BAR.SYNC!")

    return max(w["max_crs"] for w in warps)


def self_calibrate():
    """Verify decoder against exact Mesa NAK sm20.rs, sm32.rs, and sm50.rs golden encodings."""
    # Exact golden hex computed directly from Mesa NAK sm20.rs, sm32.rs, sm50.rs:
    sm30_sched = 0x2202020202020207
    sm30_blob = struct.pack("<8Q", sm30_sched, 0x4000000000001DE4, 0x2C00000084001C04,
                            0x18FE000000005DE2, 0x5000000004009C00, 0x480000000400DC03,
                            0x5000000004011C03, 0x8000000000001DE7) + b"\x00" * 64
    d30 = [decode_insn(sm30_blob, 8 + i * 8, 30)["mnem"] for i in range(7)]
    assert d30 == ["NOP", "S2R", "MOV32I", "FADD", "IADD", "IMUL", "EXIT"], f"SM30 cal failed: {d30}"

    sm35_sched = 0x0880808080808080
    sm35_blob = struct.pack("<8Q", sm35_sched, 0x85800000001C3C02, 0x86400000109C0002,
                            0x741FC000001FC006, 0xE2C00000009C000A, 0xE0800000009C000E,
                            0xE1C00000009C0012, 0x18000000001C003C) + b"\x00" * 64
    d35 = [decode_insn(sm35_blob, 8 + i * 8, 35)["mnem"] for i in range(7)]
    assert d35 == ["NOP", "S2R", "MOV32I", "FADD", "IADD", "IMUL", "EXIT"], f"SM35 cal failed: {d35}"

    sm50_sched = 0x001F8400FC2007E1
    sm50_blob = struct.pack("<4Q", sm50_sched, 0x50B0000000070F00, 0x5C58000000370201, 0xEED4200000470400)
    d50 = [decode_insn(sm50_blob, 8 + i * 8, 50)["mnem"] for i in range(3)]
    assert d50 == ["NOP", "FADD", "LDG"], f"SM50 cal failed: {d50}"
    print("CALIBRATION_OK: SM30 (7/7), SM35 (7/7), SM50 (3/3) NAK golden encodings verified!")


if __name__ == "__main__":
    self_calibrate()
