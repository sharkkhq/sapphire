// Kyogre Standard Library — Layer 1: Composable SPIR-V 1.0 Binary Emitter (AArch64)
// Zero OS or Vulkan dependencies (composes only with std/gfx/spirv.asm).
// Emits 0 bytes on import. Writes spec-compliant SPIR-V 1.0 binary modules directly
// into caller-supplied u32[] buffers — zero glslc/shaderc required!

if_arch aarch64

import "spirv.asm" as spv

// Composable SPIR-V stream writer state (24 bytes, caller-owned)
struct SpvWriter
    buf:   u64      // base pointer to u32[] output buffer
    words: u64      // current word count emitted
    bound: u64      // highest SSA ID + 1
end
assert SpvWriter.SIZE == 24

contract spv_init
    inputs x0, x1
    outputs x0
    clobbers x2, x3
    stack_max 0
    stack_net 0
end

contract spv_finish
    inputs x0, x1
    outputs x0
    clobbers x2
    stack_max 0
    stack_net 0
end

contract spv_push
    inputs x0, x1
    clobbers x2, x3
    stack_max 0
    stack_net 0
end

contract spv_op1
    inputs x0, x1
    clobbers x1, x2, x3
    stack_max 0
    stack_net 0
end

contract spv_op2
    inputs x0, x1, x2
    clobbers x1, x9..x11
    stack_max 0
    stack_net 0
end

contract spv_op3
    inputs x0, x1, x2, x3
    clobbers x1, x9..x11
    stack_max 0
    stack_net 0
end

contract spv_op4
    inputs x0, x1, x2, x3, x4
    clobbers x1, x9..x11
    stack_max 0
    stack_net 0
end

contract spv_op5
    inputs x0, x1, x2, x3, x4, x5
    clobbers x1, x9..x11
    stack_max 0
    stack_net 0
end

contract spv_op6
    inputs x0, x1, x2, x3, x4, x5, x6
    clobbers x1, x9..x11
    stack_max 0
    stack_net 0
end

contract spv_op7
    inputs x0, x1, x2, x3, x4, x5, x6, x7
    clobbers x1, x9..x11
    stack_max 0
    stack_net 0
end

contract spv_op8
    inputs x0, x1, x2, x3, x4, x5, x6, x7
    clobbers x1, x9..x12
    stack_max 0
    stack_net 0
end

contract spv_ext_glsl
    inputs x0, x1
    clobbers x2, x9..x11
    stack_max 0
    stack_net 0
end

contract spv_emit_lit_mesh_vs
    inputs x0
    outputs x0
    clobbers x1..x12, x30
    stack_max 80
    stack_net 0
end

contract spv_emit_lit_mesh_fs
    inputs x0
    outputs x0
    clobbers x1..x12, x30, flags
    stack_max 96
    stack_net 0
end

region text, align=16

// ---- Composable Low-Level SPIR-V Primitives ----

// spv_init(x0 = SpvWriter*, x1 = out_u32_buf) — writes 5-word SPIR-V 1.0 header
align 4
spv_init:
    str x1, [x0, SpvWriter.buf]
    mov x2, 5
    str x2, [x0, SpvWriter.words]
    mov x2, 1
    str x2, [x0, SpvWriter.bound]
    movz w3, (spv.SPV_MAGIC & 0xFFFF)
    movk w3, ((spv.SPV_MAGIC >> 16) & 0xFFFF), lsl 16
    str w3, [x1, 0]
    movz w3, ((spv.SPV_VERSION_1_0 >> 16) & 0xFFFF), lsl 16
    str w3, [x1, 4]
    movz w3, (spv.SPV_GEN_KYOGRE & 0xFFFF)
    movk w3, ((spv.SPV_GEN_KYOGRE >> 16) & 0xFFFF), lsl 16
    str w3, [x1, 8]
    str wzr, [x1, 12]           // ID bound patched by spv_finish
    str wzr, [x1, 16]           // schema = 0
    ret

// spv_finish(x0 = SpvWriter*, x1 = max_id_plus_1) -> x0 = total byte length
align 4
spv_finish:
    ldr x2, [x0, SpvWriter.buf]
    str w1, [x2, 12]
    ldr x0, [x0, SpvWriter.words]
    lsl x0, x0, 2
    ret

// spv_push(x0 = SpvWriter*, w1 = word)
align 4
spv_push:
    ldr x2, [x0, SpvWriter.buf]
    ldr x3, [x0, SpvWriter.words]
    str w1, [x2, x3, lsl 2]
    add x3, x3, 1
    str x3, [x0, SpvWriter.words]
    ret

