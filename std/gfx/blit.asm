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

// Rounded-clip source blending modes
BLIT_MODE_OPAQUE = 0
BLIT_MODE_PREMUL = 1

// Surface-to-surface 1:1 copy descriptor (24 bytes, align 4)
struct BlitCopyOp, layout=c
    sx: i32 // hydro: i32
    sy: i32 // hydro: i32
    dx: i32 // hydro: i32
    dy: i32 // hydro: i32
    w:  u32 // hydro: u32
    h:  u32 // hydro: u32
end

assert BlitCopyOp.SIZE  == 24
assert BlitCopyOp.ALIGN == 4
assert BlitCopyOp.sx    == 0
assert BlitCopyOp.sy    == 4
assert BlitCopyOp.dx    == 8
assert BlitCopyOp.dy    == 12
assert BlitCopyOp.w     == 16
assert BlitCopyOp.h     == 20

// Scaled blit descriptor: maps unclipped source rect [sx,sx+sw)x[sy,sy+sh) to dest [dx,dx+dw)x[dy,dy+dh) (32 bytes, align 4)
struct BlitScaleOp, layout=c
    sx: i32 // hydro: i32
    sy: i32 // hydro: i32
    sw: u32 // hydro: u32
    sh: u32 // hydro: u32
    dx: i32 // hydro: i32
    dy: i32 // hydro: i32
    dw: u32 // hydro: u32
    dh: u32 // hydro: u32
end

assert BlitScaleOp.SIZE  == 32
assert BlitScaleOp.ALIGN == 4
assert BlitScaleOp.sx    == 0
assert BlitScaleOp.sy    == 4
assert BlitScaleOp.sw    == 8
assert BlitScaleOp.sh    == 12
assert BlitScaleOp.dx    == 16
assert BlitScaleOp.dy    == 20
assert BlitScaleOp.dw    == 24
assert BlitScaleOp.dh    == 28

// Rounded-corner clipped blit descriptor (32 bytes, align 4)
struct BlitRoundOp, layout=c
    sx:        i32 // hydro: i32
    sy:        i32 // hydro: i32
    dx:        i32 // hydro: i32
    dy:        i32 // hydro: i32
    w:         u32 // hydro: u32
    h:         u32 // hydro: u32
    radius_px: u32 // hydro: u32
    mode:      u32 // hydro: u32
end

assert BlitRoundOp.SIZE      == 32
assert BlitRoundOp.ALIGN     == 4
assert BlitRoundOp.sx        == 0
assert BlitRoundOp.sy        == 4
assert BlitRoundOp.dx        == 8
assert BlitRoundOp.dy        == 12
assert BlitRoundOp.w         == 16
assert BlitRoundOp.h         == 20
assert BlitRoundOp.radius_px == 24
assert BlitRoundOp.mode      == 28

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

// hydro: function lerp_rgb(c0: u32, c1: u32, t: u32): u32
contract lerp_rgb
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function blend_straight_rect(surf: *BlitSurface, x: i32, y: i32, w: i32, h: i32, color_straight_argb: u32)
contract blend_straight_rect
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

// hydro: function vgrad_rect(surf: *BlitSurface, x: i32, y: i32, dims_wh: u32, top_color: u32, bot_color: u32)
contract vgrad_rect
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// hydro: function relative_luminance_u16(rgb: u32): u32
contract relative_luminance_u16
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
    stack_max 16
    stack_net 0
end

// hydro: function contrast_adjust_rgb(fg_rgb: u32, bg_rgb: u32, min_ratio_x100: u32): u32
contract contrast_adjust_rgb
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 112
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

// Internal helper: unsigned 64-bit integer division (returns 0 if den == 0)
contract _blit_udiv64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.ret1, abi.t0, flags
    stack_max 0
    stack_net 0
end

// Internal helper: WCAG 2.1 relative luminance scaled to 0..655350000 (10000 * 65535)
contract _blit_rel_lum_10k
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function blit_surface_validate(surf: *const BlitSurface, avail_bytes: u64): i64
// Overflow-checked surface/stride/address validation (avail_bytes == 0 skips backing-length cap). Returns 0 ok, -1 err.
contract blit_surface_validate
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function premul_px(straight_argb: u32): u32
contract premul_px
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// hydro: function unpremul_px(premul_argb: u32): u32
contract unpremul_px
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function premul_buffer(pixels: *u32, count: u64)
contract premul_buffer
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function blit_copy_opaque(dst: *BlitSurface, src: *const BlitSurface, op: *const BlitCopyOp)
contract blit_copy_opaque
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// hydro: function blit_copy_premul(dst: *BlitSurface, src: *const BlitSurface, op: *const BlitCopyOp)
contract blit_copy_premul
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 144
    stack_net 0
end

// hydro: function blit_scaled_nearest(dst: *BlitSurface, src: *const BlitSurface, op: *const BlitScaleOp)
contract blit_scaled_nearest
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// hydro: function blit_scaled_bilinear_premul(dst: *BlitSurface, src: *const BlitSurface, op: *const BlitScaleOp)
contract blit_scaled_bilinear_premul
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

// hydro: function blit_rounded_clip(dst: *BlitSurface, src: *const BlitSurface, op: *const BlitRoundOp)
contract blit_rounded_clip
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 400
    stack_net 0
end

// Internal helper: exact rounded integer square root of u64
contract _blit_isqrt64_round
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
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

// _blit_udiv64(arg0=num:u64, arg1=den:u64) -> ret0=num/den (0 if den == 0)
_blit_udiv64:
    do
        let num @ abi.arg0, den @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0

        if den == 0 then
            res = 0
            ret
        end
        if_arch aarch64
            udiv @t0, @num, @den
            mov @res, @t0
        elseif_arch x86_64
            mov @res, @num
            xor edx, edx
            div @den
        end
        ret
    end

// lerp_rgb(arg0=c0:u32, arg1=c1:u32, arg2=t:u32) -> ret0=u32
// Exact 8-bit channel interpolation across all 4 channels (A, R, G, B) of 0xAARRGGBB / 0x00RRGGBB.
// t is clamped to 0..255; exact endpoints (t=0 -> c0, t=255 -> c1) and monotonic rounded /255 steps.
lerp_rgb:
    do
        let c0 @ abi.arg0, c1 @ abi.arg1, t @ abi.arg2
        let inv_t @ abi.arg3, acc @ abi.arg4, tmp @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        t:32 := t:32
        if t >u 255 then
            t = 255
        end
        if t == 0 then
            res:32 := c0:32
            ret
        end
        if t == 255 then
            res:32 := c1:32
            ret
        end

        inv_t = 255
        inv_t -= t

        // A lane
        t0 = c0
        t0 >>= 24
        t0 &= 0xff
        t0 *= inv_t
        t1 = c1
        t1 >>= 24
        t1 &= 0xff
        t1 *= t
        t0 += t1
        t0 += 128
        tmp = t0
        tmp >>= 8
        t0 += tmp
        t0 >>= 8
        acc = t0
        acc <<= 24

        // R lane
        t0 = c0
        t0 >>= 16
        t0 &= 0xff
        t0 *= inv_t
        t1 = c1
        t1 >>= 16
        t1 &= 0xff
        t1 *= t
        t0 += t1
        t0 += 128
        tmp = t0
        tmp >>= 8
        t0 += tmp
        t0 >>= 8
        t0 <<= 16
        acc |= t0

        // G lane
        t0 = c0
        t0 >>= 8
        t0 &= 0xff
        t0 *= inv_t
        t1 = c1
        t1 >>= 8
        t1 &= 0xff
        t1 *= t
        t0 += t1
        t0 += 128
        tmp = t0
        tmp >>= 8
        t0 += tmp
        t0 >>= 8
        t0 <<= 8
        acc |= t0

        // B lane
        t0 = c0
        t0 &= 0xff
        t0 *= inv_t
        t1 = c1
        t1 &= 0xff
        t1 *= t
        t0 += t1
        t0 += 128
        tmp = t0
        tmp >>= 8
        t0 += tmp
        t0 >>= 8
        acc |= t0

        res = acc
        ret
    end

// blend_straight_rect(arg0=surf, arg1=x:i32, arg2=y:i32, arg3=w:i32, arg4=h:i32, arg5=color_straight_argb:u32)
// Straight-alpha 0xAARRGGBB rectangle blend; premultiplies once via premul_rgb and delegates to blend_color_rect.
blend_straight_rect:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

        if a0 == 0 then
            ret
        end
        t0 = a5
        t0 >>= 24
        t0 &= 0xff
        if t0 == 0 then
            ret
        end
        if t0 == 255 then
            tail_invoke fill_rect
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            a0 = a5
            a1 = t0
            invoke premul_rgb
            a5 = res
            a0 = sv0
            a1 = sv1
            a2 = sv2
            a3 = sv3
        end
        tail_invoke blend_color_rect
    end

