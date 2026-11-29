// std/gpu/mem.asm — Layer 1: Freestanding Backend-Agnostic GPU Memory Management & Buffers (AArch64 + x86-64)
// Dependencies: Layer 0 (std/gpu/types.asm), Layer 1 (std/mem.asm).
// Zero OS/vendor dependencies, zero hidden allocations, 0 bytes emitted on import.
// Preserves x18 (Windows ARM64 TEB). All routines contract-verified by kyogre advise --contracts.

import "types.asm" as gt
import "../mem.asm" as mem

if_arch x86
    bits 64
end

if_arch aarch64

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract gpu_arena_init
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, x4, flags
    stack_max 0
    stack_net 0
end

contract gpu_arena_alloc
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x2, x5..x12, flags
    stack_max 0
    stack_net 0
end

contract gpu_arena_reset
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract gpu_arena_avail
    inputs    x0
    outputs   x0
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract gpu_pool_init
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x4..x7, flags
    stack_max 0
    stack_net 0
end

contract gpu_pool_alloc
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x2, x5..x17, flags
    stack_max 64
    stack_net 0
end

contract gpu_pool_free
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x15, flags
    stack_max 0
    stack_net 0
end

contract gpu_pool_stats
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x3..x11, flags
    stack_max 0
    stack_net 0
end

contract gpu_buf_slice
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x4..x9, flags
    stack_max 0
    stack_net 0
end

contract gpu_buf_upload
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract gpu_buf_download
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract gpu_buf_zero
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract gpu_buf_fill_u32
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x3..x8, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// gpu_arena_init(x0=GpuArena*, x1=GpuSlab*) -> x0=GPU_OK / GPU_ERR_INVALID
gpu_arena_init:
    cbz x0, .bad
    cbz x1, .bad
    ldr x2, [x1, gt.GpuSlab.gpu_va]
    ldr x3, [x1, gt.GpuSlab.cpu_va]
    ldr x4, [x1, gt.GpuSlab.size]
    cbz x2, .bad
    cbz x4, .bad
    str x2,  [x0, gt.GpuArena.slab_gpu_va]
    str x3,  [x0, gt.GpuArena.slab_cpu_va]
    str x4,  [x0, gt.GpuArena.size]
    str xzr, [x0, gt.GpuArena.cursor]
    str xzr, [x0, gt.GpuArena.high_water]
    ldr w2,  [x1, gt.GpuSlab.flags]
    str w2,  [x0, gt.GpuArena.flags]
    str wzr, [x0, gt.GpuArena._pad0]
    mov x0, gt.GPU_OK
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// gpu_arena_alloc(x0=GpuArena*, x1=size, x2=align, w3=flags, x4=GpuBuffer* out) -> x0=GPU_OK / -err
// Aligns (slab_gpu_va + cursor) upward to power-of-two `align` (0 treated as 1).
gpu_arena_alloc:
    cbz x0, .bad
    cbz x4, .bad
    cbz x1, .bad
    cbnz x2, .chk_pow2
    mov x2, 1
.chk_pow2:
    sub x5, x2, 1               // mask = align - 1
    tst x2, x5
    b.ne .bad                   // not power-of-two

    ldr x6, [x0, gt.GpuArena.slab_gpu_va]
    ldr x7, [x0, gt.GpuArena.cursor]
    ldr x8, [x0, gt.GpuArena.size]

    // Align cur_va = slab_gpu_va + cursor to `align` (overflow-safe)
    adds x9, x6, x7
    b.cs .oom
    adds x10, x9, x5
    b.cs .oom
    bic x10, x10, x5            // aligned_va
    sub x11, x10, x9            // pad_bytes
    adds x7, x7, x11            // aligned_offset
    b.cs .oom
    adds x12, x7, x1            // new_cursor = aligned_offset + size
    b.cs .oom
    cmp x12, x8
    b.hi .oom

    str x12, [x0, gt.GpuArena.cursor]
    ldr x9, [x0, gt.GpuArena.high_water]
    cmp x12, x9
    csel x9, x12, x9, hi
    str x9, [x0, gt.GpuArena.high_water]

    // Populate GpuBuffer
    str x10, [x4, gt.GpuBuffer.gpu_va]
    ldr x9,  [x0, gt.GpuArena.slab_cpu_va]
    cbz x9, .no_cpu
    add x9, x9, x7
.no_cpu:
    str x9,  [x4, gt.GpuBuffer.cpu_va]
    str x1,  [x4, gt.GpuBuffer.size]
    str x7,  [x4, gt.GpuBuffer.offset]
    ldr w9,  [x0, gt.GpuArena.flags]
    orr w9, w9, w3
    str w9,  [x4, gt.GpuBuffer.flags]
    str wzr, [x4, gt.GpuBuffer._pad0]
    mov x0, gt.GPU_OK
    ret
.oom:
    mov x0, gt.GPU_ERR_OOM
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// gpu_arena_reset(x0=GpuArena*) -> x0=GPU_OK / GPU_ERR_INVALID
gpu_arena_reset:
    cbz x0, .bad
    str xzr, [x0, gt.GpuArena.cursor]
    mov x0, gt.GPU_OK
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// gpu_arena_avail(x0=GpuArena*) -> x0=remaining_bytes (0 if null)
gpu_arena_avail:
    cbz x0, .zero
    ldr x1, [x0, gt.GpuArena.size]
    ldr x2, [x0, gt.GpuArena.cursor]
    cmp x2, x1
    b.hs .zero
    sub x0, x1, x2
    ret
