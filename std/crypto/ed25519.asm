// std/crypto/ed25519.asm — Layer 1: Dual-Arch Constant-Time RFC 8032 Ed25519 Digital Signatures
// Dependencies: Layer 1 only (fe25519.asm, sha512.asm).
// Zero OS dependencies, zero syscalls, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. Constant-time signing/keygen with stack secret scrubbing.
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

import "fe25519.asm" as fe
import "sha512.asm" as s512

// ============================================================================
// Constants & Extended Twisted Edwards Point Struct (C layout)
// ============================================================================
ED25519_SEED_SIZE   = 32
ED25519_PUBKEY_SIZE = 32
ED25519_SIG_SIZE    = 64

// Extended coordinates (X, Y, Z, T): x = X/Z, y = Y/Z, x*y = T/Z
struct GeExt, layout=c
    x: fe.Fe25519               // +0..39
    y: fe.Fe25519               // +40..79
    z: fe.Fe25519               // +80..119
    t: fe.Fe25519               // +120..159
end
assert GeExt.SIZE == 160
assert GeExt.x == 0
assert GeExt.y == 40
assert GeExt.z == 80
assert GeExt.t == 120

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public RFC 8032 Ed25519 API ----

// hydro: function ed25519_pubkey(pub32: *u8, seed32: *const u8)
contract ed25519_pubkey
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1920
    stack_net 0
end

// hydro: function ed25519_sign(sig64: *u8, msg: *const u8, msg_len: usize, seed32: *const u8, pub32: *const u8)
contract ed25519_sign
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 2400
    stack_net 0
end

// hydro: function ed25519_verify(sig64: *const u8, msg: *const u8, msg_len: usize, pub32: *const u8): bool
contract ed25519_verify
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 2560
    stack_net 0
end

// ---- Internal Scalar Arithmetic Contracts (mod L) ----

contract sc_is_canonical
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract sc_reduce
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract sc_muladd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end

// ---- Internal Extended Edwards Point Contracts ----

contract ge_zero
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.t0, flags
    stack_max 32
    stack_net 0
end

contract ge_copy
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract ge_cswap
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract ge_neg
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract ge_add
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 704
    stack_net 0
end

contract ge_scalarmult
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1216
    stack_net 0
end

contract ge_tobytes
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 832
    stack_net 0
end

contract ge_frombytes
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1120
    stack_net 0
end

// ============================================================================
// Read-Only Constants Region (Curve25519 / Ed25519 Parameters)
// ============================================================================
region rodata, align=16

// d = -121665 / 121666 mod (2^255 - 19) in 5x51-bit limbs
ed25519_d:
    qword 0x00034dca135978a3, 0x0001a8283b156ebd, 0x0005e7a26001c029, 0x000739c663a03cbb, 0x00052036cee2b6ff
assert $ - ed25519_d == 40

// 2*d mod (2^255 - 19) in 5x51-bit limbs
ed25519_2d:
    qword 0x00069b9426b2f159, 0x00035050762add7a, 0x0003cf44c0038052, 0x0006738cc7407977, 0x0002406d9dc56dff
assert $ - ed25519_2d == 40

// sqrt(-1) = 2^((p - 1) / 4) mod (2^255 - 19) in 5x51-bit limbs
ed25519_sqrtm1:
    qword 0x00061b274a0ea0b0, 0x0000d5a5fc8f189d, 0x0007ef5e9cbd0c60, 0x00078595a6804c9e, 0x0002b8324804fc1d
assert $ - ed25519_sqrtm1 == 40

// Basepoint B = (Bx, By, 1, Bx*By) as GeExt (160 bytes)
ed25519_basepoint:
    // Bx
    qword 0x00062d608f25d51a, 0x000412a4b4f6592a, 0x00075b7171a4b31d, 0x0001ff60527118fe, 0x000216936d3cd6e5
    // By = 4 / 5 mod p
    qword 0x0006666666666658, 0x0004cccccccccccc, 0x0001999999999999, 0x0003333333333333, 0x0006666666666666
    // Bz = 1
    qword 0x0000000000000001, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
    // Bt = Bx * By mod p
    qword 0x00068ab3a5b7dda3, 0x00000eea2a5eadbb, 0x0002af8df483c27e, 0x000332b375274732, 0x00067875f0fd78b7
assert $ - ed25519_basepoint == 160

// Group order L = 2^252 + 27742317777372353535851937790883648493 (little-endian u64[4])
ed25519_L:
    qword 0x5812631a5cf5d3ed, 0x14def9dea2f79cd6, 0x0000000000000000, 0x1000000000000000
