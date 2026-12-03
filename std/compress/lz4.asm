// std/compress/lz4.asm — Layer 1: Bounded Standard LZ4 Block Codec
// Dependencies: none (genuinely freestanding, caller-owned 4 KiB scratch, zero global state)
// Regions: text

if_arch x86
    bits 64
end

LZ4_SCRATCH_BYTES = 4096        // 1024 * u32 hash table, caller-aligned to 4/8 bytes
LZ4_HASH_BITS     = 10
LZ4_HASH_SIZE     = 1 << LZ4_HASH_BITS
LZ4_MIN_MATCH     = 4
LZ4_LAST_LITS     = 5
LZ4_MFLIMIT       = 12

// hydro: function lz4_compress_bound(src_len: usize): usize
contract lz4_compress_bound
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function lz4_compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u32): (usize, bool)
contract lz4_compress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// hydro: function lz4_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract lz4_decompress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, flags
    stack_max 48
    stack_net 0
end

region text, align=16
lz4_compress_bound:
    do
        let src_len @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
        tmp = src_len
        tmp >>= 8
        res := src_len
        res += tmp
        res += 16
        ret
    end

lz4_compress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_ip @ abi.s1, s_op @ abi.s2, s_dst_end @ abi.s3, s_scratch @ abi.s4, s_mflimit @ abi.s5

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(src_len: u64, dst_base: u64, match_limit: u64, anchor: u64)
            // Validate scratch pointer first
            if a4 == 0 then
                goto .lc_err
            end
            // Empty input -> (0, 1)
            if a1 == 0 then
                r0 = 0
                r1 = 1
                goto .lc_done
            end
            // Non-empty input requires non-null src and dst
            if a0 == 0 then
                goto .lc_err
            end
            if a2 == 0 then
                goto .lc_err
            end
            // Reject src_len >= 4 GiB (u32 hash table offsets)
            t0 = a1
            t0 >>= 32
            if t0 ~= 0 then
                goto .lc_err
            end
            // Compute dst_end and check pointer wraparound
            s_dst_end = a2
            s_dst_end += a3
            if s_dst_end <u a2 then
                goto .lc_err
            end

            s_src = a0
            s_op = a2
            s_scratch = a4
            mem64[stack + frame.src_len] = a1
            mem64[stack + frame.dst_base] = a2
            t0 = 0
            mem64[stack + frame.anchor] = t0

            // Zero caller-owned 4 KiB scratch hash table (512 qwords)
            t1 = 512
            a0 = s_scratch
            while t1 ~= 0 do
                mem64[a0] = t0
                a0 += 8
                t1 -= 1
            end

            // If src_len < MFLIMIT (12), emit all bytes as last literals
            if a1 <u LZ4_MFLIMIT then
                goto .lc_last_literals
            end

            t0 = a1
            t0 -= LZ4_LAST_LITS
            mem64[stack + frame.match_limit] = t0
            s_mflimit = a1
            s_mflimit -= LZ4_MFLIMIT

            // Construct Knuth hash multiplier 0x9e3779b1 in a5 (preserved across scan loop)
            a5 = 0x9e37
            a5:32 <<= 16
            t0 = 0x79b1
            a5:32 |= t0:32

            // Hash position 0 into scratch table; start scanning at ip = 1
            a0 = mem32[s_src]
            a0:32 *= a5:32
            a0:32 >>= 22
            t0 = 0
            mem32[s_scratch + a0 * 4] = t0:32

            s_ip = 1
        .lc_loop:
            if s_ip >u s_mflimit then
                goto .lc_last_literals
            end

            // Hash 4 bytes at src[ip]
            a0 = mem32[s_src + s_ip]
            a1:32 = a0:32
            a1:32 *= a5:32
            a1:32 >>= 22
            a2 = mem32[s_scratch + a1 * 4]      // ref = hash_tbl[h]
            mem32[s_scratch + a1 * 4] = s_ip:32 // hash_tbl[h] = ip

            // Check offset: 1 <= ip - ref <= 65535 and dword[src + ref] == dword[src + ip]
            a3 = s_ip
            a3 -= a2                            // offset = ip - ref
            if a3 == 0 then
                goto .lc_next_ip
            end
            t0 = a3
            t0 >>= 16
            if t0 ~= 0 then
                goto .lc_next_ip
            end
            t0 = mem32[s_src + a2]
            if a0:32 ~= t0:32 then
                goto .lc_next_ip
            end

            // Match found! Extend match length from LZ4_MIN_MATCH (4) up to match_limit
            // a2 = ref, a3 = offset (preserved), a4 = mlen
            a4 = LZ4_MIN_MATCH
            a1 = mem64[stack + frame.match_limit]
            a1 -= s_ip
            a1 -= LZ4_MIN_MATCH                 // rem = match_limit - (ip + 4)
            a0 = s_src
            a0 += s_ip
            a0 += LZ4_MIN_MATCH                 // p1 = src + ip + 4
            a2 += s_src
            a2 += LZ4_MIN_MATCH                 // p2 = src + ref + 4

            while a1 >=u 8 do
                t0 = mem64[a0]
                t1 = mem64[a2]
                if t0 ~= t1 then
                    goto .lc_ext_byte
                end
                a0 += 8
                a2 += 8
                a4 += 8
                a1 -= 8
            end
        .lc_ext_byte:
            while a1 ~= 0 do
                t0 = mem8[a0]
                t1 = mem8[a2]
                if t0 ~= t1 then
                    goto .lc_emit_seq
                end
                a0 += 1
                a2 += 1
                a4 += 1
                a1 -= 1
            end
            goto .lc_emit_seq

        .lc_next_ip:
            s_ip += 1
            goto .lc_loop

        .lc_emit_seq:
            // a3 = offset (1..65535), a4 = mlen (>= 4), a5 = hash_mul (untouched)
            // lit_len = ip - anchor
            a0 = s_ip
            t0 = mem64[stack + frame.anchor]
            a0 -= t0

            // Reserve token byte
            if s_op >=u s_dst_end then
                goto .lc_err
            end
            t1 = s_op                           // token_ptr
            s_op += 1

            // Encode lit_len high nibble + extension bytes
            if a0 <u 15 then
                t0 = a0
                t0 <<= 4
                mem8[t1] = t0:32
            else
                t0 = 0xf0
                mem8[t1] = t0:32
                a1 = a0
                a1 -= 15
                while a1 >=u 255 do
                    if s_op >=u s_dst_end then
                        goto .lc_err
                    end
                    t0 = 255
                    mem8[s_op] = t0:32
                    s_op += 1
                    a1 -= 255
                end
                if s_op >=u s_dst_end then
                    goto .lc_err
                end
                mem8[s_op] = a1:32
                s_op += 1
            end

            // Copy lit_len literal bytes from src + anchor to s_op
            t0 = s_dst_end
            t0 -= s_op
            if a0 >u t0 then
                goto .lc_err
            end
            if a0 ~= 0 then
                a2 = mem64[stack + frame.anchor]
                a2 += s_src
                a1 = a0
                while a1 >=u 8 do
                    t0 = mem64[a2]
                    mem64[s_op] = t0
                    a2 += 8
                    s_op += 8
                    a1 -= 8
                end
                while a1 ~= 0 do
                    t0 = mem8[a2]
                    mem8[s_op] = t0:32
                    a2 += 1
                    s_op += 1
                    a1 -= 1
                end
            end

            // Emit 2-byte little-endian offset
            t0 = s_dst_end
            t0 -= s_op
            if t0 <u 2 then
                goto .lc_err
            end
            mem16[s_op] = a3:32
            s_op += 2

            // Encode (mlen - 4) low nibble into token_ptr (t1) + extension bytes
            a1 = a4
            a1 -= LZ4_MIN_MATCH
            if a1 <u 15 then
                t0 = mem8[t1]
                t0 |= a1
                mem8[t1] = t0:32
            else
                t0 = mem8[t1]
                t0 |= 0x0f
                mem8[t1] = t0:32
                a1 -= 15
                while a1 >=u 255 do
                    if s_op >=u s_dst_end then
                        goto .lc_err
                    end
                    t0 = 255
                    mem8[s_op] = t0:32
                    s_op += 1
                    a1 -= 255
                end
                if s_op >=u s_dst_end then
                    goto .lc_err
                end
                mem8[s_op] = a1:32
                s_op += 1
            end

            // Advance ip and anchor
            s_ip += a4
            mem64[stack + frame.anchor] = s_ip
            goto .lc_loop

        .lc_last_literals:
            // Emit remaining bytes [anchor .. src_len) as final literals-only sequence
            a0 = mem64[stack + frame.src_len]
            t0 = mem64[stack + frame.anchor]
            a0 -= t0                            // last_lit_len

            if s_op >=u s_dst_end then
                goto .lc_err
            end
            if a0 <u 15 then
                t0 = a0
                t0 <<= 4
                mem8[s_op] = t0:32
                s_op += 1
            else
                t0 = 0xf0
                mem8[s_op] = t0:32
                s_op += 1
                a1 = a0
                a1 -= 15
                while a1 >=u 255 do
                    if s_op >=u s_dst_end then
                        goto .lc_err
                    end
                    t0 = 255
                    mem8[s_op] = t0:32
                    s_op += 1
                    a1 -= 255
                end
                if s_op >=u s_dst_end then
                    goto .lc_err
                end
                mem8[s_op] = a1:32
                s_op += 1
            end

            t0 = s_dst_end
            t0 -= s_op
            if a0 >u t0 then
                goto .lc_err
            end
            if a0 ~= 0 then
                a2 = mem64[stack + frame.anchor]
                a2 += s_src
                a1 = a0
                while a1 >=u 8 do
                    t0 = mem64[a2]
                    mem64[s_op] = t0
                    a2 += 8
                    s_op += 8
                    a1 -= 8
                end
                while a1 ~= 0 do
                    t0 = mem8[a2]
                    mem8[s_op] = t0:32
                    a2 += 1
                    s_op += 1
                    a1 -= 1
                end
            end

            t0 = s_op
            t1 = mem64[stack + frame.dst_base]
            t0 -= t1
            r0 = t0
            r1 = 1
            goto .lc_done

        .lc_err:
            r0 = 0
            r1 = 0
        .lc_done:
        end
        ret
    end

