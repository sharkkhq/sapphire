// tools/defogger/target/common/adapter_native.asm — Common target adapter for Linux x86-64 ptrace
// Dependencies: tools/defogger/api/types.asm, tools/defogger/target/common/types.asm,
//               tools/defogger/target/linux/{abi/ptrace_x64,ptrace,memory,breakpoints}.asm
// Regions: text, rodata

import "defogger/api/types.asm" as kapi
import "defogger/target/common/types.asm" as t
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt

if_arch x86
    bits 64
end

NATIVE_REG_COUNT = 18

if_arch x86_64
    contract native_init_ops
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract native_describe
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract native_caps
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract native_stop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract native_resume
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6432
        stack_net 0
    end
    contract native_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6392
        stack_net 0
    end
    contract native_read_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 544
        stack_net 0
    end
    contract native_write_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
    contract native_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract native_write_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract native_break_set
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract native_break_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract native_watch_set
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 544
        stack_net 0
    end
    contract native_watch_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract native_threads_list
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract native_thread_select
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract native_detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract native_kill
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
end

region rodata
    s_native_name: byte "native-linux-x86_64", 0
    s_nr_rax:    byte "rax"
    s_nr_rbx:    byte "rbx"
    s_nr_rcx:    byte "rcx"
    s_nr_rdx:    byte "rdx"
    s_nr_rsi:    byte "rsi"
    s_nr_rdi:    byte "rdi"
    s_nr_rbp:    byte "rbp"
    s_nr_rsp:    byte "rsp"
    s_nr_r8:     byte "r8"
    s_nr_r9:     byte "r9"
    s_nr_r10:    byte "r10"
    s_nr_r11:    byte "r11"
    s_nr_r12:    byte "r12"
    s_nr_r13:    byte "r13"
    s_nr_r14:    byte "r14"
    s_nr_r15:    byte "r15"
    s_nr_rip:    byte "rip"
    s_nr_rflags: byte "rflags"

    align 8
    // 18 x TargetRegDesc (32 bytes each)
    native_reg_descs:
        qword s_nr_rax
        dword 3, 64, 0, t.TREG_FLAG_GP, pt.UserRegsX64.rax, 0
        qword s_nr_rbx
        dword 3, 64, 1, t.TREG_FLAG_GP, pt.UserRegsX64.rbx, 0
        qword s_nr_rcx
        dword 3, 64, 2, t.TREG_FLAG_GP, pt.UserRegsX64.rcx, 0
        qword s_nr_rdx
        dword 3, 64, 3, t.TREG_FLAG_GP, pt.UserRegsX64.rdx, 0
        qword s_nr_rsi
        dword 3, 64, 4, t.TREG_FLAG_GP, pt.UserRegsX64.rsi, 0
        qword s_nr_rdi
        dword 3, 64, 5, t.TREG_FLAG_GP, pt.UserRegsX64.rdi, 0
        qword s_nr_rbp
        dword 3, 64, 6, t.TREG_FLAG_GP, pt.UserRegsX64.rbp, 0
        qword s_nr_rsp
        dword 3, 64, 7, t.TREG_FLAG_GP | t.TREG_FLAG_SP, pt.UserRegsX64.rsp, 0
        qword s_nr_r8
        dword 2, 64, 8, t.TREG_FLAG_GP, pt.UserRegsX64.r8, 0
        qword s_nr_r9
        dword 2, 64, 9, t.TREG_FLAG_GP, pt.UserRegsX64.r9, 0
        qword s_nr_r10
        dword 3, 64, 10, t.TREG_FLAG_GP, pt.UserRegsX64.r10, 0
        qword s_nr_r11
        dword 3, 64, 11, t.TREG_FLAG_GP, pt.UserRegsX64.r11, 0
        qword s_nr_r12
        dword 3, 64, 12, t.TREG_FLAG_GP, pt.UserRegsX64.r12, 0
        qword s_nr_r13
        dword 3, 64, 13, t.TREG_FLAG_GP, pt.UserRegsX64.r13, 0
        qword s_nr_r14
        dword 3, 64, 14, t.TREG_FLAG_GP, pt.UserRegsX64.r14, 0
        qword s_nr_r15
        dword 3, 64, 15, t.TREG_FLAG_GP, pt.UserRegsX64.r15, 0
        qword s_nr_rip
        dword 3, 64, 16, t.TREG_FLAG_PC, pt.UserRegsX64.rip, 0
        qword s_nr_rflags
        dword 6, 64, 17, t.TREG_FLAG_FLAGS, pt.UserRegsX64.eflags, 0
