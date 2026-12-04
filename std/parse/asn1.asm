// std/parse/asn1.asm — Layer 1: Freestanding Dual-Arch Strict ASN.1 DER Parser
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), 100% pure portable `do ... end`.
// Strictly bounds-checked against hostile X.509 certificates (ITU-T X.690 DER).
// Regions: text

if_arch x86
    bits 64
end

// ============================================================================
// Tag Constants & Structs
// ============================================================================

ASN1_BOOL      = 0x01
ASN1_INT       = 0x02
ASN1_BIT_STR   = 0x03
ASN1_OCTET_STR = 0x04
ASN1_NULL      = 0x05
ASN1_OID       = 0x06
ASN1_UTF8_STR  = 0x0C
ASN1_PRINT_STR = 0x13
ASN1_IA5_STR   = 0x16
ASN1_UTC_TIME  = 0x17
ASN1_GEN_TIME  = 0x18
ASN1_SEQ       = 0x30
ASN1_SET       = 0x31
ASN1_CTX0      = 0xA0
ASN1_CTX3      = 0xA3

struct Asn1Elem, layout=c
    tag:         u8
    constructed: u8
    _pad:        u16
    hdr_len:     u32
    val_ptr:     u64
    val_len:     u64
    total_len:   u64
end
assert Asn1Elem.SIZE == 32
assert Asn1Elem.tag == 0
assert Asn1Elem.constructed == 1
assert Asn1Elem._pad == 2
assert Asn1Elem.hdr_len == 4
assert Asn1Elem.val_ptr == 8
assert Asn1Elem.val_len == 16
assert Asn1Elem.total_len == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function asn1_next(buf: *const u8, len: usize, out: *Asn1Elem): bool
contract asn1_next
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function asn1_expect_tag(buf: *const u8, len: usize, expected_tag: u32, out: *Asn1Elem): bool
contract asn1_expect_tag
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function asn1_read_u64(elem: *const Asn1Elem): (u64, bool)
contract asn1_read_u64
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function asn1_read_uint_bytes(elem: *const Asn1Elem, dst: *u8, dst_cap: usize): (usize, bool)
contract asn1_read_uint_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function asn1_oid_eq(elem: *const Asn1Elem, oid_der: *const u8, oid_len: usize): bool
contract asn1_oid_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// Internal helper: parse two ASCII decimal digits at ptr -> (val 0..99, ok)
contract asn1_dec2
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function asn1_parse_time(elem: *const Asn1Elem, unix_sec_out: *i64): bool
contract asn1_parse_time
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Strict ITU-T X.690 DER TLV decoder -> 1 on success, 0 on malformed/truncated input
asn1_next:
    do
        let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2
        let tag @ abi.arg3, lbyte @ abi.arg4, vlen @ abi.arg5
        let hlen @ abi.t0, tmp @ abi.t1
        let rv0 @ abi.ret0

        // Minimum DER element is 2 bytes (1-byte tag + 1-byte length)
        if len <u 2 then
            rv0 = 0
            ret
        end

        tag = mem8[buf]
        // Reject high-tag-number form (bits 4..0 == 0x1F)
        tmp = tag
        tmp &= 0x1F
        if tmp == 0x1F then
            rv0 = 0
            ret
        end

        lbyte = mem8[buf + 1]
        if lbyte <u 0x80 then
            // Short-form length 0..127
            hlen = 2
            vlen = lbyte
        else
            // Long-form length: low 7 bits = number of length octets (must be 1..4)
            lbyte &= 0x7F
            if lbyte == 0 then
                // Reject indefinite length (0x80)
                rv0 = 0
                ret
            end
            if lbyte >u 4 then
                // Reject length-of-length > 4
                rv0 = 0
                ret
            end

            hlen = lbyte
            hlen += 2
            if len <u hlen then
                // Truncated length field
                rv0 = 0
                ret
            end

            // Reject leading 0x00 in long-form length (non-minimal)
            tmp = mem8[buf + 2]
            if tmp == 0 then
                rv0 = 0
                ret
            end

            // Accumulate big-endian length octets buf[2..hlen)
            vlen = 0
            lbyte = 2
            while lbyte <u hlen do
                tmp = mem8[buf + lbyte]
                vlen <<= 8
                vlen |= tmp
                lbyte += 1
            end

            // Reject non-minimal long-form length (< 128)
            if vlen <u 128 then
                rv0 = 0
                ret
            end
        end

        // Overflow-safe bounds check: val_len <= len - hdr_len
        tmp = len
        tmp -= hlen
        if vlen >u tmp then
            rv0 = 0
            ret
        end

        // Populate Asn1Elem
        mem8[out + Asn1Elem.tag] = tag
        tmp = tag
        tmp >>= 5
        tmp &= 1
        mem8[out + Asn1Elem.constructed] = tmp
        tmp = 0
        mem16[out + Asn1Elem._pad] = tmp
        mem32[out + Asn1Elem.hdr_len] = hlen:32

        tmp = buf
        tmp += hlen
        mem64[out + Asn1Elem.val_ptr] = tmp
        mem64[out + Asn1Elem.val_len] = vlen

        tmp = hlen
        tmp += vlen
        mem64[out + Asn1Elem.total_len] = tmp

        rv0 = 1
        ret
    end

