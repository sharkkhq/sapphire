// std/math_f16.asm — Layer 1: Freestanding IEEE-754 binary16 (f16) <-> binary32 (f32)
//                    bit-level conversions, slice loops, and 2-lane pack/unpack.
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import,
//               pure GP integer only, zero FP/SIMD registers touched,
//               zero mutable globals, 0-stack leaf routines)
// Regions: text

if_arch x86
    bits 64
end

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function f16_to_f32_bits(h: u16): u32
contract f16_to_f32_bits
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function f32_to_f16_bits(f_bits: u32): u16
contract f32_to_f16_bits
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function f16_to_f32_slice(dst_f32: *u32, src_f16: *const u16, count: usize)
contract f16_to_f32_slice
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function f32_to_f16_slice(dst_f16: *u16, src_f32: *const u32, count: usize)
contract f32_to_f16_slice
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function f16_pack2(f0_bits: u32, f1_bits: u32): u32
contract f16_pack2
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function f16_unpack2(packed: u32): (u32, u32)
contract f16_unpack2
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation (100% Pure Portable GP Integer)
// ============================================================================

region text, align=16

// f16_to_f32_bits — convert IEEE-754 binary16 bits (low 16 bits) to binary32 bits
f16_to_f32_bits:
    do
        let h_in @ abi.arg0
        let sign @ abi.arg1, exp @ abi.arg2, mant @ abi.arg3
        let h @ abi.t0, tmp @ abi.t1
        let r @ abi.ret0

        h = zext16(h_in)

        sign:32 = h:32
        sign:32 &= 0x8000
        sign:32 <<= 16

        exp:32 = h:32
        exp:32 >>= 10
        exp:32 &= 31

        mant:32 = h:32
        mant:32 &= 0x3FF

        if exp:32 == 0 then
            if mant:32 == 0 then
                r:32 = sign:32
                ret
            end
            // Subnormal: normalize mantissa until implicit bit 0x400 is set
            exp:32 = 113
            tmp:32 = mant:32
            tmp:32 &= 0x400
            while tmp:32 == 0 do
                mant:32 <<= 1
                exp:32 -= 1
                tmp:32 = mant:32
                tmp:32 &= 0x400
            end
            mant:32 &= 0x3FF
            exp:32 <<= 23
            mant:32 <<= 13
            sign:32 |= exp:32
            sign:32 |= mant:32
            r:32 = sign:32
            ret
        end

        if exp:32 == 31 then
            if mant:32 == 0 then
                sign:32 |= 0x7F800000
                r:32 = sign:32
                ret
            end
            mant:32 <<= 13
            sign:32 |= 0x7FC00000
            sign:32 |= mant:32
            r:32 = sign:32
            ret
        end

        // Normal (1 <= exp <= 30)
        exp:32 += 112
        exp:32 <<= 23
        mant:32 <<= 13
        sign:32 |= exp:32
        sign:32 |= mant:32
        r:32 = sign:32
        ret
    end

