// std/gfx/ppm.asm — Layer 1: Freestanding Binary PPM (P6) Header & Pixel Packer (AArch64)
// Dependencies: none (genuinely freestanding, OS-independent)
// Regions: text (0 bytes on import)

if_arch aarch64

contract write_header
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, flags
    stack_max 32
    stack_net 0
end

contract pack_rgba8
    inputs    x0, x1, x2, x3, x4, x5, x6
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// write_header(x0=dst_buf [>=32B], w1=width, w2=height) -> x0=bytes_written
// Formats binary PPM header: "P6\n<width> <height>\n255\n" (no trailing NUL).
align 4
write_header:
    sub sp, sp, 32
    mov x3, x0                  // start ptr
    mov w4, 'P'
    strb w4, [x0], 1
    mov w4, '6'
    strb w4, [x0], 1
    mov w4, 10                  // '\n'
    strb w4, [x0], 1

    // Format width (w1) into stack scratch [sp, 16..31] backwards
    mov w5, 10
    add x6, sp, 32
    mov w7, w1
.wh_w_lp:
    udiv w4, w7, w5
    msub w1, w4, w5, w7
    add w1, w1, '0'
    strb w1, [x6, -1]!
    mov w7, w4
    cbnz w7, .wh_w_lp
    add x7, sp, 32
.wh_w_cp:
    ldrb w4, [x6], 1
    strb w4, [x0], 1
    cmp x6, x7
    b.lo .wh_w_cp

    mov w4, ' '
    strb w4, [x0], 1

    // Format height (w2)
    add x6, sp, 32
    mov w7, w2
.wh_h_lp:
    udiv w4, w7, w5
    msub w1, w4, w5, w7
    add w1, w1, '0'
    strb w1, [x6, -1]!
    mov w7, w4
    cbnz w7, .wh_h_lp
    add x7, sp, 32
.wh_h_cp:
    ldrb w4, [x6], 1
    strb w4, [x0], 1
    cmp x6, x7
    b.lo .wh_h_cp

    mov w4, 10
    strb w4, [x0], 1
    mov w4, '2'
    strb w4, [x0], 1
    mov w4, '5'
    strb w4, [x0], 1
    strb w4, [x0], 1
    mov w4, 10
    strb w4, [x0], 1

    sub x0, x0, x3
    add sp, sp, 32
    ret

// pack_rgba8(x0=dst_rgb24, x1=src_rgba_or_bgra, w2=width, w3=height,
//            w4=src_row_pitch, w5=is_bgra (0=RGBA, 1=BGRA), w6=lit_thresh)
//   -> x0 = count of pixels where (R + G + B) > lit_thresh
// Packs strided 32-bit RGBA8/BGRA8 GPU readback framebuffers into tight 24-bit RGB.
align 4
pack_rgba8:
    mov x7, 0                   // lit_count
    mov w9, 0                   // y = 0
    mov x10, x1                 // row_ptr
    cbnz w5, .pr_bgra_y

.pr_rgba_y:
    cmp w9, w3
    b.hs .pr_done
    mov x11, x10                // px ptr
    mov w12, 0                  // x = 0
.pr_rgba_x:
    cmp w12, w2
    b.hs .pr_rgba_ny
    ldrb w13, [x11, 0]          // R
    ldrb w14, [x11, 1]          // G
    ldrb w15, [x11, 2]          // B
    add x11, x11, 4
    strb w13, [x0, 0]
    strb w14, [x0, 1]
    strb w15, [x0, 2]
    add x0, x0, 3
    add w13, w13, w14
    add w13, w13, w15
    cmp w13, w6
    b.le .pr_rgba_nx
    add x7, x7, 1
.pr_rgba_nx:
    add w12, w12, 1
    b .pr_rgba_x
.pr_rgba_ny:
    add x10, x10, w4, uxtw
    add w9, w9, 1
    b .pr_rgba_y

.pr_bgra_y:
    cmp w9, w3
    b.hs .pr_done
    mov x11, x10
    mov w12, 0
.pr_bgra_x:
    cmp w12, w2
    b.hs .pr_bgra_ny
    ldrb w15, [x11, 0]          // B
    ldrb w14, [x11, 1]          // G
    ldrb w13, [x11, 2]          // R
    add x11, x11, 4
    strb w13, [x0, 0]
    strb w14, [x0, 1]
    strb w15, [x0, 2]
    add x0, x0, 3
    add w13, w13, w14
    add w13, w13, w15
    cmp w13, w6
    b.le .pr_bgra_nx
    add x7, x7, 1
.pr_bgra_nx:
    add w12, w12, 1
    b .pr_bgra_x
.pr_bgra_ny:
    add x10, x10, w4, uxtw
    add w9, w9, 1
    b .pr_bgra_y

.pr_done:
    mov x0, x7
    ret

end

end
