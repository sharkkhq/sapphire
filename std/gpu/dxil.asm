// std/gpu/dxil.asm — Layer 1: Freestanding Portable ShaderIr -> DXBC/DXIL Lowerer (SM 6.0 / SM 6.6 Bindless)
// Dependencies: Layer 1 (std/gpu/shader_ir.asm).
// Zero OS/Direct3D/vendor dependencies; 0 bytes emitted on import.
//
// Emits structurally valid little-endian DXBC containers containing:
//   - 32-byte DXBC header + DXBC MD5-variant digest over [20..TotalSize)
//   - 5 four-byte-aligned chunks: SFI0, ISG1, OSG1, PSV0, DXIL
//   - Valid LLVM 3.7 bitcode stream inside DXIL (MODULE_BLOCK, TYPE_BLOCK_ID_NEW,
//     CONSTANTS_BLOCK, FUNCTION_BLOCK, VALUE_SYMTAB_BLOCK, METADATA_BLOCK)
//   - Full SM 6.6 bindless support (SFI0 bit 21, dx.op.createHandleFromHeap 218,
//     dx.op.annotateHandle 216) for both ShaderIr v1 and ShaderIr2 v2.
//
// All contracts use <= 4 GP arguments and are pin-safe across all 6 ABI profiles.

module_version 1, 0, 0

import "shader_ir.asm" as shir

// ---- DXBC Container & Chunk FourCCs (Little-Endian) ----
FOURCC_DXBC = 0x43425844
FOURCC_SFI0 = 0x30494653
FOURCC_ISG1 = 0x31475349
FOURCC_OSG1 = 0x3147534F
FOURCC_PSV0 = 0x30565350
FOURCC_DXIL = 0x4C495844

// ---- SFI0 Feature Flags ----
SFI0_RESOURCE_HEAP_INDEXING = 0x00200000 // bit 21: SM 6.6 ResourceDescriptorHeap
SFI0_SAMPLER_HEAP_INDEXING  = 0x00400000 // bit 22: SM 6.6 SamplerDescriptorHeap

// ---- DXIL ShaderKind Values ----
KIND_PIXEL   = 0
KIND_VERTEX  = 1
KIND_COMPUTE = 5

// ---- Signature Component Types & System Values ----
COMP_UINT32   = 1
COMP_FLOAT32  = 3
SYSVAL_NONE   = 0
SYSVAL_POS    = 1
SYSVAL_TARGET = 64

// ---- PSV0 Resource Types (DxilPipelineStateValidation.h) ----
PSV_RES_SAMPLER = 1
PSV_RES_CBV     = 2
PSV_RES_SRV_RAW = 4
PSV_RES_UAV_RAW = 7

// ---- PSV0 Resource Kinds ----
PSV_KIND_RAW_BUF = 11
PSV_KIND_CBUFFER = 13
PSV_KIND_SAMPLER = 14

// ---- LLVM 3.7 Bitcode Constants ----
BC_MAGIC             = 0xDEC04342 // 'B', 'C', 0xC0, 0xDE
ABBREV_END_BLOCK     = 0
ABBREV_ENTER_SUBBLK  = 1
ABBREV_UNABBREV_REC  = 3

BLK_MODULE           = 8
BLK_CONSTANTS        = 11
BLK_FUNCTION         = 12
BLK_VALUE_SYMTAB     = 14
BLK_METADATA         = 15
BLK_TYPE_NEW         = 17

// Module record codes
MOD_VERSION          = 1
MOD_TRIPLE           = 2
MOD_DATALAYOUT       = 3
MOD_FUNCTION         = 8

// Type record codes
TY_NUMENTRY          = 1
TY_VOID              = 2
TY_FLOAT             = 3
TY_INTEGER           = 7
TY_POINTER           = 8
TY_METADATA          = 16
TY_STRUCT_NAME       = 19
TY_STRUCT_NAMED      = 20
TY_FUNCTION          = 21

// Constants record codes
CST_SETTYPE          = 1
CST_INTEGER          = 4
CST_FLOAT            = 6
CST_AGGREGATE        = 7

// Function record codes
FN_DECLAREBLOCKS     = 1
FN_INST_BINOP        = 2
FN_INST_CAST         = 3
FN_INST_RET          = 10
FN_INST_BR           = 11
FN_INST_ALLOCA       = 19
FN_INST_LOAD         = 20
FN_INST_EXTRACTVAL   = 26
FN_INST_CMP2         = 28
FN_INST_VSELECT      = 29
FN_INST_CALL         = 34
FN_INST_STORE        = 44

// LLVM BinOp codes
BINOP_ADD            = 0 // advise:ignore enum-opportunity
BINOP_SUB            = 1
BINOP_MUL            = 2
BINOP_SDIV           = 4
BINOP_SHL            = 7 // advise:ignore enum-opportunity
BINOP_LSHR           = 8
BINOP_ASHR           = 9
BINOP_AND            = 10
BINOP_OR             = 11
BINOP_XOR            = 12

// LLVM Cast codes
CAST_ZEXT            = 1
CAST_FPTOUI          = 3 // advise:ignore enum-opportunity
CAST_FPTOSI          = 4
CAST_UITOFP          = 5
CAST_SITOFP          = 6
CAST_BITCAST         = 11

// LLVM Cmp predicates
FCMP_OEQ             = 1 // advise:ignore enum-opportunity
FCMP_OGT             = 2
FCMP_OGE             = 3
FCMP_OLT             = 4
FCMP_OLE             = 5
FCMP_ONE             = 6
ICMP_EQ              = 32 // advise:ignore enum-opportunity
ICMP_NE              = 33
ICMP_UGT             = 34
ICMP_UGE             = 35
ICMP_ULT             = 36
ICMP_ULE             = 37
ICMP_SGT             = 38
ICMP_SGE             = 39
ICMP_SLT             = 40
ICMP_SLE             = 41

// Value symtab & Metadata record codes
VST_ENTRY            = 1
MD_STRING            = 1 // advise:ignore enum-opportunity
MD_VALUE             = 2
MD_NODE              = 3
MD_NAME              = 4
MD_NAMED_NODE        = 10

// ---- Fixed LLVM Type Table Indices (28 types) ----
enum BcType
	T_VOID = 0
	T_I1
	T_I8
	T_I32
	T_F32
	T_I32_PTR
	T_I8_PTR
	T_HANDLE
	T_RESRET_I32
	T_RESRET_F32
	T_RESPROPS
	T_FN_MAIN
	T_FN_CREATE_HANDLE
	T_FN_HANDLE_HEAP
	T_FN_ANNOT_HANDLE
	T_FN_RAWBUF_LOAD
	T_FN_RAWBUF_STORE
	T_FN_THREAD_ID
	T_FN_BARRIER
	T_FN_ATOMIC_BINOP
	T_FN_SAMPLE
	T_FN_UNARY_F32
	T_FN_BINARY_F32
	T_FN_TERTIARY_F32
	T_FN_CBUF_LOAD
	T_FN_LOAD_IN
	T_FN_STORE_OUT
	T_FN_DISCARD
	T_METADATA
	T_FN_MAIN_PTR
	T_COUNT
end

// ---- Fixed Module Value IDs (0..35) ----
enum BcVal
	V_FN_MAIN = 0
	V_FN_CREATE_HANDLE
	V_FN_HANDLE_HEAP
	V_FN_ANNOT_HANDLE
	V_FN_RAWBUF_LOAD
	V_FN_RAWBUF_STORE
	V_FN_THREAD_ID
	V_FN_BARRIER
	V_FN_ATOMIC_BINOP
	V_FN_SAMPLE
	V_FN_UNARY_F32
	V_FN_BINARY_F32
	V_FN_TERTIARY_F32
	V_FN_CBUF_LOAD
	V_FN_LOAD_IN
	V_FN_STORE_OUT
	V_FN_DISCARD
	V_C_I32_0
	V_C_I32_1
	V_C_I32_2
	V_C_I32_4
	V_C_I32_6
	V_C_OP_LOAD
	V_C_OP_STORE
	V_C_OP_HANDLE
	V_C_OP_HEAP
	V_C_OP_ANNOT
	V_C_OP_TID
	V_C_OP_BARRIER
	V_C_OP_ATOMIC
	V_C_OP_SAMPLE
	V_C_I1_0
	V_C_I1_1
	V_C_I8_1
	V_C_F32_0
	V_C_F32_1
	V_C_RESPROPS_UAV
	V_FIXED_COUNT
end

// ---- DXIL Intrinsic Opcodes ----
DXOP_LOAD_INPUT       = 4 // advise:ignore enum-opportunity
DXOP_STORE_OUTPUT     = 5
DXOP_FABS             = 6
DXOP_FSAT             = 7
DXOP_FSIN             = 13
DXOP_FCOS             = 14
DXOP_FEXP2            = 21 // advise:ignore enum-opportunity
DXOP_FFRC             = 22
DXOP_FLOG2            = 23
DXOP_FSQRT            = 24
DXOP_FRSQRT           = 25
DXOP_FFLOOR           = 27
DXOP_FMAX             = 35
DXOP_FMIN             = 36
DXOP_FMA              = 46
DXOP_CREATE_HANDLE    = 57
DXOP_CBUF_LOAD        = 59
DXOP_SAMPLE           = 60
DXOP_ATOMIC_BINOP     = 78
DXOP_BARRIER          = 80
DXOP_DISCARD          = 82
DXOP_DDX              = 83
DXOP_DDY              = 84
DXOP_THREAD_ID        = 93
DXOP_GROUP_ID         = 94
DXOP_THREAD_ID_IN_GRP = 95
DXOP_RAWBUF_LOAD      = 139
DXOP_RAWBUF_STORE     = 140
DXOP_ANNOTATE_HANDLE  = 216
DXOP_HANDLE_FROM_HEAP = 218

IMM_POOL_MAX = 128

// ---- Internal Lowering Arguments (32 bytes, keeps all internal calls <= 4 args) ----
struct LowerArgs
	ir:      u64
	out_buf: u64
	cap:     u64
	out_art: u64
end
assert LowerArgs.SIZE == 32

// ---- Internal Emitter Context (160 bytes) ----
struct Ctx
	out:             u64 // +0   u8* output buffer
	pos:             u64 // +8   current write byte offset
	cap:             u64 // +16  output buffer capacity in bytes
	ovf:             u32 // +24  non-zero on buffer overflow
	sm66:            u32 // +28  1 = SM 6.6 bindless, 0 = SM 6.0 baseline
	bit_buf:         u64 // +32  LSB-first bitstream accumulator
	bit_cnt:         u32 // +40  valid bits in bit_buf (0..31)
	abbrev_w:        u32 // +44  current LLVM bitstream abbrev width
	ir_ptr:          u64 // +48  ShaderIr* / ShaderIr2*
	ops_ptr:         u64 // +56  ShaderIrOp* / ShaderIrOp2*
	ops_cnt:         u64 // +64  number of IR ops
	imm_pool:        u64 // +72  u32* caller-stack imm32 dedup pool
	cf_stack:        u64 // +80  u32* caller-stack CF block stack (2 u32 per level)
	is_v2:           u32 // +88  1 if ShaderIr2 ("SIR2")
	stage:           u32 // +92  SH_STAGE_COMPUTE/VERTEX/FRAGMENT
	local_x:         u32 // +96
	local_y:         u32 // +100
	local_z:         u32 // +104
	num_bufs:        u32 // +108
	num_unifs:       u32 // +112
	num_texs:        u32 // +116
	num_mrts:        u32 // +120
	max_vreg:        u32 // +124
	has_vreg:        u32 // +128
	num_bbs:         u32 // +132
	cur_bb:          u32 // +136
	next_val:        u32 // +140
	vreg_base:       u32 // +144
	imm_cnt:         u32 // +148
	cf_depth:        u32 // +152
	mrt_fmts_packed: u32 // +156
end
assert Ctx.SIZE == 160

// ---- Machine-Checkable Contracts (all <= 4 GP args, 6-ABI clean) ----
if_abi none
else

	contract _shl64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _shr64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _rol32
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _put_u8
		inputs    abi.arg0, abi.arg1
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _put_u32
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _put_u64
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _put_bytes
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _put_pad4
		inputs    abi.arg0
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _bs_write_bits
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end

	contract _bs_align32
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 48
		stack_net 0
	end

	contract _bs_write_vbr
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 144
		stack_net 0
	end

	contract _bs_enter_block
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 208
		stack_net 0
	end

	contract _bs_end_block
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 144
		stack_net 0
	end

	contract _bs_rec0
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 208
		stack_net 0
	end

	contract _bs_rec1
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 208
		stack_net 0
	end

	contract _bs_rec2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 224
		stack_net 0
	end

	contract _bs_rec_str
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 224
		stack_net 0
	end

	contract _bs_rec_arr
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 224
		stack_net 0
	end

	contract _imm_find_or_add
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _dxop_for_ir
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _cmp_pred
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _vst_entry
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 448
		stack_net 0
	end

	contract _md5_compress
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 144
		stack_net 0
	end

	contract _dxbc_md5_patch
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 352
		stack_net 0
	end

	contract _emit_sig_chunk
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 128
		stack_net 0
	end

	contract _emit_psv_chunk
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 128
		stack_net 0
	end

	contract _emit_bc_types
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 352
		stack_net 0
	end

	contract _emit_bc_consts
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 304
		stack_net 0
	end

	contract _emit_vreg_load
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 304
		stack_net 0
	end

	contract _emit_vreg_store
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 304
		stack_net 0
	end

	contract _emit_cast
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 304
		stack_net 0
	end

	contract _emit_binop
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 304
		stack_net 0
	end

	contract _find_cf_target
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end

	contract _emit_buf_handle
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 352
		stack_net 0
	end

	contract _emit_bc_func
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 640
		stack_net 0
	end

	contract _emit_bc_symtab
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 512
		stack_net 0
	end

	contract _emit_bc_metadata
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 352
		stack_net 0
	end

	contract _emit_dxil_chunk
		inputs    abi.arg0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 832
		stack_net 0
	end

	contract _lower_impl
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 2048
		stack_net 0
	end

	// hydro: function lower(ir: *const shir.ShaderIr, out_buf: *u8, cap_bytes: u64, out_art: *shir.ShaderArtifact): i64
	contract lower
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 2144
		stack_net 0
	end

	// hydro: function lower_sm66(ir: *const shir.ShaderIr, out_buf: *u8, cap_bytes: u64, out_art: *shir.ShaderArtifact): i64
	contract lower_sm66
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 2144
		stack_net 0
	end

end

// ============================================================================
// Portable Implementation (0 bytes emitted on import; caller emits dxil.text)
// ============================================================================
region text

// ---- Portable Barrel Shifts (O(1), 0 stack, 6-ABI clean) ----

align 4
_shl64:
	do
		let val @ abi.arg0, cnt @ abi.arg1, t0 @ abi.t0, res @ abi.ret0
		res := val
		t0 = cnt
		t0 &= 1
		if t0 ~= 0 then
			res <<= 1
		end
		t0 = cnt
		t0 &= 2
		if t0 ~= 0 then
			res <<= 2
		end
		t0 = cnt
		t0 &= 4
		if t0 ~= 0 then
			res <<= 4
		end
		t0 = cnt
		t0 &= 8
		if t0 ~= 0 then
			res <<= 8
		end
		t0 = cnt
		t0 &= 16
		if t0 ~= 0 then
			res <<= 16
		end
		t0 = cnt
		t0 &= 32
		if t0 ~= 0 then
			res <<= 32
		end
		ret
	end

align 4
_shr64:
	do
		let val @ abi.arg0, cnt @ abi.arg1, t0 @ abi.t0, res @ abi.ret0
		res := val
		t0 = cnt
		t0 &= 1
		if t0 ~= 0 then
			res >>= 1
		end
		t0 = cnt
		t0 &= 2
		if t0 ~= 0 then
			res >>= 2
		end
		t0 = cnt
		t0 &= 4
		if t0 ~= 0 then
			res >>= 4
		end
		t0 = cnt
		t0 &= 8
		if t0 ~= 0 then
			res >>= 8
		end
		t0 = cnt
		t0 &= 16
		if t0 ~= 0 then
			res >>= 16
		end
		t0 = cnt
		t0 &= 32
		if t0 ~= 0 then
			res >>= 32
		end
		ret
	end

align 4
_rol32:
	do
		let val @ abi.arg0, cnt @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		res:32 = val:32
		t0 = cnt
		t0 &= 1
		if t0 ~= 0 then
			t1:32 = res:32
			res:32 <<= 1
			t1:32 >>= 31
			res:32 |= t1:32
		end
		t0 = cnt
		t0 &= 2
		if t0 ~= 0 then
			t1:32 = res:32
			res:32 <<= 2
			t1:32 >>= 30
			res:32 |= t1:32
		end
		t0 = cnt
		t0 &= 4
		if t0 ~= 0 then
			t1:32 = res:32
			res:32 <<= 4
			t1:32 >>= 28
			res:32 |= t1:32
		end
		t0 = cnt
		t0 &= 8
		if t0 ~= 0 then
			t1:32 = res:32
			res:32 <<= 8
			t1:32 >>= 24
			res:32 |= t1:32
		end
		t0 = cnt
		t0 &= 16
		if t0 ~= 0 then
			t1:32 = res:32
			res:32 <<= 16
			t1:32 >>= 16
			res:32 |= t1:32
		end
		t1 = 0
		res |= t1
		ret
	end

// ---- Byte Buffer Writers ----

align 4
_put_u8:
	do
		let ctx @ abi.arg0, val @ abi.arg1
		let pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + Ctx.pos]
		cap = mem64[ctx + Ctx.cap]
		if pos <u cap then
			cap = mem64[ctx + Ctx.out]
			cap += pos
			mem8[cap] = val
			pos += 1
			mem64[ctx + Ctx.pos] = pos
		else
			pos:32 = 1
			mem32[ctx + Ctx.ovf] = pos:32
		end
		ret
	end

align 4
_put_u32:
	do
		let ctx @ abi.arg0, val @ abi.arg1, endp @ abi.arg2
		let pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + Ctx.pos]
		cap = mem64[ctx + Ctx.cap]
		endp = pos
		endp += 4
		if endp <=u cap then
			cap = mem64[ctx + Ctx.out]
			cap += pos
			mem32[cap] = val:32
			mem64[ctx + Ctx.pos] = endp
		else
			pos:32 = 1
			mem32[ctx + Ctx.ovf] = pos:32
		end
		ret
	end

align 4
_put_u64:
	do
		let ctx @ abi.arg0, val @ abi.arg1, endp @ abi.arg2
		let pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + Ctx.pos]
		cap = mem64[ctx + Ctx.cap]
		endp = pos
		endp += 8
		if endp <=u cap then
			cap = mem64[ctx + Ctx.out]
			cap += pos
			mem64[cap] = val
			mem64[ctx + Ctx.pos] = endp
		else
			pos:32 = 1
			mem32[ctx + Ctx.ovf] = pos:32
		end
		ret
	end

align 4
_put_bytes:
	do
		let ctx @ abi.arg0, src @ abi.arg1, cnt @ abi.arg2, idx @ abi.arg3
		let pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + Ctx.pos]
		cap = mem64[ctx + Ctx.cap]
		idx = pos
		idx += cnt
		if idx <=u cap then
			cap = mem64[ctx + Ctx.out]
			cap += pos
			idx = 0
			while idx <u cnt do
				pos = mem8[src + idx]
				mem8[cap + idx] = pos
				idx += 1
			end
			pos = mem64[ctx + Ctx.pos]
			pos += cnt
			mem64[ctx + Ctx.pos] = pos
		else
			pos:32 = 1
			mem32[ctx + Ctx.ovf] = pos:32
		end
		ret
	end

