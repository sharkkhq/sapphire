// std/gpu/adreno/ir3.asm — Layer 1: Adreno A7xx Native `ir3` ISA Lowering Backend
// Dependencies: Layer 1 (std/gpu/shader_ir.asm). Zero OS/kernel dependencies, 0 bytes on import.
//
// Lowers backend-agnostic ShaderIr into native 64-bit Adreno A7xx `ir3` machine code:
//   - r0.x..z  (regid 0..2)    : hardware LOCALIDREGID = 0 (32-bit local_id.xyz)
//   - r1..r4   (regid 4..19)   : portable virtual registers v0..v15
//   - r5.x..w  (regid 20..23)  : internal scratch (64-bit carry addr pair r5.x:r5.y, 32-bit imm/mul temps)
//   - r48.x..z (regid 192..194): hardware WGIDCONSTID = 0xc0 (shared high GPRs; excluded from full_regs)
//   - c[0 .. num_bufs*2-1]     : 64-bit GPU VAs (lo, hi) for abstract storage buffers buf0..buf3
//   - c[num_bufs*2 + slot]     : user uniform u0..u7
//
// Encodings verified against Mesa src/freedreno/isa/ir3-cat{0,1,2,6}.xml and live Adreno X1-85 silicon.

import "../shader_ir.asm" as shir

// ---- Hardware Register IDs & Constants ----
IR3_REG_LOCAL_X  = 0          // r0.x
IR3_REG_V0_BASE  = 4          // r1.x (v0..v31 -> regid 4..35)
IR3_REG_SCR0_LO  = 20         // r5.x when max_vreg < 16
IR3_REG_SCR0_HI  = 36         // r9.x when max_vreg >= 16
IR3_REG_WGID_X   = 192        // r48.x (0xc0 shared high GPR)
IR3_REG_P0_X     = 248        // p0.x (regid 62*4+0, hardware predicate register)
IR3_FULL_REGS_LO = 6          // per-fiber r0..r5 (excludes r48 shared GPRs)
IR3_FULL_REGS_HI = 10         // per-fiber r0..r9 (v0..v31 + r9 scratch)
IR3_INSTR_ALIGN  = 16         // A7xx SP_CS_INSTR_SIZE unit = 16 insns (128 bytes)

// ---- ir3 Cat1 Type IDs (src/freedreno/isa/ir3-common.xml) ----
IR3_TYPE_F16     = 0
IR3_TYPE_F32     = 1
IR3_TYPE_U16     = 2
IR3_TYPE_U32     = 3
IR3_TYPE_S32     = 5

// ---- ir3 Cat2 Opcodes (src/freedreno/isa/ir3-cat2.xml) ----
IR3_OPC_ADD_F    = 0
IR3_OPC_MIN_F    = 1
IR3_OPC_MAX_F    = 2
IR3_OPC_MUL_F    = 3
IR3_OPC_CMPS_F   = 5
IR3_OPC_ABSNEG_F = 6
IR3_OPC_FLOOR_F  = 9
IR3_OPC_ADD_U    = 16
IR3_OPC_SUB_U    = 18
IR3_OPC_CMPS_U   = 20
IR3_OPC_CMPS_S   = 21
IR3_OPC_AND_B    = 28
IR3_OPC_OR_B     = 29
IR3_OPC_XOR_B    = 31
IR3_OPC_MUL_U24  = 48
IR3_OPC_MULL_U   = 50
IR3_OPC_SHL_B    = 54
IR3_OPC_SHR_B    = 55

// ---- ir3 Cat4 SFU Opcodes (src/freedreno/isa/ir3-cat4.xml) ----
IR3_CAT4_RCP     = 0
IR3_CAT4_RSQ     = 1
IR3_CAT4_LOG2    = 2
IR3_CAT4_EXP2    = 3
IR3_CAT4_SIN     = 4
IR3_CAT4_COS     = 5
IR3_CAT4_SQRT    = 6

IR3_COND_LT      = 0

// ---- Structured Control-Flow Frame Kinds ----
IR3_CF_IF         = 1
IR3_CF_IF_ELSE    = 2
IR3_CF_WHILE_HDR  = 3
IR3_CF_WHILE_COND = 4

// ---- Internal Encoder Stream State (40 bytes) ----
struct Ir3Out
    base:      u64
    count:     u64
    cap:       u64
    prov:      u64                  // optional shir.ShaderProvSink* (0 if none)
    cur_op:    u32                  // current ShaderIrOp index or SHPROV_NONE
    cur_flags: u32                  // current SHPROV_FLG_*
end
assert Ir3Out.SIZE == 40

// ============================================================================
// Machine-Checkable Contracts & Portable Implementation
// ============================================================================
if_abi none
else

contract ir3_push
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ir3_reg_push
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_nop
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_end
    inputs    none
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_jp_nop
    inputs    none
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_br
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_jump
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_cov
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_mad_f32
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_cat4
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_mov_imm
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_mov_const
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_mov_gpr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_cat2
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_sel_b32
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_stg_u32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_ldg_u32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_ldl_u32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_stl_u32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_fence_glrw
    inputs    none
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_bar_glrw
    inputs    none
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_atomic_g_add_u32
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_bary_f
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_sam_f32
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ir3_emit_addr64
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract ir3_lower_ext_op
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract ir3_lower_shader_ir_prov
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

contract ir3_lower_shader_ir
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

// ============================================================================
// Low-Level 64-Bit Instruction Encoders
// ============================================================================

region text, align=4

// ir3_push(arg0=Ir3Out*, arg1=insn64) -> ret0=1 ok / 0 overflow
ir3_push:
    do
        let out_p @ abi.arg0, insn @ abi.arg1
        let cnt @ abi.arg2, tmp @ abi.arg3, ptr @ abi.arg4, res @ abi.ret0
        cnt = mem64[out_p + Ir3Out.count]
        tmp = mem64[out_p + Ir3Out.cap]
        if cnt >=u tmp then
            res = 0
            ret
        end
        ptr = mem64[out_p + Ir3Out.base]
        mem64[ptr + cnt * 8] = insn
        cnt += 1
        mem64[out_p + Ir3Out.count] = cnt
        tmp = mem64[out_p + Ir3Out.prov]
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
                    tmp = mem64[out_p + Ir3Out.count]
                    tmp -= 1
                    tmp:32 <<= 3
                    mem32[cnt + shir.ShaderProvRec.byte_off] = tmp:32
                    ptr:32 = 8
                    mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
                    tmp = mem64[out_p + Ir3Out.cur_op]
                    mem64[cnt + shir.ShaderProvRec.ir_op_idx] = tmp
                end
            end
        end
        res = 1
        ret
    end

// ir3_reg_push(arg0=ShaderProvSink*, arg1=start_off, arg2=end_off, arg3=vreg|(cls<<16)|(flg<<24), arg4=hw_reg)
ir3_reg_push:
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

// ir3_enc_nop(arg0=rpt(0..7), arg1=sy(0/1), arg2=ss(0/1)) -> ret0=insn64
ir3_enc_nop:
    do
        let rpt @ abi.arg0, sy_bit @ abi.arg1, ss_bit @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
        acc = rpt
        acc &= 7
        acc <<= 40
        sy_bit &= 1
        sy_bit <<= 60
        acc |= sy_bit
        ss_bit &= 1
        ss_bit <<= 44
        acc |= ss_bit
        res = acc
        ret
    end

// ir3_enc_end() -> ret0=insn64 (cat0, opc=6)
ir3_enc_end:
    do
        let res @ abi.ret0
        movi @res, 6 << 55
        ret
    end

// ir3_enc_jp_nop() -> ret0=insn64 ((jp)nop: bit 59 = join/reconvergence point)
ir3_enc_jp_nop:
    do
        let res @ abi.ret0
        movi @res, 1 << 59
        ret
    end

// ir3_enc_br(arg0=inv1(0/1), arg1=signed_off32) -> ret0=insn64 (cat0 br [!]p0.x, #off)
ir3_enc_br:
    do
        let inv1 @ abi.arg0, off_v @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        off_v:32 = off_v:32             // zero-extend 32-bit signed delta
        inv1 &= 1
        inv1 <<= 52
        movi @acc, 1 << 55
        acc |= inv1
        acc |= off_v
        res = acc
        ret
    end

// ir3_enc_jump(arg0=signed_off32) -> ret0=insn64 (cat0 jump #off)
ir3_enc_jump:
    do
        let off_v @ abi.arg0, acc @ abi.arg1, res @ abi.ret0
        off_v:32 = off_v:32             // zero-extend 32-bit signed delta
        movi @acc, 2 << 55
        acc |= off_v
        res = acc
        ret
    end

// ir3_enc_cov(arg0=dst_gpr, arg1=src_gpr, arg2=src_type, arg3=dst_type) -> ret0=insn64 (cat1 cov)
// Uses IEEE-754 ROUND_EVEN (bit 55 = 1) when converting int->f32, ROUND_ZERO (0) for f32->int.
ir3_enc_cov:
    do
        let dst_g @ abi.arg0, src_g @ abi.arg1, src_t @ abi.arg2, dst_t @ abi.arg3
        let acc @ abi.arg4, res @ abi.ret0
        dst_g &= 0xff
        src_g &= 0xff
        src_t &= 7
        dst_t &= 7
        if dst_t:32 == IR3_TYPE_F32 then
            movi @acc, (1 << 61) | (1 << 55)
        else
            movi @acc, 1 << 61
        end
        src_t <<= 50
        acc |= src_t
        dst_t <<= 46
        acc |= dst_t
        dst_g <<= 32
        acc |= dst_g
        acc |= src_g
        res = acc
        ret
    end

// ir3_enc_mad_f32(arg0=dst_gpr, arg1=src1_gpr, arg2=src2_gpr, arg3=src3_gpr) -> ret0=insn64 (cat3 mad.f32)
ir3_enc_mad_f32:
    do
        let dst_g @ abi.arg0, s1_g @ abi.arg1, s2_g @ abi.arg2, s3_g @ abi.arg3
        let acc @ abi.arg4, res @ abi.ret0
        dst_g &= 0xff
        s1_g &= 0xff
        s2_g &= 0xff
        s3_g &= 0xff
        movi @acc, (3 << 61) | (7 << 55)
        s2_g <<= 47
        acc |= s2_g
        dst_g <<= 32
        acc |= dst_g
        s3_g <<= 16
        acc |= s3_g
        acc |= s1_g
        res = acc
        ret
    end

// ir3_enc_sel_b32(arg0=dst_gpr, arg1=src1_true, arg2=src2_cond, arg3=src3_false) -> ret0=insn64 (cat3 sel.b32: cond!=0 ? src1 : src3)
ir3_enc_sel_b32:
    do
        let dst_g @ abi.arg0, s1_g @ abi.arg1, s2_g @ abi.arg2, s3_g @ abi.arg3
        let acc @ abi.arg4, res @ abi.ret0
        dst_g &= 0xff
        s1_g &= 0xff
        s2_g &= 0xff
        s3_g &= 0xff
        movi @acc, (3 << 61) | (8 << 55)
        s2_g <<= 47
        acc |= s2_g
        dst_g <<= 32
        acc |= dst_g
        s3_g <<= 16
        acc |= s3_g
        acc |= s1_g
        res = acc
        ret
    end

