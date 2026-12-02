#!/usr/bin/env python3
"""Wave 4 KDP v1 verification harness:
  - KDP chunked resumable bulk transfer (multi-frame > 3072 B, CRC per frame, mid-offset resume)
  - AArch64 full SVE (Z0-Z31, P0-P15, FFR) + SME (SVCR, ZA SVL*SVL) + SME2 (ZT0) at 128/256/512/2048b
  - x86-16 real-mode hardware DR0-DR7 execute breakpoints & write/RW watchpoints
"""
import os
import socket
import struct
import sys
import time

KDP_MAGIC = 0x3150444B
KDP_STREAM_CONTROL = 0
KDP_STREAM_STOP = 1
KDP_STREAM_BULK = 3

KDP_FLAG_REPLY = 0x0001
KDP_FLAG_ERROR = 0x0002

KDP_MSG_HELLO = 0x0001
KDP_MSG_TARGET_DESC = 0x0003
KDP_MSG_STOP_NOTIFY = 0x0004
KDP_MSG_READ_REGS = 0x0010
KDP_MSG_WRITE_REGS = 0x0011
KDP_MSG_READ_MEM = 0x0012
KDP_MSG_BULK_READ = 0x0016
KDP_MSG_BULK_WRITE = 0x0017
KDP_MSG_BP_SET = 0x0020
KDP_MSG_BP_CLEAR = 0x0021
KDP_MSG_WP_SET = 0x0022
KDP_MSG_WP_CLEAR = 0x0023
KDP_MSG_STEP = 0x0030
KDP_MSG_CONTINUE = 0x0031

KDP_BANK_CORE = 0
KDP_BANK_FP = 1
KDP_BANK_SVE = 2
KDP_BANK_SME = 4
KDP_BANK_ZA = 5
KDP_BANK_ZT0 = 6

KDP_BULK_KIND_REGS = 0
KDP_BULK_KIND_MEM = 1
KDP_BULK_FLAG_MORE = 0x0001
KDP_BULK_FLAG_LAST = 0x0002

KDP_TLV_BULK_XFER = 0x000F

KDP_ERR_BAD_CRC = 2
KDP_STOP_SW_BP = 3
KDP_STOP_HW_BP = 4
KDP_STOP_STEP = 5
KDP_STOP_WATCHPOINT = 6
KDP_STOP_APP_TRAP = 7


def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ (0x82F63B78 if (crc & 1) else 0)
    return crc ^ 0xFFFFFFFF


def cobs_encode(data: bytes) -> bytes:
    out = bytearray([0])
    code_idx = 0
    code = 1
    for b in data:
        if b == 0:
            out[code_idx] = code
            code_idx = len(out)
            out.append(0)
            code = 1
        else:
            out.append(b)
            code += 1
            if code == 0xFF:
                out[code_idx] = 0xFF
                code_idx = len(out)
                out.append(0)
                code = 1
    out[code_idx] = code
    out.append(0)
    return bytes(out)


def cobs_decode(data: bytes) -> bytes:
    out = bytearray()
    i = 0
    n = len(data)
    while i < n:
        code = data[i]
        i += 1
        if code == 0 or i + code - 1 > n:
            raise ValueError("bad COBS")
        out.extend(data[i : i + code - 1])
        i += code - 1
        if code < 0xFF and i < n:
            out.append(0)
    return bytes(out)


