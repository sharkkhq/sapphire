// std/crypto/fe25519.asm — Layer 1: Dual-Arch Constant-Time GF(2^255 - 19) Field Arithmetic
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Constant-time (zero secret-dependent branches or memory accesses).
// Representation: 5x51-bit unsigned limbs in Fe25519.v[0..4] (SIZE == 40).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

// ---- Constants ----
FE25519_SIZE   = 40
FE25519_MASK51 = 0x0007ffffffffffff     // (1 << 51) - 1
FE25519_BIAS0  = 0x001fffffffffffb4     // 4 * (2^51 - 19)
FE25519_BIAS1  = 0x001ffffffffffffc     // 4 * (2^51 - 1)
FE25519_A24    = 121665                 // (486662 - 2) / 4

// ---- Field Element (40 bytes, C layout: 5x51-bit limbs) ----
struct Fe25519, layout=c
    v: u64[5]
end
assert Fe25519.SIZE == 40
assert Fe25519.v == 0

// ============================================================================
// Contracts
// ============================================================================

// hydro: function fe_zero(out: *Fe25519)
contract fe_zero
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0
    stack_max 0
    stack_net 0
end

// hydro: function fe_one(out: *Fe25519)
contract fe_one
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0
    stack_max 0
    stack_net 0
end

// hydro: function fe_copy(out: *Fe25519, a: *const Fe25519)
contract fe_copy
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0
    stack_max 0
    stack_net 0
end

// hydro: function fe_frombytes(out: *Fe25519, in32: *const u8)
contract fe_frombytes
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// hydro: function fe_tobytes(out32: *u8, a: *const Fe25519)
contract fe_tobytes
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function fe_add(out: *Fe25519, a: *const Fe25519, b: *const Fe25519)
contract fe_add
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function fe_sub(out: *Fe25519, a: *const Fe25519, b: *const Fe25519)
contract fe_sub
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function fe_neg(out: *Fe25519, a: *const Fe25519)
contract fe_neg
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function fe_mul(out: *Fe25519, a: *const Fe25519, b: *const Fe25519)
contract fe_mul
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// hydro: function fe_sq(out: *Fe25519, a: *const Fe25519)
contract fe_sq
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// hydro: function fe_mul_a24(out: *Fe25519, a: *const Fe25519)
contract fe_mul_a24
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// hydro: function fe_cswap(a: *Fe25519, b: *Fe25519, swap: u64)
contract fe_cswap
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function fe_cmov(dst: *Fe25519, src: *const Fe25519, cond: u64)
contract fe_cmov
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract fe_sq_n
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

contract fe_pow250m1
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 480
    stack_net 0
end

// hydro: function fe_invert(out: *Fe25519, z: *const Fe25519)
contract fe_invert
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

// hydro: function fe_pow22523(out: *Fe25519, z: *const Fe25519)
contract fe_pow22523
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

// hydro: function fe_iszero(a: *const Fe25519): bool
contract fe_iszero
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// hydro: function fe_isnegative(a: *const Fe25519): bool
contract fe_isnegative
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- fe_zero(out: *Fe25519) ----
align 4
fe_zero:
    do
        let out @ abi.arg0, z @ abi.t0
        z = 0
        mem64[out + 0] = z
        mem64[out + 8] = z
        mem64[out + 16] = z
        mem64[out + 24] = z
        mem64[out + 32] = z
        ret
    end

// ---- fe_one(out: *Fe25519) ----
align 4
fe_one:
    do
        let out @ abi.arg0, v @ abi.t0
        v = 1
        mem64[out + 0] = v
        v = 0
        mem64[out + 8] = v
        mem64[out + 16] = v
        mem64[out + 24] = v
        mem64[out + 32] = v
        ret
    end

// ---- fe_copy(out: *Fe25519, a: *const Fe25519) ----
align 4
fe_copy:
    do
        let out @ abi.arg0, a @ abi.arg1, v @ abi.t0
        v = mem64[a + 0]
        mem64[out + 0] = v
        v = mem64[a + 8]
        mem64[out + 8] = v
        v = mem64[a + 16]
        mem64[out + 16] = v
        v = mem64[a + 24]
        mem64[out + 24] = v
        v = mem64[a + 32]
        mem64[out + 32] = v
        ret
    end

