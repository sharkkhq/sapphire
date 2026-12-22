// tools/defogger/target/linux/ptrace.asm — Linux x86-64 ptrace target lifecycle, wait4 decoding, stepping, regs
// Dependencies: std/abi/linux.asm, std/os/linux.asm, tools/defogger/api/types.asm,
//               tools/defogger/core/effects.asm, tools/defogger/target/linux/abi/ptrace_x64.asm,
//               tools/defogger/platform/linux/sys.asm, tools/defogger/platform/linux/io.asm,
//               tools/defogger/target/linux/breakpoints.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "defogger/api/types.asm" as kapi
import "defogger/core/effects.asm" as eff
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/core/decode_hook.asm" as dec
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/trace_actions.asm" as tact
import "defogger/core/compat32.asm" as c32
import "defogger/target/kfd/signal.asm" as kfdsig

if_arch x86
    bits 64
end

if_arch x86_64
    contract get_regs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract set_regs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract threads_init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract threads_find
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract select_thread
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, r8, flags
        stack_max 16
        stack_net 0
    end
    contract threads_add
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 8
        stack_net 0
    end
    contract threads_remove
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract check_rwatch_exact
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 736
        stack_net 0
    end
    contract eval_bp_cond
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1440
        stack_net 0
    end
    contract _release_child
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 152
        stack_net 0
    end
    contract _private_image
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract _take_child
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract _collect_clone
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 376
        stack_net 0
    end
    contract _own_stop
        inputs rdi, rsi
        outputs rax
        clobbers abi.volatile_gp, flags
        stack_max 48
        stack_net 0
    end
    contract stop_all_other_threads
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 672
        stack_net 0
    end
    contract launch
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 560
        stack_net 0
    end
    contract detach_attached
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract signal_cleanup
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 736
        stack_net 0
    end
    contract kill_target
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract _profile_exit
        inputs rdi, rsi
        outputs none
        clobbers abi.volatile_gp, flags
        stack_max 80
        stack_net 0
    end
    contract wait_and_decode
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6208
        stack_net 0
    end
    contract step_one
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6240
        stack_net 0
    end
    contract cont
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6280
        stack_net 0
    end
    contract print_regs
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 536
        stack_net 0
    end
    contract bp_hit_decide
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 832
        stack_net 0
    end
end

