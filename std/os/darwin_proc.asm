// std/os/darwin_proc.asm — Layer 2: macOS ARM64 Process Control & Pipe Ops (raw XNU syscalls)
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Mirrors std/os/linux_proc.asm core surface with Darwin XNU ABI normalization:
//   fork_proc (normalizes Darwin x1!=0 child flag -> x0=0), execve, wait4, kill_proc,
//   getppid, dup2, fcntl, pipe_create (stores Darwin (x0,x1) fd pair into fds[2]).

import "../abi/darwin.asm" as dar

if_abi darwin_a64

contract fork_proc
    inputs    none
    outputs   x0
    clobbers  x1, x16, flags
    stack_max 0
    stack_net 0
end

contract execve
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract wait4
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x9, x16, flags
    stack_max 0
    stack_net 0
end

contract kill_proc
    inputs    x0, x1
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract getppid
    inputs    none
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract dup2
    inputs    x0, x1
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract fcntl
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract pipe_create
    inputs    x0
    outputs   x0
    clobbers  x1, x9, x16, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// fork_proc() -> x0 = 0 in child, child_pid (>0) in parent, or -errno on error
// XNU SYS_FORK returns (x0=pid, x1=1) in child and (x0=child_pid, x1=0) in parent!
align 4
fork_proc:
    mov x16, dar.SYS_FORK
    svc 0x80
    b.cs .err
    cmp x1, 0
    csel x0, xzr, x0, ne                // child gets 0, parent gets child_pid
    ret
.err:
    neg x0, x0
    ret

// execve(x0=path, x1=argv, x2=envp) -> only returns on error (-errno)
align 4
execve:
    mov x16, dar.SYS_EXECVE
    svc 0x80
    neg x0, x0
    ret

// wait4(x0=pid, x1=wstatus_ptr, x2=options, x3=rusage_ptr) -> x0=pid or -errno (retries EINTR)
align 4
wait4:
    mov x9, x0
.w4_retry:
    mov x0, x9
    mov x16, dar.SYS_WAIT4
    svc 0x80
    b.cs .w4_chk
    ret
.w4_chk:
    cmp x0, dar.EINTR
    b.eq .w4_retry
    neg x0, x0
    ret

// kill_proc(x0=pid, x1=sig) -> x0=0 or -errno
align 4
kill_proc:
    mov x16, dar.SYS_KILL
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// getppid() -> x0=parent_pid
align 4
getppid:
    mov x16, dar.SYS_GETPPID
    svc 0x80
    ret

// dup2(x0=oldfd, x1=newfd) -> x0=newfd or -errno
align 4
dup2:
    mov x16, dar.SYS_DUP2
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// fcntl(x0=fd, x1=cmd, x2=arg) -> x0=val or -errno
align 4
fcntl:
    mov x16, dar.SYS_FCNTL
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// pipe_create(x0=i32[2]* fds_out) -> x0=0 or -errno
// XNU SYS_PIPE returns (x0=read_fd, x1=write_fd) directly in registers!
align 4
pipe_create:
    mov x9, x0
    mov x16, dar.SYS_PIPE
    svc 0x80
    b.cs .err
    str w0, [x9, 0]
    str w1, [x9, 4]
    mov x0, 0
    ret
.err:
    neg x0, x0
    ret

end

end
