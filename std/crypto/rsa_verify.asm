// std/crypto/rsa_verify.asm — Layer 1: Dual-Arch Freestanding RFC 8017 RSA-1024..4096 Verification
// Supports RSASSA-PSS (SHA-256, SHA-384 & SHA-512, MGF1, sLen == hLen) and strict RSASSA-PKCS1-v1_5 (SHA-256, SHA-384 & SHA-512).
// Dependencies: Layer 1 only (sha256.asm, sha512.asm).
// Zero OS dependencies, zero syscalls, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import.
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

import "sha256.asm" as s256
import "sha512.asm" as s512

// ============================================================================
// Constants & Parameter Struct (C layout)
// ============================================================================
RSA_MAX_BYTES = 512             // 4096-bit RSA modulus (64 x u64 limbs)
RSA_MIN_BYTES = 128             // 1024-bit RSA modulus (16 x u64 limbs)
RSA_MAX_LIMBS = 64

struct RsaVerifyParams, layout=c
    mod_n:   u64                // +0   *const u8  big-endian modulus N (length mod_len)
    mod_len: u64                // +8   usize      byte length of N (128..512)
    exp_e:   u64                // +16  u64        odd public exponent e >= 3 (e.g. 65537, 3)
    sig:     u64                // +24  *const u8  big-endian signature S (length sig_len)
    sig_len: u64                // +32  usize      byte length of S (must equal mod_len)
    msg:     u64                // +40  *const u8  message bytes
    msg_len: u64                // +48  usize      message byte length
end
assert RsaVerifyParams.SIZE == 56
assert RsaVerifyParams.mod_n == 0
assert RsaVerifyParams.mod_len == 8
assert RsaVerifyParams.exp_e == 16
assert RsaVerifyParams.sig == 24
assert RsaVerifyParams.sig_len == 32
assert RsaVerifyParams.msg == 40
assert RsaVerifyParams.msg_len == 48

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public RFC 8017 RSA Verification API ----

// hydro: function rsa_modexp_pub(out: *u8, sig: *const u8, mod_n: *const u8, mod_len: usize, exp_e: u64): bool
contract rsa_modexp_pub
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 3072
    stack_net 0
end

// hydro: function rsa_pss_verify_sha256(p: *const RsaVerifyParams): bool
contract rsa_pss_verify_sha256
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 4096
    stack_net 0
end

// hydro: function rsa_pss_verify_sha384(p: *const RsaVerifyParams): bool
contract rsa_pss_verify_sha384
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 4352
    stack_net 0
end

// hydro: function rsa_pss_verify_sha512(p: *const RsaVerifyParams): bool
contract rsa_pss_verify_sha512
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 4352
    stack_net 0
end

// hydro: function rsa_pkcs1_verify_sha256(p: *const RsaVerifyParams): bool
contract rsa_pkcs1_verify_sha256
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 3840
    stack_net 0
end

// hydro: function rsa_pkcs1_verify_sha384(p: *const RsaVerifyParams): bool
contract rsa_pkcs1_verify_sha384
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 3840
    stack_net 0
end

// hydro: function rsa_pkcs1_verify_sha512(p: *const RsaVerifyParams): bool
contract rsa_pkcs1_verify_sha512
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 3840
    stack_net 0
end

// ---- Internal PSS / PKCS#1 Shared Verification Helpers ----

contract rsa_pss_verify_sha512_family
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 4352
    stack_net 0
end

contract rsa_pkcs1_verify_common
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 3712
    stack_net 0
end

// ---- Internal BigInt & Montgomery Arithmetic Contracts ----

contract rsa_be_lt
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract rsa_ct_memeq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract rsa_be_to_limbs
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract rsa_limbs_to_be
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract rsa_limbs_ge
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract rsa_limbs_sub
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract rsa_dbl_mod
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 112
    stack_net 0
end

contract rsa_mont_n0_inv
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract rsa_mont_mul
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 704
    stack_net 0
end

// ============================================================================
// Read-Only Constants Region
// ============================================================================
region rodata, align=16

// RFC 8017 Section 9.2 DER DigestInfo prefix for SHA-256 (19 bytes)
rsa_digest_info_sha256:
    byte 0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86
    byte 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05
    byte 0x00, 0x04, 0x20
assert $ - rsa_digest_info_sha256 == 19

// RFC 8017 Section 9.2 DER DigestInfo prefix for SHA-384 (19 bytes)
rsa_digest_info_sha384:
    byte 0x30, 0x41, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86
    byte 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x02, 0x05
    byte 0x00, 0x04, 0x30
assert $ - rsa_digest_info_sha384 == 19

// RFC 8017 Section 9.2 DER DigestInfo prefix for SHA-512 (19 bytes)
rsa_digest_info_sha512:
    byte 0x30, 0x51, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86
    byte 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x03, 0x05
    byte 0x00, 0x04, 0x40
assert $ - rsa_digest_info_sha512 == 19

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// rsa_be_lt(a: *const u8, b: *const u8, len: usize) -> u64 (1 if a < b, 0 if a >= b)
align 16
rsa_be_lt:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
        idx = 0
        while idx <u n do
            ba = mem8[pa + idx]
            bb = mem8[pb + idx]
            if ba <u bb then
                rv = 1
                ret
            end
            if ba >u bb then
                rv = 0
                ret
            end
            idx += 1
        end
        rv = 0
        ret
    end

// rsa_ct_memeq(a: *const u8, b: *const u8, len: usize) -> u64 (1 if equal, 0 otherwise)
align 16
rsa_ct_memeq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let idx @ abi.arg3, diff @ abi.arg4, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
        diff = 0
        idx = 0
        while idx <u n do
            ba = mem8[pa + idx]
            bb = mem8[pb + idx]
            ba ~= bb
            diff |= ba
            idx += 1
        end
        if diff == 0 then
            rv = 1
        else
            rv = 0
        end
        ret
    end

