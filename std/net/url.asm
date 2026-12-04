// std/net/url.asm — Layer 1: Freestanding Dual-Arch URL Parser & Percent Codec (RFC 3986)
// Dependencies: none (zero OS/syscall references, zero mutable globals, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), 100% pure portable `do ... end`.
// Regions: text

if_arch x86
    bits 64
end

// ============================================================================
// Structs
// ============================================================================

struct Url, layout=c
    scheme_off: u32         // +0
    scheme_len: u32         // +4
    host_off:   u32         // +8
    host_len:   u32         // +12
    path_off:   u32         // +16
    path_len:   u32         // +20
    query_off:  u32         // +24 (after '?', 0 if absent)
    query_len:  u32         // +28
    frag_off:   u32         // +32 (after '#', 0 if absent)
    frag_len:   u32         // +36
    port:       u16         // +40 (parsed port, or default 80/443/0)
    has_port:   u8          // +42 (1 if explicit :port present, 0 otherwise)
    is_ipv6:    u8          // +43 (1 if bracketed IPv6 literal, 0 otherwise)
    _pad:       u32         // +44
end
assert Url.SIZE == 48
assert Url.scheme_off == 0
assert Url.scheme_len == 4
assert Url.host_off == 8
assert Url.host_len == 12
assert Url.path_off == 16
assert Url.path_len == 20
assert Url.query_off == 24
assert Url.query_len == 28
assert Url.frag_off == 32
assert Url.frag_len == 36
assert Url.port == 40
assert Url.has_port == 42
assert Url.is_ipv6 == 43
assert Url._pad == 44

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function url_parse(src: *const u8, len: usize, out: *Url): bool
contract url_parse
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function url_percent_decode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract url_percent_decode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function url_percent_encode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract url_percent_encode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Parse scheme://[host|ipv6][:port][/path][?query][#fragment] into *out.
// Returns 1 on success, 0 on malformed URL.
url_parse:
    do
        let src_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let src @ abi.s0, len @ abi.s1, out @ abi.s2, pos @ abi.s3, mark @ abi.s4
        let b @ abi.arg0, c @ abi.arg1, acc @ abi.arg3
        let ok @ abi.arg4, flg @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4
            src = src_in
            len = len_in
            out = out_in
            ok = 1

            // Zero *out (48 bytes)
            t0 = 0
            mem64[out + 0] = t0
            mem64[out + 8] = t0
            mem64[out + 16] = t0
            mem64[out + 24] = t0
            mem64[out + 32] = t0
            mem64[out + 40] = t0

            // Reject empty URL or len > 0xFFFFFFFF
            if len == 0 then
                ok = 0
            else
                t0 = len
                t0 >>= 32
                if t0 ~= 0 then
                    ok = 0
                end
            end

            // Reject control chars (<= 0x20) and DEL (0x7F) anywhere in input
            if ok == 1 then
                pos = 0
                while pos <u len do
                    b = mem8[src + pos]
                    if b <=u 32 then
                        ok = 0
                        break
                    end
                    if b == 127 then
                        ok = 0
                        break
                    end
                    pos += 1
                end
            end

            // 1. Parse scheme (RFC 3986: ALPHA *( ALPHA / DIGIT / "+" / "-" / "." )) followed by "://"
            if ok == 1 then
                b = mem8[src]
                c = b
                c |= 0x20
                c -= 97
                if c >=u 26 then
                    ok = 0
                end
            end

            if ok == 1 then
                pos = 1
                while pos <u len do
                    b = mem8[src + pos]
                    if b == 58 then
                        break
                    end
                    // Validate scheme char
                    t0 = 0
                    c = b
                    c |= 0x20
                    c -= 97
                    if c <u 26 then
                        t0 = 1
                    else
                        c = b
                        c -= 48
                        if c <u 10 then
                            t0 = 1
                        else
                            if b == 43 then
                                t0 = 1
                            else
                                if b == 45 then
                                    t0 = 1
                                else
                                    if b == 46 then
                                        t0 = 1
                                    end
                                end
                            end
                        end
                    end
                    if t0 == 0 then
                        ok = 0
                        break
                    end
                    pos += 1
                end
            end

            // Verify "://"
            if ok == 1 then
                t0 = pos
                t0 += 3
                if t0 >u len then
                    ok = 0
                else
                    b = mem8[src + pos]
                    if b ~= 58 then
                        ok = 0
                    else
                        t1 = pos
                        t1 += 1
                        b = mem8[src + t1]
                        if b ~= 47 then
                            ok = 0
                        else
                            t1 += 1
                            b = mem8[src + t1]
                            if b ~= 47 then
                                ok = 0
                            else
                                mem32[out + Url.scheme_len] = pos:32
                                pos += 3
                            end
                        end
                    end
                end
            end

            // 2. Parse host (bracketed IPv6 or hostname/IPv4)
            if ok == 1 then
                if pos >=u len then
                    ok = 0
                else
                    b = mem8[src + pos]
                    if b == 91 then
                        // Bracketed IPv6: [interior]
                        pos += 1
                        mark = pos
                        while pos <u len do
                            b = mem8[src + pos]
                            if b == 93 then
                                break
                            end
                            if b == 91 then
                                ok = 0
                                break
                            end
                            pos += 1
                        end
                        if ok == 1 then
                            if pos >=u len then
                                ok = 0
                            else
                                t0 = pos
                                t0 -= mark
                                if t0 == 0 then
                                    ok = 0
                                else
                                    mem32[out + Url.host_off] = mark:32
                                    mem32[out + Url.host_len] = t0:32
                                    t1 = 1
                                    mem8[out + Url.is_ipv6] = t1
                                    pos += 1
                                    // Next char (if any) must be ':', '/', '?', or '#'
                                    if pos <u len then
                                        b = mem8[src + pos]
                                        t0 = 0
                                        if b == 58 then
                                            t0 = 1
                                        else
                                            if b == 47 then
                                                t0 = 1
                                            else
                                                if b == 63 then
                                                    t0 = 1
                                                else
                                                    if b == 35 then
                                                        t0 = 1
                                                    end
                                                end
                                            end
                                        end
                                        if t0 == 0 then
                                            ok = 0
                                        end
                                    end
                                end
                            end
                        end
                    else
                        // Standard host (not bracketed)
                        mark = pos
                        while pos <u len do
                            b = mem8[src + pos]
                            if b == 58 then
                                break
                            end
                            if b == 47 then
                                break
                            end
                            if b == 63 then
                                break
                            end
                            if b == 35 then
                                break
                            end
                            if b == 91 then
                                ok = 0
                                break
                            end
                            if b == 93 then
                                ok = 0
                                break
                            end
                            pos += 1
                        end
                        if ok == 1 then
                            t0 = pos
                            t0 -= mark
                            if t0 == 0 then
                                ok = 0
                            else
                                mem32[out + Url.host_off] = mark:32
                                mem32[out + Url.host_len] = t0:32
                            end
                        end
                    end
                end
            end

            // 3. Optional :port or default port from scheme
            if ok == 1 then
                flg = 0
                if pos <u len then
                    b = mem8[src + pos]
                    if b == 58 then
                        flg = 1
                    end
                end
                if flg == 1 then
                    pos += 1
                    acc = 0
                    flg = 0
                    while pos <u len do
                        b = mem8[src + pos]
                        if b == 47 then
                            break
                        end
                        if b == 63 then
                            break
                        end
                        if b == 35 then
                            break
                        end
                        c = b
                        c -= 48
                        if c >=u 10 then
                            ok = 0
                            break
                        end
                        // acc = acc * 10 + c
                        t0 = acc
                        acc <<= 2
                        acc += t0
                        acc <<= 1
                        acc += c
                        // Reject port > 65535
                        t0 = acc
                        t0 >>= 16
                        if t0 ~= 0 then
                            ok = 0
                            break
                        end
                        flg += 1
                        pos += 1
                    end
                    if ok == 1 then
                        if flg == 0 then
                            ok = 0
                        else
                            mem16[out + Url.port] = acc
                            t0 = 1
                            mem8[out + Url.has_port] = t0
                        end
                    end
                else
                    // Default port: http/ws -> 80, https/wss -> 443, else 0
                    acc = 0
                    t1 = mem32[out + Url.scheme_len]
                    if t1 == 4 then
                        b = mem8[src + 0]
                        b |= 0x20
                        if b == 104 then
                            b = mem8[src + 1]
                            b |= 0x20
                            if b == 116 then
                                b = mem8[src + 2]
                                b |= 0x20
                                if b == 116 then
                                    b = mem8[src + 3]
                                    b |= 0x20
                                    if b == 112 then
                                        acc = 80
                                    end
                                end
                            end
                        end
                    else
                        if t1 == 5 then
                            b = mem8[src + 0]
                            b |= 0x20
                            if b == 104 then
                                b = mem8[src + 1]
                                b |= 0x20
                                if b == 116 then
                                    b = mem8[src + 2]
                                    b |= 0x20
                                    if b == 116 then
                                        b = mem8[src + 3]
                                        b |= 0x20
                                        if b == 112 then
                                            b = mem8[src + 4]
                                            b |= 0x20
                                            if b == 115 then
                                                acc = 443
                                            end
                                        end
                                    end
                                end
                            end
                        else
                            if t1 == 2 then
                                b = mem8[src + 0]
                                b |= 0x20
                                if b == 119 then
                                    b = mem8[src + 1]
                                    b |= 0x20
                                    if b == 115 then
                                        acc = 80
                                    end
                                end
                            else
                                if t1 == 3 then
                                    b = mem8[src + 0]
                                    b |= 0x20
                                    if b == 119 then
                                        b = mem8[src + 1]
                                        b |= 0x20
                                        if b == 115 then
                                            b = mem8[src + 2]
                                            b |= 0x20
                                            if b == 115 then
                                                acc = 443
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    mem16[out + Url.port] = acc
                end
            end

            // 4. Optional /path
            if ok == 1 then
                if pos <u len then
                    b = mem8[src + pos]
                    if b == 47 then
                        mark = pos
                        while pos <u len do
                            b = mem8[src + pos]
                            if b == 63 then
                                break
                            end
                            if b == 35 then
                                break
                            end
                            pos += 1
                        end
                        t0 = pos
                        t0 -= mark
                        mem32[out + Url.path_off] = mark:32
                        mem32[out + Url.path_len] = t0:32
                    end
                end
            end

            // 5. Optional ?query
            if ok == 1 then
                if pos <u len then
                    b = mem8[src + pos]
                    if b == 63 then
                        pos += 1
                        mark = pos
                        while pos <u len do
                            b = mem8[src + pos]
                            if b == 35 then
                                break
                            end
                            pos += 1
                        end
                        t0 = pos
                        t0 -= mark
                        mem32[out + Url.query_off] = mark:32
                        mem32[out + Url.query_len] = t0:32
                    end
                end
            end

            // 6. Optional #fragment
            if ok == 1 then
                if pos <u len then
                    b = mem8[src + pos]
                    if b == 35 then
                        pos += 1
                        t0 = len
                        t0 -= pos
                        mem32[out + Url.frag_off] = pos:32
                        mem32[out + Url.frag_len] = t0:32
                    end
                end
            end

            r0 = ok
        end
        ret
    end

