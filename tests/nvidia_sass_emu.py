#!/usr/bin/env python3
"""
Independent SM70-SM89 128-bit NVIDIA SASS Decoder, Static Hazard/Scoreboard Linter,
and 32-Lane Independent-Thread-Scheduling Warp Emulator.

Calibrated first against real nvcc -arch=sm_70 hardware binary (native_hello_sm70.bin)
before validating Sapphire-lowered SASS binaries.
"""

import math
import struct
import sys

GPR_RZ = 255
PRED_PT = 7


def u32(x):
    return x & 0xFFFFFFFF


def s32(x):
    x &= 0xFFFFFFFF
    return x - 0x100000000 if (x & 0x80000000) else x


def f32_from_u32(x):
    return struct.unpack("<f", struct.pack("<I", u32(x)))[0]


def u32_from_f32(x):
    if math.isnan(x):
        return 0x7FC00000
    return struct.unpack("<I", struct.pack("<f", float(x)))[0]


def f16_to_f32(h):
    return struct.unpack("<e", struct.pack("<H", h & 0xFFFF))[0]


def f32_to_f16(v):
    try:
        return struct.unpack("<H", struct.pack("<e", float(v)))[0]
    except OverflowError:
        return 0xFC00 if v < 0 else 0x7C00


def bits(val, lo, hi):
    return (val >> lo) & ((1 << (hi - lo + 1)) - 1)


def sext(val, width):
    sign = 1 << (width - 1)
    return (val & (sign - 1)) - (val & sign)


def decode_insn(data, off, sm=80):
    w0, w1, w2, w3 = struct.unpack_from("<4I", data, off)
    raw = w0 | (w1 << 32) | (w2 << 64) | (w3 << 96)
    op = bits(raw, 0, 11)
    gpred = bits(raw, 12, 14)
    ginv = bits(raw, 15, 15)
    dst = bits(raw, 16, 23)
    src0 = bits(raw, 24, 31)
    stall = bits(raw, 105, 108)
    yld = bits(raw, 109, 109)
    wr_bar = bits(raw, 110, 112)
    rd_bar = bits(raw, 113, 115)
    wt_mask = bits(raw, 116, 121)
    reuse = bits(raw, 122, 125)

    info = {
        "off": off,
        "raw": raw,
        "w0": w0,
        "w1": w1,
        "w2": w2,
        "w3": w3,
        "op": op,
        "gpred": gpred,
        "ginv": ginv,
        "dst": dst,
        "src0": src0,
        "stall": stall,
        "yld": yld,
        "wr_bar": wr_bar,
        "rd_bar": rd_bar,
        "wt_mask": wt_mask,
        "reuse": reuse,
        "mnem": None,
        "decoupled": False,
        "writes_pred": False,
        "is_cf": False,
    }

    # Exact 12-bit non-ALU opcodes first
    fixed = {
        0x918: ("NOP", False, False, False),
        0x919: ("S2R", True, False, False),
        0x381: ("LDG", True, False, False),
        0x981: ("LDG", True, False, False),
        0x386: ("STG", True, False, False),
        0x986: ("STG", True, False, False),
        0x984: ("LDS", True, False, False),
        0x388: ("STS", True, False, False),
        0x988: ("STS", True, False, False),
        0x3A8: ("ATOMG", True, False, False),
        0x9A8: ("ATOMG", True, False, False),
        0x3A9: ("ATOMG.CAS", True, False, False),
        0x992: ("MEMBAR", True, False, True),
        0xB1D: ("BAR.SYNC", True, False, True),
        0x355: ("BCLEAR", False, False, True),
        0x945: ("BSSY", False, False, True),
        0x941: ("BSYNC", False, False, True),
        0x942: ("BREAK", False, False, True),
        0x947: ("BRA", False, False, True),
        0x94D: ("EXIT", False, False, True),
        0x95B: ("KIL", False, False, True),
        0x321: ("ALD", True, False, False),
        0x322: ("AST", True, False, False),
        0x326: ("IPA", True, False, False),
        0x361: ("TEX.B", True, False, False),
        0xB60: ("TEX", True, False, False),
        0x389: ("SHFL", True, False, False),
        0x589: ("SHFL", True, False, False),
        0x989: ("SHFL", True, False, False),
        0xF89: ("SHFL", True, False, False),
        0xB82: ("LDC", True, False, False),
    }

    if op in fixed:
        mnem, dec, wp, cf = fixed[op]
        info["mnem"] = mnem
        info["decoupled"] = dec
        info["writes_pred"] = wp
        info["is_cf"] = cf
        # SM70 vs SM75+ opcode checks
        if sm < 73 and op in (0x981, 0x986, 0x988, 0x9A8):
            raise ValueError(f"0x{off:x}: SM75+ opcode 0x{op:03x} ({mnem}) illegal on SM{sm}")
        if sm >= 73 and op in (0x381, 0x386, 0x388, 0x3A8):
            raise ValueError(f"0x{off:x}: SM70 opcode 0x{op:03x} ({mnem}) illegal on SM{sm}")
        return info

    # Standard ALU opcodes: form in [11:9], base in [8:0]
    form = (op >> 9) & 7
    base = op & 0x1FF
    alu_map = {
        0x002: ("MOV", False, False),
        0x007: ("SEL", False, False),
        0x009: ("FMNMX", False, False),
        0x00B: ("FSETP", False, True),
        0x00C: ("ISETP", False, True),
        0x010: ("IADD3", False, False),
        0x012: ("LOP3", False, False),
        0x016: ("PRMT", False, False),
        0x017: ("IMNMX", False, False),
        0x019: ("SHF", False, False),
        0x020: ("FMUL", False, False),
        0x021: ("FADD", False, False),
        0x023: ("FFMA", False, False),
        0x024: ("IMAD", False, False),
        0x025: ("IMAD.WIDE", False, False),
        0x104: ("F2F", True, False),
        0x105: ("F2I", True, False),
        0x106: ("I2F", True, False),
        0x107: ("FRND", True, False),
        0x108: ("MUFU", True, False),
    }
    if base in alu_map and form in (1, 2, 3, 4, 5):
        mnem, dec, wp = alu_map[base]
        if base == 0x017 and sm < 75:
            raise ValueError(f"0x{off:x}: IMNMX (0x017) is not supported on SM{sm}")
        if base == 0x020 and bits(raw, 84, 86) != 4:
            raise ValueError(f"0x{off:x}: FMUL missing required PDIV [86:84]=4 (got {bits(raw, 84, 86)})")
        info["mnem"] = mnem
        info["form"] = form
        info["base"] = base
        info["decoupled"] = dec
        info["writes_pred"] = wp
        return info

    raise ValueError(f"0x{off:x}: unknown SASS opcode 0x{op:03x} (raw={w0:08x} {w1:08x} {w2:08x} {w3:08x})")


