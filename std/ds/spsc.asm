// std/ds/spsc.asm — Layer 1: Arbitrary-Stride Acquire/Release SPSC Ring Buffer
// Dependencies: Layer 1 (std/atomic.asm) — 100% freestanding, zero OS references
// Portable dual-arch (`aapcs64`, `sysv_x64`), explicit caller-owned storage.
// Regions: text (0 bytes emitted on import)
//
// Design:
//   - Cache-line separated consumer (`head`, line 0), producer (`tail`, line 1),
//     and immutable metadata (`buf`, `elem_size`, `mask`, `cap`, line 2).
//   - Monotonic 32-bit `head` and `tail` indices with power-of-two capacity
//     `2 <= cap <= 0x80000000`; modulo 2^32 subtraction handles wraparound.
//   - Arbitrary byte stride (`elem_size >= 1`) copied bytewise to handle odd
//     strides and unaligned caller pointers cleanly.

import "../atomic.asm" as atom

if_arch x86
    bits 64
end

// ---- SpscRing Header (192 bytes, 64-byte cache-line separated) ----

struct SpscRing, layout=c
    head:      u32      // +0   consumer-owned monotonic u32 index (cache line 0)
    _pad0:     u8[60]   // +4
    tail:      u32      // +64  producer-owned monotonic u32 index (cache line 1)
    _pad1:     u8[60]   // +68
    buf:       u64      // +128 immutable metadata (cache line 2)
    elem_size: u64      // +136
    mask:      u32      // +144 (cap_pow2 - 1)
    cap:       u32      // +148 (cap_pow2)
    _pad2:     u8[40]   // +152
end

assert SpscRing.SIZE      == 192
assert SpscRing.ALIGN     == 8
assert SpscRing.head      == 0
assert SpscRing.tail      == 64
assert SpscRing.buf       == 128
assert SpscRing.elem_size == 136
assert SpscRing.mask      == 144
assert SpscRing.cap       == 148

// ============================================================================
// Routine Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function spsc_init(ring: *SpscRing, buf: *u8, cap_pow2: usize, elem_size: usize): bool
contract spsc_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret1, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function spsc_push(ring: *SpscRing, src: *const u8): bool
contract spsc_push
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// hydro: function spsc_pop(ring: *SpscRing, dst: *u8): bool
contract spsc_pop
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// hydro: function spsc_len(ring: *const SpscRing): u32
contract spsc_len
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 32
    stack_net 0
end

// hydro: function spsc_cap(ring: *const SpscRing): u32
contract spsc_cap
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

// hydro: function spsc_is_empty(ring: *const SpscRing): bool
contract spsc_is_empty
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 48
    stack_net 0
end

// hydro: function spsc_is_full(ring: *const SpscRing): bool
contract spsc_is_full
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 48
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding core)
// ============================================================================

region text

align 4

// spsc_init(arg0=ring, arg1=buf, arg2=cap_pow2, arg3=elem_size) -> ret0=bool
spsc_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let lo @ abi.ret0, hi @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ring_s @ abi.s0, buf_s @ abi.s1, cap_s @ abi.s2, esz_s @ abi.s3

        if a0 == 0 then
            lo = 0
            ret
        end
        t0 = a0
        t0 &= 63
        if t0 ~= 0 then
            lo = 0
            ret
        end
        if a1 == 0 then
            lo = 0
            ret
        end
        if a2 <u 2 then
            lo = 0
            ret
        end
        movi @t0, 0x80000000
        if a2 >u t0 then
            lo = 0
            ret
        end
        t0 = a2
        t0 -= 1
        t0 &= a2
        if t0 ~= 0 then
            lo = 0
            ret
        end
        if a3 == 0 then
            lo = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ring_s = a0
            buf_s = a1
            cap_s = a2
            esz_s = a3

            // Checked 64x64 -> 128-bit multiply: total = cap_pow2 * elem_size
            t0 = cap_s
            t1 = esz_s
            if_arch aarch64
                mul @lo, @t0, @t1
                umulh @hi, @t0, @t1
            elseif_arch x86_64
                mov @lo, @t0
                mul @t1
            end
            if hi ~= 0 then
                lo = 0
            else
                // Address wrap check: buf + total >=u buf
                t0 = buf_s
                t0 += lo
                if t0 <u buf_s then
                    lo = 0
                else
                    mem64[ring_s + SpscRing.buf] = buf_s
                    mem64[ring_s + SpscRing.elem_size] = esz_s
                    t0:32 = cap_s:32
                    t0:32 -= 1
                    mem32[ring_s + SpscRing.mask] = t0:32
                    mem32[ring_s + SpscRing.cap] = cap_s:32

                    // Publish head = 0 and tail = 0 with release semantics
                    a0 = ring_s
                    a1 = 0
                    invoke atom.atomic_store_rel_u32

                    a0 = ring_s
                    a0 += SpscRing.tail
                    a1 = 0
                    invoke atom.atomic_store_rel_u32

                    lo = 1
                end
            end
        end
        ret
    end