// rsa_be_to_limbs(dst: *u64, src: *const u8, byte_len: usize, k: usize)
align 16
rsa_be_to_limbs:
    do
        let dst @ abi.arg0, src @ abi.arg1, pos @ abi.arg2, k @ abi.arg3
        let limb @ abi.arg4, chunk @ abi.arg5, acc @ abi.t0, b @ abi.t1
        let j @ abi.s0, base @ abi.s1

        frame save abi.s0, abi.s1, align 16
            limb = 0
            while limb <u k do
                chunk = 8
                if pos <u chunk then
                    chunk = pos
                end
                pos -= chunk
                base = src
                base += pos
                acc = 0
                j = 0
                while j <u chunk do
                    acc <<= 8
                    b = mem8[base + j]
                    acc |= b
                    j += 1
                end
                mem64[dst + limb * 8] = acc
                limb += 1
            end
        end
        ret
    end

// rsa_limbs_to_be(dst: *u8, src: *const u64, byte_len: usize, k: usize)
align 16
rsa_limbs_to_be:
    do
        let dst @ abi.arg0, src @ abi.arg1, pos @ abi.arg2, k @ abi.arg3
        let limb @ abi.arg4, chunk @ abi.arg5, val @ abi.t0, j @ abi.t1
        limb = 0
        while pos >u 0 do
            val = mem64[src + limb * 8]
            chunk = 8
            if pos <u chunk then
                chunk = pos
            end
            j = 0
            while j <u chunk do
                pos -= 1
                mem8[dst + pos] = val
                val >>= 8
                j += 1
            end
            limb += 1
        end
        ret
    end

// rsa_limbs_ge(a: *const u64, b: *const u64, k: usize) -> u64 (1 if a >= b, 0 if a < b)
align 16
rsa_limbs_ge:
    do
        let pa @ abi.arg0, pb @ abi.arg1, idx @ abi.arg2
        let va @ abi.t0, vb @ abi.t1, rv @ abi.ret0
        while idx >u 0 do
            idx -= 1
            va = mem64[pa + idx * 8]
            vb = mem64[pb + idx * 8]
            if va >u vb then
                rv = 1
                ret
            end
            if va <u vb then
                rv = 0
                ret
            end
        end
        rv = 1
        ret
    end

// rsa_limbs_sub(dst: *u64, a: *const u64, b: *const u64, k: usize)
// Computes dst[0..k-1] = a[0..k-1] - b[0..k-1] (dst may alias a).
align 16
rsa_limbs_sub:
    do
        let dst @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, k @ abi.arg3
        let idx @ abi.arg4, borrow @ abi.arg5, va @ abi.t0, vb @ abi.t1
        let diff1 @ abi.s0, brw1 @ abi.s1, diff2 @ abi.s2

        frame save abi.s0, abi.s1, abi.s2, align 16
            borrow = 0
            idx = 0
            while idx <u k do
                va = mem64[pa + idx * 8]
                vb = mem64[pb + idx * 8]
                diff1 = va
                diff1 -= vb
                brw1 = 0
                if va <u vb then
                    brw1 = 1
                end
                diff2 = diff1
                diff2 -= borrow
                if diff1 <u borrow then
                    brw1 |= 1
                end
                mem64[dst + idx * 8] = diff2
                borrow = brw1
                idx += 1
            end
        end
        ret
    end

// rsa_dbl_mod(x: *u64, n: *const u64, k: usize)
// Computes x = (2 * x) mod n in-place (precondition: x < n).
align 16
rsa_dbl_mod:
    do
        let x_in @ abi.arg0, n_in @ abi.arg1, k_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0
        let x_p @ abi.s0, n_p @ abi.s1, k_v @ abi.s2, carry @ abi.s3
        let idx @ abi.arg3, val @ abi.t0, ncarry @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            x_p = x_in
            n_p = n_in
            k_v = k_in

            carry = 0
            idx = 0
            while idx <u k_v do
                val = mem64[x_p + idx * 8]
                ncarry = val
                ncarry >>= 63
                val <<= 1
                val |= carry
                mem64[x_p + idx * 8] = val
                carry = ncarry
                idx += 1
            end

            if carry ~= 0 then
                a0 = x_p
                a1 = x_p
                a2 = n_p
                a3 = k_v
                invoke rsa_limbs_sub
            else
                a0 = x_p
                a1 = n_p
                a2 = k_v
                invoke rsa_limbs_ge
                if rv ~= 0 then
                    a0 = x_p
                    a1 = x_p
                    a2 = n_p
                    a3 = k_v
                    invoke rsa_limbs_sub
                end
            end
        end
        ret
    end

// rsa_mont_n0_inv(n0: u64) -> u64 (-n0^(-1) mod 2^64)
align 16
rsa_mont_n0_inv:
    do
        let n0 @ abi.arg0, inv @ abi.arg1, cnt @ abi.arg2, tmp @ abi.t0
        let rv @ abi.ret0
        inv = 1
        cnt = 0
        while cnt <u 6 do
            tmp = n0
            tmp *= inv
            tmp = -tmp
            tmp += 2
            inv *= tmp
            cnt += 1
        end
        inv = -inv
        rv = inv
        ret
    end