end

region text
if_arch x86_64
    // native_init_ops(ops=rdi)
    native_init_ops:
        lea rax, [native_describe]
        mov qword [rdi + t.TargetOps.describe], rax
        lea rax, [native_caps]
        mov qword [rdi + t.TargetOps.caps], rax
        lea rax, [native_stop]
        mov qword [rdi + t.TargetOps.stop], rax
        lea rax, [native_resume]
        mov qword [rdi + t.TargetOps.resume], rax
        lea rax, [native_step]
        mov qword [rdi + t.TargetOps.step], rax
        lea rax, [native_read_reg]
        mov qword [rdi + t.TargetOps.read_reg], rax
        lea rax, [native_write_reg]
        mov qword [rdi + t.TargetOps.write_reg], rax
        lea rax, [native_read_mem]
        mov qword [rdi + t.TargetOps.read_mem], rax
        lea rax, [native_write_mem]
        mov qword [rdi + t.TargetOps.write_mem], rax
        lea rax, [native_break_set]
        mov qword [rdi + t.TargetOps.break_set], rax
        lea rax, [native_break_clear]
        mov qword [rdi + t.TargetOps.break_clear], rax
        lea rax, [native_watch_set]
        mov qword [rdi + t.TargetOps.watch_set], rax
        lea rax, [native_watch_clear]
        mov qword [rdi + t.TargetOps.watch_clear], rax
        lea rax, [native_threads_list]
        mov qword [rdi + t.TargetOps.threads_list], rax
        lea rax, [native_thread_select]
        mov qword [rdi + t.TargetOps.thread_select], rax
        lea rax, [native_detach]
        mov qword [rdi + t.TargetOps.detach], rax
        lea rax, [native_kill]
        mov qword [rdi + t.TargetOps.kill], rax
        ret

    // native_caps(ctx=rdi) -> rax (TCAP_*)
    native_caps:
        cmp dword [rdi + kapi.TargetCtx.cleanup_only], 0
        je .normal
        // No breakpoint changes or resumes while a child needs cleanup.
        mov eax, t.TCAP_DETACH | t.TCAP_LAUNCH | t.TCAP_ATTACH
        ret
    .normal:
        mov eax, t.TCAP_SW_BP | t.TCAP_HW_BP | t.TCAP_WATCH_W | t.TCAP_WATCH_R | t.TCAP_WATCH_RW | t.TCAP_STEP | t.TCAP_CONT | t.TCAP_READ_REGS | t.TCAP_WRITE_REGS | t.TCAP_READ_MEM | t.TCAP_WRITE_MEM | t.TCAP_THREADS | t.TCAP_XSTATE | t.TCAP_MAPS | t.TCAP_LAUNCH | t.TCAP_ATTACH | t.TCAP_DETACH | t.TCAP_KILL
        cmp dword [rdi + kapi.TargetCtx.amd_bpext], 0
        je .no_rng
        or rax, t.TCAP_WATCH_RANGE
    .no_rng:
        mov ecx, dword [rdi + kapi.TargetCtx.state]
        cmp ecx, kapi.TARGET_NONE
        je .done
        cmp ecx, kapi.TARGET_EXITED
        je .done
        or rax, t.TCAP_ACTIVE
        cmp ecx, kapi.TARGET_STOPPED
        jne .done
        or rax, t.TCAP_STOPPED
    .done:
        ret

    // native_describe(ctx=rdi, out_desc=rsi) -> rax (TERR_OK)
    native_describe:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        mov dword [r12 + t.TargetDesc.backend], t.TBACKEND_NATIVE
        mov dword [r12 + t.TargetDesc.arch], t.TARCH_X86_64
        mov dword [r12 + t.TargetDesc.ptr_bytes], 8
        mov dword [r12 + t.TargetDesc.priv_level], 3
        mov dword [r12 + t.TargetDesc.hw_bp_slots], 4
        mov dword [r12 + t.TargetDesc.hw_wp_slots], 4
        mov dword [r12 + t.TargetDesc.reg_count], NATIVE_REG_COUNT
        mov dword [r12 + t.TargetDesc.pc_reg_idx], 16
        mov dword [r12 + t.TargetDesc.sp_reg_idx], 7
        mov eax, dword [rbx + kapi.TargetCtx.state]
        mov dword [r12 + t.TargetDesc.state], eax
        lea rax, [native_reg_descs]
        mov qword [r12 + t.TargetDesc.regs_ptr], rax
        lea rax, [s_native_name]
        mov qword [r12 + t.TargetDesc.name_ptr], rax
        mov rdi, rbx
        call native_caps
        mov qword [r12 + t.TargetDesc.caps], rax
        xor eax, eax
        pop r12
        pop rbx
        ret

    // native_stop(ctx=rdi, out_stop=rsi) -> rax (TERR_*)
    native_stop:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // native_resume(ctx=rdi, out_stop=rsi) -> rax (TERR_*)
    native_resume:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        mov rdi, rbx
        call ptc.cont
        test r12, r12
        jz .ok
        mov dword [r12 + t.TargetStopInfo.reason], eax
        mov ecx, dword [rbx + kapi.TargetCtx.stop_sig]
        mov dword [r12 + t.TargetStopInfo.signal], ecx
        mov ecx, dword [rbx + kapi.TargetCtx.stopped_sw_bp]
        test ecx, ecx
        jnz .bp_ok
        mov ecx, dword [rbx + kapi.TargetCtx.stopped_hw_bp]
    .bp_ok:
        mov dword [r12 + t.TargetStopInfo.bp_id], ecx
        mov ecx, dword [rbx + kapi.TargetCtx.pid]
        mov dword [r12 + t.TargetStopInfo.tid], ecx
        mov rcx, qword [rbx + kapi.TargetCtx.last_rip]
        mov qword [r12 + t.TargetStopInfo.pc], rcx
        mov qword [r12 + t.TargetStopInfo.watch_addr], 0
        mov qword [r12 + t.TargetStopInfo.detail], 0
        mov dword [r12 + t.TargetStopInfo.has_watch], 0
    .ok:
        xor eax, eax
        pop r12
        pop rbx
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        pop r12
        pop rbx
        ret

    // native_step(ctx=rdi, out_stop=rsi) -> rax (TERR_*)
    native_step:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        mov rdi, rbx
        call ptc.step_one
        test r12, r12
        jz .ok
        mov dword [r12 + t.TargetStopInfo.reason], eax
        mov ecx, dword [rbx + kapi.TargetCtx.stop_sig]
        mov dword [r12 + t.TargetStopInfo.signal], ecx
        mov ecx, dword [rbx + kapi.TargetCtx.stopped_sw_bp]
        test ecx, ecx
        jnz .bp_ok
        mov ecx, dword [rbx + kapi.TargetCtx.stopped_hw_bp]
    .bp_ok:
        mov dword [r12 + t.TargetStopInfo.bp_id], ecx
        mov ecx, dword [rbx + kapi.TargetCtx.pid]
        mov dword [r12 + t.TargetStopInfo.tid], ecx
        mov rcx, qword [rbx + kapi.TargetCtx.last_rip]
        mov qword [r12 + t.TargetStopInfo.pc], rcx
        mov qword [r12 + t.TargetStopInfo.watch_addr], 0
        mov qword [r12 + t.TargetStopInfo.detail], 0
        mov dword [r12 + t.TargetStopInfo.has_watch], 0
    .ok:
        xor eax, eax
        pop r12
        pop rbx
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        pop r12
        pop rbx
        ret

    // native_read_reg(ctx=rdi, reg_idx=rsi, out_val=rdx) -> rax (TERR_*)
    native_read_reg:
        push rbx
        push r12
        push r13
        sub rsp, 224                    // UserRegsX64 (216B)
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        cmp dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        cmp r12, NATIVE_REG_COUNT
        jae .inval
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, rsp
        call ptc.get_regs
        test rax, rax
        js .io_err
        lea rcx, [native_reg_descs]
        imul rax, r12, t.TargetRegDesc.SIZE
        mov edx, dword [rcx + rax + t.TargetRegDesc.offset]
        mov rax, qword [rsp + rdx]
        mov qword [r13], rax
        xor eax, eax
        jmp .out
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        jmp .out
    .inval:
        mov rax, t.TERR_INVAL
        jmp .out
    .io_err:
        mov rax, t.TERR_IO
    .out:
        add rsp, 224
        pop r13
        pop r12
        pop rbx
        ret

    // native_write_reg(ctx=rdi, reg_idx=rsi, val=rdx) -> rax (TERR_*)
    native_write_reg:
        push rbx
        push r12
        push r13
        sub rsp, 224
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        cmp dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        cmp r12, NATIVE_REG_COUNT
        jae .inval
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, rsp
        call ptc.get_regs
        test rax, rax
        js .io_err
        lea rcx, [native_reg_descs]
        imul rax, r12, t.TargetRegDesc.SIZE
        mov edx, dword [rcx + rax + t.TargetRegDesc.offset]
        mov qword [rsp + rdx], r13
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, rsp
        call ptc.set_regs
        test rax, rax
        js .io_err
        xor eax, eax
        jmp .out
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        jmp .out
    .inval:
        mov rax, t.TERR_INVAL
        jmp .out
    .io_err:
        mov rax, t.TERR_IO
    .out:
        add rsp, 224
        pop r13
        pop r12
        pop rbx
        ret

    // native_read_mem(ctx=rdi, addr=rsi, buf=rdx, len=rcx) -> (rax=n_or_neg_terr, rdx=fault)
    native_read_mem:
        push rbx
        mov rbx, rcx                    // requested len
        cmp dword [rdi + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        mov edi, dword [rdi + kapi.TargetCtx.pid]
        call tmem.read_mem
        test rax, rax
        jnz .chk_part
        xor edx, edx
        test rbx, rbx
        jz .ok
        mov rax, t.TERR_FAULT
        mov edx, 1
        pop rbx
        ret
    .chk_part:
        xor edx, edx
        cmp rax, rbx
        jae .ok
        mov edx, 1                      // partial read -> fault on remainder
    .ok:
        pop rbx
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        xor edx, edx
        pop rbx
        ret

    // native_write_mem(ctx=rdi, addr=rsi, buf=rdx, len=rcx) -> rax (n_or_neg_terr)
    native_write_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32                     // [rsp+0..15]=local iovec, [rsp+16..31]=remote iovec
        mov rbx, rdi
        mov r12, rsi                    // addr
        mov r13, rdx                    // buf
        mov r14, rcx                    // len
        cmp dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        xor r15d, r15d
        test r14, r14
        jz .done
        // Fast path: bulk process_vm_writev(pid, &local, 1, &remote, 1, 0) for writable pages
        cmp r14, 2
        jb .lp
        mov qword [rsp + 0], r13
        mov qword [rsp + 8], r14
        mov qword [rsp + 16], r12
        mov qword [rsp + 24], r14
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        lea rsi, [rsp + 0]
        mov edx, 1
        lea r10, [rsp + 16]
        mov r8d, 1
        xor r9d, r9d
        mov eax, 311                    // SYS_process_vm_writev
        syscall
        test rax, rax
        jle .lp
        mov r15, rax
        cmp r15, r14
        jae .done
    .lp:
        cmp r15, r14
        jae .done
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        lea rsi, [r12 + r15]
        movzx edx, byte [r13 + r15]
        call tmem.poke_byte
        test rdx, rdx
        jz .fault
        inc r15
        jmp .lp
    .done:
        mov rax, r15
        jmp .out
    .fault:
        test r15, r15
        jnz .done
        mov rax, t.TERR_FAULT
        jmp .out
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
    .out:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // native_break_set(ctx=rdi, kind=rsi, addr=rdx, out_id=rcx) -> rax (TERR_*)
    native_break_set:
        push rbx
        mov rbx, rcx
        cmp dword [rdi + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        cmp esi, kapi.BP_SW
        je .sw
        cmp esi, kapi.BP_HW_EXEC
        je .hw
        mov rax, t.TERR_INVAL
        pop rbx
        ret
    .sw:
        mov rsi, rdx
        call bpt.add_sw
        test rdx, rdx
        jz .io_err
        test rbx, rbx
        jz .ok
        mov dword [rbx], eax
        jmp .ok
    .hw:
        mov rsi, rdx
        call bpt.add_hw
        cmp rdx, 1
        jne .hw_fail
        test rbx, rbx
        jz .ok
        mov dword [rbx], eax
    .ok:
        xor eax, eax
        pop rbx
        ret
    .hw_fail:
        cmp rdx, 2
        je .no_slots
        mov rax, t.TERR_IO
        pop rbx
        ret
    .no_slots:
        mov rax, t.TERR_NO_SLOTS
        pop rbx
        ret
    .io_err:
        mov rax, t.TERR_IO
        pop rbx
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        pop rbx
        ret

    // native_break_clear(ctx=rdi, bp_id=rsi) -> rax (TERR_*)
    native_break_clear:
        cmp dword [rdi + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        call bpt.find_by_id
        test rax, rax
        jz .not_found
        cmp byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
        je .not_found
        call bpt.delete_bp
        test rax, rax
        jz .not_found
        xor eax, eax
        ret
    .not_found:
        mov rax, t.TERR_NOT_FOUND
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        ret

    // native_watch_set(ctx=rdi, kind=rsi, addr=rdx, len=rcx, out_id=r8) -> rax (TERR_*)
    native_watch_set:
        push rbx
        mov rbx, r8
        cmp dword [rdi + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        call bpt.add_watch
        test rdx, rdx
        jnz .map_err
        test rbx, rbx
        jz .ok
        mov dword [rbx], eax
    .ok:
        xor eax, eax
        pop rbx
        ret
    .map_err:
        cmp edx, 3
        je .no_slots
        cmp edx, 4
        je .unsup
        cmp edx, 5
        je .io_err
        mov rax, t.TERR_INVAL
        pop rbx
        ret
    .no_slots:
        mov rax, t.TERR_NO_SLOTS
        pop rbx
        ret
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
        pop rbx
        ret
    .io_err:
        mov rax, t.TERR_IO
        pop rbx
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        pop rbx
        ret

    // native_watch_clear(ctx=rdi, wp_id=rsi) -> rax (TERR_*)
    native_watch_clear:
        jmp native_break_clear

    // native_threads_list(ctx=rdi, out_tids=rsi, max_tids=rdx, out_cur=rcx) -> rax (cnt_or_neg_terr)
    native_threads_list:
        cmp dword [rdi + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        test rcx, rcx
        jz .no_cur
        mov eax, dword [rdi + kapi.TargetCtx.pid]
        mov dword [rcx], eax
    .no_cur:
        mov r8, qword [rdi + kapi.TargetCtx.threads]
        xor eax, eax                    // out count
        xor r9d, r9d
    .lp:
        cmp r9d, dword [rdi + kapi.TargetCtx.thread_slots]
        jae .done
        cmp rax, rdx
        jae .done
        imul r10, r9, kapi.ThreadEntry.SIZE
        cmp dword [r8 + r10 + kapi.ThreadEntry.state], kapi.THREAD_FREE
        je .nx
        cmp dword [r8 + r10 + kapi.ThreadEntry.state], kapi.THREAD_NEW
        jae .nx
        mov r11d, dword [r8 + r10 + kapi.ThreadEntry.tid]
        mov dword [rsi + rax * 4], r11d
        inc rax
    .nx:
        inc r9d
        jmp .lp
    .done:
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        ret

    // native_thread_select(ctx=rdi, tid=rsi) -> rax (TERR_*)
    native_thread_select:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .not_st
        call ptc.threads_find
        test rax, rax
        jz .not_found
        mov rdi, rbx
        mov rsi, rax
        call ptc.select_thread
        xor eax, eax
        pop rbx
        ret
    .not_found:
        mov rax, t.TERR_NOT_FOUND
        pop rbx
        ret
    .not_st:
        mov rax, t.TERR_NOT_STOPPED
        pop rbx
        ret

    // native_detach(ctx=rdi) -> rax (TERR_*)
    native_detach:
        call ptc.detach
        test rax, rax
        js .err
        xor eax, eax
        ret
    .err:
        mov rax, t.TERR_IO
        ret

    // native_kill(ctx=rdi) -> rax (TERR_*)
    native_kill:
        call ptc.kill_target
        test rax, rax
        js .err
        xor eax, eax
        ret
    .err:
        mov rax, t.TERR_IO
        ret
end
end
