// tools/defogger/replay/native/sys.asm — Specialized Linux x86-64 syscall helpers for native rr
// (Standard syscalls use std/os/linux.asm and std/os/linux_fs.asm directly.)
// Dependencies: abi.asm
// Regions: text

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
end
end
