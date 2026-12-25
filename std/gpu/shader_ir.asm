// std/gpu/shader_ir.asm — Layer 1: Backend-Agnostic Portable GPU Compute Shader IR
// Dependencies: none (strictly freestanding, 0 bytes emitted on import, zero vendor/OS assumptions).
//
// Write compute shaders ONCE against virtual 32-bit scalar registers v0..v15, abstract storage
// buffers buf0..buf3, scalar uniforms u0..u7, and portable system IDs (LOCAL_ID, WG_ID, GLOBAL_ID).
// Lower the resulting ShaderIr stream through any GPU ISA backend (e.g. std/gpu/adreno/ir3.asm,
// or future AMD RDNA3 / Intel Xe / SPIR-V backends).

module_version 1, 0, 0

// ---- Portable Virtual Registers (v0..v127; Adreno ir3 caps at 32) ----
VREG_MAX = 128
BUF_MAX  = 4
UNIF_MAX = 64
TEX_MAX  = 16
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
// Fragment shader primitive ID (BuiltIn PrimitiveId in SPIR-V, flat attr3.x on RDNA2/3, r0.z on Adreno A7xx)
SH_SYS_PRIM_ID     = 22
SH_SYS_COUNT       = 23

// ---- Fragment Multi-MRT Output Formats (for SH_OP_FS_OUT) ----
SH_MRT_MAX         = 4
SH_MRT_MAX_EXT     = 8
SH_MRT_FMT_RGBA_F16 = 0     // default: 4-comp packed FP16/RGBA8 (v[m*4..m*4+3])
SH_MRT_FMT_R32U    = 1      // raw 1-comp u32 integer target (v[m*4], no f16 pack)
SH_MRT_FMT_RGBA32F = 2      // raw 4-comp f32 target (v[m*4..m*4+3], no f16 pack)
SH_MRT_FMT_COUNT   = 3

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
// Deferred / visibility-buffer / path-tracer extensions (#13)
SH_OP_FS_OUT           = 70 // declare FS MRT output: dst=mrt_idx(0..3), src0=SH_MRT_FMT_*(0..2)
SH_OP_ATOMIC_ADD_F32   = 71 // dst = atomic_add_f32(buf[imm32][byte_off=src0], val_f32=src1)
SH_OP_ATOMIC_CAS_U32   = 72 // dst = atomic_cas_u32(buf[(imm32>>8)&0xff][byte_off=src0], expected=src1, desired=imm32&0xff)
SH_OP_VS_EXPORT_PRIM_ID = 73 // VS declarative: export HW prim_id to PS flat slot (RDNA2 legacy VS bridge; no-op elsewhere)
// Compositor & pixel-packing IR opcodes (74..82)
SH_OP_BFE_U32           = 74 // dst = (src0 >> (imm32 & 31)) & ((1 << ((imm32 >> 8) & 31)) - 1)
SH_OP_UNPACK_UNORM4X8_F32 = 75 // dst = f32((src0 >> ((imm32 & 3) * 8)) & 0xFF) * (1.0 / 255.0)
SH_OP_PACK_UNORM4X8_F32 = 76 // dst = pack_unorm4x8(f32(src0..src0+3)) = r|(g<<8)|(b<<16)|(a<<24)
SH_OP_FSAT              = 77 // dst = clamp(f32(src0), 0.0, 1.0)
SH_OP_SHR_S32_IMM       = 78 // dst = s32(src0) >> (imm32 & 31)
SH_OP_MIN_U32           = 79 // dst = min_u32(src0, src1)
SH_OP_MAX_U32           = 80 // dst = max_u32(src0, src1)
SH_OP_MIN_S32           = 81 // dst = min_s32(src0, src1)
SH_OP_MAX_S32           = 82 // dst = max_s32(src0, src1)
// Bindless, push-constant, and buffer-device-address (BDA) opcodes (ShaderIr2)
SH_OP_LOAD_PC_U32           = 83 // dst = push_const[imm32 + (src0 != NONE ? src0 : 0)]
SH_OP_LOAD_BINDLESS_U32     = 84 // dst = bindless_buf[src0][byte_off=src1] (flags=SH_FLG_NONUNIFORM)
SH_OP_STORE_BINDLESS_U32    = 85 // bindless_buf[dst][byte_off=src0] = val=src1 (flags=SH_FLG_NONUNIFORM)
SH_OP_ATOMIC_BINDLESS_U32   = 86 // dst = atomic(bindless_buf[src0][byte_off=src1], imm32=val|(atom_op<<24))
SH_OP_ATOMIC_CAS_BINDLESS   = 87 // dst = cas(bindless_buf[src0][byte_off=src1], imm32=exp_v|(des_v<<16))
SH_OP_SAMPLE_BINDLESS_2D    = 88 // (dst..dst+3) = sample2d(tex=imm32&0xffff, samp=imm32>>16, u=src0, v=src1)
SH_OP_LOAD_BDA_U32          = 89 // dst = *(u32*)(u64(src0, src1) + imm32)
SH_OP_STORE_BDA_U32         = 90 // *(u32*)(u64(src0, src1) + imm32) = dst
SH_OP_DISCARD               = 91 // Fragment stage: kill active lanes (prevents MRT & late-Z write)
// Four corresponding byte products plus the accumulator vreg in imm32, modulo 2^32.
SH_OP_DOT4_I8               = 92 // sign-extend both inputs per byte
SH_OP_DOT4_U8               = 93 // zero-extend both inputs per byte
// Compute-only wave32 collectives, evaluated over the active lanes at this instruction.
SH_OP_SUBGROUP_BALLOT = 94 // dst bit i is set iff lane i is active and its src0 != 0
SH_OP_SUBGROUP_BROADCAST_FIRST = 95 // dst = raw src0 bits of the lowest active lane
SH_OP_SUBGROUP_SHUFFLE = 96 // dst = src0 bits of lane (src1 & 31); inactive source undefined
SH_OP_SUBGROUP_COUNT = 97 // count active lanes with nonzero src0
SH_OP_SUBGROUP_EXCLUSIVE_COUNT = 98 // same count restricted to lower lane IDs
SH_OP_SUBGROUP_ADD = 99 // dst = wrapping u32 sum of src0 over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_ADD = 100 // dst = wrapping u32 sum of src0 over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_ADD = 101 // dst = wrapping u32 sum of src0 over active lanes with lane_id < own lane
// RDNA2 scans two 16-lane rows, then combines the rounded row results.
SH_OP_SUBGROUP_FADD = 102 // dst = f32 sum of f32(src0) over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_FADD = 103 // dst = f32 sum over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_FADD = 104 // dst = f32 sum over active lanes with lane_id < own lane (0.0 when empty)
SH_OP_SUBGROUP_UMIN = 105 // dst = unsigned min of src0 over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_UMIN = 106 // dst = unsigned min over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_UMIN = 107 // dst = unsigned min over active lanes with lane_id < own lane (0xFFFFFFFF when empty)
SH_OP_SUBGROUP_UMAX = 108 // dst = unsigned max of src0 over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_UMAX = 109 // dst = unsigned max over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_UMAX = 110 // dst = unsigned max over active lanes with lane_id < own lane (0 when empty)
SH_OP_SUBGROUP_SMIN = 111 // dst = signed min of src0 over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_SMIN = 112 // dst = signed min over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_SMIN = 113 // dst = signed min over active lanes with lane_id < own lane (0x7FFFFFFF when empty)
SH_OP_SUBGROUP_SMAX = 114 // dst = signed max of src0 over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_SMAX = 115 // dst = signed max over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_SMAX = 116 // dst = signed max over active lanes with lane_id < own lane (0x80000000 when empty)
SH_OP_SUBGROUP_FMIN = 117 // dst = f32 min of f32(src0) over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_FMIN = 118 // dst = f32 min over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_FMIN = 119 // dst = f32 min over active lanes with lane_id < own lane (0x7F800000 when empty)
SH_OP_SUBGROUP_FMAX = 120 // dst = f32 max of f32(src0) over all active lanes
SH_OP_SUBGROUP_INCLUSIVE_FMAX = 121 // dst = f32 max over active lanes with lane_id <= own lane
SH_OP_SUBGROUP_EXCLUSIVE_FMAX = 122 // dst = f32 max over active lanes with lane_id < own lane (0xFF800000 when empty)
// Hardware texture gathers & explicit LOD-zero sampling (writes results into dst..dst+3)
SH_OP_GATHER_TEX2D    = 123 // (dst..dst+3) = gather2d(tex=imm32&0x0f, component=(imm32>>4)&3, u=src0, v=src1); imm32 = tex | (component<<4), 0..63
SH_OP_GATHER_TEX2D_LZ = 124 // (dst..dst+3) = gather2d_lz(lod=0, tex=imm32&0x0f, component=(imm32>>4)&3, u=src0, v=src1); imm32 = tex | (component<<4), 0..63
SH_OP_SAMPLE_TEX2D_LZ = 125 // (dst..dst+3) = sample2d_lz(lod=0, tex=imm32, u=src0, v=src1); imm32 = tex, 0..15
// Comparison tuples: src0=u, src1=v, imm32=texture | (reference_vreg << 8).
SH_OP_SAMPLE_C_TEX2D = 126
SH_OP_SAMPLE_C_TEX2D_LZ = 127
SH_OP_GATHER_C_TEX2D = 128
SH_OP_GATHER_C_TEX2D_LZ = 129
SH_OP_GATHER_BINDLESS_2D = 130 // (dst..dst+3) = gather4_lz(tex=imm32&0xffff, samp=imm32>>16, comp=(flags>>1)&3, u=src0, v=src1); flags: bit0=SH_FLG_NONUNIFORM, bits1..2=comp(0..3)
SH_OP_SAMPLE_C_BINDLESS_2D = 131 // (dst..dst+3) = sample_c_lz(tex=imm32&0xffff, samp=imm32>>16, ref=flags>>4, u=src0, v=src1); flags: bit0=SH_FLG_NONUNIFORM, bits1..3=0, bits4..15=ref_vreg
SH_OP_GATHER_C_BINDLESS_2D = 132 // (dst..dst+3) = gather4_c_lz(tex=imm32&0xffff, samp=imm32>>16, ref=flags>>4, u=src0, v=src1); flags: bit0=SH_FLG_NONUNIFORM, bits1..3=0, bits4..15=ref_vreg
SH_OP_IMAGE2D_LOAD       = 133 // (dst..dst+3) = image2d_load(tex=imm32, x=src0, y=src1); imm32 = tex, 0..15
SH_OP_IMAGE2D_STORE      = 134 // image2d_store(tex=imm32, x=src0, y=src1, val=dst..dst+3); imm32 = tex, 0..15
SH_OP_IMAGE2D_ATOMIC_ADD = 135 // dst = image2d_atomic_add(tex=imm32&0xff, x=src0, y=src1, val=imm32>>8); returns old u32 in dst
SH_OP_COUNT = 136
assert SH_OP_SUBGROUP_FADD == SH_OP_SUBGROUP_ADD + 3
assert SH_OP_SUBGROUP_INCLUSIVE_FADD == SH_OP_SUBGROUP_ADD + 4
assert SH_OP_SUBGROUP_EXCLUSIVE_FADD == SH_OP_SUBGROUP_ADD + 5
assert SH_OP_SUBGROUP_UMIN == SH_OP_SUBGROUP_ADD + 6
assert SH_OP_SUBGROUP_INCLUSIVE_UMIN == SH_OP_SUBGROUP_ADD + 7
assert SH_OP_SUBGROUP_EXCLUSIVE_UMIN == SH_OP_SUBGROUP_ADD + 8
assert SH_OP_SUBGROUP_UMAX == SH_OP_SUBGROUP_ADD + 9
assert SH_OP_SUBGROUP_INCLUSIVE_UMAX == SH_OP_SUBGROUP_ADD + 10
assert SH_OP_SUBGROUP_EXCLUSIVE_UMAX == SH_OP_SUBGROUP_ADD + 11
assert SH_OP_SUBGROUP_SMIN == SH_OP_SUBGROUP_ADD + 12
assert SH_OP_SUBGROUP_INCLUSIVE_SMIN == SH_OP_SUBGROUP_ADD + 13
assert SH_OP_SUBGROUP_EXCLUSIVE_SMIN == SH_OP_SUBGROUP_ADD + 14
assert SH_OP_SUBGROUP_SMAX == SH_OP_SUBGROUP_ADD + 15
assert SH_OP_SUBGROUP_INCLUSIVE_SMAX == SH_OP_SUBGROUP_ADD + 16
assert SH_OP_SUBGROUP_EXCLUSIVE_SMAX == SH_OP_SUBGROUP_ADD + 17
assert SH_OP_SUBGROUP_FMIN == SH_OP_SUBGROUP_ADD + 18
assert SH_OP_SUBGROUP_INCLUSIVE_FMIN == SH_OP_SUBGROUP_ADD + 19
assert SH_OP_SUBGROUP_EXCLUSIVE_FMIN == SH_OP_SUBGROUP_ADD + 20
assert SH_OP_SUBGROUP_FMAX == SH_OP_SUBGROUP_ADD + 21
assert SH_OP_SUBGROUP_INCLUSIVE_FMAX == SH_OP_SUBGROUP_ADD + 22
assert SH_OP_SUBGROUP_EXCLUSIVE_FMAX == SH_OP_SUBGROUP_ADD + 23
assert SH_OP_GATHER_TEX2D == SH_OP_SUBGROUP_EXCLUSIVE_FMAX + 1
assert SH_OP_GATHER_TEX2D_LZ == SH_OP_GATHER_TEX2D + 1
assert SH_OP_SAMPLE_TEX2D_LZ == SH_OP_GATHER_TEX2D_LZ + 1
assert SH_OP_SAMPLE_C_TEX2D == SH_OP_SAMPLE_TEX2D_LZ + 1
assert SH_OP_GATHER_BINDLESS_2D == SH_OP_GATHER_C_TEX2D_LZ + 1
assert SH_OP_SAMPLE_C_BINDLESS_2D == SH_OP_GATHER_BINDLESS_2D + 1
assert SH_OP_GATHER_C_BINDLESS_2D == SH_OP_SAMPLE_C_BINDLESS_2D + 1
assert SH_OP_IMAGE2D_LOAD == SH_OP_GATHER_C_BINDLESS_2D + 1
assert SH_OP_IMAGE2D_STORE == SH_OP_IMAGE2D_LOAD + 1
assert SH_OP_IMAGE2D_ATOMIC_ADD == SH_OP_IMAGE2D_STORE + 1
assert SH_OP_COUNT == SH_OP_IMAGE2D_ATOMIC_ADD + 1