.zero:
    mov x0, 0
    ret

// gpu_pool_init(x0=GpuPool*, x1=GpuSlab*, x2=GpuPoolBlock* blocks, w3=cap) -> x0=GPU_OK / GPU_ERR_INVALID
gpu_pool_init:
    cbz x0, .bad
    cbz x1, .bad
    cbz x2, .bad
    cbz w3, .bad
    ldr x4, [x1, gt.GpuSlab.gpu_va]
    ldr x5, [x1, gt.GpuSlab.cpu_va]
    ldr x6, [x1, gt.GpuSlab.size]
    cbz x4, .bad
    cbz x6, .bad

    str x4, [x0, gt.GpuPool.slab_gpu_va]
    str x5, [x0, gt.GpuPool.slab_cpu_va]
    str x6, [x0, gt.GpuPool.slab_size]
    str x2, [x0, gt.GpuPool.blocks]
    mov w7, 1
    str w7, [x0, gt.GpuPool.count]
    str w3, [x0, gt.GpuPool.cap]
    ldr w7, [x1, gt.GpuSlab.flags]
    str w7, [x0, gt.GpuPool.flags]
    str wzr, [x0, gt.GpuPool._pad0]

    // Single initial FREE interval covering [0, slab_size)
    str xzr, [x2, gt.GpuPoolBlock.offset]
    str x6,  [x2, gt.GpuPoolBlock.size]
    str wzr, [x2, gt.GpuPoolBlock.state]        // GPU_BLK_FREE = 0
    str wzr, [x2, gt.GpuPoolBlock._pad0]
    mov x0, gt.GPU_OK
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// gpu_pool_alloc(x0=GpuPool*, x1=size, x2=align, w3=flags, x4=GpuBuffer* out) -> x0=GPU_OK / -err
// First-fit over address-sorted intervals; aligns (slab_gpu_va + blk.offset) to `align`.
// Pre-validates extra slot count (0, 1, or 2 for 3-way split) before mutating any block.
gpu_pool_alloc:
    frame save x19..x24 align 16
        cbz x0, .bad
        cbz x4, .bad
        cbz x1, .bad
        cbnz x2, .chk_p2
        mov x2, 1
    .chk_p2:
        sub x5, x2, 1               // mask = align - 1
        tst x2, x5
        b.ne .bad

        ldr x6,  [x0, gt.GpuPool.blocks]
        cbz x6, .bad
        ldr w7,  [x0, gt.GpuPool.count]
        ldr w8,  [x0, gt.GpuPool.cap]
        ldr x9,  [x0, gt.GpuPool.slab_gpu_va]
        mov w10, 0                  // i = 0
        mov x19, gt.GpuPoolBlock.SIZE

    .scan:
        cmp w10, w7
        b.hs .oom
        madd x11, x10, x19, x6      // blk = &blocks[i]
        ldr w12, [x11, gt.GpuPoolBlock.state]
        cbnz w12, .next             // skip GPU_BLK_USED

        ldr x13, [x11, gt.GpuPoolBlock.offset]  // blk_off
        ldr x14, [x11, gt.GpuPoolBlock.size]    // blk_sz

        // Align (slab_gpu_va + blk_off) up to `align`
        adds x15, x9, x13
        b.cs .next
        adds x16, x15, x5
        b.cs .next
        bic x16, x16, x5            // aligned_va
        sub x17, x16, x15           // lead_pad = aligned_va - (slab_gpu_va + blk_off)

        // Check lead_pad + size <= blk_sz (overflow-safe)
        adds x20, x17, x1
        b.cs .next
        cmp x20, x14
        b.hi .next

        // Compute trailing slack and required extra block slots (0, 1, or 2)
        sub x21, x14, x20           // trail_sz = blk_sz - (lead_pad + size)
        mov w22, 0
        cbz x17, .no_lcnt
        add w22, w22, 1
    .no_lcnt:
        cbz x21, .no_tcnt
        add w22, w22, 1
    .no_tcnt:
        adds w23, w7, w22           // new_count (overflow-safe)
        b.cs .next
        cmp w23, w8
        b.hi .next                  // not enough block slots for this split; try a tighter fit

        // Shift blocks[i+1 .. count-1] right by extra (w22) slots
        cbz w22, .write_blks
        sub w24, w7, 1              // j = count - 1
    .shift_r:
        cmp w24, w10
        b.ls .write_blks
        madd x12, x24, x19, x6      // src = &blocks[j]
        add w15, w24, w22
        madd x15, x15, x19, x6      // dst = &blocks[j + extra]
        ldr x20, [x12, 0]
        str x20, [x15, 0]
        ldr x20, [x12, 8]
        str x20, [x15, 8]
        ldr x20, [x12, 16]
        str x20, [x15, 16]
        sub w24, w24, 1
        b .shift_r

    .write_blks:
        str w23, [x0, gt.GpuPool.count]
        // x11 points to blocks[i]; write optional leading FREE, USED, optional trailing FREE
        add x20, x13, x17           // alloc_off = blk_off + lead_pad
        cbz x17, .w_used
        str x13, [x11, gt.GpuPoolBlock.offset]
        str x17, [x11, gt.GpuPoolBlock.size]
        str wzr, [x11, gt.GpuPoolBlock.state]   // GPU_BLK_FREE
        str wzr, [x11, gt.GpuPoolBlock._pad0]
        add x11, x11, gt.GpuPoolBlock.SIZE
    .w_used:
        str x20, [x11, gt.GpuPoolBlock.offset]
        str x1,  [x11, gt.GpuPoolBlock.size]
        mov w12, gt.GPU_BLK_USED
        str w12, [x11, gt.GpuPoolBlock.state]
        str wzr, [x11, gt.GpuPoolBlock._pad0]
        cbz x21, .fill_out
        add x11, x11, gt.GpuPoolBlock.SIZE
        add x15, x20, x1            // trail_off = alloc_off + size
        str x15, [x11, gt.GpuPoolBlock.offset]
        str x21, [x11, gt.GpuPoolBlock.size]
        str wzr, [x11, gt.GpuPoolBlock.state]   // GPU_BLK_FREE
        str wzr, [x11, gt.GpuPoolBlock._pad0]

    .fill_out:
        str x16, [x4, gt.GpuBuffer.gpu_va]
        ldr x12, [x0, gt.GpuPool.slab_cpu_va]
        cbz x12, .no_cpu
        add x12, x12, x20
    .no_cpu:
        str x12, [x4, gt.GpuBuffer.cpu_va]
        str x1,  [x4, gt.GpuBuffer.size]
        str x20, [x4, gt.GpuBuffer.offset]
        ldr w12, [x0, gt.GpuPool.flags]
        orr w12, w12, w3
        str w12, [x4, gt.GpuBuffer.flags]
        str wzr, [x4, gt.GpuBuffer._pad0]
        mov x0, gt.GPU_OK
        b .done

    .next:
        add w10, w10, 1
        b .scan
    .oom:
        mov x0, gt.GPU_ERR_OOM
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_pool_free(x0=GpuPool*, x1=GpuBuffer*) -> x0=GPU_OK / GPU_ERR_INVALID
// Verifies exact match on a GPU_BLK_USED (offset, size) & gpu_va, rejects double/partial/foreign frees,
// and coalesces adjacent right and left GPU_BLK_FREE neighbors.
gpu_pool_free:
    cbz x0, .bad
    cbz x1, .bad
    ldr x2, [x0, gt.GpuPool.blocks]
    cbz x2, .bad
    ldr w3, [x0, gt.GpuPool.count]
    cbz w3, .bad

    ldr x4, [x1, gt.GpuBuffer.offset]
    ldr x5, [x1, gt.GpuBuffer.size]
    ldr x6, [x1, gt.GpuBuffer.gpu_va]
    ldr x7, [x0, gt.GpuPool.slab_gpu_va]
    add x7, x7, x4
    cmp x6, x7
    b.ne .bad                       // buffer does not belong to this slab

    mov w8, 0                       // i = 0
    mov x9, gt.GpuPoolBlock.SIZE