// ---- fe_frombytes(out: *Fe25519, in32: *const u8) ----
// Loads 32 little-endian bytes into 5x51-bit limbs and clears bit 255 (RFC 7748 / RFC 8032).
align 4
fe_frombytes:
    do
        let out @ abi.arg0, in32 @ abi.arg1
        let dw0 @ abi.arg2, dw1 @ abi.arg3, dw2 @ abi.arg4, dw3 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let mask @ abi.s0
        frame save abi.s0, align 16
            movi @mask, FE25519_MASK51
            dw0 = mem64[in32 + 0]
            dw1 = mem64[in32 + 8]
            dw2 = mem64[in32 + 16]
            dw3 = mem64[in32 + 24]

            // v0 = dw0 & MASK51
            t0 = dw0
            t0 &= mask
            mem64[out + 0] = t0

            // v1 = ((dw0 >> 51) | (dw1 << 13)) & MASK51
            t0 = dw0
            t0 >>= 51
            t1 = dw1
            t1 <<= 13
            t0 |= t1
            t0 &= mask
            mem64[out + 8] = t0

            // v2 = ((dw1 >> 38) | (dw2 << 26)) & MASK51
            t0 = dw1
            t0 >>= 38
            t1 = dw2
            t1 <<= 26
            t0 |= t1
            t0 &= mask
            mem64[out + 16] = t0

            // v3 = ((dw2 >> 25) | (dw3 << 39)) & MASK51
            t0 = dw2
            t0 >>= 25
            t1 = dw3
            t1 <<= 39
            t0 |= t1
            t0 &= mask
            mem64[out + 24] = t0

            // v4 = (dw3 >> 12) & MASK51 (clears bit 255)
            t0 = dw3
            t0 >>= 12
            t0 &= mask
            mem64[out + 32] = t0
        end
        ret
    end

// ---- fe_tobytes(out32: *u8, a: *const Fe25519) ----
// Canonical constant-time reduction mod (2^255 - 19) into [0, p-1] and little-endian pack.
align 4
fe_tobytes:
    do
        let out32 @ abi.arg0, a @ abi.arg1
        let c @ abi.arg2, q @ abi.arg3, t2 @ abi.arg4, c19 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let fh0 @ abi.s0, fh1 @ abi.s1, fh2 @ abi.s2, fh3 @ abi.s3, fh4 @ abi.s4, mask @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            movi @mask, FE25519_MASK51
            c19 = 19

            fh0 = mem64[a + 0]
            fh1 = mem64[a + 8]
            fh2 = mem64[a + 16]
            fh3 = mem64[a + 24]
            fh4 = mem64[a + 32]

            // Carry pass 1
            c = fh0
            c >>= 51
            fh0 &= mask
            fh1 += c

            c = fh1
            c >>= 51
            fh1 &= mask
            fh2 += c

            c = fh2
            c >>= 51
            fh2 &= mask
            fh3 += c

            c = fh3
            c >>= 51
            fh3 &= mask
            fh4 += c

            c = fh4
            c >>= 51
            fh4 &= mask
            c *= c19
            fh0 += c

            // Carry pass 2 -> guarantees 0 <= fh_i < 2^51 for all i
            c = fh0
            c >>= 51
            fh0 &= mask
            fh1 += c

            c = fh1
            c >>= 51
            fh1 &= mask
            fh2 += c

            c = fh2
            c >>= 51
            fh2 &= mask
            fh3 += c

            c = fh3
            c >>= 51
            fh3 &= mask
            fh4 += c

            c = fh4
            c >>= 51
            fh4 &= mask
            c *= c19
            fh0 += c

            // Constant-time canonical check: q = (h + 19) >> 255 in {0, 1}
            q = fh0
            q += 19
            q >>= 51
            q += fh1
            q >>= 51
            q += fh2
            q >>= 51
            q += fh3
            q >>= 51
            q += fh4
            q >>= 51

            // Conditional subtract p = 2^255 - 19: add 19*q and mask fh4 to 51 bits
            q *= c19
            fh0 += q

            c = fh0
            c >>= 51
            fh0 &= mask
            fh1 += c

            c = fh1
            c >>= 51
            fh1 &= mask
            fh2 += c

            c = fh2
            c >>= 51
            fh2 &= mask
            fh3 += c

            c = fh3
            c >>= 51
            fh3 &= mask
            fh4 += c

            fh4 &= mask

            // Pack 5x51-bit limbs into 4 little-endian u64 words
            // w0 = fh0 | (fh1 << 51)
            t0 = fh1
            t0 <<= 51
            t0 |= fh0
            mem64[out32 + 0] = t0

            // w1 = (fh1 >> 13) | (fh2 << 38)
            t0 = fh1
            t0 >>= 13
            t1 = fh2
            t1 <<= 38
            t0 |= t1
            mem64[out32 + 8] = t0

            // w2 = (fh2 >> 26) | (fh3 << 25)
            t0 = fh2
            t0 >>= 26
            t1 = fh3
            t1 <<= 25
            t0 |= t1
            mem64[out32 + 16] = t0

            // w3 = (fh3 >> 39) | (fh4 << 12)
            t0 = fh3
            t0 >>= 39
            t1 = fh4
            t1 <<= 12
            t0 |= t1
            mem64[out32 + 24] = t0
        end
        ret
    end