// rsa_mont_mul(dst: *u64, a: *const u64, b: *const u64, n: *const u64, k: usize, n0_inv: u64)
// CIOS Montgomery multiplication: dst = a * b * R^(-1) mod n (dst may alias a or b).
align 16
rsa_mont_mul:
    do
        let dst_in @ abi.arg0, a_in @ abi.arg1, b_in @ abi.arg2
        let n_in @ abi.arg3, k_in @ abi.arg4, n0_in @ abi.arg5
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0

        let t_p @ abi.s0, i_idx @ abi.s1, k_reg @ abi.s2
        let mul_v @ abi.s3, ptr_v @ abi.s4, carry @ abi.s5

        // Inner-loop temporaries (avoid abi.arg2, abi.ret0, abi.ret1 for x86-64 rax/rdx mul)
        let j_idx @ abi.arg0, y_val @ abi.arg1, t_val @ abi.arg3, tmp @ abi.arg4
        let lo @ abi.t0, hi @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(t: u64[66], dst_p: u64, a_p: u64, b_p: u64, n_p: u64, n0_v: u64), align 16
            mem64[stack + frame.dst_p] = dst_in
            mem64[stack + frame.a_p] = a_in
            mem64[stack + frame.b_p] = b_in
            mem64[stack + frame.n_p] = n_in
            mem64[stack + frame.n0_v] = n0_in
            k_reg = k_in
            addr_stack @t_p, frame.t

            // Zero t[0..k+1]
            tmp = k_reg
            tmp += 2
            j_idx = 0
            lo = 0
            while j_idx <u tmp do
                mem64[t_p + j_idx * 8] = lo
                j_idx += 1
            end

            // Outer CIOS loop: i = 0 .. k-1
            i_idx = 0
            while i_idx <u k_reg do
                // Step A: t = t + a[i] * b
                ptr_v = mem64[stack + frame.a_p]
                mul_v = mem64[ptr_v + i_idx * 8]
                ptr_v = mem64[stack + frame.b_p]
                carry = 0
                j_idx = 0
                while j_idx <u k_reg do
                    y_val = mem64[ptr_v + j_idx * 8]
                    t_val = mem64[t_p + j_idx * 8]
                    if_arch aarch64
                        mul @lo, @mul_v, @y_val
                        umulh @hi, @mul_v, @y_val
                        adds @lo, @lo, @t_val
                        adc @hi, @hi, xzr
                        adds @lo, @lo, @carry
                        adc @hi, @hi, xzr
                    elseif_arch x86
                        mov rax, @mul_v
                        mul @y_val
                        add rax, @t_val
                        adc rdx, 0
                        add rax, @carry
                        adc rdx, 0
                        mov @lo, rax
                        mov @hi, rdx
                    end
                    mem64[t_p + j_idx * 8] = lo
                    carry = hi
                    j_idx += 1
                end

                // Propagate carry into t[k] and t[k+1]
                t_val = mem64[t_p + k_reg * 8]
                lo = t_val
                lo += carry
                hi = 0
                if lo <u t_val then
                    hi = 1
                end
                mem64[t_p + k_reg * 8] = lo
                tmp = k_reg
                tmp += 1
                mem64[t_p + tmp * 8] = hi

                // Step B: Montgomery reduction m = t[0] * n0_inv mod 2^64, t = (t + m * n) / 2^64
                mul_v = mem64[t_p]
                tmp = mem64[stack + frame.n0_v]
                mul_v *= tmp
                ptr_v = mem64[stack + frame.n_p]

                // j = 0: low limb cancels to 0, keep carry
                y_val = mem64[ptr_v]
                t_val = mem64[t_p]
                if_arch aarch64
                    mul @lo, @mul_v, @y_val
                    umulh @hi, @mul_v, @y_val
                    adds @lo, @lo, @t_val
                    adc @hi, @hi, xzr
                elseif_arch x86
                    mov rax, @mul_v
                    mul @y_val
                    add rax, @t_val
                    adc rdx, 0
                    mov @hi, rdx
                end
                carry = hi

                // j = 1 .. k-1
                j_idx = 1
                while j_idx <u k_reg do
                    y_val = mem64[ptr_v + j_idx * 8]
                    t_val = mem64[t_p + j_idx * 8]
                    if_arch aarch64
                        mul @lo, @mul_v, @y_val
                        umulh @hi, @mul_v, @y_val
                        adds @lo, @lo, @t_val
                        adc @hi, @hi, xzr
                        adds @lo, @lo, @carry
                        adc @hi, @hi, xzr
                    elseif_arch x86
                        mov rax, @mul_v
                        mul @y_val
                        add rax, @t_val
                        adc rdx, 0
                        add rax, @carry
                        adc rdx, 0
                        mov @lo, rax
                        mov @hi, rdx
                    end
                    tmp = j_idx
                    tmp -= 1
                    mem64[t_p + tmp * 8] = lo
                    carry = hi
                    j_idx += 1
                end

                // Propagate carry into t[k-1] and t[k]
                t_val = mem64[t_p + k_reg * 8]
                lo = t_val
                lo += carry
                hi = 0
                if lo <u t_val then
                    hi = 1
                end
                tmp = k_reg
                tmp -= 1
                mem64[t_p + tmp * 8] = lo

                tmp = k_reg
                tmp += 1
                t_val = mem64[t_p + tmp * 8]
                t_val += hi
                mem64[t_p + k_reg * 8] = t_val

                i_idx += 1
            end

            // Final conditional subtraction: if t[k] != 0 || t[0..k-1] >= n then dst = t - n else dst = t
            t_val = mem64[t_p + k_reg * 8]
            if t_val ~= 0 then
                a0 = mem64[stack + frame.dst_p]
                a1 = t_p
                a2 = mem64[stack + frame.n_p]
                a3 = k_reg
                invoke rsa_limbs_sub
            else
                a0 = t_p
                a1 = mem64[stack + frame.n_p]
                a2 = k_reg
                invoke rsa_limbs_ge
                if rv ~= 0 then
                    a0 = mem64[stack + frame.dst_p]
                    a1 = t_p
                    a2 = mem64[stack + frame.n_p]
                    a3 = k_reg
                    invoke rsa_limbs_sub
                else
                    ptr_v = mem64[stack + frame.dst_p]
                    j_idx = 0
                    while j_idx <u k_reg do
                        lo = mem64[t_p + j_idx * 8]
                        mem64[ptr_v + j_idx * 8] = lo
                        j_idx += 1
                    end
                end
            end
        end
        ret
    end

