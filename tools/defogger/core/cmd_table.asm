// tools/defogger/core/cmd_table.asm — Pure declarative CLI command registry, lookup, dispatch, and help generator
// Dependencies: none (zero OS calls)
// Regions: text

if_arch x86
    bits 64
end

CMD_FLAG_PREFIX = 1             // Match token prefix (e.g. "x/" matches "x/16bx")
MAX_CMD_TABLES  = 16

CMD_DISPATCH_OK      = 0
CMD_DISPATCH_UNKNOWN = 1
CMD_DISPATCH_NOCAP   = 2

// Declarative command descriptor (56 bytes)
struct CmdDesc
    name_ptr:  u64              // +0  primary name C-string
    alias_ptr: u64              // +8  optional comma-separated aliases C-string (0 if none)
    args_ptr:  u64              // +16 optional arg schema C-string (0 if none)
    help_ptr:  u64              // +24 short help C-string
    handler:   u64              // +32 fn(args_ptr=rdi, args_end=rsi, tok_ptr=rdx, tok_len=rcx) -> rax
    req_caps:  u64              // +40 required TCAP_* bitmask
    flags:     u32              // +48 CMD_FLAG_*
    _pad0:     u32              // +52
end
assert CmdDesc.SIZE == 56
assert CmdDesc.handler == 32
assert CmdDesc.req_caps == 40

struct CmdTableRef
    descs: u64                  // +0  pointer to CmdDesc[count]
    count: u64                  // +8
end
assert CmdTableRef.SIZE == 16

struct CmdRegistry
    tables_ptr: u64             // +0  pointer to CmdTableRef[table_cap]
    table_cnt:  u32             // +8
    table_cap:  u32             // +12
end
assert CmdRegistry.SIZE == 16

if_arch x86_64
    contract cmd_handler_cb
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6464
        stack_net 0
    end
    contract cmd_reg_init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract cmd_reg_add
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract _cstr_eq_span
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _alias_match
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract cmd_lookup
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract cmd_dispatch
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 6512
        stack_net 0
    end
    contract cmd_format_help_line
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract cmd_complete_list
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
end

