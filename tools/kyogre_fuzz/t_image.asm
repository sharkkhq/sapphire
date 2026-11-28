// tools/kyogre_fuzz/t_image.asm
// Fuzz target "image" — tests std/gfx/image.asm (QOI lossless round-trip across all opcodes
// RUN/INDEX/DIFF/LUMA/RGB/RGBA, adversarial QOI decoder mutations, TGA 24/32-bit uncompressed & RLE
// round-trip & adversarial mutations) against PROT_NONE guard pages and AArch64 ABI canaries.

import "std/mem.asm" as mem
import "std/gfx/image.asm" as img
import "core.asm" as fc

region text, align=16

img_err_enc:  byte "image: img_encode_qoi failed on valid random RGBA8 buffer", 0
img_err_dec:  byte "image: img_decode_qoi failed on freshly encoded QOI stream", 0
img_err_eq:   byte "image: QOI encode -> decode round-trip pixel mismatch", 0
img_err_dim:  byte "image: QOI decoded ImageInfo dimensions mismatch", 0
img_err_tga:  byte "image: valid synthesized TGA 24/32 RLE/raw failed img_decode_tga", 0
img_err_tpx:  byte "image: valid TGA decoded pixel mismatch", 0
img_err_cap:  byte "image: decoder reported w*h*4 exceeding dst_cap", 0