// ---- fe_add(out: *Fe25519, a: *const Fe25519, b: *const Fe25519) ----
// In-place safe; performs one carry pass so output limbs stay < 2^51 + 76.
align 4
fe_add:
    do
        let out @ abi.arg0, a @ abi.arg1, b @ abi.arg2
        let c @ abi.arg3, c19 @ abi.arg4
        let t0 @ abi.t0
        let fh0 @ abi.s0, fh1 @ abi.s1, fh2 @ abi.s2, fh3 @ abi.s3, fh4 @ abi.s4, mask @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            movi @mask, FE25519_MASK51
            c19 = 19

            fh0 = mem64[a + 0]
            t0 = mem64[b + 0]
            fh0 += t0

            fh1 = mem64[a + 8]
            t0 = mem64[b + 8]
            fh1 += t0

            fh2 = mem64[a + 16]
            t0 = mem64[b + 16]
            fh2 += t0

            fh3 = mem64[a + 24]
            t0 = mem64[b + 24]
            fh3 += t0

            fh4 = mem64[a + 32]
            t0 = mem64[b + 32]
            fh4 += t0

            // Single carry pass
            c = fh0
            c >>= 51
            fh0 &= mask
            fh1 += c

            c = fh1
            c >>= 51
            fh1 &= mask
            fh2 += c

            c = fh2
            c >>= 51
            fh2 &= mask
            fh3 += c

            c = fh3
            c >>= 51
            fh3 &= mask
            fh4 += c

            c = fh4
            c >>= 51
            fh4 &= mask
            c *= c19
            fh0 += c

            mem64[out + 0] = fh0
            mem64[out + 8] = fh1
            mem64[out + 16] = fh2
            mem64[out + 24] = fh3
            mem64[out + 32] = fh4
        end
        ret
    end

// ---- fe_sub(out: *Fe25519, a: *const Fe25519, b: *const Fe25519) ----
// In-place safe; adds 4*p bias so limbs never underflow, then carries back to < 2^51 + 76.
align 4
fe_sub:
    do
        let out @ abi.arg0, a @ abi.arg1, b @ abi.arg2
        let c @ abi.arg3, c19 @ abi.arg4, bias1 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let fh0 @ abi.s0, fh1 @ abi.s1, fh2 @ abi.s2, fh3 @ abi.s3, fh4 @ abi.s4, mask @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            movi @mask, FE25519_MASK51
            movi @bias1, FE25519_BIAS1
            c19 = 19

            movi @t1, FE25519_BIAS0
            fh0 = mem64[a + 0]
            fh0 += t1
            t0 = mem64[b + 0]
            fh0 -= t0

            fh1 = mem64[a + 8]
            fh1 += bias1
            t0 = mem64[b + 8]
            fh1 -= t0

            fh2 = mem64[a + 16]
            fh2 += bias1
            t0 = mem64[b + 16]
            fh2 -= t0

            fh3 = mem64[a + 24]
            fh3 += bias1
            t0 = mem64[b + 24]
            fh3 -= t0

            fh4 = mem64[a + 32]
            fh4 += bias1
            t0 = mem64[b + 32]
            fh4 -= t0

            // Single carry pass
            c = fh0
            c >>= 51
            fh0 &= mask
            fh1 += c

            c = fh1
            c >>= 51
            fh1 &= mask
            fh2 += c

            c = fh2
            c >>= 51
            fh2 &= mask
            fh3 += c

            c = fh3
            c >>= 51
            fh3 &= mask
            fh4 += c

            c = fh4
            c >>= 51
            fh4 &= mask
            c *= c19
            fh0 += c

            mem64[out + 0] = fh0
            mem64[out + 8] = fh1
            mem64[out + 16] = fh2
            mem64[out + 24] = fh3
            mem64[out + 32] = fh4
        end
        ret
    end

