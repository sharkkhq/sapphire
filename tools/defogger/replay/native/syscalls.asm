// tools/defogger/replay/native/syscalls.asm — Whitelisted syscall classifier & output-buffer model
// Dependencies: std/abi/linux.asm, tools/defogger/target/linux/abi/ptrace_x64.asm, abi.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/replay/native/abi.asm" as abi

if_arch x86
    bits 64
end

if_arch x86_64
    contract syscall_classify
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract syscall_output_buf
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract syscall_refuse_reason
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
s_ref_sockpair: byte "socketpair only supported for AF_UNIX intra-tree IPC", 0
s_ref_shm:      byte "MAP_SHARED of non-exclusive file or SysV shm unsupported", 0
s_ref_iouring:  byte "io_uring IORING_SETUP_SQPOLL/IOPOLL or io_uring_register unsupported", 0
s_ref_rseq:     byte "rseq unsupported flags (only 0 or RSEQ_FLAG_UNREGISTER allowed)", 0
s_ref_ioctl:    byte "unsupported ioctl request (only TCGETS whitelisted)", 0
s_ref_fcntl:    byte "unsupported fcntl command (only F_GETFD/F_GETFL whitelisted)", 0
s_ref_archp:    byte "unsupported arch_prctl code (only ARCH_SET_FS/ARCH_GET_FS whitelisted)", 0
s_ref_unknown:  byte "syscall not in deterministic replay whitelist", 0
end

