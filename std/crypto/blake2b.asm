// std/crypto/blake2b.asm — Layer 1: Dual-Arch RFC 7693 BLAKE2b Cryptographic Hash & Keyed MAC
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Supports variable digest length (1..64 bytes) and optional key (0..64 bytes).
// Supports both x86-64 (--target sysv_x64) and AArch64 (--target aapcs64 / darwin_a64).
// All routines are contract-verified by kyogre check --contracts.

if_arch x86
    bits 64
end

// ============================================================================
// Layer 0: Shared Constants & Context Struct (dual-arch)
// ============================================================================
BLOCK_SIZE = 128
MAX_DIGEST_SIZE = 64

struct Blake2bCtx
    h:       u64[8]             // +0..63    chaining state
    t0:      u64                // +64..71   low 64-bit byte counter
    t1:      u64                // +72..79   high 64-bit byte counter
    buf_len: u32                // +80..83   buffered bytes (0..128)
    out_len: u32                // +84..87   output digest length (1..64)
    buf:     u8[128]            // +88..215  128-byte input block buffer
end
assert Blake2bCtx.SIZE == 216

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract blake2b_g
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract compress
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract update
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end

contract finish
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end

contract hash
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

contract mac
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
b2b_iv:
    qword 0x6a09e667f3bcc908, 0xbb67ae8584caa73b
    qword 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1
    qword 0x510e527fade682d1, 0x9b05688c2b3e6c1f
    qword 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179

align 16
b2b_sigma:
    byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
    byte 14, 10,  4,  8,  9, 15, 13,  6,  1, 12,  0,  2, 11,  7,  5,  3
    byte 11,  8, 12,  0,  5,  2, 15, 13, 10, 14,  3,  6,  7,  1,  9,  4
    byte  7,  9,  3,  1, 13, 12, 11, 14,  2,  6,  5, 10,  4,  0, 15,  8
    byte  9,  0,  5,  7,  2,  4, 10, 15, 14,  1, 11, 12,  6,  8,  3, 13
    byte  2, 12,  6, 10,  0, 11,  8,  3,  4, 13,  7,  5, 15, 14,  1,  9
    byte 12,  5,  1, 15, 14, 13,  4, 10,  0,  7,  6,  3,  9,  2,  8, 11
    byte 13, 11,  7, 14, 12,  1,  3,  9,  5,  0, 15,  4,  8,  6,  2, 10
    byte  6, 15, 14,  9, 11,  3,  0,  8, 12,  2, 13,  7,  1,  4, 10,  5
    byte 10,  2,  8,  4,  7,  6,  1,  5, 15, 11,  9, 14,  3, 12, 13,  0

align 16
b2b_g_idx:
    byte 0, 4, 8, 12,  1, 5, 9, 13,  2, 6, 10, 14,  3, 7, 11, 15
    byte 0, 5, 10, 15, 1, 6, 11, 12, 2, 7, 8, 13,   3, 4, 9, 14

// blake2b_g(arg0=&v[a], arg1=&v[b], arg2=&v[c], arg3=&v[d], arg4=x, arg5=y)
// RFC 7693 Section 3.1 G mixing function with rotations (32, 24, 16, 63).
align 16
blake2b_g:
    do
        let pa @ abi.arg0, pb @ abi.arg1, pc @ abi.arg2, pd @ abi.arg3
        let xv @ abi.arg4, yv @ abi.arg5
        let dv @ abi.arg4, ac @ abi.t0, bv @ abi.t1

        ac = mem64[pa]
        bv = mem64[pb]
        ac += bv
        ac += xv
        mem64[pa] = ac

        dv = mem64[pd]
        dv ~= ac
        if_arch aarch64
            ror @dv, @dv, 32
        elseif_arch x86
            ror @dv, 32
        end

        ac = mem64[pc]
        ac += dv
        mem64[pc] = ac

        bv ~= ac
        if_arch aarch64
            ror @bv, @bv, 24
        elseif_arch x86
            ror @bv, 24
        end

        ac = mem64[pa]
        ac += bv
        ac += yv
        mem64[pa] = ac

        dv ~= ac
        if_arch aarch64
            ror @dv, @dv, 16
        elseif_arch x86
            ror @dv, 16
        end
        mem64[pd] = dv

        ac = mem64[pc]
        ac += dv
        mem64[pc] = ac

        bv ~= ac
        if_arch aarch64
            ror @bv, @bv, 63
        elseif_arch x86
            ror @bv, 63
        end
        mem64[pb] = bv
        ret
    end