region text
emit c32.text
if_arch x86_64
    // get_regs(pid=rdi, regs_buf=rsi) -> rax=0_or_neg_errno
    // Handles both 64-bit user_regs_struct (216B) and i386 compat
    // user_regs_struct32 (68B / cs==0x23), unpacking into canonical UserRegsX64.
    get_regs:
        sub rsp, 256            // [0..15]=iov, [16..231]=temp regs, [232]=out_buf
        mov qword [rsp + 0], rsp
        add qword [rsp + 0], 16
        mov qword [rsp + 8], pt.UserRegsX64.SIZE
        mov qword [rsp + 232], rsi
        mov rsi, rdi            // pid
        mov edi, pt.PTRACE_GETREGSET
        mov edx, pt.NT_PRSTATUS
        lea rcx, [rsp + 0]
        call psys.ptrace
        test rax, rax
        js .gr_out
        mov r9, qword [rsp + 232]
        mov r8, qword [rsp + 8]
        cmp r8, c32.USER_REGS32_SIZE
        je .gr_unpack32
        cmp qword [rsp + 16 + pt.UserRegsX64.cs], c32.COMPAT32_CS
        je .gr_norm64
        mov rdi, r9
        lea rsi, [rsp + 16]
        mov edx, pt.UserRegsX64.SIZE
        call mem.copy
        xor eax, eax
        jmp .gr_out
    .gr_unpack32:
        lea rdi, [rsp + 16]
        mov rsi, r9
        call c32.unpack32
        xor eax, eax
        jmp .gr_out
    .gr_norm64:
        lea rdi, [rsp + 16]
        mov rsi, r9
        call c32.normalize64
        xor eax, eax
    .gr_out:
        add rsp, 256
        ret

    // set_regs(pid=rdi, regs_buf=rsi) -> rax=0_or_neg_errno
    // Probes active NT_PRSTATUS regset width when cs==0x23 so both 68B i386 regset and 216B x64 regset kernels stay exact.
    set_regs:
        sub rsp, 288            // [0..15]=iov, [16..231]=probe/regs32, [240]=pid, [248]=regs_buf
        mov qword [rsp + 240], rdi
        mov qword [rsp + 248], rsi
        cmp qword [rsi + pt.UserRegsX64.cs], c32.COMPAT32_CS
        jne .sr_64
        // Probe kernel NT_PRSTATUS regset size before writing
        lea rax, [rsp + 16]
        mov qword [rsp + 0], rax
        mov qword [rsp + 8], pt.UserRegsX64.SIZE
        mov rsi, rdi
        mov edi, pt.PTRACE_GETREGSET
        mov edx, pt.NT_PRSTATUS
        lea rcx, [rsp + 0]
        call psys.ptrace
        test rax, rax
        js .sr_out
        cmp qword [rsp + 8], c32.USER_REGS32_SIZE
        jne .sr_64_reload
        mov rdi, qword [rsp + 248]
        lea rsi, [rsp + 16]
        call c32.pack32
        lea rax, [rsp + 16]
        mov qword [rsp + 0], rax
        mov qword [rsp + 8], c32.USER_REGS32_SIZE
        mov rsi, qword [rsp + 240]
        mov edi, pt.PTRACE_SETREGSET
        mov edx, pt.NT_PRSTATUS
        lea rcx, [rsp + 0]
        call psys.ptrace
        jmp .sr_out
    .sr_64_reload:
        mov rdi, qword [rsp + 240]
        mov rsi, qword [rsp + 248]
    .sr_64:
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], pt.UserRegsX64.SIZE
        mov rsi, rdi
        mov edi, pt.PTRACE_SETREGSET
        mov edx, pt.NT_PRSTATUS
        lea rcx, [rsp + 0]
        call psys.ptrace
    .sr_out:
        add rsp, 288
        ret

    // threads_init(ctx=rdi, first_tid=rsi, rip=rdx)
    threads_init:
        mov rax, qword [rdi + kapi.TargetCtx.threads]
        test rax, rax
        jz .ti_done
        mov dword [rax + kapi.ThreadEntry.tid], esi
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        mov dword [rax + kapi.ThreadEntry.pending_sig], 0
        mov dword [rax + kapi.ThreadEntry.stopped_bp], 0
        mov qword [rax + kapi.ThreadEntry.last_rip], rdx
        mov dword [rax + rsi * 4 + kapi.ThreadTable.by_tid], 0
        mov dword [rdi + kapi.TargetCtx.tgid], esi
        mov dword [rdi + kapi.TargetCtx.pid], esi
        mov dword [rdi + kapi.TargetCtx.thread_cnt], 1
        mov dword [rdi + kapi.TargetCtx.thread_slots], 1
        mov dword [rdi + kapi.TargetCtx.cleanup_only], 0
    .ti_done:
        ret

    // threads_find(ctx=rdi, tid=rsi) -> rax=ThreadEntry*_or_0
    threads_find:
        mov r8, qword [rdi + kapi.TargetCtx.threads]
        test r8, r8
        jz .tf_no
        // Validate the indexed slot against both TID and state; stale
        // mappings after reuse or exec need no full-table clear.
        cmp rsi, kapi.LINUX_TID_LIMIT
        jae .tf_no
        mov ecx, dword [r8 + rsi * 4 + kapi.ThreadTable.by_tid]
        cmp ecx, dword [rdi + kapi.TargetCtx.thread_slots]
        jae .tf_no
        imul rdx, rcx, kapi.ThreadEntry.SIZE
        lea rax, [r8 + rdx]
        cmp dword [rax + kapi.ThreadEntry.state], kapi.THREAD_FREE
        je .tf_no
        cmp dword [rax + kapi.ThreadEntry.tid], esi
        je .tf_ret
    .tf_no:
        xor eax, eax
    .tf_ret:
        ret

    // Preserve the outgoing signal before changing which thread owns
    // TargetCtx.pending_sig. The command and native adapter share this path.
    select_thread:
        push rsi
        mov esi, dword [rdi + kapi.TargetCtx.pid]
        call threads_find
        pop rsi
        test rax, rax
        jz .load
        mov ecx, dword [rdi + kapi.TargetCtx.pending_sig]
        mov dword [rax + kapi.ThreadEntry.pending_sig], ecx
        mov ecx, dword [rdi + kapi.TargetCtx.stopped_sw_bp]
        or ecx, dword [rdi + kapi.TargetCtx.stopped_hw_bp]
        mov dword [rax + kapi.ThreadEntry.stopped_bp], ecx
    .load:
        mov eax, dword [rsi + kapi.ThreadEntry.tid]
        mov dword [rdi + kapi.TargetCtx.pid], eax
        mov eax, dword [rsi + kapi.ThreadEntry.pending_sig]
        mov dword [rdi + kapi.TargetCtx.pending_sig], eax
        mov rax, qword [rsi + kapi.ThreadEntry.last_rip]
        mov qword [rdi + kapi.TargetCtx.last_rip], rax
        mov dword [rdi + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rdi + kapi.TargetCtx.stopped_hw_bp], 0
        mov esi, dword [rsi + kapi.ThreadEntry.stopped_bp]
        call bpt.find_by_id
        test rax, rax
        jz .done
        cmp dword [rax + kapi.BpEntry.kind], kapi.BP_SW
        jne .hw
        mov dword [rdi + kapi.TargetCtx.stopped_sw_bp], esi
        ret
    .hw:
        mov dword [rdi + kapi.TargetCtx.stopped_hw_bp], esi
    .done:
        ret

    // threads_add(ctx=rdi, tid=rsi) -> rax=ThreadEntry*_or_0
    threads_add:
        cmp rsi, kapi.LINUX_TID_LIMIT
        jae .ta_no
        call threads_find
        test rax, rax
        jnz .ta_ret
        mov r8, qword [rdi + kapi.TargetCtx.threads]
        test r8, r8
        jz .ta_no
        mov ecx, dword [rdi + kapi.TargetCtx.thread_cnt]
        cmp ecx, dword [rdi + kapi.TargetCtx.thread_slots]
        je .ta_grow
        xor ecx, ecx
    .ta_lp:
        cmp ecx, dword [rdi + kapi.TargetCtx.thread_slots]
        jae .ta_grow
        imul rdx, rcx, kapi.ThreadEntry.SIZE
        lea rax, [r8 + rdx]
        cmp dword [rax + kapi.ThreadEntry.state], kapi.THREAD_FREE
        je .ta_use
        inc ecx
        jmp .ta_lp
    .ta_grow:
        cmp ecx, kapi.LINUX_TID_LIMIT
        jae .ta_no
        inc dword [rdi + kapi.TargetCtx.thread_slots]
        imul rdx, rcx, kapi.ThreadEntry.SIZE
        lea rax, [r8 + rdx]
    .ta_use:
        mov dword [r8 + rsi * 4 + kapi.ThreadTable.by_tid], ecx
        mov dword [rax + kapi.ThreadEntry.tid], esi
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        mov dword [rax + kapi.ThreadEntry.pending_sig], 0
        mov dword [rax + kapi.ThreadEntry.stopped_bp], 0
        mov qword [rax + kapi.ThreadEntry.last_rip], 0
        inc dword [rdi + kapi.TargetCtx.thread_cnt]
        ret
    .ta_no:
        xor eax, eax
    .ta_ret:
        ret

    // threads_remove(ctx=rdi, tid=rsi)
    threads_remove:
        push rbx
        push r12
        sub rsp, 8
        mov rbx, rdi
        mov r12, rsi
        call bpt.close_perf_for_tid
        mov rdi, rbx
        mov rsi, r12
        call _profile_exit
        mov rdi, rbx
        mov rsi, r12
        call threads_find
        test rax, rax
        jz .tr_ret
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_FREE
        mov dword [rax + kapi.ThreadEntry.tid], 0
        dec dword [rbx + kapi.TargetCtx.thread_cnt]
    .tr_ret:
        add rsp, 8
        pop r12
        pop rbx
        ret

    // check_rwatch_exact(tid=rdi, regs_ptr=rsi, watch_addr=rdx, watch_len=rcx) -> rax (1=read, 0=write-only)
    check_rwatch_exact:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 160            // [rsp+0..15]=code_buf, [rsp+16..143]=gp16[16], [rsp+144]=watch_len
        mov r12d, edi           // tid
        mov r13, rsi            // regs_ptr
        mov r14, rdx            // watch_addr
        mov qword [rsp + 144], rcx // watch_len
        mov r15, qword [r13 + pt.UserRegsX64.rip] // trap_rip

        // Compute window [start, trap_rip) of up to 15 bytes
        mov ebx, 15
        cmp r15, 15
        jae .crw_len_ok
        mov rbx, r15
    .crw_len_ok:
        test rbx, rbx
        jz .crw_read
        mov rsi, r15
        sub rsi, rbx            // start = trap_rip - len
        mov edi, r12d
        mov rdx, rsp
        mov rcx, rbx
        call tmem.read_mem
        cmp rax, rbx
        je .crw_have_code
        // Page boundary fallback: start at page start of trap_rip
        mov rsi, r15
        and rsi, -4096
        mov rbx, r15
        sub rbx, rsi
        test rbx, rbx
        jz .crw_read
        cmp rbx, 15
        jbe .crw_p_ok
        mov ebx, 15
        mov rsi, r15
        sub rsi, 15
    .crw_p_ok:
        mov edi, r12d
        mov rdx, rsp
        mov rcx, rbx
        call tmem.read_mem
        cmp rax, rbx
        jne .crw_read

    .crw_have_code:
        // Pack gp16 in x86 encoding order: RAX,RCX,RDX,RBX,RSP,RBP,RSI,RDI,R8..R15
        mov rax, qword [r13 + pt.UserRegsX64.rax]
        mov qword [rsp + 16 + 0 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.rcx]
        mov qword [rsp + 16 + 1 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.rdx]
        mov qword [rsp + 16 + 2 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.rbx]
        mov qword [rsp + 16 + 3 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.rsp]
        mov qword [rsp + 16 + 4 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.rbp]
        mov qword [rsp + 16 + 5 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.rsi]
        mov qword [rsp + 16 + 6 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.rdi]
        mov qword [rsp + 16 + 7 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r8]
        mov qword [rsp + 16 + 8 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r9]
        mov qword [rsp + 16 + 9 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r10]
        mov qword [rsp + 16 + 10 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r11]
        mov qword [rsp + 16 + 11 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r12]
        mov qword [rsp + 16 + 12 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r13]
        mov qword [rsp + 16 + 13 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r14]
        mov qword [rsp + 16 + 14 * 8], rax
        mov rax, qword [r13 + pt.UserRegsX64.r15]
        mov qword [rsp + 16 + 15 * 8], rax

        mov rdi, rsp
        mov rsi, rbx
        mov rdx, r15
        lea rcx, [rsp + 16]
        mov r8, r14
        mov r9, qword [rsp + 144]
        call dec.classify_rwatch_trap
        jmp .crw_out
    .crw_read:
        mov eax, 1
    .crw_out:
        add rsp, 160
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // eval_bp_cond(ctx=rdi, entry=rsi, regs=rdx) -> rax=(1=stop/hit, 0=skip)
    eval_bp_cond:
        movzx eax, byte [rsi + kapi.BpEntry.cond_kind]
        cmp eax, kapi.COND_KSCRIPT
        je .ebc_kscript
        cmp eax, kapi.COND_REG_CMP
        jne .ebc_yes
        movzx ecx, byte [rsi + kapi.BpEntry.cond_reg]
        cmp ecx, 16
        jae .ebc_yes
        lea r8, [.ebc_uoff]
        movzx r9d, word [r8 + rcx * 2]
        mov rcx, qword [rdx + r9]           // reg_val
        mov rdx, qword [rsi + kapi.BpEntry.cond_imm]
        movzx eax, byte [rsi + kapi.BpEntry.cond_op]
        cmp eax, kapi.COND_OP_EQ
        je .ebc_eq
        cmp eax, kapi.COND_OP_NE
        je .ebc_ne
        cmp eax, kapi.COND_OP_LT
        je .ebc_lt
        cmp eax, kapi.COND_OP_LE
        je .ebc_le
        cmp eax, kapi.COND_OP_GT
        je .ebc_gt
        cmp eax, kapi.COND_OP_GE
        je .ebc_ge
        jmp .ebc_yes
    .ebc_kscript:
        mov r8, qword [rdi + kapi.TargetCtx.kscript_eval_cb]
        test r8, r8
        jz .ebc_yes
        mov edi, dword [rsi + kapi.BpEntry.id]
        mov rsi, rdx
        call r8                         // advise:contract kapi.kscript_cond_cb
        ret
    .ebc_eq:
        cmp rcx, rdx
        je .ebc_yes
        xor eax, eax
        ret
    .ebc_ne:
        cmp rcx, rdx
        jne .ebc_yes
        xor eax, eax
        ret
    .ebc_lt:
        cmp rcx, rdx
        jb .ebc_yes
        xor eax, eax
        ret
    .ebc_le:
        cmp rcx, rdx
        jbe .ebc_yes
        xor eax, eax
        ret
    .ebc_gt:
        cmp rcx, rdx
        ja .ebc_yes
        xor eax, eax
        ret
    .ebc_ge:
        cmp rcx, rdx
        jae .ebc_yes
        xor eax, eax
        ret
    .ebc_yes:
        mov eax, 1
        ret
    .ebc_uoff:
        word pt.UserRegsX64.rax, pt.UserRegsX64.rcx, pt.UserRegsX64.rdx, pt.UserRegsX64.rbx
        word pt.UserRegsX64.rsp, pt.UserRegsX64.rbp, pt.UserRegsX64.rsi, pt.UserRegsX64.rdi
        word pt.UserRegsX64.r8,  pt.UserRegsX64.r9,  pt.UserRegsX64.r10, pt.UserRegsX64.r11
        word pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14, pt.UserRegsX64.r15

    // Release only after every inherited patch was checked. Never assign
    // this child our DRs or perf descriptors. Keep its slot on any failure.
    _release_child:
        push rbx
        push r12
        push r13
        push r14
        xor r14d, r14d
        mov rbx, rdi
        mov r12d, esi
        xor r13d, r13d
    .loop:
        cmp r13d, kapi.MAX_BREAKPOINTS
        jae .detach
        imul rsi, r13, kapi.BpEntry.SIZE
        add rsi, qword [rbx + kapi.TargetCtx.bp_table]
        cmp dword [rsi + kapi.BpEntry.kind], kapi.BP_SW
        jne .next
        mov edi, r12d
        call bpt.restore_byte
        test rax, rax
        jns .next
        mov r14, rax
    .next:
        inc r13d
        jmp .loop
    .detach:
        mov rax, r14
        test rax, rax
        js .done
        mov edi, pt.PTRACE_DETACH
        mov esi, r12d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .done
        mov rdi, rbx
        mov esi, r12d
        call threads_remove
        xor eax, eax
    .done:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // Different TGIDs can still share an mm. Compare VM identity when
    // permitted. On restricted hosts use only immutable register arguments
    // of native fork/clone, never a mutable clone3 argument block.
    _private_image:
        push rbx
        sub rsp, 8
        mov ebx, edi
        mov eax, 312                // x86-64 kcmp(parent, child, KCMP_VM, 0, 0)
        mov edx, 1
        xor r10d, r10d
        xor r8d, r8d
        syscall
        test rax, rax
        jns .done
        mov esi, ebx
        mov edi, pt.PTRACE_PEEKUSER
        mov edx, pt.UserRegsX64.cs
        mov rcx, rsp
        call psys.ptrace
        test rax, rax
        js .unknown
        cmp word [rsp], 0x33
        jne .unknown
        mov esi, ebx
        mov edi, pt.PTRACE_PEEKUSER
        mov edx, pt.UserRegsX64.orig_rax
        mov rcx, rsp
        call psys.ptrace
        test rax, rax
        js .unknown
        cmp qword [rsp], pt.SYS_FORK
        je .private
        cmp qword [rsp], sys.SYS_CLONE
        jne .unknown
        mov esi, ebx
        mov edi, pt.PTRACE_PEEKUSER
        mov edx, pt.UserRegsX64.rdi
        mov rcx, rsp
        call psys.ptrace
        test rax, rax
        js .unknown
        test dword [rsp], sys.CLONE_VM
        jnz .unknown
    .private:
        mov eax, 1
        jmp .done
    .unknown:
        xor eax, eax
    .done:
        add rsp, 8
        pop rbx
        ret

    // Return a parked child, zero for an observed exit, or a retryable error.
    _take_child:
        push rbx
        push r12
        sub rsp, 8
        mov rbx, rdi
        mov edi, pt.PTRACE_GETEVENTMSG
        xor edx, edx
        mov rcx, rsp
        call psys.ptrace
        test rax, rax
        js .failed
        mov r12d, dword [rsp]
        test r12d, r12d
        jle .failed
        mov rdi, rbx
        mov esi, r12d
        call threads_find
        test rax, rax
        jnz .out
    .wait:
        mov edi, r12d
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .wait
        test rax, rax
        js .failed
        cmp byte [rsp], 0x7f
        jne .gone
        mov rdi, rbx
        mov esi, r12d
        call threads_add
        test rax, rax
        jz .failed
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_NEW
        jmp .out
    .gone:
        xor eax, eax
        jmp .out
    .failed:
        mov rax, -sys.EIO
    .out:
        add rsp, 8
        pop r12
        pop rbx
        ret

    _child_warning: byte "error: child collection or breakpoint setup failed; stopped for detach", 10, 0
    _shared_warning: byte "warning: child shares or may share memory; stopped for detach", 10, 0
    _release_warning: byte "error: child breakpoint restoration or release failed; stopped for detach", 10, 0
    // Both wait paths rendezvous here. A child-first stop has only reserved
    // a slot. Classify it exactly once while the parent event is still held.
    _collect_clone:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 8
        mov rbx, rdi
        mov r13d, esi
        call _take_child
        test rax, rax
        jz .gone
        jns .classify
        mov rdi, rbx
        mov esi, r13d
        call threads_find
        test rax, rax
        jz .failed
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_EVENT
        jmp .failed
    .classify:
        mov r12d, dword [rax + kapi.ThreadEntry.tid]
        mov r14, rax
        mov edi, dword [rbx + kapi.TargetCtx.tgid]
        mov esi, r12d
        xor edx, edx
        call psys.tgkill
        test rax, rax
        jz .member
        mov dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_RELEASE
        cmp rax, -sys.ESRCH
        jne .failed
        mov edi, r13d
        mov esi, r12d
        call _private_image
        test rax, rax
        jz .shared
        mov rdi, rbx
        mov esi, r12d
        call _release_child
        test rax, rax
        jns .done
        lea rdi, [_release_warning]
        jmp .warn
    .shared:
        lea rdi, [_shared_warning]
        jmp .warn
    .member:
        mov dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        mov rdi, rbx
        mov esi, r12d
        call bpt.sync_drs_to_tid
        test rax, rax
        js .failed
        mov rdi, rbx
        mov esi, r12d
        call bpt.sync_perf_to_tid
        test rax, rax
        js .failed
        mov rax, r14
        jmp .done
    .failed:
        lea rdi, [_child_warning]
    .warn:
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
        call io.write_cstr
    .gone:
        xor eax, eax
    .done:
        add rsp, 8
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // A TRACEME peer can reach INT3 before our tgkill is delivered. Its
    // delayed SIGSTOP must be recognized by sender even after resumption.
    _own_stop:
        push rbx
        mov rbx, rsi
        mov esi, edi
        mov edi, pt.PTRACE_GETSIGINFO
        xor edx, edx
        mov rcx, rbx
        call psys.ptrace
        test rax, rax
        js .other
        cmp dword [rbx + pt.SIGINFO_CODE], pt.SI_TKILL
        jne .other
        call linux.getpid
        cmp dword [rbx + pt.SIGINFO_SENDER_PID], eax
        sete al
        movzx eax, al
        pop rbx
        ret
    .other:
        xor eax, eax
        pop rbx
        ret

    // stop_all_other_threads(ctx=rdi, stopped_tid=rsi)
    // All-stop: sends PTRACE_INTERRUPT (falling back to tgkill SIGSTOP for TRACEME) to every other RUNNING thread.
    stop_all_other_threads:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 240            // [rsp+0]=status, [rsp+16..231]=UserRegsX64
        mov rbx, rdi            // ctx
        mov r12d, esi           // already_stopped_tid
        mov r13, qword [rbx + kapi.TargetCtx.threads]
        test r13, r13
        jz .sao_done
        xor r14d, r14d
    .sao_lp:
        cmp r14d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .sao_done
        imul rax, r14, kapi.ThreadEntry.SIZE
        lea r15, [r13 + rax]
        cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_RUNNING
        jne .sao_nx
        mov esi, dword [r15 + kapi.ThreadEntry.tid]
        cmp esi, r12d
        je .sao_nx
        // Try PTRACE_INTERRUPT first (works on SEIZE'd threads)
        mov edi, pt.PTRACE_INTERRUPT
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        jns .sao_wait
        cmp dword [rbx + kapi.TargetCtx.attached], 0
        jne .sao_wait
        // Fallback for TRACEME threads: tgkill(tgid, tid, SIGSTOP)
        mov edi, dword [rbx + kapi.TargetCtx.tgid]
        mov esi, dword [r15 + kapi.ThreadEntry.tid]
        mov edx, pt.SIGSTOP
        call psys.tgkill
    .sao_wait:
        mov edi, dword [r15 + kapi.ThreadEntry.tid]
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        jne .sao_no_intr
        cmp dword [kfdsig.g_cpu_signal], 0
        jne .sao_done
        jmp .sao_wait
    .sao_no_intr:
        test rax, rax
        jns .sao_status
        cmp rax, -sys.ECHILD
        je .sao_rem
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
        lea rdi, [_cleanup_warning]
        call io.write_cstr
        jmp .sao_nx
    .sao_status:
        mov eax, dword [rsp]
        and eax, 0xff
        cmp eax, 0x7f
        jne .sao_rem
        // Thread stopped! Update state, rip, pending_sig
        mov dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        mov eax, dword [rsp]
        mov ecx, eax
        shr ecx, 16             // ptrace_event
        shr eax, 8
        and eax, 0xff           // stop_sig
        cmp ecx, pt.PTRACE_EVENT_FORK
        je .sao_clone
        cmp ecx, pt.PTRACE_EVENT_VFORK
        je .sao_clone
        cmp ecx, pt.PTRACE_EVENT_CLONE
        jne .sao_event
    .sao_clone:
        mov rdi, rbx
        mov esi, dword [r15 + kapi.ThreadEntry.tid]
        call _collect_clone
        jmp .sao_nosig
    .sao_event:
        test ecx, ecx
        jnz .sao_nosig
        cmp eax, pt.SIGTRAP
        jne .sao_signal
        // A concurrent debug-register hit must not become an application
        // SIGTRAP when this thread resumes. Reuse the register scratch.
        mov edi, pt.PTRACE_GETSIGINFO
        mov esi, dword [r15 + kapi.ThreadEntry.tid]
        xor edx, edx
        lea rcx, [rsp + 16]
        call psys.ptrace
        test rax, rax
        js .sao_nosig
        cmp dword [rsp + 16 + pt.SIGINFO_CODE], pt.TRAP_HWBKPT
        je .sao_nosig
        cmp dword [rsp + 16 + pt.SIGINFO_CODE], pt.TRAP_PERF
        je .sao_nosig
        mov ecx, dword [rsp + 16 + pt.SIGINFO_CODE]
        mov dword [rsp + 8], ecx
        mov eax, pt.SIGTRAP
    .sao_signal:
        cmp dword [rbx + kapi.TargetCtx.attached], 0
        jne .sao_save
        cmp eax, pt.SIGSTOP
        jne .sao_save
        mov edi, dword [r15 + kapi.ThreadEntry.tid]
        lea rsi, [rsp + 16]
        call _own_stop
        test eax, eax
        jnz .sao_nosig
        mov eax, pt.SIGSTOP
    .sao_save:
        mov dword [r15 + kapi.ThreadEntry.pending_sig], eax
        jmp .sao_regs
    .sao_nosig:
        mov dword [r15 + kapi.ThreadEntry.pending_sig], 0
    .sao_regs:
        mov edi, dword [r15 + kapi.ThreadEntry.tid]
        lea rsi, [rsp + 16]
        call get_regs
        test rax, rax
        js .sao_policy
        mov rax, qword [rsp + 16 + pt.UserRegsX64.rip]
        mov qword [r15 + kapi.ThreadEntry.last_rip], rax
        // If another thread concurrently hit an owned SW BP (SIGTRAP at bp+1) while stopping,
        // rewind its RIP back to bp and clear pending_sig so it re-hits cleanly on resume.
        cmp dword [r15 + kapi.ThreadEntry.pending_sig], pt.SIGTRAP
        jne .sao_policy
        cmp dword [rsp + 8], pt.SI_KERNEL
        je .sao_break
        cmp dword [rsp + 8], pt.TRAP_BRKPT
        jne .sao_policy
    .sao_break:
        test rax, rax
        jz .sao_policy
        dec rax
        mov rdi, rbx
        mov rsi, rax
        call bpt.find_sw_by_addr
        test rax, rax
        jz .sao_policy
        mov rax, qword [rsp + 16 + pt.UserRegsX64.rip]
        dec rax
        mov qword [rsp + 16 + pt.UserRegsX64.rip], rax
        mov qword [r15 + kapi.ThreadEntry.last_rip], rax
        mov dword [r15 + kapi.ThreadEntry.pending_sig], 0
        mov edi, dword [r15 + kapi.ThreadEntry.tid]
        lea rsi, [rsp + 16]
        call set_regs
        test rax, rax
        jns .sao_nx
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
        jmp .sao_nx
    .sao_policy:
        mov eax, dword [r15 + kapi.ThreadEntry.pending_sig]
        cmp eax, 64
        jae .sao_nx
        mov rcx, qword [rbx + kapi.TargetCtx.sig_policy]
        test rcx, rcx
        jz .sao_nx
        cmp byte [rcx + rax], kapi.SIG_POLICY_NOPASS
        jne .sao_nx
        mov dword [r15 + kapi.ThreadEntry.pending_sig], 0
        jmp .sao_nx
    .sao_rem:
        mov rdi, rbx
        mov esi, dword [r15 + kapi.ThreadEntry.tid]
        call threads_remove
    .sao_nx:
        inc r14d
        jmp .sao_lp
    .sao_done:
        add rsp, 240
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // launch(ctx=rdi, prog=rsi, argv=rdx) -> rax=0_or_neg_errno
    // Forks child, child calls PTRACE_TRACEME + execve(prog, argv, ctx.envp).
    // Parent waits for initial SIGTRAP, sets PTRACE_O_EXITKILL|TRACEEXEC|TRACECLONE|TRACEFORK|TRACEVFORK|TRACESYSGOOD.
    launch:
        push rbx
        push r12
        push r13
        sub rsp, 240            // [rsp+0]=status, [rsp+16..231]=UserRegsX64
        mov rbx, rdi            // ctx
        mov r12, rsi            // prog
        mov r13, rdx            // argv

        call psys.fork
        test rax, rax
        js .ret_err
        jz .child

        // Parent: rax = child pid
        mov dword [rbx + kapi.TargetCtx.pid], eax
        mov dword [rbx + kapi.TargetCtx.attached], 0
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0

    .wait_init:
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        jne .wait_init_done
        cmp dword [kfdsig.g_cpu_signal], 0
        jne .fail_interrupt
        jmp .wait_init
    .wait_init_done:
        test rax, rax
        js .fail_clear

        // Check if child exited immediately (e.g., execve failed with 127)
        mov eax, dword [rsp]
        and eax, 0xff
        cmp eax, 0x7f
        jne .fail_exec

        // Set ptrace options: EXITKILL | TRACEEXEC | TRACECLONE | TRACEFORK | TRACEVFORK | TRACESYSGOOD
        mov edi, pt.PTRACE_SETOPTIONS
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        mov ecx, pt.PTRACE_O_EXITKILL | pt.PTRACE_O_TRACEEXEC | pt.PTRACE_O_TRACECLONE | pt.PTRACE_O_TRACEFORK | pt.PTRACE_O_TRACEVFORK | pt.PTRACE_O_TRACESYSGOOD
        call psys.ptrace
        test rax, rax
        js .fail_clear

        // Read initial RIP
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        lea rsi, [rsp + 16]
        call get_regs
        test rax, rax
        js .fail_clear
        lea rdi, [rsp + 16]
        call c32.is_compat_regs
        mov dword [rbx + kapi.TargetCtx.compat32], eax
        mov rdx, qword [rsp + 16 + pt.UserRegsX64.rip]
        mov qword [rbx + kapi.TargetCtx.last_rip], rdx
        mov rdi, rbx
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        call threads_init
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_LAUNCH
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        xor eax, eax
        jmp .out

    .child:
        xor edi, edi            // PTRACE_TRACEME = 0
        xor esi, esi
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        mov rdi, r12
        mov rsi, r13
        mov rdx, qword [rbx + kapi.TargetCtx.envp]
        call psys.execve
        mov edi, 127
        call linux.exit

    .fail_interrupt:
        mov rdi, rbx
        call kill_target
        mov rax, -sys.EINTR
        jmp .out
    .fail_exec:
        mov rax, -sys.ENOENT
    .fail_clear:
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_NONE
    .ret_err:
    .out:
        add rsp, 240
        pop r13
        pop r12
        pop rbx
        ret

    detach_attached:
        xor eax, eax
        cmp dword [rdi + kapi.TargetCtx.attached], 0
        je .done
        cmp dword [rdi + kapi.TargetCtx.pid], 0
        je .done
        call detach
    .done:
        ret

    _profile_exit:
        mov rdi, qword [rdi + kapi.TargetCtx.profiler]
        test rdi, rdi
        jz .done
        sub rsp, 8
        call [rdi + kapi.ProfileHooks.on_exit] // advise:contract kapi.profile_exit_cb
        add rsp, 8
    .done:
        ret

    _cleanup_warning: byte "error: incomplete breakpoint restoration or detach; retry detach", 10, 0

    // Synchronous SIGINT/SIGTERM/SIGHUP cleanup. All-stop first, restore
    // debugger-owned breakpoints, then release an attached process or terminate
    // and reap a child launched by Defogger. The second argument is reserved
    // for the delivered host signal for future diagnostic use.
    signal_cleanup:
        frame save rbx, align 16
            mov rbx, rdi
            cmp dword [rbx + kapi.TargetCtx.pid], 0
            je .done
            mov dword [rbx + kapi.TargetCtx.cleanup_only], 0
            xor esi, esi
            call stop_all_other_threads
            cmp dword [rbx + kapi.TargetCtx.cleanup_only], 0
            jne .failed
            mov rdi, rbx
            call bpt.restore_all
            test eax, eax
            jz .failed
            cmp dword [rbx + kapi.TargetCtx.attached], 0
            jne .detach
            mov rdi, rbx
            call kill_target
            jmp .out
        .detach:
            mov rdi, rbx
            call detach
        .out:
            test rax, rax
            jns .done
        .failed:
            mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
            mov rax, -sys.EIO
            jmp .out_done
        .done:
            xor eax, eax
        .out_done:
        end
        ret

    // Retry failed collection first. Restore inherited copies before removing
    // the parent's ledger, then release each thread with its own signal.
    detach:
        push rbx
        push r12
        push r13
        push r14
        push r15
        xor r15d, r15d
        mov rbx, rdi
        mov rax, -sys.ESRCH
        cmp dword [rbx + kapi.TargetCtx.pid], 0
        je .done
        mov r12, qword [rbx + kapi.TargetCtx.threads]
        test r12, r12
        jz .restore
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        call threads_find
        test rax, rax
        jz .events
        mov ecx, dword [rbx + kapi.TargetCtx.pending_sig]
        mov dword [rax + kapi.ThreadEntry.pending_sig], ecx
    .events:
        xor r13d, r13d
    .event_loop:
        cmp r13d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .children
        imul r14, r13, kapi.ThreadEntry.SIZE
        add r14, r12
        inc r13d
        cmp dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_EVENT
        jne .event_loop
        mov rdi, rbx
        mov esi, dword [r14 + kapi.ThreadEntry.tid]
        call _take_child
        test rax, rax
        js .failed
        mov dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        jmp .event_loop
    .children:
        xor r13d, r13d
    .child_loop:
        cmp r13d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .restore
        imul r14, r13, kapi.ThreadEntry.SIZE
        add r14, r12
        inc r13d
        cmp dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_NEW
        jb .child_loop
        mov edi, dword [rbx + kapi.TargetCtx.tgid]
        mov esi, dword [r14 + kapi.ThreadEntry.tid]
        xor edx, edx
        call psys.tgkill
        test rax, rax
        jz .member
        cmp rax, -sys.ESRCH
        jne .failed
        mov rdi, rbx
        mov esi, dword [r14 + kapi.ThreadEntry.tid]
        call _release_child
        test rax, rax
        jns .child_loop
        mov r15d, 1
        jmp .child_loop
    .member:
        mov dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        jmp .child_loop
    .restore:
        test r15d, r15d
        jnz .failed
        mov rdi, rbx
        call bpt.restore_all
        test eax, eax
        jz .failed
        test r12, r12
        jz .single
        xor r13d, r13d
    .loop:
        cmp r13d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .reset
        imul r14, r13, kapi.ThreadEntry.SIZE
        add r14, r12
        inc r13d
        cmp dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_FREE
        je .loop
        mov edi, pt.PTRACE_DETACH
        mov esi, dword [r14 + kapi.ThreadEntry.tid]
        xor edx, edx
        mov ecx, dword [r14 + kapi.ThreadEntry.pending_sig]
        cmp ecx, 64
        jae .deliver
        mov rax, qword [rbx + kapi.TargetCtx.sig_policy]
        test rax, rax
        jz .deliver
        cmp byte [rax + rcx], kapi.SIG_POLICY_NOPASS
        jne .deliver
        xor ecx, ecx
    .deliver:
        call psys.ptrace
        test rax, rax
        js .retain
        mov dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_FREE
        dec dword [rbx + kapi.TargetCtx.thread_cnt]
        jmp .loop
    .retain:
        mov rdi, rbx
        mov rsi, r14
        call select_thread
        jmp .failed
    .single:
        mov edi, pt.PTRACE_DETACH
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        mov ecx, dword [rbx + kapi.TargetCtx.pending_sig]
        call psys.ptrace
        test rax, rax
        js .failed
    .reset:
        mov rdi, rbx
        xor esi, esi
        call _profile_exit
        mov dword [rbx + kapi.TargetCtx.attached], 0
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov dword [rbx + kapi.TargetCtx.tgid], 0
        mov dword [rbx + kapi.TargetCtx.thread_cnt], 0
        mov dword [rbx + kapi.TargetCtx.thread_slots], 0
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 0
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_NONE
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        xor eax, eax
        jmp .done
    .failed:
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
        lea rdi, [_cleanup_warning]
        call io.write_cstr
        mov rax, -sys.EIO
    .done:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kill_target(ctx=rdi) -> rax=0_or_neg_errno
    kill_target:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        mov edi, dword [rbx + kapi.TargetCtx.tgid]
        test edi, edi
        jnz .kt_kill
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        test edi, edi
        jz .no_tgt
    .kt_kill:
        mov esi, pt.SIGKILL
        call psys.kill
    .reap:
        mov edi, -1
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .reap
        test rax, rax
        js .kt_done
        mov rdi, rbx
        mov rsi, rax
        call threads_remove
        cmp dword [rbx + kapi.TargetCtx.thread_cnt], 0
        ja .reap
    .kt_done:
        mov rdi, rbx
        xor esi, esi
        call _profile_exit
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov dword [rbx + kapi.TargetCtx.tgid], 0
        mov dword [rbx + kapi.TargetCtx.thread_cnt], 0
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_NONE
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        xor eax, eax
        add rsp, 16
        pop rbx
        ret
    .no_tgt:
        mov rax, -sys.ESRCH
        add rsp, 16
        pop rbx
        ret

    // bp_hit_decide(ctx=rdi, entry=rsi, tid=rdx, regs=rcx) -> rax=1 if auto-continue else 0
    // Increments entry.hits, runs action list/tracepoint logger, applies stop/continue/stop-after.
    bp_hit_decide:
        frame save rbx, align 16
            mov rbx, rsi
            inc dword [rbx + kapi.BpEntry.hits]
            movzx eax, byte [rbx + kapi.BpEntry.is_tracepoint]
            test eax, eax
            jnz .run_actions
            cmp word [rbx + kapi.BpEntry.action_len], 0
            je .no_actions
        .run_actions:
            call tact.run_actions
            mov ecx, eax
            xor eax, eax
            cmp byte [rbx + kapi.BpEntry.is_tracepoint], 0
            je .def_break
            mov eax, 1
        .def_break:
            cmp ecx, 1              // ACT_DECIDE_STOP
            jne .chk_cont
            xor eax, eax
            jmp .chk_stop_after
        .chk_cont:
            cmp ecx, 2              // ACT_DECIDE_CONT
            jne .chk_stop_after
            mov eax, 1
            jmp .chk_stop_after
        .no_actions:
            xor eax, eax
            cmp byte [rbx + kapi.BpEntry.is_tracepoint], 0
            je .chk_stop_after
            mov eax, 1
        .chk_stop_after:
            mov ecx, dword [rbx + kapi.BpEntry.stop_after_n]
            test ecx, ecx
            jz .out
            mov edx, dword [rbx + kapi.BpEntry.hits]
            cmp edx, ecx
            jb .out
            xor eax, eax
        .out:
        end
        ret

    // wait_and_decode(ctx=rdi) -> rax=STOP_*
    // Multi-thread all-stop wait4(-1) loop: handles CLONE, EXEC, watchpoints, TRAP_PERF,
    // conditional BPs, signal pass/nopass policy, and all-stop via PTRACE_INTERRUPT/SIGSTOP.
    wait_and_decode:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 416            // [rsp+0]=status, [rsp+8]=dr6/eventmsg/val, [rsp+16..143]=siginfo(128B), [rsp+144..359]=UserRegsX64(216B), [rsp+360]=te*, [rsp+368]=bp*
        mov rbx, rdi
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0

    .w_lp:
        mov edi, -1
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        jne .w_no_intr
        cmp dword [kfdsig.g_cpu_signal], 0
        jne .w_signal
        jmp .w_lp
    .w_no_intr:
        test rax, rax
        js .err_exit
        mov r14d, eax           // r14d = stopping_tid
    .got_status:
        mov r12d, dword [rsp]   // r12d = status

        // Stopped? (status & 0xFF) == 0x7F
        mov eax, r12d
        and eax, 0xff
        cmp eax, 0x7f
        je .stopped

        // Thread exited or killed: drop profiler return state for this TID first.
        mov rdi, rbx
        mov esi, r14d
        call threads_remove
        cmp dword [rbx + kapi.TargetCtx.thread_cnt], 0
        ja .w_lp                // other threads still alive -> keep waiting

        // Last thread exited/killed
        mov eax, r12d
        and eax, 0x7f
        jz .exited

        // Killed by signal
        mov dword [rbx + kapi.TargetCtx.stop_sig], eax
        mov rdi, rbx
        xor esi, esi
        call _profile_exit
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_KILLED
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_EXITED
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov dword [rbx + kapi.TargetCtx.tgid], 0
        mov eax, kapi.STOP_KILLED
        jmp .out

    .exited:
        mov eax, r12d
        shr eax, 8
        and eax, 0xff
        mov dword [rbx + kapi.TargetCtx.stop_sig], eax
        mov rdi, rbx
        xor esi, esi
        call _profile_exit
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_EXITED
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_EXITED
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov dword [rbx + kapi.TargetCtx.tgid], 0
        mov eax, kapi.STOP_EXITED
        jmp .out

    .stopped:
        // Check if stopping_tid is already known in thread table
        mov rdi, rbx
        mov esi, r14d
        call threads_find
        test rax, rax
        jnz .known_tid
        // Child-first: hold until GETEVENTMSG identifies its parent. Never
        // program a separate process with this group's hardware breakpoints.
        mov rdi, rbx
        mov esi, r14d
        call threads_add
        test rax, rax
        jz .err_exit
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_NEW
        jmp .w_lp

    .known_tid:
        mov qword [rsp + 360], rax
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        mov dword [rbx + kapi.TargetCtx.pid], r14d
        // Read regs so last_rip is always fresh
        mov edi, r14d
        lea rsi, [rsp + 144]
        call get_regs
        test rax, rax
        js .rd_regs_err
        lea rdi, [rsp + 144]
        call c32.is_compat_regs
        mov dword [rbx + kapi.TargetCtx.compat32], eax
        mov rax, qword [rsp + 144 + pt.UserRegsX64.rip]
        jmp .rd_regs_done
    .rd_regs_err:
        xor eax, eax
    .rd_regs_done:
        mov qword [rbx + kapi.TargetCtx.last_rip], rax
        mov rcx, qword [rsp + 360]
        mov qword [rcx + kapi.ThreadEntry.last_rip], rax

        // Decode stop_sig and ptrace_event
        mov eax, r12d
        shr eax, 8
        and eax, 0xff           // r13d = stop_sig
        mov r13d, eax
        mov eax, r12d
        shr eax, 16             // eax = ptrace_event

        // PTRACE_EVENT_STOP (128)
        cmp eax, pt.PTRACE_EVENT_STOP
        je .ev_stop
        // PTRACE_EVENT_CLONE (3) — track new thread, sync DRs, continue both
        cmp eax, pt.PTRACE_EVENT_CLONE
        je .ev_clone
        // PTRACE_EVENT_EXEC (4) — invalidate BPs, reset threads, stop
        cmp eax, pt.PTRACE_EVENT_EXEC
        je .ev_exec
        cmp eax, pt.PTRACE_EVENT_FORK
        je .ev_clone
        cmp eax, pt.PTRACE_EVENT_VFORK
        je .ev_clone
    .other_event:
        test eax, eax
        jnz .resume_tid_cont

        // Ordinary signal stop: check if SIGTRAP
        cmp r13d, pt.SIGTRAP
        jne .other_sig

        // Inspect siginfo via PTRACE_GETSIGINFO
        mov edi, pt.PTRACE_GETSIGINFO
        mov esi, r14d
        xor edx, edx
        lea rcx, [rsp + 16]
        call psys.ptrace
        mov eax, dword [rsp + 16 + pt.SIGINFO_CODE]
        // Negative/zero si_code (e.g., kill/tgkill) is ALWAYS an application signal!
        test eax, eax
        jle .app_trap

        // TRAP_PERF (6): AMD bpext range watchpoint via perf_event_open(sigtrap=1)
        cmp eax, pt.TRAP_PERF
        je .chk_perf

        // Check if RIP-1 matches an owned SW breakpoint
        // (Linux x86 INT3 reports SI_KERNEL=0x80 or TRAP_BRKPT=1)
        cmp eax, pt.SI_KERNEL
        je .chk_sw
        cmp eax, pt.TRAP_BRKPT
        jne .chk_hw
    .chk_sw:
        mov rsi, qword [rsp + 144 + pt.UserRegsX64.rip]
        dec rsi
        mov rdi, rbx
        call bpt.find_sw_by_addr
        test rax, rax
        jz .app_trap            // Not our breakpoint -> application INT3! Do NOT rewind RIP!

        // Owned SW breakpoint hit: rewind RIP by 1 first
        mov qword [rsp + 368], rax // BpEntry*
        mov r12, qword [rsp + 144 + pt.UserRegsX64.rip]
        lea r15, [r12 - 1]
        mov qword [rsp + 144 + pt.UserRegsX64.rip], r15
        mov qword [rbx + kapi.TargetCtx.last_rip], r15
        mov rcx, qword [rsp + 360]
        mov qword [rcx + kapi.ThreadEntry.last_rip], r15
        mov edi, r14d
        lea rsi, [rsp + 144]
        call set_regs
        test rax, rax
        js .err_exit
        // Record RIP rewind in effect ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_RIP_REWIND
        mov rdx, r15
        mov rcx, r12
        mov r8, r15
        call eff.record

        // Evaluate breakpoint condition (host-side interface)
        mov rdi, rbx
        mov rsi, qword [rsp + 368]
        lea rdx, [rsp + 144]
        call eval_bp_cond
        test eax, eax
        jnz .sw_bp_stop

        // Condition FALSE: stop other threads, step this thread over SW BP, re-arm, resume all!
        mov rdi, rbx
        mov esi, r14d
        call stop_all_other_threads
        cmp dword [rbx + kapi.TargetCtx.cleanup_only], 0
        jne .err_exit
        mov rdi, rbx
        mov rsi, qword [rsp + 368]
        call bpt.temp_disable_sw
        test eax, eax
        jz .err_exit
        mov edi, pt.PTRACE_SINGLESTEP
        mov esi, r14d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .err_exit
    .sw_cond_w:
        mov edi, r14d
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        jne .sw_cond_no_intr
        cmp dword [kfdsig.g_cpu_signal], 0
        jne .w_signal
        jmp .sw_cond_w
    .sw_cond_no_intr:
        test rax, rax
        js .err_exit
        mov eax, dword [rsp]
        and eax, 0xff
        cmp eax, 0x7f
        jne .got_status
        mov rdi, rbx
        mov rsi, qword [rsp + 368]
        call bpt.temp_reenable_sw
        test eax, eax
        jz .err_exit
        mov eax, dword [rsp]
        shr eax, 8
        cmp eax, 5
        jne .got_status
        // Resume all stopped threads and continue waiting
        jmp .resume_all_and_wait

    .sw_bp_stop:
        mov r15, qword [rsp + 368]
        mov dword [rsp + 376], 1
        mov dword [rsp + 384], kapi.STOP_SW_BP
        jmp .bp_hit_common

    .chk_perf:
        mov rsi, qword [rsp + 16 + pt.SIGINFO_PERF_DATA]
        mov rdi, rbx
        call bpt.find_by_id
        test rax, rax
        jz .app_trap
        mov r15, rax
        // If range watchpoint was rwatch, classify read vs write-only via x86 decoder
        cmp byte [r15 + kapi.BpEntry.orig_byte], kapi.BP_HW_RWATCH
        jne .perf_stop
        mov edi, r14d
        lea rsi, [rsp + 144]
        mov rdx, qword [r15 + kapi.BpEntry.addr]
        mov rcx, qword [r15 + kapi.BpEntry.watch_len]
        call check_rwatch_exact
        test eax, eax
        jz .resume_tid_cont
    .perf_stop:
        mov dword [rsp + 376], 0
        mov dword [rsp + 384], kapi.STOP_WATCH
        jmp .bp_hit_common

    .chk_hw:
        // Read DR6 via PTRACE_PEEKUSER(tid, USER_DR6_OFF, &dr6)
        mov qword [rsp + 8], 0
        mov edi, pt.PTRACE_PEEKUSER
        mov esi, r14d
        mov edx, pt.USER_DR6_OFF
        lea rcx, [rsp + 8]
        call psys.ptrace
        mov r12, qword [rsp + 8]
        and r12d, 0xf           // DR6.B0..B3
        jz .chk_step

        // Find first matching owned HW slot
        xor r13d, r13d
    .hw_lp:
        cmp r13d, kapi.MAX_HW_SLOTS
        jae .chk_step
        bt r12d, r13d
        jnc .hw_next
        mov rdi, rbx
        mov rsi, r13
        call bpt.find_hw_by_slot
        test rax, rax
        jz .hw_next
        mov qword [rsp + 368], rax
        // Clear DR6 status bits (baseline 0xFFFF0FF0)
        mov edi, pt.PTRACE_POKEUSER
        mov esi, r14d
        mov edx, pt.USER_DR6_OFF
        mov ecx, pt.DR6_BASELINE
        call psys.ptrace

        mov r15, qword [rsp + 368]
        mov eax, dword [r15 + kapi.BpEntry.kind]
        cmp eax, kapi.BP_HW_EXEC
        jne .hw_is_watch

        // HW execute breakpoint: evaluate condition
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rsp + 144]
        call eval_bp_cond
        test eax, eax
        jnz .hw_exec_stop
        // Condition FALSE: step over HW BP and resume
        mov rdi, rbx
        mov rsi, r15
        call bpt.temp_disable_hw
        mov edi, pt.PTRACE_SINGLESTEP
        mov esi, r14d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .err_exit
    .hw_cond_w:
        mov edi, r14d
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        jne .hw_cond_no_intr
        cmp dword [kfdsig.g_cpu_signal], 0
        jne .w_signal
        jmp .hw_cond_w
    .hw_cond_no_intr:
        test rax, rax
        js .err_exit
        mov eax, dword [rsp]
        and eax, 0xff
        cmp eax, 0x7f
        jne .got_status
        mov rdi, rbx
        mov rsi, qword [rsp + 368]
        call bpt.temp_reenable_hw
        mov eax, dword [rsp]
        shr eax, 8
        cmp eax, 5
        jne .got_status
        jmp .resume_tid_cont

    .hw_exec_stop:
        mov dword [rsp + 376], 2
        mov dword [rsp + 384], kapi.STOP_HW_BP
        jmp .bp_hit_common

    .hw_is_watch:
        // If BP_HW_RWATCH, decode the trapping instruction ending at RIP to classify read vs write-only
        cmp eax, kapi.BP_HW_RWATCH
        jne .hw_watch_stop
        mov edi, r14d
        lea rsi, [rsp + 144]
        mov rdx, qword [r15 + kapi.BpEntry.addr]
        mov rcx, qword [r15 + kapi.BpEntry.watch_len]
        call check_rwatch_exact
        test eax, eax
        jnz .hw_watch_stop      // instruction read the watched range!
        // Write-only access -> continue transparently
        jmp .resume_tid_cont

    .hw_watch_stop:
        mov dword [rsp + 376], 0
        mov dword [rsp + 384], kapi.STOP_WATCH

    .bp_hit_common:
        mov rdi, rbx
        mov esi, r14d
        call stop_all_other_threads
        cmp dword [rbx + kapi.TargetCtx.cleanup_only], 0
        jne .err_exit
        cmp byte [r15 + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
        jne .ordinary_bp
        // Return-site changes require stopped peers. Internal hits do not
        // consume a tracepoint's actions or print one line per allocation.
        mov rdi, qword [rbx + kapi.TargetCtx.profiler]
        test rdi, rdi
        jz .ordinary_bp
        mov rsi, rbx
        lea rdx, [rsp + 144]
        mov rcx, r15
        call [rdi + kapi.ProfileHooks.on_stop] // advise:contract kapi.profile_stop_cb
        cmp eax, kapi.PROFILE_STOP
        setne al
        movzx eax, al
        jmp .bp_decided
    .ordinary_bp:
        mov rdi, rbx
        mov rsi, r15
        mov edx, r14d
        lea rcx, [rsp + 144]
        call bp_hit_decide
    .bp_decided:
        mov dword [rsp + 400], eax
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov rcx, qword [rsp + 360]
        mov dword [rcx + kapi.ThreadEntry.pending_sig], 0
        cmp byte [r15 + kapi.BpEntry.one_shot], 0
        je .bphc_no_oneshot
        mov eax, dword [r15 + kapi.BpEntry.kind]
        mov dword [rsp + 408], eax
        mov eax, dword [r15 + kapi.BpEntry.id]
        mov dword [rsp + 412], eax
        mov rdi, rbx
        mov esi, eax
        call bpt.delete_bp
        test rax, rax
        jz .err_exit
        cmp dword [rsp + 400], 0
        jne .resume_all_and_wait
        mov ecx, dword [rsp + 412]
        cmp dword [rsp + 408], kapi.BP_SW
        jne .bphc_os_hw
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], ecx
        jmp .bp_stop_ret
    .bphc_os_hw:
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], ecx
        jmp .bp_stop_ret
    .bphc_no_oneshot:
        cmp dword [rsp + 400], 0
        je .bp_stop_normal
        mov eax, dword [rsp + 376]
        cmp eax, 1
        je .bphc_step_sw
        cmp eax, 2
        je .bphc_step_hw
        jmp .resume_all_and_wait
    .bphc_step_sw:
        mov rdi, rbx
        mov rsi, r15
        call bpt.temp_disable_sw
        test eax, eax
        jz .err_exit
        mov edi, pt.PTRACE_SINGLESTEP
        mov esi, r14d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .err_exit
    .bphc_ssw_w:
        mov edi, r14d
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        jne .bphc_ssw_no_intr
        cmp dword [kfdsig.g_cpu_signal], 0
        jne .w_signal
        jmp .bphc_ssw_w
    .bphc_ssw_no_intr:
        test rax, rax
        js .err_exit
        mov eax, dword [rsp]
        and eax, 0xff
        cmp eax, 0x7f
        jne .got_status
        mov rdi, rbx
        mov rsi, r15
        call bpt.temp_reenable_sw
        test eax, eax
        jz .err_exit
        mov eax, dword [rsp]
        shr eax, 8
        cmp eax, 5
        jne .got_status
        jmp .resume_all_and_wait
    .bphc_step_hw:
        mov rdi, rbx
        mov rsi, r15
        call bpt.temp_disable_hw
        mov edi, pt.PTRACE_SINGLESTEP
        mov esi, r14d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .err_exit
    .bphc_shw_w:
        mov edi, r14d
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        jne .bphc_shw_no_intr
        cmp dword [kfdsig.g_cpu_signal], 0
        jne .w_signal
        jmp .bphc_shw_w
    .bphc_shw_no_intr:
        test rax, rax
        js .err_exit
        mov eax, dword [rsp]
        and eax, 0xff
        cmp eax, 0x7f
        jne .got_status
        mov rdi, rbx
        mov rsi, r15
        call bpt.temp_reenable_hw
        mov eax, dword [rsp]
        shr eax, 8
        cmp eax, 5
        jne .got_status
        jmp .resume_all_and_wait
    .bp_stop_normal:
        mov eax, dword [r15 + kapi.BpEntry.id]
        cmp dword [r15 + kapi.BpEntry.kind], kapi.BP_SW
        jne .bsn_hw
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], eax
        jmp .bp_stop_ret
    .bsn_hw:
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], eax
    .bp_stop_ret:
        mov eax, dword [rsp + 384]
        mov dword [rbx + kapi.TargetCtx.stop_reason], eax
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        // If stop-after N reached, auto-disable the breakpoint/tracepoint.
        cmp dword [r15 + kapi.BpEntry.kind], kapi.BP_FREE
        je .bsr_done
        mov ecx, dword [r15 + kapi.BpEntry.stop_after_n]
        test ecx, ecx
        jz .bsr_done
        mov eax, dword [r15 + kapi.BpEntry.hits]
        cmp eax, ecx
        jb .bsr_done
        mov rdi, rbx
        mov esi, dword [r15 + kapi.BpEntry.id]
        xor edx, edx
        call bpt.set_bp_enabled
    .bsr_done:
        mov eax, dword [rsp + 384]
        jmp .out
    .hw_next:
        inc r13d
        jmp .hw_lp

    .chk_step:
        // TRAP_TRACE (2) is single-step completion
        mov eax, dword [rsp + 16 + pt.SIGINFO_CODE]
        cmp eax, pt.TRAP_TRACE
        jne .app_trap
        mov rdi, rbx
        mov esi, r14d
        call stop_all_other_threads
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_STEP
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_STEP
        jmp .out

    .app_trap:
        // Application-owned SIGTRAP — do NOT rewind RIP! Respect sig_policy[SIGTRAP]
        mov rdi, rbx
        mov esi, r14d
        call stop_all_other_threads
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_APP_TRAP
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov eax, pt.SIGTRAP
        mov rcx, qword [rbx + kapi.TargetCtx.sig_policy]
        test rcx, rcx
        jz .at_set_p
        cmp byte [rcx + pt.SIGTRAP], kapi.SIG_POLICY_NOPASS
        jne .at_set_p
        xor eax, eax
    .at_set_p:
        mov dword [rbx + kapi.TargetCtx.pending_sig], eax
        mov eax, kapi.STOP_APP_TRAP
        jmp .out

    .other_sig:
        cmp r13d, pt.SIGSTOP
        jne .signal_policy
        cmp dword [rbx + kapi.TargetCtx.attached], 0
        jne .signal_policy
        mov edi, r14d
        lea rsi, [rsp + 16]
        call _own_stop
        test eax, eax
        jnz .resume_tid_cont
    .signal_policy:
        // Silent pass-through policy (e.g. Wine SEH signals): deliver to guest without stopping
        mov rcx, qword [rbx + kapi.TargetCtx.sig_policy]
        test rcx, rcx
        jz .os_stop
        cmp r13d, 64
        jae .os_stop
        cmp byte [rcx + r13], kapi.SIG_POLICY_PASSTHROUGH
        jne .os_stop
        mov rcx, qword [rsp + 360]
        mov dword [rcx + kapi.ThreadEntry.state], kapi.THREAD_RUNNING
        mov dword [rcx + kapi.ThreadEntry.pending_sig], 0
        mov edi, pt.PTRACE_CONT
        mov esi, r14d
        xor edx, edx
        mov ecx, r13d
        call psys.ptrace
        jmp .w_lp
    .os_stop:
        mov rdi, rbx
        mov esi, r14d
        call stop_all_other_threads
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_SIGNAL
        mov dword [rbx + kapi.TargetCtx.stop_sig], r13d
        mov eax, r13d
        mov rcx, qword [rbx + kapi.TargetCtx.sig_policy]
        test rcx, rcx
        jz .os_set_p
        cmp r13d, 64
        jae .os_set_p
        cmp byte [rcx + r13], 0
        je .os_set_p
        xor eax, eax
    .os_set_p:
        mov dword [rbx + kapi.TargetCtx.pending_sig], eax
        mov eax, kapi.STOP_SIGNAL
        jmp .out

    .ev_stop:
        mov rdi, rbx
        mov esi, r14d
        call stop_all_other_threads
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_INTERRUPT
        mov dword [rbx + kapi.TargetCtx.stop_sig], r13d
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_INTERRUPT
        jmp .out

    .ev_exec:
        // Exec replaces address space; invalidate tracker ownership/pending calls,
        // but retain the previous report for comparison after the new image stops.
        mov rdi, rbx
        xor esi, esi
        call _profile_exit
        mov rdi, rbx
        call bpt.invalidate_all
        mov rdi, rbx
        mov esi, r14d
        mov rdx, qword [rsp + 144 + pt.UserRegsX64.rip]
        call threads_init
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_EXEC
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_EXEC
        jmp .out

    .ev_clone:
        mov rdi, rbx
        mov esi, r14d
        call _collect_clone
        cmp dword [rbx + kapi.TargetCtx.cleanup_only], 0
        jne .ev_stop
        test rax, rax
        jz .resume_tid_cont
        mov r15, rax
        mov edi, pt.PTRACE_CONT
        mov esi, dword [r15 + kapi.ThreadEntry.tid]
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .resume_failed
        mov dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_RUNNING
    .resume_tid_cont:
        mov edi, pt.PTRACE_CONT
        mov esi, r14d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .resume_failed
        mov rcx, qword [rsp + 360]
        mov dword [rcx + kapi.ThreadEntry.state], kapi.THREAD_RUNNING
        jmp .w_lp
    .resume_failed:
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
        lea rdi, [_child_warning]
        call io.write_cstr
        jmp .ev_stop

    .resume_all_and_wait:
        cmp dword [rbx + kapi.TargetCtx.cleanup_only], 0
        jne .ev_stop
        mov r12, qword [rbx + kapi.TargetCtx.threads]
        xor r13d, r13d
    .raw_lp:
        cmp r13d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .w_lp
        imul rax, r13, kapi.ThreadEntry.SIZE
        lea r15, [r12 + rax]
        cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        jne .raw_nx
        mov dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_RUNNING
        mov dword [r15 + kapi.ThreadEntry.stopped_bp], 0
        mov ecx, dword [r15 + kapi.ThreadEntry.pending_sig]
        mov dword [r15 + kapi.ThreadEntry.pending_sig], 0
        mov edi, pt.PTRACE_CONT
        mov esi, dword [r15 + kapi.ThreadEntry.tid]
        xor edx, edx
        call psys.ptrace
    .raw_nx:
        inc r13d
        jmp .raw_lp

    .err_exit:
        // A failed wait is not an observed group exit. Keep the ledger.
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
        lea rdi, [_cleanup_warning]
        call io.write_cstr
        mov rdi, rbx
        xor esi, esi
        call stop_all_other_threads
        mov eax, kapi.STOP_INTERRUPT
        jmp .out
    .w_signal:
        // A host termination request interrupted wait4. Return to synchronous
        // control flow without resuming any tracee or mutating breakpoints here.
        mov eax, kapi.STOP_INTERRUPT
    .out:
        add rsp, 416
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // step_one(ctx=rdi) -> rax=STOP_*
    // Steps ONLY the active thread (other threads stay stopped); handles owned SW/HW exec BPs
    step_one:
        cmp dword [rdi + kapi.TargetCtx.cleanup_only], 0
        je .ready
        mov eax, kapi.STOP_INTERRUPT
        ret
    .ready:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        xor r12d, r12d          // saved sw bp entry
        xor r13d, r13d          // saved hw exec bp entry

        // If stopped at owned SW BP, temporarily restore original byte
        mov esi, dword [rbx + kapi.TargetCtx.stopped_sw_bp]
        test esi, esi
        jz .chk_hw
        mov rdi, rbx
        call bpt.find_by_id
        test rax, rax
        jz .chk_hw
        cmp byte [rax + kapi.BpEntry.enabled], 0
        je .chk_hw
        mov r12, rax
        mov rdi, rbx
        mov rsi, r12
        call bpt.temp_disable_sw
        test eax, eax
        jz .step_failed

    .chk_hw:
        // If stopped at owned HW EXEC BP, temporarily disable its DR slot
        mov esi, dword [rbx + kapi.TargetCtx.stopped_hw_bp]
        test esi, esi
        jz .do_step
        mov rdi, rbx
        call bpt.find_by_id
        test rax, rax
        jz .do_step
        cmp byte [rax + kapi.BpEntry.enabled], 0
        je .do_step
        cmp dword [rax + kapi.BpEntry.kind], kapi.BP_HW_EXEC
        jne .do_step
        mov r13, rax
        mov rdi, rbx
        mov rsi, r13
        call bpt.temp_disable_hw

    .do_step:
        // Mark active thread RUNNING
        mov rdi, rbx
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        call threads_find
        test rax, rax
        jz .do_ss
        mov dword [rax + kapi.ThreadEntry.state], kapi.THREAD_RUNNING
        mov dword [rax + kapi.ThreadEntry.stopped_bp], 0
        mov dword [rax + kapi.ThreadEntry.pending_sig], 0
    .do_ss:
        mov edi, pt.PTRACE_SINGLESTEP
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        mov ecx, dword [rbx + kapi.TargetCtx.pending_sig]
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .step_failed
        mov rdi, rbx
        call wait_and_decode
        mov rdx, rax            // preserve stop reason

        // Reinsert SW/HW breakpoints if target is still alive/stopped
        cmp dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        jne .done_step
        test r12, r12
        jz .reen_hw
        push rdx
        mov rdi, rbx
        mov rsi, r12
        call bpt.temp_reenable_sw
        pop rdx
        test eax, eax
        jz .step_failed
    .reen_hw:
        test r13, r13
        jz .done_step
        push rdx
        mov rdi, rbx
        mov rsi, r13
        call bpt.temp_reenable_hw
        pop rdx
        jmp .done_step
    .step_failed:
        mov dword [rbx + kapi.TargetCtx.cleanup_only], 1
        lea rdi, [_cleanup_warning]
        call io.write_cstr
        mov edx, kapi.STOP_INTERRUPT
    .done_step:
        mov rax, rdx
        pop r13
        pop r12
        pop rbx
        ret

    // cont(ctx=rdi) -> rax=STOP_*
    // Coherent all-stop restart: if active thread is at owned SW/HW exec BP, steps it alone first,
    // then resumes ALL stopped threads and waits via wait_and_decode.
    cont:
        cmp dword [rdi + kapi.TargetCtx.cleanup_only], 0
        je .ready
        mov eax, kapi.STOP_INTERRUPT
        ret
    .ready:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov esi, dword [rbx + kapi.TargetCtx.stopped_sw_bp]
        test esi, esi
        jz .cont_chk_hw
        mov rdi, rbx
        call bpt.find_by_id
        test rax, rax
        jz .cont_sw_gone
        cmp byte [rax + kapi.BpEntry.enabled], 0
        je .cont_sw_gone
        jmp .step_first
    .cont_sw_gone:
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
    .cont_chk_hw:
        mov esi, dword [rbx + kapi.TargetCtx.stopped_hw_bp]
        test esi, esi
        jz .do_cont
        mov rdi, rbx
        call bpt.find_by_id
        test rax, rax
        jz .cont_hw_gone
        cmp byte [rax + kapi.BpEntry.enabled], 0
        je .cont_hw_gone
        cmp dword [rax + kapi.BpEntry.kind], kapi.BP_HW_EXEC
        jne .do_cont            // watchpoints trap AFTER insn -> no step-over needed
        jmp .step_first
    .cont_hw_gone:
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        jmp .do_cont
    .step_first:
        mov rdi, rbx
        call step_one
        // If step exited/killed/hit another BP/signal, stop here
        cmp eax, kapi.STOP_STEP
        jne .out
    .do_cont:
        // Copy ctx.pending_sig to active thread's pending_sig, then resume all stopped threads
        mov rdi, rbx
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        call threads_find
        test rax, rax
        jz .cont_single
        mov ecx, dword [rbx + kapi.TargetCtx.pending_sig]
        mov dword [rax + kapi.ThreadEntry.pending_sig], ecx
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0

        mov r12, qword [rbx + kapi.TargetCtx.threads]
        xor r13d, r13d
    .c_lp:
        cmp r13d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .c_wait
        imul rax, r13, kapi.ThreadEntry.SIZE
        lea r14, [r12 + rax]
        cmp dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_STOPPED
        jne .c_nx
        mov dword [r14 + kapi.ThreadEntry.state], kapi.THREAD_RUNNING
        mov dword [r14 + kapi.ThreadEntry.stopped_bp], 0
        mov ecx, dword [r14 + kapi.ThreadEntry.pending_sig]
        mov dword [r14 + kapi.ThreadEntry.pending_sig], 0
        mov edi, pt.PTRACE_CONT
        mov esi, dword [r14 + kapi.ThreadEntry.tid]
        xor edx, edx
        call psys.ptrace
    .c_nx:
        inc r13d
        jmp .c_lp

    .cont_single:
        mov edi, pt.PTRACE_CONT
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        mov ecx, dword [rbx + kapi.TargetCtx.pending_sig]
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        call psys.ptrace
    .c_wait:
        mov rdi, rbx
        call wait_and_decode
    .out:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // print_regs(pid=rdi) — fetches NT_PRSTATUS and prints GP + decoded RFLAGS + segments + fs/gs_base
    print_regs:
        push rbx
        push r12
        sub rsp, 224            // UserRegsX64 (216B)
        mov rsi, rsp
        call get_regs
        test rax, rax
        js .err
        cmp qword [rsp + pt.UserRegsX64.cs], c32.COMPAT32_CS
        je .compat32

        // Row 1: rax rbx rcx rdx
        lea rdi, [.s_rax]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rax]
        call io.write_hex64
        lea rdi, [.s_rbx]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rbx]
        call io.write_hex64
        lea rdi, [.s_rcx]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rcx]
        call io.write_hex64
        lea rdi, [.s_rdx]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rdx]
        call io.write_hex64
        call io.write_nl

        // Row 2: rsi rdi rbp rsp
        lea rdi, [.s_rsi]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rsi]
        call io.write_hex64
        lea rdi, [.s_rdi]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rdi]
        call io.write_hex64
        lea rdi, [.s_rbp]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rbp]
        call io.write_hex64
        lea rdi, [.s_rsp]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rsp]
        call io.write_hex64
        call io.write_nl

        // Row 3: r8 r9 r10 r11
        lea rdi, [.s_r8]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r8]
        call io.write_hex64
        lea rdi, [.s_r9]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r9]
        call io.write_hex64
        lea rdi, [.s_r10]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r10]
        call io.write_hex64
        lea rdi, [.s_r11]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r11]
        call io.write_hex64
        call io.write_nl

        // Row 4: r12 r13 r14 r15
        lea rdi, [.s_r12]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r12]
        call io.write_hex64
        lea rdi, [.s_r13]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r13]
        call io.write_hex64
        lea rdi, [.s_r14]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r14]
        call io.write_hex64
        lea rdi, [.s_r15]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.r15]
        call io.write_hex64
        call io.write_nl

        // Row 5: rip orig_rax rflags [decoded]
        lea rdi, [.s_rip]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.rip]
        call io.write_hex64
        lea rdi, [.s_orax]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.orig_rax]
        call io.write_hex64
        lea rdi, [.s_rfl]
        call io.write_cstr
        mov r12, qword [rsp + pt.UserRegsX64.eflags]
        mov rdi, r12
        call io.write_hex64
        lea rdi, [.s_lb]
        call io.write_cstr
        bt r12d, 0
        jnc .f_pf
        lea rdi, [.f_cf_s]
        call io.write_cstr
    .f_pf:
        bt r12d, 2
        jnc .f_af
        lea rdi, [.f_pf_s]
        call io.write_cstr
    .f_af:
        bt r12d, 4
        jnc .f_zf
        lea rdi, [.f_af_s]
        call io.write_cstr
    .f_zf:
        bt r12d, 6
        jnc .f_sf
        lea rdi, [.f_zf_s]
        call io.write_cstr
    .f_sf:
        bt r12d, 7
        jnc .f_tf
        lea rdi, [.f_sf_s]
        call io.write_cstr
    .f_tf:
        bt r12d, 8
        jnc .f_if
        lea rdi, [.f_tf_s]
        call io.write_cstr
    .f_if:
        bt r12d, 9
        jnc .f_df
        lea rdi, [.f_if_s]
        call io.write_cstr
    .f_df:
        bt r12d, 10
        jnc .f_of
        lea rdi, [.f_df_s]
        call io.write_cstr
    .f_of:
        bt r12d, 11
        jnc .f_rf
        lea rdi, [.f_of_s]
        call io.write_cstr
    .f_rf:
        bt r12d, 16
        jnc .f_end
        lea rdi, [.f_rf_s]
        call io.write_cstr
    .f_end:
        lea rdi, [.s_rb]
        call io.write_cstr

        // Row 6: cs ss ds es fs gs
        lea rdi, [.s_cs]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.cs]
        call io.write_hex64
        lea rdi, [.s_ss]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.ss]
        call io.write_hex64
        lea rdi, [.s_ds]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.ds]
        call io.write_hex64
        lea rdi, [.s_es]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.es]
        call io.write_hex64
        call io.write_nl

        // Row 7: fs gs fs_base gs_base
        lea rdi, [.s_fs]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.fs]
        call io.write_hex64
        lea rdi, [.s_gs]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.gs]
        call io.write_hex64
        lea rdi, [.s_fsb]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.fs_base]
        call io.write_hex64
        lea rdi, [.s_gsb]
        call io.write_cstr
        mov rdi, qword [rsp + pt.UserRegsX64.gs_base]
        call io.write_hex64
        call io.write_nl
        jmp .done

    .compat32:
        // Row 1: eax ebx ecx edx
        lea rdi, [.s_eax]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rax]
        call io.write_hex32x
        lea rdi, [.s_ebx]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rbx]
        call io.write_hex32x
        lea rdi, [.s_ecx]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rcx]
        call io.write_hex32x
        lea rdi, [.s_edx]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rdx]
        call io.write_hex32x
        call io.write_nl
        // Row 2: esi edi ebp esp
        lea rdi, [.s_esi]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rsi]
        call io.write_hex32x
        lea rdi, [.s_edi]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rdi]
        call io.write_hex32x
        lea rdi, [.s_ebp]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rbp]
        call io.write_hex32x
        lea rdi, [.s_esp]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rsp]
        call io.write_hex32x
        call io.write_nl
        // Row 3: eip eflags
        lea rdi, [.s_eip]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.rip]
        call io.write_hex32x
        lea rdi, [.s_efl]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.eflags]
        call io.write_hex32x
        call io.write_nl
        // Row 4: cs ds es fs gs ss [mode=x86-32/compat]
        lea rdi, [.s_cs32]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.cs]
        call io.write_hex32x
        lea rdi, [.s_ds32]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.ds]
        call io.write_hex32x
        lea rdi, [.s_es32]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.es]
        call io.write_hex32x
        lea rdi, [.s_fs32]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.fs]
        call io.write_hex32x
        lea rdi, [.s_gs32]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.gs]
        call io.write_hex32x
        lea rdi, [.s_ss32]
        call io.write_cstr
        mov edi, dword [rsp + pt.UserRegsX64.ss]
        call io.write_hex32x
        lea rdi, [.s_mode32]
        call io.write_cstr
        call io.write_nl
        jmp .done

    .err:
        lea rdi, [.s_err]
        call io.write_cstr
    .done:
        add rsp, 224
        pop r12
        pop rbx
        ret

    .s_eax:  byte "eax=", 0
    .s_ebx:  byte " ebx=", 0
    .s_ecx:  byte " ecx=", 0
    .s_edx:  byte " edx=", 0
    .s_esi:  byte "esi=", 0
    .s_edi:  byte " edi=", 0
    .s_ebp:  byte " ebp=", 0
    .s_esp:  byte " esp=", 0
    .s_eip:  byte "eip=", 0
    .s_efl:  byte " eflags=", 0
    .s_cs32: byte "cs=", 0
    .s_ds32: byte " ds=", 0
    .s_es32: byte " es=", 0
    .s_fs32: byte " fs=", 0
    .s_gs32: byte " gs=", 0
    .s_ss32: byte " ss=", 0
    .s_mode32: byte " [mode=x86-32/compat]", 0
    .s_rax:  byte "rax=", 0
    .s_rbx:  byte " rbx=", 0
    .s_rcx:  byte " rcx=", 0
    .s_rdx:  byte " rdx=", 0
    .s_rsi:  byte "rsi=", 0
    .s_rdi:  byte " rdi=", 0
    .s_rbp:  byte " rbp=", 0
    .s_rsp:  byte " rsp=", 0
    .s_r8:   byte "r8 =", 0
    .s_r9:   byte " r9 =", 0
    .s_r10:  byte " r10=", 0
    .s_r11:  byte " r11=", 0
    .s_r12:  byte "r12=", 0
    .s_r13:  byte " r13=", 0
    .s_r14:  byte " r14=", 0
    .s_r15:  byte " r15=", 0
    .s_rip:  byte "rip=", 0
    .s_orax: byte " orig_rax=", 0
    .s_rfl:  byte " rflags=", 0
    .s_lb:   byte " [", 0
    .s_rb:   byte "]\n", 0
    .f_cf_s: byte "CF ", 0
    .f_pf_s: byte "PF ", 0
    .f_af_s: byte "AF ", 0
    .f_zf_s: byte "ZF ", 0
    .f_sf_s: byte "SF ", 0
    .f_tf_s: byte "TF ", 0
    .f_if_s: byte "IF ", 0
    .f_df_s: byte "DF ", 0
    .f_of_s: byte "OF ", 0
    .f_rf_s: byte "RF ", 0
    .s_cs:   byte "cs =", 0
    .s_ss:   byte " ss =", 0
    .s_ds:   byte " ds =", 0
    .s_es:   byte " es =", 0
    .s_fs:   byte "fs =", 0
    .s_gs:   byte " gs =", 0
    .s_fsb:  byte " fs_base=", 0
    .s_gsb:  byte " gs_base=", 0
    .s_err:  byte "error: failed to read registers\n", 0
end
end
