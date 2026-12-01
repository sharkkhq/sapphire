// std/gpu/shader_ir.asm — Layer 1: Backend-Agnostic Portable GPU Compute Shader IR (AArch64)
// Dependencies: none (strictly freestanding, 0 bytes emitted on import, zero vendor/OS assumptions).
//
// Write compute shaders ONCE against virtual 32-bit scalar registers v0..v15, abstract storage
// buffers buf0..buf3, scalar uniforms u0..u7, and portable system IDs (LOCAL_ID, WG_ID, GLOBAL_ID).
// Lower the resulting ShaderIr stream through any GPU ISA backend (e.g. std/gpu/adreno/ir3.asm,
// or future AMD RDNA3 / Intel Xe / SPIR-V backends).

if_arch aarch64

// ---- Portable Virtual Registers (v0..v127; Adreno ir3 caps at 32) ----
VREG_MAX = 128
BUF_MAX  = 4
UNIF_MAX = 64
TEX_MAX  = 4
SH_CF_MAX_DEPTH = 32

// ---- Portable Shader Stages (packed into ShaderIr.num_bufs bits[15:8]) ----
SH_STAGE_COMPUTE  = 0
SH_STAGE_VERTEX   = 1
SH_STAGE_FRAGMENT = 2
SH_STAGE_COUNT    = 3

// ---- Portable Compare Types & Predicates (for SH_OP_IF / SH_OP_WHILE_COND) ----
SH_CMP_LT = 0
SH_CMP_LE = 1
SH_CMP_GT = 2
SH_CMP_GE = 3
SH_CMP_EQ = 4
SH_CMP_NE = 5
SH_CMP_COUNT = 6

SH_CMPTYPE_U32 = 0
SH_CMPTYPE_F32 = 1
SH_CMPTYPE_S32 = 2
SH_CMPTYPE_COUNT = 3

// ---- Portable System Input IDs (for SH_OP_MOV_SYS) ----
SH_SYS_LOCAL_ID_X  = 0
SH_SYS_LOCAL_ID_Y  = 1
SH_SYS_LOCAL_ID_Z  = 2
SH_SYS_WG_ID_X     = 3
SH_SYS_WG_ID_Y     = 4
SH_SYS_WG_ID_Z     = 5
SH_SYS_GLOBAL_ID_X = 6
SH_SYS_GLOBAL_ID_Y = 7
SH_SYS_GLOBAL_ID_Z = 8
SH_SYS_COMPUTE_COUNT = 9
// Track 4: Vertex shader attribute inputs (r0.xyzw = in_pos, r1.xyzw = in_col)
SH_SYS_IN_POS_X    = 9
SH_SYS_IN_POS_Y    = 10
SH_SYS_IN_POS_Z    = 11
SH_SYS_IN_POS_W    = 12
SH_SYS_IN_COL_X    = 13
SH_SYS_IN_COL_Y    = 14
SH_SYS_IN_COL_Z    = 15
SH_SYS_IN_COL_W    = 16
// Track 5: 3rd vertex attribute (r2.xyzw = in_uv / custom vec4)
SH_SYS_IN_UV_X     = 17
SH_SYS_IN_UV_Y     = 18
SH_SYS_IN_UV_Z     = 19
SH_SYS_IN_UV_W     = 20
// GPU-driven instanced/indirect rendering: hardware VS instance_id (v3 on RDNA2/3)
SH_SYS_INSTANCE_ID = 21
SH_SYS_COUNT       = 22

