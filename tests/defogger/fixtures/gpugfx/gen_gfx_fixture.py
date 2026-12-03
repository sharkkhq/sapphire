#!/usr/bin/env python3
"""Generate deterministic offline KGPU v1 GFX capture transcript and test surfaces.

Usage:
  gen_gfx_fixture.py <sample_gfx.bin> <sample_gfx.defogger> <out_dir>
"""
import os
import struct
import sys

KGPU_MAGIC = 0x5550474B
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

def pkt3(op, words):
    cnt = len(words) - 1
    hdr = 0xC0000000 | ((cnt & 0x3FFF) << 16) | ((op & 0xFF) << 8)
    return [hdr] + list(words)

def set_ctx_reg(reg_addr, vals):
    return pkt3(0x69, [(reg_addr - 0x28000) >> 2] + list(vals))

def set_sh_reg(reg_addr, vals):
    return pkt3(0x76, [(reg_addr - 0xB000) >> 2] + list(vals))

def set_ucfg_reg(reg_addr, vals):
    return pkt3(0x79, [(reg_addr - 0x30000) >> 2] + list(vals))

def pack_rec(rec_type, args, payload=b"", ts=0):
    a = list(args) + [0] * (6 - len(args))
    hdr = struct.pack(
        "<IIQQQQQQQQ",
        rec_type,
        len(payload),
        ts,
        ts + 50,
        a[0], a[1], a[2], a[3], a[4], a[5],
    )
    return hdr + payload

def parse_defogger_shaders(dfg_bytes, bin_bytes):
    magic, ver, hdr_sz, flags, tbl_cnt = struct.unpack_from("<IHHII", dfg_bytes, 0)
    assert magic == 0x52474644, f"bad defogger magic {magic:#x}"
    image_org = struct.unpack_from("<Q", dfg_bytes, 0x18)[0]
    tables = {}
    for i in range(tbl_cnt):
        kind, tflags, off, sz, cnt, esz = struct.unpack_from("<IIQQII", dfg_bytes, hdr_sz + i * 32)
        tables[kind] = (off, cnt, esz)
    rng_off, rng_cnt, rng_esz = tables[5]
    sh_off, sh_cnt, sh_esz = tables[11]
    out = []
    for i in range(sh_cnt):
        base = sh_off + i * sh_esz
        sh_id, name_str, mod_id, emit_file, emit_line, emit_exp, host_rng = struct.unpack_from("<7I", dfg_bytes, base)
        stage, target = struct.unpack_from("<BB", dfg_bytes, base + 0x1C)
        code_size = struct.unpack_from("<I", dfg_bytes, base + 0x20)[0]
        raddr = struct.unpack_from("<Q", dfg_bytes, rng_off + host_rng * rng_esz)[0]
        file_off = raddr - image_org
        code = bin_bytes[file_off:file_off + code_size]
        out.append((stage, code))
    return out

