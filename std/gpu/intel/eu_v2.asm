// std/gpu/intel/eu_v2.asm — Layer 1: Unbounded Bindless Intel Xe EU (ShaderIr2) Lowering Backend
// Dependencies: Layer 0 (std/gpu/types.asm), Layer 1 (std/gpu/shader_ir.asm). 0 bytes on import, 6-ABI pin-safe.

module_version 1, 0, 0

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

// ---- ShaderIr v2 Unbounded Lowering Context (64 bytes, caller-stack owned) ----
V2_HW_AVAIL = 80             // r16..r95 (80 coalesced physical GRFs)
V2_SCR0     = 96             // r96..r103 (8 internal scratch/spill GRFs)

struct EuV2Ctx, layout=c
	out_base:     u64           // +0: u8* output machine-code buffer
	out_pos:      u64           // +8: emitted byte offset
	out_cap:      u64           // +16: capacity in bytes
	reg_map:      u64           // +24: u32* regalloc map
	cf_stack:     u64           // +32: dynamic control-flow stack (16B/entry)
	cf_sp:        u32           // +40: current CF depth
	cf_cap:       u32           // +44: max CF entries in scratch
	max_vreg:     u32           // +48: ir2.max_vreg
	err:          u32           // +52: sticky overflow/invalid flag
	stage:        u32           // +56: SH_STAGE_*
	isa:          u32           // +60: ISA_XE (2)
	local_x:      u32           // +64: workgroup local_x (for per-lane spill stride)
	spill_stride: u32           // +68: num_spills * 4 bytes per lane
end
assert EuV2Ctx.SIZE == 72


// ---- ShaderIr v2 Contracts (<= 4 GP args, full 6-ABI parity) ----

contract _v2_emit16
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _v2_send
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _v2_mov_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _v2_alu2
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _v2_a64_base
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _v2_dst_reg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _v2_load_src
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract _v2_store_dst
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract _v2_emit_bindless
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

contract _v2_ra_touch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _v2_regalloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function lower_v2(desc: *const shir.ShaderLowerDesc): i64
contract lower_v2
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end


region text, align=16

// ============================================================================
// ShaderIr v2 Unbounded Bindless Lowerer (<= 4 GP args, full 6-ABI parity)
// ============================================================================

// _v2_emit16(arg0=ctx, arg1=dw0|(dw1<<32), arg2=dw2, arg3=dw3)
_v2_emit16:
	do
		let ctx @ abi.arg0, q01 @ abi.arg1, dw2 @ abi.arg2, dw3 @ abi.arg3
		let pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + EuV2Ctx.out_pos]
		cap = mem64[ctx + EuV2Ctx.out_cap]
		pos += INSN_BYTES
		if pos >u cap then
			cap:32 = 1
			mem32[ctx + EuV2Ctx.err] = cap:32
			ret
		end
		pos -= INSN_BYTES
		cap = mem64[ctx + EuV2Ctx.out_base]
		cap += pos
		mem64[cap + 0] = q01
		mem32[cap + 8] = dw2:32
		mem32[cap + 12] = dw3:32
		pos += INSN_BYTES
		mem64[ctx + EuV2Ctx.out_pos] = pos
		ret
	end

// _v2_send(arg0=ctx, arg1=sfid_flags, arg2=dst|(s0<<8)|(s1<<16), arg3=desc_v)
// Emits 128-bit Intel Xe LSC/Sampler/EOT SEND instruction (SIMD8)
_v2_send:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let ctx @ abi.s0, sf @ abi.s1, dw0 @ abi.s2, dw1 @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1
			ctx := a0
			sf:32 = a1:32
			// dw0: OP_SEND | (swsb=$0 << 8) | (SIMD8 << 16) | (no_mask << 31)
			movi @dw0:32, OP_SEND | (0x40 << 8) | (ExecSize.SIMD8 << 16)
			t0:32 = sf:32
			t0:32 &= SND_NOMASK
			if t0:32 ~= 0 then
				movi @t1:32, 1 << 31
				dw0:32 |= t1:32
			end
			// dw1: eot<<2 | dst_en<<18 | dst_r<<24 | desc[24:20]<<19
			dw1:32 = 0
			t0:32 = sf:32
			t0:32 &= SND_EOT
			if t0:32 ~= 0 then
				dw1:32 |= 1 << 2
			end
			t0:32 = sf:32
			t0:32 &= SND_DST_NULL
			if t0:32 == 0 then
				dw1:32 |= 1 << 18
				t1:32 = a2:32
				t1:32 &= 0xff
				t1:32 <<= 24
				dw1:32 |= t1:32
			end
			t1:32 = a3:32
			t1:32 >>= 20
			t1:32 &= 0x1f
			t1:32 <<= 19
			dw1:32 |= t1:32
			// q01 = dw0 | (dw1 << 32)
			t0:32 = dw0:32
			t1:32 = dw1:32
			t1 <<= 32
			t0 |= t1
			// dw2 = (1<<2) | (s0_r<<8) | (sfid<<28) | (desc[29:25]<<3) | (desc[10:0]<<17)
			dw0:32 = 1 << 2
			t1:32 = a2:32
			t1:32 >>= 8
			t1:32 &= 0xff
			t1:32 <<= 8
			dw0:32 |= t1:32
			t1:32 = sf:32
			t1:32 &= 0xf
			t1:32 <<= 28
			dw0:32 |= t1:32
			t1:32 = a3:32
			t1:32 >>= 25
			t1:32 &= 0x1f
			t1:32 <<= 3
			dw0:32 |= t1:32
			t1:32 = a3:32
			t1:32 &= 0x7ff
			t1:32 <<= 17
			dw0:32 |= t1:32
			// dw3 = (s1_en<<2) | (s1_r<<8) | (desc[31:30]<<26) | (desc[19:11]<<17)
			dw1:32 = 0
			t1:32 = sf:32
			t1:32 &= SND_SRC1_NULL
			if t1:32 == 0 then
				dw1:32 |= 1 << 2
				t1:32 = a2:32
				t1:32 >>= 16
				t1:32 &= 0xff
				t1:32 <<= 8
				dw1:32 |= t1:32
			end
			t1:32 = a3:32
			t1:32 >>= 30
			t1:32 &= 3
			t1:32 <<= 26
			dw1:32 |= t1:32
			t1:32 = a3:32
			t1:32 >>= 11
			t1:32 &= 0x1ff
			t1:32 <<= 17
			dw1:32 |= t1:32

			a0 := ctx
			a1 := t0
			a2:32 = dw0:32
			a3:32 = dw1:32
			invoke _v2_emit16
		end
		ret
	end

// _v2_mov_imm(arg0=ctx, arg1=dst_r, arg2=imm32) — emits Xe MOV (8) rDst:ud, imm32:ud
_v2_mov_imm:
	do
		let ctx @ abi.arg0, dst_r @ abi.arg1, imm @ abi.arg2, dw3 @ abi.arg3
		let q01 @ abi.t0, dw1 @ abi.t1
		// dw0 = OP_MOV | (A@1 << 8) | (SIMD8 << 16)
		movi @q01, OP_MOV | (0x01 << 8) | (ExecSize.SIMD8 << 16)
		// dw1 = dst_type(UD=2)<<4 | src0_type(UD=2)<<8 | dst_grf(1)<<18 | dst_r<<24
		dst_r:32 &= 0xff
		dst_r:32 <<= 24
		movi @dw1:32, (2 << 4) | (2 << 8) | (1 << 18)
		dw1:32 |= dst_r:32
		dw1 <<= 32
		q01 |= dw1
		dw3:32 = imm:32
		dst_r := q01
		imm:32 = 0                              // dw2 = 0 (imm32 in dw3)
		tail_invoke _v2_emit16
	end

