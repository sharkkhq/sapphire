// tools/defogger/core/cli_parse.asm — Pure CLI line tokenizer and argument parsers (no OS calls)
// Dependencies: none
// Regions: text

if_arch x86
    bits 64
end

if_arch x86_64
    contract next_tok
        inputs    rdi, rsi
        outputs   rax, rdx, rcx
        clobbers  r8, flags
        stack_max 0
        stack_net 0
    end
    contract parse_u64
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract parse_x_spec
        inputs    rdi, rsi
        outputs   rax, rdx, rcx
        clobbers  r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract parse_file_line
        inputs    rdi, rsi
        outputs   rax, rdx, rcx, r8
        clobbers  r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // next_tok(cur=rdi, end=rsi) -> (rax=tok_ptr, rdx=tok_len, rcx=next_cur)
    // Skips leading spaces/tabs; returns (0, 0, cur) if no token remains.
    next_tok:
        mov rcx, rdi
    .sk:
        cmp rcx, rsi
        jae .empty
        movzx r8d, byte [rcx]
        cmp r8b, ' '
        je .sk_inc
        cmp r8b, 9
        je .sk_inc
        cmp r8b, 13
        je .sk_inc
        cmp r8b, 10
        je .empty
        jmp .tok_start
    .sk_inc:
        inc rcx
        jmp .sk
    .tok_start:
        mov rax, rcx
    .scan:
        cmp rcx, rsi
        jae .tok_end
        movzx r8d, byte [rcx]
        cmp r8b, ' '
        je .tok_end
        cmp r8b, 9
        je .tok_end
        cmp r8b, 13
        je .tok_end
        cmp r8b, 10
        je .tok_end
        inc rcx
        jmp .scan
    .tok_end:
        mov rdx, rcx
        sub rdx, rax
        ret
    .empty:
        xor eax, eax
        xor edx, edx
        ret

    // parse_u64(ptr=rdi, len=rsi) -> (rax=val, rdx=ok)
    // Accepts 0x<hex> / 0X<hex> or unsigned decimal
    parse_u64:
        test rsi, rsi
        jz .fail
        xor eax, eax
        xor r8d, r8d
        // Check "0x" or "0X"
        cmp rsi, 3
        jb .dec_lp
        cmp byte [rdi], '0'
        jne .dec_lp
        movzx ecx, byte [rdi + 1]
        cmp cl, 'x'
        je .hex_start
        cmp cl, 'X'
        jne .dec_lp
    .hex_start:
        mov r8d, 2
    .hex_lp:
        cmp r8, rsi
        jae .ok
        movzx ecx, byte [rdi + r8]
        cmp cl, '0'
        jb .fail
        cmp cl, '9'
        jbe .h_dec
        cmp cl, 'a'
        jb .h_up
        cmp cl, 'f'
        jbe .h_lo
        jmp .fail
    .h_up:
        cmp cl, 'A'
        jb .fail
        cmp cl, 'F'
        ja .fail
        sub cl, 'A' - 10
        jmp .h_acc
    .h_lo:
        sub cl, 'a' - 10
        jmp .h_acc
    .h_dec:
        sub cl, '0'
    .h_acc:
        mov rdx, rax
        shr rdx, 60
        jnz .fail
        shl rax, 4
        or rax, rcx
        inc r8
        jmp .hex_lp

    .dec_lp:
        cmp r8, rsi
        jae .ok
        movzx ecx, byte [rdi + r8]
        cmp cl, '0'
        jb .fail
        cmp cl, '9'
        ja .fail
        sub cl, '0'
        mov rdx, 1844674407370955161 // UINT64_MAX / 10
        cmp rax, rdx
        ja .fail
        jb .dec_acc
        cmp ecx, 5
        ja .fail
    .dec_acc:
        imul rax, rax, 10
        add rax, rcx
        inc r8
        jmp .dec_lp

    .ok:
        mov edx, 1
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        ret

    // parse_x_spec(ptr=rdi, len=rsi) -> (rax=count, rdx=elem_size, rcx=ok)
    // Parses the suffix after "x/" e.g. "16b", "16bx", "4w", "4wx", "2g", "2gx", "8x"
    parse_x_spec:
        test rsi, rsi
        jz .fail
        xor eax, eax
        xor r8d, r8d
        xor r9d, r9d            // digit count
    .dig_lp:
        cmp r8, rsi
        jae .dig_done
        movzx ecx, byte [rdi + r8]
        cmp cl, '0'
        jb .dig_done
        cmp cl, '9'
        ja .dig_done
        imul rax, rax, 10
        sub cl, '0'
        add rax, rcx
        inc r8
        inc r9d
        jmp .dig_lp
    .dig_done:
        test r9d, r9d
        jz .fail
        test rax, rax
        jz .fail
        // Default elem_size = 4
        mov edx, 4
        cmp r8, rsi
        jae .ok
        movzx ecx, byte [rdi + r8]
        cmp cl, 'b'
        je .sz_1
        cmp cl, 'h'
        je .sz_2
        cmp cl, 'w'
        je .sz_4
        cmp cl, 'g'
        je .sz_8
        cmp cl, 'x'
        je .chk_end
        jmp .fail
    .sz_1:
        mov edx, 1
        inc r8
        jmp .opt_x
    .sz_2:
        mov edx, 2
        inc r8
        jmp .opt_x
    .sz_4:
        mov edx, 4
        inc r8
        jmp .opt_x
    .sz_8:
        mov edx, 8
        inc r8
    .opt_x:
        cmp r8, rsi
        jae .ok
        cmp byte [rdi + r8], 'x'
        jne .fail
    .chk_end:
        inc r8
        cmp r8, rsi
        jne .fail
    .ok:
        mov ecx, 1
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        xor ecx, ecx
        ret

    // parse_file_line(ptr=rdi, len=rsi) -> (rax=file_ptr, rdx=file_len, rcx=line_num, r8=ok)
    // Parses "<file>:<decimal_line>" (using last ':' in token).
    parse_file_line:
        cmp rsi, 3
        jb .fl_fail
        // Search backwards for ':'
        mov r9, rsi
    .fl_col:
        test r9, r9
        jz .fl_fail
        dec r9
        cmp byte [rdi + r9], ':'
        je .fl_found
        jmp .fl_col
    .fl_found:
        test r9, r9
        jz .fl_fail
        lea r10, [r9 + 1]
        cmp r10, rsi
        jae .fl_fail
        xor ecx, ecx            // line_num = 0
        xor r11d, r11d          // digit count
    .fl_dig:
        cmp r10, rsi
        jae .fl_done
        movzx eax, byte [rdi + r10]
        cmp al, '0'
        jb .fl_fail
        cmp al, '9'
        ja .fl_fail
        imul rcx, rcx, 10
        sub al, '0'
        add rcx, rax
        inc r10
        inc r11d
        jmp .fl_dig
    .fl_done:
        test r11d, r11d
        jz .fl_fail
        test rcx, rcx
        jz .fl_fail
        mov rax, rdi
        mov rdx, r9
        mov r8d, 1
        ret
    .fl_fail:
        xor eax, eax
        xor edx, edx
        xor ecx, ecx
        xor r8d, r8d
        ret
end
end
