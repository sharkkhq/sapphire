// std/gpu/intel/eu.asm — Layer 1: Intel Gen12/Xe 128-bit EU ISA Encoder & Portable ShaderIr Lowerer
// Dependencies: Layer 0 (std/gpu/types.asm), Layer 1 (std/gpu/shader_ir.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Matches Intel GED Gen12/XeHPG 128-bit instruction layout:
//   DW0: opcode[6:0], exec_size[18:16]
//   DW1: EOT[2] (SEND), dst_type[7:4], src0_is_imm[14], src1_is_imm[15],
//        dst_hstride[17:16], dst_rf[18], dst_reg[31:24]
//   DW2: src0_type[3:0], src0_rf[6], src0_reg[15:8], SFID[31:28] (SEND)
//   DW3: src1_type[3:0], src1_mod[5:4], src1_rf[6], src1_reg[15:8] (or imm32 / SEND desc)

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
OP_SEND    = 0x31
OP_MATH    = 0x38
OP_ADD     = 0x40
OP_MUL     = 0x41
OP_MAD     = 0x5b
OP_NOP     = 0x60
OP_MOV     = 0x61
OP_SEL     = 0x62
OP_CMP     = 0x70
BIT_AND    = 0x65
BIT_OR     = 0x66
BIT_XOR    = 0x67
SHIFT_SHR  = 0x68
SHIFT_SHL  = 0x69

// Execution Size (DW0 bits [18:16])
enum ExecSize
	SIMD1 = 0
	SIMD2 = 1
	SIMD4 = 2
	SIMD8 = 3
	SIMD16 = 4
	SIMD32 = 5
end

// Gen12/Xe ALU DW1 / DW2 / DW3 Bitfield Masks
DW1_SRC0_IS_IMM  = 1 << 14
DW1_SRC1_IS_IMM  = 1 << 15
DW1_DST_HSTRIDE1 = 1 << 16
DW1_DST_RF_GRF   = 1 << 18
DW2_SRC0_RF_GRF  = 1 << 6
DW3_SRC1_NEGATE  = 1 << 5
DW3_SRC1_RF_GRF  = 1 << 6

// Caller opcode_flags helpers for encode_alu_reg / encode_alu_imm
ALU_TYPE_SHIFT    = 8
ALU_FLAG_NEG_SRC1 = 1 << 12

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

// Gen12/Xe LSC / UGM & Thread Spawner Message Descriptors (DW3)
UGM_LOAD_D32         = 0x02100000 // A64 stateless untyped D32 load (1 reg resp, 1 reg addr)
UGM_STORE_D32        = 0x02100004 // A64 stateless untyped D32 store (0 reg resp, 2 reg payload)
GATEWAY_BARRIER_DESC = 0x02000004 // workgroup signal barrier
TS_EOT_DESC          = 0x02000010 // thread spawner dereference / end-of-thread

// Compute GRF Register Map
enum GrfMap
	WG_ID = 0
	LOCAL_ID = 1
	BUF_BASE = 2
	UNIF = 6
	VREG0 = 8
	SCR_ADDR = 72
	SCR_DATA = 73
	SCR_TMP = 74
end
MAX_VREG = 64
MAX_BUFS = 4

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
	stack_max 128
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
		// DW0: opcode[6:0] | exec_size[18:16]
		dw := op
		dw = dw & 0x7f
		tmp := esz
		tmp = tmp & 7
		tmp = tmp << 16
		dw = dw | tmp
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
		// DW2: src0_type[3:0] | src0_rf_grf[6] | src0_reg[15:8]
		dw := op
		dw = dw >> ALU_TYPE_SHIFT
		dw = dw & 0xf
		dw = dw | DW2_SRC0_RF_GRF
		tmp := src0
		tmp = tmp & 0xff
		tmp = tmp << 8
		dw = dw | tmp
		mem32[out + 8] = dw
		// DW3: src1_type[3:0] | src1_neg[5] | src1_rf_grf[6] | src1_reg[15:8]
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
		mem32[out + 12] = dw
		ret
	end

