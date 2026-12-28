// tools/sapphire_fuzz/t_gpu_mem.asm
// Fuzz target "gpu_mem" — TigerBeetle-style state-machine model checker for std/gpu/mem.hydro.
// Maintains an independent live-interval table over a 64 KiB guarded slab, executes random
// alloc / free / double-free / bad-align / overflow / slice sequences, verifies zero
// overlap, exact alignment, VA consistency, and 100% coalescing to 1 free block at end.

import "std/gpu/types.asm" as gt
import "std/gpu/mem.hydro" as gmem
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

MODEL_MAX = 32

err_init:     byte "gpu_mem: gpu_pool_init failed", 0
err_align:    byte "gpu_mem: allocated buffer violated alignment or slab bounds", 0
err_overlap:  byte "gpu_mem: TWO LIVE ALLOCATIONS OVERLAPPED!", 0
err_free:     byte "gpu_mem: gpu_pool_free failed on live allocation", 0
err_dblfree:  byte "gpu_mem: double-free or foreign-slab free was accepted!", 0
err_neg:      byte "gpu_mem: invalid alloc (size=0 / bad align / UINT64_MAX) accepted!", 0
err_coalesce: byte "gpu_mem: pool failed to coalesce 100% back to 1 free block!", 0
err_arena:    byte "gpu_mem: GpuArena alloc/reset/high_water invariant failed", 0

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_cpu @ abi.s3, s_step @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slab: u8[48], pool: u8[48], arena: u8[48], buf: u8[40], buf2: u8[40], live_bufs: u8[1280], live_used: u8[32], f_cap: u64, f_slot: u64, f_sz: u64, f_aln: u64, f_bptr: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

            while a0 == a0 do
                // Backing 64 KiB guarded slab in out0 (gpu_va = 0x100000)
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                movi @a1, 65536
                a2 = 4096
                invoke fc.guard_place_aligned
                s_cpu = r0

                addr_stack @t0, frame.slab
                movi @t1, 0x100000
                mem64[t0 + gt.GpuSlab.gpu_va] = t1
                mem64[t0 + gt.GpuSlab.cpu_va] = s_cpu
                movi @t1, 65536
                mem64[t0 + gt.GpuSlab.size] = t1
                t1 = 0
                mem32[t0 + gt.GpuSlab.flags] = t1:32

                // Pick randomized block-table cap in {4, 8, 16, 32}
                a0 = s_ctx
                a1 = 0
                a2 = 3
                invoke fc.prng_range
                t0 = 4
                if_arch aarch64
                    lsl @t0, @t0, @r0
                elseif_arch x86_64
                    mov rcx, @r0
                    shl @t0, cl
                end
                mem64[stack + frame.f_cap] = t0

                // Guarded GpuPoolBlock[cap] array in out1
                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = gt.GpuPoolBlock.SIZE
                a1 *= t0
                a2 = 8
                invoke fc.guard_place_aligned

                addr_stack @t0, frame.pool
                addr_stack @t1, frame.slab
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t1 = mem64[stack + frame.f_cap]
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, gmem.pool_init
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_init
                    a2 = s_op
                    a3 = t0
                    invoke fc.set_fail
                    break
                end

                // Clear live_used[0..31]
                addr_stack @t0, frame.live_used
                t1 = 0
                a1 = 0
                while t1 <u MODEL_MAX do
                    mem8[t0 + t1] = a1
                    t1 += 1
                end

                // ---- Run 48 state-machine steps ----
                s_step = 0
                r0 = 0
                while s_step <u 48 do
                    s_step += 1
                    a0 = s_ctx
                    a1 = 0
                    a2 = 9
                    invoke fc.prng_range
                    if r0 >=u 8 then
                        // Negative ops (size=0, align=3, UINT64_MAX) -> MUST reject!
                        addr_stack @t0, frame.pool
                        addr_stack @t1, frame.buf
                        mem64[s_fr + fc.AbiFrame.in_x0] = t0
                        a2 = 0
                        mem64[s_fr + fc.AbiFrame.in_x1] = a2
                        a2 = 64
                        mem64[s_fr + fc.AbiFrame.in_x2] = a2
                        a2 = 0
                        mem64[s_fr + fc.AbiFrame.in_x3] = a2
                        mem64[s_fr + fc.AbiFrame.in_x4] = t1
                        a0 = s_ctx
                        addr.near @a1, gmem.pool_alloc
                        invoke fc.call_target
                        if r0 ~= 0 then
                            break
                        end
                        t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                        if t0 == 0 then
                            a0 = s_ctx
                            addr.near @a1, err_neg
                            a2 = s_step
                            a3 = 0
                            invoke fc.set_fail
                            break
                        end

                        addr_stack @t0, frame.pool
                        addr_stack @t1, frame.buf
                        mem64[s_fr + fc.AbiFrame.in_x0] = t0
                        a2 = 64
                        mem64[s_fr + fc.AbiFrame.in_x1] = a2
                        a2 = 3
                        mem64[s_fr + fc.AbiFrame.in_x2] = a2
                        a2 = 0
                        mem64[s_fr + fc.AbiFrame.in_x3] = a2
                        mem64[s_fr + fc.AbiFrame.in_x4] = t1
                        a0 = s_ctx
                        addr.near @a1, gmem.pool_alloc
                        invoke fc.call_target
                        if r0 ~= 0 then
                            break
                        end
                        t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                        if t0 == 0 then
                            a0 = s_ctx
                            addr.near @a1, err_neg
                            a2 = s_step
                            a3 = 1
                            invoke fc.set_fail
                            break
                        end

                        addr_stack @t0, frame.pool
                        addr_stack @t1, frame.buf
                        mem64[s_fr + fc.AbiFrame.in_x0] = t0
                        a2 = -1
                        mem64[s_fr + fc.AbiFrame.in_x1] = a2
                        a2 = 64
                        mem64[s_fr + fc.AbiFrame.in_x2] = a2
                        a2 = 0
                        mem64[s_fr + fc.AbiFrame.in_x3] = a2
                        mem64[s_fr + fc.AbiFrame.in_x4] = t1
                        a0 = s_ctx
                        addr.near @a1, gmem.pool_alloc
                        invoke fc.call_target
                        if r0 ~= 0 then
                            break
                        end
                        t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                        if t0 == 0 then
                            a0 = s_ctx
                            addr.near @a1, err_neg
                            a2 = s_step
                            a3 = 2
                            invoke fc.set_fail
                            break
                        end
                        t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                        t0 += 1
                        mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                        r0 = 0
                        continue
                    end

                    // Decide alloc vs free: if r0 < 5 try alloc, else free
                    t1 = 0              // do_free_flag
                    if r0 <u 5 then
                        // Find a free slot in live_used[0..31]
                        addr_stack @t0, frame.live_used
                        a2 = 0
                        while a2 <u MODEL_MAX do
                            a3 = mem8[t0 + a2]
                            if a3 == 0 then
                                break
                            end
                            a2 += 1
                        end
                        if a2 >=u MODEL_MAX then
                            t1 = 1
                        else
                            mem64[stack + frame.f_slot] = a2
                            a0 = s_ctx
                            a1 = 1
                            a2 = 8192
                            invoke fc.prng_range
                            mem64[stack + frame.f_sz] = r0
                            a0 = s_ctx
                            a1 = 0
                            a2 = 6
                            invoke fc.prng_range
                            r0 <<= 1
                            t0 = 1
                            if_arch aarch64
                                lsl @t0, @t0, @r0
                            elseif_arch x86_64
                                mov rcx, @r0
                                shl @t0, cl
                            end
                            mem64[stack + frame.f_aln] = t0

                            t0 = mem64[stack + frame.f_slot]
                            a2 = gt.GpuBuffer.SIZE
                            t0 *= a2
                            addr_stack @a3, frame.live_bufs
                            t0 += a3
                            mem64[stack + frame.f_bptr] = t0

                            addr_stack @a3, frame.pool
                            mem64[s_fr + fc.AbiFrame.in_x0] = a3
                            a3 = mem64[stack + frame.f_sz]
                            mem64[s_fr + fc.AbiFrame.in_x1] = a3
                            a3 = mem64[stack + frame.f_aln]
                            mem64[s_fr + fc.AbiFrame.in_x2] = a3
                            a3 = 0
                            mem64[s_fr + fc.AbiFrame.in_x3] = a3
                            mem64[s_fr + fc.AbiFrame.in_x4] = t0
                            a0 = s_ctx
                            addr.near @a1, gmem.pool_alloc
                            invoke fc.call_target
                            if r0 ~= 0 then
                                break
                            end
                            t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                            if t0 ~= 0 then
                                r0 = 0
                                continue
                            end

                            // Verify alignment, bounds, VA consistency, and ZERO overlap!
                            a4 = mem64[stack + frame.f_bptr]
                            a0 = mem64[a4 + gt.GpuBuffer.offset]
                            a1 = mem64[a4 + gt.GpuBuffer.size]
                            a2 = mem64[a4 + gt.GpuBuffer.gpu_va]
                            a3 = mem64[a4 + gt.GpuBuffer.cpu_va]
                            t0 = mem64[stack + frame.f_sz]
                            if a1 ~= t0 then
                                a2 = a0
                                a3 = t0
                                a0 = s_ctx
                                addr.near @a1, err_align
                                invoke fc.set_fail
                                break
                            end
                            t0 = mem64[stack + frame.f_aln]
                            t0 -= 1
                            t0 &= a0
                            if t0 ~= 0 then
                                a2 = a0
                                a3 = mem64[stack + frame.f_aln]
                                a0 = s_ctx
                                addr.near @a1, err_align
                                invoke fc.set_fail
                                break
                            end
                            a5 = a0
                            a5 += a1
                            movi @t0, 65536
                            if a5 >u t0 then
                                a2 = a0
                                a3 = a5
                                a0 = s_ctx
                                addr.near @a1, err_align
                                invoke fc.set_fail
                                break
                            end
                            movi @t0, 0x100000
                            t0 += a0
                            if a2 ~= t0 then
                                a2 = a0
                                a3 = t0
                                a0 = s_ctx
                                addr.near @a1, err_align
                                invoke fc.set_fail
                                break
                            end
                            t0 = s_cpu
                            t0 += a0
                            if a3 ~= t0 then
                                a2 = a0
                                a3 = t0
                                a0 = s_ctx
                                addr.near @a1, err_align
                                invoke fc.set_fail
                                break
                            end

                            // Overlap check against every currently live interval
                            // a1 = new_lo, a5 = new_hi
                            a1 = a0
                            a2 = 0              // idx
                            r0 = 0
                            while a2 <u MODEL_MAX do
                                addr_stack @t0, frame.live_used
                                t1 = mem8[t0 + a2]
                                if t1 ~= 0 then
                                    t0 = a2
                                    t1 = gt.GpuBuffer.SIZE
                                    t0 *= t1
                                    addr_stack @t1, frame.live_bufs
                                    t0 += t1
                                    a3 = mem64[t0 + gt.GpuBuffer.offset]
                                    t1 = mem64[t0 + gt.GpuBuffer.size]
                                    t1 += a3        // existing_hi
                                    if a1 <u t1 then
                                        if a3 <u a5 then
                                            a2 = a1
                                            a0 = s_ctx
                                            addr.near @a1, err_overlap
                                            invoke fc.set_fail
                                            break
                                        end
                                    end
                                end
                                a2 += 1
                            end
                            if r0 ~= 0 then
                                break
                            end

                            addr_stack @t0, frame.live_used
                            t1 = mem64[stack + frame.f_slot]
                            a2 = 1
                            mem8[t0 + t1] = a2

                            // Test buf_slice OOB rejection on this live buffer
                            a4 = mem64[stack + frame.f_bptr]
                            a1 = mem64[a4 + gt.GpuBuffer.size]
                            addr_stack @t0, frame.buf2
                            mem64[s_fr + fc.AbiFrame.in_x0] = a4
                            mem64[s_fr + fc.AbiFrame.in_x1] = a1
                            t1 = 1
                            mem64[s_fr + fc.AbiFrame.in_x2] = t1
                            mem64[s_fr + fc.AbiFrame.in_x3] = t0
                            a0 = s_ctx
                            addr.near @a1, gmem.buf_slice
                            invoke fc.call_target
                            if r0 ~= 0 then
                                break
                            end
                            t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                            if t0 == 0 then
                                a0 = s_ctx
                                addr.near @a1, err_neg
                                a2 = s_step
                                a3 = 3
                                invoke fc.set_fail
                                break
                            end
                            r0 = 0
                        end
                    else
                        t1 = 1
                    end

                    if t1 ~= 0 then
                        // Free a random live slot
                        a0 = s_ctx
                        a1 = 0
                        a2 = MODEL_MAX - 1
                        invoke fc.prng_range
                        a2 = r0                 // slot
                        a3 = 0                  // tried
                        addr_stack @t0, frame.live_used
                        while a3 <u MODEL_MAX do
                            t1 = mem8[t0 + a2]
                            if t1 ~= 0 then
                                break
                            end
                            a2 += 1
                            a2 &= MODEL_MAX - 1
                            a3 += 1
                        end
                        if a3 <u MODEL_MAX then
                            t1 = 0
                            mem8[t0 + a2] = t1
                            mem64[stack + frame.f_slot] = a2
                            t0 = a2
                            t1 = gt.GpuBuffer.SIZE
                            t0 *= t1
                            addr_stack @t1, frame.live_bufs
                            t0 += t1
                            mem64[stack + frame.f_bptr] = t0
                            addr_stack @t1, frame.pool
                            mem64[s_fr + fc.AbiFrame.in_x0] = t1
                            mem64[s_fr + fc.AbiFrame.in_x1] = t0
                            a0 = s_ctx
                            addr.near @a1, gmem.pool_free
                            invoke fc.call_target
                            if r0 ~= 0 then
                                break
                            end
                            t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                            if t0 ~= 0 then
                                a0 = s_ctx
                                addr.near @a1, err_free
                                a2 = mem64[stack + frame.f_slot]
                                a3 = t0
                                invoke fc.set_fail
                                break
                            end

                            // Immediately double-free the SAME buffer -> MUST return non-zero!
                            addr_stack @t1, frame.pool
                            t0 = mem64[stack + frame.f_bptr]
                            mem64[s_fr + fc.AbiFrame.in_x0] = t1
                            mem64[s_fr + fc.AbiFrame.in_x1] = t0
                            a0 = s_ctx
                            addr.near @a1, gmem.pool_free
                            invoke fc.call_target
                            if r0 ~= 0 then
                                break
                            end
                            t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                            if t0 == 0 then
                                a0 = s_ctx
                                addr.near @a1, err_dblfree
                                a2 = mem64[stack + frame.f_slot]
                                a3 = 0
                                invoke fc.set_fail
                                break
                            end
                        end
                        r0 = 0
                    end
                end
                if r0 ~= 0 then
                    break
                end

                // ---- Drain all remaining live allocations -> MUST coalesce 100% back to 1 block! ----
                s_step = 0
                r0 = 0
                while s_step <u MODEL_MAX do
                    addr_stack @t0, frame.live_used
                    t1 = mem8[t0 + s_step]
                    if t1 ~= 0 then
                        a2 = 0
                        mem8[t0 + s_step] = a2
                        t0 = s_step
                        t1 = gt.GpuBuffer.SIZE
                        t0 *= t1
                        addr_stack @t1, frame.live_bufs
                        t0 += t1
                        addr_stack @t1, frame.pool
                        mem64[s_fr + fc.AbiFrame.in_x0] = t1
                        mem64[s_fr + fc.AbiFrame.in_x1] = t0
                        a0 = s_ctx
                        addr.near @a1, gmem.pool_free
                        invoke fc.call_target
                        if r0 ~= 0 then
                            break
                        end
                        t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                        if t0 ~= 0 then
                            a0 = s_ctx
                            addr.near @a1, err_free
                            a2 = s_step
                            a3 = t0
                            invoke fc.set_fail
                            break
                        end
                        r0 = 0
                    end
                    s_step += 1
                end
                if r0 ~= 0 then
                    break
                end

                // Inspect pool.count == 1 && blocks[0] == {offset=0, size=65536, state=FREE(0)}
                addr_stack @t0, frame.pool
                t1 = mem32[t0 + gt.GpuPool.count]
                if t1 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_coalesce
                    a2 = t1
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                t0 = mem64[t0 + gt.GpuPool.blocks]
                a2 = mem64[t0 + gt.GpuPoolBlock.offset]
                a3 = mem64[t0 + gt.GpuPoolBlock.size]
                a4 = mem32[t0 + gt.GpuPoolBlock.state]
                if a2 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_coalesce
                    a3 = 1
                    invoke fc.set_fail
                    break
                end
                movi @t0, 65536
                if a3 ~= t0 then
                    a0 = s_ctx
                    addr.near @a1, err_coalesce
                    a2 = a3
                    a3 = 2
                    invoke fc.set_fail
                    break
                end
                if a4 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_coalesce
                    a2 = a4
                    a3 = 3
                    invoke fc.set_fail
                    break
                end

                // Check GpuArena alloc + reset + high_water invariant
                addr_stack @t0, frame.arena
                addr_stack @t1, frame.slab
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, gmem.arena_init
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_arena
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                addr_stack @t0, frame.arena
                addr_stack @t1, frame.buf
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                a2 = 256
                mem64[s_fr + fc.AbiFrame.in_x1] = a2
                a2 = 128
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                a2 = 0
                mem64[s_fr + fc.AbiFrame.in_x3] = a2
                mem64[s_fr + fc.AbiFrame.in_x4] = t1
                a0 = s_ctx
                addr.near @a1, gmem.arena_alloc
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_arena
                    a2 = s_op
                    a3 = 1
                    invoke fc.set_fail
                    break
                end

                addr_stack @t0, frame.arena
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                a0 = s_ctx
                addr.near @a1, gmem.arena_reset
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                addr_stack @t0, frame.arena
                a2 = mem64[t0 + gt.GpuArena.cursor]
                a3 = mem64[t0 + gt.GpuArena.high_water]
                if a2 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_arena
                    a2 = s_op
                    a3 = 2
                    invoke fc.set_fail
                    break
                end
                if a3 <u 256 then
                    a0 = s_ctx
                    addr.near @a1, err_arena
                    a2 = s_op
                    a3 = 3
                    invoke fc.set_fail
                    break
                end

                a0 = s_ctx
                a1 = s_op
                invoke fc.mix
                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                r0 = 0
                break
            end
        end
        ret
    end

end