// _v2_alu2(arg0=ctx, arg1=xe_hw_op|(hw_type<<8), arg2=dst_r, arg3=s0_r|(s1_r<<8)|(has_s1<<16))
_v2_alu2:
	do
		let ctx @ abi.arg0, op_ty @ abi.arg1, dst_r @ abi.arg2, srcs @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		// dw0 = xe_hw_op | (A@1 << 8) | (SIMD8 << 16)
		t0:32 = op_ty:32
		t0:32 &= 0x7f
		movi @t1:32, (0x01 << 8) | (ExecSize.SIMD8 << 16)
		t0:32 |= t1:32
		// dw1 = hw_type<<4 | hw_type<<8 | dst_grf(1)<<18 | dst_r<<24
		t1:32 = op_ty:32
		t1:32 >>= 8
		t1:32 &= 0xf
		op_ty:32 = t1:32
		op_ty:32 <<= 4
		t1:32 <<= 8
		op_ty:32 |= t1:32
		op_ty:32 |= 1 << 18
		dst_r:32 &= 0xff
		dst_r:32 <<= 24
		op_ty:32 |= dst_r:32
		t1:32 = op_ty:32
		t1 <<= 32
		t0 |= t1                                // q01
		// dw2 = src0_grf(1)<<2 | s0_r<<8 | <8;8,1> region (0x44<<16)
		dst_r:32 = srcs:32
		dst_r:32 &= 0xff
		dst_r:32 <<= 8
		movi @t1:32, (1 << 2) | (0x44 << 16)
		dst_r:32 |= t1:32
		// dw3 = if has_s1: (1<<2) | s1_r<<8 | (0x44<<16) else 0
		t1:32 = srcs:32
		t1:32 >>= 16
		t1:32 &= 1
		if t1:32 ~= 0 then
			srcs:32 >>= 8
			srcs:32 &= 0xff
			srcs:32 <<= 8
			movi @t1:32, (1 << 2) | (0x44 << 16)
			srcs:32 |= t1:32
		else
			srcs:32 = 0
		end
		op_ty := t0
		tail_invoke _v2_emit16
	end

// _v2_a64_base(arg0=ctx, arg1=inline_subreg_bytes(0=heap,8=pc,16=scratch), arg2=off_grf, arg3=dst_pair_grf)
// Computes 64-bit A64 VA = r4.{sub..sub+7} + off_grf with 32->64 carry into dst_pair:dst_pair+1
_v2_a64_base:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let ctx @ abi.s0, sub_b @ abi.s1, off_r @ abi.s2, dst_p @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1
			ctx := a0
			sub_b:32 = a1:32
			off_r:32 = a2:32
			dst_p:32 = a3:32
			// 1. ADD (8) dst_p:ud, r4.{sub_b}<0;1,0>:ud, off_r<8;8,1>:ud
			movi @t0, 0x40 | (0x01 << 8) | (ExecSize.SIMD8 << 16)
			t1:32 = dst_p:32
			t1:32 &= 0xff
			t1:32 <<= 24
			movi @a1:32, (2 << 4) | (2 << 8) | (1 << 18)
			t1:32 |= a1:32
			t1 <<= 32
			t0 |= t1
			// dw2: src0 = r4.{sub_b}<0;1,0> (subnr in [16:12] = sub_b & 31, region=0)
			a2:32 = sub_b:32
			a2:32 &= 31
			a2:32 <<= 12
			movi @a1:32, (1 << 2) | (GrfMap.INLINE << 8)
			a2:32 |= a1:32
			// dw3: src1 = off_r<8;8,1>
			a3:32 = off_r:32
			a3:32 &= 0xff
			a3:32 <<= 8
			movi @a1:32, (1 << 2) | (0x44 << 16)
			a3:32 |= a1:32
			a0 := ctx
			a1 := t0
			invoke _v2_emit16
			// 2. CMP.L (8) null:ud, dst_p:ud, off_r:ud (sets f0.0 on unsigned 32-bit wrap)
			movi @t0, 0x70 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (COND_L << 28)
			movi @t1:32, (2 << 4) | (2 << 8)
			t1 <<= 32
			t0 |= t1
			a2:32 = dst_p:32
			a2:32 &= 0xff
			a2:32 <<= 8
			movi @a1:32, (1 << 2) | (0x44 << 16)
			a2:32 |= a1:32
			a3:32 = off_r:32
			a3:32 &= 0xff
			a3:32 <<= 8
			a3:32 |= a1:32
			a0 := ctx
			a1 := t0
			invoke _v2_emit16
			// 3. MOV (8) dst_p+1:ud, r4.{sub_b+4}<0;1,0>:ud
			movi @t0, OP_MOV | (0x01 << 8) | (ExecSize.SIMD8 << 16)
			t1:32 = dst_p:32
			t1:32 += 1
			t1:32 &= 0xff
			t1:32 <<= 24
			movi @a1:32, (2 << 4) | (2 << 8) | (1 << 18)
			t1:32 |= a1:32
			t1 <<= 32
			t0 |= t1
			a2:32 = sub_b:32
			a2:32 += 4
			a2:32 &= 31
			a2:32 <<= 12
			movi @a1:32, (1 << 2) | (GrfMap.INLINE << 8)
			a2:32 |= a1:32
			a3:32 = 0
			a0 := ctx
			a1 := t0
			invoke _v2_emit16
			// 4. (f0.0) ADD (8) dst_p+1:ud, dst_p+1:ud, 1:ud (add carry into hi32)
			movi @t0, 0x40 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (1 << 24)
			t1:32 = dst_p:32
			t1:32 += 1
			t1:32 &= 0xff
			t1:32 <<= 24
			movi @a1:32, (2 << 4) | (2 << 8) | (1 << 18)
			t1:32 |= a1:32
			t1 <<= 32
			t0 |= t1
			a2:32 = dst_p:32
			a2:32 += 1
			a2:32 &= 0xff
			a2:32 <<= 8
			movi @a1:32, (1 << 2) | (0x44 << 16)
			a2:32 |= a1:32
			a3:32 = 1
			a0 := ctx
			a1 := t0
			invoke _v2_emit16
		end
		ret
	end

// _v2_dst_reg(arg0=ctx, arg1=vreg, arg2=tmp_r) -> ret0=phys_grf
_v2_dst_reg:
	do
		let ctx @ abi.arg0, vreg @ abi.arg1, tmp_r @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0:32 = mem32[ctx + EuV2Ctx.max_vreg]
		if vreg:32 >u t0:32 then
			res:32 = tmp_r:32
			ret
		end
		t0 = mem64[ctx + EuV2Ctx.reg_map]
		t1:32 = vreg:32
		t1 <<= 2
		t0 += t1
		t0:32 = mem32[t0]
		t1:32 = t0:32
		t1:32 += 1
		if t1:32 == 0 then
			res:32 = GrfMap.VREG0
			ret
		end
		t1:32 = t0:32
		t1:32 >>= 31
		if t1:32 ~= 0 then
			res:32 = tmp_r:32
			ret
		end
		res:32 = t0:32
		res:32 += GrfMap.VREG0
		ret
	end

// _v2_load_src(arg0=ctx, arg1=vreg, arg2=tmp_r) -> ret0=phys_grf (emits per-lane LSC load.ugm scratch if spilled)
_v2_load_src:
	do
		let ctx @ abi.arg0, vreg @ abi.arg1, tmp_r @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0:32 = mem32[ctx + EuV2Ctx.max_vreg]
		if vreg:32 >u t0:32 then
			res:32 = tmp_r:32
			ret
		end
		t0 = mem64[ctx + EuV2Ctx.reg_map]
		t1:32 = vreg:32
		t1 <<= 2
		t0 += t1
		t0:32 = mem32[t0]
		t1:32 = t0:32
		t1:32 += 1
		if t1:32 == 0 then
			res:32 = GrfMap.VREG0
			ret
		end
		t1:32 = t0:32
		t1:32 >>= 31
		if t1:32 == 0 then
			res:32 = t0:32
			res:32 += GrfMap.VREG0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx_s @ abi.s0, tmp_s @ abi.s1, off_s @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			ctx_s := ctx
			tmp_s:32 = tmp_r:32
			off_s:32 = t0:32
			off_s:32 &= 0x7fffffff
			off_s:32 <<= 2
			// Per-lane SIMD8 scratch offset: (local_id_x * spill_stride) + slot*4, off r4.4..5 (sub=16)
			a0 := ctx_s
			a1:32 = V2_SCR0 + 3
			a2:32 = mem32[ctx_s + EuV2Ctx.spill_stride]
			invoke _v2_mov_imm
			a0 := ctx_s
			a1:32 = 0x41 | (2 << 8)             // MUL UD
			a2:32 = V2_SCR0 + 2
			movi @a3:32, GrfMap.LOCAL_ID | ((V2_SCR0 + 3) << 8) | (1 << 16)
			invoke _v2_alu2
			a0 := ctx_s
			a1:32 = V2_SCR0 + 3
			a2:32 = off_s:32
			invoke _v2_mov_imm
			a0 := ctx_s
			a1:32 = 0x40 | (2 << 8)             // ADD UD
			a2:32 = V2_SCR0 + 2
			movi @a3:32, (V2_SCR0 + 2) | ((V2_SCR0 + 3) << 8) | (1 << 16)
			invoke _v2_alu2
			a0 := ctx_s
			a1:32 = 16                          // r4.4..5 = private scratch VA
			a2:32 = V2_SCR0 + 2
			a3:32 = V2_SCR0
			invoke _v2_a64_base
			a0 := ctx_s
			a1:32 = SFID_UGM | SND_SRC1_NULL
			a2:32 = tmp_s:32
			a2:32 |= V2_SCR0 << 8
			movi @a3:32, DESC_UGM_LOAD_D32
			invoke _v2_send
			res:32 = tmp_s:32
		end
		ret
	end