// spsc_push(arg0=ring, arg1=src) -> ret0=bool
spsc_push:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ring_s @ abi.s0, src_s @ abi.s1, tail_s @ abi.s2

        if a0 == 0 then
            res = 0
            ret
        end
        if a1 == 0 then
            res = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            ring_s = a0
            src_s = a1

            // tail = atomic_load_acq_u32(ring + SpscRing.tail)
            a0 = ring_s
            a0 += SpscRing.tail
            invoke atom.atomic_load_acq_u32
            tail_s:32 = res:32

            // head = atomic_load_acq_u32(ring + SpscRing.head)
            a0 = ring_s
            invoke atom.atomic_load_acq_u32

            // 32-bit modulo distance: used = tail - head
            t0:32 = tail_s:32
            t0:32 -= res:32
            t1:32 = mem32[ring_s + SpscRing.cap]
            if t0:32 == t1:32 then
                res = 0
            else
                // slot_idx = tail & mask (zero-extended to 64-bit)
                t0:32 = mem32[ring_s + SpscRing.mask]
                t0:32 &= tail_s:32
                t1 = mem64[ring_s + SpscRing.elem_size]
                t0 *= t1
                a0 = mem64[ring_s + SpscRing.buf]
                a0 += t0

                // Bytewise copy elem_size bytes from src to dst
                a1 = 0
                while a1 <u t1 do
                    t0 = mem8[src_s + a1]
                    mem8[a0 + a1] = t0
                    a1 += 1
                end

                // Publish next_tail = tail + 1 with release semantics
                a0 = ring_s
                a0 += SpscRing.tail
                a1:32 = tail_s:32
                a1:32 += 1
                invoke atom.atomic_store_rel_u32

                res = 1
            end
        end
        ret
    end

// spsc_pop(arg0=ring, arg1=dst) -> ret0=bool
spsc_pop:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ring_s @ abi.s0, dst_s @ abi.s1, head_s @ abi.s2

        if a0 == 0 then
            res = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            ring_s = a0
            dst_s = a1

            // head = atomic_load_acq_u32(ring + SpscRing.head)
            a0 = ring_s
            invoke atom.atomic_load_acq_u32
            head_s:32 = res:32

            // tail = atomic_load_acq_u32(ring + SpscRing.tail)
            a0 = ring_s
            a0 += SpscRing.tail
            invoke atom.atomic_load_acq_u32

            if head_s:32 == res:32 then
                res = 0
            else
                if dst_s ~= 0 then
                    // slot_idx = head & mask (zero-extended to 64-bit)
                    t0:32 = mem32[ring_s + SpscRing.mask]
                    t0:32 &= head_s:32
                    t1 = mem64[ring_s + SpscRing.elem_size]
                    t0 *= t1
                    a0 = mem64[ring_s + SpscRing.buf]
                    a0 += t0

                    // Bytewise copy elem_size bytes from src to dst
                    a1 = 0
                    while a1 <u t1 do
                        t0 = mem8[a0 + a1]
                        mem8[dst_s + a1] = t0
                        a1 += 1
                    end
                end

                // Publish next_head = head + 1 with release semantics
                a0 = ring_s
                a1:32 = head_s:32
                a1:32 += 1
                invoke atom.atomic_store_rel_u32

                res = 1
            end
        end
        ret
    end

// spsc_len(arg0=ring) -> ret0=u32
spsc_len:
    do
        let a0 @ abi.arg0
        let res @ abi.ret0
        let ring_s @ abi.s0, head_s @ abi.s1

        if a0 == 0 then
            res = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, align 16
            ring_s = a0

            // Load head first, then tail (acquire)
            a0 = ring_s
            invoke atom.atomic_load_acq_u32
            head_s:32 = res:32

            a0 = ring_s
            a0 += SpscRing.tail
            invoke atom.atomic_load_acq_u32

            res:32 -= head_s:32
        end
        ret
    end

// spsc_cap(arg0=ring) -> ret0=u32
spsc_cap:
    do
        let a0 @ abi.arg0
        let res @ abi.ret0

        if a0 == 0 then
            res = 0
            ret
        end
        res:32 = mem32[a0 + SpscRing.cap]
        ret
    end

// spsc_is_empty(arg0=ring) -> ret0=bool
spsc_is_empty:
    do
        let a0 @ abi.arg0
        let res @ abi.ret0

        if a0 == 0 then
            res = 1
            ret
        end

        frame save abi.lr, align 16
            invoke spsc_len
            if res:32 == 0 then
                res = 1
            else
                res = 0
            end
        end
        ret
    end

// spsc_is_full(arg0=ring) -> ret0=bool
spsc_is_full:
    do
        let a0 @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0
        let ring_s @ abi.s0

        if a0 == 0 then
            res = 0
            ret
        end

        frame save abi.lr, abi.s0, align 16
            ring_s = a0
            invoke spsc_len
            t0:32 = mem32[ring_s + SpscRing.cap]
            if res:32 == t0:32 then
                res = 1
            else
                res = 0
            end
        end
        ret
    end

end
