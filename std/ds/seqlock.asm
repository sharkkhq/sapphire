// std/ds/seqlock.asm — Layer 1: Seqlock with Strict AArch64 + x86-64 Barriers
// Dependencies: Layer 1 (std/atomic.asm) — 100% freestanding, zero OS references
// Portable dual-arch (`aapcs64`, `sysv_x64`), explicit caller-owned storage.
// Regions: text (0 bytes emitted on import)
//
// Design:
//   - Single 64-byte cache-line isolated monotonic sequence counter (`seq`).
//     Even = stable, odd = write in progress.
//   - Strict ARMv8/AArch64 + x86-64 TSO memory ordering:
//       * `seqlock_write_begin`: store odd `seq` (release) followed by
//         `fence_release` (`dmb ish`) so payload writes cannot hoist before it.
//       * `seqlock_write_end`: store even `seq` with `stlr` (release) so prior
//         payload writes are visible before the even counter.
//       * `seqlock_read_retry`: `fence_acquire` (`dmb ishld`) BEFORE reloading
//         `seq` so earlier payload reads cannot sink past the reload.

import "../atomic.asm" as atom

if_arch x86
    bits 64
end

// ---- Seqlock Header (64 bytes, cache-line isolated) ----

struct Seqlock, layout=c
    seq:  u64       // +0  monotonic counter (even = stable, odd = write in progress)
    _pad: u8[56]    // +8
end

assert Seqlock.SIZE  == 64
assert Seqlock.ALIGN == 8
assert Seqlock.seq   == 0

// ============================================================================
// Routine Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function seqlock_init(sl: *Seqlock)
contract seqlock_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1, flags
    stack_max 16
    stack_net 0
end

// hydro: function seqlock_write_begin(sl: *Seqlock)
contract seqlock_write_begin
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 16
    stack_net 0
end

// hydro: function seqlock_write_end(sl: *Seqlock)
contract seqlock_write_end
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 16
    stack_net 0
end

// hydro: function seqlock_read_begin(sl: *const Seqlock): u64
contract seqlock_read_begin
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 16
    stack_net 0
end

// hydro: function seqlock_read_retry(sl: *const Seqlock, start_seq: u64): bool
contract seqlock_read_retry
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 32
    stack_net 0
end

// hydro: function seqlock_write_copy(sl: *Seqlock, dst: *u8, src: *const u8, len: usize)
contract seqlock_write_copy
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

// hydro: function seqlock_read_copy(sl: *const Seqlock, src: *const u8, dst: *u8, len: usize): bool
contract seqlock_read_copy
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 80
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding core)
// ============================================================================

region text

align 4

// seqlock_init(arg0=sl)
seqlock_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1

        if a0 == 0 then
            ret
        end

        frame save abi.lr, align 16
            a1 = 0
            invoke atom.atomic_store_rel_u64
        end
        ret
    end

// seqlock_write_begin(arg0=sl)
seqlock_write_begin:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let sl_s @ abi.s0

        if a0 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, align 16
            sl_s = a0
            invoke atom.atomic_load_acq_u64
            a1 = res
            a1 += 1
            a0 = sl_s
            invoke atom.atomic_store_rel_u64
            // dmb ish on AArch64 AFTER storing odd seq so payload writes cannot hoist before it
            invoke atom.fence_release
        end
        ret
    end

// seqlock_write_end(arg0=sl)
seqlock_write_end:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let sl_s @ abi.s0

        if a0 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, align 16
            sl_s = a0
            invoke atom.atomic_load_acq_u64
            a1 = res
            a1 += 1
            a0 = sl_s
            // stlr on AArch64 orders all prior payload writes before publishing even seq
            invoke atom.atomic_store_rel_u64
        end
        ret
    end

// seqlock_read_begin(arg0=sl) -> ret0=u64 (even seq)
seqlock_read_begin:
    do
        let a0 @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0
        let sl_s @ abi.s0

        if a0 == 0 then
            res = 0
            ret
        end

        frame save abi.lr, abi.s0, align 16
            sl_s = a0
            a0 = sl_s
            invoke atom.atomic_load_acq_u64
            t0 = res
            t0 &= 1
            while t0 ~= 0 do
                invoke atom.cpu_relax
                a0 = sl_s
                invoke atom.atomic_load_acq_u64
                t0 = res
                t0 &= 1
            end
        end
        ret
    end

// seqlock_read_retry(arg0=sl, arg1=start_seq) -> ret0=bool
seqlock_read_retry:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let sl_s @ abi.s0, start_s @ abi.s1

        if a0 == 0 then
            res = 1
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, align 16
            sl_s = a0
            start_s = a1

            // dmb ishld on AArch64 BEFORE reloading seq so earlier payload reads cannot sink past reload
            invoke atom.fence_acquire
            a0 = sl_s
            invoke atom.atomic_load_acq_u64

            if res ~= start_s then
                res = 1
            else
                res = 0
            end
        end
        ret
    end

// seqlock_write_copy(arg0=sl, arg1=dst, arg2=src, arg3=len)
seqlock_write_copy:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0
        let sl_s @ abi.s0, dst_s @ abi.s1, src_s @ abi.s2, len_s @ abi.s3

        if a0 == 0 then
            ret
        end
        if a3 ~= 0 then
            if a1 == 0 then
                ret
            end
            if a2 == 0 then
                ret
            end
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sl_s = a0
            dst_s = a1
            src_s = a2
            len_s = a3

            a0 = sl_s
            invoke seqlock_write_begin

            a0 = 0
            while a0 <u len_s do
                t0 = mem8[src_s + a0]
                mem8[dst_s + a0] = t0
                a0 += 1
            end

            a0 = sl_s
            invoke seqlock_write_end
        end
        ret
    end

// seqlock_read_copy(arg0=sl, arg1=src, arg2=dst, arg3=len) -> ret0=bool
seqlock_read_copy:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0
        let sl_s @ abi.s0, src_s @ abi.s1, dst_s @ abi.s2, len_s @ abi.s3, seq_s @ abi.s4

        if a0 == 0 then
            res = 0
            ret
        end
        if a3 ~= 0 then
            if a1 == 0 then
                res = 0
                ret
            end
            if a2 == 0 then
                res = 0
                ret
            end
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sl_s = a0
            src_s = a1
            dst_s = a2
            len_s = a3

            a0 = sl_s
            invoke atom.atomic_load_acq_u64
            seq_s = res

            t0 = seq_s
            t0 &= 1
            if t0 ~= 0 then
                res = 0
            else
                a0 = 0
                while a0 <u len_s do
                    t0 = mem8[src_s + a0]
                    mem8[dst_s + a0] = t0
                    a0 += 1
                end

                a0 = sl_s
                a1 = seq_s
                invoke seqlock_read_retry
                if res ~= 0 then
                    res = 0
                else
                    res = 1
                end
            end
        end
        ret
    end

end
