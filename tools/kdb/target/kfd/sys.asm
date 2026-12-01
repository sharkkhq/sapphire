// tools/kdb/target/kfd/sys.asm — Linux x86-64 syscalls for /dev/kfd & notification pipe
// Dependencies: std/abi/linux.asm
// Regions: text

import "std/abi/linux.asm" as sys

if_arch x86
    bits 64
end

SYS_READ          = 0
SYS_WRITE         = 1
SYS_CLOSE         = 3
SYS_POLL          = 7
SYS_IOCTL         = 16
SYS_CLOCK_GETTIME = 228
SYS_OPENAT        = 257
SYS_PIPE2         = 293

if_arch x86_64
    contract kfd_openat
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kfd_close
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kfd_ioctl
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kfd_pipe2
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kfd_poll
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kfd_read
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kfd_clock_monotonic_ns
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 32
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    kfd_openat:
        mov r10, rcx
        mov eax, SYS_OPENAT
        syscall
        ret

    kfd_close:
        mov eax, SYS_CLOSE
        syscall
        ret

    kfd_ioctl:
        mov eax, SYS_IOCTL
        syscall
        ret

    kfd_pipe2:
        mov eax, SYS_PIPE2
        syscall
        ret

    kfd_poll:
        mov eax, SYS_POLL
        syscall
        ret

    kfd_read:
        mov eax, SYS_READ
        syscall
        ret

    kfd_clock_monotonic_ns:
        sub rsp, 24
        mov edi, sys.CLOCK_MONOTONIC
        mov rsi, rsp
        mov eax, SYS_CLOCK_GETTIME
        syscall
        test rax, rax
        js .err
        mov rax, qword [rsp + 0]
        imul rax, rax, 1000000000
        add rax, qword [rsp + 8]
        add rsp, 24
        ret
    .err:
        xor eax, eax
        add rsp, 24
        ret
end
end
