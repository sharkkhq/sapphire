// std/cli.asm — Layer 1: Freestanding Command-Line Flag Parser (AArch64)
// Dependencies: none (genuinely freestanding, OS-independent)
// Regions: text (0 bytes on import)

if_arch aarch64

contract find_flag_value
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, flags
    stack_max 0
    stack_net 0
end

contract has_flag
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// find_flag_value(x0=cmdline_cstr, x1=flag_cstr, x2=out_buf, x3=out_cap) -> x0=out_buf or 0
// Scans cmdline_cstr for flag_cstr followed by whitespace (or '='), then copies the next
// token (supports double-quoted paths with spaces) into out_buf (NUL-terminated, bounded by out_cap).
// Returns out_buf on match, 0 if flag not found or value missing or out_cap < 2.
align 4
find_flag_value:
    cmp x3, 2
    b.lo .ffv_none
    ldrb w4, [x1]
    cbz w4, .ffv_none
.ffv_scan:
    ldrb w4, [x0]
    cbz w4, .ffv_none
    mov x5, 0
.ffv_cmp:
    ldrb w6, [x1, x5]
    cbz w6, .ffv_hit
    ldrb w7, [x0, x5]
    cmp w6, w7
    b.ne .ffv_nx
    add x5, x5, 1
    b .ffv_cmp
.ffv_nx:
    add x0, x0, 1
    b .ffv_scan
.ffv_hit:
    add x0, x0, x5
    // Require delimiter (' ', '\t', or '=') right after flag
    ldrb w4, [x0]
    cmp w4, ' '
    b.eq .ffv_ws
    cmp w4, 9
    b.eq .ffv_ws
    cmp w4, '='
    b.ne .ffv_scan
    add x0, x0, 1
.ffv_ws:
    ldrb w4, [x0]
    cbz w4, .ffv_none
    cmp w4, ' '
    b.eq .ffv_skip_ws
    cmp w4, 9
    b.ne .ffv_copy
.ffv_skip_ws:
    add x0, x0, 1
    b .ffv_ws
.ffv_copy:
    mov x5, x2                  // dst cursor
    sub x6, x3, 1               // max payload bytes (reserve 1 for NUL)
    cmp w4, '"'
    b.ne .ffv_uq
    add x0, x0, 1
.ffv_q:
    ldrb w4, [x0], 1
    cbz w4, .ffv_done
    cmp w4, '"'
    b.eq .ffv_done
    cbz x6, .ffv_done
    strb w4, [x5], 1
    sub x6, x6, 1
    b .ffv_q
.ffv_uq:
    ldrb w4, [x0], 1
    cbz w4, .ffv_done
    cmp w4, ' '
    b.le .ffv_done
    cbz x6, .ffv_done
    strb w4, [x5], 1
    sub x6, x6, 1
    b .ffv_uq
.ffv_done:
    strb wzr, [x5]
    cmp x5, x2
    b.eq .ffv_none
    mov x0, x2
    ret
.ffv_none:
    mov x0, 0
    ret

// has_flag(x0=cmdline_cstr, x1=flag_cstr) -> x0=1 if found as whole token, else 0
align 4
has_flag:
    ldrb w2, [x1]
    cbz w2, .hf_no
.hf_scan:
    ldrb w2, [x0]
    cbz w2, .hf_no
    mov x3, 0
.hf_cmp:
    ldrb w4, [x1, x3]
    cbz w4, .hf_end
    ldrb w5, [x0, x3]
    cmp w4, w5
    b.ne .hf_nx
    add x3, x3, 1
    b .hf_cmp
.hf_end:
    ldrb w5, [x0, x3]
    cbz w5, .hf_yes
    cmp w5, ' '
    b.le .hf_yes
.hf_nx:
    add x0, x0, 1
    b .hf_scan
.hf_yes:
    mov x0, 1
    ret
.hf_no:
    mov x0, 0
    ret

end

end

if_arch x86_64
bits 64

if_abi win64_x64

contract find_flag_value
    inputs    rcx, rdx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract has_flag
    inputs    rcx, rdx
    outputs   rax
    clobbers  rcx, r8..r11, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// Win64 x64: find_flag_value(rcx=cmdline_cstr, rdx=flag_cstr, r8=out_buf, r9=out_cap) -> rax=out_buf or 0
// Preserves rdi and rsi (Win64 non-volatile)!
find_flag_value:
    cmp r9, 2
    jb .ffv_none
    cmp byte [rdx], 0
    je .ffv_none
.ffv_scan:
    movzx eax, byte [rcx]
    test eax, eax
    jz .ffv_none
    xor r10d, r10d
.ffv_cmp:
    movzx r11d, byte [rdx + r10]
    test r11d, r11d
    jz .ffv_hit
    movzx eax, byte [rcx + r10]
    cmp r11d, eax
    jne .ffv_nx
    add r10, 1
    jmp .ffv_cmp
.ffv_nx:
    add rcx, 1
    jmp .ffv_scan
.ffv_hit:
    add rcx, r10
    movzx eax, byte [rcx]
    cmp eax, ' '
    je .ffv_ws
    cmp eax, 9
    je .ffv_ws
    cmp eax, '='
    jne .ffv_scan
    add rcx, 1
.ffv_ws:
    movzx eax, byte [rcx]
    test eax, eax
    jz .ffv_none
    cmp eax, ' '
    je .ffv_skip_ws
    cmp eax, 9
    jne .ffv_copy
