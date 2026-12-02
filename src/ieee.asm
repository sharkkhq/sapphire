// Exact Freestanding IEEE-754 f32/f64 Literal Parser & AArch64 FP-imm8 Codec
// Uses 2048-bit (32 x u64) exact integer arithmetic for guaranteed round-to-nearest-even
// matching C17 strtof/strtod with zero libc dependency.

BI_WORDS = 32
BI_BYTES = 256

contract bi_zero
    inputs    abi.arg0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract bi_is_zero
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract bi_bitlen
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract bi_cmp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract bi_sub
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract bi_shl1
    inputs    abi.arg0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract bi_shl
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract bi_mul_add
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract bi_mul_pow10
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end
contract pack_ratio
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract parse_float_bits
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 688
    stack_net 0
end
contract u64_to_fp_bits
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract encode_fp_imm8
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract out_fp_imm8
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

align 4
// ---- 2048-bit Unsigned BigInt Primitives ----
// bi_zero(arg0=p)
bi_zero:
    do portable
        let ptr @ abi.arg0, off @ abi.arg1, z @ abi.arg2
        off = 0
        z = 0
        repeat
            mem64[ptr + off] = z
            off += 8
        until off >=s BI_BYTES
        ret
    end

// bi_is_zero(arg0=p) -> ret0=1 if zero else 0
bi_is_zero:
    do portable
        let ptr @ abi.arg0, off @ abi.arg1, w @ abi.arg2, res @ abi.ret0
        off = 0
        repeat
            w = mem64[ptr + off]
            if w ~= 0 then
                res = 0
                ret
            end
            off += 8
        until off >=s BI_BYTES
        res = 1
        ret
    end

// bi_bitlen(arg0=p) -> ret0 = 1-based bit length (0 if zero)
bi_bitlen:
    do portable
        let ptr @ abi.arg0, idx @ abi.arg1, w @ abi.arg2
        let nbits @ abi.arg3, tmp @ abi.arg4, res @ abi.ret0
        idx = BI_WORDS - 1
        while idx >=s 0 do
            w = mem64[ptr + idx * 8]
            if w ~= 0 then
                if_arch aarch64
                    clz @nbits, @w
                    mov @tmp, 64
                    sub @nbits, @tmp, @nbits
                elseif_arch x86
                    bsr @nbits, @w
                    add @nbits, 1
                end
                idx <<= 6
                idx += nbits
                res = idx
                ret
            end
            idx -= 1
        end
        res = 0
        ret
    end

// bi_cmp(arg0=a, arg1=b) -> ret0 = -1 (a<b), 0 (a==b), 1 (a>b)
bi_cmp:
    do portable
        let pa @ abi.arg0, pb @ abi.arg1, idx @ abi.arg2
        let wa @ abi.arg3, wb @ abi.arg4, res @ abi.ret0
        idx = BI_WORDS - 1
        while idx >=s 0 do
            wa = mem64[pa + idx * 8]
            wb = mem64[pb + idx * 8]
            if wa <u wb then
                res = -1
                ret
            end
            if wa >u wb then
                res = 1
                ret
            end
            idx -= 1
        end
        res = 0
        ret
    end

// bi_sub(arg0=a, arg1=b): a -= b (assumes a >= b)
bi_sub:
    do portable
        let pa @ abi.arg0, pb @ abi.arg1, off @ abi.arg2
        let wa @ abi.arg3, wb @ abi.arg4, borrow @ abi.arg5, nb @ abi.t0
        off = 0
        borrow = 0
        repeat
            wa = mem64[pa + off]
            wb = mem64[pb + off]
            nb = 0
            if wa <u wb then
                nb = 1
            end
            wa -= wb
            if wa <u borrow then
                nb = 1
            end
            wa -= borrow
            borrow = nb
            mem64[pa + off] = wa
            off += 8
        until off >=s BI_BYTES
        ret
    end

