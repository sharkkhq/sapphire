// std/crypto/sha512.asm — Layer 1: Dual-Arch FIPS 180-4 SHA-512, SHA-384, RFC 4231 HMAC-SHA512 & RFC 5869 HKDF-SHA512
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. 100% pure portable `do ... end` (only PC-relative `addr` uses arch arms).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

// ============================================================================
// Constants & Context Struct (C layout)
// ============================================================================
SHA512_DIGEST_SIZE = 64
SHA512_BLOCK_SIZE  = 128
SHA384_DIGEST_SIZE = 48
SHA384_DIGEST_LEN  = SHA384_DIGEST_SIZE

struct Sha512Ctx, layout=c
    state:    u64[8]            // +0..63    h0..h7 chaining state
    count_lo: u64               // +64..71   low 64 bits of total message byte count
    count_hi: u64               // +72..79   high 64 bits of total message byte count
    buf:      u8[128]           // +80..207  partial 128-byte block buffer
    buf_len:  u64               // +208..215 buffered bytes (0..127)
end
assert Sha512Ctx.SIZE == 216
assert Sha512Ctx.state == 0
assert Sha512Ctx.count_lo == 64
assert Sha512Ctx.count_hi == 72
assert Sha512Ctx.buf == 80
assert Sha512Ctx.buf_len == 208

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function sha512_init(ctx: *Sha512Ctx)
contract sha512_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function sha512_compress(state: *u64, block128: *const u8)
contract sha512_compress
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 736
    stack_net 0
end

// hydro: function sha512_update(ctx: *Sha512Ctx, data: *const u8, len: usize)
contract sha512_update
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 800
    stack_net 0
end

// hydro: function sha512_final(ctx: *Sha512Ctx, out64: *u8)
contract sha512_final
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 800
    stack_net 0
end

// hydro: function sha512_hash(data: *const u8, len: usize, out64: *u8)
contract sha512_hash
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1072
    stack_net 0
end

// hydro: function sha384_init(ctx: *Sha512Ctx)
contract sha384_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function sha384_update(ctx: *Sha512Ctx, data: *const u8, len: usize)
contract sha384_update
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 800
    stack_net 0
end

// hydro: function sha384_final(ctx: *Sha512Ctx, out48: *u8)
contract sha384_final
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 912
    stack_net 0
end

// hydro: function sha384_hash(data: *const u8, len: usize, out48: *u8)
contract sha384_hash
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1184
    stack_net 0
end

// hydro: function hmac_sha512(key: *const u8, key_len: usize, msg: *const u8, msg_len: usize, out64: *u8)
contract hmac_sha512
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1552
    stack_net 0
end

// hydro: function hkdf_sha512_extract(salt: *const u8, salt_len: usize, ikm: *const u8, ikm_len: usize, prk64: *u8)
contract hkdf_sha512_extract
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1648
    stack_net 0
end

// hydro: function hkdf_sha512_expand(prk64: *const u8, info: *const u8, info_len: usize, okm: *u8, okm_len: usize): bool
contract hkdf_sha512_expand
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1360
    stack_net 0
end

// ============================================================================
// Read-Only Constants Region (FIPS 180-4 SHA-512 IV & K[0..79])
// ============================================================================
region rodata, align=16

sha512_iv:
    qword 0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1
    qword 0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179
assert $ - sha512_iv == 64

sha384_iv:
    qword 0xcbbb9d5dc1059ed8, 0x629a292a367cd507, 0x9159015a3070dd17, 0x152fecd8f70e5939
    qword 0x67332667ffc00b31, 0x8eb44a8768581511, 0xdb0c2e0d64f98fa7, 0x47b5481dbefa4fa4
assert $ - sha384_iv == 64

sha512_k:
    qword 0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc
    qword 0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118
    qword 0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2
    qword 0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694
    qword 0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65
    qword 0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5
    qword 0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4
    qword 0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70
    qword 0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df
    qword 0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b
    qword 0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30
    qword 0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8
    qword 0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8
    qword 0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3
    qword 0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec
    qword 0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b
    qword 0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178
    qword 0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b
    qword 0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c
    qword 0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817
