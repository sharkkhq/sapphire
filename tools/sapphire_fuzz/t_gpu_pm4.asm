// tools/sapphire_fuzz/t_gpu_pm4.asm
// Fuzz target "gpu_pm4" — fuzzes std/gpu/adreno/pm4.hydro and std/gpu/adreno/gfx.hydro (AArch64-only):
//   1. Randomized valid GfxDrawDesc (indexed & non-indexed, depth enabled/disabled, cull 0..2,
//      branchstack, const uploads) -> gfx.emit_draw MUST succeed, and EVERY emitted PM4 packet
//      is verified by a PM4 Type-4 / Type-7 odd-parity header & framing decoder!
//   2. Atomic rollback check: on tight capacity (0..exact-1), gfx.emit_draw MUST return 0 and
//      leave Pm4Stream.dwords completely unchanged (zero partial writes, zero guard-page faults).
//   3. Mutated GfxDrawDesc (corrupt alignment, pitch, reg counts, cull_mode) -> if rejected,
//      dwords MUST be untouched; if accepted, PM4 decoder MUST still validate every packet!

if_arch aarch64

import "std/gpu/adreno/pm4.hydro" as pm4
import "std/gpu/adreno/gfx.hydro" as gfx
import "core.asm" as fc

region text, align=16

err_valid:    byte "gpu_pm4: valid GfxDrawDesc failed gfx.emit_draw", 0
err_decode:   byte "gpu_pm4: PM4 packet parity or dword framing invalid!", 0
err_rollback: byte "gpu_pm4: failed gfx.emit_draw did NOT preserve Pm4Stream.dwords!", 0
err_cap:      byte "gpu_pm4: tight capacity accepted instead of rolling back", 0

// Helper: check_odd_parity(arg0 = val) -> ret0 = 1 if odd number of 1-bits, else 0
align 4
check_odd_parity:
    do
        let v @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
        r0 := v
        movi @t0, 0xffffffff
        r0 &= t0
        t0 = r0
        t0 >>= 16
        r0 ^= t0
        t0 = r0
        t0 >>= 8
        r0 ^= t0
        t0 = r0
        t0 >>= 4
        r0 ^= t0
        t0 = r0
        t0 >>= 2
        r0 ^= t0
        t0 = r0
        t0 >>= 1
        r0 ^= t0
        r0 &= 1
        ret
    end

