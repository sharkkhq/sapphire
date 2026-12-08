// std/crypto/argon2.asm — Layer 1: Dual-Arch RFC 9106 Argon2id / Argon2i / Argon2d KDF
// Dependencies: Layer 1 only (std/crypto/blake2b.asm). Zero OS, zero libc, zero hidden heap!
// Caller supplies working memory buffer (>= 4 * lanes * floor(m_cost / (4 * lanes)) * 1024 bytes).
// Supports both x86-64 (SysV AMD64) and AArch64 (AAPCS64, preserves x18).
// All routines are contract-verified by kyogre advise --contracts.

// ============================================================================
// Layer 0: Shared RFC 9106 Constants & Parameter Struct (dual-arch)
// ============================================================================
ARGON2_D       = 0
ARGON2_I       = 1
ARGON2_ID      = 2
ARGON2_VERSION = 0x13
ARGON2_BLOCK_B = 1024

struct Argon2Params
    pwd:        u64             // +0   password bytes
    pwd_len:    u32             // +8
    salt_len:   u32             // +12
    salt:       u64             // +16  salt bytes
    secret:     u64             // +24  optional secret key (0 if secret_len==0)
    secret_len: u32             // +32
    ad_len:     u32             // +36
    ad:         u64             // +40  optional associated data (0 if ad_len==0)
    out:        u64             // +48  output tag buffer
    out_len:    u32             // +56  tag length (>= 4)
    t_cost:     u32             // +60  time cost / passes (>= 1)
    m_cost:     u32             // +64  memory cost in KiB (>= 8 * lanes)
    lanes:      u32             // +68  parallelism p (>= 1)
    type:       u32             // +72  ARGON2_D (0), ARGON2_I (1), ARGON2_ID (2)
    pad0:       u32             // +76
end
assert Argon2Params.SIZE == 80

if_arch x86
    bits 64
end

import "blake2b.asm" as b2b

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract argon2_gb
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract argon2_p
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract argon2_compress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 2240
    stack_net 0
end

contract argon2_hprime
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end

contract hash
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 6144
    stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

// argon2_gb(arg0=&a, arg1=&b, arg2=&c, arg3=&d)
// RFC 9106 Section 3.5 G_B mixing with 2 * lo32(x) * lo32(y) multiplication.
align 16
argon2_gb:
    do
        let pa @ abi.arg0, pb @ abi.arg1, pc @ abi.arg2, pd @ abi.arg3
        let av @ abi.arg4, bv @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1

        // 1. a = a + b + 2 * lo32(a) * lo32(b)
        av = mem64[pa]
        bv = mem64[pb]
        t0:32 = av:32
        t1:32 = bv:32
        t0 *= t1
        t0 <<= 1
        av += bv
        av += t0
        mem64[pa] = av

        // 2. d = rotr(d ^ a, 32)
        t0 = mem64[pd]
        t0 ~= av
        if_arch aarch64
            ror @t0, @t0, 32
        elseif_arch x86
            ror @t0, 32
        end
        mem64[pd] = t0

        // 3. c = c + d + 2 * lo32(c) * lo32(d)  (t0 = d)
        av = mem64[pc]
        t1:32 = av:32
        av += t0
        t0:32 = t0:32
        t0 *= t1
        t0 <<= 1
        av += t0
        mem64[pc] = av

        // 4. b = rotr(b ^ c, 24)  (av = c, bv = b)
        bv ~= av
        if_arch aarch64
            ror @bv, @bv, 24
        elseif_arch x86
            ror @bv, 24
        end

        // 5. a = a + b + 2 * lo32(a) * lo32(b)  (bv = b)
        av = mem64[pa]
        t0:32 = av:32
        t1:32 = bv:32
        t0 *= t1
        t0 <<= 1
        av += bv
        av += t0
        mem64[pa] = av

        // 6. d = rotr(d ^ a, 16)
        t0 = mem64[pd]
        t0 ~= av
        if_arch aarch64
            ror @t0, @t0, 16
        elseif_arch x86
            ror @t0, 16
        end
        mem64[pd] = t0

        // 7. c = c + d + 2 * lo32(c) * lo32(d)  (t0 = d)
        av = mem64[pc]
        t1:32 = av:32
        av += t0
        t0:32 = t0:32
        t0 *= t1
        t0 <<= 1
        av += t0
        mem64[pc] = av

        // 8. b = rotr(b ^ c, 63)  (av = c, bv = b)
        bv ~= av
        if_arch aarch64
            ror @bv, @bv, 63
        elseif_arch x86
            ror @bv, 63
        end
        mem64[pb] = bv
        ret
    end

