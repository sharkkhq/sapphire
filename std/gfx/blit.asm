// std/gfx/blit.asm — Layer 1: Freestanding Dual-Arch Premultiplied ARGB8888 2D Compositor
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), pure integer (zero FP/SIMD required).
// Regions: text (0 bytes emitted on import)
//
// Pixel format:
//   - Little-endian u32 = 0xAARRGGBB (memory bytes: B, G, R, A — matches Wayland WL_SHM_FORMAT_ARGB8888 / X11)
//   - Canonical premultiplied paint invariant: R <= A, G <= A, B <= A.
//   - All 2D draw operations use 64-bit signed coordinate clipping against BlitSurface clip bounds.

if_arch x86
    bits 64
end

// ---- Caller-Owned Structs ----

// 2D ARGB8888 surface descriptor (40 bytes, align 8)
struct BlitSurface, layout=c
    pixels:    u64          // +0  *u32 framebuffer base
    width:     u32          // +8  surface width in pixels
    height:    u32          // +12 surface height in pixels
    stride_px: u32          // +16 row stride in pixels (>= width)
    _pad:      u32          // +20
    clip_x0:   i32          // +24 inclusive clip left (0..width)
    clip_y0:   i32          // +28 inclusive clip top (0..height)
    clip_x1:   i32          // +32 exclusive clip right (0..width)
    clip_y1:   i32          // +36 exclusive clip bottom (0..height)
end

assert BlitSurface.SIZE      == 40
assert BlitSurface.ALIGN     == 8
assert BlitSurface.pixels    == 0
assert BlitSurface.width     == 8
assert BlitSurface.height    == 12
assert BlitSurface.stride_px == 16
assert BlitSurface.clip_x0   == 24
assert BlitSurface.clip_y0   == 28
assert BlitSurface.clip_x1   == 32
assert BlitSurface.clip_y1   == 36

// Strided 8-bit coverage mask descriptor (16 bytes, align 8)
struct BlitMaskView, layout=c
    ptr:    u64             // +0  *const u8 top-left coverage pixel
    stride: u32             // +8  row stride in bytes (>= w)
    w:      u16             // +12 mask width in pixels
    h:      u16             // +14 mask height in pixels
end

assert BlitMaskView.SIZE   == 16
assert BlitMaskView.ALIGN  == 8
assert BlitMaskView.ptr    == 0
assert BlitMaskView.stride == 8
assert BlitMaskView.w      == 12
assert BlitMaskView.h      == 14

// ---- Routine Contracts ----

// hydro: function blit_surface_init(surf: *BlitSurface, pixels: *u32, width: u32, height: u32, stride_px: u32): i64
contract blit_surface_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function blit_set_clip(surf: *BlitSurface, x0: i32, y0: i32, x1: i32, y1: i32)
contract blit_set_clip
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function mul255(a: u32, b: u32): u32
contract mul255
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function premul_rgb(rgb24: u32, alpha: u32): u32
contract premul_rgb
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function blend_over(dst_premul: u32, src_premul: u32): u32
contract blend_over
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function fill_rect(surf: *BlitSurface, x: i32, y: i32, w: i32, h: i32, argb: u32)
contract fill_rect
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function blend_color_rect(surf: *BlitSurface, x: i32, y: i32, w: i32, h: i32, premul_argb: u32)
contract blend_color_rect
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

// hydro: function blit_alpha_mask_strided(surf: *BlitSurface, dx: i32, dy: i32, view: *const BlitMaskView, premul_argb: u32, gamma_lut: *const u8)
contract blit_alpha_mask_strided
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// hydro: function blit_alpha_mask(surf: *BlitSurface, dx: i32, dy: i32, cov: *const u8, dims_wh: u32, premul_argb: u32)
contract blit_alpha_mask
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

// hydro: function blit_alpha_mask_gamma(surf: *BlitSurface, dx: i32, dy: i32, cov: *const u8, dims_wh: u32, premul_argb: u32)
contract blit_alpha_mask_gamma
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

// hydro: function fill_round_rect_aa(surf: *BlitSurface, x: i32, y: i32, dims_wh: u32, radius: u32, premul_argb: u32)
contract fill_round_rect_aa
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// hydro: function fill_disc_aa(surf: *BlitSurface, cx: i32, cy: i32, radius: u32, premul_argb: u32)
contract fill_disc_aa
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// Internal helper: scale all 4 lanes of premul_argb by coverage byte cov (0..255)
contract _blit_scale_premul
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding)
// ============================================================================

region text, align=16

