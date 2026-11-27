// std/os/linux.asm — Layer 2: Linux syscall wrappers (raw kernel return convention)
// Dependencies: Layer 0 (std/abi/linux.asm)
// Regions: text

import "../abi/linux.asm" as sys

if_arch x86
    bits 64
end

if_arch aarch64
    contract exit
        inputs    x0
        outputs   none
        clobbers  x0, x8
        stack_max 0
        noreturn
    end
    contract read
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract write
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract write_all
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x6, x8, flags
        stack_max 0
        stack_net 0
    end
    contract openat
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract close
        inputs    x0
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract ioctl
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract mmap
        inputs    x0, x1, x2, x3, x4, x5
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract mmap_anon
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x5, x8
        stack_max 0
        stack_net 0
    end
    contract munmap
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract getpid
        inputs    none
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract exit
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, r11, flags
        stack_max 0
        noreturn
    end
    contract read
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract write
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract write_all
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract openat
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract close
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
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
    contract mmap
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract mmap_anon
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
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
    contract getpid
        inputs    none
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    align 4
    // exit — terminate process group with status code
    //   Convention : Raw Linux syscall (does not return)
    //   Inputs     : x0=exit_code
    //   Outputs    : noreturn
    //   Clobbers   : x8
    //   Stack      : 0 bytes
    //   Memory     : none
    //   Preconds   : Linux AArch64 kernel ABI
    //   Calls      : svc 0 (SYS_EXIT_GROUP)
    exit:
        mov x8, sys.SYS_EXIT_GROUP
        svc 0

    // read — read up to len bytes from fd into buf
    //   Convention : Raw Linux syscall (x0>=0 bytes read, or -errno)
    //   Inputs     : x0=fd, x1=buf, x2=len
    //   Outputs    : x0=bytes read or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [buf, buf+ret) on ret > 0
    //   Preconds   : valid buf when len > 0
    //   Calls      : svc 0 (SYS_READ)
    read:
        mov x8, sys.SYS_READ
        svc 0
        ret

    // write — write up to len bytes from buf to fd
    //   Convention : Raw Linux syscall (x0>=0 bytes written, or -errno)
    //   Inputs     : x0=fd, x1=buf, x2=len
    //   Outputs    : x0=bytes written or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [buf, buf+len)
    //   Preconds   : valid buf when len > 0
    //   Calls      : svc 0 (SYS_WRITE)
    write:
        mov x8, sys.SYS_WRITE
        svc 0
        ret

    // write_all — write all len bytes to fd, retrying short writes and -EINTR
    //   Convention : Raw Linux syscall (x0=len on success, or -errno; -EIO on 0-byte progress)
    //   Inputs     : x0=fd, x1=buf, x2=len
    //   Outputs    : x0=total bytes written or -errno
    //   Clobbers   : x0..x6, x8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [buf, buf+len)
    //   Preconds   : valid buf when len > 0
    //   Calls      : svc 0 (SYS_WRITE)
    write_all:
        mov x3, x0                  // fd
        mov x4, x1                  // cur_buf
        mov x5, x2                  // rem
        mov x6, x2                  // total
    .lp:
        cbz x5, .done
        mov x0, x3
        mov x1, x4
        mov x2, x5
        mov x8, sys.SYS_WRITE
        svc 0
        cmp x0, 0
        b.gt .adv
        b.eq .eio
        cmn x0, sys.EINTR
        b.eq .lp
        ret                         // return raw -errno
    .adv:
        add x4, x4, x0
        sub x5, x5, x0
        b .lp
    .eio:
        mov x0, -sys.EIO
        ret
    .done:
        mov x0, x6
        ret

    // openat — open file relative to dirfd
    //   Convention : Raw Linux syscall (x0>=0 fd, or -errno)
    //   Inputs     : x0=dirfd, x1=path_cstr, x2=flags, x3=mode
    //   Outputs    : x0=fd or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads NUL-terminated path_cstr
    //   Preconds   : valid path_cstr
    //   Calls      : svc 0 (SYS_OPENAT)
    openat:
        mov x8, sys.SYS_OPENAT
        svc 0
        ret

    // close — close file descriptor
    //   Convention : Raw Linux syscall (x0=0 or -errno)
    //   Inputs     : x0=fd
    //   Outputs    : x0=0 or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : svc 0 (SYS_CLOSE)
    close:
        mov x8, sys.SYS_CLOSE
        svc 0
        ret

    // ioctl — issue device control ioctl on file descriptor
    //   Convention : Raw Linux syscall (x0>=0 or -errno)
    //   Inputs     : x0=fd, x1=request, x2=arg
    //   Outputs    : x0=result or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : device/request-dependent via arg
    //   Preconds   : valid fd; valid arg pointer when required by request
    //   Calls      : svc 0 (SYS_IOCTL)
    ioctl:
        mov x8, sys.SYS_IOCTL
        svc 0
        ret

    // mmap — map file or anonymous memory region
    //   Convention : Raw Linux syscall (x0=addr on success, or -errno)
    //   Inputs     : x0=addr, x1=len, x2=prot, x3=flags, x4=fd, x5=offset
    //   Outputs    : x0=mapped address or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : creates virtual mapping
    //   Preconds   : len > 0, offset page-aligned
    //   Calls      : svc 0 (SYS_MMAP)
    mmap:
        mov x8, sys.SYS_MMAP
        svc 0
        ret

    // mmap_anon — map private anonymous memory region
    //   Convention : Raw Linux syscall (x0=addr on success, or -errno)
    //   Inputs     : x0=len, x1=prot
    //   Outputs    : x0=mapped address or -errno
    //   Clobbers   : x0..x5, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : creates virtual mapping
    //   Preconds   : len > 0
    //   Calls      : svc 0 (SYS_MMAP)
    mmap_anon:
        mov x2, x1                  // prot
        mov x1, x0                  // len
        mov x0, 0                   // addr = NULL
        mov x3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
        mov x4, -1                  // fd = -1
        mov x5, 0                   // offset = 0
        mov x8, sys.SYS_MMAP
        svc 0
        ret

    // munmap — unmap virtual memory region
    //   Convention : Raw Linux syscall (x0=0 or -errno)
    //   Inputs     : x0=addr, x1=len
    //   Outputs    : x0=0 or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : removes virtual mapping
    //   Preconds   : addr page-aligned, len > 0
    //   Calls      : svc 0 (SYS_MUNMAP)
    munmap:
        mov x8, sys.SYS_MUNMAP
        svc 0
        ret

    // getpid — return current process ID
    //   Convention : Raw Linux syscall (x0=pid)
    //   Inputs     : none
    //   Outputs    : x0=pid
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : Linux AArch64 kernel ABI
    //   Calls      : svc 0 (SYS_GETPID)
    getpid:
        mov x8, sys.SYS_GETPID
        svc 0
        ret