class KdpClient:
    def __init__(self, sock_path: str, timeout: float = 15.0):
        deadline = time.monotonic() + timeout
        self.sock = None
        while time.monotonic() < deadline:
            if os.path.exists(sock_path):
                s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                s.settimeout(timeout)
                try:
                    s.connect(sock_path)
                    self.sock = s
                    break
                except (ConnectionRefusedError, FileNotFoundError):
                    s.close()
            time.sleep(0.02)
        if self.sock is None:
            raise TimeoutError(f"timed out connecting to KDP socket {sock_path}")
        self.buf = bytearray()
        self.req_id = 1
        self.seq = 1
        self.stop_gen = 0

    def wait_ready(self):
        """Wait for stub's initial 0x00 COBS readiness delimiter from kdp_server.enter_stop.

        Prevents transmitting HELLO into the 16-byte COM1 UART FIFO before BIOS/stub
        initialization completes (which otherwise overflows the FIFO and yields KDP_ERR_BAD_LEN).
        """
        while 0 not in self.buf:
            chunk = self.sock.recv(256)
            if not chunk:
                raise EOFError("EOF waiting for KDP stub 0x00 readiness delimiter")
            self.buf.extend(chunk)
        idx = self.buf.index(0)
        del self.buf[: idx + 1]

    def close(self):
        self.sock.close()

    def _build_frame(self, mtype: int, stream: int, payload: bytes, corrupt_crc: bool = False) -> bytes:
        rid = self.req_id
        self.req_id += 1
        sq = self.seq
        self.seq += 1
        hdr = struct.pack("<IHBBHHIQQII", KDP_MAGIC, 40, 1, 0, mtype, 0, stream, rid, sq, len(payload), 0)
        c = crc32c(hdr + payload)
        if corrupt_crc:
            c ^= 0x12345678
        return hdr[:-4] + struct.pack("<I", c) + payload

    def recv_frame(self):
        while True:
            if 0 in self.buf:
                idx = self.buf.index(0)
                enc = bytes(self.buf[:idx])
                del self.buf[: idx + 1]
                if not enc:
                    continue
                raw = cobs_decode(enc)
                if len(raw) < 40:
                    raise RuntimeError(f"short frame {len(raw)}")
                hdr = struct.unpack("<IHBBHHIQQII", raw[:40])
                magic, hbytes, maj, _min, mtype, flags, stream, rid, seq, plen, rx_crc = hdr
                assert magic == KDP_MAGIC and hbytes == 40 and maj == 1
                assert len(raw) == 40 + plen
                chk = raw[:36] + b"\x00\x00\x00\x00" + raw[40:]
                assert crc32c(chk) == rx_crc, "RX CRC32C mismatch!"
                return hdr, raw[40:]
            chunk = self.sock.recv(8192)
            if not chunk:
                raise EOFError("EOF on KDP socket")
            self.buf.extend(chunk)

    def rpc(self, mtype: int, payload: bytes, stream: int = KDP_STREAM_CONTROL, corrupt_crc: bool = False):
        frame = self._build_frame(mtype, stream, payload, corrupt_crc=corrupt_crc)
        self.sock.sendall(cobs_encode(frame))
        return self.recv_frame()

    def hello(self):
        self.wait_ready()
        hdr, pay = self.rpc(KDP_MSG_HELLO, struct.pack("<BBHI", 1, 0, 0, 3072))
        assert not (hdr[5] & KDP_FLAG_ERROR), f"HELLO error: {pay}"
        self.stop_gen = struct.unpack("<Q", pay[16:24])[0]
        tlvs = {}
        off = 32
        while off + 4 <= len(pay):
            tag, tlen = struct.unpack("<HH", pay[off : off + 4])
            off += 4
            if tlen == 4:
                tlvs[tag] = struct.unpack("<I", pay[off : off + 4])[0]
            off += tlen
        return tlvs

    def target_desc(self):
        hdr, pay = self.rpc(KDP_MSG_TARGET_DESC, b"")
        assert not (hdr[5] & KDP_FLAG_ERROR)
        return struct.unpack("<IBBBBIIIIII", pay[:32])

    def write_reg(self, bank: int, idx: int, val: int):
        pay = struct.pack("<QIIIIQ", self.stop_gen, bank, 1, idx, 0, val)
        hdr, rep = self.rpc(KDP_MSG_WRITE_REGS, pay)
        assert not (hdr[5] & KDP_FLAG_ERROR), f"WRITE_REGS err: {rep}"

    def read_regs(self, bank: int) -> bytes:
        hdr, rep = self.rpc(KDP_MSG_READ_REGS, struct.pack("<QII", self.stop_gen, bank, 0))
        assert not (hdr[5] & KDP_FLAG_ERROR), f"READ_REGS({bank}) err: {struct.unpack('<II', rep)}"
        _sg, _b, avail = struct.unpack("<QII", rep[:16])
        return rep[16 : 16 + avail]

    def bp_set(self, kind: int, size: int, addr: int) -> int:
        hdr, rep = self.rpc(KDP_MSG_BP_SET, struct.pack("<QIIQ", self.stop_gen, kind, size, addr))
        assert not (hdr[5] & KDP_FLAG_ERROR), f"BP_SET err: {struct.unpack('<II', rep)}"
        bp_id, status = struct.unpack("<II", rep[:8])
        assert status == 0
        return bp_id

    def wp_set(self, access: int, size: int, addr: int) -> int:
        hdr, rep = self.rpc(KDP_MSG_WP_SET, struct.pack("<QIIQ", self.stop_gen, access, size, addr))
        assert not (hdr[5] & KDP_FLAG_ERROR), f"WP_SET err: {struct.unpack('<II', rep)}"
        wp_id, status = struct.unpack("<II", rep[:8])
        assert status == 0
        return wp_id

    def cont_and_wait(self):
        hdr, _ = self.rpc(KDP_MSG_CONTINUE, struct.pack("<QII", self.stop_gen, 0, 0))
        assert not (hdr[5] & KDP_FLAG_ERROR)
        shdr, spay = self.recv_frame()
        assert shdr[4] == KDP_MSG_STOP_NOTIFY and shdr[6] == KDP_STREAM_STOP
        sg, reason, core, pc, detail = struct.unpack("<QIIQQ", spay[:32])
        self.stop_gen = sg
        return reason, core, pc, detail

    def bulk_read_bank(self, bank: int, chunk_size: int = 2048, inject_crc_fault_at: int = -1) -> tuple[bytes, int]:
        out = bytearray()
        offset = 0
        cseq = 0
        frames = 0
        total = None
        while True:
            if inject_crc_fault_at == cseq:
                # Inject a corrupted CRC frame mid-transfer and verify stub rejects it with KDP_ERR_BAD_CRC,
                # then resume directly from `offset` without restarting from 0!
                req = struct.pack("<QIIQIIII", self.stop_gen, KDP_BULK_KIND_REGS, bank, 0, offset, chunk_size, cseq, 0)
                ehdr, epay = self.rpc(KDP_MSG_BULK_READ, req, stream=KDP_STREAM_BULK, corrupt_crc=True)
                assert (ehdr[5] & KDP_FLAG_ERROR) and struct.unpack("<II", epay[:8])[0] == KDP_ERR_BAD_CRC
                inject_crc_fault_at = -1
            req = struct.pack("<QIIQIIII", self.stop_gen, KDP_BULK_KIND_REGS, bank, 0, offset, chunk_size, cseq, 0)
            hdr, rep = self.rpc(KDP_MSG_BULK_READ, req, stream=KDP_STREAM_BULK)
            assert not (hdr[5] & KDP_FLAG_ERROR), f"BULK_READ(bank={bank}) err: {struct.unpack('<II', rep)}"
            assert hdr[6] == KDP_STREAM_BULK
            _sg, tot, roff, clen, rseq, flags, status = struct.unpack("<QIIIIII", rep[:32])
            assert status == 0 and roff == offset and rseq == cseq
            data = rep[32 : 32 + clen]
            out.extend(data)
            frames += 1
            total = tot
            offset += clen
            cseq += 1
            if (flags & KDP_BULK_FLAG_LAST) or offset >= total or clen == 0:
                break
        assert len(out) == total, f"bank {bank}: got {len(out)} != total {total}"
        return bytes(out), frames

    def bulk_write_bank(self, bank: int, data: bytes, chunk_size: int = 2048) -> int:
        offset = 0
        cseq = 0
        frames = 0
        while offset < len(data):
            chunk = data[offset : offset + chunk_size]
            fl = KDP_BULK_FLAG_LAST if (offset + len(chunk) >= len(data)) else KDP_BULK_FLAG_MORE
            req = struct.pack("<QIIQIIII", self.stop_gen, KDP_BULK_KIND_REGS, bank, 0, offset, len(chunk), cseq, fl) + chunk
            hdr, rep = self.rpc(KDP_MSG_BULK_WRITE, req, stream=KDP_STREAM_BULK)
            assert not (hdr[5] & KDP_FLAG_ERROR), f"BULK_WRITE(bank={bank}) err: {struct.unpack('<II', rep)}"
            assert hdr[6] == KDP_STREAM_BULK
            _sg, roff, written, rseq, status = struct.unpack("<QIIII", rep[:24])
            assert status == 0 and roff == offset and written == len(chunk) and rseq == cseq
            offset += written
            cseq += 1
            frames += 1
        return frames

    def bulk_read_mem(self, addr: int, total_len: int, chunk_size: int = 2048, inject_crc_fault_at: int = -1) -> tuple[bytes, int]:
        out = bytearray()
        offset = 0
        cseq = 0
        frames = 0
        while offset < total_len:
            want = min(chunk_size, total_len - offset)
            if inject_crc_fault_at == cseq:
                req = struct.pack("<QIIQIIII", self.stop_gen, KDP_BULK_KIND_MEM, 0, addr, offset, want, cseq, 0)
                ehdr, epay = self.rpc(KDP_MSG_BULK_READ, req, stream=KDP_STREAM_BULK, corrupt_crc=True)
                assert (ehdr[5] & KDP_FLAG_ERROR) and struct.unpack("<II", epay[:8])[0] == KDP_ERR_BAD_CRC
                inject_crc_fault_at = -1
            req = struct.pack("<QIIQIIII", self.stop_gen, KDP_BULK_KIND_MEM, 0, addr, offset, want, cseq, 0)
            hdr, rep = self.rpc(KDP_MSG_BULK_READ, req, stream=KDP_STREAM_BULK)
            assert not (hdr[5] & KDP_FLAG_ERROR)
            assert hdr[6] == KDP_STREAM_BULK
            _sg, _tot, roff, clen, rseq, _flags, status = struct.unpack("<QIIIIII", rep[:32])
            assert status == 0 and roff == offset and rseq == cseq and clen == want
            out.extend(rep[32 : 32 + clen])
            offset += clen
            cseq += 1
            frames += 1
        return bytes(out), frames

    def bulk_write_mem(self, addr: int, data: bytes, chunk_size: int = 2048) -> int:
        offset = 0
        cseq = 0
        frames = 0
        while offset < len(data):
            chunk = data[offset : offset + chunk_size]
            req = struct.pack("<QIIQIIII", self.stop_gen, KDP_BULK_KIND_MEM, 0, addr, offset, len(chunk), cseq, 0) + chunk
            hdr, rep = self.rpc(KDP_MSG_BULK_WRITE, req, stream=KDP_STREAM_BULK)
            assert not (hdr[5] & KDP_FLAG_ERROR)
            assert hdr[6] == KDP_STREAM_BULK
            _sg, roff, written, rseq, status = struct.unpack("<QIIII", rep[:24])
            assert status == 0 and roff == offset and written == len(chunk) and rseq == cseq
            offset += written
            cseq += 1
            frames += 1
        return frames


