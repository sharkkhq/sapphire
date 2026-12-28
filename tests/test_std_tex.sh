#!/usr/bin/env bash
# tests/test_std_tex.sh — 6-ABI & Dual-Arch Verification of TEX1 (std/image/tex{,_mip,_codec}.asm)
# Verifies:
#   1. 0-byte import & Layer-1 freestanding purity (0 syscalls, no OS imports, pin-safe) across all 6 ABIs
#   2. 6-ABI contract & pin-safety proofs (--check-unemitted --std-pin --pin-safe --fmt, 0 findings)
#   3. Standalone C-ABI object library export (--emit obj) across all 6 ABIs verified with llvm-readobj
#   4. Full dual-arch (sysv_x64 native + aapcs64 QEMU) runtime test suite:
#      - mip_layout matrix (BC1..BC7, ASTC_4X4, RGBA8/16F/SNORM, 2D/Array/Cube/3D, overflow)
#      - tail-first encode/open_header/get_mip_desc/validate/decode_mip (NONE, LZ4, ZSTD, Page-0, determinism)
#      - BC5 normal map, 6-face cubemap, 3D volume, unaligned +3 byte parse
#      - adversarial matrix (illegal color-space, bad cube/wrap/NaN/Inf/flags/order/align, corrupt CRC/BLAKE3,
#        truncation, unaligned LZ4 comp_scratch -> ERR_INVAL)
#      - semantic downsample_mip (SRGB_ALBEDO, LINEAR, NORMAL, ALPHA_COVERAGE + preserve_alpha_coverage)
#      - GPU block codecs (BC1, BC3, BC4, BC5, BC7, ASTC_4X4) encode+decode round-trip & Khronos golden vectors
#      - TEX_COMP_CORPHISH per-mip compression with BCn/Shuffle facades, decode_mip_ex & scratch helpers + negatives
set -euo pipefail
ulimit -c 0 2>/dev/null || true
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_tex.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

ALL_ABIS="sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64"
ALL_ABIS_CSV="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
TEX_MODS="std/image/tex.hydro std/image/tex_mip.hydro std/image/tex_codec.hydro"

echo "=== 1. Zero-Byte Import & Layer-1 Freestanding Checks (All 6 ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/image/tex.hydro" as tex
import "std/image/tex_mip.hydro" as tex_mip
import "std/image/tex_codec.hydro" as tex_codec
EOF

for target in $ALL_ABIS; do
    ./sapphire build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

for mod in $TEX_MODS; do
    if grep -qE '^\s*import\s+"std/os/' "$mod"; then
        echo "FAIL: $mod imports std/os/* (must be Layer-1 freestanding)"
        exit 1
    fi
    if sed 's://.*::' "$mod" | grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall|sys_trap)([^a-zA-Z0-9_]|$)'; then
        echo "FAIL: $mod contains svc/syscall/sys_trap (must be Layer-1 freestanding)"
        exit 1
    fi
    if sed 's://.*::' "$mod" | grep -qE '\b(abi\.s5|r15|x28)\b'; then
        echo "FAIL: $mod touches abi.s5 / r15 / x28 (must be pin-safe)"
        exit 1
    fi
done
echo "PASS: tex/tex_mip/tex_codec emit 0 bytes on import across all 6 ABIs, have 0 syscalls/OS imports, and are pin-safe!"

echo "=== 2. 6-ABI Contract, Pin-Safety & Format Proofs (--check-unemitted --std-pin --pin-safe --fmt) ==="
for mod in $TEX_MODS; do
    echo "--- Checking $mod ---"
    check_out=$(./sapphire check --target "$ALL_ABIS_CSV" --check-unemitted --std-pin --pin-safe --fmt "$mod")
    printf '%s\n' "$check_out"
    for target in $ALL_ABIS; do
        summary=$(printf '%s\n' "$check_out" | awk -v t="# target: $target" '
            $0 == t { in_t = 1; next }
            /^# target: / { in_t = 0 }
            in_t && /^# check summary:/ { print }
        ')
        if [ -z "$summary" ]; then
            echo "FAIL: missing check summary for $mod on $target"
            exit 1
        fi
        if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
            echo "FAIL: unexpected check summary for $mod on $target: $summary"
            exit 1
        fi
    done
done
echo "PASS: All 3 modules PROVEN with 0 violated, 0 unproven, 0 findings across all 6 ABIs!"

echo "=== 3. Standalone C-ABI Object Library Export (--emit obj across All 6 ABIs) ==="
cat > "$TMP/tex_lib.asm" <<'EOF'
import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/image/tex.hydro" as tex
import "std/image/tex_mip.hydro" as tex_mip
import "std/image/tex_codec.hydro" as tex_codec

export tex_mip_layout
export tex_mip_layout_hdr
export tex_open_header
export tex_get_mip_desc
export tex_validate
export tex_decode_mip
export tex_decode_mip_ex
export tex_corphish_dec_scratch
export tex_corphish_enc_scratch
export tex_encode
export tex_measure_alpha_coverage
export tex_preserve_alpha_coverage
export tex_downsample_mip
export tex_encode_bc1
export tex_decode_bc1
export tex_encode_bc3
export tex_decode_bc3
export tex_encode_bc4
export tex_decode_bc4
export tex_encode_bc5
export tex_decode_bc5
export tex_encode_bc7
export tex_decode_bc7
export tex_encode_astc_4x4
export tex_decode_astc_4x4
export tex_encode_blocks
export tex_decode_blocks

region text, exec, align=16
	emit smem.text
	emit_once crc32c.text
	emit blake3.text
	emit lz4.text
	emit zstd.text
	emit crph.text
	emit tex.text
	emit tex_mip.text
	emit tex_codec.text
	alias tex_mip_layout = tex.mip_layout
	alias tex_mip_layout_hdr = tex.mip_layout_hdr
	alias tex_open_header = tex.open_header
	alias tex_get_mip_desc = tex.get_mip_desc
	alias tex_validate = tex.validate
	alias tex_decode_mip = tex.decode_mip
	alias tex_decode_mip_ex = tex.decode_mip_ex
	alias tex_corphish_dec_scratch = tex.tex_corphish_dec_scratch
	alias tex_corphish_enc_scratch = tex.tex_corphish_enc_scratch
	alias tex_encode = tex.encode
	alias tex_measure_alpha_coverage = tex_mip.measure_alpha_coverage
	alias tex_preserve_alpha_coverage = tex_mip.preserve_alpha_coverage
	alias tex_downsample_mip = tex_mip.downsample_mip
	alias tex_encode_bc1 = tex_codec.encode_bc1
	alias tex_decode_bc1 = tex_codec.decode_bc1
	alias tex_encode_bc3 = tex_codec.encode_bc3
	alias tex_decode_bc3 = tex_codec.decode_bc3
	alias tex_encode_bc4 = tex_codec.encode_bc4
	alias tex_decode_bc4 = tex_codec.decode_bc4
	alias tex_encode_bc5 = tex_codec.encode_bc5
	alias tex_decode_bc5 = tex_codec.decode_bc5
	alias tex_encode_bc7 = tex_codec.encode_bc7
	alias tex_decode_bc7 = tex_codec.decode_bc7
	alias tex_encode_astc_4x4 = tex_codec.encode_astc_4x4
	alias tex_decode_astc_4x4 = tex_codec.decode_astc_4x4
	alias tex_encode_blocks = tex_codec.encode_blocks
	alias tex_decode_blocks = tex_codec.decode_blocks
	align 16
	emit_once crc32c.rodata
	emit_once crph.rodata
end
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
    ext="o"
    case "$target" in
        win64_*) ext="obj" ;;
    esac
    out="$TMP/libtex_${target}.${ext}"
    ./sapphire build --emit obj --target "$target" "$TMP/tex_lib.asm" -o "$out"
    sz=$(wc -c < "$out")
    if [ "$sz" -eq 0 ]; then
        echo "FAIL: --emit obj produced empty object for $target"
        exit 1
    fi
    ro="$TMP/readobj_${target}.txt"
    llvm-readobj --file-header --sections --symbols "$out" > "$ro"

    case "$target" in
        sysv_x64)
            grep -q "Format: elf64-x86-64" "$ro"
            grep -q "Type: Relocatable" "$ro"
            sym_pfx=""
            ;;
        aapcs64)
            grep -q "Format: elf64-littleaarch64" "$ro"
            grep -q "Type: Relocatable" "$ro"
            sym_pfx=""
            ;;
        darwin_x64)
            grep -q "Format: Mach-O 64-bit x86-64" "$ro"
            grep -q "FileType: Relocatable" "$ro"
            sym_pfx="_"
            ;;
        darwin_a64)
            grep -q "Format: Mach-O arm64" "$ro"
            grep -q "FileType: Relocatable" "$ro"
            sym_pfx="_"
            ;;
        win64_x64)
            grep -q "Format: COFF-x86-64" "$ro"
            sym_pfx=""
            ;;
        win64_a64)
            grep -q "Format: COFF-ARM64" "$ro"
            sym_pfx=""
            ;;
    esac

    for sym in tex_encode tex_validate tex_open_header tex_decode_mip tex_downsample_mip tex_encode_blocks tex_decode_blocks; do
        if ! grep -q "Name: ${sym_pfx}${sym}" "$ro"; then
            echo "FAIL: missing exported symbol ${sym_pfx}${sym} in $out ($target)"
            exit 1
        fi
    done
    echo "PASS: --emit obj $target -> $out (${sz} bytes, llvm-readobj verified)"
done

echo "=== 4. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_core.hydro" <<'EOF'
// Comprehensive Round-Trip & Adversarial Test Suite for std/image/tex{,_mip,_codec}.asm

module_version 1, 0, 0

import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/image/tex.hydro" as tex
import "std/image/tex_mip.hydro" as tex_mip
import "std/image/tex_codec.hydro" as tex_codec

export struct TestWorkspace
    b3_scratch:   [1872]u8
    comp_scratch: [1200000]u8
    dec_scratch:  [294912]u8
    enc_buf:      [32768]u8
    enc_buf2:     [32768]u8
    unalign_buf:  [32784]u8
    mip0_src:     [4096]u8
    mip1_src:     [1024]u8
    mip2_src:     [256]u8
    dec_buf:      [4096]u8
    rgba_a:       [16384]u8
    rgba_b:       [16384]u8
end