assert $ - ed25519_L == 32

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// ---- sc_is_canonical(s32: *const u8): bool ----
// Returns 1 iff 256-bit little-endian s32 < L, 0 otherwise (constant-time).
align 16
sc_is_canonical:
    do
        let s_p @ abi.arg0, l_p @ abi.arg1
        let df0 @ abi.arg2, df1 @ abi.arg3, df2 @ abi.arg4, df3 @ abi.arg5
        let t0 @ abi.t0, mask @ abi.t1, rv @ abi.ret0

        if_arch aarch64
            addr @l_p, ed25519_L
        elseif_arch x86
            lea @l_p, [rel ed25519_L]
        end

        df0 = mem64[s_p + 0]
        df1 = mem64[s_p + 8]
        df2 = mem64[s_p + 16]
        df3 = mem64[s_p + 24]

        // Constant-time 256-bit subtract: borrow=1 iff s < L
        if_arch aarch64
            ldr @t0, [@l_p]
            subs @df0, @df0, @t0
            ldr @t0, [@l_p, 8]
            sbcs @df1, @df1, @t0
            ldr @t0, [@l_p, 16]
            sbcs @df2, @df2, @t0
            ldr @t0, [@l_p, 24]
            sbcs @df3, @df3, @t0
            sbc @mask, xzr, xzr
        elseif_arch x86
            mov @t0, qword [@l_p]
            sub @df0, @t0
            mov @t0, qword [@l_p + 8]
            sbb @df1, @t0
            mov @t0, qword [@l_p + 16]
            sbb @df2, @t0
            mov @t0, qword [@l_p + 24]
            sbb @df3, @t0
            sbb @mask, @mask
        end

        // mask is -1 if s < L (borrow), 0 if s >= L (no borrow)
        mask &= 1
        rv = mask
        ret
    end

// ---- sc_reduce(out32: *u8, in64: *const u8) ----
// Constant-time reduction of 512-bit little-endian in64 mod L -> canonical 32-byte out32 in [0, L-1].
align 16
sc_reduce:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let df0 @ abi.arg0, df1 @ abi.arg1, df2 @ abi.arg2, df3 @ abi.arg3
        let mask @ abi.arg4, lp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.s0, r1 @ abi.s1, r2 @ abi.s2, r3 @ abi.s3
        let cur_w @ abi.s4, bit_cnt @ abi.s5

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_s: u64, in_s: u64, l_ptr: u64, widx: u64), align 16
            mem64[stack + frame.out_s] = a0
            mem64[stack + frame.in_s] = a1

            if_arch aarch64
                addr @t0, ed25519_L
            elseif_arch x86
                lea @t0, [rel ed25519_L]
            end
            mem64[stack + frame.l_ptr] = t0

            r0 = 0
            r1 = 0
            r2 = 0
            r3 = 0

            // Process 8 u64 words from MSB (word 7) down to LSB (word 0)
            t0 = 8
            mem64[stack + frame.widx] = t0
            while t0 ~= 0 do
                t0 -= 1
                mem64[stack + frame.widx] = t0

                t1 = mem64[stack + frame.in_s]
                cur_w = mem64[t1 + t0 * 8]
                lp = mem64[stack + frame.l_ptr]

                bit_cnt = 64
                while bit_cnt ~= 0 do
                    // Extract MSB of cur_w and shift cur_w left
                    t0 = cur_w
                    t0 >>= 63
                    cur_w <<= 1

                    // rem = (rem << 1) | bit (always < 2*L < 2^254 < 2^256)
                    r3 <<= 1
                    t1 = r2
                    t1 >>= 63
                    r3 |= t1

                    r2 <<= 1
                    t1 = r1
                    t1 >>= 63
                    r2 |= t1

                    r1 <<= 1
                    t1 = r0
                    t1 >>= 63
                    r1 |= t1

                    r0 <<= 1
                    r0 |= t0

                    // df = rem - L; mask = -1 iff rem >= L (no borrow), 0 iff rem < L
                    if_arch aarch64
                        ldr @t0, [@lp]
                        subs @df0, @r0, @t0
                        ldr @t0, [@lp, 8]
                        sbcs @df1, @r1, @t0
                        ldr @t0, [@lp, 16]
                        sbcs @df2, @r2, @t0
                        ldr @t0, [@lp, 24]
                        sbcs @df3, @r3, @t0
                        sbc @mask, xzr, xzr
                        mvn @mask, @mask
                    elseif_arch x86
                        mov @df0, @r0
                        mov @t0, qword [@lp]
                        sub @df0, @t0
                        mov @df1, @r1
                        mov @t0, qword [@lp + 8]
                        sbb @df1, @t0
                        mov @df2, @r2
                        mov @t0, qword [@lp + 16]
                        sbb @df2, @t0
                        mov @df3, @r3
                        mov @t0, qword [@lp + 24]
                        sbb @df3, @t0
                        sbb @mask, @mask
                        not @mask
                    end

                    // Constant-time select: rem = (rem >= L) ? df : rem
                    df0 ~= r0
                    df0 &= mask
                    r0 ~= df0

                    df1 ~= r1
                    df1 &= mask
                    r1 ~= df1

                    df2 ~= r2
                    df2 &= mask
                    r2 ~= df2

                    df3 ~= r3
                    df3 &= mask
                    r3 ~= df3

                    bit_cnt -= 1
                end

                t0 = mem64[stack + frame.widx]
            end

            t1 = mem64[stack + frame.out_s]
            mem64[t1 + 0] = r0
            mem64[t1 + 8] = r1
            mem64[t1 + 16] = r2
            mem64[t1 + 24] = r3

            // Scrub registers/locals holding scalar fragments
            r0 = 0
            r1 = 0
            r2 = 0
            r3 = 0
            cur_w = 0
        end
        ret
    end