def verify_sve_sme(sock_path: str, expected_vl_bits: int, expect_sme: int):
    cli = KdpClient(sock_path)
    try:
        tlvs = cli.hello()
        assert tlvs.get(KDP_TLV_BULK_XFER) == 1, f"missing KDP_TLV_BULK_XFER: {tlvs}"

        # 1. Verify multi-frame chunked bulk memory transfer (> 3072 B) + mid-transfer CRC fault & resume!
        mem_addr = 0x40580000
        mem_pat = bytes(((i * 53 + 0x19) & 0xFF) for i in range(8192))
        wframes = cli.bulk_write_mem(mem_addr, mem_pat, chunk_size=2048)
        got_mem, rframes = cli.bulk_read_mem(mem_addr, 8192, chunk_size=2048, inject_crc_fault_at=2)
        assert got_mem == mem_pat, "8192B chunked bulk memory round-trip mismatch!"
        print(f"  [ok] KDP bulk mem 8192B ({wframes}W/{rframes}R frames) + mid-offset CRC fault & resume")

        # 2. Run guest to brk #1 (sve_stop_1)
        reason, _core, pc, _detail = cli.cont_and_wait()
        assert reason == KDP_STOP_APP_TRAP, f"expected APP_TRAP at sve_stop_1, got {reason}"

        vl = expected_vl_bits // 8
        pl = vl // 8
        expected_sve_len = 8 + 32 * vl + 16 * pl + pl

        # Read full KDP_BANK_SVE via chunked bulk transfer (inject CRC error mid-transfer if > 1 frame)
        chunk_sz = 2048 if expected_sve_len > 2048 else 256
        sve_raw, sve_frames = cli.bulk_read_bank(KDP_BANK_SVE, chunk_size=chunk_sz, inject_crc_fault_at=1)
        assert len(sve_raw) == expected_sve_len, f"SVE len {len(sve_raw)} != {expected_sve_len}"
        rx_vl, rx_flags = struct.unpack("<II", sve_raw[:8])
        assert rx_vl == vl, f"SVE vl_bytes={rx_vl} != expected {vl} ({expected_vl_bits}-bit)"
        assert (rx_flags & 5) == 5, f"SVE flags={hex(rx_flags)} expected SVE+FFR valid"

        # Verify guest-written Z0..Z31, P0..P15, FFR
        exp_z = bytearray()
        for r in range(32):
            for b in range(vl):
                exp_z.append((r * 37 + b * 13 + 0xA5) & 0xFF)
        exp_p = bytearray()
        for p in range(16):
            for b in range(pl):
                exp_p.append((p * 29 + b * 7 + 0x5A) & 0xFF)
        exp_ffr = bytearray(((b * 17 + 0xC3) & 0xFF) for b in range(pl))

        exp_body = bytes(exp_z + exp_p + exp_ffr)
        assert sve_raw[8:] == exp_body, f"SVE VL={expected_vl_bits}b guest pattern mismatch!"

        # Write NEW deterministic Z0..Z31, P0..P15, FFR via chunked bulk write
        new_z = bytearray(((r * 41 + b * 23 + 0x2B) & 0xFF) for r in range(32) for b in range(vl))
        new_p = bytearray(((p * 19 + b * 11 + 0x6D) & 0xFF) for p in range(16) for b in range(pl))
        new_ffr = bytearray(((b * 31 + 0x9E) & 0xFF) for b in range(pl))
        new_body = bytes(new_z + new_p + new_ffr)
        new_sve = struct.pack("<II", vl, rx_flags) + new_body
        wf = cli.bulk_write_bank(KDP_BANK_SVE, new_sve, chunk_size=chunk_sz)

        # Advance PC past brk #1 (+4) and resume to brk #2 (sve_stop_2)
        cli.write_reg(KDP_BANK_CORE, 32, pc + 4)
        reason, _core, pc2, _detail = cli.cont_and_wait()
        assert reason == KDP_STOP_APP_TRAP, f"expected APP_TRAP at sve_stop_2, got {reason}"

        # Read guest's stored dump at 0x40510000 and verify EVERY byte!
        guest_dump, _ = cli.bulk_read_mem(0x40510000, len(new_body), chunk_size=2048)
        assert guest_dump == new_body, f"SVE VL={expected_vl_bits}b host->guest write mismatch!"
        print(f"  [ok] AArch64 SVE VL={expected_vl_bits}b ({expected_sve_len}B, {sve_frames}R/{wf}W frames): Z0-Z31, P0-P15, FFR read+write+guest-verify")

        # 3. Phase 2: SME + SME2 (ZA array SVL*SVL + ZT0 64B)
        if expect_sme:
            cli.write_reg(KDP_BANK_CORE, 32, pc2 + 4)
            reason, _core, pc3, _detail = cli.cont_and_wait()
            assert reason == KDP_STOP_APP_TRAP, f"expected APP_TRAP at sme_stop_1, got {reason}"

            sme_raw, _ = cli.bulk_read_bank(KDP_BANK_SME, chunk_size=64)
            svcr, svl, sme_flags = struct.unpack("<QII", sme_raw)
            assert svcr == 3, f"expected SVCR=3 (SM|ZA), got {svcr}"
            assert (sme_flags & 9) == 9, f"expected SME present + ZA active, flags={hex(sme_flags)}"
            has_sme2 = bool(sme_flags & 2)

            # Read ZA (SVL*SVL bytes) via multi-frame chunked transfer
            za_size = svl * svl
            za_chunk = 2048 if za_size > 2048 else 256
            za_raw, za_rframes = cli.bulk_read_bank(KDP_BANK_ZA, chunk_size=za_chunk, inject_crc_fault_at=1 if za_size > za_chunk else -1)
            assert len(za_raw) == za_size
            exp_za = bytes(((r * 31 + c * 11 + 0x3C) & 0xFF) for r in range(svl) for c in range(svl))
            assert za_raw == exp_za, f"SME ZA ({svl}x{svl}={za_size}B) guest pattern mismatch!"

            new_za = bytes(((r * 47 + c * 13 + 0x81) & 0xFF) for r in range(svl) for c in range(svl))
            za_wframes = cli.bulk_write_bank(KDP_BANK_ZA, new_za, chunk_size=2048)

            new_zt0 = None
            if has_sme2:
                zt0_raw, _ = cli.bulk_read_bank(KDP_BANK_ZT0, chunk_size=64)
                exp_zt0 = bytes(((i * 19 + 0x71) & 0xFF) for i in range(64))
                assert zt0_raw == exp_zt0, "SME2 ZT0 guest pattern mismatch!"
                new_zt0 = bytes(((i * 29 + 0x42) & 0xFF) for i in range(64))
                cli.bulk_write_bank(KDP_BANK_ZT0, new_zt0, chunk_size=64)

            cli.write_reg(KDP_BANK_CORE, 32, pc3 + 4)
            reason, _core, _pc4, _detail = cli.cont_and_wait()
            assert reason == KDP_STOP_APP_TRAP, f"expected APP_TRAP at sme_stop_2, got {reason}"

            guest_za, _ = cli.bulk_read_mem(0x40550000, za_size, chunk_size=2048)
            assert guest_za == new_za, f"SME ZA ({za_size}B) host->guest write mismatch!"

            zt0_msg = ""
            if has_sme2:
                guest_zt0, _ = cli.bulk_read_mem(0x40570000, 64, chunk_size=64)
                assert guest_zt0 == new_zt0, "SME2 ZT0 host->guest write mismatch!"
                zt0_msg = " + SME2 ZT0 (64B)"
            print(f"  [ok] AArch64 SME SVCR={svcr}, SVL={svl*8}b, ZA={za_size}B ({za_rframes}R/{za_wframes}W frames){zt0_msg} read+write+guest-verify")
    finally:
        cli.close()