// compress(arg0=Blake2bCtx*, arg1=const u8[128]* block, arg2=is_last)
align 16
compress:
    do
        let ctx_in @ abi.arg0, blk_in @ abi.arg1, is_last @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, mp @ abi.s1, vp @ abi.s2
        let rnd @ abi.s3, sp_sig @ abi.s4, gidx @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(v: u64[16]), align 16
            ctx = ctx_in
            mp = blk_in
            addr_stack @vp, frame.v

            // v[0..7] = h[0..7], v[8..15] = IV[0..7]
            if_arch aarch64
                addr @t0, b2b_iv
            elseif_arch x86
                lea @t0, [rel b2b_iv]
            end
            a3 = 0
            while a3 <u 8 do
                t1 = mem64[ctx + a3 * 8]
                mem64[vp + a3 * 8] = t1
                t1 = mem64[t0 + a3 * 8]
                a4 = a3
                a4 += 8
                mem64[vp + a4 * 8] = t1
                a3 += 1
            end

            // v[12] ^= t0, v[13] ^= t1, if is_last: v[14] = ~v[14]
            t0 = mem64[ctx + Blake2bCtx.t0]
            t1 = mem64[vp + 12 * 8]
            t1 ~= t0
            mem64[vp + 12 * 8] = t1

            t0 = mem64[ctx + Blake2bCtx.t1]
            t1 = mem64[vp + 13 * 8]
            t1 ~= t0
            mem64[vp + 13 * 8] = t1

            a3 = is_last
            a3 <<= 32
            a3 >>= 32
            if a3 ~= 0 then
                t1 = mem64[vp + 14 * 8]
                t0 = -1
                t1 ~= t0
                mem64[vp + 14 * 8] = t1
            end

            // 12 rounds of 8 G calls (4 column + 4 diagonal)
            if_arch aarch64
                addr @gidx, b2b_g_idx
            elseif_arch x86
                lea @gidx, [rel b2b_g_idx]
            end

            rnd = 0
            while rnd <u 12 do
                t0 = rnd
                if t0 >=u 10 then
                    t0 -= 10
                end
                t0 <<= 4
                if_arch aarch64
                    addr @sp_sig, b2b_sigma
                elseif_arch x86
                    lea @sp_sig, [rel b2b_sigma]
                end
                sp_sig += t0

                // Use rnd high bits? No, save step in t1? Call clobbers t1!
                // Reuse gidx cursor (advance +4 per step, reset -32 after 8 steps)
                // Actually track step via gidx_end? We only need 8 steps: unroll or loop using sp_sig advance!
                // Advance sp_sig by +2 per step (16 bytes total) and gidx by +4 per step (32 bytes total).
                // Loop condition: step via sp_sig? Save end pointer? No free s-reg, so use a tiny 8-iter unroll or loop on gidx!
                // Even simpler: reset gidx -= 32 after 8 steps! Compare against b2b_g_idx + 32!
                t0 = gidx
                t0 += 32
                while gidx <u t0 do
                    // Reload loop bound? t0 is clobbered by blake2b_g!
                    // Instead, keep loop bound in nothing: we know b2b_g_idx + 32!
                    t1 = mem8[gidx + 0]
                    a0 = vp
                    t1 <<= 3
                    a0 += t1

                    t1 = mem8[gidx + 1]
                    a1 = vp
                    t1 <<= 3
                    a1 += t1

                    t1 = mem8[gidx + 2]
                    a2 = vp
                    t1 <<= 3
                    a2 += t1

                    t1 = mem8[gidx + 3]
                    a3 = vp
                    t1 <<= 3
                    a3 += t1

                    t1 = mem8[sp_sig + 0]
                    a4 = mem64[mp + t1 * 8]
                    t1 = mem8[sp_sig + 1]
                    a5 = mem64[mp + t1 * 8]

                    invoke blake2b_g

                    gidx += 4
                    sp_sig += 2
                    if_arch aarch64
                        addr @t0, b2b_g_idx
                    elseif_arch x86
                        lea @t0, [rel b2b_g_idx]
                    end
                    t0 += 32
                end

                gidx -= 32
                rnd += 1
            end

            // h[i] ^= v[i] ^ v[i+8]
            a3 = 0
            while a3 <u 8 do
                t0 = mem64[vp + a3 * 8]
                a4 = a3
                a4 += 8
                t1 = mem64[vp + a4 * 8]
                t0 ~= t1
                t1 = mem64[ctx + a3 * 8]
                t1 ~= t0
                mem64[ctx + a3 * 8] = t1
                a3 += 1
            end
        end
        ret
    end

