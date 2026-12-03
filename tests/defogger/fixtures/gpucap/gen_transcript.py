#!/usr/bin/env python3
"""Generate a deterministic KGPU v1 offline ioctl transcript for Defogger gpucap tests."""
import struct
import sys

MAGIC = 0x5550474B  # "KGPU"
VER = 1
GPU_DRV_AMDGPU = 1

TREC_OPEN = 1
TREC_CTX = 2
TREC_GEM_CREATE = 3
TREC_GEM_MMAP = 4
TREC_MMAP = 5
TREC_GEM_VA = 6
TREC_CS_SUBMIT = 7
TREC_WAIT_CS = 8
TREC_INFO_DEV = 9
TREC_INFO_TS = 10
TREC_BO_DATA = 11
TREC_GEM_CLOSE = 12
TREC_SYNCOBJ_WAIT = 13

AMDGPU_CTX_OP_ALLOC = 1
AMDGPU_CTX_OP_FREE = 2
AMDGPU_VA_OP_MAP = 1
AMDGPU_VA_OP_UNMAP = 2
AMDGPU_GEM_DOMAIN_GTT = 0x2
AMDGPU_GEM_DOMAIN_VRAM = 0x4
AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED = 1 << 0
AMDGPU_GEM_CREATE_NO_CPU_ACCESS = 1 << 1
AMDGPU_GEM_CREATE_VM_ALWAYS_VALID = 1 << 6
AMDGPU_HW_IP_COMPUTE = 1


