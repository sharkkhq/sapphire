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
OP_TYPE_IMAGE            = 25
OP_TYPE_SAMPLED_IMAGE    = 27
OP_TYPE_ARRAY            = 28
OP_TYPE_RUNTIME_ARRAY    = 29
OP_IMAGE_SAMPLE_IMPL_LOD = 87
OP_IMAGE_SAMPLE_EXPL_LOD   = 88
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
OP_SELECT                = 169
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
OP_DPDX                  = 207
OP_DPDY                  = 208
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
GLSL_FRACT               = 10
GLSL_SIN                 = 13
GLSL_COS                 = 14
GLSL_EXP2                = 29
GLSL_LOG2                = 30
GLSL_SQRT                = 31
GLSL_INV_SQRT            = 32
GLSL_FMIN                = 37
GLSL_FMA                 = 50
GLSL_PACK_HALF2X16       = 58
GLSL_UNPACK_HALF2X16     = 62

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
ID_T_U32_16    = 15
ID_T_PC_BLK    = 16
ID_PTR_PC_BLK  = 17
ID_PTR_PC_U32  = 18
ID_C_16        = 20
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
// Track 5: Graphics (Vertex & Fragment) fixed SSA IDs (emitted only when stage != 0)
ID_T_FVEC4     = 37
ID_T_FVEC2     = 38
ID_T_GL_PERV   = 39
ID_PTR_OUT_GLP = 40
ID_PTR_OUT_FV4 = 41
ID_PTR_IN_FV4  = 42
ID_T_IMG2D     = 43
ID_T_SAMPIMG   = 44
ID_PTR_UC_SIMG = 45
ID_V_GL_PERV   = 46
ID_V_IN_POS    = 47                 // VS input Location 0
ID_V_IN_COL    = 48                 // VS input Location 1
ID_V_IN_UV     = 49                 // VS input Location 2
ID_V_OUT0      = 50                 // VS Output Location 0 / FS Output Location 0
ID_V_OUT1      = 51                 // VS Output Location 1
ID_V_OUT2      = 52                 // VS Output Location 2
ID_V_VAR0      = 53                 // FS Input Location 0
ID_V_VAR1      = 54                 // FS Input Location 1
ID_V_VAR2      = 55                 // FS Input Location 2
ID_V_TEX0      = 56                 // FS UniformConstant Sampler2D Set 0 Binding 0..3 (56..59)
ID_CONST_BASE  = 60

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
    stage:      u32                 // 0=compute, 1=vertex, 2=fragment
    gfx_in:     u32                 // VS: attr mask (bits 0..2); FS: input vec4 count (0..3)
    gfx_out:    u32                 // VS: output varying vec4 count (0..3); FS: 1
    tex_mask:   u32                 // FS: 4-bit mask of sampled textures t0..t3
    prov:       u64                 // optional shir.ShaderProvSink* (0 if none)
    cur_op:     u32                 // current ShaderIrOp index or SHPROV_NONE
    cur_flags:  u32                 // current SHPROV_FLG_*
end
assert SpvCtx.SIZE == 120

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
    stack_max 16
    stack_net 0
end

contract spv_reg_push
    inputs    x0, x1, x2, x3, x4
    outputs   none
    clobbers  x5, x6, x7, flags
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

contract spv_pack_store_vec4
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x5, flags
    stack_max 128
    stack_net 0
end

contract spv_pass0
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 128
    stack_net 0
end

contract spv_emit_preamble
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x5, flags
    stack_max 128
    stack_net 0
end

contract spirv_lower_shader_ir_prov
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 2560
    stack_net 0
end

contract spirv_lower_shader_ir
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 2560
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
    ldr w3, [x0, SpvCtx.err]
    cbnz w3, .sh_emit
    ldr x3, [x0, SpvCtx.prov]
    cbz x3, .sh_emit
    ldr x4, [x3, shir.ShaderProvSink.recs]
    cbz x4, .sh_emit
    stp x6, x7, [sp, -16]!
    ldr x5, [x3, shir.ShaderProvSink.rec_cnt]
    ldr x6, [x3, shir.ShaderProvSink.rec_cap]
    cmp x5, x6
    b.hs .sh_pdone
    add x4, x4, x5, lsl 4
    ldr x6, [x0, SpvCtx.out_words]
    lsl w6, w6, 2
    str w6, [x4, shir.ShaderProvRec.byte_off]
    lsl w7, w2, 2
    str w7, [x4, shir.ShaderProvRec.byte_len]
    ldr w7, [x0, SpvCtx.cur_op]
    str w7, [x4, shir.ShaderProvRec.ir_op_idx]
    ldr w7, [x0, SpvCtx.cur_flags]
    str w7, [x4, shir.ShaderProvRec.flags]
    add x5, x5, 1
    str x5, [x3, shir.ShaderProvSink.rec_cnt]
.sh_pdone:
    ldp x6, x7, [sp], 16
.sh_emit:
    orr w1, w1, w2, lsl 16
    b spv_w

// spv_reg_push(x0=ShaderProvSink*, w1=start_off, w2=end_off, w3=vreg|(cls<<16)|(flg<<24), w4=hw_reg)
spv_reg_push:
    cbz x0, .sr_ret
    ldr x5, [x0, shir.ShaderProvSink.regs]
    cbz x5, .sr_ret
    ldr x6, [x0, shir.ShaderProvSink.reg_cnt]
    ldr x7, [x0, shir.ShaderProvSink.reg_cap]
    cmp x6, x7
    b.hs .sr_ret
    add x7, x5, x6, lsl 4
    str w1, [x7, shir.ShaderRegRec.start_off]
    str w2, [x7, shir.ShaderRegRec.end_off]
    str w3, [x7, shir.ShaderRegRec.vreg]
    str w4, [x7, shir.ShaderRegRec.hw_reg]
    add x6, x6, 1
    str x6, [x0, shir.ShaderProvSink.reg_cnt]
.sr_ret:
    ret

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
    b.ne .c16
    mov w0, ID_C_2
    ret
.c16:
    cmp w1, 16
    b.ne .c31
    mov w0, ID_C_16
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
// Internal helper: spv_pack_store_vec4(x0=SpvCtx*, w1=vreg_base, w2=dst_ptr_id)
// Loads v[base..base+3], bitcasts each u32 -> f32, constructs vec4, and emits OpStore dst_ptr_id.
spv_pack_store_vec4:
    frame save x30, x19..x23, locals(fids: u32[4]) align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov w22, 0
    .lp:
        cmp w22, 4
        b.hs .pack
        mov x0, x19
        add w1, w20, w22
        bl spv_load_vreg
        mov w2, w0
        mov x0, x19
        mov w1, ID_T_F32
        bl spv_bitcast
        add x3, sp, frame.fids
        str w0, [x3, x22, lsl 2]
        add w22, w22, 1
        b .lp
    .pack:
        mov x0, x19
        bl spv_new_id
        mov w23, w0                 // vec4_id
        mov x0, x19
        mov w1, spv.OP_COMPOSITE_CONSTRUCT
        mov w2, 7
        bl spv_hdr
        mov x0, x19
        mov w1, ID_T_FVEC4
        bl spv_w
        mov x0, x19
        mov w1, w23
        bl spv_w
        mov x0, x19
        ldr w1, [sp, frame.fids + 0]
        bl spv_w
        mov x0, x19
        ldr w1, [sp, frame.fids + 4]
        bl spv_w
        mov x0, x19
        ldr w1, [sp, frame.fids + 8]
        bl spv_w
        mov x0, x19
        ldr w1, [sp, frame.fids + 12]
        bl spv_w
        mov x0, x19
        mov w1, spv.OP_STORE
        mov w2, 3
        bl spv_hdr
        mov x0, x19
        mov w1, w21
        bl spv_w
        mov x0, x19
        mov w1, w23
        bl spv_w
    end
    ret