// init(arg0=Blake2bCtx*, arg1=out_len(1..64), arg2=key_or_0, arg3=key_len(0..64)) -> ret0=1 ok / 0 err
align 16
init:
    do
        let retv @ abi.ret0
        let ctx @ abi.arg0, out_len @ abi.arg1, key @ abi.arg2, key_len @ abi.arg3
        let iv_p @ abi.arg4, idx @ abi.arg5, tmp0 @ abi.t0, tmp1 @ abi.t1

        if ctx == 0 then
            retv = 0
            ret
        end
        out_len <<= 32
        out_len >>= 32
        key_len <<= 32
        key_len >>= 32
        if out_len == 0 then
            retv = 0
            ret
        end
        if out_len >u 64 then
            retv = 0
            ret
        end
        if key_len >u 64 then
            retv = 0
            ret
        end

        if_arch aarch64
            addr @iv_p, b2b_iv
        elseif_arch x86
            lea @iv_p, [rel b2b_iv]
        end
        idx = 0
        while idx <u 8 do
            tmp0 = mem64[iv_p + idx * 8]
            mem64[ctx + idx * 8] = tmp0
            idx += 1
        end

        // Parameter block word 0: 0x01010000 ^ (key_len << 8) ^ out_len
        tmp0 = key_len
        tmp0 <<= 8
        tmp0 |= out_len
        movi @tmp1, 0x01010000
        tmp0 |= tmp1
        tmp1 = mem64[ctx + 0]
        tmp1 ~= tmp0
        mem64[ctx + 0] = tmp1

        tmp0 = 0
        mem64[ctx + Blake2bCtx.t0] = tmp0
        mem64[ctx + Blake2bCtx.t1] = tmp0
        mem32[ctx + Blake2bCtx.buf_len] = tmp0
        mem32[ctx + Blake2bCtx.out_len] = out_len

        // If keyed: load key padded with zeros to 128B into buf (buf_len = 128, lazy compress)
        if key_len ~= 0 then
            iv_p = ctx
            iv_p += Blake2bCtx.buf
            idx = 0
            while idx <u 16 do
                mem64[iv_p + idx * 8] = tmp0
                idx += 1
            end
            idx = 0
            while idx <u key_len do
                tmp1 = mem8[key + idx]
                mem8[iv_p + idx] = tmp1
                idx += 1
            end
            tmp0 = 128
            mem32[ctx + Blake2bCtx.buf_len] = tmp0
        end

        retv = 1
        ret
    end

// update(arg0=Blake2bCtx*, arg1=const u8* data, arg2=len)
// Lazy compression invariant: if buf_len == 128 and more bytes arrive, flush buf FIRST!
align 16
update:
    do
        let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let blen @ abi.arg3, take @ abi.arg4, idx @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, dp @ abi.s1, rem @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            ctx = ctx_in
            dp = data_in
            rem = len_in

            while rem ~= 0 do
                blen = mem32[ctx + Blake2bCtx.buf_len]
                if blen >=u 128 then
                    // Flush full 128B block (not final because rem > 0!)
                    t0 = mem64[ctx + Blake2bCtx.t0]
                    t0 += 128
                    mem64[ctx + Blake2bCtx.t0] = t0
                    if t0 <u 128 then
                        t1 = mem64[ctx + Blake2bCtx.t1]
                        t1 += 1
                        mem64[ctx + Blake2bCtx.t1] = t1
                    end
                    a0 = ctx
                    a1 = ctx
                    a1 += Blake2bCtx.buf
                    a2 = 0
                    invoke compress
                    blen = 0
                    mem32[ctx + Blake2bCtx.buf_len] = blen
                end

                // Copy min(rem, 128 - blen) bytes into buf[blen..]
                take = 128
                take -= blen
                if take >u rem then
                    take = rem
                end
                t0 = ctx
                t0 += Blake2bCtx.buf
                t0 += blen
                idx = 0
                while idx <u take do
                    t1 = mem8[dp + idx]
                    mem8[t0 + idx] = t1
                    idx += 1
                end
                blen += take
                mem32[ctx + Blake2bCtx.buf_len] = blen
                dp += take
                rem -= take
            end
        end
        ret
    end

