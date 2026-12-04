// std/fmt_float.asm — Layer 1: Pure-Integer Dual-Arch IEEE-754 Float Formatter
// Dependencies: none (genuinely freestanding, zero OS, zero mutable global state, zero FP regs)
// Regions: text
// Conventions:
//   - All routines are pure portable `do ... end` using integer bit-patterns (u64/u32)
//   - NO trailing NUL written; returns (written, 1) on success or (0, 0) on insufficient cap or prec > 15

if_arch x86
    bits 64
end

// ---- IEEE-754 & Scaling Constants ----
FF_EXP_MASK   = 0x7ff
FF_FRAC_MASK  = 0x000fffffffffffff
FF_IMP_BIT    = 0x0010000000000000
FF_ABS_MASK   = 0x7fffffffffffffff
FF_SIGN_BIT   = 0x8000000000000000
FF_SCI_HI     = 0x430c6bf526340000 // 1e15
FF_SCI_LO     = 0x3eb0c6f7a0b5ed8d // 1e-6
FF_TEN_M      = 0xa000000000000000 // 10 * 2^60
FF_TEN_E      = -60
FF_INV10_M    = 0xcccccccccccccccd // ceil(2^67 / 10)
FF_INV10_E    = -67
FF_PREC_MAX   = 15

// ---- Public Contracts ----

// hydro: function fmt_f64_bits(bits: u64, dst: *u8, cap: usize, prec: u32): (usize, bool)
contract fmt_f64_bits
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

// hydro: function fmt_f64_fixed_bits(bits: u64, dst: *u8, cap: usize, prec: u32): (usize, bool)
contract fmt_f64_fixed_bits
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

// hydro: function fmt_f32_bits(bits: u32, dst: *u8, cap: usize, prec: u32): (usize, bool)
contract fmt_f32_bits
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

// hydro: function fmt_f64_shortest_bits(bits: u64, dst: *u8, cap: usize): (usize, bool)
contract fmt_f64_shortest_bits
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

// hydro: function fmt_f32_shortest_bits(bits: u32, dst: *u8, cap: usize): (usize, bool)
contract fmt_f32_shortest_bits
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

// ---- Private Helper Contracts ----

contract _ff_mul128_norm
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _ff_divrem_u64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _ff_norm_to_u64_round
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _ff_core
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract _ff_ryu_mul128_shr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _ff_ryu_mulshift64
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _ff_ryu_pow5_table
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract _ff_ryu_mult_pow5
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract _ff_ryu_d2d
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

contract _ff_fmt_shortest_dec
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// _ff_mul128_norm(m, e2, f, fe2) -> (m_out, e2_out)
// Multiplies (m * 2^e2) * (f * 2^fe2) with bit63(m)==1, bit63(f)==1, returns normalized rounded pair.
_ff_mul128_norm:
    do
        let m @ abi.arg0, e2 @ abi.arg1, f @ abi.arg2, fe2 @ abi.arg3
        let e_out @ abi.arg4, hi @ abi.arg5
        let lo @ abi.t0, tmp @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        e_out = e2
        e_out += fe2
        e_out += 64

        if_arch aarch64
            mul @lo, @m, @f
            umulh @hi, @m, @f
        elseif_arch x86_64
            mov rax, @m
            mul @f
            mov @lo, rax
            mov @hi, rdx
        end

        // If bit 63 of hi is 0, shift (hi, lo) left by 1 and decrement e_out
        tmp = hi
        tmp >>= 63
        if tmp == 0 then
            hi <<= 1
            tmp = lo
            tmp >>= 63
            hi |= tmp
            lo <<= 1
            e_out -= 1
        end

        // Round to nearest using bit 63 of lo
        tmp = lo
        tmp >>= 63
        if tmp ~= 0 then
            hi += 1
            if hi == 0 then
                movi @hi, FF_SIGN_BIT
                e_out += 1
            end
        end

        r0 = hi
        r1 = e_out
        ret
    end

// _ff_divrem_u64(a, b) -> (q, r), requires b != 0
_ff_divrem_u64:
    do
        let a @ abi.arg0, b @ abi.arg1
        let tmp @ abi.t0
        let q @ abi.ret0, r @ abi.ret1

        if_arch aarch64
            mov @tmp, @a
            udiv @q, @tmp, @b
            msub @r, @q, @b, @tmp
        elseif_arch x86_64
            mov rax, @a
            xor edx, edx
            div @b
        end
        ret
    end

// _ff_norm_to_u64_round(m, e2) -> round_to_even(m * 2^e2) for e2 < 0
_ff_norm_to_u64_round:
    do
        let m @ abi.arg0, e2 @ abi.arg1
        let q @ abi.arg2, sh @ abi.arg3
        let rem @ abi.t0, half @ abi.t1
        let r0 @ abi.ret0

        // If e2 < -64 -> 0
        rem = -64
        if e2 <s rem then
            r0 = 0
            ret
        end
        if e2 == rem then
            movi @half, FF_SIGN_BIT
            if m >u half then
                r0 = 1
            else
                r0 = 0
            end
            ret
        end
        // -63 <= e2 <= -1
        sh = e2
        sh = -sh
        if_arch aarch64
            lsr @q, @m, @sh
        elseif_arch x86_64
            mov @q, @m
            shr @q, cl
        end

        // rem = m << (64 - sh)
        rem = 64
        rem -= sh
        sh = rem
        if_arch aarch64
            lsl @rem, @m, @sh
        elseif_arch x86_64
            mov @rem, @m
            shl @rem, cl
        end

        movi @half, FF_SIGN_BIT
        if rem >u half then
            q += 1
        elseif rem == half then
            rem = q
            rem &= 1
            if rem ~= 0 then
                q += 1
            end
        end
        r0 = q
        ret
    end

// fmt_f64_bits(bits, dst, cap, prec) -> (written, ok)
fmt_f64_bits:
    do
        let ff @ abi.arg4
        ff = 0
        tail_invoke _ff_core
    end

// fmt_f64_fixed_bits(bits, dst, cap, prec) -> (written, ok)
fmt_f64_fixed_bits:
    do
        let ff @ abi.arg4
        ff = 1
        tail_invoke _ff_core
    end

// fmt_f32_bits(bits: u32, dst: *u8, cap: usize, prec: u32) -> (usize, bool)
fmt_f32_bits:
    do
        let b32 @ abi.arg0, dst @ abi.arg1, cap @ abi.arg2, prec @ abi.arg3
        let ff @ abi.arg4, exp @ abi.arg5
        let sign @ abi.t0, frac @ abi.t1

        // Zero-extend b32
        b32:32 := b32:32

        // sign = (b32 >> 31) << 63
        sign = b32
        sign >>= 31
        sign <<= 63

        // exp = (b32 >> 23) & 0xff
        exp = b32
        exp >>= 23
        exp &= 0xff

        // frac = b32 & 0x7fffff
        movi @frac, 0x7fffff
        frac &= b32

        if exp == 0xff then
            // Inf or NaN
            exp = 0x7ff
            exp <<= 52
            frac <<= 29
            b32 = sign
            b32 |= exp
            b32 |= frac
        elseif exp == 0 then
            if frac == 0 then
                // ±0.0
                b32 = sign
            else
                // Subnormal f32 -> normal f64
                exp = 897 // 1023 - 126
                movi @ff, 0x800000
                while frac <u ff do
                    frac <<= 1
                    exp -= 1
                end
                movi @ff, 0x7fffff
                frac &= ff
                exp <<= 52
                frac <<= 29
                b32 = sign
                b32 |= exp
                b32 |= frac
            end
        else
            // Normal f32
            exp += 896 // 1023 - 127
            exp <<= 52
            frac <<= 29
            b32 = sign
            b32 |= exp
            b32 |= frac
        end

        ff = 0
        tail_invoke _ff_core
    end