.ffv_skip_ws:
    add rcx, 1
    jmp .ffv_ws
.ffv_copy:
    mov r10, r8                 // dst cursor
    lea r11, [r9 - 1]           // max payload bytes (reserve 1 for NUL)
    cmp eax, '"'
    jne .ffv_uq
    add rcx, 1
.ffv_q:
    movzx eax, byte [rcx]
    add rcx, 1
    test eax, eax
    jz .ffv_done
    cmp eax, '"'
    je .ffv_done
    test r11, r11
    jz .ffv_done
    mov [r10], al
    add r10, 1
    sub r11, 1
    jmp .ffv_q
.ffv_uq:
    movzx eax, byte [rcx]
    add rcx, 1
    test eax, eax
    jz .ffv_done
    cmp eax, ' '
    jle .ffv_done
    test r11, r11
    jz .ffv_done
    mov [r10], al
    add r10, 1
    sub r11, 1
    jmp .ffv_uq
.ffv_done:
    mov byte [r10], 0
    cmp r10, r8
    je .ffv_none
    mov rax, r8
    ret
.ffv_none:
    xor eax, eax
    ret

// Win64 x64: has_flag(rcx=cmdline_cstr, rdx=flag_cstr) -> rax=1 if found as whole token, else 0
has_flag:
    cmp byte [rdx], 0
    je .hf_no
.hf_scan:
    movzx eax, byte [rcx]
    test eax, eax
    jz .hf_no
    xor r8d, r8d
.hf_cmp:
    movzx r9d, byte [rdx + r8]
    test r9d, r9d
    jz .hf_end
    movzx r10d, byte [rcx + r8]
    cmp r9d, r10d
    jne .hf_nx
    add r8, 1
    jmp .hf_cmp
.hf_end:
    movzx r10d, byte [rcx + r8]
    test r10d, r10d
    jz .hf_yes
    cmp r10d, ' '
    jle .hf_yes
.hf_nx:
    add rcx, 1
    jmp .hf_scan
.hf_yes:
    mov eax, 1
    ret
.hf_no:
    xor eax, eax
    ret

end

else

contract find_flag_value
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rdi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract has_flag
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, r8, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// find_flag_value(rdi=cmdline_cstr, rsi=flag_cstr, rdx=out_buf, rcx=out_cap) -> rax=out_buf or 0
find_flag_value:
    cmp rcx, 2
    jb .ffv_none
.ffv_scan:
    movzx eax, byte [rdi]
    test eax, eax
    jz .ffv_none
    xor r8d, r8d
.ffv_cmp:
    movzx r9d, byte [rsi + r8]
    test r9d, r9d
    jz .ffv_hit
    movzx r10d, byte [rdi + r8]
    cmp r9d, r10d
    jne .ffv_nx
    add r8, 1
    jmp .ffv_cmp
.ffv_nx:
    add rdi, 1
    jmp .ffv_scan
.ffv_hit:
    add rdi, r8
    movzx eax, byte [rdi]
    cmp eax, ' '
    je .ffv_ws
    cmp eax, 9
    je .ffv_ws
    cmp eax, '='
    jne .ffv_scan
    add rdi, 1
.ffv_ws:
    movzx eax, byte [rdi]
    test eax, eax
    jz .ffv_none
    cmp eax, ' '
    je .ffv_skip_ws
    cmp eax, 9
    jne .ffv_copy
.ffv_skip_ws:
    add rdi, 1
    jmp .ffv_ws
.ffv_copy:
    mov r8, rdx                 // dst cursor
    lea r9, [rcx - 1]           // max payload bytes (reserve 1 for NUL)
    cmp eax, '"'
    jne .ffv_uq
    add rdi, 1
.ffv_q:
    movzx eax, byte [rdi]
    add rdi, 1
    test eax, eax
    jz .ffv_done
    cmp eax, '"'
    je .ffv_done
    test r9, r9
    jz .ffv_done
    mov [r8], al
    add r8, 1
    sub r9, 1
    jmp .ffv_q
.ffv_uq:
    movzx eax, byte [rdi]
    add rdi, 1
    test eax, eax
    jz .ffv_done
    cmp eax, ' '
    jle .ffv_done
    test r9, r9
    jz .ffv_done
    mov [r8], al
    add r8, 1
    sub r9, 1
    jmp .ffv_uq
.ffv_done:
    mov byte [r8], 0
    cmp r8, rdx
    je .ffv_none
    mov rax, rdx
    ret
.ffv_none:
    xor eax, eax
    ret

// has_flag(rdi=cmdline_cstr, rsi=flag_cstr) -> rax=1 if found as whole token, else 0
has_flag:
.hf_scan:
    movzx eax, byte [rdi]
    test eax, eax
    jz .hf_no
    xor rcx, rcx
.hf_cmp:
    movzx edx, byte [rsi + rcx]
    test edx, edx
    jz .hf_end
    movzx r8d, byte [rdi + rcx]
    cmp edx, r8d
    jne .hf_nx
    add rcx, 1
    jmp .hf_cmp
.hf_end:
    movzx r8d, byte [rdi + rcx]
    test r8d, r8d
    jz .hf_yes
    cmp r8d, ' '
    jle .hf_yes
.hf_nx:
    add rdi, 1
    jmp .hf_scan
.hf_yes:
    mov eax, 1
    ret
.hf_no:
    xor eax, eax
    ret

end

end

end
