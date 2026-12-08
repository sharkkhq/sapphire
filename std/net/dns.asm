// std/net/dns.asm — Layer 1: Freestanding Dual-Arch RFC 1035 DNS A-Record Codec
// Dependencies: none (zero OS/syscall references, 100% freestanding)
// Regions: text
//
// Supported on BOTH x86_64 and aarch64 (and darwin_a64)!
// Encodes standard recursion-desired (RD=1) IN/A queries and decodes A-record
// answers including RFC 1035 §4.1.4 name compression pointers (0xC0xx).

if_arch x86
    bits 64
end

DNS_HDR_SIZE = 12
DNS_TYPE_A   = 1
DNS_CLASS_IN = 1

// build_query_a(arg0=out, arg1=cap, arg2=txid_u16, arg3=host_cstr) -> ret0=packet_len or -1
contract build_query_a
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// parse_response_a(arg0=pkt, arg1=pkt_len, arg2=expected_txid_u16) -> ret0=net-order IPv4 u32 or -1
contract parse_response_a
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

region text, align=16

align 16
build_query_a:
    do
        let retv @ abi.ret0
        let out @ abi.arg0, cap @ abi.arg1, txid @ abi.arg2, host @ abi.arg3
        let out_pos @ abi.arg2, in_pos @ abi.arg4, lbl_pos @ abi.arg5
        let lbl_len @ abi.t0, cur @ abi.t1

        if cap <u 20 then
            retv = -1
            ret
        end

        // Header (12 bytes): TXID(BE), flags=0x0100(RD), QDCOUNT=1, AN/NS/AR=0
        cur = txid
        cur >>= 8
        mem8[out + 0] = cur
        mem8[out + 1] = txid
        cur = 1
        mem8[out + 2] = cur          // RD=1
        cur = 0
        mem8[out + 3] = cur
        mem8[out + 4] = cur
        lbl_len = 1
        mem8[out + 5] = lbl_len      // QDCOUNT=1
        mem32[out + 6] = cur
        mem16[out + 10] = cur

        out_pos = 12
        in_pos = 0

        while cur == cur do
            cur = mem8[host + in_pos]
            if cur == 0 then
                break
            end
            // Reserve label length byte at out[out_pos]
            lbl_pos = out_pos
            out_pos += 1
            lbl_len = 0
            while cur == cur do
                cur = mem8[host + in_pos]
                if cur == 0 then
                    break
                end
                if cur == '.' then
                    in_pos += 1
                    break
                end
                if lbl_len >=u 63 then
                    retv = -1
                    ret
                end
                cur = out_pos
                cur += 6
                if cur >u cap then
                    retv = -1
                    ret
                end
                cur = mem8[host + in_pos]
                mem8[out + out_pos] = cur
                out_pos += 1
                in_pos += 1
                lbl_len += 1
            end
            if lbl_len == 0 then
                retv = -1
                ret
            end
            mem8[out + lbl_pos] = lbl_len
        end

        cur = out_pos
        cur += 5
        if cur >u cap then
            retv = -1
            ret
        end
        lbl_len = 0
        mem8[out + out_pos] = lbl_len           // root label
        lbl_pos = out
        lbl_pos += out_pos
        mem8[lbl_pos + 1] = lbl_len
        cur = DNS_TYPE_A
        mem8[lbl_pos + 2] = cur
        mem8[lbl_pos + 3] = lbl_len
        cur = DNS_CLASS_IN
        mem8[lbl_pos + 4] = cur
        out_pos += 5
        retv = out_pos
        ret
    end

align 16
parse_response_a:
    do
        let retv @ abi.ret0
        let pkt @ abi.arg0, pkt_len @ abi.arg1, txid @ abi.arg2
        let pos @ abi.arg2, qdcount @ abi.arg3, ancount @ abi.arg4
        let tmp0 @ abi.arg5, tmp1 @ abi.t0, tmp2 @ abi.t1

        if pkt_len <u 12 then
            retv = -1
            ret
        end

        // Verify TXID (BE)
        tmp0 = mem8[pkt + 0]
        tmp0 <<= 8
        tmp1 = mem8[pkt + 1]
        tmp0 |= tmp1
        tmp2 = txid
        tmp2 &= 0xffff
        if tmp0 ~= tmp2 then
            retv = -1
            ret
        end

        // QR=1 (bit 7 of byte 2), RCODE=0 (low 4 bits of byte 3)
        tmp0 = mem8[pkt + 2]
        tmp0 &= 0x80
        if tmp0 == 0 then
            retv = -1
            ret
        end
        tmp0 = mem8[pkt + 3]
        tmp0 &= 0x0f
        if tmp0 ~= 0 then
            retv = -1
            ret
        end

        // qdcount = BE16([4..5]), ancount = BE16([6..7])
        qdcount = mem8[pkt + 4]
        qdcount <<= 8
        tmp0 = mem8[pkt + 5]
        qdcount |= tmp0
        ancount = mem8[pkt + 6]
        ancount <<= 8
        tmp0 = mem8[pkt + 7]
        ancount |= tmp0
        if ancount == 0 then
            retv = -1
            ret
        end

        pos = 12

        // Skip qdcount questions
        while qdcount ~= 0 do
            while pos == pos do
                if pos >=u pkt_len then
                    retv = -1
                    ret
                end
                tmp0 = mem8[pkt + pos]
                if tmp0 == 0 then
                    pos += 1
                    break
                end
                tmp1 = tmp0
                tmp1 &= 0xc0
                if tmp1 == 0xc0 then
                    pos += 2
                    break
                end
                pos += 1
                pos += tmp0
            end
            pos += 4                            // QTYPE + QCLASS
            if pos >u pkt_len then
                retv = -1
                ret
            end
            qdcount -= 1
        end

        // Scan ancount answer records
        while ancount ~= 0 do
            // Skip answer NAME (supports compression pointer 0xC0xx)
            while pos == pos do
                if pos >=u pkt_len then
                    retv = -1
                    ret
                end
                tmp0 = mem8[pkt + pos]
                if tmp0 == 0 then
                    pos += 1
                    break
                end
                tmp1 = tmp0
                tmp1 &= 0xc0
                if tmp1 == 0xc0 then
                    pos += 2
                    break
                end
                pos += 1
                pos += tmp0
            end

            // TYPE(BE16) at +0, CLASS(BE16) at +2, TTL at +4, RDLENGTH(BE16) at +8
            tmp0 = pos
            tmp0 += 10
            if tmp0 >u pkt_len then
                retv = -1
                ret
            end

            // Reuse qdcount (now 0) as base pointer pkt + pos
            qdcount = pkt
            qdcount += pos
            tmp0 = mem8[qdcount + 0]
            tmp0 <<= 8
            tmp1 = mem8[qdcount + 1]
            tmp0 |= tmp1                        // rr_type

            tmp1 = mem8[qdcount + 8]
            tmp1 <<= 8
            tmp2 = mem8[qdcount + 9]
            tmp1 |= tmp2                        // rdlen

            pos += 10
            tmp2 = pos
            tmp2 += tmp1                        // next_pos
            if tmp2 >u pkt_len then
                retv = -1
                ret
            end
            if tmp0 == DNS_TYPE_A then
                if tmp1 == 4 then
                    // Found A record! Load 4 bytes in network byte order (u32 matches sockaddr_in.sin_addr)
                    tmp0 = mem32[pkt + pos]
                    retv = tmp0
                    ret
                end
            end
            pos = tmp2
            ancount -= 1
        end

        retv = -1
        ret
    end

end
