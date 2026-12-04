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
    contract mprotect
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract fstat
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract mremap
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x4, x8
        stack_max 0
        stack_net 0
    end
    contract sched_getaffinity
        inputs    x0, x1, x2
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
    contract socket
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract connect
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract sendmsg
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract recvmsg
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract poll
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x2..x5, x8, flags
        stack_max 32
        stack_net 0
    end
    contract ftruncate
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract memfd_create
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract nanosleep
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract clock_gettime
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract bind
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract listen
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract accept4
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract setsockopt
        inputs    x0, x1, x2, x3, x4
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract sendto
        inputs    x0, x1, x2, x3, x4, x5
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract recvfrom
        inputs    x0, x1, x2, x3, x4, x5
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract shutdown
        inputs    x0, x1
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract epoll_create1
        inputs    x0
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract epoll_ctl
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x8
        stack_max 0
        stack_net 0
    end
    contract epoll_wait
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x4, x5, x8
        stack_max 0
        stack_net 0
    end
    contract getrandom
        inputs    x0, x1, x2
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
    contract mprotect
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract fstat
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract mremap
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r8, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sched_getaffinity
        inputs    rdi, rsi, rdx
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
    contract socket
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract connect
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sendmsg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract recvmsg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract poll
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ftruncate
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract memfd_create
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract nanosleep
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract clock_gettime
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract bind
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract listen
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract accept4
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract setsockopt
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sendto
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract recvfrom
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract shutdown
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract epoll_create1
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract epoll_ctl
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract epoll_wait
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract getrandom
        inputs    rdi, rsi, rdx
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

    // mprotect — set memory protection on [addr, addr+len)
    //   Convention : Raw Linux syscall (x0=0 or -errno)
    //   Inputs     : x0=addr, x1=len, x2=prot
    //   Outputs    : x0=0 or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : modifies page table protections for [addr, addr+len)
    //   Preconds   : addr page-aligned
    //   Calls      : svc 0 (SYS_MPROTECT)
    mprotect:
        mov x8, sys.SYS_MPROTECT
        svc 0
        ret

    // fstat — query file metadata into arch-specific sys.LinuxStat buffer
    //   Convention : Raw Linux syscall (x0=0 or -errno)
    //   Inputs     : x0=fd, x1=stat_buf (*sys.LinuxStat)
    //   Outputs    : x0=0 or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [stat_buf, stat_buf + sys.LinuxStat.SIZE) on success
    //   Preconds   : valid stat_buf
    //   Calls      : svc 0 (SYS_FSTAT)
    fstat:
        mov x8, sys.SYS_FSTAT
        svc 0
        ret

    // mremap — resize or move an existing virtual memory mapping (4-arg form)
    //   Convention : Raw Linux syscall (x0=new_addr or -errno; MREMAP_FIXED rejected with -EINVAL)
    //   Inputs     : x0=old_addr, x1=old_size, x2=new_size, x3=flags
    //   Outputs    : x0=new mapped address or -errno
    //   Clobbers   : x0, x4, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : resizes/relocates virtual mapping
    //   Preconds   : old_addr page-aligned; flags must not include MREMAP_FIXED
    //   Calls      : svc 0 (SYS_MREMAP)
    mremap:
        tbnz x3, 1, .einval         // MREMAP_FIXED (bit 1) requires 5th arg new_address
        mov x4, 0                   // zero optional 5th syscall arg
        mov x8, sys.SYS_MREMAP
        svc 0
        ret
    .einval:
        mov x0, -sys.EINVAL
        ret

    // sched_getaffinity — read CPU affinity bitmask for pid (0 = calling thread)
    //   Convention : Raw Linux syscall (x0=bytes copied > 0, or -errno)
    //   Inputs     : x0=pid, x1=cpusetsize, x2=mask
    //   Outputs    : x0=bytes written into mask or -errno
    //   Clobbers   : x0, x8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [mask, mask+ret) on success
    //   Preconds   : valid mask of at least cpusetsize bytes (multiple of 8)
    //   Calls      : svc 0 (SYS_SCHED_GETAFFINITY)
    sched_getaffinity:
        mov x8, sys.SYS_SCHED_GETAFFINITY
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

    // mprotect — set memory protection on [addr, addr+len)
    //   Convention : Raw Linux syscall (rax=0 or -errno)
    //   Inputs     : rdi=addr, rsi=len, rdx=prot
    //   Outputs    : rax=0 or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : modifies page table protections for [addr, addr+len)
    //   Preconds   : addr page-aligned
    //   Calls      : syscall (SYS_MPROTECT)
    mprotect:
        mov eax, sys.SYS_MPROTECT
        syscall
        ret

    // fstat — query file metadata into arch-specific sys.LinuxStat buffer
    //   Convention : Raw Linux syscall (rax=0 or -errno)
    //   Inputs     : rdi=fd, rsi=stat_buf (*sys.LinuxStat)
    //   Outputs    : rax=0 or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [stat_buf, stat_buf + sys.LinuxStat.SIZE) on success
    //   Preconds   : valid stat_buf
    //   Calls      : syscall (SYS_FSTAT)
    fstat:
        mov eax, sys.SYS_FSTAT
        syscall
        ret

    // mremap — resize or move an existing virtual memory mapping (4-arg form)
    //   Convention : Raw Linux syscall (rax=new_addr or -errno; MREMAP_FIXED rejected with -EINVAL)
    //   Inputs     : rdi=old_addr, rsi=old_size, rdx=new_size, rcx=flags
    //   Outputs    : rax=new mapped address or -errno
    //   Clobbers   : rax, rcx, r8, r10, r11, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : resizes/relocates virtual mapping
    //   Preconds   : old_addr page-aligned; flags must not include MREMAP_FIXED
    //   Calls      : syscall (SYS_MREMAP)
    mremap:
        test ecx, sys.MREMAP_FIXED
        jnz .einval
        mov r10, rcx
        xor r8d, r8d                // zero optional 5th syscall arg
        mov eax, sys.SYS_MREMAP
        syscall
        ret
    .einval:
        mov rax, -sys.EINVAL
        ret

    // sched_getaffinity — read CPU affinity bitmask for pid (0 = calling thread)
    //   Convention : Raw Linux syscall (rax=bytes copied > 0, or -errno)
    //   Inputs     : rdi=pid, rsi=cpusetsize, rdx=mask
    //   Outputs    : rax=bytes written into mask or -errno
    //   Clobbers   : rax, rcx, r11
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [mask, mask+ret) on success
    //   Preconds   : valid mask of at least cpusetsize bytes (multiple of 8)
    //   Calls      : syscall (SYS_SCHED_GETAFFINITY)
    sched_getaffinity:
        mov eax, sys.SYS_SCHED_GETAFFINITY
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

