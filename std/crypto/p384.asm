// std/crypto/p384.asm — Layer 1: Dual-Arch Constant-Time NIST P-384 (secp384r1) ECDSA
// Dependencies: none (100% Layer 1 freestanding: zero OS, zero syscalls, zero heap, zero globals).
// Emits 0 bytes on import.
// Field & scalar arithmetic: unified 6x64-bit CIOS Montgomery engine (mod p and mod n).
// Point arithmetic: Renes-Costello-Batina (2015) complete projective formulas for a = -3.
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================
P384_SCALAR_SIZE = 48
P384_PUBKEY_SIZE = 97
P384_SIG_SIZE    = 96

// Montgomery inverse constants: (-M^{-1}) mod 2^64
// p[0] = 0x00000000ffffffff -> (-p^(-1)) mod 2^64 = 0x0000000100000001
P384_P_M0INV = 0x0000000100000001
P384_N_M0INV = 0x6ed46089e88fdc45

// 384-bit unsigned integer (6 x 64-bit little-endian limbs)
struct U384, layout=c
    v: u64[6]
end
assert U384.SIZE == 48
assert U384.v == 0

// Projective point (X : Y : Z) in Montgomery domain mod p (infinity = (0 : R : 0))
struct P384Point, layout=c
    x: U384                     // +0..47
    y: U384                     // +48..95
    z: U384                     // +96..143
end
assert P384Point.SIZE == 144
assert P384Point.x == 0
assert P384Point.y == 48
assert P384Point.z == 96

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public NIST P-384 ECDSA API ----

// hydro: function p384_pubkey(priv48: *const u8, pub97_out: *u8): u64
contract p384_pubkey
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1600
    stack_net 0
end

// hydro: function p384_ecdsa_sign_k(priv48: *const u8, hash48: *const u8, k48: *const u8, sig96_out: *u8): u64
contract p384_ecdsa_sign_k
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1808
    stack_net 0
end

// hydro: function p384_ecdsa_verify(pub97: *const u8, msg_hash48: *const u8, sig96: *const u8): u64
contract p384_ecdsa_verify
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 2048
    stack_net 0
end

// ---- Internal 384-bit & Montgomery Arithmetic Contracts ----

contract u384_zero
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0
    stack_max 0
    stack_net 0
end

contract u384_copy
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0
    stack_max 0
    stack_net 0
end

contract u384_from_be
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0, abi.t1
    stack_max 0
    stack_net 0
end

contract u384_to_be
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0, abi.t1
    stack_max 0
    stack_net 0
end

contract u384_is_zero
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract u384_cmp_lt
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract u384_eq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract u384_reduce_once
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

contract u384_mod_add
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

contract u384_mod_sub
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg4, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

contract u384_mont_mul
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract u384_mont_pow
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

// ---- Internal P-384 Field / Scalar Wrappers ----

contract fp_add
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

contract fp_sub
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

contract fp_mul
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract fp_sq
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract fp_inv
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

contract fn_mul
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract fn_inv
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

// ---- Internal P-384 Projective Point Contracts ----

contract p384_point_cswap
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract p384_point_add
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 624
    stack_net 0
end

contract p384_point_double
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end

contract p384_point_mul
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1056
    stack_net 0
end

contract p384_point_decode
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end

contract p384_point_to_affine
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 528
    stack_net 0
end

contract p384_load_gen
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1, abi.t0, abi.t1
    stack_max 0
    stack_net 0
end

// ============================================================================
// Read-Only Constants (region rodata)
// ============================================================================

region rodata, align=8

// Prime modulus p = 2^384 - 2^128 - 2^96 + 2^32 - 1
p384_p:
    qword 0x00000000ffffffff, 0xffffffff00000000, 0xfffffffffffffffe, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
// R mod p = 2^384 mod p (Montgomery 1 mod p)
p384_p_r:
    qword 0xffffffff00000001, 0x00000000ffffffff, 0x0000000000000001, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
// R^2 mod p = 2^768 mod p
p384_p_r2:
    qword 0xfffffffe00000001, 0x0000000200000000, 0xfffffffe00000000, 0x0000000200000000, 0x0000000000000001, 0x0000000000000000
// p - 2 (Fermat inversion exponent mod p)
p384_p_m2:
    qword 0x00000000fffffffd, 0xffffffff00000000, 0xfffffffffffffffe, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
// Curve parameter b in Montgomery domain: (b * R) mod p
p384_b_mont:
    qword 0x081188719d412dcc, 0xf729add87a4c32ec, 0x77f2209b1920022e, 0xe3374bee94938ae2, 0xb62b21f41f022094, 0xcd08114b604fbff9
// Generator Gx in Montgomery domain: (Gx * R) mod p
p384_gx_mont:
    qword 0x3dd0756649c0b528, 0x20e378e2a0d6ce38, 0x879c3afc541b4d6e, 0x6454868459a30eff, 0x812ff723614ede2b, 0x4d3aadc2299e1513
// Generator Gy in Montgomery domain: (Gy * R) mod p
p384_gy_mont:
    qword 0x23043dad4b03a4fe, 0xa1bfa8bf7bb4a9ac, 0x8bade7562e83b050, 0xc6c3521968f4ffd9, 0xdd8002263969a840, 0x2b78abc25a15c5e9

// Group order n
p384_n:
    qword 0xecec196accc52973, 0x581a0db248b0a77a, 0xc7634d81f4372ddf, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
// R mod n = 2^384 mod n (Montgomery 1 mod n)
p384_n_r:
    qword 0x1313e695333ad68d, 0xa7e5f24db74f5885, 0x389cb27e0bc8d220, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
// R^2 mod n = 2^768 mod n
p384_n_r2:
    qword 0x2d319b2419b409a9, 0xff3d81e5df1aa419, 0xbc3e483afcb82947, 0xd40d49174aab1cc5, 0x3fb05b7a28266895, 0x0c84ee012b39bf21
// n - 2 (Fermat inversion exponent mod n)
p384_n_m2:
    qword 0xecec196accc52971, 0x581a0db248b0a77a, 0xc7634d81f4372ddf, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff

// Integer 1 (for converting out of Montgomery domain)
p384_one:
    qword 0x0000000000000001, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000

end

// ============================================================================
// Implementation (region text)
// ============================================================================

region text, align=16

// ---- u384_zero(out: *U384) ----
align 4
u384_zero:
    do
        let out @ abi.arg0, z @ abi.t0
        z = 0
        mem64[out + 0] = z
        mem64[out + 8] = z
        mem64[out + 16] = z
        mem64[out + 24] = z
        mem64[out + 32] = z
        mem64[out + 40] = z
        ret
    end

// ---- u384_copy(out: *U384, a: *const U384) ----
align 4
u384_copy:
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
        v = mem64[a + 40]
        mem64[out + 40] = v
        ret
    end

// ---- u384_from_be(out: *U384, in48: *const u8) ----
align 4
u384_from_be:
    do
        let out @ abi.arg0, in48 @ abi.arg1
        let wa @ abi.t0, wb @ abi.t1

        wa = mem64[in48 + 0]
        wb = mem64[in48 + 8]
        if_arch aarch64
            rev @wa, @wa
            rev @wb, @wb
        elseif_arch x86
            bswap @wa
            bswap @wb
        end
        mem64[out + 40] = wa
        mem64[out + 32] = wb

        wa = mem64[in48 + 16]
        wb = mem64[in48 + 24]
        if_arch aarch64
            rev @wa, @wa
            rev @wb, @wb
        elseif_arch x86
            bswap @wa
            bswap @wb
        end
        mem64[out + 24] = wa
        mem64[out + 16] = wb

        wa = mem64[in48 + 32]
        wb = mem64[in48 + 40]
        if_arch aarch64
            rev @wa, @wa
            rev @wb, @wb
        elseif_arch x86
            bswap @wa
            bswap @wb
        end
        mem64[out + 8] = wa
        mem64[out + 0] = wb
        ret
    end

// ---- u384_to_be(out48: *u8, a: *const U384) ----
align 4
u384_to_be:
    do
        let out48 @ abi.arg0, a @ abi.arg1
        let wa @ abi.t0, wb @ abi.t1

        wa = mem64[a + 40]
        wb = mem64[a + 32]
        if_arch aarch64
            rev @wa, @wa
            rev @wb, @wb
        elseif_arch x86
            bswap @wa
            bswap @wb
        end
        mem64[out48 + 0] = wa
        mem64[out48 + 8] = wb

        wa = mem64[a + 24]
        wb = mem64[a + 16]
        if_arch aarch64
            rev @wa, @wa
            rev @wb, @wb
        elseif_arch x86
            bswap @wa
            bswap @wb
        end
        mem64[out48 + 16] = wa
        mem64[out48 + 24] = wb

        wa = mem64[a + 8]
        wb = mem64[a + 0]
        if_arch aarch64
            rev @wa, @wa
            rev @wb, @wb
        elseif_arch x86
            bswap @wa
            bswap @wb
        end
        mem64[out48 + 32] = wa
        mem64[out48 + 40] = wb
        ret
    end