def main():
    bin_path, dfg_path, out_dir = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(out_dir, exist_ok=True)
    bin_bytes = open(bin_path, "rb").read()
    dfg_bytes = open(dfg_path, "rb").read()
    shaders = parse_defogger_shaders(dfg_bytes, bin_bytes)
    vs_bytes = [c for st, c in shaders if st == 1][0]
    fs_bytes = [c for st, c in shaders if st == 2][0]

    # Shader BO (handle 2 @ 0x10010000): VS at +0, PS at +0x1000
    shader_bo = bytearray(0x2000)
    shader_bo[0:len(vs_bytes)] = vs_bytes
    shader_bo[0x1000:0x1000 + len(fs_bytes)] = fs_bytes

    # Render target A (64x64 RGBA8 linear = 16384 bytes)
    w, h = 64, 64
    surf_a = bytearray(w * h * 4)
    for y in range(h):
        for x in range(w):
            r = (x * 4) & 0xFF
            g = (y * 4) & 0xFF
            b = 0x40
            a = 0xFF
            struct.pack_into("<BBBB", surf_a, (y * w + x) * 4, r, g, b, a)
    # Render target B (draw 1 adds a cyan 24x24 box at (20,20)..(44,44))
    surf_b = bytearray(surf_a)
    for y in range(20, 44):
        for x in range(20, 44):
            struct.pack_into("<BBBB", surf_b, (y * w + x) * 4, 0x30, 0xE0, 0xF0, 0xFF)

    open(os.path.join(out_dir, "surf_a.bin"), "wb").write(surf_a)
    open(os.path.join(out_dir, "surf_b.bin"), "wb").write(surf_b)

    # Shadow register BO (handle 4 @ 0x10030000) for PKT3_LOAD_CONTEXT_REG:
    # Populate CB_BLEND0_CONTROL (0x28780) = 0x65010501 (blend enable=1)
    # and CB_COLOR0_INFO (0x28c70) = (10<<2) | (1<<11) | (1<<28) (BGRA8 + DCC_ENABLE)
    shadow_bo = bytearray(0x1000)
    struct.pack_into("<I", shadow_bo, 0x28780 - 0x28000, 0x65010501)
    struct.pack_into("<I", shadow_bo, 0x28C70 - 0x28000, (10 << 2) | (1 << 11) | (1 << 28))

    # FS T#/S# descriptor table BO (handle 5 @ 0x10040000): 48B AmdGfxTexSlot
    tex_va = 0x10020000
    tw, th = 255, 255
    t_w0 = (tex_va >> 8) & 0xFFFFFFFF
    t_w1 = ((tex_va >> 40) & 0xFF) | (56 << 20) | ((tw & 3) << 30)
    t_w2 = (tw >> 2) | (th << 14) | 0x80000000
    t_w3 = 0x90000FAC
    t_w4 = tw
    t_w5 = 4 << 20
    s_w0 = 2 | (2 << 3) | (2 << 6) | (1 << 28)
    s_w2 = (1 << 20) | (1 << 22)
    tex_bo = struct.pack("<8I4I", t_w0, t_w1, t_w2, t_w3, t_w4, t_w5, 0, 0, s_w0, 0, s_w2, 0)

    # EOP timestamp BO (handle 6 @ 0x10050000)
    eop_ts = 100050000
    eop_bo = struct.pack("<Q", eop_ts)

    # Nested IB (at 0x10002000 inside BO 1):
    #   PKT3_LOAD_CONTEXT_REG (0x61) loading CB_BLEND0_CONTROL and CB_COLOR0_INFO from shadow_bo (0x10030000)
    #   SET_CONTEXT_REG CB_COLOR0_BASE = 0x10060000 >> 8 (DCC-compressed surface)
    #   INDEX_TYPE(u32=1), DRAW_INDEX_2(72)
    nested_dw = []
    nested_dw += pkt3(0x61, [0x10030000, 0, (0x28780 - 0x28000) >> 2, 1, (0x28C70 - 0x28000) >> 2, 1])
    nested_dw += set_ctx_reg(0x28C60, [0x10060000 >> 8])
    nested_dw += pkt3(0x2A, [1])  # VGT_INDEX_32
    nested_dw += pkt3(0x27, [72, 0x10018000, 0, 72, 0x00000001])  # DRAW_INDEX_2
    nested_bytes = struct.pack(f"<{len(nested_dw)}I", *nested_dw)

    # Primary GFX IB (at 0x10000000 inside BO 1)
    ib_dw = []
    ib_dw += pkt3(0x28, [0x80000001, 0x80000001])  # CONTEXT_CONTROL
    ib_dw += pkt3(0x12, [0])                       # CLEAR_STATE
    ib_dw += set_ucfg_reg(0x30908, [4])            # VGT_PRIMITIVE_TYPE = TRILIST (4)
    # VS shader @ 0x10010000
    ib_dw += set_sh_reg(0xB120, [0x10010000 >> 8, 0, 0x00000003, 0x0000000C])
    ib_dw += set_sh_reg(0xB130, [0x10018000, 0, 32, 0, 0x10019000, 0])  # vb_va, stride=32, vs_unif
    # PS shader @ 0x10011000
    ib_dw += set_sh_reg(0xB020, [0x10011000 >> 8, 0, 0x00000001, 0x0000000C])
    ib_dw += set_sh_reg(0xB030, [0x10040000, 0, 0, 0, 0x1001A000, 0])   # fs_tex_table, fs_unif
    # CB_COLOR0: 64x64 RGBA8 linear @ 0x10020000
    ib_dw += set_ctx_reg(0x28C60, [0x10020000 >> 8])
    ib_dw += set_ctx_reg(0x28C70, [10 << 2])       # COLOR_8_8_8_8, SWAP_STD, DCC=0
    ib_dw += set_ctx_reg(0x28E40, [0])             # BASE_EXT
    ib_dw += set_ctx_reg(0x28EC0, [((w - 1) << 14) | (h - 1)])  # ATTRIB2
    ib_dw += set_ctx_reg(0x28EE0, [0])             # ATTRIB3 (SW_LINEAR=0)
    ib_dw += set_ctx_reg(0x28238, [0x0000000F])    # CB_TARGET_MASK
    ib_dw += set_ctx_reg(0x2823C, [0x0000000F])    # CB_SHADER_MASK
    ib_dw += set_ctx_reg(0x28808, [0x00CC0010])    # CB_COLOR_CONTROL (CB_NORMAL | ROP3_COPY)
    ib_dw += set_ctx_reg(0x28780, [0x00000000])    # CB_BLEND0_CONTROL (off)
    # DB Z32_FLOAT SW_64KB_Z_X @ 0x10070000, Z_EN + Z_WRITE + FRAG_LESS
    ib_dw += set_ctx_reg(0x28040, [3 | (24 << 4)])        # DB_Z_INFO (SW_MODE at bits 8:4)
    ib_dw += set_ctx_reg(0x28048, [0x10070000 >> 8])      # DB_Z_READ_BASE
    ib_dw += set_ctx_reg(0x28050, [0x10070000 >> 8])      # DB_Z_WRITE_BASE
    ib_dw += set_ctx_reg(0x2801C, [(w - 1) | ((h - 1) << 16)])
    ib_dw += set_ctx_reg(0x28800, [0x00000016])           # Z_EN(2)|Z_WR(4)|LESS(1<<4)
    # Viewport & Scissor & Rasterizer (cull_back = 2)
    ib_dw += set_ctx_reg(0x2843C, [0x42000000, 0x42000000, 0xC2000000, 0x42000000, 0x3F800000, 0x00000000])
    ib_dw += set_ctx_reg(0x28250, [0x80000000, (h << 16) | w])
    ib_dw += set_ctx_reg(0x28814, [0x00000002])           # PA_SU_SC_MODE_CNTL cull=back
    # Draw #0: DRAW_INDEX_AUTO (36 verts)
    ib_dw += pkt3(0x2F, [1])                              # NUM_INSTANCES = 1
    ib_dw += pkt3(0x2D, [36, 0x00000002])                 # DRAW_INDEX_AUTO
    # Nested IB -> Draw #1
    ib_dw += pkt3(0x3F, [0x10002000, 0, len(nested_dw) | (1 << 23)])
    # RELEASE_MEM EOP timestamp -> 0x10050000
    ib_dw += pkt3(0x49, [0x00000528, 0x60000000, 0x10050000, 0, 0, 0, 0])
    ib_bytes = struct.pack(f"<{len(ib_dw)}I", *ib_dw)

    # IB BO (handle 1 @ 0x10000000): primary IB at +0, nested IB at +0x2000
    ib_bo = bytearray(0x4000)
    ib_bo[0:len(ib_bytes)] = ib_bytes
    ib_bo[0x2000:0x2000 + len(nested_bytes)] = nested_bytes

    recs = []
    recs.append(pack_rec(TREC_OPEN, [3, 1], ts=1000))
    recs.append(pack_rec(TREC_INFO_DEV, [0x1032, 143, 100000, 40], ts=2000))
    for i in range(4):
        recs.append(pack_rec(TREC_INFO_TS, [100000000 + i * 1000, 1000000000 + i * 10000, 1000003000 + i * 10000], ts=3000 + i * 100))
    recs.append(pack_rec(TREC_CTX, [1, 1, 0], ts=4000))

    bos = [
        (1, 0x10000000, len(ib_bo), bytes(ib_bo)),
        (2, 0x10010000, len(shader_bo), bytes(shader_bo)),
        (3, 0x10020000, len(surf_a), bytes(surf_a)),
        (4, 0x10030000, len(shadow_bo), bytes(shadow_bo)),
        (5, 0x10040000, len(tex_bo), bytes(tex_bo)),
        (6, 0x10050000, len(eop_bo), bytes(eop_bo)),
        (7, 0x10060000, len(surf_a), bytes(surf_a)),
    ]
    for hdl, va, sz, data in bos:
        recs.append(pack_rec(TREC_GEM_CREATE, [hdl, max(sz, 4096), 2, 0], ts=5000 + hdl * 10))
        recs.append(pack_rec(TREC_GEM_MMAP, [hdl, 0x100000 * hdl], ts=5001 + hdl * 10))
        recs.append(pack_rec(TREC_MMAP, [0x100000 * hdl, 0x7F0000000000 + 0x100000 * hdl, max(sz, 4096)], ts=5002 + hdl * 10))
        recs.append(pack_rec(TREC_GEM_VA, [hdl, 1, va, max(sz, 4096), 0, 7], ts=5003 + hdl * 10))
        recs.append(pack_rec(TREC_BO_DATA, [hdl, 0], payload=data, ts=5004 + hdl * 10))

    recs.append(pack_rec(TREC_CS_SUBMIT, [1, 1, 0, 0, 0x10000000, len(ib_bytes)], payload=ib_bytes, ts=10000))
    recs.append(pack_rec(TREC_WAIT_CS, [1, 1, 0, 0, 0], payload=eop_bo, ts=20000))

    hdr = struct.pack("<IIII", KGPU_MAGIC, 1, 1, len(recs))
    out_path = os.path.join(out_dir, "gfx_capture.kgpu")
    open(out_path, "wb").write(hdr + b"".join(recs))
    print(f"wrote {out_path} ({len(hdr) + sum(len(r) for r in recs)} bytes, {len(recs)} recs)")

if __name__ == "__main__":
    main()