// ============================================================================
// Public: rsa_modexp_pub(out, sig, mod_n, mod_len, exp_e) -> bool
// ============================================================================
align 16
rsa_modexp_pub:
    do
        let out_in @ abi.arg0, sig_in @ abi.arg1, mod_in @ abi.arg2
        let mlen_in @ abi.arg3, exp_in @ abi.arg4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0
        let tmp0 @ abi.t0, tmp1 @ abi.t1

        // Validate mod_len in [128, 512]
        if mlen_in <u RSA_MIN_BYTES then
            rv = 0
            ret
        end
        if mlen_in >u RSA_MAX_BYTES then
            rv = 0
            ret
        end
        // Validate exp_e >= 3 and odd
        if exp_in <u 3 then
            rv = 0
            ret
        end
        tmp0 = exp_in
        tmp0 &= 1
        if tmp0 == 0 then
            rv = 0
            ret
        end
        // Validate minimal & odd modulus: mod_n[0] != 0 and (mod_n[mod_len-1] & 1) == 1
        tmp0 = mem8[mod_in]
        if tmp0 == 0 then
            rv = 0
            ret
        end
        tmp1 = mlen_in
        tmp1 -= 1
        tmp0 = mem8[mod_in + tmp1]
        tmp0 &= 1
        if tmp0 == 0 then
            rv = 0
            ret
        end

        let k_s @ abi.s0, n0_s @ abi.s1, e_s @ abi.s2, cnt_s @ abi.s3, ptr_s @ abi.s4, ptr2_s @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(n_limbs: u64[64], base: u64[64], acc: u64[64], r2: u64[64], out_p: u64, sig_p: u64, mod_p: u64, mlen_v: u64), align 16
            mem64[stack + frame.out_p] = out_in
            mem64[stack + frame.sig_p] = sig_in
            mem64[stack + frame.mod_p] = mod_in
            mem64[stack + frame.mlen_v] = mlen_in
            e_s = exp_in

            // Validate sig < mod_n
            a0 = sig_in
            a1 = mod_in
            a2 = mlen_in
            invoke rsa_be_lt
            if rv ~= 0 then
                // k = (mod_len + 7) >> 3
                k_s = mem64[stack + frame.mlen_v]
                k_s += 7
                k_s >>= 3

                // Convert mod_n -> n_limbs and sig -> base
                addr_stack @a0, frame.n_limbs
                a1 = mem64[stack + frame.mod_p]
                a2 = mem64[stack + frame.mlen_v]
                a3 = k_s
                invoke rsa_be_to_limbs

                addr_stack @a0, frame.base
                a1 = mem64[stack + frame.sig_p]
                a2 = mem64[stack + frame.mlen_v]
                a3 = k_s
                invoke rsa_be_to_limbs

                // Compute n0_inv = -n_limbs[0]^(-1) mod 2^64
                addr_stack @ptr_s, frame.n_limbs
                a0 = mem64[ptr_s]
                invoke rsa_mont_n0_inv
                n0_s = rv

                // Compute acc = R mod N via 64*k doublings starting from 1
                addr_stack @ptr_s, frame.acc
                tmp0 = 0
                cnt_s = 0
                while cnt_s <u k_s do
                    mem64[ptr_s + cnt_s * 8] = tmp0
                    cnt_s += 1
                end
                tmp0 = 1
                mem64[ptr_s] = tmp0

                cnt_s = k_s
                cnt_s <<= 6
                while cnt_s >u 0 do
                    addr_stack @a0, frame.acc
                    addr_stack @a1, frame.n_limbs
                    a2 = k_s
                    invoke rsa_dbl_mod
                    cnt_s -= 1
                end

                // Copy acc -> r2, then double 64*k more times to get r2 = R^2 mod N
                addr_stack @ptr_s, frame.acc
                addr_stack @ptr2_s, frame.r2
                cnt_s = 0
                while cnt_s <u k_s do
                    tmp0 = mem64[ptr_s + cnt_s * 8]
                    mem64[ptr2_s + cnt_s * 8] = tmp0
                    cnt_s += 1
                end

                cnt_s = k_s
                cnt_s <<= 6
                while cnt_s >u 0 do
                    addr_stack @a0, frame.r2
                    addr_stack @a1, frame.n_limbs
                    a2 = k_s
                    invoke rsa_dbl_mod
                    cnt_s -= 1
                end

                // Convert base into Montgomery form: base = sig * R mod N
                addr_stack @a0, frame.base
                addr_stack @a1, frame.base
                addr_stack @a2, frame.r2
                addr_stack @a3, frame.n_limbs
                a4 = k_s
                a5 = n0_s
                invoke rsa_mont_mul

                // Binary square-and-multiply (acc = R mod N = 1 in Montgomery form)
                while e_s ~= 0 do
                    tmp0 = e_s
                    tmp0 &= 1
                    if tmp0 ~= 0 then
                        addr_stack @a0, frame.acc
                        addr_stack @a1, frame.acc
                        addr_stack @a2, frame.base
                        addr_stack @a3, frame.n_limbs
                        a4 = k_s
                        a5 = n0_s
                        invoke rsa_mont_mul
                    end
                    e_s >>= 1
                    if e_s ~= 0 then
                        addr_stack @a0, frame.base
                        addr_stack @a1, frame.base
                        addr_stack @a2, frame.base
                        addr_stack @a3, frame.n_limbs
                        a4 = k_s
                        a5 = n0_s
                        invoke rsa_mont_mul
                    end
                end

                // Convert acc out of Montgomery form: acc = acc * 1 * R^(-1) mod N
                addr_stack @ptr_s, frame.r2
                tmp0 = 0
                cnt_s = 0
                while cnt_s <u k_s do
                    mem64[ptr_s + cnt_s * 8] = tmp0
                    cnt_s += 1
                end
                tmp0 = 1
                mem64[ptr_s] = tmp0

                addr_stack @a0, frame.acc
                addr_stack @a1, frame.acc
                addr_stack @a2, frame.r2
                addr_stack @a3, frame.n_limbs
                a4 = k_s
                a5 = n0_s
                invoke rsa_mont_mul

                // Serialize acc -> out (big-endian)
                a0 = mem64[stack + frame.out_p]
                addr_stack @a1, frame.acc
                a2 = mem64[stack + frame.mlen_v]
                a3 = k_s
                invoke rsa_limbs_to_be

                rv = 1
            else
                rv = 0
            end
        end
        ret
    end