// ---- u384_is_zero(a: *const U384): bool ----
// Constant-time: returns 1 if a == 0, 0 otherwise.
align 4
u384_is_zero:
    do
        let a @ abi.arg0, rv @ abi.ret0
        let acc @ abi.t0, v @ abi.t1
        acc = mem64[a + 0]
        v = mem64[a + 8]
        acc |= v
        v = mem64[a + 16]
        acc |= v
        v = mem64[a + 24]
        acc |= v
        v = mem64[a + 32]
        acc |= v
        v = mem64[a + 40]
        acc |= v
        v = acc
        v = -v
        acc |= v
        acc >>= 63
        acc ~= 1
        rv = acc
        ret
    end

// ---- u384_cmp_lt(a: *const U384, b: *const U384): bool ----
// Constant-time: returns 1 if a < b (unsigned 384-bit), 0 otherwise.
align 4
u384_cmp_lt:
    do
        let pa @ abi.arg0, pb @ abi.arg1, rv @ abi.ret0
        let va @ abi.t0, vb @ abi.t1

        va = mem64[pa + 0]
        vb = mem64[pb + 0]
        if_arch aarch64
            subs @va, @va, @vb
        elseif_arch x86
            sub @va, @vb
        end

        va = mem64[pa + 8]
        vb = mem64[pb + 8]
        if_arch aarch64
            sbcs @va, @va, @vb
        elseif_arch x86
            sbb @va, @vb
        end

        va = mem64[pa + 16]
        vb = mem64[pb + 16]
        if_arch aarch64
            sbcs @va, @va, @vb
        elseif_arch x86
            sbb @va, @vb
        end

        va = mem64[pa + 24]
        vb = mem64[pb + 24]
        if_arch aarch64
            sbcs @va, @va, @vb
        elseif_arch x86
            sbb @va, @vb
        end

        va = mem64[pa + 32]
        vb = mem64[pb + 32]
        if_arch aarch64
            sbcs @va, @va, @vb
        elseif_arch x86
            sbb @va, @vb
        end

        va = mem64[pa + 40]
        vb = mem64[pb + 40]
        if_arch aarch64
            sbcs @va, @va, @vb
            sbc @va, xzr, xzr
        elseif_arch x86
            sbb @va, @vb
            sbb @va, @va
        end

        // va is -1 if a < b, 0 if a >= b
        va &= 1
        rv = va
        ret
    end

// ---- u384_eq(a: *const U384, b: *const U384): bool ----
// Constant-time: returns 1 if a == b, 0 otherwise.
align 4
u384_eq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, rv @ abi.ret0
        let acc @ abi.arg2, va @ abi.t0, vb @ abi.t1

        acc = mem64[pa + 0]
        vb = mem64[pb + 0]
        acc ~= vb

        va = mem64[pa + 8]
        vb = mem64[pb + 8]
        va ~= vb
        acc |= va

        va = mem64[pa + 16]
        vb = mem64[pb + 16]
        va ~= vb
        acc |= va

        va = mem64[pa + 24]
        vb = mem64[pb + 24]
        va ~= vb
        acc |= va

        va = mem64[pa + 32]
        vb = mem64[pb + 32]
        va ~= vb
        acc |= va

        va = mem64[pa + 40]
        vb = mem64[pb + 40]
        va ~= vb
        acc |= va

        va = acc
        va = -va
        acc |= va
        acc >>= 63
        acc ~= 1
        rv = acc
        ret
    end

// ---- u384_reduce_once(out: *U384, a: *const U384, mod_ptr: *const U384) ----
// Constant-time conditional subtraction: out = (a >= M) ? (a - M) : a. In-place safe.
align 4
u384_reduce_once:
    do
        let out @ abi.arg0, pa @ abi.arg1, pm @ abi.arg2
        let mask @ abi.arg3, off @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        frame locals(a_loc: U384, d_loc: U384), align 16
            t0 = mem64[pa + 0]
            mem64[stack + frame.a_loc + 0] = t0
            t1 = mem64[pm + 0]
            if_arch aarch64
                subs @t0, @t0, @t1
            elseif_arch x86
                sub @t0, @t1
            end
            mem64[stack + frame.d_loc + 0] = t0

            t0 = mem64[pa + 8]
            mem64[stack + frame.a_loc + 8] = t0
            t1 = mem64[pm + 8]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.d_loc + 8] = t0

            t0 = mem64[pa + 16]
            mem64[stack + frame.a_loc + 16] = t0
            t1 = mem64[pm + 16]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.d_loc + 16] = t0

            t0 = mem64[pa + 24]
            mem64[stack + frame.a_loc + 24] = t0
            t1 = mem64[pm + 24]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.d_loc + 24] = t0

            t0 = mem64[pa + 32]
            mem64[stack + frame.a_loc + 32] = t0
            t1 = mem64[pm + 32]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.d_loc + 32] = t0

            t0 = mem64[pa + 40]
            mem64[stack + frame.a_loc + 40] = t0
            t1 = mem64[pm + 40]
            if_arch aarch64
                sbcs @t0, @t0, @t1
                sbc @mask, xzr, xzr
            elseif_arch x86
                sbb @t0, @t1
                sbb @mask, @mask
            end
            mem64[stack + frame.d_loc + 40] = t0

            // mask == -1 if a < M (keep a_loc), mask == 0 if a >= M (keep d_loc)
            addr_stack @pa, frame.a_loc
            addr_stack @pm, frame.d_loc
            off = 0
            while off <u 48 do
                t0 = mem64[pa + off]
                t1 = mem64[pm + off]
                t0 ~= t1
                t0 &= mask
                t1 ~= t0
                mem64[out + off] = t1
                off += 8
            end
        end
        ret
    end

// ---- u384_mod_add(out: *U384, a: *const U384, b: *const U384, mod_ptr: *const U384) ----
// Constant-time (a + b) mod M for a, b < M. In-place safe.
align 4
u384_mod_add:
    do
        let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
        let carry @ abi.arg4, mask @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        frame locals(sm_loc: U384, df_loc: U384), align 16
            // Step 1: (carry, sm_loc[5..0]) = a + b
            t0 = mem64[pa + 0]
            t1 = mem64[pb + 0]
            if_arch aarch64
                adds @t0, @t0, @t1
            elseif_arch x86
                add @t0, @t1
            end
            mem64[stack + frame.sm_loc + 0] = t0

            t0 = mem64[pa + 8]
            t1 = mem64[pb + 8]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[stack + frame.sm_loc + 8] = t0

            t0 = mem64[pa + 16]
            t1 = mem64[pb + 16]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[stack + frame.sm_loc + 16] = t0

            t0 = mem64[pa + 24]
            t1 = mem64[pb + 24]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[stack + frame.sm_loc + 24] = t0

            t0 = mem64[pa + 32]
            t1 = mem64[pb + 32]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[stack + frame.sm_loc + 32] = t0

            t0 = mem64[pa + 40]
            t1 = mem64[pb + 40]
            if_arch aarch64
                adcs @t0, @t0, @t1
                adc @carry, xzr, xzr
            elseif_arch x86
                adc @t0, @t1
                mov @carry, 0
                adc @carry, 0
            end
            mem64[stack + frame.sm_loc + 40] = t0

            // Step 2: df_loc = sm_loc - M (7-limb subtraction)
            t0 = mem64[stack + frame.sm_loc + 0]
            t1 = mem64[pm + 0]
            if_arch aarch64
                subs @t0, @t0, @t1
            elseif_arch x86
                sub @t0, @t1
            end
            mem64[stack + frame.df_loc + 0] = t0

            t0 = mem64[stack + frame.sm_loc + 8]
            t1 = mem64[pm + 8]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 8] = t0

            t0 = mem64[stack + frame.sm_loc + 16]
            t1 = mem64[pm + 16]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 16] = t0

            t0 = mem64[stack + frame.sm_loc + 24]
            t1 = mem64[pm + 24]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 24] = t0

            t0 = mem64[stack + frame.sm_loc + 32]
            t1 = mem64[pm + 32]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 32] = t0

            t0 = mem64[stack + frame.sm_loc + 40]
            t1 = mem64[pm + 40]
            if_arch aarch64
                sbcs @t0, @t0, @t1
                sbcs @carry, @carry, xzr
                sbc @mask, xzr, xzr
            elseif_arch x86
                sbb @t0, @t1
                sbb @carry, 0
                sbb @mask, @mask
            end
            mem64[stack + frame.df_loc + 40] = t0

            // Step 3: mask == -1 if sm < M (keep sm_loc), mask == 0 if sm >= M (keep df_loc)
            addr_stack @pa, frame.sm_loc
            addr_stack @pb, frame.df_loc
            pm = 0
            while pm <u 48 do
                t0 = mem64[pa + pm]
                t1 = mem64[pb + pm]
                t0 ~= t1
                t0 &= mask
                t1 ~= t0
                mem64[out + pm] = t1
                pm += 8
            end
        end
        ret
    end