// f32_to_f16_bits — convert IEEE-754 binary32 bits to binary16 bits (exact RNE)
f32_to_f16_bits:
    do
        let f @ abi.arg0
        let sign @ abi.arg1, abs_f @ abi.arg2, exp @ abi.arg3, mant @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r @ abi.ret0

        sign:32 = f:32
        sign:32 >>= 16
        sign:32 &= 0x8000

        abs_f:32 = f:32
        abs_f:32 &= 0x7FFFFFFF

        exp:32 = abs_f:32
        exp:32 >>= 23

        mant:32 = abs_f:32
        mant:32 &= 0x7FFFFF

        if exp:32 == 255 then
            if mant:32 == 0 then
                sign:32 |= 0x7C00
                r:32 = sign:32
                ret
            end
            mant:32 >>= 13
            sign:32 |= 0x7E00
            sign:32 |= mant:32
            r:32 = sign:32
            ret
        end

        if exp:32 >u 142 then
            sign:32 |= 0x7C00
            r:32 = sign:32
            ret
        end

        if exp:32 >=u 113 then
            // Normal f16 range (113 <= exp <= 142)
            t0:32 = mant:32
            t0:32 >>= 13
            t0:32 &= 1
            mant:32 += 0x0FFF
            mant:32 += t0:32
            mant:32 >>= 13
            exp:32 -= 112
            exp:32 <<= 10
            exp:32 += mant:32
            sign:32 |= exp:32
            r:32 = sign:32
            ret
        end

        if exp:32 >=u 102 then
            // Subnormal f16 range (102 <= exp <= 112)
            mant:32 |= 0x00800000
            t1:32 = 113
            t1:32 -= exp:32
            while t1:32 ~= 0 do
                t0:32 = mant:32
                t0:32 &= 1
                mant:32 >>= 1
                mant:32 |= t0:32
                t1:32 -= 1
            end
            t0:32 = mant:32
            t0:32 >>= 13
            t0:32 &= 1
            mant:32 += 0x0FFF
            mant:32 += t0:32
            mant:32 >>= 13
            sign:32 |= mant:32
            r:32 = sign:32
            ret
        end

        // Underflow (exp < 102): signed zero
        r:32 = sign:32
        ret
    end

// f16_to_f32_slice — convert count binary16 elements at src_f16 to binary32 at dst_f32
f16_to_f32_slice:
    do
        let dst @ abi.arg0, src @ abi.arg1, cnt @ abi.arg2
        let h @ abi.arg3, sign @ abi.arg4, exp @ abi.arg5
        let mant @ abi.t0, tmp @ abi.t1

        while cnt ~= 0 do
            h = mem16[src]

            sign:32 = h:32
            sign:32 &= 0x8000
            sign:32 <<= 16

            exp:32 = h:32
            exp:32 >>= 10
            exp:32 &= 31

            mant:32 = h:32
            mant:32 &= 0x3FF

            if exp:32 == 0 then
                if mant:32 ~= 0 then
                    exp:32 = 113
                    tmp:32 = mant:32
                    tmp:32 &= 0x400
                    while tmp:32 == 0 do
                        mant:32 <<= 1
                        exp:32 -= 1
                        tmp:32 = mant:32
                        tmp:32 &= 0x400
                    end
                    mant:32 &= 0x3FF
                    exp:32 <<= 23
                    mant:32 <<= 13
                    sign:32 |= exp:32
                    sign:32 |= mant:32
                end
            else
                if exp:32 == 31 then
                    if mant:32 == 0 then
                        sign:32 |= 0x7F800000
                    else
                        mant:32 <<= 13
                        sign:32 |= 0x7FC00000
                        sign:32 |= mant:32
                    end
                else
                    exp:32 += 112
                    exp:32 <<= 23
                    mant:32 <<= 13
                    sign:32 |= exp:32
                    sign:32 |= mant:32
                end
            end

            mem32[dst] = sign:32
            src += 2
            dst += 4
            cnt -= 1
        end
        ret
    end

// f32_to_f16_slice — convert count binary32 elements at src_f32 to binary16 at dst_f16 (exact RNE)
f32_to_f16_slice:
    do
        let dst @ abi.arg0, src @ abi.arg1, cnt @ abi.arg2
        let f @ abi.arg3, sign @ abi.arg4, exp @ abi.arg5
        let mant @ abi.t0, tmp @ abi.t1

        while cnt ~= 0 do
            f = mem32[src]

            sign:32 = f:32
            sign:32 >>= 16
            sign:32 &= 0x8000

            exp:32 = f:32
            exp:32 &= 0x7FFFFFFF
            mant:32 = exp:32
            exp:32 >>= 23
            mant:32 &= 0x7FFFFF

            if exp:32 == 255 then
                if mant:32 == 0 then
                    sign:32 |= 0x7C00
                else
                    mant:32 >>= 13
                    sign:32 |= 0x7E00
                    sign:32 |= mant:32
                end
            else
                if exp:32 >u 142 then
                    sign:32 |= 0x7C00
                else
                    if exp:32 >=u 113 then
                        tmp:32 = mant:32
                        tmp:32 >>= 13
                        tmp:32 &= 1
                        mant:32 += 0x0FFF
                        mant:32 += tmp:32
                        mant:32 >>= 13
                        exp:32 -= 112
                        exp:32 <<= 10
                        exp:32 += mant:32
                        sign:32 |= exp:32
                    else
                        if exp:32 >=u 102 then
                            mant:32 |= 0x00800000
                            f:32 = 113
                            f:32 -= exp:32
                            while f:32 ~= 0 do
                                tmp:32 = mant:32
                                tmp:32 &= 1
                                mant:32 >>= 1
                                mant:32 |= tmp:32
                                f:32 -= 1
                            end
                            tmp:32 = mant:32
                            tmp:32 >>= 13
                            tmp:32 &= 1
                            mant:32 += 0x0FFF
                            mant:32 += tmp:32
                            mant:32 >>= 13
                            sign:32 |= mant:32
                        end
                    end
                end
            end

            mem16[dst] = sign:32
            src += 4
            dst += 2
            cnt -= 1
        end
        ret
    end

