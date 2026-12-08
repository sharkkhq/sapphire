// std/crypto/sha256.asm — Layer 1: Dual-Arch FIPS 180-4 SHA-256, RFC 4231 HMAC-SHA256 & RFC 5869 HKDF-SHA256
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Supports both x86-64 (--target sysv_x64) and AArch64 (--target aapcs64 / darwin_a64).
// All routines are contract-verified by kyogre check --contracts.

if_arch x86
    bits 64
end

// ============================================================================
// Layer 0: Shared Constants & Context Struct (dual-arch)
// ============================================================================
DIGEST_SIZE = 32
BLOCK_SIZE  = 64

struct Sha256Ctx
    state:   u32[8]             // +0..31   h0..h7
    total:   u64                // +32..39  total message bytes hashed
    buf_len: u32                // +40..43  buffered bytes (0..63)
    pad0:    u32                // +44..47
    buf:     u8[64]             // +48..111 partial 64-byte block
end
assert Sha256Ctx.SIZE == 112

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract compress
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end

contract update
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end

contract finish
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end

contract hash
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end

contract hmac
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 928
    stack_net 0
end

contract hkdf_extract
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 992
    stack_net 0
end

contract hkdf_expand
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1360
    stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
sha256_iv:
    dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

align 16
sha256_k:
    dword 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    dword 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    dword 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    dword 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    dword 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    dword 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    dword 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    dword 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

// init(arg0=Sha256Ctx*)
align 16
init:
    do
        let ctx @ abi.arg0, iv_p @ abi.arg1, idx @ abi.arg2, tmp @ abi.t0
        if_arch aarch64
            addr @iv_p, sha256_iv
        elseif_arch x86
            lea @iv_p, [rel sha256_iv]
        end
        idx = 0
        while idx <u 8 do
            tmp = mem32[iv_p + idx * 4]
            mem32[ctx + idx * 4] = tmp
            idx += 1
        end
        tmp = 0
        mem64[ctx + Sha256Ctx.total] = tmp
        mem32[ctx + Sha256Ctx.buf_len] = tmp
        ret
    end

