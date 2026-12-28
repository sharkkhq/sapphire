// tools/sapphire_fuzz/t_gpu_ir.asm
// Fuzz target "gpu_ir" — fuzzes std/gpu/adreno/ir3.hydro, std/gpu/spirv.hydro, and std/gpu/amd/rdna.hydro
// with both structure-aware ShaderIr programs (compute ALU, f32/SFU, if/else, LDS/barrier)
// AND mutated/random ShaderIr streams under PROT_NONE guard pages.
// Runs a portable Khronos SPIR-V 1.0 structural/framing/merge-CFG validator on every
// accepted SPIR-V binary, and verifies ir3/rdna alignment, unit counts, and tight-cap rejection.

import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/adreno/ir3.hydro" as ir3
import "std/gpu/spirv.hydro" as gspv
import "std/gpu/amd/rdna.hydro" as rdna
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

err_ir3_valid:  byte "gpu_ir: valid compute ShaderIr rejected by ir3.lower", 0
err_spv_valid:  byte "gpu_ir: valid compute ShaderIr rejected by gspv.lower", 0
err_rdna_valid: byte "gpu_ir: valid compute ShaderIr rejected by rdna.lower", 0
err_ir3_inv:    byte "gpu_ir: ir3 ShaderArtifact violated alignment/register/unit bounds", 0
err_rdna_inv:   byte "gpu_ir: rdna ShaderArtifact violated 256B alignment/register/unit bounds", 0
err_spv_hdr:    byte "gpu_ir: SPIR-V 1.0 header magic/version/bound/schema invalid", 0
err_spv_frame:  byte "gpu_ir: SPIR-V 1.0 instruction word-count framing or merge-CFG invalid", 0
err_cap:        byte "gpu_ir: tight output capacity accepted instead of failing cleanly", 0

// Portable SPIR-V 1.0 structural & merge-CFG validator:
// validate_spirv(arg0=words_u32*, arg1=nwords) -> ret0=1 valid / 0 invalid
align 4
validate_spirv:
    do
        let words @ abi.arg0, nwords @ abi.arg1, pos @ abi.arg2, id_bnd @ abi.arg3
        let in_fn @ abi.arg4, in_blk @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let s_merge @ abi.s0, s_wc @ abi.s1, s_op @ abi.s2, s_nx @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            t1 = 0
            while words == words do
                if nwords <u 5 then
                    break
                end
                t0 = mem32[words + 0]
                movi @t1, 0x07230203            // SPIR-V magic
                if t0 ~= t1 then
                    t1 = 0
                    break
                end
                t0 = mem32[words + 4]
                movi @t1, 0x00010000            // SPIR-V 1.0
                if t0 ~= t1 then
                    t1 = 0
                    break
                end
                id_bnd = mem32[words + 12]
                if id_bnd <u 2 then
                    t1 = 0
                    break
                end
                t0 = mem32[words + 16]          // schema must be 0
                if t0 ~= 0 then
                    t1 = 0
                    break
                end

                pos = 5
                in_fn = 0
                in_blk = 0
                s_merge = 0
                t1 = 1                          // ok flag
                while pos <u nwords do
                    t0 = mem32[words + pos * 4]
                    s_wc = t0
                    s_wc >>= 16
                    s_op = t0
                    s_op &= 0xffff
                    if s_wc == 0 then
                        t1 = 0
                        break
                    end
                    s_nx = pos
                    s_nx += s_wc
                    if s_nx >u nwords then
                        t1 = 0
                        break
                    end

                    // If previous was OpLoopMerge(246) or OpSelectionMerge(247),
                    // THIS instruction MUST be OpBranch(249) or OpBranchConditional(250)!
                    if s_merge ~= 0 then
                        s_merge = 0
                        if s_op ~= 249 then
                            if s_op ~= 250 then
                                t1 = 0
                                break
                            end
                        end
                    end

                    if s_op == 54 then
                        // OpFunction
                        if in_fn ~= 0 then
                            t1 = 0
                            break
                        end
                        in_fn = 1
                    else
                        if s_op == 56 then
                            // OpFunctionEnd
                            if in_fn == 0 then
                                t1 = 0
                                break
                            end
                            if in_blk ~= 0 then
                                t1 = 0
                                break
                            end
                            in_fn = 0
                        else
                            if s_op == 248 then
                                // OpLabel
                                if in_fn == 0 then
                                    t1 = 0
                                    break
                                end
                                if in_blk ~= 0 then
                                    t1 = 0
                                    break
                                end
                                if s_wc ~= 2 then
                                    t1 = 0
                                    break
                                end
                                t0 = pos
                                t0 += 1
                                t0 = mem32[words + t0 * 4]
                                if t0 >=u id_bnd then
                                    t1 = 0
                                    break
                                end
                                in_blk = 1
                            else
                                if s_op == 246 then
                                    if in_blk == 0 then
                                        t1 = 0
                                        break
                                    end
                                    s_merge = 1
                                else
                                    if s_op == 247 then
                                        if in_blk == 0 then
                                            t1 = 0
                                            break
                                        end
                                        s_merge = 1
                                    else
                                        if s_op == 249 then
                                            if in_blk == 0 then
                                                t1 = 0
                                                break
                                            end
                                            in_blk = 0
                                        else
                                            if s_op == 250 then
                                                if in_blk == 0 then
                                                    t1 = 0
                                                    break
                                                end
                                                in_blk = 0
                                            else
                                                if s_op == 253 then
                                                    if in_blk == 0 then
                                                        t1 = 0
                                                        break
                                                    end
                                                    in_blk = 0
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    pos = s_nx
                end
                if t1 == 0 then
                    break
                end
                if in_fn ~= 0 then
                    t1 = 0
                    break
                end
                if in_blk ~= 0 then
                    t1 = 0
                    break
                end
                if s_merge ~= 0 then
                    t1 = 0
                    break
                end
                t1 = 1
                break
            end
            r0 = t1
        end
        ret
    end

