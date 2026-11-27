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
IR3_REG_V0_BASE  = 4          // r1.x (v0..v15 -> regid 4..19)
IR3_REG_SCR0     = 20         // r5.x (64-bit addr lo / scratch 0)
IR3_REG_SCR1     = 21         // r5.y (64-bit addr hi / scratch 1)
IR3_REG_SCR2     = 22         // r5.z (scratch 2)
IR3_REG_SCR3     = 23         // r5.w (scratch 3)
IR3_REG_WGID_X   = 192        // r48.x (0xc0 shared high GPR)
IR3_FULL_REGS    = 6          // per-fiber r0..r5 (excludes r48 shared GPRs)
IR3_INSTR_ALIGN  = 16         // A7xx SP_CS_INSTR_SIZE unit = 16 insns (128 bytes)

// ---- ir3 Cat2 Opcodes (src/freedreno/isa/ir3-cat2.xml) ----
IR3_OPC_ADD_U    = 16
IR3_OPC_SUB_U    = 18
IR3_OPC_CMPS_U   = 20
IR3_OPC_AND_B    = 28
IR3_OPC_OR_B     = 29
IR3_OPC_XOR_B    = 31
IR3_OPC_MUL_U24  = 48
IR3_OPC_MULL_U   = 50
IR3_OPC_SHL_B    = 54
IR3_OPC_SHR_B    = 55

IR3_COND_LT      = 0

// ---- Internal Encoder Stream State (24 bytes) ----
struct Ir3Out
    base:  u64
    count: u64
    cap:   u64
end
assert Ir3Out.SIZE == 24

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract ir3_push
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, x4, flags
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

contract ir3_emit_addr64
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 48
    stack_net 0
end

contract ir3_lower_shader_ir
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 160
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
    add x2, x2, 1
    str x2, [x0, Ir3Out.count]
    mov x0, 1
    ret
.full:
    mov x0, 0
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

