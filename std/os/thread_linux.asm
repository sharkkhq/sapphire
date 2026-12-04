// std/os/thread_linux.asm — Layer 2: Portable Dual-Arch Linux Threads, Condvar, Barrier & RwLock
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/atomic.asm), Layer 2 (std/os/sync_linux.asm)
// Regions: text (0 bytes emitted on import)
//
// Threading & kernel ABI notes:
//   - thread_spawn uses SYS_CLONE with:
//       CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND | CLONE_THREAD |
//       CLONE_SYSVSEM | CLONE_PARENT_SETTID | CLONE_CHILD_CLEARTID
//     Passing the same ctid_ptr for both ptid and ctid ensures the kernel writes
//     *ctid_ptr = tid BEFORE waking the child or returning to the parent, eliminating
//     any join race against a not-yet-scheduled child.
//   - thread_join uses NON-PRIVATE FUTEX_WAIT (0), NOT FUTEX_WAIT_PRIVATE (128),
//     matching Linux mm_release()'s non-private FUTEX_WAKE(ctid_ptr, 1) so joins
//     work on both private anonymous and MAP_SHARED / memfd mappings.
//   - Child threads terminate via raw SYS_EXIT(0) (never SYS_EXIT_GROUP).
//   - Single-joiner contract (matches pthread_join; kernel wakes 1 waiter).

import "../abi/linux.asm" as sys
import "../atomic.asm" as atom
import "sync_linux.asm" as sync

if_arch x86
    bits 64
end

// ---- Constants ----

CLONE_THREAD_FLAGS = sys.CLONE_VM | sys.CLONE_FS | sys.CLONE_FILES | sys.CLONE_SIGHAND | sys.CLONE_THREAD | sys.CLONE_SYSVSEM | sys.CLONE_PARENT_SETTID | sys.CLONE_CHILD_CLEARTID

// ---- Synchronization Structs (caller-owned) ----

// Futex sequence-counter condition variable (8 bytes, 4-byte aligned)
struct Condvar, layout=c
    seq:  u32               // +0 monotonic signal generation (futex word)
    _pad: u32               // +4
end
assert Condvar.SIZE == 8
assert Condvar.seq  == 0

// Reusable multi-epoch thread barrier (16 bytes, 4-byte aligned)
struct Barrier, layout=c
    target:  u32            // +0 participant count N (>= 1)
    arrived: u32            // +4 arrivals in current epoch
    epoch:   u32            // +8 monotonic epoch counter (futex word)
    _pad:    u32            // +12
end
assert Barrier.SIZE    == 16
assert Barrier.target  == 0
assert Barrier.arrived == 4
assert Barrier.epoch   == 8

// ---- Callback Contract ----

contract thread_entry_cb
    callback
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile, abi.lr, flags
    stack_max 0
    stack_net 0
end

// ---- Routine Contracts ----

// hydro: function thread_exit(code: i32)
contract thread_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

if_arch aarch64
    contract _thread_trampoline
        inputs    none
        outputs   none
        clobbers  x0..x30, v0..v7, v16..v31, flags
        stack_max 16
        noreturn
    end
elseif_arch x86_64
    contract _thread_trampoline
        inputs    none
        outputs   none
        clobbers  abi.volatile, abi.callee_saved_gp, abi.syscall_clobbers, flags
        stack_max 16
        noreturn
    end
end

// hydro: function thread_self(): i32
contract thread_self
    inputs    none
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function thread_spawn(fn_ptr: *const u8, arg: u64, stack_top: *u8, ctid_ptr: *u32): i64
contract thread_spawn
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
    stack_max 16
    stack_net 0
end

// hydro: function thread_join(ctid_ptr: *u32): i64
contract thread_join
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function cond_init(cv: *Condvar)
contract cond_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function cond_wait(cv: *Condvar, m: *sync.Mutex)
contract cond_wait
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 96
    stack_net 0
end

// hydro: function cond_signal(cv: *Condvar)
contract cond_signal
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function cond_broadcast(cv: *Condvar)
contract cond_broadcast
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function barrier_init(b: *Barrier, count: u32): i64
contract barrier_init
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function barrier_wait(b: *Barrier): bool
contract barrier_wait
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end