// fuzz_image_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_image_one:
    frame save x30, x19..x28, locals(info: img.ImageInfo) align 16
        mov x19, x0                     // FuzzCtx*
        mov x20, x1                     // op_idx
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // ---- 1. QOI lossless round-trip on random (w in 1..40, h in 1..40) ----
        mov x0, x19
        mov x1, 1
        mov x2, 40
        bl fc.fuzz_prng_range
        mov w22, w0                     // w
        mov x0, x19
        mov x1, 1
        mov x2, 40
        bl fc.fuzz_prng_range
        mov w23, w0                     // h
        mul w24, w22, w23               // npix
        lsl x25, x24, 2                 // rgba_bytes = npix * 4 (<= 6400)

        // Place raw RGBA8 tightly against PROT_NONE guard page in in0
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x25
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x26, x0                     // src_rgba*

        // Fill RGBA8 using 4 patterns chosen by PRNG (runs, palette repeats, small deltas, full random)
        mov x0, x19
        mov x1, 0
        mov x2, 3
        bl fc.fuzz_prng_range
        mov x27, x0                     // mode
        mov x28, 0                      // i
        movi w14, 0xff2266aa            // prev pixel
    .fill_lp:
        cmp x28, x24
        b.hs .fill_done
        mov x0, x19
        bl fc.fuzz_prng_u64
        cbnz x27, .m_not0
        // Mode 0: long runs + occasional small deltas (stresses QOI_OP_RUN, QOI_OP_DIFF, QOI_OP_LUMA)
        tst x0, 3
        b.eq .m0_chg
        b .m_store
    .m0_chg:
        and w1, w0, 3
        sub w1, w1, 1
        add w14, w14, w1
        b .m_store
    .m_not0:
        cmp x27, 1
        b.ne .m_not1
        // Mode 1: small 6-color palette (stresses QOI_OP_INDEX)
        and w1, w0, 7
        movi w2, 0x20351907
        mul w14, w1, w2
        orr w14, w14, 0xff000000
        b .m_store
    .m_not1:
        // Mode 2/3: full 32-bit random (stresses QOI_OP_RGB, QOI_OP_RGBA)
        mov w14, w0
        cmp x27, 2
        b.ne .m_store
        orr w14, w14, 0xff000000        // opaque alpha -> stresses QOI_OP_RGB
    .m_store:
        str w14, [x26, x28, lsl 2]
        add x28, x28, 1
        b .fill_lp
    .fill_done:

        // Worst-case QOI size = 14 + npix*5 + 8
        add x1, x24, x24, lsl 2
        add x27, x1, 22                 // qoi_cap (<= 8022)
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, x27
        mov x2, 1
        bl fc.fuzz_guard_place_aligned
        mov x28, x0                     // qoi_dst*

        str x26, [x21, fc.AbiFrame.in_x0]
        str x22, [x21, fc.AbiFrame.in_x1]
        str x23, [x21, fc.AbiFrame.in_x2]
        str x28, [x21, fc.AbiFrame.in_x3]
        str x27, [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, img.img_encode_qoi
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x27, [x21, fc.AbiFrame.out_x0]  // qoi_len
        cbz x27, .bad_enc

        // Move exact qoi_len bytes tightly against guard page in aux, decode into guarded out1
        add x0, x19, fc.FuzzCtx.aux_base
        mov x1, x28
        mov x2, x27
        bl fc.fuzz_guard_place_bytes
        mov x28, x0                     // guarded qoi_src*

        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, x25
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x14, x0                     // dec_rgba* (save in stack/frame via in_x2)

        str x28, [x21, fc.AbiFrame.in_x0]
        str x27, [x21, fc.AbiFrame.in_x1]
        str x14, [x21, fc.AbiFrame.in_x2]
        str x25, [x21, fc.AbiFrame.in_x3]
        add x1, sp, frame.info
        str x1,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, img.img_decode_qoi
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_dec

        ldr w0, [sp, frame.info + img.ImageInfo.width]
        ldr w1, [sp, frame.info + img.ImageInfo.height]
        cmp w0, w22
        b.ne .bad_dim
        cmp w1, w23
        b.ne .bad_dim

        mov x0, x26
        ldr x1, [x21, fc.AbiFrame.in_x2]
        mov x2, x25
        bl mem.eq
        cbz x0, .bad_eq
        mov x0, x19
        mov x1, x27
        bl fc.fuzz_mix
        ldr x0, [x19, fc.FuzzCtx.stat_ok]
        add x0, x0, 1
        str x0, [x19, fc.FuzzCtx.stat_ok]

        // ---- 2. Adversarial QOI decode: mutate or truncate guarded QOI stream! ----
        mov x0, x19
        mov x1, 0
        mov x2, 2
        bl fc.fuzz_prng_range
        cbnz x0, .adv_qoi_mut
        // Truncate stream by 1..qoi_len bytes
        mov x0, x19
        mov x1, 1
        mov x2, x27
        bl fc.fuzz_prng_range
        sub x27, x27, x0
        b .adv_qoi_run
    .adv_qoi_mut:
        // Mutate 1..4 random bytes inside guarded QOI stream (including header/dimensions/tags)
        mov x0, x19
        mov x1, 1
        mov x2, 4
        bl fc.fuzz_prng_range
        mov x15, x0
    .mq_lp:
        cbz x15, .adv_qoi_run
        mov x0, x19
        mov x1, 0
        sub x2, x27, 1
        bl fc.fuzz_prng_range
        mov x14, x0
        mov x0, x19
        bl fc.fuzz_prng_u64
        strb w0, [x28, x14]
        sub x15, x15, 1
        b .mq_lp
    .adv_qoi_run:
        // Re-place exact mutated/truncated length tightly against PROT_NONE guard page!
        add x0, x19, fc.FuzzCtx.in1_base
        mov x1, x28
        mov x2, x27
        bl fc.fuzz_guard_place_bytes
        mov x28, x0

        mov x0, x19
        mov x1, 16
        mov x2, 4096
        bl fc.fuzz_prng_range
        mov x25, x0                     // random dst_cap
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, x25
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        str x28, [x21, fc.AbiFrame.in_x0]
        str x27, [x21, fc.AbiFrame.in_x1]
        str x0,  [x21, fc.AbiFrame.in_x2]
        str x25, [x21, fc.AbiFrame.in_x3]
        add x1, sp, frame.info
        str x1,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, img.img_decode_qoi
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .adv_qoi_rej
        ldr w1, [sp, frame.info + img.ImageInfo.width]
        ldr w2, [sp, frame.info + img.ImageInfo.height]
        mul x3, x1, x2
        lsl x3, x3, 2
        cmp x3, x25
        b.hi .bad_cap
        b .do_tga
    .adv_qoi_rej:
        ldr x0, [x19, fc.FuzzCtx.stat_rej]
        add x0, x0, 1
        str x0, [x19, fc.FuzzCtx.stat_rej]

        // ---- 3. Synthesized valid TGA (24/32-bit, raw/RLE, top/bottom origin) + adversarial mutation ----
    .do_tga:
        mov x0, x19
        mov x1, 0
        mov x2, 3
        bl fc.fuzz_prng_range
        mov x22, x0                     // bit0=32bpp, bit1=RLE
        // Build 4x2 solid-color TGA (8 pixels) cleanly into out0 (max 18 + 32 = 50B)
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 64
        mov x2, 1
        bl fc.fuzz_guard_place_aligned
        mov x23, x0
        mov x0, x23
        mov x1, 64
        bl mem.zero
        mov w1, 2                       // uncompressed true-color
        tst x22, 2
        mov w2, 10                      // RLE true-color
        csel w1, w2, w1, ne
        strb w1, [x23, 2]
        mov w1, 4
        strh w1, [x23, 12]              // width = 4
        mov w1, 2
        strh w1, [x23, 14]              // height = 2
        mov w1, 24
        tst x22, 1
        mov w2, 32
        csel w1, w2, w1, ne
        strb w1, [x23, 16]              // bpp
        mov w1, 0x20                    // top-left origin
        strb w1, [x23, 17]
        // Pixel BGR(A): B=0x33, G=0x77, R=0xcc, A=0xee (or 0xff for 24bpp)
        tst x22, 2
        b.ne .tga_rle
        // Uncompressed 8 pixels
        mov x24, 18
        mov w25, 0
    .tga_raw_lp:
        cmp w25, 8
        b.hs .tga_built
        mov w1, 0x33
        strb w1, [x23, x24]
        add x24, x24, 1
        mov w1, 0x77
        strb w1, [x23, x24]
        add x24, x24, 1
        mov w1, 0xcc
        strb w1, [x23, x24]
        add x24, x24, 1
        tst x22, 1
        b.eq .tga_raw_nx
        mov w1, 0xee
        strb w1, [x23, x24]
        add x24, x24, 1
    .tga_raw_nx:
        add w25, w25, 1
        b .tga_raw_lp
    .tga_rle:
        // RLE packet: 0x80 | 7 (=8 pixels) + 1 BGR(A) pixel
        mov w1, 0x87
        strb w1, [x23, 18]
        mov w1, 0x33
        strb w1, [x23, 19]
        mov w1, 0x77
        strb w1, [x23, 20]
        mov w1, 0xcc
        strb w1, [x23, 21]
        mov x24, 22
        tst x22, 1
        b.eq .tga_built
        mov w1, 0xee
        strb w1, [x23, 22]
        mov x24, 23
    .tga_built:
        // Place valid TGA tightly against guard page in in0 and decode into guarded 32B out1
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x23
        mov x2, x24
        bl fc.fuzz_guard_place_bytes
        mov x26, x0
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 32
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x27, x0
        str x26, [x21, fc.AbiFrame.in_x0]
        str x24, [x21, fc.AbiFrame.in_x1]
        str x27, [x21, fc.AbiFrame.in_x2]
        mov x1, 32
        str x1,  [x21, fc.AbiFrame.in_x3]
        add x1, sp, frame.info
        str x1,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, img.img_decode_tga
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_tga
        // Verify expected RGBA8 word (R=0xcc, G=0x77, B=0x33, A=0xee/0xff)
        movi w1, 0xff3377cc
        tst x22, 1
        movi w2, 0xee3377cc
        csel w1, w2, w1, ne
        ldr w0, [x27, 0]
        cmp w0, w1
        b.ne .bad_tpx
        ldr w0, [x27, 28]
        cmp w0, w1
        b.ne .bad_tpx

        // Adversarial random bytes into img_decode_tga (guarded input + guarded output)
        mov x0, x19
        mov x1, 0
        mov x2, 96
        bl fc.fuzz_prng_range
        mov x24, x0
        add x0, x19, fc.FuzzCtx.in1_base
        mov x1, x24
        mov x2, 1
        bl fc.fuzz_guard_place_aligned
        mov x26, x0
        mov x14, 0
    .rtga_lp:
        cmp x14, x24
        b.hs .rtga_go
        mov x0, x19
        bl fc.fuzz_prng_u64
        strb w0, [x26, x14]
        add x14, x14, 1
        b .rtga_lp
    .rtga_go:
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 256
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        str x26, [x21, fc.AbiFrame.in_x0]
        str x24, [x21, fc.AbiFrame.in_x1]
        str x0,  [x21, fc.AbiFrame.in_x2]
        mov x1, 256
        str x1,  [x21, fc.AbiFrame.in_x3]
        add x1, sp, frame.info
        str x1,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, img.img_decode_tga
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .rtga_ok
        ldr x0, [x19, fc.FuzzCtx.stat_edge]
        add x0, x0, 1
        str x0, [x19, fc.FuzzCtx.stat_edge]
    .rtga_ok:
        mov x0, 0
        b .done

    .bad_enc:
        adr x1, img_err_enc
        b .set_fail
    .bad_dec:
        adr x1, img_err_dec
        b .set_fail
    .bad_dim:
        adr x1, img_err_dim
        b .set_fail
    .bad_eq:
        adr x1, img_err_eq
        b .set_fail
    .bad_tga:
        adr x1, img_err_tga
        b .set_fail
    .bad_tpx:
        adr x1, img_err_tpx
        b .set_fail
    .bad_cap:
        adr x1, img_err_cap
    .set_fail:
        mov x0, x19
        mov x2, x22
        mov x3, x23
        bl fc.fuzz_set_fail
    .fail:
        mov x0, 1
    .done:
    end
    ret
end
