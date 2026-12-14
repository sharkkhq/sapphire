// std/gpu/intel/eu.asm — Layer 1: Intel Gen12/Xe 128-bit EU ISA Encoder & Portable ShaderIr Lowerer
// Dependencies: Layer 0 (std/gpu/types.asm), Layer 1 (std/gpu/shader_ir.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Matches Intel GED Gen12/XeHPG 128-bit instruction layout:
//   DW0: opcode[6:0], swsb[15:8], exec_size[18:16], condmod/math_fc[23:20], pred_ctrl[27:24], pred_inv[28], sat[31]
//   DW1: EOT[2] (SEND), dst_type[7:4], src0_is_imm[14], src1_is_imm[15],
//        dst_hstride[17:16], dst_rf[18], dst_reg[31:24]
//   DW2: src0_type[3:0], src0_mod[5:4], src0_rf[6], src0_reg[15:8], src0_subreg[20:16], SFID[31:28] (SEND)
//   DW3: src1_type[3:0], src1_mod[5:4], src1_rf[6], src1_reg[15:8], src2_reg[23:16] (3-src) / imm32 / SEND desc

module_version 1, 0, 0

import "../types.asm" as gt
import "../shader_ir.asm" as shir

// ============================================================================
// Gen12/Xe EU 128-bit Instruction Bitfield Constants
// ============================================================================

INSN_BYTES = 16
CODE_ALIGN = 64

// Gen12+ EU Opcodes (DW0 bits [6:0])
OP_ILLEGAL = 0x00
OP_SYNC    = 0x01
OP_JMPI    = 0x20
OP_IF      = 0x22
OP_ELSE    = 0x24
OP_ENDIF   = 0x25
OP_WHILE   = 0x27
OP_BREAK   = 0x28
OP_SEND    = 0x31
OP_MATH    = 0x38
OP_ADD     = 0x40
OP_MUL     = 0x41
OP_RNDD    = 0x45
OP_MAD     = 0x5b
OP_NOP     = 0x60
OP_MOV     = 0x61
OP_SEL     = 0x62
BIT_AND    = 0x65
BIT_OR     = 0x66
BIT_XOR    = 0x67
SHIFT_SHR  = 0x68
SHIFT_SHL  = 0x69
SHIFT_ASR  = 0x6a
OP_CMP     = 0x70

// Gen12/Xe Software Scoreboard (SWSB) Encodings (DW0 bits [15:8])
SWSB_SHIFT     = 8
SWSB_NONE      = 0x00
SWSB_ALU_D1    = 0x01 // @1: in-order ALU pipe distance 1
SWSB_SBID_0    = 0x10 // $0: assign out-of-order SBID token 0 (SEND / MATH)
SWSB_WAIT_DST0 = 0x20 // $0.dst: wait for SBID 0 writeback before reading dst
SWSB_WAIT_SRC0 = 0x30 // $0.src: wait for SBID 0 source read before overwriting src

// Gen12/Xe Conditional Modifiers (DW0 bits [23:20]) & Math Function Control
COND_NONE = 0 // advise:ignore enum-opportunity
COND_Z    = 1 // ==
COND_NZ   = 2 // !=
COND_G    = 3 // >
COND_GE   = 4 // >=
COND_L    = 5 // <
COND_LE   = 6 // <=

MATH_INV  = 1 // advise:ignore enum-opportunity (1.0 / x)
MATH_LOG  = 2 // log2(x)
MATH_EXP  = 3 // exp2(x)
MATH_SQRT = 4 // sqrt(x)
MATH_RSQ  = 5 // rsqrt(x)
MATH_SIN  = 6 // sin(x)
MATH_COS  = 7 // cos(x)

// Execution Size (DW0 bits [18:16])
enum ExecSize
	SIMD1 = 0
	SIMD2 = 1
	SIMD4 = 2
	SIMD8 = 3
	SIMD16 = 4
	SIMD32 = 5
end

// Gen12/Xe ALU DW0 / DW1 / DW2 / DW3 Bitfield Masks
DW0_COND_SHIFT   = 20
DW0_PRED_NORMAL  = 1 << 24
DW0_PRED_INV     = 1 << 28
DW0_SAT          = 1 << 31
DW1_SRC0_IS_IMM  = 1 << 14
DW1_SRC1_IS_IMM  = 1 << 15
DW1_DST_HSTRIDE1 = 1 << 16
DW1_DST_RF_GRF   = 1 << 18
DW2_SRC0_ABS     = 1 << 4
DW2_SRC0_NEGATE  = 1 << 5
DW2_SRC0_RF_GRF  = 1 << 6
DW3_SRC1_NEGATE  = 1 << 5
DW3_SRC1_RF_GRF  = 1 << 6

// Caller opcode_flags helpers for encode_alu_reg / encode_alu_imm
ALU_TYPE_SHIFT    = 8
ALU_FLAG_NEG_SRC1 = 1 << 12
ALU_FLAG_NEG_SRC0 = 1 << 13
ALU_FLAG_ABS_SRC0 = 1 << 14
ALU_FLAG_SAT      = 1 << 15
ALU_COND_SHIFT    = 16 // 4-bit condmod or math_fc in opcode_flags[19:16]
ALU_FLAG_PRED     = 1 << 20
ALU_FLAG_PRED_INV = 1 << 21
ALU_SWSB_SHIFT    = 24 // 8-bit SWSB in opcode_flags[31:24]

// Data Type Encodings (DW1[7:4], DW2[3:0], DW3[3:0])
enum DataType
	UD = 0
	D = 1
	UW = 2
	W = 3
	F = 8
	UQ = 10
end

// Shared Function IDs for SEND (DW2 bits [31:28]) & End-Of-Thread (DW1 bit 2)
SFID_NULL           = 0x0
SFID_SAMPLER        = 0x2
SFID_GATEWAY        = 0x3
SFID_THREAD_SPAWNER = 0x7
SFID_SLM            = 0xc
SFID_UGM            = 0xf
SEND_DW1_EOT        = 1 << 2
SEND_FLAG_EOT       = 1 << 8
SEND_SWSB_SHIFT     = 16

// Gen12/Xe LSC / UGM / SLM & Thread Spawner Message Descriptors (DW3)
UGM_LOAD_D32         = 0x02100000 // A64 stateless untyped D32 load (1 reg resp, 2 reg A64 addr)
UGM_STORE_D32        = 0x02100004 // A64 stateless untyped D32 store (0 reg resp, A64 addr + data)
SLM_LOAD_D32         = 0x02100080 // SLM untyped D32 load (1 reg resp, 1 reg offset)
SLM_STORE_D32        = 0x02100084 // SLM untyped D32 store (0 reg resp, offset + data)
GATEWAY_BARRIER_DESC = 0x02000004 // workgroup signal barrier
TS_EOT_DESC          = 0x02000010 // thread spawner dereference / end-of-thread