// ---- sc_muladd(out32: *u8, a32: *const u8, b32: *const u8, c32: *const u8) ----
// Constant-time (a32 * b32 + c32) mod L -> canonical 32-byte out32. In-place safe.
align 16
sc_muladd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let p_cur @ abi.arg3, carry @ abi.arg4, lo @ abi.arg5, hi @ abi.arg1
        let x @ abi.t0, y @ abi.t1
        let out_s @ abi.s0, a_s @ abi.s1, b_s @ abi.s2
        let prod_p @ abi.s3, i_idx @ abi.s4, j_idx @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(prod: u64[8]), align 16
            out_s = a0
            a_s = a1
            b_s = a2

            // Initialize prod[0..3] = c32[0..3], prod[4..7] = 0
            x = mem64[a3 + 0]
            mem64[stack + frame.prod + 0] = x
            x = mem64[a3 + 8]
            mem64[stack + frame.prod + 8] = x
            x = mem64[a3 + 16]
            mem64[stack + frame.prod + 16] = x
            x = mem64[a3 + 24]
            mem64[stack + frame.prod + 24] = x
            x = 0
            mem64[stack + frame.prod + 32] = x
            mem64[stack + frame.prod + 40] = x
            mem64[stack + frame.prod + 48] = x
            mem64[stack + frame.prod + 56] = x

            // 4x4 u64 schoolbook multiply-accumulate: prod += a32 * b32
            addr_stack @prod_p, frame.prod
            i_idx = 0
            while i_idx <u 4 do
                carry = 0
                j_idx = 0
                while j_idx <u 4 do
                    x = mem64[a_s + i_idx * 8]
                    y = mem64[b_s + j_idx * 8]
                    a0 = i_idx
                    a0 += j_idx
                    p_cur = mem64[prod_p + a0 * 8]

                    if_arch aarch64
                        mul @lo, @x, @y
                        umulh @hi, @x, @y
                        adds @lo, @lo, @p_cur
                        adc @hi, @hi, xzr
                        adds @lo, @lo, @carry
                        adc @hi, @hi, xzr
                    elseif_arch x86
                        mov rax, @x
                        mul @y
                        add rax, @p_cur
                        adc rdx, 0
                        add rax, @carry
                        adc rdx, 0
                        mov @lo, rax
                        mov @hi, rdx
                    end

                    mem64[prod_p + a0 * 8] = lo
                    carry = hi
                    j_idx += 1
                end
                a0 = i_idx
                a0 += 4
                mem64[prod_p + a0 * 8] = carry
                i_idx += 1
            end

            // Reduce 64-byte prod mod L into out_s
            a0 = out_s
            a1 = prod_p
            invoke sc_reduce

            // Scrub prod[0..7] on stack
            x = 0
            i_idx = 0
            while i_idx <u 8 do
                mem64[prod_p + i_idx * 8] = x
                i_idx += 1
            end
        end
        ret
    end

// ---- ge_zero(p: *GeExt) ----
// Sets p to the neutral identity element (0, 1, 1, 0).
align 16
ge_zero:
    do
        let a0 @ abi.arg0
        let p_s @ abi.s0
        frame save abi.lr, abi.s0, align 16
            p_s = a0
            // x = 0
            invoke fe.fe_zero
            // y = 1
            a0 = p_s
            a0 += GeExt.y
            invoke fe.fe_one
            // z = 1
            a0 = p_s
            a0 += GeExt.z
            invoke fe.fe_one
            // t = 0
            a0 = p_s
            a0 += GeExt.t
            invoke fe.fe_zero
        end
        ret
    end

// ---- ge_copy(dst: *GeExt, src: *const GeExt) ----
align 16
ge_copy:
    do
        let dst @ abi.arg0, src @ abi.arg1, i @ abi.arg2, v @ abi.t0
        i = 0
        while i <u 20 do
            v = mem64[src + i * 8]
            mem64[dst + i * 8] = v
            i += 1
        end
        ret
    end

// ---- ge_cswap(p: *GeExt, q: *GeExt, swap: u64) ----
// Constant-time conditional swap of two GeExt points when (swap & 1) == 1.
align 16
ge_cswap:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let p_s @ abi.s0, q_s @ abi.s1, sw_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            p_s = a0
            q_s = a1
            sw_s = a2

            invoke fe.fe_cswap

            a0 = p_s
            a0 += GeExt.y
            a1 = q_s
            a1 += GeExt.y
            a2 = sw_s
            invoke fe.fe_cswap

            a0 = p_s
            a0 += GeExt.z
            a1 = q_s
            a1 += GeExt.z
            a2 = sw_s
            invoke fe.fe_cswap

            a0 = p_s
            a0 += GeExt.t
            a1 = q_s
            a1 += GeExt.t
            a2 = sw_s
            invoke fe.fe_cswap
        end
        ret
    end

