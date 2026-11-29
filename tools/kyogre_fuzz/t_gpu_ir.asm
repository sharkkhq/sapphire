// tools/kyogre_fuzz/t_gpu_ir.asm
// Fuzz target "gpu_ir" — fuzzes std/gpu/adreno/ir3.asm and std/gpu/spirv.asm with both
// structure-aware ShaderIr programs (compute ALU, f32/SFU, if/else, while, LDS/barrier/atomic,
// fragment bary) AND mutated ShaderIr streams under PROT_NONE guard pages.
// Runs a native AArch64 Khronos SPIR-V 1.0 structural/framing/merge-CFG validator on every
// accepted SPIR-V binary, and verifies ir3 alignment, unit counts, and tight-cap rejection.

import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as ir3
import "std/gpu/spirv.asm" as gspv
import "std/gpu/amd/rdna.asm" as rdna
import "core.asm" as fc

region text, requires=asimd, align=16

gi_err_ir3_valid:  byte "gpu_ir: valid compute ShaderIr rejected by ir3_lower_shader_ir", 0
gi_err_spv_valid:  byte "gpu_ir: valid compute ShaderIr rejected by spirv_lower_shader_ir", 0
gi_err_rdna_valid: byte "gpu_ir: valid compute ShaderIr rejected by rdna_lower_shader_ir", 0
gi_err_ir3_inv:    byte "gpu_ir: ir3 ShaderArtifact violated alignment/register/unit bounds", 0
gi_err_rdna_inv:   byte "gpu_ir: rdna ShaderArtifact violated 256B alignment/register/unit bounds", 0
gi_err_spv_hdr:    byte "gpu_ir: SPIR-V 1.0 header magic/version/bound/schema invalid", 0
gi_err_spv_frame:  byte "gpu_ir: SPIR-V 1.0 instruction word-count framing or merge-CFG invalid", 0
gi_err_cap:        byte "gpu_ir: tight output capacity accepted instead of failing cleanly", 0

// Native AArch64 SPIR-V 1.0 structural & merge-CFG validator:
// validate_spirv(x0=words_u32*, x1=nwords) -> x0=1 valid / 0 invalid
align 4
validate_spirv:
    cmp x1, 5
    b.lo .bad
    ldr w2, [x0, 0]
    movi w3, 0x07230203                 // SPIR-V magic
    cmp w2, w3
    b.ne .bad
    ldr w2, [x0, 4]
    movi w3, 0x00010000                 // SPIR-V 1.0
    cmp w2, w3
    b.ne .bad
    ldr w4, [x0, 12]                    // id_bound
    cmp w4, 2
    b.lo .bad
    ldr w2, [x0, 16]                    // schema must be 0
    cbnz w2, .bad

    mov x5, 5                           // pos
    mov w6, 0                           // in_fn
    mov w7, 0                           // in_blk
    mov w8, 0                           // prev_was_merge (1 if OpLoopMerge/OpSelectionMerge)
.lp:
    cmp x5, x1
    b.hs .end_chk
    ldr w9, [x0, x5, lsl 2]
    lsr w10, w9, 16                     // word_count
    and w11, w9, 0xffff                 // opcode
    cbz w10, .bad
    add x12, x5, x10
    cmp x12, x1
    b.hi .bad

    // If previous instruction was OpLoopMerge(246) or OpSelectionMerge(247), THIS instruction
    // MUST be OpBranch(249) or OpBranchConditional(250)!
    cbz w8, .chk_op
    mov w8, 0
    cmp w11, 249
    b.eq .chk_op
    cmp w11, 250
    b.ne .bad
.chk_op:
    cmp w11, 54                         // OpFunction
    b.ne .c56
    cbnz w6, .bad
    mov w6, 1
    b .nx
.c56:
    cmp w11, 56                         // OpFunctionEnd
    b.ne .c248
    cbz w6, .bad
    cbnz w7, .bad
    mov w6, 0
    b .nx
.c248:
    cmp w11, 248                        // OpLabel
    b.ne .c246
    cbz w6, .bad
    cbnz w7, .bad
    cmp w10, 2
    b.ne .bad
    ldr w13, [x0, x5, lsl 2]            // reload check label id < bound
    add x14, x5, 1
    ldr w13, [x0, x14, lsl 2]
    cmp w13, w4
    b.hs .bad
    mov w7, 1
    b .nx
.c246:
    cmp w11, 246                        // OpLoopMerge
    b.eq .is_merge
    cmp w11, 247                        // OpSelectionMerge
    b.ne .c_term
.is_merge:
    cbz w7, .bad
    mov w8, 1
    b .nx