// ir3_emit_addr64(x0=Ir3Out*, w1=base_cslot, w2=off_gpr) -> x0=1 ok / 0 overflow
// Computes exact 64-bit GPU VA with unsigned 32-bit carry into r5.x:r5.y (SCR0:SCR1):
//   add.u      r5.x, off_gpr, c[base_cslot]
//   (rpt3)nop
//   cmps.u.lt  r5.y, r5.x, off_gpr           (1 on 32-bit wraparound carry, else 0)
//   (rpt3)nop
//   add.u      r5.y, r5.y, c[base_cslot+1]
//   (rpt5)nop                                (ALU -> cat6 hazard spacing)
ir3_emit_addr64:
    frame save x30, x19..x21 align 16
        mov x19, x0                 // Ir3Out*
        mov w20, w1                 // base_cslot
        mov w21, w2                 // off_gpr

        // 1. add.u r5.x, off_gpr, c[base_cslot]
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        mov w2, IR3_REG_SCR0
        mov w3, w21
        mov w4, w20
        orr w4, w4, 0x1000          // multisrc-const: bits 13:11 = 010 (2 << 11 = 0x1000)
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

        // 3. cmps.u.lt r5.y, r5.x, off_gpr
        mov w0, IR3_OPC_CMPS_U
        mov w1, IR3_COND_LT
        mov w2, IR3_REG_SCR1
        mov w3, IR3_REG_SCR0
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

        // 5. add.u r5.y, r5.y, c[base_cslot + 1]
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        mov w2, IR3_REG_SCR1
        mov w3, IR3_REG_SCR1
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
    frame save x30, x19..x28, locals(out: Ir3Out) align 16
        mov x19, x0                 // x19 = ShaderIr*
        mov x20, x3                 // x20 = ShaderArtifact*
        str x1,  [sp, frame.out + Ir3Out.base]
        str xzr, [sp, frame.out + Ir3Out.count]
        str x2,  [sp, frame.out + Ir3Out.cap]
        add x21, sp, frame.out      // x21 = &out

        ldr w9, [x19, shir.ShaderIr.num_bufs]
        cmp w9, shir.BUF_MAX
        b.hi .fail

        ldr x22, [x19, shir.ShaderIr.ops]
        ldr x23, [x19, shir.ShaderIr.count]
        mov x24, 0                  // i = 0
        mov w25, 0                  // saw_end = 0

    .op_lp:
        cmp x24, x23
        b.hs .finish
        add x26, x22, x24, lsl 3    // x26 = &ops[i]
        ldrb w9,  [x26, shir.ShaderIrOp.op]
        ldrb w27, [x26, shir.ShaderIrOp.dst]
        ldrb w28, [x26, shir.ShaderIrOp.src0]

        // ---- SH_OP_END ----
        cmp w9, shir.SH_OP_END
        b.ne .not_end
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
        add w1, w28, w1, lsl 1      // cslot = num_bufs * 2 + uniform_slot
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
        mov w15, w14                // save axis (0..2) in w15 (caller-saved; check clobbers below!)
        mov w0, IR3_REG_SCR0
        bl ir3_enc_mov_imm          // r5.x = local_dim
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
        // mul.u24 r5.y, r48.{axis}, r5.x
        mov w0, IR3_OPC_MUL_U24
        mov w1, 0
        mov w2, IR3_REG_SCR1
        add w3, w15, IR3_REG_WGID_X
        mov w4, IR3_REG_SCR0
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
        // add.u dst, r5.y, r0.{axis}
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        mov w3, IR3_REG_SCR1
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
        // r5.x = mull.u(a, b) = a_lo * b_lo
        mov w0, IR3_OPC_MULL_U
        mov w1, 0
        mov w2, IR3_REG_SCR0
        mov w3, w15
        mov w4, w14
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // r5.y = shr.b(a, 16) = a_hi
        mov w0, IR3_OPC_SHR_B
        mov w1, 0
        mov w2, IR3_REG_SCR1
        mov w3, w15
        mov w4, 0x2000 | 16
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // r5.w = shr.b(b, 16) = b_hi
        mov w0, IR3_OPC_SHR_B
        mov w1, 0
        mov w2, IR3_REG_SCR3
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
        // r5.y = mull.u(r5.y, b) = a_hi * b_lo
        mov w0, IR3_OPC_MULL_U
        mov w1, 0
        mov w2, IR3_REG_SCR1
        mov w3, IR3_REG_SCR1
        mov w4, w14
        bl ir3_enc_cat2
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // r5.z = mull.u(a, r5.w) = a_lo * b_hi
        mov w0, IR3_OPC_MULL_U
        mov w1, 0
        mov w2, IR3_REG_SCR2
        mov w3, w15
        mov w4, IR3_REG_SCR3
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
        // r5.z = add.u(r5.y, r5.z) = a_hi*b_lo + a_lo*b_hi
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        mov w2, IR3_REG_SCR2
        mov w3, IR3_REG_SCR1
        mov w4, IR3_REG_SCR2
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
        // r5.z = shl.b(r5.z, 16)
        mov w0, IR3_OPC_SHL_B
        mov w1, 0
        mov w2, IR3_REG_SCR2
        mov w3, IR3_REG_SCR2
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
        // dst = add.u(r5.x, r5.z)
        mov w0, IR3_OPC_ADD_U
        mov w1, 0
        add w2, w27, IR3_REG_V0_BASE
        mov w3, IR3_REG_SCR0
        mov w4, IR3_REG_SCR2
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
        mov w0, IR3_REG_SCR0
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
        mov w4, IR3_REG_SCR0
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
        cmp w27, w10
        b.hs .fail
        cmp w28, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        mov x0, x21
        lsl w1, w27, 1                      // base_cslot = buf_id * 2
        add w2, w28, IR3_REG_V0_BASE        // byte_off GPR
        bl ir3_emit_addr64
        cbz x0, .fail
        mov w0, IR3_REG_SCR0
        add w1, w14, IR3_REG_V0_BASE
        bl ir3_enc_stg_u32
        mov x1, x0
        mov x0, x21
        bl ir3_push
        cbz x0, .fail
        // (ss)nop resolves cat6 WAR hazard on r5.x:r5.y and val_gpr (Mesa ir3_legalize.c)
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
        b.ne .fail                          // unknown opcode
        ldrb w14, [x26, shir.ShaderIrOp.src1]
        ldr w10, [x19, shir.ShaderIr.num_bufs]
        cmp w28, w10
        b.hs .fail
        cmp w27, shir.VREG_MAX
        b.hs .fail
        cmp w14, shir.VREG_MAX
        b.hs .fail
        mov x0, x21
        lsl w1, w28, 1                      // base_cslot = buf_id * 2
        add w2, w14, IR3_REG_V0_BASE        // byte_off GPR
        bl ir3_emit_addr64
        cbz x0, .fail
        add w0, w27, IR3_REG_V0_BASE
        mov w1, IR3_REG_SCR0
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
        // If IR omitted SH_OP_END, append (sy)(ss)nop + end automatically
        cbnz w25, .pad_shader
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
        // Pad with at least 4 trailing NOPs and round up to 16-instruction (128B) alignment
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
        mov w2, IR3_FULL_REGS
        str w2, [x20, shir.ShaderArtifact.full_regs]
        mov w2, 4                           // 4 vec4s = 16 scalar consts (aligned to 4 vec4s)
        str w2, [x20, shir.ShaderArtifact.const_vec4s]
        str wzr, [x20, shir.ShaderArtifact.buf_cbase]
        ldr w2, [x19, shir.ShaderIr.num_bufs]
        lsl w2, w2, 1                       // user_cbase = num_bufs * 2
        str w2, [x20, shir.ShaderArtifact.user_cbase]
        str wzr, [x20, shir.ShaderArtifact.flags]
        mov x0, 1
        b .ret_ok

    .fail:
        mov x0, 0
    .ret_ok:
    end
    ret

end
end