// ---- ge_neg(out: *GeExt, p: *const GeExt) ----
// Computes -P = (-X, Y, Z, -T). In-place safe.
align 16
ge_neg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let out_s @ abi.s0, p_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            out_s = a0
            p_s = a1

            // out.x = -p.x
            invoke fe.fe_neg

            // out.y = p.y
            a0 = out_s
            a0 += GeExt.y
            a1 = p_s
            a1 += GeExt.y
            invoke fe.fe_copy

            // out.z = p.z
            a0 = out_s
            a0 += GeExt.z
            a1 = p_s
            a1 += GeExt.z
            invoke fe.fe_copy

            // out.t = -p.t
            a0 = out_s
            a0 += GeExt.t
            a1 = p_s
            a1 += GeExt.t
            invoke fe.fe_neg
        end
        ret
    end

// ---- ge_add(out: *GeExt, p: *const GeExt, q: *const GeExt) ----
// RFC 8032 §5.1.4 complete unified twisted Edwards addition (works for doubling & all points).
// In-place safe: out may alias p and/or q.
align 16
ge_add:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let out_s @ abi.s0, p_s @ abi.s1, q_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fa: fe.Fe25519, fb: fe.Fe25519, fc: fe.Fe25519, fd: fe.Fe25519, fe_e: fe.Fe25519, ff: fe.Fe25519, fg: fe.Fe25519, fh: fe.Fe25519), align 16
            out_s = a0
            p_s = a1
            q_s = a2

            // fa = (Y1 - X1) * (Y2 - X2)
            addr_stack @a0, frame.fe_e
            a1 = p_s
            a1 += GeExt.y
            a2 = p_s
            invoke fe.fe_sub

            addr_stack @a0, frame.ff
            a1 = q_s
            a1 += GeExt.y
            a2 = q_s
            invoke fe.fe_sub

            addr_stack @a0, frame.fa
            addr_stack @a1, frame.fe_e
            addr_stack @a2, frame.ff
            invoke fe.fe_mul

            // fb = (Y1 + X1) * (Y2 + X2)
            addr_stack @a0, frame.fe_e
            a1 = p_s
            a1 += GeExt.y
            a2 = p_s
            invoke fe.fe_add

            addr_stack @a0, frame.ff
            a1 = q_s
            a1 += GeExt.y
            a2 = q_s
            invoke fe.fe_add

            addr_stack @a0, frame.fb
            addr_stack @a1, frame.fe_e
            addr_stack @a2, frame.ff
            invoke fe.fe_mul

            // fc = T1 * T2 * 2d
            addr_stack @a0, frame.fc
            a1 = p_s
            a1 += GeExt.t
            a2 = q_s
            a2 += GeExt.t
            invoke fe.fe_mul

            addr_stack @a0, frame.fc
            addr_stack @a1, frame.fc
            if_arch aarch64
                addr @a2, ed25519_2d
            elseif_arch x86
                lea @a2, [rel ed25519_2d]
            end
            invoke fe.fe_mul

            // fd = 2 * Z1 * Z2
            addr_stack @a0, frame.fd
            a1 = p_s
            a1 += GeExt.z
            a2 = q_s
            a2 += GeExt.z
            invoke fe.fe_mul

            addr_stack @a0, frame.fd
            addr_stack @a1, frame.fd
            addr_stack @a2, frame.fd
            invoke fe.fe_add

            // E = B - A, F = D - C, G = D + C, H = B + A
            addr_stack @a0, frame.fe_e
            addr_stack @a1, frame.fb
            addr_stack @a2, frame.fa
            invoke fe.fe_sub

            addr_stack @a0, frame.ff
            addr_stack @a1, frame.fd
            addr_stack @a2, frame.fc
            invoke fe.fe_sub

            addr_stack @a0, frame.fg
            addr_stack @a1, frame.fd
            addr_stack @a2, frame.fc
            invoke fe.fe_add

            addr_stack @a0, frame.fh
            addr_stack @a1, frame.fb
            addr_stack @a2, frame.fa
            invoke fe.fe_add

            // X3 = E * F
            a0 = out_s
            addr_stack @a1, frame.fe_e
            addr_stack @a2, frame.ff
            invoke fe.fe_mul

            // Y3 = G * H
            a0 = out_s
            a0 += GeExt.y
            addr_stack @a1, frame.fg
            addr_stack @a2, frame.fh
            invoke fe.fe_mul

            // Z3 = F * G
            a0 = out_s
            a0 += GeExt.z
            addr_stack @a1, frame.ff
            addr_stack @a2, frame.fg
            invoke fe.fe_mul

            // T3 = E * H
            a0 = out_s
            a0 += GeExt.t
            addr_stack @a1, frame.fe_e
            addr_stack @a2, frame.fh
            invoke fe.fe_mul
        end
        ret
    end