// Helper to append one ShaderIrOp:
// emit_ir_op(arg0=ops*, arg1=idx, arg2=op|(dst<<8)|(s0<<16)|(s1<<24), arg3=imm32) -> ret0=idx+1
align 4
emit_ir_op:
    do
        let ops @ abi.arg0, idx @ abi.arg1, hdr @ abi.arg2, imm @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        t0 = idx
        t0 <<= 3
        t0 += ops
        mem32[t0 + 0] = hdr:32
        mem32[t0 + 4] = imm:32
        r0 = idx
        r0 += 1
        ret
    end

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_ops @ abi.s3, s_cnt @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir: u8[40], art: u8[32], f_has_sh: u64, f_n: u64, f_kind: u64, f_dst: u64, f_s0: u64, f_out: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]
            s_ops = mem64[s_ctx + fc.FuzzCtx.scratch_buf]

            while a0 == a0 do
                // ---- 1. Generate a guaranteed-valid random structured compute ShaderIr ----
                s_cnt = 0

                // Optional shared memory declaration (256 bytes)
                a0 = s_ctx
                a1 = 50
                invoke fc.prng_pct
                mem64[stack + frame.f_has_sh] = r0
                if r0 ~= 0 then
                    a0 = s_ops
                    a1 = s_cnt
                    a2 = shir.SH_OP_SHARED_BYTES
                    a3 = 256
                    invoke emit_ir_op
                    s_cnt = r0
                end

                // v0 = global_id.x
                a0 = s_ops
                a1 = s_cnt
                movi @a2, shir.SH_OP_MOV_SYS | (shir.SH_SYS_GLOBAL_ID_X << 16)
                a3 = 0
                invoke emit_ir_op
                s_cnt = r0

                // v1..v5 = MOV_IMM random
                t0 = 1
                mem64[stack + frame.f_n] = t0
                while a0 == a0 do
                    t0 = mem64[stack + frame.f_n]
                    if t0 >=u 6 then
                        break
                    end
                    a0 = s_ctx
                    invoke fc.prng_u64
                    a3 = r0
                    t0 = mem64[stack + frame.f_n]
                    a2 = t0
                    a2 <<= 8
                    a2 |= shir.SH_OP_MOV_IMM
                    a0 = s_ops
                    a1 = s_cnt
                    invoke emit_ir_op
                    s_cnt = r0
                    t0 = mem64[stack + frame.f_n]
                    t0 += 1
                    mem64[stack + frame.f_n] = t0
                end

                // Emit 4..18 random ALU / f32 / SFU ops on v1..v5
                a0 = s_ctx
                a1 = 4
                a2 = 18
                invoke fc.prng_range
                mem64[stack + frame.f_n] = r0
                while a0 == a0 do
                    t0 = mem64[stack + frame.f_n]
                    if t0 == 0 then
                        break
                    end
                    t0 -= 1
                    mem64[stack + frame.f_n] = t0

                    a0 = s_ctx
                    a1 = 0
                    a2 = 13
                    invoke fc.prng_range
                    mem64[stack + frame.f_kind] = r0
                    a0 = s_ctx
                    a1 = 1
                    a2 = 5
                    invoke fc.prng_range
                    mem64[stack + frame.f_dst] = r0
                    a0 = s_ctx
                    a1 = 0
                    a2 = 5
                    invoke fc.prng_range
                    mem64[stack + frame.f_s0] = r0
                    a0 = s_ctx
                    a1 = 0
                    a2 = 5
                    invoke fc.prng_range
                    // r0 = s1
                    t0 = mem64[stack + frame.f_kind]
                    a3 = 0
                    a2 = shir.SH_OP_ADD_U32
                    if t0 == 1 then
                        a2 = shir.SH_OP_SUB_U32
                    end
                    if t0 == 2 then
                        a2 = shir.SH_OP_MUL_U32
                    end
                    if t0 == 3 then
                        a2 = shir.SH_OP_XOR_U32
                    end
                    if t0 == 4 then
                        a2 = shir.SH_OP_FADD
                    end
                    if t0 == 5 then
                        a2 = shir.SH_OP_FMUL
                    end
                    if t0 == 6 then
                        a2 = shir.SH_OP_FMIN
                    end
                    if t0 == 7 then
                        a2 = shir.SH_OP_FMAX
                    end
                    if t0 == 8 then
                        a2 = shir.SH_OP_FABS
                    end
                    if t0 == 9 then
                        a2 = shir.SH_OP_FRCP
                    end
                    if t0 == 10 then
                        a2 = shir.SH_OP_U32_TO_F32
                    end
                    if t0 == 11 then
                        a2 = shir.SH_OP_F32_TO_U32
                    end
                    if t0 == 12 then
                        a2 = shir.SH_OP_SHL_U32_IMM
                        a3 = 3
                    end
                    if t0 == 13 then
                        a2 = shir.SH_OP_FMA
                        a3 = 2
                    end
                    t1 = mem64[stack + frame.f_dst]
                    t1 <<= 8
                    a2 |= t1
                    t1 = mem64[stack + frame.f_s0]
                    t1 <<= 16
                    a2 |= t1
                    t1 = r0
                    t1 <<= 24
                    a2 |= t1
                    a0 = s_ops
                    a1 = s_cnt
                    invoke emit_ir_op
                    s_cnt = r0
                end

                // Emit structured if / else / endif block 50% of the time
                a0 = s_ctx
                a1 = 50
                invoke fc.prng_pct
                if r0 ~= 0 then
                    a0 = s_ops
                    a1 = s_cnt
                    movi @a2, shir.SH_OP_IF | (0 << 8) | (0 << 16) | (1 << 24)
                    a3 = 2
                    invoke emit_ir_op
                    s_cnt = r0

                    a0 = s_ops
                    a1 = s_cnt
                    movi @a2, shir.SH_OP_ADD_U32 | (2 << 8) | (2 << 16) | (3 << 24)
                    a3 = 0
                    invoke emit_ir_op
                    s_cnt = r0

                    a0 = s_ops
                    a1 = s_cnt
                    a2 = shir.SH_OP_ELSE
                    a3 = 0
                    invoke emit_ir_op
                    s_cnt = r0

                    a0 = s_ops
                    a1 = s_cnt
                    movi @a2, shir.SH_OP_XOR_U32 | (2 << 8) | (2 << 16) | (4 << 24)
                    a3 = 0
                    invoke emit_ir_op
                    s_cnt = r0

                    a0 = s_ops
                    a1 = s_cnt
                    a2 = shir.SH_OP_ENDIF
                    a3 = 0
                    invoke emit_ir_op
                    s_cnt = r0
                end

                // If shared memory enabled, exercise STORE_SHARED + BARRIER + LOAD_SHARED
                t0 = mem64[stack + frame.f_has_sh]
                if t0 ~= 0 then
                    a0 = s_ops
                    a1 = s_cnt
                    movi @a2, shir.SH_OP_STORE_SHARED_U32 | (0 << 8) | (1 << 16) | (2 << 24)
                    a3 = 0
                    invoke emit_ir_op
                    s_cnt = r0

                    a0 = s_ops
                    a1 = s_cnt
                    a2 = shir.SH_OP_BARRIER
                    a3 = 0
                    invoke emit_ir_op
                    s_cnt = r0

                    a0 = s_ops
                    a1 = s_cnt
                    movi @a2, shir.SH_OP_LOAD_SHARED_U32 | (2 << 8) | (1 << 16) | (0 << 24)
                    a3 = 0
                    invoke emit_ir_op
                    s_cnt = r0
                end

                // STORE_U32 buf0[v0] = v2; END
                a0 = s_ops
                a1 = s_cnt
                movi @a2, shir.SH_OP_STORE_U32 | (0 << 8) | (0 << 16) | (2 << 24)
                a3 = 0
                invoke emit_ir_op
                s_cnt = r0

                a0 = s_ops
                a1 = s_cnt
                a2 = shir.SH_OP_END
                a3 = 0
                invoke emit_ir_op
                s_cnt = r0

                // Place ShaderIrOp[] right-aligned against in0 guard page!
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = s_ops
                a2 = s_cnt
                a2 <<= 3
                invoke fc.guard_place_bytes
                addr_stack @t0, frame.ir
                mem64[t0 + shir.ShaderIr.ops] = r0
                mem64[t0 + shir.ShaderIr.count] = s_cnt
                mem64[t0 + shir.ShaderIr.cap] = s_cnt
                t1 = 8
                mem32[t0 + shir.ShaderIr.local_x] = t1:32
                mem32[t0 + shir.ShaderIr.local_y] = t1:32
                t1 = 1
                mem32[t0 + shir.ShaderIr.local_z] = t1:32
                mem32[t0 + shir.ShaderIr.num_bufs] = t1:32

                // 1a. Lower to Adreno A7xx ir3 into guarded out0 (cap 2048 qwords = 16 KiB)
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 2048 * 8
                a2 = 8
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 2048
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, ir3.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_ir3_valid
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                addr_stack @a2, frame.art
                t0 = mem64[a2 + shir.ShaderArtifact.code_bytes]
                if t0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_ir3_inv
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                t1 = t0
                t1 &= 127
                if t1 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_ir3_inv
                    a2 = s_op
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t1 = mem32[a2 + shir.ShaderArtifact.instr_units]
                t0 >>= 7
                if t1 ~= t0 then
                    a0 = s_ctx
                    addr.near @a1, err_ir3_inv
                    a2 = t1
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t1 = mem32[a2 + shir.ShaderArtifact.full_regs]
                if t1 >u 48 then
                    a0 = s_ctx
                    addr.near @a1, err_ir3_inv
                    a2 = t1
                    a3 = 48
                    invoke fc.set_fail
                    break
                end

                // 1b. Lower the SAME ShaderIr to SPIR-V 1.0 -> run SPIR-V validator!
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 4096 * 4
                a2 = 4
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_out] = r0
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 4096
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, gspv.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_spv_valid
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                addr_stack @a2, frame.art
                t0 = mem64[a2 + shir.ShaderArtifact.code_bytes]
                t1 = t0
                t1 &= 3
                if t1 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_spv_hdr
                    a2 = s_op
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                a0 = mem64[stack + frame.f_out]
                a1 = t0
                a1 >>= 2
                invoke validate_spirv
                if r0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_spv_frame
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                a0 = s_ctx
                addr_stack @t0, frame.art
                a1 = mem64[t0 + shir.ShaderArtifact.code_bytes]
                invoke fc.mix

                // 1b2. Lower the SAME ShaderIr to AMD RDNA 2 under PROT_NONE guard!
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 4096 * 4
                a2 = 4
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 4096
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, rdna.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_rdna_valid
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                addr_stack @a2, frame.art
                t0 = mem64[a2 + shir.ShaderArtifact.code_bytes]
                if t0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_rdna_inv
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                t1 = t0
                t1 &= 255
                if t1 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_rdna_inv
                    a2 = s_op
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t1 = mem32[a2 + shir.ShaderArtifact.instr_units]
                t0 >>= 2
                if t1 ~= t0 then
                    a0 = s_ctx
                    addr.near @a1, err_rdna_inv
                    a2 = t1
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t1 = mem32[a2 + shir.ShaderArtifact.full_regs]
                if t1 >u 40 then
                    a0 = s_ctx
                    addr.near @a1, err_rdna_inv
                    a2 = t1
                    a3 = 40
                    invoke fc.set_fail
                    break
                end
                a0 = s_ctx
                a1 = mem64[a2 + shir.ShaderArtifact.code_bytes]
                invoke fc.mix

                // 1c. Tight capacity test: cap = 4 words MUST fail cleanly without touching guard page!
                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = 32
                a2 = 8
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 4
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, ir3.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_cap
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = 16
                a2 = 4
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 4
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, gspv.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_cap
                    a2 = s_op
                    a3 = 1
                    invoke fc.set_fail
                    break
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = 16
                a2 = 4
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 4
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, rdna.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_cap
                    a2 = s_op
                    a3 = 2
                    invoke fc.set_fail
                    break
                end

                // ---- 2. Mutated OR raw random ShaderIr stream under PROT_NONE ----
                a0 = s_ctx
                a1 = 35
                invoke fc.prng_pct
                if r0 ~= 0 then
                    a0 = s_ctx
                    a1 = 1
                    a2 = 48
                    invoke fc.prng_range
                    s_cnt = r0
                    a0 = s_ctx
                    a1 = s_ops
                    a2 = s_cnt
                    a2 <<= 3
                    invoke fc.prng_fill_bytes
                else
                    a0 = s_ctx
                    a1 = s_ops
                    a2 = s_cnt
                    a2 <<= 3
                    a3 = 2048
                    a4 = 6
                    invoke fc.mutate_bytes
                    s_cnt = r0
                    s_cnt >>= 3
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = s_ops
                a2 = s_cnt
                a2 <<= 3
                invoke fc.guard_place_bytes
                addr_stack @t0, frame.ir
                mem64[t0 + shir.ShaderIr.ops] = r0
                mem64[t0 + shir.ShaderIr.count] = s_cnt
                mem64[t0 + shir.ShaderIr.cap] = s_cnt

                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 2048 * 8
                a2 = 8
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 2048
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, ir3.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    addr_stack @t0, frame.art
                    t1 = mem64[t0 + shir.ShaderArtifact.code_bytes]
                    t1 &= 127
                    if t1 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_ir3_inv
                        a2 = s_op
                        a3 = 1
                        invoke fc.set_fail
                        break
                    end
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 4096 * 4
                a2 = 4
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_out] = r0
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 4096
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, gspv.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    addr_stack @t0, frame.art
                    a1 = mem64[t0 + shir.ShaderArtifact.code_bytes]
                    a1 >>= 2
                    a0 = mem64[stack + frame.f_out]
                    invoke validate_spirv
                    if r0 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_spv_frame
                        a2 = s_op
                        a3 = 1
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 4096 * 4
                a2 = 4
                invoke fc.guard_place_aligned
                addr_stack @t0, frame.ir
                addr_stack @t1, frame.art
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = r0
                a2 = 4096
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, rdna.lower
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    addr_stack @t0, frame.art
                    t1 = mem64[t0 + shir.ShaderArtifact.code_bytes]
                    if t1 == 0 then
                        a0 = s_ctx
                        addr.near @a1, err_rdna_inv
                        a2 = s_op
                        a3 = 1
                        invoke fc.set_fail
                        break
                    end
                    t1 &= 255
                    if t1 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_rdna_inv
                        a2 = s_op
                        a3 = 2
                        invoke fc.set_fail
                        break
                    end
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
