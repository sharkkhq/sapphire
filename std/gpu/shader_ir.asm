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
// Fragment shader primitive ID (BuiltIn PrimitiveId in SPIR-V, flat attr3.x on RDNA2/3, r0.z on Adreno A7xx)
SH_SYS_PRIM_ID     = 22
SH_SYS_COUNT       = 23

// ---- Fragment Multi-MRT Output Formats (for SH_OP_FS_OUT) ----
SH_MRT_MAX         = 4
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
elseif_abi win64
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
		clobbers  abi.arg2, abi.t0, flags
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

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=4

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
			let dst_v @ abi.arg1, src0_v @ abi.arg2, src1_v @ abi.arg3, src2_v @ abi.arg4
			let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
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
			if src2_v:32 >=u VREG_MAX then
				res = 0
				ret
			end
			imm_arg:32 = src2_v:32
			src1_arg:32 = src1_v:32
			src0_arg:32 = src0_v:32
			dst_arg:32 = dst_v:32
			op_arg:32 = SH_OP_FMA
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
			nb:32 = mem32[ir + ShaderIr.num_bufs]
			nb:32 &= 0xff
			tmp:32 = stage_v:32
			tmp:32 <<= 8
			nb:32 |= tmp:32
			mem32[ir + ShaderIr.num_bufs] = nb:32
			res = 1
			ret
		end

	// sample_tex2d(arg0=ir, arg1=dst_base(0..124), arg2=u_vreg, arg3=v_vreg, arg4=tex_idx(0..3)) -> ret0=1 ok / 0 fail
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

	// fs_out(arg0=ir, arg1=mrt_idx(0..3), arg2=fmt(0..2)) -> ret0=1 ok / 0 fail
	fs_out:
		do
			let mrt_v @ abi.arg1, fmt_v @ abi.arg2
			let op_arg @ abi.arg1, dst_arg @ abi.arg2, src0_arg @ abi.arg3, src1_arg @ abi.arg4, imm_arg @ abi.arg5
			let res @ abi.ret0
			if mrt_v:32 >=u SH_MRT_MAX then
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
end