// blit_surface_init(arg0=surf, arg1=pixels, arg2=w, arg3=h, arg4=stride_px) -> ret0=0 ok / -1 err
blit_surface_init:
    do
        let surf @ abi.arg0, pix @ abi.arg1, w @ abi.arg2, h @ abi.arg3, str @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0

        if surf == 0 then
            res = -1
            ret
        end
        if pix == 0 then
            res = -1
            ret
        end
        w:32   := w:32
        h:32   := h:32
        str:32 := str:32
        if str <u w then
            res = -1
            ret
        end
        // Reject pixels not 4-byte aligned (AArch64 alignment safety)
        t0 = pix
        t0 &= 3
        if t0 ~= 0 then
            res = -1
            ret
        end

        mem64[surf + BlitSurface.pixels]    = pix
        mem32[surf + BlitSurface.width]     = w:32
        mem32[surf + BlitSurface.height]    = h:32
        mem32[surf + BlitSurface.stride_px] = str:32
        t0 = 0
        mem32[surf + BlitSurface._pad]      = t0:32
        mem32[surf + BlitSurface.clip_x0]   = t0:32
        mem32[surf + BlitSurface.clip_y0]   = t0:32
        mem32[surf + BlitSurface.clip_x1]   = w:32
        mem32[surf + BlitSurface.clip_y1]   = h:32
        res = 0
        ret
    end

// blit_set_clip(arg0=surf, arg1=x0:i32, arg2=y0:i32, arg3=x1:i32, arg4=y1:i32)
blit_set_clip:
    do
        let surf @ abi.arg0, lx0 @ abi.arg1, ly0 @ abi.arg2, lx1 @ abi.arg3, ly1 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1

        if surf == 0 then
            ret
        end
        // Sign-extend i32 args to i64
        lx0 <<= 32
        lx0 >>>= 32
        ly0 <<= 32
        ly0 >>>= 32
        lx1 <<= 32
        lx1 >>>= 32
        ly1 <<= 32
        ly1 >>>= 32

        t0:32 = mem32[surf + BlitSurface.width]
        t1:32 = mem32[surf + BlitSurface.height]

        if lx0 <s 0 then
            lx0 = 0
        end
        if lx0 >s t0 then
            lx0 = t0
        end
        if lx1 <s lx0 then
            lx1 = lx0
        end
        if lx1 >s t0 then
            lx1 = t0
        end

        if ly0 <s 0 then
            ly0 = 0
        end
        if ly0 >s t1 then
            ly0 = t1
        end
        if ly1 <s ly0 then
            ly1 = ly0
        end
        if ly1 >s t1 then
            ly1 = t1
        end

        mem32[surf + BlitSurface.clip_x0] = lx0:32
        mem32[surf + BlitSurface.clip_y0] = ly0:32
        mem32[surf + BlitSurface.clip_x1] = lx1:32
        mem32[surf + BlitSurface.clip_y1] = ly1:32
        ret
    end

// mul255(arg0=a:u32, arg1=b:u32) -> ret0=round((a&255)*(b&255)/255)
// Proven bit-exact across all 65,536 byte pairs (0..255 x 0..255).
mul255:
    do
        let a @ abi.arg0, b @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        t0 = a
        t0 &= 0xff
        t1 = b
        t1 &= 0xff
        t0 *= t1
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        res = t0
        ret
    end

// premul_rgb(arg0=rgb24:u32, arg1=alpha:u32) -> ret0=premul_argb32 (R,G,B <= A)
premul_rgb:
    do
        let rgb @ abi.arg0, alpha @ abi.arg1
        let acc @ abi.arg2, a_c @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        a_c:32 := alpha:32
        if a_c >u 255 then
            a_c = 255
        end
        // High byte = alpha
        acc = a_c
        acc <<= 24

        // R = mul255((rgb >> 16) & 0xff, a_c)
        t0 = rgb
        t0 >>= 16
        t0 &= 0xff
        t0 *= a_c
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        t0 <<= 16
        acc |= t0

        // G = mul255((rgb >> 8) & 0xff, a_c)
        t0 = rgb
        t0 >>= 8
        t0 &= 0xff
        t0 *= a_c
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        t0 <<= 8
        acc |= t0

        // B = mul255(rgb & 0xff, a_c)
        t0 = rgb
        t0 &= 0xff
        t0 *= a_c
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        acc |= t0

        res = acc
        ret
    end

// _blit_scale_premul(arg0=premul_argb:u32, arg1=cov:u32) -> ret0=scaled_premul_argb32
// Multiplies all 4 lanes (A, R, G, B) by cov (0..255) using exact mul255.
_blit_scale_premul:
    do
        let pm @ abi.arg0, cov @ abi.arg1
        let acc @ abi.arg2, c @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        c = cov
        c &= 0xff
        if c == 0 then
            res = 0
            ret
        end
        if c == 255 then
            res:32 := pm:32
            ret
        end

        // A
        t0 = pm
        t0 >>= 24
        t0 &= 0xff
        t0 *= c
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        acc = t0
        acc <<= 24

        // R
        t0 = pm
        t0 >>= 16
        t0 &= 0xff
        t0 *= c
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        t0 <<= 16
        acc |= t0

        // G
        t0 = pm
        t0 >>= 8
        t0 &= 0xff
        t0 *= c
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        t0 <<= 8
        acc |= t0

        // B
        t0 = pm
        t0 &= 0xff
        t0 *= c
        t0 += 128
        t1 = t0
        t1 >>= 8
        t0 += t1
        t0 >>= 8
        acc |= t0

        res = acc
        ret
    end

