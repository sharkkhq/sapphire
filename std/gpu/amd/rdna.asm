// std/gpu/amd/rdna.asm — Layer 1: AMD RDNA 2 (GFX10.3 / gfx1030) & RDNA 3 (GFX11 / gfx1100) Wave32 ISA Lowering Backend
// Dependencies: Layer 1 (std/gpu/shader_ir.asm). Zero OS/kernel dependencies, 0 bytes on import.
//
// Lowers backend-agnostic compute/vertex/fragment ShaderIr into native 32/64-bit AMD RDNA 2/3 Wave32 machine code:
//   - v0..v2             : hardware local_id.x/y/z (TIDIG_COMP_CNT = 2)
//   - v4..v19 (or v4..v35): portable virtual registers v0..v15 (or v0..v31 when high vregs used)
//   - v20..v23 (or v36..v39): internal scratch VGPRs (64-bit global VA pair + temp)
//   - s0..s7             : 4x 64-bit buffer base VAs (buf0..buf3 via COMPUTE_USER_DATA_0..7)
//   - s8..s15            : 8x 32-bit scalar user uniforms (u0..u7 via COMPUTE_USER_DATA_8..15)
//   - s16..s18           : hardware wg_id.x/y/z (TGID_X/Y/Z_EN = 1, USER_SGPR = 16)
//   - s20..s35           : 16-deep Wave32 exec_lo control-flow save stack (zero memory spills)
//
// All instruction encodings are verified bit-for-bit against `llvm-mc -triple=amdgcn-amd-amdhsa -mcpu=gfx1030` and `-mcpu=gfx1100`.
// All routines are contract-verified by kyogre advise --contracts on both aapcs64 and sysv_x64.

import "../shader_ir.asm" as shir

// ---- Target Generations ----
RDNA_GEN_2       = 10           // GFX10.3 / gfx1030 (RDNA 2)
RDNA_GEN_3       = 11           // GFX11   / gfx1100 (RDNA 3)

// ---- Hardware Register & Code Layout Constants (GFX10.3 / GFX11 Wave32) ----
RDNA_V0_BASE     = 4            // portable v0..v95 -> hardware v4..v99
RDNA_SCR0_LO     = 20           // v20..v23 when max_vreg < 16 (total 24 VGPRs)
RDNA_SCR0_HI     = 36           // v36..v39 when max_vreg < 32 (total 40 VGPRs)
RDNA_SCR0_64     = 68           // v68..v71 when max_vreg < 64 (total 72 VGPRs)
RDNA_SCR0_96     = 100          // v100..v103 when max_vreg < 96 (total 104 VGPRs)
RDNA_SCR0_128    = 132          // v132..v135 when max_vreg < 128 (total 136 VGPRs, Wave32 = 8 waves/SIMD)
RDNA_VGPRS_LO    = 24
RDNA_VGPRS_HI    = 40
RDNA_SGPR_UNIF0  = 8            // s8..s15 = u0..u7
RDNA_SGPR_WGID_X = 16           // s16..s18 = wg_id.x/y/z
RDNA_SGPR_CF0    = 20           // s20..s35 = 16-deep exec_lo save stack
RDNA_SGPR_VCC_LO = 0x6a
RDNA_SGPR_EXEC_LO = 0x7e
RDNA_SRC_INV_2PI = 0xf8         // inline hardware f32 constant 1/(2*pi)
RDNA_SRC_LIT32   = 0xff
RDNA_SRC_INT0    = 0x80         // inline integer 0..64 -> 0x80..0xc0
RDNA_CODE_ALIGN_DW = 64         // 64 dwords = 256 bytes code alignment

// ---- Fixed SOPP / SOPK Encodings (GFX10.3 vs GFX11) ----
RDNA_S_NOP_0            = 0xbf800000
RDNA_S_ENDPGM           = 0xbf810000
RDNA3_S_ENDPGM          = 0xbfb00000
RDNA_S_BRANCH_BASE      = 0xbf820000
RDNA3_S_BRANCH_BASE     = 0xbfa00000
RDNA_S_CB_EXECZ_BASE    = 0xbf880000
RDNA3_S_CB_EXECZ_BASE   = 0xbfa50000
RDNA_S_BARRIER          = 0xbf8a0000
RDNA3_S_BARRIER         = 0xbfbd0000
RDNA_S_WAITCNT_ALL      = 0xbf8c0070  // s_waitcnt vmcnt(0) lgkmcnt(0)
RDNA3_S_WAITCNT_ALL     = 0xbf890007
RDNA_S_WAITCNT_VM0      = 0xbf8c3f70  // s_waitcnt vmcnt(0)
RDNA3_S_WAITCNT_VM0     = 0xbf8903f7
RDNA_S_WAITCNT_LGKM0    = 0xbf8cc07f  // s_waitcnt lgkmcnt(0)
RDNA3_S_WAITCNT_LGKM0   = 0xbf89fc07
RDNA_S_WAITCNT_VSCNT0   = 0xbbfd0000  // s_waitcnt_vscnt null, 0
RDNA3_S_WAITCNT_VSCNT0  = 0xbc7c0000

// ---- VOP1 Opcodes (bits 16:9, identical on GFX10.3 & GFX11) ----
RDNA_VOP1_MOV_B32     = 0x01
RDNA_VOP1_CVT_F32_I32 = 0x05
RDNA_VOP1_CVT_F32_U32 = 0x06
RDNA_VOP1_CVT_U32_F32 = 0x07
RDNA_VOP1_CVT_I32_F32 = 0x08
RDNA_VOP1_CVT_F32_F16 = 0x0b
RDNA_VOP1_FRACT_F32   = 0x20
RDNA_VOP1_FLOOR_F32   = 0x24
RDNA_VOP1_EXP_F32     = 0x25
RDNA_VOP1_LOG_F32     = 0x27
RDNA_VOP1_RCP_F32     = 0x2a
RDNA_VOP1_RSQ_F32     = 0x2e
RDNA_VOP1_SQRT_F32    = 0x33
RDNA_VOP1_SIN_F32     = 0x35
RDNA_VOP1_COS_F32     = 0x36

// ---- VOP2 Opcodes (bits 30:25) ----
RDNA_VOP2_CNDMASK_B32  = 0x01
RDNA_VOP2_ADD_F32      = 0x03
RDNA_VOP2_SUB_F32      = 0x04
RDNA_VOP2_SUBREV_F32   = 0x05       // vD = vsrc1 - src0 (for fsub_imm: vA - imm32!)
RDNA_VOP2_FMAMK_F32    = 0x2c       // vD = src0 * lit32 + vsrc1 (identical GFX10 & GFX11!)
RDNA_VOP2_FMAAK_F32    = 0x2d       // vD = src0 * vsrc1 + lit32 (identical GFX10 & GFX11!)
RDNA_VOP2_MUL_F32      = 0x08
RDNA_VOP2_MIN_F32      = 0x0f
RDNA_VOP2_MAX_F32      = 0x10
RDNA_VOP2_LSHRREV_B32  = 0x16
RDNA3_VOP2_LSHRREV_B32 = 0x19
RDNA_VOP2_LSHLREV_B32  = 0x1a
RDNA3_VOP2_LSHLREV_B32 = 0x18
RDNA_VOP2_AND_B32      = 0x1b
RDNA_VOP2_OR_B32       = 0x1c
RDNA_VOP2_XOR_B32      = 0x1d
RDNA_VOP2_ADD_NC_U32   = 0x25
RDNA_VOP2_SUB_NC_U32   = 0x26
RDNA_VOP2_CVT_PKRTZ_F16 = 0x2f

// ---- VOP3 Opcodes (bits 25:16) ----
RDNA_VOP3_ADD_CO_CI    = 0x128       // v_add_co_ci_u32_e64
RDNA3_VOP3_ADD_CO_CI   = 0x120
RDNA_VOP3_FMA_F32      = 0x14b       // v_fma_f32
RDNA3_VOP3_FMA_F32     = 0x213
RDNA_VOP3_MUL_LO_U32   = 0x169       // v_mul_lo_u32
RDNA3_VOP3_MUL_LO_U32  = 0x32c
RDNA_VOP3_ADD_CO_U32   = 0x30f       // v_add_co_u32
RDNA3_VOP3_ADD_CO_U32  = 0x300

// ---- Structured Control-Flow Frame Kinds ----
RDNA_CF_IF         = 1
RDNA_CF_IF_ELSE    = 2
RDNA_CF_WHILE_HDR  = 3
RDNA_CF_WHILE_COND = 4

// ---- Internal u32 Output Stream (48 bytes) ----
struct RdnaOut
    base:      u64
    count:     u64
    cap:       u64
    gen:       u64                  // RDNA_GEN_2 (10) or RDNA_GEN_3 (11)
    prov:      u64                  // optional shir.ShaderProvSink* (0 if none)
    cur_op:    u32                  // current ShaderIrOp index or SHPROV_NONE
    cur_flags: u32                  // current SHPROV_FLG_*
end
assert RdnaOut.SIZE == 48

// ============================================================================
// Machine-Checkable Contracts & Portable Implementation
// ============================================================================
if_abi none
else

contract rdna_push
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract rdna_push2
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract rdna_push_pair
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract rdna_reg_push
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract rdna_enc_vop1
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract rdna_enc_vop2
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract rdna_enc_vop3
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg1, abi.arg2, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract rdna_enc_vcmp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract rdna_inline_imm
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract rdna_emit_mov_imm
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract rdna_emit_buf_addr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract rdna_patch_branch
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract rdna_lower_shader_ir_prov
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end

contract rdna_lower_shader_ir_gen
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end

contract rdna_lower_shader_ir
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end

contract rdna3_lower_shader_ir
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// rdna_push(arg0=RdnaOut*, arg1=dword) -> ret0=1 ok / 0 overflow
rdna_push:
    do
        let out_p @ abi.arg0, dw @ abi.arg1
        let cnt @ abi.arg2, tmp @ abi.arg3, ptr @ abi.arg4, res @ abi.ret0
        cnt = mem64[out_p + RdnaOut.count]
        tmp = mem64[out_p + RdnaOut.cap]
        if cnt >=u tmp then
            res = 0
            ret
        end
        ptr = mem64[out_p + RdnaOut.base]
        mem32[ptr + cnt * 4] = dw:32
        cnt += 1
        mem64[out_p + RdnaOut.count] = cnt
        tmp = mem64[out_p + RdnaOut.prov]
        if tmp ~= 0 then
            ptr = mem64[tmp + shir.ShaderProvSink.rec_cnt]
            cnt = mem64[tmp + shir.ShaderProvSink.rec_cap]
            if ptr <u cnt then
                cnt = mem64[tmp + shir.ShaderProvSink.recs]
                if cnt ~= 0 then
                    ptr += 1
                    mem64[tmp + shir.ShaderProvSink.rec_cnt] = ptr
                    ptr -= 1
                    ptr <<= 4
                    cnt += ptr
                    tmp = mem64[out_p + RdnaOut.count]
                    tmp -= 1
                    tmp:32 <<= 2
                    mem32[cnt + shir.ShaderProvRec.byte_off] = tmp:32
                    ptr:32 = 4
                    mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
                    tmp = mem64[out_p + RdnaOut.cur_op]
                    mem64[cnt + shir.ShaderProvRec.ir_op_idx] = tmp
                end
            end
        end
        res = 1
        ret
    end

// rdna_push2(arg0=RdnaOut*, arg1=lo, arg2=hi) -> ret0=1 ok / 0 overflow
// Emits one 8-byte (2-dword) instruction.
rdna_push2:
    do
        let out_p @ abi.arg0, lo @ abi.arg1, hi @ abi.arg2
        let cnt @ abi.arg3, next_cnt @ abi.arg4, ptr @ abi.arg5, res @ abi.ret0
        cnt = mem64[out_p + RdnaOut.count]
        next_cnt = cnt
        next_cnt += 2
        ptr = mem64[out_p + RdnaOut.cap]
        if next_cnt >u ptr then
            res = 0
            ret
        end
        ptr = mem64[out_p + RdnaOut.base]
        mem32[ptr + cnt * 4] = lo:32
        cnt += 1
        mem32[ptr + cnt * 4] = hi:32
        mem64[out_p + RdnaOut.count] = next_cnt
        next_cnt = mem64[out_p + RdnaOut.prov]
        if next_cnt ~= 0 then
            ptr = mem64[next_cnt + shir.ShaderProvSink.rec_cnt]
            cnt = mem64[next_cnt + shir.ShaderProvSink.rec_cap]
            if ptr <u cnt then
                cnt = mem64[next_cnt + shir.ShaderProvSink.recs]
                if cnt ~= 0 then
                    ptr += 1
                    mem64[next_cnt + shir.ShaderProvSink.rec_cnt] = ptr
                    ptr -= 1
                    ptr <<= 4
                    cnt += ptr
                    next_cnt = mem64[out_p + RdnaOut.count]
                    next_cnt -= 2
                    next_cnt:32 <<= 2
                    mem32[cnt + shir.ShaderProvRec.byte_off] = next_cnt:32
                    ptr:32 = 8
                    mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
                    next_cnt = mem64[out_p + RdnaOut.cur_op]
                    mem64[cnt + shir.ShaderProvRec.ir_op_idx] = next_cnt
                end
            end
        end
        res = 1
        ret
    end

