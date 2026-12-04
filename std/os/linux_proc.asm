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

// hydro: function setsid(): i32
contract setsid
    inputs    none
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function dup2(oldfd: i32, newfd: i32): i32
contract dup2
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg4, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function rt_sigaction(sig: i32, act: *const sys.KernelSigAction, oldact: *sys.KernelSigAction, sigsetsize: usize): i64
contract rt_sigaction
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function spawn_capture(exe_path: *const u8, argv: **const u8, envp: **const u8, out_buf: *u8, cap: usize, out_wstatus: *i32): isize
contract spawn_capture
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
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

// setsid() -> ret0=sid (>0) or -errno
setsid:
    do
        if_arch x86
            sys_trap sys.SYS_SETSID
        elseif_arch aarch64
            sys_trap sys.SYS_SETSID
        end
        ret
    end

// dup2(arg0=oldfd, arg1=newfd) -> ret0=newfd or -errno
// Portable across AArch64 (no SYS_DUP2) and x86-64:
//   - when oldfd == newfd (32-bit): validates oldfd via fcntl(oldfd, F_GETFD, 0) -> oldfd or -EBADF.
//   - otherwise: SYS_DUP3(oldfd, newfd, 0).
dup2:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a4 @ abi.arg4
        let res @ abi.ret0

        if a0:32 == a1:32 then
            a4:32 := a0:32
            a1 = sys.F_GETFD
            a2 = 0
            if_arch x86
                sys_trap sys.SYS_FCNTL
            elseif_arch aarch64
                sys_trap sys.SYS_FCNTL
            end
            if res >=s 0 then
                res = a4
            end
            ret
        end

        a2 = 0
        if_arch x86
            sys_trap sys.SYS_DUP3
        elseif_arch aarch64
            sys_trap sys.SYS_DUP3
        end
        ret
    end

// rt_sigaction(arg0=sig, arg1=act, arg2=oldact, arg3=sigsetsize) -> ret0=0 or -errno
// sigsetsize must be sys.SIGSET_SIZE (8) on 64-bit Linux.
rt_sigaction:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_RT_SIGACTION
        elseif_arch aarch64
            sys_trap sys.SYS_RT_SIGACTION
        end
        ret
    end