// blend_over(arg0=dst_premul:u32, arg1=src_premul:u32) -> ret0=out_premul:u32
// Porter-Duff src-over: out_c = clamp(src_c + mul255(dst_c, 255 - src_a), 255) for all 4 channels.
blend_over:
    do
        let dst @ abi.arg0, src @ abi.arg1
        let inv_a @ abi.arg2, acc @ abi.arg3, s_c @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        t0 = src
        t0 >>= 24
        t0 &= 0xff
        if t0 == 255 then
            res:32 := src:32
            ret
        end
        inv_a = 255
        inv_a -= t0

        // A lane
        t1 = dst
        t1 >>= 24
        t1 &= 0xff
        t1 *= inv_a
        t1 += 128
        s_c = t1
        s_c >>= 8
        t1 += s_c
        t1 >>= 8
        t1 += t0
        if t1 >u 255 then
            t1 = 255
        end
        acc = t1
        acc <<= 24

        // R lane
        t0 = src
        t0 >>= 16
        t0 &= 0xff
        t1 = dst
        t1 >>= 16
        t1 &= 0xff
        t1 *= inv_a
        t1 += 128
        s_c = t1
        s_c >>= 8
        t1 += s_c
        t1 >>= 8
        t1 += t0
        if t1 >u 255 then
            t1 = 255
        end
        t1 <<= 16
        acc |= t1

        // G lane
        t0 = src
        t0 >>= 8
        t0 &= 0xff
        t1 = dst
        t1 >>= 8
        t1 &= 0xff
        t1 *= inv_a
        t1 += 128
        s_c = t1
        s_c >>= 8
        t1 += s_c
        t1 >>= 8
        t1 += t0
        if t1 >u 255 then
            t1 = 255
        end
        t1 <<= 8
        acc |= t1

        // B lane
        t0 = src
        t0 &= 0xff
        t1 = dst
        t1 &= 0xff
        t1 *= inv_a
        t1 += 128
        s_c = t1
        s_c >>= 8
        t1 += s_c
        t1 >>= 8
        t1 += t0
        if t1 >u 255 then
            t1 = 255
        end
        acc |= t1

        res = acc
        ret
    end

// fill_rect(arg0=surf, arg1=x:i32, arg2=y:i32, arg3=w:i32, arg4=h:i32, arg5=argb:u32)
// Raw overwrite with 64-bit signed clipping against surface clip rect.
fill_rect:
    do
        let surf @ abi.arg0, rx @ abi.arg1, ry @ abi.arg2, rw @ abi.arg3, rh @ abi.arg4, col @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let lx0 @ abi.s0, ly0 @ abi.s1, lx1 @ abi.s2, ly1 @ abi.s3, row_p @ abi.s4, str_b @ abi.s5

        if surf == 0 then
            ret
        end
        // Sign-extend i32 args to i64
        rx <<= 32
        rx >>>= 32
        ry <<= 32
        ry >>>= 32
        rw <<= 32
        rw >>>= 32
        rh <<= 32
        rh >>>= 32
        if rw <=s 0 then
            ret
        end
        if rh <=s 0 then
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5
            lx0 = rx
            ly0 = ry
            lx1 = rx
            lx1 += rw
            ly1 = ry
            ly1 += rh

            // Clamp against [clip_x0, clip_x1) x [clip_y0, clip_y1)
            t0:32 = mem32[surf + BlitSurface.clip_x0]
            if lx0 <s t0 then
                lx0 = t0
            end
            t0:32 = mem32[surf + BlitSurface.clip_y0]
            if ly0 <s t0 then
                ly0 = t0
            end
            t0:32 = mem32[surf + BlitSurface.clip_x1]
            t1:32 = mem32[surf + BlitSurface.width]
            if t0 >u t1 then
                t0 = t1
            end
            if lx1 >s t0 then
                lx1 = t0
            end
            t0:32 = mem32[surf + BlitSurface.clip_y1]
            t1:32 = mem32[surf + BlitSurface.height]
            if t0 >u t1 then
                t0 = t1
            end
            if ly1 >s t0 then
                ly1 = t0
            end

            if lx0 <s lx1 then
                if ly0 <s ly1 then
                    str_b:32 = mem32[surf + BlitSurface.stride_px]
                    str_b <<= 2
                    row_p = ly0
                    row_p *= str_b
                    t0 = lx0
                    t0 <<= 2
                    row_p += t0
                    t0 = mem64[surf + BlitSurface.pixels]
                    row_p += t0

                    lx1 -= lx0              // count of pixels per row
                    ly1 -= ly0              // count of rows
                    while ly1 ~= 0 do
                        t0 = 0
                        while t0 <u lx1 do
                            t1 = t0
                            t1 <<= 2
                            mem32[row_p + t1] = col:32
                            t0 += 1
                        end
                        row_p += str_b
                        ly1 -= 1
                    end
                end
            end
        end
        ret
    end