// vgrad_rect(arg0=surf, arg1=x:i32, arg2=y:i32, arg3=dims_wh:u32, arg4=top_color:u32, arg5=bot_color:u32)
// Vertical linear gradient fill (dims_wh = (h << 16) | w), writing interpolated pixels directly like fill_rect.
// Gradient phase t is anchored to unclipped [y, y + h) so clipped rects preserve exact gradient phase.
vgrad_rect:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let row_p @ abi.s0, dy @ abi.s1, y_cnt @ abi.s2, row_c @ abi.s3, x_cnt @ abi.s4, xi @ abi.s5

        if a0 == 0 then
            ret
        end
        t0 = a3
        t0 &= 0xffff
        if t0 == 0 then
            ret
        end
        t1 = a3
        t1 >>= 16
        t1 &= 0xffff
        if t1 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(oy: u64, denom: u64, top_c: u64, bot_c: u64, str_b: u64), align 16
            // Sign-extend x, y to i64
            a1 <<= 32
            a1 >>>= 32
            a2 <<= 32
            a2 >>>= 32
            mem64[stack + frame.oy] = a2

            // Unclipped height - 1 (0 if h == 1)
            row_c = t1
            row_c -= 1
            mem64[stack + frame.denom] = row_c

            a4:32 := a4:32
            mem64[stack + frame.top_c] = a4
            a5:32 := a5:32
            mem64[stack + frame.bot_c] = a5

            // Unclipped [x0, x1) x [y0, y1) in a1, a2, a3, a4
            a3 = a1
            a3 += t0
            a4 = a2
            a4 += t1

            // Clip against [clip_x0, min(clip_x1, width)) x [clip_y0, min(clip_y1, height))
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
                    t0:32 = mem32[a0 + BlitSurface.stride_px]
                    t0 <<= 2
                    mem64[stack + frame.str_b] = t0

                    row_p = a2
                    row_p *= t0
                    t1 = a1
                    t1 <<= 2
                    row_p += t1
                    t1 = mem64[a0 + BlitSurface.pixels]
                    row_p += t1

                    x_cnt = a3
                    x_cnt -= a1
                    y_cnt = a4
                    y_cnt -= a2
                    dy = a2
                    t0 = mem64[stack + frame.oy]
                    dy -= t0

                    while y_cnt ~= 0 do
                        t1 = mem64[stack + frame.denom]
                        if t1 == 0 then
                            a2 = 0
                        else
                            a0 = dy
                            t0 = 255
                            a0 *= t0
                            t0 = t1
                            t0 >>= 1
                            a0 += t0
                            a1 = t1
                            invoke _blit_udiv64
                            a2 = res
                        end
                        a0 = mem64[stack + frame.top_c]
                        a1 = mem64[stack + frame.bot_c]
                        invoke lerp_rgb
                        row_c = res

                        xi = 0
                        while xi <u x_cnt do
                            t1 = xi
                            t1 <<= 2
                            mem32[row_p + t1] = row_c:32
                            xi += 1
                        end

                        t0 = mem64[stack + frame.str_b]
                        row_p += t0
                        dy += 1
                        y_cnt -= 1
                    end
                end
            end
        end
        ret
    end

// _blit_rel_lum_10k(arg0=rgb:u32) -> ret0=u64 (0..655350000)
// Exact WCAG 2.1 relative luminance: 2126*lin[R] + 7152*lin[G] + 722*lin[B] where lin[c] in 0..65535.
_blit_rel_lum_10k:
    do
        let rgb @ abi.arg0, lut @ abi.arg1, acc @ abi.arg2, coef @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        addr.near @lut, _blit_srgb_lin_lut

        // R * 2126
        t0 = rgb
        t0 >>= 16
        t0 &= 0xff
        t0 <<= 1
        t1 = mem16[lut + t0]
        movi @coef, 2126
        t1 *= coef
        acc = t1

        // G * 7152
        t0 = rgb
        t0 >>= 8
        t0 &= 0xff
        t0 <<= 1
        t1 = mem16[lut + t0]
        movi @coef, 7152
        t1 *= coef
        acc += t1

        // B * 722
        t0 = rgb
        t0 &= 0xff
        t0 <<= 1
        t1 = mem16[lut + t0]
        movi @coef, 722
        t1 *= coef
        acc += t1

        res = acc
        ret
    end

// relative_luminance_u16(arg0=rgb:u32) -> ret0=u32 (0..65535)
// Pure integer WCAG 2.1 relative luminance scaled to 0..65535.
relative_luminance_u16:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0

        frame save abi.lr, align 16
            invoke _blit_rel_lum_10k
            t0 = res
            movi @a1, 5000
            t0 += a1
            a0 = t0
            movi @a1, 10000
            invoke _blit_udiv64
        end
        ret
    end

// contrast_adjust_rgb(arg0=fg_rgb:u32, arg1=bg_rgb:u32, arg2=min_ratio_x100:u32) -> ret0=u32
// Pure integer WCAG 2.1 contrast helper. Returns fg_rgb unchanged if contrast ratio >= min_ratio_x100/100;
// otherwise binary-searches minimal lerp_rgb nudge toward white or black, preserving fg_rgb's top alpha byte.
contrast_adjust_rgb:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let fg_24 @ abi.s0, l_bg @ abi.s1, min_r @ abi.s2, target @ abi.s3, lo @ abi.s4, hi @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(fg_orig: u64, fg_alpha: u64, best: u64), align 16
            a0:32 := a0:32
            mem64[stack + frame.fg_orig] = a0
            movi @t0, 0xFF000000
            t1 = a0
            t1 &= t0
            mem64[stack + frame.fg_alpha] = t1
            movi @t0, 0x00FFFFFF
            fg_24 = a0
            fg_24 &= t0
            min_r:32 := a2:32

            // L_bg = _blit_rel_lum_10k(bg_rgb)
            a0:32 := a1:32
            invoke _blit_rel_lum_10k
            l_bg = res

            // L_fg = _blit_rel_lum_10k(fg_24)
            a0 = fg_24
            invoke _blit_rel_lum_10k
            t0 = res
            t1 = l_bg
            if t0 <u t1 then
                a2 = t0
                t0 = t1
                t1 = a2
            end

            // Check (L_hi + 32767500) * 100 >= min_ratio_x100 * (L_lo + 32767500)
            movi @a2, 32767500
            t0 += a2
            t1 += a2
            a2 = 100
            t0 *= a2
            t1 *= min_r

            if t0 >=u t1 then
                res = mem64[stack + frame.fg_orig]
            else
                // Choose white (0x00FFFFFF) if L_bg <= 117392049 (WCAG white/black crossover), else black (0x00000000)
                movi @t0, 117392049
                if l_bg <=u t0 then
                    movi @target, 0x00FFFFFF
                else
                    target = 0
                end

                // Binary search minimal nudge t in 1..255
                lo = 1
                hi = 255
                t0 = 255
                mem64[stack + frame.best] = t0
                while lo <=u hi do
                    a2 = lo
                    a2 += hi
                    a2 >>= 1
                    a0 = fg_24
                    a1 = target
                    invoke lerp_rgb
                    t0 = res
                    a0 = t0
                    invoke _blit_rel_lum_10k
                    t0 = res
                    t1 = l_bg
                    if t0 <u t1 then
                        a2 = t0
                        t0 = t1
                        t1 = a2
                    end
                    movi @a2, 32767500
                    t0 += a2
                    t1 += a2
                    a2 = 100
                    t0 *= a2
                    t1 *= min_r

                    a2 = lo
                    a2 += hi
                    a2 >>= 1
                    if t0 >=u t1 then
                        mem64[stack + frame.best] = a2
                        hi = a2
                        hi -= 1
                    else
                        lo = a2
                        lo += 1
                    end
                end

                a0 = fg_24
                a1 = target
                a2 = mem64[stack + frame.best]
                invoke lerp_rgb
                t1 = res
                t0 = mem64[stack + frame.fg_alpha]
                t1 |= t0
                res = t1
            end
        end
        ret
    end

// _blit_isqrt64_round(arg0=n:u64) -> ret0=round(sqrt(n))
// Exact bit-by-bit integer sqrt (zero division, zero FP) rounded to nearest integer.
_blit_isqrt64_round:
    do
        let rem @ abi.arg0, bit @ abi.arg1, tmp @ abi.arg2
        let root @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        // Preserve original n in t1? Wait: bit-by-bit reduces rem to (n - root^2) directly!
        // Because at loop exit, rem == n - root^2 EXACTLY!
        // So rounding is simply: if rem >u root then root += 1!
        movi @bit, 0x4000000000000000
        while bit >u rem do
            bit >>= 2
        end
        t0 = 0                      // accumulator root (keep in t0 so rem @ arg0 doesn't alias ret0 on aapcs64!)
        while bit ~= 0 do
            tmp := t0
            tmp += bit
            if rem >=u tmp then
                rem -= tmp
                t0 >>= 1
                t0 += bit
            else
                t0 >>= 1
            end
            bit >>= 2
        end
        // rem == n - t0^2; round to nearest integer iff (n - t0^2) > t0
        if rem >u t0 then
            t0 += 1
        end
        root := t0
        ret
    end

// blit_surface_validate(arg0=surf:*const BlitSurface, arg1=avail_bytes:u64) -> ret0=0 ok / -1 err
blit_surface_validate:
    do
        let surf @ abi.arg0, avail @ abi.arg1
        let w @ abi.arg2, h @ abi.arg3, str @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        if surf == 0 then
            res = -1
            ret
        end
        t0 = mem64[surf + BlitSurface.pixels]
        if t0 == 0 then
            res = -1
            ret
        end
        t1 := t0
        t1 &= 3
        if t1 ~= 0 then
            res = -1
            ret
        end

        w:32   = mem32[surf + BlitSurface.width]
        h:32   = mem32[surf + BlitSurface.height]
        str:32 = mem32[surf + BlitSurface.stride_px]
        if w == 0 then
            res = -1
            ret
        end
        if h == 0 then
            res = -1
            ret
        end
        movi @t1, 0x7fffffff
        if w >u t1 then
            res = -1
            ret
        end
        if h >u t1 then
            res = -1
            ret
        end
        if str <u w then
            res = -1
            ret
        end
        // Row byte stride = str * 4 must fit i32 (<= INT32_MAX)
        t1 := str
        t1 <<= 2
        movi @w, 0x7fffffff
        if t1 >u w then
            res = -1
            ret
        end
        w:32 = mem32[surf + BlitSurface.width]
        // Minimum accessible view footprint = ((h - 1) * str + w) * 4
        // Since h <= 2^31-1 and str <= 2^29-1, (h-1)*str + w < 2^60, so * 4 < 2^62 (exact, never overflows u64!)
        t1 := h
        t1 -= 1
        t1 *= str
        t1 += w
        t1 <<= 2
        if avail ~= 0 then
            if t1 >u avail then
                res = -1
                ret
            end
        end
        // Check base + footprint address wrap
        t1 += t0
        if t1 <u t0 then
            res = -1
            ret
        end
        res = 0
        ret
    end

