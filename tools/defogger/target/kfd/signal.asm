// tools/defogger/target/kfd/signal.asm — Async-Signal-Safe KFD Cleanup Signal Handlers (Linux x86-64)
// Installs an alternate signal stack (sigaltstack) and rt_sigaction handlers for:
//   - Termination/async signals: SIGTERM(15), SIGINT(2), SIGHUP(1), SIGPIPE(13)
//   - Fatal synchronous signals: SIGSEGV(11), SIGBUS(7), SIGFPE(8), SIGILL(4), SIGABRT(6)
// On signal delivery, runs the KFD finally-path (RESUME_QUEUES -> SET_WAVE_LAUNCH_MODE(NORMAL)
// -> DBG_TRAP DISABLE -> close pipe/kfd fds) before exiting via exit_group(128 + signum).
// The live command loop owns CPU cleanup for SIGINT, SIGHUP, SIGTERM and attached SIGPIPE.
//
// Zero libc, zero heap allocation, atomic re-entrancy guard, 100% offline testable via
// kfd_sig_set_test_mode(1) + mock KfdOpsVtable.

import "defogger/target/kfd/client.asm" as kfd
import "defogger/api/types.asm" as kapi
import "std/abi/linux.asm" as sys
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys

if_arch x86
    bits 64
end

// Linux x86-64 signal syscalls & constants
SYS_RT_SIGACTION = 13
SYS_RT_SIGRETURN = 15
SYS_GETPID       = 39
SYS_KILL         = 62
SYS_SIGALTSTACK  = 131
SYS_EXIT_GROUP   = 231

KFD_SIGHUP  = 1
KFD_SIGINT  = 2
KFD_SIGILL  = 4
KFD_SIGABRT = 6
KFD_SIGBUS  = 7
KFD_SIGFPE  = 8
KFD_SIGSEGV = 11
KFD_SIGPIPE = 13
KFD_SIGTERM = 15

KFD_SA_RESTORER  = 0x04000000
KFD_SA_ONSTACK   = 0x08000000
KFD_SA_RESETHAND = 0x80000000

KFD_ALTSTACK_SIZE = 16384

// Mask of all handled signals (blocks nested delivery during cleanup)
KFD_SIG_BLOCK_MASK = (1 << (KFD_SIGHUP - 1)) | (1 << (KFD_SIGINT - 1)) | (1 << (KFD_SIGILL - 1)) | (1 << (KFD_SIGABRT - 1)) | (1 << (KFD_SIGBUS - 1)) | (1 << (KFD_SIGFPE - 1)) | (1 << (KFD_SIGSEGV - 1)) | (1 << (KFD_SIGPIPE - 1)) | (1 << (KFD_SIGTERM - 1))

struct KernelSigAction
    sa_handler:  u64            // +0
    sa_flags:    u64            // +8
    sa_restorer: u64            // +16
    sa_mask:     u64            // +24
end
assert KernelSigAction.SIZE == 32

struct SigAltStack
    ss_sp:    u64               // +0
    ss_flags: i32               // +8
    _pad:     i32               // +12
    ss_size:  u64               // +16
end
assert SigAltStack.SIZE == 24

if_arch x86_64
    contract install
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end

    contract set_test_mode
        inputs    rdi
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    contract get_last_signum
        inputs    none
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    contract raise_self
        inputs    rdi
        outputs   rax
        clobbers  rcx, rsi, rdi, r11, flags
        stack_max 0
        stack_net 0
    end

    contract handler
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end


end

region rodata, align=8
kfd_sig_list:
    dword KFD_SIGTERM, KFD_SIGINT, KFD_SIGHUP, KFD_SIGPIPE
    dword KFD_SIGSEGV, KFD_SIGBUS, KFD_SIGFPE, KFD_SIGILL, KFD_SIGABRT
KFD_SIG_COUNT = 9
end

region data, align=8
g_kfd_sig_sess:        qword 0
g_kfd_sig_in_progress: dword 0
g_kfd_sig_test_mode:   dword 0
g_kfd_sig_last_signum: dword 0
g_pipe_failed:         dword 0
g_cpu_ctx:             qword 0
g_pipe_quit:           qword 0
end