align 4
_put_pad4:
	do
		let ctx @ abi.arg0, rem @ abi.arg1, endp @ abi.arg2, zero @ abi.arg3
		let pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + Ctx.pos]
		rem = pos
		rem &= 3
		if rem ~= 0 then
			endp = 4
			endp -= rem
			rem = endp
			endp = pos
			endp += rem
			cap = mem64[ctx + Ctx.cap]
			if endp <=u cap then
				cap = mem64[ctx + Ctx.out]
				zero = 0
				while rem >u 0 do
					mem8[cap + pos] = zero
					pos += 1
					rem -= 1
				end
				mem64[ctx + Ctx.pos] = pos
			else
				pos:32 = 1
				mem32[ctx + Ctx.ovf] = pos:32
			end
		end
		ret
	end

// ---- LLVM 3.7 LSB-First Bitstream Writer ----

align 4
_bs_write_bits:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx @ abi.s0, val @ abi.s1, nbits @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let bbuf @ abi.t0, bcnt @ abi.t1, res @ abi.ret0
			ctx := a0
			val := a1
			nbits := a2
			if nbits:32 == 0 then
				goto .done
			end
			// Mask val to nbits (1..32)
			if nbits:32 <u 32 then
				a0 = 1
				a1 = nbits
				invoke _shl64
				res -= 1
				val &= res
			else
				val:32 = val:32
			end
			a0 = val
			a1:32 = mem32[ctx + Ctx.bit_cnt]
			invoke _shl64
			bbuf = mem64[ctx + Ctx.bit_buf]
			bbuf |= res
			bcnt:32 = mem32[ctx + Ctx.bit_cnt]
			bcnt += nbits
			if bcnt:32 >=u 32 then
				a0 = ctx
				a1:32 = bbuf:32
				bbuf >>= 32
				bcnt -= 32
				mem64[ctx + Ctx.bit_buf] = bbuf
				mem32[ctx + Ctx.bit_cnt] = bcnt:32
				invoke _put_u32
			else
				mem64[ctx + Ctx.bit_buf] = bbuf
				mem32[ctx + Ctx.bit_cnt] = bcnt:32
			end
			.done:
		end
		ret
	end

align 4
_bs_align32:
	do
		frame save abi.lr, abi.s0, align 16
			let ctx @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1
			let bcnt @ abi.t0
			ctx := a0
			bcnt:32 = mem32[ctx + Ctx.bit_cnt]
			if bcnt:32 ~= 0 then
				a1:32 = mem32[ctx + Ctx.bit_buf]
				bcnt = 0
				mem64[ctx + Ctx.bit_buf] = bcnt
				mem32[ctx + Ctx.bit_cnt] = bcnt:32
				a0 = ctx
				invoke _put_u32
			end
		end
		ret
	end

align 4
_bs_write_vbr:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let ctx @ abi.s0, val @ abi.s1, wid @ abi.s2, mask @ abi.s3, pmask @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let chunk @ abi.t0, res @ abi.ret0
			ctx := a0
			val := a1
			wid:32 = a2:32
			a0 = 1
			a1 = wid
			a1 -= 1
			invoke _shl64
			mask = res
			pmask = mask
			pmask -= 1
			.loop:
			a0 = val
			a1 = wid
			a1 -= 1
			invoke _shr64
			chunk = val
			chunk &= pmask
			val = res
			if val ~= 0 then
				chunk |= mask
				a0 = ctx
				a1 = chunk
				a2 = wid
				invoke _bs_write_bits
				goto .loop
			end
			a0 = ctx
			a1 = chunk
			a2 = wid
			invoke _bs_write_bits
		end
		ret
	end

// _bs_enter_block(ctx, block_id, new_abbrev_w) -> ret0 = byte offset of size_word
align 4
_bs_enter_block:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx @ abi.s0, blkid @ abi.s1, neww @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0
			ctx := a0
			blkid := a1
			neww := a2
			a0 = ctx
			a1 = ABBREV_ENTER_SUBBLK
			a2:32 = mem32[ctx + Ctx.abbrev_w]
			invoke _bs_write_bits
			a0 = ctx
			a1 = blkid
			a2 = 8
			invoke _bs_write_vbr
			a0 = ctx
			a1 = neww
			a2 = 4
			invoke _bs_write_vbr
			a0 = ctx
			invoke _bs_align32
			blkid = mem64[ctx + Ctx.pos]
			a0 = ctx
			a1 = 0
			invoke _put_u32
			mem32[ctx + Ctx.abbrev_w] = neww:32
			res = blkid
		end
		ret
	end

// _bs_end_block(ctx, size_word_off, old_abbrev_w)
align 4
_bs_end_block:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx @ abi.s0, swoff @ abi.s1, oldw @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1
			ctx := a0
			swoff := a1
			oldw := a2
			a0 = ctx
			a1 = ABBREV_END_BLOCK
			a2:32 = mem32[ctx + Ctx.abbrev_w]
			invoke _bs_write_bits
			a0 = ctx
			invoke _bs_align32
			t0:32 = mem32[ctx + Ctx.ovf]
			if t0:32 == 0 then
				t0 = mem64[ctx + Ctx.pos]
				t1 = swoff
				t1 += 4
				if t0 >=u t1 then
					t0 -= t1
					t0 >>= 2
					t1 = mem64[ctx + Ctx.out]
					t1 += swoff
					mem32[t1] = t0:32
				end
			end
			mem32[ctx + Ctx.abbrev_w] = oldw:32
		end
		ret
	end

align 4
_bs_rec0:
	do
		frame save abi.lr, abi.s0, abi.s1, align 16
			let ctx @ abi.s0, code @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			ctx := a0
			code := a1
			a0 = ctx
			a1 = ABBREV_UNABBREV_REC
			a2:32 = mem32[ctx + Ctx.abbrev_w]
			invoke _bs_write_bits
			a0 = ctx
			a1 = code
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = 0
			a2 = 6
			invoke _bs_write_vbr
		end
		ret
	end

align 4
_bs_rec1:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx @ abi.s0, code @ abi.s1, op0 @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			ctx := a0
			code := a1
			op0 := a2
			a0 = ctx
			a1 = ABBREV_UNABBREV_REC
			a2:32 = mem32[ctx + Ctx.abbrev_w]
			invoke _bs_write_bits
			a0 = ctx
			a1 = code
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = 1
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = op0
			a2 = 6
			invoke _bs_write_vbr
		end
		ret
	end

align 4
_bs_rec2:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let ctx @ abi.s0, code @ abi.s1, op0 @ abi.s2, op1 @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			ctx := a0
			code := a1
			op0 := a2
			op1 := a3
			a0 = ctx
			a1 = ABBREV_UNABBREV_REC
			a2:32 = mem32[ctx + Ctx.abbrev_w]
			invoke _bs_write_bits
			a0 = ctx
			a1 = code
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = 2
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = op0
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = op1
			a2 = 6
			invoke _bs_write_vbr
		end
		ret
	end

align 4
_bs_rec_str:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let ctx @ abi.s0, code @ abi.s1, strp @ abi.s2, slen @ abi.s3, idx @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			ctx := a0
			code := a1
			strp := a2
			slen := a3
			a0 = ctx
			a1 = ABBREV_UNABBREV_REC
			a2:32 = mem32[ctx + Ctx.abbrev_w]
			invoke _bs_write_bits
			a0 = ctx
			a1 = code
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = slen
			a2 = 6
			invoke _bs_write_vbr
			idx = 0
			while idx <u slen do
				a0 = ctx
				a1 = mem8[strp + idx]
				a2 = 6
				invoke _bs_write_vbr
				idx += 1
			end
		end
		ret
	end

align 4
_bs_rec_arr:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let ctx @ abi.s0, code @ abi.s1, arr @ abi.s2, cnt @ abi.s3, idx @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0
			ctx := a0
			code := a1
			arr := a2
			cnt := a3
			a0 = ctx
			a1 = ABBREV_UNABBREV_REC
			a2:32 = mem32[ctx + Ctx.abbrev_w]
			invoke _bs_write_bits
			a0 = ctx
			a1 = code
			a2 = 6
			invoke _bs_write_vbr
			a0 = ctx
			a1 = cnt
			a2 = 6
			invoke _bs_write_vbr
			idx = 0
			while idx <u cnt do
				t0 = idx
				t0 <<= 2
				t0 += arr
				a0 = ctx
				a1:32 = mem32[t0]
				a2 = 6
				invoke _bs_write_vbr
				idx += 1
			end
		end
		ret
	end

// ---- Deduplicated Immediate Pool ----
// _imm_find_or_add(ctx, imm32) -> ret0 = Value ID (V_FIXED_COUNT + pool_idx)
align 4
_imm_find_or_add:
	do
		let ctx @ abi.arg0, imm @ abi.arg1
		let pool @ abi.arg2, cnt @ abi.arg3
		let idx @ abi.t0, cur @ abi.t1, res @ abi.ret0
		pool = mem64[ctx + Ctx.imm_pool]
		cnt:32 = mem32[ctx + Ctx.imm_cnt]
		idx = 0
		while idx <u cnt do
			cur = idx
			cur <<= 2
			cur += pool
			cur:32 = mem32[cur]
			if cur:32 == imm:32 then
				res = idx
				res += BcVal.V_FIXED_COUNT
				goto .done
			end
			idx += 1
		end
		if cnt <u IMM_POOL_MAX then
			cur = cnt
			cur <<= 2
			cur += pool
			mem32[cur] = imm:32
			idx = cnt
			idx += 1
			mem32[ctx + Ctx.imm_cnt] = idx:32
			res = cnt
			res += BcVal.V_FIXED_COUNT
		else
			res = BcVal.V_C_I32_0
		end
		.done:
		ret
	end

// ---- IR Opcode -> DXIL Intrinsic Opcode Mapping ----
align 4
_dxop_for_ir:
	do
		let op @ abi.arg0, res @ abi.ret0
		match op
			when shir.SH_OP_FABS then
				res = DXOP_FABS
			when shir.SH_OP_FSAT then
				res = DXOP_FSAT
			when shir.SH_OP_FSIN, shir.SH_OP_FSIN_TURN then
				res = DXOP_FSIN
			when shir.SH_OP_FCOS, shir.SH_OP_FCOS_TURN then
				res = DXOP_FCOS
			when shir.SH_OP_FEXP2 then
				res = DXOP_FEXP2
			when shir.SH_OP_FFRACT then
				res = DXOP_FFRC
			when shir.SH_OP_FLOG2 then
				res = DXOP_FLOG2
			when shir.SH_OP_FSQRT then
				res = DXOP_FSQRT
			when shir.SH_OP_FRSQ then
				res = DXOP_FRSQRT
			when shir.SH_OP_FFLOOR then
				res = DXOP_FFLOOR
			when shir.SH_OP_DDX then
				res = DXOP_DDX
			when shir.SH_OP_DDY then
				res = DXOP_DDY
			when shir.SH_OP_FMAX, shir.SH_OP_FMAX_IMM then
				res = DXOP_FMAX
			when shir.SH_OP_FMIN, shir.SH_OP_FMIN_IMM then
				res = DXOP_FMIN
			when shir.SH_OP_FMA, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK, shir.SH_OP_FNMA then
				res = DXOP_FMA
			else
				res = 0
		end
		ret
	end

// ---- IR Compare (cmp | (cmptype << 8)) -> LLVM ICMP/FCMP Predicate ----
align 4
_cmp_pred:
	do
		let imm @ abi.arg0, cty @ abi.t0, cmp @ abi.t1, res @ abi.ret0
		cmp = imm
		cmp &= 0xFF
		cty = imm
		cty >>= 8
		cty &= 0xFF
		if cty == shir.SH_CMPTYPE_F32 then
			match cmp
				when shir.SH_CMP_LT then
					res = FCMP_OLT
				when shir.SH_CMP_LE then
					res = FCMP_OLE
				when shir.SH_CMP_GT then
					res = FCMP_OGT
				when shir.SH_CMP_GE then
					res = FCMP_OGE
				when shir.SH_CMP_EQ then
					res = FCMP_OEQ
				else
					res = FCMP_ONE
			end
		elseif cty == shir.SH_CMPTYPE_S32 then
			match cmp
				when shir.SH_CMP_LT then
					res = ICMP_SLT
				when shir.SH_CMP_LE then
					res = ICMP_SLE
				when shir.SH_CMP_GT then
					res = ICMP_SGT
				when shir.SH_CMP_GE then
					res = ICMP_SGE
				when shir.SH_CMP_EQ then
					res = ICMP_EQ
				else
					res = ICMP_NE
			end
		else
			match cmp
				when shir.SH_CMP_LT then
					res = ICMP_ULT
				when shir.SH_CMP_LE then
					res = ICMP_ULE
				when shir.SH_CMP_GT then
					res = ICMP_UGT
				when shir.SH_CMP_GE then
					res = ICMP_UGE
				when shir.SH_CMP_EQ then
					res = ICMP_EQ
				else
					res = ICMP_NE
			end
		end
		ret
	end

// ---- VALUE_SYMTAB Entry Helper: _vst_entry(ctx, val_id, str_ptr, str_len) ----
align 4
_vst_entry:
	do
		frame save abi.lr, abi.s0, abi.s1, locals(buf: u32[36]), align 16
			let ctx @ abi.s0, cnt @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			ctx := a0
			cnt = a3
			if cnt >u 35 then
				cnt = 35
			end
			addr_stack @t0, frame.buf
			mem32[t0] = a1:32
			a1 = 0
			while a1 <u cnt do
				t1 = mem8[a2 + a1]
				a0 = a1
				a0 += 1
				a0 <<= 2
				a0 += t0
				mem32[a0] = t1:32
				a1 += 1
			end
			a0 = ctx
			a1 = VST_ENTRY
			addr_stack @a2, frame.buf
			a3 = cnt
			a3 += 1
			invoke _bs_rec_arr
		end
		ret
	end

// ---- DXBC MD5-Variant Digest ----
align 4
_md5_t_tbl:
	dword 0xD76AA478, 0xE8C7B756, 0x242070DB, 0xC1BDCEEE
	dword 0xF57C0FAF, 0x4787C62A, 0xA8304613, 0xFD469501
	dword 0x698098D8, 0x8B44F7AF, 0xFFFF5BB1, 0x895CD7BE
	dword 0x6B901122, 0xFD987193, 0xA679438E, 0x49B40821
	dword 0xF61E2562, 0xC040B340, 0x265E5A51, 0xE9B6C7AA
	dword 0xD62F105D, 0x02441453, 0xD8A1E681, 0xE7D3FBC8
	dword 0x21E1CDE6, 0xC33707D6, 0xF4D50D87, 0x455A14ED
	dword 0xA9E3E905, 0xFCEFA3F8, 0x676F02D9, 0x8D2A4C8A
	dword 0xFFFA3942, 0x8771F681, 0x6D9D6122, 0xFDE5380C
	dword 0xA4BEEA44, 0x4BDECFA9, 0xF6BB4B60, 0xBEBFBC70
	dword 0x289B7EC6, 0xEAA127FA, 0xD4EF3085, 0x04881D05
	dword 0xD9D4D039, 0xE6DB99E5, 0x1FA27CF8, 0xC4AC5665
	dword 0xF4292244, 0x432AFF97, 0xAB9423A7, 0xFC93A039
	dword 0x655B59C3, 0x8F0CCC92, 0xFFEFF47D, 0x85845DD1
	dword 0x6FA87E4F, 0xFE2CE6E0, 0xA3014314, 0x4E0811A1
	dword 0xF7537E82, 0xBD3AF235, 0x2AD7D2BB, 0xEB86D391

_md5_s_tbl:
	byte 7, 12, 17, 22
	byte 5, 9, 14, 20
	byte 4, 11, 16, 23
	byte 6, 10, 15, 21

	// _md5_compress(state_u32x4*, blk_u8x64*)
	align 4
_md5_compress:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u64, blk: u64, ttbl: u64, stbl: u64, idx: u32, _pad: u32), align 16
			let st_in @ abi.arg0, blk_in @ abi.arg1
			let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, vf @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, wg @ abi.arg2, sh @ abi.arg3, res @ abi.ret0
			mem64[stack + frame.st] = st_in
			mem64[stack + frame.blk] = blk_in
			addr.near @t0, _md5_t_tbl
			mem64[stack + frame.ttbl] = t0
			addr.near @t0, _md5_s_tbl
			mem64[stack + frame.stbl] = t0

			va:32 = mem32[st_in + 0]
			vb:32 = mem32[st_in + 4]
			vc:32 = mem32[st_in + 8]
			vd:32 = mem32[st_in + 12]

			t0:32 = 0
			mem32[stack + frame.idx] = t0:32
			.rnd_loop:
			t0:32 = mem32[stack + frame.idx]
			if t0 >=u 64 then
				goto .rnd_done
			end
			if t0 <u 16 then
				vf:32 = vb:32
				vf:32 &= vc:32
				t1:32 = vb:32
				t1:32 = ~t1:32
				t1:32 &= vd:32
				vf:32 |= t1:32
				wg = t0
				sh = t0
				sh &= 3
			else
				if t0 <u 32 then
					vf:32 = vd:32
					vf:32 &= vb:32
					t1:32 = vd:32
					t1:32 = ~t1:32
					t1:32 &= vc:32
					vf:32 |= t1:32
					// g = (5*i + 1) & 15
					wg = t0
					wg <<= 2
					wg += t0
					wg += 1
					wg &= 15
					sh = t0
					sh &= 3
					sh += 4
				else
					if t0 <u 48 then
						vf:32 = vb:32
						vf:32 ^= vc:32
						vf:32 ^= vd:32
						// g = (3*i + 5) & 15
						wg = t0
						wg <<= 1
						wg += t0
						wg += 5
						wg &= 15
						sh = t0
						sh &= 3
						sh += 8
					else
						vf:32 = vd:32
						vf:32 = ~vf:32
						vf:32 |= vb:32
						vf:32 ^= vc:32
						// g = (7*i) & 15
						wg = t0
						wg <<= 3
						wg -= t0
						wg &= 15
						sh = t0
						sh &= 3
						sh += 12
					end
				end
			end

			// vf = A + F + T[i] + M[g]
			vf:32 += va:32
			t1 = t0
			t1 <<= 2
			t0 = mem64[stack + frame.ttbl]
			t1 += t0
			t1:32 = mem32[t1]
			vf:32 += t1:32
			t1 = wg
			t1 <<= 2
			t0 = mem64[stack + frame.blk]
			t1 += t0
			t1:32 = mem32[t1]
			vf:32 += t1:32

			// Rotate left vf by S[sh]
			t1 = mem64[stack + frame.stbl]
			sh = mem8[t1 + sh]
			st_in:32 = vf:32
			blk_in = sh
			invoke _rol32
			t0:32 = res:32
			t0:32 += vb:32

			// Rotate state: A=D, D=C, C=B, B=B+rot
			va:32 = vd:32
			vd:32 = vc:32
			vc:32 = vb:32
			vb:32 = t0:32

			t0:32 = mem32[stack + frame.idx]
			t0 += 1
			mem32[stack + frame.idx] = t0:32
			goto .rnd_loop

			.rnd_done:
			st_in = mem64[stack + frame.st]
			t0:32 = mem32[st_in + 0]
			t0:32 += va:32
			mem32[st_in + 0] = t0:32
			t0:32 = mem32[st_in + 4]
			t0:32 += vb:32
			mem32[st_in + 4] = t0:32
			t0:32 = mem32[st_in + 8]
			t0:32 += vc:32
			mem32[st_in + 8] = t0:32
			t0:32 = mem32[st_in + 12]
			t0:32 += vd:32
			mem32[st_in + 12] = t0:32
		end
		ret
	end