// _ff_core(bits, dst, cap, prec, force_fixed) -> (written, ok)
_ff_core:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4, sv5 @ abi.s5
        let r0 @ abi.ret0, r1 @ abi.ret1

        // Zero-extend prec:32 and validate prec <= 15
        a3:32 := a3:32
        if a3 >u FF_PREC_MAX then
            r0 = 0
            r1 = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dst_p: u64, cap_v: u64, prec_v: u64, sign_v: u64, ffix_v: u64, int_v: u64, frac_v: u64, p10_v: u64, e10_v: u64, scratch: u8[48]), align 16
            mem64[stack + frame.dst_p] = a1
            mem64[stack + frame.cap_v] = a2
            mem64[stack + frame.prec_v] = a3
            mem64[stack + frame.ffix_v] = a4

            // sv0 = bits
            sv0 = a0
            // sign_v = bits >> 63
            t0 = sv0
            t0 >>= 63
            mem64[stack + frame.sign_v] = t0

            // sv1 = exp_raw = (bits >> 52) & 0x7ff
            sv1 = sv0
            sv1 >>= 52
            sv1 &= FF_EXP_MASK

            // sv2 = frac = bits & FF_FRAC_MASK
            movi @sv2, FF_FRAC_MASK
            sv2 &= sv0

            // sv3 = abs_bits = bits & FF_ABS_MASK
            movi @sv3, FF_ABS_MASK
            sv3 &= sv0

            // ---- Special values: NaN / ±Inf ----
            if sv1 == FF_EXP_MASK then
                a1 = mem64[stack + frame.dst_p]
                a2 = mem64[stack + frame.cap_v]
                if sv2 ~= 0 then
                    // "nan"
                    if a2 <u 3 then
                        r0 = 0
                        r1 = 0
                    else
                        t0 = 'n'
                        mem8[a1] = t0
                        t0 = 'a'
                        mem8[a1 + 1] = t0
                        t0 = 'n'
                        mem8[a1 + 2] = t0
                        r0 = 3
                        r1 = 1
                    end
                else
                    t1 = mem64[stack + frame.sign_v]
                    if t1 ~= 0 then
                        // "-inf"
                        if a2 <u 4 then
                            r0 = 0
                            r1 = 0
                        else
                            t0 = '-'
                            mem8[a1] = t0
                            t0 = 'i'
                            mem8[a1 + 1] = t0
                            t0 = 'n'
                            mem8[a1 + 2] = t0
                            t0 = 'f'
                            mem8[a1 + 3] = t0
                            r0 = 4
                            r1 = 1
                        end
                    else
                        // "inf"
                        if a2 <u 3 then
                            r0 = 0
                            r1 = 0
                        else
                            t0 = 'i'
                            mem8[a1] = t0
                            t0 = 'n'
                            mem8[a1 + 1] = t0
                            t0 = 'f'
                            mem8[a1 + 2] = t0
                            r0 = 3
                            r1 = 1
                        end
                    end
                end
            elseif sv3 == 0 then
                // ---- Zero: ±0.0 ----
                // Total len = sign + 1 + (prec > 0 ? 1 + prec : 0)
                t1 = mem64[stack + frame.sign_v]
                a3 = mem64[stack + frame.prec_v]
                t0 = t1
                t0 += 1
                if a3 ~= 0 then
                    t0 += 1
                    t0 += a3
                end
                a1 = mem64[stack + frame.dst_p]
                a2 = mem64[stack + frame.cap_v]
                if a2 <u t0 then
                    r0 = 0
                    r1 = 0
                else
                    sv4 = 0
                    if t1 ~= 0 then
                        t0 = '-'
                        mem8[a1 + sv4] = t0
                        sv4 += 1
                    end
                    t0 = '0'
                    mem8[a1 + sv4] = t0
                    sv4 += 1
                    if a3 ~= 0 then
                        t0 = '.'
                        mem8[a1 + sv4] = t0
                        sv4 += 1
                        sv5 = 0
                        t0 = '0'
                        while sv5 <u a3 do
                            mem8[a1 + sv4] = t0
                            sv4 += 1
                            sv5 += 1
                        end
                    end
                    r0 = sv4
                    r1 = 1
                end
            else
                // ---- Finite nonzero ----
                // Normalize (m @ sv4, e2 @ sv5) with bit63(m) == 1
                if sv1 == 0 then
                    sv4 = sv2
                    sv5 = -1074
                    t0 = sv4
                    t0 >>= 63
                    while t0 == 0 do
                        sv4 <<= 1
                        sv5 -= 1
                        t0 = sv4
                        t0 >>= 63
                    end
                else
                    movi @sv4, FF_IMP_BIT
                    sv4 |= sv2
                    sv4 <<= 11
                    sv5 = sv1
                    sv5 -= 1086
                end

                // Compute p10 = 10^prec into p10_v
                a3 = mem64[stack + frame.prec_v]
                t0 = 1
                t1 = 0
                a0 = 10
                while t1 <u a3 do
                    t0 *= a0
                    t1 += 1
                end
                mem64[stack + frame.p10_v] = t0

                // Decide scientific vs fixed:
                // sci = (abs_bits >= 1e15) || (force_fixed == 0 && abs_bits < 1e-6)
                sv1 = 0 // sci flag
                movi @t0, FF_SCI_HI
                if sv3 >=u t0 then
                    sv1 = 1
                else
                    t1 = mem64[stack + frame.ffix_v]
                    if t1 == 0 then
                        movi @t0, FF_SCI_LO
                        if sv3 <u t0 then
                            sv1 = 1
                        end
                    end
                end

                if sv1 == 0 then
                    // ---- Fixed decimal path ----
                    // Split into int_part and normalized fractional (sv4, sv5)
                    t0 = -63
                    if sv5 >=s t0 then
                        // |x| >= 1.0: sh = -e2 (14..63)
                        a3 = sv5
                        a3 = -a3
                        if_arch aarch64
                            lsr @t0, @sv4, @a3
                        elseif_arch x86_64
                            mov @t0, @sv4
                            shr @t0, cl
                        end
                        mem64[stack + frame.int_v] = t0

                        // rem = m << (64 - sh)
                        t1 = 64
                        t1 -= a3
                        a3 = t1
                        if_arch aarch64
                            lsl @sv4, @sv4, @a3
                        elseif_arch x86_64
                            shl @sv4, cl
                        end

                        if sv4 ~= 0 then
                            sv5 = -64
                            t0 = sv4
                            t0 >>= 63
                            while t0 == 0 do
                                sv4 <<= 1
                                sv5 -= 1
                                t0 = sv4
                                t0 >>= 63
                            end
                        end
                    else
                        t0 = 0
                        mem64[stack + frame.int_v] = t0
                    end

                    // Scale fractional part (sv4, sv5) by 10^prec and round
                    if sv4 == 0 then
                        t0 = 0
                        mem64[stack + frame.frac_v] = t0
                    else
                        sv2 = mem64[stack + frame.prec_v]
                        while sv2 >u 0 do
                            a0 = sv4
                            a1 = sv5
                            movi @a2, FF_TEN_M
                            a3 = FF_TEN_E
                            invoke _ff_mul128_norm
                            sv4 = r0
                            sv5 = r1
                            sv2 -= 1
                        end
                        a0 = sv4
                        a1 = sv5
                        invoke _ff_norm_to_u64_round
                        t0 = r0
                        t1 = mem64[stack + frame.p10_v]
                        if t0 >=u t1 then
                            t0 -= t1
                            a0 = mem64[stack + frame.int_v]
                            a0 += 1
                            mem64[stack + frame.int_v] = a0
                        end
                        mem64[stack + frame.frac_v] = t0
                    end

                    // Format into stack scratch buffer (max 48 bytes)
                    addr_stack @sv0, frame.scratch
                    sv2 = 0 // write cursor

                    // Sign
                    t0 = mem64[stack + frame.sign_v]
                    if t0 ~= 0 then
                        t1 = '-'
                        mem8[sv0 + sv2] = t1
                        sv2 += 1
                    end

                    // Integer digits (reversed into scratch[32..48], then copied)
                    sv4 = mem64[stack + frame.int_v]
                    sv5 = 48
                    if sv4 == 0 then
                        sv5 -= 1
                        t0 = '0'
                        mem8[sv0 + sv5] = t0
                    else
                        while sv4 ~= 0 do
                            a0 = sv4
                            a1 = 10
                            invoke _ff_divrem_u64
                            sv4 = r0
                            t0 = r1
                            t0 += '0'
                            sv5 -= 1
                            mem8[sv0 + sv5] = t0
                        end
                    end
                    while sv5 <u 48 do
                        t0 = mem8[sv0 + sv5]
                        mem8[sv0 + sv2] = t0
                        sv2 += 1
                        sv5 += 1
                    end

                    // Fractional digits if prec > 0
                    sv3 = mem64[stack + frame.prec_v]
                    if sv3 ~= 0 then
                        t0 = '.'
                        mem8[sv0 + sv2] = t0
                        sv2 += 1
                        sv4 = mem64[stack + frame.frac_v]
                        sv5 = sv2
                        sv5 += sv3
                        sv2 = sv5
                        while sv3 >u 0 do
                            a0 = sv4
                            a1 = 10
                            invoke _ff_divrem_u64
                            sv4 = r0
                            t0 = r1
                            t0 += '0'
                            sv5 -= 1
                            mem8[sv0 + sv5] = t0
                            sv3 -= 1
                        end
                    end
                else
                    // ---- Scientific notation path ----
                    // Bring (sv4, sv5) into [1.0, 10.0), tracking e10 in sv3
                    sv3 = 0
                    // Loop while >= 10.0: (e2 > -60) || (e2 == -60 && m >= FF_TEN_M)
                    movi @sv2, FF_TEN_M
                    sv0 = -60
                    while sv5 >=s sv0 do
                        if sv5 == sv0 then
                            if sv4 <u sv2 then
                                break
                            end
                        end
                        a0 = sv4
                        a1 = sv5
                        movi @a2, FF_INV10_M
                        a3 = FF_INV10_E
                        invoke _ff_mul128_norm
                        sv4 = r0
                        sv5 = r1
                        sv3 += 1
                    end
                    // Loop while < 1.0: e2 < -63
                    sv0 = -63
                    while sv5 <s sv0 do
                        a0 = sv4
                        a1 = sv5
                        movi @a2, FF_TEN_M
                        a3 = FF_TEN_E
                        invoke _ff_mul128_norm
                        sv4 = r0
                        sv5 = r1
                        sv3 -= 1
                    end
                    mem64[stack + frame.e10_v] = sv3

                    // Scale by 10^prec
                    sv2 = mem64[stack + frame.prec_v]
                    while sv2 >u 0 do
                        a0 = sv4
                        a1 = sv5
                        movi @a2, FF_TEN_M
                        a3 = FF_TEN_E
                        invoke _ff_mul128_norm
                        sv4 = r0
                        sv5 = r1
                        sv2 -= 1
                    end

                    // Round to integer val
                    a0 = sv4
                    a1 = sv5
                    invoke _ff_norm_to_u64_round
                    sv4 = r0

                    // Carry check: if val >= 10 * p10 -> val /= 10, e10 += 1
                    t0 = mem64[stack + frame.p10_v]
                    t1 = 10
                    t0 *= t1
                    if sv4 >=u t0 then
                        a0 = sv4
                        a1 = 10
                        invoke _ff_divrem_u64
                        sv4 = r0
                        sv3 = mem64[stack + frame.e10_v]
                        sv3 += 1
                        mem64[stack + frame.e10_v] = sv3
                    end

                    // Split val into lead digit (int_v) and frac_v
                    a0 = sv4
                    a1 = mem64[stack + frame.p10_v]
                    invoke _ff_divrem_u64
                    mem64[stack + frame.int_v] = r0
                    mem64[stack + frame.frac_v] = r1

                    // Format into stack scratch buffer
                    addr_stack @sv0, frame.scratch
                    sv2 = 0

                    // Sign
                    t0 = mem64[stack + frame.sign_v]
                    if t0 ~= 0 then
                        t1 = '-'
                        mem8[sv0 + sv2] = t1
                        sv2 += 1
                    end

                    // Lead digit
                    t0 = mem64[stack + frame.int_v]
                    t0 += '0'
                    mem8[sv0 + sv2] = t0
                    sv2 += 1

                    // Fractional digits if prec > 0
                    sv3 = mem64[stack + frame.prec_v]
                    if sv3 ~= 0 then
                        t0 = '.'
                        mem8[sv0 + sv2] = t0
                        sv2 += 1
                        sv4 = mem64[stack + frame.frac_v]
                        sv5 = sv2
                        sv5 += sv3
                        sv2 = sv5
                        while sv3 >u 0 do
                            a0 = sv4
                            a1 = 10
                            invoke _ff_divrem_u64
                            sv4 = r0
                            t0 = r1
                            t0 += '0'
                            sv5 -= 1
                            mem8[sv0 + sv5] = t0
                            sv3 -= 1
                        end
                    end

                    // Exponent: 'e', '+'/'-', at least 2 digits
                    t0 = 'e'
                    mem8[sv0 + sv2] = t0
                    sv2 += 1
                    sv4 = mem64[stack + frame.e10_v]
                    if sv4 <s 0 then
                        t0 = '-'
                        mem8[sv0 + sv2] = t0
                        sv2 += 1
                        sv4 = -sv4
                    else
                        t0 = '+'
                        mem8[sv0 + sv2] = t0
                        sv2 += 1
                    end
                    // Write exponent digits (2 digits if < 100, 3 digits if >= 100)
                    if sv4 >=u 100 then
                        a0 = sv4
                        a1 = 100
                        invoke _ff_divrem_u64
                        t0 = r0
                        t0 += '0'
                        mem8[sv0 + sv2] = t0
                        sv2 += 1
                        sv4 = r1
                    end
                    a0 = sv4
                    a1 = 10
                    invoke _ff_divrem_u64
                    t0 = r0
                    t0 += '0'
                    mem8[sv0 + sv2] = t0
                    sv2 += 1
                    t0 = r1
                    t0 += '0'
                    mem8[sv0 + sv2] = t0
                    sv2 += 1
                end

                // Copy scratch[0..sv2) into dst if cap >= sv2
                a1 = mem64[stack + frame.dst_p]
                a2 = mem64[stack + frame.cap_v]
                if a2 <u sv2 then
                    r0 = 0
                    r1 = 0
                else
                    sv4 = 0
                    while sv4 <u sv2 do
                        t0 = mem8[sv0 + sv4]
                        mem8[a1 + sv4] = t0
                        sv4 += 1
                    end
                    r0 = sv2
                    r1 = 1
                end
            end
        end
        ret
    end