// rdna_push_pair(arg0=RdnaOut*, arg1=insn0, arg2=insn1) -> ret0=1 ok / 0 overflow
// Emits two consecutive 4-byte instructions with distinct provenance entries.
rdna_push_pair:
    do
        let out_p @ abi.arg0, insn0 @ abi.arg1, insn1 @ abi.arg2
        let cnt @ abi.arg3, next_cnt @ abi.arg4, ptr @ abi.arg5, res @ abi.ret0
        cnt = mem64[out_p + RdnaOut.count]
        next_cnt = cnt
        next_cnt += 2
        ptr = mem64[out_p + RdnaOut.cap]
        if next_cnt >u ptr then
            res = 0
            ret
        end
        ptr = mem64[out_p + RdnaOut.base]
        mem32[ptr + cnt * 4] = insn0:32
        cnt += 1
        mem32[ptr + cnt * 4] = insn1:32
        mem64[out_p + RdnaOut.count] = next_cnt
        next_cnt = mem64[out_p + RdnaOut.prov]
        if next_cnt ~= 0 then
            ptr = mem64[next_cnt + shir.ShaderProvSink.rec_cnt]
            cnt = ptr
            cnt += 2
            ptr = mem64[next_cnt + shir.ShaderProvSink.rec_cap]
            if cnt <=u ptr then
                ptr = mem64[next_cnt + shir.ShaderProvSink.recs]
                if ptr ~= 0 then
                    mem64[next_cnt + shir.ShaderProvSink.rec_cnt] = cnt
                    cnt -= 2
                    cnt <<= 4
                    cnt += ptr
                    next_cnt = mem64[out_p + RdnaOut.count]
                    next_cnt -= 2
                    next_cnt:32 <<= 2
                    ptr:32 = 4
                    mem32[cnt + shir.ShaderProvRec.byte_off] = next_cnt:32
                    mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
                    next_cnt:32 += 4
                    mem32[cnt + 16 + shir.ShaderProvRec.byte_off] = next_cnt:32
                    mem32[cnt + 16 + shir.ShaderProvRec.byte_len] = ptr:32
                    next_cnt = mem64[out_p + RdnaOut.cur_op]
                    mem64[cnt + shir.ShaderProvRec.ir_op_idx] = next_cnt
                    mem64[cnt + 16 + shir.ShaderProvRec.ir_op_idx] = next_cnt
                end
            end
        end
        res = 1
        ret
    end

// rdna_reg_push(arg0=ShaderProvSink*, arg1=start_off, arg2=end_off, arg3=vreg|(cls<<16)|(flg<<24), arg4=hw_reg)
rdna_reg_push:
    do
        let sink @ abi.arg0, start_off @ abi.arg1, end_off @ abi.arg2, packed_v @ abi.arg3, hw_reg @ abi.arg4
        let reg_ptr @ abi.arg5, cnt @ abi.t0, tmp @ abi.t1
        if sink == 0 then
            ret
        end
        reg_ptr = mem64[sink + shir.ShaderProvSink.regs]
        if reg_ptr == 0 then
            ret
        end
        cnt = mem64[sink + shir.ShaderProvSink.reg_cnt]
        tmp = mem64[sink + shir.ShaderProvSink.reg_cap]
        if cnt >=u tmp then
            ret
        end
        tmp = cnt
        tmp <<= 4
        reg_ptr += tmp
        mem32[reg_ptr + shir.ShaderRegRec.start_off] = start_off:32
        mem32[reg_ptr + shir.ShaderRegRec.end_off] = end_off:32
        mem32[reg_ptr + shir.ShaderRegRec.vreg] = packed_v:32
        mem32[reg_ptr + shir.ShaderRegRec.hw_reg] = hw_reg:32
        cnt += 1
        mem64[sink + shir.ShaderProvSink.reg_cnt] = cnt
        ret
    end

// rdna_enc_vop1(arg0=op, arg1=vdst, arg2=src0_9bit) -> ret0=dword
// 0x7e000000 | ((vdst & 0xff) << 17) | ((op & 0xff) << 9) | (src0 & 0x1ff)
rdna_enc_vop1:
    do
        let op @ abi.arg0, vdst @ abi.arg1, src0 @ abi.arg2, res @ abi.ret0
        res:32 = op:32
        res:32 &= 0xff
        res:32 <<= 9
        vdst:32 &= 0xff
        vdst:32 <<= 17
        res:32 |= vdst:32
        src0:32 &= 0x1ff
        res:32 |= src0:32
        res:32 |= 0x7e000000
        ret
    end

// rdna_enc_vop2(arg0=op, arg1=vdst, arg2=src0_9bit, arg3=vsrc1) -> ret0=dword
// ((op & 0x3f) << 25) | ((vdst & 0xff) << 17) | ((vsrc1 & 0xff) << 9) | (src0 & 0x1ff)
rdna_enc_vop2:
    do
        let op @ abi.arg0, vdst @ abi.arg1, src0 @ abi.arg2, vsrc1 @ abi.arg3, res @ abi.ret0
        res:32 = op:32
        res:32 &= 0x3f
        res:32 <<= 25
        vdst:32 &= 0xff
        vdst:32 <<= 17
        res:32 |= vdst:32
        vsrc1:32 &= 0xff
        vsrc1:32 <<= 9
        res:32 |= vsrc1:32
        src0:32 &= 0x1ff
        res:32 |= src0:32
        ret
    end

// rdna_enc_vop3(arg0=op10, arg1=vdst, arg2=sdst, arg3=src0_9, arg4=src1_9, arg5=src2_9) -> (ret0=lo, ret1=hi)
// lo = 0xd4000000 | ((op10 & 0x3ff) << 16) | ((sdst & 0x7f) << 8) | (vdst & 0xff)
// hi = ((src2 & 0x1ff) << 18) | ((src1 & 0x1ff) << 9) | (src0 & 0x1ff)
rdna_enc_vop3:
    do
        let op10 @ abi.arg0, vdst @ abi.arg1, sdst @ abi.arg2
        let src0 @ abi.arg3, src1 @ abi.arg4, src2 @ abi.arg5
        let lo @ abi.t0, hi @ abi.t1, res0 @ abi.ret0, res1 @ abi.ret1
        lo:32 = op10:32
        lo:32 &= 0x3ff
        lo:32 <<= 16
        vdst:32 &= 0xff
        lo:32 |= vdst:32
        sdst:32 &= 0x7f
        sdst:32 <<= 8
        lo:32 |= sdst:32
        movi @hi:32, 0xd4000000
        lo:32 |= hi:32
        hi:32 = src0:32
        hi:32 &= 0x1ff
        src1:32 &= 0x1ff
        src1:32 <<= 9
        hi:32 |= src1:32
        src2:32 &= 0x1ff
        src2:32 <<= 18
        hi:32 |= src2:32
        res0:32 = lo:32
        res1:32 = hi:32
        ret
    end

// rdna_enc_vcmp(arg0=cmp_op(0..5), arg1=cmptype(0=u32,1=f32,2=s32), arg2=vA, arg3=vB, arg4=gen) -> ret0=VOPC dword
// Encodes GFX10/GFX11 Wave32 v_cmp_*_e32 vcc_lo, vA, vB:
//   0x7c000000 | (opc8 << 17) | ((vB & 0xff) << 9) | (0x100 + (vA & 0xff))
rdna_enc_vcmp:
    do
        let cmp_op @ abi.arg0, cmptype @ abi.arg1, va @ abi.arg2, vb @ abi.arg3, gen @ abi.arg4
        let base_op @ abi.arg5, sub_op @ abi.t0, res @ abi.ret0
        if cmp_op:32 == 0 then
            sub_op:32 = 1               // LT
        else
            if cmp_op:32 == shir.SH_CMP_LE then
                sub_op:32 = 3           // LE
            else
                if cmp_op:32 == shir.SH_CMP_GT then
                    sub_op:32 = 4       // GT
                else
                    if cmp_op:32 == shir.SH_CMP_GE then
                        sub_op:32 = 6   // GE
                    else
                        if cmp_op:32 == shir.SH_CMP_EQ then
                            sub_op:32 = 2   // EQ
                        else
                            sub_op:32 = 5
                            if cmptype:32 == shir.SH_CMPTYPE_F32 then
                                sub_op:32 = 13
                            end
                        end
                    end
                end
            end
        end
        // Base opcode by cmptype & gen:
        //   GFX10: u32=0xc0, s32=0x80, f32=0x00
        //   GFX11: u32=0x48, s32=0x40, f32=0x10
        if gen:32 == RDNA_GEN_3 then
            if cmptype:32 == shir.SH_CMPTYPE_U32 then
                base_op:32 = 0x48
            else
                if cmptype:32 == shir.SH_CMPTYPE_F32 then
                    base_op:32 = 0x10
                else
                    base_op:32 = 0x40
                end
            end
        else
            if cmptype:32 == shir.SH_CMPTYPE_U32 then
                base_op:32 = 0xc0
            else
                if cmptype:32 == shir.SH_CMPTYPE_F32 then
                    base_op:32 = 0x00
                else
                    base_op:32 = 0x80
                end
            end
        end
        sub_op:32 |= base_op:32         // opc8
        sub_op:32 <<= 17
        va:32 &= 0xff
        va:32 |= 0x100                  // src0 = VGPR vA
        vb:32 &= 0xff
        vb:32 <<= 9
        res:32 = sub_op:32
        res:32 |= vb:32
        res:32 |= va:32
        res:32 |= 0x7c000000
        ret
    end

// rdna_inline_imm(arg0=imm32) -> ret0=src9 (hardware inline constant 0..64, -1..-16, +/-0.5/1/2/4, INV_2PI, or RDNA_SRC_LIT32)
rdna_inline_imm:
    do
        let imm @ abi.arg0, tmp @ abi.arg1, res @ abi.ret0
        if imm:32 <=u 64 then
            res:32 = imm:32
            res:32 += RDNA_SRC_INT0
            ret
        end
        tmp:32 = imm:32
        tmp:32 = -tmp:32
        if tmp:32 >=u 1 then
            if tmp:32 <=u 16 then
                res:32 = tmp:32
                res:32 += 192
                ret
            end
        end
        movi @tmp:32, 0x3f000000
        if imm:32 == tmp:32 then
            res:32 = 240
            ret
        end
        movi @tmp:32, 0xbf000000
        if imm:32 == tmp:32 then
            res:32 = 241
            ret
        end
        movi @tmp:32, 0x3f800000
        if imm:32 == tmp:32 then
            res:32 = 242
            ret
        end
        movi @tmp:32, 0xbf800000
        if imm:32 == tmp:32 then
            res:32 = 243
            ret
        end
        movi @tmp:32, 0x40000000
        if imm:32 == tmp:32 then
            res:32 = 244
            ret
        end
        movi @tmp:32, 0xc0000000
        if imm:32 == tmp:32 then
            res:32 = 245
            ret
        end
        movi @tmp:32, 0x40800000
        if imm:32 == tmp:32 then
            res:32 = 246
            ret
        end
        movi @tmp:32, 0xc0800000
        if imm:32 == tmp:32 then
            res:32 = 247
            ret
        end
        movi @tmp:32, 0x3e22f983
        if imm:32 == tmp:32 then
            res:32 = RDNA_SRC_INV_2PI
            ret
        end
        res:32 = RDNA_SRC_LIT32
        ret
    end

// rdna_emit_mov_imm(arg0=RdnaOut*, arg1=vdst, arg2=imm32) -> ret0=1 ok / 0 fail
// Encodes RDNA 2/3 inline constants (0..64, -1..-16, +/-0.5/1.0/2.0/4.0, INV_2PI) as 4-byte VOP1!
rdna_emit_mov_imm:
    do
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
            let out_p @ abi.s0, imm_v @ abi.s1, vdst_v @ abi.s2
            out_p = a0
            vdst_v:32 = a1:32
            imm_v:32 = a2:32
            a0:32 = imm_v:32
            invoke rdna_inline_imm
            a2:32 = res:32
            a1:32 = vdst_v:32
            a0:32 = RDNA_VOP1_MOV_B32
            if a2:32 == RDNA_SRC_LIT32 then
                invoke rdna_enc_vop1
                a1:32 = res:32
                a2:32 = imm_v:32
                a0 = out_p
                invoke rdna_push2
            else
                invoke rdna_enc_vop1
                a1:32 = res:32
                a0 = out_p
                invoke rdna_push
            end
        end
        ret
    end