// premul_px(arg0=straight_argb:u32) -> ret0=premul_argb:u32
premul_px:
    do
        let px @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let t0 @ abi.t0
        px:32 := px:32
        t0 := px
        t0 >>= 24
        t0 &= 0xff
        if t0 == 0 then
            res = 0
            ret
        end
        if t0 == 255 then
            res := px
            ret
        end
        a1 := t0
        tail_invoke premul_rgb
    end

// unpremul_px(arg0=premul_argb:u32) -> ret0=straight_argb:u32
// Exact per-lane min(255, (c * 255 + (a >> 1)) / a). Satisfies premul_px(unpremul_px(p)) == p for all valid p.
unpremul_px:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_px @ abi.s0, s_a @ abi.s1, s_half @ abi.s2, s_out @ abi.s3

        a0:32 := a0:32
        t0 := a0
        t0 >>= 24
        t0 &= 0xff
        if t0 == 0 then
            res = 0
            ret
        end
        if t0 == 255 then
            res := a0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_px := a0
            s_a := t0
            s_half := t0
            s_half >>= 1
            s_out := t0
            s_out <<= 24

            // Red channel
            t0 := s_px
            t0 >>= 16
            t0 &= 0xff
            t1 = 255
            t0 *= t1
            t0 += s_half
            a0 := t0
            a1 := s_a
            invoke _blit_udiv64
            if res >u 255 then
                res = 255
            end
            res <<= 16
            s_out |= res

            // Green channel
            t0 := s_px
            t0 >>= 8
            t0 &= 0xff
            t1 = 255
            t0 *= t1
            t0 += s_half
            a0 := t0
            a1 := s_a
            invoke _blit_udiv64
            if res >u 255 then
                res = 255
            end
            res <<= 8
            s_out |= res

            // Blue channel
            t0 := s_px
            t0 &= 0xff
            t1 = 255
            t0 *= t1
            t0 += s_half
            a0 := t0
            a1 := s_a
            invoke _blit_udiv64
            if res >u 255 then
                res = 255
            end
            s_out |= res
            res := s_out
        end
        ret
    end

// premul_buffer(arg0=pixels:*u32, arg1=count:u64)
premul_buffer:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let t0 @ abi.t0
        let s_p @ abi.s0, s_rem @ abi.s1
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_p := a0
            s_rem := a1
            while s_rem ~= 0 do
                a0:32 = mem32[s_p]
                t0 := a0
                t0 >>= 24
                t0 &= 0xff
                if t0 == 0 then
                    mem32[s_p] = t0:32
                elseif t0 ~= 255 then
                    a1 := t0
                    invoke premul_rgb
                    mem32[s_p] = res:32
                end
                s_p += 4
                s_rem -= 1
            end
        end
        ret
    end

// blit_copy_opaque(arg0=dst:*BlitSurface, arg1=src:*const BlitSurface, arg2=op:*const BlitCopyOp)
// Clipped 1:1 opaque surface copy; handles overlapping self-copy/scrolling safely when strides match.
blit_copy_opaque:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, srow @ abi.s1, x_cnt @ abi.s2, y_cnt @ abi.s3, dstr @ abi.s4, sstr @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        if a2 == 0 then
            ret
        end
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(sx: u64, sy: u64, dx: u64, dy: u64, ox0: u64, oy0: u64, ox1: u64, oy1: u64), align 16
            t0 = mem64[a0 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0 = mem64[a1 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end

            // Load op fields (sign-extend sx, sy, dx, dy; zero-extend w, h)
            t0:32 = mem32[a2 + BlitCopyOp.sx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.sx] = t0
            t0:32 = mem32[a2 + BlitCopyOp.sy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.sy] = t0
            t0:32 = mem32[a2 + BlitCopyOp.dx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dx] = t0
            t0:32 = mem32[a2 + BlitCopyOp.dy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dy] = t0

            x_cnt:32 = mem32[a2 + BlitCopyOp.w]
            y_cnt:32 = mem32[a2 + BlitCopyOp.h]
            if x_cnt == 0 then
                goto .ret
            end
            if y_cnt == 0 then
                goto .ret
            end

            // Clip common offset interval [ox0, ox1) x [oy0, oy1) against src bounds & dst clip
            t0 = 0
            mem64[stack + frame.ox0] = t0
            mem64[stack + frame.oy0] = t0
            mem64[stack + frame.ox1] = x_cnt
            mem64[stack + frame.oy1] = y_cnt

            // Source X: sx + ox >= 0  =>  ox >= -sx;  sx + ox <= src.w => ox <= src.w - sx
            t0 = mem64[stack + frame.sx]
            t0 = -t0
            t1 = mem64[stack + frame.ox0]
            if t0 >s t1 then
                mem64[stack + frame.ox0] = t0
            end
            t0:32 = mem32[a1 + BlitSurface.width]
            t1 = mem64[stack + frame.sx]
            t0 -= t1
            t1 = mem64[stack + frame.ox1]
            if t0 <s t1 then
                mem64[stack + frame.ox1] = t0
            end

            // Source Y
            t0 = mem64[stack + frame.sy]
            t0 = -t0
            t1 = mem64[stack + frame.oy0]
            if t0 >s t1 then
                mem64[stack + frame.oy0] = t0
            end
            t0:32 = mem32[a1 + BlitSurface.height]
            t1 = mem64[stack + frame.sy]
            t0 -= t1
            t1 = mem64[stack + frame.oy1]
            if t0 <s t1 then
                mem64[stack + frame.oy1] = t0
            end

            // Dest clip X: [clip_x0, min(clip_x1, dst.w))
            t0:32 = mem32[a0 + BlitSurface.clip_x0]
            t0 <<= 32
            t0 >>>= 32
            t1 = mem64[stack + frame.dx]
            t0 -= t1
            t1 = mem64[stack + frame.ox0]
            if t0 >s t1 then
                mem64[stack + frame.ox0] = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_x1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.width]
            if t0 >s t1 then
                t0 := t1
            end
            t1 = mem64[stack + frame.dx]
            t0 -= t1
            t1 = mem64[stack + frame.ox1]
            if t0 <s t1 then
                mem64[stack + frame.ox1] = t0
            end

            // Dest clip Y: [clip_y0, min(clip_y1, dst.h))
            t0:32 = mem32[a0 + BlitSurface.clip_y0]
            t0 <<= 32
            t0 >>>= 32
            t1 = mem64[stack + frame.dy]
            t0 -= t1
            t1 = mem64[stack + frame.oy0]
            if t0 >s t1 then
                mem64[stack + frame.oy0] = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.height]
            if t0 >s t1 then
                t0 := t1
            end
            t1 = mem64[stack + frame.dy]
            t0 -= t1
            t1 = mem64[stack + frame.oy1]
            if t0 <s t1 then
                mem64[stack + frame.oy1] = t0
            end

            t0 = mem64[stack + frame.ox0]
            t1 = mem64[stack + frame.ox1]
            if t0 >=s t1 then
                goto .ret
            end
            x_cnt := t1
            x_cnt -= t0
            t0 = mem64[stack + frame.oy0]
            t1 = mem64[stack + frame.oy1]
            if t0 >=s t1 then
                goto .ret
            end
            y_cnt := t1
            y_cnt -= t0

            // Compute effective start addresses & byte strides
            dstr:32 = mem32[a0 + BlitSurface.stride_px]
            dstr <<= 2
            sstr:32 = mem32[a1 + BlitSurface.stride_px]
            sstr <<= 2

            drow = mem64[stack + frame.dy]
            t0 = mem64[stack + frame.oy0]
            drow += t0
            drow *= dstr
            t1 = mem64[stack + frame.dx]
            t0 = mem64[stack + frame.ox0]
            t1 += t0
            t1 <<= 2
            drow += t1
            t0 = mem64[a0 + BlitSurface.pixels]
            drow += t0

            srow = mem64[stack + frame.sy]
            t0 = mem64[stack + frame.oy0]
            srow += t0
            srow *= sstr
            t1 = mem64[stack + frame.sx]
            t0 = mem64[stack + frame.ox0]
            t1 += t0
            t1 <<= 2
            srow += t1
            t0 = mem64[a1 + BlitSurface.pixels]
            srow += t0

            // Identical-position opaque self-copy is a no-op
            if dstr == sstr then
                if drow == srow then
                    goto .ret
                end
                if drow >u srow then
                    // Descending address order (safe for vertical/horizontal/diagonal scroll!)
                    t0 := y_cnt
                    t0 -= 1
                    t1 := t0
                    t1 *= dstr
                    drow += t1
                    t1 := t0
                    t1 *= sstr
                    srow += t1
                    while y_cnt ~= 0 do
                        a2 := x_cnt
                        while a2 ~= 0 do
                            a2 -= 1
                            t0 := a2
                            t0 <<= 2
                            t1:32 = mem32[srow + t0]
                            mem32[drow + t0] = t1:32
                        end
                        drow -= dstr
                        srow -= sstr
                        y_cnt -= 1
                    end
                    goto .ret
                end
            end

            // Ascending fast row copy (64-bit 2-pixel pairs + odd pixel tail)
            while y_cnt ~= 0 do
                a2 = 0
                a3 := x_cnt
                a3 >>= 1
                while a3 ~= 0 do
                    t0 := a2
                    t0 <<= 2
                    t1 = mem64[srow + t0]
                    mem64[drow + t0] = t1
                    a2 += 2
                    a3 -= 1
                end
                if a2 <u x_cnt then
                    t0 := a2
                    t0 <<= 2
                    t1:32 = mem32[srow + t0]
                    mem32[drow + t0] = t1:32
                end
                drow += dstr
                srow += sstr
                y_cnt -= 1
            end
        .ret:
        end
        ret
    end