align 4
// Internal helper: spv_pass0(x0=SpvCtx*, x1=ShaderIr*, w2=num_bufs) -> x0=1 ok / 0 fail
spv_pass0:
    frame save x30, x19..x27 align 16
        mov x21, x0
        mov x19, x1
        mov w24, w2
        ldr x22, [x19, shir.ShaderIr.ops]
        ldr x23, [x19, shir.ShaderIr.count]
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
        cmp w4, shir.SH_OP_FCOS_TURN
        b.hi .p0_fail

        // Track vreg bounds per opcode class
        // For SH_STAGE_VERTEX, record written output varying Locations from dst in [8..19] (never from scratch v20..v31!)
        cmp w4, shir.SH_OP_STORE_U32
        b.eq .p0_store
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
        cmp w4, shir.SH_OP_STORE_SHARED_U32
        b.eq .p0_st_sh
        cmp w4, shir.SH_OP_BARRIER
        b.eq .p0_bar
        cmp w4, shir.SH_OP_SHARED_BYTES
        b.eq .p0_shbytes

        // Remaining ops write `dst` (w5); in VS, track varying outputs v8..v19 -> Location 0..2
        ldr w9, [x21, SpvCtx.stage]
        cmp w9, shir.SH_STAGE_VERTEX
        b.ne .p0_not_vs_dst
        cmp w5, 8
        b.lo .p0_not_vs_dst
        cmp w5, 20
        b.hs .p0_not_vs_dst
        sub w10, w5, 8
        lsr w10, w10, 2
        add w10, w10, 1
        ldr w11, [x21, SpvCtx.gfx_out]
        cmp w10, w11
        csel w10, w10, w11, hi
        str w10, [x21, SpvCtx.gfx_out]
    .p0_not_vs_dst:
        cmp w4, shir.SH_OP_LOAD_U32
        b.eq .p0_load
        cmp w4, shir.SH_OP_MOV_UNIFORM
        b.eq .p0_unif
        cmp w4, shir.SH_OP_MOV_SYS
        b.eq .p0_sys
        cmp w4, shir.SH_OP_LOAD_SHARED_U32
        b.eq .p0_ld_sh
        cmp w4, shir.SH_OP_ATOMIC_ADD_U32
        b.eq .p0_atom
        cmp w4, shir.SH_OP_BARY_F
        b.eq .p0_bary
        cmp w4, shir.SH_OP_SAMPLE_TEX2D
        b.eq .p0_tex2d

        // Standard dst vreg check
        cmp w5, shir.VREG_MAX
        b.hs .p0_fail
        cmp w5, w26
        csel w26, w5, w26, hi

        cmp w4, shir.SH_OP_MOV_IMM
        b.eq .p0_imm
        // src0 is a vreg for all remaining ops
        cmp w6, shir.VREG_MAX
        b.hs .p0_fail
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
        cmp w4, shir.SH_OP_SELECT
        b.eq .p0_ternary
        cmp w4, shir.SH_OP_FNMA
        b.eq .p0_ternary
        cmp w4, shir.SH_OP_FSIN_TURN
        b.hs .p0_trig_turn
        cmp w4, shir.SH_OP_CMP
        b.eq .p0_cmp_op
        cmp w4, shir.SH_OP_FMAMK
        b.hs .p0_fmak
        cmp w4, shir.SH_OP_FADD_IMM
        b.hs .p0_imm
        cmp w4, shir.SH_OP_DDX
        b.hs .p0_ddxy
        cmp w4, shir.SH_OP_F16_LO_TO_F32
        b.hs .p0_f16
        cmp w4, shir.SH_OP_FNEG
        b.hs .p0_u1_chk
        // Binary (ADD/SUB/MUL/AND/OR/XOR/FADD/FSUB/FMUL/FMIN/FMAX/FMA) -> check src1
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, w26
        csel w26, w7, w26, hi
        cmp w4, shir.SH_OP_FMA
        b.ne .p0_nx
    .p0_ternary:
        // FMA / SELECT: check src1 and imm32(src2) vregs!
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, w26
        csel w26, w7, w26, hi
        cmp w8, shir.VREG_MAX
        b.hs .p0_fail
        cmp w8, w26
        csel w26, w8, w26, hi
        b .p0_nx
    .p0_f16:
        // Flag bit 16 of tex_mask so ID_T_FVEC2 is emitted for UnpackHalf2x16 / PackHalf2x16
        ldr w10, [x21, SpvCtx.tex_mask]
        orr w10, w10, 0x10000
        str w10, [x21, SpvCtx.tex_mask]
        cmp w4, shir.SH_OP_PACK_F16
        b.ne .p0_nx
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_fmak:
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_imm
    .p0_trig_turn:
        mov x0, x21
        movi w1, 0x40c90fdb
        bl spv_intern_const
        cbz w0, .p0_fail
        b .p0_nx
    .p0_cmp_op:
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, w26
        csel w26, w7, w26, hi
        and w9, w8, 0xff
        lsr w10, w8, 8
        cmp w9, shir.SH_CMP_COUNT
        b.hs .p0_fail
        cmp w10, shir.SH_CMPTYPE_COUNT
        b.hs .p0_fail
        mov x0, x21
        mov w1, 0
        bl spv_intern_const
        cbz w0, .p0_fail
        mov x0, x21
        mov w1, 1
        bl spv_intern_const
        cbz w0, .p0_fail
        b .p0_nx
    .p0_ddxy:
        ldr w9, [x21, SpvCtx.stage]
        cmp w9, shir.SH_STAGE_FRAGMENT
        b.ne .p0_fail
        b .p0_nx
    .p0_u1_chk:
        // FNEG..F32_TO_S32 (24..33) are unary (src0 already checked)
        b .p0_nx
    .p0_store:
        cmp w5, w24                 // dst = buf_id < num_bufs
        b.hs .p0_fail
        cmp w6, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_load:
        cmp w5, shir.VREG_MAX
        b.hs .p0_fail
        cmp w6, w24                 // src0 = buf_id < num_bufs
        b.hs .p0_fail
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w5, w26
        csel w26, w5, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_unif:
        cmp w5, shir.VREG_MAX
        b.hs .p0_fail
        cmp w6, shir.UNIF_MAX
        b.hs .p0_fail
        cmp w5, w26
        csel w26, w5, w26, hi
        add w9, w6, 1
        ldr w10, [x21, SpvCtx.uses_unif]
        cmp w9, w10
        csel w9, w9, w10, hi
        str w9, [x21, SpvCtx.uses_unif]
        mov x0, x21
        mov w1, w6                  // intern uniform slot index 0..15
        bl spv_intern_const
        cbz w0, .p0_fail
        b .p0_nx
    .p0_sys:
        cmp w5, shir.VREG_MAX
        b.hs .p0_fail
        cmp w5, w26
        csel w26, w5, w26, hi
        ldr w9, [x21, SpvCtx.stage]
        cbnz w9, .p0_sys_vs
        cmp w6, shir.SH_SYS_COMPUTE_COUNT
        b.hs .p0_fail
        b .p0_nx
    .p0_sys_vs:
        cmp w9, shir.SH_STAGE_VERTEX
        b.ne .p0_fail
        cmp w6, shir.SH_SYS_IN_POS_X
        b.lo .p0_fail
        cmp w6, shir.SH_SYS_COUNT
        b.hs .p0_fail
        sub w10, w6, shir.SH_SYS_IN_POS_X
        lsr w10, w10, 2             // 0=in_pos, 1=in_col, 2=in_uv
        mov w11, 1
        lsl w11, w11, w10
        ldr w12, [x21, SpvCtx.gfx_in]
        orr w12, w12, w11
        str w12, [x21, SpvCtx.gfx_in]
        b .p0_nx
    .p0_cmp:
        cmp w6, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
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
        cbz w0, .p0_fail
        b .p0_nx
    .p0_ld_sh:
        ldr w9, [x21, SpvCtx.stage]
        cbnz w9, .p0_fail
        cmp w5, shir.VREG_MAX
        b.hs .p0_fail
        cmp w6, shir.VREG_MAX
        b.hs .p0_fail
        cmp w5, w26
        csel w26, w5, w26, hi
        cmp w6, w26
        csel w26, w6, w26, hi
        b .p0_nx
    .p0_st_sh:
        ldr w9, [x21, SpvCtx.stage]
        cbnz w9, .p0_fail
        cmp w6, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        b .p0_nx
    .p0_bar:
        ldr w9, [x21, SpvCtx.stage]
        cbnz w9, .p0_fail
        mov x0, x21
        mov w1, SPV_SEM_ACQREL_WG
        bl spv_intern_const
        cbz w0, .p0_fail
        b .p0_nx
    .p0_atom:
        cmp w5, shir.VREG_MAX
        b.hs .p0_fail
        cmp w6, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w8, w24                 // imm32 = buf_id < num_bufs
        b.hs .p0_fail
        cmp w5, w26
        csel w26, w5, w26, hi
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        mov x0, x21
        mov w1, 1                   // ScopeDevice = 1
        bl spv_intern_const
        cbz w0, .p0_fail
        b .p0_nx
    .p0_shbytes:
        ldr w9, [x21, SpvCtx.stage]
        cbnz w9, .p0_fail
        cbz w8, .p0_nx
        tst w8, 3
        b.ne .p0_fail
        cmp w8, shir.SH_MAX_SHARED_BYTES
        b.hi .p0_fail
        lsr w8, w8, 2               // word count
        ldr w9, [x21, SpvCtx.shared_w]
        cmp w8, w9
        csel w8, w8, w9, hi
        str w8, [x21, SpvCtx.shared_w]
        mov x0, x21
        mov w1, w8
        bl spv_intern_const
        cbz w0, .p0_fail
        b .p0_nx
    .p0_bary:
        ldr w9, [x21, SpvCtx.stage]
        cmp w9, shir.SH_STAGE_FRAGMENT
        b.ne .p0_fail
        tst w27, 2                  // reject any bary() after bary_last() (parity with ir3)
        b.ne .p0_fail
        cmp w5, shir.VREG_MAX
        b.hs .p0_fail
        cmp w6, 12                  // up to 3 vec4 varying locations (slots 0..11)
        b.hs .p0_fail
        cbz w8, .p0_bary_no_ei
        orr w27, w27, 2
    .p0_bary_no_ei:
        cmp w5, w26
        csel w26, w5, w26, hi
        lsr w10, w6, 2
        add w10, w10, 1             // required input vec4 locations (1..3)
        ldr w11, [x21, SpvCtx.gfx_in]
        cmp w10, w11
        csel w10, w10, w11, hi
        str w10, [x21, SpvCtx.gfx_in]
        b .p0_nx
    .p0_tex2d:
        ldr w9, [x21, SpvCtx.stage]
        cbz w9, .p0_fail            // vertex or fragment stage allowed
        cmp w5, shir.VREG_MAX - 3
        b.hs .p0_fail
        cmp w6, shir.VREG_MAX
        b.hs .p0_fail
        cmp w7, shir.VREG_MAX
        b.hs .p0_fail
        cmp w8, shir.TEX_MAX
        b.hs .p0_fail
        add w10, w5, 3
        cmp w10, w26
        csel w26, w10, w26, hi
        cmp w6, w26
        csel w26, w6, w26, hi
        cmp w7, w26
        csel w26, w7, w26, hi
        mov w10, 1
        lsl w10, w10, w8
        ldr w11, [x21, SpvCtx.tex_mask]
        orr w11, w11, w10
        str w11, [x21, SpvCtx.tex_mask]
        b .p0_nx
    .p0_end:
        orr w27, w27, 1
        b .p0_done
    .p0_nx:
        add x25, x25, 1
        b .p0_lp
    .p0_done:
        tst w27, 1
        b.eq .p0_fail               // shader must terminate with SH_OP_END
        // Ensure VS/FS allocate all epilogue output vregs using exact tracked gfx_out
        ldr w9, [x21, SpvCtx.stage]
        cmp w9, shir.SH_STAGE_VERTEX
        b.ne .p0_chk_fs
        ldr w10, [x21, SpvCtx.gfx_out]
        lsl w11, w10, 2
        add w11, w11, 7             // 7 (pos only), 11 (1 var), 15 (2 vars), 19 (3 vars)
        cmp w26, w11
        csel w26, w11, w26, lo
        b .p0_set_max
    .p0_chk_fs:
        cmp w9, shir.SH_STAGE_FRAGMENT
        b.ne .p0_set_max
        mov w10, 1
        str w10, [x21, SpvCtx.gfx_out]
        cmp w26, 3                  // FS outputs out_color = v0..v3
        mov w11, 3
        csel w26, w11, w26, lo
    .p0_set_max:
        str w26, [x21, SpvCtx.max_vreg]

        mov x0, 1
        b .p0_ret
    .p0_fail:
        mov x0, 0
    .p0_ret:
    end
    ret

