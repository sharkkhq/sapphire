// std/algo.asm — Layer 1: Freestanding bare-metal algorithms & data structures
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Supports both AArch64 (AAPCS64, preserves x18) and x86-64 (SysV AMD64).
// All routines are pure leaf (0 stack), zero-heap, and contract-verified.
// Regions: text

// ============================================================================
// Layer 0: Shared Caller-Owned Struct Layouts (dual-arch, 0 bytes emitted)
// ============================================================================

// Power-of-2 lock-free SPSC circular queue header (caller-owned backing array)
struct RingBuf
    buf:   u64   // +0  caller-owned backing array pointer
    mask:  u32   // +8  cap_elems - 1 (power-of-2 mask)
    head:  u32   // +12 consumer read index (monotonic u32)
    tail:  u32   // +16 producer write index (monotonic u32)
    _pad0: u32   // +20
    _pad1: u64   // +24
end
assert RingBuf.SIZE == 32

// O(1) 64-slot hardware bit-scan allocator (caller-owned)
struct SlotBitmap
    used: u64    // +0  bit i = 1 if slot i is allocated
    cap:  u32    // +8  slot count (1..64)
    _pad: u32    // +12
end
assert SlotBitmap.SIZE == 16

if_arch x86
    bits 64
end

// ============================================================================
// Contracts (AArch64 & x86-64)
// ============================================================================
if_arch aarch64
    contract ring_init
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x3, x4, flags
        stack_max 0
        stack_net 0
    end
    contract ring_count
        inputs    x0
        outputs   x0
        clobbers  x1, x2, x3
        stack_max 0
        stack_net 0
    end
    contract ring_push_u32
        inputs    x0, x1
        outputs   x0
        clobbers  x2..x7, flags
        stack_max 0
        stack_net 0
    end
    contract ring_pop_u32
        inputs    x0, x1
        outputs   x0
        clobbers  x2..x7, flags
        stack_max 0
        stack_net 0
    end
    contract ring_push_u64
        inputs    x0, x1
        outputs   x0
        clobbers  x2..x7, flags
        stack_max 0
        stack_net 0
    end
    contract ring_pop_u64
        inputs    x0, x1
        outputs   x0
        clobbers  x2..x7, flags
        stack_max 0
        stack_net 0
    end

    contract slotmap_init
        inputs    x0, x1
        outputs   x0
        clobbers  x2, flags
        stack_max 0
        stack_net 0
    end
    contract slotmap_alloc
        inputs    x0
        outputs   x0
        clobbers  x1..x4, flags
        stack_max 0
        stack_net 0
    end
    contract slotmap_free
        inputs    x0, x1
        outputs   x0
        clobbers  x2..x4, flags
        stack_max 0
        stack_net 0
    end
    contract slotmap_is_used
        inputs    x0, x1
        outputs   x0
        clobbers  x2, flags
        stack_max 0
        stack_net 0
    end

    contract heapsort_u32
        inputs    x0, x1
        outputs   none
        clobbers  x1..x8, flags
        stack_max 0
        stack_net 0
    end
    contract heapsort_u64
        inputs    x0, x1
        outputs   none
        clobbers  x1..x8, flags
        stack_max 0
        stack_net 0
    end
    contract bsearch_u32
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1, x3..x5, flags
        stack_max 0
        stack_net 0
    end
    contract bsearch_u64
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1, x3..x5, flags
        stack_max 0
        stack_net 0
    end

    contract fnv1a_64
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x4
        stack_max 0
        stack_net 0
    end
    contract xorshift32
        inputs    x0
        outputs   x0
        clobbers  x1
        stack_max 0
        stack_net 0
    end
    contract splitmix64
        inputs    x0
        outputs   x0
        clobbers  x1, x2
        stack_max 0
        stack_net 0
    end