// ---- u384_mod_sub(out: *U384, a: *const U384, b: *const U384, mod_ptr: *const U384) ----
// Constant-time (a - b) mod M for a, b < M. In-place safe.
align 4
u384_mod_sub:
    do
        let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
        let mask @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        frame locals(df_loc: U384, m_loc: U384), align 16
            // Step 1: df_loc = a - b, capture borrow mask
            t0 = mem64[pa + 0]
            t1 = mem64[pb + 0]
            if_arch aarch64
                subs @t0, @t0, @t1
            elseif_arch x86
                sub @t0, @t1
            end
            mem64[stack + frame.df_loc + 0] = t0

            t0 = mem64[pa + 8]
            t1 = mem64[pb + 8]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 8] = t0

            t0 = mem64[pa + 16]
            t1 = mem64[pb + 16]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 16] = t0

            t0 = mem64[pa + 24]
            t1 = mem64[pb + 24]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 24] = t0

            t0 = mem64[pa + 32]
            t1 = mem64[pb + 32]
            if_arch aarch64
                sbcs @t0, @t0, @t1
            elseif_arch x86
                sbb @t0, @t1
            end
            mem64[stack + frame.df_loc + 32] = t0

            t0 = mem64[pa + 40]
            t1 = mem64[pb + 40]
            if_arch aarch64
                sbcs @t0, @t0, @t1
                sbc @mask, xzr, xzr
            elseif_arch x86
                sbb @t0, @t1
                sbb @mask, @mask
            end
            mem64[stack + frame.df_loc + 40] = t0

            // Step 2: m_loc = M & mask (before carry-chain add so flags stay clean)
            t0 = mem64[pm + 0]
            t0 &= mask
            mem64[stack + frame.m_loc + 0] = t0
            t0 = mem64[pm + 8]
            t0 &= mask
            mem64[stack + frame.m_loc + 8] = t0
            t0 = mem64[pm + 16]
            t0 &= mask
            mem64[stack + frame.m_loc + 16] = t0
            t0 = mem64[pm + 24]
            t0 &= mask
            mem64[stack + frame.m_loc + 24] = t0
            t0 = mem64[pm + 32]
            t0 &= mask
            mem64[stack + frame.m_loc + 32] = t0
            t0 = mem64[pm + 40]
            t0 &= mask
            mem64[stack + frame.m_loc + 40] = t0

            // Step 3: out = df_loc + m_loc
            t0 = mem64[stack + frame.df_loc + 0]
            t1 = mem64[stack + frame.m_loc + 0]
            if_arch aarch64
                adds @t0, @t0, @t1
            elseif_arch x86
                add @t0, @t1
            end
            mem64[out + 0] = t0

            t0 = mem64[stack + frame.df_loc + 8]
            t1 = mem64[stack + frame.m_loc + 8]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[out + 8] = t0

            t0 = mem64[stack + frame.df_loc + 16]
            t1 = mem64[stack + frame.m_loc + 16]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[out + 16] = t0

            t0 = mem64[stack + frame.df_loc + 24]
            t1 = mem64[stack + frame.m_loc + 24]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[out + 24] = t0

            t0 = mem64[stack + frame.df_loc + 32]
            t1 = mem64[stack + frame.m_loc + 32]
            if_arch aarch64
                adcs @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[out + 32] = t0

            t0 = mem64[stack + frame.df_loc + 40]
            t1 = mem64[stack + frame.m_loc + 40]
            if_arch aarch64
                adc @t0, @t0, @t1
            elseif_arch x86
                adc @t0, @t1
            end
            mem64[out + 40] = t0
        end
        ret
    end

// ---- u384_mont_mul(out: *U384, a: *const U384, b: *const U384, mod_ptr: *const U384, m0inv: u64) ----
// Constant-time 6x64-bit CIOS Montgomery multiplication: out = a * b * 2^-384 mod M.
// In-place safe (out may alias a and/or b).
align 4
u384_mont_mul:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let ai @ abi.arg0, j_off @ abi.arg1, t_ptr @ abi.arg3, lo @ abi.arg4, hi @ abi.arg5
        let x @ abi.t0, tj @ abi.t1
        let a_s @ abi.s0, b_s @ abi.s1, m_s @ abi.s2, m0_s @ abi.s3, i_off @ abi.s4, carry @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(t_loc: u64[7], out_s: u64, t7_s: u64, d_loc: u64[6]), align 16
            mem64[stack + frame.out_s] = a0
            a_s = a1
            b_s = a2
            m_s = a3
            m0_s = a4

            // Zero accumulator t_loc[0..6]
            x = 0
            mem64[stack + frame.t_loc + 0] = x
            mem64[stack + frame.t_loc + 8] = x
            mem64[stack + frame.t_loc + 16] = x
            mem64[stack + frame.t_loc + 24] = x
            mem64[stack + frame.t_loc + 32] = x
            mem64[stack + frame.t_loc + 40] = x
            mem64[stack + frame.t_loc + 48] = x

            addr_stack @t_ptr, frame.t_loc
            i_off = 0
            while i_off <u 48 do
                // Step 1: t[0..6] += a[i] * b[0..5]
                ai = mem64[a_s + i_off]
                carry = 0
                j_off = 0
                while j_off <u 48 do
                    x = mem64[b_s + j_off]
                    tj = mem64[t_ptr + j_off]
                    if_arch aarch64
                        mul @lo, @ai, @x
                        umulh @hi, @ai, @x
                        adds @lo, @lo, @tj
                        adc @hi, @hi, xzr
                        adds @lo, @lo, @carry
                        adc @carry, @hi, xzr
                    elseif_arch x86
                        mov rax, @ai
                        mul @x
                        add rax, @tj
                        adc rdx, 0
                        add rax, @carry
                        adc rdx, 0
                        mov @lo, rax
                        mov @carry, rdx
                    end
                    mem64[t_ptr + j_off] = lo
                    j_off += 8
                end

                // (t7, t[6]) = t[6] + carry
                x = mem64[stack + frame.t_loc + 48]
                if_arch aarch64
                    adds @x, @x, @carry
                    adc @lo, xzr, xzr
                elseif_arch x86
                    add @x, @carry
                    mov @lo, 0
                    adc @lo, 0
                end
                mem64[stack + frame.t_loc + 48] = x
                mem64[stack + frame.t7_s] = lo

                // Step 2: u = (t[0] * m0inv) mod 2^64; t = (t + u * M) / 2^64
                ai = mem64[stack + frame.t_loc + 0]
                ai *= m0_s

                // j = 0: low 64 bits are 0; compute carry = (t[0] + u * M[0]) >> 64
                x = mem64[m_s + 0]
                tj = mem64[stack + frame.t_loc + 0]
                if_arch aarch64
                    mul @lo, @ai, @x
                    umulh @hi, @ai, @x
                    adds @lo, @lo, @tj
                    adc @carry, @hi, xzr
                elseif_arch x86
                    mov rax, @ai
                    mul @x
                    add rax, @tj
                    adc rdx, 0
                    mov @carry, rdx
                end

                // j = 1..5 -> store into t[j-1]
                j_off = 8
                while j_off <u 48 do
                    x = mem64[m_s + j_off]
                    tj = mem64[t_ptr + j_off]
                    if_arch aarch64
                        mul @lo, @ai, @x
                        umulh @hi, @ai, @x
                        adds @lo, @lo, @tj
                        adc @hi, @hi, xzr
                        adds @lo, @lo, @carry
                        adc @carry, @hi, xzr
                    elseif_arch x86
                        mov rax, @ai
                        mul @x
                        add rax, @tj
                        adc rdx, 0
                        add rax, @carry
                        adc rdx, 0
                        mov @lo, rax
                        mov @carry, rdx
                    end
                    hi = j_off
                    hi -= 8
                    mem64[t_ptr + hi] = lo
                    j_off += 8
                end

                // (C, t[5]) = t[6] + carry; t[6] = t7 + C
                x = mem64[stack + frame.t_loc + 48]
                if_arch aarch64
                    adds @x, @x, @carry
                    adc @lo, xzr, xzr
                elseif_arch x86
                    add @x, @carry
                    mov @lo, 0
                    adc @lo, 0
                end
                mem64[stack + frame.t_loc + 40] = x
                tj = mem64[stack + frame.t7_s]
                tj += lo
                mem64[stack + frame.t_loc + 48] = tj

                i_off += 8
            end

            // Step 3: Constant-time conditional subtract M (T < 2M -> result in [0, M-1])
            lo = mem64[stack + frame.t_loc + 0]
            hi = mem64[stack + frame.t_loc + 8]
            x = mem64[m_s + 0]
            tj = mem64[m_s + 8]
            if_arch aarch64
                subs @lo, @lo, @x
                sbcs @hi, @hi, @tj
            elseif_arch x86
                sub @lo, @x
                sbb @hi, @tj
            end
            mem64[stack + frame.d_loc + 0] = lo
            mem64[stack + frame.d_loc + 8] = hi

            lo = mem64[stack + frame.t_loc + 16]
            hi = mem64[stack + frame.t_loc + 24]
            x = mem64[m_s + 16]
            tj = mem64[m_s + 24]
            if_arch aarch64
                sbcs @lo, @lo, @x
                sbcs @hi, @hi, @tj
            elseif_arch x86
                sbb @lo, @x
                sbb @hi, @tj
            end
            mem64[stack + frame.d_loc + 16] = lo
            mem64[stack + frame.d_loc + 24] = hi

            lo = mem64[stack + frame.t_loc + 32]
            hi = mem64[stack + frame.t_loc + 40]
            x = mem64[m_s + 32]
            tj = mem64[m_s + 40]
            if_arch aarch64
                sbcs @lo, @lo, @x
                sbcs @hi, @hi, @tj
            elseif_arch x86
                sbb @lo, @x
                sbb @hi, @tj
            end
            mem64[stack + frame.d_loc + 32] = lo
            mem64[stack + frame.d_loc + 40] = hi

            x = mem64[stack + frame.t_loc + 48]
            if_arch aarch64
                sbcs @x, @x, xzr
                sbc @carry, xzr, xzr
            elseif_arch x86
                sbb @x, 0
                sbb @carry, @carry
            end

            // carry == -1 if T < M (select t_loc), carry == 0 if T >= M (select d_loc)
            a_s = mem64[stack + frame.out_s]
            addr_stack @hi, frame.d_loc
            j_off = 0
            while j_off <u 48 do
                x = mem64[t_ptr + j_off]
                tj = mem64[hi + j_off]
                x ~= tj
                x &= carry
                tj ~= x
                mem64[a_s + j_off] = tj
                j_off += 8
            end
        end
        ret
    end