// _dxbc_md5_patch(out_buf*, total_size)
// Computes DXBC MD5-variant over out_buf[20..total_size) and writes 16B digest at out_buf[4..20).
align 4
_dxbc_md5_patch:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(state: u32[4], blk: u8[64]), align 16
			let out @ abi.s0, byte_len @ abi.s1, ptr @ abi.s2, rem @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
			out := a0
			if a1 <u 20 then
				goto .done
			end
			byte_len = a1
			byte_len -= 20
			ptr = out
			ptr += 20
			rem = byte_len

			// Standard MD5 IV
			movi @t0, 0x67452301
			mem32[stack + frame.state + 0] = t0:32
			movi @t0, 0xEFCDAB89
			mem32[stack + frame.state + 4] = t0:32
			movi @t0, 0x98BADCFE
			mem32[stack + frame.state + 8] = t0:32
			movi @t0, 0x10325476
			mem32[stack + frame.state + 12] = t0:32

			// Compress all complete 64-byte blocks
			while rem >=u 64 do
				addr_stack @a0, frame.state
				a1 = ptr
				invoke _md5_compress
				ptr += 64
				rem -= 64
			end

			// Zero final block buffer
			addr_stack @a0, frame.blk
			t0 = 0
			t1 = 0
			while t0 <u 64 do
				mem64[a0 + t0] = t1
				t0 += 8
			end

			// Microsoft DXBC RetailHash MD5-variant final-block padding
			if rem >=u 56 then
				t0 = 0
				while t0 <u rem do
					t1 = mem8[ptr + t0]
					mem8[a0 + t0] = t1
					t0 += 1
				end
				t1 = 0x80
				mem8[a0 + rem] = t1
				addr_stack @a0, frame.state
				addr_stack @a1, frame.blk
				invoke _md5_compress
				addr_stack @a0, frame.blk
				t0 = 0
				t1 = 0
				while t0 <u 64 do
					mem64[a0 + t0] = t1
					t0 += 8
				end
				t0:32 = byte_len:32
				t0:32 <<= 3
				mem32[a0 + 0] = t0:32
				t0:32 = byte_len:32
				t0:32 <<= 1
				t0:32 |= 1
				mem32[a0 + 60] = t0:32
				addr_stack @a0, frame.state
				addr_stack @a1, frame.blk
				invoke _md5_compress
			else
				// Single final block: [0..4)=byte_len<<3, [4..4+rem)=tail, [4+rem]=0x80, [60..64)=(byte_len<<1)|1
				t0:32 = byte_len:32
				t0:32 <<= 3
				mem32[a0 + 0] = t0:32
				t0 = 0
				while t0 <u rem do
					t1 = mem8[ptr + t0]
					a1 = t0
					a1 += 4
					mem8[a0 + a1] = t1
					t0 += 1
				end
				a1 = rem
				a1 += 4
				t1 = 0x80
				mem8[a0 + a1] = t1
				t0:32 = byte_len:32
				t0:32 <<= 1
				t0:32 |= 1
				mem32[a0 + 60] = t0:32
				addr_stack @a0, frame.state
				addr_stack @a1, frame.blk
				invoke _md5_compress
			end

			// Write 16-byte digest to out[4..20)
			t0:32 = mem32[stack + frame.state + 0]
			mem32[out + 4] = t0:32
			t0:32 = mem32[stack + frame.state + 4]
			mem32[out + 8] = t0:32
			t0:32 = mem32[stack + frame.state + 8]
			mem32[out + 12] = t0:32
			t0:32 = mem32[stack + frame.state + 12]
			mem32[out + 16] = t0:32
			.done:
		end
		ret
	end

// ---- Signature String Constants ----
_s_pos:       byte "POSITION", 0
_s_sv_pos:    byte "SV_Position", 0
_s_col:       byte "COLOR", 0
_s_uv:        byte "TEXCOORD", 0
_s_sv_tgt:    byte "SV_Target", 0

// ---- ISG1 / OSG1 Chunk Emitter ----
// _emit_sig_chunk(ctx, is_output: 0=ISG1, 1=OSG1)
align 4
_emit_sig_chunk:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let ctx @ abi.s0, is_out @ abi.s1, sz_off @ abi.s2, stg @ abi.s3, idx @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			ctx := a0
			is_out := a1
			stg:32 = mem32[ctx + Ctx.stage]

			// Chunk FourCC + placeholder size
			a0 = ctx
			if is_out == 0 then
				movi @a1, FOURCC_ISG1
			else
				movi @a1, FOURCC_OSG1
			end
			invoke _put_u32
			sz_off = mem64[ctx + Ctx.pos]
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// Compute shaders have empty ISG1 & OSG1
			if stg == shir.SH_STAGE_COMPUTE then
				a0 = ctx
				a1 = 0
				invoke _put_u32
				a0 = ctx
				a1 = 8
				invoke _put_u32
				goto .patch_sz
			end

			// Fragment OSG1: SV_Target0..num_mrts-1
			if stg == shir.SH_STAGE_FRAGMENT then
				if is_out ~= 0 then
					t0:32 = mem32[ctx + Ctx.num_mrts]
					if t0 == 0 then
						t0 = 1
					end
					a0 = ctx
					a1 = t0
					invoke _put_u32
					a0 = ctx
					a1 = 8
					invoke _put_u32
					idx = 0
					.fs_out_loop:
					t0:32 = mem32[ctx + Ctx.num_mrts]
					if t0 == 0 then
						t0 = 1
					end
					if idx >=u t0 then
						goto .fs_out_done
					end
					// Stream=0
					a0 = ctx
					a1 = 0
					invoke _put_u32
					// SemanticNameOffset = 8 + num_mrts * 32
					t1:32 = mem32[ctx + Ctx.num_mrts]
					if t1 == 0 then
						t1 = 1
					end
					t1 <<= 5
					t1 += 8
					a0 = ctx
					a1 = t1
					invoke _put_u32
					// SemanticIndex = idx
					a0 = ctx
					a1 = idx
					invoke _put_u32
					// SystemValue = 64 (D3D_NAME_TARGET)
					a0 = ctx
					a1 = SYSVAL_TARGET
					invoke _put_u32
					// CompType: check MRT fmt
					a0:32 = mem32[ctx + Ctx.mrt_fmts_packed]
					a1 = idx
					a1 <<= 1
					invoke _shr64
					t1 = res
					t1 &= 3
					a0 = ctx
					if t1 == shir.SH_MRT_FMT_R32U then
						a1 = COMP_UINT32
					else
						a1 = COMP_FLOAT32
					end
					invoke _put_u32
					// Register = idx
					a0 = ctx
					a1 = idx
					invoke _put_u32
					// Mask + NeverWritesMask (0x0E01 for R32U, 0x000F for RGBA)
					a0:32 = mem32[ctx + Ctx.mrt_fmts_packed]
					a1 = idx
					a1 <<= 1
					invoke _shr64
					t1 = res
					t1 &= 3
					a0 = ctx
					if t1 == shir.SH_MRT_FMT_R32U then
						a1 = 0x0E01
					else
						a1 = 0x000F
					end
					invoke _put_u32
					// MinPrecision = 0
					a0 = ctx
					a1 = 0
					invoke _put_u32
					idx += 1
					goto .fs_out_loop
					.fs_out_done:
					a0 = ctx
					addr.near @a1, _s_sv_tgt
					a2 = 10
					invoke _put_bytes
					a0 = ctx
					invoke _put_pad4
					goto .patch_sz
				end
			end

			// VS ISG1 ("POSITION","COLOR","TEXCOORD") or VS OSG1 / FS ISG1 ("SV_Position","COLOR","TEXCOORD")
			a0 = ctx
			a1 = 3
			invoke _put_u32
			a0 = ctx
			a1 = 8
			invoke _put_u32

			// Element 0
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = 104
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			if stg == shir.SH_STAGE_VERTEX then
				if is_out == 0 then
					a1 = SYSVAL_NONE
				else
					a1 = SYSVAL_POS
				end
			else
				a1 = SYSVAL_POS
			end
			invoke _put_u32
			a0 = ctx
			a1 = COMP_FLOAT32
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = 0x0F
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// Element 1: COLOR
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			if stg == shir.SH_STAGE_VERTEX then
				if is_out == 0 then
					a1 = 113
				else
					a1 = 116
				end
			else
				a1 = 116
			end
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = SYSVAL_NONE
			invoke _put_u32
			a0 = ctx
			a1 = COMP_FLOAT32
			invoke _put_u32
			a0 = ctx
			a1 = 1
			invoke _put_u32
			a0 = ctx
			a1 = 0x0F
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// Element 2: TEXCOORD
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			if stg == shir.SH_STAGE_VERTEX then
				if is_out == 0 then
					a1 = 119
				else
					a1 = 122
				end
			else
				a1 = 122
			end
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = SYSVAL_NONE
			invoke _put_u32
			a0 = ctx
			a1 = COMP_FLOAT32
			invoke _put_u32
			a0 = ctx
			a1 = 2
			invoke _put_u32
			a0 = ctx
			a1 = 0x0F
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// Emit string table
			a0 = ctx
			if stg == shir.SH_STAGE_VERTEX then
				if is_out == 0 then
					addr.near @a1, _s_pos
					a2 = 9
				else
					addr.near @a1, _s_sv_pos
					a2 = 12
				end
			else
				addr.near @a1, _s_sv_pos
				a2 = 12
			end
			invoke _put_bytes
			a0 = ctx
			addr.near @a1, _s_col
			a2 = 6
			invoke _put_bytes
			a0 = ctx
			addr.near @a1, _s_uv
			a2 = 9
			invoke _put_bytes
			a0 = ctx
			invoke _put_pad4

			.patch_sz:
			t0:32 = mem32[ctx + Ctx.ovf]
			if t0:32 == 0 then
				t0 = mem64[ctx + Ctx.pos]
				t1 = sz_off
				t1 += 4
				t0 -= t1
				t1 = mem64[ctx + Ctx.out]
				t1 += sz_off
				mem32[t1] = t0:32
			end
		end
		ret
	end

// ---- PSV0 Chunk Emitter (PSVRuntimeInfo2 + PSVResourceBindInfo0[]) ----
align 4
_emit_psv_chunk:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let ctx @ abi.s0, sz_off @ abi.s1, stg @ abi.s2, res_cnt @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
			ctx := a0
			stg:32 = mem32[ctx + Ctx.stage]

			// FourCC + placeholder size
			a0 = ctx
			movi @a1, FOURCC_PSV0
			invoke _put_u32
			sz_off = mem64[ctx + Ctx.pos]
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// PSVRuntimeInfoSize = 48 (PSVRuntimeInfo2)
			a0 = ctx
			a1 = 48
			invoke _put_u32

			// PSVRuntimeInfo0 (24 bytes)
			a0 = ctx
			if stg == shir.SH_STAGE_VERTEX then
				a1 = 1
			else
				a1 = 0
			end
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			movi @a1, 0xFFFFFFFF
			invoke _put_u32

			// PSVRuntimeInfo1 (+24..+35 = 12 bytes)
			a0 = ctx
			if stg == shir.SH_STAGE_COMPUTE then
				a1 = KIND_COMPUTE
			elseif stg == shir.SH_STAGE_VERTEX then
				a1 = KIND_VERTEX
			else
				a1 = KIND_PIXEL
			end
			invoke _put_u32
			t0 = 0
			if stg == shir.SH_STAGE_VERTEX then
				movi @t0, 0x03000303
			elseif stg == shir.SH_STAGE_FRAGMENT then
				t1:32 = mem32[ctx + Ctx.num_mrts]
				if t1 == 0 then
					t1 = 1
				end
				t1 <<= 8
				movi @t0, 0x03000003
				t0 |= t1
			end
			a0 = ctx
			a1 = t0
			invoke _put_u32
			t0 = 0
			if stg == shir.SH_STAGE_VERTEX then
				t0 = 3
			elseif stg == shir.SH_STAGE_FRAGMENT then
				t0:32 = mem32[ctx + Ctx.num_mrts]
				if t0 == 0 then
					t0 = 1
				end
			end
			a0 = ctx
			a1 = t0
			invoke _put_u32

			// PSVRuntimeInfo2 (+36..+47 = 12 bytes): NumThreadsX, NumThreadsY, NumThreadsZ
			a0 = ctx
			a1:32 = mem32[ctx + Ctx.local_x]
			invoke _put_u32
			a0 = ctx
			a1:32 = mem32[ctx + Ctx.local_y]
			invoke _put_u32
			a0 = ctx
			a1:32 = mem32[ctx + Ctx.local_z]
			invoke _put_u32

			// Resource bindings
			res_cnt:32 = mem32[ctx + Ctx.num_bufs]
			t0:32 = mem32[ctx + Ctx.num_unifs]
			if t0 >u 0 then
				res_cnt += 1
			end
			t0:32 = mem32[ctx + Ctx.num_texs]
			res_cnt += t0
			a0 = ctx
			a1 = res_cnt
			invoke _put_u32

			if res_cnt >u 0 then
				// ResourceBindInfoSize = 24 (PSVResourceBindInfo1)
				a0 = ctx
				a1 = 24
				invoke _put_u32
				// Emit UAV entries for buf0..num_bufs-1
				stg = 0
				.uav_loop:
				t0:32 = mem32[ctx + Ctx.num_bufs]
				if stg >=u t0 then
					goto .uav_done
				end
				a0 = ctx
				a1 = PSV_RES_UAV_RAW
				invoke _put_u32
				a0 = ctx
				a1 = 0
				invoke _put_u32
				a0 = ctx
				a1 = stg
				invoke _put_u32
				a0 = ctx
				a1 = stg
				invoke _put_u32
				a0 = ctx
				a1 = PSV_KIND_RAW_BUF
				invoke _put_u32
				a0 = ctx
				a1 = 0
				invoke _put_u32
				stg += 1
				goto .uav_loop
				.uav_done:
				// Emit CBV entry if uniforms used
				t0:32 = mem32[ctx + Ctx.num_unifs]
				if t0 >u 0 then
					a0 = ctx
					a1 = PSV_RES_CBV
					invoke _put_u32
					a0 = ctx
					a1 = 0
					invoke _put_u32
					a0 = ctx
					a1 = 0
					invoke _put_u32
					a0 = ctx
					a1 = 0
					invoke _put_u32
					a0 = ctx
					a1 = PSV_KIND_CBUFFER
					invoke _put_u32
					a0 = ctx
					a1 = 0
					invoke _put_u32
				end
				// Emit SRV entries for tex0..num_texs-1
				stg = 0
				.srv_loop:
				t0:32 = mem32[ctx + Ctx.num_texs]
				if stg >=u t0 then
					goto .srv_done
				end
				a0 = ctx
				a1 = PSV_RES_SRV_RAW
				invoke _put_u32
				a0 = ctx
				a1 = 0
				invoke _put_u32
				a0 = ctx
				a1 = stg
				invoke _put_u32
				a0 = ctx
				a1 = stg
				invoke _put_u32
				a0 = ctx
				a1 = PSV_KIND_RAW_BUF
				invoke _put_u32
				a0 = ctx
				a1 = 0
				invoke _put_u32
				stg += 1
				goto .srv_loop
				.srv_done:
			end

			// PSV1+ trailing tables: StringTableSize=4 (NUL-padded), SemanticIndexTableEntries=0
			a0 = ctx
			a1 = 4
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// For VS/FS: emit PSVSignatureElement0[] (16B each) + InputOutputMap
			stg:32 = mem32[ctx + Ctx.stage]
			if stg ~= shir.SH_STAGE_COMPUTE then
				// PSVSignatureElementSize = 16
				a0 = ctx
				a1 = 16
				invoke _put_u32
				// Total sig elements = 3 input + (3 for VS, num_mrts for FS)
				res_cnt = 3
				if stg == shir.SH_STAGE_VERTEX then
					res_cnt += 3
				else
					t0:32 = mem32[ctx + Ctx.num_mrts]
					if t0 == 0 then
						t0 = 1
					end
					res_cnt += t0
				end
				stg = 0
				while stg <u res_cnt do
					a0 = ctx
					a1 = 0
					invoke _put_u32
					a0 = ctx
					a1 = 0
					invoke _put_u32
					// Rows=1, StartRow=stg, ColsAndStart=4, SemanticKind=0
					t0 = stg
					t0 <<= 8
					movi @t1, 0x00040001
					t0 |= t1
					a0 = ctx
					a1 = t0
					invoke _put_u32
					// ComponentType=3 (F32), Interp=0, DynIdx=0, Rsv=0
					a0 = ctx
					a1 = COMP_FLOAT32
					invoke _put_u32
					stg += 1
				end
				// InputOutputMap: 3 input vecs -> 1 u32 mask per output component = 4 u32s per output vec
				stg:32 = mem32[ctx + Ctx.stage]
				if stg == shir.SH_STAGE_VERTEX then
					res_cnt = 12
				else
					res_cnt:32 = mem32[ctx + Ctx.num_mrts]
					if res_cnt == 0 then
						res_cnt = 1
					end
					res_cnt <<= 2
				end
				stg = 0
				while stg <u res_cnt do
					a0 = ctx
					a1 = 0
					invoke _put_u32
					stg += 1
				end
			end

			t0:32 = mem32[ctx + Ctx.ovf]
			if t0:32 == 0 then
				t0 = mem64[ctx + Ctx.pos]
				t1 = sz_off
				t1 += 4
				t0 -= t1
				t1 = mem64[ctx + Ctx.out]
				t1 += sz_off
				mem32[t1] = t0:32
			end
		end
		ret
	end

// ---- LLVM 3.7 Bitcode Strings ----
_s_triple:       byte "dxil-ms-dx"
_s_datalayout:   byte "e-m:e-p:32:32-i1:32-i8:8-i16:16-i32:32-i64:64-f16:16-f32:32-f64:64-n8:16:32:64"
_s_ty_handle:    byte "dx.types.Handle"
_s_ty_resret_i:  byte "dx.types.ResRet.i32"
_s_ty_resret_f:  byte "dx.types.ResRet.f32"
_s_ty_resprops:  byte "dx.types.ResourceProperties"
_s_main:         byte "main"
_s_dx_ch:        byte "dx.op.createHandle"
_s_dx_ch_heap:   byte "dx.op.createHandleFromHeap"
_s_dx_annot:     byte "dx.op.annotateHandle"
_s_dx_rbload:    byte "dx.op.rawBufferLoad.i32"
_s_dx_rbstore:   byte "dx.op.rawBufferStore.i32"
_s_dx_tid:       byte "dx.op.threadId.i32"
_s_dx_bar:       byte "dx.op.barrier"
_s_dx_atom:      byte "dx.op.atomicBinOp.i32"
_s_dx_samp:      byte "dx.op.sample.f32"
_s_dx_u_f32:     byte "dx.op.unary.f32"
_s_dx_b_f32:     byte "dx.op.binary.f32"
_s_dx_t_f32:     byte "dx.op.tertiary.f32"
_s_dx_cbload:    byte "dx.op.cbufferLoadLegacy.i32"
_s_dx_ldin:      byte "dx.op.loadInput.f32"
_s_dx_stout:     byte "dx.op.storeOutput.f32"
_s_dx_discard:   byte "dx.op.discard"
_s_md_ver:       byte "dx.version"
_s_md_sm:        byte "dx.shaderModel"
_s_md_res:       byte "dx.resources"
_s_md_ep:        byte "dx.entryPoints"
_s_stg_cs:       byte "cs"
_s_stg_vs:       byte "vs"
_s_stg_ps:       byte "ps"

