// std/gfx/geom.asm — Layer 1: Freestanding Dual-Arch Integer Geometry, Q16.16 Fixed-Point & Damage Coalescer
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), pure integer (zero FP/SIMD required).
// Regions: text (0 bytes emitted on import)
//
// Conventions:
//   - Q16.16 fixed-point: signed 64-bit raw integer with 16 fractional bits (1.0 == 65536 == Q16_ONE).
//   - RectI32: half-open integer rectangle [x0, x1) x [y0, y1). Empty iff x0 >= x1 || y0 >= y1.
//   - DamageRegion: caller-owned RectI32 array of arbitrary capacity (cap >= 1), deterministic O(N)
//     non-overlapping coalescer (falls back to single overall bounds rect on overflow or cascade).

if_arch x86
    bits 64
end

// ---- Fixed-Point Constants ----

Q16_SHIFT = 16
Q16_ONE   = 65536
Q16_HALF  = 32768

// ---- Caller-Owned Structs ----

// Half-open signed 32-bit rectangle [x0, x1) x [y0, y1) (16 bytes, align 4)
struct RectI32, layout=c
    x0: i32 // hydro: i32
    y0: i32 // hydro: i32
    x1: i32 // hydro: i32
    y1: i32 // hydro: i32
end

assert RectI32.SIZE  == 16
assert RectI32.ALIGN == 4
assert RectI32.x0    == 0
assert RectI32.y0    == 4
assert RectI32.x1    == 8
assert RectI32.y1    == 12

// Caller-backed non-overlapping N-rect damage coalescer (32 bytes, align 8)
struct DamageRegion, layout=c
    rects:  u64     // hydro: *RectI32
    cap:    u32     // hydro: u32
    count:  u32     // hydro: u32
    bounds: RectI32
end

assert DamageRegion.SIZE   == 32
assert DamageRegion.ALIGN  == 8
assert DamageRegion.rects  == 0
assert DamageRegion.cap    == 8
assert DamageRegion.count  == 12
assert DamageRegion.bounds == 16

// ---- Routine Contracts ----

// hydro: function mul_q16(out: *i64, a: i64, b: i64): i64
// Exact checked signed Q16.16 multiply (nearest, ties away from zero). Returns 0 ok, -1 overflow (*out unchanged).
contract mul_q16
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function div_q16(out: *i64, a: i64, b: i64): i64
// Exact checked signed Q16.16 divide (nearest, ties away from zero). Returns 0 ok, -1 div0/overflow (*out unchanged).
contract div_q16
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// hydro: function pt_to_px_rect(out: *RectI32, x_pt: i32, y_pt: i32, w_pt: i32, h_pt: i32, scale_q16: u32): i64
// Edge-snapped rect transform: snaps [E(x), E(x+w)) x [E(y), E(y+h)) with E(v) = floor((v*s + 32768) / 65536).
// Eliminates 1px seams/overlaps at fractional scales (1.25x, 1.5x, etc.). Returns 0 ok, -1 invalid/overflow.
contract pt_to_px_rect
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

// hydro: function checked_surface_bytes(w: u32, h: u32, stride_px: u32, bytes_pp: u32, buffers: u32): u64
// Returns total allocation bytes (stride_px * h * bytes_pp * buffers), or 0 on invalid dims or overflow.
contract checked_surface_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function checked_view_bytes(w: u32, h: u32, stride_px: u32, bytes_pp: u32): u64
// Returns minimum accessible footprint (((h - 1) * stride_px + w) * bytes_pp), or 0 on invalid dims or overflow.
contract checked_view_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function rect_is_empty(r: *const RectI32): bool
contract rect_is_empty
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function rect_contains_pt(r: *const RectI32, x: i32, y: i32): bool
contract rect_contains_pt
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function rect_union(out: *RectI32, a: *const RectI32, b: *const RectI32)
contract rect_union
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function rect_intersect(out: *RectI32, a: *const RectI32, b: *const RectI32): bool
// Computes intersection into *out (canonical {0,0,0,0} if empty). Returns true iff non-empty.
contract rect_intersect
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function rect_inflate(out: *RectI32, r: *const RectI32, dx: i32, dy: i32)
// Outwardly expands non-empty rect by (dx, dy) with saturating i32 clamping; empty stays {0,0,0,0}.
contract rect_inflate
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function damage_init(reg: *DamageRegion, buf: *RectI32, cap: u32): i64
// Initializes caller-backed DamageRegion (requires reg != 0, buf != 0, cap >= 1). Returns 0 ok, -1 err.
contract damage_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function damage_clear(reg: *DamageRegion)
contract damage_clear
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function damage_add(reg: *DamageRegion, r: *const RectI32)
// Deterministic O(N) non-overlapping coalescer; collapses to overall bounds on cascade or overflow.
contract damage_add
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// Internal helper: snap single signed 64-bit edge v with u32 scale_q16 -> (snapped_i64: ret0, ok: ret1)
contract _geom_snap_edge
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding)
// ============================================================================

region text, align=16