.find:
    cmp w8, w3
    b.hs .bad
    madd x10, x8, x9, x2
    ldr x11, [x10, gt.GpuPoolBlock.offset]
    cmp x11, x4
    b.ne .find_nx
    ldr x12, [x10, gt.GpuPoolBlock.size]
    cmp x12, x5
    b.ne .bad                       // mismatched size (e.g. slice free)
    ldr w13, [x10, gt.GpuPoolBlock.state]
    cmp w13, gt.GPU_BLK_USED
    b.ne .bad                       // double-free rejected
    b .found
.find_nx:
    add w8, w8, 1
    b .find

.found:
    // Mark block i as FREE
    str wzr, [x10, gt.GpuPoolBlock.state]

    // Coalesce with right neighbor (i + 1) if FREE
    add w11, w8, 1
    cmp w11, w3
    b.hs .chk_left
    add x12, x10, gt.GpuPoolBlock.SIZE
    ldr w13, [x12, gt.GpuPoolBlock.state]
    cbnz w13, .chk_left
    ldr x14, [x10, gt.GpuPoolBlock.size]
    ldr x15, [x12, gt.GpuPoolBlock.size]
    add x14, x14, x15
    str x14, [x10, gt.GpuPoolBlock.size]
    // Shift blocks[i+2 .. count-1] left by 1
    sub w3, w3, 1
    mov w13, w11                    // j = i + 1
.shl_r:
    cmp w13, w3
    b.hs .chk_left
    madd x14, x13, x9, x2           // dst = &blocks[j]
    add x15, x14, gt.GpuPoolBlock.SIZE
    ldr x6, [x15, 0]
    str x6, [x14, 0]
    ldr x6, [x15, 8]
    str x6, [x14, 8]
    ldr x6, [x15, 16]
    str x6, [x14, 16]
    add w13, w13, 1
    b .shl_r

.chk_left:
    cbz w8, .commit
    sub x12, x10, gt.GpuPoolBlock.SIZE      // &blocks[i - 1]
    ldr w13, [x12, gt.GpuPoolBlock.state]
    cbnz w13, .commit
    ldr x14, [x12, gt.GpuPoolBlock.size]
    ldr x15, [x10, gt.GpuPoolBlock.size]
    add x14, x14, x15
    str x14, [x12, gt.GpuPoolBlock.size]
    // Shift blocks[i+1 .. count-1] left by 1 into index i
    sub w3, w3, 1
    mov w13, w8
.shl_l:
    cmp w13, w3
    b.hs .commit
    madd x14, x13, x9, x2
    add x15, x14, gt.GpuPoolBlock.SIZE
    ldr x6, [x15, 0]
    str x6, [x14, 0]
    ldr x6, [x15, 8]
    str x6, [x14, 8]
    ldr x6, [x15, 16]
    str x6, [x14, 16]
    add w13, w13, 1
    b .shl_l