// ---- LLVM TYPE_BLOCK_ID_NEW (ID 17) ----
align 4
_emit_bc_types:
	do
		frame save abi.lr, abi.s0, abi.s1, locals(ops: u32[16]), align 16
			let ctx @ abi.s0, blk @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, res @ abi.ret0
			ctx := a0

			a0 = ctx
			a1 = BLK_TYPE_NEW
			a2 = 4
			invoke _bs_enter_block
			blk = res

			a0 = ctx
			a1 = TY_NUMENTRY
			a2 = BcType.T_COUNT
			invoke _bs_rec1

			// 0: void
			a0 = ctx
			a1 = TY_VOID
			invoke _bs_rec0
			// 1: i1
			a0 = ctx
			a1 = TY_INTEGER
			a2 = 1
			invoke _bs_rec1
			// 2: i8
			a0 = ctx
			a1 = TY_INTEGER
			a2 = 8
			invoke _bs_rec1
			// 3: i32
			a0 = ctx
			a1 = TY_INTEGER
			a2 = 32
			invoke _bs_rec1
			// 4: float
			a0 = ctx
			a1 = TY_FLOAT
			invoke _bs_rec0
			// 5: i32*
			a0 = ctx
			a1 = TY_POINTER
			a2 = BcType.T_I32
			a3 = 0
			invoke _bs_rec2
			// 6: i8*
			a0 = ctx
			a1 = TY_POINTER
			a2 = BcType.T_I8
			a3 = 0
			invoke _bs_rec2
			// 7: %dx.types.Handle = { i8* }
			a0 = ctx
			a1 = TY_STRUCT_NAME
			addr.near @a2, _s_ty_handle
			a3 = 15
			invoke _bs_rec_str
			a0 = ctx
			a1 = TY_STRUCT_NAMED
			a2 = 0
			a3 = BcType.T_I8_PTR
			invoke _bs_rec2
			// 8: %dx.types.ResRet.i32
			a0 = ctx
			a1 = TY_STRUCT_NAME
			addr.near @a2, _s_ty_resret_i
			a3 = 19
			invoke _bs_rec_str
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 4] = t0:32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			mem32[a2 + 16] = t0:32
			mem32[a2 + 20] = t0:32
			a0 = ctx
			a1 = TY_STRUCT_NAMED
			a3 = 6
			invoke _bs_rec_arr
			// 9: %dx.types.ResRet.f32
			a0 = ctx
			a1 = TY_STRUCT_NAME
			addr.near @a2, _s_ty_resret_f
			a3 = 19
			invoke _bs_rec_str
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 4] = t0:32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			mem32[a2 + 16] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 20] = t0:32
			a0 = ctx
			a1 = TY_STRUCT_NAMED
			a3 = 6
			invoke _bs_rec_arr
			// 10: %dx.types.ResourceProperties
			a0 = ctx
			a1 = TY_STRUCT_NAME
			addr.near @a2, _s_ty_resprops
			a3 = 27
			invoke _bs_rec_str
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 4] = t0:32
			mem32[a2 + 8] = t0:32
			a0 = ctx
			a1 = TY_STRUCT_NAMED
			a3 = 3
			invoke _bs_rec_arr
			// 11: void ()
			a0 = ctx
			a1 = TY_FUNCTION
			a2 = 0
			a3 = BcType.T_VOID
			invoke _bs_rec2
			// 12: T_FN_CREATE_HANDLE
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_I8
			mem32[a2 + 12] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 16] = t0:32
			mem32[a2 + 20] = t0:32
			t0:32 = BcType.T_I1
			mem32[a2 + 24] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 7
			invoke _bs_rec_arr
			// 13: T_FN_HANDLE_HEAP
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			t0:32 = BcType.T_I1
			mem32[a2 + 16] = t0:32
			mem32[a2 + 20] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 6
			invoke _bs_rec_arr
			// 14: T_FN_ANNOT_HANDLE
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 12] = t0:32
			t0:32 = BcType.T_RESPROPS
			mem32[a2 + 16] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 5
			invoke _bs_rec_arr
			// 15: T_FN_RAWBUF_LOAD
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_RESRET_I32
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 12] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 16] = t0:32
			mem32[a2 + 20] = t0:32
			t0:32 = BcType.T_I8
			mem32[a2 + 24] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 28] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 8
			invoke _bs_rec_arr
			// 16: T_FN_RAWBUF_STORE
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_VOID
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 12] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 16] = t0:32
			mem32[a2 + 20] = t0:32
			mem32[a2 + 24] = t0:32
			mem32[a2 + 28] = t0:32
			mem32[a2 + 32] = t0:32
			mem32[a2 + 36] = t0:32
			t0:32 = BcType.T_I8
			mem32[a2 + 40] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 44] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 12
			invoke _bs_rec_arr
			// 17: T_FN_THREAD_ID
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 4] = t0:32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 4
			invoke _bs_rec_arr
			// 18: T_FN_BARRIER
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_VOID
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 4
			invoke _bs_rec_arr
			// 19: T_FN_ATOMIC_BINOP
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 4] = t0:32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 12] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 16] = t0:32
			mem32[a2 + 20] = t0:32
			mem32[a2 + 24] = t0:32
			mem32[a2 + 28] = t0:32
			mem32[a2 + 32] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 9
			invoke _bs_rec_arr
			// 20: T_FN_SAMPLE
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_RESRET_F32
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 12] = t0:32
			mem32[a2 + 16] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 20] = t0:32
			mem32[a2 + 24] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 7
			invoke _bs_rec_arr
			// 21: T_FN_UNARY_F32
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 12] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 4
			invoke _bs_rec_arr
			// 22: T_FN_BINARY_F32
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 12] = t0:32
			mem32[a2 + 16] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 5
			invoke _bs_rec_arr
			// 23: T_FN_TERTIARY_F32
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 12] = t0:32
			mem32[a2 + 16] = t0:32
			mem32[a2 + 20] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 6
			invoke _bs_rec_arr
			// 24: T_FN_CBUF_LOAD
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 4] = t0:32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_HANDLE
			mem32[a2 + 12] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 16] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 5
			invoke _bs_rec_arr
			// 25: T_FN_LOAD_IN
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			mem32[a2 + 16] = t0:32
			t0:32 = BcType.T_I8
			mem32[a2 + 20] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 24] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 7
			invoke _bs_rec_arr
			// 26: T_FN_STORE_OUT
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_VOID
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			mem32[a2 + 16] = t0:32
			t0:32 = BcType.T_I8
			mem32[a2 + 20] = t0:32
			t0:32 = BcType.T_F32
			mem32[a2 + 24] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 7
			invoke _bs_rec_arr
			// 27: T_FN_DISCARD = void (i32, i1)
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_VOID
			mem32[a2 + 4] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 8] = t0:32
			t0:32 = BcType.T_I1
			mem32[a2 + 12] = t0:32
			a0 = ctx
			a1 = TY_FUNCTION
			a3 = 4
			invoke _bs_rec_arr
			// 28: metadata
			a0 = ctx
			a1 = TY_METADATA
			invoke _bs_rec0
			// 28: void ()* (pointer to main function type)
			a0 = ctx
			a1 = TY_POINTER
			a2 = BcType.T_FN_MAIN
			a3 = 0
			invoke _bs_rec2

			a0 = ctx
			a1 = blk
			a2 = 3
			invoke _bs_end_block
		end
		ret
	end

// ---- LLVM CONSTANTS_BLOCK (ID 11) ----
align 4
_emit_bc_consts:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let ctx @ abi.s0, blk @ abi.s1, idx @ abi.s2, pool @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, res @ abi.ret0
			ctx := a0

			a0 = ctx
			a1 = BLK_CONSTANTS
			a2 = 4
			invoke _bs_enter_block
			blk = res

			// i32 constants (Value IDs 16..28)
			a0 = ctx
			a1 = CST_SETTYPE
			a2 = BcType.T_I32
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 0
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 1 << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 2 << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 4 << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 6 << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_RAWBUF_LOAD << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_RAWBUF_STORE << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_CREATE_HANDLE << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_HANDLE_FROM_HEAP << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_ANNOTATE_HANDLE << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_THREAD_ID << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_BARRIER << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_ATOMIC_BINOP << 1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = DXOP_SAMPLE << 1
			invoke _bs_rec1

			// i1 constants (29..30)
			a0 = ctx
			a1 = CST_SETTYPE
			a2 = BcType.T_I1
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 0
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 1 << 1
			invoke _bs_rec1

			// i8 constant (31: 1)
			a0 = ctx
			a1 = CST_SETTYPE
			a2 = BcType.T_I8
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_INTEGER
			a2 = 1 << 1
			invoke _bs_rec1

			// float constants (32: 0.0, 33: 1.0)
			a0 = ctx
			a1 = CST_SETTYPE
			a2 = BcType.T_F32
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_FLOAT
			a2 = 0
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_FLOAT
			movi @a2, 0x3F800000
			invoke _bs_rec1

			// ResourceProperties constant (34: { i32 4, i32 0 })
			a0 = ctx
			a1 = CST_SETTYPE
			a2 = BcType.T_RESPROPS
			invoke _bs_rec1
			a0 = ctx
			a1 = CST_AGGREGATE
			a2 = BcVal.V_C_I32_4
			a3 = BcVal.V_C_I32_0
			invoke _bs_rec2

			// Deduplicated imm32 pool constants (Value IDs 35 .. 35+imm_cnt-1)
			idx:32 = mem32[ctx + Ctx.imm_cnt]
			if idx >u 0 then
				a0 = ctx
				a1 = CST_SETTYPE
				a2 = BcType.T_I32
				invoke _bs_rec1
				pool = mem64[ctx + Ctx.imm_pool]
				idx = 0
				.imm_loop:
				t0:32 = mem32[ctx + Ctx.imm_cnt]
				if idx >=u t0 then
					goto .imm_done
				end
				t0 = idx
				t0 <<= 2
				t0 += pool
				a0 = ctx
				a1 = CST_INTEGER
				a2:32 = mem32[t0]
				a2 <<= 1
				invoke _bs_rec1
				idx += 1
				goto .imm_loop
				.imm_done:
			end

			a0 = ctx
			a1 = blk
			a2 = 3
			invoke _bs_end_block
		end
		ret
	end

// ---- Function-Body IR Emission Helpers ----

// _emit_vreg_load(ctx, vreg_idx) -> ret0 = loaded i32 Value ID
align 4
_emit_vreg_load:
	do
		frame save abi.lr, abi.s0, abi.s1, locals(ops: u32[4]), align 16
			let ctx @ abi.s0, vval @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			ctx := a0
			t1:32 = mem32[ctx + Ctx.vreg_base]
			t1 += a1
			vval:32 = mem32[ctx + Ctx.next_val]
			t0 = vval
			t0 -= t1
			addr_stack @a2, frame.ops
			mem32[a2 + 0] = t0:32
			t0:32 = BcType.T_I32
			mem32[a2 + 4] = t0:32
			t0:32 = 3
			mem32[a2 + 8] = t0:32
			t0:32 = 0
			mem32[a2 + 12] = t0:32
			a0 = ctx
			a1 = FN_INST_LOAD
			a3 = 4
			invoke _bs_rec_arr
			t0 = vval
			t0 += 1
			mem32[ctx + Ctx.next_val] = t0:32
			res = vval
		end
		ret
	end

// _emit_vreg_store(ctx, vreg_idx, val_id)
align 4
_emit_vreg_store:
	do
		frame save abi.lr, abi.s0, locals(ops: u32[4]), align 16
			let ctx @ abi.s0
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			ctx := a0
			t0:32 = mem32[ctx + Ctx.next_val]
			t1:32 = mem32[ctx + Ctx.vreg_base]
			t1 += a1
			a1 = t0
			a1 -= t1
			addr_stack @a3, frame.ops
			mem32[a3 + 0] = a1:32
			a1 = t0
			a1 -= a2
			mem32[a3 + 4] = a1:32
			t1:32 = 3
			mem32[a3 + 8] = t1:32
			t1:32 = 0
			mem32[a3 + 12] = t1:32
			a0 = ctx
			a1 = FN_INST_STORE
			a2 = a3
			a3 = 4
			invoke _bs_rec_arr
		end
		ret
	end

// _emit_cast(ctx, src_val_id, dst_type, cast_opc) -> ret0 = new Value ID
align 4
_emit_cast:
	do
		frame save abi.lr, abi.s0, abi.s1, locals(ops: u32[4]), align 16
			let ctx @ abi.s0, nval @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, res @ abi.ret0
			ctx := a0
			nval:32 = mem32[ctx + Ctx.next_val]
			t0 = nval
			t0 -= a1
			addr_stack @a0, frame.ops
			mem32[a0 + 0] = t0:32
			mem32[a0 + 4] = a2:32
			mem32[a0 + 8] = a3:32
			a2 = a0
			a0 = ctx
			a1 = FN_INST_CAST
			a3 = 3
			invoke _bs_rec_arr
			t0 = nval
			t0 += 1
			mem32[ctx + Ctx.next_val] = t0:32
			res = nval
		end
		ret
	end

// _emit_binop(ctx, lhs_id, rhs_id, binop_code) -> ret0 = new Value ID
align 4
_emit_binop:
	do
		frame save abi.lr, abi.s0, abi.s1, locals(ops: u32[4]), align 16
			let ctx @ abi.s0, nval @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, res @ abi.ret0
			ctx := a0
			nval:32 = mem32[ctx + Ctx.next_val]
			addr_stack @a0, frame.ops
			t0 = nval
			t0 -= a1
			mem32[a0 + 0] = t0:32
			t0 = nval
			t0 -= a2
			mem32[a0 + 4] = t0:32
			mem32[a0 + 8] = a3:32
			a2 = a0
			a0 = ctx
			a1 = FN_INST_BINOP
			a3 = 3
			invoke _bs_rec_arr
			t0 = nval
			t0 += 1
			mem32[ctx + Ctx.next_val] = t0:32
			res = nval
		end
		ret
	end

// _emit_buf_handle(ctx, idx_val_id, is_bindless) -> ret0 = Handle Value ID
// In SM 6.6 / bindless mode: emits dx.op.createHandleFromHeap (218) + dx.op.annotateHandle (216).
// In SM 6.0 mode: emits dx.op.createHandle (57).
align 4
_emit_buf_handle:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ops: u32[12]), align 16
			let ctx @ abi.s0, idxv @ abi.s1, nval @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, res @ abi.ret0
			ctx := a0
			idxv := a1
			t0:32 = mem32[ctx + Ctx.sm66]
			t0 |= a2
			if t0 ~= 0 then
				// 1) dx.op.createHandleFromHeap(218, idx, i1 0, i1 0)
				nval:32 = mem32[ctx + Ctx.next_val]
				addr_stack @a2, frame.ops
				t0:32 = 0
				mem32[a2 + 0] = t0:32
				mem32[a2 + 4] = t0:32
				t0 = nval
				t0 -= BcVal.V_FN_HANDLE_HEAP
				mem32[a2 + 8] = t0:32
				t0 = nval
				t0 -= BcVal.V_C_OP_HEAP
				mem32[a2 + 12] = t0:32
				t0 = nval
				t0 -= idxv
				mem32[a2 + 16] = t0:32
				t0 = nval
				t0 -= BcVal.V_C_I1_0
				mem32[a2 + 20] = t0:32
				mem32[a2 + 24] = t0:32
				a0 = ctx
				a1 = FN_INST_CALL
				a3 = 7
				invoke _bs_rec_arr
				idxv = nval
				nval += 1
				mem32[ctx + Ctx.next_val] = nval:32

				// 2) dx.op.annotateHandle(216, handle, ResProps_UAV)
				addr_stack @a2, frame.ops
				t0:32 = 0
				mem32[a2 + 0] = t0:32
				mem32[a2 + 4] = t0:32
				t0 = nval
				t0 -= BcVal.V_FN_ANNOT_HANDLE
				mem32[a2 + 8] = t0:32
				t0 = nval
				t0 -= BcVal.V_C_OP_ANNOT
				mem32[a2 + 12] = t0:32
				t0 = nval
				t0 -= idxv
				mem32[a2 + 16] = t0:32
				t0 = nval
				t0 -= BcVal.V_C_RESPROPS_UAV
				mem32[a2 + 20] = t0:32
				a0 = ctx
				a1 = FN_INST_CALL
				a3 = 6
				invoke _bs_rec_arr
				res = nval
				nval += 1
				mem32[ctx + Ctx.next_val] = nval:32
			else
				// SM 6.0: dx.op.createHandle(57, i8 1 (UAV), idx, idx, i1 0)
				nval:32 = mem32[ctx + Ctx.next_val]
				addr_stack @a2, frame.ops
				t0:32 = 0
				mem32[a2 + 0] = t0:32
				mem32[a2 + 4] = t0:32
				t0 = nval
				t0 -= BcVal.V_FN_CREATE_HANDLE
				mem32[a2 + 8] = t0:32
				t0 = nval
				t0 -= BcVal.V_C_OP_HANDLE
				mem32[a2 + 12] = t0:32
				t0 = nval
				t0 -= BcVal.V_C_I8_1
				mem32[a2 + 16] = t0:32
				t0 = nval
				t0 -= idxv
				mem32[a2 + 20] = t0:32
				mem32[a2 + 24] = t0:32
				t0 = nval
				t0 -= BcVal.V_C_I1_0
				mem32[a2 + 28] = t0:32
				a0 = ctx
				a1 = FN_INST_CALL
				a3 = 8
				invoke _bs_rec_arr
				res = nval
				nval += 1
				mem32[ctx + Ctx.next_val] = nval:32
			end
		end
		ret
	end

// ---- Exact CF Target BB Scanner ----
// _find_cf_target(ctx: arg0, op_i: arg1, cur_bb: arg2) -> target_bb: ret0
// For IF: returns matching ELSE or ENDIF BB.
// For ELSE: returns matching ENDIF BB.
// For WHILE_COND: returns matching WHILE_END BB.
align 4
_find_cf_target:
	do
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let ctx @ abi.arg0, op_i @ abi.arg1, cur_bb @ abi.arg2
			let j @ abi.s0, cnt @ abi.s1, bb @ abi.s2, depth @ abi.s3
			let src_op @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			cnt = mem64[ctx + Ctx.ops_cnt]
			t0 = mem64[ctx + Ctx.ops_ptr]
			t1:32 = mem32[ctx + Ctx.is_v2]
			if t1:32 ~= 0 then
				t1 = op_i
				t1 <<= 4
				t0 += t1
				t1 = op_i
				t1 <<= 2
				t0 += t1
				src_op:32 = mem16[t0 + shir.ShaderIrOp2.op]
			else
				t1 = op_i
				t1 <<= 3
				t0 += t1
				src_op:32 = mem8[t0 + shir.ShaderIrOp.op]
			end
			j = op_i
			j += 1
			bb = cur_bb
			bb += 1
			depth = 0
			while j <u cnt do
				t0 = mem64[ctx + Ctx.ops_ptr]
				t1:32 = mem32[ctx + Ctx.is_v2]
				if t1:32 ~= 0 then
					t1 = j
					t1 <<= 4
					t0 += t1
					t1 = j
					t1 <<= 2
					t0 += t1
					t0:32 = mem16[t0 + shir.ShaderIrOp2.op]
				else
					t1 = j
					t1 <<= 3
					t0 += t1
					t0:32 = mem8[t0 + shir.ShaderIrOp.op]
				end
				if t0:32 == shir.SH_OP_IF then
					bb += 1
					depth += 1
				elseif t0:32 == shir.SH_OP_WHILE_BEGIN then
					bb += 1
					depth += 1
				elseif t0:32 == shir.SH_OP_WHILE_COND then
					bb += 1
				elseif t0:32 == shir.SH_OP_ELSE then
					bb += 1
					if depth == 0 then
						if src_op:32 == shir.SH_OP_IF then
							res := bb
							goto .ret
						end
					end
				elseif t0:32 == shir.SH_OP_ENDIF then
					bb += 1
					if depth == 0 then
						res := bb
						goto .ret
					end
					depth -= 1
				elseif t0:32 == shir.SH_OP_WHILE_END then
					bb += 1
					if depth == 0 then
						if src_op:32 == shir.SH_OP_WHILE_COND then
							res := bb
							goto .ret
						end
					else
						depth -= 1
					end
				end
				j += 1
			end
			res := bb
			.ret:
		end
		ret
	end

