// std/gfx/sdf.asm — Freestanding Dual-Arch Pure-Integer 16x Subpixel SDF & AA Shape Primitives
// Dependencies: std/gfx/blit.asm ONLY (0 OS, 0 heap, 0 syscalls, 0 FP/SIMD, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), strict contract-verified, Hydro-importable (`// hydro:`).
// Regions: text (0 bytes emitted on import)
//
// Conventions:
//   - Subpixel coordinates (`*16` fields): 1/16th-pixel fixed-point integer units.
//     Pixel (px, py) has center at (px * 16 + 8, py * 16 + 8).
//   - Colors (`*_premul` / `premul_argb`): little-endian u32 = 0xAARRGGBB premultiplied (R,G,B <= A).
//   - Single-pass disjoint coverage compositing eliminates double-blend halos on borders/rims/shadows.

import "std/gfx/blit.asm" as blit

if_arch x86
    bits 64
end

// ---- Caller-Owned Descriptor Structs ----

// Single-pass SDF disc with subpixel hairline border ring (24 bytes, align 4)
struct SdfDiscRing, layout=c
    cx16:        i32 // hydro: i32
    cy16:        i32 // hydro: i32
    r16:         u32 // hydro: u32
    rim16:       u32 // hydro: u32
    fill_premul: u32 // hydro: u32
    rim_premul:  u32 // hydro: u32
end

assert SdfDiscRing.SIZE        == 24
assert SdfDiscRing.ALIGN       == 4
assert SdfDiscRing.cx16        == 0
assert SdfDiscRing.cy16        == 4
assert SdfDiscRing.r16         == 8
assert SdfDiscRing.rim16       == 12
assert SdfDiscRing.fill_premul == 16
assert SdfDiscRing.rim_premul  == 20

// 16x AA vertical-gradient rounded rectangle (28 bytes, align 4)
struct SdfRoundRectVGrad, layout=c
    x:          i32 // hydro: i32
    y:          i32 // hydro: i32
    w:          u32 // hydro: u32
    h:          u32 // hydro: u32
    r16:        u32 // hydro: u32
    top_premul: u32 // hydro: u32
    bot_premul: u32 // hydro: u32
end

assert SdfRoundRectVGrad.SIZE       == 28
assert SdfRoundRectVGrad.ALIGN      == 4
assert SdfRoundRectVGrad.x          == 0
assert SdfRoundRectVGrad.y          == 4
assert SdfRoundRectVGrad.w          == 8
assert SdfRoundRectVGrad.h          == 12
assert SdfRoundRectVGrad.r16        == 16
assert SdfRoundRectVGrad.top_premul == 20
assert SdfRoundRectVGrad.bot_premul == 24

// Single-pass SDF rounded-rectangle bezel: vgrad + AA border + top specular + outer shadow (56 bytes, align 4)
struct SdfRoundRectBezel, layout=c
    x:             i32 // hydro: i32
    y:             i32 // hydro: i32
    w:             u32 // hydro: u32
    h:             u32 // hydro: u32
    r16:           u32 // hydro: u32
    border16:      u32 // hydro: u32
    top_premul:    u32 // hydro: u32
    bot_premul:    u32 // hydro: u32
    border_premul: u32 // hydro: u32
    spec_premul:   u32 // hydro: u32
    sh_dx16:       i32 // hydro: i32
    sh_dy16:       i32 // hydro: i32
    sh_blur16:     u32 // hydro: u32
    sh_premul:     u32 // hydro: u32
end

assert SdfRoundRectBezel.SIZE          == 56
assert SdfRoundRectBezel.ALIGN         == 4
assert SdfRoundRectBezel.x             == 0
assert SdfRoundRectBezel.y             == 4
assert SdfRoundRectBezel.w             == 8
assert SdfRoundRectBezel.h             == 12
assert SdfRoundRectBezel.r16           == 16
assert SdfRoundRectBezel.border16      == 20
assert SdfRoundRectBezel.top_premul    == 24
assert SdfRoundRectBezel.bot_premul    == 28
assert SdfRoundRectBezel.border_premul == 32
assert SdfRoundRectBezel.spec_premul   == 36
assert SdfRoundRectBezel.sh_dx16       == 40
assert SdfRoundRectBezel.sh_dy16       == 44
assert SdfRoundRectBezel.sh_blur16     == 48
assert SdfRoundRectBezel.sh_premul     == 52

// 16x AA capsule line segment (24 bytes, align 4)
struct SdfSeg16, layout=c
    x0_16:       i32 // hydro: i32
    y0_16:       i32 // hydro: i32
    x1_16:       i32 // hydro: i32
    y1_16:       i32 // hydro: i32
    hw16:        u32 // hydro: u32
    premul_argb: u32 // hydro: u32
end

assert SdfSeg16.SIZE        == 24
assert SdfSeg16.ALIGN       == 4
assert SdfSeg16.x0_16       == 0
assert SdfSeg16.y0_16       == 4
assert SdfSeg16.x1_16       == 8
assert SdfSeg16.y1_16       == 12
assert SdfSeg16.hw16        == 16
assert SdfSeg16.premul_argb == 20

// Soft rounded-rectangle outer drop shadow with hollow caster knockout (36 bytes, align 4)
struct SdfRoundRectShadow, layout=c
    x:             i32 // hydro: i32
    y:             i32 // hydro: i32
    w:             u32 // hydro: u32
    h:             u32 // hydro: u32
    r16:           u32 // hydro: u32
    dx16:          i32 // hydro: i32
    dy16:          i32 // hydro: i32
    blur16:        u32 // hydro: u32
    shadow_premul: u32 // hydro: u32
end

assert SdfRoundRectShadow.SIZE          == 36
assert SdfRoundRectShadow.ALIGN         == 4
assert SdfRoundRectShadow.x             == 0
assert SdfRoundRectShadow.y             == 4
assert SdfRoundRectShadow.w             == 8
assert SdfRoundRectShadow.h             == 12
assert SdfRoundRectShadow.r16           == 16
assert SdfRoundRectShadow.dx16          == 20
assert SdfRoundRectShadow.dy16          == 24
assert SdfRoundRectShadow.blur16        == 28
assert SdfRoundRectShadow.shadow_premul == 32

// Internal stack box layout for _sdf_rrect_dist16 (40 bytes):
//   +0: x0_16, +8: y0_16, +16: x1_16, +24: y1_16, +32: r16
_SDF_BOX_X0 = 0
_SDF_BOX_Y0 = 8
_SDF_BOX_X1 = 16
_SDF_BOX_Y1 = 24
_SDF_BOX_R  = 32

// ---- Routine Contracts ----

// hydro: function isqrt64_round(n: u64): u64
contract isqrt64_round
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function sdf_cov16(d16: i32): u32
contract sdf_cov16
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function sdf_combine2(c1: u32, w1: u32, c2: u32, w2: u32): u32
// Single-rounding disjoint coverage combiner: round((c1*w1 + c2*w2) / 255) per lane (w1+w2 <= 255).
contract sdf_combine2
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function sdf_smoothstep_inv(u: u32): u32
// Complementary smoothstep for u in 0..256 -> alpha in 255..0 (zero slope at both ends).
contract sdf_smoothstep_inv
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// Internal helper: rounded-rect SDF in 16x subpixels using 9-slice axis-aligned fast path (skips isqrt outside corners)
contract _sdf_rrect_dist16
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// Internal helper: scale all 4 lanes of premul_argb by coverage byte cov (0..255)
contract _sdf_scale_premul
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function sdf_disc_ring(surf: *blit.BlitSurface, op: *const SdfDiscRing)
contract sdf_disc_ring
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 224
    stack_net 0