// spv_op1(x0 = w, w1 = op)
align 4
spv_op1:
    movk w1, 1, lsl 16
    b spv_push

// spv_op2(x0 = w, w1 = op, w2 = a0)
align 4
spv_op2:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    movk w1, 2, lsl 16
    add x11, x9, x10, lsl 2
    str w1, [x11, 0]
    str w2, [x11, 4]
    add x10, x10, 2
    str x10, [x0, SpvWriter.words]
    ret

// spv_op3(x0 = w, w1 = op, w2 = a0, w3 = a1)
align 4
spv_op3:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    movk w1, 3, lsl 16
    add x11, x9, x10, lsl 2
    str w1, [x11, 0]
    str w2, [x11, 4]
    str w3, [x11, 8]
    add x10, x10, 3
    str x10, [x0, SpvWriter.words]
    ret

// spv_op4(x0 = w, w1 = op, w2 = a0, w3 = a1, w4 = a2)
align 4
spv_op4:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    movk w1, 4, lsl 16
    add x11, x9, x10, lsl 2
    str w1, [x11, 0]
    str w2, [x11, 4]
    str w3, [x11, 8]
    str w4, [x11, 12]
    add x10, x10, 4
    str x10, [x0, SpvWriter.words]
    ret

// spv_op5(x0 = w, w1 = op, w2 = a0, w3 = a1, w4 = a2, w5 = a3)
align 4
spv_op5:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    movk w1, 5, lsl 16
    add x11, x9, x10, lsl 2
    str w1, [x11, 0]
    str w2, [x11, 4]
    str w3, [x11, 8]
    str w4, [x11, 12]
    str w5, [x11, 16]
    add x10, x10, 5
    str x10, [x0, SpvWriter.words]
    ret

// spv_op6(x0 = w, w1 = op, w2 = a0, w3 = a1, w4 = a2, w5 = a3, w6 = a4)
align 4
spv_op6:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    movk w1, 6, lsl 16
    add x11, x9, x10, lsl 2
    str w1, [x11, 0]
    str w2, [x11, 4]
    str w3, [x11, 8]
    str w4, [x11, 12]
    str w5, [x11, 16]
    str w6, [x11, 20]
    add x10, x10, 6
    str x10, [x0, SpvWriter.words]
    ret

// spv_op7(x0 = w, w1 = op, w2 = a0, w3 = a1, w4 = a2, w5 = a3, w6 = a4, w7 = a5)
align 4
spv_op7:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    movk w1, 7, lsl 16
    add x11, x9, x10, lsl 2
    str w1, [x11, 0]
    str w2, [x11, 4]
    str w3, [x11, 8]
    str w4, [x11, 12]
    str w5, [x11, 16]
    str w6, [x11, 20]
    str w7, [x11, 24]
    add x10, x10, 7
    str x10, [x0, SpvWriter.words]
    ret

// spv_op8(x0 = w, w1 = op, w2 = a0, w3 = a1, w4 = a2, w5 = a3, w6 = a4, w7 = a5, [sp] = a6)
align 4
spv_op8:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    movk w1, 8, lsl 16
    add x11, x9, x10, lsl 2
    str w1, [x11, 0]
    str w2, [x11, 4]
    str w3, [x11, 8]
    str w4, [x11, 12]
    str w5, [x11, 16]
    str w6, [x11, 20]
    str w7, [x11, 24]
    ldr w12, [sp]
    str w12, [x11, 28]
    add x10, x10, 8
    str x10, [x0, SpvWriter.words]
    ret

// spv_ext_glsl(x0 = w, w1 = ext_id) — emits OpExtInstImport %ext_id "GLSL.std.450" (6 words)
align 4
spv_ext_glsl:
    ldr x9, [x0, SpvWriter.buf]
    ldr x10, [x0, SpvWriter.words]
    add x11, x9, x10, lsl 2
    movz w2, (spv.OP_EXT_INST_IMPORT & 0xFFFF)
    movk w2, 6, lsl 16          // 6 words: op, id, "GLSL", ".std", ".450", "\0\0\0\0"
    str w2, [x11, 0]
    str w1, [x11, 4]
    // "GLSL" = 0x4C534C47
    movz w2, 0x4C47
    movk w2, 0x4C53, lsl 16
    str w2, [x11, 8]
    // ".std" = 0x6474732E
    movz w2, 0x732E
    movk w2, 0x6474, lsl 16
    str w2, [x11, 12]
    // ".450" = 0x3035342E
    movz w2, 0x342E
    movk w2, 0x3035, lsl 16
    str w2, [x11, 16]
    // "\0\0\0\0"
    str wzr, [x11, 20]
    add x10, x10, 6
    str x10, [x0, SpvWriter.words]
    ret

