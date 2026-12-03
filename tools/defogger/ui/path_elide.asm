// tools/defogger/ui/path_elide.asm — Layer 1: Shared Width-Aware Left Path Elision
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// Preserves basename, parent directory components as budget allows, and :line suffix,
// eliding from the left with UTF-8 horizontal ellipsis U+2026 ('…', 3 bytes, 1 col).

if_arch x86_64
else
    assert 0
end

bits 64

// ---- Contracts ----
contract ui_elide_path
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract ui_elide_path_line
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

region text, align=16

// ui_elide_path(rdi=dst, rsi=dst_cap, rdx=src, rcx=src_len, r8=max_cols) -> rax=out_bytes
// If rcx == -1 (0xFFFFFFFFFFFFFFFF), computes C-string length of src (up to 4096).
// Preserves the rightmost '/dir/file.asm' components that fit in max_cols (display columns)
// and dst_cap (bytes), prefixed with UTF-8 '…' (0xE2 0x80 0xA6, 1 display col).
ui_elide_path:
    push rbx
    push r12
    push r13

    test rdi, rdi
    jz .zero
    test rdx, rdx
    jz .zero
    test rsi, rsi
    jz .zero
    test r8, r8
    jz .zero

    // Compute src_len if rcx == -1
    cmp rcx, -1
    jne .have_len
    xor rcx, rcx
.strlen_lp:
    cmp rcx, 4096
    jae .have_len
    cmp byte [rdx + rcx], 0
    je .have_len
    inc rcx
    jmp .strlen_lp

.have_len:
    test rcx, rcx
    jz .zero

    // Check if src already begins with UTF-8 '…' (0xE2 0x80 0xA6)
    xor r12d, r12d                  // has_leading_ell = 0
    cmp rcx, 3
    jb .cols_calc
    cmp byte [rdx + 0], 0xE2
    jne .cols_calc
    cmp byte [rdx + 1], 0x80
    jne .cols_calc
    cmp byte [rdx + 2], 0xA6
    jne .cols_calc
    mov r12d, 1

.cols_calc:
    // src_cols = src_len - (has_leading_ell ? 2 : 0)
    mov rax, rcx
    test r12d, r12d
    jz .check_fit
    sub rax, 2

.check_fit:
    // Fits verbatim iff src_cols <= max_cols AND src_len <= dst_cap
    cmp rax, r8
    ja .need_elide
    cmp rcx, rsi
    ja .need_elide

    // Verbatim copy
    xor r9, r9
.copy_all:
    cmp r9, rcx
    jae .copy_all_done
    mov al, byte [rdx + r9]
    mov byte [rdi + r9], al
    inc r9
    jmp .copy_all
.copy_all_done:
    mov rax, rcx
    jmp .ret

.need_elide:
    // If max_cols < 2 or dst_cap < 4, cannot fit '…' + 1 char: copy raw tail
    cmp r8, 2
    jb .raw_tail
    cmp rsi, 4
    jb .raw_tail

    // tail_budget = min(max_cols - 1, dst_cap - 3)
    lea r9, [r8 - 1]
    lea r10, [rsi - 3]
    cmp r9, r10
    jbe .tb_ok
    mov r9, r10
.tb_ok:
    // Effective start of ASCII path portion (skip existing leading '…' if present)
    xor r13d, r13d
    test r12d, r12d
    jz .scan_slash
    mov r13d, 3

.scan_slash:
    // Find leftmost '/' at index i >= r13 such that (src_len - i) <= tail_budget.
    // Starting index: min_i = max(r13, src_len - tail_budget)
    mov r10, rcx
    sub r10, r9                     // src_len - tail_budget
    cmp r10, r13
    jge .min_i_ok
    mov r10, r13
.min_i_ok:
    mov r11, r10                    // scan cursor
    mov rbx, -1                     // found_slash = -1
.slash_lp:
    cmp r11, rcx
    jae .slash_done
    cmp byte [rdx + r11], '/'
    je .slash_found
    inc r11
    jmp .slash_lp
.slash_found:
    mov rbx, r11
.slash_done:
    // Choose tail start: if found_slash >= 0, use found_slash; else use src_len - tail_budget
    test rbx, rbx
    js .use_tail_cut
    mov r10, rbx
    jmp .emit_elided
.use_tail_cut:
    mov r10, rcx
    sub r10, r9
    cmp r10, r13
    jge .emit_elided
    mov r10, r13