def lint_shader(data, sm=80, strict_sapphire=True):
    """Decode every instruction and statically lint alignment, epilogue, stalls, and scoreboards."""
    if len(data) == 0 or (len(data) % 16) != 0:
        raise ValueError(f"Shader size {len(data)} not a positive multiple of 16")
    if strict_sapphire and (len(data) % 128) != 0:
        raise ValueError(f"Shader size {len(data)} not 128-byte aligned")

    insns = [decode_insn(data, off, sm=sm) for off in range(0, len(data), 16)]
    pending_bars = 0
    saw_exit = False
    saw_bra_self = False

    for i, ins in enumerate(insns):
        mnem = ins["mnem"]
        if mnem == "EXIT":
            saw_exit = True
        if mnem == "BRA":
            delta = sext(bits(ins["raw"], 32, 81), 50)
            if delta == -16:
                saw_bra_self = True
            target = ins["off"] + 16 + delta
            if target < 0 or target >= len(data) or (target % 16) != 0:
                raise ValueError(f"0x{ins['off']:x}: BRA target 0x{target:x} out of range")
        if mnem == "BSSY":
            delta = sext(bits(ins["raw"], 32, 63), 32)
            target = ins["off"] + 16 + delta
            if target < 0 or target >= len(data) or (target % 16) != 0:
                raise ValueError(f"0x{ins['off']:x}: BSSY target 0x{target:x} out of range")

        if strict_sapphire and not saw_bra_self:
            # Verify pending decoupled scoreboard barriers are waited on before next op
            if pending_bars and (ins["wt_mask"] & pending_bars) != pending_bars:
                raise ValueError(
                    f"0x{ins['off']:x} ({mnem}): missing wt_mask for pending bars "
                    f"0x{pending_bars:02x} (got 0x{ins['wt_mask']:02x})"
                )
            if ins["is_cf"] and pending_bars and (ins["wt_mask"] & pending_bars) != pending_bars:
                raise ValueError(f"0x{ins['off']:x} ({mnem}): CF insn did not drain scoreboards")
            # Coupled ALU latency minimums
            if not ins["decoupled"] and not ins["is_cf"] and mnem != "NOP":
                min_st = 13 if ins["writes_pred"] else 4
                if ins["stall"] < min_st:
                    raise ValueError(
                        f"0x{ins['off']:x} ({mnem}): stall={ins['stall']} < min {min_st}"
                    )
            if ins["decoupled"] and mnem not in ("MEMBAR", "BAR.SYNC"):
                if ins["wr_bar"] >= 6 and ins["rd_bar"] >= 6:
                    raise ValueError(f"0x{ins['off']:x} ({mnem}): decoupled op sets neither wr_bar nor rd_bar")

            pending_bars &= ~ins["wt_mask"]
            if ins["wr_bar"] < 6:
                pending_bars |= 1 << ins["wr_bar"]
            if ins["rd_bar"] < 6:
                pending_bars |= 1 << ins["rd_bar"]

    if not saw_exit:
        raise ValueError("Shader missing EXIT")
    if strict_sapphire and not saw_bra_self:
        raise ValueError("Shader missing trailing self-branch BRA $")
    return insns