// ============================================================================
// Composed Shader 1: Lit 3D Mesh Vertex Shader (SPIR-V 1.0)
//   Inputs:  loc 0 vec3 pos, loc 1 vec3 nrm, loc 2 vec3 col
//   PushCst: { mat4 mvp @ 0, mat4 model @ 64 } (ColMajor, MatrixStride 16)
//   Outputs: BuiltIn Position, loc 0 vec3 wn, loc 1 vec3 wp, loc 2 vec3 col
// ============================================================================
// spv_emit_lit_mesh_vs(x0 = out_u32_buf) -> x0 = byte_size
align 4
spv_emit_lit_mesh_vs:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    mov x29, sp

    add x19, sp, 32             // SpvWriter at [sp, 32..55]
    mov x1, x0
    mov x0, x19
    bl spv_init

    // ---- Preamble ----
    // OpCapability Shader
    mov x0, x19
    mov w1, spv.OP_CAPABILITY
    mov w2, spv.SPV_CAP_SHADER
    bl spv_op2

    // %1 = OpExtInstImport "GLSL.std.450"
    mov x0, x19
    mov w1, 1
    bl spv_ext_glsl

    // OpMemoryModel Logical GLSL450
    mov x0, x19
    mov w1, spv.OP_MEMORY_MODEL
    mov w2, spv.SPV_ADDR_LOGICAL
    mov w3, spv.SPV_MEM_GLSL450
    bl spv_op3

    // OpEntryPoint Vertex %2 "main" %20 %21 %22 %23 %24 %25 %26 (12 words)
    // "main\0" = 2 words: "main" (0x6E69616D), 0x00000000
    mov x0, x19
    movz w1, (spv.OP_ENTRY_POINT & 0xFFFF)
    movk w1, 12, lsl 16
    bl spv_push
    mov x0, x19
    mov w1, spv.SPV_EXEC_VERTEX
    bl spv_push
    mov x0, x19
    mov w1, 2                   // %2 = main
    bl spv_push
    mov x0, x19
    movz w1, 0x616D
    movk w1, 0x6E69, lsl 16     // "main"
    bl spv_push
    mov x0, x19
    mov w1, 0                   // "\0\0\0\0"
    bl spv_push
    mov x0, x19
    mov w1, 20                  // in_pos
    bl spv_push
    mov x0, x19
    mov w1, 21                  // in_nrm
    bl spv_push
    mov x0, x19
    mov w1, 22                  // in_col
    bl spv_push
    mov x0, x19
    mov w1, 23                  // out_pos (BuiltIn Position)
    bl spv_push
    mov x0, x19
    mov w1, 24                  // out_wn
    bl spv_push
    mov x0, x19
    mov w1, 25                  // out_wp
    bl spv_push
    mov x0, x19
    mov w1, 26                  // out_col
    bl spv_push

    // ---- Decorations ----
    // Input locations: %20=loc0, %21=loc1, %22=loc2
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 20
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 0
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 21
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 1
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 22
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 2
    bl spv_op4
    // Output BuiltIn Position (%23) & locations (%24=loc0, %25=loc1, %26=loc2)
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 23
    mov w3, spv.SPV_DEC_BUILTIN
    mov w4, spv.SPV_BUILTIN_POSITION
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 24
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 0
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 25
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 1
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 26
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 2
    bl spv_op4
    // PushConstant struct %12: Block, member 0 ColMajor MatrixStride 16 Offset 0, member 1 Offset 64
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 12
    mov w3, spv.SPV_DEC_BLOCK
    bl spv_op3
    mov x0, x19
    mov w1, spv.OP_MEMBER_DECORATE
    mov w2, 12
    mov w3, 0
    mov w4, spv.SPV_DEC_COL_MAJOR
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_MEMBER_DECORATE
    mov w2, 12
    mov w3, 0
    mov w4, spv.SPV_DEC_MATRIX_STRIDE
    mov w5, 16
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_MEMBER_DECORATE
    mov w2, 12
    mov w3, 0
    mov w4, spv.SPV_DEC_OFFSET
    mov w5, 0
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_MEMBER_DECORATE
    mov w2, 12
    mov w3, 1
    mov w4, spv.SPV_DEC_COL_MAJOR
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_MEMBER_DECORATE
    mov w2, 12
    mov w3, 1
    mov w4, spv.SPV_DEC_MATRIX_STRIDE
    mov w5, 16
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_MEMBER_DECORATE
    mov w2, 12
    mov w3, 1
    mov w4, spv.SPV_DEC_OFFSET
    mov w5, 64
    bl spv_op5

    // ---- Types & Constants ----
    // %3 = void, %4 = fn()->void, %5 = f32, %6 = i32, %7 = vec3, %8 = vec4, %9 = mat4
    mov x0, x19
    mov w1, spv.OP_TYPE_VOID
    mov w2, 3
    bl spv_op2
    mov x0, x19
    mov w1, spv.OP_TYPE_FUNCTION
    mov w2, 4
    mov w3, 3
    bl spv_op3
    mov x0, x19
    mov w1, spv.OP_TYPE_FLOAT
    mov w2, 5
    mov w3, 32
    bl spv_op3
    mov x0, x19
    mov w1, spv.OP_TYPE_INT
    mov w2, 6
    mov w3, 32
    mov w4, 1                   // signed
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_VECTOR
    mov w2, 7
    mov w3, 5
    mov w4, 3
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_VECTOR
    mov w2, 8
    mov w3, 5
    mov w4, 4
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_MATRIX
    mov w2, 9
    mov w3, 8
    mov w4, 4
    bl spv_op4

    // Pointer types: %10=ptr<Input,vec3>, %11=ptr<Output,vec3>, %12=struct{mat4,mat4}
    // %13=ptr<PushConstant,struct>, %14=ptr<PushConstant,mat4>, %15=ptr<Output,vec4>
    mov x0, x19
    mov w1, spv.OP_TYPE_POINTER
    mov w2, 10
    mov w3, spv.SPV_SC_INPUT
    mov w4, 7
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_POINTER
    mov w2, 11
    mov w3, spv.SPV_SC_OUTPUT
    mov w4, 7
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_STRUCT
    mov w2, 12
    mov w3, 9
    mov w4, 9
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_POINTER
    mov w2, 13
    mov w3, spv.SPV_SC_PUSH_CONSTANT
    mov w4, 12
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_POINTER
    mov w2, 14
    mov w3, spv.SPV_SC_PUSH_CONSTANT
    mov w4, 9
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_POINTER
    mov w2, 15
    mov w3, spv.SPV_SC_OUTPUT
    mov w4, 8
    bl spv_op4

    // Constants: %16 = i32 0, %17 = i32 1, %18 = f32 0.0, %19 = f32 1.0
    mov x0, x19
    mov w1, spv.OP_CONSTANT
    mov w2, 6
    mov w3, 16
    mov w4, 0
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_CONSTANT
    mov w2, 6
    mov w3, 17
    mov w4, 1
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_CONSTANT
    mov w2, 5
    mov w3, 18
    mov w4, 0                   // 0.0f
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_CONSTANT
    mov w2, 5
    mov w3, 19
    movz w4, 0x3F80, lsl 16     // 1.0f
    bl spv_op4

    // ---- Interface & PushConstant Variables ----
    // %20=in_pos, %21=in_nrm, %22=in_col, %23=out_pos, %24=out_wn, %25=out_wp, %26=out_col, %27=pc
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 10
    mov w3, 20
    mov w4, spv.SPV_SC_INPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 10
    mov w3, 21
    mov w4, spv.SPV_SC_INPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 10
    mov w3, 22
    mov w4, spv.SPV_SC_INPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 15
    mov w3, 23
    mov w4, spv.SPV_SC_OUTPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 11
    mov w3, 24
    mov w4, spv.SPV_SC_OUTPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 11
    mov w3, 25
    mov w4, spv.SPV_SC_OUTPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 11
    mov w3, 26
    mov w4, spv.SPV_SC_OUTPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 13
    mov w3, 27
    mov w4, spv.SPV_SC_PUSH_CONSTANT
    bl spv_op4

    // ---- Function main (%2) ----
    mov x0, x19
    mov w1, spv.OP_FUNCTION
    mov w2, 3                   // void
    mov w3, 2                   // %2
    mov w4, spv.SPV_FC_NONE
    mov w5, 4                   // fn type
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_LABEL
    mov w2, 30
    bl spv_op2

    // %31 = load in_pos, %32 = load in_nrm, %33 = load in_col
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 7
    mov w3, 31
    mov w4, 20
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 7
    mov w3, 32
    mov w4, 21
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 7
    mov w3, 33
    mov w4, 22
    bl spv_op4

    // %34 = vec4(pos, 1.0)
    mov x0, x19
    mov w1, spv.OP_COMPOSITE_CONSTRUCT
    mov w2, 8
    mov w3, 34
    mov w4, 31
    mov w5, 19
    bl spv_op5
    // %35 = vec4(nrm, 0.0)
    mov x0, x19
    mov w1, spv.OP_COMPOSITE_CONSTRUCT
    mov w2, 8
    mov w3, 35
    mov w4, 32
    mov w5, 18
    bl spv_op5

    // %36 = &pc.mvp, %37 = load mvp
    mov x0, x19
    mov w1, spv.OP_ACCESS_CHAIN
    mov w2, 14
    mov w3, 36
    mov w4, 27
    mov w5, 16
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 9
    mov w3, 37
    mov w4, 36
    bl spv_op4
    // %38 = mvp * vec4(pos, 1.0); store out_pos = %38
    mov x0, x19
    mov w1, spv.OP_MATRIX_TIMES_VECTOR
    mov w2, 8
    mov w3, 38
    mov w4, 37
    mov w5, 34
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_STORE
    mov w2, 23
    mov w3, 38
    bl spv_op3

    // %39 = &pc.model, %40 = load model
    mov x0, x19
    mov w1, spv.OP_ACCESS_CHAIN
    mov w2, 14
    mov w3, 39
    mov w4, 27
    mov w5, 17
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 9
    mov w3, 40
    mov w4, 39
    bl spv_op4

    // %41 = model * vec4(nrm, 0.0); %42 = %41.xyz; %43 = normalize(%42); store out_wn
    mov x0, x19
    mov w1, spv.OP_MATRIX_TIMES_VECTOR
    mov w2, 8
    mov w3, 41
    mov w4, 40
    mov w5, 35
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_VECTOR_SHUFFLE
    mov w2, 7
    mov w3, 42
    mov w4, 41
    mov w5, 41
    mov w6, 0
    mov w7, 1
    mov w9, 2
    str x9, [sp, -16]!
    bl spv_op8
    add sp, sp, 16
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 43
    mov w4, 1                   // GLSL.std.450
    mov w5, spv.GLSL_NORMALIZE
    mov w6, 42
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_STORE
    mov w2, 24
    mov w3, 43
    bl spv_op3

    // %44 = model * vec4(pos, 1.0); %45 = %44.xyz; store out_wp
    mov x0, x19
    mov w1, spv.OP_MATRIX_TIMES_VECTOR
    mov w2, 8
    mov w3, 44
    mov w4, 40
    mov w5, 34
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_VECTOR_SHUFFLE
    mov w2, 7
    mov w3, 45
    mov w4, 44
    mov w5, 44
    mov w6, 0
    mov w7, 1
    mov w9, 2
    str x9, [sp, -16]!
    bl spv_op8
    add sp, sp, 16
    mov x0, x19
    mov w1, spv.OP_STORE
    mov w2, 25
    mov w3, 45
    bl spv_op3

    // store out_col = in_col
    mov x0, x19
    mov w1, spv.OP_STORE
    mov w2, 26
    mov w3, 33
    bl spv_op3

    // OpReturn + OpFunctionEnd
    mov x0, x19
    mov w1, spv.OP_RETURN
    bl spv_op1
    mov x0, x19
    mov w1, spv.OP_FUNCTION_END
    bl spv_op1

    mov x0, x19
    mov w1, 48                  // ID bound
    bl spv_finish

    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ============================================================================
