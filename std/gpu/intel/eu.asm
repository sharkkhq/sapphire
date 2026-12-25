// std/gpu/intel/eu.asm — Layer 1: Intel EU 128-Bit 3-ISA Encoder & Portable ShaderIr Lowerer
// Targets: ISA_GEN9 (Gen8/9 Pre_Xe, SIMD8), ISA_GEN12 (Gen12.0 Xe, SIMD8),
//          ISA_XE (Gen12.5/12.7 Xe LSC, SIMD8), ISA_XE2 (Xe2/Xe3 Xe2 LSC, 64B GRF, SIMD16).
// Dependencies: Layer 0 (std/gpu/types.asm), Layer 1 (std/gpu/shader_ir.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Verified against Mesa pre_xe.json, xe.json, gen_opcodes.py, gen_encoding*.cpp, brw_reg_type.c.

module_version 1, 0, 0

import "../types.asm" as gt
import "../shader_ir.asm" as shir

// ============================================================================
// Public Constants, Targets & Enums
// ============================================================================

INSN_BYTES = 16
CODE_ALIGN = 64
MAX_VREG   = 64
MAX_BUFS   = 4
MAX_UNIFS  = 64
MAX_TEXS   = 16
CF_MAX     = 16

ISA_GEN9  = 0 // advise:ignore enum-opportunity (Gen8/9 Pre_Xe, 32B GRF, SIMD8)
ISA_GEN12 = 1 // Gen12.0 Xe (32B GRF, SIMD8, 8-bit SWSB, HDC1 A64 + BTI 0xFE SLM)
ISA_XE    = 2 // Gen12.5/12.7 Xe (32B GRF, SIMD8, multi-pipe SWSB, LSC UGM/SLM)
ISA_XE2   = 3 // Xe2/Xe3 Xe2 (64B GRF, SIMD16, 10-bit SWSB, LSC UGM/SLM)

// Preserved Xe hardware opcode & SFID constants
OP_SYNC = 0x01
OP_SEND = 0x31
OP_MAD  = 0x5b
OP_NOP  = 0x60
OP_MOV  = 0x61

SFID_NULL           = 0
SFID_SAMPLER        = 2
SFID_GATEWAY        = 3
SFID_RENDER_CACHE   = 5
SFID_THREAD_SPAWNER = 7
SFID_HDC0           = 10
SFID_HDC1           = 12
SFID_SLM            = 14
SFID_UGM            = 15

enum ExecSize
	SIMD1 = 0
	SIMD2 = 1
	SIMD4 = 2
	SIMD8 = 3
	SIMD16 = 4
	SIMD32 = 5
end

// Canonical data type IDs (mapped per-ISA via _type_tbl)
enum DataType
	UD = 0
	D = 1
	UW = 2
	W = 3
	UB = 4
	B = 5
	F = 6
	HF = 7
	UQ = 8
	UV = 9
end

// Unified GRF register map (1 GRF per vreg across all 4 ISAs)
enum GrfMap
	WG_ID = 0     // r0: HW thread header (r0.1=wg.x, r0.2=bar, r0.6=wg.y, r0.7=wg.z)
	CURBE_BUF = 1 // Gen9/12: r1=buf0..buf3; Xe/Xe2: r1..r3=HW UW local_id.xyz
	INLINE = 4    // Xe/Xe2: r4.0..1=arg_va_lo/hi
	XE_BUF = 5    // Xe/Xe2: r5=preloaded buf0..buf3
	SUBGRP = 10   // Gen9/12: r10.0=subgroup_id
	LOCAL_ID = 11 // r11..r13: computed/zero-extended UD local_id.xyz
	STAGE_IN = 14 // r14..r15: VS/FS inputs & instance/prim IDs
	VREG0 = 16    // r16..r79: 64 portable virtual registers
	SCR_ADDR = 80 // advise:ignore enum-opportunity (r80..r81: interleaved 64-bit A64 addresses)
	SCR_DATA = 82 // advise:ignore enum-opportunity (r82: store / atomic operand 0)
	SCR_DATA2 = 83 // r83: CAS operand 1 (desired)
	SCR_TMP = 84  // r84..r87: 4 scratch GRFs (also 4-GRF sampler RGBA result)
	SCR_TMP2 = 85
	SCR_TMP3 = 86
	SCR_TMP4 = 87
	SCR_BAR = 88  // r88: barrier m0 payload & fence readback
	SCR_EOT = 112 // r112..r115: HW-mandatory EOT payload range
end

// Internal canonical EU opcode indices (into _op_tbl: 2 bytes/row [pre_xe, xe])
enum EuOp
	NOP = 0
	MOV = 1
	SEL = 2
	NOT = 3
	AND = 4
	OR = 5
	XOR = 6
	SHR = 7
	SHL = 8
	ASR = 9
	CMP = 10
	BFE = 11
	SYNC = 12
	WAIT = 13
	MATH = 14
	ADD = 15
	MUL = 16
	FRC = 17
	RNDD = 18
	MAD = 19
	SEND = 20
	IF = 21
	ELSE = 22
	ENDIF = 23
	WHILE = 24
	BREAK = 25
	HALT = 26
end

// Condition modifiers, math functions, sync functions
COND_NONE = 0 // advise:ignore enum-opportunity
COND_Z    = 1
COND_NZ   = 2
COND_G    = 3
COND_GE   = 4
COND_L    = 5
COND_LE   = 6

MATH_INV   = 1 // advise:ignore enum-opportunity
MATH_LOG   = 2
MATH_EXP   = 3
MATH_SQRT  = 4
MATH_RSQ   = 5
MATH_SIN   = 6
MATH_COS   = 7
MATH_IDIVQ = 12
MATH_IDIVR = 13

SYNC_NOP   = 0x0 // advise:ignore enum-opportunity
SYNC_ALLWR = 0x3
SYNC_BAR   = 0xe

// Compact 16-bit-friendly packed operand format:
//   [7:0]=reg_nr, [11:8]=DataType, [13:12]=region, [14]=abs, [15]=neg, [21:16]=subnr(bytes), [22]=is_arf
OP_TYPE_SH = 8
OP_RGN_SH  = 12
OP_ABS     = 1 << 14
OP_NEG     = 1 << 15
OP_SUB_SH  = 16
OP_ARF     = 1 << 22
OP_RGN_DDX = 1 << 23 // <2;2,0> (2x2 quad DDX)
OP_RGN_DDY = 1 << 24 // <4;4,0> (2x2 quad DDY)
RGN_VEC    = 0 // advise:ignore enum-opportunity (<simd;simd,1>)
RGN_SCAL   = 1 // <0;1,0>
RGN_STR2   = 2 // <simd*2;simd,2> (dst hstride=2)
RGN_IMM    = 3 // immediate32
OP_IMM_UD  = RGN_IMM << OP_RGN_SH
OP_IMM_D   = (DataType.D << OP_TYPE_SH) | (RGN_IMM << OP_RGN_SH)
OP_IMM_F   = (DataType.F << OP_TYPE_SH) | (RGN_IMM << OP_RGN_SH)
OP_IMM_UV  = (DataType.UV << OP_TYPE_SH) | (RGN_IMM << OP_RGN_SH)
OP_NULL_UD = OP_ARF
OP_N0_UD   = 0x90 | OP_ARF | (RGN_SCAL << OP_RGN_SH)

// Compact 16-bit-friendly op_ctrl format for _emit_alu:
//   [4:0]=EuOp, [5]=sat, [6]=pred_en, [7]=has_src1, [11:8]=cmod/math_fc/sync_fc,
//   [14:12]=esz_ovr(0=simd,1=SIMD1,4=SIMD8), [15]=no_mask, [16]=pred_inv, [19:17]=swsb_kind, [20]=no_dst
CTRL_SAT       = 1 << 5
CTRL_PRED      = 1 << 6
CTRL_HAS_SRC1  = 1 << 7
CTRL_FC_SH     = 8
CTRL_ESZ_SH    = 12
CTRL_ESZ_SIMD1 = 1 << 12
CTRL_ESZ_SIMD8 = 4 << 12
CTRL_NOMASK    = 1 << 15
CTRL_PRED_INV  = 1 << 16
CTRL_SW_SH     = 17
CTRL_NO_DST    = 1 << 20

SW_AUTO = 0 // advise:ignore enum-opportunity (0 on Gen9, @1 on Gen12, A@1 on Xe/Xe2)
SW_NONE = 1 // 0 on all ISAs
SW_SET0 = 2 // $0
SW_DST0 = 3 // $0.dst
SW_SRC0 = 4 // $0.src

// SEND sfid_flags bitfields (fits in 16 bits!):
//   [3:0]=sfid, [6:4]=esz_ovr, [8]=eot, [9]=no_mask, [10]=dst_null, [11]=src1_null, [14:12]=swsb_kind
SND_SIMD1     = 1 << 4
SND_SIMD8     = 4 << 4
SND_EOT       = 1 << 8
SND_NOMASK    = 1 << 9
SND_DST_NULL  = 1 << 10
SND_SRC1_NULL = 1 << 11
SND_SW_SH     = 12

// Hardware SEND descriptors (verified against Mesa brw_eu.h & gen_encoding.cpp)
DESC_UGM_LOAD_D32    = 0x04100580
DESC_UGM_LOAD_S1     = 0x02100580
DESC_UGM_STORE_D32   = 0x04000584
DESC_SLM_LOAD_D32    = 0x02100500
DESC_SLM_STORE_D32   = 0x02000504
DESC_UGM_ATOM_ADD    = 0x0414058c
DESC_UGM_ATOM_FADD   = 0x04140593
DESC_UGM_ATOM_CAS    = 0x04140592
DESC_SLM_FENCE       = 0x0210029f
DESC_HDC_A64_LOAD    = 0x04146efd
DESC_HDC_A64_ST_G9   = 0x06066efd
DESC_HDC_A64_ST_G12  = 0x04066efd
DESC_HDC_SLM_LOAD    = 0x02106efe
DESC_HDC_SLM_ST_G9   = 0x04026efe
DESC_HDC_SLM_ST_G12  = 0x02026efe
DESC_HDC_ADD_G9      = 0x0614a7fd
DESC_HDC_ADD_G12     = 0x0414a7fd
DESC_HDC_CAS_G9      = 0x0814aefd
DESC_HDC_CAS_G12     = 0x0414aefd
DESC_HDC0_FENCE_G9   = 0x0211e000
DESC_HDC0_FENCE_G12  = 0x0211e0fe
DESC_GTWY_BARRIER    = 0x02000004
DESC_EOT_G9          = 0x02000010
DESC_EOT_XE          = 0x02000000
DESC_SAMPLER_BASE    = 0x04420000
DESC_SAMPLER_XE2     = 0x04440000

F32_TWO_PI  = 0x40c90fdb
F32_HALF    = 0x3f000000
F32_255     = 0x437f0000
F32_INV_255 = 0x3b808081

CF_IF      = 1 // advise:ignore enum-opportunity
CF_IF_ELSE = 2
CF_WHILE   = 3

struct CfEntry
	kind:    u32 // +0
	ip_open: u32 // +4
	ip_else: u32 // +8
	ip_hdr:  u32 // +12
end
assert CfEntry.SIZE == 16

struct LowerCtx
	out_buf:      u64 // +0
	out_cap:      u64 // +8
	pos:          u64 // +16
	cf_base:      u64 // +24
	isa:          u32 // +32
	simd_sz:      u32 // +36
	simd_w:       u32 // +40
	buf_reg:      u32 // +44
	cf_sp:        u32 // +48
	max_cf:       u32 // +52
	uses_barrier: u32 // +56
	has_eot:      u32 // +60
	shared_bytes: u32 // +64
	uses_shared:  u32 // +68
	last_was_cf:  u32 // +72
	err:          u32 // +76
end
assert LowerCtx.SIZE == 80

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

if_abi win64_x64
else

	// hydro: function encode_nop(out_ptr: *u32)
	contract encode_nop
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function lower(ir: *const u8, out_buf: *u8, cap_bytes: u64, out_art: *u8): i64
	contract lower
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 688
		stack_net 0
	end

	// hydro: function lower_isa(ir: *const u8, out_buf: *u8, cap_bytes: u64, out_art: *u8, isa_id: u32): i64
	contract lower_isa
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 688
		stack_net 0
	end

	contract _emit_raw
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _swsb_bits
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _hw_type
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _emit_alu
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _mov_op
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _mov_imm_op
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _emit_3src
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract _emit_send
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract _emit_send_ex
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract _emit_sync
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract _emit_nop
		inputs    abi.arg0
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 16
		stack_net 0
	end

	contract _emit_eot
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _emit_branch
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _patch_branch
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _emit_math
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	contract _emit_mul_u32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract _emit_udivmod
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract _emit_arg_load
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _emit_a64_addr
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract _emit_prologue
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 272
		stack_net 0
	end

	contract _emit_barrier
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _emit_cmp_flag
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	contract _emit_atomic_fadd_cas
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 240
		stack_net 0
	end

	contract _emit_pack_unorm4x8
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

end

// ============================================================================
// Portable Implementation & Tables (0 bytes emitted until `emit eu.text`)
// ============================================================================

region text, align=16

