// std/gpu/adreno/ir3.asm — Layer 1: Adreno A7xx Native `ir3` ISA Lowering Backend (AArch64)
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

if_arch aarch64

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
// Machine-Checkable Contracts
// ============================================================================

contract ir3_push
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, x4, flags
    stack_max 16
    stack_net 0
end

contract ir3_reg_push
    inputs    x0, x1, x2, x3, x4
    outputs   none
    clobbers  x5, x6, x7, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_nop
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_end
    inputs    none
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_jp_nop
    inputs    none
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_br
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_jump
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

contract ir3_enc_cov
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x4, flags
    stack_max 0
    stack_net 0
end

contract ir3_enc_mad_f32
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x4
    stack_max 0
    stack_net 0
end

contract ir3_enc_cat4
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x3
    stack_max 0
    stack_net 0
end

contract ir3_enc_mov_imm
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_mov_const
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_mov_gpr
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_cat2
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x5
    stack_max 0
    stack_net 0
end

contract ir3_enc_sel_b32
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x4
    stack_max 0
    stack_net 0
end

contract ir3_enc_stg_u32
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_ldg_u32
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_ldl_u32
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_stl_u32
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract ir3_enc_fence_glrw
    inputs    none
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_bar_glrw
    inputs    none
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract ir3_enc_atomic_g_add_u32
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x3
    stack_max 0
    stack_net 0
end

contract ir3_enc_bary_f
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x3
    stack_max 0
    stack_net 0
end

contract ir3_enc_sam_f32
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x3
    stack_max 0
    stack_net 0
end

contract ir3_emit_addr64
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 48
    stack_net 0
end

contract ir3_lower_ext_op
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 64
    stack_net 0
end

contract ir3_lower_shader_ir_prov
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 768
    stack_net 0
end

contract ir3_lower_shader_ir
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 768
    stack_net 0
end

// ============================================================================
// Low-Level 64-Bit Instruction Encoders
// ============================================================================

region text, align=4

// ir3_push(x0=Ir3Out*, x1=insn64) -> x0=1 ok / 0 overflow
ir3_push:
    ldr x2, [x0, Ir3Out.count]
    ldr x3, [x0, Ir3Out.cap]
    cmp x2, x3
    b.hs .full
    ldr x4, [x0, Ir3Out.base]
    str x1, [x4, x2, lsl 3]
    add x3, x2, 1
    str x3, [x0, Ir3Out.count]
    ldr x3, [x0, Ir3Out.prov]
    cbz x3, .ok
    ldr x4, [x3, shir.ShaderProvSink.recs]
    cbz x4, .ok
    stp x5, x6, [sp, -16]!
    ldr x5, [x3, shir.ShaderProvSink.rec_cnt]
    ldr x6, [x3, shir.ShaderProvSink.rec_cap]
    cmp x5, x6
    b.hs .p_done
    add x4, x4, x5, lsl 4
    lsl w2, w2, 3
    str w2, [x4, shir.ShaderProvRec.byte_off]
    mov w6, 8
    str w6, [x4, shir.ShaderProvRec.byte_len]
    ldr w6, [x0, Ir3Out.cur_op]
    str w6, [x4, shir.ShaderProvRec.ir_op_idx]
    ldr w6, [x0, Ir3Out.cur_flags]
    str w6, [x4, shir.ShaderProvRec.flags]
    add x5, x5, 1
    str x5, [x3, shir.ShaderProvSink.rec_cnt]
.p_done:
    ldp x5, x6, [sp], 16
.ok:
    mov x0, 1
    ret
.full:
    mov x0, 0
    ret

// ir3_reg_push(x0=ShaderProvSink*, w1=start_off, w2=end_off, w3=vreg|(cls<<16)|(flg<<24), w4=hw_reg)
ir3_reg_push:
    cbz x0, .ir_ret
    ldr x5, [x0, shir.ShaderProvSink.regs]
    cbz x5, .ir_ret
    ldr x6, [x0, shir.ShaderProvSink.reg_cnt]
    ldr x7, [x0, shir.ShaderProvSink.reg_cap]
    cmp x6, x7
    b.hs .ir_ret
    add x7, x5, x6, lsl 4
    str w1, [x7, shir.ShaderRegRec.start_off]
    str w2, [x7, shir.ShaderRegRec.end_off]
    str w3, [x7, shir.ShaderRegRec.vreg]
    str w4, [x7, shir.ShaderRegRec.hw_reg]
    add x6, x6, 1
    str x6, [x0, shir.ShaderProvSink.reg_cnt]
.ir_ret:
    ret

// ir3_enc_nop(w0=rpt(0..7), w1=sy(0/1), w2=ss(0/1)) -> x0=insn64
ir3_enc_nop:
    and x0, x0, 7
    lsl x0, x0, 40
    and x1, x1, 1
    orr x0, x0, x1, lsl 60
    and x2, x2, 1
    orr x0, x0, x2, lsl 44
    ret

// ir3_enc_end() -> x0=insn64 (cat0, opc=6)
ir3_enc_end:
    movi x0, 6 << 55
    ret

// ir3_enc_jp_nop() -> x0=insn64 ((jp)nop: bit 59 = join/reconvergence point)
ir3_enc_jp_nop:
    movi x0, 1 << 59
    ret

// ir3_enc_br(w0=inv1(0/1), w1=signed_off32) -> x0=insn64 (cat0 br [!]p0.x, #off)
ir3_enc_br:
    mov w1, w1                      // zero-extend 32-bit signed delta
    and x0, x0, 1
    movi x2, 1 << 55
    orr x2, x2, x0, lsl 52
    orr x0, x2, x1
    ret

// ir3_enc_jump(w0=signed_off32) -> x0=insn64 (cat0 jump #off)
ir3_enc_jump:
    mov w0, w0                      // zero-extend 32-bit signed delta
    movi x1, 2 << 55
    orr x0, x1, x0
    ret

// ir3_enc_cov(w0=dst_gpr, w1=src_gpr, w2=src_type, w3=dst_type) -> x0=insn64 (cat1 cov)
// Uses IEEE-754 ROUND_EVEN (bit 55 = 1) when converting int->f32, ROUND_ZERO (0) for f32->int.
ir3_enc_cov:
    and x0, x0, 0xff
    and x1, x1, 0xff
    and x2, x2, 7
    and x3, x3, 7
    movi x4, 1 << 61
    cmp w3, IR3_TYPE_F32
    b.ne .no_even
    orr x4, x4, 1 << 55
.no_even:
    orr x4, x4, x2, lsl 50
    orr x4, x4, x3, lsl 46
    orr x4, x4, x0, lsl 32
    orr x0, x4, x1
    ret

// ir3_enc_mad_f32(w0=dst_gpr, w1=src1_gpr, w2=src2_gpr, w3=src3_gpr) -> x0=insn64 (cat3 mad.f32)
ir3_enc_mad_f32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    and x2, x2, 0xff
    and x3, x3, 0xff
    movi x4, (3 << 61) | (7 << 55)
    orr x4, x4, x2, lsl 47
    orr x4, x4, x0, lsl 32
    orr x4, x4, x3, lsl 16
    orr x0, x4, x1
    ret

// ir3_enc_sel_b32(w0=dst_gpr, w1=src1_true, w2=src2_cond, w3=src3_false) -> x0=insn64 (cat3 sel.b32: cond!=0 ? src1 : src3)
ir3_enc_sel_b32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    and x2, x2, 0xff
    and x3, x3, 0xff
    movi x4, (3 << 61) | (8 << 55)
    orr x4, x4, x2, lsl 47
    orr x4, x4, x0, lsl 32
    orr x4, x4, x3, lsl 16
    orr x0, x4, x1
    ret

// ir3_enc_cat4(w0=opc, w1=dst_gpr, w2=src_multisrc) -> x0=insn64 (cat4 SFU, FULL=1)
ir3_enc_cat4:
    and x0, x0, 0x3f
    and x1, x1, 0xff
    and x2, x2, 0xffff
    movi x3, (4 << 61) | (1 << 52)
    orr x3, x3, x0, lsl 53
    orr x3, x3, x1, lsl 32
    orr x0, x3, x2
    ret

// ir3_enc_mov_imm(w0=dst_regid, w1=imm32) -> x0=insn64 (cat1 mov.u32u32 imm)
ir3_enc_mov_imm:
    mov w1, w1                      // zero-extend imm32
    and x0, x0, 0xff
    movi x2, (1 << 61) | (2 << 53) | (3 << 50) | (3 << 46)
    orr x0, x2, x0, lsl 32
    orr x0, x0, x1
    ret

// ir3_enc_mov_const(w0=dst_regid, w1=const_regid) -> x0=insn64 (cat1 mov.u32u32 const)
ir3_enc_mov_const:
    and x0, x0, 0xff
    and x1, x1, 0x7ff
    movi x2, (1 << 61) | (1 << 53) | (3 << 50) | (3 << 46)
    orr x0, x2, x0, lsl 32
    orr x0, x0, x1
    ret