// Percent-decode src[0..len) into dst[0..dst_cap).
// Returns (written, 1) on success or (0, 0) on invalid %XX escape or capacity overflow.
url_percent_decode:
    do
        let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
        let src @ abi.s0, dst @ abi.s1, cap @ abi.s2
        let len @ abi.arg4, ok @ abi.arg5
        let idx @ abi.t0, out @ abi.t1
        let b @ abi.arg0, hi @ abi.arg1, lo @ abi.arg2, tmp @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.s0, abi.s1, abi.s2
            src = src_in
            len = len_in
            dst = dst_in
            cap = cap_in
            idx = 0
            out = 0
            ok = 1

            while idx <u len do
                if out >=u cap then
                    ok = 0
                    break
                end
                b = mem8[src + idx]
                if b == 37 then
                    // Need 2 more bytes after '%'
                    tmp = len
                    tmp -= idx
                    if tmp <u 3 then
                        ok = 0
                        break
                    end
                    tmp = idx
                    tmp += 1
                    hi = mem8[src + tmp]
                    tmp += 1
                    lo = mem8[src + tmp]

                    // Decode hi hex digit -> 0..15 or 255
                    tmp = hi
                    tmp -= 48
                    if tmp <u 10 then
                        hi = tmp
                    else
                        tmp = hi
                        tmp |= 0x20
                        tmp -= 97
                        if tmp <u 6 then
                            hi = tmp
                            hi += 10
                        else
                            ok = 0
                            break
                        end
                    end

                    // Decode lo hex digit -> 0..15 or 255
                    tmp = lo
                    tmp -= 48
                    if tmp <u 10 then
                        lo = tmp
                    else
                        tmp = lo
                        tmp |= 0x20
                        tmp -= 97
                        if tmp <u 6 then
                            lo = tmp
                            lo += 10
                        else
                            ok = 0
                            break
                        end
                    end

                    hi <<= 4
                    hi |= lo
                    mem8[dst + out] = hi
                    out += 1
                    idx += 3
                else
                    mem8[dst + out] = b
                    out += 1
                    idx += 1
                end
            end

            if ok == 1 then
                r0 = out
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