// ---- ge_scalarmult(out: *GeExt, scalar32: *const u8, p: *const GeExt) ----
// Constant-time Montgomery ladder using complete Edwards addition: out = [scalar32]p.
// Scrubs intermediate points on stack.
align 16
ge_scalarmult:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0
        let out_s @ abi.s0, sc_s @ abi.s1, rem_b @ abi.s2
        let cur_b @ abi.s3, bit_cnt @ abi.s4, bit_v @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(r0: GeExt, r1: GeExt), align 16
            out_s = a0
            sc_s = a1

            // r1 = p
            addr_stack @a0, frame.r1
            a1 = a2
            invoke ge_copy

            // r0 = identity (0, 1, 1, 0)
            addr_stack @a0, frame.r0
            invoke ge_zero

            // 256 constant-time steps from bit 255 down to bit 0
            rem_b = 32
            while rem_b ~= 0 do
                rem_b -= 1
                cur_b = mem8[sc_s + rem_b]
                bit_cnt = 8
                while bit_cnt ~= 0 do
                    bit_v = cur_b
                    bit_v >>= 7
                    bit_v &= 1
                    cur_b <<= 1

                    // cswap(r0, r1, bit)
                    addr_stack @a0, frame.r0
                    addr_stack @a1, frame.r1
                    a2 = bit_v
                    invoke ge_cswap

                    // r1 = r0 + r1
                    addr_stack @a0, frame.r1
                    addr_stack @a1, frame.r0
                    addr_stack @a2, frame.r1
                    invoke ge_add

                    // r0 = r0 + r0
                    addr_stack @a0, frame.r0
                    addr_stack @a1, frame.r0
                    addr_stack @a2, frame.r0
                    invoke ge_add

                    // cswap(r0, r1, bit)
                    addr_stack @a0, frame.r0
                    addr_stack @a1, frame.r1
                    a2 = bit_v
                    invoke ge_cswap

                    bit_cnt -= 1
                end
            end

            // Copy result r0 -> out
            a0 = out_s
            addr_stack @a1, frame.r0
            invoke ge_copy

            // Scrub r0 and r1 on stack (40 qwords total)
            t0 = 0
            addr_stack @a0, frame.r0
            rem_b = 0
            while rem_b <u 20 do
                mem64[a0 + rem_b * 8] = t0
                rem_b += 1
            end
            addr_stack @a0, frame.r1
            rem_b = 0
            while rem_b <u 20 do
                mem64[a0 + rem_b * 8] = t0
                rem_b += 1
            end
            cur_b = 0
            bit_v = 0
        end
        ret
    end

// ---- ge_tobytes(out32: *u8, p: *const GeExt) ----
// RFC 8032 §5.1.2 point encoding: y = Y/Z, x = X/Z, out[31] |= (x & 1) << 7.
align 16
ge_tobytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let out_s @ abi.s0, p_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(recip: fe.Fe25519, fx: fe.Fe25519, fy: fe.Fe25519), align 16
            out_s = a0
            p_s = a1

            // recip = 1 / p.z
            addr_stack @a0, frame.recip
            a1 = p_s
            a1 += GeExt.z
            invoke fe.fe_invert

            // fx = p.x * recip
            addr_stack @a0, frame.fx
            a1 = p_s
            addr_stack @a2, frame.recip
            invoke fe.fe_mul

            // fy = p.y * recip
            addr_stack @a0, frame.fy
            a1 = p_s
            a1 += GeExt.y
            addr_stack @a2, frame.recip
            invoke fe.fe_mul

            // Encode y
            a0 = out_s
            addr_stack @a1, frame.fy
            invoke fe.fe_tobytes

            // Sign bit of x into bit 255
            addr_stack @a0, frame.fx
            invoke fe.fe_isnegative
            rv <<= 7
            t0 = mem8[out_s + 31]
            t0 |= rv
            mem8[out_s + 31] = t0
        end
        ret
    end