// blend_color_rect(arg0=surf, arg1=x:i32, arg2=y:i32, arg3=w:i32, arg4=h:i32, arg5=premul_argb:u32)
// Porter-Duff src-over fill; fast-paths alpha == 0 (no-op) and alpha == 255 (fill_rect).
blend_color_rect:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let row_p @ abi.s0, str_b @ abi.s1, x_cnt @ abi.s2, y_cnt @ abi.s3, col_s @ abi.s4, xi @ abi.s5

        if a0 == 0 then
            ret
        end
        // Fast path: canonical alpha == 0 -> no-op; alpha == 255 -> raw overwrite fill_rect
        t0 = a5
        t0 >>= 24
        t0 &= 0xff
        if t0 == 0 then
            ret
        end
        if t0 == 255 then
            tail_invoke fill_rect
        end

        // Sign-extend i32 args
        a1 <<= 32
        a1 >>>= 32
        a2 <<= 32
        a2 >>>= 32
        a3 <<= 32
        a3 >>>= 32
        a4 <<= 32
        a4 >>>= 32
        if a3 <=s 0 then
            ret
        end
        if a4 <=s 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            col_s:32 := a5:32
            // Compute clipped [x0, x1) x [y0, y1) in a1..a4
            a3 += a1
            a4 += a2

            t0:32 = mem32[a0 + BlitSurface.clip_x0]
            if a1 <s t0 then
                a1 = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y0]
            if a2 <s t0 then
                a2 = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_x1]
            t1:32 = mem32[a0 + BlitSurface.width]
            if t0 >u t1 then
                t0 = t1
            end
            if a3 >s t0 then
                a3 = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y1]
            t1:32 = mem32[a0 + BlitSurface.height]
            if t0 >u t1 then
                t0 = t1
            end
            if a4 >s t0 then
                a4 = t0
            end

            if a1 <s a3 then
                if a2 <s a4 then
                    str_b:32 = mem32[a0 + BlitSurface.stride_px]
                    str_b <<= 2
                    row_p = a2
                    row_p *= str_b
                    t0 = a1
                    t0 <<= 2
                    row_p += t0
                    t0 = mem64[a0 + BlitSurface.pixels]
                    row_p += t0

                    x_cnt = a3
                    x_cnt -= a1
                    y_cnt = a4
                    y_cnt -= a2

                    while y_cnt ~= 0 do
                        xi = 0
                        while xi <u x_cnt do
                            t0 = xi
                            t0 <<= 2
                            a0:32 = mem32[row_p + t0]
                            a1 = col_s
                            invoke blend_over
                            t0 = xi
                            t0 <<= 2
                            mem32[row_p + t0] = res:32
                            xi += 1
                        end
                        row_p += str_b
                        y_cnt -= 1
                    end
                end
            end
        end
        ret
    end

// blit_alpha_mask_strided(arg0=surf, arg1=dx:i32, arg2=dy:i32, arg3=view, arg4=premul_argb:u32, arg5=gamma_lut_or_0)
// Composites an 8-bit strided coverage mask tinted with premul_argb onto surf using Porter-Duff src-over.
blit_alpha_mask_strided:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, mrow @ abi.s1, x_cnt @ abi.s2, y_cnt @ abi.s3, col_s @ abi.s4, xi @ abi.s5

        if a0 == 0 then
            ret
        end
        if a3 == 0 then
            ret
        end
        // Fast path: alpha == 0 paint is a no-op
        t0 = a4
        t0 >>= 24
        t0 &= 0xff
        if t0 == 0 then
            ret
        end

        // Validate mask view
        t0 = mem64[a3 + BlitMaskView.ptr]
        if t0 == 0 then
            ret
        end
        t0 = mem16[a3 + BlitMaskView.w]
        if t0 == 0 then
            ret
        end
        t1 = mem16[a3 + BlitMaskView.h]
        if t1 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dstr: u64, mstr: u64, lut: u64, x0_orig: u64, y0_orig: u64), align 16
            col_s:32 := a4:32
            mem64[stack + frame.lut] = a5

            // Sign-extend dx, dy
            a1 <<= 32
            a1 >>>= 32
            a2 <<= 32
            a2 >>>= 32
            mem64[stack + frame.x0_orig] = a1
            mem64[stack + frame.y0_orig] = a2

            t0 = mem16[a3 + BlitMaskView.w]
            t1 = mem16[a3 + BlitMaskView.h]
            a4 = a1
            a4 += t0                    // x1
            a5 = a2
            a5 += t1                    // y1

            // Clip [x0, x1) x [y0, y1) against BlitSurface clip rect
            t0:32 = mem32[a0 + BlitSurface.clip_x0]
            if a1 <s t0 then
                a1 = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y0]
            if a2 <s t0 then
                a2 = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_x1]
            t1:32 = mem32[a0 + BlitSurface.width]
            if t0 >u t1 then
                t0 = t1
            end
            if a4 >s t0 then
                a4 = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y1]
            t1:32 = mem32[a0 + BlitSurface.height]
            if t0 >u t1 then
                t0 = t1
            end
            if a5 >s t0 then
                a5 = t0
            end

            if a1 <s a4 then
                if a2 <s a5 then
                    // Destination row pointer & stride in bytes
                    t0:32 = mem32[a0 + BlitSurface.stride_px]
                    t0 <<= 2
                    mem64[stack + frame.dstr] = t0
                    drow = a2
                    drow *= t0
                    t1 = a1
                    t1 <<= 2
                    drow += t1
                    t1 = mem64[a0 + BlitSurface.pixels]
                    drow += t1

                    // Source mask row pointer & stride in bytes
                    t0:32 = mem32[a3 + BlitMaskView.stride]
                    mem64[stack + frame.mstr] = t0
                    mrow = a2
                    t1 = mem64[stack + frame.y0_orig]
                    mrow -= t1
                    mrow *= t0
                    t1 = a1
                    mrow += t1
                    t1 = mem64[stack + frame.x0_orig]
                    mrow -= t1
                    t1 = mem64[a3 + BlitMaskView.ptr]
                    mrow += t1

                    x_cnt = a4
                    x_cnt -= a1
                    y_cnt = a5
                    y_cnt -= a2

                    while y_cnt ~= 0 do
                        xi = 0
                        while xi <u x_cnt do
                            t0 = mem8[mrow + xi]
                            if t0 ~= 0 then
                                // Optional gamma coverage remapping LUT
                                t1 = mem64[stack + frame.lut]
                                if t1 ~= 0 then
                                    t0 = mem8[t1 + t0]
                                end
                                if t0 ~= 0 then
                                    a0 = col_s
                                    a1 = t0
                                    invoke _blit_scale_premul
                                    a1 = res
                                    t0 = xi
                                    t0 <<= 2
                                    a0:32 = mem32[drow + t0]
                                    invoke blend_over
                                    t0 = xi
                                    t0 <<= 2
                                    mem32[drow + t0] = res:32
                                end
                            end
                            xi += 1
                        end
                        t0 = mem64[stack + frame.dstr]
                        drow += t0
                        t0 = mem64[stack + frame.mstr]
                        mrow += t0
                        y_cnt -= 1
                    end
                end
            end
        end
        ret
    end