align 4
// Internal helper: spv_emit_preamble(x0=SpvCtx*, x1=ShaderIr*, w2=num_bufs)
// Emits SPIR-V 1.0 header, capabilities, entry point, execution mode, decorations, types, constants, and globals.
spv_emit_preamble:
    frame save x30, x19..x27 align 16
        mov x21, x0
        mov x19, x1
        mov w24, w2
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

        // ---- 5. OpEntryPoint & 6. OpExecutionMode (stage-aware: Compute / Vertex / Fragment) ----
        ldr w25, [x21, SpvCtx.stage]
        cbnz w25, .ep_gfx

        // Compute: OpEntryPoint GLCompute %main "main" %25 %26 %27 (8 words)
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
        mov w1, 0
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

        // OpExecutionMode %main LocalSize lx ly lz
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
        b .dec_stage

    .ep_gfx:
        cmp w25, shir.SH_STAGE_VERTEX
        b.ne .ep_fs
        // Vertex: count interface vars = 1 (gl_PerVertex) + popcount(gfx_in[0..2]) + gfx_out
        ldr w26, [x21, SpvCtx.gfx_in]
        ldr w27, [x21, SpvCtx.gfx_out]
        add w2, w27, 6              // 5 fixed words + gl_PerVertex + gfx_out
        tst w26, 1
        cinc w2, w2, ne
        tst w26, 2
        cinc w2, w2, ne
        tst w26, 4
        cinc w2, w2, ne
        mov x0, x21
        mov w1, spv.OP_ENTRY_POINT
        bl spv_hdr
        mov x0, x21
        mov w1, spv.SPV_EXEC_VERTEX
        bl spv_w
        mov x0, x21
        ldr w1, [x21, SpvCtx.main_id]
        bl spv_w
        mov x0, x21
        movi w1, 0x6e69616d
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, ID_V_GL_PERV
        bl spv_w
        tst w26, 1
        b.eq .ep_v1
        mov x0, x21
        mov w1, ID_V_IN_POS
        bl spv_w
    .ep_v1:
        tst w26, 2
        b.eq .ep_v2
        mov x0, x21
        mov w1, ID_V_IN_COL
        bl spv_w
    .ep_v2:
        tst w26, 4
        b.eq .ep_vo
        mov x0, x21
        mov w1, ID_V_IN_UV
        bl spv_w
    .ep_vo:
        mov w26, 0
    .ep_vo_lp:
        cmp w26, w27
        b.hs .dec_stage
        mov x0, x21
        add w1, w26, ID_V_OUT0
        bl spv_w
        add w26, w26, 1
        b .ep_vo_lp

    .ep_fs:
        // Fragment: interface vars = 1 (OUT0) + gfx_in (VAR0..N-1)
        ldr w26, [x21, SpvCtx.gfx_in]
        add w2, w26, 6
        mov x0, x21
        mov w1, spv.OP_ENTRY_POINT
        bl spv_hdr
        mov x0, x21
        mov w1, spv.SPV_EXEC_FRAGMENT
        bl spv_w
        mov x0, x21
        ldr w1, [x21, SpvCtx.main_id]
        bl spv_w
        mov x0, x21
        movi w1, 0x6e69616d
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, ID_V_OUT0
        bl spv_w
        mov w27, 0
    .ep_fi_lp:
        cmp w27, w26
        b.hs .ep_fs_mode
        mov x0, x21
        add w1, w27, ID_V_VAR0
        bl spv_w
        add w27, w27, 1
        b .ep_fi_lp
    .ep_fs_mode:
        mov x0, x21
        mov w1, spv.OP_EXECUTION_MODE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        ldr w1, [x21, SpvCtx.main_id]
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_MODE_ORIGIN_UPPER_LEFT
        bl spv_w

        // ---- 7. Annotations ----
    .dec_stage:
        ldr w25, [x21, SpvCtx.stage]
        cbnz w25, .dec_gfx
        // Compute: BuiltIn LocalInvocationId (27), WorkgroupId (26), GlobalInvocationId (28)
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
        b .dec_ssbo

    .dec_gfx:
        cmp w25, shir.SH_STAGE_VERTEX
        b.ne .dec_fs
        // Vertex: Block on ID_T_GL_PERV, MemberDecorate 0 BuiltIn Position, Locations on inputs & outputs
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_GL_PERV
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_BLOCK
        bl spv_w
        mov x0, x21
        mov w1, spv.OP_MEMBER_DECORATE
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_GL_PERV
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_BUILTIN
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_BUILTIN_POSITION
        bl spv_w
        ldr w26, [x21, SpvCtx.gfx_in]
        mov w27, 0
    .dec_vi_lp:
        cmp w27, 3
        b.hs .dec_vo
        mov w4, 1
        lsl w4, w4, w27
        tst w26, w4
        b.eq .dec_vi_nx
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        add w1, w27, ID_V_IN_POS
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_LOCATION
        bl spv_w
        mov x0, x21
        mov w1, w27
        bl spv_w
    .dec_vi_nx:
        add w27, w27, 1
        b .dec_vi_lp
    .dec_vo:
        ldr w26, [x21, SpvCtx.gfx_out]
        mov w27, 0
    .dec_vo_lp:
        cmp w27, w26
        b.hs .dec_ftex
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        add w1, w27, ID_V_OUT0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_LOCATION
        bl spv_w
        mov x0, x21
        mov w1, w27
        bl spv_w
        add w27, w27, 1
        b .dec_vo_lp

    .dec_fs:
        // Fragment: OUT0 Location 0, VAR0..N-1 Locations 0..N-1, TEX0..3 DescriptorSet 0 Binding 0..3
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_V_OUT0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_LOCATION
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        ldr w26, [x21, SpvCtx.gfx_in]
        mov w27, 0
    .dec_fi_lp:
        cmp w27, w26
        b.hs .dec_ftex
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        add w1, w27, ID_V_VAR0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_DEC_LOCATION
        bl spv_w
        mov x0, x21
        mov w1, w27
        bl spv_w
        add w27, w27, 1
        b .dec_fi_lp
    .dec_ftex:
        ldr w26, [x21, SpvCtx.tex_mask]
        mov w27, 0
    .dec_ft_lp:
        cmp w27, shir.TEX_MAX
        b.hs .dec_ssbo
        mov w4, 1
        lsl w4, w4, w27
        tst w26, w4
        b.eq .dec_ft_nx
        mov x0, x21
        mov w1, spv.OP_DECORATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        add w1, w27, ID_V_TEX0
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
        add w1, w27, ID_V_TEX0
        bl spv_w
        mov x0, x21
        mov w1, SPV_DEC_BINDING
        bl spv_w
        mov x0, x21
        add w1, w27, shir.BUF_MAX   // Binding 4..7 (disjoint from SSBO Binding 0..3!)
        bl spv_w
    .dec_ft_nx:
        add w27, w27, 1
        b .dec_ft_lp

        // SSBO decorations (if num_bufs > 0)
    .dec_ssbo:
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
        mov w1, ID_T_U32_16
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

        // Built-in constants %20=16, %21=0, %22=2, %23=31, %24=1.0f (before OpTypeArray!)
        mov x0, x21
        mov w1, spv.OP_CONSTANT
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_16
        bl spv_w
        mov x0, x21
        ldr w2, [x21, SpvCtx.uses_unif]
        cmp w2, 16
        mov w1, 16
        mov w2, shir.UNIF_MAX
        csel w1, w2, w1, hi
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
        cbz w4, .t_gfx
        mov x0, x21
        mov w1, OP_TYPE_ARRAY
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32_16
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, ID_C_16
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_STRUCT
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_PC_BLK
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32_16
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

    .t_gfx:
        // Emit graphics types (vec4, vec2, gl_PerVertex, pointers, sampler2D) when stage != 0
        ldr w25, [x21, SpvCtx.stage]
        cbz w25, .emit_cvals
        mov x0, x21
        mov w1, spv.OP_TYPE_VECTOR
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC4
        bl spv_w
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, 4
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_OUT_FV4
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_OUTPUT
        bl spv_w
        mov x0, x21
        mov w1, ID_T_FVEC4
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_IN_FV4
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_INPUT
        bl spv_w
        mov x0, x21
        mov w1, ID_T_FVEC4
        bl spv_w

        cmp w25, shir.SH_STAGE_VERTEX
        b.ne .t_fs_tex
        mov x0, x21
        mov w1, spv.OP_TYPE_STRUCT
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_GL_PERV
        bl spv_w
        mov x0, x21
        mov w1, ID_T_FVEC4
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_OUT_GLP
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_OUTPUT
        bl spv_w
        mov x0, x21
        mov w1, ID_T_GL_PERV
        bl spv_w

    .t_fs_tex:
        ldr w4, [x21, SpvCtx.tex_mask]
        tst w4, 0xf
        b.eq .emit_cvals
        mov x0, x21
        mov w1, spv.OP_TYPE_VECTOR
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC2
        bl spv_w
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, 2
        bl spv_w

        // OpTypeImage %ID_T_IMG2D %f32 2D(1) depth=0 arrayed=0 ms=0 sampled=1 Unknown(0) (9 words)
        mov x0, x21
        mov w1, OP_TYPE_IMAGE
        mov w2, 9
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_IMG2D
        bl spv_w
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, 1                   // Dim 2D
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, 0
        bl spv_w
        mov x0, x21
        mov w1, 1                   // Sampled = 1
        bl spv_w
        mov x0, x21
        mov w1, 0                   // ImageFormat Unknown
        bl spv_w

        mov x0, x21
        mov w1, OP_TYPE_SAMPLED_IMAGE
        mov w2, 3
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_SAMPIMG
        bl spv_w
        mov x0, x21
        mov w1, ID_T_IMG2D
        bl spv_w

        mov x0, x21
        mov w1, spv.OP_TYPE_POINTER
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UC_SIMG
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_UNIFORM_CONSTANT
        bl spv_w
        mov x0, x21
        mov w1, ID_T_SAMPIMG
        bl spv_w

        // Emit Pass-0 deduplicated u32 OpConstants at IDs ID_CONST_BASE..
    .emit_cvals:
        // If f16 ops are used and ID_T_FVEC2 was not already emitted by VS/FS textures, emit %vec2 now!
        ldr w4, [x21, SpvCtx.tex_mask]
        tst w4, 0x10000
        b.eq .emit_cvals_go
        ldr w5, [x21, SpvCtx.stage]
        cbz w5, .emit_fvec2_only
        tst w4, 0xf
        b.ne .emit_cvals_go
    .emit_fvec2_only:
        mov x0, x21
        mov w1, spv.OP_TYPE_VECTOR
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC2
        bl spv_w
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, 2
        bl spv_w
    .emit_cvals_go:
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
        ldr w25, [x21, SpvCtx.stage]
        cbnz w25, .gv_gfx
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
        b .gv_pc

    .gv_gfx:
        cmp w25, shir.SH_STAGE_VERTEX
        b.ne .gv_fs
        // Vertex globals: gl_PerVertex + active inputs + active outputs
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_OUT_GLP
        bl spv_w
        mov x0, x21
        mov w1, ID_V_GL_PERV
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_OUTPUT
        bl spv_w
        ldr w26, [x21, SpvCtx.gfx_in]
        mov w27, 0
    .gv_vi_lp:
        cmp w27, 3
        b.hs .gv_vo
        mov w4, 1
        lsl w4, w4, w27
        tst w26, w4
        b.eq .gv_vi_nx
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_IN_FV4
        bl spv_w
        mov x0, x21
        add w1, w27, ID_V_IN_POS
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_INPUT
        bl spv_w
    .gv_vi_nx:
        add w27, w27, 1
        b .gv_vi_lp
    .gv_vo:
        ldr w26, [x21, SpvCtx.gfx_out]
        mov w27, 0
    .gv_vo_lp:
        cmp w27, w26
        b.hs .gv_ftex
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_OUT_FV4
        bl spv_w
        mov x0, x21
        add w1, w27, ID_V_OUT0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_OUTPUT
        bl spv_w
        add w27, w27, 1
        b .gv_vo_lp

    .gv_fs:
        // Fragment globals: OUT0 + VAR0..N-1 + sampled textures TEX0..3
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_OUT_FV4
        bl spv_w
        mov x0, x21
        mov w1, ID_V_OUT0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_OUTPUT
        bl spv_w
        ldr w26, [x21, SpvCtx.gfx_in]
        mov w27, 0
    .gv_fi_lp:
        cmp w27, w26
        b.hs .gv_ftex
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_IN_FV4
        bl spv_w
        mov x0, x21
        add w1, w27, ID_V_VAR0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_INPUT
        bl spv_w
        add w27, w27, 1
        b .gv_fi_lp
    .gv_ftex:
        ldr w26, [x21, SpvCtx.tex_mask]
        mov w27, 0
    .gv_ft_lp:
        cmp w27, shir.TEX_MAX
        b.hs .gv_pc
        mov w4, 1
        lsl w4, w4, w27
        tst w26, w4
        b.eq .gv_ft_nx
        mov x0, x21
        mov w1, spv.OP_VARIABLE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_UC_SIMG
        bl spv_w
        mov x0, x21
        add w1, w27, ID_V_TEX0
        bl spv_w
        mov x0, x21
        mov w1, spv.SPV_SC_UNIFORM_CONSTANT
        bl spv_w
    .gv_ft_nx:
        add w27, w27, 1
        b .gv_ft_lp

    .gv_pc:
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
        b.hs .pre_done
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

    .pre_done:
    end
    ret