// ---- ge_frombytes(out: *GeExt, in32: *const u8): bool ----
// RFC 8032 §5.1.3 strict point decoding. Rejects y >= p, off-curve points, and x=0 with sign=1.
align 16
ge_frombytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let out_s @ abi.s0, in_s @ abi.s1, x_sign @ abi.s2, ok_s @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fy: fe.Fe25519, fy2: fe.Fe25519, fu: fe.Fe25519, fv: fe.Fe25519, ft1: fe.Fe25519, ft2: fe.Fe25519, fx: fe.Fe25519, canon: u8[32]), align 16
            out_s = a0
            in_s = a1
            ok_s = 0

            // Extract x_0 = bit 255
            x_sign = mem8[in_s + 31]
            x_sign >>= 7
            x_sign &= 1

            // Decode y (fe_frombytes clears bit 255) and verify canonical y < p:
            // fe_tobytes(y) must equal (in32 with bit 255 cleared).
            addr_stack @a0, frame.fy
            a1 = in_s
            invoke fe.fe_frombytes

            addr_stack @a0, frame.canon
            addr_stack @a1, frame.fy
            invoke fe.fe_tobytes

            // Compare canon[0..3] with in_s[0..3] (with bit 63 of word 3 cleared)
            t0 = mem64[stack + frame.canon + 0]
            t1 = mem64[in_s + 0]
            a2 = t0
            a2 ~= t1

            t0 = mem64[stack + frame.canon + 8]
            t1 = mem64[in_s + 8]
            t0 ~= t1
            a2 |= t0

            t0 = mem64[stack + frame.canon + 16]
            t1 = mem64[in_s + 16]
            t0 ~= t1
            a2 |= t0

            t0 = mem64[stack + frame.canon + 24]
            t1 = mem64[in_s + 24]
            // Clear bit 63 of t1 (x_0 sign bit)
            t1 <<= 1
            t1 >>= 1
            t0 ~= t1
            a2 |= t0

            if a2 == 0 then
                // y2 = y^2
                addr_stack @a0, frame.fy2
                addr_stack @a1, frame.fy
                invoke fe.fe_sq

                // u = y^2 - 1 (ft1 = 1)
                addr_stack @a0, frame.ft1
                invoke fe.fe_one

                addr_stack @a0, frame.fu
                addr_stack @a1, frame.fy2
                addr_stack @a2, frame.ft1
                invoke fe.fe_sub

                // v = d * y^2 + 1
                addr_stack @a0, frame.fv
                addr_stack @a1, frame.fy2
                if_arch aarch64
                    addr @a2, ed25519_d
                elseif_arch x86
                    lea @a2, [rel ed25519_d]
                end
                invoke fe.fe_mul

                addr_stack @a0, frame.fv
                addr_stack @a1, frame.fv
                addr_stack @a2, frame.ft1
                invoke fe.fe_add

                // ft1 = v^2; ft2 = v^3; ft2 = u * v^3 (uv3)
                addr_stack @a0, frame.ft1
                addr_stack @a1, frame.fv
                invoke fe.fe_sq

                addr_stack @a0, frame.ft2
                addr_stack @a1, frame.ft1
                addr_stack @a2, frame.fv
                invoke fe.fe_mul

                addr_stack @a0, frame.ft2
                addr_stack @a1, frame.fu
                addr_stack @a2, frame.ft2
                invoke fe.fe_mul

                // ft1 = v^4; fx = u * v^7 = uv3 * v^4
                addr_stack @a0, frame.ft1
                addr_stack @a1, frame.ft1
                invoke fe.fe_sq

                addr_stack @a0, frame.fx
                addr_stack @a1, frame.ft2
                addr_stack @a2, frame.ft1
                invoke fe.fe_mul

                // fx = (u * v^7)^((p-5)/8) * (u * v^3)
                addr_stack @a0, frame.fx
                addr_stack @a1, frame.fx
                invoke fe.fe_pow22523

                addr_stack @a0, frame.fx
                addr_stack @a1, frame.fx
                addr_stack @a2, frame.ft2
                invoke fe.fe_mul

                // ft1 = v * x^2
                addr_stack @a0, frame.ft1
                addr_stack @a1, frame.fx
                invoke fe.fe_sq

                addr_stack @a0, frame.ft1
                addr_stack @a1, frame.fv
                addr_stack @a2, frame.ft1
                invoke fe.fe_mul

                // Check v * x^2 == u
                addr_stack @a0, frame.ft2
                addr_stack @a1, frame.ft1
                addr_stack @a2, frame.fu
                invoke fe.fe_sub

                addr_stack @a0, frame.ft2
                invoke fe.fe_iszero
                if rv == 1 then
                    ok_s = 1
                else
                    // Check v * x^2 == -u => multiply x by sqrt(-1)
                    addr_stack @a0, frame.ft2
                    addr_stack @a1, frame.ft1
                    addr_stack @a2, frame.fu
                    invoke fe.fe_add

                    addr_stack @a0, frame.ft2
                    invoke fe.fe_iszero
                    if rv == 1 then
                        addr_stack @a0, frame.fx
                        addr_stack @a1, frame.fx
                        if_arch aarch64
                            addr @a2, ed25519_sqrtm1
                        elseif_arch x86
                            lea @a2, [rel ed25519_sqrtm1]
                        end
                        invoke fe.fe_mul
                        ok_s = 1
                    end
                end

                if ok_s == 1 then
                    // RFC 8032 §5.1.3: if x == 0 and x_sign == 1, decoding fails
                    addr_stack @a0, frame.fx
                    invoke fe.fe_iszero
                    if rv == 1 then
                        if x_sign == 1 then
                            ok_s = 0
                        end
                    end
                end

                if ok_s == 1 then
                    // Adjust sign of x to match x_sign
                    addr_stack @a0, frame.fx
                    invoke fe.fe_isnegative
                    if rv ~= x_sign then
                        addr_stack @a0, frame.fx
                        addr_stack @a1, frame.fx
                        invoke fe.fe_neg
                    end

                    // out = (fx, fy, 1, fx * fy)
                    a0 = out_s
                    addr_stack @a1, frame.fx
                    invoke fe.fe_copy

                    a0 = out_s
                    a0 += GeExt.y
                    addr_stack @a1, frame.fy
                    invoke fe.fe_copy

                    a0 = out_s
                    a0 += GeExt.z
                    invoke fe.fe_one

                    a0 = out_s
                    a0 += GeExt.t
                    addr_stack @a1, frame.fx
                    addr_stack @a2, frame.fy
                    invoke fe.fe_mul
                end
            end

            rv = ok_s
        end
        ret
    end

