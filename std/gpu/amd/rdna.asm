// std/gpu/amd/rdna.asm — Layer 1: AMD RDNA 2 (GFX10.3 / gfx1030) & RDNA 3 (GFX11 / gfx1100) Wave32 ISA Lowering Backend (AArch64)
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
// All routines are contract-verified by kyogre advise --contracts.

if_arch aarch64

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
// Machine-Checkable Contracts
// ============================================================================

contract rdna_push
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, x4, flags
    stack_max 16
    stack_net 0
end

contract rdna_push2
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x3, x4, x5, flags
    stack_max 16
    stack_net 0
end

contract rdna_push_pair
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x3, x4, x5, flags
    stack_max 16
    stack_net 0
end

contract rdna_reg_push
    inputs    x0, x1, x2, x3, x4
    outputs   none
    clobbers  x5, x6, x7, flags
    stack_max 0
    stack_net 0
end

contract rdna_enc_vop1
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract rdna_enc_vop2
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1, x2, x3
    stack_max 0
    stack_net 0
end

contract rdna_enc_vop3
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0, x1
    clobbers  x2, x3, x4, x5, x6
    stack_max 0
    stack_net 0
end

contract rdna_enc_vcmp
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1, x2, x3, x4, x5, x6, flags
    stack_max 0
    stack_net 0
end

contract rdna_inline_imm
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract rdna_emit_mov_imm
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 32
    stack_net 0
end

contract rdna_emit_buf_addr
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x8, flags
    stack_max 48
    stack_net 0
end

contract rdna_patch_branch
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x3, x4, x5, flags
    stack_max 0
    stack_net 0
end

contract rdna_lower_shader_ir_prov
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 512
    stack_net 0
end

contract rdna_lower_shader_ir_gen
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 512
    stack_net 0
end

contract rdna_lower_shader_ir
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 512
    stack_net 0
end

contract rdna3_lower_shader_ir
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 512
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// rdna_push(x0=RdnaOut*, w1=dword) -> x0=1 ok / 0 overflow
rdna_push:
    ldr x2, [x0, RdnaOut.count]
    ldr x3, [x0, RdnaOut.cap]
    cmp x2, x3
    b.hs .ovf
    ldr x4, [x0, RdnaOut.base]
    str w1, [x4, x2, lsl 2]
    add x3, x2, 1
    str x3, [x0, RdnaOut.count]
    ldr x3, [x0, RdnaOut.prov]
    cbz x3, .ok
    ldr x4, [x3, shir.ShaderProvSink.recs]
    cbz x4, .ok
    stp x5, x6, [sp, -16]!
    ldr x5, [x3, shir.ShaderProvSink.rec_cnt]
    ldr x6, [x3, shir.ShaderProvSink.rec_cap]
    cmp x5, x6
    b.hs .p_done
    add x4, x4, x5, lsl 4
    lsl w2, w2, 2
    str w2, [x4, shir.ShaderProvRec.byte_off]
    mov w6, 4
    str w6, [x4, shir.ShaderProvRec.byte_len]
    ldr w6, [x0, RdnaOut.cur_op]
    str w6, [x4, shir.ShaderProvRec.ir_op_idx]
    ldr w6, [x0, RdnaOut.cur_flags]
    str w6, [x4, shir.ShaderProvRec.flags]
    add x5, x5, 1
    str x5, [x3, shir.ShaderProvSink.rec_cnt]
.p_done:
    ldp x5, x6, [sp], 16
.ok:
    mov x0, 1
    ret
.ovf:
    mov x0, 0
    ret

// rdna_push2(x0=RdnaOut*, w1=lo, w2=hi) -> x0=1 ok / 0 overflow
// Emits one 8-byte (2-dword) instruction.
rdna_push2:
    ldr x3, [x0, RdnaOut.count]
    add x4, x3, 2
    ldr x5, [x0, RdnaOut.cap]
    cmp x4, x5
    b.hi .ovf
    ldr x5, [x0, RdnaOut.base]
    str w1, [x5, x3, lsl 2]
    add x5, x5, x3, lsl 2
    str w2, [x5, 4]
    str x4, [x0, RdnaOut.count]
    ldr x4, [x0, RdnaOut.prov]
    cbz x4, .ok
    ldr x5, [x4, shir.ShaderProvSink.recs]
    cbz x5, .ok
    stp x6, x7, [sp, -16]!
    ldr x6, [x4, shir.ShaderProvSink.rec_cnt]
    ldr x7, [x4, shir.ShaderProvSink.rec_cap]
    cmp x6, x7
    b.hs .p2_done
    add x5, x5, x6, lsl 4
    lsl w3, w3, 2
    str w3, [x5, shir.ShaderProvRec.byte_off]
    mov w7, 8
    str w7, [x5, shir.ShaderProvRec.byte_len]
    ldr w7, [x0, RdnaOut.cur_op]
    str w7, [x5, shir.ShaderProvRec.ir_op_idx]
    ldr w7, [x0, RdnaOut.cur_flags]
    str w7, [x5, shir.ShaderProvRec.flags]
    add x6, x6, 1
    str x6, [x4, shir.ShaderProvSink.rec_cnt]
.p2_done:
    ldp x6, x7, [sp], 16
.ok:
    mov x0, 1
    ret
.ovf:
    mov x0, 0
    ret

// rdna_push_pair(x0=RdnaOut*, w1=insn0, w2=insn1) -> x0=1 ok / 0 overflow
// Emits two consecutive 4-byte instructions with distinct provenance entries.
rdna_push_pair:
    ldr x3, [x0, RdnaOut.count]
    add x4, x3, 2
    ldr x5, [x0, RdnaOut.cap]
    cmp x4, x5
    b.hi .ovf
    ldr x5, [x0, RdnaOut.base]
    str w1, [x5, x3, lsl 2]
    add x5, x5, x3, lsl 2
    str w2, [x5, 4]
    str x4, [x0, RdnaOut.count]
    ldr x4, [x0, RdnaOut.prov]
    cbz x4, .ok
    ldr x5, [x4, shir.ShaderProvSink.recs]
    cbz x5, .ok
    stp x6, x7, [sp, -16]!
    ldr x6, [x4, shir.ShaderProvSink.rec_cnt]
    ldr x7, [x4, shir.ShaderProvSink.rec_cap]
    add x3, x3, 0
    cmp x6, x7
    b.hs .pp_done
    add x5, x5, x6, lsl 4
    lsl w3, w3, 2
    str w3, [x5, shir.ShaderProvRec.byte_off]
    mov w7, 4
    str w7, [x5, shir.ShaderProvRec.byte_len]
    ldr w7, [x0, RdnaOut.cur_op]
    str w7, [x5, shir.ShaderProvRec.ir_op_idx]
    ldr w7, [x0, RdnaOut.cur_flags]
    str w7, [x5, shir.ShaderProvRec.flags]
    add x6, x6, 1
    ldr x7, [x4, shir.ShaderProvSink.rec_cap]
    cmp x6, x7
    b.hs .pp_sto
    add x5, x5, 16
    add w3, w3, 4
    str w3, [x5, shir.ShaderProvRec.byte_off]
    mov w7, 4
    str w7, [x5, shir.ShaderProvRec.byte_len]
    ldr w7, [x0, RdnaOut.cur_op]
    str w7, [x5, shir.ShaderProvRec.ir_op_idx]
    ldr w7, [x0, RdnaOut.cur_flags]
    str w7, [x5, shir.ShaderProvRec.flags]
    add x6, x6, 1
.pp_sto:
    str x6, [x4, shir.ShaderProvSink.rec_cnt]
.pp_done:
    ldp x6, x7, [sp], 16
.ok:
    mov x0, 1
    ret
.ovf:
    mov x0, 0
    ret

// rdna_reg_push(x0=ShaderProvSink*, w1=start_off, w2=end_off, w3=vreg|(cls<<16)|(flg<<24), w4=hw_reg)
rdna_reg_push:
    cbz x0, .rr_ret
    ldr x5, [x0, shir.ShaderProvSink.regs]
    cbz x5, .rr_ret
    ldr x6, [x0, shir.ShaderProvSink.reg_cnt]
    ldr x7, [x0, shir.ShaderProvSink.reg_cap]
    cmp x6, x7
    b.hs .rr_ret
    add x7, x5, x6, lsl 4
    str w1, [x7, shir.ShaderRegRec.start_off]
    str w2, [x7, shir.ShaderRegRec.end_off]
    str w3, [x7, shir.ShaderRegRec.vreg]
    str w4, [x7, shir.ShaderRegRec.hw_reg]
    add x6, x6, 1
    str x6, [x0, shir.ShaderProvSink.reg_cnt]
.rr_ret:
    ret

// rdna_enc_vop1(w0=op, w1=vdst, w2=src0_9bit) -> w0=dword
// 0x7e000000 | ((vdst & 0xff) << 17) | ((op & 0xff) << 9) | (src0 & 0x1ff)
rdna_enc_vop1:
    and w0, w0, 0xff
    and w1, w1, 0xff
    and w2, w2, 0x1ff
    lsl w0, w0, 9
    orr w0, w0, w1, lsl 17
    orr w0, w0, w2
    orr w0, w0, 0x7e000000
    ret

// rdna_enc_vop2(w0=op, w1=vdst, w2=src0_9bit, w3=vsrc1) -> w0=dword
// ((op & 0x3f) << 25) | ((vdst & 0xff) << 17) | ((vsrc1 & 0xff) << 9) | (src0 & 0x1ff)
rdna_enc_vop2:
    and w0, w0, 0x3f
    and w1, w1, 0xff
    and w2, w2, 0x1ff
    and w3, w3, 0xff
    lsl w0, w0, 25
    orr w0, w0, w1, lsl 17
    orr w0, w0, w3, lsl 9
    orr w0, w0, w2
    ret