// compress(arg0=u32[8]* state, arg1=u8[64]* block)
align 16
compress:
    do
        let st_in @ abi.arg0, blk @ abi.arg1
        let idx @ abi.arg2, w_p @ abi.arg3, t1 @ abi.arg4, t2 @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1
        let a @ abi.s0, b @ abi.s1, c @ abi.s2, d @ abi.s3, e @ abi.s4, f @ abi.s5
        let g @ abi.arg0, h @ abi.arg1

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(w: u32[64], st_p: u64, k_p: u64), align 16
            mem64[stack + frame.st_p] = st_in
            if_arch aarch64
                addr @tmp0, sha256_k
            elseif_arch x86
                lea @tmp0, [rel sha256_k]
            end
            mem64[stack + frame.k_p] = tmp0
            addr_stack @w_p, frame.w

            // 1. Load 16 big-endian u32 words from block into w[0..15]
            idx = 0
            while idx <u 16 do
                t1 = mem8[blk + 0]
                t1 <<= 8
                tmp0 = mem8[blk + 1]
                t1 |= tmp0
                t1 <<= 8
                tmp0 = mem8[blk + 2]
                t1 |= tmp0
                t1 <<= 8
                tmp0 = mem8[blk + 3]
                t1 |= tmp0
                mem32[w_p + idx * 4] = t1
                blk += 4
                idx += 1
            end

            // 2. Message schedule expansion w[16..63]
            //    s0(x) = ROTR32(x, 7)  ^ ROTR32(x, 18) ^ (x >> 3)
            //    s1(x) = ROTR32(x, 17) ^ ROTR32(x, 19) ^ (x >> 10)
            //    w[i]  = w[i-16] + s0(w[i-15]) + w[i-7] + s1(w[i-2])
            idx = 16
            while idx <u 64 do
                // x = w[idx - 15] (zero-extended u32)
                tmp0 = idx
                tmp0 -= 15
                b = mem32[w_p + tmp0 * 4]
                a = b
                a >>= 7
                tmp1 = b
                tmp1 <<= 25
                a |= tmp1
                t1 = b
                t1 >>= 18
                tmp1 = b
                tmp1 <<= 14
                t1 |= tmp1
                a ~= t1
                t1 = b
                t1 >>= 3
                a ~= t1

                // y = w[idx - 2] (zero-extended u32)
                tmp0 = idx
                tmp0 -= 2
                b = mem32[w_p + tmp0 * 4]
                c = b
                c >>= 17
                tmp1 = b
                tmp1 <<= 15
                c |= tmp1
                t1 = b
                t1 >>= 19
                tmp1 = b
                tmp1 <<= 13
                t1 |= tmp1
                c ~= t1
                t1 = b
                t1 >>= 10
                c ~= t1

                a += c
                tmp0 = idx
                tmp0 -= 16
                tmp1 = mem32[w_p + tmp0 * 4]
                a += tmp1
                tmp0 = idx
                tmp0 -= 7
                tmp1 = mem32[w_p + tmp0 * 4]
                a += tmp1
                mem32[w_p + idx * 4] = a
                idx += 1
            end

            // 3. Load working variables a..h = state[0..7] (all zero-extended u32)
            tmp0 = mem64[stack + frame.st_p]
            a = mem32[tmp0 + 0]
            b = mem32[tmp0 + 4]
            c = mem32[tmp0 + 8]
            d = mem32[tmp0 + 12]
            e = mem32[tmp0 + 16]
            f = mem32[tmp0 + 20]
            g = mem32[tmp0 + 24]
            h = mem32[tmp0 + 28]

            // 4. 64 compression rounds
            idx = 0
            while idx <u 64 do
                // T1 = h + Sigma1(e) + Ch(e,f,g) + K[idx] + W[idx]
                t1 = h

                // Sigma1(e) = ROTR32(e, 6) ^ ROTR32(e, 11) ^ ROTR32(e, 25)
                tmp0 = e
                tmp0 >>= 6
                tmp1 = e
                tmp1 <<= 26
                tmp0 |= tmp1

                t2 = e
                t2 >>= 11
                tmp1 = e
                tmp1 <<= 21
                t2 |= tmp1
                tmp0 ~= t2

                t2 = e
                t2 >>= 25
                tmp1 = e
                tmp1 <<= 7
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
                tmp0 = mem32[w_p + idx * 4]
                t1 += tmp0
                tmp1 = mem64[stack + frame.k_p]
                tmp0 = mem32[tmp1 + idx * 4]
                t1 += tmp0

                // T2 = Sigma0(a) + Maj(a, b, c)
                // Sigma0(a) = ROTR32(a, 2) ^ ROTR32(a, 13) ^ ROTR32(a, 22)
                t2 = a
                t2 >>= 2
                tmp1 = a
                tmp1 <<= 30
                t2 |= tmp1

                tmp0 = a
                tmp0 >>= 13
                tmp1 = a
                tmp1 <<= 19
                tmp0 |= tmp1
                t2 ~= tmp0

                tmp0 = a
                tmp0 >>= 22
                tmp1 = a
                tmp1 <<= 10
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

                // Rotate state; mask new a and e to u32 so ROTR32 inputs stay zero-extended
                h = g
                g = f
                f = e
                e = d
                e += t1
                e <<= 32
                e >>= 32
                d = c
                c = b
                b = a
                a = t1
                a += t2
                a <<= 32
                a >>= 32

                idx += 1
            end

            // 5. Add back into state[0..7]
            tmp0 = mem64[stack + frame.st_p]
            tmp1 = mem32[tmp0 + 0]
            tmp1 += a
            mem32[tmp0 + 0] = tmp1

            tmp1 = mem32[tmp0 + 4]
            tmp1 += b
            mem32[tmp0 + 4] = tmp1

            tmp1 = mem32[tmp0 + 8]
            tmp1 += c
            mem32[tmp0 + 8] = tmp1

            tmp1 = mem32[tmp0 + 12]
            tmp1 += d
            mem32[tmp0 + 12] = tmp1

            tmp1 = mem32[tmp0 + 16]
            tmp1 += e
            mem32[tmp0 + 16] = tmp1

            tmp1 = mem32[tmp0 + 20]
            tmp1 += f
            mem32[tmp0 + 20] = tmp1

            tmp1 = mem32[tmp0 + 24]
            tmp1 += g
            mem32[tmp0 + 24] = tmp1

            tmp1 = mem32[tmp0 + 28]
            tmp1 += h
            mem32[tmp0 + 28] = tmp1
        end
        ret
    end

