// tools/defogger/core/symmap.asm — Pure Sapphire --map parser and symbol lookup (no OS calls)
// Dependencies: tools/defogger/api/types.asm, std/str.hydro
// Regions: text

import "defogger/api/types.asm" as kapi
import "std/str.hydro" as str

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
    contract parse
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract parse_perf_map
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract find_by_name
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract find_by_addr
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, r8..r11, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // init(tbl=rdi, buf=rsi, cap=rdx)
    init:
        mov qword [rdi + kapi.SymTable.entries], rsi
        mov dword [rdi + kapi.SymTable.cap], edx
        xor eax, eax
        mov dword [rdi + kapi.SymTable.count], eax
        ret

    // parse(tbl=rdi, data=rsi, len=rdx) -> rax=parsed_count
    // Scans for "## Symbols" header, then parses lines: "0x<hex>  <name>"
    parse:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi            // tbl
        mov r13, rsi            // cur
        lea r14, [rsi + rdx]    // end
        xor r15d, r15d          // in_symbols = 0
        mov dword [r12 + kapi.SymTable.count], 0

    .line_lp:
        cmp r13, r14
        jae .done
        // Find end of line
        mov rbx, r13
    .eol_lp:
        cmp rbx, r14
        jae .eol_found
        cmp byte [rbx], 10
        je .eol_found
        inc rbx
        jmp .eol_lp
    .eol_found:
        // Line is [r13, rbx); next line starts at rbx+1 (if rbx < r14)
        // Strip trailing '\r'
        mov r8, rbx
        cmp r8, r13
        jbe .check_hdr
        cmp byte [r8 - 1], 13
        jne .check_hdr
        dec r8
    .check_hdr:
        mov rcx, r8
        sub rcx, r13            // line_len
        test r15d, r15d
        jnz .parse_sym

        // Check for "## Symbols" (10 chars)
        cmp rcx, 10
        jb .next_line
        cmp byte [r13 + 0], '#'
        jne .next_line
        cmp byte [r13 + 1], '#'
        jne .next_line
        cmp byte [r13 + 2], ' '
        jne .next_line
        cmp byte [r13 + 3], 'S'
        jne .next_line
        cmp byte [r13 + 4], 'y'
        jne .next_line
        cmp byte [r13 + 5], 'm'
        jne .next_line
        cmp byte [r13 + 6], 'b'
        jne .next_line
        cmp byte [r13 + 7], 'o'
        jne .next_line
        cmp byte [r13 + 8], 'l'
        jne .next_line
        cmp byte [r13 + 9], 's'
        jne .next_line
        mov r15d, 1
        jmp .next_line

    .parse_sym:
        // Stop if another "## " section starts
        cmp rcx, 3
        jb .next_line
        cmp byte [r13 + 0], '#'
        jne .try_hex
        cmp byte [r13 + 1], '#'
        je .done

    .try_hex:
        // Expect "0x"
        cmp byte [r13 + 0], '0'
        jne .next_line
        cmp byte [r13 + 1], 'x'
        jne .next_line
        // Parse hex digits into rax
        lea r9, [r13 + 2]
        xor eax, eax
        xor edx, edx            // digit count
    .hex_lp:
        cmp r9, r8
        jae .next_line
        movzx ecx, byte [r9]
        cmp cl, '0'
        jb .hex_end
        cmp cl, '9'
        jbe .h_dec
        cmp cl, 'a'
        jb .h_up
        cmp cl, 'f'
        jbe .h_lo
        jmp .hex_end
    .h_up:
        cmp cl, 'A'
        jb .hex_end
        cmp cl, 'F'
        ja .hex_end
        sub cl, 'A' - 10
        jmp .h_acc
    .h_lo:
        sub cl, 'a' - 10
        jmp .h_acc
    .h_dec:
        sub cl, '0'
    .h_acc:
        shl rax, 4
        or rax, rcx
        inc r9
        inc edx
        jmp .hex_lp
    .hex_end:
        test edx, edx
        jz .next_line
        // Skip spaces/tabs
    .sp_lp:
        cmp r9, r8
        jae .next_line
        cmp byte [r9], ' '
        je .sp_inc
        cmp byte [r9], 9
        jne .name_start
    .sp_inc:
        inc r9
        jmp .sp_lp
    .name_start:
        // Name runs until space or r8
        mov r10, r9
    .nm_lp:
        cmp r10, r8
        jae .nm_end
        cmp byte [r10], ' '
        je .nm_end
        cmp byte [r10], 9
        je .nm_end
        inc r10
        jmp .nm_lp
    .nm_end:
        mov rcx, r10
        sub rcx, r9             // name_len
        jz .next_line
        // Check table capacity
        mov edx, dword [r12 + kapi.SymTable.count]
        cmp edx, dword [r12 + kapi.SymTable.cap]
        jae .done
        // Find last '.' for bare_off
        xor r11d, r11d          // bare_off = 0
        mov rdi, r9
    .dot_lp:
        cmp rdi, r10
        jae .dot_done
        cmp byte [rdi], '.'
        jne .dot_next
        mov r11, rdi
        sub r11, r9
        inc r11                 // offset right after '.'
    .dot_next:
        inc rdi
        jmp .dot_lp
    .dot_done:
        // Store entry: entries + count * 24
        mov rdi, qword [r12 + kapi.SymTable.entries]
        imul rsi, rdx, kapi.SymEntry.SIZE
        add rdi, rsi
        mov qword [rdi + kapi.SymEntry.addr], rax
        mov qword [rdi + kapi.SymEntry.name_ptr], r9
        mov dword [rdi + kapi.SymEntry.name_len], ecx
        mov dword [rdi + kapi.SymEntry.bare_off], r11d
        inc edx
        mov dword [r12 + kapi.SymTable.count], edx

    .next_line:
        mov r13, rbx
        cmp r13, r14
        jae .done
        inc r13
        jmp .line_lp

    .done:
        mov eax, dword [r12 + kapi.SymTable.count]
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // parse_perf_map(tbl=rdi, data=rsi, len=rdx) -> rax=added_count
    // Parses Linux perf JIT symbol map lines: "<hex_start> <hex_size> <symbol_name>\n"
    // Optional 0x/0X prefix on hex fields; skips empty/# lines; appends to tbl without resetting count.
    parse_perf_map:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi            // tbl
        mov r13, rsi            // cur
        lea r14, [rsi + rdx]    // end
        xor r15d, r15d          // added_count = 0

    .pm_line_lp:
        cmp r13, r14
        jae .pm_done
        // Find end of line
        mov rbx, r13
    .pm_eol_lp:
        cmp rbx, r14
        jae .pm_eol_found
        cmp byte [rbx], 10
        je .pm_eol_found
        inc rbx
        jmp .pm_eol_lp
    .pm_eol_found:
        // Strip trailing '\r', spaces, and tabs from r8
        mov r8, rbx
    .pm_rtrim:
        cmp r8, r13
        jbe .pm_rtrim_done
        movzx eax, byte [r8 - 1]
        cmp al, 13
        je .pm_rtrim_dec
        cmp al, ' '
        je .pm_rtrim_dec
        cmp al, 9
        jne .pm_rtrim_done
    .pm_rtrim_dec:
        dec r8
        jmp .pm_rtrim
    .pm_rtrim_done:
        // Skip leading spaces/tabs from r9
        mov r9, r13
    .pm_ltrim:
        cmp r9, r8
        jae .pm_next_line
        movzx eax, byte [r9]
        cmp al, ' '
        je .pm_ltrim_inc
        cmp al, 9
        jne .pm_chk_cmt
    .pm_ltrim_inc:
        inc r9
        jmp .pm_ltrim
    .pm_chk_cmt:
        cmp al, '#'
        je .pm_next_line

        // Parse <hex_start> with optional 0x/0X prefix into r10
        lea rax, [r9 + 2]
        cmp rax, r8
        ja .pm_addr_digits
        cmp byte [r9], '0'
        jne .pm_addr_digits
        movzx ecx, byte [r9 + 1]
        cmp cl, 'x'
        je .pm_addr_skip0x
        cmp cl, 'X'
        jne .pm_addr_digits
    .pm_addr_skip0x:
        add r9, 2
    .pm_addr_digits:
        xor r10d, r10d          // start_va
        xor edx, edx            // digit count
    .pm_addr_lp:
        cmp r9, r8
        jae .pm_addr_end
        movzx ecx, byte [r9]
        cmp cl, '0'
        jb .pm_addr_end
        cmp cl, '9'
        jbe .pm_ad_dec
        cmp cl, 'a'
        jb .pm_ad_up
        cmp cl, 'f'
        jbe .pm_ad_lo
        jmp .pm_addr_end
    .pm_ad_up:
        cmp cl, 'A'
        jb .pm_addr_end
        cmp cl, 'F'
        ja .pm_addr_end
        sub cl, 'A' - 10
        jmp .pm_ad_acc
    .pm_ad_lo:
        sub cl, 'a' - 10
        jmp .pm_ad_acc
    .pm_ad_dec:
        sub cl, '0'
    .pm_ad_acc:
        mov rax, r10
        shr rax, 60
        jnz .pm_next_line
        shl r10, 4
        or r10, rcx
        inc r9
        inc edx
        jmp .pm_addr_lp
    .pm_addr_end:
        test edx, edx
        jz .pm_next_line
        // Require at least one space/tab after <hex_start>
        cmp r9, r8
        jae .pm_next_line
        movzx eax, byte [r9]
        cmp al, ' '
        je .pm_sp1
        cmp al, 9
        jne .pm_next_line
    .pm_sp1:
        inc r9
        cmp r9, r8
        jae .pm_next_line
        movzx eax, byte [r9]
        cmp al, ' '
        je .pm_sp1
        cmp al, 9
        je .pm_sp1

        // Parse <hex_size> with optional 0x/0X prefix (validated, not stored in SymEntry)
        lea rax, [r9 + 2]
        cmp rax, r8
        ja .pm_sz_digits
        cmp byte [r9], '0'
        jne .pm_sz_digits
        movzx ecx, byte [r9 + 1]
        cmp cl, 'x'
        je .pm_sz_skip0x
        cmp cl, 'X'
        jne .pm_sz_digits
    .pm_sz_skip0x:
        add r9, 2
    .pm_sz_digits:
        xor edx, edx            // digit count
    .pm_sz_lp:
        cmp r9, r8
        jae .pm_sz_end
        movzx ecx, byte [r9]
        cmp cl, '0'
        jb .pm_sz_end
        cmp cl, '9'
        jbe .pm_sz_ok
        cmp cl, 'a'
        jb .pm_sz_up
        cmp cl, 'f'
        jbe .pm_sz_ok
        jmp .pm_sz_end
    .pm_sz_up:
        cmp cl, 'A'
        jb .pm_sz_end
        cmp cl, 'F'
        ja .pm_sz_end
    .pm_sz_ok:
        inc r9
        inc edx
        jmp .pm_sz_lp
    .pm_sz_end:
        test edx, edx
        jz .pm_next_line
        // Require at least one space/tab after <hex_size>
        cmp r9, r8
        jae .pm_next_line
        movzx eax, byte [r9]
        cmp al, ' '
        je .pm_sp2
        cmp al, 9
        jne .pm_next_line
    .pm_sp2:
        inc r9
        cmp r9, r8
        jae .pm_next_line
        movzx eax, byte [r9]
        cmp al, ' '
        je .pm_sp2
        cmp al, 9
        je .pm_sp2

        // Symbol name is [r9, r8) (already right-trimmed)
        mov rcx, r8
        sub rcx, r9             // name_len
        jz .pm_next_line

        // Check table capacity; stop cleanly when count == cap
        mov edx, dword [r12 + kapi.SymTable.count]
        cmp edx, dword [r12 + kapi.SymTable.cap]
        jae .pm_done

        // Find last '.' for bare_off
        xor r11d, r11d          // bare_off = 0
        mov rdi, r9
    .pm_dot_lp:
        cmp rdi, r8
        jae .pm_dot_done
        cmp byte [rdi], '.'
        jne .pm_dot_next
        mov r11, rdi
        sub r11, r9
        inc r11
    .pm_dot_next:
        inc rdi
        jmp .pm_dot_lp
    .pm_dot_done:
        // Append entry at entries + count * SymEntry.SIZE
        mov rdi, qword [r12 + kapi.SymTable.entries]
        imul rsi, rdx, kapi.SymEntry.SIZE
        add rdi, rsi
        mov qword [rdi + kapi.SymEntry.addr], r10
        mov qword [rdi + kapi.SymEntry.name_ptr], r9
        mov dword [rdi + kapi.SymEntry.name_len], ecx
        mov dword [rdi + kapi.SymEntry.bare_off], r11d
        inc edx
        mov dword [r12 + kapi.SymTable.count], edx
        inc r15

    .pm_next_line:
        mov r13, rbx
        cmp r13, r14
        jae .pm_done
        inc r13
        jmp .pm_line_lp

    .pm_done:
        mov rax, r15
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // find_by_name(tbl=rdi, name=rsi, name_len=rdx) -> (rax=addr, rdx=ok)
    // First tries exact full-name match; if none, tries bare suffix match (after '.')
    find_by_name:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi            // tbl
        mov r13, rsi            // name
        mov r14, rdx            // name_len
        mov r15d, dword [r12 + kapi.SymTable.count]
        test r15d, r15d
        jz .not_found

        // Pass 1: exact match
        xor ebx, ebx
    .p1_lp:
        cmp ebx, r15d
        jae .pass2
        mov rax, qword [r12 + kapi.SymTable.entries]
        imul rcx, rbx, kapi.SymEntry.SIZE
        add rax, rcx
        mov rdi, qword [rax + kapi.SymEntry.name_ptr]
        mov esi, dword [rax + kapi.SymEntry.name_len]
        mov rdx, r13
        mov rcx, r14
        call str.span_eq
        test rax, rax
        jnz .found_idx
        inc ebx
        jmp .p1_lp

    .pass2:
        // Pass 2: bare suffix match (name after '.')
        xor ebx, ebx
    .p2_lp:
        cmp ebx, r15d
        jae .not_found
        mov rax, qword [r12 + kapi.SymTable.entries]
        imul rcx, rbx, kapi.SymEntry.SIZE
        add rax, rcx
        mov r8d, dword [rax + kapi.SymEntry.bare_off]
        test r8d, r8d
        jz .p2_next
        mov rdi, qword [rax + kapi.SymEntry.name_ptr]
        add rdi, r8
        mov esi, dword [rax + kapi.SymEntry.name_len]
        sub rsi, r8
        mov rdx, r13
        mov rcx, r14
        call str.span_eq
        test rax, rax
        jnz .found_idx
    .p2_next:
        inc ebx
        jmp .p2_lp

    .found_idx:
        mov rax, qword [r12 + kapi.SymTable.entries]
        imul rcx, rbx, kapi.SymEntry.SIZE
        mov rax, qword [rax + rcx + kapi.SymEntry.addr]
        mov edx, 1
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

    // find_by_addr(tbl=rdi, addr=rsi) -> (rax=entry_ptr_or_0, rdx=offset)
    // Returns symbol with largest sym.addr <= addr
    find_by_addr:
        mov ecx, dword [rdi + kapi.SymTable.count]
        xor eax, eax            // best_ptr = 0
        xor edx, edx            // best_addr = 0
        test ecx, ecx
        jz .done
        mov r8, qword [rdi + kapi.SymTable.entries]
        xor r9d, r9d
    .lp:
        cmp r9d, ecx
        jae .finish
        imul r10, r9, kapi.SymEntry.SIZE
        lea r11, [r8 + r10]
        mov r10, qword [r11 + kapi.SymEntry.addr]
        cmp r10, rsi
        ja .next
        test rax, rax
        jz .take
        cmp r10, rdx
        jb .next
    .take:
        mov rax, r11
        mov rdx, r10
    .next:
        inc r9d
        jmp .lp
    .finish:
        test rax, rax
        jz .done
        // offset = addr - best_addr
        mov r10, rsi
        sub r10, rdx
        mov rdx, r10
    .done:
        ret
end
end