// ---- u384_mont_pow(out, base, exp, mod_ptr, m0inv, mont_one) ----
// Computes base^exp in Montgomery domain for public 384-bit exponent exp (e.g. p-2 or n-2).
// Constant-time with respect to secret base. In-place safe.
align 4
u384_mont_pow:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let exp_s @ abi.s0, mod_s @ abi.s1, m0_s @ abi.s2, limb_i @ abi.s3, bit_i @ abi.s4, cur_w @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_s: u64, base_c: U384, acc: U384), align 16
            mem64[stack + frame.out_s] = a0
            exp_s = a2
            mod_s = a3
            m0_s = a4

            // Copy base to local base_c (in-place safe), acc = mont_one
            t0 = mem64[a1 + 0]
            mem64[stack + frame.base_c + 0] = t0
            t0 = mem64[a1 + 8]
            mem64[stack + frame.base_c + 8] = t0
            t0 = mem64[a1 + 16]
            mem64[stack + frame.base_c + 16] = t0
            t0 = mem64[a1 + 24]
            mem64[stack + frame.base_c + 24] = t0
            t0 = mem64[a1 + 32]
            mem64[stack + frame.base_c + 32] = t0
            t0 = mem64[a1 + 40]
            mem64[stack + frame.base_c + 40] = t0

            t0 = mem64[a5 + 0]
            mem64[stack + frame.acc + 0] = t0
            t0 = mem64[a5 + 8]
            mem64[stack + frame.acc + 8] = t0
            t0 = mem64[a5 + 16]
            mem64[stack + frame.acc + 16] = t0
            t0 = mem64[a5 + 24]
            mem64[stack + frame.acc + 24] = t0
            t0 = mem64[a5 + 32]
            mem64[stack + frame.acc + 32] = t0
            t0 = mem64[a5 + 40]
            mem64[stack + frame.acc + 40] = t0

            // Left-to-right binary exponentiation over public exp[5..0]
            limb_i = 48
            while limb_i ~= 0 do
                limb_i -= 8
                cur_w = mem64[exp_s + limb_i]
                bit_i = 64
                while bit_i ~= 0 do
                    // acc = acc * acc
                    addr_stack @a0, frame.acc
                    addr_stack @a1, frame.acc
                    addr_stack @a2, frame.acc
                    a3 = mod_s
                    a4 = m0_s
                    invoke u384_mont_mul

                    t0 = cur_w
                    t0 >>= 63
                    cur_w <<= 1
                    if t0 ~= 0 then
                        addr_stack @a0, frame.acc
                        addr_stack @a1, frame.acc
                        addr_stack @a2, frame.base_c
                        a3 = mod_s
                        a4 = m0_s
                        invoke u384_mont_mul
                    end
                    bit_i -= 1
                end
            end

            // Copy acc to out and scrub locals
            t1 = mem64[stack + frame.out_s]
            t0 = mem64[stack + frame.acc + 0]
            mem64[t1 + 0] = t0
            t0 = mem64[stack + frame.acc + 8]
            mem64[t1 + 8] = t0
            t0 = mem64[stack + frame.acc + 16]
            mem64[t1 + 16] = t0
            t0 = mem64[stack + frame.acc + 24]
            mem64[t1 + 24] = t0
            t0 = mem64[stack + frame.acc + 32]
            mem64[t1 + 32] = t0
            t0 = mem64[stack + frame.acc + 40]
            mem64[t1 + 40] = t0

            t0 = 0
            mem64[stack + frame.base_c + 0] = t0
            mem64[stack + frame.base_c + 8] = t0
            mem64[stack + frame.base_c + 16] = t0
            mem64[stack + frame.base_c + 24] = t0
            mem64[stack + frame.base_c + 32] = t0
            mem64[stack + frame.base_c + 40] = t0
            mem64[stack + frame.acc + 0] = t0
            mem64[stack + frame.acc + 8] = t0
            mem64[stack + frame.acc + 16] = t0
            mem64[stack + frame.acc + 24] = t0
            mem64[stack + frame.acc + 32] = t0
            mem64[stack + frame.acc + 40] = t0
        end
        ret
    end

// ============================================================================
// P-384 Field (mod p) & Scalar (mod n) Tail-Call Wrappers
// ============================================================================

align 4
fp_add:
    do
        let a3 @ abi.arg3
        addr.near @a3, p384_p
        tail_invoke u384_mod_add
    end

align 4
fp_sub:
    do
        let a3 @ abi.arg3
        addr.near @a3, p384_p
        tail_invoke u384_mod_sub
    end

align 4
fp_mul:
    do
        let a3 @ abi.arg3, a4 @ abi.arg4
        addr.near @a3, p384_p
        movi @a4, P384_P_M0INV
        tail_invoke u384_mont_mul
    end

align 4
fp_sq:
    do
        let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        a2 = a1
        addr.near @a3, p384_p
        movi @a4, P384_P_M0INV
        tail_invoke u384_mont_mul
    end

align 4
fp_inv:
    do
        let a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        addr.near @a2, p384_p_m2
        addr.near @a3, p384_p
        movi @a4, P384_P_M0INV
        addr.near @a5, p384_p_r
        tail_invoke u384_mont_pow
    end

align 4
fn_mul:
    do
        let a3 @ abi.arg3, a4 @ abi.arg4
        addr.near @a3, p384_n
        movi @a4, P384_N_M0INV
        tail_invoke u384_mont_mul
    end

align 4
fn_inv:
    do
        let a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        addr.near @a2, p384_n_m2
        addr.near @a3, p384_n
        movi @a4, P384_N_M0INV
        addr.near @a5, p384_n_r
        tail_invoke u384_mont_pow
    end