// blit_copy_premul(arg0=dst:*BlitSurface, arg1=src:*const BlitSurface, arg2=op:*const BlitCopyOp)
// Clipped 1:1 premultiplied ARGB8888 source-over blend; safe descending order on overlapping scroll.
blit_copy_premul:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, srow @ abi.s1, x_cnt @ abi.s2, y_cnt @ abi.s3, dstr @ abi.s4, sstr @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        if a2 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(sx: u64, sy: u64, dx: u64, dy: u64, ox0: u64, oy0: u64, ox1: u64, oy1: u64, xi: u64), align 16
            t0 = mem64[a0 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0 = mem64[a1 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end

            t0:32 = mem32[a2 + BlitCopyOp.sx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.sx] = t0
            t0:32 = mem32[a2 + BlitCopyOp.sy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.sy] = t0
            t0:32 = mem32[a2 + BlitCopyOp.dx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dx] = t0
            t0:32 = mem32[a2 + BlitCopyOp.dy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dy] = t0

            x_cnt:32 = mem32[a2 + BlitCopyOp.w]
            y_cnt:32 = mem32[a2 + BlitCopyOp.h]
            if x_cnt == 0 then
                goto .ret
            end
            if y_cnt == 0 then
                goto .ret
            end

            t0 = 0
            mem64[stack + frame.ox0] = t0
            mem64[stack + frame.oy0] = t0
            mem64[stack + frame.ox1] = x_cnt
            mem64[stack + frame.oy1] = y_cnt

            t0 = mem64[stack + frame.sx]
            t0 = -t0
            t1 = mem64[stack + frame.ox0]
            if t0 >s t1 then
                mem64[stack + frame.ox0] = t0
            end
            t0:32 = mem32[a1 + BlitSurface.width]
            t1 = mem64[stack + frame.sx]
            t0 -= t1
            t1 = mem64[stack + frame.ox1]
            if t0 <s t1 then
                mem64[stack + frame.ox1] = t0
            end

            t0 = mem64[stack + frame.sy]
            t0 = -t0
            t1 = mem64[stack + frame.oy0]
            if t0 >s t1 then
                mem64[stack + frame.oy0] = t0
            end
            t0:32 = mem32[a1 + BlitSurface.height]
            t1 = mem64[stack + frame.sy]
            t0 -= t1
            t1 = mem64[stack + frame.oy1]
            if t0 <s t1 then
                mem64[stack + frame.oy1] = t0
            end

            t0:32 = mem32[a0 + BlitSurface.clip_x0]
            t0 <<= 32
            t0 >>>= 32
            t1 = mem64[stack + frame.dx]
            t0 -= t1
            t1 = mem64[stack + frame.ox0]
            if t0 >s t1 then
                mem64[stack + frame.ox0] = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_x1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.width]
            if t0 >s t1 then
                t0 := t1
            end
            t1 = mem64[stack + frame.dx]
            t0 -= t1
            t1 = mem64[stack + frame.ox1]
            if t0 <s t1 then
                mem64[stack + frame.ox1] = t0
            end

            t0:32 = mem32[a0 + BlitSurface.clip_y0]
            t0 <<= 32
            t0 >>>= 32
            t1 = mem64[stack + frame.dy]
            t0 -= t1
            t1 = mem64[stack + frame.oy0]
            if t0 >s t1 then
                mem64[stack + frame.oy0] = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.height]
            if t0 >s t1 then
                t0 := t1
            end
            t1 = mem64[stack + frame.dy]
            t0 -= t1
            t1 = mem64[stack + frame.oy1]
            if t0 <s t1 then
                mem64[stack + frame.oy1] = t0
            end

            t0 = mem64[stack + frame.ox0]
            t1 = mem64[stack + frame.ox1]
            if t0 >=s t1 then
                goto .ret
            end
            x_cnt := t1
            x_cnt -= t0
            t0 = mem64[stack + frame.oy0]
            t1 = mem64[stack + frame.oy1]
            if t0 >=s t1 then
                goto .ret
            end
            y_cnt := t1
            y_cnt -= t0

            dstr:32 = mem32[a0 + BlitSurface.stride_px]
            dstr <<= 2
            sstr:32 = mem32[a1 + BlitSurface.stride_px]
            sstr <<= 2

            drow = mem64[stack + frame.dy]
            t0 = mem64[stack + frame.oy0]
            drow += t0
            drow *= dstr
            t1 = mem64[stack + frame.dx]
            t0 = mem64[stack + frame.ox0]
            t1 += t0
            t1 <<= 2
            drow += t1
            t0 = mem64[a0 + BlitSurface.pixels]
            drow += t0

            srow = mem64[stack + frame.sy]
            t0 = mem64[stack + frame.oy0]
            srow += t0
            srow *= sstr
            t1 = mem64[stack + frame.sx]
            t0 = mem64[stack + frame.ox0]
            t1 += t0
            t1 <<= 2
            srow += t1
            t0 = mem64[a1 + BlitSurface.pixels]
            srow += t0

            if dstr == sstr then
                if drow >u srow then
                    // Descending traversal for overlapping self-scroll
                    t0 := y_cnt
                    t0 -= 1
                    t1 := t0
                    t1 *= dstr
                    drow += t1
                    t1 := t0
                    t1 *= sstr
                    srow += t1
                    while y_cnt ~= 0 do
                        mem64[stack + frame.xi] = x_cnt
                    .desc_x:
                        t0 = mem64[stack + frame.xi]
                        if t0 == 0 then
                            goto .desc_next
                        end
                        t0 -= 1
                        mem64[stack + frame.xi] = t0
                        t0 <<= 2
                        a1:32 = mem32[srow + t0]
                        t1 := a1
                        t1 >>= 24
                        t1 &= 0xff
                        if t1 ~= 0 then
                            if t1 == 255 then
                                mem32[drow + t0] = a1:32
                            else
                                a0:32 = mem32[drow + t0]
                                invoke blend_over
                                t0 = mem64[stack + frame.xi]
                                t0 <<= 2
                                mem32[drow + t0] = res:32
                            end
                        end
                        goto .desc_x
                    .desc_next:
                        drow -= dstr
                        srow -= sstr
                        y_cnt -= 1
                    end
                    goto .ret
                end
            end

            // Ascending premul src-over
            while y_cnt ~= 0 do
                t0 = 0
                mem64[stack + frame.xi] = t0
            .asc_x:
                t0 = mem64[stack + frame.xi]
                if t0 >=u x_cnt then
                    goto .asc_next
                end
                t0 <<= 2
                a1:32 = mem32[srow + t0]
                t1 := a1
                t1 >>= 24
                t1 &= 0xff
                if t1 ~= 0 then
                    if t1 == 255 then
                        mem32[drow + t0] = a1:32
                    else
                        a0:32 = mem32[drow + t0]
                        invoke blend_over
                        t0 = mem64[stack + frame.xi]
                        t0 <<= 2
                        mem32[drow + t0] = res:32
                    end
                end
                t0 = mem64[stack + frame.xi]
                t0 += 1
                mem64[stack + frame.xi] = t0
                goto .asc_x
            .asc_next:
                drow += dstr
                srow += sstr
                y_cnt -= 1
            end
        .ret:
        end
        ret
    end

