// std/tui/term_linux.asm — Layer 2: Portable Linux Terminal Raw Mode, SIGWINCH, Winsize & I/O
// Targets: sysv_x64, aapcs64
// Dependencies: Layer 0 (std/abi/linux.asm)
// Emits 0 bytes on import.
// Regions: rodata, data, text

import "../abi/linux.asm" as sys

if_arch x86
    bits 64
end

// ---- Linux Terminal ioctl & termios constants (identical on x86-64 & AArch64) ----
TCGETS            = 0x5401
TCSETS            = 0x5402
TIOCGWINSZ        = sys.TIOCGWINSZ

IGNBRK            = 0x0001
BRKINT            = 0x0002
PARMRK            = 0x0008
ISTRIP            = 0x0020
INLCR             = 0x0040
IGNCR             = 0x0080
ICRNL             = 0x0100
IXON              = 0x0400
OPOST             = 0x0001
ECHO              = 0x0008
ECHONL            = 0x0040
ICANON            = 0x0002
ISIG              = 0x0001
IEXTEN            = 0x8000
CSIZE             = 0x0030
PARENB            = 0x0100
CS8               = 0x0030
VMIN_IDX          = 6
VTIME_IDX         = 5

RAW_IFLAG_MASK    = ~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON) & 0xFFFFFFFF
RAW_OFLAG_MASK    = ~OPOST & 0xFFFFFFFF
RAW_LFLAG_MASK    = ~(ECHO | ECHONL | ICANON | ISIG | IEXTEN) & 0xFFFFFFFF
RAW_CFLAG_MASK    = ~(CSIZE | PARENB) & 0xFFFFFFFF

if_arch x86
    SYS_RT_SIGRETURN = 15
end

struct Termios, layout=c
    c_iflag:  u32       // +0
    c_oflag:  u32       // +4
    c_cflag:  u32       // +8
    c_lflag:  u32       // +12
    c_line:   u8        // +16
    c_cc:     u8[32]    // +17
    _pad0:    u8[3]     // +49
    c_ispeed: u32       // +52
    c_ospeed: u32       // +56
end
assert Termios.SIZE == 60

struct TermLinuxCtx, layout=c
    fd_in:     i32      // +0
    fd_out:    i32      // +4
    is_raw:    u32      // +8
    is_tty:    u32      // +12
    orig_tios: u8[60]   // +16
    _pad0:     u32      // +76
end
assert TermLinuxCtx.SIZE == 80

// ---- Public Contracts ----

contract _sigwinch_handler
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0, abi.t1
    stack_max 0
    stack_net 0
end

if_arch x86
    contract _sigreturn
        inputs    none
        outputs   none
        clobbers  rax
        stack_max 0
        noreturn
    end
end

// hydro: function take_winch(): u64
contract take_winch
    inputs    none
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function enter(ctx: *TermLinuxCtx, fd_in: i32, fd_out: i32): i64
contract enter
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 160
    stack_net 0
end

// hydro: function leave(ctx: *TermLinuxCtx)
contract leave
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function winsize(ctx: *TermLinuxCtx, out_cols: *u32, out_rows: *u32): i64
contract winsize
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 48
    stack_net 0
end

// hydro: function poll_read(fd_in: i32, buf: *u8, cap: usize, timeout_ms: i64): isize
contract poll_read
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 80
    stack_net 0
end

// hydro: function write_frame(fd_out: i32, buf: *const u8, len: usize): isize
contract write_frame
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// ---- Regions ----

SEQ_TERM_ENTER_LEN = 45
SEQ_TERM_LEAVE_LEN = 42

region rodata, align=8
// Enter: alt screen, hide cursor, SGR 1006 mouse, bracketed paste, clear+home
seq_term_enter:
    byte 0x1B, "[?1049h"
    byte 0x1B, "[?25l"
    byte 0x1B, "[?1000h"
    byte 0x1B, "[?1006h"
    byte 0x1B, "[?2004h"
    byte 0x1B, "[2J", 0x1B, "[H"
assert ($ - seq_term_enter) == SEQ_TERM_ENTER_LEN

// Leave: disable bracketed paste, disable mouse, show cursor, reset SGR, leave alt screen
seq_term_leave:
    byte 0x1B, "[?2004l"
    byte 0x1B, "[?1006l"
    byte 0x1B, "[?1000l"
    byte 0x1B, "[?25h"
    byte 0x1B, "[0m"
    byte 0x1B, "[?1049l"
assert ($ - seq_term_leave) == SEQ_TERM_LEAVE_LEN
end

region data, align=8
g_sigwinch_pending:
    qword 0
end