elseif_arch x86_64
    // exit — terminate process group with status code
    //   Convention : Raw Linux syscall (does not return)
    //   Inputs     : rdi=exit_code
    //   Outputs    : noreturn
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes
    //   Memory     : none
    //   Preconds   : Linux x86-64 kernel ABI
    //   Calls      : syscall (SYS_EXIT_GROUP)
    exit:
        mov eax, sys.SYS_EXIT_GROUP
        syscall

    // read — read up to len bytes from fd into buf
    //   Convention : Raw Linux syscall (rax>=0 bytes read, or -errno)
    //   Inputs     : rdi=fd, rsi=buf, rdx=len
    //   Outputs    : rax=bytes read or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [buf, buf+ret) on ret > 0
    //   Preconds   : valid buf when len > 0
    //   Calls      : syscall (SYS_READ)
    read:
        mov eax, sys.SYS_READ
        syscall
        ret

    // write — write up to len bytes from buf to fd
    //   Convention : Raw Linux syscall (rax>=0 bytes written, or -errno)
    //   Inputs     : rdi=fd, rsi=buf, rdx=len
    //   Outputs    : rax=bytes written or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [buf, buf+len)
    //   Preconds   : valid buf when len > 0
    //   Calls      : syscall (SYS_WRITE)
    write:
        mov eax, sys.SYS_WRITE
        syscall
        ret

    // write_all — write all len bytes to fd, retrying short writes and -EINTR
    //   Convention : Raw Linux syscall (rax=len on success, or -errno; -EIO on 0-byte progress)
    //   Inputs     : rdi=fd, rsi=buf, rdx=len
    //   Outputs    : rax=total bytes written or -errno
    //   Clobbers   : rax, rcx, rdx, rsi, r8..r11, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [buf, buf+len)
    //   Preconds   : valid buf when len > 0
    //   Calls      : syscall (SYS_WRITE)
    write_all:
        mov r8, rsi                 // cur_buf
        mov r9, rdx                 // rem
        mov r10, rdx                // total
    .lp:
        test r9, r9
        jz .done
        mov rsi, r8
        mov rdx, r9
        mov eax, sys.SYS_WRITE
        syscall
        test rax, rax
        jg .adv
        jz .eio
        cmp rax, -sys.EINTR
        je .lp
        ret                         // return raw -errno
    .adv:
        add r8, rax
        sub r9, rax
        jmp .lp
    .eio:
        mov rax, -sys.EIO
        ret
    .done:
        mov rax, r10
        ret

    // openat — open file relative to dirfd
    //   Convention : Raw Linux syscall (rax>=0 fd, or -errno)
    //   Inputs     : rdi=dirfd, rsi=path_cstr, rdx=flags, rcx=mode
    //   Outputs    : rax=fd or -errno
    //   Clobbers   : rax, rcx, r10, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads NUL-terminated path_cstr
    //   Preconds   : valid path_cstr
    //   Calls      : syscall (SYS_OPENAT)
    openat:
        mov r10, rcx
        mov eax, sys.SYS_OPENAT
        syscall
        ret

    // close — close file descriptor
    //   Convention : Raw Linux syscall (rax=0 or -errno)
    //   Inputs     : rdi=fd
    //   Outputs    : rax=0 or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : syscall (SYS_CLOSE)
    close:
        mov eax, sys.SYS_CLOSE
        syscall
        ret

    // ioctl — issue device control ioctl on file descriptor
    //   Convention : Raw Linux syscall (rax>=0 or -errno)
    //   Inputs     : rdi=fd, rsi=request, rdx=arg
    //   Outputs    : rax=result or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : device/request-dependent via arg
    //   Preconds   : valid fd; valid arg pointer when required by request
    //   Calls      : syscall (SYS_IOCTL)
    ioctl:
        mov eax, sys.SYS_IOCTL
        syscall
        ret

    // mmap — map file or anonymous memory region
    //   Convention : Raw Linux syscall (rax=addr on success, or -errno)
    //   Inputs     : rdi=addr, rsi=len, rdx=prot, rcx=flags, r8=fd, r9=offset
    //   Outputs    : rax=mapped address or -errno
    //   Clobbers   : rax, rcx, r10, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : creates virtual mapping
    //   Preconds   : len > 0, offset page-aligned
    //   Calls      : syscall (SYS_MMAP)
    mmap:
        mov r10, rcx
        mov eax, sys.SYS_MMAP
        syscall
        ret

    // mmap_anon — map private anonymous memory region
    //   Convention : Raw Linux syscall (rax=addr on success, or -errno)
    //   Inputs     : rdi=len, rsi=prot
    //   Outputs    : rax=mapped address or -errno
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, r8..r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : creates virtual mapping
    //   Preconds   : len > 0
    //   Calls      : syscall (SYS_MMAP)
    mmap_anon:
        mov rdx, rsi                // prot
        mov rsi, rdi                // len
        xor edi, edi                // addr = NULL
        mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
        mov r8, -1                  // fd = -1
        xor r9d, r9d                // offset = 0
        mov eax, sys.SYS_MMAP
        syscall
        ret

    // munmap — unmap virtual memory region
    //   Convention : Raw Linux syscall (rax=0 or -errno)
    //   Inputs     : rdi=addr, rsi=len
    //   Outputs    : rax=0 or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : removes virtual mapping
    //   Preconds   : addr page-aligned, len > 0
    //   Calls      : syscall (SYS_MUNMAP)
    munmap:
        mov eax, sys.SYS_MUNMAP
        syscall
        ret

    // getpid — return current process ID
    //   Convention : Raw Linux syscall (rax=pid)
    //   Inputs     : none
    //   Outputs    : rax=pid
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : Linux x86-64 kernel ABI
    //   Calls      : syscall (SYS_GETPID)
    getpid:
        mov eax, sys.SYS_GETPID
        syscall
        ret
else
    assert 0
end
end