assert $ - sha512_k == 640

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// sha512_init(ctx: *Sha512Ctx)
align 16
sha512_init:
    do
        let ctx @ abi.arg0, iv_p @ abi.arg1, idx @ abi.arg2, tmp @ abi.t0
        if_arch aarch64
            addr @iv_p, sha512_iv
        elseif_arch x86
            lea @iv_p, [rel sha512_iv]
        end
        idx = 0
        while idx <u 8 do
            tmp = mem64[iv_p + idx * 8]
            mem64[ctx + idx * 8] = tmp
            idx += 1
        end
        tmp = 0
        mem64[ctx + Sha512Ctx.count_lo] = tmp
        mem64[ctx + Sha512Ctx.count_hi] = tmp
        mem64[ctx + Sha512Ctx.buf_len] = tmp
        ret
    end

// sha512_compress(state: *u64, block128: *const u8)
align 16
sha512_compress:
    do
        let st_in @ abi.arg0, blk @ abi.arg1
        let idx @ abi.arg2, w_p @ abi.arg3, t1 @ abi.arg4, t2 @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1
        let a @ abi.s0, b @ abi.s1, c @ abi.s2, d @ abi.s3, e @ abi.s4, f @ abi.s5
        let g @ abi.arg0, h @ abi.arg1

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(w: u64[80], st_p: u64, k_p: u64), align 16
            mem64[stack + frame.st_p] = st_in
            if_arch aarch64
                addr @tmp0, sha512_k
            elseif_arch x86
                lea @tmp0, [rel sha512_k]
            end
            mem64[stack + frame.k_p] = tmp0
            addr_stack @w_p, frame.w

            // 1. Load 16 big-endian 64-bit words from block128 into w[0..15]
            idx = 0
            while idx <u 16 do
                t1 = 0
                t2 = 0
                while t2 <u 8 do
                    t1 <<= 8
                    tmp0 = mem8[blk]
                    t1 |= tmp0
                    blk += 1
                    t2 += 1
                end
                mem64[w_p + idx * 8] = t1
                idx += 1
            end

            // 2. Extend message schedule w[16..79]
            //    sigma0(x) = ROTR1(x) ^ ROTR8(x) ^ SHR7(x)
            //    sigma1(x) = ROTR19(x) ^ ROTR61(x) ^ SHR6(x)
            //    w[t] = sigma1(w[t-2]) + w[t-7] + sigma0(w[t-15]) + w[t-16]
            idx = 16
            while idx <u 80 do
                // x = w[idx - 2], compute s1 in a
                tmp0 = idx
                tmp0 -= 2
                b = mem64[w_p + tmp0 * 8]
                a = b
                a >>= 19
                tmp1 = b
                tmp1 <<= 45
                a |= tmp1
                t1 = b
                t1 >>= 61
                tmp1 = b
                tmp1 <<= 3
                t1 |= tmp1
                a ~= t1
                t1 = b
                t1 >>= 6
                a ~= t1

                // y = w[idx - 15], compute s0 in c
                tmp0 = idx
                tmp0 -= 15
                b = mem64[w_p + tmp0 * 8]
                c = b
                c >>= 1
                tmp1 = b
                tmp1 <<= 63
                c |= tmp1
                t1 = b
                t1 >>= 8
                tmp1 = b
                tmp1 <<= 56
                t1 |= tmp1
                c ~= t1
                t1 = b
                t1 >>= 7
                c ~= t1

                // Sum: s1 + w[idx-7] + s0 + w[idx-16]
                a += c
                tmp0 = idx
                tmp0 -= 7
                tmp1 = mem64[w_p + tmp0 * 8]
                a += tmp1
                tmp0 = idx
                tmp0 -= 16
                tmp1 = mem64[w_p + tmp0 * 8]
                a += tmp1
                mem64[w_p + idx * 8] = a
                idx += 1
            end

            // 3. Load working state a..h = state[0..7]
            tmp0 = mem64[stack + frame.st_p]
            a = mem64[tmp0 + 0]
            b = mem64[tmp0 + 8]
            c = mem64[tmp0 + 16]
            d = mem64[tmp0 + 24]
            e = mem64[tmp0 + 32]
            f = mem64[tmp0 + 40]
            g = mem64[tmp0 + 48]
            h = mem64[tmp0 + 56]

            // 4. 80 compression rounds
            idx = 0
            while idx <u 80 do
                // T1 = h + Sigma1(e) + Ch(e,f,g) + K[idx] + W[idx]
                t1 = h

                // Sigma1(e) = ROTR14(e) ^ ROTR18(e) ^ ROTR41(e)
                tmp0 = e
                tmp0 >>= 14
                tmp1 = e
                tmp1 <<= 50
                tmp0 |= tmp1

                t2 = e
                t2 >>= 18
                tmp1 = e
                tmp1 <<= 46
                t2 |= tmp1
                tmp0 ~= t2

                t2 = e
                t2 >>= 41
                tmp1 = e
                tmp1 <<= 23
                t2 |= tmp1
                tmp0 ~= t2
                t1 += tmp0

                // Ch(e, f, g) = g ^ (e & (f ^ g))
                tmp0 = f
                tmp0 ~= g
                tmp0 &= e
                tmp0 ~= g
                t1 += tmp0

                // + W[idx] + K[idx]
                tmp0 = mem64[w_p + idx * 8]
                t1 += tmp0
                tmp1 = mem64[stack + frame.k_p]
                tmp0 = mem64[tmp1 + idx * 8]
                t1 += tmp0

                // T2 = Sigma0(a) + Maj(a, b, c)
                // Sigma0(a) = ROTR28(a) ^ ROTR34(a) ^ ROTR39(a)
                t2 = a
                t2 >>= 28
                tmp1 = a
                tmp1 <<= 36
                t2 |= tmp1

                tmp0 = a
                tmp0 >>= 34
                tmp1 = a
                tmp1 <<= 30
                tmp0 |= tmp1
                t2 ~= tmp0

                tmp0 = a
                tmp0 >>= 39
                tmp1 = a
                tmp1 <<= 25
                tmp0 |= tmp1
                t2 ~= tmp0

                // Maj(a, b, c) = (a & b) | (c & (a | b))
                tmp0 = a
                tmp0 |= b
                tmp0 &= c
                tmp1 = a
                tmp1 &= b
                tmp0 |= tmp1
                t2 += tmp0

                // Rotate working variables
                h = g
                g = f
                f = e
                e = d
                e += t1
                d = c
                c = b
                b = a
                a = t1
                a += t2

                idx += 1
            end

            // 5. Add compressed chunk to state[0..7]
            tmp0 = mem64[stack + frame.st_p]
            tmp1 = mem64[tmp0 + 0]
            tmp1 += a
            mem64[tmp0 + 0] = tmp1

            tmp1 = mem64[tmp0 + 8]
            tmp1 += b
            mem64[tmp0 + 8] = tmp1

            tmp1 = mem64[tmp0 + 16]
            tmp1 += c
            mem64[tmp0 + 16] = tmp1

            tmp1 = mem64[tmp0 + 24]
            tmp1 += d
            mem64[tmp0 + 24] = tmp1

            tmp1 = mem64[tmp0 + 32]
            tmp1 += e
            mem64[tmp0 + 32] = tmp1

            tmp1 = mem64[tmp0 + 40]
            tmp1 += f
            mem64[tmp0 + 40] = tmp1

            tmp1 = mem64[tmp0 + 48]
            tmp1 += g
            mem64[tmp0 + 48] = tmp1

            tmp1 = mem64[tmp0 + 56]
            tmp1 += h
            mem64[tmp0 + 56] = tmp1

            // 6. Scrub message schedule W[0..79] on stack
            idx = 0
            tmp0 = 0
            while idx <u 80 do
                mem64[w_p + idx * 8] = tmp0
                idx += 1
            end
        end
        ret
    end