class WarpEmulator:
    """
    32-lane Independent Thread Scheduling (Volta+ SM70..SM89) warp/CTA emulator.
    Executes each lane with its own PC, GPR file, predicate file, and tracks
    16 convergence barriers (B0..B15) + CTA BAR.SYNC to catch real warp deadlocks!
    """

    def __init__(self, code_bytes, sm=80, cb0=None, mem=None, shared_bytes=4096):
        self.code = code_bytes
        self.sm = sm
        self.insns = {off: decode_insn(code_bytes, off, sm=sm) for off in range(0, len(code_bytes), 16)}
        self.cb0 = bytearray(cb0 if cb0 is not None else 512)
        self.mem = mem if mem is not None else {}  # addr (4B aligned) -> u32
        self.shared_bytes = shared_bytes

    def read_cb(self, bank, off):
        if bank != 0:
            return 0
        if off + 4 > len(self.cb0):
            return 0
        return struct.unpack_from("<I", self.cb0, off)[0]

    def read_cb64(self, bank, off):
        lo = self.read_cb(bank, off)
        hi = self.read_cb(bank, off + 4)
        return lo | (hi << 32)

    def read_mem32(self, addr):
        return self.mem.get(addr & ~3, 0)

    def write_mem32(self, addr, val):
        self.mem[addr & ~3] = u32(val)

    def _get_alu_srcs(self, ins, regs, num_srcs=3):
        raw = ins["raw"]
        form = ins["form"]
        # src0 is always GPR[31:24]
        r0 = regs[ins["src0"]] if ins["src0"] != GPR_RZ else 0
        s0_neg = bits(raw, 72, 72)
        s0_abs = bits(raw, 73, 73)

        if form == 1:  # RRR: src1=GPR[39:32], src2=GPR[71:64]
            r1_idx = bits(raw, 32, 39)
            r2_idx = bits(raw, 64, 71)
            r1 = regs[r1_idx] if r1_idx != GPR_RZ else 0
            r2 = regs[r2_idx] if r2_idx != GPR_RZ else 0
            s1_abs = bits(raw, 62, 62)
            s1_neg = bits(raw, 63, 63)
            s2_abs = bits(raw, 74, 74)
            s2_neg = bits(raw, 75, 75)
            return (r0, s0_neg, s0_abs), (r1, s1_neg, s1_abs), (r2, s2_neg, s2_abs), False
        elif form == 2:  # RRI: src1=GPR[71:64], src2=Imm32[63:32]
            r1_idx = bits(raw, 64, 71)
            r1 = regs[r1_idx] if r1_idx != GPR_RZ else 0
            imm = bits(raw, 32, 63)
            s1_abs = bits(raw, 74, 74)
            s1_neg = bits(raw, 75, 75)
            return (r0, s0_neg, s0_abs), (r1, s1_neg, s1_abs), (imm, 0, 0), False
        elif form == 3:  # RRC: src1=GPR[71:64], src2=CBuf[58:32]
            r1_idx = bits(raw, 64, 71)
            r1 = regs[r1_idx] if r1_idx != GPR_RZ else 0
            cb_off = bits(raw, 38, 53)
            cb_bank = bits(raw, 54, 58)
            s2_abs = bits(raw, 62, 62)
            s2_neg = bits(raw, 63, 63)
            s1_abs = bits(raw, 74, 74)
            s1_neg = bits(raw, 75, 75)
            return (r0, s0_neg, s0_abs), (r1, s1_neg, s1_abs), ((cb_bank, cb_off), s2_neg, s2_abs), True
        elif form == 4:  # RIR: src1=Imm32[63:32], src2=GPR[71:64]
            imm = bits(raw, 32, 63)
            r2_idx = bits(raw, 64, 71)
            r2 = regs[r2_idx] if r2_idx != GPR_RZ else 0
            s2_abs = bits(raw, 74, 74)
            s2_neg = bits(raw, 75, 75)
            return (r0, s0_neg, s0_abs), (imm, 0, 0), (r2, s2_neg, s2_abs), False
        elif form == 5:  # RCR: src1=CBuf[58:32], src2=GPR[71:64]
            cb_off = bits(raw, 38, 53)
            cb_bank = bits(raw, 54, 58)
            cval = self.read_cb(cb_bank, cb_off)
            s1_abs = bits(raw, 62, 62)
            s1_neg = bits(raw, 63, 63)
            r2_idx = bits(raw, 64, 71)
            r2 = regs[r2_idx] if r2_idx != GPR_RZ else 0
            s2_abs = bits(raw, 74, 74)
            s2_neg = bits(raw, 75, 75)
            return (r0, s0_neg, s0_abs), (cval, s1_neg, s1_abs), (r2, s2_neg, s2_abs), False
        raise ValueError(f"Unsupported ALU form {form}")

    def _fmod(self, val, neg, ab):
        f = f32_from_u32(val)
        if ab:
            f = abs(f)
        if neg:
            f = -f
        return f

    def _eval_pred(self, preds, idx, inv):
        v = True if idx == PRED_PT else bool(preds[idx])
        return (not v) if inv else v

    def run_grid(self, grid=(1, 1, 1), block=(32, 1, 1), max_steps=100000):
        gx, gy, gz = grid
        bx, by, bz = block
        n_threads = bx * by * bz
        for cz in range(gz):
            for cy in range(gy):
                for cx in range(gx):
                    self._run_cta((cx, cy, cz), (bx, by, bz), n_threads, max_steps)

    def _run_cta(self, ctaid, block, n_threads, max_steps):
        bx, by, bz = block
        shared = bytearray(max(self.shared_bytes, 4096))
        # Initialize per-thread state grouped into 32-lane warps
        n_warps = (n_threads + 31) // 32
        threads = []
        for t in range(n_threads):
            tx = t % bx
            ty = (t // bx) % by
            tz = t // (bx * by)
            threads.append({
                "tid": (tx, ty, tz),
                "ctaid": ctaid,
                "pc": 0,
                "regs": [0] * 256,
                "preds": [False] * 7,
                "exited": False,
                "at_cta_bar": False,
                "waiting_conv": None,  # bar_id if blocked at BSYNC
            })

        # Per-warp convergence barrier state: bar_id -> {"part": set(lane), "arrived": set(lane), "target": int}
        warp_bars = [{b: {"part": set(), "arrived": set(), "target": 0} for b in range(16)} for _ in range(n_warps)]

        for step in range(max_steps):
            if all(th["exited"] for th in threads):
                return

            # Check CTA BAR.SYNC release: all non-exited threads must arrive
            live = [th for th in threads if not th["exited"]]
            if live and all(th["at_cta_bar"] for th in live):
                for th in live:
                    th["at_cta_bar"] = False

            progressed = False
            for w in range(n_warps):
                base = w * 32
                end = min(base + 32, n_threads)
                wlanes = range(base, end)
                bars = warp_bars[w]

                # Check if any convergence barrier can release
                for bid, bstate in bars.items():
                    if bstate["part"] and bstate["part"].issubset(bstate["arrived"]):
                        for lid in bstate["part"]:
                            threads[lid]["waiting_conv"] = None
                        bstate["part"].clear()
                        bstate["arrived"].clear()
                        progressed = True

                # Choose runnable lanes in this warp (prioritize lowest PC for convergent stepping)
                runnable = [
                    lid for lid in wlanes
                    if not threads[lid]["exited"]
                    and not threads[lid]["at_cta_bar"]
                    and threads[lid]["waiting_conv"] is None
                ]
                if not runnable:
                    continue
                min_pc = min(threads[lid]["pc"] for lid in runnable)
                group = [lid for lid in runnable if threads[lid]["pc"] == min_pc]
                ins = self.insns[min_pc]
                mnem = ins["mnem"]
                progressed = True

                # Special warp-level ops: SHFL, BSSY, BSYNC, BREAK, BCLEAR
                if mnem == "SHFL":
                    raw = ins["raw"]
                    op = bits(raw, 58, 59)
                    lane_arg = bits(raw, 53, 57) if ins["op"] in (0x989, 0xF89) else 0
                    src_vals = {lid - base: threads[lid]["regs"][ins["src0"]] for lid in wlanes}
                    for lid in group:
                        th = threads[lid]
                        if self._eval_pred(th["preds"], ins["gpred"], ins["ginv"]):
                            sl = lid - base
                            if op == 3:  # BFLY
                                tgt = sl ^ lane_arg
                            elif op == 0:
                                tgt = lane_arg
                            elif op == 1:
                                tgt = max(0, sl - lane_arg)
                            else:
                                tgt = min(31, sl + lane_arg)
                            if ins["dst"] != GPR_RZ:
                                th["regs"][ins["dst"]] = src_vals.get(tgt, 0)
                        th["pc"] += 16
                    continue

                for lid in group:
                    th = threads[lid]
                    regs = th["regs"]
                    preds = th["preds"]
                    raw = ins["raw"]
                    if not self._eval_pred(preds, ins["gpred"], ins["ginv"]):
                        th["pc"] += 16
                        continue

                    dst = ins["dst"]
                    if mnem == "NOP":
                        th["pc"] += 16
                    elif mnem == "EXIT":
                        th["exited"] = True
                        # Remove exited lane from active convergence barriers
                        for bstate in bars.values():
                            bstate["part"].discard(lid)
                            bstate["arrived"].discard(lid)
                    elif mnem == "BCLEAR":
                        bid = bits(raw, 24, 27)
                        bars[bid]["part"].discard(lid)
                        bars[bid]["arrived"].discard(lid)
                        th["pc"] += 16
                    elif mnem == "BSSY":
                        bid = bits(raw, 16, 19)
                        delta = sext(bits(raw, 32, 63), 32)
                        bars[bid]["part"].add(lid)
                        bars[bid]["target"] = th["pc"] + 16 + delta
                        th["pc"] += 16
                    elif mnem == "BREAK":
                        bid = bits(raw, 16, 19)
                        cp = bits(raw, 87, 89)
                        ci = bits(raw, 90, 90)
                        if self._eval_pred(preds, cp, ci):
                            bars[bid]["arrived"].add(lid)
                        th["pc"] += 16
                    elif mnem == "BSYNC":
                        bid = bits(raw, 16, 19)
                        bars[bid]["arrived"].add(lid)
                        if not bars[bid]["part"].issubset(bars[bid]["arrived"]):
                            th["waiting_conv"] = bid
                        th["pc"] += 16
                    elif mnem == "BRA":
                        cp = bits(raw, 87, 89)
                        ci = bits(raw, 90, 90)
                        if self._eval_pred(preds, cp, ci):
                            delta = sext(bits(raw, 32, 81), 50)
                            th["pc"] = th["pc"] + 16 + delta
                        else:
                            th["pc"] += 16
                    elif mnem == "MEMBAR":
                        th["pc"] += 16
                    elif mnem == "BAR.SYNC":
                        th["at_cta_bar"] = True
                        th["pc"] += 16
                    elif mnem == "S2R":
                        sr = bits(raw, 72, 79)
                        val = 0
                        if sr == 0x21: val = th["tid"][0]
                        elif sr == 0x22: val = th["tid"][1]
                        elif sr == 0x23: val = th["tid"][2]
                        elif sr == 0x25: val = th["ctaid"][0]
                        elif sr == 0x26: val = th["ctaid"][1]
                        elif sr == 0x27: val = th["ctaid"][2]
                        elif sr == 0x00: val = lid - base
                        if dst != GPR_RZ:
                            regs[dst] = u32(val)
                        th["pc"] += 16
                    elif mnem == "MOV":
                        _, (v1, _, _), _, _ = self._get_alu_srcs(ins, regs)
                        if dst != GPR_RZ:
                            regs[dst] = u32(v1)
                        th["pc"] += 16
                    elif mnem == "IADD3":
                        (v0, n0, _), (v1, n1, _), (v2, n2, _), _ = self._get_alu_srcs(ins, regs)
                        a = u32(-v0) if n0 else v0
                        b = u32(-v1) if n1 else v1
                        c = u32(-v2) if n2 else v2
                        if dst != GPR_RZ:
                            regs[dst] = u32(a + b + c)
                        th["pc"] += 16
                    elif mnem == "IMAD":
                        (v0, _, _), (v1, _, _), (v2, _, _), _ = self._get_alu_srcs(ins, regs)
                        if dst != GPR_RZ:
                            regs[dst] = u32(v0 * v1 + v2)
                        th["pc"] += 16
                    elif mnem == "IMAD.WIDE":
                        (v0, _, _), (v1, _, _), (v2_or_cb, _, _), s2_is_cb = self._get_alu_srcs(ins, regs)
                        signed = bits(raw, 73, 73)
                        a = s32(v0) if signed else v0
                        b = s32(v1) if signed else v1
                        if s2_is_cb:
                            c64 = self.read_cb64(v2_or_cb[0], v2_or_cb[1])
                        else:
                            r2_idx = bits(raw, 64, 71)
                            lo = regs[r2_idx] if r2_idx != GPR_RZ else 0
                            hi = regs[r2_idx + 1] if (r2_idx != GPR_RZ and r2_idx + 1 < 255) else 0
                            c64 = lo | (hi << 32)
                        res64 = (a * b + c64) & 0xFFFFFFFFFFFFFFFF
                        if dst != GPR_RZ:
                            regs[dst] = u32(res64)
                            if dst + 1 < 255:
                                regs[dst + 1] = u32(res64 >> 32)
                        th["pc"] += 16
                    elif mnem == "LOP3":
                        (v0, _, _), (v1, _, _), (v2, _, _), _ = self._get_alu_srcs(ins, regs)
                        lut = bits(raw, 72, 79)
                        res = 0
                        for b in range(32):
                            idx_b = (((v0 >> b) & 1) << 2) | (((v1 >> b) & 1) << 1) | ((v2 >> b) & 1)
                            if (lut >> idx_b) & 1:
                                res |= 1 << b
                        if dst != GPR_RZ:
                            regs[dst] = u32(res)
                        th["pc"] += 16
                    elif mnem == "SHF":
                        (v0, _, _), (v1, _, _), (v2, _, _), _ = self._get_alu_srcs(ins, regs)
                        dt = bits(raw, 73, 74)
                        wrap = bits(raw, 75, 75)
                        right = bits(raw, 76, 76)
                        dst_hi = bits(raw, 80, 80)
                        sh = (v1 & 31) if (wrap and dt in (2, 3)) else min(v1, 64)
                        val64 = (v2 << 32) | v0
                        if right:
                            if dt in (0, 2) and (val64 & (1 << 63)):
                                shifted = (val64 >> sh) | (((1 << sh) - 1) << (64 - sh)) if sh > 0 else val64
                            else:
                                shifted = val64 >> sh
                        else:
                            shifted = (val64 << sh) & 0xFFFFFFFFFFFFFFFF
                        res = u32(shifted >> 32) if dst_hi else u32(shifted)
                        if dst != GPR_RZ:
                            regs[dst] = res
                        th["pc"] += 16
                    elif mnem == "PRMT":
                        (v0, _, _), (sel, _, _), (v2, _, _), _ = self._get_alu_srcs(ins, regs)
                        bs = [
                            (v0 >> 0) & 0xFF, (v0 >> 8) & 0xFF, (v0 >> 16) & 0xFF, (v0 >> 24) & 0xFF,
                            (v2 >> 0) & 0xFF, (v2 >> 8) & 0xFF, (v2 >> 16) & 0xFF, (v2 >> 24) & 0xFF,
                        ]
                        res = 0
                        for i_b in range(4):
                            idx_b = (sel >> (i_b * 4)) & 7
                            res |= bs[idx_b] << (i_b * 8)
                        if dst != GPR_RZ:
                            regs[dst] = u32(res)
                        th["pc"] += 16
                    elif mnem == "IMNMX":
                        (v0, _, _), (v1, _, _), _, _ = self._get_alu_srcs(ins, regs)
                        signed = bits(raw, 73, 73)
                        mp = bits(raw, 87, 89)
                        mi = bits(raw, 90, 90)
                        is_min = self._eval_pred(preds, mp, mi)
                        a = s32(v0) if signed else v0
                        b = s32(v1) if signed else v1
                        res = min(a, b) if is_min else max(a, b)
                        if dst != GPR_RZ:
                            regs[dst] = u32(res)
                        th["pc"] += 16
                    elif mnem == "SEL":
                        (v0, _, _), (v1, _, _), _, _ = self._get_alu_srcs(ins, regs)
                        cp = bits(raw, 87, 89)
                        ci = bits(raw, 90, 90)
                        res = v0 if self._eval_pred(preds, cp, ci) else v1
                        if dst != GPR_RZ:
                            regs[dst] = u32(res)
                        th["pc"] += 16
                    elif mnem == "ISETP":
                        (v0, _, _), (v1, _, _), _, _ = self._get_alu_srcs(ins, regs)
                        signed = bits(raw, 73, 73)
                        cop = bits(raw, 76, 78)
                        dp = bits(raw, 81, 83)
                        ap = bits(raw, 87, 89)
                        ai = bits(raw, 90, 90)
                        acc = self._eval_pred(preds, ap, ai)
                        a = s32(v0) if signed else v0
                        b = s32(v1) if signed else v1
                        cmps = {0: False, 1: a < b, 2: a == b, 3: a <= b, 4: a > b, 5: a != b, 6: a >= b, 7: True}
                        res = cmps[cop] and acc
                        if dp < 7:
                            preds[dp] = res
                        th["pc"] += 16
                    elif mnem == "FSETP":
                        (v0, n0, a0), (v1, n1, a1), _, _ = self._get_alu_srcs(ins, regs)
                        cop = bits(raw, 76, 79)
                        dp = bits(raw, 81, 83)
                        ap = bits(raw, 87, 89)
                        ai = bits(raw, 90, 90)
                        acc = self._eval_pred(preds, ap, ai)
                        fa = self._fmod(v0, n0, a0)
                        fb = self._fmod(v1, n1, a1)
                        nan = math.isnan(fa) or math.isnan(fb)
                        if cop == 1: r = (not nan) and fa < fb
                        elif cop == 2: r = (not nan) and fa == fb
                        elif cop == 3: r = (not nan) and fa <= fb
                        elif cop == 4: r = (not nan) and fa > fb
                        elif cop == 5: r = (not nan) and fa != fb
                        elif cop == 6: r = (not nan) and fa >= fb
                        else: r = False
                        if dp < 7:
                            preds[dp] = r and acc
                        th["pc"] += 16
                    elif mnem == "FADD":
                        (v0, n0, a0), (v1, n1, a1), (v2, n2, a2), _ = self._get_alu_srcs(ins, regs)
                        fa = self._fmod(v0, n0, a0)
                        fb = self._fmod(v2, n2, a2) if ins["form"] in (2, 3) else self._fmod(v1, n1, a1)
                        r = fa + fb
                        if bits(raw, 77, 77):  # .SAT
                            r = 0.0 if math.isnan(r) else max(0.0, min(1.0, r))
                        if dst != GPR_RZ:
                            regs[dst] = u32_from_f32(r)
                        th["pc"] += 16
                    elif mnem == "FMUL":
                        (v0, n0, a0), (v1, n1, a1), _, _ = self._get_alu_srcs(ins, regs)
                        r = self._fmod(v0, n0, a0) * self._fmod(v1, n1, a1)
                        if bits(raw, 77, 77):
                            r = 0.0 if math.isnan(r) else max(0.0, min(1.0, r))
                        if dst != GPR_RZ:
                            regs[dst] = u32_from_f32(r)
                        th["pc"] += 16
                    elif mnem == "FFMA":
                        (v0, n0, a0), (v1, n1, a1), (v2, n2, a2), _ = self._get_alu_srcs(ins, regs)
                        r = self._fmod(v0, n0, a0) * self._fmod(v1, n1, a1) + self._fmod(v2, n2, a2)
                        if bits(raw, 77, 77):
                            r = 0.0 if math.isnan(r) else max(0.0, min(1.0, r))
                        if dst != GPR_RZ:
                            regs[dst] = u32_from_f32(r)
                        th["pc"] += 16
                    elif mnem == "FMNMX":
                        (v0, n0, a0), (v1, n1, a1), _, _ = self._get_alu_srcs(ins, regs)
                        fa = self._fmod(v0, n0, a0)
                        fb = self._fmod(v1, n1, a1)
                        mp = bits(raw, 87, 89)
                        mi = bits(raw, 90, 90)
                        is_min = self._eval_pred(preds, mp, mi)
                        r = min(fa, fb) if is_min else max(fa, fb)
                        if dst != GPR_RZ:
                            regs[dst] = u32_from_f32(r)
                        th["pc"] += 16
                    elif mnem == "MUFU":
                        _, (v1, n1, a1), _, _ = self._get_alu_srcs(ins, regs)
                        f = self._fmod(v1, n1, a1)
                        sub = bits(raw, 74, 79)
                        if sub == 0: r = math.cos(f * 2.0 * math.pi)
                        elif sub == 1: r = math.sin(f * 2.0 * math.pi)
                        elif sub == 2: r = 2.0 ** f
                        elif sub == 3: r = math.log2(f) if f > 0 else float("-inf")
                        elif sub == 4: r = (1.0 / f) if f != 0.0 else float("inf")
                        elif sub == 5: r = (1.0 / math.sqrt(f)) if f > 0 else float("inf")
                        elif sub == 8: r = math.sqrt(f) if f >= 0 else float("nan")
                        else: raise ValueError(f"Unknown MUFU subop {sub}")
                        if dst != GPR_RZ:
                            regs[dst] = u32_from_f32(r)
                        th["pc"] += 16
                    elif mnem == "FRND":
                        _, (v1, n1, a1), _, _ = self._get_alu_srcs(ins, regs)
                        f = self._fmod(v1, n1, a1)
                        rnd = bits(raw, 78, 79)
                        if rnd == 1: r = float(math.floor(f))
                        elif rnd == 2: r = float(math.ceil(f))
                        elif rnd == 3: r = float(math.trunc(f))
                        else: r = float(round(f))
                        if dst != GPR_RZ:
                            regs[dst] = u32_from_f32(r)
                        th["pc"] += 16
                    elif mnem == "I2F":
                        _, (v1, _, _), _, _ = self._get_alu_srcs(ins, regs)
                        signed = bits(raw, 74, 74)
                        f = float(s32(v1)) if signed else float(u32(v1))
                        if dst != GPR_RZ:
                            regs[dst] = u32_from_f32(f)
                        th["pc"] += 16
                    elif mnem == "F2I":
                        _, (v1, n1, a1), _, _ = self._get_alu_srcs(ins, regs)
                        f = self._fmod(v1, n1, a1)
                        signed = bits(raw, 72, 72)
                        rnd = bits(raw, 78, 79)
                        if math.isnan(f):
                            iv = 0
                        else:
                            if rnd == 3: iv = int(math.trunc(f))
                            elif rnd == 1: iv = int(math.floor(f))
                            elif rnd == 2: iv = int(math.ceil(f))
                            else: iv = int(round(f))
                            if signed:
                                iv = max(-0x80000000, min(0x7FFFFFFF, iv))
                            else:
                                iv = max(0, min(0xFFFFFFFF, iv))
                        if dst != GPR_RZ:
                            regs[dst] = u32(iv)
                        th["pc"] += 16
                    elif mnem == "F2F":
                        _, (v1, _, _), _, _ = self._get_alu_srcs(ins, regs)
                        dst_sz = bits(raw, 75, 76)
                        src_sz = bits(raw, 84, 85)
                        if src_sz == 1 and dst_sz == 2:
                            res = u32_from_f32(f16_to_f32(v1 & 0xFFFF))
                        elif src_sz == 2 and dst_sz == 1:
                            res = f32_to_f16(f32_from_u32(v1))
                        else:
                            res = v1
                        if dst != GPR_RZ:
                            regs[dst] = u32(res)
                        th["pc"] += 16
                    elif mnem == "LDG":
                        ar = ins["src0"]
                        assert ar % 2 == 0, f"LDG.E unaligned addr reg R{ar}"
                        off24 = sext(bits(raw, 40, 63), 24)
                        addr = (regs[ar] | (regs[ar + 1] << 32)) + off24
                        if dst != GPR_RZ:
                            regs[dst] = self.read_mem32(addr)
                        th["pc"] += 16
                    elif mnem == "STG":
                        ar = ins["src0"]
                        assert ar % 2 == 0, f"STG.E unaligned addr reg R{ar}"
                        dr = bits(raw, 32, 39)
                        off24 = sext(bits(raw, 40, 63), 24)
                        addr = (regs[ar] | (regs[ar + 1] << 32)) + off24
                        self.write_mem32(addr, regs[dr] if dr != GPR_RZ else 0)
                        th["pc"] += 16
                    elif mnem == "LDS":
                        ar = ins["src0"]
                        off24 = sext(bits(raw, 40, 63), 24)
                        addr = (regs[ar] + off24) & 0xFFFF
                        val = struct.unpack_from("<I", shared, addr)[0]
                        if dst != GPR_RZ:
                            regs[dst] = val
                        th["pc"] += 16
                    elif mnem == "STS":
                        ar = ins["src0"]
                        dr = bits(raw, 32, 39)
                        off24 = sext(bits(raw, 40, 63), 24)
                        addr = (regs[ar] + off24) & 0xFFFF
                        struct.pack_into("<I", shared, addr, u32(regs[dr] if dr != GPR_RZ else 0))
                        th["pc"] += 16
                    elif mnem == "ATOMG":
                        ar = ins["src0"]
                        assert ar % 2 == 0, f"ATOMG.E unaligned addr reg R{ar}"
                        dr = bits(raw, 32, 39)
                        off24 = sext(bits(raw, 40, 63), 24)
                        addr = (regs[ar] | (regs[ar + 1] << 32)) + off24
                        atype = bits(raw, 73, 75)
                        aop = bits(raw, 87, 90)
                        old = self.read_mem32(addr)
                        val = regs[dr] if dr != GPR_RZ else 0
                        if aop == 0 and atype == 0:  # ADD.U32
                            new = u32(old + val)
                        elif aop == 0 and atype == 3:  # ADD.F32
                            new = u32_from_f32(f32_from_u32(old) + f32_from_u32(val))
                        else:
                            raise ValueError(f"Unsupported ATOMG op={aop} type={atype}")
                        self.write_mem32(addr, new)
                        if dst != GPR_RZ:
                            regs[dst] = old
                        th["pc"] += 16
                    elif mnem == "ATOMG.CAS":
                        ar = ins["src0"]
                        assert ar % 2 == 0, f"ATOMG.CAS unaligned addr reg R{ar}"
                        cmpr_r = bits(raw, 32, 39)
                        data_r = bits(raw, 64, 71)
                        off24 = sext(bits(raw, 40, 63), 24)
                        addr = (regs[ar] | (regs[ar + 1] << 32)) + off24
                        old = self.read_mem32(addr)
                        cmpr = regs[cmpr_r] if cmpr_r != GPR_RZ else 0
                        data = regs[data_r] if data_r != GPR_RZ else 0
                        if old == cmpr:
                            self.write_mem32(addr, data)
                        if dst != GPR_RZ:
                            regs[dst] = old
                        th["pc"] += 16
                    elif mnem in ("ALD", "AST", "IPA", "TEX.B", "TEX"):
                        # Graphics instructions decode-verified; advance PC
                        th["pc"] += 16
                    else:
                        raise ValueError(f"Unhandled SASS op {mnem} at 0x{th['pc']:x}")

            if not progressed:
                raise RuntimeError("WARP DEADLOCK DETECTED (BSSY/BSYNC/BAR.SYNC never converged!)")

        raise RuntimeError(f"Exceeded max_steps={max_steps} (infinite loop or deadlock)")


def test_native_hello_calibration(bin_path):
    """Calibrate decoder & 32-lane warp emulator on real nvcc -arch=sm_70 binary."""
    code = open(bin_path, "rb").read()
    insns = lint_shader(code, sm=70, strict_sapphire=False)
    assert len(insns) == 16
    # Build CUDA CB0 from nvdriver/src/nvidia/src/compute/gv100.rs:
    # 0x00: blockDim=(64,1,1), 0x160: output_va, 0x168: seed, 0x16c: count=64
    cb0 = bytearray(368)
    out_va = 0x100000
    seed = 0x12345678
    count = 64
    struct.pack_into("<III", cb0, 0x00, 64, 1, 1)
    struct.pack_into("<QII", cb0, 0x160, out_va, seed, count)
    emu = WarpEmulator(code, sm=70, cb0=cb0)
    emu.run_grid(grid=(1, 1, 1), block=(64, 1, 1))
    for i in range(64):
        got = emu.read_mem32(out_va + i * 4)
        exp = u32(seed ^ u32(i * 0x9E3779B9))
        if got != exp:
            raise AssertionError(f"native_hello_sm70 mismatch at lane {i}: got 0x{got:08x}, exp 0x{exp:08x}")
    print("CALIBRATION PASS: real nvcc SM70 native_hello_sm70.bin executed 64/64 lanes bit-exact!")


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--calibrate":
        test_native_hello_calibration(sys.argv[2])
    else:
        print("Usage: nvidia_sass_emu.py --calibrate <native_hello_sm70.bin>")