// ============================================================================
// Complete Projective Point Arithmetic (Renes-Costello-Batina 2015, a = -3)
// ============================================================================

// ---- p384_load_gen(out: *P384Point) ----
// Loads Montgomery-domain generator G = (Gx*R, Gy*R, R) into out.
align 4
p384_load_gen:
    do
        let out @ abi.arg0, src @ abi.arg1, va @ abi.t0, vb @ abi.t1

        addr.near @src, p384_gx_mont
        va = mem64[src + 0]
        vb = mem64[src + 8]
        mem64[out + 0] = va
        mem64[out + 8] = vb
        va = mem64[src + 16]
        vb = mem64[src + 24]
        mem64[out + 16] = va
        mem64[out + 24] = vb
        va = mem64[src + 32]
        vb = mem64[src + 40]
        mem64[out + 32] = va
        mem64[out + 40] = vb

        addr.near @src, p384_gy_mont
        va = mem64[src + 0]
        vb = mem64[src + 8]
        mem64[out + 48] = va
        mem64[out + 56] = vb
        va = mem64[src + 16]
        vb = mem64[src + 24]
        mem64[out + 64] = va
        mem64[out + 72] = vb
        va = mem64[src + 32]
        vb = mem64[src + 40]
        mem64[out + 80] = va
        mem64[out + 88] = vb

        addr.near @src, p384_p_r
        va = mem64[src + 0]
        vb = mem64[src + 8]
        mem64[out + 96] = va
        mem64[out + 104] = vb
        va = mem64[src + 16]
        vb = mem64[src + 24]
        mem64[out + 112] = va
        mem64[out + 120] = vb
        va = mem64[src + 32]
        vb = mem64[src + 40]
        mem64[out + 128] = va
        mem64[out + 136] = vb
        ret
    end

// ---- p384_point_cswap(p: *P384Point, q: *P384Point, swap: u64) ----
// Constant-time conditional swap of two 144-byte P384Points when (swap & 1) == 1.
align 4
p384_point_cswap:
    do
        let pp @ abi.arg0, pq @ abi.arg1, mask @ abi.arg2
        let off @ abi.arg3, diff @ abi.arg4, vp @ abi.t0, vq @ abi.t1
        mask &= 1
        mask = -mask
        off = 0
        while off <u 144 do
            vp = mem64[pp + off]
            vq = mem64[pq + off]
            diff = vp
            diff ~= vq
            diff &= mask
            vp ~= diff
            vq ~= diff
            mem64[pp + off] = vp
            mem64[pq + off] = vq
            off += 8
        end
        ret
    end

// ---- p384_point_add(out: *P384Point, p: *const P384Point, q: *const P384Point) ----
// Renes-Costello-Batina (2015) Algorithm 4: complete projective addition for a = -3.
// Handles P == Q, P == -Q, P == inf, Q == inf with zero branches. In-place safe.
align 4
p384_point_add:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let out_s @ abi.s0, p_s @ abi.s1, q_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(t0: U384, t1: U384, t2: U384, t3: U384, t4: U384, x3: U384, y3: U384, z3: U384), align 16
            out_s = a0
            p_s = a1
            q_s = a2

            // 1. t0 = X1 * X2
            addr_stack @a0, frame.t0
            a1 = p_s
            a2 = q_s
            invoke fp_mul

            // 2. t1 = Y1 * Y2
            addr_stack @a0, frame.t1
            a1 = p_s
            a1 += 48
            a2 = q_s
            a2 += 48
            invoke fp_mul

            // 3. t2 = Z1 * Z2
            addr_stack @a0, frame.t2
            a1 = p_s
            a1 += 96
            a2 = q_s
            a2 += 96
            invoke fp_mul

            // 4. t3 = X1 + Y1
            addr_stack @a0, frame.t3
            a1 = p_s
            a2 = p_s
            a2 += 48
            invoke fp_add

            // 5. t4 = X2 + Y2
            addr_stack @a0, frame.t4
            a1 = q_s
            a2 = q_s
            a2 += 48
            invoke fp_add

            // 6. t3 = t3 * t4
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.t3
            addr_stack @a2, frame.t4
            invoke fp_mul

            // 7. t4 = t0 + t1
            addr_stack @a0, frame.t4
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t1
            invoke fp_add

            // 8. t3 = t3 - t4
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.t3
            addr_stack @a2, frame.t4
            invoke fp_sub

            // 9. t4 = Y1 + Z1
            addr_stack @a0, frame.t4
            a1 = p_s
            a1 += 48
            a2 = p_s
            a2 += 96
            invoke fp_add

            // 10. X3 = Y2 + Z2
            addr_stack @a0, frame.x3
            a1 = q_s
            a1 += 48
            a2 = q_s
            a2 += 96
            invoke fp_add

            // 11. t4 = t4 * X3
            addr_stack @a0, frame.t4
            addr_stack @a1, frame.t4
            addr_stack @a2, frame.x3
            invoke fp_mul

            // 12. X3 = t1 + t2
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.t2
            invoke fp_add

            // 13. t4 = t4 - X3
            addr_stack @a0, frame.t4
            addr_stack @a1, frame.t4
            addr_stack @a2, frame.x3
            invoke fp_sub

            // 14. X3 = X1 + Z1
            addr_stack @a0, frame.x3
            a1 = p_s
            a2 = p_s
            a2 += 96
            invoke fp_add

            // 15. Y3 = X2 + Z2
            addr_stack @a0, frame.y3
            a1 = q_s
            a2 = q_s
            a2 += 96
            invoke fp_add

            // 16. X3 = X3 * Y3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.y3
            invoke fp_mul

            // 17. Y3 = t0 + t2
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t2
            invoke fp_add

            // 18. Y3 = X3 - Y3
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.y3
            invoke fp_sub

            // 19. Z3 = b * t2
            addr_stack @a0, frame.z3
            addr.near @a1, p384_b_mont
            addr_stack @a2, frame.t2
            invoke fp_mul

            // 20. X3 = Y3 - Z3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.z3
            invoke fp_sub

            // 21. Z3 = X3 + X3
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.x3
            invoke fp_add

            // 22. X3 = X3 + Z3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.z3
            invoke fp_add

            // 23. Z3 = t1 - X3
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.x3
            invoke fp_sub

            // 24. X3 = t1 + X3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.x3
            invoke fp_add

            // 25. Y3 = b * Y3
            addr_stack @a0, frame.y3
            addr.near @a1, p384_b_mont
            addr_stack @a2, frame.y3
            invoke fp_mul

            // 26. t1 = t2 + t2
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t2
            addr_stack @a2, frame.t2
            invoke fp_add

            // 27. t2 = t1 + t2
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.t2
            invoke fp_add

            // 28. Y3 = Y3 - t2
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.t2
            invoke fp_sub

            // 29. Y3 = Y3 - t0
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.t0
            invoke fp_sub

            // 30. t1 = Y3 + Y3
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.y3
            invoke fp_add

            // 31. Y3 = t1 + Y3
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.y3
            invoke fp_add

            // 32. t1 = t0 + t0
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t0
            invoke fp_add

            // 33. t0 = t1 + t0
            addr_stack @a0, frame.t0
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.t0
            invoke fp_add

            // 34. t0 = t0 - t2
            addr_stack @a0, frame.t0
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t2
            invoke fp_sub

            // 35. t1 = t4 * Y3
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t4
            addr_stack @a2, frame.y3
            invoke fp_mul

            // 36. t2 = t0 * Y3
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.y3
            invoke fp_mul

            // 37. Y3 = X3 * Z3
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.z3
            invoke fp_mul

            // 38. Y3 = Y3 + t2
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.t2
            invoke fp_add

            // 39. X3 = t3 * X3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.t3
            addr_stack @a2, frame.x3
            invoke fp_mul

            // 40. X3 = X3 - t1
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.t1
            invoke fp_sub

            // 41. Z3 = t4 * Z3
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.t4
            addr_stack @a2, frame.z3
            invoke fp_mul

            // 42. t1 = t3 * t0
            addr_stack @a0, frame.t1
            addr_stack @a1, frame.t3
            addr_stack @a2, frame.t0
            invoke fp_mul

            // 43. Z3 = Z3 + t1
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.t1
            invoke fp_add

            // Store (x3, y3, z3) -> out
            a0 = out_s
            addr_stack @a1, frame.x3
            invoke u384_copy

            a0 = out_s
            a0 += 48
            addr_stack @a1, frame.y3
            invoke u384_copy

            a0 = out_s
            a0 += 96
            addr_stack @a1, frame.z3
            invoke u384_copy
        end
        ret
    end