// sha512_update(ctx: *Sha512Ctx, data: *const u8, len: usize)
align 16
sha512_update:
    do
        let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ctx @ abi.s0, src @ abi.s1, rem @ abi.s2, blen @ abi.s3
        let tmp0 @ abi.t0, tmp1 @ abi.t1
        let dst_p @ abi.arg3, take @ abi.arg4, idx @ abi.arg5

        if len_in == 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = ctx_in
            src = data_in
            rem = len_in

            // Update 128-bit total byte counter (count_hi:count_lo)
            tmp0 = mem64[ctx + Sha512Ctx.count_lo]
            tmp1 = tmp0
            tmp1 += rem
            if tmp1 <u tmp0 then
                idx = mem64[ctx + Sha512Ctx.count_hi]
                idx += 1
                mem64[ctx + Sha512Ctx.count_hi] = idx
            end
            mem64[ctx + Sha512Ctx.count_lo] = tmp1

            blen = mem64[ctx + Sha512Ctx.buf_len]

            // If partial buffer is non-empty, fill it first
            if blen ~= 0 then
                take = 128
                take -= blen
                if rem <u take then
                    take = rem
                end
                dst_p = ctx
                dst_p += Sha512Ctx.buf
                dst_p += blen
                idx = 0
                while idx <u take do
                    tmp0 = mem8[src + idx]
                    mem8[dst_p + idx] = tmp0
                    idx += 1
                end
                src += take
                rem -= take
                blen += take
                if blen == 128 then
                    a0 = ctx
                    a1 = ctx
                    a1 += Sha512Ctx.buf
                    invoke sha512_compress
                    blen = 0
                end
            end

            // Process full 128-byte blocks directly from input
            while rem >=u 128 do
                a0 = ctx
                a1 = src
                invoke sha512_compress
                src += 128
                rem -= 128
            end

            // Copy any remaining tail bytes (< 128) into ctx.buf
            if rem ~= 0 then
                dst_p = ctx
                dst_p += Sha512Ctx.buf
                dst_p += blen
                idx = 0
                while idx <u rem do
                    tmp0 = mem8[src + idx]
                    mem8[dst_p + idx] = tmp0
                    idx += 1
                end
                blen += rem
            end

            mem64[ctx + Sha512Ctx.buf_len] = blen
        end
        ret
    end