// ---- fe_neg(out: *Fe25519, a: *const Fe25519) ----
// In-place safe; computes (4*p - a) mod p with carry reduction.
align 4
fe_neg:
    do
        let out @ abi.arg0, a @ abi.arg1
        let c @ abi.arg2, c19 @ abi.arg3, bias1 @ abi.arg4
        let t0 @ abi.t0
        let fh0 @ abi.s0, fh1 @ abi.s1, fh2 @ abi.s2, fh3 @ abi.s3, fh4 @ abi.s4, mask @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            movi @mask, FE25519_MASK51
            movi @bias1, FE25519_BIAS1
            c19 = 19

            movi @fh0, FE25519_BIAS0
            t0 = mem64[a + 0]
            fh0 -= t0

            fh1 = bias1
            t0 = mem64[a + 8]
            fh1 -= t0

            fh2 = bias1
            t0 = mem64[a + 16]
            fh2 -= t0

            fh3 = bias1
            t0 = mem64[a + 24]
            fh3 -= t0

            fh4 = bias1
            t0 = mem64[a + 32]
            fh4 -= t0

            // Single carry pass
            c = fh0
            c >>= 51
            fh0 &= mask
            fh1 += c

            c = fh1
            c >>= 51
            fh1 &= mask
            fh2 += c

            c = fh2
            c >>= 51
            fh2 &= mask
            fh3 += c

            c = fh3
            c >>= 51
            fh3 &= mask
            fh4 += c

            c = fh4
            c >>= 51
            fh4 &= mask
            c *= c19
            fh0 += c

            mem64[out + 0] = fh0
            mem64[out + 8] = fh1
            mem64[out + 16] = fh2
            mem64[out + 24] = fh3
            mem64[out + 32] = fh4
        end
        ret
    end