.commit:
    str w3, [x0, gt.GpuPool.count]
    mov x0, gt.GPU_OK
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// gpu_pool_stats(x0=GpuPool*, x1=u64* out_used_bytes, x2=u32* out_free_blocks) -> x0=free_bytes
gpu_pool_stats:
    cbz x0, .zero
    ldr x3, [x0, gt.GpuPool.blocks]
    cbz x3, .zero
    ldr w4, [x0, gt.GpuPool.count]
    mov x5, 0                       // free_bytes
    mov x6, 0                       // used_bytes
    mov w7, 0                       // free_blocks
    mov w8, 0                       // i
    mov x9, gt.GpuPoolBlock.SIZE
.lp:
    cmp w8, w4
    b.hs .done
    madd x10, x8, x9, x3
    ldr x11, [x10, gt.GpuPoolBlock.size]
    ldr w10, [x10, gt.GpuPoolBlock.state]
    cbnz w10, .is_used
    add x5, x5, x11
    add w7, w7, 1
    b .nx
.is_used:
    add x6, x6, x11
.nx:
    add w8, w8, 1
    b .lp
.done:
    cbz x1, .no_u
    str x6, [x1]
.no_u:
    cbz x2, .no_f
    str w7, [x2]
.no_f:
    mov x0, x5
    ret
.zero:
    cbz x1, .z1
    str xzr, [x1]
.z1:
    cbz x2, .z2
    str wzr, [x2]
.z2:
    mov x0, 0
    ret

// gpu_buf_slice(x0=GpuBuffer* src, x1=offset, x2=size, x3=GpuBuffer* out) -> x0=GPU_OK / GPU_ERR_INVALID
gpu_buf_slice:
    cbz x0, .bad
    cbz x3, .bad
    cbz x2, .bad
    ldr x4, [x0, gt.GpuBuffer.size]
    adds x5, x1, x2
    b.cs .bad
    cmp x5, x4
    b.hi .bad
    ldr x6, [x0, gt.GpuBuffer.gpu_va]
    add x6, x6, x1
    ldr x7, [x0, gt.GpuBuffer.cpu_va]
    cbz x7, .no_cpu
    add x7, x7, x1
.no_cpu:
    ldr x8, [x0, gt.GpuBuffer.offset]
    add x8, x8, x1
    ldr w9, [x0, gt.GpuBuffer.flags]
    str x6,  [x3, gt.GpuBuffer.gpu_va]
    str x7,  [x3, gt.GpuBuffer.cpu_va]
    str x2,  [x3, gt.GpuBuffer.size]
    str x8,  [x3, gt.GpuBuffer.offset]
    str w9,  [x3, gt.GpuBuffer.flags]
    str wzr, [x3, gt.GpuBuffer._pad0]
    mov x0, gt.GPU_OK
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// gpu_buf_upload(x0=GpuBuffer* dst, x1=dst_off, x2=src_cpu_ptr, x3=len) -> x0=GPU_OK / GPU_ERR_INVALID
gpu_buf_upload:
    frame save x30 align 16
        cbz x0, .bad
        ldr x4, [x0, gt.GpuBuffer.cpu_va]
        cbz x4, .bad
        ldr x5, [x0, gt.GpuBuffer.size]
        adds x6, x1, x3
        b.cs .bad
        cmp x6, x5
        b.hi .bad
        cbz x3, .ok
        cbz x2, .bad
        add x0, x4, x1
        mov x1, x2
        mov x2, x3
        bl mem.copy
        dsb sy
    .ok:
        mov x0, gt.GPU_OK
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_buf_download(x0=GpuBuffer* src, x1=src_off, x2=dst_cpu_ptr, x3=len) -> x0=GPU_OK / GPU_ERR_INVALID
// Note: on non-coherent mappings, call backend.slab_sync_host() before gpu_buf_download.
gpu_buf_download:
    frame save x30 align 16
        cbz x0, .bad
        ldr x4, [x0, gt.GpuBuffer.cpu_va]
        cbz x4, .bad
        ldr x5, [x0, gt.GpuBuffer.size]
        adds x6, x1, x3
        b.cs .bad
        cmp x6, x5
        b.hi .bad
        cbz x3, .ok
        cbz x2, .bad
        dsb sy
        mov x0, x2
        add x1, x4, x1
        mov x2, x3
        bl mem.copy
    .ok:
        mov x0, gt.GPU_OK
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_buf_zero(x0=GpuBuffer* dst, x1=dst_off, x2=len) -> x0=GPU_OK / GPU_ERR_INVALID
gpu_buf_zero:
    frame save x30 align 16
        cbz x0, .bad
        ldr x4, [x0, gt.GpuBuffer.cpu_va]
        cbz x4, .bad
        ldr x5, [x0, gt.GpuBuffer.size]
        adds x6, x1, x2
        b.cs .bad
        cmp x6, x5
        b.hi .bad
        cbz x2, .ok
        add x0, x4, x1
        mov x1, x2
        bl mem.zero
        dsb sy
    .ok:
        mov x0, gt.GPU_OK
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_buf_fill_u32(x0=GpuBuffer* dst, x1=dst_off, w2=val32, x3=count_dwords) -> x0=GPU_OK / GPU_ERR_INVALID
gpu_buf_fill_u32:
    cbz x0, .bad
    tst x1, 3
    b.ne .bad
    ldr x4, [x0, gt.GpuBuffer.cpu_va]
    cbz x4, .bad
    ldr x5, [x0, gt.GpuBuffer.size]
    lsr x6, x3, 62
    cbnz x6, .bad                   // count_dwords * 4 would overflow u64
    lsl x6, x3, 2
    adds x7, x1, x6
    b.cs .bad
    cmp x7, x5
    b.hi .bad
    cbz x3, .ok
    add x8, x4, x1