// bi_shl1(arg0=a): a <<= 1
bi_shl1:
    do portable
        let ptr @ abi.arg0, off @ abi.arg1, carry @ abi.arg2
        let w @ abi.arg3, nc @ abi.arg4
        off = 0
        carry = 0
        repeat
            w = mem64[ptr + off]
            nc = w
            nc >>= 63
            w <<= 1
            w |= carry
            mem64[ptr + off] = w
            carry = nc
            off += 8
        until off >=s BI_BYTES
        ret
    end

// bi_shl(arg0=a, arg1=shift_bits): a <<= shift_bits
bi_shl:
    do portable
        let ptr @ abi.arg0, shift @ abi.arg1, wshift @ abi.arg2, bshift @ abi.arg3
        let idx @ abi.arg4, w @ abi.arg5, prev @ abi.t0, inv @ abi.t1
        assert_distinct ptr, bshift
        assert_distinct w, bshift
        assert_distinct prev, bshift
        if shift == 0 then
            ret
        end
        wshift = shift
        wshift >>= 6
        bshift = shift
        bshift &= 63
        if wshift ~= 0 then
            idx = BI_WORDS - 1
            while idx >=s wshift do
                shift = idx
                shift -= wshift
                w = mem64[ptr + shift * 8]
                mem64[ptr + idx * 8] = w
                idx -= 1
            end
            w = 0
            while idx >=s 0 do
                mem64[ptr + idx * 8] = w
                idx -= 1
            end
        end
        if bshift == 0 then
            ret
        end
        inv = 64
        inv -= bshift
        idx = BI_WORDS - 1
        while idx >s 0 do
            w = mem64[ptr + idx * 8]
            shift = idx
            shift -= 1
            prev = mem64[ptr + shift * 8]
            if_arch aarch64
                lsl @w, @w, @bshift
                lsr @prev, @prev, @inv
            elseif_arch x86
                shl @w, cl
                mov @shift, rcx
                mov rcx, @inv
                shr @prev, cl
                mov rcx, @shift
            end
            w |= prev
            mem64[ptr + idx * 8] = w
            idx -= 1
        end
        w = mem64[ptr]
        if_arch aarch64
            lsl @w, @w, @bshift
        elseif_arch x86
            shl @w, cl
        end
        mem64[ptr] = w
        ret
    end

// bi_mul_add(arg0=a, arg1=mul_u64, arg2=add_u64): a = a * mul + add
bi_mul_add:
    do portable
        let ptr @ abi.arg0, mul_v @ abi.arg1, add_v @ abi.arg2
        let off @ abi.arg3, carry @ abi.arg4, w @ abi.arg5
        let lo @ abi.t0, hi @ abi.t1
        off = 0
        carry = add_v
        repeat
            w = mem64[ptr + off]
            if_arch aarch64
                mul @lo, @w, @mul_v
                umulh @hi, @w, @mul_v
                adds @lo, @lo, @carry
                adc @carry, @hi, xzr
            elseif_arch x86
                mov rax, @w
                mul @mul_v
                add rax, @carry
                adc rdx, 0
                mov @lo, rax
                mov @carry, rdx
            end
            mem64[ptr + off] = lo
            off += 8
        until off >=s BI_BYTES
        ret
    end

// bi_mul_pow10(arg0=a, arg1=exp_nonneg): a *= 10^exp
bi_mul_pow10:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let ptr @ abi.s0, exp @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            ptr = a0
            exp = a1
            while exp >=s 9 do
                a0 = ptr
                movi @a1, 1000000000
                a2 = 0
                invoke bi_mul_add
                exp -= 9
            end
            while exp ~= 0 do
                a0 = ptr
                a1 = 10
                a2 = 0
                invoke bi_mul_add
                exp -= 1
            end
        end
        ret
    end