// _geom_snap_edge(arg0=v:i64, arg1=scale_q16:u32) -> (ret0=snapped_i64, ret1=1 if fits i32 else 0)
// Computes E(v, s) = floor((v * s + 32768) / 65536) exactly for any |v| <= 2^32, u32 scale.
_geom_snap_edge:
    do
        let v @ abi.arg0, sc @ abi.arg1, neg @ abi.arg2, rem @ abi.arg3
        let res @ abi.ret0, ok @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        sc:32 := sc:32
        neg = 0
        if v <s 0 then
            neg = 1
            v = -v
        end
        // |v| <= 2^32 and sc < 2^32, so u64 product p = |v| * sc can only reach 2^64 - 2^32 (no u64 wrap!)
        // Wait: if |v| == 2^32 and sc == 2^32 - 1, p = 2^64 - 2^32 < 2^64! Exact in u64!
        t0 = v
        t0 *= sc
        rem = t0
        rem &= 0xffff
        t0 >>= 16
        if neg == 0 then
            movi @t1, 32768
            if rem >=u t1 then
                t0 += 1
            end
            // Check fits i32 (<= 0x7fffffff)
            movi @t1, 0x7fffffff
            if t0 >u t1 then
                res = 0
                ok = 0
                ret
            end
            res := t0
            ok = 1
            ret
        else
            // Negative: floor((-p + 32768) / 65536) = -(floor((p - 32769) / 65536) + 1)
            // Equivalent: if rem > 32768 then q += 1; result = -q
            movi @t1, 32768
            if rem >u t1 then
                t0 += 1
            end
            // Check fits i32 (q <= 0x80000000)
            movi @t1, 0x80000000
            if t0 >u t1 then
                res = 0
                ok = 0
                ret
            end
            res := t0
            res = -res
            ok = 1
            ret
        end
    end

// mul_q16(arg0=out:*i64, arg1=a:i64, arg2=b:i64) -> ret0=0 ok / -1 overflow
// Exact 128-bit unsigned magnitude product, nearest ties-away-from-zero, checked i64 range.
mul_q16:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_out @ abi.s0, s_a @ abi.s1, s_b @ abi.s2, s_neg @ abi.s3, s_hi @ abi.s4
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if a0 == 0 then
                r0 = -1
                goto .ret
            end
            s_out := a0
            s_neg = 0
            s_a := a1
            if s_a <s 0 then
                s_neg ^= 1
                s_a = -s_a          // unsigned magnitude (INT64_MIN -> 2^63)
            end
            s_b := a2
            if s_b <s 0 then
                s_neg ^= 1
                s_b = -s_b
            end

            // 128-bit unsigned multiply: (s_hi : t0) = s_a * s_b
            if_arch aarch64
                mul   @t0, @s_a, @s_b
                umulh @s_hi, @s_a, @s_b
            elseif_arch x86
                mov   rax, @s_a
                mul   @s_b
                mov   @t0, rax
                mov   @s_hi, rdx
            end

            // Shift right 16 bits with nearest ties-away-from-zero (+ 32768)
            // First add 32768 to 128-bit (s_hi : t0)
            movi @t1, 32768
            if_arch aarch64
                adds @t0, @t0, @t1
                adc  @s_hi, @s_hi, xzr
            elseif_arch x86
                add  @t0, @t1
                adc  @s_hi, 0
            end

            // Result exceeds 64 bits if s_hi >= 65536 (i.e. (s_hi >> 16) != 0)
            t1 := s_hi
            t1 >>= 16
            if t1 ~= 0 then
                r0 = -1
                goto .ret
            end

            // mag_q = (s_hi << 48) | (t0 >> 16)
            t0 >>= 16
            s_hi <<= 48
            t0 |= s_hi

            if s_neg == 0 then
                movi @t1, 0x7fffffffffffffff
                if t0 >u t1 then
                    r0 = -1
                    goto .ret
                end
                mem64[s_out] = t0
            else
                movi @t1, 0x8000000000000000
                if t0 >u t1 then
                    r0 = -1
                    goto .ret
                end
                t0 = -t0
                mem64[s_out] = t0
            end
            r0 = 0
        .ret:
        end
        ret
    end