// rdna_enc_vop3(w0=op10, w1=vdst, w2=sdst, w3=src0_9, w4=src1_9, w5=src2_9) -> (w0=lo, w1=hi)
// lo = 0xd4000000 | ((op10 & 0x3ff) << 16) | ((sdst & 0x7f) << 8) | (vdst & 0xff)
// hi = ((src2 & 0x1ff) << 18) | ((src1 & 0x1ff) << 9) | (src0 & 0x1ff)
rdna_enc_vop3:
    and w0, w0, 0x3ff
    and w1, w1, 0xff
    and w2, w2, 0x7f
    and w3, w3, 0x1ff
    and w4, w4, 0x1ff
    and w5, w5, 0x1ff
    lsl w0, w0, 16
    orr w0, w0, w2, lsl 8
    orr w0, w0, w1
    movi w6, 0xd4000000
    orr w0, w0, w6
    orr w1, w3, w4, lsl 9
    orr w1, w1, w5, lsl 18
    ret

// rdna_enc_vcmp(w0=cmp_op(0..5), w1=cmptype(0=u32,1=f32,2=s32), w2=vA, w3=vB, w4=gen) -> w0=VOPC dword
// Encodes GFX10/GFX11 Wave32 v_cmp_*_e32 vcc_lo, vA, vB:
//   0x7c000000 | (opc8 << 17) | ((vB & 0xff) << 9) | (0x100 + (vA & 0xff))
rdna_enc_vcmp:
    mov w6, w4                  // gen (10 or 11)
    mov w4, 1                   // LT
    cbz w0, .have_sub
    mov w4, 3                   // LE
    cmp w0, shir.SH_CMP_LE
    b.eq .have_sub
    mov w4, 4                   // GT
    cmp w0, shir.SH_CMP_GT
    b.eq .have_sub
    mov w4, 6                   // GE
    cmp w0, shir.SH_CMP_GE
    b.eq .have_sub
    mov w4, 2                   // EQ
    cmp w0, shir.SH_CMP_EQ
    b.eq .have_sub
    mov w4, 5
    cmp w1, shir.SH_CMPTYPE_F32
    b.ne .have_sub
    mov w4, 13
.have_sub:
    // Base opcode by cmptype & gen:
    //   GFX10: u32=0xc0, s32=0x80, f32=0x00
    //   GFX11: u32=0x48, s32=0x40, f32=0x10
    cmp w6, RDNA_GEN_3
    b.eq .base_g11
    mov w5, 0xc0
    cmp w1, shir.SH_CMPTYPE_U32
    b.eq .have_base
    mov w5, 0x00
    cmp w1, shir.SH_CMPTYPE_F32
    b.eq .have_base
    mov w5, 0x80
    b .have_base
.base_g11:
    mov w5, 0x48
    cmp w1, shir.SH_CMPTYPE_U32
    b.eq .have_base
    mov w5, 0x10
    cmp w1, shir.SH_CMPTYPE_F32
    b.eq .have_base
    mov w5, 0x40
.have_base:
    orr w4, w4, w5              // opc8
    and w2, w2, 0xff
    orr w2, w2, 0x100           // src0 = VGPR vA
    and w3, w3, 0xff
    lsl w0, w4, 17
    orr w0, w0, w3, lsl 9
    orr w0, w0, w2
    orr w0, w0, 0x7c000000
    ret

// rdna_inline_imm(w0=imm32) -> w0=src9 (hardware inline constant 0..64, -1..-16, +/-0.5/1/2/4, INV_2PI, or RDNA_SRC_LIT32)
rdna_inline_imm:
    cmp w0, 64
    b.hi .neg
    add w0, w0, RDNA_SRC_INT0
    ret
.neg:
    neg w1, w0
    cmp w1, 1
    b.lo .f32
    cmp w1, 16
    b.hi .f32
    add w0, w1, 192
    ret
.f32:
    movi w1, 0x3f000000
    cmp w0, w1
    b.ne .f1
    mov w0, 240
    ret
.f1:
    movi w1, 0xbf000000
    cmp w0, w1
    b.ne .f2
    mov w0, 241
    ret
.f2:
    movi w1, 0x3f800000
    cmp w0, w1
    b.ne .f3
    mov w0, 242
    ret
.f3:
    movi w1, 0xbf800000
    cmp w0, w1
    b.ne .f4
    mov w0, 243
    ret
.f4:
    movi w1, 0x40000000
    cmp w0, w1
    b.ne .f5
    mov w0, 244
    ret
.f5:
    movi w1, 0xc0000000
    cmp w0, w1
    b.ne .f6
    mov w0, 245
    ret
.f6:
    movi w1, 0x40800000
    cmp w0, w1
    b.ne .f7
    mov w0, 246
    ret
.f7:
    movi w1, 0xc0800000
    cmp w0, w1
    b.ne .f8
    mov w0, 247
    ret
.f8:
    movi w1, 0x3e22f983
    cmp w0, w1
    b.ne .lit
    mov w0, RDNA_SRC_INV_2PI
    ret
.lit:
    mov w0, RDNA_SRC_LIT32
    ret

// rdna_emit_mov_imm(x0=RdnaOut*, w1=vdst, w2=imm32) -> x0=1 ok / 0 fail
// Encodes RDNA 2/3 inline constants (0..64, -1..-16, +/-0.5/1.0/2.0/4.0, INV_2PI) as 4-byte VOP1!
rdna_emit_mov_imm:
    frame save x30, x19, x20, x21 align 16
        mov x19, x0
        mov w21, w1
        mov w20, w2
        mov w0, w20
        bl rdna_inline_imm
        mov w2, w0
        mov w1, w21
        mov w0, RDNA_VOP1_MOV_B32
        cmp w2, RDNA_SRC_LIT32
        b.eq .lit32
        bl rdna_enc_vop1
        mov w1, w0
        mov x0, x19
        bl rdna_push
        b .done
    .lit32:
        bl rdna_enc_vop1
        mov w1, w0
        mov w2, w20
        mov x0, x19
        bl rdna_push2
    .done:
    end
    ret

// rdna_emit_buf_addr(x0=RdnaOut*, w1=buf_id(0..3), w2=vOff, w3=vScr0) -> x0=1 ok / 0 fail
// Emits 64-bit address calculation into v[vScr0 : vScr0+1]:
//   v_add_co_u32    vScr0,   vcc_lo, s[buf_id*2],   vOff
//   v_add_co_ci_u32 vScr0+1, vcc_lo, s[buf_id*2+1], 0, vcc_lo
rdna_emit_buf_addr:
    frame save x30, x19, x20, x21 align 16
        mov x19, x0
        lsl w20, w1, 1          // sgpr_lo = buf_id * 2
        mov w21, w3             // vScr0

        // v_add_co_u32 vScr0, vcc_lo, s_lo, vOff
        mov w0, RDNA_VOP3_ADD_CO_U32
        mov w7, RDNA3_VOP3_ADD_CO_U32
        ldr x8, [x19, RdnaOut.gen]
        cmp w8, RDNA_GEN_3
        csel w0, w7, w0, eq
        mov w1, w21
        mov w3, w20             // src0 = sgpr_lo
        and w4, w2, 0xff
        orr w4, w4, 0x100       // src1 = VGPR vOff
        mov w2, RDNA_SGPR_VCC_LO
        mov w5, RDNA_SRC_INT0   // src2 = 0 (unused by add_co)
        bl rdna_enc_vop3
        mov w2, w1
        mov w1, w0
        mov x0, x19
        bl rdna_push2
        cbz x0, .done

        // v_add_co_ci_u32 vScr0+1, vcc_lo, s_hi, 0, vcc_lo
        mov w0, RDNA_VOP3_ADD_CO_CI
        mov w7, RDNA3_VOP3_ADD_CO_CI
        ldr x8, [x19, RdnaOut.gen]
        cmp w8, RDNA_GEN_3
        csel w0, w7, w0, eq
        add w1, w21, 1
        mov w2, RDNA_SGPR_VCC_LO
        add w3, w20, 1          // src0 = sgpr_hi
        mov w4, RDNA_SRC_INT0   // src1 = 0
        mov w5, RDNA_SGPR_VCC_LO // src2 = vcc_lo
        bl rdna_enc_vop3
        mov w2, w1
        mov w1, w0
        mov x0, x19
        bl rdna_push2
    .done:
    end
    ret

// rdna_patch_branch(x0=RdnaOut*, x1=branch_dw_idx, x2=target_dw_idx) -> x0=1 ok / 0 range error
// Patches low 16 bits of SOPP branch at branch_dw_idx with simm16 = target - (branch + 1).
rdna_patch_branch:
    add x3, x1, 1
    sub x3, x2, x3              // rel = target - (branch + 1)
    mov x4, -32768
    cmp x3, x4
    b.lt .bad
    mov x4, 32767
    cmp x3, x4
    b.gt .bad
    ldr x4, [x0, RdnaOut.base]
    ldr w5, [x4, x1, lsl 2]
    and w5, w5, 0xffff0000
    and w3, w3, 0xffff
    orr w5, w5, w3
    str w5, [x4, x1, lsl 2]
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

// rdna_lower_shader_ir(x0=ShaderIr*, x1=u32* out_buf, x2=out_cap_dwords, x3=ShaderArtifact* out_art) -> x0=1 ok / 0 fail
rdna_lower_shader_ir:
    mov w4, RDNA_GEN_2
    mov x5, 0
    b rdna_lower_shader_ir_prov

// rdna3_lower_shader_ir(x0=ShaderIr*, x1=u32* out_buf, x2=out_cap_dwords, x3=ShaderArtifact* out_art) -> x0=1 ok / 0 fail
rdna3_lower_shader_ir:
    mov w4, RDNA_GEN_3
    mov x5, 0
    b rdna_lower_shader_ir_prov

// rdna_lower_shader_ir_gen(x0=ShaderIr*, x1=u32* out_buf, x2=out_cap_dwords, x3=ShaderArtifact* out_art, w4=gen) -> x0=1/0
rdna_lower_shader_ir_gen:
    mov x5, 0
    // fall through into rdna_lower_shader_ir_prov