// blit_alpha_mask(arg0=surf, arg1=dx:i32, arg2=dy:i32, arg3=cov, arg4=dims_wh:u32, arg5=premul_argb:u32)
// Tight-mask linear blitter pairing directly with std/gfx/icon.asm:icon_get (dims_wh = (h << 16) | w).
blit_alpha_mask:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1

        if a3 == 0 then
            ret
        end
        if a4:32 == 0 then
            ret
        end

        frame save abi.lr, locals(view: u8[16]), align 16
            t0 = a4
            t0 &= 0xffff                // w
            t1 = a4
            t1 >>= 16
            t1 &= 0xffff                // h
            mem64[stack + frame.view + BlitMaskView.ptr]    = a3
            mem32[stack + frame.view + BlitMaskView.stride] = t0:32
            mem16[stack + frame.view + BlitMaskView.w]      = t0
            mem16[stack + frame.view + BlitMaskView.h]      = t1

            addr_stack @a3, frame.view
            a4 = a5
            a5 = 0                      // linear (no gamma LUT)
            invoke blit_alpha_mask_strided
        end
        ret
    end

// blit_alpha_mask_gamma(arg0=surf, arg1=dx:i32, arg2=dy:i32, arg3=cov, arg4=dims_wh:u32, arg5=premul_argb:u32)
// Tight-mask gamma-remapped blitter (pow(x/255, 1/1.8) LUT) for crisp anti-aliased text & icons.
blit_alpha_mask_gamma:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1

        if a3 == 0 then
            ret
        end
        if a4:32 == 0 then
            ret
        end

        frame save abi.lr, locals(view: u8[16]), align 16
            t0 = a4
            t0 &= 0xffff                // w
            t1 = a4
            t1 >>= 16
            t1 &= 0xffff                // h
            mem64[stack + frame.view + BlitMaskView.ptr]    = a3
            mem32[stack + frame.view + BlitMaskView.stride] = t0:32
            mem16[stack + frame.view + BlitMaskView.w]      = t0
            mem16[stack + frame.view + BlitMaskView.h]      = t1

            addr_stack @a3, frame.view
            a4 = a5
            addr.near @a5, _blit_gamma_lut
            invoke blit_alpha_mask_strided
        end
        ret
    end