// finish(arg0=Blake2bCtx*, arg1=u8* out)
align 16
finish:
    do
        let ctx_in @ abi.arg0, out_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let blen @ abi.arg3, idx @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, outp @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            ctx = ctx_in
            outp = out_in
            blen = mem32[ctx + Blake2bCtx.buf_len]
            t0 = mem64[ctx + Blake2bCtx.t0]
            t0 += blen
            mem64[ctx + Blake2bCtx.t0] = t0
            if t0 <u blen then
                t1 = mem64[ctx + Blake2bCtx.t1]
                t1 += 1
                mem64[ctx + Blake2bCtx.t1] = t1
            end

            t0 = ctx
            t0 += Blake2bCtx.buf
            t1 = 0
            while blen <u 128 do
                mem8[t0 + blen] = t1
                blen += 1
            end

            a0 = ctx
            a1 = ctx
            a1 += Blake2bCtx.buf
            a2 = 1                  // is_last = 1
            invoke compress

            blen = mem32[ctx + Blake2bCtx.out_len]
            idx = 0
            while idx <u blen do
                t0 = mem8[ctx + idx]
                mem8[outp + idx] = t0
                idx += 1
            end
        end
        ret
    end

// hash(arg0=data, arg1=len, arg2=out, arg3=out_len) -> ret0=1 ok / 0 err
align 16
hash:
    do
        let retv @ abi.ret0
        let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, olen_in @ abi.arg3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: Blake2bCtx), align 16
            dp = data_in
            dlen = len_in
            outp = out_in
            addr_stack @a0, frame.ctx
            a1 = olen_in
            a2 = 0
            a3 = 0
            invoke init
            if retv ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = dp
                a2 = dlen
                invoke update
                addr_stack @a0, frame.ctx
                a1 = outp
                invoke finish
                retv = 1
            end
        end
        ret
    end

// mac(arg0=key, arg1=key_len, arg2=data, arg3=len, arg4=out, arg5=out_len) -> ret0=1 ok / 0 err
align 16
mac:
    do
        let retv @ abi.ret0
        let key_in @ abi.arg0, klen_in @ abi.arg1, data_in @ abi.arg2
        let len_in @ abi.arg3, out_in @ abi.arg4, olen_in @ abi.arg5
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: Blake2bCtx), align 16
            dp = data_in
            dlen = len_in
            outp = out_in
            a2 = key_in
            a3 = klen_in
            addr_stack @a0, frame.ctx
            a1 = olen_in
            invoke init
            if retv ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = dp
                a2 = dlen
                invoke update
                addr_stack @a0, frame.ctx
                a1 = outp
                invoke finish
                retv = 1
            end
        end
        ret
    end

end

// ============================================================================
// x86-64 AVX2 4-Lane SIMD Region (text_avx2)
// ============================================================================
if_arch x86_64

contract compress_avx2
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, r8..r11, ymm0..ymm14, flags
    stack_max 0
    stack_net 0
end

contract update_avx2
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm14, flags
    stack_max 64
    stack_net 0
end

contract finish_avx2
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm14, flags
    stack_max 48
    stack_net 0
end

contract hash_avx2
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm14, flags
    stack_max 640
    stack_net 0
end

// AVX2 4-lane u64 SIMD region for BLAKE2b (explicitly gate via std/simd/cpu.asm::has_avx2).
// Keeps all 16 u64 state words in ymm0..ymm3, uses 1-cycle vpshufb for ror 32/24/16 and vpermq for diagonalization.
region text_avx2, align=32, requires=avx2

align 32
b2b_shuf_r32:
    byte 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11, 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11
b2b_shuf_r24:
    byte 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10, 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10
b2b_shuf_r16:
    byte 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9, 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9