// div_q16(arg0=out:*i64, arg1=a:i64, arg2=b:i64) -> ret0=0 ok / -1 div0 or overflow
// Exact unsigned magnitude division + 16 remainder-doubling fractional bits, nearest ties-away-from-zero.
div_q16:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_out @ abi.s0, s_mag_a @ abi.s1, s_mag_b @ abi.s2, s_q @ abi.s3, s_rem @ abi.s4
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_neg: u64), align 16
            if a0 == 0 then
                r0 = -1
                goto .ret
            end
            if a2 == 0 then
                r0 = -1
                goto .ret
            end
            s_out := a0
            t0 = 0
            s_mag_a := a1
            if s_mag_a <s 0 then
                t0 ^= 1
                s_mag_a = -s_mag_a
            end
            s_mag_b := a2
            if s_mag_b <s 0 then
                t0 ^= 1
                s_mag_b = -s_mag_b
            end
            mem64[stack + frame.is_neg] = t0

            // Integer part: (s_q, s_rem) = divmod_u64(s_mag_a, s_mag_b)
            if_arch aarch64
                udiv @s_q, @s_mag_a, @s_mag_b
                msub @s_rem, @s_q, @s_mag_b, @s_mag_a
            elseif_arch x86
                mov  rax, @s_mag_a
                xor  edx, edx
                div  @s_mag_b
                mov  @s_q, rax
                mov  @s_rem, rdx
            end

            // Integer part must fit in <= 48 bits before shifting left 16
            movi @t0, 0x800000000000
            if s_q >u t0 then
                r0 = -1
                goto .ret
            end

            // Generate 16 fractional quotient bits via overflow-safe remainder doubling
            // Note: s_rem < s_mag_b always; test (s_rem >= s_mag_b - s_rem) avoids 2*s_rem overflow!
            a1 = 16
            while a1 ~= 0 do
                s_q <<= 1
                t0 := s_mag_b
                t0 -= s_rem
                if s_rem >=u t0 then
                    s_rem -= t0
                    s_q |= 1
                else
                    s_rem <<= 1
                end
                a1 -= 1
            end

            // Nearest, ties away from zero: round up iff 2*s_rem >= s_mag_b (i.e. s_rem >= s_mag_b - s_rem)
            t0 := s_mag_b
            t0 -= s_rem
            if s_rem >=u t0 then
                s_q += 1
                if s_q == 0 then
                    r0 = -1
                    goto .ret
                end
            end

            t0 = mem64[stack + frame.is_neg]
            if t0 == 0 then
                movi @t1, 0x7fffffffffffffff
                if s_q >u t1 then
                    r0 = -1
                    goto .ret
                end
                mem64[s_out] = s_q
            else
                movi @t1, 0x8000000000000000
                if s_q >u t1 then
                    r0 = -1
                    goto .ret
                end
                s_q = -s_q
                mem64[s_out] = s_q
            end
            r0 = 0
        .ret:
        end
        ret
    end

// pt_to_px_rect(arg0=out:*RectI32, arg1=x_pt:i32, arg2=y_pt:i32, arg3=w_pt:i32, arg4=h_pt:i32, arg5=scale_q16:u32) -> ret0=0 ok / -1 err
pt_to_px_rect:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_out @ abi.s0, s_x @ abi.s1, s_y @ abi.s2, s_w @ abi.s3, s_h @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sc: u64, rx0: u64, ry0: u64, rx1: u64, ry1: u64), align 16
            if a0 == 0 then
                r0 = -1
                goto .ret
            end
            a5:32 := a5:32
            if a5 == 0 then
                r0 = -1
                goto .ret
            end
            s_out := a0
            mem64[stack + frame.sc] = a5

            // Sign-extend i32 args to i64
            s_x := a1
            s_x <<= 32
            s_x >>>= 32
            s_y := a2
            s_y <<= 32
            s_y >>>= 32
            s_w := a3
            s_w <<= 32
            s_w >>>= 32
            s_h := a4
            s_h <<= 32
            s_h >>>= 32

            if s_w <s 0 then
                r0 = -1
                goto .ret
            end
            if s_h <s 0 then
                r0 = -1
                goto .ret
            end

            // Zero extent -> canonical empty {0, 0, 0, 0}
            if s_w == 0 then
                goto .empty
            end
            if s_h == 0 then
                goto .empty
            end

            // Snap all 4 absolute edges with single edge function E(v, sc)
            a0 := s_x
            a1 = mem64[stack + frame.sc]
            invoke _geom_snap_edge
            if r1 == 0 then
                r0 = -1
                goto .ret
            end
            mem64[stack + frame.rx0] = r0

            a0 := s_y
            a1 = mem64[stack + frame.sc]
            invoke _geom_snap_edge
            if r1 == 0 then
                r0 = -1
                goto .ret
            end
            mem64[stack + frame.ry0] = r0

            a0 := s_x
            a0 += s_w               // widened i64 sum
            a1 = mem64[stack + frame.sc]
            invoke _geom_snap_edge
            if r1 == 0 then
                r0 = -1
                goto .ret
            end
            mem64[stack + frame.rx1] = r0

            a0 := s_y
            a0 += s_h               // widened i64 sum
            a1 = mem64[stack + frame.sc]
            invoke _geom_snap_edge
            if r1 == 0 then
                r0 = -1
                goto .ret
            end
            mem64[stack + frame.ry1] = r0

            // All 4 edges fit i32; if snapped rect is empty (e.g. tiny tile at <1x), canonicalize to {0,0,0,0}
            a0 = mem64[stack + frame.rx0]
            a1 = mem64[stack + frame.rx1]
            if a0 >=s a1 then
                goto .empty
            end
            a2 = mem64[stack + frame.ry0]
            a3 = mem64[stack + frame.ry1]
            if a2 >=s a3 then
                goto .empty
            end

            mem32[s_out + RectI32.x0] = a0:32
            mem32[s_out + RectI32.y0] = a2:32
            mem32[s_out + RectI32.x1] = a1:32
            mem32[s_out + RectI32.y1] = a3:32
            r0 = 0
            goto .ret

        .empty:
            t0 = 0
            mem32[s_out + RectI32.x0] = t0:32
            mem32[s_out + RectI32.y0] = t0:32
            mem32[s_out + RectI32.x1] = t0:32
            mem32[s_out + RectI32.y1] = t0:32
            r0 = 0
        .ret:
        end
        ret
    end

