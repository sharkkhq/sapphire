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
        // FD-classified I/O syscalls: EXEC_REPLAY for internal IPC or exclusive memfd, EMULATE for external
        test rdi, rdi                   // SYS_READ == 0
        jz .chk_fd_io
        cmp rdi, abi.SYS_WRITE
        je .chk_fd_io
        cmp rdi, abi.SYS_CLOSE
        je .chk_fd_io
        cmp rdi, abi.SYS_DUP
        je .chk_fd_io
        cmp rdi, abi.SYS_DUP2
        je .chk_fd_io
        cmp rdi, abi.SYS_DUP3
        je .chk_fd_io
        cmp rdi, abi.SYS_FTRUNCATE
        je .chk_ftrunc

        // Always-emulated syscalls (no real kernel execution on replay)
        cmp rdi, abi.SYS_FSTAT
        je .emulate
        cmp rdi, abi.SYS_POLL
        je .emulate
        cmp rdi, abi.SYS_LSEEK
        je .emulate
        cmp rdi, abi.SYS_ACCESS
        je .emulate
        cmp rdi, abi.SYS_FACCESSAT
        je .emulate
        cmp rdi, abi.SYS_SCHED_YIELD
        je .emulate
        cmp rdi, abi.SYS_NANOSLEEP
        je .emulate
        cmp rdi, abi.SYS_ALARM
        je .emulate
        cmp rdi, abi.SYS_SETITIMER
        je .emulate
        cmp rdi, abi.SYS_GETPID
        je .emulate
        cmp rdi, abi.SYS_GETPPID
        je .emulate
        cmp rdi, abi.SYS_GETTID
        je .emulate
        cmp rdi, abi.SYS_GETUID
        je .emulate
        cmp rdi, abi.SYS_GETEUID
        je .emulate
        cmp rdi, abi.SYS_GETGID
        je .emulate
        cmp rdi, abi.SYS_GETEGID
        je .emulate
        cmp rdi, abi.SYS_UNAME
        je .emulate
        cmp rdi, abi.SYS_WAIT4
        je .emulate
        cmp rdi, abi.SYS_WAITID
        je .emulate
        cmp rdi, abi.SYS_FUTEX
        je .emulate
        cmp rdi, abi.SYS_GETDENTS64
        je .emulate
        cmp rdi, abi.SYS_SET_TID_ADDRESS
        je .emulate
        cmp rdi, abi.SYS_CLOCK_GETTIME
        je .emulate
        cmp rdi, abi.SYS_CLOCK_NANOSLEEP
        je .emulate
        cmp rdi, abi.SYS_EPOLL_CREATE1
        je .emulate
        cmp rdi, abi.SYS_EPOLL_CTL
        je .emulate
        cmp rdi, abi.SYS_EPOLL_WAIT
        je .emulate
        cmp rdi, abi.SYS_EPOLL_PWAIT
        je .emulate
        cmp rdi, abi.SYS_OPENAT
        je .emulate
        cmp rdi, abi.SYS_NEWFSTATAT
        je .emulate
        cmp rdi, abi.SYS_READLINKAT
        je .emulate
        cmp rdi, abi.SYS_PPOLL
        je .emulate
        cmp rdi, abi.SYS_PRLIMIT64
        je .emulate
        cmp rdi, abi.SYS_GETRANDOM
        je .emulate
        cmp rdi, abi.SYS_IO_URING_SETUP
        je .emulate
        cmp rdi, abi.SYS_IO_URING_ENTER
        je .emulate

        // rseq: allow flags 0 or RSEQ_FLAG_UNREGISTER (emulated in tracer; kernel never registers!)
        cmp rdi, abi.SYS_RSEQ
        je .chk_rseq

        // ioctl: whitelist TCGETS only
        cmp rdi, abi.SYS_IOCTL
        je .chk_ioctl

        // fcntl: whitelist F_GETFD / F_GETFL only
        cmp rdi, abi.SYS_FCNTL
        je .chk_fcntl

        // socketpair: whitelist AF_UNIX for intra-tree IPC
        cmp rdi, abi.SYS_SOCKETPAIR
        je .chk_sockpair

        // Syscalls that must execute in the tracee during replay (process tree / IPC / memory / signals / exit)
        cmp rdi, abi.SYS_PIPE
        je .exec_replay
        cmp rdi, abi.SYS_PIPE2
        je .exec_replay
        cmp rdi, abi.SYS_MEMFD_CREATE
        je .exec_replay
        cmp rdi, abi.SYS_FORK
        je .exec_replay
        cmp rdi, abi.SYS_VFORK
        je .exec_replay
        cmp rdi, abi.SYS_CLONE
        je .exec_replay
        cmp rdi, abi.SYS_CLONE3
        je .exec_replay
        cmp rdi, abi.SYS_EXECVE
        je .exec_replay
        cmp rdi, abi.SYS_MMAP
        je .chk_mmap
        cmp rdi, abi.SYS_MPROTECT
        je .exec_replay
        cmp rdi, abi.SYS_MUNMAP
        je .exec_replay
        cmp rdi, abi.SYS_MREMAP
        je .exec_replay
        cmp rdi, abi.SYS_MADVISE
        je .exec_replay
        cmp rdi, abi.SYS_BRK
        je .exec_replay
        cmp rdi, abi.SYS_RT_SIGACTION
        je .exec_replay
        cmp rdi, abi.SYS_RT_SIGPROCMASK
        je .exec_replay
        cmp rdi, abi.SYS_RT_SIGRETURN
        je .exec_replay
        cmp rdi, abi.SYS_ARCH_PRCTL
        je .chk_arch_prctl
        cmp rdi, abi.SYS_EXIT
        je .exec_replay
        cmp rdi, abi.SYS_EXIT_GROUP
        je .exec_replay

        // Everything else is explicitly refused
        jmp .refuse

    .chk_fd_io:
        cmp edx, abi.FD_KIND_INTERNAL_IPC
        je .exec_replay
        cmp edx, abi.FD_KIND_EXCL_MEMFD
        je .exec_replay
        jmp .emulate

    .chk_ftrunc:
        cmp edx, abi.FD_KIND_EXCL_MEMFD
        je .exec_replay
        jmp .emulate

    .chk_rseq:
        // rdx (3rd arg) = flags: allow 0 or RSEQ_FLAG_UNREGISTER(1)
        mov rcx, qword [rsi + pt.UserRegsX64.rdx]
        test rcx, rcx
        jz .emulate
        cmp rcx, abi.RSEQ_FLAG_UNREGISTER
        je .emulate
        jmp .refuse

    .chk_sockpair:
        mov rcx, qword [rsi + pt.UserRegsX64.rdi]
        cmp rcx, abi.AF_UNIX
        je .exec_replay
        jmp .refuse

    .chk_ioctl:
        mov rcx, qword [rsi + pt.UserRegsX64.rsi]
        cmp rcx, abi.TCGETS
        je .emulate
        jmp .refuse

    .chk_fcntl:
        mov rcx, qword [rsi + pt.UserRegsX64.rsi]
        cmp rcx, abi.F_GETFD
        je .emulate
        cmp rcx, abi.F_GETFL
        je .emulate
        jmp .refuse

    .chk_mmap:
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

    .chk_arch_prctl:
        mov rcx, qword [rsi + pt.UserRegsX64.rdi]
        cmp rcx, abi.ARCH_SET_FS
        je .exec_replay
        cmp rcx, abi.ARCH_GET_FS
        je .exec_replay
        jmp .refuse

    .emulate:
        mov eax, abi.SYSCALL_EMULATE
        ret
    .exec_replay:
        mov eax, abi.SYSCALL_EXEC_REPLAY
        ret
    .refuse:
        mov rax, abi.SYSCALL_REFUSE
        ret

    // syscall_output_buf(nr=rdi, entry_regs=rsi, exit_regs=rdx) -> (rax=remote_addr, rdx=byte_len)
    // Computes the memory region written by the kernel for whitelisted syscalls.
    syscall_output_buf:
        mov r8, qword [rdx + pt.UserRegsX64.rax]   // r8 = syscall return value
        // Check if return value is negative errno (-4095..-1)
        cmp r8, -4095
        jae .ob_none

        test rdi, rdi
        je .ob_read
        cmp rdi, abi.SYS_GETRANDOM
        je .ob_getrandom
        cmp rdi, abi.SYS_FSTAT
        je .ob_fstat
        cmp rdi, abi.SYS_NEWFSTATAT
        je .ob_newfstatat
        cmp rdi, abi.SYS_CLOCK_GETTIME
        je .ob_clock
        cmp rdi, abi.SYS_PIPE
        je .ob_pipe
        cmp rdi, abi.SYS_PIPE2
        je .ob_pipe
        cmp rdi, abi.SYS_IOCTL
        je .ob_ioctl
        cmp rdi, abi.SYS_RT_SIGACTION
        je .ob_sigaction
        cmp rdi, abi.SYS_RT_SIGPROCMASK
        je .ob_sigprocmask
        cmp rdi, abi.SYS_SETITIMER
        je .ob_setitimer
        cmp rdi, abi.SYS_UNAME
        je .ob_uname
        cmp rdi, abi.SYS_PRLIMIT64
        je .ob_prlimit64
        cmp rdi, abi.SYS_MMAP
        je .ob_mmap
        cmp rdi, abi.SYS_GETDENTS64
        je .ob_getdents64
        cmp rdi, abi.SYS_READLINKAT
        je .ob_readlinkat
        cmp rdi, abi.SYS_POLL
        je .ob_poll
        cmp rdi, abi.SYS_PPOLL
        je .ob_poll
        cmp rdi, abi.SYS_EPOLL_WAIT
        je .ob_epoll_wait
        cmp rdi, abi.SYS_EPOLL_PWAIT
        je .ob_epoll_wait
        cmp rdi, abi.SYS_WAIT4
        je .ob_wait4
        cmp rdi, abi.SYS_WAITID
        je .ob_waitid
        cmp rdi, abi.SYS_SOCKETPAIR
        je .ob_sockpair
        cmp rdi, abi.SYS_IO_URING_SETUP
        je .ob_iouring_setup
        cmp rdi, abi.SYS_RSEQ
        je .ob_rseq
        jmp .ob_none

    .ob_read:
        test r8, r8
        jle .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rsi]
        mov rdx, r8
        ret

    .ob_getrandom:
        test r8, r8
        jle .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdi]
        mov rdx, r8
        ret

    .ob_fstat:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rsi]
        mov edx, 144
        ret

    .ob_newfstatat:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdx]
        mov edx, 144
        ret

    .ob_clock:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rsi]
        mov edx, 16
        ret

    .ob_pipe:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdi]
        mov edx, 8
        ret

    .ob_ioctl:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdx]
        mov edx, 36
        ret

    .ob_sigaction:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdx]
        test rax, rax
        jz .ob_none
        mov edx, 32
        ret

    .ob_sigprocmask:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdx]
        test rax, rax
        jz .ob_none
        mov rdx, qword [rsi + pt.UserRegsX64.r10]
        ret

    .ob_setitimer:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdx]
        test rax, rax
        jz .ob_none
        mov edx, 32
        ret

    .ob_uname:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdi]
        mov edx, 390
        ret

    .ob_prlimit64:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.r10]
        test rax, rax
        jz .ob_none
        mov edx, 16
        ret

    .ob_mmap:
        // Capture initial bytes for non-anonymous (file-backed) mappings
        mov rcx, qword [rsi + pt.UserRegsX64.r10]
        test rcx, sys.MAP_ANONYMOUS
        jnz .ob_none
        mov rax, r8                     // mapped base address
        mov rdx, qword [rsi + pt.UserRegsX64.rsi]  // length
        ret

    .ob_getdents64:
        test r8, r8
        jle .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rsi]
        mov rdx, r8
        ret

    .ob_readlinkat:
        test r8, r8
        jle .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdx]
        mov rdx, r8
        ret

    .ob_poll:
        test r8, r8
        js .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdi]
        mov rdx, qword [rsi + pt.UserRegsX64.rsi]   // nfds
        shl rdx, 3                                  // * sizeof(struct pollfd) = 8
        ret

    .ob_epoll_wait:
        test r8, r8
        jle .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rsi]
        imul rdx, r8, 12                            // rax * sizeof(struct epoll_event) = 12 (packed on x86-64)
        ret

    .ob_wait4:
        test r8, r8
        jle .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rsi]   // int *wstatus
        test rax, rax
        jz .ob_none
        mov edx, 4
        ret

    .ob_waitid:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdx]   // siginfo_t *infop
        test rax, rax
        jz .ob_none
        mov edx, 128
        ret

    .ob_sockpair:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.r10]   // int sv[2]
        mov edx, 8
        ret

    .ob_iouring_setup:
        test r8, r8
        js .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rsi]   // struct io_uring_params *
        mov edx, abi.IORING_PARAMS_SIZE
        ret

    .ob_rseq:
        test r8, r8
        jnz .ob_none
        mov rax, qword [rsi + pt.UserRegsX64.rdi]   // struct rseq *
        mov edx, 32
        ret

    .ob_none:
        xor eax, eax
        xor edx, edx
        ret

    // syscall_refuse_reason(nr=rdi, entry_regs=rsi) -> rax=cstr reason
    syscall_refuse_reason:
        cmp rdi, abi.SYS_SOCKETPAIR
        je .rr_sock
        cmp rdi, abi.SYS_RSEQ
        je .rr_rseq
        cmp rdi, abi.SYS_SHMGET
        je .rr_shm
        cmp rdi, abi.SYS_SHMAT
        je .rr_shm
        cmp rdi, abi.SYS_MMAP
        je .rr_shm
        cmp rdi, abi.SYS_IO_URING_SETUP
        je .rr_iouring
        cmp rdi, abi.SYS_IO_URING_REGISTER
        je .rr_iouring
        cmp rdi, abi.SYS_IOCTL
        je .rr_ioctl
        cmp rdi, abi.SYS_FCNTL
        je .rr_fcntl
        cmp rdi, abi.SYS_ARCH_PRCTL
        je .rr_archp
        lea rax, [rel s_ref_unknown]
        ret
    .rr_sock:
        lea rax, [rel s_ref_sockpair]
        ret
    .rr_rseq:
        lea rax, [rel s_ref_rseq]
        ret
    .rr_shm:
        lea rax, [rel s_ref_shm]
        ret
    .rr_iouring:
        lea rax, [rel s_ref_iouring]
        ret
    .rr_ioctl:
        lea rax, [rel s_ref_ioctl]
        ret
    .rr_fcntl:
        lea rax, [rel s_ref_fcntl]
        ret
    .rr_archp:
        lea rax, [rel s_ref_archp]
        ret
end
end