end

// hydro: function sdf_round_rect_vgrad(surf: *blit.BlitSurface, op: *const SdfRoundRectVGrad)
contract sdf_round_rect_vgrad
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end

// hydro: function sdf_round_rect_bezel(surf: *blit.BlitSurface, op: *const SdfRoundRectBezel)
contract sdf_round_rect_bezel
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// hydro: function sdf_aa_seg16(surf: *blit.BlitSurface, op: *const SdfSeg16)
contract sdf_aa_seg16
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

// hydro: function sdf_round_rect_shadow(surf: *blit.BlitSurface, op: *const SdfRoundRectShadow)
contract sdf_round_rect_shadow
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end

// ============================================================================
// Region: text (Freestanding Pure-Integer 16x SDF Rasterizer)
// ============================================================================

region text, align=16

// isqrt64_round(arg0=n:u64) -> ret0=round(sqrt(n))
isqrt64_round:
    do
        let rem @ abi.arg0, bit @ abi.arg1, tmp @ abi.arg2
        let root @ abi.ret0
        let t0 @ abi.t0

        movi @bit, 0x4000000000000000
        while bit >u rem do
            bit >>= 2
        end
        t0 = 0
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

// sdf_cov16(arg0=d16:i32) -> ret0=coverage in 0..255
// Linear 1px ramp centered on edge: d16 <= -8 -> 255, d16 == 0 -> 128, d16 >= +8 -> 0.
sdf_cov16:
    do
        let d @ abi.arg0, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        d <<= 32
        d >>>= 32
        t0 = 8
        t0 -= d
        if t0 <=s 0 then
            res = 0
            ret
        end
        if t0 >=s 16 then
            res = 255
            ret
        end
        t1 = 255
        t0 *= t1
        t0 += 8
        t0 >>= 4
        res := t0
        ret
    end

// _sdf_scale_premul(arg0=premul_argb:u32, arg1=cov:u32) -> ret0=scaled premul ARGB8888
_sdf_scale_premul:
    do
        let px @ abi.arg0, cov @ abi.arg1, out @ abi.arg2, lane @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        cov &= 0xff
        if cov == 0 then
            res = 0
            ret
        end
        if cov == 255 then
            res:32 := px:32
            ret
        end

        // Blue
        lane = px
        lane &= 0xff
        lane *= cov
        lane += 128
        t0 := lane
        t0 >>= 8
        lane += t0
        lane >>= 8
        out := lane

        // Green
        lane = px
        lane >>= 8
        lane &= 0xff
        lane *= cov
        lane += 128
        t0 := lane
        t0 >>= 8
        lane += t0
        lane >>= 8
        lane <<= 8
        out |= lane

        // Red
        lane = px
        lane >>= 16
        lane &= 0xff
        lane *= cov
        lane += 128
        t0 := lane
        t0 >>= 8
        lane += t0
        lane >>= 8
        lane <<= 16
        out |= lane

        // Alpha
        lane = px
        lane >>= 24
        lane &= 0xff
        lane *= cov
        lane += 128
        t0 := lane
        t0 >>= 8
        lane += t0
        lane >>= 8
        lane <<= 24
        out |= lane

        res := out
        ret
    end

// sdf_combine2(arg0=c1:u32, arg1=w1:u32, arg2=c2:u32, arg3=w2:u32) -> ret0=u32
// Single-rounding disjoint coverage combiner: round((c1*w1 + c2*w2) / 255) per lane.
// Exact for all w1 + w2 <= 255; preserves premultiplied invariant RGB <= A and prevents halos.
sdf_combine2:
    do
        let c1 @ abi.arg0, wt1 @ abi.arg1, c2 @ abi.arg2, wt2 @ abi.arg3
        let out @ abi.arg4, acc @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        wt1 &= 0xff
        wt2 &= 0xff
        // Lane 0: Blue
        t0 := c1
        t0 &= 0xff
        t0 *= wt1
        t1 := c2
        t1 &= 0xff
        t1 *= wt2
        acc := t0
        acc += t1
        acc += 128
        t0 := acc
        t0 >>= 8
        acc += t0
        acc >>= 8
        out := acc

        // Lane 1: Green
        t0 := c1
        t0 >>= 8
        t0 &= 0xff
        t0 *= wt1
        t1 := c2
        t1 >>= 8
        t1 &= 0xff
        t1 *= wt2
        acc := t0
        acc += t1
        acc += 128
        t0 := acc
        t0 >>= 8
        acc += t0
        acc >>= 8
        acc <<= 8
        out |= acc

        // Lane 2: Red
        t0 := c1
        t0 >>= 16
        t0 &= 0xff
        t0 *= wt1
        t1 := c2
        t1 >>= 16
        t1 &= 0xff
        t1 *= wt2
        acc := t0
        acc += t1
        acc += 128
        t0 := acc
        t0 >>= 8
        acc += t0
        acc >>= 8
        acc <<= 16
        out |= acc

        // Lane 3: Alpha
        t0 := c1
        t0 >>= 24
        t0 &= 0xff
        t0 *= wt1
        t1 := c2
        t1 >>= 24
        t1 &= 0xff
        t1 *= wt2
        acc := t0
        acc += t1
        acc += 128
        t0 := acc
        t0 >>= 8
        acc += t0
        acc >>= 8
        acc <<= 24
        out |= acc

        res := out
        ret
    end

// sdf_smoothstep_inv(arg0=u:u32 in 0..256) -> ret0=alpha in 0..255
// Complementary smoothstep: s(u) = 256 - ((3*u^2 - (2*u^3 >> 8)) >> 8), clamped to 0..255.
sdf_smoothstep_inv:
    do
        let u @ abi.arg0, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        u:32 := u:32
        if u == 0 then
            res = 255
            ret
        end
        if u >=u 256 then
            res = 0
            ret
        end
        // t0 = u^2 (<= 65536)
        t0 := u
        t0 *= u
        // t1 = (2 * u^3 + 128) >> 8 = (2 * t0 * u + 128) >> 8
        t1 := t0
        t1 *= u
        t1 <<= 1
        t1 += 128
        t1 >>= 8
        // 3 * u^2 - t1
        u := t0
        u <<= 1
        u += t0
        u -= t1
        u += 128
        u >>= 8
        t0 = 256
        if u >=u t0 then
            res = 0
            ret
        end
        t0 -= u
        if t0 >u 255 then
            t0 = 255
        end
        res := t0
        ret
    end

// _sdf_rrect_dist16(arg0=px16:i64, arg1=py16:i64, arg2=box_ptr) -> ret0=signed d16 (i64)
// Exact edge-form rounded-rect SDF; skips isqrt completely outside the 4 corner quadrants!
_sdf_rrect_dist16:
    do
        let px @ abi.arg0, py @ abi.arg1, box @ abi.arg2, qy @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_r @ abi.s0

        // qx = max((x0 + r) - px, px - (x1 - r))
        t0 = mem64[box + _SDF_BOX_R]
        t1 = mem64[box + _SDF_BOX_X0]
        t1 += t0
        t1 -= px                    // left dist
        qy = mem64[box + _SDF_BOX_X1]
        px -= qy
        px += t0                    // right dist
        if t1 >s px then
            px := t1
        end

        // qy = max((y0 + r) - py, py - (y1 - r))
        t1 = mem64[box + _SDF_BOX_Y0]
        t1 += t0
        t1 -= py                    // top dist
        qy = mem64[box + _SDF_BOX_Y1]
        py -= qy
        py += t0                    // bottom dist
        if t1 >s py then
            qy := t1
        else
            qy := py
        end

        // 9-slice axis-aligned fast path: if qx <= 0 || qy <= 0, d = max(qx, qy) - r (NO isqrt!)
        if px <=s 0 then
            if qy >s px then
                px := qy
            end
            px -= t0
            res := px
            ret
        end
        if qy <=s 0 then
            px -= t0
            res := px
            ret
        end

        // Corner quadrant (qx > 0 && qy > 0): d = isqrt64_round(qx^2 + qy^2) - r
        frame save abi.lr, abi.s0, align 16
            s_r := t0
            px *= px
            qy *= qy
            px += qy
            invoke isqrt64_round
            res -= s_r
        end
        ret
    end