// ---- Portable Compute IR Opcodes ----
SH_OP_END         = 0     // terminate shader invocation
SH_OP_MOV_IMM     = 1     // dst = imm32
SH_OP_MOV_UNIFORM = 2     // dst = uniform[src0]
SH_OP_MOV_SYS     = 3     // dst = sys[src0]
SH_OP_ADD_U32     = 4     // dst = src0 + src1
SH_OP_SUB_U32     = 5     // dst = src0 - src1
SH_OP_MUL_U32     = 6     // dst = (src0 * src1) mod 2^32
SH_OP_AND_U32     = 7     // dst = src0 & src1
SH_OP_OR_U32      = 8     // dst = src0 | src1
SH_OP_XOR_U32     = 9     // dst = src0 ^ src1
SH_OP_SHL_U32_IMM = 10    // dst = src0 << (imm32 & 31)
SH_OP_SHR_U32_IMM = 11    // dst = (u32)src0 >> (imm32 & 31)
SH_OP_ADD_U32_IMM = 12    // dst = src0 + imm32
SH_OP_AND_U32_IMM = 13    // dst = src0 & imm32
SH_OP_OR_U32_IMM  = 14    // dst = src0 | imm32
SH_OP_STORE_U32   = 15    // buf[dst][byte_off=src0] = val=src1
SH_OP_LOAD_U32    = 16    // dst = buf[src0][byte_off=src1]
SH_OP_MOV_REG     = 17    // dst = src0 (vreg-to-vreg copy)
// Phase 3: IEEE-754 f32 ALU, SFU, conversions, and structured control flow
SH_OP_FADD        = 18    // dst = f32(src0) + f32(src1)
SH_OP_FSUB        = 19    // dst = f32(src0) - f32(src1)
SH_OP_FMUL        = 20    // dst = f32(src0) * f32(src1)
SH_OP_FMIN        = 21    // dst = min(f32(src0), f32(src1))
SH_OP_FMAX        = 22    // dst = max(f32(src0), f32(src1))
SH_OP_FMA         = 23    // dst = f32(src0) * f32(src1) + f32(imm32)
SH_OP_FNEG        = 24    // dst = -f32(src0)
SH_OP_FABS        = 25    // dst = |f32(src0)|
SH_OP_FRCP        = 26    // dst = 1.0 / f32(src0) (SFU)
SH_OP_FRSQ        = 27    // dst = 1.0 / sqrt(f32(src0)) (SFU)
SH_OP_FSQRT       = 28    // dst = sqrt(f32(src0)) (SFU)
SH_OP_FFLOOR      = 29    // dst = floor(f32(src0))
SH_OP_U32_TO_F32  = 30    // dst = (f32)(u32)src0
SH_OP_F32_TO_U32  = 31    // dst = (u32)(f32)src0
SH_OP_S32_TO_F32  = 32    // dst = (f32)(s32)src0
SH_OP_F32_TO_S32  = 33    // dst = (s32)(f32)src0
SH_OP_IF          = 34    // if (cmptype)(src0 <cmp> src1): imm32 = cmp | (cmptype << 8)
SH_OP_ELSE        = 35    // else branch of innermost SH_OP_IF
SH_OP_ENDIF       = 36    // reconvergence merge point of innermost SH_OP_IF
SH_OP_WHILE_BEGIN = 37    // structured while loop header (reconvergence target)
SH_OP_WHILE_COND  = 38    // while guard (cmptype)(src0 <cmp> src1): imm32 = cmp | (cmptype << 8)
SH_OP_WHILE_END   = 39    // structured while back-edge + loop exit reconvergence
// Track 3: Workgroup shared memory (LDS), execution/memory barrier, and global u32 atomics
SH_OP_LOAD_SHARED_U32  = 40 // dst = shared[byte_off=src0]
SH_OP_STORE_SHARED_U32 = 41 // shared[byte_off=src0] = val=src1
SH_OP_BARRIER          = 42 // workgroup execution + local/global memory barrier
SH_OP_ATOMIC_ADD_U32   = 43 // dst = atomic_add(buf[imm32][byte_off=src0], val=src1)
SH_OP_SHARED_BYTES     = 44 // declare workgroup shared memory size in bytes (imm32, 4..32768)
// Track 4: Fragment shader perspective barycentric interpolation
SH_OP_BARY_F           = 45 // dst = bary.f(vpc_slot=src0, ei=imm32&1)
// Track 5: 2D hardware texture sampling (writes RGBA f32 into dst..dst+3; dst <= 28)
SH_OP_SAMPLE_TEX2D     = 46 // (dst..dst+3) = sample2d(tex=imm32, u=src0, v=src1)
// Hardware SFU transcendentals & fractional part (1:1 native RDNA/ir3/SPIR-V ops)
SH_OP_FSIN             = 47 // dst = sin(f32(src0))  (radians)
SH_OP_FCOS             = 48 // dst = cos(f32(src0))  (radians)
SH_OP_FEXP2            = 49 // dst = 2^f32(src0)
SH_OP_FLOG2            = 50 // dst = log2(f32(src0))
SH_OP_FFRACT           = 51 // dst = fract(f32(src0)) = x - floor(x)
SH_OP_SELECT           = 52 // dst = (src0 != 0) ? src1 : imm32(src2) (branchless HW select)
SH_OP_F16_LO_TO_F32    = 53 // dst = f32(low  16 bits of u32(src0) as IEEE-754 binary16)
SH_OP_F16_HI_TO_F32    = 54 // dst = f32(high 16 bits of u32(src0) as IEEE-754 binary16)
SH_OP_PACK_F16         = 55 // dst = pack_f16x2(f32(src0) -> lo16, f32(src1) -> hi16)
SH_OP_DDX              = 56 // dst = dFdx_coarse(f32(src0)) (2x2 hardware pixel quad / 8x8 compute horizontal derivative)
SH_OP_DDY              = 57 // dst = dFdy_coarse(f32(src0)) (2x2 hardware pixel quad / 8x8 compute vertical derivative)
SH_OP_CMP              = 58 // dst = (cmptype(src0) <cmp> cmptype(src1)) ? 1 : 0; imm32 = cmp | (cmptype << 8)
// Immediate-operand f32 ALU (1:1 hardware inline/lit32 VOP2 on RDNA 2/3, zero VGPR/mov cost!)
SH_OP_FADD_IMM         = 59 // dst = f32(src0) + f32(imm32)
SH_OP_FSUB_IMM         = 60 // dst = f32(src0) - f32(imm32)
SH_OP_FMUL_IMM         = 61 // dst = f32(src0) * f32(imm32)
SH_OP_FMIN_IMM         = 62 // dst = min(f32(src0), f32(imm32))
SH_OP_FMAX_IMM         = 63 // dst = max(f32(src0), f32(imm32))
SH_OP_FRSUB_IMM        = 64 // dst = f32(imm32) - f32(src0) (1-insn v_sub_f32_e32 vD, imm, vA on RDNA!)
SH_OP_FMAMK            = 65 // dst = f32(src0) * f32(imm32) + f32(src1) (1-insn v_fmamk_f32 on RDNA 2/3!)
SH_OP_FMAAK            = 66 // dst = f32(src0) * f32(src1) + f32(imm32) (1-insn v_fmaak_f32 on RDNA 2/3!)
SH_OP_FNMA             = 67 // dst = f32(imm32) - f32(src0) * f32(src1) (1-insn v_fma_f32 -a,b,c on RDNA 2/3!)
SH_OP_FSIN_TURN        = 68 // dst = sin(2*pi * f32(src0)) (1-insn native v_sin_f32 on RDNA 2/3!)
SH_OP_FCOS_TURN        = 69 // dst = cos(2*pi * f32(src0)) (1-insn native v_cos_f32 on RDNA 2/3!)

