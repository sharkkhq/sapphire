// std/gfx/image.asm — Layer 1: Freestanding Image Codec & Procedural Texture Library (AArch64)
// Dependencies: none (zero OS, zero heap allocation, 0 bytes emitted on import, preserves x18).
// All routines machine-verified by `kyogre advise --contracts`.
//
// Supported formats (all decode/generate into caller-owned tightly-packed RGBA8 buffers):
//   - QOI (Quite OK Image, https://qoiformat.org): exact lossless RGB/RGBA encoder & decoder
//   - TGA (Truevision Targa): 24-bit BGR & 32-bit BGRA, uncompressed (type 2) & RLE (type 10),
//     handling both bottom-up (default) and top-down (descriptor bit 5) origins
//   - Procedural RGBA8 texture generators: checkerboard (`img_gen_checker`) & brushed metal/tile (`img_gen_marble_tile`)

// ============================================================================
// Layer 0: Portable Image Constants & Structs (dual-arch aarch64/x86)
// ============================================================================

IMG_QOI_MAGIC_BE  = 0x716f6966      // "qoif" big-endian
IMG_MAX_DIM       = 16384           // max width or height (prevents u32 overflow)

// 16-byte image metadata header returned by decoders
struct ImageInfo
    width:    u32                   // +0  pixels (1..IMG_MAX_DIM)
    height:   u32                   // +4  pixels (1..IMG_MAX_DIM)
    channels: u32                   // +8  source channels (3=RGB, 4=RGBA); output is ALWAYS RGBA8!
    colorsp:  u32                   // +12 colorspace (0=sRGB+linear alpha, 1=all linear)
end
assert ImageInfo.SIZE == 16

if_arch aarch64

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract img_decode_qoi
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 352
    stack_net 0
end

contract img_encode_qoi
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 352
    stack_net 0
end

contract img_decode_tga
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 112
    stack_net 0
end

contract img_gen_checker
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 0
    stack_net 0
end

contract img_gen_pbr_tile
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Region `text` — Pure-Scalar Freestanding Image Codecs (Zero SIMD Required)
// ============================================================================

region text, align=16