// ---- p384_point_double(out: *P384Point, p: *const P384Point) ----
// Renes-Costello-Batina (2015) Algorithm 6: complete projective doubling for a = -3.
// In-place safe.
align 4
p384_point_double:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let out_s @ abi.s0, p_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(t0: U384, t1: U384, t2: U384, t3: U384, x3: U384, y3: U384, z3: U384), align 16
            out_s = a0
            p_s = a1

            // 1. t0 = X^2
            addr_stack @a0, frame.t0
            a1 = p_s
            invoke fp_sq

            // 2. t1 = Y^2
            addr_stack @a0, frame.t1
            a1 = p_s
            a1 += 48
            invoke fp_sq

            // 3. t2 = Z^2
            addr_stack @a0, frame.t2
            a1 = p_s
            a1 += 96
            invoke fp_sq

            // 4. t3 = X * Y
            addr_stack @a0, frame.t3
            a1 = p_s
            a2 = p_s
            a2 += 48
            invoke fp_mul

            // 5. t3 = t3 + t3
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.t3
            addr_stack @a2, frame.t3
            invoke fp_add

            // 6. Z3 = X * Z
            addr_stack @a0, frame.z3
            a1 = p_s
            a2 = p_s
            a2 += 96
            invoke fp_mul

            // 7. Z3 = Z3 + Z3
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.z3
            invoke fp_add

            // 8. Y3 = b * t2
            addr_stack @a0, frame.y3
            addr.near @a1, p384_b_mont
            addr_stack @a2, frame.t2
            invoke fp_mul

            // 9. Y3 = Y3 - Z3
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.z3
            invoke fp_sub

            // 10. X3 = Y3 + Y3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.y3
            invoke fp_add

            // 11. Y3 = X3 + Y3
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.y3
            invoke fp_add

            // 12. X3 = t1 - Y3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.y3
            invoke fp_sub

            // 13. Y3 = t1 + Y3
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.t1
            addr_stack @a2, frame.y3
            invoke fp_add

            // 14. Y3 = X3 * Y3
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.y3
            invoke fp_mul

            // 15. X3 = X3 * t3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.t3
            invoke fp_mul

            // 16. t3 = t2 + t2
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.t2
            addr_stack @a2, frame.t2
            invoke fp_add

            // 17. t2 = t2 + t3
            addr_stack @a0, frame.t2
            addr_stack @a1, frame.t2
            addr_stack @a2, frame.t3
            invoke fp_add

            // 18. Z3 = b * Z3
            addr_stack @a0, frame.z3
            addr.near @a1, p384_b_mont
            addr_stack @a2, frame.z3
            invoke fp_mul

            // 19. Z3 = Z3 - t2
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.t2
            invoke fp_sub

            // 20. Z3 = Z3 - t0
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.t0
            invoke fp_sub

            // 21. t3 = Z3 + Z3
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.z3
            invoke fp_add

            // 22. Z3 = Z3 + t3
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.t3
            invoke fp_add

            // 23. t3 = t0 + t0; t0 = t0 + t3 (t0 = 3 * t0)
            addr_stack @a0, frame.t3
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t0
            invoke fp_add

            addr_stack @a0, frame.t0
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t3
            invoke fp_add

            // 24. t0 = t0 - t2
            addr_stack @a0, frame.t0
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t2
            invoke fp_sub

            // 25. t0 = t0 * Z3
            addr_stack @a0, frame.t0
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.z3
            invoke fp_mul

            // 26. Y3 = Y3 + t0
            addr_stack @a0, frame.y3
            addr_stack @a1, frame.y3
            addr_stack @a2, frame.t0
            invoke fp_add

            // 27. t0 = Y * Z
            addr_stack @a0, frame.t0
            a1 = p_s
            a1 += 48
            a2 = p_s
            a2 += 96
            invoke fp_mul

            // 28. t0 = t0 + t0
            addr_stack @a0, frame.t0
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t0
            invoke fp_add

            // 29. Z3 = t0 * Z3
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.z3
            invoke fp_mul

            // 30. X3 = X3 - Z3
            addr_stack @a0, frame.x3
            addr_stack @a1, frame.x3
            addr_stack @a2, frame.z3
            invoke fp_sub

            // 31. Z3 = t0 * t1
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.t0
            addr_stack @a2, frame.t1
            invoke fp_mul

            // 32. Z3 = Z3 + Z3; Z3 = Z3 + Z3
            addr_stack @a0, frame.z3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.z3
            invoke fp_add

            addr_stack @a0, frame.z3
            addr_stack @a1, frame.z3
            addr_stack @a2, frame.z3
            invoke fp_add

            // Store (x3, y3, z3) -> out
            a0 = out_s
            addr_stack @a1, frame.x3
            invoke u384_copy

            a0 = out_s
            a0 += 48
            addr_stack @a1, frame.y3
            invoke u384_copy

            a0 = out_s
            a0 += 96
            addr_stack @a1, frame.z3
            invoke u384_copy
        end
        ret
    end

// ---- p384_point_mul(out: *P384Point, scalar: *const U384, base: *const P384Point) ----
// Constant-time 384-bit Montgomery ladder over complete projective coordinates.
// Scrubs all stack secrets before returning.
align 4
p384_point_mul:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0
        let out_s @ abi.s0, swap_s @ abi.s1, limb_i @ abi.s2
        let bit_i @ abi.s3, cur_w @ abi.s4, bit_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(k_loc: U384, r0: P384Point, r1: P384Point), align 16
            out_s = a0

            // Copy scalar -> k_loc
            addr_stack @a0, frame.k_loc
            invoke u384_copy

            // Copy base -> r1
            addr_stack @a0, frame.r1
            a1 = a2
            invoke u384_copy
            addr_stack @a0, frame.r1 + 48
            a1 = a2
            a1 += 48
            invoke u384_copy
            addr_stack @a0, frame.r1 + 96
            a1 = a2
            a1 += 96
            invoke u384_copy

            // Initialize r0 = infinity = (0 : R mod p : 0)
            addr_stack @a0, frame.r0
            invoke u384_zero
            addr_stack @a0, frame.r0 + 48
            addr.near @a1, p384_p_r
            invoke u384_copy
            addr_stack @a0, frame.r0 + 96
            invoke u384_zero

            swap_s = 0
            limb_i = 48
            while limb_i ~= 0 do
                limb_i -= 8
                addr_stack @t0, frame.k_loc
                cur_w = mem64[t0 + limb_i]
                bit_i = 64
                while bit_i ~= 0 do
                    bit_s = cur_w
                    bit_s >>= 63
                    cur_w <<= 1

                    swap_s ~= bit_s
                    addr_stack @a0, frame.r0
                    addr_stack @a1, frame.r1
                    a2 = swap_s
                    invoke p384_point_cswap
                    swap_s = bit_s

                    // r1 = r0 + r1; r0 = 2 * r0
                    addr_stack @a0, frame.r1
                    addr_stack @a1, frame.r0
                    addr_stack @a2, frame.r1
                    invoke p384_point_add

                    addr_stack @a0, frame.r0
                    addr_stack @a1, frame.r0
                    invoke p384_point_double

                    bit_i -= 1
                end
            end

            // Final conditional swap
            addr_stack @a0, frame.r0
            addr_stack @a1, frame.r1
            a2 = swap_s
            invoke p384_point_cswap

            // Copy r0 -> out
            a0 = out_s
            addr_stack @a1, frame.r0
            invoke u384_copy
            a0 = out_s
            a0 += 48
            addr_stack @a1, frame.r0 + 48
            invoke u384_copy
            a0 = out_s
            a0 += 96
            addr_stack @a1, frame.r0 + 96
            invoke u384_copy

            // Scrub stack secrets
            addr_stack @a0, frame.k_loc
            invoke u384_zero
            addr_stack @a0, frame.r0
            invoke u384_zero
            addr_stack @a0, frame.r0 + 48
            invoke u384_zero
            addr_stack @a0, frame.r0 + 96
            invoke u384_zero
            addr_stack @a0, frame.r1
            invoke u384_zero
            addr_stack @a0, frame.r1 + 48
            invoke u384_zero
            addr_stack @a0, frame.r1 + 96
            invoke u384_zero
        end
        ret
    end