// ============================================================================
// Public: rsa_pss_verify_sha256(p: *const RsaVerifyParams) -> bool
// RFC 8017 Section 8.1.2 / 9.1.2: SHA-256, MGF1-SHA256, sLen = 32
// ============================================================================
align 16
rsa_pss_verify_sha256:
    do
        let p_in @ abi.arg0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0
        let tmp0 @ abi.t0, tmp1 @ abi.t1

        let p_s @ abi.s0, em_p @ abi.s1, em_len @ abi.s2, db_len @ abi.s3, top_mask @ abi.s4, ok @ abi.s5
        let idx @ abi.arg3, ctr @ abi.arg4, off @ abi.arg5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(em: u8[512], mhash: u8[32], h_prime: u8[32], t_buf: u8[32], ctx: u8[112], zeros8: u8[8], ctr4: u8[8], mgf_ctr: u64, mgf_off: u64), align 16
            p_s = p_in
            ok = 0

            // Check sig_len == mod_len
            tmp0 = mem64[p_s + RsaVerifyParams.mod_len]
            tmp1 = mem64[p_s + RsaVerifyParams.sig_len]
            if tmp0 == tmp1 then
                // EM = sig^e mod N
                addr_stack @a0, frame.em
                a1 = mem64[p_s + RsaVerifyParams.sig]
                a2 = mem64[p_s + RsaVerifyParams.mod_n]
                a3 = tmp0
                a4 = mem64[p_s + RsaVerifyParams.exp_e]
                invoke rsa_modexp_pub

                if rv ~= 0 then
                    // Determine em_p, em_len, and top_mask from mod_n[0]
                    addr_stack @em_p, frame.em
                    em_len = mem64[p_s + RsaVerifyParams.mod_len]
                    tmp0 = mem64[p_s + RsaVerifyParams.mod_n]
                    tmp0 = mem8[tmp0]

                    ok = 1
                    if tmp0 == 1 then
                        // emBits = (mod_len - 1) * 8 -> em[0] must be 0, emLen = mod_len - 1
                        tmp1 = mem8[em_p]
                        if tmp1 ~= 0 then
                            ok = 0
                        end
                        em_p += 1
                        em_len -= 1
                        top_mask = 0
                    else
                        // Compute top_mask = unused leading bits of EM[0]
                        tmp1 = 0x80
                        top_mask = 0x80
                        while tmp1 >u 0 do
                            idx = tmp0
                            idx &= tmp1
                            if idx ~= 0 then
                                tmp1 = 0
                            else
                                tmp1 >>= 1
                                top_mask >>= 1
                                top_mask |= 0x80
                            end
                        end
                    end

                    // Step 3: emLen >= hLen + sLen + 2 = 66
                    if em_len <u 66 then
                        ok = 0
                    end

                    // Step 4: EM[emLen - 1] == 0xBC
                    if ok ~= 0 then
                        idx = em_len
                        idx -= 1
                        tmp0 = mem8[em_p + idx]
                        if tmp0 ~= 0xbc then
                            ok = 0
                        end
                    end

                    // Step 6: top unused bits of maskedDB[0] must be 0
                    if ok ~= 0 then
                        tmp0 = mem8[em_p]
                        tmp0 &= top_mask
                        if tmp0 ~= 0 then
                            ok = 0
                        end
                    end

                    if ok ~= 0 then
                        // Step 2: mHash = SHA-256(msg)
                        a0 = mem64[p_s + RsaVerifyParams.msg]
                        a1 = mem64[p_s + RsaVerifyParams.msg_len]
                        addr_stack @a2, frame.mhash
                        invoke s256.sha256_hash

                        // Step 5: dbLen = emLen - 32 - 1 = emLen - 33
                        db_len = em_len
                        db_len -= 33

                        // Step 7 & 8: DB = maskedDB ^ MGF1-SHA256(H, dbLen)
                        tmp0 = 0
                        mem64[stack + frame.mgf_ctr] = tmp0
                        mem64[stack + frame.mgf_off] = tmp0

                        while ok ~= 0 do
                            off = mem64[stack + frame.mgf_off]
                            if off >=u db_len then
                                ok = 0
                            else
                                // Encode big-endian 32-bit counter into ctr4[0..3]
                                ctr = mem64[stack + frame.mgf_ctr]
                                tmp0 = ctr
                                tmp0 >>= 24
                                mem8[stack + frame.ctr4 + 0] = tmp0
                                tmp0 = ctr
                                tmp0 >>= 16
                                mem8[stack + frame.ctr4 + 1] = tmp0
                                tmp0 = ctr
                                tmp0 >>= 8
                                mem8[stack + frame.ctr4 + 2] = tmp0
                                mem8[stack + frame.ctr4 + 3] = ctr

                                // T = SHA-256(H || ctr4)
                                addr_stack @a0, frame.ctx
                                invoke s256.sha256_init

                                addr_stack @a0, frame.ctx
                                a1 = em_p
                                a1 += db_len
                                a2 = 32
                                invoke s256.sha256_update

                                addr_stack @a0, frame.ctx
                                addr_stack @a1, frame.ctr4
                                a2 = 4
                                invoke s256.sha256_update

                                addr_stack @a0, frame.ctx
                                addr_stack @a1, frame.t_buf
                                invoke s256.sha256_final

                                // XOR min(32, db_len - off) bytes into em_p[off..]
                                off = mem64[stack + frame.mgf_off]
                                ctr = db_len
                                ctr -= off
                                if ctr >u 32 then
                                    ctr = 32
                                end
                                addr_stack @a0, frame.t_buf
                                a1 = em_p
                                a1 += off
                                idx = 0
                                while idx <u ctr do
                                    tmp0 = mem8[a1 + idx]
                                    tmp1 = mem8[a0 + idx]
                                    tmp0 ~= tmp1
                                    mem8[a1 + idx] = tmp0
                                    idx += 1
                                end

                                off += ctr
                                mem64[stack + frame.mgf_off] = off
                                ctr = mem64[stack + frame.mgf_ctr]
                                ctr += 1
                                mem64[stack + frame.mgf_ctr] = ctr
                            end
                        end

                        // Step 9: Clear top unused bits of DB[0]
                        tmp0 = top_mask
                        tmp0 = ~tmp0
                        tmp1 = mem8[em_p]
                        tmp1 &= tmp0
                        mem8[em_p] = tmp1

                        // Step 10: Verify DB[0..ps_len-1] == 0x00 and DB[ps_len] == 0x01
                        // ps_len = db_len - sLen - 1 = db_len - 33
                        ok = 1
                        ctr = db_len
                        ctr -= 33
                        idx = 0
                        while idx <u ctr do
                            tmp0 = mem8[em_p + idx]
                            if tmp0 ~= 0 then
                                ok = 0
                            end
                            idx += 1
                        end
                        tmp0 = mem8[em_p + ctr]
                        if tmp0 ~= 1 then
                            ok = 0
                        end

                        if ok ~= 0 then
                            // Step 12 & 13: H' = SHA-256(0x00*8 || mHash(32) || salt(32))
                            tmp0 = 0
                            mem64[stack + frame.zeros8] = tmp0

                            addr_stack @a0, frame.ctx
                            invoke s256.sha256_init

                            addr_stack @a0, frame.ctx
                            addr_stack @a1, frame.zeros8
                            a2 = 8
                            invoke s256.sha256_update

                            addr_stack @a0, frame.ctx
                            addr_stack @a1, frame.mhash
                            a2 = 32
                            invoke s256.sha256_update

                            addr_stack @a0, frame.ctx
                            a1 = em_p
                            a1 += db_len
                            a1 -= 32
                            a2 = 32
                            invoke s256.sha256_update

                            addr_stack @a0, frame.ctx
                            addr_stack @a1, frame.h_prime
                            invoke s256.sha256_final

                            // Step 14: Constant-time compare H' == H
                            addr_stack @a0, frame.h_prime
                            a1 = em_p
                            a1 += db_len
                            a2 = 32
                            invoke rsa_ct_memeq
                            ok = rv
                        end
                    end
                end
            end

            rv = ok
        end
        ret
    end