// ============================================================================
// Public RFC 8032 Ed25519 Functions
// ============================================================================

// ---- RFC 8032 §5.1.5: ed25519_pubkey(pub32: *u8, seed32: *const u8) ----
align 16
ed25519_pubkey:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0
        let pub_s @ abi.s0, idx @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, locals(h: u8[64], pt_a: GeExt), align 16
            pub_s = a0

            // h = SHA-512(seed32)
            a0 = a1
            a1 = 32
            addr_stack @a2, frame.h
            invoke s512.sha512_hash

            // Clamp low 32 bytes: h[0] &= 248; h[31] &= 63; h[31] |= 64
            t0 = mem8[stack + frame.h + 0]
            t0 &= 248
            mem8[stack + frame.h + 0] = t0

            t0 = mem8[stack + frame.h + 31]
            t0 &= 63
            t0 |= 64
            mem8[stack + frame.h + 31] = t0

            // A = [a]B
            addr_stack @a0, frame.pt_a
            addr_stack @a1, frame.h
            if_arch aarch64
                addr @a2, ed25519_basepoint
            elseif_arch x86
                lea @a2, [rel ed25519_basepoint]
            end
            invoke ge_scalarmult

            // Encode A -> pub32
            a0 = pub_s
            addr_stack @a1, frame.pt_a
            invoke ge_tobytes

            // Scrub stack secrets: h (8 qwords) and pt_a (20 qwords)
            t0 = 0
            addr_stack @a0, frame.h
            idx = 0
            while idx <u 8 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
            addr_stack @a0, frame.pt_a
            idx = 0
            while idx <u 20 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
        end
        ret
    end

// ---- RFC 8032 §5.1.6: ed25519_sign(sig64: *u8, msg: *const u8, msg_len: usize, seed32: *const u8, pub32: *const u8) ----
align 16
ed25519_sign:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0
        let sig_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2, pub_s @ abi.s3, idx @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h: u8[64], ctx: u8[216], hash64: u8[64], r: u8[32], k: u8[32], pt_r: GeExt), align 16
            sig_s = a0
            msg_s = a1
            mlen_s = a2
            pub_s = a4

            // 1. h = SHA-512(seed32); a = clamped h[0..32], prefix = h[32..64]
            a0 = a3
            a1 = 32
            addr_stack @a2, frame.h
            invoke s512.sha512_hash

            t0 = mem8[stack + frame.h + 0]
            t0 &= 248
            mem8[stack + frame.h + 0] = t0

            t0 = mem8[stack + frame.h + 31]
            t0 &= 63
            t0 |= 64
            mem8[stack + frame.h + 31] = t0

            // 2. r = SHA-512(prefix || msg) mod L
            addr_stack @a0, frame.ctx
            invoke s512.sha512_init

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.h + 32
            a2 = 32
            invoke s512.sha512_update

            addr_stack @a0, frame.ctx
            a1 = msg_s
            a2 = mlen_s
            invoke s512.sha512_update

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.hash64
            invoke s512.sha512_final

            addr_stack @a0, frame.r
            addr_stack @a1, frame.hash64
            invoke sc_reduce

            // 3. R = [r]B; encode R into sig64[0..32]
            addr_stack @a0, frame.pt_r
            addr_stack @a1, frame.r
            if_arch aarch64
                addr @a2, ed25519_basepoint
            elseif_arch x86
                lea @a2, [rel ed25519_basepoint]
            end
            invoke ge_scalarmult

            a0 = sig_s
            addr_stack @a1, frame.pt_r
            invoke ge_tobytes

            // 4. k = SHA-512(R || pub32 || msg) mod L
            addr_stack @a0, frame.ctx
            invoke s512.sha512_init

            addr_stack @a0, frame.ctx
            a1 = sig_s
            a2 = 32
            invoke s512.sha512_update

            addr_stack @a0, frame.ctx
            a1 = pub_s
            a2 = 32
            invoke s512.sha512_update

            addr_stack @a0, frame.ctx
            a1 = msg_s
            a2 = mlen_s
            invoke s512.sha512_update

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.hash64
            invoke s512.sha512_final

            addr_stack @a0, frame.k
            addr_stack @a1, frame.hash64
            invoke sc_reduce

            // 5. S = (k * a + r) mod L -> sig64[32..64]
            a0 = sig_s
            a0 += 32
            addr_stack @a1, frame.k
            addr_stack @a2, frame.h
            addr_stack @a3, frame.r
            invoke sc_muladd

            // 6. Scrub all stack secrets: h(8), ctx(27), hash64(8), r(4), k(4), pt_r(20) qwords
            t0 = 0
            addr_stack @a0, frame.h
            idx = 0
            while idx <u 8 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
            addr_stack @a0, frame.ctx
            idx = 0
            while idx <u 27 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
            addr_stack @a0, frame.hash64
            idx = 0
            while idx <u 8 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
            addr_stack @a0, frame.r
            idx = 0
            while idx <u 4 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
            addr_stack @a0, frame.k
            idx = 0
            while idx <u 4 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
            addr_stack @a0, frame.pt_r
            idx = 0
            while idx <u 20 do
                mem64[a0 + idx * 8] = t0
                idx += 1
            end
        end
        ret
    end

