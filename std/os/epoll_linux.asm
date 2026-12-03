// std/os/epoll_linux.asm — Layer 2: Portable Linux epoll + monotonic clock wrappers
// Dependencies: Layer 0 (std/abi/linux.asm)
// Emits 0 bytes on import.
// Regions: text

import "../abi/linux.asm" as sys

if_arch x86
    bits 64
end

// Maximum number of kernel epoll_event entries fetched in a single epoll_wait call.
// If max_events > EPOLL_WAIT_BATCH_MAX, the kernel batch is capped at 64 per call
// (standard non-blocking epoll semantics: callers loop on readiness).
EPOLL_WAIT_BATCH_MAX = 64

// Portable 16-byte aligned epoll event result (identical layout on x86-64 and AArch64;
// insulates callers from x86-64's 12-byte packed unaligned struct epoll_event).
struct EvResult, layout=c
    events: u32
    _pad:   u32
    data:   u64
end
assert EvResult.SIZE == 16
assert EvResult.events == 0
assert EvResult.data == 8

// ---- Public Contracts ----

// hydro: function epoll_create(flags: u32): i32
contract epoll_create
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function epoll_ctl(epfd: i32, op: i32, fd: i32, events: u32, user_data: u64): i32
contract epoll_ctl
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg3, abi.t0, abi.syscall_clobbers, flags
    stack_max 24
    stack_net 0
end

// hydro: function epoll_wait(epfd: i32, out: *EvResult, max_events: u32, timeout_ms: i32): i32
contract epoll_wait
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 1040
    stack_net 0
end

// hydro: function clock_monotonic_ns(): u64
contract clock_monotonic_ns
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 24
    stack_net 0
end

region text
    align 4

    // epoll_create(flags) -> epfd >= 0 or -errno
    epoll_create:
        do
            let ep_flags @ abi.arg0
            ep_flags:32 = ep_flags:32
            if_arch aarch64
                sys_trap sys.SYS_EPOLL_CREATE1
            elseif_arch x86
                sys_trap sys.SYS_EPOLL_CREATE1
            end
            ret
        end

    // epoll_ctl(epfd, op, fd, events, user_data) -> 0 or -errno
    // Packs arch-native kernel struct epoll_event on the stack and invokes SYS_EPOLL_CTL.
    epoll_ctl:
        do
            let epfd @ abi.arg0, op @ abi.arg1, fd @ abi.arg2
            let events @ abi.arg3, user_data @ abi.arg4
            let ev_ptr @ abi.t0

            frame locals(ev: sys.EpollEvent), align 16
                addr_stack @ev_ptr, frame.ev
                mem32[ev_ptr] = events:32
                if_arch aarch64
                    str wzr, [@ev_ptr, 4]
                    str @user_data, [@ev_ptr, 8]
                    mov x3, @ev_ptr
                    sys_trap sys.SYS_EPOLL_CTL
                elseif_arch x86
                    mov qword [@ev_ptr + 4], @user_data
                    // @ev_ptr is abi.t0 == r10 (4th Linux x86-64 syscall arg)
                    sys_trap sys.SYS_EPOLL_CTL
                end
            end
            ret
        end

    // epoll_wait(epfd, out, max_events, timeout_ms) -> ready count >= 0 or -errno
    // Uses SYS_EPOLL_PWAIT(epfd, kbuf, min(max_events, 64), timeout_ms, NULL, 8)
    // and unpacks arch-native epoll_event slots into aligned 16-byte EvResult entries.
    epoll_wait:
        do
            let epfd @ abi.arg0, out @ abi.arg1, max_ev @ abi.arg2, timeout @ abi.arg3
            let sigmask @ abi.arg4, sigsz @ abi.arg5
            let ev_mask @ abi.t0, ev_data @ abi.t1
            let result @ abi.ret0
            let saved_out @ abi.s0

            if out == 0 then
                result = -sys.EINVAL
                ret
            end

            max_ev:32 = max_ev:32
            if max_ev == 0 then
                result = -sys.EINVAL
                ret
            end
            if max_ev >u EPOLL_WAIT_BATCH_MAX then
                max_ev = EPOLL_WAIT_BATCH_MAX
            end

            timeout = sext32(timeout)

            frame save abi.s0, locals(kbuf: u8[1024]), align 16
                saved_out = out
                addr_stack @out, frame.kbuf
                sigmask = 0
                sigsz = 8
                if_arch aarch64
                    sys_trap sys.SYS_EPOLL_PWAIT
                elseif_arch x86
                    mov r10, @timeout
                    sys_trap sys.SYS_EPOLL_PWAIT
                end

                // Preserve return count in max_ev (arg2) while unpacking
                max_ev = result
                if max_ev >s 0 then
                    timeout = max_ev
                    addr_stack @sigmask, frame.kbuf
                    sigsz = saved_out
                    while timeout >s 0 do
                        ev_mask:32 = mem32[sigmask]
                        mem32[sigsz] = ev_mask:32
                        ev_mask:32 = 0
                        mem32[sigsz + 4] = ev_mask:32
                        if_arch aarch64
                            ldr @ev_data, [@sigmask, 8]
                            add @sigmask, @sigmask, 16
                        elseif_arch x86
                            mov @ev_data, qword [@sigmask + 4]
                            add @sigmask, 12
                        end
                        mem64[sigsz + 8] = ev_data
                        sigsz += 16
                        timeout -= 1
                    end
                end
                result = max_ev
            end
            ret
        end

    // clock_monotonic_ns() -> monotonic nanoseconds (tv_sec * 1_000_000_000 + tv_nsec)
    clock_monotonic_ns:
        do
            let clk_id @ abi.arg0, ts_ptr @ abi.arg1
            let sec @ abi.t0, nsec @ abi.t1
            let result @ abi.ret0

            frame locals(ts: sys.Timespec), align 16
                clk_id = sys.CLOCK_MONOTONIC
                addr_stack @ts_ptr, frame.ts
                if_arch aarch64
                    sys_trap sys.SYS_CLOCK_GETTIME
                elseif_arch x86
                    sys_trap sys.SYS_CLOCK_GETTIME
                end

                if result == 0 then
                    sec = mem64[stack + frame.ts + sys.Timespec.tv_sec]
                    nsec = mem64[stack + frame.ts + sys.Timespec.tv_nsec]
                    movi @ts_ptr, 1000000000
                    sec *= ts_ptr
                    sec += nsec
                    result = sec
                else
                    result = 0
                end
            end
            ret
        end
end
