// tools/kdb/target/linux/ptrace.asm — Linux x86-64 ptrace target lifecycle, wait4 decoding, stepping, regs
// Dependencies: std/abi/linux.asm, std/os/linux.asm, tools/kdb/api/types.asm,
//               tools/kdb/core/effects.asm, tools/kdb/target/linux/abi/ptrace_x64.asm,
//               tools/kdb/platform/linux/sys.asm, tools/kdb/platform/linux/io.asm,
//               tools/kdb/target/linux/breakpoints.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "../../api/types.asm" as kapi
import "../../core/effects.asm" as eff
import "abi/ptrace_x64.asm" as pt
import "../../platform/linux/sys.asm" as psys
import "../../platform/linux/io.asm" as io
import "breakpoints.asm" as bpt

if_arch x86
    bits 64
end

if_arch x86_64
    contract get_regs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract set_regs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract launch
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract attach
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract kill_target
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract wait_and_decode
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract step_one
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract cont
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 544
        stack_net 0
    end
    contract print_regs
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 352
        stack_net 0
    end
end

region text
if_arch x86_64
    // get_regs(pid=rdi, regs_buf=rsi) -> rax=0_or_neg_errno
    get_regs:
        sub rsp, 16
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], pt.UserRegsX64.SIZE
        mov rsi, rdi            // pid
        mov edi, pt.PTRACE_GETREGSET
        mov edx, pt.NT_PRSTATUS
        mov rcx, rsp
        call psys.ptrace
        add rsp, 16
        ret

    // set_regs(pid=rdi, regs_buf=rsi) -> rax=0_or_neg_errno
    set_regs:
        sub rsp, 16
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], pt.UserRegsX64.SIZE
        mov rsi, rdi            // pid
        mov edi, pt.PTRACE_SETREGSET
        mov edx, pt.NT_PRSTATUS
        mov rcx, rsp
        call psys.ptrace
        add rsp, 16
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
        je .wait_init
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
        mov rax, qword [rsp + 16 + pt.UserRegsX64.rip]
        mov qword [rbx + kapi.TargetCtx.last_rip], rax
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

    // attach(ctx=rdi, pid=rsi) -> rax=0_or_neg_errno
    // Uses PTRACE_SEIZE (without EXITKILL) + PTRACE_INTERRUPT + wait4
    attach:
        push rbx
        push r12
        sub rsp, 240
        mov rbx, rdi            // ctx
        mov r12, rsi            // pid
        test r12d, r12d
        jle .inval

        // PTRACE_SEIZE(pid, 0, options) — NO PTRACE_O_EXITKILL on attach!
        mov edi, pt.PTRACE_SEIZE
        mov esi, r12d
        xor edx, edx
        mov ecx, pt.PTRACE_O_TRACEEXEC | pt.PTRACE_O_TRACECLONE | pt.PTRACE_O_TRACEFORK | pt.PTRACE_O_TRACEVFORK | pt.PTRACE_O_TRACESYSGOOD
        call psys.ptrace
        test rax, rax
        js .out

        // PTRACE_INTERRUPT(pid, 0, 0)
        mov edi, pt.PTRACE_INTERRUPT
        mov esi, r12d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .out

    .w_lp:
        mov edi, r12d
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .w_lp
        test rax, rax
        js .out

        mov dword [rbx + kapi.TargetCtx.pid], r12d
        mov dword [rbx + kapi.TargetCtx.attached], 1
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_INTERRUPT

        // Read RIP
        mov edi, r12d
        lea rsi, [rsp + 16]
        call get_regs
        test rax, rax
        js .out
        mov rax, qword [rsp + 16 + pt.UserRegsX64.rip]
        mov qword [rbx + kapi.TargetCtx.last_rip], rax
        xor eax, eax
        jmp .out
    .inval:
        mov rax, -sys.ESRCH
    .out:
        add rsp, 240
        pop r12
        pop rbx
        ret

    // detach(ctx=rdi) -> rax=0_or_neg_errno
    // Restores all SW/HW breakpoints before detaching
    detach:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + kapi.TargetCtx.pid], 0
        je .no_tgt
        mov rdi, rbx
        call bpt.restore_all
        mov edi, pt.PTRACE_DETACH
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_NONE
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        pop rbx
        ret
    .no_tgt:
        mov rax, -sys.ESRCH
        pop rbx
        ret

    // kill_target(ctx=rdi) -> rax=0_or_neg_errno
    kill_target:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        test edi, edi
        jz .no_tgt
        mov esi, pt.SIGKILL
        call psys.kill
    .reap:
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .reap
        mov dword [rbx + kapi.TargetCtx.pid], 0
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

    // wait_and_decode(ctx=rdi) -> rax=STOP_*
    // Waits for target state change, decodes exit/killed/stopped/ptrace-events/SIGTRAP
    wait_and_decode:
        push rbx
        push r12
        push r13
        sub rsp, 384            // [rsp+0]=status, [rsp+8]=dr6, [rsp+16..143]=siginfo(128B), [rsp+144..359]=UserRegsX64(216B)
        mov rbx, rdi
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0

    .w_lp:
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .w_lp
        test rax, rax
        js .err_exit

        mov r12d, dword [rsp]   // status

        // Stopped? (status & 0xFF) == 0x7F
        mov eax, r12d
        and eax, 0xff
        cmp eax, 0x7f
        je .stopped

        // Exited? (status & 0x7F) == 0
        mov eax, r12d
        and eax, 0x7f
        jz .exited

        // Killed by signal
        mov dword [rbx + kapi.TargetCtx.stop_sig], eax
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_KILLED
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_EXITED
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov eax, kapi.STOP_KILLED
        jmp .out

    .exited:
        mov eax, r12d
        shr eax, 8
        and eax, 0xff
        mov dword [rbx + kapi.TargetCtx.stop_sig], eax
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_EXITED
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_EXITED
        mov dword [rbx + kapi.TargetCtx.pid], 0
        mov eax, kapi.STOP_EXITED
        jmp .out

    .stopped:
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
        // Read regs so last_rip is always fresh
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        lea rsi, [rsp + 144]
        call get_regs
        mov rax, qword [rsp + 144 + pt.UserRegsX64.rip]
        mov qword [rbx + kapi.TargetCtx.last_rip], rax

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
        // PTRACE_EVENT_CLONE (3) — M0 refuses multithread cleanly!
        cmp eax, pt.PTRACE_EVENT_CLONE
        je .ev_clone
        // PTRACE_EVENT_EXEC (4)
        cmp eax, pt.PTRACE_EVENT_EXEC
        je .ev_exec
        // Any other ptrace event != 0
        test eax, eax
        jnz .ev_stop

        // Ordinary signal stop: check if SIGTRAP
        cmp r13d, pt.SIGTRAP
        jne .other_sig

        // Inspect siginfo via PTRACE_GETSIGINFO
        mov edi, pt.PTRACE_GETSIGINFO
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        lea rcx, [rsp + 16]
        call psys.ptrace
        mov eax, dword [rsp + 16 + pt.SIGINFO_CODE]
        // Negative/zero si_code (e.g., kill/tgkill) is ALWAYS an application signal!
        test eax, eax
        jle .app_trap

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

        // Owned SW breakpoint hit!
        mov r13, rax            // BpEntry*
        add dword [r13 + kapi.BpEntry.hits], 1
        mov eax, dword [r13 + kapi.BpEntry.id]
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], eax
        // Rewind RIP by 1 and write back via SETREGSET
        mov r12, qword [rsp + 144 + pt.UserRegsX64.rip]
        lea r13, [r12 - 1]
        mov qword [rsp + 144 + pt.UserRegsX64.rip], r13
        mov qword [rbx + kapi.TargetCtx.last_rip], r13
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        lea rsi, [rsp + 144]
        call set_regs
        // Record RIP rewind in effect ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_RIP_REWIND
        mov rdx, r13
        mov rcx, r12
        mov r8, r13
        call eff.record
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_SW_BP
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_SW_BP
        jmp .out

    .chk_hw:
        // Read DR6 via PTRACE_PEEKUSER(pid, USER_DR6_OFF, &dr6)
        mov qword [rsp + 8], 0
        mov edi, pt.PTRACE_PEEKUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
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
        mov eax, 1
        mov ecx, r13d
        shl eax, cl
        test r12d, eax
        jz .hw_next
        mov rdi, rbx
        mov rsi, r13
        call bpt.find_hw_by_slot
        test rax, rax
        jz .hw_next
        // Owned HW breakpoint hit!
        mov r13, rax
        add dword [r13 + kapi.BpEntry.hits], 1
        mov eax, dword [r13 + kapi.BpEntry.id]
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], eax
        // Clear DR6 status bits (baseline 0xFFFF0FF0)
        mov edi, pt.PTRACE_POKEUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        mov edx, pt.USER_DR6_OFF
        mov ecx, pt.DR6_BASELINE
        call psys.ptrace
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_HW_BP
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_HW_BP
        jmp .out
    .hw_next:
        inc r13d
        jmp .hw_lp

    .chk_step:
        // TRAP_TRACE (2) is single-step completion
        mov eax, dword [rsp + 16 + pt.SIGINFO_CODE]
        cmp eax, pt.TRAP_TRACE
        jne .app_trap
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_STEP
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_STEP
        jmp .out

    .app_trap:
        // Application-owned SIGTRAP (deliberate int3 or kill(SIGTRAP)) — do NOT rewind RIP!
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_APP_TRAP
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], pt.SIGTRAP
        mov eax, kapi.STOP_APP_TRAP
        jmp .out

    .other_sig:
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_SIGNAL
        mov dword [rbx + kapi.TargetCtx.stop_sig], r13d
        mov dword [rbx + kapi.TargetCtx.pending_sig], r13d
        mov eax, kapi.STOP_SIGNAL
        jmp .out

    .ev_stop:
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_INTERRUPT
        mov dword [rbx + kapi.TargetCtx.stop_sig], r13d
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_INTERRUPT
        jmp .out

    .ev_exec:
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_EXEC
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_EXEC
        jmp .out

    .ev_clone:
        mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_CLONE_REFUSED
        mov dword [rbx + kapi.TargetCtx.stop_sig], pt.SIGTRAP
        mov dword [rbx + kapi.TargetCtx.pending_sig], 0
        mov eax, kapi.STOP_CLONE_REFUSED
        jmp .out

    .err_exit:
        mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_NONE
        mov dword [rbx + kapi.TargetCtx.pid], 0
        xor eax, eax            // STOP_NONE = 0
    .out:
        add rsp, 384
        pop r13
        pop r12
        pop rbx
        ret

    // step_one(ctx=rdi) -> rax=STOP_*
    // Handles stepping over owned SW or HW breakpoints transparently (restore -> step -> reinsert)
    step_one:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        xor r12d, r12d          // saved sw bp entry
        xor r13d, r13d          // saved hw bp entry

        // If stopped at owned SW BP, temporarily restore original byte
        mov esi, dword [rbx + kapi.TargetCtx.stopped_sw_bp]
        test esi, esi
        jz .chk_hw
        mov rdi, rbx
        call bpt.find_by_id
        test rax, rax
        jz .chk_hw
        mov r12, rax
        mov rdi, rbx
        mov rsi, r12
        call bpt.temp_disable_sw

    .chk_hw:
        // If stopped at owned HW BP, temporarily disable its DR slot
        mov esi, dword [rbx + kapi.TargetCtx.stopped_hw_bp]
        test esi, esi
        jz .do_step
        mov rdi, rbx
        call bpt.find_by_id
        test rax, rax
        jz .do_step
        mov r13, rax
        mov rdi, rbx
        mov rsi, r13
        call bpt.temp_disable_hw

    .do_step:
        mov edi, pt.PTRACE_SINGLESTEP
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        mov ecx, dword [rbx + kapi.TargetCtx.pending_sig]
        call psys.ptrace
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
    .reen_hw:
        test r13, r13
        jz .done_step
        push rdx
        mov rdi, rbx
        mov rsi, r13
        call bpt.temp_reenable_hw
        pop rdx
    .done_step:
        mov rax, rdx
        pop r13
        pop r12
        pop rbx
        ret

    // cont(ctx=rdi) -> rax=STOP_*
    // If stopped at owned SW/HW BP, steps over it first, then PTRACE_CONT + wait_and_decode
    cont:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        jne .step_first
        cmp dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        je .do_cont
    .step_first:
        mov rdi, rbx
        call step_one
        // If step exited/killed/hit another BP/signal, stop here
        cmp eax, kapi.STOP_STEP
        jne .out
    .do_cont:
        mov edi, pt.PTRACE_CONT
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        xor edx, edx
        mov ecx, dword [rbx + kapi.TargetCtx.pending_sig]
        call psys.ptrace
        mov rdi, rbx
        call wait_and_decode
    .out:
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
        test r12d, 1 << 0
        jz .f_pf
        lea rdi, [.f_cf_s]
        call io.write_cstr
    .f_pf:
        test r12d, 1 << 2
        jz .f_af
        lea rdi, [.f_pf_s]
        call io.write_cstr
    .f_af:
        test r12d, 1 << 4
        jz .f_zf
        lea rdi, [.f_af_s]
        call io.write_cstr
    .f_zf:
        test r12d, 1 << 6
        jz .f_sf
        lea rdi, [.f_zf_s]
        call io.write_cstr
    .f_sf:
        test r12d, 1 << 7
        jz .f_tf
        lea rdi, [.f_sf_s]
        call io.write_cstr
    .f_tf:
        test r12d, 1 << 8
        jz .f_if
        lea rdi, [.f_tf_s]
        call io.write_cstr
    .f_if:
        test r12d, 1 << 9
        jz .f_df
        lea rdi, [.f_if_s]
        call io.write_cstr
    .f_df:
        test r12d, 1 << 10
        jz .f_of
        lea rdi, [.f_df_s]
        call io.write_cstr
    .f_of:
        test r12d, 1 << 11
        jz .f_rf
        lea rdi, [.f_of_s]
        call io.write_cstr
    .f_rf:
        test r12d, 1 << 16
        jz .f_end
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

    .err:
        lea rdi, [.s_err]
        call io.write_cstr
    .done:
        add rsp, 224
        pop r12
        pop rbx
        ret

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
