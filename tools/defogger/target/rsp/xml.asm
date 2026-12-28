// tools/defogger/target/rsp/xml.asm — Pure bounded GDB target.xml parser & qXfer:features:read (no OS calls)
// Supports <architecture>, <feature>, <reg>, <xi:include> with depth & total byte limits; rejects <!ENTITY/<!DOCTYPE.
// Dependencies: tools/defogger/target/rsp/types.asm, tools/defogger/target/rsp/proto.asm, std/mem.hydro
// Regions: text, rodata

import "std/mem.hydro" as mem
import "defogger/target/rsp/types.asm" as t
import "defogger/target/rsp/proto.asm" as proto

if_arch x86
    bits 64
end

if_arch x86_64
    contract _span_eq
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, flags
        stack_max 0
        stack_net 0
    end
    contract _span_contains
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rsi, r8..r10, flags
        stack_max 0
        stack_net 0
    end
    contract _intern_str
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract _parse_uint
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _find_attr
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx, rcx
        clobbers  rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract regtab_init
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract regtab_find_by_name
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, r10, r11, flags
        stack_max 32
        stack_net 0
    end
    contract regtab_find_by_num
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract xfer_read_feature
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract parse_doc
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 896
        stack_net 0
    end
    contract fetch_target_xml
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 960
        stack_net 0
    end
    contract memmap_init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract memmap_find_region
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract xfer_read_memmap
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract parse_memmap_xml
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract fetch_memory_map
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
end

region rodata
    s_xfer_pfx:     byte "qXfer:features:read:"
    S_XFER_PFX_LEN  = 20
    s_xfer_mm_pfx:  byte "qXfer:memory-map:read::"
    S_XFER_MM_LEN   = 23
    s_target_xml:   byte "target.xml"
    S_TARGET_XML_LEN = 10
    s_tag_arch:     byte "architecture"
    s_tag_feat:     byte "feature"
    s_tag_reg:      byte "reg"
    s_tag_xi:       byte "xi:include"
    s_tag_memory:   byte "memory"
    s_attr_name:    byte "name"
    s_attr_bits:    byte "bitsize"
    s_attr_regnum:  byte "regnum"
    s_attr_type:    byte "type"
    s_attr_group:   byte "group"
    s_attr_href:    byte "href"
    s_attr_start:   byte "start"
    s_attr_length:  byte "length"
    s_mm_ram:       byte "ram"
    s_mm_rom:       byte "rom"
    s_mm_flash:     byte "flash"
    s_arch_x64:     byte "x86-64"
    s_arch_a64:     byte "aarch64"
    s_arch_i386:    byte "i386"
    s_kw_entity:    byte "ENTITY"
    s_kw_doctype:   byte "DOCTYPE"
end