// ---- LLVM FUNCTION_BLOCK (ID 12) ----
align 4
_emit_bc_func:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(blk: u64, ops: u32[16], cur_op: u32, cur_dst: u32, cur_s0: u32, cur_s1: u32, cur_imm: u32, ended: u32, lhs: u32, _pad: u32), align 16
			let ctx @ abi.s0, op_i @ abi.s1, op_cnt @ abi.s2, v0_id @ abi.s3, v1_id @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			ctx := a0

			a0 = ctx
			a1 = BLK_FUNCTION
			a2 = 4
			invoke _bs_enter_block
			mem64[stack + frame.blk] = res

			// DECLAREBLOCKS
			a0 = ctx
			a1 = FN_DECLAREBLOCKS
			a2:32 = mem32[ctx + Ctx.num_bbs]
			invoke _bs_rec1

			// Set vreg_base = next_val = V_FIXED_COUNT + imm_cnt
			t0:32 = mem32[ctx + Ctx.imm_cnt]
			t0 += BcVal.V_FIXED_COUNT
			mem32[ctx + Ctx.vreg_base] = t0:32
			mem32[ctx + Ctx.next_val] = t0:32

			// Allocate i32 alloca for each virtual register 0..max_vreg
			t1:32 = mem32[ctx + Ctx.has_vreg]
			if t1 ~= 0 then
				op_i = 0
				op_cnt:32 = mem32[ctx + Ctx.max_vreg]
				while op_i <=u op_cnt do
					addr_stack @a2, frame.ops
					t0:32 = BcType.T_I32_PTR
					mem32[a2 + 0] = t0:32
					t0:32 = BcType.T_I32
					mem32[a2 + 4] = t0:32
					t0:32 = BcVal.V_C_I32_1
					mem32[a2 + 8] = t0:32
					t0:32 = 3
					mem32[a2 + 12] = t0:32
					a0 = ctx
					a1 = FN_INST_ALLOCA
					a3 = 4
					invoke _bs_rec_arr
					t0:32 = mem32[ctx + Ctx.next_val]
					t0 += 1
					mem32[ctx + Ctx.next_val] = t0:32
					op_i += 1
				end
			end

			t0:32 = 0
			mem32[stack + frame.ended] = t0:32
			op_i = 0
			op_cnt = mem64[ctx + Ctx.ops_cnt]
			.op_loop:
			if op_i >=u op_cnt then
				goto .op_done
			end
			// Decode ShaderIrOp (8B) or ShaderIrOp2 (20B)
			t0 = mem64[ctx + Ctx.ops_ptr]
			t1:32 = mem32[ctx + Ctx.is_v2]
			if t1:32 ~= 0 then
				// op_i * 20 = (op_i << 4) + (op_i << 2)
				t1 = op_i
				t1 <<= 4
				t0 += t1
				t1 = op_i
				t1 <<= 2
				t0 += t1
				t1 = mem16[t0 + shir.ShaderIrOp2.op]
				mem32[stack + frame.cur_op] = t1:32
				t1:32 = mem32[t0 + shir.ShaderIrOp2.dst]
				mem32[stack + frame.cur_dst] = t1:32
				t1:32 = mem32[t0 + shir.ShaderIrOp2.src0]
				mem32[stack + frame.cur_s0] = t1:32
				t1:32 = mem32[t0 + shir.ShaderIrOp2.src1]
				mem32[stack + frame.cur_s1] = t1:32
				t1:32 = mem32[t0 + shir.ShaderIrOp2.imm32]
				mem32[stack + frame.cur_imm] = t1:32
			else
				t1 = op_i
				t1 <<= 3
				t0 += t1
				t1 = mem8[t0 + shir.ShaderIrOp.op]
				mem32[stack + frame.cur_op] = t1:32
				t1 = mem8[t0 + shir.ShaderIrOp.dst]
				mem32[stack + frame.cur_dst] = t1:32
				t1 = mem8[t0 + shir.ShaderIrOp.src0]
				mem32[stack + frame.cur_s0] = t1:32
				t1 = mem8[t0 + shir.ShaderIrOp.src1]
				mem32[stack + frame.cur_s1] = t1:32
				t1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				mem32[stack + frame.cur_imm] = t1:32
			end

			t0:32 = mem32[stack + frame.cur_op]
			match t0
				when shir.SH_OP_END then
					t1:32 = mem32[ctx + Ctx.stage]
					if t1:32 ~= shir.SH_STAGE_COMPUTE then
						t1:32 = mem32[ctx + Ctx.has_vreg]
						if t1:32 ~= 0 then
							a0 = ctx
							a1 = 0
							invoke _emit_vreg_load
							a1 = res
							a0 = ctx
							a2 = BcType.T_F32
							a3 = CAST_BITCAST
							invoke _emit_cast
							v0_id = res
							a0 = ctx
							a1 = DXOP_STORE_OUTPUT
							invoke _imm_find_or_add
							mem32[stack + frame.lhs] = res:32
							v1_id:32 = mem32[ctx + Ctx.next_val]
							addr_stack @a2, frame.ops
							t0:32 = 0
							mem32[a2 + 0] = t0:32
							mem32[a2 + 4] = t0:32
							t0 = v1_id
							t0 -= BcVal.V_FN_STORE_OUT
							mem32[a2 + 8] = t0:32
							t0:32 = mem32[stack + frame.lhs]
							a3 = v1_id
							a3 -= t0
							mem32[a2 + 12] = a3:32
							t0 = v1_id
							t0 -= BcVal.V_C_I32_0
							mem32[a2 + 16] = t0:32
							mem32[a2 + 20] = t0:32
							t0 = v1_id
							t0 -= BcVal.V_C_I8_1
							mem32[a2 + 24] = t0:32
							t0 = v1_id
							t0 -= v0_id
							mem32[a2 + 28] = t0:32
							a0 = ctx
							a1 = FN_INST_CALL
							a3 = 8
							invoke _bs_rec_arr
						end
					end
					a0 = ctx
					a1 = FN_INST_RET
					invoke _bs_rec0
					t0:32 = 1
					mem32[stack + frame.ended] = t0:32

				when shir.SH_OP_MOV_IMM then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_imm]
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_MOV_REG then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_MOV_UNIFORM, shir.SH_OP_LOAD_PC_U32 then
					a0 = ctx
					a1 = BcVal.V_C_I32_0
					a2 = 0
					invoke _emit_buf_handle
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _imm_find_or_add
					v1_id = res
					a0 = ctx
					a1 = DXOP_CBUF_LOAD
					invoke _imm_find_or_add
					mem32[stack + frame.lhs] = res:32
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_CBUF_LOAD
					mem32[a2 + 8] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 12] = a3:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 20] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 6
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v0_id
					invoke _emit_vreg_store

				when shir.SH_OP_MOV_SYS then
					t1:32 = mem32[stack + frame.cur_s0]
					if t1 <u shir.SH_SYS_COMPUTE_COUNT then
						// Distinguish LOCAL_ID (95), WG_ID (94), GLOBAL_ID (93)
						if t1 <u 3 then
							a0 = ctx
							a1 = DXOP_THREAD_ID_IN_GRP
							invoke _imm_find_or_add
							v1_id = res
						elseif t1 <u 6 then
							a0 = ctx
							a1 = DXOP_GROUP_ID
							invoke _imm_find_or_add
							v1_id = res
						else
							v1_id = BcVal.V_C_OP_TID
						end
						t1:32 = mem32[stack + frame.cur_s0]
						v0_id:32 = mem32[ctx + Ctx.next_val]
						addr_stack @a2, frame.ops
						t0:32 = 0
						mem32[a2 + 0] = t0:32
						mem32[a2 + 4] = t0:32
						t0 = v0_id
						t0 -= BcVal.V_FN_THREAD_ID
						mem32[a2 + 8] = t0:32
						t0 = v0_id
						t0 -= v1_id
						mem32[a2 + 12] = t0:32
						t0 = t1
						while t0 >=u 3 do
							t0 -= 3
						end
						t0 += BcVal.V_C_I32_0
						t1 = v0_id
						t1 -= t0
						mem32[a2 + 16] = t1:32
						a0 = ctx
						a1 = FN_INST_CALL
						a3 = 5
						invoke _bs_rec_arr
						t0 = v0_id
						t0 += 1
						mem32[ctx + Ctx.next_val] = t0:32
					else
						a0 = ctx
						a1 = DXOP_LOAD_INPUT
						invoke _imm_find_or_add
						v1_id = res
						// Compute input_id = (sys - IN_POS_X) >> 2, col = (sys - IN_POS_X) & 3
						t1:32 = mem32[stack + frame.cur_s0]
						if t1 >=u shir.SH_SYS_IN_POS_X then
							t1 -= shir.SH_SYS_IN_POS_X
						else
							t1 = 0
						end
						a0 = ctx
						a1 = t1
						a1 >>= 2
						invoke _imm_find_or_add
						mem32[stack + frame.cur_imm] = res:32
						v0_id:32 = mem32[ctx + Ctx.next_val]
						addr_stack @a2, frame.ops
						t0:32 = 0
						mem32[a2 + 0] = t0:32
						mem32[a2 + 4] = t0:32
						t0 = v0_id
						t0 -= BcVal.V_FN_LOAD_IN
						mem32[a2 + 8] = t0:32
						t0 = v0_id
						t0 -= v1_id
						mem32[a2 + 12] = t0:32
						t1:32 = mem32[stack + frame.cur_imm]
						t0 = v0_id
						t0 -= t1
						mem32[a2 + 16] = t0:32
						t0 = v0_id
						t0 -= BcVal.V_C_I32_0
						mem32[a2 + 20] = t0:32
						t0 = v0_id
						t0 -= BcVal.V_C_I8_1
						mem32[a2 + 24] = t0:32
						t0 = v0_id
						t0 -= BcVal.V_C_I32_0
						mem32[a2 + 28] = t0:32
						a0 = ctx
						a1 = FN_INST_CALL
						a3 = 8
						invoke _bs_rec_arr
						t0 = v0_id
						t0 += 1
						mem32[ctx + Ctx.next_val] = t0:32
						a0 = ctx
						a1 = v0_id
						a2 = BcType.T_I32
						a3 = CAST_BITCAST
						invoke _emit_cast
						v0_id = res
					end
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v0_id
					invoke _emit_vreg_store

				when shir.SH_OP_BARY_F then
					// Fragment interpolated varying slot (0..15) -> dx.op.loadInput(4, input_id=slot>>2, row=0, col=slot&3, undef)
					a0 = ctx
					a1 = DXOP_LOAD_INPUT
					invoke _imm_find_or_add
					v1_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					a1 >>= 2
					invoke _imm_find_or_add
					mem32[stack + frame.cur_imm] = res:32
					v0_id:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = v0_id
					t0 -= BcVal.V_FN_LOAD_IN
					mem32[a2 + 8] = t0:32
					t0 = v0_id
					t0 -= v1_id
					mem32[a2 + 12] = t0:32
					t1:32 = mem32[stack + frame.cur_imm]
					t0 = v0_id
					t0 -= t1
					mem32[a2 + 16] = t0:32
					t0 = v0_id
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 20] = t0:32
					t0 = v0_id
					t0 -= BcVal.V_C_I8_1
					mem32[a2 + 24] = t0:32
					t0 = v0_id
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 28] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 8
					invoke _bs_rec_arr
					t0 = v0_id
					t0 += 1
					mem32[ctx + Ctx.next_val] = t0:32
					a0 = ctx
					a1 = v0_id
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32 then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					v1_id = res
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_ADD_U32 then
						a3 = BINOP_ADD
					elseif t0 == shir.SH_OP_SUB_U32 then
						a3 = BINOP_SUB
					elseif t0 == shir.SH_OP_MUL_U32 then
						a3 = BINOP_MUL
					elseif t0 == shir.SH_OP_AND_U32 then
						a3 = BINOP_AND
					elseif t0 == shir.SH_OP_OR_U32 then
						a3 = BINOP_OR
					else
						a3 = BINOP_XOR
					end
					a0 = ctx
					a1 = v0_id
					a2 = v1_id
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM, shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_imm]
					invoke _imm_find_or_add
					v1_id = res
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_SHL_U32_IMM then
						a3 = BINOP_SHL
					elseif t0 == shir.SH_OP_SHR_U32_IMM then
						a3 = BINOP_LSHR
					elseif t0 == shir.SH_OP_SHR_S32_IMM then
						a3 = BINOP_ASHR
					elseif t0 == shir.SH_OP_ADD_U32_IMM then
						a3 = BINOP_ADD
					elseif t0 == shir.SH_OP_AND_U32_IMM then
						a3 = BINOP_AND
					else
						a3 = BINOP_OR
					end
					a0 = ctx
					a1 = v0_id
					a2 = v1_id
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_LOAD_U32, shir.SH_OP_LOAD_BINDLESS_U32, shir.SH_OP_LOAD_BDA_U32 then
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_LOAD_BINDLESS_U32 then
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_s0]
						invoke _emit_vreg_load
						a1 = res
						a0 = ctx
						a2 = 1
						invoke _emit_buf_handle
					else
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_s0]
						invoke _imm_find_or_add
						a1 = res
						a0 = ctx
						a2 = 0
						invoke _emit_buf_handle
					end
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					v1_id = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_RAWBUF_LOAD
					mem32[a2 + 8] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_OP_LOAD
					mem32[a2 + 12] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 20] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 24] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I8_1
					mem32[a2 + 28] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_4
					mem32[a2 + 32] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 9
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1 = FN_INST_EXTRACTVAL
					a2 = t1
					a2 -= v0_id
					a3 = 0
					invoke _bs_rec2
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v0_id
					invoke _emit_vreg_store

				when shir.SH_OP_STORE_U32, shir.SH_OP_STORE_BINDLESS_U32, shir.SH_OP_STORE_BDA_U32 then
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_STORE_BINDLESS_U32 then
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_dst]
						invoke _emit_vreg_load
						a1 = res
						a0 = ctx
						a2 = 1
						invoke _emit_buf_handle
					else
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_dst]
						invoke _imm_find_or_add
						a1 = res
						a0 = ctx
						a2 = 0
						invoke _emit_buf_handle
					end
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					mem32[stack + frame.lhs] = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					v1_id = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_RAWBUF_STORE
					mem32[a2 + 8] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_OP_STORE
					mem32[a2 + 12] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 20] = a3:32
					t0 = t1
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 24] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 28] = t0:32
					mem32[a2 + 32] = t0:32
					mem32[a2 + 36] = t0:32
					mem32[a2 + 40] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I8_1
					mem32[a2 + 44] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_4
					mem32[a2 + 48] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 13
					invoke _bs_rec_arr

				when shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v1_id = res
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_FADD then
						a3 = BINOP_ADD
					elseif t0 == shir.SH_OP_FSUB then
						a3 = BINOP_SUB
					else
						a3 = BINOP_MUL
					end
					a0 = ctx
					a1 = v0_id
					a2 = v1_id
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FRSUB_IMM then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_imm]
					invoke _imm_find_or_add
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v1_id = res
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_FADD_IMM then
						a1 = v0_id
						a2 = v1_id
						a3 = BINOP_ADD
					elseif t0 == shir.SH_OP_FSUB_IMM then
						a1 = v0_id
						a2 = v1_id
						a3 = BINOP_SUB
					elseif t0 == shir.SH_OP_FRSUB_IMM then
						a1 = v1_id
						a2 = v0_id
						a3 = BINOP_SUB
					else
						a1 = v0_id
						a2 = v1_id
						a3 = BINOP_MUL
					end
					a0 = ctx
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_FNEG, shir.SH_OP_FRCP then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v0_id = res
					t0:32 = mem32[stack + frame.cur_op]
					a0 = ctx
					if t0 == shir.SH_OP_FNEG then
						a1 = BcVal.V_C_F32_0
						a2 = v0_id
						a3 = BINOP_SUB
					else
						a1 = BcVal.V_C_F32_1
						a2 = v0_id
						a3 = BINOP_SDIV
					end
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_FABS, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FFLOOR, shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FFRACT, shir.SH_OP_DDX, shir.SH_OP_DDY, shir.SH_OP_FSAT, shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v0_id = res
					a0:32 = mem32[stack + frame.cur_op]
					invoke _dxop_for_ir
					a1 = res
					a0 = ctx
					invoke _imm_find_or_add
					v1_id = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_UNARY_F32
					mem32[a2 + 8] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 12] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 5
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1 = v0_id
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v0_id = res
					t0:32 = mem32[stack + frame.cur_op]
					if t0 >=u shir.SH_OP_FMIN_IMM then
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_imm]
						invoke _imm_find_or_add
					else
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_s1]
						invoke _emit_vreg_load
					end
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v1_id = res
					a0:32 = mem32[stack + frame.cur_op]
					invoke _dxop_for_ir
					a1 = res
					a0 = ctx
					invoke _imm_find_or_add
					mem32[stack + frame.lhs] = res:32
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_BINARY_F32
					mem32[a2 + 8] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 12] = a3:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 20] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 6
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1 = v0_id
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_FMA, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK, shir.SH_OP_FNMA then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v1_id = res
					// 3rd operand: vreg cur_imm for FMA/FNMA, immediate cur_imm for FMAMK/FMAAK
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_FMA then
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_imm]
						invoke _emit_vreg_load
					elseif t0 == shir.SH_OP_FNMA then
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_imm]
						invoke _emit_vreg_load
					else
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_imm]
						invoke _imm_find_or_add
					end
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					mem32[stack + frame.lhs] = res:32
					a0 = ctx
					a1 = DXOP_FMA
					invoke _imm_find_or_add
					a3 = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_TERTIARY_F32
					mem32[a2 + 8] = t0:32
					t0 = t1
					t0 -= a3
					mem32[a2 + 12] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 20] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 24] = a3:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 7
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1 = v0_id
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_U32_TO_F32, shir.SH_OP_S32_TO_F32 then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_U32_TO_F32 then
						a3 = CAST_UITOFP
					else
						a3 = CAST_SITOFP
					end
					invoke _emit_cast
					a1 = res
					a0 = ctx
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_F32_TO_U32, shir.SH_OP_F32_TO_S32 then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a1 = res
					a0 = ctx
					a2 = BcType.T_I32
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_F32_TO_U32 then
						a3 = CAST_FPTOUI
					else
						a3 = CAST_FPTOSI
					end
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_BARRIER then
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_BARRIER
					mem32[a2 + 8] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_OP_BARRIER
					mem32[a2 + 12] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_1
					mem32[a2 + 16] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 5
					invoke _bs_rec_arr

				when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_ADD_F32, shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_ATOMIC_BINDLESS_U32, shir.SH_OP_ATOMIC_CAS_BINDLESS then
					t0:32 = mem32[stack + frame.cur_op]
					if t0 >=u shir.SH_OP_ATOMIC_BINDLESS_U32 then
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_s0]
						invoke _emit_vreg_load
						a1 = res
						a0 = ctx
						a2 = 1
						invoke _emit_buf_handle
						v0_id = res
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_s1]
						invoke _emit_vreg_load
						v1_id = res
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_imm]
						a1 &= 0xFFFF
						invoke _emit_vreg_load
						mem32[stack + frame.lhs] = res:32
					else
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_imm]
						if t0 == shir.SH_OP_ATOMIC_CAS_U32 then
							a1 >>= 8
							a1 &= 0xFF
						end
						invoke _imm_find_or_add
						a1 = res
						a0 = ctx
						a2 = 0
						invoke _emit_buf_handle
						v0_id = res
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_s0]
						invoke _emit_vreg_load
						v1_id = res
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_s1]
						invoke _emit_vreg_load
						mem32[stack + frame.lhs] = res:32
					end
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_ATOMIC_BINOP
					mem32[a2 + 8] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_OP_ATOMIC
					mem32[a2 + 12] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 20] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 24] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 28] = t0:32
					mem32[a2 + 32] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 36] = a3:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 10
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v0_id
					invoke _emit_vreg_store

				when shir.SH_OP_SAMPLE_TEX2D, shir.SH_OP_SAMPLE_BINDLESS_2D then
					t0:32 = mem32[stack + frame.cur_op]
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_imm]
					a1 &= 0xFFFF
					invoke _imm_find_or_add
					a1 = res
					a0 = ctx
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_SAMPLE_BINDLESS_2D then
						a2 = 1
					else
						a2 = 0
					end
					invoke _emit_buf_handle
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					mem32[stack + frame.lhs] = res:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v1_id = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_SAMPLE
					mem32[a2 + 8] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_OP_SAMPLE
					mem32[a2 + 12] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					mem32[a2 + 20] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 24] = a3:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 28] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 8
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					v1_id = 0
					while v1_id <u 4 do
						t1:32 = mem32[ctx + Ctx.next_val]
						a0 = ctx
						a1 = FN_INST_EXTRACTVAL
						a2 = t1
						a2 -= v0_id
						a3 = v1_id
						invoke _bs_rec2
						t1:32 = mem32[ctx + Ctx.next_val]
						t0 = t1
						t0 += 1
						mem32[ctx + Ctx.next_val] = t0:32
						a0 = ctx
						a1 = t1
						a2 = BcType.T_I32
						a3 = CAST_BITCAST
						invoke _emit_cast
						a2 = res
						a0 = ctx
						a1:32 = mem32[stack + frame.cur_dst]
						a1 += v1_id
						invoke _emit_vreg_store
						v1_id += 1
					end

				when shir.SH_OP_CMP then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					v1_id = res
					// Bitcast to f32 if cmptype == SH_CMPTYPE_F32
					t0:32 = mem32[stack + frame.cur_imm]
					t0 >>= 8
					t0 &= 0xFF
					if t0 == shir.SH_CMPTYPE_F32 then
						a0 = ctx
						a1 = v0_id
						a2 = BcType.T_F32
						a3 = CAST_BITCAST
						invoke _emit_cast
						v0_id = res
						a0 = ctx
						a1 = v1_id
						a2 = BcType.T_F32
						a3 = CAST_BITCAST
						invoke _emit_cast
						v1_id = res
					end
					a0:32 = mem32[stack + frame.cur_imm]
					invoke _cmp_pred
					a3 = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 0] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 4] = t0:32
					mem32[a2 + 8] = a3:32
					a0 = ctx
					a1 = FN_INST_CMP2
					a3 = 3
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1 = v0_id
					a2 = BcType.T_I32
					a3 = CAST_ZEXT
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_SELECT then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					v1_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_imm]
					invoke _emit_vreg_load
					mem32[stack + frame.lhs] = res:32
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 0] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 4] = t0:32
					t0:32 = ICMP_NE
					mem32[a2 + 8] = t0:32
					a0 = ctx
					a1 = FN_INST_CMP2
					a3 = 3
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					addr_stack @a2, frame.ops
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 0] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 4] = a3:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 8] = t0:32
					a0 = ctx
					a1 = FN_INST_VSELECT
					a3 = 3
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v0_id
					invoke _emit_vreg_store

				when shir.SH_OP_IF, shir.SH_OP_WHILE_COND then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					v1_id = res
					t0:32 = mem32[stack + frame.cur_imm]
					t0 >>= 8
					t0 &= 0xFF
					if t0 == shir.SH_CMPTYPE_F32 then
						a0 = ctx
						a1 = v0_id
						a2 = BcType.T_F32
						a3 = CAST_BITCAST
						invoke _emit_cast
						v0_id = res
						a0 = ctx
						a1 = v1_id
						a2 = BcType.T_F32
						a3 = CAST_BITCAST
						invoke _emit_cast
						v1_id = res
					end
					a0:32 = mem32[stack + frame.cur_imm]
					invoke _cmp_pred
					a3 = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 0] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 4] = t0:32
					mem32[a2 + 8] = a3:32
					a0 = ctx
					a1 = FN_INST_CMP2
					a3 = 3
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					v1_id:32 = mem32[ctx + Ctx.cur_bb]
					a0 = ctx
					a1 = op_i
					a2 = v1_id
					invoke _find_cf_target
					mem32[stack + frame.lhs] = res:32 // exact false/exit BB
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0 = v1_id
					t0 += 1
					mem32[a2 + 0] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 8] = t0:32
					a0 = ctx
					a1 = FN_INST_BR
					a3 = 3
					invoke _bs_rec_arr
					v1_id += 1
					mem32[ctx + Ctx.cur_bb] = v1_id:32

				when shir.SH_OP_WHILE_BEGIN then
					v1_id:32 = mem32[ctx + Ctx.cur_bb]
					v1_id += 1
					mem32[ctx + Ctx.cur_bb] = v1_id:32
					// Push loop header BB index onto cf_stack
					t0:32 = mem32[ctx + Ctx.cf_depth]
					if t0 <u 64 then
						t1 = t0
						t1 <<= 2
						a2 = mem64[ctx + Ctx.cf_stack]
						a2 += t1
						mem32[a2] = v1_id:32
						t0 += 1
						mem32[ctx + Ctx.cf_depth] = t0:32
					end
					a0 = ctx
					a1 = FN_INST_BR
					a2 = v1_id
					invoke _bs_rec1

				when shir.SH_OP_WHILE_END then
					// Pop loop header BB & emit back-edge branch
					v1_id:32 = mem32[ctx + Ctx.cur_bb]
					v1_id += 1
					mem32[ctx + Ctx.cur_bb] = v1_id:32
					t0:32 = mem32[ctx + Ctx.cf_depth]
					if t0 >u 0 then
						t0 -= 1
						mem32[ctx + Ctx.cf_depth] = t0:32
						t1 = t0
						t1 <<= 2
						a2 = mem64[ctx + Ctx.cf_stack]
						a2 += t1
						a2:32 = mem32[a2]
					else
						a2 = v1_id
					end
					a0 = ctx
					a1 = FN_INST_BR
					invoke _bs_rec1

				when shir.SH_OP_ELSE then
					// Branch from end of THEN block directly to matching ENDIF merge BB
					v1_id:32 = mem32[ctx + Ctx.cur_bb]
					a0 = ctx
					a1 = op_i
					a2 = v1_id
					invoke _find_cf_target
					a2 = res
					a0 = ctx
					a1 = FN_INST_BR
					invoke _bs_rec1
					v1_id += 1
					mem32[ctx + Ctx.cur_bb] = v1_id:32

				when shir.SH_OP_ENDIF then
					v1_id:32 = mem32[ctx + Ctx.cur_bb]
					v1_id += 1
					mem32[ctx + Ctx.cur_bb] = v1_id:32
					a0 = ctx
					a1 = FN_INST_BR
					a2 = v1_id
					invoke _bs_rec1

				when shir.SH_OP_DISCARD then
					// void @dx.op.discard(i32 82, i1 true)
					a0 = ctx
					a1 = DXOP_DISCARD
					invoke _imm_find_or_add
					v1_id = res
					v0_id:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = v0_id
					t0 -= BcVal.V_FN_DISCARD
					mem32[a2 + 8] = t0:32
					t0 = v0_id
					t0 -= v1_id
					mem32[a2 + 12] = t0:32
					t0 = v0_id
					t0 -= BcVal.V_C_I1_1
					mem32[a2 + 16] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 5
					invoke _bs_rec_arr

				when shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					v1_id = res
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_MIN_U32 then
						a3 = ICMP_ULT
					elseif t0 == shir.SH_OP_MAX_U32 then
						a3 = ICMP_UGT
					elseif t0 == shir.SH_OP_MIN_S32 then
						a3 = ICMP_SLT
					else
						a3 = ICMP_SGT
					end
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 0] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 4] = t0:32
					mem32[a2 + 8] = a3:32
					a0 = ctx
					a1 = FN_INST_CMP2
					a3 = 3
					invoke _bs_rec_arr
					t1:32 = mem32[ctx + Ctx.next_val]
					mem32[stack + frame.lhs] = t1:32 // cmp i1
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					addr_stack @a2, frame.ops
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 0] = t0:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 4] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 8] = a3:32
					a0 = ctx
					a1 = FN_INST_VSELECT
					a3 = 3
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v0_id
					invoke _emit_vreg_store

				when shir.SH_OP_BFE_U32 then
					// dst = (src0 >> (imm & 31)) & ((1 << width) - 1)
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_imm]
					a1 &= 31
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_LSHR
					invoke _emit_binop
					v0_id = res
					t0:32 = mem32[stack + frame.cur_imm]
					t0 >>= 8
					t0 &= 31
					if t0 == 0 then
						a1 = 0
					else
						a0 = 1
						a1 = t0
						invoke _shl64
						a1 = res
						a1 -= 1
					end
					a0 = ctx
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_AND
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_UNPACK_UNORM4X8_F32 then
					// dst = bitcast(uitofp((src0 >> (lane*8)) & 0xFF) * (1/255.0))
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					a1:32 = mem32[stack + frame.cur_imm]
					a1 &= 3
					a1 <<= 3
					a0 = ctx
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_LSHR
					invoke _emit_binop
					v0_id = res
					a0 = ctx
					a1 = 0xFF
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_AND
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_UITOFP
					invoke _emit_cast
					v0_id = res
					a0 = ctx
					movi @a1, 0x3b808081 // 1.0f / 255.0f
					invoke _imm_find_or_add
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_MUL
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a2 = BcType.T_I32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_PACK_UNORM4X8_F32 then
					// dst = pack 4 x clamp(v[src0+k], 0, 1) * 255 + 0.5 into RGBA8 u32
					v1_id = BcVal.V_C_I32_0 // accumulator
					t0 = 0
					mem32[stack + frame.cur_s1] = t0:32 // lane k = 0..3
					.pack4_lp:
					t0:32 = mem32[stack + frame.cur_s1]
					if t0 >=u 4 then
						goto .pack4_done
					end
					a1:32 = mem32[stack + frame.cur_s0]
					a1 += t0
					a0 = ctx
					invoke _emit_vreg_load
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					v0_id = res
					// dx.op.unary.f32(DXOP_FSAT, val)
					a0 = ctx
					a1 = DXOP_FSAT
					invoke _imm_find_or_add
					mem32[stack + frame.lhs] = res:32
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0:32 = 0
					mem32[a2 + 0] = t0:32
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= BcVal.V_FN_UNARY_F32
					mem32[a2 + 8] = t0:32
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 12] = a3:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 16] = t0:32
					a0 = ctx
					a1 = FN_INST_CALL
					a3 = 5
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					// * 255.0f + 0.5f -> fptoui i32
					a0 = ctx
					movi @a1, 0x437f0000 // 255.0f
					invoke _imm_find_or_add
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_MUL
					invoke _emit_binop
					v0_id = res
					a0 = ctx
					movi @a1, 0x3f000000 // 0.5f
					invoke _imm_find_or_add
					a1 = res
					a0 = ctx
					a2 = BcType.T_F32
					a3 = CAST_BITCAST
					invoke _emit_cast
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_ADD
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a2 = BcType.T_I32
					a3 = CAST_FPTOUI
					invoke _emit_cast
					v0_id = res
					// shift left by k*8 and OR into v1_id
					t0:32 = mem32[stack + frame.cur_s1]
					t0 <<= 3
					a0 = ctx
					a1 = t0
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_SHL
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1 = v1_id
					a3 = BINOP_OR
					invoke _emit_binop
					v1_id = res
					t0:32 = mem32[stack + frame.cur_s1]
					t0 += 1
					mem32[stack + frame.cur_s1] = t0:32
					goto .pack4_lp
					.pack4_done:
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v1_id
					invoke _emit_vreg_store

				when shir.SH_OP_F16_LO_TO_F32, shir.SH_OP_F16_HI_TO_F32 then
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s0]
					invoke _emit_vreg_load
					v0_id = res
					t0:32 = mem32[stack + frame.cur_op]
					if t0 == shir.SH_OP_F16_HI_TO_F32 then
						a0 = ctx
						a1 = 16
						invoke _imm_find_or_add
						a2 = res
						a0 = ctx
						a1 = v0_id
						a3 = BINOP_LSHR
						invoke _emit_binop
						v0_id = res
					end
					// sign = (h & 0x8000) << 16
					a0 = ctx
					a1 = 0x8000
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_AND
					invoke _emit_binop
					v1_id = res
					a0 = ctx
					a1 = 16
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v1_id
					a3 = BINOP_SHL
					invoke _emit_binop
					mem32[stack + frame.lhs] = res:32 // sign32
					// exp = (((h >> 10) & 31) + 112) << 23
					a0 = ctx
					a1 = 10
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_LSHR
					invoke _emit_binop
					v1_id = res
					a0 = ctx
					a1 = 31
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v1_id
					a3 = BINOP_AND
					invoke _emit_binop
					v1_id = res
					a0 = ctx
					a1 = 112
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v1_id
					a3 = BINOP_ADD
					invoke _emit_binop
					v1_id = res
					a0 = ctx
					a1 = 23
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v1_id
					a3 = BINOP_SHL
					invoke _emit_binop
					v1_id = res
					// mant = (h & 0x3FF) << 13
					a0 = ctx
					a1 = 0x3FF
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_AND
					invoke _emit_binop
					mem32[stack + frame.cur_s1] = res:32
					a0 = ctx
					a1 = 13
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					a3 = BINOP_SHL
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1 = v1_id
					a3 = BINOP_OR
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.lhs]
					a3 = BINOP_OR
					invoke _emit_binop
					v1_id = res // non-zero f32 bits
					// zero-check: (h & 0x7FFF) == 0 ? sign32 : v1_id
					a0 = ctx
					a1 = 0x7FFF
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_AND
					invoke _emit_binop
					v0_id = res
					t1:32 = mem32[ctx + Ctx.next_val]
					addr_stack @a2, frame.ops
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 0] = t0:32
					t0 = t1
					t0 -= BcVal.V_C_I32_0
					mem32[a2 + 4] = t0:32
					t0:32 = ICMP_EQ
					mem32[a2 + 8] = t0:32
					a0 = ctx
					a1 = FN_INST_CMP2
					a3 = 3
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					addr_stack @a2, frame.ops
					t0:32 = mem32[stack + frame.lhs]
					a3 = t1
					a3 -= t0
					mem32[a2 + 0] = a3:32
					t0 = t1
					t0 -= v1_id
					mem32[a2 + 4] = t0:32
					t0 = t1
					t0 -= v0_id
					mem32[a2 + 8] = t0:32
					a0 = ctx
					a1 = FN_INST_VSELECT
					a3 = 3
					invoke _bs_rec_arr
					v0_id:32 = mem32[ctx + Ctx.next_val]
					t1 = v0_id
					t1 += 1
					mem32[ctx + Ctx.next_val] = t1:32
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					a2 = v0_id
					invoke _emit_vreg_store

				when shir.SH_OP_PACK_F16 then
					// Pack s0 (lo) and s1 (hi) f32s to binary16x2
					t0 = 0
					mem32[stack + frame.cur_imm] = t0:32 // half idx 0=lo, 1=hi
					v1_id = BcVal.V_C_I32_0
					.pk16_lp:
					t0:32 = mem32[stack + frame.cur_imm]
					if t0 == 0 then
						a1:32 = mem32[stack + frame.cur_s0]
					else
						a1:32 = mem32[stack + frame.cur_s1]
					end
					a0 = ctx
					invoke _emit_vreg_load
					v0_id = res
					// sign16 = (x >> 16) & 0x8000
					a0 = ctx
					a1 = 16
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_LSHR
					invoke _emit_binop
					mem32[stack + frame.lhs] = res:32
					a0 = ctx
					a1 = 0x8000
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.lhs]
					a3 = BINOP_AND
					invoke _emit_binop
					mem32[stack + frame.lhs] = res:32 // sign16
					// exp = ((x >> 23) & 0xFF) - 112
					a0 = ctx
					a1 = 23
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_LSHR
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a1 = 0xFF
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					t0:32 = mem32[ctx + Ctx.next_val]
					t0 -= 1
					a1 = t0
					a3 = BINOP_AND
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a1 = 112
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					t0:32 = mem32[ctx + Ctx.next_val]
					t0 -= 1
					a1 = t0
					a3 = BINOP_SUB
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a1 = 31
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					t0:32 = mem32[ctx + Ctx.next_val]
					t0 -= 1
					a1 = t0
					a3 = BINOP_AND
					invoke _emit_binop
					a1 = res
					a0 = ctx
					a1 = 10
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					t0:32 = mem32[ctx + Ctx.next_val]
					t0 -= 1
					a1 = t0
					a3 = BINOP_SHL
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.lhs]
					a3 = BINOP_OR
					invoke _emit_binop
					mem32[stack + frame.lhs] = res:32 // sign16 | exp16
					// mant16 = (x >> 13) & 0x3FF
					a0 = ctx
					a1 = 13
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_LSHR
					invoke _emit_binop
					v0_id = res
					a0 = ctx
					a1 = 0x3FF
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_AND
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.lhs]
					a3 = BINOP_OR
					invoke _emit_binop
					v0_id = res
					t0:32 = mem32[stack + frame.cur_imm]
					if t0 == 0 then
						v1_id = v0_id
						t0 = 1
						mem32[stack + frame.cur_imm] = t0:32
						goto .pk16_lp
					end
					a0 = ctx
					a1 = 16
					invoke _imm_find_or_add
					a2 = res
					a0 = ctx
					a1 = v0_id
					a3 = BINOP_SHL
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1 = v1_id
					a3 = BINOP_OR
					invoke _emit_binop
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_LOAD_SHARED_U32 then
					// Load from TGSM scratch alloca (slot 0)
					a0 = ctx
					a1 = 0
					invoke _emit_vreg_load
					a2 = res
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_dst]
					invoke _emit_vreg_store

				when shir.SH_OP_STORE_SHARED_U32 then
					// Store to TGSM scratch alloca (slot 0)
					a0 = ctx
					a1:32 = mem32[stack + frame.cur_s1]
					invoke _emit_vreg_load
					a2 = res
					a0 = ctx
					a1 = 0
					invoke _emit_vreg_store

				else
					// Declarative/auxiliary ops
			end

			op_i += 1
			goto .op_loop

			.op_done:
			t0:32 = mem32[stack + frame.ended]
			if t0:32 == 0 then
				a0 = ctx
				a1 = FN_INST_RET
				invoke _bs_rec0
			end

			a0 = ctx
			a1 = mem64[stack + frame.blk]
			a2 = 3
			invoke _bs_end_block
		end
		ret
	end

