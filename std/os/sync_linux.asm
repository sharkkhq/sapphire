// std/os/sync_linux.asm — Layer 2: Portable Dual-Arch Linux Futex Synchronization Primitives
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/atomic.asm)
// Regions: text (0 bytes emitted on import)

import "../abi/linux.asm" as sys
import "../atomic.asm" as atom

if_arch x86
    bits 64
end

// ---- Synchronization Primitives (caller-owned, 8 bytes each) ----

// 3-state futex mutex: 0 = unlocked, 1 = locked (uncontended), 2 = locked (contended)
struct Mutex, layout=c
    state: u32                  // +0
    _pad:  u32                  // +4
end
assert Mutex.state == 0
assert Mutex.SIZE == 8

// One-time initializer: 0 = uninit, 1 = running, 2 = done
struct Once, layout=c
    state: u32                  // +0
    _pad:  u32                  // +4
end
assert Once.state == 0
assert Once.SIZE == 8

// Counting semaphore
struct Semaphore, layout=c
    count: u32                  // +0
    _pad:  u32                  // +4
end
assert Semaphore.count == 0
assert Semaphore.SIZE == 8

// ---- Routine Contracts ----

// hydro: function futex_wait(uaddr: *u32, expected: u32): i32
contract futex_wait
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function futex_wake(uaddr: *u32, count: u32): i32
contract futex_wake
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function mutex_init(m: *Mutex)
contract mutex_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1
    stack_max 0
    stack_net 0
end

// hydro: function mutex_trylock(m: *Mutex): bool
contract mutex_trylock
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
    stack_max 16
    stack_net 0
end

// hydro: function mutex_lock(m: *Mutex)
contract mutex_lock
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function mutex_unlock(m: *Mutex)
contract mutex_unlock
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function once_init(o: *Once)
contract once_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1
    stack_max 0
    stack_net 0
end

// hydro: function once_begin(o: *Once): bool
contract once_begin
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function once_finish(o: *Once)
contract once_finish
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function sem_init(s: *Semaphore, initial: u32)
contract sem_init
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg2
    stack_max 0
    stack_net 0
end

// hydro: function sem_trywait(s: *Semaphore): bool
contract sem_trywait
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// hydro: function sem_wait(s: *Semaphore)
contract sem_wait
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end

// hydro: function sem_post(s: *Semaphore)
contract sem_post
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

region text

align 4

// ---- Raw Futex Wrappers ----

// futex_wait(arg0=uaddr, arg1=expected) -> ret0=0 or -errno
futex_wait:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        a2 = a1
        a1 = sys.FUTEX_WAIT_PRIVATE
        if_arch x86
            xor r10d, r10d
            sys_trap sys.SYS_FUTEX
        elseif_arch aarch64
            mov @a3, 0
            sys_trap sys.SYS_FUTEX
        end
        ret
    end

// futex_wake(arg0=uaddr, arg1=count) -> ret0=woken count or -errno
futex_wake:
    do
        let a1 @ abi.arg1, a2 @ abi.arg2
        a2 = a1
        a1 = sys.FUTEX_WAKE_PRIVATE
        if_arch x86
            sys_trap sys.SYS_FUTEX
        elseif_arch aarch64
            sys_trap sys.SYS_FUTEX
        end
        ret
    end

// ---- Mutex ----

// mutex_init(arg0=m)
mutex_init:
    do
        let m @ abi.arg0, zero @ abi.arg1
        zero = 0
        mem64[m] = zero
        ret
    end

// mutex_trylock(arg0=m) -> ret0=1 if acquired, 0 otherwise
mutex_trylock:
    do
        let a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0, ok @ abi.ret1
        frame save abi.lr, align 16
            a1 = 0
            a2 = 1
            invoke atom.compare_exchange_u32
            res = ok
        end
        ret
    end

// mutex_lock(arg0=m)
mutex_lock:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0, ok @ abi.ret1
        let m @ abi.s0
        frame save abi.lr, abi.s0, align 16
            m = a0
            // Fast path: uncontended 0 -> 1
            a1 = 0
            a2 = 1
            invoke atom.compare_exchange_u32
            if ok:32 == 0 then
                // Slow path: set state to 2 (contended) and sleep until we swap 0 -> 2
                repeat
                    a0 = m
                    a1 = 2
                    invoke atom.exchange_u32
                    if res:32 == 0 then
                        break
                    end
                    a0 = m
                    a1 = 2
                    invoke futex_wait
                until m == 0
            end
        end
        ret
    end

// mutex_unlock(arg0=m)
mutex_unlock:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let m @ abi.s0
        frame save abi.lr, abi.s0, align 16
            m = a0
            a1 = 0
            invoke atom.exchange_u32
            if res:32 == 2 then
                a0 = m
                a1 = 1
                invoke futex_wake
            end
        end
        ret
    end

// ---- Once ----

// once_init(arg0=o)
once_init:
    do
        let o @ abi.arg0, zero @ abi.arg1
        zero = 0
        mem64[o] = zero
        ret
    end

// once_begin(arg0=o) -> ret0=1 for the single winner, 0 for losers after init completes
once_begin:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0, ok @ abi.ret1
        let o @ abi.s0
        frame save abi.lr, abi.s0, align 16
            o = a0
            repeat
                a0 = o
                invoke atom.load_acquire_u32
                if res:32 == 2 then
                    res = 0
                    break
                end
                if res:32 == 0 then
                    a0 = o
                    a1 = 0
                    a2 = 1
                    invoke atom.compare_exchange_u32
                    if ok:32 == 1 then
                        res = 1
                        break
                    end
                else
                    a0 = o
                    a1 = 1
                    invoke futex_wait
                end
            until o == 0
        end
        ret
    end

// once_finish(arg0=o)
once_finish:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let o @ abi.s0
        frame save abi.lr, abi.s0, align 16
            o = a0
            a1 = 2
            invoke atom.store_release_u32
            a0 = o
            movi @a1, 0x7fffffff
            invoke futex_wake
        end
        ret
    end

// ---- Semaphore ----

// sem_init(arg0=s, arg1=initial)
sem_init:
    do
        let s @ abi.arg0, initial @ abi.arg1, zero @ abi.arg2
        zero = 0
        mem32[s + Semaphore.count] = initial:32
        mem32[s + Semaphore._pad] = zero:32
        ret
    end

// sem_trywait(arg0=s) -> ret0=1 if decremented, 0 if count was 0
sem_trywait:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0, ok @ abi.ret1
        let s @ abi.s0, cur @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s = a0
            invoke atom.load_acquire_u32
            cur = res
            while cur:32 ~= 0 do
                a0 = s
                a1 = cur
                a2 = cur
                a2:32 -= 1
                invoke atom.compare_exchange_u32
                if ok:32 == 1 then
                    res = 1
                    break
                end
                cur = res
            end
            if cur:32 == 0 then
                res = 0
            end
        end
        ret
    end

// sem_wait(arg0=s)
sem_wait:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let s @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s = a0
            repeat
                a0 = s
                invoke sem_trywait
                if res:32 == 1 then
                    break
                end
                a0 = s
                a1 = 0
                invoke futex_wait
            until s == 0
        end
        ret
    end

// sem_post(arg0=s)
sem_post:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let s @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s = a0
            a1 = 1
            invoke atom.fetch_add_u32
            a0 = s
            a1 = 1
            invoke futex_wake
        end
        ret
    end

end