// ---- 1. QOI Lossless Decoder ----
// img_decode_qoi(x0=src*, x1=src_len, x2=dst_rgba*, x3=dst_cap, x4=ImageInfo* out) -> x0=1 ok / 0 fail
// Strictly enforces QOI spec: "qoif" magic, channels in {3,4}, colorspace in {0,1},
// checked QOI_OP_RGB(0xfe)/QOI_OP_RGBA(0xff) before QOI_OP_RUN, 8-byte 0x00..0x01 end marker.
align 4
img_decode_qoi:
    frame save x30, x19..x28, locals(index: u32[64]) align 16
        cbz x0, .fail
        cbz x2, .fail
        cbz x4, .fail
        // Minimum valid QOI = 14-byte header + 8-byte end marker = 22 bytes
        cmp x1, 22
        b.lo .fail

        // Magic "qoif"
        ldrb w5, [x0, 0]
        cmp w5, 'q'
        b.ne .fail
        ldrb w5, [x0, 1]
        cmp w5, 'o'
        b.ne .fail
        ldrb w5, [x0, 2]
        cmp w5, 'i'
        b.ne .fail
        ldrb w5, [x0, 3]
        cmp w5, 'f'
        b.ne .fail

        // Big-endian width [4..7] and height [8..11]
        ldrb w5, [x0, 4]
        ldrb w6, [x0, 5]
        ldrb w7, [x0, 6]
        ldrb w9, [x0, 7]
        lsl w19, w5, 24
        orr w19, w19, w6, lsl 16
        orr w19, w19, w7, lsl 8
        orr w19, w19, w9                // w19 = width

        ldrb w5, [x0, 8]
        ldrb w6, [x0, 9]
        ldrb w7, [x0, 10]
        ldrb w9, [x0, 11]
        lsl w20, w5, 24
        orr w20, w20, w6, lsl 16
        orr w20, w20, w7, lsl 8
        orr w20, w20, w9                // w20 = height

        cbz w19, .fail
        cbz w20, .fail
        cmp w19, IMG_MAX_DIM
        b.hi .fail
        cmp w20, IMG_MAX_DIM
        b.hi .fail

        ldrb w5, [x0, 12]               // channels (3 or 4)
        cmp w5, 3
        b.eq .ch_ok
        cmp w5, 4
        b.ne .fail
    .ch_ok:
        ldrb w6, [x0, 13]               // colorspace (0 or 1)
        cmp w6, 1
        b.hi .fail

        // Total output bytes = width * height * 4 (fits in u64 cleanly since dim <= 16384)
        mul x21, x19, x20               // total_pixels
        lsl x7, x21, 2
        cmp x7, x3
        b.hi .fail

        // Verify 8-byte QOI end marker at [src_len-8 .. src_len-1]: 0,0,0,0,0,0,0,1
        sub x22, x1, 8                  // data_end_off (limit for pixel stream)
        add x7, x0, x22
        mov x9, 0
    .chk_end:
        ldrb w10, [x7, x9]
        cmp x9, 7
        b.eq .chk_e7
        cbnz w10, .fail
        add x9, x9, 1
        b .chk_end
    .chk_e7:
        cmp w10, 1
        b.ne .fail

        // Store ImageInfo metadata
        str w19, [x4, ImageInfo.width]
        str w20, [x4, ImageInfo.height]
        str w5,  [x4, ImageInfo.channels]
        str w6,  [x4, ImageInfo.colorsp]

        // Zero index[0..63] (all-zero (0,0,0,0) per QOI spec)
        add x23, sp, frame.index
        mov x9, 0
    .z_idx:
        str xzr, [x23, x9]
        add x9, x9, 8
        cmp x9, 256
        b.lo .z_idx

        // Decode loop:
        //   x24 = src_cur (src + 14), x25 = src_data_end (src + src_len - 8)
        //   x26 = dst_cur, x27 = pixels_left
        //   w28 = cur_rgba (packed little-endian: bits[7:0]=r, [15:8]=g, [23:16]=b, [31:24]=a)
        add x24, x0, 14
        add x25, x0, x22
        mov x26, x2
        mov x27, x21
        movi w28, 0xff000000            // initial px = (0, 0, 0, 255)
        mov w19, 0                      // run = 0

    .px_lp:
        cbz x27, .px_done
        cbz w19, .read_tag
        sub w19, w19, 1
        b .emit_px

    .read_tag:
        cmp x24, x25
        b.hs .fail                      // truncated stream before all pixels decoded!
        ldrb w5, [x24], 1

        // Check 8-bit tags FIRST (0xfe = RGB, 0xff = RGBA) before 2-bit QOI_OP_RUN!
        cmp w5, 0xfe
        b.eq .op_rgb
        cmp w5, 0xff
        b.eq .op_rgba

        and w6, w5, 0xc0
        cbz w6, .op_index               // 00xxxxxx: QOI_OP_INDEX
        cmp w6, 0x40
        b.eq .op_diff                   // 01xxxxxx: QOI_OP_DIFF
        cmp w6, 0x80
        b.eq .op_luma                   // 10xxxxxx: QOI_OP_LUMA
        // 11xxxxxx (0..61 -> run 1..62): QOI_OP_RUN (still updates index[hash(px)] per QOI 1.0 spec)
        and w19, w5, 0x3f               // remaining repeats after emitting this pixel
        b .upd_idx

    .op_rgb:
        sub x6, x25, x24
        cmp x6, 3
        b.lo .fail
        ldrb w7, [x24], 1               // r
        ldrb w9, [x24], 1               // g
        ldrb w10, [x24], 1              // b
        and w11, w28, 0xff000000        // preserve alpha
        orr w28, w11, w7
        orr w28, w28, w9, lsl 8
        orr w28, w28, w10, lsl 16
        b .upd_idx

    .op_rgba:
        sub x6, x25, x24
        cmp x6, 4
        b.lo .fail
        ldrb w7, [x24], 1               // r
        ldrb w9, [x24], 1               // g
        ldrb w10, [x24], 1              // b
        ldrb w11, [x24], 1              // a
        orr w28, w7, w9, lsl 8
        orr w28, w28, w10, lsl 16
        orr w28, w28, w11, lsl 24
        b .upd_idx

    .op_index:
        and w6, w5, 0x3f
        ldr w28, [x23, x6, lsl 2]
        b .upd_idx

    .op_diff:
        // dr = ((b1 >> 4) & 3) - 2, dg = ((b1 >> 2) & 3) - 2, db = (b1 & 3) - 2
        and w7, w28, 0xff               // r
        ubfx w9, w28, 8, 8              // g
        ubfx w10, w28, 16, 8            // b
        and w11, w28, 0xff000000        // a
        ubfx w12, w5, 4, 2
        sub w12, w12, 2
        add w7, w7, w12
        and w7, w7, 0xff
        ubfx w12, w5, 2, 2
        sub w12, w12, 2
        add w9, w9, w12
        and w9, w9, 0xff
        and w12, w5, 3
        sub w12, w12, 2
        add w10, w10, w12
        and w10, w10, 0xff
        orr w28, w11, w7
        orr w28, w28, w9, lsl 8
        orr w28, w28, w10, lsl 16
        b .upd_idx

    .op_luma:
        cmp x24, x25
        b.hs .fail
        ldrb w6, [x24], 1               // b2
        and w7, w28, 0xff               // r
        ubfx w9, w28, 8, 8              // g
        ubfx w10, w28, 16, 8            // b
        and w11, w28, 0xff000000        // a
        and w12, w5, 0x3f
        sub w12, w12, 32                // dg = (b1 & 0x3f) - 32
        lsr w13, w6, 4
        sub w13, w13, 8
        add w13, w13, w12               // dr = dg + ((b2 >> 4) - 8)
        and w14, w6, 0xf
        sub w14, w14, 8
        add w14, w14, w12               // db = dg + ((b2 & 0xf) - 8)
        add w7, w7, w13
        and w7, w7, 0xff
        add w9, w9, w12
        and w9, w9, 0xff
        add w10, w10, w14
        and w10, w10, 0xff
        orr w28, w11, w7
        orr w28, w28, w9, lsl 8
        orr w28, w28, w10, lsl 16

    .upd_idx:
        // hash = (r*3 + g*5 + b*7 + a*11) & 63
        and w7, w28, 0xff
        ubfx w9, w28, 8, 8
        ubfx w10, w28, 16, 8
        lsr w11, w28, 24
        add w12, w7, w7, lsl 1          // r*3
        add w13, w9, w9, lsl 2          // g*5
        add w12, w12, w13
        lsl w13, w10, 3
        sub w13, w13, w10               // b*7
        add w12, w12, w13
        add w13, w11, w11, lsl 1        // a*3
        add w13, w13, w11, lsl 3        // a*11
        add w12, w12, w13
        and w12, w12, 63
        str w28, [x23, x12, lsl 2]

    .emit_px:
        // Store 4 RGBA bytes alignment-safely
        strb w28, [x26, 0]
        lsr w6, w28, 8
        strb w6,  [x26, 1]
        lsr w6, w28, 16
        strb w6,  [x26, 2]
        lsr w6, w28, 24
        strb w6,  [x26, 3]
        add x26, x26, 4
        sub x27, x27, 1
        b .px_lp

    .px_done:
        cbnz w19, .fail                 // run overflow past image end!
        cmp x24, x25
        b.ne .fail                      // trailing unconsumed bytes before end marker!
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// ---- 2. QOI Lossless Encoder ----
// img_encode_qoi(x0=src_rgba*, x1=width, x2=height, x3=dst*, x4=dst_cap) -> x0=bytes_written (0 on fail)
// Exact QOI encoder: emits 14B header + RUN / INDEX / DIFF / LUMA / RGB / RGBA chunks + 8B end marker.
align 4
img_encode_qoi:
    frame save x30, x19..x28, locals(index: u32[64]) align 16
        cbz x0, .fail
        cbz x3, .fail
        cbz x1, .fail
        cbz x2, .fail
        cmp x1, IMG_MAX_DIM
        b.hi .fail
        cmp x2, IMG_MAX_DIM
        b.hi .fail
        cmp x4, 22
        b.lo .fail

        mov x19, x0                     // src_cur
        mul x20, x1, x2                 // total_pixels
        mov x21, x3                     // dst_base
        mov x22, x4                     // dst_cap

        // Write 14-byte QOI header ("qoif", be32(w), be32(h), channels=4, colorspace=0)
        mov w5, 'q'
        strb w5, [x21, 0]
        mov w5, 'o'
        strb w5, [x21, 1]
        mov w5, 'i'
        strb w5, [x21, 2]
        mov w5, 'f'
        strb w5, [x21, 3]
        lsr w5, w1, 24
        strb w5, [x21, 4]
        lsr w5, w1, 16
        strb w5, [x21, 5]
        lsr w5, w1, 8
        strb w5, [x21, 6]
        strb w1, [x21, 7]
        lsr w5, w2, 24
        strb w5, [x21, 8]
        lsr w5, w2, 16
        strb w5, [x21, 9]
        lsr w5, w2, 8
        strb w5, [x21, 10]
        strb w2, [x21, 11]
        mov w5, 4
        strb w5, [x21, 12]
        strb wzr, [x21, 13]

        add x23, sp, frame.index
        mov x5, 0
    .ez_idx:
        str xzr, [x23, x5]
        add x5, x5, 8
        cmp x5, 256
        b.lo .ez_idx

        mov x24, 14                     // out_len
        movi w25, 0xff000000            // prev_px = (0,0,0,255)
        mov w26, 0                      // run = 0
        mov x27, 0                      // px_idx = 0

    .enc_lp:
        cmp x27, x20
        b.hs .enc_end
        // Read current pixel RGBA (alignment-safe)
        ldrb w5, [x19, 0]
        ldrb w6, [x19, 1]
        ldrb w7, [x19, 2]
        ldrb w9, [x19, 3]
        add x19, x19, 4
        orr w28, w5, w6, lsl 8
        orr w28, w28, w7, lsl 16
        orr w28, w28, w9, lsl 24

        cmp w28, w25
        b.ne .not_run
        add w26, w26, 1
        add x10, x27, 1
        cmp w26, 62
        b.eq .flush_run
        cmp x10, x20
        b.ne .enc_nx
    .flush_run:
        cmp x24, x22
        b.hs .fail
        sub w11, w26, 1
        orr w11, w11, 0xc0
        strb w11, [x21, x24]
        add x24, x24, 1
        mov w26, 0
        b .enc_nx

    .not_run:
        cbz w26, .chk_hash
        cmp x24, x22
        b.hs .fail
        sub w11, w26, 1
        orr w11, w11, 0xc0
        strb w11, [x21, x24]
        add x24, x24, 1
        mov w26, 0

    .chk_hash:
        // hash = (r*3 + g*5 + b*7 + a*11) & 63
        add w10, w5, w5, lsl 1
        add w11, w6, w6, lsl 2
        add w10, w10, w11
        lsl w11, w7, 3
        sub w11, w11, w7
        add w10, w10, w11
        add w11, w9, w9, lsl 1
        add w11, w11, w9, lsl 3
        add w10, w10, w11
        and w10, w10, 63
        ldr w11, [x23, x10, lsl 2]
        cmp w11, w28
        b.ne .miss_idx
        // QOI_OP_INDEX
        cmp x24, x22
        b.hs .fail
        strb w10, [x21, x24]
        add x24, x24, 1
        b .enc_upd

    .miss_idx:
        str w28, [x23, x10, lsl 2]
        // Same alpha?
        lsr w11, w25, 24
        cmp w9, w11
        b.ne .emit_rgba
        // Signed 8-bit wrapping diffs: vr, vg, vb in [-128..127]
        and w12, w25, 0xff
        sub w12, w5, w12
        sxtb w12, w12                   // vr
        ubfx w13, w25, 8, 8
        sub w13, w6, w13
        sxtb w13, w13                   // vg
        ubfx w14, w25, 16, 8
        sub w14, w7, w14
        sxtb w14, w14                   // vb

        // Check QOI_OP_DIFF: vr, vg, vb in [-2..1]
        add w10, w12, 2
        cmp w10, 3
        b.hi .try_luma
        add w11, w13, 2
        cmp w11, 3
        b.hi .try_luma
        add w15, w14, 2
        cmp w15, 3
        b.hi .try_luma
        cmp x24, x22
        b.hs .fail
        mov w5, 0x40
        orr w5, w5, w10, lsl 4
        orr w5, w5, w11, lsl 2
        orr w5, w5, w15
        strb w5, [x21, x24]
        add x24, x24, 1
        b .enc_upd

    .try_luma:
        // QOI_OP_LUMA: vg in [-32..31], (vr-vg) in [-8..7], (vb-vg) in [-8..7]
        add w11, w13, 32
        cmp w11, 63
        b.hi .emit_rgb
        sub w10, w12, w13
        add w10, w10, 8
        cmp w10, 15
        b.hi .emit_rgb
        sub w15, w14, w13
        add w15, w15, 8
        cmp w15, 15
        b.hi .emit_rgb
        sub x12, x22, x24
        cmp x12, 2
        b.lo .fail
        orr w11, w11, 0x80
        strb w11, [x21, x24]
        add x24, x24, 1
        orr w10, w15, w10, lsl 4
        strb w10, [x21, x24]
        add x24, x24, 1
        b .enc_upd

    .emit_rgb:
        sub x12, x22, x24
        cmp x12, 4
        b.lo .fail
        mov w10, 0xfe
        strb w10, [x21, x24]
        add x24, x24, 1
        strb w5,  [x21, x24]
        add x24, x24, 1
        strb w6,  [x21, x24]
        add x24, x24, 1
        strb w7,  [x21, x24]
        add x24, x24, 1
        b .enc_upd

    .emit_rgba:
        sub x12, x22, x24
        cmp x12, 5
        b.lo .fail
        mov w10, 0xff
        strb w10, [x21, x24]
        add x24, x24, 1
        strb w5,  [x21, x24]
        add x24, x24, 1
        strb w6,  [x21, x24]
        add x24, x24, 1
        strb w7,  [x21, x24]
        add x24, x24, 1
        strb w9,  [x21, x24]
        add x24, x24, 1

    .enc_upd:
        mov w25, w28
    .enc_nx:
        add x27, x27, 1
        b .enc_lp

    .enc_end:
        // Write 8-byte QOI end marker: 0,0,0,0,0,0,0,1
        sub x12, x22, x24
        cmp x12, 8
        b.lo .fail
        mov x5, 0
    .ew_lp:
        mov w6, 0
        cmp x5, 7
        cset w6, eq
        strb w6, [x21, x24]
        add x24, x24, 1
        add x5, x5, 1
        cmp x5, 8
        b.lo .ew_lp
        mov x0, x24
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// ---- 3. TGA True-Color Decoder (24/32-bit, Uncompressed Type 2 & RLE Type 10) ----
// img_decode_tga(x0=src*, x1=src_len, x2=dst_rgba*, x3=dst_cap, x4=ImageInfo* out) -> x0=1 ok / 0 fail
// Converts BGR/BGRA -> RGBA8 and handles both bottom-up (default) and top-down (desc & 0x20) rows.
align 4
img_decode_tga:
    frame save x30, x19..x28 align 16
        cbz x0, .fail
        cbz x2, .fail
        cbz x4, .fail
        cmp x1, 18
        b.lo .fail

        ldrb w5, [x0, 0]                // id_len
        ldrb w6, [x0, 1]                // cmap_type (must be 0)
        cbnz w6, .fail
        ldrb w19, [x0, 2]               // image_type: 2 (uncompressed) or 10 (RLE)
        cmp w19, 2
        b.eq .type_ok
        cmp w19, 10
        b.ne .fail
    .type_ok:
        // Little-endian width [12..13], height [14..15]
        ldrb w6, [x0, 12]
        ldrb w7, [x0, 13]
        orr w20, w6, w7, lsl 8          // width
        ldrb w6, [x0, 14]
        ldrb w7, [x0, 15]
        orr w21, w6, w7, lsl 8          // height
        cbz w20, .fail
        cbz w21, .fail
        cmp w20, IMG_MAX_DIM
        b.hi .fail
        cmp w21, IMG_MAX_DIM
        b.hi .fail

        ldrb w22, [x0, 16]              // bpp (24 or 32)
        cmp w22, 24
        b.eq .bpp_ok
        cmp w22, 32
        b.ne .fail
    .bpp_ok:
        lsr w22, w22, 3                 // bytes_per_pixel (3 or 4)
        ldrb w23, [x0, 17]              // descriptor (bit 5=top-down, bit 4=RTL, bits 7:6=interleave)
        mov w6, 0xd0
        tst w23, w6
        b.ne .fail                      // right-to-left & interleaved variants unsupported
        ubfx w23, w23, 5, 1             // top_down = (desc >> 5) & 1

        // Skip 18-byte header + id_len
        add x6, x5, 18
        cmp x6, x1
        b.hi .fail
        add x24, x0, x6                 // src_cur
        add x25, x0, x1                 // src_end

        // Check output capacity = width * height * 4
        mul x26, x20, x21               // total_pixels
        lsl x7, x26, 2
        cmp x7, x3
        b.hi .fail

        // Populate ImageInfo
        str w20, [x4, ImageInfo.width]
        str w21, [x4, ImageInfo.height]
        str w22, [x4, ImageInfo.channels]
        str wzr, [x4, ImageInfo.colorsp]

        // Decode linear pixel index x27 in [0..total_pixels), mapping row for bottom-up vs top-down
        mov x27, 0                      // px_idx
        mov x28, x2                     // dst_base

        cmp w19, 10
        b.eq .tga_rle

        // Uncompressed type 2: verify exact source bytes available
        mul x6, x26, x22
        sub x7, x25, x24
        cmp x7, x6
        b.lo .fail
    .raw_lp:
        cmp x27, x26
        b.hs .ok
        ldrb w9,  [x24], 1              // B
        ldrb w10, [x24], 1              // G
        ldrb w11, [x24], 1              // R
        mov w12, 255
        cmp w22, 4
        b.ne .raw_st
        ldrb w12, [x24], 1              // A
    .raw_st:
        udiv x6, x27, x20               // y_src
        msub x7, x6, x20, x27           // x
        cbnz w23, .raw_yok
        sub x6, x21, x6
        sub x6, x6, 1                   // flip bottom-up -> top-down
    .raw_yok:
        madd x6, x6, x20, x7
        add x6, x28, x6, lsl 2
        strb w11, [x6, 0]               // R
        strb w10, [x6, 1]               // G
        strb w9,  [x6, 2]               // B
        strb w12, [x6, 3]               // A
        add x27, x27, 1
        b .raw_lp

    .tga_rle:
        cmp x27, x26
        b.hs .ok
        cmp x24, x25
        b.hs .fail
        ldrb w5, [x24], 1               // packet header
        and w13, w5, 0x7f
        add w13, w13, 1                 // count = (hdr & 0x7f) + 1
        add x6, x27, x13
        cmp x6, x26
        b.hi .fail                      // packet exceeds pixel count!
        tst w5, 0x80
        b.eq .rle_raw
        // RLE run packet: 1 pixel repeated count times
        sub x6, x25, x24
        cmp x6, x22
        b.lo .fail
        ldrb w9,  [x24], 1              // B
        ldrb w10, [x24], 1              // G
        ldrb w11, [x24], 1              // R
        mov w12, 255
        cmp w22, 4
        b.ne .rle_rlp
        ldrb w12, [x24], 1              // A
    .rle_rlp:
        udiv x6, x27, x20
        msub x7, x6, x20, x27
        cbnz w23, .rr_yok
        sub x6, x21, x6
        sub x6, x6, 1
    .rr_yok:
        madd x6, x6, x20, x7
        add x6, x28, x6, lsl 2
        strb w11, [x6, 0]
        strb w10, [x6, 1]
        strb w9,  [x6, 2]
        strb w12, [x6, 3]
        add x27, x27, 1
        subs w13, w13, 1
        b.ne .rle_rlp
        b .tga_rle
    .rle_raw:
        mul x6, x13, x22
        sub x7, x25, x24
        cmp x7, x6
        b.lo .fail
    .rle_nlp:
        ldrb w9,  [x24], 1
        ldrb w10, [x24], 1
        ldrb w11, [x24], 1
        mov w12, 255
        cmp w22, 4
        b.ne .rn_st
        ldrb w12, [x24], 1
    .rn_st:
        udiv x6, x27, x20
        msub x7, x6, x20, x27
        cbnz w23, .rn_yok
        sub x6, x21, x6
        sub x6, x6, 1
    .rn_yok:
        madd x6, x6, x20, x7
        add x6, x28, x6, lsl 2
        strb w11, [x6, 0]
        strb w10, [x6, 1]
        strb w9,  [x6, 2]
        strb w12, [x6, 3]
        add x27, x27, 1
        subs w13, w13, 1
        b.ne .rle_nlp
        b .tga_rle

    .ok:
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// ---- 4. Procedural RGBA8 Texture Generators ----