// sha512_final(ctx: *Sha512Ctx, out64: *u8)
align 16
sha512_final:
    do
        let ctx_in @ abi.arg0, out_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ctx @ abi.s0, out_p @ abi.s1, bits_hi @ abi.s2, bits_lo @ abi.s3
        let buf_p @ abi.arg2, blen @ abi.arg3, idx @ abi.arg4, j @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = ctx_in
            out_p = out_in

            // Compute 128-bit bit length = byte_count * 8
            tmp0 = mem64[ctx + Sha512Ctx.count_lo]
            tmp1 = mem64[ctx + Sha512Ctx.count_hi]
            bits_hi = tmp1
            bits_hi <<= 3
            bits_lo = tmp0
            bits_lo >>= 61
            bits_hi |= bits_lo
            bits_lo = tmp0
            bits_lo <<= 3

            blen = mem64[ctx + Sha512Ctx.buf_len]
            buf_p = ctx
            buf_p += Sha512Ctx.buf

            // Append 0x80 delimiter byte
            tmp0 = 0x80
            mem8[buf_p + blen] = tmp0
            blen += 1

            // If fewer than 16 bytes remain in this block, pad and compress now
            if blen >u 112 then
                tmp0 = 0
                while blen <u 128 do
                    mem8[buf_p + blen] = tmp0
                    blen += 1
                end
                a0 = ctx
                a1 = buf_p
                invoke sha512_compress
                blen = 0
            end

            // Zero-pad up to byte 112
            buf_p = ctx
            buf_p += Sha512Ctx.buf
            tmp0 = 0
            while blen <u 112 do
                mem8[buf_p + blen] = tmp0
                blen += 1
            end

            // Write 128-bit big-endian bit length at buf[112..127]
            idx = buf_p
            idx += 112
            tmp0 = bits_hi
            j = 8
            repeat
                j -= 1
                mem8[idx + j] = tmp0
                tmp0 >>= 8
            until j == 0

            idx = buf_p
            idx += 120
            tmp0 = bits_lo
            j = 8
            repeat
                j -= 1
                mem8[idx + j] = tmp0
                tmp0 >>= 8
            until j == 0

            // Final block compression
            a0 = ctx
            a1 = buf_p
            invoke sha512_compress

            // Serialize state[0..7] as 64 big-endian bytes into out64
            idx = 0
            buf_p = out_p
            while idx <u 8 do
                tmp0 = mem64[ctx + idx * 8]
                j = 8
                repeat
                    j -= 1
                    mem8[buf_p + j] = tmp0
                    tmp0 >>= 8
                until j == 0
                buf_p += 8
                idx += 1
            end

            // Scrub ctx.buf and ctx.buf_len
            buf_p = ctx
            buf_p += Sha512Ctx.buf
            idx = 0
            tmp0 = 0
            while idx <u 16 do
                mem64[buf_p + idx * 8] = tmp0
                idx += 1
            end
            mem64[ctx + Sha512Ctx.buf_len] = tmp0
        end
        ret
    end