// ---- fe_mul(out: *Fe25519, a: *const Fe25519, b: *const Fe25519) ----
// Constant-time schoolbook 5x51-bit multiplication mod (2^255 - 19).
// In-place safe: out may alias a and/or b.
align 4
fe_mul:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let p_lo @ abi.arg3, p_hi @ abi.arg4, carry @ abi.arg5
        let x @ abi.t0, y @ abi.t1
        let acc_lo @ abi.s0, acc_hi @ abi.s1, a_ptr @ abi.s2
        let w_cur @ abi.s3, i_off @ abi.s4, k_off @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(a_loc: u64[5], w_loc: u64[9], r_loc: u64[5], out_s: u64), align 16
            mem64[stack + frame.out_s] = a0

            // Copy a[0..4] to a_loc[0..4]
            x = mem64[a1 + 0]
            mem64[stack + frame.a_loc + 0] = x
            x = mem64[a1 + 8]
            mem64[stack + frame.a_loc + 8] = x
            x = mem64[a1 + 16]
            mem64[stack + frame.a_loc + 16] = x
            x = mem64[a1 + 24]
            mem64[stack + frame.a_loc + 24] = x
            x = mem64[a1 + 32]
            mem64[stack + frame.a_loc + 32] = x

            // Build w_loc[0..8] = [19*b1, 19*b2, 19*b3, 19*b4, b0, b1, b2, b3, b4]
            y = 19
            x = mem64[a2 + 0]
            mem64[stack + frame.w_loc + 32] = x

            x = mem64[a2 + 8]
            mem64[stack + frame.w_loc + 40] = x
            x *= y
            mem64[stack + frame.w_loc + 0] = x

            x = mem64[a2 + 16]
            mem64[stack + frame.w_loc + 48] = x
            x *= y
            mem64[stack + frame.w_loc + 8] = x

            x = mem64[a2 + 24]
            mem64[stack + frame.w_loc + 56] = x
            x *= y
            mem64[stack + frame.w_loc + 16] = x

            x = mem64[a2 + 32]
            mem64[stack + frame.w_loc + 64] = x
            x *= y
            mem64[stack + frame.w_loc + 24] = x

            // 5x5 schoolbook dot products with on-the-fly 128-bit carry propagation
            addr_stack @a_ptr, frame.a_loc
            carry = 0
            k_off = 0
            while k_off <u 40 do
                acc_lo = carry
                acc_hi = 0
                addr_stack @w_cur, frame.w_loc + 32
                w_cur += k_off
                i_off = 0
                while i_off <u 40 do
                    x = mem64[a_ptr + i_off]
                    y = mem64[w_cur]
                    if_arch aarch64
                        mul @p_lo, @x, @y
                        umulh @p_hi, @x, @y
                        adds @acc_lo, @acc_lo, @p_lo
                        adc @acc_hi, @acc_hi, @p_hi
                    elseif_arch x86
                        mov rax, @x
                        mul @y
                        add @acc_lo, rax
                        adc @acc_hi, rdx
                    end
                    w_cur -= 8
                    i_off += 8
                end

                movi @p_lo, FE25519_MASK51
                p_lo &= acc_lo
                addr_stack @p_hi, frame.r_loc
                mem64[p_hi + k_off] = p_lo

                acc_lo >>= 51
                acc_hi <<= 13
                carry = acc_lo
                carry |= acc_hi

                k_off += 8
            end

            // Wrap top carry * 19 into r[0] -> r[1], then write out[0..4]
            x = 19
            carry *= x
            acc_lo = mem64[stack + frame.r_loc + 0]
            acc_lo += carry
            x = acc_lo
            x >>= 51
            movi @y, FE25519_MASK51
            acc_lo &= y

            acc_hi = mem64[stack + frame.r_loc + 8]
            acc_hi += x
            a_ptr = mem64[stack + frame.r_loc + 16]
            w_cur = mem64[stack + frame.r_loc + 24]
            i_off = mem64[stack + frame.r_loc + 32]

            x = mem64[stack + frame.out_s]
            mem64[x + 0] = acc_lo
            mem64[x + 8] = acc_hi
            mem64[x + 16] = a_ptr
            mem64[x + 24] = w_cur
            mem64[x + 32] = i_off
        end
        ret
    end

// ---- fe_sq(out: *Fe25519, a: *const Fe25519) ----
// In-place safe: tail-calls fe_mul(out, a, a).
align 4
fe_sq:
    do
        let out @ abi.arg0, a @ abi.arg1, b @ abi.arg2
        b = a
        tail_invoke fe_mul
    end

// ---- fe_mul_a24(out: *Fe25519, a: *const Fe25519) ----
// Multiplies a by a24 = 121665 mod (2^255 - 19). In-place safe.
align 4
fe_mul_a24:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let p_lo @ abi.arg3, p_hi @ abi.arg4, carry @ abi.arg5
        let x @ abi.t0, y @ abi.t1
        let out_s @ abi.s0, a_s @ abi.s1, k_off @ abi.s2, c_a24 @ abi.s3, mask @ abi.s4
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r_loc: u64[5]), align 16
            out_s = a0
            a_s = a1
            movi @c_a24, FE25519_A24
            movi @mask, FE25519_MASK51

            carry = 0
            k_off = 0
            while k_off <u 40 do
                x = mem64[a_s + k_off]
                y = c_a24
                if_arch aarch64
                    mul @p_lo, @x, @y
                    umulh @p_hi, @x, @y
                    adds @p_lo, @p_lo, @carry
                    adc @p_hi, @p_hi, xzr
                elseif_arch x86
                    mov rax, @x
                    mul @y
                    add rax, @carry
                    adc rdx, 0
                    mov @p_lo, rax
                    mov @p_hi, rdx
                end

                x = p_lo
                x &= mask
                addr_stack @y, frame.r_loc
                mem64[y + k_off] = x

                p_lo >>= 51
                p_hi <<= 13
                carry = p_lo
                carry |= p_hi

                k_off += 8
            end

            // Wrap top carry * 19 into r[0] -> r[1] and store to out
            x = 19
            carry *= x
            p_lo = mem64[stack + frame.r_loc + 0]
            p_lo += carry
            x = p_lo
            x >>= 51
            p_lo &= mask

            p_hi = mem64[stack + frame.r_loc + 8]
            p_hi += x
            mem64[out_s + 0] = p_lo
            mem64[out_s + 8] = p_hi
            x = mem64[stack + frame.r_loc + 16]
            mem64[out_s + 16] = x
            x = mem64[stack + frame.r_loc + 24]
            mem64[out_s + 24] = x
            x = mem64[stack + frame.r_loc + 32]
            mem64[out_s + 32] = x
        end
        ret
    end

