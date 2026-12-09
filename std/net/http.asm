// std/net/http.asm — Layer 1: Freestanding Dual-Arch HTTP/1.1 Parser, Builder & IPv4 Parser
// Dependencies: none (zero OS/syscall references, 100% freestanding, fuzzable)
// Regions: text
//
// Supported on BOTH x86_64 (--target sysv_x64) and aarch64 (--target aapcs64 / darwin_a64)!
// All functions are strictly bounds-checked against caller-supplied buffer lengths.
//
// Return codes for parse_request / parse_response:
//   HTTP_OK          =  0  (complete headers + full Content-Length body present)
//   HTTP_INCOMPLETE  =  1  (need more bytes from socket)
//   HTTP_ERR         = -1  (malformed HTTP syntax / overflow)

if_arch x86
    bits 64
end

HTTP_OK         = 0
HTTP_INCOMPLETE = 1
HTTP_ERR        = -1

HTTP_METHOD_UNKNOWN = 0
HTTP_METHOD_GET     = 1
HTTP_METHOD_POST    = 2
HTTP_METHOD_PUT     = 3
HTTP_METHOD_DELETE  = 4
HTTP_METHOD_HEAD    = 5
HTTP_METHOD_OPTIONS = 6

HTTP_WS_UPGRADE_LEN = 129

struct HttpRequest
    method_id:       u32        // +0
    keep_alive:      u32        // +4  (1 = HTTP/1.1 default or Connection: keep-alive, 0 = close)
    method_off:      u32        // +8
    method_len:      u32        // +12
    path_off:        u32        // +16 (path without query string)
    path_len:        u32        // +20
    query_off:       u32        // +24 (after '?', or 0 if none)
    query_len:       u32        // +28
    host_off:        u32        // +32
    host_len:        u32        // +36
    ctype_off:       u32        // +40
    ctype_len:       u32        // +44
    hdr_end:         u32        // +48 (offset right after "\r\n\r\n")
    header_count:    u32        // +52
    body_off:        u32        // +56
    body_len:        u32        // +60
    content_length:  u64        // +64
end
assert HttpRequest.SIZE == 72

struct HttpResponse
    status_code:     u32        // +0  (e.g. 200, 404, 500)
    has_clen:        u32        // +4  (1 if Content-Length header was present)
    is_chunked:      u32        // +8  (1 if Transfer-Encoding: chunked)
    hdr_end:         u32        // +12 (offset right after "\r\n\r\n")
    body_off:        u32        // +16
    body_len:        u32        // +20
    content_length:  u64        // +24
end
assert HttpResponse.SIZE == 32

// ============================================================================
// Portable Contracts
// ============================================================================

contract _http_ieq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _http_app
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg1, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _http_app_cstr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg1, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract _http_app_u64
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

// parse_ipv4(arg0=str, arg1=len) -> ret0 = net-order u32 (0..0xFFFFFFFF) or -1
contract parse_ipv4
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// parse_request(arg0=buf, arg1=len, arg2=HttpRequest*) -> ret0 = HTTP_OK / HTTP_INCOMPLETE / HTTP_ERR
contract parse_request
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// parse_response(arg0=buf, arg1=len, arg2=HttpResponse*) -> ret0 = HTTP_OK / HTTP_INCOMPLETE / HTTP_ERR
contract parse_response
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// build_response(arg0=out, arg1=cap, arg2=status, arg3=ctype_cstr, arg4=body, arg5=body_len) -> ret0 = written len or -1
contract build_response
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 224
    stack_net 0
end

// build_request(arg0=out, arg1=cap, arg2=method_cstr, arg3=host_cstr, arg4=path_cstr, arg5=body_cstr_or_null) -> ret0 = written len or -1
contract build_request
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 224
    stack_net 0
end

// find_header(arg0=buf, arg1=hdr_end, arg2=name, arg3=name_len) -> (ret0=val_ptr, ret1=val_len) or (0, 0)
contract find_header
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.ret0, abi.ret1, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// build_ws_upgrade(arg0=accept_key28, arg1=dst, arg2=cap) -> ret0 = 129 or -1
contract build_ws_upgrade
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function is_loopback_host(val: *const u8, len: usize, expected_port: u32): bool
contract is_loopback_host
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function is_loopback_origin(val: *const u8, len: usize, expected_port: u32): bool
contract is_loopback_origin
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// ============================================================================
// Portable Implementation (region text)
// ============================================================================
region text, align=16

// Internal helper: ascii case-insensitive compare (arg0=a, arg1=b, arg2=len) -> ret0=1 if equal else 0
align 16
_http_ieq:
    do
        let retv @ abi.ret0
        let pa @ abi.arg0, pb @ abi.arg1, len @ abi.arg2
        let idx @ abi.arg3, ca @ abi.t0, cb @ abi.t1

        idx = 0
        while idx <u len do
            ca = mem8[pa + idx]
            cb = mem8[pb + idx]
            if ca >=u 'A' then
                if ca <=u 'Z' then
                    ca |= 0x20
                end
            end
            if cb >=u 'A' then
                if cb <=u 'Z' then
                    cb |= 0x20
                end
            end
            if ca ~= cb then
                retv = 0
                ret
            end
            idx += 1
        end
        retv = 1
        ret
    end

// Internal helper: append raw bytes (arg0=dst, arg1=pos, arg2=cap, arg3=src, arg4=n) -> ret0=new_pos or -1
align 16
_http_app:
    do
        let retv @ abi.ret0
        let dst @ abi.arg0, pos @ abi.arg1, cap @ abi.arg2
        let src @ abi.arg3, cnt @ abi.arg4
        let idx @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1

        t0 = pos
        t0 += cnt
        if t0 >u cap then
            retv = -1
            ret
        end

        idx = 0
        while idx <u cnt do
            t0 = idx
            t0 += 8
            if t0 >u cnt then
                break
            end
            t1 = mem64[src + idx]
            mem64[dst + pos] = t1
            pos += 8
            idx += 8
        end
        while idx <u cnt do
            t1 = mem8[src + idx]
            mem8[dst + pos] = t1
            pos += 1
            idx += 1
        end
        retv = pos
        ret
    end