// ============================================================================
// Exact Shortest Round-Trip Float Formatters (Ryū, Adams PLDI 2018)
// ============================================================================

// _ff_ryu_mul128_shr(lo, hi, m, sh) -> (r_lo, r_hi)
// Computes ((lo + hi * 2^64) * m) >> sh for 1 <= sh <= 63.
_ff_ryu_mul128_shr:
    do
        let lo @ abi.arg0, hi @ abi.arg1, m @ abi.arg2, sh @ abi.arg3
        let m_reg @ abi.arg4, mid @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        m_reg = m
        // (w0 @ t0, p0_hi @ t1) = lo * m_reg
        if_arch aarch64
            mul @t0, @lo, @m_reg
            umulh @t1, @lo, @m_reg
        elseif_arch x86_64
            mov rax, @lo
            mul @m_reg
            mov @t0, rax
            mov @t1, rdx
        end

        // (p1_lo @ mid, p1_hi @ m_reg) = hi * m_reg
        if_arch aarch64
            mul @mid, @hi, @m_reg
            umulh @m_reg, @hi, @m_reg
        elseif_arch x86_64
            mov rax, @hi
            mul @m_reg
            mov @mid, rax
            mov @m_reg, rdx
        end

        // mid = p1_lo + p0_hi; w2 (m_reg) = p1_hi + carry
        mid += t1
        if mid <u t1 then
            m_reg += 1
        end

        // Right-shift w0 (t0) and mid (into lo, now free) by sh
        if_arch aarch64
            lsr @t0, @t0, @sh
            lsr @lo, @mid, @sh
        elseif_arch x86_64
            shr @t0, cl
            mov @lo, @mid
            shr @lo, cl
        end

        // Left-shift mid and w2 (m_reg) by (64 - sh)
        t1 = 64
        t1 -= sh
        sh = t1
        if_arch aarch64
            lsl @mid, @mid, @sh
            lsl @m_reg, @m_reg, @sh
        elseif_arch x86_64
            shl @mid, cl
            shl @m_reg, cl
        end

        t0 |= mid
        m_reg |= lo
        r0 = t0
        r1 = m_reg
        ret
    end