SH_MAX_SHARED_BYTES = 32768

// ---- Fixed 8-Byte Portable IR Instruction ----
struct ShaderIrOp
    op:    u8
    dst:   u8
    src0:  u8
    src1:  u8
    imm32: u32
end
assert ShaderIrOp.SIZE == 8

// ---- Caller-Owned Portable Compute Shader IR Builder (40 bytes) ----
struct ShaderIr
    ops:      u64           // pointer to ShaderIrOp[]
    count:    u64           // number of emitted ops
    cap:      u64           // buffer capacity in ops
    local_x:  u32           // workgroup local size X
    local_y:  u32           // workgroup local size Y
    local_z:  u32           // workgroup local size Z
    num_bufs: u32           // bits[7:0]=num_bufs (0..BUF_MAX), bits[15:8]=stage (0=CS,1=VS,2=FS)
end
assert ShaderIr.SIZE == 40

// ---- Portable Lowered Shader Artifact Metadata (32 bytes) ----
struct ShaderArtifact
    code_bytes:  u64        // emitted machine-code byte length (target-aligned)
    instr_units: u32        // target instruction size units (e.g. Adreno instrlen)
    full_regs:   u32        // target per-fiber 32-bit register footprint
    const_vec4s: u32        // required constant vec4 count
    buf_cbase:   u32        // scalar const slot for buf0 VA lo/hi
    user_cbase:  u32        // scalar const slot for user uniform 0
    flags:       u32        // low 7 bits: target hardware branchstack (0..64)