// sdf_disc_ring(arg0=surf:*blit.BlitSurface, arg1=op:*const SdfDiscRing)
// Single-pass SDF disc + subpixel hairline border ring (0.5pt at 1x = rim16=8, 1px at 2x = rim16=16).
// Zero double-blend halo via disjoint coverage partition (I = cov(d + rim16), R = O - I).
sdf_disc_ring:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, py @ abi.s1, px @ abi.s2, dy16 @ abi.s3, fill_c @ abi.s4, rim_c @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cx16: u64, cy16: u64, r16: u64, rim16: u64, has_inner: u64, x0: u64, x1: u64, y1: u64, dstr: u64, dy2: u64, d16: u64, co: u64, ci: u64), align 16
            t0 = mem64[a0 + blit.BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0:32 = mem32[a1 + SdfDiscRing.r16]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.r16] = t0

            t1:32 = mem32[a1 + SdfDiscRing.rim16]
            if t1 >=u t0 then
                t1 := t0
                a2 = 0
            else
                a2 = 1
            end
            mem64[stack + frame.rim16] = t1
            mem64[stack + frame.has_inner] = a2

            fill_c:32 = mem32[a1 + SdfDiscRing.fill_premul]
            rim_c:32  = mem32[a1 + SdfDiscRing.rim_premul]

            t0:32 = mem32[a1 + SdfDiscRing.cx16]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.cx16] = t0
            t0:32 = mem32[a1 + SdfDiscRing.cy16]
            t0 <<= 32
            t0 >>>= 32
            mem64[stack + frame.cy16] = t0

            // Bounding box: [floor((c - r - 8)/16), ceil((c + r + 8)/16)) clipped to surf.clip
            t0 = mem64[stack + frame.r16]
            t0 += 8
            a2 = mem64[stack + frame.cx16]
            a2 -= t0
            a2 >>>= 4
            a3 = mem64[stack + frame.cx16]
            a3 += t0
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_x0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_x1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.width]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            mem64[stack + frame.x0] = a2
            mem64[stack + frame.x1] = a3

            a2 = mem64[stack + frame.cy16]
            a2 -= t0
            a2 >>>= 4
            a3 = mem64[stack + frame.cy16]
            a3 += t0
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_y0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_y1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.height]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            py := a2
            mem64[stack + frame.y1] = a3

            t0:32 = mem32[a0 + blit.BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            drow := py
            drow *= t0
            t1 = mem64[a0 + blit.BlitSurface.pixels]
            drow += t1

        .y_loop:
            t0 = mem64[stack + frame.y1]
            if py >=s t0 then
                goto .ret
            end
            dy16 := py
            dy16 <<= 4
            dy16 += 8
            t0 = mem64[stack + frame.cy16]
            dy16 -= t0
            t0 := dy16
            t0 *= t0
            mem64[stack + frame.dy2] = t0

            px = mem64[stack + frame.x0]
        .x_loop:
            t0 = mem64[stack + frame.x1]
            if px >=s t0 then
                goto .y_next
            end
            a0 := px
            a0 <<= 4
            a0 += 8
            t0 = mem64[stack + frame.cx16]
            a0 -= t0
            a0 *= a0
            t0 = mem64[stack + frame.dy2]
            a0 += t0
            invoke isqrt64_round
            t0 = mem64[stack + frame.r16]
            res -= t0
            mem64[stack + frame.d16] = res

            a0 := res
            invoke sdf_cov16
            if res == 0 then
                goto .x_next
            end
            mem64[stack + frame.co] = res

            t0 = mem64[stack + frame.has_inner]
            if t0 == 0 then
                t1 = 0
            else
                a0 = mem64[stack + frame.d16]
                t1 = mem64[stack + frame.rim16]
                a0 += t1
                invoke sdf_cov16
                t1 := res
            end
            mem64[stack + frame.ci] = t1

            // Single-pass disjoint coverage combine: S = round((fill * ci + rim * (co - ci)) / 255)
            a0 := fill_c
            a1 := t1
            a2 := rim_c
            a3 = mem64[stack + frame.co]
            a3 -= t1
            invoke sdf_combine2

            t0 := res
            t0 >>= 24
            t0 &= 0xff
            if t0 ~= 0 then
                t1 := px
                t1 <<= 2
                if t0 == 255 then
                    mem32[drow + t1] = res:32
                else
                    a1 := res
                    a0:32 = mem32[drow + t1]
                    invoke blit.blend_over
                    t1 := px
                    t1 <<= 2
                    mem32[drow + t1] = res:32
                end
            end

        .x_next:
            px += 1
            goto .x_loop
        .y_next:
            t0 = mem64[stack + frame.dstr]
            drow += t0
            py += 1
            goto .y_loop
        .ret:
        end
        ret
    end

// sdf_round_rect_vgrad(arg0=surf:*blit.BlitSurface, arg1=op:*const SdfRoundRectVGrad)
// 16x AA vertical-gradient rounded rectangle with fast full-coverage interior row spans.
sdf_round_rect_vgrad:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, py @ abi.s1, px @ abi.s2, row_c @ abi.s3, top_c @ abi.s4, bot_c @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(box: u8[40], ox: u64, oy: u64, w: u64, h: u64, r_px: u64, x0: u64, x1: u64, y1: u64, dstr: u64, py16: u64, in_x0: u64, in_x1: u64), align 16
            t0 = mem64[a0 + blit.BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0:32 = mem32[a1 + SdfRoundRectVGrad.w]
            t1:32 = mem32[a1 + SdfRoundRectVGrad.h]
            if t0 == 0 then
                goto .ret
            end
            if t1 == 0 then
                goto .ret
            end
            mem64[stack + frame.w] = t0
            mem64[stack + frame.h] = t1

            top_c:32 = mem32[a1 + SdfRoundRectVGrad.top_premul]
            bot_c:32 = mem32[a1 + SdfRoundRectVGrad.bot_premul]

            a2:32 = mem32[a1 + SdfRoundRectVGrad.x]
            a2 <<= 32
            a2 >>>= 32
            mem64[stack + frame.ox] = a2
            a3:32 = mem32[a1 + SdfRoundRectVGrad.y]
            a3 <<= 32
            a3 >>>= 32
            mem64[stack + frame.oy] = a3

            // Clamp r16 <= min(w*8, h*8)
            px:32 = mem32[a1 + SdfRoundRectVGrad.r16]
            py := t0
            if t1 <u py then
                py := t1
            end
            py <<= 3
            if px >u py then
                px := py
            end

            // Fill 16x subpixel box descriptor
            addr_stack @drow, frame.box
            t0 := a2
            t0 <<= 4
            mem64[drow + _SDF_BOX_X0] = t0
            t1 = mem64[stack + frame.w]
            t1 <<= 4
            t0 += t1
            mem64[drow + _SDF_BOX_X1] = t0
            t0 := a3
            t0 <<= 4
            mem64[drow + _SDF_BOX_Y0] = t0
            t1 = mem64[stack + frame.h]
            t1 <<= 4
            t0 += t1
            mem64[drow + _SDF_BOX_Y1] = t0
            mem64[drow + _SDF_BOX_R] = px

            // Conservative corner radius in whole pixels: ceil((r16 + 8) / 16)
            t0 := px
            t0 += 23
            t0 >>= 4
            mem64[stack + frame.r_px] = t0

            // Clip [ox, ox+w) x [oy, oy+h) against surf.clip
            t0 = mem64[stack + frame.w]
            t0 += a2
            t1:32 = mem32[a0 + blit.BlitSurface.clip_x0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_x1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.width]
            if t1 >s px then
                t1 := px
            end
            if t0 >s t1 then
                t0 := t1
            end
            if a2 >=s t0 then
                goto .ret
            end
            mem64[stack + frame.x0] = a2
            mem64[stack + frame.x1] = t0

            t0 = mem64[stack + frame.h]
            t0 += a3
            t1:32 = mem32[a0 + blit.BlitSurface.clip_y0]
            t1 <<= 32
            t1 >>>= 32
            if a3 <s t1 then
                a3 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_y1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.height]
            if t1 >s px then
                t1 := px
            end
            if t0 >s t1 then
                t0 := t1
            end
            if a3 >=s t0 then
                goto .ret
            end
            py := a3
            mem64[stack + frame.y1] = t0

            // Compute fast-path horizontal interior bounds [ox + r_px, ox + w - r_px)
            t0 = mem64[stack + frame.ox]
            t1 = mem64[stack + frame.r_px]
            t0 += t1
            mem64[stack + frame.in_x0] = t0
            t0 = mem64[stack + frame.ox]
            a2 = mem64[stack + frame.w]
            t0 += a2
            t0 -= t1
            mem64[stack + frame.in_x1] = t0

            t0:32 = mem32[a0 + blit.BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            drow := py
            drow *= t0
            t1 = mem64[a0 + blit.BlitSurface.pixels]
            drow += t1

        .y_loop:
            t0 = mem64[stack + frame.y1]
            if py >=s t0 then
                goto .ret
            end

            // Compute row gradient color: t = round(255 * (py - oy) / (h - 1))
            t0 = mem64[stack + frame.h]
            if t0 <=u 1 then
                row_c := top_c
            else
                a3 := t0
                a3 -= 1
                a2 := py
                t1 = mem64[stack + frame.oy]
                a2 -= t1
                t1 = 255
                a2 *= t1
                t1 := a3
                t1 >>= 1
                a2 += t1
                if_arch aarch64
                    udiv @t0, @a2, @a3
                elseif_arch x86
                    mov rax, @a2
                    xor edx, edx
                    div @a3
                    mov @t0, rax
                end
                a0 := top_c
                a1 := bot_c
                a2 := t0
                invoke blit.lerp_rgb
                row_c := res
            end

            // Check if entire row is strictly in vertical interior (oy + r_px <= py < oy + h - r_px)
            t0 = mem64[stack + frame.oy]
            t1 = mem64[stack + frame.r_px]
            a2 := t0
            a2 += t1
            a3 := t0
            px = mem64[stack + frame.h]
            a3 += px
            a3 -= t1
            if py >=s a2 then
                if py <s a3 then
                    // Fast full-row interior fill/blend
                    px = mem64[stack + frame.x0]
                    t0 := row_c
                    t0 >>= 24
                    t0 &= 0xff
                    if t0 == 255 then
                        t1 = mem64[stack + frame.x1]
                        while px <s t1 do
                            a2 := px
                            a2 <<= 2
                            mem32[drow + a2] = row_c:32
                            px += 1
                        end
                    elseif t0 ~= 0 then
                    .fi_lp:
                        t1 = mem64[stack + frame.x1]
                        if px >=s t1 then
                            goto .y_next
                        end
                        a2 := px
                        a2 <<= 2
                        a0:32 = mem32[drow + a2]
                        a1 := row_c
                        invoke blit.blend_over
                        a2 := px
                        a2 <<= 2
                        mem32[drow + a2] = res:32
                        px += 1
                        goto .fi_lp
                    end
                    goto .y_next
                end
            end

            // Corner row: evaluate SDF per pixel, using fast span for [in_x0, in_x1)
            t0 := py
            t0 <<= 4
            t0 += 8
            mem64[stack + frame.py16] = t0
            px = mem64[stack + frame.x0]
        .x_loop:
            t0 = mem64[stack + frame.x1]
            if px >=s t0 then
                goto .y_next
            end
            a0 := px
            a0 <<= 4
            a0 += 8
            a1 = mem64[stack + frame.py16]
            addr_stack @a2, frame.box
            invoke _sdf_rrect_dist16
            a0 := res
            invoke sdf_cov16
            if res ~= 0 then
                a1 := res
                a0 := row_c
                invoke _sdf_scale_premul
                t0 := res
                t0 >>= 24
                t0 &= 0xff
                if t0 ~= 0 then
                    t1 := px
                    t1 <<= 2
                    if t0 == 255 then
                        mem32[drow + t1] = res:32
                    else
                        a1 := res
                        a0:32 = mem32[drow + t1]
                        invoke blit.blend_over
                        t1 := px
                        t1 <<= 2
                        mem32[drow + t1] = res:32
                    end
                end
            end
            px += 1
            goto .x_loop

        .y_next:
            t0 = mem64[stack + frame.dstr]
            drow += t0
            py += 1
            goto .y_loop
        .ret:
        end
        ret
    end

// sdf_round_rect_bezel(arg0=surf:*blit.BlitSurface, arg1=op:*const SdfRoundRectBezel)
// Single-pass SDF rounded-rect bezel: vertical gradient fill + AA border + top 1px specular + outer hollow shadow.
// Zero double-blend seams: composes all contributions in registers before a single blit.blend_over per pixel.
sdf_round_rect_bezel:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, py @ abi.s1, px @ abi.s2, row_c @ abi.s3, spec_row_c @ abi.s4, border_c @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(box: u8[40], sh_box: u8[40], ox: u64, oy: u64, w: u64, h: u64, r16: u64, border16: u64, has_inner: u64, top_c: u64, bot_c: u64, spec_c: u64, sh_c: u64, sh_blur: u64, has_sh: u64, spec_y0: u64, spec_y1: u64, x0: u64, x1: u64, y1: u64, dstr: u64, py16: u64, is_spec_row: u64, in_y0: u64, in_y1: u64, in_x0: u64, in_x1: u64, d16: u64, co: u64, ci: u64, p_shape: u64), align 16
            t0 = mem64[a0 + blit.BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0:32 = mem32[a1 + SdfRoundRectBezel.w]
            t1:32 = mem32[a1 + SdfRoundRectBezel.h]
            if t0 == 0 then
                goto .ret
            end
            if t1 == 0 then
                goto .ret
            end
            mem64[stack + frame.w] = t0
            mem64[stack + frame.h] = t1

            a2:32 = mem32[a1 + SdfRoundRectBezel.x]
            a2 <<= 32
            a2 >>>= 32
            mem64[stack + frame.ox] = a2
            a3:32 = mem32[a1 + SdfRoundRectBezel.y]
            a3 <<= 32
            a3 >>>= 32
            mem64[stack + frame.oy] = a3

            // Clamp r16 <= min(w*8, h*8)
            px:32 = mem32[a1 + SdfRoundRectBezel.r16]
            py := t0
            if t1 <u py then
                py := t1
            end
            py <<= 3
            if px >u py then
                px := py
            end
            mem64[stack + frame.r16] = px

            t0:32 = mem32[a1 + SdfRoundRectBezel.border16]
            if t0 >=u py then
                t0 := py
                t1 = 0
            else
                t1 = 1
            end
            mem64[stack + frame.border16] = t0
            mem64[stack + frame.has_inner] = t1

            // Colors
            t0:32 = mem32[a1 + SdfRoundRectBezel.top_premul]
            mem64[stack + frame.top_c] = t0
            t0:32 = mem32[a1 + SdfRoundRectBezel.bot_premul]
            mem64[stack + frame.bot_c] = t0
            border_c:32 = mem32[a1 + SdfRoundRectBezel.border_premul]
            t0:32 = mem32[a1 + SdfRoundRectBezel.spec_premul]
            mem64[stack + frame.spec_c] = t0
            t0:32 = mem32[a1 + SdfRoundRectBezel.sh_premul]
            mem64[stack + frame.sh_c] = t0
            t1:32 = mem32[a1 + SdfRoundRectBezel.sh_blur16]
            mem64[stack + frame.sh_blur] = t1

            // Primary box in 16x subpixels
            addr_stack @drow, frame.box
            t0 := a2
            t0 <<= 4
            mem64[drow + _SDF_BOX_X0] = t0
            t1 = mem64[stack + frame.w]
            t1 <<= 4
            t0 += t1
            mem64[drow + _SDF_BOX_X1] = t0
            t0 := a3
            t0 <<= 4
            mem64[drow + _SDF_BOX_Y0] = t0
            t1 = mem64[stack + frame.h]
            t1 <<= 4
            t0 += t1
            mem64[drow + _SDF_BOX_Y1] = t0
            mem64[drow + _SDF_BOX_R] = px

            // Specular band: 1px strip immediately inside top inner edge [y0_16 + border16, y0_16 + border16 + 16)
            t0 = mem64[drow + _SDF_BOX_Y0]
            t1 = mem64[stack + frame.border16]
            t0 += t1
            mem64[stack + frame.spec_y0] = t0
            t0 += 16
            mem64[stack + frame.spec_y1] = t0

            // Shadow box in 16x subpixels
            t0:32 = mem32[a1 + SdfRoundRectBezel.sh_dx16]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a1 + SdfRoundRectBezel.sh_dy16]
            t1 <<= 32
            t1 >>>= 32
            addr_stack @py, frame.sh_box
            a2 = mem64[drow + _SDF_BOX_X0]
            a2 += t0
            mem64[py + _SDF_BOX_X0] = a2
            a2 = mem64[drow + _SDF_BOX_X1]
            a2 += t0
            mem64[py + _SDF_BOX_X1] = a2
            a2 = mem64[drow + _SDF_BOX_Y0]
            a2 += t1
            mem64[py + _SDF_BOX_Y0] = a2
            a2 = mem64[drow + _SDF_BOX_Y1]
            a2 += t1
            mem64[py + _SDF_BOX_Y1] = a2
            mem64[py + _SDF_BOX_R] = px

            // Determine whether shadow is active
            a2 = mem64[stack + frame.sh_c]
            a2 >>= 24
            a2 &= 0xff
            a3 = 0
            if a2 ~= 0 then
                a2 = mem64[stack + frame.sh_blur]
                if a2 ~= 0 then
                    a3 = 1
                elseif t0 ~= 0 then
                    a3 = 1
                elseif t1 ~= 0 then
                    a3 = 1
                end
            end
            mem64[stack + frame.has_sh] = a3

            // Compute combined bounding box of bezel + shadow, clipped to surf.clip
            a2 = mem64[drow + _SDF_BOX_X0]
            a2 -= 8
            a3 = mem64[drow + _SDF_BOX_X1]
            a3 += 8
            t0 = mem64[stack + frame.has_sh]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.sh_blur]
                t1 += 8
                px = mem64[py + _SDF_BOX_X0]
                px -= t1
                if px <s a2 then
                    a2 := px
                end
                px = mem64[py + _SDF_BOX_X1]
                px += t1
                if px >s a3 then
                    a3 := px
                end
            end
            a2 >>>= 4
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_x0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_x1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.width]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            mem64[stack + frame.x0] = a2
            mem64[stack + frame.x1] = a3

            a2 = mem64[drow + _SDF_BOX_Y0]
            a2 -= 8
            a3 = mem64[drow + _SDF_BOX_Y1]
            a3 += 8
            t0 = mem64[stack + frame.has_sh]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.sh_blur]
                t1 += 8
                px = mem64[py + _SDF_BOX_Y0]
                px -= t1
                if px <s a2 then
                    a2 := px
                end
                px = mem64[py + _SDF_BOX_Y1]
                px += t1
                if px >s a3 then
                    a3 := px
                end
            end
            a2 >>>= 4
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_y0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_y1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.height]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            py := a2
            mem64[stack + frame.y1] = a3

            // Fast interior region bounds: strictly inside inner shape & outside corners/border/specular
            // margin_px = ceil((max(r16, border16 + 8) + 8) / 16)
            t0 = mem64[stack + frame.border16]
            t0 += 8
            t1 = mem64[stack + frame.r16]
            if t1 >u t0 then
                t0 := t1
            end
            t0 += 23
            t0 >>= 4                // margin_px
            a2 = mem64[stack + frame.ox]
            a2 += t0
            mem64[stack + frame.in_x0] = a2
            a2 = mem64[stack + frame.ox]
            a3 = mem64[stack + frame.w]
            a2 += a3
            a2 -= t0
            mem64[stack + frame.in_x1] = a2
            a2 = mem64[stack + frame.oy]
            a2 += t0
            // Ensure in_y0 is also past specular band
            a3 = mem64[stack + frame.spec_y1]
            a3 += 15
            a3 >>>= 4
            if a3 >s a2 then
                a2 := a3
            end
            mem64[stack + frame.in_y0] = a2
            a2 = mem64[stack + frame.oy]
            a3 = mem64[stack + frame.h]
            a2 += a3
            a2 -= t0
            mem64[stack + frame.in_y1] = a2

            t0:32 = mem32[a0 + blit.BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            drow := py
            drow *= t0
            t1 = mem64[a0 + blit.BlitSurface.pixels]
            drow += t1

        .y_loop:
            t0 = mem64[stack + frame.y1]
            if py >=s t0 then
                goto .ret
            end
            t0 := py
            t0 <<= 4
            t0 += 8
            mem64[stack + frame.py16] = t0

            // Compute vertical gradient color for row py (clamped to [0, h-1])
            a2 := py
            t1 = mem64[stack + frame.oy]
            a2 -= t1
            if a2 <=s 0 then
                row_c = mem64[stack + frame.top_c]
            else
                a3 = mem64[stack + frame.h]
                if a3 <=u 1 then
                    row_c = mem64[stack + frame.top_c]
                else
                    a3 -= 1
                    if a2 >=s a3 then
                        row_c = mem64[stack + frame.bot_c]
                    else
                        t1 = 255
                        a2 *= t1
                        t1 := a3
                        t1 >>= 1
                        a2 += t1
                        if_arch aarch64
                            udiv @t0, @a2, @a3
                        elseif_arch x86
                            mov rax, @a2
                            xor edx, edx
                            div @a3
                            mov @t0, rax
                        end
                        a0 = mem64[stack + frame.top_c]
                        a1 = mem64[stack + frame.bot_c]
                        a2 := t0
                        invoke blit.lerp_rgb
                        row_c := res
                    end
                end
            end

            // Check if this row lies in the top 1px specular band
            t0 = 0
            mem64[stack + frame.is_spec_row] = t0
            spec_row_c := row_c
            a2 = mem64[stack + frame.spec_c]
            a2 >>= 24
            a2 &= 0xff
            if a2 ~= 0 then
                t0 = mem64[stack + frame.py16]
                t1 = mem64[stack + frame.spec_y0]
                if t0 >=s t1 then
                    t1 = mem64[stack + frame.spec_y1]
                    if t0 <s t1 then
                        t0 = 1
                        mem64[stack + frame.is_spec_row] = t0
                        a0 := row_c
                        a1 = mem64[stack + frame.spec_c]
                        invoke blit.blend_over
                        spec_row_c := res
                    end
                end
            end

            px = mem64[stack + frame.x0]
        .x_loop:
            t0 = mem64[stack + frame.x1]
            if px >=s t0 then
                goto .y_next
            end

            // Fast interior span when py in [in_y0, in_y1) and px in [in_x0, in_x1)
            t0 = mem64[stack + frame.has_inner]
            if t0 ~= 0 then
                t0 = mem64[stack + frame.in_y0]
                if py >=s t0 then
                    t0 = mem64[stack + frame.in_y1]
                    if py <s t0 then
                        t0 = mem64[stack + frame.in_x0]
                        if px >=s t0 then
                            t1 = mem64[stack + frame.in_x1]
                            if px <s t1 then
                                a2 = mem64[stack + frame.x1]
                                if a2 <s t1 then
                                    t1 := a2
                                end
                                t0 := row_c
                                t0 >>= 24
                                t0 &= 0xff
                                if t0 == 255 then
                                    while px <s t1 do
                                        a2 := px
                                        a2 <<= 2
                                        mem32[drow + a2] = row_c:32
                                        px += 1
                                    end
                                    goto .x_loop
                                elseif t0 ~= 0 then
                                    a2 := px
                                    a2 <<= 2
                                    a0:32 = mem32[drow + a2]
                                    a1 := row_c
                                    invoke blit.blend_over
                                    a2 := px
                                    a2 <<= 2
                                    mem32[drow + a2] = res:32
                                    px += 1
                                    goto .x_loop
                                else
                                    px := t1
                                    goto .x_loop
                                end
                            end
                        end
                    end
                end
            end

            // Full single-pass SDF evaluation for edge/corner/specular/shadow pixel
            a0 := px
            a0 <<= 4
            a0 += 8
            a1 = mem64[stack + frame.py16]
            addr_stack @a2, frame.box
            invoke _sdf_rrect_dist16
            mem64[stack + frame.d16] = res

            a0 := res
            invoke sdf_cov16
            mem64[stack + frame.co] = res

            // Inner fill coverage (0 if outer == 0 or inner box empty)
            t1 = 0
            if res ~= 0 then
                t0 = mem64[stack + frame.has_inner]
                if t0 ~= 0 then
                    a0 = mem64[stack + frame.d16]
                    t0 = mem64[stack + frame.border16]
                    a0 += t0
                    invoke sdf_cov16
                    t1 := res
                end
            end
            mem64[stack + frame.ci] = t1

            // Combine inner body (with specular if in top strip) + border band in one rounding
            t0 = mem64[stack + frame.co]
            if t0 ~= 0 then
                a0 := spec_row_c
                a1 := t1
                a2 := border_c
                a3 := t0
                a3 -= t1
                invoke sdf_combine2
                mem64[stack + frame.p_shape] = res
            else
                t1 = 0
                mem64[stack + frame.p_shape] = t1
            end

            // Exterior shadow contribution (weighted by 255 - co, combined under p_shape)
            t0 = mem64[stack + frame.has_sh]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.co]
                if t1 <u 255 then
                    a0 := px
                    a0 <<= 4
                    a0 += 8
                    a1 = mem64[stack + frame.py16]
                    addr_stack @a2, frame.sh_box
                    invoke _sdf_rrect_dist16
                    // Map shadow distance to falloff weight (0..255)
                    t1 = mem64[stack + frame.sh_blur]
                    if t1 == 0 then
                        a0 := res
                        invoke sdf_cov16
                        a1 := res
                    else
                        if res <=s 0 then
                            a1 = 255
                        elseif res >=s t1 then
                            a1 = 0
                        else
                            a2 := res
                            a2 <<= 8
                            a3 := t1
                            if_arch aarch64
                                udiv @a0, @a2, @a3
                            elseif_arch x86
                                mov rax, @a2
                                xor edx, edx
                                div @a3
                                mov @a0, rax
                            end
                            invoke sdf_smoothstep_inv
                            a1 := res
                        end
                    end
                    if a1 ~= 0 then
                        // Multiply falloff by exterior weight (255 - co)
                        t0 = 255
                        t1 = mem64[stack + frame.co]
                        t0 -= t1
                        a0 := a1
                        a1 := t0
                        invoke blit.mul255
                        if res ~= 0 then
                            a1 := res
                            a0 = mem64[stack + frame.sh_c]
                            invoke _sdf_scale_premul
                            // P = p_shape over shadow = p_shape + shadow*(255 - p_shape.a)
                            // Note: shadow is already scaled by (255 - co) <= (255 - p_shape.a),
                            // and premul-over p_shape on S is exact!
                            a0 := res
                            a1 = mem64[stack + frame.p_shape]
                            invoke blit.blend_over
                            mem64[stack + frame.p_shape] = res
                        end
                    end
                end
            end

            // Single final blend_over onto destination framebuffer
            a1 = mem64[stack + frame.p_shape]
            t0 := a1
            t0 >>= 24
            t0 &= 0xff
            if t0 ~= 0 then
                t1 := px
                t1 <<= 2
                if t0 == 255 then
                    mem32[drow + t1] = a1:32
                else
                    a0:32 = mem32[drow + t1]
                    invoke blit.blend_over
                    t1 := px
                    t1 <<= 2
                    mem32[drow + t1] = res:32
                end
            end

            px += 1
            goto .x_loop

        .y_next:
            t0 = mem64[stack + frame.dstr]
            drow += t0
            py += 1
            goto .y_loop
        .ret:
        end
        ret
    end