encode_alu_imm:
	do
		let out @ abi.arg0, op @ abi.arg1, esz @ abi.arg2
		let dst @ abi.arg3, src0 @ abi.arg4, imm @ abi.arg5
		let dw @ abi.t0, tmp @ abi.t1
		// DW0: opcode[6:0] | exec_size[18:16]
		dw := op
		dw = dw & 0x7f
		tmp := esz
		tmp = tmp & 7
		tmp = tmp << 16
		dw = dw | tmp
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
		// DW0: OP_SEND[6:0] | exec_size[18:16]
		dw = OP_SEND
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
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(cap_b: u64, art_p: u64, ops_p: u64, has_eot: u64, max_vreg: u64), align 16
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
					when shir.SH_OP_END then
						p_out = SFID_THREAD_SPAWNER | SEND_FLAG_EOT
						arg_dst = 0
						arg_src0 = GrfMap.WG_ID
						movi @arg_src1, TS_EOT_DESC
						invoke encode_send
						cur = cur + INSN_BYTES
						t0 = 1
						mem64[stack + frame.has_eot] = t0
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
						p_out = OP_MOV
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = 0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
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
						p_out = OP_MOV
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
					when shir.SH_OP_MOV_UNIFORM then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						p_out = OP_MOV
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = GrfMap.UNIF
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
					when shir.SH_OP_MOV_SYS then
						if arg_dst >=u MAX_VREG then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
						t1 = mem64[stack + frame.max_vreg]
						if arg_dst >u t1 then
							mem64[stack + frame.max_vreg] = arg_dst
						end
						p_out = OP_MOV
						arg_dst = arg_dst + GrfMap.VREG0
						if arg_src0 <u 3 then
							arg_src0 = GrfMap.LOCAL_ID
						else
							arg_src0 = GrfMap.WG_ID
						end
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						p_out = OP_ADD
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						movi @p_out, OP_ADD | ALU_FLAG_NEG_SRC1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						movi @p_out, OP_ADD | (DataType.F << ALU_TYPE_SHIFT)
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						movi @p_out, OP_ADD | (DataType.F << ALU_TYPE_SHIFT) | ALU_FLAG_NEG_SRC1
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						p_out = OP_MUL
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						movi @p_out, OP_MUL | (DataType.F << ALU_TYPE_SHIFT)
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
					when shir.SH_OP_FMA then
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
						movi @p_out, OP_MAD | (DataType.F << ALU_TYPE_SHIFT)
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						p_out = BIT_AND
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						p_out = BIT_OR
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						p_out = BIT_XOR
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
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
						p_out = OP_ADD
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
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
						p_out = BIT_AND
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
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
						p_out = BIT_OR
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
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
						p_out = SHIFT_SHL
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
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
						p_out = SHIFT_SHR
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						invoke encode_alu_imm
						cur = cur + INSN_BYTES
					when shir.SH_OP_CMP then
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
						p_out = OP_CMP
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
					when shir.SH_OP_SELECT then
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
						p_out = OP_SEL
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = arg_src1 + GrfMap.VREG0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
					when shir.SH_OP_LOAD_U32 then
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
						p_out = OP_ADD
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
						p_out = SFID_UGM
						cap = ExecSize.SIMD8
						arg_dst = mem8[t0 + shir.ShaderIrOp.dst]
						arg_dst = arg_dst + GrfMap.VREG0
						arg_src0 = GrfMap.SCR_ADDR
						movi @arg_src1, UGM_LOAD_D32
						invoke encode_send
						cur = cur + INSN_BYTES
					when shir.SH_OP_STORE_U32 then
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
						p_out = OP_ADD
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
						p_out = OP_MOV
						cap = ExecSize.SIMD8
						arg_dst = GrfMap.SCR_DATA
						arg_src0 = mem8[t0 + shir.ShaderIrOp.src1]
						arg_src0 = arg_src0 + GrfMap.VREG0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES

						p_ir := out_base
						p_ir = p_ir + cur
						p_out = SFID_UGM
						cap = ExecSize.SIMD8
						arg_dst = 0
						arg_src0 = GrfMap.SCR_ADDR
						movi @arg_src1, UGM_STORE_D32
						invoke encode_send
						cur = cur + INSN_BYTES
					when shir.SH_OP_BARRIER then
						t0 = mem64[stack + frame.cap_b]
						t1 := cur
						t1 = t1 + 32
						if t1 >u t0 then
							res = gt.GPU_ERR_OVERFLOW
							goto .done
						end
						p_out = SFID_GATEWAY
						arg_dst = 0
						arg_src0 = GrfMap.WG_ID
						movi @arg_src1, GATEWAY_BARRIER_DESC
						invoke encode_send
						cur = cur + INSN_BYTES

						p_ir := out_base
						p_ir = p_ir + cur
						p_out = OP_SYNC
						cap = ExecSize.SIMD1
						arg_dst = 0
						arg_src0 = 0
						arg_src1 = 0
						invoke encode_alu_reg
						cur = cur + INSN_BYTES
					else
						res = gt.GPU_ERR_UNSUPPORTED
						goto .done
				end

				idx = idx + 1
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
				p_out = SFID_THREAD_SPAWNER | SEND_FLAG_EOT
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
			t1 = t1 + 12
			mem32[t0 + shir.ShaderArtifact.full_regs] = t1
			t1 = 4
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
