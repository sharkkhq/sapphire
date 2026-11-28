// std/gpu/spirv.asm — Layer 1: Freestanding Portable ShaderIr -> SPIR-V 1.0 Compute Lowerer (AArch64)
// Dependencies: Layer 0 (std/gfx/spirv.asm), Layer 1 (std/gpu/shader_ir.asm).
// Zero OS/Vulkan/vendor dependencies; 0 bytes emitted on import; preserves x18.
// Lowers ALL Phase 2 & Phase 3 ShaderIr ops (0..39) to Khronos SPIR-V 1.0 + Vulkan 1.0 binary modules:
//   - Storage buffers buf0..buf3: StorageClass Uniform + Decoration BufferBlock (Set 0, Binding 0..3)
//   - Scalar uniforms u0..u7:     StorageClass PushConstant + Decoration Block (32-byte u32[8], omitted if unused)
//   - System IDs:                 LocalInvocationId (27), WorkgroupId (26), GlobalInvocationId (28)
//   - Virtual registers v0..v31:  Function-scope u32 variables (bitcast to f32/s32 per op)
//   - Structured CF:              OpSelectionMerge (if/else/endif) & OpLoopMerge (while)
// All routines are contract-verified by kyogre advise --contracts.

if_arch aarch64

import "../gfx/spirv.asm" as spv
import "shader_ir.asm" as shir

// Additional SPIR-V 1.0 constants (complementing std/gfx/spirv.asm)
SPV_MODE_LOCAL_SIZE      = 17
SPV_DEC_BUFFER_BLOCK     = 3
SPV_DEC_ARRAY_STRIDE     = 6
SPV_DEC_BINDING          = 33
SPV_DEC_DESC_SET         = 34
SPV_BUILTIN_WG_ID        = 26
SPV_BUILTIN_LOCAL_ID     = 27
SPV_BUILTIN_GLOBAL_ID    = 28

OP_TYPE_BOOL             = 20
OP_TYPE_ARRAY            = 28
OP_TYPE_RUNTIME_ARRAY    = 29
OP_CONVERT_F_TO_U        = 109
OP_CONVERT_F_TO_S        = 110
OP_CONVERT_S_TO_F        = 111
OP_CONVERT_U_TO_F        = 112
OP_BITCAST               = 124
OP_FNEGATE               = 127
OP_IADD                  = 128
OP_ISUB                  = 130
OP_IMUL                  = 132
OP_FDIV                  = 136
OP_IEQUAL                = 170
OP_INOT_EQUAL            = 171
OP_UGREATER_THAN         = 172
OP_SGREATER_THAN         = 173
OP_UGREATER_THAN_EQUAL   = 174
OP_SGREATER_THAN_EQUAL   = 175
OP_ULESS_THAN            = 176
OP_SLESS_THAN            = 177
OP_ULESS_THAN_EQUAL      = 178
OP_SLESS_THAN_EQUAL      = 179
OP_FORD_EQUAL            = 180
OP_FUNORD_NOT_EQUAL      = 183
OP_FORD_LESS_THAN        = 184
OP_FORD_GREATER_THAN     = 186
OP_FORD_LESS_THAN_EQ     = 188
OP_FORD_GREATER_THAN_EQ  = 190
OP_SHIFT_RIGHT_LOGICAL   = 194
OP_SHIFT_LEFT_LOGICAL    = 196
OP_BITWISE_OR            = 197
OP_BITWISE_XOR           = 198
OP_BITWISE_AND           = 199
OP_CONTROL_BARRIER       = 224
OP_ATOMIC_IADD           = 234
OP_LOOP_MERGE            = 246
OP_SELECTION_MERGE       = 247
OP_BRANCH                = 249
OP_BRANCH_CONDITIONAL    = 250

SPV_SC_WORKGROUP         = 4
SPV_SEM_ACQREL_WG        = 0x108    // AcquireRelease(8) | WorkgroupMemory(0x100)

GLSL_FABS                = 4
GLSL_FLOOR               = 8
GLSL_SQRT                = 31
GLSL_INV_SQRT            = 32
GLSL_FMIN                = 37
GLSL_FMA                 = 50

// Fixed SSA IDs (1..32) — Pass-0 deduplicated u32 constants start at 33
ID_EXT_GLSL    = 1
ID_T_VOID      = 2
ID_T_FN        = 3
ID_T_BOOL      = 4
ID_T_U32       = 5
ID_T_S32       = 6
ID_T_F32       = 7
ID_T_UVEC3     = 8
ID_PTR_IN_UV3  = 9
ID_PTR_FN_U32  = 10
ID_T_RTARR     = 11
ID_T_SSBO_BLK  = 12
ID_PTR_UNI_BLK = 13
ID_PTR_UNI_U32 = 14
ID_T_U32_8     = 15
ID_T_PC_BLK    = 16
ID_PTR_PC_BLK  = 17
ID_PTR_PC_U32  = 18
ID_C_8         = 20
ID_C_0         = 21
ID_C_2         = 22
ID_C_31        = 23
ID_C_F1        = 24
ID_V_LOCAL_ID  = 25
ID_V_WG_ID     = 26
ID_V_GLOBAL_ID = 27
ID_V_PC        = 28
ID_V_BUF0      = 29                 // buf0..buf3 = 29..32
ID_T_SH_ARR    = 33                 // OpTypeArray %u32 %c_sh_words (when shared_bytes > 0)
ID_PTR_WG_ARR  = 34                 // OpTypePointer Workgroup %ID_T_SH_ARR
ID_PTR_WG_U32  = 35                 // OpTypePointer Workgroup %u32
ID_V_SHARED    = 36                 // OpVariable %ID_PTR_WG_ARR Workgroup
ID_CONST_BASE  = 37

SPV_MAX_CONSTS = 256

// Internal CF stack entry (32 bytes): kind(0=if,1=while), has_else, L0..L4
struct SpvCfEntry
    kind:     u32
    has_else: u32
    l_a:      u32                   // IF: l_then;  WHILE: l_hdr
    l_b:      u32                   // IF: l_else;  WHILE: l_cond
    l_c:      u32                   // IF: l_merge; WHILE: l_body
    l_d:      u32                   // WHILE: l_cont
    l_e:      u32                   // WHILE: l_exit
    _pad0:    u32
end
assert SpvCfEntry.SIZE == 32

// Internal lowering state on stack (128 bytes)
struct SpvCtx
    out_buf:    u64                 // u32* output buffer
    out_words:  u64                 // emitted u32 count
    out_cap:    u64                 // max u32 count
    const_vals: u64                 // u32* deduplicated immediate table
    num_consts: u32
    max_vreg:   u32
    uses_unif:  u32
    main_id:    u32
    entry_lbl:  u32
    vreg_base:  u32
    next_id:    u32
    cf_depth:   u32
    max_cf:     u32
    saw_end:    u32
    err:        u32                 // nonzero on overflow/invalid
    shared_w:   u32                 // workgroup shared memory size in u32 words (0..8192)
    cf_stack:   u64                 // SpvCfEntry[SH_CF_MAX_DEPTH]
end
assert SpvCtx.SIZE == 88

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract spv_w
    inputs    x0, x1
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract spv_hdr
    inputs    x0, x1, x2
    clobbers  x1..x5, flags
    stack_max 0
    stack_net 0
end

contract spv_new_id
    inputs    x0
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract spv_intern_const
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract spv_load_vreg
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x5, flags
    stack_max 32
    stack_net 0
end

contract spv_store_vreg
    inputs    x0, x1, x2
    clobbers  x0..x5, flags
    stack_max 32
    stack_net 0
end

contract spv_bitcast
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, flags
    stack_max 48
    stack_net 0
end

contract spv_emit_binop
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x5, x10, flags
    stack_max 64
    stack_net 0
end

contract spv_emit_glsl1
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, flags
    stack_max 48
    stack_net 0
end

contract spv_emit_glsl2
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, flags
    stack_max 48
    stack_net 0
end

contract spv_emit_cmp
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x9, x10, flags
    stack_max 128
    stack_net 0
end

contract spirv_lower_shader_ir
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 2048
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// Internal helper: spv_push(x0=SpvCtx*, w1=word)
spv_w:
    ldr w2, [x0, SpvCtx.err]
    cbnz w2, .r
    ldr x3, [x0, SpvCtx.out_words]
    ldr x4, [x0, SpvCtx.out_cap]
    cmp x3, x4
    b.hs .ovf
    ldr x5, [x0, SpvCtx.out_buf]
    str w1, [x5, x3, lsl 2]
    add x3, x3, 1
    str x3, [x0, SpvCtx.out_words]
    ret