end
assert ShaderArtifact.SIZE == 32

// ---- Companion Provenance & Register-Allocation Metadata (zero impact on ShaderIrOp ABI) ----
SHPROV_NONE             = 0xFFFFFFFF
SHPROV_FLG_GENERATED    = 1         // compiler-generated (prologue, epilogue, preamble, padding, etc.)
SHPROV_FLG_MERGED       = 2         // merged from multiple IR ops (VOPD pairing, FMA folding)
SHPROV_FLG_DUPLICATED   = 4         // duplicated from an IR op (unrolling, rematerialization)
SHPROV_FLG_CONTROL_FLOW = 8         // control-flow lowering (exec/predicate save, branch, reconvergence)
SHPROV_FLG_HAZARD_SYNC  = 16        // hardware hazard NOP / waitcnt / barrier sync
SHPROV_FLG_PADDING      = 32        // trailing alignment padding

SHREG_CLS_VGPR          = 0         // AMD RDNA2/3 VGPR (vN)
SHREG_CLS_SGPR          = 1         // AMD RDNA2/3 SGPR (sN)
SHREG_CLS_IR3_FULL      = 2         // Adreno ir3 full GPR (rN.comp = N*4 + comp)
SHREG_CLS_IR3_CONST     = 3         // Adreno ir3 const (cN.comp = N*4 + comp)
SHREG_CLS_SPV_VAR       = 4         // SPIR-V OpVariable SSA ID

SHREG_FLG_LIVE_RANGE    = 1         // exact live range vs whole-shader static allocation
SHREG_FLG_SCRATCH       = 2         // compiler scratch register
SHREG_FLG_UNIFORM       = 4         // scalar uniform / constant slot
SHREG_FLG_CF_SAVE       = 8         // control-flow exec/predicate save slot
SHREG_VREG_NONE         = 0xFFFF

struct ShaderProvRec
    byte_off:  u32          // byte offset within emitted shader blob
    byte_len:  u32          // instruction byte length (> 0)
    ir_op_idx: u32          // originating ShaderIrOp index, or SHPROV_NONE
    flags:     u32          // SHPROV_FLG_*
end
assert ShaderProvRec.SIZE == 16

struct ShaderRegRec
    start_off: u32          // inclusive byte offset
    end_off:   u32          // exclusive byte offset
    vreg:      u16          // portable IR vreg (0..127) or SHREG_VREG_NONE
    hw_class:  u8           // SHREG_CLS_*
    flags:     u8           // SHREG_FLG_*
    hw_reg:    u32          // physical GPU register index or SPIR-V SSA ID
end
assert ShaderRegRec.SIZE == 16

struct ShaderProvSink
    recs:      u64          // ShaderProvRec*
    rec_cnt:   u64          // written record count
    rec_cap:   u64          // capacity in ShaderProvRec entries
    regs:      u64          // ShaderRegRec* (nullable)
    reg_cnt:   u64          // written register-allocation record count
    reg_cap:   u64          // capacity in ShaderRegRec entries
end
assert ShaderProvSink.SIZE == 48

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract shir_prov_push
    inputs    x0, x1, x2, x3, x4
    outputs   none
    clobbers  x5, x6, x7, flags
    stack_max 0
    stack_net 0
end

contract shir_reg_push
    inputs    x0, x1, x2, x3, x4
    outputs   none
    clobbers  x5, x6, x7, flags
    stack_max 0
    stack_net 0