// update(arg0=Sha256Ctx*, arg1=const u8* data, arg2=len)
align 16
update:
    do
        let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1
        let dst_p @ abi.arg3, take @ abi.arg4, idx @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1
        let ctx @ abi.s0, src @ abi.s1, rem @ abi.s2, blen @ abi.s3

        if len_in == 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = ctx_in
            src = data_in
            rem = len_in

            tmp0 = mem64[ctx + Sha256Ctx.total]
            tmp0 += rem
            mem64[ctx + Sha256Ctx.total] = tmp0

            blen = mem32[ctx + Sha256Ctx.buf_len]

            // Fill partial buffer if non-empty
            if blen ~= 0 then
                take = 64
                take -= blen
                if rem <u take then
                    take = rem
                end
                dst_p = ctx
                dst_p += Sha256Ctx.buf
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
                if blen == 64 then
                    a0 = ctx
                    a1 = ctx
                    a1 += Sha256Ctx.buf
                    invoke compress
                    blen = 0
                end
            end

            // Process full 64-byte blocks directly from input
            while rem >=u 64 do
                a0 = ctx
                a1 = src
                invoke compress
                src += 64
                rem -= 64
            end

            // Copy remaining tail (< 64 bytes) into buf
            if rem ~= 0 then
                dst_p = ctx
                dst_p += Sha256Ctx.buf
                idx = 0
                while idx <u rem do
                    tmp0 = mem8[src + idx]
                    mem8[dst_p + idx] = tmp0
                    idx += 1
                end
                blen = rem
            end

            mem32[ctx + Sha256Ctx.buf_len] = blen
        end
        ret
    end

// finish(arg0=Sha256Ctx*, arg1=u8[32]* out)
align 16
finish:
    do
        let ctx_in @ abi.arg0, out_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let blen @ abi.arg2, buf_p @ abi.arg3, idx @ abi.arg4, wval @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1
        let ctx @ abi.s0, outp @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            ctx = ctx_in
            outp = out_in

            blen = mem32[ctx + Sha256Ctx.buf_len]
            buf_p = ctx
            buf_p += Sha256Ctx.buf
            tmp0 = 0x80
            mem8[buf_p + blen] = tmp0
            blen += 1

            tmp0 = 0
            if blen >u 56 then
                while blen <u 64 do
                    mem8[buf_p + blen] = tmp0
                    blen += 1
                end
                a0 = ctx
                a1 = ctx
                a1 += Sha256Ctx.buf
                invoke compress
                blen = 0
                buf_p = ctx
                buf_p += Sha256Ctx.buf
                tmp0 = 0
            end

            while blen <u 56 do
                mem8[buf_p + blen] = tmp0
                blen += 1
            end

            // Write 64-bit big-endian bit length at buf[56..63]
            wval = mem64[ctx + Sha256Ctx.total]
            wval <<= 3
            idx = 8
            while idx ~= 0 do
                idx -= 1
                tmp0 = idx
                tmp0 += 56
                mem8[buf_p + tmp0] = wval
                wval >>= 8
            end

            a0 = ctx
            a1 = ctx
            a1 += Sha256Ctx.buf
            invoke compress

            // Output 8 big-endian u32 words
            idx = 0
            while idx <u 8 do
                wval = mem32[ctx + idx * 4]
                tmp0 = idx
                tmp0 <<= 2
                tmp1 = wval
                tmp1 >>= 24
                mem8[outp + tmp0] = tmp1
                tmp0 += 1
                tmp1 = wval
                tmp1 >>= 16
                mem8[outp + tmp0] = tmp1
                tmp0 += 1
                tmp1 = wval
                tmp1 >>= 8
                mem8[outp + tmp0] = tmp1
                tmp0 += 1
                mem8[outp + tmp0] = wval
                idx += 1
            end
        end
        ret
    end

// hash(arg0=data, arg1=len, arg2=u8[32]* out)
align 16
hash:
    do
        let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: Sha256Ctx), align 16
            dp = data_in
            dlen = len_in
            outp = out_in
            addr_stack @a0, frame.ctx
            invoke init
            addr_stack @a0, frame.ctx
            a1 = dp
            a2 = dlen
            invoke update
            addr_stack @a0, frame.ctx
            a1 = outp
            invoke finish
        end
        ret
    end