// ---- Core Rational -> IEEE-754 Round-to-Nearest-Even Packer ----
// pack_ratio(arg0=N*, arg1=D*, arg2=exp_adj, arg3=is_f32, arg4=sign(0|1)) -> ret0=ieee_bits
// Computes exact round-to-nearest-even of (-1)^sign * (N / D) * 2^exp_adj
pack_ratio:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.arg5, t1 @ abi.t0, t2 @ abi.t1
        let res @ abi.ret0
        let pn @ abi.s0, pd @ abi.s1, q @ abi.s2, cnt @ abi.s3, exp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_f32: u64, sp_sign: u64), align 16
            pn = a0
            pd = a1
            exp = a2
            mem64[stack + frame.sp_f32] = a3
            mem64[stack + frame.sp_sign] = a4

            // If N == 0 -> signed zero
            a0 = pn
            invoke bi_bitlen
            if res == 0 then
                goto .pr_zero
            end
            q = res                 // bn
            a0 = pd
            invoke bi_bitlen
            cnt = res               // bd

            // exp = exp_adj + (bn - bd)
            t0 = q
            t0 -= cnt
            exp += t0

            // Align top bits of N and D
            if q <s cnt then
                a0 = pn
                a1 = cnt
                a1 -= q
                invoke bi_shl
            elseif q >s cnt then
                a0 = pd
                a1 = q
                a1 -= cnt
                invoke bi_shl
            end

            a0 = pn
            a1 = pd
            invoke bi_cmp
            if res <s 0 then
                a0 = pn
                invoke bi_shl1
                exp -= 1
            end

            // Now D <= N < 2*D, value = (N/D) * 2^exp
            t0 = mem64[stack + frame.sp_f32]
            if t0 ~= 0 then
                t1 = 24             // P
                t2 = 127            // bias (also emax)
                cnt = -126          // emin
            else
                t1 = 53             // P
                t2 = 1023           // bias (also emax)
                cnt = -1022         // emin
            end

            if exp >s t2 then
                goto .pr_inf
            end
            if exp <s cnt then
                // Subnormal: shift = emin - exp
                cnt -= exp
                if cnt >s t1 then
                    goto .pr_zero   // strictly < 0.5 * TRUE_MIN
                end
                t1 -= cnt
                cnt = t1            // nbits = P - shift (0..P-1)
                exp = 0             // biased_exp = 0
            else
                exp += t2           // biased_exp = exp + bias
                cnt = t1            // nbits = P
            end

            // Extract cnt quotient bits into q
            q = 0
            while cnt ~= 0 do
                q <<= 1
                a0 = pn
                a1 = pd
                invoke bi_cmp
                if res >=s 0 then
                    a0 = pn
                    a1 = pd
                    invoke bi_sub
                    q |= 1
                end
                a0 = pn
                invoke bi_shl1
                cnt -= 1
            end

            // Round bit r in cnt
            cnt = 0
            a0 = pn
            a1 = pd
            invoke bi_cmp
            if res >=s 0 then
                a0 = pn
                a1 = pd
                invoke bi_sub
                cnt = 1
            end

            if cnt ~= 0 then
                a0 = pn
                invoke bi_is_zero
                t0 = q
                t0 &= 1
                if res == 0 then
                    goto .pr_rup
                end
                if t0 ~= 0 then
                .pr_rup:
                    q += 1
                    t0 = mem64[stack + frame.sp_f32]
                    if exp == 0 then
                        // Subnormal carry into normal? q == 1 << (P - 1)
                        t1 = 1
                        if t0 ~= 0 then
                            t1 <<= 23
                        else
                            t1 <<= 52
                        end
                        if q == t1 then
                            exp = 1
                            q = 0
                        end
                    else
                        t1 = 1
                        if t0 ~= 0 then
                            t1 <<= 24
                            t2 = 255
                        else
                            t1 <<= 53
                            t2 = 2047
                        end
                        if q == t1 then
                            q >>= 1
                            exp += 1
                            if exp >=s t2 then
                                goto .pr_inf
                            end
                        end
                    end
                end
            end

            // Pack biased_exp and mantissa
            t0 = mem64[stack + frame.sp_f32]
            if t0 ~= 0 then
                q &= 0x7fffff
                exp <<= 23
            else
                t1 = 1
                t1 <<= 52
                t1 -= 1
                q &= t1
                exp <<= 52
            end
            exp |= q
            res = exp
            goto .pr_sign

        .pr_zero:
            res = 0
            goto .pr_sign
        .pr_inf:
            t0 = mem64[stack + frame.sp_f32]
            if t0 ~= 0 then
                res = 0x7f80
                res <<= 16
            else
                res = 0x7ff0
                res <<= 48
            end
        .pr_sign:
            t1 = mem64[stack + frame.sp_sign]
            if t1 ~= 0 then
                t0 = mem64[stack + frame.sp_f32]
                t2 = 1
                if t0 ~= 0 then
                    t2 <<= 31
                else
                    t2 <<= 63
                end
                res |= t2
            end
        end
        ret
    end