// spawn_capture(arg0=exe_path, arg1=argv, arg2=envp, arg3=out_buf, arg4=cap, arg5=out_wstatus) -> ret0=bytes_captured or -errno
// Forks a child via SYS_CLONE(SIGCHLD), redirects child stdout to a CLOEXEC pipe and stderr to /dev/null,
// execs exe_path, captures up to cap bytes into out_buf while draining any excess output to prevent pipe
// deadlock, reaps the child with wait4, and optionally writes raw wait status to *out_wstatus.
spawn_capture:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let buf_s @ abi.s0, cap_s @ abi.s1, total @ abi.s2, pipe_r @ abi.s3, pid @ abi.s4, read_err @ abi.s5

        if a4 <s 0 then
            res = -sys.EINVAL
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(exe_p: u64, argv_p: u64, envp_p: u64, wstat_out_p: u64, pipefds: i32[2], wstat: i32, drain: u8[256]), align 16
            mem64[stack + frame.exe_p] = a0
            mem64[stack + frame.argv_p] = a1
            mem64[stack + frame.envp_p] = a2
            buf_s = a3
            cap_s = a4
            mem64[stack + frame.wstat_out_p] = a5

            addr_stack @a0, frame.pipefds
            movi @a1, sys.O_CLOEXEC
            if_arch x86
                sys_trap sys.SYS_PIPE2
            elseif_arch aarch64
                sys_trap sys.SYS_PIPE2
            end

            if res >=s 0 then
                pipe_r:32 = mem32[stack + frame.pipefds]
                total:32 = mem32[stack + frame.pipefds + 4]

                // Fork child via SYS_CLONE(SIGCHLD, 0, 0, 0, 0)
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

                if res <s 0 then
                    read_err = res
                    a0 = pipe_r
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                    a0 = total
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                    res = read_err
                elseif res == 0 then
                    // ---- Child process ----
                    // Close read end of pipe
                    a0 = pipe_r
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end

                    // Redirect STDOUT (fd 1) to pipe write end (held in total)
                    if total == sys.STDOUT then
                        a0 = sys.STDOUT
                        a1 = sys.F_SETFD
                        a2 = 0
                        if_arch x86
                            sys_trap sys.SYS_FCNTL
                        elseif_arch aarch64
                            sys_trap sys.SYS_FCNTL
                        end
                        if res <s 0 then
                            a0 = 127
                            if_arch x86
                                sys_trap sys.SYS_EXIT_GROUP
                            elseif_arch aarch64
                                sys_trap sys.SYS_EXIT_GROUP
                            end
                        end
                    else
                        a0 = total
                        a1 = sys.STDOUT
                        a2 = 0
                        if_arch x86
                            sys_trap sys.SYS_DUP3
                        elseif_arch aarch64
                            sys_trap sys.SYS_DUP3
                        end
                        if res <s 0 then
                            a0 = 127
                            if_arch x86
                                sys_trap sys.SYS_EXIT_GROUP
                            elseif_arch aarch64
                                sys_trap sys.SYS_EXIT_GROUP
                            end
                        end
                        a0 = total
                        if_arch x86
                            sys_trap sys.SYS_CLOSE
                        elseif_arch aarch64
                            sys_trap sys.SYS_CLOSE
                        end
                    end

                    // Redirect STDERR (fd 2) to /dev/null
                    movi @a0, sys.AT_FDCWD
                    addr.near @a1, _sc_dev_null
                    movi @a2, sys.O_WRONLY | sys.O_CLOEXEC
                    if_arch x86
                        xor r10d, r10d
                        sys_trap sys.SYS_OPENAT
                    elseif_arch aarch64
                        mov x3, 0
                        sys_trap sys.SYS_OPENAT
                    end
                    if res >=s 0 then
                        pipe_r = res
                        if pipe_r == sys.STDERR then
                            a0 = sys.STDERR
                            a1 = sys.F_SETFD
                            a2 = 0
                            if_arch x86
                                sys_trap sys.SYS_FCNTL
                            elseif_arch aarch64
                                sys_trap sys.SYS_FCNTL
                            end
                        else
                            a0 = pipe_r
                            a1 = sys.STDERR
                            a2 = 0
                            if_arch x86
                                sys_trap sys.SYS_DUP3
                            elseif_arch aarch64
                                sys_trap sys.SYS_DUP3
                            end
                            a0 = pipe_r
                            if_arch x86
                                sys_trap sys.SYS_CLOSE
                            elseif_arch aarch64
                                sys_trap sys.SYS_CLOSE
                            end
                        end
                    end

                    // Exec target binary
                    a0 = mem64[stack + frame.exe_p]
                    a1 = mem64[stack + frame.argv_p]
                    a2 = mem64[stack + frame.envp_p]
                    if_arch x86
                        sys_trap sys.SYS_EXECVE
                    elseif_arch aarch64
                        sys_trap sys.SYS_EXECVE
                    end

                    // On execve failure, exit 127 (never return in child)
                    a0 = 127
                    if_arch x86
                        sys_trap sys.SYS_EXIT_GROUP
                    elseif_arch aarch64
                        sys_trap sys.SYS_EXIT_GROUP
                    end
                else
                    // ---- Parent process ----
                    pid = res

                    // Close write end of pipe (held in total)
                    a0 = total
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end

                    total = 0
                    read_err = 0

                    // Read up to cap bytes into out_buf
                    while total <u cap_s do
                        a0 = pipe_r
                        a1 = buf_s
                        a1 += total
                        a2 = cap_s
                        a2 -= total
                        if_arch x86
                            sys_trap sys.SYS_READ
                        elseif_arch aarch64
                            sys_trap sys.SYS_READ
                        end
                        if res >s 0 then
                            total += res
                        elseif res == 0 then
                            break
                        else
                            movi @t0, -sys.EINTR
                            if res ~= t0 then
                                read_err = res
                                break
                            end
                        end
                    end

                    // Drain any excess child stdout past cap so child never deadlocks on full pipe
                    if read_err == 0 then
                        if total == cap_s then
                            while total == cap_s do
                                a0 = pipe_r
                                addr_stack @a1, frame.drain
                                a2 = 256
                                if_arch x86
                                    sys_trap sys.SYS_READ
                                elseif_arch aarch64
                                    sys_trap sys.SYS_READ
                                end
                                if res == 0 then
                                    break
                                elseif res <s 0 then
                                    movi @t0, -sys.EINTR
                                    if res ~= t0 then
                                        read_err = res
                                        break
                                    end
                                end
                            end
                        end
                    end

                    // Close read end of pipe
                    a0 = pipe_r
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end

                    // Reap child via SYS_WAIT4(pid, &wstat, 0, 0), retrying on -EINTR
                    t0 = 0
                    mem32[stack + frame.wstat] = t0:32
                    while pid ~= 0 do
                        a0 = pid
                        addr_stack @a1, frame.wstat
                        a2 = 0
                        if_arch x86
                            xor r10d, r10d
                            sys_trap sys.SYS_WAIT4
                        elseif_arch aarch64
                            mov x3, 0
                            sys_trap sys.SYS_WAIT4
                        end
                        movi @t0, -sys.EINTR
                        if res ~= t0 then
                            break
                        end
                    end

                    // Write out_wstatus if wait4 succeeded and pointer is non-NULL
                    if res >=s 0 then
                        t0 = mem64[stack + frame.wstat_out_p]
                        if t0 ~= 0 then
                            t1:32 = mem32[stack + frame.wstat]
                            mem32[t0] = t1:32
                        end
                    end

                    // Return priority: read_err (< 0) > wait_res (< 0) > total
                    if read_err <s 0 then
                        res = read_err
                    elseif res >=s 0 then
                        res = total
                    end
                end
            end
        end
        ret
    end

_sc_dev_null:
    byte "/dev/null", 0
align 4

end