// sha512_hash(data: *const u8, len: usize, out64: *u8)
align 16
sha512_hash:
    do
        let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let data_p @ abi.s0, len_v @ abi.s1, out_p @ abi.s2
        let ptr @ abi.arg3, idx @ abi.t0, zero @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: u8[216]), align 16
            data_p = data_in
            len_v = len_in
            out_p = out_in

            addr_stack @a0, frame.ctx
            invoke sha512_init

            addr_stack @a0, frame.ctx
            a1 = data_p
            a2 = len_v
            invoke sha512_update

            addr_stack @a0, frame.ctx
            a1 = out_p
            invoke sha512_final

            // Scrub local Sha512Ctx (216 bytes = 27 qwords)
            addr_stack @ptr, frame.ctx
            idx = 0
            zero = 0
            while idx <u 27 do
                mem64[ptr + idx * 8] = zero
                idx += 1
            end
        end
        ret
    end

// sha384_init(ctx: *Sha512Ctx)
align 16
sha384_init:
    do
        let ctx @ abi.arg0, iv_p @ abi.arg1, idx @ abi.arg2, tmp @ abi.t0
        if_arch aarch64
            addr @iv_p, sha384_iv
        elseif_arch x86
            lea @iv_p, [rel sha384_iv]
        end
        idx = 0
        while idx <u 8 do
            tmp = mem64[iv_p + idx * 8]
            mem64[ctx + idx * 8] = tmp
            idx += 1
        end
        tmp = 0
        mem64[ctx + Sha512Ctx.count_lo] = tmp
        mem64[ctx + Sha512Ctx.count_hi] = tmp
        mem64[ctx + Sha512Ctx.buf_len] = tmp
        ret
    end

// sha384_update(ctx: *Sha512Ctx, data: *const u8, len: usize)
align 16
sha384_update:
    do
        tail_invoke sha512_update
    end

// sha384_final(ctx: *Sha512Ctx, out48: *u8)
align 16
sha384_final:
    do
        let ctx_in @ abi.arg0, out_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let out_p @ abi.s0
        let ptr @ abi.arg2, idx @ abi.t0, tmp @ abi.t1

        frame save abi.lr, abi.s0, locals(tmp64: u8[64]), align 16
            out_p = out_in

            // Finalize into 64-byte stack temporary so out48 is never overrun
            addr_stack @a1, frame.tmp64
            invoke sha512_final

            // Copy only the first 48 bytes into out48
            addr_stack @ptr, frame.tmp64
            idx = 0
            while idx <u 48 do
                tmp = mem8[ptr + idx]
                mem8[out_p + idx] = tmp
                idx += 1
            end

            // Scrub tmp64 (8 qwords)
            idx = 0
            tmp = 0
            while idx <u 8 do
                mem64[ptr + idx * 8] = tmp
                idx += 1
            end
        end
        ret
    end

// sha384_hash(data: *const u8, len: usize, out48: *u8)
align 16
sha384_hash:
    do
        let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let data_p @ abi.s0, len_v @ abi.s1, out_p @ abi.s2
        let ptr @ abi.arg3, idx @ abi.t0, zero @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: u8[216]), align 16
            data_p = data_in
            len_v = len_in
            out_p = out_in

            addr_stack @a0, frame.ctx
            invoke sha384_init

            addr_stack @a0, frame.ctx
            a1 = data_p
            a2 = len_v
            invoke sha512_update

            addr_stack @a0, frame.ctx
            a1 = out_p
            invoke sha384_final

            // Scrub local Sha512Ctx (216 bytes = 27 qwords)
            addr_stack @ptr, frame.ctx
            idx = 0
            zero = 0
            while idx <u 27 do
                mem64[ptr + idx * 8] = zero
                idx += 1
            end
        end
        ret
    end

