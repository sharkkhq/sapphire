// tools/defogger/replay/native/sys.asm — Thin Linux x86-64 syscall helpers for native rr
// Dependencies: abi.asm, std/abi/linux.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "defogger/replay/native/abi.asm" as abi

if_arch x86
    bits 64
end

if_arch x86_64
    contract personality
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract prctl
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract arch_prctl
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract process_vm_writev
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ioctl
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract fcntl
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract mkdirat
        inputs    rdi, rsi, rdx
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
    contract sys_write
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_openat
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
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
    contract getpid
        inputs    none
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract exit_group
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, r11, flags
        stack_max 0
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    personality:
        mov eax, abi.SYS_PERSONALITY
        syscall
        ret

    prctl:
        mov r10, rcx
        mov eax, abi.SYS_PRCTL
        syscall
        ret

    arch_prctl:
        mov eax, abi.SYS_ARCH_PRCTL
        syscall
        ret

    process_vm_writev:
        mov r10, rcx
        mov eax, abi.SYS_PROCESS_VM_WRITEV
        syscall
        ret

    ioctl:
        mov eax, abi.SYS_IOCTL
        syscall
        ret

    fcntl:
        mov eax, abi.SYS_FCNTL
        syscall
        ret

    mkdirat:
        mov eax, abi.SYS_MKDIRAT
        syscall
        ret

    sys_read:
        mov eax, abi.SYS_READ
        syscall
        ret

    sys_write:
        mov eax, abi.SYS_WRITE
        syscall
        ret

    sys_openat:
        mov r10, rcx
        mov eax, abi.SYS_OPENAT
        syscall
        ret

    sys_close:
        mov eax, abi.SYS_CLOSE
        syscall
        ret

    getpid:
        mov eax, abi.SYS_GETPID
        syscall
        ret

    exit_group:
        mov eax, abi.SYS_EXIT_GROUP
        syscall
        ret
end
end