// Internal helper: append NUL-terminated cstr (arg0=dst, arg1=pos, arg2=cap, arg3=cstr) -> ret0=new_pos or -1
align 16
_http_app_cstr:
    do
        let sptr @ abi.arg3, cnt @ abi.arg4, t0 @ abi.t0
        frame save abi.lr, align 16
            cnt = 0
            while cnt == cnt do
                t0 = mem8[sptr + cnt]
                if t0 == 0 then
                    break
                end
                cnt += 1
            end
            invoke _http_app
        end
        ret
    end

// Internal helper: append unsigned decimal u64 (arg0=dst, arg1=pos, arg2=cap, arg3=val) -> ret0=new_pos or -1
align 16
_http_app_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let ptr @ abi.arg5, q @ abi.t0, rem @ abi.t1
        let dst_s @ abi.s0, pos_s @ abi.s1, cap_s @ abi.s2, val_s @ abi.s3, ten_s @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: u8[24]), align 16
            dst_s = a0
            pos_s = a1
            cap_s = a2
            val_s = a3
            ten_s = 10

            addr_stack @ptr, frame.tmp
            ptr += 24
            repeat
                if_arch aarch64
                    udiv @q, @val_s, @ten_s
                    msub @rem, @q, @ten_s, @val_s
                elseif_arch x86
                    mov rax, @val_s
                    xor edx, edx
                    div @ten_s
                    mov @q, rax
                    mov @rem, rdx
                end
                rem += '0'
                ptr -= 1
                mem8[ptr] = rem
                val_s = q
            until val_s == 0

            addr_stack @a4, frame.tmp
            a4 += 24
            a4 -= ptr
            a0 = dst_s
            a1 = pos_s
            a2 = cap_s
            a3 = ptr
            invoke _http_app
        end
        ret
    end

// parse_ipv4(arg0=str, arg1=len) -> ret0 = net-order u32 (byte0 in low bits) or -1
align 16
parse_ipv4:
    do
        let retv @ abi.ret0
        let sptr @ abi.arg0, slen @ abi.arg1
        let pos @ abi.arg2, oct @ abi.arg3, res @ abi.arg4
        let val @ abi.arg5, digs @ abi.t0, chv @ abi.t1

        pos = 0
        oct = 0
        res = 0

        while oct <u 4 do
            if pos >=u slen then
                retv = -1
                ret
            end
            val = 0
            digs = 0
            while pos <u slen do
                chv = mem8[sptr + pos]
                if chv == '.' then
                    break
                end
                if chv <u '0' then
                    retv = -1
                    ret
                end
                chv -= '0'
                if chv >u 9 then
                    retv = -1
                    ret
                end
                // val = val * 10 + chv (via 2*val + chv + 8*val)
                val <<= 1
                chv += val
                val <<= 2
                val += chv
                if val >u 255 then
                    retv = -1
                    ret
                end
                digs += 1
                if digs >u 3 then
                    retv = -1
                    ret
                end
                pos += 1
            end
            if digs == 0 then
                retv = -1
                ret
            end

            // Store octet at shift (oct * 8): little-endian memory order = network byte order
            match oct
            when 1 then
                val <<= 8
            when 2 then
                val <<= 16
            when 3 then
                val <<= 24
            end
            res |= val
            oct += 1
            if oct <u 4 then
                if pos >=u slen then
                    retv = -1
                    ret
                end
                chv = mem8[sptr + pos]
                if chv ~= '.' then
                    retv = -1
                    ret
                end
                pos += 1
            end
        end

        if pos ~= slen then
            retv = -1
            ret
        end
        retv = res
        ret
    end