// ---- p384_point_decode(out: *P384Point, in97: *const u8): u64 ----
// Strict SEC1 uncompressed point decoding (0x04 || X(48B BE) || Y(48B BE)).
// Validates prefix == 0x04, X < p, Y < p, and Y^2 == X^3 - 3*X + b (mod p).
// Outputs Montgomery-domain projective point (X*R : Y*R : R) and returns 1, else 0.
align 4
p384_point_decode:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let out_s @ abi.s0, in_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(x_raw: U384, y_raw: U384, xm: U384, ym: U384, lhs: U384, rhs: U384, tmp: U384), align 16
            out_s = a0
            in_s = a1

            // 1. Check uncompressed SEC1 prefix 0x04
            t0 = mem8[in_s + 0]
            if t0 ~= 4 then
                rv = 0
            else
                // 2. Decode X and Y big-endian -> U384
                addr_stack @a0, frame.x_raw
                a1 = in_s
                a1 += 1
                invoke u384_from_be

                addr_stack @a0, frame.y_raw
                a1 = in_s
                a1 += 49
                invoke u384_from_be

                // 3. Check X < p and Y < p
                addr_stack @a0, frame.x_raw
                addr.near @a1, p384_p
                invoke u384_cmp_lt
                if rv == 0 then
                    rv = 0
                else
                    addr_stack @a0, frame.y_raw
                    addr.near @a1, p384_p
                    invoke u384_cmp_lt
                    if rv == 0 then
                        rv = 0
                    else
                        // 4. Convert X, Y to Montgomery domain
                        addr_stack @a0, frame.xm
                        addr_stack @a1, frame.x_raw
                        addr.near @a2, p384_p_r2
                        invoke fp_mul

                        addr_stack @a0, frame.ym
                        addr_stack @a1, frame.y_raw
                        addr.near @a2, p384_p_r2
                        invoke fp_mul

                        // 5. Strict on-curve check: ym^2 == xm^3 - 3*xm + b_mont
                        addr_stack @a0, frame.lhs
                        addr_stack @a1, frame.ym
                        invoke fp_sq

                        // rhs = xm^3
                        addr_stack @a0, frame.rhs
                        addr_stack @a1, frame.xm
                        invoke fp_sq
                        addr_stack @a0, frame.rhs
                        addr_stack @a1, frame.rhs
                        addr_stack @a2, frame.xm
                        invoke fp_mul

                        // tmp = 3 * xm
                        addr_stack @a0, frame.tmp
                        addr_stack @a1, frame.xm
                        addr_stack @a2, frame.xm
                        invoke fp_add
                        addr_stack @a0, frame.tmp
                        addr_stack @a1, frame.tmp
                        addr_stack @a2, frame.xm
                        invoke fp_add

                        // rhs = xm^3 - 3*xm + b_mont
                        addr_stack @a0, frame.rhs
                        addr_stack @a1, frame.rhs
                        addr_stack @a2, frame.tmp
                        invoke fp_sub
                        addr_stack @a0, frame.rhs
                        addr_stack @a1, frame.rhs
                        addr.near @a2, p384_b_mont
                        invoke fp_add

                        addr_stack @a0, frame.lhs
                        addr_stack @a1, frame.rhs
                        invoke u384_eq
                        if rv ~= 0 then
                            // Write valid projective point (xm, ym, R mod p)
                            a0 = out_s
                            addr_stack @a1, frame.xm
                            invoke u384_copy
                            a0 = out_s
                            a0 += 48
                            addr_stack @a1, frame.ym
                            invoke u384_copy
                            a0 = out_s
                            a0 += 96
                            addr.near @a1, p384_p_r
                            invoke u384_copy
                            rv = 1
                        else
                            rv = 0
                        end
                    end
                end
            end
        end
        ret
    end

// ---- p384_point_to_affine(x_out: *U384, y_out: *U384, p: *const P384Point): u64 ----
// Converts Montgomery projective point p to normal-domain affine (x_out, y_out).
// Returns 0 if p is the point at infinity (Z == 0), else 1.
align 4
p384_point_to_affine:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0
        let xout_s @ abi.s0, yout_s @ abi.s1, p_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(zinv: U384, tmp: U384), align 16
            xout_s = a0
            yout_s = a1
            p_s = a2

            // Reject point at infinity (Z == 0)
            a0 = p_s
            a0 += 96
            invoke u384_is_zero
            if rv ~= 0 then
                rv = 0
            else
                // zinv = Z^(-1) in Montgomery domain
                addr_stack @a0, frame.zinv
                a1 = p_s
                a1 += 96
                invoke fp_inv

                // x = (X * zinv) * 1 (leaves Montgomery domain)
                addr_stack @a0, frame.tmp
                a1 = p_s
                addr_stack @a2, frame.zinv
                invoke fp_mul

                a0 = xout_s
                addr_stack @a1, frame.tmp
                addr.near @a2, p384_one
                invoke fp_mul

                // y = (Y * zinv) * 1
                addr_stack @a0, frame.tmp
                a1 = p_s
                a1 += 48
                addr_stack @a2, frame.zinv
                invoke fp_mul

                a0 = yout_s
                addr_stack @a1, frame.tmp
                addr.near @a2, p384_one
                invoke fp_mul

                // Scrub temporaries
                addr_stack @a0, frame.zinv
                invoke u384_zero
                addr_stack @a0, frame.tmp
                invoke u384_zero

                rv = 1
            end
        end
        ret
    end

// ============================================================================
// Public NIST P-384 ECDSA API
// ============================================================================

// ---- p384_pubkey(priv48: *const u8, pub97_out: *u8): u64 ----
// Validates 1 <= priv < n, computes Q = [priv]G in constant time, writes 0x04 || X || Y.
align 4
p384_pubkey:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let pub_s @ abi.s0, ok_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(k: U384, gen: P384Point, q: P384Point, ax: U384, ay: U384), align 16
            pub_s = a1
            ok_s = 0

            // Decode private scalar and validate 1 <= k < n
            a1 = a0
            addr_stack @a0, frame.k
            invoke u384_from_be

            addr_stack @a0, frame.k
            invoke u384_is_zero
            if rv == 0 then
                addr_stack @a0, frame.k
                addr.near @a1, p384_n
                invoke u384_cmp_lt
                if rv ~= 0 then
                    addr_stack @a0, frame.gen
                    invoke p384_load_gen

                    addr_stack @a0, frame.q
                    addr_stack @a1, frame.k
                    addr_stack @a2, frame.gen
                    invoke p384_point_mul

                    addr_stack @a0, frame.ax
                    addr_stack @a1, frame.ay
                    addr_stack @a2, frame.q
                    invoke p384_point_to_affine
                    if rv ~= 0 then
                        t0 = 4
                        mem8[pub_s + 0] = t0
                        a0 = pub_s
                        a0 += 1
                        addr_stack @a1, frame.ax
                        invoke u384_to_be
                        a0 = pub_s
                        a0 += 49
                        addr_stack @a1, frame.ay
                        invoke u384_to_be
                        ok_s = 1
                    end
                end
            end

            // Scrub all stack secrets
            addr_stack @a0, frame.k
            invoke u384_zero
            addr_stack @a0, frame.q
            invoke u384_zero
            addr_stack @a0, frame.q + 48
            invoke u384_zero
            addr_stack @a0, frame.q + 96
            invoke u384_zero
            addr_stack @a0, frame.ax
            invoke u384_zero
            addr_stack @a0, frame.ay
            invoke u384_zero

            rv = ok_s
        end
        ret
    end