// checked_surface_bytes(arg0=w:u32, arg1=h:u32, arg2=stride_px:u32, arg3=bytes_pp:u32, arg4=buffers:u32) -> ret0=u64 (0 on invalid/overflow)
checked_surface_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_row @ abi.s0, s_h @ abi.s1, s_bufs @ abi.s2
        frame save abi.s0, abi.s1, abi.s2, align 16
            a0:32 := a0:32
            a1:32 := a1:32
            a2:32 := a2:32
            a3:32 := a3:32
            a4:32 := a4:32

            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            if a1 == 0 then
                r0 = 0
                goto .ret
            end
            if a2 <u a0 then
                r0 = 0
                goto .ret
            end
            if a3 == 0 then
                r0 = 0
                goto .ret
            end
            if a4 == 0 then
                r0 = 0
                goto .ret
            end

            // row_bytes = stride_px * bytes_pp (u32*u32 fits u64); reject row_bytes > INT32_MAX
            s_row := a2
            s_row *= a3
            movi @t0, 0x7fffffff
            if s_row >u t0 then
                r0 = 0
                goto .ret
            end

            s_h := a1
            s_bufs := a4

            // frame_bytes = row_bytes * h (checked 128-bit)
            if_arch aarch64
                mul   @t0, @s_row, @s_h
                umulh @t1, @s_row, @s_h
            elseif_arch x86
                mov   rax, @s_row
                mul   @s_h
                mov   @t0, rax
                mov   @t1, rdx
            end
            if t1 ~= 0 then
                r0 = 0
                goto .ret
            end
            s_row := t0

            // total = frame_bytes * buffers (checked 128-bit, also require <= INT64_MAX for signed ptr arithmetic)
            if_arch aarch64
                mul   @t0, @s_row, @s_bufs
                umulh @t1, @s_row, @s_bufs
            elseif_arch x86
                mov   rax, @s_row
                mul   @s_bufs
                mov   @t0, rax
                mov   @t1, rdx
            end
            if t1 ~= 0 then
                r0 = 0
                goto .ret
            end
            movi @t1, 0x7fffffffffffffff
            if t0 >u t1 then
                r0 = 0
                goto .ret
            end
            r0 := t0
        .ret:
        end
        ret
    end

// checked_view_bytes(arg0=w:u32, arg1=h:u32, arg2=stride_px:u32, arg3=bytes_pp:u32) -> ret0=u64 (0 on invalid/overflow)
// Computes ((h - 1) * stride_px + w) * bytes_pp for borrowed subviews without requiring last-row trailing padding.
checked_view_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_px @ abi.s0, s_bpp @ abi.s1
        frame save abi.s0, abi.s1, align 16
            a0:32 := a0:32
            a1:32 := a1:32
            a2:32 := a2:32
            a3:32 := a3:32

            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            if a1 == 0 then
                r0 = 0
                goto .ret
            end
            if a2 <u a0 then
                r0 = 0
                goto .ret
            end
            if a3 == 0 then
                r0 = 0
                goto .ret
            end

            // Reject row_bytes > INT32_MAX
            t0 := a2
            t0 *= a3
            movi @t1, 0x7fffffff
            if t0 >u t1 then
                r0 = 0
                goto .ret
            end

            // pixels_span = (h - 1) * stride_px + w (fits u64: (2^32-2)*(2^32-1) + (2^32-1) < 2^64)
            s_px := a1
            s_px -= 1
            s_px *= a2
            s_px += a0
            s_bpp := a3

            if_arch aarch64
                mul   @t0, @s_px, @s_bpp
                umulh @t1, @s_px, @s_bpp
            elseif_arch x86
                mov   rax, @s_px
                mul   @s_bpp
                mov   @t0, rax
                mov   @t1, rdx
            end
            if t1 ~= 0 then
                r0 = 0
                goto .ret
            end
            movi @t1, 0x7fffffffffffffff
            if t0 >u t1 then
                r0 = 0
                goto .ret
            end
            r0 := t0
        .ret:
        end
        ret
    end

// rect_is_empty(arg0=r:*const RectI32) -> ret0=1 if empty else 0
rect_is_empty:
    do
        let r @ abi.arg0, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if r == 0 then
            res = 1
            ret
        end
        t0:32 = mem32[r + RectI32.x0]
        t0 <<= 32
        t0 >>>= 32
        t1:32 = mem32[r + RectI32.x1]
        t1 <<= 32
        t1 >>>= 32
        if t0 >=s t1 then
            res = 1
            ret
        end
        t0:32 = mem32[r + RectI32.y0]
        t0 <<= 32
        t0 >>>= 32
        t1:32 = mem32[r + RectI32.y1]
        t1 <<= 32
        t1 >>>= 32
        if t0 >=s t1 then
            res = 1
            ret
        end
        res = 0
        ret
    end

// rect_contains_pt(arg0=r:*const RectI32, arg1=x:i32, arg2=y:i32) -> ret0=1 if inside [x0,x1)x[y0,y1)
rect_contains_pt:
    do
        let r @ abi.arg0, px @ abi.arg1, py @ abi.arg2, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if r == 0 then
            res = 0
            ret
        end
        px <<= 32
        px >>>= 32
        py <<= 32
        py >>>= 32

        t0:32 = mem32[r + RectI32.x0]
        t0 <<= 32
        t0 >>>= 32
        t1:32 = mem32[r + RectI32.x1]
        t1 <<= 32
        t1 >>>= 32
        if t0 >=s t1 then
            res = 0
            ret
        end
        if px <s t0 then
            res = 0
            ret
        end
        if px >=s t1 then
            res = 0
            ret
        end

        t0:32 = mem32[r + RectI32.y0]
        t0 <<= 32
        t0 >>>= 32
        t1:32 = mem32[r + RectI32.y1]
        t1 <<= 32
        t1 >>>= 32
        if t0 >=s t1 then
            res = 0
            ret
        end
        if py <s t0 then
            res = 0
            ret
        end
        if py >=s t1 then
            res = 0
            ret
        end
        res = 1
        ret
    end