// argon2_p(arg0=u64* base, arg1=stride_bytes_between_pairs)
// Applies RFC 9106 permutation P to 8 pairs of u64s:
//   pair k (k=0..7) is at (base + k*stride + 0, base + k*stride + 8) -> v[2k], v[2k+1].
//   For a row:    base = &Z[16*row],   stride = 16  (contiguous 16 u64s)
//   For a column: base = &Z[2*col],    stride = 128 (strided across 8 rows)
align 16
argon2_p:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0
        let p0 @ abi.s0, st @ abi.s1, p2 @ abi.s2, p4 @ abi.s3, p6 @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            p0 = a0
            st = a1
            t0 = st
            t0 <<= 1                    // 2 * stride
            p2 = p0
            p2 += t0
            p4 = p2
            p4 += t0
            p6 = p4
            p6 += t0

            // Column G_B calls:
            // (0,4,8,12) = (p0+0, p2+0, p4+0, p6+0)
            a0 = p0
            a1 = p2
            a2 = p4
            a3 = p6
            invoke argon2_gb

            // (1,5,9,13) = (p0+8, p2+8, p4+8, p6+8)
            a0 = p0
            a0 += 8
            a1 = p2
            a1 += 8
            a2 = p4
            a2 += 8
            a3 = p6
            a3 += 8
            invoke argon2_gb

            // (2,6,10,14) = (p0+s+0, p2+s+0, p4+s+0, p6+s+0)
            a0 = p0
            a0 += st
            a1 = p2
            a1 += st
            a2 = p4
            a2 += st
            a3 = p6
            a3 += st
            invoke argon2_gb

            // (3,7,11,15) = (p0+s+8, p2+s+8, p4+s+8, p6+s+8)
            a0 = p0
            a0 += st
            a0 += 8
            a1 = p2
            a1 += st
            a1 += 8
            a2 = p4
            a2 += st
            a2 += 8
            a3 = p6
            a3 += st
            a3 += 8
            invoke argon2_gb

            // Diagonal G_B calls:
            // (0,5,10,15) = (p0+0, p2+8, p4+s+0, p6+s+8)
            a0 = p0
            a1 = p2
            a1 += 8
            a2 = p4
            a2 += st
            a3 = p6
            a3 += st
            a3 += 8
            invoke argon2_gb

            // (1,6,11,12) = (p0+8, p2+s+0, p4+s+8, p6+0)
            a0 = p0
            a0 += 8
            a1 = p2
            a1 += st
            a2 = p4
            a2 += st
            a2 += 8
            a3 = p6
            invoke argon2_gb

            // (2,7,8,13) = (p0+s+0, p2+s+8, p4+0, p6+8)
            a0 = p0
            a0 += st
            a1 = p2
            a1 += st
            a1 += 8
            a2 = p4
            a3 = p6
            a3 += 8
            invoke argon2_gb

            // (3,4,9,14) = (p0+s+8, p2+0, p4+8, p6+s+0)
            a0 = p0
            a0 += st
            a0 += 8
            a1 = p2
            a2 = p4
            a2 += 8
            a3 = p6
            a3 += st
            invoke argon2_gb
        end
        ret
    end

// argon2_compress(arg0=u64[128]* dst, arg1=u64[128]* x_blk, arg2=u64[128]* y_blk, arg3=xor_into_dst)
// Computes G(X, Y) = P_col(P_row(X ^ Y)) ^ (X ^ Y); stores or XORs into dst.
align 16
argon2_compress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let dst_p @ abi.s0, xflag @ abi.s1, r_p @ abi.s2, z_p @ abi.s3, idx @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r_blk: u64[128], z_blk: u64[128]), align 16
            dst_p = a0
            xflag:32 = a3:32
            addr_stack @r_p, frame.r_blk
            addr_stack @z_p, frame.z_blk

            // R = X ^ Y, Z = R (128 u64s)
            idx = 0
            while idx <u 1024 do
                t0 = mem64[a1 + idx]
                t1 = mem64[a2 + idx]
                t0 ~= t1
                mem64[r_p + idx] = t0
                mem64[z_p + idx] = t0
                idx += 8
            end

            // Apply P to all 8 rows (stride = 16B)
            idx = 0
            while idx <u 1024 do
                a0 = z_p
                a0 += idx
                a1 = 16
                invoke argon2_p
                idx += 128
            end

            // Apply P to all 8 columns (stride = 128B)
            idx = 0
            while idx <u 128 do
                a0 = z_p
                a0 += idx
                a1 = 128
                invoke argon2_p
                idx += 16
            end

            // dst[i] = (xor_flag ? dst[i] : 0) ^ Z[i] ^ R[i]
            idx = 0
            if xflag == 0 then
                while idx <u 1024 do
                    t0 = mem64[z_p + idx]
                    t1 = mem64[r_p + idx]
                    t0 ~= t1
                    mem64[dst_p + idx] = t0
                    idx += 8
                end
            else
                while idx <u 1024 do
                    t0 = mem64[z_p + idx]
                    t1 = mem64[r_p + idx]
                    t0 ~= t1
                    t1 = mem64[dst_p + idx]
                    t0 ~= t1
                    mem64[dst_p + idx] = t0
                    idx += 8
                end
            end
        end
        ret
    end

// argon2_hprime(arg0=u8* out, arg1=out_len, arg2=const u8* in, arg3=in_len) -> ret0=1/0
// RFC 9106 Section 3.3 variable-length hash H'(in, out_len).
align 16
argon2_hprime:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let out_p @ abi.s0, rem @ abi.s1, in_p @ abi.s2, in_len @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ctx: b2b.Blake2bCtx, vbuf: u8[64], le_tau: u32, pad0: u32), align 16
            out_p = a0
            rem:32 = a1:32
            in_p = a2
            in_len:32 = a3:32
            if rem == 0 then
                rv = 0
                goto .done
            end
            mem32[stack + frame.le_tau] = rem:32

            if rem <=u 64 then
                // Short H': BLAKE2b-tau(LE32(tau) || in)
                addr_stack @a0, frame.ctx
                a1 = rem
                a2 = 0
                a3 = 0
                invoke b2b.init
                if rv == 0 then
                    goto .done
                end
                addr_stack @a0, frame.ctx
                addr_stack @a1, frame.le_tau
                a2 = 4
                invoke b2b.update
                addr_stack @a0, frame.ctx
                a1 = in_p
                a2 = in_len
                invoke b2b.update
                addr_stack @a0, frame.ctx
                a1 = out_p
                invoke b2b.finish
                rv = 1
                goto .done
            end

            // Long H': V_1 = BLAKE2b-64(LE32(tau) || in)
            addr_stack @a0, frame.ctx
            a1 = 64
            a2 = 0
            a3 = 0
            invoke b2b.init
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.le_tau
            a2 = 4
            invoke b2b.update
            addr_stack @a0, frame.ctx
            a1 = in_p
            a2 = in_len
            invoke b2b.update
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.vbuf
            invoke b2b.finish

            // Emit first 32 bytes of V_1
            t0 = mem64[stack + frame.vbuf + 0]
            mem64[out_p + 0] = t0
            t0 = mem64[stack + frame.vbuf + 8]
            mem64[out_p + 8] = t0
            t0 = mem64[stack + frame.vbuf + 16]
            mem64[out_p + 16] = t0
            t0 = mem64[stack + frame.vbuf + 24]
            mem64[out_p + 24] = t0
            out_p += 32
            rem -= 32

            while rem >u 64 do
                addr_stack @a0, frame.vbuf
                a1 = 64
                addr_stack @a2, frame.vbuf
                a3 = 64
                invoke b2b.hash
                t0 = mem64[stack + frame.vbuf + 0]
                mem64[out_p + 0] = t0
                t0 = mem64[stack + frame.vbuf + 8]
                mem64[out_p + 8] = t0
                t0 = mem64[stack + frame.vbuf + 16]
                mem64[out_p + 16] = t0
                t0 = mem64[stack + frame.vbuf + 24]
                mem64[out_p + 24] = t0
                out_p += 32
                rem -= 32
            end

            addr_stack @a0, frame.vbuf
            a1 = 64
            a2 = out_p
            a3 = rem
            invoke b2b.hash
            rv = 1
        .done:
        end
        ret
    end