// parse_request(arg0=buf, arg1=len, arg2=HttpRequest*) -> ret0 = HTTP_OK / HTTP_INCOMPLETE / HTTP_ERR
align 16
parse_request:
    do
        let retv @ abi.ret0
        let buf_in @ abi.arg0, len_in @ abi.arg1, req_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let buf @ abi.s0, blen @ abi.s1, req @ abi.s2
        let hdr_end @ abi.s3, cur @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vstart: u64, nlen: u64, nstart: u64), align 16
            buf = buf_in
            blen = len_in
            req = req_in

            // Zero HttpRequest (72 bytes = 9 qwords)
            t0 = 0
            a3 = 0
            while a3 <u 9 do
                mem64[req + a3 * 8] = t0
                a3 += 1
            end
            t0 = 1
            mem32[req + HttpRequest.keep_alive] = t0

            // 1. Find "\r\n\r\n" header terminator
            if blen <u 4 then
                retv = HTTP_INCOMPLETE
                goto .done
            end
            a3 = 0
            a4 = blen
            a4 -= 3
            movi @t1, 0x0a0d0a0d
            hdr_end = 0
            while a3 <u a4 do
                t0 = mem32[buf + a3]
                if t0 == t1 then
                    hdr_end = a3
                    hdr_end += 4
                    break
                end
                a3 += 1
            end
            if hdr_end == 0 then
                retv = HTTP_INCOMPLETE
                goto .done
            end
            mem32[req + HttpRequest.hdr_end] = hdr_end

            // 2. Parse request line: METHOD SP TARGET SP HTTP/1.x CRLF
            cur = 0
            mem32[req + HttpRequest.method_off] = cur
            while cur <u hdr_end do
                t0 = mem8[buf + cur]
                if t0 == ' ' then
                    break
                end
                if t0 == 13 then
                    retv = HTTP_ERR
                    goto .done
                end
                if t0 == 10 then
                    retv = HTTP_ERR
                    goto .done
                end
                cur += 1
            end
            if cur >=u hdr_end then
                retv = HTTP_ERR
                goto .done
            end
            if cur == 0 then
                retv = HTTP_ERR
                goto .done
            end
            mem32[req + HttpRequest.method_len] = cur

            // Classify method
            match cur
            when 3 then
                t0 = mem8[buf + 0]
                t1 = mem16[buf + 1]
                if t0 == 'G' then
                    movi @a3, 0x5445        // "ET"
                    if t1 == a3 then
                        a4 = HTTP_METHOD_GET
                        mem32[req + HttpRequest.method_id] = a4
                    end
                elseif t0 == 'P' then
                    movi @a3, 0x5455        // "UT"
                    if t1 == a3 then
                        a4 = HTTP_METHOD_PUT
                        mem32[req + HttpRequest.method_id] = a4
                    end
                end
            when 4 then
                t0 = mem32[buf + 0]
                movi @a3, 0x54534f50        // "POST"
                if t0 == a3 then
                    a4 = HTTP_METHOD_POST
                    mem32[req + HttpRequest.method_id] = a4
                else
                    movi @a3, 0x44414548    // "HEAD"
                    if t0 == a3 then
                        a4 = HTTP_METHOD_HEAD
                        mem32[req + HttpRequest.method_id] = a4
                    end
                end
            when 6 then
                t0 = mem32[buf + 0]
                movi @a3, 0x454c4544        // "DELE"
                if t0 == a3 then
                    t1 = mem16[buf + 4]
                    movi @a3, 0x4554        // "TE"
                    if t1 == a3 then
                        a4 = HTTP_METHOD_DELETE
                        mem32[req + HttpRequest.method_id] = a4
                    end
                end
            end

            // Parse request target (path[?query])
            cur += 1                        // skip ' '
            mem32[req + HttpRequest.path_off] = cur
            mem64[stack + frame.nstart] = cur  // path_start
            a5 = 0                          // found_q = 0
            while cur <u hdr_end do
                t0 = mem8[buf + cur]
                if t0 == ' ' then
                    break
                end
                if t0 == 13 then
                    retv = HTTP_ERR
                    goto .done
                end
                if t0 == 10 then
                    retv = HTTP_ERR
                    goto .done
                end
                if t0 == '?' then
                    if a5 == 0 then
                        a5 = 1
                        a3 = cur
                        t1 = mem64[stack + frame.nstart]
                        a3 -= t1
                        mem32[req + HttpRequest.path_len] = a3
                        a3 = cur
                        a3 += 1
                        mem32[req + HttpRequest.query_off] = a3
                    end
                end
                cur += 1
            end
            if cur >=u hdr_end then
                retv = HTTP_ERR
                goto .done
            end
            if a5 == 0 then
                a3 = cur
                t1 = mem64[stack + frame.nstart]
                a3 -= t1
                if a3 == 0 then
                    retv = HTTP_ERR
                    goto .done
                end
                mem32[req + HttpRequest.path_len] = a3
            else
                a3 = mem32[req + HttpRequest.query_off]
                a4 = cur
                a4 -= a3
                mem32[req + HttpRequest.query_len] = a4
            end

            // Verify "HTTP/1.x\r\n"
            cur += 1                        // skip ' '
            a3 = cur
            a3 += 10
            if a3 >u hdr_end then
                retv = HTTP_ERR
                goto .done
            end
            a4 = buf
            a4 += cur
            t0 = mem32[a4 + 0]
            movi @t1, 0x50545448            // "HTTP"
            if t0 ~= t1 then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem16[a4 + 4]
            movi @t1, 0x312f                // "/1"
            if t0 ~= t1 then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem8[a4 + 6]
            if t0 ~= '.' then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem8[a4 + 7]
            if t0 == '0' then
                t1 = 0
                mem32[req + HttpRequest.keep_alive] = t1
            elseif t0 ~= '1' then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem16[a4 + 8]
            movi @t1, 0x0a0d
            if t0 ~= t1 then
                retv = HTTP_ERR
                goto .done
            end
            cur += 10

            // 3. Parse header lines until cur >= hdr_end - 2
            while cur == cur do
                a3 = hdr_end
                a3 -= 2
                if cur >=u a3 then
                    break
                end
                mem64[stack + frame.nstart] = cur
                a5 = -1                     // colon_pos
                movi @t1, 0x0a0d
                while cur <u hdr_end do
                    t0 = mem16[buf + cur]
                    if t0 == t1 then
                        break
                    end
                    if a5 <s 0 then
                        t0 = mem8[buf + cur]
                        if t0 == ':' then
                            a5 = cur
                        end
                    end
                    cur += 1
                end
                if cur >=u hdr_end then
                    retv = HTTP_ERR
                    goto .done
                end
                if a5 <s 0 then
                    retv = HTTP_ERR
                    goto .done
                end
                t0 = mem32[req + HttpRequest.header_count]
                t0 += 1
                mem32[req + HttpRequest.header_count] = t0

                // name = [nstart, colon), val_start = colon + 1 (skip leading SP/HTAB), val_end = cur
                a3 = a5
                t0 = mem64[stack + frame.nstart]
                a3 -= t0
                mem64[stack + frame.nlen] = a3
                a4 = a5
                a4 += 1
                while a4 <u cur do
                    t0 = mem8[buf + a4]
                    if t0 ~= ' ' then
                        if t0 ~= 9 then
                            break
                        end
                    end
                    a4 += 1
                end
                mem64[stack + frame.vstart] = a4

                match a3
                when 4 then
                    // Host
                    a0 = buf
                    t0 = mem64[stack + frame.nstart]
                    a0 += t0
                    if_arch aarch64
                        addr @a1, _s_host
                    elseif_arch x86
                        lea @a1, [rel _s_host]
                    end
                    a2 = 4
                    invoke _http_ieq
                    if retv ~= 0 then
                        a4 = mem64[stack + frame.vstart]
                        mem32[req + HttpRequest.host_off] = a4
                        t0 = cur
                        t0 -= a4
                        mem32[req + HttpRequest.host_len] = t0
                    end
                when 14 then
                    // Content-Length
                    a0 = buf
                    t0 = mem64[stack + frame.nstart]
                    a0 += t0
                    if_arch aarch64
                        addr @a1, _s_clen
                    elseif_arch x86
                        lea @a1, [rel _s_clen]
                    end
                    a2 = 14
                    invoke _http_ieq
                    if retv ~= 0 then
                        a4 = mem64[stack + frame.vstart]
                        if a4 >=u cur then
                            retv = HTTP_ERR
                            goto .done
                        end
                        a3 = 0              // acc
                        movi @a5, 0x10000000 // 256 MiB sanity cap
                        while a4 <u cur do
                            t0 = mem8[buf + a4]
                            if t0 <u '0' then
                                retv = HTTP_ERR
                                goto .done
                            end
                            t0 -= '0'
                            if t0 >u 9 then
                                retv = HTTP_ERR
                                goto .done
                            end
                            a3 <<= 1
                            t0 += a3
                            a3 <<= 2
                            a3 += t0
                            if a3 >u a5 then
                                retv = HTTP_ERR
                                goto .done
                            end
                            a4 += 1
                        end
                        mem64[req + HttpRequest.content_length] = a3
                    end
                when 12 then
                    // Content-Type
                    a0 = buf
                    t0 = mem64[stack + frame.nstart]
                    a0 += t0
                    if_arch aarch64
                        addr @a1, _s_ctype
                    elseif_arch x86
                        lea @a1, [rel _s_ctype]
                    end
                    a2 = 12
                    invoke _http_ieq
                    if retv ~= 0 then
                        a4 = mem64[stack + frame.vstart]
                        mem32[req + HttpRequest.ctype_off] = a4
                        t0 = cur
                        t0 -= a4
                        mem32[req + HttpRequest.ctype_len] = t0
                    end
                when 10 then
                    // Connection
                    a0 = buf
                    t0 = mem64[stack + frame.nstart]
                    a0 += t0
                    if_arch aarch64
                        addr @a1, _s_conn
                    elseif_arch x86
                        lea @a1, [rel _s_conn]
                    end
                    a2 = 10
                    invoke _http_ieq
                    if retv ~= 0 then
                        a4 = mem64[stack + frame.vstart]
                        t0 = cur
                        t0 -= a4
                        if t0 == 5 then
                            a0 = buf
                            a0 += a4
                            if_arch aarch64
                                addr @a1, _s_close
                            elseif_arch x86
                                lea @a1, [rel _s_close]
                            end
                            a2 = 5
                            invoke _http_ieq
                            if retv ~= 0 then
                                t0 = 0
                                mem32[req + HttpRequest.keep_alive] = t0
                            end
                        end
                    end
                end

                cur += 2                    // skip CRLF
            end

            // 4. Verify body length against content_length
            mem32[req + HttpRequest.body_off] = hdr_end
            t0 = mem64[req + HttpRequest.content_length]
            t1 = blen
            t1 -= hdr_end
            if t1 <u t0 then
                retv = HTTP_INCOMPLETE
                goto .done
            end
            mem32[req + HttpRequest.body_len] = t0
            retv = HTTP_OK
        .done:
        end
        ret
    end