// ============================================================================
// Region: text (Layer 2 Linux threading & futex synchronization)
// ============================================================================

region text, align=16

// thread_exit(arg0=code) — terminates ONLY the calling thread (SYS_EXIT, not SYS_EXIT_GROUP)
thread_exit:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT
        end
    end

// _thread_trampoline — internal noreturn entry for newly cloned child threads.
// Entered with child SP 16-byte aligned pointing to [0]=fn_ptr, [8]=arg.
_thread_trampoline:
    do
        if_arch x86
            xor ebp, ebp
            mov rax, [rsp]
            mov rdi, [rsp + 8]
            call rax // advise:contract thread_entry_cb
            xor edi, edi
            jmp thread_exit
        elseif_arch aarch64
            mov x29, 0
            mov x30, 0
            ldp x9, x0, [sp]
            blr x9 // advise:contract thread_entry_cb
            mov x0, 0
            b thread_exit
        end
    end

// thread_self() -> ret0=tid (Linux kernel thread ID via SYS_GETTID)
thread_self:
    do
        if_arch x86
            sys_trap sys.SYS_GETTID
        elseif_arch aarch64
            sys_trap sys.SYS_GETTID
        end
        ret
    end

// thread_spawn(arg0=fn_ptr, arg1=arg, arg2=stack_top, arg3=ctid_ptr) -> ret0=tid (>0) or -errno
thread_spawn:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        if a2 <u 32 then
            movi @res, -sys.EINVAL
            ret
        end
        if a3 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        // SYS_FUTEX requires 4-byte aligned ctid_ptr
        t0 = a3
        t0 &= 3
        if t0 ~= 0 then
            movi @res, -sys.EINVAL
            ret
        end

        // Align child stack down to 16B and stash [fn_ptr, arg] on child stack before clone
        movi @t0, -16
        a2 &= t0
        a2 -= 16
        mem64[a2 + 0] = a0
        mem64[a2 + 8] = a1

        // Marshal arch-specific SYS_CLONE args (x86-64: ctid in r10, tls in r8; AArch64: tls in x3, ctid in x4)
        if_arch x86
            mov rsi, rdx                    // child_stack
            mov rdx, rcx                    // ptid = ctid_ptr
            mov r10, rcx                    // ctid = ctid_ptr
            xor r8d, r8d                    // tls  = 0
            mov edi, CLONE_THREAD_FLAGS
            sys_trap sys.SYS_CLONE
            test rax, rax
            jz _thread_trampoline
        elseif_arch aarch64
            mov x1, x2                      // child_stack
            mov x2, x3                      // ptid = ctid_ptr
            mov x4, x3                      // ctid = ctid_ptr
            mov x3, 0                       // tls  = 0
            movi x0, CLONE_THREAD_FLAGS
            sys_trap sys.SYS_CLONE
            cbz x0, _thread_trampoline
        end
        ret
    end

// thread_join(arg0=ctid_ptr) -> ret0=0 on success or -errno
// Waits until kernel CLONE_CHILD_CLEARTID clears *ctid_ptr to 0 and wakes via non-private FUTEX_WAKE.
thread_join:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0
        let ctid_s @ abi.s0

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        t0 = a0
        t0 &= 3
        if t0 ~= 0 then
            movi @res, -sys.EINVAL
            ret
        end

        frame save abi.lr, abi.s0, align 16
            ctid_s = a0
            res = 0
            while ctid_s ~= 0 do
                a0 = ctid_s
                invoke atom.atomic_load_acq_u32
                if res:32 == 0 then
                    res = 0
                    break
                end

                // Raw non-private FUTEX_WAIT(ctid_ptr, observed_tid, NULL)
                a0 = ctid_s
                a2 = res
                a1 = sys.FUTEX_WAIT
                if_arch x86
                    xor r10d, r10d
                    sys_trap sys.SYS_FUTEX
                elseif_arch aarch64
                    mov @a3, 0
                    sys_trap sys.SYS_FUTEX
                end

                // Continue on 0, -EAGAIN, -EINTR; surface fatal errors (e.g., -EINVAL, -EFAULT)
                if res <s 0 then
                    movi @t0, -sys.EAGAIN
                    if res ~= t0 then
                        movi @t0, -sys.EINTR
                        if res ~= t0 then
                            break
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Condvar ----