// rdna_emit_buf_addr(arg0=RdnaOut*, arg1=buf_id(0..3), arg2=vOff, arg3=vScr0) -> ret0=1 ok / 0 fail
// Emits 64-bit address calculation into v[vScr0 : vScr0+1]:
//   v_add_co_u32    vScr0,   vcc_lo, s[buf_id*2],   vOff
//   v_add_co_ci_u32 vScr0+1, vcc_lo, s[buf_id*2+1], 0, vcc_lo
rdna_emit_buf_addr:
    do
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0
            let res0 @ abi.ret0, res1 @ abi.ret1
            let out_p @ abi.s0, sgpr_lo @ abi.s1, vscr0 @ abi.s2

            out_p = a0
            sgpr_lo:32 = a1:32
            sgpr_lo:32 <<= 1            // sgpr_lo = buf_id * 2
            vscr0:32 = a3:32            // vScr0

            // v_add_co_u32 vScr0, vcc_lo, s_lo, vOff
            a4:32 = a2:32
            a4:32 &= 0xff
            a4:32 |= 0x100              // src1 = VGPR vOff
            t0 = mem64[out_p + RdnaOut.gen]
            if t0:32 == RDNA_GEN_3 then
                a0:32 = RDNA3_VOP3_ADD_CO_U32
            else
                a0:32 = RDNA_VOP3_ADD_CO_U32
            end
            a1:32 = vscr0:32
            a2:32 = RDNA_SGPR_VCC_LO
            a3:32 = sgpr_lo:32          // src0 = sgpr_lo
            a5:32 = RDNA_SRC_INT0       // src2 = 0 (unused by add_co)
            invoke rdna_enc_vop3
            a2:32 = res1:32
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push2
            if res0 == 0 then
                goto .done
            end

            // v_add_co_ci_u32 vScr0+1, vcc_lo, s_hi, 0, vcc_lo
            t0 = mem64[out_p + RdnaOut.gen]
            if t0:32 == RDNA_GEN_3 then
                a0:32 = RDNA3_VOP3_ADD_CO_CI
            else
                a0:32 = RDNA_VOP3_ADD_CO_CI
            end
            a1:32 = vscr0:32
            a1:32 += 1
            a2:32 = RDNA_SGPR_VCC_LO
            a3:32 = sgpr_lo:32
            a3:32 += 1                  // src0 = sgpr_hi
            a4:32 = RDNA_SRC_INT0       // src1 = 0
            a5:32 = RDNA_SGPR_VCC_LO    // src2 = vcc_lo
            invoke rdna_enc_vop3
            a2:32 = res1:32
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push2
        .done:
        end
        ret
    end

// rdna_patch_branch(arg0=RdnaOut*, arg1=branch_dw_idx, arg2=target_dw_idx) -> ret0=1 ok / 0 range error
// Patches low 16 bits of SOPP branch at branch_dw_idx with simm16 = target - (branch + 1).
rdna_patch_branch:
    do
        let out_p @ abi.arg0, br_idx @ abi.arg1, tgt_idx @ abi.arg2
        let rel @ abi.arg3, tmp @ abi.arg4, insn_w @ abi.arg5, res @ abi.ret0
        rel = tgt_idx
        rel -= br_idx
        rel -= 1
        tmp = -32768
        if rel <s tmp then
            res = 0
            ret
        end
        tmp = 32767
        if rel >s tmp then
            res = 0
            ret
        end
        tmp = mem64[out_p + RdnaOut.base]
        insn_w:32 = mem32[tmp + br_idx * 4]
        insn_w:32 &= 0xffff0000
        rel:32 &= 0xffff
        insn_w:32 |= rel:32
        mem32[tmp + br_idx * 4] = insn_w:32
        res = 1
        ret
    end

// rdna_lower_shader_ir(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art) -> ret0=1 ok / 0 fail
rdna_lower_shader_ir:
    do
        let gen @ abi.arg4, prov @ abi.arg5
        gen:32 = RDNA_GEN_2
        prov = 0
        tail_invoke rdna_lower_shader_ir_prov
    end

// rdna3_lower_shader_ir(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art) -> ret0=1 ok / 0 fail
rdna3_lower_shader_ir:
    do
        let gen @ abi.arg4, prov @ abi.arg5
        gen:32 = RDNA_GEN_3
        prov = 0
        tail_invoke rdna_lower_shader_ir_prov
    end

// rdna_lower_shader_ir_gen(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art, arg4=gen) -> ret0=1/0
rdna_lower_shader_ir_gen:
    do
        let prov @ abi.arg5
        prov = 0
        tail_invoke rdna_lower_shader_ir_prov
    end