// ---- LLVM VALUE_SYMTAB_BLOCK (ID 14) ----
align 4
_emit_bc_symtab:
	do
		frame save abi.lr, abi.s0, abi.s1, align 16
			let ctx @ abi.s0, blk @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			ctx := a0

			a0 = ctx
			a1 = BLK_VALUE_SYMTAB
			a2 = 4
			invoke _bs_enter_block
			blk = res

			a0 = ctx
			a1 = BcVal.V_FN_MAIN
			addr.near @a2, _s_main
			a3 = 4
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_CREATE_HANDLE
			addr.near @a2, _s_dx_ch
			a3 = 18
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_HANDLE_HEAP
			addr.near @a2, _s_dx_ch_heap
			a3 = 26
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_ANNOT_HANDLE
			addr.near @a2, _s_dx_annot
			a3 = 20
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_RAWBUF_LOAD
			addr.near @a2, _s_dx_rbload
			a3 = 23
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_RAWBUF_STORE
			addr.near @a2, _s_dx_rbstore
			a3 = 24
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_THREAD_ID
			addr.near @a2, _s_dx_tid
			a3 = 18
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_BARRIER
			addr.near @a2, _s_dx_bar
			a3 = 13
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_ATOMIC_BINOP
			addr.near @a2, _s_dx_atom
			a3 = 21
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_SAMPLE
			addr.near @a2, _s_dx_samp
			a3 = 16
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_UNARY_F32
			addr.near @a2, _s_dx_u_f32
			a3 = 15
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_BINARY_F32
			addr.near @a2, _s_dx_b_f32
			a3 = 16
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_TERTIARY_F32
			addr.near @a2, _s_dx_t_f32
			a3 = 18
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_CBUF_LOAD
			addr.near @a2, _s_dx_cbload
			a3 = 27
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_LOAD_IN
			addr.near @a2, _s_dx_ldin
			a3 = 19
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_STORE_OUT
			addr.near @a2, _s_dx_stout
			a3 = 21
			invoke _vst_entry
			a0 = ctx
			a1 = BcVal.V_FN_DISCARD
			addr.near @a2, _s_dx_discard
			a3 = 13
			invoke _vst_entry

			a0 = ctx
			a1 = blk
			a2 = 3
			invoke _bs_end_block
		end
		ret
	end