// hmac(arg0=key, arg1=key_len, arg2=msg, arg3=msg_len, arg4=u8[32]* out)
// RFC 4231 HMAC-SHA256 (handles arbitrary key lengths including > 64 bytes).
align 16
hmac:
    do
        let key_in @ abi.arg0, klen_in @ abi.arg1, msg_in @ abi.arg2
        let mlen_in @ abi.arg3, out_in @ abi.arg4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let idx @ abi.arg3, kp @ abi.arg4, pp @ abi.arg5
        let tmp0 @ abi.t0, tmp1 @ abi.t1
        let key @ abi.s0, klen @ abi.s1, msg @ abi.s2, mlen @ abi.s3, outp @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: Sha256Ctx, kblk: u8[64], ipad: u8[64], inner: u8[32]), align 16
            key = key_in
            klen = klen_in
            msg = msg_in
            mlen = mlen_in
            outp = out_in

            // Zero kblk[64]
            addr_stack @kp, frame.kblk
            tmp0 = 0
            idx = 0
            while idx <u 8 do
                mem64[kp + idx * 8] = tmp0
                idx += 1
            end

            if klen >u 64 then
                a0 = key
                a1 = klen
                addr_stack @a2, frame.kblk
                invoke hash
            else
                idx = 0
                while idx <u klen do
                    tmp0 = mem8[key + idx]
                    mem8[kp + idx] = tmp0
                    idx += 1
                end
            end

            // Inner hash: SHA256((kblk ^ 0x36) || msg)
            addr_stack @kp, frame.kblk
            addr_stack @pp, frame.ipad
            tmp1 = 0x36
            idx = 0
            while idx <u 64 do
                tmp0 = mem8[kp + idx]
                tmp0 ~= tmp1
                mem8[pp + idx] = tmp0
                idx += 1
            end

            addr_stack @a0, frame.ctx
            invoke init
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.ipad
            a2 = 64
            invoke update
            addr_stack @a0, frame.ctx
            a1 = msg
            a2 = mlen
            invoke update
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.inner
            invoke finish

            // Outer hash: SHA256((kblk ^ 0x5c) || inner)
            addr_stack @kp, frame.kblk
            addr_stack @pp, frame.ipad
            tmp1 = 0x5c
            idx = 0
            while idx <u 64 do
                tmp0 = mem8[kp + idx]
                tmp0 ~= tmp1
                mem8[pp + idx] = tmp0
                idx += 1
            end

            addr_stack @a0, frame.ctx
            invoke init
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.ipad
            a2 = 64
            invoke update
            addr_stack @a0, frame.ctx
            addr_stack @a1, frame.inner
            a2 = 32
            invoke update
            addr_stack @a0, frame.ctx
            a1 = outp
            invoke finish
        end
        ret
    end

// hkdf_extract(arg0=salt, arg1=salt_len, arg2=ikm, arg3=ikm_len, arg4=u8[32]* prk_out)
// RFC 5869 Section 2.2: PRK = HMAC-SHA256(salt (or 32 zero bytes if salt_len==0), IKM)
align 16
hkdf_extract:
    do
        let salt @ abi.arg0, salt_len @ abi.arg1
        let tmp0 @ abi.t0, z_p @ abi.t1

        frame save abi.lr, locals(zsalt: u8[32]), align 16
            if salt_len == 0 then
                addr_stack @z_p, frame.zsalt
                tmp0 = 0
                mem64[z_p + 0] = tmp0
                mem64[z_p + 8] = tmp0
                mem64[z_p + 16] = tmp0
                mem64[z_p + 24] = tmp0
                salt = z_p
                salt_len = 32
            end
            invoke hmac
        end
        ret
    end