// hash(arg0=Argon2Params*, arg1=u8* work_mem, arg2=work_bytes) -> ret0=1 ok / 0 err
// Full RFC 9106 Argon2id / Argon2i / Argon2d (v0x13) password hashing & KDF.
align 16
hash:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let par_s @ abi.s0, mem_s @ abi.s1, k_i @ abi.s2, cur_v @ abi.s3, ref_l @ abi.s4, cur_p @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ctx: b2b.Blake2bCtx, h0: u8[72], zero_blk: u64[128], inp_blk: u64[128], addr_blk: u64[128], prev_p: u64, m_prime: u32, lane_len: u32, seg_len: u32, pass_i: u32, slice_i: u32, lane_i: u32, idx_i: u32, addr_ctr: u32, data_indep: u32, tmp32: u32), align 16
            if a0 == 0 then
                rv = 0
                goto .done
            end
            if a1 == 0 then
                rv = 0
                goto .done
            end
            par_s = a0
            mem_s = a1
            k_i = a2                    // work_bytes

            // Validate parameters: t>=1, p>=1, m>=8*p, out_len>=4, type<=2
            t0 = mem32[par_s + Argon2Params.t_cost]
            if t0 == 0 then
                rv = 0
                goto .done
            end
            t1 = mem32[par_s + Argon2Params.lanes]
            if t1 == 0 then
                rv = 0
                goto .done
            end
            a0 = mem32[par_s + Argon2Params.m_cost]
            a1 = t1
            a1 <<= 3                    // 8 * lanes
            if a0 <u a1 then
                rv = 0
                goto .done
            end
            a3 = mem32[par_s + Argon2Params.out_len]
            if a3 <u 4 then
                rv = 0
                goto .done
            end
            a3 = mem32[par_s + Argon2Params.type]
            if a3 >u 2 then
                rv = 0
                goto .done
            end

            // seg_len = m_cost / (4 * lanes); lane_len = 4 * seg_len; m_prime = lane_len * lanes
            t0 = a0                     // m_cost
            t1 <<= 2                    // 4 * lanes
            if_arch aarch64
                udiv @a0, @t0, @t1
            elseif_arch x86
                mov rax, @t0
                xor edx, edx
                div @t1
                mov @a0, rax
            end
            if a0 <u 2 then
                rv = 0
                goto .done
            end
            mem32[stack + frame.seg_len] = a0:32
            a0 <<= 2                    // lane_len
            mem32[stack + frame.lane_len] = a0:32
            t1 = mem32[par_s + Argon2Params.lanes]
            a0 *= t1                    // m_prime
            mem32[stack + frame.m_prime] = a0:32

            // Verify caller work_bytes >= m_prime * 1024
            a0 <<= 10
            if k_i <u a0 then
                rv = 0
                goto .done
            end

            // 1. Compute H_0 (64 bytes) via streaming BLAKE2b-64
            addr_stack @a0, frame.ctx
            a1 = 64
            a2 = 0
            a3 = 0
            invoke b2b.init

            // Feed 6 u32 header words: lanes, out_len, m_cost, t_cost, version(0x13), type
            t0 = mem32[par_s + Argon2Params.lanes]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update

            t0 = mem32[par_s + Argon2Params.out_len]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update

            t0 = mem32[par_s + Argon2Params.m_cost]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update

            t0 = mem32[par_s + Argon2Params.t_cost]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update

            t0 = ARGON2_VERSION
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update

            t0 = mem32[par_s + Argon2Params.type]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update

            // LE32(pwd_len) || pwd
            t0 = mem32[par_s + Argon2Params.pwd_len]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update
            a2 = mem32[par_s + Argon2Params.pwd_len]
            if a2 ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = mem64[par_s + Argon2Params.pwd]
                invoke b2b.update
            end

            // LE32(salt_len) || salt
            t0 = mem32[par_s + Argon2Params.salt_len]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update
            a2 = mem32[par_s + Argon2Params.salt_len]
            if a2 ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = mem64[par_s + Argon2Params.salt]
                invoke b2b.update
            end

            // LE32(secret_len) || secret
            t0 = mem32[par_s + Argon2Params.secret_len]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update
            a2 = mem32[par_s + Argon2Params.secret_len]
            if a2 ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = mem64[par_s + Argon2Params.secret]
                invoke b2b.update
            end

            // LE32(ad_len) || ad
            t0 = mem32[par_s + Argon2Params.ad_len]
            mem32[stack + frame.tmp32] = t0:32
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.tmp32
            a2 = 4
            invoke b2b.update
            a2 = mem32[par_s + Argon2Params.ad_len]
            if a2 ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = mem64[par_s + Argon2Params.ad]
                invoke b2b.update
            end

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.h0
            invoke b2b.finish

            // 2. Fill initial blocks B[lane][0] and B[lane][1] for lane = 0..p-1
            k_i = 0
            ref_l = mem32[par_s + Argon2Params.lanes]
            while k_i <u ref_l do
                t0 = mem32[stack + frame.lane_len]
                t0 *= k_i
                t0 <<= 10
                cur_v = mem_s
                cur_v += t0             // &B[lane][0]

                t0 = 0
                mem32[stack + frame.h0 + 64] = t0:32
                mem32[stack + frame.h0 + 68] = k_i:32
                a0 = cur_v
                a1 = 1024
                addr_stack @a2, frame.h0
                a3 = 72
                invoke argon2_hprime

                t0 = 1
                mem32[stack + frame.h0 + 64] = t0:32
                mem32[stack + frame.h0 + 68] = k_i:32
                a0 = cur_v
                a0 += 1024
                a1 = 1024
                addr_stack @a2, frame.h0
                a3 = 72
                invoke argon2_hprime

                k_i += 1
            end

            // Zero zero_blk[128] once for Argon2i/id address block generation
            addr_stack @a0, frame.zero_blk
            t0 = 0
            t1 = 0
            while t1 <u 1024 do
                mem64[a0 + t1] = t0
                t1 += 8
            end

            // 3. Main RFC 9106 Segment Loop: pass=0..t-1, slice=0..3, lane=0..p-1
            t0 = 0
            mem32[stack + frame.pass_i] = t0:32
            repeat
                t0 = 0
                mem32[stack + frame.slice_i] = t0:32
                repeat
                    t0 = 0
                    mem32[stack + frame.lane_i] = t0:32
                    repeat
                        // Determine data_indep: 1 if Argon2i, OR (Argon2id && pass==0 && slice<2)
                        a0 = 0
                        t0 = mem32[par_s + Argon2Params.type]
                        if t0 == ARGON2_I then
                            a0 = 1
                        else
                            if t0 == ARGON2_ID then
                                t0 = mem32[stack + frame.pass_i]
                                if t0 == 0 then
                                    t1 = mem32[stack + frame.slice_i]
                                    if t1 <u 2 then
                                        a0 = 1
                                    end
                                end
                            end
                        end
                        mem32[stack + frame.data_indep] = a0:32
                        t0 = 0
                        mem32[stack + frame.addr_ctr] = t0:32

                        // Starting index inside slice: 2 if pass==0 && slice==0, else 0
                        a1 = 0
                        t0 = mem32[stack + frame.pass_i]
                        if t0 == 0 then
                            t1 = mem32[stack + frame.slice_i]
                            if t1 == 0 then
                                a1 = 2
                            end
                        end
                        mem32[stack + frame.idx_i] = a1:32

                        // If data_indep, prepare inp_blk header [pass, lane, slice, m', t, type]
                        if a0 ~= 0 then
                            addr_stack @a1, frame.inp_blk
                            t0 = 0
                            t1 = 0
                            while t1 <u 1024 do
                                mem64[a1 + t1] = t0
                                t1 += 8
                            end
                            t0 = mem32[stack + frame.pass_i]
                            mem64[a1 + 0] = t0
                            t0 = mem32[stack + frame.lane_i]
                            mem64[a1 + 8] = t0
                            t0 = mem32[stack + frame.slice_i]
                            mem64[a1 + 16] = t0
                            t0 = mem32[stack + frame.m_prime]
                            mem64[a1 + 24] = t0
                            t0 = mem32[par_s + Argon2Params.t_cost]
                            mem64[a1 + 32] = t0
                            t0 = mem32[par_s + Argon2Params.type]
                            mem64[a1 + 40] = t0

                            // Generate first address block if pass==0 && slice==0 (idx starts at 2)
                            t0 = mem32[stack + frame.pass_i]
                            if t0 == 0 then
                                t1 = mem32[stack + frame.slice_i]
                                if t1 == 0 then
                                    t0 = 1
                                    mem32[stack + frame.addr_ctr] = t0:32
                                    mem64[a1 + 48] = t0
                                    addr_stack @a0, frame.addr_blk
                                    addr_stack @a1, frame.zero_blk
                                    addr_stack @a2, frame.inp_blk
                                    a3 = 0
                                    invoke argon2_compress
                                    addr_stack @a0, frame.addr_blk
                                    addr_stack @a1, frame.zero_blk
                                    addr_stack @a2, frame.addr_blk
                                    a3 = 0
                                    invoke argon2_compress
                                end
                            end
                        end

                        // Inner block loop: idx = idx_i .. seg_len - 1
                        k_i = mem32[stack + frame.idx_i]
                        t0 = mem32[stack + frame.seg_len]
                        while k_i <u t0 do
                            // cur_off = slice * seg_len + idx; prev_off = (cur_off == 0) ? (lane_len - 1) : (cur_off - 1)
                            cur_v = mem32[stack + frame.slice_i]
                            cur_v *= t0
                            cur_v += k_i                // cur_off
                            if cur_v == 0 then
                                ref_l = mem32[stack + frame.lane_len]
                                ref_l -= 1
                            else
                                ref_l = cur_v
                                ref_l -= 1
                            end

                            // Compute &B[lane][cur_off] in cur_p and &B[lane][prev_off] in frame.prev_p
                            t0 = mem32[stack + frame.lane_i]
                            t1 = mem32[stack + frame.lane_len]
                            t0 *= t1                    // lane_base_blk
                            t1 = t0
                            t1 += cur_v
                            t1 <<= 10
                            cur_p = mem_s
                            cur_p += t1                 // &B[lane][cur_off]

                            t0 += ref_l
                            t0 <<= 10
                            t0 += mem_s
                            mem64[stack + frame.prev_p] = t0

                            // Obtain pseudo-random (J1=cur_v, J2=t0)
                            t1 = mem32[stack + frame.data_indep]
                            if t1 ~= 0 then
                                t0 = k_i
                                t0 &= 127
                                if t0 == 0 then
                                    t0 = mem32[stack + frame.addr_ctr]
                                    t0 += 1
                                    mem32[stack + frame.addr_ctr] = t0:32
                                    mem64[stack + frame.inp_blk + 48] = t0
                                    addr_stack @a0, frame.addr_blk
                                    addr_stack @a1, frame.zero_blk
                                    addr_stack @a2, frame.inp_blk
                                    a3 = 0
                                    invoke argon2_compress
                                    addr_stack @a0, frame.addr_blk
                                    addr_stack @a1, frame.zero_blk
                                    addr_stack @a2, frame.addr_blk
                                    a3 = 0
                                    invoke argon2_compress
                                end
                                addr_stack @a0, frame.addr_blk
                                t0 = k_i
                                t0 &= 127
                                t0 <<= 3
                                t0 = mem64[a0 + t0]
                            else
                                t1 = mem64[stack + frame.prev_p]
                                t0 = mem64[t1]
                            end
                            cur_v:32 = t0:32            // J1 = lo32
                            t0 >>= 32                   // J2 = hi32

                            // ref_lane (ref_l) = (pass==0 && slice==0) ? lane : (J2 % lanes)
                            a0 = mem32[stack + frame.pass_i]
                            a1 = mem32[stack + frame.slice_i]
                            a0 |= a1
                            if a0 == 0 then
                                ref_l = mem32[stack + frame.lane_i]
                            else
                                t1 = mem32[par_s + Argon2Params.lanes]
                                if_arch aarch64
                                    udiv @a0, @t0, @t1
                                    msub @ref_l, @a0, @t1, @t0
                                elseif_arch x86
                                    mov rax, @t0
                                    xor edx, edx
                                    div @t1
                                    mov @ref_l, rdx
                                end
                            end

                            // Compute reference area size W (a4) & start_pos (a5) per RFC 9106 Section 3.4.2
                            t0 = mem32[stack + frame.pass_i]
                            t1 = mem32[stack + frame.lane_i]
                            if t0 == 0 then
                                a5 = 0                  // start_pos = 0
                                a4 = mem32[stack + frame.slice_i]
                                a0 = mem32[stack + frame.seg_len]
                                a4 *= a0                // slice * seg_len
                                if ref_l == t1 then
                                    a4 += k_i
                                    a4 -= 1             // W = slice*sl + idx - 1
                                else
                                    if k_i == 0 then
                                        a4 -= 1         // W = slice*sl - (idx==0 ? 1 : 0)
                                    end
                                end
                            else
                                a0 = mem32[stack + frame.slice_i]
                                if a0 == 3 then
                                    a5 = 0
                                else
                                    a5 = a0
                                    a5 += 1
                                    a1 = mem32[stack + frame.seg_len]
                                    a5 *= a1            // (slice + 1) * seg_len
                                end
                                a4 = mem32[stack + frame.lane_len]
                                a0 = mem32[stack + frame.seg_len]
                                a4 -= a0                // q - sl
                                if ref_l == t1 then
                                    a4 += k_i
                                    a4 -= 1             // W = q - sl + idx - 1
                                else
                                    if k_i == 0 then
                                        a4 -= 1         // W = q - sl - (idx==0 ? 1 : 0)
                                    end
                                end
                            end

                            // x = (J1 * J1) >> 32; y = (W * x) >> 32; z = W - 1 - y; ref_idx = (start_pos + z) % q
                            cur_v *= cur_v
                            cur_v >>= 32                // x
                            t0 = a4
                            t0 *= cur_v
                            t0 >>= 32                   // y
                            a4 -= 1
                            a4 -= t0                    // z = W - 1 - y
                            t0 = a5
                            t0 += a4                    // start_pos + z
                            t1 = mem32[stack + frame.lane_len]
                            if_arch aarch64
                                udiv @a0, @t0, @t1
                                msub @cur_v, @a0, @t1, @t0
                            elseif_arch x86
                                mov rax, @t0
                                xor edx, edx
                                div @t1
                                mov @cur_v, rdx
                            end

                            // y_blk = &B[ref_lane][ref_idx]
                            t0 = ref_l
                            t0 *= t1                    // ref_lane * lane_len
                            t0 += cur_v                 // + ref_idx
                            t0 <<= 10
                            a2 = mem_s
                            a2 += t0                    // y_blk
                            a1 = mem64[stack + frame.prev_p] // x_blk = &B[lane][prev_off]
                            a0 = cur_p                  // dst = &B[lane][cur_off]
                            t0 = mem32[stack + frame.pass_i]
                            if t0 == 0 then
                                a3 = 0
                            else
                                a3 = 1                  // XOR into dst for pass > 0 (v0x13)
                            end
                            invoke argon2_compress

                            k_i += 1
                            t0 = mem32[stack + frame.seg_len]
                        end

                        t0 = mem32[stack + frame.lane_i]
                        t0 += 1
                        mem32[stack + frame.lane_i] = t0:32
                        t1 = mem32[par_s + Argon2Params.lanes]
                    until t0 >=u t1

                    t0 = mem32[stack + frame.slice_i]
                    t0 += 1
                    mem32[stack + frame.slice_i] = t0:32
                until t0 >=u 4

                t0 = mem32[stack + frame.pass_i]
                t0 += 1
                mem32[stack + frame.pass_i] = t0:32
                t1 = mem32[par_s + Argon2Params.t_cost]
            until t0 >=u t1

            // 4. C = B[0][q-1] ^ B[1][q-1] ^ ... ^ B[p-1][q-1] into addr_blk
            k_i = mem32[stack + frame.lane_len]
            k_i -= 1                    // q - 1
            addr_stack @ref_l, frame.addr_blk

            // Copy B[0][q-1] into addr_blk
            t0 = k_i
            t0 <<= 10
            a0 = mem_s
            a0 += t0
            t1 = 0
            while t1 <u 1024 do
                t0 = mem64[a0 + t1]
                mem64[ref_l + t1] = t0
                t1 += 8
            end

            // XOR B[lane][q-1] for lane = 1..p-1
            cur_v = 1
            cur_p = mem32[par_s + Argon2Params.lanes]
            while cur_v <u cur_p do
                t0 = mem32[stack + frame.lane_len]
                t0 *= cur_v
                t0 += k_i
                t0 <<= 10
                a0 = mem_s
                a0 += t0
                t1 = 0
                while t1 <u 1024 do
                    t0 = mem64[a0 + t1]
                    a1 = mem64[ref_l + t1]
                    a1 ~= t0
                    mem64[ref_l + t1] = a1
                    t1 += 8
                end
                cur_v += 1
            end

            // Tag = H'(C, out_len)
            a0 = mem64[par_s + Argon2Params.out]
            a1 = mem32[par_s + Argon2Params.out_len]
            a2 = ref_l
            a3 = 1024
            invoke argon2_hprime
        .done:
        end
        ret
    end