SH_VREG_NONE            = 0xFFFFFFFF
SH_REG_SPILL_BIT        = 0x80000000
SHIR_V2_MAGIC           = 0x32524953 // "SIR2"
SHIR_FLG_BINDLESS       = 1
SHIR_FLG_SPILL_OK       = 2
SH_FLG_NONUNIFORM       = 1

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

// ---- Portable Shader IR Initialization Descriptor (32 bytes) ----
struct ShaderIrDesc, layout=c
	ops_buf:  u64
	cap:      u32
	local_x:  u32
	local_y:  u32
	local_z:  u32
	num_bufs: u32
	_pad:     u32
end
assert ShaderIrDesc.SIZE == 32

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

// ---- Unbounded ShaderIr v2 Instruction (20 bytes) ----
struct ShaderIrOp2, layout=c
	op:    u16
	flags: u16
	dst:   u32
	src0:  u32
	src1:  u32
	imm32: u32
end
assert ShaderIrOp2.SIZE == 20

// ---- Unbounded ShaderIr v2 Builder (96 bytes, 8-byte aligned) ----
struct ShaderIr2, layout=c
	magic:            u32
	stage:            u16
	flags:            u16
	ops:              u64
	count:            u64
	cap:              u64
	local_x:          u32
	local_y:          u32
	local_z:          u32
	max_vreg:         u32
	num_bufs:         u32
	num_unifs:        u32
	num_texs:         u32
	num_mrts:         u32
	mrt_fmts:         u64
	cf_max_depth:     u32
	shared_bytes:     u32
	push_const_bytes: u32
	spill_bytes:      u32
	cf_cur_depth:     u32
	_pad:             u32
end
assert ShaderIr2.SIZE == 96

// ---- Caller-Owned Backend Lowering Descriptor (48 bytes, 0 hidden allocation) ----
struct ShaderLowerDesc, layout=c
	ir_ptr:        u64
	out_buf:       u64
	out_cap:       u64
	scratch:       u64
	scratch_bytes: u64
	artifact:      u64