// parse_response(arg0=buf, arg1=len, arg2=HttpResponse*) -> ret0 = HTTP_OK / HTTP_INCOMPLETE / HTTP_ERR
align 16
parse_response:
    do
        let retv @ abi.ret0
        let buf_in @ abi.arg0, len_in @ abi.arg1, rsp_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let buf @ abi.s0, blen @ abi.s1, resp @ abi.s2
        let hdr_end @ abi.s3, cur @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vstart: u64, nstart: u64), align 16
            buf = buf_in
            blen = len_in
            resp = rsp_in

            t0 = 0
            mem64[resp + 0] = t0
            mem64[resp + 8] = t0
            mem64[resp + 16] = t0
            mem64[resp + 24] = t0

            if blen <u 4 then
                retv = HTTP_INCOMPLETE
                goto .done
            end
            a3 = 0
            a4 = blen
            a4 -= 3
            movi @t1, 0x0a0d0a0d
            hdr_end = 0
            while a3 <u a4 do
                t0 = mem32[buf + a3]
                if t0 == t1 then
                    hdr_end = a3
                    hdr_end += 4
                    break
                end
                a3 += 1
            end
            if hdr_end == 0 then
                retv = HTTP_INCOMPLETE
                goto .done
            end
            mem32[resp + HttpResponse.hdr_end] = hdr_end

            // Status line: "HTTP/1.x NNN ..."
            if hdr_end <u 14 then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem32[buf + 0]
            movi @t1, 0x50545448            // "HTTP"
            if t0 ~= t1 then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem16[buf + 4]
            movi @t1, 0x312f                // "/1"
            if t0 ~= t1 then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem8[buf + 6]
            if t0 ~= '.' then
                retv = HTTP_ERR
                goto .done
            end
            t0 = mem8[buf + 8]
            if t0 ~= ' ' then
                retv = HTTP_ERR
                goto .done
            end

            // Parse 3-digit status code at [9..11]
            a3 = 0
            a4 = 9
            while a4 <u 12 do
                t0 = mem8[buf + a4]
                if t0 <u '0' then
                    retv = HTTP_ERR
                    goto .done
                end
                t0 -= '0'
                if t0 >u 9 then
                    retv = HTTP_ERR
                    goto .done
                end
                a3 <<= 1
                t0 += a3
                a3 <<= 2
                a3 += t0
                a4 += 1
            end
            mem32[resp + HttpResponse.status_code] = a3

            // Advance past status line CRLF
            cur = 12
            movi @t1, 0x0a0d
            while cur <u hdr_end do
                t0 = mem16[buf + cur]
                if t0 == t1 then
                    break
                end
                cur += 1
            end
            if cur >=u hdr_end then
                retv = HTTP_ERR
                goto .done
            end
            cur += 2

            // Parse headers until cur >= hdr_end - 2
            while cur == cur do
                a3 = hdr_end
                a3 -= 2
                if cur >=u a3 then
                    break
                end
                mem64[stack + frame.nstart] = cur
                a5 = -1
                movi @t1, 0x0a0d
                while cur <u hdr_end do
                    t0 = mem16[buf + cur]
                    if t0 == t1 then
                        break
                    end
                    if a5 <s 0 then
                        t0 = mem8[buf + cur]
                        if t0 == ':' then
                            a5 = cur
                        end
                    end
                    cur += 1
                end
                if cur >=u hdr_end then
                    retv = HTTP_ERR
                    goto .done
                end
                if a5 <s 0 then
                    retv = HTTP_ERR
                    goto .done
                end

                a3 = a5
                t0 = mem64[stack + frame.nstart]
                a3 -= t0
                a4 = a5
                a4 += 1
                while a4 <u cur do
                    t0 = mem8[buf + a4]
                    if t0 ~= ' ' then
                        break
                    end
                    a4 += 1
                end
                mem64[stack + frame.vstart] = a4

                match a3
                when 14 then
                    a0 = buf
                    t0 = mem64[stack + frame.nstart]
                    a0 += t0
                    if_arch aarch64
                        addr @a1, _s_clen
                    elseif_arch x86
                        lea @a1, [rel _s_clen]
                    end
                    a2 = 14
                    invoke _http_ieq
                    if retv ~= 0 then
                        a4 = mem64[stack + frame.vstart]
                        if a4 >=u cur then
                            retv = HTTP_ERR
                            goto .done
                        end
                        a3 = 0
                        while a4 <u cur do
                            t0 = mem8[buf + a4]
                            if t0 <u '0' then
                                retv = HTTP_ERR
                                goto .done
                            end
                            t0 -= '0'
                            if t0 >u 9 then
                                retv = HTTP_ERR
                                goto .done
                            end
                            a3 <<= 1
                            t0 += a3
                            a3 <<= 2
                            a3 += t0
                            a4 += 1
                        end
                        mem64[resp + HttpResponse.content_length] = a3
                        t0 = 1
                        mem32[resp + HttpResponse.has_clen] = t0
                    end
                when 17 then
                    a0 = buf
                    t0 = mem64[stack + frame.nstart]
                    a0 += t0
                    if_arch aarch64
                        addr @a1, _s_te
                    elseif_arch x86
                        lea @a1, [rel _s_te]
                    end
                    a2 = 17
                    invoke _http_ieq
                    if retv ~= 0 then
                        t0 = 1
                        mem32[resp + HttpResponse.is_chunked] = t0
                    end
                end

                cur += 2
            end

            mem32[resp + HttpResponse.body_off] = hdr_end
            t1 = blen
            t1 -= hdr_end
            a3 = mem32[resp + HttpResponse.has_clen]
            if a3 ~= 0 then
                t0 = mem64[resp + HttpResponse.content_length]
                if t1 <u t0 then
                    retv = HTTP_INCOMPLETE
                    goto .done
                end
                mem32[resp + HttpResponse.body_len] = t0
            else
                mem32[resp + HttpResponse.body_len] = t1
            end
            retv = HTTP_OK
        .done:
        end
        ret
    end