end

// ============================================================================
// x86-64 AVX2 Acceleration (region text_avx2)
// ============================================================================
if_arch x86_64

contract argon2_p_avx2
    inputs    ymm0, ymm1, ymm2, ymm3, ymm12, ymm13, ymm14
    outputs   ymm0, ymm1, ymm2, ymm3
    clobbers  ymm0..ymm5
    stack_max 0
    stack_net 0
end

contract argon2_compress_avx2
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, r8..r10, ymm0..ymm5, ymm12..ymm14, flags
    stack_max 2144
    stack_net 0
end

contract hash_avx2
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, ymm12..ymm14, flags
    stack_max 6144
    stack_net 0
end

// AVX2 4-lane u64 SIMD region for Argon2d/2i/2id (explicitly gate via std/simd/cpu.asm::has_avx2).
// Runs all 4 G_B quarter-rounds in parallel using vpmuludq, vpaddq, vpxor, vpshufb (ror 32/24/16), and vpermq.
region text_avx2, align=32, requires=avx2

align 32
a2_shuf_r32:
    byte 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11, 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11
a2_shuf_r24:
    byte 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10, 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10
a2_shuf_r16:
    byte 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9, 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9

// argon2_p_avx2(ymm0..ymm3 = 4x4 u64 matrix, ymm12..ymm14 = ror32/24/16 masks) -> ymm0..ymm3
align 16
argon2_p_avx2:
    // Column G_B step: (0,4,8,12), (1,5,9,13), (2,6,10,14), (3,7,11,15)
    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13

    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm5, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm5

    // Diagonalize rows 1..3
    vpermq ymm1, ymm1, 0x39
    vpermq ymm2, ymm2, 0x4e
    vpermq ymm3, ymm3, 0x93

    // Diagonal G_B step: (0,5,10,15), (1,6,11,12), (2,7,8,13), (3,4,9,14)
    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13

    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm5, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm5

    // Undiagonalize rows 1..3
    vpermq ymm1, ymm1, 0x93
    vpermq ymm2, ymm2, 0x4e
    vpermq ymm3, ymm3, 0x39
    ret