region text

    function _ptr_const_add(p: *const u8, off: u64): *const u8
        return ((p as u64) + off) as *const u8
    end

    function _ptr_mut_add(p: *u8, off: u64): *u8
        return ((p as u64) + off) as *u8
    end

    // Deterministic compressible test pattern (exercises LZ4 & ZSTD match finding).
    function _fill_pattern(dst: *u8, len: usize, seed: u8)
        local i: usize = 0
        while i < len do
            local v: u8 = ((i & 15) as u8) + seed
            if (i & 32) ~= 0 then
                v = v ^ 0x5A
            end
            local p: *u8 = _ptr_mut_add(dst, i as u64)
            p.* = v
            i = i + 1
        end
    end

    // Recompute header_crc32c in-place on a raw buffer's TexHeader.
    function _recompute_hdr_crc(buf: *u8)
        local h: tex.TexHeader
        local tmp: *u8 = smem.copy(&h as *u8, buf as *const u8, sizeof(tex.TexHeader))
        local p: *const u8 = &h as *const u8
        local c: u32 = crc32c.update(0, p, 0x78)
        c = crc32c.update(c, _ptr_const_add(p, 0x7C), 4)
        h.header_crc32c = c
        tmp = smem.copy(buf, &h as *const u8, sizeof(tex.TexHeader))
    end

    // Recompute payload_blake3 + header_crc32c in-place on a mutated buffer.
    function _recompute_hashes(buf: *u8, b3_scratch: *u8)
        local h: tex.TexHeader
        local tmp: *u8 = smem.copy(&h as *u8, buf as *const u8, sizeof(tex.TexHeader))
        local ctx: *blake3.Blake3Ctx = b3_scratch as *blake3.Blake3Ctx
        blake3.init(ctx)
        blake3.update(ctx, _ptr_const_add(buf as *const u8, h.mip_table_off), (h.file_bytes - h.mip_table_off) as usize)
        blake3.finish(ctx, &h.payload_blake3[0], 32)
        local p: *const u8 = &h as *const u8
        local c: u32 = crc32c.update(0, p, 0x78)
        c = crc32c.update(c, _ptr_const_add(p, 0x7C), 4)
        h.header_crc32c = c
        tmp = smem.copy(buf, &h as *const u8, sizeof(tex.TexHeader))
    end

    // Test 1: Exact overflow-safe mip_layout across formats & dimensions.
    export function test_mip_layout(): i64
        local q: tex.TexMipQuery
        local lay: tex.TexMipLayout

        // BC7 2D 5x5 mip 0 -> 2x2 blocks * 16B = 32 row, 64 slice, 64 total
        q.pixel_format = tex.TEX_FMT_BC7
        q.dimension = tex.TEX_DIM_2D
        q.mip_level = 0
        q.width = 5
        q.height = 5
        q.depth_or_layers = 1
        if tex.mip_layout(&q, &lay) ~= tex.OK then
            return 101
        end
        if lay.width ~= 5 or lay.height ~= 5 or lay.row_pitch_bytes ~= 32 or lay.slice_pitch_bytes ~= 64 or lay.total_bytes ~= 64 then
            return 102
        end

        // BC1 2D 5x5 mip 2 -> 1x1 block * 8B = 8
        q.pixel_format = tex.TEX_FMT_BC1
        q.mip_level = 2
        if tex.mip_layout(&q, &lay) ~= tex.OK then
            return 103
        end
        if lay.width ~= 1 or lay.height ~= 1 or lay.row_pitch_bytes ~= 8 or lay.total_bytes ~= 8 then
            return 104
        end

        // ASTC_4X4 2D_ARRAY 16x8 x 4 layers, mip 1 -> 8x4 -> 2x1 blocks * 16B = 32 slice * 4 = 128
        q.pixel_format = tex.TEX_FMT_ASTC_4X4
        q.dimension = tex.TEX_DIM_2D_ARRAY
        q.mip_level = 1
        q.width = 16
        q.height = 8
        q.depth_or_layers = 4
        if tex.mip_layout(&q, &lay) ~= tex.OK then
            return 105
        end
        if lay.depth_or_layers ~= 4 or lay.row_pitch_bytes ~= 32 or lay.slice_pitch_bytes ~= 32 or lay.total_bytes ~= 128 then
            return 106
        end

        // RGBA16F 3D 8x8x8 mip 2 -> 2x2x2 * 8B = 16 row, 32 slice, 64 total
        q.pixel_format = tex.TEX_FMT_RGBA16F
        q.dimension = tex.TEX_DIM_3D
        q.mip_level = 2
        q.width = 8
        q.height = 8
        q.depth_or_layers = 8
        if tex.mip_layout(&q, &lay) ~= tex.OK then
            return 107
        end
        if lay.width ~= 2 or lay.height ~= 2 or lay.depth_or_layers ~= 2 or lay.row_pitch_bytes ~= 16 or lay.slice_pitch_bytes ~= 32 or lay.total_bytes ~= 64 then
            return 108
        end

        // Overflow protection: huge RGBA16F dims must return ERR_INVAL
        q.pixel_format = tex.TEX_FMT_RGBA16F
        q.dimension = tex.TEX_DIM_2D
        q.mip_level = 0
        q.width = 0x40000000
        q.height = 4
        q.depth_or_layers = 1
        if tex.mip_layout(&q, &lay) ~= tex.ERR_INVAL then
            return 109
        end

        return 0
    end

    // Test 2: Round-trip BC7 sRGB 2D 3-mip chain (ZSTD + LZ4 + NONE) + Page-0 open + determinism.
    export function test_bc7_srgb_roundtrip(ws: *TestWorkspace): i64
        _fill_pattern(&ws.mip0_src[0], 256, 0x11)
        _fill_pattern(&ws.mip1_src[0], 64, 0x22)
        _fill_pattern(&ws.mip2_src[0], 16, 0x33)

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = tex.TEX_FMT_BC7
        opts.dimension = tex.TEX_DIM_2D
        opts.color_space = tex.TEX_CS_SRGB
        opts.mip_count = 3
        opts.tail_mip_count = 2
        opts.wrap_u = tex.TEX_WRAP_REPEAT
        opts.wrap_v = tex.TEX_WRAP_MIRROR
        opts.wrap_w = tex.TEX_WRAP_CLAMP_EDGE
        opts.max_aniso = 8
        opts.page_shift = 12
        opts.flags = tex.TEX_F_TAIL_STREAMABLE | tex.TEX_F_PREMULTIPLIED_ALPHA
        opts.width = 16
        opts.height = 16
        opts.depth_or_layers = 1
        opts.avg_color_linear[0] = 0x3F000000 // 0.5f
        opts.avg_color_linear[1] = 0x3E800000 // 0.25f
        opts.avg_color_linear[2] = 0x3E000000 // 0.125f
        opts.avg_color_linear[3] = 0x3F800000 // 1.0f
        opts.frame_rate_hz = 0
        opts.source_kind = 0

        local mips: [3]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, 3 * sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = 256
        mips[0].compression = tex.TEX_COMP_ZSTD
        mips[1].data = &ws.mip1_src[0]
        mips[1].len = 64
        mips[1].compression = tex.TEX_COMP_LZ4
        mips[2].data = &ws.mip2_src[0]
        mips[2].len = 16
        mips[2].compression = tex.TEX_COMP_NONE

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = &ws.comp_scratch[0]
        req.comp_cap = 163840
        req.out_bytes = &out_len

        if tex.encode(&req) ~= tex.OK then
            return 201
        end

        // Determinism check: encode again into enc_buf2
        local out_len2: usize = 0
        req.dst = &ws.enc_buf2[0]
        req.out_bytes = &out_len2
        if tex.encode(&req) ~= tex.OK then
            return 202
        end
        if out_len ~= out_len2 or not smem.eq(&ws.enc_buf[0], &ws.enc_buf2[0], out_len) then
            return 203
        end

        // Full validate
        if tex.validate(&ws.enc_buf[0], out_len, &ws.b3_scratch[0]) ~= tex.OK then
            return 204
        end

        // Page-0 only open_header (len == 128)
        local hdr: tex.TexHeader
        if tex.open_header(&ws.enc_buf[0], 128, &hdr) ~= tex.OK then
            return 205
        end
        if hdr.mip_table_off ~= 4096 or hdr.mip_count ~= 3 or hdr.tail_mip_count ~= 2 then
            return 206
        end

        // Out-of-range mip returns ERR_NOENT
        local desc: tex.TexMipDesc
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 3, &desc) ~= tex.ERR_NOENT then
            return 207
        end

        // Decode & verify mip 2 (NONE)
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 2, &desc) ~= tex.OK then
            return 208
        end
        if desc.compression ~= tex.TEX_COMP_NONE or desc.uncompressed_bytes ~= 16 then
            return 209
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.OK then
            return 210
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip2_src[0], 16) then
            return 211
        end

        // Decode & verify mip 1 (LZ4)
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 1, &desc) ~= tex.OK then
            return 212
        end
        if desc.compression ~= tex.TEX_COMP_LZ4 or desc.uncompressed_bytes ~= 64 then
            return 213
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.OK then
            return 214
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip1_src[0], 64) then
            return 215
        end

        // Decode & verify mip 0 (ZSTD)
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &desc) ~= tex.OK then
            return 216
        end
        if desc.compression ~= tex.TEX_COMP_ZSTD or desc.uncompressed_bytes ~= 256 then
            return 217
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.OK then
            return 218
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip0_src[0], 256) then
            return 219
        end

        return 0
    end

    // Test 3: BC5 linear normal map with default page_shift=14 (16 KiB Page 0).
    export function test_bc5_normal_roundtrip(ws: *TestWorkspace): i64
        _fill_pattern(&ws.mip0_src[0], 256, 0x44)

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = tex.TEX_FMT_BC5
        opts.dimension = tex.TEX_DIM_2D
        opts.color_space = tex.TEX_CS_LINEAR
        opts.mip_count = 1
        opts.tail_mip_count = 1
        opts.page_shift = 0 // default -> 14 (16384 B)
        opts.flags = tex.TEX_F_NORMAL_DERIVE_Z | tex.TEX_F_TAIL_STREAMABLE
        opts.width = 16
        opts.height = 16
        opts.depth_or_layers = 1
        opts.avg_color_linear[0] = 0x3F000000
        opts.avg_color_linear[1] = 0x3F000000
        opts.avg_color_linear[2] = 0x3F800000
        opts.avg_color_linear[3] = 0x3F800000

        local mips: [1]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = 256
        mips[0].compression = tex.TEX_COMP_LZ4

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = &ws.comp_scratch[0]
        req.comp_cap = 163840
        req.out_bytes = &out_len

        if tex.encode(&req) ~= tex.OK then
            return 301
        end
        if tex.validate(&ws.enc_buf[0], out_len, &ws.b3_scratch[0]) ~= tex.OK then
            return 302
        end

        local hdr: tex.TexHeader
        if tex.open_header(&ws.enc_buf[0], out_len, &hdr) ~= tex.OK then
            return 303
        end
        if hdr.page_shift ~= 14 or hdr.mip_table_off ~= 16384 or hdr.max_aniso ~= 8 then
            return 304
        end

        local desc: tex.TexMipDesc
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &desc) ~= tex.OK then
            return 305
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, nil) ~= tex.OK then
            return 306
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip0_src[0], 256) then
            return 307
        end
        return 0
    end

    // Test 4: CUBEMAP (6 faces) round-trip.
    export function test_cubemap_roundtrip(ws: *TestWorkspace): i64
        // BC1 8x8 x 6 faces: mip0 = (2*2*8)*6 = 192 B; mip1 (4x4) = (1*1*8)*6 = 48 B
        _fill_pattern(&ws.mip0_src[0], 192, 0x55)
        _fill_pattern(&ws.mip1_src[0], 48, 0x66)

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = tex.TEX_FMT_BC1
        opts.dimension = tex.TEX_DIM_CUBEMAP
        opts.color_space = tex.TEX_CS_SRGB
        opts.mip_count = 2
        opts.tail_mip_count = 1
        opts.wrap_u = tex.TEX_WRAP_CLAMP_EDGE
        opts.wrap_v = tex.TEX_WRAP_CLAMP_EDGE
        opts.wrap_w = tex.TEX_WRAP_CLAMP_EDGE
        opts.max_aniso = 4
        opts.page_shift = 12
        opts.width = 8
        opts.height = 8
        opts.depth_or_layers = 6

        local mips: [2]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, 2 * sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = 192
        mips[0].compression = tex.TEX_COMP_LZ4
        mips[1].data = &ws.mip1_src[0]
        mips[1].len = 48
        mips[1].compression = tex.TEX_COMP_NONE

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = &ws.comp_scratch[0]
        req.comp_cap = 163840
        req.out_bytes = &out_len

        if tex.encode(&req) ~= tex.OK then
            return 401
        end
        if tex.validate(&ws.enc_buf[0], out_len, &ws.b3_scratch[0]) ~= tex.OK then
            return 402
        end

        local hdr: tex.TexHeader
        if tex.open_header(&ws.enc_buf[0], out_len, &hdr) ~= tex.OK then
            return 403
        end

        local desc: tex.TexMipDesc
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &desc) ~= tex.OK then
            return 404
        end
        if desc.slice_pitch_bytes ~= 32 or desc.uncompressed_bytes ~= 192 then
            return 405
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, nil) ~= tex.OK then
            return 406
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip0_src[0], 192) then
            return 407
        end

        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 1, &desc) ~= tex.OK then
            return 408
        end
        if desc.slice_pitch_bytes ~= 8 or desc.uncompressed_bytes ~= 48 then
            return 409
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, nil) ~= tex.OK then
            return 410
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip1_src[0], 48) then
            return 411
        end

        return 0
    end

    // Test 5: 3D volume (depth >> m) round-trip + unaligned +3 byte buffer parse.
    export function test_3d_and_unaligned(ws: *TestWorkspace): i64
        // RGBA8 3D 8x8x4: mip0=1024 B (depth 4), mip1=128 B (depth 2), mip2=16 B (depth 1)
        _fill_pattern(&ws.mip0_src[0], 1024, 0x77)
        _fill_pattern(&ws.mip1_src[0], 128, 0x88)
        _fill_pattern(&ws.mip2_src[0], 16, 0x99)

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = tex.TEX_FMT_RGBA8
        opts.dimension = tex.TEX_DIM_3D
        opts.color_space = tex.TEX_CS_LINEAR
        opts.mip_count = 3
        opts.tail_mip_count = 2
        opts.page_shift = 12
        opts.max_aniso = 1
        opts.width = 8
        opts.height = 8
        opts.depth_or_layers = 4

        local mips: [3]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, 3 * sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = 1024
        mips[0].compression = tex.TEX_COMP_ZSTD
        mips[1].data = &ws.mip1_src[0]
        mips[1].len = 128
        mips[1].compression = tex.TEX_COMP_LZ4
        mips[2].data = &ws.mip2_src[0]
        mips[2].len = 16
        mips[2].compression = tex.TEX_COMP_NONE

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = &ws.comp_scratch[0]
        req.comp_cap = 163840
        req.out_bytes = &out_len

        if tex.encode(&req) ~= tex.OK then
            return 501
        end

        // Copy to +3 byte unaligned address and parse/validate/decode directly!
        local unaligned: *u8 = _ptr_mut_add(&ws.unalign_buf[0], 3)
        tmp = smem.copy(unaligned, &ws.enc_buf[0], out_len)

        if tex.validate(unaligned as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.OK then
            return 502
        end

        local hdr: tex.TexHeader
        if tex.open_header(unaligned as *const u8, out_len, &hdr) ~= tex.OK then
            return 503
        end

        local desc: tex.TexMipDesc
        if tex.get_mip_desc(unaligned as *const u8, out_len, &hdr, 0, &desc) ~= tex.OK then
            return 504
        end
        if desc.uncompressed_bytes ~= 1024 then
            return 505
        end
        if tex.decode_mip(unaligned as *const u8, out_len, &desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.OK then
            return 506
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip0_src[0], 1024) then
            return 507
        end

        if tex.get_mip_desc(unaligned as *const u8, out_len, &hdr, 1, &desc) ~= tex.OK then
            return 508
        end
        if desc.uncompressed_bytes ~= 128 then
            return 509
        end
        if tex.decode_mip(unaligned as *const u8, out_len, &desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.OK then
            return 510
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip1_src[0], 128) then
            return 511
        end

        if tex.get_mip_desc(unaligned as *const u8, out_len, &hdr, 2, &desc) ~= tex.OK then
            return 512
        end
        if desc.uncompressed_bytes ~= 16 then
            return 513
        end
        if tex.decode_mip(unaligned as *const u8, out_len, &desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.OK then
            return 514
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip2_src[0], 16) then
            return 515
        end

        return 0
    end

    // Test 6: Full negative adversarial matrix.
    export function test_adversarial_matrix(ws: *TestWorkspace): i64
        // Build a valid 2-mip 8x8 BC7 baseline into enc_buf
        _fill_pattern(&ws.mip0_src[0], 64, 0xA1)
        _fill_pattern(&ws.mip1_src[0], 16, 0xB2)

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = tex.TEX_FMT_BC7
        opts.dimension = tex.TEX_DIM_2D
        opts.color_space = tex.TEX_CS_SRGB
        opts.mip_count = 2
        opts.tail_mip_count = 1
        opts.page_shift = 12
        opts.max_aniso = 8
        opts.width = 8
        opts.height = 8
        opts.depth_or_layers = 1

        local mips: [2]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, 2 * sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = 64
        mips[0].compression = tex.TEX_COMP_NONE
        mips[1].data = &ws.mip1_src[0]
        mips[1].len = 16
        mips[1].compression = tex.TEX_COMP_NONE

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = nil
        req.comp_cap = 0
        req.out_bytes = &out_len

        if tex.encode(&req) ~= tex.OK then
            return 600
        end

        // 601: Encode rejects BC6H_UF16 + SRGB
        opts.pixel_format = tex.TEX_FMT_BC6H_UF16
        opts.color_space = tex.TEX_CS_SRGB
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 601
        end

        // 602: Encode rejects BC4/BC5/RGBA16F/RGBA8_SNORM + SRGB
        opts.pixel_format = tex.TEX_FMT_BC4
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 602
        end
        opts.pixel_format = tex.TEX_FMT_BC5
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 603
        end
        opts.pixel_format = tex.TEX_FMT_RGBA16F
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 604
        end
        opts.pixel_format = tex.TEX_FMT_RGBA8_SNORM
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 605
        end

        // 606: Encode rejects 5-layer cubemap
        opts.pixel_format = tex.TEX_FMT_BC7
        opts.dimension = tex.TEX_DIM_CUBEMAP
        opts.depth_or_layers = 5
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 606
        end

        // 607: Encode rejects wrap_u = 4
        opts.dimension = tex.TEX_DIM_2D
        opts.depth_or_layers = 1
        opts.wrap_u = 4
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 607
        end

        // 608: Encode rejects NaN / Inf in avg_color_linear
        opts.wrap_u = 0
        opts.avg_color_linear[0] = 0x7FC00000 // NaN
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 608
        end
        opts.avg_color_linear[0] = 0x7F800000 // +Inf
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 609
        end
        opts.avg_color_linear[0] = 0xFF800000 // -Inf
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 610
        end

        // 611: Encode with dst_cap too small -> ERR_NOSPC
        opts.avg_color_linear[0] = 0
        req.dst_cap = 256
        if tex.encode(&req) ~= tex.ERR_NOSPC then
            return 611
        end
        req.dst_cap = 32768

        // 640: Encode with unaligned LZ4 comp_scratch (+1) -> ERR_INVAL
        mips[0].compression = tex.TEX_COMP_LZ4
        req.comp_scratch = _ptr_mut_add(&ws.comp_scratch[0], 1)
        req.comp_cap = 163839
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 640
        end
        mips[0].compression = tex.TEX_COMP_NONE
        req.comp_scratch = nil
        req.comp_cap = 0

        // Re-encode clean baseline into enc_buf
        if tex.encode(&req) ~= tex.OK then
            return 612
        end

        local hdr: tex.TexHeader
        local mut: *u8 = &ws.enc_buf2[0]

        // 613: Wire mutation — BC6H_UF16 + SRGB with valid CRC -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        hdr.pixel_format = tex.TEX_FMT_BC6H_UF16
        hdr.color_space = tex.TEX_CS_SRGB
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_INVAL then
            return 613
        end

        // 614: Wire mutation — 5-layer cubemap with valid CRC -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        hdr.dimension = tex.TEX_DIM_CUBEMAP
        hdr.depth_or_layers = 5
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 614
        end

        // 615: Wire mutation — wrap_u = 4 with valid CRC -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        hdr.wrap_u = 4
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 615
        end

        // 616: Wire mutation — NaN avg_color_linear with valid CRC -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        hdr.avg_color_linear[2] = 0x7FC00001
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 616
        end

        // 617: Wire mutation — Inf avg_color_linear with valid CRC -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        hdr.avg_color_linear[1] = 0x7F800000
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 617
        end

        // 618: Wire mutation — unknown flag bit (1 << 5) with valid CRC -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        hdr.flags = 32
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 618
        end

        // 619: Wire mutation — non-zero reserved0 -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        local res_p: *u8 = _ptr_mut_add(mut, 0x7E)
        res_p.* = 1
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 619
        end

        // 620: Wire mutation — non-tail-first order (swap table[0] and table[1]) -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        local d0: tex.TexMipDesc
        local d1: tex.TexMipDesc
        local t0_p: *u8 = _ptr_mut_add(mut, hdr.mip_table_off)
        local t1_p: *u8 = _ptr_mut_add(mut, hdr.mip_table_off + 32)
        tmp = smem.copy(&d0 as *u8, t0_p as *const u8, sizeof(tex.TexMipDesc))
        tmp = smem.copy(&d1 as *u8, t1_p as *const u8, sizeof(tex.TexMipDesc))
        tmp = smem.copy(t0_p, &d1 as *const u8, sizeof(tex.TexMipDesc))
        tmp = smem.copy(t1_p, &d0 as *const u8, sizeof(tex.TexMipDesc))
        _recompute_hashes(mut, &ws.b3_scratch[0])
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_INVAL then
            return 620
        end

        // 621: Wire mutation — unaligned data_off (offset + 4) -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        t0_p = _ptr_mut_add(mut, hdr.mip_table_off)
        tmp = smem.copy(&d0 as *u8, t0_p as *const u8, sizeof(tex.TexMipDesc))
        d0.data_off = d0.data_off + 4
        tmp = smem.copy(t0_p, &d0 as *const u8, sizeof(tex.TexMipDesc))
        _recompute_hashes(mut, &ws.b3_scratch[0])
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_INVAL then
            return 621
        end

        // 622: 1-bit flip in header_crc32c -> ERR_CORRUPT
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        local crc_p: *u8 = _ptr_mut_add(mut, 0x78)
        crc_p.* = crc_p.* ^ 1
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_CORRUPT then
            return 622
        end

        // 623: 1-bit flip in payload_blake3 (with valid header CRC) -> ERR_CORRUPT
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        local b3_p: *u8 = _ptr_mut_add(mut, 0x58)
        b3_p.* = b3_p.* ^ 1
        _recompute_hdr_crc(mut)
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_CORRUPT then
            return 623
        end

        // 624: 1-bit flip in mip_crc32c (with valid BLAKE3 & header CRC) -> validate & decode_mip return ERR_CORRUPT
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        t0_p = _ptr_mut_add(mut, hdr.mip_table_off)
        tmp = smem.copy(&d0 as *u8, t0_p as *const u8, sizeof(tex.TexMipDesc))
        d0.mip_crc32c = d0.mip_crc32c ^ 1
        tmp = smem.copy(t0_p, &d0 as *const u8, sizeof(tex.TexMipDesc))
        _recompute_hashes(mut, &ws.b3_scratch[0])
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_CORRUPT then
            return 624
        end
        if tex.decode_mip(mut as *const u8, out_len, &d0, &ws.dec_buf[0], 4096, nil) ~= tex.ERR_CORRUPT then
            return 625
        end

        // 626: Truncated buffer -> ERR_CORRUPT
        if tex.open_header(&ws.enc_buf[0], 127, &hdr) ~= tex.ERR_CORRUPT then
            return 626
        end
        if tex.validate(&ws.enc_buf[0], out_len - 1, &ws.b3_scratch[0]) ~= tex.ERR_CORRUPT then
            return 627
        end

        // 628: Overflowing span (stored_bytes = 0xFFFFFFFF) -> ERR_CORRUPT
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        t0_p = _ptr_mut_add(mut, hdr.mip_table_off)
        tmp = smem.copy(&d0 as *u8, t0_p as *const u8, sizeof(tex.TexMipDesc))
        d0.stored_bytes = 0xFFFFFFFF
        tmp = smem.copy(t0_p, &d0 as *const u8, sizeof(tex.TexMipDesc))
        _recompute_hashes(mut, &ws.b3_scratch[0])
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_CORRUPT then
            return 628
        end

        // 629: decode_mip with insufficient dst_cap -> ERR_NOSPC
        if tex.open_header(&ws.enc_buf[0], out_len, &hdr) ~= tex.OK then
            return 629
        end
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &d0) ~= tex.OK then
            return 630
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &d0, &ws.dec_buf[0], 63, nil) ~= tex.ERR_NOSPC then
            return 631
        end

        // 632: get_mip_desc with overflowing mip_table_off -> ERR_INVAL
        hdr.mip_table_off = 0xFFFFFFFFFFFFFFE0
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &d0) ~= tex.ERR_INVAL then
            return 632
        end

        // 633: frame_rate_hz negative (-1.0f) and NaN -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        hdr.frame_rate_hz = 0xBF800000
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 633
        end
        hdr.frame_rate_hz = 0x7FC00000
        tmp = smem.copy(mut, &hdr as *const u8, sizeof(tex.TexHeader))
        _recompute_hdr_crc(mut)
        if tex.open_header(mut as *const u8, out_len, &hdr) ~= tex.ERR_INVAL then
            return 639
        end

        // 634: TexMipDesc.flags != 0 with valid hashes -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        t0_p = _ptr_mut_add(mut, hdr.mip_table_off)
        tmp = smem.copy(&d0 as *u8, t0_p as *const u8, sizeof(tex.TexMipDesc))
        d0.flags = 1
        tmp = smem.copy(t0_p, &d0 as *const u8, sizeof(tex.TexMipDesc))
        _recompute_hashes(mut, &ws.b3_scratch[0])
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_INVAL then
            return 634
        end

        // 635: Overlapping mip descriptors (d1.data_off == d0.data_off) -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        t0_p = _ptr_mut_add(mut, hdr.mip_table_off)
        t1_p = _ptr_mut_add(mut, hdr.mip_table_off + (sizeof(tex.TexMipDesc) as u64))
        tmp = smem.copy(&d0 as *u8, t0_p as *const u8, sizeof(tex.TexMipDesc))
        tmp = smem.copy(&d1 as *u8, t1_p as *const u8, sizeof(tex.TexMipDesc))
        d1.data_off = d0.data_off
        tmp = smem.copy(t1_p, &d1 as *const u8, sizeof(tex.TexMipDesc))
        _recompute_hashes(mut, &ws.b3_scratch[0])
        if tex.validate(mut as *const u8, out_len, &ws.b3_scratch[0]) ~= tex.ERR_INVAL then
            return 635
        end

        // 636: Corrupt LZ4 payload with valid CRC32C -> ERR_CORRUPT, and ZSTD nil scratch -> ERR_INVAL
        tmp = smem.copy(mut, &ws.enc_buf[0], out_len)
        tmp = smem.copy(&hdr as *u8, mut as *const u8, sizeof(tex.TexHeader))
        t0_p = _ptr_mut_add(mut, hdr.mip_table_off)
        tmp = smem.copy(&d0 as *u8, t0_p as *const u8, sizeof(tex.TexMipDesc))
        d0.compression = tex.TEX_COMP_LZ4
        d0.stored_bytes = 2
        local p_pay: *u8 = _ptr_mut_add(mut, d0.data_off)
        p_pay.* = 0xFF
        _ptr_mut_add(p_pay, 1).* = 0xFF
        d0.mip_crc32c = crc32c.hash(p_pay as *const u8, 2)
        if tex.decode_mip(mut as *const u8, out_len, &d0, &ws.dec_buf[0], 4096, nil) ~= tex.ERR_CORRUPT then
            return 636
        end
        d0.compression = tex.TEX_COMP_ZSTD
        if tex.decode_mip(mut as *const u8, out_len, &d0, &ws.dec_buf[0], 4096, nil) ~= tex.ERR_INVAL then
            return 637
        end

        // 638: Block-compressed 32-bit mip_layout overflow (BC7 0xFFFFFFFF x 0xFFFFFFFF) -> ERR_INVAL
        local ov_q: tex.TexMipQuery
        ov_q.pixel_format = tex.TEX_FMT_BC7
        ov_q.dimension = tex.TEX_DIM_2D
        ov_q.mip_level = 0
        ov_q.width = 0xFFFFFFFF
        ov_q.height = 0xFFFFFFFF
        ov_q.depth_or_layers = 1
        local ov_lay: tex.TexMipLayout
        if tex.mip_layout(&ov_q, &ov_lay) ~= tex.ERR_INVAL then
            return 638
        end

        return 0
    end

    // Helper: compute MSE * 100 across RGBA (or specified channel count: 1=R, 3=RGB, 4=RGBA).
    function _compute_mse_x100(a: *const u8, b: *const u8, w: u32, h: u32, nch: u32): u64
        local px: u64 = (w as u64) * (h as u64)
        local sum: u64 = 0
        local i: u64 = 0
        while i < px do
            local base: u64 = i * 4
            local c: u32 = 0
            while c < nch do
                local va: i64 = _ptr_const_add(a, base + (c as u64)).* as i64
                local vb: i64 = _ptr_const_add(b, base + (c as u64)).* as i64
                local d: i64 = va - vb
                sum = sum + ((d * d) as u64)
                c = c + 1
            end
            i = i + 1
        end
        return (sum * 100) / (px * (nch as u64))
    end

    // Test 7: Semantic Mip Generation (sRGB Albedo, Linear, Normal, Alpha Coverage).
    export function test_semantic_mips(ws: *TestWorkspace): i64
        // 7a. SRGB_ALBEDO: 2x2 black/white checkerboard -> linear 0.5 -> sRGB ~188 (NOT naive 127)
        local chk: [16]u8
        chk[0] = 0;   chk[1] = 0;   chk[2] = 0;   chk[3] = 255
        chk[4] = 255; chk[5] = 255; chk[6] = 255; chk[7] = 255
        chk[8] = 255; chk[9] = 255; chk[10] = 255; chk[11] = 255
        chk[12] = 0;  chk[13] = 0;  chk[14] = 0;  chk[15] = 255

        local out1: [4]u8
        if tex_mip.downsample_mip(&chk[0], 2, 2, &out1[0], tex_mip.TEX_MIP_SRGB_ALBEDO, 128) ~= tex.OK then
            return 701
        end
        if out1[0] < 187 or out1[0] > 189 or out1[1] ~= out1[0] or out1[2] ~= out1[0] or out1[3] ~= 255 then
            return 702
        end

        // 7b. Premultiplied alpha: 1 opaque white + 3 transparent black -> RGB stays 255 (no dark halo), A=64
        chk[0] = 255; chk[1] = 255; chk[2] = 255; chk[3] = 255
        chk[4] = 0;   chk[5] = 0;   chk[6] = 0;   chk[7] = 0
        chk[8] = 0;   chk[9] = 0;   chk[10] = 0;  chk[11] = 0
        chk[12] = 0;  chk[13] = 0;  chk[14] = 0;  chk[15] = 0
        if tex_mip.downsample_mip(&chk[0], 2, 2, &out1[0], tex_mip.TEX_MIP_SRGB_ALBEDO, 128) ~= tex.OK then
            return 703
        end
        if out1[0] ~= 255 or out1[1] ~= 255 or out1[2] ~= 255 or out1[3] < 63 or out1[3] > 65 then
            return 704
        end

        // 7c. LINEAR: 2x2 black/white -> 128
        chk[0] = 0;   chk[1] = 0;   chk[2] = 0;   chk[3] = 255
        chk[4] = 255; chk[5] = 255; chk[6] = 255; chk[7] = 255
        chk[8] = 255; chk[9] = 255; chk[10] = 255; chk[11] = 255
        chk[12] = 0;  chk[13] = 0;  chk[14] = 0;  chk[15] = 255
        if tex_mip.downsample_mip(&chk[0], 2, 2, &out1[0], tex_mip.TEX_MIP_LINEAR, 128) ~= tex.OK then
            return 705
        end
        if out1[0] < 127 or out1[0] > 128 or out1[3] ~= 255 then
            return 706
        end

        // 7d. NORMAL: 2x2 angled normals (+/-0.5, 0, 0.866) -> unit (0, 0, 1) == (128, 128, 255)
        chk[0] = 64;  chk[1] = 128; chk[2] = 238; chk[3] = 255
        chk[4] = 191; chk[5] = 128; chk[6] = 238; chk[7] = 255
        chk[8] = 191; chk[9] = 128; chk[10] = 238; chk[11] = 255
        chk[12] = 64; chk[13] = 128; chk[14] = 238; chk[15] = 255
        if tex_mip.downsample_mip(&chk[0], 2, 2, &out1[0], tex_mip.TEX_MIP_NORMAL, 128) ~= tex.OK then
            return 707
        end
        if out1[0] < 127 or out1[0] > 128 or out1[1] < 127 or out1[1] > 128 or out1[2] ~= 255 then
            return 708
        end

        // 7e. NORMAL with B == 0 (Z reconstruction): same (+/-0.5, 0) -> (128, 128, 255)
        chk[2] = 0; chk[6] = 0; chk[10] = 0; chk[14] = 0
        if tex_mip.downsample_mip(&chk[0], 2, 2, &out1[0], tex_mip.TEX_MIP_NORMAL, 128) ~= tex.OK then
            return 709
        end
        if out1[0] < 127 or out1[0] > 128 or out1[1] < 127 or out1[1] > 128 or out1[2] ~= 255 then
            return 710
        end

        // 7f. Odd/NPOT 3x1 linear: edge texel at x=2 (255) MUST contribute (avg of 0, 0, 255 = 85)
        local odd3: [12]u8
        odd3[0] = 0; odd3[1] = 0; odd3[2] = 0; odd3[3] = 255
        odd3[4] = 0; odd3[5] = 0; odd3[6] = 0; odd3[7] = 255
        odd3[8] = 255; odd3[9] = 255; odd3[10] = 255; odd3[11] = 255
        if tex_mip.downsample_mip(&odd3[0], 3, 1, &out1[0], tex_mip.TEX_MIP_LINEAR, 128) ~= tex.OK then
            return 711
        end
        if out1[0] < 84 or out1[0] > 86 then
            return 712
        end

        // 7g. ALPHA_COVERAGE: 64x64 sparse leaf alpha mask across 4 mip levels (64->32->16->8)
        local y: u32 = 0
        while y < 64 do
            local x: u32 = 0
            while x < 64 do
                local hval: u32 = ((x * 73 + y * 151 + (x * y) * 19) ^ (x * 13 + y * 29)) & 255
                local dx_c: i64 = (x as i64) - 32
                local dy_c: i64 = (y as i64) - 32
                local r2: i64 = dx_c * dx_c + dy_c * dy_c
                local av_i: i64 = 240 - (r2 / 5) + (((hval as i64) - 128) / 2)
                local av: u8 = 0
                if av_i <= 0 then
                    av = 0
                elseif av_i >= 255 then
                    av = 255
                else
                    av = av_i as u8
                end
                local off: u64 = (((y as u64) * 64) + (x as u64)) * 4
                ws.rgba_a[off] = 60
                ws.rgba_a[off + 1] = 160
                ws.rgba_a[off + 2] = 50
                ws.rgba_a[off + 3] = av
                x = x + 1
            end
            y = y + 1
        end

        local cov0_num: u64 = tex_mip.measure_alpha_coverage(&ws.rgba_a[0], 64, 64, 128)
        local cov0_den: u64 = 64 * 64
        if cov0_num == 0 or cov0_num == cov0_den then
            return 713
        end

        local cur_w: u32 = 64
        local cur_h: u32 = 64
        local lvl: u32 = 0
        while lvl < 3 do
            local next_w: u32 = cur_w >> 1
            local next_h: u32 = cur_h >> 1
            local src_p: *const u8 = &ws.rgba_a[0]
            local dst_p: *u8 = &ws.rgba_b[0]
            if (lvl & 1) == 1 then
                src_p = &ws.rgba_b[0]
                dst_p = &ws.rgba_a[0]
            end
            if tex_mip.downsample_mip(src_p, cur_w, cur_h, dst_p, tex_mip.TEX_MIP_ALPHA_COVERAGE, 0) ~= tex.OK then
                return 714
            end
            if tex_mip.preserve_alpha_coverage(dst_p, next_w, next_h, cov0_num, cov0_den, 128) ~= tex.OK then
                return 715
            end
            local c_num: u64 = tex_mip.measure_alpha_coverage(dst_p as *const u8, next_w, next_h, 128)
            local c_den: u64 = (next_w as u64) * (next_h as u64)
            local lhs: u64 = c_num * cov0_den
            local rhs: u64 = cov0_num * c_den
            local diff: u64 = 0
            if lhs > rhs then
                diff = lhs - rhs
            else
                diff = rhs - lhs
            end
            if diff * 100 > 3 * c_den * cov0_den then
                return 716 + (lvl as i64)
            end
            cur_w = next_w
            cur_h = next_h
            lvl = lvl + 1
        end

        // 7h. 100% opaque A=255 texture preserves A == 255 across consecutive ALPHA_COVERAGE mips
        local pi: u64 = 0
        while pi < 256 do
            ws.rgba_a[pi * 4] = 180
            ws.rgba_a[pi * 4 + 1] = 120
            ws.rgba_a[pi * 4 + 2] = 60
            ws.rgba_a[pi * 4 + 3] = 255
            pi = pi + 1
        end
        if tex_mip.downsample_mip(&ws.rgba_a[0], 16, 16, &ws.rgba_b[0], tex_mip.TEX_MIP_ALPHA_COVERAGE, 128) ~= tex.OK then
            return 720
        end
        if tex_mip.measure_alpha_coverage(&ws.rgba_b[0], 8, 8, 128) ~= 64 then
            return 721
        end
        pi = 0
        while pi < 64 do
            if ws.rgba_b[pi * 4 + 3] ~= 255 then
                return 722
            end
            pi = pi + 1
        end
        if tex_mip.downsample_mip(&ws.rgba_b[0], 8, 8, &ws.rgba_a[0], tex_mip.TEX_MIP_ALPHA_COVERAGE, 128) ~= tex.OK then
            return 723
        end
        if tex_mip.measure_alpha_coverage(&ws.rgba_a[0], 4, 4, 128) ~= 16 then
            return 724
        end
        pi = 0
        while pi < 16 do
            if ws.rgba_a[pi * 4 + 3] ~= 255 then
                return 725
            end
            pi = pi + 1
        end

        // 7i. preserve_alpha_coverage & downsample_mip validation
        if tex_mip.preserve_alpha_coverage(&ws.rgba_a[0], 4, 4, 1, 2, 0) ~= tex.ERR_INVAL then
            return 726
        end
        if tex_mip.preserve_alpha_coverage(&ws.rgba_a[0], 4, 4, 5, 4, 128) ~= tex.ERR_INVAL then
            return 727
        end
        if tex_mip.preserve_alpha_coverage(&ws.rgba_a[0], 0x10000, 0x10000, 1, 2, 128) ~= tex.ERR_INVAL then
            return 728
        end
        if tex_mip.downsample_mip(&ws.rgba_a[0], 0x10000, 0x10000, &ws.rgba_b[0], tex_mip.TEX_MIP_LINEAR, 128) ~= tex.ERR_INVAL then
            return 729
        end

        // 7j. Cancelling opposite normals -> fallback (0,0,1) = (128,128,255) & 33x33 odd normal map
        chk[0] = 0;   chk[1] = 0;   chk[2] = 1;   chk[3] = 255
        chk[4] = 255; chk[5] = 255; chk[6] = 254; chk[7] = 255
        chk[8] = 255; chk[9] = 255; chk[10] = 254; chk[11] = 255
        chk[12] = 0;  chk[13] = 0;  chk[14] = 1;  chk[15] = 255
        if tex_mip.downsample_mip(&chk[0], 2, 2, &out1[0], tex_mip.TEX_MIP_NORMAL, 128) ~= tex.OK then
            return 730
        end
        if out1[0] ~= 128 or out1[1] ~= 128 or out1[2] ~= 255 then
            return 731
        end

        pi = 0
        while pi < 33 * 33 do
            ws.rgba_a[pi * 4] = 191
            ws.rgba_a[pi * 4 + 1] = 128
            ws.rgba_a[pi * 4 + 2] = 238
            ws.rgba_a[pi * 4 + 3] = 255
            pi = pi + 1
        end
        if tex_mip.downsample_mip(&ws.rgba_a[0], 33, 33, &ws.rgba_b[0], tex_mip.TEX_MIP_NORMAL, 128) ~= tex.OK then
            return 732
        end
        if ws.rgba_b[0] < 190 or ws.rgba_b[0] > 192 or ws.rgba_b[2] < 237 or ws.rgba_b[2] > 239 then
            return 733
        end

        return 0
    end

    // Helper: pack encoded blocks into TEX1, validate, decode_mip, decode_blocks -> rgba_b.
    function _roundtrip_codec_tex1(
        ws: *TestWorkspace,
        fmt: u16,
        cs: u8,
        w: u32,
        h: u32,
        src_rgba: *const u8
    ): i64
        local blk_len, enc_rc = tex_codec.encode_blocks(fmt, src_rgba, w, h, &ws.mip0_src[0], 4096)
        if enc_rc ~= tex.OK or blk_len == 0 then
            return 1
        end

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = fmt
        opts.dimension = tex.TEX_DIM_2D
        opts.color_space = cs
        opts.mip_count = 1
        opts.tail_mip_count = 1
        opts.page_shift = 12
        opts.max_aniso = 8
        opts.width = w
        opts.height = h
        opts.depth_or_layers = 1

        local mips: [1]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = blk_len as u64
        mips[0].compression = tex.TEX_COMP_LZ4

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = &ws.comp_scratch[0]
        req.comp_cap = 163840
        req.out_bytes = &out_len

        if tex.encode(&req) ~= tex.OK then
            return 2
        end
        if tex.validate(&ws.enc_buf[0], out_len, &ws.b3_scratch[0]) ~= tex.OK then
            return 3
        end

        local hdr: tex.TexHeader
        if tex.open_header(&ws.enc_buf[0], out_len, &hdr) ~= tex.OK then
            return 4
        end
        local desc: tex.TexMipDesc
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &desc) ~= tex.OK then
            return 5
        end
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, nil) ~= tex.OK then
            return 6
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip0_src[0], blk_len) then
            return 7
        end

        local dreq: tex_codec.TexBlockDecodeReq
        dreq.blocks = &ws.dec_buf[0]
        dreq.blocks_len = blk_len
        dreq.dst_rgba = &ws.rgba_b[0]
        dreq.dst_cap = 16384
        dreq.width = w
        dreq.height = h
        dreq.fmt = fmt
        dreq._pad0 = 0
        dreq._pad1 = 0
        if tex_codec.decode_blocks(&dreq) ~= tex.OK then
            return 8
        end
        return 0
    end

    // Test 8: Native GPU Block Codecs (BC1, BC3, BC4, BC5, BC7, ASTC_4X4) + TEX1 Round-Trip.
    export function test_gpu_codecs_and_tex1(ws: *TestWorkspace): i64
        local w: u32 = 19
        local h: u32 = 13

        // 8a. Fill NPOT 19x13 smooth opaque RGB gradient into rgba_a
        local y: u32 = 0
        while y < h do
            local x: u32 = 0
            while x < w do
                local off: u64 = (((y as u64) * (w as u64)) + (x as u64)) * 4
                ws.rgba_a[off] = (20 + x * 6 + y * 5) as u8
                ws.rgba_a[off + 1] = (30 + x * 4 + y * 7) as u8
                ws.rgba_a[off + 2] = (40 + (x + y) * 5) as u8
                ws.rgba_a[off + 3] = 255
                x = x + 1
            end
            y = y + 1
        end

        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_BC1, tex.TEX_CS_SRGB, w, h, &ws.rgba_a[0]) ~= 0 then
            return 801
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 3) > 4000 then
            return 802
        end

        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_BC4, tex.TEX_CS_LINEAR, w, h, &ws.rgba_a[0]) ~= 0 then
            return 803
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 1) > 4000 then
            return 804
        end

        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_BC7, tex.TEX_CS_SRGB, w, h, &ws.rgba_a[0]) ~= 0 then
            return 805
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 4) > 2500 then
            return 806
        end

        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_ASTC_4X4, tex.TEX_CS_SRGB, w, h, &ws.rgba_a[0]) ~= 0 then
            return 807
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 4) > 2500 then
            return 808
        end

        // 8b. Fill NPOT 19x13 smooth RGBA gradient with alpha variation
        y = 0
        while y < h do
            local x: u32 = 0
            while x < w do
                local off: u64 = (((y as u64) * (w as u64)) + (x as u64)) * 4
                ws.rgba_a[off] = (25 + x * 5 + y * 4) as u8
                ws.rgba_a[off + 1] = (40 + x * 4 + y * 6) as u8
                ws.rgba_a[off + 2] = (50 + (x + y) * 5) as u8
                ws.rgba_a[off + 3] = (60 + x * 5 + y * 4) as u8
                x = x + 1
            end
            y = y + 1
        end

        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_BC3, tex.TEX_CS_SRGB, w, h, &ws.rgba_a[0]) ~= 0 then
            return 809
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 4) > 2500 then
            return 810
        end

        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_BC7, tex.TEX_CS_SRGB, w, h, &ws.rgba_a[0]) ~= 0 then
            return 811
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 4) > 2500 then
            return 812
        end

        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_ASTC_4X4, tex.TEX_CS_SRGB, w, h, &ws.rgba_a[0]) ~= 0 then
            return 813
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 4) > 2500 then
            return 814
        end

        // 8c. BC5 unit normal map
        y = 0
        while y < h do
            local x: u32 = 0
            while x < w do
                local nx: f64 = ((x as f64) / 18.0 - 0.5) * 0.8
                local ny: f64 = ((y as f64) / 12.0 - 0.5) * 0.8
                local nz2: f64 = 1.0 - nx * nx - ny * ny
                local nz: f64 = 1.0
                local k: u32 = 0
                while k < 12 do
                    nz = 0.5 * (nz + nz2 / nz)
                    k = k + 1
                end
                local off: u64 = (((y as u64) * (w as u64)) + (x as u64)) * 4
                ws.rgba_a[off] = (((nx * 0.5 + 0.5) * 255.0 + 0.5) as u32) as u8
                ws.rgba_a[off + 1] = (((ny * 0.5 + 0.5) * 255.0 + 0.5) as u32) as u8
                ws.rgba_a[off + 2] = (((nz * 0.5 + 0.5) * 255.0 + 0.5) as u32) as u8
                ws.rgba_a[off + 3] = 255
                x = x + 1
            end
            y = y + 1
        end
        if _roundtrip_codec_tex1(ws, tex.TEX_FMT_BC5, tex.TEX_CS_LINEAR, w, h, &ws.rgba_a[0]) ~= 0 then
            return 815
        end
        if _compute_mse_x100(&ws.rgba_a[0], &ws.rgba_b[0], w, h, 4) > 4000 then
            return 816
        end

        // 8d. ASTC_4X4 exact Void-Extent LDR constant block
        local cblk: [64]u8
        local ci: u32 = 0
        while ci < 16 do
            cblk[ci * 4] = 42
            cblk[ci * 4 + 1] = 137
            cblk[ci * 4 + 2] = 211
            cblk[ci * 4 + 3] = 180
            ci = ci + 1
        end
        local ve_out: [16]u8
        local ve_len, ve_rc = tex_codec.encode_astc_4x4(&cblk[0], 4, 4, &ve_out[0], 16)
        if ve_rc ~= tex.OK or ve_len ~= 16 then
            return 817
        end
        if ve_out[0] ~= 0xFC or ve_out[1] ~= 0xFD or ve_out[2] ~= 0xFF or ve_out[7] ~= 0xFF then
            return 818
        end
        local ve_dec: [64]u8
        if tex_codec.decode_astc_4x4(&ve_out[0], 16, 4, 4, &ve_dec[0], 64) ~= tex.OK then
            return 819
        end
        if not smem.eq(&ve_dec[0], &cblk[0], 64) then
            return 820
        end

        // 8e. BC1 exact 1-bit punch-through alpha
        local pblk: [64]u8
        ci = 0
        while ci < 16 do
            if ci < 8 then
                pblk[ci * 4] = 200
                pblk[ci * 4 + 1] = 100
                pblk[ci * 4 + 2] = 50
                pblk[ci * 4 + 3] = 255
            else
                pblk[ci * 4] = 10
                pblk[ci * 4 + 1] = 20
                pblk[ci * 4 + 2] = 30
                pblk[ci * 4 + 3] = 0
            end
            ci = ci + 1
        end
        local bc1_out: [8]u8
        local bc1_len, bc1_rc = tex_codec.encode_bc1(&pblk[0], 4, 4, &bc1_out[0], 8)
        if bc1_rc ~= tex.OK or bc1_len ~= 8 then
            return 821
        end
        local bc1_dec: [64]u8
        if tex_codec.decode_bc1(&bc1_out[0], 8, 4, 4, &bc1_dec[0], 64) ~= tex.OK then
            return 822
        end
        ci = 0
        while ci < 16 do
            if ci < 8 then
                if bc1_dec[ci * 4 + 3] ~= 255 then
                    return 823
                end
            else
                if bc1_dec[ci * 4] ~= 0 or bc1_dec[ci * 4 + 1] ~= 0 or bc1_dec[ci * 4 + 2] ~= 0 or bc1_dec[ci * 4 + 3] ~= 0 then
                    return 824
                end
            end
            ci = ci + 1
        end

        // 8f. BC7 reserved 0x00 mode byte cleanly returns ERR_INVAL
        local bad_bc7: [16]u8
        local tmp2: *u8 = smem.zero(&bad_bc7[0], 16)
        if tex_codec.decode_bc7(&bad_bc7[0], 16, 4, 4, &bc1_dec[0], 64) ~= tex.ERR_INVAL then
            return 825
        end

        // 8g. Illegal ASTC Void-Extent blocks MUST return ERR_INVAL
        local bad_ve: [16]u8
        tmp2 = smem.copy(&bad_ve[0], &ve_out[0], 16)
        bad_ve[1] = 0xF1
        if tex_codec.decode_astc_4x4(&bad_ve[0], 16, 4, 4, &ve_dec[0], 64) ~= tex.ERR_INVAL then
            return 826
        end
        local bad_lo: u64 = 0xDFC | ((100 as u64) << 12) | ((50 as u64) << 25) | ((100 as u64) << 51)
        tmp2 = smem.copy(&bad_ve[0], &ve_out[0], 16)
        bad_ve[0] = (bad_lo & 0xFF) as u8
        bad_ve[1] = ((bad_lo >> 8) & 0xFF) as u8
        bad_ve[2] = ((bad_lo >> 16) & 0xFF) as u8
        bad_ve[3] = ((bad_lo >> 24) & 0xFF) as u8
        bad_ve[4] = ((bad_lo >> 32) & 0xFF) as u8
        bad_ve[5] = ((bad_lo >> 40) & 0xFF) as u8
        bad_ve[6] = ((bad_lo >> 48) & 0xFF) as u8
        bad_ve[7] = ((bad_lo >> 56) & 0xFF) as u8
        if tex_codec.decode_astc_4x4(&bad_ve[0], 16, 4, 4, &ve_dec[0], 64) ~= tex.ERR_INVAL then
            return 827
        end
        local ok_lo: u64 = 0xDFC | ((10 as u64) << 12) | ((20 as u64) << 25) | ((5 as u64) << 38) | ((15 as u64) << 51)
        bad_ve[0] = (ok_lo & 0xFF) as u8
        bad_ve[1] = ((ok_lo >> 8) & 0xFF) as u8
        bad_ve[2] = ((ok_lo >> 16) & 0xFF) as u8
        bad_ve[3] = ((ok_lo >> 24) & 0xFF) as u8
        bad_ve[4] = ((ok_lo >> 32) & 0xFF) as u8
        bad_ve[5] = ((ok_lo >> 40) & 0xFF) as u8
        bad_ve[6] = ((ok_lo >> 48) & 0xFF) as u8
        bad_ve[7] = ((ok_lo >> 56) & 0xFF) as u8
        if tex_codec.decode_astc_4x4(&bad_ve[0], 16, 4, 4, &ve_dec[0], 64) ~= tex.OK then
            return 828
        end

        // 8h. Known-answer Khronos golden block vectors
        local g_bc1: [8]u8
        g_bc1[0] = 0x00; g_bc1[1] = 0xF8
        g_bc1[2] = 0x1F; g_bc1[3] = 0x00
        g_bc1[4] = 0xE4; g_bc1[5] = 0x00; g_bc1[6] = 0x00; g_bc1[7] = 0x00
        if tex_codec.decode_bc1(&g_bc1[0], 8, 4, 4, &bc1_dec[0], 64) ~= tex.OK then
            return 829
        end
        if bc1_dec[0] ~= 255 or bc1_dec[2] ~= 0 or bc1_dec[4] ~= 0 or bc1_dec[6] ~= 255 then
            return 830
        end
        if bc1_dec[8] ~= 170 or bc1_dec[10] ~= 85 or bc1_dec[12] ~= 85 or bc1_dec[14] ~= 170 then
            return 831
        end

        local bc_lo: u64 = 0x053 | ((8 as u64) << 13) | ((200 as u64) << 17) | ((100 as u64) << 25) | ((160 as u64) << 33) | ((80 as u64) << 41) | ((120 as u64) << 49) | (((40 as u64) & 0x7F) << 57)
        local g_astc: [16]u8
        g_astc[0] = (bc_lo & 0xFF) as u8
        g_astc[1] = ((bc_lo >> 8) & 0xFF) as u8
        g_astc[2] = ((bc_lo >> 16) & 0xFF) as u8
        g_astc[3] = ((bc_lo >> 24) & 0xFF) as u8
        g_astc[4] = ((bc_lo >> 32) & 0xFF) as u8
        g_astc[5] = ((bc_lo >> 40) & 0xFF) as u8
        g_astc[6] = ((bc_lo >> 48) & 0xFF) as u8
        g_astc[7] = ((bc_lo >> 56) & 0xFF) as u8
        tmp2 = smem.zero(&g_astc[8], 8)
        if tex_codec.decode_astc_4x4(&g_astc[0], 16, 4, 4, &ve_dec[0], 64) ~= tex.OK then
            return 832
        end
        if ve_dec[0] ~= 70 or ve_dec[1] ~= 60 or ve_dec[2] ~= 40 or ve_dec[3] ~= 255 then
            return 833
        end

        ci = 0
        while ci < 16 do
            cblk[ci * 4] = 100
            cblk[ci * 4 + 1] = 150
            cblk[ci * 4 + 2] = 200
            cblk[ci * 4 + 3] = 250
            ci = ci + 1
        end
        local g_bc7: [16]u8
        local g7_len, g7_rc = tex_codec.encode_bc7(&cblk[0], 4, 4, &g_bc7[0], 16)
        if g7_rc ~= tex.OK or g7_len ~= 16 then
            return 834
        end
        if tex_codec.decode_bc7(&g_bc7[0], 16, 4, 4, &ve_dec[0], 64) ~= tex.OK then
            return 835
        end
        if not smem.eq(&ve_dec[0], &cblk[0], 64) then
            return 836
        end

        return 0
    end

    // Helper: Corphish round-trip case (encode -> validate -> compressed size -> decode_mip + decode_mip_ex).
    function _cor_roundtrip_case(
        ws: *TestWorkspace,
        fmt: u16,
        w: u32,
        h: u32,
        tier: u8,
        facade: u8
    ): i64
        local cs: u8 = tex.TEX_CS_LINEAR
        if fmt == tex.TEX_FMT_BC1 or fmt == tex.TEX_FMT_BC3 or fmt == tex.TEX_FMT_BC7 then
            cs = tex.TEX_CS_SRGB
        end
        local q: tex.TexMipQuery
        q.pixel_format = fmt
        q.dimension = tex.TEX_DIM_2D
        q.mip_level = 0
        q.width = w
        q.height = h
        q.depth_or_layers = 1
        local lay: tex.TexMipLayout
        if tex.mip_layout(&q, &lay) ~= tex.OK then
            return 1
        end
        local total: usize = lay.total_bytes as usize
        if total > 4096 then
            return 1
        end
        _fill_pattern(&ws.mip0_src[0], total, 0x3C)

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = fmt
        opts.dimension = tex.TEX_DIM_2D
        opts.color_space = cs
        opts.mip_count = 1
        opts.tail_mip_count = 1
        opts.page_shift = 12
        opts.max_aniso = 8
        opts.width = w
        opts.height = h
        opts.depth_or_layers = 1

        local mips: [1]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = total as u64
        mips[0].compression = tex.TEX_COMP_CORPHISH
        mips[0].corphish_tier = tier
        mips[0].corphish_facade = facade

        local enc_need: usize = tex.tex_corphish_enc_scratch(tier as u32, total as u64)
        if enc_need == 0 or enc_need > 1200000 then
            return 2
        end
        if tier == 0 then
            if enc_need ~= tex.tex_corphish_enc_scratch(4, total as u64) then
                return 2
            end
        end

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = &ws.comp_scratch[0]
        req.comp_cap = 1200000
        req.out_bytes = &out_len
        if tex.encode(&req) ~= tex.OK then
            return 3
        end
        if tex.validate(&ws.enc_buf[0], out_len, &ws.b3_scratch[0]) ~= tex.OK then
            return 4
        end
        local hdr: tex.TexHeader
        if tex.open_header(&ws.enc_buf[0], out_len, &hdr) ~= tex.OK then
            return 5
        end
        local desc: tex.TexMipDesc
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &desc) ~= tex.OK then
            return 5
        end
        if desc.compression ~= tex.TEX_COMP_CORPHISH or desc.uncompressed_bytes ~= lay.total_bytes then
            return 5
        end
        if desc.stored_bytes >= desc.uncompressed_bytes then
            return 6
        end

        local dec_need: usize = tex.tex_corphish_dec_scratch(&ws.enc_buf[0], out_len, &desc)
        if dec_need ~= 98304 then
            return 7
        end
        local nd: tex.TexMipDesc
        tmp = smem.copy(&nd as *u8, &desc as *const u8, sizeof(tex.TexMipDesc))
        nd.compression = tex.TEX_COMP_NONE
        if tex.tex_corphish_dec_scratch(&ws.enc_buf[0], out_len, &nd) ~= 0 then
            return 7
        end
        if tex.tex_corphish_dec_scratch(nil, out_len, &desc) ~= 0 then
            return 7
        end
        if tex.tex_corphish_dec_scratch(&ws.enc_buf[0], out_len, nil) ~= 0 then
            return 7
        end

        tmp = smem.zero(&ws.dec_buf[0], 4096)
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.OK then
            return 8
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip0_src[0], total) then
            return 8
        end

        tmp = smem.zero(&ws.dec_buf[0], 4096)
        local dreq: tex.TexDecodeMipReq
        dreq.buf = &ws.enc_buf[0]
        dreq.len = out_len
        dreq.desc = &desc
        dreq.dst = &ws.dec_buf[0]
        dreq.dst_cap = 4096
        dreq.scratch = &ws.dec_scratch[0]
        dreq.scratch_cap = dec_need
        if tex.decode_mip_ex(&dreq) ~= tex.OK then
            return 9
        end
        if not smem.eq(&ws.dec_buf[0], &ws.mip0_src[0], total) then
            return 9
        end
        return 0
    end

    // Test 9: TEX_COMP_CORPHISH round-trips with auto-hinted BCn/Shuffle facades + TIER_ENDEAVOR.
    export function test_corphish_roundtrip(ws: *TestWorkspace): i64
        local rc: i64 = _cor_roundtrip_case(ws, tex.TEX_FMT_BC1, 64, 64, 0, 0)
        if rc ~= 0 then
            return 900 + rc
        end
        rc = _cor_roundtrip_case(ws, tex.TEX_FMT_BC3, 64, 64, 0, 0)
        if rc ~= 0 then
            return 915 + rc
        end
        rc = _cor_roundtrip_case(ws, tex.TEX_FMT_BC7, 64, 64, 0, 0)
        if rc ~= 0 then
            return 930 + rc
        end
        rc = _cor_roundtrip_case(ws, tex.TEX_FMT_RGBA8, 32, 32, 0, 0)
        if rc ~= 0 then
            return 945 + rc
        end
        rc = _cor_roundtrip_case(ws, tex.TEX_FMT_RGBA16F, 16, 32, 0, 0)
        if rc ~= 0 then
            return 960 + rc
        end
        rc = _cor_roundtrip_case(ws, tex.TEX_FMT_BC7, 64, 64, 6, 255)
        if rc ~= 0 then
            return 975 + rc
        end
        rc = _cor_roundtrip_case(ws, tex.TEX_FMT_RGBA8, 32, 32, 6, 0)
        if rc ~= 0 then
            return 990 + rc
        end
        return 0
    end

    // Test 10: TEX_COMP_CORPHISH negative checks (scratch caps, nil scratch, corrupt payload, qlog > 17).
    export function test_corphish_negative(ws: *TestWorkspace): i64
        local q: tex.TexMipQuery
        q.pixel_format = tex.TEX_FMT_BC7
        q.dimension = tex.TEX_DIM_2D
        q.mip_level = 0
        q.width = 64
        q.height = 64
        q.depth_or_layers = 1
        local lay: tex.TexMipLayout
        if tex.mip_layout(&q, &lay) ~= tex.OK then
            return 850
        end
        local total: usize = lay.total_bytes as usize
        _fill_pattern(&ws.mip0_src[0], total, 0x3C)

        local opts: tex.TexEncodeOpts
        local tmp: *u8 = smem.zero(&opts as *u8, sizeof(tex.TexEncodeOpts))
        opts.pixel_format = tex.TEX_FMT_BC7
        opts.dimension = tex.TEX_DIM_2D
        opts.color_space = tex.TEX_CS_SRGB
        opts.mip_count = 1
        opts.tail_mip_count = 1
        opts.page_shift = 12
        opts.max_aniso = 8
        opts.width = 64
        opts.height = 64
        opts.depth_or_layers = 1

        local mips: [1]tex.TexMipInput
        tmp = smem.zero(&mips[0] as *u8, sizeof(tex.TexMipInput))
        mips[0].data = &ws.mip0_src[0]
        mips[0].len = total as u64
        mips[0].compression = tex.TEX_COMP_CORPHISH
        mips[0].corphish_tier = 0
        mips[0].corphish_facade = 0

        local out_len: usize = 0
        local req: tex.TexEncodeReq
        req.opts = &opts
        req.mips = &mips[0]
        req.dst = &ws.enc_buf[0]
        req.dst_cap = 32768
        req.b3_scratch = &ws.b3_scratch[0]
        req.comp_scratch = &ws.comp_scratch[0]
        req.comp_cap = 1200000
        req.out_bytes = &out_len

        // Invalid corphish_tier (> 6) -> ERR_INVAL
        mips[0].corphish_tier = 7
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 850
        end
        // Invalid corphish_facade (11, not 0..10 or 255) -> ERR_INVAL
        mips[0].corphish_tier = 0
        mips[0].corphish_facade = 11
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 851
        end
        // Undersized encode scratch -> ERR_INVAL (matches TEX_COMP_ZSTD)
        mips[0].corphish_facade = 0
        req.comp_cap = 1024
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 852
        end
        // Nil encode scratch -> ERR_INVAL
        req.comp_cap = 1200000
        req.comp_scratch = nil
        if tex.encode(&req) ~= tex.ERR_INVAL then
            return 853
        end
        req.comp_scratch = &ws.comp_scratch[0]
        if tex.encode(&req) ~= tex.OK then
            return 854
        end

        local hdr: tex.TexHeader
        if tex.open_header(&ws.enc_buf[0], out_len, &hdr) ~= tex.OK then
            return 855
        end
        local desc: tex.TexMipDesc
        if tex.get_mip_desc(&ws.enc_buf[0], out_len, &hdr, 0, &desc) ~= tex.OK then
            return 856
        end
        local dec_need: usize = tex.tex_corphish_dec_scratch(&ws.enc_buf[0], out_len, &desc)
        if dec_need ~= 98304 then
            return 857
        end

        local dreq: tex.TexDecodeMipReq
        dreq.buf = &ws.enc_buf[0]
        dreq.len = out_len
        dreq.desc = &desc
        dreq.dst = &ws.dec_buf[0]
        dreq.dst_cap = 4096
        dreq.scratch = &ws.dec_scratch[0]
        dreq.scratch_cap = dec_need - 1
        // Undersized decode scratch_cap in decode_mip_ex -> ERR_NOSPC
        if tex.decode_mip_ex(&dreq) ~= tex.ERR_NOSPC then
            return 858
        end
        dreq.scratch_cap = 0
        if tex.decode_mip_ex(&dreq) ~= tex.ERR_NOSPC then
            return 859
        end
        // Nil scratch in decode_mip_ex -> ERR_NOSPC (never overflows caller scratch)
        dreq.scratch = nil
        dreq.scratch_cap = dec_need
        if tex.decode_mip_ex(&dreq) ~= tex.ERR_NOSPC then
            return 860
        end
        // Nil scratch in legacy decode_mip -> ERR_INVAL
        if tex.decode_mip(&ws.enc_buf[0], out_len, &desc, &ws.dec_buf[0], 4096, nil) ~= tex.ERR_INVAL then
            return 861
        end
        dreq.scratch = &ws.dec_scratch[0]

        // Flipped compressed byte without CRC update -> ERR_CORRUPT (mip CRC)
        tmp = smem.copy(&ws.enc_buf2[0], &ws.enc_buf[0], out_len)
        local flip_off: u64 = desc.data_off + (desc.stored_bytes as u64) - 1
        local flip_p: *u8 = _ptr_mut_add(&ws.enc_buf2[0], flip_off)
        flip_p.* = flip_p.* ^ 1
        dreq.buf = &ws.enc_buf2[0]
        if tex.decode_mip_ex(&dreq) ~= tex.ERR_CORRUPT then
            return 862
        end

        // Recompute mip CRC after flip -> Corphish frame checksum rejection -> ERR_CORRUPT
        local bad_desc: tex.TexMipDesc
        tmp = smem.copy(&bad_desc as *u8, &desc as *const u8, sizeof(tex.TexMipDesc))
        bad_desc.mip_crc32c = crc32c.hash(_ptr_const_add(&ws.enc_buf2[0], desc.data_off), desc.stored_bytes as usize)
        local dreq2: tex.TexDecodeMipReq
        dreq2.buf = &ws.enc_buf2[0]
        dreq2.len = out_len
        dreq2.desc = &bad_desc
        dreq2.dst = &ws.dec_buf[0]
        dreq2.dst_cap = 4096
        dreq2.scratch = &ws.dec_scratch[0]
        dreq2.scratch_cap = dec_need
        if tex.decode_mip_ex(&dreq2) ~= tex.ERR_CORRUPT then
            return 863
        end

        // Mutate Corphish wire frame quantum_log (offset +6) to 18: helper reports 557056,
        // legacy decode_mip caps at 294912 -> ERR_NOSPC
        tmp = smem.copy(&ws.enc_buf2[0], &ws.enc_buf[0], out_len)
        local qlog_p: *u8 = _ptr_mut_add(&ws.enc_buf2[0], desc.data_off + 6)
        qlog_p.* = 18
        local qlog_desc: tex.TexMipDesc
        tmp = smem.copy(&qlog_desc as *u8, &desc as *const u8, sizeof(tex.TexMipDesc))
        qlog_desc.mip_crc32c = crc32c.hash(_ptr_const_add(&ws.enc_buf2[0], desc.data_off), desc.stored_bytes as usize)
        if tex.tex_corphish_dec_scratch(&ws.enc_buf2[0], out_len, &qlog_desc) ~= 557056 then
            return 864
        end
        if tex.decode_mip(&ws.enc_buf2[0], out_len, &qlog_desc, &ws.dec_buf[0], 4096, &ws.dec_scratch[0]) ~= tex.ERR_NOSPC then
            return 865
        end
        dreq2.buf = &ws.enc_buf2[0]
        dreq2.desc = &qlog_desc
        dreq2.scratch_cap = 294912
        if tex.decode_mip_ex(&dreq2) ~= tex.ERR_NOSPC then
            return 866
        end

        // decode_mip_ex with dst_cap too small -> ERR_NOSPC (baseline container restored)
        tmp = smem.copy(&ws.enc_buf2[0], &ws.enc_buf[0], out_len)
        dreq2.buf = &ws.enc_buf2[0]
        dreq2.desc = &desc
        dreq2.dst_cap = 63
        dreq2.scratch_cap = dec_need
        if tex.decode_mip_ex(&dreq2) ~= tex.ERR_NOSPC then
            return 867
        end
        return 0
    end