// build_response(arg0=out, arg1=cap, arg2=status, arg3=ctype_cstr, arg4=body, arg5=body_len) -> ret0=total_len or -1
align 16
build_response:
    do
        let retv @ abi.ret0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let out_s @ abi.s0, cap_s @ abi.s1, status_s @ abi.s2, pos_s @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(s_ctype: u64, s_body: u64, s_blen: u64, pad0: u64), align 16
            out_s = a0
            cap_s = a1
            status_s = a2
            mem64[stack + frame.s_ctype] = a3
            mem64[stack + frame.s_body] = a4
            mem64[stack + frame.s_blen] = a5

            // "HTTP/1.1 "
            a0 = out_s
            a1 = 0
            a2 = cap_s
            if_arch aarch64
                addr @a3, _s_h11
            elseif_arch x86
                lea @a3, [rel _s_h11]
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            // status code
            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            a3 = status_s
            invoke _http_app_u64
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            // reason phrase
            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            match status_s
            when 200 then
                if_arch aarch64
                    addr @a3, _s_r_ok
                elseif_arch x86
                    lea @a3, [rel _s_r_ok]
                end
            when 400 then
                if_arch aarch64
                    addr @a3, _s_r_bad
                elseif_arch x86
                    lea @a3, [rel _s_r_bad]
                end
            when 404 then
                if_arch aarch64
                    addr @a3, _s_r_nf
                elseif_arch x86
                    lea @a3, [rel _s_r_nf]
                end
            else
                if_arch aarch64
                    addr @a3, _s_r_err
                elseif_arch x86
                    lea @a3, [rel _s_r_err]
                end
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            // "Content-Type: " + ctype
            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            if_arch aarch64
                addr @a3, _s_h_ct
            elseif_arch x86
                lea @a3, [rel _s_h_ct]
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            a3 = mem64[stack + frame.s_ctype]
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            // "\r\nContent-Length: " + body_len + "\r\nServer: kyogre/1.0\r\nConnection: keep-alive\r\n\r\n"
            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            if_arch aarch64
                addr @a3, _s_h_cl
            elseif_arch x86
                lea @a3, [rel _s_h_cl]
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            a3 = mem64[stack + frame.s_blen]
            invoke _http_app_u64
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            if_arch aarch64
                addr @a3, _s_h_tail
            elseif_arch x86
                lea @a3, [rel _s_h_tail]
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            // Append body if len > 0
            a4 = mem64[stack + frame.s_blen]
            if a4 ~= 0 then
                a0 = out_s
                a1 = pos_s
                a2 = cap_s
                a3 = mem64[stack + frame.s_body]
                invoke _http_app
                if retv <s 0 then
                    goto .fail
                end
                pos_s = retv
            end
            retv = pos_s
            goto .done
        .fail:
            retv = -1
        .done:
        end
        ret
    end