align 4
// spirv_lower_shader_ir(x0=ShaderIr*, x1=u32* out_words, x2=out_cap_words, x3=ShaderArtifact* out_art) -> x0=1 ok / 0 fail
spirv_lower_shader_ir:
    mov x4, 0
    // fall through into spirv_lower_shader_ir_prov

// spirv_lower_shader_ir_prov(x0=ShaderIr*, x1=u32* out_words, x2=out_cap_words, x3=ShaderArtifact* out_art, x4=ShaderProvSink*_or_0) -> x0=1/0
spirv_lower_shader_ir_prov:
    frame save x30, x19..x27, locals(ctx: SpvCtx, cvals: u32[SPV_MAX_CONSTS], cfstk: SpvCfEntry[shir.SH_CF_MAX_DEPTH]) align 16
        cbz x0, .fail
        cbz x1, .fail
        cbz x3, .fail
        cmp x2, 64
        b.lo .fail
        mov x19, x0                 // ShaderIr*
        mov x20, x3                 // ShaderArtifact*
        add x21, sp, frame.ctx      // SpvCtx*
        str x4, [x21, SpvCtx.prov]
        mov w9, shir.SHPROV_NONE
        str w9, [x21, SpvCtx.cur_op]
        mov w9, shir.SHPROV_FLG_GENERATED
        str w9, [x21, SpvCtx.cur_flags]

        // Validate ShaderIr stage, buffer count, and (for compute) workgroup local size
        ldr x22, [x19, shir.ShaderIr.ops]
        ldr x23, [x19, shir.ShaderIr.count]
        cbz x22, .fail
        cbz x23, .fail
        ldr w24, [x19, shir.ShaderIr.num_bufs]
        lsr w4, w24, 8              // stage (0=compute, 1=vertex, 2=fragment); rejects nonzero [31:16]
        cmp w4, shir.SH_STAGE_COUNT
        b.hs .fail
        str w4, [x21, SpvCtx.stage]
        and w24, w24, 0xff          // num_bufs
        cmp w24, shir.BUF_MAX
        b.hi .fail
        cbnz w4, .init_ctx          // vertex/fragment do not use local_x/y/z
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

    .init_ctx:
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
        str wzr, [x21, SpvCtx.gfx_in]
        str wzr, [x21, SpvCtx.gfx_out]
        str wzr, [x21, SpvCtx.tex_mask]

        mov x0, x21
        mov x1, x19
        mov w2, w24
        bl spv_pass0
        cbz x0, .fail
        ldr w26, [x21, SpvCtx.max_vreg]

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

        // Record 20-byte SPIR-V header (bytes 0..20) as GENERATED if prov sink active
        ldr x9, [x21, SpvCtx.prov]
        cbz x9, .emit_pre
        ldr x10, [x9, shir.ShaderProvSink.recs]
        cbz x10, .emit_pre
        ldr x11, [x9, shir.ShaderProvSink.rec_cnt]
        ldr x12, [x9, shir.ShaderProvSink.rec_cap]
        cmp x11, x12
        b.hs .emit_pre
        add x10, x10, x11, lsl 4
        str wzr, [x10, shir.ShaderProvRec.byte_off]
        mov w12, 20
        str w12, [x10, shir.ShaderProvRec.byte_len]
        mov w12, shir.SHPROV_NONE
        str w12, [x10, shir.ShaderProvRec.ir_op_idx]
        mov w12, shir.SHPROV_FLG_GENERATED
        str w12, [x10, shir.ShaderProvRec.flags]
        add x11, x11, 1
        str x11, [x9, shir.ShaderProvSink.rec_cnt]
    .emit_pre:
        mov x0, x21
        mov x1, x19
        mov w2, w24
        bl spv_emit_preamble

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

        // Update provenance cursor for this IR op
        str w25, [x21, SpvCtx.cur_op]
        mov w10, 0
        cmp w4, shir.SH_OP_IF
        b.lo .spv_p_bar
        cmp w4, shir.SH_OP_WHILE_END
        b.hi .spv_p_bar
        mov w10, shir.SHPROV_FLG_CONTROL_FLOW
        b .spv_p_set
    .spv_p_bar:
        cmp w4, shir.SH_OP_BARRIER
        b.ne .spv_p_set
        mov w10, shir.SHPROV_FLG_HAZARD_SYNC
    .spv_p_set:
        str w10, [x21, SpvCtx.cur_flags]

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
        cmp w4, shir.SH_OP_BARY_F
        b.eq .op_bary
        cmp w4, shir.SH_OP_SAMPLE_TEX2D
        b.eq .op_tex2d
        cmp w4, shir.SH_OP_FSIN
        b.eq .op_fsin
        cmp w4, shir.SH_OP_FCOS
        b.eq .op_fcos
        cmp w4, shir.SH_OP_FEXP2
        b.eq .op_fexp2
        cmp w4, shir.SH_OP_FLOG2
        b.eq .op_flog2
        cmp w4, shir.SH_OP_FFRACT
        b.eq .op_ffract
        cmp w4, shir.SH_OP_SELECT
        b.eq .op_select
        cmp w4, shir.SH_OP_F16_LO_TO_F32
        b.eq .op_f16_lo
        cmp w4, shir.SH_OP_F16_HI_TO_F32
        b.eq .op_f16_hi
        cmp w4, shir.SH_OP_PACK_F16
        b.eq .op_pack_f16
        cmp w4, shir.SH_OP_DDX
        b.eq .op_ddx
        cmp w4, shir.SH_OP_DDY
        b.eq .op_ddy
        cmp w4, shir.SH_OP_CMP
        b.eq .op_cmp
        cmp w4, shir.SH_OP_FADD_IMM
        b.eq .op_fadd_imm
        cmp w4, shir.SH_OP_FSUB_IMM
        b.eq .op_fsub_imm
        cmp w4, shir.SH_OP_FMUL_IMM
        b.eq .op_fmul_imm
        cmp w4, shir.SH_OP_FMIN_IMM
        b.eq .op_fmin_imm
        cmp w4, shir.SH_OP_FMAX_IMM
        b.eq .op_fmax_imm
        cmp w4, shir.SH_OP_FRSUB_IMM
        b.eq .op_frsub_imm
        cmp w4, shir.SH_OP_FMAMK
        b.eq .op_fmamk
        cmp w4, shir.SH_OP_FMAAK
        b.eq .op_fmaak
        cmp w4, shir.SH_OP_FNMA
        b.eq .op_fnma
        cmp w4, shir.SH_OP_FSIN_TURN
        b.eq .op_fsin_turn
        cmp w4, shir.SH_OP_FCOS_TURN
        b.eq .op_fcos_turn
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
        // Compute: 0..2=LOCAL_ID, 3..5=WG_ID, 6..8=GLOBAL_ID
        // Vertex:  9..12=IN_POS(Loc0), 13..16=IN_COL(Loc1), 17..20=IN_UV(Loc2)
        cmp w27, shir.SH_SYS_IN_POS_X
        b.hs .sys_vs_attr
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

    .sys_vs_attr:
        sub w14, w27, shir.SH_SYS_IN_POS_X
        and w15, w14, 3             // component 0..3
        lsr w14, w14, 2
        add w14, w14, ID_V_IN_POS   // ID_V_IN_POS / IN_COL / IN_UV
    .load_fv4_comp:
        // Load %vec4 from var w14, extract f32 lane w15, bitcast to u32, store into vreg w26
        stp x14, x15, [sp, -16]!
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 12]            // vec_id
        mov x0, x21
        mov w1, spv.OP_LOAD
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC4
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 12]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_w
        mov x0, x21
        bl spv_new_id
        mov w17, w0                 // f32_id
        mov x0, x21
        mov w1, spv.OP_COMPOSITE_EXTRACT
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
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
        mov w1, ID_T_U32
        mov w2, w17
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_bary:
        // dst(w26) = bary.f(vpc_slot=src0(w27)) -> Input Location (slot>>2), comp (slot&3)
        and w15, w27, 3
        lsr w14, w27, 2
        add w14, w14, ID_V_VAR0
        b .load_fv4_comp

    .op_tex2d:
        // (dst..dst+3) = sample2d(tex=imm32(w15), u=src0(w27), v=src1(w14))
        stp x14, x15, [sp, -32]!    // [sp,0]=v_vreg, [sp,8]=tex_idx
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 16]            // u_f32
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 20]            // v_f32
        // %uv = OpCompositeConstruct %vec2 %u %v
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 24]            // uv_id
        mov x0, x21
        mov w1, spv.OP_COMPOSITE_CONSTRUCT
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC2
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        // %img = OpLoad %ID_T_SAMPIMG %ID_V_TEX{idx}
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 28]            // img_id
        mov x0, x21
        mov w1, spv.OP_LOAD
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_SAMPIMG
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]
        add w1, w1, ID_V_TEX0
        bl spv_w
        // FS: OpImageSampleImplicitLod %vec4 %img %uv (5 words)
        // VS: OpImageSampleExplicitLod %vec4 %img %uv Lod(2) %f0 (7 words)
        ldr w14, [x21, SpvCtx.stage]
        cmp w14, shir.SH_STAGE_VERTEX
        b.eq .tex_expl_lod
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 16]            // rgba_vec4_id
        mov x0, x21
        mov w1, OP_IMAGE_SAMPLE_IMPL_LOD
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC4
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        b .tex_unp_init
    .tex_expl_lod:
        mov x0, x21
        mov w1, ID_T_F32
        mov w2, ID_C_0
        bl spv_bitcast
        str w0, [sp, 20]            // lod_f0_id
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 16]            // rgba_vec4_id
        mov x0, x21
        mov w1, OP_IMAGE_SAMPLE_EXPL_LOD
        mov w2, 7
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC4
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        mov x0, x21
        mov w1, 2                   // ImageOperands: Lod = 0x2
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
    .tex_unp_init:
        // Unpack 4 components into v[dst+0..3]
        str wzr, [sp, 20]           // lane = 0..3
    .tex_unp:
        ldr w14, [sp, 20]
        cmp w14, 4
        b.hs .tex_done
        mov x0, x21
        bl spv_new_id
        mov w17, w0
        mov x0, x21
        mov w1, spv.OP_COMPOSITE_EXTRACT
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, w17
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        mov x0, x21
        mov w1, ID_T_U32
        mov w2, w17
        bl spv_bitcast
        mov w2, w0
        ldr w14, [sp, 20]
        mov x0, x21
        add w1, w26, w14
        bl spv_store_vreg
        ldr w14, [sp, 20]
        add w14, w14, 1
        str w14, [sp, 20]
        b .tex_unp
    .tex_done:
        add sp, sp, 32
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
    .op_fsin:   mov w16, GLSL_SIN
                b .do_f32_g1
    .op_fcos:   mov w16, GLSL_COS
                b .do_f32_g1
    .op_fsin_turn:
        mov w16, GLSL_SIN
        b .do_trig_turn
    .op_fcos_turn:
        mov w16, GLSL_COS
    .do_trig_turn:
        // dst = sin/cos(src0 * 2*pi)
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w14, w0
        mov x0, x21
        movi w1, 0x40c90fdb         // 2*pi
        bl spv_intern_const
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w4, w0
        mov x0, x21
        mov w1, spv.OP_FMUL
        mov w2, ID_T_F32
        mov w3, w14
        bl spv_emit_binop
        mov w14, w0
        mov x0, x21
        bl spv_new_id
        mov w15, w0
        mov x0, x21
        mov w1, spv.OP_EXT_INST
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        mov w1, w15
        bl spv_w
        mov x0, x21
        mov w1, ID_EXT_GLSL
        bl spv_w
        mov x0, x21
        mov w1, w16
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
    .op_fnma:
        // dst = src2 - src0 * src1 -> OpFNegate(a) then GLSL_FMA(-a, b, c)
        stp x14, x15, [sp, -32]!    // [sp,0]=b_vreg, [sp,8]=c_vreg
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
        str w0, [sp, 16]            // neg_a_f32
        mov x0, x21
        mov w1, OP_FNEGATE
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        mov w1, w14
        bl spv_w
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
    .op_fexp2:  mov w16, GLSL_EXP2
                b .do_f32_g1
    .op_flog2:  mov w16, GLSL_LOG2
                b .do_f32_g1
    .op_ffract: mov w16, GLSL_FRACT
                b .do_f32_g1
    .op_select:
        // dst = (src0 != 0) ? src1 : imm32(src2)
        // Load cond(w27), true_val(w14), false_val(w15)
        stp x14, x15, [sp, -32]!    // [sp,0]=t_vreg, [sp,8]=f_vreg
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        str w0, [sp, 16]            // c_id
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        str w0, [sp, 20]            // t_id
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_load_vreg
        str w0, [sp, 24]            // f_id
        // %b = OpINotEqual %bool %c %ID_C_0
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 28]            // b_id
        mov x0, x21
        mov w1, OP_INOT_EQUAL
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_BOOL
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0
        bl spv_w
        // %res = OpSelect %u32 %b %t %f (6 words)
        mov x0, x21
        bl spv_new_id
        mov w16, w0
        mov x0, x21
        mov w1, OP_SELECT
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w16
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 28]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        add sp, sp, 32
        mov x0, x21
        mov w1, w26
        mov w2, w16
        bl spv_store_vreg
        b .op_nx

    .op_f16_lo:
        mov w16, 0
        b .do_unpack_f16
    .op_f16_hi:
        mov w16, 1
    .do_unpack_f16:
        stp x16, xzr, [sp, -32]!    // [sp,0]=lane(0 or 1)
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        str w0, [sp, 16]            // src_u32
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 20]            // v2_id
        // %v2 = OpExtInst %ID_T_FVEC2 %ID_EXT_GLSL UnpackHalf2x16 %src_u32 (6 words)
        mov x0, x21
        mov w1, spv.OP_EXT_INST
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC2
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        mov x0, x21
        mov w1, ID_EXT_GLSL
        bl spv_w
        mov x0, x21
        mov w1, GLSL_UNPACK_HALF2X16
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        // %f = OpCompositeExtract %ID_T_F32 %v2 lane (5 words)
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 24]            // f_id
        mov x0, x21
        mov w1, spv.OP_COMPOSITE_EXTRACT
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_w
        ldr w2, [sp, 24]
        add sp, sp, 32
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_pack_f16:
        stp x14, xzr, [sp, -32]!    // [sp,0]=hi_vreg
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 16]            // lo_f32
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 20]            // hi_f32
        // %v2 = OpCompositeConstruct %ID_T_FVEC2 %lo_f32 %hi_f32 (5 words)
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 24]            // v2_id
        mov x0, x21
        mov w1, spv.OP_COMPOSITE_CONSTRUCT
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_FVEC2
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        // %u = OpExtInst %ID_T_U32 %ID_EXT_GLSL PackHalf2x16 %v2 (6 words)
        mov x0, x21
        bl spv_new_id
        mov w16, w0
        mov x0, x21
        mov w1, spv.OP_EXT_INST
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        mov w1, w16
        bl spv_w
        mov x0, x21
        mov w1, ID_EXT_GLSL
        bl spv_w
        mov x0, x21
        mov w1, GLSL_PACK_HALF2X16
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 24]
        bl spv_w
        add sp, sp, 32
        mov x0, x21
        mov w1, w26
        mov w2, w16
        bl spv_store_vreg
        b .op_nx

    .op_ddx:
        mov w16, OP_DPDX
        b .do_ddxy_spv
    .op_ddy:
        mov w16, OP_DPDY
    .do_ddxy_spv:
        stp x16, xzr, [sp, -32]!    // [sp,0]=op
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 16]            // src_f32
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 20]            // res_f32
        mov x0, x21
        ldr w1, [sp, 0]
        mov w2, 4
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 20]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_w
        ldr w2, [sp, 20]
        add sp, sp, 32
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_cmp:
        sub sp, sp, 32
        mov x0, x21
        mov w1, w27
        mov w2, w14
        mov w3, w15
        bl spv_emit_cmp
        cbz w0, .op_cmp_fail
        str w0, [sp, 0]             // bool_id
        mov x0, x21
        mov w1, 1
        bl spv_intern_const
        str w0, [sp, 4]             // id_1
        mov x0, x21
        mov w1, 0
        bl spv_intern_const
        str w0, [sp, 8]             // id_0
        mov x0, x21
        bl spv_new_id
        str w0, [sp, 12]            // res_id
        // %res = OpSelect %ID_T_U32 %bool %1 %0 (6 words)
        mov x0, x21
        mov w1, OP_SELECT
        mov w2, 6
        bl spv_hdr
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 12]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 4]
        bl spv_w
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_w
        ldr w2, [sp, 12]
        add sp, sp, 32
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx
    .op_cmp_fail:
        add sp, sp, 32
        b .fail

    .op_fadd_imm:
        mov w16, spv.OP_FADD
        b .do_fimm_bin
    .op_fsub_imm:
        mov w16, spv.OP_FSUB
        b .do_fimm_bin
    .op_fmul_imm:
        mov w16, spv.OP_FMUL
    .do_fimm_bin:
        stp x16, x15, [sp, -32]!    // [sp,0]=op, [sp,8]=imm32
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 16]            // a_f32
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_intern_const
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w4, w0                  // b_f32
        mov x0, x21
        ldr w1, [sp, 0]
        mov w2, ID_T_F32
        ldr w3, [sp, 16]
        bl spv_emit_binop
        add sp, sp, 32
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_fmin_imm:
        mov w16, GLSL_FMIN
        b .do_fimm_g2
    .op_fmax_imm:
        mov w16, spv.GLSL_FMAX
    .do_fimm_g2:
        stp x16, x15, [sp, -32]!    // [sp,0]=glsl_op, [sp,8]=imm32
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 16]
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_intern_const
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w3, w0                  // b_f32
        mov x0, x21
        ldr w1, [sp, 0]
        ldr w2, [sp, 16]            // a_f32
        bl spv_emit_glsl2
        add sp, sp, 32
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_frsub_imm:
        stp x15, xzr, [sp, -32]!    // [sp,0]=imm32
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 16]            // vA_f32
        mov x0, x21
        ldr w1, [sp, 0]
        bl spv_intern_const
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        mov w3, w0                  // imm_f32 (lhs)
        mov x0, x21
        mov w1, spv.OP_FSUB
        mov w2, ID_T_F32
        ldr w4, [sp, 16]            // vA_f32 (rhs)
        bl spv_emit_binop
        add sp, sp, 32
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

    .op_fmamk:
        mov w16, 0                  // 0 = vA*K + vC
        b .do_spv_fmak
    .op_fmaak:
        mov w16, 1                  // 1 = vA*vB + K
    .do_spv_fmak:
        stp x16, x15, [sp, -48]!    // [sp,0]=kind, [sp,8]=imm32
        str w14, [sp, 16]           // src1 vreg
        mov x0, x21
        mov w1, w27
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 20]            // a_f32
        mov x0, x21
        ldr w1, [sp, 16]
        bl spv_load_vreg
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 24]            // s1_f32
        mov x0, x21
        ldr w1, [sp, 8]
        bl spv_intern_const
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_F32
        bl spv_bitcast
        str w0, [sp, 28]            // k_f32
        ldr w16, [sp, 0]
        cbnz w16, .spv_fmaak_go
        // fmamk: prod = a_f32 * k_f32; res = prod + s1_f32
        mov x0, x21
        mov w1, spv.OP_FMUL
        mov w2, ID_T_F32
        ldr w3, [sp, 20]
        ldr w4, [sp, 28]
        bl spv_emit_binop
        mov w3, w0
        mov x0, x21
        mov w1, spv.OP_FADD
        mov w2, ID_T_F32
        ldr w4, [sp, 24]
        bl spv_emit_binop
        b .spv_fmak_st
    .spv_fmaak_go:
        // fmaak: prod = a_f32 * s1_f32; res = prod + k_f32
        mov x0, x21
        mov w1, spv.OP_FMUL
        mov w2, ID_T_F32
        ldr w3, [sp, 20]
        ldr w4, [sp, 24]
        bl spv_emit_binop
        mov w3, w0
        mov x0, x21
        mov w1, spv.OP_FADD
        mov w2, ID_T_F32
        ldr w4, [sp, 28]
        bl spv_emit_binop
    .spv_fmak_st:
        add sp, sp, 48
        mov w2, w0
        mov x0, x21
        mov w1, ID_T_U32
        bl spv_bitcast
        mov w2, w0
        mov x0, x21
        mov w1, w26
        bl spv_store_vreg
        b .op_nx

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

        // ---- 11. SH_OP_END: Stage Epilogue + OpReturn + OpFunctionEnd + Patch Header Bound ----
    .op_end:
        ldr w4, [x21, SpvCtx.cf_depth]
        cbnz w4, .fail              // unclosed if/while at end_shader
        ldr w25, [x21, SpvCtx.stage]
        cmp w25, shir.SH_STAGE_VERTEX
        b.ne .end_chk_fs
        // Vertex epilogue: gl_PerVertex.gl_Position = vec4(v4..v7), OUT{k} = vec4(v[8+4k..11+4k])
        mov x0, x21
        bl spv_new_id
        mov w26, w0                 // pos_ptr_id
        mov x0, x21
        mov w1, spv.OP_ACCESS_CHAIN
        mov w2, 5
        bl spv_hdr
        mov x0, x21
        mov w1, ID_PTR_OUT_FV4
        bl spv_w
        mov x0, x21
        mov w1, w26
        bl spv_w
        mov x0, x21
        mov w1, ID_V_GL_PERV
        bl spv_w
        mov x0, x21
        mov w1, ID_C_0
        bl spv_w
        mov x0, x21
        mov w1, 4
        mov w2, w26
        bl spv_pack_store_vec4
        ldr w26, [x21, SpvCtx.gfx_out]
        mov w27, 0
    .end_vo_lp:
        cmp w27, w26
        b.hs .end_ret
        mov x0, x21
        lsl w1, w27, 2
        add w1, w1, 8
        add w2, w27, ID_V_OUT0
        bl spv_pack_store_vec4
        add w27, w27, 1
        b .end_vo_lp
    .end_chk_fs:
        cmp w25, shir.SH_STAGE_FRAGMENT
        b.ne .end_ret
        // Fragment epilogue: Location 0 out_color = vec4(v0..v3)
        mov x0, x21
        mov w1, 0
        mov w2, ID_V_OUT0
        bl spv_pack_store_vec4
    .end_ret:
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

        // Emit SPIR-V vreg -> OpVariable SSA ID allocation records if prov sink active
        ldr x9, [x21, SpvCtx.prov]
        cbz x9, .spv_ok
        ldr w10, [x21, SpvCtx.max_vreg]
        ldr w11, [x21, SpvCtx.vreg_base]
        mov w12, 0
    .spv_rv_lp:
        cmp w12, w10
        b.hi .spv_ok
        mov x0, x9
        mov w1, 20
        mov w2, w8
        mov w3, w12
        orr w3, w3, shir.SHREG_CLS_SPV_VAR << 16
        add w4, w11, w12
        bl spv_reg_push
        add w12, w12, 1
        b .spv_rv_lp

    .spv_ok:
        mov x0, 1
        b .done

    .fail:
        mov x0, 0
    .done:
    end
    ret

end
end