// hmac_sha512(key: *const u8, key_len: usize, msg: *const u8, msg_len: usize, out64: *u8)
align 16
hmac_sha512:
    do
        let key_in @ abi.arg0, klen_in @ abi.arg1, msg_in @ abi.arg2, mlen_in @ abi.arg3, out_in @ abi.arg4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let key_p @ abi.s0, klen @ abi.s1, msg_p @ abi.s2, mlen @ abi.s3, out_p @ abi.s4
        let ptr @ abi.arg3, idx @ abi.arg4, mask @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_pad: u8[128], inner: u8[64], ctx: u8[216]), align 16
            key_p = key_in
            klen = klen_in
            msg_p = msg_in
            mlen = mlen_in
            out_p = out_in

            // Zero k_pad[0..128)
            addr_stack @ptr, frame.k_pad
            idx = 0
            tmp0 = 0
            while idx <u 16 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end

            // RFC 2104: if key_len > 128, key = SHA-512(key); else copy key directly
            if klen >u 128 then
                a0 = key_p
                a1 = klen
                addr_stack @a2, frame.k_pad
                invoke sha512_hash
            else
                addr_stack @ptr, frame.k_pad
                idx = 0
                while idx <u klen do
                    tmp0 = mem8[key_p + idx]
                    mem8[ptr + idx] = tmp0
                    idx += 1
                end
            end

            // XOR k_pad with ipad (0x36)
            addr_stack @ptr, frame.k_pad
            mask = 0x36
            idx = 0
            while idx <u 128 do
                tmp0 = mem8[ptr + idx]
                tmp0 ~= mask
                mem8[ptr + idx] = tmp0
                idx += 1
            end

            // Inner hash: SHA-512((K ^ ipad) || msg)
            addr_stack @a0, frame.ctx
            invoke sha512_init

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.k_pad
            a2 = 128
            invoke sha512_update

            addr_stack @a0, frame.ctx
            a1 = msg_p
            a2 = mlen
            invoke sha512_update

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.inner
            invoke sha512_final

            // Flip k_pad from ipad (0x36) to opad (0x5c): 0x36 ^ 0x5c = 0x6a
            addr_stack @ptr, frame.k_pad
            mask = 0x6a
            idx = 0
            while idx <u 128 do
                tmp0 = mem8[ptr + idx]
                tmp0 ~= mask
                mem8[ptr + idx] = tmp0
                idx += 1
            end

            // Outer hash: SHA-512((K ^ opad) || inner)
            addr_stack @a0, frame.ctx
            invoke sha512_init

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.k_pad
            a2 = 128
            invoke sha512_update

            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.inner
            a2 = 64
            invoke sha512_update

            addr_stack @a0, frame.ctx
            a1 = out_p
            invoke sha512_final

            // Scrub k_pad (16 qwords), inner (8 qwords), ctx (27 qwords)
            addr_stack @ptr, frame.k_pad
            idx = 0
            tmp0 = 0
            while idx <u 16 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end
            addr_stack @ptr, frame.inner
            idx = 0
            while idx <u 8 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end
            addr_stack @ptr, frame.ctx
            idx = 0
            while idx <u 27 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end
        end
        ret
    end

// hkdf_sha512_extract(salt: *const u8, salt_len: usize, ikm: *const u8, ikm_len: usize, prk64: *u8)
align 16
hkdf_sha512_extract:
    do
        let salt @ abi.arg0, salt_len @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let idx @ abi.t0, zero @ abi.t1

        if salt ~= 0 then
            if salt_len ~= 0 then
                tail_invoke hmac_sha512
            end
        end

        // RFC 5869: if salt is NULL or empty, use HashLen (64) zero bytes
        frame save abi.lr, locals(zeros: u8[64]), align 16
            addr_stack @a0, frame.zeros
            idx = 0
            zero = 0
            while idx <u 8 do
                mem64[a0 + idx * 8] = zero
                idx += 1
            end
            a1 = 64
            invoke hmac_sha512
        end
        ret
    end