end

contract shir_init
    inputs    x0, x1, x2, x3, x4, x5, x6
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract shir_emit
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x6, x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_mov_imm
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_mov_reg
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_mov_uniform
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_mov_sys
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_binop
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_immop
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_store_u32
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_load_u32
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_end
    inputs    x0
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_unop
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_fma
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_if
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_else
    inputs    x0
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_endif
    inputs    x0
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_while_begin
    inputs    x0
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_while_cond
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_while_end
    inputs    x0
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_bary_f
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

contract shir_set_stage
    inputs    x0, x1
    outputs   x0
    clobbers  x2, flags
    stack_max 0
    stack_net 0
end

contract shir_sample_tex2d
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// shir_init(x0=ir, x1=ops_buf, x2=cap, w3=local_x, w4=local_y, w5=local_z, w6=num_bufs) -> x0=1 ok / 0 invalid
shir_init:
    cbz w3, .bad
    cbz w4, .bad
    cbz w5, .bad
    cmp w6, BUF_MAX
    b.hi .bad
    str x1,  [x0, ShaderIr.ops]
    str xzr, [x0, ShaderIr.count]
    str x2,  [x0, ShaderIr.cap]
    str w3,  [x0, ShaderIr.local_x]
    str w4,  [x0, ShaderIr.local_y]
    str w5,  [x0, ShaderIr.local_z]
    str w6,  [x0, ShaderIr.num_bufs]
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

// shir_emit(x0=ir, w1=op, w2=dst, w3=src0, w4=src1, w5=imm32) -> x0=1 ok / 0 overflow
shir_emit:
    ldr x6, [x0, ShaderIr.count]
    ldr x7, [x0, ShaderIr.cap]
    cmp x6, x7
    b.hs .full
    ldr x9, [x0, ShaderIr.ops]
    add x9, x9, x6, lsl 3
    strb w1, [x9, ShaderIrOp.op]
    strb w2, [x9, ShaderIrOp.dst]
    strb w3, [x9, ShaderIrOp.src0]
    strb w4, [x9, ShaderIrOp.src1]
    str  w5, [x9, ShaderIrOp.imm32]
    add x6, x6, 1
    str x6, [x0, ShaderIr.count]
    mov x0, 1
    ret
.full:
    mov x0, 0
    ret

// shir_mov_imm(x0=ir, w1=dst_vreg, w2=imm32) -> x0=1 ok / 0 fail
shir_mov_imm:
    cmp w1, VREG_MAX
    b.hs .fail
    mov w5, w2
    mov w2, w1
    mov w1, SH_OP_MOV_IMM
    mov w3, 0
    mov w4, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_mov_reg(x0=ir, w1=dst_vreg, w2=src_vreg) -> x0=1 ok / 0 fail
shir_mov_reg:
    cmp w1, VREG_MAX
    b.hs .fail
    cmp w2, VREG_MAX
    b.hs .fail
    mov w3, w2
    mov w2, w1
    mov w1, SH_OP_MOV_REG
    mov w4, 0
    mov w5, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_mov_uniform(x0=ir, w1=dst_vreg, w2=uniform_slot) -> x0=1 ok / 0 fail
shir_mov_uniform:
    cmp w1, VREG_MAX
    b.hs .fail
    cmp w2, UNIF_MAX
    b.hs .fail
    mov w3, w2
    mov w2, w1
    mov w1, SH_OP_MOV_UNIFORM
    mov w4, 0
    mov w5, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_mov_sys(x0=ir, w1=dst_vreg, w2=sys_id) -> x0=1 ok / 0 fail
shir_mov_sys:
    cmp w1, VREG_MAX
    b.hs .fail
    cmp w2, SH_SYS_COUNT
    b.hs .fail
    mov w3, w2
    mov w2, w1
    mov w1, SH_OP_MOV_SYS
    mov w4, 0
    mov w5, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_binop(x0=ir, w1=op, w2=dst, w3=src0, w4=src1) -> x0=1 ok / 0 fail