end
EOF

./hydro compile --reproducible "$TMP/test_core.hydro" -o "$TMP/test_core.asm"

cat > "$TMP/host_test.asm" <<EOF
org 0x400000
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/os/io.asm" as osio
import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/image/tex.hydro" as tex
import "std/image/tex_mip.hydro" as tex_mip
import "std/image/tex_codec.hydro" as tex_codec
import "$TMP/test_core.asm" as tc

ehdr:
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)

contract print_str
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_case
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract host_main
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

align 16
_start:
if_arch aarch64
	bl host_main
	mov x8, lsys.SYS_EXIT_GROUP
	svc 0
	brk 0
else
	and rsp, -16
	call host_main
	mov rdi, rax
	mov eax, lsys.SYS_EXIT_GROUP
	syscall
	ud2
end

align 16
print_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a1 := a0
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

align 16
run_case:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let s_name @ abi.s0, s_nlen @ abi.s1, s_rc @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_name := a0
			s_nlen := a1
			s_rc   := a2
			if s_rc == 0 then
				addr @a0, s_pass
				a1 = 6
				invoke print_str
				a0 := s_name
				a1 := s_nlen
				invoke print_str
				addr @a0, s_nl
				a1 = 1
				invoke print_str
				addr @t0, n_pass
				t1 = mem64[t0]
				t1 += 1
				mem64[t0] = t1
			else
				addr @t0, rc_buf
				t1 = 32
				mem8[t0] = t1
				t1 = 91
				mem8[t0 + 1] = t1
				t1 = 114
				mem8[t0 + 2] = t1
				t1 = 99
				mem8[t0 + 3] = t1
				t1 = 61
				mem8[t0 + 4] = t1
				a0 := s_rc
				a1 = 48
				while a0 >=u 100 do
					a0 -= 100
					a1 += 1
				end
				mem8[t0 + 5] = a1
				a1 = 48
				while a0 >=u 10 do
					a0 -= 10
					a1 += 1
				end
				mem8[t0 + 6] = a1
				a0 += 48
				mem8[t0 + 7] = a0
				t1 = 93
				mem8[t0 + 8] = t1

				addr @a0, s_fail
				a1 = 6
				invoke print_str
				a0 := s_name
				a1 := s_nlen
				invoke print_str
				addr @a0, rc_buf
				a1 = 9
				invoke print_str
				addr @a0, s_nl
				a1 = 1
				invoke print_str
				addr @t0, n_fail
				t1 = mem64[t0]
				t1 += 1
				mem64[t0] = t1
			end
		end
		ret
	end