// argon2_compress_avx2(rdi=dst, rsi=x_blk, rdx=y_blk, ecx=xor_into_dst)
align 16
argon2_compress_avx2:
    frame locals(r_blk: u64[128], z_blk: u64[128]), align 16
        lea r8, [rsp + frame.r_blk]
        lea r9, [rsp + frame.z_blk]

        // 1. R = X ^ Y, Z = R (1024B = 32 x 32B AVX2)
        xor eax, eax
    .xr:
        vmovdqu ymm0, ymmword [rsi + rax]
        vpxor ymm0, ymm0, ymmword [rdx + rax]
        vmovdqu ymmword [r8 + rax], ymm0
        vmovdqu ymmword [r9 + rax], ymm0
        add eax, 32
        cmp eax, 1024
        jb .xr

        vmovdqa ymm12, ymmword [rel a2_shuf_r32]
        vmovdqa ymm13, ymmword [rel a2_shuf_r24]
        vmovdqa ymm14, ymmword [rel a2_shuf_r16]

        // 2. Apply P to all 8 rows (contiguous 128B each!)
        xor eax, eax
    .row_lp:
        lea r10, [r9 + rax]
        vmovdqu ymm0, ymmword [r10 + 0]
        vmovdqu ymm1, ymmword [r10 + 32]
        vmovdqu ymm2, ymmword [r10 + 64]
        vmovdqu ymm3, ymmword [r10 + 96]
        call argon2_p_avx2
        vmovdqu ymmword [r10 + 0], ymm0
        vmovdqu ymmword [r10 + 32], ymm1
        vmovdqu ymmword [r10 + 64], ymm2
        vmovdqu ymmword [r10 + 96], ymm3
        add eax, 128
        cmp eax, 1024
        jb .row_lp

        // 3. Apply P to all 8 columns (8 pairs at stride 128B -> 8x 16B xmm loads!)
        xor eax, eax
    .col_lp:
        lea r10, [r9 + rax]
        vmovdqu xmm0, oword [r10 + 0]
        vinserti128 ymm0, ymm0, oword [r10 + 128], 1
        vmovdqu xmm1, oword [r10 + 256]
        vinserti128 ymm1, ymm1, oword [r10 + 384], 1
        vmovdqu xmm2, oword [r10 + 512]
        vinserti128 ymm2, ymm2, oword [r10 + 640], 1
        vmovdqu xmm3, oword [r10 + 768]
        vinserti128 ymm3, ymm3, oword [r10 + 896], 1
        call argon2_p_avx2
        vmovdqu oword [r10 + 0], xmm0
        vextracti128 oword [r10 + 128], ymm0, 1
        vmovdqu oword [r10 + 256], xmm1
        vextracti128 oword [r10 + 384], ymm1, 1
        vmovdqu oword [r10 + 512], xmm2
        vextracti128 oword [r10 + 640], ymm2, 1
        vmovdqu oword [r10 + 768], xmm3
        vextracti128 oword [r10 + 896], ymm3, 1
        add eax, 16
        cmp eax, 128
        jb .col_lp

        // 4. dst = (xor_flag ? dst : 0) ^ Z ^ R (32B AVX2)
        xor eax, eax
        test ecx, ecx
        jnz .out_xor
    .out_st:
        vmovdqu ymm0, ymmword [r9 + rax]
        vpxor ymm0, ymm0, ymmword [r8 + rax]
        vmovdqu ymmword [rdi + rax], ymm0
        add eax, 32
        cmp eax, 1024
        jb .out_st
        jmp .done
    .out_xor:
        vmovdqu ymm0, ymmword [r9 + rax]
        vpxor ymm0, ymm0, ymmword [r8 + rax]
        vpxor ymm0, ymm0, ymmword [rdi + rax]
        vmovdqu ymmword [rdi + rax], ymm0
        add eax, 32
        cmp eax, 1024
        jb .out_xor
    .done:
        vzeroupper
    end
    ret