// Percent-encode src[0..len) into dst[0..dst_cap).
// RFC 3986 unreserved (A-Z, a-z, 0-9, '-', '_', '.', '~') pass through; all others -> %XX uppercase.
// Returns (written, 1) on success or (0, 0) on capacity overflow.
url_percent_encode:
    do
        let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
        let src @ abi.s0, dst @ abi.s1, cap @ abi.s2
        let len @ abi.arg4, ok @ abi.arg5
        let idx @ abi.t0, out @ abi.t1
        let b @ abi.arg0, c @ abi.arg1, nib @ abi.arg2, unres @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.s0, abi.s1, abi.s2
            src = src_in
            len = len_in
            dst = dst_in
            cap = cap_in
            idx = 0
            out = 0
            ok = 1

            while idx <u len do
                b = mem8[src + idx]
                unres = 0
                c = b
                c |= 0x20
                c -= 97
                if c <u 26 then
                    unres = 1
                else
                    c = b
                    c -= 48
                    if c <u 10 then
                        unres = 1
                    else
                        if b == 45 then
                            unres = 1
                        else
                            if b == 46 then
                                unres = 1
                            else
                                if b == 95 then
                                    unres = 1
                                else
                                    if b == 126 then
                                        unres = 1
                                    end
                                end
                            end
                        end
                    end
                end

                if unres == 1 then
                    if out >=u cap then
                        ok = 0
                        break
                    end
                    mem8[dst + out] = b
                    out += 1
                else
                    // Need 3 bytes in dst
                    if out >=u cap then
                        ok = 0
                        break
                    end
                    c = cap
                    c -= out
                    if c <u 3 then
                        ok = 0
                        break
                    end
                    c = 37
                    mem8[dst + out] = c
                    out += 1

                    nib = b
                    nib >>= 4
                    if nib <u 10 then
                        nib += 48
                    else
                        nib += 55
                    end
                    mem8[dst + out] = nib
                    out += 1

                    nib = b
                    nib &= 15
                    if nib <u 10 then
                        nib += 48
                    else
                        nib += 55
                    end
                    mem8[dst + out] = nib
                    out += 1
                end
                idx += 1
            end

            if ok == 1 then
                r0 = out
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

end