.lp:
    str w2, [x8], 4
    subs x3, x3, 1
    b.ne .lp
    dsb sy
.ok:
    mov x0, gt.GPU_OK
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

end

elseif_arch x86_64

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract gpu_arena_init
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract gpu_arena_alloc
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rdx, r9, r10, r11, flags
    stack_max 32
    stack_net 0
end

contract gpu_arena_reset
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract gpu_arena_avail
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract gpu_pool_init
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract gpu_pool_alloc
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rdx, r9, r10, r11, flags
    stack_max 88
    stack_net 0
end

contract gpu_pool_free
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, r9, r10, r11, flags
    stack_max 48
    stack_net 0
end

contract gpu_pool_stats
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract gpu_buf_slice
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract gpu_buf_upload
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 16
    stack_net 0
end

contract gpu_buf_download
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 16
    stack_net 0
end

contract gpu_buf_zero
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rsi, rdi, r8, r9, flags
    stack_max 16
    stack_net 0
end

contract gpu_buf_fill_u32
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation (x86-64 SysV AMD64)
// ============================================================================

region text, align=16

// gpu_arena_init(rdi=GpuArena*, rsi=GpuSlab*) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_arena_init:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mov rcx, [rsi + gt.GpuSlab.gpu_va]
    mov rdx, [rsi + gt.GpuSlab.cpu_va]
    mov r8,  [rsi + gt.GpuSlab.size]
    test rcx, rcx
    jz .bad
    test r8, r8
    jz .bad
    mov [rdi + gt.GpuArena.slab_gpu_va], rcx
    mov [rdi + gt.GpuArena.slab_cpu_va], rdx
    mov [rdi + gt.GpuArena.size], r8
    xor eax, eax
    mov [rdi + gt.GpuArena.cursor], rax
    mov [rdi + gt.GpuArena.high_water], rax
    mov ecx, [rsi + gt.GpuSlab.flags]
    mov [rdi + gt.GpuArena.flags], ecx
    mov [rdi + gt.GpuArena._pad0], eax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

// gpu_arena_alloc(rdi=GpuArena*, rsi=size, rdx=align, ecx=flags, r8=GpuBuffer* out) -> rax=GPU_OK / -err
gpu_arena_alloc:
    frame save rbx, r12, r13, align 16
        test rdi, rdi
        jz .bad
        test r8, r8
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jnz .chk_pow2
        mov edx, 1
    .chk_pow2:
        lea r9, [rdx - 1]
        test rdx, r9
        jnz .bad

        mov r10, [rdi + gt.GpuArena.slab_gpu_va]
        mov r11, [rdi + gt.GpuArena.cursor]
        mov rbx, [rdi + gt.GpuArena.size]

        // cur_va = slab_gpu_va + cursor
        lea r12, [r10 + r11]
        cmp r12, r10
        jb .oom
        // aligned_va = (cur_va + mask) & ~mask (overflow-safe)
        mov r13, r12
        add r13, r9
        jc .oom
        not r9
        and r13, r9
        // pad_bytes = aligned_va - cur_va; aligned_offset = cursor + pad_bytes
        mov r9, r13
        sub r9, r12
        add r11, r9
        jc .oom
        // new_cursor = aligned_offset + size
        mov r12, r11
        add r12, rsi
        jc .oom
        cmp r12, rbx
        ja .oom

        mov [rdi + gt.GpuArena.cursor], r12
        mov r9, [rdi + gt.GpuArena.high_water]
        cmp r12, r9
        cmova r9, r12
        mov [rdi + gt.GpuArena.high_water], r9

        // Populate GpuBuffer
        mov [r8 + gt.GpuBuffer.gpu_va], r13
        mov r9, [rdi + gt.GpuArena.slab_cpu_va]
        test r9, r9
        jz .no_cpu
        add r9, r11
    .no_cpu:
        mov [r8 + gt.GpuBuffer.cpu_va], r9
        mov [r8 + gt.GpuBuffer.size], rsi
        mov [r8 + gt.GpuBuffer.offset], r11
        mov r9d, [rdi + gt.GpuArena.flags]
        or r9d, ecx
        mov [r8 + gt.GpuBuffer.flags], r9d
        xor eax, eax
        mov [r8 + gt.GpuBuffer._pad0], eax
        jmp .done
    .oom:
        mov rax, gt.GPU_ERR_OOM
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_arena_reset(rdi=GpuArena*) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_arena_reset:
    test rdi, rdi
    jz .bad
    xor eax, eax
    mov [rdi + gt.GpuArena.cursor], rax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

// gpu_arena_avail(rdi=GpuArena*) -> rax=remaining_bytes (0 if null)
gpu_arena_avail:
    test rdi, rdi
    jz .zero
    mov rax, [rdi + gt.GpuArena.size]
    mov rcx, [rdi + gt.GpuArena.cursor]
    cmp rcx, rax
    jae .zero
    sub rax, rcx
    ret
.zero:
    xor eax, eax
    ret