// _ff_ryu_mulshift64(m, mul_lo, mul_hi, sh) -> u64
// Computes (m * (mul_lo + mul_hi * 2^64)) >> (sh + 64) for 1 <= sh <= 63.
_ff_ryu_mulshift64:
    do
        let m @ abi.arg0, mul_lo @ abi.arg1, mul_hi @ abi.arg2, sh @ abi.arg3
        let mhi @ abi.arg4, s_hi @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0

        mhi = mul_hi
        // t0 = umulh(m, mul_lo)
        if_arch aarch64
            umulh @t0, @m, @mul_lo
        elseif_arch x86_64
            mov rax, @m
            mul @mul_lo
            mov @t0, rdx
        end

        // (t1, s_hi) = m * mhi
        if_arch aarch64
            mul @t1, @m, @mhi
            umulh @s_hi, @m, @mhi
        elseif_arch x86_64
            mov rax, @m
            mul @mhi
            mov @t1, rax
            mov @s_hi, rdx
        end

        t1 += t0
        if t1 <u t0 then
            s_hi += 1
        end

        if_arch aarch64
            lsr @t1, @t1, @sh
        elseif_arch x86_64
            shr @t1, cl
        end

        t0 = 64
        t0 -= sh
        sh = t0
        if_arch aarch64
            lsl @s_hi, @s_hi, @sh
        elseif_arch x86_64
            shl @s_hi, cl
        end

        t1 |= s_hi
        r0 = t1
        ret
    end

// _ff_ryu_pow5_table(idx, is_inv) -> (mul_lo, mul_hi)
// Reconstructs exact 125-bit POW5_SPLIT[idx] (is_inv=0, 0..325) or POW5_INV_SPLIT[idx] (is_inv=1, 0..291).
_ff_ryu_pow5_table:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4, sv5 @ abi.s5
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            sv0 = a0 // idx
            sv1 = a1 // is_inv

            // base = idx / 26, off = idx % 26
            a0 = sv0
            a1 = 26
            invoke _ff_divrem_u64
            sv2 = r0 // base
            sv3 = r1 // off

            if sv1 == 0 then
                // Direct POW5_SPLIT[idx]
                addr.near @a0, _ff_ryu_split_base
                t0 = sv2
                t0 <<= 4
                a0 += t0
                sv4 = mem64[a0]
                sv5 = mem64[a0 + 8]
                if sv3 ~= 0 then
                    // sh = pow5bits(idx) - pow5bits(base * 26)
                    movi @t1, 1217359
                    t0 = sv0
                    t0 *= t1
                    t0 >>= 19
                    a2 = sv2
                    a3 = 26
                    a2 *= a3
                    a2 *= t1
                    a2 >>= 19
                    a3 = t0
                    a3 -= a2
                    // m = POW5_SMALL[off]
                    addr.near @a2, _ff_ryu_pow5_small
                    t0 = sv3
                    t0 <<= 3
                    a2 = mem64[a2 + t0]
                    a0 = sv4
                    a1 = sv5
                    invoke _ff_ryu_mul128_shr
                    sv4 = r0
                    sv5 = r1
                end
                addr.near @a0, _ff_ryu_split_off
            else
                // Inverse POW5_INV_SPLIT[idx]
                addr.near @a0, _ff_ryu_inv_base
                if sv3 == 0 then
                    t0 = sv2
                    t0 <<= 4
                    a0 += t0
                    sv4 = mem64[a0]
                    sv5 = mem64[a0 + 8]
                else
                    t0 = sv2
                    t0 += 1
                    t0 <<= 4
                    a0 += t0
                    sv4 = mem64[a0]
                    sv5 = mem64[a0 + 8]
                    // sh = pow5bits((base + 1) * 26) - pow5bits(idx)
                    t0 = sv2
                    t0 += 1
                    t1 = 26
                    t0 *= t1
                    movi @t1, 1217359
                    t0 *= t1
                    t0 >>= 19
                    a2 = sv0
                    a2 *= t1
                    a2 >>= 19
                    a3 = t0
                    a3 -= a2
                    // m = POW5_SMALL[26 - off]
                    addr.near @a2, _ff_ryu_pow5_small
                    t0 = 26
                    t0 -= sv3
                    t0 <<= 3
                    a2 = mem64[a2 + t0]
                    a0 = sv4
                    a1 = sv5
                    invoke _ff_ryu_mul128_shr
                    sv4 = r0
                    sv5 = r1
                end
                addr.near @a0, _ff_ryu_inv_off
            end

            // Add 2-bit correction from offset table @ a0
            t0 = sv0
            t0 >>= 2
            t0 = mem8[a0 + t0]
            a3 = sv0
            a3 &= 3
            a3 <<= 1
            if_arch aarch64
                lsr @t0, @t0, @a3
            elseif_arch x86_64
                shr @t0, cl
            end
            t0 &= 3
            sv4 += t0
            if sv4 <u t0 then
                sv5 += 1
            end

            r0 = sv4
            r1 = sv5
        end
        ret
    end

// _ff_ryu_mult_pow5(v, p) -> 1 if 5^p divides v, else 0
_ff_ryu_mult_pow5:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            sv0 = a0
            sv1 = a1
            sv2 = 0
            while sv0 ~= 0 do
                a0 = sv0
                a1 = 5
                invoke _ff_divrem_u64
                if r1 ~= 0 then
                    break
                end
                sv0 = r0
                sv2 += 1
            end
            if sv2 >=u sv1 then
                r0 = 1
            else
                r0 = 0
            end
        end
        ret
    end