// Decode next DER element and verify tag == expected_tag -> 1 or 0
asn1_expect_tag:
    do
        let buf_in @ abi.arg0, len_in @ abi.arg1, exp_in @ abi.arg2, out_in @ abi.arg3
        let exp @ abi.s0, out_p @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let tag @ abi.t0
        let rv0 @ abi.ret0

        frame save abi.lr, abi.s0, abi.s1, align 16
            exp:32 = exp_in:32
            out_p = out_in
            a0 := buf_in
            a1 := len_in
            a2 = out_p
            invoke asn1_next
            if rv0 ~= 0 then
                tag = mem8[out_p + Asn1Elem.tag]
                if tag == exp then
                    rv0 = 1
                else
                    rv0 = 0
                end
            end
        end
        ret
    end

// Validate canonical non-negative DER INTEGER fitting in u64 -> (value, ok)
asn1_read_u64:
    do
        let elem @ abi.arg0
        let vptr @ abi.arg3, vlen @ abi.arg4, acc @ abi.arg5
        let idx @ abi.t0, bv @ abi.t1
        let rv0 @ abi.ret0, rv1 @ abi.ret1

        bv = mem8[elem + Asn1Elem.tag]
        if bv ~= ASN1_INT then
            rv0 = 0
            rv1 = 0
            ret
        end

        vptr = mem64[elem + Asn1Elem.val_ptr]
        vlen = mem64[elem + Asn1Elem.val_len]
        if vlen == 0 then
            rv0 = 0
            rv1 = 0
            ret
        end

        bv = mem8[vptr]
        // Reject negative integers (MSB set)
        idx = bv
        idx &= 0x80
        if idx ~= 0 then
            rv0 = 0
            rv1 = 0
            ret
        end

        // Check canonical minimal encoding if length > 1
        if vlen >u 1 then
            if bv == 0 then
                bv = mem8[vptr + 1]
                idx = bv
                idx &= 0x80
                if idx == 0 then
                    // Redundant leading 0x00
                    rv0 = 0
                    rv1 = 0
                    ret
                end
                vptr += 1
                vlen -= 1
            end
        end

        // Must fit in u64 (1..8 bytes)
        if vlen >u 8 then
            rv0 = 0
            rv1 = 0
            ret
        end

        acc = 0
        idx = 0
        while idx <u vlen do
            bv = mem8[vptr + idx]
            acc <<= 8
            acc |= bv
            idx += 1
        end

        rv0 = acc
        rv1 = 1
        ret
    end