// compress_avx2(rdi=Blake2bCtx*, rsi=const u8[128]* block, edx=is_last)
align 16
compress_avx2:
    vmovdqu ymm0, ymmword [rdi + 0]         // row0 = h[0..3]
    vmovdqu ymm1, ymmword [rdi + 32]        // row1 = h[4..7]
    vmovdqu ymm2, ymmword [rel b2b_iv + 0]  // row2 = IV[0..3]
    vmovdqu ymm3, ymmword [rel b2b_iv + 32] // row3 = IV[4..7]

    // XOR [t0, t1, (is_last ? ~0 : 0), 0] into row3 (ymm3)
    vmovdqu xmm4, oword [rdi + Blake2bCtx.t0]
    xor eax, eax
    test edx, edx
    jz .no_last
    mov rax, -1
.no_last:
    vmovq xmm5, rax
    vinserti128 ymm4, ymm4, xmm5, 1
    vpxor ymm3, ymm3, ymm4

    vmovdqa ymm12, ymmword [rel b2b_shuf_r32]
    vmovdqa ymm13, ymmword [rel b2b_shuf_r24]
    vmovdqa ymm14, ymmword [rel b2b_shuf_r16]

    // Preload message block m[0..15] in L1; loop 12 rounds
    xor ecx, ecx                            // round = 0..11
    lea r10, [rel b2b_sigma]
.rnd_lp:
    mov eax, ecx
    cmp eax, 10
    jb .s_ok
    sub eax, 10
.s_ok:
    shl eax, 4
    lea r11, [r10 + rax]                    // &sigma[r%10][0]

    // ---- Column step: gather mx = [m[s0], m[s2], m[s4], m[s6]], my = [m[s1], m[s3], m[s5], m[s7]] ----
    movzx eax, byte [r11 + 0]
    vmovq xmm4, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 2]
    vpinsrq xmm4, xmm4, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 4]
    vmovq xmm6, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 6]
    vpinsrq xmm6, xmm6, qword [rsi + rax * 8], 1
    vinserti128 ymm4, ymm4, xmm6, 1         // ymm4 = mx

    movzx eax, byte [r11 + 1]
    vmovq xmm5, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 3]
    vpinsrq xmm5, xmm5, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 5]
    vmovq xmm7, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 7]
    vpinsrq xmm7, xmm7, qword [rsi + rax * 8], 1
    vinserti128 ymm5, ymm5, xmm7, 1         // ymm5 = my

    // G_vec(ymm0, ymm1, ymm2, ymm3, ymm4, ymm5)
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12               // ror 32
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13               // ror 24
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm5
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14               // ror 16
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm6, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm6                  // ror 63

    // Diagonalize rows 1, 2, 3
    vpermq ymm1, ymm1, 0x39                 // [5, 6, 7, 4]
    vpermq ymm2, ymm2, 0x4e                 // [10, 11, 8, 9]
    vpermq ymm3, ymm3, 0x93                 // [15, 12, 13, 14]

    // ---- Diagonal step: gather mx = [m[s8], m[s10], m[s12], m[s14]], my = [m[s9], m[s11], m[s13], m[s15]] ----
    movzx eax, byte [r11 + 8]
    vmovq xmm4, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 10]
    vpinsrq xmm4, xmm4, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 12]
    vmovq xmm6, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 14]
    vpinsrq xmm6, xmm6, qword [rsi + rax * 8], 1
    vinserti128 ymm4, ymm4, xmm6, 1

    movzx eax, byte [r11 + 9]
    vmovq xmm5, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 11]
    vpinsrq xmm5, xmm5, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 13]
    vmovq xmm7, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 15]
    vpinsrq xmm7, xmm7, qword [rsi + rax * 8], 1
    vinserti128 ymm5, ymm5, xmm7, 1

    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm5
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm6, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm6

    // Undiagonalize rows 1, 2, 3
    vpermq ymm1, ymm1, 0x93
    vpermq ymm2, ymm2, 0x4e
    vpermq ymm3, ymm3, 0x39

    add ecx, 1
    cmp ecx, 12
    jb .rnd_lp

    // h[0..3] ^= v[0..3] ^ v[8..11], h[4..7] ^= v[4..7] ^ v[12..15]
    vpxor ymm0, ymm0, ymm2
    vpxor ymm1, ymm1, ymm3
    vpxor ymm0, ymm0, ymmword [rdi + 0]
    vpxor ymm1, ymm1, ymmword [rdi + 32]
    vmovdqu ymmword [rdi + 0], ymm0
    vmovdqu ymmword [rdi + 32], ymm1
    vzeroupper
    ret