// Separate optional region `ipc` for socket, SCM_RIGHTS, poll, memfd, and clock syscalls.
// Keeping `ipc` separate preserves zero-byte overhead for callers emitting only `linux.text`.
region ipc
if_arch aarch64
    socket:
        mov x8, sys.SYS_SOCKET
        svc 0
        ret

    connect:
        mov x8, sys.SYS_CONNECT
        svc 0
        ret

    sendmsg:
        mov x8, sys.SYS_SENDMSG
        svc 0
        ret

    recvmsg:
        mov x8, sys.SYS_RECVMSG
        svc 0
        ret

    // poll(x0=PollFd*, x1=nfds, x2=timeout_ms_i32) -> x0=ready_cnt or -errno (via SYS_PPOLL)
    poll:
        frame locals(ts: sys.Timespec), align 16
            sxtw x2, w2
            cmp x2, 0
            b.lt .inf
            mov x3, 1000
            sdiv x4, x2, x3             // tv_sec
            msub x5, x4, x3, x2         // rem_ms
            movi x3, 1000000
            mul x5, x5, x3              // tv_nsec
            str x4, [sp, frame.ts + sys.Timespec.tv_sec]
            str x5, [sp, frame.ts + sys.Timespec.tv_nsec]
            add x2, sp, frame.ts
            b .go
        .inf:
            mov x2, 0
        .go:
            mov x3, 0                   // sigmask = NULL
            mov x4, 0                   // sigsetsize = 0
            mov x8, sys.SYS_PPOLL
            svc 0
        end
        ret

    ftruncate:
        mov x8, sys.SYS_FTRUNCATE
        svc 0
        ret

    memfd_create:
        mov x8, sys.SYS_MEMFD_CREATE
        svc 0
        ret

    nanosleep:
        mov x8, sys.SYS_NANOSLEEP
        svc 0
        ret

    clock_gettime:
        mov x8, sys.SYS_CLOCK_GETTIME
        svc 0
        ret