// build_request(arg0=out, arg1=cap, arg2=method, arg3=host, arg4=path, arg5=body_cstr_or_null) -> ret0=len or -1
align 16
build_request:
    do
        let retv @ abi.ret0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let out_s @ abi.s0, cap_s @ abi.s1, pos_s @ abi.s2, blen_s @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(s_host: u64, s_path: u64, s_body: u64, pad0: u64), align 16
            out_s = a0
            cap_s = a1
            mem64[stack + frame.s_host] = a3
            mem64[stack + frame.s_path] = a4
            mem64[stack + frame.s_body] = a5

            // Compute body_len if body != NULL
            blen_s = 0
            if a5 ~= 0 then
                while blen_s == blen_s do
                    t0 = mem8[a5 + blen_s]
                    if t0 == 0 then
                        break
                    end
                    blen_s += 1
                end
            end

            // method + " " + path + " HTTP/1.1\r\nHost: " + host
            a3 = a2
            a0 = out_s
            a1 = 0
            a2 = cap_s
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            if_arch aarch64
                addr @a3, _s_sp
            elseif_arch x86
                lea @a3, [rel _s_sp]
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            a3 = mem64[stack + frame.s_path]
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            if_arch aarch64
                addr @a3, _s_rq_mid
            elseif_arch x86
                lea @a3, [rel _s_rq_mid]
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            a3 = mem64[stack + frame.s_host]
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            pos_s = retv

            if blen_s ~= 0 then
                a0 = out_s
                a1 = pos_s
                a2 = cap_s
                if_arch aarch64
                    addr @a3, _s_rq_post
                elseif_arch x86
                    lea @a3, [rel _s_rq_post]
                end
                invoke _http_app_cstr
                if retv <s 0 then
                    goto .fail
                end
                pos_s = retv

                a0 = out_s
                a1 = pos_s
                a2 = cap_s
                a3 = blen_s
                invoke _http_app_u64
                if retv <s 0 then
                    goto .fail
                end
                pos_s = retv

                a0 = out_s
                a1 = pos_s
                a2 = cap_s
                if_arch aarch64
                    addr @a3, _s_rq_end
                elseif_arch x86
                    lea @a3, [rel _s_rq_end]
                end
                invoke _http_app_cstr
                if retv <s 0 then
                    goto .fail
                end
                pos_s = retv

                a0 = out_s
                a1 = pos_s
                a2 = cap_s
                a3 = mem64[stack + frame.s_body]
                a4 = blen_s
                invoke _http_app
                if retv <s 0 then
                    goto .fail
                end
                goto .done
            end

            a0 = out_s
            a1 = pos_s
            a2 = cap_s
            if_arch aarch64
                addr @a3, _s_rq_end
            elseif_arch x86
                lea @a3, [rel _s_rq_end]
            end
            invoke _http_app_cstr
            if retv <s 0 then
                goto .fail
            end
            goto .done
        .fail:
            retv = -1
        .done:
        end
        ret
    end