def verify_x16_hw(sock_path: str):
    cli = KdpClient(sock_path)
    try:
        tlvs = cli.hello()
        assert tlvs.get(KDP_TLV_BULK_XFER) == 1
        desc = cli.target_desc()
        arch_id, _endian, ptr_bytes, _priv, _pad, hw_bp, hw_wp = desc[:7]
        assert arch_id == 3 and ptr_bytes == 2 and hw_bp == 4 and hw_wp == 4, f"bad x16 desc: {desc}"

        # Set DR0 HW execute BP at linear 0x900A (CS=0x0000, IP=0x900A)
        hwbp_id = cli.bp_set(2, 1, 0x900A)
        # Set DR1 HW write watchpoint (2 bytes) at linear 0x10200 (DS=0x1000, off=0x0200)
        wp_w_id = cli.wp_set(1, 2, 0x10200)
        # Set DR2 HW read/write watchpoint (2 bytes) at linear 0x10204 (DS=0x1000, off=0x0204)
        wp_rw_id = cli.wp_set(3, 2, 0x10204)

        # Hit DR0 HW execute BP on all 3 loop iterations (verifies real-mode DR0 + step-over without RF!)
        for expected_cx in (1, 2, 3):
            reason, _core, pc, detail = cli.cont_and_wait()
            assert reason == KDP_STOP_HW_BP, f"iter {expected_cx}: expected HW_BP, got reason={reason} pc={hex(pc)}"
            assert pc == 0x900A and detail == hwbp_id, f"pc={hex(pc)} detail={detail}"
            regs = struct.unpack("<24Q", cli.read_regs(KDP_BANK_CORE))
            cx = regs[2] & 0xFFFF
            dr6 = regs[20]
            assert cx == expected_cx, f"expected CX={expected_cx}, got {cx}"
            assert (dr6 & 1) == 1, f"expected DR6.B0 set, got {hex(dr6)}"

        # Continue -> hit DR1 HW write watchpoint at DS:0x0200 (linear 0x10200)
        reason, _core, pc, detail = cli.cont_and_wait()
        assert reason == KDP_STOP_WATCHPOINT and detail == wp_w_id, f"expected write WP {wp_w_id}, got reason={reason} detail={detail}"
        val_w = struct.unpack("<H", cli.bulk_read_mem(0x10200, 2)[0])[0]
        assert val_w == 0xBEEF, f"expected [0x10200]==0xBEEF, got {hex(val_w)}"

        # Continue -> hit DR2 HW RW watchpoint on read of DS:0x0204 (linear 0x10204)
        reason, _core, pc, detail = cli.cont_and_wait()
        assert reason == KDP_STOP_WATCHPOINT and detail == wp_rw_id, f"expected RW WP {wp_rw_id}, got reason={reason} detail={detail}"
        regs = struct.unpack("<24Q", cli.read_regs(KDP_BANK_CORE))
        assert (regs[3] & 0xFFFF) == 0x4321, f"expected DX==0x4321, got {hex(regs[3])}"

        # Continue to int3 completion -> verify final store [0x10208] == 6 + 0x4321 = 0x4327
        reason, _core, pc, _detail = cli.cont_and_wait()
        assert reason == KDP_STOP_APP_TRAP
        final_val = struct.unpack("<H", cli.bulk_read_mem(0x10208, 2)[0])[0]
        assert final_val == 0x4327, f"expected [0x10208]==0x4327, got {hex(final_val)}"
        print("  [ok] x86-16 real-mode DR0 HW exec BP (3x loop + step-over), DR1 write WP (0xBEEF), DR2 RW WP (0x4321), final 0x4327")
    finally:
        cli.close()


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "sve-sme":
        verify_sve_sme(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
    elif mode == "x16-hw":
        verify_x16_hw(sys.argv[2])
    else:
        raise SystemExit(f"unknown mode: {mode}")