// ---- fe_cswap(a: *Fe25519, b: *Fe25519, swap: u64) ----
// Constant-time conditional swap when (swap & 1) == 1.
align 4
fe_cswap:
    do
        let pa @ abi.arg0, pb @ abi.arg1, mask @ abi.arg2
        let off @ abi.arg3, va @ abi.t0, vb @ abi.t1, diff @ abi.arg4
        mask &= 1
        mask = -mask
        off = 0
        while off <u 40 do
            va = mem64[pa + off]
            vb = mem64[pb + off]
            diff = va
            diff ~= vb
            diff &= mask
            va ~= diff
            vb ~= diff
            mem64[pa + off] = va
            mem64[pb + off] = vb
            off += 8
        end
        ret
    end

// ---- fe_cmov(dst: *Fe25519, src: *const Fe25519, cond: u64) ----
// Constant-time conditional move when (cond & 1) == 1.
align 4
fe_cmov:
    do
        let dst @ abi.arg0, src @ abi.arg1, mask @ abi.arg2
        let off @ abi.arg3, vd @ abi.t0, vs @ abi.t1, diff @ abi.arg4
        mask &= 1
        mask = -mask
        off = 0
        while off <u 40 do
            vd = mem64[dst + off]
            vs = mem64[src + off]
            diff = vd
            diff ~= vs
            diff &= mask
            vd ~= diff
            mem64[dst + off] = vd
            off += 8
        end
        ret
    end

// ---- Internal helper: fe_sq_n(out: *Fe25519, a: *const Fe25519, n: u64) ----
// Computes a^(2^n) for n >= 1. In-place safe.
align 4
fe_sq_n:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let out_s @ abi.s0, cnt_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            out_s = a0
            cnt_s = a2
            invoke fe_sq
            cnt_s -= 1
            while cnt_s ~= 0 do
                a0 = out_s
                a1 = out_s
                invoke fe_sq
                cnt_s -= 1
            end
        end
        ret
    end

// ---- Internal helper: fe_pow250m1(t1_out: *Fe25519, t0_out: *Fe25519, z: *const Fe25519) ----
// Shared addition chain computing t0_out = z^11 and t1_out = z^(2^250 - 1).
align 4
fe_pow250m1:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let p_t1 @ abi.s0, p_t0 @ abi.s1, p_z @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(t2: Fe25519, t3: Fe25519), align 16
            p_t1 = a0
            p_t0 = a1
            p_z = a2

            // t0 = z^2
            a0 = p_t0
            a1 = p_z
            invoke fe_sq

            // t1 = t0^(2^2) = z^8
            a0 = p_t1
            a1 = p_t0
            a2 = 2
            invoke fe_sq_n

            // t1 = t1 * z = z^9
            a0 = p_t1
            a1 = p_t1
            a2 = p_z
            invoke fe_mul

            // t0 = t0 * t1 = z^11
            a0 = p_t0
            a1 = p_t0
            a2 = p_t1
            invoke fe_mul

            // t2 = t0^2 = z^22
            addr_stack @a0, frame.t2
            a1 = p_t0
            invoke fe_sq

            // t1 = t1 * t2 = z^31 = z^(2^5 - 1)
            a0 = p_t1
            a1 = p_t1
            addr_stack @a2, frame.t2
            invoke fe_mul

            // t2 = t1^(2^5) = z^(2^10 - 2^5)
            addr_stack @a0, frame.t2
            a1 = p_t1
            a2 = 5
            invoke fe_sq_n

            // t1 = t2 * t1 = z^(2^10 - 1)
            a0 = p_t1
            addr_stack @a1, frame.t2
            a2 = p_t1
            invoke fe_mul

            // t2 = t1^(2^10) = z^(2^20 - 2^10)
            addr_stack @a0, frame.t2
            a1 = p_t1
            a2 = 10
            invoke fe_sq_n

            // t2 = t2 * t1 = z^(2^20 - 1)
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t2
            a2 = p_t1
            invoke fe_mul

            // t3 = t2^(2^20) = z^(2^40 - 2^20)
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.t2
            a2 = 20
            invoke fe_sq_n

            // t2 = t3 * t2 = z^(2^40 - 1)
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t3
            addr_stack @a2, frame.t2
            invoke fe_mul

            // t2 = t2^(2^10) = z^(2^50 - 2^10)
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t2
            a2 = 10
            invoke fe_sq_n

            // t1 = t2 * t1 = z^(2^50 - 1)
            a0 = p_t1
            addr_stack @a1, frame.t2
            a2 = p_t1
            invoke fe_mul

            // t2 = t1^(2^50) = z^(2^100 - 2^50)
            addr_stack @a0, frame.t2
            a1 = p_t1
            a2 = 50
            invoke fe_sq_n

            // t2 = t2 * t1 = z^(2^100 - 1)
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t2
            a2 = p_t1
            invoke fe_mul

            // t3 = t2^(2^100) = z^(2^200 - 2^100)
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.t2
            a2 = 100
            invoke fe_sq_n

            // t2 = t3 * t2 = z^(2^200 - 1)
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t3
            addr_stack @a2, frame.t2
            invoke fe_mul

            // t2 = t2^(2^50) = z^(2^250 - 2^50)
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t2
            a2 = 50
            invoke fe_sq_n

            // t1 = t2 * t1 = z^(2^250 - 1)
            a0 = p_t1
            addr_stack @a1, frame.t2
            a2 = p_t1
            invoke fe_mul
        end
        ret
    end