// _v2_store_dst(arg0=ctx, arg1=vreg, arg2=tmp_r) — emits per-lane LSC store.ugm scratch if spilled
_v2_store_dst:
	do
		let ctx @ abi.arg0, vreg @ abi.arg1, tmp_r @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		t0:32 = mem32[ctx + EuV2Ctx.max_vreg]
		if vreg:32 >u t0:32 then
			ret
		end
		t0 = mem64[ctx + EuV2Ctx.reg_map]
		t1:32 = vreg:32
		t1 <<= 2
		t0 += t1
		t0:32 = mem32[t0]
		t1:32 = t0:32
		t1:32 += 1
		if t1:32 == 0 then
			ret
		end
		t1:32 = t0:32
		t1:32 >>= 31
		if t1:32 == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx_s @ abi.s0, tmp_s @ abi.s1, off_s @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			ctx_s := ctx
			tmp_s:32 = tmp_r:32
			off_s:32 = t0:32
			off_s:32 &= 0x7fffffff
			off_s:32 <<= 2
			a0 := ctx_s
			a1:32 = V2_SCR0 + 3
			a2:32 = mem32[ctx_s + EuV2Ctx.spill_stride]
			invoke _v2_mov_imm
			a0 := ctx_s
			a1:32 = 0x41 | (2 << 8)
			a2:32 = V2_SCR0 + 2
			movi @a3:32, GrfMap.LOCAL_ID | ((V2_SCR0 + 3) << 8) | (1 << 16)
			invoke _v2_alu2
			a0 := ctx_s
			a1:32 = V2_SCR0 + 3
			a2:32 = off_s:32
			invoke _v2_mov_imm
			a0 := ctx_s
			a1:32 = 0x40 | (2 << 8)
			a2:32 = V2_SCR0 + 2
			movi @a3:32, (V2_SCR0 + 2) | ((V2_SCR0 + 3) << 8) | (1 << 16)
			invoke _v2_alu2
			a0 := ctx_s
			a1:32 = 16                          // r4.4..5 = private scratch VA
			a2:32 = V2_SCR0 + 2
			a3:32 = V2_SCR0
			invoke _v2_a64_base
			a0 := ctx_s
			a1:32 = SFID_UGM | SND_DST_NULL
			a2:32 = tmp_s:32
			a2:32 <<= 16
			a2:32 |= V2_SCR0 << 8
			movi @a3:32, DESC_UGM_STORE_D32
			invoke _v2_send
		end
		ret
	end

