// std/net/http_chunked.asm — Layer 1: Freestanding Dual-Arch HTTP/1.1 Chunked Codec (RFC 9112 §7.1)
// Dependencies: none (zero OS/syscall references, zero mutable globals, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), 100% pure portable `do ... end`.
// Regions: text

if_arch x86
    bits 64
end

// ============================================================================
// Constants & Structs
// ============================================================================

CHUNK_OK        = 0
CHUNK_DONE      = 1
CHUNK_NEED_MORE = 2
CHUNK_ERR       = -1

// Internal decoder states
_CHUNK_ST_SIZE          = 0
_CHUNK_ST_EXT           = 1
_CHUNK_ST_SIZE_LF       = 2
_CHUNK_ST_DATA          = 3
_CHUNK_ST_DATA_CR       = 4
_CHUNK_ST_DATA_LF       = 5
_CHUNK_ST_TRAILER_START = 6
_CHUNK_ST_TRAILER_LINE  = 7
_CHUNK_ST_TRAILER_LF    = 8
_CHUNK_ST_TRAILER_ENDLF = 9
_CHUNK_ST_DONE          = 10
_CHUNK_ST_ERR           = 11

struct ChunkDecoder, layout=c
    state:      u32         // +0
    hex_digits: u32         // +4
    chunk_rem:  u64         // +8
    total_out:  u64         // +16
end
assert ChunkDecoder.SIZE == 24
assert ChunkDecoder.state == 0
assert ChunkDecoder.hex_digits == 4
assert ChunkDecoder.chunk_rem == 8
assert ChunkDecoder.total_out == 16

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function chunk_dec_init(dec: *ChunkDecoder)
contract chunk_dec_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function chunk_dec_feed(dec: *ChunkDecoder, in_ptr: *const u8, in_len: usize, out_ptr: *u8, out_cap: usize, in_consumed_out: *usize): (usize, i64)
contract chunk_dec_feed
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

// hydro: function chunk_encode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract chunk_encode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Initialize streaming chunked decoder state to 0.
chunk_dec_init:
    do
        let dec @ abi.arg0
        let z @ abi.t0
        z = 0
        mem64[dec + 0] = z
        mem64[dec + 8] = z
        mem64[dec + 16] = z
        ret
    end