elseif_arch x86_64
    socket:
        mov eax, sys.SYS_SOCKET
        syscall
        ret

    connect:
        mov eax, sys.SYS_CONNECT
        syscall
        ret

    sendmsg:
        mov eax, sys.SYS_SENDMSG
        syscall
        ret

    recvmsg:
        mov eax, sys.SYS_RECVMSG
        syscall
        ret

    poll:
        mov eax, sys.SYS_POLL
        syscall
        ret

    ftruncate:
        mov eax, sys.SYS_FTRUNCATE
        syscall
        ret

    memfd_create:
        mov eax, sys.SYS_MEMFD_CREATE
        syscall
        ret

    nanosleep:
        mov eax, sys.SYS_NANOSLEEP
        syscall
        ret

    clock_gettime:
        mov eax, sys.SYS_CLOCK_GETTIME
        syscall
        ret
else
    assert 0
end
end

// Separate optional region `net` for TCP/UDP, epoll, and getrandom syscalls.
region net
if_arch aarch64
    bind:
        mov x8, sys.SYS_BIND
        svc 0
        ret
    listen:
        mov x8, sys.SYS_LISTEN
        svc 0
        ret
    accept4:
        mov x8, sys.SYS_ACCEPT4
        svc 0
        ret
    setsockopt:
        mov x8, sys.SYS_SETSOCKOPT
        svc 0
        ret
    sendto:
        mov x8, sys.SYS_SENDTO
        svc 0
        ret
    recvfrom:
        mov x8, sys.SYS_RECVFROM
        svc 0
        ret
    shutdown:
        mov x8, sys.SYS_SHUTDOWN
        svc 0
        ret
    epoll_create1:
        mov x8, sys.SYS_EPOLL_CREATE1
        svc 0
        ret
    epoll_ctl:
        mov x8, sys.SYS_EPOLL_CTL
        svc 0
        ret
    // epoll_wait(x0=epfd, x1=events, x2=maxevents, x3=timeout_ms) -> SYS_EPOLL_PWAIT(..., NULL, 8)
    epoll_wait:
        mov x4, 0
        mov x5, 8
        mov x8, sys.SYS_EPOLL_PWAIT
        svc 0
        ret
    getrandom:
        mov x8, sys.SYS_GETRANDOM
        svc 0
        ret
elseif_arch x86_64
    bind:
        mov eax, sys.SYS_BIND
        syscall
        ret
    listen:
        mov eax, sys.SYS_LISTEN
        syscall
        ret
    accept4:
        mov r10, rcx
        mov eax, sys.SYS_ACCEPT4
        syscall
        ret
    setsockopt:
        mov r10, rcx
        mov eax, sys.SYS_SETSOCKOPT
        syscall
        ret
    sendto:
        mov r10, rcx
        mov eax, sys.SYS_SENDTO
        syscall
        ret
    recvfrom:
        mov r10, rcx
        mov eax, sys.SYS_RECVFROM
        syscall
        ret
    shutdown:
        mov eax, sys.SYS_SHUTDOWN
        syscall
        ret
    epoll_create1:
        mov eax, sys.SYS_EPOLL_CREATE1
        syscall
        ret
    epoll_ctl:
        mov r10, rcx
        mov eax, sys.SYS_EPOLL_CTL
        syscall
        ret
    // epoll_wait(rdi=epfd, rsi=events, rdx=maxevents, rcx=timeout_ms) -> SYS_EPOLL_PWAIT(..., NULL, 8)
    epoll_wait:
        mov r10, rcx
        xor r8d, r8d
        mov r9d, 8
        mov eax, sys.SYS_EPOLL_PWAIT
        syscall
        ret
    getrandom:
        mov eax, sys.SYS_GETRANDOM
        syscall
        ret
else
    assert 0
end
end