// blit_scaled_nearest(arg0=dst:*BlitSurface, arg1=src:*const BlitSurface, arg2=op:*const BlitScaleOp)
// Exact rational pixel-center nearest-neighbor scaled blit (tile-invariant, zero per-pixel division!).
// Source rect [sx, sx+sw) x [sy, sy+sh) must lie wholly within src surface bounds.
blit_scaled_nearest:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, srow @ abi.s1, qx @ abi.s2, rx @ abi.s3, x_cnt @ abi.s4, y_cnt @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        if a2 == 0 then
            ret
        end
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(sx: u64, sy: u64, sw: u64, sh: u64, dx: u64, dy: u64, dw: u64, dh: u64, cx0: u64, cy0: u64, dstr: u64, sstr: u64, spix: u64, qy: u64, ry: u64, sqy: u64, sry: u64, dy2: u64, qx0: u64, rx0: u64, sqx: u64, srx: u64, dx2: u64), align 16
            t0 = mem64[a0 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0 = mem64[a1 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.spix] = t0

            // Load & validate source rect wholly within src bounds
            t0:32 = mem32[a2 + BlitScaleOp.sx]
            t0 <<= 32
            t0 >>>= 32
            if t0 <s 0 then
                goto .ret
            end
            mem64[stack + frame.sx] = t0
            t1:32 = mem32[a2 + BlitScaleOp.sw]
            if t1 == 0 then
                goto .ret
            end
            mem64[stack + frame.sw] = t1
            t0 += t1
            t1:32 = mem32[a1 + BlitSurface.width]
            if t0 >u t1 then
                goto .ret
            end

            t0:32 = mem32[a2 + BlitScaleOp.sy]
            t0 <<= 32
            t0 >>>= 32
            if t0 <s 0 then
                goto .ret
            end
            mem64[stack + frame.sy] = t0
            t1:32 = mem32[a2 + BlitScaleOp.sh]
            if t1 == 0 then
                goto .ret
            end
            mem64[stack + frame.sh] = t1
            t0 += t1
            t1:32 = mem32[a1 + BlitSurface.height]
            if t0 >u t1 then
                goto .ret
            end

            // Load dest rect
            t0:32 = mem32[a2 + BlitScaleOp.dx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dx] = t0
            t0:32 = mem32[a2 + BlitScaleOp.dy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dy] = t0
            t0:32 = mem32[a2 + BlitScaleOp.dw]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.dw] = t0
            t0:32 = mem32[a2 + BlitScaleOp.dh]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.dh] = t0

            // Clip [dx, dx+dw) x [dy, dy+dh) against dst effective clip
            a3 = mem64[stack + frame.dx]
            a4 = mem64[stack + frame.dw]
            a4 += a3                // cx1
            t0:32 = mem32[a0 + BlitSurface.clip_x0]
            t0 <<= 32
            t0 >>>= 32
            if a3 <s t0 then
                a3 := t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_x1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.width]
            if t0 >s t1 then
                t0 := t1
            end
            if a4 >s t0 then
                a4 := t0
            end
            if a3 >=s a4 then
                goto .ret
            end
            mem64[stack + frame.cx0] = a3
            x_cnt := a4
            x_cnt -= a3

            a3 = mem64[stack + frame.dy]
            a4 = mem64[stack + frame.dh]
            a4 += a3                // cy1
            t0:32 = mem32[a0 + BlitSurface.clip_y0]
            t0 <<= 32
            t0 >>>= 32
            if a3 <s t0 then
                a3 := t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.height]
            if t0 >s t1 then
                t0 := t1
            end
            if a4 >s t0 then
                a4 := t0
            end
            if a3 >=s a4 then
                goto .ret
            end
            mem64[stack + frame.cy0] = a3
            y_cnt := a4
            y_cnt -= a3

            // Strides and initial destination pointer
            t0:32 = mem32[a0 + BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            t1:32 = mem32[a1 + BlitSurface.stride_px]
            t1 <<= 2
            mem64[stack + frame.sstr] = t1

            drow = mem64[stack + frame.cy0]
            drow *= t0
            t1 = mem64[stack + frame.cx0]
            t1 <<= 2
            drow += t1
            t1 = mem64[a0 + BlitSurface.pixels]
            drow += t1

            // Seed exact Y rational DDA: N_y0 = (2*(cy0-dy)+1)*sh, D_y = 2*dh
            t0 = mem64[stack + frame.dh]
            t0 <<= 1
            mem64[stack + frame.dy2] = t0
            qx = mem64[stack + frame.cy0]
            t1 = mem64[stack + frame.dy]
            qx -= t1
            qx <<= 1
            qx += 1
            t1 = mem64[stack + frame.sh]
            qx *= t1
            rx := t0
            if_arch aarch64
                udiv @t0, @qx, @rx
                msub @t1, @t0, @rx, @qx
            elseif_arch x86
                mov  rax, @qx
                xor  edx, edx
                div  @rx
                mov  @t0, rax
                mov  @t1, rdx
            end
            mem64[stack + frame.qy] = t0
            mem64[stack + frame.ry] = t1

            // Y step: divmod(2*sh, 2*dh)
            qx = mem64[stack + frame.sh]
            qx <<= 1
            if_arch aarch64
                udiv @t0, @qx, @rx
                msub @t1, @t0, @rx, @qx
            elseif_arch x86
                mov  rax, @qx
                xor  edx, edx
                div  @rx
                mov  @t0, rax
                mov  @t1, rdx
            end
            mem64[stack + frame.sqy] = t0
            mem64[stack + frame.sry] = t1

            // Seed exact X rational DDA: N_x0 = (2*(cx0-dx)+1)*sw, D_x = 2*dw
            t0 = mem64[stack + frame.dw]
            t0 <<= 1
            mem64[stack + frame.dx2] = t0
            qx = mem64[stack + frame.cx0]
            t1 = mem64[stack + frame.dx]
            qx -= t1
            qx <<= 1
            qx += 1
            t1 = mem64[stack + frame.sw]
            qx *= t1
            rx := t0
            if_arch aarch64
                udiv @t0, @qx, @rx
                msub @t1, @t0, @rx, @qx
            elseif_arch x86
                mov  rax, @qx
                xor  edx, edx
                div  @rx
                mov  @t0, rax
                mov  @t1, rdx
            end
            mem64[stack + frame.qx0] = t0
            mem64[stack + frame.rx0] = t1

            // X step: divmod(2*sw, 2*dw)
            qx = mem64[stack + frame.sw]
            qx <<= 1
            if_arch aarch64
                udiv @t0, @qx, @rx
                msub @t1, @t0, @rx, @qx
            elseif_arch x86
                mov  rax, @qx
                xor  edx, edx
                div  @rx
                mov  @t0, rax
                mov  @t1, rdx
            end
            mem64[stack + frame.sqx] = t0
            mem64[stack + frame.srx] = t1

            // Inner division-free DDA scanline loop
            while y_cnt ~= 0 do
                // srow = spix + (sy + qy) * sstr + sx * 4
                srow = mem64[stack + frame.sy]
                t0 = mem64[stack + frame.qy]
                srow += t0
                t0 = mem64[stack + frame.sstr]
                srow *= t0
                t0 = mem64[stack + frame.sx]
                t0 <<= 2
                srow += t0
                t0 = mem64[stack + frame.spix]
                srow += t0

                qx = mem64[stack + frame.qx0]
                rx = mem64[stack + frame.rx0]
                a3 = mem64[stack + frame.sqx]
                a4 = mem64[stack + frame.srx]
                a5 = mem64[stack + frame.dx2]
                a2 = 0
                while a2 <u x_cnt do
                    t0 := qx
                    t0 <<= 2
                    t1:32 = mem32[srow + t0]
                    t0 := a2
                    t0 <<= 2
                    mem32[drow + t0] = t1:32
                    qx += a3
                    rx += a4
                    if rx >=u a5 then
                        rx -= a5
                        qx += 1
                    end
                    a2 += 1
                end

                t0 = mem64[stack + frame.dstr]
                drow += t0
                t0 = mem64[stack + frame.qy]
                t1 = mem64[stack + frame.sqy]
                t0 += t1
                a3 = mem64[stack + frame.ry]
                a4 = mem64[stack + frame.sry]
                a3 += a4
                a5 = mem64[stack + frame.dy2]
                if a3 >=u a5 then
                    a3 -= a5
                    t0 += 1
                end
                mem64[stack + frame.qy] = t0
                mem64[stack + frame.ry] = a3
                y_cnt -= 1
            end
        .ret:
        end
        ret
    end

// blit_scaled_bilinear_premul(arg0=dst:*BlitSurface, arg1=src:*const BlitSurface, arg2=op:*const BlitScaleOp)
// Exact rational Q16 center-mapped bilinear premultiplied ARGB8888 scaled source-over blitter.
// Single final rounding with 0..256 weights preserves constant colors bit-exact and premul invariant RGB <= A.
blit_scaled_bilinear_premul:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, srow0 @ abi.s1, srow1 @ abi.s2, qu @ abi.s3, ru @ abi.s4, xi @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        if a2 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(sx: u64, sy: u64, sw: u64, sh: u64, dx: u64, dy: u64, dw: u64, dh: u64, cx0: u64, cy0: u64, x_cnt: u64, y_cnt: u64, dstr: u64, sstr: u64, spix: u64, qu0: u64, ru0: u64, squ: u64, sru: u64, dx2: u64, qv: u64, rv: u64, sqv: u64, srv: u64, dy2: u64, umax: u64, vmax: u64, fy: u64, ify: u64, c00: u64, c10: u64, c01: u64, c11: u64, fx: u64, ifx: u64), align 16
            t0 = mem64[a0 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0 = mem64[a1 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.spix] = t0

            // Validate source rect wholly within src surface
            t0:32 = mem32[a2 + BlitScaleOp.sx]
            t0 <<= 32
            t0 >>>= 32
            if t0 <s 0 then
                goto .ret
            end
            mem64[stack + frame.sx] = t0
            t1:32 = mem32[a2 + BlitScaleOp.sw]
            if t1 == 0 then
                goto .ret
            end
            mem64[stack + frame.sw] = t1
            t0 += t1
            t1:32 = mem32[a1 + BlitSurface.width]
            if t0 >u t1 then
                goto .ret
            end

            t0:32 = mem32[a2 + BlitScaleOp.sy]
            t0 <<= 32
            t0 >>>= 32
            if t0 <s 0 then
                goto .ret
            end
            mem64[stack + frame.sy] = t0
            t1:32 = mem32[a2 + BlitScaleOp.sh]
            if t1 == 0 then
                goto .ret
            end
            mem64[stack + frame.sh] = t1
            t0 += t1
            t1:32 = mem32[a1 + BlitSurface.height]
            if t0 >u t1 then
                goto .ret
            end

            t0:32 = mem32[a2 + BlitScaleOp.dx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dx] = t0
            t0:32 = mem32[a2 + BlitScaleOp.dy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dy] = t0
            t0:32 = mem32[a2 + BlitScaleOp.dw]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.dw] = t0
            t0:32 = mem32[a2 + BlitScaleOp.dh]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.dh] = t0

            // Clip destination rect against dst effective clip
            a3 = mem64[stack + frame.dx]
            a4 = mem64[stack + frame.dw]
            a4 += a3
            t0:32 = mem32[a0 + BlitSurface.clip_x0]
            t0 <<= 32
            t0 >>>= 32
            if a3 <s t0 then
                a3 := t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_x1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.width]
            if t0 >s t1 then
                t0 := t1
            end
            if a4 >s t0 then
                a4 := t0
            end
            if a3 >=s a4 then
                goto .ret
            end
            mem64[stack + frame.cx0] = a3
            a4 -= a3
            mem64[stack + frame.x_cnt] = a4

            a3 = mem64[stack + frame.dy]
            a4 = mem64[stack + frame.dh]
            a4 += a3
            t0:32 = mem32[a0 + BlitSurface.clip_y0]
            t0 <<= 32
            t0 >>>= 32
            if a3 <s t0 then
                a3 := t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.height]
            if t0 >s t1 then
                t0 := t1
            end
            if a4 >s t0 then
                a4 := t0
            end
            if a3 >=s a4 then
                goto .ret
            end
            mem64[stack + frame.cy0] = a3
            a4 -= a3
            mem64[stack + frame.y_cnt] = a4

            t0:32 = mem32[a0 + BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            t1:32 = mem32[a1 + BlitSurface.stride_px]
            t1 <<= 2
            mem64[stack + frame.sstr] = t1

            drow = mem64[stack + frame.cy0]
            drow *= t0
            t1 = mem64[stack + frame.cx0]
            t1 <<= 2
            drow += t1
            t1 = mem64[a0 + BlitSurface.pixels]
            drow += t1

            t0 = mem64[stack + frame.sw]
            t0 -= 1
            t0 <<= 16
            mem64[stack + frame.umax] = t0
            t0 = mem64[stack + frame.sh]
            t0 -= 1
            t0 <<= 16
            mem64[stack + frame.vmax] = t0

            // Exact Q16 rational DDA seed for X:
            // First divmod((2*(cx0-dx)+1)*sw, 2*dw) -> (q_int, r_int)
            // Then divmod(r_int << 16, 2*dw) -> (q_frac, ru0); qu0 = (q_int << 16) + q_frac
            srow0 = mem64[stack + frame.dw]
            srow0 <<= 1
            mem64[stack + frame.dx2] = srow0
            qu = mem64[stack + frame.cx0]
            t0 = mem64[stack + frame.dx]
            qu -= t0
            qu <<= 1
            qu += 1
            t0 = mem64[stack + frame.sw]
            qu *= t0
            if_arch aarch64
                udiv @t0, @qu, @srow0
                msub @t1, @t0, @srow0, @qu
            elseif_arch x86
                mov  rax, @qu
                xor  edx, edx
                div  @srow0
                mov  @t0, rax
                mov  @t1, rdx
            end
            srow1 := t0
            srow1 <<= 16
            qu := t1
            qu <<= 16
            if_arch aarch64
                udiv @t0, @qu, @srow0
                msub @t1, @t0, @srow0, @qu
            elseif_arch x86
                mov  rax, @qu
                xor  edx, edx
                div  @srow0
                mov  @t0, rax
                mov  @t1, rdx
            end
            srow1 += t0
            mem64[stack + frame.qu0] = srow1
            mem64[stack + frame.ru0] = t1

            // X Q16 step: divmod(2*sw << 16, 2*dw)
            qu = mem64[stack + frame.sw]
            qu <<= 17
            if_arch aarch64
                udiv @t0, @qu, @srow0
                msub @t1, @t0, @srow0, @qu
            elseif_arch x86
                mov  rax, @qu
                xor  edx, edx
                div  @srow0
                mov  @t0, rax
                mov  @t1, rdx
            end
            mem64[stack + frame.squ] = t0
            mem64[stack + frame.sru] = t1

            // Exact Q16 rational DDA seed for Y
            srow0 = mem64[stack + frame.dh]
            srow0 <<= 1
            mem64[stack + frame.dy2] = srow0
            qu = mem64[stack + frame.cy0]
            t0 = mem64[stack + frame.dy]
            qu -= t0
            qu <<= 1
            qu += 1
            t0 = mem64[stack + frame.sh]
            qu *= t0
            if_arch aarch64
                udiv @t0, @qu, @srow0
                msub @t1, @t0, @srow0, @qu
            elseif_arch x86
                mov  rax, @qu
                xor  edx, edx
                div  @srow0
                mov  @t0, rax
                mov  @t1, rdx
            end
            srow1 := t0
            srow1 <<= 16
            qu := t1
            qu <<= 16
            if_arch aarch64
                udiv @t0, @qu, @srow0
                msub @t1, @t0, @srow0, @qu
            elseif_arch x86
                mov  rax, @qu
                xor  edx, edx
                div  @srow0
                mov  @t0, rax
                mov  @t1, rdx
            end
            srow1 += t0
            mem64[stack + frame.qv] = srow1
            mem64[stack + frame.rv] = t1

            // Y Q16 step: divmod(2*sh << 16, 2*dh)
            qu = mem64[stack + frame.sh]
            qu <<= 17
            if_arch aarch64
                udiv @t0, @qu, @srow0
                msub @t1, @t0, @srow0, @qu
            elseif_arch x86
                mov  rax, @qu
                xor  edx, edx
                div  @srow0
                mov  @t0, rax
                mov  @t1, rdx
            end
            mem64[stack + frame.sqv] = t0
            mem64[stack + frame.srv] = t1

            // Scanline loop
        .y_loop:
            t0 = mem64[stack + frame.y_cnt]
            if t0 == 0 then
                goto .ret
            end

            // Clamp v = qv - 32768 to [0, vmax]
            t0 = mem64[stack + frame.qv]
            movi @t1, 32768
            t0 -= t1
            if t0 <s 0 then
                t0 = 0
            end
            t1 = mem64[stack + frame.vmax]
            if t0 >s t1 then
                t0 := t1
            end
            a3 := t0
            a3 >>= 8
            a3 &= 255
            mem64[stack + frame.fy] = a3
            a4 = 256
            a4 -= a3
            mem64[stack + frame.ify] = a4

            // y0 = sy + (v >> 16); y1 = min(y0 + 1, sy + sh - 1)
            t0 >>= 16
            a3 = mem64[stack + frame.sy]
            t0 += a3
            a4 := t0
            a4 += 1
            t1 = mem64[stack + frame.sh]
            t1 += a3
            t1 -= 1
            if a4 >u t1 then
                a4 := t1
            end

            t1 = mem64[stack + frame.sstr]
            a5 = mem64[stack + frame.spix]
            a3 = mem64[stack + frame.sx]
            a3 <<= 2
            a5 += a3
            srow0 := t0
            srow0 *= t1
            srow0 += a5
            srow1 := a4
            srow1 *= t1
            srow1 += a5

            qu = mem64[stack + frame.qu0]
            ru = mem64[stack + frame.ru0]
            xi = 0
        .x_loop:
            t0 = mem64[stack + frame.x_cnt]
            if xi >=u t0 then
                goto .y_next
            end

            // Clamp u = qu - 32768 to [0, umax]
            t0 := qu
            movi @t1, 32768
            t0 -= t1
            if t0 <s 0 then
                t0 = 0
            end
            t1 = mem64[stack + frame.umax]
            if t0 >s t1 then
                t0 := t1
            end
            a3 := t0
            a3 >>= 8
            a3 &= 255
            mem64[stack + frame.fx] = a3
            a4 = 256
            a4 -= a3
            mem64[stack + frame.ifx] = a4

            // x0 = u >> 16; x1 = min(x0 + 1, sw - 1) (relative to sx because srow0/srow1 already include sx*4!)
            t0 >>= 16
            a3 := t0
            a3 += 1
            t1 = mem64[stack + frame.sw]
            t1 -= 1
            if a3 >u t1 then
                a3 := t1
            end
            t0 <<= 2
            a3 <<= 2
            a4:32 = mem32[srow0 + t0]
            mem64[stack + frame.c00] = a4
            a5:32 = mem32[srow0 + a3]
            mem64[stack + frame.c10] = a5
            a4:32 = mem32[srow1 + t0]
            mem64[stack + frame.c01] = a4
            a5:32 = mem32[srow1 + a3]
            mem64[stack + frame.c11] = a5

            // Fast skip if all 4 taps are fully transparent (alpha == 0)
            t0 = mem64[stack + frame.c00]
            t1 = mem64[stack + frame.c10]
            t0 |= t1
            t1 = mem64[stack + frame.c01]
            t0 |= t1
            t1 = mem64[stack + frame.c11]
            t0 |= t1
            t0 >>= 24
            t0 &= 0xff
            if t0 == 0 then
                goto .x_adv
            end

            // Single-rounding 0..256 premultiplied bilinear filter across all 4 lanes (B, G, R, A)
            // Lane 0: Blue (shift 0)
            a2 = mem64[stack + frame.ifx]
            a3 = mem64[stack + frame.fx]
            t0 = mem64[stack + frame.c00]
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c10]
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.ify]
            t0 *= t1
            a4 := t0
            t0 = mem64[stack + frame.c01]
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c11]
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.fy]
            t0 *= t1
            a4 += t0
            movi @t0, 32768
            a4 += t0
            a4 >>= 16
            a5 := a4                // accumulate filtered ARGB in a5

            // Lane 1: Green (shift 8)
            t0 = mem64[stack + frame.c00]
            t0 >>= 8
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c10]
            t1 >>= 8
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.ify]
            t0 *= t1
            a4 := t0
            t0 = mem64[stack + frame.c01]
            t0 >>= 8
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c11]
            t1 >>= 8
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.fy]
            t0 *= t1
            a4 += t0
            movi @t0, 32768
            a4 += t0
            a4 >>= 16
            a4 <<= 8
            a5 |= a4

            // Lane 2: Red (shift 16)
            t0 = mem64[stack + frame.c00]
            t0 >>= 16
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c10]
            t1 >>= 16
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.ify]
            t0 *= t1
            a4 := t0
            t0 = mem64[stack + frame.c01]
            t0 >>= 16
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c11]
            t1 >>= 16
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.fy]
            t0 *= t1
            a4 += t0
            movi @t0, 32768
            a4 += t0
            a4 >>= 16
            a4 <<= 16
            a5 |= a4

            // Lane 3: Alpha (shift 24)
            t0 = mem64[stack + frame.c00]
            t0 >>= 24
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c10]
            t1 >>= 24
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.ify]
            t0 *= t1
            a4 := t0
            t0 = mem64[stack + frame.c01]
            t0 >>= 24
            t0 &= 0xff
            t0 *= a2
            t1 = mem64[stack + frame.c11]
            t1 >>= 24
            t1 &= 0xff
            t1 *= a3
            t0 += t1
            t1 = mem64[stack + frame.fy]
            t0 *= t1
            a4 += t0
            movi @t0, 32768
            a4 += t0
            a4 >>= 16
            if a4 ~= 0 then
                t1 := a4
                t1 <<= 24
                a5 |= t1
                t0 := xi
                t0 <<= 2
                if a4 == 255 then
                    mem32[drow + t0] = a5:32
                else
                    a0:32 = mem32[drow + t0]
                    a1 := a5
                    invoke blend_over
                    t0 := xi
                    t0 <<= 2
                    mem32[drow + t0] = res:32
                end
            end

        .x_adv:
            t0 = mem64[stack + frame.squ]
            qu += t0
            t0 = mem64[stack + frame.sru]
            ru += t0
            t1 = mem64[stack + frame.dx2]
            if ru >=u t1 then
                ru -= t1
                qu += 1
            end
            xi += 1
            goto .x_loop

        .y_next:
            t0 = mem64[stack + frame.dstr]
            drow += t0
            t0 = mem64[stack + frame.qv]
            t1 = mem64[stack + frame.sqv]
            t0 += t1
            a3 = mem64[stack + frame.rv]
            a4 = mem64[stack + frame.srv]
            a3 += a4
            a5 = mem64[stack + frame.dy2]
            if a3 >=u a5 then
                a3 -= a5
                t0 += 1
            end
            mem64[stack + frame.qv] = t0
            mem64[stack + frame.rv] = a3
            t0 = mem64[stack + frame.y_cnt]
            t0 -= 1
            mem64[stack + frame.y_cnt] = t0
            goto .y_loop
        .ret:
        end
        ret
    end