.ovf:
    mov w2, 1
    str w2, [x0, SpvCtx.err]
.r:
    ret

// Internal helper: spv_hdr(x0=SpvCtx*, w1=opcode, w2=word_count)
spv_hdr:
    orr w1, w1, w2, lsl 16
    b spv_w

// Internal helper: spv_new_id(x0=SpvCtx*) -> w0=id
spv_new_id:
    ldr w1, [x0, SpvCtx.next_id]
    add w2, w1, 1
    str w2, [x0, SpvCtx.next_id]
    mov w0, w1
    ret

// Internal helper: spv_intern_const(x0=SpvCtx*, w1=val) -> w0=ssa_id (or 0 on overflow)
spv_intern_const:
    cmp w1, 0
    b.ne .c2
    mov w0, ID_C_0
    ret
.c2:
    cmp w1, 2
    b.ne .c8
    mov w0, ID_C_2
    ret
.c8:
    cmp w1, 8
    b.ne .c31
    mov w0, ID_C_8
    ret
.c31:
    cmp w1, 31
    b.ne .scan
    mov w0, ID_C_31
    ret
.scan:
    ldr x2, [x0, SpvCtx.const_vals]
    ldr w3, [x0, SpvCtx.num_consts]
    mov w4, 0
.lp:
    cmp w4, w3
    b.hs .add
    ldr w5, [x2, x4, lsl 2]
    cmp w5, w1
    b.eq .hit
    add w4, w4, 1
    b .lp
.hit:
    add w0, w4, ID_CONST_BASE
    ret
.add:
    cmp w3, SPV_MAX_CONSTS
    b.hs .full
    str w1, [x2, x3, lsl 2]
    add w5, w3, 1
    str w5, [x0, SpvCtx.num_consts]
    add w0, w3, ID_CONST_BASE
    ret
.full:
    mov w5, 1
    str w5, [x0, SpvCtx.err]
    mov w0, 0
    ret

// Internal helper: spv_load_vreg(x0=SpvCtx*, w1=vreg_idx) -> w0=ssa_u32_id
spv_load_vreg:
    frame save x30, x19..x21 align 16
        mov x19, x0
        ldr w20, [x19, SpvCtx.vreg_base]
        add w20, w20, w1            // ptr_id = vreg_base + vreg_idx
        bl spv_new_id
        mov w21, w0                 // res_id
        mov x0, x19
        mov w1, spv.OP_LOAD
        mov w2, 4
        bl spv_hdr
        mov x0, x19
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x19
        mov w1, w21
        bl spv_w
        mov x0, x19
        mov w1, w20
        bl spv_w
        mov w0, w21
    end
    ret

// Internal helper: spv_store_vreg(x0=SpvCtx*, w1=vreg_idx, w2=val_u32_id)
spv_store_vreg:
    frame save x30, x19..x21 align 16
        mov x19, x0
        ldr w20, [x19, SpvCtx.vreg_base]
        add w20, w20, w1            // ptr_id
        mov w21, w2                 // val_id
        mov x0, x19
        mov w1, spv.OP_STORE
        mov w2, 3
        bl spv_hdr
        mov x0, x19
        mov w1, w20
        bl spv_w
        mov x0, x19
        mov w1, w21
        bl spv_w
    end
    ret

// Internal helper: spv_bitcast(x0=SpvCtx*, w1=dst_type_id, w2=src_id) -> w0=res_id
spv_bitcast:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        bl spv_new_id
        mov w22, w0
        mov x0, x19
        mov w1, OP_BITCAST
        mov w2, 4
        bl spv_hdr
        mov x0, x19
        mov w1, w20
        bl spv_w
        mov x0, x19
        mov w1, w22
        bl spv_w
        mov x0, x19
        mov w1, w21
        bl spv_w
        mov w0, w22
    end
    ret

// Internal helper: spv_emit_binop(x0=SpvCtx*, w1=opcode, w2=type_id, w3=a_id, w4=b_id) -> w0=res_id
spv_emit_binop:
    frame save x30, x19..x23 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov w22, w3
        mov w23, w4
        bl spv_new_id
        mov w10, w0
        stp x10, xzr, [sp, -16]!
        mov x0, x19
        mov w1, w20
        mov w2, 5
        bl spv_hdr
        mov x0, x19
        mov w1, w21
        bl spv_w
        ldr x10, [sp]
        mov x0, x19
        mov w1, w10
        bl spv_w
        mov x0, x19
        mov w1, w22
        bl spv_w
        mov x0, x19
        mov w1, w23
        bl spv_w
        ldp x0, xzr, [sp], 16
    end
    ret

// Internal helper: spv_emit_glsl1(x0=SpvCtx*, w1=glsl_op, w2=a_f32_id) -> w0=res_f32_id
spv_emit_glsl1:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        bl spv_new_id
        mov w22, w0
        mov x0, x19
        mov w1, spv.OP_EXT_INST
        mov w2, 6
        bl spv_hdr
        mov x0, x19
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x19
        mov w1, w22
        bl spv_w
        mov x0, x19
        mov w1, ID_EXT_GLSL
        bl spv_w
        mov x0, x19
        mov w1, w20
        bl spv_w
        mov x0, x19
        mov w1, w21
        bl spv_w
        mov w0, w22
    end
    ret

// Internal helper: spv_emit_glsl2(x0=SpvCtx*, w1=glsl_op, w2=a_f32, w3=b_f32) -> w0=res_f32_id
spv_emit_glsl2:
    frame save x30, x19..x23 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov w22, w3
        bl spv_new_id
        mov w23, w0
        mov x0, x19
        mov w1, spv.OP_EXT_INST
        mov w2, 7
        bl spv_hdr
        mov x0, x19
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x19
        mov w1, w23
        bl spv_w
        mov x0, x19
        mov w1, ID_EXT_GLSL
        bl spv_w
        mov x0, x19
        mov w1, w20
        bl spv_w
        mov x0, x19
        mov w1, w21
        bl spv_w
        mov x0, x19
        mov w1, w22
        bl spv_w
        mov w0, w23
    end
    ret

// Internal helper: spv_emit_cmp(x0=SpvCtx*, w1=s0_vreg, w2=s1_vreg, w3=imm32(cmp | cmptype<<8)) -> w0=bool_id (or 0 invalid)
spv_emit_cmp:
    frame save x30, x19..x24 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        and w22, w3, 0xff           // cmp_op (0..5)
        lsr w23, w3, 8              // cmp_type (0=u32, 1=f32, 2=s32)
        cmp w22, shir.SH_CMP_COUNT
        b.hs .bad
        cmp w23, shir.SH_CMPTYPE_COUNT
        b.hs .bad

        mov x0, x19
        mov w1, w20
        bl spv_load_vreg
        mov w20, w0                 // a_u32
        mov x0, x19
        mov w1, w21
        bl spv_load_vreg
        mov w21, w0                 // b_u32

        cmp w23, shir.SH_CMPTYPE_F32
        b.eq .cmp_f32
        cmp w23, shir.SH_CMPTYPE_S32
        b.eq .cmp_s32
        // u32 compare opcodes: LT=176, LE=178, GT=172, GE=174, EQ=170, NE=171
        adr x9, .tbl_u32
        b .do_cmp
    .cmp_s32:
        adr x9, .tbl_s32
        b .do_cmp
    .cmp_f32:
        mov x0, x19
        mov w1, ID_T_F32
        mov w2, w20
        bl spv_bitcast
        mov w20, w0
        mov x0, x19
        mov w1, ID_T_F32
        mov w2, w21
        bl spv_bitcast
        mov w21, w0
        adr x9, .tbl_f32
    .do_cmp:
        ldrh w24, [x9, x22, lsl 1]
        mov x0, x19
        mov w1, w24
        mov w2, ID_T_BOOL
        mov w3, w20
        mov w4, w21
        bl spv_emit_binop
        b .done
    .bad:
        mov w9, 1
        str w9, [x19, SpvCtx.err]
        mov w0, 0
    .done:
    end
    ret
.tbl_u32:
    word OP_ULESS_THAN, OP_ULESS_THAN_EQUAL, OP_UGREATER_THAN, OP_UGREATER_THAN_EQUAL, OP_IEQUAL, OP_INOT_EQUAL
.tbl_s32:
    word OP_SLESS_THAN, OP_SLESS_THAN_EQUAL, OP_SGREATER_THAN, OP_SGREATER_THAN_EQUAL, OP_IEQUAL, OP_INOT_EQUAL