// img_gen_checker(x0=dst_rgba*, x1=width, x2=height, x3=tile_shift, x4=rgba_a, x5=rgba_b) -> x0=1 ok / 0 fail
align 4
img_gen_checker:
    cbz x0, .fail
    cbz x1, .fail
    cbz x2, .fail
    cmp x1, IMG_MAX_DIM
    b.hi .fail
    cmp x2, IMG_MAX_DIM
    b.hi .fail
    and x3, x3, 15
    mov x6, 0                           // y
.ylp:
    cmp x6, x2
    b.hs .ok
    lsr x9, x6, x3
    mov x7, 0                           // x
.xlp:
    cmp x7, x1
    b.hs .ynx
    lsr x10, x7, x3
    eor x11, x9, x10
    tst x11, 1
    csel w12, w5, w4, ne
    str w12, [x0], 4
    add x7, x7, 1
    b .xlp
.ynx:
    add x6, x6, 1
    b .ylp
.ok:
    mov x0, 1
    ret
.fail:
    mov x0, 0
    ret

// img_gen_pbr_tile(x0=dst_rgba*, x1=width, x2=height) -> x0=1 ok / 0 fail
// Generates a high-contrast architectural gold-veined emerald & slate tile texture (RGBA8)
// with crisp borders + diagonal sheen so hardware TPL1 UV interpolation & filtering are unmistakable.
align 4
img_gen_pbr_tile:
    cbz x0, .fail
    cbz x1, .fail
    cbz x2, .fail
    cmp x1, IMG_MAX_DIM
    b.hi .fail
    cmp x2, IMG_MAX_DIM
    b.hi .fail
    mov x3, 0                           // y