region text, align=16

    _sigwinch_handler:
        do
            let ptr @ abi.t0, one @ abi.t1
            addr @ptr, g_sigwinch_pending
            one = 1
            mem64[ptr] = one
            ret
        end

    if_arch x86
        _sigreturn:
            mov eax, SYS_RT_SIGRETURN
            syscall
            ud2
    end

    // take_winch() -> 1 if SIGWINCH occurred since last check, else 0
    take_winch:
        do
            let ptr @ abi.t0, zero @ abi.t1
            let res @ abi.ret0
            addr @ptr, g_sigwinch_pending
            res = mem64[ptr]
            if res ~= 0 then
                zero = 0
                mem64[ptr] = zero
            end
            ret
        end

    // enter(ctx: arg0, fd_in: arg1, fd_out: arg2) -> 0 on ok
    enter:
        do
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let t0 @ abi.t0, t1 @ abi.t1
            let res @ abi.ret0
            let ctx @ abi.s0

            frame save abi.s0, locals(raw_tios: u8[64], sa: sys.KernelSigAction), align 16
                ctx = a0
                mem32[ctx + TermLinuxCtx.fd_in]  = a1:32
                mem32[ctx + TermLinuxCtx.fd_out] = a2:32
                t0 = 0
                mem32[ctx + TermLinuxCtx.is_raw] = t0:32
                mem32[ctx + TermLinuxCtx.is_tty] = t0:32

                // ioctl(fd_in, TCGETS, &ctx->orig_tios)
                a0:32 = mem32[ctx + TermLinuxCtx.fd_in]
                movi @a1, TCGETS
                a2 = ctx
                a2 += TermLinuxCtx.orig_tios
                sys_trap sys.SYS_IOCTL
                if res >=s 0 then
                    t0 = 1
                    mem32[ctx + TermLinuxCtx.is_tty] = t0:32

                    // Copy orig_tios (60 bytes) to stack raw_tios
                    addr_stack @a2, frame.raw_tios
                    a1 = ctx
                    a1 += TermLinuxCtx.orig_tios
                    t0 = 0
                    while t0 <u Termios.SIZE do
                        t1 = mem8[a1 + t0]
                        mem8[a2 + t0] = t1
                        t0 += 1
                    end

                    // Configure raw mode (cfmakeraw equivalent)
                    t0:32 = mem32[a2 + Termios.c_iflag]
                    movi @t1, RAW_IFLAG_MASK
                    t0 &= t1
                    mem32[a2 + Termios.c_iflag] = t0:32

                    t0:32 = mem32[a2 + Termios.c_oflag]
                    movi @t1, RAW_OFLAG_MASK
                    t0 &= t1
                    mem32[a2 + Termios.c_oflag] = t0:32

                    t0:32 = mem32[a2 + Termios.c_lflag]
                    movi @t1, RAW_LFLAG_MASK
                    t0 &= t1
                    mem32[a2 + Termios.c_lflag] = t0:32

                    t0:32 = mem32[a2 + Termios.c_cflag]
                    movi @t1, RAW_CFLAG_MASK
                    t0 &= t1
                    t0 |= CS8
                    mem32[a2 + Termios.c_cflag] = t0:32

                    t0 = 1
                    mem8[a2 + Termios.c_cc + VMIN_IDX] = t0
                    t0 = 0
                    mem8[a2 + Termios.c_cc + VTIME_IDX] = t0

                    // ioctl(fd_in, TCSETS, &raw_tios)
                    a0:32 = mem32[ctx + TermLinuxCtx.fd_in]
                    movi @a1, TCSETS
                    sys_trap sys.SYS_IOCTL
                    if res >=s 0 then
                        t0 = 1
                        mem32[ctx + TermLinuxCtx.is_raw] = t0:32
                    end
                end

                // Install SIGWINCH handler via rt_sigaction(SIGWINCH, &sa, NULL, 8)
                addr_stack @a1, frame.sa
                addr @t0, _sigwinch_handler
                mem64[a1 + sys.KernelSigAction.sa_handler] = t0
                t0 = 0
                t1 = 0
                if_arch x86
                    mov @t0, sys.SA_RESTORER
                    lea @t1, [rel _sigreturn]
                elseif_arch aarch64
                    mov @t0, 0
                    mov @t1, 0
                end
                mem64[a1 + sys.KernelSigAction.sa_flags] = t0
                mem64[a1 + sys.KernelSigAction.sa_restorer] = t1
                t0 = 0
                mem64[a1 + sys.KernelSigAction.sa_mask] = t0

                a0 = sys.SIGWINCH
                a2 = 0
                if_arch x86
                    mov r10d, 8
                elseif_arch aarch64
                    mov @a3, 8
                end
                sys_trap sys.SYS_RT_SIGACTION

                // Emit terminal enter escape sequence in one write
                a0:32 = mem32[ctx + TermLinuxCtx.fd_out]
                addr @a1, seq_term_enter
                a2 = SEQ_TERM_ENTER_LEN
                sys_trap sys.SYS_WRITE

                res = 0
            end
            ret
        end

    // leave(ctx: arg0)
    leave:
        do
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
            let t0 @ abi.t0
            let ctx @ abi.s0

            frame save abi.s0, align 16
                ctx = a0

                a0:32 = mem32[ctx + TermLinuxCtx.fd_out]
                addr @a1, seq_term_leave
                a2 = SEQ_TERM_LEAVE_LEN
                sys_trap sys.SYS_WRITE

                t0:32 = mem32[ctx + TermLinuxCtx.is_raw]
                if t0 ~= 0 then
                    a0:32 = mem32[ctx + TermLinuxCtx.fd_in]
                    movi @a1, TCSETS
                    a2 = ctx
                    a2 += TermLinuxCtx.orig_tios
                    sys_trap sys.SYS_IOCTL
                    t0 = 0
                    mem32[ctx + TermLinuxCtx.is_raw] = t0:32
                end
            end
            ret
        end

    // winsize(ctx: arg0, out_cols: arg1, out_rows: arg2) -> 0 ok, -1 fallback (80x24)
    winsize:
        do
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
            let t0 @ abi.t0, t1 @ abi.t1
            let res @ abi.ret0
            let out_c @ abi.s0, out_r @ abi.s1

            frame save abi.s0, abi.s1, locals(ws: sys.Winsize), align 16
                out_c = a1
                out_r = a2

                a0:32 = mem32[a0 + TermLinuxCtx.fd_out]
                movi @a1, TIOCGWINSZ
                addr_stack @a2, frame.ws
                sys_trap sys.SYS_IOCTL

                if res >=s 0 then
                    t0 = mem16[stack + frame.ws + sys.Winsize.ws_col]
                    t1 = mem16[stack + frame.ws + sys.Winsize.ws_row]
                    if t0 ~= 0 then
                        if t1 ~= 0 then
                            mem32[out_c] = t0:32
                            mem32[out_r] = t1:32
                            res = 0
                            // fall through to frame epilogue
                        else
                            t0 = 80
                            t1 = 24
                            mem32[out_c] = t0:32
                            mem32[out_r] = t1:32
                            res = -1
                        end
                    else
                        t0 = 80
                        t1 = 24
                        mem32[out_c] = t0:32
                        mem32[out_r] = t1:32
                        res = -1
                    end
                else
                    t0 = 80
                    t1 = 24
                    mem32[out_c] = t0:32
                    mem32[out_r] = t1:32
                    res = -1
                end
            end
            ret
        end

    // poll_read(fd_in: arg0, buf: arg1, cap: arg2, timeout_ms: arg3)
    // -> bytes_read (>0), 0=timeout/EINTR, <0=EOF/err
    poll_read:
        do
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
            let t0 @ abi.t0, t1 @ abi.t1
            let res @ abi.ret0
            let fd_s @ abi.s0, buf_s @ abi.s1, cap_s @ abi.s2

            frame save abi.s0, abi.s1, abi.s2, locals(pfd: sys.PollFd, ts: sys.Timespec), align 16
                fd_s  = a0
                buf_s = a1
                cap_s = a2

                mem32[stack + frame.pfd + sys.PollFd.fd] = a0:32
                t0 = sys.POLLIN
                mem16[stack + frame.pfd + sys.PollFd.events] = t0
                t0 = 0
                mem16[stack + frame.pfd + sys.PollFd.revents] = t0

                addr_stack @a0, frame.pfd
                a1 = 1
                if_arch x86
                    mov @a2, @a3
                    sys_trap sys.SYS_POLL
                elseif_arch aarch64
                    cmp @a3, 0
                    b.ge .tlpr_has_to
                    mov @a2, 0
                    b .tlpr_ppoll
                .tlpr_has_to:
                    mov @t1, 1000
                    udiv @t0, @a3, @t1
                    msub @a3, @t0, @t1, @a3
                    movz @t1, 0x4240
                    movk @t1, 0x000f, lsl 16
                    mul @a3, @a3, @t1
                    add @a2, sp, frame.ts
                    str @t0, [@a2, sys.Timespec.tv_sec]
                    str @a3, [@a2, sys.Timespec.tv_nsec]
                .tlpr_ppoll:
                    mov @a3, 0
                    mov @a4, 8
                    sys_trap sys.SYS_PPOLL
                end

                if res == 0 then
                    res = 0
                elseif res <s 0 then
                    t0 = -sys.EINTR
                    if res == t0 then
                        res = 0
                    end
                else
                    t0 = mem16[stack + frame.pfd + sys.PollFd.revents]
                    t1 = t0
                    t1 &= sys.POLLIN
                    if t1 ~= 0 then
                        a0:32 = fd_s:32
                        a1 = buf_s
                        a2 = cap_s
                        sys_trap sys.SYS_READ
                        if res == 0 then
                            res = -1
                        else
                            t0 = -sys.EINTR
                            if res == t0 then
                                res = 0
                            end
                        end
                    else
                        t1 = t0
                        t1 &= sys.POLLHUP | sys.POLLERR
                        if t1 ~= 0 then
                            res = -1
                        else
                            res = 0
                        end
                    end
                end
            end
            ret
        end

    // write_frame(fd_out: arg0, buf: arg1, len: arg2) -> bytes written or -errno
    // Single write() syscall per frame.
    write_frame:
        do
            let len @ abi.arg2
            let res @ abi.ret0
            if len == 0 then
                res = 0
                ret
            end
            sys_trap sys.SYS_WRITE
            ret
        end
end
