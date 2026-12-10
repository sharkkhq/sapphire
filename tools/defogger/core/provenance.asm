// tools/defogger/core/provenance.asm — Pure provenance interface + Sapphire --list reader (no OS calls)
// Designed so Lane C's .defogger sidecar reader can plug into ProvTable/lookup_addr cleanly.
// Dependencies: tools/defogger/api/types.asm
// Regions: text

import "defogger/api/types.asm" as kapi

SRC_MAX_DIRS   = 16
SRC_DIR_STRIDE = 256

struct SrcSearchPath
    dirs:     u8[4096]          // +0    16 * 256 NUL-terminated user search dirs
    sidecar_dir: u8[256]           // +4096 NUL-terminated dirname of loaded .defogger (or "")
    count:    u32               // +4352 number of active user search dirs
    _pad0:    u32               // +4356
end
assert SrcSearchPath.SIZE == 4360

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
    contract srcpath_init
        inputs    rdi
        outputs   none
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract srcpath_clear
        inputs    rdi
        outputs   none
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract srcpath_add_dir
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract srcpath_set_sidecar_path
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract srcpath_format_candidate
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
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
    // Parses Sapphire --list format:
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

    // srcpath_init(sp=rdi)
    srcpath_init:
        mov dword [rdi + SrcSearchPath.count], 0
        mov byte [rdi + SrcSearchPath.sidecar_dir], 0
        ret

    // srcpath_clear(sp=rdi)
    srcpath_clear:
        mov dword [rdi + SrcSearchPath.count], 0
        ret

    // srcpath_add_dir(sp=rdi, dir_ptr=rsi, dir_len=rdx) -> rax=ok(1/0)
    srcpath_add_dir:
        // Trim trailing '/' while len > 1
    .sad_trim:
        cmp rdx, 1
        jbe .sad_chk
        cmp byte [rsi + rdx - 1], '/'
        jne .sad_chk
        dec rdx
        jmp .sad_trim
    .sad_chk:
        test rdx, rdx
        jz .sad_fail
        cmp rdx, SRC_DIR_STRIDE
        jae .sad_fail
        mov eax, dword [rdi + SrcSearchPath.count]
        cmp eax, SRC_MAX_DIRS
        jae .sad_fail
        mov r8d, eax
        shl r8, 8               // * 256
        lea r8, [rdi + r8 + SrcSearchPath.dirs]
        xor ecx, ecx
    .sad_cp:
        cmp rcx, rdx
        jae .sad_done
        mov r9b, byte [rsi + rcx]
        mov byte [r8 + rcx], r9b
        inc rcx
        jmp .sad_cp
    .sad_done:
        mov byte [r8 + rcx], 0
        inc eax
        mov dword [rdi + SrcSearchPath.count], eax
        mov eax, 1
        ret
    .sad_fail:
        xor eax, eax
        ret

    // srcpath_set_sidecar_path(sp=rdi, dfg_path_cstr=rsi)
    srcpath_set_sidecar_path:
        mov byte [rdi + SrcSearchPath.sidecar_dir], 0
        test rsi, rsi
        jz .ssk_ret
        xor ecx, ecx
        mov r8, -1              // last_slash = -1
    .ssk_scan:
        movzx eax, byte [rsi + rcx]
        test al, al
        jz .ssk_scanned
        cmp al, '/'
        jne .ssk_nx
        mov r8, rcx
    .ssk_nx:
        inc rcx
        jmp .ssk_scan
    .ssk_scanned:
        cmp r8, 0
        jl .ssk_ret             // no '/' -> empty sidecar_dir
        jne .ssk_copy
        // Root dir "/"
        mov byte [rdi + SrcSearchPath.sidecar_dir], '/'
        mov byte [rdi + SrcSearchPath.sidecar_dir + 1], 0
        ret
    .ssk_copy:
        cmp r8, SRC_DIR_STRIDE - 1
        jbe .ssk_len_ok
        mov r8d, SRC_DIR_STRIDE - 1
    .ssk_len_ok:
        xor ecx, ecx
    .ssk_cp:
        cmp rcx, r8
        jae .ssk_term
        mov r9b, byte [rsi + rcx]
        mov byte [rdi + SrcSearchPath.sidecar_dir + rcx], r9b
        inc rcx
        jmp .ssk_cp
    .ssk_term:
        mov byte [rdi + SrcSearchPath.sidecar_dir + rcx], 0
    .ssk_ret:
        ret

    // srcpath_format_candidate(sp=rdi, rec_path=rsi, idx=rdx, out_buf=rcx, out_cap=r8) -> rax=ok(1/0)
    // Generates candidate paths in search order:
    //   Relative rec_path:
    //     1. dirs[0..count-1] + "/" + rec_path
    //     2. sidecar_dir + "/" + rec_path (if sidecar_dir non-empty)
    //     3. rec_path (CWD)
    //     4. (if rec_path contains '/') dirs[0..count-1] + "/" + basename(rec_path)
    //     5. (if rec_path contains '/' and sidecar_dir non-empty) sidecar_dir + "/" + basename(rec_path)
    //   Absolute rec_path:
    //     1. rec_path
    //     2. dirs[0..count-1] + "/" + basename(rec_path)
    //     3. sidecar_dir + "/" + basename(rec_path) (if sidecar_dir non-empty)
    //     4. basename(rec_path) (CWD)
    srcpath_format_candidate:
        push rbx
        push r12
        push r13
        push r14
        push r15
        // r12=sp, r13=rec_path, r14=out_buf, r15=out_cap, rbx=idx
        mov r12, rdi
        mov r13, rsi
        mov rbx, rdx
        mov r14, rcx
        mov r15, r8
        test r13, r13
        jz .sfc_none
        cmp r15, 2
        jb .sfc_none
        cmp byte [r13], 0
        je .sfc_none

        // Find basename(rec_path) -> r10, has_slash -> r11d
        mov r10, r13
        xor r11d, r11d
        mov rax, r13
    .sfc_bn:
        movzx ecx, byte [rax]
        test cl, cl
        jz .sfc_bn_done
        cmp cl, '/'
        jne .sfc_bn_nx
        lea r10, [rax + 1]
        mov r11d, 1
    .sfc_bn_nx:
        inc rax
        jmp .sfc_bn
    .sfc_bn_done:
        mov r8d, dword [r12 + SrcSearchPath.count]  // cnt
        xor r9d, r9d
        cmp byte [r12 + SrcSearchPath.sidecar_dir], 0
        setne r9b                                    // has_dfg (0/1)

        cmp byte [r13], '/'
        je .sfc_abs

        // --- Relative rec_path ---
        // 1. idx < cnt -> dirs[idx] + "/" + rec_path
        cmp rbx, r8
        jae .sfc_rel_dfg
        mov rdi, rbx
        shl rdi, 8
        lea rdi, [r12 + rdi + SrcSearchPath.dirs]
        mov rsi, r13
        jmp .sfc_join
    .sfc_rel_dfg:
        sub rbx, r8
        test r9d, r9d
        jz .sfc_rel_cwd
        test rbx, rbx
        jnz .sfc_rel_dfg_skip
        lea rdi, [r12 + SrcSearchPath.sidecar_dir]
        mov rsi, r13
        jmp .sfc_join
    .sfc_rel_dfg_skip:
        dec rbx
    .sfc_rel_cwd:
        test rbx, rbx
        jnz .sfc_rel_base
        xor edi, edi
        mov rsi, r13
        jmp .sfc_join
    .sfc_rel_base:
        dec rbx
        test r11d, r11d
        jz .sfc_none
        cmp byte [r10], 0
        je .sfc_none
        cmp rbx, r8
        jae .sfc_rel_bdfg
        mov rdi, rbx
        shl rdi, 8
        lea rdi, [r12 + rdi + SrcSearchPath.dirs]
        mov rsi, r10
        jmp .sfc_join
    .sfc_rel_bdfg:
        sub rbx, r8
        test r9d, r9d
        jz .sfc_none
        test rbx, rbx
        jnz .sfc_none
        lea rdi, [r12 + SrcSearchPath.sidecar_dir]
        mov rsi, r10
        jmp .sfc_join

        // --- Absolute rec_path ---
    .sfc_abs:
        test rbx, rbx
        jnz .sfc_abs_dirs
        xor edi, edi
        mov rsi, r13
        jmp .sfc_join
    .sfc_abs_dirs:
        dec rbx
        cmp byte [r10], 0
        je .sfc_none
        cmp rbx, r8
        jae .sfc_abs_dfg
        mov rdi, rbx
        shl rdi, 8
        lea rdi, [r12 + rdi + SrcSearchPath.dirs]
        mov rsi, r10
        jmp .sfc_join
    .sfc_abs_dfg:
        sub rbx, r8
        test r9d, r9d
        jz .sfc_abs_cwd
        test rbx, rbx
        jnz .sfc_abs_dfg_skip
        lea rdi, [r12 + SrcSearchPath.sidecar_dir]
        mov rsi, r10
        jmp .sfc_join
    .sfc_abs_dfg_skip:
        dec rbx
    .sfc_abs_cwd:
        test rbx, rbx
        jnz .sfc_none
        xor edi, edi
        mov rsi, r10

        // Join (rdi=dir_or_0, rsi=rel) into (r14=out_buf, r15=out_cap)
    .sfc_join:
        xor ecx, ecx            // out_pos = 0
        test rdi, rdi
        jz .sfc_cp_rel
    .sfc_cp_dir:
        movzx eax, byte [rdi]
        test al, al
        jz .sfc_slash
        lea rdx, [rcx + 1]
        cmp rdx, r15
        jae .sfc_none
        mov byte [r14 + rcx], al
        inc rcx
        inc rdi
        jmp .sfc_cp_dir
    .sfc_slash:
        test rcx, rcx
        jz .sfc_cp_rel
        cmp byte [r14 + rcx - 1], '/'
        je .sfc_cp_rel
        lea rdx, [rcx + 1]
        cmp rdx, r15
        jae .sfc_none
        mov byte [r14 + rcx], '/'
        inc rcx
    .sfc_cp_rel:
        movzx eax, byte [rsi]
        test al, al
        jz .sfc_term
        lea rdx, [rcx + 1]
        cmp rdx, r15
        jae .sfc_none
        mov byte [r14 + rcx], al
        inc rcx
        inc rsi
        jmp .sfc_cp_rel
    .sfc_term:
        mov byte [r14 + rcx], 0
        mov eax, 1
        jmp .sfc_ret
    .sfc_none:
        xor eax, eax
    .sfc_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