// rect_union(arg0=out:*RectI32, arg1=a:*const RectI32, arg2=b:*const RectI32)
// Bounding union ignoring empty operands; safe when out aliases a or b.
rect_union:
    do
        let outp @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2
        let ax0 @ abi.arg3, ay0 @ abi.arg4, ax1 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let ay1 @ abi.s0, bx0 @ abi.s1, by0 @ abi.s2, bx1 @ abi.s3, by1 @ abi.s4
        if outp == 0 then
            ret
        end
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            // Load a (or empty)
            ax0 = 0
            ay0 = 0
            ax1 = 0
            ay1 = 0
            if pa ~= 0 then
                ax0:32 = mem32[pa + RectI32.x0]
                ax0 <<= 32
                ax0 >>>= 32
                ay0:32 = mem32[pa + RectI32.y0]
                ay0 <<= 32
                ay0 >>>= 32
                ax1:32 = mem32[pa + RectI32.x1]
                ax1 <<= 32
                ax1 >>>= 32
                ay1:32 = mem32[pa + RectI32.y1]
                ay1 <<= 32
                ay1 >>>= 32
            end
            // Load b (or empty)
            bx0 = 0
            by0 = 0
            bx1 = 0
            by1 = 0
            if pb ~= 0 then
                bx0:32 = mem32[pb + RectI32.x0]
                bx0 <<= 32
                bx0 >>>= 32
                by0:32 = mem32[pb + RectI32.y0]
                by0 <<= 32
                by0 >>>= 32
                bx1:32 = mem32[pb + RectI32.x1]
                bx1 <<= 32
                bx1 >>>= 32
                by1:32 = mem32[pb + RectI32.y1]
                by1 <<= 32
                by1 >>>= 32
            end

            // Check emptiness of a (t0=1 if non-empty) and b (t1=1 if non-empty)
            t0 = 0
            if ax0 <s ax1 then
                if ay0 <s ay1 then
                    t0 = 1
                end
            end
            t1 = 0
            if bx0 <s bx1 then
                if by0 <s by1 then
                    t1 = 1
                end
            end

            if t0 == 0 then
                if t1 == 0 then
                    t0 = 0
                    mem32[outp + RectI32.x0] = t0:32
                    mem32[outp + RectI32.y0] = t0:32
                    mem32[outp + RectI32.x1] = t0:32
                    mem32[outp + RectI32.y1] = t0:32
                else
                    mem32[outp + RectI32.x0] = bx0:32
                    mem32[outp + RectI32.y0] = by0:32
                    mem32[outp + RectI32.x1] = bx1:32
                    mem32[outp + RectI32.y1] = by1:32
                end
            elseif t1 == 0 then
                mem32[outp + RectI32.x0] = ax0:32
                mem32[outp + RectI32.y0] = ay0:32
                mem32[outp + RectI32.x1] = ax1:32
                mem32[outp + RectI32.y1] = ay1:32
            else
                if bx0 <s ax0 then
                    ax0 := bx0
                end
                if by0 <s ay0 then
                    ay0 := by0
                end
                if bx1 >s ax1 then
                    ax1 := bx1
                end
                if by1 >s ay1 then
                    ay1 := by1
                end
                mem32[outp + RectI32.x0] = ax0:32
                mem32[outp + RectI32.y0] = ay0:32
                mem32[outp + RectI32.x1] = ax1:32
                mem32[outp + RectI32.y1] = ay1:32
            end
        end
        ret
    end

// rect_intersect(arg0=out:*RectI32, arg1=a:*const RectI32, arg2=b:*const RectI32) -> ret0=1 if non-empty else 0
// Safe when out aliases a or b; writes canonical {0,0,0,0} when empty.
rect_intersect:
    do
        let outp @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2
        let ax0 @ abi.arg3, ay0 @ abi.arg4, ax1 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ay1 @ abi.s0, bx0 @ abi.s1, by0 @ abi.s2, bx1 @ abi.s3, by1 @ abi.s4
        if outp == 0 then
            res = 0
            ret
        end
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if pa == 0 then
                goto .empty
            end
            if pb == 0 then
                goto .empty
            end
            ax0:32 = mem32[pa + RectI32.x0]
            ax0 <<= 32
            ax0 >>>= 32
            ay0:32 = mem32[pa + RectI32.y0]
            ay0 <<= 32
            ay0 >>>= 32
            ax1:32 = mem32[pa + RectI32.x1]
            ax1 <<= 32
            ax1 >>>= 32
            ay1:32 = mem32[pa + RectI32.y1]
            ay1 <<= 32
            ay1 >>>= 32

            bx0:32 = mem32[pb + RectI32.x0]
            bx0 <<= 32
            bx0 >>>= 32
            by0:32 = mem32[pb + RectI32.y0]
            by0 <<= 32
            by0 >>>= 32
            bx1:32 = mem32[pb + RectI32.x1]
            bx1 <<= 32
            bx1 >>>= 32
            by1:32 = mem32[pb + RectI32.y1]
            by1 <<= 32
            by1 >>>= 32

            if bx0 >s ax0 then
                ax0 := bx0
            end
            if by0 >s ay0 then
                ay0 := by0
            end
            if bx1 <s ax1 then
                ax1 := bx1
            end
            if by1 <s ay1 then
                ay1 := by1
            end

            if ax0 <s ax1 then
                if ay0 <s ay1 then
                    mem32[outp + RectI32.x0] = ax0:32
                    mem32[outp + RectI32.y0] = ay0:32
                    mem32[outp + RectI32.x1] = ax1:32
                    mem32[outp + RectI32.y1] = ay1:32
                    res = 1
                    goto .ret
                end
            end
        .empty:
            t0 = 0
            mem32[outp + RectI32.x0] = t0:32
            mem32[outp + RectI32.y0] = t0:32
            mem32[outp + RectI32.x1] = t0:32
            mem32[outp + RectI32.y1] = t0:32
            res = 0
        .ret:
        end
        ret
    end

