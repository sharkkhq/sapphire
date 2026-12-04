// std/parse/pem.asm — Layer 1: Freestanding Dual-Arch Strict PEM Parser (RFC 7468)
// Dependencies: std/enc/codec.asm (for base64_decode ONLY; zero OS/syscall, zero mutable globals, 0 bytes on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), 100% pure portable `do ... end`.
// Regions: text

import "std/enc/codec.asm" as codec

if_arch x86
    bits 64
end

// ============================================================================
// Structs
// ============================================================================

struct PemBlock, layout=c
    label_ptr: u64
    label_len: u64
    der_len:   u64
    next_off:  u64
end
assert PemBlock.SIZE == 32
assert PemBlock.label_ptr == 0
assert PemBlock.label_len == 8
assert PemBlock.der_len == 16
assert PemBlock.next_off == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// Internal helper: check ptr[0..5) == "-----"
contract pem_is_5dashes
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

// Internal helper: check ptr[0..11) == "-----BEGIN "
contract pem_is_begin_pfx
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

// Internal helper: check ptr[0..9) == "-----END "
contract pem_is_end_pfx
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

// Internal helper: exact byte equality a[0..len) == b[0..len)
contract pem_memeq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function pem_decode_next(src: *const u8, len: usize, dst_der: *u8, dst_cap: usize, out: *PemBlock): bool
contract pem_decode_next
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Internal: check ptr[0..5) == "-----" -> 1 or 0
pem_is_5dashes:
    do
        let ptr @ abi.arg0, idx @ abi.arg1, bv @ abi.t0
        let rv0 @ abi.ret0

        idx = 0
        while idx <u 5 do
            bv = mem8[ptr + idx]
            if bv ~= '-' then
                rv0 = 0
                ret
            end
            idx += 1
        end
        rv0 = 1
        ret
    end

// Internal: check ptr[0..11) == "-----BEGIN " -> 1 or 0
pem_is_begin_pfx:
    do
        let ptr @ abi.arg0, idx @ abi.arg1, bv @ abi.t0
        let rv0 @ abi.ret0

        idx = 0
        while idx <u 5 do
            bv = mem8[ptr + idx]
            if bv ~= '-' then
                rv0 = 0
                ret
            end
            idx += 1
        end
        bv = mem8[ptr + 5]
        if bv ~= 'B' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 6]
        if bv ~= 'E' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 7]
        if bv ~= 'G' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 8]
        if bv ~= 'I' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 9]
        if bv ~= 'N' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 10]
        if bv ~= ' ' then
            rv0 = 0
            ret
        end
        rv0 = 1
        ret
    end

// Internal: check ptr[0..9) == "-----END " -> 1 or 0
pem_is_end_pfx:
    do
        let ptr @ abi.arg0, idx @ abi.arg1, bv @ abi.t0
        let rv0 @ abi.ret0

        idx = 0
        while idx <u 5 do
            bv = mem8[ptr + idx]
            if bv ~= '-' then
                rv0 = 0
                ret
            end
            idx += 1
        end
        bv = mem8[ptr + 5]
        if bv ~= 'E' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 6]
        if bv ~= 'N' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 7]
        if bv ~= 'D' then
            rv0 = 0
            ret
        end
        bv = mem8[ptr + 8]
        if bv ~= ' ' then
            rv0 = 0
            ret
        end
        rv0 = 1
        ret
    end

// Internal: exact byte equality a[0..len) == b[0..len) -> 1 or 0
pem_memeq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, len @ abi.arg2
        let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
        let rv0 @ abi.ret0

        idx = 0
        while idx <u len do
            ba = mem8[pa + idx]
            bb = mem8[pb + idx]
            if ba ~= bb then
                rv0 = 0
                ret
            end
            idx += 1
        end
        rv0 = 1
        ret
    end

