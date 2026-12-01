// tools/kdb/core/provenance.asm — Pure provenance interface + Kyogre --list reader (no OS calls)
// Designed so Lane C's .kdbg sidecar reader can plug into ProvTable/lookup_addr cleanly.
// Dependencies: tools/kdb/api/types.asm
// Regions: text

import "../api/types.asm" as kapi

if_arch x86
    bits 64
end

if_arch x86_64
    contract init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract parse_listing
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract lookup_addr
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract get_entry
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // init(tbl=rdi, entries_buf=rsi, cap=rdx)
    init:
        mov qword [rdi + kapi.ProvTable.entries], rsi
        mov dword [rdi + kapi.ProvTable.cap], edx
        xor eax, eax
        mov dword [rdi + kapi.ProvTable.count], eax
        mov dword [rdi + kapi.ProvTable.kind], eax
        ret

    // parse_listing(tbl=rdi, data=rsi, len=rdx) -> rax=entry_count
    // Parses Kyogre --list format:
    //   ; <file>:<line> | <source>
    //   <16-hex-addr>  <hex bytes...>   <disasm>
    parse_listing:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 40
        // Stack slots:
        // [rsp+0]  = cur_file_ptr
        // [rsp+8]  = cur_file_len (u64)
        // [rsp+16] = cur_line_num (u64)
        // [rsp+24] = cur_src_ptr
        // [rsp+32] = cur_src_len (u64)
        xor eax, eax
        mov qword [rsp + 0], rax
        mov qword [rsp + 8], rax
        mov qword [rsp + 16], rax
        mov qword [rsp + 24], rax
        mov qword [rsp + 32], rax

        mov r12, rdi            // tbl
        mov r13, rsi            // cur
        lea r14, [rsi + rdx]    // end
        mov dword [r12 + kapi.ProvTable.count], 0
        mov dword [r12 + kapi.ProvTable.kind], 1

    .line_lp:
        cmp r13, r14
        jae .done
        mov rbx, r13
    .eol_lp:
        cmp rbx, r14
        jae .eol_found
        cmp byte [rbx], 10
        je .eol_found
        inc rbx
        jmp .eol_lp
    .eol_found:
        mov r15, rbx            // line_end (without \r)
        cmp r15, r13
        jbe .next_line
        cmp byte [r15 - 1], 13
        jne .check_line
        dec r15
    .check_line:
        mov rcx, r15
        sub rcx, r13            // line_len
        cmp rcx, 4
        jb .next_line

        // Case 1: Source comment "; <file>:<line> | <source>"
        cmp byte [r13], ';'
        jne .try_addr_line
        cmp byte [r13 + 1], ' '
        jne .next_line
        // Search for " | " separator in [r13+2, r15)
        lea r8, [r13 + 2]
        mov r9, r8
    .bar_lp:
        lea r10, [r9 + 2]
        cmp r10, r15
        jae .next_line
        cmp byte [r9], ' '
        jne .bar_next
        cmp byte [r9 + 1], '|'
        jne .bar_next
        cmp byte [r9 + 2], ' '
        je .bar_found
    .bar_next:
        inc r9
        jmp .bar_lp
    .bar_found:
        // Find last ':' in [r8, r9)
        mov r10, r9
    .col_lp:
        cmp r10, r8
        jbe .next_line
        dec r10
        cmp byte [r10], ':'
        je .col_found
        jmp .col_lp
    .col_found:
        // Parse decimal line number in [r10+1, r9)
        lea r11, [r10 + 1]
        xor eax, eax
        xor edx, edx
    .ln_lp:
        cmp r11, r9
        jae .ln_done
        movzx ecx, byte [r11]
        cmp cl, '0'
        jb .next_line
        cmp cl, '9'
        ja .next_line
        imul rax, rax, 10
        sub cl, '0'
        add rax, rcx
        inc r11
        inc edx
        jmp .ln_lp
    .ln_done:
        test edx, edx
        jz .next_line
        // Save current source metadata
        mov qword [rsp + 0], r8         // file_ptr
        mov rcx, r10
        sub rcx, r8
        mov qword [rsp + 8], rcx        // file_len
        mov qword [rsp + 16], rax       // line_num
        lea rcx, [r9 + 3]
        mov qword [rsp + 24], rcx       // src_ptr
        mov rdx, r15
        sub rdx, rcx
        mov qword [rsp + 32], rdx       // src_len
        jmp .next_line

    .try_addr_line:
        // Case 2: Address line "<16 hex digits>  <non-space byte...>"
        // Require cur_file_ptr != 0 and line_len >= 20
        cmp qword [rsp + 0], 0
        je .next_line
        cmp rcx, 20
        jb .next_line
        cmp byte [r13 + 16], ' '
        jne .next_line
        cmp byte [r13 + 17], ' '
        jne .next_line
        // Skip pure label lines where col 18 is space (instruction bytes start at col 18)
        cmp byte [r13 + 18], ' '
        je .next_line
        // Parse 16 hex digits at [r13 .. r13+16)
        xor eax, eax
        xor r8d, r8d
    .addr_lp:
        cmp r8d, 16
        jae .addr_ok
        movzx ecx, byte [r13 + r8]
        cmp cl, '0'
        jb .next_line
        cmp cl, '9'
        jbe .a_dec
        cmp cl, 'a'
        jb .a_up
        cmp cl, 'f'
        jbe .a_lo
        jmp .next_line
    .a_up:
        cmp cl, 'A'
        jb .next_line
        cmp cl, 'F'
        ja .next_line
        sub cl, 'A' - 10
        jmp .a_acc
    .a_lo:
        sub cl, 'a' - 10
        jmp .a_acc
    .a_dec:
        sub cl, '0'
    .a_acc:
        shl rax, 4
        or rax, rcx
        inc r8d
        jmp .addr_lp

    .addr_ok:
        mov edx, dword [r12 + kapi.ProvTable.count]
        cmp edx, dword [r12 + kapi.ProvTable.cap]
        jae .done
        // Store ProvEntry
        mov rdi, qword [r12 + kapi.ProvTable.entries]
        imul rsi, rdx, kapi.ProvEntry.SIZE
        add rdi, rsi
        mov qword [rdi + kapi.ProvEntry.addr], rax
        mov r8, qword [rsp + 0]
        mov qword [rdi + kapi.ProvEntry.file_ptr], r8
        mov r8d, dword [rsp + 8]
        mov dword [rdi + kapi.ProvEntry.file_len], r8d
        mov r8d, dword [rsp + 16]
        mov dword [rdi + kapi.ProvEntry.line_num], r8d
        mov r8, qword [rsp + 24]
        mov qword [rdi + kapi.ProvEntry.src_ptr], r8
        mov r8d, dword [rsp + 32]
        mov dword [rdi + kapi.ProvEntry.src_len], r8d
        inc edx
        mov dword [r12 + kapi.ProvTable.count], edx

    .next_line:
        mov r13, rbx
        cmp r13, r14
        jae .done
        inc r13
        jmp .line_lp

    .done:
        mov eax, dword [r12 + kapi.ProvTable.count]
        add rsp, 40
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // lookup_addr(tbl=rdi, addr=rsi) -> (rax=index, rdx=ok)
    // Finds entry with largest addr <= target_addr (exact match preferred)
    lookup_addr:
        mov ecx, dword [rdi + kapi.ProvTable.count]
        test ecx, ecx
        jz .none
        mov r8, qword [rdi + kapi.ProvTable.entries]
        xor r9d, r9d
        xor eax, eax            // best_idx
        xor edx, edx            // found = 0
        xor r10d, r10d          // best_addr = 0
    .lp:
        cmp r9d, ecx
        jae .done
        imul r11, r9, kapi.ProvEntry.SIZE
        mov r11, qword [r8 + r11 + kapi.ProvEntry.addr]
        cmp r11, rsi
        ja .next
        test edx, edx
        jz .take
        cmp r11, r10
        jb .next
    .take:
        mov eax, r9d
        mov r10, r11
        mov edx, 1
    .next:
        inc r9d
        jmp .lp
    .none:
        xor eax, eax
        xor edx, edx
    .done:
        ret

    // get_entry(tbl=rdi, idx=rsi) -> (rax=entry_ptr, rdx=ok)
    get_entry:
        mov ecx, dword [rdi + kapi.ProvTable.count]
        cmp rsi, rcx
        jae .none
        mov rax, qword [rdi + kapi.ProvTable.entries]
        imul rcx, rsi, kapi.ProvEntry.SIZE
        add rax, rcx
        mov edx, 1
        ret
    .none:
        xor eax, eax
        xor edx, edx
        ret
end
end