// Streaming RFC 9112 §7.1 chunked transfer-coding decoder.
// Works on arbitrary input chunking (including 1 byte at a time).
// Sets *in_consumed_out to exact input bytes consumed; returns (out_written, status).
chunk_dec_feed:
    do
        let dec_in @ abi.arg0, in_p_arg @ abi.arg1, in_l_arg @ abi.arg2
        let out_p_arg @ abi.arg3, out_c_arg @ abi.arg4, cons_arg @ abi.arg5
        let dec @ abi.s0, in_p @ abi.s1, in_l @ abi.s2
        let out_p @ abi.s3, in_pos @ abi.s4, out_pos @ abi.s5
        let st @ abi.arg0, b @ abi.arg1, rem @ abi.arg2
        let val @ abi.arg3, tmp @ abi.arg4, status @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_cap_s: u64, cons_p_s: u64)
            dec = dec_in
            in_p = in_p_arg
            in_l = in_l_arg
            out_p = out_p_arg
            mem64[stack + frame.out_cap_s] = out_c_arg
            mem64[stack + frame.cons_p_s] = cons_arg
            in_pos = 0
            out_pos = 0

            st = mem32[dec + ChunkDecoder.state]
            if st == _CHUNK_ST_DONE then
                status = CHUNK_DONE
            else
                if st == _CHUNK_ST_ERR then
                    status = CHUNK_ERR
                else
                    status = CHUNK_NEED_MORE
                    while in_pos <u in_l do
                        if st == _CHUNK_ST_SIZE then
                            b = mem8[in_p + in_pos]
                            if b == 59 then
                                // ';' starts chunk-ext; require >= 1 hex digit
                                t0 = mem32[dec + ChunkDecoder.hex_digits]
                                if t0 == 0 then
                                    st = _CHUNK_ST_ERR
                                    status = CHUNK_ERR
                                    break
                                end
                                st = _CHUNK_ST_EXT
                                in_pos += 1
                            else
                                if b == 13 then
                                    // '\r' ends chunk-size; require >= 1 hex digit
                                    t0 = mem32[dec + ChunkDecoder.hex_digits]
                                    if t0 == 0 then
                                        st = _CHUNK_ST_ERR
                                        status = CHUNK_ERR
                                        break
                                    end
                                    st = _CHUNK_ST_SIZE_LF
                                    in_pos += 1
                                else
                                    // Parse hex digit
                                    val = 255
                                    tmp = b
                                    tmp -= 48
                                    if tmp <u 10 then
                                        val = tmp
                                    else
                                        tmp = b
                                        tmp |= 0x20
                                        tmp -= 97
                                        if tmp <u 6 then
                                            val = tmp
                                            val += 10
                                        end
                                    end
                                    if val >=u 16 then
                                        st = _CHUNK_ST_ERR
                                        status = CHUNK_ERR
                                        break
                                    end
                                    // Overflow check: top 4 bits of chunk_rem must be 0
                                    rem = mem64[dec + ChunkDecoder.chunk_rem]
                                    t0 = rem
                                    t0 >>= 60
                                    if t0 ~= 0 then
                                        st = _CHUNK_ST_ERR
                                        status = CHUNK_ERR
                                        break
                                    end
                                    rem <<= 4
                                    rem |= val
                                    mem64[dec + ChunkDecoder.chunk_rem] = rem
                                    t0 = mem32[dec + ChunkDecoder.hex_digits]
                                    t0 += 1
                                    mem32[dec + ChunkDecoder.hex_digits] = t0:32
                                    in_pos += 1
                                end
                            end
                        else
                            if st == _CHUNK_ST_EXT then
                                b = mem8[in_p + in_pos]
                                if b == 13 then
                                    st = _CHUNK_ST_SIZE_LF
                                    in_pos += 1
                                else
                                    if b == 10 then
                                        st = _CHUNK_ST_ERR
                                        status = CHUNK_ERR
                                        break
                                    end
                                    in_pos += 1
                                end
                            else
                                if st == _CHUNK_ST_SIZE_LF then
                                    b = mem8[in_p + in_pos]
                                    if b ~= 10 then
                                        st = _CHUNK_ST_ERR
                                        status = CHUNK_ERR
                                        break
                                    end
                                    in_pos += 1
                                    rem = mem64[dec + ChunkDecoder.chunk_rem]
                                    if rem == 0 then
                                        st = _CHUNK_ST_TRAILER_START
                                    else
                                        st = _CHUNK_ST_DATA
                                    end
                                else
                                    if st == _CHUNK_ST_DATA then
                                        t0 = mem64[stack + frame.out_cap_s]
                                        if out_pos >=u t0 then
                                            status = CHUNK_OK
                                            break
                                        end
                                        b = mem8[in_p + in_pos]
                                        mem8[out_p + out_pos] = b
                                        out_pos += 1
                                        in_pos += 1
                                        t0 = mem64[dec + ChunkDecoder.total_out]
                                        t0 += 1
                                        mem64[dec + ChunkDecoder.total_out] = t0
                                        rem = mem64[dec + ChunkDecoder.chunk_rem]
                                        rem -= 1
                                        mem64[dec + ChunkDecoder.chunk_rem] = rem
                                        if rem == 0 then
                                            st = _CHUNK_ST_DATA_CR
                                        end
                                    else
                                        if st == _CHUNK_ST_DATA_CR then
                                            b = mem8[in_p + in_pos]
                                            if b ~= 13 then
                                                st = _CHUNK_ST_ERR
                                                status = CHUNK_ERR
                                                break
                                            end
                                            st = _CHUNK_ST_DATA_LF
                                            in_pos += 1
                                        else
                                            if st == _CHUNK_ST_DATA_LF then
                                                b = mem8[in_p + in_pos]
                                                if b ~= 10 then
                                                    st = _CHUNK_ST_ERR
                                                    status = CHUNK_ERR
                                                    break
                                                end
                                                in_pos += 1
                                                t0 = 0
                                                mem32[dec + ChunkDecoder.hex_digits] = t0:32
                                                mem64[dec + ChunkDecoder.chunk_rem] = t0
                                                st = _CHUNK_ST_SIZE
                                            else
                                                if st == _CHUNK_ST_TRAILER_START then
                                                    b = mem8[in_p + in_pos]
                                                    if b == 13 then
                                                        st = _CHUNK_ST_TRAILER_ENDLF
                                                        in_pos += 1
                                                    else
                                                        if b == 10 then
                                                            st = _CHUNK_ST_ERR
                                                            status = CHUNK_ERR
                                                            break
                                                        end
                                                        st = _CHUNK_ST_TRAILER_LINE
                                                        in_pos += 1
                                                    end
                                                else
                                                    if st == _CHUNK_ST_TRAILER_LINE then
                                                        b = mem8[in_p + in_pos]
                                                        if b == 13 then
                                                            st = _CHUNK_ST_TRAILER_LF
                                                            in_pos += 1
                                                        else
                                                            if b == 10 then
                                                                st = _CHUNK_ST_ERR
                                                                status = CHUNK_ERR
                                                                break
                                                            end
                                                            in_pos += 1
                                                        end
                                                    else
                                                        if st == _CHUNK_ST_TRAILER_LF then
                                                            b = mem8[in_p + in_pos]
                                                            if b ~= 10 then
                                                                st = _CHUNK_ST_ERR
                                                                status = CHUNK_ERR
                                                                break
                                                            end
                                                            st = _CHUNK_ST_TRAILER_START
                                                            in_pos += 1
                                                        else
                                                            if st == _CHUNK_ST_TRAILER_ENDLF then
                                                                b = mem8[in_p + in_pos]
                                                                if b ~= 10 then
                                                                    st = _CHUNK_ST_ERR
                                                                    status = CHUNK_ERR
                                                                    break
                                                                end
                                                                in_pos += 1
                                                                st = _CHUNK_ST_DONE
                                                                status = CHUNK_DONE
                                                                break
                                                            else
                                                                st = _CHUNK_ST_ERR
                                                                status = CHUNK_ERR
                                                                break
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            mem32[dec + ChunkDecoder.state] = st:32
            t1 = mem64[stack + frame.cons_p_s]
            mem64[t1] = in_pos
            r0 = out_pos
            r1 = status
        end
        ret
    end