elseif_arch x86_64
    contract ring_init
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract ring_count
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract ring_push_u32
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract ring_pop_u32
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract ring_push_u64
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract ring_pop_u64
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end

    contract slotmap_init
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract slotmap_alloc
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract slotmap_free
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract slotmap_is_used
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end

    contract heapsort_u32
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract heapsort_u64
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract bsearch_u32
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rsi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract bsearch_u64
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rsi, r8, flags
        stack_max 0
        stack_net 0
    end

    contract fnv1a_64
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract xorshift32
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract splitmix64
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16
if_arch aarch64
    align 4

    // ------------------------------------------------------------------------
    // 1. RingBuf (32-byte power-of-2 lock-free SPSC circular queue)
    // ------------------------------------------------------------------------

    // ring_init — initialize caller-owned RingBuf over buf_ptr with cap_pow2 elements
    //   Convention : Single value (x0)
    //   Inputs     : x0=rb, x1=buf_ptr, x2=cap_pow2
    //   Outputs    : x0=1 on success, 0 on failure
    //   Clobbers   : x0, x3, x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes RingBuf at [x0, x0+32) on success; untouched on failure
    //   Preconds   : cap_pow2 >= 2, cap_pow2 <= 0x80000000, power of two; non-null rb & buf_ptr
    //   Calls      : none (leaf)
    ring_init:
        cbz x0, .fail
        cbz x1, .fail
        cmp x2, 2
        b.lo .fail
        movz x4, 0x8000, lsl 16     // 0x80000000 (max u32 pow2 cap)
        cmp x2, x4
        b.hi .fail
        sub x3, x2, 1
        tst x2, x3
        b.ne .fail
        str x1, [x0, RingBuf.buf]
        str w3, [x0, RingBuf.mask]
        str wzr, [x0, RingBuf.head]
        str wzr, [x0, RingBuf.tail]
        str wzr, [x0, RingBuf._pad0]
        str xzr, [x0, RingBuf._pad1]
        mov x0, 1
        ret
    .fail:
        mov x0, 0
        ret

    // ring_count — return current element count in ring buffer (u32: tail - head)
    //   Convention : Single value (x0)
    //   Inputs     : x0=rb
    //   Outputs    : x0=count (0..cap)
    //   Clobbers   : x0..x3
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf.tail, RingBuf.head (acquire)
    //   Preconds   : rb initialized
    //   Calls      : none (leaf)
    ring_count:
        add x3, x0, RingBuf.tail
        ldar w1, [x3]
        add x3, x0, RingBuf.head
        ldar w2, [x3]
        sub w0, w1, w2
        ret

    // ring_push_u32 — enqueue one u32 into SPSC ring buffer
    //   Convention : Single value (x0)
    //   Inputs     : x0=rb, x1=val (low 32 bits)
    //   Outputs    : x0=1 if pushed, 0 if full
    //   Clobbers   : x0, x2..x7, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf, writes backing u32 slot and RingBuf.tail (release)
    //   Preconds   : rb initialized over u32[cap]
    //   Calls      : none (leaf)
    ring_push_u32:
        add x7, x0, RingBuf.tail
        ldr w2, [x7]                // producer owns tail
        add x6, x0, RingBuf.head
        ldar w3, [x6]               // acquire consumer head
        ldr w4, [x0, RingBuf.mask]
        sub w5, w2, w3              // used = (u32)(tail - head)
        cmp w5, w4                  // full iff used > mask (used >= cap)
        b.hi .full
        and w5, w2, w4              // idx = tail & mask (zero-extended in x5)
        ldr x6, [x0, RingBuf.buf]
        str w1, [x6, x5, lsl 2]
        add w2, w2, 1
        stlr w2, [x7]               // publish tail with release ordering
        mov x0, 1
        ret
    .full:
        mov x0, 0
        ret

    // ring_pop_u32 — dequeue one u32 from SPSC ring buffer into *out_ptr
    //   Convention : Single value (x0)
    //   Inputs     : x0=rb, x1=out_ptr (nullable to discard)
    //   Outputs    : x0=1 if popped, 0 if empty
    //   Clobbers   : x0, x2..x7, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf & backing u32 slot, writes *out_ptr & RingBuf.head (release)
    //   Preconds   : rb initialized over u32[cap]
    //   Calls      : none (leaf)
    ring_pop_u32:
        add x7, x0, RingBuf.head
        ldr w2, [x7]                // consumer owns head
        add x6, x0, RingBuf.tail
        ldar w3, [x6]               // acquire producer tail
        cmp w2, w3
        b.eq .empty
        ldr w4, [x0, RingBuf.mask]
        and w5, w2, w4              // idx = head & mask (zero-extended in x5)
        ldr x6, [x0, RingBuf.buf]
        ldr w4, [x6, x5, lsl 2]
        cbz x1, .skip_store
        str w4, [x1]
    .skip_store:
        add w2, w2, 1
        stlr w2, [x7]               // publish head with release ordering
        mov x0, 1
        ret
    .empty:
        mov x0, 0
        ret

    // ring_push_u64 — enqueue one u64 into SPSC ring buffer
    //   Convention : Single value (x0)
    //   Inputs     : x0=rb, x1=val
    //   Outputs    : x0=1 if pushed, 0 if full
    //   Clobbers   : x0, x2..x7, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf, writes backing u64 slot and RingBuf.tail (release)
    //   Preconds   : rb initialized over u64[cap]
    //   Calls      : none (leaf)
    ring_push_u64:
        add x7, x0, RingBuf.tail
        ldr w2, [x7]
        add x6, x0, RingBuf.head
        ldar w3, [x6]
        ldr w4, [x0, RingBuf.mask]
        sub w5, w2, w3
        cmp w5, w4
        b.hi .full
        and w5, w2, w4
        ldr x6, [x0, RingBuf.buf]
        str x1, [x6, x5, lsl 3]
        add w2, w2, 1
        stlr w2, [x7]
        mov x0, 1
        ret
    .full:
        mov x0, 0
        ret

    // ring_pop_u64 — dequeue one u64 from SPSC ring buffer into *out_ptr
    //   Convention : Single value (x0)
    //   Inputs     : x0=rb, x1=out_ptr (nullable to discard)
    //   Outputs    : x0=1 if popped, 0 if empty
    //   Clobbers   : x0, x2..x7, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf & backing u64 slot, writes *out_ptr & RingBuf.head (release)
    //   Preconds   : rb initialized over u64[cap]
    //   Calls      : none (leaf)
    ring_pop_u64:
        add x7, x0, RingBuf.head
        ldr w2, [x7]
        add x6, x0, RingBuf.tail
        ldar w3, [x6]
        cmp w2, w3
        b.eq .empty
        ldr w4, [x0, RingBuf.mask]
        and w5, w2, w4
        ldr x6, [x0, RingBuf.buf]
        ldr x4, [x6, x5, lsl 3]
        cbz x1, .skip_store
        str x4, [x1]
    .skip_store:
        add w2, w2, 1
        stlr w2, [x7]
        mov x0, 1
        ret
    .empty:
        mov x0, 0
        ret

    // ------------------------------------------------------------------------
    // 2. SlotBitmap (16-byte O(1) 64-slot hardware bit-scan allocator)
    // ------------------------------------------------------------------------

    // slotmap_init — initialize SlotBitmap for cap slots (1..64)
    //   Convention : Single value (x0)
    //   Inputs     : x0=sm, x1=cap
    //   Outputs    : x0=1 on success, 0 on failure
    //   Clobbers   : x0, x2, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes SlotBitmap at [x0, x0+16) on success
    //   Preconds   : sm non-null; 1 <= cap <= 64
    //   Calls      : none (leaf)
    slotmap_init:
        cbz x0, .fail
        sub x2, x1, 1
        cmp x2, 64
        b.hs .fail
        str xzr, [x0, SlotBitmap.used]
        str w1, [x0, SlotBitmap.cap]
        str wzr, [x0, SlotBitmap._pad]
        mov x0, 1
        ret
    .fail:
        mov x0, 0
        ret

    // slotmap_alloc — O(1) allocate lowest free slot via hardware rbit+clz on ~used
    //   Convention : Single value (x0)
    //   Inputs     : x0=sm
    //   Outputs    : x0=slot_idx (0..cap-1) or -1 if full
    //   Clobbers   : x0..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes SlotBitmap.used
    //   Preconds   : sm initialized
    //   Calls      : none (leaf)
    slotmap_alloc:
        ldr x1, [x0, SlotBitmap.used]
        ldr w2, [x0, SlotBitmap.cap]
        mvn x3, x1                  // free mask = ~used
        rbit x3, x3
        clz x3, x3                  // lowest free bit index (0..64)
        cmp x3, x2
        b.hs .full
        mov x4, 1
        lsl x4, x4, x3
        orr x1, x1, x4
        str x1, [x0, SlotBitmap.used]
        mov x0, x3
        ret
    .full:
        mov x0, -1
        ret

    // slotmap_free — free slot_idx if in range and currently allocated
    //   Convention : Single value (x0)
    //   Inputs     : x0=sm, x1=slot_idx
    //   Outputs    : x0=1 if freed, 0 if out-of-range or already free
    //   Clobbers   : x0, x2..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes SlotBitmap.used
    //   Preconds   : sm initialized
    //   Calls      : none (leaf)
    slotmap_free:
        ldr w2, [x0, SlotBitmap.cap]
        cmp x1, x2
        b.hs .fail
        ldr x3, [x0, SlotBitmap.used]
        mov x4, 1
        lsl x4, x4, x1
        tst x3, x4
        b.eq .fail
        bic x3, x3, x4
        str x3, [x0, SlotBitmap.used]
        mov x0, 1
        ret
    .fail:
        mov x0, 0
        ret

    // slotmap_is_used — check whether slot_idx is currently allocated
    //   Convention : Single value (x0)
    //   Inputs     : x0=sm, x1=slot_idx
    //   Outputs    : x0=1 if allocated, 0 if free or out-of-range
    //   Clobbers   : x0, x2, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads SlotBitmap
    //   Preconds   : sm initialized
    //   Calls      : none (leaf)
    slotmap_is_used:
        ldr w2, [x0, SlotBitmap.cap]
        cmp x1, x2
        b.hs .no
        ldr x2, [x0, SlotBitmap.used]
        lsr x0, x2, x1
        and x0, x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // ------------------------------------------------------------------------
    // 3. In-Place O(n log n) Worst-Case, 0-Stack Heapsort & Binary Search
    // ------------------------------------------------------------------------

    // heapsort_u32 — in-place ascending unsigned heapsort of u32[count]
    //   Convention : Single value (void)
    //   Inputs     : x0=ptr, x1=count
    //   Outputs    : none
    //   Clobbers   : x1..x8, flags
    //   Stack      : 0 bytes (leaf, non-recursive)
    //   Memory     : reads/writes u32[count] at ptr
    //   Preconds   : valid ptr when count >= 2
    //   Calls      : none (leaf)
    heapsort_u32:
        cmp x1, 2
        b.lo .done
        lsr x2, x1, 1               // start = count >> 1 (end is in x1)
    .outer:
        cbz x2, .extract
        sub x2, x2, 1               // build-heap phase: start--
        mov x3, x2                  // root = start
        ldr w4, [x0, x3, lsl 2]     // val = a[root]
        b .sift
    .extract:
        sub x1, x1, 1               // extract-max phase: end--
        ldr w4, [x0, x1, lsl 2]     // val = a[end] (to sift from root 0)
        ldr w5, [x0]                // max = a[0]
        str w5, [x0, x1, lsl 2]     // a[end] = max
        mov x3, 0                   // root = 0
    .sift:
        lsl x5, x3, 1
        add x5, x5, 1               // child = 2*root + 1
        cmp x5, x1
        b.hs .place
        ldr w6, [x0, x5, lsl 2]     // cval = a[child]
        add x7, x5, 1               // right = child + 1
        cmp x7, x1
        b.hs .cmp_val
        ldr w8, [x0, x7, lsl 2]     // rval = a[right]
        cmp w8, w6
        b.ls .cmp_val
        mov x5, x7
        mov w6, w8
    .cmp_val:
        cmp w4, w6
        b.hs .place
        str w6, [x0, x3, lsl 2]     // a[root] = cval
        mov x3, x5                  // root = child
        b .sift
    .place:
        str w4, [x0, x3, lsl 2]     // a[root] = val
        cmp x1, 1
        b.hi .outer
    .done:
        ret

    // heapsort_u64 — in-place ascending unsigned heapsort of u64[count]
    //   Convention : Single value (void)
    //   Inputs     : x0=ptr, x1=count
    //   Outputs    : none
    //   Clobbers   : x1..x8, flags
    //   Stack      : 0 bytes (leaf, non-recursive)
    //   Memory     : reads/writes u64[count] at ptr
    //   Preconds   : valid ptr when count >= 2
    //   Calls      : none (leaf)
    heapsort_u64:
        cmp x1, 2
        b.lo .done
        lsr x2, x1, 1               // start = count >> 1 (end is in x1)
    .outer:
        cbz x2, .extract
        sub x2, x2, 1
        mov x3, x2
        ldr x4, [x0, x3, lsl 3]
        b .sift
    .extract:
        sub x1, x1, 1
        ldr x4, [x0, x1, lsl 3]
        ldr x5, [x0]
        str x5, [x0, x1, lsl 3]
        mov x3, 0
    .sift:
        lsl x5, x3, 1
        add x5, x5, 1
        cmp x5, x1
        b.hs .place
        ldr x6, [x0, x5, lsl 3]
        add x7, x5, 1
        cmp x7, x1
        b.hs .cmp_val
        ldr x8, [x0, x7, lsl 3]
        cmp x8, x6
        b.ls .cmp_val
        mov x5, x7
        mov x6, x8
    .cmp_val:
        cmp x4, x6
        b.hs .place
        str x6, [x0, x3, lsl 3]
        mov x3, x5
        b .sift
    .place:
        str x4, [x0, x3, lsl 3]
        cmp x1, 1
        b.hi .outer
    .done:
        ret

    // bsearch_u32 — binary search for unsigned key in sorted ascending u32[count]
    //   Convention : Single value (x0)
    //   Inputs     : x0=ptr, x1=count, x2=key (low 32 bits)
    //   Outputs    : x0=index (0..count-1) or -1 if not found
    //   Clobbers   : x0, x1, x3..x5, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads u32[count] at ptr
    //   Preconds   : ptr sorted ascending when count > 0
    //   Calls      : none (leaf)
    bsearch_u32:
        mov x3, 0                   // lo = 0 (hi is x1)
    .lp:
        cmp x3, x1
        b.hs .not_found
        sub x4, x1, x3
        add x4, x3, x4, lsr 1       // mid = lo + ((hi - lo) >> 1)
        ldr w5, [x0, x4, lsl 2]
        cmp w5, w2
        b.eq .found
        b.lo .go_right
        mov x1, x4                  // hi = mid
        b .lp
    .go_right:
        add x3, x4, 1               // lo = mid + 1
        b .lp
    .found:
        mov x0, x4
        ret
    .not_found:
        mov x0, -1
        ret

    // bsearch_u64 — binary search for unsigned key in sorted ascending u64[count]
    //   Convention : Single value (x0)
    //   Inputs     : x0=ptr, x1=count, x2=key
    //   Outputs    : x0=index (0..count-1) or -1 if not found
    //   Clobbers   : x0, x1, x3..x5, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads u64[count] at ptr
    //   Preconds   : ptr sorted ascending when count > 0
    //   Calls      : none (leaf)
    bsearch_u64:
        mov x3, 0                   // lo = 0 (hi is x1)
    .lp:
        cmp x3, x1
        b.hs .not_found
        sub x4, x1, x3
        add x4, x3, x4, lsr 1
        ldr x5, [x0, x4, lsl 3]
        cmp x5, x2
        b.eq .found
        b.lo .go_right
        mov x1, x4
        b .lp
    .go_right:
        add x3, x4, 1
        b .lp
    .found:
        mov x0, x4
        ret
    .not_found:
        mov x0, -1
        ret

    // ------------------------------------------------------------------------
    // 4. Deterministic Bare-Metal Hashing & PRNG
    // ------------------------------------------------------------------------

    // fnv1a_64 — FNV-1a 64-bit hash over [ptr, ptr+len)
    //   Convention : Single value (x0)
    //   Inputs     : x0=ptr, x1=len
    //   Outputs    : x0=64-bit FNV-1a hash
    //   Clobbers   : x0..x4
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    fnv1a_64:
        movz x2, 0x2325             // FNV-1a 64-bit offset basis 0xcbf29ce484222325
        movk x2, 0x8422, lsl 16
        movk x2, 0x9ce4, lsl 32
        movk x2, 0xcbf2, lsl 48
        cbz x1, .done
        movz x3, 0x01b3             // FNV-1a 64-bit prime 0x100000001b3
        movk x3, 0x0100, lsl 32
    .lp:
        ldrb w4, [x0], 1
        eor x2, x2, x4
        mul x2, x2, x3
        sub x1, x1, 1
        cbnz x1, .lp
    .done:
        mov x0, x2
        ret

    // xorshift32 — Marsaglia 32-bit xorshift PRNG advancing *state_ptr
    //   Convention : Single value (x0)
    //   Inputs     : x0=state_ptr (u32*)
    //   Outputs    : x0=next u32 (zero-extended)
    //   Clobbers   : x0, x1
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes u32 at *state_ptr
    //   Preconds   : state_ptr valid; nonzero seed for full 2^32-1 period
    //   Calls      : none (leaf)
    xorshift32:
        ldr w1, [x0]
        eor w1, w1, w1, lsl 13
        eor w1, w1, w1, lsr 17
        eor w1, w1, w1, lsl 5
        str w1, [x0]
        mov w0, w1
        ret

    // splitmix64 — Steele/Vigna SplitMix64 PRNG advancing *state_ptr
    //   Convention : Single value (x0)
    //   Inputs     : x0=state_ptr (u64*)
    //   Outputs    : x0=next u64
    //   Clobbers   : x0..x2
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes u64 at *state_ptr
    //   Preconds   : state_ptr valid
    //   Calls      : none (leaf)
    splitmix64:
        ldr x1, [x0]
        movz x2, 0x7c15             // 0x9e3779b97f4a7c15
        movk x2, 0x7f4a, lsl 16
        movk x2, 0x79b9, lsl 32
        movk x2, 0x9e37, lsl 48
        add x1, x1, x2
        str x1, [x0]
        eor x1, x1, x1, lsr 30
        movz x2, 0xe5b9             // 0xbf58476d1ce4e5b9
        movk x2, 0x1ce4, lsl 16
        movk x2, 0x476d, lsl 32
        movk x2, 0xbf58, lsl 48
        mul x1, x1, x2
        eor x1, x1, x1, lsr 27
        movz x2, 0x11eb             // 0x94d049bb133111eb
        movk x2, 0x1331, lsl 16
        movk x2, 0x49bb, lsl 32
        movk x2, 0x94d0, lsl 48
        mul x1, x1, x2
        eor x0, x1, x1, lsr 31
        ret