// f16_pack2 — pack two f32 bit patterns into (f32_to_f16(f1) << 16) | f32_to_f16(f0)
f16_pack2:
    do
        let f0 @ abi.arg0, f1 @ abi.arg1
        let lo16 @ abi.arg2
        let sign @ abi.arg3, exp @ abi.arg4, mant @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r @ abi.ret0

        // Lane 0: f0 -> h0
        sign:32 = f0:32
        sign:32 >>= 16
        sign:32 &= 0x8000

        exp:32 = f0:32
        exp:32 &= 0x7FFFFFFF
        mant:32 = exp:32
        exp:32 >>= 23
        mant:32 &= 0x7FFFFF

        if exp:32 == 255 then
            if mant:32 == 0 then
                sign:32 |= 0x7C00
            else
                mant:32 >>= 13
                sign:32 |= 0x7E00
                sign:32 |= mant:32
            end
        else
            if exp:32 >u 142 then
                sign:32 |= 0x7C00
            else
                if exp:32 >=u 113 then
                    t0:32 = mant:32
                    t0:32 >>= 13
                    t0:32 &= 1
                    mant:32 += 0x0FFF
                    mant:32 += t0:32
                    mant:32 >>= 13
                    exp:32 -= 112
                    exp:32 <<= 10
                    exp:32 += mant:32
                    sign:32 |= exp:32
                else
                    if exp:32 >=u 102 then
                        mant:32 |= 0x00800000
                        t1:32 = 113
                        t1:32 -= exp:32
                        while t1:32 ~= 0 do
                            t0:32 = mant:32
                            t0:32 &= 1
                            mant:32 >>= 1
                            mant:32 |= t0:32
                            t1:32 -= 1
                        end
                        t0:32 = mant:32
                        t0:32 >>= 13
                        t0:32 &= 1
                        mant:32 += 0x0FFF
                        mant:32 += t0:32
                        mant:32 >>= 13
                        sign:32 |= mant:32
                    end
                end
            end
        end
        lo16:32 = sign:32

        // Lane 1: f1 -> sign
        sign:32 = f1:32
        sign:32 >>= 16
        sign:32 &= 0x8000

        exp:32 = f1:32
        exp:32 &= 0x7FFFFFFF
        mant:32 = exp:32
        exp:32 >>= 23
        mant:32 &= 0x7FFFFF

        if exp:32 == 255 then
            if mant:32 == 0 then
                sign:32 |= 0x7C00
            else
                mant:32 >>= 13
                sign:32 |= 0x7E00
                sign:32 |= mant:32
            end
        else
            if exp:32 >u 142 then
                sign:32 |= 0x7C00
            else
                if exp:32 >=u 113 then
                    t0:32 = mant:32
                    t0:32 >>= 13
                    t0:32 &= 1
                    mant:32 += 0x0FFF
                    mant:32 += t0:32
                    mant:32 >>= 13
                    exp:32 -= 112
                    exp:32 <<= 10
                    exp:32 += mant:32
                    sign:32 |= exp:32
                else
                    if exp:32 >=u 102 then
                        mant:32 |= 0x00800000
                        t1:32 = 113
                        t1:32 -= exp:32
                        while t1:32 ~= 0 do
                            t0:32 = mant:32
                            t0:32 &= 1
                            mant:32 >>= 1
                            mant:32 |= t0:32
                            t1:32 -= 1
                        end
                        t0:32 = mant:32
                        t0:32 >>= 13
                        t0:32 &= 1
                        mant:32 += 0x0FFF
                        mant:32 += t0:32
                        mant:32 >>= 13
                        sign:32 |= mant:32
                    end
                end
            end
        end

        sign:32 <<= 16
        sign:32 |= lo16:32
        r:32 = sign:32
        ret
    end