// rdna_lower_shader_ir_prov(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art, arg4=gen, arg5=ShaderProvSink*_or_0) -> ret0=1/0
rdna_lower_shader_ir_prov:
    do
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out: RdnaOut, cf_kind: u8[32], cf_idx: u32[32], cf_hdr: u32[32], lds_bytes: u64, ir_ptr: u64, art_ptr: u64, op_cnt: u64, stage: u32, vs_params: u32, max_vreg: u32, num_bufs: u32, cf_depth: u32, max_cf_depth: u32, saw_end: u32, mrt_cfg: u32, tmp0: u32, tmp1: u32, tmp2: u32), align 16
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
            let t0 @ abi.t0, t1 @ abi.t1, res0 @ abi.ret0, res1 @ abi.ret1
            let out_p @ abi.s0, ops_p @ abi.s1, scr0 @ abi.s2, op_idx @ abi.s3, sv0 @ abi.s4

            if a0 == 0 then
                goto .fail
            end
            if a1 == 0 then
                goto .fail
            end
            if a2 == 0 then
                goto .fail
            end
            if a3 == 0 then
                goto .fail
            end

            addr_stack @out_p, frame.out
            mem64[stack + frame.ir_ptr] = a0
            mem64[stack + frame.art_ptr] = a3
            t0:32 = a4:32
            mem64[out_p + RdnaOut.gen] = t0
            mem64[out_p + RdnaOut.prov] = a5
            movi @t0:32, shir.SHPROV_NONE
            mem32[out_p + RdnaOut.cur_op] = t0:32
            t0:32 = shir.SHPROV_FLG_GENERATED
            mem32[out_p + RdnaOut.cur_flags] = t0:32

            // Support Compute (0), Vertex (1), and Fragment (2) stages
            t0:32 = mem32[a0 + shir.ShaderIr.num_bufs]
            t1:32 = t0:32
            t1:32 >>= 8
            t1:32 &= 0xff
            if t1:32 >=u shir.SH_STAGE_COUNT then
                goto .fail
            end
            mem32[stack + frame.stage] = t1:32
            t1:32 = 1
            mem32[stack + frame.vs_params] = t1:32
            t0:32 &= 0xff
            if t0:32 >u shir.BUF_MAX then
                goto .fail
            end
            mem32[stack + frame.num_bufs] = t0:32

            ops_p = mem64[a0 + shir.ShaderIr.ops]
            t1 = mem64[a0 + shir.ShaderIr.count]
            if ops_p == 0 then
                goto .fail
            end
            if t1 == 0 then
                goto .fail
            end
            mem64[stack + frame.op_cnt] = t1

            // Init RdnaOut
            mem64[out_p + RdnaOut.base] = a1
            t0 = 0
            mem64[out_p + RdnaOut.count] = t0
            mem64[out_p + RdnaOut.cap] = a2
            mem64[stack + frame.lds_bytes] = t0
            mem32[stack + frame.mrt_cfg] = t0:32

            // Pre-scan: find max referenced virtual register (0..95) to select tightest VGPR tier
            scr0:32 = 0
            op_idx = 0
            a0 = t1
        .prescan:
            if op_idx >=u a0 then
                goto .ps_done
            end
            a1 = op_idx
            a1 <<= 3
            a1 += ops_p
            a2:32 = mem8[a1 + shir.ShaderIrOp.op]
            a3:32 = mem8[a1 + shir.ShaderIrOp.dst]
            a4:32 = mem8[a1 + shir.ShaderIrOp.src0]
            a5:32 = mem8[a1 + shir.ShaderIrOp.src1]
            if a2:32 == 0 then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_BARRIER then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_SHARED_BYTES then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_ELSE then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_ENDIF then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_WHILE_BEGIN then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_WHILE_END then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_FS_OUT then
                t0:32 = mem32[stack + frame.stage]
                if t0:32 ~= shir.SH_STAGE_FRAGMENT then
                    goto .fail
                end
                if a3:32 >=u shir.SH_MRT_MAX then
                    goto .fail
                end
                if a4:32 >=u shir.SH_MRT_FMT_COUNT then
                    goto .fail
                end
                t0:32 = 1
                if a3:32 == 1 then
                    t0:32 = 2
                elseif a3:32 == 2 then
                    t0:32 = 4
                elseif a3:32 == 3 then
                    t0:32 = 8
                end
                t1:32 = mem32[stack + frame.mrt_cfg]
                a5:32 = t1:32
                a5:32 &= t0:32
                if a5:32 ~= 0 then
                    goto .fail          // duplicate MRT slot!
                end
                t1:32 |= t0:32
                // Pack format nibble at bit (8 + 4*mrt_idx)
                a5:32 = a4:32
                a5:32 <<= 8
                if a3:32 == 1 then
                    a5:32 <<= 4
                elseif a3:32 == 2 then
                    a5:32 <<= 8
                elseif a3:32 == 3 then
                    a5:32 <<= 12
                end
                t1:32 |= a5:32
                mem32[stack + frame.mrt_cfg] = t1:32
                t0:32 = a3:32
                t0:32 <<= 2
                if a4:32 ~= shir.SH_MRT_FMT_R32U then
                    t0:32 += 3
                end
                if t0:32 >u scr0:32 then
                    scr0:32 = t0:32
                end
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
                t0:32 = mem32[stack + frame.stage]
                if t0:32 ~= shir.SH_STAGE_VERTEX then
                    goto .fail
                end
                t1:32 = mem32[stack + frame.mrt_cfg]
                t1:32 |= 0x01000000
                mem32[stack + frame.mrt_cfg] = t1:32
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_STORE_U32 then
                goto .ps_chk_s01
            end
            if a2:32 == shir.SH_OP_STORE_SHARED_U32 then
                goto .ps_chk_s01
            end
            if a2:32 == shir.SH_OP_IF then
                goto .ps_chk_s01
            end
            if a2:32 == shir.SH_OP_WHILE_COND then
                goto .ps_chk_s01
            end
            t0:32 = mem32[stack + frame.stage]
            if t0:32 == shir.SH_STAGE_VERTEX then
                if a3:32 >=u 12 then
                    if a3:32 <u 20 then
                        t0:32 = 2
                        if a3:32 >=u 16 then
                            t0:32 = 3
                        end
                        t1:32 = mem32[stack + frame.vs_params]
                        if t0:32 >u t1:32 then
                            mem32[stack + frame.vs_params] = t0:32
                        end
                    end
                end
            end
            t0:32 = a3:32
            if a2:32 == shir.SH_OP_SAMPLE_TEX2D then
                t0:32 += 3
            end
            if t0:32 >u scr0:32 then
                scr0:32 = t0:32
            end
        .ps_chk_s01:
            if a2:32 == shir.SH_OP_MOV_IMM then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_MOV_UNIFORM then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_MOV_SYS then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_BARY_F then
                goto .ps_nx
            end
            if a2:32 == shir.SH_OP_LOAD_U32 then
                goto .ps_chk_s1
            end
            if a4:32 >u scr0:32 then
                scr0:32 = a4:32
            end
            if a2:32 == shir.SH_OP_FMA then
                goto .ps_chk_fma
            end
            if a2:32 == shir.SH_OP_FNMA then
                goto .ps_chk_fma
            end
            if a2:32 == shir.SH_OP_SELECT then
                goto .ps_chk_fma
            end
            if a2:32 <u shir.SH_OP_ADD_U32 then
                goto .ps_nx
            end
            if a2:32 <=u shir.SH_OP_XOR_U32 then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_STORE_U32 then
                goto .ps_chk_s1
            end
            if a2:32 <u shir.SH_OP_FADD then
                goto .ps_nx
            end
            if a2:32 <=u shir.SH_OP_FMAX then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_IF then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_WHILE_COND then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_STORE_SHARED_U32 then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_SAMPLE_TEX2D then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_PACK_F16 then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_CMP then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_FMAMK then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_FMAAK then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_ATOMIC_ADD_F32 then
                goto .ps_chk_s1
            end
            if a2:32 == shir.SH_OP_ATOMIC_CAS_U32 then
                if a5:32 >u scr0:32 then
                    scr0:32 = a5:32
                end
                t0:32 = mem32[a1 + shir.ShaderIrOp.imm32]
                t0:32 &= 0xff
                if t0:32 >u scr0:32 then
                    scr0:32 = t0:32
                end
                goto .ps_nx
            end
            if a2:32 ~= shir.SH_OP_ATOMIC_ADD_U32 then
                goto .ps_nx
            end
        .ps_chk_s1:
            if a5:32 >u scr0:32 then
                scr0:32 = a5:32
            end
            goto .ps_nx
        .ps_chk_fma:
            if a5:32 >u scr0:32 then
                scr0:32 = a5:32
            end
            t0:32 = mem32[a1 + shir.ShaderIrOp.imm32]
            if t0:32 >u scr0:32 then
                scr0:32 = t0:32
            end
        .ps_nx:
            op_idx += 1
            goto .prescan
        .ps_done:
            mem32[stack + frame.max_vreg] = scr0:32
            if scr0:32 <u 16 then
                scr0:32 = RDNA_SCR0_LO
            else
                if scr0:32 <u 32 then
                    scr0:32 = RDNA_SCR0_HI
                else
                    scr0:32 += 16
                    scr0:32 &= ~7
                    scr0:32 -= 4
                end
            end

            op_idx = 0
            t0:32 = 0
            mem32[stack + frame.cf_depth] = t0:32
            mem32[stack + frame.max_cf_depth] = t0:32
            mem32[stack + frame.saw_end] = t0:32

            // Fragment shader prologue:
            t0:32 = mem32[stack + frame.stage]
            if t0:32 == shir.SH_STAGE_FRAGMENT then
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0xbefd0006
                else
                    movi @a1:32, 0xbefc0306
                end
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0xbe87007e
                    movi @a2:32, 0xbefe1c7e
                else
                    movi @a1:32, 0xbe87037e
                    movi @a2:32, 0xbefe097e
                end
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
            end

        .op_lp:
            t0 = mem64[stack + frame.op_cnt]
            if op_idx >=u t0 then
                goto .after_ops
            end
            t1 = op_idx
            t1 <<= 3
            t1 += ops_p
            a0:32 = mem8[t1 + shir.ShaderIrOp.op]
            a1:32 = mem8[t1 + shir.ShaderIrOp.dst]
            a2:32 = mem8[t1 + shir.ShaderIrOp.src0]
            a3:32 = mem8[t1 + shir.ShaderIrOp.src1]
            a4:32 = mem32[t1 + shir.ShaderIrOp.imm32]

            // Update provenance cursor
            mem32[out_p + RdnaOut.cur_op] = op_idx:32
            t0:32 = 0
            if a0:32 >=u shir.SH_OP_IF then
                if a0:32 <=u shir.SH_OP_WHILE_END then
                    t0:32 = shir.SHPROV_FLG_CONTROL_FLOW
                end
            end
            if a0:32 == shir.SH_OP_BARRIER then
                t0:32 = shir.SHPROV_FLG_HAZARD_SYNC
            end
            mem32[out_p + RdnaOut.cur_flags] = t0:32

            // ---- SH_OP_END (0) ----
            if a0:32 == shir.SH_OP_END then
                t0:32 = mem32[stack + frame.cf_depth]
                if t0:32 ~= 0 then
                    goto .fail
                end
                t0:32 = mem32[stack + frame.stage]
                if t0:32 == shir.SH_STAGE_VERTEX then
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 ~= RDNA_GEN_3 then
                        a0 = out_p
                        movi @a1:32, 0xf800020f
                        movi @a2:32, 0x0f0e0d0c
                        invoke rdna_push2
                        if res0 == 0 then
                            goto .fail
                        end
                        t0:32 = mem32[stack + frame.vs_params]
                        if t0:32 >=u 2 then
                            a0 = out_p
                            movi @a1:32, 0xf800021f
                            movi @a2:32, 0x13121110
                            invoke rdna_push2
                            if res0 == 0 then
                                goto .fail
                            end
                            t0:32 = mem32[stack + frame.vs_params]
                            if t0:32 >=u 3 then
                                a0 = out_p
                                movi @a1:32, 0xf800022f
                                movi @a2:32, 0x17161514
                                invoke rdna_push2
                                if res0 == 0 then
                                    goto .fail
                                end
                            end
                        end
                        t0:32 = mem32[stack + frame.mrt_cfg]
                        t0:32 &= 0x01000000
                        if t0:32 ~= 0 then
                            // RDNA2 legacy VS: export HW prim_id (v2) to param3.x for PS flat attr3.x!
                            a0 = out_p
                            movi @a1:32, 0xf8000231
                            movi @a2:32, 0x00000002
                            invoke rdna_push2
                            if res0 == 0 then
                                goto .fail
                            end
                        end
                    end
                    a0 = out_p
                    movi @a1:32, 0xf80008cf
                    movi @a2:32, 0x0b0a0908
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                else
                    if t0:32 == shir.SH_STAGE_FRAGMENT then
                        t1 = mem64[out_p + RdnaOut.gen]
                        if t1:32 == RDNA_GEN_3 then
                            movi @a1:32, 0x8b7e077e
                        else
                            movi @a1:32, 0x877e077e
                        end
                        a0 = out_p
                        invoke rdna_push
                        if res0 == 0 then
                            goto .fail
                        end
                        a5:32 = mem32[stack + frame.mrt_cfg]
                        a5:32 &= 0xf
                        if a5:32 == 0 then
                            // Default single MRT0 RGBA_F16 (100% byte-identical legacy path)
                            a0 = out_p
                            movi @a1:32, 0x5e080b04
                            movi @a2:32, 0x5e0a0f06
                            invoke rdna_push_pair
                            if res0 == 0 then
                                goto .fail
                            end
                            t1 = mem64[out_p + RdnaOut.gen]
                            if t1:32 == RDNA_GEN_3 then
                                movi @a1:32, 0xf8000803
                            else
                                movi @a1:32, 0xf8001c0f
                            end
                            movi @a2:32, 0x00000504
                            a0 = out_p
                            invoke rdna_push2
                            if res0 == 0 then
                                goto .fail
                            end
                        else
                            // Explicit MRT0..MRT3 export loop (DONE set ONLY on highest active MRT!)
                            t0:32 = 0
                            t1:32 = a5:32
                            t1:32 &= 2
                            if t1:32 ~= 0 then
                                t0:32 = 1
                            end
                            t1:32 = a5:32
                            t1:32 &= 4
                            if t1:32 ~= 0 then
                                t0:32 = 2
                            end
                            t1:32 = a5:32
                            t1:32 &= 8
                            if t1:32 ~= 0 then
                                t0:32 = 3
                            end
                            mem32[stack + frame.tmp0] = t0:32       // last_mrt (0..3)
                            sv0:32 = 0                              // m = 0..3
                            while sv0:32 <u shir.SH_MRT_MAX do
                                t0:32 = mem32[stack + frame.mrt_cfg]
                                t1:32 = 1
                                if sv0:32 == 1 then
                                    t1:32 = 2
                                elseif sv0:32 == 2 then
                                    t1:32 = 4
                                elseif sv0:32 == 3 then
                                    t1:32 = 8
                                end
                                t1:32 &= t0:32
                                if t1:32 ~= 0 then
                                    // Extract fmt nibble from mrt_cfg >> (8 + 4*m)
                                    a3:32 = t0:32
                                    a3:32 >>= 8
                                    if sv0:32 == 1 then
                                        a3:32 >>= 4
                                    elseif sv0:32 == 2 then
                                        a3:32 >>= 8
                                    elseif sv0:32 == 3 then
                                        a3:32 >>= 12
                                    end
                                    a3:32 &= 0xf                    // fmt (0=RGBA_F16, 1=R32U, 2=RGBA32F)
                                    mem32[stack + frame.tmp1] = a3:32
                                    a4:32 = sv0:32
                                    a4:32 <<= 2
                                    a4:32 += RDNA_V0_BASE           // vbase = 4 + 4*m
                                    mem32[stack + frame.tmp2] = a4:32

                                    if a3:32 == shir.SH_MRT_FMT_RGBA_F16 then
                                        // Pack v[vbase],v[vbase+1] -> v[vbase] and v[vbase+2],v[vbase+3] -> v[vbase+1]
                                        movi @a1:32, 0x5e000100
                                        t0:32 = a4:32
                                        t0:32 <<= 17
                                        a1:32 |= t0:32
                                        t0:32 = a4:32
                                        t0:32 += 1
                                        t0:32 <<= 9
                                        a1:32 |= t0:32
                                        a1:32 |= a4:32
                                        movi @a2:32, 0x5e000100
                                        t0:32 = a4:32
                                        t0:32 += 1
                                        t0:32 <<= 17
                                        a2:32 |= t0:32
                                        t0:32 = a4:32
                                        t0:32 += 3
                                        t0:32 <<= 9
                                        a2:32 |= t0:32
                                        t0:32 = a4:32
                                        t0:32 += 2
                                        a2:32 |= t0:32
                                        a0 = out_p
                                        invoke rdna_push_pair
                                        if res0 == 0 then
                                            goto .fail
                                        end
                                        a4:32 = mem32[stack + frame.tmp2]
                                        t1 = mem64[out_p + RdnaOut.gen]
                                        if t1:32 == RDNA_GEN_3 then
                                            movi @a1:32, 0xf8000003
                                        else
                                            movi @a1:32, 0xf800140f
                                        end
                                        t0:32 = a4:32
                                        t0:32 += 1
                                        t0:32 <<= 8
                                        a2:32 = a4:32
                                        a2:32 |= t0:32
                                    elseif a3:32 == shir.SH_MRT_FMT_R32U then
                                        // Raw 32-bit integer single-channel export (NO f16 packing!)
                                        t1 = mem64[out_p + RdnaOut.gen]
                                        if t1:32 == RDNA_GEN_3 then
                                            movi @a1:32, 0xf8000001
                                        else
                                            movi @a1:32, 0xf8001001
                                        end
                                        a2:32 = a4:32
                                    else
                                        // Raw 4x32-bit RGBA32F export
                                        t1 = mem64[out_p + RdnaOut.gen]
                                        if t1:32 == RDNA_GEN_3 then
                                            movi @a1:32, 0xf800000f
                                        else
                                            movi @a1:32, 0xf800100f
                                        end
                                        a2:32 = a4:32
                                        t0:32 = a4:32
                                        t0:32 += 1
                                        t0:32 <<= 8
                                        a2:32 |= t0:32
                                        t0:32 = a4:32
                                        t0:32 += 2
                                        t0:32 <<= 16
                                        a2:32 |= t0:32
                                        t0:32 = a4:32
                                        t0:32 += 3
                                        t0:32 <<= 24
                                        a2:32 |= t0:32
                                    end
                                    t0:32 = sv0:32
                                    t0:32 <<= 4
                                    a1:32 |= t0:32                  // TARGET = mrt0..mrt3
                                    t0:32 = mem32[stack + frame.tmp0]
                                    if sv0:32 == t0:32 then
                                        a1:32 |= 0x800              // DONE bit ONLY on final MRT!
                                    end
                                    a0 = out_p
                                    invoke rdna_push2
                                    if res0 == 0 then
                                        goto .fail
                                    end
                                end
                                sv0:32 += 1
                            end
                        end
                    else
                        t1 = mem64[out_p + RdnaOut.gen]
                        if t1:32 == RDNA_GEN_3 then
                            movi @a1:32, RDNA3_S_WAITCNT_ALL
                            movi @a2:32, RDNA3_S_WAITCNT_VSCNT0
                        else
                            movi @a1:32, RDNA_S_WAITCNT_ALL
                            movi @a2:32, RDNA_S_WAITCNT_VSCNT0
                        end
                        a0 = out_p
                        invoke rdna_push_pair
                        if res0 == 0 then
                            goto .fail
                        end
                    end
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, RDNA3_S_ENDPGM
                else
                    movi @a1:32, RDNA_S_ENDPGM
                end
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                t0:32 = 1
                mem32[stack + frame.saw_end] = t0:32
                goto .op_nx
            end

            // ---- SH_OP_MOV_IMM ----
            if a0:32 == shir.SH_OP_MOV_IMM then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0 = out_p
                a1:32 += RDNA_V0_BASE
                a2:32 = a4:32
                invoke rdna_emit_mov_imm
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_MOV_UNIFORM ----
            if a0:32 == shir.SH_OP_MOV_UNIFORM then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                t0:32 = mem32[stack + frame.stage]
                if t0:32 == 0 then
                    if a2:32 >=u 8 then
                        goto .fail
                    end
                    a0:32 = RDNA_VOP1_MOV_B32
                    a1:32 += RDNA_V0_BASE
                    a2:32 += RDNA_SGPR_UNIF0
                    invoke rdna_enc_vop1
                    a1:32 = res0:32
                    a0 = out_p
                    invoke rdna_push
                    if res0 == 0 then
                        goto .fail
                    end
                    goto .op_nx
                end
                if a2:32 >=u shir.UNIF_MAX then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE
                a2:32 <<= 2
                movi @a1:32, 0xf40004c2
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @t0:32, 0xf8000000
                else
                    movi @t0:32, 0xfa000000
                end
                a2:32 |= t0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, RDNA3_S_WAITCNT_LGKM0
                else
                    movi @a1:32, RDNA_S_WAITCNT_LGKM0
                end
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                a0:32 = RDNA_VOP1_MOV_B32
                a1:32 = sv0:32
                a2:32 = 19
                invoke rdna_enc_vop1
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_MOV_SYS ----
            if a0:32 == shir.SH_OP_MOV_SYS then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE
                t0:32 = mem32[stack + frame.stage]
                if t0:32 == shir.SH_STAGE_VERTEX then
                    if a2:32 == shir.SH_SYS_INSTANCE_ID then
                        a0:32 = RDNA_VOP1_MOV_B32
                        a1:32 = sv0:32
                        a2:32 = 0x103
                        invoke rdna_enc_vop1
                        a1:32 = res0:32
                        a0 = out_p
                        invoke rdna_push
                        if res0 == 0 then
                            goto .fail
                        end
                        goto .op_nx
                    end
                    if a2:32 <u shir.SH_SYS_IN_POS_X then
                        goto .fail
                    end
                    if a2:32 >=u shir.SH_SYS_INSTANCE_ID then
                        goto .fail
                    end
                    a2:32 -= shir.SH_SYS_IN_POS_X
                    a2:32 <<= 2
                    mem32[stack + frame.tmp0] = a2:32
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 == RDNA_GEN_3 then
                        a0:32 = RDNA3_VOP3_MUL_LO_U32
                    else
                        a0:32 = RDNA_VOP3_MUL_LO_U32
                    end
                    a1:32 = scr0:32
                    a2:32 = 0
                    a3:32 = 2
                    a4:32 = 0x100
                    a5:32 = RDNA_SRC_INT0
                    invoke rdna_enc_vop3
                    a2:32 = res1:32
                    a1:32 = res0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                    t0:32 = mem32[stack + frame.tmp0]
                    if t0:32 ~= 0 then
                        a0:32 = RDNA_VOP2_ADD_NC_U32
                        a1:32 = scr0:32
                        a2:32 = t0:32
                        a2:32 += RDNA_SRC_INT0
                        a3:32 = scr0:32
                        invoke rdna_enc_vop2
                        a1:32 = res0:32
                        a0 = out_p
                        invoke rdna_push
                        if res0 == 0 then
                            goto .fail
                        end
                    end
                    a0 = out_p
                    a1:32 = 0
                    a2:32 = scr0:32
                    a3:32 = scr0:32
                    invoke rdna_emit_buf_addr
                    if res0 == 0 then
                        goto .fail
                    end
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 == RDNA_GEN_3 then
                        movi @a1:32, 0xdc520000
                        movi @a2:32, 0x007c0000
                    else
                        movi @a1:32, 0xdc308000
                        movi @a2:32, 0x007d0000
                    end
                    sv0:32 <<= 24
                    a2:32 |= sv0:32
                    a2:32 |= scr0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                    goto .emit_wait_vm0
                end
                if t0:32 == shir.SH_STAGE_FRAGMENT then
                    if a2:32 ~= shir.SH_SYS_PRIM_ID then
                        goto .fail
                    end
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 == RDNA_GEN_3 then
                        // gfx1100: lds_param_load vDst, attr3.x wait_vdst:0 + s_waitcnt expcnt(0)
                        movi @a1:32, 0xce000c00
                        a1:32 |= sv0:32
                        movi @a2:32, 0xbf89fff0
                        a0 = out_p
                        invoke rdna_push_pair
                        if res0 == 0 then
                            goto .fail
                        end
                    else
                        // gfx1030: v_interp_mov_f32_e32 vDst, p0, attr3.x
                        sv0:32 <<= 18
                        movi @a1:32, 0xc8020c02
                        a1:32 |= sv0:32
                        a0 = out_p
                        invoke rdna_push
                        if res0 == 0 then
                            goto .fail
                        end
                    end
                    goto .op_nx
                end
                if t0:32 ~= 0 then
                    goto .fail
                end
                if a2:32 >=u shir.SH_SYS_COMPUTE_COUNT then
                    goto .fail
                end
                if a2:32 <u shir.SH_SYS_WG_ID_X then
                    a0:32 = RDNA_VOP1_MOV_B32
                    a1:32 = sv0:32
                    a2:32 |= 0x100
                    invoke rdna_enc_vop1
                    a1:32 = res0:32
                    a0 = out_p
                    invoke rdna_push
                    if res0 == 0 then
                        goto .fail
                    end
                    goto .op_nx
                end
                if a2:32 <u shir.SH_SYS_GLOBAL_ID_X then
                    a2:32 -= shir.SH_SYS_WG_ID_X
                    a2:32 += RDNA_SGPR_WGID_X
                    a0:32 = RDNA_VOP1_MOV_B32
                    a1:32 = sv0:32
                    invoke rdna_enc_vop1
                    a1:32 = res0:32
                    a0 = out_p
                    invoke rdna_push
                    if res0 == 0 then
                        goto .fail
                    end
                    goto .op_nx
                end
                a2:32 -= shir.SH_SYS_GLOBAL_ID_X
                mem32[stack + frame.tmp0] = a2:32
                t0 = mem64[stack + frame.ir_ptr]
                if a2:32 == 0 then
                    a2:32 = mem32[t0 + shir.ShaderIr.local_x]
                else
                    if a2:32 == 1 then
                        a2:32 = mem32[t0 + shir.ShaderIr.local_y]
                    else
                        a2:32 = mem32[t0 + shir.ShaderIr.local_z]
                    end
                end
                a0 = out_p
                a1:32 = scr0:32
                a1:32 += 2
                invoke rdna_emit_mov_imm
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    a0:32 = RDNA3_VOP3_MUL_LO_U32
                else
                    a0:32 = RDNA_VOP3_MUL_LO_U32
                end
                a1:32 = sv0:32
                a2:32 = 0
                a3:32 = mem32[stack + frame.tmp0]
                a3:32 += RDNA_SGPR_WGID_X
                a4:32 = scr0:32
                a4:32 += 2
                a4:32 |= 0x100
                a5:32 = RDNA_SRC_INT0
                invoke rdna_enc_vop3
                a2:32 = res1:32
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                a0:32 = RDNA_VOP2_ADD_NC_U32
                a1:32 = sv0:32
                a2:32 = mem32[stack + frame.tmp0]
                a2:32 |= 0x100
                a3:32 = sv0:32
                invoke rdna_enc_vop2
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_MOV_REG ----
            if a0:32 == shir.SH_OP_MOV_REG then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = RDNA_VOP1_MOV_B32
                a1:32 += RDNA_V0_BASE
                a2:32 += RDNA_V0_BASE
                a2:32 |= 0x100
                invoke rdna_enc_vop1
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- Binary VOP2 reg-reg ops ----
            t0:32 = RDNA_VOP2_ADD_NC_U32
            if a0:32 == shir.SH_OP_ADD_U32 then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_SUB_NC_U32
            if a0:32 == shir.SH_OP_SUB_U32 then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_AND_B32
            if a0:32 == shir.SH_OP_AND_U32 then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_OR_B32
            if a0:32 == shir.SH_OP_OR_U32 then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_XOR_B32
            if a0:32 == shir.SH_OP_XOR_U32 then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_ADD_F32
            if a0:32 == shir.SH_OP_FADD then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_SUB_F32
            if a0:32 == shir.SH_OP_FSUB then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_MUL_F32
            if a0:32 == shir.SH_OP_FMUL then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_MIN_F32
            if a0:32 == shir.SH_OP_FMIN then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_MAX_F32
            if a0:32 == shir.SH_OP_FMAX then
                goto .do_vop2_rr
            end
            t0:32 = RDNA_VOP2_CVT_PKRTZ_F16
            if a0:32 == shir.SH_OP_PACK_F16 then
                goto .do_vop2_rr
            end
            goto .c_mul_u32
        .do_vop2_rr:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a3:32 >=u shir.VREG_MAX then
                goto .fail
            end
            a0:32 = t0:32
            a1:32 += RDNA_V0_BASE
            a2:32 += RDNA_V0_BASE
            a2:32 |= 0x100
            a3:32 += RDNA_V0_BASE
            invoke rdna_enc_vop2
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .c_mul_u32:
            if a0:32 == shir.SH_OP_MUL_U32 then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    a0:32 = RDNA3_VOP3_MUL_LO_U32
                else
                    a0:32 = RDNA_VOP3_MUL_LO_U32
                end
                a1:32 += RDNA_V0_BASE
                a4:32 = a3:32
                a4:32 += RDNA_V0_BASE
                a4:32 |= 0x100
                a3:32 = a2:32
                a3:32 += RDNA_V0_BASE
                a3:32 |= 0x100
                a2:32 = 0
                a5:32 = RDNA_SRC_INT0
                invoke rdna_enc_vop3
                a2:32 = res1:32
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_FMA / SH_OP_FNMA ----
            if a0:32 == shir.SH_OP_FMA then
                goto .do_fma
            end
            if a0:32 == shir.SH_OP_FNMA then
                goto .do_fma
            end
            goto .c_shift_imm
        .do_fma:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a3:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a4:32 >=u shir.VREG_MAX then
                goto .fail
            end
            sv0:32 = a0:32
            t1 = mem64[out_p + RdnaOut.gen]
            if t1:32 == RDNA_GEN_3 then
                a0:32 = RDNA3_VOP3_FMA_F32
            else
                a0:32 = RDNA_VOP3_FMA_F32
            end
            a1:32 += RDNA_V0_BASE
            a5:32 = a4:32
            a5:32 += RDNA_V0_BASE
            a5:32 |= 0x100
            a4:32 = a3:32
            a4:32 += RDNA_V0_BASE
            a4:32 |= 0x100
            a3:32 = a2:32
            a3:32 += RDNA_V0_BASE
            a3:32 |= 0x100
            a2:32 = 0
            invoke rdna_enc_vop3
            a2:32 = res1:32
            if sv0:32 == shir.SH_OP_FNMA then
                a2:32 |= 0x20000000
            end
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push2
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .c_shift_imm:
            if a0:32 == shir.SH_OP_SHL_U32_IMM then
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    a0:32 = RDNA3_VOP2_LSHLREV_B32
                else
                    a0:32 = RDNA_VOP2_LSHLREV_B32
                end
                goto .do_sh_imm
            end
            if a0:32 == shir.SH_OP_SHR_U32_IMM then
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    a0:32 = RDNA3_VOP2_LSHRREV_B32
                else
                    a0:32 = RDNA_VOP2_LSHRREV_B32
                end
                goto .do_sh_imm
            end
            goto .c_alu_imm
        .do_sh_imm:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            a1:32 += RDNA_V0_BASE
            a3:32 = a2:32
            a3:32 += RDNA_V0_BASE
            a2:32 = a4:32
            a2:32 &= 31
            a2:32 += RDNA_SRC_INT0
            invoke rdna_enc_vop2
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .c_alu_imm:
            t0:32 = RDNA_VOP2_ADD_NC_U32
            if a0:32 == shir.SH_OP_ADD_U32_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_AND_B32
            if a0:32 == shir.SH_OP_AND_U32_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_OR_B32
            if a0:32 == shir.SH_OP_OR_U32_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_ADD_F32
            if a0:32 == shir.SH_OP_FADD_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_SUBREV_F32
            if a0:32 == shir.SH_OP_FSUB_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_MUL_F32
            if a0:32 == shir.SH_OP_FMUL_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_MIN_F32
            if a0:32 == shir.SH_OP_FMIN_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_MAX_F32
            if a0:32 == shir.SH_OP_FMAX_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_SUB_F32
            if a0:32 == shir.SH_OP_FRSUB_IMM then
                goto .do_alu_lit
            end
            t0:32 = RDNA_VOP2_FMAMK_F32
            if a0:32 == shir.SH_OP_FMAMK then
                goto .do_fmak
            end
            t0:32 = RDNA_VOP2_FMAAK_F32
            if a0:32 == shir.SH_OP_FMAAK then
                goto .do_fmak
            end
            if a0:32 == shir.SH_OP_FNEG then
                t0:32 = RDNA_VOP2_XOR_B32
                movi @a4:32, 0x80000000
                goto .do_alu_lit
            end
            if a0:32 == shir.SH_OP_FABS then
                t0:32 = RDNA_VOP2_AND_B32
                movi @a4:32, 0x7fffffff
                goto .do_alu_lit
            end
            goto .c_vop1_unary
        .do_fmak:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a3:32 >=u shir.VREG_MAX then
                goto .fail
            end
            sv0:32 = a4:32
            a0:32 = t0:32
            a1:32 += RDNA_V0_BASE
            a2:32 += RDNA_V0_BASE
            a2:32 |= 0x100
            a3:32 += RDNA_V0_BASE
            invoke rdna_enc_vop2
            a1:32 = res0:32
            a2:32 = sv0:32
            a0 = out_p
            invoke rdna_push2
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx
        .do_alu_lit:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            mem32[stack + frame.tmp0] = t0:32
            mem32[stack + frame.tmp1] = a1:32
            mem32[stack + frame.tmp2] = a2:32
            sv0:32 = a4:32
            a0:32 = a4:32
            invoke rdna_inline_imm
            a2:32 = res0:32
            a0:32 = mem32[stack + frame.tmp0]
            a1:32 = mem32[stack + frame.tmp1]
            a1:32 += RDNA_V0_BASE
            a3:32 = mem32[stack + frame.tmp2]
            a3:32 += RDNA_V0_BASE
            if a2:32 == RDNA_SRC_LIT32 then
                invoke rdna_enc_vop2
                a1:32 = res0:32
                a2:32 = sv0:32
                a0 = out_p
                invoke rdna_push2
            else
                invoke rdna_enc_vop2
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
            end
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .c_vop1_unary:
            t0:32 = RDNA_VOP1_RCP_F32
            if a0:32 == shir.SH_OP_FRCP then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_RSQ_F32
            if a0:32 == shir.SH_OP_FRSQ then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_SQRT_F32
            if a0:32 == shir.SH_OP_FSQRT then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_FLOOR_F32
            if a0:32 == shir.SH_OP_FFLOOR then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_FRACT_F32
            if a0:32 == shir.SH_OP_FFRACT then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_EXP_F32
            if a0:32 == shir.SH_OP_FEXP2 then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_LOG_F32
            if a0:32 == shir.SH_OP_FLOG2 then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_SIN_F32
            if a0:32 == shir.SH_OP_FSIN_TURN then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_COS_F32
            if a0:32 == shir.SH_OP_FCOS_TURN then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_CVT_F32_U32
            if a0:32 == shir.SH_OP_U32_TO_F32 then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_CVT_U32_F32
            if a0:32 == shir.SH_OP_F32_TO_U32 then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_CVT_F32_I32
            if a0:32 == shir.SH_OP_S32_TO_F32 then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_CVT_I32_F32
            if a0:32 == shir.SH_OP_F32_TO_S32 then
                goto .do_vop1
            end
            t0:32 = RDNA_VOP1_CVT_F32_F16
            if a0:32 == shir.SH_OP_F16_LO_TO_F32 then
                goto .do_vop1
            end
            if a0:32 == shir.SH_OP_F16_HI_TO_F32 then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    a0:32 = RDNA3_VOP2_LSHRREV_B32
                else
                    a0:32 = RDNA_VOP2_LSHRREV_B32
                end
                a1:32 = scr0:32
                a3:32 = a2:32
                a3:32 += RDNA_V0_BASE
                a2:32 = RDNA_SRC_INT0 + 16
                invoke rdna_enc_vop2
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                a0:32 = RDNA_VOP1_CVT_F32_F16
                a1:32 = sv0:32
                a2:32 = scr0:32
                a2:32 |= 0x100
                invoke rdna_enc_vop1
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end
            // Radians trig: FSIN / FCOS
            t0:32 = RDNA_VOP1_SIN_F32
            if a0:32 == shir.SH_OP_FSIN then
                goto .do_trig
            end
            t0:32 = RDNA_VOP1_COS_F32
            if a0:32 == shir.SH_OP_FCOS then
                goto .do_trig
            end
            // SH_OP_SELECT (52): dst = (src0 != 0) ? src1 : imm32(src2)
            if a0:32 == shir.SH_OP_SELECT then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a4:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE
                a3:32 += RDNA_V0_BASE
                mem32[stack + frame.tmp0] = a3:32
                mem32[stack + frame.tmp1] = a4:32
                t0:32 = a2:32
                t0:32 += RDNA_V0_BASE
                t0:32 <<= 9
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0x7c9a0080
                else
                    movi @a1:32, 0x7d8a0080
                end
                a1:32 |= t0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                a0:32 = RDNA_VOP2_CNDMASK_B32
                a1:32 = sv0:32
                a2:32 = mem32[stack + frame.tmp1]
                a2:32 += RDNA_V0_BASE
                a2:32 |= 0x100
                a3:32 = mem32[stack + frame.tmp0]
                invoke rdna_enc_vop2
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end
            goto .c_store_u32
        .do_trig:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            mem32[stack + frame.tmp0] = t0:32
            sv0:32 = a1:32
            sv0:32 += RDNA_V0_BASE
            a0:32 = RDNA_VOP2_MUL_F32
            a1:32 = scr0:32
            a3:32 = a2:32
            a3:32 += RDNA_V0_BASE
            a2:32 = RDNA_SRC_INV_2PI
            invoke rdna_enc_vop2
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            a0:32 = RDNA_VOP1_FRACT_F32
            a1:32 = scr0:32
            a2:32 = scr0:32
            a2:32 |= 0x100
            invoke rdna_enc_vop1
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            a0:32 = mem32[stack + frame.tmp0]
            a1:32 = sv0:32
            a2:32 = scr0:32
            a2:32 |= 0x100
            invoke rdna_enc_vop1
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx
        .do_vop1:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            a0:32 = t0:32
            a1:32 += RDNA_V0_BASE
            a2:32 += RDNA_V0_BASE
            a2:32 |= 0x100
            invoke rdna_enc_vop1
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .c_store_u32:
            if a0:32 == shir.SH_OP_STORE_U32 then
                t1:32 = mem32[stack + frame.num_bufs]
                if a1:32 >=u t1:32 then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                sv0:32 = a3:32
                sv0:32 += RDNA_V0_BASE
                a0 = out_p
                a2:32 += RDNA_V0_BASE
                a3:32 = scr0:32
                invoke rdna_emit_buf_addr
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0xdc6a0000
                    movi @a2:32, 0x007c0000
                else
                    movi @a1:32, 0xdc708000
                    movi @a2:32, 0x007d0000
                end
                sv0:32 <<= 8
                a2:32 |= sv0:32
                a2:32 |= scr0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_LOAD_U32 ----
            if a0:32 == shir.SH_OP_LOAD_U32 then
                t1:32 = mem32[stack + frame.num_bufs]
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u t1:32 then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE
                a1:32 = a2:32
                t1:32 = mem32[stack + frame.stage]
                if t1:32 == shir.SH_STAGE_VERTEX then
                    if a1:32 >=u 2 then
                        goto .fail
                    end
                    a1:32 += 2
                end
                a2:32 = a3:32
                a2:32 += RDNA_V0_BASE
                a3:32 = scr0:32
                a0 = out_p
                invoke rdna_emit_buf_addr
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0xdc520000
                    movi @a2:32, 0x007c0000
                else
                    movi @a1:32, 0xdc308000
                    movi @a2:32, 0x007d0000
                end
                sv0:32 <<= 24
                a2:32 |= sv0:32
                a2:32 |= scr0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                goto .emit_wait_vm0
            end

            // ---- SH_OP_ATOMIC_ADD_U32 ----
            if a0:32 == shir.SH_OP_ATOMIC_ADD_U32 then
                t1:32 = mem32[stack + frame.num_bufs]
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a4:32 >=u t1:32 then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE
                a3:32 += RDNA_V0_BASE
                mem32[stack + frame.tmp0] = a3:32
                a0 = out_p
                a1:32 = a4:32
                a2:32 += RDNA_V0_BASE
                a3:32 = scr0:32
                invoke rdna_emit_buf_addr
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0xdcd64000
                    movi @a2:32, 0x007c0000
                else
                    movi @a1:32, 0xdcc98000
                    movi @a2:32, 0x007d0000
                end
                sv0:32 <<= 24
                t0:32 = mem32[stack + frame.tmp0]
                t0:32 <<= 8
                a2:32 |= sv0:32
                a2:32 |= t0:32
                a2:32 |= scr0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                goto .emit_wait_vm0
            end

            // ---- SH_OP_FS_OUT (70) / SH_OP_VS_EXPORT_PRIM_ID (73) — declarative (handled in prescan & SH_OP_END) ----
            if a0:32 == shir.SH_OP_FS_OUT then
                goto .op_nx
            end
            if a0:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
                goto .op_nx
            end

            // ---- SH_OP_ATOMIC_CAS_U32 (72): dst = cmpswap(buf[(imm>>8)&0xff][src0], exp=src1, des=imm&0xff) ----
            if a0:32 == shir.SH_OP_ATOMIC_CAS_U32 then
                t0:32 = a4:32
                t0:32 &= 0xff                       // desired vreg
                t1:32 = a4:32
                t1:32 >>= 8
                t1:32 &= 0xff                       // buf_id
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t0:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a5:32 = mem32[stack + frame.num_bufs]
                if t1:32 >=u a5:32 then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE              // vDst
                t0:32 += RDNA_V0_BASE
                mem32[stack + frame.tmp0] = t0:32   // vDesired
                a3:32 += RDNA_V0_BASE
                mem32[stack + frame.tmp1] = a3:32   // vExpected
                a0 = out_p
                a1:32 = t1:32                       // buf_id
                a2:32 += RDNA_V0_BASE               // vOff
                a3:32 = scr0:32
                invoke rdna_emit_buf_addr
                if res0 == 0 then
                    goto .fail
                end
                // AMD global_atomic_cmpswap data pair order: v[scr0+2] = desired, v[scr0+3] = expected!
                a0:32 = RDNA_VOP1_MOV_B32
                a1:32 = scr0:32
                a1:32 += 2
                a2:32 = mem32[stack + frame.tmp0]
                a2:32 |= 0x100
                invoke rdna_enc_vop1
                mem32[stack + frame.tmp2] = res0:32
                a0:32 = RDNA_VOP1_MOV_B32
                a1:32 = scr0:32
                a1:32 += 3
                a2:32 = mem32[stack + frame.tmp1]
                a2:32 |= 0x100
                invoke rdna_enc_vop1
                a2:32 = res0:32
                a1:32 = mem32[stack + frame.tmp2]
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0xdcd24000
                    movi @a2:32, 0x007c0000
                else
                    movi @a1:32, 0xdcc58000
                    movi @a2:32, 0x007d0000
                end
                sv0:32 <<= 24
                t0:32 = scr0:32
                t0:32 += 2
                t0:32 <<= 8
                a2:32 |= sv0:32
                a2:32 |= t0:32
                a2:32 |= scr0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                goto .emit_wait_vm0
            end

            // ---- SH_OP_ATOMIC_ADD_F32 (71): RDNA3 native global_atomic_add_f32; RDNA2 Wave32 CAS loop ----
            if a0:32 == shir.SH_OP_ATOMIC_ADD_F32 then
                t1:32 = mem32[stack + frame.num_bufs]
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a4:32 >=u t1:32 then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE              // vDst
                a3:32 += RDNA_V0_BASE
                mem32[stack + frame.tmp0] = a3:32   // vVal
                a0 = out_p
                a1:32 = a4:32
                a2:32 += RDNA_V0_BASE
                a3:32 = scr0:32
                invoke rdna_emit_buf_addr
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    // Native GFX11 global_atomic_add_f32 vDst, v[scr0:scr0+1], vVal, off glc!
                    movi @a1:32, 0xdd5a4000
                    movi @a2:32, 0x007c0000
                    sv0:32 <<= 24
                    t0:32 = mem32[stack + frame.tmp0]
                    t0:32 <<= 8
                    a2:32 |= sv0:32
                    a2:32 |= t0:32
                    a2:32 |= scr0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                    goto .emit_wait_vm0
                end
                // RDNA2 (gfx1030): Wave32 CAS loop preserving outer EXEC in s19, safe for vDst==vVal!
                // 1. global_load_dword v[scr0+3], v[scr0:scr0+1], off + s_waitcnt vmcnt(0)
                movi @a1:32, 0xdc308000
                movi @a2:32, 0x007d0000
                t0:32 = scr0:32
                t0:32 += 3
                t0:32 <<= 24
                a2:32 |= t0:32
                a2:32 |= scr0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                // s_waitcnt vmcnt(0) + s_mov_b32 s19, exec_lo
                movi @a1:32, RDNA_S_WAITCNT_VM0
                movi @a2:32, 0xbe93037e
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                // cas_hdr = out_p.count
                t0 = mem64[out_p + RdnaOut.count]
                mem32[stack + frame.tmp1] = t0:32
                // 2. v_add_f32_e32 v[scr0+2], v[scr0+3], vVal
                a0:32 = RDNA_VOP2_ADD_F32
                a1:32 = scr0:32
                a1:32 += 2
                a2:32 = scr0:32
                a2:32 += 3
                a2:32 |= 0x100
                a3:32 = mem32[stack + frame.tmp0]
                invoke rdna_enc_vop2
                a1:32 = res0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                // 3. global_atomic_cmpswap v[scr0+2], v[scr0:scr0+1], v[scr0+2:scr0+3], off glc
                movi @a1:32, 0xdcc58000
                movi @a2:32, 0x007d0000
                t0:32 = scr0:32
                t0:32 += 2
                t1:32 = t0:32
                t1:32 <<= 24
                t0:32 <<= 8
                a2:32 |= t1:32
                a2:32 |= t0:32
                a2:32 |= scr0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                // 4. s_waitcnt vmcnt(0) + v_cmp_eq_u32_e32 vcc_lo, v[scr0+2], v[scr0+3]
                movi @a1:32, RDNA_S_WAITCNT_VM0
                movi @a2:32, 0x7d840100
                t0:32 = scr0:32
                t0:32 += 3
                t0:32 <<= 9
                a2:32 |= t0:32
                t0:32 = scr0:32
                t0:32 += 2
                a2:32 |= t0:32
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                // 5. v_mov_b32 v[scr0+3], v[scr0+2] + s_andn2_b32 exec_lo, exec_lo, vcc_lo
                a0:32 = RDNA_VOP1_MOV_B32
                a1:32 = scr0:32
                a1:32 += 3
                a2:32 = scr0:32
                a2:32 += 2
                a2:32 |= 0x100
                invoke rdna_enc_vop1
                a1:32 = res0:32
                movi @a2:32, 0x8a7e6a7e
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                // 6. s_cbranch_execnz cas_hdr
                t0 = mem64[out_p + RdnaOut.count]
                mem32[stack + frame.tmp2] = t0:32
                movi @a1:32, 0xbf890000
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                a0 = out_p
                a1:32 = mem32[stack + frame.tmp2]
                a2:32 = mem32[stack + frame.tmp1]
                invoke rdna_patch_branch
                if res0 == 0 then
                    goto .fail
                end
                // 7. s_mov_b32 exec_lo, s19 + v_mov_b32 vDst, v[scr0+3]
                a0:32 = RDNA_VOP1_MOV_B32
                a1:32 = sv0:32
                a2:32 = scr0:32
                a2:32 += 3
                a2:32 |= 0x100
                invoke rdna_enc_vop1
                a2:32 = res0:32
                movi @a1:32, 0xbefe0313
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_LOAD_SHARED_U32 ----
            if a0:32 == shir.SH_OP_LOAD_SHARED_U32 then
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a1:32 += RDNA_V0_BASE
                a1:32 <<= 24
                a2:32 += RDNA_V0_BASE
                a2:32 |= a1:32
                movi @a1:32, 0xd8d80000
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, RDNA3_S_WAITCNT_LGKM0
                else
                    movi @a1:32, RDNA_S_WAITCNT_LGKM0
                end
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_STORE_SHARED_U32 ----
            if a0:32 == shir.SH_OP_STORE_SHARED_U32 then
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a2:32 += RDNA_V0_BASE
                a3:32 += RDNA_V0_BASE
                a3:32 <<= 8
                a2:32 |= a3:32
                movi @a1:32, 0xd8340000
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_BARRIER ----
            if a0:32 == shir.SH_OP_BARRIER then
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, RDNA3_S_WAITCNT_ALL
                    movi @a2:32, RDNA3_S_WAITCNT_VSCNT0
                else
                    movi @a1:32, RDNA_S_WAITCNT_ALL
                    movi @a2:32, RDNA_S_WAITCNT_VSCNT0
                end
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, RDNA3_S_BARRIER
                else
                    movi @a1:32, RDNA_S_BARRIER
                end
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_SHARED_BYTES ----
            if a0:32 == shir.SH_OP_SHARED_BYTES then
                if a4:32 <u 4 then
                    goto .fail
                end
                t0:32 = shir.SH_MAX_SHARED_BYTES
                if a4:32 >u t0:32 then
                    goto .fail
                end
                t0:32 = a4:32
                mem64[stack + frame.lds_bytes] = t0
                goto .op_nx
            end

            // ---- SH_OP_IF ----
            if a0:32 == shir.SH_OP_IF then
                sv0:32 = mem32[stack + frame.cf_depth]
                if sv0:32 >=u shir.SH_CF_MAX_DEPTH then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = a4:32
                a0:32 &= 0xff
                a1:32 = a4:32
                a1:32 >>= 8
                a1:32 &= 0xff
                if a0:32 >=u shir.SH_CMP_COUNT then
                    goto .fail
                end
                if a1:32 >=u shir.SH_CMPTYPE_COUNT then
                    goto .fail
                end
                a2:32 += RDNA_V0_BASE
                a3:32 += RDNA_V0_BASE
                a4 = mem64[out_p + RdnaOut.gen]
                invoke rdna_enc_vcmp
                a1:32 = res0:32
                a2:32 = sv0:32
                a2:32 += RDNA_SGPR_CF0
                a2:32 <<= 16
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @t0:32, 0xbe80206a
                else
                    movi @t0:32, 0xbe803c6a
                end
                a2:32 |= t0:32
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                t0 = mem64[out_p + RdnaOut.count]
                addr_stack @t1, frame.cf_kind
                a1:32 = RDNA_CF_IF
                mem8[t1 + sv0] = a1:32
                addr_stack @t1, frame.cf_idx
                mem32[t1 + sv0 * 4] = t0:32
                sv0:32 += 1
                mem32[stack + frame.cf_depth] = sv0:32
                t0:32 = mem32[stack + frame.max_cf_depth]
                if sv0:32 >u t0:32 then
                    mem32[stack + frame.max_cf_depth] = sv0:32
                end
                goto .emit_cb_execz
            end

            // ---- SH_OP_ELSE ----
            if a0:32 == shir.SH_OP_ELSE then
                sv0:32 = mem32[stack + frame.cf_depth]
                if sv0:32 == 0 then
                    goto .fail
                end
                sv0:32 -= 1
                addr_stack @t1, frame.cf_kind
                t0:32 = mem8[t1 + sv0]
                if t0:32 ~= RDNA_CF_IF then
                    goto .fail
                end
                addr_stack @t1, frame.cf_idx
                a1:32 = mem32[t1 + sv0 * 4]
                a2 = mem64[out_p + RdnaOut.count]
                a0 = out_p
                invoke rdna_patch_branch
                if res0 == 0 then
                    goto .fail
                end
                a1:32 = sv0:32
                a1:32 += RDNA_SGPR_CF0
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @t0:32, 0x917e7e00
                else
                    movi @t0:32, 0x8a7e7e00
                end
                a1:32 |= t0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                t0 = mem64[out_p + RdnaOut.count]
                addr_stack @t1, frame.cf_kind
                a1:32 = RDNA_CF_IF_ELSE
                mem8[t1 + sv0] = a1:32
                addr_stack @t1, frame.cf_idx
                mem32[t1 + sv0 * 4] = t0:32
                goto .emit_cb_execz
            end

            // ---- SH_OP_ENDIF ----
            if a0:32 == shir.SH_OP_ENDIF then
                sv0:32 = mem32[stack + frame.cf_depth]
                if sv0:32 == 0 then
                    goto .fail
                end
                sv0:32 -= 1
                mem32[stack + frame.cf_depth] = sv0:32
                addr_stack @t1, frame.cf_kind
                t0:32 = mem8[t1 + sv0]
                if t0:32 ~= RDNA_CF_IF then
                    if t0:32 ~= RDNA_CF_IF_ELSE then
                        goto .fail
                    end
                end
                addr_stack @t1, frame.cf_idx
                a1:32 = mem32[t1 + sv0 * 4]
                a2 = mem64[out_p + RdnaOut.count]
                a0 = out_p
                invoke rdna_patch_branch
                if res0 == 0 then
                    goto .fail
                end
                a1:32 = sv0:32
                a1:32 += RDNA_SGPR_CF0
                a1:32 <<= 8
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @t0:32, 0x8c7e007e
                else
                    movi @t0:32, 0x887e007e
                end
                a1:32 |= t0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_WHILE_BEGIN ----
            if a0:32 == shir.SH_OP_WHILE_BEGIN then
                sv0:32 = mem32[stack + frame.cf_depth]
                if sv0:32 >=u shir.SH_CF_MAX_DEPTH then
                    goto .fail
                end
                a1:32 = sv0:32
                a1:32 += RDNA_SGPR_CF0
                a1:32 <<= 16
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @t0:32, 0xbe80007e
                else
                    movi @t0:32, 0xbe80037e
                end
                a1:32 |= t0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                t0 = mem64[out_p + RdnaOut.count]
                addr_stack @t1, frame.cf_kind
                a1:32 = RDNA_CF_WHILE_HDR
                mem8[t1 + sv0] = a1:32
                addr_stack @t1, frame.cf_hdr
                mem32[t1 + sv0 * 4] = t0:32
                sv0:32 += 1
                mem32[stack + frame.cf_depth] = sv0:32
                t0:32 = mem32[stack + frame.max_cf_depth]
                if sv0:32 >u t0:32 then
                    mem32[stack + frame.max_cf_depth] = sv0:32
                end
                goto .op_nx
            end

            // ---- SH_OP_WHILE_COND ----
            if a0:32 == shir.SH_OP_WHILE_COND then
                sv0:32 = mem32[stack + frame.cf_depth]
                if sv0:32 == 0 then
                    goto .fail
                end
                sv0:32 -= 1
                addr_stack @t1, frame.cf_kind
                t0:32 = mem8[t1 + sv0]
                if t0:32 ~= RDNA_CF_WHILE_HDR then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = a4:32
                a0:32 &= 0xff
                a1:32 = a4:32
                a1:32 >>= 8
                a1:32 &= 0xff
                if a0:32 >=u shir.SH_CMP_COUNT then
                    goto .fail
                end
                if a1:32 >=u shir.SH_CMPTYPE_COUNT then
                    goto .fail
                end
                a2:32 += RDNA_V0_BASE
                a3:32 += RDNA_V0_BASE
                a4 = mem64[out_p + RdnaOut.gen]
                invoke rdna_enc_vcmp
                a1:32 = res0:32
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a2:32, 0x8b7e6a7e
                else
                    movi @a2:32, 0x877e6a7e
                end
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                t0 = mem64[out_p + RdnaOut.count]
                addr_stack @t1, frame.cf_kind
                a1:32 = RDNA_CF_WHILE_COND
                mem8[t1 + sv0] = a1:32
                addr_stack @t1, frame.cf_idx
                mem32[t1 + sv0 * 4] = t0:32
                goto .emit_cb_execz
            end

            // ---- SH_OP_WHILE_END ----
            if a0:32 == shir.SH_OP_WHILE_END then
                sv0:32 = mem32[stack + frame.cf_depth]
                if sv0:32 == 0 then
                    goto .fail
                end
                sv0:32 -= 1
                mem32[stack + frame.cf_depth] = sv0:32
                addr_stack @t1, frame.cf_kind
                t0:32 = mem8[t1 + sv0]
                if t0:32 ~= RDNA_CF_WHILE_COND then
                    goto .fail
                end
                t0 = mem64[out_p + RdnaOut.count]
                mem32[stack + frame.tmp0] = t0:32
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, RDNA3_S_BRANCH_BASE
                else
                    movi @a1:32, RDNA_S_BRANCH_BASE
                end
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                addr_stack @t1, frame.cf_hdr
                a2:32 = mem32[t1 + sv0 * 4]
                a1:32 = mem32[stack + frame.tmp0]
                a0 = out_p
                invoke rdna_patch_branch
                if res0 == 0 then
                    goto .fail
                end
                addr_stack @t1, frame.cf_idx
                a1:32 = mem32[t1 + sv0 * 4]
                a2 = mem64[out_p + RdnaOut.count]
                a0 = out_p
                invoke rdna_patch_branch
                if res0 == 0 then
                    goto .fail
                end
                a1:32 = sv0:32
                a1:32 += RDNA_SGPR_CF0
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @t0:32, 0xbefe0000
                else
                    movi @t0:32, 0xbefe0300
                end
                a1:32 |= t0:32
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_BARY_F (45) ----
            if a0:32 == shir.SH_OP_BARY_F then
                t1:32 = mem32[stack + frame.stage]
                if t1:32 ~= shir.SH_STAGE_FRAGMENT then
                    goto .fail
                end
                if a1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a2:32 >=u 12 then
                    goto .fail
                end
                sv0:32 = a1:32
                sv0:32 += RDNA_V0_BASE
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, 0xce000000
                    a2:32 <<= 8
                    a1:32 |= a2:32
                    a1:32 |= scr0:32
                    a0 = out_p
                    invoke rdna_push
                    if res0 == 0 then
                        goto .fail
                    end
                    movi @a1:32, 0xcd000000
                    a1:32 |= sv0:32
                    t0:32 = scr0:32
                    t0:32 |= 0x100
                    a2:32 = t0:32
                    t1:32 = 0x100
                    t1:32 <<= 9
                    a2:32 |= t1:32
                    t0:32 <<= 18
                    a2:32 |= t0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                    movi @a1:32, 0xcd010000
                    a1:32 |= sv0:32
                    a2:32 = scr0:32
                    a2:32 |= 0x100
                    t0:32 = 0x101
                    t0:32 <<= 9
                    a2:32 |= t0:32
                    t1:32 = sv0:32
                    t1:32 |= 0x100
                    t1:32 <<= 18
                    a2:32 |= t1:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                    goto .op_nx
                end
                sv0:32 <<= 18
                a2:32 <<= 8
                sv0:32 |= a2:32
                movi @a1:32, 0xc8000000
                a1:32 |= sv0:32
                movi @a2:32, 0xc8010001
                a2:32 |= sv0:32
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            // ---- SH_OP_SAMPLE_TEX2D (46) — FS (implicit LOD), VS & CS (explicit LOD 0 via image_sample_lz) ----
            if a0:32 == shir.SH_OP_SAMPLE_TEX2D then
                t1:32 = mem32[stack + frame.stage]
                if t1:32 == 0 then
                    // Compute stage uses buf3 slot (s[6:7]) for texture descriptor table -> max 3 storage bufs
                    t0:32 = mem32[stack + frame.num_bufs]
                    if t0:32 >u 3 then
                        goto .fail
                    end
                end
                if a1:32 >=u shir.VREG_MAX - 3 then
                    goto .fail
                end
                if a2:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a3:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if a4:32 >=u 16 then
                    goto .fail
                end
                sv0:32 = a4:32
                sv0:32 <<= 5
                t0:32 = a4:32
                t0:32 <<= 4
                sv0:32 += t0:32
                if t1:32 == 0 then
                    // Compute: load T# -> s[56:63], S# -> s[64:67] from s[6:7] (avoids u0..7 / wg_id / CF stack!)
                    movi @a1:32, 0xf40c0e03
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 == RDNA_GEN_3 then
                        movi @a2:32, 0xf8000000
                    else
                        movi @a2:32, 0xfa000000
                    end
                    a2:32 |= sv0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                    sv0:32 += 32
                    movi @a1:32, 0xf4081003
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 == RDNA_GEN_3 then
                        movi @a2:32, 0xf8000000
                    else
                        movi @a2:32, 0xfa000000
                    end
                    a2:32 |= sv0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                else
                    t0:32 = 0
                    if t1:32 == shir.SH_STAGE_VERTEX then
                        t0:32 = 3
                    end
                    mem32[stack + frame.tmp0] = t0:32
                    movi @a1:32, 0xf40c0200
                    a1:32 |= t0:32
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 == RDNA_GEN_3 then
                        movi @a2:32, 0xf8000000
                    else
                        movi @a2:32, 0xfa000000
                    end
                    a2:32 |= sv0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                    sv0:32 += 32
                    t0:32 = mem32[stack + frame.tmp0]
                    movi @a1:32, 0xf4080400
                    a1:32 |= t0:32
                    t1 = mem64[out_p + RdnaOut.gen]
                    if t1:32 == RDNA_GEN_3 then
                        movi @a2:32, 0xf8000000
                    else
                        movi @a2:32, 0xfa000000
                    end
                    a2:32 |= sv0:32
                    a0 = out_p
                    invoke rdna_push2
                    if res0 == 0 then
                        goto .fail
                    end
                end
                t1 = mem64[out_p + RdnaOut.gen]
                if t1:32 == RDNA_GEN_3 then
                    movi @a1:32, RDNA3_S_WAITCNT_LGKM0
                else
                    movi @a1:32, RDNA_S_WAITCNT_LGKM0
                end
                a0 = out_p
                invoke rdna_push
                if res0 == 0 then
                    goto .fail
                end
                a5 = op_idx
                a5 <<= 3
                a5 += ops_p
                t0:32 = mem8[a5 + shir.ShaderIrOp.src0]
                t0:32 += RDNA_V0_BASE
                t1:32 = scr0:32
                t1:32 <<= 17
                movi @a1:32, 0x7e000300
                a1:32 |= t1:32
                a1:32 |= t0:32
                t0:32 = mem8[a5 + shir.ShaderIrOp.src1]
                t0:32 += RDNA_V0_BASE
                t1:32 = scr0:32
                t1:32 += 1
                t1:32 <<= 17
                movi @a2:32, 0x7e000300
                a2:32 |= t1:32
                a2:32 |= t0:32
                a0 = out_p
                invoke rdna_push_pair
                if res0 == 0 then
                    goto .fail
                end
                a5 = op_idx
                a5 <<= 3
                a5 += ops_p
                t0:32 = mem8[a5 + shir.ShaderIrOp.dst]
                t0:32 += RDNA_V0_BASE
                t0:32 <<= 8
                t1 = mem64[out_p + RdnaOut.gen]
                a3:32 = mem32[stack + frame.stage]
                if t1:32 == RDNA_GEN_3 then
                    if a3:32 ~= shir.SH_STAGE_FRAGMENT then
                        movi @a1:32, 0xf07c0f04
                    else
                        movi @a1:32, 0xf06c0f04
                    end
                    if a3:32 == 0 then
                        movi @a2:32, 0x400e0000     // srsrc=s[56:63], ssamp=s[64:67]
                    else
                        movi @a2:32, 0x10020000
                    end
                else
                    if a3:32 ~= shir.SH_STAGE_FRAGMENT then
                        movi @a1:32, 0xf09c0f08
                    else
                        movi @a1:32, 0xf0800f08
                    end
                    if a3:32 == 0 then
                        movi @a2:32, 0x020e0000     // srsrc=s[56:63], ssamp=s[64:67]
                    else
                        movi @a2:32, 0x00820000
                    end
                end
                a2:32 |= t0:32
                a2:32 |= scr0:32
                a0 = out_p
                invoke rdna_push2
                if res0 == 0 then
                    goto .fail
                end
                goto .emit_wait_vm0
            end

            // ---- SH_OP_DDX (56) / SH_OP_DDY (57) ----
            if a0:32 == shir.SH_OP_DDX then
                goto .ddxy_stage
            end
            if a0:32 == shir.SH_OP_DDY then
                goto .ddxy_stage
            end
            goto .c_cmp
        .ddxy_stage:
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            t1:32 = mem32[stack + frame.stage]
            if t1:32 == shir.SH_STAGE_FRAGMENT then
                if a0:32 == shir.SH_OP_DDX then
                    movi @t0:32, 0xd8d480a0
                    movi @sv0:32, 0xd8d480f5
                else
                    movi @t0:32, 0xd8d48044
                    movi @sv0:32, 0xd8d480ee
                end
            else
                if t1:32 ~= shir.SH_STAGE_COMPUTE then
                    goto .fail
                end
                if a0:32 == shir.SH_OP_DDX then
                    movi @t0:32, 0xd8d4001e
                    movi @sv0:32, 0xd8d4003e
                else
                    movi @t0:32, 0xd8d40017
                    movi @sv0:32, 0xd8d40117
                end
            end
            a1:32 += RDNA_V0_BASE
            mem32[stack + frame.tmp1] = a1:32
            a2:32 += RDNA_V0_BASE
            mem32[stack + frame.tmp0] = a2:32
            a1:32 = t0:32
            t1:32 = scr0:32
            t1:32 <<= 24
            a2:32 |= t1:32
            a0 = out_p
            invoke rdna_push2
            if res0 == 0 then
                goto .fail
            end
            t0:32 = mem32[stack + frame.tmp0]
            a1:32 = sv0:32
            a2:32 = scr0:32
            a2:32 += 1
            a2:32 <<= 24
            a2:32 |= t0:32
            a0 = out_p
            invoke rdna_push2
            if res0 == 0 then
                goto .fail
            end
            t1 = mem64[out_p + RdnaOut.gen]
            if t1:32 == RDNA_GEN_3 then
                movi @a1:32, RDNA3_S_WAITCNT_LGKM0
            else
                movi @a1:32, RDNA_S_WAITCNT_LGKM0
            end
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            a0:32 = RDNA_VOP2_SUB_F32
            a1:32 = mem32[stack + frame.tmp1]
            a2:32 = scr0:32
            a2:32 += 1
            a2:32 |= 0x100
            a3:32 = scr0:32
            invoke rdna_enc_vop2
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .c_cmp:
            // ---- SH_OP_CMP (58) ----
            if a0:32 ~= shir.SH_OP_CMP then
                goto .fail
            end
            if a1:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a2:32 >=u shir.VREG_MAX then
                goto .fail
            end
            if a3:32 >=u shir.VREG_MAX then
                goto .fail
            end
            sv0:32 = a1:32
            sv0:32 += RDNA_V0_BASE
            a0:32 = a4:32
            a0:32 &= 0xff
            a1:32 = a4:32
            a1:32 >>= 8
            if a0:32 >=u shir.SH_CMP_COUNT then
                goto .fail
            end
            if a1:32 >=u shir.SH_CMPTYPE_COUNT then
                goto .fail
            end
            a2:32 += RDNA_V0_BASE
            a3:32 += RDNA_V0_BASE
            a4 = mem64[out_p + RdnaOut.gen]
            invoke rdna_enc_vcmp
            a1:32 = res0:32
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            movi @a1:32, 0xd5010000
            a1:32 |= sv0:32
            movi @a2:32, 0x01a90280
            a0 = out_p
            invoke rdna_push2
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .emit_wait_vm0:
            t1 = mem64[out_p + RdnaOut.gen]
            if t1:32 == RDNA_GEN_3 then
                movi @a1:32, RDNA3_S_WAITCNT_VM0
            else
                movi @a1:32, RDNA_S_WAITCNT_VM0
            end
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            goto .op_nx

        .emit_cb_execz:
            t1 = mem64[out_p + RdnaOut.gen]
            if t1:32 == RDNA_GEN_3 then
                movi @a1:32, RDNA3_S_CB_EXECZ_BASE
            else
                movi @a1:32, RDNA_S_CB_EXECZ_BASE
            end
            a0 = out_p
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end

        .op_nx:
            op_idx += 1
            goto .op_lp

        .after_ops:
            t0:32 = mem32[stack + frame.cf_depth]
            if t0:32 ~= 0 then
                goto .fail
            end
            t0:32 = mem32[stack + frame.saw_end]
            if t0:32 == 0 then
                goto .fail
            end

            // Pad code to 256-byte (64-dword) alignment with s_nop 0 (marked GENERATED | PADDING)
            movi @t0:32, shir.SHPROV_NONE
            mem32[out_p + RdnaOut.cur_op] = t0:32
            t0:32 = shir.SHPROV_FLG_GENERATED | shir.SHPROV_FLG_PADDING
            mem32[out_p + RdnaOut.cur_flags] = t0:32
        .pad_lp:
            t0 = mem64[out_p + RdnaOut.count]
            t0 &= RDNA_CODE_ALIGN_DW - 1
            if t0 == 0 then
                goto .pad_done
            end
            a0 = out_p
            movi @a1:32, RDNA_S_NOP_0
            invoke rdna_push
            if res0 == 0 then
                goto .fail
            end
            goto .pad_lp

        .pad_done:
            // Populate ShaderArtifact
            ops_p = mem64[stack + frame.art_ptr]
            t0 = mem64[out_p + RdnaOut.count]
            t1 = t0
            t1 <<= 2                    // code_bytes = dwords * 4
            mem64[ops_p + shir.ShaderArtifact.code_bytes] = t1
            mem32[ops_p + shir.ShaderArtifact.instr_units] = t0:32
            t0:32 = scr0:32
            t0:32 += 4                  // full_regs = vScr0 + 4
            mem32[ops_p + shir.ShaderArtifact.full_regs] = t0:32
            t0:32 = mem32[stack + frame.stage]
            if t0:32 == shir.SH_STAGE_VERTEX then
                t1:32 = mem32[stack + frame.vs_params]
            else
                t1 = mem64[stack + frame.lds_bytes]
                if t1 ~= 0 then
                    t1 += 511
                    t1 >>= 9
                end
            end
            mem32[ops_p + shir.ShaderArtifact.const_vec4s] = t1:32
            t0:32 = 0
            mem32[ops_p + shir.ShaderArtifact.buf_cbase] = t0:32
            t0:32 = RDNA_SGPR_UNIF0
            mem32[ops_p + shir.ShaderArtifact.user_cbase] = t0:32
            t0:32 = mem32[stack + frame.max_cf_depth]
            t1:32 = mem32[stack + frame.stage]
            if t1:32 == shir.SH_STAGE_FRAGMENT then
                a0:32 = mem32[stack + frame.mrt_cfg]
                a1:32 = a0:32
                a1:32 &= 0xf
                if a1:32 ~= 0 then
                    a1:32 <<= 8
                    t0:32 |= a1:32          // flags[11:8]  = active MRT mask (1..15)
                    a0:32 >>= 8
                    a0:32 &= 0xffff
                    a0:32 <<= 12
                    t0:32 |= a0:32          // flags[27:12] = 4x4-bit MRT formats
                end
            end
            mem32[ops_p + shir.ShaderArtifact.flags] = t0:32

            // Emit register allocation records if prov sink is active
            out_p = mem64[out_p + RdnaOut.prov]
            if out_p == 0 then
                goto .ret_ok
            end
            ops_p = mem64[ops_p + shir.ShaderArtifact.code_bytes]
            // 1) Virtual registers v0..max_vreg -> VGPR v4..v(4+max_vreg)
            op_idx:32 = mem32[stack + frame.max_vreg]
            sv0:32 = 0
        .reg_v_lp:
            if sv0:32 >u op_idx:32 then
                goto .reg_scr
            end
            a0 = out_p
            a1:32 = 0
            a2:32 = ops_p:32
            a3:32 = sv0:32
            a4:32 = sv0:32
            a4:32 += RDNA_V0_BASE
            invoke rdna_reg_push
            sv0:32 += 1
            goto .reg_v_lp
        .reg_scr:
            // 2) Scratch VGPRs vScr0..vScr0+3
            sv0:32 = 0
        .reg_s_lp:
            if sv0:32 >=u 4 then
                goto .reg_cf
            end
            a0 = out_p
            a1:32 = 0
            a2:32 = ops_p:32
            movi @a3:32, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_VGPR << 16) | (shir.SHREG_FLG_SCRATCH << 24)
            a4:32 = scr0:32
            a4:32 += sv0:32
            invoke rdna_reg_push
            sv0:32 += 1
            goto .reg_s_lp
        .reg_cf:
            // 3) Control-flow save SGPRs s20..s(20+max_cf-1)
            op_idx:32 = mem32[stack + frame.max_cf_depth]
            sv0:32 = 0
        .reg_cf_lp:
            if sv0:32 >=u op_idx:32 then
                goto .ret_ok
            end
            a0 = out_p
            a1:32 = 0
            a2:32 = ops_p:32
            movi @a3:32, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_SGPR << 16) | (shir.SHREG_FLG_CF_SAVE << 24)
            a4:32 = sv0:32
            a4:32 += RDNA_SGPR_CF0
            invoke rdna_reg_push
            sv0:32 += 1
            goto .reg_cf_lp

        .ret_ok:
            res0 = 1
            goto .done

        .fail:
            res0 = 0
        .done:
        end
        ret
    end

end
end