region text
if_arch x86_64
    // cmd_reg_init(reg=rdi, refs_buf=rsi, cap=rdx)
    cmd_reg_init:
        mov qword [rdi + CmdRegistry.tables_ptr], rsi
        mov dword [rdi + CmdRegistry.table_cnt], 0
        mov dword [rdi + CmdRegistry.table_cap], edx
        ret

    // cmd_reg_add(reg=rdi, descs=rsi, count=rdx) -> rax (1=ok, 0=full)
    cmd_reg_add:
        mov ecx, dword [rdi + CmdRegistry.table_cnt]
        cmp ecx, dword [rdi + CmdRegistry.table_cap]
        jae .full
        mov r8, qword [rdi + CmdRegistry.tables_ptr]
        imul r9, rcx, CmdTableRef.SIZE
        mov qword [r8 + r9 + CmdTableRef.descs], rsi
        mov qword [r8 + r9 + CmdTableRef.count], rdx
        inc ecx
        mov dword [rdi + CmdRegistry.table_cnt], ecx
        mov eax, 1
        ret
    .full:
        xor eax, eax
        ret

    // _cstr_eq_span(cstr=rdi, ptr=rsi, len=rdx) -> rax (1/0)
    _cstr_eq_span:
        xor ecx, ecx
    .lp:
        cmp rcx, rdx
        jae .chk_end
        movzx eax, byte [rdi + rcx]
        test al, al
        jz .no
        cmp al, byte [rsi + rcx]
        jne .no
        inc rcx
        jmp .lp
    .chk_end:
        cmp byte [rdi + rcx], 0
        jne .no
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // _alias_match(aliases_cstr=rdi, tok_ptr=rsi, tok_len=rdx) -> rax (1/0)
    // Checks comma-separated alias list (e.g. "c,cont").
    _alias_match:
        test rdi, rdi
        jz .no
        mov r8, rdi
    .next_al:
        cmp byte [r8], 0
        je .no
        // Find end of current alias (',' or NUL)
        mov r9, r8
    .scan:
        movzx eax, byte [r9]
        test al, al
        jz .cmp_al
        cmp al, ','
        je .cmp_al
        inc r9
        jmp .scan
    .cmp_al:
        mov r10, r9
        sub r10, r8
        cmp r10, rdx
        jne .adv
        xor ecx, ecx
    .ch_lp:
        cmp rcx, rdx
        jae .yes
        movzx eax, byte [r8 + rcx]
        cmp al, byte [rsi + rcx]
        jne .adv
        inc rcx
        jmp .ch_lp
    .adv:
        cmp byte [r9], 0
        je .no
        lea r8, [r9 + 1]
        jmp .next_al
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // cmd_lookup(reg=rdi, tok_ptr=rsi, tok_len=rdx) -> rax (CmdDesc* or 0)
    cmd_lookup:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32                     // [rsp+0]=ent_idx, [rsp+8]=ent_cnt, [rsp+16]=cur_desc
        mov rbx, rdi                    // reg
        mov r12, rsi                    // tok_ptr
        mov r13, rdx                    // tok_len
        xor r14d, r14d                  // table index
    .tbl_lp:
        cmp r14d, dword [rbx + CmdRegistry.table_cnt]
        jae .not_found
        mov rax, qword [rbx + CmdRegistry.tables_ptr]
        imul rcx, r14, CmdTableRef.SIZE
        mov r15, qword [rax + rcx + CmdTableRef.descs]
        mov rax, qword [rax + rcx + CmdTableRef.count]
        mov qword [rsp + 8], rax        // ent_cnt
        mov qword [rsp + 0], 0          // ent_idx = 0
    .ent_lp:
        mov rax, qword [rsp + 0]
        cmp rax, qword [rsp + 8]
        jae .tbl_nx
        imul rcx, rax, CmdDesc.SIZE
        lea r9, [r15 + rcx]             // CmdDesc*
        mov qword [rsp + 16], r9
        // Check prefix flag first (e.g. "x/")
        test dword [r9 + CmdDesc.flags], CMD_FLAG_PREFIX
        jz .exact
        mov rdi, qword [r9 + CmdDesc.name_ptr]
        xor ecx, ecx
    .pfx_lp:
        movzx eax, byte [rdi + rcx]
        test al, al
        jz .found
        cmp rcx, r13
        jae .ent_nx
        cmp al, byte [r12 + rcx]
        jne .ent_nx
        inc rcx
        jmp .pfx_lp
    .exact:
        mov rdi, qword [r9 + CmdDesc.name_ptr]
        mov rsi, r12
        mov rdx, r13
        call _cstr_eq_span
        test eax, eax
        jnz .found
        mov r9, qword [rsp + 16]
        mov rdi, qword [r9 + CmdDesc.alias_ptr]
        mov rsi, r12
        mov rdx, r13
        call _alias_match
        test eax, eax
        jnz .found
    .ent_nx:
        inc qword [rsp + 0]
        jmp .ent_lp
    .tbl_nx:
        inc r14d
        jmp .tbl_lp
    .found:
        mov rax, qword [rsp + 16]
        jmp .out
    .not_found:
        xor eax, eax
    .out:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // cmd_dispatch(reg=rdi, tok_ptr=rsi, tok_len=rdx, args_ptr=rcx, args_end=r8, cur_caps=r9)
    //   -> (rax=status, rdx=missing_caps_if_NOCAP)
    cmd_dispatch:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rsi                    // tok_ptr
        mov r13, rdx                    // tok_len
        mov r14, rcx                    // args_ptr
        mov r15, r8                     // args_end
        mov rbx, r9                     // cur_caps
        call cmd_lookup
        test rax, rax
        jz .unknown
        mov r8, qword [rax + CmdDesc.req_caps]
        mov rdx, rbx
        not rdx
        and rdx, r8                     // missing = req_caps & ~cur_caps
        test rdx, rdx
        jnz .nocap
        mov r10, qword [rax + CmdDesc.handler]
        mov rdi, r14
        mov rsi, r15
        mov rdx, r12
        mov rcx, r13
        call r10                        // advise:contract cmd_handler_cb
        xor edx, edx
        jmp .out
    .unknown:
        mov eax, CMD_DISPATCH_UNKNOWN
        xor edx, edx
        jmp .out
    .nocap:
        mov eax, CMD_DISPATCH_NOCAP
    .out:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // cmd_format_help_line(desc=rdi, out_buf=rsi, out_cap=rdx) -> rax (bytes written)
    // Formats: "  <name>[|<aliases>] [<args>] - <help>\n"
    cmd_format_help_line:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rdx                    // cap
        xor eax, eax                    // pos = 0

        // "  "
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], ' '
        inc rax
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], ' '
        inc rax

        // name
        mov r8, qword [rbx + CmdDesc.name_ptr]
    .cp_name:
        movzx ecx, byte [r8]
        test cl, cl
        jz .chk_al
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], cl
        inc rax
        inc r8
        jmp .cp_name

    .chk_al:
        mov r8, qword [rbx + CmdDesc.alias_ptr]
        test r8, r8
        jz .chk_args
        cmp byte [r8], 0
        je .chk_args
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], '|'
        inc rax
    .cp_al:
        movzx ecx, byte [r8]
        test cl, cl
        jz .chk_args
        cmp cl, ','
        jne .al_ch
        mov cl, '|'
    .al_ch:
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], cl
        inc rax
        inc r8
        jmp .cp_al

    .chk_args:
        mov r8, qword [rbx + CmdDesc.args_ptr]
        test r8, r8
        jz .sep
        cmp byte [r8], 0
        je .sep
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], ' '
        inc rax
    .cp_args:
        movzx ecx, byte [r8]
        test cl, cl
        jz .sep
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], cl
        inc rax
        inc r8
        jmp .cp_args

    .sep:
        // Pad with spaces up to column 30 (min 2 spaces)
        mov r9d, 30
        lea r10, [rax + 2]
        cmp r10, r9
        jbe .pad_lp
        mov r9, r10
    .pad_lp:
        cmp rax, r9
        jae .cp_help_start
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], ' '
        inc rax
        jmp .pad_lp

    .cp_help_start:
        mov r8, qword [rbx + CmdDesc.help_ptr]
        test r8, r8
        jz .nl
    .cp_help:
        movzx ecx, byte [r8]
        test cl, cl
        jz .nl
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], cl
        inc rax
        inc r8
        jmp .cp_help

    .nl:
        cmp rax, r12
        jae .done
        mov byte [rsi + rax], 10
        inc rax
    .done:
        pop r12
        pop rbx
        ret

    // cmd_complete_list(names_arr=rdi, pfx_ptr=rsi, pfx_len=rdx, out_buf=rcx, out_cap=r8) -> rax (match_count)
    // Writes space-separated matching C-strings from NULL-terminated names_arr[] into out_buf (NUL-terminated).
    cmd_complete_list:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                    // names_arr
        mov r12, rsi                    // pfx_ptr
        mov r13, rdx                    // pfx_len
        mov r14, rcx                    // out_buf
        mov r15, r8                     // out_cap
        xor r9d, r9d                    // out_pos = 0
        xor r10d, r10d                  // match_count = 0
        test r15, r15
        jz .cl_ret
        dec r15                         // reserve 1 byte for NUL
    .cl_lp:
        mov r8, qword [rbx]
        test r8, r8
        jz .cl_term
        add rbx, 8
        // Prefix match r8 against [r12..r12+r13)
        xor ecx, ecx
    .cl_cmp:
        cmp rcx, r13
        jae .cl_hit
        movzx eax, byte [r8 + rcx]
        test al, al
        jz .cl_lp
        cmp al, byte [r12 + rcx]
        jne .cl_lp
        inc rcx
        jmp .cl_cmp
    .cl_hit:
        test r10d, r10d
        jz .cl_cp
        cmp r9, r15
        jae .cl_inc
        mov byte [r14 + r9], ' '
        inc r9
    .cl_cp:
        movzx eax, byte [r8]
        test al, al
        jz .cl_inc
        cmp r9, r15
        jae .cl_inc
        mov byte [r14 + r9], al
        inc r9
        inc r8
        jmp .cl_cp
    .cl_inc:
        inc r10d
        jmp .cl_lp
    .cl_term:
        mov byte [r14 + r9], 0
    .cl_ret:
        mov rax, r10
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