// ============================================================================
// Internal: rsa_pss_verify_sha512_family(p: *const RsaVerifyParams, is_384: u64) -> bool
// RFC 8017 Section 8.1.2 / 9.1.2:
//   is_384 == 1 -> SHA-384, MGF1-SHA384, hLen = sLen = 48
//   is_384 == 0 -> SHA-512, MGF1-SHA512, hLen = sLen = 64
// ============================================================================
align 16
rsa_pss_verify_sha512_family:
    do
        let p_in @ abi.arg0, is384_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0
        let tmp0 @ abi.t0, tmp1 @ abi.t1

        let p_s @ abi.s0, em_p @ abi.s1, em_len @ abi.s2, db_len @ abi.s3, top_mask @ abi.s4, ok @ abi.s5
        let idx @ abi.arg3, ctr @ abi.arg4, off @ abi.arg5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(em: u8[512], mhash: u8[64], h_prime: u8[64], t_buf: u8[64], ctx: u8[216], zeros8: u8[8], ctr4: u8[8], mgf_ctr: u64, mgf_off: u64, is_384: u64, hlen: u64), align 16
            p_s = p_in
            mem64[stack + frame.is_384] = is384_in
            if is384_in ~= 0 then
                tmp0 = 48
            else
                tmp0 = 64
            end
            mem64[stack + frame.hlen] = tmp0
            ok = 0

            // Check sig_len == mod_len
            tmp0 = mem64[p_s + RsaVerifyParams.mod_len]
            tmp1 = mem64[p_s + RsaVerifyParams.sig_len]
            if tmp0 == tmp1 then
                // EM = sig^e mod N
                addr_stack @a0, frame.em
                a1 = mem64[p_s + RsaVerifyParams.sig]
                a2 = mem64[p_s + RsaVerifyParams.mod_n]
                a3 = tmp0
                a4 = mem64[p_s + RsaVerifyParams.exp_e]
                invoke rsa_modexp_pub

                if rv ~= 0 then
                    // Determine em_p, em_len, and top_mask from mod_n[0]
                    addr_stack @em_p, frame.em
                    em_len = mem64[p_s + RsaVerifyParams.mod_len]
                    tmp0 = mem64[p_s + RsaVerifyParams.mod_n]
                    tmp0 = mem8[tmp0]

                    ok = 1
                    if tmp0 == 1 then
                        tmp1 = mem8[em_p]
                        if tmp1 ~= 0 then
                            ok = 0
                        end
                        em_p += 1
                        em_len -= 1
                        top_mask = 0
                    else
                        tmp1 = 0x80
                        top_mask = 0x80
                        while tmp1 >u 0 do
                            idx = tmp0
                            idx &= tmp1
                            if idx ~= 0 then
                                tmp1 = 0
                            else
                                tmp1 >>= 1
                                top_mask >>= 1
                                top_mask |= 0x80
                            end
                        end
                    end

                    // Step 3: emLen >= hLen + sLen + 2 = 2*hlen + 2 (98 for SHA-384, 130 for SHA-512)
                    tmp0 = mem64[stack + frame.hlen]
                    tmp0 <<= 1
                    tmp0 += 2
                    if em_len <u tmp0 then
                        ok = 0
                    end

                    // Step 4: EM[emLen - 1] == 0xBC
                    if ok ~= 0 then
                        idx = em_len
                        idx -= 1
                        tmp0 = mem8[em_p + idx]
                        if tmp0 ~= 0xbc then
                            ok = 0
                        end
                    end

                    // Step 6: top unused bits of maskedDB[0] must be 0
                    if ok ~= 0 then
                        tmp0 = mem8[em_p]
                        tmp0 &= top_mask
                        if tmp0 ~= 0 then
                            ok = 0
                        end
                    end

                    if ok ~= 0 then
                        // Step 2: mHash = Hash(msg)
                        a0 = mem64[p_s + RsaVerifyParams.msg]
                        a1 = mem64[p_s + RsaVerifyParams.msg_len]
                        addr_stack @a2, frame.mhash
                        tmp0 = mem64[stack + frame.is_384]
                        if tmp0 ~= 0 then
                            invoke s512.sha384_hash
                        else
                            invoke s512.sha512_hash
                        end

                        // Step 5: dbLen = emLen - hLen - 1
                        db_len = em_len
                        tmp0 = mem64[stack + frame.hlen]
                        db_len -= tmp0
                        db_len -= 1

                        // Step 7 & 8: DB = maskedDB ^ MGF1-Hash(H, dbLen)
                        tmp0 = 0
                        mem64[stack + frame.mgf_ctr] = tmp0
                        mem64[stack + frame.mgf_off] = tmp0

                        while ok ~= 0 do
                            off = mem64[stack + frame.mgf_off]
                            if off >=u db_len then
                                ok = 0
                            else
                                // Encode big-endian 32-bit counter into ctr4[0..3]
                                ctr = mem64[stack + frame.mgf_ctr]
                                tmp0 = ctr
                                tmp0 >>= 24
                                mem8[stack + frame.ctr4 + 0] = tmp0
                                tmp0 = ctr
                                tmp0 >>= 16
                                mem8[stack + frame.ctr4 + 1] = tmp0
                                tmp0 = ctr
                                tmp0 >>= 8
                                mem8[stack + frame.ctr4 + 2] = tmp0
                                mem8[stack + frame.ctr4 + 3] = ctr

                                // T = Hash(H || ctr4)
                                addr_stack @a0, frame.ctx
                                tmp0 = mem64[stack + frame.is_384]
                                if tmp0 ~= 0 then
                                    invoke s512.sha384_init
                                else
                                    invoke s512.sha512_init
                                end

                                addr_stack @a0, frame.ctx
                                a1 = em_p
                                a1 += db_len
                                a2 = mem64[stack + frame.hlen]
                                invoke s512.sha512_update

                                addr_stack @a0, frame.ctx
                                addr_stack @a1, frame.ctr4
                                a2 = 4
                                invoke s512.sha512_update

                                addr_stack @a0, frame.ctx
                                addr_stack @a1, frame.t_buf
                                tmp0 = mem64[stack + frame.is_384]
                                if tmp0 ~= 0 then
                                    invoke s512.sha384_final
                                else
                                    invoke s512.sha512_final
                                end

                                // XOR min(hLen, db_len - off) bytes into em_p[off..]
                                off = mem64[stack + frame.mgf_off]
                                ctr = db_len
                                ctr -= off
                                tmp0 = mem64[stack + frame.hlen]
                                if ctr >u tmp0 then
                                    ctr = tmp0
                                end
                                addr_stack @a0, frame.t_buf
                                a1 = em_p
                                a1 += off
                                idx = 0
                                while idx <u ctr do
                                    tmp0 = mem8[a1 + idx]
                                    tmp1 = mem8[a0 + idx]
                                    tmp0 ~= tmp1
                                    mem8[a1 + idx] = tmp0
                                    idx += 1
                                end

                                off += ctr
                                mem64[stack + frame.mgf_off] = off
                                ctr = mem64[stack + frame.mgf_ctr]
                                ctr += 1
                                mem64[stack + frame.mgf_ctr] = ctr
                            end
                        end

                        // Step 9: Clear top unused bits of DB[0]
                        tmp0 = top_mask
                        tmp0 = ~tmp0
                        tmp1 = mem8[em_p]
                        tmp1 &= tmp0
                        mem8[em_p] = tmp1

                        // Step 10: Verify DB[0..ps_len-1] == 0x00 and DB[ps_len] == 0x01
                        // ps_len = db_len - sLen - 1 = db_len - hLen - 1
                        ok = 1
                        ctr = db_len
                        tmp0 = mem64[stack + frame.hlen]
                        ctr -= tmp0
                        ctr -= 1
                        idx = 0
                        while idx <u ctr do
                            tmp0 = mem8[em_p + idx]
                            if tmp0 ~= 0 then
                                ok = 0
                            end
                            idx += 1
                        end
                        tmp0 = mem8[em_p + ctr]
                        if tmp0 ~= 1 then
                            ok = 0
                        end

                        if ok ~= 0 then
                            // Step 12 & 13: H' = Hash(0x00*8 || mHash(hLen) || salt(hLen))
                            tmp0 = 0
                            mem64[stack + frame.zeros8] = tmp0

                            addr_stack @a0, frame.ctx
                            tmp0 = mem64[stack + frame.is_384]
                            if tmp0 ~= 0 then
                                invoke s512.sha384_init
                            else
                                invoke s512.sha512_init
                            end

                            addr_stack @a0, frame.ctx
                            addr_stack @a1, frame.zeros8
                            a2 = 8
                            invoke s512.sha512_update

                            addr_stack @a0, frame.ctx
                            addr_stack @a1, frame.mhash
                            a2 = mem64[stack + frame.hlen]
                            invoke s512.sha512_update

                            addr_stack @a0, frame.ctx
                            a1 = em_p
                            a1 += db_len
                            tmp0 = mem64[stack + frame.hlen]
                            a1 -= tmp0
                            a2 = tmp0
                            invoke s512.sha512_update

                            addr_stack @a0, frame.ctx
                            addr_stack @a1, frame.h_prime
                            tmp0 = mem64[stack + frame.is_384]
                            if tmp0 ~= 0 then
                                invoke s512.sha384_final
                            else
                                invoke s512.sha512_final
                            end

                            // Step 14: Constant-time compare H' == H
                            addr_stack @a0, frame.h_prime
                            a1 = em_p
                            a1 += db_len
                            a2 = mem64[stack + frame.hlen]
                            invoke rsa_ct_memeq
                            ok = rv
                        end
                    end
                end
            end

            rv = ok
        end
        ret
    end

