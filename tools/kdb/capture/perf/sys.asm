// tools/kdb/capture/perf/sys.asm — Layer 1: Direct Linux x86-64 syscalls for perf capture
// Dependencies: tools/kdb/capture/perf/abi.asm
// Regions: text

import "abi.asm" as pabi

if_arch x86
    bits 64
end

if_arch x86_64
    contract sys_perf_event_open
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_ioctl
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_mmap
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_munmap
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_read
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_close
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_openat_ro
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_fork
        inputs    none
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_execve
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_wait4
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_ptrace
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_kill
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_poll
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_clock_monotonic_ns
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 32
        stack_net 0
    end
    contract sys_read_clock_cal_pair
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract perf_discover_pmu_type
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract perf_spawn_stopped
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // sys_perf_event_open(rdi=attr*, rsi=pid, rdx=cpu, rcx=group_fd, r8=flags) -> rax=fd or -errno
    sys_perf_event_open:
        mov r10, rcx
        mov eax, pabi.SYS_PERF_EVENT_OPEN
        syscall
        ret

    // sys_ioctl(rdi=fd, rsi=req, rdx=arg) -> rax
    sys_ioctl:
        mov eax, pabi.SYS_IOCTL
        syscall
        ret

    // sys_mmap(rdi=addr, rsi=len, rdx=prot, rcx=flags, r8=fd, r9=off) -> rax
    sys_mmap:
        mov r10, rcx
        mov eax, pabi.SYS_MMAP
        syscall
        ret

    // sys_munmap(rdi=addr, rsi=len) -> rax
    sys_munmap:
        mov eax, pabi.SYS_MUNMAP
        syscall
        ret

    // sys_read(rdi=fd, rsi=buf, rdx=len) -> rax
    sys_read:
        mov eax, pabi.SYS_READ
        syscall
        ret

    // sys_close(rdi=fd) -> rax
    sys_close:
        mov eax, pabi.SYS_CLOSE
        syscall
        ret

    // sys_openat_ro(rdi=path_cstr) -> rax=fd or -errno
    sys_openat_ro:
        mov rsi, rdi
        mov edi, pabi.AT_FDCWD
        mov edx, pabi.O_RDONLY | pabi.O_CLOEXEC
        xor r10d, r10d
        mov eax, pabi.SYS_OPENAT
        syscall
        ret

    // sys_fork() -> rax=pid
    sys_fork:
        mov eax, pabi.SYS_FORK
        syscall
        ret

    // sys_execve(rdi=path, rsi=argv, rdx=envp) -> rax
    sys_execve:
        mov eax, pabi.SYS_EXECVE
        syscall
        ret

    // sys_wait4(rdi=pid, rsi=wstatus*, rdx=options, rcx=rusage*) -> rax
    sys_wait4:
        mov r10, rcx
        mov eax, pabi.SYS_WAIT4
        syscall
        ret

    // sys_ptrace(rdi=req, rsi=pid, rdx=addr, rcx=data) -> rax
    sys_ptrace:
        mov r10, rcx
        mov eax, pabi.SYS_PTRACE
        syscall
        ret

    // sys_kill(rdi=pid, rsi=sig) -> rax
    sys_kill:
        mov eax, pabi.SYS_KILL
        syscall
        ret

    // sys_poll(rdi=fds*, rsi=nfds, rdx=timeout_ms) -> rax
    sys_poll:
        mov eax, pabi.SYS_POLL
        syscall
        ret

    // sys_clock_monotonic_ns() -> rax=monotonic ns
    sys_clock_monotonic_ns:
        sub rsp, 24
        mov edi, pabi.LINUX_CLOCK_MONOTONIC
        mov rsi, rsp
        mov eax, pabi.SYS_CLOCK_GETTIME
        syscall
        mov rax, qword [rsp]
        imul rax, rax, 1000000000
        add rax, qword [rsp + 8]
        add rsp, 24
        ret

    // sys_read_clock_cal_pair(rdi=out_u64x3*) -> rax=0
    // Writes: [0]=mono_ns_before, [8]=tsc_mid, [16]=mono_ns_after
    // Bracketed CLOCK_MONOTONIC <-> RDTSC calibration pair.
    sys_read_clock_cal_pair:
        push rbx
        sub rsp, 32
        mov rbx, rdi

        // t_before = CLOCK_MONOTONIC
        call sys_clock_monotonic_ns
        mov qword [rbx], rax

        // Serialized RDTSC
        lfence
        rdtsc
        shl rdx, 32
        or rax, rdx
        mov qword [rbx + 8], rax

        // t_after = CLOCK_MONOTONIC
        call sys_clock_monotonic_ns
        mov qword [rbx + 16], rax

        xor eax, eax
        add rsp, 32
        pop rbx
        ret

    // perf_discover_pmu_type(rdi=sysfs_path_cstr) -> rax=pmu_type (>0) or -1 on error
    perf_discover_pmu_type:
        push rbx
        sub rsp, 64
        call sys_openat_ro
        test rax, rax
        js .pd_err
        mov rbx, rax                    // fd

        mov rdi, rbx
        mov rsi, rsp
        mov edx, 31
        call sys_read
        mov r8, rax                     // bytes read

        mov rdi, rbx
        call sys_close

        cmp r8, 1
        jl .pd_err

        // Parse decimal digits from [rsp..rsp+r8)
        xor eax, eax
        xor ecx, ecx
        xor r9d, r9d                    // saw_digit
    .pd_loop:
        cmp rcx, r8
        jae .pd_done
        movzx edx, byte [rsp + rcx]
        cmp edx, '0'
        jb .pd_done
        cmp edx, '9'
        ja .pd_done
        sub edx, '0'
        imul rax, rax, 10
        add rax, rdx
        mov r9d, 1
        inc rcx
        jmp .pd_loop
    .pd_done:
        test r9d, r9d
        jz .pd_err
        add rsp, 64
        pop rbx
        ret
    .pd_err:
        mov rax, -1
        add rsp, 64
        pop rbx
        ret

    // perf_spawn_stopped(rdi=path_cstr, rsi=argv*, rdx=envp*) -> rax=child_pid (>0) or -errno
    // Forks child, child does PTRACE_TRACEME + execve; parent waits for initial SIGTRAP.
    // Child is paused at entry point with 0 user instructions executed yet.
    perf_spawn_stopped:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 24                     // [rsp] = wstatus (i32)

        mov r12, rdi                    // path
        mov r13, rsi                    // argv
        mov r14, rdx                    // envp

        call sys_fork
        test rax, rax
        js .ps_ret
        jz .ps_child

        // Parent: wait for child's initial exec SIGTRAP
        mov rbx, rax                    // child pid
        mov rdi, rbx
        mov rsi, rsp
        xor edx, edx
        xor ecx, ecx
        call sys_wait4
        test rax, rax
        js .ps_ret

        // Verify child stopped (WIFSTOPPED: (status & 0x7f) == 0x7f)
        mov eax, dword [rsp]
        and eax, 0x7f
        cmp eax, 0x7f
        jne .ps_bad
        mov rax, rbx
        jmp .ps_ret

    .ps_bad:
        mov rax, -5                     // -EIO (child exited early / exec failed)
        jmp .ps_ret

    .ps_child:
        // Child: request PTRACE_TRACEME then execve
        xor edi, edi                    // PTRACE_TRACEME = 0
        xor esi, esi
        xor edx, edx
        xor ecx, ecx
        call sys_ptrace

        mov rdi, r12
        mov rsi, r13
        mov rdx, r14
        call sys_execve

        // execve failed -> exit 127
        mov edi, 127
        mov eax, pabi.SYS_EXIT
        syscall

    .ps_ret:
        add rsp, 24
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