// _v2_emit_bindless(arg0=ctx, arg1=op_ptr) — lowers ShaderIrOp2 opcodes 83..90
// Root inline ABI: r4.0..1 = desc_heap_va, r4.2..3 = push_const_va, r4.4..5 = scratch_va
_v2_emit_bindless:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op_c: u32, imm_v: u32), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let ctx @ abi.s0, op_p @ abi.s1, r_idx @ abi.s2, r_off @ abi.s3, r_dst @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			ctx := a0
			op_p := a1
			t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
			mem32[stack + frame.op_c] = t0:32
			t1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
			mem32[stack + frame.imm_v] = t1:32

			if t0:32 == shir.SH_OP_LOAD_PC_U32 then
				// dst = *(u32*)(r4.2..3 + imm32 + (src0 != NONE ? src0 : 0)) via LSC load.ugm
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = V2_SCR0 + 3
				invoke _v2_dst_reg
				r_dst:32 = res:32
				a0 := ctx
				a1:32 = V2_SCR0 + 2
				a2:32 = mem32[stack + frame.imm_v]
				invoke _v2_mov_imm
				t0:32 = mem32[op_p + shir.ShaderIrOp2.src0]
				t1:32 = t0:32
				t1:32 += 1
				if t1:32 ~= 0 then
					a0 := ctx
					a1:32 = t0:32
					a2:32 = V2_SCR0 + 4
					invoke _v2_load_src
					a3:32 = res:32
					a3:32 <<= 8
					movi @t0:32, (V2_SCR0 + 2) | (1 << 16)
					a3:32 |= t0:32
					a0 := ctx
					a1:32 = 0x40 | (2 << 8)
					a2:32 = V2_SCR0 + 2
					invoke _v2_alu2
				end
				a0 := ctx
				a1:32 = 8                           // r4.2..3 = push_const_va
				a2:32 = V2_SCR0 + 2
				a3:32 = V2_SCR0
				invoke _v2_a64_base
				a0 := ctx
				a1:32 = SFID_UGM | SND_SRC1_NULL
				a2:32 = r_dst:32
				a2:32 |= V2_SCR0 << 8
				movi @a3:32, DESC_UGM_LOAD_D32
				invoke _v2_send
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = r_dst:32
				invoke _v2_store_dst
				goto .eu_bl_done
			end

			if t0:32 == shir.SH_OP_LOAD_BDA_U32 then
				// dst = *(u32*)(u64(src0, src1) + imm32) via LSC load.ugm (with 64-bit carry!)
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
				a2:32 = V2_SCR0
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = V2_SCR0
					invoke _v2_alu2
				end
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
				a2:32 = V2_SCR0 + 1
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 + 1 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = V2_SCR0 + 1
					invoke _v2_alu2
				end
				t0:32 = mem32[stack + frame.imm_v]
				if t0:32 ~= 0 then
					a0 := ctx
					a1:32 = V2_SCR0 + 2
					a2:32 = t0:32
					invoke _v2_mov_imm
					a0 := ctx
					a1:32 = 0x40 | (2 << 8)
					a2:32 = V2_SCR0
					movi @a3:32, V2_SCR0 | ((V2_SCR0 + 2) << 8) | (1 << 16)
					invoke _v2_alu2
					// CMP.L f0.0, V2_SCR0, V2_SCR0+2; (f0.0) ADD V2_SCR0+1, V2_SCR0+1, 1
					movi @a1, 0x70 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (COND_L << 28)
					movi @t1:32, (2 << 4) | (2 << 8)
					t1 <<= 32
					a1 |= t1
					movi @a2:32, (1 << 2) | (V2_SCR0 << 8) | (0x44 << 16)
					movi @a3:32, (1 << 2) | ((V2_SCR0 + 2) << 8) | (0x44 << 16)
					a0 := ctx
					invoke _v2_emit16
					movi @a1, 0x40 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (1 << 24)
					movi @t1:32, (2 << 4) | (2 << 8) | (1 << 18) | ((V2_SCR0 + 1) << 24)
					t1 <<= 32
					a1 |= t1
					movi @a2:32, (1 << 2) | ((V2_SCR0 + 1) << 8) | (0x44 << 16)
					a3:32 = 1
					a0 := ctx
					invoke _v2_emit16
				end
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = V2_SCR0 + 3
				invoke _v2_dst_reg
				r_dst:32 = res:32
				a0 := ctx
				a1:32 = SFID_UGM | SND_SRC1_NULL
				a2:32 = r_dst:32
				a2:32 |= V2_SCR0 << 8
				movi @a3:32, DESC_UGM_LOAD_D32
				invoke _v2_send
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = r_dst:32
				invoke _v2_store_dst
				goto .eu_bl_done
			end

			if t0:32 == shir.SH_OP_STORE_BDA_U32 then
				// *(u32*)(u64(src0, src1) + imm32) = dst via LSC store.ugm (with 64-bit carry!)
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
				a2:32 = V2_SCR0
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = V2_SCR0
					invoke _v2_alu2
				end
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
				a2:32 = V2_SCR0 + 1
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 + 1 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = V2_SCR0 + 1
					invoke _v2_alu2
				end
				t0:32 = mem32[stack + frame.imm_v]
				if t0:32 ~= 0 then
					a0 := ctx
					a1:32 = V2_SCR0 + 2
					a2:32 = t0:32
					invoke _v2_mov_imm
					a0 := ctx
					a1:32 = 0x40 | (2 << 8)
					a2:32 = V2_SCR0
					movi @a3:32, V2_SCR0 | ((V2_SCR0 + 2) << 8) | (1 << 16)
					invoke _v2_alu2
					movi @a1, 0x70 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (COND_L << 28)
					movi @t1:32, (2 << 4) | (2 << 8)
					t1 <<= 32
					a1 |= t1
					movi @a2:32, (1 << 2) | (V2_SCR0 << 8) | (0x44 << 16)
					movi @a3:32, (1 << 2) | ((V2_SCR0 + 2) << 8) | (0x44 << 16)
					a0 := ctx
					invoke _v2_emit16
					movi @a1, 0x40 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (1 << 24)
					movi @t1:32, (2 << 4) | (2 << 8) | (1 << 18) | ((V2_SCR0 + 1) << 24)
					t1 <<= 32
					a1 |= t1
					movi @a2:32, (1 << 2) | ((V2_SCR0 + 1) << 8) | (0x44 << 16)
					a3:32 = 1
					a0 := ctx
					invoke _v2_emit16
				end
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = V2_SCR0 + 3
				invoke _v2_load_src
				r_dst:32 = res:32
				a0 := ctx
				a1:32 = SFID_UGM | SND_DST_NULL
				a2:32 = r_dst:32
				a2:32 <<= 16
				a2:32 |= V2_SCR0 << 8
				movi @a3:32, DESC_UGM_STORE_D32
				invoke _v2_send
				goto .eu_bl_done
			end

			if t0:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
				// Bindless Sampler SEND (SFID_SAMPLER): (dst..dst+3) = sample2d(u, v, tex, samp)
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
				a2:32 = V2_SCR0
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (10 << 8)          // MOV F
					a2:32 = V2_SCR0
					invoke _v2_alu2
				end
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
				a2:32 = V2_SCR0 + 1
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 + 1 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (10 << 8)          // MOV F
					a2:32 = V2_SCR0 + 1
					invoke _v2_alu2
				end
				// Load bindless tex & samp indices into V2_SCR0+2 / V2_SCR0+3
				a0 := ctx
				a1:32 = mem32[stack + frame.imm_v]
				a1:32 &= 0xffff
				a2:32 = V2_SCR0 + 2
				invoke _v2_load_src
				r_idx:32 = res:32
				a0 := ctx
				a1:32 = mem32[stack + frame.imm_v]
				a1:32 >>= 16
				a2:32 = V2_SCR0 + 3
				invoke _v2_load_src
				r_off:32 = res:32
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = V2_SCR0 + 4
				invoke _v2_dst_reg
				r_dst:32 = res:32
				a0 := ctx
				a1:32 = SFID_SAMPLER
				a2:32 = r_idx:32
				a2:32 <<= 16
				a2:32 |= V2_SCR0 << 8
				a2:32 |= r_dst:32
				movi @a3:32, DESC_SAMPLER_BASE | 0xfc   // bindless surface state index (0xfc)
				invoke _v2_send
				// Store all 4 RGBA lanes dst..dst+3 if spilled
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = r_dst:32
				invoke _v2_store_dst
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a1:32 += 1
				a2:32 = r_dst:32
				a2:32 += 1
				invoke _v2_store_dst
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a1:32 += 2
				a2:32 = r_dst:32
				a2:32 += 2
				invoke _v2_store_dst
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a1:32 += 3
				a2:32 = r_dst:32
				a2:32 += 3
				invoke _v2_store_dst
				goto .eu_bl_done
			end

			// Bindless buffer ops (84..87): indirect VA load from r4.0..1 + (idx << 4) via LSC load.ugm
			if t0:32 == shir.SH_OP_STORE_BINDLESS_U32 then
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = V2_SCR0 + 2
				invoke _v2_load_src
				r_idx:32 = res:32
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
				a2:32 = V2_SCR0 + 3
				invoke _v2_load_src
				r_off:32 = res:32
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
				a2:32 = V2_SCR0 + 4
				invoke _v2_load_src
				r_dst:32 = res:32
			else
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
				a2:32 = V2_SCR0 + 2
				invoke _v2_load_src
				r_idx:32 = res:32
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
				a2:32 = V2_SCR0 + 3
				invoke _v2_load_src
				r_off:32 = res:32
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = V2_SCR0 + 4
				invoke _v2_dst_reg
				r_dst:32 = res:32
			end

			// 1. desc_va = r4.0..1 + (idx * 16) -> r[SCR0..SCR0+1]; load.ugm VA -> r[SCR0+5..SCR0+6]
			a0 := ctx
			a1:32 = V2_SCR0 + 7
			a2:32 = 4
			invoke _v2_mov_imm
			a3:32 = r_idx:32
			movi @t0:32, ((V2_SCR0 + 7) << 8) | (1 << 16)
			a3:32 |= t0:32
			a0 := ctx
			a1:32 = 0x69 | (2 << 8)             // SHL UD
			a2:32 = V2_SCR0 + 2
			invoke _v2_alu2
			a0 := ctx
			a1:32 = 0                           // r4.0..1 = desc_heap_va
			a2:32 = V2_SCR0 + 2
			a3:32 = V2_SCR0
			invoke _v2_a64_base
			a0 := ctx
			a1:32 = SFID_UGM | SND_SRC1_NULL
			movi @a2:32, (V2_SCR0 + 5) | (V2_SCR0 << 8)
			movi @a3:32, DESC_UGM_LOAD_D32
			invoke _v2_send
			// 2. addr = va + byte_off -> r[SCR0..SCR0+1]
			a3:32 = r_off:32
			a3:32 <<= 8
			movi @t0:32, (V2_SCR0 + 5) | (1 << 16)
			a3:32 |= t0:32
			a0 := ctx
			a1:32 = 0x40 | (2 << 8)
			a2:32 = V2_SCR0
			invoke _v2_alu2

			// 3. Emit LSC UGM load/store/atomic
			t0:32 = mem32[stack + frame.op_c]
			if t0:32 == shir.SH_OP_LOAD_BINDLESS_U32 then
				a0 := ctx
				a1:32 = SFID_UGM | SND_SRC1_NULL
				a2:32 = r_dst:32
				a2:32 |= V2_SCR0 << 8
				movi @a3:32, DESC_UGM_LOAD_D32
				invoke _v2_send
			elseif t0:32 == shir.SH_OP_STORE_BINDLESS_U32 then
				a0 := ctx
				a1:32 = SFID_UGM | SND_DST_NULL
				a2:32 = r_dst:32
				a2:32 <<= 16
				a2:32 |= V2_SCR0 << 8
				movi @a3:32, DESC_UGM_STORE_D32
				invoke _v2_send
			elseif t0:32 == shir.SH_OP_ATOMIC_BINDLESS_U32 then
				a0 := ctx
				a1:32 = mem32[stack + frame.imm_v]
				a1:32 &= 0xffffff
				a2:32 = V2_SCR0 + 6
				invoke _v2_load_src
				// Dispatch on atom_op = imm32 >> 24 (LSC UGM atomic opcode in bits[5:0])
				t1:32 = mem32[stack + frame.imm_v]
				t1:32 >>= 24
				movi @a3:32, DESC_UGM_ATOM_ADD          // 0=ADD (0x0c)
				if t1:32 == 1 then
					movi @a3:32, 0x0414058d             // 1=SUB (0x0d)
				elseif t1:32 == 2 then
					movi @a3:32, 0x04140590             // 2=UMIN (0x10)
				elseif t1:32 == 3 then
					movi @a3:32, 0x04140591             // 3=UMAX (0x11)
				elseif t1:32 == 4 then
					movi @a3:32, 0x04140598             // 4=AND (0x18)
				elseif t1:32 == 5 then
					movi @a3:32, 0x04140599             // 5=OR (0x19)
				elseif t1:32 == 6 then
					movi @a3:32, 0x0414059a             // 6=XOR (0x1a)
				elseif t1:32 == 7 then
					movi @a3:32, 0x0414058a             // 7=XCHG (0x0a)
				end
				a2:32 = res:32
				a2:32 <<= 16
				a2:32 |= V2_SCR0 << 8
				a2:32 |= r_dst:32
				a0 := ctx
				a1:32 = SFID_UGM
				invoke _v2_send
			else
				// SH_OP_ATOMIC_CAS_BINDLESS: load expected -> SCR0+6 and desired -> SCR0+7
				a0 := ctx
				a1:32 = mem32[stack + frame.imm_v]
				a1:32 &= 0xffff
				a2:32 = V2_SCR0 + 6
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 + 6 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = V2_SCR0 + 6
					invoke _v2_alu2
				end
				a0 := ctx
				a1:32 = mem32[stack + frame.imm_v]
				a1:32 >>= 16
				a2:32 = V2_SCR0 + 7
				invoke _v2_load_src
				if res:32 ~= V2_SCR0 + 7 then
					a3:32 = res:32
					a0 := ctx
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = V2_SCR0 + 7
					invoke _v2_alu2
				end
				movi @a2:32, ((V2_SCR0 + 6) << 16) | (V2_SCR0 << 8)
				a2:32 |= r_dst:32
				a0 := ctx
				a1:32 = SFID_UGM
				movi @a3:32, DESC_UGM_ATOM_CAS
				invoke _v2_send
			end

			t0:32 = mem32[stack + frame.op_c]
			if t0:32 ~= shir.SH_OP_STORE_BINDLESS_U32 then
				a0 := ctx
				a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
				a2:32 = r_dst:32
				invoke _v2_store_dst
			end
			.eu_bl_done:
		end
		ret
	end