// find_header(arg0=buf, arg1=hdr_end, arg2=name, arg3=name_len) -> (ret0=val_ptr, ret1=val_len) or (0, 0)
// Case-insensitive RFC 9112 header lookup over HTTP/1.1 request or response headers.
// Skips the start-line, enforces CRLF boundaries, rejects obs-fold/bare CR/LF/missing-colon lines
// encountered before a match, trims leading & trailing SP/HTAB from value, and returns (non-NULL, 0)
// for present empty headers vs (0, 0) on miss.
align 16
find_header:
    do
        let ret0 @ abi.ret0, ret1 @ abi.ret1
        let buf @ abi.arg0, limit @ abi.arg1, name @ abi.arg2, nlen @ abi.arg3
        let pos @ abi.arg4, lstart @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
        let colon @ abi.s0, k @ abi.s1

        if buf == 0 then
            ret0 = 0
            ret1 = 0
            ret
        end
        if name == 0 then
            ret0 = 0
            ret1 = 0
            ret
        end
        if nlen == 0 then
            ret0 = 0
            ret1 = 0
            ret
        end
        if limit <u 2 then
            ret0 = 0
            ret1 = 0
            ret
        end

        frame save abi.s0, abi.s1, align 16
            limit -= 1                      // limit = hdr_end - 1
            pos = 0

            // Skip start-line until CRLF
            while pos <u limit do
                t0 = mem8[buf + pos]
                if t0 == 13 then
                    break
                end
                if t0 == 10 then
                    goto .miss
                end
                pos += 1
            end
            if pos >=u limit then
                goto .miss
            end
            t1 = pos
            t1 += 1
            t0 = mem8[buf + t1]
            if t0 ~= 10 then
                goto .miss
            end
            pos += 2                        // past start-line CRLF

            // Scan header lines
            while pos <u limit do
                t0 = mem8[buf + pos]
                if t0 == 13 then
                    goto .miss              // blank line "\r\n" or bare CR
                end
                if t0 == 10 then
                    goto .miss
                end
                if t0 == 32 then
                    goto .miss              // reject obs-fold continuation line
                end
                if t0 == 9 then
                    goto .miss
                end

                lstart = pos
                colon = -1
                while pos <u limit do
                    t0 = mem8[buf + pos]
                    if t0 == 13 then
                        break
                    end
                    if t0 == 10 then
                        goto .miss
                    end
                    if t0 == ':' then
                        if colon <s 0 then
                            colon = pos
                        end
                    end
                    pos += 1
                end
                if pos >=u limit then
                    goto .miss
                end
                t1 = pos
                t1 += 1
                t0 = mem8[buf + t1]
                if t0 ~= 10 then
                    goto .miss
                end
                if colon <s 0 then
                    goto .miss              // malformed header line without ':'
                end

                t0 = colon
                t0 -= lstart
                if t0 == nlen then
                    k = 0
                    while k <u nlen do
                        t0 = mem8[buf + lstart]
                        t1 = mem8[name + k]
                        if t0 >=u 'A' then
                            if t0 <=u 'Z' then
                                t0 += 32
                            end
                        end
                        if t1 >=u 'A' then
                            if t1 <=u 'Z' then
                                t1 += 32
                            end
                        end
                        if t0 ~= t1 then
                            break
                        end
                        lstart += 1
                        k += 1
                    end
                    if k == nlen then
                        // Reject if immediately following line is an obs-fold continuation (SP/HTAB)
                        t1 = pos
                        t1 += 2
                        if t1 <=u limit then
                            t0 = mem8[buf + t1]
                            if t0 == 32 then
                                goto .miss
                            end
                            if t0 == 9 then
                                goto .miss
                            end
                        end
                        // lstart == colon, pos == eol
                        lstart += 1         // val_start = colon + 1
                        while lstart <u pos do
                            t0 = mem8[buf + lstart]
                            if t0 ~= 32 then
                                if t0 ~= 9 then
                                    break
                                end
                            end
                            lstart += 1
                        end
                        while pos >u lstart do
                            t1 = pos
                            t1 -= 1
                            t0 = mem8[buf + t1]
                            if t0 ~= 32 then
                                if t0 ~= 9 then
                                    break
                                end
                            end
                            pos = t1
                        end
                        t0 = buf
                        t0 += lstart
                        t1 = pos
                        t1 -= lstart
                        ret0 = t0
                        ret1 = t1
                        goto .done
                    end
                end

                pos += 2                    // past line CRLF
            end

        .miss:
            ret0 = 0
            ret1 = 0
        .done:
        end
        ret
    end

// build_ws_upgrade(arg0=accept_key28, arg1=dst, arg2=cap) -> ret0 = 129 or -1
// Emits RFC 6455 §4.2.2 101 Switching Protocols response; validates pointers, cap >= 129,
// and rejects CR/LF/NUL in accept_key[0..28) before writing to dst.
align 16
build_ws_upgrade:
    do
        let retv @ abi.ret0
        let key @ abi.arg0, dst @ abi.arg1, cap @ abi.arg2
        let idx @ abi.arg3, ptr @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1

        if key == 0 then
            retv = -1
            ret
        end
        if dst == 0 then
            retv = -1
            ret
        end
        if cap <u HTTP_WS_UPGRADE_LEN then
            retv = -1
            ret
        end

        idx = 0
        while idx <u 28 do
            t0 = mem8[key + idx]
            if t0 == 0 then
                retv = -1
                ret
            end
            if t0 == 13 then
                retv = -1
                ret
            end
            if t0 == 10 then
                retv = -1
                ret
            end
            idx += 1
        end

        if_arch aarch64
            addr @ptr, _s_ws_up_pre
        elseif_arch x86
            lea @ptr, [rel _s_ws_up_pre]
        end
        idx = 0
        while idx <u 97 do
            t0 = mem8[ptr + idx]
            mem8[dst + idx] = t0
            idx += 1
        end

        ptr = dst
        ptr += 97
        idx = 0
        while idx <u 28 do
            t0 = mem8[key + idx]
            mem8[ptr + idx] = t0
            idx += 1
        end

        movi @t0, 0x0a0d0a0d
        mem32[dst + 125] = t0
        retv = HTTP_WS_UPGRADE_LEN
        ret
    end