// ---- Public Entry: parse_float_bits(arg0=cstr, arg1=is_f32) -> ret0=ieee_bits, ret1=ok(1/0) ----
parse_float_bits:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.arg5, t1 @ abi.t0, t2 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let ptr @ abi.s0, pn @ abi.s1, pd @ abi.s2, exp_v @ abi.s3, sig @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf_n: u8[256], buf_d: u8[256], sp_f32: u64, sp_sign: u64, sp_dot: u64, sp_any: u64), align 16
            ptr = a0
            mem64[stack + frame.sp_f32] = a1
            t0 = 0
            mem64[stack + frame.sp_sign] = t0

            a2 = mem8[ptr]
            if a2:32 == '-' then
                t0 = 1
                mem64[stack + frame.sp_sign] = t0
                ptr += 1
            elseif a2:32 == '+' then
                ptr += 1
            end

            addr_stack @pn, frame.buf_n
            addr_stack @pd, frame.buf_d
            a0 = pn
            invoke bi_zero
            a0 = pd
            invoke bi_zero
            t0 = 1
            mem64[pd] = t0          // D = 1

            // Check hex float prefix: 0x / 0X
            a2 = mem8[ptr]
            if a2:32 == '0' then
                a3 = mem8[ptr + 1]
                a3:32 |= 32
                if a3:32 == 'x' then
                    goto .pf_hex
                end
            end

        // ---- Decimal Float Parser ----
            exp_v = 0               // dec_exp = 0
            sig = 0                 // sig_digits = 0
            t0 = 0
            mem64[stack + frame.sp_dot] = t0
            mem64[stack + frame.sp_any] = t0
        .pd_lp:
            a2 = mem8[ptr]
            if a2:32 == '.' then
                t0 = mem64[stack + frame.sp_dot]
                if t0 ~= 0 then
                    goto .pf_bad
                end
                t0 = 1
                mem64[stack + frame.sp_dot] = t0
                ptr += 1
                goto .pd_lp
            end
            if a2:32 <s '0' then
                goto .pd_exp
            end
            if a2:32 >s '9' then
                goto .pd_exp
            end
            t0 = 1
            mem64[stack + frame.sp_any] = t0
            a2:32 -= '0'
            ptr += 1
            // Skip leading zeros before first non-zero digit
            if sig == 0 then
                if a2:32 == 0 then
                    t0 = mem64[stack + frame.sp_dot]
                    if t0 ~= 0 then
                        exp_v -= 1
                    end
                    goto .pd_lp
                end
            end
            if sig >=s 200 then
                if a2:32 ~= 0 then
                    t0 = mem64[pn]
                    t0 |= 1
                    mem64[pn] = t0
                end
                t0 = mem64[stack + frame.sp_dot]
                if t0 == 0 then
                    exp_v += 1
                end
                goto .pd_lp
            end
            a0 = pn
            a1 = 10
            // a2 already holds digit (zero-extended by a2:32 -= '0')
            invoke bi_mul_add
            sig += 1
            t0 = mem64[stack + frame.sp_dot]
            if t0 ~= 0 then
                exp_v -= 1
            end
            goto .pd_lp

        .pd_exp:
            t0 = mem64[stack + frame.sp_any]
            if t0 == 0 then
                goto .pf_bad
            end
            a2 = mem8[ptr]
            if a2:32 ~= 0 then
                a3:32 = a2:32
                a3:32 |= 32
                if a3:32 ~= 'e' then
                    goto .pf_bad
                end
                ptr += 1
                a4 = 0              // esign
                a2 = mem8[ptr]
                if a2:32 == '-' then
                    a4 = 1
                    ptr += 1
                elseif a2:32 == '+' then
                    ptr += 1
                end
                t0 = 0              // eval
                t1 = 0              // edigs
                a2 = mem8[ptr]
                while a2:32 ~= 0 do
                    if a2:32 <s '0' then
                        goto .pf_bad
                    end
                    if a2:32 >s '9' then
                        goto .pf_bad
                    end
                    t1 = 1
                    a2:32 -= '0'
                    if t0 <s 4000 then
                        t2 = 10
                        t0 *= t2
                        t0 += a2
                    end
                    ptr += 1
                    a2 = mem8[ptr]
                end
                if t1 == 0 then
                    goto .pf_bad
                end
                if a4 ~= 0 then
                    t0 = -t0
                end
                exp_v += t0
            end

            // If N == 0 -> signed zero
            if sig == 0 then
                goto .pf_ret_zero
            end
            // Fast overflow / underflow bounds on dec_exp + sig_digits
            t0 = exp_v
            t0 += sig
            if t0 >s 320 then
                goto .pf_ret_inf
            end
            t1 = -350
            if t0 <s t1 then
                goto .pf_ret_zero
            end

            if exp_v >s 0 then
                a0 = pn
                a1 = exp_v
                invoke bi_mul_pow10
            elseif exp_v <s 0 then
                a0 = pd
                a1 = exp_v
                a1 = -a1
                invoke bi_mul_pow10
            end
            a0 = pn
            a1 = pd
            a2 = 0                  // exp_adj = 0
            a3 = mem64[stack + frame.sp_f32]
            a4 = mem64[stack + frame.sp_sign]
            invoke pack_ratio
            r1 = 1
            goto .pf_done

        // ---- Hex Float Parser: 0x[hex][.hex]p[+-]dec ----
        .pf_hex:
            ptr += 2
            exp_v = 0               // bin_exp = 0
            sig = 0                 // sig_hex_digits = 0
            t0 = 0
            mem64[stack + frame.sp_dot] = t0
            mem64[stack + frame.sp_any] = t0
        .ph_lp:
            a2 = mem8[ptr]
            if a2:32 == '.' then
                t0 = mem64[stack + frame.sp_dot]
                if t0 ~= 0 then
                    goto .pf_bad
                end
                t0 = 1
                mem64[stack + frame.sp_dot] = t0
                ptr += 1
                goto .ph_lp
            end
            a0:32 = a2:32
            invoke lexer.hex_val
            if r0 <s 0 then
                goto .ph_exp
            end
            t0 = 1
            mem64[stack + frame.sp_any] = t0
            ptr += 1
            if sig == 0 then
                if r0 == 0 then
                    t0 = mem64[stack + frame.sp_dot]
                    if t0 ~= 0 then
                        exp_v -= 4
                    end
                    goto .ph_lp
                end
            end
            if sig >=s 100 then
                if r0 ~= 0 then
                    t0 = mem64[pn]
                    t0 |= 1
                    mem64[pn] = t0
                end
                t0 = mem64[stack + frame.sp_dot]
                if t0 == 0 then
                    exp_v += 4
                end
                goto .ph_lp
            end
            a2 = r0
            a0 = pn
            a1 = 16
            invoke bi_mul_add
            sig += 1
            t0 = mem64[stack + frame.sp_dot]
            if t0 ~= 0 then
                exp_v -= 4
            end
            goto .ph_lp

        .ph_exp:
            t0 = mem64[stack + frame.sp_any]
            if t0 == 0 then
                goto .pf_bad
            end
            a2 = mem8[ptr]
            a3:32 = a2:32
            a3:32 |= 32
            if a3:32 ~= 'p' then
                goto .pf_bad
            end
            ptr += 1
            a4 = 0                  // esign
            a2 = mem8[ptr]
            if a2:32 == '-' then
                a4 = 1
                ptr += 1
            elseif a2:32 == '+' then
                ptr += 1
            end
            t0 = 0                  // eval
            t1 = 0                  // edigs
            a2 = mem8[ptr]
            while a2:32 ~= 0 do
                if a2:32 <s '0' then
                    goto .pf_bad
                end
                if a2:32 >s '9' then
                    goto .pf_bad
                end
                t1 = 1
                a2:32 -= '0'
                if t0 <s 4000 then
                    t2 = 10
                    t0 *= t2
                    t0 += a2
                end
                ptr += 1
                a2 = mem8[ptr]
            end
            if t1 == 0 then
                goto .pf_bad
            end
            if a4 ~= 0 then
                t0 = -t0
            end
            exp_v += t0
            if sig == 0 then
                goto .pf_ret_zero
            end
            a0 = pn
            a1 = pd
            a2 = exp_v
            a3 = mem64[stack + frame.sp_f32]
            a4 = mem64[stack + frame.sp_sign]
            invoke pack_ratio
            r1 = 1
            goto .pf_done

        .pf_ret_zero:
            r0 = 0
            t1 = mem64[stack + frame.sp_sign]
            if t1 ~= 0 then
                t0 = mem64[stack + frame.sp_f32]
                t2 = 1
                if t0 ~= 0 then
                    t2 <<= 31
                else
                    t2 <<= 63
                end
                r0 |= t2
            end
            r1 = 1
            goto .pf_done
        .pf_ret_inf:
            t0 = mem64[stack + frame.sp_f32]
            if t0 ~= 0 then
                r0 = 0x7f80
                r0 <<= 16
            else
                r0 = 0x7ff0
                r0 <<= 48
            end
            t1 = mem64[stack + frame.sp_sign]
            if t1 ~= 0 then
                t2 = 1
                if t0 ~= 0 then
                    t2 <<= 31
                else
                    t2 <<= 63
                end
                r0 |= t2
            end
            r1 = 1
            goto .pf_done
        .pf_bad:
            r0 = 0
            r1 = 0
        .pf_done:
        end
        ret
    end

