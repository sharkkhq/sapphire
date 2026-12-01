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
SYS_UNAME         = 63
SYS_GETDENTS64    = 217
SYS_CLOCK_GETTIME = 228
SYS_OPENAT        = 257
SYS_PIPE2         = 293
TCGETS            = 0x5401

// ---- Mockable KFD I/O Vtable ----
struct KfdOpsVtable
    ioctl_fn: u64               // advise:callback kfd_ops_ioctl
    close_fn: u64               // advise:callback kfd_ops_close
end
assert KfdOpsVtable.SIZE == 16
assert KfdOpsVtable.ioctl_fn == 0
assert KfdOpsVtable.close_fn == 8

if_arch x86_64
    contract kfd_ops_ioctl
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 64
        stack_net 0
    end
    contract kfd_ops_close
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 64
        stack_net 0
    end
    contract kfd_vtable_ioctl
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract kfd_vtable_close
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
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
    contract kfd_uname
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kfd_is_tty
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 64
        stack_net 0
    end
    contract kfd_getdents64
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
kfd_linux_ops_vtable:  // advise:vtable KfdOpsVtable
    qword kfd_ioctl
    qword kfd_close
end

region text, align=16
if_arch x86_64
    // kfd_vtable_ioctl(ops=rdi, fd=esi, req=rdx, arg=rcx) -> rax = result or -errno
    kfd_vtable_ioctl:
        mov rax, rdi
        mov edi, esi
        mov rsi, rdx
        mov rdx, rcx
        test rax, rax
        jz .direct
        call qword [rax + KfdOpsVtable.ioctl_fn]  // advise:contract kfd_ops_ioctl
        ret
    .direct:
        call kfd_ioctl
        ret

    // kfd_vtable_close(ops=rdi, fd=esi) -> rax = 0 or -errno
    kfd_vtable_close:
        mov rax, rdi
        mov edi, esi
        test rax, rax
        jz .direct
        call qword [rax + KfdOpsVtable.close_fn]  // advise:contract kfd_ops_close
        ret
    .direct:
        call kfd_close
        ret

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

    kfd_uname:
        mov eax, SYS_UNAME
        syscall
        ret

    // kfd_is_tty(fd=rdi) -> rax = 1 if tty, 0 otherwise
    kfd_is_tty:
        sub rsp, 64
        mov esi, TCGETS
        mov rdx, rsp
        mov eax, SYS_IOCTL
        syscall
        add rsp, 64
        test rax, rax
        jz .yes
        xor eax, eax
        ret
    .yes:
        mov eax, 1
        ret

    kfd_getdents64:
        mov eax, SYS_GETDENTS64
        syscall
        ret
end
end