// _ff_ryu_d2d(m2, e2, mm_shift, accept_bounds) -> (sig, exp10)
// Exact Ryū binary-to-decimal conversion for both f64 and f32.
_ff_ryu_d2d:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4, sv5 @ abi.s5
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(mv_v: u64, mp_v: u64, mm_v: u64, e10_v: u64, sh_v: u64, mlo_v: u64, mhi_v: u64, vr_v: u64, vp_v: u64, vm_v: u64, vrz_v: u64, vmz_v: u64, acc_v: u64, mms_v: u64, rem_v: u64, lrd_v: u64), align 16
            // mv = 4 * m2, mp = mv + 2, mm = mv - 1 - mm_shift
            sv0 = a0
            sv0 <<= 2
            mem64[stack + frame.mv_v] = sv0
            t0 = sv0
            t0 += 2
            mem64[stack + frame.mp_v] = t0
            t0 = sv0
            t0 -= 1
            t0 -= a2
            mem64[stack + frame.mm_v] = t0
            mem64[stack + frame.mms_v] = a2
            mem64[stack + frame.acc_v] = a3
            t0 = 0
            mem64[stack + frame.vrz_v] = t0
            mem64[stack + frame.vmz_v] = t0

            // sv1 = e2 (signed)
            sv1 = a1

            if sv1 >=s 0 then
                // q = log10Pow2(e2) - (e2 > 3)
                movi @t0, 78913
                sv2 = sv1
                sv2 *= t0
                sv2 >>= 18
                if sv1 >s 3 then
                    sv2 -= 1
                end
                mem64[stack + frame.e10_v] = sv2

                // k = 125 + pow5bits(q) - 1 = 125 + ((q * 1217359) >> 19)
                movi @t0, 1217359
                t1 = sv2
                t1 *= t0
                t1 >>= 19
                t1 += 125
                // sh = (-e2 + q + k) - 64
                t1 += sv2
                t1 -= sv1
                t1 -= 64
                mem64[stack + frame.sh_v] = t1

                // (mlo, mhi) = POW5_INV_SPLIT[q]
                a0 = sv2
                a1 = 1
                invoke _ff_ryu_pow5_table
                mem64[stack + frame.mlo_v] = r0
                mem64[stack + frame.mhi_v] = r1

                // vr, vp, vm = mulShift64(mv/mp/mm, mlo, mhi, sh)
                a0 = mem64[stack + frame.mv_v]
                a1 = mem64[stack + frame.mlo_v]
                a2 = mem64[stack + frame.mhi_v]
                a3 = mem64[stack + frame.sh_v]
                invoke _ff_ryu_mulshift64
                mem64[stack + frame.vr_v] = r0

                a0 = mem64[stack + frame.mp_v]
                a1 = mem64[stack + frame.mlo_v]
                a2 = mem64[stack + frame.mhi_v]
                a3 = mem64[stack + frame.sh_v]
                invoke _ff_ryu_mulshift64
                mem64[stack + frame.vp_v] = r0

                a0 = mem64[stack + frame.mm_v]
                a1 = mem64[stack + frame.mlo_v]
                a2 = mem64[stack + frame.mhi_v]
                a3 = mem64[stack + frame.sh_v]
                invoke _ff_ryu_mulshift64
                mem64[stack + frame.vm_v] = r0

                // Exact trailing-zero checks for q <= 21
                if sv2 <=u 21 then
                    a0 = mem64[stack + frame.mv_v]
                    a1 = 5
                    invoke _ff_divrem_u64
                    if r1 == 0 then
                        a0 = mem64[stack + frame.mv_v]
                        a1 = sv2
                        invoke _ff_ryu_mult_pow5
                        mem64[stack + frame.vrz_v] = r0
                    else
                        t0 = mem64[stack + frame.acc_v]
                        if t0 ~= 0 then
                            a0 = mem64[stack + frame.mm_v]
                            a1 = sv2
                            invoke _ff_ryu_mult_pow5
                            mem64[stack + frame.vmz_v] = r0
                        else
                            a0 = mem64[stack + frame.mp_v]
                            a1 = sv2
                            invoke _ff_ryu_mult_pow5
                            if r0 ~= 0 then
                                t0 = mem64[stack + frame.vp_v]
                                t0 -= 1
                                mem64[stack + frame.vp_v] = t0
                            end
                        end
                    end
                end
            else
                // e2 < 0: neg_e2 @ sv3 = -e2
                sv3 = sv1
                sv3 = -sv3
                // q = log10Pow5(-e2) - (-e2 > 1)
                movi @t0, 732923
                sv2 = sv3
                sv2 *= t0
                sv2 >>= 20
                if sv3 >u 1 then
                    sv2 -= 1
                end
                // e10 = q + e2
                t0 = sv2
                t0 += sv1
                mem64[stack + frame.e10_v] = t0

                // i = -e2 - q
                sv4 = sv3
                sv4 -= sv2
                // k = pow5bits(i) - 125 = ((i * 1217359) >> 19) + 1 - 125
                // j = q - k, sh = j - 64 = q - ((i * 1217359) >> 19) + 60
                movi @t0, 1217359
                t1 = sv4
                t1 *= t0
                t1 >>= 19
                t0 = sv2
                t0 -= t1
                t0 += 60
                mem64[stack + frame.sh_v] = t0

                // (mlo, mhi) = POW5_SPLIT[i]
                a0 = sv4
                a1 = 0
                invoke _ff_ryu_pow5_table
                mem64[stack + frame.mlo_v] = r0
                mem64[stack + frame.mhi_v] = r1

                // vr, vp, vm = mulShift64(mv/mp/mm, mlo, mhi, sh)
                a0 = mem64[stack + frame.mv_v]
                a1 = mem64[stack + frame.mlo_v]
                a2 = mem64[stack + frame.mhi_v]
                a3 = mem64[stack + frame.sh_v]
                invoke _ff_ryu_mulshift64
                mem64[stack + frame.vr_v] = r0

                a0 = mem64[stack + frame.mp_v]
                a1 = mem64[stack + frame.mlo_v]
                a2 = mem64[stack + frame.mhi_v]
                a3 = mem64[stack + frame.sh_v]
                invoke _ff_ryu_mulshift64
                mem64[stack + frame.vp_v] = r0

                a0 = mem64[stack + frame.mm_v]
                a1 = mem64[stack + frame.mlo_v]
                a2 = mem64[stack + frame.mhi_v]
                a3 = mem64[stack + frame.sh_v]
                invoke _ff_ryu_mulshift64
                mem64[stack + frame.vm_v] = r0

                // Exact trailing-zero checks for e2 < 0
                if sv2 <=u 1 then
                    t0 = 1
                    mem64[stack + frame.vrz_v] = t0
                    t0 = mem64[stack + frame.acc_v]
                    if t0 ~= 0 then
                        t1 = mem64[stack + frame.mms_v]
                        mem64[stack + frame.vmz_v] = t1
                    else
                        t1 = mem64[stack + frame.vp_v]
                        t1 -= 1
                        mem64[stack + frame.vp_v] = t1
                    end
                elseif sv2 <u 63 then
                    // vrIsTrailingZeros = ((mv & ((1 << (q - 1)) - 1)) == 0)
                    a3 = sv2
                    a3 -= 1
                    t0 = 1
                    if_arch aarch64
                        lsl @t0, @t0, @a3
                    elseif_arch x86_64
                        shl @t0, cl
                    end
                    t0 -= 1
                    t1 = mem64[stack + frame.mv_v]
                    t1 &= t0
                    if t1 == 0 then
                        t0 = 1
                        mem64[stack + frame.vrz_v] = t0
                    end
                end
            end

            // Digit trimming loop
            // Keep vr @ sv0, vp @ sv1, vm @ sv2, removed @ sv3, lrd @ sv4
            sv0 = mem64[stack + frame.vr_v]
            sv1 = mem64[stack + frame.vp_v]
            sv2 = mem64[stack + frame.vm_v]
            sv3 = 0 // removed
            sv4 = 0 // lastRemovedDigit (or roundUp in fast path)

            t0 = mem64[stack + frame.vmz_v]
            t1 = mem64[stack + frame.vrz_v]
            t0 |= t1
            if t0 ~= 0 then
                // General path (with trailing-zero tracking)
                while sv0 == sv0 do
                    a0 = sv1
                    a1 = 10
                    invoke _ff_divrem_u64
                    sv5 = r0 // vpDiv10
                    a0 = sv2
                    a1 = 10
                    invoke _ff_divrem_u64
                    // r0 = vmDiv10, r1 = vmMod10
                    if sv5 <=u r0 then
                        break
                    end
                    sv2 = r0 // vm = vmDiv10
                    sv1 = sv5 // vp = vpDiv10
                    if r1 ~= 0 then
                        t0 = 0
                        mem64[stack + frame.vmz_v] = t0
                    end
                    if sv4 ~= 0 then
                        t0 = 0
                        mem64[stack + frame.vrz_v] = t0
                    end
                    a0 = sv0
                    a1 = 10
                    invoke _ff_divrem_u64
                    sv0 = r0 // vr = vrDiv10
                    sv4 = r1 // lastRemovedDigit = vrMod10
                    sv3 += 1
                end

                t0 = mem64[stack + frame.vmz_v]
                if t0 ~= 0 then
                    while sv0 == sv0 do
                        a0 = sv2
                        a1 = 10
                        invoke _ff_divrem_u64
                        if r1 ~= 0 then
                            break
                        end
                        sv2 = r0
                        a0 = sv1
                        a1 = 10
                        invoke _ff_divrem_u64
                        sv1 = r0
                        if sv4 ~= 0 then
                            t0 = 0
                            mem64[stack + frame.vrz_v] = t0
                        end
                        a0 = sv0
                        a1 = 10
                        invoke _ff_divrem_u64
                        sv0 = r0
                        sv4 = r1
                        sv3 += 1
                    end
                end

                // Halfway tie-to-even check:
                // if vrIsTrailingZeros && lastRemovedDigit == 5 && (vr % 2 == 0): lastRemovedDigit = 4
                t0 = mem64[stack + frame.vrz_v]
                if t0 ~= 0 then
                    if sv4 == 5 then
                        t1 = sv0
                        t1 &= 1
                        if t1 == 0 then
                            sv4 = 4
                        end
                    end
                end

                // roundUp = (vr == vm && (!accept_bounds || !vmIsTrailingZeros)) || (lastRemovedDigit >= 5)
                t0 = 0
                if sv4 >=u 5 then
                    t0 = 1
                elseif sv0 == sv2 then
                    t1 = mem64[stack + frame.acc_v]
                    if t1 == 0 then
                        t0 = 1
                    else
                        t1 = mem64[stack + frame.vmz_v]
                        if t1 == 0 then
                            t0 = 1
                        end
                    end
                end
                sv0 += t0
            else
                // Fast path (neither vm nor vr has trailing zeros)
                while sv0 == sv0 do
                    a0 = sv1
                    a1 = 10
                    invoke _ff_divrem_u64
                    sv5 = r0 // vpDiv10
                    a0 = sv2
                    a1 = 10
                    invoke _ff_divrem_u64
                    if sv5 <=u r0 then
                        break
                    end
                    sv1 = sv5
                    sv2 = r0
                    a0 = sv0
                    a1 = 10
                    invoke _ff_divrem_u64
                    sv0 = r0
                    if r1 >=u 5 then
                        sv4 = 1
                    else
                        sv4 = 0
                    end
                    sv3 += 1
                end
                if sv0 == sv2 then
                    sv0 += 1
                else
                    sv0 += sv4
                end
            end

            // exp10 = e10 + removed
            sv1 = mem64[stack + frame.e10_v]
            sv1 += sv3

            // Strip any trailing zeros from sig (e.g., after round-up from ...9 to ...0)
            while sv0 >=u 10 do
                a0 = sv0
                a1 = 10
                invoke _ff_divrem_u64
                if r1 ~= 0 then
                    break
                end
                sv0 = r0
                sv1 += 1
            end

            r0 = sv0
            r1 = sv1
        end
        ret
    end

