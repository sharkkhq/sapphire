// std/gpu/spirv.asm — Layer 1: Freestanding Portable ShaderIr -> SPIR-V 1.0 Lowerer (Portable)
// Dependencies: Layer 0 (std/gfx/spirv.asm), Layer 1 (std/gpu/shader_ir.asm).
// Zero OS/Vulkan/vendor dependencies; 0 bytes emitted on import.
// Lowers ALL Phase 2, Phase 3, Track 3, Track 4/5 & Extended ShaderIr ops (0..69) to Khronos SPIR-V 1.0 + Vulkan 1.0 binary modules:
//   - Storage buffers buf0..buf3: StorageClass Uniform + Decoration BufferBlock (Set 0, Binding 0..3)
//   - Scalar uniforms u0..u31:    StorageClass PushConstant + Decoration Block (64B for <=16, 128B for 17..32; omitted if unused)
//   - Scalar uniforms u32..u63:   DescriptorSet 0, Binding 8 Uniform Block (256B UBO; or opt-in 256B PushConstant via OPT_PUSH_CONST_256)
//   - System IDs:                 LocalInvocationId (27), WorkgroupId (26), GlobalInvocationId (28)
//   - Virtual registers v0..v31:  Function-scope u32 variables (bitcast to f32/s32 per op)
//   - Structured CF:              OpSelectionMerge (if/else/endif) & OpLoopMerge (while)
// All routines are contract-verified by sapphire advise --contracts on both aapcs64 and sysv_x64.

module_version 1, 0, 0

import "../gfx/spirv.asm" as spv
import "shader_ir.asm" as shir

// Additional SPIR-V 1.0 constants (complementing std/gfx/spirv.asm)
SPV_CAP_GEOMETRY             = 2
SPV_CAP_COMPUTE_DERIV_QUADS  = 5288     // SPV_KHR_compute_shader_derivatives: ComputeDerivativeGroupQuadsKHR
SPV_CAP_COMPUTE_DERIV_LINEAR = 5350     // SPV_KHR_compute_shader_derivatives: ComputeDerivativeGroupLinearKHR
SPV_MODE_LOCAL_SIZE          = 17
SPV_MODE_DERIV_GROUP_QUADS   = 5289     // SPV_KHR_compute_shader_derivatives: DerivativeGroupQuadsKHR
SPV_MODE_DERIV_GROUP_LINEAR  = 5290     // SPV_KHR_compute_shader_derivatives: DerivativeGroupLinearKHR
SPV_DEC_BUFFER_BLOCK         = 3
SPV_DEC_ARRAY_STRIDE         = 6
SPV_DEC_FLAT                 = 14
SPV_DEC_BINDING              = 33
SPV_DEC_DESC_SET             = 34
SPV_BUILTIN_PRIMITIVE_ID     = 7
SPV_BUILTIN_WG_ID            = 26
SPV_BUILTIN_LOCAL_ID         = 27
SPV_BUILTIN_GLOBAL_ID        = 28
SPV_BUILTIN_INSTANCE_INDEX   = 43

// SPIR-V 1.5 (Vulkan 1.2) Bindless & BDA constants
SPV_VERSION_1_5               = 0x00010500
SPV_CAP_INT64                 = 11
SPV_CAP_SHADER_NON_UNIFORM    = 5301
SPV_CAP_RUNTIME_DESC_ARRAY    = 5302
SPV_CAP_SSBO_ARR_DYN_IDX      = 5304
SPV_CAP_SAMPIMG_ARR_DYN_IDX   = 5305
SPV_CAP_PHYS_STORAGE_BUF_ADDR = 5347
SPV_ADDR_PHYS_STORAGE_BUF64   = 5348
SPV_SC_STORAGE_BUFFER         = 12
SPV_SC_PHYS_STORAGE_BUF       = 5349
SPV_DEC_NON_UNIFORM           = 5300
SPV_MEM_ALIGNED               = 2

OP_TYPE_SAMPLER               = 26
OP_SAMPLED_IMAGE              = 86
OP_UCONVERT                   = 113
OP_CONVERT_U_TO_PTR           = 120
OP_ATOMIC_EXCHANGE            = 229
OP_ATOMIC_ISUB                = 235 // advise:ignore enum-opportunity
OP_ATOMIC_SMIN                = 236
OP_ATOMIC_UMIN                = 237
OP_ATOMIC_SMAX                = 238
OP_ATOMIC_UMAX                = 239
OP_ATOMIC_AND                 = 240
OP_ATOMIC_OR                  = 241
OP_ATOMIC_XOR                 = 242

// Opt-in flags for lower_ext(ext_flags)
SPV_COMPUTE_DERIV_NONE       = 0        // default: core SPIR-V 1.0 (compute DDX/DDY rejected)
SPV_COMPUTE_DERIV_QUADS      = 1        // SPV_KHR_compute_shader_derivatives (DerivativeGroupQuadsKHR)
SPV_COMPUTE_DERIV_LINEAR     = 2        // SPV_KHR_compute_shader_derivatives (DerivativeGroupLinearKHR)
OPT_PUSH_CONST_256           = 4        // bit 2: opt-in 256-byte PushConstant for uses_unif > 32 (default: UBO at Set 0 Binding 8)
SPV_UBO_BINDING              = 8        // DescriptorSet 0, Binding 8 (after buf0..3=0..3 and tex0..3=4..7)

OP_EXTENSION                 = 10
OP_TYPE_BOOL                 = 20
OP_TYPE_IMAGE            = 25
OP_TYPE_SAMPLED_IMAGE    = 27
OP_TYPE_ARRAY            = 28
OP_TYPE_RUNTIME_ARRAY    = 29
OP_IMAGE_SAMPLE_IMPL_LOD = 87
OP_IMAGE_SAMPLE_EXPL_LOD   = 88
OP_CONVERT_F_TO_U        = 109 // advise:ignore enum-opportunity
OP_CONVERT_F_TO_S        = 110
OP_CONVERT_S_TO_F        = 111
OP_CONVERT_U_TO_F        = 112
OP_BITCAST               = 124
OP_FNEGATE               = 127
OP_IADD                  = 128
OP_ISUB                  = 130
OP_IMUL                  = 132
OP_FDIV                  = 136
OP_SELECT                = 169 // advise:ignore enum-opportunity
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
OP_SHIFT_LEFT_LOGICAL    = 196 // advise:ignore enum-opportunity
OP_SHIFT_RIGHT_ARITHMETIC = 195
OP_BITWISE_OR            = 197
OP_BITWISE_XOR           = 198
OP_BITWISE_AND           = 199
OP_BITFIELD_UEXTRACT     = 203
OP_DPDX                  = 207
OP_DPDY                  = 208
OP_CONTROL_BARRIER       = 224
OP_ATOMIC_LOAD           = 227
OP_ATOMIC_CMP_XCHG       = 230
OP_ATOMIC_IADD           = 234
OP_LOOP_MERGE            = 246
OP_SELECTION_MERGE       = 247
OP_BRANCH                = 249
OP_BRANCH_CONDITIONAL    = 250

SPV_SC_WORKGROUP         = 4
SPV_SEM_ACQREL_WG        = 0x148    // AcquireRelease(8) | UniformMemory(0x40) | WorkgroupMemory(0x100)

GLSL_FABS                = 4
GLSL_FLOOR               = 8
GLSL_FRACT               = 10
GLSL_SIN                 = 13
GLSL_COS                 = 14
GLSL_EXP2                = 29 // advise:ignore enum-opportunity
GLSL_LOG2                = 30
GLSL_SQRT                = 31
GLSL_INV_SQRT            = 32
GLSL_FMIN                = 37
GLSL_UMIN                = 38
GLSL_SMIN                = 39
GLSL_UMAX                = 41
GLSL_SMAX                = 42
GLSL_FCLAMP              = 43
GLSL_FMA                 = 50
GLSL_PACK_UNORM4X8       = 54
GLSL_PACK_HALF2X16       = 58
GLSL_UNPACK_HALF2X16     = 62

// Fixed SSA IDs (1..32) — Pass-0 deduplicated u32 constants start at 33
ID_EXT_GLSL    = 1 // advise:ignore enum-opportunity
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
ID_C_UNIF_LEN  = 19                 // PushConstant >16: OpConstant u32 (32 or 64); mutually exclusive with ID_T_UVEC4
ID_T_UVEC4     = 19 // advise:ignore enum-opportunity (UBO >32 default: OpTypeVector %u32 4 for std140 uvec4[16])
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
ID_T_SH_ARR    = 33 // advise:ignore enum-opportunity (OpTypeArray %u32 %c_sh_words when shared_bytes > 0)
ID_PTR_WG_ARR  = 34                 // OpTypePointer Workgroup %ID_T_SH_ARR
ID_PTR_WG_U32  = 35                 // OpTypePointer Workgroup %u32
ID_V_SHARED    = 36                 // OpVariable %ID_PTR_WG_ARR Workgroup
// Track 5: Graphics (Vertex & Fragment) fixed SSA IDs (emitted only when stage != 0)
ID_T_FVEC4     = 37 // advise:ignore enum-opportunity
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
ID_V_TEX0      = 56                 // UniformConstant Sampler2D Set 0 Binding 4..7 (56..59)
// FS-only reused IDs (VS-only IDs 39,40,46,47 are never emitted in FS -> preserves ID_CONST_BASE=60!)
ID_PTR_IN_U32    = 39               // FS OpTypePointer Input %u32 (for BuiltIn PrimitiveId)
ID_PTR_OUT_U32   = 40               // FS OpTypePointer Output %u32 (for R32U MRTs)
ID_V_PRIM_ID     = 46               // FS Input BuiltIn PrimitiveId u32
ID_V_OUT3        = 47               // FS Output Location 3 (MRT3)
// VS-only reused IDs (FS-only IDs 53,54 are never emitted in VS -> preserves ID_CONST_BASE=60!)
ID_VS_PTR_IN_U32 = 53               // VS OpTypePointer Input %u32 (for BuiltIn InstanceIndex)
ID_V_INSTANCE_ID = 54               // VS Input BuiltIn InstanceIndex u32
ID_CONST_BASE    = 60

// Internal CF stack entry (32 bytes): kind(0=if,1=while), has_else, L0..L4
struct SpvCfEntry
	kind:     u32
	has_else: u32
	l_a:      u32                   // IF: l_then;  WHILE: l_hdr
	l_b:      u32                   // IF: l_else;  WHILE: l_cond
	l_c:      u32                   // IF: l_merge; WHILE: l_body
	l_d:      u32                   // IF: word idx of OpBranchConditional false-target; WHILE: l_cont
	l_e:      u32                   // WHILE: l_exit
	_pad0:    u32
end
assert SpvCfEntry.SIZE == 32

// Internal lowering state on stack (144 bytes)
struct SpvCtx
	out_buf:    u64                 // u32* output buffer
	out_words:  u64                 // emitted u32 count
	out_cap:    u64                 // max u32 count
	const_off:  u64                 // 0 during Pass 0 (tail of out_buf); word offset of OpConstants after emit_preamble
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
	gfx_in:     u32                 // VS: attr mask (bits 0..2, bit 3=instance_id); FS: input vec4 count (0..3)
	gfx_out:    u32                 // VS: output varying vec4 count (0..3); FS: 1
	tex_mask:   u32                 // FS: 4-bit mask of sampled textures t0..t3
	prov:       u64                 // optional shir.ShaderProvSink* (0 if none)
	cur_op:     u32                 // current ShaderIrOp index or SHPROV_NONE
	cur_flags:  u32                 // current SHPROV_FLG_*
	mrt_cfg:    u32                 // bits[3:0]=FS MRT mask, [23:8]=4x4b fmts, bit24=prim_id, bit25=f32_atom
	cas_tmp_id: u32                 // function-scope u32 temp OpVariable ID for SH_OP_ATOMIC_ADD_F32
	compute_deriv_mode: u32         // SPV_COMPUTE_DERIV_{NONE,QUADS,LINEAR}
	has_compute_deriv:  u32         // 1 if compute shader contains SH_OP_DDX/SH_OP_DDY
	unif_opt_flags:     u32         // OPT_PUSH_CONST_256 if caller opted into 256B PushConstant
	unif_ubo:           u32         // 1 if uses_unif > 32 and OPT_PUSH_CONST_256 == 0 (UBO at Set 0 Binding 8)
end
assert SpvCtx.SIZE == 144

// Fixed SSA IDs for v2 Bindless & BDA (60..79; v2 Pass-0 constants start at 80)
V2_ID_T_HEAP_BUFS    = 60 // advise:ignore enum-opportunity
V2_ID_PTR_SB_HBUFS   = 61
V2_ID_PTR_SB_U32     = 62
V2_ID_V_HEAP_BUFS    = 63
V2_ID_T_HEAP_TEXS    = 64
V2_ID_PTR_UC_HTEXS   = 65
V2_ID_PTR_UC_IMG2D   = 66
V2_ID_V_HEAP_TEXS    = 67
V2_ID_T_SAMPLER      = 68
V2_ID_T_HEAP_SAMPS   = 69
V2_ID_PTR_UC_HSAMPS  = 70
V2_ID_PTR_UC_SAMP    = 71
V2_ID_V_HEAP_SAMPS   = 72
V2_ID_T_U64          = 73
V2_ID_T_BDA_BLK      = 74
V2_ID_PTR_PSB_BLK    = 75
V2_ID_PTR_PSB_U32    = 76
V2_ID_C_U64_32       = 77
V2_ID_V_UNIF_SSBO    = 78
V2_ID_CONST_BASE     = 80

// V2 flags in SpvCtx2.flags
V2_FLG_BINDLESS      = 1
V2_FLG_BDA           = 2
V2_FLG_PC            = 4
V2_FLG_F16           = 8
V2_FLG_PACK4X8       = 16
V2_FLG_PRIM_ID       = 32
V2_FLG_ATOM_F32      = 64

// Internal v2 lowering state on stack (160 bytes, zero fixed caps)
struct SpvCtx2
	out_buf:      u64   // +0
	out_words:    u64   // +8
	out_cap:      u64   // +16
	const_off:    u64   // +24
	cf_stack:     u64   // +32
	cf_cap:       u32   // +40
	cf_depth:     u32   // +44
	max_cf:       u32   // +48
	num_consts:   u32   // +52
	max_vreg:     u32   // +56
	num_bufs:     u32   // +60
	num_unifs:    u32   // +64
	num_texs:     u32   // +68
	num_mrts:     u32   // +72
	stage:        u32   // +76
	flags:        u32   // +80
	pc_words:     u32   // +84
	shared_w:     u32   // +88
	gfx_in:       u32   // +92
	gfx_out:      u32   // +96
	buf_var_base: u32   // +100
	tex_var_base: u32   // +104
	mrt_var_base: u32   // +108
	nonunif_base: u32   // +112
	nonunif_cnt:  u32   // +116
	nonunif_cur:  u32   // +120
	main_id:      u32   // +124
	entry_lbl:    u32   // +128
	vreg_base:    u32   // +132
	next_id:      u32   // +136
	cas_tmp_id:   u32   // +140
	err:          u32   // +144
	_pad0:        u32   // +148
	mrt_fmts:     u64   // +152
end
assert SpvCtx2.SIZE == 160

