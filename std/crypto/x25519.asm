// std/crypto/x25519.asm — Layer 1: Dual-Arch Constant-Time RFC 7748 X25519 ECDH
// Dependencies: Layer 1 only (fe25519.asm).
// Zero OS dependencies, zero syscalls, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. Constant-time Montgomery ladder with stack secret scrubbing.
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

import "fe25519.asm" as fe

// ---- Constants ----
X25519_KEY_SIZE = 32

// ============================================================================
// Contracts
// ============================================================================

// hydro: function x25519_scalarmult(out32: *u8, scalar32: *const u8, u_in32: *const u8): bool
contract x25519_scalarmult
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1360
    stack_net 0
end

// hydro: function x25519_base(pub32: *u8, scalar32: *const u8): bool
contract x25519_base
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1440
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- RFC 7748 §5: x25519_scalarmult(out32, scalar32, u_in32) -> bool ----
// Returns 1 if resulting shared secret is non-zero, 0 if all-zero (low-order point check).
align 4
x25519_scalarmult:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let out_s @ abi.s0, swap_s @ abi.s1, rem_bytes @ abi.s2
        let cur_byte @ abi.s3, bit_cnt @ abi.s4, kt_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(k: u8[32], x1: fe.Fe25519, x2: fe.Fe25519, z2: fe.Fe25519, x3: fe.Fe25519, z3: fe.Fe25519, fa: fe.Fe25519, faa: fe.Fe25519, fb: fe.Fe25519, fbb: fe.Fe25519, fe_e: fe.Fe25519, fc: fe.Fe25519, fd: fe.Fe25519, fda: fe.Fe25519, fcb: fe.Fe25519), align 16
            out_s = a0

            // Copy scalar32 to stack local k and clamp per RFC 7748 §5:
            // k[0] &= 248; k[31] &= 127; k[31] |= 64
            t0 = mem64[a1 + 0]
            mem64[stack + frame.k + 0] = t0
            t0 = mem64[a1 + 8]
            mem64[stack + frame.k + 8] = t0
            t0 = mem64[a1 + 16]
            mem64[stack + frame.k + 16] = t0
            t0 = mem64[a1 + 24]
            mem64[stack + frame.k + 24] = t0

            t0 = mem8[stack + frame.k + 0]
            t0 &= 248
            mem8[stack + frame.k + 0] = t0

            t0 = mem8[stack + frame.k + 31]
            t0 &= 127
            t0 |= 64
            mem8[stack + frame.k + 31] = t0

            // Decode u-coordinate (fe_frombytes clears bit 255)
            addr_stack @a0, frame.x1
            a1 = a2
            invoke fe.fe_frombytes

            // Initialize ladder state: x2 = 1, z2 = 0, x3 = x1, z3 = 1, swap = 0
            addr_stack @a0, frame.x2
            invoke fe.fe_one

            addr_stack @a0, frame.z2
            invoke fe.fe_zero

            addr_stack @a0, frame.x3
            addr_stack @a1, frame.x1
            invoke fe.fe_copy

            addr_stack @a0, frame.z3
            invoke fe.fe_one

            swap_s = 0

            // Montgomery ladder for t = 254 down to 0 (255 constant-time steps)
            rem_bytes = 32
            while rem_bytes ~= 0 do
                rem_bytes -= 1
                addr_stack @t0, frame.k
                cur_byte = mem8[t0 + rem_bytes]
                if rem_bytes == 31 then
                    // Skip bit 255 (always 0 after clamping); start at bit 254
                    cur_byte <<= 1
                    bit_cnt = 7
                else
                    bit_cnt = 8
                end

                while bit_cnt ~= 0 do
                    kt_s = cur_byte
                    kt_s >>= 7
                    kt_s &= 1
                    cur_byte <<= 1

                    // swap ^= k_t; cswap(x2, x3, swap); cswap(z2, z3, swap); swap = k_t
                    swap_s ~= kt_s
                    addr_stack @a0, frame.x2
                    addr_stack @a1, frame.x3
                    a2 = swap_s
                    invoke fe.fe_cswap

                    addr_stack @a0, frame.z2
                    addr_stack @a1, frame.z3
                    a2 = swap_s
                    invoke fe.fe_cswap

                    swap_s = kt_s

                    // A = x2 + z2; AA = A^2
                    addr_stack @a0, frame.fa
                    addr_stack @a1, frame.x2
                    addr_stack @a2, frame.z2
                    invoke fe.fe_add

                    addr_stack @a0, frame.faa
                    addr_stack @a1, frame.fa
                    invoke fe.fe_sq

                    // B = x2 - z2; BB = B^2
                    addr_stack @a0, frame.fb
                    addr_stack @a1, frame.x2
                    addr_stack @a2, frame.z2
                    invoke fe.fe_sub

                    addr_stack @a0, frame.fbb
                    addr_stack @a1, frame.fb
                    invoke fe.fe_sq

                    // E = AA - BB
                    addr_stack @a0, frame.fe_e
                    addr_stack @a1, frame.faa
                    addr_stack @a2, frame.fbb
                    invoke fe.fe_sub

                    // C = x3 + z3; D = x3 - z3
                    addr_stack @a0, frame.fc
                    addr_stack @a1, frame.x3
                    addr_stack @a2, frame.z3
                    invoke fe.fe_add

                    addr_stack @a0, frame.fd
                    addr_stack @a1, frame.x3
                    addr_stack @a2, frame.z3
                    invoke fe.fe_sub

                    // DA = D * A; CB = C * B
                    addr_stack @a0, frame.fda
                    addr_stack @a1, frame.fd
                    addr_stack @a2, frame.fa
                    invoke fe.fe_mul

                    addr_stack @a0, frame.fcb
                    addr_stack @a1, frame.fc
                    addr_stack @a2, frame.fb
                    invoke fe.fe_mul

                    // x3 = (DA + CB)^2
                    addr_stack @a0, frame.x3
                    addr_stack @a1, frame.fda
                    addr_stack @a2, frame.fcb
                    invoke fe.fe_add

                    addr_stack @a0, frame.x3
                    addr_stack @a1, frame.x3
                    invoke fe.fe_sq

                    // z3 = x1 * (DA - CB)^2
                    addr_stack @a0, frame.z3
                    addr_stack @a1, frame.fda
                    addr_stack @a2, frame.fcb
                    invoke fe.fe_sub

                    addr_stack @a0, frame.z3
                    addr_stack @a1, frame.z3
                    invoke fe.fe_sq

                    addr_stack @a0, frame.z3
                    addr_stack @a1, frame.z3
                    addr_stack @a2, frame.x1
                    invoke fe.fe_mul

                    // x2 = AA * BB
                    addr_stack @a0, frame.x2
                    addr_stack @a1, frame.faa
                    addr_stack @a2, frame.fbb
                    invoke fe.fe_mul

                    // z2 = E * (AA + a24 * E)
                    addr_stack @a0, frame.z2
                    addr_stack @a1, frame.fe_e
                    invoke fe.fe_mul_a24

                    addr_stack @a0, frame.z2
                    addr_stack @a1, frame.faa
                    addr_stack @a2, frame.z2
                    invoke fe.fe_add

                    addr_stack @a0, frame.z2
                    addr_stack @a1, frame.fe_e
                    addr_stack @a2, frame.z2
                    invoke fe.fe_mul

                    bit_cnt -= 1
                end
            end

            // Final conditional swap
            addr_stack @a0, frame.x2
            addr_stack @a1, frame.x3
            a2 = swap_s
            invoke fe.fe_cswap

            addr_stack @a0, frame.z2
            addr_stack @a1, frame.z3
            a2 = swap_s
            invoke fe.fe_cswap

            // Result = x2 * z2^(p - 2)
            addr_stack @a0, frame.z2
            addr_stack @a1, frame.z2
            invoke fe.fe_invert

            addr_stack @a0, frame.x2
            addr_stack @a1, frame.x2
            addr_stack @a2, frame.z2
            invoke fe.fe_mul

            a0 = out_s
            addr_stack @a1, frame.x2
            invoke fe.fe_tobytes

            // Constant-time all-zero check (RFC 7748 §6.1): 1 if non-zero, 0 if all-zero
            t0 = mem64[out_s + 0]
            t1 = mem64[out_s + 8]
            t0 |= t1
            t1 = mem64[out_s + 16]
            t0 |= t1
            t1 = mem64[out_s + 24]
            t0 |= t1
            t1 = t0
            t1 = -t1
            t0 |= t1
            t0 >>= 63
            swap_s = t0

            // Scrub stack secrets (clamped scalar and all field element temporaries)
            t0 = 0
            mem64[stack + frame.k + 0] = t0
            mem64[stack + frame.k + 8] = t0
            mem64[stack + frame.k + 16] = t0
            mem64[stack + frame.k + 24] = t0

            addr_stack @a0, frame.x1
            invoke fe.fe_zero
            addr_stack @a0, frame.x2
            invoke fe.fe_zero
            addr_stack @a0, frame.z2
            invoke fe.fe_zero
            addr_stack @a0, frame.x3
            invoke fe.fe_zero
            addr_stack @a0, frame.z3
            invoke fe.fe_zero
            addr_stack @a0, frame.fa
            invoke fe.fe_zero
            addr_stack @a0, frame.faa
            invoke fe.fe_zero
            addr_stack @a0, frame.fb
            invoke fe.fe_zero
            addr_stack @a0, frame.fbb
            invoke fe.fe_zero
            addr_stack @a0, frame.fe_e
            invoke fe.fe_zero
            addr_stack @a0, frame.fc
            invoke fe.fe_zero
            addr_stack @a0, frame.fd
            invoke fe.fe_zero
            addr_stack @a0, frame.fda
            invoke fe.fe_zero
            addr_stack @a0, frame.fcb
            invoke fe.fe_zero

            rv = swap_s
        end
        ret
    end

// ---- RFC 7748 §5: x25519_base(pub32, scalar32) -> bool ----
// Scalar multiplication against Curve25519 basepoint u = 9.
align 4
x25519_base:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0
        frame save abi.lr, locals(base_u: u8[32]), align 16
            t0 = 9
            mem64[stack + frame.base_u + 0] = t0
            t0 = 0
            mem64[stack + frame.base_u + 8] = t0
            mem64[stack + frame.base_u + 16] = t0
            mem64[stack + frame.base_u + 24] = t0
            addr_stack @a2, frame.base_u
            invoke x25519_scalarmult
        end
        ret
    end

end