lz4_decompress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_dst_base @ abi.s4, s_tok @ abi.s5

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5
            // Empty input -> (0, 1)
            if a1 == 0 then
                r0 = 0
                r1 = 1
                goto .ld_ret
            end
            if a0 == 0 then
                goto .ld_err
            end
            if a2 == 0 then
                goto .ld_err
            end

            s_ip = a0
            s_iend = a0
            s_iend += a1
            if s_iend <u s_ip then
                goto .ld_err
            end
            s_op = a2
            s_dst_base = a2
            s_oend = a2
            s_oend += a3
            if s_oend <u s_op then
                goto .ld_err
            end

        .ld_loop:
            if s_ip >=u s_iend then
                goto .ld_done
            end

            // Read token byte
            s_tok = mem8[s_ip]
            s_ip += 1

            // Decode literal length = (token >> 4) + extension bytes
            a0 = s_tok
            a0 >>= 4
            if a0 == 15 then
                repeat
                    if s_ip >=u s_iend then
                        goto .ld_err
                    end
                    a1 = mem8[s_ip]
                    s_ip += 1
                    a0 += a1
                until a1 ~= 255
            end

            // Bounds-check literal copy against both input and output
            t0 = s_iend
            t0 -= s_ip
            if a0 >u t0 then
                goto .ld_err
            end
            t0 = s_oend
            t0 -= s_op
            if a0 >u t0 then
                goto .ld_err
            end

            // Copy literal bytes
            while a0 >=u 8 do
                t0 = mem64[s_ip]
                mem64[s_op] = t0
                s_ip += 8
                s_op += 8
                a0 -= 8
            end
            while a0 ~= 0 do
                t0 = mem8[s_ip]
                mem8[s_op] = t0:32
                s_ip += 1
                s_op += 1
                a0 -= 1
            end

            // If input exhausted after literals, this was the final sequence
            if s_ip >=u s_iend then
                goto .ld_done
            end

            // Read 2-byte little-endian match offset
            t0 = s_iend
            t0 -= s_ip
            if t0 <u 2 then
                goto .ld_err
            end
            a2 = mem16[s_ip]
            s_ip += 2
            if a2 == 0 then
                goto .ld_err
            end
            t0 = s_op
            t0 -= s_dst_base
            if a2 >u t0 then
                goto .ld_err
            end

            // Decode match length = (token & 15) + extension bytes + 4
            a0 = s_tok
            a0 &= 0x0f
            if a0 == 15 then
                repeat
                    if s_ip >=u s_iend then
                        goto .ld_err
                    end
                    a1 = mem8[s_ip]
                    s_ip += 1
                    a0 += a1
                until a1 ~= 255
            end
            a0 += LZ4_MIN_MATCH

            // Bounds-check output capacity for match copy
            t0 = s_oend
            t0 -= s_op
            if a0 >u t0 then
                goto .ld_err
            end

            // Copy match bytes from [s_op - offset] to [s_op]
            // Fast 8-byte path only when offset >= 8 (non-overlapping);
            // overlapping RLE copies (offset < 8) always run byte-by-byte.
            a3 = s_op
            a3 -= a2
            if a2 >=u 8 then
                while a0 >=u 8 do
                    t0 = mem64[a3]
                    mem64[s_op] = t0
                    a3 += 8
                    s_op += 8
                    a0 -= 8
                end
            end
            while a0 ~= 0 do
                t0 = mem8[a3]
                mem8[s_op] = t0:32
                a3 += 1
                s_op += 1
                a0 -= 1
            end
            goto .ld_loop

        .ld_done:
            t0 = s_op
            t0 -= s_dst_base
            r0 = t0
            r1 = 1
            goto .ld_ret

        .ld_err:
            r0 = 0
            r1 = 0
        .ld_ret:
        end
        ret
    end
end