end
assert ShaderLowerDesc.SIZE == 48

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
// Machine-Checkable Contracts & Portable Implementation
// ============================================================================
if_abi none
else

	contract eval_dot4
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	region packed_math, align=4
	eval_dot4:
		do
			let op @ abi.arg0, left @ abi.arg1, right @ abi.arg2, sum @ abi.arg3
			let x @ abi.t0, y @ abi.t1, result @ abi.ret0
			while left:32 ~= 0 do
				if op:32 == SH_OP_DOT4_I8 then
					x = sext8(left)
					y = sext8(right)
				else
					x = zext8(left)
					y = zext8(right)
				end
				x:32 *= y:32
				sum:32 += x:32
				left:32 >>= 8
				right:32 >>= 8
			end
			result:32 = sum:32
			ret
		end
	end

	// ---- ShaderIr v2 Contracts (<= 4 args, full 6-ABI parity) ----

	// hydro: function init_v2(ir2: *ShaderIr2, ops_buf: *ShaderIrOp2, cap: u64, stage: u32)
	contract init_v2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function emit_v2(ir2: *ShaderIr2, op_ptr: *const ShaderIrOp2): bool
	contract emit_v2
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function upgrade_v1_to_v2(v1: *const ShaderIr, v2: *ShaderIr2, ops_buf: *ShaderIrOp2, cap: u64): bool
	contract upgrade_v1_to_v2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _ra_touch
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function regalloc_linear_v2(ir2: *const ShaderIr2, hw_avail: u32, reg_map: *u32, scratch_intervals: *u32): (u32, u32)
	contract regalloc_linear_v2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	if_abi win64
	else

		// hydro: function prov_push(sink: *ShaderProvSink, byte_off: u32, byte_len: u32, ir_op_idx: u32, flags: u32)
		contract prov_push
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   none
			clobbers  abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function reg_push(sink: *ShaderProvSink, start_off: u32, end_off: u32, packed: u32, hw_reg: u32)
		contract reg_push
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   none
			clobbers  abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function init(ir: *ShaderIr, ops_buf: *ShaderIrOp, cap: u32, local_x: u32, local_y: u32, local_z: u32): bool
		contract init
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function init_desc(ir: *ShaderIr, desc: *const ShaderIrDesc): bool
		contract init_desc
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function set_num_bufs(ir: *ShaderIr, num_bufs: u32): bool
		contract set_num_bufs
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function emit_op(ir: *ShaderIr, op: u32, dst: u32, src0: u32, src1: u32, imm32: u32): bool
		contract emit_op
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function mov_imm(ir: *ShaderIr, dst_vreg: u32, imm32: u32): bool
		contract mov_imm
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function mov_reg(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract mov_reg
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_ballot(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_ballot
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_count(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_count
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_add(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_add
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_add(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_add
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_add(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_add
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_fadd(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_fadd
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_fadd(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_fadd
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_fadd(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_fadd
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_umin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_umin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_umin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_umin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_umin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_umin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_umax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_umax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_umax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_umax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_umax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_umax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_smin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_smin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_smin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_smin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_smin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_smin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_smax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_smax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_smax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_smax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_smax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_smax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_fmin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_fmin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_fmin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_fmin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_fmin(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_fmin
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_fmax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_fmax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_inclusive_fmax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_inclusive_fmax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_fmax(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_fmax
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_exclusive_count(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_exclusive_count
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_broadcast_first(ir: *ShaderIr, dst_vreg: u32, src_vreg: u32): bool
		contract subgroup_broadcast_first
			inputs abi.arg0, abi.arg1, abi.arg2
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function subgroup_shuffle(ir: *ShaderIr, dst_vreg: u32, value_vreg: u32, lane_vreg: u32): bool
		contract subgroup_shuffle
			inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs abi.ret0
			clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function mov_uniform(ir: *ShaderIr, dst_vreg: u32, uniform_slot: u32): bool
		contract mov_uniform
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function mov_sys(ir: *ShaderIr, dst_vreg: u32, sys_id: u32): bool
		contract mov_sys
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function binop(ir: *ShaderIr, op: u32, dst: u32, src0: u32, src1: u32): bool
		contract binop
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function immop(ir: *ShaderIr, op: u32, dst: u32, src0: u32, imm32: u32): bool
		contract immop
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function store_u32(ir: *ShaderIr, buf_id: u32, byte_off_vreg: u32, val_vreg: u32): bool
		contract store_u32
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function load_u32(ir: *ShaderIr, dst_vreg: u32, buf_id: u32, byte_off_vreg: u32): bool
		contract load_u32
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function end_shader(ir: *ShaderIr): bool
		contract end_shader
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function unop(ir: *ShaderIr, op: u32, dst: u32, src0: u32): bool
		contract unop
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function fma(ir: *ShaderIr, dst: u32, src0: u32, src1: u32, src2: u32): bool
		contract fma
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function dot4_i8(ir: *ShaderIr, dst: u32, src0: u32, src1: u32, src2: u32): bool
		contract dot4_i8
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function dot4_u8(ir: *ShaderIr, dst: u32, src0: u32, src1: u32, src2: u32): bool
		contract dot4_u8
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _ternary
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function emit_if(ir: *ShaderIr, cmptype: u32, cmp: u32, src0: u32, src1: u32): bool
		contract emit_if
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function emit_else(ir: *ShaderIr): bool
		contract emit_else
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function emit_endif(ir: *ShaderIr): bool
		contract emit_endif
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function while_begin(ir: *ShaderIr): bool
		contract while_begin
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function while_cond(ir: *ShaderIr, cmptype: u32, cmp: u32, src0: u32, src1: u32): bool
		contract while_cond
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function while_end(ir: *ShaderIr): bool
		contract while_end
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function bary_f(ir: *ShaderIr, dst_vreg: u32, vpc_slot: u32, is_last: u32): bool
		contract bary_f
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function set_stage(ir: *ShaderIr, stage: u32): bool
		contract set_stage
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg2, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function sample_tex2d(ir: *ShaderIr, dst_base: u32, u_vreg: u32, v_vreg: u32, tex_idx: u32): bool
		contract sample_tex2d
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function sample_tex2d_lz(ir: *ShaderIr, dst_base: u32, u_vreg: u32, v_vreg: u32, tex_idx: u32): bool
		contract sample_tex2d_lz
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function gather_tex2d(ir: *ShaderIr, dst_base: u32, u_vreg: u32, v_vreg: u32, tex_idx: u32, component: u32): bool
		contract gather_tex2d
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function gather_tex2d_lz(ir: *ShaderIr, dst_base: u32, u_vreg: u32, v_vreg: u32, tex_idx: u32, component: u32): bool
		contract gather_tex2d_lz
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function image2d_load(ir: *ShaderIr, dst_base: u32, x_vreg: u32, y_vreg: u32, tex_idx: u32): bool
		contract image2d_load
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function image2d_store(ir: *ShaderIr, val_base: u32, x_vreg: u32, y_vreg: u32, tex_idx: u32): bool
		contract image2d_store
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function image2d_atomic_add(ir: *ShaderIr, dst_vreg: u32, x_vreg: u32, y_vreg: u32, tex_idx: u32, val_vreg: u32): bool
		contract image2d_atomic_add
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function fs_out(ir: *ShaderIr, mrt_idx: u32, fmt: u32): bool
		contract fs_out
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function atomic_add_f32(ir: *ShaderIr, dst_vreg: u32, buf_id: u32, off_vreg: u32, val_vreg: u32): bool
		contract atomic_add_f32
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function atomic_cas_u32(ir: *ShaderIr, dst_vreg: u32, buf_id: u32, off_vreg: u32, expected_vreg: u32, desired_vreg: u32): bool
		contract atomic_cas_u32
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function vs_export_prim_id(ir: *ShaderIr): bool
		contract vs_export_prim_id
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=4

	if_abi win64
	else

		// init(arg0=ir, arg1=ops_buf, arg2=cap, arg3=local_x, arg4=local_y, arg5=local_z) -> ret0=1 ok / 0 invalid
		init:
			do
				let ir @ abi.arg0, ops_buf @ abi.arg1, cap @ abi.arg2
				let lx @ abi.arg3, ly @ abi.arg4, lz @ abi.arg5
				let tmp @ abi.t0, res @ abi.ret0
				if ir == 0 then
					res = 0
					ret
				end
				if lx:32 == 0 then
					res = 0
					ret
				end
				if ly:32 == 0 then
					res = 0
					ret
				end
				if lz:32 == 0 then
					res = 0
					ret
				end
				mem64[ir + ShaderIr.ops] = ops_buf
				tmp:32 = cap:32
				mem64[ir + ShaderIr.cap] = tmp
				tmp = 0
				mem64[ir + ShaderIr.count] = tmp
				mem32[ir + ShaderIr.local_x] = lx:32
				mem32[ir + ShaderIr.local_y] = ly:32
				mem32[ir + ShaderIr.local_z] = lz:32
				mem32[ir + ShaderIr.num_bufs] = tmp:32
				res = 1
				ret
			end

		// init_desc(arg0=ir, arg1=desc) -> ret0=1 ok / 0 invalid
		init_desc:
			do
				let ir @ abi.arg0, desc @ abi.arg1
				let val @ abi.t0, zero_v @ abi.t1, res @ abi.ret0
				if ir == 0 then
					res = 0
					ret
				end
				if desc == 0 then
					res = 0
					ret
				end
				val:32 = mem32[desc + ShaderIrDesc.local_x]
				if val:32 == 0 then
					res = 0
					ret
				end
				val:32 = mem32[desc + ShaderIrDesc.local_y]
				if val:32 == 0 then
					res = 0
					ret
				end
				val:32 = mem32[desc + ShaderIrDesc.local_z]
				if val:32 == 0 then
					res = 0
					ret
				end
				val:32 = mem32[desc + ShaderIrDesc.num_bufs]
				if val:32 >u BUF_MAX then
					res = 0
					ret
				end
				zero_v = 0
				val = mem64[desc + ShaderIrDesc.ops_buf]
				mem64[ir + ShaderIr.ops] = val
				mem64[ir + ShaderIr.count] = zero_v
				val:32 = mem32[desc + ShaderIrDesc.cap]
				mem64[ir + ShaderIr.cap] = val
				val:32 = mem32[desc + ShaderIrDesc.local_x]
				mem32[ir + ShaderIr.local_x] = val:32
				val:32 = mem32[desc + ShaderIrDesc.local_y]
				mem32[ir + ShaderIr.local_y] = val:32
				val:32 = mem32[desc + ShaderIrDesc.local_z]
				mem32[ir + ShaderIr.local_z] = val:32
				val:32 = mem32[desc + ShaderIrDesc.num_bufs]
				mem32[ir + ShaderIr.num_bufs] = val:32
				res = 1
				ret
			end

		// set_num_bufs(arg0=ir, arg1=num_bufs(0..BUF_MAX)) -> ret0=1 ok / 0 fail
		set_num_bufs:
			do
				let ir @ abi.arg0, nb_v @ abi.arg1, cur @ abi.t0, res @ abi.ret0
				if ir == 0 then
					res = 0
					ret
				end
				if nb_v:32 >u BUF_MAX then
					res = 0
					ret
				end
				cur:32 = mem32[ir + ShaderIr.num_bufs]
				cur:32 &= 0xff00
				cur:32 |= nb_v:32
				mem32[ir + ShaderIr.num_bufs] = cur:32
				res = 1
				ret
			end

		// emit_op(arg0=ir, arg1=op, arg2=dst, arg3=src0, arg4=src1, arg5=imm32) -> ret0=1 ok / 0 overflow
		emit_op:
			do
				let ir @ abi.arg0, op_v @ abi.arg1, dst_v @ abi.arg2
				let src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				let cnt @ abi.t0, tmp @ abi.t1, res @ abi.ret0
				if op_v:32 >=u SH_OP_COUNT then
					res = 0
					ret
				end
				if op_v:32 >=u SH_OP_SUBGROUP_BALLOT then
					if op_v:32 <=u SH_OP_SUBGROUP_EXCLUSIVE_FMAX then
						if ir == 0 then
							res = 0
							ret
						end
						tmp:32 = mem8[ir + ShaderIr.num_bufs + 1]
						if tmp:32 ~= SH_STAGE_COMPUTE then
							res = 0
							ret
						end
						if dst_v:32 >=u VREG_MAX then
							res = 0
							ret
						end
						if src0_v:32 >=u VREG_MAX then
							res = 0
							ret
						end
						// Shuffle reads a second source vreg for the lane; the collectives ignore src1.
						if op_v:32 == SH_OP_SUBGROUP_SHUFFLE then
							if src1_v:32 >=u VREG_MAX then
								res = 0
								ret
							end
						end
					end
				end
				if op_v:32 == SH_OP_PACK_UNORM4X8_F32 then
					if dst_v:32 >=u VREG_MAX then
						res = 0
						ret
					end
					if src0_v:32 >=u VREG_MAX - 3 then
						res = 0
						ret
					end
				elseif op_v:32 == SH_OP_SAMPLE_TEX2D then
					if dst_v:32 >=u VREG_MAX - 3 then
						res = 0
						ret
					end
				end
				match op_v
					when SH_OP_SAMPLE_TEX2D_LZ, SH_OP_GATHER_TEX2D, SH_OP_GATHER_TEX2D_LZ, SH_OP_SAMPLE_C_TEX2D, SH_OP_SAMPLE_C_TEX2D_LZ, SH_OP_GATHER_C_TEX2D, SH_OP_GATHER_C_TEX2D_LZ, SH_OP_IMAGE2D_LOAD, SH_OP_IMAGE2D_STORE then
						if ir == 0 then
							res = 0
							ret
						end
						if dst_v:32 >=u VREG_MAX - 3 then
							res = 0
							ret
						end
						if src0_v:32 >=u VREG_MAX then
							res = 0
							ret
						end
						if src1_v:32 >=u VREG_MAX then
							res = 0
							ret
						end
						tmp:32 = TEX_MAX * 4
						if op_v:32 == SH_OP_IMAGE2D_LOAD then
							tmp:32 = TEX_MAX
						elseif op_v:32 == SH_OP_IMAGE2D_STORE then
							tmp:32 = TEX_MAX
						elseif op_v:32 >=u SH_OP_SAMPLE_C_TEX2D then
							tmp:32 = imm_v:32
							tmp:32 &= 255
							if tmp:32 >=u TEX_MAX then
								res = 0
								ret
							end
							tmp:32 = VREG_MAX << 8
						elseif op_v:32 == SH_OP_SAMPLE_TEX2D_LZ then
							tmp:32 = TEX_MAX
						end
						if imm_v:32 >=u tmp:32 then
							res = 0
							ret
						end
					when SH_OP_IMAGE2D_ATOMIC_ADD then
						if ir == 0 then
							res = 0
							ret
						end
						if dst_v:32 >=u VREG_MAX then
							res = 0
							ret
						end
						if src0_v:32 >=u VREG_MAX then
							res = 0
							ret
						end
						if src1_v:32 >=u VREG_MAX then
							res = 0
							ret
						end
						tmp:32 = imm_v:32
						tmp:32 &= 255
						if tmp:32 >=u TEX_MAX then
							res = 0
							ret
						end
						tmp:32 = VREG_MAX << 8
						if imm_v:32 >=u tmp:32 then
							res = 0
							ret
						end
				end
				cnt = mem64[ir + ShaderIr.count]
				tmp = mem64[ir + ShaderIr.cap]
				if cnt >=u tmp then
					res = 0
					ret
				end
				tmp = cnt
				tmp += 1
				mem64[ir + ShaderIr.count] = tmp
				cnt <<= 3
				tmp = mem64[ir + ShaderIr.ops]
				tmp += cnt
				mem8[tmp + ShaderIrOp.op] = op_v:32
				mem8[tmp + ShaderIrOp.dst] = dst_v:32
				mem8[tmp + ShaderIrOp.src0] = src0_v:32
				mem8[tmp + ShaderIrOp.src1] = src1_v:32
				mem32[tmp + ShaderIrOp.imm32] = imm_v:32
				res = 1
				ret
			end

		// mov_imm(arg0=ir, arg1=dst_vreg, arg2=imm32) -> ret0=1 ok / 0 fail
		mov_imm:
			do
				let dst_v @ abi.arg1, imm_in @ abi.arg2
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				imm_arg:32 = imm_in:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_MOV_IMM
				src0_arg:32 = 0
				src1_arg:32 = 0
				tail_invoke emit_op
			end

		// mov_reg(arg0=ir, arg1=dst_vreg, arg2=src_vreg) -> ret0=1 ok / 0 fail
		mov_reg:
			do
				let dst_v @ abi.arg1, src_v @ abi.arg2
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				src0_arg:32 = src_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_MOV_REG
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		subgroup_ballot:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_BALLOT
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_count:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_COUNT
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_add:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_ADD
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_add:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_ADD
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_add:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_ADD
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_fadd:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_FADD
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_fadd:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_FADD
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_fadd:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_FADD
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_umin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_UMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_umin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_UMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_umin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_UMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_umax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_UMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_umax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_UMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_umax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_UMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_smin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_SMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_smin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_SMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_smin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_SMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_smax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_SMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_smax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_SMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_smax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_SMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_fmin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_FMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_fmin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_FMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_fmin:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_FMIN
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_fmax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_FMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_inclusive_fmax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_INCLUSIVE_FMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_fmax:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_FMAX
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_exclusive_count:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_EXCLUSIVE_COUNT
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		subgroup_broadcast_first:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_BROADCAST_FIRST
				src1_v:32 = 0
				imm_v:32 = 0
				tail_invoke emit_op
			end

		// subgroup_shuffle(arg0=ir, arg1=dst_vreg, arg2=value_vreg, arg3=lane_vreg) -> ret0=1 ok / 0 fail
		subgroup_shuffle:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, value_v @ abi.arg3, lane_v @ abi.arg4, imm_v @ abi.arg5
				lane_v:32 = value_v:32
				value_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SUBGROUP_SHUFFLE
				imm_v:32 = 0
				tail_invoke emit_op
			end

		// mov_uniform(arg0=ir, arg1=dst_vreg, arg2=uniform_slot) -> ret0=1 ok / 0 fail
		mov_uniform:
			do
				let dst_v @ abi.arg1, slot_v @ abi.arg2
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if slot_v:32 >=u UNIF_MAX then
					res = 0
					ret
				end
				src0_arg:32 = slot_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_MOV_UNIFORM
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// mov_sys(arg0=ir, arg1=dst_vreg, arg2=sys_id) -> ret0=1 ok / 0 fail
		mov_sys:
			do
				let dst_v @ abi.arg1, sys_v @ abi.arg2
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if sys_v:32 >=u SH_SYS_COUNT then
					res = 0
					ret
				end
				src0_arg:32 = sys_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_MOV_SYS
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// binop(arg0=ir, arg1=op, arg2=dst, arg3=src0, arg4=src1) -> ret0=1 ok / 0 fail
		binop:
			do
				let dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src0_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src1_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// immop(arg0=ir, arg1=op, arg2=dst, arg3=src0, arg4=imm32) -> ret0=1 ok / 0 fail
		immop:
			do
				let dst_v @ abi.arg2, src0_v @ abi.arg3, imm_in @ abi.arg4
				let src1_arg @ abi.arg4, imm_arg @ abi.arg5, res @ abi.ret0
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src0_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				imm_arg:32 = imm_in:32
				src1_arg:32 = 0
				tail_invoke emit_op
			end

		// store_u32(arg0=ir, arg1=buf_id, arg2=byte_off_vreg, arg3=val_vreg) -> ret0=1 ok / 0 fail
		store_u32:
			do
				let ir @ abi.arg0, buf_v @ abi.arg1, off_v @ abi.arg2, val_v @ abi.arg3
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let nb @ abi.t0, res @ abi.ret0
				nb:32 = mem32[ir + ShaderIr.num_bufs]
				nb:32 &= 0xff
				if buf_v:32 >=u nb:32 then
					res = 0
					ret
				end
				if off_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if val_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				src1_arg:32 = val_v:32
				src0_arg:32 = off_v:32
				dst_arg:32 = buf_v:32
				op_arg:32 = SH_OP_STORE_U32
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// load_u32(arg0=ir, arg1=dst_vreg, arg2=buf_id, arg3=byte_off_vreg) -> ret0=1 ok / 0 fail
		load_u32:
			do
				let ir @ abi.arg0, dst_v @ abi.arg1, buf_v @ abi.arg2, off_v @ abi.arg3
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let nb @ abi.t0, res @ abi.ret0
				nb:32 = mem32[ir + ShaderIr.num_bufs]
				nb:32 &= 0xff
				if buf_v:32 >=u nb:32 then
					res = 0
					ret
				end
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if off_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				src1_arg:32 = off_v:32
				src0_arg:32 = buf_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_LOAD_U32
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// end_shader(arg0=ir) -> ret0=1 ok / 0 overflow
		end_shader:
			do
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				op_arg:32 = SH_OP_END
				dst_arg:32 = 0
				src0_arg:32 = 0
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// unop(arg0=ir, arg1=op(FNEG..F32_TO_S32 or FSIN..FFRACT), arg2=dst, arg3=src0) -> ret0=1 ok / 0 fail
		unop:
			do
				let op_v @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3
				let src1_arg @ abi.arg4, imm_arg @ abi.arg5, res @ abi.ret0
				if op_v:32 <u SH_OP_FNEG then
					res = 0
					ret
				end
				if op_v:32 >u SH_OP_F32_TO_S32 then
					if op_v:32 ~= SH_OP_FSAT then
						if op_v:32 <u SH_OP_FSIN then
							res = 0
							ret
						end
						if op_v:32 >u SH_OP_FFRACT then
							res = 0
							ret
						end
					end
				end
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src0_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// fma(arg0=ir, arg1=dst, arg2=src0, arg3=src1, arg4=src2) -> ret0=1 ok / 0 fail
		fma:
			do
				let opcode @ abi.arg5
				opcode:32 = SH_OP_FMA
				tail_invoke _ternary
			end

		dot4_i8:
			do
				let opcode @ abi.arg5
				opcode:32 = SH_OP_DOT4_I8
				tail_invoke _ternary
			end

		dot4_u8:
			do
				let opcode @ abi.arg5
				opcode:32 = SH_OP_DOT4_U8
				tail_invoke _ternary
			end

		_ternary:
			do
				let opcode @ abi.t0
				let kind @ abi.arg5
				let dst_v @ abi.arg1, src0_v @ abi.arg2, src1_v @ abi.arg3, src2_v @ abi.arg4
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				opcode:32 = kind:32
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src0_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src1_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src2_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				imm_arg:32 = src2_v:32
				src1_arg:32 = src1_v:32
				src0_arg:32 = src0_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = opcode:32
				tail_invoke emit_op
			end

		// emit_if(arg0=ir, arg1=cmptype, arg2=cmp, arg3=src0, arg4=src1) -> ret0=1 ok / 0 fail
		emit_if:
			do
				let cmptype_v @ abi.arg1, cmp_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, imm_arg @ abi.arg5, res @ abi.ret0
				if cmptype_v:32 >=u SH_CMPTYPE_COUNT then
					res = 0
					ret
				end
				if cmp_v:32 >=u SH_CMP_COUNT then
					res = 0
					ret
				end
				if src0_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src1_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				imm_arg:32 = cmptype_v:32
				imm_arg:32 <<= 8
				imm_arg:32 |= cmp_v:32
				dst_arg:32 = 0
				op_arg:32 = SH_OP_IF
				tail_invoke emit_op
			end

		// emit_else(arg0=ir) -> ret0=1 ok / 0 fail
		emit_else:
			do
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				op_arg:32 = SH_OP_ELSE
				dst_arg:32 = 0
				src0_arg:32 = 0
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// emit_endif(arg0=ir) -> ret0=1 ok / 0 fail
		emit_endif:
			do
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				op_arg:32 = SH_OP_ENDIF
				dst_arg:32 = 0
				src0_arg:32 = 0
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// while_begin(arg0=ir) -> ret0=1 ok / 0 fail
		while_begin:
			do
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				op_arg:32 = SH_OP_WHILE_BEGIN
				dst_arg:32 = 0
				src0_arg:32 = 0
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// while_cond(arg0=ir, arg1=cmptype, arg2=cmp, arg3=src0, arg4=src1) -> ret0=1 ok / 0 fail
		while_cond:
			do
				let cmptype_v @ abi.arg1, cmp_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, imm_arg @ abi.arg5, res @ abi.ret0
				if cmptype_v:32 >=u SH_CMPTYPE_COUNT then
					res = 0
					ret
				end
				if cmp_v:32 >=u SH_CMP_COUNT then
					res = 0
					ret
				end
				if src0_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if src1_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				imm_arg:32 = cmptype_v:32
				imm_arg:32 <<= 8
				imm_arg:32 |= cmp_v:32
				dst_arg:32 = 0
				op_arg:32 = SH_OP_WHILE_COND
				tail_invoke emit_op
			end

		// while_end(arg0=ir) -> ret0=1 ok / 0 fail
		while_end:
			do
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				op_arg:32 = SH_OP_WHILE_END
				dst_arg:32 = 0
				src0_arg:32 = 0
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// bary_f(arg0=ir, arg1=dst_vreg, arg2=vpc_slot, arg3=is_last) -> ret0=1 ok / 0 fail
		bary_f:
			do
				let dst_v @ abi.arg1, slot_v @ abi.arg2, is_last @ abi.arg3
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if slot_v:32 >=u 64 then
					res = 0
					ret
				end
				imm_arg:32 = is_last:32
				imm_arg:32 &= 1
				src0_arg:32 = slot_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_BARY_F
				src1_arg:32 = 0
				tail_invoke emit_op
			end

		// set_stage(arg0=ir, arg1=stage(0..2)) -> ret0=1 ok / 0 fail
		set_stage:
			do
				let ir @ abi.arg0, stage_v @ abi.arg1, nb @ abi.arg2, tmp @ abi.t0, res @ abi.ret0
				if ir == 0 then
					res = 0
					ret
				end
				if stage_v:32 >=u SH_STAGE_COUNT then
					res = 0
					ret
				end
				if stage_v:32 ~= SH_STAGE_COMPUTE then
					let remaining @ abi.t1
					remaining = mem64[ir + ShaderIr.count]
					tmp = mem64[ir + ShaderIr.ops]
					while remaining ~= 0 do
						nb:32 = mem8[tmp + ShaderIrOp.op]
						if nb:32 >=u SH_OP_SUBGROUP_BALLOT then
							if nb:32 <=u SH_OP_SUBGROUP_EXCLUSIVE_FMAX then
								res = 0
								ret
							end
						end
						tmp += ShaderIrOp.SIZE
						remaining -= 1
					end
				end
				nb:32 = mem32[ir + ShaderIr.num_bufs]
				nb:32 &= 0xff
				tmp:32 = stage_v:32
				tmp:32 <<= 8
				nb:32 |= tmp:32
				mem32[ir + ShaderIr.num_bufs] = nb:32
				res = 1
				ret
			end

		// sample_tex2d(arg0=ir, arg1=dst_base(0..124), arg2=u_vreg, arg3=v_vreg, arg4=tex_idx(0..15)) -> ret0=1 ok / 0 fail
		sample_tex2d:
			do
				let dst_v @ abi.arg1, u_v @ abi.arg2, v_v @ abi.arg3, tex_v @ abi.arg4
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if dst_v:32 >=u VREG_MAX - 3 then
					res = 0
					ret
				end
				if u_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if v_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if tex_v:32 >=u TEX_MAX then
					res = 0
					ret
				end
				imm_arg:32 = tex_v:32
				src1_arg:32 = v_v:32
				src0_arg:32 = u_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_SAMPLE_TEX2D
				tail_invoke emit_op
			end

		sample_tex2d_lz:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				imm_v:32 = src1_v:32
				src1_v:32 = src0_v:32
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_SAMPLE_TEX2D_LZ
				tail_invoke emit_op
			end

		gather_tex2d:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				let res @ abi.ret0
				if src1_v:32 >=u TEX_MAX then
					res = 0
					ret
				end
				if imm_v:32 >=u 4 then
					res = 0
					ret
				end
				imm_v:32 <<= 4
				imm_v:32 |= src1_v:32
				src1_v:32 = src0_v:32
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_GATHER_TEX2D
				tail_invoke emit_op
			end

		gather_tex2d_lz:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				let res @ abi.ret0
				if src1_v:32 >=u TEX_MAX then
					res = 0
					ret
				end
				if imm_v:32 >=u 4 then
					res = 0
					ret
				end
				imm_v:32 <<= 4
				imm_v:32 |= src1_v:32
				src1_v:32 = src0_v:32
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_GATHER_TEX2D_LZ
				tail_invoke emit_op
			end

		// image2d_load(arg0=ir, arg1=dst_base(0..124), arg2=x_vreg, arg3=y_vreg, arg4=tex_idx(0..15)) -> ret0=1 ok / 0 fail
		image2d_load:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				imm_v:32 = src1_v:32
				src1_v:32 = src0_v:32
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_IMAGE2D_LOAD
				tail_invoke emit_op
			end

		// image2d_store(arg0=ir, arg1=val_base(0..124), arg2=x_vreg, arg3=y_vreg, arg4=tex_idx(0..15)) -> ret0=1 ok / 0 fail
		image2d_store:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				imm_v:32 = src1_v:32
				src1_v:32 = src0_v:32
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_IMAGE2D_STORE
				tail_invoke emit_op
			end

		// image2d_atomic_add(arg0=ir, arg1=dst_vreg, arg2=x_vreg, arg3=y_vreg, arg4=tex_idx(0..15), arg5=val_vreg) -> ret0=1 ok / 0 fail
		image2d_atomic_add:
			do
				let opcode @ abi.arg1, dst_v @ abi.arg2, src0_v @ abi.arg3, src1_v @ abi.arg4, imm_v @ abi.arg5
				let res @ abi.ret0
				if src1_v:32 >=u TEX_MAX then
					res = 0
					ret
				end
				if imm_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				imm_v:32 <<= 8
				imm_v:32 |= src1_v:32
				src1_v:32 = src0_v:32
				src0_v:32 = dst_v:32
				dst_v:32 = opcode:32
				opcode:32 = SH_OP_IMAGE2D_ATOMIC_ADD
				tail_invoke emit_op
			end

		// fs_out(arg0=ir, arg1=mrt_idx(0..7), arg2=fmt(0..2)) -> ret0=1 ok / 0 fail
		fs_out:
			do
				let mrt_v @ abi.arg1, fmt_v @ abi.arg2
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let res @ abi.ret0
				if mrt_v:32 >=u SH_MRT_MAX_EXT then
					res = 0
					ret
				end
				if fmt_v:32 >=u SH_MRT_FMT_COUNT then
					res = 0
					ret
				end
				src0_arg:32 = fmt_v:32
				dst_arg:32 = mrt_v:32
				op_arg:32 = SH_OP_FS_OUT
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// atomic_add_f32(arg0=ir, arg1=dst_vreg, arg2=buf_id, arg3=off_vreg, arg4=val_vreg) -> ret0=1 ok / 0 fail
		atomic_add_f32:
			do
				let ir @ abi.arg0, dst_v @ abi.arg1, bid @ abi.arg2, off_v @ abi.arg3, val_v @ abi.arg4
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let nb @ abi.t0, res @ abi.ret0
				if ir == 0 then
					res = 0
					ret
				end
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if off_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if val_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				nb:32 = mem32[ir + ShaderIr.num_bufs]
				nb:32 &= 0xff
				if bid:32 >=u nb:32 then
					res = 0
					ret
				end
				imm_arg:32 = bid:32
				src1_arg:32 = val_v:32
				src0_arg:32 = off_v:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_ATOMIC_ADD_F32
				tail_invoke emit_op
			end

		// atomic_cas_u32(arg0=ir, arg1=dst_vreg, arg2=buf_id, arg3=off_vreg, arg4=expected_vreg, arg5=desired_vreg) -> ret0=1 ok / 0 fail
		atomic_cas_u32:
			do
				let ir @ abi.arg0, dst_v @ abi.arg1, bid @ abi.arg2, off_v @ abi.arg3, exp_v @ abi.arg4, des_v @ abi.arg5
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				let nb @ abi.t0, tmp @ abi.t1, res @ abi.ret0
				if ir == 0 then
					res = 0
					ret
				end
				if dst_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if off_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if exp_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				if des_v:32 >=u VREG_MAX then
					res = 0
					ret
				end
				nb:32 = mem32[ir + ShaderIr.num_bufs]
				nb:32 &= 0xff
				if bid:32 >=u nb:32 then
					res = 0
					ret
				end
				tmp:32 = bid:32
				tmp:32 <<= 8
				imm_arg:32 |= tmp:32
				dst_arg:32 = dst_v:32
				op_arg:32 = SH_OP_ATOMIC_CAS_U32
				tail_invoke emit_op
			end

		// vs_export_prim_id(arg0=ir) -> ret0=1 ok / 0 fail
		vs_export_prim_id:
			do
				let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
				op_arg:32 = SH_OP_VS_EXPORT_PRIM_ID
				dst_arg:32 = 0
				src0_arg:32 = 0
				src1_arg:32 = 0
				imm_arg:32 = 0
				tail_invoke emit_op
			end

		// prov_push(arg0=ShaderProvSink*_or_0, arg1=byte_off, arg2=byte_len, arg3=ir_op_idx, arg4=flags)
		prov_push:
			do
				let sink @ abi.arg0, byte_off @ abi.arg1, byte_len @ abi.arg2, ir_op_idx @ abi.arg3, flg_v @ abi.arg4
				let rec_ptr @ abi.arg5, cnt @ abi.t0, tmp @ abi.t1
				if sink == 0 then
					ret
				end
				rec_ptr = mem64[sink + ShaderProvSink.recs]
				if rec_ptr == 0 then
					ret
				end
				cnt = mem64[sink + ShaderProvSink.rec_cnt]
				tmp = mem64[sink + ShaderProvSink.rec_cap]
				if cnt >=u tmp then
					ret
				end
				tmp = cnt
				tmp <<= 4
				rec_ptr += tmp
				mem32[rec_ptr + ShaderProvRec.byte_off] = byte_off:32
				mem32[rec_ptr + ShaderProvRec.byte_len] = byte_len:32
				mem32[rec_ptr + ShaderProvRec.ir_op_idx] = ir_op_idx:32
				mem32[rec_ptr + ShaderProvRec.flags] = flg_v:32
				cnt += 1
				mem64[sink + ShaderProvSink.rec_cnt] = cnt
				ret
			end

		// reg_push(arg0=ShaderProvSink*_or_0, arg1=start_off, arg2=end_off, arg3=vreg|(cls<<16)|(flg<<24), arg4=hw_reg)
		reg_push:
			do
				let sink @ abi.arg0, start_off @ abi.arg1, end_off @ abi.arg2, packed_v @ abi.arg3, hw_reg @ abi.arg4
				let reg_ptr @ abi.arg5, cnt @ abi.t0, tmp @ abi.t1
				if sink == 0 then
					ret
				end
				reg_ptr = mem64[sink + ShaderProvSink.regs]
				if reg_ptr == 0 then
					ret
				end
				cnt = mem64[sink + ShaderProvSink.reg_cnt]
				tmp = mem64[sink + ShaderProvSink.reg_cap]
				if cnt >=u tmp then
					ret
				end
				tmp = cnt
				tmp <<= 4
				reg_ptr += tmp
				mem32[reg_ptr + ShaderRegRec.start_off] = start_off:32
				mem32[reg_ptr + ShaderRegRec.end_off] = end_off:32
				mem32[reg_ptr + ShaderRegRec.vreg] = packed_v:32
				mem32[reg_ptr + ShaderRegRec.hw_reg] = hw_reg:32
				cnt += 1
				mem64[sink + ShaderProvSink.reg_cnt] = cnt
				ret
			end
	end

	// ============================================================================
	// ShaderIr v2 Implementation (all 6 ABIs, <= 4 args, pin-safe, freestanding)
	// ============================================================================

	// init_v2(arg0=ir2, arg1=ops_buf, arg2=cap, arg3=stage)
	init_v2:
		do
			let ir2 @ abi.arg0, ops_buf @ abi.arg1, cap_v @ abi.arg2, stage_v @ abi.arg3
			let tmp @ abi.t0
			if ir2 == 0 then
				ret
			end
			tmp:32 = SHIR_V2_MAGIC >> 16
			tmp:32 <<= 8
			tmp:32 += (SHIR_V2_MAGIC >> 8) & 0xff
			tmp:32 <<= 8
			tmp:32 += SHIR_V2_MAGIC & 0xff
			mem32[ir2 + ShaderIr2.magic] = tmp:32
			mem16[ir2 + ShaderIr2.stage] = stage_v:32
			tmp = 0
			mem16[ir2 + ShaderIr2.flags] = tmp:32
			mem64[ir2 + ShaderIr2.ops] = ops_buf
			mem64[ir2 + ShaderIr2.count] = tmp
			mem64[ir2 + ShaderIr2.cap] = cap_v
			mem32[ir2 + ShaderIr2.max_vreg] = tmp:32
			mem32[ir2 + ShaderIr2.num_bufs] = tmp:32
			mem32[ir2 + ShaderIr2.num_unifs] = tmp:32
			mem32[ir2 + ShaderIr2.num_texs] = tmp:32
			mem32[ir2 + ShaderIr2.num_mrts] = tmp:32
			mem64[ir2 + ShaderIr2.mrt_fmts] = tmp
			mem32[ir2 + ShaderIr2.cf_max_depth] = tmp:32
			mem32[ir2 + ShaderIr2.shared_bytes] = tmp:32
			mem32[ir2 + ShaderIr2.push_const_bytes] = tmp:32
			mem32[ir2 + ShaderIr2.spill_bytes] = tmp:32
			mem32[ir2 + ShaderIr2.cf_cur_depth] = tmp:32
			mem32[ir2 + ShaderIr2._pad] = tmp:32
			tmp:32 = 1
			mem32[ir2 + ShaderIr2.local_x] = tmp:32
			mem32[ir2 + ShaderIr2.local_y] = tmp:32
			mem32[ir2 + ShaderIr2.local_z] = tmp:32
			ret
		end

	// emit_v2(arg0=ir2, arg1=op_ptr) -> ret0=1 ok / 0 fail
	emit_v2:
		do
			let ir2 @ abi.arg0, op_p @ abi.arg1
			let op_v @ abi.arg2, tmp @ abi.arg3
			let val @ abi.t0, cur @ abi.t1, res @ abi.ret0
			if ir2 == 0 then
				res = 0
				ret
			end
			if op_p == 0 then
				res = 0
				ret
			end
			val:32 = mem32[ir2 + ShaderIr2.magic]
			cur:32 = SHIR_V2_MAGIC >> 16
			cur:32 <<= 8
			cur:32 += (SHIR_V2_MAGIC >> 8) & 0xff
			cur:32 <<= 8
			cur:32 += SHIR_V2_MAGIC & 0xff
			if val:32 ~= cur:32 then
				res = 0
				ret
			end
			val = mem64[ir2 + ShaderIr2.count]
			cur = mem64[ir2 + ShaderIr2.cap]
			if val >=u cur then
				res = 0
				ret
			end
			tmp = mem64[ir2 + ShaderIr2.ops]
			if tmp == 0 then
				res = 0
				ret
			end
			op_v:32 = mem16[op_p + ShaderIrOp2.op]
			if op_v:32 >=u SH_OP_COUNT then
				res = 0
				ret
			end
			// These operations require the classic RDNA2 texture table, not bindless V2.
			match op_v
				when SH_OP_GATHER_TEX2D, SH_OP_GATHER_TEX2D_LZ, SH_OP_SAMPLE_TEX2D_LZ, SH_OP_SAMPLE_C_TEX2D, SH_OP_SAMPLE_C_TEX2D_LZ, SH_OP_GATHER_C_TEX2D, SH_OP_GATHER_C_TEX2D_LZ then
					res = 0
					ret
			end
			if op_v:32 >=u SH_OP_SUBGROUP_BALLOT then
				if op_v:32 <=u SH_OP_SUBGROUP_EXCLUSIVE_FMAX then
					cur:32 = mem16[ir2 + ShaderIr2.stage]
					if cur:32 ~= SH_STAGE_COMPUTE then
						res = 0
						ret
					end
					// dst and src0 are required; only shuffle also consumes src1.
					cur:32 = mem32[op_p + ShaderIrOp2.dst]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.src0]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					if op_v:32 == SH_OP_SUBGROUP_SHUFFLE then
						cur:32 = mem32[op_p + ShaderIrOp2.src1]
						cur:32 += 1
						if cur:32 == 0 then
							res = 0
							ret
						end
					end
				end
			end
			if op_v:32 == SH_OP_SAMPLE_TEX2D then
				cur:32 = mem32[op_p + ShaderIrOp2.dst]
				cur:32 += 4
				if cur:32 <u 4 then
					res = 0
					ret
				end
			elseif op_v:32 == SH_OP_SAMPLE_BINDLESS_2D then
				cur:32 = mem32[op_p + ShaderIrOp2.dst]
				cur:32 += 4
				if cur:32 <u 4 then
					res = 0
					ret
				end
			elseif op_v:32 == SH_OP_PACK_UNORM4X8_F32 then
				cur:32 = mem32[op_p + ShaderIrOp2.src0]
				cur:32 += 4
				if cur:32 <u 4 then
					res = 0
					ret
				end
			elseif op_v:32 == SH_OP_LOAD_PC_U32 then
				cur:32 = mem32[op_p + ShaderIrOp2.imm32]
				cur:32 += 4
				if cur:32 <u 4 then
					res = 0
					ret
				end
			elseif op_v:32 >=u SH_OP_GATHER_BINDLESS_2D then
				if op_v:32 <=u SH_OP_GATHER_C_BINDLESS_2D then
					cur:32 = mem32[op_p + ShaderIrOp2.dst]
					cur:32 += 4
					if cur:32 <u 4 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.src0]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.src1]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem16[op_p + ShaderIrOp2.flags]
					if op_v:32 == SH_OP_GATHER_BINDLESS_2D then
						cur:32 >>= 3
						if cur:32 ~= 0 then
							res = 0
							ret
						end
					else
						cur:32 &= 0xe
						if cur:32 ~= 0 then
							res = 0
							ret
						end
					end
				elseif op_v:32 <=u SH_OP_IMAGE2D_STORE then
					cur:32 = mem32[op_p + ShaderIrOp2.dst]
					cur:32 += 4
					if cur:32 <u 4 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.src0]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.src1]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.imm32]
					if cur:32 >=u TEX_MAX then
						res = 0
						ret
					end
				elseif op_v:32 == SH_OP_IMAGE2D_ATOMIC_ADD then
					cur:32 = mem32[op_p + ShaderIrOp2.dst]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.src0]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.src1]
					cur:32 += 1
					if cur:32 == 0 then
						res = 0
						ret
					end
					cur:32 = mem32[op_p + ShaderIrOp2.imm32]
					cur:32 &= 0xff
					if cur:32 >=u TEX_MAX then
						res = 0
						ret
					end
				end
			end
			// dst_ptr = ops + count * 20 = ops + (count << 4) + (count << 2)
			cur = val
			cur += 1
			mem64[ir2 + ShaderIr2.count] = cur
			cur = val
			cur <<= 4
			val <<= 2
			cur += val
			tmp += cur
			// Copy 20-byte ShaderIrOp2
			val:32 = mem32[op_p + 0]
			mem32[tmp + 0] = val:32
			val:32 = mem32[op_p + 4]
			mem32[tmp + 4] = val:32
			val:32 = mem32[op_p + 8]
			mem32[tmp + 8] = val:32
			val:32 = mem32[op_p + 12]
			mem32[tmp + 12] = val:32
			val:32 = mem32[op_p + 16]
			mem32[tmp + 16] = val:32

			// ---- Resource & metadata tracking (zero fixed caps) ----
			if op_v:32 == SH_OP_MOV_UNIFORM then
				val:32 = mem32[op_p + ShaderIrOp2.src0]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_unifs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_unifs] = val:32
				end
			elseif op_v:32 == SH_OP_STORE_U32 then
				val:32 = mem32[op_p + ShaderIrOp2.dst]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_bufs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_bufs] = val:32
				end
			elseif op_v:32 == SH_OP_LOAD_U32 then
				val:32 = mem32[op_p + ShaderIrOp2.src0]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_bufs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_bufs] = val:32
				end
			elseif op_v:32 == SH_OP_ATOMIC_ADD_U32 then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_bufs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_bufs] = val:32
				end
			elseif op_v:32 == SH_OP_ATOMIC_ADD_F32 then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_bufs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_bufs] = val:32
				end
			elseif op_v:32 == SH_OP_ATOMIC_CAS_U32 then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 >>= 8
				val:32 &= 0xff
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_bufs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_bufs] = val:32
				end
			elseif op_v:32 == SH_OP_SAMPLE_TEX2D then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_texs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_texs] = val:32
				end
			elseif op_v:32 == SH_OP_IMAGE2D_LOAD then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_texs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_texs] = val:32
				end
			elseif op_v:32 == SH_OP_IMAGE2D_STORE then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_texs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_texs] = val:32
				end
			elseif op_v:32 == SH_OP_IMAGE2D_ATOMIC_ADD then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 &= 0xff
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_texs]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_texs] = val:32
				end
			elseif op_v:32 == SH_OP_FS_OUT then
				val:32 = mem32[op_p + ShaderIrOp2.dst]
				tmp:32 = val:32
				val:32 += 1
				cur:32 = mem32[ir2 + ShaderIr2.num_mrts]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.num_mrts] = val:32
				end
				if tmp:32 <u 16 then
					val:32 = mem32[op_p + ShaderIrOp2.src0]
					val:32 &= 0xf
					cur = 0xf
					while tmp:32 >u 0 do
						val <<= 4
						cur <<= 4
						tmp:32 -= 1
					end
					tmp = mem64[ir2 + ShaderIr2.mrt_fmts]
					cur = ~cur
					tmp &= cur
					tmp |= val
					mem64[ir2 + ShaderIr2.mrt_fmts] = tmp
				end
			elseif op_v:32 == SH_OP_IF then
				val:32 = mem32[ir2 + ShaderIr2.cf_cur_depth]
				val:32 += 1
				mem32[ir2 + ShaderIr2.cf_cur_depth] = val:32
				cur:32 = mem32[ir2 + ShaderIr2.cf_max_depth]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.cf_max_depth] = val:32
				end
			elseif op_v:32 == SH_OP_WHILE_BEGIN then
				val:32 = mem32[ir2 + ShaderIr2.cf_cur_depth]
				val:32 += 1
				mem32[ir2 + ShaderIr2.cf_cur_depth] = val:32
				cur:32 = mem32[ir2 + ShaderIr2.cf_max_depth]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.cf_max_depth] = val:32
				end
			elseif op_v:32 == SH_OP_ENDIF then
				val:32 = mem32[ir2 + ShaderIr2.cf_cur_depth]
				if val:32 >u 0 then
					val:32 -= 1
					mem32[ir2 + ShaderIr2.cf_cur_depth] = val:32
				end
			elseif op_v:32 == SH_OP_WHILE_END then
				val:32 = mem32[ir2 + ShaderIr2.cf_cur_depth]
				if val:32 >u 0 then
					val:32 -= 1
					mem32[ir2 + ShaderIr2.cf_cur_depth] = val:32
				end
			elseif op_v:32 == SH_OP_SHARED_BYTES then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				cur:32 = mem32[ir2 + ShaderIr2.shared_bytes]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.shared_bytes] = val:32
				end
			elseif op_v:32 == SH_OP_LOAD_PC_U32 then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 += 4
				cur:32 = mem32[ir2 + ShaderIr2.push_const_bytes]
				if val:32 >u cur:32 then
					mem32[ir2 + ShaderIr2.push_const_bytes] = val:32
				end
			end

			if op_v:32 >=u SH_OP_LOAD_PC_U32 then
				if op_v:32 <=u SH_OP_STORE_BDA_U32 then
					val:32 = mem16[ir2 + ShaderIr2.flags]
					val:32 |= SHIR_FLG_BINDLESS
					mem16[ir2 + ShaderIr2.flags] = val:32
				end
			end
			if op_v:32 >=u SH_OP_GATHER_BINDLESS_2D then
				if op_v:32 <=u SH_OP_GATHER_C_BINDLESS_2D then
					val:32 = mem16[ir2 + ShaderIr2.flags]
					val:32 |= SHIR_FLG_BINDLESS
					mem16[ir2 + ShaderIr2.flags] = val:32
				end
			end

			// ---- max_vreg tracking (zero fixed caps) ----
			cur:32 = mem32[ir2 + ShaderIr2.max_vreg]

			// 1) dst vreg check
			tmp:32 = 1
			if op_v:32 == SH_OP_END then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_STORE_U32 then
				tmp:32 = 0
			elseif op_v:32 >=u SH_OP_IF then
				if op_v:32 <=u SH_OP_WHILE_END then
					tmp:32 = 0
				elseif op_v:32 == SH_OP_STORE_SHARED_U32 then
					tmp:32 = 0
				elseif op_v:32 == SH_OP_BARRIER then
					tmp:32 = 0
				elseif op_v:32 == SH_OP_SHARED_BYTES then
					tmp:32 = 0
				elseif op_v:32 == SH_OP_FS_OUT then
					tmp:32 = 0
				elseif op_v:32 == SH_OP_VS_EXPORT_PRIM_ID then
					tmp:32 = 0
				end
			end
			if tmp:32 ~= 0 then
				val:32 = mem32[op_p + ShaderIrOp2.dst]
				tmp:32 = val:32
				tmp:32 += 1
				if tmp:32 ~= 0 then
					if op_v:32 == SH_OP_SAMPLE_TEX2D then
						val:32 += 3
					elseif op_v:32 == SH_OP_SAMPLE_BINDLESS_2D then
						val:32 += 3
					elseif op_v:32 >=u SH_OP_GATHER_BINDLESS_2D then
						if op_v:32 <=u SH_OP_IMAGE2D_STORE then
							val:32 += 3
						end
					end
					if val:32 >u cur:32 then
						cur:32 = val:32
					end
				end
			end

			// 2) src0 vreg check
			tmp:32 = 1
			if op_v:32 <=u SH_OP_MOV_SYS then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_LOAD_U32 then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_ELSE then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_ENDIF then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_WHILE_BEGIN then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_WHILE_END then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_BARRIER then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_SHARED_BYTES then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_BARY_F then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_FS_OUT then
				tmp:32 = 0
			elseif op_v:32 == SH_OP_VS_EXPORT_PRIM_ID then
				tmp:32 = 0
			end
			if tmp:32 ~= 0 then
				val:32 = mem32[op_p + ShaderIrOp2.src0]
				tmp:32 = val:32
				tmp:32 += 1
				if tmp:32 ~= 0 then
					if op_v:32 == SH_OP_PACK_UNORM4X8_F32 then
						val:32 += 3
					end
					if val:32 >u cur:32 then
						cur:32 = val:32
					end
				end
			end

			// 3) src1 vreg check
			tmp:32 = 0
			if op_v:32 == SH_OP_DOT4_I8 then
				tmp:32 = 1
			elseif op_v:32 == SH_OP_DOT4_U8 then
				tmp:32 = 1
			elseif op_v:32 == SH_OP_SUBGROUP_SHUFFLE then
				tmp:32 = 1
			elseif op_v:32 >=u SH_OP_GATHER_BINDLESS_2D then
				if op_v:32 <=u SH_OP_IMAGE2D_ATOMIC_ADD then
					tmp:32 = 1
				end
			elseif op_v:32 >=u SH_OP_ADD_U32 then
				if op_v:32 <=u SH_OP_XOR_U32 then
					tmp:32 = 1
				elseif op_v:32 == SH_OP_STORE_U32 then
					tmp:32 = 1
				elseif op_v:32 == SH_OP_LOAD_U32 then
					tmp:32 = 1
				elseif op_v:32 >=u SH_OP_FADD then
					if op_v:32 <=u SH_OP_FMA then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_IF then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_WHILE_COND then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_STORE_SHARED_U32 then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_ATOMIC_ADD_U32 then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_SAMPLE_TEX2D then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_SELECT then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_PACK_F16 then
						tmp:32 = 1
					elseif op_v:32 == SH_OP_CMP then
						tmp:32 = 1
					elseif op_v:32 >=u SH_OP_FMAMK then
						if op_v:32 <=u SH_OP_FNMA then
							tmp:32 = 1
						elseif op_v:32 == SH_OP_ATOMIC_ADD_F32 then
							tmp:32 = 1
						elseif op_v:32 == SH_OP_ATOMIC_CAS_U32 then
							tmp:32 = 1
						elseif op_v:32 >=u SH_OP_MIN_U32 then
							if op_v:32 <=u SH_OP_MAX_S32 then
								tmp:32 = 1
							elseif op_v:32 >=u SH_OP_LOAD_BINDLESS_U32 then
								if op_v:32 <=u SH_OP_STORE_BDA_U32 then
									tmp:32 = 1
								end
							end
						end
					end
				end
			end
			if tmp:32 ~= 0 then
				val:32 = mem32[op_p + ShaderIrOp2.src1]
				tmp:32 = val:32
				tmp:32 += 1
				if tmp:32 ~= 0 then
					if val:32 >u cur:32 then
						cur:32 = val:32
					end
				end
			end

			// 4) imm32-encoded vreg check
			if op_v:32 == SH_OP_DOT4_I8 then
				goto .op_v_ternary
			elseif op_v:32 == SH_OP_DOT4_U8 then
				goto .op_v_ternary
			elseif op_v:32 == SH_OP_SELECT then
				goto .op_v_ternary
			elseif op_v:32 == SH_OP_FNMA then
				goto .op_v_ternary
			elseif op_v:32 == SH_OP_FMA then
				.op_v_ternary:
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				tmp:32 = val:32
				tmp:32 += 1
				if tmp:32 ~= 0 then
					if val:32 >u cur:32 then
						cur:32 = val:32
					end
				end
			elseif op_v:32 == SH_OP_ATOMIC_CAS_U32 then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 &= 0xff
				if val:32 >u cur:32 then
					cur:32 = val:32
				end
			elseif op_v:32 == SH_OP_ATOMIC_BINDLESS_U32 then
				val:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 &= 0xffffff
				if val:32 >u cur:32 then
					cur:32 = val:32
				end
			elseif op_v:32 == SH_OP_ATOMIC_CAS_BINDLESS then
				tmp:32 = mem32[op_p + ShaderIrOp2.imm32]
				val:32 = tmp:32
				val:32 &= 0xffff
				if val:32 >u cur:32 then
					cur:32 = val:32
				end
				val:32 = tmp:32
				val:32 >>= 16
				if val:32 >u cur:32 then
					cur:32 = val:32
				end
			elseif op_v:32 == SH_OP_SAMPLE_BINDLESS_2D then
				goto .op_v_bindless_tex
			elseif op_v:32 >=u SH_OP_GATHER_BINDLESS_2D then
				if op_v:32 <=u SH_OP_GATHER_C_BINDLESS_2D then
					.op_v_bindless_tex:
					tmp:32 = mem32[op_p + ShaderIrOp2.imm32]
					val:32 = tmp:32
					val:32 &= 0xffff
					if val:32 >u cur:32 then
						cur:32 = val:32
					end
					val:32 = tmp:32
					val:32 >>= 16
					if val:32 >u cur:32 then
						cur:32 = val:32
					end
					if op_v:32 >=u SH_OP_SAMPLE_C_BINDLESS_2D then
						val:32 = mem16[op_p + ShaderIrOp2.flags]
						val:32 >>= 4
						if val:32 >u cur:32 then
							cur:32 = val:32
						end
					end
				elseif op_v:32 == SH_OP_IMAGE2D_ATOMIC_ADD then
					val:32 = mem32[op_p + ShaderIrOp2.imm32]
					val:32 >>= 8
					if val:32 >u cur:32 then
						cur:32 = val:32
					end
				end
			end

			mem32[ir2 + ShaderIr2.max_vreg] = cur:32
			res = 1
			ret
		end

	// upgrade_v1_to_v2(arg0=v1, arg1=v2, arg2=ops_buf, arg3=cap) -> ret0=1 ok / 0 fail
	upgrade_v1_to_v2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let v1_s @ abi.s0, v2_s @ abi.s1, cnt_s @ abi.s2, v1ops_s @ abi.s3, idx_s @ abi.s4
			let tmp @ abi.t0, val @ abi.t1, res @ abi.ret0
			if a0 == 0 then
				res = 0
				ret
			end
			if a1 == 0 then
				res = 0
				ret
			end
			if a2 == 0 then
				res = 0
				ret
			end
			tmp = mem64[a0 + ShaderIr.count]
			if tmp >u a3 then
				res = 0
				ret
			end
			val = mem64[a0 + ShaderIr.ops]
			if tmp ~= 0 then
				if val == 0 then
					res = 0
					ret
				end
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_op: u8[24]), align 16
				v1_s := a0
				v2_s := a1
				cnt_s = mem64[v1_s + ShaderIr.count]
				v1ops_s = mem64[v1_s + ShaderIr.ops]
				// init_v2(v2, ops_buf, cap, stage)
				tmp:32 = mem32[v1_s + ShaderIr.num_bufs]
				tmp:32 >>= 8
				tmp:32 &= 0xff
				a1 := a2
				a2 := a3
				a3:32 = tmp:32
				a0 := v2_s
				invoke init_v2
				// Copy workgroup dimensions and declared num_bufs
				val:32 = mem32[v1_s + ShaderIr.local_x]
				mem32[v2_s + ShaderIr2.local_x] = val:32
				val:32 = mem32[v1_s + ShaderIr.local_y]
				mem32[v2_s + ShaderIr2.local_y] = val:32
				val:32 = mem32[v1_s + ShaderIr.local_z]
				mem32[v2_s + ShaderIr2.local_z] = val:32
				val:32 = mem32[v1_s + ShaderIr.num_bufs]
				val:32 &= 0xff
				mem32[v2_s + ShaderIr2.num_bufs] = val:32

				idx_s = 0
				while idx_s <u cnt_s do
					tmp = idx_s
					tmp <<= 3
					tmp += v1ops_s
					addr_stack @a1, frame.tmp_op
					val:32 = mem8[tmp + ShaderIrOp.op]
					if val:32 >=u SH_OP_SUBGROUP_BALLOT then
						if val:32 <=u SH_OP_SUBGROUP_EXCLUSIVE_FMAX then
							res:32 = mem8[tmp + ShaderIrOp.dst]
							if res:32 >=u VREG_MAX then
								res = 0
								goto .upgrade_done
							end
							res:32 = mem8[tmp + ShaderIrOp.src0]
							if res:32 >=u VREG_MAX then
								res = 0
								goto .upgrade_done
							end
							if val:32 == SH_OP_SUBGROUP_SHUFFLE then
								res:32 = mem8[tmp + ShaderIrOp.src1]
								if res:32 >=u VREG_MAX then
									res = 0
									goto .upgrade_done
								end
							end
						end
					end
					mem16[a1 + ShaderIrOp2.op] = val:32
					val:32 = 0
					mem16[a1 + ShaderIrOp2.flags] = val:32
					val:32 = mem8[tmp + ShaderIrOp.dst]
					mem32[a1 + ShaderIrOp2.dst] = val:32
					val:32 = mem8[tmp + ShaderIrOp.src0]
					mem32[a1 + ShaderIrOp2.src0] = val:32
					val:32 = mem8[tmp + ShaderIrOp.src1]
					mem32[a1 + ShaderIrOp2.src1] = val:32
					val:32 = mem32[tmp + ShaderIrOp.imm32]
					mem32[a1 + ShaderIrOp2.imm32] = val:32
					a0 := v2_s
					invoke emit_v2
					if res == 0 then
						goto .upgrade_done
					end
					idx_s += 1
				end
				res = 1
				.upgrade_done:
			end
			ret
		end

	// _ra_touch(arg0=intervals, arg1=n_vregs, arg2=vreg, arg3=op_idx)
	_ra_touch:
		do
			let iv_p @ abi.arg0, n_vregs @ abi.arg1, vreg_v @ abi.arg2, op_idx @ abi.arg3
			let off @ abi.t0, cur @ abi.t1
			off:32 = vreg_v:32
			off:32 += 1
			if off:32 == 0 then
				ret
			end
			off:32 = vreg_v:32
			if off >=u n_vregs then
				ret
			end
			off <<= 3
			off += iv_p
			cur:32 = mem32[off + 0]
			cur:32 += 1
			if cur:32 == 0 then
				mem32[off + 0] = op_idx:32
			end
			mem32[off + 4] = op_idx:32
			ret
		end

	// regalloc_linear_v2(arg0=ir2, arg1=hw_avail, arg2=reg_map, arg3=scratch_intervals) -> (ret0=used_hw, ret1=num_spills)
	regalloc_linear_v2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let ops_s @ abi.s0, hw_s @ abi.s1, rmap_s @ abi.s2, iv_s @ abi.s3, nv_s @ abi.s4
			let tmp @ abi.t0, val @ abi.t1, res0 @ abi.ret0, res1 @ abi.ret1
			if a0 == 0 then
				res0 = 0
				res1 = 0
				ret
			end
			if a2 == 0 then
				res0 = 0
				res1 = 0
				ret
			end
			if a3 == 0 then
				res0 = 0
				res1 = 0
				ret
			end
			val:32 = mem32[a0 + ShaderIr2.magic]
			tmp:32 = SHIR_V2_MAGIC >> 16
			tmp:32 <<= 8
			tmp:32 += (SHIR_V2_MAGIC >> 8) & 0xff
			tmp:32 <<= 8
			tmp:32 += SHIR_V2_MAGIC & 0xff
			if val:32 ~= tmp:32 then
				res0 = 0
				res1 = 0
				ret
			end
			tmp = mem64[a0 + ShaderIr2.count]
			if tmp == 0 then
				// Zero-initialize reg_map[0..max_vreg] cleanly when count == 0
				tmp:32 = mem32[a0 + ShaderIr2.max_vreg]
				tmp += 1
				val = 0
				a1 = 0
				while val <u tmp do
					mem32[a2 + val * 4] = a1:32
					val += 1
				end
				res0 = 0
				res1 = 0
				ret
			end
			val = mem64[a0 + ShaderIr2.ops]
			if val == 0 then
				res0 = 0
				res1 = 0
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(loc: u8[48]), align 16
				ops_s := val
				hw_s:32 = a1:32
				rmap_s := a2
				iv_s := a3
				nv_s:32 = mem32[a0 + ShaderIr2.max_vreg]
				nv_s += 1

				addr_stack @a0, frame.loc
				mem64[a0 + 0] = tmp
				val = 0
				mem32[a0 + 16] = val:32
				mem32[a0 + 20] = val:32

				// ---- Phase 1: Initialize intervals and reg_map ----
				a1 = 0
				a2 := iv_s
				a3 := rmap_s
				tmp = 0
				tmp:32 -= 1
				val:32 = 0
				while a1 <u nv_s do
					mem32[a2 + 0] = tmp:32
					mem32[a2 + 4] = val:32
					mem32[a3 + 0] = tmp:32
					a2 += 8
					a3 += 4
					a1 += 1
				end

				// ---- Phase 2a: Exact [first_def, last_use] liveness intervals ----
				addr_stack @a0, frame.loc
				val = 0
				mem64[a0 + 8] = val
				repeat
					addr_stack @tmp, frame.loc
					val = mem64[tmp + 8]
					a1 = mem64[tmp + 0]
					if val >=u a1 then
						break
					end
					// cur_op_ptr = ops_s + op_idx * 20
					a1 = val
					a1 <<= 4
					a2 = val
					a2 <<= 2
					a1 += a2
					a1 += ops_s
					mem64[tmp + 40] = a1

					// 1) dst
					a2:32 = mem16[a1 + ShaderIrOp2.op]
					tmp:32 = 1
					if a2:32 == SH_OP_END then
						tmp:32 = 0
					elseif a2:32 == SH_OP_STORE_U32 then
						tmp:32 = 0
					elseif a2:32 >=u SH_OP_IF then
						if a2:32 <=u SH_OP_WHILE_END then
							tmp:32 = 0
						elseif a2:32 == SH_OP_STORE_SHARED_U32 then
							tmp:32 = 0
						elseif a2:32 == SH_OP_BARRIER then
							tmp:32 = 0
						elseif a2:32 == SH_OP_SHARED_BYTES then
							tmp:32 = 0
						elseif a2:32 == SH_OP_FS_OUT then
							tmp:32 = 0
						elseif a2:32 == SH_OP_VS_EXPORT_PRIM_ID then
							tmp:32 = 0
						end
					end
					if tmp:32 ~= 0 then
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.dst]
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
						addr_stack @tmp, frame.loc
						a1 = mem64[tmp + 40]
						a2:32 = mem16[a1 + ShaderIrOp2.op]
						if a2:32 == SH_OP_SAMPLE_TEX2D then
							goto .ra_dst4
						elseif a2:32 == SH_OP_SAMPLE_BINDLESS_2D then
							goto .ra_dst4
						elseif a2:32 >=u SH_OP_GATHER_BINDLESS_2D then
							if a2:32 <=u SH_OP_IMAGE2D_STORE then
								.ra_dst4:
								val = mem64[tmp + 8]
								a3:32 = val:32
								a2:32 = mem32[a1 + ShaderIrOp2.dst]
								a2:32 += 1
								a0 := iv_s
								a1 := nv_s
								invoke _ra_touch
								addr_stack @tmp, frame.loc
								a1 = mem64[tmp + 40]
								val = mem64[tmp + 8]
								a3:32 = val:32
								a2:32 = mem32[a1 + ShaderIrOp2.dst]
								a2:32 += 2
								a0 := iv_s
								a1 := nv_s
								invoke _ra_touch
								addr_stack @tmp, frame.loc
								a1 = mem64[tmp + 40]
								val = mem64[tmp + 8]
								a3:32 = val:32
								a2:32 = mem32[a1 + ShaderIrOp2.dst]
								a2:32 += 3
								a0 := iv_s
								a1 := nv_s
								invoke _ra_touch
							end
						end
					end

					// 2) src0
					addr_stack @tmp, frame.loc
					a1 = mem64[tmp + 40]
					val = mem64[tmp + 8]
					a2:32 = mem16[a1 + ShaderIrOp2.op]
					tmp:32 = 1
					if a2:32 <=u SH_OP_MOV_SYS then
						tmp:32 = 0
					elseif a2:32 == SH_OP_LOAD_U32 then
						tmp:32 = 0
					elseif a2:32 == SH_OP_ELSE then
						tmp:32 = 0
					elseif a2:32 == SH_OP_ENDIF then
						tmp:32 = 0
					elseif a2:32 == SH_OP_WHILE_BEGIN then
						tmp:32 = 0
					elseif a2:32 == SH_OP_WHILE_END then
						tmp:32 = 0
					elseif a2:32 == SH_OP_BARRIER then
						tmp:32 = 0
					elseif a2:32 == SH_OP_SHARED_BYTES then
						tmp:32 = 0
					elseif a2:32 == SH_OP_BARY_F then
						tmp:32 = 0
					elseif a2:32 == SH_OP_FS_OUT then
						tmp:32 = 0
					elseif a2:32 == SH_OP_VS_EXPORT_PRIM_ID then
						tmp:32 = 0
					end
					if tmp:32 ~= 0 then
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.src0]
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
						addr_stack @tmp, frame.loc
						a1 = mem64[tmp + 40]
						a2:32 = mem16[a1 + ShaderIrOp2.op]
						if a2:32 == SH_OP_PACK_UNORM4X8_F32 then
							val = mem64[tmp + 8]
							a3:32 = val:32
							a2:32 = mem32[a1 + ShaderIrOp2.src0]
							a2:32 += 1
							a0 := iv_s
							a1 := nv_s
							invoke _ra_touch
							addr_stack @tmp, frame.loc
							a1 = mem64[tmp + 40]
							val = mem64[tmp + 8]
							a3:32 = val:32
							a2:32 = mem32[a1 + ShaderIrOp2.src0]
							a2:32 += 2
							a0 := iv_s
							a1 := nv_s
							invoke _ra_touch
							addr_stack @tmp, frame.loc
							a1 = mem64[tmp + 40]
							val = mem64[tmp + 8]
							a3:32 = val:32
							a2:32 = mem32[a1 + ShaderIrOp2.src0]
							a2:32 += 3
							a0 := iv_s
							a1 := nv_s
							invoke _ra_touch
						end
					end

					// 3) src1
					addr_stack @tmp, frame.loc
					a1 = mem64[tmp + 40]
					val = mem64[tmp + 8]
					a2:32 = mem16[a1 + ShaderIrOp2.op]
					tmp:32 = 0
					if a2:32 == SH_OP_DOT4_I8 then
						tmp:32 = 1
					elseif a2:32 == SH_OP_DOT4_U8 then
						tmp:32 = 1
					elseif a2:32 == SH_OP_SUBGROUP_SHUFFLE then
						tmp:32 = 1
					elseif a2:32 >=u SH_OP_GATHER_BINDLESS_2D then
						if a2:32 <=u SH_OP_IMAGE2D_ATOMIC_ADD then
							tmp:32 = 1
						end
					elseif a2:32 >=u SH_OP_ADD_U32 then
						if a2:32 <=u SH_OP_XOR_U32 then
							tmp:32 = 1
						elseif a2:32 == SH_OP_STORE_U32 then
							tmp:32 = 1
						elseif a2:32 == SH_OP_LOAD_U32 then
							tmp:32 = 1
						elseif a2:32 >=u SH_OP_FADD then
							if a2:32 <=u SH_OP_FMA then
								tmp:32 = 1
							elseif a2:32 == SH_OP_IF then
								tmp:32 = 1
							elseif a2:32 == SH_OP_WHILE_COND then
								tmp:32 = 1
							elseif a2:32 == SH_OP_STORE_SHARED_U32 then
								tmp:32 = 1
							elseif a2:32 == SH_OP_ATOMIC_ADD_U32 then
								tmp:32 = 1
							elseif a2:32 == SH_OP_SAMPLE_TEX2D then
								tmp:32 = 1
							elseif a2:32 == SH_OP_SELECT then
								tmp:32 = 1
							elseif a2:32 == SH_OP_PACK_F16 then
								tmp:32 = 1
							elseif a2:32 == SH_OP_CMP then
								tmp:32 = 1
							elseif a2:32 >=u SH_OP_FMAMK then
								if a2:32 <=u SH_OP_FNMA then
									tmp:32 = 1
								elseif a2:32 == SH_OP_ATOMIC_ADD_F32 then
									tmp:32 = 1
								elseif a2:32 == SH_OP_ATOMIC_CAS_U32 then
									tmp:32 = 1
								elseif a2:32 >=u SH_OP_MIN_U32 then
									if a2:32 <=u SH_OP_MAX_S32 then
										tmp:32 = 1
									elseif a2:32 >=u SH_OP_LOAD_BINDLESS_U32 then
										if a2:32 <=u SH_OP_STORE_BDA_U32 then
											tmp:32 = 1
										end
									end
								end
							end
						end
					end
					if tmp:32 ~= 0 then
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.src1]
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
					end

					// 4) imm32-encoded vregs
					addr_stack @tmp, frame.loc
					a1 = mem64[tmp + 40]
					val = mem64[tmp + 8]
					a2:32 = mem16[a1 + ShaderIrOp2.op]
					if a2:32 == SH_OP_DOT4_I8 then
						goto .a2_ternary
					elseif a2:32 == SH_OP_DOT4_U8 then
						goto .a2_ternary
					elseif a2:32 == SH_OP_SELECT then
						goto .a2_ternary
					elseif a2:32 == SH_OP_FNMA then
						goto .a2_ternary
					elseif a2:32 == SH_OP_FMA then
						.a2_ternary:
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.imm32]
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
					elseif a2:32 == SH_OP_ATOMIC_CAS_U32 then
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.imm32]
						a2:32 &= 0xff
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
					elseif a2:32 == SH_OP_ATOMIC_BINDLESS_U32 then
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.imm32]
						a2:32 &= 0xffffff
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
					elseif a2:32 == SH_OP_ATOMIC_CAS_BINDLESS then
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.imm32]
						a2:32 &= 0xffff
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
						addr_stack @tmp, frame.loc
						a1 = mem64[tmp + 40]
						val = mem64[tmp + 8]
						a3:32 = val:32
						a2:32 = mem32[a1 + ShaderIrOp2.imm32]
						a2:32 >>= 16
						a0 := iv_s
						a1 := nv_s
						invoke _ra_touch
					elseif a2:32 == SH_OP_SAMPLE_BINDLESS_2D then
						goto .ra_bindless_tex
					elseif a2:32 >=u SH_OP_GATHER_BINDLESS_2D then
						if a2:32 <=u SH_OP_GATHER_C_BINDLESS_2D then
							.ra_bindless_tex:
							a3:32 = val:32
							a2:32 = mem32[a1 + ShaderIrOp2.imm32]
							a2:32 &= 0xffff
							a0 := iv_s
							a1 := nv_s
							invoke _ra_touch
							addr_stack @tmp, frame.loc
							a1 = mem64[tmp + 40]
							val = mem64[tmp + 8]
							a3:32 = val:32
							a2:32 = mem32[a1 + ShaderIrOp2.imm32]
							a2:32 >>= 16
							a0 := iv_s
							a1 := nv_s
							invoke _ra_touch
							addr_stack @tmp, frame.loc
							a1 = mem64[tmp + 40]
							a2:32 = mem16[a1 + ShaderIrOp2.op]
							if a2:32 >=u SH_OP_SAMPLE_C_BINDLESS_2D then
								val = mem64[tmp + 8]
								a3:32 = val:32
								a2:32 = mem16[a1 + ShaderIrOp2.flags]
								a2:32 >>= 4
								a0 := iv_s
								a1 := nv_s
								invoke _ra_touch
							end
						elseif a2:32 == SH_OP_IMAGE2D_ATOMIC_ADD then
							a3:32 = val:32
							a2:32 = mem32[a1 + ShaderIrOp2.imm32]
							a2:32 >>= 8
							a0 := iv_s
							a1 := nv_s
							invoke _ra_touch
						end
					end

					addr_stack @tmp, frame.loc
					val = mem64[tmp + 8]
					val += 1
					mem64[tmp + 8] = val
					a1 = mem64[tmp + 0]
				until val >=u a1

				// ---- Phase 2b: Extend loop-carried vreg intervals across WHILE_BEGIN..WHILE_END ----
				addr_stack @tmp, frame.loc
				val = 0
				mem64[tmp + 8] = val
				repeat
					addr_stack @tmp, frame.loc
					val = mem64[tmp + 8]
					a0 = mem64[tmp + 0]
					if val >=u a0 then
						break
					end
					a1 = val
					a1 <<= 4
					a2 = val
					a2 <<= 2
					a1 += a2
					a1 += ops_s
					a2:32 = mem16[a1 + ShaderIrOp2.op]
					if a2:32 == SH_OP_WHILE_BEGIN then
						a2 = val
						a2 += 1
						a3:32 = 1
						a1 += ShaderIrOp2.SIZE
						while a2 <u a0 do
							tmp:32 = mem16[a1 + ShaderIrOp2.op]
							if tmp:32 == SH_OP_WHILE_BEGIN then
								a3:32 += 1
							elseif tmp:32 == SH_OP_WHILE_END then
								a3:32 -= 1
								if a3:32 == 0 then
									break
								end
							end
							a1 += ShaderIrOp2.SIZE
							a2 += 1
						end
						if a3:32 == 0 then
							// Extend every vreg touched inside [val, a2] across the full loop [val, a2]
							// (covers both pre-loop defs used inside and intra-loop back-edge/CF liveness)
							a0 = 0
							a1 := iv_s
							while a0 <u nv_s do
								tmp:32 = mem32[a1 + 0]
								a3:32 = tmp:32
								a3:32 += 1
								if a3:32 ~= 0 then
									if tmp:32 <=u a2:32 then
										a3:32 = mem32[a1 + 4]
										if a3:32 >=u val:32 then
											if tmp:32 >=u val:32 then
												mem32[a1 + 0] = val:32
											end
											if a3:32 <u a2:32 then
												mem32[a1 + 4] = a2:32
											end
										end
									end
								end
								a1 += 8
								a0 += 1
							end
						end
					end
					addr_stack @tmp, frame.loc
					val = mem64[tmp + 8]
					val += 1
					mem64[tmp + 8] = val
					a0 = mem64[tmp + 0]
				until val >=u a0

				// ---- Phase 2c: Pre-allocate contiguous 4-register groups (SAMPLE_TEX2D, SAMPLE_BINDLESS_2D, PACK_UNORM4X8_F32) ----
				addr_stack @tmp, frame.loc
				val = 0
				mem64[tmp + 8] = val
				repeat
					addr_stack @tmp, frame.loc
					val = mem64[tmp + 8]
					a0 = mem64[tmp + 0]
					if val >=u a0 then
						break
					end
					a1 = val
					a1 <<= 4
					a2 = val
					a2 <<= 2
					a1 += a2
					a1 += ops_s
					a2:32 = mem16[a1 + ShaderIrOp2.op]
					a0 = 0
					a0:32 -= 1
					if a2:32 == SH_OP_SAMPLE_TEX2D then
						a0:32 = mem32[a1 + ShaderIrOp2.dst]
					elseif a2:32 == SH_OP_SAMPLE_BINDLESS_2D then
						a0:32 = mem32[a1 + ShaderIrOp2.dst]
					elseif a2:32 == SH_OP_PACK_UNORM4X8_F32 then
						a0:32 = mem32[a1 + ShaderIrOp2.src0]
					elseif a2:32 >=u SH_OP_GATHER_BINDLESS_2D then
						if a2:32 <=u SH_OP_IMAGE2D_STORE then
							a0:32 = mem32[a1 + ShaderIrOp2.dst]
						end
					end
					tmp:32 = a0:32
					tmp:32 += 1
					if tmp:32 ~= 0 then
						a3:32 = a0:32
						a3:32 += 3
						if a3:32 <u nv_s:32 then
							// Skip if base lane already assigned
							tmp = a0
							tmp <<= 2
							tmp += rmap_s
							val:32 = mem32[tmp + 0]
							val:32 += 1
							if val:32 == 0 then
								// Compute union interval [cur_sv, cur_ev] across g..g+3
								addr_stack @tmp, frame.loc
								mem32[tmp + 24] = a0:32
								a1 = 0
								a1:32 -= 1
								a2:32 = 0
								a3:32 = 0
								while a3:32 <u 4 do
									val:32 = a0:32
									val:32 += a3:32
									val <<= 3
									val += iv_s
									tmp:32 = mem32[val + 0]
									if tmp:32 <u a1:32 then
										a1:32 = tmp:32
									end
									tmp:32 = mem32[val + 4]
									if tmp:32 >u a2:32 then
										a2:32 = tmp:32
									end
									a3:32 += 1
								end
								addr_stack @tmp, frame.loc
								mem32[tmp + 32] = a1:32
								mem32[tmp + 36] = a2:32

								// Find smallest physical base p (a0) in 0..hw_s-4 with no conflict for [p..p+3]
								a0 = 0
								repeat
									tmp = a0
									tmp += 4
									if tmp >u hw_s then
										break
									end
									a2:32 = 0
									a1 = 0
									a3 := iv_s
									while a1 <u nv_s do
										tmp = a1
										tmp <<= 2
										tmp += rmap_s
										val:32 = mem32[tmp + 0]
										if val:32 >=u a0:32 then
											tmp:32 = a0:32
											tmp:32 += 4
											if val:32 <u tmp:32 then
												addr_stack @tmp, frame.loc
												val:32 = mem32[a3 + 0]
												tmp:32 = mem32[tmp + 36]
												if val:32 <=u tmp:32 then
													addr_stack @tmp, frame.loc
													val:32 = mem32[tmp + 32]
													tmp:32 = mem32[a3 + 4]
													if val:32 <=u tmp:32 then
														a2:32 = 1
														break
													end
												end
											end
										end
										a3 += 8
										a1 += 1
									end
									if a2:32 == 0 then
										break
									end
									a0 += 1
									tmp = 0
								until tmp ~= 0

								addr_stack @tmp, frame.loc
								val:32 = mem32[tmp + 24]
								val <<= 2
								val += rmap_s
								a3 = a0
								a3 += 4
								if a3 <=u hw_s then
									a1:32 = 0
									while a1:32 <u 4 do
										a2:32 = a0:32
										a2:32 += a1:32
										mem32[val + 0] = a2:32
										val += 4
										a1:32 += 1
									end
									a0:32 += 4
									a1:32 = mem32[tmp + 16]
									if a0:32 >u a1:32 then
										mem32[tmp + 16] = a0:32
									end
								else
									// Cannot fit 4 contiguous physical regs: spill all 4 lanes cleanly
									a1:32 = mem32[tmp + 20]
									a3:32 = 0
									while a3:32 <u 4 do
										a2:32 = a1:32
										a2:32 |= SH_REG_SPILL_BIT
										mem32[val + 0] = a2:32
										val += 4
										a1:32 += 1
										a3:32 += 1
									end
									mem32[tmp + 20] = a1:32
								end
							end
						end
					end
					addr_stack @tmp, frame.loc
					val = mem64[tmp + 8]
					val += 1
					mem64[tmp + 8] = val
					a0 = mem64[tmp + 0]
				until val >=u a0

				// ---- Phase 3: Greedy Linear-Scan Allocation (exact interval coloring, 0 fixed caps) ----
				repeat
					// Pick unassigned live vreg with minimum first_def: a0=best_v, a1=best_s, a2=vi, a3=iv_ptr
					a0 = 0
					a0:32 -= 1
					a1 = 0
					a1:32 -= 1
					a2 = 0
					a3 := iv_s
					while a2 <u nv_s do
						tmp = a2
						tmp <<= 2
						tmp += rmap_s
						val:32 = mem32[tmp + 0]
						val:32 += 1
						if val:32 == 0 then
							val:32 = mem32[a3 + 0]
							tmp:32 = val:32
							tmp:32 += 1
							if tmp:32 ~= 0 then
								if val:32 <u a1:32 then
									a1:32 = val:32
									a0:32 = a2:32
								end
							end
						end
						a3 += 8
						a2 += 1
					end

					tmp:32 = a0:32
					tmp:32 += 1
					if tmp:32 == 0 then
						break
					end

					// Store best_v (+24), cur_sv (+32), cur_ev (+36)
					addr_stack @tmp, frame.loc
					mem32[tmp + 24] = a0:32
					mem32[tmp + 32] = a1:32
					val:32 = a0:32
					val <<= 3
					val += iv_s
					val:32 = mem32[val + 4]
					mem32[tmp + 36] = val:32

					// Find smallest r (a0) in 0..hw_s-1 with no overlapping already-assigned vreg
					// a0=reg_r, a1=u_i, a2=conflict, a3=iv_ptr
					a0 = 0
					while a0 <u hw_s do
						a2:32 = 0
						a1 = 0
						a3 := iv_s
						while a1 <u nv_s do
							tmp = a1
							tmp <<= 2
							tmp += rmap_s
							val:32 = mem32[tmp + 0]
							if val:32 == a0:32 then
								// Check overlap: su <= cur_ev && cur_sv <= eu
								addr_stack @tmp, frame.loc
								val:32 = mem32[a3 + 0]
								tmp:32 = mem32[tmp + 36]
								if val:32 <=u tmp:32 then
									addr_stack @tmp, frame.loc
									val:32 = mem32[tmp + 32]
									tmp:32 = mem32[a3 + 4]
									if val:32 <=u tmp:32 then
										a2:32 = 1
										break
									end
								end
							end
							a3 += 8
							a1 += 1
						end
						if a2:32 == 0 then
							break
						end
						a0 += 1
					end

					addr_stack @tmp, frame.loc
					val:32 = mem32[tmp + 24]
					val <<= 2
					val += rmap_s
					if a0 <u hw_s then
						mem32[val + 0] = a0:32
						a0:32 += 1
						a1:32 = mem32[tmp + 16]
						if a0:32 >u a1:32 then
							mem32[tmp + 16] = a0:32
						end
					else
						a1:32 = mem32[tmp + 20]
						a2:32 = a1:32
						a2:32 |= SH_REG_SPILL_BIT
						mem32[val + 0] = a2:32
						a1:32 += 1
						mem32[tmp + 20] = a1:32
					end
					tmp:32 = 0
				until tmp:32 ~= 0

				// ---- Phase 4: Replace remaining 0xFFFFFFFF sentinels with safe physical reg 0 ----
				a0 = 0
				a1 := rmap_s
				tmp:32 = 0
				while a0 <u nv_s do
					val:32 = mem32[a1 + 0]
					val:32 += 1
					if val:32 == 0 then
						mem32[a1 + 0] = tmp:32
					end
					a1 += 4
					a0 += 1
				end

				addr_stack @tmp, frame.loc
				res0:32 = mem32[tmp + 16]
				res1:32 = mem32[tmp + 20]
			end
			ret
		end

	end
end