// ---- Exact u64 / i64 -> IEEE-754 f32/f64 bits ----
// u64_to_fp_bits(arg0=u64_val, arg1=is_f32, arg2=sign(0|1)) -> ret0=ieee_bits
u64_to_fp_bits:
    do portable
        let val @ abi.arg0, is_f32 @ abi.arg1, sign @ abi.arg2
        let lz @ abi.arg3, exp @ abi.arg4, norm @ abi.arg5
        let q @ abi.t0, tmp @ abi.t1, res @ abi.ret0
        assert_distinct val, lz
        assert_distinct norm, lz
        if val == 0 then
            res = 0
            if sign ~= 0 then
                tmp = 1
                if is_f32 ~= 0 then
                    tmp <<= 31
                else
                    tmp <<= 63
                end
                res |= tmp
            end
            ret
        end
        if_arch aarch64
            clz @lz, @val
            lsl @norm, @val, @lz
        elseif_arch x86
            bsr @lz, @val
            xor @lz, 63
            mov @norm, @val
            shl @norm, cl
        end
        exp = 63
        exp -= lz                   // exp = highest bit index (0..63)
        if is_f32 == 0 then
            // f64: keep bits [63..11] (53 bits), round bit = bit 10, sticky = bits [9..0]
            q = norm
            q >>= 11
            lz = norm
            lz >>= 10
            lz &= 1                 // r
            if lz ~= 0 then
                tmp = norm
                tmp &= 0x3ff        // s
                lz = q
                lz &= 1
                if tmp ~= 0 then
                    goto .u2f_64up
                end
                if lz ~= 0 then
                .u2f_64up:
                    q += 1
                    tmp = q
                    tmp >>= 53
                    if tmp ~= 0 then
                        q >>= 1
                        exp += 1
                    end
                end
            end
            exp += 1023
            tmp = 1
            tmp <<= 52
            tmp -= 1
            q &= tmp
            exp <<= 52
            q |= exp
            res = q
            if sign ~= 0 then
                tmp = 1
                tmp <<= 63
                res |= tmp
            end
            ret
        end
        // f32: keep bits [63..40] (24 bits), round bit = bit 39, sticky = bits [38..0]
        q = norm
        q >>= 40
        lz = norm
        lz >>= 39
        lz &= 1                     // r
        if lz ~= 0 then
            tmp = 1
            tmp <<= 39
            tmp -= 1
            tmp &= norm             // s
            lz = q
            lz &= 1
            if tmp ~= 0 then
                goto .u2f_32up
            end
            if lz ~= 0 then
            .u2f_32up:
                q += 1
                tmp = q
                tmp >>= 24
                if tmp ~= 0 then
                    q >>= 1
                    exp += 1
                end
            end
        end
        exp += 127
        q &= 0x7fffff
        exp <<= 23
        q |= exp
        res = q
        if sign ~= 0 then
            tmp = 1
            tmp <<= 31
            res |= tmp
        end
        ret
    end