// _ff_fmt_shortest_dec(sign, dst, cap, sig, exp10) -> (written, ok)
// Renders shortest decimal (fixed vs normalized scientific, fixed on tie) into dst.
_ff_fmt_shortest_dec:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4, sv5 @ abi.s5
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(sign_v: u64, exp10_v: u64, dst_v: u64, cap_v: u64, n_v: u64, k_v: u64, digs: u8[24], scratch: u8[32]), align 16
            mem64[stack + frame.sign_v] = a0
            mem64[stack + frame.dst_v] = a1
            mem64[stack + frame.cap_v] = a2
            mem64[stack + frame.exp10_v] = a4

            // Extract ASCII digits of sig (a3) in reverse into digs[..24), then forward into digs[0..n)
            sv0 = a3
            addr_stack @sv1, frame.digs
            sv2 = 24
            while sv0 ~= 0 do
                a0 = sv0
                a1 = 10
                invoke _ff_divrem_u64
                sv0 = r0
                t0 = r1
                t0 += '0'
                sv2 -= 1
                mem8[sv1 + sv2] = t0
            end
            // Copy digs[sv2..24) -> digs[0..n)
            sv3 = 0
            while sv2 <u 24 do
                t0 = mem8[sv1 + sv2]
                mem8[sv1 + sv3] = t0
                sv2 += 1
                sv3 += 1
            end
            // sv3 = n (digit count, 1..17)
            mem64[stack + frame.n_v] = sv3

            // k = exp10 + n - 1
            sv4 = mem64[stack + frame.exp10_v]
            sv4 += sv3
            sv4 -= 1
            mem64[stack + frame.k_v] = sv4

            // Compute len_fix @ sv0
            t0 = mem64[stack + frame.exp10_v]
            if t0 >=s 0 then
                sv0 = sv3
                sv0 += t0
            elseif sv4 >=s 0 then
                sv0 = sv3
                sv0 += 1
            else
                sv0 = sv3
                sv0 += 1
                sv0 -= sv4
            end

            // Compute len_sci @ sv2 = n + (n > 1 ? 1 : 0) + 1 + (k < 0 ? 1 : 0) + digits(|k|)
            sv2 = sv3
            if sv3 >u 1 then
                sv2 += 1
            end
            sv2 += 1 // 'e'
            t0 = sv4
            if t0 <s 0 then
                sv2 += 1 // '-'
                t0 = -t0
            end
            if t0 >=u 100 then
                sv2 += 3
            elseif t0 >=u 10 then
                sv2 += 2
            else
                sv2 += 1
            end

            // Format into scratch @ sv5, cursor @ sv3
            addr_stack @sv5, frame.scratch
            sv3 = 0
            t0 = mem64[stack + frame.sign_v]
            if t0 ~= 0 then
                t1 = '-'
                mem8[sv5 + sv3] = t1
                sv3 += 1
            end

            if sv0 <=u sv2 then
                // Fixed notation
                sv0 = mem64[stack + frame.exp10_v]
                sv2 = mem64[stack + frame.n_v]
                if sv0 >=s 0 then
                    // digits[0..n) + '0' * exp10
                    sv4 = 0
                    while sv4 <u sv2 do
                        t0 = mem8[sv1 + sv4]
                        mem8[sv5 + sv3] = t0
                        sv3 += 1
                        sv4 += 1
                    end
                    t0 = '0'
                    sv4 = 0
                    while sv4 <u sv0 do
                        mem8[sv5 + sv3] = t0
                        sv3 += 1
                        sv4 += 1
                    end
                else
                    sv0 = mem64[stack + frame.k_v]
                    if sv0 >=s 0 then
                        // digits[0..k+1) + '.' + digits[k+1..n)
                        sv0 += 1
                        sv4 = 0
                        while sv4 <u sv0 do
                            t0 = mem8[sv1 + sv4]
                            mem8[sv5 + sv3] = t0
                            sv3 += 1
                            sv4 += 1
                        end
                        t0 = '.'
                        mem8[sv5 + sv3] = t0
                        sv3 += 1
                        while sv4 <u sv2 do
                            t0 = mem8[sv1 + sv4]
                            mem8[sv5 + sv3] = t0
                            sv3 += 1
                            sv4 += 1
                        end
                    else
                        // "0." + '0' * (-k - 1) + digits[0..n)
                        t0 = '0'
                        mem8[sv5 + sv3] = t0
                        sv3 += 1
                        t0 = '.'
                        mem8[sv5 + sv3] = t0
                        sv3 += 1
                        sv0 = -sv0
                        sv0 -= 1
                        t0 = '0'
                        sv4 = 0
                        while sv4 <u sv0 do
                            mem8[sv5 + sv3] = t0
                            sv3 += 1
                            sv4 += 1
                        end
                        sv4 = 0
                        while sv4 <u sv2 do
                            t0 = mem8[sv1 + sv4]
                            mem8[sv5 + sv3] = t0
                            sv3 += 1
                            sv4 += 1
                        end
                    end
                end
            else
                // Scientific notation: d[0] + ('.' + d[1..n) if n > 1) + 'e' + ('-' if k < 0) + |k|
                sv2 = mem64[stack + frame.n_v]
                t0 = mem8[sv1]
                mem8[sv5 + sv3] = t0
                sv3 += 1
                if sv2 >u 1 then
                    t0 = '.'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                    sv4 = 1
                    while sv4 <u sv2 do
                        t0 = mem8[sv1 + sv4]
                        mem8[sv5 + sv3] = t0
                        sv3 += 1
                        sv4 += 1
                    end
                end
                t0 = 'e'
                mem8[sv5 + sv3] = t0
                sv3 += 1
                sv4 = mem64[stack + frame.k_v]
                if sv4 <s 0 then
                    t0 = '-'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                    sv4 = -sv4
                end
                if sv4 >=u 100 then
                    a0 = sv4
                    a1 = 100
                    invoke _ff_divrem_u64
                    t0 = r0
                    t0 += '0'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                    sv4 = r1
                    a0 = sv4
                    a1 = 10
                    invoke _ff_divrem_u64
                    t0 = r0
                    t0 += '0'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                    t0 = r1
                    t0 += '0'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                elseif sv4 >=u 10 then
                    a0 = sv4
                    a1 = 10
                    invoke _ff_divrem_u64
                    t0 = r0
                    t0 += '0'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                    t0 = r1
                    t0 += '0'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                else
                    t0 = sv4
                    t0 += '0'
                    mem8[sv5 + sv3] = t0
                    sv3 += 1
                end
            end

            // Verify cap >= total_len before writing to dst
            a3 = mem64[stack + frame.dst_v]
            a4 = mem64[stack + frame.cap_v]
            if a4 <u sv3 then
                r0 = 0
                r1 = 0
            else
                sv4 = 0
                while sv4 <u sv3 do
                    t0 = mem8[sv5 + sv4]
                    mem8[a3 + sv4] = t0
                    sv4 += 1
                end
                r0 = sv3
                r1 = 1
            end
        end
        ret
    end