// gpu_pool_init(rdi=GpuPool*, rsi=GpuSlab*, rdx=GpuPoolBlock* blocks, ecx=cap) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_pool_init:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    test rdx, rdx
    jz .bad
    test ecx, ecx
    jz .bad
    mov r8,  [rsi + gt.GpuSlab.gpu_va]
    mov r9,  [rsi + gt.GpuSlab.cpu_va]
    mov r10, [rsi + gt.GpuSlab.size]
    test r8, r8
    jz .bad
    test r10, r10
    jz .bad

    mov [rdi + gt.GpuPool.slab_gpu_va], r8
    mov [rdi + gt.GpuPool.slab_cpu_va], r9
    mov [rdi + gt.GpuPool.slab_size], r10
    mov [rdi + gt.GpuPool.blocks], rdx
    mov r11d, 1
    mov [rdi + gt.GpuPool.count], r11d
    mov [rdi + gt.GpuPool.cap], ecx
    mov r11d, [rsi + gt.GpuSlab.flags]
    mov [rdi + gt.GpuPool.flags], r11d
    xor eax, eax
    mov [rdi + gt.GpuPool._pad0], eax

    // Single initial FREE interval [0, slab_size)
    mov [rdx + gt.GpuPoolBlock.offset], rax
    mov [rdx + gt.GpuPoolBlock.size], r10
    mov [rdx + gt.GpuPoolBlock.state], eax
    mov [rdx + gt.GpuPoolBlock._pad0], eax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