shir_binop:
    cmp w2, VREG_MAX
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    cmp w4, VREG_MAX
    b.hs .fail
    mov w5, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_immop(x0=ir, w1=op, w2=dst, w3=src0, w4=imm32) -> x0=1 ok / 0 fail
shir_immop:
    cmp w2, VREG_MAX
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    mov w5, w4
    mov w4, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_store_u32(x0=ir, w1=buf_id, w2=byte_off_vreg, w3=val_vreg) -> x0=1 ok / 0 fail
shir_store_u32:
    ldr w9, [x0, ShaderIr.num_bufs]
    and w9, w9, 0xff
    cmp w1, w9
    b.hs .fail
    cmp w2, VREG_MAX
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    mov w4, w3
    mov w3, w2
    mov w2, w1
    mov w1, SH_OP_STORE_U32
    mov w5, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_load_u32(x0=ir, w1=dst_vreg, w2=buf_id, w3=byte_off_vreg) -> x0=1 ok / 0 fail
shir_load_u32:
    ldr w9, [x0, ShaderIr.num_bufs]
    and w9, w9, 0xff
    cmp w2, w9
    b.hs .fail
    cmp w1, VREG_MAX
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    mov w4, w3
    mov w3, w2
    mov w2, w1
    mov w1, SH_OP_LOAD_U32
    mov w5, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_end(x0=ir) -> x0=1 ok / 0 overflow
shir_end:
    mov w1, SH_OP_END
    mov w2, 0
    mov w3, 0
    mov w4, 0
    mov w5, 0
    b shir_emit

// shir_unop(x0=ir, w1=op(FNEG..F32_TO_S32 or FSIN..FFRACT), w2=dst, w3=src0) -> x0=1 ok / 0 fail
shir_unop:
    cmp w1, SH_OP_FNEG
    b.lo .fail
    cmp w1, SH_OP_F32_TO_S32
    b.ls .op_ok
    cmp w1, SH_OP_FSIN
    b.lo .fail
    cmp w1, SH_OP_FFRACT
    b.hi .fail
.op_ok:
    cmp w2, VREG_MAX
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    mov w4, 0
    mov w5, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_fma(x0=ir, w1=dst, w2=src0, w3=src1, w4=src2) -> x0=1 ok / 0 fail
shir_fma:
    cmp w1, VREG_MAX
    b.hs .fail
    cmp w2, VREG_MAX
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    cmp w4, VREG_MAX
    b.hs .fail
    mov w5, w4                  // imm32 = src2
    mov w4, w3                  // src1
    mov w3, w2                  // src0
    mov w2, w1                  // dst
    mov w1, SH_OP_FMA
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_if(x0=ir, w1=cmptype, w2=cmp, w3=src0, w4=src1) -> x0=1 ok / 0 fail
shir_if:
    cmp w1, SH_CMPTYPE_COUNT
    b.hs .fail
    cmp w2, SH_CMP_COUNT
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    cmp w4, VREG_MAX
    b.hs .fail
    orr w5, w2, w1, lsl 8       // imm32 = cmp | (cmptype << 8)
    mov w2, 0                   // dst = 0
    mov w1, SH_OP_IF
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_else(x0=ir) -> x0=1 ok / 0 fail
shir_else:
    mov w1, SH_OP_ELSE
    mov w2, 0
    mov w3, 0
    mov w4, 0
    mov w5, 0
    b shir_emit

// shir_endif(x0=ir) -> x0=1 ok / 0 fail
shir_endif:
    mov w1, SH_OP_ENDIF
    mov w2, 0
    mov w3, 0
    mov w4, 0
    mov w5, 0
    b shir_emit

// shir_while_begin(x0=ir) -> x0=1 ok / 0 fail
shir_while_begin:
    mov w1, SH_OP_WHILE_BEGIN
    mov w2, 0
    mov w3, 0
    mov w4, 0
    mov w5, 0
    b shir_emit