// Compute GRF Register Map (128 GRFs available on Gen12/Xe)
enum GrfMap
	WG_ID = 0     // r0.1=wg_id.x, r0.6=wg_id.y, r0.7=wg_id.z
	LOCAL_ID = 1  // r1=local_id.x, r2=local_id.y, r3=local_id.z
	BUF_BASE = 4  // r4..r7: 4x 64-bit buffer base GPU VAs (UQ)
	UNIF = 8      // r8..r15: 64x 32-bit scalar uniforms (8 GRFs x 8 dwords)
	VREG0 = 16    // r16..r79: 64 portable virtual registers (SIMD8 = 1 GRF each)
	SCR_ADDR = 80 // r80..r81: 2 GRFs for SIMD8 64-bit A64 UQ addresses
	SCR_DATA = 82 // r82: store payload data GRF
	SCR_TMP = 83  // r83: scratch temporary GRF 0
	SCR_TMP2 = 84 // r84: scratch temporary GRF 1
end
MAX_VREG = 64
MAX_BUFS = 4
CF_MAX   = 16

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function encode_nop(out_ptr: *u32)
contract encode_nop
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode_alu_reg(out_ptr: *u32, opcode_flags: u32, exec_size: u32, dst_reg: u32, src0_reg: u32, src1_reg: u32)
contract encode_alu_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode_alu_imm(out_ptr: *u32, opcode_flags: u32, exec_size: u32, dst_reg: u32, src0_reg: u32, imm32: u32)
contract encode_alu_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode_send(out_ptr: *u32, sfid_flags: u32, exec_size: u32, dst_reg: u32, src0_reg: u32, desc: u32)
contract encode_send
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function lower(ir: *const u8, out_buf: *u8, cap_bytes: u64, out_art: *u8): i64
contract lower
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit eu.text`)
// ============================================================================

region text, align=16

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

encode_alu_reg:
	do
		let out @ abi.arg0, op @ abi.arg1, esz @ abi.arg2
		let dst @ abi.arg3, src0 @ abi.arg4, src1 @ abi.arg5
		let dw @ abi.t0, tmp @ abi.t1
		// DW0: opcode[6:0] | swsb[15:8] | exec_size[18:16] | condmod[23:20] | pred[27:24] | pred_inv[28] | sat[31]
		dw := op
		dw = dw & 0x7f
		tmp := op
		tmp = tmp >> ALU_SWSB_SHIFT
		tmp = tmp & 0xff
		tmp = tmp << SWSB_SHIFT
		dw = dw | tmp
		tmp := esz
		tmp = tmp & 7
		tmp = tmp << 16
		dw = dw | tmp
		tmp := op
		tmp = tmp >> ALU_COND_SHIFT
		tmp = tmp & 0xf
		tmp = tmp << DW0_COND_SHIFT
		dw = dw | tmp
		tmp := op
		tmp = tmp & ALU_FLAG_PRED
		if tmp ~= 0 then
			movi @tmp, DW0_PRED_NORMAL
			dw = dw | tmp
		end
		tmp := op
		tmp = tmp & ALU_FLAG_PRED_INV
		if tmp ~= 0 then
			movi @tmp, DW0_PRED_INV
			dw = dw | tmp
		end
		tmp := op
		tmp = tmp & ALU_FLAG_SAT
		if tmp ~= 0 then
			movi @tmp, DW0_SAT
			dw = dw | tmp
		end
		mem32[out] = dw
		// DW1: dst_type[7:4] | dst_hstride1[17:16] | dst_rf_grf[18] | dst_reg[31:24]
		dw := op
		dw = dw >> ALU_TYPE_SHIFT
		dw = dw & 0xf
		dw = dw << 4
		movi @tmp, DW1_DST_HSTRIDE1 | DW1_DST_RF_GRF
		dw = dw | tmp
		tmp := dst
		tmp = tmp & 0xff
		tmp = tmp << 24
		dw = dw | tmp
		mem32[out + 4] = dw
		// DW2: src0_type[3:0] | src0_abs[4] | src0_neg[5] | src0_rf_grf[6] | src0_reg[15:8] | src0_subreg[20:16]
		// src0[7:0] = reg, src0[12:8] = subreg byte offset (0..31)
		dw := op
		dw = dw >> ALU_TYPE_SHIFT
		dw = dw & 0xf
		dw = dw | DW2_SRC0_RF_GRF
		tmp := op
		tmp = tmp & ALU_FLAG_ABS_SRC0
		if tmp ~= 0 then
			dw = dw | DW2_SRC0_ABS
		end
		tmp := op
		tmp = tmp & ALU_FLAG_NEG_SRC0
		if tmp ~= 0 then
			dw = dw | DW2_SRC0_NEGATE
		end
		tmp := src0
		tmp = tmp & 0xff
		tmp = tmp << 8
		dw = dw | tmp
		tmp := src0
		tmp = tmp >> 8
		tmp = tmp & 0x1f
		tmp = tmp << 16
		dw = dw | tmp
		mem32[out + 8] = dw
		// DW3: src1_type[3:0] | src1_neg[5] | src1_rf_grf[6] | src1_reg[15:8] | src2_reg[23:16]
		// src1[7:0] = src1_reg, src1[15:8] = src2_reg (for 3-src OP_MAD)
		dw := op
		dw = dw >> ALU_TYPE_SHIFT
		dw = dw & 0xf
		dw = dw | DW3_SRC1_RF_GRF
		tmp := op
		tmp = tmp & ALU_FLAG_NEG_SRC1
		if tmp ~= 0 then
			dw = dw | DW3_SRC1_NEGATE
		end
		tmp := src1
		tmp = tmp & 0xff
		tmp = tmp << 8
		dw = dw | tmp
		tmp := src1
		tmp = tmp >> 8
		tmp = tmp & 0xff
		tmp = tmp << 16
		dw = dw | tmp
		mem32[out + 12] = dw
		ret
	end

encode_alu_imm:
	do
		let out @ abi.arg0, op @ abi.arg1, esz @ abi.arg2
		let dst @ abi.arg3, src0 @ abi.arg4, imm @ abi.arg5
		let dw @ abi.t0, tmp @ abi.t1
		// DW0: opcode[6:0] | swsb[15:8] | exec_size[18:16] | condmod[23:20] | pred[27:24] | pred_inv[28] | sat[31]
		dw := op
		dw = dw & 0x7f
		tmp := op
		tmp = tmp >> ALU_SWSB_SHIFT
		tmp = tmp & 0xff
		tmp = tmp << SWSB_SHIFT
		dw = dw | tmp
		tmp := esz
		tmp = tmp & 7
		tmp = tmp << 16
		dw = dw | tmp
		tmp := op
		tmp = tmp >> ALU_COND_SHIFT
		tmp = tmp & 0xf
		tmp = tmp << DW0_COND_SHIFT
		dw = dw | tmp
		tmp := op
		tmp = tmp & ALU_FLAG_PRED
		if tmp ~= 0 then
			movi @tmp, DW0_PRED_NORMAL
			dw = dw | tmp
		end
		tmp := op
		tmp = tmp & ALU_FLAG_PRED_INV
		if tmp ~= 0 then
			movi @tmp, DW0_PRED_INV
			dw = dw | tmp
		end
		tmp := op
		tmp = tmp & ALU_FLAG_SAT
		if tmp ~= 0 then
			movi @tmp, DW0_SAT
			dw = dw | tmp
		end
		mem32[out] = dw
		// DW1: dst_type[7:4] | src0_is_imm[14] (1-src MOV) or src1_is_imm[15] (2-src) | hstride1 | grf | dst_reg[31:24]
		dw := op
		dw = dw >> ALU_TYPE_SHIFT
		dw = dw & 0xf
		dw = dw << 4
		movi @tmp, DW1_DST_HSTRIDE1 | DW1_DST_RF_GRF
		dw = dw | tmp
		tmp := op
		tmp = tmp & 0x7f
		if tmp == OP_MOV then
			movi @tmp, DW1_SRC0_IS_IMM
			dw = dw | tmp
		else
			movi @tmp, DW1_SRC1_IS_IMM
			dw = dw | tmp
		end
		tmp := dst
		tmp = tmp & 0xff
		tmp = tmp << 24
		dw = dw | tmp
		mem32[out + 4] = dw
		// DW2: src0_type[3:0] | src0_rf_grf[6] | src0_reg[15:8] (0 for 1-src MOV imm)
		tmp := op
		tmp = tmp & 0x7f
		if tmp == OP_MOV then
			dw = 0
		else
			dw := op
			dw = dw >> ALU_TYPE_SHIFT
			dw = dw & 0xf
			dw = dw | DW2_SRC0_RF_GRF
			tmp := src0
			tmp = tmp & 0xff
			tmp = tmp << 8
			dw = dw | tmp
		end
		mem32[out + 8] = dw
		// DW3: imm32
		mem32[out + 12] = imm
		ret
	end

encode_send:
	do
		let out @ abi.arg0, sfid @ abi.arg1, esz @ abi.arg2
		let dst @ abi.arg3, src0 @ abi.arg4, desc @ abi.arg5
		let dw @ abi.t0, tmp @ abi.t1
		// DW0: OP_SEND[6:0] | swsb[15:8] | exec_size[18:16]
		dw = OP_SEND
		tmp := sfid
		tmp = tmp >> SEND_SWSB_SHIFT
		tmp = tmp & 0xff
		if tmp == 0 then
			tmp = SWSB_SBID_0
		end
		tmp = tmp << SWSB_SHIFT
		dw = dw | tmp
		tmp := esz
		tmp = tmp & 7
		tmp = tmp << 16
		dw = dw | tmp
		mem32[out] = dw
		// DW1: EOT[2] | dst_rf_grf[18] | dst_reg[31:24]
		movi @dw, DW1_DST_RF_GRF
		tmp := sfid
		tmp = tmp & SEND_FLAG_EOT
		if tmp ~= 0 then
			dw = dw | SEND_DW1_EOT
		end
		tmp := dst
		tmp = tmp & 0xff
		tmp = tmp << 24
		dw = dw | tmp
		mem32[out + 4] = dw
		// DW2: src0_reg[15:8] | SFID[31:28]
		dw := src0
		dw = dw & 0xff
		dw = dw << 8
		tmp := sfid
		tmp = tmp & 0xf
		tmp = tmp << 28
		dw = dw | tmp
		mem32[out + 8] = dw
		// DW3: message descriptor
		mem32[out + 12] = desc
		ret
	end

lower:
	do
		let p_ir @ abi.arg0, p_out @ abi.arg1, cap @ abi.arg2, p_art @ abi.arg3
		let arg_dst @ abi.arg3, arg_src0 @ abi.arg4, arg_src1 @ abi.arg5
		let ir @ abi.s0, out_base @ abi.s1, cur @ abi.s2, idx @ abi.s3, count @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(cap_b: u64, art_p: u64, ops_p: u64, has_eot: u64, max_vreg: u64, pend_swsb: u64, cf_depth: u64, tmp_a: u64, tmp_b: u64, cf_off: u32[16], cf_kind: u32[16]), align 16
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
			if cap <u CODE_ALIGN then
				res = gt.GPU_ERR_OVERFLOW
				goto .done
			end

			ir := p_ir
			out_base := p_out
			mem64[stack + frame.cap_b] = cap
			mem64[stack + frame.art_p] = p_art

			t0 = mem64[ir + shir.ShaderIr.ops]
			count = mem64[ir + shir.ShaderIr.count]
			t1 = mem64[ir + shir.ShaderIr.cap]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if count >u t1 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			mem64[stack + frame.ops_p] = t0
			t0 = 0
			mem64[stack + frame.has_eot] = t0
			mem64[stack + frame.max_vreg] = t0
			mem64[stack + frame.cf_depth] = t0
			t0 = SWSB_ALU_D1
			mem64[stack + frame.pend_swsb] = t0
			cur = 0
			idx = 0

			while idx <u count do
				t0 = mem64[stack + frame.ops_p]
				t1 := idx
				t1 = t1 << 3
				t0 = t0 + t1

				t1 = mem8[t0 + shir.ShaderIrOp.op]
				arg_dst = mem8[t0 + shir.ShaderIrOp.dst]
				arg_src0 = mem8[t0 + shir.ShaderIrOp.src0]
				arg_src1 = mem8[t0 + shir.ShaderIrOp.src1]

				// Require at least 16 bytes for single-insn ops
				cap = mem64[stack + frame.cap_b]
				p_out := cur
				p_out = p_out + INSN_BYTES
				if p_out >u cap then
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				p_ir := out_base
				p_ir = p_ir + cur
				cap = ExecSize.SIMD8

				match t1
					when shir.SH_OP_SHARED_BYTES then
						t1 = mem32[t0 + shir.ShaderIrOp.imm32]
						movi @t0, shir.SH_MAX_SHARED_BYTES
						if t1 >u t0 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
					when shir.SH_OP_END then
						t0 = mem64[stack + frame.cf_depth]
						if t0 ~= 0 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << SEND_SWSB_SHIFT
						movi @p_out, SFID_THREAD_SPAWNER | SEND_FLAG_EOT
						p_out = p_out | t1
						arg_dst = 0
						arg_src0 = GrfMap.WG_ID
						movi @arg_src1, TS_EOT_DESC
						invoke encode_send
						cur = cur + INSN_BYTES
						t0 = 1
						mem64[stack + frame.has_eot] = t0
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_MOV_IMM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = OP_MOV
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_MOV_REG then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = OP_MOV
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_MOV_UNIFORM then
						// Bug 1 fix: exact scalar broadcast from GrfMap.UNIF + (slot >> 3), subreg = (slot & 7) << 2
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u shir.UNIF_MAX then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t0 := arg_src0
						t0 = t0 & 7
						t0 = t0 << 10 // (slot & 7) * 4 placed at src0[12:8]
						arg_src0 = arg_src0 >> 3
						arg_src0 = arg_src0 + GrfMap.UNIF
						arg_src0 = arg_src0 | t0
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = OP_MOV
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_MOV_SYS then
						// Bug 2 fix: handle .x/.y/.z for local_id, wg_id, and global_id = wg_id * local_size + local_id
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u shir.SH_SYS_COMPUTE_COUNT then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						if arg_src0 <u 3 then
							// local_id.x/y/z -> r1/r2/r3
							t1 = mem64[stack + frame.pend_swsb]
							t1 = t1 << ALU_SWSB_SHIFT
							p_out = OP_MOV
							p_out = p_out | t1
							arg_dst = arg_dst + GrfMap.VREG0
							arg_src0 = arg_src0 + GrfMap.LOCAL_ID
							arg_src1 = 0
							invoke encode_alu_reg
							cur = cur + INSN_BYTES
						elseif arg_src0 <u 6 then
							// wg_id.x/y/z -> r0.1 (byte 4), r0.6 (byte 24), r0.7 (byte 28)
							if arg_src0 == 3 then
								t0 = 4 << 8
							elseif arg_src0 == 4 then
								t0 = 24 << 8
							else
								t0 = 28 << 8
							end
							t1 = mem64[stack + frame.pend_swsb]
							t1 = t1 << ALU_SWSB_SHIFT
							p_out = OP_MOV
							p_out = p_out | t1
							arg_dst = arg_dst + GrfMap.VREG0
							arg_src0 = GrfMap.WG_ID
							arg_src0 = arg_src0 | t0
							arg_src1 = 0
							invoke encode_alu_reg
							cur = cur + INSN_BYTES
						else
							// global_id.x/y/z = wg_id.<d> * local_<d> + local_id.<d> (3 insns = 48B)
							t0 = mem64[stack + frame.cap_b]
							t1 := cur
							t1 = t1 + 48
							if t1 >u t0 then
								res = gt.GPU_ERR_OVERFLOW
								goto .done
							end
							mem64[stack + frame.tmp_a] = arg_dst
							t0 := arg_src0
							t0 = t0 - 6
							mem64[stack + frame.tmp_b] = t0 // dim = 0/1/2
							// 1. mov SCR_TMP, r0.<wg_subreg>
							if t0 == 0 then
								arg_src0 = GrfMap.WG_ID | (4 << 8)
							elseif t0 == 1 then
								arg_src0 = GrfMap.WG_ID | (24 << 8)
							else
								arg_src0 = GrfMap.WG_ID | (28 << 8)
							end
							t1 = mem64[stack + frame.pend_swsb]
							t1 = t1 << ALU_SWSB_SHIFT
							p_out = OP_MOV
							p_out = p_out | t1
							arg_dst = GrfMap.SCR_TMP
							arg_src1 = 0
							invoke encode_alu_reg
							cur = cur + INSN_BYTES
							// 2. mul SCR_TMP, SCR_TMP, local_<dim>
							t0 = mem64[stack + frame.tmp_b]
							if t0 == 0 then
								arg_src1 = mem32[ir + shir.ShaderIr.local_x]
							elseif t0 == 1 then
								arg_src1 = mem32[ir + shir.ShaderIr.local_y]
							else
								arg_src1 = mem32[ir + shir.ShaderIr.local_z]
							end
							p_ir := out_base
							p_ir = p_ir + cur
							movi @p_out, OP_MUL | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
							cap = ExecSize.SIMD8
							arg_dst = GrfMap.SCR_TMP
							arg_src0 = GrfMap.SCR_TMP
							invoke encode_alu_imm
							cur = cur + INSN_BYTES
							// 3. add dst, SCR_TMP, LOCAL_ID + dim
							p_ir := out_base
							p_ir = p_ir + cur
							movi @p_out, OP_ADD | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
							cap = ExecSize.SIMD8
							arg_dst = mem64[stack + frame.tmp_a]
							arg_dst = arg_dst + GrfMap.VREG0
							arg_src0 = GrfMap.SCR_TMP
							arg_src1 = mem64[stack + frame.tmp_b]
							arg_src1 = arg_src1 + GrfMap.LOCAL_ID
							invoke encode_alu_reg
							cur = cur + INSN_BYTES
						end
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_ADD_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = OP_ADD
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_SUB_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_ADD | ALU_FLAG_NEG_SRC1
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_FADD then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_ADD | (DataType.F << ALU_TYPE_SHIFT)
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_FSUB then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_ADD | (DataType.F << ALU_TYPE_SHIFT) | ALU_FLAG_NEG_SRC1
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_MUL_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = OP_MUL
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_FMUL then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_MUL | (DataType.F << ALU_TYPE_SHIFT)
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_FMA then
						// Bug 3 fix: true 3-source OP_MAD using src0, src1, AND imm32 (src2 in arg_src1[15:8])
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem32[t0 + shir.ShaderIrOp.imm32]
						if t0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t0 = t0 + GrfMap.VREG0
						t0 = t0 << 8
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_MAD | (DataType.F << ALU_TYPE_SHIFT)
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						arg_src1 = arg_src1 | t0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem64[stack + frame.max_vreg]
						if arg_dst >u t0 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						if t1 == shir.SH_OP_FMIN then
							movi @p_out, OP_SEL | (DataType.F << ALU_TYPE_SHIFT) | (COND_L << ALU_COND_SHIFT)
						elseif t1 == shir.SH_OP_FMAX then
							movi @p_out, OP_SEL | (DataType.F << ALU_TYPE_SHIFT) | (COND_G << ALU_COND_SHIFT)
						elseif t1 == shir.SH_OP_MIN_U32 then
							movi @p_out, OP_SEL | (DataType.UD << ALU_TYPE_SHIFT) | (COND_L << ALU_COND_SHIFT)
						elseif t1 == shir.SH_OP_MAX_U32 then
							movi @p_out, OP_SEL | (DataType.UD << ALU_TYPE_SHIFT) | (COND_G << ALU_COND_SHIFT)
						elseif t1 == shir.SH_OP_MIN_S32 then
							movi @p_out, OP_SEL | (DataType.D << ALU_TYPE_SHIFT) | (COND_L << ALU_COND_SHIFT)
						else
							movi @p_out, OP_SEL | (DataType.D << ALU_TYPE_SHIFT) | (COND_G << ALU_COND_SHIFT)
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_FNEG, shir.SH_OP_FABS, shir.SH_OP_FSAT, shir.SH_OP_FFLOOR then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem64[stack + frame.max_vreg]
						if arg_dst >u t0 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						if t1 == shir.SH_OP_FNEG then
							movi @p_out, OP_MOV | (DataType.F << ALU_TYPE_SHIFT) | ALU_FLAG_NEG_SRC0
						elseif t1 == shir.SH_OP_FABS then
							movi @p_out, OP_MOV | (DataType.F << ALU_TYPE_SHIFT) | ALU_FLAG_ABS_SRC0
						elseif t1 == shir.SH_OP_FSAT then
							movi @p_out, OP_MOV | (DataType.F << ALU_TYPE_SHIFT) | ALU_FLAG_SAT
						else
							movi @p_out, OP_RNDD | (DataType.F << ALU_TYPE_SHIFT)
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_FRCP, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FSIN, shir.SH_OP_FCOS then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem64[stack + frame.max_vreg]
						if arg_dst >u t0 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						if t1 == shir.SH_OP_FRCP then
							movi @p_out, OP_MATH | (DataType.F << ALU_TYPE_SHIFT) | (MATH_INV << ALU_COND_SHIFT) | (SWSB_SBID_0 << ALU_SWSB_SHIFT)
						elseif t1 == shir.SH_OP_FRSQ then
							movi @p_out, OP_MATH | (DataType.F << ALU_TYPE_SHIFT) | (MATH_RSQ << ALU_COND_SHIFT) | (SWSB_SBID_0 << ALU_SWSB_SHIFT)
						elseif t1 == shir.SH_OP_FSQRT then
							movi @p_out, OP_MATH | (DataType.F << ALU_TYPE_SHIFT) | (MATH_SQRT << ALU_COND_SHIFT) | (SWSB_SBID_0 << ALU_SWSB_SHIFT)
						elseif t1 == shir.SH_OP_FEXP2 then
							movi @p_out, OP_MATH | (DataType.F << ALU_TYPE_SHIFT) | (MATH_EXP << ALU_COND_SHIFT) | (SWSB_SBID_0 << ALU_SWSB_SHIFT)
						elseif t1 == shir.SH_OP_FLOG2 then
							movi @p_out, OP_MATH | (DataType.F << ALU_TYPE_SHIFT) | (MATH_LOG << ALU_COND_SHIFT) | (SWSB_SBID_0 << ALU_SWSB_SHIFT)
						elseif t1 == shir.SH_OP_FSIN then
							movi @p_out, OP_MATH | (DataType.F << ALU_TYPE_SHIFT) | (MATH_SIN << ALU_COND_SHIFT) | (SWSB_SBID_0 << ALU_SWSB_SHIFT)
						else
							movi @p_out, OP_MATH | (DataType.F << ALU_TYPE_SHIFT) | (MATH_COS << ALU_COND_SHIFT) | (SWSB_SBID_0 << ALU_SWSB_SHIFT)
						end
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_WAIT_DST0
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_U32_TO_F32, shir.SH_OP_F32_TO_U32, shir.SH_OP_S32_TO_F32, shir.SH_OP_F32_TO_S32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem64[stack + frame.max_vreg]
						if arg_dst >u t0 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						mem64[stack + frame.tmp_a] = t1
						if t1 == shir.SH_OP_U32_TO_F32 then
							movi @p_out, OP_MOV | (DataType.F << ALU_TYPE_SHIFT)
						elseif t1 == shir.SH_OP_S32_TO_F32 then
							movi @p_out, OP_MOV | (DataType.F << ALU_TYPE_SHIFT)
						elseif t1 == shir.SH_OP_F32_TO_U32 then
							movi @p_out, OP_MOV | (DataType.UD << ALU_TYPE_SHIFT)
						else
							movi @p_out, OP_MOV | (DataType.D << ALU_TYPE_SHIFT)
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						// Patch DW2[3:0] with exact source DataType
						t0 := out_base
						t0 = t0 + cur
						t1:32 = mem32[t0 + 8]
						t1:32 &= ~15
						p_out = mem64[stack + frame.tmp_a]
						if p_out == shir.SH_OP_S32_TO_F32 then
							t1:32 |= DataType.D
						elseif p_out ~= shir.SH_OP_U32_TO_F32 then
							t1:32 |= DataType.F
						end
						mem32[t0 + 8] = t1:32
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_AND_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = BIT_AND
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_OR_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = BIT_OR
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_XOR_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = BIT_XOR
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_ADD_U32_IMM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = OP_ADD
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_AND_U32_IMM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = BIT_AND
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_OR_U32_IMM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = BIT_OR
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_SHL_U32_IMM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						arg_src1 = arg_src1 & 31
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = SHIFT_SHL
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_SHR_U32_IMM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						arg_src1 = arg_src1 & 31
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = SHIFT_SHR
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_SHR_S32_IMM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						arg_src1 = arg_src1 & 31
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, SHIFT_ASR | (DataType.D << ALU_TYPE_SHIFT)
						p_out = p_out | t1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_BFE_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.cap_b]
						p_out := cur
						p_out = p_out + 32
						if p_out >u t1 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						mem64[stack + frame.tmp_a] = arg_dst
						t0 = mem32[t0 + shir.ShaderIrOp.imm32]
						mem64[stack + frame.tmp_b] = t0
						// 1. shr SCR_TMP, src0, off
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = SHIFT_SHR
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 := t0
						arg_src1 = arg_src1 & 31
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						// 2. and dst, SCR_TMP, (1 << width) - 1
						t0 = mem64[stack + frame.tmp_b]
						t0 = t0 >> 8
						t0 = t0 & 31
						arg_src1 = 1
						while t0 ~= 0 do
							arg_src1 = arg_src1 << 1
							t0 = t0 - 1
						end
						arg_src1 = arg_src1 - 1
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, BIT_AND | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = mem64[stack + frame.tmp_a]
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = GrfMap.SCR_TMP
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_UNPACK_UNORM4X8_F32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.cap_b]
						p_out := cur
						p_out = p_out + 64
						if p_out >u t1 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						mem64[stack + frame.tmp_a] = arg_dst
						arg_src1 = mem32[t0 + shir.ShaderIrOp.imm32]
						arg_src1 = arg_src1 & 3
						arg_src1 = arg_src1 << 3
						// 1. shr SCR_TMP, src0, lane*8
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = SHIFT_SHR
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						// 2. and SCR_TMP, SCR_TMP, 0xFF
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, BIT_AND | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = GrfMap.SCR_TMP
						arg_src1 = 0xff
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						// 3. mov (F <- UD) SCR_TMP, SCR_TMP
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_MOV | (DataType.F << ALU_TYPE_SHIFT) | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = GrfMap.SCR_TMP
						arg_src1 = 0
						invoke encode_alu_reg
						t0 := out_base
						t0 = t0 + cur
						t1:32 = mem32[t0 + 8]
						t1:32 &= ~15
						mem32[t0 + 8] = t1:32
						cur = cur + INSN_BYTES
						// 4. mul (F) dst, SCR_TMP, 1.0/255.0
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_MUL | (DataType.F << ALU_TYPE_SHIFT) | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = mem64[stack + frame.tmp_a]
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = GrfMap.SCR_TMP
						movi @arg_src1, 0x3b808081
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_PACK_UNORM4X8_F32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG - 3 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t0 := arg_src0
						t0 = t0 + 3
						if t0 >u t1 then
							mem64[stack + frame.max_vreg] = t0
						end
						// Needs 5 + 6 + 6 + 6 + 1 = 24 insns = 384 bytes
						t1 = mem64[stack + frame.cap_b]
						p_out := cur
						p_out = p_out + 384
						if p_out >u t1 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						mem64[stack + frame.tmp_a] = arg_dst
						mem64[stack + frame.tmp_b] = arg_src0
						t0 = 0
						while t0 <u 4 do
							// 1. mov.sat (F) SCR_TMP, s0+c
							p_ir := out_base
							p_ir = p_ir + cur
							movi @p_out, OP_MOV | (DataType.F << ALU_TYPE_SHIFT) | ALU_FLAG_SAT
							if t0 == 0 then
								t1 = mem64[stack + frame.pend_swsb]
							else
								t1 = SWSB_ALU_D1
							end
							t1 = t1 << ALU_SWSB_SHIFT
							p_out = p_out | t1
							cap = ExecSize.SIMD8
							arg_dst = GrfMap.SCR_TMP
							arg_src0 = mem64[stack + frame.tmp_b]
							arg_src0 = arg_src0 & 0xff
							arg_src0 = arg_src0 + t0
							arg_src0 = arg_src0 + GrfMap.VREG0
							arg_src1 = 0
							// Save loop counter in upper byte of tmp_b
							t1 := t0
							t1 = t1 << 8
							p_ir = mem64[stack + frame.tmp_b]
							p_ir = p_ir & 0xff
							p_ir = p_ir | t1
							mem64[stack + frame.tmp_b] = p_ir
							p_ir := out_base
							p_ir = p_ir + cur
							invoke encode_alu_reg
							cur = cur + INSN_BYTES
							// 2. mul (F) SCR_TMP, SCR_TMP, 255.0
							p_ir := out_base
							p_ir = p_ir + cur
							movi @p_out, OP_MUL | (DataType.F << ALU_TYPE_SHIFT) | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
							cap = ExecSize.SIMD8
							arg_dst = GrfMap.SCR_TMP
							arg_src0 = GrfMap.SCR_TMP
							movi @arg_src1, 0x437f0000
							invoke encode_alu_imm
							cur = cur + INSN_BYTES
							// 3. add (F) SCR_TMP, SCR_TMP, 0.5
							p_ir := out_base
							p_ir = p_ir + cur
							movi @p_out, OP_ADD | (DataType.F << ALU_TYPE_SHIFT) | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
							cap = ExecSize.SIMD8
							arg_dst = GrfMap.SCR_TMP
							arg_src0 = GrfMap.SCR_TMP
							movi @arg_src1, 0x3f000000
							invoke encode_alu_imm
							cur = cur + INSN_BYTES
							// 4. mov (UD <- F) SCR_TMP, SCR_TMP
							p_ir := out_base
							p_ir = p_ir + cur
							movi @p_out, OP_MOV | (DataType.UD << ALU_TYPE_SHIFT) | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
							cap = ExecSize.SIMD8
							arg_dst = GrfMap.SCR_TMP
							arg_src0 = GrfMap.SCR_TMP
							arg_src1 = 0
							invoke encode_alu_reg
							t0 := out_base
							t0 = t0 + cur
							t1:32 = mem32[t0 + 8]
							t1:32 &= ~15
							t1:32 |= DataType.F
							mem32[t0 + 8] = t1:32
							cur = cur + INSN_BYTES
							t0 = mem64[stack + frame.tmp_b]
							t0 = t0 >> 8
							if t0 == 0 then
								// 5a. mov SCR_TMP2, SCR_TMP
								p_ir := out_base
								p_ir = p_ir + cur
								movi @p_out, OP_MOV | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
								cap = ExecSize.SIMD8
								arg_dst = GrfMap.SCR_TMP2
								arg_src0 = GrfMap.SCR_TMP
								arg_src1 = 0
								invoke encode_alu_reg
								cur = cur + INSN_BYTES
							else
								// 5b. shl SCR_TMP, SCR_TMP, c*8; or SCR_TMP2, SCR_TMP2, SCR_TMP
								arg_src1 := t0
								arg_src1 = arg_src1 << 3
								p_ir := out_base
								p_ir = p_ir + cur
								movi @p_out, SHIFT_SHL | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
								cap = ExecSize.SIMD8
								arg_dst = GrfMap.SCR_TMP
								arg_src0 = GrfMap.SCR_TMP
								invoke encode_alu_imm
								cur = cur + INSN_BYTES
								p_ir := out_base
								p_ir = p_ir + cur
								movi @p_out, BIT_OR | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
								cap = ExecSize.SIMD8
								arg_dst = GrfMap.SCR_TMP2
								arg_src0 = GrfMap.SCR_TMP2
								arg_src1 = GrfMap.SCR_TMP
								invoke encode_alu_reg
								cur = cur + INSN_BYTES
							end
							t0 = mem64[stack + frame.tmp_b]
							t0 = t0 >> 8
							t0 = t0 + 1
						end
						// Final mov dst, SCR_TMP2
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_MOV | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = mem64[stack + frame.tmp_a]
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = GrfMap.SCR_TMP2
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_CMP then
						// Bug 4a fix: encode CondMod + f0.0 flag dest on CMP, then materialize 0/1 in dst via (+f0.0) MOV
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.cap_b]
						p_out := cur
						p_out = p_out + 48
						if p_out >u t1 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						mem64[stack + frame.tmp_a] = arg_dst
						t0 = mem32[t0 + shir.ShaderIrOp.imm32]
						// Map SH_CMP_* -> Gen12 CondMod
						t1 := t0
						t1 = t1 & 0xff
						if t1 == shir.SH_CMP_LT then
							p_out = COND_L
						elseif t1 == shir.SH_CMP_LE then
							p_out = COND_LE
						elseif t1 == shir.SH_CMP_GT then
							p_out = COND_G
						elseif t1 == shir.SH_CMP_GE then
							p_out = COND_GE
						elseif t1 == shir.SH_CMP_EQ then
							p_out = COND_Z
						elseif t1 == shir.SH_CMP_NE then
							p_out = COND_NZ
						else
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						p_out = p_out << ALU_COND_SHIFT
						t0 = t0 >> 8
						t0 = t0 & 0xff
						if t0 == shir.SH_CMPTYPE_F32 then
							t1 = DataType.F << ALU_TYPE_SHIFT
						elseif t0 == shir.SH_CMPTYPE_S32 then
							t1 = DataType.D << ALU_TYPE_SHIFT
						else
							t1 = DataType.UD << ALU_TYPE_SHIFT
						end
						p_out = p_out | t1
						p_out = p_out | OP_CMP
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						// mov dst, 0
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_MOV | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = mem64[stack + frame.tmp_a]
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = 0
						arg_src1 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						// (+f0.0) mov dst, 1
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_MOV | ALU_FLAG_PRED | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = mem64[stack + frame.tmp_a]
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = 0
						arg_src1 = 1
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_SELECT then
						// Bug 4b fix: cmp.nz (f0.0) SCR_TMP, src0, 0; (+f0.0) sel dst, src1, imm32(src2)
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem32[t0 + shir.ShaderIrOp.imm32]
						if t0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t1 = mem64[stack + frame.cap_b]
						p_out := cur
						p_out = p_out + 32
						if p_out >u t1 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						mem64[stack + frame.tmp_a] = arg_dst
						t0 = t0 << 8
						t0 = t0 | arg_src1
						mem64[stack + frame.tmp_b] = t0 // src1 | (src2 << 8)
						// 1. cmp.nz (f0.0) SCR_TMP, src0, 0
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_CMP | (COND_NZ << ALU_COND_SHIFT)
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						// 2. (+f0.0) sel dst, src1, src2
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_SEL | ALU_FLAG_PRED | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = mem64[stack + frame.tmp_a]
						arg_dst = arg_dst + GrfMap.VREG0
						t0 = mem64[stack + frame.tmp_b]
						arg_src0 := t0
						arg_src0 = arg_src0 & 0xff
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 := t0
						arg_src1 = arg_src1 >> 8
						arg_src1 = arg_src1 & 0xff
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_IF then
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.cf_depth]
						if t1 >=u CF_MAX then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						t1 = mem64[stack + frame.cap_b]
						p_out := cur
						p_out = p_out + 32
						if p_out >u t1 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						t0 = mem32[t0 + shir.ShaderIrOp.imm32]
						t1 := t0
						t1 = t1 & 0xff
						if t1 == shir.SH_CMP_LT then
							p_out = COND_L
						elseif t1 == shir.SH_CMP_LE then
							p_out = COND_LE
						elseif t1 == shir.SH_CMP_GT then
							p_out = COND_G
						elseif t1 == shir.SH_CMP_GE then
							p_out = COND_GE
						elseif t1 == shir.SH_CMP_EQ then
							p_out = COND_Z
						elseif t1 == shir.SH_CMP_NE then
							p_out = COND_NZ
						else
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						p_out = p_out << ALU_COND_SHIFT
						t0 = t0 >> 8
						t0 = t0 & 0xff
						if t0 == shir.SH_CMPTYPE_F32 then
							t1 = DataType.F << ALU_TYPE_SHIFT
						elseif t0 == shir.SH_CMPTYPE_S32 then
							t1 = DataType.D << ALU_TYPE_SHIFT
						else
							t1 = DataType.UD << ALU_TYPE_SHIFT
						end
						p_out = p_out | t1
						p_out = p_out | OP_CMP
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						// Emit (+f0.0) OP_IF; push byte offset onto cf_off[cf_depth]
						t1 = mem64[stack + frame.cf_depth]
						t0 := t1
						t0 = t0 << 2
						addr_stack @arg_dst, frame.cf_off
						mem32[arg_dst + t0] = cur:32
						addr_stack @arg_dst, frame.cf_kind
						p_out = 1 // kind = IF
						mem32[arg_dst + t0] = p_out:32
						t1 = t1 + 1
						mem64[stack + frame.cf_depth] = t1
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_IF | ALU_FLAG_PRED | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = 0
						arg_src1 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_ELSE then
						t1 = mem64[stack + frame.cf_depth]
						if t1 == 0 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = t1 - 1
						t0 := t1
						t0 = t0 << 2
						addr_stack @arg_dst, frame.cf_kind
						p_out:32 = mem32[arg_dst + t0]
						if p_out ~= 1 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						// Patch IF's DW3 (JIP) = (cur + INSN_BYTES) - if_off
						addr_stack @arg_dst, frame.cf_off
						p_out:32 = mem32[arg_dst + t0]
						arg_src0 := cur
						arg_src0 = arg_src0 + INSN_BYTES
						arg_src0 = arg_src0 - p_out
						arg_src1 := out_base
						arg_src1 = arg_src1 + p_out
						mem32[arg_src1 + 12] = arg_src0:32
						// Replace stack top with ELSE offset and kind = 2
						mem32[arg_dst + t0] = cur:32
						addr_stack @arg_dst, frame.cf_kind
						p_out = 2
						mem32[arg_dst + t0] = p_out:32
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_ELSE | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = 0
						arg_src1 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_ENDIF then
						t1 = mem64[stack + frame.cf_depth]
						if t1 == 0 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = t1 - 1
						mem64[stack + frame.cf_depth] = t1
						t0 := t1
						t0 = t0 << 2
						addr_stack @arg_dst, frame.cf_kind
						p_out:32 = mem32[arg_dst + t0]
						if p_out ~= 1 then
							if p_out ~= 2 then
								res = gt.GPU_ERR_INVALID
								goto .done
							end
						end
						addr_stack @arg_dst, frame.cf_off
						p_out:32 = mem32[arg_dst + t0]
						arg_src0 := cur
						arg_src0 = arg_src0 - p_out
						arg_dst := out_base
						arg_dst = arg_dst + p_out
						mem32[arg_dst + 12] = arg_src0:32
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_ENDIF | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = 0
						arg_src1 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_WHILE_BEGIN then
						t1 = mem64[stack + frame.cf_depth]
						if t1 >=u CF_MAX then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						t0 := t1
						t0 = t0 << 2
						addr_stack @arg_dst, frame.cf_off
						mem32[arg_dst + t0] = cur:32
						addr_stack @arg_dst, frame.cf_kind
						p_out = 3 // kind = WHILE_HDR
						mem32[arg_dst + t0] = p_out:32
						t1 = t1 + 1
						mem64[stack + frame.cf_depth] = t1
					when shir.SH_OP_WHILE_COND then
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.cf_depth]
						if t1 == 0 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if t1 >=u CF_MAX then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						t1 = mem64[stack + frame.cap_b]
						p_out := cur
						p_out = p_out + 32
						if p_out >u t1 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						t0 = mem32[t0 + shir.ShaderIrOp.imm32]
						t1 := t0
						t1 = t1 & 0xff
						if t1 == shir.SH_CMP_LT then
							p_out = COND_L
						elseif t1 == shir.SH_CMP_LE then
							p_out = COND_LE
						elseif t1 == shir.SH_CMP_GT then
							p_out = COND_G
						elseif t1 == shir.SH_CMP_GE then
							p_out = COND_GE
						elseif t1 == shir.SH_CMP_EQ then
							p_out = COND_Z
						elseif t1 == shir.SH_CMP_NE then
							p_out = COND_NZ
						else
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						p_out = p_out << ALU_COND_SHIFT
						t0 = t0 >> 8
						t0 = t0 & 0xff
						if t0 == shir.SH_CMPTYPE_F32 then
							t1 = DataType.F << ALU_TYPE_SHIFT
						elseif t0 == shir.SH_CMPTYPE_S32 then
							t1 = DataType.D << ALU_TYPE_SHIFT
						else
							t1 = DataType.UD << ALU_TYPE_SHIFT
						end
						p_out = p_out | t1
						p_out = p_out | OP_CMP
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_TMP
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						// Emit (-f0.0) OP_BREAK; push break offset onto cf_stack (kind = 4)
						t1 = mem64[stack + frame.cf_depth]
						t0 := t1
						t0 = t0 << 2
						addr_stack @arg_dst, frame.cf_off
						mem32[arg_dst + t0] = cur:32
						addr_stack @arg_dst, frame.cf_kind
						p_out = 4 // kind = WHILE_BREAK
						mem32[arg_dst + t0] = p_out:32
						t1 = t1 + 1
						mem64[stack + frame.cf_depth] = t1
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_BREAK | ALU_FLAG_PRED | ALU_FLAG_PRED_INV | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = 0
						arg_src1 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_WHILE_END then
						t1 = mem64[stack + frame.cf_depth]
						if t1 <u 2 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						// Pop WHILE_BREAK (kind = 4) and WHILE_HDR (kind = 3)
						t1 = t1 - 1
						t0 := t1
						t0 = t0 << 2
						addr_stack @arg_dst, frame.cf_kind
						p_out:32 = mem32[arg_dst + t0]
						if p_out ~= 4 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						addr_stack @arg_dst, frame.cf_off
						p_out:32 = mem32[arg_dst + t0]
						// Patch OP_BREAK DW3 (JIP) = (cur + INSN_BYTES) - break_off
						arg_src0 := cur
						arg_src0 = arg_src0 + INSN_BYTES
						arg_src0 = arg_src0 - p_out
						arg_dst := out_base
						arg_dst = arg_dst + p_out
						mem32[arg_dst + 12] = arg_src0:32
						t1 = t1 - 1
						mem64[stack + frame.cf_depth] = t1
						t0 := t1
						t0 = t0 << 2
						addr_stack @arg_dst, frame.cf_kind
						p_out:32 = mem32[arg_dst + t0]
						if p_out ~= 3 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						addr_stack @arg_dst, frame.cf_off
						arg_src1:32 = mem32[arg_dst + t0]
						arg_src1 = arg_src1 - cur // negative back-edge offset
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_WHILE | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_LOAD_U32 then
						// Bug 5a fix: 64-bit UQ base+offset address arithmetic for A64 stateless UGM load
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_BUFS then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						t0 = mem64[stack + frame.cap_b]
						t1 := cur
						t1 = t1 + 32
						if t1 >u t0 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_ADD | (DataType.UQ << ALU_TYPE_SHIFT)
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_ADDR
						arg_src0 = arg_src0 + GrfMap.BUF_BASE
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES

						t0 = mem64[stack + frame.ops_p]
						t1 := idx
						t1 = t1 << 3
						t0 = t0 + t1
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, SFID_UGM | (SWSB_SBID_0 << SEND_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = mem8[t0 + shir.ShaderIrOp.dst]
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = GrfMap.SCR_ADDR
						movi @arg_src1, UGM_LOAD_D32
						invoke encode_send
						cur = cur + INSN_BYTES
						t0 = SWSB_WAIT_DST0
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_STORE_U32 then
						// Bug 5b fix: 64-bit UQ base+offset address arithmetic for A64 stateless UGM store
						if arg_dst >=u MAX_BUFS then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem64[stack + frame.cap_b]
						t1 := cur
						t1 = t1 + 48
						if t1 >u t0 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						movi @p_out, OP_ADD | (DataType.UQ << ALU_TYPE_SHIFT)
						p_out = p_out | t1
						arg_src1 := arg_src0
						arg_src1 = arg_src1 + GrfMap.VREG0
						arg_src0 := arg_dst
						arg_src0 = arg_src0 + GrfMap.BUF_BASE
						arg_dst = GrfMap.SCR_ADDR
						invoke encode_alu_reg
						cur = cur + INSN_BYTES

						t0 = mem64[stack + frame.ops_p]
						t1 := idx
						t1 = t1 << 3
						t0 = t0 + t1
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_MOV | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = GrfMap.SCR_DATA
						arg_src0 = mem8[t0 + shir.ShaderIrOp.src1]
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES

						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, SFID_UGM | (SWSB_SBID_0 << SEND_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = GrfMap.SCR_ADDR
						movi @arg_src1, UGM_STORE_D32
						invoke encode_send
						cur = cur + INSN_BYTES
						t0 = SWSB_WAIT_SRC0
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_LOAD_SHARED_U32 then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						movi @p_out, SFID_SLM | (SWSB_SBID_0 << SEND_SWSB_SHIFT)
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						movi @arg_src1, SLM_LOAD_D32
						invoke encode_send
						cur = cur + INSN_BYTES
						t0 = SWSB_WAIT_DST0
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_STORE_SHARED_U32 then
						if arg_src0 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						if arg_src1 >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t0 = mem64[stack + frame.cap_b]
						t1 := cur
						t1 = t1 + 48
						if t1 >u t0 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						mem64[stack + frame.tmp_a] = arg_src1
						// mov SCR_ADDR, off
						t1 = mem64[stack + frame.pend_swsb]
						t1 = t1 << ALU_SWSB_SHIFT
						p_out = OP_MOV
						p_out = p_out | t1
						arg_dst = GrfMap.SCR_ADDR
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						// mov SCR_DATA, val
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_MOV | (SWSB_ALU_D1 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = GrfMap.SCR_DATA
						arg_src0 = mem64[stack + frame.tmp_a]
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						// send SFID_SLM
						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, SFID_SLM | (SWSB_SBID_0 << SEND_SWSB_SHIFT)
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = GrfMap.SCR_ADDR
						movi @arg_src1, SLM_STORE_D32
						invoke encode_send
						cur = cur + INSN_BYTES
						t0 = SWSB_WAIT_SRC0
						mem64[stack + frame.pend_swsb] = t0
					when shir.SH_OP_BARRIER then
						t0 = mem64[stack + frame.cap_b]
						t1 := cur
						t1 = t1 + 32
						if t1 >u t0 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						movi @p_out, SFID_GATEWAY | (SWSB_SBID_0 << SEND_SWSB_SHIFT)
						arg_dst = 0
						arg_src0 = GrfMap.WG_ID
						movi @arg_src1, GATEWAY_BARRIER_DESC
						invoke encode_send
						cur = cur + INSN_BYTES

						p_ir := out_base
						p_ir = p_ir + cur
						movi @p_out, OP_SYNC | (SWSB_WAIT_SRC0 << ALU_SWSB_SHIFT)
						cap = ExecSize.SIMD1
						arg_dst = 0
						arg_src0 = 0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
						t0 = SWSB_ALU_D1
						mem64[stack + frame.pend_swsb] = t0
					else
						res = gt.GPU_ERR_UNSUPPORTED
						goto .done
				end

				idx = idx + 1
			end

			t0 = mem64[stack + frame.cf_depth]
			if t0 ~= 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end

			// Ensure shader terminates with an EOT thread-spawner send
			t0 = mem64[stack + frame.has_eot]
			if t0 == 0 then
				t0 = mem64[stack + frame.cap_b]
				t1 := cur
				t1 = t1 + INSN_BYTES
				if t1 >u t0 then
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end
				p_ir := out_base
				p_ir = p_ir + cur
				t1 = mem64[stack + frame.pend_swsb]
				t1 = t1 << SEND_SWSB_SHIFT
				movi @p_out, SFID_THREAD_SPAWNER | SEND_FLAG_EOT
				p_out = p_out | t1
				cap = ExecSize.SIMD8
				arg_dst = 0
				arg_src0 = GrfMap.WG_ID
				movi @arg_src1, TS_EOT_DESC
				invoke encode_send
				cur = cur + INSN_BYTES
			end

			// Pad to 64-byte EU instruction cache line alignment with NOPs
			t0 := cur
			t0 = t0 & 63
			while t0 ~= 0 do
				t0 = mem64[stack + frame.cap_b]
				t1 := cur
				t1 = t1 + INSN_BYTES
				if t1 >u t0 then
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end
				p_ir := out_base
				p_ir = p_ir + cur
				invoke encode_nop
				cur = cur + INSN_BYTES
				t0 := cur
				t0 = t0 & 63
			end

			// Fill ShaderArtifact metadata
			t0 = mem64[stack + frame.art_p]
			mem64[t0 + shir.ShaderArtifact.code_bytes] = cur
			t1 := cur
			t1 = t1 >> 4
			mem32[t0 + shir.ShaderArtifact.instr_units] = t1
			t1 = mem64[stack + frame.max_vreg]
			t1 = t1 + 20
			mem32[t0 + shir.ShaderArtifact.full_regs] = t1
			t1 = 16
			mem32[t0 + shir.ShaderArtifact.const_vec4s] = t1
			t1 = GrfMap.BUF_BASE
			mem32[t0 + shir.ShaderArtifact.buf_cbase] = t1
			t1 = GrfMap.UNIF
			mem32[t0 + shir.ShaderArtifact.user_cbase] = t1
			t1 = 0
			mem32[t0 + shir.ShaderArtifact.flags] = t1

			res = gt.GPU_OK
			.done:
		end
		ret
	end

end
