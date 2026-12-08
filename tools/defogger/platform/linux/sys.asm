// tools/defogger/platform/linux/sys.asm — Linux x86-64 process/ptrace/memory syscalls
// Dependencies: std/abi/linux.asm, tools/defogger/target/linux/abi/ptrace_x64.asm
// Regions: text

import "defogger/target/linux/abi/ptrace_x64.asm" as pt

if_arch x86
    bits 64
end

if_arch x86_64
    contract fork
        inputs    none
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract execve
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract wait4
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kill
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ptrace
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract process_vm_readv
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract tgkill
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract perf_event_open
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract mmap
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract mprotect
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract munmap
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // fork() -> pid (0 in child, >0 in parent, <0 -errno)
    fork:
        mov eax, pt.SYS_FORK
        syscall
        ret

    // execve(path=rdi, argv=rsi, envp=rdx) -> -errno on failure
    execve:
        mov eax, pt.SYS_EXECVE
        syscall
        ret

    // wait4(pid=rdi, wstatus=rsi, options=rdx, rusage=rcx) -> pid or -errno
    wait4:
        mov r10, rcx
        mov eax, pt.SYS_WAIT4
        syscall
        ret

    // kill(pid=rdi, sig=rsi) -> 0 or -errno
    kill:
        mov eax, pt.SYS_KILL
        syscall
        ret

    // ptrace(req=rdi, pid=rsi, addr=rdx, data=rcx) -> result or -errno
    ptrace:
        mov r10, rcx
        mov eax, pt.SYS_PTRACE
        syscall
        ret

    // process_vm_readv(pid=rdi, liov=rsi, liovcnt=rdx, riov=rcx, riovcnt=r8, flags=r9) -> bytes or -errno
    process_vm_readv:
        mov r10, rcx
        mov eax, pt.SYS_PROCESS_VM_READV
        syscall
        ret

    // tgkill(tgid=rdi, tid=rsi, sig=rdx) -> 0 or -errno
    tgkill:
        mov eax, pt.SYS_TGKILL
        syscall
        ret

    // perf_event_open(attr=rdi, pid=rsi, cpu=rdx, group_fd=rcx, flags=r8) -> fd or -errno
    perf_event_open:
        mov r10, rcx
        mov eax, pt.SYS_PERF_EVENT_OPEN
        syscall
        ret

    // mmap(addr=rdi, len=rsi, prot=rdx, flags=rcx, fd=r8, off=r9) -> ptr or -errno
    mmap:
        mov r10, rcx
        mov eax, 9                      // SYS_mmap
        syscall
        ret

    // mprotect(addr=rdi, len=rsi, prot=rdx) -> 0 or -errno
    mprotect:
        mov eax, 10                     // SYS_mprotect
        syscall
        ret

    // munmap(addr=rdi, len=rsi) -> 0 or -errno
    munmap:
        mov eax, 11                     // SYS_munmap
        syscall
        ret
end
end