// hkdf_sha512_expand(prk64: *const u8, info: *const u8, info_len: usize, okm: *u8, okm_len: usize): bool
align 16
hkdf_sha512_expand:
    do
        let prk_in @ abi.arg0, info_in @ abi.arg1, ilen_in @ abi.arg2, okm_in @ abi.arg3, olen_in @ abi.arg4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let okm_cur @ abi.s0, okm_rem @ abi.s1, ctr @ abi.s2, info_p @ abi.s3, info_l @ abi.s4
        let ptr @ abi.arg3, idx @ abi.arg4, mask @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1
        let rv @ abi.ret0

        // RFC 5869: okm_len must be <= 255 * 64 = 16320
        tmp0 = 16320
        if olen_in >u tmp0 then
            rv = 0
            ret
        end
        if olen_in == 0 then
            rv = 1
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_pad: u8[128], t_buf: u8[64], inner: u8[64], ctx: u8[216], ctr_b: u64), align 16
            okm_cur = okm_in
            okm_rem = olen_in
            info_p = info_in
            info_l = ilen_in

            // Prepare k_pad = (prk64 || 0x00^64) ^ 0x36 (ipad)
            addr_stack @ptr, frame.k_pad
            mask = 0x36
            idx = 0
            while idx <u 64 do
                tmp0 = mem8[prk_in + idx]
                tmp0 ~= mask
                mem8[ptr + idx] = tmp0
                idx += 1
            end
            while idx <u 128 do
                mem8[ptr + idx] = mask
                idx += 1
            end

            ctr = 1
            while okm_rem ~= 0 do
                // Inner hash: SHA-512((PRK ^ ipad) || T(ctr-1) || info || ctr_byte)
                addr_stack @a0, frame.ctx
                invoke sha512_init

                addr_stack @a0, frame.ctx
                addr_stack @a1, frame.k_pad
                a2 = 128
                invoke sha512_update

                if ctr >u 1 then
                    addr_stack @a0, frame.ctx
                    addr_stack @a1, frame.t_buf
                    a2 = 64
                    invoke sha512_update
                end

                if info_l ~= 0 then
                    addr_stack @a0, frame.ctx
                    a1 = info_p
                    a2 = info_l
                    invoke sha512_update
                end

                mem8[stack + frame.ctr_b] = ctr
                addr_stack @a0, frame.ctx
                addr_stack @a1, frame.ctr_b
                a2 = 1
                invoke sha512_update

                addr_stack @a0, frame.ctx
                addr_stack @a1, frame.inner
                invoke sha512_final

                // Flip k_pad to opad (0x36 ^ 0x5c = 0x6a)
                addr_stack @ptr, frame.k_pad
                mask = 0x6a
                idx = 0
                while idx <u 128 do
                    tmp0 = mem8[ptr + idx]
                    tmp0 ~= mask
                    mem8[ptr + idx] = tmp0
                    idx += 1
                end

                // Outer hash: T(ctr) = SHA-512((PRK ^ opad) || inner)
                addr_stack @a0, frame.ctx
                invoke sha512_init

                addr_stack @a0, frame.ctx
                addr_stack @a1, frame.k_pad
                a2 = 128
                invoke sha512_update

                addr_stack @a0, frame.ctx
                addr_stack @a1, frame.inner
                a2 = 64
                invoke sha512_update

                addr_stack @a0, frame.ctx
                addr_stack @a1, frame.t_buf
                invoke sha512_final

                // Flip k_pad back to ipad for next block
                addr_stack @ptr, frame.k_pad
                mask = 0x6a
                idx = 0
                while idx <u 128 do
                    tmp0 = mem8[ptr + idx]
                    tmp0 ~= mask
                    mem8[ptr + idx] = tmp0
                    idx += 1
                end

                // Copy min(64, okm_rem) bytes from t_buf to okm_cur
                tmp1 = 64
                if okm_rem <u tmp1 then
                    tmp1 = okm_rem
                end
                addr_stack @ptr, frame.t_buf
                idx = 0
                while idx <u tmp1 do
                    tmp0 = mem8[ptr + idx]
                    mem8[okm_cur + idx] = tmp0
                    idx += 1
                end
                okm_cur += tmp1
                okm_rem -= tmp1
                ctr += 1
            end

            // Scrub k_pad (16 qwords), t_buf (8 qwords), inner (8 qwords), ctx (27 qwords), ctr_b (1 qword)
            tmp0 = 0
            addr_stack @ptr, frame.k_pad
            idx = 0
            while idx <u 16 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end
            addr_stack @ptr, frame.t_buf
            idx = 0
            while idx <u 8 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end
            addr_stack @ptr, frame.inner
            idx = 0
            while idx <u 8 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end
            addr_stack @ptr, frame.ctx
            idx = 0
            while idx <u 27 do
                mem64[ptr + idx * 8] = tmp0
                idx += 1
            end
            mem64[stack + frame.ctr_b] = tmp0
        end

        rv = 1
        ret
    end

end