// _v2_ra_touch(arg0=intervals, arg1=nv, arg2=vreg, arg3=op_idx)
_v2_ra_touch:
	do
		let iv_p @ abi.arg0, nv @ abi.arg1, vreg @ abi.arg2, op_i @ abi.arg3
		let off @ abi.t0, cur @ abi.t1
		if vreg:32 >=u nv:32 then
			ret
		end
		off:32 = vreg:32
		off <<= 3
		off += iv_p
		cur:32 = mem32[off + 0]
		cur:32 += 1
		if cur:32 == 0 then
			mem32[off + 0] = op_i:32
		end
		mem32[off + 4] = op_i:32
		ret
	end

// _v2_regalloc(arg0=ir2, arg1=hw_avail, arg2=reg_map, arg3=intervals) -> (ret0=used_hw, ret1=num_spills)
// Self-contained linear-scan allocator (mirrors shir.regalloc_linear_v2 with 0 external region dependency)
_v2_regalloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ops_s @ abi.s0, hw_s @ abi.s1, rmap_s @ abi.s2, iv_s @ abi.s3, nv_s @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, res0 @ abi.ret0, res1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(loc: u8[48]), align 16
			ops_s = mem64[a0 + shir.ShaderIr2.ops]
			tmp = mem64[a0 + shir.ShaderIr2.count]
			hw_s:32 = a1:32
			rmap_s := a2
			iv_s := a3
			nv_s:32 = mem32[a0 + shir.ShaderIr2.max_vreg]
			nv_s += 1

			addr_stack @a0, frame.loc
			mem64[a0 + 0] = tmp
			val = 0
			mem32[a0 + 16] = val:32
			mem32[a0 + 20] = val:32

			// Phase 1: Init intervals & reg_map to 0xFFFFFFFF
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

			// Phase 2: Exact [first_def, last_use] liveness intervals across all ops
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
				a1 = val
				a1 <<= 4
				a2 = val
				a2 <<= 2
				a1 += a2
				a1 += ops_s
				mem64[tmp + 40] = a1

				// 1) dst (only when op defines/uses dst as a vreg!)
				a2:32 = mem16[a1 + shir.ShaderIrOp2.op]
				tmp:32 = 1
				if a2:32 == shir.SH_OP_END then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_STORE_U32 then
					tmp:32 = 0
				elseif a2:32 >=u shir.SH_OP_IF then
					if a2:32 <=u shir.SH_OP_WHILE_END then
						tmp:32 = 0
					elseif a2:32 == shir.SH_OP_STORE_SHARED_U32 then
						tmp:32 = 0
					elseif a2:32 == shir.SH_OP_BARRIER then
						tmp:32 = 0
					elseif a2:32 == shir.SH_OP_SHARED_BYTES then
						tmp:32 = 0
					elseif a2:32 == shir.SH_OP_FS_OUT then
						tmp:32 = 0
					elseif a2:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
						tmp:32 = 0
					end
				end
				if tmp:32 ~= 0 then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.dst]
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
					addr_stack @tmp, frame.loc
					a1 = mem64[tmp + 40]
					a2:32 = mem16[a1 + shir.ShaderIrOp2.op]
					if a2:32 == shir.SH_OP_SAMPLE_TEX2D then
						val = mem64[tmp + 8]
						a3:32 = val:32
						a2:32 = mem32[a1 + shir.ShaderIrOp2.dst]
						a2:32 += 1
						a0 := iv_s
						a1 := nv_s
						invoke _v2_ra_touch
						addr_stack @tmp, frame.loc
						a1 = mem64[tmp + 40]
						val = mem64[tmp + 8]
						a3:32 = val:32
						a2:32 = mem32[a1 + shir.ShaderIrOp2.dst]
						a2:32 += 2
						a0 := iv_s
						a1 := nv_s
						invoke _v2_ra_touch
						addr_stack @tmp, frame.loc
						a1 = mem64[tmp + 40]
						val = mem64[tmp + 8]
						a3:32 = val:32
						a2:32 = mem32[a1 + shir.ShaderIrOp2.dst]
						a2:32 += 3
						a0 := iv_s
						a1 := nv_s
						invoke _v2_ra_touch
					elseif a2:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
						val = mem64[tmp + 8]
						a3:32 = val:32
						a2:32 = mem32[a1 + shir.ShaderIrOp2.dst]
						a2:32 += 1
						a0 := iv_s
						a1 := nv_s
						invoke _v2_ra_touch
						addr_stack @tmp, frame.loc
						a1 = mem64[tmp + 40]
						val = mem64[tmp + 8]
						a3:32 = val:32
						a2:32 = mem32[a1 + shir.ShaderIrOp2.dst]
						a2:32 += 2
						a0 := iv_s
						a1 := nv_s
						invoke _v2_ra_touch
						addr_stack @tmp, frame.loc
						a1 = mem64[tmp + 40]
						val = mem64[tmp + 8]
						a3:32 = val:32
						a2:32 = mem32[a1 + shir.ShaderIrOp2.dst]
						a2:32 += 3
						a0 := iv_s
						a1 := nv_s
						invoke _v2_ra_touch
					end
				end

				// 2) src0 (only when src0 is a vreg)
				addr_stack @tmp, frame.loc
				a1 = mem64[tmp + 40]
				val = mem64[tmp + 8]
				a2:32 = mem16[a1 + shir.ShaderIrOp2.op]
				tmp:32 = 1
				if a2:32 <=u shir.SH_OP_MOV_SYS then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_LOAD_U32 then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_ELSE then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_ENDIF then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_WHILE_BEGIN then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_WHILE_END then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_BARRIER then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_SHARED_BYTES then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_BARY_F then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_FS_OUT then
					tmp:32 = 0
				elseif a2:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
					tmp:32 = 0
				end
				if tmp:32 ~= 0 then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.src0]
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
				end

				// 3) src1 (only when src1 is a vreg)
				addr_stack @tmp, frame.loc
				a1 = mem64[tmp + 40]
				val = mem64[tmp + 8]
				a2:32 = mem16[a1 + shir.ShaderIrOp2.op]
				tmp:32 = 0
				if a2:32 >=u shir.SH_OP_ADD_U32 then
					if a2:32 <=u shir.SH_OP_XOR_U32 then
						tmp:32 = 1
					elseif a2:32 == shir.SH_OP_STORE_U32 then
						tmp:32 = 1
					elseif a2:32 == shir.SH_OP_LOAD_U32 then
						tmp:32 = 1
					elseif a2:32 >=u shir.SH_OP_FADD then
						if a2:32 <=u shir.SH_OP_FMA then
							tmp:32 = 1
						elseif a2:32 == shir.SH_OP_IF then
							tmp:32 = 1
						elseif a2:32 == shir.SH_OP_WHILE_COND then
							tmp:32 = 1
						elseif a2:32 >=u shir.SH_OP_LOAD_BINDLESS_U32 then
							if a2:32 <=u shir.SH_OP_STORE_BDA_U32 then
								tmp:32 = 1
							end
						end
					end
				end
				if tmp:32 ~= 0 then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.src1]
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
				end

				// 4) imm32-encoded vregs
				addr_stack @tmp, frame.loc
				a1 = mem64[tmp + 40]
				val = mem64[tmp + 8]
				a2:32 = mem16[a1 + shir.ShaderIrOp2.op]
				if a2:32 == shir.SH_OP_FMA then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
				elseif a2:32 == shir.SH_OP_SELECT then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
				elseif a2:32 == shir.SH_OP_ATOMIC_BINDLESS_U32 then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
					a2:32 &= 0xffffff
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
				elseif a2:32 == shir.SH_OP_ATOMIC_CAS_BINDLESS then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
					a2:32 &= 0xffff
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
					addr_stack @tmp, frame.loc
					a1 = mem64[tmp + 40]
					val = mem64[tmp + 8]
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
					a2:32 >>= 16
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
				elseif a2:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
					a2:32 &= 0xffff
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
					addr_stack @tmp, frame.loc
					a1 = mem64[tmp + 40]
					val = mem64[tmp + 8]
					a3:32 = val:32
					a2:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
					a2:32 >>= 16
					a0 := iv_s
					a1 := nv_s
					invoke _v2_ra_touch
				end

				addr_stack @tmp, frame.loc
				val = mem64[tmp + 8]
				val += 1
				mem64[tmp + 8] = val
				a1 = mem64[tmp + 0]
			until val >=u a1

			// Phase 2b: Extend loop-carried & intra-loop intervals across WHILE_BEGIN..WHILE_END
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
				a2:32 = mem16[a1 + shir.ShaderIrOp2.op]
				if a2:32 == shir.SH_OP_WHILE_BEGIN then
					a2 = val
					a2 += 1
					a3:32 = 1
					a1 += shir.ShaderIrOp2.SIZE
					while a2 <u a0 do
						tmp:32 = mem16[a1 + shir.ShaderIrOp2.op]
						if tmp:32 == shir.SH_OP_WHILE_BEGIN then
							a3:32 += 1
						elseif tmp:32 == shir.SH_OP_WHILE_END then
							a3:32 -= 1
							if a3:32 == 0 then
								break
							end
						end
						a1 += shir.ShaderIrOp2.SIZE
						a2 += 1
					end
					if a3:32 == 0 then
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

			// Phase 2c: Pre-allocate contiguous 4-register groups (SAMPLE_TEX2D, SAMPLE_BINDLESS_2D, PACK_UNORM4X8_F32)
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
				a2:32 = mem16[a1 + shir.ShaderIrOp2.op]
				a0 = 0
				a0:32 -= 1
				if a2:32 == shir.SH_OP_SAMPLE_TEX2D then
					a0:32 = mem32[a1 + shir.ShaderIrOp2.dst]
				elseif a2:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
					a0:32 = mem32[a1 + shir.ShaderIrOp2.dst]
				elseif a2:32 == shir.SH_OP_PACK_UNORM4X8_F32 then
					a0:32 = mem32[a1 + shir.ShaderIrOp2.src0]
				end
				tmp:32 = a0:32
				tmp:32 += 1
				if tmp:32 ~= 0 then
					a3:32 = a0:32
					a3:32 += 3
					if a3:32 <u nv_s:32 then
						tmp = a0
						tmp <<= 2
						tmp += rmap_s
						val:32 = mem32[tmp + 0]
						val:32 += 1
						if val:32 == 0 then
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
								a1:32 = mem32[tmp + 20]
								a3:32 = 0
								while a3:32 <u 4 do
									a2:32 = a1:32
									a2:32 |= shir.SH_REG_SPILL_BIT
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

			// Phase 3: Greedy Linear-Scan Allocation (0 fixed caps)
			repeat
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

				addr_stack @tmp, frame.loc
				mem32[tmp + 24] = a0:32
				mem32[tmp + 32] = a1:32
				val:32 = a0:32
				val <<= 3
				val += iv_s
				val:32 = mem32[val + 4]
				mem32[tmp + 36] = val:32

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
					a2:32 |= shir.SH_REG_SPILL_BIT
					mem32[val + 0] = a2:32
					a1:32 += 1
					mem32[tmp + 20] = a1:32
				end
				tmp:32 = 0
			until tmp:32 ~= 0

			// Phase 4: Replace remaining 0xFFFFFFFF sentinels with safe physical reg 0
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

