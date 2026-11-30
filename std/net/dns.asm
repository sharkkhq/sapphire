// std/net/dns.asm — Layer 1: Freestanding Dual-Arch RFC 1035 DNS A-Record Codec
// Dependencies: none (zero OS/syscall references, 100% freestanding)
// Regions: text
//
// Supported on BOTH x86_64 and aarch64!
// Encodes standard recursion-desired (RD=1) IN/A queries and decodes A-record
// answers including RFC 1035 §4.1.4 name compression pointers (0xC0xx).

if_arch x86
    bits 64
end

DNS_HDR_SIZE = 12
DNS_TYPE_A   = 1
DNS_CLASS_IN = 1

if_arch x86_64
    // dns_build_query_a(rdi=out, rsi=cap, rdx=txid_u16, rcx=host_cstr) -> rax=packet_len or -1
    contract dns_build_query_a
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    // dns_parse_response_a(rdi=pkt, rsi=pkt_len, rdx=expected_txid_u16) -> rax=net-order IPv4 u32 or -1
    contract dns_parse_response_a
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
elseif_arch aarch64
    contract dns_build_query_a
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x0..x12, flags
        stack_max 0
        stack_net 0
    end
    contract dns_parse_response_a
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0..x12, flags
        stack_max 0
        stack_net 0
    end
else
    assert 0
end

region text
if_arch x86_64
    align 16
    dns_build_query_a:
        cmp rsi, 20
        jb .bad
        // Header (12 bytes): TXID(BE), flags=0x0100(RD), QDCOUNT=1, AN/NS/AR=0
        mov eax, edx
        shr eax, 8
        mov [rdi + 0], al
        mov [rdi + 1], dl
        mov byte [rdi + 2], 0x01    // RD=1
        mov byte [rdi + 3], 0x00
        mov byte [rdi + 4], 0x00
        mov byte [rdi + 5], 0x01    // QDCOUNT=1
        mov dword [rdi + 6], 0
        mov word [rdi + 10], 0

        mov r8d, 12                 // out_pos
        xor r9d, r9d                // in_pos
    .label:
        movzx eax, byte [rcx + r9]
        test eax, eax
        jz .end_qname
        // Reserve label length byte at out[r8]
        mov r10, r8
        add r8, 1
        xor r11d, r11d              // label_len
    .char:
        movzx eax, byte [rcx + r9]
        test eax, eax
        jz .label_done
        cmp eax, '.'
        je .label_dot
        cmp r11d, 63
        jae .bad
        lea rax, [r8 + 6]
        cmp rax, rsi
        ja .bad
        mov al, [rcx + r9]
        mov [rdi + r8], al
        add r8, 1
        add r9, 1
        add r11d, 1
        jmp .char
    .label_dot:
        add r9, 1
    .label_done:
        test r11d, r11d
        jz .bad
        mov [rdi + r10], r11b
        jmp .label
    .end_qname:
        lea rax, [r8 + 5]
        cmp rax, rsi
        ja .bad
        mov byte [rdi + r8], 0      // root label
        mov byte [rdi + r8 + 1], 0
        mov byte [rdi + r8 + 2], DNS_TYPE_A
        mov byte [rdi + r8 + 3], 0
        mov byte [rdi + r8 + 4], DNS_CLASS_IN
        lea rax, [r8 + 5]
        ret
    .bad:
        mov rax, -1
        ret

    align 16
    dns_parse_response_a:
        cmp rsi, 12
        jb .bad
        // Verify TXID (BE)
        movzx eax, byte [rdi + 0]
        shl eax, 8
        movzx ecx, byte [rdi + 1]
        or eax, ecx
        cmp eax, edx
        jne .bad
        // QR=1 (bit 7 of byte 2), RCODE=0 (low 4 bits of byte 3)
        test byte [rdi + 2], 0x80
        jz .bad
        test byte [rdi + 3], 0x0f
        jnz .bad
        // qdcount = BE16([4..5]), ancount = BE16([6..7])
        movzx r8d, byte [rdi + 4]
        shl r8d, 8
        movzx ecx, byte [rdi + 5]
        or r8d, ecx
        movzx r9d, byte [rdi + 6]
        shl r9d, 8
        movzx ecx, byte [rdi + 7]
        or r9d, ecx
        test r9d, r9d
        jz .bad

        mov r10d, 12                // pos
        // Skip qdcount questions
    .sk_q:
        test r8d, r8d
        jz .scan_ans
    .sk_qn:
        cmp r10, rsi
        jae .bad
        movzx eax, byte [rdi + r10]
        test eax, eax
        jz .sk_qend
        mov ecx, eax
        and ecx, 0xc0
        cmp ecx, 0xc0
        je .sk_qptr
        add r10, 1
        add r10, rax
        jmp .sk_qn
    .sk_qptr:
        add r10, 2
        jmp .sk_qt
    .sk_qend:
        add r10, 1
    .sk_qt:
        add r10, 4                  // QTYPE + QCLASS
        cmp r10, rsi
        ja .bad
        sub r8d, 1
        jmp .sk_q

    .scan_ans:
        test r9d, r9d
        jz .bad
        // Skip answer NAME (supports compression pointer 0xC0xx)
    .sk_an:
        cmp r10, rsi
        jae .bad
        movzx eax, byte [rdi + r10]
        test eax, eax
        jz .sk_aend
        mov ecx, eax
        and ecx, 0xc0
        cmp ecx, 0xc0
        je .sk_aptr
        add r10, 1
        add r10, rax
        jmp .sk_an
    .sk_aptr:
        add r10, 2
        jmp .chk_rr
    .sk_aend:
        add r10, 1
    .chk_rr:
        lea rax, [r10 + 10]
        cmp rax, rsi
        ja .bad
        // TYPE(BE16) at +0, CLASS(BE16) at +2, TTL at +4, RDLENGTH(BE16) at +8
        movzx eax, byte [rdi + r10 + 0]
        shl eax, 8
        movzx ecx, byte [rdi + r10 + 1]
        or eax, ecx
        movzx edx, byte [rdi + r10 + 8]
        shl edx, 8
        movzx ecx, byte [rdi + r10 + 9]
        or edx, ecx
        add r10, 10
        lea r11, [r10 + rdx]
        cmp r11, rsi
        ja .bad
        cmp eax, DNS_TYPE_A
        jne .next_rr
        cmp edx, 4
        jne .next_rr
        // Found A record! Load 4 bytes in network byte order (little-endian u32 matches sockaddr_in.sin_addr!)
        mov eax, [rdi + r10]
        ret
    .next_rr:
        mov r10, r11
        sub r9d, 1
        jmp .scan_ans
    .bad:
        mov rax, -1
        ret