// ---- RFC 8032 §5.1.7: ed25519_verify(sig64: *const u8, msg: *const u8, msg_len: usize, pub32: *const u8): bool ----
align 16
ed25519_verify:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let sig_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2, pub_s @ abi.s3, ok_s @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[216], hash64: u8[64], k: u8[32], pt_a: GeExt, pt_sb: GeExt, pt_ka: GeExt, enc_r: u8[32]), align 16
            sig_s = a0
            msg_s = a1
            mlen_s = a2
            pub_s = a3
            ok_s = 0

            // 1. Canonical scalar check: reject S >= L (prevents signature malleability)
            a0 = sig_s
            a0 += 32
            invoke sc_is_canonical
            if rv == 1 then
                // 2. Decode public key A (rejects y >= p and off-curve points)
                addr_stack @a0, frame.pt_a
                a1 = pub_s
                invoke ge_frombytes
                if rv == 1 then
                    // 3. Validate R = sig64[0..32] is a canonical valid point on curve
                    addr_stack @a0, frame.pt_sb
                    a1 = sig_s
                    invoke ge_frombytes
                    if rv == 1 then
                        // 4. k = SHA-512(R_bytes || pub32 || msg) mod L
                        addr_stack @a0, frame.ctx
                        invoke s512.sha512_init

                        addr_stack @a0, frame.ctx
                        a1 = sig_s
                        a2 = 32
                        invoke s512.sha512_update

                        addr_stack @a0, frame.ctx
                        a1 = pub_s
                        a2 = 32
                        invoke s512.sha512_update

                        addr_stack @a0, frame.ctx
                        a1 = msg_s
                        a2 = mlen_s
                        invoke s512.sha512_update

                        addr_stack @a0, frame.ctx
                        addr_stack @a1, frame.hash64
                        invoke s512.sha512_final

                        addr_stack @a0, frame.k
                        addr_stack @a1, frame.hash64
                        invoke sc_reduce

                        // 5. Compute [S]B and [-k]A, then check enc([S]B + [-k]A) == R_bytes
                        addr_stack @a0, frame.pt_sb
                        a1 = sig_s
                        a1 += 32
                        if_arch aarch64
                            addr @a2, ed25519_basepoint
                        elseif_arch x86
                            lea @a2, [rel ed25519_basepoint]
                        end
                        invoke ge_scalarmult

                        addr_stack @a0, frame.pt_ka
                        addr_stack @a1, frame.k
                        addr_stack @a2, frame.pt_a
                        invoke ge_scalarmult

                        addr_stack @a0, frame.pt_ka
                        addr_stack @a1, frame.pt_ka
                        invoke ge_neg

                        addr_stack @a0, frame.pt_sb
                        addr_stack @a1, frame.pt_sb
                        addr_stack @a2, frame.pt_ka
                        invoke ge_add

                        addr_stack @a0, frame.enc_r
                        addr_stack @a1, frame.pt_sb
                        invoke ge_tobytes

                        // Constant-time 32-byte comparison: enc_r == sig64[0..32]
                        t0 = mem64[stack + frame.enc_r + 0]
                        t1 = mem64[sig_s + 0]
                        a2 = t0
                        a2 ~= t1

                        t0 = mem64[stack + frame.enc_r + 8]
                        t1 = mem64[sig_s + 8]
                        t0 ~= t1
                        a2 |= t0

                        t0 = mem64[stack + frame.enc_r + 16]
                        t1 = mem64[sig_s + 16]
                        t0 ~= t1
                        a2 |= t0

                        t0 = mem64[stack + frame.enc_r + 24]
                        t1 = mem64[sig_s + 24]
                        t0 ~= t1
                        a2 |= t0

                        // Constant-time (a2 == 0) ? 1 : 0
                        t0 = a2
                        t0 = -t0
                        a2 |= t0
                        a2 >>= 63
                        a2 ~= 1
                        ok_s = a2
                    end
                end
            end

            rv = ok_s
        end
        ret
    end

end