// rdna_lower_shader_ir_prov(x0=ShaderIr*, x1=u32* out_buf, x2=out_cap_dwords, x3=ShaderArtifact* out_art, w4=gen, x5=ShaderProvSink*_or_0) -> x0=1/0
rdna_lower_shader_ir_prov:
    frame save x30, x19..x28, locals(out: RdnaOut, cf_kind: u8[32], cf_idx: u32[32], cf_hdr: u32[32], lds_bytes: u64, stage: u32, vs_params: u32, max_vreg: u32), align 16
        cbz x0, .fail
        cbz x1, .fail
        cbz x2, .fail
        cbz x3, .fail
        mov x19, x0             // ShaderIr*
        mov x20, x3             // ShaderArtifact*
        mov w15, w4             // gen (10 or 11)
        str x15, [sp, frame.out + RdnaOut.gen]
        str x5,  [sp, frame.out + RdnaOut.prov]
        mov w14, shir.SHPROV_NONE
        str w14, [sp, frame.out + RdnaOut.cur_op]
        mov w14, shir.SHPROV_FLG_GENERATED
        str w14, [sp, frame.out + RdnaOut.cur_flags]

        // Support Compute (0), Vertex (1), and Fragment (2) stages
        ldr w4, [x19, shir.ShaderIr.num_bufs]
        lsr w5, w4, 8
        and w5, w5, 0xff
        cmp w5, shir.SH_STAGE_COUNT
        b.hs .fail
        str w5, [sp, frame.stage]
        mov w6, 1
        str w6, [sp, frame.vs_params]
        and w21, w4, 0xff       // num_bufs (0..4)
        cmp w21, shir.BUF_MAX
        b.hi .fail

        ldr x22, [x19, shir.ShaderIr.ops]
        ldr x23, [x19, shir.ShaderIr.count]
        cbz x22, .fail
        cbz x23, .fail

        // Init RdnaOut
        str x1,  [sp, frame.out + RdnaOut.base]
        str xzr, [sp, frame.out + RdnaOut.count]
        str x2,  [sp, frame.out + RdnaOut.cap]
        str xzr, [sp, frame.lds_bytes]

        // Pre-scan: find max referenced virtual register (0..95) to select tightest VGPR tier:
        //   <16 -> scr0=20 (24 VGPRs), <32 -> scr0=36 (40), <64 -> scr0=68 (72), <96 -> scr0=100 (104)
        mov w24, 0              // max_vreg
        mov x4, 0
    .prescan:
        cmp x4, x23
        b.hs .ps_done
        add x5, x22, x4, lsl 3
        ldrb w6, [x5, shir.ShaderIrOp.op]
        ldrb w7, [x5, shir.ShaderIrOp.dst]
        ldrb w8, [x5, shir.ShaderIrOp.src0]
        ldrb w9, [x5, shir.ShaderIrOp.src1]
        // Skip non-vreg ops
        cbz w6, .ps_nx
        cmp w6, shir.SH_OP_BARRIER
        b.eq .ps_nx
        cmp w6, shir.SH_OP_SHARED_BYTES
        b.eq .ps_nx
        cmp w6, shir.SH_OP_ELSE
        b.eq .ps_nx
        cmp w6, shir.SH_OP_ENDIF
        b.eq .ps_nx
        cmp w6, shir.SH_OP_WHILE_BEGIN
        b.eq .ps_nx
        cmp w6, shir.SH_OP_WHILE_END
        b.eq .ps_nx
        // Ops where dst is NOT a vreg: STORE_U32 (buf), STORE_SHARED_U32 (0), IF (0), WHILE_COND (0)
        cmp w6, shir.SH_OP_STORE_U32
        b.eq .ps_chk_s01
        cmp w6, shir.SH_OP_STORE_SHARED_U32
        b.eq .ps_chk_s01
        cmp w6, shir.SH_OP_IF
        b.eq .ps_chk_s01
        cmp w6, shir.SH_OP_WHILE_COND
        b.eq .ps_chk_s01
        // Track VS param export count from dst writes to v12..v19
        ldr w10, [sp, frame.stage]
        cmp w10, shir.SH_STAGE_VERTEX
        b.ne .ps_chk_dst16
        cmp w7, 12
        b.lo .ps_chk_dst16
        cmp w7, 20
        b.hs .ps_chk_dst16
        mov w11, 2
        cmp w7, 16
        mov w12, 3
        csel w11, w12, w11, hs
        ldr w12, [sp, frame.vs_params]
        cmp w11, w12
        csel w12, w11, w12, hi
        str w12, [sp, frame.vs_params]
    .ps_chk_dst16:
        mov w10, w7
        cmp w6, shir.SH_OP_SAMPLE_TEX2D
        b.ne .ps_chk_dst_max
        add w10, w7, 3
    .ps_chk_dst_max:
        cmp w10, w24
        csel w24, w10, w24, hi
    .ps_chk_s01:
        // Ops where src0 is NOT a vreg: MOV_IMM, MOV_UNIFORM, MOV_SYS, BARY_F (slot), LOAD_U32 (buf)
        cmp w6, shir.SH_OP_MOV_IMM
        b.eq .ps_nx
        cmp w6, shir.SH_OP_MOV_UNIFORM
        b.eq .ps_nx
        cmp w6, shir.SH_OP_MOV_SYS
        b.eq .ps_nx
        cmp w6, shir.SH_OP_BARY_F
        b.eq .ps_nx
        cmp w6, shir.SH_OP_LOAD_U32
        b.eq .ps_chk_s1
        cmp w8, w24
        csel w24, w8, w24, hi
    .ps_chk_s1_gate:
        // Ops where src1 is a vreg: binary ALU, STORE_U32, STORE_SHARED, ATOMIC_ADD, IF, WHILE_COND, FMA, SELECT
        cmp w6, shir.SH_OP_FMA
        b.eq .ps_chk_fma
        cmp w6, shir.SH_OP_FNMA
        b.eq .ps_chk_fma
        cmp w6, shir.SH_OP_SELECT
        b.eq .ps_chk_fma
        cmp w6, shir.SH_OP_ADD_U32
        b.lo .ps_nx
        cmp w6, shir.SH_OP_XOR_U32
        b.ls .ps_chk_s1
        cmp w6, shir.SH_OP_STORE_U32
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_FADD
        b.lo .ps_nx
        cmp w6, shir.SH_OP_FMAX
        b.ls .ps_chk_s1
        cmp w6, shir.SH_OP_IF
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_WHILE_COND
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_STORE_SHARED_U32
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_SAMPLE_TEX2D
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_PACK_F16
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_CMP
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_FMAMK
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_FMAAK
        b.eq .ps_chk_s1
        cmp w6, shir.SH_OP_ATOMIC_ADD_U32
        b.ne .ps_nx
    .ps_chk_s1:
        cmp w9, w24
        csel w24, w9, w24, hi
        b .ps_nx
    .ps_chk_fma:
        cmp w9, w24
        csel w24, w9, w24, hi
        ldr w10, [x5, shir.ShaderIrOp.imm32]
        cmp w10, w24
        csel w24, w10, w24, hi
    .ps_nx:
        add x4, x4, 1
        b .prescan
    .ps_done:
        str w24, [sp, frame.max_vreg]
        // Map max_vreg (w24) -> vScr0 (tight 8-VGPR RDNA2/3 hardware granule above 32 for max wave occupancy!)
        // Keeps exact 24/40 VGPR tiers below 32; above 32: full_regs = align_up(max_vreg + 9, 8), vScr0 = full_regs - 4.
        mov w10, RDNA_SCR0_LO
        cmp w24, 16
        b.lo .ps_set_tier
        mov w10, RDNA_SCR0_HI
        cmp w24, 32
        b.lo .ps_set_tier
        add w10, w24, 16
        and w10, w10, ~7
        sub w10, w10, 4
    .ps_set_tier:
        mov w24, w10

        // Main lowering loop: x25=op_idx, w26=cf_depth, w27=max_cf_depth, w28=saw_end
        mov x25, 0
        mov w26, 0
        mov w27, 0
        mov w28, 0

        // Fragment shader prologue:
        //   1) load hardware prim_mask (s6, right after USER_SGPR=6) into M0
        //   2) save exact triangle coverage mask in s7 (free in FS) and enter Whole-Quad Mode
        //      (s_wqm_b32 exec_lo, exec_lo) so helper lanes along triangle edges compute valid
        //      barycentrics & ALU values for ddx/ddy/fwidth (ds_swizzle_b32) and image_sample LOD!
        ldr w4, [sp, frame.stage]
        cmp w4, shir.SH_STAGE_FRAGMENT
        b.ne .op_lp
        add x0, sp, frame.out
        movi w1, 0xbefc0306     // GFX10: s_mov_b32 m0, s6
        movi w2, 0xbefd0006     // GFX11: s_mov_b32 m0, s6
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w2, w1, eq
        bl rdna_push
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, 0xbe87037e     // GFX10: s_mov_b32 s7, exec_lo
        movi w11, 0xbe87007e    // GFX11: s_mov_b32 s7, exec_lo
        movi w2, 0xbefe097e     // GFX10: s_wqm_b32 exec_lo, exec_lo
        movi w12, 0xbefe1c7e    // GFX11: s_wqm_b32 exec_lo, exec_lo
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        csel w2, w12, w2, eq
        bl rdna_push_pair
        cbz x0, .fail

    .op_lp:
        cmp x25, x23
        b.hs .after_ops
        add x4, x22, x25, lsl 3
        ldrb w5, [x4, shir.ShaderIrOp.op]
        ldrb w6, [x4, shir.ShaderIrOp.dst]
        ldrb w7, [x4, shir.ShaderIrOp.src0]
        ldrb w8, [x4, shir.ShaderIrOp.src1]
        ldr  w9, [x4, shir.ShaderIrOp.imm32]

        // Update provenance cursor for this IR op
        str w25, [sp, frame.out + RdnaOut.cur_op]
        mov w10, 0
        cmp w5, shir.SH_OP_IF
        b.lo .prov_chk_bar
        cmp w5, shir.SH_OP_WHILE_END
        b.hi .prov_chk_bar
        mov w10, shir.SHPROV_FLG_CONTROL_FLOW
        b .prov_set_flg
    .prov_chk_bar:
        cmp w5, shir.SH_OP_BARRIER
        b.ne .prov_set_flg
        mov w10, shir.SHPROV_FLG_HAZARD_SYNC
    .prov_set_flg:
        str w10, [sp, frame.out + RdnaOut.cur_flags]

        // ---- SH_OP_END (0) ----
        cmp w5, shir.SH_OP_END
        b.ne .c_mov_imm
        cbnz w26, .fail         // END inside open if/while forbidden
        ldr w10, [sp, frame.stage]
        cmp w10, shir.SH_STAGE_VERTEX
        b.eq .end_vs
        cmp w10, shir.SH_STAGE_FRAGMENT
        b.eq .end_fs
        // Compute epilogue: drain global/LDS/stores + s_endpgm
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_ALL
        movi w2, RDNA_S_WAITCNT_VSCNT0
        movi w11, RDNA3_S_WAITCNT_ALL
        movi w12, RDNA3_S_WAITCNT_VSCNT0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        csel w2, w12, w2, eq
        bl rdna_push_pair
        cbz x0, .fail
        b .end_pgm
    .end_vs:
        // GFX10 VS exports param0..2; GFX11 exports pos0 (param export uses LDS attribute ring)
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        b.eq .vs_exp_pos
        // exp param0, v12, v13, v14, v15
        add x0, sp, frame.out
        movi w1, 0xf800020f
        movi w2, 0x0f0e0d0c
        bl rdna_push2
        cbz x0, .fail
        ldr w10, [sp, frame.vs_params]
        cmp w10, 2
        b.lo .vs_exp_pos
        // exp param1, v16, v17, v18, v19
        add x0, sp, frame.out
        movi w1, 0xf800021f
        movi w2, 0x13121110
        bl rdna_push2
        cbz x0, .fail
        ldr w10, [sp, frame.vs_params]
        cmp w10, 3
        b.lo .vs_exp_pos
        // exp param2, v20, v21, v22, v23
        add x0, sp, frame.out
        movi w1, 0xf800022f
        movi w2, 0x17161514
        bl rdna_push2
        cbz x0, .fail
    .vs_exp_pos:
        // exp pos0, v8, v9, v10, v11 done
        add x0, sp, frame.out
        movi w1, 0xf80008cf
        movi w2, 0x0b0a0908
        bl rdna_push2
        cbz x0, .fail
        b .end_pgm
    .end_fs:
        // Restore exact triangle coverage mask before MRT0 export so WQM helper lanes never export/blend!
        //   GFX10: s_and_b32 exec_lo, exec_lo, s7 (0x877e077e)
        //   GFX11: s_and_b32 exec_lo, exec_lo, s7 (0x8b7e077e)
        add x0, sp, frame.out
        movi w1, 0x877e077e
        movi w11, 0x8b7e077e
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        // RB+-compliant compressed FP16_ABGR export (2x bandwidth + required for GFX10.3 COLOR_8_8_8_8 blending!):
        //   v_cvt_pkrtz_f16_f32 v4, v4, v5  (0x5e080b04 — identical on GFX10 & GFX11)
        //   v_cvt_pkrtz_f16_f32 v5, v6, v7  (0x5e0a0f06 — identical on GFX10 & GFX11)
        //   GFX10: exp mrt0, v4, v4, v5, v5 done compr vm (0xf8001c0f, 0x00000504)
        //   GFX11: exp mrt0, v4, v5, off, off done        (0xf8000803, 0x00000504)
        add x0, sp, frame.out
        movi w1, 0x5e080b04
        movi w2, 0x5e0a0f06
        bl rdna_push_pair
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, 0xf8001c0f
        movi w11, 0xf8000803
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        movi w2, 0x00000504
        bl rdna_push2
        cbz x0, .fail
    .end_pgm:
        add x0, sp, frame.out
        movi w1, RDNA_S_ENDPGM
        movi w11, RDNA3_S_ENDPGM
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        mov w28, 1
        b .op_nx

    .c_mov_imm:
        cmp w5, shir.SH_OP_MOV_IMM
        b.ne .c_mov_unif
        cmp w6, shir.VREG_MAX
        b.hs .fail
        add x0, sp, frame.out
        add w1, w6, RDNA_V0_BASE
        mov w2, w9
        bl rdna_emit_mov_imm
        cbz x0, .fail
        b .op_nx

    .c_mov_unif:
        cmp w5, shir.SH_OP_MOV_UNIFORM
        b.ne .c_mov_sys
        cmp w6, shir.VREG_MAX
        b.hs .fail
        ldr w10, [sp, frame.stage]
        cbnz w10, .unif_gfx
        // Compute stage: inline s8..s15 supports u0..u7
        cmp w7, 8
        b.hs .fail
        mov w0, RDNA_VOP1_MOV_B32
        add w1, w6, RDNA_V0_BASE
        add w2, w7, RDNA_SGPR_UNIF0
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .unif_gfx:
        // VS/FS stage: s_load_dword s19, s[4:5], slot*4 (supports u0..u15)
        cmp w7, shir.UNIF_MAX
        b.hs .fail
        add w10, w6, RDNA_V0_BASE   // vD
        movi w1, 0xf40004c2         // s_load_dword s19, s[4:5], imm
        movi w2, 0xfa000000
        movi w11, 0xf8000000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w2, w11, w2, eq
        orr w2, w2, w7, lsl 2
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_LGKM0
        movi w11, RDNA3_S_WAITCNT_LGKM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        mov w0, RDNA_VOP1_MOV_B32
        mov w1, w10
        mov w2, 19                  // s19
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_mov_sys:
        cmp w5, shir.SH_OP_MOV_SYS
        b.ne .c_mov_reg
        cmp w6, shir.VREG_MAX
        b.hs .fail
        add w10, w6, RDNA_V0_BASE   // vD
        ldr w11, [sp, frame.stage]
        cmp w11, shir.SH_STAGE_VERTEX
        b.eq .sys_vs
        cbnz w11, .fail
        cmp w7, shir.SH_SYS_COMPUTE_COUNT
        b.hs .fail
        // local_id.x/y/z -> v0/v1/v2
        cmp w7, shir.SH_SYS_WG_ID_X
        b.hs .sys_wg
        mov w0, RDNA_VOP1_MOV_B32
        mov w1, w10
        orr w2, w7, 0x100           // VGPR v0..v2
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .sys_vs:
        // Hardware VS instance_id -> v3 (SPI_SHADER_PGM_RSRC1_VS.VGPR_COMP_CNT = 3)
        cmp w7, shir.SH_SYS_INSTANCE_ID
        b.ne .sys_vs_attr
        mov w0, RDNA_VOP1_MOV_B32
        mov w1, w10
        mov w2, 0x103               // VGPR v3 = hardware instance_id
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .sys_vs_attr:
        // Vertex attribute fetch: in_pos (9..12), in_col (13..16), in_uv (17..20)
        // Byte offset = v0 (vertex_id) * s2 (stride) + (sys_id - 9) * 4; base VA in s[0:1]
        cmp w7, shir.SH_SYS_IN_POS_X
        b.lo .fail
        cmp w7, shir.SH_SYS_INSTANCE_ID
        b.hs .fail
        sub w11, w7, shir.SH_SYS_IN_POS_X
        lsl w11, w11, 2             // attr_off = 0..44 (fits inline int 0..64)
        // v_mul_lo_u32 vScr0, s2, v0
        mov w0, RDNA_VOP3_MUL_LO_U32
        mov w12, RDNA3_VOP3_MUL_LO_U32
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w0, w12, w0, eq
        mov w1, w24
        mov w2, 0
        mov w3, 2                   // s2 = vertex stride
        mov w4, 0x100               // v0 = vertex_id
        mov w5, RDNA_SRC_INT0
        bl rdna_enc_vop3
        mov w2, w1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        cbz w11, .vs_attr_addr
        // v_add_nc_u32 vScr0, attr_off, vScr0
        mov w0, RDNA_VOP2_ADD_NC_U32
        mov w1, w24
        add w2, w11, RDNA_SRC_INT0
        mov w3, w24
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
    .vs_attr_addr:
        // 64-bit VA = s[0:1] + vScr0 -> v[vScr0:vScr0+1]
        add x0, sp, frame.out
        mov w1, 0
        mov w2, w24
        mov w3, w24
        bl rdna_emit_buf_addr
        cbz x0, .fail
        // global_load_dword vD, v[vScr0:vScr0+1], off + s_waitcnt vmcnt(0)
        movi w1, 0xdc308000
        movi w11, 0xdc520000
        movi w2, 0x007d0000
        movi w12, 0x007c0000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        csel w2, w12, w2, eq
        orr w2, w2, w10, lsl 24
        orr w2, w2, w24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_VM0
        movi w11, RDNA3_S_WAITCNT_VM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .sys_wg:
        cmp w7, shir.SH_SYS_GLOBAL_ID_X
        b.hs .sys_glob
        sub w11, w7, shir.SH_SYS_WG_ID_X
        mov w0, RDNA_VOP1_MOV_B32
        mov w1, w10
        add w2, w11, RDNA_SGPR_WGID_X
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .sys_glob:
        // global_id.axis = wg_id.axis * local_dim + local_id.axis
        sub w11, w7, shir.SH_SYS_GLOBAL_ID_X    // axis = 0,1,2
        ldr w12, [x19, shir.ShaderIr.local_x]
        cmp w11, 0
        b.eq .sg_dim
        ldr w12, [x19, shir.ShaderIr.local_y]
        cmp w11, 1
        b.eq .sg_dim
        ldr w12, [x19, shir.ShaderIr.local_z]
    .sg_dim:
        // Load local_dim into vScr2 (= vScr0 + 2)
        // Save w10 (vD), w11 (axis) across calls using x14/x15? No, preserve across calls via stack or recompute!
        // Recompute from x22+x25*8 after each call? Even cleaner: save vD/axis in w13? No, rdna_emit_mov_imm clobbers x1..x6!
        // So w10, w11, w12 are preserved across rdna_emit_mov_imm & rdna_enc_vop3 & rdna_push2!
        add x0, sp, frame.out
        add w1, w24, 2              // vScr2
        mov w2, w12
        bl rdna_emit_mov_imm
        cbz x0, .fail
        // v_mul_lo_u32 vD, s[16+axis], vScr2
        mov w0, RDNA_VOP3_MUL_LO_U32
        mov w12, RDNA3_VOP3_MUL_LO_U32
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w0, w12, w0, eq
        mov w1, w10
        mov w2, 0
        add w3, w11, RDNA_SGPR_WGID_X
        add w4, w24, 2
        orr w4, w4, 0x100
        mov w5, RDNA_SRC_INT0
        bl rdna_enc_vop3
        mov w2, w1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        // v_add_nc_u32 vD, v[axis], vD
        mov w0, RDNA_VOP2_ADD_NC_U32
        mov w1, w10
        orr w2, w11, 0x100
        mov w3, w10
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_mov_reg:
        cmp w5, shir.SH_OP_MOV_REG
        b.ne .c_bin_vop2
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        mov w0, RDNA_VOP1_MOV_B32
        add w1, w6, RDNA_V0_BASE
        add w2, w7, RDNA_V0_BASE
        orr w2, w2, 0x100
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_bin_vop2:
        // Binary VOP2 reg-reg ops: ADD/SUB/AND/OR/XOR_U32 + FADD/FSUB/FMUL/FMIN/FMAX
        mov w0, RDNA_VOP2_ADD_NC_U32
        cmp w5, shir.SH_OP_ADD_U32
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_SUB_NC_U32
        cmp w5, shir.SH_OP_SUB_U32
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_AND_B32
        cmp w5, shir.SH_OP_AND_U32
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_OR_B32
        cmp w5, shir.SH_OP_OR_U32
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_XOR_B32
        cmp w5, shir.SH_OP_XOR_U32
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_ADD_F32
        cmp w5, shir.SH_OP_FADD
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_SUB_F32
        cmp w5, shir.SH_OP_FSUB
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_MUL_F32
        cmp w5, shir.SH_OP_FMUL
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_MIN_F32
        cmp w5, shir.SH_OP_FMIN
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_MAX_F32
        cmp w5, shir.SH_OP_FMAX
        b.eq .do_vop2_rr
        mov w0, RDNA_VOP2_CVT_PKRTZ_F16
        cmp w5, shir.SH_OP_PACK_F16
        b.ne .c_mul_u32
    .do_vop2_rr:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        add w1, w6, RDNA_V0_BASE
        add w2, w7, RDNA_V0_BASE
        orr w2, w2, 0x100
        add w3, w8, RDNA_V0_BASE
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_mul_u32:
        cmp w5, shir.SH_OP_MUL_U32
        b.ne .c_fma
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        mov w0, RDNA_VOP3_MUL_LO_U32
        mov w11, RDNA3_VOP3_MUL_LO_U32
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w0, w11, w0, eq
        add w1, w6, RDNA_V0_BASE
        mov w2, 0
        add w3, w7, RDNA_V0_BASE
        orr w3, w3, 0x100
        add w4, w8, RDNA_V0_BASE
        orr w4, w4, 0x100
        mov w5, RDNA_SRC_INT0
        bl rdna_enc_vop3
        mov w2, w1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        b .op_nx

    .c_fma:
        cmp w5, shir.SH_OP_FMA
        b.eq .do_fma
        cmp w5, shir.SH_OP_FNMA
        b.ne .c_shift_imm
    .do_fma:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        cmp w9, shir.VREG_MAX
        b.hs .fail
        mov w0, RDNA_VOP3_FMA_F32
        mov w11, RDNA3_VOP3_FMA_F32
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w0, w11, w0, eq
        add w1, w6, RDNA_V0_BASE
        mov w2, 0
        add w3, w7, RDNA_V0_BASE
        orr w3, w3, 0x100
        add w4, w8, RDNA_V0_BASE
        orr w4, w4, 0x100
        add w5, w9, RDNA_V0_BASE
        orr w5, w5, 0x100
        bl rdna_enc_vop3
        mov w2, w1
        add x14, x22, x25, lsl 3
        ldrb w13, [x14, shir.ShaderIrOp.op]
        cmp w13, shir.SH_OP_FNMA
        b.ne .fma_push
        orr w2, w2, 0x20000000      // VOP3 NEG[0] bit (bit 29 of word1): v_fma_f32 vD, -vA, vB, vC!
    .fma_push:
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        b .op_nx

    .c_shift_imm:
        mov w0, RDNA_VOP2_LSHLREV_B32
        mov w11, RDNA3_VOP2_LSHLREV_B32
        cmp w5, shir.SH_OP_SHL_U32_IMM
        b.eq .do_sh_imm
        mov w0, RDNA_VOP2_LSHRREV_B32
        mov w11, RDNA3_VOP2_LSHRREV_B32
        cmp w5, shir.SH_OP_SHR_U32_IMM
        b.ne .c_alu_imm
    .do_sh_imm:
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w0, w11, w0, eq
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        add w1, w6, RDNA_V0_BASE
        and w2, w9, 31
        add w2, w2, RDNA_SRC_INT0   // inline int 0..31
        add w3, w7, RDNA_V0_BASE
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_alu_imm:
        // ADD/AND/OR_U32_IMM, FADD/FSUB/FMUL/FMIN/FMAX_IMM, FNEG (xor 0x80000000), FABS (and 0x7fffffff)
        mov w0, RDNA_VOP2_ADD_NC_U32
        cmp w5, shir.SH_OP_ADD_U32_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_AND_B32
        cmp w5, shir.SH_OP_AND_U32_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_OR_B32
        cmp w5, shir.SH_OP_OR_U32_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_ADD_F32
        cmp w5, shir.SH_OP_FADD_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_SUBREV_F32
        cmp w5, shir.SH_OP_FSUB_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_MUL_F32
        cmp w5, shir.SH_OP_FMUL_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_MIN_F32
        cmp w5, shir.SH_OP_FMIN_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_MAX_F32
        cmp w5, shir.SH_OP_FMAX_IMM
        b.eq .do_alu_lit
        mov w0, RDNA_VOP2_SUB_F32
        cmp w5, shir.SH_OP_FRSUB_IMM
        b.eq .do_alu_lit
        // Hardware 1-cycle FMA-with-literal VOP2: v_fmamk_f32 (0x2c) & v_fmaak_f32 (0x2d)
        mov w0, RDNA_VOP2_FMAMK_F32
        cmp w5, shir.SH_OP_FMAMK
        b.eq .do_fmak
        mov w0, RDNA_VOP2_FMAAK_F32
        cmp w5, shir.SH_OP_FMAAK
        b.eq .do_fmak
        cmp w5, shir.SH_OP_FNEG
        b.ne .c_fabs
        mov w0, RDNA_VOP2_XOR_B32
        movi w9, 0x80000000
        b .do_alu_lit
    .do_fmak:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        mov w10, w9                 // preserve imm32
        add w1, w6, RDNA_V0_BASE    // vD
        add w2, w7, RDNA_V0_BASE
        orr w2, w2, 0x100           // src0 = vA
        add w3, w8, RDNA_V0_BASE    // vsrc1 = vC (fmamk) or vB (fmaak)
        bl rdna_enc_vop2
        mov w1, w0
        mov w2, w10                 // lit32 K
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        b .op_nx
    .c_fabs:
        cmp w5, shir.SH_OP_FABS
        b.ne .c_vop1_unary
        mov w0, RDNA_VOP2_AND_B32
        movi w9, 0x7fffffff
    .do_alu_lit:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        mov w11, w0                 // preserve VOP2 op across rdna_inline_imm
        mov w10, w9                 // preserve imm32
        mov w0, w9
        bl rdna_inline_imm
        mov w2, w0                  // inline src9 OR RDNA_SRC_LIT32
        mov w0, w11
        add w1, w6, RDNA_V0_BASE
        add w3, w7, RDNA_V0_BASE
        cmp w2, RDNA_SRC_LIT32
        b.eq .do_alu_lit32
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .do_alu_lit32:
        bl rdna_enc_vop2
        mov w1, w0
        mov w2, w10
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        b .op_nx

    .c_vop1_unary:
        // FRCP, FRSQ, FSQRT, FFLOOR, U32_TO_F32, F32_TO_U32, S32_TO_F32, F32_TO_S32
        mov w0, RDNA_VOP1_RCP_F32
        cmp w5, shir.SH_OP_FRCP
        b.eq .do_vop1
        mov w0, RDNA_VOP1_RSQ_F32
        cmp w5, shir.SH_OP_FRSQ
        b.eq .do_vop1
        mov w0, RDNA_VOP1_SQRT_F32
        cmp w5, shir.SH_OP_FSQRT
        b.eq .do_vop1
        mov w0, RDNA_VOP1_FLOOR_F32
        cmp w5, shir.SH_OP_FFLOOR
        b.eq .do_vop1
        mov w0, RDNA_VOP1_FRACT_F32
        cmp w5, shir.SH_OP_FFRACT
        b.eq .do_vop1
        mov w0, RDNA_VOP1_EXP_F32
        cmp w5, shir.SH_OP_FEXP2
        b.eq .do_vop1
        mov w0, RDNA_VOP1_LOG_F32
        cmp w5, shir.SH_OP_FLOG2
        b.eq .do_vop1
        mov w0, RDNA_VOP1_SIN_F32
        cmp w5, shir.SH_OP_FSIN_TURN
        b.eq .do_vop1
        mov w0, RDNA_VOP1_COS_F32
        cmp w5, shir.SH_OP_FCOS_TURN
        b.eq .do_vop1
        mov w0, RDNA_VOP1_CVT_F32_U32
        cmp w5, shir.SH_OP_U32_TO_F32
        b.eq .do_vop1
        mov w0, RDNA_VOP1_CVT_U32_F32
        cmp w5, shir.SH_OP_F32_TO_U32
        b.eq .do_vop1
        mov w0, RDNA_VOP1_CVT_F32_I32
        cmp w5, shir.SH_OP_S32_TO_F32
        b.eq .do_vop1
        mov w0, RDNA_VOP1_CVT_I32_F32
        cmp w5, shir.SH_OP_F32_TO_S32
        b.eq .do_vop1
        mov w0, RDNA_VOP1_CVT_F32_F16
        cmp w5, shir.SH_OP_F16_LO_TO_F32
        b.eq .do_vop1
        cmp w5, shir.SH_OP_F16_HI_TO_F32
        b.ne .chk_trig_ops
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        // v_lshrrev_b32 v[vScr0], 16, v[src0]; v_cvt_f32_f16 v[dst], v[vScr0]
        mov w0, RDNA_VOP2_LSHRREV_B32
        mov w11, RDNA3_VOP2_LSHRREV_B32
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w0, w11, w0, eq
        mov w1, w24
        mov w2, RDNA_SRC_INT0 + 16
        add w3, w7, RDNA_V0_BASE
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        mov w0, RDNA_VOP1_CVT_F32_F16
        add w1, w6, RDNA_V0_BASE
        orr w2, w24, 0x100
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .chk_trig_ops:
        // Radians trig: v_mul_f32 v[scr0], 1/(2*pi), v[src0]; v_fract_f32 v[scr0], v[scr0]; v_sin/cos_f32 v[dst], v[scr0]
        mov w10, RDNA_VOP1_SIN_F32
        cmp w5, shir.SH_OP_FSIN
        b.eq .do_trig
        mov w10, RDNA_VOP1_COS_F32
        cmp w5, shir.SH_OP_FCOS
        b.eq .do_trig
        // SH_OP_SELECT (52): dst = (src0 != 0) ? src1 : imm32(src2)
        // Emits 2-insn branchless: v_cmp_ne_u32_e32 vcc_lo, 0, v[src0]; v_cndmask_b32_e32 v[dst], v[src2], v[src1], vcc_lo
        cmp w5, shir.SH_OP_SELECT
        b.ne .c_store_u32
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        cmp w9, shir.VREG_MAX
        b.hs .fail
        add w10, w7, RDNA_V0_BASE
        movi w1, 0x7d8a0080     // GFX10: v_cmp_ne_u32_e32 vcc_lo, 0, vS
        movi w11, 0x7c9a0080    // GFX11: v_cmp_ne_u32_e32 vcc_lo, 0, vS
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        orr w1, w1, w10, lsl 9
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        mov w0, RDNA_VOP2_CNDMASK_B32
        add w1, w6, RDNA_V0_BASE
        add w2, w9, RDNA_V0_BASE
        orr w2, w2, 0x100       // src0 = false val (v[src2])
        add w3, w8, RDNA_V0_BASE // vsrc1 = true val (v[src1])
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .do_trig:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        mov w0, RDNA_VOP2_MUL_F32
        mov w1, w24
        mov w2, RDNA_SRC_INV_2PI
        add w3, w7, RDNA_V0_BASE
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        mov w0, RDNA_VOP1_FRACT_F32
        mov w1, w24
        orr w2, w24, 0x100
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        mov w0, w10
        add w1, w6, RDNA_V0_BASE
        orr w2, w24, 0x100
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx
    .do_vop1:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        add w1, w6, RDNA_V0_BASE
        add w2, w7, RDNA_V0_BASE
        orr w2, w2, 0x100
        bl rdna_enc_vop1
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_store_u32:
        // SH_OP_STORE_U32: dst=buf_id, src0=vOff, src1=vVal
        cmp w5, shir.SH_OP_STORE_U32
        b.ne .c_load_u32
        cmp w6, w21
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        add w10, w8, RDNA_V0_BASE   // vVal (preserved across rdna_emit_buf_addr)
        add x0, sp, frame.out
        mov w1, w6
        add w2, w7, RDNA_V0_BASE
        mov w3, w24
        bl rdna_emit_buf_addr
        cbz x0, .fail
        // global_store_dword v[vScr0:vScr0+1], vVal, off
        movi w1, 0xdc708000
        movi w11, 0xdc6a0000
        movi w2, 0x007d0000
        movi w12, 0x007c0000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        csel w2, w12, w2, eq
        orr w2, w2, w10, lsl 8
        orr w2, w2, w24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        b .op_nx

    .c_load_u32:
        // SH_OP_LOAD_U32: dst=vD, src0=buf_id, src1=vOff
        // In compute: buf0..3 -> s[0:1]..s[6:7]. In VS: buf0 -> s[4:5] (vs_unif_gpu_va), buf1 -> s[6:7]!
        cmp w5, shir.SH_OP_LOAD_U32
        b.ne .c_atomic_add
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, w21
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        mov w1, w7
        ldr w11, [sp, frame.stage]
        cmp w11, shir.SH_STAGE_VERTEX
        b.ne .ld_buf_ok
        cmp w7, 2
        b.hs .fail
        add w1, w7, 2               // VS buf0 -> s[4:5] (vs_unif_gpu_va), buf1 -> s[6:7]
    .ld_buf_ok:
        add w10, w6, RDNA_V0_BASE   // vD
        add x0, sp, frame.out
        add w2, w8, RDNA_V0_BASE
        mov w3, w24
        bl rdna_emit_buf_addr
        cbz x0, .fail
        // global_load_dword vD, v[vScr0:vScr0+1], off
        movi w1, 0xdc308000
        movi w11, 0xdc520000
        movi w2, 0x007d0000
        movi w12, 0x007c0000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        csel w2, w12, w2, eq
        orr w2, w2, w10, lsl 24
        orr w2, w2, w24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_VM0
        movi w11, RDNA3_S_WAITCNT_VM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_atomic_add:
        // SH_OP_ATOMIC_ADD_U32: dst=vD, src0=vOff, src1=vVal, imm32=buf_id
        cmp w5, shir.SH_OP_ATOMIC_ADD_U32
        b.ne .c_lds_load
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        cmp w9, w21
        b.hs .fail
        add w10, w6, RDNA_V0_BASE   // vD
        add w11, w8, RDNA_V0_BASE   // vVal
        add x0, sp, frame.out
        mov w1, w9
        add w2, w7, RDNA_V0_BASE
        mov w3, w24
        bl rdna_emit_buf_addr
        cbz x0, .fail
        // global_atomic_add vD, v[vScr0:vScr0+1], vVal, off glc
        movi w1, 0xdcc98000
        movi w12, 0xdcd64000
        movi w2, 0x007d0000
        movi w13, 0x007c0000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w12, w1, eq
        csel w2, w13, w2, eq
        orr w2, w2, w10, lsl 24
        orr w2, w2, w11, lsl 8
        orr w2, w2, w24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_VM0
        movi w11, RDNA3_S_WAITCNT_VM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_lds_load:
        // SH_OP_LOAD_SHARED_U32: dst=vD, src0=vOff
        cmp w5, shir.SH_OP_LOAD_SHARED_U32
        b.ne .c_lds_store
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        add w10, w6, RDNA_V0_BASE
        add w11, w7, RDNA_V0_BASE
        // ds_read_b32 vD, vOff: lo = 0xd8d80000, hi = (vD << 24) | vOff
        movi w1, 0xd8d80000
        orr w2, w11, w10, lsl 24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_LGKM0
        movi w11, RDNA3_S_WAITCNT_LGKM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_lds_store:
        // SH_OP_STORE_SHARED_U32: src0=vOff, src1=vVal
        cmp w5, shir.SH_OP_STORE_SHARED_U32
        b.ne .c_barrier
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        add w10, w7, RDNA_V0_BASE   // vOff
        add w11, w8, RDNA_V0_BASE   // vVal
        // ds_write_b32 vOff, vVal: lo = 0xd8340000, hi = (vVal << 8) | vOff
        movi w1, 0xd8340000
        orr w2, w10, w11, lsl 8
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        b .op_nx

    .c_barrier:
        cmp w5, shir.SH_OP_BARRIER
        b.ne .c_shared_bytes
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_ALL
        movi w2, RDNA_S_WAITCNT_VSCNT0
        movi w11, RDNA3_S_WAITCNT_ALL
        movi w12, RDNA3_S_WAITCNT_VSCNT0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        csel w2, w12, w2, eq
        bl rdna_push_pair
        cbz x0, .fail
        add x0, sp, frame.out
        movi w1, RDNA_S_BARRIER
        movi w11, RDNA3_S_BARRIER
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_shared_bytes:
        cmp w5, shir.SH_OP_SHARED_BYTES
        b.ne .c_if
        cmp w9, 4
        b.lo .fail
        cmp w9, shir.SH_MAX_SHARED_BYTES
        b.hi .fail
        mov w4, w9
        str x4, [sp, frame.lds_bytes]
        b .op_nx

    .c_if:
        // SH_OP_IF: src0=vA, src1=vB, imm32 = cmp | (cmptype << 8)
        cmp w5, shir.SH_OP_IF
        b.ne .c_else
        cmp w26, shir.SH_CF_MAX_DEPTH
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        and w0, w9, 0xff
        lsr w1, w9, 8
        and w1, w1, 0xff
        cmp w0, shir.SH_CMP_COUNT
        b.hs .fail
        cmp w1, shir.SH_CMPTYPE_COUNT
        b.hs .fail
        add w2, w7, RDNA_V0_BASE
        add w3, w8, RDNA_V0_BASE
        ldr x4, [sp, frame.out + RdnaOut.gen]
        bl rdna_enc_vcmp
        mov w1, w0
        // s_and_saveexec_b32 s[20+depth], vcc_lo: GFX10=0xbe803c6a, GFX11=0xbe80206a
        add w2, w26, RDNA_SGPR_CF0
        movi w10, 0xbe803c6a
        movi w11, 0xbe80206a
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w10, w11, w10, eq
        orr w2, w10, w2, lsl 16
        add x0, sp, frame.out
        bl rdna_push_pair
        cbz x0, .fail
        // Record placeholder s_cbranch_execz index
        ldr x10, [sp, frame.out + RdnaOut.count]
        add x11, sp, frame.cf_kind
        mov w12, RDNA_CF_IF
        strb w12, [x11, x26]
        add x11, sp, frame.cf_idx
        str w10, [x11, x26, lsl 2]
        add x0, sp, frame.out
        movi w1, RDNA_S_CB_EXECZ_BASE
        movi w11, RDNA3_S_CB_EXECZ_BASE
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        add w26, w26, 1
        cmp w26, w27
        csel w27, w26, w27, hi
        b .op_nx

    .c_else:
        cmp w5, shir.SH_OP_ELSE
        b.ne .c_endif
        cbz w26, .fail
        sub w10, w26, 1
        add x11, sp, frame.cf_kind
        ldrb w12, [x11, x10]
        cmp w12, RDNA_CF_IF
        b.ne .fail
        // Patch IF's s_cbranch_execz to land right here (on s_andn2_b32!)
        add x12, sp, frame.cf_idx
        ldr w1, [x12, x10, lsl 2]
        ldr x2, [sp, frame.out + RdnaOut.count]
        add x0, sp, frame.out
        bl rdna_patch_branch
        cbz x0, .fail
        // Emit s_andn2_b32 exec_lo, s[20+top], exec_lo: GFX10=0x8a7e7e00, GFX11=0x917e7e00
        add w1, w10, RDNA_SGPR_CF0
        movi w12, 0x8a7e7e00
        movi w13, 0x917e7e00
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w12, w13, w12, eq
        orr w1, w1, w12
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        // Update frame to RDNA_CF_IF_ELSE and record new s_cbranch_execz placeholder
        ldr x12, [sp, frame.out + RdnaOut.count]
        add x11, sp, frame.cf_kind
        mov w13, RDNA_CF_IF_ELSE
        strb w13, [x11, x10]
        add x11, sp, frame.cf_idx
        str w12, [x11, x10, lsl 2]
        add x0, sp, frame.out
        movi w1, RDNA_S_CB_EXECZ_BASE
        movi w11, RDNA3_S_CB_EXECZ_BASE
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_endif:
        cmp w5, shir.SH_OP_ENDIF
        b.ne .c_while_begin
        cbz w26, .fail
        sub w26, w26, 1
        add x11, sp, frame.cf_kind
        ldrb w12, [x11, x26]
        cmp w12, RDNA_CF_IF
        b.eq .ei_ok
        cmp w12, RDNA_CF_IF_ELSE
        b.ne .fail
    .ei_ok:
        // Patch IF/ELSE's s_cbranch_execz to land on s_or_b32 restore
        add x11, sp, frame.cf_idx
        ldr w1, [x11, x26, lsl 2]
        ldr x2, [sp, frame.out + RdnaOut.count]
        add x0, sp, frame.out
        bl rdna_patch_branch
        cbz x0, .fail
        // s_or_b32 exec_lo, exec_lo, s[20+depth]: GFX10=0x887e007e, GFX11=0x8c7e007e
        add w1, w26, RDNA_SGPR_CF0
        movi w12, 0x887e007e
        movi w13, 0x8c7e007e
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w12, w13, w12, eq
        orr w1, w12, w1, lsl 8
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_while_begin:
        cmp w5, shir.SH_OP_WHILE_BEGIN
        b.ne .c_while_cond
        cmp w26, shir.SH_CF_MAX_DEPTH
        b.hs .fail
        // s_mov_b32 s[20+depth], exec_lo: GFX10=0xbe80037e, GFX11=0xbe80007e
        add w1, w26, RDNA_SGPR_CF0
        movi w10, 0xbe80037e
        movi w11, 0xbe80007e
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w10, w11, w10, eq
        orr w1, w10, w1, lsl 16
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        // Record loop header (right after s_mov_b32)
        ldr x10, [sp, frame.out + RdnaOut.count]
        add x11, sp, frame.cf_kind
        mov w12, RDNA_CF_WHILE_HDR
        strb w12, [x11, x26]
        add x11, sp, frame.cf_hdr
        str w10, [x11, x26, lsl 2]
        add w26, w26, 1
        cmp w26, w27
        csel w27, w26, w27, hi
        b .op_nx

    .c_while_cond:
        cmp w5, shir.SH_OP_WHILE_COND
        b.ne .c_while_end
        cbz w26, .fail
        sub w10, w26, 1
        add x11, sp, frame.cf_kind
        ldrb w12, [x11, x10]
        cmp w12, RDNA_CF_WHILE_HDR
        b.ne .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        and w0, w9, 0xff
        lsr w1, w9, 8
        and w1, w1, 0xff
        cmp w0, shir.SH_CMP_COUNT
        b.hs .fail
        cmp w1, shir.SH_CMPTYPE_COUNT
        b.hs .fail
        add w2, w7, RDNA_V0_BASE
        add w3, w8, RDNA_V0_BASE
        ldr x4, [sp, frame.out + RdnaOut.gen]
        bl rdna_enc_vcmp
        mov w1, w0
        // s_and_b32 exec_lo, exec_lo, vcc_lo: GFX10=0x877e6a7e, GFX11=0x8b7e6a7e
        movi w2, 0x877e6a7e
        movi w11, 0x8b7e6a7e
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w2, w11, w2, eq
        add x0, sp, frame.out
        bl rdna_push_pair
        cbz x0, .fail
        // Upgrade frame to RDNA_CF_WHILE_COND and record exit branch placeholder
        ldr x12, [sp, frame.out + RdnaOut.count]
        add x11, sp, frame.cf_kind
        mov w13, RDNA_CF_WHILE_COND
        strb w13, [x11, x10]
        add x11, sp, frame.cf_idx
        str w12, [x11, x10, lsl 2]
        add x0, sp, frame.out
        movi w1, RDNA_S_CB_EXECZ_BASE
        movi w11, RDNA3_S_CB_EXECZ_BASE
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_while_end:
        cmp w5, shir.SH_OP_WHILE_END
        b.ne .c_bary_f
        cbz w26, .fail
        sub w26, w26, 1
        add x11, sp, frame.cf_kind
        ldrb w12, [x11, x26]
        cmp w12, RDNA_CF_WHILE_COND
        b.ne .fail
        // Emit back-edge s_branch -> hdr_dw
        ldr x10, [sp, frame.out + RdnaOut.count]
        add x0, sp, frame.out
        movi w1, RDNA_S_BRANCH_BASE
        movi w11, RDNA3_S_BRANCH_BASE
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        add x11, sp, frame.cf_hdr
        ldr w2, [x11, x26, lsl 2]
        mov x1, x10
        add x0, sp, frame.out
        bl rdna_patch_branch
        cbz x0, .fail
        // Patch WHILE_COND exit s_cbranch_execz to land right here (on s_mov_b32 restore)
        add x11, sp, frame.cf_idx
        ldr w1, [x11, x26, lsl 2]
        ldr x2, [sp, frame.out + RdnaOut.count]
        add x0, sp, frame.out
        bl rdna_patch_branch
        cbz x0, .fail
        // s_mov_b32 exec_lo, s[20+depth]: GFX10=0xbefe0300, GFX11=0xbefe0000
        add w1, w26, RDNA_SGPR_CF0
        movi w12, 0xbefe0300
        movi w13, 0xbefe0000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w12, w13, w12, eq
        orr w1, w1, w12
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_bary_f:
        // SH_OP_BARY_F (45): dst=vD, src0=slot(0..11)
        cmp w5, shir.SH_OP_BARY_F
        b.ne .c_sample_tex2d
        ldr w10, [sp, frame.stage]
        cmp w10, shir.SH_STAGE_FRAGMENT
        b.ne .fail
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, 12
        b.hs .fail
        add w10, w6, RDNA_V0_BASE
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        b.eq .bary_g11
        // GFX10: v_interp_p1_f32 + v_interp_p2_f32
        movi w1, 0xc8000000
        orr w1, w1, w10, lsl 18
        orr w1, w1, w7, lsl 8
        movi w2, 0xc8010001
        orr w2, w2, w10, lsl 18
        orr w2, w2, w7, lsl 8
        add x0, sp, frame.out
        bl rdna_push_pair
        cbz x0, .fail
        b .op_nx
    .bary_g11:
        // GFX11: lds_param_load vScr0, attr(slot) wait_vdst:0 + v_interp_p10_f32 + v_interp_p2_f32
        movi w1, 0xce000000
        orr w1, w1, w7, lsl 8
        orr w1, w1, w24
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        // v_interp_p10_f32 vD, vScr0, v0, vScr0 wait_exp:0
        movi w1, 0xcd000000
        orr w1, w1, w10
        orr w11, w24, 0x100         // src0 = vScr0 (9-bit)
        mov w12, 0x100              // src1 = v0 (9-bit)
        orr w2, w11, w12, lsl 9
        orr w2, w2, w11, lsl 18     // src2 = vScr0
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        // v_interp_p2_f32 vD, vScr0, v1, vD wait_exp:0
        movi w1, 0xcd010000
        orr w1, w1, w10
        orr w11, w24, 0x100         // src0 = vScr0
        mov w12, 0x101              // src1 = v1
        orr w13, w10, 0x100         // src2 = vD
        orr w2, w11, w12, lsl 9
        orr w2, w2, w13, lsl 18
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        b .op_nx

    .c_sample_tex2d:
        // SH_OP_SAMPLE_TEX2D (46): (dst..dst+3) = sample2d(tex=imm32, u=src0, v=src1)
        // FS: USER_DATA s[0:1] = tex/samp descriptor table -> image_sample
        // VS: USER_DATA s[6:7] = tex/samp descriptor table -> image_sample_lz (LOD 0, no derivatives)
        cmp w5, shir.SH_OP_SAMPLE_TEX2D
        b.ne .c_ddxy
        ldr w14, [sp, frame.stage]
        cbz w14, .fail
        cmp w6, shir.VREG_MAX - 3
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        cmp w9, 16                  // max 16 texture slots (768B table)
        b.hs .fail
        // off = tex_id * 48 = (tex_id << 5) + (tex_id << 4)
        lsl w10, w9, 5
        add w10, w10, w9, lsl 4
        // sbase = 0 (s[0:1] in FS) or 3 (s[6:7] in VS)
        mov w13, 0
        cmp w14, shir.SH_STAGE_VERTEX
        mov w12, 3
        csel w13, w12, w13, eq
        // s_load_dwordx8 s[8:15], s[base:base+1], off
        movi w1, 0xf40c0200
        orr w1, w1, w13
        movi w2, 0xfa000000
        movi w11, 0xf8000000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w2, w11, w2, eq
        orr w2, w2, w10
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        // s_load_dwordx4 s[16:19], s[base:base+1], off + 32
        add w10, w10, 32
        movi w1, 0xf4080400
        orr w1, w1, w13
        movi w2, 0xfa000000
        movi w11, 0xf8000000
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w2, w11, w2, eq
        orr w2, w2, w10
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        // s_waitcnt lgkmcnt(0)
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_LGKM0
        movi w11, RDNA3_S_WAITCNT_LGKM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        // Pack (u, v) into consecutive scratch VGPRs v[vScr0 : vScr0+1]
        add w10, w7, RDNA_V0_BASE
        movi w1, 0x7e000300
        orr w1, w1, w24, lsl 17
        orr w1, w1, w10
        add w11, w8, RDNA_V0_BASE
        add w12, w24, 1
        movi w2, 0x7e000300
        orr w2, w2, w12, lsl 17
        orr w2, w2, w11
        add x0, sp, frame.out
        bl rdna_push_pair
        cbz x0, .fail
        // FS: image_sample (GFX10=0xf0800f08, GFX11=0xf06c0f04)
        // VS: image_sample_lz (GFX10=0xf09c0f08, GFX11=0xf07c0f04)
        add w10, w6, RDNA_V0_BASE
        movi w1, 0xf0800f08         // GFX10 image_sample
        movi w11, 0xf06c0f04        // GFX11 image_sample
        ldr w14, [sp, frame.stage]
        cmp w14, shir.SH_STAGE_VERTEX
        b.ne .tex_op_ok
        movi w1, 0xf09c0f08         // GFX10 image_sample_lz
        movi w11, 0xf07c0f04        // GFX11 image_sample_lz
    .tex_op_ok:
        movi w2, 0x00820000         // GFX10 hi base
        movi w12, 0x10020000        // GFX11 hi base
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        csel w2, w12, w2, eq
        orr w2, w2, w10, lsl 8
        orr w2, w2, w24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        // s_waitcnt vmcnt(0)
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_VM0
        movi w11, RDNA3_S_WAITCNT_VM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_ddxy:
        // SH_OP_DDX (56) / SH_OP_DDY (57): hardware lane-swizzle derivatives via ds_swizzle_b32!
        //   Fragment (2x2 pixel quads):
        //     DDX: QUAD_PERM(1,1,3,3) - QUAD_PERM(0,0,2,2) -> 0xd8d480f5 - 0xd8d480a0
        //     DDY: QUAD_PERM(2,3,2,3) - QUAD_PERM(0,1,0,1) -> 0xd8d480ee - 0xd8d48044
        //   Compute (8-wide row-major local=(8,8,1)):
        //     DDX: BITMASK_PERM(x|1) - BITMASK_PERM(x&~1)  -> 0xd8d4003e - 0xd8d4001e
        //     DDY: BITMASK_PERM(y|1) - BITMASK_PERM(y&~1)  -> 0xd8d40117 - 0xd8d40017
        // Identical machine encodings on RDNA 2 (gfx1030) and RDNA 3 (gfx1100); zero LDS traffic!
        cmp w5, shir.SH_OP_DDX
        b.eq .ddxy_stage
        cmp w5, shir.SH_OP_DDY
        b.ne .c_cmp
    .ddxy_stage:
        ldr w12, [sp, frame.stage]
        cmp w12, shir.SH_STAGE_FRAGMENT
        b.eq .ddxy_frag
        cmp w12, shir.SH_STAGE_COMPUTE
        b.ne .fail
        movi w10, 0xd8d4001e        // Compute 8x8 DDX lo (lane & ~1)
        movi w11, 0xd8d4003e        // Compute 8x8 DDX hi (lane |  1)
        cmp w5, shir.SH_OP_DDX
        b.eq .do_ddxy
        movi w10, 0xd8d40017        // Compute 8x8 DDY lo (lane & ~8)
        movi w11, 0xd8d40117        // Compute 8x8 DDY hi (lane |  8)
        b .do_ddxy
    .ddxy_frag:
        movi w10, 0xd8d480a0        // Fragment 2x2 DDX lo perm
        movi w11, 0xd8d480f5        // Fragment 2x2 DDX hi perm
        cmp w5, shir.SH_OP_DDX
        b.eq .do_ddxy
        movi w10, 0xd8d48044        // Fragment 2x2 DDY lo perm
        movi w11, 0xd8d480ee        // Fragment 2x2 DDY hi perm
    .do_ddxy:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        // ds_swizzle_b32 vScr0, vS offset:perm_lo
        add w12, w7, RDNA_V0_BASE
        mov w1, w10
        orr w2, w12, w24, lsl 24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        // ds_swizzle_b32 vScr1, vS offset:perm_hi
        add w12, w7, RDNA_V0_BASE
        add w13, w24, 1
        mov w1, w11
        orr w2, w12, w13, lsl 24
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail
        // s_waitcnt lgkmcnt(0)
        add x0, sp, frame.out
        movi w1, RDNA_S_WAITCNT_LGKM0
        movi w11, RDNA3_S_WAITCNT_LGKM0
        ldr x15, [sp, frame.out + RdnaOut.gen]
        cmp w15, RDNA_GEN_3
        csel w1, w11, w1, eq
        bl rdna_push
        cbz x0, .fail
        // v_sub_f32_e32 vD, vScr1, vScr0 (vScr1 - vScr0)
        mov w0, RDNA_VOP2_SUB_F32
        add w1, w6, RDNA_V0_BASE
        add w2, w24, 1
        orr w2, w2, 0x100
        mov w3, w24
        bl rdna_enc_vop2
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        b .op_nx

    .c_cmp:
        // SH_OP_CMP (58): hardware branchless compare -> 0 or 1 in vD (12B, 2 cycles, ZERO branches!)
        //   v_cmp_*_e32 vcc_lo, vA, vB
        //   v_cndmask_b32_e64 vD, 0, 1, vcc_lo (0xd5010000 | vD, 0x01a90280 — identical GFX10 & GFX11!)
        cmp w5, shir.SH_OP_CMP
        b.ne .fail
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, shir.VREG_MAX
        b.hs .fail
        and w0, w9, 0xff
        lsr w1, w9, 8
        cmp w0, shir.SH_CMP_COUNT
        b.hs .fail
        cmp w1, shir.SH_CMPTYPE_COUNT
        b.hs .fail
        add w10, w6, RDNA_V0_BASE   // preserve vD across rdna_enc_vcmp (clobbers w1..w6) and rdna_push (clobbers w2..w5)
        add w2, w7, RDNA_V0_BASE
        add w3, w8, RDNA_V0_BASE
        ldr x4, [sp, frame.out + RdnaOut.gen]
        bl rdna_enc_vcmp
        mov w1, w0
        add x0, sp, frame.out
        bl rdna_push
        cbz x0, .fail
        movi w1, 0xd5010000
        orr w1, w1, w10
        movi w2, 0x01a90280
        add x0, sp, frame.out
        bl rdna_push2
        cbz x0, .fail

    .op_nx:
        add x25, x25, 1
        b .op_lp

    .after_ops:
        cbnz w26, .fail         // unclosed if/while
        cbz w28, .fail          // missing SH_OP_END

        // Pad code to 256-byte (64-dword) alignment with s_nop 0 (marked GENERATED | PADDING)
        mov w10, shir.SHPROV_NONE
        str w10, [sp, frame.out + RdnaOut.cur_op]
        mov w10, shir.SHPROV_FLG_GENERATED | shir.SHPROV_FLG_PADDING
        str w10, [sp, frame.out + RdnaOut.cur_flags]
    .pad_lp:
        ldr x4, [sp, frame.out + RdnaOut.count]
        tst x4, RDNA_CODE_ALIGN_DW - 1
        b.eq .pad_done
        add x0, sp, frame.out
        movi w1, RDNA_S_NOP_0
        bl rdna_push
        cbz x0, .fail
        b .pad_lp

    .pad_done:
        // Populate ShaderArtifact
        ldr x4, [sp, frame.out + RdnaOut.count]
        lsl x5, x4, 2           // code_bytes = dwords * 4
        str x5, [x20, shir.ShaderArtifact.code_bytes]
        str w4, [x20, shir.ShaderArtifact.instr_units]
        add w5, w24, 4          // full_regs = vScr0 + 4 (24 / 40 / 72 / 104 VGPRs)
        str w5, [x20, shir.ShaderArtifact.full_regs]
        // const_vec4s: for VS = vs_params (1..3); for CS = LDS 512B blocks
        ldr w4, [sp, frame.stage]
        cmp w4, shir.SH_STAGE_VERTEX
        b.ne .art_lds
        ldr w6, [sp, frame.vs_params]
        b .art_cv4
    .art_lds:
        ldr x6, [sp, frame.lds_bytes]
        cbz x6, .art_cv4
        add x6, x6, 511
        lsr x6, x6, 9
    .art_cv4:
        str w6, [x20, shir.ShaderArtifact.const_vec4s]
        str wzr, [x20, shir.ShaderArtifact.buf_cbase]
        mov w6, RDNA_SGPR_UNIF0
        str w6, [x20, shir.ShaderArtifact.user_cbase]
        // flags = max_cf_depth (so host knows SGPR count = 20 + max_cf_depth)
        str w27, [x20, shir.ShaderArtifact.flags]

        // Emit register allocation records if prov sink is active
        ldr x9, [sp, frame.out + RdnaOut.prov]
        cbz x9, .ret_ok
        ldr x10, [x20, shir.ShaderArtifact.code_bytes]
        // 1) Virtual registers v0..max_vreg -> VGPR v4..v(4+max_vreg)
        ldr w11, [sp, frame.max_vreg]
        mov w12, 0
    .reg_v_lp:
        cmp w12, w11
        b.hi .reg_scr
        mov x0, x9
        mov w1, 0
        mov w2, w10
        mov w3, w12             // vreg=w12, cls=SHREG_CLS_VGPR(0), flg=0
        add w4, w12, RDNA_V0_BASE
        bl rdna_reg_push
        add w12, w12, 1
        b .reg_v_lp
    .reg_scr:
        // 2) Scratch VGPRs vScr0..vScr0+3
        mov w12, 0
    .reg_s_lp:
        cmp w12, 4
        b.hs .reg_cf
        mov x0, x9
        mov w1, 0
        mov w2, w10
        movi w3, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_VGPR << 16) | (shir.SHREG_FLG_SCRATCH << 24)
        add w4, w24, w12
        bl rdna_reg_push
        add w12, w12, 1
        b .reg_s_lp
    .reg_cf:
        // 3) Control-flow save SGPRs s20..s(20+max_cf-1)
        mov w12, 0
    .reg_cf_lp:
        cmp w12, w27
        b.hs .ret_ok
        mov x0, x9
        mov w1, 0
        mov w2, w10
        movi w3, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_SGPR << 16) | (shir.SHREG_FLG_CF_SAVE << 24)
        add w4, w12, RDNA_SGPR_CF0
        bl rdna_reg_push
        add w12, w12, 1
        b .reg_cf_lp

    .ret_ok:
        mov x0, 1
        b .done

    .fail:
        mov x0, 0
    .done:
    end
    ret

end
end