elseif_arch aarch64
    align 4
    dns_build_query_a:
        cmp x1, 20
        b.lo .bad
        lsr w4, w2, 8
        strb w4, [x0, 0]
        strb w2, [x0, 1]
        mov w4, 1
        strb w4, [x0, 2]
        strb wzr, [x0, 3]
        strb wzr, [x0, 4]
        strb w4, [x0, 5]
        str wzr, [x0, 6]
        strh wzr, [x0, 10]

        mov x5, 12                  // out_pos
        mov x6, 0                   // in_pos
    .lbl:
        ldrb w4, [x3, x6]
        cbz w4, .eq
        mov x7, x5
        add x5, x5, 1
        mov w8, 0
    .ch:
        ldrb w4, [x3, x6]
        cbz w4, .ld
        cmp w4, '.'
        b.eq .dot
        cmp w8, 63
        b.hs .bad
        add x9, x5, 6
        cmp x9, x1
        b.hi .bad
        strb w4, [x0, x5]
        add x5, x5, 1
        add x6, x6, 1
        add w8, w8, 1
        b .ch
    .dot:
        add x6, x6, 1
    .ld:
        cbz w8, .bad
        strb w8, [x0, x7]
        b .lbl
    .eq:
        add x9, x5, 5
        cmp x9, x1
        b.hi .bad
        strb wzr, [x0, x5]
        add x10, x0, x5
        strb wzr, [x10, 1]
        mov w4, DNS_TYPE_A
        strb w4, [x10, 2]
        strb wzr, [x10, 3]
        mov w4, DNS_CLASS_IN
        strb w4, [x10, 4]
        mov x0, x9
        ret
    .bad:
        mov x0, -1
        ret

    align 4
    dns_parse_response_a:
        cmp x1, 12
        b.lo .bad
        ldrb w4, [x0, 0]
        ldrb w5, [x0, 1]
        orr w4, w5, w4, lsl 8
        cmp w4, w2
        b.ne .bad
        ldrb w4, [x0, 2]
        tst w4, 0x80
        b.eq .bad
        ldrb w4, [x0, 3]
        tst w4, 0x0f
        b.ne .bad

        ldrb w4, [x0, 4]
        ldrb w5, [x0, 5]
        orr w6, w5, w4, lsl 8       // qdcount
        ldrb w4, [x0, 6]
        ldrb w5, [x0, 7]
        orr w7, w5, w4, lsl 8       // ancount
        cbz w7, .bad

        mov x8, 12                  // pos
    .skq:
        cbz w6, .ans
    .skqn:
        cmp x8, x1
        b.hs .bad
        ldrb w4, [x0, x8]
        cbz w4, .skqe
        and w5, w4, 0xc0
        cmp w5, 0xc0
        b.eq .skqp
        add x8, x8, 1
        add x8, x8, x4
        b .skqn
    .skqp:
        add x8, x8, 2
        b .skqt
    .skqe:
        add x8, x8, 1
    .skqt:
        add x8, x8, 4
        cmp x8, x1
        b.hi .bad
        sub w6, w6, 1
        b .skq

    .ans:
        cbz w7, .bad
    .skan:
        cmp x8, x1
        b.hs .bad
        ldrb w4, [x0, x8]
        cbz w4, .skae
        and w5, w4, 0xc0
        cmp w5, 0xc0
        b.eq .skap
        add x8, x8, 1
        add x8, x8, x4
        b .skan
    .skap:
        add x8, x8, 2
        b .crr
    .skae:
        add x8, x8, 1
    .crr:
        add x9, x8, 10
        cmp x9, x1
        b.hi .bad
        add x10, x0, x8
        ldrb w4, [x10, 0]
        ldrb w5, [x10, 1]
        orr w4, w5, w4, lsl 8       // type
        ldrb w5, [x10, 8]
        ldrb w11, [x10, 9]
        orr w5, w11, w5, lsl 8      // rdlen
        mov x8, x9
        add x12, x8, x5
        cmp x12, x1
        b.hi .bad
        cmp w4, DNS_TYPE_A
        b.ne .nrr
        cmp w5, 4
        b.ne .nrr
        ldr w0, [x0, x8]
        ret
    .nrr:
        mov x8, x12
        sub w7, w7, 1
        b .ans
    .bad:
        mov x0, -1
        ret
else
    assert 0
end
end