// f16_unpack2 — unpack packed u32 (lo=h0, hi=h1) into (f0_bits, f1_bits)
f16_unpack2:
    do
        let packed @ abi.arg0
        let lo_h @ abi.arg1, hi_h @ abi.arg3
        let f0_out @ abi.arg4, f1_out @ abi.arg5
        let mant @ abi.t0, tmp @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        lo_h = zext16(packed)
        hi_h:32 = packed:32
        hi_h:32 >>= 16

        // Lane 0: lo_h -> f0_out (using f1_out as exp scratch)
        f0_out:32 = lo_h:32
        f0_out:32 &= 0x8000
        f0_out:32 <<= 16

        f1_out:32 = lo_h:32
        f1_out:32 >>= 10
        f1_out:32 &= 31

        mant:32 = lo_h:32
        mant:32 &= 0x3FF

        if f1_out:32 == 0 then
            if mant:32 ~= 0 then
                f1_out:32 = 113
                tmp:32 = mant:32
                tmp:32 &= 0x400
                while tmp:32 == 0 do
                    mant:32 <<= 1
                    f1_out:32 -= 1
                    tmp:32 = mant:32
                    tmp:32 &= 0x400
                end
                mant:32 &= 0x3FF
                f1_out:32 <<= 23
                mant:32 <<= 13
                f0_out:32 |= f1_out:32
                f0_out:32 |= mant:32
            end
        else
            if f1_out:32 == 31 then
                if mant:32 == 0 then
                    f0_out:32 |= 0x7F800000
                else
                    mant:32 <<= 13
                    f0_out:32 |= 0x7FC00000
                    f0_out:32 |= mant:32
                end
            else
                f1_out:32 += 112
                f1_out:32 <<= 23
                mant:32 <<= 13
                f0_out:32 |= f1_out:32
                f0_out:32 |= mant:32
            end
        end

        // Lane 1: hi_h -> f1_out (using lo_h as exp scratch; f0_out preserved)
        f1_out:32 = hi_h:32
        f1_out:32 &= 0x8000
        f1_out:32 <<= 16

        lo_h:32 = hi_h:32
        lo_h:32 >>= 10
        lo_h:32 &= 31

        mant:32 = hi_h:32
        mant:32 &= 0x3FF

        if lo_h:32 == 0 then
            if mant:32 ~= 0 then
                lo_h:32 = 113
                tmp:32 = mant:32
                tmp:32 &= 0x400
                while tmp:32 == 0 do
                    mant:32 <<= 1
                    lo_h:32 -= 1
                    tmp:32 = mant:32
                    tmp:32 &= 0x400
                end
                mant:32 &= 0x3FF
                lo_h:32 <<= 23
                mant:32 <<= 13
                f1_out:32 |= lo_h:32
                f1_out:32 |= mant:32
            end
        else
            if lo_h:32 == 31 then
                if mant:32 == 0 then
                    f1_out:32 |= 0x7F800000
                else
                    mant:32 <<= 13
                    f1_out:32 |= 0x7FC00000
                    f1_out:32 |= mant:32
                end
            else
                lo_h:32 += 112
                lo_h:32 <<= 23
                mant:32 <<= 13
                f1_out:32 |= lo_h:32
                f1_out:32 |= mant:32
            end
        end

        r0:32 = f0_out:32
        r1:32 = f1_out:32
        ret
    end

end