// Validate canonical non-negative DER INTEGER, strip single canonical 0x00 if needed, copy -> (len, ok)
asn1_read_uint_bytes:
    do
        let elem @ abi.arg0, dst @ abi.arg1, cap @ abi.arg2
        let vptr @ abi.arg3, vlen @ abi.arg4, dst_p @ abi.arg5
        let idx @ abi.t0, bv @ abi.t1
        let rv0 @ abi.ret0, rv1 @ abi.ret1

        bv = mem8[elem + Asn1Elem.tag]
        if bv ~= ASN1_INT then
            rv0 = 0
            rv1 = 0
            ret
        end

        vptr = mem64[elem + Asn1Elem.val_ptr]
        vlen = mem64[elem + Asn1Elem.val_len]
        dst_p = dst
        if vlen == 0 then
            rv0 = 0
            rv1 = 0
            ret
        end

        bv = mem8[vptr]
        // Reject negative integers (MSB set)
        idx = bv
        idx &= 0x80
        if idx ~= 0 then
            rv0 = 0
            rv1 = 0
            ret
        end

        // Canonical minimal check & strip single leading 0x00 when next byte has MSB set
        if vlen >u 1 then
            if bv == 0 then
                bv = mem8[vptr + 1]
                idx = bv
                idx &= 0x80
                if idx == 0 then
                    rv0 = 0
                    rv1 = 0
                    ret
                end
                vptr += 1
                vlen -= 1
            end
        end

        if vlen >u cap then
            rv0 = 0
            rv1 = 0
            ret
        end

        idx = 0
        while idx <u vlen do
            bv = mem8[vptr + idx]
            mem8[dst_p + idx] = bv
            idx += 1
        end

        rv0 = vlen
        rv1 = 1
        ret
    end

// Exact DER OID comparison -> 1 if elem.tag == ASN1_OID and bytes match, else 0
asn1_oid_eq:
    do
        let elem @ abi.arg0, oid @ abi.arg1, olen @ abi.arg2
        let vptr @ abi.arg3, vlen @ abi.arg4, idx @ abi.arg5
        let by0 @ abi.t0, by1 @ abi.t1
        let rv0 @ abi.ret0

        by0 = mem8[elem + Asn1Elem.tag]
        if by0 ~= ASN1_OID then
            rv0 = 0
            ret
        end

        vptr = mem64[elem + Asn1Elem.val_ptr]
        vlen = mem64[elem + Asn1Elem.val_len]
        if vlen ~= olen then
            rv0 = 0
            ret
        end

        idx = 0
        while idx <u vlen do
            by0 = mem8[vptr + idx]
            by1 = mem8[oid + idx]
            if by0 ~= by1 then
                rv0 = 0
                ret
            end
            idx += 1
        end

        rv0 = 1
        ret
    end

// Internal helper: parse two ASCII decimal digits at ptr -> (val, ok)
asn1_dec2:
    do
        let ptr @ abi.arg0
        let dig0 @ abi.arg3, dig1 @ abi.t0, acc @ abi.t1
        let rv0 @ abi.ret0, rv1 @ abi.ret1

        dig0 = mem8[ptr]
        if dig0 <u '0' then
            rv0 = 0
            rv1 = 0
            ret
        end
        if dig0 >u '9' then
            rv0 = 0
            rv1 = 0
            ret
        end
        dig1 = mem8[ptr + 1]
        if dig1 <u '0' then
            rv0 = 0
            rv1 = 0
            ret
        end
        if dig1 >u '9' then
            rv0 = 0
            rv1 = 0
            ret
        end

        dig0 -= '0'
        dig1 -= '0'
        acc = 10
        acc *= dig0
        acc += dig1
        rv0 = acc
        rv1 = 1
        ret
    end