// ---- p384_ecdsa_sign_k(priv48: *const u8, hash48: *const u8, k48: *const u8, sig96_out: *u8): u64 ----
// Computes ECDSA signature (r || s) with caller-supplied nonce 1 <= k < n.
// Rejects invalid priv/k or r == 0 or s == 0; scrubs stack secrets.
align 4
p384_ecdsa_sign_k:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0
        let priv_s @ abi.s0, hash_s @ abi.s1, k_in @ abi.s2, sig_s @ abi.s3, ok_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d: U384, k: U384, z: U384, r: U384, s: U384, t1: U384, t2: U384, gen: P384Point, rpt: P384Point), align 16
            priv_s = a0
            hash_s = a1
            k_in = a2
            sig_s = a3
            ok_s = 0

            // Decode d and k
            addr_stack @a0, frame.d
            a1 = priv_s
            invoke u384_from_be

            addr_stack @a0, frame.k
            a1 = k_in
            invoke u384_from_be

            // Validate 1 <= d < n and 1 <= k < n
            addr_stack @a0, frame.d
            invoke u384_is_zero
            if rv == 0 then
                addr_stack @a0, frame.d
                addr.near @a1, p384_n
                invoke u384_cmp_lt
                if rv ~= 0 then
                    addr_stack @a0, frame.k
                    invoke u384_is_zero
                    if rv == 0 then
                        addr_stack @a0, frame.k
                        addr.near @a1, p384_n
                        invoke u384_cmp_lt
                        if rv ~= 0 then
                            // R = [k]G
                            addr_stack @a0, frame.gen
                            invoke p384_load_gen

                            addr_stack @a0, frame.rpt
                            addr_stack @a1, frame.k
                            addr_stack @a2, frame.gen
                            invoke p384_point_mul

                            addr_stack @a0, frame.t1
                            addr_stack @a1, frame.t2
                            addr_stack @a2, frame.rpt
                            invoke p384_point_to_affine
                            if rv ~= 0 then
                                // r = R.x mod n
                                addr_stack @a0, frame.r
                                addr_stack @a1, frame.t1
                                addr.near @a2, p384_n
                                invoke u384_reduce_once

                                addr_stack @a0, frame.r
                                invoke u384_is_zero
                                if rv == 0 then
                                    // z = hash48 mod n
                                    addr_stack @a0, frame.z
                                    a1 = hash_s
                                    invoke u384_from_be
                                    addr_stack @a0, frame.z
                                    addr_stack @a1, frame.z
                                    addr.near @a2, p384_n
                                    invoke u384_reduce_once

                                    // Convert r, d to Montgomery mod n
                                    addr_stack @a0, frame.t1
                                    addr_stack @a1, frame.r
                                    addr.near @a2, p384_n_r2
                                    invoke fn_mul

                                    addr_stack @a0, frame.t2
                                    addr_stack @a1, frame.d
                                    addr.near @a2, p384_n_r2
                                    invoke fn_mul

                                    // t1 = r*d (Mont mod n)
                                    addr_stack @a0, frame.t1
                                    addr_stack @a1, frame.t1
                                    addr_stack @a2, frame.t2
                                    invoke fn_mul

                                    // t2 = z (Mont mod n)
                                    addr_stack @a0, frame.t2
                                    addr_stack @a1, frame.z
                                    addr.near @a2, p384_n_r2
                                    invoke fn_mul

                                    // t1 = (z + r*d) mod n (Mont)
                                    addr_stack @a0, frame.t1
                                    addr_stack @a1, frame.t2
                                    addr_stack @a2, frame.t1
                                    addr.near @a3, p384_n
                                    invoke u384_mod_add

                                    // t2 = k^(-1) (Mont mod n)
                                    addr_stack @a0, frame.t2
                                    addr_stack @a1, frame.k
                                    addr.near @a2, p384_n_r2
                                    invoke fn_mul
                                    addr_stack @a0, frame.t2
                                    addr_stack @a1, frame.t2
                                    invoke fn_inv

                                    // s = k^(-1) * (z + r*d) mod n (normal domain)
                                    addr_stack @a0, frame.s
                                    addr_stack @a1, frame.t2
                                    addr_stack @a2, frame.t1
                                    invoke fn_mul
                                    addr_stack @a0, frame.s
                                    addr_stack @a1, frame.s
                                    addr.near @a2, p384_one
                                    invoke fn_mul

                                    addr_stack @a0, frame.s
                                    invoke u384_is_zero
                                    if rv == 0 then
                                        a0 = sig_s
                                        addr_stack @a1, frame.r
                                        invoke u384_to_be
                                        a0 = sig_s
                                        a0 += 48
                                        addr_stack @a1, frame.s
                                        invoke u384_to_be
                                        ok_s = 1
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // Scrub all stack secrets
            addr_stack @a0, frame.d
            invoke u384_zero
            addr_stack @a0, frame.k
            invoke u384_zero
            addr_stack @a0, frame.z
            invoke u384_zero
            addr_stack @a0, frame.r
            invoke u384_zero
            addr_stack @a0, frame.s
            invoke u384_zero
            addr_stack @a0, frame.t1
            invoke u384_zero
            addr_stack @a0, frame.t2
            invoke u384_zero
            addr_stack @a0, frame.rpt
            invoke u384_zero
            addr_stack @a0, frame.rpt + 48
            invoke u384_zero
            addr_stack @a0, frame.rpt + 96
            invoke u384_zero

            rv = ok_s
        end
        ret
    end

// ---- p384_ecdsa_verify(pub97: *const u8, msg_hash48: *const u8, sig96: *const u8): u64 ----
// Validates pub97 on curve, validates 1 <= r < n and 1 <= s < n,
// computes R = [hash*s^-1]G + [r*s^-1]Q, verifies R != inf and (R.x mod n) == r.
align 4
p384_ecdsa_verify:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0
        let pub_s @ abi.s0, hash_s @ abi.s1, sig_s @ abi.s2, ok_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(r: U384, s: U384, z: U384, w: U384, u1: U384, u2: U384, qpt: P384Point, gen: P384Point, p1: P384Point, p2: P384Point), align 16
            pub_s = a0
            hash_s = a1
            sig_s = a2
            ok_s = 0

            // 1. Strictly decode and validate pub97 on curve
            addr_stack @a0, frame.qpt
            a1 = pub_s
            invoke p384_point_decode
            if rv ~= 0 then
                // 2. Decode r, s and validate 1 <= r < n and 1 <= s < n
                addr_stack @a0, frame.r
                a1 = sig_s
                invoke u384_from_be

                addr_stack @a0, frame.s
                a1 = sig_s
                a1 += 48
                invoke u384_from_be

                addr_stack @a0, frame.r
                invoke u384_is_zero
                if rv == 0 then
                    addr_stack @a0, frame.r
                    addr.near @a1, p384_n
                    invoke u384_cmp_lt
                    if rv ~= 0 then
                        addr_stack @a0, frame.s
                        invoke u384_is_zero
                        if rv == 0 then
                            addr_stack @a0, frame.s
                            addr.near @a1, p384_n
                            invoke u384_cmp_lt
                            if rv ~= 0 then
                                // 3. z = msg_hash48 mod n
                                addr_stack @a0, frame.z
                                a1 = hash_s
                                invoke u384_from_be
                                addr_stack @a0, frame.z
                                addr_stack @a1, frame.z
                                addr.near @a2, p384_n
                                invoke u384_reduce_once

                                // 4. w = s^(-1) mod n (Montgomery domain)
                                addr_stack @a0, frame.w
                                addr_stack @a1, frame.s
                                addr.near @a2, p384_n_r2
                                invoke fn_mul
                                addr_stack @a0, frame.w
                                addr_stack @a1, frame.w
                                invoke fn_inv

                                // u1 = z * w mod n (normal domain)
                                addr_stack @a0, frame.u1
                                addr_stack @a1, frame.z
                                addr.near @a2, p384_n_r2
                                invoke fn_mul
                                addr_stack @a0, frame.u1
                                addr_stack @a1, frame.u1
                                addr_stack @a2, frame.w
                                invoke fn_mul
                                addr_stack @a0, frame.u1
                                addr_stack @a1, frame.u1
                                addr.near @a2, p384_one
                                invoke fn_mul

                                // u2 = r * w mod n (normal domain)
                                addr_stack @a0, frame.u2
                                addr_stack @a1, frame.r
                                addr.near @a2, p384_n_r2
                                invoke fn_mul
                                addr_stack @a0, frame.u2
                                addr_stack @a1, frame.u2
                                addr_stack @a2, frame.w
                                invoke fn_mul
                                addr_stack @a0, frame.u2
                                addr_stack @a1, frame.u2
                                addr.near @a2, p384_one
                                invoke fn_mul

                                // 5. R = [u1]G + [u2]Q
                                addr_stack @a0, frame.gen
                                invoke p384_load_gen

                                addr_stack @a0, frame.p1
                                addr_stack @a1, frame.u1
                                addr_stack @a2, frame.gen
                                invoke p384_point_mul

                                addr_stack @a0, frame.p2
                                addr_stack @a1, frame.u2
                                addr_stack @a2, frame.qpt
                                invoke p384_point_mul

                                addr_stack @a0, frame.p1
                                addr_stack @a1, frame.p1
                                addr_stack @a2, frame.p2
                                invoke p384_point_add

                                // 6. Convert R to affine (rejects infinity) and check (R.x mod n) == r
                                addr_stack @a0, frame.u1
                                addr_stack @a1, frame.u2
                                addr_stack @a2, frame.p1
                                invoke p384_point_to_affine
                                if rv ~= 0 then
                                    addr_stack @a0, frame.u1
                                    addr_stack @a1, frame.u1
                                    addr.near @a2, p384_n
                                    invoke u384_reduce_once

                                    addr_stack @a0, frame.u1
                                    addr_stack @a1, frame.r
                                    invoke u384_eq
                                    ok_s = rv
                                end
                            end
                        end
                    end
                end
            end

            rv = ok_s
        end
        ret
    end

end