// gpu_pool_alloc(rdi=GpuPool*, rsi=size, rdx=align, ecx=flags, r8=GpuBuffer* out) -> rax=GPU_OK / -err
gpu_pool_alloc:
    frame save rbx, rbp, r12, r13, r14, r15, locals(mask: u64, lead_pad: u64, trail_sz: u64, aligned_va: u64), align 16
        test rdi, rdi
        jz .bad
        test r8, r8
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jnz .chk_p2
        mov edx, 1
    .chk_p2:
        lea r9, [rdx - 1]
        test rdx, r9
        jnz .bad
        mov [rsp + frame.mask], r9

        mov r12, [rdi + gt.GpuPool.blocks]
        test r12, r12
        jz .bad
        mov r13d, [rdi + gt.GpuPool.count]
        mov r14d, [rdi + gt.GpuPool.cap]
        xor ebx, ebx                // i = 0

    .scan:
        cmp ebx, r13d
        jae .oom
        imul rbp, rbx, gt.GpuPoolBlock.SIZE
        add rbp, r12                // blk = &blocks[i]
        mov eax, [rbp + gt.GpuPoolBlock.state]
        test eax, eax
        jnz .next                   // skip GPU_BLK_USED

        mov r9,  [rbp + gt.GpuPoolBlock.offset] // blk_off
        mov r10, [rbp + gt.GpuPoolBlock.size]   // blk_sz

        // Align (slab_gpu_va + blk_off) up to align
        mov r11, [rdi + gt.GpuPool.slab_gpu_va]
        add r11, r9
        jc .next
        mov r15, r11
        mov rax, [rsp + frame.mask]
        add r15, rax
        jc .next
        not rax
        and r15, rax                // aligned_va
        mov [rsp + frame.aligned_va], r15
        sub r15, r11                // lead_pad = aligned_va - (slab_gpu_va + blk_off)
        mov [rsp + frame.lead_pad], r15

        // Check lead_pad + size <= blk_sz
        mov r11, r15
        add r11, rsi
        jc .next
        cmp r11, r10
        ja .next

        // trail_sz = blk_sz - (lead_pad + size)
        sub r10, r11
        mov [rsp + frame.trail_sz], r10

        // extra = (lead_pad != 0) + (trail_sz != 0)
        xor eax, eax
        test r15, r15
        jz .no_lcnt
        add eax, 1
    .no_lcnt:
        test r10, r10
        jz .no_tcnt
        add eax, 1
    .no_tcnt:
        mov r11d, r13d
        add r11d, eax               // new_count
        jc .next
        cmp r11d, r14d
        ja .next

        // Shift blocks[i+1 .. count-1] right by extra (eax) slots
        test eax, eax
        jz .write_blks
        lea r15d, [r13d - 1]        // j = count - 1
    .shift_r:
        cmp r15d, ebx
        jbe .write_blks
        imul r10, r15, gt.GpuPoolBlock.SIZE
        add r10, r12                // src = &blocks[j]
        lea edx, [r15d + eax]
        imul rdx, rdx, gt.GpuPoolBlock.SIZE
        add rdx, r12                // dst = &blocks[j + extra]
        mov r9, [r10]
        mov [rdx], r9
        mov r9, [r10 + 8]
        mov [rdx + 8], r9
        mov r9, [r10 + 16]
        mov [rdx + 16], r9
        sub r15d, 1
        jmp .shift_r

    .write_blks:
        mov [rdi + gt.GpuPool.count], r11d
        // Reload blk_off, lead_pad, trail_sz
        mov r9,  [rbp + gt.GpuPoolBlock.offset]
        mov r15, [rsp + frame.lead_pad]
        mov r10, [rsp + frame.trail_sz]
        lea r11, [r9 + r15]         // alloc_off = blk_off + lead_pad
        xor eax, eax
        test r15, r15
        jz .w_used
        mov [rbp + gt.GpuPoolBlock.offset], r9
        mov [rbp + gt.GpuPoolBlock.size], r15
        mov [rbp + gt.GpuPoolBlock.state], eax
        mov [rbp + gt.GpuPoolBlock._pad0], eax
        add rbp, gt.GpuPoolBlock.SIZE
    .w_used:
        mov [rbp + gt.GpuPoolBlock.offset], r11
        mov [rbp + gt.GpuPoolBlock.size], rsi
        mov edx, gt.GPU_BLK_USED
        mov [rbp + gt.GpuPoolBlock.state], edx
        mov [rbp + gt.GpuPoolBlock._pad0], eax
        test r10, r10
        jz .fill_out
        add rbp, gt.GpuPoolBlock.SIZE
        lea r9, [r11 + rsi]         // trail_off = alloc_off + size
        mov [rbp + gt.GpuPoolBlock.offset], r9
        mov [rbp + gt.GpuPoolBlock.size], r10
        mov [rbp + gt.GpuPoolBlock.state], eax
        mov [rbp + gt.GpuPoolBlock._pad0], eax

    .fill_out:
        mov r9, [rsp + frame.aligned_va]
        mov [r8 + gt.GpuBuffer.gpu_va], r9
        mov r9, [rdi + gt.GpuPool.slab_cpu_va]
        test r9, r9
        jz .no_cpu
        add r9, r11
    .no_cpu:
        mov [r8 + gt.GpuBuffer.cpu_va], r9
        mov [r8 + gt.GpuBuffer.size], rsi
        mov [r8 + gt.GpuBuffer.offset], r11
        mov r9d, [rdi + gt.GpuPool.flags]
        or r9d, ecx
        mov [r8 + gt.GpuBuffer.flags], r9d
        mov [r8 + gt.GpuBuffer._pad0], eax
        jmp .done

    .next:
        add ebx, 1
        jmp .scan
    .oom:
        mov rax, gt.GPU_ERR_OOM
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_pool_free(rdi=GpuPool*, rsi=GpuBuffer*) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_pool_free:
    frame save rbx, r12, r13, r14, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov r8, [rdi + gt.GpuPool.blocks]
        test r8, r8
        jz .bad
        mov r9d, [rdi + gt.GpuPool.count]
        test r9d, r9d
        jz .bad

        mov r10, [rsi + gt.GpuBuffer.offset]
        mov r11, [rsi + gt.GpuBuffer.size]
        mov rcx, [rsi + gt.GpuBuffer.gpu_va]
        mov rdx, [rdi + gt.GpuPool.slab_gpu_va]
        add rdx, r10
        cmp rcx, rdx
        jne .bad

        xor ebx, ebx                // i = 0
    .find:
        cmp ebx, r9d
        jae .bad
        imul r12, rbx, gt.GpuPoolBlock.SIZE
        add r12, r8                 // &blocks[i]
        cmp [r12 + gt.GpuPoolBlock.offset], r10
        jne .find_nx
        cmp [r12 + gt.GpuPoolBlock.size], r11
        jne .bad
        mov eax, [r12 + gt.GpuPoolBlock.state]
        cmp eax, gt.GPU_BLK_USED
        jne .bad
        jmp .found
    .find_nx:
        add ebx, 1
        jmp .find

    .found:
        xor eax, eax
        mov [r12 + gt.GpuPoolBlock.state], eax

        // Coalesce with right neighbor (i + 1) if FREE
        lea r13d, [ebx + 1]
        cmp r13d, r9d
        jae .chk_left
        lea r14, [r12 + gt.GpuPoolBlock.SIZE]
        mov ecx, [r14 + gt.GpuPoolBlock.state]
        test ecx, ecx
        jnz .chk_left
        mov rcx, [r14 + gt.GpuPoolBlock.size]
        add [r12 + gt.GpuPoolBlock.size], rcx
        sub r9d, 1
        mov ecx, r13d               // j = i + 1
    .shl_r:
        cmp ecx, r9d
        jae .chk_left
        imul rdx, rcx, gt.GpuPoolBlock.SIZE
        add rdx, r8                 // dst = &blocks[j]
        lea r14, [rdx + gt.GpuPoolBlock.SIZE]
        mov r10, [r14]
        mov [rdx], r10
        mov r10, [r14 + 8]
        mov [rdx + 8], r10
        mov r10, [r14 + 16]
        mov [rdx + 16], r10
        add ecx, 1
        jmp .shl_r

    .chk_left:
        test ebx, ebx
        jz .commit
        lea r14, [r12 - gt.GpuPoolBlock.SIZE]   // &blocks[i - 1]
        mov ecx, [r14 + gt.GpuPoolBlock.state]
        test ecx, ecx
        jnz .commit
        mov rcx, [r12 + gt.GpuPoolBlock.size]
        add [r14 + gt.GpuPoolBlock.size], rcx
        sub r9d, 1
        mov ecx, ebx                // j = i
    .shl_l:
        cmp ecx, r9d
        jae .commit
        imul rdx, rcx, gt.GpuPoolBlock.SIZE
        add rdx, r8
        lea r14, [rdx + gt.GpuPoolBlock.SIZE]
        mov r10, [r14]
        mov [rdx], r10
        mov r10, [r14 + 8]
        mov [rdx + 8], r10
        mov r10, [r14 + 16]
        mov [rdx + 16], r10
        add ecx, 1
        jmp .shl_l

    .commit:
        mov [rdi + gt.GpuPool.count], r9d
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_pool_stats(rdi=GpuPool*, rsi=u64* out_used_bytes, rdx=u32* out_free_blocks) -> rax=free_bytes
gpu_pool_stats:
    test rdi, rdi
    jz .zero
    mov r8, [rdi + gt.GpuPool.blocks]
    test r8, r8
    jz .zero
    mov r9d, [rdi + gt.GpuPool.count]
    xor eax, eax                    // free_bytes
    xor r10, r10                    // used_bytes
    xor r11d, r11d                  // free_blocks
    xor ecx, ecx                    // i
