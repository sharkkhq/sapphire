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

end