// rect_inflate(arg0=out:*RectI32, arg1=r:*const RectI32, arg2=dx:i32, arg3=dy:i32)
// Outwardly expands non-empty rect by dx on left/right and dy on top/bottom (saturating i32).
rect_inflate:
    do
        let outp @ abi.arg0, pr @ abi.arg1, idx @ abi.arg2, idy @ abi.arg3
        let rx0 @ abi.arg4, ry0 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let rx1 @ abi.s0, ry1 @ abi.s1, imin @ abi.s2, imax @ abi.s3
        if outp == 0 then
            ret
        end
        frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if pr == 0 then
                goto .empty
            end
            idx <<= 32
            idx >>>= 32
            idy <<= 32
            idy >>>= 32

            rx0:32 = mem32[pr + RectI32.x0]
            rx0 <<= 32
            rx0 >>>= 32
            ry0:32 = mem32[pr + RectI32.y0]
            ry0 <<= 32
            ry0 >>>= 32
            rx1:32 = mem32[pr + RectI32.x1]
            rx1 <<= 32
            rx1 >>>= 32
            ry1:32 = mem32[pr + RectI32.y1]
            ry1 <<= 32
            ry1 >>>= 32

            if rx0 >=s rx1 then
                goto .empty
            end
            if ry0 >=s ry1 then
                goto .empty
            end

            movi @imax, 0x7fffffff
            movi @imin, -0x80000000

            rx0 -= idx
            if rx0 <s imin then
                rx0 := imin
            elseif rx0 >s imax then
                rx0 := imax
            end
            ry0 -= idy
            if ry0 <s imin then
                ry0 := imin
            elseif ry0 >s imax then
                ry0 := imax
            end
            rx1 += idx
            if rx1 <s imin then
                rx1 := imin
            elseif rx1 >s imax then
                rx1 := imax
            end
            ry1 += idy
            if ry1 <s imin then
                ry1 := imin
            elseif ry1 >s imax then
                ry1 := imax
            end

            if rx0 >=s rx1 then
                goto .empty
            end
            if ry0 >=s ry1 then
                goto .empty
            end

            mem32[outp + RectI32.x0] = rx0:32
            mem32[outp + RectI32.y0] = ry0:32
            mem32[outp + RectI32.x1] = rx1:32
            mem32[outp + RectI32.y1] = ry1:32
            goto .ret

        .empty:
            t0 = 0
            mem32[outp + RectI32.x0] = t0:32
            mem32[outp + RectI32.y0] = t0:32
            mem32[outp + RectI32.x1] = t0:32
            mem32[outp + RectI32.y1] = t0:32
        .ret:
        end
        ret
    end

// damage_init(arg0=reg:*DamageRegion, arg1=buf:*RectI32, arg2=cap:u32) -> ret0=0 ok / -1 err
damage_init:
    do
        let reg @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0
        if reg == 0 then
            res = -1
            ret
        end
        if buf == 0 then
            res = -1
            ret
        end
        cap:32 := cap:32
        if cap == 0 then
            res = -1
            ret
        end
        mem64[reg + DamageRegion.rects] = buf
        mem32[reg + DamageRegion.cap] = cap:32
        t0 = 0
        mem32[reg + DamageRegion.count] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.x0] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.y0] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.x1] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.y1] = t0:32
        res = 0
        ret
    end

// damage_clear(arg0=reg:*DamageRegion)
damage_clear:
    do
        let reg @ abi.arg0
        let t0 @ abi.t0
        if reg == 0 then
            ret
        end
        t0 = 0
        mem32[reg + DamageRegion.count] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.x0] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.y0] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.x1] = t0:32
        mem32[reg + DamageRegion.bounds + RectI32.y1] = t0:32
        ret
    end