// update_avx2(rdi=Blake2bCtx*, rsi=const u8* data, rdx=len)
// Zero-copy direct block streaming whenever ctx.buf is empty and rem > 128!
align 16
update_avx2:
    frame save rbx, r12, r13, align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx

        // If partial buffer exists, flush or fill it
        mov ecx, [rbx + Blake2bCtx.buf_len]
        test ecx, ecx
        jz .fast_blocks
        cmp ecx, 128
        jne .fill_partial
        add qword [rbx + Blake2bCtx.t0], 128
        adc qword [rbx + Blake2bCtx.t1], 0
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        xor edx, edx
        call compress_avx2
        mov dword [rbx + Blake2bCtx.buf_len], 0
        jmp .fast_blocks
    .fill_partial:
        mov eax, 128
        sub eax, ecx
        cmp rax, r13
        jbe .fp_go
        mov rax, r13
    .fp_go:
        xor r8d, r8d
    .fp_lp:
        cmp r8, rax
        jae .fp_done
        mov dl, [r12 + r8]
        lea r9, [rcx + r8]
        mov [rbx + Blake2bCtx.buf + r9], dl
        add r8, 1
        jmp .fp_lp
    .fp_done:
        add ecx, eax
        mov [rbx + Blake2bCtx.buf_len], ecx
        add r12, rax
        sub r13, rax
        test r13, r13
        jz .done
        // buf is now full (128) and more bytes follow -> compress it
        add qword [rbx + Blake2bCtx.t0], 128
        adc qword [rbx + Blake2bCtx.t1], 0
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        xor edx, edx
        call compress_avx2
        mov dword [rbx + Blake2bCtx.buf_len], 0

    .fast_blocks:
        // Stream directly from [r12] while strictly > 128 bytes remain (keep last 1..128B for final!)
        cmp r13, 128
        jbe .tail
        add qword [rbx + Blake2bCtx.t0], 128
        adc qword [rbx + Blake2bCtx.t1], 0
        mov rdi, rbx
        mov rsi, r12
        xor edx, edx
        call compress_avx2
        add r12, 128
        sub r13, 128
        jmp .fast_blocks

    .tail:
        // Copy remaining 1..128 bytes into ctx.buf
        xor ecx, ecx
    .tl_lp:
        cmp rcx, r13
        jae .tl_done
        mov al, [r12 + rcx]
        mov [rbx + Blake2bCtx.buf + rcx], al
        add rcx, 1
        jmp .tl_lp
    .tl_done:
        mov [rbx + Blake2bCtx.buf_len], r13d
    .done:
    end
    ret

// finish_avx2(rdi=Blake2bCtx*, rsi=u8* out)
align 16
finish_avx2:
    frame save rbx, r12, align 16
        mov rbx, rdi
        mov r12, rsi
        mov ecx, [rbx + Blake2bCtx.buf_len]
        add [rbx + Blake2bCtx.t0], rcx
        adc qword [rbx + Blake2bCtx.t1], 0
    .pad:
        cmp ecx, 128
        jae .comp
        mov byte [rbx + Blake2bCtx.buf + rcx], 0
        add ecx, 1
        jmp .pad
    .comp:
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        mov edx, 1
        call compress_avx2
        mov edx, [rbx + Blake2bCtx.out_len]
        xor ecx, ecx
    .out_lp:
        cmp ecx, edx
        jae .done
        mov al, [rbx + rcx]
        mov [r12 + rcx], al
        add ecx, 1
        jmp .out_lp
    .done:
    end
    ret

// hash_avx2(rdi=data, rsi=len, rdx=out, ecx=out_len) -> rax=1 ok / 0 err
align 16
hash_avx2:
    frame save rbx, r12, r13, locals(ctx: Blake2bCtx), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.ctx]
        mov esi, ecx
        xor edx, edx
        xor ecx, ecx
        call init
        test eax, eax
        jz .done
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call update_avx2
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        call finish_avx2
        mov eax, 1
    .done:
    end
    ret

end
end
