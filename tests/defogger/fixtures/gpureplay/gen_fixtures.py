#!/usr/bin/env python3
"""Generate deterministic CRC32C-verified KTR v1 fixtures with KGRP blobs for offline gpureplay tests."""
import os
import struct
import sys

# Castagnoli CRC32C (matches tools/defogger/trace/crc.asm)
def _make_crc32c_table():
    poly = 0x82F63B78
    tbl = []
    for i in range(256):
        c = i
        for _ in range(8):
            c = (c >> 1) ^ poly if (c & 1) else (c >> 1)
        tbl.append(c)
    return tbl

_CRC32C_TBL = _make_crc32c_table()

def crc32c(data: bytes, init: int = 0) -> int:
    c = init ^ 0xFFFFFFFF
    for b in data:
        c = _CRC32C_TBL[(c ^ b) & 0xFF] ^ (c >> 8)
    return c ^ 0xFFFFFFFF

KTR_FILE_MAGIC    = 0x3152544B
KTR_CHUNK_MAGIC   = 0x4352544B
KTR_TRAILER_MAGIC = 0x4552544B
KTR_CHUNK_BLOB    = 8
GPU_KTR_SOURCE_ID = 0x00004750

KGRP_MAGIC        = 0x5052474B
KGRP_SUBMIT_GLOBAL = 0xFFFFFFFF
KGRP_REC_DEVICE   = 1
KGRP_REC_BO       = 3
KGRP_REC_VA       = 4
KGRP_REC_BO_PRE   = 5
KGRP_REC_IB       = 6
KGRP_REC_BO_POST  = 7

# AMD PM4 Type-3 helpers
def pkt3(op: int, count_m1: int, shader_type: int = 1) -> int:
    return (3 << 30) | ((count_m1 & 0x3FFF) << 16) | ((op & 0xFF) << 8) | ((shader_type & 1) << 1)

PKT3_DISPATCH_DIRECT = 0x15
PKT3_SET_SH_REG      = 0x76
PKT3_ACQUIRE_MEM     = 0x58
PKT3_NOP_PAD         = 0xFFFF1000

SH_BASE              = 0xB000
COMPUTE_PGM_LO       = 0xB830
COMPUTE_PGM_HI       = 0xB834
COMPUTE_NUM_THREAD_X = 0xB81C
COMPUTE_USER_DATA_0  = 0xB900

def emit_set_sh(dws: list, reg_byte_off: int, vals: list):
    dws.append(pkt3(PKT3_SET_SH_REG, len(vals), 1))
    dws.append((reg_byte_off - SH_BASE) >> 2)
    dws.extend(vals)

def build_compute_ib(num_threads_x: int = 64, shader0_va: int = 0x10010000, shader1_va: int = 0x10010400, out_va: int = 0x10001000) -> bytes:
    dws = []
    # Dispatch 0: shader0_va, out_va in user_data[0..1], grid=(16,1,1)
    emit_set_sh(dws, COMPUTE_PGM_LO, [(shader0_va >> 8) & 0xFFFFFFFF, (shader0_va >> 40) & 0xFF])
    emit_set_sh(dws, COMPUTE_NUM_THREAD_X, [num_threads_x])
    emit_set_sh(dws, COMPUTE_USER_DATA_0, [out_va & 0xFFFFFFFF, (out_va >> 32) & 0xFFFFFFFF, 0, 0])
    dws.append(pkt3(PKT3_DISPATCH_DIRECT, 3, 1))
    dws.extend([16, 1, 1, 0x8005])

    # Dispatch 1: shader1_va, grid=(8,2,1)
    emit_set_sh(dws, COMPUTE_PGM_LO, [(shader1_va >> 8) & 0xFFFFFFFF, (shader1_va >> 40) & 0xFF])
    dws.append(pkt3(PKT3_DISPATCH_DIRECT, 3, 1))
    dws.extend([8, 2, 1, 0x8005])

    while len(dws) % 8 != 0:
        dws.append(PKT3_NOP_PAD)
    return struct.pack(f"<{len(dws)}I", *dws)

def kgrp_blob(rec_kind: int, submit_id: int, payload: bytes, flags: int = 0) -> bytes:
    return struct.pack("<IHHII", KGRP_MAGIC, rec_kind, flags, submit_id, len(payload)) + payload

