// tools/defogger/target/rsp/proto.asm — Pure GDB RSP wire protocol (no OS calls)
// Framing ($...#xx), checksum, escaping, RLE decode, ack/no-ack, buffered rx, Ctrl-C, hex codecs.
// Dependencies: tools/defogger/target/rsp/types.asm
// Regions: text

import "defogger/target/rsp/types.asm" as t

if_arch x86
    bits 64
end

if_arch x86_64
    contract hex_val
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract hex_encode
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract hex_decode
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
        stack_max 16
        stack_net 0
    end
    contract hex_decode_avail
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 48
        stack_net 0
    end
    contract hex_fmt_u64
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, flags
        stack_max 32
        stack_net 0
    end
    contract hex_parse_u64
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8, flags
        stack_max 16
        stack_net 0
    end
    contract write_all
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract read_byte
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract frame_packet
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 16
        stack_net 0
    end
    contract send_packet
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract recv_packet_any
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract recv_packet
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract exchange
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract send_interrupt
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
end

region text
if_arch x86_64
    // hex_val(byte=dil) -> eax = 0..15 or -1
    hex_val:
        movzx eax, dil
        cmp eax, '0'
        jb .bad
        cmp eax, '9'
        jbe .digit
        cmp eax, 'a'
        jb .chk_upper
        cmp eax, 'f'
        jbe .lower
        jmp .bad
    .chk_upper:
        cmp eax, 'A'
        jb .bad
        cmp eax, 'F'
        ja .bad
        sub eax, 'A' - 10
        ret
    .lower:
        sub eax, 'a' - 10
        ret
    .digit:
        sub eax, '0'
        ret
    .bad:
        mov eax, -1
        ret

    // hex_encode(dst=rdi, src=rsi, len=rdx) -> rax = 2*len
    hex_encode:
        xor ecx, ecx
    .lp:
        cmp rcx, rdx
        jae .done
        movzx eax, byte [rsi + rcx]
        mov r8d, eax
        shr r8d, 4
        cmp r8d, 10
        jb .hi_dig
        add r8d, 'a' - 10
        jmp .hi_st
    .hi_dig:
        add r8d, '0'
    .hi_st:
        mov byte [rdi + rcx * 2], r8b
        and eax, 0x0F
        cmp eax, 10
        jb .lo_dig
        add eax, 'a' - 10
        jmp .lo_st
    .lo_dig:
        add eax, '0'
    .lo_st:
        mov byte [rdi + rcx * 2 + 1], al
        inc rcx
        jmp .lp
    .done:
        lea rax, [rdx * 2]
        ret

    // hex_decode(dst=rdi, src=rsi, hex_len=rdx) -> rax = decoded_len or RSP_ERR_PROTO
    hex_decode:
        test rdx, 1
        jnz .err
        push rbx
        mov r8, rdi             // dst
        mov r9, rsi             // src
        mov rbx, rdx
        shr rbx, 1              // byte_len
        xor ecx, ecx
    .lp:
        cmp rcx, rbx
        jae .ok
        movzx edi, byte [r9 + rcx * 2]
        call hex_val
        cmp eax, 0
        jl .err_pop
        shl eax, 4
        mov edx, eax
        movzx edi, byte [r9 + rcx * 2 + 1]
        call hex_val
        cmp eax, 0
        jl .err_pop
        or eax, edx
        mov byte [r8 + rcx], al
        inc rcx
        jmp .lp
    .ok:
        mov rax, rbx
        pop rbx
        ret
    .err_pop:
        pop rbx
    .err:
        mov rax, t.RSP_ERR_PROTO
        ret

    // hex_decode_avail(dst=rdi, avail_bits=rsi, src=rdx, hex_len=rcx)
    //   -> rax = decoded_bytes (>=0) or RSP_ERR_PROTO
    //   -> rdx = unavailable_byte_count (0 if all bytes valid hex, >0 if any 'xx')
    // Unknown stays unknown: 'xx' / 'XX' sets dst[i]=0, clears bit i in avail_bits (if non-null), increments rdx.
    hex_decode_avail:
        test rcx, 1
        jnz .bad_early
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi            // dst
        mov r13, rsi            // avail_bits (may be 0)
        mov r14, rdx            // src
        mov r15, rcx
        shr r15, 1              // byte_len
        xor ebx, ebx            // i = 0
        xor r11d, r11d          // unavail_cnt = 0
    .lp:
        cmp rbx, r15
        jae .done
        movzx r8d, byte [r14 + rbx * 2]
        movzx r9d, byte [r14 + rbx * 2 + 1]
        // Check for 'x'/'X' unavailable marker
        cmp r8d, 'x'
        je .unavail
        cmp r8d, 'X'
        je .unavail
        cmp r9d, 'x'
        je .unavail
        cmp r9d, 'X'
        je .unavail
        mov edi, r8d
        call hex_val
        cmp eax, 0
        jl .bad
        shl eax, 4
        mov r10d, eax
        mov edi, r9d
        call hex_val
        test eax, eax
        jl .bad
        or eax, r10d
        mov byte [r12 + rbx], al
        test r13, r13
        jz .next
        // Set bit rbx in avail_bits
        mov rcx, rbx
        shr rcx, 3
        mov eax, ebx
        and eax, 7
        mov edx, 1
        push rcx
        mov ecx, eax
        shl edx, cl
        pop rcx
        or byte [r13 + rcx], dl
        jmp .next
    .unavail:
        mov byte [r12 + rbx], 0
        inc r11
        test r13, r13
        jz .next
        // Clear bit rbx in avail_bits
        mov rcx, rbx
        shr rcx, 3
        mov eax, ebx
        and eax, 7
        mov edx, 1
        push rcx
        mov ecx, eax
        shl edx, cl
        pop rcx
        not edx
        and byte [r13 + rcx], dl
    .next:
        inc rbx
        jmp .lp
    .done:
        mov rax, r15
        mov rdx, r11
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .bad:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
    .bad_early:
        mov rax, t.RSP_ERR_PROTO
        xor edx, edx
        ret

    // hex_fmt_u64(dst=rdi, val=rsi) -> rax = length (1..16, lowercase, no leading zeros)
    hex_fmt_u64:
        sub rsp, 24
        test rsi, rsi
        jnz .nonzero
        mov byte [rdi], '0'
        mov eax, 1
        add rsp, 24
        ret
    .nonzero:
        xor ecx, ecx
        mov rax, rsi
    .rev_lp:
        mov rdx, rax
        and edx, 0x0F
        cmp edx, 10
        jb .dig
        add edx, 'a' - 10
        jmp .st
    .dig:
        add edx, '0'
    .st:
        mov byte [rsp + rcx], dl
        inc rcx
        shr rax, 4
        test rax, rax
        jnz .rev_lp
        // Reverse into dst
        mov rax, rcx
        xor r8d, r8d
    .cp_lp:
        dec rcx
        mov dl, byte [rsp + rcx]
        mov byte [rdi + r8], dl
        inc r8
        test rcx, rcx
        jnz .cp_lp
        add rsp, 24
        ret

    // hex_parse_u64(src=rdi, len=rsi) -> rax = value, rdx = chars_consumed
    hex_parse_u64:
        push rbx
        mov r8, rdi
        xor ebx, ebx            // val = 0
        xor ecx, ecx            // i = 0
    .lp:
        cmp rcx, rsi
        jae .done
        movzx edi, byte [r8 + rcx]
        call hex_val
        cmp eax, 0
        jl .done
        shl rbx, 4
        or rbx, rax
        inc rcx
        jmp .lp
    .done:
        mov rax, rbx
        mov rdx, rcx
        pop rbx
        ret

    // write_all(ctx=rdi, buf=rsi, len=rdx) -> rax = 0 or RSP_ERR_IO
    write_all:
        push rbx
        push r12
        push r13
        push r14
        mov r12, rdi            // ctx
        mov r13, rsi            // buf
        mov r14, rdx            // rem
    .lp:
        test r14, r14
        jz .ok
        mov rax, qword [r12 + t.RspCtx.transport]
        mov rbx, qword [rax + t.RspTransport.write_fn]
        mov rdi, qword [r12 + t.RspCtx.userdata]
        mov rsi, r13
        mov rdx, r14
        call rbx  // advise:contract t.rsp_write_cb
        cmp rax, 0
        jle .err
        add r13, rax
        sub r14, rax
        jmp .lp
    .ok:
        xor eax, eax
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .err:
        mov rax, t.RSP_ERR_IO
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // read_byte(ctx=rdi) -> rax = byte (0..255) or RSP_ERR_EOF / RSP_ERR_IO
    read_byte:
        mov eax, dword [rdi + t.RspCtx.rx_pos]
        mov ecx, dword [rdi + t.RspCtx.rx_len]
        cmp eax, ecx
        jb .from_buf
        // Refill rx_buf via transport.read_fn
        push rbx
        push r12
        mov r12, rdi
        mov rax, qword [r12 + t.RspCtx.transport]
        mov rbx, qword [rax + t.RspTransport.read_fn]
        mov rdi, qword [r12 + t.RspCtx.userdata]
        mov rsi, qword [r12 + t.RspCtx.rx_buf]
        mov edx, dword [r12 + t.RspCtx.rx_cap]
        call rbx  // advise:contract t.rsp_read_cb
        cmp rax, 0
        je .eof
        jl .ioerr
        mov dword [r12 + t.RspCtx.rx_len], eax
        mov dword [r12 + t.RspCtx.rx_pos], 1
        mov rdx, qword [r12 + t.RspCtx.rx_buf]
        movzx eax, byte [rdx]
        pop r12
        pop rbx
        ret
    .eof:
        mov rax, t.RSP_ERR_EOF
        pop r12
        pop rbx
        ret
    .ioerr:
        mov rax, t.RSP_ERR_IO
        pop r12
        pop rbx
        ret
    .from_buf:
        mov rdx, qword [rdi + t.RspCtx.rx_buf]
        movzx ecx, byte [rdx + rax]
        inc eax
        mov dword [rdi + t.RspCtx.rx_pos], eax
        mov eax, ecx
        ret

    // frame_packet(dst=rdi, dst_cap=rsi, payload=rdx, payload_len=rcx, binary_escape=r8)
    //   -> rax = framed_len or RSP_ERR_OVERFLOW
    frame_packet:
        cmp rsi, 4
        jb .ovf
        mov byte [rdi], '$'
        mov r9d, 1              // out_pos = 1
        xor r10d, r10d          // csum = 0
        xor r11d, r11d          // i = 0
        lea rax, [rsi - 3]      // reserve 3 bytes for "#xx"
    .lp:
        cmp r11, rcx
        jae .finish
        movzx esi, byte [rdx + r11]
        test r8, r8
        jz .emit_raw
        // Binary escaping for '$', '#', '}', '*'
        cmp esi, '$'
        je .emit_esc
        cmp esi, '#'
        je .emit_esc
        cmp esi, '}'
        je .emit_esc
        cmp esi, '*'
        je .emit_esc
    .emit_raw:
        cmp r9, rax
        jae .ovf
        mov byte [rdi + r9], sil
        inc r9
        add r10d, esi
        inc r11
        jmp .lp
    .emit_esc:
        lea rdi, [rdi]          // check 2 bytes room
        push rax
        sub rax, 1
        cmp r9, rax
        pop rax
        jae .ovf
        mov byte [rdi + r9], '}'
        inc r9
        add r10d, '}'
        xor esi, 0x20
        mov byte [rdi + r9], sil
        inc r9
        add r10d, esi
        inc r11
        jmp .lp
    .finish:
        mov byte [rdi + r9], '#'
        inc r9
        and r10d, 0xFF
        mov eax, r10d
        shr eax, 4
        cmp eax, 10
        jb .hi_d
        add eax, 'a' - 10
        jmp .hi_w
    .hi_d:
        add eax, '0'
    .hi_w:
        mov byte [rdi + r9], al
        inc r9
        and r10d, 0x0F
        cmp r10d, 10
        jb .lo_d
        add r10d, 'a' - 10
        jmp .lo_w
    .lo_d:
        add r10d, '0'
    .lo_w:
        mov byte [rdi + r9], r10b
        inc r9
        mov rax, r9
        ret
    .ovf:
        mov rax, t.RSP_ERR_OVERFLOW
        ret

    // send_packet(ctx=rdi, payload=rsi, payload_len=rdx, binary_escape=rcx) -> rax = 0 or <0
    send_packet:
        push rbx
        push r12
        push r13
        push r14
        mov r12, rdi            // ctx
        mov r8, rcx             // binary_escape
        mov rcx, rdx            // payload_len
        mov rdx, rsi            // payload
        mov rdi, qword [r12 + t.RspCtx.tx_buf]
        mov esi, dword [r12 + t.RspCtx.tx_cap]
        call frame_packet
        cmp rax, 0
        jl .ret_err
        mov r13, rax            // framed_len
        mov r14d, dword [r12 + t.RspCtx.max_retries]
        inc r14d                // attempts = max_retries + 1
    .send_try:
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.tx_buf]
        mov rdx, r13
        call write_all
        cmp rax, 0
        jl .ret_err
        // In no-ack mode, done immediately
        cmp dword [r12 + t.RspCtx.no_ack], 0
        jne .ok
        // Wait for '+' or '-' (bounded scan for stray bytes)
        mov ebx, 64
    .ack_lp:
        mov rdi, r12
        call read_byte
        cmp rax, 0
        jl .ret_err
        cmp eax, '+'
        je .ok
        cmp eax, '-'
        je .got_nak
        dec ebx
        jnz .ack_lp
        mov rax, t.RSP_ERR_PROTO
        jmp .ret_err
    .got_nak:
        dec r14d
        jnz .send_try
        mov rax, t.RSP_ERR_NAK
        jmp .ret_err
    .ok:
        xor eax, eax
    .ret_err:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // recv_packet(ctx=rdi, out_buf=rsi, out_cap=rdx) -> rax = decoded_len (>=0) or <0
    // Receives the next regular '$...#xx' packet. Any interleaved '%Stop:...' notifications
    // are captured into ctx.notif_buf (setting ctx.pending_stop=1) while continuing to wait.
    recv_packet:
        xor ecx, ecx            // allow_notif = 0
        jmp _recv_pkt_core

    // recv_packet_any(ctx=rdi, out_buf=rsi, out_cap=rdx) -> rax = decoded_len (>=0) or <0
    // Receives either a regular '$...#xx' packet (ctx.last_was_notif=0) or an async '%...#xx'
    // notification (ctx.last_was_notif=1; notifications never send '+'/'-' acks).
    recv_packet_any:
        mov ecx, 1              // allow_notif = 1
    _recv_pkt_core:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32
        // [rsp+0]  = retries left
        // [rsp+8]  = out_len
        // [rsp+16] = csum (u32), has_prev (u8 @+20), prev_byte (u8 @+21), ovf (u8 @+22), bad_rle (u8 @+23)
        // [rsp+25] = is_notif (u8), [rsp+26] = allow_notif (u8)
        mov r12, rdi            // ctx
        mov r13, rsi            // out_buf
        mov r14, rdx            // out_cap
        mov byte [rsp + 26], cl
        mov eax, dword [r12 + t.RspCtx.max_retries]
        inc eax
        mov dword [rsp + 0], eax

    .attempt:
        // Scan for '$' (packet) or '%' (async notification)
    .find_start:
        mov rdi, r12
        call read_byte
        test rax, rax
        jl .fail
        cmp eax, '$'
        je .start_pkt
        cmp eax, '%'
        jne .find_start
        mov byte [rsp + 25], 1
        mov dword [r12 + t.RspCtx.last_was_notif], 1
        jmp .start_body
    .start_pkt:
        mov byte [rsp + 25], 0
        mov dword [r12 + t.RspCtx.last_was_notif], 0
    .start_body:
        mov qword [rsp + 8], 0  // out_len = 0
        mov dword [rsp + 16], 0 // csum = 0
        mov dword [rsp + 20], 0 // has_prev=0, prev_byte=0, ovf=0, bad_rle=0

    .body_lp:
        mov rdi, r12
        call read_byte
        test rax, rax
        jl .fail
        cmp eax, '#'
        je .got_hash
        // Add raw wire byte to checksum
        add dword [rsp + 16], eax

        cmp eax, '}'
        je .esc_byte
        cmp eax, '*'
        je .rle_byte

        // Normal literal byte
        mov rbx, qword [rsp + 8]
        cmp rbx, r14
        jae .mark_ovf
        mov byte [r13 + rbx], al
        inc rbx
        mov qword [rsp + 8], rbx
        jmp .set_prev
    .mark_ovf:
        mov byte [rsp + 22], 1
    .set_prev:
        mov byte [rsp + 20], 1
        mov byte [rsp + 21], al
        jmp .body_lp

    .esc_byte:
        mov rdi, r12
        call read_byte
        test rax, rax
        jl .fail
        add dword [rsp + 16], eax
        xor eax, 0x20
        mov rbx, qword [rsp + 8]
        cmp rbx, r14
        jae .mark_ovf
        mov byte [r13 + rbx], al
        inc rbx
        mov qword [rsp + 8], rbx
        jmp .set_prev

    .rle_byte:
        mov rdi, r12
        call read_byte
        test rax, rax
        jl .fail
        add dword [rsp + 16], eax
        // Validate previous byte exists and count char in 32..126
        cmp byte [rsp + 20], 0
        je .bad_rle
        cmp eax, 32
        jb .bad_rle
        cmp eax, 126
        ja .bad_rle
        sub eax, 29             // repeat count (3..97)
        mov r15d, eax
        movzx edx, byte [rsp + 21]
        mov rbx, qword [rsp + 8]
    .rle_lp:
        test r15d, r15d
        jz .rle_done
        cmp rbx, r14
        jae .rle_ovf
        mov byte [r13 + rbx], dl
        inc rbx
        dec r15d
        jmp .rle_lp
    .rle_ovf:
        mov byte [rsp + 22], 1
    .rle_done:
        mov qword [rsp + 8], rbx
        jmp .body_lp
    .bad_rle:
        mov byte [rsp + 23], 1
        jmp .body_lp

    .got_hash:
        // Read 2 checksum hex bytes
        mov rdi, r12
        call read_byte
        cmp rax, 0
        jl .fail
        mov edi, eax
        call hex_val
        mov r15d, eax           // hi nibble (or -1)

        mov rdi, r12
        call read_byte
        cmp rax, 0
        jl .fail
        mov edi, eax
        call hex_val
        test r15d, r15d
        jl .csum_bad
        cmp eax, 0
        jl .csum_bad
        shl r15d, 4
        or r15d, eax
        mov eax, dword [rsp + 16]
        and eax, 0xFF
        cmp eax, r15d
        jne .csum_bad

        // Checksum valid! Send '+' if in ack mode and NOT a '%' notification
        cmp byte [rsp + 25], 0
        jne .csum_ok_noack
        cmp dword [r12 + t.RspCtx.no_ack], 0
        jne .csum_ok_noack
        mov byte [rsp + 24], '+'
        mov rdi, r12
        lea rsi, [rsp + 24]
        mov edx, 1
        call write_all
        test rax, rax
        jl .fail
    .csum_ok_noack:
        cmp byte [rsp + 22], 0
        jne .ret_ovf
        cmp byte [rsp + 23], 0
        jne .ret_proto
        mov rax, qword [rsp + 8]
        // If this is a '%' notification and caller called recv_packet (allow_notif==0),
        // capture "%Stop:..." into ctx.notif_buf and keep waiting for a '$' reply.
        cmp byte [rsp + 25], 0
        je .ret_ok
        cmp byte [rsp + 26], 0
        jne .ret_ok
        cmp rax, 6
        jb .attempt
        cmp byte [r13 + 0], 'S'
        jne .attempt
        cmp byte [r13 + 1], 't'
        jne .attempt
        cmp byte [r13 + 2], 'o'
        jne .attempt
        cmp byte [r13 + 3], 'p'
        jne .attempt
        cmp byte [r13 + 4], ':'
        jne .attempt
        sub rax, 5
        cmp rax, 127
        jbe .cap_clamped
        mov eax, 127
    .cap_clamped:
        mov dword [r12 + t.RspCtx.pending_stop], 1
        mov dword [r12 + t.RspCtx.pending_stop_len], eax
        xor ecx, ecx
    .cap_cp:
        cmp rcx, rax
        jae .attempt
        mov dl, byte [r13 + 5 + rcx]
        mov byte [r12 + t.RspCtx.notif_buf + rcx], dl
        inc rcx
        jmp .cap_cp
    .ret_ok:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    .csum_bad:
        cmp byte [rsp + 25], 0
        jne .ret_csum
        cmp dword [r12 + t.RspCtx.no_ack], 0
        jne .ret_csum
        mov byte [rsp + 24], '-'
        mov rdi, r12
        lea rsi, [rsp + 24]
        mov edx, 1
        call write_all
        test rax, rax
        jl .fail
        dec dword [rsp + 0]
        jnz .attempt
    .ret_csum:
        mov rax, t.RSP_ERR_CHECKSUM
        jmp .fail
    .ret_ovf:
        mov rax, t.RSP_ERR_OVERFLOW
        jmp .fail
    .ret_proto:
        mov rax, t.RSP_ERR_PROTO
    .fail:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // exchange(ctx=rdi, req=rsi, req_len=rdx, binary_escape=rcx, resp_buf=r8, resp_cap=r9)
    //   -> rax = resp_len (>=0) or <0
    exchange:
        push rbx
        push r12
        push r13
        mov r12, rdi            // ctx
        mov r13, r8             // resp_buf
        mov rbx, r9             // resp_cap
        call send_packet
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, r13
        mov rdx, rbx
        call recv_packet
    .done:
        pop r13
        pop r12
        pop rbx
        ret

    // send_interrupt(ctx=rdi) -> rax = 0 or RSP_ERR_IO (sends raw 0x03 Ctrl-C)
    send_interrupt:
        sub rsp, 16
        mov byte [rsp], 0x03
        lea rsi, [rsp]
        mov edx, 1
        call write_all
        add rsp, 16
        ret
end
end