// ir3_enc_mov_gpr(w0=dst_regid, w1=src_regid) -> x0=insn64 (cat1 mov.u32u32 gpr)
ir3_enc_mov_gpr:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (1 << 61) | (0 << 53) | (3 << 50) | (3 << 46)
    orr x0, x2, x0, lsl 32
    orr x0, x0, x1
    ret

// ir3_enc_cat2(w0=op, w1=cond, w2=dst_regid, x3=multisrc1, x4=multisrc2) -> x0=insn64
// Full 32-bit cat2 ALU instruction (FULL=1 at bit 52).
ir3_enc_cat2:
    and x0, x0, 0x3f
    and x1, x1, 7
    and x2, x2, 0xff
    and x3, x3, 0xffff
    and x4, x4, 0xffff
    movi x5, (2 << 61) | (1 << 52)
    orr x5, x5, x0, lsl 53
    orr x5, x5, x1, lsl 48
    orr x5, x5, x2, lsl 32
    orr x5, x5, x4, lsl 16
    orr x0, x5, x3
    ret

// ir3_enc_stg_u32(w0=base_gpr_pair, w1=val_gpr) -> x0=insn64
// Plain stg.u32 g[r{base}+0], r{val}, 1 (verified on Adreno X1-85).
ir3_enc_stg_u32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (6 << 61) | (3 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (3 << 22)
    orr x2, x2, x0, lsl 41
    orr x0, x2, x1, lsl 1
    ret

// ir3_enc_ldg_u32(w0=dst_gpr, w1=base_gpr_pair) -> x0=insn64
// Plain ldg.u32 r{dst}, g[r{base}+0], 1 (cat6, opc=0, imm offset=0, size=1).
ir3_enc_ldg_u32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (6 << 61) | (3 << 49) | (1 << 24) | (1 << 23) | 1
    orr x2, x2, x0, lsl 32
    orr x0, x2, x1, lsl 14
    ret

// ir3_enc_ldl_u32(w0=dst_gpr, w1=addr_gpr) -> x0=insn64
// Load 32-bit word from workgroup shared local memory: ldl.u32 r{dst}, l[r{addr}+0], 1 (cat6, opc=1).
ir3_enc_ldl_u32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (6 << 61) | (1 << 54) | (3 << 49) | (1 << 24) | (1 << 23) | 1
    orr x2, x2, x0, lsl 32
    orr x0, x2, x1, lsl 14
    ret

// ir3_enc_stl_u32(w0=addr_gpr, w1=val_gpr) -> x0=insn64
// Store 32-bit word to workgroup shared local memory: stl.u32 l[r{addr}+0], r{val}, 1 (cat6, opc=4).
ir3_enc_stl_u32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (6 << 61) | (4 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (1 << 23)
    orr x2, x2, x0, lsl 41
    orr x0, x2, x1, lsl 1
    ret

// ir3_enc_fence_glrw() -> x0=insn64
// (sy)fence.g.l.r.w (cat7, opc=1, SY=1, G|L|R|W=0xf, bit49=1).
ir3_enc_fence_glrw:
    movi x0, (7 << 61) | (1 << 60) | (1 << 55) | (0xf << 51) | (1 << 49)
    ret

// ir3_enc_bar_glrw() -> x0=insn64
// (sy)bar.g.l.r.w (cat7, opc=0, SY=1, G|L|R|W=0xf, bit49=1).
ir3_enc_bar_glrw:
    movi x0, (7 << 61) | (1 << 60) | (0xf << 51) | (1 << 49)
    ret

// ir3_enc_atomic_g_add_u32(w0=dst_gpr, w1=addr64_pair, w2=val_gpr) -> x0=insn64
// atomic.g.add.untyped.1d.u32.1.g r{dst}, r{addr64}, r{val} (cat6, opc=16, G=1, type=u32).
ir3_enc_atomic_g_add_u32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    and x2, x2, 0xff
    movi x3, (6 << 61) | (16 << 54) | (1 << 52) | (3 << 49) | 1
    orr x3, x3, x0, lsl 32
    orr x3, x3, x1, lsl 14
    orr x0, x3, x2, lsl 24
    ret

// ir3_enc_bary_f(w0=dst_gpr, w1=vpc_slot, w2=ei) -> x0=insn64
// bary.f [(ei)] r{dst}, vpc_slot, r0.x (cat2, opc=57, FULL=1, src1=0x2000|slot, src2=r0.x).
ir3_enc_bary_f:
    and x0, x0, 0xff
    and x1, x1, 0x3f
    and x2, x2, 1
    movi x3, (2 << 61) | (57 << 53) | (1 << 52) | 0x2000
    orr x3, x3, x0, lsl 32
    orr x3, x3, x2, lsl 47
    orr x0, x3, x1
    ret

// ir3_enc_sam_f32(w0=dst_gpr, w1=src1_uv_gpr, w2=tex_samp_idx) -> x0=insn64
// Cat5 sam.f32 (xyzw)r{dst}, r{src1}, s#{idx}, t#{idx} (Mesa ir3-cat5.xml: cat=5, opc=3, TYPE_F32=1,
// WRMASK=0xf, S2EN_BINDLESS=0, FULL=1).
ir3_enc_sam_f32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    and x2, x2, 0xf
    movi x3, (5 << 61) | (3 << 54) | (1 << 44) | (0xf << 40) | 1
    orr x3, x3, x0, lsl 32
    orr x3, x3, x2, lsl 25              // TEX (bits 31:25)
    orr x3, x3, x2, lsl 21              // SAMP (bits 24:21)
    orr x0, x3, x1, lsl 1               // SRC1 (bits 8:1)
    ret

// ir3_emit_addr64(x0=Ir3Out*, w1=base_cslot, w2=off_gpr, w3=scr0_gpr) -> x0=1 ok / 0 overflow
// Computes exact 64-bit GPU VA with unsigned 32-bit carry into scr0:scr1:
ir3_emit_addr64:
    frame save x30, x19..x22 align 16
        mov x19, x0                 // Ir3Out*
        mov w20, w1                 // base_cslot
        mov w21, w2                 // off_gpr
        mov w22, w3                 // scr0_gpr

        // 1. add.u scr0, off_gpr, c[base_cslot]
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        mov w2, w22
        mov w3, w21
        mov w4, w20
        orr w4, w4, 0x1000
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .done

        // 2. (rpt3)nop
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .done

        // 3. cmps.u.lt scr1, scr0, off_gpr
        mov w0, IR3_OPC_CMPS_U
        mov w1, IR3_COND_LT
        add w2, w22, 1
        mov w3, w22
        mov w4, w21
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .done

        // 4. (rpt3)nop
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .done

        // 5. add.u scr1, scr1, c[base_cslot + 1]
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        add w2, w22, 1
        add w3, w22, 1
        add w4, w20, 1
        orr w4, w4, 0x1000
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .done

        // 6. (rpt5)nop (ALU -> cat6 latency)
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
    .done:
    end
    ret

// ============================================================================
// Portable ShaderIr -> Native Adreno A7xx `ir3` Compiler
// ============================================================================

// ir3_lower_shader_ir(x0=ShaderIr*, x1=out_u64_buf, x2=cap_qwords, x3=ShaderArtifact*) -> x0=1 ok / 0 fail
ir3_lower_shader_ir:
    mov x4, 0
    // fall through into ir3_lower_shader_ir_prov

// ir3_lower_shader_ir_prov(x0=ShaderIr*, x1=out_u64_buf, x2=cap_qwords, x3=ShaderArtifact*, x4=ShaderProvSink*_or_0) -> x0=1/0
ir3_lower_shader_ir_prov:
    frame save x30, x19..x28, locals(out: Ir3Out, cf_stack: u8[512], cf_depth: u32, max_cf_depth: u32, scr0: u32, full_regs: u32, shared_kib: u32, max_cslot: u32, saw_bary_ei: u32, max_vreg: u32) align 16
        mov x19, x0                 // x19 = ShaderIr*
        mov x20, x3                 // x20 = ShaderArtifact*
        str x1,  [sp, frame.out + Ir3Out.base]
        str xzr, [sp, frame.out + Ir3Out.count]
        str x2,  [sp, frame.out + Ir3Out.cap]
        str x4,  [sp, frame.out + Ir3Out.prov]
        mov w9, shir.SHPROV_NONE
        str w9,  [sp, frame.out + Ir3Out.cur_op]
        mov w9, shir.SHPROV_FLG_GENERATED
        str w9,  [sp, frame.out + Ir3Out.cur_flags]
        add x21, sp, frame.out      // x21 = &out
        str wzr, [sp, frame.cf_depth]
        str wzr, [sp, frame.max_cf_depth]
        str wzr, [sp, frame.shared_kib]
        str wzr, [sp, frame.max_cslot]
        str wzr, [sp, frame.saw_bary_ei]

        ldr w9, [x19, shir.ShaderIr.num_bufs]
        lsr w10, w9, 8
        cmp w10, shir.SH_STAGE_COUNT
        b.hs .fail
        and w9, w9, 0xff
        cmp w9, shir.BUF_MAX
        b.hi .fail

        ldr x22, [x19, shir.ShaderIr.ops]
        ldr x23, [x19, shir.ShaderIr.count]

        // Pre-scan referenced virtual registers to select two-tier scratch placement:
        //   all vregs < 16  -> scr0=20 (r5.x..w), full_regs=6  (preserves Phase 2/2.5 binaries!)
        //   any vreg 16..31 -> scr0=36 (r9.x..w), full_regs=10 (supports full v0..v31!)
        mov w10, 0                  // max_vreg = 0
        mov x11, 0
    .scan_lp:
        cmp x11, x23
        b.hs .scan_done
        add x12, x22, x11, lsl 3
        ldrb w9,  [x12, shir.ShaderIrOp.op]
        ldrb w13, [x12, shir.ShaderIrOp.dst]
        ldrb w14, [x12, shir.ShaderIrOp.src0]
        ldrb w15, [x12, shir.ShaderIrOp.src1]
        cbz w9, .scan_done
        // Check dst vreg (all ops < IF except STORE_U32, plus LOAD_SHARED_U32, ATOMIC_ADD_U32, BARY_F)
        cmp w9, shir.SH_OP_STORE_U32
        b.eq .scan_no_dst
        cmp w9, shir.SH_OP_LOAD_SHARED_U32
        b.eq .scan_chk_dst
        cmp w9, shir.SH_OP_ATOMIC_ADD_U32
        b.eq .scan_chk_dst
        cmp w9, shir.SH_OP_BARY_F
        b.eq .scan_chk_dst
        cmp w9, shir.SH_OP_SAMPLE_TEX2D
        b.ne .scan_chk_if
        add w13, w13, 3             // SAMPLE_TEX2D writes dst..dst+3!
        b .scan_chk_dst
    .scan_chk_if:
        cmp w9, shir.SH_OP_FSIN
        b.hs .scan_chk_dst
        cmp w9, shir.SH_OP_IF
        b.hs .scan_no_dst
    .scan_chk_dst:
        cmp w13, w10
        csel w10, w13, w10, hi
    .scan_no_dst:
        // Check src0 vreg (ops >= ADD_U32 except LOAD_U32, ELSE, ENDIF, WHILE_BEGIN, WHILE_END, BARRIER, SHARED_BYTES, BARY_F)
        cmp w9, shir.SH_OP_ADD_U32
        b.lo .scan_no_s0
        cmp w9, shir.SH_OP_LOAD_U32
        b.eq .scan_no_s0
        cmp w9, shir.SH_OP_ELSE
        b.eq .scan_no_s0
        cmp w9, shir.SH_OP_ENDIF
        b.eq .scan_no_s0
        cmp w9, shir.SH_OP_WHILE_BEGIN
        b.eq .scan_no_s0
        cmp w9, shir.SH_OP_WHILE_END
        b.eq .scan_no_s0
        cmp w9, shir.SH_OP_BARRIER
        b.eq .scan_no_s0
        cmp w9, shir.SH_OP_SHARED_BYTES
        b.eq .scan_no_s0
        cmp w9, shir.SH_OP_BARY_F
        b.eq .scan_no_s0
        cmp w14, w10
        csel w10, w14, w10, hi
    .scan_no_s0:
        // Check src1 vreg (ADD..XOR, STORE, LOAD, FADD..FMA, IF, WHILE_COND, STORE_SHARED, ATOMIC_ADD)
        cmp w9, shir.SH_OP_ADD_U32
        b.lo .scan_no_s1
        cmp w9, shir.SH_OP_XOR_U32
        b.ls .scan_chk_s1
        cmp w9, shir.SH_OP_STORE_U32
        b.eq .scan_chk_s1
        cmp w9, shir.SH_OP_LOAD_U32
        b.eq .scan_chk_s1
        cmp w9, shir.SH_OP_FADD
        b.lo .scan_no_s1
        cmp w9, shir.SH_OP_FMA
        b.ls .scan_chk_s1
        cmp w9, shir.SH_OP_IF
        b.eq .scan_chk_s1
        cmp w9, shir.SH_OP_WHILE_COND
        b.eq .scan_chk_s1
        cmp w9, shir.SH_OP_STORE_SHARED_U32
        b.eq .scan_chk_s1
        cmp w9, shir.SH_OP_ATOMIC_ADD_U32
        b.eq .scan_chk_s1
        cmp w9, shir.SH_OP_SAMPLE_TEX2D
        b.eq .scan_chk_s1
        // Ops >= SH_OP_SELECT (52..66): src1 is either a vreg (SELECT/PACK_F16/CMP/FMAMK/FMAAK) or 0
        cmp w9, shir.SH_OP_SELECT
        b.lo .scan_no_s1
    .scan_chk_s1:
        cmp w15, w10
        csel w10, w15, w10, hi
    .scan_no_s1:
        // Check src2 vreg in imm32 for SH_OP_FMA, SH_OP_FNMA, and SH_OP_SELECT
        cmp w9, shir.SH_OP_FMA
        b.eq .scan_chk_imm_reg
        cmp w9, shir.SH_OP_FNMA
        b.eq .scan_chk_imm_reg
        cmp w9, shir.SH_OP_SELECT
        b.ne .scan_next
    .scan_chk_imm_reg:
        ldr w15, [x12, shir.ShaderIrOp.imm32]
        cmp w15, w10
        csel w10, w15, w10, hi
    .scan_next:
        add x11, x11, 1
        b .scan_lp
    .scan_done:
        cmp w10, 32
        b.hs .fail
        str w10, [sp, frame.max_vreg]
        mov w11, IR3_REG_SCR0_LO
        mov w12, IR3_FULL_REGS_LO
        cmp w10, 16
        b.lo .set_tier
        mov w11, IR3_REG_SCR0_HI
        mov w12, IR3_FULL_REGS_HI
    .set_tier:
        str w11, [sp, frame.scr0]
        str w12, [sp, frame.full_regs]

        mov x24, 0                  // i = 0
        mov w25, 0                  // saw_end = 0

    .op_lp:
        cmp x24, x23
        b.hs .finish
        add x26, x22, x24, lsl 3    // x26 = &ops[i]
        ldrb w9,  [x26, shir.ShaderIrOp.op]
        ldrb w27, [x26, shir.ShaderIrOp.dst]
        ldrb w28, [x26, shir.ShaderIrOp.src0]

        // Update provenance cursor for this IR op
        str w24, [x21, Ir3Out.cur_op]
        mov w10, 0
        cmp w9, shir.SH_OP_IF
        b.lo .prov_chk_bar
        cmp w9, shir.SH_OP_WHILE_END
        b.hi .prov_chk_bar
        mov w10, shir.SHPROV_FLG_CONTROL_FLOW
        b .prov_set_flg
    .prov_chk_bar:
        cmp w9, shir.SH_OP_BARRIER
        b.ne .prov_set_flg
        mov w10, shir.SHPROV_FLG_HAZARD_SYNC
    .prov_set_flg:
        str w10, [x21, Ir3Out.cur_flags]

        // ---- SH_OP_END ----
        cmp w9, shir.SH_OP_END
        b.ne .not_end
        ldr w10, [sp, frame.cf_depth]
        cbnz w10, .fail             // reject end_shader inside unclosed if/while!
        mov w0, 0
        mov w1, 1                   // (sy) wait for all cat6 stores/loads
        mov w2, 1                   // (ss) wait for short sync
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        bl ir3_enc_end
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w25, 1
        b .finish
    .not_end:

        // ---- SH_OP_MOV_IMM ----
        cmp w9, shir.SH_OP_MOV_IMM
        b.ne .not_mov_imm
        cmp w27, shir.VREG_MAX
        b.hs .fail
        add w0, w27, IR3_REG_V0_BASE
        ldr w1, [x26, shir.ShaderIrOp.imm32]
        bl ir3_enc_mov_imm
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_mov_imm:

        // ---- SH_OP_MOV_UNIFORM ----
        cmp w9, shir.SH_OP_MOV_UNIFORM
        b.ne .not_mov_unif
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.UNIF_MAX
        b.hs .fail
        ldr w1, [x19, shir.ShaderIr.num_bufs]
        and w1, w1, 0xff
        add w1, w28, w1, lsl 1      // cslot = num_bufs * 2 + uniform_slot
        ldr w10, [sp, frame.max_cslot]
        cmp w1, w10
        csel w10, w1, w10, hi
        str w10, [sp, frame.max_cslot]
        add w0, w27, IR3_REG_V0_BASE
        bl ir3_enc_mov_const
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_mov_unif:

        // ---- SH_OP_MOV_SYS ----
        cmp w9, shir.SH_OP_MOV_SYS
        b.ne .not_mov_sys
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.SH_SYS_COUNT
        b.hs .fail
        cmp w28, shir.SH_SYS_IN_POS_X
        b.lo .sys_compute
        // Track 4 VS vertex inputs: IN_POS_{X,Y,Z,W} (9..12 -> r0.xyzw = 0..3),
        // IN_COL_{X,Y,Z,W} (13..16 -> r1.xyzw = 4..7)
        add w0, w27, IR3_REG_V0_BASE
        sub w1, w28, shir.SH_SYS_IN_POS_X   // regid 0..7
        bl ir3_enc_mov_gpr
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .sys_compute:
        cmp w28, shir.SH_SYS_WG_ID_X
        b.hs .sys_not_local
        // LOCAL_ID_X/Y/Z -> r0.{x,y,z}
        add w0, w27, IR3_REG_V0_BASE
        mov w1, w28                 // regid 0, 1, or 2
        bl ir3_enc_mov_gpr
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .sys_not_local:
        cmp w28, shir.SH_SYS_GLOBAL_ID_X
        b.hs .sys_global
        // WG_ID_X/Y/Z -> r48.{x,y,z} (192..194)
        add w0, w27, IR3_REG_V0_BASE
        sub w1, w28, shir.SH_SYS_WG_ID_X
        add w1, w1, IR3_REG_WGID_X
        bl ir3_enc_mov_gpr
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .sys_global:
        // GLOBAL_ID_{X,Y,Z} = wg_id * local_dim + local_id (valid for any local_dim < 2^24!)
        sub w14, w28, shir.SH_SYS_GLOBAL_ID_X   // axis = 0, 1, 2
        // Load local_dim into w1
        ldr w1, [x19, shir.ShaderIr.local_x]
        cmp w14, 1
        b.ne .g_not_y
        ldr w1, [x19, shir.ShaderIr.local_y]
    .g_not_y:
        cmp w14, 2
        b.ne .g_have_dim
        ldr w1, [x19, shir.ShaderIr.local_z]
    .g_have_dim:
        mov w15, w14                // save axis (0..2) in w15
        ldr w0, [sp, frame.scr0]
        bl ir3_enc_mov_imm          // scr0 = local_dim
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // mul.u24 scr1, r48.{axis}, scr0
        mov w0, IR3_OPC_MUL_U24
        mov w1, 0
        ldr w4, [sp, frame.scr0]
        add w2, w4, 1
        add w3, w15, IR3_REG_WGID_X
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // add.u dst, scr1, r0.{axis}
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        ldr w3, [sp, frame.scr0]
        add w3, w3, 1
        mov w4, w15                 // r0.{axis}
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_mov_sys:

        // ---- Binary GPR-GPR ops: ADD, SUB, AND, OR, XOR ----
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        cmp w9, shir.SH_OP_ADD_U32
        b.ne .not_add
        mov w0, IR3_OPC_ADD_U
        b .do_bin_cat2
    .not_add:
        cmp w9, shir.SH_OP_SUB_U32
        b.ne .not_sub
        mov w0, IR3_OPC_SUB_U
        b .do_bin_cat2
    .not_sub:
        cmp w9, shir.SH_OP_AND_U32
        b.ne .not_and
        mov w0, IR3_OPC_AND_B
        b .do_bin_cat2
    .not_and:
        cmp w9, shir.SH_OP_OR_U32
        b.ne .not_or
        mov w0, IR3_OPC_OR_B
        b .do_bin_cat2
    .not_or:
        cmp w9, shir.SH_OP_XOR_U32
        b.ne .not_xor
        mov w0, IR3_OPC_XOR_B
    .do_bin_cat2:
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        add w4, w14, IR3_REG_V0_BASE
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_xor:

        // ---- SH_OP_MUL_U32: exact 32x32->low32 via 3x 16x16->32 mull.u decomposition ----
        // On Adreno ir3, mull.u multiplies low 16 bits of both operands: (a&0xffff)*(b&0xffff).
        // r5.x = mull.u(a, b); r5.y = a >> 16; r5.w = b >> 16; (rpt3)nop
        // r5.y = mull.u(r5.y, b); r5.z = mull.u(a, r5.w); (rpt3)nop
        // r5.z = add.u(r5.y, r5.z); (rpt3)nop
        // r5.z = shl.b(r5.z, 16); (rpt3)nop
        // dst  = add.u(r5.x, r5.z)
        cmp w9, shir.SH_OP_MUL_U32
        b.ne .not_mul
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        add w14, w14, IR3_REG_V0_BASE       // w14 = b_gpr
        add w15, w28, IR3_REG_V0_BASE       // w15 = a_gpr
        // scr0 = mull.u(a, b) = a_lo * b_lo
        mov w0, IR3_OPC_MULL_U
        mov w1, 0
        ldr w2, [sp, frame.scr0]
        mov w3, w15
        mov w4, w14
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // scr1 = shr.b(a, 16) = a_hi
        mov w0, IR3_OPC_SHR_B
        mov w1, 0
        ldr w2, [sp, frame.scr0]
        add w2, w2, 1
        mov w3, w15
        mov w4, 0x2000 | 16
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // scr3 = shr.b(b, 16) = b_hi
        mov w0, IR3_OPC_SHR_B
        mov w1, 0
        ldr w2, [sp, frame.scr0]
        add w2, w2, 3
        mov w3, w14
        mov w4, 0x2000 | 16
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // scr1 = mull.u(scr1, b) = a_hi * b_lo
        mov w0, IR3_OPC_MULL_U
        mov w1, 0
        ldr w2, [sp, frame.scr0]
        add w2, w2, 1
        mov w3, w2
        mov w4, w14
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // scr2 = mull.u(a, scr3) = a_lo * b_hi
        mov w0, IR3_OPC_MULL_U
        mov w1, 0
        ldr w2, [sp, frame.scr0]
        add w4, w2, 3
        add w2, w2, 2
        mov w3, w15
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // scr2 = add.u(scr1, scr2) = a_hi*b_lo + a_lo*b_hi
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        ldr w2, [sp, frame.scr0]
        add w3, w2, 1
        add w2, w2, 2
        mov w4, w2
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // scr2 = shl.b(scr2, 16)
        mov w0, IR3_OPC_SHL_B
        mov w1, 0
        ldr w2, [sp, frame.scr0]
        add w2, w2, 2
        mov w3, w2
        mov w4, 0x2000 | 16
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // dst = add.u(scr0, scr2)
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        ldr w3, [sp, frame.scr0]
        add w4, w3, 2
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_mul:

        // ---- Shift-by-immediate ops: SHL_U32_IMM, SHR_U32_IMM ----
        cmp w9, shir.SH_OP_SHL_U32_IMM
        b.ne .not_shl
        mov w0, IR3_OPC_SHL_B
        b .do_shift_imm
    .not_shl:
        cmp w9, shir.SH_OP_SHR_U32_IMM
        b.ne .not_shr
        mov w0, IR3_OPC_SHR_B
    .do_shift_imm:
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        ldr w4, [x26, shir.ShaderIrOp.imm32]
        and w4, w4, 31
        orr w4, w4, 0x2000                  // multisrc-imm: bits 13:11 = 100 (4 << 11 = 0x2000)
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_shr:

        // ---- 32-bit Immediate ALU ops: ADD_U32_IMM, AND_U32_IMM, OR_U32_IMM ----
        // Signed imm11 (-1024..1023) encodes inline; outside range materializes via mov.u32u32 r5.x, imm32!
        cmp w9, shir.SH_OP_ADD_U32_IMM
        b.ne .not_addi
        mov w15, IR3_OPC_ADD_U
        b .do_imm32_alu
    .not_addi:
        cmp w9, shir.SH_OP_AND_U32_IMM
        b.ne .not_andi
        mov w15, IR3_OPC_AND_B
        b .do_imm32_alu
    .not_andi:
        cmp w9, shir.SH_OP_OR_U32_IMM
        b.ne .not_ori
        mov w15, IR3_OPC_OR_B
    .do_imm32_alu:
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        ldr w14, [x26, shir.ShaderIrOp.imm32]
        // Check if (int32_t)w14 fits signed 11-bit [-1024, 1023]: (w14 + 1024) <= 2047 unsigned
        add w10, w14, 1024
        cmp w10, 2047
        b.hi .imm32_mat
        mov w0, w15
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        and w4, w14, 0x7ff
        orr w4, w4, 0x2000
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .imm32_mat:
        ldr w0, [sp, frame.scr0]
        mov w1, w14
        bl ir3_enc_mov_imm
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, w15
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        ldr w4, [sp, frame.scr0]
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_ori:

        // ---- SH_OP_STORE_U32: buf[dst][byte_off=src0] = val=src1 ----
        cmp w9, shir.SH_OP_STORE_U32
        b.ne .not_store
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        ldr w10, [x19, shir.ShaderIr.num_bufs]
        and w10, w10, 0xff
        cmp w27, w10
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        mov x0, x21
        lsl w1, w27, 1                      // base_cslot = buf_id * 2
        add w2, w28, IR3_REG_V0_BASE        // byte_off GPR
        ldr w3, [sp, frame.scr0]
        bl ir3_emit_addr64
        cbz x0, .fail
        ldr w0, [sp, frame.scr0]
        add w1, w14, IR3_REG_V0_BASE
        bl ir3_enc_stg_u32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // (ss)nop resolves cat6 WAR hazard on scr0:scr1 and val_gpr (Mesa ir3_legalize.c)
        mov w0, 0
        mov w1, 0
        mov w2, 1
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op
    .not_store:

        // ---- SH_OP_MOV_REG: dst = src0 ----
        cmp w9, shir.SH_OP_MOV_REG
        b.ne .not_mov_reg
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        add w0, w27, IR3_REG_V0_BASE
        add w1, w28, IR3_REG_V0_BASE
        bl ir3_enc_mov_gpr
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_mov_reg:

        // ---- SH_OP_LOAD_U32: dst = buf[src0][byte_off=src1] ----
        cmp w9, shir.SH_OP_LOAD_U32
        b.ne .not_load
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        ldr w10, [x19, shir.ShaderIr.num_bufs]
        and w10, w10, 0xff
        cmp w28, w10
        b.hs .fail
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        mov x0, x21
        lsl w1, w28, 1                      // base_cslot = buf_id * 2
        add w2, w14, IR3_REG_V0_BASE        // byte_off GPR
        ldr w3, [sp, frame.scr0]
        bl ir3_emit_addr64
        cbz x0, .fail
        add w0, w27, IR3_REG_V0_BASE
        ldr w1, [sp, frame.scr0]
        bl ir3_enc_ldg_u32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // (sy)nop waits for global memory load completion before consumer reads dst
        mov w0, 0
        mov w1, 1
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op
    .not_load:

        // ---- Phase 3: f32 Binary ALU (FADD, FSUB, FMUL, FMIN, FMAX) ----
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        cmp w9, shir.SH_OP_FADD
        b.ne .not_fadd
        mov w0, IR3_OPC_ADD_F
        b .do_bin_cat2
    .not_fadd:
        cmp w9, shir.SH_OP_FMUL
        b.ne .not_fmul
        mov w0, IR3_OPC_MUL_F
        b .do_bin_cat2
    .not_fmul:
        cmp w9, shir.SH_OP_FMIN
        b.ne .not_fmin
        mov w0, IR3_OPC_MIN_F
        b .do_bin_cat2
    .not_fmin:
        cmp w9, shir.SH_OP_FMAX
        b.ne .not_fmax
        mov w0, IR3_OPC_MAX_F
        b .do_bin_cat2
    .not_fmax:
        cmp w9, shir.SH_OP_FSUB
        b.ne .not_fsub
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        mov w0, IR3_OPC_ADD_F
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        add w4, w14, IR3_REG_V0_BASE
        orr w4, w4, 0x4000                  // (neg) on src2 -> add.f dst, src0, (neg)src1
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_fsub:

        // ---- SH_OP_FMA / SH_OP_SELECT: cat3 mad.f32 / sel.b32 ----
        cmp w9, shir.SH_OP_FMA
        b.ne .not_fma
        ldr w15, [x26, shir.ShaderIrOp.imm32]
        cmp w27, 32
        b.hs .fail
        cmp w28, 32
        b.hs .fail
        cmp w14, 32
        b.hs .fail
        cmp w15, 32
        b.hs .fail
        add w0, w27, IR3_REG_V0_BASE
        add w1, w28, IR3_REG_V0_BASE
        add w2, w14, IR3_REG_V0_BASE
        add w3, w15, IR3_REG_V0_BASE
        bl ir3_enc_mad_f32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_fma:
        cmp w9, shir.SH_OP_SELECT
        b.ne .not_sel
        ldr w15, [x26, shir.ShaderIrOp.imm32]
        cmp w27, 32
        b.hs .fail
        cmp w28, 32
        b.hs .fail
        cmp w14, 32
        b.hs .fail
        cmp w15, 32
        b.hs .fail
        add w0, w27, IR3_REG_V0_BASE
        add w1, w14, IR3_REG_V0_BASE        // src1 = true val
        add w2, w28, IR3_REG_V0_BASE        // src2 = cond
        add w3, w15, IR3_REG_V0_BASE        // src3 = false val
        bl ir3_enc_sel_b32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_sel:

        // ---- Unary Float ALU: FNEG, FABS, FFLOOR ----
        cmp w9, shir.SH_OP_FNEG
        b.ne .not_fneg
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        mov w0, IR3_OPC_ABSNEG_F
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        orr w3, w3, 0x4000                  // (neg)
        mov w4, 0
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_fneg:
        cmp w9, shir.SH_OP_FABS
        b.ne .not_fabs
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        mov w0, IR3_OPC_ABSNEG_F
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        orr w3, w3, 0x8000                  // (abs)
        mov w4, 0
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_fabs:
        cmp w9, shir.SH_OP_FFLOOR
        b.ne .not_ffloor
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        mov w0, IR3_OPC_FLOOR_F
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        mov w4, 0
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_ffloor:

        // ---- Cat4 SFU: FRCP, FRSQ, FSQRT, FSIN, FCOS, FEXP2, FLOG2 ----
        cmp w9, shir.SH_OP_FRCP
        b.ne .not_frcp
        mov w15, IR3_CAT4_RCP
        b .do_cat4
    .not_frcp:
        cmp w9, shir.SH_OP_FRSQ
        b.ne .not_frsq
        mov w15, IR3_CAT4_RSQ
        b .do_cat4
    .not_frsq:
        cmp w9, shir.SH_OP_FSQRT
        b.ne .not_fsqrt_chk
        mov w15, IR3_CAT4_SQRT
        b .do_cat4
    .not_fsqrt_chk:
        cmp w9, shir.SH_OP_FLOG2
        b.ne .not_flog2
        mov w15, IR3_CAT4_LOG2
        b .do_cat4
    .not_flog2:
        cmp w9, shir.SH_OP_FEXP2
        b.ne .not_fexp2
        mov w15, IR3_CAT4_EXP2
        b .do_cat4
    .not_fexp2:
        cmp w9, shir.SH_OP_FSIN
        b.ne .not_fsin
        mov w15, IR3_CAT4_SIN
        b .do_cat4
    .not_fsin:
        cmp w9, shir.SH_OP_FCOS
        b.ne .not_fcos
        mov w15, IR3_CAT4_COS
    .do_cat4:
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        // (rpt5)nop guarantees >= 6 cycles ALU->SFU delay regardless of prior op
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, w15
        add w1, w27, IR3_REG_V0_BASE
        add w2, w28, IR3_REG_V0_BASE
        bl ir3_enc_cat4
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // (ss)nop waits for SFU pipeline completion before consumer reads dst
        mov w0, 0
        mov w1, 0
        mov w2, 1
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op
    .not_fcos:
        // SH_OP_FFRACT: floor.f scr0, src0; (rpt5)nop; add.f dst, src0, -scr0
        cmp w9, shir.SH_OP_FFRACT
        b.ne .not_fsqrt
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        ldr w15, [sp, frame.scr0]
        mov w0, IR3_OPC_FLOOR_F
        mov w1, 0
        mov w2, w15
        add w3, w28, IR3_REG_V0_BASE
        mov w4, 0
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        ldr w15, [sp, frame.scr0]
        mov w0, IR3_OPC_ADD_F
        mov w1, 0x20                // negate src1 -> dst = src0 - floor(src0)
        add w2, w27, IR3_REG_V0_BASE
        add w3, w28, IR3_REG_V0_BASE
        mov w4, w15
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_fsqrt:

        // ---- Cat1 Type Conversions: U32_TO_F32, F32_TO_U32, S32_TO_F32, F32_TO_S32 ----
        cmp w9, shir.SH_OP_U32_TO_F32
        b.ne .not_u2f
        mov w2, IR3_TYPE_U32
        mov w3, IR3_TYPE_F32
        b .do_cov
    .not_u2f:
        cmp w9, shir.SH_OP_F32_TO_U32
        b.ne .not_f2u
        mov w2, IR3_TYPE_F32
        mov w3, IR3_TYPE_U32
        b .do_cov
    .not_f2u:
        cmp w9, shir.SH_OP_S32_TO_F32
        b.ne .not_s2f
        mov w2, IR3_TYPE_S32
        mov w3, IR3_TYPE_F32
        b .do_cov
    .not_s2f:
        cmp w9, shir.SH_OP_F32_TO_S32
        b.ne .not_f2s
        mov w2, IR3_TYPE_F32
        mov w3, IR3_TYPE_S32
    .do_cov:
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        add w0, w27, IR3_REG_V0_BASE
        add w1, w28, IR3_REG_V0_BASE
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_f2s:
        // ---- Structured Control Flow: IF / ELSE / ENDIF / WHILE_BEGIN / WHILE_COND / WHILE_END ----
        cmp w9, shir.SH_OP_IF
        b.ne .not_if
        ldr w10, [sp, frame.cf_depth]
        cmp w10, shir.SH_CF_MAX_DEPTH
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        ldr w15, [x26, shir.ShaderIrOp.imm32]
        and w1, w15, 0xff                   // cond
        lsr w11, w15, 8                     // cmptype
        cmp w1, shir.SH_CMP_COUNT
        b.hs .fail
        cmp w11, shir.SH_CMPTYPE_COUNT
        b.hs .fail
        mov w0, IR3_OPC_CMPS_U
        cmp w11, shir.SH_CMPTYPE_F32
        b.ne .if_ct_s
        mov w0, IR3_OPC_CMPS_F
        b .if_ct_ok
    .if_ct_s:
        cmp w11, shir.SH_CMPTYPE_S32
        b.ne .if_ct_ok
        mov w0, IR3_OPC_CMPS_S
    .if_ct_ok:
        mov w2, IR3_REG_P0_X
        add w3, w28, IR3_REG_V0_BASE
        add w4, w14, IR3_REG_V0_BASE
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // (rpt5)nop: 6-cycle ALU -> cat0 flow predicate latency
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Record br_idx, emit br !p0.x, #0 placeholder
        ldr x15, [x21, Ir3Out.count]
        mov w0, 1                           // inv1 = 1 (!p0.x)
        mov w1, 0
        bl ir3_enc_br
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Push CF_IF frame
        ldr w10, [sp, frame.cf_depth]
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        mov w12, IR3_CF_IF
        str w12, [x11, 0]
        str w15, [x11, 4]                   // patch_idx = br_idx
        str wzr, [x11, 8]
        add w10, w10, 1
        str w10, [sp, frame.cf_depth]
        ldr w12, [sp, frame.max_cf_depth]
        cmp w10, w12
        csel w12, w10, w12, hi
        str w12, [sp, frame.max_cf_depth]
        b .next_op
    .not_if:

        cmp w9, shir.SH_OP_ELSE
        b.ne .not_else
        ldr w10, [sp, frame.cf_depth]
        cbz w10, .fail
        sub w10, w10, 1
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        ldr w12, [x11, 0]
        cmp w12, IR3_CF_IF
        b.ne .fail
        // Emit jump #0 (placeholder -> merge_idx)
        ldr x14, [x21, Ir3Out.count]        // jmp_idx
        mov w0, 0
        bl ir3_enc_jump
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Emit (jp)nop at else_idx
        ldr x15, [x21, Ir3Out.count]        // else_idx
        bl ir3_enc_jp_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Patch original IF br !p0.x with (else_idx - br_idx)
        ldr w10, [sp, frame.cf_depth]
        sub w10, w10, 1
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        ldr w13, [x11, 4]                   // br_idx
        sub w9, w15, w13
        ldr x12, [x21, Ir3Out.base]
        add x12, x12, x13, lsl 3
        str w9, [x12]                       // low 32 bits = IMMED
        mov w12, IR3_CF_IF_ELSE
        str w12, [x11, 0]
        str w14, [x11, 4]                   // patch_idx = jmp_idx
        b .next_op
    .not_else:

        cmp w9, shir.SH_OP_ENDIF
        b.ne .not_endif
        ldr w10, [sp, frame.cf_depth]
        cbz w10, .fail
        sub w10, w10, 1
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        ldr w12, [x11, 0]
        cmp w12, IR3_CF_IF
        b.eq .endif_ok
        cmp w12, IR3_CF_IF_ELSE
        b.ne .fail
    .endif_ok:
        // Emit (jp)nop at merge_idx
        ldr x15, [x21, Ir3Out.count]        // merge_idx
        bl ir3_enc_jp_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Patch br_idx (or jmp_idx) with (merge_idx - patch_idx)
        ldr w10, [sp, frame.cf_depth]
        sub w10, w10, 1
        str w10, [sp, frame.cf_depth]
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        ldr w13, [x11, 4]                   // patch_idx
        sub w9, w15, w13
        ldr x12, [x21, Ir3Out.base]
        add x12, x12, x13, lsl 3
        str w9, [x12]
        b .next_op
    .not_endif:

        cmp w9, shir.SH_OP_WHILE_BEGIN
        b.ne .not_wbegin
        ldr w10, [sp, frame.cf_depth]
        cmp w10, shir.SH_CF_MAX_DEPTH
        b.hs .fail
        ldr x15, [x21, Ir3Out.count]        // hdr_idx
        bl ir3_enc_jp_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        ldr w10, [sp, frame.cf_depth]
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        mov w12, IR3_CF_WHILE_HDR
        str w12, [x11, 0]
        str wzr, [x11, 4]
        str w15, [x11, 8]                   // hdr_idx
        add w10, w10, 1
        str w10, [sp, frame.cf_depth]
        ldr w12, [sp, frame.max_cf_depth]
        cmp w10, w12
        csel w12, w10, w12, hi
        str w12, [sp, frame.max_cf_depth]
        b .next_op
    .not_wbegin:

        cmp w9, shir.SH_OP_WHILE_COND
        b.ne .not_wcond
        ldr w10, [sp, frame.cf_depth]
        cbz w10, .fail
        sub w10, w10, 1
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        ldr w12, [x11, 0]
        cmp w12, IR3_CF_WHILE_HDR
        b.ne .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        ldr w15, [x26, shir.ShaderIrOp.imm32]
        and w1, w15, 0xff                   // cond
        lsr w11, w15, 8                     // cmptype
        cmp w1, shir.SH_CMP_COUNT
        b.hs .fail
        cmp w11, shir.SH_CMPTYPE_COUNT
        b.hs .fail
        mov w0, IR3_OPC_CMPS_U
        cmp w11, shir.SH_CMPTYPE_F32
        b.ne .wc_ct_s
        mov w0, IR3_OPC_CMPS_F
        b .wc_ct_ok
    .wc_ct_s:
        cmp w11, shir.SH_CMPTYPE_S32
        b.ne .wc_ct_ok
        mov w0, IR3_OPC_CMPS_S
    .wc_ct_ok:
        mov w2, IR3_REG_P0_X
        add w3, w28, IR3_REG_V0_BASE
        add w4, w14, IR3_REG_V0_BASE
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        ldr x15, [x21, Ir3Out.count]        // br_idx
        mov w0, 1                           // inv1 = 1 (!p0.x)
        mov w1, 0
        bl ir3_enc_br
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        ldr w10, [sp, frame.cf_depth]
        sub w10, w10, 1
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        mov w12, IR3_CF_WHILE_COND
        str w12, [x11, 0]
        str w15, [x11, 4]                   // patch_idx = br_idx
        b .next_op
    .not_wcond:

        cmp w9, shir.SH_OP_WHILE_END
        b.ne .not_wend
        ldr w10, [sp, frame.cf_depth]
        cbz w10, .fail
        sub w10, w10, 1
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        ldr w12, [x11, 0]
        cmp w12, IR3_CF_WHILE_COND
        b.ne .fail
        ldr w14, [x11, 8]                   // hdr_idx
        ldr x15, [x21, Ir3Out.count]        // back_idx
        sub w0, w14, w15                    // signed negative delta (hdr_idx - back_idx)
        bl ir3_enc_jump
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Emit (jp)nop at exit_idx
        ldr x15, [x21, Ir3Out.count]        // exit_idx
        bl ir3_enc_jp_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Patch WHILE_COND br !p0.x with (exit_idx - br_idx)
        ldr w10, [sp, frame.cf_depth]
        sub w10, w10, 1
        str w10, [sp, frame.cf_depth]
        add x11, sp, frame.cf_stack
        add x11, x11, x10, lsl 4
        ldr w13, [x11, 4]
        sub w9, w15, w13
        ldr x12, [x21, Ir3Out.base]
        add x12, x12, x13, lsl 3
        str w9, [x12]
        b .next_op
    .not_wend:

        // ---- Track 3: SH_OP_LOAD_SHARED_U32 (dst = l[src0]) ----
        cmp w9, shir.SH_OP_LOAD_SHARED_U32
        b.ne .not_ld_sh
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        // (rpt5)nop ensures ALU -> cat6 ldl address writeback is visible on A7xx
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        add w0, w27, IR3_REG_V0_BASE
        add w1, w28, IR3_REG_V0_BASE
        bl ir3_enc_ldl_u32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 0
        mov w1, 1                           // (sy)(ss)nop resolves cat6 ldl RAW hazard (A7xx LDS uses (ss)!)
        mov w2, 1
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op
    .not_ld_sh:

        // ---- Track 3: SH_OP_STORE_SHARED_U32 (l[src0] = src1) ----
        cmp w9, shir.SH_OP_STORE_SHARED_U32
        b.ne .not_st_sh
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        // (rpt5)nop ensures ALU -> cat6 stl address/value writeback is visible on A7xx
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        add w0, w28, IR3_REG_V0_BASE
        add w1, w14, IR3_REG_V0_BASE
        bl ir3_enc_stl_u32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 0
        mov w1, 0
        mov w2, 1                           // (ss)nop resolves cat6 WAR hazard
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op
    .not_st_sh:

        // ---- Track 3: SH_OP_BARRIER ((sy)fence.g.l.r.w + (sy)bar.g.l.r.w + (sy)(ss)nop) ----
        cmp w9, shir.SH_OP_BARRIER
        b.ne .not_bar
        bl ir3_enc_fence_glrw
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        bl ir3_enc_bar_glrw
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 0
        mov w1, 1
        mov w2, 1
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op
    .not_bar:

        // ---- Track 3: SH_OP_ATOMIC_ADD_U32 (dst = atomic_add(buf[imm32][src0], src1)) ----
        cmp w9, shir.SH_OP_ATOMIC_ADD_U32
        b.ne .not_atom_add
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        ldr  w15, [x26, shir.ShaderIrOp.imm32]  // buf_id
        ldr w10, [x19, shir.ShaderIr.num_bufs]
        and w10, w10, 0xff
        cmp w15, w10
        b.hs .fail
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        mov x0, x21
        lsl w1, w15, 1                      // base_cslot = buf_id * 2
        add w2, w28, IR3_REG_V0_BASE        // byte_off GPR
        ldr w3, [sp, frame.scr0]
        bl ir3_emit_addr64
        cbz x0, .fail
        add w0, w27, IR3_REG_V0_BASE        // dst GPR (old value)
        ldr w1, [sp, frame.scr0]            // 64-bit IOVA pair
        add w2, w14, IR3_REG_V0_BASE        // val GPR
        bl ir3_enc_atomic_g_add_u32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        mov w0, 0
        mov w1, 1                           // (sy)(ss)nop resolves atomic RAW & WAR hazards
        mov w2, 1
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op
    .not_atom_add:

        // ---- Track 3: SH_OP_SHARED_BYTES (declare workgroup shared memory size 4..32768) ----
        cmp w9, shir.SH_OP_SHARED_BYTES
        b.ne .not_sh_bytes
        ldr w10, [x26, shir.ShaderIrOp.imm32]
        cbz w10, .next_op
        tst w10, 3
        b.ne .fail
        cmp w10, shir.SH_MAX_SHARED_BYTES
        b.hi .fail
        add w10, w10, 1023
        lsr w10, w10, 10                    // shared_kib = ceil(bytes / 1024) (1..32)
        ldr w11, [sp, frame.shared_kib]
        cmp w10, w11
        csel w10, w10, w11, hi
        str w10, [sp, frame.shared_kib]
        b .next_op
    .not_sh_bytes:

        // ---- Track 4: SH_OP_BARY_F (dst = bary.f(vpc_slot=src0, ei=imm32&1)) ----
        cmp w9, shir.SH_OP_BARY_F
        b.ne .not_bary_f
        ldr w10, [sp, frame.saw_bary_ei]
        cbnz w10, .fail                     // reject bary after (ei) VPC release!
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w28, 64
        b.hs .fail
        add w0, w27, IR3_REG_V0_BASE
        mov w1, w28
        ldr w2, [x26, shir.ShaderIrOp.imm32]
        and w2, w2, 1
        cbz w2, .bary_emit
        str w2, [sp, frame.saw_bary_ei]
    .bary_emit:
        bl ir3_enc_bary_f
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .emit_alu_sync
    .not_bary_f:

        // ---- Track 5: SH_OP_SAMPLE_TEX2D ((dst..dst+3) = sample2d(tex=imm32, u=src0, v=src1)) ----
        cmp w9, shir.SH_OP_SAMPLE_TEX2D
        b.ne .not_tex2d
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        ldr  w15, [x26, shir.ShaderIrOp.imm32]
        cmp w27, shir.VREG_MAX - 3
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        cmp w15, shir.TEX_MAX
        b.hs .fail
        // Copy u -> scr0, v -> scr0+1 so Cat5 sam gets guaranteed contiguous (u, v) GPR pair!
        ldr w0, [sp, frame.scr0]
        add w1, w28, IR3_REG_V0_BASE
        bl ir3_enc_mov_gpr
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        ldr w0, [sp, frame.scr0]
        add w0, w0, 1
        add w1, w14, IR3_REG_V0_BASE
        bl ir3_enc_mov_gpr
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // (rpt5)nop: 6-cycle ALU -> Cat5 texture coordinate hazard wait (A6xx/A7xx non_alu delay)
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // Cat5 sam.f32 (xyzw)r{dst+4}, r{scr0}, s#{tex}, t#{tex}
        add w0, w27, IR3_REG_V0_BASE
        ldr w1, [sp, frame.scr0]
        mov w2, w15
        bl ir3_enc_sam_f32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // (sy)nop: wait for TPL1 texture return before any consumer reads dst..dst+3
        mov w0, 0
        mov w1, 1
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .next_op

    .not_tex2d:
        // Delegate extended ops (F16_LO/HI/PACK, DDX/DDY, CMP, F*_IMM, FMAMK/FMAAK) to helper
        mov x0, x21
        mov x1, x26
        ldr w2, [sp, frame.scr0]
        bl ir3_lower_ext_op
        cbz x0, .fail
        b .next_op

    .emit_alu_sync:
        mov w0, 3                           // (rpt3)nop: covers A7xx ALU-to-ALU latency
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail

    .next_op:
        add x24, x24, 1
        b .op_lp

    .finish:
        // Reject unclosed structured control flow at end of IR stream
        ldr w10, [sp, frame.cf_depth]
        cbnz w10, .fail
        // If IR omitted SH_OP_END, append (sy)(ss)nop + end automatically (GENERATED)
        cbnz w25, .pad_shader
        mov w10, shir.SHPROV_NONE
        str w10, [x21, Ir3Out.cur_op]
        mov w10, shir.SHPROV_FLG_GENERATED
        str w10, [x21, Ir3Out.cur_flags]
        mov w0, 0
        mov w1, 1
        mov w2, 1
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        bl ir3_enc_end
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail

    .pad_shader:
        // Pad with at least 4 trailing NOPs and round up to 16-instruction (128B) alignment (GENERATED | PADDING)
        mov w10, shir.SHPROV_NONE
        str w10, [x21, Ir3Out.cur_op]
        mov w10, shir.SHPROV_FLG_GENERATED | shir.SHPROV_FLG_PADDING
        str w10, [x21, Ir3Out.cur_flags]
        ldr x24, [x21, Ir3Out.count]
        add x25, x24, 4
        add x25, x25, IR3_INSTR_ALIGN - 1
        lsr x25, x25, 4
        lsl x25, x25, 4                     // target_insns = align_up(count + 4, 16)
    .pad_lp:
        ldr x24, [x21, Ir3Out.count]
        cmp x24, x25
        b.hs .fill_meta
        mov w0, 0
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        b .pad_lp

    .fill_meta:
        // Populate portable ShaderArtifact
        lsl x1, x25, 3                      // code_bytes = target_insns * 8
        str x1, [x20, shir.ShaderArtifact.code_bytes]
        lsr x2, x25, 4                      // instr_units = target_insns / 16
        str w2, [x20, shir.ShaderArtifact.instr_units]
        ldr w2, [sp, frame.full_regs]
        str w2, [x20, shir.ShaderArtifact.full_regs]
        ldr w3, [sp, frame.max_cslot]
        mov w2, 4                           // 4 vec4s = 16 scalar consts (default)
        cmp w3, 16
        mov w4, 8
        csel w2, w4, w2, hs                 // widen to 8 vec4s if cslot >= 16
        str w2, [x20, shir.ShaderArtifact.const_vec4s]
        str wzr, [x20, shir.ShaderArtifact.buf_cbase]
        ldr w2, [x19, shir.ShaderIr.num_bufs]
        and w2, w2, 0xff
        lsl w2, w2, 1                       // user_cbase = num_bufs * 2
        str w2, [x20, shir.ShaderArtifact.user_cbase]
        ldr w2, [sp, frame.max_cf_depth]
        lsl w2, w2, 1                       // hw branchstack = max_cf_depth * 2 (even-aligned, <= 32)
        cmp w2, 64
        mov w3, 64
        csel w2, w3, w2, hi
        ldr w3, [sp, frame.shared_kib]
        orr w2, w2, w3, lsl 8               // flags[15:8] = shared_kib (0..32)
        str w2, [x20, shir.ShaderArtifact.flags]

        // Emit register allocation records if prov sink is active
        ldr x9, [x21, Ir3Out.prov]
        cbz x9, .ir3_ok
        ldr x10, [x20, shir.ShaderArtifact.code_bytes]
        ldr w11, [sp, frame.max_vreg]
        mov w12, 0
    .ir3_rv_lp:
        cmp w12, w11
        b.hi .ir3_rs
        mov x0, x9
        mov w1, 0
        mov w2, w10
        mov w3, w12
        orr w3, w3, shir.SHREG_CLS_IR3_FULL << 16
        add w4, w12, IR3_REG_V0_BASE
        bl ir3_reg_push
        add w12, w12, 1
        b .ir3_rv_lp
    .ir3_rs:
        ldr w11, [sp, frame.scr0]
        mov w12, 0
    .ir3_rs_lp:
        cmp w12, 4
        b.hs .ir3_ok
        mov x0, x9
        mov w1, 0
        mov w2, w10
        movi w3, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_IR3_FULL << 16) | (shir.SHREG_FLG_SCRATCH << 24)
        add w4, w11, w12
        bl ir3_reg_push
        add w12, w12, 1
        b .ir3_rs_lp

    .ir3_ok:
        mov x0, 1
        b .ret_ok

    .fail:
        mov x0, 0
    .ret_ok:
    end
    ret

// ir3_lower_ext_op(x0=Ir3Out*, x1=ShaderIrOp*, w2=scr0) -> x0=1 ok / 0 fail
// Lowers extended ops: SH_OP_DDX/DDY (56..57), SH_OP_CMP (58), SH_OP_FADD..FRSUB_IMM (59..64), SH_OP_FMAMK/FMAAK (65..66).
ir3_lower_ext_op:
    frame save x30, x19..x24 align 16
        mov x19, x0                         // Ir3Out*
        mov x20, x1                         // ShaderIrOp*
        mov w21, w2                         // scr0
        ldrb w9,  [x20, shir.ShaderIrOp.op]
        ldrb w22, [x20, shir.ShaderIrOp.dst]
        ldrb w23, [x20, shir.ShaderIrOp.src0]
        ldrb w24, [x20, shir.ShaderIrOp.src1]
        ldr  w15, [x20, shir.ShaderIrOp.imm32]
        cmp w22, 32
        b.hs .fail
        cmp w23, 32
        b.hs .fail

        // SH_OP_F16_LO_TO_F32 (53) / F16_HI_TO_F32 (54) / PACK_F16 (55)
        cmp w9, shir.SH_OP_F16_LO_TO_F32
        b.ne .chk_f16hi
        mov w0, w21
        add w1, w23, IR3_REG_V0_BASE
        mov w2, IR3_TYPE_U32
        mov w3, IR3_TYPE_U16
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        add w0, w22, IR3_REG_V0_BASE
        mov w1, w21
        mov w2, IR3_TYPE_F16
        mov w3, IR3_TYPE_F32
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        b .alu_sync
    .chk_f16hi:
        cmp w9, shir.SH_OP_F16_HI_TO_F32
        b.ne .chk_packf16
        mov w0, IR3_OPC_SHR_B
        mov w1, 0
        mov w2, w21
        add w3, w23, IR3_REG_V0_BASE
        mov w4, 0x2010
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, w21
        mov w1, w21
        mov w2, IR3_TYPE_U32
        mov w3, IR3_TYPE_U16
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        add w0, w22, IR3_REG_V0_BASE
        mov w1, w21
        mov w2, IR3_TYPE_F16
        mov w3, IR3_TYPE_F32
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        b .alu_sync
    .chk_packf16:
        cmp w9, shir.SH_OP_PACK_F16
        b.ne .chk_dxy
        cmp w24, 32
        b.hs .fail
        mov w0, w21
        add w1, w23, IR3_REG_V0_BASE
        mov w2, IR3_TYPE_F32
        mov w3, IR3_TYPE_F16
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        add w0, w21, 1
        add w1, w24, IR3_REG_V0_BASE
        mov w2, IR3_TYPE_F32
        mov w3, IR3_TYPE_F16
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, w21
        mov w1, w21
        mov w2, IR3_TYPE_U16
        mov w3, IR3_TYPE_U32
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        add w0, w21, 1
        mov w1, w0
        mov w2, IR3_TYPE_U16
        mov w3, IR3_TYPE_U32
        bl ir3_enc_cov
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, IR3_OPC_SHL_B
        mov w1, 0
        add w2, w21, 1
        mov w3, w2
        mov w4, 0x2010
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, IR3_OPC_OR_B
        mov w1, 0
        add w2, w22, IR3_REG_V0_BASE
        mov w3, w21
        add w4, w21, 1
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        b .alu_sync

    .chk_dxy:
        // SH_OP_DDX (56) / SH_OP_DDY (57) -> Cat5 dsx.f32 / dsy.f32 + (sy)nop
        mov w11, 0x16
        cmp w9, shir.SH_OP_DDX
        b.eq .do_dxy
        mov w11, 0x17
        cmp w9, shir.SH_OP_DDY
        b.ne .chk_cmp
    .do_dxy:
        add w0, w22, IR3_REG_V0_BASE
        add w1, w23, IR3_REG_V0_BASE
        and x0, x0, 0xff
        and x1, x1, 0xff
        and x11, x11, 0x1f
        movi x3, (5 << 61) | (1 << 44) | (1 << 40) | 1
        orr x3, x3, x11, lsl 54
        orr x3, x3, x0, lsl 32
        orr x1, x3, x1, lsl 1
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 0
        mov w1, 1
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        b .done

    .chk_cmp:
        cmp w9, shir.SH_OP_CMP
        b.ne .chk_fimm
        cmp w24, 32
        b.hs .fail
        and w1, w15, 0xff
        lsr w11, w15, 8
        cmp w1, shir.SH_CMP_COUNT
        b.hs .fail
        cmp w11, shir.SH_CMPTYPE_COUNT
        b.hs .fail
        mov w0, IR3_OPC_CMPS_U
        cmp w11, shir.SH_CMPTYPE_F32
        b.ne .cmp_s
        mov w0, IR3_OPC_CMPS_F
        b .cmp_go
    .cmp_s:
        cmp w11, shir.SH_CMPTYPE_S32
        b.ne .cmp_go
        mov w0, IR3_OPC_CMPS_S
    .cmp_go:
        add w2, w22, IR3_REG_V0_BASE
        add w3, w23, IR3_REG_V0_BASE
        add w4, w24, IR3_REG_V0_BASE
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        b .alu_sync

    .chk_fimm:
        cmp w9, shir.SH_OP_FNMA
        b.eq .do_fnma
        cmp w9, shir.SH_OP_FSIN_TURN
        b.eq .do_trig_turn
        cmp w9, shir.SH_OP_FCOS_TURN
        b.eq .do_trig_turn
        cmp w9, shir.SH_OP_FADD_IMM
        b.lo .fail
        cmp w9, shir.SH_OP_FMAAK
        b.hi .fail
        cmp w9, shir.SH_OP_FSUB_IMM
        b.ne .imm_mat
        eor w15, w15, 0x80000000
    .imm_mat:
        mov w0, w21
        mov w1, w15
        bl ir3_enc_mov_imm
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        ldrb w9, [x20, shir.ShaderIrOp.op]
        cmp w9, shir.SH_OP_FMAMK
        b.lo .cat2_fimm
        cmp w24, 32
        b.hs .fail
        add w0, w22, IR3_REG_V0_BASE
        add w1, w23, IR3_REG_V0_BASE
        cmp w9, shir.SH_OP_FMAMK
        b.ne .do_fmaak
        mov w2, w21
        add w3, w24, IR3_REG_V0_BASE
        b .do_mad
    .do_fmaak:
        add w2, w24, IR3_REG_V0_BASE
        mov w3, w21
    .do_mad:
        bl ir3_enc_mad_f32
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        b .alu_sync

    .do_fnma:
        // dst = src2 - src0 * src1 -> scr0 = -src0 (add.f scr0, -src0, 0? use neg via sub 0 - src0 via mov_imm 0 + sub -> or xor 0x80000000!)
        cmp w24, 32
        b.hs .fail
        cmp w15, 32
        b.hs .fail
        mov w0, w21
        movi w1, 0x80000000
        bl ir3_enc_mov_imm
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, IR3_OPC_XOR_B
        mov w1, 0
        mov w2, w21
        add w3, w23, IR3_REG_V0_BASE
        mov w4, w21
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        add w0, w22, IR3_REG_V0_BASE
        mov w1, w21
        add w2, w24, IR3_REG_V0_BASE
        ldr w15, [x20, shir.ShaderIrOp.imm32]
        add w3, w15, IR3_REG_V0_BASE
        b .do_mad

    .do_trig_turn:
        // dst = sin/cos(2*pi * src0): scr0 = src0 * 6.2831853, then cat4 sin/cos
        mov w0, w21
        movi w1, 0x40c90fdb
        bl ir3_enc_mov_imm
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, IR3_OPC_MUL_F
        mov w1, 0
        mov w2, w21
        add w3, w23, IR3_REG_V0_BASE
        mov w4, w21
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        mov w0, 5
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        ldrb w9, [x20, shir.ShaderIrOp.op]
        mov w0, IR3_CAT4_SIN
        mov w1, IR3_CAT4_COS
        cmp w9, shir.SH_OP_FCOS_TURN
        csel w0, w1, w0, eq
        add w1, w22, IR3_REG_V0_BASE
        mov w2, w21
        bl ir3_enc_cat4
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail
        b .alu_sync

    .cat2_fimm:
        mov w0, IR3_OPC_ADD_F
        cmp w9, shir.SH_OP_FRSUB_IMM
        b.ne .c2_mul
        mov w1, 0
        add w2, w22, IR3_REG_V0_BASE
        mov w3, w21
        add w4, w23, IR3_REG_V0_BASE
        orr w4, w4, 0x4000
        b .c2_emit
    .c2_mul:
        cmp w9, shir.SH_OP_FMUL_IMM
        b.ne .c2_min
        mov w0, IR3_OPC_MUL_F
        b .c2_std
    .c2_min:
        cmp w9, shir.SH_OP_FMIN_IMM
        b.ne .c2_max
        mov w0, IR3_OPC_MIN_F
        b .c2_std
    .c2_max:
        cmp w9, shir.SH_OP_FMAX_IMM
        b.ne .c2_std
        mov w0, IR3_OPC_MAX_F
    .c2_std:
        mov w1, 0
        add w2, w22, IR3_REG_V0_BASE
        add w3, w23, IR3_REG_V0_BASE
        mov w4, w21
    .c2_emit:
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x19
        bl ir3_push
        cbz x0, .fail

    .alu_sync:
        mov w0, 3
        mov w1, 0
        mov w2, 0
        bl ir3_enc_nop
        mov x1, x0
        mov x0, x19
        bl ir3_push
        b .done

    .fail:
        mov x0, 0
    .done:
    end
    ret

end
end