region text, align=16
if_arch x86_64

    // Signal trampoline required by Linux x86-64 rt_sigaction (SA_RESTORER)
    restorer:
        mov eax, SYS_RT_SIGRETURN
        syscall

    // kfd_sig_set_test_mode(mode=rdi)
    set_test_mode:
        mov dword [rel g_kfd_sig_test_mode], edi
        mov dword [rel g_kfd_sig_last_signum], 0
        mov dword [rel g_kfd_sig_in_progress], 0
        ret

    // kfd_sig_get_last_signum() -> rax
    get_last_signum:
        mov eax, dword [rel g_kfd_sig_last_signum]
        ret

    // kfd_sig_raise_self(signum=rdi) -> rax = 0 or -errno
    raise_self:
        mov esi, edi
        mov eax, SYS_GETPID
        syscall
        mov edi, eax
        mov eax, SYS_KILL
        syscall
        ret

    // kfd_sig_handler(signum=rdi)
    // KFD teardown remains inline for fatal synchronous faults. CPU termination
    // and SIGPIPE only record a handoff; ptrace/heap/breakpoint mutation is unsafe
    // in a signal handler and is performed at a synchronous command boundary.
    handler:
        frame save rbx, align 16
            mov ebx, edi
            // Re-entrancy guard (all handled signals are also masked in sa_mask + SA_RESETHAND)
            cmp dword [rel g_kfd_sig_in_progress], 0
            jne .reentered
            mov dword [rel g_kfd_sig_in_progress], 1

            mov dword [rel g_kfd_sig_last_signum], ebx
            mov rdi, qword [rel g_kfd_sig_sess]
            test rdi, rdi
            jz .after_detach
            cmp dword [rdi + kfd.KfdSession.attached], 0
            je .after_detach
            call kfd.detach
        .after_detach:
            cmp dword [rel g_kfd_sig_test_mode], 0
            jne .test_ret
            cmp ebx, KFD_SIGPIPE
            je .pipe
            cmp ebx, KFD_SIGINT
            je .cpu_exit
            cmp ebx, KFD_SIGTERM
            je .cpu_exit
            cmp ebx, KFD_SIGHUP
            jne .reentered
        .cpu_exit:
            // Publish only after all handler-local GPU work is complete. A
            // second signal may not erase the first request.
            mov rdx, qword [rel g_cpu_ctx]
            test rdx, rdx
            jz .reentered
            xor eax, eax
            lock cmpxchg dword [rdx + kapi.TargetCtx.host_signal], ebx
            jne .test_ret
            mov rax, qword [rel g_pipe_quit]
            mov dword [rax], 1
            // Wake the CLI even when the signal arrived between testing
            // the quit flag and entering read. No new commands are accepted.
            xor edi, edi
            mov eax, sys.SYS_CLOSE
            syscall
            // Wake a seized target if wait4 has not been entered yet. All
            // ledger mutation and detach still run on the normal exit path.
            cmp dword [rdx + kapi.TargetCtx.attached], 0
            je .test_ret
            mov esi, dword [rdx + kapi.TargetCtx.pid]
            test esi, esi
            jz .test_ret
            mov edi, pt.PTRACE_INTERRUPT
            xor edx, edx
            xor ecx, ecx
            call psys.ptrace
            jmp .test_ret
        .pipe:
            mov rax, qword [rel g_cpu_ctx]
            test rax, rax
            jz .reentered
            cmp dword [rax + kapi.TargetCtx.attached], 0
            je .reentered
            mov rax, qword [rel g_pipe_quit]
            mov dword [rax], 1
            mov dword [rel g_pipe_failed], 1
            jmp .test_ret
        .reentered:
            lea edi, [rbx + 128]
            mov eax, SYS_EXIT_GROUP
            syscall
        .test_ret:
            mov dword [rel g_kfd_sig_in_progress], 0
        end
        ret

    // kfd_sig_install(sess=rdi, altstack_buf=rsi, altstack_size=rdx) -> rax = 0 or -errno
    install:
        frame save rbx, r12, locals(ss: SigAltStack, sa: KernelSigAction), align 16
            mov qword [rel g_kfd_sig_sess], rdi
            mov dword [rel g_kfd_sig_in_progress], 0
            mov dword [rel g_kfd_sig_last_signum], 0

            // 1. Install alternate signal stack if provided
            test rsi, rsi
            jz .skip_alt
            mov qword [rsp + frame.ss + SigAltStack.ss_sp], rsi
            mov dword [rsp + frame.ss + SigAltStack.ss_flags], 0
            mov dword [rsp + frame.ss + SigAltStack._pad], 0
            mov qword [rsp + frame.ss + SigAltStack.ss_size], rdx
            lea rdi, [rsp + frame.ss]
            xor esi, esi
            mov eax, SYS_SIGALTSTACK
            syscall
            test rax, rax
            js .done
        .skip_alt:
            // 2. Prepare KernelSigAction
            lea rax, [rel handler]
            mov qword [rsp + frame.sa + KernelSigAction.sa_handler], rax
            lea rax, [rel restorer]
            mov qword [rsp + frame.sa + KernelSigAction.sa_restorer], rax
            mov eax, KFD_SIG_BLOCK_MASK
            mov qword [rsp + frame.sa + KernelSigAction.sa_mask], rax

            // 3. Install for every signal in kfd_sig_list
            xor ebx, ebx
            lea r12, [rel kfd_sig_list]
        .lp:
            cmp ebx, KFD_SIG_COUNT
            jae .ok
            mov edi, dword [r12 + rbx * 4]
            // The current command may write more than once after EPIPE.
            // Keep the altstack, signal mask and reentrancy guard in force.
            mov eax, KFD_SA_RESTORER | KFD_SA_ONSTACK | KFD_SA_RESETHAND
            cmp edi, KFD_SIGINT
            je .repeatable
            cmp edi, KFD_SIGTERM
            je .repeatable
            cmp edi, KFD_SIGHUP
            je .repeatable
            cmp edi, KFD_SIGPIPE
            jne .flags
            cmp qword [rel g_cpu_ctx], 0
            je .flags
        .repeatable:
            mov eax, KFD_SA_RESTORER | KFD_SA_ONSTACK
        .flags:
            mov qword [rsp + frame.sa + KernelSigAction.sa_flags], rax
            lea rsi, [rsp + frame.sa]
            xor edx, edx
            mov r10d, 8                 // sizeof(kernel_sigset_t) = 8
            mov eax, SYS_RT_SIGACTION
            syscall
            test rax, rax
            js .done
            inc ebx
            jmp .lp
        .ok:
            xor eax, eax
        .done:
        end
        ret
end
end