// Composed Shader 2: Blinn-Phong + Fresnel Rim + Gamma Fragment Shader (SPIR-V 1.0)
//   Inputs:  loc 0 vec3 wn, loc 1 vec3 wp, loc 2 vec3 col
//   Output:  loc 0 vec4 out_rgba
// ============================================================================
// spv_emit_lit_mesh_fs(x0 = out_u32_buf) -> x0 = byte_size
align 4
spv_emit_lit_mesh_fs:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x29, sp

    add x19, sp, 48             // SpvWriter at [sp, 48..71]
    mov x1, x0
    mov x0, x19
    bl spv_init

    // Preamble
    mov x0, x19
    mov w1, spv.OP_CAPABILITY
    mov w2, spv.SPV_CAP_SHADER
    bl spv_op2
    mov x0, x19
    mov w1, 1
    bl spv_ext_glsl
    mov x0, x19
    mov w1, spv.OP_MEMORY_MODEL
    mov w2, spv.SPV_ADDR_LOGICAL
    mov w3, spv.SPV_MEM_GLSL450
    bl spv_op3

    // OpEntryPoint Fragment %2 "main" %20 %21 %22 %23 (9 words)
    mov x0, x19
    movz w1, (spv.OP_ENTRY_POINT & 0xFFFF)
    movk w1, 9, lsl 16
    bl spv_push
    mov x0, x19
    mov w1, spv.SPV_EXEC_FRAGMENT
    bl spv_push
    mov x0, x19
    mov w1, 2
    bl spv_push
    mov x0, x19
    movz w1, 0x616D
    movk w1, 0x6E69, lsl 16
    bl spv_push
    mov x0, x19
    mov w1, 0
    bl spv_push
    mov x0, x19
    mov w1, 20
    bl spv_push
    mov x0, x19
    mov w1, 21
    bl spv_push
    mov x0, x19
    mov w1, 22
    bl spv_push
    mov x0, x19
    mov w1, 23
    bl spv_push

    // OpExecutionMode %2 OriginUpperLeft
    mov x0, x19
    mov w1, spv.OP_EXECUTION_MODE
    mov w2, 2
    mov w3, spv.SPV_MODE_ORIGIN_UPPER_LEFT
    bl spv_op3

    // Decorations: %20=loc0, %21=loc1, %22=loc2, %23=loc0
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 20
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 0
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 21
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 1
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 22
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 2
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_DECORATE
    mov w2, 23
    mov w3, spv.SPV_DEC_LOCATION
    mov w4, 0
    bl spv_op4

    // Types: %3=void, %4=fn, %5=f32, %7=vec3, %8=vec4, %10=ptr<In,vec3>, %11=ptr<Out,vec4>
    mov x0, x19
    mov w1, spv.OP_TYPE_VOID
    mov w2, 3
    bl spv_op2
    mov x0, x19
    mov w1, spv.OP_TYPE_FUNCTION
    mov w2, 4
    mov w3, 3
    bl spv_op3
    mov x0, x19
    mov w1, spv.OP_TYPE_FLOAT
    mov w2, 5
    mov w3, 32
    bl spv_op3
    mov x0, x19
    mov w1, spv.OP_TYPE_VECTOR
    mov w2, 7
    mov w3, 5
    mov w4, 3
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_VECTOR
    mov w2, 8
    mov w3, 5
    mov w4, 4
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_POINTER
    mov w2, 10
    mov w3, spv.SPV_SC_INPUT
    mov w4, 7
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_TYPE_POINTER
    mov w2, 11
    mov w3, spv.SPV_SC_OUTPUT
    mov w4, 8
    bl spv_op4

    // Emit float scalar constants from table (IDs 30..48)
    adr x20, fs_f32_tbl
    mov w21, 30                 // start ID