// ---- AArch64 8-bit FP Immediate Codec ----
// encode_fp_imm8(arg0=f64_bits) -> ret0=ok(1/0), ret1=imm8
encode_fp_imm8:
    do portable
        let fbits @ abi.arg0, mask @ abi.arg1, sgn @ abi.arg2
        let exp @ abi.arg3, frac @ abi.arg4, bbit @ abi.arg5
        let acc @ abi.t0, ok @ abi.ret0, out_imm @ abi.ret1
        mask = 1
        mask <<= 48
        mask -= 1                   // 0x0000FFFFFFFFFFFF
        mask &= fbits
        if mask ~= 0 then
            ok = 0
            out_imm = 0
            ret
        end
        sgn = fbits
        sgn >>= 63
        exp = fbits
        exp >>= 52
        exp &= 0x7ff
        frac = fbits
        frac >>= 48
        frac &= 15
        if exp <u 1020 then
            ok = 0
            out_imm = 0
            ret
        end
        if exp >u 1027 then
            ok = 0
            out_imm = 0
            ret
        end
        bbit = 0
        if exp <u 1024 then
            bbit = 1
        end
        exp &= 3                    // cd
        acc = sgn
        acc <<= 7
        bbit <<= 6
        acc |= bbit
        exp <<= 4
        acc |= exp
        acc |= frac
        ok = 1
        out_imm = acc
        ret
    end