def write_ktr(path: str, blobs: list):
    hdr_wo_crc = struct.pack(
        "<IHHIIIIQQQI",
        KTR_FILE_MAGIC, 1, 2, 128, 0, 1, 0,
        0x1122334455667788, 0x99AABBCCDDEEFF00, 0, 65536
    ) + b"\x00" * 4 + b"\x00" * 72
    assert len(hdr_wo_crc) == 128
    hcrc = crc32c(hdr_wo_crc)
    hdr = hdr_wo_crc[:52] + struct.pack("<I", hcrc) + hdr_wo_crc[56:]

    out = bytearray(hdr)
    for cid, payload in enumerate(blobs, start=1):
        stored = len(payload)
        pad = (8 - (stored & 7)) & 7
        aligned = stored + pad
        total_chunk = 96 + aligned + 24
        pcrc = crc32c(payload)
        ch_wo_crc = struct.pack(
            "<IHHHHIIIIIQQQQQQIIQ",
            KTR_CHUNK_MAGIC, 96, KTR_CHUNK_BLOB, 0, 1,
            0, GPU_KTR_SOURCE_ID, 0, 0, 1,
            0, 0, 0, 0, stored, stored,
            pcrc, 0, cid
        )
        assert len(ch_wo_crc) == 96
        chcrc = crc32c(ch_wo_crc)
        ch = ch_wo_crc[:84] + struct.pack("<I", chcrc) + ch_wo_crc[88:]
        tr = struct.pack("<IIQQ", KTR_TRAILER_MAGIC, pcrc, cid, total_chunk)
        out.extend(ch)
        out.extend(payload)
        out.extend(b"\x00" * pad)
        out.extend(tr)

    with open(path, "wb") as f:
        f.write(out)

def make_valid_capture(path: str, num_threads_x: int = 64, perturb_f32_ulps: int = 0):
    blobs = []
    # Device: gfx1032 (0x73df)
    blobs.append(kgrp_blob(KGRP_REC_DEVICE, KGRP_SUBMIT_GLOBAL,
                           struct.pack("<IIIIIIII", 0x73DF, 143, 100000, 36, 1, 0x1002, 1, 0)))
    # BO 1: 8 KiB writable (IB + output)
    blobs.append(kgrp_blob(KGRP_REC_BO, KGRP_SUBMIT_GLOBAL,
                           struct.pack("<IIQQQQ", 1, 0x7, 8192, 0x2, 0x21, 0)))
    # BO 2: 4 KiB shader
    blobs.append(kgrp_blob(KGRP_REC_BO, KGRP_SUBMIT_GLOBAL,
                           struct.pack("<IIQQQQ", 2, 0x7, 4096, 0x2, 0x21, 0)))
    # VA mappings (non-overlapping)
    blobs.append(kgrp_blob(KGRP_REC_VA, KGRP_SUBMIT_GLOBAL,
                           struct.pack("<QQQIIII", 0x10000000, 8192, 0, 1, 0x7, 1, 0)))
    blobs.append(kgrp_blob(KGRP_REC_VA, KGRP_SUBMIT_GLOBAL,
                           struct.pack("<QQQIIII", 0x10010000, 4096, 0, 2, 0x5, 1, 0)))

    ib0 = build_compute_ib(num_threads_x=num_threads_x)
    # Pre-submit BO 1 & BO 2 for submit 0
    pre_bo1 = bytearray(8192)
    pre_bo1[:len(ib0)] = ib0
    blobs.append(kgrp_blob(KGRP_REC_BO_PRE, 0,
                           struct.pack("<IIQII", 1, 0, 0, 4096, 8192) + bytes(pre_bo1[:4096])))
    blobs.append(kgrp_blob(KGRP_REC_BO_PRE, 0,
                           struct.pack("<IIQII", 1, 0, 4096, 4096, 8192) + bytes(pre_bo1[4096:])))
    blobs.append(kgrp_blob(KGRP_REC_BO_PRE, 0,
                           struct.pack("<IIQII", 2, 0, 0, 4096, 4096) + b"\x00" * 4096))

    # IB for submit 0
    blobs.append(kgrp_blob(KGRP_REC_IB, 0,
                           struct.pack("<QIIIIIIIIII", 0x10000000, len(ib0), 1, 0, 0, 0, 0, 0, 0, len(ib0), 0) + ib0))

    # Post-submit BO 1 for submit 0: clean IEEE-754 f32 output buffer [1.0, 2.0, 3.0, 1.0 + ulps, 0.0...]
    post_bo1 = bytearray(8192)
    f32_vals = [0x3F800000, 0x40000000, 0x40400000, 0x3F800000 + perturb_f32_ulps]
    struct.pack_into("<4I", post_bo1, 0, *f32_vals)
    blobs.append(kgrp_blob(KGRP_REC_BO_POST, 0,
                           struct.pack("<IIQII", 1, 0, 0, 4096, 8192) + bytes(post_bo1[:4096])))
    blobs.append(kgrp_blob(KGRP_REC_BO_POST, 0,
                           struct.pack("<IIQII", 1, 0, 4096, 4096, 8192) + bytes(post_bo1[4096:])))

    # Submit 1 (for GPU reverse goto submit 1)
    blobs.append(kgrp_blob(KGRP_REC_BO_PRE, 1,
                           struct.pack("<IIQII", 1, 0, 0, 4096, 8192) + bytes(post_bo1[:4096])))
    blobs.append(kgrp_blob(KGRP_REC_IB, 1,
                           struct.pack("<QIIIIIIIIII", 0x10000000, len(ib0), 1, 0, 0, 0, 0, 0, 0, len(ib0), 0) + ib0))
    blobs.append(kgrp_blob(KGRP_REC_BO_POST, 1,
                           struct.pack("<IIQII", 1, 0, 0, 4096, 8192) + bytes(post_bo1[:4096])))

    write_ktr(path, blobs)