// hkdf_expand(arg0=u8[32]* prk, arg1=info, arg2=info_len, arg3=okm_out, arg4=okm_len) -> ret0=1 ok / 0 err
// RFC 5869 Section 2.3: supports okm_len <= 255*32 (8160 bytes) and info_len <= 256.
align 16
hkdf_expand:
    do
        let retv @ abi.ret0
        let prk_in @ abi.arg0, info_in @ abi.arg1, ilen_in @ abi.arg2
        let okm_in @ abi.arg3, olen_in @ abi.arg4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let tmp0 @ abi.t0, tmp1 @ abi.t1, tp @ abi.arg5
        let prk @ abi.s0, info @ abi.s1, ilen @ abi.s2, okm @ abi.s3
        let rem @ abi.s4, ctr @ abi.s5

        movi @tmp0, 8160
        if olen_in >u tmp0 then
            retv = 0
            ret
        end
        if ilen_in >u 256 then
            retv = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(t_prev: u8[32], msg: u8[304]), align 16
            prk = prk_in
            info = info_in
            ilen = ilen_in
            okm = okm_in
            rem = olen_in
            ctr = 1

            while rem ~= 0 do
                addr_stack @a2, frame.msg
                a3 = 0
                if ctr ~= 1 then
                    // Prepend T(i-1) (32 bytes)
                    addr_stack @tp, frame.t_prev
                    tmp0 = 0
                    while tmp0 <u 4 do
                        tmp1 = mem64[tp + tmp0 * 8]
                        mem64[a2 + tmp0 * 8] = tmp1
                        tmp0 += 1
                    end
                    a3 = 32
                end
                // Append info[0..ilen-1]
                tmp0 = 0
                while tmp0 <u ilen do
                    tmp1 = mem8[info + tmp0]
                    mem8[a2 + a3] = tmp1
                    a3 += 1
                    tmp0 += 1
                end
                // Append counter byte
                mem8[a2 + a3] = ctr
                a3 += 1

                a0 = prk
                a1 = 32
                addr_stack @a4, frame.t_prev
                invoke hmac

                // Copy min(32, rem) bytes from t_prev to okm
                a4 = rem
                if a4 >u 32 then
                    a4 = 32
                end
                addr_stack @tp, frame.t_prev
                tmp0 = 0
                while tmp0 <u a4 do
                    tmp1 = mem8[tp + tmp0]
                    mem8[okm + tmp0] = tmp1
                    tmp0 += 1
                end
                okm += a4
                rem -= a4
                ctr += 1
            end
        end
        retv = 1
        ret
    end

end

// ============================================================================
// x86-64 Hardware-Accelerated SHA-NI Region (text_shani)
// ============================================================================
if_arch x86_64

contract compress_blocks_shani
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rsi, rdx, r8, xmm0..xmm11, flags
    stack_max 0
    stack_net 0
end

contract update_shani
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm11, flags
    stack_max 64
    stack_net 0
end

contract hash_shani
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm11, flags
    stack_max 576
    stack_net 0
end

// Hardware-accelerated x86-64 SHA-NI region (explicitly gate via std/simd/cpu.asm::has_sha_ni).
// Processes arbitrary block counts keeping state in XMM5/XMM6 across the entire loop (~2.5+ GiB/s on Zen 4).
region text_shani, align=16, requires=sse41+shani

align 16
sha256_bswap_mask:
    byte 3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12

// compress_blocks_shani(rdi=Sha256Ctx*, rsi=const u8* blocks, rdx=num_blocks)
align 16
compress_blocks_shani:
    test rdx, rdx
    jz .done
    lea r8, [rel sha256_k]
    movdqa xmm11, oword [rel sha256_bswap_mask]

    // Load h[0..7] -> STATE0 (xmm5 = {f,e,b,a}), STATE1 (xmm6 = {h,g,d,c})
    movdqu xmm5, oword [rdi]
    movdqu xmm6, oword [rdi + 16]
    pshufd xmm5, xmm5, 0xb1
    pshufd xmm6, xmm6, 0x1b
    movdqa xmm7, xmm5
    palignr xmm5, xmm6, 8
    pblendw xmm6, xmm7, 0xf0

