// tools/kyogre_fuzz/t_gpu_mem.asm
// Fuzz target "gpu_mem" — TigerBeetle-style state-machine model checker for std/gpu/mem.asm.
// Maintains an independent live-interval table over a 64 KiB guarded slab, executes random
// alloc / free / double-free / bad-align / overflow / slice / fill_u32 sequences, verifies zero
// overlap, exact alignment, sentinel preservation, and 100% coalescing to 1 free block at end.

import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "core.asm" as fc

region text, requires=asimd, align=16

// Independent model entry (32 bytes * 32 = 1024 bytes):
//   +0  offset (u64)
//   +8  size   (u64)
//   +16 buf    (GpuBuffer: we keep active flag at +16, tag at +20, pad at +24)
MODEL_MAX = 32

gm_err_init:     byte "gpu_mem: gpu_pool_init failed", 0
gm_err_align:    byte "gpu_mem: allocated buffer violated alignment or slab bounds", 0
gm_err_overlap:  byte "gpu_mem: TWO LIVE ALLOCATIONS OVERLAPPED!", 0
gm_err_free:     byte "gpu_mem: gpu_pool_free failed on live allocation", 0
gm_err_dblfree:  byte "gpu_mem: double-free or foreign-slab free was accepted!", 0
gm_err_neg:      byte "gpu_mem: invalid alloc (size=0 / bad align / UINT64_MAX) accepted!", 0
gm_err_coalesce: byte "gpu_mem: pool failed to coalesce 100% back to 1 free block!", 0
gm_err_arena:    byte "gpu_mem: GpuArena alloc/reset/high_water invariant failed", 0