// lower_v2(arg0=ShaderLowerDesc*) -> ret0 = code_bytes (>0) or <0 on error
lower_v2:
	do
		let d_in @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if d_in == 0 then
			res = -1
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[72], desc_p: u64, ir2_p: u64, art_p: u64, used_hw: u32, num_sp: u32, op_idx: u64, op_cnt: u64, ops_base: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let ctx_p @ abi.s0, op_p @ abi.s1, rs0 @ abi.s2, rs1 @ abi.s3, rd @ abi.s4
			let res1 @ abi.ret1
			mem64[stack + frame.desc_p] = d_in
			t0 = mem64[d_in + shir.ShaderLowerDesc.ir_ptr]
			mem64[stack + frame.ir2_p] = t0
			t1 = mem64[d_in + shir.ShaderLowerDesc.artifact]
			mem64[stack + frame.art_p] = t1
			if t0 == 0 then
				res = -1
				goto .eu_v2_done
			end
			if t1 == 0 then
				res = -1
				goto .eu_v2_done
			end
			a1:32 = mem32[t0 + shir.ShaderIr2.magic]
			movi @a2:32, shir.SHIR_V2_MAGIC
			if a1:32 ~= a2:32 then
				res = -1
				goto .eu_v2_done
			end
			a1 = mem64[t0 + shir.ShaderIr2.count]
			a2 = mem64[t0 + shir.ShaderIr2.ops]
			if a1 == 0 then
				res = -1
				goto .eu_v2_done
			end
			if a2 == 0 then
				res = -1
				goto .eu_v2_done
			end
			mem64[stack + frame.op_cnt] = a1
			mem64[stack + frame.ops_base] = a2

			a1 = mem64[d_in + shir.ShaderLowerDesc.out_buf]
			a2 = mem64[d_in + shir.ShaderLowerDesc.out_cap]
			if a1 == 0 then
				res = -1
				goto .eu_v2_done
			end
			if a2 <u INSN_BYTES then
				res = -2
				goto .eu_v2_done
			end
			addr_stack @ctx_p, frame.ctx
			mem64[ctx_p + EuV2Ctx.out_base] = a1
			a3 = 0
			mem64[ctx_p + EuV2Ctx.out_pos] = a3
			mem64[ctx_p + EuV2Ctx.out_cap] = a2
			mem32[ctx_p + EuV2Ctx.cf_sp] = a3:32
			mem32[ctx_p + EuV2Ctx.err] = a3:32
			a1:32 = mem32[t0 + shir.ShaderIr2.max_vreg]
			mem32[ctx_p + EuV2Ctx.max_vreg] = a1:32
			a2:32 = mem16[t0 + shir.ShaderIr2.stage]
			mem32[ctx_p + EuV2Ctx.stage] = a2:32
			a2:32 = ISA_XE
			mem32[ctx_p + EuV2Ctx.isa] = a2:32
			a2:32 = mem32[t0 + shir.ShaderIr2.local_x]
			if a2:32 == 0 then
				a2:32 = 1
			end
			mem32[ctx_p + EuV2Ctx.local_x] = a2:32

			// Carve reg_map + intervals + dynamic cf_stack from desc.scratch (ZERO fixed caps!)
			a2:32 = a1:32
			a2 += 1
			a3 = a2
			a3 <<= 2
			a3 += 7
			a3 &= -8                            // rmap_bytes
			rs0 = a2
			rs0 <<= 3                           // iv_bytes
			rs1:32 = mem32[t0 + shir.ShaderIr2.cf_max_depth]
			rs1 += 1
			mem32[ctx_p + EuV2Ctx.cf_cap] = rs1:32
			rd = rs1
			rd <<= 4                            // cf_bytes
			a1 = a3
			a1 += rs0
			a1 += rd
			a2 = mem64[d_in + shir.ShaderLowerDesc.scratch]
			if a2 == 0 then
				res = -2
				goto .eu_v2_done
			end
			t1 = mem64[d_in + shir.ShaderLowerDesc.scratch_bytes]
			if a1 >u t1 then
				res = -2
				goto .eu_v2_done
			end
			mem64[ctx_p + EuV2Ctx.reg_map] = a2
			rs0 += a3
			rs0 += a2
			mem64[ctx_p + EuV2Ctx.cf_stack] = rs0

			// Run linear-scan register allocator (hw_avail = 80 GRFs)
			a0 := t0
			a1:32 = V2_HW_AVAIL
			a3 += a2                            // intervals
			invoke _v2_regalloc
			mem32[stack + frame.used_hw] = res:32
			t0:32 = res1:32
			mem32[stack + frame.num_sp] = t0:32
			t0:32 <<= 2
			mem32[ctx_p + EuV2Ctx.spill_stride] = t0:32
			t1 = mem64[stack + frame.ir2_p]
			mem32[t1 + shir.ShaderIr2.spill_bytes] = t0:32

			// Lower each ShaderIrOp2
			t0 = 0
			mem64[stack + frame.op_idx] = t0
			repeat
				t0 = mem64[stack + frame.op_idx]
				t1 = mem64[stack + frame.op_cnt]
				if t0 >=u t1 then
					break
				end
				a1 = t0
				a1 <<= 4
				a2 = t0
				a2 <<= 2
				a1 += a2
				op_p = mem64[stack + frame.ops_base]
				op_p += a1

				t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
				if t0:32 >=u shir.SH_OP_LOAD_PC_U32 then
					if t0:32 <=u shir.SH_OP_STORE_BDA_U32 then
						a0 := ctx_p
						a1 := op_p
						invoke _v2_emit_bindless
						goto .eu_v2_next
					end
				end

				if t0:32 == shir.SH_OP_END then
					// MOV r112, r0; SEND EOT SFID_THREAD_SPAWNER
					a0 := ctx_p
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = GrfMap.SCR_EOT
					a3:32 = GrfMap.WG_ID
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = SFID_THREAD_SPAWNER | SND_EOT | SND_DST_NULL | SND_SRC1_NULL | SND_NOMASK
					a2:32 = GrfMap.SCR_EOT << 8
					movi @a3:32, DESC_EOT_XE
					invoke _v2_send
				elseif t0:32 == shir.SH_OP_MOV_IMM then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0
					invoke _v2_dst_reg
					rd:32 = res:32
					a0 := ctx_p
					a1:32 = rd:32
					a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
					invoke _v2_mov_imm
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_MOV_REG then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 1
					invoke _v2_dst_reg
					rd:32 = res:32
					a0 := ctx_p
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = rd:32
					a3:32 = rs0:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_MOV_SYS then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					if a3:32 <=u shir.SH_SYS_LOCAL_ID_Z then
						a3:32 += GrfMap.LOCAL_ID
					else
						a3:32 = GrfMap.WG_ID
					end
					a0 := ctx_p
					a1:32 = OP_MOV | (2 << 8)
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_ADD_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x40 | (2 << 8)             // ADD UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_FADD then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x40 | (10 << 8)            // ADD F
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_FMUL then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x41 | (10 << 8)            // MUL F
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_MOV_UNIFORM then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 3
					invoke _v2_dst_reg
					rd:32 = res:32
					a2:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 <<= 2
					a0 := ctx_p
					a1:32 = V2_SCR0 + 2
					invoke _v2_mov_imm
					a0 := ctx_p
					a1:32 = 8                           // r4.2..3 = push_const / uniform VA
					a2:32 = V2_SCR0 + 2
					a3:32 = V2_SCR0
					invoke _v2_a64_base
					a0 := ctx_p
					a1:32 = SFID_UGM | SND_SRC1_NULL
					a2:32 = rd:32
					a2:32 |= V2_SCR0 << 8
					movi @a3:32, DESC_UGM_LOAD_D32
					invoke _v2_send
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_SUB_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x40 | (6 << 8)             // ADD D
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_MUL_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x41 | (2 << 8)             // MUL UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_AND_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x65 | (2 << 8)             // AND UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_OR_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x66 | (2 << 8)             // OR UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_XOR_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= rs0:32
					a3:32 |= 1 << 16
					a0 := ctx_p
					a1:32 = 0x67 | (2 << 8)             // XOR UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_SHL_U32_IMM then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = V2_SCR0 + 1
					a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
					a2:32 &= 31
					invoke _v2_mov_imm
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					movi @a3:32, ((V2_SCR0 + 1) << 8) | (1 << 16)
					a3:32 |= rs0:32
					a0 := ctx_p
					a1:32 = 0x69 | (2 << 8)             // SHL UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_SHR_U32_IMM then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = V2_SCR0 + 1
					a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
					a2:32 &= 31
					invoke _v2_mov_imm
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					movi @a3:32, ((V2_SCR0 + 1) << 8) | (1 << 16)
					a3:32 |= rs0:32
					a0 := ctx_p
					a1:32 = 0x68 | (2 << 8)             // SHR UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_ADD_U32_IMM then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = V2_SCR0 + 1
					a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
					invoke _v2_mov_imm
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 2
					invoke _v2_dst_reg
					rd:32 = res:32
					movi @a3:32, ((V2_SCR0 + 1) << 8) | (1 << 16)
					a3:32 |= rs0:32
					a0 := ctx_p
					a1:32 = 0x40 | (2 << 8)             // ADD UD
					a2:32 = rd:32
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_LOAD_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 3
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = V2_SCR0 + 4
					invoke _v2_dst_reg
					rd:32 = res:32
					a2:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 <<= 4
					a0 := ctx_p
					a1:32 = V2_SCR0 + 2
					invoke _v2_mov_imm
					a0 := ctx_p
					a1:32 = 0
					a2:32 = V2_SCR0 + 2
					a3:32 = V2_SCR0
					invoke _v2_a64_base
					a0 := ctx_p
					a1:32 = SFID_UGM | SND_SRC1_NULL
					movi @a2:32, (V2_SCR0 + 5) | (V2_SCR0 << 8)
					movi @a3:32, DESC_UGM_LOAD_D32
					invoke _v2_send
					a3:32 = rs1:32
					a3:32 <<= 8
					movi @t1:32, (V2_SCR0 + 5) | (1 << 16)
					a3:32 |= t1:32
					a0 := ctx_p
					a1:32 = 0x40 | (2 << 8)
					a2:32 = V2_SCR0
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = SFID_UGM | SND_SRC1_NULL
					a2:32 = rd:32
					a2:32 |= V2_SCR0 << 8
					movi @a3:32, DESC_UGM_LOAD_D32
					invoke _v2_send
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = rd:32
					invoke _v2_store_dst
				elseif t0:32 == shir.SH_OP_STORE_U32 then
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0 + 3
					invoke _v2_load_src
					rs1:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 4
					invoke _v2_load_src
					rd:32 = res:32
					a2:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 <<= 4
					a0 := ctx_p
					a1:32 = V2_SCR0 + 2
					invoke _v2_mov_imm
					a0 := ctx_p
					a1:32 = 0
					a2:32 = V2_SCR0 + 2
					a3:32 = V2_SCR0
					invoke _v2_a64_base
					a0 := ctx_p
					a1:32 = SFID_UGM | SND_SRC1_NULL
					movi @a2:32, (V2_SCR0 + 5) | (V2_SCR0 << 8)
					movi @a3:32, DESC_UGM_LOAD_D32
					invoke _v2_send
					a3:32 = rs1:32
					a3:32 <<= 8
					movi @t1:32, (V2_SCR0 + 5) | (1 << 16)
					a3:32 |= t1:32
					a0 := ctx_p
					a1:32 = 0x40 | (2 << 8)
					a2:32 = V2_SCR0
					invoke _v2_alu2
					a0 := ctx_p
					a1:32 = SFID_UGM | SND_DST_NULL
					a2:32 = rd:32
					a2:32 <<= 16
					a2:32 |= V2_SCR0 << 8
					movi @a3:32, DESC_UGM_STORE_D32
					invoke _v2_send
				elseif t0:32 == shir.SH_OP_SHARED_BYTES then
					t0:32 = 0
				elseif t0:32 == shir.SH_OP_IF then
					t0:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_cap]
					if t0:32 >=u t1:32 then
						t1:32 = 1
						mem32[ctx_p + EuV2Ctx.err] = t1:32
						goto .eu_v2_next
					end
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					// CMP + Xe IF (0x22)
					movi @a1, 0x70 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (COND_NZ << 28)
					movi @t1:32, (2 << 4) | (2 << 8)
					t1 <<= 32
					a1 |= t1
					a2:32 = rs0:32
					a2:32 <<= 8
					movi @t1:32, (1 << 2) | (0x44 << 16)
					a2:32 |= t1:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= t1:32
					a0 := ctx_p
					invoke _v2_emit16
					t0 = mem64[ctx_p + EuV2Ctx.out_pos]
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					a2 = t1
					a2 <<= 4
					a3 = mem64[ctx_p + EuV2Ctx.cf_stack]
					a2 += a3
					a1:32 = CF_IF
					mem32[a2 + 0] = a1:32
					mem32[a2 + 4] = t0:32
					t1:32 += 1
					mem32[ctx_p + EuV2Ctx.cf_sp] = t1:32
					a0 := ctx_p
					movi @a1, 0x22 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (1 << 24)
					a2 = 0
					a3 = 0
					invoke _v2_emit16
				elseif t0:32 == shir.SH_OP_ELSE then
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					if t1:32 == 0 then
						res = -3
						goto .eu_v2_done
					end
					t1:32 -= 1
					a2 = t1
					a2 <<= 4
					a3 = mem64[ctx_p + EuV2Ctx.cf_stack]
					a2 += a3
					rs0:32 = mem32[a2 + 4]              // IF byte offset
					t0 = mem64[ctx_p + EuV2Ctx.out_pos]
					mem32[a2 + 8] = t0:32               // ELSE byte offset
					a1:32 = CF_IF_ELSE
					mem32[a2 + 0] = a1:32
					// Patch IF UIP/JIP -> ELSE + 16
					a3:32 = t0:32
					a3:32 -= rs0:32
					a3:32 += INSN_BYTES
					t0 = mem64[ctx_p + EuV2Ctx.out_base]
					t1 = rs0
					t0 += t1
					mem32[t0 + 12] = a3:32
					a0 := ctx_p
					movi @a1, 0x24 | (0x01 << 8) | (ExecSize.SIMD8 << 16)
					a2 = 0
					a3 = 0
					invoke _v2_emit16
				elseif t0:32 == shir.SH_OP_ENDIF then
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					if t1:32 == 0 then
						res = -3
						goto .eu_v2_done
					end
					t1:32 -= 1
					mem32[ctx_p + EuV2Ctx.cf_sp] = t1:32
					a2 = t1
					a2 <<= 4
					a3 = mem64[ctx_p + EuV2Ctx.cf_stack]
					a2 += a3
					rs1:32 = mem32[a2 + 0]
					if rs1:32 == CF_IF_ELSE then
						rs0:32 = mem32[a2 + 8]
					else
						rs0:32 = mem32[a2 + 4]
					end
					t0 = mem64[ctx_p + EuV2Ctx.out_pos]
					a3:32 = t0:32
					a3:32 -= rs0:32
					t0 = mem64[ctx_p + EuV2Ctx.out_base]
					t1 = rs0
					t0 += t1
					mem32[t0 + 12] = a3:32
					a0 := ctx_p
					movi @a1, 0x25 | (0x01 << 8) | (ExecSize.SIMD8 << 16)
					a2 = 0
					a3 = 0
					invoke _v2_emit16
				elseif t0:32 == shir.SH_OP_WHILE_BEGIN then
					t0:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_cap]
					if t0:32 >=u t1:32 then
						t1:32 = 1
						mem32[ctx_p + EuV2Ctx.err] = t1:32
						goto .eu_v2_next
					end
					t0 = mem64[ctx_p + EuV2Ctx.out_pos]
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					a2 = t1
					a2 <<= 4
					a3 = mem64[ctx_p + EuV2Ctx.cf_stack]
					a2 += a3
					a1:32 = CF_WHILE
					mem32[a2 + 0] = a1:32
					mem32[a2 + 12] = t0:32              // loop header byte offset
					t1:32 += 1
					mem32[ctx_p + EuV2Ctx.cf_sp] = t1:32
				elseif t0:32 == shir.SH_OP_WHILE_COND then
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					if t1:32 == 0 then
						res = -3
						goto .eu_v2_done
					end
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = V2_SCR0
					invoke _v2_load_src
					rs0:32 = res:32
					a0 := ctx_p
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = V2_SCR0 + 1
					invoke _v2_load_src
					rs1:32 = res:32
					movi @a1, 0x70 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (COND_L << 28)
					movi @t1:32, (2 << 4) | (2 << 8)
					t1 <<= 32
					a1 |= t1
					a2:32 = rs0:32
					a2:32 <<= 8
					movi @t1:32, (1 << 2) | (0x44 << 16)
					a2:32 |= t1:32
					a3:32 = rs1:32
					a3:32 <<= 8
					a3:32 |= t1:32
					a0 := ctx_p
					invoke _v2_emit16
					t0 = mem64[ctx_p + EuV2Ctx.out_pos]
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					t1:32 -= 1
					a2 = t1
					a2 <<= 4
					a3 = mem64[ctx_p + EuV2Ctx.cf_stack]
					a2 += a3
					mem32[a2 + 4] = t0:32               // BREAK byte offset
					a0 := ctx_p
					movi @a1, 0x28 | (0x01 << 8) | (ExecSize.SIMD8 << 16) | (1 << 24) | (1 << 20)
					a2 = 0
					a3 = 0
					invoke _v2_emit16
				elseif t0:32 == shir.SH_OP_WHILE_END then
					t1:32 = mem32[ctx_p + EuV2Ctx.cf_sp]
					if t1:32 == 0 then
						res = -3
						goto .eu_v2_done
					end
					t1:32 -= 1
					mem32[ctx_p + EuV2Ctx.cf_sp] = t1:32
					a2 = t1
					a2 <<= 4
					a3 = mem64[ctx_p + EuV2Ctx.cf_stack]
					a2 += a3
					rs0:32 = mem32[a2 + 4]              // BREAK byte offset
					rs1:32 = mem32[a2 + 12]             // loop header byte offset
					t0 = mem64[ctx_p + EuV2Ctx.out_pos]
					a3:32 = rs1:32
					a3:32 -= t0:32                      // back-edge JIP
					a0 := ctx_p
					movi @a1, 0x27 | (0x01 << 8) | (ExecSize.SIMD8 << 16)
					a2 = 0
					invoke _v2_emit16
					// Patch BREAK JIP -> here
					t0 = mem64[ctx_p + EuV2Ctx.out_pos]
					a3:32 = t0:32
					a3:32 -= rs0:32
					t0 = mem64[ctx_p + EuV2Ctx.out_base]
					t1 = rs0
					t0 += t1
					mem32[t0 + 12] = a3:32
				elseif t0:32 == shir.SH_OP_BARRIER then
					a0 := ctx_p
					a1:32 = SFID_GATEWAY | SND_DST_NULL | SND_SRC1_NULL | SND_NOMASK
					a2:32 = GrfMap.SCR_BAR << 8
					movi @a3:32, DESC_GTWY_BARRIER
					invoke _v2_send
				else
					// Explicit error (-3) on unsupported opcode — NEVER emit silent NOP!
					res = -3
					goto .eu_v2_done
				end

				.eu_v2_next:
				t0:32 = mem32[ctx_p + EuV2Ctx.err]
				if t0:32 ~= 0 then
					res = -2
					goto .eu_v2_done
				end
				t0 = mem64[stack + frame.op_idx]
				t0 += 1
				mem64[stack + frame.op_idx] = t0
				t1 = mem64[stack + frame.op_cnt]
			until t0 >=u t1

			// Align code stream to 64-byte CODE_ALIGN with NOPs
			repeat
				t0 = mem64[ctx_p + EuV2Ctx.out_pos]
				t1 = t0
				t1 &= CODE_ALIGN - 1
				if t1 == 0 then
					break
				end
				a0 := ctx_p
				a1 = OP_NOP
				a2 = 0
				a3 = 0
				invoke _v2_emit16
				t0:32 = mem32[ctx_p + EuV2Ctx.err]
				if t0:32 ~= 0 then
					res = -2
					goto .eu_v2_done
				end
				t0 = 0
			until t0 ~= 0

			// Populate ShaderArtifact
			a0 = mem64[stack + frame.art_p]
			t0 = mem64[ctx_p + EuV2Ctx.out_pos]
			mem64[a0 + shir.ShaderArtifact.code_bytes] = t0
			t1 = t0
			t1 >>= 4                            // instr_units = code_bytes / 16
			mem32[a0 + shir.ShaderArtifact.instr_units] = t1:32
			a1:32 = mem32[stack + frame.used_hw]
			a1:32 += GrfMap.VREG0 + 16          // r0..r15 + coalesced GRFs + scratch/EOT
			if a1:32 >u 128 then
				a1:32 = 128
			end
			mem32[a0 + shir.ShaderArtifact.full_regs] = a1:32
			a1:32 = 16
			mem32[a0 + shir.ShaderArtifact.const_vec4s] = a1:32
			a1:32 = 0
			mem32[a0 + shir.ShaderArtifact.buf_cbase] = a1:32
			a1:32 = 2                           // r4.2..3 = push_const_va
			mem32[a0 + shir.ShaderArtifact.user_cbase] = a1:32
			a2 = mem64[stack + frame.ir2_p]
			a1:32 = mem32[a2 + shir.ShaderIr2.cf_max_depth]
			a1:32 &= 0x7f
			a3:32 = mem16[a2 + shir.ShaderIr2.stage]
			a3:32 <<= 8
			a1:32 |= a3:32
			a3:32 = mem32[stack + frame.num_sp]
			if a3:32 ~= 0 then
				a1:32 |= 1 << 16                // bit 16 = spilled
			end
			movi @a3:32, ISA_XE << 24
			a1:32 |= a3:32
			mem32[a0 + shir.ShaderArtifact.flags] = a1:32
			res := t0
			.eu_v2_done:
		end
		ret
	end

end