align 16
host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			addr @t0, n_pass
			t1 = 0
			mem64[t0] = t1
			addr @t0, n_fail
			mem64[t0] = t1

			invoke tc.test_mip_layout
			a2 := r0
			addr @a0, tn_1
			movi @a1, tn_1_e - tn_1
			invoke run_case

			addr @a0, workspace
			invoke tc.test_bc7_srgb_roundtrip
			a2 := r0
			addr @a0, tn_2
			movi @a1, tn_2_e - tn_2
			invoke run_case

			addr @a0, workspace
			invoke tc.test_bc5_normal_roundtrip
			a2 := r0
			addr @a0, tn_3
			movi @a1, tn_3_e - tn_3
			invoke run_case

			addr @a0, workspace
			invoke tc.test_cubemap_roundtrip
			a2 := r0
			addr @a0, tn_4
			movi @a1, tn_4_e - tn_4
			invoke run_case

			addr @a0, workspace
			invoke tc.test_3d_and_unaligned
			a2 := r0
			addr @a0, tn_5
			movi @a1, tn_5_e - tn_5
			invoke run_case

			addr @a0, workspace
			invoke tc.test_adversarial_matrix
			a2 := r0
			addr @a0, tn_6
			movi @a1, tn_6_e - tn_6
			invoke run_case

			addr @a0, workspace
			invoke tc.test_semantic_mips
			a2 := r0
			addr @a0, tn_7
			movi @a1, tn_7_e - tn_7
			invoke run_case

			addr @a0, workspace
			invoke tc.test_gpu_codecs_and_tex1
			a2 := r0
			addr @a0, tn_8
			movi @a1, tn_8_e - tn_8
			invoke run_case

			addr @a0, workspace
			invoke tc.test_corphish_roundtrip
			a2 := r0
			addr @a0, tn_9
			movi @a1, tn_9_e - tn_9
			invoke run_case

			addr @a0, workspace
			invoke tc.test_corphish_negative
			a2 := r0
			addr @a0, tn_10
			movi @a1, tn_10_e - tn_10
			invoke run_case

			addr @t0, n_fail
			t1 = mem64[t0]
			if t1 == 0 then
				addr @a0, s_all_ok
				movi @a1, s_all_ok_e - s_all_ok
				invoke print_str
				r0 = 0
			else
				addr @a0, s_some_fail
				movi @a1, s_some_fail_e - s_some_fail
				invoke print_str
				r0 = 1
			end
		end
		ret
	end