// Decode next PEM block from src[0..len) into dst_der[0..dst_cap) -> 1 on success, 0 on error/EOF
pem_decode_next:
    do
        let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3, out_in @ abi.arg4
        let src @ abi.s0, len @ abi.s1, pos @ abi.s2, der_len @ abi.s3, qlen @ abi.s4, at_bol @ abi.s5
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t_a @ abi.arg4, t_b @ abi.arg5
        let u0 @ abi.t0, u1 @ abi.t1
        let rv0 @ abi.ret0, rv1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dst_der: u64, dst_cap: u64, out_p: u64, label_ptr: u64, label_len: u64, saw_pad: u64, qbuf: u64, scan_p: u64), align 16
            src = src_in
            len = len_in
            mem64[stack + frame.dst_der] = dst_in
            mem64[stack + frame.dst_cap] = cap_in
            mem64[stack + frame.out_p] = out_in
            u0 = 0
            mem64[stack + frame.label_ptr] = u0
            mem64[stack + frame.label_len] = u0
            mem64[stack + frame.saw_pad] = u0

            // Phase 1: Scan line-by-line for "-----BEGIN <LABEL>-----"
            pos = 0
            while pos <u len do
                u0 = len
                u0 -= pos
                if u0 >=u 17 then
                    a0 = src
                    a0 += pos
                    invoke pem_is_begin_pfx
                    if rv0 ~= 0 then
                        // Found "-----BEGIN " at pos; scan for non-empty label followed by "-----"
                        u0 = pos
                        u0 += 11
                        mem64[stack + frame.scan_p] = u0
                        while u0 <u len do
                            u1 = mem8[src + u0]
                            if u1 == '\r' then
                                break
                            end
                            if u1 == '\n' then
                                break
                            end
                            if u1 == '-' then
                                t_a = len
                                t_a -= u0
                                if t_a >=u 5 then
                                    mem64[stack + frame.scan_p] = u0
                                    a0 = src
                                    a0 += u0
                                    invoke pem_is_5dashes
                                    u0 = mem64[stack + frame.scan_p]
                                    if rv0 ~= 0 then
                                        break
                                    end
                                end
                            end
                            u0 += 1
                        end

                        // u0 is candidate end of label; verify label_len > 0 and "-----" at u0
                        t_a = pos
                        t_a += 11
                        if u0 >u t_a then
                            t_b = len
                            t_b -= u0
                            if t_b >=u 5 then
                                mem64[stack + frame.scan_p] = u0
                                a0 = src
                                a0 += u0
                                invoke pem_is_5dashes
                                u0 = mem64[stack + frame.scan_p]
                                if rv0 ~= 0 then
                                    // Valid label: lbl_ptr = src + pos + 11, lbl_len = u0 - (pos + 11)
                                    t_a = pos
                                    t_a += 11
                                    t_b = u0
                                    t_b -= t_a
                                    t_a += src
                                    mem64[stack + frame.label_ptr] = t_a
                                    mem64[stack + frame.label_len] = t_b

                                    // Advance past "-----" and optional trailing spaces/tabs + newline
                                    u0 += 5
                                    while u0 <u len do
                                        u1 = mem8[src + u0]
                                        if u1 == ' ' then
                                            u0 += 1
                                        else
                                            if u1 == '\t' then
                                                u0 += 1
                                            else
                                                break
                                            end
                                        end
                                    end

                                    t_a = 0
                                    if u0 <u len then
                                        u1 = mem8[src + u0]
                                        if u1 == '\r' then
                                            u0 += 1
                                            if u0 <u len then
                                                u1 = mem8[src + u0]
                                                if u1 == '\n' then
                                                    u0 += 1
                                                    t_a = 1
                                                else
                                                    t_a = 1
                                                end
                                            else
                                                t_a = 1
                                            end
                                        else
                                            if u1 == '\n' then
                                                u0 += 1
                                                t_a = 1
                                            end
                                        end
                                    end

                                    if t_a ~= 0 then
                                        pos = u0
                                        break
                                    else
                                        // Trailing garbage on BEGIN line: reset label_len and skip line
                                        u1 = 0
                                        mem64[stack + frame.label_len] = u1
                                    end
                                end
                            end
                        end
                    end
                end

                // Skip to byte after next '\n' (or EOF)
                while pos <u len do
                    u1 = mem8[src + pos]
                    pos += 1
                    if u1 == '\n' then
                        break
                    end
                end
            end

            // Check if a BEGIN banner was found
            u0 = mem64[stack + frame.label_len]
            if u0 == 0 then
                rv0 = 0
            else
                // Phase 2: Stream Base64 quartets via codec.base64_decode until "-----END <LABEL>-----"
                der_len = 0
                qlen = 0
                at_bol = 1
                // Use scan_p as status: 0 = running, 1 = done ok, 2 = error
                u0 = 0
                mem64[stack + frame.scan_p] = u0

                while pos <u len do
                    u1 = mem8[src + pos]

                    // Check for END banner at beginning of line
                    if at_bol ~= 0 then
                        if u1 == '-' then
                            t_a = mem64[stack + frame.label_len]
                            t_b = t_a
                            t_b += 14
                            u0 = len
                            u0 -= pos
                            if u0 <u t_b then
                                u0 = 2
                                mem64[stack + frame.scan_p] = u0
                                break
                            end

                            // Verify "-----END "
                            a0 = src
                            a0 += pos
                            invoke pem_is_end_pfx
                            if rv0 == 0 then
                                u0 = 2
                                mem64[stack + frame.scan_p] = u0
                                break
                            end

                            // Verify exact <LABEL> match
                            a0 = src
                            a0 += pos
                            a0 += 9
                            a1 = mem64[stack + frame.label_ptr]
                            a2 = mem64[stack + frame.label_len]
                            invoke pem_memeq
                            if rv0 == 0 then
                                u0 = 2
                                mem64[stack + frame.scan_p] = u0
                                break
                            end

                            // Verify trailing "-----"
                            a0 = src
                            a0 += pos
                            a0 += 9
                            u0 = mem64[stack + frame.label_len]
                            a0 += u0
                            invoke pem_is_5dashes
                            if rv0 == 0 then
                                u0 = 2
                                mem64[stack + frame.scan_p] = u0
                                break
                            end

                            // Advance past "-----END <LABEL>-----"
                            u0 = mem64[stack + frame.label_len]
                            pos += 14
                            pos += u0

                            // Skip optional trailing spaces/tabs
                            while pos <u len do
                                u1 = mem8[src + pos]
                                if u1 == ' ' then
                                    pos += 1
                                else
                                    if u1 == '\t' then
                                        pos += 1
                                    else
                                        break
                                    end
                                end
                            end

                            // Consume optional line ending (\r\n, \n, \r) or EOF; reject trailing garbage
                            if pos <u len then
                                u1 = mem8[src + pos]
                                if u1 == '\r' then
                                    pos += 1
                                    if pos <u len then
                                        u1 = mem8[src + pos]
                                        if u1 == '\n' then
                                            pos += 1
                                        end
                                    end
                                else
                                    if u1 == '\n' then
                                        pos += 1
                                    else
                                        u0 = 2
                                        mem64[stack + frame.scan_p] = u0
                                        break
                                    end
                                end
                            end

                            // Reject dangling non-multiple-of-4 Base64 characters
                            if qlen ~= 0 then
                                u0 = 2
                                mem64[stack + frame.scan_p] = u0
                                break
                            end

                            u0 = 1
                            mem64[stack + frame.scan_p] = u0
                            break
                        end
                    end

                    pos += 1

                    if u1 == '\n' then
                        at_bol = 1
                    else
                        if u1 == '\r' then
                            // Whitespace; leave at_bol unchanged (next '\n' sets at_bol = 1)
                            u0 = 0
                        else
                            if u1 == ' ' then
                                at_bol = 0
                            else
                                if u1 == '\t' then
                                    at_bol = 0
                                else
                                    at_bol = 0
                                    // Reject any Base64 character after '=' padding was seen
                                    u0 = mem64[stack + frame.saw_pad]
                                    if u0 ~= 0 then
                                        u0 = 2
                                        mem64[stack + frame.scan_p] = u0
                                        break
                                    end

                                    // Append to 4-byte quartet buffer on stack
                                    addr_stack @t_a, frame.qbuf
                                    mem8[t_a + qlen] = u1
                                    qlen += 1

                                    if qlen == 4 then
                                        addr_stack @a0, frame.qbuf
                                        a1 = 4
                                        a2 = mem64[stack + frame.dst_der]
                                        a2 += der_len
                                        a3 = mem64[stack + frame.dst_cap]
                                        a3 -= der_len
                                        invoke codec.base64_decode
                                        if rv1 == 0 then
                                            u0 = 2
                                            mem64[stack + frame.scan_p] = u0
                                            break
                                        end
                                        der_len += rv0
                                        if rv0 <u 3 then
                                            u0 = 1
                                            mem64[stack + frame.saw_pad] = u0
                                        end
                                        qlen = 0
                                    end
                                end
                            end
                        end
                    end
                end

                u0 = mem64[stack + frame.scan_p]
                if u0 == 1 then
                    t_a = mem64[stack + frame.out_p]
                    u0 = mem64[stack + frame.label_ptr]
                    mem64[t_a + PemBlock.label_ptr] = u0
                    u0 = mem64[stack + frame.label_len]
                    mem64[t_a + PemBlock.label_len] = u0
                    mem64[t_a + PemBlock.der_len] = der_len
                    mem64[t_a + PemBlock.next_off] = pos
                    rv0 = 1
                else
                    rv0 = 0
                end
            end
        end
        ret
    end

end