.ylp:
    cmp x3, x2
    b.hs .ok
    mov x4, 0                           // x
.xlp:
    cmp x4, x1
    b.hs .ynx
    // Tile cell coordinates mod 16
    and x5, x4, 15
    and x6, x3, 15
    // Grout border when x%16==0 or y%16==0 -> warm gold trim (235, 185, 65, 255)
    cbz x5, .gold
    cbz x6, .gold
    // Alternate checker cells: deep teal-emerald vs brushed ivory-blue
    lsr x7, x4, 4
    lsr x9, x3, 4
    eor x10, x7, x9
    // Diagonal highlight wave: ((x + y) & 15) * 4
    add x11, x4, x3
    and x11, x11, 15
    lsl x11, x11, 2
    tst x10, 1
    b.ne .cell_b
    // Cell A: rich emerald-teal (R=30+w, G=165+w, B=130+w, A=255)
    add w12, w11, 30
    add w13, w11, 165
    add w14, w11, 130
    b .pack
.cell_b:
    // Cell B: warm copper-amber (R=185+w, G=115+w, B=45+w, A=255)
    add w12, w11, 185
    add w13, w11, 115
    add w14, w11, 45
    b .pack
.gold:
    mov w12, 235
    mov w13, 185
    mov w14, 65
.pack:
    mov w15, 255
    orr w12, w12, w13, lsl 8
    orr w12, w12, w14, lsl 16
    orr w12, w12, w15, lsl 24
    str w12, [x0], 4
    add x4, x4, 1
    b .xlp
.ynx:
    add x3, x3, 1
    b .ylp
.ok:
    mov x0, 1
    ret
.fail:
    mov x0, 0
    ret

end
end