// PM4 Type-4 / Type-7 packet decoder oracle:
// decode_pm4_stream(arg0=buf_u32*, arg1=ndwords) -> ret0=1 valid / 0 invalid
align 4
decode_pm4_stream:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        let s_buf @ abi.s0, s_n @ abi.s1, s_pos @ abi.s2, s_w @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_buf = a0
            s_n = a1
            s_pos = 0
            r0 = 0
            while s_buf == s_buf do
                if s_pos == s_n then
                    r0 = 1
                    break
                end
                if s_pos >u s_n then
                    r0 = 0
                    break
                end
                s_w = mem32[s_buf + s_pos * 4]
                t0 = s_w
                t0 >>= 28
                if t0 == 4 then
                    // Type-4: bits[7:0]=cnt (bit 7 parity), bits[27:8]=reg (bit 27 parity)
                    a0 = s_w
                    a0 &= 0xff
                    invoke check_odd_parity
                    if r0 ~= 1 then
                        r0 = 0
                        break
                    end
                    a0 = s_w
                    a0 >>= 8
                    movi @t0, 0xfffff
                    a0 &= t0
                    invoke check_odd_parity
                    if r0 ~= 1 then
                        r0 = 0
                        break
                    end
                    t0 = s_w
                    t0 &= 0x7f
                    s_pos += 1
                    s_pos += t0
                else
                    if t0 == 7 then
                        // Type-7: bits[15:0]=cnt, bits[23:16]=opcode, bits[27:24]=0
                        t0 = s_w
                        t0 >>= 24
                        t0 &= 0xf
                        if t0 ~= 0 then
                            r0 = 0
                            break
                        end
                        a0 = s_w
                        a0 &= 0xffff
                        invoke check_odd_parity
                        if r0 ~= 1 then
                            r0 = 0
                            break
                        end
                        a0 = s_w
                        a0 >>= 16
                        a0 &= 0xff
                        invoke check_odd_parity
                        if r0 ~= 1 then
                            r0 = 0
                            break
                        end
                        t0 = s_w
                        t0 &= 0x7fff
                        s_pos += 1
                        s_pos += t0
                    else
                        r0 = 0
                        break
                    end
                end
            end
        end
        ret
    end

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_out @ abi.s3, s_dw @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: u8[24], desc: u8[128], consts: u32[64], f_w: u64, f_tcap: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

            while a0 == a0 do
                // ---- 1. Build a randomized valid GfxDrawDesc ----
                addr_stack @a0, frame.desc
                t0 = 0
                t1 = 0
                while t0 <u gfx.GfxDrawDesc.SIZE do
                    mem64[a0 + t0] = t1
                    t0 += 8
                end

                // Width & height in {64, 128, 256, 512}
                a0 = s_ctx
                a1 = 0
                a2 = 3
                invoke fc.prng_range
                t0 = 64
                if_arch aarch64
                    lsl @t0, @t0, @r0
                elseif_arch x86_64
                    mov rcx, @r0
                    shl @t0, cl
                end
                mem64[stack + frame.f_w] = t0
                a0 = s_ctx
                a1 = 0
                a2 = 3
                invoke fc.prng_range
                t1 = 64
                if_arch aarch64
                    lsl @t1, @t1, @r0
                elseif_arch x86_64
                    mov rcx, @r0
                    shl @t1, cl
                end

                addr_stack @a2, frame.desc
                movi @t0, 0x10000
                mem64[a2 + gfx.GfxDrawDesc.color_gpu_va] = t0
                t0 = mem64[stack + frame.f_w]
                mem32[a2 + gfx.GfxDrawDesc.width] = t0:32
                mem32[a2 + gfx.GfxDrawDesc.height] = t1:32
                t0 <<= 2
                mem32[a2 + gfx.GfxDrawDesc.color_pitch] = t0:32

                // Enable TILE6_3 depth 50% of the time
                a0 = s_ctx
                a1 = 50
                invoke fc.prng_pct
                if r0 ~= 0 then
                    addr_stack @a2, frame.desc
                    movi @t0, 0x80000
                    mem64[a2 + gfx.GfxDrawDesc.depth_gpu_va] = t0
                    t0 = mem64[stack + frame.f_w]
                    t0 <<= 2
                    mem32[a2 + gfx.GfxDrawDesc.depth_pitch] = t0:32
                end

                addr_stack @a2, frame.desc
                movi @t0, 0x2000
                mem64[a2 + gfx.GfxDrawDesc.vs_gpu_va] = t0
                t0 = 2
                mem32[a2 + gfx.GfxDrawDesc.vs_instrlen] = t0:32
                movi @t0, 6 | (4 << 16)
                mem32[a2 + gfx.GfxDrawDesc.vs_full_regs] = t0:32
                t0 = 4
                mem32[a2 + gfx.GfxDrawDesc.vs_const_vec4s] = t0:32
                mem32[a2 + gfx.GfxDrawDesc.vs_const_upload_vec4s] = t0:32
                addr_stack @t0, frame.consts
                mem64[a2 + gfx.GfxDrawDesc.vs_consts_ptr] = t0

                movi @t0, 0x3000
                mem64[a2 + gfx.GfxDrawDesc.fs_gpu_va] = t0
                t0 = 2
                mem32[a2 + gfx.GfxDrawDesc.fs_instrlen] = t0:32
                t0 = 4
                mem32[a2 + gfx.GfxDrawDesc.fs_full_regs] = t0:32
                mem32[a2 + gfx.GfxDrawDesc.fs_const_vec4s] = t0:32
                t0 = 0
                mem32[a2 + gfx.GfxDrawDesc.fs_const_upload_vec4s] = t0:32

                movi @t0, 0x4000
                mem64[a2 + gfx.GfxDrawDesc.vb_gpu_va] = t0
                t0 = 1024
                mem32[a2 + gfx.GfxDrawDesc.vb_size] = t0:32
                t0 = 32
                mem32[a2 + gfx.GfxDrawDesc.vb_stride] = t0:32

                a0 = s_ctx
                a1 = 50
                invoke fc.prng_pct
                if r0 ~= 0 then
                    addr_stack @a2, frame.desc
                    movi @t0, 0x5000
                    mem64[a2 + gfx.GfxDrawDesc.ib_gpu_va] = t0
                end
                addr_stack @a2, frame.desc
                t0 = 36
                mem32[a2 + gfx.GfxDrawDesc.vertex_count] = t0:32
                a0 = s_ctx
                a1 = 0
                a2 = 2
                invoke fc.prng_range
                addr_stack @a2, frame.desc
                mem32[a2 + gfx.GfxDrawDesc.cull_mode] = r0:32

                // Emit into guarded out0 (cap 2048 dwords)
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 2048 * 4
                a2 = 4
                invoke fc.guard_place_aligned
                s_out = r0
                addr_stack @t0, frame.stream
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_out
                t1 = 2048
                mem64[s_fr + fc.AbiFrame.in_x2] = t1
                a0 = s_ctx
                addr.near @a1, pm4.init
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                addr_stack @t0, frame.stream
                addr_stack @t1, frame.desc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, gfx.emit_draw
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_valid
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // Decode EVERY PM4 packet in [0, dwords) with strict Type-4/Type-7 odd-parity oracle!
                addr_stack @t0, frame.stream
                s_dw = mem64[t0 + pm4.Pm4Stream.dwords]
                a0 = s_out
                a1 = s_dw
                invoke decode_pm4_stream
                if r0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_decode
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                a0 = s_ctx
                a1 = s_dw
                invoke fc.mix

                // ---- 2. Atomic rollback on tight capacity (cap in [3 .. dwords-1]) ----
                a0 = s_ctx
                a1 = 3
                a2 = s_dw
                a2 -= 1
                invoke fc.prng_range
                mem64[stack + frame.f_tcap] = r0
                a1 = r0
                a1 <<= 2
                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a2 = 4
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.stream
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                t1 = mem64[stack + frame.f_tcap]
                mem64[s_fr + fc.AbiFrame.in_x2] = t1
                a0 = s_ctx
                addr.near @a1, pm4.init
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                addr_stack @t0, frame.stream
                t1 = 2
                mem64[t0 + pm4.Pm4Stream.dwords] = t1
                addr_stack @t1, frame.desc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, gfx.emit_draw
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_cap
                    a2 = mem64[stack + frame.f_tcap]
                    a3 = s_dw
                    invoke fc.set_fail
                    break
                end
                addr_stack @t0, frame.stream
                t1 = mem64[t0 + pm4.Pm4Stream.dwords]
                if t1 ~= 2 then
                    a0 = s_ctx
                    addr.near @a1, err_rollback
                    a2 = s_op
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // ---- 3. Mutated GfxDrawDesc -> either atomic rollback (0) OR valid PM4 stream (1) ----
                a0 = s_ctx
                addr_stack @a1, frame.desc
                a2 = gfx.GfxDrawDesc.SIZE
                a3 = gfx.GfxDrawDesc.SIZE
                a4 = 3
                invoke fc.mutate_bytes
                addr_stack @a2, frame.desc
                addr_stack @t0, frame.consts
                mem64[a2 + gfx.GfxDrawDesc.vs_consts_ptr] = t0
                mem64[a2 + gfx.GfxDrawDesc.fs_consts_ptr] = t0
                t1 = mem32[a2 + gfx.GfxDrawDesc.vs_const_upload_vec4s]
                if t1 >u 16 then
                    t1 &= 15
                    mem32[a2 + gfx.GfxDrawDesc.vs_const_upload_vec4s] = t1:32
                end
                t1 = mem32[a2 + gfx.GfxDrawDesc.fs_const_upload_vec4s]
                if t1 >u 16 then
                    t1 &= 15
                    mem32[a2 + gfx.GfxDrawDesc.fs_const_upload_vec4s] = t1:32
                end

                addr_stack @t0, frame.stream
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_out
                t1 = 2048
                mem64[s_fr + fc.AbiFrame.in_x2] = t1
                a0 = s_ctx
                addr.near @a1, pm4.init
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                addr_stack @t0, frame.stream
                addr_stack @t1, frame.desc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, gfx.emit_draw
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 == 0 then
                    addr_stack @t0, frame.stream
                    t1 = mem64[t0 + pm4.Pm4Stream.dwords]
                    if t1 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_rollback
                        a2 = s_op
                        a3 = t1
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                else
                    addr_stack @t0, frame.stream
                    a1 = mem64[t0 + pm4.Pm4Stream.dwords]
                    a0 = s_out
                    invoke decode_pm4_stream
                    if r0 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_decode
                        a2 = s_op
                        a3 = 1
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
                end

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

end