// damage_add(arg0=reg:*DamageRegion, arg1=r:*const RectI32)
// Deterministic O(N) non-overlapping coalescer:
//   1. Ignore empty input; snapshot input (safe even if r aliases an entry in reg.rects).
//   2. If contained in any existing rect -> no-op.
//   3. Update reg.bounds = union(reg.bounds, r).
//   4. Single stable pass: merge r with any entry that intersects or shares a positive-length edge,
//      compacting survivors in place.
//   5. Verify merged r does not overlap any earlier survivor (cascade check); if it does, or if
//      survivor_cnt == cap, collapse cleanly to [reg.bounds] (count = 1). Else append merged r.
damage_add:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let s_reg @ abi.s0, s_arr @ abi.s1, s_cnt @ abi.s2, s_i @ abi.s3, s_w @ abi.s4
        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rx0: u64, ry0: u64, rx1: u64, ry1: u64, ex0: u64, ey0: u64, ex1: u64, ey1: u64, did_merge: u64), align 16
            s_reg := a0
            s_arr = mem64[s_reg + DamageRegion.rects]
            if s_arr == 0 then
                goto .ret
            end
            t0:32 = mem32[s_reg + DamageRegion.cap]
            if t0 == 0 then
                goto .ret
            end

            // Snapshot incoming rect into i64 locals
            t0:32 = mem32[a1 + RectI32.x0]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a1 + RectI32.x1]
            t1 <<= 32
            t1 >>>= 32
            if t0 >=s t1 then
                goto .ret
            end
            mem64[stack + frame.rx0] = t0
            mem64[stack + frame.rx1] = t1

            t0:32 = mem32[a1 + RectI32.y0]
            t0 <<= 32
            t0 >>>= 32
            t1:32 = mem32[a1 + RectI32.y1]
            t1 <<= 32
            t1 >>>= 32
            if t0 >=s t1 then
                goto .ret
            end
            mem64[stack + frame.ry0] = t0
            mem64[stack + frame.ry1] = t1

            s_cnt:32 = mem32[s_reg + DamageRegion.count]

            // Fast containment check: if any existing rect contains incoming r, return immediately
            s_i = 0
            while s_i <u s_cnt do
                a2 := s_i
                a2 <<= 4
                a2 += s_arr
                t0:32 = mem32[a2 + RectI32.x0]
                t0 <<= 32
                t0 >>>= 32
                t1 = mem64[stack + frame.rx0]
                if t0 <=s t1 then
                    t0:32 = mem32[a2 + RectI32.x1]
                    t0 <<= 32
                    t0 >>>= 32
                    t1 = mem64[stack + frame.rx1]
                    if t0 >=s t1 then
                        t0:32 = mem32[a2 + RectI32.y0]
                        t0 <<= 32
                        t0 >>>= 32
                        t1 = mem64[stack + frame.ry0]
                        if t0 <=s t1 then
                            t0:32 = mem32[a2 + RectI32.y1]
                            t0 <<= 32
                            t0 >>>= 32
                            t1 = mem64[stack + frame.ry1]
                            if t0 >=s t1 then
                                goto .ret
                            end
                        end
                    end
                end
                s_i += 1
            end

            // Update reg.bounds = union(reg.bounds, incoming r)
            if s_cnt == 0 then
                t0 = mem64[stack + frame.rx0]
                mem32[s_reg + DamageRegion.bounds + RectI32.x0] = t0:32
                t0 = mem64[stack + frame.ry0]
                mem32[s_reg + DamageRegion.bounds + RectI32.y0] = t0:32
                t0 = mem64[stack + frame.rx1]
                mem32[s_reg + DamageRegion.bounds + RectI32.x1] = t0:32
                t0 = mem64[stack + frame.ry1]
                mem32[s_reg + DamageRegion.bounds + RectI32.y1] = t0:32
            else
                t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.x0]
                t0 <<= 32
                t0 >>>= 32
                t1 = mem64[stack + frame.rx0]
                if t1 <s t0 then
                    mem32[s_reg + DamageRegion.bounds + RectI32.x0] = t1:32
                end
                t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.y0]
                t0 <<= 32
                t0 >>>= 32
                t1 = mem64[stack + frame.ry0]
                if t1 <s t0 then
                    mem32[s_reg + DamageRegion.bounds + RectI32.y0] = t1:32
                end
                t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.x1]
                t0 <<= 32
                t0 >>>= 32
                t1 = mem64[stack + frame.rx1]
                if t1 >s t0 then
                    mem32[s_reg + DamageRegion.bounds + RectI32.x1] = t1:32
                end
                t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.y1]
                t0 <<= 32
                t0 >>>= 32
                t1 = mem64[stack + frame.ry1]
                if t1 >s t0 then
                    mem32[s_reg + DamageRegion.bounds + RectI32.y1] = t1:32
                end
            end

            // Single O(N) pass: merge entries overlapping or sharing a positive-length edge with r
            // Two rects overlap or share a positive-length edge iff:
            //   (ex0 < rx1 && rx0 < ex1 && ey0 <= ry1 && ry0 <= ey1) ||
            //   (ex0 <= rx1 && rx0 <= ex1 && ey0 < ry1 && ry0 < ey1)
            s_i = 0
            s_w = 0
            t0 = 0
            mem64[stack + frame.did_merge] = t0
            while s_i <u s_cnt do
                a2 := s_i
                a2 <<= 4
                a2 += s_arr
                a3:32 = mem32[a2 + RectI32.x0]
                a3 <<= 32
                a3 >>>= 32
                mem64[stack + frame.ex0] = a3
                a4:32 = mem32[a2 + RectI32.y0]
                a4 <<= 32
                a4 >>>= 32
                mem64[stack + frame.ey0] = a4
                a5:32 = mem32[a2 + RectI32.x1]
                a5 <<= 32
                a5 >>>= 32
                mem64[stack + frame.ex1] = a5
                t0:32 = mem32[a2 + RectI32.y1]
                t0 <<= 32
                t0 >>>= 32
                mem64[stack + frame.ey1] = t0

                // Test overlap or shared positive-length edge
                a0 = 0
                t1 = mem64[stack + frame.rx1]
                if a3 <s t1 then
                    t1 = mem64[stack + frame.rx0]
                    if t1 <s a5 then
                        t1 = mem64[stack + frame.ry1]
                        if a4 <=s t1 then
                            t1 = mem64[stack + frame.ry0]
                            if t1 <=s t0 then
                                a0 = 1
                            end
                        end
                    end
                end
                if a0 == 0 then
                    t1 = mem64[stack + frame.rx1]
                    if a3 <=s t1 then
                        t1 = mem64[stack + frame.rx0]
                        if t1 <=s a5 then
                            t1 = mem64[stack + frame.ry1]
                            if a4 <s t1 then
                                t1 = mem64[stack + frame.ry0]
                                if t1 <s t0 then
                                    a0 = 1
                                end
                            end
                        end
                    end
                end

                if a0 ~= 0 then
                    // Merge entry into r
                    t1 = mem64[stack + frame.rx0]
                    if a3 <s t1 then
                        mem64[stack + frame.rx0] = a3
                    end
                    t1 = mem64[stack + frame.ry0]
                    if a4 <s t1 then
                        mem64[stack + frame.ry0] = a4
                    end
                    t1 = mem64[stack + frame.rx1]
                    if a5 >s t1 then
                        mem64[stack + frame.rx1] = a5
                    end
                    t1 = mem64[stack + frame.ry1]
                    if t0 >s t1 then
                        mem64[stack + frame.ry1] = t0
                    end
                    t1 = 1
                    mem64[stack + frame.did_merge] = t1
                else
                    // Retain survivor at index s_w
                    if s_w ~= s_i then
                        a1 := s_w
                        a1 <<= 4
                        a1 += s_arr
                        mem32[a1 + RectI32.x0] = a3:32
                        mem32[a1 + RectI32.y0] = a4:32
                        mem32[a1 + RectI32.x1] = a5:32
                        mem32[a1 + RectI32.y1] = t0:32
                    end
                    s_w += 1
                end
                s_i += 1
            end

            // If we merged, verify grown r does not overlap any earlier retained survivor (guaranteeing non-overlap!)
            t0 = mem64[stack + frame.did_merge]
            if t0 ~= 0 then
                s_i = 0
                while s_i <u s_w do
                    a2 := s_i
                    a2 <<= 4
                    a2 += s_arr
                    a3:32 = mem32[a2 + RectI32.x0]
                    a3 <<= 32
                    a3 >>>= 32
                    a4:32 = mem32[a2 + RectI32.y0]
                    a4 <<= 32
                    a4 >>>= 32
                    a5:32 = mem32[a2 + RectI32.x1]
                    a5 <<= 32
                    a5 >>>= 32
                    t0:32 = mem32[a2 + RectI32.y1]
                    t0 <<= 32
                    t0 >>>= 32

                    // Strict interior overlap check: ex0 < rx1 && rx0 < ex1 && ey0 < ry1 && ry0 < ey1
                    t1 = mem64[stack + frame.rx1]
                    if a3 <s t1 then
                        t1 = mem64[stack + frame.rx0]
                        if t1 <s a5 then
                            t1 = mem64[stack + frame.ry1]
                            if a4 <s t1 then
                                t1 = mem64[stack + frame.ry0]
                                if t1 <s t0 then
                                    goto .collapse_bounds
                                end
                            end
                        end
                    end
                    s_i += 1
                end
            end

            // If space remains, append r at s_w; otherwise collapse cleanly to single reg.bounds entry
            t0:32 = mem32[s_reg + DamageRegion.cap]
            if s_w <u t0 then
                a1 := s_w
                a1 <<= 4
                a1 += s_arr
                t0 = mem64[stack + frame.rx0]
                mem32[a1 + RectI32.x0] = t0:32
                t0 = mem64[stack + frame.ry0]
                mem32[a1 + RectI32.y0] = t0:32
                t0 = mem64[stack + frame.rx1]
                mem32[a1 + RectI32.x1] = t0:32
                t0 = mem64[stack + frame.ry1]
                mem32[a1 + RectI32.y1] = t0:32
                s_w += 1
                mem32[s_reg + DamageRegion.count] = s_w:32
                goto .ret
            end

        .collapse_bounds:
            t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.x0]
            mem32[s_arr + RectI32.x0] = t0:32
            t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.y0]
            mem32[s_arr + RectI32.y0] = t0:32
            t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.x1]
            mem32[s_arr + RectI32.x1] = t0:32
            t0:32 = mem32[s_reg + DamageRegion.bounds + RectI32.y1]
            mem32[s_arr + RectI32.y1] = t0:32
            t0 = 1
            mem32[s_reg + DamageRegion.count] = t0:32
        .ret:
        end
        ret
    end

end