elseif_arch x86_64

    // ------------------------------------------------------------------------
    // 1. RingBuf (32-byte power-of-2 lock-free SPSC circular queue)
    // ------------------------------------------------------------------------

    // ring_init — initialize caller-owned RingBuf over buf_ptr with cap_pow2 elements
    //   Convention : Single value (rax)
    //   Inputs     : rdi=rb, rsi=buf_ptr, rdx=cap_pow2
    //   Outputs    : rax=1 on success, 0 on failure
    //   Clobbers   : rax, rcx, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes RingBuf at [rdi, rdi+32) on success; untouched on failure
    //   Preconds   : cap_pow2 >= 2, cap_pow2 <= 0x80000000, power of two; non-null rb & buf_ptr
    //   Calls      : none (leaf)
    align 16
    ring_init:
        test rdi, rdi
        jz .fail
        test rsi, rsi
        jz .fail
        cmp rdx, 2
        jb .fail
        mov r8d, 0x80000000
        cmp rdx, r8
        ja .fail
        lea rcx, [rdx - 1]
        test rdx, rcx
        jnz .fail
        mov qword [rdi + RingBuf.buf], rsi
        mov dword [rdi + RingBuf.mask], ecx
        xor eax, eax
        mov dword [rdi + RingBuf.head], eax
        mov dword [rdi + RingBuf.tail], eax
        mov dword [rdi + RingBuf._pad0], eax
        mov qword [rdi + RingBuf._pad1], rax
        mov eax, 1
        ret
    .fail:
        xor eax, eax
        ret

    // ring_count — return current element count in ring buffer (u32: tail - head)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=rb
    //   Outputs    : rax=count (0..cap)
    //   Clobbers   : rax, rcx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf.tail, RingBuf.head (TSO acquire)
    //   Preconds   : rb initialized
    //   Calls      : none (leaf)
    align 16
    ring_count:
        mov eax, dword [rdi + RingBuf.tail]
        mov ecx, dword [rdi + RingBuf.head]
        sub eax, ecx
        ret

    // ring_push_u32 — enqueue one u32 into SPSC ring buffer
    //   Convention : Single value (rax)
    //   Inputs     : rdi=rb, rsi=val (low 32 bits)
    //   Outputs    : rax=1 if pushed, 0 if full
    //   Clobbers   : rax, rcx, rdx, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf, writes backing u32 slot and RingBuf.tail (TSO release)
    //   Preconds   : rb initialized over u32[cap]
    //   Calls      : none (leaf)
    align 16
    ring_push_u32:
        mov ecx, dword [rdi + RingBuf.tail]
        mov edx, dword [rdi + RingBuf.head]
        mov r8d, dword [rdi + RingBuf.mask]
        mov eax, ecx
        sub eax, edx                // used = (u32)(tail - head)
        cmp eax, r8d                // full iff used > mask (used >= cap)
        ja .full
        mov eax, ecx
        and eax, r8d                // idx = tail & mask (zero-extended to rax)
        mov r9, qword [rdi + RingBuf.buf]
        mov dword [r9 + rax * 4], esi
        add ecx, 1
        mov dword [rdi + RingBuf.tail], ecx
        mov eax, 1
        ret
    .full:
        xor eax, eax
        ret

    // ring_pop_u32 — dequeue one u32 from SPSC ring buffer into *out_ptr
    //   Convention : Single value (rax)
    //   Inputs     : rdi=rb, rsi=out_ptr (nullable to discard)
    //   Outputs    : rax=1 if popped, 0 if empty
    //   Clobbers   : rax, rcx, rdx, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf & backing u32 slot, writes *out_ptr & RingBuf.head (TSO release)
    //   Preconds   : rb initialized over u32[cap]
    //   Calls      : none (leaf)
    align 16
    ring_pop_u32:
        mov ecx, dword [rdi + RingBuf.head]
        mov edx, dword [rdi + RingBuf.tail]
        cmp ecx, edx
        je .empty
        mov r8d, dword [rdi + RingBuf.mask]
        mov eax, ecx
        and eax, r8d
        mov r9, qword [rdi + RingBuf.buf]
        mov edx, dword [r9 + rax * 4]
        test rsi, rsi
        jz .skip_store
        mov dword [rsi], edx
    .skip_store:
        add ecx, 1
        mov dword [rdi + RingBuf.head], ecx
        mov eax, 1
        ret
    .empty:
        xor eax, eax
        ret

    // ring_push_u64 — enqueue one u64 into SPSC ring buffer
    //   Convention : Single value (rax)
    //   Inputs     : rdi=rb, rsi=val
    //   Outputs    : rax=1 if pushed, 0 if full
    //   Clobbers   : rax, rcx, rdx, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf, writes backing u64 slot and RingBuf.tail (TSO release)
    //   Preconds   : rb initialized over u64[cap]
    //   Calls      : none (leaf)
    align 16
    ring_push_u64:
        mov ecx, dword [rdi + RingBuf.tail]
        mov edx, dword [rdi + RingBuf.head]
        mov r8d, dword [rdi + RingBuf.mask]
        mov eax, ecx
        sub eax, edx
        cmp eax, r8d
        ja .full
        mov eax, ecx
        and eax, r8d
        mov r9, qword [rdi + RingBuf.buf]
        mov qword [r9 + rax * 8], rsi
        add ecx, 1
        mov dword [rdi + RingBuf.tail], ecx
        mov eax, 1
        ret
    .full:
        xor eax, eax
        ret

    // ring_pop_u64 — dequeue one u64 from SPSC ring buffer into *out_ptr
    //   Convention : Single value (rax)
    //   Inputs     : rdi=rb, rsi=out_ptr (nullable to discard)
    //   Outputs    : rax=1 if popped, 0 if empty
    //   Clobbers   : rax, rcx, rdx, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads RingBuf & backing u64 slot, writes *out_ptr & RingBuf.head (TSO release)
    //   Preconds   : rb initialized over u64[cap]
    //   Calls      : none (leaf)
    align 16
    ring_pop_u64:
        mov ecx, dword [rdi + RingBuf.head]
        mov edx, dword [rdi + RingBuf.tail]
        cmp ecx, edx
        je .empty
        mov r8d, dword [rdi + RingBuf.mask]
        mov eax, ecx
        and eax, r8d
        mov r9, qword [rdi + RingBuf.buf]
        mov rdx, qword [r9 + rax * 8]
        test rsi, rsi
        jz .skip_store
        mov qword [rsi], rdx
    .skip_store:
        add ecx, 1
        mov dword [rdi + RingBuf.head], ecx
        mov eax, 1
        ret
    .empty:
        xor eax, eax
        ret

    // ------------------------------------------------------------------------
    // 2. SlotBitmap (16-byte O(1) 64-slot hardware bit-scan allocator)
    // ------------------------------------------------------------------------

    // slotmap_init — initialize SlotBitmap for cap slots (1..64)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=sm, rsi=cap
    //   Outputs    : rax=1 on success, 0 on failure
    //   Clobbers   : rax, rcx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes SlotBitmap at [rdi, rdi+16) on success
    //   Preconds   : sm non-null; 1 <= cap <= 64
    //   Calls      : none (leaf)
    align 16
    slotmap_init:
        test rdi, rdi
        jz .fail
        lea rcx, [rsi - 1]
        cmp rcx, 64
        jae .fail
        xor eax, eax
        mov qword [rdi + SlotBitmap.used], rax
        mov dword [rdi + SlotBitmap.cap], esi
        mov dword [rdi + SlotBitmap._pad], eax
        mov eax, 1
        ret
    .fail:
        xor eax, eax
        ret

    // slotmap_alloc — O(1) allocate lowest free slot via hardware bsf on ~used
    //   Convention : Single value (rax)
    //   Inputs     : rdi=sm
    //   Outputs    : rax=slot_idx (0..cap-1) or -1 if full
    //   Clobbers   : rax, rcx, rdx, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes SlotBitmap.used
    //   Preconds   : sm initialized
    //   Calls      : none (leaf)
    align 16
    slotmap_alloc:
        mov rdx, qword [rdi + SlotBitmap.used]
        mov r8d, dword [rdi + SlotBitmap.cap]
        mov r9, rdx
        not r9                      // free mask = ~used
        bsf rcx, r9                 // lowest free bit index (ZF=1 if all used)
        jz .full
        cmp rcx, r8
        jae .full
        mov eax, 1
        shl rax, cl
        or rdx, rax
        mov qword [rdi + SlotBitmap.used], rdx
        mov rax, rcx
        ret
    .full:
        mov rax, -1
        ret

    // slotmap_free — free slot_idx if in range and currently allocated
    //   Convention : Single value (rax)
    //   Inputs     : rdi=sm, rsi=slot_idx
    //   Outputs    : rax=1 if freed, 0 if out-of-range or already free
    //   Clobbers   : rax, rcx, rdx, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes SlotBitmap.used
    //   Preconds   : sm initialized
    //   Calls      : none (leaf)
    align 16
    slotmap_free:
        mov eax, dword [rdi + SlotBitmap.cap]
        cmp rsi, rax
        jae .fail
        mov rdx, qword [rdi + SlotBitmap.used]
        mov ecx, esi
        mov r8d, 1
        shl r8, cl
        test rdx, r8
        jz .fail
        xor rdx, r8
        mov qword [rdi + SlotBitmap.used], rdx
        mov eax, 1
        ret
    .fail:
        xor eax, eax
        ret

    // slotmap_is_used — check whether slot_idx is currently allocated
    //   Convention : Single value (rax)
    //   Inputs     : rdi=sm, rsi=slot_idx
    //   Outputs    : rax=1 if allocated, 0 if free or out-of-range
    //   Clobbers   : rax, rcx, rdx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads SlotBitmap
    //   Preconds   : sm initialized
    //   Calls      : none (leaf)
    align 16
    slotmap_is_used:
        mov edx, dword [rdi + SlotBitmap.cap]
        cmp rsi, rdx
        jae .no
        mov rax, qword [rdi + SlotBitmap.used]
        mov ecx, esi
        shr rax, cl
        and eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // ------------------------------------------------------------------------
    // 3. In-Place O(n log n) Worst-Case, 0-Stack Heapsort & Binary Search
    // ------------------------------------------------------------------------

    // heapsort_u32 — in-place ascending unsigned heapsort of u32[count]
    //   Convention : Single value (void)
    //   Inputs     : rdi=ptr, rsi=count
    //   Outputs    : none
    //   Clobbers   : rax, rcx, rdx, rsi, r8..r11, flags
    //   Stack      : 0 bytes (leaf, non-recursive)
    //   Memory     : reads/writes u32[count] at ptr
    //   Preconds   : valid ptr when count >= 2
    //   Calls      : none (leaf)
    align 16
    heapsort_u32:
        cmp rsi, 2
        jb .done
        mov rdx, rsi
        shr rdx, 1                  // start = count >> 1 (end is in rsi)
    .outer:
        test rdx, rdx
        jz .extract
        sub rdx, 1                  // build-heap phase: start--
        mov rcx, rdx                // root = start
        mov eax, dword [rdi + rcx * 4]
        jmp .sift
    .extract:
        sub rsi, 1                  // extract-max phase: end--
        mov eax, dword [rdi + rsi * 4]
        mov r8d, dword [rdi]
        mov dword [rdi + rsi * 4], r8d
        xor ecx, ecx                // root = 0
    .sift:
        lea r8, [rcx * 2 + 1]       // child = 2*root + 1
        cmp r8, rsi
        jae .place
        mov r9d, dword [rdi + r8 * 4]
        lea r10, [r8 + 1]           // right = child + 1
        cmp r10, rsi
        jae .cmp_val
        mov r11d, dword [rdi + r10 * 4]
        cmp r11d, r9d
        jbe .cmp_val
        mov r8, r10
        mov r9d, r11d
    .cmp_val:
        cmp eax, r9d
        jae .place
        mov dword [rdi + rcx * 4], r9d
        mov rcx, r8
        jmp .sift
    .place:
        mov dword [rdi + rcx * 4], eax
        cmp rsi, 1
        ja .outer
    .done:
        ret

    // heapsort_u64 — in-place ascending unsigned heapsort of u64[count]
    //   Convention : Single value (void)
    //   Inputs     : rdi=ptr, rsi=count
    //   Outputs    : none
    //   Clobbers   : rax, rcx, rdx, rsi, r8..r11, flags
    //   Stack      : 0 bytes (leaf, non-recursive)
    //   Memory     : reads/writes u64[count] at ptr
    //   Preconds   : valid ptr when count >= 2
    //   Calls      : none (leaf)
    align 16
    heapsort_u64:
        cmp rsi, 2
        jb .done
        mov rdx, rsi
        shr rdx, 1                  // start = count >> 1 (end is in rsi)
    .outer:
        test rdx, rdx
        jz .extract
        sub rdx, 1
        mov rcx, rdx
        mov rax, qword [rdi + rcx * 8]
        jmp .sift
    .extract:
        sub rsi, 1
        mov rax, qword [rdi + rsi * 8]
        mov r8, qword [rdi]
        mov qword [rdi + rsi * 8], r8
        xor ecx, ecx
    .sift:
        lea r8, [rcx * 2 + 1]
        cmp r8, rsi
        jae .place
        mov r9, qword [rdi + r8 * 8]
        lea r10, [r8 + 1]
        cmp r10, rsi
        jae .cmp_val
        mov r11, qword [rdi + r10 * 8]
        cmp r11, r9
        jbe .cmp_val
        mov r8, r10
        mov r9, r11
    .cmp_val:
        cmp rax, r9
        jae .place
        mov qword [rdi + rcx * 8], r9
        mov rcx, r8
        jmp .sift
    .place:
        mov qword [rdi + rcx * 8], rax
        cmp rsi, 1
        ja .outer
    .done:
        ret

    // bsearch_u32 — binary search for unsigned key in sorted ascending u32[count]
    //   Convention : Single value (rax)
    //   Inputs     : rdi=ptr, rsi=count, rdx=key (low 32 bits)
    //   Outputs    : rax=index (0..count-1) or -1 if not found
    //   Clobbers   : rax, rcx, rsi, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads u32[count] at ptr
    //   Preconds   : ptr sorted ascending when count > 0
    //   Calls      : none (leaf)
    align 16
    bsearch_u32:
        xor ecx, ecx                // lo = 0 (hi is rsi)
    .lp:
        cmp rcx, rsi
        jae .not_found
        mov rax, rsi
        sub rax, rcx
        shr rax, 1
        add rax, rcx                // mid = lo + ((hi - lo) >> 1)
        mov r8d, dword [rdi + rax * 4]
        cmp r8d, edx
        je .found
        jb .go_right
        mov rsi, rax                // hi = mid
        jmp .lp
    .go_right:
        lea rcx, [rax + 1]          // lo = mid + 1
        jmp .lp
    .found:
        ret
    .not_found:
        mov rax, -1
        ret

    // bsearch_u64 — binary search for unsigned key in sorted ascending u64[count]
    //   Convention : Single value (rax)
    //   Inputs     : rdi=ptr, rsi=count, rdx=key
    //   Outputs    : rax=index (0..count-1) or -1 if not found
    //   Clobbers   : rax, rcx, rsi, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads u64[count] at ptr
    //   Preconds   : ptr sorted ascending when count > 0
    //   Calls      : none (leaf)
    align 16
    bsearch_u64:
        xor ecx, ecx
    .lp:
        cmp rcx, rsi
        jae .not_found
        mov rax, rsi
        sub rax, rcx
        shr rax, 1
        add rax, rcx
        mov r8, qword [rdi + rax * 8]
        cmp r8, rdx
        je .found
        jb .go_right
        mov rsi, rax
        jmp .lp
    .go_right:
        lea rcx, [rax + 1]
        jmp .lp
    .found:
        ret
    .not_found:
        mov rax, -1
        ret

    // ------------------------------------------------------------------------
    // 4. Deterministic Bare-Metal Hashing & PRNG
    // ------------------------------------------------------------------------

    // fnv1a_64 — FNV-1a 64-bit hash over [ptr, ptr+len)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=ptr, rsi=len
    //   Outputs    : rax=64-bit FNV-1a hash
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    align 16
    fnv1a_64:
        mov rax, 0xcbf29ce484222325
        test rsi, rsi
        jz .done
        mov rcx, 0x100000001b3
    .lp:
        movzx edx, byte [rdi]
        xor rax, rdx
        mul rcx
        add rdi, 1
        sub rsi, 1
        jnz .lp
    .done:
        ret

    // xorshift32 — Marsaglia 32-bit xorshift PRNG advancing *state_ptr
    //   Convention : Single value (rax)
    //   Inputs     : rdi=state_ptr (u32*)
    //   Outputs    : rax=next u32 (zero-extended)
    //   Clobbers   : rax, rcx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes u32 at *state_ptr
    //   Preconds   : state_ptr valid; nonzero seed for full 2^32-1 period
    //   Calls      : none (leaf)
    align 16
    xorshift32:
        mov eax, dword [rdi]
        mov ecx, eax
        shl ecx, 13
        xor eax, ecx
        mov ecx, eax
        shr ecx, 17
        xor eax, ecx
        mov ecx, eax
        shl ecx, 5
        xor eax, ecx
        mov dword [rdi], eax
        ret

    // splitmix64 — Steele/Vigna SplitMix64 PRNG advancing *state_ptr
    //   Convention : Single value (rax)
    //   Inputs     : rdi=state_ptr (u64*)
    //   Outputs    : rax=next u64
    //   Clobbers   : rax, rcx, rdx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes u64 at *state_ptr
    //   Preconds   : state_ptr valid
    //   Calls      : none (leaf)
    align 16
    splitmix64:
        mov rax, qword [rdi]
        mov rcx, 0x9e3779b97f4a7c15
        add rax, rcx
        mov qword [rdi], rax
        mov rcx, rax
        shr rcx, 30
        xor rax, rcx
        mov rcx, 0xbf58476d1ce4e5b9
        mul rcx
        mov rcx, rax
        shr rcx, 27
        xor rax, rcx
        mov rcx, 0x94d049bb133111eb
        mul rcx
        mov rcx, rax
        shr rcx, 31
        xor rax, rcx
        ret
else
    assert 0
end
end