.blk_lp:
    movdqa xmm9, xmm5               // ABEF_SAVE
    movdqa xmm10, xmm6              // CDGH_SAVE

    // Rounds 0..3
    movdqu xmm1, oword [rsi + 0]
    pshufb xmm1, xmm11
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 0]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    // Rounds 4..7
    movdqu xmm2, oword [rsi + 16]
    pshufb xmm2, xmm11
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 16]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm1, xmm2

    // Rounds 8..11
    movdqu xmm3, oword [rsi + 32]
    pshufb xmm3, xmm11
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 32]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm2, xmm3

    // Rounds 12..15
    movdqu xmm4, oword [rsi + 48]
    pshufb xmm4, xmm11
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 48]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm4
    palignr xmm8, xmm3, 4
    paddd xmm1, xmm8
    sha256msg2 xmm1, xmm4
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm3, xmm4

    // Rounds 16..19
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 64]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm1
    palignr xmm8, xmm4, 4
    paddd xmm2, xmm8
    sha256msg2 xmm2, xmm1
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm4, xmm1

    // Rounds 20..23
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 80]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm2
    palignr xmm8, xmm1, 4
    paddd xmm3, xmm8
    sha256msg2 xmm3, xmm2
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm1, xmm2

    // Rounds 24..27
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 96]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm3
    palignr xmm8, xmm2, 4
    paddd xmm4, xmm8
    sha256msg2 xmm4, xmm3
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm2, xmm3

    // Rounds 28..31
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 112]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm4
    palignr xmm8, xmm3, 4
    paddd xmm1, xmm8
    sha256msg2 xmm1, xmm4
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm3, xmm4

    // Rounds 32..35
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 128]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm1
    palignr xmm8, xmm4, 4
    paddd xmm2, xmm8
    sha256msg2 xmm2, xmm1
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm4, xmm1

    // Rounds 36..39
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 144]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm2
    palignr xmm8, xmm1, 4
    paddd xmm3, xmm8
    sha256msg2 xmm3, xmm2
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm1, xmm2

    // Rounds 40..43
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 160]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm3
    palignr xmm8, xmm2, 4
    paddd xmm4, xmm8
    sha256msg2 xmm4, xmm3
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm2, xmm3

    // Rounds 44..47
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 176]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm4
    palignr xmm8, xmm3, 4
    paddd xmm1, xmm8
    sha256msg2 xmm1, xmm4
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm3, xmm4

    // Rounds 48..51
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 192]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm1
    palignr xmm8, xmm4, 4
    paddd xmm2, xmm8
    sha256msg2 xmm2, xmm1
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm4, xmm1

    // Rounds 52..55
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 208]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm2
    palignr xmm8, xmm1, 4
    paddd xmm3, xmm8
    sha256msg2 xmm3, xmm2
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    // Rounds 56..59
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 224]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm3
    palignr xmm8, xmm2, 4
    paddd xmm4, xmm8
    sha256msg2 xmm4, xmm3
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    // Rounds 60..63
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 240]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    paddd xmm5, xmm9
    paddd xmm6, xmm10
    add rsi, 64
    sub rdx, 1
    jnz .blk_lp

    // Un-shuffle back to h[0..7] = {a,b,c,d}, {e,f,g,h}
    pshufd xmm5, xmm5, 0x1b
    pshufd xmm6, xmm6, 0xb1
    movdqa xmm7, xmm5
    pblendw xmm5, xmm6, 0xf0
    palignr xmm6, xmm7, 8
    movdqu oword [rdi], xmm5
    movdqu oword [rdi + 16], xmm6
.done:
    ret

// update_shani(rdi=Sha256Ctx*, rsi=const u8* data, rdx=len)
align 16
update_shani:
    frame save rbx, r12, r13, align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        add [rbx + Sha256Ctx.total], r13

        mov ecx, [rbx + Sha256Ctx.buf_len]
        test ecx, ecx
        jz .full_blks
    .fill_lp:
        test r13, r13
        jz .store_blen
        mov al, [r12]
        mov [rbx + Sha256Ctx.buf + rcx], al
        add r12, 1
        sub r13, 1
        add ecx, 1
        cmp ecx, 64
        jb .fill_lp
        mov dword [rbx + Sha256Ctx.buf_len], 0
        mov rdi, rbx
        lea rsi, [rbx + Sha256Ctx.buf]
        mov edx, 1
        call compress_blocks_shani
        jmp .full_blks
    .store_blen:
        mov [rbx + Sha256Ctx.buf_len], ecx
        jmp .done

    .full_blks:
        mov rdx, r13
        shr rdx, 6
        test rdx, rdx
        jz .tail
        mov rdi, rbx
        mov rsi, r12
        call compress_blocks_shani
        mov rax, r13
        and rax, -64
        add r12, rax
        and r13d, 63

    .tail:
        test r13, r13
        jz .done
        xor ecx, ecx
    .tail_lp:
        mov al, [r12 + rcx]
        mov [rbx + Sha256Ctx.buf + rcx], al
        add ecx, 1
        cmp rcx, r13
        jb .tail_lp
        mov [rbx + Sha256Ctx.buf_len], r13d
    .done:
    end
    ret

// hash_shani(rdi=data, rsi=len, rdx=u8[32]* out)
align 16
hash_shani:
    frame save rbx, r12, r13, locals(ctx: Sha256Ctx), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.ctx]
        call init
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call update_shani
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        call finish
    end
    ret

end
end