.fs_cl_lp:
    cmp w21, 49
    b.ge .fs_cvec
    ldr w4, [x20], 4
    mov x0, x19
    mov w1, spv.OP_CONSTANT
    mov w2, 5
    mov w3, w21
    bl spv_op4
    add w21, w21, 1
    b .fs_cl_lp

    // Vector constants (IDs 50..57):
    // %50 = cam_eye (0.0, 1.4, 4.2)          -> (%30, %32, %33)
    // %51 = L1_raw  (0.65, 0.80, 0.70)       -> (%34, %35, %36)
    // %52 = L2_raw  (-0.75, -0.25, 0.55)     -> (%37, %38, %39)
    // %53 = spec_col (1.0, 0.96, 0.90)       -> (%31, %45, %46)
    // %54 = rim_col  (0.35, 0.65, 1.0)       -> (%47, %34, %31)
    // %55 = vec3(0.0)                        -> (%30, %30, %30)
    // %56 = vec3(1.0)                        -> (%31, %31, %31)
    // %57 = vec3(1/2.2)                      -> (%48, %48, %48)
.fs_cvec:
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 50
    mov w4, 30
    mov w5, 32
    mov w6, 33
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 51
    mov w4, 34
    mov w5, 35
    mov w6, 36
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 52
    mov w4, 37
    mov w5, 38
    mov w6, 39
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 53
    mov w4, 31
    mov w5, 45
    mov w6, 46
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 54
    mov w4, 47
    mov w5, 34
    mov w6, 31
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 55
    mov w4, 30
    mov w5, 30
    mov w6, 30
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 56
    mov w4, 31
    mov w5, 31
    mov w6, 31
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_CONSTANT_COMPOSITE
    mov w2, 7
    mov w3, 57
    mov w4, 48
    mov w5, 48
    mov w6, 48
    bl spv_op6

    // Variables: %20=in_wn, %21=in_wp, %22=in_col, %23=out_rgba
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 10
    mov w3, 20
    mov w4, spv.SPV_SC_INPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 10
    mov w3, 21
    mov w4, spv.SPV_SC_INPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 10
    mov w3, 22
    mov w4, spv.SPV_SC_INPUT
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_VARIABLE
    mov w2, 11
    mov w3, 23
    mov w4, spv.SPV_SC_OUTPUT
    bl spv_op4

    // ---- Function main (%2) ----
    mov x0, x19
    mov w1, spv.OP_FUNCTION
    mov w2, 3
    mov w3, 2
    mov w4, spv.SPV_FC_NONE
    mov w5, 4
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_LABEL
    mov w2, 60
    bl spv_op2

    // %61 = load wn, %62 = load wp, %63 = load col
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 7
    mov w3, 61
    mov w4, 20
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 7
    mov w3, 62
    mov w4, 21
    bl spv_op4
    mov x0, x19
    mov w1, spv.OP_LOAD
    mov w2, 7
    mov w3, 63
    mov w4, 22
    bl spv_op4

    // %64 = N = normalize(%61)
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 64
    mov w4, 1
    mov w5, spv.GLSL_NORMALIZE
    mov w6, 61
    bl spv_op6
    // %65 = cam_eye - wp; %66 = V = normalize(%65)
    mov x0, x19
    mov w1, spv.OP_FSUB
    mov w2, 7
    mov w3, 65
    mov w4, 50
    mov w5, 62
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 66
    mov w4, 1
    mov w5, spv.GLSL_NORMALIZE
    mov w6, 65
    bl spv_op6
    // %67 = L1 = normalize(%51); %68 = L2 = normalize(%52)
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 67
    mov w4, 1
    mov w5, spv.GLSL_NORMALIZE
    mov w6, 51
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 68
    mov w4, 1
    mov w5, spv.GLSL_NORMALIZE
    mov w6, 52
    bl spv_op6

    // %69 = dot(N, L1); %70 = d1 = max(%69, 0.0)
    mov x0, x19
    mov w1, spv.OP_DOT
    mov w2, 5
    mov w3, 69
    mov w4, 64
    mov w5, 67
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 5
    mov w3, 70
    mov w4, 1
    mov w5, spv.GLSL_FMAX
    mov w6, 69
    mov w7, 30
    bl spv_op7

    // %71 = dot(N, L2); %72 = d2 = max(%71, 0.0)
    mov x0, x19
    mov w1, spv.OP_DOT
    mov w2, 5
    mov w3, 71
    mov w4, 64
    mov w5, 68
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 5
    mov w3, 72
    mov w4, 1
    mov w5, spv.GLSL_FMAX
    mov w6, 71
    mov w7, 30
    bl spv_op7

    // Diffuse lighting term: lit = 0.14(%40) + 0.82(%41)*d1 + 0.26(%42)*d2
    // %73 = 0.82 * d1, %74 = 0.26 * d2, %75 = 0.14 + %73, %76 = %75 + %74
    // %77 = col * %76
    mov x0, x19
    mov w1, spv.OP_FMUL
    mov w2, 5
    mov w3, 73
    mov w4, 41
    mov w5, 70
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_FMUL
    mov w2, 5
    mov w3, 74
    mov w4, 42
    mov w5, 72
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_FADD
    mov w2, 5
    mov w3, 75
    mov w4, 40
    mov w5, 73
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_FADD
    mov w2, 5
    mov w3, 76
    mov w4, 75
    mov w5, 74
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_VECTOR_TIMES_SCALAR
    mov w2, 7
    mov w3, 77
    mov w4, 63
    mov w5, 76
    bl spv_op5

    // Specular: H = normalize(L1 + V) (%78, %79); ndh = max(dot(N, H), 0) (%80, %81)
    // spec = pow(ndh, 48.0(%43)) * 0.72(%44) (%82, %83); spec_rgb = spec_col(%53) * spec (%84)
    mov x0, x19
    mov w1, spv.OP_FADD
    mov w2, 7
    mov w3, 78
    mov w4, 67
    mov w5, 66
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 79
    mov w4, 1
    mov w5, spv.GLSL_NORMALIZE
    mov w6, 78
    bl spv_op6
    mov x0, x19
    mov w1, spv.OP_DOT
    mov w2, 5
    mov w3, 80
    mov w4, 64
    mov w5, 79
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 5
    mov w3, 81
    mov w4, 1
    mov w5, spv.GLSL_FMAX
    mov w6, 80
    mov w7, 30
    bl spv_op7
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 5
    mov w3, 82
    mov w4, 1
    mov w5, spv.GLSL_POW
    mov w6, 81
    mov w7, 43
    bl spv_op7
    mov x0, x19
    mov w1, spv.OP_FMUL
    mov w2, 5
    mov w3, 83
    mov w4, 82
    mov w5, 44
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_VECTOR_TIMES_SCALAR
    mov w2, 7
    mov w3, 84
    mov w4, 53
    mov w5, 83
    bl spv_op5

    // Fresnel rim: ndv = max(dot(N, V), 0) (%85, %86); r1 = 1 - ndv (%87)
    // r2 = r1*r1 (%88); r3 = r2*r1 (%89); rim = r3 * 0.25(%49? use 0.25 -> reuse 0.26(%42) or add!)
    // Actually: r3 * 0.26(%42) -> %90; rim_rgb = rim_col(%54) * %90 (%91)
    mov x0, x19
    mov w1, spv.OP_DOT
    mov w2, 5
    mov w3, 85
    mov w4, 64
    mov w5, 66
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 5
    mov w3, 86
    mov w4, 1
    mov w5, spv.GLSL_FMAX
    mov w6, 85
    mov w7, 30
    bl spv_op7
    mov x0, x19
    mov w1, spv.OP_FSUB
    mov w2, 5
    mov w3, 87
    mov w4, 31
    mov w5, 86
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_FMUL
    mov w2, 5
    mov w3, 88
    mov w4, 87
    mov w5, 87
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_FMUL
    mov w2, 5
    mov w3, 89
    mov w4, 88
    mov w5, 87
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_FMUL
    mov w2, 5
    mov w3, 90
    mov w4, 89
    mov w5, 42
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_VECTOR_TIMES_SCALAR
    mov w2, 7
    mov w3, 91
    mov w4, 54
    mov w5, 90
    bl spv_op5

    // Sum: %92 = %77 + %84; %93 = %92 + %91
    mov x0, x19
    mov w1, spv.OP_FADD
    mov w2, 7
    mov w3, 92
    mov w4, 77
    mov w5, 84
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_FADD
    mov w2, 7
    mov w3, 93
    mov w4, 92
    mov w5, 91
    bl spv_op5

    // Clamp [0, 1]: %94 = FClamp(%93, %55, %56)
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 94
    mov w4, 1
    mov w5, spv.GLSL_FCLAMP
    mov w6, 93
    mov w7, 55
    mov w9, 56
    str x9, [sp, -16]!
    bl spv_op8
    add sp, sp, 16

    // Gamma: %95 = Pow(%94, vec3(1/2.2)(%57))
    mov x0, x19
    mov w1, spv.OP_EXT_INST
    mov w2, 7
    mov w3, 95
    mov w4, 1
    mov w5, spv.GLSL_POW
    mov w6, 94
    mov w7, 57
    bl spv_op7

    // %96 = vec4(%95, 1.0); store out_rgba = %96
    mov x0, x19
    mov w1, spv.OP_COMPOSITE_CONSTRUCT
    mov w2, 8
    mov w3, 96
    mov w4, 95
    mov w5, 31
    bl spv_op5
    mov x0, x19
    mov w1, spv.OP_STORE
    mov w2, 23
    mov w3, 96
    bl spv_op3

    mov x0, x19
    mov w1, spv.OP_RETURN
    bl spv_op1
    mov x0, x19
    mov w1, spv.OP_FUNCTION_END
    bl spv_op1

    mov x0, x19
    mov w1, 98                  // ID bound
    bl spv_finish

    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

align 4
fs_f32_tbl:
    f32 0.0                     // %30
    f32 1.0                     // %31
    f32 1.4                     // %32 cam_eye.y
    f32 4.2                     // %33 cam_eye.z
    f32 0.65                    // %34 L1.x / rim.g
    f32 0.80                    // %35 L1.y
    f32 0.70                    // %36 L1.z
    f32 -0.75                   // %37 L2.x
    f32 -0.25                   // %38 L2.y
    f32 0.55                    // %39 L2.z
    f32 0.14                    // %40 ambient
    f32 0.82                    // %41 key diffuse
    f32 0.26                    // %42 fill diffuse / rim scale
    f32 48.0                    // %43 spec exponent
    f32 0.72                    // %44 spec strength
    f32 0.96                    // %45 spec.g
    f32 0.90                    // %46 spec.b
    f32 0.35                    // %47 rim.r
    f32 0.45454547              // %48 1.0 / 2.2 gamma

end

end