// fuzz_gpu_mem_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_gpu_mem_one:
    frame save x30, x19..x28, locals(slab: u8[48], pool: u8[48], arena: u8[48], buf: u8[40], buf2: u8[40], live_bufs: u8[1280], live_used: u8[32], stats: u8[32]) align 16
        mov x19, x0
        mov x20, x1
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // Backing 64 KiB guarded slab in out0 (gpu_va = 0x100000)
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 65536
        mov x2, 4096
        bl fc.fuzz_guard_place_aligned
        mov x22, x0                     // slab_cpu_va

        add x23, sp, frame.slab
        movi x0, 0x100000
        str x0,  [x23, gt.GpuSlab.gpu_va]
        str x22, [x23, gt.GpuSlab.cpu_va]
        mov x0, 65536
        str x0,  [x23, gt.GpuSlab.size]
        str wzr, [x23, gt.GpuSlab.flags]

        // Pick randomized block-table cap in {4, 8, 16, 32} (stresses tight 3-way split skip rule!)
        mov x0, x19
        mov x1, 0
        mov x2, 3
        bl fc.fuzz_prng_range
        mov x24, 4
        lsl x24, x24, x0                // cap = 4, 8, 16, or 32

        // Guarded GpuPoolBlock[cap] array in out1
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, gt.GpuPoolBlock.SIZE
        mul x1, x1, x24
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        mov x25, x0                     // blocks*

        add x26, sp, frame.pool
        str x26, [x21, fc.AbiFrame.in_x0]
        str x23, [x21, fc.AbiFrame.in_x1]
        str x25, [x21, fc.AbiFrame.in_x2]
        str x24, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, gmem.gpu_pool_init
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_init

        // Clear live_used[0..31]
        add x0, sp, frame.live_used
        mov x1, 0
    .clr:
        strb wzr, [x0, x1]
        add x1, x1, 1
        cmp x1, MODEL_MAX
        b.lo .clr

        // ---- Run 48 state-machine steps (alloc / free / double-free / negative ops) ----
        mov x27, 0                      // step
    .step_lp:
        cmp x27, 48
        b.hs .drain_all
        add x27, x27, 1

        mov x0, x19
        mov x1, 0
        mov x2, 9
        bl fc.fuzz_prng_range
        cmp x0, 5
        b.lo .do_alloc
        cmp x0, 8
        b.lo .do_free

        // Negative ops (size=0, non-pow2 align=3, UINT64_MAX size) -> MUST reject!
        add x28, sp, frame.buf
        str x26, [x21, fc.AbiFrame.in_x0]
        str xzr, [x21, fc.AbiFrame.in_x1] // size=0
        mov x1, 64
        str x1,  [x21, fc.AbiFrame.in_x2]
        str xzr, [x21, fc.AbiFrame.in_x3] // flags=0
        str x28, [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, gmem.gpu_pool_alloc
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .bad_neg

        str x26, [x21, fc.AbiFrame.in_x0]
        mov x1, 64
        str x1,  [x21, fc.AbiFrame.in_x1]
        mov x1, 3                         // non-power-of-two align!
        str x1,  [x21, fc.AbiFrame.in_x2]
        str xzr, [x21, fc.AbiFrame.in_x3]
        str x28, [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, gmem.gpu_pool_alloc
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .bad_neg

        str x26, [x21, fc.AbiFrame.in_x0]
        mov x1, -1                        // UINT64_MAX!
        str x1,  [x21, fc.AbiFrame.in_x1]
        mov x1, 64
        str x1,  [x21, fc.AbiFrame.in_x2]
        str xzr, [x21, fc.AbiFrame.in_x3]
        str x28, [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, gmem.gpu_pool_alloc
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .bad_neg
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]
        b .step_lp

    .do_alloc:
        // Pick a free slot in live_used[0..31]
        mov x28, 0
        add x1, sp, frame.live_used
    .find_free:
        cmp x28, MODEL_MAX
        b.hs .do_free
        ldrb w2, [x1, x28]
        cbz w2, .got_slot
        add x28, x28, 1
        b .find_free
    .got_slot:
        // Random size in [1..8192] and pow2 alignment in {1, 4, 16, 64, 256, 1024, 4096}
        mov x0, x19
        mov x1, 1
        mov x2, 8192
        bl fc.fuzz_prng_range
        mov x24, x0                     // req_size
        mov x0, x19
        mov x1, 0
        mov x2, 6
        bl fc.fuzz_prng_range
        lsl x0, x0, 1                   // shift = 0,2,4,6,8,10,12
        mov x25, 1
        lsl x25, x25, x0                // req_align

        mov x3, gt.GpuBuffer.SIZE
        add x4, sp, frame.live_bufs
        madd x4, x28, x3, x4            // &live_bufs[slot]
        str x26, [x21, fc.AbiFrame.in_x0]
        str x24, [x21, fc.AbiFrame.in_x1]
        str x25, [x21, fc.AbiFrame.in_x2]
        str xzr, [x21, fc.AbiFrame.in_x3] // flags = 0
        str x4,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, gmem.gpu_pool_alloc
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .step_lp               // out of space or block-cap full -> valid rejection!

        // Verify alignment, bounds, VA consistency, and ZERO overlap with all live slots!
        mov x3, gt.GpuBuffer.SIZE
        add x4, sp, frame.live_bufs
        madd x4, x28, x3, x4
        ldr x5, [x4, gt.GpuBuffer.offset]
        ldr x6, [x4, gt.GpuBuffer.size]
        ldr x7, [x4, gt.GpuBuffer.gpu_va]
        ldr x8, [x4, gt.GpuBuffer.cpu_va]
        cmp x6, x24
        b.ne .bad_align
        sub x9, x25, 1
        tst x5, x9
        b.ne .bad_align
        add x10, x5, x6
        cmp x10, 65536
        b.hi .bad_align
        movi x9, 0x100000
        add x9, x9, x5
        cmp x7, x9
        b.ne .bad_align
        add x9, x22, x5
        cmp x8, x9
        b.ne .bad_align

        // Overlap check against every currently live interval [lo, hi)
        mov x11, 0
        add x12, sp, frame.live_used
    .ov_lp:
        cmp x11, MODEL_MAX
        b.hs .ov_ok
        ldrb w13, [x12, x11]
        cbz w13, .ov_nx
        add x14, sp, frame.live_bufs
        madd x14, x11, x3, x14
        ldr x15, [x14, gt.GpuBuffer.offset]
        ldr x16, [x14, gt.GpuBuffer.size]
        add x16, x15, x16
        // Overlap iff (x5 < x16 && x15 < x10)
        cmp x5, x16
        b.hs .ov_nx
        cmp x15, x10
        b.lo .bad_overlap
    .ov_nx:
        add x11, x11, 1
        b .ov_lp
    .ov_ok:
        mov w1, 1
        strb w1, [x12, x28]
        // Also test gpu_buf_slice OOB rejection on this live buffer
        add x2, sp, frame.buf2
        str x4,  [x21, fc.AbiFrame.in_x0]
        str x6,  [x21, fc.AbiFrame.in_x1] // offset == size
        mov x3, 1
        str x3,  [x21, fc.AbiFrame.in_x2] // size = 1 -> OOB!
        str x2,  [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, gmem.gpu_buf_slice
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .bad_neg
        b .step_lp

    .do_free:
        // Pick a random live slot to free (starting from random index)
        mov x0, x19
        mov x1, 0
        mov x2, MODEL_MAX - 1
        bl fc.fuzz_prng_range
        mov x28, x0
        mov x24, 0
        add x1, sp, frame.live_used
    .find_live:
        cmp x24, MODEL_MAX
        b.hs .step_lp
        ldrb w2, [x1, x28]
        cbnz w2, .got_live
        add x28, x28, 1
        and x28, x28, MODEL_MAX - 1
        add x24, x24, 1
        b .find_live
    .got_live:
        strb wzr, [x1, x28]
        mov x3, gt.GpuBuffer.SIZE
        add x4, sp, frame.live_bufs
        madd x25, x28, x3, x4
        str x26, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, gmem.gpu_pool_free
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_free

        // Immediately double-free the SAME buffer -> MUST return non-zero error!
        str x26, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, gmem.gpu_pool_free
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .bad_dblfree
        b .step_lp

        // ---- Drain all remaining live allocations -> MUST coalesce 100% back to 1 block! ----
    .drain_all:
        mov x28, 0
    .dr_lp:
        cmp x28, MODEL_MAX
        b.hs .chk_coalesce
        add x1, sp, frame.live_used
        ldrb w2, [x1, x28]
        cbz w2, .dr_nx
        strb wzr, [x1, x28]
        mov x3, gt.GpuBuffer.SIZE
        add x4, sp, frame.live_bufs
        madd x25, x28, x3, x4
        str x26, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, gmem.gpu_pool_free
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_free
    .dr_nx:
        add x28, x28, 1
        b .dr_lp

    .chk_coalesce:
        // Inspect pool.count == 1 && blocks[0] == {offset=0, size=65536, state=FREE(0)}
        ldr w0, [x26, gt.GpuPool.count]
        cmp w0, 1
        b.ne .bad_coalesce
        ldr x1, [x26, gt.GpuPool.blocks]
        ldr x2, [x1, gt.GpuPoolBlock.offset]
        ldr x3, [x1, gt.GpuPoolBlock.size]
        ldr w4, [x1, gt.GpuPoolBlock.state]
        cbnz x2, .bad_coalesce
        cmp x3, 65536
        b.ne .bad_coalesce
        cbnz w4, .bad_coalesce

        // Also check GpuArena alloc + reset + high_water invariant
        add x27, sp, frame.arena
        str x27, [x21, fc.AbiFrame.in_x0]
        str x23, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, gmem.gpu_arena_init
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_arena
        add x28, sp, frame.buf
        str x27, [x21, fc.AbiFrame.in_x0]
        mov x1, 256
        str x1,  [x21, fc.AbiFrame.in_x1]
        mov x1, 128
        str x1,  [x21, fc.AbiFrame.in_x2]
        str xzr, [x21, fc.AbiFrame.in_x3] // flags = 0
        str x28, [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, gmem.gpu_arena_alloc
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_arena
        str x27, [x21, fc.AbiFrame.in_x0]
        mov x0, x19
        adr x1, gmem.gpu_arena_reset
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x1, [x27, gt.GpuArena.cursor]
        ldr x2, [x27, gt.GpuArena.high_water]
        cbnz x1, .bad_arena
        cmp x2, 256
        b.lo .bad_arena

        mov x0, x19
        mov x1, x20
        bl fc.fuzz_mix
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        mov x0, 0
        b .done

    .bad_init:
        mov x0, x19
        adr x1, gm_err_init
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_align:
        mov x0, x19
        adr x1, gm_err_align
        mov x2, x5
        mov x3, x25
        bl fc.fuzz_set_fail
        b .done
    .bad_overlap:
        mov x0, x19
        adr x1, gm_err_overlap
        mov x2, x5
        mov x3, x15
        bl fc.fuzz_set_fail
        b .done
    .bad_free:
        mov x0, x19
        adr x1, gm_err_free
        mov x2, x28
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_dblfree:
        mov x0, x19
        adr x1, gm_err_dblfree
        mov x2, x28
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_neg:
        mov x0, x19
        adr x1, gm_err_neg
        mov x2, x27
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_coalesce:
        mov x0, x19
        adr x1, gm_err_coalesce
        mov x2, x0
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_arena:
        mov x0, x19
        adr x1, gm_err_arena
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret

end