// ir3_enc_cat4(arg0=opc, arg1=dst_gpr, arg2=src_multisrc) -> ret0=insn64 (cat4 SFU, FULL=1)
ir3_enc_cat4:
    do
        let opc @ abi.arg0, dst_g @ abi.arg1, src_m @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
        opc &= 0x3f
        dst_g &= 0xff
        src_m &= 0xffff
        movi @acc, (4 << 61) | (1 << 52)
        opc <<= 53
        acc |= opc
        dst_g <<= 32
        acc |= dst_g
        acc |= src_m
        res = acc
        ret
    end

// ir3_enc_mov_imm(arg0=dst_regid, arg1=imm32) -> ret0=insn64 (cat1 mov.u32u32 imm)
ir3_enc_mov_imm:
    do
        let dst_g @ abi.arg0, imm_v @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        imm_v:32 = imm_v:32             // zero-extend imm32
        dst_g &= 0xff
        movi @acc, (1 << 61) | (2 << 53) | (3 << 50) | (3 << 46)
        dst_g <<= 32
        acc |= dst_g
        acc |= imm_v
        res = acc
        ret
    end

// ir3_enc_mov_const(arg0=dst_regid, arg1=const_regid) -> ret0=insn64 (cat1 mov.u32u32 const)
ir3_enc_mov_const:
    do
        let dst_g @ abi.arg0, cslot @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        dst_g &= 0xff
        cslot &= 0x7ff
        movi @acc, (1 << 61) | (1 << 53) | (3 << 50) | (3 << 46)
        dst_g <<= 32
        acc |= dst_g
        acc |= cslot
        res = acc
        ret
    end

// ir3_enc_mov_gpr(arg0=dst_regid, arg1=src_regid) -> ret0=insn64 (cat1 mov.u32u32 gpr)
ir3_enc_mov_gpr:
    do
        let dst_g @ abi.arg0, src_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        dst_g &= 0xff
        src_g &= 0xff
        movi @acc, (1 << 61) | (0 << 53) | (3 << 50) | (3 << 46)
        dst_g <<= 32
        acc |= dst_g
        acc |= src_g
        res = acc
        ret
    end

// ir3_enc_cat2(arg0=op, arg1=cond, arg2=dst_regid, arg3=multisrc1, arg4=multisrc2) -> ret0=insn64
// Full 32-bit cat2 ALU instruction (FULL=1 at bit 52).
ir3_enc_cat2:
    do
        let opc @ abi.arg0, cond_v @ abi.arg1, dst_g @ abi.arg2, ms1 @ abi.arg3, ms2 @ abi.arg4
        let acc @ abi.arg5, res @ abi.ret0
        opc &= 0x3f
        cond_v &= 7
        dst_g &= 0xff
        ms1 &= 0xffff
        ms2 &= 0xffff
        movi @acc, (2 << 61) | (1 << 52)
        opc <<= 53
        acc |= opc
        cond_v <<= 48
        acc |= cond_v
        dst_g <<= 32
        acc |= dst_g
        ms2 <<= 16
        acc |= ms2
        acc |= ms1
        res = acc
        ret
    end