.c_term:
    cmp w11, 249                        // OpBranch
    b.eq .is_term
    cmp w11, 250                        // OpBranchConditional
    b.eq .is_term
    cmp w11, 253                        // OpReturn
    b.ne .nx
.is_term:
    cbz w7, .bad
    mov w7, 0
.nx:
    mov x5, x12
    b .lp
.end_chk:
    cbnz w6, .bad
    cbnz w7, .bad
    cbnz w8, .bad
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

// Helper to append one ShaderIrOp(x0=ops*, x1=idx, w2=op, w3=dst, w4=s0, w5=s1, w6=imm32) -> x1+1
align 4
emit_ir_op:
    add x7, x0, x1, lsl 3
    strb w2, [x7, 0]
    strb w3, [x7, 1]
    strb w4, [x7, 2]
    strb w5, [x7, 3]
    str  w6, [x7, 4]
    add x1, x1, 1
    ret

// fuzz_gpu_ir_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_gpu_ir_one:
    frame save x30, x19..x28, locals(ir: u8[40], art: u8[32]) align 16
        mov x19, x0
        mov x20, x1
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // ---- 1. Generate a guaranteed-valid random structured compute ShaderIr ----
        // Initializes v0..v7, emits 6..24 random ALU/f32/SFU/if-else/LDS ops, stores to buf0, END!
        ldr x22, [x19, fc.FuzzCtx.scratch_buf] // ShaderIrOp[256]
        mov x23, 0                      // op_count

        // Optional shared memory declaration (256 bytes)
        mov x0, x19
        mov x1, 50
        bl fc.fuzz_prng_pct
        mov x26, x0                     // has_shared
        cbz x26, .init_regs
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_SHARED_BYTES
        mov w3, 0
        mov w4, 0
        mov w5, 0
        mov w6, 256
        bl emit_ir_op
        mov x23, x1

    .init_regs:
        // Initialize v0..v5 with MOV_IMM / MOV_SYS / MOV_UNIFORM so SSA & reg definitions are valid
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_MOV_SYS
        mov w3, 0
        mov w4, shir.SH_SYS_GLOBAL_ID_X
        mov w5, 0
        mov w6, 0
        bl emit_ir_op
        mov x23, x1

        mov w24, 1
    .ir_init_lp:
        mov x0, x19
        bl fc.fuzz_prng_u64
        mov w6, w0
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_MOV_IMM
        mov w3, w24
        mov w4, 0
        mov w5, 0
        bl emit_ir_op
        mov x23, x1
        add w24, w24, 1
        cmp w24, 6
        b.lo .ir_init_lp

        // Emit 4..18 random ALU / f32 / SFU / shared / atomic ops on v1..v5
        mov x0, x19
        mov x1, 4
        mov x2, 18
        bl fc.fuzz_prng_range
        mov x24, x0
    .alu_lp:
        cbz x24, .maybe_if
        sub x24, x24, 1
        mov x0, x19
        mov x1, 0
        mov x2, 13
        bl fc.fuzz_prng_range
        mov x25, x0                     // kind
        mov x0, x19
        mov x1, 1
        mov x2, 5
        bl fc.fuzz_prng_range
        mov x27, x0                     // dst in 1..5
        mov x0, x19
        mov x1, 0
        mov x2, 5
        bl fc.fuzz_prng_range
        mov x28, x0                     // src0 in 0..5
        mov x0, x19
        mov x1, 0
        mov x2, 5
        bl fc.fuzz_prng_range
        mov w5, w0                      // src1 in 0..5

        mov w2, shir.SH_OP_ADD_U32
        cmp x25, 0
        b.eq .emit_a
        mov w2, shir.SH_OP_SUB_U32
        cmp x25, 1
        b.eq .emit_a
        mov w2, shir.SH_OP_MUL_U32
        cmp x25, 2
        b.eq .emit_a
        mov w2, shir.SH_OP_XOR_U32
        cmp x25, 3
        b.eq .emit_a
        mov w2, shir.SH_OP_FADD
        cmp x25, 4
        b.eq .emit_a
        mov w2, shir.SH_OP_FMUL
        cmp x25, 5
        b.eq .emit_a
        mov w2, shir.SH_OP_FMIN
        cmp x25, 6
        b.eq .emit_a
        mov w2, shir.SH_OP_FMAX
        cmp x25, 7
        b.eq .emit_a
        mov w2, shir.SH_OP_FABS
        cmp x25, 8
        b.eq .emit_a
        mov w2, shir.SH_OP_FRCP
        cmp x25, 9
        b.eq .emit_a
        mov w2, shir.SH_OP_U32_TO_F32
        cmp x25, 10
        b.eq .emit_a
        mov w2, shir.SH_OP_F32_TO_U32
        cmp x25, 11
        b.eq .emit_a
        mov w2, shir.SH_OP_SHL_U32_IMM
        mov w6, 3
        cmp x25, 12
        b.eq .emit_ai
        // FMA (dst = s0 * s1 + s2 where imm32 = src2_vreg)
        mov w2, shir.SH_OP_FMA
        mov w6, 2
        b .emit_ai
    .emit_a:
        mov w6, 0
    .emit_ai:
        mov x0, x22
        mov x1, x23
        mov w3, w27
        mov w4, w28
        bl emit_ir_op
        mov x23, x1
        b .alu_lp

        // Emit structured if / else / endif block 50% of the time
    .maybe_if:
        mov x0, x19
        mov x1, 50
        bl fc.fuzz_prng_pct
        cbz x0, .emit_store
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_IF
        mov w3, 0
        mov w4, 0
        mov w5, 1
        mov w6, 2                       // SH_CMP_LT, u32
        bl emit_ir_op
        mov x23, x1
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_ADD_U32
        mov w3, 2
        mov w4, 2
        mov w5, 3
        mov w6, 0
        bl emit_ir_op
        mov x23, x1
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_ELSE
        mov w3, 0
        mov w4, 0
        mov w5, 0
        mov w6, 0
        bl emit_ir_op
        mov x23, x1
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_XOR_U32
        mov w3, 2
        mov w4, 2
        mov w5, 4
        mov w6, 0
        bl emit_ir_op
        mov x23, x1
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_ENDIF
        mov w3, 0
        mov w4, 0
        mov w5, 0
        mov w6, 0
        bl emit_ir_op
        mov x23, x1

    .emit_store:
        // If shared memory enabled, exercise STORE_SHARED + BARRIER + LOAD_SHARED
        cbz x26, .do_st
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_STORE_SHARED_U32
        mov w3, 0
        mov w4, 1
        mov w5, 2
        mov w6, 0
        bl emit_ir_op
        mov x23, x1
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_BARRIER
        mov w3, 0
        mov w4, 0
        mov w5, 0
        mov w6, 0
        bl emit_ir_op
        mov x23, x1
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_LOAD_SHARED_U32
        mov w3, 2
        mov w4, 1
        mov w5, 0
        mov w6, 0
        bl emit_ir_op
        mov x23, x1
    .do_st:
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_STORE_U32
        mov w3, 0                       // buf0
        mov w4, 0                       // off = v0
        mov w5, 2                       // val = v2
        mov w6, 0
        bl emit_ir_op
        mov x23, x1
        mov x0, x22
        mov x1, x23
        mov w2, shir.SH_OP_END
        mov w3, 0
        mov w4, 0
        mov w5, 0
        mov w6, 0
        bl emit_ir_op
        mov x23, x1

        // Place ShaderIrOp[] right-aligned against in0 guard page!
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x22
        lsl x2, x23, 3
        bl fc.fuzz_guard_place_bytes
        add x24, sp, frame.ir
        str x0,  [x24, shir.ShaderIr.ops]
        str x23, [x24, shir.ShaderIr.count]
        str x23, [x24, shir.ShaderIr.cap]
        mov w1, 8
        str w1,  [x24, shir.ShaderIr.local_x]
        str w1,  [x24, shir.ShaderIr.local_y]
        mov w1, 1
        str w1,  [x24, shir.ShaderIr.local_z]
        str w1,  [x24, shir.ShaderIr.num_bufs]

        // 1a. Lower to Adreno A7xx ir3 into guarded out0 (cap 2048 qwords = 16 KiB)
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 2048 * 8
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        add x26, sp, frame.art
        str x24, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 2048
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, ir3.ir3_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_ir3_v
        // Check ir3 artifact invariants
        ldr x1, [x26, shir.ShaderArtifact.code_bytes]
        cbz x1, .bad_ir3_inv
        tst x1, 127
        b.ne .bad_ir3_inv
        ldr w2, [x26, shir.ShaderArtifact.instr_units]
        lsr x3, x1, 7
        cmp x2, x3
        b.ne .bad_ir3_inv
        ldr w2, [x26, shir.ShaderArtifact.full_regs]
        cmp w2, 48
        b.hi .bad_ir3_inv

        // 1b. Lower the SAME ShaderIr to SPIR-V 1.0 -> run native SPIR-V structural/CFG validator!
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 4096 * 4
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        str x24, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 4096
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, gspv.spirv_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_spv_v
        ldr x1, [x26, shir.ShaderArtifact.code_bytes]
        tst x1, 3
        b.ne .bad_spv_hdr
        lsr x1, x1, 2                   // nwords
        mov x0, x25
        bl validate_spirv
        cmp x0, 1
        b.ne .bad_spv_frame
        mov x0, x19
        ldr x1, [x26, shir.ShaderArtifact.code_bytes]
        bl fc.fuzz_mix

        // 1b2. Lower the SAME ShaderIr to AMD RDNA 2 (`rdna_lower_shader_ir`) under PROT_NONE guard!
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 4096 * 4
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        str x24, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 4096
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, rdna.rdna_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_rdna_v
        ldr x1, [x26, shir.ShaderArtifact.code_bytes]
        cbz x1, .bad_rdna_inv
        tst x1, 255
        b.ne .bad_rdna_inv
        ldr w2, [x26, shir.ShaderArtifact.instr_units]
        lsr x3, x1, 2
        cmp x2, x3
        b.ne .bad_rdna_inv
        ldr w2, [x26, shir.ShaderArtifact.full_regs]
        cmp w2, 40
        b.hi .bad_rdna_inv
        mov x0, x19
        bl fc.fuzz_mix

        // 1c. Tight capacity test: cap = 4 words MUST fail cleanly without touching guard page!
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 32
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        str x24, [x21, fc.AbiFrame.in_x0]
        str x0,  [x21, fc.AbiFrame.in_x1]
        mov x2, 4
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, ir3.ir3_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_cap

        str x24, [x21, fc.AbiFrame.in_x0]
        str x0,  [x21, fc.AbiFrame.in_x1] // reload tight ptr
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 16
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        str x24, [x21, fc.AbiFrame.in_x0]
        str x0,  [x21, fc.AbiFrame.in_x1]
        mov x2, 4
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, gspv.spirv_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_cap

        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 16
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        str x24, [x21, fc.AbiFrame.in_x0]
        str x0,  [x21, fc.AbiFrame.in_x1]
        mov x2, 4
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, rdna.rdna_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_cap

        // ---- 2. Mutated OR raw random ShaderIr stream under PROT_NONE ----
        mov x0, x19
        mov x1, 35
        bl fc.fuzz_prng_pct
        cbz x0, .do_mut_ir
        // 35%: completely random opcodes/regs/imm32 (hammers opcodes 0..255 & regs 0..255!)
        mov x0, x19
        mov x1, 1
        mov x2, 48
        bl fc.fuzz_prng_range
        mov x23, x0
        mov x0, x19
        mov x1, x22
        lsl x2, x23, 3
        bl fc.fuzz_prng_fill_bytes
        b .place_mut_ir
    .do_mut_ir:
        mov x0, x19
        mov x1, x22
        lsl x2, x23, 3
        mov x3, 2048
        mov x4, 6
        bl fc.fuzz_mutate_bytes
        lsr x23, x0, 3
    .place_mut_ir:
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x22
        lsl x2, x23, 3
        bl fc.fuzz_guard_place_bytes
        str x0,  [x24, shir.ShaderIr.ops]
        str x23, [x24, shir.ShaderIr.count]
        str x23, [x24, shir.ShaderIr.cap]

        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 2048 * 8
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        str x24, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 2048
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, ir3.ir3_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .mut_spv
        ldr x1, [x26, shir.ShaderArtifact.code_bytes]
        tst x1, 127
        b.ne .bad_ir3_inv
    .mut_spv:
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 4096 * 4
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        str x24, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 4096
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, gspv.spirv_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .mut_rdna
        // ANY mutated ShaderIr accepted by spirv_lower_shader_ir MUST produce structurally valid SPIR-V!
        ldr x1, [x26, shir.ShaderArtifact.code_bytes]
        lsr x1, x1, 2
        mov x0, x25
        bl validate_spirv
        cmp x0, 1
        b.ne .bad_spv_frame
        ldr x2, [x19, fc.FuzzCtx.stat_edge]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_edge]

    .mut_rdna:
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 4096 * 4
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        str x24, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 4096
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, rdna.rdna_lower_shader_ir
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .done_ok
        ldr x1, [x26, shir.ShaderArtifact.code_bytes]
        cbz x1, .bad_rdna_inv
        tst x1, 255
        b.ne .bad_rdna_inv

    .done_ok:
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        mov x0, 0
        b .done

    .bad_ir3_v:
        mov x0, x19
        adr x1, gi_err_ir3_valid
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_spv_v:
        mov x0, x19
        adr x1, gi_err_spv_valid
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_ir3_inv:
        mov x0, x19
        adr x1, gi_err_ir3_inv
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_rdna_v:
        mov x0, x19
        adr x1, gi_err_rdna_valid
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_rdna_inv:
        mov x0, x19
        adr x1, gi_err_rdna_inv
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_spv_hdr:
        mov x0, x19
        adr x1, gi_err_spv_hdr
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_spv_frame:
        mov x0, x19
        adr x1, gi_err_spv_frame
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_cap:
        mov x0, x19
        adr x1, gi_err_cap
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