def pack_rec(rec_type, enter_ns, exit_ns, args, payload=b""):
    a = list(args) + [0] * (6 - len(args))
    hdr = struct.pack("<IIQQ6Q", rec_type, len(payload), enter_ns, exit_ns, *a[:6])
    return hdr + payload


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: gen_transcript.py <out.kgpu>")
    out_path = sys.argv[1]

    # Nested IB in BO #3 at GPU VA 0x10040000:
    #   PKT3_WRITE_DATA (0x37, 4 payload dw -> count=3, hdr=0xc0033700)
    #   PKT3_NOP (0x10, header-only 0xffff1000)
    nested_ib_dwords = [
        0xC0033700, 0x00100500, 0x10001020, 0x00000000, 0x12345678,
        0xFFFF1000,
    ]
    nested_ib_bytes = struct.pack(f"<{len(nested_ib_dwords)}I", *nested_ib_dwords)

    # Primary IB in BO #1 at GPU VA 0x10000000 (matches amd_phase1.asm + nested INDIRECT_BUFFER):
    #   1. WRITE_DATA 32-bit magic 0x4b594f47 -> 0x10001000
    #   2. WRITE_DATA 64-bit magic 0x1122334455667788 -> 0x10001008
    #   3. RELEASE_MEM marker32 0xc0ffee01 -> 0x10001010
    #   4. RELEASE_MEM EOP timestamp (data_sel=3) -> 0x10001018
    #   5. INDIRECT_BUFFER (0x3f, 3 payload dw -> count=2, hdr=0xc0023f00) -> 0x10040000, len=6 dw
    #   6. NOP (4 payload dw)
    primary_ib_dwords = [
        0xC0033702, 0x00100500, 0x10001000, 0x00000000, 0x4B594F47,
        0xC0043702, 0x00100500, 0x10001008, 0x00000000, 0x55667788, 0x11223344,
        0xC0064900, 0x00200528, 0x20000000, 0x10001010, 0x00000000, 0xC0FFEE01, 0x00000000, 0x00000000,
        0xC0064900, 0x00200528, 0x60000000, 0x10001018, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
        0xC0023F00, 0x10040000, 0x00000000, len(nested_ib_dwords),
        0xC0031000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
    ]
    primary_ib_bytes = struct.pack(f"<{len(primary_ib_dwords)}I", *primary_ib_dwords)

    recs = []
    t = 1_000_000_000
    recs.append(pack_rec(TREC_OPEN, t, t + 5000, [3, GPU_DRV_AMDGPU]))
    t += 10_000
    # Device info: Navi 22 (0x73df), family 143, 100 MHz (100000 kHz), 36 CUs
    recs.append(pack_rec(TREC_INFO_DEV, t, t + 4000, [0x73DF, 143, 100000, 36]))
    t += 10_000

    # 4 bracketed calibration samples (10 ns/tick at 100 MHz; true offset = 500_000_000 ns)
    # Intersection of brackets yields exact width 3000 ns -> half_err_ns = 1500
    cal_cases = [
        (t + 0,      t + 5000, (t + 2000 - 500_000_000) // 10),
        (t + 10_000, t + 14000, (t + 12000 - 500_000_000) // 10),
        (t + 20_000, t + 23000, (t + 21500 - 500_000_000) // 10),
        (t + 30_000, t + 36000, (t + 33000 - 500_000_000) // 10),
    ]
    for c0, c1, gtick in cal_cases:
        recs.append(pack_rec(TREC_INFO_TS, c0, c1, [gtick]))
    t += 50_000

    # Context alloc (ctx_id=1, LOW priority -512)
    recs.append(pack_rec(TREC_CTX, t, t + 2000, [AMDGPU_CTX_OP_ALLOC, 1, (-512) & 0xFFFFFFFF]))
    t += 5_000

    # BO #1: host-visible GTT (64 KiB)
    recs.append(pack_rec(TREC_GEM_CREATE, t, t + 3000, [
        1, 65536, AMDGPU_GEM_DOMAIN_GTT,
        AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | AMDGPU_GEM_CREATE_VM_ALWAYS_VALID,
    ]))
    recs.append(pack_rec(TREC_GEM_MMAP, t + 4000, t + 5000, [1, 0x102561000]))
    recs.append(pack_rec(TREC_MMAP, t + 6000, t + 7000, [0x102561000, 0x7F0000100000, 65536]))
    recs.append(pack_rec(TREC_GEM_VA, t + 8000, t + 9000, [1, AMDGPU_VA_OP_MAP, 0x10000000, 65536, 0, 0xE]))
    recs.append(pack_rec(TREC_BO_DATA, t + 9500, t + 9600, [1, 0], primary_ib_bytes))
    t += 15_000

    # BO #2: pure VRAM NO_CPU_ACCESS (4 KiB) -> must report unavailable, never fabricated!
    recs.append(pack_rec(TREC_GEM_CREATE, t, t + 3000, [
        2, 4096, AMDGPU_GEM_DOMAIN_VRAM,
        AMDGPU_GEM_CREATE_NO_CPU_ACCESS | AMDGPU_GEM_CREATE_VM_ALWAYS_VALID,
    ]))
    recs.append(pack_rec(TREC_GEM_VA, t + 4000, t + 5000, [2, AMDGPU_VA_OP_MAP, 0x10020000, 4096, 0, 0xE]))
    t += 10_000

    # BO #3: host-visible GTT holding nested IB at 0x10040000
    recs.append(pack_rec(TREC_GEM_CREATE, t, t + 3000, [
        3, 4096, AMDGPU_GEM_DOMAIN_GTT,
        AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | AMDGPU_GEM_CREATE_VM_ALWAYS_VALID,
    ]))
    recs.append(pack_rec(TREC_GEM_MMAP, t + 4000, t + 5000, [3, 0x102571000]))
    recs.append(pack_rec(TREC_MMAP, t + 6000, t + 7000, [0x102571000, 0x7F0000200000, 4096]))
    recs.append(pack_rec(TREC_GEM_VA, t + 8000, t + 9000, [3, AMDGPU_VA_OP_MAP, 0x10040000, 4096, 0, 0xE]))
    recs.append(pack_rec(TREC_BO_DATA, t + 9500, t + 9600, [3, 0], nested_ib_bytes))
    t += 15_000

    # CS submit #0: COMPUTE ring 0, seq=1, primary IB with nested INDIRECT_BUFFER + EOP RELEASE_MEM
    recs.append(pack_rec(
        TREC_CS_SUBMIT, t, t + 12000,
        [1, 1, AMDGPU_HW_IP_COMPUTE, 0, 0x10000000, len(primary_ib_bytes)],
        primary_ib_bytes,
    ))
    t += 20_000

    # CS submit #1: COMPUTE ring 0, seq=2, IB in NO_CPU_ACCESS BO #2 (0 payload bytes -> unavailable)
    recs.append(pack_rec(
        TREC_CS_SUBMIT, t, t + 8000,
        [1, 2, AMDGPU_HW_IP_COMPUTE, 0, 0x10020000, 64],
        b"",
    ))
    t += 15_000

    # WAIT_CS for seq=1 -> signaled, with 8-byte GPU EOP timestamp payload
    eop_ts = (t + 5000 - 500_000_000) // 10
    recs.append(pack_rec(
        TREC_WAIT_CS, t, t + 15000,
        [1, 1, AMDGPU_HW_IP_COMPUTE, 0, 0],
        struct.pack("<Q", eop_ts),
    ))
    t += 20_000

    # SYNCOBJ_WAIT
    recs.append(pack_rec(TREC_SYNCOBJ_WAIT, t, t + 3000, [1, 1, 0]))
    t += 10_000

    # Cleanup: UNMAP, GEM_CLOSE, CTX FREE
    recs.append(pack_rec(TREC_GEM_VA, t, t + 1000, [1, AMDGPU_VA_OP_UNMAP, 0x10000000, 65536, 0, 0]))
    recs.append(pack_rec(TREC_GEM_CLOSE, t + 2000, t + 3000, [1]))
    recs.append(pack_rec(TREC_CTX, t + 4000, t + 5000, [AMDGPU_CTX_OP_FREE, 1, 0]))

    hdr = struct.pack("<IIII", MAGIC, VER, GPU_DRV_AMDGPU, len(recs))
    with open(out_path, "wb") as f:
        f.write(hdr)
        for r in recs:
            f.write(r)


if __name__ == "__main__":
    main()