// out_fp_imm8(arg0=imm8) — formats exact decimal representation into ST_OUT_BUF
out_fp_imm8:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, sh @ abi.arg3
        let t0 @ abi.arg4, t1 @ abi.arg5, scaled @ abi.t0, div_v @ abi.t1
        let q @ abi.ret0, rem @ abi.ret1
        let imm @ abi.s0, ipart @ abi.s1, fpart @ abi.s2, bptr @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(buf: u8[8]), align 16
            imm = a0
            imm &= 255
            t0 = imm
            t0 >>= 7
            if t0 ~= 0 then
                a0:32 = '-'
                invoke sys.out_push_byte
            end
            t0 = imm
            t0 >>= 6
            t0 &= 1                 // b
            t1 = imm
            t1 >>= 4
            t1 &= 3                 // cd
            scaled = imm
            scaled &= 15
            scaled += 16            // 16 + efgh
            // e = b ? (cd - 3) : (cd + 1); shift = 4 - e (in [0..7])
            if t0 ~= 0 then
                t1 -= 3
            else
                t1 += 1
            end
            sh = 4
            sh -= t1
            movi @div_v, 10000000
            scaled *= div_v
            if_arch aarch64
                lsr @scaled, @scaled, @sh
                udiv @q, @scaled, @div_v
                msub @rem, @q, @div_v, @scaled
            elseif_arch x86
                shr @scaled, cl
                mov rax, @scaled
                xor edx, edx
                div @div_v
            end
            ipart = q
            fpart = rem

            a0 = ipart
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            if fpart == 0 then
                a0:32 = '0'
                invoke sys.out_push_byte
            else
                addr_stack @bptr, frame.buf
                sh = 6
                div_v = 10
                repeat
                    if_arch aarch64
                        udiv @q, @fpart, @div_v
                        msub @rem, @q, @div_v, @fpart
                    elseif_arch x86
                        mov rax, @fpart
                        xor edx, edx
                        div @div_v
                    end
                    rem:32 += '0'
                    mem8[bptr + sh] = rem
                    fpart = q
                    sh -= 1
                until sh <s 0
                sh = 7
                while sh >s 1 do
                    t0 = sh
                    t0 -= 1
                    t1 = mem8[bptr + t0]
                    if t1:32 ~= '0' then
                        break
                    end
                    sh -= 1
                end
                a0 = bptr
                a1 = sh
                invoke sys.out_bytes
            end
        end
        ret
    end
