// std/os/linux_proc.asm — Layer 2: Portable Dual-Arch Linux Process Control, FD Ops, Eventfd & Timerfd
// Dependencies: Layer 0 (std/abi/linux.asm)
// Regions: text (0 bytes emitted on import)

import "../abi/linux.asm" as sys

if_arch x86
    bits 64
end

// ---- Routine Contracts ----

// hydro: function fork_proc(): i64
contract fork_proc
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function execve(path: *const u8, argv: **const u8, envp: **const u8): i32
contract execve
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function wait4(pid: i32, wstatus: *i32, options: i32, rusage: *u8): i64
contract wait4
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function kill_proc(pid: i32, sig: i32): i32
contract kill_proc
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function getppid(): i32
contract getppid
    inputs    none
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function dup3(oldfd: i32, newfd: i32, flags: i32): i32
contract dup3
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function fcntl(fd: i32, cmd: i32, arg: u64): i64
contract fcntl
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function eventfd2(initval: u32, flags: i32): i32
contract eventfd2
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function timerfd_create(clockid: i32, flags: i32): i32
contract timerfd_create
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function timerfd_settime(fd: i32, flags: i32, new_val: *const Itimerspec, old_val: *Itimerspec): i32
contract timerfd_settime
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function rt_sigprocmask(how: i32, set: *const u64, oldset: *u64, sigsetsize: usize): i64
contract rt_sigprocmask
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function signalfd4(fd: i32, mask: *const u64, sigsetsize: usize, flags: i32): i32
contract signalfd4
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

region text

align 4

// fork_proc() -> ret0=0 in child, child pid > 0 in parent, or -errno
// Portable fork via SYS_CLONE(SIGCHLD, 0, 0, 0, 0) on both AArch64 and x86-64.
fork_proc:
    do
        if_arch x86
            mov edi, sys.SIGCHLD
            xor esi, esi
            xor edx, edx
            xor r10d, r10d
            xor r8d, r8d
            sys_trap sys.SYS_CLONE
        elseif_arch aarch64
            mov x0, sys.SIGCHLD
            mov x1, 0
            mov x2, 0
            mov x3, 0
            mov x4, 0
            sys_trap sys.SYS_CLONE
        end
        ret
    end

// execve(arg0=path, arg1=argv, arg2=envp) -> ret0=-errno on error (does not return on success)
execve:
    do
        if_arch x86
            sys_trap sys.SYS_EXECVE
        elseif_arch aarch64
            sys_trap sys.SYS_EXECVE
        end
        ret
    end

// wait4(arg0=pid, arg1=wstatus, arg2=options, arg3=rusage) -> ret0=pid or -errno
wait4:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_WAIT4
        elseif_arch aarch64
            sys_trap sys.SYS_WAIT4
        end
        ret
    end

// kill_proc(arg0=pid, arg1=sig) -> ret0=0 or -errno
kill_proc:
    do
        if_arch x86
            sys_trap sys.SYS_KILL
        elseif_arch aarch64
            sys_trap sys.SYS_KILL
        end
        ret
    end

// getppid() -> ret0=parent pid
getppid:
    do
        if_arch x86
            sys_trap sys.SYS_GETPPID
        elseif_arch aarch64
            sys_trap sys.SYS_GETPPID
        end
        ret
    end

// dup3(arg0=oldfd, arg1=newfd, arg2=flags) -> ret0=newfd or -errno
dup3:
    do
        if_arch x86
            sys_trap sys.SYS_DUP3
        elseif_arch aarch64
            sys_trap sys.SYS_DUP3
        end
        ret
    end

// fcntl(arg0=fd, arg1=cmd, arg2=arg) -> ret0=result or -errno
fcntl:
    do
        if_arch x86
            sys_trap sys.SYS_FCNTL
        elseif_arch aarch64
            sys_trap sys.SYS_FCNTL
        end
        ret
    end

// eventfd2(arg0=initval, arg1=flags) -> ret0=fd or -errno
eventfd2:
    do
        if_arch x86
            sys_trap sys.SYS_EVENTFD2
        elseif_arch aarch64
            sys_trap sys.SYS_EVENTFD2
        end
        ret
    end

// timerfd_create(arg0=clockid, arg1=flags) -> ret0=fd or -errno
timerfd_create:
    do
        if_arch x86
            sys_trap sys.SYS_TIMERFD_CREATE
        elseif_arch aarch64
            sys_trap sys.SYS_TIMERFD_CREATE
        end
        ret
    end

// timerfd_settime(arg0=fd, arg1=flags, arg2=new_val, arg3=old_val) -> ret0=0 or -errno
timerfd_settime:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_TIMERFD_SETTIME
        elseif_arch aarch64
            sys_trap sys.SYS_TIMERFD_SETTIME
        end
        ret
    end

// rt_sigprocmask(arg0=how, arg1=set, arg2=oldset, arg3=sigsetsize) -> ret0=0 or -errno
// Note: set and/or oldset may be NULL; sigsetsize is sys.SIGSET_SIZE (8) on 64-bit Linux.
rt_sigprocmask:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_RT_SIGPROCMASK
        elseif_arch aarch64
            sys_trap sys.SYS_RT_SIGPROCMASK
        end
        ret
    end

// signalfd4(arg0=fd, arg1=mask, arg2=sigsetsize, arg3=flags) -> ret0=fd or -errno
// Pass fd=-1 to create a new signalfd, or an existing signalfd to update its mask.
signalfd4:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_SIGNALFD4
        elseif_arch aarch64
            sys_trap sys.SYS_SIGNALFD4
        end
        ret
    end

end