// ---- LLVM METADATA_BLOCK (ID 15) ----
// Emits !dx.version (1.0 / 1.6), !dx.shaderModel (6.0 / 6.6), !dx.resources, !dx.entryPoints (with CS numthreads)
align 4
_emit_bc_metadata:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ops: u32[8]), align 16
			let ctx @ abi.s0, blk @ abi.s1, minor @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, res @ abi.ret0
			ctx := a0
			t0:32 = mem32[ctx + Ctx.sm66]
			if t0:32 ~= 0 then
				minor = 6
			else
				minor = 0
			end

			a0 = ctx
			a1 = BLK_METADATA
			a2 = 4
			invoke _bs_enter_block
			blk = res

			// MD 0: i32 1
			a0 = ctx
			a1 = MD_VALUE
			a2 = BcType.T_I32
			a3 = BcVal.V_C_I32_1
			invoke _bs_rec2
			// MD 1: i32 minor (0 for SM 6.0, 6 for SM 6.6)
			a0 = ctx
			a1 = MD_VALUE
			a2 = BcType.T_I32
			if minor == 6 then
				a3 = BcVal.V_C_I32_6
			else
				a3 = BcVal.V_C_I32_0
			end
			invoke _bs_rec2
			// MD 2: i32 6 (shader model major = 6)
			a0 = ctx
			a1 = MD_VALUE
			a2 = BcType.T_I32
			a3 = BcVal.V_C_I32_6
			invoke _bs_rec2
			// MD 3: !{i32 1, i32 minor} (!dx.version)
			a0 = ctx
			a1 = MD_NODE
			a2 = 1 // MD 0 + 1
			a3 = 2 // MD 1 + 1
			invoke _bs_rec2
			// MD 4: stage string ("cs" / "vs" / "ps")
			a0 = ctx
			a1 = MD_STRING
			t0:32 = mem32[ctx + Ctx.stage]
			if t0:32 == shir.SH_STAGE_COMPUTE then
				addr.near @a2, _s_stg_cs
			elseif t0:32 == shir.SH_STAGE_VERTEX then
				addr.near @a2, _s_stg_vs
			else
				addr.near @a2, _s_stg_ps
			end
			a3 = 2
			invoke _bs_rec_str
			// MD 5: !{!"cs"|"vs"|"ps", i32 6, i32 minor} (!dx.shaderModel)
			addr_stack @a2, frame.ops
			t0:32 = 5 // MD 4 + 1
			mem32[a2 + 0] = t0:32
			t0:32 = 3 // MD 2 + 1 (i32 6)
			mem32[a2 + 4] = t0:32
			t0:32 = 2 // MD 1 + 1 (i32 0 or 6)
			mem32[a2 + 8] = t0:32
			a0 = ctx
			a1 = MD_NODE
			a3 = 3
			invoke _bs_rec_arr
			// MD 6: !{null, null, null, null} (!dx.resources)
			addr_stack @a2, frame.ops
			t0:32 = 0
			mem32[a2 + 0] = t0:32
			mem32[a2 + 4] = t0:32
			mem32[a2 + 8] = t0:32
			mem32[a2 + 12] = t0:32
			a0 = ctx
			a1 = MD_NODE
			a3 = 4
			invoke _bs_rec_arr
			// MD 7: void ()* @main
			a0 = ctx
			a1 = MD_VALUE
			a2 = BcType.T_FN_MAIN_PTR
			a3 = BcVal.V_FN_MAIN
			invoke _bs_rec2
			// MD 8: !"main"
			a0 = ctx
			a1 = MD_STRING
			addr.near @a2, _s_main
			a3 = 4
			invoke _bs_rec_str

			// Compute shader numthreads metadata: MD 9..14
			t0:32 = mem32[ctx + Ctx.stage]
			if t0:32 == shir.SH_STAGE_COMPUTE then
				// MD 9: i32 local_x
				a0 = ctx
				a1:32 = mem32[ctx + Ctx.local_x]
				invoke _imm_find_or_add
				a3 = res
				a0 = ctx
				a1 = MD_VALUE
				a2 = BcType.T_I32
				invoke _bs_rec2
				// MD 10: i32 local_y
				a0 = ctx
				a1:32 = mem32[ctx + Ctx.local_y]
				invoke _imm_find_or_add
				a3 = res
				a0 = ctx
				a1 = MD_VALUE
				a2 = BcType.T_I32
				invoke _bs_rec2
				// MD 11: i32 local_z
				a0 = ctx
				a1:32 = mem32[ctx + Ctx.local_z]
				invoke _imm_find_or_add
				a3 = res
				a0 = ctx
				a1 = MD_VALUE
				a2 = BcType.T_I32
				invoke _bs_rec2
				// MD 12: !{i32 local_x, i32 local_y, i32 local_z}
				addr_stack @a2, frame.ops
				t0:32 = 10 // MD 9 + 1
				mem32[a2 + 0] = t0:32
				t0:32 = 11 // MD 10 + 1
				mem32[a2 + 4] = t0:32
				t0:32 = 12 // MD 11 + 1
				mem32[a2 + 8] = t0:32
				a0 = ctx
				a1 = MD_NODE
				a3 = 3
				invoke _bs_rec_arr
				// MD 13: i32 4 (kDxilNumThreadsTag)
				a0 = ctx
				a1 = MD_VALUE
				a2 = BcType.T_I32
				a3 = BcVal.V_C_I32_4
				invoke _bs_rec2
				// MD 14: !{i32 4, !12}
				a0 = ctx
				a1 = MD_NODE
				a2 = 14 // MD 13 + 1
				a3 = 13 // MD 12 + 1
				invoke _bs_rec2
				// MD 15: !{void ()* @main, !"main", null, null, !14} (!dx.entryPoints)
				addr_stack @a2, frame.ops
				t0:32 = 8 // MD 7 + 1
				mem32[a2 + 0] = t0:32
				t0:32 = 9 // MD 8 + 1
				mem32[a2 + 4] = t0:32
				t0:32 = 0
				mem32[a2 + 8] = t0:32
				mem32[a2 + 12] = t0:32
				t0:32 = 15 // MD 14 + 1
				mem32[a2 + 16] = t0:32
				a0 = ctx
				a1 = MD_NODE
				a3 = 5
				invoke _bs_rec_arr
			else
				// MD 9: !{void ()* @main, !"main", null, null, null} (!dx.entryPoints)
				addr_stack @a2, frame.ops
				t0:32 = 8 // MD 7 + 1
				mem32[a2 + 0] = t0:32
				t0:32 = 9 // MD 8 + 1
				mem32[a2 + 4] = t0:32
				t0:32 = 0
				mem32[a2 + 8] = t0:32
				mem32[a2 + 12] = t0:32
				mem32[a2 + 16] = t0:32
				a0 = ctx
				a1 = MD_NODE
				a3 = 5
				invoke _bs_rec_arr
			end

			// Named metadata: !dx.version -> !3
			a0 = ctx
			a1 = MD_NAME
			addr.near @a2, _s_md_ver
			a3 = 10
			invoke _bs_rec_str
			a0 = ctx
			a1 = MD_NAMED_NODE
			a2 = 3
			invoke _bs_rec1

			// Named metadata: !dx.shaderModel -> !5
			a0 = ctx
			a1 = MD_NAME
			addr.near @a2, _s_md_sm
			a3 = 14
			invoke _bs_rec_str
			a0 = ctx
			a1 = MD_NAMED_NODE
			a2 = 5
			invoke _bs_rec1

			// Named metadata: !dx.resources -> !6
			a0 = ctx
			a1 = MD_NAME
			addr.near @a2, _s_md_res
			a3 = 12
			invoke _bs_rec_str
			a0 = ctx
			a1 = MD_NAMED_NODE
			a2 = 6
			invoke _bs_rec1

			// Named metadata: !dx.entryPoints -> !15 (CS) or !9 (VS/FS)
			a0 = ctx
			a1 = MD_NAME
			addr.near @a2, _s_md_ep
			a3 = 14
			invoke _bs_rec_str
			a0 = ctx
			a1 = MD_NAMED_NODE
			t0:32 = mem32[ctx + Ctx.stage]
			if t0:32 == shir.SH_STAGE_COMPUTE then
				a2 = 15
			else
				a2 = 9
			end
			invoke _bs_rec1

			a0 = ctx
			a1 = blk
			a2 = 3
			invoke _bs_end_block
		end
		ret
	end

// ---- DXIL Chunk Emitter (24-byte DxilProgramHeader + LLVM 3.7 Bitcode) ----
align 4
_emit_dxil_chunk:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fn_rec: u32[8]), align 16
			let ctx @ abi.s0, sz_off @ abi.s1, hdr_off @ abi.s2, mod_blk @ abi.s3, fn_i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			ctx := a0

			// FourCC "DXIL" + placeholder chunk size
			a0 = ctx
			movi @a1, FOURCC_DXIL
			invoke _put_u32
			sz_off = mem64[ctx + Ctx.pos]
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// 24-byte DxilProgramHeader
			hdr_off = mem64[ctx + Ctx.pos]
			// +0: ProgramVersion = (ShaderKind << 16) | (6 << 4) | minor
			t0:32 = mem32[ctx + Ctx.stage]
			if t0:32 == shir.SH_STAGE_COMPUTE then
				movi @t1, KIND_COMPUTE << 16
			elseif t0:32 == shir.SH_STAGE_VERTEX then
				movi @t1, KIND_VERTEX << 16
			else
				t1 = KIND_PIXEL << 16
			end
			t1 |= 6 << 4
			t0:32 = mem32[ctx + Ctx.sm66]
			if t0:32 ~= 0 then
				t1 |= 6
			end
			a0 = ctx
			a1 = t1
			invoke _put_u32
			// +4: SizeInUint32 (patched after bitcode)
			a0 = ctx
			a1 = 0
			invoke _put_u32
			// +8: DxilMagic = "DXIL"
			a0 = ctx
			movi @a1, FOURCC_DXIL
			invoke _put_u32
			// +12: DxilVersion = (1 << 8) | minor
			t0:32 = mem32[ctx + Ctx.sm66]
			a0 = ctx
			if t0:32 ~= 0 then
				a1 = 0x0106
			else
				a1 = 0x0100
			end
			invoke _put_u32
			// +16: BitcodeOffset = 16
			a0 = ctx
			a1 = 16
			invoke _put_u32
			// +20: BitcodeSize (patched after bitcode)
			a0 = ctx
			a1 = 0
			invoke _put_u32

			// ---- LLVM 3.7 Bitcode Stream ----
			t0 = 0
			mem64[ctx + Ctx.bit_buf] = t0
			mem32[ctx + Ctx.bit_cnt] = t0:32
			t0:32 = 2
			mem32[ctx + Ctx.abbrev_w] = t0:32

			// Magic: 'B', 'C', 0xC0, 0xDE
			a0 = ctx
			movi @a1, BC_MAGIC
			invoke _put_u32

			// MODULE_BLOCK (ID 8, abbrev_w = 3)
			a0 = ctx
			a1 = BLK_MODULE
			a2 = 3
			invoke _bs_enter_block
			mod_blk = res

			a0 = ctx
			a1 = MOD_VERSION
			a2 = 1
			invoke _bs_rec1
			a0 = ctx
			a1 = MOD_TRIPLE
			addr.near @a2, _s_triple
			a3 = 10
			invoke _bs_rec_str
			a0 = ctx
			a1 = MOD_DATALAYOUT
			addr.near @a2, _s_datalayout
			a3 = 78
			invoke _bs_rec_str

			a0 = ctx
			invoke _emit_bc_types

			// Declare 17 module-level functions (Value IDs 0..16)
			fn_i = 0
			while fn_i <u 17 do
				addr_stack @a2, frame.fn_rec
				t0 = fn_i
				t0 += BcType.T_FN_MAIN
				mem32[a2 + 0] = t0:32
				t0:32 = 0
				mem32[a2 + 4] = t0:32
				if fn_i == 0 then
					t0:32 = 0
				else
					t0:32 = 1
				end
				mem32[a2 + 8] = t0:32
				t0:32 = 0
				mem32[a2 + 12] = t0:32
				mem32[a2 + 16] = t0:32
				mem32[a2 + 20] = t0:32
				mem32[a2 + 24] = t0:32
				mem32[a2 + 28] = t0:32
				a0 = ctx
				a1 = MOD_FUNCTION
				a3 = 8
				invoke _bs_rec_arr
				fn_i += 1
			end

			a0 = ctx
			invoke _emit_bc_consts

			a0 = ctx
			invoke _emit_bc_func

			a0 = ctx
			invoke _emit_bc_symtab

			a0 = ctx
			invoke _emit_bc_metadata

			a0 = ctx
			a1 = mod_blk
			a2 = 2
			invoke _bs_end_block

			// Patch DxilProgramHeader.SizeInUint32 (+4), BitcodeSize (+20), and chunk size
			t0:32 = mem32[ctx + Ctx.ovf]
			if t0:32 == 0 then
				t0 = mem64[ctx + Ctx.pos]
				t1 = hdr_off
				t1 += 24
				a1 = t0
				a1 -= t1 // BitcodeSize
				a0 = mem64[ctx + Ctx.out]
				a2 = a0
				a2 += hdr_off
				mem32[a2 + 20] = a1:32
				a1 = t0
				a1 -= hdr_off // total DXIL chunk payload size
				a3 = a0
				a3 += sz_off
				mem32[a3] = a1:32
				a1 >>= 2
				mem32[a2 + 4] = a1:32
			end
		end
		ret
	end