// Encode one HTTP chunk: "<hex>\r\n<data>\r\n", or "0\r\n\r\n" when len == 0.
// Returns (written, 1) on success or (0, 0) on insufficient capacity.
chunk_encode:
    do
        let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
        let src @ abi.s0, len @ abi.s1, dst @ abi.s2, cap @ abi.s3
        let hbuf @ abi.arg0, hlen @ abi.arg1, v @ abi.arg2, ch_v @ abi.arg3
        let out @ abi.arg4, idx @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        if len_in == 0 then
            if cap_in <u 5 then
                r0 = 0
                r1 = 0
                ret
            end
            t0 = 48
            mem8[dst_in + 0] = t0
            t0 = 13
            mem8[dst_in + 1] = t0
            t0 = 10
            mem8[dst_in + 2] = t0
            t0 = 13
            mem8[dst_in + 3] = t0
            t0 = 10
            mem8[dst_in + 4] = t0
            r0 = 5
            r1 = 1
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(hexbuf: u8[16])
            src = src_in
            len = len_in
            dst = dst_in
            cap = cap_in
            addr_stack @hbuf, frame.hexbuf

            // Format len in lowercase hex into hexbuf in reverse
            v = len
            hlen = 0
            while v ~= 0 do
                ch_v = v
                ch_v &= 15
                if ch_v <u 10 then
                    ch_v += 48
                else
                    ch_v += 87
                end
                mem8[hbuf + hlen] = ch_v
                hlen += 1
                v >>= 4
            end

            // Overflow-safe capacity check: hlen + 4 + len <= cap
            t0 = hlen
            t0 += 4
            if cap <u t0 then
                r0 = 0
                r1 = 0
            else
                t1 = cap
                t1 -= t0
                if len >u t1 then
                    r0 = 0
                    r1 = 0
                else
                    out = 0
                    // Copy hex digits in forward order
                    idx = hlen
                    while idx ~= 0 do
                        idx -= 1
                        ch_v = mem8[hbuf + idx]
                        mem8[dst + out] = ch_v
                        out += 1
                    end
                    // Write "\r\n"
                    ch_v = 13
                    mem8[dst + out] = ch_v
                    out += 1
                    ch_v = 10
                    mem8[dst + out] = ch_v
                    out += 1
                    // Copy payload
                    idx = 0
                    while idx <u len do
                        ch_v = mem8[src + idx]
                        mem8[dst + out] = ch_v
                        out += 1
                        idx += 1
                    end
                    // Write "\r\n"
                    ch_v = 13
                    mem8[dst + out] = ch_v
                    out += 1
                    ch_v = 10
                    mem8[dst + out] = ch_v
                    out += 1

                    r0 = out
                    r1 = 1
                end
            end
        end
        ret
    end

end