// fmt_f64_shortest_bits(bits: u64, dst: *u8, cap: usize) -> (written: usize, ok: bool)
fmt_f64_shortest_bits:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sv0 = a0 // bits
            sv1 = a1 // dst
            sv2 = a2 // cap

            // sign @ sv3 = bits >> 63
            sv3 = sv0
            sv3 >>= 63

            // ieee_exp @ t0 = (bits >> 52) & 0x7ff
            t0 = sv0
            t0 >>= 52
            t0 &= FF_EXP_MASK

            // ieee_frac @ t1 = bits & FF_FRAC_MASK
            movi @t1, FF_FRAC_MASK
            t1 &= sv0

            if t0 == FF_EXP_MASK then
                if t1 ~= 0 then
                    // "nan"
                    if sv2 <u 3 then
                        r0 = 0
                        r1 = 0
                    else
                        t0 = 'n'
                        mem8[sv1] = t0
                        t0 = 'a'
                        mem8[sv1 + 1] = t0
                        t0 = 'n'
                        mem8[sv1 + 2] = t0
                        r0 = 3
                        r1 = 1
                    end
                elseif sv3 ~= 0 then
                    // "-inf"
                    if sv2 <u 4 then
                        r0 = 0
                        r1 = 0
                    else
                        t0 = '-'
                        mem8[sv1] = t0
                        t0 = 'i'
                        mem8[sv1 + 1] = t0
                        t0 = 'n'
                        mem8[sv1 + 2] = t0
                        t0 = 'f'
                        mem8[sv1 + 3] = t0
                        r0 = 4
                        r1 = 1
                    end
                else
                    // "inf"
                    if sv2 <u 3 then
                        r0 = 0
                        r1 = 0
                    else
                        t0 = 'i'
                        mem8[sv1] = t0
                        t0 = 'n'
                        mem8[sv1 + 1] = t0
                        t0 = 'f'
                        mem8[sv1 + 2] = t0
                        r0 = 3
                        r1 = 1
                    end
                end
            elseif t0 == 0 then
                if t1 == 0 then
                    // ±0.0
                    if sv3 ~= 0 then
                        if sv2 <u 2 then
                            r0 = 0
                            r1 = 0
                        else
                            t0 = '-'
                            mem8[sv1] = t0
                            t0 = '0'
                            mem8[sv1 + 1] = t0
                            r0 = 2
                            r1 = 1
                        end
                    else
                        if sv2 <u 1 then
                            r0 = 0
                            r1 = 0
                        else
                            t0 = '0'
                            mem8[sv1] = t0
                            r0 = 1
                            r1 = 1
                        end
                    end
                else
                    // Subnormal f64: m2 = ieee_frac, e2 = -1076, mm_shift = 1, accept_bounds = ((m2 & 1) == 0)
                    a0 = t1
                    a1 = -1076
                    a2 = 1
                    a3 = t1
                    a3 &= 1
                    if a3 == 0 then
                        a3 = 1
                    else
                        a3 = 0
                    end
                    invoke _ff_ryu_d2d
                    a3 = r0
                    a4 = r1
                    a0 = sv3
                    a1 = sv1
                    a2 = sv2
                    invoke _ff_fmt_shortest_dec
                end
            else
                // Normal f64: m2 = (1 << 52) | ieee_frac, e2 = ieee_exp - 1077
                // mm_shift = (ieee_frac != 0 || ieee_exp <= 1) ? 1 : 0
                a2 = 0
                if t1 ~= 0 then
                    a2 = 1
                elseif t0 <=u 1 then
                    a2 = 1
                end
                movi @a0, FF_IMP_BIT
                a0 |= t1
                a1 = t0
                a1 -= 1077
                a3 = a0
                a3 &= 1
                if a3 == 0 then
                        a3 = 1
                    else
                        a3 = 0
                    end
                invoke _ff_ryu_d2d
                a3 = r0
                a4 = r1
                a0 = sv3
                a1 = sv1
                a2 = sv2
                invoke _ff_fmt_shortest_dec
            end
        end
        ret
    end