// ============================================================================
// Public: rsa_pss_verify_sha384(p: *const RsaVerifyParams) -> bool
// RFC 8017 Section 8.1.2 / 9.1.2: SHA-384, MGF1-SHA384, sLen = 48
// ============================================================================
align 16
rsa_pss_verify_sha384:
    do
        let a1 @ abi.arg1
        a1 = 1
        tail_invoke rsa_pss_verify_sha512_family
    end

// ============================================================================
// Public: rsa_pss_verify_sha512(p: *const RsaVerifyParams) -> bool
// RFC 8017 Section 8.1.2 / 9.1.2: SHA-512, MGF1-SHA512, sLen = 64
// ============================================================================
align 16
rsa_pss_verify_sha512:
    do
        let a1 @ abi.arg1
        a1 = 0
        tail_invoke rsa_pss_verify_sha512_family
    end

// ============================================================================
// Internal: rsa_pkcs1_verify_common(p, di_prefix, mhash, hash_len) -> bool
// RFC 8017 Section 8.2.2: Strict EMSA-PKCS1-v1_5 with 19-byte DER DigestInfo
// Exact-length check of all mod_len bytes (immune to Bleichenbacher e=3 forgery).
// ============================================================================
align 16
rsa_pkcs1_verify_common:
    do
        let p_in @ abi.arg0, di_in @ abi.arg1, mh_in @ abi.arg2, hlen_in @ abi.arg3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0
        let tmp0 @ abi.t0, tmp1 @ abi.t1

        let p_s @ abi.s0, em_p @ abi.s1, mlen @ abi.s2, ps_end @ abi.s3, diff @ abi.s4, ok @ abi.s5
        let idx @ abi.arg3, ref_p @ abi.arg4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(em: u8[512], di_p: u64, mh_p: u64, hlen_v: u64), align 16
            p_s = p_in
            mem64[stack + frame.di_p] = di_in
            mem64[stack + frame.mh_p] = mh_in
            mem64[stack + frame.hlen_v] = hlen_in
            ok = 0

            // Check sig_len == mod_len
            mlen = mem64[p_s + RsaVerifyParams.mod_len]
            tmp1 = mem64[p_s + RsaVerifyParams.sig_len]
            if mlen == tmp1 then
                // EM = sig^e mod N
                addr_stack @a0, frame.em
                a1 = mem64[p_s + RsaVerifyParams.sig]
                a2 = mem64[p_s + RsaVerifyParams.mod_n]
                a3 = mlen
                a4 = mem64[p_s + RsaVerifyParams.exp_e]
                invoke rsa_modexp_pub

                if rv ~= 0 then
                    // Strict constant-time verification of:
                    // 0x00 || 0x01 || 0xFF * (mlen - 22 - hlen) || 0x00 || DigestInfo(19B) || mhash(hlen)
                    // Note: mlen >= 128 and hlen <= 64 guarantees ps_len >= 42 >= 8.
                    addr_stack @em_p, frame.em
                    diff = mem8[em_p + 0]

                    tmp0 = mem8[em_p + 1]
                    tmp0 ~= 0x01
                    diff |= tmp0

                    ps_end = mlen
                    ps_end -= 20
                    tmp0 = mem64[stack + frame.hlen_v]
                    ps_end -= tmp0
                    idx = 2
                    while idx <u ps_end do
                        tmp0 = mem8[em_p + idx]
                        tmp0 ~= 0xff
                        diff |= tmp0
                        idx += 1
                    end

                    // Separator byte 0x00 at em[ps_end]
                    tmp0 = mem8[em_p + ps_end]
                    diff |= tmp0

                    // DigestInfo (19 bytes) at em[ps_end + 1 .. ps_end + 19]
                    ref_p = mem64[stack + frame.di_p]
                    a0 = em_p
                    a0 += ps_end
                    a0 += 1
                    idx = 0
                    while idx <u 19 do
                        tmp0 = mem8[a0 + idx]
                        tmp1 = mem8[ref_p + idx]
                        tmp0 ~= tmp1
                        diff |= tmp0
                        idx += 1
                    end

                    // mhash (hlen bytes) at em[ps_end + 20 .. mlen - 1]
                    ref_p = mem64[stack + frame.mh_p]
                    a0 += 19
                    a1 = mem64[stack + frame.hlen_v]
                    idx = 0
                    while idx <u a1 do
                        tmp0 = mem8[a0 + idx]
                        tmp1 = mem8[ref_p + idx]
                        tmp0 ~= tmp1
                        diff |= tmp0
                        idx += 1
                    end

                    if diff == 0 then
                        ok = 1
                    end
                end
            end

            rv = ok
        end
        ret
    end