// ============================================================================
// Machine-Checkable Contracts & Portable Implementation
// ============================================================================
if_abi none
else

	// ---- ShaderIr v2 Contracts (<= 4 GP args, full 6-ABI parity, region text_v2) ----
	contract _v2_write_word
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_hdr
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_new_id
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_new_id_nu
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.arg3, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_intern_const
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract _v2_load_vreg_nu
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _v2_load_vreg
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _v2_store_vreg
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _v2_bitcast
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _v2_emit_binop
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract _v2_emit_glsl1
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _v2_emit_glsl2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _v2_emit_cmp
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _v2_pack_store_vec4
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _v2_pass0
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _v2_emit_preamble
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 256
		stack_net 0
	end

	// hydro: function lower_v2(desc: *const shir.ShaderLowerDesc): i64
	contract lower_v2
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 2048
		stack_net 0
	end

	if_abi win64
	else

		contract write_word
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
			stack_max 0
			stack_net 0
		end

		contract hdr
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
			stack_max 0
			stack_net 0
		end

		contract reg_push
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   none
			clobbers  abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract new_id
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract intern_const
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract load_vreg
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
			stack_max 64
			stack_net 0
		end

		contract store_vreg
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
			stack_max 64
			stack_net 0
		end

		contract bitcast
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
			stack_max 64
			stack_net 0
		end

		contract emit_binop
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
			stack_max 80
			stack_net 0
		end

		contract emit_glsl1
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
			stack_max 64
			stack_net 0
		end

		contract emit_glsl2
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
			stack_max 64
			stack_net 0
		end

		contract emit_cmp
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 160
			stack_net 0
		end

		contract pack_store_vec4
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.ret0, flags
			stack_max 160
			stack_net 0
		end

		contract pass0
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 128
			stack_net 0
		end

		contract emit_preamble
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_max 128
			stack_net 0
		end

		contract lower_ext
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 2816
			stack_net 0
		end

		contract lower_with_prov
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 2816
			stack_net 0
		end

		contract lower
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 2816
			stack_net 0
		end
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	if_abi win64
	else

		region text, align=4

		// Internal helper: write_word(arg0=SpvCtx*, arg1=word)
		write_word:
			do
				let ctx @ abi.arg0, w @ abi.arg1
				let err @ abi.arg2, cnt @ abi.arg3, cap @ abi.arg4, buf @ abi.arg5
				err:32 = mem32[ctx + SpvCtx.err]
				if err:32 ~= 0 then
					ret
				end
				cnt = mem64[ctx + SpvCtx.out_words]
				cap = mem64[ctx + SpvCtx.out_cap]
				if cnt >=u cap then
					err:32 = 1
					mem32[ctx + SpvCtx.err] = err:32
					ret
				end
				buf = mem64[ctx + SpvCtx.out_buf]
				mem32[buf + cnt * 4] = w:32
				cnt += 1
				mem64[ctx + SpvCtx.out_words] = cnt
				ret
			end

		// Internal helper: hdr(arg0=SpvCtx*, arg1=opcode, arg2=word_count)
		hdr:
			do
				let ctx @ abi.arg0, op @ abi.arg1, wc @ abi.arg2
				let prov @ abi.arg3, cnt @ abi.arg4, recs @ abi.arg5, tmp @ abi.t0
				tmp:32 = mem32[ctx + SpvCtx.err]
				if tmp:32 == 0 then
					prov = mem64[ctx + SpvCtx.prov]
					if prov ~= 0 then
						cnt = mem64[prov + shir.ShaderProvSink.rec_cnt]
						recs = mem64[prov + shir.ShaderProvSink.rec_cap]
						if cnt <u recs then
							recs = mem64[prov + shir.ShaderProvSink.recs]
							if recs ~= 0 then
								tmp = cnt
								cnt += 1
								mem64[prov + shir.ShaderProvSink.rec_cnt] = cnt
								tmp <<= 4
								recs += tmp
								prov = mem64[ctx + SpvCtx.out_words]
								prov:32 <<= 2
								cnt:32 = wc:32
								cnt:32 <<= 2
								mem32[recs + shir.ShaderProvRec.byte_off] = prov:32
								mem32[recs + shir.ShaderProvRec.byte_len] = cnt:32
								tmp = mem64[ctx + SpvCtx.cur_op]
								mem64[recs + shir.ShaderProvRec.ir_op_idx] = tmp
							end
						end
					end
				end
				wc:32 <<= 16
				op:32 |= wc:32
				tail_invoke write_word
			end

		// reg_push(arg0=ShaderProvSink*, arg1=start_off, arg2=end_off, arg3=vreg|(cls<<16)|(flg<<24), arg4=hw_reg)
		reg_push:
			do
				let sink @ abi.arg0, s_off @ abi.arg1, e_off @ abi.arg2, meta @ abi.arg3, hw @ abi.arg4
				let regs @ abi.arg5, cnt @ abi.t0, cap @ abi.t1
				if sink == 0 then
					ret
				end
				regs = mem64[sink + shir.ShaderProvSink.regs]
				if regs == 0 then
					ret
				end
				cnt = mem64[sink + shir.ShaderProvSink.reg_cnt]
				cap = mem64[sink + shir.ShaderProvSink.reg_cap]
				if cnt >=u cap then
					ret
				end
				cap = cnt
				cap <<= 4
				regs += cap
				mem32[regs + shir.ShaderRegRec.start_off] = s_off:32
				mem32[regs + shir.ShaderRegRec.end_off] = e_off:32
				mem32[regs + shir.ShaderRegRec.vreg] = meta:32
				mem32[regs + shir.ShaderRegRec.hw_reg] = hw:32
				cnt += 1
				mem64[sink + shir.ShaderProvSink.reg_cnt] = cnt
				ret
			end

		// Internal helper: new_id(arg0=SpvCtx*) -> ret0=id
		new_id:
			do
				let ctx @ abi.arg0, cur @ abi.arg1, nxt @ abi.arg2, res @ abi.ret0
				cur:32 = mem32[ctx + SpvCtx.next_id]
				nxt:32 = cur:32
				nxt:32 += 1
				mem32[ctx + SpvCtx.next_id] = nxt:32
				res:32 = cur:32
				ret
			end

		// Internal helper: intern_const(arg0=SpvCtx*, arg1=val, arg2=type_id) -> ret0=ssa_id (or 0 on overflow)
		intern_const:
			do
				let ctx @ abi.arg0, val @ abi.arg1, ty @ abi.arg2
				let base @ abi.arg3, cnt @ abi.arg4, idx @ abi.arg5
				let tmp @ abi.t0, tmp2 @ abi.t1, res @ abi.ret0
				tmp:32 = mem32[ctx + SpvCtx.err]
				if tmp:32 ~= 0 then
					res:32 = 0
					ret
				end
				if ty:32 == ID_T_U32 then
					if val:32 == 0 then
						res:32 = ID_C_0
						ret
					end
					if val:32 == 2 then
						res:32 = ID_C_2
						ret
					end
					if val:32 == 16 then
						res:32 = ID_C_16
						ret
					end
					if val:32 == 31 then
						res:32 = ID_C_31
						ret
					end
				else
					movi @tmp:32, 0x3f800000
					if val:32 == tmp:32 then
						res:32 = ID_C_F1
						ret
					end
				end
				cnt:32 = mem32[ctx + SpvCtx.num_consts]
				base = mem64[ctx + SpvCtx.const_off]
				if base ~= 0 then
					// Post-preamble lookup: scan emitted 4-word OpConstant records in out_buf[const_off..]
					tmp = mem64[ctx + SpvCtx.out_buf]
					base <<= 2
					base += tmp
					idx:32 = 0
					while idx:32 <u cnt:32 do
						tmp:32 = mem32[base + 4]
						if tmp:32 == ty:32 then
							tmp2:32 = mem32[base + 12]
							if tmp2:32 == val:32 then
								res:32 = idx:32
								res:32 += ID_CONST_BASE
								ret
							end
						end
						base += 16
						idx:32 += 1
					end
					tmp:32 = 1
					mem32[ctx + SpvCtx.err] = tmp:32
					res:32 = 0
					ret
				end
				// Pass-0 intern: (val, ty) pairs stored downwards at out_buf + (out_cap - 2*(idx+1)) * 4
				tmp = mem64[ctx + SpvCtx.out_cap]
				base = mem64[ctx + SpvCtx.out_buf]
				tmp <<= 2
				base += tmp
				idx:32 = 0
				while idx:32 <u cnt:32 do
					base -= 8
					tmp:32 = mem32[base + 0]
					if tmp:32 == val:32 then
						tmp2:32 = mem32[base + 4]
						if tmp2:32 == ty:32 then
							res:32 = idx:32
							res:32 += ID_CONST_BASE
							ret
						end
					end
					idx:32 += 1
				end
				// Capacity check: emitted module needs at least 4*(cnt+1) + 16 words in out_cap
				tmp = cnt
				tmp += 1
				tmp <<= 2
				tmp += 16
				tmp2 = mem64[ctx + SpvCtx.out_cap]
				if tmp >u tmp2 then
					tmp:32 = 1
					mem32[ctx + SpvCtx.err] = tmp:32
					res:32 = 0
					ret
				end
				base -= 8
				mem32[base + 0] = val:32
				mem32[base + 4] = ty:32
				tmp:32 = cnt:32
				tmp:32 += 1
				mem32[ctx + SpvCtx.num_consts] = tmp:32
				res:32 = cnt:32
				res:32 += ID_CONST_BASE
				ret
			end

		// Internal helper: load_vreg(arg0=SpvCtx*, arg1=vreg_idx) -> ret0=ssa_u32_id
		load_vreg:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
					let ctx @ abi.s0, ptr_id @ abi.s1, res_id @ abi.s2
					ctx = a0
					ptr_id:32 = mem32[ctx + SpvCtx.vreg_base]
					ptr_id:32 += a1:32
					invoke new_id
					res_id:32 = res:32
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = res_id:32
					invoke write_word
					a0 = ctx
					a1:32 = ptr_id:32
					invoke write_word
					res:32 = res_id:32
				end
				ret
			end

		// Internal helper: store_vreg(arg0=SpvCtx*, arg1=vreg_idx, arg2=val_u32_id)
		store_vreg:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let ctx @ abi.s0, ptr_id @ abi.s1, val_id @ abi.s2
					ctx = a0
					ptr_id:32 = mem32[ctx + SpvCtx.vreg_base]
					ptr_id:32 += a1:32
					val_id:32 = a2:32
					a0 = ctx
					a1:32 = spv.OP_STORE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = ptr_id:32
					invoke write_word
					a0 = ctx
					a1:32 = val_id:32
					invoke write_word
				end
				ret
			end

		// Internal helper: bitcast(arg0=SpvCtx*, arg1=dst_type_id, arg2=src_id) -> ret0=res_id
		bitcast:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
					let ctx @ abi.s0, dst_ty @ abi.s1, src_id @ abi.s2, res_id @ abi.s3
					ctx = a0
					dst_ty:32 = a1:32
					src_id:32 = a2:32
					invoke new_id
					res_id:32 = res:32
					a0 = ctx
					a1:32 = OP_BITCAST
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = dst_ty:32
					invoke write_word
					a0 = ctx
					a1:32 = res_id:32
					invoke write_word
					a0 = ctx
					a1:32 = src_id:32
					invoke write_word
					res:32 = res_id:32
				end
				ret
			end

		// Internal helper: emit_binop(arg0=SpvCtx*, arg1=opcode, arg2=type_id, arg3=a_id, arg4=b_id) -> ret0=res_id
		emit_binop:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(res_id: u32), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
					let res @ abi.ret0
					let ctx @ abi.s0, op @ abi.s1, ty @ abi.s2, aid @ abi.s3, bid @ abi.s4
					ctx = a0
					op:32 = a1:32
					ty:32 = a2:32
					aid:32 = a3:32
					bid:32 = a4:32
					invoke new_id
					mem32[stack + frame.res_id] = res:32
					a0 = ctx
					a1:32 = op:32
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ty:32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.res_id]
					invoke write_word
					a0 = ctx
					a1:32 = aid:32
					invoke write_word
					a0 = ctx
					a1:32 = bid:32
					invoke write_word
					res:32 = mem32[stack + frame.res_id]
				end
				ret
			end

		// Internal helper: emit_glsl1(arg0=SpvCtx*, arg1=glsl_op, arg2=a_f32_id) -> ret0=res_f32_id
		emit_glsl1:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
					let ctx @ abi.s0, gop @ abi.s1, aid @ abi.s2, res_id @ abi.s3
					ctx = a0
					gop:32 = a1:32
					aid:32 = a2:32
					invoke new_id
					res_id:32 = res:32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = res_id:32
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = gop:32
					invoke write_word
					a0 = ctx
					a1:32 = aid:32
					invoke write_word
					res:32 = res_id:32
				end
				ret
			end

		// Internal helper: emit_glsl2(arg0=SpvCtx*, arg1=glsl_op, arg2=a_f32, arg3=b_f32) -> ret0=res_f32_id
		emit_glsl2:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0
					let ctx @ abi.s0, gop @ abi.s1, aid @ abi.s2, bid @ abi.s3, res_id @ abi.s4
					ctx = a0
					gop:32 = a1:32
					aid:32 = a2:32
					bid:32 = a3:32
					invoke new_id
					res_id:32 = res:32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 7
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = res_id:32
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = gop:32
					invoke write_word
					a0 = ctx
					a1:32 = aid:32
					invoke write_word
					a0 = ctx
					a1:32 = bid:32
					invoke write_word
					res:32 = res_id:32
				end
				ret
			end

		// Internal helper: emit_cmp(arg0=SpvCtx*, arg1=s0_vreg, arg2=s1_vreg, arg3=imm32(cmp | cmptype<<8)) -> ret0=bool_id (or 0 invalid)
		emit_cmp:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
					let tbl @ abi.t0, res @ abi.ret0
					let ctx @ abi.s0, av @ abi.s1, bv @ abi.s2, cmp_op @ abi.s3, cmp_ty @ abi.s4
					ctx = a0
					av:32 = a1:32
					bv:32 = a2:32
					cmp_op:32 = a3:32
					cmp_op:32 &= 0xff
					cmp_ty:32 = a3:32
					cmp_ty:32 >>= 8
					if cmp_op:32 >=u shir.SH_CMP_COUNT then
						goto .bad
					end
					if cmp_ty:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .bad
					end

					a0 = ctx
					a1:32 = av:32
					invoke load_vreg
					av:32 = res:32
					a0 = ctx
					a1:32 = bv:32
					invoke load_vreg
					bv:32 = res:32

					if cmp_ty:32 == shir.SH_CMPTYPE_F32 then
						a0 = ctx
						a1:32 = ID_T_F32
						a2:32 = av:32
						invoke bitcast
						av:32 = res:32
						a0 = ctx
						a1:32 = ID_T_F32
						a2:32 = bv:32
						invoke bitcast
						bv:32 = res:32
						addr.near @tbl, .tbl_f32
						goto .do_cmp
					end
					if cmp_ty:32 == shir.SH_CMPTYPE_S32 then
						addr.near @tbl, .tbl_s32
						goto .do_cmp
					end
					addr.near @tbl, .tbl_u32
					.do_cmp:
					a1:32 = mem16[tbl + cmp_op * 2]
					a0 = ctx
					a2:32 = ID_T_BOOL
					a3:32 = av:32
					a4:32 = bv:32
					invoke emit_binop
					goto .done
					.bad:
					tbl:32 = 1
					mem32[ctx + SpvCtx.err] = tbl:32
					res:32 = 0
					.done:
				end
				ret
			end
		.tbl_u32:
			word OP_ULESS_THAN, OP_ULESS_THAN_EQUAL, OP_UGREATER_THAN, OP_UGREATER_THAN_EQUAL, OP_IEQUAL, OP_INOT_EQUAL
		.tbl_s32:
			word OP_SLESS_THAN, OP_SLESS_THAN_EQUAL, OP_SGREATER_THAN, OP_SGREATER_THAN_EQUAL, OP_IEQUAL, OP_INOT_EQUAL
		.tbl_f32:
			word OP_FORD_LESS_THAN, OP_FORD_LESS_THAN_EQ, OP_FORD_GREATER_THAN, OP_FORD_GREATER_THAN_EQ, OP_FORD_EQUAL, OP_FUNORD_NOT_EQUAL

			align 4
			// Internal helper: pack_store_vec4(arg0=SpvCtx*, arg1=vreg_base, arg2=dst_ptr_id)
			// Loads v[base..base+3], bitcasts each u32 -> f32, constructs vec4, and emits OpStore dst_ptr_id.
		pack_store_vec4:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fids: u32[4]), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0
					let ctx @ abi.s0, vbase @ abi.s1, dst_ptr @ abi.s2, idx @ abi.s3, vec4_id @ abi.s4
					ctx = a0
					vbase:32 = a1:32
					dst_ptr:32 = a2:32
					idx:32 = 0
					while idx:32 <u 4 do
						a0 = ctx
						a1:32 = vbase:32
						a1:32 += idx:32
						invoke load_vreg
						a2:32 = res:32
						a0 = ctx
						a1:32 = ID_T_F32
						invoke bitcast
						addr_stack @a3, frame.fids
						mem32[a3 + idx * 4] = res:32
						idx:32 += 1
					end
					a0 = ctx
					invoke new_id
					vec4_id:32 = res:32
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_CONSTRUCT
					a2:32 = 7
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke write_word
					a0 = ctx
					a1:32 = vec4_id:32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.fids + 0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.fids + 4]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.fids + 8]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.fids + 12]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_STORE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = dst_ptr:32
					invoke write_word
					a0 = ctx
					a1:32 = vec4_id:32
					invoke write_word
				end
				ret
			end

		align 4
		// Internal helper: pass0(arg0=SpvCtx*, arg1=ShaderIr*, arg2=num_bufs) -> ret0=1 ok / 0 fail
		pass0:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir_ptr: u64, op_cnt: u64, num_bufs: u32), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, op @ abi.arg2, dst @ abi.arg3, src0 @ abi.arg4, src1 @ abi.arg5
					let imm @ abi.t0, tmp @ abi.t1, res @ abi.ret0
					let ctx @ abi.s0, ops @ abi.s1, op_idx @ abi.s2, max_vreg @ abi.s3, saw_end @ abi.s4

					ctx = a0
					mem64[stack + frame.ir_ptr] = a1
					mem32[stack + frame.num_bufs] = op:32
					ops = mem64[a1 + shir.ShaderIr.ops]
					tmp = mem64[a1 + shir.ShaderIr.count]
					mem64[stack + frame.op_cnt] = tmp
					op_idx = 0
					max_vreg:32 = 0
					saw_end:32 = 0

					.p0_lp:
					tmp = mem64[stack + frame.op_cnt]
					if op_idx >=u tmp then
						goto .p0_done
					end
					tmp = op_idx
					tmp <<= 3
					tmp += ops
					op:32 = mem8[tmp + shir.ShaderIrOp.op]
					dst:32 = mem8[tmp + shir.ShaderIrOp.dst]
					src0:32 = mem8[tmp + shir.ShaderIrOp.src0]
					src1:32 = mem8[tmp + shir.ShaderIrOp.src1]
					imm:32 = mem32[tmp + shir.ShaderIrOp.imm32]

					match op
						when 0 goto .p0_end
						when shir.SH_OP_FS_OUT goto .p0_fs_out
						when shir.SH_OP_VS_EXPORT_PRIM_ID then
							tmp:32 = mem32[ctx + SpvCtx.stage]
							if tmp:32 ~= shir.SH_STAGE_VERTEX then
								goto .p0_fail
							end
							goto .p0_nx
						when shir.SH_OP_ATOMIC_ADD_F32 goto .p0_atom_f32
						when shir.SH_OP_ATOMIC_CAS_U32 goto .p0_atom_cas
						when shir.SH_OP_STORE_U32 goto .p0_store
						when shir.SH_OP_IF, shir.SH_OP_WHILE_COND goto .p0_cmp
						when shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_END goto .p0_nx
						when shir.SH_OP_STORE_SHARED_U32 goto .p0_st_sh
						when shir.SH_OP_BARRIER goto .p0_bar
						when shir.SH_OP_SHARED_BYTES goto .p0_shbytes
						else
							if op:32 >u shir.SH_OP_MAX_S32 then
								goto .p0_fail
							end
					end

					// Remaining ops write `dst`; in VS, track varying outputs v8..v19 -> Location 0..2
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 == shir.SH_STAGE_VERTEX then
						if dst:32 >=u 8 then
							if dst:32 <u 20 then
								a0:32 = dst:32
								a0:32 -= 8
								a0:32 >>= 2
								a0:32 += 1
								a1:32 = mem32[ctx + SpvCtx.gfx_out]
								if a0:32 >u a1:32 then
									mem32[ctx + SpvCtx.gfx_out] = a0:32
								end
							end
						end
					end

					match op
						when shir.SH_OP_LOAD_U32 goto .p0_load
						when shir.SH_OP_MOV_UNIFORM goto .p0_unif
						when shir.SH_OP_MOV_SYS goto .p0_sys
						when shir.SH_OP_LOAD_SHARED_U32 goto .p0_ld_sh
						when shir.SH_OP_ATOMIC_ADD_U32 goto .p0_atom
						when shir.SH_OP_BARY_F goto .p0_bary
						when shir.SH_OP_SAMPLE_TEX2D goto .p0_tex2d
					end

					// Standard dst vreg check
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end

					if op:32 == shir.SH_OP_MOV_IMM then
						goto .p0_imm
					end
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end

					match op
						when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM goto .p0_shimm
						when shir.SH_OP_BFE_U32 goto .p0_bfe
						when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .p0_unpack_u4x8
						when shir.SH_OP_PACK_UNORM4X8_F32 goto .p0_pack_u4x8
						when shir.SH_OP_FSAT goto .p0_fsat
						when shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM goto .p0_imm
						when shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM goto .p0_fimm
						when shir.SH_OP_MOV_REG, shir.SH_OP_FNEG, shir.SH_OP_FABS, shir.SH_OP_FRCP, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FFLOOR, shir.SH_OP_U32_TO_F32, shir.SH_OP_F32_TO_U32, shir.SH_OP_S32_TO_F32, shir.SH_OP_F32_TO_S32, shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FFRACT goto .p0_nx
						when shir.SH_OP_SELECT, shir.SH_OP_FNMA goto .p0_ternary
						when shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN goto .p0_trig_turn
						when shir.SH_OP_CMP goto .p0_cmp_op
						when shir.SH_OP_FMAMK, shir.SH_OP_FMAAK goto .p0_fmak
						when shir.SH_OP_DDX, shir.SH_OP_DDY goto .p0_ddxy
						when shir.SH_OP_F16_LO_TO_F32, shir.SH_OP_F16_HI_TO_F32, shir.SH_OP_PACK_F16 goto .p0_f16
					end

					// Binary (ADD/SUB/MUL/AND/OR/XOR/FADD/FSUB/FMUL/FMIN/FMAX/FMA) -> check src1
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					if op:32 ~= shir.SH_OP_FMA then
						goto .p0_nx
					end
					.p0_ternary:
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					if imm:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if imm:32 >u max_vreg:32 then
						max_vreg:32 = imm:32
					end
					goto .p0_nx

					.p0_f16:
					tmp:32 = mem32[ctx + SpvCtx.tex_mask]
					tmp:32 |= 0x10000
					mem32[ctx + SpvCtx.tex_mask] = tmp:32
					if op:32 ~= shir.SH_OP_PACK_F16 then
						goto .p0_nx
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					goto .p0_nx

					.p0_bfe:
					a0 = ctx
					a1:32 = imm:32
					a1:32 &= 31
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					tmp = op_idx
					tmp <<= 3
					tmp += ops
					a1:32 = mem32[tmp + shir.ShaderIrOp.imm32]
					a1:32 >>= 8
					a1:32 &= 31
					a0 = ctx
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_unpack_u4x8:
					a0 = ctx
					a1:32 = imm:32
					a1:32 &= 3
					a1:32 <<= 3
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					a0 = ctx
					a1:32 = 8
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					a0 = ctx
					movi @a1:32, 0x3b808081
					op:32 = ID_T_F32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_pack_u4x8:
					if src0:32 >=u shir.VREG_MAX - 3 then
						goto .p0_fail
					end
					tmp:32 = src0:32
					tmp:32 += 3
					if tmp:32 >u max_vreg:32 then
						max_vreg:32 = tmp:32
					end
					tmp:32 = mem32[ctx + SpvCtx.tex_mask]
					tmp:32 |= 0x20000
					mem32[ctx + SpvCtx.tex_mask] = tmp:32
					goto .p0_nx

					.p0_fsat:
					a0 = ctx
					a1:32 = 0
					op:32 = ID_T_F32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_fmak:
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					goto .p0_fimm

					.p0_trig_turn:
					a0 = ctx
					movi @a1:32, 0x40c90fdb
					op:32 = ID_T_F32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_cmp_op:
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					a0:32 = imm:32
					a0:32 &= 0xff
					a1:32 = imm:32
					a1:32 >>= 8
					if a0:32 >=u shir.SH_CMP_COUNT then
						goto .p0_fail
					end
					if a1:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .p0_fail
					end
					a0 = ctx
					a1:32 = 0
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					a0 = ctx
					a1:32 = 1
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_ddxy:
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 == shir.SH_STAGE_FRAGMENT then
						goto .p0_nx
					end
					if tmp:32 ~= shir.SH_STAGE_COMPUTE then
						goto .p0_fail
					end
					tmp:32 = mem32[ctx + SpvCtx.compute_deriv_mode]
					if tmp:32 == SPV_COMPUTE_DERIV_QUADS then
						a0 = mem64[stack + frame.ir_ptr]
						a1:32 = mem32[a0 + shir.ShaderIr.local_x]
						if a1:32 <u 2 then
							goto .p0_fail
						end
						a1:32 &= 1
						if a1:32 ~= 0 then
							goto .p0_fail
						end
						a1:32 = mem32[a0 + shir.ShaderIr.local_y]
						if a1:32 <u 2 then
							goto .p0_fail
						end
						a1:32 &= 1
						if a1:32 ~= 0 then
							goto .p0_fail
						end
						tmp:32 = 1
						mem32[ctx + SpvCtx.has_compute_deriv] = tmp:32
						goto .p0_nx
					end
					if tmp:32 == SPV_COMPUTE_DERIV_LINEAR then
						a0 = mem64[stack + frame.ir_ptr]
						a1:32 = mem32[a0 + shir.ShaderIr.local_x]
						imm:32 = mem32[a0 + shir.ShaderIr.local_y]
						a1:32 *= imm:32
						imm:32 = mem32[a0 + shir.ShaderIr.local_z]
						a1:32 *= imm:32
						if a1:32 == 0 then
							goto .p0_fail
						end
						a1:32 &= 3
						if a1:32 ~= 0 then
							goto .p0_fail
						end
						tmp:32 = 1
						mem32[ctx + SpvCtx.has_compute_deriv] = tmp:32
						goto .p0_nx
					end
					goto .p0_fail

					.p0_store:
					tmp:32 = mem32[stack + frame.num_bufs]
					if dst:32 >=u tmp:32 then
						goto .p0_fail
					end
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					goto .p0_nx

					.p0_load:
					tmp:32 = mem32[stack + frame.num_bufs]
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >=u tmp:32 then
						goto .p0_fail
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					goto .p0_nx

					.p0_unif:
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >=u shir.UNIF_MAX then
						goto .p0_fail
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end
					a0:32 = src0:32
					a0:32 += 1
					a1:32 = mem32[ctx + SpvCtx.uses_unif]
					if a0:32 >u a1:32 then
						mem32[ctx + SpvCtx.uses_unif] = a0:32
					end
					a0 = ctx
					a1:32 = src0:32
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_sys:
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 == 0 then
						if src0:32 >=u shir.SH_SYS_COMPUTE_COUNT then
							goto .p0_fail
						end
						goto .p0_nx
					end
					if tmp:32 == shir.SH_STAGE_FRAGMENT then
						if src0:32 ~= shir.SH_SYS_PRIM_ID then
							goto .p0_fail
						end
						tmp:32 = mem32[ctx + SpvCtx.mrt_cfg]
						tmp:32 |= 0x01000000
						mem32[ctx + SpvCtx.mrt_cfg] = tmp:32
						goto .p0_nx
					end
					if tmp:32 ~= shir.SH_STAGE_VERTEX then
						goto .p0_fail
					end
					if src0:32 == shir.SH_SYS_INSTANCE_ID then
						tmp:32 = mem32[ctx + SpvCtx.gfx_in]
						tmp:32 |= 8
						mem32[ctx + SpvCtx.gfx_in] = tmp:32
						goto .p0_nx
					end
					if src0:32 <u shir.SH_SYS_IN_POS_X then
						goto .p0_fail
					end
					if src0:32 >=u shir.SH_SYS_INSTANCE_ID then
						goto .p0_fail
					end
					a0:32 = src0:32
					a0:32 -= shir.SH_SYS_IN_POS_X
					a0:32 >>= 2
					a1:32 = 1
					if a0:32 == 1 then
						a1:32 = 2
					end
					if a0:32 == 2 then
						a1:32 = 4
					end
					tmp:32 = mem32[ctx + SpvCtx.gfx_in]
					tmp:32 |= a1:32
					mem32[ctx + SpvCtx.gfx_in] = tmp:32
					goto .p0_nx

					.p0_cmp:
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					goto .p0_nx

					.p0_shimm:
					imm:32 &= 31
					.p0_imm:
					a0 = ctx
					a1:32 = imm:32
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_fimm:
					a0 = ctx
					a1:32 = imm:32
					op:32 = ID_T_F32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_ld_sh:
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 ~= 0 then
						goto .p0_fail
					end
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end
					goto .p0_nx

					.p0_st_sh:
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 ~= 0 then
						goto .p0_fail
					end
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					goto .p0_nx

					.p0_bar:
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 ~= 0 then
						goto .p0_fail
					end
					a0 = ctx
					a1:32 = SPV_SEM_ACQREL_WG
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_atom:
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					tmp:32 = mem32[stack + frame.num_bufs]
					if imm:32 >=u tmp:32 then
						goto .p0_fail
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					a0 = ctx
					a1:32 = 1
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_shbytes:
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 ~= 0 then
						goto .p0_fail
					end
					if imm:32 == 0 then
						goto .p0_nx
					end
					tmp:32 = imm:32
					tmp:32 &= 3
					if tmp:32 ~= 0 then
						goto .p0_fail
					end
					tmp:32 = shir.SH_MAX_SHARED_BYTES
					if imm:32 >u tmp:32 then
						goto .p0_fail
					end
					imm:32 >>= 2
					tmp:32 = mem32[ctx + SpvCtx.shared_w]
					if imm:32 <u tmp:32 then
						imm:32 = tmp:32
					end
					mem32[ctx + SpvCtx.shared_w] = imm:32
					goto .p0_nx

					.p0_bary:
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 ~= shir.SH_STAGE_FRAGMENT then
						goto .p0_fail
					end
					tmp:32 = saw_end:32
					tmp:32 &= 2
					if tmp:32 ~= 0 then
						goto .p0_fail
					end
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >=u 12 then
						goto .p0_fail
					end
					if imm:32 ~= 0 then
						saw_end:32 |= 2
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end
					a0:32 = src0:32
					a0:32 >>= 2
					a0:32 += 1
					a1:32 = mem32[ctx + SpvCtx.gfx_in]
					if a0:32 >u a1:32 then
						mem32[ctx + SpvCtx.gfx_in] = a0:32
					end
					goto .p0_nx

					.p0_fs_out:
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 ~= shir.SH_STAGE_FRAGMENT then
						goto .p0_fail
					end
					if dst:32 >=u shir.SH_MRT_MAX then
						goto .p0_fail
					end
					if src0:32 >=u shir.SH_MRT_FMT_COUNT then
						goto .p0_fail
					end
					a0:32 = 1
					if dst:32 == 1 then
						a0:32 = 2
					elseif dst:32 == 2 then
						a0:32 = 4
					elseif dst:32 == 3 then
						a0:32 = 8
					end
					a1:32 = mem32[ctx + SpvCtx.mrt_cfg]
					tmp:32 = a1:32
					tmp:32 &= a0:32
					if tmp:32 ~= 0 then
						goto .p0_fail
					end
					a1:32 |= a0:32
					tmp:32 = src0:32
					tmp:32 <<= 8
					if dst:32 == 1 then
						tmp:32 <<= 4
					elseif dst:32 == 2 then
						tmp:32 <<= 8
					elseif dst:32 == 3 then
						tmp:32 <<= 12
					end
					a1:32 |= tmp:32
					mem32[ctx + SpvCtx.mrt_cfg] = a1:32
					a0:32 = dst:32
					a0:32 <<= 2
					if src0:32 ~= shir.SH_MRT_FMT_R32U then
						a0:32 += 3
					end
					if a0:32 >u max_vreg:32 then
						max_vreg:32 = a0:32
					end
					goto .p0_nx

					.p0_atom_f32:
					tmp:32 = mem32[ctx + SpvCtx.mrt_cfg]
					tmp:32 |= 0x02000000
					mem32[ctx + SpvCtx.mrt_cfg] = tmp:32
					goto .p0_atom

					.p0_atom_cas:
					a0:32 = imm:32
					a0:32 &= 0xff                       // desired vreg
					a1:32 = imm:32
					a1:32 >>= 8
					a1:32 &= 0xff                       // buf_id
					if dst:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if a0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					tmp:32 = mem32[stack + frame.num_bufs]
					if a1:32 >=u tmp:32 then
						goto .p0_fail
					end
					if dst:32 >u max_vreg:32 then
						max_vreg:32 = dst:32
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					if a0:32 >u max_vreg:32 then
						max_vreg:32 = a0:32
					end
					a0 = ctx
					a1:32 = 1
					op:32 = ID_T_U32
					invoke intern_const
					if res:32 == 0 then
						goto .p0_fail
					end
					goto .p0_nx

					.p0_tex2d:
					if dst:32 >=u shir.VREG_MAX - 3 then
						goto .p0_fail
					end
					if src0:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if src1:32 >=u shir.VREG_MAX then
						goto .p0_fail
					end
					if imm:32 >=u shir.TEX_MAX then
						goto .p0_fail
					end
					a0:32 = dst:32
					a0:32 += 3
					if a0:32 >u max_vreg:32 then
						max_vreg:32 = a0:32
					end
					if src0:32 >u max_vreg:32 then
						max_vreg:32 = src0:32
					end
					if src1:32 >u max_vreg:32 then
						max_vreg:32 = src1:32
					end
					a1:32 = 1
					if imm:32 >=u 2 then
						a1:32 <<= 2
						imm:32 -= 2
					end
					if imm:32 == 1 then
						a1:32 <<= 1
					end
					tmp:32 = mem32[ctx + SpvCtx.tex_mask]
					tmp:32 |= a1:32
					mem32[ctx + SpvCtx.tex_mask] = tmp:32
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 ~= shir.SH_STAGE_FRAGMENT then
						a0 = ctx
						a1:32 = 0
						op:32 = ID_T_F32
						invoke intern_const
						if res:32 == 0 then
							goto .p0_fail
						end
					end
					goto .p0_nx

					.p0_end:
					saw_end:32 |= 1
					goto .p0_done
					.p0_nx:
					op_idx += 1
					goto .p0_lp

					.p0_done:
					tmp:32 = saw_end:32
					tmp:32 &= 1
					if tmp:32 == 0 then
						goto .p0_fail
					end
					a1:32 = mem32[ctx + SpvCtx.shared_w]
					if a1:32 ~= 0 then
						a0 = ctx
						op:32 = ID_T_U32
						invoke intern_const
						if res:32 == 0 then
							goto .p0_fail
						end
					end
					tmp:32 = mem32[ctx + SpvCtx.stage]
					if tmp:32 == shir.SH_STAGE_VERTEX then
						a0:32 = mem32[ctx + SpvCtx.gfx_out]
						a0:32 <<= 2
						a0:32 += 7
						if max_vreg:32 <u a0:32 then
							max_vreg:32 = a0:32
						end
					end
					if tmp:32 == shir.SH_STAGE_FRAGMENT then
						a0:32 = 1
						mem32[ctx + SpvCtx.gfx_out] = a0:32
						if max_vreg:32 <u 3 then
							max_vreg:32 = 3
						end
					end
					mem32[ctx + SpvCtx.max_vreg] = max_vreg:32
					res = 1
					goto .p0_ret
					.p0_fail:
					res = 0
					.p0_ret:
				end
				ret
			end

		align 4
		// Internal helper: emit_preamble(arg0=SpvCtx*, arg1=ShaderIr*, arg2=num_bufs)
		// Emits SPIR-V 1.0 header, capabilities, entry point, execution mode, decorations, types, constants, and globals.
		emit_preamble:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir_ptr: u64), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					let ctx @ abi.s0, num_bufs @ abi.s1, pv0 @ abi.s2, pv1 @ abi.s3, pv2 @ abi.s4

					ctx = a0
					mem64[stack + frame.ir_ptr] = a1
					num_bufs:32 = a2:32

					// ---- 1. SPIR-V 1.0 Header (5 words; bound patched at word[3] on finish) ----
					a0 = ctx
					movi @a1:32, spv.SPV_MAGIC
					invoke write_word
					a0 = ctx
					movi @a1:32, spv.SPV_VERSION_1_0
					invoke write_word
					a0 = ctx
					movi @a1:32, spv.SPV_GEN_SAPPHIRE
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word

					// ---- 2. OpCapability Shader (+ Geometry if FS uses prim_id, + ComputeDerivativeGroup*KHR) ----
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = spv.SPV_CAP_SHADER
					invoke write_word
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0x01000000
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_CAPABILITY
						a2:32 = 2
						invoke hdr
						a0 = ctx
						a1:32 = SPV_CAP_GEOMETRY
						invoke write_word
					end
					t0:32 = mem32[ctx + SpvCtx.has_compute_deriv]
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_CAPABILITY
						a2:32 = 2
						invoke hdr
						a0 = ctx
						t1:32 = mem32[ctx + SpvCtx.compute_deriv_mode]
						if t1:32 == SPV_COMPUTE_DERIV_QUADS then
							movi @a1:32, SPV_CAP_COMPUTE_DERIV_QUADS
						else
							movi @a1:32, SPV_CAP_COMPUTE_DERIV_LINEAR
						end
						invoke write_word

						// ---- 2b. OpExtension "SPV_KHR_compute_shader_derivatives" (10 words) ----
						a0 = ctx
						a1:32 = OP_EXTENSION
						a2:32 = 10
						invoke hdr
						a0 = ctx
						movi @a1:32, 0x5f565053     // "SPV_"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x5f52484b     // "KHR_"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x706d6f63     // "comp"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x5f657475     // "ute_"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x64616873     // "shad"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x645f7265     // "er_d"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x76697265     // "eriv"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x76697461     // "ativ"
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x00007365     // "es\0\0"
						invoke write_word
					end

					// ---- 3. %1 = OpExtInstImport "GLSL.std.450" (6 words) ----
					a0 = ctx
					a1:32 = spv.OP_EXT_INST_IMPORT
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					movi @a1:32, 0x4c534c47
					invoke write_word
					a0 = ctx
					movi @a1:32, 0x6474732e
					invoke write_word
					a0 = ctx
					movi @a1:32, 0x3035342e
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word

					// ---- 4. OpMemoryModel Logical GLSL450 ----
					a0 = ctx
					a1:32 = spv.OP_MEMORY_MODEL
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = spv.SPV_ADDR_LOGICAL
					invoke write_word
					a0 = ctx
					a1:32 = spv.SPV_MEM_GLSL450
					invoke write_word

					// ---- 5. OpEntryPoint & 6. OpExecutionMode (stage-aware: Compute / Vertex / Fragment) ----
					pv0:32 = mem32[ctx + SpvCtx.stage]
					if pv0:32 == 0 then
						// Compute: OpEntryPoint GLCompute %main "main" %25 %26 %27 (8 words)
						a0 = ctx
						a1:32 = spv.OP_ENTRY_POINT
						a2:32 = 8
						invoke hdr
						a0 = ctx
						a1:32 = spv.SPV_EXEC_GLCOMP
						invoke write_word
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx.main_id]
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x6e69616d
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_LOCAL_ID
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_WG_ID
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_GLOBAL_ID
						invoke write_word

						// OpExecutionMode %main LocalSize lx ly lz
						a0 = ctx
						a1:32 = spv.OP_EXECUTION_MODE
						a2:32 = 6
						invoke hdr
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx.main_id]
						invoke write_word
						a0 = ctx
						a1:32 = SPV_MODE_LOCAL_SIZE
						invoke write_word
						pv2 = mem64[stack + frame.ir_ptr]
						a0 = ctx
						a1:32 = mem32[pv2 + shir.ShaderIr.local_x]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[pv2 + shir.ShaderIr.local_y]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[pv2 + shir.ShaderIr.local_z]
						invoke write_word

						t0:32 = mem32[ctx + SpvCtx.has_compute_deriv]
						if t0:32 ~= 0 then
							// OpExecutionMode %main DerivativeGroup{Quads,Linear}KHR
							a0 = ctx
							a1:32 = spv.OP_EXECUTION_MODE
							a2:32 = 3
							invoke hdr
							a0 = ctx
							a1:32 = mem32[ctx + SpvCtx.main_id]
							invoke write_word
							a0 = ctx
							t1:32 = mem32[ctx + SpvCtx.compute_deriv_mode]
							if t1:32 == SPV_COMPUTE_DERIV_QUADS then
								movi @a1:32, SPV_MODE_DERIV_GROUP_QUADS
							else
								movi @a1:32, SPV_MODE_DERIV_GROUP_LINEAR
							end
							invoke write_word
						end
						goto .dec_stage
					end

					if pv0:32 == shir.SH_STAGE_VERTEX then
						pv1:32 = mem32[ctx + SpvCtx.gfx_in]
						pv2:32 = mem32[ctx + SpvCtx.gfx_out]
						a2:32 = pv2:32
						a2:32 += 6
						t0:32 = pv1:32
						t0:32 &= 1
						if t0:32 ~= 0 then
							a2:32 += 1
						end
						t0:32 = pv1:32
						t0:32 &= 2
						if t0:32 ~= 0 then
							a2:32 += 1
						end
						t0:32 = pv1:32
						t0:32 &= 4
						if t0:32 ~= 0 then
							a2:32 += 1
						end
						t0:32 = pv1:32
						t0:32 &= 8
						if t0:32 ~= 0 then
							a2:32 += 1
						end
						a0 = ctx
						a1:32 = spv.OP_ENTRY_POINT
						invoke hdr
						a0 = ctx
						a1:32 = spv.SPV_EXEC_VERTEX
						invoke write_word
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx.main_id]
						invoke write_word
						a0 = ctx
						movi @a1:32, 0x6e69616d
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_GL_PERV
						invoke write_word
						t0:32 = pv1:32
						t0:32 &= 1
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = ID_V_IN_POS
							invoke write_word
						end
						t0:32 = pv1:32
						t0:32 &= 2
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = ID_V_IN_COL
							invoke write_word
						end
						t0:32 = pv1:32
						t0:32 &= 4
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = ID_V_IN_UV
							invoke write_word
						end
						t0:32 = pv1:32
						t0:32 &= 8
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = ID_V_INSTANCE_ID
							invoke write_word
						end
						pv1:32 = 0
						while pv1:32 <u pv2:32 do
							a0 = ctx
							a1:32 = pv1:32
							a1:32 += ID_V_OUT0
							invoke write_word
							pv1:32 += 1
						end
						goto .dec_stage
					end

					// Fragment: interface vars = active MRTs + gfx_in (VAR0..N-1) + optional PRIM_ID
					pv1:32 = mem32[ctx + SpvCtx.gfx_in]
					a2:32 = pv1:32
					a2:32 += 5
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t1:32 = t0:32
					t1:32 &= 0xf
					if t1:32 == 0 then
						a2:32 += 1                      // legacy MRT0
					else
						pv2:32 = 0
						while pv2:32 <u shir.SH_MRT_MAX do
							a0:32 = t1:32
							a0:32 &= 1
							if a0:32 ~= 0 then
								a2:32 += 1
							end
							t1:32 >>= 1
							pv2:32 += 1
						end
					end
					t1:32 = t0:32
					t1:32 &= 0x01000000
					if t1:32 ~= 0 then
						a2:32 += 1                      // ID_V_PRIM_ID
					end
					a0 = ctx
					a1:32 = spv.OP_ENTRY_POINT
					invoke hdr
					a0 = ctx
					a1:32 = spv.SPV_EXEC_FRAGMENT
					invoke write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.main_id]
					invoke write_word
					a0 = ctx
					movi @a1:32, 0x6e69616d
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0xf
					if t0:32 == 0 then
						a0 = ctx
						a1:32 = ID_V_OUT0
						invoke write_word
					else
						pv2:32 = 0
						while pv2:32 <u shir.SH_MRT_MAX do
							t1:32 = mem32[ctx + SpvCtx.mrt_cfg]
							t0:32 = 1
							if pv2:32 == 1 then
								t0:32 = 2
							elseif pv2:32 == 2 then
								t0:32 = 4
							elseif pv2:32 == 3 then
								t0:32 = 8
							end
							t1:32 &= t0:32
							if t1:32 ~= 0 then
								a0 = ctx
								if pv2:32 == 3 then
									a1:32 = ID_V_OUT3
								else
									a1:32 = pv2:32
									a1:32 += ID_V_OUT0
								end
								invoke write_word
							end
							pv2:32 += 1
						end
					end
					pv2:32 = 0
					while pv2:32 <u pv1:32 do
						a0 = ctx
						a1:32 = pv2:32
						a1:32 += ID_V_VAR0
						invoke write_word
						pv2:32 += 1
					end
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0x01000000
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke write_word
					end
					a0 = ctx
					a1:32 = spv.OP_EXECUTION_MODE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.main_id]
					invoke write_word
					a0 = ctx
					a1:32 = spv.SPV_MODE_ORIGIN_UPPER_LEFT
					invoke write_word

					// ---- 7. Annotations ----
					.dec_stage:
					pv0:32 = mem32[ctx + SpvCtx.stage]
					if pv0:32 == 0 then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_V_LOCAL_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BUILTIN
						invoke write_word
						a0 = ctx
						a1:32 = SPV_BUILTIN_LOCAL_ID
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_V_WG_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BUILTIN
						invoke write_word
						a0 = ctx
						a1:32 = SPV_BUILTIN_WG_ID
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_V_GLOBAL_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BUILTIN
						invoke write_word
						a0 = ctx
						a1:32 = SPV_BUILTIN_GLOBAL_ID
						invoke write_word
						goto .dec_ftex
					end

					if pv0:32 == shir.SH_STAGE_VERTEX then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_GL_PERV
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BLOCK
						invoke write_word
						a0 = ctx
						a1:32 = spv.OP_MEMBER_DECORATE
						a2:32 = 5
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_GL_PERV
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BUILTIN
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_BUILTIN_POSITION
						invoke write_word
						pv1:32 = mem32[ctx + SpvCtx.gfx_in]
						pv2:32 = 0
						while pv2:32 <u 3 do
							t0:32 = pv1:32
							t0:32 &= 1
							if t0:32 ~= 0 then
								a0 = ctx
								a1:32 = spv.OP_DECORATE
								a2:32 = 4
								invoke hdr
								a0 = ctx
								a1:32 = pv2:32
								a1:32 += ID_V_IN_POS
								invoke write_word
								a0 = ctx
								a1:32 = spv.SPV_DEC_LOCATION
								invoke write_word
								a0 = ctx
								a1:32 = pv2:32
								invoke write_word
							end
							pv1:32 >>= 1
							pv2:32 += 1
						end
						t0:32 = mem32[ctx + SpvCtx.gfx_in]
						t0:32 &= 8
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_V_INSTANCE_ID
							invoke write_word
							a0 = ctx
							a1:32 = spv.SPV_DEC_BUILTIN
							invoke write_word
							a0 = ctx
							a1:32 = SPV_BUILTIN_INSTANCE_INDEX
							invoke write_word
						end
						pv1:32 = mem32[ctx + SpvCtx.gfx_out]
						pv2:32 = 0
						while pv2:32 <u pv1:32 do
							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = pv2:32
							a1:32 += ID_V_OUT0
							invoke write_word
							a0 = ctx
							a1:32 = spv.SPV_DEC_LOCATION
							invoke write_word
							a0 = ctx
							a1:32 = pv2:32
							invoke write_word
							pv2:32 += 1
						end
						goto .dec_ftex
					end

					// Fragment decorations (active MRT Locations + VAR0..N-1 + optional BuiltIn PrimitiveId + Flat)
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0xf
					if t0:32 == 0 then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_V_OUT0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_LOCATION
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
					else
						pv2:32 = 0
						while pv2:32 <u shir.SH_MRT_MAX do
							t1:32 = mem32[ctx + SpvCtx.mrt_cfg]
							t0:32 = 1
							if pv2:32 == 1 then
								t0:32 = 2
							elseif pv2:32 == 2 then
								t0:32 = 4
							elseif pv2:32 == 3 then
								t0:32 = 8
							end
							t1:32 &= t0:32
							if t1:32 ~= 0 then
								a0 = ctx
								a1:32 = spv.OP_DECORATE
								a2:32 = 4
								invoke hdr
								a0 = ctx
								if pv2:32 == 3 then
									a1:32 = ID_V_OUT3
								else
									a1:32 = pv2:32
									a1:32 += ID_V_OUT0
								end
								invoke write_word
								a0 = ctx
								a1:32 = spv.SPV_DEC_LOCATION
								invoke write_word
								a0 = ctx
								a1:32 = pv2:32
								invoke write_word
							end
							pv2:32 += 1
						end
					end
					pv1:32 = mem32[ctx + SpvCtx.gfx_in]
					pv2:32 = 0
					while pv2:32 <u pv1:32 do
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = pv2:32
						a1:32 += ID_V_VAR0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_LOCATION
						invoke write_word
						a0 = ctx
						a1:32 = pv2:32
						invoke write_word
						pv2:32 += 1
					end
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0x01000000
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BUILTIN
						invoke write_word
						a0 = ctx
						a1:32 = SPV_BUILTIN_PRIMITIVE_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke write_word
						a0 = ctx
						a1:32 = SPV_DEC_FLAT
						invoke write_word
					end

					.dec_ftex:
					pv1:32 = mem32[ctx + SpvCtx.tex_mask]
					pv2:32 = 0
					while pv2:32 <u shir.TEX_MAX do
						t0:32 = pv1:32
						t0:32 &= 1
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = pv2:32
							a1:32 += ID_V_TEX0
							invoke write_word
							a0 = ctx
							a1:32 = SPV_DEC_DESC_SET
							invoke write_word
							a0 = ctx
							a1:32 = 0
							invoke write_word
							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = pv2:32
							a1:32 += ID_V_TEX0
							invoke write_word
							a0 = ctx
							a1:32 = SPV_DEC_BINDING
							invoke write_word
							a0 = ctx
							a1:32 = pv2:32
							a1:32 += shir.BUF_MAX
							invoke write_word
						end
						pv1:32 >>= 1
						pv2:32 += 1
					end

					// SSBO decorations (if num_bufs > 0)
					.dec_ssbo:
					if num_bufs:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_RTARR
						invoke write_word
						a0 = ctx
						a1:32 = SPV_DEC_ARRAY_STRIDE
						invoke write_word
						a0 = ctx
						a1:32 = 4
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_SSBO_BLK
						invoke write_word
						a0 = ctx
						a1:32 = SPV_DEC_BUFFER_BLOCK
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_MEMBER_DECORATE
						a2:32 = 5
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_SSBO_BLK
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_OFFSET
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word

						pv0:32 = 0
						while pv0:32 <u num_bufs:32 do
							pv1:32 = pv0:32
							pv1:32 += ID_V_BUF0
							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = pv1:32
							invoke write_word
							a0 = ctx
							a1:32 = SPV_DEC_DESC_SET
							invoke write_word
							a0 = ctx
							a1:32 = 0
							invoke write_word

							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = pv1:32
							invoke write_word
							a0 = ctx
							a1:32 = SPV_DEC_BINDING
							invoke write_word
							a0 = ctx
							a1:32 = pv0:32
							invoke write_word
							pv0:32 += 1
						end
					end

					t0:32 = mem32[ctx + SpvCtx.uses_unif]
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_U32_16
						invoke write_word
						a0 = ctx
						a1:32 = SPV_DEC_ARRAY_STRIDE
						invoke write_word
						a0 = ctx
						a1:32 = 4
						t0:32 = mem32[ctx + SpvCtx.unif_ubo]
						if t0:32 ~= 0 then
							a1:32 = 16
						end
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_PC_BLK
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BLOCK
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_MEMBER_DECORATE
						a2:32 = 5
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_PC_BLK
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_OFFSET
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word

						t0:32 = mem32[ctx + SpvCtx.unif_ubo]
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_V_PC
							invoke write_word
							a0 = ctx
							a1:32 = SPV_DEC_DESC_SET
							invoke write_word
							a0 = ctx
							a1:32 = 0
							invoke write_word

							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_V_PC
							invoke write_word
							a0 = ctx
							a1:32 = SPV_DEC_BINDING
							invoke write_word
							a0 = ctx
							a1:32 = SPV_UBO_BINDING
							invoke write_word
						end
					end

					// ---- 8. Types, Constants & Global Variables ----
					a0 = ctx
					a1:32 = spv.OP_TYPE_VOID
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_VOID
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_FUNCTION
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_FN
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_VOID
					invoke write_word

					a0 = ctx
					a1:32 = OP_TYPE_BOOL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_BOOL
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_INT
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = 32
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_INT
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_S32
					invoke write_word
					a0 = ctx
					a1:32 = 32
					invoke write_word
					a0 = ctx
					a1:32 = 1
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_FLOAT
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = 32
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_VECTOR
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_UVEC3
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = 3
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_IN_UV3
					invoke write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_INPUT
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_UVEC3
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_FN_U32
					invoke write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_FUNCTION
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word

					// Built-in constants %20=16, %21=0, %22=2, %23=31, %24=1.0f (before OpTypeArray!)
					a0 = ctx
					a1:32 = spv.OP_CONSTANT
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_16
					invoke write_word
					a0 = ctx
					a1:32 = 16
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_CONSTANT
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_CONSTANT
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_2
					invoke write_word
					a0 = ctx
					a1:32 = 2
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_CONSTANT
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_31
					invoke write_word
					a0 = ctx
					a1:32 = 31
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_CONSTANT
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_F1
					invoke write_word
					a0 = ctx
					movi @a1:32, 0x3f800000
					invoke write_word

					// SSBO types %11..%14 (if num_bufs > 0)
					if num_bufs:32 ~= 0 then
						a0 = ctx
						a1:32 = OP_TYPE_RUNTIME_ARRAY
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_RTARR
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_STRUCT
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_SSBO_BLK
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_RTARR
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_UNI_BLK
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_UNIFORM
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_SSBO_BLK
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_UNI_U32
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_UNIFORM
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32
						invoke write_word
					end

					pv0:32 = mem32[ctx + SpvCtx.uses_unif]
					if pv0:32 ~= 0 then
						t0:32 = mem32[ctx + SpvCtx.unif_ubo]
						if t0:32 ~= 0 then
							// Extension-free Vulkan 1.0 std140 UBO: struct { uvec4 data[16]; } (ArrayStride 16, 256 bytes)
							a0 = ctx
							a1:32 = spv.OP_TYPE_VECTOR
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_T_UVEC4
							invoke write_word
							a0 = ctx
							a1:32 = ID_T_U32
							invoke write_word
							a0 = ctx
							a1:32 = 4
							invoke write_word

							a0 = ctx
							a1:32 = OP_TYPE_ARRAY
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_T_U32_16
							invoke write_word
							a0 = ctx
							a1:32 = ID_T_UVEC4
							invoke write_word
							a0 = ctx
							a1:32 = ID_C_16
							invoke write_word
						else
							pv1:32 = ID_C_16
							if pv0:32 >u 16 then
								a0 = ctx
								a1:32 = spv.OP_CONSTANT
								a2:32 = 4
								invoke hdr
								a0 = ctx
								a1:32 = ID_T_U32
								invoke write_word
								a0 = ctx
								a1:32 = ID_C_UNIF_LEN
								invoke write_word
								a0 = ctx
								a1:32 = 32
								if pv0:32 >u 32 then
									a1:32 = shir.UNIF_MAX
								end
								invoke write_word
								pv1:32 = ID_C_UNIF_LEN
							end

							a0 = ctx
							a1:32 = OP_TYPE_ARRAY
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_T_U32_16
							invoke write_word
							a0 = ctx
							a1:32 = ID_T_U32
							invoke write_word
							a0 = ctx
							a1:32 = pv1:32
							invoke write_word
						end

						a0 = ctx
						a1:32 = spv.OP_TYPE_STRUCT
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_PC_BLK
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32_16
						invoke write_word

						pv1:32 = spv.SPV_SC_PUSH_CONSTANT
						t0:32 = mem32[ctx + SpvCtx.unif_ubo]
						if t0:32 ~= 0 then
							pv1:32 = spv.SPV_SC_UNIFORM
						end

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_PC_BLK
						invoke write_word
						a0 = ctx
						a1:32 = pv1:32
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_PC_BLK
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_PC_U32
						invoke write_word
						a0 = ctx
						a1:32 = pv1:32
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32
						invoke write_word
					end

					// Emit graphics / texture / pack_unorm4x8 types (vec4, vec2, gl_PerVertex, pointers, sampler2D)
					pv0:32 = mem32[ctx + SpvCtx.stage]
					t0:32 = mem32[ctx + SpvCtx.tex_mask]
					movi @t1:32, 0x2000f
					t0:32 &= t1:32
					t1:32 = pv0:32
					t1:32 |= t0:32
					if t1:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_TYPE_VECTOR
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_FVEC4
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_F32
						invoke write_word
						a0 = ctx
						a1:32 = 4
						invoke write_word
					end
					if pv0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_OUT_FV4
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_OUTPUT
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_FVEC4
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_FV4
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_FVEC4
						invoke write_word

						if pv0:32 == shir.SH_STAGE_VERTEX then
							a0 = ctx
							a1:32 = spv.OP_TYPE_STRUCT
							a2:32 = 3
							invoke hdr
							a0 = ctx
							a1:32 = ID_T_GL_PERV
							invoke write_word
							a0 = ctx
							a1:32 = ID_T_FVEC4
							invoke write_word

							a0 = ctx
							a1:32 = spv.OP_TYPE_POINTER
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_PTR_OUT_GLP
							invoke write_word
							a0 = ctx
							a1:32 = spv.SPV_SC_OUTPUT
							invoke write_word
							a0 = ctx
							a1:32 = ID_T_GL_PERV
							invoke write_word
							t0:32 = mem32[ctx + SpvCtx.gfx_in]
							t0:32 &= 8
							if t0:32 ~= 0 then
								a0 = ctx
								a1:32 = spv.OP_TYPE_POINTER
								a2:32 = 4
								invoke hdr
								a0 = ctx
								a1:32 = ID_VS_PTR_IN_U32
								invoke write_word
								a0 = ctx
								a1:32 = spv.SPV_SC_INPUT
								invoke write_word
								a0 = ctx
								a1:32 = ID_T_U32
								invoke write_word
							end
						else
							// Fragment optional u32 Input (PrimitiveId) & Output (R32U MRT) pointer types
							t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
							t1:32 = t0:32
							t1:32 &= 0x01000000
							if t1:32 ~= 0 then
								a0 = ctx
								a1:32 = spv.OP_TYPE_POINTER
								a2:32 = 4
								invoke hdr
								a0 = ctx
								a1:32 = ID_PTR_IN_U32
								invoke write_word
								a0 = ctx
								a1:32 = spv.SPV_SC_INPUT
								invoke write_word
								a0 = ctx
								a1:32 = ID_T_U32
								invoke write_word
							end
							// Check if any active MRT uses SH_MRT_FMT_R32U (1)
							pv1:32 = 0
							pv2:32 = 0
							while pv2:32 <u shir.SH_MRT_MAX do
								t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
								t1:32 = 1
								if pv2:32 == 1 then
									t1:32 = 2
								elseif pv2:32 == 2 then
									t1:32 = 4
								elseif pv2:32 == 3 then
									t1:32 = 8
								end
								t1:32 &= t0:32
								if t1:32 ~= 0 then
									t0:32 >>= 8
									if pv2:32 == 1 then
										t0:32 >>= 4
									elseif pv2:32 == 2 then
										t0:32 >>= 8
									elseif pv2:32 == 3 then
										t0:32 >>= 12
									end
									t0:32 &= 0xf
									if t0:32 == shir.SH_MRT_FMT_R32U then
										pv1:32 = 1
									end
								end
								pv2:32 += 1
							end
							if pv1:32 ~= 0 then
								a0 = ctx
								a1:32 = spv.OP_TYPE_POINTER
								a2:32 = 4
								invoke hdr
								a0 = ctx
								a1:32 = ID_PTR_OUT_U32
								invoke write_word
								a0 = ctx
								a1:32 = spv.SPV_SC_OUTPUT
								invoke write_word
								a0 = ctx
								a1:32 = ID_T_U32
								invoke write_word
							end
						end
					end

					t0:32 = mem32[ctx + SpvCtx.tex_mask]
					t0:32 &= 0xf
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_TYPE_VECTOR
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_FVEC2
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_F32
						invoke write_word
						a0 = ctx
						a1:32 = 2
						invoke write_word

						a0 = ctx
						a1:32 = OP_TYPE_IMAGE
						a2:32 = 9
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_IMG2D
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_F32
						invoke write_word
						a0 = ctx
						a1:32 = 1
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word
						a0 = ctx
						a1:32 = 1
						invoke write_word
						a0 = ctx
						a1:32 = 0
						invoke write_word

						a0 = ctx
						a1:32 = OP_TYPE_SAMPLED_IMAGE
						a2:32 = 3
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_SAMPIMG
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_IMG2D
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_UC_SIMG
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_SAMPIMG
						invoke write_word
					end

					// If f16 ops are used and ID_T_FVEC2 was not already emitted by textures, emit %vec2 now!
					t0:32 = mem32[ctx + SpvCtx.tex_mask]
					t1:32 = t0:32
					t1:32 &= 0x10000
					if t1:32 ~= 0 then
						t0:32 &= 0xf
						if t0:32 == 0 then
							a0 = ctx
							a1:32 = spv.OP_TYPE_VECTOR
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_T_FVEC2
							invoke write_word
							a0 = ctx
							a1:32 = ID_T_F32
							invoke write_word
							a0 = ctx
							a1:32 = 2
							invoke write_word
						end
					end

					// Emit Pass-0 deduplicated u32/f32 OpConstants at IDs ID_CONST_BASE..
					pv1:32 = mem32[ctx + SpvCtx.num_consts]
					if pv1:32 == 0 then
						t0 = 1
						mem64[ctx + SpvCtx.const_off] = t0
					else
						// Verify room for 4*cnt OpConstant words + >=9 function words (zero overlap with tail table)
						t0:32 = mem32[ctx + SpvCtx.err]
						if t0:32 == 0 then
							a0 = pv1
							a0 <<= 2
							a1 = mem64[ctx + SpvCtx.out_words]
							a0 += a1
							a0 += 9
							a2 = mem64[ctx + SpvCtx.out_cap]
							if a0 >u a2 then
								t0:32 = 1
								mem32[ctx + SpvCtx.err] = t0:32
							else
								// Reverse (val, ty) pairs in-place at out_buf + (out_cap - 2*cnt) * 4
								pv2 = a2
								t0 = pv1
								t0 <<= 1
								pv2 -= t0
								pv2 <<= 2
								t0 = mem64[ctx + SpvCtx.out_buf]
								pv2 += t0
								a0 = pv2
								t0 = pv1
								t0 -= 1
								t0 <<= 3
								a1 = pv2
								a1 += t0
								while a0 <u a1 do
									t0:32 = mem32[a0 + 0]
									t1:32 = mem32[a1 + 0]
									mem32[a0 + 0] = t1:32
									mem32[a1 + 0] = t0:32
									t0:32 = mem32[a0 + 4]
									t1:32 = mem32[a1 + 4]
									mem32[a0 + 4] = t1:32
									mem32[a1 + 4] = t0:32
									a0 += 8
									a1 -= 8
								end
								t0 = mem64[ctx + SpvCtx.out_words]
								mem64[ctx + SpvCtx.const_off] = t0
								pv0:32 = 0
								while pv0:32 <u pv1:32 do
									a0 = ctx
									a1:32 = spv.OP_CONSTANT
									a2:32 = 4
									invoke hdr
									a0 = ctx
									a1:32 = mem32[pv2 + 4]
									invoke write_word
									a0 = ctx
									a1:32 = pv0:32
									a1:32 += ID_CONST_BASE
									invoke write_word
									a0 = ctx
									a1:32 = mem32[pv2 + 0]
									invoke write_word
									pv2 += 8
									pv0:32 += 1
								end
							end
						end
					end

					// Global interface variables (%25..%27 Input, optional %28 PushConstant, %29.. Uniform SSBOs, optional %36 Workgroup)
					t0:32 = mem32[ctx + SpvCtx.shared_w]
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = t0:32
						a2:32 = ID_T_U32
						invoke intern_const
						pv1:32 = res:32
						a0 = ctx
						a1:32 = OP_TYPE_ARRAY
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_SH_ARR
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32
						invoke write_word
						a0 = ctx
						a1:32 = pv1:32
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_WG_ARR
						invoke write_word
						a0 = ctx
						a1:32 = SPV_SC_WORKGROUP
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_SH_ARR
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_WG_U32
						invoke write_word
						a0 = ctx
						a1:32 = SPV_SC_WORKGROUP
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_WG_ARR
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_SHARED
						invoke write_word
						a0 = ctx
						a1:32 = SPV_SC_WORKGROUP
						invoke write_word
					end

					pv0:32 = mem32[ctx + SpvCtx.stage]
					if pv0:32 == 0 then
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_UV3
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_LOCAL_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_UV3
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_WG_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke write_word

						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_UV3
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_GLOBAL_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke write_word
						goto .gv_ftex
					end

					if pv0:32 == shir.SH_STAGE_VERTEX then
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_OUT_GLP
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_GL_PERV
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_OUTPUT
						invoke write_word
						pv1:32 = mem32[ctx + SpvCtx.gfx_in]
						pv2:32 = 0
						while pv2:32 <u 3 do
							t0:32 = pv1:32
							t0:32 &= 1
							if t0:32 ~= 0 then
								a0 = ctx
								a1:32 = spv.OP_VARIABLE
								a2:32 = 4
								invoke hdr
								a0 = ctx
								a1:32 = ID_PTR_IN_FV4
								invoke write_word
								a0 = ctx
								a1:32 = pv2:32
								a1:32 += ID_V_IN_POS
								invoke write_word
								a0 = ctx
								a1:32 = spv.SPV_SC_INPUT
								invoke write_word
							end
							pv1:32 >>= 1
							pv2:32 += 1
						end
						t0:32 = mem32[ctx + SpvCtx.gfx_in]
						t0:32 &= 8
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_VARIABLE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_VS_PTR_IN_U32
							invoke write_word
							a0 = ctx
							a1:32 = ID_V_INSTANCE_ID
							invoke write_word
							a0 = ctx
							a1:32 = spv.SPV_SC_INPUT
							invoke write_word
						end
						pv1:32 = mem32[ctx + SpvCtx.gfx_out]
						pv2:32 = 0
						while pv2:32 <u pv1:32 do
							a0 = ctx
							a1:32 = spv.OP_VARIABLE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_PTR_OUT_FV4
							invoke write_word
							a0 = ctx
							a1:32 = pv2:32
							a1:32 += ID_V_OUT0
							invoke write_word
							a0 = ctx
							a1:32 = spv.SPV_SC_OUTPUT
							invoke write_word
							pv2:32 += 1
						end
						goto .gv_ftex
					end

					// Fragment globals (active MRT outputs + VAR0..N-1 + optional PrimitiveId)
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0xf
					if t0:32 == 0 then
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_OUT_FV4
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_OUT0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_OUTPUT
						invoke write_word
					else
						pv2:32 = 0
						while pv2:32 <u shir.SH_MRT_MAX do
							t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
							t1:32 = 1
							if pv2:32 == 1 then
								t1:32 = 2
							elseif pv2:32 == 2 then
								t1:32 = 4
							elseif pv2:32 == 3 then
								t1:32 = 8
							end
							t1:32 &= t0:32
							if t1:32 ~= 0 then
								t0:32 >>= 8
								if pv2:32 == 1 then
									t0:32 >>= 4
								elseif pv2:32 == 2 then
									t0:32 >>= 8
								elseif pv2:32 == 3 then
									t0:32 >>= 12
								end
								t0:32 &= 0xf
								pv1:32 = ID_PTR_OUT_FV4
								if t0:32 == shir.SH_MRT_FMT_R32U then
									pv1:32 = ID_PTR_OUT_U32
								end
								a0 = ctx
								a1:32 = spv.OP_VARIABLE
								a2:32 = 4
								invoke hdr
								a0 = ctx
								a1:32 = pv1:32
								invoke write_word
								a0 = ctx
								if pv2:32 == 3 then
									a1:32 = ID_V_OUT3
								else
									a1:32 = pv2:32
									a1:32 += ID_V_OUT0
								end
								invoke write_word
								a0 = ctx
								a1:32 = spv.SPV_SC_OUTPUT
								invoke write_word
							end
							pv2:32 += 1
						end
					end
					pv1:32 = mem32[ctx + SpvCtx.gfx_in]
					pv2:32 = 0
					while pv2:32 <u pv1:32 do
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_FV4
						invoke write_word
						a0 = ctx
						a1:32 = pv2:32
						a1:32 += ID_V_VAR0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke write_word
						pv2:32 += 1
					end
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0x01000000
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_U32
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke write_word
					end

					.gv_ftex:
					pv1:32 = mem32[ctx + SpvCtx.tex_mask]
					pv2:32 = 0
					while pv2:32 <u shir.TEX_MAX do
						t0:32 = pv1:32
						t0:32 &= 1
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_VARIABLE
							a2:32 = 4
							invoke hdr
							a0 = ctx
							a1:32 = ID_PTR_UC_SIMG
							invoke write_word
							a0 = ctx
							a1:32 = pv2:32
							a1:32 += ID_V_TEX0
							invoke write_word
							a0 = ctx
							a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
							invoke write_word
						end
						pv1:32 >>= 1
						pv2:32 += 1
					end

					.gv_pc:
					t0:32 = mem32[ctx + SpvCtx.uses_unif]
					if t0:32 ~= 0 then
						pv1:32 = spv.SPV_SC_PUSH_CONSTANT
						t0:32 = mem32[ctx + SpvCtx.unif_ubo]
						if t0:32 ~= 0 then
							pv1:32 = spv.SPV_SC_UNIFORM
						end
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_PC_BLK
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_PC
						invoke write_word
						a0 = ctx
						a1:32 = pv1:32
						invoke write_word
					end

					pv0:32 = 0
					while pv0:32 <u num_bufs:32 do
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_UNI_BLK
						invoke write_word
						a0 = ctx
						a1:32 = pv0:32
						a1:32 += ID_V_BUF0
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_UNIFORM
						invoke write_word
						pv0:32 += 1
					end
				end
				ret
			end

		align 4
		// lower(arg0=ShaderIr*, arg1=u32* out_words, arg2=out_cap_words, arg3=ShaderArtifact* out_art) -> ret0=1 ok / 0 fail
		lower:
			do
				let prov_arg @ abi.arg4, ext_arg @ abi.arg5
				prov_arg = 0
				ext_arg = 0
				tail_invoke lower_ext
			end

		// lower_with_prov(arg0=ShaderIr*, arg1=u32* out_words, arg2=out_cap_words, arg3=ShaderArtifact* out_art, arg4=ShaderProvSink*_or_0) -> ret0=1/0
		lower_with_prov:
			do
				let ext_arg @ abi.arg5
				ext_arg = 0
				tail_invoke lower_ext
			end

		// lower_ext(arg0=ShaderIr*, arg1=u32* out_words, arg2=out_cap_words, arg3=ShaderArtifact* out_art, arg4=ShaderProvSink*_or_0, arg5=ext_flags) -> ret0=1/0
		lower_ext:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: SpvCtx, cfstk: SpvCfEntry[shir.SH_CF_MAX_DEPTH], ir_ptr: u64, art_ptr: u64, ops_cnt: u64, num_bufs: u32, src1: u32, imm: u32, t0: u32, t1: u32, t2: u32, t3: u32, t4: u32), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					let ctx @ abi.s0, ops @ abi.s1, op_idx @ abi.s2, dst @ abi.s3, src0 @ abi.s4

					if a0 == 0 then
						goto .fail
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 == 0 then
						goto .fail
					end
					if a2 <u 64 then
						goto .fail
					end
					if a5 >u 7 then
						goto .fail
					end
					t0:32 = a5:32
					t0:32 &= 3
					if t0:32 >u SPV_COMPUTE_DERIV_LINEAR then
						goto .fail
					end

					mem64[stack + frame.ir_ptr] = a0
					mem64[stack + frame.art_ptr] = a3
					addr_stack @ctx, frame.ctx
					mem64[ctx + SpvCtx.prov] = a4
					mem32[ctx + SpvCtx.compute_deriv_mode] = t0:32
					t0:32 = a5:32
					t0:32 &= OPT_PUSH_CONST_256
					mem32[ctx + SpvCtx.unif_opt_flags] = t0:32
					t0:32 = 0
					mem32[ctx + SpvCtx.has_compute_deriv] = t0:32
					mem32[ctx + SpvCtx.unif_ubo] = t0:32
					movi @t0:32, shir.SHPROV_NONE
					mem32[ctx + SpvCtx.cur_op] = t0:32
					t0:32 = shir.SHPROV_FLG_GENERATED
					mem32[ctx + SpvCtx.cur_flags] = t0:32

					// Validate ShaderIr stage, buffer count, and (for compute) workgroup local size
					ops = mem64[a0 + shir.ShaderIr.ops]
					t0 = mem64[a0 + shir.ShaderIr.count]
					if ops == 0 then
						goto .fail
					end
					if t0 == 0 then
						goto .fail
					end
					mem64[stack + frame.ops_cnt] = t0

					a5:32 = mem32[a0 + shir.ShaderIr.num_bufs]
					a4:32 = a5:32
					a4:32 >>= 8
					if a4:32 >=u shir.SH_STAGE_COUNT then
						goto .fail
					end
					mem32[ctx + SpvCtx.stage] = a4:32
					a5:32 &= 0xff
					if a5:32 >u shir.BUF_MAX then
						goto .fail
					end
					mem32[stack + frame.num_bufs] = a5:32

					if a4:32 == 0 then
						t0:32 = mem32[a0 + shir.ShaderIr.local_x]
						t1:32 = mem32[a0 + shir.ShaderIr.local_y]
						a4:32 = mem32[a0 + shir.ShaderIr.local_z]
						if t0:32 == 0 then
							goto .fail
						end
						if t1:32 == 0 then
							goto .fail
						end
						if a4:32 == 0 then
							goto .fail
						end
						if t0:32 >u 1024 then
							goto .fail
						end
						if t1:32 >u 1024 then
							goto .fail
						end
						if a4:32 >u 1024 then
							goto .fail
						end
						t0:32 *= t1:32
						t0:32 *= a4:32
						if t0:32 >u 1024 then
							goto .fail
						end
					end

					// Initialize SpvCtx
					mem64[ctx + SpvCtx.out_buf] = a1
					t0 = 0
					mem64[ctx + SpvCtx.out_words] = t0
					mem64[ctx + SpvCtx.out_cap] = a2
					mem64[ctx + SpvCtx.const_off] = t0
					mem32[ctx + SpvCtx.num_consts] = t0:32
					mem32[ctx + SpvCtx.max_vreg] = t0:32
					mem32[ctx + SpvCtx.uses_unif] = t0:32
					mem32[ctx + SpvCtx.cf_depth] = t0:32
					mem32[ctx + SpvCtx.max_cf] = t0:32
					mem32[ctx + SpvCtx.saw_end] = t0:32
					mem32[ctx + SpvCtx.err] = t0:32
					mem32[ctx + SpvCtx.shared_w] = t0:32
					addr_stack @t1, frame.cfstk
					mem64[ctx + SpvCtx.cf_stack] = t1
					mem32[ctx + SpvCtx.gfx_in] = t0:32
					mem32[ctx + SpvCtx.gfx_out] = t0:32
					mem32[ctx + SpvCtx.tex_mask] = t0:32
					mem32[ctx + SpvCtx.mrt_cfg] = t0:32
					mem32[ctx + SpvCtx.cas_tmp_id] = t0:32

					a0 = ctx
					a1 = mem64[stack + frame.ir_ptr]
					a2:32 = mem32[stack + frame.num_bufs]
					invoke pass0
					if res == 0 then
						goto .fail
					end

					t0:32 = mem32[ctx + SpvCtx.uses_unif]
					t1:32 = 0
					if t0:32 >u 32 then
						a0:32 = mem32[ctx + SpvCtx.unif_opt_flags]
						if a0:32 == 0 then
							t1:32 = 1
						end
					end
					mem32[ctx + SpvCtx.unif_ubo] = t1:32
					if t1:32 ~= 0 then
						// Pre-intern u32 constants 1..15 before main_id so UBO uvec4[16] (slot>>2, slot&3) indices exist
						op_idx:32 = 1
						while op_idx:32 <u 16 do
							a0 = ctx
							a1:32 = op_idx:32
							a2:32 = ID_T_U32
							invoke intern_const
							if res:32 == 0 then
								goto .fail
							end
							op_idx:32 += 1
						end
					end

					dst:32 = mem32[ctx + SpvCtx.max_vreg]
					t0:32 = mem32[ctx + SpvCtx.num_consts]
					t0:32 += ID_CONST_BASE
					mem32[ctx + SpvCtx.main_id] = t0:32
					t0:32 += 1
					mem32[ctx + SpvCtx.entry_lbl] = t0:32
					t0:32 += 1
					mem32[ctx + SpvCtx.vreg_base] = t0:32
					t0:32 += dst:32
					t0:32 += 1
					mem32[ctx + SpvCtx.next_id] = t0:32

					// Record 20-byte SPIR-V header (bytes 0..20) as GENERATED if prov sink active
					a0 = mem64[ctx + SpvCtx.prov]
					if a0 ~= 0 then
						a1 = mem64[a0 + shir.ShaderProvSink.recs]
						if a1 ~= 0 then
							a2 = mem64[a0 + shir.ShaderProvSink.rec_cnt]
							a3 = mem64[a0 + shir.ShaderProvSink.rec_cap]
							if a2 <u a3 then
								t0 = a2
								t0 <<= 4
								a1 += t0
								t1:32 = 0
								mem32[a1 + shir.ShaderProvRec.byte_off] = t1:32
								t1:32 = 20
								mem32[a1 + shir.ShaderProvRec.byte_len] = t1:32
								movi @t1:32, shir.SHPROV_NONE
								mem32[a1 + shir.ShaderProvRec.ir_op_idx] = t1:32
								t1:32 = shir.SHPROV_FLG_GENERATED
								mem32[a1 + shir.ShaderProvRec.flags] = t1:32
								a2 += 1
								mem64[a0 + shir.ShaderProvSink.rec_cnt] = a2
							end
						end
					end

					a0 = ctx
					a1 = mem64[stack + frame.ir_ptr]
					a2:32 = mem32[stack + frame.num_bufs]
					invoke emit_preamble

					// ---- 9. Entry Point Function + Function-Scope v0..v_max Variables ----
					a0 = ctx
					a1:32 = spv.OP_FUNCTION
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_VOID
					invoke write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.main_id]
					invoke write_word
					a0 = ctx
					a1:32 = spv.SPV_FC_NONE
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_FN
					invoke write_word

					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.entry_lbl]
					invoke write_word

					dst:32 = mem32[ctx + SpvCtx.max_vreg]
					src0:32 = mem32[ctx + SpvCtx.vreg_base]
					op_idx:32 = 0
					while op_idx:32 <=u dst:32 do
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_FN_U32
						invoke write_word
						a0 = ctx
						a1:32 = src0:32
						a1:32 += op_idx:32
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_FUNCTION
						invoke write_word
						op_idx:32 += 1
					end
					t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
					t0:32 &= 0x02000000
					if t0:32 ~= 0 then
						// Allocate 1 extra function-scope u32 variable for SH_OP_ATOMIC_ADD_F32 CAS loop
						a0 = ctx
						invoke new_id
						mem32[ctx + SpvCtx.cas_tmp_id] = res:32
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_FN_U32
						invoke write_word
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx.cas_tmp_id]
						invoke write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_FUNCTION
						invoke write_word
					end

					op_idx:32 = 0
					while op_idx:32 <=u dst:32 do
						a0 = ctx
						a1:32 = op_idx:32
						a2:32 = ID_C_0
						invoke store_vreg
						op_idx:32 += 1
					end

					// ---- 10. Lower ShaderIr Ops 0..69 ----
					op_idx = 0
					.op_lp:
					t0:32 = mem32[ctx + SpvCtx.err]
					if t0:32 ~= 0 then
						goto .fail
					end
					t0 = mem64[stack + frame.ops_cnt]
					if op_idx >=u t0 then
						goto .fail
					end
					t0 = op_idx
					t0 <<= 3
					t0 += ops
					a1:32 = mem8[t0 + shir.ShaderIrOp.op]
					dst:32 = mem8[t0 + shir.ShaderIrOp.dst]
					src0:32 = mem8[t0 + shir.ShaderIrOp.src0]
					a4:32 = mem8[t0 + shir.ShaderIrOp.src1]
					a5:32 = mem32[t0 + shir.ShaderIrOp.imm32]
					mem32[stack + frame.src1] = a4:32
					mem32[stack + frame.imm] = a5:32

					// Update provenance cursor
					mem32[ctx + SpvCtx.cur_op] = op_idx:32
					match a1
						when shir.SH_OP_IF, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_COND, shir.SH_OP_WHILE_END then
							t1:32 = shir.SHPROV_FLG_CONTROL_FLOW
						when shir.SH_OP_BARRIER then
							t1:32 = shir.SHPROV_FLG_HAZARD_SYNC
						else
							t1:32 = 0
					end
					mem32[ctx + SpvCtx.cur_flags] = t1:32

					match a1
						when 0 goto .op_end
						when shir.SH_OP_IF goto .op_if
						when shir.SH_OP_ELSE goto .op_else
						when shir.SH_OP_ENDIF goto .op_endif
						when shir.SH_OP_WHILE_BEGIN goto .op_wbegin
						when shir.SH_OP_WHILE_COND goto .op_wcond
						when shir.SH_OP_WHILE_END goto .op_wend
						when shir.SH_OP_LOAD_SHARED_U32 goto .op_ld_sh
						when shir.SH_OP_STORE_SHARED_U32 goto .op_st_sh
						when shir.SH_OP_BARRIER goto .op_bar
						when shir.SH_OP_ATOMIC_ADD_U32 goto .op_atom
						when shir.SH_OP_SHARED_BYTES, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID goto .op_nx
						when shir.SH_OP_BARY_F goto .op_bary
						when shir.SH_OP_SAMPLE_TEX2D goto .op_tex2d
						when shir.SH_OP_FSIN goto .op_fsin
						when shir.SH_OP_FCOS goto .op_fcos
						when shir.SH_OP_FEXP2 goto .op_fexp2
						when shir.SH_OP_FLOG2 goto .op_flog2
						when shir.SH_OP_FFRACT goto .op_ffract
						when shir.SH_OP_SELECT goto .op_select
						when shir.SH_OP_F16_LO_TO_F32 goto .op_f16_lo
						when shir.SH_OP_F16_HI_TO_F32 goto .op_f16_hi
						when shir.SH_OP_PACK_F16 goto .op_pack_f16
						when shir.SH_OP_DDX goto .op_ddx
						when shir.SH_OP_DDY goto .op_ddy
						when shir.SH_OP_CMP goto .op_cmp
						when shir.SH_OP_FADD_IMM goto .op_fadd_imm
						when shir.SH_OP_FSUB_IMM goto .op_fsub_imm
						when shir.SH_OP_FMUL_IMM goto .op_fmul_imm
						when shir.SH_OP_FMIN_IMM goto .op_fmin_imm
						when shir.SH_OP_FMAX_IMM goto .op_fmax_imm
						when shir.SH_OP_FRSUB_IMM goto .op_frsub_imm
						when shir.SH_OP_FMAMK goto .op_fmamk
						when shir.SH_OP_FMAAK goto .op_fmaak
						when shir.SH_OP_FNMA goto .op_fnma
						when shir.SH_OP_FSIN_TURN goto .op_fsin_turn
						when shir.SH_OP_FCOS_TURN goto .op_fcos_turn
						when shir.SH_OP_ATOMIC_ADD_F32 goto .op_atom_f32
						when shir.SH_OP_ATOMIC_CAS_U32 goto .op_atom_cas
						when shir.SH_OP_MOV_IMM goto .op_mov_imm
						when shir.SH_OP_MOV_UNIFORM goto .op_mov_unif
						when shir.SH_OP_MOV_SYS goto .op_mov_sys
						when shir.SH_OP_ADD_U32 goto .op_add
						when shir.SH_OP_SUB_U32 goto .op_sub
						when shir.SH_OP_MUL_U32 goto .op_mul
						when shir.SH_OP_AND_U32 goto .op_and
						when shir.SH_OP_OR_U32 goto .op_or
						when shir.SH_OP_XOR_U32 goto .op_xor
						when shir.SH_OP_SHL_U32_IMM goto .op_shl_imm
						when shir.SH_OP_SHR_U32_IMM goto .op_shr_imm
						when shir.SH_OP_ADD_U32_IMM goto .op_add_imm
						when shir.SH_OP_AND_U32_IMM goto .op_and_imm
						when shir.SH_OP_OR_U32_IMM goto .op_or_imm
						when shir.SH_OP_STORE_U32 goto .op_store
						when shir.SH_OP_LOAD_U32 goto .op_load
						when shir.SH_OP_MOV_REG goto .op_mov_reg
						when shir.SH_OP_FADD goto .op_fadd
						when shir.SH_OP_FSUB goto .op_fsub
						when shir.SH_OP_FMUL goto .op_fmul
						when shir.SH_OP_FMIN goto .op_fmin
						when shir.SH_OP_FMAX goto .op_fmax
						when shir.SH_OP_FMA goto .op_fma
						when shir.SH_OP_FNEG goto .op_fneg
						when shir.SH_OP_FABS goto .op_fabs
						when shir.SH_OP_FRCP goto .op_frcp
						when shir.SH_OP_FRSQ goto .op_frsq
						when shir.SH_OP_FSQRT goto .op_fsqrt
						when shir.SH_OP_FFLOOR goto .op_ffloor
						when shir.SH_OP_U32_TO_F32 goto .op_u2f
						when shir.SH_OP_F32_TO_U32 goto .op_f2u
						when shir.SH_OP_S32_TO_F32 goto .op_s2f
						when shir.SH_OP_F32_TO_S32 goto .op_f2s
						when shir.SH_OP_BFE_U32 goto .op_bfe_u32
						when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .op_unpack_u4x8
						when shir.SH_OP_PACK_UNORM4X8_F32 goto .op_pack_u4x8
						when shir.SH_OP_FSAT goto .op_fsat
						when shir.SH_OP_SHR_S32_IMM goto .op_shr_s32_imm
						when shir.SH_OP_MIN_U32 goto .op_min_u32
						when shir.SH_OP_MAX_U32 goto .op_max_u32
						when shir.SH_OP_MIN_S32 goto .op_min_s32
						when shir.SH_OP_MAX_S32 goto .op_max_s32
						else
							goto .fail
					end

					.op_mov_imm:
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a2:32 = ID_T_U32
					invoke intern_const
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_mov_reg:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_mov_unif:
					t0:32 = mem32[ctx + SpvCtx.unif_ubo]
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = src0:32
						a1:32 >>= 2
						a2:32 = ID_T_U32
						invoke intern_const
						mem32[stack + frame.t0] = res:32        // vec4 index const ID (0..15)
						a0 = ctx
						a1:32 = src0:32
						a1:32 &= 3
						a2:32 = ID_T_U32
						invoke intern_const
						mem32[stack + frame.t2] = res:32        // lane index const ID (0..3)
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t1] = res:32        // ptr_id
						a0 = ctx
						a1:32 = spv.OP_ACCESS_CHAIN
						a2:32 = 7
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_PC_U32
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t1]
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_PC
						invoke write_word
						a0 = ctx
						a1:32 = ID_C_0
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t0]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t2]
						invoke write_word
					else
						a0 = ctx
						a1:32 = src0:32
						a2:32 = ID_T_U32
						invoke intern_const
						mem32[stack + frame.t0] = res:32        // slot const ID
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t1] = res:32        // ptr_id
						a0 = ctx
						a1:32 = spv.OP_ACCESS_CHAIN
						a2:32 = 6
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_PC_U32
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t1]
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_PC
						invoke write_word
						a0 = ctx
						a1:32 = ID_C_0
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t0]
						invoke write_word
					end
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t0] = res:32        // val_id
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t0]
					invoke store_vreg
					goto .op_nx

					.op_mov_sys:
					if src0:32 == shir.SH_SYS_PRIM_ID then
						t0:32 = ID_V_PRIM_ID
						goto .sys_load_u32
					end
					if src0:32 == shir.SH_SYS_INSTANCE_ID then
						t0:32 = ID_V_INSTANCE_ID
						.sys_load_u32:
						mem32[stack + frame.t1] = t0:32
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t0] = res:32
						a0 = ctx
						a1:32 = spv.OP_LOAD
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_U32
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t0]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t1]
						invoke write_word
						a0 = ctx
						a1:32 = dst:32
						a2:32 = mem32[stack + frame.t0]
						invoke store_vreg
						goto .op_nx
					end
					if src0:32 >=u shir.SH_SYS_IN_POS_X then
						t0:32 = src0:32
						t0:32 -= shir.SH_SYS_IN_POS_X
						t1:32 = t0:32
						t1:32 &= 3
						mem32[stack + frame.t0] = t1:32     // comp
						t0:32 >>= 2
						t0:32 += ID_V_IN_POS
						mem32[stack + frame.t1] = t0:32     // var_id
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t2] = res:32    // vec_id
						a0 = ctx
						a1:32 = spv.OP_LOAD
						a2:32 = 4
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_FVEC4
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t2]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t1]
						invoke write_word
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t3] = res:32    // f32_id
						a0 = ctx
						a1:32 = spv.OP_COMPOSITE_EXTRACT
						a2:32 = 5
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_F32
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t3]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t2]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t0]
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32
						a2:32 = mem32[stack + frame.t3]
						invoke bitcast
						a2:32 = res:32
						a0 = ctx
						a1:32 = dst:32
						invoke store_vreg
						goto .op_nx
					end
					t0:32 = ID_V_LOCAL_ID
					t1:32 = src0:32
					if src0:32 >=u 3 then
						t0:32 = ID_V_WG_ID
						t1:32 = src0:32
						t1:32 -= 3
						if src0:32 >=u 6 then
							t0:32 = ID_V_GLOBAL_ID
							t1:32 = src0:32
							t1:32 -= 6
						end
					end
					mem32[stack + frame.t0] = t0:32         // var_id
					mem32[stack + frame.t1] = t1:32         // lane
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // vec_id
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_UVEC3
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // lane_id
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_EXTRACT
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t3]
					invoke store_vreg
					goto .op_nx

					.op_add:
					t0:32 = OP_IADD
					goto .do_u32_bin
					.op_sub:
					t0:32 = OP_ISUB
					goto .do_u32_bin
					.op_mul:
					t0:32 = OP_IMUL
					goto .do_u32_bin
					.op_and:
					t0:32 = OP_BITWISE_AND
					goto .do_u32_bin
					.op_or:
					t0:32 = OP_BITWISE_OR
					goto .do_u32_bin
					.op_xor:
					t0:32 = OP_BITWISE_XOR
					.do_u32_bin:
					mem32[stack + frame.t0] = t0:32         // opcode
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t1] = res:32        // a
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a4:32 = res:32                          // b
					a3:32 = mem32[stack + frame.t1]         // a
					a1:32 = mem32[stack + frame.t0]         // opcode
					a0 = ctx
					a2:32 = ID_T_U32
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_shl_imm:
					t1:32 = mem32[stack + frame.imm]
					t1:32 &= 31
					mem32[stack + frame.imm] = t1:32
					t0:32 = OP_SHIFT_LEFT_LOGICAL
					goto .do_u32_imm
					.op_shr_imm:
					t1:32 = mem32[stack + frame.imm]
					t1:32 &= 31
					mem32[stack + frame.imm] = t1:32
					t0:32 = OP_SHIFT_RIGHT_LOGICAL
					goto .do_u32_imm
					.op_add_imm:
					t0:32 = OP_IADD
					goto .do_u32_imm
					.op_and_imm:
					t0:32 = OP_BITWISE_AND
					goto .do_u32_imm
					.op_or_imm:
					t0:32 = OP_BITWISE_OR
					.do_u32_imm:
					mem32[stack + frame.t0] = t0:32         // opcode
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t1] = res:32        // a
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a2:32 = ID_T_U32
					invoke intern_const
					a4:32 = res:32                          // imm const id
					a3:32 = mem32[stack + frame.t1]         // a
					a1:32 = mem32[stack + frame.t0]         // opcode
					a0 = ctx
					a2:32 = ID_T_U32
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_store:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a3:32 = res:32
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_LOGICAL
					a2:32 = ID_T_U32
					a4:32 = ID_C_2
					invoke emit_binop
					mem32[stack + frame.t0] = res:32        // word_idx
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					mem32[stack + frame.t1] = res:32        // val_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // ptr_id
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a1:32 += ID_V_BUF0
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_STORE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					goto .op_nx

					.op_load:
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a3:32 = res:32
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_LOGICAL
					a2:32 = ID_T_U32
					a4:32 = ID_C_2
					invoke emit_binop
					mem32[stack + frame.t0] = res:32        // word_idx
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32        // ptr_id
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = src0:32
					a1:32 += ID_V_BUF0
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // val_id
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t2]
					invoke store_vreg
					goto .op_nx

					.op_fadd:
					t0:32 = spv.OP_FADD
					goto .do_f32_bin
					.op_fsub:
					t0:32 = spv.OP_FSUB
					goto .do_f32_bin
					.op_fmul:
					t0:32 = spv.OP_FMUL
					.do_f32_bin:
					mem32[stack + frame.t0] = t0:32
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					a4:32 = res:32
					a3:32 = mem32[stack + frame.t1]
					a1:32 = mem32[stack + frame.t0]
					a0 = ctx
					a2:32 = ID_T_F32
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fmin:
					t0:32 = GLSL_FMIN
					goto .do_f32_g2
					.op_fmax:
					t0:32 = spv.GLSL_FMAX
					.do_f32_g2:
					mem32[stack + frame.t0] = t0:32
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					a3:32 = res:32
					a2:32 = mem32[stack + frame.t1]
					a1:32 = mem32[stack + frame.t0]
					a0 = ctx
					invoke emit_glsl2
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fma:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // a_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32        // b_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t2] = res:32        // c_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // res_f32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 8
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = GLSL_FMA
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t3]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fneg:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = OP_FNEGATE
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t1]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_frcp:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					a4:32 = res:32
					a0 = ctx
					a1:32 = OP_FDIV
					a2:32 = ID_T_F32
					a3:32 = ID_C_F1
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fabs:
					t0:32 = GLSL_FABS
					goto .do_f32_g1
					.op_frsq:
					t0:32 = GLSL_INV_SQRT
					goto .do_f32_g1
					.op_fsqrt:
					t0:32 = GLSL_SQRT
					goto .do_f32_g1
					.op_ffloor:
					t0:32 = GLSL_FLOOR
					.do_f32_g1:
					mem32[stack + frame.t0] = t0:32
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke emit_glsl1
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_u2f:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = OP_CONVERT_U_TO_F
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t1]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_s2f:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_S32
					invoke bitcast
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = OP_CONVERT_S_TO_F
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t1]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_f2u:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = OP_CONVERT_F_TO_U
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t1]
					invoke store_vreg
					goto .op_nx

					.op_f2s:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = OP_CONVERT_F_TO_S
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_S32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t1]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_bary:
					// dst = bary.f(vpc_slot=src0) -> Input Location (slot>>2), comp (slot&3)
					t0:32 = src0:32
					t0:32 &= 3
					mem32[stack + frame.t0] = t0:32         // comp
					t1:32 = src0:32
					t1:32 >>= 2
					t1:32 += ID_V_VAR0
					mem32[stack + frame.t1] = t1:32         // var_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // vec_id
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // f32_id
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_EXTRACT
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t3]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_tex2d:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // u_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32        // v_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // uv_id
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_CONSTRUCT
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_FVEC2
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // img_id
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_SAMPIMG
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 += ID_V_TEX0
					invoke write_word

					t0:32 = mem32[ctx + SpvCtx.stage]
					if t0:32 ~= shir.SH_STAGE_FRAGMENT then
						a0 = ctx
						a1:32 = 0
						a2:32 = ID_T_F32
						invoke intern_const
						mem32[stack + frame.t1] = res:32    // lod_f0_id
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t0] = res:32    // rgba_vec4_id
						a0 = ctx
						a1:32 = OP_IMAGE_SAMPLE_EXPL_LOD
						a2:32 = 7
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_FVEC4
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t0]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t3]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t2]
						invoke write_word
						a0 = ctx
						a1:32 = 2
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t1]
						invoke write_word
					else
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t0] = res:32    // rgba_vec4_id
						a0 = ctx
						a1:32 = OP_IMAGE_SAMPLE_IMPL_LOD
						a2:32 = 5
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_FVEC4
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t0]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t3]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t2]
						invoke write_word
					end

					src0:32 = 0                             // lane = 0..3
					while src0:32 <u 4 do
						a0 = ctx
						invoke new_id
						mem32[stack + frame.t4] = res:32
						a0 = ctx
						a1:32 = spv.OP_COMPOSITE_EXTRACT
						a2:32 = 5
						invoke hdr
						a0 = ctx
						a1:32 = ID_T_F32
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t4]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t0]
						invoke write_word
						a0 = ctx
						a1:32 = src0:32
						invoke write_word
						a0 = ctx
						a1:32 = ID_T_U32
						a2:32 = mem32[stack + frame.t4]
						invoke bitcast
						a2:32 = res:32
						a0 = ctx
						a1:32 = dst:32
						a1:32 += src0:32
						invoke store_vreg
						src0:32 += 1
					end
					goto .op_nx

					.op_fsin:
					t0:32 = GLSL_SIN
					mem32[stack + frame.imm] = t0:32
					goto .ext_f32_g1
					.op_fcos:
					t0:32 = GLSL_COS
					mem32[stack + frame.imm] = t0:32
					goto .ext_f32_g1
					.op_fexp2:
					t0:32 = GLSL_EXP2
					mem32[stack + frame.imm] = t0:32
					goto .ext_f32_g1
					.op_flog2:
					t0:32 = GLSL_LOG2
					mem32[stack + frame.imm] = t0:32
					goto .ext_f32_g1
					.op_ffract:
					t0:32 = GLSL_FRACT
					mem32[stack + frame.imm] = t0:32
					.ext_f32_g1:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke emit_glsl1
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fsin_turn:
					t0:32 = GLSL_SIN
					mem32[stack + frame.imm] = t0:32
					goto .do_trig_turn
					.op_fcos_turn:
					t0:32 = GLSL_COS
					mem32[stack + frame.imm] = t0:32
					.do_trig_turn:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					movi @a1:32, 0x40c90fdb
					a2:32 = ID_T_F32
					invoke intern_const
					a4:32 = res:32
					a0 = ctx
					a1:32 = spv.OP_FMUL
					a2:32 = ID_T_F32
					a3:32 = mem32[stack + frame.t0]
					invoke emit_binop
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t1]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fnma:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t4] = res:32        // a_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t0] = res:32        // neg_a_f32
					a0 = ctx
					a1:32 = OP_FNEGATE
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32        // b_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t2] = res:32        // c_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // res_f32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 8
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = GLSL_FMA
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t3]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_select:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t0] = res:32        // c_id
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					mem32[stack + frame.t1] = res:32        // t_id
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke load_vreg
					mem32[stack + frame.t2] = res:32        // f_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // b_id
					a0 = ctx
					a1:32 = OP_INOT_EQUAL
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_BOOL
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t4] = res:32        // res_id
					a0 = ctx
					a1:32 = OP_SELECT
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t4]
					invoke store_vreg
					goto .op_nx

					.op_f16_lo:
					t0:32 = 0
					mem32[stack + frame.imm] = t0:32
					goto .do_unpack_f16
					.op_f16_hi:
					t0:32 = 1
					mem32[stack + frame.imm] = t0:32
					.do_unpack_f16:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t0] = res:32        // src_u32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32        // v2_id
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_FVEC2
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = GLSL_UNPACK_HALF2X16
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // f_id
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_EXTRACT
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t2]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_pack_f16:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // lo_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32        // hi_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // v2_id
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_CONSTRUCT
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_FVEC2
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // u_id
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = GLSL_PACK_HALF2X16
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t3]
					invoke store_vreg
					goto .op_nx

					.op_bfe_u32:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t0] = res:32        // base_u32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 &= 31
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t1] = res:32        // off_id
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 >>= 8
					a1:32 &= 31
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t2] = res:32        // width_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // res_id
					a0 = ctx
					a1:32 = OP_BITFIELD_UEXTRACT
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t3]
					invoke store_vreg
					goto .op_nx

					.op_unpack_u4x8:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t0] = res:32        // base_u32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 &= 3
					a1:32 <<= 3
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t1] = res:32        // off_id
					a0 = ctx
					a1:32 = 8
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t2] = res:32        // count=8 id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // byte_u32
					a0 = ctx
					a1:32 = OP_BITFIELD_UEXTRACT
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					// OpConvertUToF %f32 %flt %byte_u32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t0] = res:32        // flt_id
					a0 = ctx
					a1:32 = OP_CONVERT_U_TO_F
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					// OpFMul %f32 %scaled %flt (1.0/255.0)
					a0 = ctx
					movi @a1:32, 0x3b808081
					a2:32 = ID_T_F32
					invoke intern_const
					a4:32 = res:32
					a3:32 = mem32[stack + frame.t0]
					a0 = ctx
					a1:32 = spv.OP_FMUL
					a2:32 = ID_T_F32
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_pack_u4x8:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // r_f32
					a0 = ctx
					a1:32 = src0:32
					a1:32 += 1
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32        // g_f32
					a0 = ctx
					a1:32 = src0:32
					a1:32 += 2
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t2] = res:32        // b_f32
					a0 = ctx
					a1:32 = src0:32
					a1:32 += 3
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.imm] = res:32       // a_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // v4_id
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_CONSTRUCT
					a2:32 = 7
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t0] = res:32        // u_id
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = GLSL_PACK_UNORM4X8
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t0]
					invoke store_vreg
					goto .op_nx

					.op_fsat:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // x_f32
					a0 = ctx
					a1:32 = 0
					a2:32 = ID_T_F32
					invoke intern_const
					mem32[stack + frame.t1] = res:32        // 0.0f
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // res_f32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 8
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = GLSL_FCLAMP
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_F1
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t2]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_shr_s32_imm:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_S32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // s0_s32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 &= 31
					a2:32 = ID_T_U32
					invoke intern_const
					a4:32 = res:32
					a3:32 = mem32[stack + frame.t0]
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_ARITHMETIC
					a2:32 = ID_T_S32
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_min_u32:
					t0:32 = GLSL_UMIN
					goto .do_u32_minmax
					.op_max_u32:
					t0:32 = GLSL_UMAX
					.do_u32_minmax:
					mem32[stack + frame.imm] = t0:32
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 7
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t2]
					invoke store_vreg
					goto .op_nx

					.op_min_s32:
					t0:32 = GLSL_SMIN
					goto .do_s32_minmax
					.op_max_s32:
					t0:32 = GLSL_SMAX
					.do_s32_minmax:
					mem32[stack + frame.imm] = t0:32
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_S32
					invoke bitcast
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_S32
					invoke bitcast
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 7
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_S32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t2]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_ddx:
					t0:32 = OP_DPDX
					mem32[stack + frame.imm] = t0:32
					goto .do_ddxy_spv
					.op_ddy:
					t0:32 = OP_DPDY
					mem32[stack + frame.imm] = t0:32
					.do_ddxy_spv:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // src_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32        // res_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t1]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_cmp:
					a0 = ctx
					a1:32 = src0:32
					a2:32 = mem32[stack + frame.src1]
					a3:32 = mem32[stack + frame.imm]
					invoke emit_cmp
					if res:32 == 0 then
						goto .fail
					end
					mem32[stack + frame.t0] = res:32        // bool_id
					a0 = ctx
					a1:32 = 1
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t1] = res:32        // id_1
					a0 = ctx
					a1:32 = 0
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t2] = res:32        // id_0
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // res_id
					a0 = ctx
					a1:32 = OP_SELECT
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t3]
					invoke store_vreg
					goto .op_nx

					.op_fadd_imm:
					t0:32 = spv.OP_FADD
					mem32[stack + frame.src1] = t0:32
					goto .do_fimm_bin
					.op_fsub_imm:
					t0:32 = spv.OP_FSUB
					mem32[stack + frame.src1] = t0:32
					goto .do_fimm_bin
					.op_fmul_imm:
					t0:32 = spv.OP_FMUL
					mem32[stack + frame.src1] = t0:32
					.do_fimm_bin:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // a_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a2:32 = ID_T_F32
					invoke intern_const
					a4:32 = res:32                          // b_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					a2:32 = ID_T_F32
					a3:32 = mem32[stack + frame.t0]
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fmin_imm:
					t0:32 = GLSL_FMIN
					mem32[stack + frame.src1] = t0:32
					goto .do_fimm_g2
					.op_fmax_imm:
					t0:32 = spv.GLSL_FMAX
					mem32[stack + frame.src1] = t0:32
					.do_fimm_g2:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a2:32 = ID_T_F32
					invoke intern_const
					a3:32 = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					a2:32 = mem32[stack + frame.t0]
					invoke emit_glsl2
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_frsub_imm:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // vA_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a2:32 = ID_T_F32
					invoke intern_const
					a3:32 = res:32                          // imm_f32 (lhs)
					a0 = ctx
					a1:32 = spv.OP_FSUB
					a2:32 = ID_T_F32
					a4:32 = mem32[stack + frame.t0]         // vA_f32 (rhs)
					invoke emit_binop
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					.op_fmamk:
					t0:32 = 0
					mem32[stack + frame.t4] = t0:32         // 0 = vA*K + vC
					goto .do_spv_fmak
					.op_fmaak:
					t0:32 = 1
					mem32[stack + frame.t4] = t0:32         // 1 = vA*vB + K
					.do_spv_fmak:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t0] = res:32        // a_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32        // s1_f32
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a2:32 = ID_T_F32
					invoke intern_const
					mem32[stack + frame.t2] = res:32        // k_f32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // res_f32
					a0 = ctx
					a1:32 = spv.OP_EXT_INST
					a2:32 = 8
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = ID_EXT_GLSL
					invoke write_word
					a0 = ctx
					a1:32 = GLSL_FMA
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					t0:32 = mem32[stack + frame.t4]
					if t0:32 == 0 then
						a0 = ctx
						a1:32 = mem32[stack + frame.t2]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t1]
						invoke write_word
					else
						a0 = ctx
						a1:32 = mem32[stack + frame.t1]
						invoke write_word
						a0 = ctx
						a1:32 = mem32[stack + frame.t2]
						invoke write_word
					end
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t3]
					invoke bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke store_vreg
					goto .op_nx

					// ---- Structured Control Flow ----
					.op_if:
					t0:32 = mem32[ctx + SpvCtx.cf_depth]
					if t0:32 >=u shir.SH_CF_MAX_DEPTH then
						goto .fail
					end
					a0 = ctx
					a1:32 = src0:32
					a2:32 = mem32[stack + frame.src1]
					a3:32 = mem32[stack + frame.imm]
					invoke emit_cmp
					if res:32 == 0 then
						goto .fail
					end
					mem32[stack + frame.t0] = res:32        // cond_bool_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32        // L_then
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // L_merge
					a0 = ctx
					a1:32 = OP_SELECTION_MERGE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word
					a0 = ctx
					a1:32 = OP_BRANCH_CONDITIONAL
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					// Default false-target to L_merge (patched to L_else by .op_else if present)
					t1 = mem64[ctx + SpvCtx.out_words]
					mem32[stack + frame.t2] = t1:32
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a1:32 = mem32[ctx + SpvCtx.cf_depth]
					a2 = mem64[ctx + SpvCtx.cf_stack]
					a3 = a1
					a3 <<= 5
					a2 += a3
					t0:32 = 0
					mem32[a2 + SpvCfEntry.kind] = t0:32
					mem32[a2 + SpvCfEntry.has_else] = t0:32
					mem32[a2 + SpvCfEntry.l_b] = t0:32
					t0:32 = mem32[stack + frame.t1]
					mem32[a2 + SpvCfEntry.l_a] = t0:32
					t0:32 = mem32[stack + frame.t3]
					mem32[a2 + SpvCfEntry.l_c] = t0:32
					t0:32 = mem32[stack + frame.t2]
					mem32[a2 + SpvCfEntry.l_d] = t0:32
					a1:32 += 1
					mem32[ctx + SpvCtx.cf_depth] = a1:32
					t0:32 = mem32[ctx + SpvCtx.max_cf]
					if a1:32 >u t0:32 then
						mem32[ctx + SpvCtx.max_cf] = a1:32
					end
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					goto .op_nx

					.op_else:
					a1:32 = mem32[ctx + SpvCtx.cf_depth]
					if a1:32 == 0 then
						goto .fail
					end
					a1:32 -= 1
					a2 = mem64[ctx + SpvCtx.cf_stack]
					a3 = a1
					a3 <<= 5
					a2 += a3
					t0:32 = mem32[a2 + SpvCfEntry.kind]
					if t0:32 ~= 0 then
						goto .fail
					end
					t0:32 = mem32[a2 + SpvCfEntry.has_else]
					if t0:32 ~= 0 then
						goto .fail
					end
					t0:32 = 1
					mem32[a2 + SpvCfEntry.has_else] = t0:32
					t0:32 = mem32[a2 + SpvCfEntry.l_c]
					mem32[stack + frame.t1] = t0:32         // L_merge
					t0:32 = mem32[a2 + SpvCfEntry.l_d]
					mem32[stack + frame.t2] = t0:32         // false-target word index
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t0] = res:32        // L_else
					t0:32 = mem32[ctx + SpvCtx.err]
					if t0:32 == 0 then
						a0 = mem64[ctx + SpvCtx.out_buf]
						a1:32 = mem32[stack + frame.t2]
						t0:32 = mem32[stack + frame.t0]
						mem32[a0 + a1 * 4] = t0:32
					end
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					goto .op_nx

					.op_endif:
					a1:32 = mem32[ctx + SpvCtx.cf_depth]
					if a1:32 == 0 then
						goto .fail
					end
					a1:32 -= 1
					mem32[ctx + SpvCtx.cf_depth] = a1:32
					a2 = mem64[ctx + SpvCtx.cf_stack]
					a3 = a1
					a3 <<= 5
					a2 += a3
					t0:32 = mem32[a2 + SpvCfEntry.kind]
					if t0:32 ~= 0 then
						goto .fail
					end
					t0:32 = mem32[a2 + SpvCfEntry.l_c]
					mem32[stack + frame.t2] = t0:32         // L_merge
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					goto .op_nx

					.op_wbegin:
					t0:32 = mem32[ctx + SpvCtx.cf_depth]
					if t0:32 >=u shir.SH_CF_MAX_DEPTH then
						goto .fail
					end
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t0] = res:32        // L_hdr
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32        // L_cond
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // L_body
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // L_cont
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t4] = res:32        // L_exit
					a1:32 = mem32[ctx + SpvCtx.cf_depth]
					a2 = mem64[ctx + SpvCtx.cf_stack]
					a3 = a1
					a3 <<= 5
					a2 += a3
					t0:32 = 1
					mem32[a2 + SpvCfEntry.kind] = t0:32
					t0:32 = 0
					mem32[a2 + SpvCfEntry.has_else] = t0:32
					t0:32 = mem32[stack + frame.t0]
					mem32[a2 + SpvCfEntry.l_a] = t0:32
					t0:32 = mem32[stack + frame.t1]
					mem32[a2 + SpvCfEntry.l_b] = t0:32
					t0:32 = mem32[stack + frame.t2]
					mem32[a2 + SpvCfEntry.l_c] = t0:32
					t0:32 = mem32[stack + frame.t3]
					mem32[a2 + SpvCfEntry.l_d] = t0:32
					t0:32 = mem32[stack + frame.t4]
					mem32[a2 + SpvCfEntry.l_e] = t0:32
					a1:32 += 1
					mem32[ctx + SpvCtx.cf_depth] = a1:32
					t0:32 = mem32[ctx + SpvCtx.max_cf]
					if a1:32 >u t0:32 then
						mem32[ctx + SpvCtx.max_cf] = a1:32
					end
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = OP_LOOP_MERGE
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					goto .op_nx

					.op_wcond:
					a1:32 = mem32[ctx + SpvCtx.cf_depth]
					if a1:32 == 0 then
						goto .fail
					end
					a1:32 -= 1
					a2 = mem64[ctx + SpvCtx.cf_stack]
					a3 = a1
					a3 <<= 5
					a2 += a3
					t0:32 = mem32[a2 + SpvCfEntry.kind]
					if t0:32 ~= 1 then
						goto .fail
					end
					t0:32 = mem32[a2 + SpvCfEntry.has_else]
					if t0:32 ~= 0 then
						goto .fail
					end
					t0:32 = 1
					mem32[a2 + SpvCfEntry.has_else] = t0:32
					t0:32 = mem32[a2 + SpvCfEntry.l_c]
					mem32[stack + frame.t0] = t0:32         // L_body
					t0:32 = mem32[a2 + SpvCfEntry.l_e]
					mem32[stack + frame.t1] = t0:32         // L_exit
					a0 = ctx
					a1:32 = src0:32
					a2:32 = mem32[stack + frame.src1]
					a3:32 = mem32[stack + frame.imm]
					invoke emit_cmp
					if res:32 == 0 then
						goto .fail
					end
					mem32[stack + frame.t2] = res:32        // cond_id
					a0 = ctx
					a1:32 = OP_BRANCH_CONDITIONAL
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					goto .op_nx

					.op_wend:
					a1:32 = mem32[ctx + SpvCtx.cf_depth]
					if a1:32 == 0 then
						goto .fail
					end
					a1:32 -= 1
					mem32[ctx + SpvCtx.cf_depth] = a1:32
					a2 = mem64[ctx + SpvCtx.cf_stack]
					a3 = a1
					a3 <<= 5
					a2 += a3
					t0:32 = mem32[a2 + SpvCfEntry.kind]
					if t0:32 ~= 1 then
						goto .fail
					end
					t0:32 = mem32[a2 + SpvCfEntry.has_else]
					if t0:32 == 0 then
						goto .fail
					end
					t0:32 = mem32[a2 + SpvCfEntry.l_a]
					mem32[stack + frame.t0] = t0:32         // L_hdr
					t0:32 = mem32[a2 + SpvCfEntry.l_d]
					mem32[stack + frame.t1] = t0:32         // L_cont
					t0:32 = mem32[a2 + SpvCfEntry.l_e]
					mem32[stack + frame.t2] = t0:32         // L_exit
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					goto .op_nx

					.op_ld_sh:
					t0:32 = mem32[ctx + SpvCtx.shared_w]
					if t0:32 == 0 then
						goto .fail
					end
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a3:32 = res:32
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_LOGICAL
					a2:32 = ID_T_U32
					a4:32 = ID_C_2
					invoke emit_binop
					mem32[stack + frame.t0] = res:32        // word_idx
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32        // ptr_id
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_WG_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = ID_V_SHARED
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // val_id
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t2]
					invoke store_vreg
					goto .op_nx

					.op_st_sh:
					t0:32 = mem32[ctx + SpvCtx.shared_w]
					if t0:32 == 0 then
						goto .fail
					end
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a3:32 = res:32
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_LOGICAL
					a2:32 = ID_T_U32
					a4:32 = ID_C_2
					invoke emit_binop
					mem32[stack + frame.t0] = res:32        // word_idx
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					mem32[stack + frame.t1] = res:32        // val_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t2] = res:32        // ptr_id
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 5
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_WG_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_V_SHARED
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_STORE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					goto .op_nx

					.op_bar:
					a0 = ctx
					a1:32 = SPV_SEM_ACQREL_WG
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					a1:32 = OP_CONTROL_BARRIER
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_C_2
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_2
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					goto .op_nx

					.op_atom:
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a3:32 = res:32
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_LOGICAL
					a2:32 = ID_T_U32
					a4:32 = ID_C_2
					invoke emit_binop
					mem32[stack + frame.t0] = res:32        // word_idx
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					mem32[stack + frame.t1] = res:32        // val_id
					a0 = ctx
					a1:32 = 1
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t2] = res:32        // scope_dev_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // ptr_id
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 += ID_V_BUF0
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t4] = res:32        // old_val_id
					a0 = ctx
					a1:32 = OP_ATOMIC_IADD
					a2:32 = 7
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t4]
					invoke store_vreg
					goto .op_nx

					.op_atom_cas:
					// SH_OP_ATOMIC_CAS_U32: dst = OpAtomicCompareExchange(buf[(imm>>8)&0xff][src0>>2], dev, 0, 0, desired=imm&0xff, expected=src1)
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a3:32 = res:32
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_LOGICAL
					a2:32 = ID_T_U32
					a4:32 = ID_C_2
					invoke emit_binop
					mem32[stack + frame.t0] = res:32        // word_idx
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					mem32[stack + frame.t1] = res:32        // expected_id
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 &= 0xff
					invoke load_vreg
					mem32[stack + frame.t4] = res:32        // desired_id
					a0 = ctx
					a1:32 = 1
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t2] = res:32        // scope_dev_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32        // ptr_id
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 >>= 8
					a1:32 &= 0xff
					a1:32 += ID_V_BUF0
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					invoke new_id
					src0:32 = res:32                        // old_val_id
					a0 = ctx
					a1:32 = OP_ATOMIC_CMP_XCHG
					a2:32 = 9
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = src0:32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]         // Value (desired) FIRST!
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]         // Comparator (expected) SECOND!
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = src0:32
					invoke store_vreg
					goto .op_nx

					.op_atom_f32:
					// SH_OP_ATOMIC_ADD_F32: structured OpLoopMerge CAS loop using OpAtomicCompareExchange (100% Vulkan 1.0 core!)
					a0 = ctx
					a1:32 = src0:32
					invoke load_vreg
					a3:32 = res:32
					a0 = ctx
					a1:32 = OP_SHIFT_RIGHT_LOGICAL
					a2:32 = ID_T_U32
					a4:32 = ID_C_2
					invoke emit_binop
					mem32[stack + frame.t3] = res:32        // word_idx (temp)
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke bitcast
					mem32[stack + frame.t1] = res:32        // fval_id
					a0 = ctx
					a1:32 = 1
					a2:32 = ID_T_U32
					invoke intern_const
					mem32[stack + frame.t2] = res:32        // scope_dev_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t0] = res:32        // ptr_id
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					a1:32 += ID_V_BUF0
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word

					// Initial OpAtomicLoad -> store into cas_tmp_id
					a0 = ctx
					invoke new_id
					src0:32 = res:32
					a0 = ctx
					a1:32 = OP_ATOMIC_LOAD
					a2:32 = 6
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = src0:32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_STORE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.cas_tmp_id]
					invoke write_word
					a0 = ctx
					a1:32 = src0:32
					invoke write_word

					// Allocate structured loop labels: t3=L_hdr, t4=L_body, src1=L_cont, imm=L_exit
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t3] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t4] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.src1] = res:32
					a0 = ctx
					invoke new_id
					mem32[stack + frame.imm] = res:32

					// OpBranch L_hdr
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word

					// L_hdr: OpLoopMerge L_exit L_cont None; OpBranch L_body
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word
					a0 = ctx
					a1:32 = OP_LOOP_MERGE
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke write_word
					a0 = ctx
					a1:32 = 0
					invoke write_word
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]
					invoke write_word

					// L_body: exp = OpLoad cas_tmp; des = bitcast(bitcast(exp) + fval); old = CAS(ptr, des, exp);
					//         OpStore cas_tmp old; ok = (old == exp); OpBranchConditional ok L_exit L_cont
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]
					invoke write_word
					a0 = ctx
					invoke new_id
					src0:32 = res:32                        // exp_id
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = src0:32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.cas_tmp_id]
					invoke write_word
					a0 = ctx
					a1:32 = ID_T_F32
					a2:32 = src0:32
					invoke bitcast
					a3:32 = res:32                          // fexp_id
					a0 = ctx
					a1:32 = spv.OP_FADD
					a2:32 = ID_T_F32
					a4:32 = mem32[stack + frame.t1]         // fval_id
					invoke emit_binop
					a2:32 = res:32                          // fsum_id
					a0 = ctx
					a1:32 = ID_T_U32
					invoke bitcast
					mem32[stack + frame.t4] = res:32        // des_id
					a0 = ctx
					invoke new_id
					mem32[stack + frame.t1] = res:32        // old_id
					a0 = ctx
					a1:32 = OP_ATOMIC_CMP_XCHG
					a2:32 = 9
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]         // Value (desired)
					invoke write_word
					a0 = ctx
					a1:32 = src0:32                         // Comparator (expected)
					invoke write_word
					a0 = ctx
					a1:32 = spv.OP_STORE
					a2:32 = 3
					invoke hdr
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.cas_tmp_id]
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke write_word
					a0 = ctx
					a1:32 = OP_IEQUAL
					a2:32 = ID_T_BOOL
					a3:32 = mem32[stack + frame.t1]
					a4:32 = src0:32
					invoke emit_binop
					src0:32 = res:32                        // ok_id
					a0 = ctx
					a1:32 = OP_BRANCH_CONDITIONAL
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = src0:32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]        // L_exit
					invoke write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]       // L_cont
					invoke write_word

					// L_cont: OpBranch L_hdr
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.src1]
					invoke write_word
					a0 = ctx
					a1:32 = OP_BRANCH
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke write_word

					// L_exit: final = OpLoad cas_tmp; store into dst
					a0 = ctx
					a1:32 = spv.OP_LABEL
					a2:32 = 2
					invoke hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.imm]
					invoke write_word
					a0 = ctx
					invoke new_id
					src0:32 = res:32
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke write_word
					a0 = ctx
					a1:32 = src0:32
					invoke write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx.cas_tmp_id]
					invoke write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = src0:32
					invoke store_vreg
					goto .op_nx


					.op_nx:
					op_idx += 1
					goto .op_lp

					// ---- 11. SH_OP_END: Stage Epilogue + OpReturn + OpFunctionEnd + Patch Header Bound ----
					.op_end:
					t0:32 = mem32[ctx + SpvCtx.cf_depth]
					if t0:32 ~= 0 then
						goto .fail
					end
					op_idx:32 = mem32[ctx + SpvCtx.stage]
					if op_idx:32 == shir.SH_STAGE_VERTEX then
						a0 = ctx
						invoke new_id
						dst:32 = res:32
						a0 = ctx
						a1:32 = spv.OP_ACCESS_CHAIN
						a2:32 = 5
						invoke hdr
						a0 = ctx
						a1:32 = ID_PTR_OUT_FV4
						invoke write_word
						a0 = ctx
						a1:32 = dst:32
						invoke write_word
						a0 = ctx
						a1:32 = ID_V_GL_PERV
						invoke write_word
						a0 = ctx
						a1:32 = ID_C_0
						invoke write_word
						a0 = ctx
						a1:32 = 4
						a2:32 = dst:32
						invoke pack_store_vec4
						dst:32 = mem32[ctx + SpvCtx.gfx_out]
						src0:32 = 0
						while src0:32 <u dst:32 do
							a0 = ctx
							a1:32 = src0:32
							a1:32 <<= 2
							a1:32 += 8
							a2:32 = src0:32
							a2:32 += ID_V_OUT0
							invoke pack_store_vec4
							src0:32 += 1
						end
					else
						if op_idx:32 == shir.SH_STAGE_FRAGMENT then
							t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
							t0:32 &= 0xf
							if t0:32 == 0 then
								a0 = ctx
								a1:32 = 0
								a2:32 = ID_V_OUT0
								invoke pack_store_vec4
							else
								src0:32 = 0
								while src0:32 <u shir.SH_MRT_MAX do
									t0:32 = mem32[ctx + SpvCtx.mrt_cfg]
									t1:32 = 1
									if src0:32 == 1 then
										t1:32 = 2
									elseif src0:32 == 2 then
										t1:32 = 4
									elseif src0:32 == 3 then
										t1:32 = 8
									end
									t1:32 &= t0:32
									if t1:32 ~= 0 then
										t0:32 >>= 8
										if src0:32 == 1 then
											t0:32 >>= 4
										elseif src0:32 == 2 then
											t0:32 >>= 8
										elseif src0:32 == 3 then
											t0:32 >>= 12
										end
										t0:32 &= 0xf
										dst:32 = ID_V_OUT3
										if src0:32 <u 3 then
											dst:32 = src0:32
											dst:32 += ID_V_OUT0
										end
										if t0:32 == shir.SH_MRT_FMT_R32U then
											a0 = ctx
											a1:32 = src0:32
											a1:32 <<= 2
											invoke load_vreg
											mem32[stack + frame.t0] = res:32
											a0 = ctx
											a1:32 = spv.OP_STORE
											a2:32 = 3
											invoke hdr
											a0 = ctx
											a1:32 = dst:32
											invoke write_word
											a0 = ctx
											a1:32 = mem32[stack + frame.t0]
											invoke write_word
										else
											a0 = ctx
											a1:32 = src0:32
											a1:32 <<= 2
											a2:32 = dst:32
											invoke pack_store_vec4
										end
									end
									src0:32 += 1
								end
							end
						end
					end

					a0 = ctx
					a1:32 = spv.OP_RETURN
					a2:32 = 1
					invoke hdr
					a0 = ctx
					a1:32 = spv.OP_FUNCTION_END
					a2:32 = 1
					invoke hdr
					t0:32 = mem32[ctx + SpvCtx.err]
					if t0:32 ~= 0 then
						goto .fail
					end

					// Patch SPIR-V header word[3] = next_id (bound)
					a0 = mem64[ctx + SpvCtx.out_buf]
					t0:32 = mem32[ctx + SpvCtx.next_id]
					mem32[a0 + 12] = t0:32

					// Populate ShaderArtifact
					a1 = mem64[stack + frame.art_ptr]
					a2 = mem64[ctx + SpvCtx.out_words]
					a3 = a2
					a3 <<= 2
					mem64[a1 + shir.ShaderArtifact.code_bytes] = a3
					mem32[a1 + shir.ShaderArtifact.instr_units] = a2:32
					t0:32 = 0
					mem32[a1 + shir.ShaderArtifact.full_regs] = t0:32
					mem32[a1 + shir.ShaderArtifact.const_vec4s] = t0:32
					mem32[a1 + shir.ShaderArtifact.buf_cbase] = t0:32
					mem32[a1 + shir.ShaderArtifact.user_cbase] = t0:32
					t0:32 = 0
					a2:32 = mem32[ctx + SpvCtx.stage]
					if a2:32 == shir.SH_STAGE_FRAGMENT then
						a2:32 = mem32[ctx + SpvCtx.mrt_cfg]
						t1:32 = a2:32
						t1:32 &= 0xf
						if t1:32 ~= 0 then
							t1:32 <<= 8
							t0:32 |= t1:32
							a2:32 >>= 8
							a2:32 &= 0xffff
							a2:32 <<= 12
							t0:32 |= a2:32
						end
					end
					mem32[a1 + shir.ShaderArtifact.flags] = t0:32

					// Emit SPIR-V vreg -> OpVariable SSA ID allocation records if prov sink active
					ops = mem64[ctx + SpvCtx.prov]
					if ops ~= 0 then
						mem32[stack + frame.t0] = a3:32     // code_bytes
						dst:32 = mem32[ctx + SpvCtx.max_vreg]
						src0:32 = mem32[ctx + SpvCtx.vreg_base]
						op_idx:32 = 0
						while op_idx:32 <=u dst:32 do
							a0 = ops
							a1:32 = 20
							a2:32 = mem32[stack + frame.t0]
							a3:32 = op_idx:32
							a3:32 |= shir.SHREG_CLS_SPV_VAR << 16
							a4:32 = src0:32
							a4:32 += op_idx:32
							invoke reg_push
							op_idx:32 += 1
						end
					end

					res = 1
					goto .done

					.fail:
					res = 0
					.done:
				end
				ret
			end

		end
	end

	// ============================================================================
	// ShaderIr v2 Implementation (all 6 ABIs, <= 4 GP args, pin-safe, unbounded)
	// ============================================================================
	region text_v2, align=4

	// _v2_write_word(arg0=SpvCtx2*, arg1=word)
	_v2_write_word:
		do
			let ctx @ abi.arg0, w @ abi.arg1
			let err @ abi.arg2, cnt @ abi.arg3, cap @ abi.t0, buf @ abi.t1
			err:32 = mem32[ctx + SpvCtx2.err]
			if err:32 ~= 0 then
				ret
			end
			cnt = mem64[ctx + SpvCtx2.out_words]
			cap = mem64[ctx + SpvCtx2.out_cap]
			if cnt >=u cap then
				err:32 = 1
				mem32[ctx + SpvCtx2.err] = err:32
				ret
			end
			buf = mem64[ctx + SpvCtx2.out_buf]
			mem32[buf + cnt * 4] = w:32
			cnt += 1
			mem64[ctx + SpvCtx2.out_words] = cnt
			ret
		end

	// _v2_hdr(arg0=SpvCtx2*, arg1=opcode, arg2=word_count)
	_v2_hdr:
		do
			let op @ abi.arg1, wc @ abi.arg2
			wc:32 <<= 16
			op:32 |= wc:32
			tail_invoke _v2_write_word
		end

	// _v2_new_id(arg0=SpvCtx2*) -> ret0=id
	_v2_new_id:
		do
			let ctx @ abi.arg0, cur @ abi.arg1, nxt @ abi.arg2, res @ abi.ret0
			cur:32 = mem32[ctx + SpvCtx2.next_id]
			nxt:32 = cur:32
			nxt:32 += 1
			mem32[ctx + SpvCtx2.next_id] = nxt:32
			res:32 = cur:32
			ret
		end

	// _v2_new_id_nu(arg0=SpvCtx2*, arg1=is_nonuniform) -> ret0=id
	_v2_new_id_nu:
		do
			let ctx @ abi.arg0, is_nu @ abi.arg1, cur @ abi.arg2, nxt @ abi.arg3, res @ abi.ret0
			if is_nu:32 ~= 0 then
				cur:32 = mem32[ctx + SpvCtx2.nonunif_cur]
				nxt:32 = cur:32
				nxt:32 += 1
				mem32[ctx + SpvCtx2.nonunif_cur] = nxt:32
				res:32 = cur:32
				ret
			end
			cur:32 = mem32[ctx + SpvCtx2.next_id]
			nxt:32 = cur:32
			nxt:32 += 1
			mem32[ctx + SpvCtx2.next_id] = nxt:32
			res:32 = cur:32
			ret
		end

	// _v2_intern_const(arg0=SpvCtx2*, arg1=val, arg2=type_id) -> ret0=ssa_id (or 0 on overflow)
	_v2_intern_const:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				let ctx @ abi.arg0, val @ abi.arg1, ty @ abi.arg2, idx @ abi.arg3
				let tmp @ abi.t0, tmp2 @ abi.t1, res @ abi.ret0
				let base @ abi.s0, cnt @ abi.s1, c_s @ abi.s2
				c_s = ctx
				tmp:32 = mem32[c_s + SpvCtx2.err]
				if tmp:32 ~= 0 then
					res:32 = 0
					goto .v2_ic_ret
				end
				if ty:32 == ID_T_U32 then
					if val:32 == 0 then
						res:32 = ID_C_0
						goto .v2_ic_ret
					end
					if val:32 == 2 then
						res:32 = ID_C_2
						goto .v2_ic_ret
					end
					if val:32 == 16 then
						res:32 = ID_C_16
						goto .v2_ic_ret
					end
					if val:32 == 31 then
						res:32 = ID_C_31
						goto .v2_ic_ret
					end
				else
					movi @tmp:32, 0x3f800000
					if val:32 == tmp:32 then
						res:32 = ID_C_F1
						goto .v2_ic_ret
					end
				end
				cnt:32 = mem32[c_s + SpvCtx2.num_consts]
				base = mem64[c_s + SpvCtx2.const_off]
				if base ~= 0 then
					tmp = mem64[c_s + SpvCtx2.out_buf]
					base <<= 2
					base += tmp
					idx:32 = 0
					while idx:32 <u cnt:32 do
						tmp:32 = mem32[base + 4]
						if tmp:32 == ty:32 then
							tmp2:32 = mem32[base + 12]
							if tmp2:32 == val:32 then
								res:32 = idx:32
								res:32 += V2_ID_CONST_BASE
								goto .v2_ic_ret
							end
						end
						base += 16
						idx:32 += 1
					end
					tmp:32 = 1
					mem32[c_s + SpvCtx2.err] = tmp:32
					res:32 = 0
					goto .v2_ic_ret
				end
				// Pass-0 intern: (val, ty) pairs downwards at tail of out_buf
				tmp = mem64[c_s + SpvCtx2.out_cap]
				base = mem64[c_s + SpvCtx2.out_buf]
				tmp <<= 2
				base += tmp
				idx:32 = 0
				while idx:32 <u cnt:32 do
					base -= 8
					tmp:32 = mem32[base + 0]
					if tmp:32 == val:32 then
						tmp2:32 = mem32[base + 4]
						if tmp2:32 == ty:32 then
							res:32 = idx:32
							res:32 += V2_ID_CONST_BASE
							goto .v2_ic_ret
						end
					end
					idx:32 += 1
				end
				tmp = cnt
				tmp += 1
				tmp <<= 2
				tmp += 32
				tmp2 = mem64[c_s + SpvCtx2.out_cap]
				if tmp >u tmp2 then
					tmp:32 = 1
					mem32[c_s + SpvCtx2.err] = tmp:32
					res:32 = 0
					goto .v2_ic_ret
				end
				base -= 8
				mem32[base + 0] = val:32
				mem32[base + 4] = ty:32
				tmp:32 = cnt:32
				tmp:32 += 1
				mem32[c_s + SpvCtx2.num_consts] = tmp:32
				res:32 = cnt:32
				res:32 += V2_ID_CONST_BASE
				.v2_ic_ret:
			end
			ret
		end

	// _v2_load_vreg_nu(arg0=SpvCtx2*, arg1=vreg_idx, arg2=is_nonuniform) -> ret0=ssa_u32_id
	_v2_load_vreg_nu:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
				let ctx @ abi.s0, ptr_id @ abi.s1, res_id @ abi.s2
				ctx = a0
				let t0 @ abi.t0
				t0:32 = mem32[ctx + SpvCtx2.max_vreg]
				if a1:32 >u t0:32 then
					t0:32 = 1
					mem32[ctx + SpvCtx2.err] = t0:32
					a1:32 = 0
				end
				ptr_id:32 = mem32[ctx + SpvCtx2.vreg_base]
				ptr_id:32 += a1:32
				a0 = ctx
				a1:32 = a2:32
				invoke _v2_new_id_nu
				res_id:32 = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = res_id:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ptr_id:32
				invoke _v2_write_word
				res:32 = res_id:32
			end
			ret
		end

	// _v2_load_vreg(arg0=SpvCtx2*, arg1=vreg_idx) -> ret0=ssa_u32_id
	_v2_load_vreg:
		do
			let a2 @ abi.arg2
			a2:32 = 0
			tail_invoke _v2_load_vreg_nu
		end

	// _v2_store_vreg(arg0=SpvCtx2*, arg1=vreg_idx, arg2=val_u32_id)
	_v2_store_vreg:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let ctx @ abi.s0, ptr_id @ abi.s1, val_id @ abi.s2
				ctx = a0
				let t0 @ abi.t0
				t0:32 = mem32[ctx + SpvCtx2.max_vreg]
				if a1:32 >u t0:32 then
					t0:32 = 1
					mem32[ctx + SpvCtx2.err] = t0:32
					a1:32 = 0
				end
				ptr_id:32 = mem32[ctx + SpvCtx2.vreg_base]
				ptr_id:32 += a1:32
				val_id:32 = a2:32
				a0 = ctx
				a1:32 = spv.OP_STORE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ptr_id:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = val_id:32
				invoke _v2_write_word
			end
			ret
		end

	// _v2_bitcast(arg0=SpvCtx2*, arg1=dst_type_id, arg2=src_id) -> ret0=res_id
	_v2_bitcast:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
				let ctx @ abi.s0, dst_ty @ abi.s1, src_id @ abi.s2, res_id @ abi.s3
				ctx = a0
				dst_ty:32 = a1:32
				src_id:32 = a2:32
				invoke _v2_new_id
				res_id:32 = res:32
				a0 = ctx
				a1:32 = OP_BITCAST
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = dst_ty:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = res_id:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src_id:32
				invoke _v2_write_word
				res:32 = res_id:32
			end
			ret
		end

	// _v2_emit_binop(arg0=SpvCtx2*, arg1=op|(ty<<16), arg2=a_id, arg3=b_id) -> ret0=res_id
	_v2_emit_binop:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(res_id: u32), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0
				let ctx @ abi.s0, op @ abi.s1, ty @ abi.s2, aid @ abi.s3, bid @ abi.s4
				ctx = a0
				op:32 = a1:32
				op:32 &= 0xffff
				ty:32 = a1:32
				ty:32 >>= 16
				aid:32 = a2:32
				bid:32 = a3:32
				invoke _v2_new_id
				mem32[stack + frame.res_id] = res:32
				a0 = ctx
				a1:32 = op:32
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ty:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.res_id]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = aid:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = bid:32
				invoke _v2_write_word
				res:32 = mem32[stack + frame.res_id]
			end
			ret
		end

	// _v2_emit_glsl1(arg0=SpvCtx2*, arg1=glsl_op, arg2=a_f32_id) -> ret0=res_f32_id
	_v2_emit_glsl1:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
				let ctx @ abi.s0, gop @ abi.s1, aid @ abi.s2, res_id @ abi.s3
				ctx = a0
				gop:32 = a1:32
				aid:32 = a2:32
				invoke _v2_new_id
				res_id:32 = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = res_id:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = gop:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = aid:32
				invoke _v2_write_word
				res:32 = res_id:32
			end
			ret
		end

	// _v2_emit_glsl2(arg0=SpvCtx2*, arg1=glsl_op, arg2=a_f32, arg3=b_f32) -> ret0=res_f32_id
	_v2_emit_glsl2:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0
				let ctx @ abi.s0, gop @ abi.s1, aid @ abi.s2, bid @ abi.s3, res_id @ abi.s4
				ctx = a0
				gop:32 = a1:32
				aid:32 = a2:32
				bid:32 = a3:32
				invoke _v2_new_id
				res_id:32 = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = res_id:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = gop:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = aid:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = bid:32
				invoke _v2_write_word
				res:32 = res_id:32
			end
			ret
		end

	// _v2_emit_cmp(arg0=SpvCtx2*, arg1=s0_vreg, arg2=s1_vreg, arg3=imm32) -> ret0=bool_id (or 0)
	_v2_emit_cmp:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let tbl @ abi.t0, res @ abi.ret0
				let ctx @ abi.s0, av @ abi.s1, bv @ abi.s2, cmp_op @ abi.s3, cmp_ty @ abi.s4
				ctx = a0
				av:32 = a1:32
				bv:32 = a2:32
				cmp_op:32 = a3:32
				cmp_op:32 &= 0xff
				cmp_ty:32 = a3:32
				cmp_ty:32 >>= 8
				if cmp_op:32 >=u shir.SH_CMP_COUNT then
					goto .v2_c_bad
				end
				if cmp_ty:32 >=u shir.SH_CMPTYPE_COUNT then
					goto .v2_c_bad
				end
				a0 = ctx
				a1:32 = av:32
				invoke _v2_load_vreg
				av:32 = res:32
				a0 = ctx
				a1:32 = bv:32
				invoke _v2_load_vreg
				bv:32 = res:32
				if cmp_ty:32 == shir.SH_CMPTYPE_F32 then
					a0 = ctx
					a1:32 = ID_T_F32
					a2:32 = av:32
					invoke _v2_bitcast
					av:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					a2:32 = bv:32
					invoke _v2_bitcast
					bv:32 = res:32
					addr.near @tbl, .v2_tbl_f32
					goto .v2_do_cmp
				end
				if cmp_ty:32 == shir.SH_CMPTYPE_S32 then
					addr.near @tbl, .v2_tbl_s32
					goto .v2_do_cmp
				end
				addr.near @tbl, .v2_tbl_u32
				.v2_do_cmp:
				a1:32 = mem16[tbl + cmp_op * 2]
				a1:32 |= ID_T_BOOL << 16
				a0 = ctx
				a2:32 = av:32
				a3:32 = bv:32
				invoke _v2_emit_binop
				goto .v2_c_done
				.v2_c_bad:
				tbl:32 = 1
				mem32[ctx + SpvCtx2.err] = tbl:32
				res:32 = 0
				.v2_c_done:
			end
			ret
		end
	.v2_tbl_u32:
		word OP_ULESS_THAN, OP_ULESS_THAN_EQUAL, OP_UGREATER_THAN, OP_UGREATER_THAN_EQUAL, OP_IEQUAL, OP_INOT_EQUAL
	.v2_tbl_s32:
		word OP_SLESS_THAN, OP_SLESS_THAN_EQUAL, OP_SGREATER_THAN, OP_SGREATER_THAN_EQUAL, OP_IEQUAL, OP_INOT_EQUAL
	.v2_tbl_f32:
		word OP_FORD_LESS_THAN, OP_FORD_LESS_THAN_EQ, OP_FORD_GREATER_THAN, OP_FORD_GREATER_THAN_EQ, OP_FORD_EQUAL, OP_FUNORD_NOT_EQUAL

		align 4
		// _v2_pack_store_vec4(arg0=SpvCtx2*, arg1=vreg_base, arg2=dst_ptr_id)
	_v2_pack_store_vec4:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fids: u32[4]), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0
				let ctx @ abi.s0, vbase @ abi.s1, dst_ptr @ abi.s2, idx @ abi.s3, vec4_id @ abi.s4
				ctx = a0
				vbase:32 = a1:32
				dst_ptr:32 = a2:32
				idx:32 = 0
				while idx:32 <u 4 do
					a0 = ctx
					a1:32 = vbase:32
					a1:32 += idx:32
					invoke _v2_load_vreg
					a2:32 = res:32
					a0 = ctx
					a1:32 = ID_T_F32
					invoke _v2_bitcast
					addr_stack @a3, frame.fids
					mem32[a3 + idx * 4] = res:32
					idx:32 += 1
				end
				a0 = ctx
				invoke _v2_new_id
				vec4_id:32 = res:32
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_CONSTRUCT
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FVEC4
				invoke _v2_write_word
				a0 = ctx
				a1:32 = vec4_id:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.fids + 0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.fids + 4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.fids + 8]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.fids + 12]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_STORE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = dst_ptr:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = vec4_id:32
				invoke _v2_write_word
			end
			ret
		end

	align 4
	// _v2_pass0(arg0=SpvCtx2*, arg1=ShaderIr2*) -> ret0=1 ok / 0 fail
	_v2_pass0:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir_ptr: u64, op_cnt: u64, imm: u32, op_flg: u32), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				let ctx @ abi.s0, ops @ abi.s1, op_idx @ abi.s2, max_v @ abi.s3, saw_end @ abi.s4

				ctx = a0
				mem64[stack + frame.ir_ptr] = a1
				ops = mem64[a1 + shir.ShaderIr2.ops]
				t0 = mem64[a1 + shir.ShaderIr2.count]
				mem64[stack + frame.op_cnt] = t0
				max_v:32 = mem32[ctx + SpvCtx2.max_vreg]
				op_idx = 0
				saw_end:32 = 0

				.v2p0_lp:
				t0 = mem64[stack + frame.op_cnt]
				if op_idx >=u t0 then
					goto .v2p0_done
				end
				t0 = op_idx
				t0 <<= 4
				t1 = op_idx
				t1 <<= 2
				t0 += t1
				t0 += ops
				a1:32 = mem16[t0 + shir.ShaderIrOp2.op]
				a2:32 = mem16[t0 + shir.ShaderIrOp2.flags]
				mem32[stack + frame.op_flg] = a2:32
				a2:32 = mem32[t0 + shir.ShaderIrOp2.dst]
				a3:32 = mem32[t0 + shir.ShaderIrOp2.src0]
				t1:32 = mem32[t0 + shir.ShaderIrOp2.imm32]
				mem32[stack + frame.imm] = t1:32

				if a1:32 >=u shir.SH_OP_COUNT then
					goto .v2p0_fail
				end

				// Recompute max_v if ir2.max_vreg was stale (guarding against non-vreg operands & SH_VREG_NONE)
				if a1:32 ~= shir.SH_OP_END then
					if a1:32 ~= shir.SH_OP_STORE_U32 then
						if a1:32 ~= shir.SH_OP_FS_OUT then
							if a1:32 ~= shir.SH_OP_SHARED_BYTES then
								if a1:32 ~= shir.SH_OP_BARRIER then
									if a1:32 ~= shir.SH_OP_IF then
										if a1:32 ~= shir.SH_OP_ELSE then
											if a1:32 ~= shir.SH_OP_ENDIF then
												if a1:32 ~= shir.SH_OP_WHILE_BEGIN then
													if a1:32 ~= shir.SH_OP_WHILE_COND then
														if a1:32 ~= shir.SH_OP_WHILE_END then
															if a1:32 ~= shir.SH_OP_STORE_SHARED_U32 then
																if a1:32 ~= shir.SH_OP_VS_EXPORT_PRIM_ID then
																	t1:32 = a2:32
																	t1:32 += 1
																	if t1:32 ~= 0 then
																		t1:32 = a2:32
																		if a1:32 == shir.SH_OP_SAMPLE_TEX2D then
																			t1:32 += 3
																		elseif a1:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
																			t1:32 += 3
																		end
																		if t1:32 >u max_v:32 then
																			max_v:32 = t1:32
																		end
																	end
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
				if a1:32 >u shir.SH_OP_MOV_SYS then
					if a1:32 ~= shir.SH_OP_LOAD_U32 then
						if a1:32 ~= shir.SH_OP_ELSE then
							if a1:32 ~= shir.SH_OP_ENDIF then
								if a1:32 ~= shir.SH_OP_WHILE_BEGIN then
									if a1:32 ~= shir.SH_OP_WHILE_END then
										if a1:32 ~= shir.SH_OP_BARRIER then
											if a1:32 ~= shir.SH_OP_SHARED_BYTES then
												if a1:32 ~= shir.SH_OP_BARY_F then
													if a1:32 ~= shir.SH_OP_FS_OUT then
														if a1:32 ~= shir.SH_OP_VS_EXPORT_PRIM_ID then
															t1:32 = a3:32
															t1:32 += 1
															if t1:32 ~= 0 then
																t1:32 = a3:32
																if a1:32 == shir.SH_OP_PACK_UNORM4X8_F32 then
																	t1:32 += 3
																end
																if t1:32 >u max_v:32 then
																	max_v:32 = t1:32
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end

				match a1
					when shir.SH_OP_END then
						saw_end:32 = 1
						goto .v2p0_done

					when shir.SH_OP_MOV_IMM, shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM then
						a0 = ctx
						a1:32 = mem32[stack + frame.imm]
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM then
						a0 = ctx
						a1:32 = mem32[stack + frame.imm]
						a1:32 &= 31
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK then
						a0 = ctx
						a1:32 = mem32[stack + frame.imm]
						a2:32 = ID_T_F32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_MOV_UNIFORM then
						a0 = ctx
						a1:32 = a3:32
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_MOV_SYS then
						t0:32 = mem32[ctx + SpvCtx2.stage]
						if t0:32 == shir.SH_STAGE_FRAGMENT then
							if a3:32 == shir.SH_SYS_PRIM_ID then
								t1:32 = mem32[ctx + SpvCtx2.flags]
								t1:32 |= V2_FLG_PRIM_ID
								mem32[ctx + SpvCtx2.flags] = t1:32
							end
						elseif t0:32 == shir.SH_STAGE_VERTEX then
							if a3:32 == shir.SH_SYS_INSTANCE_ID then
								t1:32 = mem32[ctx + SpvCtx2.gfx_in]
								t1:32 |= 8
								mem32[ctx + SpvCtx2.gfx_in] = t1:32
							elseif a3:32 >=u shir.SH_SYS_IN_POS_X then
								if a3:32 <u shir.SH_SYS_INSTANCE_ID then
									a3:32 -= shir.SH_SYS_IN_POS_X
									a3:32 >>= 2
									t0:32 = 1
									if a3:32 == 1 then
										t0:32 = 2
									elseif a3:32 == 2 then
										t0:32 = 4
									end
									t1:32 = mem32[ctx + SpvCtx2.gfx_in]
									t1:32 |= t0:32
									mem32[ctx + SpvCtx2.gfx_in] = t1:32
								end
							end
						end

					when shir.SH_OP_BARRIER then
						a0 = ctx
						a1:32 = SPV_SEM_ACQREL_WG
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_CAS_U32 then
						a0 = ctx
						a1:32 = 1
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_ATOMIC_ADD_F32 then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_ATOM_F32
						mem32[ctx + SpvCtx2.flags] = t0:32
						a0 = ctx
						a1:32 = 1
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_SHARED_BYTES then
						t0:32 = mem32[stack + frame.imm]
						t0:32 += 3
						t0:32 >>= 2
						t1:32 = mem32[ctx + SpvCtx2.shared_w]
						if t0:32 >u t1:32 then
							mem32[ctx + SpvCtx2.shared_w] = t0:32
						end

					when shir.SH_OP_BARY_F then
						t0:32 = a3:32
						t0:32 >>= 2
						t0:32 += 1
						t1:32 = mem32[ctx + SpvCtx2.gfx_in]
						if t0:32 >u t1:32 then
							mem32[ctx + SpvCtx2.gfx_in] = t0:32
						end

					when shir.SH_OP_SAMPLE_TEX2D then
						t0:32 = mem32[ctx + SpvCtx2.stage]
						if t0:32 ~= shir.SH_STAGE_FRAGMENT then
							a0 = ctx
							a1:32 = 0
							a2:32 = ID_T_F32
							invoke _v2_intern_const
							if res:32 == 0 then
								goto .v2p0_fail
							end
						end

					when shir.SH_OP_F16_LO_TO_F32, shir.SH_OP_F16_HI_TO_F32, shir.SH_OP_PACK_F16 then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_F16
						mem32[ctx + SpvCtx2.flags] = t0:32

					when shir.SH_OP_PACK_UNORM4X8_F32 then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_PACK4X8
						mem32[ctx + SpvCtx2.flags] = t0:32

					when shir.SH_OP_FSAT then
						a0 = ctx
						a1:32 = 0
						a2:32 = ID_T_F32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN then
						a0 = ctx
						movi @a1:32, 0x40c90fdb
						a2:32 = ID_T_F32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_CMP then
						a0 = ctx
						a1:32 = 1
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_BFE_U32 then
						a0 = ctx
						a1:32 = mem32[stack + frame.imm]
						a1:32 &= 31
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end
						a0 = ctx
						a1:32 = mem32[stack + frame.imm]
						a1:32 >>= 8
						a1:32 &= 31
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_UNPACK_UNORM4X8_F32 then
						a0 = ctx
						a1:32 = mem32[stack + frame.imm]
						a1:32 &= 3
						a1:32 <<= 3
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end
						a0 = ctx
						a1:32 = 8
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end
						a0 = ctx
						movi @a1:32, 0x3b808081
						a2:32 = ID_T_F32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_LOAD_PC_U32 then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_PC
						mem32[ctx + SpvCtx2.flags] = t0:32
						t0:32 = mem32[stack + frame.imm]
						t0:32 >>= 2
						t1:32 = t0:32
						t1:32 += 1
						a2:32 = mem32[ctx + SpvCtx2.pc_words]
						if t1:32 >u a2:32 then
							mem32[ctx + SpvCtx2.pc_words] = t1:32
						end
						a0 = ctx
						a1:32 = t0:32
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_LOAD_BINDLESS_U32, shir.SH_OP_STORE_BINDLESS_U32 then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_BINDLESS
						mem32[ctx + SpvCtx2.flags] = t0:32
						t0:32 = mem32[stack + frame.op_flg]
						t0:32 &= shir.SH_FLG_NONUNIFORM
						if t0:32 ~= 0 then
							t1:32 = mem32[ctx + SpvCtx2.nonunif_cnt]
							t1:32 += 2
							mem32[ctx + SpvCtx2.nonunif_cnt] = t1:32
						end

					when shir.SH_OP_ATOMIC_BINDLESS_U32, shir.SH_OP_ATOMIC_CAS_BINDLESS then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_BINDLESS
						mem32[ctx + SpvCtx2.flags] = t0:32
						t0:32 = mem32[stack + frame.op_flg]
						t0:32 &= shir.SH_FLG_NONUNIFORM
						if t0:32 ~= 0 then
							t1:32 = mem32[ctx + SpvCtx2.nonunif_cnt]
							t1:32 += 2
							mem32[ctx + SpvCtx2.nonunif_cnt] = t1:32
						end
						a0 = ctx
						a1:32 = 1
						a2:32 = ID_T_U32
						invoke _v2_intern_const
						if res:32 == 0 then
							goto .v2p0_fail
						end

					when shir.SH_OP_SAMPLE_BINDLESS_2D then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_BINDLESS
						mem32[ctx + SpvCtx2.flags] = t0:32
						t0:32 = mem32[stack + frame.op_flg]
						t0:32 &= shir.SH_FLG_NONUNIFORM
						if t0:32 ~= 0 then
							t1:32 = mem32[ctx + SpvCtx2.nonunif_cnt]
							t1:32 += 7
							mem32[ctx + SpvCtx2.nonunif_cnt] = t1:32
						end
						t0:32 = mem32[ctx + SpvCtx2.stage]
						if t0:32 ~= shir.SH_STAGE_FRAGMENT then
							a0 = ctx
							a1:32 = 0
							a2:32 = ID_T_F32
							invoke _v2_intern_const
							if res:32 == 0 then
								goto .v2p0_fail
							end
						end

					when shir.SH_OP_LOAD_BDA_U32, shir.SH_OP_STORE_BDA_U32 then
						t0:32 = mem32[ctx + SpvCtx2.flags]
						t0:32 |= V2_FLG_BINDLESS | V2_FLG_BDA
						mem32[ctx + SpvCtx2.flags] = t0:32
						t0:32 = mem32[stack + frame.imm]
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = t0:32
							a2:32 = ID_T_U32
							invoke _v2_intern_const
							if res:32 == 0 then
								goto .v2p0_fail
							end
						end
				end

				op_idx += 1
				goto .v2p0_lp

				.v2p0_done:
				if saw_end:32 == 0 then
					goto .v2p0_fail
				end
				a1:32 = mem32[ctx + SpvCtx2.shared_w]
				if a1:32 ~= 0 then
					a0 = ctx
					a2:32 = ID_T_U32
					invoke _v2_intern_const
					if res:32 == 0 then
						goto .v2p0_fail
					end
				end
				t0:32 = mem32[ctx + SpvCtx2.stage]
				if t0:32 == shir.SH_STAGE_VERTEX then
					if max_v:32 <u 19 then
						max_v:32 = 19
					end
				elseif t0:32 == shir.SH_STAGE_FRAGMENT then
					if max_v:32 <u 3 then
						max_v:32 = 3
					end
				end
				mem32[ctx + SpvCtx2.max_vreg] = max_v:32
				res = 1
				goto .v2p0_ret
				.v2p0_fail:
				res = 0
				.v2p0_ret:
			end
			ret
		end

	align 4
	// _v2_emit_preamble(arg0=SpvCtx2*, arg1=ShaderIr2*)
	_v2_emit_preamble:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir_ptr: u64, flg: u32, bbase: u32), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				let ctx @ abi.s0, pv0 @ abi.s1, pv1 @ abi.s2, pv2 @ abi.s3, nb @ abi.s4

				ctx = a0
				mem64[stack + frame.ir_ptr] = a1
				t0:32 = mem32[ctx + SpvCtx2.flags]
				mem32[stack + frame.flg] = t0:32
				nb:32 = mem32[ctx + SpvCtx2.num_bufs]

				// ---- 1. SPIR-V Header (1.5 if bindless/BDA else 1.0) ----
				a0 = ctx
				movi @a1:32, spv.SPV_MAGIC
				invoke _v2_write_word
				a0 = ctx
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS | V2_FLG_BDA
				if t0:32 ~= 0 then
					movi @a1:32, SPV_VERSION_1_5
				else
					movi @a1:32, spv.SPV_VERSION_1_0
				end
				invoke _v2_write_word
				a0 = ctx
				movi @a1:32, spv.SPV_GEN_SAPPHIRE
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word

				// ---- 2. Capabilities & Extensions ----
				a0 = ctx
				a1:32 = spv.OP_CAPABILITY
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = spv.SPV_CAP_SHADER
				invoke _v2_write_word

				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_PRIM_ID
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					a1:32 = SPV_CAP_GEOMETRY
					invoke _v2_write_word
				end

				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				if t0:32 ~= 0 then
					// OpCapability ShaderNonUniform (5301)
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					movi @a1:32, SPV_CAP_SHADER_NON_UNIFORM
					invoke _v2_write_word
					// OpCapability RuntimeDescriptorArray (5302)
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					movi @a1:32, SPV_CAP_RUNTIME_DESC_ARRAY
					invoke _v2_write_word
					// OpCapability StorageBufferArrayDynamicIndexing (5304)
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					movi @a1:32, SPV_CAP_SSBO_ARR_DYN_IDX
					invoke _v2_write_word
					// OpCapability SampledImageArrayDynamicIndexing (5305)
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					movi @a1:32, SPV_CAP_SAMPIMG_ARR_DYN_IDX
					invoke _v2_write_word
				end

				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BDA
				if t0:32 ~= 0 then
					// OpCapability Int64 (11)
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					a1:32 = SPV_CAP_INT64
					invoke _v2_write_word
					// OpCapability PhysicalStorageBufferAddresses (5347)
					a0 = ctx
					a1:32 = spv.OP_CAPABILITY
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					movi @a1:32, SPV_CAP_PHYS_STORAGE_BUF_ADDR
					invoke _v2_write_word
				end

				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				if t0:32 ~= 0 then
					// OpExtension "SPV_EXT_descriptor_indexing" (8 words)
					a0 = ctx
					a1:32 = OP_EXTENSION
					a2:32 = 8
					invoke _v2_hdr
					a0 = ctx
					movi @a1:32, 0x5f565053     // "SPV_"
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x5f545845     // "EXT_"
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x63736564     // "desc"
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x74706972     // "ript"
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x695f726f     // "or_i"
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x7865646e     // "ndex"
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x00676e69     // "ing\0"
					invoke _v2_write_word
				end

				// ---- 3. OpExtInstImport "GLSL.std.450" ----
				a0 = ctx
				a1:32 = spv.OP_EXT_INST_IMPORT
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				movi @a1:32, 0x4c534c47
				invoke _v2_write_word
				a0 = ctx
				movi @a1:32, 0x6474732e
				invoke _v2_write_word
				a0 = ctx
				movi @a1:32, 0x3035342e
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word

				// ---- 4. OpMemoryModel ----
				a0 = ctx
				a1:32 = spv.OP_MEMORY_MODEL
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BDA
				if t0:32 ~= 0 then
					movi @a1:32, SPV_ADDR_PHYS_STORAGE_BUF64
				else
					a1:32 = spv.SPV_ADDR_LOGICAL
				end
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.SPV_MEM_GLSL450
				invoke _v2_write_word

				// ---- 5. OpEntryPoint & 6. OpExecutionMode ----
				// Count extra SPIR-V 1.5 global interface vars when bindless active
				pv2:32 = 0
				t0:32 = mem32[stack + frame.flg]
				t1:32 = t0:32
				t1:32 &= V2_FLG_BINDLESS
				if t1:32 ~= 0 then
					pv2:32 += 3                 // V2_ID_V_HEAP_BUFS, V2_ID_V_HEAP_TEXS, V2_ID_V_HEAP_SAMPS
					t1:32 = t0:32
					t1:32 &= V2_FLG_PC
					if t1:32 ~= 0 then
						pv2:32 += 1             // ID_V_PC
					end
					t1:32 = mem32[ctx + SpvCtx2.shared_w]
					if t1:32 ~= 0 then
						pv2:32 += 1             // ID_V_SHARED
					end
					pv2:32 += nb:32
					t1:32 = mem32[ctx + SpvCtx2.num_texs]
					pv2:32 += t1:32
					t1:32 = mem32[ctx + SpvCtx2.num_unifs]
					if t1:32 ~= 0 then
						pv2:32 += 1
					end
				end

				pv0:32 = mem32[ctx + SpvCtx2.stage]
				if pv0:32 == shir.SH_STAGE_COMPUTE then
					a0 = ctx
					a1:32 = spv.OP_ENTRY_POINT
					a2:32 = 8
					a2:32 += pv2:32
					invoke _v2_hdr
					a0 = ctx
					a1:32 = spv.SPV_EXEC_GLCOMP
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.main_id]
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x6e69616d
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_LOCAL_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_WG_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_GLOBAL_ID
					invoke _v2_write_word
				elseif pv0:32 == shir.SH_STAGE_VERTEX then
					pv1:32 = mem32[ctx + SpvCtx2.gfx_in]
					a2:32 = 6
					a2:32 += pv2:32
					t0:32 = pv1:32
					t0:32 &= 1
					if t0:32 ~= 0 then
						a2:32 += 1
					end
					t0:32 = pv1:32
					t0:32 &= 2
					if t0:32 ~= 0 then
						a2:32 += 1
					end
					t0:32 = pv1:32
					t0:32 &= 4
					if t0:32 ~= 0 then
						a2:32 += 1
					end
					t0:32 = pv1:32
					t0:32 &= 8
					if t0:32 ~= 0 then
						a2:32 += 1
					end
					a0 = ctx
					a1:32 = spv.OP_ENTRY_POINT
					invoke _v2_hdr
					a0 = ctx
					a1:32 = spv.SPV_EXEC_VERTEX
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.main_id]
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x6e69616d
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_GL_PERV
					invoke _v2_write_word
					t0:32 = pv1:32
					t0:32 &= 1
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_IN_POS
						invoke _v2_write_word
					end
					t0:32 = pv1:32
					t0:32 &= 2
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_IN_COL
						invoke _v2_write_word
					end
					t0:32 = pv1:32
					t0:32 &= 4
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_IN_UV
						invoke _v2_write_word
					end
					t0:32 = pv1:32
					t0:32 &= 8
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_INSTANCE_ID
						invoke _v2_write_word
					end
				else
					// Fragment
					pv1:32 = mem32[ctx + SpvCtx2.num_mrts]
					if pv1:32 == 0 then
						pv1:32 = 1
					end
					a2:32 = 5
					a2:32 += pv1:32
					a2:32 += pv2:32
					t0:32 = mem32[ctx + SpvCtx2.gfx_in]
					a2:32 += t0:32
					t0:32 = mem32[stack + frame.flg]
					t0:32 &= V2_FLG_PRIM_ID
					if t0:32 ~= 0 then
						a2:32 += 1
					end
					a0 = ctx
					a1:32 = spv.OP_ENTRY_POINT
					invoke _v2_hdr
					a0 = ctx
					a1:32 = spv.SPV_EXEC_FRAGMENT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.main_id]
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, 0x6e69616d
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					pv0:32 = 0
					while pv0:32 <u pv1:32 do
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx2.mrt_var_base]
						a1:32 += pv0:32
						invoke _v2_write_word
						pv0:32 += 1
					end
					pv1:32 = mem32[ctx + SpvCtx2.gfx_in]
					pv0:32 = 0
					while pv0:32 <u pv1:32 do
						a0 = ctx
						a1:32 = ID_V_VAR0
						a1:32 += pv0:32
						invoke _v2_write_word
						pv0:32 += 1
					end
					t0:32 = mem32[stack + frame.flg]
					t0:32 &= V2_FLG_PRIM_ID
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke _v2_write_word
					end
				end

				// Append SPIR-V 1.5 global interface vars to OpEntryPoint when bindless active
				if pv2:32 ~= 0 then
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_BUFS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_TEXS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_SAMPS
					invoke _v2_write_word
					t0:32 = mem32[stack + frame.flg]
					t0:32 &= V2_FLG_PC
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_PC
						invoke _v2_write_word
					end
					t0:32 = mem32[ctx + SpvCtx2.shared_w]
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = ID_V_SHARED
						invoke _v2_write_word
					end
					pv0:32 = 0
					while pv0:32 <u nb:32 do
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx2.buf_var_base]
						a1:32 += pv0:32
						invoke _v2_write_word
						pv0:32 += 1
					end
					pv1:32 = mem32[ctx + SpvCtx2.num_texs]
					pv0:32 = 0
					while pv0:32 <u pv1:32 do
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx2.tex_var_base]
						a1:32 += pv0:32
						invoke _v2_write_word
						pv0:32 += 1
					end
					t0:32 = mem32[ctx + SpvCtx2.num_unifs]
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = V2_ID_V_UNIF_SSBO
						invoke _v2_write_word
					end
				end

				// OpExecutionMode
				pv0:32 = mem32[ctx + SpvCtx2.stage]
				if pv0:32 == shir.SH_STAGE_COMPUTE then
					a0 = ctx
					a1:32 = spv.OP_EXECUTION_MODE
					a2:32 = 6
					invoke _v2_hdr
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.main_id]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_MODE_LOCAL_SIZE
					invoke _v2_write_word
					pv1 = mem64[stack + frame.ir_ptr]
					a0 = ctx
					a1:32 = mem32[pv1 + shir.ShaderIr2.local_x]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[pv1 + shir.ShaderIr2.local_y]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[pv1 + shir.ShaderIr2.local_z]
					invoke _v2_write_word
				elseif pv0:32 == shir.SH_STAGE_FRAGMENT then
					a0 = ctx
					a1:32 = spv.OP_EXECUTION_MODE
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.main_id]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_MODE_ORIGIN_UPPER_LEFT
					invoke _v2_write_word
				end

				// ---- 7. Annotations (OpDecorate / OpMemberDecorate) ----
				pv0:32 = mem32[ctx + SpvCtx2.stage]
				if pv0:32 == shir.SH_STAGE_COMPUTE then
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_V_LOCAL_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_BUILTIN
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_BUILTIN_LOCAL_ID
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_V_WG_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_BUILTIN
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_BUILTIN_WG_ID
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_V_GLOBAL_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_BUILTIN
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_BUILTIN_GLOBAL_ID
					invoke _v2_write_word
				elseif pv0:32 == shir.SH_STAGE_VERTEX then
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_GL_PERV
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_BLOCK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.OP_MEMBER_DECORATE
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_GL_PERV
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_BUILTIN
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_BUILTIN_POSITION
					invoke _v2_write_word
					pv1:32 = mem32[ctx + SpvCtx2.gfx_in]
					pv2:32 = 0
					while pv2:32 <u 3 do
						t0:32 = pv1:32
						t0:32 &= 1
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_DECORATE
							a2:32 = 4
							invoke _v2_hdr
							a0 = ctx
							a1:32 = ID_V_IN_POS
							a1:32 += pv2:32
							invoke _v2_write_word
							a0 = ctx
							a1:32 = spv.SPV_DEC_LOCATION
							invoke _v2_write_word
							a0 = ctx
							a1:32 = pv2:32
							invoke _v2_write_word
						end
						pv1:32 >>= 1
						pv2:32 += 1
					end
					t0:32 = mem32[ctx + SpvCtx2.gfx_in]
					t0:32 &= 8
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_V_INSTANCE_ID
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BUILTIN
						invoke _v2_write_word
						a0 = ctx
						a1:32 = SPV_BUILTIN_INSTANCE_INDEX
						invoke _v2_write_word
					end
				else
					// Fragment MRT Locations (unbounded!)
					pv1:32 = mem32[ctx + SpvCtx2.num_mrts]
					if pv1:32 == 0 then
						pv1:32 = 1
					end
					pv2:32 = 0
					while pv2:32 <u pv1:32 do
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx2.mrt_var_base]
						a1:32 += pv2:32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_LOCATION
						invoke _v2_write_word
						a0 = ctx
						a1:32 = pv2:32
						invoke _v2_write_word
						pv2:32 += 1
					end
					pv1:32 = mem32[ctx + SpvCtx2.gfx_in]
					pv2:32 = 0
					while pv2:32 <u pv1:32 do
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_V_VAR0
						a1:32 += pv2:32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_LOCATION
						invoke _v2_write_word
						a0 = ctx
						a1:32 = pv2:32
						invoke _v2_write_word
						pv2:32 += 1
					end
					t0:32 = mem32[stack + frame.flg]
					t0:32 &= V2_FLG_PRIM_ID
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_DEC_BUILTIN
						invoke _v2_write_word
						a0 = ctx
						a1:32 = SPV_BUILTIN_PRIMITIVE_ID
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.OP_DECORATE
						a2:32 = 3
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke _v2_write_word
						a0 = ctx
						a1:32 = SPV_DEC_FLAT
						invoke _v2_write_word
					end
				end

				// NonUniform decorations for all divergent bindless SSA IDs
				pv1:32 = mem32[ctx + SpvCtx2.nonunif_cnt]
				pv2:32 = 0
				while pv2:32 <u pv1:32 do
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.nonunif_base]
					a1:32 += pv2:32
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, SPV_DEC_NON_UNIFORM
					invoke _v2_write_word
					pv2:32 += 1
				end

				// SSBO block & ArrayStride decorations (needed if bindless or num_bufs > 0 or num_unifs > 0)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				t1:32 = mem32[ctx + SpvCtx2.num_unifs]
				t0:32 |= nb:32
				t0:32 |= t1:32
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_RTARR
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_ARRAY_STRIDE
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 4
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_SSBO_BLK
					invoke _v2_write_word
					a0 = ctx
					t0:32 = mem32[stack + frame.flg]
					t0:32 &= V2_FLG_BINDLESS
					if t0:32 ~= 0 then
						a1:32 = spv.SPV_DEC_BLOCK
					else
						a1:32 = SPV_DEC_BUFFER_BLOCK
					end
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_MEMBER_DECORATE
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_SSBO_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_OFFSET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
				end

				// Bindless heap Set 0 Binding 0/1/2 decorations
				t0:32 = 0
				mem32[stack + frame.bbase] = t0:32
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				if t0:32 ~= 0 then
					// Binding 0: Storage buffer heap
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_BUFS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_DESC_SET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_BUFS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_BINDING
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					// Binding 1: Texture2D heap
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_TEXS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_DESC_SET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_TEXS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_BINDING
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 1
					invoke _v2_write_word
					// Binding 2: Sampler heap
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_SAMPS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_DESC_SET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_SAMPS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_BINDING
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 2
					invoke _v2_write_word
					t0:32 = 3
					mem32[stack + frame.bbase] = t0:32
				end

				// Bound storage buffer decorations (unbounded!)
				pv0:32 = 0
				while pv0:32 <u nb:32 do
					pv1:32 = mem32[ctx + SpvCtx2.buf_var_base]
					pv1:32 += pv0:32
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_DESC_SET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_BINDING
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.bbase]
					a1:32 += pv0:32
					invoke _v2_write_word
					pv0:32 += 1
				end
				t0:32 = mem32[stack + frame.bbase]
				t0:32 += nb:32
				mem32[stack + frame.bbase] = t0:32

				// Bound texture decorations (unbounded!)
				pv2:32 = mem32[ctx + SpvCtx2.num_texs]
				pv0:32 = 0
				while pv0:32 <u pv2:32 do
					pv1:32 = mem32[ctx + SpvCtx2.tex_var_base]
					pv1:32 += pv0:32
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_DESC_SET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_BINDING
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.bbase]
					a1:32 += pv0:32
					invoke _v2_write_word
					pv0:32 += 1
				end
				t0:32 = mem32[stack + frame.bbase]
				t0:32 += pv2:32
				mem32[stack + frame.bbase] = t0:32

				// Unbounded uniform buffer decorations (if num_unifs > 0)
				t0:32 = mem32[ctx + SpvCtx2.num_unifs]
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_UNIF_SSBO
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_DESC_SET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_V_UNIF_SSBO
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_BINDING
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.bbase]
					invoke _v2_write_word
				end

				// PushConstant block decorations (if V2_FLG_PC)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_PC
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_U32_16
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_DEC_ARRAY_STRIDE
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 4
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_PC_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_BLOCK
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_MEMBER_DECORATE
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_PC_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_OFFSET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
				end

				// BDA block decorations (if V2_FLG_BDA)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BDA
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_DECORATE
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_BDA_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_BLOCK
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_MEMBER_DECORATE
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_BDA_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_DEC_OFFSET
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
				end

				// ---- 8. Types, Constants & Global Variables ----
				a0 = ctx
				a1:32 = spv.OP_TYPE_VOID
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_VOID
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_TYPE_FUNCTION
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FN
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_VOID
				invoke _v2_write_word

				a0 = ctx
				a1:32 = OP_TYPE_BOOL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_BOOL
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_TYPE_INT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_TYPE_INT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_S32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 1
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_TYPE_FLOAT
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 32
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_TYPE_VECTOR
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_UVEC3
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 3
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_TYPE_POINTER
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_IN_UV3
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.SPV_SC_INPUT
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_UVEC3
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_TYPE_POINTER
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_FN_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.SPV_SC_FUNCTION
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word

				// Built-in constants %20=16, %21=0, %22=2, %23=31, %24=1.0f
				a0 = ctx
				a1:32 = spv.OP_CONSTANT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_16
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 16
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_CONSTANT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_CONSTANT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_2
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 2
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_CONSTANT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_31
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 31
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_CONSTANT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_F1
				invoke _v2_write_word
				a0 = ctx
				movi @a1:32, 0x3f800000
				invoke _v2_write_word

				// SSBO types (if bindless or num_bufs > 0 or num_unifs > 0)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				t1:32 = mem32[ctx + SpvCtx2.num_unifs]
				t0:32 |= nb:32
				t0:32 |= t1:32
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = OP_TYPE_RUNTIME_ARRAY
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_RTARR
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_STRUCT
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_SSBO_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_RTARR
					invoke _v2_write_word

					pv1:32 = spv.SPV_SC_UNIFORM
					t0:32 = mem32[stack + frame.flg]
					t0:32 &= V2_FLG_BINDLESS
					if t0:32 ~= 0 then
						pv1:32 = SPV_SC_STORAGE_BUFFER
					end
					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_SSBO_BLK
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word
				end

				// PushConstant types (if V2_FLG_PC)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_PC
				if t0:32 ~= 0 then
					pv0:32 = mem32[ctx + SpvCtx2.pc_words]
					if pv0:32 <u 16 then
						pv0:32 = 16
					end
					a0 = ctx
					a1:32 = spv.OP_CONSTANT
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_C_UNIF_LEN
					invoke _v2_write_word
					a0 = ctx
					a1:32 = pv0:32
					invoke _v2_write_word

					a0 = ctx
					a1:32 = OP_TYPE_ARRAY
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_U32_16
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_C_UNIF_LEN
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_STRUCT
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_PC_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32_16
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_PC_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_PUSH_CONSTANT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_PC_BLK
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_PC_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_PUSH_CONSTANT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word
				end

				// Vec4 / Vec2 / Image / Sampler types
				pv0:32 = mem32[ctx + SpvCtx2.stage]
				t0:32 = mem32[stack + frame.flg]
				movi @t1:32, V2_FLG_BINDLESS | V2_FLG_PACK4X8
				t0:32 &= t1:32
				t1:32 = mem32[ctx + SpvCtx2.num_texs]
				t0:32 |= pv0:32
				t0:32 |= t1:32
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_TYPE_VECTOR
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_F32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 4
					invoke _v2_write_word
				end

				t0:32 = mem32[stack + frame.flg]
				movi @t1:32, V2_FLG_BINDLESS | V2_FLG_F16
				t0:32 &= t1:32
				t1:32 = mem32[ctx + SpvCtx2.num_texs]
				t0:32 |= t1:32
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_TYPE_VECTOR
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_FVEC2
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_F32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 2
					invoke _v2_write_word
				end

				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				t1:32 = mem32[ctx + SpvCtx2.num_texs]
				t0:32 |= t1:32
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = OP_TYPE_IMAGE
					a2:32 = 9
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_IMG2D
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_F32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 1
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 1
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word

					a0 = ctx
					a1:32 = OP_TYPE_SAMPLED_IMAGE
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_SAMPIMG
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_IMG2D
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_UC_SIMG
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_SAMPIMG
					invoke _v2_write_word
				end

				// Bindless RuntimeArray Heap types (if V2_FLG_BINDLESS)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				if t0:32 ~= 0 then
					// StorageBuffer heap
					a0 = ctx
					a1:32 = OP_TYPE_RUNTIME_ARRAY
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_HEAP_BUFS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_SSBO_BLK
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_SB_HBUFS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_SC_STORAGE_BUFFER
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_T_HEAP_BUFS
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_SB_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_SC_STORAGE_BUFFER
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word

					// Texture2D heap
					a0 = ctx
					a1:32 = OP_TYPE_RUNTIME_ARRAY
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_HEAP_TEXS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_IMG2D
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_UC_HTEXS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_T_HEAP_TEXS
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_UC_IMG2D
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_IMG2D
					invoke _v2_write_word

					// Sampler heap
					a0 = ctx
					a1:32 = OP_TYPE_SAMPLER
					a2:32 = 2
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_SAMPLER
					invoke _v2_write_word

					a0 = ctx
					a1:32 = OP_TYPE_RUNTIME_ARRAY
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_HEAP_SAMPS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_T_SAMPLER
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_UC_HSAMPS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_T_HEAP_SAMPS
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_UC_SAMP
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_T_SAMPLER
					invoke _v2_write_word
				end

				// BDA types & u64 constant 32 (if V2_FLG_BDA)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BDA
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_TYPE_INT
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_U64
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 64
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_STRUCT
					a2:32 = 3
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_BDA_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_PSB_BLK
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, SPV_SC_PHYS_STORAGE_BUF
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_T_BDA_BLK
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_PSB_U32
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, SPV_SC_PHYS_STORAGE_BUF
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_CONSTANT
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_U64
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_C_U64_32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 0
					invoke _v2_write_word
				end

				// Graphics pointer types (if stage != COMPUTE)
				pv0:32 = mem32[ctx + SpvCtx2.stage]
				if pv0:32 ~= shir.SH_STAGE_COMPUTE then
					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_OUT_FV4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_OUTPUT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_IN_FV4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_INPUT
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke _v2_write_word

					if pv0:32 == shir.SH_STAGE_VERTEX then
						a0 = ctx
						a1:32 = spv.OP_TYPE_STRUCT
						a2:32 = 3
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_T_GL_PERV
						invoke _v2_write_word
						a0 = ctx
						a1:32 = ID_T_FVEC4
						invoke _v2_write_word

						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_PTR_OUT_GLP
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_OUTPUT
						invoke _v2_write_word
						a0 = ctx
						a1:32 = ID_T_GL_PERV
						invoke _v2_write_word

						t0:32 = mem32[ctx + SpvCtx2.gfx_in]
						t0:32 &= 8
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_TYPE_POINTER
							a2:32 = 4
							invoke _v2_hdr
							a0 = ctx
							a1:32 = ID_VS_PTR_IN_U32
							invoke _v2_write_word
							a0 = ctx
							a1:32 = spv.SPV_SC_INPUT
							invoke _v2_write_word
							a0 = ctx
							a1:32 = ID_T_U32
							invoke _v2_write_word
						end
					else
						// Fragment optional Input u32 (PrimID) + Output u32 (R32U MRT)
						a0 = ctx
						a1:32 = spv.OP_TYPE_POINTER
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_PTR_OUT_U32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_OUTPUT
						invoke _v2_write_word
						a0 = ctx
						a1:32 = ID_T_U32
						invoke _v2_write_word
						t0:32 = mem32[stack + frame.flg]
						t0:32 &= V2_FLG_PRIM_ID
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_TYPE_POINTER
							a2:32 = 4
							invoke _v2_hdr
							a0 = ctx
							a1:32 = ID_PTR_IN_U32
							invoke _v2_write_word
							a0 = ctx
							a1:32 = spv.SPV_SC_INPUT
							invoke _v2_write_word
							a0 = ctx
							a1:32 = ID_T_U32
							invoke _v2_write_word
						end
					end
				end

				// Emit Pass-0 deduplicated constants at V2_ID_CONST_BASE..
				pv1:32 = mem32[ctx + SpvCtx2.num_consts]
				if pv1:32 == 0 then
					t0 = 1
					mem64[ctx + SpvCtx2.const_off] = t0
				else
					t0:32 = mem32[ctx + SpvCtx2.err]
					if t0:32 == 0 then
						a0 = pv1
						a0 <<= 2
						a1 = mem64[ctx + SpvCtx2.out_words]
						a0 += a1
						a0 += 16
						a2 = mem64[ctx + SpvCtx2.out_cap]
						if a0 >u a2 then
							t0:32 = 1
							mem32[ctx + SpvCtx2.err] = t0:32
						else
							pv2 = a2
							t0 = pv1
							t0 <<= 1
							pv2 -= t0
							pv2 <<= 2
							t0 = mem64[ctx + SpvCtx2.out_buf]
							pv2 += t0
							a0 = pv2
							t0 = pv1
							t0 -= 1
							t0 <<= 3
							a1 = pv2
							a1 += t0
							while a0 <u a1 do
								t0:32 = mem32[a0 + 0]
								t1:32 = mem32[a1 + 0]
								mem32[a0 + 0] = t1:32
								mem32[a1 + 0] = t0:32
								t0:32 = mem32[a0 + 4]
								t1:32 = mem32[a1 + 4]
								mem32[a0 + 4] = t1:32
								mem32[a1 + 4] = t0:32
								a0 += 8
								a1 -= 8
							end
							t0 = mem64[ctx + SpvCtx2.out_words]
							mem64[ctx + SpvCtx2.const_off] = t0
							pv0:32 = 0
							while pv0:32 <u pv1:32 do
								a0 = ctx
								a1:32 = spv.OP_CONSTANT
								a2:32 = 4
								invoke _v2_hdr
								a0 = ctx
								a1:32 = mem32[pv2 + 4]
								invoke _v2_write_word
								a0 = ctx
								a1:32 = pv0:32
								a1:32 += V2_ID_CONST_BASE
								invoke _v2_write_word
								a0 = ctx
								a1:32 = mem32[pv2 + 0]
								invoke _v2_write_word
								pv2 += 8
								pv0:32 += 1
							end
						end
					end
				end

				// Workgroup shared memory (if shared_w > 0)
				t0:32 = mem32[ctx + SpvCtx2.shared_w]
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = t0:32
					a2:32 = ID_T_U32
					invoke _v2_intern_const
					pv1:32 = res:32
					a0 = ctx
					a1:32 = OP_TYPE_ARRAY
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_SH_ARR
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_WG_ARR
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_SC_WORKGROUP
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_SH_ARR
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_TYPE_POINTER
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_WG_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_SC_WORKGROUP
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_WG_ARR
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_SHARED
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_SC_WORKGROUP
					invoke _v2_write_word
				end

				// Stage global interface OpVariables
				pv0:32 = mem32[ctx + SpvCtx2.stage]
				if pv0:32 == shir.SH_STAGE_COMPUTE then
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_IN_UV3
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_LOCAL_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_INPUT
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_IN_UV3
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_WG_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_INPUT
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_IN_UV3
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_GLOBAL_ID
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_INPUT
					invoke _v2_write_word
				elseif pv0:32 == shir.SH_STAGE_VERTEX then
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_OUT_GLP
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_GL_PERV
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_OUTPUT
					invoke _v2_write_word
					pv1:32 = mem32[ctx + SpvCtx2.gfx_in]
					pv2:32 = 0
					while pv2:32 <u 3 do
						t0:32 = pv1:32
						t0:32 &= 1
						if t0:32 ~= 0 then
							a0 = ctx
							a1:32 = spv.OP_VARIABLE
							a2:32 = 4
							invoke _v2_hdr
							a0 = ctx
							a1:32 = ID_PTR_IN_FV4
							invoke _v2_write_word
							a0 = ctx
							a1:32 = ID_V_IN_POS
							a1:32 += pv2:32
							invoke _v2_write_word
							a0 = ctx
							a1:32 = spv.SPV_SC_INPUT
							invoke _v2_write_word
						end
						pv1:32 >>= 1
						pv2:32 += 1
					end
					t0:32 = mem32[ctx + SpvCtx2.gfx_in]
					t0:32 &= 8
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_VS_PTR_IN_U32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = ID_V_INSTANCE_ID
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke _v2_write_word
					end
				else
					// Fragment MRT OpVariables (unbounded!)
					pv1:32 = mem32[ctx + SpvCtx2.num_mrts]
					if pv1:32 == 0 then
						pv1:32 = 1
					end
					pv2:32 = 0
					while pv2:32 <u pv1:32 do
						t0 = shir.SH_MRT_FMT_RGBA_F16
						if pv2:32 <u 16 then
							t0 = mem64[ctx + SpvCtx2.mrt_fmts]
							t1:32 = pv2:32
							while t1:32 ~= 0 do
								t0 >>= 4
								t1:32 -= 1
							end
							t0 &= 0xf
						end
						pv0:32 = ID_PTR_OUT_FV4
						if t0 == shir.SH_MRT_FMT_R32U then
							pv0:32 = ID_PTR_OUT_U32
						end
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = pv0:32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = mem32[ctx + SpvCtx2.mrt_var_base]
						a1:32 += pv2:32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_OUTPUT
						invoke _v2_write_word
						pv2:32 += 1
					end
					pv1:32 = mem32[ctx + SpvCtx2.gfx_in]
					pv2:32 = 0
					while pv2:32 <u pv1:32 do
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_FV4
						invoke _v2_write_word
						a0 = ctx
						a1:32 = ID_V_VAR0
						a1:32 += pv2:32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke _v2_write_word
						pv2:32 += 1
					end
					t0:32 = mem32[stack + frame.flg]
					t0:32 &= V2_FLG_PRIM_ID
					if t0:32 ~= 0 then
						a0 = ctx
						a1:32 = spv.OP_VARIABLE
						a2:32 = 4
						invoke _v2_hdr
						a0 = ctx
						a1:32 = ID_PTR_IN_U32
						invoke _v2_write_word
						a0 = ctx
						a1:32 = ID_V_PRIM_ID
						invoke _v2_write_word
						a0 = ctx
						a1:32 = spv.SPV_SC_INPUT
						invoke _v2_write_word
					end
				end

				// Bindless Heap OpVariables (Set 0 Binding 0/1/2)
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_SB_HBUFS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_BUFS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_SC_STORAGE_BUFFER
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_UC_HTEXS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_TEXS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word

					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_PTR_UC_HSAMPS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_V_HEAP_SAMPS
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word
				end

				// PushConstant OpVariable
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_PC
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_PC_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_PC
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_PUSH_CONSTANT
					invoke _v2_write_word
				end

				// Bound storage buffer OpVariables (unbounded)
				pv1:32 = spv.SPV_SC_UNIFORM
				t0:32 = mem32[stack + frame.flg]
				t0:32 &= V2_FLG_BINDLESS
				if t0:32 ~= 0 then
					pv1:32 = SPV_SC_STORAGE_BUFFER
				end
				pv0:32 = 0
				while pv0:32 <u nb:32 do
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.buf_var_base]
					a1:32 += pv0:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
					pv0:32 += 1
				end

				// Bound texture OpVariables (unbounded)
				pv2:32 = mem32[ctx + SpvCtx2.num_texs]
				pv0:32 = 0
				while pv0:32 <u pv2:32 do
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_UC_SIMG
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.tex_var_base]
					a1:32 += pv0:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_UNIFORM_CONSTANT
					invoke _v2_write_word
					pv0:32 += 1
				end

				// Unbounded uniform SSBO OpVariable (if num_unifs > 0)
				t0:32 = mem32[ctx + SpvCtx2.num_unifs]
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_UNI_BLK
					invoke _v2_write_word
					a0 = ctx
					a1:32 = V2_ID_V_UNIF_SSBO
					invoke _v2_write_word
					a0 = ctx
					a1:32 = pv1:32
					invoke _v2_write_word
				end
			end
			ret
		end

	align 4
	// lower_v2(arg0=const ShaderLowerDesc*) -> ret0=code_bytes (>0) / neg err (-1 invalid, -2 overflow/scratch)
	lower_v2:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: SpvCtx2, cfstk: SpvCfEntry[32], ir_ptr: u64, art_ptr: u64, ops_cnt: u64, src1: u32, imm: u32, op_flg: u32, t0: u32, t1: u32, t2: u32, t3: u32, t4: u32), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				let ctx @ abi.s0, ops @ abi.s1, op_idx @ abi.s2, dst @ abi.s3, src0 @ abi.s4

				if a0 == 0 then
					res = -1
					goto .v2_done
				end
				a1 = mem64[a0 + shir.ShaderLowerDesc.ir_ptr]
				a2 = mem64[a0 + shir.ShaderLowerDesc.out_buf]
				a3 = mem64[a0 + shir.ShaderLowerDesc.out_cap]
				t0 = mem64[a0 + shir.ShaderLowerDesc.artifact]
				if a1 == 0 then
					res = -1
					goto .v2_done
				end
				if a2 == 0 then
					res = -1
					goto .v2_done
				end
				a3 >>= 2                        // out_cap in u32 words
				if a3 <u 64 then
					res = -2
					goto .v2_done
				end

				// Validate SHIR_V2_MAGIC ("SIR2")
				t1:32 = mem32[a1 + shir.ShaderIr2.magic]
				movi @dst:32, shir.SHIR_V2_MAGIC
				if t1:32 ~= dst:32 then
					res = -1
					goto .v2_done
				end

				t1:32 = mem16[a1 + shir.ShaderIr2.stage]
				if t1:32 >=u shir.SH_STAGE_COUNT then
					res = -1
					goto .v2_done
				end

				ops = mem64[a1 + shir.ShaderIr2.ops]
				dst = mem64[a1 + shir.ShaderIr2.count]
				if ops == 0 then
					res = -1
					goto .v2_done
				end
				if dst == 0 then
					res = -1
					goto .v2_done
				end

				mem64[stack + frame.ir_ptr] = a1
				mem64[stack + frame.art_ptr] = t0
				mem64[stack + frame.ops_cnt] = dst
				addr_stack @ctx, frame.ctx

				// Initialize SpvCtx2
				mem64[ctx + SpvCtx2.out_buf] = a2
				mem64[ctx + SpvCtx2.out_cap] = a3
				t0 = 0
				mem64[ctx + SpvCtx2.out_words] = t0
				mem64[ctx + SpvCtx2.const_off] = t0
				mem32[ctx + SpvCtx2.cf_depth] = t0:32
				mem32[ctx + SpvCtx2.max_cf] = t0:32
				mem32[ctx + SpvCtx2.num_consts] = t0:32
				mem32[ctx + SpvCtx2.gfx_in] = t0:32
				mem32[ctx + SpvCtx2.gfx_out] = t0:32
				mem32[ctx + SpvCtx2.nonunif_cnt] = t0:32
				mem32[ctx + SpvCtx2.cas_tmp_id] = t0:32
				mem32[ctx + SpvCtx2.err] = t0:32

				mem32[ctx + SpvCtx2.stage] = t1:32
				t0:32 = mem32[a1 + shir.ShaderIr2.max_vreg]
				mem32[ctx + SpvCtx2.max_vreg] = t0:32
				t0:32 = mem32[a1 + shir.ShaderIr2.num_bufs]
				mem32[ctx + SpvCtx2.num_bufs] = t0:32
				t0:32 = mem32[a1 + shir.ShaderIr2.num_unifs]
				mem32[ctx + SpvCtx2.num_unifs] = t0:32
				t0:32 = mem32[a1 + shir.ShaderIr2.num_texs]
				mem32[ctx + SpvCtx2.num_texs] = t0:32
				t0:32 = mem32[a1 + shir.ShaderIr2.num_mrts]
				mem32[ctx + SpvCtx2.num_mrts] = t0:32
				t0 = mem64[a1 + shir.ShaderIr2.mrt_fmts]
				mem64[ctx + SpvCtx2.mrt_fmts] = t0
				t0:32 = mem32[a1 + shir.ShaderIr2.shared_bytes]
				t0:32 += 3
				t0:32 >>= 2
				mem32[ctx + SpvCtx2.shared_w] = t0:32
				t0:32 = mem32[a1 + shir.ShaderIr2.push_const_bytes]
				t0:32 += 3
				t0:32 >>= 2
				mem32[ctx + SpvCtx2.pc_words] = t0:32
				t1:32 = 0
				if t0:32 ~= 0 then
					t1:32 |= V2_FLG_PC
				end
				t0:32 = mem16[a1 + shir.ShaderIr2.flags]
				t0:32 &= shir.SHIR_FLG_BINDLESS
				if t0:32 ~= 0 then
					t1:32 |= V2_FLG_BINDLESS
				end
				mem32[ctx + SpvCtx2.flags] = t1:32

				// Setup unbounded CF stack (local stack if cf_max_depth <= 32, else desc.scratch)
				t0:32 = mem32[a1 + shir.ShaderIr2.cf_max_depth]
				if t0:32 <=u 32 then
					addr_stack @t1, frame.cfstk
					mem64[ctx + SpvCtx2.cf_stack] = t1
					t0:32 = 32
					mem32[ctx + SpvCtx2.cf_cap] = t0:32
				else
					a2 = mem64[a0 + shir.ShaderLowerDesc.scratch]
					a3 = mem64[a0 + shir.ShaderLowerDesc.scratch_bytes]
					if a2 == 0 then
						res = -2
						goto .v2_done
					end
					a3 >>= 5                    // capacity in 32-byte SpvCfEntry units
					if a3 <u t0 then
						res = -2
						goto .v2_done
					end
					mem64[ctx + SpvCtx2.cf_stack] = a2
					mem32[ctx + SpvCtx2.cf_cap] = a3:32
				end

				// Pass 0: scan ops, intern constants, count NonUniform IDs
				a0 = ctx
				a1 = mem64[stack + frame.ir_ptr]
				invoke _v2_pass0
				if res == 0 then
					res = -1
					goto .v2_done
				end

				// Assign contiguous unbounded SSA ID ranges
				t0:32 = mem32[ctx + SpvCtx2.num_consts]
				t0:32 += V2_ID_CONST_BASE
				mem32[ctx + SpvCtx2.buf_var_base] = t0:32
				t1:32 = mem32[ctx + SpvCtx2.num_bufs]
				t0:32 += t1:32
				mem32[ctx + SpvCtx2.tex_var_base] = t0:32
				t1:32 = mem32[ctx + SpvCtx2.num_texs]
				t0:32 += t1:32
				mem32[ctx + SpvCtx2.mrt_var_base] = t0:32
				t1:32 = mem32[ctx + SpvCtx2.stage]
				if t1:32 == shir.SH_STAGE_FRAGMENT then
					t1:32 = mem32[ctx + SpvCtx2.num_mrts]
					if t1:32 == 0 then
						t1:32 = 1
					end
					t0:32 += t1:32
				end
				mem32[ctx + SpvCtx2.nonunif_base] = t0:32
				mem32[ctx + SpvCtx2.nonunif_cur] = t0:32
				t1:32 = mem32[ctx + SpvCtx2.nonunif_cnt]
				t0:32 += t1:32
				mem32[ctx + SpvCtx2.main_id] = t0:32
				t0:32 += 1
				mem32[ctx + SpvCtx2.entry_lbl] = t0:32
				t0:32 += 1
				mem32[ctx + SpvCtx2.vreg_base] = t0:32
				t1:32 = mem32[ctx + SpvCtx2.max_vreg]
				t0:32 += t1:32
				t0:32 += 1
				mem32[ctx + SpvCtx2.next_id] = t0:32

				// Emit SPIR-V preamble
				a0 = ctx
				a1 = mem64[stack + frame.ir_ptr]
				invoke _v2_emit_preamble

				// ---- Entry Point Function + Unbounded v0..v_max Variables ----
				a0 = ctx
				a1:32 = spv.OP_FUNCTION
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_VOID
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.main_id]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.SPV_FC_NONE
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_FN
				invoke _v2_write_word

				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.entry_lbl]
				invoke _v2_write_word

				dst:32 = mem32[ctx + SpvCtx2.max_vreg]
				src0:32 = mem32[ctx + SpvCtx2.vreg_base]
				op_idx:32 = 0
				while op_idx:32 <=u dst:32 do
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_FN_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = src0:32
					a1:32 += op_idx:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_FUNCTION
					invoke _v2_write_word
					op_idx:32 += 1
				end

				t0:32 = mem32[ctx + SpvCtx2.flags]
				t0:32 &= V2_FLG_ATOM_F32
				if t0:32 ~= 0 then
					a0 = ctx
					invoke _v2_new_id
					mem32[ctx + SpvCtx2.cas_tmp_id] = res:32
					a0 = ctx
					a1:32 = spv.OP_VARIABLE
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_FN_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[ctx + SpvCtx2.cas_tmp_id]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = spv.SPV_SC_FUNCTION
					invoke _v2_write_word
				end

				op_idx:32 = 0
				while op_idx:32 <=u dst:32 do
					a0 = ctx
					a1:32 = op_idx:32
					a2:32 = ID_C_0
					invoke _v2_store_vreg
					op_idx:32 += 1
				end

				// ---- Pass 1: Lower ShaderIrOp2 (0..90) ----
				op_idx = 0
				.v2_op_lp:
				t0:32 = mem32[ctx + SpvCtx2.err]
				if t0:32 ~= 0 then
					res = -2
					goto .v2_done
				end
				t0 = mem64[stack + frame.ops_cnt]
				if op_idx >=u t0 then
					res = -1
					goto .v2_done
				end
				t0 = op_idx
				t0 <<= 4
				t1 = op_idx
				t1 <<= 2
				t0 += t1
				t0 += ops
				a1:32 = mem16[t0 + shir.ShaderIrOp2.op]
				a2:32 = mem16[t0 + shir.ShaderIrOp2.flags]
				dst:32 = mem32[t0 + shir.ShaderIrOp2.dst]
				src0:32 = mem32[t0 + shir.ShaderIrOp2.src0]
				a3:32 = mem32[t0 + shir.ShaderIrOp2.src1]
				t1:32 = mem32[t0 + shir.ShaderIrOp2.imm32]
				mem32[stack + frame.op_flg] = a2:32
				mem32[stack + frame.src1] = a3:32
				mem32[stack + frame.imm] = t1:32

				match a1
					when shir.SH_OP_END goto .v2_op_end
					when shir.SH_OP_SHARED_BYTES, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID goto .v2_op_nx
					when shir.SH_OP_MOV_IMM goto .v2_mov_imm
					when shir.SH_OP_MOV_REG goto .v2_mov_reg
					when shir.SH_OP_MOV_UNIFORM goto .v2_mov_unif
					when shir.SH_OP_MOV_SYS goto .v2_mov_sys
					when shir.SH_OP_ADD_U32 goto .v2_add
					when shir.SH_OP_SUB_U32 goto .v2_sub
					when shir.SH_OP_MUL_U32 goto .v2_mul
					when shir.SH_OP_AND_U32 goto .v2_and
					when shir.SH_OP_OR_U32 goto .v2_or
					when shir.SH_OP_XOR_U32 goto .v2_xor
					when shir.SH_OP_SHL_U32_IMM goto .v2_shl_imm
					when shir.SH_OP_SHR_U32_IMM goto .v2_shr_imm
					when shir.SH_OP_ADD_U32_IMM goto .v2_add_imm
					when shir.SH_OP_AND_U32_IMM goto .v2_and_imm
					when shir.SH_OP_OR_U32_IMM goto .v2_or_imm
					when shir.SH_OP_STORE_U32 goto .v2_store
					when shir.SH_OP_LOAD_U32 goto .v2_load
					when shir.SH_OP_FADD goto .v2_fadd
					when shir.SH_OP_FSUB goto .v2_fsub
					when shir.SH_OP_FMUL goto .v2_fmul
					when shir.SH_OP_FMIN goto .v2_fmin
					when shir.SH_OP_FMAX goto .v2_fmax
					when shir.SH_OP_FMA goto .v2_fma
					when shir.SH_OP_FNEG goto .v2_fneg
					when shir.SH_OP_FABS goto .v2_fabs
					when shir.SH_OP_FRCP goto .v2_frcp
					when shir.SH_OP_FRSQ goto .v2_frsq
					when shir.SH_OP_FSQRT goto .v2_fsqrt
					when shir.SH_OP_FFLOOR goto .v2_ffloor
					when shir.SH_OP_U32_TO_F32 goto .v2_u2f
					when shir.SH_OP_F32_TO_U32 goto .v2_f2u
					when shir.SH_OP_S32_TO_F32 goto .v2_s2f
					when shir.SH_OP_F32_TO_S32 goto .v2_f2s
					when shir.SH_OP_IF goto .v2_if
					when shir.SH_OP_ELSE goto .v2_else
					when shir.SH_OP_ENDIF goto .v2_endif
					when shir.SH_OP_WHILE_BEGIN goto .v2_wbegin
					when shir.SH_OP_WHILE_COND goto .v2_wcond
					when shir.SH_OP_WHILE_END goto .v2_wend
					when shir.SH_OP_LOAD_SHARED_U32 goto .v2_ld_sh
					when shir.SH_OP_STORE_SHARED_U32 goto .v2_st_sh
					when shir.SH_OP_BARRIER goto .v2_bar
					when shir.SH_OP_ATOMIC_ADD_U32 goto .v2_atom
					when shir.SH_OP_BARY_F goto .v2_bary
					when shir.SH_OP_SAMPLE_TEX2D goto .v2_tex2d
					when shir.SH_OP_FSIN goto .v2_fsin
					when shir.SH_OP_FCOS goto .v2_fcos
					when shir.SH_OP_FEXP2 goto .v2_fexp2
					when shir.SH_OP_FLOG2 goto .v2_flog2
					when shir.SH_OP_FFRACT goto .v2_ffract
					when shir.SH_OP_SELECT goto .v2_select
					when shir.SH_OP_F16_LO_TO_F32 goto .v2_f16_lo
					when shir.SH_OP_F16_HI_TO_F32 goto .v2_f16_hi
					when shir.SH_OP_PACK_F16 goto .v2_pack_f16
					when shir.SH_OP_DDX goto .v2_ddx
					when shir.SH_OP_DDY goto .v2_ddy
					when shir.SH_OP_CMP goto .v2_cmp
					when shir.SH_OP_FADD_IMM goto .v2_fadd_imm
					when shir.SH_OP_FSUB_IMM goto .v2_fsub_imm
					when shir.SH_OP_FMUL_IMM goto .v2_fmul_imm
					when shir.SH_OP_FMIN_IMM goto .v2_fmin_imm
					when shir.SH_OP_FMAX_IMM goto .v2_fmax_imm
					when shir.SH_OP_FRSUB_IMM goto .v2_frsub_imm
					when shir.SH_OP_FMAMK goto .v2_fmamk
					when shir.SH_OP_FMAAK goto .v2_fmaak
					when shir.SH_OP_FNMA goto .v2_fnma
					when shir.SH_OP_FSIN_TURN goto .v2_fsin_turn
					when shir.SH_OP_FCOS_TURN goto .v2_fcos_turn
					when shir.SH_OP_ATOMIC_ADD_F32 goto .v2_atom_f32
					when shir.SH_OP_ATOMIC_CAS_U32 goto .v2_atom_cas
					when shir.SH_OP_BFE_U32 goto .v2_bfe_u32
					when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .v2_unpack_u4x8
					when shir.SH_OP_PACK_UNORM4X8_F32 goto .v2_pack_u4x8
					when shir.SH_OP_FSAT goto .v2_fsat
					when shir.SH_OP_SHR_S32_IMM goto .v2_shr_s32_imm
					when shir.SH_OP_MIN_U32 goto .v2_min_u32
					when shir.SH_OP_MAX_U32 goto .v2_max_u32
					when shir.SH_OP_MIN_S32 goto .v2_min_s32
					when shir.SH_OP_MAX_S32 goto .v2_max_s32
					when shir.SH_OP_LOAD_PC_U32 goto .v2_load_pc
					when shir.SH_OP_LOAD_BINDLESS_U32 goto .v2_load_bindless
					when shir.SH_OP_STORE_BINDLESS_U32 goto .v2_store_bindless
					when shir.SH_OP_ATOMIC_BINDLESS_U32 goto .v2_atom_bindless
					when shir.SH_OP_ATOMIC_CAS_BINDLESS goto .v2_cas_bindless
					when shir.SH_OP_SAMPLE_BINDLESS_2D goto .v2_sample_bindless
					when shir.SH_OP_LOAD_BDA_U32 goto .v2_load_bda
					when shir.SH_OP_STORE_BDA_U32 goto .v2_store_bda
					else
						res = -1
						goto .v2_done
				end

				.v2_mov_imm:
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_mov_reg:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_mov_unif:
				a0 = ctx
				a1:32 = src0:32
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_UNI_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = V2_ID_V_UNIF_SSBO
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t0]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_mov_sys:
				if src0:32 == shir.SH_SYS_PRIM_ID then
					t0:32 = ID_V_PRIM_ID
					goto .v2_sys_u32
				end
				if src0:32 == shir.SH_SYS_INSTANCE_ID then
					t0:32 = ID_V_INSTANCE_ID
					.v2_sys_u32:
					mem32[stack + frame.t1] = t0:32
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t0]
					invoke _v2_store_vreg
					goto .v2_op_nx
				end
				if src0:32 >=u shir.SH_SYS_IN_POS_X then
					t0:32 = src0:32
					t0:32 -= shir.SH_SYS_IN_POS_X
					t1:32 = t0:32
					t1:32 &= 3
					mem32[stack + frame.t0] = t1:32
					t0:32 >>= 2
					t0:32 += ID_V_IN_POS
					mem32[stack + frame.t1] = t0:32
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t2] = res:32
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke _v2_write_word
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t3] = res:32
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_EXTRACT
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t3]
					invoke _v2_bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					invoke _v2_store_vreg
					goto .v2_op_nx
				end
				t0:32 = ID_V_LOCAL_ID
				t1:32 = src0:32
				if src0:32 >=u 3 then
					t0:32 = ID_V_WG_ID
					t1:32 = src0:32
					t1:32 -= 3
					if src0:32 >=u 6 then
						t0:32 = ID_V_GLOBAL_ID
						t1:32 = src0:32
						t1:32 -= 6
					end
				end
				mem32[stack + frame.t0] = t0:32
				mem32[stack + frame.t1] = t1:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_UVEC3
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_EXTRACT
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_add:
				t0:32 = OP_IADD
				goto .v2_u32_bin
				.v2_sub:
				t0:32 = OP_ISUB
				goto .v2_u32_bin
				.v2_mul:
				t0:32 = OP_IMUL
				goto .v2_u32_bin
				.v2_and:
				t0:32 = OP_BITWISE_AND
				goto .v2_u32_bin
				.v2_or:
				t0:32 = OP_BITWISE_OR
				goto .v2_u32_bin
				.v2_xor:
				t0:32 = OP_BITWISE_XOR
				.v2_u32_bin:
				movi @t1:32, ID_T_U32 << 16
				t0:32 |= t1:32
				mem32[stack + frame.t0] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a3:32 = res:32
				a2:32 = mem32[stack + frame.t1]
				a1:32 = mem32[stack + frame.t0]
				a0 = ctx
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_shl_imm:
				t1:32 = mem32[stack + frame.imm]
				t1:32 &= 31
				mem32[stack + frame.imm] = t1:32
				t0:32 = OP_SHIFT_LEFT_LOGICAL
				goto .v2_u32_imm
				.v2_shr_imm:
				t1:32 = mem32[stack + frame.imm]
				t1:32 &= 31
				mem32[stack + frame.imm] = t1:32
				t0:32 = OP_SHIFT_RIGHT_LOGICAL
				goto .v2_u32_imm
				.v2_add_imm:
				t0:32 = OP_IADD
				goto .v2_u32_imm
				.v2_and_imm:
				t0:32 = OP_BITWISE_AND
				goto .v2_u32_imm
				.v2_or_imm:
				t0:32 = OP_BITWISE_OR
				.v2_u32_imm:
				movi @t1:32, ID_T_U32 << 16
				t0:32 |= t1:32
				mem32[stack + frame.t0] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				a3:32 = res:32
				a2:32 = mem32[stack + frame.t1]
				a1:32 = mem32[stack + frame.t0]
				a0 = ctx
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_store:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_UNI_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.buf_var_base]
				a1:32 += dst:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_STORE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_load:
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_UNI_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.buf_var_base]
				a1:32 += src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t2]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fadd:
				t0:32 = spv.OP_FADD
				goto .v2_f32_bin
				.v2_fsub:
				t0:32 = spv.OP_FSUB
				goto .v2_f32_bin
				.v2_fmul:
				t0:32 = spv.OP_FMUL
				.v2_f32_bin:
				t0:32 |= ID_T_F32 << 16
				mem32[stack + frame.t0] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				a3:32 = res:32
				a2:32 = mem32[stack + frame.t1]
				a1:32 = mem32[stack + frame.t0]
				a0 = ctx
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fmin:
				t0:32 = GLSL_FMIN
				goto .v2_f32_g2
				.v2_fmax:
				t0:32 = spv.GLSL_FMAX
				.v2_f32_g2:
				mem32[stack + frame.t0] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				a3:32 = res:32
				a2:32 = mem32[stack + frame.t1]
				a1:32 = mem32[stack + frame.t0]
				a0 = ctx
				invoke _v2_emit_glsl2
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fma:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 8
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = GLSL_FMA
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fneg:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = OP_FNEGATE
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t1]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_frcp:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				a3:32 = res:32
				a0 = ctx
				movi @a1:32, OP_FDIV | (ID_T_F32 << 16)
				a2:32 = ID_C_F1
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fabs:
				t0:32 = GLSL_FABS
				goto .v2_f32_g1
				.v2_frsq:
				t0:32 = GLSL_INV_SQRT
				goto .v2_f32_g1
				.v2_fsqrt:
				t0:32 = GLSL_SQRT
				goto .v2_f32_g1
				.v2_ffloor:
				t0:32 = GLSL_FLOOR
				goto .v2_f32_g1
				.v2_fsin:
				t0:32 = GLSL_SIN
				goto .v2_f32_g1
				.v2_fcos:
				t0:32 = GLSL_COS
				goto .v2_f32_g1
				.v2_fexp2:
				t0:32 = GLSL_EXP2
				goto .v2_f32_g1
				.v2_flog2:
				t0:32 = GLSL_LOG2
				goto .v2_f32_g1
				.v2_ffract:
				t0:32 = GLSL_FRACT
				.v2_f32_g1:
				mem32[stack + frame.t0] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_emit_glsl1
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_u2f:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = OP_CONVERT_U_TO_F
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t1]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_s2f:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_S32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = OP_CONVERT_S_TO_F
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t1]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_f2u:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = OP_CONVERT_F_TO_U
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t1]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_f2s:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = OP_CONVERT_F_TO_S
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_S32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t1]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_bary:
				t0:32 = src0:32
				t0:32 &= 3
				mem32[stack + frame.t0] = t0:32
				t1:32 = src0:32
				t1:32 >>= 2
				t1:32 += ID_V_VAR0
				mem32[stack + frame.t1] = t1:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FVEC4
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_EXTRACT
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_tex2d:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_CONSTRUCT
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FVEC2
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_SAMPIMG
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.tex_var_base]
				a2:32 = mem32[stack + frame.imm]
				a1:32 += a2:32
				invoke _v2_write_word
				goto .v2_do_sample_rgba

				.v2_fsin_turn:
				t0:32 = GLSL_SIN
				mem32[stack + frame.imm] = t0:32
				goto .v2_trig_turn
				.v2_fcos_turn:
				t0:32 = GLSL_COS
				mem32[stack + frame.imm] = t0:32
				.v2_trig_turn:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				movi @a1:32, 0x40c90fdb
				a2:32 = ID_T_F32
				invoke _v2_intern_const
				a3:32 = res:32
				a0 = ctx
				movi @a1:32, spv.OP_FMUL | (ID_T_F32 << 16)
				a2:32 = mem32[stack + frame.t0]
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_emit_glsl1
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fnma:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t4] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = OP_FNEGATE
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 8
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = GLSL_FMA
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_select:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_load_vreg
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				movi @a1:32, OP_INOT_EQUAL | (ID_T_BOOL << 16)
				a2:32 = mem32[stack + frame.t0]
				a3:32 = ID_C_0
				invoke _v2_emit_binop
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t4] = res:32
				a0 = ctx
				a1:32 = OP_SELECT
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t4]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_f16_lo:
				t0:32 = 0
				mem32[stack + frame.imm] = t0:32
				goto .v2_unpack_f16
				.v2_f16_hi:
				t0:32 = 1
				mem32[stack + frame.imm] = t0:32
				.v2_unpack_f16:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FVEC2
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = GLSL_UNPACK_HALF2X16
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_EXTRACT
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t2]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_pack_f16:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_CONSTRUCT
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FVEC2
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = GLSL_PACK_HALF2X16
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_bfe_u32:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 &= 31
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 >>= 8
				a1:32 &= 31
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = OP_BITFIELD_UEXTRACT
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_unpack_u4x8:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 &= 3
				a1:32 <<= 3
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = 8
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = OP_BITFIELD_UEXTRACT
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = OP_CONVERT_U_TO_F
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				movi @a1:32, 0x3b808081
				a2:32 = ID_T_F32
				invoke _v2_intern_const
				a3:32 = res:32
				a2:32 = mem32[stack + frame.t0]
				a0 = ctx
				movi @a1:32, spv.OP_FMUL | (ID_T_F32 << 16)
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_pack_u4x8:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = src0:32
				a1:32 += 1
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = src0:32
				a1:32 += 2
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = src0:32
				a1:32 += 3
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.imm] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_CONSTRUCT
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FVEC4
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = GLSL_PACK_UNORM4X8
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t0]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fsat:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = 0
				a2:32 = ID_T_F32
				invoke _v2_intern_const
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 8
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = GLSL_FCLAMP
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_F1
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t2]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_shr_s32_imm:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_S32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 &= 31
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				a3:32 = res:32
				a2:32 = mem32[stack + frame.t0]
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_ARITHMETIC | (ID_T_S32 << 16)
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_min_u32:
				t0:32 = GLSL_UMIN
				goto .v2_u32_mm
				.v2_max_u32:
				t0:32 = GLSL_UMAX
				.v2_u32_mm:
				mem32[stack + frame.imm] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t2]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_min_s32:
				t0:32 = GLSL_SMIN
				goto .v2_s32_mm
				.v2_max_s32:
				t0:32 = GLSL_SMAX
				.v2_s32_mm:
				mem32[stack + frame.imm] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_S32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_S32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_S32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t2]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_ddx:
				t0:32 = OP_DPDX
				mem32[stack + frame.imm] = t0:32
				goto .v2_ddxy
				.v2_ddy:
				t0:32 = OP_DPDY
				mem32[stack + frame.imm] = t0:32
				.v2_ddxy:
				t0:32 = mem32[ctx + SpvCtx2.stage]
				if t0:32 ~= shir.SH_STAGE_FRAGMENT then
					res = -4
					goto .v2_done
				end
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t1]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_cmp:
				a0 = ctx
				a1:32 = src0:32
				a2:32 = mem32[stack + frame.src1]
				a3:32 = mem32[stack + frame.imm]
				invoke _v2_emit_cmp
				if res:32 == 0 then
					res = -1
					goto .v2_done
				end
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = 1
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = OP_SELECT
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fadd_imm:
				movi @t0:32, spv.OP_FADD | (ID_T_F32 << 16)
				goto .v2_fimm_bin
				.v2_fsub_imm:
				movi @t0:32, spv.OP_FSUB | (ID_T_F32 << 16)
				goto .v2_fimm_bin
				.v2_fmul_imm:
				movi @t0:32, spv.OP_FMUL | (ID_T_F32 << 16)
				.v2_fimm_bin:
				mem32[stack + frame.src1] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a2:32 = ID_T_F32
				invoke _v2_intern_const
				a3:32 = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				a2:32 = mem32[stack + frame.t0]
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fmin_imm:
				t0:32 = GLSL_FMIN
				goto .v2_fimm_g2
				.v2_fmax_imm:
				t0:32 = spv.GLSL_FMAX
				.v2_fimm_g2:
				mem32[stack + frame.src1] = t0:32
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a2:32 = ID_T_F32
				invoke _v2_intern_const
				a3:32 = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				a2:32 = mem32[stack + frame.t0]
				invoke _v2_emit_glsl2
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_frsub_imm:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a2:32 = ID_T_F32
				invoke _v2_intern_const
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, spv.OP_FSUB | (ID_T_F32 << 16)
				a3:32 = mem32[stack + frame.t0]
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_fmamk:
				t0:32 = 0
				mem32[stack + frame.t4] = t0:32
				goto .v2_fmak
				.v2_fmaak:
				t0:32 = 1
				mem32[stack + frame.t4] = t0:32
				.v2_fmak:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a2:32 = ID_T_F32
				invoke _v2_intern_const
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_EXT_INST
				a2:32 = 8
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_EXT_GLSL
				invoke _v2_write_word
				a0 = ctx
				a1:32 = GLSL_FMA
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				t0:32 = mem32[stack + frame.t4]
				if t0:32 == 0 then
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke _v2_write_word
				else
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
				end
				a0 = ctx
				a1:32 = ID_T_U32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				a1:32 = dst:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				// ---- Unbounded Structured Control Flow ----
				.v2_if:
				t0:32 = mem32[ctx + SpvCtx2.cf_depth]
				t1:32 = mem32[ctx + SpvCtx2.cf_cap]
				if t0:32 >=u t1:32 then
					res = -2
					goto .v2_done
				end
				a0 = ctx
				a1:32 = src0:32
				a2:32 = mem32[stack + frame.src1]
				a3:32 = mem32[stack + frame.imm]
				invoke _v2_emit_cmp
				if res:32 == 0 then
					res = -1
					goto .v2_done
				end
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = OP_SELECTION_MERGE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = OP_BRANCH_CONDITIONAL
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				t1 = mem64[ctx + SpvCtx2.out_words]
				mem32[stack + frame.t2] = t1:32
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a1:32 = mem32[ctx + SpvCtx2.cf_depth]
				a2 = mem64[ctx + SpvCtx2.cf_stack]
				a3 = a1
				a3 <<= 5
				a2 += a3
				t0:32 = 0
				mem32[a2 + SpvCfEntry.kind] = t0:32
				mem32[a2 + SpvCfEntry.has_else] = t0:32
				mem32[a2 + SpvCfEntry.l_b] = t0:32
				t0:32 = mem32[stack + frame.t1]
				mem32[a2 + SpvCfEntry.l_a] = t0:32
				t0:32 = mem32[stack + frame.t3]
				mem32[a2 + SpvCfEntry.l_c] = t0:32
				t0:32 = mem32[stack + frame.t2]
				mem32[a2 + SpvCfEntry.l_d] = t0:32
				a1:32 += 1
				mem32[ctx + SpvCtx2.cf_depth] = a1:32
				t0:32 = mem32[ctx + SpvCtx2.max_cf]
				if a1:32 >u t0:32 then
					mem32[ctx + SpvCtx2.max_cf] = a1:32
				end
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_else:
				a1:32 = mem32[ctx + SpvCtx2.cf_depth]
				if a1:32 == 0 then
					res = -1
					goto .v2_done
				end
				a1:32 -= 1
				a2 = mem64[ctx + SpvCtx2.cf_stack]
				a3 = a1
				a3 <<= 5
				a2 += a3
				t0:32 = mem32[a2 + SpvCfEntry.kind]
				if t0:32 ~= 0 then
					res = -1
					goto .v2_done
				end
				t0:32 = mem32[a2 + SpvCfEntry.has_else]
				if t0:32 ~= 0 then
					res = -1
					goto .v2_done
				end
				t0:32 = 1
				mem32[a2 + SpvCfEntry.has_else] = t0:32
				t0:32 = mem32[a2 + SpvCfEntry.l_c]
				mem32[stack + frame.t1] = t0:32
				t0:32 = mem32[a2 + SpvCfEntry.l_d]
				mem32[stack + frame.t2] = t0:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32
				t0:32 = mem32[ctx + SpvCtx2.err]
				if t0:32 == 0 then
					a0 = mem64[ctx + SpvCtx2.out_buf]
					a1:32 = mem32[stack + frame.t2]
					t0:32 = mem32[stack + frame.t0]
					mem32[a0 + a1 * 4] = t0:32
				end
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_endif:
				a1:32 = mem32[ctx + SpvCtx2.cf_depth]
				if a1:32 == 0 then
					res = -1
					goto .v2_done
				end
				a1:32 -= 1
				mem32[ctx + SpvCtx2.cf_depth] = a1:32
				a2 = mem64[ctx + SpvCtx2.cf_stack]
				a3 = a1
				a3 <<= 5
				a2 += a3
				t0:32 = mem32[a2 + SpvCfEntry.kind]
				if t0:32 ~= 0 then
					res = -1
					goto .v2_done
				end
				t0:32 = mem32[a2 + SpvCfEntry.l_c]
				mem32[stack + frame.t2] = t0:32
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_wbegin:
				t0:32 = mem32[ctx + SpvCtx2.cf_depth]
				t1:32 = mem32[ctx + SpvCtx2.cf_cap]
				if t0:32 >=u t1:32 then
					res = -2
					goto .v2_done
				end
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t4] = res:32
				a1:32 = mem32[ctx + SpvCtx2.cf_depth]
				a2 = mem64[ctx + SpvCtx2.cf_stack]
				a3 = a1
				a3 <<= 5
				a2 += a3
				t0:32 = 1
				mem32[a2 + SpvCfEntry.kind] = t0:32
				t0:32 = 0
				mem32[a2 + SpvCfEntry.has_else] = t0:32
				t0:32 = mem32[stack + frame.t0]
				mem32[a2 + SpvCfEntry.l_a] = t0:32
				t0:32 = mem32[stack + frame.t1]
				mem32[a2 + SpvCfEntry.l_b] = t0:32
				t0:32 = mem32[stack + frame.t2]
				mem32[a2 + SpvCfEntry.l_c] = t0:32
				t0:32 = mem32[stack + frame.t3]
				mem32[a2 + SpvCfEntry.l_d] = t0:32
				t0:32 = mem32[stack + frame.t4]
				mem32[a2 + SpvCfEntry.l_e] = t0:32
				a1:32 += 1
				mem32[ctx + SpvCtx2.cf_depth] = a1:32
				t0:32 = mem32[ctx + SpvCtx2.max_cf]
				if a1:32 >u t0:32 then
					mem32[ctx + SpvCtx2.max_cf] = a1:32
				end
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = OP_LOOP_MERGE
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_wcond:
				a1:32 = mem32[ctx + SpvCtx2.cf_depth]
				if a1:32 == 0 then
					res = -1
					goto .v2_done
				end
				a1:32 -= 1
				a2 = mem64[ctx + SpvCtx2.cf_stack]
				a3 = a1
				a3 <<= 5
				a2 += a3
				t0:32 = mem32[a2 + SpvCfEntry.kind]
				if t0:32 ~= 1 then
					res = -1
					goto .v2_done
				end
				t0:32 = mem32[a2 + SpvCfEntry.has_else]
				if t0:32 ~= 0 then
					res = -1
					goto .v2_done
				end
				t0:32 = 1
				mem32[a2 + SpvCfEntry.has_else] = t0:32
				t0:32 = mem32[a2 + SpvCfEntry.l_c]
				mem32[stack + frame.t0] = t0:32
				t0:32 = mem32[a2 + SpvCfEntry.l_e]
				mem32[stack + frame.t1] = t0:32
				a0 = ctx
				a1:32 = src0:32
				a2:32 = mem32[stack + frame.src1]
				a3:32 = mem32[stack + frame.imm]
				invoke _v2_emit_cmp
				if res:32 == 0 then
					res = -1
					goto .v2_done
				end
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = OP_BRANCH_CONDITIONAL
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_wend:
				a1:32 = mem32[ctx + SpvCtx2.cf_depth]
				if a1:32 == 0 then
					res = -1
					goto .v2_done
				end
				a1:32 -= 1
				mem32[ctx + SpvCtx2.cf_depth] = a1:32
				a2 = mem64[ctx + SpvCtx2.cf_stack]
				a3 = a1
				a3 <<= 5
				a2 += a3
				t0:32 = mem32[a2 + SpvCfEntry.kind]
				if t0:32 ~= 1 then
					res = -1
					goto .v2_done
				end
				t0:32 = mem32[a2 + SpvCfEntry.has_else]
				if t0:32 == 0 then
					res = -1
					goto .v2_done
				end
				t0:32 = mem32[a2 + SpvCfEntry.l_a]
				mem32[stack + frame.t0] = t0:32
				t0:32 = mem32[a2 + SpvCfEntry.l_d]
				mem32[stack + frame.t1] = t0:32
				t0:32 = mem32[a2 + SpvCfEntry.l_e]
				mem32[stack + frame.t2] = t0:32
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_ld_sh:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_WG_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_V_SHARED
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t2]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_st_sh:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_WG_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_V_SHARED
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_STORE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_bar:
				a0 = ctx
				a1:32 = SPV_SEM_ACQREL_WG
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = OP_CONTROL_BARRIER
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_C_2
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_2
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				goto .v2_op_nx

				.v2_atom:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = 1
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_UNI_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.buf_var_base]
				a2:32 = mem32[stack + frame.imm]
				a1:32 += a2:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t4] = res:32
				a0 = ctx
				a1:32 = OP_ATOMIC_IADD
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t4]
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_atom_cas:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 &= 0xff
				invoke _v2_load_vreg
				mem32[stack + frame.t4] = res:32
				a0 = ctx
				a1:32 = 1
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_UNI_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 >>= 8
				a1:32 &= 0xff
				a2:32 = mem32[ctx + SpvCtx2.buf_var_base]
				a1:32 += a2:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				src0:32 = res:32
				a0 = ctx
				a1:32 = OP_ATOMIC_CMP_XCHG
				a2:32 = 9
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = src0:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				.v2_atom_f32:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = 1
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_UNI_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.buf_var_base]
				a2:32 = mem32[stack + frame.imm]
				a1:32 += a2:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				src0:32 = res:32
				a0 = ctx
				a1:32 = OP_ATOMIC_LOAD
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_STORE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.cas_tmp_id]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t4] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.src1] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.imm] = res:32
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = OP_LOOP_MERGE
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = 0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				src0:32 = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.cas_tmp_id]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_T_F32
				a2:32 = src0:32
				invoke _v2_bitcast
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, spv.OP_FADD | (ID_T_F32 << 16)
				a3:32 = mem32[stack + frame.t1]
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_bitcast
				mem32[stack + frame.t4] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = OP_ATOMIC_CMP_XCHG
				a2:32 = 9
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_STORE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.cas_tmp_id]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				movi @a1:32, OP_IEQUAL | (ID_T_BOOL << 16)
				a2:32 = mem32[stack + frame.t1]
				a3:32 = src0:32
				invoke _v2_emit_binop
				src0:32 = res:32
				a0 = ctx
				a1:32 = OP_BRANCH_CONDITIONAL
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = OP_BRANCH
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_LABEL
				a2:32 = 2
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				src0:32 = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[ctx + SpvCtx2.cas_tmp_id]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = src0:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				// ============================================================
				// Bindless, Push-Constant & BDA Opcodes (83..90)
				// ============================================================

				// 83: SH_OP_LOAD_PC_U32 — dst = push_const[(imm>>2) + (src0 != NONE ? (r[src0]>>2) : 0)]
				.v2_load_pc:
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 >>= 2
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t0] = res:32
				t0:32 = src0:32
				t0:32 += 1
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = src0:32
					invoke _v2_load_vreg
					a2:32 = res:32
					a0 = ctx
					movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
					a3:32 = ID_C_2
					invoke _v2_emit_binop
					a3:32 = res:32
					a2:32 = mem32[stack + frame.t0]
					a0 = ctx
					movi @a1:32, OP_IADD | (ID_T_U32 << 16)
					invoke _v2_emit_binop
					mem32[stack + frame.t0] = res:32
				end
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 6
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_PTR_PC_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_V_PC
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t2]
				invoke _v2_store_vreg
				goto .v2_op_nx

				// 84: SH_OP_LOAD_BINDLESS_U32 — dst = heap_bufs[r[src0]][r[src1]>>2]
				.v2_load_bindless:
				a0 = ctx
				a1:32 = src0:32
				a2:32 = mem32[stack + frame.op_flg]
				a2:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_load_vreg_nu
				mem32[stack + frame.t0] = res:32        // buf_idx (NonUniform if flagged)
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t1] = res:32        // word_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t2] = res:32        // ptr_id (NonUniform if flagged)
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_SB_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = V2_ID_V_HEAP_BUFS
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.t3]
				invoke _v2_store_vreg
				goto .v2_op_nx

				// 85: SH_OP_STORE_BINDLESS_U32 — heap_bufs[r[dst]][r[src0]>>2] = r[src1]
				.v2_store_bindless:
				a0 = ctx
				a1:32 = dst:32
				a2:32 = mem32[stack + frame.op_flg]
				a2:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_load_vreg_nu
				mem32[stack + frame.t0] = res:32        // buf_idx
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t1] = res:32        // word_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t3] = res:32        // val_id
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t2] = res:32        // ptr_id
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_SB_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = V2_ID_V_HEAP_BUFS
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = spv.OP_STORE
				a2:32 = 3
				invoke _v2_hdr
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				goto .v2_op_nx

				// 86: SH_OP_ATOMIC_BINDLESS_U32 — imm32 = val_vreg | (atom_op<<24)
				.v2_atom_bindless:
				a0 = ctx
				a1:32 = src0:32
				a2:32 = mem32[stack + frame.op_flg]
				a2:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_load_vreg_nu
				mem32[stack + frame.t0] = res:32        // buf_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t1] = res:32        // word_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				movi @t0:32, 0xffffff
				a1:32 &= t0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t4] = res:32        // val_id
				a0 = ctx
				a1:32 = 1
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t3] = res:32        // scope_dev
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t2] = res:32        // ptr_id
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_SB_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = V2_ID_V_HEAP_BUFS
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				invoke _v2_new_id
				src0:32 = res:32                        // old_val
				t0:32 = mem32[stack + frame.imm]
				t0:32 >>= 24
				match t0
					when 1 then
						a1:32 = OP_ATOMIC_ISUB
					when 2 then
						a1:32 = OP_ATOMIC_AND
					when 3 then
						a1:32 = OP_ATOMIC_OR
					when 4 then
						a1:32 = OP_ATOMIC_XOR
					when 5 then
						a1:32 = OP_ATOMIC_UMIN
					when 6 then
						a1:32 = OP_ATOMIC_UMAX
					when 7 then
						a1:32 = OP_ATOMIC_EXCHANGE
					else
						a1:32 = OP_ATOMIC_IADD
				end
				a0 = ctx
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = src0:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				// 87: SH_OP_ATOMIC_CAS_BINDLESS — imm32 = exp_v | (des_v<<16)
				.v2_cas_bindless:
				a0 = ctx
				a1:32 = src0:32
				a2:32 = mem32[stack + frame.op_flg]
				a2:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_load_vreg_nu
				mem32[stack + frame.t0] = res:32        // buf_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_SHIFT_RIGHT_LOGICAL | (ID_T_U32 << 16)
				a3:32 = ID_C_2
				invoke _v2_emit_binop
				mem32[stack + frame.t1] = res:32        // word_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t2] = res:32        // ptr_id
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 7
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_SB_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = V2_ID_V_HEAP_BUFS
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 &= 0xffff
				invoke _v2_load_vreg
				mem32[stack + frame.t0] = res:32        // exp_id
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 >>= 16
				invoke _v2_load_vreg
				mem32[stack + frame.t1] = res:32        // des_id
				a0 = ctx
				a1:32 = 1
				a2:32 = ID_T_U32
				invoke _v2_intern_const
				mem32[stack + frame.t3] = res:32        // scope_dev
				a0 = ctx
				invoke _v2_new_id
				src0:32 = res:32                        // old_id
				a0 = ctx
				a1:32 = OP_ATOMIC_CMP_XCHG
				a2:32 = 9
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]         // Value (desired)
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]         // Comparator (expected)
				invoke _v2_write_word
				a0 = ctx
				a1:32 = dst:32
				a2:32 = src0:32
				invoke _v2_store_vreg
				goto .v2_op_nx

				// 88: SH_OP_SAMPLE_BINDLESS_2D — (dst..dst+3) = sample2d(heap_texs[r[imm&0xffff]], heap_samps[r[imm>>16]], u, v)
				.v2_sample_bindless:
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t0] = res:32        // u_f32
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				a2:32 = res:32
				a0 = ctx
				a1:32 = ID_T_F32
				invoke _v2_bitcast
				mem32[stack + frame.t1] = res:32        // v_f32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32        // uv_id
				a0 = ctx
				a1:32 = spv.OP_COMPOSITE_CONSTRUCT
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_FVEC2
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word

				// Load texture from V2_ID_V_HEAP_TEXS[r[imm & 0xffff]]
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 &= 0xffff
				a2:32 = mem32[stack + frame.op_flg]
				a2:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_load_vreg_nu
				mem32[stack + frame.t0] = res:32        // t_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t1] = res:32        // t_ptr
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_UC_IMG2D
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = V2_ID_V_HEAP_TEXS
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t0] = res:32        // img_id
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_IMG2D
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word

				// Load sampler from V2_ID_V_HEAP_SAMPS[r[imm >> 16]]
				a0 = ctx
				a1:32 = mem32[stack + frame.imm]
				a1:32 >>= 16
				a2:32 = mem32[stack + frame.op_flg]
				a2:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_load_vreg_nu
				mem32[stack + frame.t1] = res:32        // s_idx
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t4] = res:32        // s_ptr
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_UC_SAMP
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = V2_ID_V_HEAP_SAMPS
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t1] = res:32        // samp_id
				a0 = ctx
				a1:32 = spv.OP_LOAD
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_T_SAMPLER
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t4]
				invoke _v2_write_word

				// Combine into OpSampledImage -> frame.t3
				a0 = ctx
				a1:32 = mem32[stack + frame.op_flg]
				a1:32 &= shir.SH_FLG_NONUNIFORM
				invoke _v2_new_id_nu
				mem32[stack + frame.t3] = res:32        // sampled_img_id
				a0 = ctx
				a1:32 = OP_SAMPLED_IMAGE
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = ID_T_SAMPIMG
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word

				// Shared RGBA sampling tail (t2=uv_id, t3=sampled_img_id)
				.v2_do_sample_rgba:
				t0:32 = mem32[ctx + SpvCtx2.stage]
				if t0:32 ~= shir.SH_STAGE_FRAGMENT then
					a0 = ctx
					a1:32 = 0
					a2:32 = ID_T_F32
					invoke _v2_intern_const
					mem32[stack + frame.t1] = res:32
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					a1:32 = OP_IMAGE_SAMPLE_EXPL_LOD
					a2:32 = 7
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 2
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke _v2_write_word
				else
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t0] = res:32
					a0 = ctx
					a1:32 = OP_IMAGE_SAMPLE_IMPL_LOD
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_FVEC4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
				end
				src0:32 = 0
				while src0:32 <u 4 do
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t4] = res:32
					a0 = ctx
					a1:32 = spv.OP_COMPOSITE_EXTRACT
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_F32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t4]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t0]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = src0:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_T_U32
					a2:32 = mem32[stack + frame.t4]
					invoke _v2_bitcast
					a2:32 = res:32
					a0 = ctx
					a1:32 = dst:32
					a1:32 += src0:32
					invoke _v2_store_vreg
					src0:32 += 1
				end
				goto .v2_op_nx

				// 89: SH_OP_LOAD_BDA_U32 / 90: SH_OP_STORE_BDA_U32
				.v2_load_bda:
				t0:32 = 0
				mem32[stack + frame.op_flg] = t0:32     // 0 = load
				goto .v2_bda_common
				.v2_store_bda:
				t0:32 = 1
				mem32[stack + frame.op_flg] = t0:32     // 1 = store
				.v2_bda_common:
				// lo64 = OpUConvert u64 load_vreg(src0)
				a0 = ctx
				a1:32 = src0:32
				invoke _v2_load_vreg
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t0] = res:32        // lo64
				a0 = ctx
				a1:32 = OP_UCONVERT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_T_U64
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				// hi64 = OpUConvert u64 load_vreg(src1)
				a0 = ctx
				a1:32 = mem32[stack + frame.src1]
				invoke _v2_load_vreg
				mem32[stack + frame.t3] = res:32
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32        // hi64
				a0 = ctx
				a1:32 = OP_UCONVERT
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_T_U64
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t3]
				invoke _v2_write_word
				// addr64 = (hi64 << 32) | lo64
				a0 = ctx
				movi @a1:32, OP_SHIFT_LEFT_LOGICAL | (V2_ID_T_U64 << 16)
				a2:32 = mem32[stack + frame.t1]
				a3:32 = V2_ID_C_U64_32
				invoke _v2_emit_binop
				a2:32 = res:32
				a0 = ctx
				movi @a1:32, OP_BITWISE_OR | (V2_ID_T_U64 << 16)
				a3:32 = mem32[stack + frame.t0]
				invoke _v2_emit_binop
				mem32[stack + frame.t0] = res:32        // addr64
				// Optional + imm32 offset
				t0:32 = mem32[stack + frame.imm]
				if t0:32 ~= 0 then
					a0 = ctx
					a1:32 = t0:32
					a2:32 = ID_T_U32
					invoke _v2_intern_const
					mem32[stack + frame.t3] = res:32
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t1] = res:32    // off64
					a0 = ctx
					a1:32 = OP_UCONVERT
					a2:32 = 4
					invoke _v2_hdr
					a0 = ctx
					a1:32 = V2_ID_T_U64
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t1]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke _v2_write_word
					a0 = ctx
					movi @a1:32, OP_IADD | (V2_ID_T_U64 << 16)
					a2:32 = mem32[stack + frame.t0]
					a3:32 = mem32[stack + frame.t1]
					invoke _v2_emit_binop
					mem32[stack + frame.t0] = res:32
				end
				// blk_ptr = OpConvertUToPtr %V2_ID_PTR_PSB_BLK addr64
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t1] = res:32
				a0 = ctx
				a1:32 = OP_CONVERT_U_TO_PTR
				a2:32 = 4
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_PSB_BLK
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t0]
				invoke _v2_write_word
				// u32_ptr = OpAccessChain %V2_ID_PTR_PSB_U32 blk_ptr %ID_C_0
				a0 = ctx
				invoke _v2_new_id
				mem32[stack + frame.t2] = res:32
				a0 = ctx
				a1:32 = spv.OP_ACCESS_CHAIN
				a2:32 = 5
				invoke _v2_hdr
				a0 = ctx
				a1:32 = V2_ID_PTR_PSB_U32
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t2]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = mem32[stack + frame.t1]
				invoke _v2_write_word
				a0 = ctx
				a1:32 = ID_C_0
				invoke _v2_write_word
				t0:32 = mem32[stack + frame.op_flg]
				if t0:32 == 0 then
					// OpLoad %u32 %val %u32_ptr Aligned 4
					a0 = ctx
					invoke _v2_new_id
					mem32[stack + frame.t3] = res:32
					a0 = ctx
					a1:32 = spv.OP_LOAD
					a2:32 = 6
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_T_U32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_MEM_ALIGNED
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = dst:32
					a2:32 = mem32[stack + frame.t3]
					invoke _v2_store_vreg
				else
					// OpStore %u32_ptr %val Aligned 4
					a0 = ctx
					a1:32 = dst:32
					invoke _v2_load_vreg
					mem32[stack + frame.t3] = res:32
					a0 = ctx
					a1:32 = spv.OP_STORE
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = mem32[stack + frame.t2]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = mem32[stack + frame.t3]
					invoke _v2_write_word
					a0 = ctx
					a1:32 = SPV_MEM_ALIGNED
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 4
					invoke _v2_write_word
				end
				goto .v2_op_nx

				.v2_op_nx:
				op_idx += 1
				goto .v2_op_lp

				// ---- SH_OP_END: Stage Epilogue + OpReturn + OpFunctionEnd + Patch Bound ----
				.v2_op_end:
				t0:32 = mem32[ctx + SpvCtx2.cf_depth]
				if t0:32 ~= 0 then
					res = -1
					goto .v2_done
				end
				op_idx:32 = mem32[ctx + SpvCtx2.stage]
				if op_idx:32 == shir.SH_STAGE_VERTEX then
					a0 = ctx
					invoke _v2_new_id
					dst:32 = res:32
					a0 = ctx
					a1:32 = spv.OP_ACCESS_CHAIN
					a2:32 = 5
					invoke _v2_hdr
					a0 = ctx
					a1:32 = ID_PTR_OUT_FV4
					invoke _v2_write_word
					a0 = ctx
					a1:32 = dst:32
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_V_GL_PERV
					invoke _v2_write_word
					a0 = ctx
					a1:32 = ID_C_0
					invoke _v2_write_word
					a0 = ctx
					a1:32 = 4
					a2:32 = dst:32
					invoke _v2_pack_store_vec4
				elseif op_idx:32 == shir.SH_STAGE_FRAGMENT then
					dst:32 = mem32[ctx + SpvCtx2.num_mrts]
					if dst:32 == 0 then
						dst:32 = 1
					end
					src0:32 = 0
					while src0:32 <u dst:32 do
						t0 = shir.SH_MRT_FMT_RGBA_F16
						if src0:32 <u 16 then
							t0 = mem64[ctx + SpvCtx2.mrt_fmts]
							t1:32 = src0:32
							while t1:32 ~= 0 do
								t0 >>= 4
								t1:32 -= 1
							end
							t0 &= 0xf
						end
						a2:32 = mem32[ctx + SpvCtx2.mrt_var_base]
						a2:32 += src0:32
						mem32[stack + frame.t1] = a2:32
						if t0 == shir.SH_MRT_FMT_R32U then
							a0 = ctx
							a1:32 = src0:32
							a1:32 <<= 2
							invoke _v2_load_vreg
							mem32[stack + frame.t0] = res:32
							a0 = ctx
							a1:32 = spv.OP_STORE
							a2:32 = 3
							invoke _v2_hdr
							a0 = ctx
							a1:32 = mem32[stack + frame.t1]
							invoke _v2_write_word
							a0 = ctx
							a1:32 = mem32[stack + frame.t0]
							invoke _v2_write_word
						else
							a0 = ctx
							a1:32 = src0:32
							a1:32 <<= 2
							a2:32 = mem32[stack + frame.t1]
							invoke _v2_pack_store_vec4
						end
						src0:32 += 1
					end
				end

				a0 = ctx
				a1:32 = spv.OP_RETURN
				a2:32 = 1
				invoke _v2_hdr
				a0 = ctx
				a1:32 = spv.OP_FUNCTION_END
				a2:32 = 1
				invoke _v2_hdr
				t0:32 = mem32[ctx + SpvCtx2.err]
				if t0:32 ~= 0 then
					res = -2
					goto .v2_done
				end

				// Patch SPIR-V header word[3] = next_id (bound)
				a0 = mem64[ctx + SpvCtx2.out_buf]
				t0:32 = mem32[ctx + SpvCtx2.next_id]
				mem32[a0 + 12] = t0:32

				// Populate optional ShaderArtifact
				a2 = mem64[ctx + SpvCtx2.out_words]
				a3 = a2
				a3 <<= 2                        // code_bytes
				a1 = mem64[stack + frame.art_ptr]
				if a1 ~= 0 then
					mem64[a1 + shir.ShaderArtifact.code_bytes] = a3
					mem32[a1 + shir.ShaderArtifact.instr_units] = a2:32
					t0:32 = mem32[ctx + SpvCtx2.max_vreg]
					t0:32 += 1
					mem32[a1 + shir.ShaderArtifact.full_regs] = t0:32
					t0:32 = mem32[ctx + SpvCtx2.num_unifs]
					t0:32 += 3
					t0:32 >>= 2
					mem32[a1 + shir.ShaderArtifact.const_vec4s] = t0:32
					t0:32 = mem32[ctx + SpvCtx2.num_bufs]
					mem32[a1 + shir.ShaderArtifact.buf_cbase] = t0:32
					t0:32 = mem32[ctx + SpvCtx2.num_unifs]
					t1:32 = mem32[ctx + SpvCtx2.num_texs]
					t1:32 <<= 16
					t0:32 |= t1:32
					mem32[a1 + shir.ShaderArtifact.user_cbase] = t0:32
					t0:32 = mem32[ctx + SpvCtx2.stage]
					t1:32 = mem32[ctx + SpvCtx2.flags]
					t1:32 <<= 2
					t0:32 |= t1:32
					mem32[a1 + shir.ShaderArtifact.flags] = t0:32
				end
				res = a3
				.v2_done:
			end
			ret
		end

	end
end