// fill_round_rect_aa(arg0=surf, arg1=x:i32, arg2=y:i32, arg3=dims_wh:u32, arg4=radius:u32, arg5=premul_argb:u32)
// 4x4 SSAA rounded rectangle evaluated against unclipped geometry; fast blend_color_rect for interior bands.
fill_round_rect_aa:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let surf_s @ abi.s0, px @ abi.s1, py @ abi.s2, r_s @ abi.s3, col_s @ abi.s4, hits @ abi.s5

        if a0 == 0 then
            ret
        end
        t0 = a5
        t0 >>= 24
        t0 &= 0xff
        if t0 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ox: u64, oy: u64, w: u64, h: u64, cx0: u64, cy0: u64, cx1: u64, cy1: u64, r2_8: u64, sx: u64, sy: u64), align 16
            surf_s = a0
            col_s:32 := a5:32

            // Sign-extend x, y and unpack dims_wh
            a1 <<= 32
            a1 >>>= 32
            a2 <<= 32
            a2 >>>= 32
            mem64[stack + frame.ox] = a1
            mem64[stack + frame.oy] = a2

            t0 = a3
            t0 &= 0xffff
            t1 = a3
            t1 >>= 16
            t1 &= 0xffff
            mem64[stack + frame.w] = t0
            mem64[stack + frame.h] = t1

            if t0 ~= 0 then
                if t1 ~= 0 then
                    // Clamp radius <= min(w, h) / 2
                    r_s:32 := a4:32
                    a5 = t0
                    if t1 <u a5 then
                        a5 = t1
                    end
                    a5 >>= 1
                    if r_s >u a5 then
                        r_s = a5
                    end

                    if r_s == 0 then
                        a0 = surf_s
                        a1 = mem64[stack + frame.ox]
                        a2 = mem64[stack + frame.oy]
                        a3 = t0
                        a4 = t1
                        a5 = col_s
                        invoke blend_color_rect
                    else
                        // Fast full-coverage interior bands:
                        //   1. Center vertical band: [ox + r, ox + w - r) x [oy, oy + h)
                        a0 = surf_s
                        a1 = mem64[stack + frame.ox]
                        a1 += r_s
                        a2 = mem64[stack + frame.oy]
                        a3 = mem64[stack + frame.w]
                        t0 = r_s
                        t0 <<= 1
                        a3 -= t0
                        a4 = mem64[stack + frame.h]
                        a5 = col_s
                        invoke blend_color_rect

                        //   2. Left middle band: [ox, ox + r) x [oy + r, oy + h - r)
                        a0 = surf_s
                        a1 = mem64[stack + frame.ox]
                        a2 = mem64[stack + frame.oy]
                        a2 += r_s
                        a3 = r_s
                        a4 = mem64[stack + frame.h]
                        t0 = r_s
                        t0 <<= 1
                        a4 -= t0
                        a5 = col_s
                        invoke blend_color_rect

                        //   3. Right middle band: [ox + w - r, ox + w) x [oy + r, oy + h - r)
                        a0 = surf_s
                        a1 = mem64[stack + frame.ox]
                        t0 = mem64[stack + frame.w]
                        a1 += t0
                        a1 -= r_s
                        a2 = mem64[stack + frame.oy]
                        a2 += r_s
                        a3 = r_s
                        a4 = mem64[stack + frame.h]
                        t0 = r_s
                        t0 <<= 1
                        a4 -= t0
                        a5 = col_s
                        invoke blend_color_rect

                        // Compute effective clip bounds [cx0, cx1) x [cy0, cy1)
                        t0:32 = mem32[surf_s + BlitSurface.clip_x0]
                        mem64[stack + frame.cx0] = t0
                        t0:32 = mem32[surf_s + BlitSurface.clip_y0]
                        mem64[stack + frame.cy0] = t0
                        t0:32 = mem32[surf_s + BlitSurface.clip_x1]
                        t1:32 = mem32[surf_s + BlitSurface.width]
                        if t0 >u t1 then
                            t0 = t1
                        end
                        mem64[stack + frame.cx1] = t0
                        t0:32 = mem32[surf_s + BlitSurface.clip_y1]
                        t1:32 = mem32[surf_s + BlitSurface.height]
                        if t0 >u t1 then
                            t0 = t1
                        end
                        mem64[stack + frame.cy1] = t0

                        // r2_8 = (8 * r)^2 in 1/8th-pixel coordinates (odd eighths: 1, 3, 5, 7!)
                        t0 = r_s
                        t0 <<= 3
                        t0 *= t0
                        mem64[stack + frame.r2_8] = t0

                        // Evaluate canonical r x r corner quadrant (lx, ly in 0..r-1) once,
                        // and mirror symmetrically into all 4 corners!
                        py = 0
                        while py <u r_s do
                            px = 0
                            while px <u r_s do
                                // 4x4 SSAA in 1/8th-pixel units: center of corner arc is at (8*r, 8*r)
                                hits = 0
                                t0 = 0
                                mem64[stack + frame.sy] = t0
                                while t0 <u 4 do
                                    // dy8 = 8*r - (8*py + 2*sy + 1)
                                    a1 = py
                                    a1 <<= 3
                                    t1 = t0
                                    t1 <<= 1
                                    a1 += t1
                                    a1 += 1
                                    t1 = r_s
                                    t1 <<= 3
                                    t1 -= a1
                                    a1 = t1
                                    a1 *= t1        // dy8^2

                                    a2 = 0
                                    while a2 <u 4 do
                                        // dx8 = 8*r - (8*px + 2*sx + 1)
                                        a3 = px
                                        a3 <<= 3
                                        t1 = a2
                                        t1 <<= 1
                                        a3 += t1
                                        a3 += 1
                                        t1 = r_s
                                        t1 <<= 3
                                        t1 -= a3
                                        t1 *= t1    // dx8^2
                                        t1 += a1
                                        a3 = mem64[stack + frame.r2_8]
                                        if t1 <=u a3 then
                                            hits += 1
                                        end
                                        a2 += 1
                                    end

                                    t0 = mem64[stack + frame.sy]
                                    t0 += 1
                                    mem64[stack + frame.sy] = t0
                                end

                                if hits ~= 0 then
                                    // Quantize 0..16 -> 0..255 via (hits * 255 + 8) >> 4
                                    t0 = hits
                                    t0 <<= 8
                                    t0 -= hits
                                    t0 += 8
                                    t0 >>= 4
                                    a0 = col_s
                                    a1 = t0
                                    invoke _blit_scale_premul
                                    hits = res      // scaled premul color for all 4 mirrored corner pixels

                                    // Corner 0: Top-Left (ox + px, oy + py)
                                    a2 = mem64[stack + frame.ox]
                                    a2 += px
                                    a3 = mem64[stack + frame.oy]
                                    a3 += py
                                    t0 = mem64[stack + frame.cx0]
                                    if a2 >=s t0 then
                                        t0 = mem64[stack + frame.cx1]
                                        if a2 <s t0 then
                                            t0 = mem64[stack + frame.cy0]
                                            if a3 >=s t0 then
                                                t0 = mem64[stack + frame.cy1]
                                                if a3 <s t0 then
                                                    t0:32 = mem32[surf_s + BlitSurface.stride_px]
                                                    t0 *= a3
                                                    t0 += a2
                                                    t0 <<= 2
                                                    t1 = mem64[surf_s + BlitSurface.pixels]
                                                    t1 += t0
                                                    a0:32 = mem32[t1]
                                                    a1 = hits
                                                    mem64[stack + frame.sx] = t1
                                                    invoke blend_over
                                                    t1 = mem64[stack + frame.sx]
                                                    mem32[t1] = res:32
                                                end
                                            end
                                        end
                                    end

                                    // Corner 1: Top-Right (ox + w - 1 - px, oy + py)
                                    a2 = mem64[stack + frame.ox]
                                    t0 = mem64[stack + frame.w]
                                    a2 += t0
                                    a2 -= 1
                                    a2 -= px
                                    a3 = mem64[stack + frame.oy]
                                    a3 += py
                                    t0 = mem64[stack + frame.cx0]
                                    if a2 >=s t0 then
                                        t0 = mem64[stack + frame.cx1]
                                        if a2 <s t0 then
                                            t0 = mem64[stack + frame.cy0]
                                            if a3 >=s t0 then
                                                t0 = mem64[stack + frame.cy1]
                                                if a3 <s t0 then
                                                    t0:32 = mem32[surf_s + BlitSurface.stride_px]
                                                    t0 *= a3
                                                    t0 += a2
                                                    t0 <<= 2
                                                    t1 = mem64[surf_s + BlitSurface.pixels]
                                                    t1 += t0
                                                    a0:32 = mem32[t1]
                                                    a1 = hits
                                                    mem64[stack + frame.sx] = t1
                                                    invoke blend_over
                                                    t1 = mem64[stack + frame.sx]
                                                    mem32[t1] = res:32
                                                end
                                            end
                                        end
                                    end

                                    // Corner 2: Bottom-Left (ox + px, oy + h - 1 - py)
                                    a2 = mem64[stack + frame.ox]
                                    a2 += px
                                    a3 = mem64[stack + frame.oy]
                                    t0 = mem64[stack + frame.h]
                                    a3 += t0
                                    a3 -= 1
                                    a3 -= py
                                    t0 = mem64[stack + frame.cx0]
                                    if a2 >=s t0 then
                                        t0 = mem64[stack + frame.cx1]
                                        if a2 <s t0 then
                                            t0 = mem64[stack + frame.cy0]
                                            if a3 >=s t0 then
                                                t0 = mem64[stack + frame.cy1]
                                                if a3 <s t0 then
                                                    t0:32 = mem32[surf_s + BlitSurface.stride_px]
                                                    t0 *= a3
                                                    t0 += a2
                                                    t0 <<= 2
                                                    t1 = mem64[surf_s + BlitSurface.pixels]
                                                    t1 += t0
                                                    a0:32 = mem32[t1]
                                                    a1 = hits
                                                    mem64[stack + frame.sx] = t1
                                                    invoke blend_over
                                                    t1 = mem64[stack + frame.sx]
                                                    mem32[t1] = res:32
                                                end
                                            end
                                        end
                                    end

                                    // Corner 3: Bottom-Right (ox + w - 1 - px, oy + h - 1 - py)
                                    a2 = mem64[stack + frame.ox]
                                    t0 = mem64[stack + frame.w]
                                    a2 += t0
                                    a2 -= 1
                                    a2 -= px
                                    a3 = mem64[stack + frame.oy]
                                    t0 = mem64[stack + frame.h]
                                    a3 += t0
                                    a3 -= 1
                                    a3 -= py
                                    t0 = mem64[stack + frame.cx0]
                                    if a2 >=s t0 then
                                        t0 = mem64[stack + frame.cx1]
                                        if a2 <s t0 then
                                            t0 = mem64[stack + frame.cy0]
                                            if a3 >=s t0 then
                                                t0 = mem64[stack + frame.cy1]
                                                if a3 <s t0 then
                                                    t0:32 = mem32[surf_s + BlitSurface.stride_px]
                                                    t0 *= a3
                                                    t0 += a2
                                                    t0 <<= 2
                                                    t1 = mem64[surf_s + BlitSurface.pixels]
                                                    t1 += t0
                                                    a0:32 = mem32[t1]
                                                    a1 = hits
                                                    mem64[stack + frame.sx] = t1
                                                    invoke blend_over
                                                    t1 = mem64[stack + frame.sx]
                                                    mem32[t1] = res:32
                                                end
                                            end
                                        end
                                    end
                                end
                                px += 1
                            end
                            py += 1
                        end
                    end
                end
            end
        end
        ret
    end