.tbl_f32:
    word OP_FORD_LESS_THAN, OP_FORD_LESS_THAN_EQ, OP_FORD_GREATER_THAN, OP_FORD_GREATER_THAN_EQ, OP_FORD_EQUAL, OP_FUNORD_NOT_EQUAL

align 4
// spirv_lower_shader_ir(x0=ShaderIr*, x1=u32* out_words, x2=out_cap_words, x3=ShaderArtifact* out_art) -> x0=1 ok / 0 fail
spirv_lower_shader_ir:
    frame save x30, x19..x27, locals(ctx: SpvCtx, cvals: u32[SPV_MAX_CONSTS], cfstk: SpvCfEntry[shir.SH_CF_MAX_DEPTH]) align 16
        cbz x0, .fail
        cbz x1, .fail
        cbz x3, .fail
        cmp x2, 64
        b.lo .fail
        mov x19, x0                 // ShaderIr*
        mov x20, x3                 // ShaderArtifact*
        add x21, sp, frame.ctx      // SpvCtx*

        // Validate ShaderIr dimensions & buffer count
        ldr x22, [x19, shir.ShaderIr.ops]
        ldr x23, [x19, shir.ShaderIr.count]
        cbz x22, .fail
        cbz x23, .fail
        ldr w4, [x19, shir.ShaderIr.local_x]
        ldr w5, [x19, shir.ShaderIr.local_y]
        ldr w6, [x19, shir.ShaderIr.local_z]
        cbz w4, .fail
        cbz w5, .fail
        cbz w6, .fail
        cmp w4, 1024
        b.hi .fail
        cmp w5, 1024
        b.hi .fail
        cmp w6, 1024
        b.hi .fail
        mul w7, w4, w5
        mul w7, w7, w6
        cmp w7, 1024
        b.hi .fail
        ldr w24, [x19, shir.ShaderIr.num_bufs]
        cmp w24, shir.BUF_MAX
        b.hi .fail

        // Initialize SpvCtx
        str x1,  [x21, SpvCtx.out_buf]
        str xzr, [x21, SpvCtx.out_words]
        str x2,  [x21, SpvCtx.out_cap]
        add x9, sp, frame.cvals
        str x9,  [x21, SpvCtx.const_vals]
        str wzr, [x21, SpvCtx.num_consts]
        str wzr, [x21, SpvCtx.max_vreg]
        str wzr, [x21, SpvCtx.uses_unif]
        str wzr, [x21, SpvCtx.cf_depth]
        str wzr, [x21, SpvCtx.max_cf]
        str wzr, [x21, SpvCtx.saw_end]
        str wzr, [x21, SpvCtx.err]
        str wzr, [x21, SpvCtx.shared_w]
        add x9, sp, frame.cfstk
        str x9,  [x21, SpvCtx.cf_stack]

        // ---- Pass 0: Validate ops, find max_vreg, collect deduplicated u32 constants, detect uniforms ----
        mov x25, 0                  // op index
        mov w26, 0                  // max_vreg
        mov w27, 0                  // saw_end_p0
    .p0_lp:
        cmp x25, x23
        b.hs .p0_done
        add x9, x22, x25, lsl 3
        ldrb w4, [x9, shir.ShaderIrOp.op]
        ldrb w5, [x9, shir.ShaderIrOp.dst]
        ldrb w6, [x9, shir.ShaderIrOp.src0]
        ldrb w7, [x9, shir.ShaderIrOp.src1]
        ldr  w8, [x9, shir.ShaderIrOp.imm32]

        cbz w4, .p0_end             // SH_OP_END stops scan
        cmp w4, shir.SH_OP_SHARED_BYTES
        b.hi .fail

        // Track vreg bounds per opcode class
        cmp w4, shir.SH_OP_STORE_U32
        b.eq .p0_store
        cmp w4, shir.SH_OP_LOAD_U32
        b.eq .p0_load
        cmp w4, shir.SH_OP_MOV_UNIFORM
        b.eq .p0_unif
        cmp w4, shir.SH_OP_MOV_SYS
        b.eq .p0_sys
        cmp w4, shir.SH_OP_IF
        b.eq .p0_cmp
        cmp w4, shir.SH_OP_WHILE_COND
        b.eq .p0_cmp
        cmp w4, shir.SH_OP_ELSE
        b.eq .p0_nx
        cmp w4, shir.SH_OP_ENDIF
        b.eq .p0_nx
        cmp w4, shir.SH_OP_WHILE_BEGIN
        b.eq .p0_nx
        cmp w4, shir.SH_OP_WHILE_END
        b.eq .p0_nx
        cmp w4, shir.SH_OP_LOAD_SHARED_U32
        b.eq .p0_ld_sh
        cmp w4, shir.SH_OP_STORE_SHARED_U32
        b.eq .p0_st_sh
        cmp w4, shir.SH_OP_BARRIER
        b.eq .p0_bar
        cmp w4, shir.SH_OP_ATOMIC_ADD_U32
        b.eq .p0_atom
        cmp w4, shir.SH_OP_SHARED_BYTES
        b.eq .p0_shbytes

        // Standard dst vreg check
        cmp w5, shir.VREG_MAX
        b.hs .fail
        cmp w5, w26
        csel w26, w5, w26, hi

        cmp w4, shir.SH_OP_MOV_IMM
        b.eq .p0_imm
        // src0 is a vreg for all remaining ops
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w6, w26
        csel w26, w6, w26, hi

        cmp w4, shir.SH_OP_SHL_U32_IMM
        b.eq .p0_shimm
        cmp w4, shir.SH_OP_SHR_U32_IMM
        b.eq .p0_shimm
        cmp w4, shir.SH_OP_ADD_U32_IMM
        b.eq .p0_imm
        cmp w4, shir.SH_OP_AND_U32_IMM
        b.eq .p0_imm
        cmp w4, shir.SH_OP_OR_U32_IMM
        b.eq .p0_imm
        cmp w4, shir.SH_OP_MOV_REG
        b.eq .p0_nx
        cmp w4, shir.SH_OP_FNEG
        b.hs .p0_u1_chk
        // Binary (ADD/SUB/MUL/AND/OR/XOR/FADD/FSUB/FMUL/FMIN/FMAX/FMA) -> check src1
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w7, w26
        csel w26, w7, w26, hi
        cmp w4, shir.SH_OP_FMA
        b.ne .p0_nx
        // FMA: imm32 is src2 vreg!
        cmp w8, shir.VREG_MAX
        b.hs .fail
        cmp w8, w26
        csel w26, w8, w26, hi
        b .p0_nx
    .p0_u1_chk:
        // FNEG..F32_TO_S32 (24..33) are unary (src0 already checked)
        b .p0_nx
    .p0_store:
        cmp w5, w24                 // dst = buf_id < num_bufs
        b.hs .fail
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_load:
        cmp w5, shir.VREG_MAX
        b.hs .fail
        cmp w6, w24                 // src0 = buf_id < num_bufs
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w5, w26
        csel w26, w5, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_unif:
        cmp w5, shir.VREG_MAX
        b.hs .fail
        cmp w6, shir.UNIF_MAX
        b.hs .fail
        cmp w5, w26
        csel w26, w5, w26, hi
        mov w9, 1
        str w9, [x21, SpvCtx.uses_unif]
        mov x0, x21
        mov w1, w6                  // intern uniform slot index 0..7
        bl spv_intern_const
        cbz w0, .fail
        b .p0_nx
    .p0_sys:
        cmp w5, shir.VREG_MAX
        b.hs .fail
        cmp w6, shir.SH_SYS_COUNT
        b.hs .fail
        cmp w5, w26
        csel w26, w5, w26, hi
        b .p0_nx
    .p0_cmp:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_shimm:
        and w8, w8, 31
    .p0_imm:
        mov x0, x21
        mov w1, w8
        bl spv_intern_const
        cbz w0, .fail
        b .p0_nx
    .p0_ld_sh:
        cmp w5, shir.VREG_MAX
        b.hs .fail
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w5, w26
        csel w26, w5, w26, hi
        cmp w6, w26
        csel w26, w6, w26, hi
        b .p0_nx
    .p0_st_sh:
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_bar:
        mov x0, x21
        mov w1, SPV_SEM_ACQREL_WG
        bl spv_intern_const
        cbz w0, .fail
        b .p0_nx
    .p0_atom:
        cmp w5, shir.VREG_MAX
        b.hs .fail
        cmp w6, shir.VREG_MAX
        b.hs .fail
        cmp w7, shir.VREG_MAX
        b.hs .fail
        cmp w8, w24                 // imm32 = buf_id < num_bufs
        b.hs .fail
        cmp w5, w26
        csel w26, w5, w26, hi
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        mov x0, x21
        mov w1, 1                   // ScopeDevice = 1
        bl spv_intern_const
        cbz w0, .fail
        b .p0_nx
    .p0_shbytes:
        cbz w8, .p0_nx
        tst w8, 3
        b.ne .fail
        cmp w8, shir.SH_MAX_SHARED_BYTES
        b.hi .fail
        lsr w8, w8, 2               // word count
        ldr w9, [x21, SpvCtx.shared_w]
        cmp w8, w9
        csel w8, w8, w9, hi
        str w8, [x21, SpvCtx.shared_w]
        mov x0, x21
        mov w1, w8
        bl spv_intern_const
        cbz w0, .fail
        b .p0_nx
    .p0_end:
        mov w27, 1
        b .p0_done
    .p0_nx:
        add x25, x25, 1
        b .p0_lp
    .p0_done:
        cbz w27, .fail              // shader must terminate with SH_OP_END
        str w26, [x21, SpvCtx.max_vreg]

        // Assign non-colliding SSA IDs:
        //   1..32: fixed types, built-in constants & global interface vars
        //   33 .. 33+num_consts-1: Pass-0 deduplicated u32 constants
        //   main_id = 33 + num_consts
        //   entry_lbl = main_id + 1
        //   vreg_base = main_id + 2 (v0..v_max)
        //   next_id = vreg_base + max_vreg + 1
        ldr w4, [x21, SpvCtx.num_consts]
        add w5, w4, ID_CONST_BASE
        str w5, [x21, SpvCtx.main_id]
        add w6, w5, 1
        str w6, [x21, SpvCtx.entry_lbl]
        add w7, w6, 1
        str w7, [x21, SpvCtx.vreg_base]
        add w8, w7, w26
        add w8, w8, 1
        str w8, [x21, SpvCtx.next_id]

        // ---- 1. SPIR-V 1.0 Header (5 words; bound patched at word[3] on finish) ----
        mov x0, x21
        movi w1, spv.SPV_MAGIC
        bl spv_w
        mov x0, x21
        movi w1, spv.SPV_VERSION_1_0
        bl spv_w
        mov x0, x21
        movi w1, spv.SPV_GEN_KYOGRE
        bl spv_w
        mov x0, x21
        mov w1, 0                   // bound placeholder
        bl spv_w
        mov x0, x21
        mov w1, 0                   // schema = 0
        bl spv_w

        // ---- 2. OpCapability Shader ----
        mov x0, x21
        mov w1, spv.OP_CAPABILITY
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        mov w1, spv.SPV_CAP_SHADER
        bl spv_w

        // ---- 3. %1 = OpExtInstImport "GLSL.std.450" (6 words) ----
        mov x0, x21
        mov w1, spv.OP_EXT_INST_IMPORT
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_EXT_GLSL
        bl spv_w
        mov x0, x21
        movi w1, 0x4c534c47         // "GLSL"
        bl spv_w
        mov x0, x21
        movi w1, 0x6474732e         // ".std"
        bl spv_w
        mov x0, x21
        movi w1, 0x3035342e         // ".450"
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w

        // ---- 4. OpMemoryModel Logical GLSL450 ----
        mov x0, x21
        mov w1, spv.OP_MEMORY_MODEL
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, spv.SPV_ADDR_LOGICAL
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_MEM_GLSL450
        bl spv_w

        // ---- 5. OpEntryPoint GLCompute %main "main" %25 %26 %27 (8 words) ----
        mov x0, x21
        mov w1, spv.OP_ENTRY_POINT
        mov w2, 8
        bl spv_hdr
        mov x0, x21
        mov w1, spv.SPV_EXEC_GLCOMP
        bl spv_w
        mov x0, x21
        ldr w1, [x21, SpvCtx.main_id]
        bl spv_w
        mov x0, x21
        movi w1, 0x6e69616d         // "main"
        bl spv_w
        mov x0, x21
        mov w1, 0                   // NUL terminator word
        bl spv_w
        mov x0, x21
        mov w1, ID_V_LOCAL_ID
        bl spv_w
        mov x0, x21
        mov w1, ID_V_WG_ID
        bl spv_w
        mov x0, x21
        mov w1, ID_V_GLOBAL_ID
        bl spv_w

        // ---- 6. OpExecutionMode %main LocalSize lx ly lz ----
        mov x0, x21
        mov w1, spv.OP_EXECUTION_MODE
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        ldr w1, [x21, SpvCtx.main_id]
        bl spv_w
        mov x0, x21
        mov w1, SPV_MODE_LOCAL_SIZE
        bl spv_w
        mov x0, x21
        ldr w1, [x19, shir.ShaderIr.local_x]
        bl spv_w
        mov x0, x21
        ldr w1, [x19, shir.ShaderIr.local_y]
        bl spv_w
        mov x0, x21
        ldr w1, [x19, shir.ShaderIr.local_z]
        bl spv_w

        // ---- 7. Annotations (BuiltIns, SSBO BufferBlock + Set/Binding, PushConstant Block) ----
        // BuiltIn LocalInvocationId (27), WorkgroupId (26), GlobalInvocationId (28)
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_V_LOCAL_ID
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_BUILTIN
        bl spv_w
        mov x0, x21
        mov w1, SPV_BUILTIN_LOCAL_ID
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_V_WG_ID
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_BUILTIN
        bl spv_w
        mov x0, x21
        mov w1, SPV_BUILTIN_WG_ID
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_V_GLOBAL_ID
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_BUILTIN
        bl spv_w
        mov x0, x21
        mov w1, SPV_BUILTIN_GLOBAL_ID
        bl spv_w

        // SSBO decorations (if num_bufs > 0)
        cbz w24, .dec_pc
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_RTARR
        bl spv_w
        mov x0, x21
        mov w1, SPV_DEC_ARRAY_STRIDE
        bl spv_w
        mov x0, x21
        mov w1, 4
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_SSBO_BLK
        bl spv_w
        mov x0, x21
        mov w1, SPV_DEC_BUFFER_BLOCK
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_MEMBER_DECORATE
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_SSBO_BLK
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_OFFSET
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w

        mov w25, 0                  // i = 0..num_bufs-1
    .dec_buf_lp:
        cmp w25, w24
        b.hs .dec_pc
        add w26, w25, ID_V_BUF0
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, w26
        bl spv_w
        mov x0, x21
        mov w1, SPV_DEC_DESC_SET
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, w26
        bl spv_w
        mov x0, x21
        mov w1, SPV_DEC_BINDING
        bl spv_w
        mov x0, x21
        mov w1, w25
        bl spv_w
        add w25, w25, 1
        b .dec_buf_lp

    .dec_pc:
        ldr w4, [x21, SpvCtx.uses_unif]
        cbz w4, .emit_types
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32_8
        bl spv_w
        mov x0, x21
        mov w1, SPV_DEC_ARRAY_STRIDE
        bl spv_w
        mov x0, x21
        mov w1, 4
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_PC_BLK
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_BLOCK
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_MEMBER_DECORATE
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_PC_BLK
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_OFFSET
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w

        // ---- 8. Types, Constants & Global Variables ----
    .emit_types:
        // %2 = OpTypeVoid, %3 = OpTypeFunction %2, %4 = OpTypeBool
        mov x0, x21
        mov w1, spv.OP_TYPE_VOID
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_VOID
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_FUNCTION
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FN
        bl spv_w
        mov x0, x21
        mov w1, ID_T_VOID
        bl spv_w

        mov x0, x21
        mov w1, OP_TYPE_BOOL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_BOOL
        bl spv_w

        // %5 = u32, %6 = s32, %7 = f32, %8 = uvec3
        mov x0, x21
        mov w1, spv.OP_TYPE_INT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, 32
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_INT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_S32
        bl spv_w
        mov x0, x21
        mov w1, 32
        bl spv_w
        mov x0, x21
        mov w1, 1
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_FLOAT
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, 32
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_VECTOR
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_UVEC3
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, 3
        bl spv_w

        // %9 = Ptr Input uvec3, %10 = Ptr Function u32
        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_IN_UV3
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_INPUT
        bl spv_w
        mov x0, x21
        mov w1, ID_T_UVEC3
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_FN_U32
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_FUNCTION
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w

        // Built-in constants %20=8, %21=0, %22=2, %23=31, %24=1.0f (before OpTypeArray!)
        mov x0, x21
        mov w1, spv.OP_CONSTANT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_8
        bl spv_w
        mov x0, x21
        mov w1, 8
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_CONSTANT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_CONSTANT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_2
        bl spv_w
        mov x0, x21
        mov w1, 2
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_CONSTANT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_31
        bl spv_w
        mov x0, x21
        mov w1, 31
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_CONSTANT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_F1
        bl spv_w
        mov x0, x21
        movi w1, 0x3f800000         // 1.0f
        bl spv_w

        // SSBO types %11..%14 (if num_bufs > 0)
        cbz w24, .t_pc
        mov x0, x21
        mov w1, OP_TYPE_RUNTIME_ARRAY
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_RTARR
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_STRUCT
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_SSBO_BLK
        bl spv_w
        mov x0, x21
        mov w1, ID_T_RTARR
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UNI_BLK
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_UNIFORM
        bl spv_w
        mov x0, x21
        mov w1, ID_T_SSBO_BLK
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UNI_U32
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_UNIFORM
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w

    .t_pc:
        ldr w4, [x21, SpvCtx.uses_unif]
        cbz w4, .emit_cvals
        mov x0, x21
        mov w1, OP_TYPE_ARRAY
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32_8
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_8
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_STRUCT
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_PC_BLK
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32_8
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_PC_BLK
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_PUSH_CONSTANT
        bl spv_w
        mov x0, x21
        mov w1, ID_T_PC_BLK
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_PC_U32
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_PUSH_CONSTANT
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w

        // Emit Pass-0 deduplicated u32 OpConstants at IDs 33..33+num_consts-1
    .emit_cvals:
        ldr w25, [x21, SpvCtx.num_consts]
        mov w26, 0
        ldr x27, [x21, SpvCtx.const_vals]
    .cv_lp:
        cmp w26, w25
        b.hs .emit_gvars
        mov x0, x21
        mov w1, spv.OP_CONSTANT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        add w1, w26, ID_CONST_BASE
        bl spv_w
        mov x0, x21
        ldr w1, [x27, x26, lsl 2]
        bl spv_w
        add w26, w26, 1
        b .cv_lp

        // Global interface variables (%25..%27 Input, optional %28 PushConstant, %29.. Uniform SSBOs, optional %36 Workgroup)
    .emit_gvars:
        ldr w4, [x21, SpvCtx.shared_w]
        cbz w4, .gv_in
        // Emit Workgroup shared array type & pointers AFTER emit_cvals (so array length constant is already defined!)
        mov x0, x21
        mov w1, w4
        bl spv_intern_const
        mov w26, w0                 // shlen_const_id
        mov x0, x21
        mov w1, OP_TYPE_ARRAY
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_SH_ARR
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w26
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_WG_ARR
        bl spv_w
        mov x0, x21
        mov w1, SPV_SC_WORKGROUP
        bl spv_w
        mov x0, x21
        mov w1, ID_T_SH_ARR
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_WG_U32
        bl spv_w
        mov x0, x21
        mov w1, SPV_SC_WORKGROUP
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_WG_ARR
        bl spv_w
        mov x0, x21
        mov w1, ID_V_SHARED
        bl spv_w
        mov x0, x21
        mov w1, SPV_SC_WORKGROUP
        bl spv_w

    .gv_in:
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_IN_UV3
        bl spv_w
        mov x0, x21
        mov w1, ID_V_LOCAL_ID
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_INPUT
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_IN_UV3
        bl spv_w
        mov x0, x21
        mov w1, ID_V_WG_ID
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_INPUT
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_IN_UV3
        bl spv_w
        mov x0, x21
        mov w1, ID_V_GLOBAL_ID
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_INPUT
        bl spv_w

        ldr w4, [x21, SpvCtx.uses_unif]
        cbz w4, .gv_bufs
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_PC_BLK
        bl spv_w
        mov x0, x21
        mov w1, ID_V_PC
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_PUSH_CONSTANT
        bl spv_w

    .gv_bufs:
        mov w25, 0
    .gvb_lp:
        cmp w25, w24
        b.hs .emit_fn
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UNI_BLK
        bl spv_w
        mov x0, x21
        add w1, w25, ID_V_BUF0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_UNIFORM
        bl spv_w
        add w25, w25, 1
        b .gvb_lp

        // ---- 9. Entry Point Function + Function-Scope v0..v_max Variables ----
    .emit_fn:
        mov x0, x21
        mov w1, spv.OP_FUNCTION
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_VOID
        bl spv_w
        mov x0, x21
        ldr w1, [x21, SpvCtx.main_id]
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_FC_NONE
        bl spv_w
        mov x0, x21
        mov w1, ID_T_FN
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [x21, SpvCtx.entry_lbl]
        bl spv_w

        // Emit all Function OpVariables first (SPIR-V entry block requirement)
        ldr w25, [x21, SpvCtx.max_vreg]
        mov w26, 0
        ldr w27, [x21, SpvCtx.vreg_base]
    .fv_lp:
        cmp w26, w25
        b.hi .fv_zero
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_FN_U32
        bl spv_w
        mov x0, x21
        add w1, w27, w26
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_FUNCTION
        bl spv_w
        add w26, w26, 1
        b .fv_lp

    .fv_zero:
        // Zero-initialize v0..v_max cleanly via OpStore
        mov w26, 0
    .fz_lp:
        cmp w26, w25
        b.hi .lower_body
        mov x0, x21
        mov w1, w26
        mov w2, ID_C_0
        bl spv_store_vreg
        add w26, w26, 1
        b .fz_lp

        // ---- 10. Lower ShaderIr Ops 0..39 ----
    .lower_body:
        mov x25, 0                  // op index
    .op_lp:
        ldr w4, [x21, SpvCtx.err]
        cbnz w4, .fail
        cmp x25, x23
        b.hs .fail                  // reached EOF without SH_OP_END
        add x9, x22, x25, lsl 3
        ldrb w4, [x9, shir.ShaderIrOp.op]
        ldrb w26, [x9, shir.ShaderIrOp.dst]
        ldrb w27, [x9, shir.ShaderIrOp.src0]
        ldrb w14, [x9, shir.ShaderIrOp.src1]
        ldr  w15, [x9, shir.ShaderIrOp.imm32]

        // Dispatch by opcode
        cbz w4, .op_end
        cmp w4, shir.SH_OP_MOV_IMM
        b.eq .op_mov_imm
        cmp w4, shir.SH_OP_MOV_UNIFORM
        b.eq .op_mov_unif
        cmp w4, shir.SH_OP_MOV_SYS
        b.eq .op_mov_sys
        cmp w4, shir.SH_OP_ADD_U32
        b.eq .op_add
        cmp w4, shir.SH_OP_SUB_U32
        b.eq .op_sub
        cmp w4, shir.SH_OP_MUL_U32
        b.eq .op_mul
        cmp w4, shir.SH_OP_AND_U32
        b.eq .op_and
        cmp w4, shir.SH_OP_OR_U32
        b.eq .op_or
        cmp w4, shir.SH_OP_XOR_U32
        b.eq .op_xor
        cmp w4, shir.SH_OP_SHL_U32_IMM
        b.eq .op_shl_imm
        cmp w4, shir.SH_OP_SHR_U32_IMM
        b.eq .op_shr_imm
        cmp w4, shir.SH_OP_ADD_U32_IMM
        b.eq .op_add_imm
        cmp w4, shir.SH_OP_AND_U32_IMM
        b.eq .op_and_imm
        cmp w4, shir.SH_OP_OR_U32_IMM
        b.eq .op_or_imm
        cmp w4, shir.SH_OP_STORE_U32
        b.eq .op_store
        cmp w4, shir.SH_OP_LOAD_U32
        b.eq .op_load
        cmp w4, shir.SH_OP_MOV_REG
        b.eq .op_mov_reg
        cmp w4, shir.SH_OP_FADD
        b.eq .op_fadd
        cmp w4, shir.SH_OP_FSUB
        b.eq .op_fsub
        cmp w4, shir.SH_OP_FMUL
        b.eq .op_fmul
        cmp w4, shir.SH_OP_FMIN
        b.eq .op_fmin
        cmp w4, shir.SH_OP_FMAX
        b.eq .op_fmax
        cmp w4, shir.SH_OP_FMA
        b.eq .op_fma
        cmp w4, shir.SH_OP_FNEG
        b.eq .op_fneg
        cmp w4, shir.SH_OP_FABS
        b.eq .op_fabs
        cmp w4, shir.SH_OP_FRCP
        b.eq .op_frcp
        cmp w4, shir.SH_OP_FRSQ
        b.eq .op_frsq
        cmp w4, shir.SH_OP_FSQRT
        b.eq .op_fsqrt
        cmp w4, shir.SH_OP_FFLOOR
        b.eq .op_ffloor
        cmp w4, shir.SH_OP_U32_TO_F32
        b.eq .op_u2f
        cmp w4, shir.SH_OP_F32_TO_U32
        b.eq .op_f2u
        cmp w4, shir.SH_OP_S32_TO_F32
        b.eq .op_s2f
        cmp w4, shir.SH_OP_F32_TO_S32
        b.eq .op_f2s
        cmp w4, shir.SH_OP_IF
        b.eq .op_if
        cmp w4, shir.SH_OP_ELSE
        b.eq .op_else
        cmp w4, shir.SH_OP_ENDIF
        b.eq .op_endif
        cmp w4, shir.SH_OP_WHILE_BEGIN
        b.eq .op_wbegin
        cmp w4, shir.SH_OP_WHILE_COND
        b.eq .op_wcond
        cmp w4, shir.SH_OP_WHILE_END
        b.eq .op_wend
        cmp w4, shir.SH_OP_LOAD_SHARED_U32
        b.eq .op_ld_sh
        cmp w4, shir.SH_OP_STORE_SHARED_U32
        b.eq .op_st_sh
        cmp w4, shir.SH_OP_BARRIER
        b.eq .op_bar
        cmp w4, shir.SH_OP_ATOMIC_ADD_U32
        b.eq .op_atom
        cmp w4, shir.SH_OP_SHARED_BYTES
        b.eq .op_nx
        b .fail

    .op_mov_imm:
        mov x0, x21
        mov w1, w15
        bl spv_intern_const
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_mov_reg:
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_mov_unif:
        mov x0, x21
        mov w1, w27                 // slot 0..7
        bl spv_intern_const
        mov w14, w0                 // slot const ID
        mov x0, x21
        bl spv_new_id
        mov w15, w0                 // ptr_id
        mov x0, x21
        mov w1, spv.OP_ACCESS_CHAIN
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_PC_U32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, ID_V_PC
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        bl spv_new_id
        mov w14, w0                 // val_id
        mov x0, x21
        mov w1, spv.OP_LOAD
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w26
        mov w2, w14
        bl spv_store_vreg
        b .op_nx

    .op_mov_sys:
        // sys_id: 0..2=LOCAL_ID, 3..5=WG_ID, 6..8=GLOBAL_ID
        mov w14, ID_V_LOCAL_ID
        mov w15, w27
        cmp w27, 3
        b.lo .sys_go
        mov w14, ID_V_WG_ID
        sub w15, w27, 3
        cmp w27, 6
        b.lo .sys_go
        mov w14, ID_V_GLOBAL_ID
        sub w15, w27, 6
    .sys_go:
        // Load uvec3, CompositeExtract lane w15
        stp x14, x15, [sp, -16]!
        mov x0, x21
        bl spv_new_id
        mov w16, w0                 // vec_id
        str w16, [sp, 12]
        mov x0, x21
        mov w1, spv.OP_LOAD
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_UVEC3
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 12]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_w
        mov x0, x21
        bl spv_new_id
        mov w17, w0                 // lane_id
        mov x0, x21
        mov w1, spv.OP_COMPOSITE_EXTRACT
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w17
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 12]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_w
        add sp, sp, 16
        mov x0, x21
        mov w1, w26
        mov w2, w17
        bl spv_store_vreg
        b .op_nx

        // Binary u32 ALU ops (common tail: w16 = spv opcode)
    .op_add: mov w16, OP_IADD
             b .do_u32_bin
    .op_sub: mov w16, OP_ISUB
             b .do_u32_bin
    .op_mul: mov w16, OP_IMUL
             b .do_u32_bin
    .op_and: mov w16, OP_BITWISE_AND
             b .do_u32_bin
    .op_or:  mov w16, OP_BITWISE_OR
             b .do_u32_bin
    .op_xor: mov w16, OP_BITWISE_XOR
    .do_u32_bin:
        stp x14, x16, [sp, -16]!
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w17, w0                 // a
        str w17, [sp, 12]
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        mov w4, w0                  // b
        ldr w3, [sp, 12]            // a
        ldr w1, [sp, 8]             // opcode
        add sp, sp, 16
        mov x0, x21
        mov w2, ID_T_U32
        bl spv_emit_binop
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

        // Immediate u32 ALU ops (w16 = spv opcode, w15 = imm32)
    .op_shl_imm: and w15, w15, 31
                 mov w16, OP_SHIFT_LEFT_LOGICAL
                 b .do_u32_imm
    .op_shr_imm: and w15, w15, 31
                 mov w16, OP_SHIFT_RIGHT_LOGICAL
                 b .do_u32_imm
    .op_add_imm: mov w16, OP_IADD
                 b .do_u32_imm
    .op_and_imm: mov w16, OP_BITWISE_AND
                 b .do_u32_imm
    .op_or_imm:  mov w16, OP_BITWISE_OR
    .do_u32_imm:
        stp x15, x16, [sp, -16]!
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        str w0, [sp, 12]
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_intern_const
        mov w4, w0                  // imm const id
        ldr w3, [sp, 12]            // a
        ldr w1, [sp, 8]             // opcode
        add sp, sp, 16
        mov x0, x21
        mov w2, ID_T_U32
        bl spv_emit_binop
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_store:
        // STORE_U32: buf[dst=w26][byte_off=src0(w27)] = val=src1(w14)
        stp x14, xzr, [sp, -16]!
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w3, w0                  // byte_off
        mov x0, x21
        mov w1, OP_SHIFT_RIGHT_LOGICAL
        mov w2, ID_T_U32
        mov w4, ID_C_2
        bl spv_emit_binop
        str w0, [sp, 8]             // word_idx
        mov x0, x21
        ldr w1, [sp, 0]             // src1 vreg
        bl spv_load_vreg
        str w0, [sp, 12]            // val_id
        mov x0, x21
        bl spv_new_id
        mov w17, w0                 // ptr_id
        mov x0, x21
        mov w1, spv.OP_ACCESS_CHAIN
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UNI_U32
        bl spv_w
        mov x0, x21
        mov w1, w17
        bl spv_w
        mov x0, x21
        add w1, w26, ID_V_BUF0
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_STORE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, w17
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 12]
        bl spv_w
        add sp, sp, 16
        b .op_nx

    .op_load:
        // LOAD_U32: dst(w26) = buf[src0=w27][byte_off=src1(w14)]
        mov x0, x21
        mov w1, w14
        bl spv_load_vreg
        mov w3, w0                  // byte_off
        mov x0, x21
        mov w1, OP_SHIFT_RIGHT_LOGICAL
        mov w2, ID_T_U32
        mov w4, ID_C_2
        bl spv_emit_binop
        mov w14, w0                 // word_idx
        mov x0, x21
        bl spv_new_id
        mov w15, w0                 // ptr_id
        mov x0, x21
        mov w1, spv.OP_ACCESS_CHAIN
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UNI_U32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        add w1, w27, ID_V_BUF0
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        bl spv_new_id
        mov w14, w0                 // val_id
        mov x0, x21
        mov w1, spv.OP_LOAD
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w26
        mov w2, w14
        bl spv_store_vreg
        b .op_nx

        // Binary f32 core ops (FADD/FSUB/FMUL)
    .op_fadd: mov w16, spv.OP_FADD
              b .do_f32_bin
    .op_fsub: mov w16, spv.OP_FSUB
              b .do_f32_bin
    .op_fmul: mov w16, spv.OP_FMUL
    .do_f32_bin:
        stp x14, x16, [sp, -16]!
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 12]
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w4, w0
        ldr w3, [sp, 12]
        ldr w1, [sp, 8]
        add sp, sp, 16
        mov x0, x21
        mov w2, ID_T_F32
        bl spv_emit_binop
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

        // Binary f32 GLSL.std.450 ops (FMIN/FMAX)
    .op_fmin: mov w16, GLSL_FMIN
              b .do_f32_g2
    .op_fmax: mov w16, spv.GLSL_FMAX
    .do_f32_g2:
        stp x14, x16, [sp, -16]!
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 12]
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w3, w0
        ldr w2, [sp, 12]
        ldr w1, [sp, 8]
        add sp, sp, 16
        mov x0, x21
        bl spv_emit_glsl2
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

        // Ternary FMA (GLSL.std.450 Fma = 50): dst = src0*src1 + imm32(src2)
    .op_fma:
        stp x14, x15, [sp, -32]!    // [sp,0]=s1, [sp,8]=s2
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 16]            // a_f32
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 20]            // b_f32
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 24]            // c_f32
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 28]            // res_f32
        mov x0, x21
        mov w1, spv.OP_EXT_INST
        mov w2, 8
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]
        bl spv_w
        mov x0, x21
        mov w1, ID_EXT_GLSL
        bl spv_w
        mov x0, x21
        mov w1, GLSL_FMA
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        ldr w2, [sp, 28]
        add sp, sp, 32
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_fneg:
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w14, w0
        mov x0, x21
        bl spv_new_id
        mov w15, w0
        mov x0, x21
        mov w1, OP_FNEGATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        mov w2, w15
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_frcp:
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w4, w0
        mov x0, x21
        mov w1, OP_FDIV
        mov w2, ID_T_F32
        mov w3, ID_C_F1             // 1.0f / x
        bl spv_emit_binop
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

        // Unary GLSL.std.450 f32 ops (FABS, FRSQ, FSQRT, FFLOOR)
    .op_fabs:   mov w16, GLSL_FABS
                b .do_f32_g1
    .op_frsq:   mov w16, GLSL_INV_SQRT
                b .do_f32_g1
    .op_fsqrt:  mov w16, GLSL_SQRT
                b .do_f32_g1
    .op_ffloor: mov w16, GLSL_FLOOR
    .do_f32_g1:
        stp x16, xzr, [sp, -16]!
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w2, w0
        ldp x1, xzr, [sp], 16
        mov x0, x21
        bl spv_emit_glsl1
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

        // Conversions (exact SPIR-V 1.0: FToU=109, FToS=110, SToF=111, UToF=112)
    .op_u2f:
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w14, w0
        mov x0, x21
        bl spv_new_id
        mov w15, w0
        mov x0, x21
        mov w1, OP_CONVERT_U_TO_F
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        mov w2, w15
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_s2f:
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_S32
        bl spv_bitcast
        mov w14, w0
        mov x0, x21
        bl spv_new_id
        mov w15, w0
        mov x0, x21
        mov w1, OP_CONVERT_S_TO_F
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        mov w2, w15
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_f2u:
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w14, w0
        mov x0, x21
        bl spv_new_id
        mov w15, w0
        mov x0, x21
        mov w1, OP_CONVERT_F_TO_U
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, w26
        mov w2, w15
        bl spv_store_vreg
        b .op_nx

    .op_f2s:
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w14, w0
        mov x0, x21
        bl spv_new_id
        mov w15, w0
        mov x0, x21
        mov w1, OP_CONVERT_F_TO_S
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_S32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        mov w2, w15
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

        // ---- Structured Control Flow (SPIR-V 1.0 SelectionMerge / LoopMerge) ----
    .op_if:
        ldr w4, [x21, SpvCtx.cf_depth]
        cmp w4, shir.SH_CF_MAX_DEPTH
        b.hs .fail
        mov x0, x21
        mov w1, w27
        mov w2, w14
        mov w3, w15
        bl spv_emit_cmp
        cbz w0, .fail
        mov w14, w0                 // cond_bool_id
        // Allocate L_then, L_else, L_merge
        mov x0, x21
        bl spv_new_id
        mov w15, w0                 // L_then
        mov x0, x21
        bl spv_new_id
        mov w16, w0                 // L_else
        mov x0, x21
        bl spv_new_id
        mov w17, w0                 // L_merge
        // Push SpvCfEntry
        ldr w4, [x21, SpvCtx.cf_depth]
        ldr x5, [x21, SpvCtx.cf_stack]
        lsl x6, x4, 5               // * 32
        add x5, x5, x6
        str wzr, [x5, SpvCfEntry.kind]      // 0 = IF
        str wzr, [x5, SpvCfEntry.has_else]
        str w15, [x5, SpvCfEntry.l_a]
        str w16, [x5, SpvCfEntry.l_b]
        str w17, [x5, SpvCfEntry.l_c]
        add w4, w4, 1
        str w4, [x21, SpvCtx.cf_depth]
        ldr w6, [x21, SpvCtx.max_cf]
        cmp w4, w6
        csel w6, w4, w6, hi
        str w6, [x21, SpvCtx.max_cf]
        // OpSelectionMerge %L_merge 0
        stp x14, x15, [sp, -32]!
        stp x16, x17, [sp, 16]
        mov x0, x21
        mov w1, OP_SELECTION_MERGE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 24]            // L_merge
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        // OpBranchConditional %cond %L_then %L_else
        mov x0, x21
        mov w1, OP_BRANCH_CONDITIONAL
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 0]             // cond
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]             // L_then
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]            // L_else
        bl spv_w
        // OpLabel %L_then
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_w
        add sp, sp, 32
        b .op_nx

    .op_else:
        ldr w4, [x21, SpvCtx.cf_depth]
        cbz w4, .fail
        sub w4, w4, 1
        ldr x5, [x21, SpvCtx.cf_stack]
        add x5, x5, x4, lsl 5
        ldr w6, [x5, SpvCfEntry.kind]
        cbnz w6, .fail              // must be IF
        ldr w6, [x5, SpvCfEntry.has_else]
        cbnz w6, .fail              // duplicate else
        mov w6, 1
        str w6, [x5, SpvCfEntry.has_else]
        ldr w16, [x5, SpvCfEntry.l_b]       // L_else
        ldr w17, [x5, SpvCfEntry.l_c]       // L_merge
        stp x16, x17, [sp, -16]!
        mov x0, x21
        mov w1, OP_BRANCH
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 8]             // L_merge
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 0]             // L_else
        bl spv_w
        add sp, sp, 16
        b .op_nx

    .op_endif:
        ldr w4, [x21, SpvCtx.cf_depth]
        cbz w4, .fail
        sub w4, w4, 1
        str w4, [x21, SpvCtx.cf_depth]
        ldr x5, [x21, SpvCtx.cf_stack]
        add x5, x5, x4, lsl 5
        ldr w6, [x5, SpvCfEntry.kind]
        cbnz w6, .fail
        ldr w15, [x5, SpvCfEntry.has_else]
        ldr w16, [x5, SpvCfEntry.l_b]       // L_else
        ldr w17, [x5, SpvCfEntry.l_c]       // L_merge
        stp x15, x16, [sp, -32]!
        str x17, [sp, 16]
        // Branch end of current arm -> L_merge
        mov x0, x21
        mov w1, OP_BRANCH
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        // If no else arm, emit empty L_else -> L_merge block
        ldr w15, [sp, 0]
        cbnz w15, .endif_m
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 8]             // L_else
        bl spv_w
        mov x0, x21
        mov w1, OP_BRANCH
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 16]            // L_merge
        bl spv_w
    .endif_m:
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 16]            // L_merge
        bl spv_w
        add sp, sp, 32
        b .op_nx

    .op_wbegin:
        ldr w4, [x21, SpvCtx.cf_depth]
        cmp w4, shir.SH_CF_MAX_DEPTH
        b.hs .fail
        // Allocate L_hdr, L_cond, L_body, L_cont, L_exit
        sub sp, sp, 32
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 0]             // L_hdr
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 4]             // L_cond
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 8]             // L_body
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 12]            // L_cont
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 16]            // L_exit
        ldr w4, [x21, SpvCtx.cf_depth]
        ldr x5, [x21, SpvCtx.cf_stack]
        add x5, x5, x4, lsl 5
        mov w6, 1
        str w6, [x5, SpvCfEntry.kind]       // 1 = WHILE
        str wzr, [x5, SpvCfEntry.has_else]  // 0 = awaiting WHILE_COND
        ldr w6, [sp, 0]
        str w6, [x5, SpvCfEntry.l_a]
        ldr w6, [sp, 4]
        str w6, [x5, SpvCfEntry.l_b]
        ldr w6, [sp, 8]
        str w6, [x5, SpvCfEntry.l_c]
        ldr w6, [sp, 12]
        str w6, [x5, SpvCfEntry.l_d]
        ldr w6, [sp, 16]
        str w6, [x5, SpvCfEntry.l_e]
        add w4, w4, 1
        str w4, [x21, SpvCtx.cf_depth]
        ldr w6, [x21, SpvCtx.max_cf]
        cmp w4, w6
        csel w6, w4, w6, hi
        str w6, [x21, SpvCtx.max_cf]
        // OpBranch %L_hdr; OpLabel %L_hdr; OpLoopMerge %L_exit %L_cont 0; OpBranch %L_cond; OpLabel %L_cond
        mov x0, x21
        mov w1, OP_BRANCH
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 0]             // L_hdr
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_w
        mov x0, x21
        mov w1, OP_LOOP_MERGE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 16]            // L_exit
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 12]            // L_cont
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, OP_BRANCH
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 4]             // L_cond
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 4]
        bl spv_w
        add sp, sp, 32
        b .op_nx

    .op_wcond:
        ldr w4, [x21, SpvCtx.cf_depth]
        cbz w4, .fail
        sub w4, w4, 1
        ldr x5, [x21, SpvCtx.cf_stack]
        add x5, x5, x4, lsl 5
        ldr w6, [x5, SpvCfEntry.kind]
        cmp w6, 1
        b.ne .fail
        ldr w6, [x5, SpvCfEntry.has_else]
        cbnz w6, .fail              // duplicate WHILE_COND
        mov w6, 1
        str w6, [x5, SpvCfEntry.has_else]
        ldr w16, [x5, SpvCfEntry.l_c]       // L_body
        ldr w17, [x5, SpvCfEntry.l_e]       // L_exit
        stp x16, x17, [sp, -16]!
        mov x0, x21
        mov w1, w27
        mov w2, w14
        mov w3, w15
        bl spv_emit_cmp
        cbz w0, .fail_sp16
        mov w14, w0                 // cond_id
        mov x0, x21
        mov w1, OP_BRANCH_CONDITIONAL
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 0]             // L_body
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]             // L_exit
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 0]             // L_body
        bl spv_w
        add sp, sp, 16
        b .op_nx
    .fail_sp16:
        add sp, sp, 16
        b .fail

    .op_wend:
        ldr w4, [x21, SpvCtx.cf_depth]
        cbz w4, .fail
        sub w4, w4, 1
        str w4, [x21, SpvCtx.cf_depth]
        ldr x5, [x21, SpvCtx.cf_stack]
        add x5, x5, x4, lsl 5
        ldr w6, [x5, SpvCfEntry.kind]
        cmp w6, 1
        b.ne .fail
        ldr w6, [x5, SpvCfEntry.has_else]
        cbz w6, .fail               // WHILE_END without WHILE_COND
        ldr w15, [x5, SpvCfEntry.l_a]       // L_hdr
        ldr w16, [x5, SpvCfEntry.l_d]       // L_cont
        ldr w17, [x5, SpvCfEntry.l_e]       // L_exit
        stp x15, x16, [sp, -32]!
        str x17, [sp, 16]
        // OpBranch %L_cont; OpLabel %L_cont; OpBranch %L_hdr; OpLabel %L_exit
        mov x0, x21
        mov w1, OP_BRANCH
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 8]             // L_cont
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_w
        mov x0, x21
        mov w1, OP_BRANCH
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 0]             // L_hdr
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_LABEL
        mov w2, 2
        bl spv_hdr
        mov x0, x21
        ldr w1, [sp, 16]            // L_exit
        bl spv_w
        add sp, sp, 32
        b .op_nx

    .op_ld_sh:
        // dst(w26) = shared[byte_off=src0(w27)]
        ldr w4, [x21, SpvCtx.shared_w]
        cbz w4, .fail
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w3, w0
        mov x0, x21
        mov w1, OP_SHIFT_RIGHT_LOGICAL
        mov w2, ID_T_U32
        mov w4, ID_C_2
        bl spv_emit_binop
        mov w14, w0                 // word_idx
        mov x0, x21
        bl spv_new_id
        mov w15, w0                 // ptr_id
        mov x0, x21
        mov w1, spv.OP_ACCESS_CHAIN
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_WG_U32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, ID_V_SHARED
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        bl spv_new_id
        mov w14, w0                 // val_id
        mov x0, x21
        mov w1, spv.OP_LOAD
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, w26
        mov w2, w14
        bl spv_store_vreg
        b .op_nx

    .op_st_sh:
        // shared[byte_off=src0(w27)] = val=src1(w14)
        ldr w4, [x21, SpvCtx.shared_w]
        cbz w4, .fail
        stp x14, xzr, [sp, -16]!
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w3, w0
        mov x0, x21
        mov w1, OP_SHIFT_RIGHT_LOGICAL
        mov w2, ID_T_U32
        mov w4, ID_C_2
        bl spv_emit_binop
        str w0, [sp, 8]             // word_idx
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        str w0, [sp, 12]            // val_id
        mov x0, x21
        bl spv_new_id
        mov w17, w0                 // ptr_id
        mov x0, x21
        mov w1, spv.OP_ACCESS_CHAIN
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_WG_U32
        bl spv_w
        mov x0, x21
        mov w1, w17
        bl spv_w
        mov x0, x21
        mov w1, ID_V_SHARED
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_STORE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, w17
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 12]
        bl spv_w
        add sp, sp, 16
        b .op_nx

    .op_bar:
        // OpControlBarrier %Workgroup(2) %Workgroup(2) %Sem(0x108)
        mov x0, x21
        mov w1, SPV_SEM_ACQREL_WG
        bl spv_intern_const
        mov w14, w0
        mov x0, x21
        mov w1, OP_CONTROL_BARRIER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_C_2              // ScopeWorkgroup = 2
        bl spv_w
        mov x0, x21
        mov w1, ID_C_2              // ScopeWorkgroup = 2
        bl spv_w
        mov x0, x21
        mov w1, w14                 // AcquireRelease | WorkgroupMemory
        bl spv_w
        b .op_nx

    .op_atom:
        // dst(w26) = OpAtomicIAdd(buf[imm32(w15)][byte_off=src0(w27)], val=src1(w14))
        stp x14, x15, [sp, -32]!    // [sp,0]=val_vreg, [sp,8]=buf_id
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w3, w0
        mov x0, x21
        mov w1, OP_SHIFT_RIGHT_LOGICAL
        mov w2, ID_T_U32
        mov w4, ID_C_2
        bl spv_emit_binop
        str w0, [sp, 16]            // word_idx
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        str w0, [sp, 20]            // val_id
        mov x0, x21
        mov w1, 1                   // ScopeDevice = 1
        bl spv_intern_const
        str w0, [sp, 24]            // scope_dev_id
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 28]            // ptr_id
        mov x0, x21
        mov w1, spv.OP_ACCESS_CHAIN
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UNI_U32
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]
        add w1, w1, ID_V_BUF0
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        bl spv_new_id
        mov w17, w0                 // old_val_id
        mov x0, x21
        mov w1, OP_ATOMIC_IADD
        mov w2, 7
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w17
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]            // ptr
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]            // ScopeDevice = 1
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0              // Relaxed = 0
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]            // val
        bl spv_w
        add sp, sp, 32
        mov x0, x21
        mov w1, w26
        mov w2, w17
        bl spv_store_vreg

    .op_nx:
        add x25, x25, 1
        b .op_lp

        // ---- 11. SH_OP_END: OpReturn + OpFunctionEnd + Patch Header Bound ----
    .op_end:
        ldr w4, [x21, SpvCtx.cf_depth]
        cbnz w4, .fail              // unclosed if/while at end_shader
        mov x0, x21
        mov w1, spv.OP_RETURN
        mov w2, 1
        bl spv_hdr
        mov x0, x21
        mov w1, spv.OP_FUNCTION_END
        mov w2, 1
        bl spv_hdr
        ldr w4, [x21, SpvCtx.err]
        cbnz w4, .fail

        // Patch SPIR-V header word[3] = next_id (bound)
        ldr x5, [x21, SpvCtx.out_buf]
        ldr w6, [x21, SpvCtx.next_id]
        str w6, [x5, 12]

        // Populate ShaderArtifact
        ldr x7, [x21, SpvCtx.out_words]
        lsl x8, x7, 2               // code_bytes = words * 4
        str x8,  [x20, shir.ShaderArtifact.code_bytes]
        str w7,  [x20, shir.ShaderArtifact.instr_units]     // word count
        str wzr, [x20, shir.ShaderArtifact.full_regs]
        str wzr, [x20, shir.ShaderArtifact.const_vec4s]
        str wzr, [x20, shir.ShaderArtifact.buf_cbase]
        str wzr, [x20, shir.ShaderArtifact.user_cbase]
        str wzr, [x20, shir.ShaderArtifact.flags]
        mov x0, 1
        b .done

    .fail:
        mov x0, 0
    .done:
    end
    ret

end
end
