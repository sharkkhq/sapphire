// tools/defogger/target/common/dispatch.asm — Pure common target vtable dispatch & description helpers (no OS calls)
// Dependencies: tools/defogger/target/common/types.asm
// Regions: text

import "defogger/target/common/types.asm" as t

if_arch x86
    bits 64
end

if_arch x86_64
    contract tgt_describe
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract tgt_caps
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract tgt_stop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1632
        stack_net 0
    end
    contract tgt_resume
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1632
        stack_net 0
    end
    contract tgt_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1632
        stack_net 0
    end
    contract tgt_read_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract tgt_write_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract tgt_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract tgt_write_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 672
        stack_net 0
    end
    contract tgt_break_set
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract tgt_break_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract tgt_watch_set
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
    contract tgt_watch_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
    contract tgt_threads_list
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract tgt_thread_select
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract tgt_detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 352
        stack_net 0
    end
    contract tgt_kill
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
    contract tgt_find_reg_by_name
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, r10, r11, flags
        stack_max 16
        stack_net 0
    end
    contract tgt_read_pc
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract tgt_read_sp
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
end

region text
if_arch x86_64
    // tgt_describe(handle=rdi, out_desc=rsi) -> rax (TERR_*)
    tgt_describe:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.describe]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_describe
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_caps(handle=rdi) -> rax (TCAP_*)
    tgt_caps:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .none
        mov r8, qword [rax + t.TargetOps.caps]
        test r8, r8
        jz .none
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_caps
        ret
    .none:
        xor eax, eax
        ret

    // tgt_stop(handle=rdi, out_stop=rsi) -> rax (TERR_*)
    tgt_stop:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.stop]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_stop
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_resume(handle=rdi, out_stop=rsi) -> rax (TERR_*)
    tgt_resume:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.resume]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_resume
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_step(handle=rdi, out_stop=rsi) -> rax (TERR_*)
    tgt_step:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.step]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_step
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_read_reg(handle=rdi, reg_idx=rsi, out_val=rdx) -> rax (TERR_*)
    tgt_read_reg:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.read_reg]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_read_reg
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_write_reg(handle=rdi, reg_idx=rsi, val=rdx) -> rax (TERR_*)
    tgt_write_reg:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.write_reg]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_write_reg
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_read_mem(handle=rdi, addr=rsi, buf=rdx, len=rcx) -> (rax=n_or_neg_terr, rdx=fault)
    tgt_read_mem:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.read_mem]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_read_mem
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        xor edx, edx
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        xor edx, edx
        ret

    // tgt_write_mem(handle=rdi, addr=rsi, buf=rdx, len=rcx) -> rax (n_or_neg_terr)
    tgt_write_mem:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.write_mem]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_write_mem
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_break_set(handle=rdi, kind=rsi, addr=rdx, out_id=rcx) -> rax (TERR_*)
    tgt_break_set:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.break_set]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_break_set
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_break_clear(handle=rdi, bp_id=rsi) -> rax (TERR_*)
    tgt_break_clear:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.break_clear]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_break_clear
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_watch_set(handle=rdi, kind=rsi, addr=rdx, len=rcx, out_id=r8) -> rax (TERR_*)
    tgt_watch_set:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r9, qword [rax + t.TargetOps.watch_set]
        test r9, r9
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r9                         // advise:contract t.op_watch_set
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_watch_clear(handle=rdi, wp_id=rsi) -> rax (TERR_*)
    tgt_watch_clear:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.watch_clear]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_watch_clear
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_threads_list(handle=rdi, out_tids=rsi, max_tids=rdx, out_cur=rcx) -> rax (cnt_or_neg_terr)
    tgt_threads_list:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.threads_list]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_threads_list
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_thread_select(handle=rdi, tid=rsi) -> rax (TERR_*)
    tgt_thread_select:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.thread_select]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_thread_select
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_detach(handle=rdi) -> rax (TERR_*)
    tgt_detach:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.detach]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_detach
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_kill(handle=rdi) -> rax (TERR_*)
    tgt_kill:
        mov rax, qword [rdi + t.TargetHandle.ops]
        test rax, rax
        jz .no_tgt
        mov r8, qword [rax + t.TargetOps.kill]
        test r8, r8
        jz .unsup
        mov rdi, qword [rdi + t.TargetHandle.self]
        call r8                         // advise:contract t.op_kill
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // tgt_find_reg_by_name(desc=rdi, name_ptr=rsi, name_len=rdx) -> rax (reg_idx or -1)
    // Case-insensitive ASCII match against TargetDesc.regs_ptr[0..reg_count-1].
    tgt_find_reg_by_name:
        mov r8d, dword [rdi + t.TargetDesc.reg_count]
        mov r9, qword [rdi + t.TargetDesc.regs_ptr]
        test r9, r9
        jz .not_found
        xor eax, eax
    .lp:
        cmp eax, r8d
        jae .not_found
        imul rcx, rax, t.TargetRegDesc.SIZE
        cmp dword [r9 + rcx + t.TargetRegDesc.name_len], edx
        jne .nx
        mov r10, qword [r9 + rcx + t.TargetRegDesc.name_ptr]
        xor ecx, ecx
    .cmp_lp:
        cmp rcx, rdx
        jae .found
        movzx r11d, byte [r10 + rcx]
        cmp r11b, 'A'
        jb .c1_ok
        cmp r11b, 'Z'
        ja .c1_ok
        add r11b, 32
    .c1_ok:
        push rax
        movzx eax, byte [rsi + rcx]
        cmp al, 'A'
        jb .c2_ok
        cmp al, 'Z'
        ja .c2_ok
        add al, 32
    .c2_ok:
        cmp r11b, al
        pop rax
        jne .nx
        inc rcx
        jmp .cmp_lp
    .nx:
        inc eax
        jmp .lp
    .found:
        ret
    .not_found:
        mov rax, -1
        ret

    // tgt_read_pc(handle=rdi, out_pc=rsi) -> rax (TERR_*)
    tgt_read_pc:
        push rbx
        push r12
        sub rsp, 72                     // [rsp+0..63]=TargetDesc
        mov rbx, rdi
        mov r12, rsi
        mov rsi, rsp
        call tgt_describe
        test rax, rax
        js .out
        mov esi, dword [rsp + t.TargetDesc.pc_reg_idx]
        cmp esi, t.TREG_IDX_NONE
        je .unavail
        mov rdi, rbx
        mov rdx, r12
        call tgt_read_reg
        jmp .out
    .unavail:
        mov rax, t.TERR_UNAVAIL
    .out:
        add rsp, 72
        pop r12
        pop rbx
        ret

    // tgt_read_sp(handle=rdi, out_sp=rsi) -> rax (TERR_*)
    tgt_read_sp:
        push rbx
        push r12
        sub rsp, 72                     // [rsp+0..63]=TargetDesc
        mov rbx, rdi
        mov r12, rsi
        mov rsi, rsp
        call tgt_describe
        test rax, rax
        js .out
        mov esi, dword [rsp + t.TargetDesc.sp_reg_idx]
        cmp esi, t.TREG_IDX_NONE
        je .unavail
        mov rdi, rbx
        mov rdx, r12
        call tgt_read_reg
        jmp .out
    .unavail:
        mov rax, t.TERR_UNAVAIL
    .out:
        add rsp, 72
        pop r12
        pop rbx
        ret
end
end