.lp:
    cmp ecx, r9d
    jae .done
    cmp dword [r8 + gt.GpuPoolBlock.state], 0
    jne .is_used
    add rax, [r8 + gt.GpuPoolBlock.size]
    add r11d, 1
    jmp .nx
.is_used:
    add r10, [r8 + gt.GpuPoolBlock.size]
.nx:
    add r8, gt.GpuPoolBlock.SIZE
    add ecx, 1
    jmp .lp
.done:
    test rsi, rsi
    jz .no_u
    mov [rsi], r10
.no_u:
    test rdx, rdx
    jz .no_f
    mov [rdx], r11d
.no_f:
    ret
.zero:
    xor eax, eax
    test rsi, rsi
    jz .z1
    mov [rsi], rax
.z1:
    test rdx, rdx
    jz .z2
    mov [rdx], eax
.z2:
    ret

// gpu_buf_slice(rdi=GpuBuffer* src, rsi=offset, rdx=size, rcx=GpuBuffer* out) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_buf_slice:
    test rdi, rdi
    jz .bad
    test rcx, rcx
    jz .bad
    test rdx, rdx
    jz .bad
    mov r8, [rdi + gt.GpuBuffer.size]
    mov r9, rsi
    add r9, rdx
    jc .bad
    cmp r9, r8
    ja .bad
    mov r8, [rdi + gt.GpuBuffer.gpu_va]
    add r8, rsi
    mov r9, [rdi + gt.GpuBuffer.cpu_va]
    test r9, r9
    jz .no_cpu
    add r9, rsi
.no_cpu:
    mov r10, [rdi + gt.GpuBuffer.offset]
    add r10, rsi
    mov [rcx + gt.GpuBuffer.gpu_va], r8
    mov [rcx + gt.GpuBuffer.cpu_va], r9
    mov [rcx + gt.GpuBuffer.size], rdx
    mov [rcx + gt.GpuBuffer.offset], r10
    mov r8d, [rdi + gt.GpuBuffer.flags]
    mov [rcx + gt.GpuBuffer.flags], r8d
    xor eax, eax
    mov [rcx + gt.GpuBuffer._pad0], eax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

// gpu_buf_upload(rdi=GpuBuffer* dst, rsi=dst_off, rdx=src_cpu_ptr, rcx=len) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_buf_upload:
    frame save align 16
        test rdi, rdi
        jz .bad
        mov r8, [rdi + gt.GpuBuffer.cpu_va]
        test r8, r8
        jz .bad
        mov r9, [rdi + gt.GpuBuffer.size]
        mov rax, rsi
        add rax, rcx
        jc .bad
        cmp rax, r9
        ja .bad
        test rcx, rcx
        jz .ok
        test rdx, rdx
        jz .bad
        lea rdi, [r8 + rsi]
        mov rsi, rdx
        mov rdx, rcx
        call mem.copy
        sfence
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_buf_download(rdi=GpuBuffer* src, rsi=src_off, rdx=dst_cpu_ptr, rcx=len) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_buf_download:
    frame save align 16
        test rdi, rdi
        jz .bad
        mov r8, [rdi + gt.GpuBuffer.cpu_va]
        test r8, r8
        jz .bad
        mov r9, [rdi + gt.GpuBuffer.size]
        mov rax, rsi
        add rax, rcx
        jc .bad
        cmp rax, r9
        ja .bad
        test rcx, rcx
        jz .ok
        test rdx, rdx
        jz .bad
        lfence
        mov rdi, rdx
        lea rsi, [r8 + rsi]
        mov rdx, rcx
        call mem.copy
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_buf_zero(rdi=GpuBuffer* dst, rsi=dst_off, rdx=len) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_buf_zero:
    frame save align 16
        test rdi, rdi
        jz .bad
        mov r8, [rdi + gt.GpuBuffer.cpu_va]
        test r8, r8
        jz .bad
        mov r9, [rdi + gt.GpuBuffer.size]
        mov rax, rsi
        add rax, rdx
        jc .bad
        cmp rax, r9
        ja .bad
        test rdx, rdx
        jz .ok
        lea rdi, [r8 + rsi]
        mov rsi, rdx
        call mem.zero
        sfence
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// gpu_buf_fill_u32(rdi=GpuBuffer* dst, rsi=dst_off, edx=val32, rcx=count_dwords) -> rax=GPU_OK / GPU_ERR_INVALID
gpu_buf_fill_u32:
    test rdi, rdi
    jz .bad
    test rsi, 3
    jnz .bad
    mov r8, [rdi + gt.GpuBuffer.cpu_va]
    test r8, r8
    jz .bad
    mov r9, [rdi + gt.GpuBuffer.size]
    mov r10, rcx
    shr r10, 62
    jnz .bad
    mov r10, rcx
    shl r10, 2
    add r10, rsi
    jc .bad
    cmp r10, r9
    ja .bad
    test rcx, rcx
    jz .ok
    lea r10, [r8 + rsi]
.lp:
    mov [r10], edx
    add r10, 4
    sub rcx, 1
    jnz .lp
    sfence
.ok:
    xor eax, eax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

end
end