emit osio.text
emit smem.text
emit_once crc32c.text
emit blake3.text
emit lz4.text
emit zstd.text
emit crph.text
emit tex.text
emit tex_mip.text
emit tex_codec.text
emit tc.text

align 16
emit_once crc32c.rodata
emit_once crph.rodata

s_pass:      byte "PASS: "
s_fail:      byte "FAIL: "
s_nl:        byte 10
s_all_ok:    byte "ALL TEX1 TESTS PASSED (10/10)\n"
s_all_ok_e:
s_some_fail: byte "TEX1 TEST SUITE FAILED\n"
s_some_fail_e:

tn_1: byte "1. mip_layout matrix (BC1..BC7, ASTC, RGBA8/16F/SNORM, 2D/Array/Cube/3D, overflow)"
tn_1_e:
tn_2: byte "2. BC7 sRGB 2D 3-mip round-trip (NONE + LZ4 + ZSTD) + Page-0 + determinism"
tn_2_e:
tn_3: byte "3. BC5 linear normal map (NORMAL_DERIVE_Z, default page_shift=14)"
tn_3_e:
tn_4: byte "4. CUBEMAP 6-face round-trip (BC1 sRGB, LZ4 + NONE)"
tn_4_e:
tn_5: byte "5. 3D volume (depth >> m) round-trip + unaligned +3 byte parse"
tn_5_e:
tn_6: byte "6. Negative adversarial matrix (color-space, cube, wrap, NaN/Inf, order, align, flags, CRC/BLAKE3, bounds)"
tn_6_e:
tn_7: byte "7. Semantic mip generation (sRGB EOTF/OETF, premul alpha, normal renorm/Z-derive, NPOT, alpha coverage)"
tn_7_e:
tn_8: byte "8. Native GPU block codecs (BC1/BC3/BC4/BC5/BC7/ASTC_4X4) + NPOT PSNR + Void-Extent + punch-through + TEX1"
tn_8_e:
tn_9: byte "9. TEX_COMP_CORPHISH round-trip (BC1/BC3/BC7/RGBA8/RGBA16F auto facade + TIER_ENDEAVOR FACADE_AUTO)"
tn_9_e:
tn_10: byte "10. TEX_COMP_CORPHISH negatives (scratch caps, nil scratch, corrupt payload, invalid tier/facade, qlog > 17)"
tn_10_e:

text_end:
align 0x1000
file_end:

region bss, address=file_end
bss_start:
	workspace: reserve u8[tc.TestWorkspace.SIZE], align=16
	rc_buf:    reserve u8[16], align=8
	n_pass:    reserve u64, align=8
	n_fail:    reserve u64, align=8
bss_end:
end
EOF

for target in sysv_x64 aapcs64; do
    ./sapphire build --target "$target" "$TMP/host_test.asm" -o "$TMP/tex_test_${target}"
    chmod +x "$TMP/tex_test_${target}"
    echo "--- Running $target ---"
    if [ "$target" = "sysv_x64" ]; then
        run_x64 "$TMP/tex_test_${target}"
    else
        run_a64 "$TMP/tex_test_${target}"
    fi
done

echo "ALL TEX1 STDLIB VERIFICATION PASSED!"