// Parse strict DER UTCTime (13B) or GeneralizedTime (15B) -> Unix epoch seconds (i64)
// Uses Howard Hinnant's civil-to-days formula (exact for 0000..9999, zero lookup tables).
asn1_parse_time:
    do
        let elem_in @ abi.arg0, out_in @ abi.arg1
        let vptr @ abi.s0, out_p @ abi.s1
        let yr @ abi.s2, mo @ abi.s3, dy @ abi.s4, hr @ abi.s5
        let a0 @ abi.arg0
        let t_a @ abi.arg2, t_b @ abi.arg3, t_c @ abi.arg4, t_d @ abi.arg5
        let u0 @ abi.t0, u1 @ abi.t1
        let rv0 @ abi.ret0, rv1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(mi: u64, sc: u64, ok: u64), align 16
            out_p = out_in
            vptr = mem64[elem_in + Asn1Elem.val_ptr]
            t_a = mem64[elem_in + Asn1Elem.val_len]
            u0 = mem8[elem_in + Asn1Elem.tag]
            u1 = 1
            mem64[stack + frame.ok] = u1

            if u0 == ASN1_UTC_TIME then
                if t_a ~= 13 then
                    u1 = 0
                    mem64[stack + frame.ok] = u1
                else
                    u0 = mem8[vptr + 12]
                    if u0 ~= 'Z' then
                        u1 = 0
                        mem64[stack + frame.ok] = u1
                    else
                        // YY
                        a0 = vptr
                        invoke asn1_dec2
                        if rv1 == 0 then
                            u1 = 0
                            mem64[stack + frame.ok] = u1
                        else
                            yr = rv0
                            if yr >=u 50 then
                                yr += 1900
                            else
                                yr += 2000
                            end
                            vptr += 2
                        end
                    end
                end
            else
                if u0 == ASN1_GEN_TIME then
                    if t_a ~= 15 then
                        u1 = 0
                        mem64[stack + frame.ok] = u1
                    else
                        u0 = mem8[vptr + 14]
                        if u0 ~= 'Z' then
                            u1 = 0
                            mem64[stack + frame.ok] = u1
                        else
                            // CC
                            a0 = vptr
                            invoke asn1_dec2
                            if rv1 == 0 then
                                u1 = 0
                                mem64[stack + frame.ok] = u1
                            else
                                yr = rv0
                                u0 = 100
                                yr *= u0
                                vptr += 2
                                // YY
                                a0 = vptr
                                invoke asn1_dec2
                                if rv1 == 0 then
                                    u1 = 0
                                    mem64[stack + frame.ok] = u1
                                else
                                    yr += rv0
                                    vptr += 2
                                end
                            end
                        end
                    end
                else
                    u1 = 0
                    mem64[stack + frame.ok] = u1
                end
            end

            // Parse MM, DD, HH, MI, SS from vptr[0..10)
            u1 = mem64[stack + frame.ok]
            if u1 ~= 0 then
                a0 = vptr
                invoke asn1_dec2
                if rv1 == 0 then
                    u1 = 0
                    mem64[stack + frame.ok] = u1
                else
                    mo = rv0
                    vptr += 2
                end
            end

            u1 = mem64[stack + frame.ok]
            if u1 ~= 0 then
                a0 = vptr
                invoke asn1_dec2
                if rv1 == 0 then
                    u1 = 0
                    mem64[stack + frame.ok] = u1
                else
                    dy = rv0
                    vptr += 2
                end
            end

            u1 = mem64[stack + frame.ok]
            if u1 ~= 0 then
                a0 = vptr
                invoke asn1_dec2
                if rv1 == 0 then
                    u1 = 0
                    mem64[stack + frame.ok] = u1
                else
                    hr = rv0
                    vptr += 2
                end
            end

            u1 = mem64[stack + frame.ok]
            if u1 ~= 0 then
                a0 = vptr
                invoke asn1_dec2
                if rv1 == 0 then
                    u1 = 0
                    mem64[stack + frame.ok] = u1
                else
                    mem64[stack + frame.mi] = rv0
                    vptr += 2
                end
            end

            u1 = mem64[stack + frame.ok]
            if u1 ~= 0 then
                a0 = vptr
                invoke asn1_dec2
                if rv1 == 0 then
                    u1 = 0
                    mem64[stack + frame.ok] = u1
                else
                    mem64[stack + frame.sc] = rv0
                end
            end

            // Validate calendar & clock ranges
            u1 = mem64[stack + frame.ok]
            if u1 ~= 0 then
                if mo <u 1 then
                    u1 = 0
                end
                if mo >u 12 then
                    u1 = 0
                end
                if dy <u 1 then
                    u1 = 0
                end
                if hr >u 23 then
                    u1 = 0
                end
                t_a = mem64[stack + frame.mi]
                if t_a >u 59 then
                    u1 = 0
                end
                t_a = mem64[stack + frame.sc]
                if t_a >u 59 then
                    u1 = 0
                end

                if u1 ~= 0 then
                    // Compute exact days-in-month (incl. Gregorian leap year)
                    t_a = 31
                    if mo == 4 then
                        t_a = 30
                    end
                    if mo == 6 then
                        t_a = 30
                    end
                    if mo == 9 then
                        t_a = 30
                    end
                    if mo == 11 then
                        t_a = 30
                    end
                    if mo == 2 then
                        // era = (yr * 41944) >> 24, rem400 = yr - era * 400
                        t_b = 41944
                        t_b *= yr
                        t_b >>= 24
                        t_c = 400
                        t_b *= t_c
                        t_c = yr
                        t_c -= t_b
                        // t_c = rem400 in 0..399
                        if t_c == 0 then
                            t_a = 29
                        else
                            t_d = yr
                            t_d &= 3
                            if t_d == 0 then
                                // q100 = (rem400 * 656) >> 16, rem100 = rem400 - q100 * 100
                                t_b = 656
                                t_b *= t_c
                                t_b >>= 16
                                u0 = 100
                                t_b *= u0
                                t_c -= t_b
                                if t_c ~= 0 then
                                    t_a = 29
                                else
                                    t_a = 28
                                end
                            else
                                t_a = 28
                            end
                        end
                    end

                    if dy >u t_a then
                        u1 = 0
                    end
                end
            end

            if u1 == 0 then
                rv0 = 0
            else
                // Howard Hinnant's days_from_civil(yr, mo, dy):
                // y = yr - (mo <= 2 ? 1 : 0)
                t_a = yr
                if mo <=u 2 then
                    t_a -= 1
                end

                // era = (y >= 0 ? y : y - 399) / 400; yoe = y - era * 400
                // Since yr in 0..9999, y < 0 iff y == -1 -> era = -1, yoe = 399
                if t_a <s 0 then
                    t_b = -1
                    t_c = 399
                else
                    t_b = 41944
                    t_b *= t_a
                    t_b >>= 24
                    t_c = 400
                    t_c *= t_b
                    t_d = t_a
                    t_d -= t_c
                    t_c = t_d
                end
                // t_b = era (signed), t_c = yoe (0..399)

                // mp = mo + (mo > 2 ? -3 : 9)
                t_a = mo
                if mo >u 2 then
                    t_a -= 3
                else
                    t_a += 9
                end

                // doy = ((153 * mp + 2) * 13108) >> 16 + dy - 1
                u0 = 153
                t_a *= u0
                t_a += 2
                u0 = 13108
                t_a *= u0
                t_a >>= 16
                t_a += dy
                t_a -= 1
                // t_a = doy (0..365)

                // doe = yoe * 365 + (yoe >> 2) - ((yoe * 656) >> 16) + doy
                t_d = 365
                t_d *= t_c
                u0 = t_c
                u0 >>= 2
                t_d += u0
                u0 = 656
                u0 *= t_c
                u0 >>= 16
                t_d -= u0
                t_d += t_a
                // t_d = doe (0..146096)

                // days = era * 146097 + doe - 719468
                movi @u0, 146097
                t_b *= u0
                t_b += t_d
                movi @u0, 719468
                t_b -= u0
                // t_b = days (signed i64)

                // unix_sec = days * 86400 + hr * 3600 + mi * 60 + sc
                movi @u0, 86400
                t_b *= u0
                u0 = 3600
                hr *= u0
                t_b += hr
                u0 = mem64[stack + frame.mi]
                u1 = 60
                u0 *= u1
                t_b += u0
                u0 = mem64[stack + frame.sc]
                t_b += u0

                mem64[out_p] = t_b
                rv0 = 1
            end
        end
        ret
    end

end