// ---- Core Lowering Driver ----
// _lower_impl(args: *LowerArgs, force_sm66: u64) -> ret0 = byte_len (>0) or <0 on error
align 4
_lower_impl:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(art_ptr: u64, part_offs: u32[5], _pad: u32, ctx: Ctx, imm_pool: u32[IMM_POOL_MAX], cf_stk: u32[64]), align 16
			let args @ abi.arg0, force66 @ abi.arg1
			let ctx @ abi.s0, ir @ abi.s1, op_i @ abi.s2, op_cnt @ abi.s3, tmp @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

			ir = mem64[args + LowerArgs.ir]
			t0 = mem64[args + LowerArgs.out_buf]
			t1 = mem64[args + LowerArgs.cap]
			tmp = mem64[args + LowerArgs.out_art]
			mem64[stack + frame.art_ptr] = tmp

			if ir == 0 then
				res = -1
				goto .done
			end
			if t0 == 0 then
				res = -1
				goto .done
			end
			if t1 <u 256 then
				res = -2
				goto .done
			end

			// Zero Ctx
			addr_stack @ctx, frame.ctx
			op_i = 0
			a2 = 0
			while op_i <u Ctx.SIZE do
				mem64[ctx + op_i] = a2
				op_i += 8
			end
			mem64[ctx + Ctx.out] = t0
			mem64[ctx + Ctx.cap] = t1
			mem32[ctx + Ctx.sm66] = force66:32
			mem64[ctx + Ctx.ir_ptr] = ir
			addr_stack @t0, frame.imm_pool
			mem64[ctx + Ctx.imm_pool] = t0
			addr_stack @t0, frame.cf_stk
			mem64[ctx + Ctx.cf_stack] = t0

			// Detect ShaderIr v1 vs ShaderIr2 ("SIR2")
			t0:32 = mem32[ir + 0]
			movi @t1, shir.SHIR_V2_MAGIC
			if t0:32 == t1:32 then
				t1:32 = 1
				mem32[ctx + Ctx.is_v2] = t1:32
				t0 = mem16[ir + shir.ShaderIr2.stage]
				mem32[ctx + Ctx.stage] = t0:32
				t0 = mem16[ir + shir.ShaderIr2.flags]
				t0 &= shir.SHIR_FLG_BINDLESS
				if t0 ~= 0 then
					t1:32 = 1
					mem32[ctx + Ctx.sm66] = t1:32
				end
				t0 = mem64[ir + shir.ShaderIr2.ops]
				mem64[ctx + Ctx.ops_ptr] = t0
				op_cnt = mem64[ir + shir.ShaderIr2.count]
				mem64[ctx + Ctx.ops_cnt] = op_cnt
				t0:32 = mem32[ir + shir.ShaderIr2.local_x]
				mem32[ctx + Ctx.local_x] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.local_y]
				mem32[ctx + Ctx.local_y] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.local_z]
				mem32[ctx + Ctx.local_z] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.num_bufs]
				mem32[ctx + Ctx.num_bufs] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.num_unifs]
				mem32[ctx + Ctx.num_unifs] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.num_texs]
				mem32[ctx + Ctx.num_texs] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.num_mrts]
				mem32[ctx + Ctx.num_mrts] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.max_vreg]
				if t0 >u 0 then
					mem32[ctx + Ctx.max_vreg] = t0:32
					t1:32 = 1
					mem32[ctx + Ctx.has_vreg] = t1:32
				end
				// Copy ShaderIr2.mrt_fmts (u8* array) into mrt_fmts_packed if provided
				t0 = mem64[ir + shir.ShaderIr2.mrt_fmts]
				if t0 ~= 0 then
					op_i = 0
					.v2_mrt_loop:
					t1:32 = mem32[ctx + Ctx.num_mrts]
					if op_i >=u t1 then
						goto .v2_mrt_done
					end
					if op_i >=u shir.SH_MRT_MAX then
						goto .v2_mrt_done
					end
					t0 = mem64[ir + shir.ShaderIr2.mrt_fmts]
					a0 = mem8[t0 + op_i]
					a0 &= 3
					a1 = op_i
					a1 <<= 1
					invoke _shl64
					t1:32 = mem32[ctx + Ctx.mrt_fmts_packed]
					t1 |= res
					mem32[ctx + Ctx.mrt_fmts_packed] = t1:32
					op_i += 1
					goto .v2_mrt_loop
					.v2_mrt_done:
				end
			else
				t0 = mem64[ir + shir.ShaderIr.ops]
				mem64[ctx + Ctx.ops_ptr] = t0
				op_cnt = mem64[ir + shir.ShaderIr.count]
				mem64[ctx + Ctx.ops_cnt] = op_cnt
				t0:32 = mem32[ir + shir.ShaderIr.local_x]
				mem32[ctx + Ctx.local_x] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr.local_y]
				mem32[ctx + Ctx.local_y] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr.local_z]
				mem32[ctx + Ctx.local_z] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr.num_bufs]
				t1 = t0
				t1 &= 0xFF
				mem32[ctx + Ctx.num_bufs] = t1:32
				t0 >>= 8
				t0 &= 0xFF
				mem32[ctx + Ctx.stage] = t0:32
			end

			// Validate stage & ops pointer
			t0:32 = mem32[ctx + Ctx.stage]
			if t0 >=u shir.SH_STAGE_COUNT then
				res = -1
				goto .done
			end
			t0 = mem64[ctx + Ctx.ops_ptr]
			if op_cnt >u 0 then
				if t0 == 0 then
					res = -1
					goto .done
				end
			end

			// Default num_mrts = 1 for fragment stage
			t0:32 = mem32[ctx + Ctx.stage]
			if t0 == shir.SH_STAGE_FRAGMENT then
				t1:32 = mem32[ctx + Ctx.num_mrts]
				if t1 == 0 then
					t1 = 1
					mem32[ctx + Ctx.num_mrts] = t1:32
				end
			end

			// Pre-intern stage metadata constants (CS numthreads or VS/FS storeOutput opcode)
			t0:32 = mem32[ctx + Ctx.stage]
			if t0 == shir.SH_STAGE_COMPUTE then
				a0 = ctx
				a1:32 = mem32[ctx + Ctx.local_x]
				invoke _imm_find_or_add
				a0 = ctx
				a1:32 = mem32[ctx + Ctx.local_y]
				invoke _imm_find_or_add
				a0 = ctx
				a1:32 = mem32[ctx + Ctx.local_z]
				invoke _imm_find_or_add
			else
				a0 = ctx
				a1 = DXOP_STORE_OUTPUT
				invoke _imm_find_or_add
			end

			// Pass 0: Scan IR ops for max_vreg, num_unifs, num_texs, num_bbs, bindless ops, imm_pool
			t0:32 = 1
			mem32[ctx + Ctx.num_bbs] = t0:32
			op_i = 0
			.p0_loop:
			if op_i >=u op_cnt then
				goto .p0_done
			end
			t0 = mem64[ctx + Ctx.ops_ptr]
			t1:32 = mem32[ctx + Ctx.is_v2]
			if t1:32 ~= 0 then
				t1 = op_i
				t1 <<= 4
				t0 += t1
				t1 = op_i
				t1 <<= 2
				t0 += t1
				tmp = mem16[t0 + shir.ShaderIrOp2.op]
				a1:32 = mem32[t0 + shir.ShaderIrOp2.dst]
				a2:32 = mem32[t0 + shir.ShaderIrOp2.src0]
				a3:32 = mem32[t0 + shir.ShaderIrOp2.imm32]
			else
				t1 = op_i
				t1 <<= 3
				t0 += t1
				tmp = mem8[t0 + shir.ShaderIrOp.op]
				a1 = mem8[t0 + shir.ShaderIrOp.dst]
				a2 = mem8[t0 + shir.ShaderIrOp.src0]
				a3:32 = mem32[t0 + shir.ShaderIrOp.imm32]
			end

			if tmp == shir.SH_OP_IMAGE_STORE then
				res = -1
				goto .done
			end
			if tmp >=u shir.SH_OP_COUNT then
				res = -1
				goto .done
			end

			// Track max_vreg for ops that write/read vregs (unbounded for ShaderIr2, ignoring SH_VREG_NONE)
			if tmp ~= shir.SH_OP_END then
				if tmp ~= shir.SH_OP_BARRIER then
					if tmp ~= shir.SH_OP_SHARED_BYTES then
						if tmp ~= shir.SH_OP_FS_OUT then
							if tmp ~= shir.SH_OP_STORE_U32 then
								if tmp ~= shir.SH_OP_IF then
									if tmp ~= shir.SH_OP_ELSE then
										if tmp ~= shir.SH_OP_ENDIF then
											if tmp ~= shir.SH_OP_WHILE_BEGIN then
												if tmp ~= shir.SH_OP_WHILE_COND then
													if tmp ~= shir.SH_OP_WHILE_END then
														if a1 <u 4095 then
															t0:32 = 1
															mem32[ctx + Ctx.has_vreg] = t0:32
															t1:32 = mem32[ctx + Ctx.max_vreg]
															if a1 >u t1 then
																mem32[ctx + Ctx.max_vreg] = a1:32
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

			// Intern DXIL intrinsic opcode for unary/binary/tertiary f32 ops
			a0 = tmp
			invoke _dxop_for_ir
			if res ~= 0 then
				a1 = res
				a0 = ctx
				invoke _imm_find_or_add
			end
			// Reload a1/a2/a3 from IR op after _dxop_for_ir/_imm_find_or_add
			t0 = mem64[ctx + Ctx.ops_ptr]
			t1:32 = mem32[ctx + Ctx.is_v2]
			if t1:32 ~= 0 then
				t1 = op_i
				t1 <<= 4
				t0 += t1
				t1 = op_i
				t1 <<= 2
				t0 += t1
				a1:32 = mem32[t0 + shir.ShaderIrOp2.dst]
				a2:32 = mem32[t0 + shir.ShaderIrOp2.src0]
				a3:32 = mem32[t0 + shir.ShaderIrOp2.imm32]
			else
				t1 = op_i
				t1 <<= 3
				t0 += t1
				a1 = mem8[t0 + shir.ShaderIrOp.dst]
				a2 = mem8[t0 + shir.ShaderIrOp.src0]
				a3:32 = mem32[t0 + shir.ShaderIrOp.imm32]
			end

			// Track uniforms, textures, MRTs, CF blocks, bindless, immediates
			if tmp == shir.SH_OP_MOV_UNIFORM then
				t1 = a2
				t1 += 1
				t0:32 = mem32[ctx + Ctx.num_unifs]
				if t1 >u t0 then
					mem32[ctx + Ctx.num_unifs] = t1:32
				end
				a0 = ctx
				a1 = a2
				invoke _imm_find_or_add
				a0 = ctx
				a1 = DXOP_CBUF_LOAD
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_LOAD_PC_U32 then
				t1 = a2
				t1 += 1
				t0:32 = mem32[ctx + Ctx.num_unifs]
				if t1 >u t0 then
					mem32[ctx + Ctx.num_unifs] = t1:32
				end
				a0 = ctx
				a1 = a2
				invoke _imm_find_or_add
				a0 = ctx
				a1 = DXOP_CBUF_LOAD
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_MOV_SYS then
				if a2 <u 3 then
					a0 = ctx
					a1 = DXOP_THREAD_ID_IN_GRP
					invoke _imm_find_or_add
				elseif a2 <u 6 then
					a0 = ctx
					a1 = DXOP_GROUP_ID
					invoke _imm_find_or_add
				elseif a2 >=u shir.SH_SYS_COMPUTE_COUNT then
					mem32[stack + frame._pad] = a2:32
					a0 = ctx
					a1 = DXOP_LOAD_INPUT
					invoke _imm_find_or_add
					a1:32 = mem32[stack + frame._pad]
					if a1 >=u shir.SH_SYS_IN_POS_X then
						a1 -= shir.SH_SYS_IN_POS_X
					else
						a1 = 0
					end
					a1 >>= 2
					a0 = ctx
					invoke _imm_find_or_add
				end
			elseif tmp == shir.SH_OP_BARY_F then
				mem32[stack + frame._pad] = a2:32
				a0 = ctx
				a1 = DXOP_LOAD_INPUT
				invoke _imm_find_or_add
				a0 = ctx
				a1:32 = mem32[stack + frame._pad]
				a1 >>= 2
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_SAMPLE_TEX2D then
				t1 = a3
				t1 &= 0xFFFF
				t1 += 1
				t0:32 = mem32[ctx + Ctx.num_texs]
				if t1 >u t0 then
					mem32[ctx + Ctx.num_texs] = t1:32
				end
				t1 = a1
				t1 += 3
				t0:32 = mem32[ctx + Ctx.max_vreg]
				if t1 >u t0 then
					mem32[ctx + Ctx.max_vreg] = t1:32
				end
				a0 = ctx
				a1 = a3
				a1 &= 0xFFFF
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_SAMPLE_BINDLESS_2D then
				t0:32 = 1
				mem32[ctx + Ctx.sm66] = t0:32
				t1:32 = mem32[ctx + Ctx.num_texs]
				if t1 == 0 then
					t1 = 1
					mem32[ctx + Ctx.num_texs] = t1:32
				end
				t1 = a1
				t1 += 3
				t0:32 = mem32[ctx + Ctx.max_vreg]
				if t1 >u t0 then
					mem32[ctx + Ctx.max_vreg] = t1:32
				end
				a0 = ctx
				a1 = a3
				a1 &= 0xFFFF
				invoke _imm_find_or_add
			elseif tmp >=u shir.SH_OP_LOAD_BINDLESS_U32 then
				if tmp <=u shir.SH_OP_ATOMIC_CAS_BINDLESS then
					t0:32 = 1
					mem32[ctx + Ctx.sm66] = t0:32
				elseif tmp == shir.SH_OP_LOAD_BDA_U32 then
					a0 = ctx
					a1 = a2
					invoke _imm_find_or_add
				elseif tmp == shir.SH_OP_STORE_BDA_U32 then
					a0 = ctx
					invoke _imm_find_or_add
				elseif tmp == shir.SH_OP_DISCARD then
					a0 = ctx
					a1 = DXOP_DISCARD
					invoke _imm_find_or_add
				end
			elseif tmp == shir.SH_OP_FS_OUT then
				if a1 <u shir.SH_MRT_MAX then
					t1 = a1
					t1 += 1
					t0:32 = mem32[ctx + Ctx.num_mrts]
					if t1 >u t0 then
						mem32[ctx + Ctx.num_mrts] = t1:32
					end
					a0 = a2
					a0 &= 3
					a1 <<= 1
					invoke _shl64
					t1:32 = mem32[ctx + Ctx.mrt_fmts_packed]
					t1 |= res
					mem32[ctx + Ctx.mrt_fmts_packed] = t1:32
				end
			elseif tmp == shir.SH_OP_IF then
				t0:32 = mem32[ctx + Ctx.num_bbs]
				t0 += 1
				mem32[ctx + Ctx.num_bbs] = t0:32
			elseif tmp == shir.SH_OP_ELSE then
				t0:32 = mem32[ctx + Ctx.num_bbs]
				t0 += 1
				mem32[ctx + Ctx.num_bbs] = t0:32
			elseif tmp == shir.SH_OP_ENDIF then
				t0:32 = mem32[ctx + Ctx.num_bbs]
				t0 += 1
				mem32[ctx + Ctx.num_bbs] = t0:32
			elseif tmp == shir.SH_OP_WHILE_BEGIN then
				t0:32 = mem32[ctx + Ctx.num_bbs]
				t0 += 1
				mem32[ctx + Ctx.num_bbs] = t0:32
			elseif tmp == shir.SH_OP_WHILE_COND then
				t0:32 = mem32[ctx + Ctx.num_bbs]
				t0 += 1
				mem32[ctx + Ctx.num_bbs] = t0:32
			elseif tmp == shir.SH_OP_WHILE_END then
				t0:32 = mem32[ctx + Ctx.num_bbs]
				t0 += 1
				mem32[ctx + Ctx.num_bbs] = t0:32
			elseif tmp == shir.SH_OP_DISCARD then
				a0 = ctx
				a1 = DXOP_DISCARD
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_BFE_U32 then
				mem32[stack + frame._pad] = a3:32
				a0 = ctx
				a1 = a3
				a1 &= 31
				invoke _imm_find_or_add
				t0:32 = mem32[stack + frame._pad]
				t0 >>= 8
				t0 &= 31
				if t0 == 0 then
					a1 = 0
				else
					a0 = 1
					a1 = t0
					invoke _shl64
					a1 = res
					a1 -= 1
				end
				a0 = ctx
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_UNPACK_UNORM4X8_F32 then
				a1 = a3
				a1 &= 3
				a1 <<= 3
				a0 = ctx
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 0xFF
				invoke _imm_find_or_add
				a0 = ctx
				movi @a1, 0x3b808081
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_PACK_UNORM4X8_F32 then
				a0 = ctx
				a1 = DXOP_FSAT
				invoke _imm_find_or_add
				a0 = ctx
				movi @a1, 0x437f0000
				invoke _imm_find_or_add
				a0 = ctx
				movi @a1, 0x3f000000
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 0
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 8
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 16
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 24
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_F16_LO_TO_F32 then
				goto .p0_f16
			elseif tmp == shir.SH_OP_F16_HI_TO_F32 then
				goto .p0_f16
			elseif tmp == shir.SH_OP_PACK_F16 then
				.p0_f16:
				a0 = ctx
				a1 = 16
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 0x8000
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 10
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 31
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 112
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 23
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 0x3FF
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 13
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 0x7FFF
				invoke _imm_find_or_add
				a0 = ctx
				a1 = 0xFF
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_LOAD_U32 then
				a0 = ctx
				a1 = a2
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_STORE_U32 then
				a0 = ctx
				invoke _imm_find_or_add
			elseif tmp == shir.SH_OP_MOV_IMM then
				a0 = ctx
				a1 = a3
				invoke _imm_find_or_add
			elseif tmp >=u shir.SH_OP_SHL_U32_IMM then
				if tmp <=u shir.SH_OP_OR_U32_IMM then
					a0 = ctx
					a1 = a3
					invoke _imm_find_or_add
				elseif tmp >=u shir.SH_OP_FADD_IMM then
					if tmp <=u shir.SH_OP_FMAAK then
						a0 = ctx
						a1 = a3
						invoke _imm_find_or_add
					elseif tmp == shir.SH_OP_SHR_S32_IMM then
						a0 = ctx
						a1 = a3
						invoke _imm_find_or_add
					elseif tmp == shir.SH_OP_ATOMIC_ADD_F32 then
						a0 = ctx
						a1 = a3
						invoke _imm_find_or_add
					elseif tmp == shir.SH_OP_ATOMIC_CAS_U32 then
						a0 = ctx
						a1 = a3
						a1 >>= 8
						a1 &= 0xFF
						invoke _imm_find_or_add
					end
				elseif tmp == shir.SH_OP_ATOMIC_ADD_U32 then
					a0 = ctx
					a1 = a3
					invoke _imm_find_or_add
				end
			end

			op_i += 1
			goto .p0_loop

			.p0_done:
			// ---- Emit 32-byte DXBC Header + 5 PartOffset placeholders (52 bytes) ----
			a0 = ctx
			movi @a1, FOURCC_DXBC
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u64
			a0 = ctx
			a1 = 0
			invoke _put_u64
			a0 = ctx
			a1 = 1
			invoke _put_u32
			a0 = ctx
			a1 = 0
			invoke _put_u32
			a0 = ctx
			a1 = 5
			invoke _put_u32
			op_i = 0
			while op_i <u 5 do
				a0 = ctx
				a1 = 0
				invoke _put_u32
				op_i += 1
			end

			// ---- Chunk 0: SFI0 (8 bytes) ----
			t0 = mem64[ctx + Ctx.pos]
			mem32[stack + frame.part_offs + 0] = t0:32
			a0 = ctx
			movi @a1, FOURCC_SFI0
			invoke _put_u32
			a0 = ctx
			a1 = 8
			invoke _put_u32
			t0 = 0
			t1:32 = mem32[ctx + Ctx.sm66]
			if t1:32 ~= 0 then
				movi @a2, SFI0_RESOURCE_HEAP_INDEXING
				t0 |= a2
				t1:32 = mem32[ctx + Ctx.num_texs]
				if t1 >u 0 then
					movi @a2, SFI0_SAMPLER_HEAP_INDEXING
					t0 |= a2
				end
			end
			a0 = ctx
			a1 = t0
			invoke _put_u64

			// ---- Chunk 1: ISG1 ----
			t0 = mem64[ctx + Ctx.pos]
			mem32[stack + frame.part_offs + 4] = t0:32
			a0 = ctx
			a1 = 0
			invoke _emit_sig_chunk

			// ---- Chunk 2: OSG1 ----
			t0 = mem64[ctx + Ctx.pos]
			mem32[stack + frame.part_offs + 8] = t0:32
			a0 = ctx
			a1 = 1
			invoke _emit_sig_chunk

			// ---- Chunk 3: PSV0 ----
			t0 = mem64[ctx + Ctx.pos]
			mem32[stack + frame.part_offs + 12] = t0:32
			a0 = ctx
			invoke _emit_psv_chunk

			// ---- Chunk 4: DXIL ----
			t0 = mem64[ctx + Ctx.pos]
			mem32[stack + frame.part_offs + 16] = t0:32
			a0 = ctx
			invoke _emit_dxil_chunk

			// Pad final container to 4-byte boundary & check overflow
			a0 = ctx
			invoke _put_pad4
			t0:32 = mem32[ctx + Ctx.ovf]
			if t0:32 ~= 0 then
				res = -2
				goto .done
			end

			// Patch TotalSize (+24) and PartOffsets[0..4] (+32..+51)
			a0 = mem64[ctx + Ctx.out]
			a1 = mem64[ctx + Ctx.pos]
			mem32[a0 + 24] = a1:32
			t0:32 = mem32[stack + frame.part_offs + 0]
			mem32[a0 + 32] = t0:32
			t0:32 = mem32[stack + frame.part_offs + 4]
			mem32[a0 + 36] = t0:32
			t0:32 = mem32[stack + frame.part_offs + 8]
			mem32[a0 + 40] = t0:32
			t0:32 = mem32[stack + frame.part_offs + 12]
			mem32[a0 + 44] = t0:32
			t0:32 = mem32[stack + frame.part_offs + 16]
			mem32[a0 + 48] = t0:32

			// Patch DXBC MD5-variant digest at [4..20)
			invoke _dxbc_md5_patch

			// Populate optional ShaderArtifact
			tmp = mem64[stack + frame.art_ptr]
			a1 = mem64[ctx + Ctx.pos]
			if tmp ~= 0 then
				mem64[tmp + shir.ShaderArtifact.code_bytes] = a1
				t0 = a1
				t0 >>= 2
				mem32[tmp + shir.ShaderArtifact.instr_units] = t0:32
				t0:32 = mem32[ctx + Ctx.has_vreg]
				if t0 ~= 0 then
					t0:32 = mem32[ctx + Ctx.max_vreg]
					t0 += 1
				end
				mem32[tmp + shir.ShaderArtifact.full_regs] = t0:32
				t0:32 = mem32[ctx + Ctx.num_unifs]
				t0 += 3
				t0 >>= 2
				mem32[tmp + shir.ShaderArtifact.const_vec4s] = t0:32
				t0:32 = mem32[ctx + Ctx.num_bufs]
				mem32[tmp + shir.ShaderArtifact.buf_cbase] = t0:32
				t0:32 = mem32[ctx + Ctx.num_unifs]
				t1:32 = mem32[ctx + Ctx.num_texs]
				t1 <<= 16
				t0 |= t1
				mem32[tmp + shir.ShaderArtifact.user_cbase] = t0:32
				t0:32 = mem32[ctx + Ctx.stage]
				t1:32 = mem32[ctx + Ctx.sm66]
				t1 <<= 2
				t0 |= t1
				mem32[tmp + shir.ShaderArtifact.flags] = t0:32
			end

			res = a1
			.done:
		end
		ret
	end

// ---- Public Entry Points ----

align 4
lower:
	do
		frame save abi.lr, locals(args: LowerArgs), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			mem64[stack + frame.args + LowerArgs.ir] = a0
			mem64[stack + frame.args + LowerArgs.out_buf] = a1
			mem64[stack + frame.args + LowerArgs.cap] = a2
			mem64[stack + frame.args + LowerArgs.out_art] = a3
			addr_stack @a0, frame.args
			a1 = 0
			invoke _lower_impl
		end
		ret
	end

align 4
lower_sm66:
	do
		frame save abi.lr, locals(args: LowerArgs), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			mem64[stack + frame.args + LowerArgs.ir] = a0
			mem64[stack + frame.args + LowerArgs.out_buf] = a1
			mem64[stack + frame.args + LowerArgs.cap] = a2
			mem64[stack + frame.args + LowerArgs.out_art] = a3
			addr_stack @a0, frame.args
			a1 = 1
			invoke _lower_impl
		end
		ret
	end

end