region text, align=16
if_arch x86_64
    // syscall_classify(nr=rdi, entry_regs=rsi, fd_kind=rdx) -> rax=SYSCALL_REFUSE(-1) | SYSCALL_EMULATE(0) | SYSCALL_EXEC_REPLAY(1)
    syscall_classify:
        do native
            let nr @ rdi
            match nr
            // FD-classified I/O syscalls: EXEC_REPLAY for internal IPC or exclusive memfd, EMULATE for external
            when abi.SYS_READ, abi.SYS_WRITE, abi.SYS_CLOSE, abi.SYS_DUP, abi.SYS_DUP2, abi.SYS_DUP3 then
                cmp edx, abi.FD_KIND_INTERNAL_IPC
                je .exec_replay
                cmp edx, abi.FD_KIND_EXCL_MEMFD
                je .exec_replay
                jmp .emulate
            when abi.SYS_FTRUNCATE then
                cmp edx, abi.FD_KIND_EXCL_MEMFD
                je .exec_replay
                jmp .emulate
            // Always-emulated syscalls (no real kernel execution on replay)
            when abi.SYS_FSTAT, abi.SYS_POLL, abi.SYS_LSEEK, abi.SYS_ACCESS, abi.SYS_FACCESSAT, abi.SYS_OPENAT, abi.SYS_NEWFSTATAT, abi.SYS_READLINKAT, abi.SYS_GETDENTS64 goto .emulate
            when abi.SYS_SCHED_YIELD, abi.SYS_NANOSLEEP, abi.SYS_ALARM, abi.SYS_SETITIMER, abi.SYS_CLOCK_GETTIME, abi.SYS_CLOCK_NANOSLEEP goto .emulate
            when abi.SYS_GETPID, abi.SYS_GETPPID, abi.SYS_GETTID, abi.SYS_GETUID, abi.SYS_GETEUID, abi.SYS_GETGID, abi.SYS_GETEGID, abi.SYS_UNAME, abi.SYS_PRLIMIT64, abi.SYS_GETRANDOM goto .emulate
            when abi.SYS_WAIT4, abi.SYS_WAITID, abi.SYS_FUTEX, abi.SYS_SET_TID_ADDRESS, abi.SYS_PPOLL goto .emulate
            when abi.SYS_EPOLL_CREATE1, abi.SYS_EPOLL_CTL, abi.SYS_EPOLL_WAIT, abi.SYS_EPOLL_PWAIT, abi.SYS_IO_URING_SETUP, abi.SYS_IO_URING_ENTER goto .emulate
            // Conditionally whitelisted syscalls
            when abi.SYS_RSEQ then
                // rdx (3rd arg) = flags: allow 0 or RSEQ_FLAG_UNREGISTER(1) (emulated in tracer; kernel never registers!)
                mov rcx, qword [rsi + pt.UserRegsX64.rdx]
                test rcx, rcx
                jz .emulate
                cmp rcx, abi.RSEQ_FLAG_UNREGISTER
                je .emulate
                jmp .refuse
            when abi.SYS_IOCTL then
                mov rcx, qword [rsi + pt.UserRegsX64.rsi]
                cmp rcx, abi.TCGETS
                je .emulate
                jmp .refuse
            when abi.SYS_FCNTL then
                mov rcx, qword [rsi + pt.UserRegsX64.rsi]
                cmp rcx, abi.F_GETFD
                je .emulate
                cmp rcx, abi.F_GETFL
                je .emulate
                jmp .refuse
            when abi.SYS_SOCKETPAIR then
                mov rcx, qword [rsi + pt.UserRegsX64.rdi]
                cmp rcx, abi.AF_UNIX
                je .exec_replay
                jmp .refuse
            when abi.SYS_MMAP then
                // r10 holds mmap flags; allow MAP_PRIVATE, or MAP_SHARED when anonymous or fd_kind != EXTERNAL
                mov rcx, qword [rsi + pt.UserRegsX64.r10]
                test rcx, sys.MAP_PRIVATE
                jnz .exec_replay
                test rcx, sys.MAP_SHARED
                jz .refuse
                test rcx, sys.MAP_ANONYMOUS
                jnz .exec_replay
                test rdx, rdx
                jnz .exec_replay
                jmp .refuse
            when abi.SYS_ARCH_PRCTL then
                mov rcx, qword [rsi + pt.UserRegsX64.rdi]
                cmp rcx, abi.ARCH_SET_FS
                je .exec_replay
                cmp rcx, abi.ARCH_GET_FS
                je .exec_replay
                jmp .refuse
            // Syscalls that must execute in the tracee during replay (process tree / IPC / memory / signals / exit)
            when abi.SYS_PIPE, abi.SYS_PIPE2, abi.SYS_MEMFD_CREATE, abi.SYS_FORK, abi.SYS_VFORK, abi.SYS_CLONE, abi.SYS_CLONE3, abi.SYS_EXECVE goto .exec_replay
            when abi.SYS_MPROTECT, abi.SYS_MUNMAP, abi.SYS_MREMAP, abi.SYS_MADVISE, abi.SYS_BRK goto .exec_replay
            when abi.SYS_RT_SIGACTION, abi.SYS_RT_SIGPROCMASK, abi.SYS_RT_SIGRETURN, abi.SYS_EXIT, abi.SYS_EXIT_GROUP goto .exec_replay
            else goto .refuse
            end
        .emulate:
            mov eax, abi.SYSCALL_EMULATE
            ret
        .exec_replay:
            mov eax, abi.SYSCALL_EXEC_REPLAY
            ret
        .refuse:
            mov rax, abi.SYSCALL_REFUSE
            ret
        end

    // syscall_output_buf(nr=rdi, entry_regs=rsi, exit_regs=rdx) -> (rax=remote_addr, rdx=byte_len)
    // Computes the memory region written by the kernel for whitelisted syscalls.
    syscall_output_buf:
        do native
            let nr @ rdi
            mov r8, qword [rdx + pt.UserRegsX64.rax]   // r8 = syscall return value
            // Check if return value is negative errno (-4095..-1)
            cmp r8, -4095
            jae .ob_none

            match nr
            when abi.SYS_READ, abi.SYS_GETDENTS64 then
                test r8, r8
                jle .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rsi]
                mov rdx, r8
                ret
            when abi.SYS_GETRANDOM then
                test r8, r8
                jle .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdi]
                mov rdx, r8
                ret
            when abi.SYS_FSTAT then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rsi]
                mov edx, 144
                ret
            when abi.SYS_NEWFSTATAT then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdx]
                mov edx, 144
                ret
            when abi.SYS_CLOCK_GETTIME then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rsi]
                mov edx, 16
                ret
            when abi.SYS_PIPE, abi.SYS_PIPE2 then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdi]
                mov edx, 8
                ret
            when abi.SYS_IOCTL then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdx]
                mov edx, 36
                ret
            when abi.SYS_RT_SIGACTION, abi.SYS_SETITIMER then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdx]
                test rax, rax
                jz .ob_none
                mov edx, 32
                ret
            when abi.SYS_RT_SIGPROCMASK then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdx]
                test rax, rax
                jz .ob_none
                mov rdx, qword [rsi + pt.UserRegsX64.r10]
                ret
            when abi.SYS_UNAME then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdi]
                mov edx, 390
                ret
            when abi.SYS_PRLIMIT64 then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.r10]
                test rax, rax
                jz .ob_none
                mov edx, 16
                ret
            when abi.SYS_MMAP then
                // Capture initial bytes for non-anonymous (file-backed) mappings
                mov rcx, qword [rsi + pt.UserRegsX64.r10]
                test rcx, sys.MAP_ANONYMOUS
                jnz .ob_none
                mov rax, r8                     // mapped base address
                mov rdx, qword [rsi + pt.UserRegsX64.rsi]  // length
                ret
            when abi.SYS_READLINKAT then
                test r8, r8
                jle .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdx]
                mov rdx, r8
                ret
            when abi.SYS_POLL, abi.SYS_PPOLL then
                test r8, r8
                js .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdi]
                mov rdx, qword [rsi + pt.UserRegsX64.rsi]   // nfds
                shl rdx, 3                                  // * sizeof(struct pollfd) = 8
                ret
            when abi.SYS_EPOLL_WAIT, abi.SYS_EPOLL_PWAIT then
                test r8, r8
                jle .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rsi]
                imul rdx, r8, 12                            // rax * sizeof(struct epoll_event) = 12 (packed on x86-64)
                ret
            when abi.SYS_WAIT4 then
                test r8, r8
                jle .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rsi]   // int *wstatus
                test rax, rax
                jz .ob_none
                mov edx, 4
                ret
            when abi.SYS_WAITID then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdx]   // siginfo_t *infop
                test rax, rax
                jz .ob_none
                mov edx, 128
                ret
            when abi.SYS_SOCKETPAIR then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.r10]   // int sv[2]
                mov edx, 8
                ret
            when abi.SYS_IO_URING_SETUP then
                test r8, r8
                js .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rsi]   // struct io_uring_params *
                mov edx, abi.IORING_PARAMS_SIZE
                ret
            when abi.SYS_RSEQ then
                test r8, r8
                jnz .ob_none
                mov rax, qword [rsi + pt.UserRegsX64.rdi]   // struct rseq *
                mov edx, 32
                ret
            end
        .ob_none:
            xor eax, eax
            xor edx, edx
            ret
        end

    // syscall_refuse_reason(nr=rdi, entry_regs=rsi) -> rax=cstr reason
    syscall_refuse_reason:
        do native
            let nr @ rdi
            match nr
            when abi.SYS_SOCKETPAIR then
                lea rax, [rel s_ref_sockpair]
            when abi.SYS_RSEQ then
                lea rax, [rel s_ref_rseq]
            when abi.SYS_SHMGET, abi.SYS_SHMAT, abi.SYS_MMAP then
                lea rax, [rel s_ref_shm]
            when abi.SYS_IO_URING_SETUP, abi.SYS_IO_URING_REGISTER then
                lea rax, [rel s_ref_iouring]
            when abi.SYS_IOCTL then
                lea rax, [rel s_ref_ioctl]
            when abi.SYS_FCNTL then
                lea rax, [rel s_ref_fcntl]
            when abi.SYS_ARCH_PRCTL then
                lea rax, [rel s_ref_archp]
            else
                lea rax, [rel s_ref_unknown]
            end
            ret
        end
end
end