// fill_disc_aa(arg0=surf, arg1=cx:i32, arg2=cy:i32, arg3=radius:u32, arg4=premul_argb:u32)
// 4x4 SSAA filled disc centered at (cx, cy) with radius r (1..32767).
fill_disc_aa:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0

        a3:32 := a3:32
        if a3 == 0 then
            ret
        end
        movi @t0, 32767
        if a3 >u t0 then
            a3 = t0
        end

        // Sign-extend cx, cy, shift to top-left (cx - r, cy - r), dims = (2*r << 16) | (2*r)
        a1 <<= 32
        a1 >>>= 32
        a2 <<= 32
        a2 >>>= 32
        a1 -= a3
        a2 -= a3
        a5 = a4                     // premul_argb
        a4 = a3                     // radius
        t0 = a3
        t0 <<= 1                    // 2*r
        a3 = t0
        a3 <<= 16
        a3 |= t0                    // ((2*r) << 16) | (2*r)
        tail_invoke fill_round_rect_aa
    end

// 256-byte gamma coverage-remapping LUT: round(255 * (i / 255)^(1/1.8)), pinned 0->0, 255->255
align 16
_blit_gamma_lut:
    byte 0x00, 0x0c, 0x11, 0x16, 0x19, 0x1d, 0x20, 0x23, 0x25, 0x28, 0x2a, 0x2c, 0x2f, 0x31, 0x33, 0x35
    byte 0x37, 0x39, 0x3a, 0x3c, 0x3e, 0x40, 0x41, 0x43, 0x45, 0x46, 0x48, 0x49, 0x4b, 0x4c, 0x4e, 0x4f
    byte 0x50, 0x52, 0x53, 0x55, 0x56, 0x57, 0x59, 0x5a, 0x5b, 0x5c, 0x5e, 0x5f, 0x60, 0x61, 0x62, 0x64
    byte 0x65, 0x66, 0x67, 0x68, 0x69, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75
    byte 0x76, 0x77, 0x78, 0x79, 0x7a, 0x7b, 0x7c, 0x7d, 0x7e, 0x7f, 0x80, 0x81, 0x82, 0x83, 0x84, 0x85
    byte 0x86, 0x87, 0x88, 0x89, 0x8a, 0x8b, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f, 0x90, 0x91, 0x92, 0x92, 0x93
    byte 0x94, 0x95, 0x96, 0x97, 0x98, 0x98, 0x99, 0x9a, 0x9b, 0x9c, 0x9d, 0x9d, 0x9e, 0x9f, 0xa0, 0xa1
    byte 0xa1, 0xa2, 0xa3, 0xa4, 0xa5, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xa9, 0xaa, 0xab, 0xac, 0xac, 0xad
    byte 0xae, 0xaf, 0xaf, 0xb0, 0xb1, 0xb2, 0xb2, 0xb3, 0xb4, 0xb5, 0xb5, 0xb6, 0xb7, 0xb7, 0xb8, 0xb9
    byte 0xba, 0xba, 0xbb, 0xbc, 0xbc, 0xbd, 0xbe, 0xbf, 0xbf, 0xc0, 0xc1, 0xc1, 0xc2, 0xc3, 0xc3, 0xc4
    byte 0xc5, 0xc6, 0xc6, 0xc7, 0xc8, 0xc8, 0xc9, 0xca, 0xca, 0xcb, 0xcc, 0xcc, 0xcd, 0xce, 0xce, 0xcf
    byte 0xd0, 0xd0, 0xd1, 0xd1, 0xd2, 0xd3, 0xd3, 0xd4, 0xd5, 0xd5, 0xd6, 0xd7, 0xd7, 0xd8, 0xd9, 0xd9
    byte 0xda, 0xda, 0xdb, 0xdc, 0xdc, 0xdd, 0xde, 0xde, 0xdf, 0xdf, 0xe0, 0xe1, 0xe1, 0xe2, 0xe2, 0xe3
    byte 0xe4, 0xe4, 0xe5, 0xe6, 0xe6, 0xe7, 0xe7, 0xe8, 0xe9, 0xe9, 0xea, 0xea, 0xeb, 0xec, 0xec, 0xed
    byte 0xed, 0xee, 0xee, 0xef, 0xf0, 0xf0, 0xf1, 0xf1, 0xf2, 0xf3, 0xf3, 0xf4, 0xf4, 0xf5, 0xf5, 0xf6
    byte 0xf7, 0xf7, 0xf8, 0xf8, 0xf9, 0xf9, 0xfa, 0xfb, 0xfb, 0xfc, 0xfc, 0xfd, 0xfd, 0xfe, 0xfe, 0xff
align 4

end