// hash_avx2(rdi=Argon2Params*, rsi=u8* work_mem, rdx=work_bytes) -> rax=1 ok / 0 err
align 16
hash_avx2:
    frame save rbx, r12, r13, r14, r15, locals(ctx: b2b.Blake2bCtx, h0: u8[72], zero_blk: u64[128], inp_blk: u64[128], addr_blk: u64[128], par: u64, mem_b: u64, prev_p: u64, m_prime: u32, lane_len: u32, seg_len: u32, pass_i: u32, slice_i: u32, lane_i: u32, idx_i: u32, addr_ctr: u32, data_indep: u32, tmp32: u32), align 16
        test rdi, rdi
        jz .fail
        test rsi, rsi
        jz .fail
        mov [rsp + frame.par], rdi
        mov [rsp + frame.mem_b], rsi

        mov eax, [rdi + Argon2Params.t_cost]
        test eax, eax
        jz .fail
        mov ecx, [rdi + Argon2Params.lanes]
        test ecx, ecx
        jz .fail
        mov r8d, [rdi + Argon2Params.m_cost]
        lea r9d, [ecx * 8]
        cmp r8d, r9d
        jb .fail
        cmp dword [rdi + Argon2Params.out_len], 4
        jb .fail
        cmp dword [rdi + Argon2Params.type], 2
        ja .fail

        mov r10, rdx
        lea r9d, [ecx * 4]
        mov eax, r8d
        xor edx, edx
        div r9d
        cmp eax, 2
        jb .fail
        mov [rsp + frame.seg_len], eax
        shl eax, 2
        mov [rsp + frame.lane_len], eax
        mov r9d, [rdi + Argon2Params.lanes]
        mul r9d
        mov [rsp + frame.m_prime], eax

        mov r8d, eax
        shl r8, 10
        cmp r10, r8
        jb .fail

        mov rbx, rdi
        lea rdi, [rsp + frame.ctx]
        mov esi, 64
        xor edx, edx
        xor ecx, ecx
        call b2b.init

        mov eax, [rbx + Argon2Params.lanes]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update

        mov eax, [rbx + Argon2Params.out_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update

        mov eax, [rbx + Argon2Params.m_cost]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update

        mov eax, [rbx + Argon2Params.t_cost]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update

        mov dword [rsp + frame.tmp32], ARGON2_VERSION
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update

        mov eax, [rbx + Argon2Params.type]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update

        mov eax, [rbx + Argon2Params.pwd_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update
        mov edx, [rbx + Argon2Params.pwd_len]
        test edx, edx
        jz .h0_salt
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.pwd]
        call b2b.update

    .h0_salt:
        mov eax, [rbx + Argon2Params.salt_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update
        mov edx, [rbx + Argon2Params.salt_len]
        test edx, edx
        jz .h0_sec
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.salt]
        call b2b.update

    .h0_sec:
        mov eax, [rbx + Argon2Params.secret_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update
        mov edx, [rbx + Argon2Params.secret_len]
        test edx, edx
        jz .h0_ad
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.secret]
        call b2b.update

    .h0_ad:
        mov eax, [rbx + Argon2Params.ad_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.update
        mov edx, [rbx + Argon2Params.ad_len]
        test edx, edx
        jz .h0_fin
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.ad]
        call b2b.update

    .h0_fin:
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.h0]
        call b2b.finish

        xor r12d, r12d
    .init_lane:
        cmp r12d, [rbx + Argon2Params.lanes]
        jae .zero_tmp
        mov eax, r12d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov r13, rax

        mov dword [rsp + frame.h0 + 64], 0
        mov [rsp + frame.h0 + 68], r12d
        mov rdi, r13
        mov esi, 1024
        lea rdx, [rsp + frame.h0]
        mov ecx, 72
        call argon2_hprime

        mov dword [rsp + frame.h0 + 64], 1
        mov [rsp + frame.h0 + 68], r12d
        lea rdi, [r13 + 1024]
        mov esi, 1024
        lea rdx, [rsp + frame.h0]
        mov ecx, 72
        call argon2_hprime

        add r12d, 1
        jmp .init_lane

    .zero_tmp:
        xor eax, eax
        xor ecx, ecx
    .zb_lp:
        mov [rsp + frame.zero_blk + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .zb_lp

        mov dword [rsp + frame.pass_i], 0
    .pass_lp:
        mov eax, [rsp + frame.pass_i]
        cmp eax, [rbx + Argon2Params.t_cost]
        jae .finalize
        mov dword [rsp + frame.slice_i], 0
    .slice_lp:
        cmp dword [rsp + frame.slice_i], 4
        jae .pass_nx
        mov dword [rsp + frame.lane_i], 0
    .lane_lp:
        mov eax, [rsp + frame.lane_i]
        cmp eax, [rbx + Argon2Params.lanes]
        jae .slice_nx

        xor eax, eax
        mov ecx, [rbx + Argon2Params.type]
        cmp ecx, ARGON2_I
        je .set_di1
        cmp ecx, ARGON2_ID
        jne .set_di
        cmp dword [rsp + frame.pass_i], 0
        jne .set_di
        cmp dword [rsp + frame.slice_i], 2
        jae .set_di
    .set_di1:
        mov eax, 1
    .set_di:
        mov [rsp + frame.data_indep], eax
        mov dword [rsp + frame.addr_ctr], 0

        xor eax, eax
        cmp dword [rsp + frame.pass_i], 0
        jne .idx_go
        cmp dword [rsp + frame.slice_i], 0
        jne .idx_go
        mov eax, 2
    .idx_go:
        mov [rsp + frame.idx_i], eax

        cmp dword [rsp + frame.data_indep], 0
        je .idx_lp
        xor eax, eax
        xor ecx, ecx
    .zi_lp:
        mov [rsp + frame.inp_blk + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .zi_lp
        mov eax, [rsp + frame.pass_i]
        mov [rsp + frame.inp_blk + 0], rax
        mov eax, [rsp + frame.lane_i]
        mov [rsp + frame.inp_blk + 8], rax
        mov eax, [rsp + frame.slice_i]
        mov [rsp + frame.inp_blk + 16], rax
        mov eax, [rsp + frame.m_prime]
        mov [rsp + frame.inp_blk + 24], rax
        mov eax, [rbx + Argon2Params.t_cost]
        mov [rsp + frame.inp_blk + 32], rax
        mov eax, [rbx + Argon2Params.type]
        mov [rsp + frame.inp_blk + 40], rax

        cmp dword [rsp + frame.pass_i], 0
        jne .idx_lp
        cmp dword [rsp + frame.slice_i], 0
        jne .idx_lp
        mov dword [rsp + frame.addr_ctr], 1
        mov qword [rsp + frame.inp_blk + 48], 1
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.inp_blk]
        xor ecx, ecx
        call argon2_compress_avx2
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.addr_blk]
        xor ecx, ecx
        call argon2_compress_avx2

    .idx_lp:
        mov r12d, [rsp + frame.idx_i]
        cmp r12d, [rsp + frame.seg_len]
        jae .lane_nx

        mov eax, [rsp + frame.slice_i]
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        add eax, r12d
        mov r13d, eax
        lea r14d, [eax - 1]
        test eax, eax
        jnz .prev_ok
        mov r14d, [rsp + frame.lane_len]
        sub r14d, 1
    .prev_ok:
        mov eax, [rsp + frame.lane_i]
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        mov ecx, eax
        add eax, r13d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov r15, rax

        add ecx, r14d
        shl rcx, 10
        add rcx, [rsp + frame.mem_b]
        mov [rsp + frame.prev_p], rcx

        cmp dword [rsp + frame.data_indep], 0
        je .get_dd
        mov eax, r12d
        and eax, 127
        jnz .read_addr
        add dword [rsp + frame.addr_ctr], 1
        mov eax, [rsp + frame.addr_ctr]
        mov [rsp + frame.inp_blk + 48], rax
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.inp_blk]
        xor ecx, ecx
        call argon2_compress_avx2
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.addr_blk]
        xor ecx, ecx
        call argon2_compress_avx2
    .read_addr:
        mov eax, r12d
        and eax, 127
        mov rax, [rsp + frame.addr_blk + rax * 8]
        jmp .split_j
    .get_dd:
        mov rax, [rsp + frame.prev_p]
        mov rax, [rax]
    .split_j:
        mov r8d, eax
        shr rax, 32
        mov r9d, eax

        cmp dword [rsp + frame.pass_i], 0
        jne .mod_lane
        cmp dword [rsp + frame.slice_i], 0
        jne .mod_lane
        mov r10d, [rsp + frame.lane_i]
        jmp .calc_ref
    .mod_lane:
        mov eax, r9d
        xor edx, edx
        mov ecx, [rbx + Argon2Params.lanes]
        div ecx
        mov r10d, edx

    .calc_ref:
        cmp dword [rsp + frame.pass_i], 0
        jne .ref_p1
        xor r11d, r11d
        mov eax, [rsp + frame.slice_i]
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        cmp r10d, [rsp + frame.lane_i]
        jne .ref_p0_diff
        lea ecx, [eax + r12d - 1]
        jmp .map_z
    .ref_p0_diff:
        mov ecx, eax
        test r12d, r12d
        jnz .map_z
        sub ecx, 1
        jmp .map_z
    .ref_p1:
        xor r11d, r11d
        mov eax, [rsp + frame.slice_i]
        cmp eax, 3
        je .sp1_ok
        add eax, 1
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        mov r11d, eax
    .sp1_ok:
        mov ecx, [rsp + frame.lane_len]
        sub ecx, [rsp + frame.seg_len]
        cmp r10d, [rsp + frame.lane_i]
        jne .ref_p1_diff
        lea ecx, [ecx + r12d - 1]
        jmp .map_z
    .ref_p1_diff:
        test r12d, r12d
        jnz .map_z
        sub ecx, 1

    .map_z:
        mov eax, r8d
        mul rax
        shr rax, 32
        mov edx, ecx
        mul rdx
        shr rax, 32
        sub ecx, 1
        sub ecx, eax
        lea eax, [r11d + ecx]
        xor edx, edx
        mov ecx, [rsp + frame.lane_len]
        div ecx
        mov r8d, edx

        mov eax, r10d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        add eax, r8d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov rdx, rax

        mov rsi, [rsp + frame.prev_p]
        mov rdi, r15
        xor ecx, ecx
        cmp dword [rsp + frame.pass_i], 0
        setnz cl
        call argon2_compress_avx2

        add dword [rsp + frame.idx_i], 1
        jmp .idx_lp

    .lane_nx:
        add dword [rsp + frame.lane_i], 1
        jmp .lane_lp
    .slice_nx:
        add dword [rsp + frame.slice_i], 1
        jmp .slice_lp
    .pass_nx:
        add dword [rsp + frame.pass_i], 1
        jmp .pass_lp

    .finalize:
        mov ecx, [rsp + frame.lane_len]
        sub ecx, 1
        mov r12d, ecx
        mov eax, r12d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        xor ecx, ecx
    .cp_c:
        mov rdx, [rax + rcx * 8]
        mov [rsp + frame.addr_blk + rcx * 8], rdx
        add ecx, 1
        cmp ecx, 128
        jb .cp_c

        mov r13d, 1
    .xor_lanes:
        cmp r13d, [rbx + Argon2Params.lanes]
        jae .tag_out
        mov eax, r13d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        add eax, r12d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        xor ecx, ecx
    .xl_lp:
        mov rdx, [rax + rcx * 8]
        xor [rsp + frame.addr_blk + rcx * 8], rdx
        add ecx, 1
        cmp ecx, 128
        jb .xl_lp
        add r13d, 1
        jmp .xor_lanes

    .tag_out:
        mov rdi, [rbx + Argon2Params.out]
        mov esi, [rbx + Argon2Params.out_len]
        lea rdx, [rsp + frame.addr_blk]
        mov ecx, 1024
        call argon2_hprime
        jmp .done

    .fail:
        xor eax, eax
    .done:
    end
    ret

end
end