// ---- fe_invert(out: *Fe25519, z: *const Fe25519) ----
// Computes z^(p - 2) = z^(2^255 - 21) via 254 squarings + 11 muls. In-place safe.
align 4
fe_invert:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let out_s @ abi.s0
        frame save abi.lr, abi.s0, locals(t0: Fe25519, t1: Fe25519), align 16
            out_s = a0
            a2 = a1
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t0
            invoke fe_pow250m1

            // t1 = t1^(2^5) = z^(2^255 - 32)
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t1
            a2 = 5
            invoke fe_sq_n

            // out = t1 * t0 = z^(2^255 - 21)
            a0 = out_s
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.t0
            invoke fe_mul
        end
        ret
    end

// ---- fe_pow22523(out: *Fe25519, z: *const Fe25519) ----
// Computes z^((p - 5) / 8) = z^(2^252 - 3) for Ed25519 decompression. In-place safe.
align 4
fe_pow22523:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let out_s @ abi.s0, z_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(t0: Fe25519, t1: Fe25519), align 16
            out_s = a0
            z_s = a1
            a2 = z_s
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t0
            invoke fe_pow250m1

            // t1 = t1^(2^2) = z^(2^252 - 4)
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t1
            a2 = 2
            invoke fe_sq_n

            // out = t1 * z = z^(2^252 - 3)
            a0 = out_s
            addr_stack @a1, frame.t1
            a2 = z_s
            invoke fe_mul
        end
        ret
    end

// ---- fe_iszero(a: *const Fe25519): bool ----
// Canonical constant-time zero check (1 if a == 0 mod p, 0 otherwise).
align 4
fe_iszero:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, locals(buf: u8[32]), align 16
            a1 = a0
            addr_stack @a0, frame.buf
            invoke fe_tobytes

            t0 = mem64[stack + frame.buf + 0]
            t1 = mem64[stack + frame.buf + 8]
            t0 |= t1
            t1 = mem64[stack + frame.buf + 16]
            t0 |= t1
            t1 = mem64[stack + frame.buf + 24]
            t0 |= t1

            // Constant-time (t0 == 0) ? 1 : 0
            t1 = t0
            t1 = -t1
            t0 |= t1
            t0 >>= 63
            t0 ~= 1
            rv = t0
        end
        ret
    end

// ---- fe_isnegative(a: *const Fe25519): bool ----
// Returns LSB of canonical fe_tobytes(a) (1 if odd, 0 if even).
align 4
fe_isnegative:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rv @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, locals(buf: u8[32]), align 16
            a1 = a0
            addr_stack @a0, frame.buf
            invoke fe_tobytes

            t0 = mem8[stack + frame.buf + 0]
            t0 &= 1
            rv = t0
        end
        ret
    end

end