// ir3_enc_stg_u32(arg0=base_gpr_pair, arg1=val_gpr) -> ret0=insn64
// Plain stg.u32 g[r{base}+0], r{val}, 1 (verified on Adreno X1-85).
ir3_enc_stg_u32:
    do
        let base_g @ abi.arg0, val_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        base_g &= 0xff
        val_g &= 0xff
        movi @acc, (6 << 61) | (3 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (3 << 22)
        base_g <<= 41
        acc |= base_g
        val_g <<= 1
        acc |= val_g
        res = acc
        ret
    end

// ir3_enc_ldg_u32(arg0=dst_gpr, arg1=base_gpr_pair) -> ret0=insn64
// Plain ldg.u32 r{dst}, g[r{base}+0], 1 (cat6, opc=0, imm offset=0, size=1).
ir3_enc_ldg_u32:
    do
        let dst_g @ abi.arg0, base_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        dst_g &= 0xff
        base_g &= 0xff
        movi @acc, (6 << 61) | (3 << 49) | (1 << 24) | (1 << 23) | 1
        dst_g <<= 32
        acc |= dst_g
        base_g <<= 14
        acc |= base_g
        res = acc
        ret
    end

// ir3_enc_ldl_u32(arg0=dst_gpr, arg1=addr_gpr) -> ret0=insn64
// Load 32-bit word from workgroup shared local memory: ldl.u32 r{dst}, l[r{addr}+0], 1 (cat6, opc=1).
ir3_enc_ldl_u32:
    do
        let dst_g @ abi.arg0, addr_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        dst_g &= 0xff
        addr_g &= 0xff
        movi @acc, (6 << 61) | (1 << 54) | (3 << 49) | (1 << 24) | (1 << 23) | 1
        dst_g <<= 32
        acc |= dst_g
        addr_g <<= 14
        acc |= addr_g
        res = acc
        ret
    end

// ir3_enc_stl_u32(arg0=addr_gpr, arg1=val_gpr) -> ret0=insn64
// Store 32-bit word to workgroup shared local memory: stl.u32 l[r{addr}+0], r{val}, 1 (cat6, opc=4).
ir3_enc_stl_u32:
    do
        let addr_g @ abi.arg0, val_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
        addr_g &= 0xff
        val_g &= 0xff
        movi @acc, (6 << 61) | (4 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (1 << 23)
        addr_g <<= 41
        acc |= addr_g
        val_g <<= 1
        acc |= val_g
        res = acc
        ret
    end

// ir3_enc_fence_glrw() -> ret0=insn64
// (sy)fence.g.l.r.w (cat7, opc=1, SY=1, G|L|R|W=0xf, bit49=1).
ir3_enc_fence_glrw:
    do
        let res @ abi.ret0
        movi @res, (7 << 61) | (1 << 60) | (1 << 55) | (0xf << 51) | (1 << 49)
        ret
    end

// ir3_enc_bar_glrw() -> ret0=insn64
// (sy)bar.g.l.r.w (cat7, opc=0, SY=1, G|L|R|W=0xf, bit49=1).
ir3_enc_bar_glrw:
    do
        let res @ abi.ret0
        movi @res, (7 << 61) | (1 << 60) | (0xf << 51) | (1 << 49)
        ret
    end

// ir3_enc_atomic_g_add_u32(arg0=dst_gpr, arg1=addr64_pair, arg2=val_gpr) -> ret0=insn64
// atomic.g.add.untyped.1d.u32.1.g r{dst}, r{addr64}, r{val} (cat6, opc=16, G=1, type=u32).
ir3_enc_atomic_g_add_u32:
    do
        let dst_g @ abi.arg0, addr_g @ abi.arg1, val_g @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
        dst_g &= 0xff
        addr_g &= 0xff
        val_g &= 0xff
        movi @acc, (6 << 61) | (16 << 54) | (1 << 52) | (3 << 49) | 1
        dst_g <<= 32
        acc |= dst_g
        addr_g <<= 14
        acc |= addr_g
        val_g <<= 24
        acc |= val_g
        res = acc
        ret
    end

// ir3_enc_bary_f(arg0=dst_gpr, arg1=vpc_slot, arg2=ei) -> ret0=insn64
// bary.f [(ei)] r{dst}, vpc_slot, r0.x (cat2, opc=57, FULL=1, src1=0x2000|slot, src2=r0.x).
ir3_enc_bary_f:
    do
        let dst_g @ abi.arg0, slot_v @ abi.arg1, ei_v @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
        dst_g &= 0xff
        slot_v &= 0x3f
        ei_v &= 1
        movi @acc, (2 << 61) | (57 << 53) | (1 << 52) | 0x2000
        dst_g <<= 32
        acc |= dst_g
        ei_v <<= 47
        acc |= ei_v
        acc |= slot_v
        res = acc
        ret
    end

// ir3_enc_sam_f32(arg0=dst_gpr, arg1=src1_uv_gpr, arg2=tex_samp_idx) -> ret0=insn64
// Cat5 sam.f32 (xyzw)r{dst}, r{src1}, s#{idx}, t#{idx} (Mesa ir3-cat5.xml: cat=5, opc=3, TYPE_F32=1,
// WRMASK=0xf, S2EN_BINDLESS=0, FULL=1).
ir3_enc_sam_f32:
    do
        let dst_g @ abi.arg0, uv_g @ abi.arg1, idx_v @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
        dst_g &= 0xff
        uv_g &= 0xff
        idx_v &= 0xf
        movi @acc, (5 << 61) | (3 << 54) | (1 << 44) | (0xf << 40) | 1
        dst_g <<= 32
        acc |= dst_g
        idx_v <<= 21                    // SAMP (bits 24:21)
        acc |= idx_v
        idx_v <<= 4                     // TEX  (bits 31:25)
        acc |= idx_v
        uv_g <<= 1                      // SRC1 (bits 8:1)
        acc |= uv_g
        res = acc
        ret
    end

// ir3_emit_addr64(arg0=Ir3Out*, arg1=base_cslot, arg2=off_gpr, arg3=scr0_gpr) -> ret0=1 ok / 0 overflow
// Computes exact 64-bit GPU VA with unsigned 32-bit carry into scr0:scr1:
ir3_emit_addr64:
    do
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
            let res @ abi.ret0
            let out_p @ abi.s0, base_cs @ abi.s1, off_g @ abi.s2, scr0_g @ abi.s3
            out_p = a0
            base_cs:32 = a1:32
            off_g:32 = a2:32
            scr0_g:32 = a3:32

            // 1. add.u scr0, off_gpr, c[base_cslot]
            a0:32 = IR3_OPC_ADD_U
            a1:32 = 0
            a2:32 = scr0_g:32
            a3:32 = off_g:32
            a4:32 = base_cs:32
            a4:32 |= 0x1000
            invoke ir3_enc_cat2
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .done
            end

            // 2. (rpt3)nop
            a0:32 = 3
            a1:32 = 0
            a2:32 = 0
            invoke ir3_enc_nop
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .done
            end

            // 3. cmps.u.lt scr1, scr0, off_gpr
            a0:32 = IR3_OPC_CMPS_U
            a1:32 = IR3_COND_LT
            a2:32 = scr0_g:32
            a2:32 += 1
            a3:32 = scr0_g:32
            a4:32 = off_g:32
            invoke ir3_enc_cat2
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .done
            end

            // 4. (rpt3)nop
            a0:32 = 3
            a1:32 = 0
            a2:32 = 0
            invoke ir3_enc_nop
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .done
            end

            // 5. add.u scr1, scr1, c[base_cslot + 1]
            a0:32 = IR3_OPC_ADD_U
            a1:32 = 0
            a2:32 = scr0_g:32
            a2:32 += 1
            a3:32 = a2:32
            a4:32 = base_cs:32
            a4:32 += 1
            a4:32 |= 0x1000
            invoke ir3_enc_cat2
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .done
            end

            // 6. (rpt5)nop (ALU -> cat6 latency)
            a0:32 = 5
            a1:32 = 0
            a2:32 = 0
            invoke ir3_enc_nop
            a1 = res
            a0 = out_p
            invoke ir3_push
        .done:
        end
        ret
    end

// ============================================================================
// Portable ShaderIr -> Native Adreno A7xx `ir3` Compiler
// ============================================================================

// ir3_lower_shader_ir(arg0=ShaderIr*, arg1=out_u64_buf, arg2=cap_qwords, arg3=ShaderArtifact*) -> ret0=1 ok / 0 fail
ir3_lower_shader_ir:
    do
        let prov_arg @ abi.arg4
        prov_arg = 0
        tail_invoke ir3_lower_shader_ir_prov
    end

// ir3_lower_shader_ir_prov(arg0=ShaderIr*, arg1=out_u64_buf, arg2=cap_qwords, arg3=ShaderArtifact*, arg4=ShaderProvSink*_or_0) -> ret0=1/0
ir3_lower_shader_ir_prov:
    do
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out: Ir3Out, cf_stack: u8[512], cf_depth: u32, max_cf_depth: u32, scr0: u32, full_regs: u32, shared_kib: u32, max_cslot: u32, saw_bary_ei: u32, max_vreg: u32, art_ptr: u64, ops_ptr: u64, op_cnt: u64, op_idx: u64, saw_end: u32, tmp_a: u32, tmp_b: u32, tmp_u64: u64, mrt_cfg: u32), align 16
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
            let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
            let out_p @ abi.s0, op_p @ abi.s1, dst_v @ abi.s2, src0_v @ abi.s3, ir_p @ abi.s4

            ir_p = a0
            mem64[stack + frame.art_ptr] = a3
            mem64[stack + frame.out + Ir3Out.base] = a1
            t0 = 0
            mem64[stack + frame.out + Ir3Out.count] = t0
            mem64[stack + frame.out + Ir3Out.cap] = a2
            mem64[stack + frame.out + Ir3Out.prov] = a4
            movi @t0:32, shir.SHPROV_NONE
            mem32[stack + frame.out + Ir3Out.cur_op] = t0:32
            t0:32 = shir.SHPROV_FLG_GENERATED
            mem32[stack + frame.out + Ir3Out.cur_flags] = t0:32
            addr_stack @out_p, frame.out
            t0:32 = 0
            mem32[stack + frame.cf_depth] = t0:32
            mem32[stack + frame.max_cf_depth] = t0:32
            mem32[stack + frame.shared_kib] = t0:32
            mem32[stack + frame.max_cslot] = t0:32
            mem32[stack + frame.saw_bary_ei] = t0:32
            mem32[stack + frame.mrt_cfg] = t0:32

            t0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
            t1:32 = t0:32
            t1:32 >>= 8
            if t1:32 >=u shir.SH_STAGE_COUNT then
                goto .fail
            end
            t0:32 &= 0xff
            if t0:32 >u shir.BUF_MAX then
                goto .fail
            end

            t0 = mem64[ir_p + shir.ShaderIr.ops]
            t1 = mem64[ir_p + shir.ShaderIr.count]
            mem64[stack + frame.ops_ptr] = t0
            mem64[stack + frame.op_cnt] = t1

            // Pre-scan referenced virtual registers to select two-tier scratch placement:
            //   all vregs < 16  -> scr0=20 (r5.x..w), full_regs=6  (preserves Phase 2/2.5 binaries!)
            //   any vreg 16..31 -> scr0=36 (r9.x..w), full_regs=10 (supports full v0..v31!)
            // Use a0=max_vreg, a1=scan_idx, a2=ops_ptr, a3=op_cnt, a4=cur_ptr, a5=src1, t0=op, t1=dst/src0
            a2 = t0                     // ops_ptr
            a3 = t1                     // op_cnt
            a0:32 = 0                   // max_vreg = 0
            a1 = 0                      // scan_idx = 0
        .scan_lp:
            if a1 >=u a3 then
                goto .scan_done
            end
            a4 = a1
            a4 <<= 3
            a4 += a2                    // &ops[scan_idx]
            t0:32 = mem8[a4 + shir.ShaderIrOp.op]
            if t0:32 == 0 then
                goto .scan_done
            end
            t1:32 = mem8[a4 + shir.ShaderIrOp.dst]
            // Check dst vreg
            if t0:32 == shir.SH_OP_STORE_U32 then
                goto .scan_no_dst
            end
            if t0:32 == shir.SH_OP_LOAD_SHARED_U32 then
                goto .scan_chk_dst
            end
            if t0:32 == shir.SH_OP_ATOMIC_ADD_U32 then
                goto .scan_chk_dst
            end
            if t0:32 == shir.SH_OP_ATOMIC_ADD_F32 then
                goto .scan_chk_dst
            end
            if t0:32 == shir.SH_OP_ATOMIC_CAS_U32 then
                goto .scan_chk_dst
            end
            if t0:32 == shir.SH_OP_FS_OUT then
                // Validate FS stage, mrt_idx < 4, fmt < 3, non-duplicate; track MRT mask/fmts and max_vreg
                a5:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a5:32 >>= 8
                if a5:32 ~= shir.SH_STAGE_FRAGMENT then
                    goto .fail
                end
                if t1:32 >=u shir.SH_MRT_MAX then
                    goto .fail
                end
                a5:32 = mem8[a4 + shir.ShaderIrOp.src0]
                if a5:32 >=u shir.SH_MRT_FMT_COUNT then
                    goto .fail
                end
                dst_v:32 = 1
                if t1:32 == 1 then
                    dst_v:32 = 2
                elseif t1:32 == 2 then
                    dst_v:32 = 4
                elseif t1:32 == 3 then
                    dst_v:32 = 8
                end
                src0_v:32 = mem32[stack + frame.mrt_cfg]
                t0:32 = src0_v:32
                t0:32 &= dst_v:32
                if t0:32 ~= 0 then
                    goto .fail
                end
                src0_v:32 |= dst_v:32
                t0:32 = a5:32
                t0:32 <<= 8
                if t1:32 == 1 then
                    t0:32 <<= 4
                elseif t1:32 == 2 then
                    t0:32 <<= 8
                elseif t1:32 == 3 then
                    t0:32 <<= 12
                end
                src0_v:32 |= t0:32
                mem32[stack + frame.mrt_cfg] = src0_v:32
                t1:32 <<= 2
                if a5:32 ~= shir.SH_MRT_FMT_R32U then
                    t1:32 += 3
                end
                if t1:32 >u a0:32 then
                    a0:32 = t1:32
                end
                a1 += 1
                goto .scan_lp
            end
            if t0:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
                a5:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a5:32 >>= 8
                if a5:32 ~= shir.SH_STAGE_VERTEX then
                    goto .fail
                end
                a1 += 1
                goto .scan_lp
            end
            if t0:32 == shir.SH_OP_BARY_F then
                goto .scan_chk_dst
            end
            if t0:32 == shir.SH_OP_SAMPLE_TEX2D then
                t1:32 += 3              // SAMPLE_TEX2D writes dst..dst+3!
                goto .scan_chk_dst
            end
            if t0:32 <u shir.SH_OP_FSIN then
                if t0:32 >=u shir.SH_OP_IF then
                    goto .scan_no_dst
                end
            end
        .scan_chk_dst:
            if t1:32 >u a0:32 then
                a0:32 = t1:32
            end
        .scan_no_dst:
            // Check src0 vreg
            if t0:32 <u shir.SH_OP_ADD_U32 then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_LOAD_U32 then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_ELSE then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_ENDIF then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_WHILE_BEGIN then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_WHILE_END then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_BARRIER then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_SHARED_BYTES then
                goto .scan_no_s0
            end
            if t0:32 == shir.SH_OP_BARY_F then
                goto .scan_no_s0
            end
            t1:32 = mem8[a4 + shir.ShaderIrOp.src0]
            if t1:32 >u a0:32 then
                a0:32 = t1:32
            end
        .scan_no_s0:
            // Check src1 vreg
            a5:32 = mem8[a4 + shir.ShaderIrOp.src1]
            if t0:32 <u shir.SH_OP_ADD_U32 then
                goto .scan_no_s1
            end
            if t0:32 <=u shir.SH_OP_XOR_U32 then
                goto .scan_chk_s1
            end
            if t0:32 == shir.SH_OP_STORE_U32 then
                goto .scan_chk_s1
            end
            if t0:32 == shir.SH_OP_LOAD_U32 then
                goto .scan_chk_s1
            end
            if t0:32 <u shir.SH_OP_FADD then
                goto .scan_no_s1
            end
            if t0:32 <=u shir.SH_OP_FMA then
                goto .scan_chk_s1
            end
            if t0:32 == shir.SH_OP_IF then
                goto .scan_chk_s1
            end
            if t0:32 == shir.SH_OP_WHILE_COND then
                goto .scan_chk_s1
            end
            if t0:32 == shir.SH_OP_STORE_SHARED_U32 then
                goto .scan_chk_s1
            end
            if t0:32 == shir.SH_OP_ATOMIC_ADD_U32 then
                goto .scan_chk_s1
            end
            if t0:32 == shir.SH_OP_SAMPLE_TEX2D then
                goto .scan_chk_s1
            end
            if t0:32 <u shir.SH_OP_SELECT then
                goto .scan_no_s1
            end
        .scan_chk_s1:
            if a5:32 >u a0:32 then
                a0:32 = a5:32
            end
        .scan_no_s1:
            // Check src2 vreg in imm32 for SH_OP_FMA, SH_OP_FNMA, and SH_OP_SELECT
            if t0:32 == shir.SH_OP_FMA then
                goto .scan_chk_imm_reg
            end
            if t0:32 == shir.SH_OP_FNMA then
                goto .scan_chk_imm_reg
            end
            if t0:32 == shir.SH_OP_SELECT then
            .scan_chk_imm_reg:
                a5:32 = mem32[a4 + shir.ShaderIrOp.imm32]
                if a5:32 >u a0:32 then
                    a0:32 = a5:32
                end
            end
            if t0:32 == shir.SH_OP_ATOMIC_CAS_U32 then
                a5:32 = mem32[a4 + shir.ShaderIrOp.imm32]
                a5:32 &= 0xff
                if a5:32 >u a0:32 then
                    a0:32 = a5:32
                end
            end
            a1 += 1
            goto .scan_lp

        .scan_done:
            if a0:32 >=u 32 then
                goto .fail
            end
            mem32[stack + frame.max_vreg] = a0:32
            t0:32 = IR3_REG_SCR0_LO
            t1:32 = IR3_FULL_REGS_LO
            if a0:32 >=u 16 then
                t0:32 = IR3_REG_SCR0_HI
                t1:32 = IR3_FULL_REGS_HI
            end
            mem32[stack + frame.scr0] = t0:32
            mem32[stack + frame.full_regs] = t1:32

            t0 = 0
            mem64[stack + frame.op_idx] = t0
            mem32[stack + frame.saw_end] = t0:32

        .op_lp:
            t0 = mem64[stack + frame.op_idx]
            t1 = mem64[stack + frame.op_cnt]
            if t0 >=u t1 then
                goto .finish
            end
            op_p = t0
            op_p <<= 3
            t1 = mem64[stack + frame.ops_ptr]
            op_p += t1                  // op_p = &ops[i]
            // Update provenance cursor for this IR op
            mem32[out_p + Ir3Out.cur_op] = t0:32
            t0:32 = mem8[op_p + shir.ShaderIrOp.op]
            dst_v:32 = mem8[op_p + shir.ShaderIrOp.dst]
            src0_v:32 = mem8[op_p + shir.ShaderIrOp.src0]

            t1:32 = 0
            if t0:32 >=u shir.SH_OP_IF then
                if t0:32 <=u shir.SH_OP_WHILE_END then
                    t1:32 = shir.SHPROV_FLG_CONTROL_FLOW
                end
            end
            if t0:32 == shir.SH_OP_BARRIER then
                t1:32 = shir.SHPROV_FLG_HAZARD_SYNC
            end
            mem32[out_p + Ir3Out.cur_flags] = t1:32

            // ---- SH_OP_END ----
            if t0:32 == shir.SH_OP_END then
                t1:32 = mem32[stack + frame.cf_depth]
                if t1:32 ~= 0 then
                    goto .fail          // reject end_shader inside unclosed if/while!
                end
                a0:32 = 0
                a1:32 = 1               // (sy) wait for all cat6 stores/loads
                a2:32 = 1               // (ss) wait for short sync
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                invoke ir3_enc_end
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                t1:32 = 1
                mem32[stack + frame.saw_end] = t1:32
                goto .finish
            end

            // ---- SH_OP_MOV_IMM ----
            if t0:32 == shir.SH_OP_MOV_IMM then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                invoke ir3_enc_mov_imm
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- SH_OP_MOV_UNIFORM ----
            if t0:32 == shir.SH_OP_MOV_UNIFORM then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.UNIF_MAX then
                    goto .fail
                end
                a1:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a1:32 &= 0xff
                a1:32 <<= 1
                a1:32 += src0_v:32      // cslot = num_bufs * 2 + uniform_slot
                t1:32 = mem32[stack + frame.max_cslot]
                if a1:32 >u t1:32 then
                    mem32[stack + frame.max_cslot] = a1:32
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                invoke ir3_enc_mov_const
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- SH_OP_MOV_SYS ----
            if t0:32 == shir.SH_OP_MOV_SYS then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.SH_SYS_COUNT then
                    goto .fail
                end
                if src0_v:32 == shir.SH_SYS_PRIM_ID then
                    t1:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                    t1:32 >>= 8
                    if t1:32 ~= shir.SH_STAGE_FRAGMENT then
                        goto .fail
                    end
                    // Adreno A7xx FS prim_id arrives in r0.z (regid 2) via HLSQ_CONTROL_2_REG.PRIMIDREGID
                    a0:32 = dst_v:32
                    a0:32 += IR3_REG_V0_BASE
                    a1:32 = 2
                    invoke ir3_enc_mov_gpr
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    goto .emit_alu_sync
                end
                if src0_v:32 >=u shir.SH_SYS_IN_POS_X then
                    // Track 4 VS vertex inputs: IN_POS_{X,Y,Z,W} (9..12 -> r0.xyzw = 0..3),
                    // IN_COL_{X,Y,Z,W} (13..16 -> r1.xyzw = 4..7)
                    a0:32 = dst_v:32
                    a0:32 += IR3_REG_V0_BASE
                    a1:32 = src0_v:32
                    a1:32 -= shir.SH_SYS_IN_POS_X
                    invoke ir3_enc_mov_gpr
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    goto .emit_alu_sync
                end
                if src0_v:32 <u shir.SH_SYS_WG_ID_X then
                    // LOCAL_ID_X/Y/Z -> r0.{x,y,z}
                    a0:32 = dst_v:32
                    a0:32 += IR3_REG_V0_BASE
                    a1:32 = src0_v:32
                    invoke ir3_enc_mov_gpr
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    goto .emit_alu_sync
                end
                if src0_v:32 <u shir.SH_SYS_GLOBAL_ID_X then
                    // WG_ID_X/Y/Z -> r48.{x,y,z} (192..194)
                    a0:32 = dst_v:32
                    a0:32 += IR3_REG_V0_BASE
                    a1:32 = src0_v:32
                    a1:32 -= shir.SH_SYS_WG_ID_X
                    a1:32 += IR3_REG_WGID_X
                    invoke ir3_enc_mov_gpr
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    goto .emit_alu_sync
                end
                // GLOBAL_ID_{X,Y,Z} = wg_id * local_dim + local_id
                t1:32 = src0_v:32
                t1:32 -= shir.SH_SYS_GLOBAL_ID_X    // axis = 0, 1, 2
                mem32[stack + frame.tmp_a] = t1:32
                a1:32 = mem32[ir_p + shir.ShaderIr.local_x]
                if t1:32 == 1 then
                    a1:32 = mem32[ir_p + shir.ShaderIr.local_y]
                elseif t1:32 == 2 then
                    a1:32 = mem32[ir_p + shir.ShaderIr.local_z]
                end
                a0:32 = mem32[stack + frame.scr0]
                invoke ir3_enc_mov_imm              // scr0 = local_dim
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // mul.u24 scr1, r48.{axis}, scr0
                a0:32 = IR3_OPC_MUL_U24
                a1:32 = 0
                a4:32 = mem32[stack + frame.scr0]
                a2:32 = a4:32
                a2:32 += 1
                a3:32 = mem32[stack + frame.tmp_a]
                a3:32 += IR3_REG_WGID_X
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // add.u dst, scr1, r0.{axis}
                a0:32 = IR3_OPC_ADD_U
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = mem32[stack + frame.scr0]
                a3:32 += 1
                a4:32 = mem32[stack + frame.tmp_a]
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- Binary GPR-GPR ops: ADD, SUB, AND, OR, XOR ----
            t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
            if t0:32 == shir.SH_OP_ADD_U32 then
                a0:32 = IR3_OPC_ADD_U
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_SUB_U32 then
                a0:32 = IR3_OPC_SUB_U
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_AND_U32 then
                a0:32 = IR3_OPC_AND_B
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_OR_U32 then
                a0:32 = IR3_OPC_OR_B
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_XOR_U32 then
                a0:32 = IR3_OPC_XOR_B
            .do_bin_cat2:
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = t1:32
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- SH_OP_MUL_U32 is delegated to ir3_lower_ext_op ----

            // ---- Shift-by-immediate ops: SHL_U32_IMM, SHR_U32_IMM ----
            if t0:32 == shir.SH_OP_SHL_U32_IMM then
                a0:32 = IR3_OPC_SHL_B
                goto .do_shift_imm
            end
            if t0:32 == shir.SH_OP_SHR_U32_IMM then
                a0:32 = IR3_OPC_SHR_B
            .do_shift_imm:
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                a4:32 &= 31
                a4:32 |= 0x2000
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- 32-bit Immediate ALU ops: ADD_U32_IMM, AND_U32_IMM, OR_U32_IMM ----
            if t0:32 == shir.SH_OP_ADD_U32_IMM then
                a0:32 = IR3_OPC_ADD_U
                goto .do_imm32_alu
            end
            if t0:32 == shir.SH_OP_AND_U32_IMM then
                a0:32 = IR3_OPC_AND_B
                goto .do_imm32_alu
            end
            if t0:32 == shir.SH_OP_OR_U32_IMM then
                a0:32 = IR3_OPC_OR_B
            .do_imm32_alu:
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a4:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                // Check if (int32_t)imm fits signed 11-bit [-1024, 1023]: (imm + 1024) <= 2047 unsigned
                t1:32 = a4:32
                t1:32 += 1024
                if t1:32 >u 2047 then
                    mem32[stack + frame.tmp_a] = a0:32
                    a0:32 = mem32[stack + frame.scr0]
                    a1:32 = a4:32
                    invoke ir3_enc_mov_imm
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    a0:32 = 3
                    a1:32 = 0
                    a2:32 = 0
                    invoke ir3_enc_nop
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    a0:32 = mem32[stack + frame.tmp_a]
                    a1:32 = 0
                    a2:32 = dst_v:32
                    a2:32 += IR3_REG_V0_BASE
                    a3:32 = src0_v:32
                    a3:32 += IR3_REG_V0_BASE
                    a4:32 = mem32[stack + frame.scr0]
                    invoke ir3_enc_cat2
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    goto .emit_alu_sync
                end
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 &= 0x7ff
                a4:32 |= 0x2000
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- SH_OP_STORE_U32: buf[dst][byte_off=src0] = val=src1 ----
            if t0:32 == shir.SH_OP_STORE_U32 then
                a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a0:32 &= 0xff
                if dst_v:32 >=u a0:32 then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0 = out_p
                a1:32 = dst_v:32
                a1:32 <<= 1                 // base_cslot = buf_id * 2
                a2:32 = src0_v:32
                a2:32 += IR3_REG_V0_BASE    // byte_off GPR
                a3:32 = mem32[stack + frame.scr0]
                invoke ir3_emit_addr64
                if res == 0 then
                    goto .fail
                end
                a0:32 = mem32[stack + frame.scr0]
                a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_stg_u32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // (ss)nop resolves cat6 WAR hazard on scr0:scr1 and val_gpr
                a0:32 = 0
                a1:32 = 0
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .next_op
            end

            // ---- SH_OP_MOV_REG: dst = src0 ----
            if t0:32 == shir.SH_OP_MOV_REG then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_mov_gpr
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- SH_OP_LOAD_U32: dst = buf[src0][byte_off=src1] ----
            if t0:32 == shir.SH_OP_LOAD_U32 then
                a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a0:32 &= 0xff
                if src0_v:32 >=u a0:32 then
                    goto .fail
                end
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0 = out_p
                a1:32 = src0_v:32
                a1:32 <<= 1                 // base_cslot = buf_id * 2
                a2:32 = t1:32
                a2:32 += IR3_REG_V0_BASE    // byte_off GPR
                a3:32 = mem32[stack + frame.scr0]
                invoke ir3_emit_addr64
                if res == 0 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = mem32[stack + frame.scr0]
                invoke ir3_enc_ldg_u32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // (sy)nop waits for global memory load completion before consumer reads dst
                a0:32 = 0
                a1:32 = 1
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .next_op
            end

            // ---- Phase 3: f32 Binary ALU (FADD, FSUB, FMUL, FMIN, FMAX) ----
            if t0:32 == shir.SH_OP_FADD then
                a0:32 = IR3_OPC_ADD_F
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_FMUL then
                a0:32 = IR3_OPC_MUL_F
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_FMIN then
                a0:32 = IR3_OPC_MIN_F
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_FMAX then
                a0:32 = IR3_OPC_MAX_F
                goto .do_bin_cat2
            end
            if t0:32 == shir.SH_OP_FSUB then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = IR3_OPC_ADD_F
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = t1:32
                a4:32 += IR3_REG_V0_BASE
                a4:32 |= 0x4000             // (neg) on src2 -> add.f dst, src0, (neg)src1
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- SH_OP_FMA, SH_OP_SELECT, Cat4 SFU, SH_OP_FFRACT, LOAD/STORE_SHARED, BARRIER, SAMPLE_TEX2D are delegated to ir3_lower_ext_op ----

            // ---- Unary Float ALU: FNEG, FABS, FFLOOR ----
            if t0:32 == shir.SH_OP_FNEG then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = IR3_OPC_ABSNEG_F
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a3:32 |= 0x4000             // (neg)
                a4:32 = 0
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end
            if t0:32 == shir.SH_OP_FABS then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = IR3_OPC_ABSNEG_F
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a3:32 |= 0x8000             // (abs)
                a4:32 = 0
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end
            if t0:32 == shir.SH_OP_FFLOOR then
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = IR3_OPC_FLOOR_F
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = 0
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- Cat4 SFU & SH_OP_FFRACT are delegated to ir3_lower_ext_op ----

            // ---- Cat1 Type Conversions: U32_TO_F32, F32_TO_U32, S32_TO_F32, F32_TO_S32 ----
            if t0:32 == shir.SH_OP_U32_TO_F32 then
                a2:32 = IR3_TYPE_U32
                a3:32 = IR3_TYPE_F32
                goto .do_cov
            end
            if t0:32 == shir.SH_OP_F32_TO_U32 then
                a2:32 = IR3_TYPE_F32
                a3:32 = IR3_TYPE_U32
                goto .do_cov
            end
            if t0:32 == shir.SH_OP_S32_TO_F32 then
                a2:32 = IR3_TYPE_S32
                a3:32 = IR3_TYPE_F32
                goto .do_cov
            end
            if t0:32 == shir.SH_OP_F32_TO_S32 then
                a2:32 = IR3_TYPE_F32
                a3:32 = IR3_TYPE_S32
            .do_cov:
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- Structured Control Flow: IF / ELSE / ENDIF / WHILE_BEGIN / WHILE_COND / WHILE_END ----
            if t0:32 == shir.SH_OP_IF then
                a0:32 = mem32[stack + frame.cf_depth]
                if a0:32 >=u shir.SH_CF_MAX_DEPTH then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a5:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                a1:32 = a5:32
                a1:32 &= 0xff               // cond
                a5:32 >>= 8                 // cmptype
                if a1:32 >=u shir.SH_CMP_COUNT then
                    goto .fail
                end
                if a5:32 >=u shir.SH_CMPTYPE_COUNT then
                    goto .fail
                end
                a0:32 = IR3_OPC_CMPS_U
                if a5:32 == shir.SH_CMPTYPE_F32 then
                    a0:32 = IR3_OPC_CMPS_F
                elseif a5:32 == shir.SH_CMPTYPE_S32 then
                    a0:32 = IR3_OPC_CMPS_S
                end
                a2:32 = IR3_REG_P0_X
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = t1:32
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // (rpt5)nop: 6-cycle ALU -> cat0 flow predicate latency
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // Record br_idx, emit br !p0.x, #0 placeholder
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_a] = t0:32
                a0:32 = 1                   // inv1 = 1 (!p0.x)
                a1:32 = 0
                invoke ir3_enc_br
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // Push CF_IF frame
                t0:32 = mem32[stack + frame.cf_depth]
                addr_stack @a0, frame.cf_stack
                a1 = t0
                a1 <<= 4
                a0 += a1
                a2:32 = IR3_CF_IF
                mem32[a0 + 0] = a2:32
                a2:32 = mem32[stack + frame.tmp_a]
                mem32[a0 + 4] = a2:32       // patch_idx = br_idx
                a2:32 = 0
                mem32[a0 + 8] = a2:32
                t0:32 += 1
                mem32[stack + frame.cf_depth] = t0:32
                t1:32 = mem32[stack + frame.max_cf_depth]
                if t0:32 >u t1:32 then
                    mem32[stack + frame.max_cf_depth] = t0:32
                end
                goto .next_op
            end

            if t0:32 == shir.SH_OP_ELSE then
                t1:32 = mem32[stack + frame.cf_depth]
                if t1:32 == 0 then
                    goto .fail
                end
                t1:32 -= 1
                addr_stack @a0, frame.cf_stack
                a1 = t1
                a1 <<= 4
                a0 += a1
                a2:32 = mem32[a0 + 0]
                if a2:32 ~= IR3_CF_IF then
                    goto .fail
                end
                // Emit jump #0 (placeholder -> merge_idx)
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_a] = t0:32      // jmp_idx
                a0:32 = 0
                invoke ir3_enc_jump
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // Emit (jp)nop at else_idx
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_b] = t0:32      // else_idx
                invoke ir3_enc_jp_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // Patch original IF br !p0.x with (else_idx - br_idx)
                t1:32 = mem32[stack + frame.cf_depth]
                t1:32 -= 1
                addr_stack @a0, frame.cf_stack
                a1 = t1
                a1 <<= 4
                a0 += a1
                a2:32 = mem32[a0 + 4]                   // br_idx
                a3:32 = mem32[stack + frame.tmp_b]      // else_idx
                a3:32 -= a2:32
                a4 = mem64[out_p + Ir3Out.base]
                a2 <<= 3
                a4 += a2
                mem32[a4] = a3:32                       // low 32 bits = IMMED
                a2:32 = IR3_CF_IF_ELSE
                mem32[a0 + 0] = a2:32
                a2:32 = mem32[stack + frame.tmp_a]      // patch_idx = jmp_idx
                mem32[a0 + 4] = a2:32
                goto .next_op
            end

            if t0:32 == shir.SH_OP_ENDIF then
                t1:32 = mem32[stack + frame.cf_depth]
                if t1:32 == 0 then
                    goto .fail
                end
                t1:32 -= 1
                addr_stack @a0, frame.cf_stack
                a1 = t1
                a1 <<= 4
                a0 += a1
                a2:32 = mem32[a0 + 0]
                if a2:32 ~= IR3_CF_IF then
                    if a2:32 ~= IR3_CF_IF_ELSE then
                        goto .fail
                    end
                end
                // Emit (jp)nop at merge_idx
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_a] = t0:32      // merge_idx
                invoke ir3_enc_jp_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // Patch br_idx (or jmp_idx) with (merge_idx - patch_idx)
                t1:32 = mem32[stack + frame.cf_depth]
                t1:32 -= 1
                mem32[stack + frame.cf_depth] = t1:32
                addr_stack @a0, frame.cf_stack
                a1 = t1
                a1 <<= 4
                a0 += a1
                a2:32 = mem32[a0 + 4]                   // patch_idx
                a3:32 = mem32[stack + frame.tmp_a]      // merge_idx
                a3:32 -= a2:32
                a4 = mem64[out_p + Ir3Out.base]
                a2 <<= 3
                a4 += a2
                mem32[a4] = a3:32
                goto .next_op
            end

            if t0:32 == shir.SH_OP_WHILE_BEGIN then
                t1:32 = mem32[stack + frame.cf_depth]
                if t1:32 >=u shir.SH_CF_MAX_DEPTH then
                    goto .fail
                end
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_a] = t0:32      // hdr_idx
                invoke ir3_enc_jp_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                t0:32 = mem32[stack + frame.cf_depth]
                addr_stack @a0, frame.cf_stack
                a1 = t0
                a1 <<= 4
                a0 += a1
                a2:32 = IR3_CF_WHILE_HDR
                mem32[a0 + 0] = a2:32
                a2:32 = 0
                mem32[a0 + 4] = a2:32
                a2:32 = mem32[stack + frame.tmp_a]      // hdr_idx
                mem32[a0 + 8] = a2:32
                t0:32 += 1
                mem32[stack + frame.cf_depth] = t0:32
                t1:32 = mem32[stack + frame.max_cf_depth]
                if t0:32 >u t1:32 then
                    mem32[stack + frame.max_cf_depth] = t0:32
                end
                goto .next_op
            end

            if t0:32 == shir.SH_OP_WHILE_COND then
                a0:32 = mem32[stack + frame.cf_depth]
                if a0:32 == 0 then
                    goto .fail
                end
                a0:32 -= 1
                addr_stack @a1, frame.cf_stack
                a2 = a0
                a2 <<= 4
                a1 += a2
                a2:32 = mem32[a1 + 0]
                if a2:32 ~= IR3_CF_WHILE_HDR then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a5:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                a1:32 = a5:32
                a1:32 &= 0xff               // cond
                a5:32 >>= 8                 // cmptype
                if a1:32 >=u shir.SH_CMP_COUNT then
                    goto .fail
                end
                if a5:32 >=u shir.SH_CMPTYPE_COUNT then
                    goto .fail
                end
                a0:32 = IR3_OPC_CMPS_U
                if a5:32 == shir.SH_CMPTYPE_F32 then
                    a0:32 = IR3_OPC_CMPS_F
                elseif a5:32 == shir.SH_CMPTYPE_S32 then
                    a0:32 = IR3_OPC_CMPS_S
                end
                a2:32 = IR3_REG_P0_X
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = t1:32
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_a] = t0:32      // br_idx
                a0:32 = 1                               // inv1 = 1 (!p0.x)
                a1:32 = 0
                invoke ir3_enc_br
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                t0:32 = mem32[stack + frame.cf_depth]
                t0:32 -= 1
                addr_stack @a0, frame.cf_stack
                a1 = t0
                a1 <<= 4
                a0 += a1
                a2:32 = IR3_CF_WHILE_COND
                mem32[a0 + 0] = a2:32
                a2:32 = mem32[stack + frame.tmp_a]      // patch_idx = br_idx
                mem32[a0 + 4] = a2:32
                goto .next_op
            end

            if t0:32 == shir.SH_OP_WHILE_END then
                t1:32 = mem32[stack + frame.cf_depth]
                if t1:32 == 0 then
                    goto .fail
                end
                t1:32 -= 1
                addr_stack @a0, frame.cf_stack
                a1 = t1
                a1 <<= 4
                a0 += a1
                a2:32 = mem32[a0 + 0]
                if a2:32 ~= IR3_CF_WHILE_COND then
                    goto .fail
                end
                a1:32 = mem32[a0 + 8]                   // hdr_idx
                a2 = mem64[out_p + Ir3Out.count]        // back_idx
                a0:32 = a1:32
                a0:32 -= a2:32                          // signed negative delta (hdr_idx - back_idx)
                invoke ir3_enc_jump
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // Emit (jp)nop at exit_idx
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_a] = t0:32      // exit_idx
                invoke ir3_enc_jp_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // Patch WHILE_COND br !p0.x with (exit_idx - br_idx)
                t1:32 = mem32[stack + frame.cf_depth]
                t1:32 -= 1
                mem32[stack + frame.cf_depth] = t1:32
                addr_stack @a0, frame.cf_stack
                a1 = t1
                a1 <<= 4
                a0 += a1
                a2:32 = mem32[a0 + 4]                   // br_idx
                a3:32 = mem32[stack + frame.tmp_a]      // exit_idx
                a3:32 -= a2:32
                a4 = mem64[out_p + Ir3Out.base]
                a2 <<= 3
                a4 += a2
                mem32[a4] = a3:32
                goto .next_op
            end

            // ---- Track 3: SH_OP_LOAD_SHARED_U32, SH_OP_STORE_SHARED_U32, SH_OP_BARRIER are delegated to ir3_lower_ext_op ----

            // ---- Track 3: SH_OP_ATOMIC_ADD_U32 (dst = atomic_add(buf[imm32][src0], src1)) ----
            if t0:32 == shir.SH_OP_ATOMIC_ADD_U32 then
                a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]     // buf_id
                a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a0:32 &= 0xff
                if a1:32 >=u a0:32 then
                    goto .fail
                end
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if t1:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                a0 = out_p
                a1:32 <<= 1                 // base_cslot = buf_id * 2
                a2:32 = src0_v:32
                a2:32 += IR3_REG_V0_BASE    // byte_off GPR
                a3:32 = mem32[stack + frame.scr0]
                invoke ir3_emit_addr64
                if res == 0 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE    // dst GPR (old value)
                a1:32 = mem32[stack + frame.scr0]
                a2:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a2:32 += IR3_REG_V0_BASE    // val GPR
                invoke ir3_enc_atomic_g_add_u32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .next_op
            end

            // ---- SH_OP_FS_OUT (70) / SH_OP_VS_EXPORT_PRIM_ID (73) — declarative (handled in prescan & metadata) ----
            if t0:32 == shir.SH_OP_FS_OUT then
                goto .next_op
            end
            if t0:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
                goto .next_op
            end

            // ---- SH_OP_ATOMIC_CAS_U32 (72): atomic.g.cmpxchg (Cat6 opc=21, data pair = [expected, desired]) ----
            if t0:32 == shir.SH_OP_ATOMIC_CAS_U32 then
                a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                a1:32 = a2:32
                a1:32 >>= 8
                a1:32 &= 0xff                       // buf_id
                a2:32 &= 0xff                       // desired_vreg
                a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a0:32 &= 0xff
                if a1:32 >=u a0:32 then
                    goto .fail
                end
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if dst_v:32 >=u 32 then
                    goto .fail
                end
                if src0_v:32 >=u 32 then
                    goto .fail
                end
                if t1:32 >=u 32 then
                    goto .fail
                end
                if a2:32 >=u 32 then
                    goto .fail
                end
                mem32[stack + frame.tmp_a] = t1:32  // expected_vreg
                mem32[stack + frame.tmp_b] = a2:32  // desired_vreg
                a0 = out_p
                a1:32 <<= 1                         // base_cslot = buf_id * 2
                a2:32 = src0_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = mem32[stack + frame.scr0]
                invoke ir3_emit_addr64
                if res == 0 then
                    goto .fail
                end
                // Adreno ir3 data pair: scr0+2 = expected, scr0+3 = desired (opposite of AMD!)
                a0:32 = mem32[stack + frame.scr0]
                a0:32 += 2
                a1:32 = mem32[stack + frame.tmp_a]
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_mov_gpr
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = mem32[stack + frame.scr0]
                a0:32 += 3
                a1:32 = mem32[stack + frame.tmp_b]
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_mov_gpr
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // atomic.g.cmpxchg.untyped.1d.u32.1.g r{dst+4}, r{scr0}, r{scr0+2} (cat6 opc=21, G=1, type=u32)
                movi @a1, (6 << 61) | (21 << 54) | (1 << 52) | (3 << 49) | 1
                a2 = dst_v
                a2 += IR3_REG_V0_BASE
                a2 &= 0xff
                a2 <<= 32
                a1 |= a2
                a2:32 = mem32[stack + frame.scr0]
                a3 = a2
                a3 &= 0xff
                a3 <<= 14
                a1 |= a3
                a2 += 2
                a2 &= 0xff
                a2 <<= 24
                a1 |= a2
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .next_op
            end

            // ---- SH_OP_ATOMIC_ADD_F32 (71): inline atomic.g.cmpxchg CAS loop + branchstack accounting ----
            if t0:32 == shir.SH_OP_ATOMIC_ADD_F32 then
                a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]     // buf_id
                a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
                a0:32 &= 0xff
                if a1:32 >=u a0:32 then
                    goto .fail
                end
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if dst_v:32 >=u 32 then
                    goto .fail
                end
                if src0_v:32 >=u 32 then
                    goto .fail
                end
                if t1:32 >=u 32 then
                    goto .fail
                end
                mem32[stack + frame.tmp_b] = t1:32  // val_vreg
                // Account for the 1 hardware branchstack level consumed by the CAS loop!
                a2:32 = mem32[stack + frame.cf_depth]
                a2:32 += 1
                a3:32 = mem32[stack + frame.max_cf_depth]
                if a2:32 >u a3:32 then
                    mem32[stack + frame.max_cf_depth] = a2:32
                end
                a0 = out_p
                a1:32 <<= 1                         // base_cslot = buf_id * 2
                a2:32 = src0_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = mem32[stack + frame.scr0]
                invoke ir3_emit_addr64
                if res == 0 then
                    goto .fail
                end
                // 1. ldg.u32 scr0+2, g[scr0] + (sy)nop
                a0:32 = mem32[stack + frame.scr0]
                a1:32 = a0:32
                a0:32 += 2
                invoke ir3_enc_ldg_u32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // 2. loop_hdr: (jp)nop
                t0 = mem64[out_p + Ir3Out.count]
                mem32[stack + frame.tmp_a] = t0:32
                invoke ir3_enc_jp_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // 3. add.f scr0+3, scr0+2, val_gpr + (rpt5)nop
                a0:32 = IR3_OPC_ADD_F
                a1:32 = 0
                a2:32 = mem32[stack + frame.scr0]
                a3:32 = a2:32
                a3:32 += 2
                a2:32 += 3
                a4:32 = mem32[stack + frame.tmp_b]
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // 4. atomic.g.cmpxchg scr0+3, g[scr0], scr0+2 (pair=[scr0+2(exp), scr0+3(des)], dst=scr0+3(old)) + (sy)(ss)nop
                movi @a1, (6 << 61) | (21 << 54) | (1 << 52) | (3 << 49) | 1
                a2:32 = mem32[stack + frame.scr0]
                a3 = a2
                a3 &= 0xff
                a3 <<= 14
                a1 |= a3
                a3 = a2
                a3 += 2
                a3 &= 0xff
                a3 <<= 24
                a1 |= a3
                a2 += 3
                a2 &= 0xff
                a2 <<= 32
                a1 |= a2
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // 5. cmps.u.ne p0.x, scr0+3, scr0+2; mov scr0+2, scr0+3; (rpt5)nop
                a0:32 = IR3_OPC_CMPS_U
                a1:32 = shir.SH_CMP_NE
                a2:32 = IR3_REG_P0_X
                a3:32 = mem32[stack + frame.scr0]
                a4:32 = a3:32
                a3:32 += 3
                a4:32 += 2
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = mem32[stack + frame.scr0]
                a1:32 = a0:32
                a0:32 += 2
                a1:32 += 3
                invoke ir3_enc_mov_gpr
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // 6. br p0.x, #(loop_hdr - cur_idx); (jp)nop; mov dst, scr0+2; (rpt3)nop
                a2 = mem64[out_p + Ir3Out.count]
                a1:32 = mem32[stack + frame.tmp_a]
                a1:32 -= a2:32
                a0:32 = 0                           // inv1 = 0 (branch if p0.x true)
                invoke ir3_enc_br
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                invoke ir3_enc_jp_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = mem32[stack + frame.scr0]
                a1:32 += 2
                invoke ir3_enc_mov_gpr
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- Track 3: SH_OP_SHARED_BYTES (declare workgroup shared memory size 4..32768) ----
            if t0:32 == shir.SH_OP_SHARED_BYTES then
                a0:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                if a0:32 == 0 then
                    goto .next_op
                end
                a1:32 = a0:32
                a1:32 &= 3
                if a1:32 ~= 0 then
                    goto .fail
                end
                a1:32 = shir.SH_MAX_SHARED_BYTES
                if a0:32 >u a1:32 then
                    goto .fail
                end
                a0:32 += 1023
                a0:32 >>= 10                // shared_kib = ceil(bytes / 1024) (1..32)
                a1:32 = mem32[stack + frame.shared_kib]
                if a0:32 >u a1:32 then
                    mem32[stack + frame.shared_kib] = a0:32
                end
                goto .next_op
            end

            // ---- Track 4: SH_OP_BARY_F (dst = bary.f(vpc_slot=src0, ei=imm32&1)) ----
            if t0:32 == shir.SH_OP_BARY_F then
                a0:32 = mem32[stack + frame.saw_bary_ei]
                if a0:32 ~= 0 then
                    goto .fail              // reject bary after (ei) VPC release!
                end
                if dst_v:32 >=u shir.VREG_MAX then
                    goto .fail
                end
                if src0_v:32 >=u 64 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = src0_v:32
                a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                a2:32 &= 1
                if a2:32 ~= 0 then
                    mem32[stack + frame.saw_bary_ei] = a2:32
                end
                invoke ir3_enc_bary_f
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .emit_alu_sync
            end

            // ---- Track 5: SH_OP_SAMPLE_TEX2D & extended ops delegated to ir3_lower_ext_op ----
            a0 = out_p
            a1 = op_p
            a2:32 = mem32[stack + frame.scr0]
            t1:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
            t1:32 >>= 8
            t1:32 <<= 16
            a2:32 |= t1:32                  // pass stage in upper 16 bits of arg2
            invoke ir3_lower_ext_op
            if res == 0 then
                goto .fail
            end
            goto .next_op

        .emit_alu_sync:
            a0:32 = 3                       // (rpt3)nop: covers A7xx ALU-to-ALU latency
            a1:32 = 0
            a2:32 = 0
            invoke ir3_enc_nop
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .fail
            end

        .next_op:
            t0 = mem64[stack + frame.op_idx]
            t0 += 1
            mem64[stack + frame.op_idx] = t0
            goto .op_lp

        .finish:
            // Reject unclosed structured control flow at end of IR stream
            t0:32 = mem32[stack + frame.cf_depth]
            if t0:32 ~= 0 then
                goto .fail
            end
            // If IR omitted SH_OP_END, append (sy)(ss)nop + end automatically (GENERATED)
            t0:32 = mem32[stack + frame.saw_end]
            if t0:32 == 0 then
                movi @t0:32, shir.SHPROV_NONE
                mem32[out_p + Ir3Out.cur_op] = t0:32
                t0:32 = shir.SHPROV_FLG_GENERATED
                mem32[out_p + Ir3Out.cur_flags] = t0:32
                a0:32 = 0
                a1:32 = 1
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                invoke ir3_enc_end
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
            end

            // Pad with at least 4 trailing NOPs and round up to 16-instruction (128B) alignment
            movi @t0:32, shir.SHPROV_NONE
            mem32[out_p + Ir3Out.cur_op] = t0:32
            t0:32 = shir.SHPROV_FLG_GENERATED | shir.SHPROV_FLG_PADDING
            mem32[out_p + Ir3Out.cur_flags] = t0:32
            // Reuse op_p (abi.s1) as target_insns
            op_p = mem64[out_p + Ir3Out.count]
            op_p += 4
            op_p += IR3_INSTR_ALIGN - 1
            op_p >>= 4
            op_p <<= 4                      // target_insns = align_up(count + 4, 16)
        .pad_lp:
            t0 = mem64[out_p + Ir3Out.count]
            if t0 >=u op_p then
                goto .fill_meta
            end
            a0:32 = 0
            a1:32 = 0
            a2:32 = 0
            invoke ir3_enc_nop
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .fail
            end
            goto .pad_lp

        .fill_meta:
            // Populate portable ShaderArtifact (reuse dst_v = abi.s2 as art_p)
            dst_v = mem64[stack + frame.art_ptr]
            a1 = op_p
            a1 <<= 3                        // code_bytes = target_insns * 8
            mem64[dst_v + shir.ShaderArtifact.code_bytes] = a1
            a2 = op_p
            a2 >>= 4                        // instr_units = target_insns / 16
            mem32[dst_v + shir.ShaderArtifact.instr_units] = a2:32
            a2:32 = mem32[stack + frame.full_regs]
            mem32[dst_v + shir.ShaderArtifact.full_regs] = a2:32
            a3:32 = mem32[stack + frame.max_cslot]
            a2:32 = 4                       // 4 vec4s = 16 scalar consts (default)
            if a3:32 >=u 16 then
                a2:32 = 8                   // widen to 8 vec4s if cslot >= 16
            end
            mem32[dst_v + shir.ShaderArtifact.const_vec4s] = a2:32
            a2:32 = 0
            mem32[dst_v + shir.ShaderArtifact.buf_cbase] = a2:32
            a2:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
            a2:32 &= 0xff
            a2:32 <<= 1                     // user_cbase = num_bufs * 2
            mem32[dst_v + shir.ShaderArtifact.user_cbase] = a2:32
            a2:32 = mem32[stack + frame.max_cf_depth]
            a2:32 <<= 1                     // hw branchstack = max_cf_depth * 2
            if a2:32 >u 64 then
                a2:32 = 64
            end
            a3:32 = mem32[stack + frame.shared_kib]
            a3:32 <<= 8
            a2:32 |= a3:32                  // flags[15:8] = shared_kib (0..32) for CS
            a3:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
            a3:32 >>= 8
            if a3:32 == shir.SH_STAGE_FRAGMENT then
                a3:32 = mem32[stack + frame.mrt_cfg]
                t0:32 = a3:32
                t0:32 &= 0xf
                if t0:32 ~= 0 then
                    t0:32 <<= 8
                    a2:32 |= t0:32          // flags[11:8]  = active MRT mask
                    a3:32 >>= 8
                    a3:32 &= 0xffff
                    a3:32 <<= 12
                    a2:32 |= a3:32          // flags[27:12] = 4x4-bit MRT formats
                end
            end
            mem32[dst_v + shir.ShaderArtifact.flags] = a2:32

            // Emit register allocation records if prov sink is active
            // Reuse out_p=prov, op_p=code_bytes, dst_v=limit, src0_v=idx
            out_p = mem64[out_p + Ir3Out.prov]
            if out_p ~= 0 then
                op_p = mem64[dst_v + shir.ShaderArtifact.code_bytes]
                dst_v:32 = mem32[stack + frame.max_vreg]
                src0_v:32 = 0
            .ir3_rv_lp:
                if src0_v:32 >u dst_v:32 then
                    goto .ir3_rs
                end
                a0 = out_p
                a1:32 = 0
                a2:32 = op_p:32
                a3:32 = src0_v:32
                a3:32 |= shir.SHREG_CLS_IR3_FULL << 16
                a4:32 = src0_v:32
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_reg_push
                src0_v:32 += 1
                goto .ir3_rv_lp
            .ir3_rs:
                dst_v:32 = mem32[stack + frame.scr0]
                src0_v:32 = 0
            .ir3_rs_lp:
                if src0_v:32 >=u 4 then
                    goto .ir3_ok
                end
                a0 = out_p
                a1:32 = 0
                a2:32 = op_p:32
                movi @a3:32, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_IR3_FULL << 16) | (shir.SHREG_FLG_SCRATCH << 24)
                a4:32 = dst_v:32
                a4:32 += src0_v:32
                invoke ir3_reg_push
                src0_v:32 += 1
                goto .ir3_rs_lp
            end

        .ir3_ok:
            res = 1
            goto .ret_ok

        .fail:
            res = 0
        .ret_ok:
        end
        ret
    end