def make_va_collision(path: str):
    blobs = [
        kgrp_blob(KGRP_REC_BO, KGRP_SUBMIT_GLOBAL, struct.pack("<IIQQQQ", 1, 0x7, 65536, 0x2, 0x21, 0)),
        kgrp_blob(KGRP_REC_BO, KGRP_SUBMIT_GLOBAL, struct.pack("<IIQQQQ", 2, 0x7, 65536, 0x2, 0x21, 0)),
        kgrp_blob(KGRP_REC_VA, KGRP_SUBMIT_GLOBAL, struct.pack("<QQQIIII", 0x10000000, 65536, 0, 1, 0x7, 1, 0)),
        kgrp_blob(KGRP_REC_VA, KGRP_SUBMIT_GLOBAL, struct.pack("<QQQIIII", 0x10008000, 65536, 0, 2, 0x7, 1, 0)),
    ]
    write_ktr(path, blobs)

def make_bo_unavail(path: str):
    blobs = [
        kgrp_blob(KGRP_REC_BO, KGRP_SUBMIT_GLOBAL, struct.pack("<IIQQQQ", 1, 0x7, 4096, 0x2, 0x21, 0)),
        kgrp_blob(KGRP_REC_BO, KGRP_SUBMIT_GLOBAL, struct.pack("<IIQQQQ", 2, 0x11, 4096, 0x4, 0x2, 0)),  # GPU_BO_F_UNAVAILABLE
        kgrp_blob(KGRP_REC_VA, KGRP_SUBMIT_GLOBAL, struct.pack("<QQQIIII", 0x10000000, 4096, 0, 1, 0x7, 1, 0)),
        kgrp_blob(KGRP_REC_VA, KGRP_SUBMIT_GLOBAL, struct.pack("<QQQIIII", 0x10010000, 4096, 0, 2, 0x7, 1, 0)),
        kgrp_blob(KGRP_REC_BO_PRE, 0, struct.pack("<IIQII", 2, 1, 0, 0, 4096)),  # GPU_CAP_UNAVAILABLE
    ]
    write_ktr(path, blobs)

def main():
    out_dir = sys.argv[1]
    os.makedirs(out_dir, exist_ok=True)
    make_valid_capture(os.path.join(out_dir, "valid_a.ktr"), num_threads_x=64, perturb_f32_ulps=0)
    make_valid_capture(os.path.join(out_dir, "valid_b.ktr"), num_threads_x=32, perturb_f32_ulps=2)
    make_va_collision(os.path.join(out_dir, "va_collision.ktr"))
    make_bo_unavail(os.path.join(out_dir, "bo_unavail.ktr"))

if __name__ == "__main__":
    main()