region text
if_arch x86_64
    // regtab_init(tab=rdi, regs_buf=rsi, regs_cap=rdx, str_buf=rcx, str_cap=r8)
    regtab_init:
        mov qword [rdi + t.RspRegTable.regs_ptr], rsi
        mov dword [rdi + t.RspRegTable.regs_cap], edx
        mov dword [rdi + t.RspRegTable.regs_count], 0
        mov qword [rdi + t.RspRegTable.str_ptr], rcx
        mov dword [rdi + t.RspRegTable.str_cap], r8d
        mov dword [rdi + t.RspRegTable.str_used], 0
        mov dword [rdi + t.RspRegTable.arch_id], t.RSP_ARCH_UNKNOWN
        mov dword [rdi + t.RspRegTable.arch_name_off], 0
        mov dword [rdi + t.RspRegTable.arch_name_len], 0
        mov dword [rdi + t.RspRegTable.next_regnum], 0
        mov dword [rdi + t.RspRegTable.next_g_offset], 0
        mov dword [rdi + t.RspRegTable.xml_bytes_used], 0
        mov dword [rdi + t.RspRegTable.xml_depth], 0
        mov dword [rdi + t.RspRegTable._pad0], 0
        ret

    // Internal helper: span_eq_local(a=rdi, a_len=rsi, b=rdx, b_len=rcx) -> eax=1 if equal else 0
    _span_eq:
        cmp rsi, rcx
        jne .neq
        xor eax, eax
    .lp:
        cmp rax, rsi
        jae .eq
        mov r8b, byte [rdi + rax]
        cmp r8b, byte [rdx + rax]
        jne .neq
        inc rax
        jmp .lp
    .eq:
        mov eax, 1
        ret
    .neq:
        xor eax, eax
        ret

    // Internal helper: span_contains(hay=rdi, hay_len=rsi, ndl=rdx, ndl_len=rcx) -> eax=1 if found
    _span_contains:
        cmp rcx, rsi
        ja .no
        sub rsi, rcx            // max start index
        xor r8d, r8d
    .outer:
        cmp r8, rsi
        ja .no
        xor r9d, r9d
    .inner:
        cmp r9, rcx
        jae .yes
        lea r10, [r8 + r9]
        mov al, byte [rdi + r10]
        cmp al, byte [rdx + r9]
        jne .next_outer
        inc r9
        jmp .inner
    .next_outer:
        inc r8
        jmp .outer
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // Internal helper: intern_str(tab=rdi, src=rsi, len=rdx) -> eax = offset or -1 if str pool full
    _intern_str:
        mov eax, dword [rdi + t.RspRegTable.str_used]
        mov ecx, dword [rdi + t.RspRegTable.str_cap]
        lea r8d, [eax + edx]
        cmp r8d, ecx
        ja .full
        mov r9, qword [rdi + t.RspRegTable.str_ptr]
        xor r10d, r10d
    .cp:
        cmp r10, rdx
        jae .done
        mov cl, byte [rsi + r10]
        lea r11, [rax + r10]
        mov byte [r9 + r11], cl
        inc r10
        jmp .cp
    .done:
        mov dword [rdi + t.RspRegTable.str_used], r8d
        ret
    .full:
        mov eax, -1
        ret

    // Internal helper: parse_uint_dec_or_hex(ptr=rdi, len=rsi) -> rax = val, edx = 1 if ok else 0
    _parse_uint:
        test rsi, rsi
        jz .bad
        // Check "0x" or "0X"
        cmp rsi, 2
        jb .dec
        cmp byte [rdi], '0'
        jne .dec
        mov al, byte [rdi + 1]
        cmp al, 'x'
        je .hex
        cmp al, 'X'
        je .hex
    .dec:
        xor eax, eax
        xor ecx, ecx
    .dec_lp:
        cmp rcx, rsi
        jae .ok
        movzx r8d, byte [rdi + rcx]
        sub r8d, '0'
        cmp r8d, 9
        ja .bad
        imul rax, rax, 10
        add rax, r8
        inc rcx
        jmp .dec_lp
    .hex:
        add rdi, 2
        sub rsi, 2
        test rsi, rsi
        jz .bad
        xor eax, eax
        xor ecx, ecx
    .hex_lp:
        cmp rcx, rsi
        jae .ok
        movzx r8d, byte [rdi + rcx]
        cmp r8d, '0'
        jb .bad
        cmp r8d, '9'
        jbe .hd
        cmp r8d, 'a'
        jb .hu
        cmp r8d, 'f'
        jbe .hl
        jmp .bad
    .hu:
        cmp r8d, 'A'
        jb .bad
        cmp r8d, 'F'
        ja .bad
        sub r8d, 'A' - 10
        jmp .hadd
    .hl:
        sub r8d, 'a' - 10
        jmp .hadd
    .hd:
        sub r8d, '0'
    .hadd:
        shl rax, 4
        or rax, r8
        inc rcx
        jmp .hex_lp
    .ok:
        mov edx, 1
        ret
    .bad:
        xor eax, eax
        xor edx, edx
        ret

    // regtab_find_by_name(tab=rdi, name_ptr=rsi, name_len=rdx) -> rax = ptr to RspRegDesc or 0
    regtab_find_by_name:
        push rbx
        push r12
        mov r8, qword [rdi + t.RspRegTable.regs_ptr]
        mov r9d, dword [rdi + t.RspRegTable.regs_count]
        mov r10, qword [rdi + t.RspRegTable.str_ptr]
        xor ebx, ebx
    .lp:
        cmp ebx, r9d
        jae .not_found
        imul r11, rbx, t.RspRegDesc.SIZE
        lea r12, [r8 + r11]
        movzx ecx, word [r12 + t.RspRegDesc.name_len]
        cmp rcx, rdx
        jne .next
        mov eax, dword [r12 + t.RspRegDesc.name_off]
        lea r11, [r10 + rax]
        // Compare rcx bytes: r11 vs rsi
        xor eax, eax
    .cmp_lp:
        cmp rax, rcx
        jae .found
        mov cl, byte [r11 + rax]
        cmp cl, byte [rsi + rax]
        jne .next
        inc rax
        movzx ecx, word [r12 + t.RspRegDesc.name_len]
        jmp .cmp_lp
    .found:
        mov rax, r12
        pop r12
        pop rbx
        ret
    .next:
        inc ebx
        jmp .lp
    .not_found:
        xor eax, eax
        pop r12
        pop rbx
        ret

    // regtab_find_by_num(tab=rdi, regnum=rsi) -> rax = ptr to RspRegDesc or 0
    regtab_find_by_num:
        mov r8, qword [rdi + t.RspRegTable.regs_ptr]
        mov r9d, dword [rdi + t.RspRegTable.regs_count]
        xor ecx, ecx
    .lp:
        cmp ecx, r9d
        jae .not_found
        imul rax, rcx, t.RspRegDesc.SIZE
        lea rax, [r8 + rax]
        cmp dword [rax + t.RspRegDesc.regnum], esi
        je .done
        inc ecx
        jmp .lp
    .not_found:
        xor eax, eax
    .done:
        ret

    // xfer_read_feature(ctx=rdi, annex_ptr=rsi, annex_len=rdx, out_buf=rcx, out_cap=r8)
    //   -> rax = total_bytes (>=0) or <0
    xfer_read_feature:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 192            // [rsp+0..159] = req_buf (160 bytes), [rsp+160]=out_buf, [rsp+168]=out_cap, [rsp+176]=offset
        mov r12, rdi            // ctx
        mov r13, rsi            // annex_ptr
        mov r14, rdx            // annex_len
        mov qword [rsp + 160], rcx
        mov qword [rsp + 168], r8
        mov qword [rsp + 176], 0 // offset = 0

        cmp r14, 96
        ja .err_inval

    .chunk_lp:
        // Build "qXfer:features:read:<annex>:<hex_off>,<hex_len>"
        lea rdi, [rsp]
        lea rsi, [s_xfer_pfx]
        mov edx, S_XFER_PFX_LEN
        call mem.copy
        mov r15d, S_XFER_PFX_LEN

        lea rdi, [rsp + r15]
        mov rsi, r13
        mov rdx, r14
        call mem.copy
        add r15, r14

        mov byte [rsp + r15], ':'
        inc r15

        lea rdi, [rsp + r15]
        mov rsi, qword [rsp + 176]
        call proto.hex_fmt_u64
        add r15, rax

        mov byte [rsp + r15], ','
        inc r15

        // Chunk size = min(packet_size - 64, pkt_cap - 16, 2048)
        mov eax, dword [r12 + t.RspCtx.packet_size]
        cmp eax, 128
        jae .ps_ok
        mov eax, 128
    .ps_ok:
        sub eax, 64
        mov ecx, dword [r12 + t.RspCtx.pkt_cap]
        sub ecx, 16
        cmp eax, ecx
        jbe .ps_ok2
        mov eax, ecx
    .ps_ok2:
        cmp eax, 2048
        jbe .ps_ok3
        mov eax, 2048
    .ps_ok3:
        lea rdi, [rsp + r15]
        mov rsi, rax
        call proto.hex_fmt_u64
        add r15, rax

        // Exchange
        mov rdi, r12
        lea rsi, [rsp]
        mov rdx, r15
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .fail
        je .err_unsup

        mov rbx, qword [r12 + t.RspCtx.pkt_buf]
        movzx ecx, byte [rbx]
        cmp ecx, 'E'
        je .err_peer
        cmp ecx, 'm'
        je .is_more
        cmp ecx, 'l'
        je .is_last
        jmp .err_proto

    .is_more:
        cmp rax, 1
        jbe .err_proto          // 'm' with 0 payload bytes would loop forever
        mov r15d, 1             // more = 1
        jmp .copy_data
    .is_last:
        xor r15d, r15d          // more = 0

    .copy_data:
        dec rax                 // payload_len = resp_len - 1
        mov rdx, qword [rsp + 176]
        lea rcx, [rdx + rax]
        cmp rcx, qword [rsp + 168]
        ja .err_limit
        // Copy rbx+1 -> out_buf+offset, len=rax
        push rax
        mov rdi, qword [rsp + 168] // wait: pushed 8 bytes, so +160 is +168!
        lea rdi, [rdi + rdx]
        lea rsi, [rbx + 1]
        mov rdx, rax
        call mem.copy
        pop rax
        add qword [rsp + 176], rax
        test r15d, r15d
        jnz .chunk_lp
        mov rax, qword [rsp + 176]
        jmp .done

    .err_inval:
        mov rax, t.RSP_ERR_INVAL
        jmp .fail
    .err_unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        jmp .fail
    .err_peer:
        mov rax, t.RSP_ERR_PEER
        jmp .fail
    .err_proto:
        mov rax, t.RSP_ERR_PROTO
        jmp .fail
    .err_limit:
        mov rax, t.RSP_ERR_XML_LIMIT
    .fail:
    .done:
        add rsp, 192
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // Internal helper: find_attr(tag_ptr=rdi, tag_len=rsi, key_ptr=rdx, key_len=rcx)
    //   -> rax = val_ptr (0 if not found), rdx = val_len
    // Scans attributes inside a tag body (after tag name, before '>' or '/>').
    _find_attr:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi            // ptr
        mov r13, rsi            // len
        mov r14, rdx            // key_ptr
        mov r15, rcx            // key_len
        xor ebx, ebx            // i = 0
    .lp:
        // Skip whitespace
    .ws:
        cmp rbx, r13
        jae .not_found
        movzx eax, byte [r12 + rbx]
        cmp eax, ' '
        je .ws_inc
        cmp eax, 9
        je .ws_inc
        cmp eax, 10
        je .ws_inc
        cmp eax, 13
        je .ws_inc
        jmp .got_key
    .ws_inc:
        inc rbx
        jmp .ws
    .got_key:
        cmp eax, '/'
        je .not_found
        cmp eax, '>'
        je .not_found
        mov r8, rbx             // key_start
    .key_lp:
        cmp rbx, r13
        jae .not_found
        movzx eax, byte [r12 + rbx]
        cmp eax, '='
        je .key_end
        cmp eax, ' '
        je .key_end
        cmp eax, 9
        je .key_end
        cmp eax, '>'
        je .not_found
        inc rbx
        jmp .key_lp
    .key_end:
        mov r9, rbx
        sub r9, r8              // cur_key_len
        // Skip whitespace before '='
    .eq_ws:
        cmp rbx, r13
        jae .not_found
        movzx eax, byte [r12 + rbx]
        cmp eax, ' '
        je .eq_inc
        cmp eax, 9
        je .eq_inc
        jmp .chk_eq
    .eq_inc:
        inc rbx
        jmp .eq_ws
    .chk_eq:
        cmp eax, '='
        jne .not_found
        inc rbx
        // Skip whitespace after '='
    .val_ws:
        cmp rbx, r13
        jae .not_found
        movzx eax, byte [r12 + rbx]
        cmp eax, ' '
        je .vws_inc
        cmp eax, 9
        je .vws_inc
        jmp .chk_q
    .vws_inc:
        inc rbx
        jmp .val_ws
    .chk_q:
        cmp eax, '"'
        je .got_q
        cmp eax, 0x27           // '\''
        jne .not_found
    .got_q:
        mov r10d, eax           // quote char
        inc rbx
        mov r11, rbx            // val_start
    .val_lp:
        cmp rbx, r13
        jae .not_found
        movzx eax, byte [r12 + rbx]
        cmp eax, r10d
        je .val_end
        inc rbx
        jmp .val_lp
    .val_end:
        mov rcx, rbx
        sub rcx, r11            // val_len
        inc rbx                 // skip closing quote
        // Compare key [r12+r8, r9] with [r14, r15]
        cmp r9, r15
        jne .lp
        xor eax, eax
    .kcmp:
        cmp rax, r15
        jae .matched
        lea rdi, [r8 + rax]
        mov dl, byte [r12 + rdi]
        cmp dl, byte [r14 + rax]
        jne .lp
        inc rax
        jmp .kcmp
    .matched:
        lea rax, [r12 + r11]
        mov rdx, rcx
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .not_found:
        xor eax, eax
        xor edx, edx
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // parse_doc(tab=rdi, xml_ptr=rsi, xml_len=rdx, ctx=rcx, scratch_ptr=r8, scratch_cap=r9)
    //   -> rax = 0 or <0 (RSP_ERR_XML*)
    // Iterative with explicit bounded include stack (max depth RSP_MAX_XML_DEPTH = 4).
    parse_doc:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 336
        // Local frame:
        // [rsp+0]   = tab
        // [rsp+8]   = xml_ptr
        // [rsp+16]  = xml_len
        // [rsp+24]  = ctx (may be 0)
        // [rsp+32]  = scratch_ptr
        // [rsp+40]  = scratch_cap
        // [rsp+48]  = cur_feat_off (u32), [rsp+52] = cur_feat_len (u32)
        // [rsp+56]  = tag_body_ptr, [rsp+64] = tag_body_len
        // [rsp+72..144] = temp parsed reg fields
        // [rsp+160..319] = include_stack[4] (each 40 bytes: xml_ptr, xml_len, pos, feat_off_len, scratch_saved)
        // [rsp+320] = sp_depth (u32, 0..RSP_MAX_XML_DEPTH)
        mov qword [rsp + 0], rdi
        mov qword [rsp + 8], rsi
        mov qword [rsp + 16], rdx
        mov qword [rsp + 24], rcx
        mov qword [rsp + 32], r8
        mov qword [rsp + 40], r9
        mov qword [rsp + 48], 0
        mov dword [rsp + 320], 0

        // Enforce total XML byte budget
        mov eax, dword [rdi + t.RspRegTable.xml_bytes_used]
        add rax, rdx
        cmp rax, t.RSP_MAX_XML_TOTAL
        ja .err_limit
        mov dword [rdi + t.RspRegTable.xml_bytes_used], eax

        mov r12, rsi            // xml_ptr
        mov r13, rdx            // xml_len
        xor r14d, r14d          // pos = 0

    .scan_lp:
        cmp r14, r13
        jae .eof_doc
        cmp byte [r12 + r14], '<'
        je .got_lt
        inc r14
        jmp .scan_lp

    .eof_doc:
        mov eax, dword [rsp + 320]
        test eax, eax
        jz .ok
        // Pop parent include frame
        dec eax
        mov dword [rsp + 320], eax
        mov rdi, qword [rsp + 0]
        mov dword [rdi + t.RspRegTable.xml_depth], eax
        imul rax, rax, 40
        lea rcx, [rsp + 160 + rax]
        mov r12, qword [rcx + 0]
        mov r13, qword [rcx + 8]
        mov r14, qword [rcx + 16]
        mov rax, qword [rcx + 24]
        mov qword [rsp + 48], rax
        jmp .scan_lp

    .got_lt:
        inc r14
        cmp r14, r13
        jae .err_xml
        movzx eax, byte [r12 + r14]

        // Processing instruction <? ... ?>
        cmp eax, '?'
        je .skip_pi

        // Comment <!-- ... --> or DOCTYPE/ENTITY <! ... >
        cmp eax, '!'
        je .handle_bang

        // Closing tag </ ... >
        cmp eax, '/'
        je .handle_close

        // Normal opening/self-closing tag: read tag name
        mov r15, r14            // name_start
    .tname_lp:
        cmp r14, r13
        jae .err_xml
        movzx eax, byte [r12 + r14]
        cmp eax, ' '
        je .tname_end
        cmp eax, 9
        je .tname_end
        cmp eax, 10
        je .tname_end
        cmp eax, 13
        je .tname_end
        cmp eax, '/'
        je .tname_end
        cmp eax, '>'
        je .tname_end
        inc r14
        jmp .tname_lp
    .tname_end:
        mov rbx, r14
        sub rbx, r15            // name_len
        mov r8, r14             // body_start
        // Find closing '>' (respecting quotes)
        xor ecx, ecx            // in_quote = 0
    .find_gt:
        cmp r14, r13
        jae .err_xml
        movzx eax, byte [r12 + r14]
        test ecx, ecx
        jnz .in_q
        cmp eax, '"'
        je .enter_q
        cmp eax, 0x27
        je .enter_q
        cmp eax, '>'
        je .found_gt
        inc r14
        jmp .find_gt
    .enter_q:
        mov ecx, eax
        inc r14
        jmp .find_gt
    .in_q:
        cmp eax, ecx
        jne .in_q_next
        xor ecx, ecx
    .in_q_next:
        inc r14
        jmp .find_gt

    .found_gt:
        mov r9, r14
        sub r9, r8              // body_len
        lea rax, [r12 + r8]
        mov qword [rsp + 56], rax
        mov qword [rsp + 64], r9
        inc r14                 // advance past '>'

        // Dispatch by tag name [r12+r15, rbx]
        // 1) "reg"
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_tag_reg]
        mov ecx, 3
        call _span_eq
        test eax, eax
        jnz .tag_reg

        // 2) "feature"
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_tag_feat]
        mov ecx, 7
        call _span_eq
        test eax, eax
        jnz .tag_feat

        // 3) "xi:include"
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_tag_xi]
        mov ecx, 10
        call _span_eq
        test eax, eax
        jnz .tag_xi

        // 4) "architecture"
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_tag_arch]
        mov ecx, 12
        call _span_eq
        test eax, eax
        jnz .tag_arch

        // Unknown / other tag: skip cleanly
        jmp .scan_lp

    .skip_pi:
        inc r14
    .pi_lp:
        lea rax, [r14 + 1]
        cmp rax, r13
        jae .err_xml
        cmp byte [r12 + r14], '?'
        jne .pi_next
        cmp byte [r12 + r14 + 1], '>'
        je .pi_done
    .pi_next:
        inc r14
        jmp .pi_lp
    .pi_done:
        add r14, 2
        jmp .scan_lp

    .handle_bang:
        inc r14
        // Check comment "<!--"
        lea rax, [r14 + 2]
        cmp rax, r13
        jae .err_xml
        cmp byte [r12 + r14], '-'
        jne .check_dtd
        cmp byte [r12 + r14 + 1], '-'
        jne .check_dtd
        add r14, 2
    .cmt_lp:
        lea rax, [r14 + 2]
        cmp rax, r13
        jae .err_xml
        cmp byte [r12 + r14], '-'
        jne .cmt_next
        cmp byte [r12 + r14 + 1], '-'
        jne .cmt_next
        cmp byte [r12 + r14 + 2], '>'
        je .cmt_done
    .cmt_next:
        inc r14
        jmp .cmt_lp
    .cmt_done:
        add r14, 3
        jmp .scan_lp

    .check_dtd:
        // Reject <!ENTITY unconditionally.
        // Allow simple external DOCTYPE reference like `<!DOCTYPE target SYSTEM "gdb-target.dtd">`
        // (standard GDB/QEMU target.xml boilerplate, never fetched), but reject any `[` internal subset
        // or `<!ENTITY` declaration.
        lea rdi, [r12 + r14]
        mov rsi, r13
        sub rsi, r14
        cmp rsi, 7
        jb .err_entity
        mov esi, 7
        lea rdx, [s_kw_doctype]
        mov ecx, 7
        call _span_eq
        test eax, eax
        jz .err_entity
        add r14, 7
    .dtd_lp:
        cmp r14, r13
        jae .err_xml
        movzx eax, byte [r12 + r14]
        cmp eax, '['
        je .err_entity          // internal DTD subset / entity declarations forbidden
        cmp eax, '>'
        je .dtd_done
        inc r14
        jmp .dtd_lp
    .dtd_done:
        inc r14
        jmp .scan_lp

    .handle_close:
        inc r14
        mov r15, r14
    .cl_lp:
        cmp r14, r13
        jae .err_xml
        cmp byte [r12 + r14], '>'
        je .cl_end
        inc r14
        jmp .cl_lp
    .cl_end:
        mov rbx, r14
        sub rbx, r15
        inc r14
        // If </feature>, reset cur_feat_len
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_tag_feat]
        mov ecx, 7
        call _span_eq
        test eax, eax
        jz .scan_lp
        mov dword [rsp + 52], 0
        jmp .scan_lp

    .tag_arch:
        // Read text content until '<'
        mov r15, r14
    .arch_lp:
        cmp r14, r13
        jae .err_xml
        cmp byte [r12 + r14], '<'
        je .arch_end
        inc r14
        jmp .arch_lp
    .arch_end:
        mov rbx, r14
        sub rbx, r15            // arch_len
        // Trim whitespace
    .arch_tl:
        test rbx, rbx
        jz .arch_trimmed
        movzx eax, byte [r12 + r15]
        cmp eax, ' '
        je .arch_tl_inc
        cmp eax, 10
        je .arch_tl_inc
        cmp eax, 13
        je .arch_tl_inc
        cmp eax, 9
        jne .arch_tr
    .arch_tl_inc:
        inc r15
        dec rbx
        jmp .arch_tl
    .arch_tr:
        test rbx, rbx
        jz .arch_trimmed
        lea rax, [r15 + rbx - 1]
        movzx eax, byte [r12 + rax]
        cmp eax, ' '
        je .arch_tr_dec
        cmp eax, 10
        je .arch_tr_dec
        cmp eax, 13
        je .arch_tr_dec
        cmp eax, 9
        jne .arch_trimmed
    .arch_tr_dec:
        dec rbx
        jmp .arch_tr
    .arch_trimmed:
        mov rdi, qword [rsp + 0]
        lea rsi, [r12 + r15]
        mov rdx, rbx
        call _intern_str
        cmp eax, 0
        jl .err_ovf
        mov rdi, qword [rsp + 0]
        mov dword [rdi + t.RspRegTable.arch_name_off], eax
        mov dword [rdi + t.RspRegTable.arch_name_len], ebx
        // Classify architecture
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_arch_x64]
        mov ecx, 6
        call _span_contains
        test eax, eax
        jnz .set_x64
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_arch_a64]
        mov ecx, 7
        call _span_contains
        test eax, eax
        jnz .set_a64
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_arch_i386]
        mov ecx, 4
        call _span_contains
        test eax, eax
        jnz .set_i386
        jmp .scan_lp
    .set_x64:
        mov rdi, qword [rsp + 0]
        mov dword [rdi + t.RspRegTable.arch_id], t.RSP_ARCH_X86_64
        jmp .scan_lp
    .set_a64:
        mov rdi, qword [rsp + 0]
        mov dword [rdi + t.RspRegTable.arch_id], t.RSP_ARCH_AARCH64
        jmp .scan_lp
    .set_i386:
        mov rdi, qword [rsp + 0]
        mov dword [rdi + t.RspRegTable.arch_id], t.RSP_ARCH_I386
        jmp .scan_lp

    .tag_feat:
        mov rdi, qword [rsp + 56]
        mov rsi, qword [rsp + 64]
        lea rdx, [s_attr_name]
        mov ecx, 4
        call _find_attr
        test rax, rax
        jz .scan_lp
        mov rdi, qword [rsp + 0]
        mov rsi, rax
        // rdx = len
        push rdx
        call _intern_str
        pop rdx
        test eax, eax
        jl .err_ovf
        mov dword [rsp + 48], eax
        mov dword [rsp + 52], edx
        jmp .scan_lp

    .tag_xi:
        mov eax, dword [rsp + 320]
        cmp eax, t.RSP_MAX_XML_DEPTH
        jae .err_depth
        mov rdi, qword [rsp + 56]
        mov rsi, qword [rsp + 64]
        lea rdx, [s_attr_href]
        mov ecx, 4
        call _find_attr
        test rax, rax
        jz .err_xml
        test rdx, rdx
        jz .err_xml
        mov rcx, qword [rsp + 24] // ctx
        test rcx, rcx
        jz .err_unsup
        // Fetch included XML into scratch_ptr
        mov rdi, rcx
        mov rsi, rax
        // rdx = href_len
        mov rcx, qword [rsp + 32] // scratch_ptr
        mov r8, qword [rsp + 40]  // scratch_cap
        call xfer_read_feature
        test rax, rax
        jl .fail
        mov rbx, rax            // inc_len
        // Enforce total XML byte budget
        mov rdi, qword [rsp + 0]
        mov eax, dword [rdi + t.RspRegTable.xml_bytes_used]
        add rax, rbx
        cmp rax, t.RSP_MAX_XML_TOTAL
        ja .err_limit
        mov dword [rdi + t.RspRegTable.xml_bytes_used], eax
        // Push current doc onto explicit include stack
        mov eax, dword [rsp + 320]
        imul rcx, rax, 40
        lea rcx, [rsp + 160 + rcx]
        mov qword [rcx + 0], r12
        mov qword [rcx + 8], r13
        mov qword [rcx + 16], r14
        mov r8, qword [rsp + 48]
        mov qword [rcx + 24], r8
        inc eax
        mov dword [rsp + 320], eax
        mov dword [rdi + t.RspRegTable.xml_depth], eax
        // Switch active doc to newly fetched include & advance scratch
        mov r12, qword [rsp + 32]
        mov r13, rbx
        xor r14d, r14d
        add qword [rsp + 32], rbx
        sub qword [rsp + 40], rbx
        mov qword [rsp + 48], 0
        jmp .scan_lp

    .tag_reg:
        // Required: name, bitsize
        mov rdi, qword [rsp + 56]
        mov rsi, qword [rsp + 64]
        lea rdx, [s_attr_name]
        mov ecx, 4
        call _find_attr
        test rax, rax
        jz .scan_lp
        test rdx, rdx
        jz .scan_lp
        mov qword [rsp + 72], rax
        mov qword [rsp + 80], rdx

        mov rdi, qword [rsp + 56]
        mov rsi, qword [rsp + 64]
        lea rdx, [s_attr_bits]
        mov ecx, 7
        call _find_attr
        test rax, rax
        jz .scan_lp
        mov rdi, rax
        mov rsi, rdx
        call _parse_uint
        test edx, edx
        jz .scan_lp
        test rax, rax
        jz .scan_lp
        mov qword [rsp + 88], rax // bitsize

        // Optional: regnum
        mov qword [rsp + 104], 0
        mov rdi, qword [rsp + 56]
        mov rsi, qword [rsp + 64]
        lea rdx, [s_attr_regnum]
        mov ecx, 6
        call _find_attr
        test rax, rax
        jz .no_regnum
        mov rdi, rax
        mov rsi, rdx
        call _parse_uint
        test edx, edx
        jz .no_regnum
        mov qword [rsp + 96], rax
        mov qword [rsp + 104], 1
    .no_regnum:
        // Optional: type
        mov rdi, qword [rsp + 56]
        mov rsi, qword [rsp + 64]
        lea rdx, [s_attr_type]
        mov ecx, 4
        call _find_attr
        mov qword [rsp + 112], rax
        mov qword [rsp + 120], rdx

        // Optional: group
        mov rdi, qword [rsp + 56]
        mov rsi, qword [rsp + 64]
        lea rdx, [s_attr_group]
        mov ecx, 5
        call _find_attr
        mov qword [rsp + 128], rax
        mov qword [rsp + 136], rdx

        // Check table capacity
        mov rdi, qword [rsp + 0]
        mov eax, dword [rdi + t.RspRegTable.regs_count]
        cmp eax, dword [rdi + t.RspRegTable.regs_cap]
        jae .err_ovf
        imul rbx, rax, t.RspRegDesc.SIZE
        add rbx, qword [rdi + t.RspRegTable.regs_ptr]
        inc eax
        mov dword [rdi + t.RspRegTable.regs_count], eax

        // Intern name
        mov rsi, qword [rsp + 72]
        mov rdx, qword [rsp + 80]
        call _intern_str
        test eax, eax
        jl .err_ovf
        mov dword [rbx + t.RspRegDesc.name_off], eax
        mov rax, qword [rsp + 80]
        mov word [rbx + t.RspRegDesc.name_len], ax

        // Intern type (if present)
        mov dword [rbx + t.RspRegDesc.type_off], 0
        mov word [rbx + t.RspRegDesc.type_len], 0
        mov rsi, qword [rsp + 112]
        mov rdx, qword [rsp + 120]
        test rsi, rsi
        jz .skip_type
        test rdx, rdx
        jz .skip_type
        mov rdi, qword [rsp + 0]
        call _intern_str
        test eax, eax
        jl .err_ovf
        mov dword [rbx + t.RspRegDesc.type_off], eax
        mov rax, qword [rsp + 120]
        mov word [rbx + t.RspRegDesc.type_len], ax
    .skip_type:
        // Intern group (if present)
        mov dword [rbx + t.RspRegDesc.group_off], 0
        mov word [rbx + t.RspRegDesc.group_len], 0
        mov rsi, qword [rsp + 128]
        mov rdx, qword [rsp + 136]
        test rsi, rsi
        jz .skip_group
        test rdx, rdx
        jz .skip_group
        mov rdi, qword [rsp + 0]
        call _intern_str
        test eax, eax
        jl .err_ovf
        mov dword [rbx + t.RspRegDesc.group_off], eax
        mov rax, qword [rsp + 136]
        mov word [rbx + t.RspRegDesc.group_len], ax
    .skip_group:
        // Feature ref
        mov eax, dword [rsp + 48]
        mov dword [rbx + t.RspRegDesc.feat_off], eax
        mov eax, dword [rsp + 52]
        mov word [rbx + t.RspRegDesc.feat_len], ax

        // bitsize
        mov rax, qword [rsp + 88]
        mov dword [rbx + t.RspRegDesc.bitsize], eax

        // regnum & flags
        mov rdi, qword [rsp + 0]
        cmp qword [rsp + 104], 0
        jne .exp_regnum
        mov eax, dword [rdi + t.RspRegTable.next_regnum]
        mov dword [rbx + t.RspRegDesc.regnum], eax
        mov dword [rbx + t.RspRegDesc.flags], 0
        jmp .upd_next
    .exp_regnum:
        mov eax, dword [rsp + 96]
        mov dword [rbx + t.RspRegDesc.regnum], eax
        mov dword [rbx + t.RspRegDesc.flags], t.RSP_REG_FLAG_EXPLICIT_NUM
    .upd_next:
        inc eax
        mov dword [rdi + t.RspRegTable.next_regnum], eax

        // g_offset: sequential in XML order
        mov eax, dword [rdi + t.RspRegTable.next_g_offset]
        mov dword [rbx + t.RspRegDesc.g_offset], eax
        mov ecx, dword [rbx + t.RspRegDesc.bitsize]
        add ecx, 7
        shr ecx, 3
        add eax, ecx
        mov dword [rdi + t.RspRegTable.next_g_offset], eax
        jmp .scan_lp

    .ok:
        xor eax, eax
        jmp .done
    .err_xml:
        mov rax, t.RSP_ERR_XML
        jmp .fail
    .err_depth:
        mov rax, t.RSP_ERR_XML_DEPTH
        jmp .fail
    .err_entity:
        mov rax, t.RSP_ERR_XML_ENTITY
        jmp .fail
    .err_limit:
        mov rax, t.RSP_ERR_XML_LIMIT
        jmp .fail
    .err_ovf:
        mov rax, t.RSP_ERR_OVERFLOW
        jmp .fail
    .err_unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
    .fail:
    .done:
        add rsp, 336
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // fetch_target_xml(ctx=rdi, tab=rsi, scratch=rdx, scratch_cap=rcx) -> rax = 0 or <0
    fetch_target_xml:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi            // ctx
        mov r13, rsi            // tab
        mov r14, rdx            // scratch
        mov r15, rcx            // scratch_cap

        mov rdi, r12
        lea rsi, [s_target_xml]
        mov edx, S_TARGET_XML_LEN
        mov rcx, r14
        mov r8, r15
        call xfer_read_feature
        cmp rax, 0
        jl .done
        mov rbx, rax            // target_xml_len

        mov rdi, r13            // tab
        mov rsi, r14            // xml_ptr
        mov rdx, rbx            // xml_len
        mov rcx, r12            // ctx
        lea r8, [r14 + rbx]     // remaining scratch
        mov r9, r15
        sub r9, rbx
        call parse_doc
    .done:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // memmap_init(map=rdi, regions_buf=rsi, cap=rdx)
    memmap_init:
        mov qword [rdi + t.RspMemMap.regions_ptr], rsi
        mov dword [rdi + t.RspMemMap.cap], edx
        mov dword [rdi + t.RspMemMap.count], 0
        ret

    // memmap_find_region(map=rdi, addr=rsi) -> rax = RspMemRegion* or 0
    memmap_find_region:
        mov ecx, dword [rdi + t.RspMemMap.count]
        test ecx, ecx
        jz .mmf_none
        mov r8, qword [rdi + t.RspMemMap.regions_ptr]
        xor edx, edx
    .mmf_lp:
        cmp edx, ecx
        jae .mmf_none
        imul r9, rdx, t.RspMemRegion.SIZE
        lea rax, [r8 + r9]
        mov r9, qword [rax + t.RspMemRegion.start]
        cmp rsi, r9
        jb .mmf_nx
        mov r9, rsi
        sub r9, qword [rax + t.RspMemRegion.start]
        cmp r9, qword [rax + t.RspMemRegion.length]
        jb .mmf_hit
    .mmf_nx:
        inc edx
        jmp .mmf_lp
    .mmf_hit:
        ret
    .mmf_none:
        xor eax, eax
        ret

    // xfer_read_memmap(ctx=rdi, out_buf=rsi, out_cap=rdx) -> rax = bytes_read (>=0) or <0
    xfer_read_memmap:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 192            // [rsp+0..159]=req_buf, [rsp+160]=out_buf, [rsp+168]=out_cap, [rsp+176]=offset
        mov r12, rdi
        mov qword [rsp + 160], rsi
        mov qword [rsp + 168], rdx
        mov qword [rsp + 176], 0

    .xmm_lp:
        lea rdi, [rsp]
        lea rsi, [s_xfer_mm_pfx]
        mov edx, S_XFER_MM_LEN
        call mem.copy
        mov r15d, S_XFER_MM_LEN

        lea rdi, [rsp + r15]
        mov rsi, qword [rsp + 176]
        call proto.hex_fmt_u64
        add r15, rax

        mov byte [rsp + r15], ','
        inc r15

        mov eax, dword [r12 + t.RspCtx.packet_size]
        cmp eax, 128
        jae .xmm_ps1
        mov eax, 128
    .xmm_ps1:
        sub eax, 64
        mov ecx, dword [r12 + t.RspCtx.pkt_cap]
        sub ecx, 16
        cmp eax, ecx
        jbe .xmm_ps2
        mov eax, ecx
    .xmm_ps2:
        cmp eax, 2048
        jbe .xmm_ps3
        mov eax, 2048
    .xmm_ps3:
        lea rdi, [rsp + r15]
        mov rsi, rax
        call proto.hex_fmt_u64
        add r15, rax

        mov rdi, r12
        lea rsi, [rsp]
        mov rdx, r15
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .xmm_done
        je .xmm_unsup

        mov rbx, qword [r12 + t.RspCtx.pkt_buf]
        movzx ecx, byte [rbx]
        cmp ecx, 'E'
        je .xmm_peer
        cmp ecx, 'm'
        je .xmm_more
        cmp ecx, 'l'
        je .xmm_last
        jmp .xmm_proto

    .xmm_more:
        cmp rax, 1
        jbe .xmm_proto
        mov r15d, 1
        jmp .xmm_cp
    .xmm_last:
        xor r15d, r15d
    .xmm_cp:
        dec rax
        mov rdx, qword [rsp + 176]
        lea rcx, [rdx + rax]
        cmp rcx, qword [rsp + 168]
        ja .xmm_limit
        push rax
        mov rdi, qword [rsp + 168]
        lea rdi, [rdi + rdx]
        lea rsi, [rbx + 1]
        mov rdx, rax
        call mem.copy
        pop rax
        add qword [rsp + 176], rax
        test r15d, r15d
        jnz .xmm_lp
        mov rax, qword [rsp + 176]
        jmp .xmm_done
    .xmm_unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        jmp .xmm_done
    .xmm_peer:
        mov rax, t.RSP_ERR_PEER
        jmp .xmm_done
    .xmm_proto:
        mov rax, t.RSP_ERR_PROTO
        jmp .xmm_done
    .xmm_limit:
        mov rax, t.RSP_ERR_XML_LIMIT
    .xmm_done:
        add rsp, 192
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // parse_memmap_xml(xml_ptr=rdi, xml_len=rsi, map_out=rdx) -> rax = 0 or <0
    // Bounded parser for <memory type="ram|rom|flash" start="..." length="..."/>.
    // Rejects <!ENTITY / <!DOCTYPE declarations.
    parse_memmap_xml:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 64             // [rsp+0]=map_out, [rsp+8]=body_ptr, [rsp+16]=body_len, [rsp+24]=start, [rsp+32]=len, [rsp+40]=kind
        mov r12, rdi            // xml_ptr
        mov r13, rsi            // xml_len
        mov qword [rsp + 0], rdx
        xor r14d, r14d          // pos = 0

    .pmm_scan:
        cmp r14, r13
        jae .pmm_ok
        cmp byte [r12 + r14], '<'
        je .pmm_lt
        inc r14
        jmp .pmm_scan

    .pmm_lt:
        inc r14
        cmp r14, r13
        jae .pmm_ok
        movzx eax, byte [r12 + r14]
        cmp eax, '?'
        je .pmm_skip_gt
        cmp eax, '/'
        je .pmm_skip_gt
        cmp eax, '!'
        jne .pmm_tag
        // Check for <!-- comment vs <!ENTITY / <!DOCTYPE
        lea rax, [r14 + 2]
        cmp rax, r13
        jae .pmm_err_xml
        cmp byte [r12 + r14 + 1], '-'
        jne .pmm_chk_ent
        cmp byte [r12 + r14 + 2], '-'
        je .pmm_skip_gt
    .pmm_chk_ent:
        lea rax, [r14 + 7]
        cmp rax, r13
        ja .pmm_skip_gt
        lea rdi, [r12 + r14 + 1]
        mov esi, 6
        lea rdx, [s_kw_entity]
        mov ecx, 6
        call _span_eq
        test eax, eax
        jnz .pmm_err_ent
        lea rax, [r14 + 8]
        cmp rax, r13
        ja .pmm_skip_gt
        lea rdi, [r12 + r14 + 1]
        mov esi, 7
        lea rdx, [s_kw_doctype]
        mov ecx, 7
        call _span_eq
        test eax, eax
        jnz .pmm_err_ent
        jmp .pmm_skip_gt

    .pmm_tag:
        mov r15, r14            // tag name start
    .pmm_tname:
        cmp r14, r13
        jae .pmm_ok
        movzx eax, byte [r12 + r14]
        cmp eax, ' '
        je .pmm_tname_end
        cmp eax, 9
        je .pmm_tname_end
        cmp eax, 10
        je .pmm_tname_end
        cmp eax, 13
        je .pmm_tname_end
        cmp eax, '/'
        je .pmm_tname_end
        cmp eax, '>'
        je .pmm_tname_end
        inc r14
        jmp .pmm_tname
    .pmm_tname_end:
        mov rbx, r14
        sub rbx, r15            // tag_len
        mov r8, r14             // body_start
        xor ecx, ecx            // quote
    .pmm_gt:
        cmp r14, r13
        jae .pmm_err_xml
        movzx eax, byte [r12 + r14]
        test ecx, ecx
        jnz .pmm_inq
        cmp eax, '"'
        je .pmm_eq
        cmp eax, 0x27
        je .pmm_eq
        cmp eax, '>'
        je .pmm_got_gt
        inc r14
        jmp .pmm_gt
    .pmm_eq:
        mov ecx, eax
        inc r14
        jmp .pmm_gt
    .pmm_inq:
        cmp eax, ecx
        jne .pmm_inq_nx
        xor ecx, ecx
    .pmm_inq_nx:
        inc r14
        jmp .pmm_gt
    .pmm_got_gt:
        mov r9, r14
        sub r9, r8              // body_len
        lea rax, [r12 + r8]
        mov qword [rsp + 8], rax
        mov qword [rsp + 16], r9
        inc r14

        // Match "memory" (6 bytes)
        lea rdi, [r12 + r15]
        mov rsi, rbx
        lea rdx, [s_tag_memory]
        mov ecx, 6
        call _span_eq
        test eax, eax
        jz .pmm_scan

        // Parse type=, start=, length=
        mov rdi, qword [rsp + 8]
        mov rsi, qword [rsp + 16]
        lea rdx, [s_attr_type]
        mov ecx, 4
        call _find_attr
        test rax, rax
        jz .pmm_scan
        mov dword [rsp + 40], t.RSP_MEM_RAM
        push rax
        push rdx
        mov rdi, rax
        mov rsi, rdx
        lea rdx, [s_mm_rom]
        mov ecx, 3
        call _span_eq
        pop rdx
        pop r8
        test eax, eax
        jz .pmm_chk_flash
        mov dword [rsp + 40], t.RSP_MEM_ROM
        jmp .pmm_get_start
    .pmm_chk_flash:
        mov rdi, r8
        mov rsi, rdx
        lea rdx, [s_mm_flash]
        mov ecx, 5
        call _span_eq
        test eax, eax
        jz .pmm_get_start
        mov dword [rsp + 40], t.RSP_MEM_FLASH

    .pmm_get_start:
        mov rdi, qword [rsp + 8]
        mov rsi, qword [rsp + 16]
        lea rdx, [s_attr_start]
        mov ecx, 5
        call _find_attr
        test rax, rax
        jz .pmm_scan
        mov rdi, rax
        mov rsi, rdx
        call _parse_uint
        test edx, edx
        jz .pmm_scan
        mov qword [rsp + 24], rax

        mov rdi, qword [rsp + 8]
        mov rsi, qword [rsp + 16]
        lea rdx, [s_attr_length]
        mov ecx, 6
        call _find_attr
        test rax, rax
        jz .pmm_scan
        mov rdi, rax
        mov rsi, rdx
        call _parse_uint
        test edx, edx
        jz .pmm_scan
        mov qword [rsp + 32], rax

        // Append to RspMemMap if room
        mov rdi, qword [rsp + 0]
        mov eax, dword [rdi + t.RspMemMap.count]
        cmp eax, dword [rdi + t.RspMemMap.cap]
        jae .pmm_scan
        imul rcx, rax, t.RspMemRegion.SIZE
        add rcx, qword [rdi + t.RspMemMap.regions_ptr]
        mov rdx, qword [rsp + 24]
        mov qword [rcx + t.RspMemRegion.start], rdx
        mov rdx, qword [rsp + 32]
        mov qword [rcx + t.RspMemRegion.length], rdx
        mov edx, dword [rsp + 40]
        mov dword [rcx + t.RspMemRegion.kind], edx
        mov dword [rcx + t.RspMemRegion.blocksize], 0
        inc eax
        mov dword [rdi + t.RspMemMap.count], eax
        jmp .pmm_scan

    .pmm_skip_gt:
        cmp r14, r13
        jae .pmm_ok
        cmp byte [r12 + r14], '>'
        je .pmm_skip_done
        inc r14
        jmp .pmm_skip_gt
    .pmm_skip_done:
        inc r14
        jmp .pmm_scan

    .pmm_ok:
        xor eax, eax
        jmp .pmm_done
    .pmm_err_ent:
        mov rax, t.RSP_ERR_XML_ENTITY
        jmp .pmm_done
    .pmm_err_xml:
        mov rax, t.RSP_ERR_XML
    .pmm_done:
        add rsp, 64
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // fetch_memory_map(ctx=rdi, map_out=rsi, scratch=rdx, scratch_cap=rcx) -> rax = 0 or <0
    fetch_memory_map:
        push rbx
        push r12
        push r13
        mov r12, rsi            // map_out
        mov r13, rdx            // scratch
        mov rsi, rdx
        mov rdx, rcx
        call xfer_read_memmap
        test rax, rax
        jl .fmm_done
        mov rdi, r13
        mov rsi, rax
        mov rdx, r12
        call parse_memmap_xml
    .fmm_done:
        pop r13
        pop r12
        pop rbx
        ret
end
end