// ============================================================================
// Public: rsa_pkcs1_verify_sha256(p: *const RsaVerifyParams) -> bool
// RFC 8017 Section 8.2.2: Strict EMSA-PKCS1-v1_5 with SHA-256 DigestInfo (19B)
// ============================================================================
align 16
rsa_pkcs1_verify_sha256:
    do
        let p_in @ abi.arg0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let p_s @ abi.s0

        frame save abi.lr, abi.s0, locals(mhash: u8[32]), align 16
            p_s = p_in

            a0 = mem64[p_s + RsaVerifyParams.msg]
            a1 = mem64[p_s + RsaVerifyParams.msg_len]
            addr_stack @a2, frame.mhash
            invoke s256.sha256_hash

            a0 = p_s
            if_arch aarch64
                addr @a1, rsa_digest_info_sha256
            elseif_arch x86
                lea @a1, [rel rsa_digest_info_sha256]
            end
            addr_stack @a2, frame.mhash
            a3 = 32
            invoke rsa_pkcs1_verify_common
        end
        ret
    end

// ============================================================================
// Public: rsa_pkcs1_verify_sha384(p: *const RsaVerifyParams) -> bool
// RFC 8017 Section 8.2.2: Strict EMSA-PKCS1-v1_5 with SHA-384 DigestInfo (19B)
// ============================================================================
align 16
rsa_pkcs1_verify_sha384:
    do
        let p_in @ abi.arg0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let p_s @ abi.s0

        frame save abi.lr, abi.s0, locals(mhash: u8[48]), align 16
            p_s = p_in

            a0 = mem64[p_s + RsaVerifyParams.msg]
            a1 = mem64[p_s + RsaVerifyParams.msg_len]
            addr_stack @a2, frame.mhash
            invoke s512.sha384_hash

            a0 = p_s
            if_arch aarch64
                addr @a1, rsa_digest_info_sha384
            elseif_arch x86
                lea @a1, [rel rsa_digest_info_sha384]
            end
            addr_stack @a2, frame.mhash
            a3 = 48
            invoke rsa_pkcs1_verify_common
        end
        ret
    end

// ============================================================================
// Public: rsa_pkcs1_verify_sha512(p: *const RsaVerifyParams) -> bool
// RFC 8017 Section 8.2.2: Strict EMSA-PKCS1-v1_5 with SHA-512 DigestInfo (19B)
// ============================================================================
align 16
rsa_pkcs1_verify_sha512:
    do
        let p_in @ abi.arg0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let p_s @ abi.s0

        frame save abi.lr, abi.s0, locals(mhash: u8[64]), align 16
            p_s = p_in

            a0 = mem64[p_s + RsaVerifyParams.msg]
            a1 = mem64[p_s + RsaVerifyParams.msg_len]
            addr_stack @a2, frame.mhash
            invoke s512.sha512_hash

            a0 = p_s
            if_arch aarch64
                addr @a1, rsa_digest_info_sha512
            elseif_arch x86
                lea @a1, [rel rsa_digest_info_sha512]
            end
            addr_stack @a2, frame.mhash
            a3 = 64
            invoke rsa_pkcs1_verify_common
        end
        ret
    end

end