if_abi win64_x64
else

	// Canonical EuOp -> [pre_xe_hw, xe_hw]
	_op_tbl:
		byte 0x7e, 0x60, 0x01, 0x61 // NOP, MOV
		byte 0x02, 0x62, 0x04, 0x64 // SEL, NOT
		byte 0x05, 0x65, 0x06, 0x66 // AND, OR
		byte 0x07, 0x67, 0x08, 0x68 // XOR, SHR
		byte 0x09, 0x69, 0x0c, 0x6c // SHL, ASR (12 pre_xe, 108=0x6c xe/xe2)
		byte 0x10, 0x70, 0x18, 0x78 // CMP, BFE
		byte 0x00, 0x01, 0x30, 0x30 // SYNC, WAIT
		byte 0x38, 0x38, 0x40, 0x40 // MATH, ADD
		byte 0x41, 0x41, 0x43, 0x43 // MUL, FRC
		byte 0x45, 0x45, 0x5b, 0x5b // RNDD, MAD
		byte 0x31, 0x31, 0x22, 0x22 // SEND, IF
		byte 0x24, 0x24, 0x25, 0x25 // ELSE, ENDIF
		byte 0x27, 0x27, 0x28, 0x28 // WHILE, BREAK
		byte 0x2a, 0x2a             // HALT (discard/kill active lanes)

		// DataType (0..9) -> [pre_xe_reg, pre_xe_imm, xe_reg_imm, xe_3src_short]
	_type_tbl:
		byte 0, 0, 2, 2   // UD
		byte 1, 1, 6, 6   // D
		byte 2, 2, 1, 1   // UW
		byte 3, 3, 5, 5   // W
		byte 4, 4, 0, 0   // UB
		byte 5, 5, 4, 4   // B
		byte 7, 7, 10, 2  // F
		byte 10, 11, 9, 1 // HF
		byte 8, 8, 3, 3   // UQ
		byte 4, 4, 0, 0   // UV (Pre_Xe imm=4, Xe/Xe2 imm=0)

		// SH_CMP_* (0..5: LT, LE, GT, GE, EQ, NE) -> Intel COND_*
	_cmp_tbl:
		byte COND_L, COND_LE, COND_G, COND_GE, COND_Z, COND_NZ

		// SWSB table: 4 ISAs x 8 bytes/row (AUTO, NONE, SET0, DST0, SRC0, pad x3)
	_swsb_tbl:
		byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
		byte 0x01, 0x00, 0x40, 0x20, 0x30, 0x00, 0x00, 0x00
		byte 0x09, 0x00, 0x40, 0x20, 0x30, 0x00, 0x00, 0x00
		byte 0x09, 0x00, 0xc0, 0x80, 0xa0, 0x00, 0x00, 0x00

		align 4

	encode_nop:
		do
			let out @ abi.arg0, tmp @ abi.t0
			tmp = OP_NOP
			mem32[out] = tmp
			tmp = 0
			mem32[out + 4] = tmp
			mem32[out + 8] = tmp
			mem32[out + 12] = tmp
			ret
		end

	_emit_raw:
		do
			let ctx @ abi.arg0, dw0 @ abi.arg1, dw1 @ abi.arg2, dw2 @ abi.arg3, dw3 @ abi.arg4
			let t0 @ abi.t0, t1 @ abi.t1
			t0 = mem32[ctx + LowerCtx.err]
			if t0 ~= 0 then
				ret
			end
			t0 = mem64[ctx + LowerCtx.pos]
			t0 += INSN_BYTES
			t1 = mem64[ctx + LowerCtx.out_cap]
			if t0 >u t1 then
				t0 = 1
				mem32[ctx + LowerCtx.err] = t0
				ret
			end
			t1 = mem64[ctx + LowerCtx.pos]
			mem64[ctx + LowerCtx.pos] = t0
			t0 = mem64[ctx + LowerCtx.out_buf]
			t0 += t1
			mem32[t0] = dw0
			mem32[t0 + 4] = dw1
			mem32[t0 + 8] = dw2
			mem32[t0 + 12] = dw3
			t0 = 0
			mem32[ctx + LowerCtx.last_was_cf] = t0
			ret
		end

	_swsb_bits:
		do
			let isa @ abi.arg0, kind @ abi.arg1
			let t0 @ abi.t0, res @ abi.ret0
			t0 := isa
			t0 <<= 3
			t0 += kind
			addr.near @res, _swsb_tbl
			res += t0
			res = mem8[res]
			ret
		end

	_hw_type:
		do
			let isa @ abi.arg0, dtype @ abi.arg1, is_imm @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			t0 := dtype
			t0 <<= 2
			if isa == ISA_GEN9 then
				if is_imm ~= 0 then
					t0 += 1
				end
			else
				t0 += 2
			end
			addr.near @t1, _type_tbl
			t1 += t0
			res = mem8[t1]
			ret
		end

	_emit_nop:
		do
			let ctx @ abi.arg0, dw0 @ abi.arg1, dw1 @ abi.arg2, dw2 @ abi.arg3, dw3 @ abi.arg4
			let t0 @ abi.t0
			t0 = mem32[ctx + LowerCtx.isa]
			if t0 == ISA_GEN9 then
				dw0 = 0x7e
			else
				dw0 = OP_NOP
			end
			dw1 = 0
			dw2 = 0
			dw3 = 0
			tail_invoke _emit_raw
		end

	_mov_op:
		do
			let p_dst @ abi.arg1, p_src @ abi.arg2
			let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			a3 := p_src
			a2 := p_dst
			a1 = EuOp.MOV
			a4 = 0
			a5 = 0
			tail_invoke _emit_alu
		end

	_mov_imm_op:
		do
			let p_dst @ abi.arg1, p_src_imm @ abi.arg2, p_val @ abi.arg3
			let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			a5 := p_val
			a3 := p_src_imm
			a2 := p_dst
			a1 = EuOp.MOV
			a4 = 0
			tail_invoke _emit_alu
		end

	_emit_sync:
		do
			let ctx @ abi.arg0, fc @ abi.arg1, sw @ abi.arg2
			let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let t0 @ abi.t0, t1 @ abi.t1
			t0 = mem32[ctx + LowerCtx.isa]
			if t0 == ISA_GEN9 then
				ret
			end
			t0 := fc
			t0 <<= CTRL_FC_SH
			movi @t1, EuOp.SYNC | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_NO_DST
			t0 |= t1
			sw <<= CTRL_SW_SH
			t0 |= sw
			a1 := t0
			movi @a2, OP_NULL_UD
			movi @a3, OP_NULL_UD
			a4 = 0
			a5 = 0
			tail_invoke _emit_alu
		end

	_emit_eot:
		do
			let p_ctx @ abi.arg0
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, t0 @ abi.t0
			frame save abi.s0, abi.lr, align 16
				ctx := p_ctx
				a0 := ctx
				a1 = EuOp.MOV | CTRL_NOMASK
				a2 = GrfMap.SCR_EOT
				a3 = GrfMap.WG_ID
				a4 = 0
				a5 = 0
				invoke _emit_alu
				t0 = mem32[ctx + LowerCtx.isa]
				a0 := ctx
				a2 = 0
				a3 = GrfMap.SCR_EOT
				a4 = 0
				if t0 == ISA_GEN9 then
					a1 = SFID_THREAD_SPAWNER | SND_SIMD8 | SND_EOT | SND_NOMASK | SND_DST_NULL | SND_SRC1_NULL
					movi @a5, DESC_EOT_G9
				elseif t0 == ISA_GEN12 then
					a1 = SFID_THREAD_SPAWNER | SND_SIMD8 | SND_EOT | SND_NOMASK | SND_DST_NULL | SND_SRC1_NULL | (SW_AUTO << SND_SW_SH)
					movi @a5, DESC_EOT_XE
				else
					a1 = SFID_GATEWAY | SND_EOT | SND_NOMASK | SND_DST_NULL | SND_SRC1_NULL | (SW_AUTO << SND_SW_SH)
					movi @a5, DESC_EOT_XE
				end
				invoke _emit_send
			end
			ret
		end

	// _emit_alu(ctx, op_ctrl, dst_op, src0_op, src1_op, imm32)
	_emit_alu:
		do
			let p_ctx @ abi.arg0, p_ctrl @ abi.arg1, p_dst @ abi.arg2
			let p_s0 @ abi.arg3, p_s1 @ abi.arg4, p_imm @ abi.arg5
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let ctx @ abi.s0, ctrl @ abi.s1, dw0 @ abi.s2, dw1 @ abi.s3, dw2 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dst_op: u32, s0_op: u32, s1_op: u32, imm_v: u32, isa: u32, esz: u32, dw3: u32, hw_op: u32, swsb: u32), align 16
				ctx := p_ctx
				ctrl := p_ctrl
				mem32[stack + frame.dst_op] = p_dst
				mem32[stack + frame.s0_op] = p_s0
				mem32[stack + frame.s1_op] = p_s1
				mem32[stack + frame.imm_v] = p_imm
				t0 = mem32[ctx + LowerCtx.isa]
				mem32[stack + frame.isa] = t0

				t1 := ctrl
				t1 >>= CTRL_ESZ_SH
				t1 &= 7
				if t1 == 0 then
					t1 = mem32[ctx + LowerCtx.simd_sz]
				else
					t1 -= 1
				end
				mem32[stack + frame.esz] = t1

				t1 := ctrl
				t1 &= 0x1f
				t1 <<= 1
				if t0 ~= ISA_GEN9 then
					t1 += 1
				end
				addr.near @a0, _op_tbl
				a0 += t1
				t1 = mem8[a0]
				mem32[stack + frame.hw_op] = t1

				a0 := t0
				a1 := ctrl
				a1 >>= CTRL_SW_SH
				a1 &= 7
				invoke _swsb_bits
				mem32[stack + frame.swsb] = res

				dw0 = 0
				dw1 = 0
				dw2 = 0
				mem32[stack + frame.dw3] = dw0

				t0 = mem32[stack + frame.isa]
				if t0 == ISA_GEN9 then
					// ---- Pre_Xe (Gen8/9) ----
					dw0 = mem32[stack + frame.hw_op]
					t0 = mem32[stack + frame.esz]
					t0 <<= 21
					dw0 |= t0
					t0 := ctrl
					t0 >>= CTRL_FC_SH
					t0 &= 0xf
					t0 <<= 24
					dw0 |= t0
					t0 := ctrl
					t0 &= CTRL_PRED
					if t0 ~= 0 then
						dw0 |= 1 << 16
					end
					t0 := ctrl
					t0 &= CTRL_PRED_INV
					if t0 ~= 0 then
						dw0 |= 1 << 20
					end
					t0 := ctrl
					t0 &= CTRL_SAT
					if t0 ~= 0 then
						movi @t1, 1 << 31
						dw0 |= t1
					end

					t0 := ctrl
					t0 &= CTRL_NOMASK
					if t0 ~= 0 then
						dw1 |= 1 << 2
					end
					t0 := ctrl
					t0 &= CTRL_NO_DST
					if t0 == 0 then
						t1 = mem32[stack + frame.dst_op]
						t0 := t1
						t0 &= OP_ARF
						if t0 == 0 then
							dw1 |= 1 << 3
						end
						a0 = ISA_GEN9
						a1 := t1
						a1 >>= OP_TYPE_SH
						a1 &= 0xf
						a2 = 0
						invoke _hw_type
						res <<= 5
						dw1 |= res
						t1 = mem32[stack + frame.dst_op]
						t0 := t1
						t0 >>= OP_SUB_SH
						t0 &= 0x1f
						t0 <<= 16
						dw1 |= t0
						t0 := t1
						t0 &= 0xff
						t0 <<= 21
						dw1 |= t0
						t0 := t1
						t0 >>= OP_RGN_SH
						t0 &= 3
						if t0 == RGN_STR2 then
							movi @t0, 2 << 29
						else
							movi @t0, 1 << 29
						end
						dw1 |= t0
					end

					// Src0
					t1 = mem32[stack + frame.s0_op]
					t0 := t1
					t0 >>= OP_RGN_SH
					t0 &= 3
					if t0 == RGN_IMM then
						dw1 |= 3 << 9
						a0 = ISA_GEN9
						a1 := t1
						a1 >>= OP_TYPE_SH
						a1 &= 0xf
						a2 = 1
						invoke _hw_type
						t0 := res
						t0 <<= 11
						dw1 |= t0
						res <<= 27
						dw2 |= res
						t0 = mem32[stack + frame.imm_v]
						mem32[stack + frame.dw3] = t0
					else
						t0 := t1
						t0 &= OP_ARF
						if t0 == 0 then
							dw1 |= 1 << 9
						end
						a0 = ISA_GEN9
						a1 := t1
						a1 >>= OP_TYPE_SH
						a1 &= 0xf
						a2 = 0
						invoke _hw_type
						res <<= 11
						dw1 |= res
						t1 = mem32[stack + frame.s0_op]
						t0 := t1
						t0 >>= OP_SUB_SH
						t0 &= 0x1f
						dw2 |= t0
						t0 := t1
						t0 &= 0xff
						t0 <<= 5
						dw2 |= t0
						t0 := t1
						t0 &= OP_ABS
						if t0 ~= 0 then
							dw2 |= 1 << 13
						end
						t0 := t1
						t0 &= OP_NEG
						if t0 ~= 0 then
							dw2 |= 1 << 14
						end
						t0 := t1
						t0 >>= OP_RGN_SH
						t0 &= 3
						if t0 == RGN_VEC then
							movi @t0, (1 << 16) | (3 << 18) | (4 << 21)
							dw2 |= t0
						elseif t0 == RGN_STR2 then
							movi @t0, (2 << 16) | (3 << 18) | (5 << 21)
							dw2 |= t0
						else
							t0 := t1
							t0 &= OP_RGN_DDX
							if t0 ~= 0 then
								movi @t0, (1 << 18) | (2 << 21)
								dw2 |= t0
							else
								t0 := t1
								t0 &= OP_RGN_DDY
								if t0 ~= 0 then
									movi @t0, (2 << 18) | (3 << 21)
									dw2 |= t0
								end
							end
						end
					end

					// Src1
					t0 := ctrl
					t0 &= CTRL_HAS_SRC1
					if t0 ~= 0 then
						t1 = mem32[stack + frame.s1_op]
						t0 := t1
						t0 >>= OP_RGN_SH
						t0 &= 3
						if t0 == RGN_IMM then
							movi @t0, 3 << 25
							dw2 |= t0
							a0 = ISA_GEN9
							a1 := t1
							a1 >>= OP_TYPE_SH
							a1 &= 0xf
							a2 = 1
							invoke _hw_type
							res <<= 27
							dw2 |= res
							t0 = mem32[stack + frame.imm_v]
							mem32[stack + frame.dw3] = t0
						else
							t0 := t1
							t0 &= OP_ARF
							if t0 == 0 then
								movi @t0, 1 << 25
								dw2 |= t0
							end
							a0 = ISA_GEN9
							a1 := t1
							a1 >>= OP_TYPE_SH
							a1 &= 0xf
							a2 = 0
							invoke _hw_type
							res <<= 27
							dw2 |= res
							t1 = mem32[stack + frame.s1_op]
							a2 := t1
							a2 >>= OP_SUB_SH
							a2 &= 0x1f
							t0 := t1
							t0 &= 0xff
							t0 <<= 5
							a2 |= t0
							t0 := t1
							t0 &= OP_ABS
							if t0 ~= 0 then
								a2 |= 1 << 13
							end
							t0 := t1
							t0 &= OP_NEG
							if t0 ~= 0 then
								a2 |= 1 << 14
							end
							t0 := t1
							t0 >>= OP_RGN_SH
							t0 &= 3
							if t0 == RGN_VEC then
								movi @t0, (1 << 16) | (3 << 18) | (4 << 21)
								a2 |= t0
							elseif t0 == RGN_STR2 then
								movi @t0, (2 << 16) | (3 << 18) | (5 << 21)
								a2 |= t0
							else
								t0 := t1
								t0 &= OP_RGN_DDX
								if t0 ~= 0 then
									movi @t0, (1 << 18) | (2 << 21)
									a2 |= t0
								else
									t0 := t1
									t0 &= OP_RGN_DDY
									if t0 ~= 0 then
										movi @t0, (2 << 18) | (3 << 21)
										a2 |= t0
									end
								end
							end
							mem32[stack + frame.dw3] = a2
						end
					end
				else
					// ---- Xe (Gen12/12.5) & Xe2 ----
					dw0 = mem32[stack + frame.hw_op]
					t0 = mem32[stack + frame.swsb]
					t0 <<= 8
					dw0 |= t0
					t0 = mem32[stack + frame.esz]
					t1 = mem32[stack + frame.isa]
					if t1 == ISA_XE2 then
						t0 <<= 18
					else
						t0 <<= 16
					end
					dw0 |= t0
					t0 := ctrl
					t0 &= CTRL_PRED
					if t0 ~= 0 then
						if t1 == ISA_XE2 then
							movi @t0, 1 << 26
						else
							movi @t0, 1 << 24
						end
						dw0 |= t0
					end
					t0 := ctrl
					t0 &= CTRL_PRED_INV
					if t0 ~= 0 then
						movi @t0, 1 << 28
						dw0 |= t0
					end
					t0 := ctrl
					t0 &= CTRL_NOMASK
					if t0 ~= 0 then
						movi @t0, 1 << 31
						dw0 |= t0
					end

					t0 := ctrl
					t0 &= CTRL_SAT
					if t0 ~= 0 then
						dw1 |= 1 << 2
					end
					t0 := ctrl
					t0 &= CTRL_NO_DST
					if t0 ~= 0 then
						dw1 |= 1 << 16
					else
						t1 = mem32[stack + frame.dst_op]
						a0 = mem32[stack + frame.isa]
						a1 := t1
						a1 >>= OP_TYPE_SH
						a1 &= 0xf
						a2 = 0
						invoke _hw_type
						res <<= 4
						dw1 |= res
						t1 = mem32[stack + frame.dst_op]
						t0 := t1
						t0 >>= OP_RGN_SH
						t0 &= 3
						if t0 == RGN_STR2 then
							dw1 |= 2 << 16
						else
							dw1 |= 1 << 16
						end
						t0 := t1
						t0 &= OP_ARF
						if t0 == 0 then
							dw1 |= 1 << 18
						end
						t0 := t1
						t0 >>= OP_SUB_SH
						t0 &= 0x3f
						a2 = mem32[stack + frame.isa]
						if a2 == ISA_XE2 then
							a3 := t0
							a3 &= 1
							a3 <<= 1
							dw1 |= a3
							t0 >>= 1
						end
						t0 &= 0x1f
						t0 <<= 19
						dw1 |= t0
						t0 := t1
						t0 &= 0xff
						t0 <<= 24
						dw1 |= t0
					end

					t0 := ctrl
					t0 >>= CTRL_FC_SH
					t0 &= 0xf
					t0 <<= 28
					dw2 |= t0

					// Src0
					t1 = mem32[stack + frame.s0_op]
					t0 := t1
					t0 >>= OP_RGN_SH
					t0 &= 3
					if t0 == RGN_IMM then
						a0 = mem32[stack + frame.isa]
						a1 := t1
						a1 >>= OP_TYPE_SH
						a1 &= 0xf
						a2 = 1
						invoke _hw_type
						res <<= 8
						dw1 |= res
						dw1 |= 1 << 14
						t0 = mem32[stack + frame.imm_v]
						mem32[stack + frame.dw3] = t0
					else
						a0 = mem32[stack + frame.isa]
						a1 := t1
						a1 >>= OP_TYPE_SH
						a1 &= 0xf
						a2 = 0
						invoke _hw_type
						res <<= 8
						dw1 |= res
						t1 = mem32[stack + frame.s0_op]
						t0 := t1
						t0 &= OP_ABS
						if t0 ~= 0 then
							dw1 |= 1 << 12
						end
						t0 := t1
						t0 &= OP_NEG
						if t0 ~= 0 then
							dw1 |= 1 << 13
						end
						t0 := t1
						t0 &= OP_ARF
						if t0 == 0 then
							dw2 |= 1 << 2
						end
						t0 := t1
						t0 >>= OP_SUB_SH
						t0 &= 0x3f
						a2 = mem32[stack + frame.isa]
						if a2 == ISA_XE2 then
							a3 := t0
							a3 &= 1
							a3 <<= 23
							dw2 |= a3
							t0 >>= 1
						end
						t0 &= 0x1f
						t0 <<= 3
						dw2 |= t0
						t0 := t1
						t0 &= 0xff
						t0 <<= 8
						dw2 |= t0
						t0 := t1
						t0 >>= OP_RGN_SH
						t0 &= 3
						if t0 == RGN_VEC then
							if a2 == ISA_XE2 then
								movi @t0, 1 | (4 << 17) | (5 << 20)
							else
								movi @t0, 1 | (3 << 17) | (4 << 20)
							end
							dw2 |= t0
						elseif t0 == RGN_STR2 then
							if a2 == ISA_XE2 then
								movi @t0, 2 | (4 << 17) | (6 << 20)
							else
								movi @t0, 2 | (3 << 17) | (5 << 20)
							end
							dw2 |= t0
						else
							t0 := t1
							t0 &= OP_RGN_DDX
							if t0 ~= 0 then
								movi @t0, (1 << 17) | (2 << 20)
								dw2 |= t0
							else
								t0 := t1
								t0 &= OP_RGN_DDY
								if t0 ~= 0 then
									movi @t0, (2 << 17) | (3 << 20)
									dw2 |= t0
								end
							end
						end
					end

					// Src1
					t0 := ctrl
					t0 &= CTRL_HAS_SRC1
					if t0 ~= 0 then
						t1 = mem32[stack + frame.s1_op]
						t0 := t1
						t0 >>= OP_RGN_SH
						t0 &= 3
						if t0 == RGN_IMM then
							a0 = mem32[stack + frame.isa]
							a1 := t1
							a1 >>= OP_TYPE_SH
							a1 &= 0xf
							a2 = 1
							invoke _hw_type
							res <<= 24
							dw2 |= res
							dw1 |= 1 << 15
							t0 = mem32[stack + frame.imm_v]
							mem32[stack + frame.dw3] = t0
						else
							a0 = mem32[stack + frame.isa]
							a1 := t1
							a1 >>= OP_TYPE_SH
							a1 &= 0xf
							a2 = 0
							invoke _hw_type
							res <<= 24
							dw2 |= res
							t1 = mem32[stack + frame.s1_op]
							a3 = 0
							t0 := t1
							t0 &= OP_ARF
							if t0 == 0 then
								a3 |= 1 << 2
							end
							t0 := t1
							t0 >>= OP_SUB_SH
							t0 &= 0x3f
							a2 = mem32[stack + frame.isa]
							if a2 == ISA_XE2 then
								t0 >>= 1
							end
							t0 &= 0x1f
							t0 <<= 3
							a3 |= t0
							t0 := t1
							t0 &= 0xff
							t0 <<= 8
							a3 |= t0
							t0 := t1
							t0 &= OP_ABS
							if t0 ~= 0 then
								movi @t0, 1 << 24
								a3 |= t0
							end
							t0 := t1
							t0 &= OP_NEG
							if t0 ~= 0 then
								movi @t0, 1 << 25
								a3 |= t0
							end
							t0 := t1
							t0 >>= OP_RGN_SH
							t0 &= 3
							if t0 == RGN_VEC then
								if a2 == ISA_XE2 then
									movi @t0, 1 | (4 << 17) | (5 << 20)
								else
									movi @t0, 1 | (3 << 17) | (4 << 20)
								end
								a3 |= t0
							elseif t0 == RGN_STR2 then
								if a2 == ISA_XE2 then
									movi @t0, 2 | (4 << 17) | (6 << 20)
								else
									movi @t0, 2 | (3 << 17) | (5 << 20)
								end
								a3 |= t0
							else
								t0 := t1
								t0 &= OP_RGN_DDX
								if t0 ~= 0 then
									movi @t0, (1 << 17) | (2 << 20)
									a3 |= t0
								else
									t0 := t1
									t0 &= OP_RGN_DDY
									if t0 ~= 0 then
										movi @t0, (2 << 17) | (3 << 20)
										a3 |= t0
									end
								end
							end
							mem32[stack + frame.dw3] = a3
						end
					end
				end

				a0 := ctx
				a1 := dw0
				a2 := dw1
				a3 := dw2
				a4 = mem32[stack + frame.dw3]
				invoke _emit_raw
			end
			ret
		end

	// _emit_3src(ctx, op_flags, dst_reg, src0_reg, src1_reg, src2_reg) — F32 MAD (src0 + src1 * src2)
	_emit_3src:
		do
			let p_ctx @ abi.arg0, p_flg @ abi.arg1, p_dst @ abi.arg2
			let p_s0 @ abi.arg3, p_s1 @ abi.arg4, p_s2 @ abi.arg5
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let ctx @ abi.s0, flg @ abi.s1, dw0 @ abi.s2, dw1 @ abi.s3, dw2 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dst_r: u32, s0_r: u32, s1_r: u32, s2_r: u32, dw3: u32), align 16
				ctx := p_ctx
				flg := p_flg
				mem32[stack + frame.dst_r] = p_dst
				mem32[stack + frame.s0_r] = p_s0
				mem32[stack + frame.s1_r] = p_s1
				mem32[stack + frame.s2_r] = p_s2

				t0 = mem32[ctx + LowerCtx.isa]
				if t0 == ISA_GEN9 then
					dw0 = OP_MAD | (1 << 8)
					t1 = mem32[ctx + LowerCtx.simd_sz]
					t1 <<= 21
					dw0 |= t1
					movi @dw1, 0xf << 17
					t1 := flg
					t1 &= 0x100
					if t1 ~= 0 then
						dw1 |= 1 << 8
					end
					t1 = mem32[stack + frame.dst_r]
					t1 <<= 24
					dw1 |= t1
					movi @dw2, (0xe4 << 1) | (0xe4 << 22)
					t1 = mem32[stack + frame.s0_r]
					t1 <<= 12
					dw2 |= t1
					movi @t0, 0xe4 << 11
					t1 = mem32[stack + frame.s1_r]
					t1 <<= 1
					t0 |= t1
					t1 = mem32[stack + frame.s2_r]
					t1 <<= 22
					t0 |= t1
					mem32[stack + frame.dw3] = t0
				else
					a0 := t0
					a1 = SW_AUTO
					invoke _swsb_bits
					dw0 = OP_MAD
					res <<= 8
					dw0 |= res
					t0 = mem32[ctx + LowerCtx.simd_sz]
					t1 = mem32[ctx + LowerCtx.isa]
					if t1 == ISA_XE2 then
						t0 <<= 18
					else
						t0 <<= 16
					end
					dw0 |= t0
					movi @dw1, (1 << 3) | (2 << 4) | (1 << 7) | (2 << 8) | (1 << 11) | (1 << 18)
					t1 = mem32[stack + frame.dst_r]
					t1 <<= 24
					dw1 |= t1
					movi @dw2, 1 | (1 << 2) | (2 << 16) | (1 << 19) | (2 << 24) | (1 << 27)
					t1 := flg
					t1 &= 0x100
					if t1 ~= 0 then
						movi @t1, 1 << 23
						dw2 |= t1
					end
					t1 = mem32[stack + frame.s0_r]
					t1 <<= 8
					dw2 |= t1
					movi @t0, 1 | (1 << 2) | (1 << 16) | (1 << 18)
					t1 = mem32[stack + frame.s1_r]
					t1 <<= 8
					t0 |= t1
					t1 = mem32[stack + frame.s2_r]
					t1 <<= 24
					t0 |= t1
					mem32[stack + frame.dw3] = t0
				end

				a0 := ctx
				a1 := dw0
				a2 := dw1
				a3 := dw2
				a4 = mem32[stack + frame.dw3]
				invoke _emit_raw
			end
			ret
		end

	_emit_send:
		do
			let p_dst @ abi.arg2, p_s1 @ abi.arg4, p_desc @ abi.arg5
			let a4 @ abi.arg4, a5 @ abi.arg5
			p_s1 &= 0xff
			p_s1 <<= 8
			p_dst &= 0xff
			p_dst |= p_s1
			a4 := p_desc
			a5 = 0
			tail_invoke _emit_send_ex
		end

	_emit_send_ex:
		do
			let p_ctx @ abi.arg0, p_sf @ abi.arg1, p_ds1 @ abi.arg2
			let p_s0 @ abi.arg3, p_desc @ abi.arg4, p_ex @ abi.arg5
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let ctx @ abi.s0, sf @ abi.s1, dw0 @ abi.s2, dw1 @ abi.s3, dw2 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dst_r: u32, s0_r: u32, s1_r: u32, desc_v: u32, ex_v: u32, dw3: u32, esz: u32), align 16
				ctx := p_ctx
				sf := p_sf
				t0 := p_ds1
				t0 &= 0xff
				mem32[stack + frame.dst_r] = t0
				t0 := p_ds1
				t0 >>= 8
				t0 &= 0xff
				mem32[stack + frame.s1_r] = t0
				mem32[stack + frame.s0_r] = p_s0
				mem32[stack + frame.desc_v] = p_desc
				mem32[stack + frame.ex_v] = p_ex

				t0 := sf
				t0 >>= 4
				t0 &= 7
				if t0 == 0 then
					t0 = mem32[ctx + LowerCtx.simd_sz]
				else
					t0 -= 1
				end
				mem32[stack + frame.esz] = t0

				t0 = mem32[ctx + LowerCtx.isa]
				if t0 == ISA_GEN9 then
					dw0 = OP_SEND
					t1 = mem32[stack + frame.esz]
					t1 <<= 21
					dw0 |= t1
					t1 := sf
					t1 &= 0xf
					t1 <<= 24
					dw0 |= t1
					movi @dw1, (1 << 9) | (1 << 29)
					t1 := sf
					t1 &= SND_NOMASK
					if t1 ~= 0 then
						dw1 |= 1 << 2
					end
					t1 := sf
					t1 &= SND_DST_NULL
					if t1 == 0 then
						dw1 |= 1 << 3
						t1 = mem32[stack + frame.dst_r]
						t1 <<= 21
						dw1 |= t1
					end
					movi @dw2, (1 << 16) | (3 << 18) | (4 << 21) | (3 << 25)
					t1 = mem32[stack + frame.s0_r]
					t1 <<= 5
					dw2 |= t1
					t0 = mem32[stack + frame.desc_v]
					t1 := sf
					t1 &= SND_EOT
					if t1 ~= 0 then
						movi @t1, 1 << 31
						t0 |= t1
					end
					mem32[stack + frame.dw3] = t0
				else
					a0 := t0
					a1 := sf
					a1 >>= SND_SW_SH
					a1 &= 7
					if a1 == 0 then
						a1 = SW_SET0
					end
					invoke _swsb_bits
					dw0 = OP_SEND
					res <<= 8
					dw0 |= res
					t0 = mem32[stack + frame.esz]
					t1 = mem32[ctx + LowerCtx.isa]
					if t1 == ISA_XE2 then
						t0 <<= 18
					else
						t0 <<= 16
					end
					dw0 |= t0
					t1 := sf
					t1 &= SND_NOMASK
					if t1 ~= 0 then
						movi @t1, 1 << 31
						dw0 |= t1
					end

					dw1 = 0
					t1 := sf
					t1 &= SND_EOT
					if t1 ~= 0 then
						dw1 |= 1 << 2
					end
					t1 := sf
					t1 &= SND_DST_NULL
					if t1 == 0 then
						dw1 |= 1 << 18
						t1 = mem32[stack + frame.dst_r]
						t1 <<= 24
						dw1 |= t1
					end
					t0 = mem32[stack + frame.desc_v]
					t1 := t0
					t1 >>= 20
					t1 &= 0x1f
					t1 <<= 19
					dw1 |= t1
					t0 = mem32[stack + frame.ex_v]
					t1 := t0
					t1 >>= 11
					t1 &= 0x1fff
					t1 <<= 3
					dw1 |= t1

					dw2 = 1 << 2
					t1 = mem32[stack + frame.s0_r]
					t1 <<= 8
					dw2 |= t1
					t1 := sf
					t1 &= 0xf
					t1 <<= 28
					dw2 |= t1
					t0 = mem32[stack + frame.desc_v]
					t1 := t0
					t1 >>= 25
					t1 &= 0x1f
					t1 <<= 3
					dw2 |= t1
					t1 := t0
					t1 &= 0x7ff
					t1 <<= 17
					dw2 |= t1
					t0 = mem32[stack + frame.ex_v]
					t1 := t0
					t1 >>= 24
					t1 &= 3
					dw2 |= t1

					a3 = 0
					t1 := sf
					t1 &= SND_SRC1_NULL
					if t1 == 0 then
						a3 |= 1 << 2
						t1 = mem32[stack + frame.s1_r]
						t1 <<= 8
						a3 |= t1
					end
					t0 = mem32[stack + frame.desc_v]
					t1 := t0
					t1 >>= 30
					t1 &= 3
					t1 <<= 26
					a3 |= t1
					t1 := t0
					t1 >>= 11
					t1 &= 0x1ff
					t1 <<= 17
					a3 |= t1
					t0 = mem32[stack + frame.ex_v]
					t1 := t0
					t1 >>= 28
					t1 &= 0xf
					t1 <<= 28
					a3 |= t1
					t1 := t0
					t1 >>= 26
					t1 &= 3
					a3 |= t1
					t1 := t0
					t1 >>= 6
					t1 &= 0x1f
					t1 <<= 3
					a3 |= t1
					mem32[stack + frame.dw3] = a3
				end

				a0 := ctx
				a1 := dw0
				a2 := dw1
				a3 := dw2
				a4 = mem32[stack + frame.dw3]
				invoke _emit_raw

				t0 = mem32[ctx + LowerCtx.isa]
				t1 := sf
				t1 &= SND_EOT
				if t0 ~= ISA_GEN9 then
					if t1 == 0 then
						t1 := sf
						t1 &= 0xf
						if t1 ~= SFID_GATEWAY then
							a0 := ctx
							a1 = SYNC_NOP
							t1 := sf
							t1 &= SND_DST_NULL
							if t1 ~= 0 then
								a2 = SW_SRC0
							else
								a2 = SW_DST0
							end
							invoke _emit_sync
						end
					end
				end
			end
			ret
		end

	_emit_branch:
		do
			let p_ctx @ abi.arg0, p_op @ abi.arg1, p_flg @ abi.arg2
			let p_jip @ abi.arg3, p_uip @ abi.arg4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let ctx @ abi.s0, flg @ abi.s1, dw0 @ abi.s2, dw1 @ abi.s3, dw2 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(off: u32, jip_v: u32, uip_v: u32, hw_op: u32), align 16
				ctx := p_ctx
				flg := p_flg
				mem32[stack + frame.jip_v] = p_jip
				mem32[stack + frame.uip_v] = p_uip
				t0 = mem64[ctx + LowerCtx.pos]
				mem32[stack + frame.off] = t0

				t1 := p_op
				t1 <<= 1
				addr.near @a0, _op_tbl
				a0 += t1
				t1 = mem8[a0]
				mem32[stack + frame.hw_op] = t1

				t0 = mem32[ctx + LowerCtx.isa]
				if t0 == ISA_GEN9 then
					dw0 := t1
					t1 = mem32[ctx + LowerCtx.simd_sz]
					t1 <<= 21
					dw0 |= t1
					t1 := flg
					t1 &= 1
					if t1 ~= 0 then
						dw0 |= 1 << 16
					end
					t1 := flg
					t1 &= 2
					if t1 ~= 0 then
						dw0 |= 1 << 20
					end
					t1 := flg
					t1 &= 4
					if t1 ~= 0 then
						movi @t1, 1 << 28
						dw0 |= t1
					end
					dw1 = (3 << 9) | (1 << 11)
					t1 := flg
					t1 &= 8
					if t1 ~= 0 then
						dw2 = mem32[stack + frame.uip_v]
					else
						movi @dw2, 1 << 27
					end
				else
					a0 := t0
					a1 = SW_AUTO
					invoke _swsb_bits
					dw0 = mem32[stack + frame.hw_op]
					res <<= 8
					dw0 |= res
					t0 = mem32[ctx + LowerCtx.simd_sz]
					t1 = mem32[ctx + LowerCtx.isa]
					if t1 == ISA_XE2 then
						t0 <<= 18
					else
						t0 <<= 16
					end
					dw0 |= t0
					t0 := flg
					t0 &= 1
					if t0 ~= 0 then
						if t1 == ISA_XE2 then
							movi @t0, 1 << 26
						else
							movi @t0, 1 << 24
						end
						dw0 |= t0
					end
					t0 := flg
					t0 &= 2
					if t0 ~= 0 then
						movi @t0, 1 << 28
						dw0 |= t0
					end
					dw1 = 1 << 14
					t0 := flg
					t0 &= 4
					if t0 ~= 0 then
						dw1 |= 1 << 1
					end
					t0 := flg
					t0 &= 8
					if t0 ~= 0 then
						dw1 |= 1 << 15
						dw2 = mem32[stack + frame.uip_v]
					else
						dw2 = 0
					end
				end

				a0 := ctx
				a1 := dw0
				a2 := dw1
				a3 := dw2
				a4 = mem32[stack + frame.jip_v]
				invoke _emit_raw
				t0 = 1
				mem32[ctx + LowerCtx.last_was_cf] = t0
				res = mem32[stack + frame.off]
			end
			ret
		end

	_patch_branch:
		do
			let ctx @ abi.arg0, off @ abi.arg1, jip @ abi.arg2, uip @ abi.arg3, bctrl @ abi.arg4
			let t0 @ abi.t0, t1 @ abi.t1
			t0 = mem32[ctx + LowerCtx.err]
			if t0 ~= 0 then
				ret
			end
			t0 = mem64[ctx + LowerCtx.out_buf]
			t0 += off
			mem32[t0 + 8] = uip
			mem32[t0 + 12] = jip
			if bctrl ~= 0 then
				t1 = mem32[ctx + LowerCtx.isa]
				if t1 == ISA_GEN9 then
					t1 = mem32[t0]
					t1 |= 1 << 28
					mem32[t0] = t1
				else
					t1 = mem32[t0 + 4]
					t1 |= 1 << 1
					mem32[t0 + 4] = t1
				end
			end
			ret
		end

	_emit_math:
		do
			let p_ctx @ abi.arg0, p_fc @ abi.arg1, p_dst @ abi.arg2
			let p_s0 @ abi.arg3, p_s1 @ abi.arg4, p_has1 @ abi.arg5
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, unord @ abi.s1, t0 @ abi.t0, t1 @ abi.t1
			frame save abi.s0, abi.s1, abi.lr, align 16
				ctx := p_ctx
				t0 = mem32[ctx + LowerCtx.isa]
				unord = 0
				if t0 == ISA_GEN12 then
					unord = 1
				elseif t0 == ISA_XE then
					unord = 1
				end
				t0 := p_fc
				t0 <<= CTRL_FC_SH
				t0 |= EuOp.MATH
				if p_has1 ~= 0 then
					t0 |= CTRL_HAS_SRC1
				end
				if unord ~= 0 then
					movi @t1, SW_SET0 << CTRL_SW_SH
					t0 |= t1
				end
				a0 := ctx
				a1 := t0
				a2 := p_dst
				a3 := p_s0
				a4 := p_s1
				a5 = 0
				invoke _emit_alu
				if unord ~= 0 then
					a0 := ctx
					a1 = SYNC_NOP
					a2 = SW_DST0
					invoke _emit_sync
				end
			end
			ret
		end

	_emit_mul_u32:
		do
			let p_ctx @ abi.arg0, p_dst @ abi.arg1, p_s0 @ abi.arg2, p_s1 @ abi.arg3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, dst_r @ abi.s1, s0_r @ abi.s2, s1_r @ abi.s3
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
				ctx := p_ctx
				dst_r := p_dst
				s0_r := p_s0
				s1_r := p_s1
				a0 := ctx
				a1 = EuOp.MUL | CTRL_HAS_SRC1
				a2 = GrfMap.SCR_TMP
				a3 := s0_r
				a4 = (DataType.UW << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
				a4 |= s1_r
				a5 = 0
				invoke _emit_alu
				a0 := ctx
				a1 = EuOp.MUL | CTRL_HAS_SRC1
				a2 = GrfMap.SCR_TMP2
				a3 := s0_r
				movi @a4, (2 << OP_SUB_SH) | (DataType.UW << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
				a4 |= s1_r
				a5 = 0
				invoke _emit_alu
				a0 := ctx
				a1 = EuOp.ADD | CTRL_HAS_SRC1
				movi @a2, GrfMap.SCR_TMP | (2 << OP_SUB_SH) | (DataType.UW << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
				a3 := a2
				a4 = GrfMap.SCR_TMP2 | (DataType.UW << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
				a5 = 0
				invoke _emit_alu
				a0 := ctx
				a1 := dst_r
				a2 = GrfMap.SCR_TMP
				invoke _mov_op
			end
			ret
		end

	_emit_udivmod:
		do
			let p_ctx @ abi.arg0, p_q @ abi.arg1, p_r @ abi.arg2, p_n @ abi.arg3, p_den @ abi.arg4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, q_r @ abi.s1, r_r @ abi.s2, n_r @ abi.s3, den @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
				ctx := p_ctx
				q_r := p_q
				r_r := p_r
				n_r := p_n
				den := p_den
				t0 := den
				t0 -= 1
				t1 := den
				t1 &= t0
				if t1 == 0 then
					if q_r == n_r then
						a0 := ctx
						a1 = GrfMap.SCR_TMP3
						a2 := n_r
						invoke _mov_op
						n_r = GrfMap.SCR_TMP3
					end
					t0 = 0
					t1 := den
					while t1 >u 1 do
						t1 >>= 1
						t0 += 1
					end
					a0 := ctx
					a1 = EuOp.SHR | CTRL_HAS_SRC1
					a2 := q_r
					a3 := n_r
					a4 = OP_IMM_UD
					a5 := t0
					invoke _emit_alu
					a0 := ctx
					a1 = EuOp.AND | CTRL_HAS_SRC1
					a2 := r_r
					a3 := n_r
					a4 = OP_IMM_UD
					a5 := den
					a5 -= 1
					invoke _emit_alu
				else
					a0 := ctx
					a1 = GrfMap.SCR_TMP3
					a2 := n_r
					invoke _mov_op
					a0 := ctx
					a1 = GrfMap.SCR_TMP4
					a2 = OP_IMM_UD
					a3 := den
					invoke _mov_imm_op
					a0 := ctx
					a1 = MATH_IDIVQ
					a2 := q_r
					a3 = GrfMap.SCR_TMP3
					a4 = GrfMap.SCR_TMP4
					a5 = 1
					invoke _emit_math
					a0 := ctx
					a1 = MATH_IDIVR
					a2 := r_r
					a3 = GrfMap.SCR_TMP3
					a4 = GrfMap.SCR_TMP4
					a5 = 1
					invoke _emit_math
				end
			end
			ret
		end

	_emit_arg_load:
		do
			let p_ctx @ abi.arg0, p_off @ abi.arg1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, off @ abi.s1
			frame save abi.s0, abi.s1, abi.lr, align 16
				ctx := p_ctx
				off := p_off
				a0 := ctx
				a1 = EuOp.ADD | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
				a2 = GrfMap.SCR_ADDR
				a3 = GrfMap.INLINE | (RGN_SCAL << OP_RGN_SH)
				a4 = OP_IMM_UD
				a5 := off
				invoke _emit_alu
				a0 := ctx
				a1 = EuOp.CMP | (COND_L << CTRL_FC_SH) | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
				movi @a2, OP_NULL_UD
				a3 = GrfMap.SCR_ADDR | (RGN_SCAL << OP_RGN_SH)
				a4 = OP_IMM_UD
				a5 := off
				invoke _emit_alu
				a0 := ctx
				a1 = EuOp.MOV | CTRL_ESZ_SIMD1 | CTRL_NOMASK
				movi @a2, GrfMap.SCR_ADDR | (4 << OP_SUB_SH)
				movi @a3, GrfMap.INLINE | (4 << OP_SUB_SH) | (RGN_SCAL << OP_RGN_SH)
				a4 = 0
				a5 = 0
				invoke _emit_alu
				a0 := ctx
				a1 = EuOp.ADD | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_PRED | CTRL_HAS_SRC1
				movi @a2, GrfMap.SCR_ADDR | (4 << OP_SUB_SH)
				movi @a3, GrfMap.SCR_ADDR | (4 << OP_SUB_SH) | (RGN_SCAL << OP_RGN_SH)
				a4 = OP_IMM_UD
				a5 = 1
				invoke _emit_alu
				a0 := ctx
				a1 = SFID_UGM | SND_SIMD1 | SND_NOMASK | SND_SRC1_NULL
				a2 = GrfMap.SCR_TMP
				a3 = GrfMap.SCR_ADDR
				a4 = 0
				movi @a5, DESC_UGM_LOAD_S1
				invoke _emit_send
			end
			ret
		end

	_emit_a64_addr:
		do
			let p_ctx @ abi.arg0, p_buf @ abi.arg1, p_off @ abi.arg2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, breg @ abi.s1, lo_sub @ abi.s2, off_r @ abi.s3, t0 @ abi.t0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
				ctx := p_ctx
				breg = mem32[ctx + LowerCtx.buf_reg]
				lo_sub := p_buf
				lo_sub <<= 3
				off_r := p_off
				off_r += GrfMap.VREG0

				a0 := ctx
				a1 = EuOp.ADD | CTRL_HAS_SRC1
				a2 = GrfMap.SCR_TMP
				t0 := lo_sub
				t0 <<= OP_SUB_SH
				a3 = RGN_SCAL << OP_RGN_SH
				a3 |= breg
				a3 |= t0
				a4 := off_r
				a5 = 0
				invoke _emit_alu
				a0 := ctx
				a1 = EuOp.CMP | (COND_L << CTRL_FC_SH) | CTRL_HAS_SRC1
				movi @a2, OP_NULL_UD
				a3 = GrfMap.SCR_TMP
				a4 := off_r
				a5 = 0
				invoke _emit_alu
				a0 := ctx
				a1 = GrfMap.SCR_TMP2
				t0 := lo_sub
				t0 += 4
				t0 <<= OP_SUB_SH
				a2 = RGN_SCAL << OP_RGN_SH
				a2 |= breg
				a2 |= t0
				invoke _mov_op
				a0 := ctx
				a1 = EuOp.ADD | CTRL_PRED | CTRL_HAS_SRC1
				a2 = GrfMap.SCR_TMP2
				a3 = GrfMap.SCR_TMP2
				a4 = OP_IMM_UD
				a5 = 1
				invoke _emit_alu
				a0 := ctx
				a1 = GrfMap.SCR_ADDR | (RGN_STR2 << OP_RGN_SH)
				a2 = GrfMap.SCR_TMP
				invoke _mov_op
				a0 := ctx
				movi @a1, GrfMap.SCR_ADDR | (4 << OP_SUB_SH) | (RGN_STR2 << OP_RGN_SH)
				a2 = GrfMap.SCR_TMP2
				invoke _mov_op
			end
			ret
		end

	_emit_prologue:
		do
			let p_ctx @ abi.arg0, p_ir @ abi.arg1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, ir @ abi.s1, k @ abi.s2, n @ abi.s3, t0 @ abi.t0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
				ctx := p_ctx
				ir := p_ir
				t0 = mem32[ctx + LowerCtx.isa]
				if t0 <=u ISA_GEN12 then
					a0 := ctx
					a1 = EuOp.SHL | CTRL_HAS_SRC1
					a2 = GrfMap.LOCAL_ID
					a3 = GrfMap.SUBGRP | (RGN_SCAL << OP_RGN_SH)
					a4 = OP_IMM_UD
					a5 = 3
					invoke _emit_alu
					a0 := ctx
					a1 = GrfMap.SCR_TMP | (DataType.UW << OP_TYPE_SH)
					a2 = OP_IMM_UV
					movi @a3, 0x76543210
					invoke _mov_imm_op
					a0 := ctx
					a1 = EuOp.ADD | CTRL_HAS_SRC1
					a2 = GrfMap.LOCAL_ID
					a3 = GrfMap.LOCAL_ID
					a4 = GrfMap.SCR_TMP | (DataType.UW << OP_TYPE_SH)
					a5 = 0
					invoke _emit_alu

					k = mem32[ir + shir.ShaderIr.local_y]
					n = mem32[ir + shir.ShaderIr.local_z]
					if k <=u 1 then
						if n <=u 1 then
							a0 := ctx
							a1 = GrfMap.LOCAL_ID + 1
							a2 = OP_IMM_UD
							a3 = 0
							invoke _mov_imm_op
							a0 := ctx
							a1 = GrfMap.LOCAL_ID + 2
							a2 = OP_IMM_UD
							a3 = 0
							invoke _mov_imm_op
							goto .done
						end
					end
					t0 = mem32[ir + shir.ShaderIr.local_x]
					if t0 == 0 then
						t0 = 1
					end
					a0 := ctx
					a1 = GrfMap.SCR_TMP
					a2 = GrfMap.LOCAL_ID
					a3 = GrfMap.LOCAL_ID
					a4 := t0
					invoke _emit_udivmod
					if n <=u 1 then
						a0 := ctx
						a1 = GrfMap.LOCAL_ID + 1
						a2 = GrfMap.SCR_TMP
						invoke _mov_op
						a0 := ctx
						a1 = GrfMap.LOCAL_ID + 2
						a2 = OP_IMM_UD
						a3 = 0
						invoke _mov_imm_op
					else
						if k == 0 then
							k = 1
						end
						a0 := ctx
						a1 = GrfMap.LOCAL_ID + 2
						a2 = GrfMap.LOCAL_ID + 1
						a3 = GrfMap.SCR_TMP
						a4 := k
						invoke _emit_udivmod
					end
				else
					k = 0
					while k <u 3 do
						a0 := ctx
						a1 := k
						a1 += GrfMap.LOCAL_ID
						a2 := k
						a2 += 1
						a2 |= DataType.UW << OP_TYPE_SH
						invoke _mov_op
						k += 1
					end
					n = mem32[ir + shir.ShaderIr.num_bufs]
					n &= 0xff
					if n >u MAX_BUFS then
						n = MAX_BUFS
					end
					n <<= 1
					k = 0
					while k <u n do
						a0 := ctx
						a1 := k
						a1 <<= 2
						invoke _emit_arg_load
						a0 := ctx
						a1 = EuOp.MOV | CTRL_ESZ_SIMD1 | CTRL_NOMASK
						t0 := k
						t0 <<= 2 + OP_SUB_SH
						a2 = GrfMap.XE_BUF
						a2 |= t0
						a3 = GrfMap.SCR_TMP | (RGN_SCAL << OP_RGN_SH)
						a4 = 0
						a5 = 0
						invoke _emit_alu
						k += 1
					end
				end
				.done:
			end
			ret
		end

	_emit_barrier:
		do
			let p_ctx @ abi.arg0
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, isa @ abi.s1
			frame save abi.s0, abi.s1, abi.lr, align 16
				ctx := p_ctx
				isa = mem32[ctx + LowerCtx.isa]
				if isa == ISA_GEN9 then
					a0 := ctx
					a1 = SFID_HDC0 | SND_SIMD8 | SND_NOMASK
					a2 = GrfMap.SCR_BAR
					a3 = GrfMap.WG_ID
					a4 = 0
					movi @a5, DESC_HDC0_FENCE_G9
					invoke _emit_send
					a0 := ctx
					a1 = EuOp.MOV | CTRL_ESZ_SIMD8 | CTRL_NOMASK
					a2 = GrfMap.SCR_BAR
					a3 = GrfMap.SCR_BAR
					a4 = 0
					a5 = 0
					invoke _emit_alu
					a0 := ctx
					a1 = EuOp.MOV | CTRL_ESZ_SIMD8 | CTRL_NOMASK
					a2 = GrfMap.SCR_BAR
					a3 = OP_IMM_UD
					a4 = 0
					a5 = 0
					invoke _emit_alu
					a0 := ctx
					a1 = EuOp.AND | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
					movi @a2, GrfMap.SCR_BAR | (8 << OP_SUB_SH)
					movi @a3, GrfMap.WG_ID | (8 << OP_SUB_SH) | (RGN_SCAL << OP_RGN_SH)
					a4 = OP_IMM_UD
					movi @a5, 0x8f000000
					invoke _emit_alu
					a0 := ctx
					a1 = SFID_GATEWAY | SND_SIMD1 | SND_NOMASK | SND_DST_NULL | SND_SRC1_NULL
					a2 = 0
					a3 = GrfMap.SCR_BAR
					a4 = 0
					movi @a5, DESC_GTWY_BARRIER
					invoke _emit_send
					a0 := ctx
					a1 = EuOp.WAIT | CTRL_ESZ_SIMD1 | CTRL_NOMASK
					movi @a2, OP_N0_UD
					movi @a3, OP_N0_UD
					a4 = 0
					a5 = 0
					invoke _emit_alu
				else
					a0 := ctx
					a1 = SYNC_ALLWR
					a2 = SW_NONE
					invoke _emit_sync
					if isa == ISA_GEN12 then
						a0 := ctx
						a1 = SFID_HDC0 | SND_SIMD8 | SND_NOMASK | SND_SRC1_NULL
						a2 = GrfMap.SCR_BAR
						a3 = GrfMap.WG_ID
						a4 = 0
						movi @a5, DESC_HDC0_FENCE_G12
						invoke _emit_send
					else
						a0 := ctx
						a1 = SFID_SLM | SND_SIMD1 | SND_NOMASK | SND_SRC1_NULL
						a2 = GrfMap.SCR_BAR
						a3 = GrfMap.WG_ID
						a4 = 0
						movi @a5, DESC_SLM_FENCE
						invoke _emit_send
					end
					a0 := ctx
					a1 = EuOp.MOV | CTRL_NOMASK
					a2 = GrfMap.SCR_BAR
					a3 = OP_IMM_UD
					a4 = 0
					a5 = 0
					invoke _emit_alu
					if isa == ISA_GEN12 then
						a0 := ctx
						a1 = EuOp.AND | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
						movi @a2, GrfMap.SCR_BAR | (8 << OP_SUB_SH)
						movi @a3, GrfMap.WG_ID | (8 << OP_SUB_SH) | (RGN_SCAL << OP_RGN_SH)
						a4 = OP_IMM_UD
						movi @a5, 0x7f000000
						invoke _emit_alu
					else
						a0 := ctx
						a1 = EuOp.AND | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
						a2 = GrfMap.SCR_TMP
						movi @a3, GrfMap.WG_ID | (8 << OP_SUB_SH) | (RGN_SCAL << OP_RGN_SH)
						a4 = OP_IMM_UD
						movi @a5, 0xff000000
						invoke _emit_alu
						a0 := ctx
						a1 = EuOp.SHR | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
						a2 = GrfMap.SCR_TMP2
						a3 = GrfMap.SCR_TMP | (RGN_SCAL << OP_RGN_SH)
						a4 = OP_IMM_UD
						a5 = 8
						invoke _emit_alu
						a0 := ctx
						a1 = EuOp.OR | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
						movi @a2, GrfMap.SCR_BAR | (8 << OP_SUB_SH)
						a3 = GrfMap.SCR_TMP | (RGN_SCAL << OP_RGN_SH)
						a4 = GrfMap.SCR_TMP2 | (RGN_SCAL << OP_RGN_SH)
						a5 = 0
						invoke _emit_alu
						if isa == ISA_XE2 then
							a0 := ctx
							a1 = EuOp.OR | CTRL_ESZ_SIMD1 | CTRL_NOMASK | CTRL_HAS_SRC1
							movi @a2, GrfMap.SCR_BAR | (8 << OP_SUB_SH)
							movi @a3, GrfMap.SCR_BAR | (8 << OP_SUB_SH) | (RGN_SCAL << OP_RGN_SH)
							a4 = OP_IMM_UD
							a5 = 0x100
							invoke _emit_alu
						end
					end
					a0 := ctx
					a1 = SFID_GATEWAY | SND_SIMD1 | SND_NOMASK | SND_DST_NULL | SND_SRC1_NULL
					a2 = 0
					a3 = GrfMap.SCR_BAR
					a4 = 0
					movi @a5, DESC_GTWY_BARRIER
					invoke _emit_send
					a0 := ctx
					a1 = SYNC_BAR
					a2 = SW_NONE
					invoke _emit_sync
					a0 := ctx
					a1 = SYNC_NOP
					a2 = SW_SRC0
					invoke _emit_sync
				end
			end
			ret
		end

	_emit_cmp_flag:
		do
			let p_ctx @ abi.arg0, p_imm @ abi.arg1, p_s0 @ abi.arg2, p_s1 @ abi.arg3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, align 16
				t0 := p_imm
				t0 &= 0xff
				t1 := p_imm
				t1 >>= 8
				t1 &= 0xff
				if t0 >=u shir.SH_CMP_COUNT then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if t1 >=u shir.SH_CMPTYPE_COUNT then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				addr.near @a4, _cmp_tbl
				a4 += t0
				t0 = mem8[a4]
				if t1 == shir.SH_CMPTYPE_F32 then
					t1 = DataType.F
				elseif t1 == shir.SH_CMPTYPE_S32 then
					t1 = DataType.D
				else
					t1 = DataType.UD
				end
				t0 <<= CTRL_FC_SH
				a1 = EuOp.CMP | CTRL_HAS_SRC1
				a1 |= t0
				t1 <<= OP_TYPE_SH
				a4 := p_s1
				a4 += GrfMap.VREG0
				a4 |= t1
				a3 := p_s0
				a3 += GrfMap.VREG0
				a3 |= t1
				movi @a2, OP_ARF
				a2 |= t1
				a5 = 0
				invoke _emit_alu
				res = 0
				.done:
			end
			ret
		end

	_emit_atomic_fadd_cas:
		do
			let p_ctx @ abi.arg0, p_dst @ abi.arg1, p_val @ abi.arg2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, dst_r @ abi.s1, val_r @ abi.s2, hdr @ abi.s3, t0 @ abi.t0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
				ctx := p_ctx
				dst_r := p_dst
				val_r := p_val
				a0 := ctx
				a1 = SFID_HDC1 | SND_SRC1_NULL
				a2 = GrfMap.SCR_DATA
				a3 = GrfMap.SCR_ADDR
				a4 = 0
				movi @a5, DESC_HDC_A64_LOAD
				invoke _emit_send
				hdr = mem64[ctx + LowerCtx.pos]
				a0 := ctx
				a1 = EuOp.ADD | CTRL_HAS_SRC1
				a2 = GrfMap.SCR_DATA2 | (DataType.F << OP_TYPE_SH)
				a3 = GrfMap.SCR_DATA | (DataType.F << OP_TYPE_SH)
				a4 := val_r
				a4 |= DataType.F << OP_TYPE_SH
				a5 = 0
				invoke _emit_alu
				t0 = mem32[ctx + LowerCtx.isa]
				a0 := ctx
				a1 = SFID_HDC1
				a2 = GrfMap.SCR_TMP | (GrfMap.SCR_DATA << 8)
				a3 = GrfMap.SCR_ADDR
				if t0 == ISA_GEN9 then
					movi @a4, DESC_HDC_CAS_G9
					a5 = 0
				else
					movi @a4, DESC_HDC_CAS_G12
					a5 = 2 << 6
				end
				invoke _emit_send_ex
				a0 := ctx
				a1 = EuOp.CMP | (COND_NZ << CTRL_FC_SH) | CTRL_HAS_SRC1
				movi @a2, OP_NULL_UD
				a3 = GrfMap.SCR_TMP
				a4 = GrfMap.SCR_DATA
				a5 = 0
				invoke _emit_alu
				a0 := ctx
				a1 = GrfMap.SCR_DATA
				a2 = GrfMap.SCR_TMP
				invoke _mov_op
				t0 = mem64[ctx + LowerCtx.pos]
				a0 := ctx
				a1 = EuOp.WHILE
				a2 = 1
				a3 := hdr
				a3 -= t0
				a4 = 0
				invoke _emit_branch
				a0 := ctx
				a1 := dst_r
				a2 = GrfMap.SCR_TMP
				invoke _mov_op
			end
			ret
		end

	_emit_pack_unorm4x8:
		do
			let p_ctx @ abi.arg0, p_dst @ abi.arg1, p_s0 @ abi.arg2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, dst_r @ abi.s1, s0_r @ abi.s2, k @ abi.s3
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
				ctx := p_ctx
				dst_r := p_dst
				s0_r := p_s0
				k = 0
				while k <u 4 do
					a0 := ctx
					a1 = EuOp.MOV | CTRL_SAT
					a2 = GrfMap.SCR_TMP2 | (DataType.F << OP_TYPE_SH)
					a3 := s0_r
					a3 += k
					a3 |= DataType.F << OP_TYPE_SH
					a4 = 0
					a5 = 0
					invoke _emit_alu
					a0 := ctx
					a1 = EuOp.MUL | CTRL_HAS_SRC1
					a2 = GrfMap.SCR_TMP2 | (DataType.F << OP_TYPE_SH)
					a3 = GrfMap.SCR_TMP2 | (DataType.F << OP_TYPE_SH)
					a4 = OP_IMM_F
					movi @a5, F32_255
					invoke _emit_alu
					a0 := ctx
					a1 = EuOp.ADD | CTRL_HAS_SRC1
					a2 = GrfMap.SCR_TMP2 | (DataType.F << OP_TYPE_SH)
					a3 = GrfMap.SCR_TMP2 | (DataType.F << OP_TYPE_SH)
					a4 = OP_IMM_F
					movi @a5, F32_HALF
					invoke _emit_alu
					a0 := ctx
					a1 = GrfMap.SCR_TMP2
					a2 = GrfMap.SCR_TMP2 | (DataType.F << OP_TYPE_SH)
					invoke _mov_op
					if k == 0 then
						a0 := ctx
						a1 = GrfMap.SCR_TMP
						a2 = GrfMap.SCR_TMP2
						invoke _mov_op
					else
						a0 := ctx
						a1 = EuOp.SHL | CTRL_HAS_SRC1
						a2 = GrfMap.SCR_TMP2
						a3 = GrfMap.SCR_TMP2
						a4 = OP_IMM_UD
						a5 := k
						a5 <<= 3
						invoke _emit_alu
						a0 := ctx
						a1 = EuOp.OR | CTRL_HAS_SRC1
						a2 = GrfMap.SCR_TMP
						a3 = GrfMap.SCR_TMP
						a4 = GrfMap.SCR_TMP2
						a5 = 0
						invoke _emit_alu
					end
					k += 1
				end
				a0 := ctx
				a1 := dst_r
				a2 = GrfMap.SCR_TMP
				invoke _mov_op
			end
			ret
		end

	lower:
		do
			let a4 @ abi.arg4
			a4 = ISA_XE
			tail_invoke lower_isa
		end

	lower_isa:
		do
			let p_ir @ abi.arg0, p_out @ abi.arg1, p_cap @ abi.arg2, p_art @ abi.arg3, p_isa @ abi.arg4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let ctx @ abi.s0, ops_p @ abi.s1, idx @ abi.s2, count @ abi.s3, ir @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(lctx: LowerCtx, cf_stk: CfEntry[16], art_p: u64, cur_op: u32, cur_dst: u32, cur_s0: u32, cur_s1: u32, cur_imm: u32), align 16
				if p_ir == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if p_out == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if p_art == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if p_isa >u ISA_XE2 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if p_cap <u CODE_ALIGN then
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				ir := p_ir
				mem64[stack + frame.art_p] = p_art
				ops_p = mem64[ir + shir.ShaderIr.ops]
				count = mem64[ir + shir.ShaderIr.count]
				t1 = mem64[ir + shir.ShaderIr.cap]
				if ops_p == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if count >u t1 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				addr_stack @ctx, frame.lctx
				mem64[ctx + LowerCtx.out_buf] = p_out
				mem64[ctx + LowerCtx.out_cap] = p_cap
				t0 = 0
				mem64[ctx + LowerCtx.pos] = t0
				addr_stack @t1, frame.cf_stk
				mem64[ctx + LowerCtx.cf_base] = t1
				mem32[ctx + LowerCtx.isa] = p_isa
				if p_isa == ISA_XE2 then
					t1 = ExecSize.SIMD16
					mem32[ctx + LowerCtx.simd_sz] = t1
					t1 = 16
					mem32[ctx + LowerCtx.simd_w] = t1
				else
					t1 = ExecSize.SIMD8
					mem32[ctx + LowerCtx.simd_sz] = t1
					t1 = 8
					mem32[ctx + LowerCtx.simd_w] = t1
				end
				if p_isa <=u ISA_GEN12 then
					t1 = GrfMap.CURBE_BUF
				else
					t1 = GrfMap.XE_BUF
				end
				mem32[ctx + LowerCtx.buf_reg] = t1
				mem32[ctx + LowerCtx.cf_sp] = t0
				mem32[ctx + LowerCtx.max_cf] = t0
				mem32[ctx + LowerCtx.uses_barrier] = t0
				mem32[ctx + LowerCtx.has_eot] = t0
				mem32[ctx + LowerCtx.shared_bytes] = t0
				mem32[ctx + LowerCtx.uses_shared] = t0
				mem32[ctx + LowerCtx.last_was_cf] = t0
				mem32[ctx + LowerCtx.err] = t0

				a0 := ctx
				a1 := ir
				invoke _emit_prologue

				// Main IR lowering loop across all 83 ShaderIr ops (0..82)
				idx = 0
				while idx <u count do
					t0 = mem32[ctx + LowerCtx.err]
					if t0 ~= 0 then
						res = gt.GPU_ERR_OVERFLOW
						goto .done
					end
					t0 := idx
					t0 <<= 3
					t0 += ops_p
					a0 = mem8[t0 + shir.ShaderIrOp.op]
					a1 = mem8[t0 + shir.ShaderIrOp.dst]
					a2 = mem8[t0 + shir.ShaderIrOp.src0]
					a3 = mem8[t0 + shir.ShaderIrOp.src1]
					a4 = mem32[t0 + shir.ShaderIrOp.imm32]
					mem32[stack + frame.cur_op] = a0
					mem32[stack + frame.cur_dst] = a1
					mem32[stack + frame.cur_s0] = a2
					mem32[stack + frame.cur_s1] = a3
					mem32[stack + frame.cur_imm] = a4

					match a0
						when shir.SH_OP_END then
							a0 := ctx
							invoke _emit_eot
							t0 = 1
							mem32[ctx + LowerCtx.has_eot] = t0

						when shir.SH_OP_MOV_IMM then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 += GrfMap.VREG0
							a2 = OP_IMM_UD
							a3 = mem32[stack + frame.cur_imm]
							invoke _mov_imm_op

						when shir.SH_OP_MOV_REG then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 += GrfMap.VREG0
							a2 += GrfMap.VREG0
							invoke _mov_op

						when shir.SH_OP_MOV_UNIFORM then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_UNIFS then
								goto .err_inv
							end
							t0 = mem32[ctx + LowerCtx.isa]
							if t0 <=u ISA_GEN12 then
								t1 := a2
								t1 >>= 3
								t1 += 2
								t0 := a2
								t0 &= 7
								t0 <<= 2 + OP_SUB_SH
								a0 := ctx
								a1 += GrfMap.VREG0
								a2 = RGN_SCAL << OP_RGN_SH
								a2 |= t1
								a2 |= t0
								invoke _mov_op
							else
								a0 := ctx
								a1 := a2
								a1 <<= 2
								a1 += 32
								invoke _emit_arg_load
								a0 := ctx
								a1 = mem32[stack + frame.cur_dst]
								a1 += GrfMap.VREG0
								a2 = GrfMap.SCR_TMP | (RGN_SCAL << OP_RGN_SH)
								invoke _mov_op
							end

						when shir.SH_OP_MOV_SYS then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u shir.SH_SYS_COUNT then
								goto .err_inv
							end
							if a2 <=u shir.SH_SYS_LOCAL_ID_Z then
								a0 := ctx
								a1 += GrfMap.VREG0
								a2 += GrfMap.LOCAL_ID
								invoke _mov_op
							elseif a2 <=u shir.SH_SYS_WG_ID_Z then
								if a2 == shir.SH_SYS_WG_ID_X then
									movi @t0, 4 << OP_SUB_SH
								elseif a2 == shir.SH_SYS_WG_ID_Y then
									movi @t0, 24 << OP_SUB_SH
								else
									movi @t0, 28 << OP_SUB_SH
								end
								a0 := ctx
								a1 += GrfMap.VREG0
								a2 = GrfMap.WG_ID | (RGN_SCAL << OP_RGN_SH)
								a2 |= t0
								invoke _mov_op
							elseif a2 <=u shir.SH_SYS_GLOBAL_ID_Z then
								if a2 == shir.SH_SYS_GLOBAL_ID_X then
									movi @t0, 4 << OP_SUB_SH
									t1 = mem32[ir + shir.ShaderIr.local_x]
								elseif a2 == shir.SH_SYS_GLOBAL_ID_Y then
									movi @t0, 24 << OP_SUB_SH
									t1 = mem32[ir + shir.ShaderIr.local_y]
								else
									movi @t0, 28 << OP_SUB_SH
									t1 = mem32[ir + shir.ShaderIr.local_z]
								end
								if t1 == 0 then
									t1 = 1
								end
								mem32[stack + frame.cur_imm] = t1
								a0 := ctx
								a1 = GrfMap.SCR_TMP3
								a2 = GrfMap.WG_ID | (RGN_SCAL << OP_RGN_SH)
								a2 |= t0
								invoke _mov_op
								a0 := ctx
								a1 = GrfMap.SCR_TMP4
								a2 = OP_IMM_UD
								a3 = mem32[stack + frame.cur_imm]
								invoke _mov_imm_op
								a0 := ctx
								a1 = GrfMap.SCR_TMP3
								a2 = GrfMap.SCR_TMP3
								a3 = GrfMap.SCR_TMP4
								invoke _emit_mul_u32
								a0 := ctx
								a1 = EuOp.ADD | CTRL_HAS_SRC1
								a2 = mem32[stack + frame.cur_dst]
								a2 += GrfMap.VREG0
								a3 = GrfMap.SCR_TMP3
								a4 = mem32[stack + frame.cur_s0]
								a4 -= shir.SH_SYS_GLOBAL_ID_X
								a4 += GrfMap.LOCAL_ID
								a5 = 0
								invoke _emit_alu
							else
								t1 := a2
								t1 -= shir.SH_SYS_IN_POS_X
								t0 := t1
								t0 >>= 3
								t0 += GrfMap.STAGE_IN
								t1 &= 7
								t1 <<= 2 + OP_SUB_SH
								a0 := ctx
								a1 += GrfMap.VREG0
								a2 = RGN_SCAL << OP_RGN_SH
								a2 |= t0
								a2 |= t1
								invoke _mov_op
							end

						when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							t1 = 0
							a5 = 0
							match a0
								when shir.SH_OP_ADD_U32 then
									t0 = EuOp.ADD
								when shir.SH_OP_SUB_U32 then
									t0 = EuOp.ADD
									a5 = OP_NEG
								when shir.SH_OP_AND_U32 then
									t0 = EuOp.AND
								when shir.SH_OP_OR_U32 then
									t0 = EuOp.OR
								when shir.SH_OP_XOR_U32 then
									t0 = EuOp.XOR
								when shir.SH_OP_FADD then
									t0 = EuOp.ADD
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_FSUB then
									t0 = EuOp.ADD
									t1 = DataType.F << OP_TYPE_SH
									a5 = OP_NEG
								when shir.SH_OP_FMUL then
									t0 = EuOp.MUL
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_FMIN then
									t0 = EuOp.SEL | (COND_L << CTRL_FC_SH)
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_FMAX then
									t0 = EuOp.SEL | (COND_GE << CTRL_FC_SH)
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_MIN_U32 then
									t0 = EuOp.SEL | (COND_L << CTRL_FC_SH)
								when shir.SH_OP_MAX_U32 then
									t0 = EuOp.SEL | (COND_GE << CTRL_FC_SH)
								when shir.SH_OP_MIN_S32 then
									t0 = EuOp.SEL | (COND_L << CTRL_FC_SH)
									t1 = DataType.D << OP_TYPE_SH
								when shir.SH_OP_MAX_S32 then
									t0 = EuOp.SEL | (COND_GE << CTRL_FC_SH)
									t1 = DataType.D << OP_TYPE_SH
							end
							a0 := ctx
							a4 := a3
							a4 += GrfMap.VREG0
							a4 |= t1
							a4 |= a5
							a3 := a2
							a3 += GrfMap.VREG0
							a3 |= t1
							a2 := a1
							a2 += GrfMap.VREG0
							a2 |= t1
							a1 := t0
							a1 |= CTRL_HAS_SRC1
							a5 = 0
							invoke _emit_alu

						when shir.SH_OP_MUL_U32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 += GrfMap.VREG0
							a2 += GrfMap.VREG0
							a3 += GrfMap.VREG0
							invoke _emit_mul_u32

						when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM, shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM, shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							t1 = 0
							a5 = mem32[stack + frame.cur_imm]
							a3 = 0
							match a0
								when shir.SH_OP_SHL_U32_IMM then
									t0 = EuOp.SHL
									a5 &= 31
								when shir.SH_OP_SHR_U32_IMM then
									t0 = EuOp.SHR
									a5 &= 31
								when shir.SH_OP_SHR_S32_IMM then
									t0 = EuOp.ASR
									t1 = DataType.D << OP_TYPE_SH
									a5 &= 31
								when shir.SH_OP_ADD_U32_IMM then
									t0 = EuOp.ADD
								when shir.SH_OP_AND_U32_IMM then
									t0 = EuOp.AND
								when shir.SH_OP_OR_U32_IMM then
									t0 = EuOp.OR
								when shir.SH_OP_FADD_IMM then
									t0 = EuOp.ADD
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_FSUB_IMM then
									t0 = EuOp.ADD
									t1 = DataType.F << OP_TYPE_SH
									movi @a4, 0x80000000
									a5 ^= a4
								when shir.SH_OP_FMUL_IMM then
									t0 = EuOp.MUL
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_FMIN_IMM then
									t0 = EuOp.SEL | (COND_L << CTRL_FC_SH)
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_FMAX_IMM then
									t0 = EuOp.SEL | (COND_GE << CTRL_FC_SH)
									t1 = DataType.F << OP_TYPE_SH
								when shir.SH_OP_FRSUB_IMM then
									t0 = EuOp.ADD
									t1 = DataType.F << OP_TYPE_SH
									a3 = OP_NEG
							end
							a0 := ctx
							a2 += GrfMap.VREG0
							a3 |= a2
							a3 |= t1
							a2 := a1
							a2 += GrfMap.VREG0
							a2 |= t1
							a1 := t0
							a1 |= CTRL_HAS_SRC1
							a4 = OP_IMM_UD
							a4 |= t1
							invoke _emit_alu

						when shir.SH_OP_FNEG, shir.SH_OP_FABS, shir.SH_OP_FSAT, shir.SH_OP_FFLOOR, shir.SH_OP_FFRACT, shir.SH_OP_U32_TO_F32, shir.SH_OP_F32_TO_U32, shir.SH_OP_S32_TO_F32, shir.SH_OP_F32_TO_S32, shir.SH_OP_F16_LO_TO_F32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							t0 = EuOp.MOV
							t1 = DataType.F << OP_TYPE_SH
							a4 = DataType.F << OP_TYPE_SH
							match a0
								when shir.SH_OP_FNEG then
									a4 |= OP_NEG
								when shir.SH_OP_FABS then
									a4 |= OP_ABS
								when shir.SH_OP_FSAT then
									t0 |= CTRL_SAT
								when shir.SH_OP_FFLOOR then
									t0 = EuOp.RNDD
								when shir.SH_OP_FFRACT then
									t0 = EuOp.FRC
								when shir.SH_OP_U32_TO_F32 then
									a4 = 0
								when shir.SH_OP_F32_TO_U32 then
									t1 = 0
								when shir.SH_OP_S32_TO_F32 then
									a4 = DataType.D << OP_TYPE_SH
								when shir.SH_OP_F32_TO_S32 then
									t1 = DataType.D << OP_TYPE_SH
								when shir.SH_OP_F16_LO_TO_F32 then
									a4 = (DataType.HF << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
							end
							a0 := ctx
							a3 := a2
							a3 += GrfMap.VREG0
							a3 |= a4
							a2 := a1
							a2 += GrfMap.VREG0
							a2 |= t1
							a1 := t0
							a4 = 0
							a5 = 0
							invoke _emit_alu

						when shir.SH_OP_F16_HI_TO_F32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.SHR | CTRL_HAS_SRC1
							a3 := a2
							a3 += GrfMap.VREG0
							a2 = GrfMap.SCR_TMP
							a4 = OP_IMM_UD
							a5 = 16
							invoke _emit_alu
							a0 := ctx
							a1 = mem32[stack + frame.cur_dst]
							a1 += GrfMap.VREG0
							a1 |= DataType.F << OP_TYPE_SH
							a2 = GrfMap.SCR_TMP | (DataType.HF << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
							invoke _mov_op

						when shir.SH_OP_FRCP, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							match a0
								when shir.SH_OP_FRCP then
									t0 = MATH_INV
								when shir.SH_OP_FRSQ then
									t0 = MATH_RSQ
								when shir.SH_OP_FSQRT then
									t0 = MATH_SQRT
								when shir.SH_OP_FSIN then
									t0 = MATH_SIN
								when shir.SH_OP_FCOS then
									t0 = MATH_COS
								when shir.SH_OP_FEXP2 then
									t0 = MATH_EXP
								when shir.SH_OP_FLOG2 then
									t0 = MATH_LOG
							end
							a0 := ctx
							a3 := a2
							a3 += GrfMap.VREG0
							a3 |= DataType.F << OP_TYPE_SH
							a2 := a1
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							a1 := t0
							a4 = 0
							a5 = 0
							invoke _emit_math

						when shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.MUL | CTRL_HAS_SRC1
							a3 := a2
							a3 += GrfMap.VREG0
							a3 |= DataType.F << OP_TYPE_SH
							a2 = GrfMap.SCR_TMP | (DataType.F << OP_TYPE_SH)
							a4 = OP_IMM_F
							movi @a5, F32_TWO_PI
							invoke _emit_alu
							a0 := ctx
							t0 = mem32[stack + frame.cur_op]
							if t0 == shir.SH_OP_FSIN_TURN then
								a1 = MATH_SIN
							else
								a1 = MATH_COS
							end
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							a3 = GrfMap.SCR_TMP | (DataType.F << OP_TYPE_SH)
							a4 = 0
							a5 = 0
							invoke _emit_math

						when shir.SH_OP_FMA, shir.SH_OP_FNMA then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							if a4 >=u MAX_VREG then
								goto .err_inv
							end
							t0 = EuOp.MAD
							if a0 == shir.SH_OP_FNMA then
								t0 |= 0x100
							end
							a0 := ctx
							a5 := a3
							a5 += GrfMap.VREG0
							a3 := a4
							a3 += GrfMap.VREG0
							a4 := a2
							a4 += GrfMap.VREG0
							a2 := a1
							a2 += GrfMap.VREG0
							a1 := t0
							invoke _emit_3src

						when shir.SH_OP_FMAMK, shir.SH_OP_FMAAK then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 = GrfMap.SCR_TMP | (DataType.F << OP_TYPE_SH)
							a2 = OP_IMM_F
							a3 = mem32[stack + frame.cur_imm]
							invoke _mov_imm_op
							a0 := ctx
							a1 = EuOp.MAD
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a4 = mem32[stack + frame.cur_s0]
							a4 += GrfMap.VREG0
							t0 = mem32[stack + frame.cur_op]
							t1 = mem32[stack + frame.cur_s1]
							t1 += GrfMap.VREG0
							if t0 == shir.SH_OP_FMAMK then
								a3 := t1
								a5 = GrfMap.SCR_TMP
							else
								a3 = GrfMap.SCR_TMP
								a5 := t1
							end
							invoke _emit_3src

						when shir.SH_OP_SELECT then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							if a4 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.CMP | (COND_NZ << CTRL_FC_SH) | CTRL_HAS_SRC1
							a3 := a2
							a3 += GrfMap.VREG0
							movi @a2, OP_NULL_UD
							a4 = OP_IMM_UD
							a5 = 0
							invoke _emit_alu
							a0 := ctx
							a1 = EuOp.SEL | CTRL_PRED | CTRL_HAS_SRC1
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a3 = mem32[stack + frame.cur_s1]
							a3 += GrfMap.VREG0
							a4 = mem32[stack + frame.cur_imm]
							a4 += GrfMap.VREG0
							a5 = 0
							invoke _emit_alu

						when shir.SH_OP_CMP then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 := a4
							invoke _emit_cmp_flag
							if res ~= 0 then
								goto .err_inv
							end
							a0 := ctx
							a1 = mem32[stack + frame.cur_dst]
							a1 += GrfMap.VREG0
							a2 = OP_IMM_UD
							a3 = 0
							invoke _mov_imm_op
							a0 := ctx
							a1 = EuOp.MOV | CTRL_PRED
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a3 = OP_IMM_UD
							a4 = 0
							a5 = 1
							invoke _emit_alu

						when shir.SH_OP_PACK_F16 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 = GrfMap.SCR_TMP | (DataType.HF << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							invoke _mov_op
							a0 := ctx
							a1 = GrfMap.SCR_TMP2 | (DataType.HF << OP_TYPE_SH) | (RGN_STR2 << OP_RGN_SH)
							a2 = mem32[stack + frame.cur_s1]
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							invoke _mov_op
							a0 := ctx
							a1 = EuOp.AND | CTRL_HAS_SRC1
							a2 = GrfMap.SCR_TMP
							a3 = GrfMap.SCR_TMP
							a4 = OP_IMM_UD
							movi @a5, 0xffff
							invoke _emit_alu
							a0 := ctx
							a1 = EuOp.SHL | CTRL_HAS_SRC1
							a2 = GrfMap.SCR_TMP2
							a3 = GrfMap.SCR_TMP2
							a4 = OP_IMM_UD
							a5 = 16
							invoke _emit_alu
							a0 := ctx
							a1 = EuOp.OR | CTRL_HAS_SRC1
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a3 = GrfMap.SCR_TMP
							a4 = GrfMap.SCR_TMP2
							a5 = 0
							invoke _emit_alu

						when shir.SH_OP_BFE_U32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.SHR | CTRL_HAS_SRC1
							a3 := a2
							a3 += GrfMap.VREG0
							a2 = GrfMap.SCR_TMP
							a4 = OP_IMM_UD
							a5 = mem32[stack + frame.cur_imm]
							a5 &= 31
							invoke _emit_alu
							a0 := ctx
							a1 = EuOp.AND | CTRL_HAS_SRC1
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a3 = GrfMap.SCR_TMP
							a4 = OP_IMM_UD
							t0 = mem32[stack + frame.cur_imm]
							t0 >>= 8
							t0 &= 31
							a5 = 1
							while t0 >u 0 do
								a5 <<= 1
								t0 -= 1
							end
							a5 -= 1
							invoke _emit_alu

						when shir.SH_OP_UNPACK_UNORM4X8_F32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.SHR | CTRL_HAS_SRC1
							a3 := a2
							a3 += GrfMap.VREG0
							a2 = GrfMap.SCR_TMP
							a4 = OP_IMM_UD
							a5 = mem32[stack + frame.cur_imm]
							a5 &= 3
							a5 <<= 3
							invoke _emit_alu
							a0 := ctx
							a1 = EuOp.AND | CTRL_HAS_SRC1
							a2 = GrfMap.SCR_TMP
							a3 = GrfMap.SCR_TMP
							a4 = OP_IMM_UD
							a5 = 0xff
							invoke _emit_alu
							a0 := ctx
							a1 = GrfMap.SCR_TMP | (DataType.F << OP_TYPE_SH)
							a2 = GrfMap.SCR_TMP
							invoke _mov_op
							a0 := ctx
							a1 = EuOp.MUL | CTRL_HAS_SRC1
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							a3 = GrfMap.SCR_TMP | (DataType.F << OP_TYPE_SH)
							a4 = OP_IMM_F
							movi @a5, F32_INV_255
							invoke _emit_alu

						when shir.SH_OP_PACK_UNORM4X8_F32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							t0 := a2
							t0 += 3
							if t0 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 += GrfMap.VREG0
							a2 += GrfMap.VREG0
							invoke _emit_pack_unorm4x8

						when shir.SH_OP_DDX, shir.SH_OP_DDY then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							t1 := a2
							t1 += GrfMap.VREG0
							if a0 == shir.SH_OP_DDX then
								movi @a3, (RGN_SCAL << OP_RGN_SH) | (4 << OP_SUB_SH) | OP_RGN_DDX
							else
								movi @a3, (RGN_SCAL << OP_RGN_SH) | (8 << OP_SUB_SH) | OP_RGN_DDY
							end
							a3 |= t1
							a0 := ctx
							a1 = EuOp.MOV | CTRL_NOMASK
							a2 = GrfMap.SCR_TMP
							a4 = 0
							a5 = 0
							invoke _emit_alu
							t1 = mem32[stack + frame.cur_s0]
							t1 += GrfMap.VREG0
							t0 = mem32[stack + frame.cur_op]
							if t0 == shir.SH_OP_DDX then
								movi @a3, (RGN_SCAL << OP_RGN_SH) | OP_RGN_DDX
							else
								movi @a3, (RGN_SCAL << OP_RGN_SH) | OP_RGN_DDY
							end
							a3 |= t1
							a0 := ctx
							a1 = EuOp.MOV | CTRL_NOMASK
							a2 = GrfMap.SCR_TMP2
							a4 = 0
							a5 = 0
							invoke _emit_alu
							a0 := ctx
							a1 = EuOp.ADD | CTRL_HAS_SRC1
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							a3 = GrfMap.SCR_TMP | (DataType.F << OP_TYPE_SH)
							a4 = GrfMap.SCR_TMP2 | (DataType.F << OP_TYPE_SH) | OP_NEG
							a5 = 0
							invoke _emit_alu

						when shir.SH_OP_LOAD_U32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_BUFS then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 := a2
							a2 := a3
							invoke _emit_a64_addr
							t0 = mem32[ctx + LowerCtx.isa]
							a0 := ctx
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a3 = GrfMap.SCR_ADDR
							a4 = 0
							if t0 <=u ISA_GEN12 then
								a1 = SFID_HDC1 | SND_SRC1_NULL
								movi @a5, DESC_HDC_A64_LOAD
							else
								a1 = SFID_UGM | SND_SRC1_NULL
								movi @a5, DESC_UGM_LOAD_D32
							end
							invoke _emit_send

						when shir.SH_OP_STORE_U32 then
							if a1 >=u MAX_BUFS then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							invoke _emit_a64_addr
							a0 := ctx
							a1 = GrfMap.SCR_DATA
							a2 = mem32[stack + frame.cur_s1]
							a2 += GrfMap.VREG0
							invoke _mov_op
							t0 = mem32[ctx + LowerCtx.isa]
							a0 := ctx
							a2 = GrfMap.SCR_DATA << 8
							a3 = GrfMap.SCR_ADDR
							if t0 == ISA_GEN9 then
								a1 = SFID_HDC1 | SND_DST_NULL | SND_SRC1_NULL
								movi @a4, DESC_HDC_A64_ST_G9
								a5 = 0
							elseif t0 == ISA_GEN12 then
								a1 = SFID_HDC1 | SND_DST_NULL
								movi @a4, DESC_HDC_A64_ST_G12
								a5 = 1 << 6
							else
								a1 = SFID_UGM | SND_DST_NULL
								movi @a4, DESC_UGM_STORE_D32
								a5 = 1 << 6
							end
							invoke _emit_send_ex

						when shir.SH_OP_LOAD_SHARED_U32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							t0 = 1
							mem32[ctx + LowerCtx.uses_shared] = t0
							a0 := ctx
							a1 = GrfMap.SCR_ADDR + 1
							a2 += GrfMap.VREG0
							invoke _mov_op
							t0 = mem32[ctx + LowerCtx.isa]
							a0 := ctx
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a3 = GrfMap.SCR_ADDR + 1
							a4 = 0
							if t0 <=u ISA_GEN12 then
								a1 = SFID_HDC1 | SND_SRC1_NULL
								movi @a5, DESC_HDC_SLM_LOAD
							else
								a1 = SFID_SLM | SND_SRC1_NULL
								movi @a5, DESC_SLM_LOAD_D32
							end
							invoke _emit_send

						when shir.SH_OP_STORE_SHARED_U32 then
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							t0 = 1
							mem32[ctx + LowerCtx.uses_shared] = t0
							a0 := ctx
							a1 = GrfMap.SCR_ADDR + 1
							a2 += GrfMap.VREG0
							invoke _mov_op
							a0 := ctx
							a1 = GrfMap.SCR_DATA
							a2 = mem32[stack + frame.cur_s1]
							a2 += GrfMap.VREG0
							invoke _mov_op
							t0 = mem32[ctx + LowerCtx.isa]
							a0 := ctx
							a2 = GrfMap.SCR_DATA << 8
							a3 = GrfMap.SCR_ADDR + 1
							if t0 == ISA_GEN9 then
								a1 = SFID_HDC1 | SND_DST_NULL | SND_SRC1_NULL
								movi @a4, DESC_HDC_SLM_ST_G9
								a5 = 0
							elseif t0 == ISA_GEN12 then
								a1 = SFID_HDC1 | SND_DST_NULL
								movi @a4, DESC_HDC_SLM_ST_G12
								a5 = 1 << 6
							else
								a1 = SFID_SLM | SND_DST_NULL
								movi @a4, DESC_SLM_STORE_D32
								a5 = 1 << 6
							end
							invoke _emit_send_ex

						when shir.SH_OP_SHARED_BYTES then
							movi @t0, shir.SH_MAX_SHARED_BYTES
							if a4 >u t0 then
								goto .err_inv
							end
							mem32[ctx + LowerCtx.shared_bytes] = a4
							t0 = 1
							mem32[ctx + LowerCtx.uses_shared] = t0

						when shir.SH_OP_BARRIER then
							t0 = 1
							mem32[ctx + LowerCtx.uses_barrier] = t0
							a0 := ctx
							invoke _emit_barrier

						when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_ADD_F32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							if a4 >=u MAX_BUFS then
								goto .err_inv
							end
							a0 := ctx
							a1 := a4
							invoke _emit_a64_addr
							t0 = mem32[ctx + LowerCtx.isa]
							t1 = mem32[stack + frame.cur_op]
							if t1 == shir.SH_OP_ATOMIC_ADD_F32 then
								if t0 <=u ISA_GEN12 then
									a0 := ctx
									a1 = mem32[stack + frame.cur_dst]
									a1 += GrfMap.VREG0
									a2 = mem32[stack + frame.cur_s1]
									a2 += GrfMap.VREG0
									invoke _emit_atomic_fadd_cas
									goto .next_op
								end
							end
							a0 := ctx
							a1 = GrfMap.SCR_DATA
							a2 = mem32[stack + frame.cur_s1]
							a2 += GrfMap.VREG0
							invoke _mov_op
							t0 = mem32[ctx + LowerCtx.isa]
							t1 = mem32[stack + frame.cur_op]
							a0 := ctx
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a5 = GrfMap.SCR_DATA << 8
							a2 |= a5
							a3 = GrfMap.SCR_ADDR
							if t0 == ISA_GEN9 then
								a1 = SFID_HDC1 | SND_SRC1_NULL
								movi @a4, DESC_HDC_ADD_G9
								a5 = 0
							elseif t0 == ISA_GEN12 then
								a1 = SFID_HDC1
								movi @a4, DESC_HDC_ADD_G12
								a5 = 1 << 6
							else
								a1 = SFID_UGM
								if t1 == shir.SH_OP_ATOMIC_ADD_F32 then
									movi @a4, DESC_UGM_ATOM_FADD
								else
									movi @a4, DESC_UGM_ATOM_ADD
								end
								a5 = 1 << 6
							end
							invoke _emit_send_ex

						when shir.SH_OP_ATOMIC_CAS_U32 then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							t0 := a4
							t0 >>= 8
							t0 &= 0xff
							t1 := a4
							t1 &= 0xff
							if t0 >=u MAX_BUFS then
								goto .err_inv
							end
							if t1 >=u MAX_VREG then
								goto .err_inv
							end
							a0 := ctx
							a1 := t0
							invoke _emit_a64_addr
							a0 := ctx
							a1 = GrfMap.SCR_DATA
							a2 = mem32[stack + frame.cur_s1]
							a2 += GrfMap.VREG0
							invoke _mov_op
							a0 := ctx
							a1 = GrfMap.SCR_DATA2
							a2 = mem32[stack + frame.cur_imm]
							a2 &= 0xff
							a2 += GrfMap.VREG0
							invoke _mov_op
							t0 = mem32[ctx + LowerCtx.isa]
							a0 := ctx
							a2 = mem32[stack + frame.cur_dst]
							a2 += GrfMap.VREG0
							a5 = GrfMap.SCR_DATA << 8
							a2 |= a5
							a3 = GrfMap.SCR_ADDR
							if t0 == ISA_GEN9 then
								a1 = SFID_HDC1 | SND_SRC1_NULL
								movi @a4, DESC_HDC_CAS_G9
								a5 = 0
							elseif t0 == ISA_GEN12 then
								a1 = SFID_HDC1
								movi @a4, DESC_HDC_CAS_G12
								a5 = 2 << 6
							else
								a1 = SFID_UGM
								movi @a4, DESC_UGM_ATOM_CAS
								a5 = 2 << 6
							end
							invoke _emit_send_ex

						when shir.SH_OP_BARY_F then
							if a1 >=u MAX_VREG then
								goto .err_inv
							end
							t1 := a2
							t1 &= 15
							t0 := t1
							t0 >>= 3
							t0 += GrfMap.STAGE_IN
							t1 &= 7
							t1 <<= 2 + OP_SUB_SH
							a0 := ctx
							a1 += GrfMap.VREG0
							a1 |= DataType.F << OP_TYPE_SH
							a2 = (DataType.F << OP_TYPE_SH) | (RGN_SCAL << OP_RGN_SH)
							a2 |= t0
							a2 |= t1
							invoke _mov_op

						when shir.SH_OP_SAMPLE_TEX2D then
							t0 := a1
							t0 += 3
							if t0 >=u MAX_VREG then
								goto .err_inv
							end
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							if a4 >=u MAX_TEXS then
								goto .err_inv
							end
							a0 := ctx
							a1 = GrfMap.SCR_ADDR | (DataType.F << OP_TYPE_SH)
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							invoke _mov_op
							a0 := ctx
							a1 = (GrfMap.SCR_ADDR + 1) | (DataType.F << OP_TYPE_SH)
							a2 = mem32[stack + frame.cur_s1]
							a2 += GrfMap.VREG0
							a2 |= DataType.F << OP_TYPE_SH
							invoke _mov_op
							t0 = mem32[stack + frame.cur_imm]
							t1 := t0
							t1 <<= 8
							t0 |= t1
							t1 = mem32[ctx + LowerCtx.isa]
							if t1 == ISA_XE2 then
								movi @a5, DESC_SAMPLER_XE2
							else
								movi @a5, DESC_SAMPLER_BASE
							end
							a5 |= t0
							a0 := ctx
							a1 = SFID_SAMPLER | SND_SRC1_NULL
							a2 = GrfMap.SCR_TMP
							a3 = GrfMap.SCR_ADDR
							a4 = 0
							invoke _emit_send
							t0 = 0
							while t0 <u 4 do
								mem32[stack + frame.cur_s1] = t0
								a0 := ctx
								a1 = mem32[stack + frame.cur_dst]
								a1 += t0
								a1 += GrfMap.VREG0
								a1 |= DataType.F << OP_TYPE_SH
								a2 := t0
								a2 += GrfMap.SCR_TMP
								a2 |= DataType.F << OP_TYPE_SH
								invoke _mov_op
								t0 = mem32[stack + frame.cur_s1]
								t0 += 1
							end

						when shir.SH_OP_IF then
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							t0 = mem32[ctx + LowerCtx.cf_sp]
							if t0 >=u CF_MAX then
								goto .err_inv
							end
							a0 := ctx
							a1 := a4
							invoke _emit_cmp_flag
							if res ~= 0 then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.IF
							a2 = 1 | 8
							a3 = 0
							a4 = 0
							invoke _emit_branch
							t0 = mem32[ctx + LowerCtx.cf_sp]
							t1 := t0
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							mem32[t1 + CfEntry.ip_open] = res
							a0 = CF_IF
							mem32[t1 + CfEntry.kind] = a0
							a0 = 0
							mem32[t1 + CfEntry.ip_else] = a0
							mem32[t1 + CfEntry.ip_hdr] = a0
							t0 += 1
							mem32[ctx + LowerCtx.cf_sp] = t0
							a0 = mem32[ctx + LowerCtx.max_cf]
							if t0 >u a0 then
								mem32[ctx + LowerCtx.max_cf] = t0
							end

						when shir.SH_OP_ELSE then
							t0 = mem32[ctx + LowerCtx.cf_sp]
							if t0 == 0 then
								goto .err_inv
							end
							t1 := t0
							t1 -= 1
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							a0 = mem32[t1 + CfEntry.kind]
							if a0 ~= CF_IF then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.ELSE
							a2 = 8
							a3 = 0
							a4 = 0
							invoke _emit_branch
							t0 = mem32[ctx + LowerCtx.cf_sp]
							t1 := t0
							t1 -= 1
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							mem32[t1 + CfEntry.ip_else] = res
							a0 = CF_IF_ELSE
							mem32[t1 + CfEntry.kind] = a0

						when shir.SH_OP_ENDIF then
							t0 = mem32[ctx + LowerCtx.cf_sp]
							if t0 == 0 then
								goto .err_inv
							end
							t0 -= 1
							mem32[ctx + LowerCtx.cf_sp] = t0
							t1 := t0
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							a0 = mem32[t1 + CfEntry.kind]
							if a0 == CF_IF then
								a0 := ctx
								a1 = EuOp.ENDIF
								a2 = 0
								a3 = INSN_BYTES
								a4 = 0
								invoke _emit_branch
								t0 = mem32[ctx + LowerCtx.cf_sp]
								t1 := t0
								t1 <<= 4
								a5 = mem64[ctx + LowerCtx.cf_base]
								t1 += a5
								a1 = mem32[t1 + CfEntry.ip_open]
								a2 := res
								a2 -= a1
								a3 := a2
								a0 := ctx
								a4 = 0
								invoke _patch_branch
							elseif a0 == CF_IF_ELSE then
								t0 = mem32[ctx + LowerCtx.isa]
								if t0 == ISA_GEN9 then
									a0 := ctx
									invoke _emit_nop
								end
								a0 := ctx
								a1 = EuOp.ENDIF
								a2 = 0
								a3 = INSN_BYTES
								a4 = 0
								invoke _emit_branch
								mem32[stack + frame.cur_imm] = res
								t0 = mem32[ctx + LowerCtx.cf_sp]
								t1 := t0
								t1 <<= 4
								a5 = mem64[ctx + LowerCtx.cf_base]
								t1 += a5
								a1 = mem32[t1 + CfEntry.ip_open]
								a2 = mem32[t1 + CfEntry.ip_else]
								a2 += INSN_BYTES
								a2 -= a1
								a3 := res
								a3 -= a1
								a0 := ctx
								a4 = 0
								invoke _patch_branch
								t0 = mem32[ctx + LowerCtx.cf_sp]
								t1 := t0
								t1 <<= 4
								a5 = mem64[ctx + LowerCtx.cf_base]
								t1 += a5
								a1 = mem32[t1 + CfEntry.ip_else]
								a3 = mem32[stack + frame.cur_imm]
								a3 -= a1
								a2 := a3
								a4 = 0
								t1 = mem32[ctx + LowerCtx.isa]
								if t1 == ISA_GEN9 then
									a2 -= INSN_BYTES
									a4 = 1
								end
								a0 := ctx
								invoke _patch_branch
							else
								goto .err_inv
							end

						when shir.SH_OP_WHILE_BEGIN then
							t0 = mem32[ctx + LowerCtx.cf_sp]
							if t0 >=u CF_MAX then
								goto .err_inv
							end
							t1 := t0
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							a0 = CF_WHILE
							mem32[t1 + CfEntry.kind] = a0
							movi @a0, 0xffffffff
							mem32[t1 + CfEntry.ip_open] = a0
							a0 = 0
							mem32[t1 + CfEntry.ip_else] = a0
							a0 = mem64[ctx + LowerCtx.pos]
							mem32[t1 + CfEntry.ip_hdr] = a0
							t0 += 1
							mem32[ctx + LowerCtx.cf_sp] = t0
							a0 = mem32[ctx + LowerCtx.max_cf]
							if t0 >u a0 then
								mem32[ctx + LowerCtx.max_cf] = t0
							end

						when shir.SH_OP_WHILE_COND then
							if a2 >=u MAX_VREG then
								goto .err_inv
							end
							if a3 >=u MAX_VREG then
								goto .err_inv
							end
							t0 = mem32[ctx + LowerCtx.cf_sp]
							if t0 == 0 then
								goto .err_inv
							end
							t1 := t0
							t1 -= 1
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							a0 = mem32[t1 + CfEntry.kind]
							if a0 ~= CF_WHILE then
								goto .err_inv
							end
							a0 := ctx
							a1 := a4
							invoke _emit_cmp_flag
							if res ~= 0 then
								goto .err_inv
							end
							a0 := ctx
							a1 = EuOp.BREAK
							a2 = 1 | 2 | 8
							a3 = 0
							a4 = 0
							invoke _emit_branch
							t0 = mem32[ctx + LowerCtx.cf_sp]
							t1 := t0
							t1 -= 1
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							mem32[t1 + CfEntry.ip_open] = res

						when shir.SH_OP_WHILE_END then
							t0 = mem32[ctx + LowerCtx.cf_sp]
							if t0 == 0 then
								goto .err_inv
							end
							t0 -= 1
							mem32[ctx + LowerCtx.cf_sp] = t0
							t1 := t0
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							a0 = mem32[t1 + CfEntry.kind]
							if a0 ~= CF_WHILE then
								goto .err_inv
							end
							t0 = mem32[ctx + LowerCtx.isa]
							if t0 == ISA_XE2 then
								t1 = mem32[ctx + LowerCtx.last_was_cf]
								if t1 ~= 0 then
									a0 := ctx
									invoke _emit_nop
								end
							end
							t0 = mem32[ctx + LowerCtx.cf_sp]
							t1 := t0
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							a3 = mem32[t1 + CfEntry.ip_hdr]
							a4 = mem64[ctx + LowerCtx.pos]
							a3 -= a4
							a0 := ctx
							a1 = EuOp.WHILE
							a2 = 0
							a4 = 0
							invoke _emit_branch
							t0 = mem32[ctx + LowerCtx.cf_sp]
							t1 := t0
							t1 <<= 4
							a5 = mem64[ctx + LowerCtx.cf_base]
							t1 += a5
							a1 = mem32[t1 + CfEntry.ip_open]
							movi @t0, 0xffffffff
							if a1 ~= t0 then
								a2 := res
								a2 -= a1
								a3 := a2
								a0 := ctx
								a4 = 0
								invoke _patch_branch
							end

						when shir.SH_OP_FS_OUT then
							if a1 >=u shir.SH_MRT_MAX then
								goto .err_inv
							end
							if a2 >=u shir.SH_MRT_FMT_COUNT then
								goto .err_inv
							end

						when shir.SH_OP_VS_EXPORT_PRIM_ID then
							// Declarative no-op

						when shir.SH_OP_DISCARD then
							a0 := ctx
							a1 = EuOp.HALT
							a2 = 8
							a3 = 16
							a4 = 16
							invoke _emit_branch

						else
							res = gt.GPU_ERR_UNSUPPORTED
							goto .done
					end

					.next_op:
					idx += 1
				end

				t0 = mem32[ctx + LowerCtx.cf_sp]
				if t0 ~= 0 then
					goto .err_inv
				end

				t0 = mem32[ctx + LowerCtx.has_eot]
				if t0 == 0 then
					a0 := ctx
					invoke _emit_eot
				end

				t0 = mem64[ctx + LowerCtx.pos]
				t0 &= CODE_ALIGN - 1
				while t0 ~= 0 do
					a0 := ctx
					invoke _emit_nop
					t1 = mem32[ctx + LowerCtx.err]
					if t1 ~= 0 then
						res = gt.GPU_ERR_OVERFLOW
						goto .done
					end
					t0 = mem64[ctx + LowerCtx.pos]
					t0 &= CODE_ALIGN - 1
				end

				t0 = mem32[ctx + LowerCtx.err]
				if t0 ~= 0 then
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				a0 = mem64[stack + frame.art_p]
				t0 = mem64[ctx + LowerCtx.pos]
				mem64[a0 + shir.ShaderArtifact.code_bytes] = t0
				t0 >>= 4
				mem32[a0 + shir.ShaderArtifact.instr_units] = t0
				t0 = 128
				mem32[a0 + shir.ShaderArtifact.full_regs] = t0
				t0 = 16
				mem32[a0 + shir.ShaderArtifact.const_vec4s] = t0
				t0 = 0
				mem32[a0 + shir.ShaderArtifact.buf_cbase] = t0
				mem32[a0 + shir.ShaderArtifact.user_cbase] = t0
				t0 = mem32[ctx + LowerCtx.uses_shared]
				t1 = mem32[ctx + LowerCtx.shared_bytes]
				if t0 ~= 0 then
					if t1 == 0 then
						t1 = 1024
					end
				end
				t1 += 15
				t1 >>= 4
				t1 &= 0xffff
				t1 <<= 8
				a1 = mem32[ctx + LowerCtx.uses_barrier]
				t0 |= a1
				t0 &= 1
				t0 |= t1
				t1 = mem32[ctx + LowerCtx.isa]
				t1 <<= 24
				t0 |= t1
				mem32[a0 + shir.ShaderArtifact.flags] = t0
				res = gt.GPU_OK
				goto .done

				.err_inv:
				res = gt.GPU_ERR_INVALID
				.done:
			end
			ret
		end

end

end