.emit_elided:
    // Emit UTF-8 '…' (0xE2, 0x80, 0xA6)
    mov byte [rdi + 0], 0xE2
    mov byte [rdi + 1], 0x80
    mov byte [rdi + 2], 0xA6
    mov eax, 3
.copy_tail:
    cmp r10, rcx
    jae .ret
    mov bl, byte [rdx + r10]
    mov byte [rdi + rax], bl
    inc r10
    inc rax
    jmp .copy_tail

.raw_tail:
    // n = min(max_cols, dst_cap, src_len)
    mov r9, r8
    cmp r9, rsi
    jbe .rt_1
    mov r9, rsi
.rt_1:
    cmp r9, rcx
    jbe .rt_2
    mov r9, rcx
.rt_2:
    mov r10, rcx
    sub r10, r9
    add rdx, r10
    xor eax, eax
.rt_lp:
    cmp rax, r9
    jae .ret
    mov bl, byte [rdx + rax]
    mov byte [rdi + rax], bl
    inc rax
    jmp .rt_lp

.zero:
    xor eax, eax
.ret:
    pop r13
    pop r12
    pop rbx
    ret

// ui_elide_path_line(rdi=dst, rsi=dst_cap, rdx=path_ptr, rcx=path_len, r8=line_num, r9=max_cols) -> rax=out_bytes
// Elides path_ptr from the left and appends ":<line_num>" (if line_num != 0),
// strictly respecting both max_cols (display columns) and dst_cap (bytes).
ui_elide_path_line:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    // [rsp+0..31] = suffix buffer (":<digits>")
    // [rsp+32]    = suf_len

    test rdi, rdi
    jz .pl_zero
    test rsi, rsi
    jz .pl_zero
    test r9, r9
    jz .pl_zero

    mov r12, rdi                    // dst
    mov r13, rsi                    // dst_cap
    mov r14, rdx                    // path_ptr
    mov r15, rcx                    // path_len
    mov rbx, r9                     // max_cols

    // Format suffix ":<line_num>" if line_num != 0
    mov qword [rsp + 32], 0
    test r8, r8
    jz .pl_no_suf

    // Convert r8 to decimal digits in reverse into [rsp+8..27]
    mov rax, r8
    lea r10, [rsp + 31]
    xor r11d, r11d
    mov ecx, 10
.pl_div:
    xor edx, edx
    div rcx
    add dl, '0'
    dec r10
    mov byte [r10], dl
    inc r11d
    test rax, rax
    jnz .pl_div

    // Write ':' + digits into [rsp+0..]
    mov byte [rsp + 0], ':'
    xor ecx, ecx
.pl_suf_cp:
    cmp ecx, r11d
    jae .pl_suf_done
    mov al, byte [r10 + rcx]
    mov byte [rsp + 1 + rcx], al
    inc ecx
    jmp .pl_suf_cp
.pl_suf_done:
    lea rax, [r11 + 1]
    mov qword [rsp + 32], rax

.pl_no_suf:
    mov r10, qword [rsp + 32]       // suf_len

    // If max_cols <= suf_len or dst_cap <= suf_len, only emit suffix (truncated)
    cmp rbx, r10
    jbe .pl_suf_only
    cmp r13, r10
    jbe .pl_suf_only

    // Elide path into dst with budget (dst_cap - suf_len, max_cols - suf_len)
    mov rdi, r12
    mov rsi, r13
    sub rsi, r10
    mov rdx, r14
    mov rcx, r15
    mov r8, rbx
    sub r8, r10
    call ui_elide_path

    // Append suffix
    mov r10, qword [rsp + 32]
    xor ecx, ecx
.pl_app_lp:
    cmp rcx, r10
    jae .pl_ret
    mov dl, byte [rsp + rcx]
    mov byte [r12 + rax], dl
    inc rax
    inc rcx
    jmp .pl_app_lp

.pl_suf_only:
    // n = min(suf_len, max_cols, dst_cap)
    mov rax, r10
    cmp rax, rbx
    jbe .pl_so1
    mov rax, rbx
.pl_so1:
    cmp rax, r13
    jbe .pl_so2
    mov rax, r13
.pl_so2:
    xor ecx, ecx
.pl_so_lp:
    cmp rcx, rax
    jae .pl_ret
    mov dl, byte [rsp + rcx]
    mov byte [r12 + rcx], dl
    inc rcx
    jmp .pl_so_lp

.pl_zero:
    xor eax, eax
.pl_ret:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