// fmt_f32_shortest_bits(bits: u32, dst: *u8, cap: usize) -> (written: usize, ok: bool)
fmt_f32_shortest_bits:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            // Zero-extend low 32 bits so dirty upper 32 bits cannot corrupt decoding
            a0:32 := a0:32
            sv0 = a0 // bits
            sv1 = a1 // dst
            sv2 = a2 // cap

            // sign @ sv3 = bits >> 31
            sv3 = sv0
            sv3 >>= 31

            // ieee_exp @ t0 = (bits >> 23) & 0xff
            t0 = sv0
            t0 >>= 23
            t0 &= 0xff

            // ieee_frac @ t1 = bits & 0x7fffff
            movi @t1, 0x7fffff
            t1 &= sv0

            if t0 == 0xff then
                if t1 ~= 0 then
                    // "nan"
                    if sv2 <u 3 then
                        r0 = 0
                        r1 = 0
                    else
                        t0 = 'n'
                        mem8[sv1] = t0
                        t0 = 'a'
                        mem8[sv1 + 1] = t0
                        t0 = 'n'
                        mem8[sv1 + 2] = t0
                        r0 = 3
                        r1 = 1
                    end
                elseif sv3 ~= 0 then
                    // "-inf"
                    if sv2 <u 4 then
                        r0 = 0
                        r1 = 0
                    else
                        t0 = '-'
                        mem8[sv1] = t0
                        t0 = 'i'
                        mem8[sv1 + 1] = t0
                        t0 = 'n'
                        mem8[sv1 + 2] = t0
                        t0 = 'f'
                        mem8[sv1 + 3] = t0
                        r0 = 4
                        r1 = 1
                    end
                else
                    // "inf"
                    if sv2 <u 3 then
                        r0 = 0
                        r1 = 0
                    else
                        t0 = 'i'
                        mem8[sv1] = t0
                        t0 = 'n'
                        mem8[sv1 + 1] = t0
                        t0 = 'f'
                        mem8[sv1 + 2] = t0
                        r0 = 3
                        r1 = 1
                    end
                end
            elseif t0 == 0 then
                if t1 == 0 then
                    // ±0.0
                    if sv3 ~= 0 then
                        if sv2 <u 2 then
                            r0 = 0
                            r1 = 0
                        else
                            t0 = '-'
                            mem8[sv1] = t0
                            t0 = '0'
                            mem8[sv1 + 1] = t0
                            r0 = 2
                            r1 = 1
                        end
                    else
                        if sv2 <u 1 then
                            r0 = 0
                            r1 = 0
                        else
                            t0 = '0'
                            mem8[sv1] = t0
                            r0 = 1
                            r1 = 1
                        end
                    end
                else
                    // Subnormal f32: m2 = ieee_frac, e2 = -151, mm_shift = 1, accept_bounds = ((m2 & 1) == 0)
                    a0 = t1
                    a1 = -151
                    a2 = 1
                    a3 = t1
                    a3 &= 1
                    if a3 == 0 then
                        a3 = 1
                    else
                        a3 = 0
                    end
                    invoke _ff_ryu_d2d
                    a3 = r0
                    a4 = r1
                    a0 = sv3
                    a1 = sv1
                    a2 = sv2
                    invoke _ff_fmt_shortest_dec
                end
            else
                // Normal f32: m2 = (1 << 23) | ieee_frac, e2 = ieee_exp - 152
                // mm_shift = (ieee_frac != 0 || ieee_exp <= 1) ? 1 : 0
                a2 = 0
                if t1 ~= 0 then
                    a2 = 1
                elseif t0 <=u 1 then
                    a2 = 1
                end
                movi @a0, 0x800000
                a0 |= t1
                a1 = t0
                a1 -= 152
                a3 = a0
                a3 &= 1
                if a3 == 0 then
                        a3 = 1
                    else
                        a3 = 0
                    end
                invoke _ff_ryu_d2d
                a3 = r0
                a4 = r1
                a0 = sv3
                a1 = sv1
                a2 = sv2
                invoke _ff_fmt_shortest_dec
            end
        end
        ret
    end

// ---- Compressed Stride-26 Ryū Power-of-5 Lookup Tables (Read-Only in text) ----
align 8
_ff_ryu_split_base:
    qword 0x0000000000000000, 0x1000000000000000
    qword 0x0000000000000000, 0x14adf4b7320334b9
    qword 0x0e549208b31adb10, 0x1aba4714957d300d
    qword 0x6dc6ad264d8f0866, 0x1145b7e285bf98f5
    qword 0xeb1dbd923d8596ca, 0x1652efdc6018a1fc
    qword 0xb4c1b80b22ae923c, 0x1cda62055b2d9d83
    qword 0x5bb28b4e8f7e4c30, 0x12a5568b9f52f416
    qword 0xf08aed437682d4fb, 0x1819651531f9e78f
    qword 0xb4ee134ad99bf150, 0x1f25c186a6f04c28
    qword 0x16499ecb70c25f03, 0x1420eb449c8842e6
    qword 0x85a56ead360865b0, 0x1a03fde214caf085
    qword 0x093db1d57999890b, 0x10cfeb353a97dad8
    qword 0xcf38bb735e3f36ac, 0x15baaf44fa52673e
_ff_ryu_inv_base:
    qword 0x0000000000000000, 0x2000000000000000
    qword 0x52a6c95fc0655033, 0x18c240c4aecb13bb
    qword 0x7ca8d50071dfc805, 0x1327fc58da0f6ff5
    qword 0x6520247d3556476d, 0x1da48ce468e7c702
    qword 0x6139cdd76802e6e8, 0x16ef5b40c2fc7779
    qword 0xf951a7ff43de8c78, 0x11bebdf578b2f391
    qword 0x7be8bee8d6e957e7, 0x1b758d848fac54b0
    qword 0x8bd3f9e999a423e9, 0x153eda614071a3b7
    qword 0x0848f973cb3ee3cd, 0x10701bd527b4978c
    qword 0x153285ebb9efbfa1, 0x196fbb9bb44db44d
    qword 0xadeee7f86c07b695, 0x13ae3591f5b4d936
    qword 0x4d686a4eaf182221, 0x1e74404f3daada91
    qword 0x98c0a106e09ebd9e, 0x17900ea4fda7c257
_ff_ryu_pow5_small:
    qword 0x0000000000000001, 0x0000000000000005
    qword 0x0000000000000019, 0x000000000000007d
    qword 0x0000000000000271, 0x0000000000000c35
    qword 0x0000000000003d09, 0x000000000001312d
    qword 0x000000000005f5e1, 0x00000000001dcd65
    qword 0x00000000009502f9, 0x0000000002e90edd
    qword 0x000000000e8d4a51, 0x0000000048c27395
    qword 0x000000016bcc41e9, 0x000000071afd498d
    qword 0x0000002386f26fc1, 0x000000b1a2bc2ec5
    qword 0x000003782dace9d9, 0x00001158e460913d
    qword 0x000056bc75e2d631, 0x0001b1ae4d6e2ef5
    qword 0x000878678326eac9, 0x002a5a058fc295ed
    qword 0x00d3c21bcecceda1, 0x0422ca8b0a00a425
_ff_ryu_split_off:
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x40, 0x95, 0x59, 0x69, 0x59, 0x55, 0x55, 0x54, 0x55, 0x15, 0x55, 0x55, 0x56
    byte 0x04, 0x05, 0x15, 0x41, 0x10, 0x54, 0x55, 0x40, 0x45, 0x51, 0x55, 0x44, 0x40, 0x45, 0x50, 0x44
    byte 0x50, 0x55, 0x55, 0x45, 0x00, 0x40, 0x00, 0x40, 0x40, 0x04, 0x44, 0x96, 0x65, 0x55, 0x56, 0x55
    byte 0x45, 0x40, 0x45, 0x54, 0x51, 0x41, 0x15, 0x40, 0x55, 0x91, 0x55, 0x55, 0x55, 0x55, 0x40, 0x51
    byte 0x05, 0x01
align 8
_ff_ryu_inv_off:
    byte 0xa9, 0x9a, 0xa9, 0xa9, 0x9a, 0xaa, 0x5a, 0x59, 0x55, 0x65, 0x59, 0x65, 0x69, 0x59, 0x95, 0x55
    byte 0x55, 0x55, 0x56, 0x95, 0xaa, 0xaa, 0x6a, 0x96, 0xa9, 0x59, 0x55, 0x55, 0x99, 0x55, 0x56, 0x55
    byte 0x55, 0x55, 0x55, 0x95, 0x96, 0x55, 0x55, 0x99, 0xa5, 0x99, 0x9a, 0xa5, 0xa9, 0x55, 0xaa, 0xaa
    byte 0xa9, 0xaa, 0xba, 0xa6, 0x55, 0x95, 0x55, 0x95, 0x56, 0x55, 0x55, 0x56, 0x55, 0x5a, 0x56, 0x55
    byte 0x66, 0xa9, 0xa6, 0xa6, 0xa9, 0xaa, 0xaa, 0x5a, 0x55

end