// cond_init(arg0=cv)
cond_init:
    do
        let cv @ abi.arg0
        let t0 @ abi.t0

        if cv ~= 0 then
            t0 = 0
            mem64[cv] = t0
        end
        ret
    end

// cond_wait(arg0=cv, arg1=mutex)
// Caller MUST hold `mutex` on entry; `mutex` is atomically released around sleep and re-acquired on return.
cond_wait:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let cv_s @ abi.s0, m_s @ abi.s1, seq_s @ abi.s2

        if a0 == 0 then
            ret
        end
        if a1 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            cv_s = a0
            m_s  = a1

            // Sample seq BEFORE unlocking mutex to prevent lost wakeups
            a0 = cv_s
            invoke atom.atomic_load_acq_u32
            seq_s = res

            a0 = m_s
            invoke sync.mutex_unlock

            a0 = cv_s
            a1 = seq_s
            invoke sync.futex_wait

            a0 = m_s
            invoke sync.mutex_lock
        end
        ret
    end

// cond_signal(arg0=cv)
cond_signal:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let cv_s @ abi.s0

        if a0 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, align 16
            cv_s = a0
            a1 = 1
            invoke atom.atomic_fetch_add_u32

            a0 = cv_s
            a1 = 1
            invoke sync.futex_wake
        end
        ret
    end

// cond_broadcast(arg0=cv)
cond_broadcast:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let cv_s @ abi.s0

        if a0 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, align 16
            cv_s = a0
            a1 = 1
            invoke atom.atomic_fetch_add_u32

            a0 = cv_s
            movi @a1, 0x7fffffff
            invoke sync.futex_wake
        end
        ret
    end

// ---- Barrier ----

// barrier_init(arg0=b, arg1=count) -> ret0=0 ok or -EINVAL
barrier_init:
    do
        let b @ abi.arg0, cnt @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0

        if b == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        if cnt:32 == 0 then
            movi @res, -sys.EINVAL
            ret
        end

        t0 = 0
        mem32[b + Barrier.target]  = cnt:32
        mem32[b + Barrier.arrived] = t0:32
        mem32[b + Barrier.epoch]   = t0:32
        mem32[b + Barrier._pad]    = t0:32
        res = 0
        ret
    end

// barrier_wait(arg0=b) -> ret0=1 for the single leader thread per epoch, 0 for all others
barrier_wait:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0
        let b_s @ abi.s0, ep_s @ abi.s1, tgt_s @ abi.s2

        if a0 == 0 then
            res = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            b_s = a0
            tgt_s:32 = mem32[b_s + Barrier.target]

            // MUST load epoch BEFORE incrementing arrived so we never sample next epoch!
            a0 = b_s
            a0 += Barrier.epoch
            invoke atom.atomic_load_acq_u32
            ep_s = res

            a0 = b_s
            a0 += Barrier.arrived
            a1 = 1
            invoke atom.atomic_fetch_add_u32
            res:32 += 1

            if res:32 == tgt_s:32 then
                // Single leader: reset arrived BEFORE publishing next epoch
                a0 = b_s
                a0 += Barrier.arrived
                a1 = 0
                invoke atom.atomic_store_rel_u32

                a0 = b_s
                a0 += Barrier.epoch
                a1 = ep_s
                a1:32 += 1
                invoke atom.atomic_store_rel_u32

                if tgt_s:32 >u 1 then
                    a0 = b_s
                    a0 += Barrier.epoch
                    movi @a1, 0x7fffffff
                    invoke sync.futex_wake
                end
                res = 1
            else
                while b_s ~= 0 do
                    a0 = b_s
                    a0 += Barrier.epoch
                    invoke atom.atomic_load_acq_u32
                    if res:32 ~= ep_s:32 then
                        break
                    end
                    a0 = b_s
                    a0 += Barrier.epoch
                    a1 = ep_s
                    invoke sync.futex_wait
                end
                res = 0
            end
        end
        ret
    end

end