// blit_rounded_clip(arg0=dst:*BlitSurface, arg1=src:*const BlitSurface, arg2=op:*const BlitRoundOp)
// Clipped surface-to-surface blit with AA rounded-corner mask anchored to unclipped destination rect.
// Interior rows and middle spans stay on fast row copy/premul paths; only r x r corner pixels evaluate SDF AA.
blit_rounded_clip:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, srow @ abi.s1, oy @ abi.s2, ox @ abi.s3, r_px @ abi.s4, mode @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        if a2 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cp: u8[24], sx: u64, sy: u64, dx: u64, dy: u64, w: u64, h: u64, ox0: u64, oy0: u64, ox1: u64, oy1: u64, dstr: u64, sstr: u64, r16: u64, w_m_r: u64, h_m_r: u64, qy: u64, qy2: u64, mid_hi: u64, spx: u64), align 16
            t0 = mem64[a0 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0 = mem64[a1 + BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end

            t0:32 = mem32[a2 + BlitRoundOp.w]
            t1:32 = mem32[a2 + BlitRoundOp.h]
            if t0 == 0 then
                goto .ret
            end
            if t1 == 0 then
                goto .ret
            end
            mem64[stack + frame.w] = t0
            mem64[stack + frame.h] = t1

            // Clamp radius <= min(w, h) / 2
            r_px:32 = mem32[a2 + BlitRoundOp.radius_px]
            a3 := t0
            if t1 <u a3 then
                a3 := t1
            end
            a3 >>= 1
            if r_px >u a3 then
                r_px := a3
            end
            mode:32 = mem32[a2 + BlitRoundOp.mode]

            // Radius 0 -> dispatch directly to fast unmasked copy/premul
            if r_px == 0 then
                addr_stack @a3, frame.cp
                t0:32 = mem32[a2 + BlitRoundOp.sx]
                mem32[a3 + BlitCopyOp.sx] = t0:32
                t0:32 = mem32[a2 + BlitRoundOp.sy]
                mem32[a3 + BlitCopyOp.sy] = t0:32
                t0:32 = mem32[a2 + BlitRoundOp.dx]
                mem32[a3 + BlitCopyOp.dx] = t0:32
                t0:32 = mem32[a2 + BlitRoundOp.dy]
                mem32[a3 + BlitCopyOp.dy] = t0:32
                t0:32 = mem32[a2 + BlitRoundOp.w]
                mem32[a3 + BlitCopyOp.w] = t0:32
                t0:32 = mem32[a2 + BlitRoundOp.h]
                mem32[a3 + BlitCopyOp.h] = t0:32
                a2 := a3
                if mode == BLIT_MODE_OPAQUE then
                    invoke blit_copy_opaque
                else
                    invoke blit_copy_premul
                end
                goto .ret
            end

            // Load coordinates and clip common offset interval [ox0, ox1) x [oy0, oy1)
            t0:32 = mem32[a2 + BlitRoundOp.sx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.sx] = t0
            t0:32 = mem32[a2 + BlitRoundOp.sy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.sy] = t0
            t0:32 = mem32[a2 + BlitRoundOp.dx]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dx] = t0
            t0:32 = mem32[a2 + BlitRoundOp.dy]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.dy] = t0

            t0 = 0
            mem64[stack + frame.ox0] = t0
            mem64[stack + frame.oy0] = t0
            t0 = mem64[stack + frame.w]
            mem64[stack + frame.ox1] = t0
            t0 = mem64[stack + frame.h]
            mem64[stack + frame.oy1] = t0

            t0 = mem64[stack + frame.sx]
            t0 = -t0
            t1 = mem64[stack + frame.ox0]
            if t0 >s t1 then
                mem64[stack + frame.ox0] = t0
            end
            t0:32 = mem32[a1 + BlitSurface.width]
            t1 = mem64[stack + frame.sx]
            t0 -= t1
            t1 = mem64[stack + frame.ox1]
            if t0 <s t1 then
                mem64[stack + frame.ox1] = t0
            end

            t0 = mem64[stack + frame.sy]
            t0 = -t0
            t1 = mem64[stack + frame.oy0]
            if t0 >s t1 then
                mem64[stack + frame.oy0] = t0
            end
            t0:32 = mem32[a1 + BlitSurface.height]
            t1 = mem64[stack + frame.sy]
            t0 -= t1
            t1 = mem64[stack + frame.oy1]
            if t0 <s t1 then
                mem64[stack + frame.oy1] = t0
            end

            t0:32 = mem32[a0 + BlitSurface.clip_x0]
            t0 <<= 32
            t0 >>>= 32
            t1 = mem64[stack + frame.dx]
            t0 -= t1
            t1 = mem64[stack + frame.ox0]
            if t0 >s t1 then
                mem64[stack + frame.ox0] = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_x1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.width]
            if t0 >s t1 then
                t0 := t1
            end
            t1 = mem64[stack + frame.dx]
            t0 -= t1
            t1 = mem64[stack + frame.ox1]
            if t0 <s t1 then
                mem64[stack + frame.ox1] = t0
            end

            t0:32 = mem32[a0 + BlitSurface.clip_y0]
            t0 <<= 32
            t0 >>>= 32
            t1 = mem64[stack + frame.dy]
            t0 -= t1
            t1 = mem64[stack + frame.oy0]
            if t0 >s t1 then
                mem64[stack + frame.oy0] = t0
            end
            t0:32 = mem32[a0 + BlitSurface.clip_y1]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a0 + BlitSurface.height]
            if t0 >s t1 then
                t0 := t1
            end
            t1 = mem64[stack + frame.dy]
            t0 -= t1
            t1 = mem64[stack + frame.oy1]
            if t0 <s t1 then
                mem64[stack + frame.oy1] = t0
            end

            t0 = mem64[stack + frame.ox0]
            t1 = mem64[stack + frame.ox1]
            if t0 >=s t1 then
                goto .ret
            end
            t0 = mem64[stack + frame.oy0]
            t1 = mem64[stack + frame.oy1]
            if t0 >=s t1 then
                goto .ret
            end

            // Strides and row pointers anchored at ox=0 of row oy=oy0
            t0:32 = mem32[a0 + BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            t1:32 = mem32[a1 + BlitSurface.stride_px]
            t1 <<= 2
            mem64[stack + frame.sstr] = t1

            oy = mem64[stack + frame.oy0]
            drow = mem64[stack + frame.dy]
            drow += oy
            drow *= t0
            a3 = mem64[stack + frame.dx]
            a3 <<= 2
            drow += a3
            a3 = mem64[a0 + BlitSurface.pixels]
            drow += a3

            srow = mem64[stack + frame.sy]
            srow += oy
            srow *= t1
            a3 = mem64[stack + frame.sx]
            a3 <<= 2
            srow += a3
            a3 = mem64[a1 + BlitSurface.pixels]
            srow += a3

            t0 := r_px
            t0 <<= 4
            mem64[stack + frame.r16] = t0
            t0 = mem64[stack + frame.w]
            t0 -= r_px
            mem64[stack + frame.w_m_r] = t0
            t0 = mem64[stack + frame.h]
            t0 -= r_px
            mem64[stack + frame.h_m_r] = t0

        .row_loop:
            t0 = mem64[stack + frame.oy1]
            if oy >=s t0 then
                goto .ret
            end

            // Check if this row is in the vertical interior [r_px, h - r_px)
            t0 = mem64[stack + frame.h_m_r]
            if oy >=s r_px then
                if oy <s t0 then
                    // Fast full-row interior span [ox0, ox1)
                    ox = mem64[stack + frame.ox0]
                    t1 = mem64[stack + frame.ox1]
                    if mode == BLIT_MODE_OPAQUE then
                        while ox <s t1 do
                            t0 := ox
                            t0 <<= 2
                            a3:32 = mem32[srow + t0]
                            mem32[drow + t0] = a3:32
                            ox += 1
                        end
                    else
                        while ox <s t1 do
                            t0 := ox
                            t0 <<= 2
                            a1:32 = mem32[srow + t0]
                            a3 := a1
                            a3 >>= 24
                            a3 &= 0xff
                            if a3 ~= 0 then
                                if a3 == 255 then
                                    mem32[drow + t0] = a1:32
                                else
                                    a0:32 = mem32[drow + t0]
                                    invoke blend_over
                                    t0 := ox
                                    t0 <<= 2
                                    mem32[drow + t0] = res:32
                                    t1 = mem64[stack + frame.ox1]
                                end
                            end
                            ox += 1
                        end
                    end
                    goto .next_row
                end
            end

            // Corner row: compute vertical offset qy16 from inner rounded-box edge
            // Top corner (oy < r_px): qy = r16 - (oy*16 + 8)
            // Bottom corner (oy >= h - r_px): qy = (oy*16 + 8) - ((h - r_px)*16)
            if oy <s r_px then
                t0 := oy
                t0 <<= 4
                t0 += 8
                t1 = mem64[stack + frame.r16]
                t1 -= t0
            else
                t0 := oy
                t0 <<= 4
                t0 += 8
                t1 = mem64[stack + frame.h_m_r]
                t1 <<= 4
                t0 -= t1
                t1 := t0
            end
            mem64[stack + frame.qy] = t1
            t1 *= t1
            mem64[stack + frame.qy2] = t1

            // 1. Left corner span: [ox0, min(ox1, r_px))
            ox = mem64[stack + frame.ox0]
            t1 = mem64[stack + frame.ox1]
            if r_px <s t1 then
                t1 := r_px
            end
            mem64[stack + frame.mid_hi] = t1
        .lc_loop:
            t1 = mem64[stack + frame.mid_hi]
            if ox >=s t1 then
                goto .mid_span
            end
            // qx = r16 - (ox*16 + 8)
            t0 := ox
            t0 <<= 4
            t0 += 8
            a0 = mem64[stack + frame.r16]
            a0 -= t0
            a0 *= a0
            t0 = mem64[stack + frame.qy2]
            a0 += t0
            invoke _blit_isqrt64_round
            t0 = mem64[stack + frame.r16]
            res -= t0               // d16
            // cov = (255 * clamp(8 - d16, 0, 16) + 8) >> 4
            t1 = 8
            t1 -= res
            if t1 >s 0 then
                if t1 >s 16 then
                    t1 = 16
                end
                a1 = 255
                t1 *= a1
                t1 += 8
                t1 >>= 4
                t0 := ox
                t0 <<= 2
                a0:32 = mem32[srow + t0]
                if mode == BLIT_MODE_OPAQUE then
                    if t1 == 255 then
                        mem32[drow + t0] = a0:32
                        goto .lc_next
                    end
                    movi @a3, 0xff000000
                    a0 |= a3
                end
                a1 := t1
                invoke _blit_scale_premul
                a1 := res
                t1 := a1
                t1 >>= 24
                t1 &= 0xff
                if t1 ~= 0 then
                    t0 := ox
                    t0 <<= 2
                    if t1 == 255 then
                        mem32[drow + t0] = a1:32
                    else
                        a0:32 = mem32[drow + t0]
                        invoke blend_over
                        t0 := ox
                        t0 <<= 2
                        mem32[drow + t0] = res:32
                    end
                end
            end
        .lc_next:
            ox += 1
            goto .lc_loop

            // 2. Middle interior span: [max(ox0, r_px), min(ox1, w - r_px))
        .mid_span:
            ox = mem64[stack + frame.ox0]
            if r_px >s ox then
                ox := r_px
            end
            t1 = mem64[stack + frame.ox1]
            t0 = mem64[stack + frame.w_m_r]
            if t0 <s t1 then
                t1 := t0
            end
            mem64[stack + frame.mid_hi] = t1
            if mode == BLIT_MODE_OPAQUE then
                while ox <s t1 do
                    t0 := ox
                    t0 <<= 2
                    a3:32 = mem32[srow + t0]
                    mem32[drow + t0] = a3:32
                    ox += 1
                end
            else
                while ox <s t1 do
                    t0 := ox
                    t0 <<= 2
                    a1:32 = mem32[srow + t0]
                    a3 := a1
                    a3 >>= 24
                    a3 &= 0xff
                    if a3 ~= 0 then
                        if a3 == 255 then
                            mem32[drow + t0] = a1:32
                        else
                            a0:32 = mem32[drow + t0]
                            invoke blend_over
                            t0 := ox
                            t0 <<= 2
                            mem32[drow + t0] = res:32
                            t1 = mem64[stack + frame.mid_hi]
                        end
                    end
                    ox += 1
                end
            end

            // 3. Right corner span: [max(ox0, w - r_px), ox1)
            ox = mem64[stack + frame.ox0]
            t0 = mem64[stack + frame.w_m_r]
            if t0 >s ox then
                ox := t0
            end
        .rc_loop:
            t1 = mem64[stack + frame.ox1]
            if ox >=s t1 then
                goto .next_row
            end
            // qx = (ox*16 + 8) - ((w - r_px)*16)
            t0 := ox
            t0 <<= 4
            t0 += 8
            t1 = mem64[stack + frame.w_m_r]
            t1 <<= 4
            t0 -= t1
            a0 := t0
            a0 *= a0
            t0 = mem64[stack + frame.qy2]
            a0 += t0
            invoke _blit_isqrt64_round
            t0 = mem64[stack + frame.r16]
            res -= t0
            t1 = 8
            t1 -= res
            if t1 >s 0 then
                if t1 >s 16 then
                    t1 = 16
                end
                a1 = 255
                t1 *= a1
                t1 += 8
                t1 >>= 4
                t0 := ox
                t0 <<= 2
                a0:32 = mem32[srow + t0]
                if mode == BLIT_MODE_OPAQUE then
                    if t1 == 255 then
                        mem32[drow + t0] = a0:32
                        goto .rc_next
                    end
                    movi @a3, 0xff000000
                    a0 |= a3
                end
                a1 := t1
                invoke _blit_scale_premul
                a1 := res
                t1 := a1
                t1 >>= 24
                t1 &= 0xff
                if t1 ~= 0 then
                    t0 := ox
                    t0 <<= 2
                    if t1 == 255 then
                        mem32[drow + t0] = a1:32
                    else
                        a0:32 = mem32[drow + t0]
                        invoke blend_over
                        t0 := ox
                        t0 <<= 2
                        mem32[drow + t0] = res:32
                    end
                end
            end
        .rc_next:
            ox += 1
            goto .rc_loop

        .next_row:
            t0 = mem64[stack + frame.dstr]
            drow += t0
            t0 = mem64[stack + frame.sstr]
            srow += t0
            oy += 1
            goto .row_loop
        .ret:
        end
        ret
    end

// 256-entry u16 WCAG 2.1 sRGB-to-linear LUT: round(lin(c/255) * 65535), 512 bytes
align 16
_blit_srgb_lin_lut:
    word 0x0000, 0x0014, 0x0028, 0x003c, 0x0050, 0x0063, 0x0077, 0x008b
    word 0x009f, 0x00b3, 0x00c7, 0x00db, 0x00f1, 0x0108, 0x0120, 0x0139
    word 0x0154, 0x016f, 0x018c, 0x01ab, 0x01ca, 0x01eb, 0x020e, 0x0232
    word 0x0257, 0x027d, 0x02a5, 0x02ce, 0x02f9, 0x0325, 0x0353, 0x0382
    word 0x03b3, 0x03e5, 0x0418, 0x044d, 0x0484, 0x04bc, 0x04f6, 0x0532
    word 0x056f, 0x05ad, 0x05ed, 0x062f, 0x0673, 0x06b8, 0x06fe, 0x0747
    word 0x0791, 0x07dd, 0x082a, 0x087a, 0x08ca, 0x091d, 0x0972, 0x09c8
    word 0x0a20, 0x0a79, 0x0ad5, 0x0b32, 0x0b91, 0x0bf2, 0x0c55, 0x0cba
    word 0x0d20, 0x0d88, 0x0df2, 0x0e5e, 0x0ecc, 0x0f3c, 0x0fae, 0x1021
    word 0x1097, 0x110e, 0x1188, 0x1203, 0x1280, 0x1300, 0x1381, 0x1404
    word 0x1489, 0x1510, 0x159a, 0x1625, 0x16b2, 0x1741, 0x17d3, 0x1866
    word 0x18fb, 0x1993, 0x1a2c, 0x1ac8, 0x1b66, 0x1c06, 0x1ca7, 0x1d4c
    word 0x1df2, 0x1e9a, 0x1f44, 0x1ff1, 0x20a0, 0x2150, 0x2204, 0x22b9
    word 0x2370, 0x242a, 0x24e5, 0x25a3, 0x2664, 0x2726, 0x27eb, 0x28b1
    word 0x297b, 0x2a46, 0x2b14, 0x2be3, 0x2cb6, 0x2d8a, 0x2e61, 0x2f3a
    word 0x3015, 0x30f2, 0x31d2, 0x32b4, 0x3399, 0x3480, 0x3569, 0x3655
    word 0x3742, 0x3833, 0x3925, 0x3a1a, 0x3b12, 0x3c0b, 0x3d07, 0x3e06
    word 0x3f07, 0x400a, 0x4110, 0x4218, 0x4323, 0x4430, 0x453f, 0x4651
    word 0x4765, 0x487c, 0x4995, 0x4ab1, 0x4bcf, 0x4cf0, 0x4e13, 0x4f39
    word 0x5061, 0x518c, 0x52b9, 0x53e9, 0x551b, 0x5650, 0x5787, 0x58c1
    word 0x59fe, 0x5b3d, 0x5c7e, 0x5dc2, 0x5f09, 0x6052, 0x619e, 0x62ed
    word 0x643e, 0x6591, 0x66e8, 0x6840, 0x699c, 0x6afa, 0x6c5b, 0x6dbe
    word 0x6f24, 0x708d, 0x71f8, 0x7366, 0x74d7, 0x764a, 0x77c0, 0x7939
    word 0x7ab4, 0x7c32, 0x7db3, 0x7f37, 0x80bd, 0x8246, 0x83d1, 0x855f
    word 0x86f0, 0x8884, 0x8a1b, 0x8bb4, 0x8d50, 0x8eef, 0x9090, 0x9235
    word 0x93dc, 0x9586, 0x9732, 0x98e2, 0x9a94, 0x9c49, 0x9e01, 0x9fbb
    word 0xa179, 0xa339, 0xa4fc, 0xa6c2, 0xa88b, 0xaa56, 0xac25, 0xadf6
    word 0xafca, 0xb1a1, 0xb37b, 0xb557, 0xb737, 0xb919, 0xbaff, 0xbce7
    word 0xbed2, 0xc0c0, 0xc2b1, 0xc4a5, 0xc69c, 0xc895, 0xca92, 0xcc91
    word 0xce94, 0xd099, 0xd2a1, 0xd4ad, 0xd6bb, 0xd8cc, 0xdae0, 0xdcf7
    word 0xdf11, 0xe12e, 0xe34e, 0xe571, 0xe797, 0xe9c0, 0xebec, 0xee1b
    word 0xf04d, 0xf282, 0xf4ba, 0xf6f5, 0xf933, 0xfb74, 0xfdb8, 0xffff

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
