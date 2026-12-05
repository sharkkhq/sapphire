// std/os/kqueue_darwin.asm — Layer 2: macOS ARM64 kqueue(2)/kevent(2) Event Loop
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Provides:
//   kq_create()                                       -> kq_fd or -errno
//   kq_ctl(kq_fd, ident, filter, flags, data, udata)  -> 0 or -errno
//   kq_add_read(kq_fd, fd, udata)                     -> 0 or -errno
//   kq_add_timer_ms(kq_fd, timer_id, ms, udata)       -> 0 or -errno (oneshot ms timer)
//   kq_wait_ms(kq_fd, events_out, max_events, ms)     -> ready_count or -errno (-1 ms = block forever)

import "../abi/darwin.asm" as dar

if_abi darwin_a64

contract kq_create
    inputs    none
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract kq_ctl
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x5, x9, x16, flags
    stack_max 64
    stack_net 0
end

contract kq_add_read
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, x9, x16, flags
    stack_max 64
    stack_net 0
end

contract kq_add_timer_ms
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x9, x16, flags
    stack_max 64
    stack_net 0
end

contract kq_wait_ms
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x9..x11, x16, flags
    stack_max 64
    stack_net 0
end

region text, align=16

// kq_create() -> x0=kq_fd or -errno
align 4
kq_create:
    mov x16, dar.SYS_KQUEUE
    svc 0x80
    b.cs .kqc_err
    ret
.kqc_err:
    neg x0, x0
    ret

// kq_ctl(x0=kq_fd, x1=ident, x2=filter, x3=flags, x4=data, x5=udata) -> x0=0 or -errno
align 4
kq_ctl:
    frame locals(kev: dar.Kevent), align 16
        str x1, [sp, frame.kev + dar.Kevent.ident]
        strh w2, [sp, frame.kev + dar.Kevent.filter]
        strh w3, [sp, frame.kev + dar.Kevent.flags]
        str wzr, [sp, frame.kev + dar.Kevent.fflags]
        str x4, [sp, frame.kev + dar.Kevent.data]
        str x5, [sp, frame.kev + dar.Kevent.udata]

        // kevent(kq_fd, &kev, 1, NULL, 0, NULL)
        add x1, sp, frame.kev
        mov x2, 1
        mov x3, 0
        mov x4, 0
        mov x5, 0
        mov x16, dar.SYS_KEVENT
        svc 0x80
        b.cs .kctl_err
        mov x0, 0
        b .kctl_done
    .kctl_err:
        neg x0, x0
    .kctl_done:
    end
    ret

// kq_add_read(x0=kq_fd, x1=fd, x2=udata) -> x0=0 or -errno
align 4
kq_add_read:
    mov x5, x2
    mov x2, dar.EVFILT_READ
    mov x3, dar.EV_ADD | dar.EV_ENABLE
    mov x4, 0
    b kq_ctl

// kq_add_timer_ms(x0=kq_fd, x1=timer_id, x2=period_ms, x3=udata) -> x0=0 or -errno
align 4
kq_add_timer_ms:
    mov x5, x3
    mov x4, x2
    mov x2, dar.EVFILT_TIMER
    mov x3, dar.EV_ADD | dar.EV_ENABLE | dar.EV_ONESHOT
    b kq_ctl

// kq_wait_ms(x0=kq_fd, x1=Kevent* events_out, x2=max_events, x3=timeout_ms_or_neg1) -> x0=count or -errno
align 4
kq_wait_ms:
    frame locals(ts: dar.Timespec), align 16
        mov x9, x0                      // kq_fd
        mov x10, x1                     // events_out
        mov x11, x2                     // max_events
        cmp x3, 0
        b.lt .kw_block
        // Convert timeout_ms (x3) -> tv_sec = ms / 1000, tv_nsec = (ms % 1000) * 1_000_000
        mov x4, 1000
        udiv x5, x3, x4                 // tv_sec
        msub x2, x5, x4, x3             // rem_ms
        movz x4, 0x4240
        movk x4, 0x000f, lsl 16         // 1,000,000
        mul x2, x2, x4                  // tv_nsec
        str x5, [sp, frame.ts + dar.Timespec.tv_sec]
        str x2, [sp, frame.ts + dar.Timespec.tv_nsec]
        add x5, sp, frame.ts
        b .kw_retry
    .kw_block:
        mov x5, 0                       // NULL timespec = block indefinitely
    .kw_retry:
        mov x0, x9
        mov x1, 0                       // changelist = NULL
        mov x2, 0                       // nchanges = 0
        mov x3, x10                     // eventlist
        mov x4, x11                     // nevents
        mov x16, dar.SYS_KEVENT
        svc 0x80
        b.cs .kw_chk
        b .kw_done
    .kw_chk:
        cmp x0, dar.EINTR
        b.eq .kw_retry
        neg x0, x0
    .kw_done:
    end
    ret

end

end