// shir_while_cond(x0=ir, w1=cmptype, w2=cmp, w3=src0, w4=src1) -> x0=1 ok / 0 fail
shir_while_cond:
    cmp w1, SH_CMPTYPE_COUNT
    b.hs .fail
    cmp w2, SH_CMP_COUNT
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    cmp w4, VREG_MAX
    b.hs .fail
    orr w5, w2, w1, lsl 8       // imm32 = cmp | (cmptype << 8)
    mov w2, 0                   // dst = 0
    mov w1, SH_OP_WHILE_COND
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_while_end(x0=ir) -> x0=1 ok / 0 fail
shir_while_end:
    mov w1, SH_OP_WHILE_END
    mov w2, 0
    mov w3, 0
    mov w4, 0
    mov w5, 0
    b shir_emit

// shir_bary_f(x0=ir, w1=dst_vreg, w2=vpc_slot, w3=is_last) -> x0=1 ok / 0 fail
shir_bary_f:
    cmp w1, VREG_MAX
    b.hs .fail
    cmp w2, 64
    b.hs .fail
    and w5, w3, 1
    mov w3, w2
    mov w2, w1
    mov w1, SH_OP_BARY_F
    mov w4, 0
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_set_stage(x0=ir, w1=stage(0..2)) -> x0=1 ok / 0 fail
shir_set_stage:
    cbz x0, .fail
    cmp w1, SH_STAGE_COUNT
    b.hs .fail
    ldr w2, [x0, ShaderIr.num_bufs]
    and w2, w2, 0xff
    orr w2, w2, w1, lsl 8
    str w2, [x0, ShaderIr.num_bufs]
    mov x0, 1
    ret
.fail:
    mov x0, 0
    ret

// shir_sample_tex2d(x0=ir, w1=dst_base(0..28), w2=u_vreg, w3=v_vreg, w4=tex_idx(0..3)) -> x0=1 ok / 0 fail
shir_sample_tex2d:
    cmp w1, VREG_MAX - 3
    b.hs .fail
    cmp w2, VREG_MAX
    b.hs .fail
    cmp w3, VREG_MAX
    b.hs .fail
    cmp w4, TEX_MAX
    b.hs .fail
    mov w5, w4
    mov w4, w3
    mov w3, w2
    mov w2, w1
    mov w1, SH_OP_SAMPLE_TEX2D
    b shir_emit
.fail:
    mov x0, 0
    ret

// shir_prov_push(x0=ShaderProvSink*_or_0, w1=byte_off, w2=byte_len, w3=ir_op_idx, w4=flags)
shir_prov_push:
    cbz x0, .ret
    ldr x5, [x0, ShaderProvSink.recs]
    cbz x5, .ret
    ldr x6, [x0, ShaderProvSink.rec_cnt]
    ldr x7, [x0, ShaderProvSink.rec_cap]
    cmp x6, x7
    b.hs .ret
    add x7, x5, x6, lsl 4
    str w1, [x7, ShaderProvRec.byte_off]
    str w2, [x7, ShaderProvRec.byte_len]
    str w3, [x7, ShaderProvRec.ir_op_idx]
    str w4, [x7, ShaderProvRec.flags]
    add x6, x6, 1
    str x6, [x0, ShaderProvSink.rec_cnt]
.ret:
    ret

// shir_reg_push(x0=ShaderProvSink*_or_0, w1=start_off, w2=end_off, w3=vreg|(cls<<16)|(flg<<24), w4=hw_reg)
shir_reg_push:
    cbz x0, .ret
    ldr x5, [x0, ShaderProvSink.regs]
    cbz x5, .ret
    ldr x6, [x0, ShaderProvSink.reg_cnt]
    ldr x7, [x0, ShaderProvSink.reg_cap]
    cmp x6, x7
    b.hs .ret
    add x7, x5, x6, lsl 4
    str w1, [x7, ShaderRegRec.start_off]
    str w2, [x7, ShaderRegRec.end_off]
    str w3, [x7, ShaderRegRec.vreg]
    str w4, [x7, ShaderRegRec.hw_reg]
    add x6, x6, 1
    str x6, [x0, ShaderProvSink.reg_cnt]
.ret:
    ret

end
end