// ir3_lower_ext_op(arg0=Ir3Out*, arg1=ShaderIrOp*, arg2=scr0) -> ret0=1 ok / 0 fail
// Lowers extended ops: SH_OP_F16_LO/HI/PACK (53..55), SH_OP_DDX/DDY (56..57), SH_OP_CMP (58),
// SH_OP_FADD..FRSUB_IMM (59..64), SH_OP_FMAMK/FMAAK/FNMA/FSIN_TURN/FCOS_TURN (65..69).
ir3_lower_ext_op:
    do
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stage_v: u32), align 16
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
            let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
            let out_p @ abi.s0, op_p @ abi.s1, scr0_g @ abi.s2, dst_v @ abi.s3, src0_v @ abi.s4

            out_p = a0
            op_p = a1
            t0:32 = a2:32
            t0:32 >>= 16
            mem32[stack + frame.stage_v] = t0:32
            scr0_g:32 = a2:32
            scr0_g:32 &= 0xffff
            t0:32 = mem8[op_p + shir.ShaderIrOp.op]
            dst_v:32 = mem8[op_p + shir.ShaderIrOp.dst]
            src0_v:32 = mem8[op_p + shir.ShaderIrOp.src0]
            if dst_v:32 >=u 32 then
                goto .fail
            end
            if src0_v:32 >=u 32 then
                goto .fail
            end

            // SH_OP_MUL_U32 (6): exact 32x32->low32 via 3x 16x16->32 mull.u decomposition
            if t0:32 == shir.SH_OP_MUL_U32 then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if t1:32 >=u 32 then
                    goto .fail
                end
                // scr0 = mull.u(a, b) = a_lo * b_lo
                a0:32 = IR3_OPC_MULL_U
                a1:32 = 0
                a2:32 = scr0_g:32
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = t1:32
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // scr1 = shr.b(a, 16) = a_hi
                a0:32 = IR3_OPC_SHR_B
                a1:32 = 0
                a2:32 = scr0_g:32
                a2:32 += 1
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = 0x2000 | 16
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // scr3 = shr.b(b, 16) = b_hi
                a0:32 = IR3_OPC_SHR_B
                a1:32 = 0
                a2:32 = scr0_g:32
                a2:32 += 3
                a3:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a3:32 += IR3_REG_V0_BASE
                a4:32 = 0x2000 | 16
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // scr1 = mull.u(scr1, b) = a_hi * b_lo
                a0:32 = IR3_OPC_MULL_U
                a1:32 = 0
                a2:32 = scr0_g:32
                a2:32 += 1
                a3:32 = a2:32
                a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // scr2 = mull.u(a, scr3) = a_lo * b_hi
                a0:32 = IR3_OPC_MULL_U
                a1:32 = 0
                a2:32 = scr0_g:32
                a4:32 = a2:32
                a4:32 += 3
                a2:32 += 2
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // scr2 = add.u(scr1, scr2) = a_hi*b_lo + a_lo*b_hi
                a0:32 = IR3_OPC_ADD_U
                a1:32 = 0
                a2:32 = scr0_g:32
                a3:32 = a2:32
                a3:32 += 1
                a2:32 += 2
                a4:32 = a2:32
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // scr2 = shl.b(scr2, 16)
                a0:32 = IR3_OPC_SHL_B
                a1:32 = 0
                a2:32 = scr0_g:32
                a2:32 += 2
                a3:32 = a2:32
                a4:32 = 0x2000 | 16
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                // dst = add.u(scr0, scr2)
                a0:32 = IR3_OPC_ADD_U
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = scr0_g:32
                a4:32 = scr0_g:32
                a4:32 += 2
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            // SH_OP_FMA (23) / SH_OP_SELECT (52)
            if t0:32 == shir.SH_OP_FMA then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                if t1:32 >=u 32 then
                    goto .fail
                end
                if a3:32 >=u 32 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                a2:32 = t1:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 += IR3_REG_V0_BASE
                goto .do_mad
            end
            if t0:32 == shir.SH_OP_SELECT then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                if t1:32 >=u 32 then
                    goto .fail
                end
                if a3:32 >=u 32 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = t1:32
                a1:32 += IR3_REG_V0_BASE    // src1 = true val
                a2:32 = src0_v:32
                a2:32 += IR3_REG_V0_BASE    // src2 = cond
                a3:32 += IR3_REG_V0_BASE    // src3 = false val
                invoke ir3_enc_sel_b32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            // Cat4 SFU: FRCP(26), FRSQ(27), FSQRT(28), FSIN(47), FCOS(48), FEXP2(49), FLOG2(50)
            if t0:32 >=u shir.SH_OP_FRCP then
                if t0:32 <=u shir.SH_OP_FSQRT then
                    goto .do_cat4
                end
            end
            if t0:32 >=u shir.SH_OP_FSIN then
                if t0:32 <=u shir.SH_OP_FLOG2 then
                .do_cat4:
                    a0:32 = 5
                    a1:32 = 0
                    a2:32 = 0
                    invoke ir3_enc_nop
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    t0:32 = mem8[op_p + shir.ShaderIrOp.op]
                    a0:32 = IR3_CAT4_RCP
                    if t0:32 == shir.SH_OP_FRSQ then
                        a0:32 = IR3_CAT4_RSQ
                    elseif t0:32 == shir.SH_OP_FSQRT then
                        a0:32 = IR3_CAT4_SQRT
                    elseif t0:32 == shir.SH_OP_FLOG2 then
                        a0:32 = IR3_CAT4_LOG2
                    elseif t0:32 == shir.SH_OP_FEXP2 then
                        a0:32 = IR3_CAT4_EXP2
                    elseif t0:32 == shir.SH_OP_FSIN then
                        a0:32 = IR3_CAT4_SIN
                    elseif t0:32 == shir.SH_OP_FCOS then
                        a0:32 = IR3_CAT4_COS
                    end
                    a1:32 = dst_v:32
                    a1:32 += IR3_REG_V0_BASE
                    a2:32 = src0_v:32
                    a2:32 += IR3_REG_V0_BASE
                    invoke ir3_enc_cat4
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                    a0:32 = 0
                    a1:32 = 0
                    a2:32 = 1
                    invoke ir3_enc_nop
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    goto .done
                end
            end

            // SH_OP_FFRACT (51): floor.f scr0, src0; (rpt5)nop; add.f dst, src0, -scr0
            if t0:32 == shir.SH_OP_FFRACT then
                a0:32 = IR3_OPC_FLOOR_F
                a1:32 = 0
                a2:32 = scr0_g:32
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = 0
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = IR3_OPC_ADD_F
                a1:32 = 0x20
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = scr0_g:32
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            // SH_OP_LOAD_SHARED_U32 (40)
            if t0:32 == shir.SH_OP_LOAD_SHARED_U32 then
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_ldl_u32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                goto .done
            end

            // SH_OP_STORE_SHARED_U32 (41)
            if t0:32 == shir.SH_OP_STORE_SHARED_U32 then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if t1:32 >=u 32 then
                    goto .fail
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = src0_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_stl_u32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 0
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                goto .done
            end

            // SH_OP_BARRIER (42)
            if t0:32 == shir.SH_OP_BARRIER then
                invoke ir3_enc_fence_glrw
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                invoke ir3_enc_bar_glrw
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 1
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                goto .done
            end

            // SH_OP_SAMPLE_TEX2D (46)
            if t0:32 == shir.SH_OP_SAMPLE_TEX2D then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                if dst_v:32 >=u 29 then
                    goto .fail
                end
                if t1:32 >=u 32 then
                    goto .fail
                end
                if a2:32 >=u shir.TEX_MAX then
                    goto .fail
                end
                a0:32 = scr0_g:32
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_mov_gpr
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = scr0_g:32
                a0:32 += 1
                a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a1:32 += IR3_REG_V0_BASE
                invoke ir3_enc_mov_gpr
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                t1:32 = mem32[stack + frame.stage_v]
                if t1:32 ~= shir.SH_STAGE_FRAGMENT then
                    // Explicit LOD 0.0f in scr0_g + 2 for Compute & Vertex stages!
                    a0:32 = scr0_g:32
                    a0:32 += 2
                    a1:32 = 0
                    invoke ir3_enc_mov_imm
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                t1:32 = mem32[stack + frame.stage_v]
                if t1:32 ~= shir.SH_STAGE_FRAGMENT then
                    // Cat5 saml.f32 (opc=5, explicit LOD in SRC2 = scr0_g + 2)
                    movi @a1, (5 << 61) | (5 << 54) | (1 << 44) | (0xf << 40) | 1
                    a2 = dst_v
                    a2 += IR3_REG_V0_BASE
                    a2 &= 0xff
                    a2 <<= 32
                    a1 |= a2
                    a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                    a2 &= 0xf
                    a3 = a2
                    a3 <<= 21               // SAMP (bits 24:21)
                    a1 |= a3
                    a2 <<= 25               // TEX  (bits 31:25)
                    a1 |= a2
                    a2 = scr0_g
                    a2 &= 0xff
                    a3 = a2
                    a3 += 2
                    a3 &= 0xff
                    a3 <<= 9                // SRC2 = LOD reg (bits 16:9)
                    a1 |= a3
                    a2 <<= 1                // SRC1 = UV pair (bits 8:1)
                    a1 |= a2
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                else
                    a0:32 = dst_v:32
                    a0:32 += IR3_REG_V0_BASE
                    a1:32 = scr0_g:32
                    a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                    invoke ir3_enc_sam_f32
                    a1 = res
                    a0 = out_p
                    invoke ir3_push
                    if res == 0 then
                        goto .fail
                    end
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                goto .done
            end

            // SH_OP_F16_LO_TO_F32 (53) / F16_HI_TO_F32 (54) / PACK_F16 (55)
            if t0:32 == shir.SH_OP_F16_LO_TO_F32 then
                a0:32 = scr0_g:32
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                a2:32 = IR3_TYPE_U32
                a3:32 = IR3_TYPE_U16
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = scr0_g:32
                a2:32 = IR3_TYPE_F16
                a3:32 = IR3_TYPE_F32
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            if t0:32 == shir.SH_OP_F16_HI_TO_F32 then
                a0:32 = IR3_OPC_SHR_B
                a1:32 = 0
                a2:32 = scr0_g:32
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = 0x2010
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = scr0_g:32
                a1:32 = scr0_g:32
                a2:32 = IR3_TYPE_U32
                a3:32 = IR3_TYPE_U16
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = scr0_g:32
                a2:32 = IR3_TYPE_F16
                a3:32 = IR3_TYPE_F32
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            if t0:32 == shir.SH_OP_PACK_F16 then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if t1:32 >=u 32 then
                    goto .fail
                end
                a0:32 = scr0_g:32
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                a2:32 = IR3_TYPE_F32
                a3:32 = IR3_TYPE_F16
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = scr0_g:32
                a0:32 += 1
                a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a1:32 += IR3_REG_V0_BASE
                a2:32 = IR3_TYPE_F32
                a3:32 = IR3_TYPE_F16
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = scr0_g:32
                a1:32 = scr0_g:32
                a2:32 = IR3_TYPE_U16
                a3:32 = IR3_TYPE_U32
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = scr0_g:32
                a0:32 += 1
                a1:32 = a0:32
                a2:32 = IR3_TYPE_U16
                a3:32 = IR3_TYPE_U32
                invoke ir3_enc_cov
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = IR3_OPC_SHL_B
                a1:32 = 0
                a2:32 = scr0_g:32
                a2:32 += 1
                a3:32 = a2:32
                a4:32 = 0x2010
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = IR3_OPC_OR_B
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = scr0_g:32
                a4:32 = scr0_g:32
                a4:32 += 1
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            // SH_OP_DDX (56) / SH_OP_DDY (57) -> Cat5 dsx.f32 / dsy.f32 + (sy)nop
            if t0:32 == shir.SH_OP_DDX then
                t1:32 = 0x16
                goto .do_dxy
            end
            if t0:32 == shir.SH_OP_DDY then
                t1:32 = 0x17
            .do_dxy:
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                a0 &= 0xff
                a1 &= 0xff
                t1 &= 0x1f
                movi @a3, (5 << 61) | (1 << 44) | (1 << 40) | 1
                t1 <<= 54
                a3 |= t1
                a0 <<= 32
                a3 |= a0
                a1 <<= 1
                a3 |= a1
                a1 = a3
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 0
                a1:32 = 1
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                goto .done
            end

            // SH_OP_CMP (58)
            if t0:32 == shir.SH_OP_CMP then
                a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if a4:32 >=u 32 then
                    goto .fail
                end
                t1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                a1:32 = t1:32
                a1:32 &= 0xff
                t1:32 >>= 8
                if a1:32 >=u shir.SH_CMP_COUNT then
                    goto .fail
                end
                if t1:32 >=u shir.SH_CMPTYPE_COUNT then
                    goto .fail
                end
                a0:32 = IR3_OPC_CMPS_U
                if t1:32 == shir.SH_CMPTYPE_F32 then
                    a0:32 = IR3_OPC_CMPS_F
                elseif t1:32 == shir.SH_CMPTYPE_S32 then
                    a0:32 = IR3_OPC_CMPS_S
                end
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 += IR3_REG_V0_BASE
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            // SH_OP_FNMA (67)
            if t0:32 == shir.SH_OP_FNMA then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if t1:32 >=u 32 then
                    goto .fail
                end
                t1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                if t1:32 >=u 32 then
                    goto .fail
                end
                a0:32 = scr0_g:32
                movi @a1:32, 0x80000000
                invoke ir3_enc_mov_imm
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = IR3_OPC_XOR_B
                a1:32 = 0
                a2:32 = scr0_g:32
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = scr0_g:32
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = scr0_g:32
                a2:32 = mem8[op_p + shir.ShaderIrOp.src1]
                a2:32 += IR3_REG_V0_BASE
                a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
                a3:32 += IR3_REG_V0_BASE
                goto .do_mad
            end

            // SH_OP_FSIN_TURN (68) / SH_OP_FCOS_TURN (69)
            if t0:32 == shir.SH_OP_FSIN_TURN then
                goto .do_trig_turn
            end
            if t0:32 == shir.SH_OP_FCOS_TURN then
            .do_trig_turn:
                a0:32 = scr0_g:32
                movi @a1:32, 0x40c90fdb
                invoke ir3_enc_mov_imm
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 3
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = IR3_OPC_MUL_F
                a1:32 = 0
                a2:32 = scr0_g:32
                a3:32 = src0_v:32
                a3:32 += IR3_REG_V0_BASE
                a4:32 = scr0_g:32
                invoke ir3_enc_cat2
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                a0:32 = 5
                a1:32 = 0
                a2:32 = 0
                invoke ir3_enc_nop
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                t0:32 = mem8[op_p + shir.ShaderIrOp.op]
                a0:32 = IR3_CAT4_SIN
                if t0:32 == shir.SH_OP_FCOS_TURN then
                    a0:32 = IR3_CAT4_COS
                end
                a1:32 = dst_v:32
                a1:32 += IR3_REG_V0_BASE
                a2:32 = scr0_g:32
                invoke ir3_enc_cat4
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            // SH_OP_FADD_IMM (59) .. SH_OP_FMAAK (66)
            if t0:32 <u shir.SH_OP_FADD_IMM then
                goto .fail
            end
            if t0:32 >u shir.SH_OP_FMAAK then
                goto .fail
            end
            a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
            if t0:32 == shir.SH_OP_FSUB_IMM then
                a1:32 ~= 0x80000000
            end
            a0:32 = scr0_g:32
            invoke ir3_enc_mov_imm
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .fail
            end
            a0:32 = 3
            a1:32 = 0
            a2:32 = 0
            invoke ir3_enc_nop
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .fail
            end
            t0:32 = mem8[op_p + shir.ShaderIrOp.op]
            if t0:32 >=u shir.SH_OP_FMAMK then
                t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
                if t1:32 >=u 32 then
                    goto .fail
                end
                a0:32 = dst_v:32
                a0:32 += IR3_REG_V0_BASE
                a1:32 = src0_v:32
                a1:32 += IR3_REG_V0_BASE
                if t0:32 == shir.SH_OP_FMAMK then
                    a2:32 = scr0_g:32
                    a3:32 = t1:32
                    a3:32 += IR3_REG_V0_BASE
                else
                    a2:32 = t1:32
                    a2:32 += IR3_REG_V0_BASE
                    a3:32 = scr0_g:32
                end
            .do_mad:
                invoke ir3_enc_mad_f32
                a1 = res
                a0 = out_p
                invoke ir3_push
                if res == 0 then
                    goto .fail
                end
                goto .alu_sync
            end

            // Cat2 f32 imm ops: FADD_IMM, FSUB_IMM, FMUL_IMM, FMIN_IMM, FMAX_IMM, FRSUB_IMM
            a0:32 = IR3_OPC_ADD_F
            if t0:32 == shir.SH_OP_FRSUB_IMM then
                a1:32 = 0
                a2:32 = dst_v:32
                a2:32 += IR3_REG_V0_BASE
                a3:32 = scr0_g:32
                a4:32 = src0_v:32
                a4:32 += IR3_REG_V0_BASE
                a4:32 |= 0x4000
                goto .c2_emit
            end
            if t0:32 == shir.SH_OP_FMUL_IMM then
                a0:32 = IR3_OPC_MUL_F
            elseif t0:32 == shir.SH_OP_FMIN_IMM then
                a0:32 = IR3_OPC_MIN_F
            elseif t0:32 == shir.SH_OP_FMAX_IMM then
                a0:32 = IR3_OPC_MAX_F
            end
            a1:32 = 0
            a2:32 = dst_v:32
            a2:32 += IR3_REG_V0_BASE
            a3:32 = src0_v:32
            a3:32 += IR3_REG_V0_BASE
            a4:32 = scr0_g:32
        .c2_emit:
            invoke ir3_enc_cat2
            a1 = res
            a0 = out_p
            invoke ir3_push
            if res == 0 then
                goto .fail
            end

        .alu_sync:
            a0:32 = 3
            a1:32 = 0
            a2:32 = 0
            invoke ir3_enc_nop
            a1 = res
            a0 = out_p
            invoke ir3_push
            goto .done

        .fail:
            res = 0
        .done:
        end
        ret
    end

end
end