// is_loopback_host(arg0=val, arg1=len, arg2=expected_port) -> ret0 = 1 if valid loopback host, else 0
// Accepts "localhost" (ASCII case-insensitive), "127.0.0.1", or "[::1]", optionally followed
// by ":<port>" (1..5 decimal digits, 1..65535).
// When expected_port != 0, requires explicit ":<port>" with port == expected_port (omitted port
// is rejected when expected_port != 0). Rejects any other host, whitespace, userinfo, or suffix.
align 16
is_loopback_host:
    do
        let retv @ abi.ret0
        let val @ abi.arg0, len @ abi.arg1, exp @ abi.arg2
        let pos @ abi.arg3, port @ abi.arg4, digs @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1

        if val == 0 then
            retv = 0
            ret
        end
        if len <u 5 then
            retv = 0
            ret
        end

        // Zero-extend u32 expected_port in case upper 32 bits are non-zero
        exp:32 = exp:32

        pos = 0
        t0 = mem8[val + 0]
        if t0 == '[' then
            // Match "[::1]" (5 bytes)
            t0 = mem32[val + 0]
            movi @t1, 0x313a3a5b            // "[::1"
            if t0 ~= t1 then
                retv = 0
                ret
            end
            t0 = mem8[val + 4]
            if t0 ~= ']' then
                retv = 0
                ret
            end
            pos = 5
        elseif t0 == '1' then
            // Match "127.0.0.1" (9 bytes)
            if len <u 9 then
                retv = 0
                ret
            end
            t0 = mem32[val + 0]
            movi @t1, 0x2e373231            // "127."
            if t0 ~= t1 then
                retv = 0
                ret
            end
            t0 = mem32[val + 4]
            movi @t1, 0x2e302e30            // "0.0."
            if t0 ~= t1 then
                retv = 0
                ret
            end
            t0 = mem8[val + 8]
            if t0 ~= '1' then
                retv = 0
                ret
            end
            pos = 9
        else
            // Match "localhost" (9 bytes, ASCII case-insensitive)
            if len <u 9 then
                retv = 0
                ret
            end
            if_arch aarch64
                addr @port, _s_localhost
            elseif_arch x86
                lea @port, [rel _s_localhost]
            end
            digs = 0
            while digs <u 9 do
                t0 = mem8[val + digs]
                if t0 >=u 'A' then
                    if t0 <=u 'Z' then
                        t0 |= 0x20
                    end
                end
                t1 = mem8[port + digs]
                if t0 ~= t1 then
                    retv = 0
                    ret
                end
                digs += 1
            end
            pos = 9
        end

        // End of host: either end-of-string or ":<port>"
        if pos == len then
            if exp ~= 0 then
                retv = 0
                ret
            end
            retv = 1
            ret
        end

        t0 = mem8[val + pos]
        if t0 ~= ':' then
            retv = 0
            ret
        end
        pos += 1

        port = 0
        digs = 0
        while pos <u len do
            t0 = mem8[val + pos]
            if t0 <u '0' then
                retv = 0
                ret
            end
            t0 -= '0'
            if t0 >u 9 then
                retv = 0
                ret
            end
            // port = port * 10 + t0
            port <<= 1
            t0 += port
            port <<= 2
            port += t0
            digs += 1
            if digs >u 5 then
                retv = 0
                ret
            end
            pos += 1
        end

        if digs == 0 then
            retv = 0
            ret
        end
        if port == 0 then
            retv = 0
            ret
        end
        t0 = port
        t0 >>= 16
        if t0 ~= 0 then
            retv = 0
            ret
        end
        if exp ~= 0 then
            if port ~= exp then
                retv = 0
                ret
            end
        end
        retv = 1
        ret
    end

// is_loopback_origin(arg0=val, arg1=len, arg2=expected_port) -> ret0 = 1 if valid loopback origin, else 0
// Accepts "http://" or "https://" (ASCII case-insensitive scheme) followed immediately by a valid
// loopback host (delegating to is_loopback_host), with no path, query, fragment, userinfo, or suffix.
align 16
is_loopback_origin:
    do
        let retv @ abi.ret0
        let val @ abi.arg0, len @ abi.arg1, exp @ abi.arg2
        let skip @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

        if val == 0 then
            retv = 0
            ret
        end
        if len <u 12 then
            // Minimum valid origin is "http://[::1]" (7 + 5 = 12 bytes)
            retv = 0
            ret
        end

        // Check ASCII case-insensitive "http" prefix
        t0 = mem32[val + 0]
        movi @t1, 0x20202020
        t0:32 |= t1:32
        movi @t1, 0x70747468                // "http"
        if t0 ~= t1 then
            retv = 0
            ret
        end

        // Check "://" (http://) or "s://" / "S://" (https://)
        t0 = mem8[val + 4]
        if t0 == ':' then
            skip = 7
        else
            t0 |= 0x20
            if t0 ~= 's' then
                retv = 0
                ret
            end
            if len <u 13 then
                // Minimum valid https origin is "https://[::1]" (8 + 5 = 13 bytes)
                retv = 0
                ret
            end
            t0 = mem8[val + 5]
            if t0 ~= ':' then
                retv = 0
                ret
            end
            skip = 8
        end

        // Verify "//" immediately after ':'
        t1 = skip
        t1 -= 2
        t0 = mem16[val + t1]
        movi @t1, 0x2f2f                    // "//"
        if t0 ~= t1 then
            retv = 0
            ret
        end

        frame save abi.lr, align 16
            val += skip
            len -= skip
            invoke is_loopback_host
        end
        ret
    end

// Shared read-only protocol string constants
align 4
_s_localhost: byte "localhost"
_s_host:    byte "host"
_s_clen:    byte "content-length"
_s_ctype:   byte "content-type"
_s_conn:    byte "connection"
_s_close:   byte "close"
_s_te:      byte "transfer-encoding"
_s_h11:     byte "HTTP/1.1 ", 0
_s_r_ok:    byte " OK", 13, 10, 0
_s_r_bad:   byte " Bad Request", 13, 10, 0
_s_r_nf:    byte " Not Found", 13, 10, 0
_s_r_err:   byte " Internal Server Error", 13, 10, 0
_s_h_ct:    byte "Content-Type: ", 0
_s_h_cl:    byte 13, 10, "Content-Length: ", 0
_s_h_tail:  byte 13, 10, "Server: kyogre/1.0", 13, 10, "Connection: keep-alive", 13, 10, 13, 10, 0
_s_sp:      byte " ", 0
_s_rq_mid:  byte " HTTP/1.1", 13, 10, "Host: ", 0
_s_rq_post: byte 13, 10, "Content-Type: application/json", 13, 10, "Content-Length: ", 0
_s_rq_end:  byte 13, 10, "User-Agent: kcurl/1.0", 13, 10, "Connection: close", 13, 10, 13, 10, 0
_s_ws_up_pre:
    byte "HTTP/1.1 101 Switching Protocols", 13, 10
    byte "Upgrade: websocket", 13, 10
    byte "Connection: Upgrade", 13, 10
    byte "Sec-WebSocket-Accept: "
assert $ - _s_ws_up_pre == 97
end