// sdf_aa_seg16(arg0=surf:*blit.BlitSurface, arg1=op:*const SdfSeg16)
// Exact 16x AA capsule line segment:
//   - Canonical endpoint ordering guarantees bit-identical output regardless of (a,b) vs (b,a).
//   - Degenerate zero-length segment renders exact disc; hw16 == 0 draws nothing.
//   - Interior pixels use exact perpendicular geometric distance |cross(p-a, b-a)| / len16
//     (zero Q16 projection gaps even on arbitrarily long thin segments, zero per-pixel isqrt!).
sdf_aa_seg16:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, py @ abi.s1, px @ abi.s2, seg_dx @ abi.s3, seg_dy @ abi.s4, col_c @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(surf: u64, ax16: u64, ay16: u64, bx16: u64, by16: u64, hw16: u64, len2: u64, len16: u64, x0: u64, x1: u64, y1: u64, dstr: u64, py16: u64, vy: u64, max_r2: u64), align 16
            mem64[stack + frame.surf] = a0
            t0 = mem64[a0 + blit.BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0:32 = mem32[a1 + SdfSeg16.hw16]
            if t0 == 0 then
                goto .ret
            end
            mem64[stack + frame.hw16] = t0
            col_c:32 = mem32[a1 + SdfSeg16.premul_argb]
            t1 := col_c
            t1 >>= 24
            t1 &= 0xff
            if t1 == 0 then
                goto .ret
            end

            // Load endpoints in signed i64 subpixels and canonically order (a <= b)
            t0:32 = mem32[a1 + SdfSeg16.x0_16]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a1 + SdfSeg16.y0_16]
            t1 <<= 32
            t1 >>>= 32
            a2:32 = mem32[a1 + SdfSeg16.x1_16]
            a2 <<= 32
            a2 >>>= 32
            a3:32 = mem32[a1 + SdfSeg16.y1_16]
            a3 <<= 32
            a3 >>>= 32

            if a2 <s t0 then
                px := t0
                t0 := a2
                a2 := px
                px := t1
                t1 := a3
                a3 := px
            elseif a2 == t0 then
                if a3 <s t1 then
                    px := t1
                    t1 := a3
                    a3 := px
                end
            end
            mem64[stack + frame.ax16] = t0
            mem64[stack + frame.ay16] = t1
            mem64[stack + frame.bx16] = a2
            mem64[stack + frame.by16] = a3

            seg_dx := a2
            seg_dx -= t0
            seg_dy := a3
            seg_dy -= t1

            // len2 = dx^2 + dy^2; len16 = isqrt64_round(len2)
            a0 := seg_dx
            a0 *= a0
            px := seg_dy
            px *= px
            a0 += px
            mem64[stack + frame.len2] = a0
            if a0 ~= 0 then
                invoke isqrt64_round
                mem64[stack + frame.len16] = res
            else
                res = 0
                mem64[stack + frame.len16] = res
            end

            // Early-reject squared distance threshold for endpoint caps: (hw16 + 8)^2
            t0 = mem64[stack + frame.hw16]
            t0 += 8
            t1 := t0
            t1 *= t1
            mem64[stack + frame.max_r2] = t1

            // Bounding box: [min(ax,bx) - (hw+8), max(ax,bx) + (hw+8)] clipped to surf.clip
            a0 = mem64[stack + frame.surf]
            a2 = mem64[stack + frame.ax16]
            a3 = mem64[stack + frame.bx16]
            if a3 <s a2 then
                px := a2
                a2 := a3
                a3 := px
            end
            a2 -= t0
            a2 >>>= 4
            a3 += t0
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_x0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_x1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.width]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            mem64[stack + frame.x0] = a2
            mem64[stack + frame.x1] = a3

            a2 = mem64[stack + frame.ay16]
            a3 = mem64[stack + frame.by16]
            if a3 <s a2 then
                px := a2
                a2 := a3
                a3 := px
            end
            a2 -= t0
            a2 >>>= 4
            a3 += t0
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_y0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_y1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.height]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            py := a2
            mem64[stack + frame.y1] = a3

            t0:32 = mem32[a0 + blit.BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            drow := py
            drow *= t0
            t1 = mem64[a0 + blit.BlitSurface.pixels]
            drow += t1

        .y_loop:
            t0 = mem64[stack + frame.y1]
            if py >=s t0 then
                goto .ret
            end
            t0 := py
            t0 <<= 4
            t0 += 8
            mem64[stack + frame.py16] = t0
            t1 = mem64[stack + frame.ay16]
            t0 -= t1
            mem64[stack + frame.vy] = t0

            px = mem64[stack + frame.x0]
        .x_loop:
            t0 = mem64[stack + frame.x1]
            if px >=s t0 then
                goto .y_next
            end

            // vx = (px*16 + 8) - ax16, vy = py16 - ay16
            a2 := px
            a2 <<= 4
            a2 += 8
            t0 = mem64[stack + frame.ax16]
            a2 -= t0                    // vx
            a3 = mem64[stack + frame.vy] // vy

            t1 = mem64[stack + frame.len2]
            if t1 == 0 then
                // Degenerate zero-length segment -> disc around A
                a0 := a2
                a0 *= a0
                t0 := a3
                t0 *= t0
                a0 += t0
                t0 = mem64[stack + frame.max_r2]
                if a0 >u t0 then
                    goto .x_next
                end
                invoke isqrt64_round
                goto .got_dist
            end

            // dot = vx * seg_dx + vy * seg_dy
            t0 := a2
            t0 *= seg_dx
            a0 := a3
            a0 *= seg_dy
            t0 += a0
            if t0 <=s 0 then
                // Endpoint A cap
                a0 := a2
                a0 *= a0
                t0 := a3
                t0 *= t0
                a0 += t0
                t0 = mem64[stack + frame.max_r2]
                if a0 >u t0 then
                    goto .x_next
                end
                invoke isqrt64_round
                goto .got_dist
            end
            if t0 >=s t1 then
                // Endpoint B cap: ux = (px*16 + 8) - bx16, uy = py16 - by16
                a0 := px
                a0 <<= 4
                a0 += 8
                t0 = mem64[stack + frame.bx16]
                a0 -= t0
                a0 *= a0
                t1 = mem64[stack + frame.py16]
                t0 = mem64[stack + frame.by16]
                t1 -= t0
                t1 *= t1
                a0 += t1
                t0 = mem64[stack + frame.max_r2]
                if a0 >u t0 then
                    goto .x_next
                end
                invoke isqrt64_round
                goto .got_dist
            end

            // Interior body (0 < dot < len2): exact perpendicular distance |vx*dy - vy*dx| / len16
            t0 := a2
            t0 *= seg_dy
            t1 := a3
            t1 *= seg_dx
            t0 -= t1
            if t0 <s 0 then
                t0 = -t0
            end
            a3 = mem64[stack + frame.len16]
            t1 := a3
            t1 >>= 1
            t0 += t1
            if_arch aarch64
                udiv @res, @t0, @a3
            elseif_arch x86
                mov rax, @t0
                xor edx, edx
                div @a3
            end

        .got_dist:
            t0 = mem64[stack + frame.hw16]
            res -= t0
            a0 := res
            invoke sdf_cov16
            if res ~= 0 then
                a1 := res
                a0 := col_c
                invoke _sdf_scale_premul
                t0 := res
                t0 >>= 24
                t0 &= 0xff
                if t0 ~= 0 then
                    t1 := px
                    t1 <<= 2
                    if t0 == 255 then
                        mem32[drow + t1] = res:32
                    else
                        a1 := res
                        a0:32 = mem32[drow + t1]
                        invoke blit.blend_over
                        t1 := px
                        t1 <<= 2
                        mem32[drow + t1] = res:32
                    end
                end
            end

        .x_next:
            px += 1
            goto .x_loop
        .y_next:
            t0 = mem64[stack + frame.dstr]
            drow += t0
            py += 1
            goto .y_loop
        .ret:
        end
        ret
    end

// sdf_round_rect_shadow(arg0=surf:*blit.BlitSurface, arg1=op:*const SdfRoundRectShadow)
// Soft rounded-rect outer drop shadow with hollow caster knockout and complementary smoothstep falloff.
sdf_round_rect_shadow:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let drow @ abi.s0, py @ abi.s1, px @ abi.s2, sh_c @ abi.s3, blur16 @ abi.s4, ko_w @ abi.s5
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(obj_box: u8[40], cast_box: u8[40], x0: u64, x1: u64, y1: u64, dstr: u64, py16: u64, in_x0: u64, in_x1: u64, in_y0: u64, in_y1: u64), align 16
            t0 = mem64[a0 + blit.BlitSurface.pixels]
            if t0 == 0 then
                goto .ret
            end
            t0:32 = mem32[a1 + SdfRoundRectShadow.w]
            t1:32 = mem32[a1 + SdfRoundRectShadow.h]
            if t0 == 0 then
                goto .ret
            end
            if t1 == 0 then
                goto .ret
            end
            sh_c:32 = mem32[a1 + SdfRoundRectShadow.shadow_premul]
            a2 := sh_c
            a2 >>= 24
            a2 &= 0xff
            if a2 == 0 then
                goto .ret
            end
            blur16:32 = mem32[a1 + SdfRoundRectShadow.blur16]

            a2:32 = mem32[a1 + SdfRoundRectShadow.dx16]
            a2 <<= 32
            a2 >>>= 32
            a3:32 = mem32[a1 + SdfRoundRectShadow.dy16]
            a3 <<= 32
            a3 >>>= 32

            // Unoffset, zero-blur exterior shadow draws nothing (no fringe!)
            if blur16 == 0 then
                if a2 == 0 then
                    if a3 == 0 then
                        goto .ret
                    end
                end
            end

            // Clamp r16 <= min(w*8, h*8)
            px:32 = mem32[a1 + SdfRoundRectShadow.r16]
            py := t0
            if t1 <u py then
                py := t1
            end
            py <<= 3
            if px >u py then
                px := py
            end

            // Build unoffset object box (for knockout) and offset caster box (for falloff)
            addr_stack @drow, frame.obj_box
            ko_w:32 = mem32[a1 + SdfRoundRectShadow.x]
            ko_w <<= 32
            ko_w >>>= 32
            ko_w <<= 4
            mem64[drow + _SDF_BOX_X0] = ko_w
            t0 <<= 4
            ko_w += t0
            mem64[drow + _SDF_BOX_X1] = ko_w

            ko_w:32 = mem32[a1 + SdfRoundRectShadow.y]
            ko_w <<= 32
            ko_w >>>= 32
            ko_w <<= 4
            mem64[drow + _SDF_BOX_Y0] = ko_w
            t1 <<= 4
            ko_w += t1
            mem64[drow + _SDF_BOX_Y1] = ko_w
            mem64[drow + _SDF_BOX_R] = px

            addr_stack @py, frame.cast_box
            t0 = mem64[drow + _SDF_BOX_X0]
            t0 += a2
            mem64[py + _SDF_BOX_X0] = t0
            t0 = mem64[drow + _SDF_BOX_X1]
            t0 += a2
            mem64[py + _SDF_BOX_X1] = t0
            t0 = mem64[drow + _SDF_BOX_Y0]
            t0 += a3
            mem64[py + _SDF_BOX_Y0] = t0
            t0 = mem64[drow + _SDF_BOX_Y1]
            t0 += a3
            mem64[py + _SDF_BOX_Y1] = t0
            mem64[py + _SDF_BOX_R] = px

            // Compute fast hollow interior skip box (pixels strictly inside obj with d_obj <= -8)
            // margin_px = ceil((r16 + 8) / 16) = (r16 + 23) >> 4
            t0 := px
            t0 += 23
            t0 >>= 4
            t1 = mem64[drow + _SDF_BOX_X0]
            t1 >>>= 4
            t1 += t0
            mem64[stack + frame.in_x0] = t1
            t1 = mem64[drow + _SDF_BOX_X1]
            t1 >>>= 4
            t1 -= t0
            mem64[stack + frame.in_x1] = t1
            t1 = mem64[drow + _SDF_BOX_Y0]
            t1 >>>= 4
            t1 += t0
            mem64[stack + frame.in_y0] = t1
            t1 = mem64[drow + _SDF_BOX_Y1]
            t1 >>>= 4
            t1 -= t0
            mem64[stack + frame.in_y1] = t1

            // Clip shadow bounding box [cast_x0 - (blur+8), cast_x1 + (blur+8)] against surf.clip
            t0 := blur16
            t0 += 8
            a2 = mem64[py + _SDF_BOX_X0]
            a2 -= t0
            a2 >>>= 4
            a3 = mem64[py + _SDF_BOX_X1]
            a3 += t0
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_x0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_x1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.width]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            mem64[stack + frame.x0] = a2
            mem64[stack + frame.x1] = a3

            a2 = mem64[py + _SDF_BOX_Y0]
            a2 -= t0
            a2 >>>= 4
            a3 = mem64[py + _SDF_BOX_Y1]
            a3 += t0
            a3 += 15
            a3 >>>= 4

            t1:32 = mem32[a0 + blit.BlitSurface.clip_y0]
            t1 <<= 32
            t1 >>>= 32
            if a2 <s t1 then
                a2 := t1
            end
            t1:32 = mem32[a0 + blit.BlitSurface.clip_y1]
            t1 <<= 32
            t1 >>>= 32
            px:32 = mem32[a0 + blit.BlitSurface.height]
            if t1 >s px then
                t1 := px
            end
            if a3 >s t1 then
                a3 := t1
            end
            if a2 >=s a3 then
                goto .ret
            end
            py := a2
            mem64[stack + frame.y1] = a3

            t0:32 = mem32[a0 + blit.BlitSurface.stride_px]
            t0 <<= 2
            mem64[stack + frame.dstr] = t0
            drow := py
            drow *= t0
            t1 = mem64[a0 + blit.BlitSurface.pixels]
            drow += t1

        .y_loop:
            t0 = mem64[stack + frame.y1]
            if py >=s t0 then
                goto .ret
            end
            t0 := py
            t0 <<= 4
            t0 += 8
            mem64[stack + frame.py16] = t0

            px = mem64[stack + frame.x0]
        .x_loop:
            t0 = mem64[stack + frame.x1]
            if px >=s t0 then
                goto .y_next
            end

            // Fast hollow interior skip (zero memory reads/writes under opaque object core!)
            t0 = mem64[stack + frame.in_y0]
            if py >=s t0 then
                t0 = mem64[stack + frame.in_y1]
                if py <s t0 then
                    t0 = mem64[stack + frame.in_x0]
                    if px >=s t0 then
                        t1 = mem64[stack + frame.in_x1]
                        if px <s t1 then
                            px := t1
                            goto .x_loop
                        end
                    end
                end
            end

            // 1. Evaluate unoffset object SDF for hollow knockout: ko_w = 255 - cov(d_obj)
            a0 := px
            a0 <<= 4
            a0 += 8
            a1 = mem64[stack + frame.py16]
            addr_stack @a2, frame.obj_box
            invoke _sdf_rrect_dist16
            a0 := res
            invoke sdf_cov16
            if res == 255 then
                goto .x_next
            end
            ko_w = 255
            ko_w -= res

            // 2. Evaluate offset caster SDF for smoothstep falloff
            a0 := px
            a0 <<= 4
            a0 += 8
            a1 = mem64[stack + frame.py16]
            addr_stack @a2, frame.cast_box
            invoke _sdf_rrect_dist16

            if blur16 == 0 then
                a0 := res
                invoke sdf_cov16
                a0 := res
            else
                if res <=s 0 then
                    a0 = 255
                elseif res >=s blur16 then
                    goto .x_next
                else
                    a2 := res
                    a2 <<= 8
                    if_arch aarch64
                        udiv @a0, @a2, @blur16
                    elseif_arch x86
                        mov rax, @a2
                        xor edx, edx
                        div @blur16
                        mov @a0, rax
                    end
                    invoke sdf_smoothstep_inv
                    a0 := res
                end
            end
            if a0 == 0 then
                goto .x_next
            end

            // Combined shadow alpha = mul255(falloff, ko_w)
            a1 := ko_w
            invoke blit.mul255
            if res ~= 0 then
                a1 := res
                a0 := sh_c
                invoke _sdf_scale_premul
                t0 := res
                t0 >>= 24
                t0 &= 0xff
                if t0 ~= 0 then
                    t1 := px
                    t1 <<= 2
                    if t0 == 255 then
                        mem32[drow + t1] = res:32
                    else
                        a1 := res
                        a0:32 = mem32[drow + t1]
                        invoke blit.blend_over
                        t1 := px
                        t1 <<= 2
                        mem32[drow + t1] = res:32
                    end
                end
            end

        .x_next:
            px += 1
            goto .x_loop
        .y_next:
            t0 = mem64[stack + frame.dstr]
            drow += t0
            py += 1
            goto .y_loop
        .ret:
        end
        ret
    end

end
