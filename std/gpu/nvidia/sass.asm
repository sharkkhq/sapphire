// std/gpu/nvidia/sass.asm — Layer 1: NVIDIA SM70–SM89 128-bit SASS Encoder & Portable ShaderIr Lowerer
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/nvidia/regs.asm), Layer 1 (std/gpu/shader_ir.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Covers Volta (SM70), Turing (SM75), Ampere (SM80/SM86), and Ada (SM89) via unified 128-bit SASS:
//   DW0: opcode[11:0], guard_pred[15:12] (7=PT), dst[23:16] (255=RZ), src0[31:24]
//   DW1: src1_gpr[39:32] | imm32[63:32] | cbuf(off[53:38], bank[58:54]) | mem_off24[63:40]
//   DW2: src2_gpr[71:64], modifiers/subops/predicates[95:72]
//   DW3: control word: stall[12:9], yld[13], wr_bar[16:14], rd_bar[19:17], wt_mask[25:20], reuse[29:26]

module_version 1, 0, 0

import "../types.asm" as gt
import "../shader_ir.asm" as shir
import "./regs.asm" as nvr

// ============================================================================
// SM70–SM89 128-bit SASS Encoding Constants
// ============================================================================

INSN_BYTES = 16
CODE_ALIGN = 128

GPR_RZ      = 255
UGPR_URZ    = 63
PRED_P0     = 0
PRED_PT     = 7
PRED_NOT_PT = 15
BAR_NONE    = 7

MAX_VREG  = 128
MAX_BUFS  = 4
MAX_UNIFS = 64
MAX_TEXS  = 4
CF_MAX    = 16

// ALU Forms (bits [11:9] added to 9-bit base opcode)
FORM_RRR = 0x200
FORM_RRI = 0x400
FORM_RIR = 0x800
FORM_RCR = 0xa00

// 9-bit Base ALU Opcodes
ALU_MOV    = 0x002
ALU_SEL    = 0x007
ALU_FMNMX  = 0x009
ALU_FSETP  = 0x00b
ALU_ISETP  = 0x00c
ALU_IADD3  = 0x010
ALU_LOP3   = 0x012
ALU_PRMT   = 0x016
ALU_IMNMX  = 0x017
ALU_SHF    = 0x019
ALU_FMUL   = 0x020
ALU_FADD   = 0x021
ALU_FFMA   = 0x023
ALU_IMAD   = 0x024
ALU_IMAD64 = 0x025
ALU_F2F    = 0x104 // advise:ignore enum-opportunity
ALU_F2I    = 0x105
ALU_I2F    = 0x106
ALU_FRND   = 0x107
ALU_MUFU   = 0x108

// Full 12-bit Non-ALU Opcodes
OP_NOP          = 0x918
OP_S2R          = 0x919
OP_LDG_SM70     = 0x381
OP_LDG_SM75     = 0x981
OP_STG_SM70     = 0x386
OP_STG_SM75     = 0x986
OP_LDS          = 0x984
OP_STS_SM70     = 0x388
OP_STS_SM75     = 0x988
OP_ATOMG_SM70   = 0x3a8
OP_ATOMG_SM75   = 0x9a8
OP_ATOMG_CAS    = 0x3a9
OP_MEMBAR       = 0x992
OP_BAR_SYNC     = 0xb1d
OP_BCLEAR       = 0x355
OP_BSSY         = 0x945
OP_BSYNC        = 0x941
OP_BREAK        = 0x942
OP_BRA          = 0x947
OP_EXIT         = 0x94d
OP_ALD          = 0x321
OP_AST          = 0x322
OP_IPA          = 0x326
OP_TEX_BINDLESS = 0x361
OP_SHFL_IMM     = 0xf89

// S2R Special Register Indices
SR_TID_X   = 0x21
SR_CTAID_X = 0x25

// LOP3 8-bit Truth Table Values (src0=0xf0, src1=0xcc, src2=0xaa)
LUT_AND = 0xc0
LUT_OR  = 0xfc
LUT_XOR = 0x3c

// MUFU Subops (inst[79:74] -> DW2[15:10])
MUFU_COS  = 0 // advise:ignore enum-opportunity
MUFU_SIN  = 1
MUFU_EX2  = 2
MUFU_LG2  = 3
MUFU_RCP  = 4
MUFU_RSQ  = 5
MUFU_SQRT = 8

// IEEE-754 Float Bit Constants
F32_255     = 0x437f0000
F32_INV_255 = 0x3b808081 // 1.0f / 255.0f
F32_INV_2PI = 0x3e22f983 // 1.0f / (2.0f * pi)

// Pre-assembled DW2 & DW3 Helper Constants
DW2_IADD3_DEF = GPR_RZ | (PRED_NOT_PT << 13) | (PRED_PT << 17) | (PRED_PT << 20) | (PRED_NOT_PT << 23)
DW2_LOP3_BASE = GPR_RZ | (PRED_PT << 17) | (PRED_NOT_PT << 23)
DW2_SHF_SHL   = GPR_RZ | (2 << 9) | (1 << 11)
DW2_SHF_SHRU  = (3 << 9) | (1 << 11) | (1 << 12) | (1 << 16)
DW2_SHF_SHRS  = (2 << 9) | (1 << 11) | (1 << 12) | (1 << 16)
DW2_FMUL_DEF  = GPR_RZ | (4 << 20)
DW2_PT_COND   = PRED_PT << 23
DW2_NPT_COND  = PRED_NOT_PT << 23

// DW3 Control Word Templates (wt_mask[25:20] injected dynamically by _emit_insn)
CTRL_ALU_GPR   = (6 << 9) | (0 << 13) | (7 << 14) | (7 << 17)
CTRL_ALU_PRED  = (15 << 9) | (0 << 13) | (7 << 14) | (7 << 17)
CTRL_DEC_W     = (1 << 9) | (0 << 13) | (0 << 14) | (7 << 17)
CTRL_DEC_R     = (1 << 9) | (0 << 13) | (7 << 14) | (1 << 17)
CTRL_DEC_RW    = (1 << 9) | (0 << 13) | (0 << 14) | (1 << 17)
CTRL_CF_YLD    = (5 << 9) | (1 << 13) | (7 << 14) | (7 << 17)
CTRL_CF_DRAIN  = CTRL_CF_YLD | (0x3f << 20)
CTRL_BAR_DRAIN = (6 << 9) | (1 << 13) | (7 << 14) | (7 << 17) | (0x3f << 20)
CTRL_NOP_DRAIN = (2 << 9) | (0 << 13) | (7 << 14) | (7 << 17)
CTRL_PAD_NOP   = (0 << 9) | (0 << 13) | (7 << 14) | (7 << 17)

// Control-Flow Stack Frame (24 bytes each, max 16 nested frames = 384 bytes)
struct CfEntry
	kind:     u32 // 1 = IF, 2 = WHILE
	bar_id:   u32 // convergence barrier 0..15
	bssy_off: u32 // byte offset of BSSY instruction
	bra_off:  u32 // byte offset of conditional BRA (IF) or exit BRA (WHILE)
	else_off: u32 // byte offset of THEN-end BRA (IF-ELSE) or loop header (WHILE)
	has_else: u32 // 1 if ELSE encountered (IF) or WHILE_COND emitted (WHILE)
end
assert CfEntry.SIZE == 24

// Lowering State Context (stack-allocated, 480 bytes)
struct LowerCtx
	out_buf:      u64     // +0
	cap_bytes:    u64     // +8
	pos:          u64     // +16
	prov:         u64     // +24 (optional ShaderProvSink*)
	sm:           u32     // +32 (70, 75, 80, 86, 89)
	stage:        u32     // +36 (SH_STAGE_*)
	num_bufs:     u32     // +40
	local_x:      u32     // +44
	local_y:      u32     // +48
	local_z:      u32     // +52
	scr:          u32     // +56 (even-aligned scratch base S0..S5)
	full_regs:    u32     // +60
	used_barrier: u32     // +64
	shared_bytes: u32     // +68
	pending_wt:   u32     // +72
	cur_ir_idx:   u32     // +76
	cf_depth:     u32     // +80
	err:          i32     // +84
	cf_stack:     u8[384] // +88 (16 * CfEntry)
	_pad0:        u64     // +472
end
assert LowerCtx.SIZE == 480
assert LowerCtx.cf_stack == 88

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function encode_ctrl(stall: u32, yld: u32, wr_bar: u32, rd_bar: u32, wt_mask: u32): u32
contract encode_ctrl
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function lower(ir: *const u8, out_buf: *u8, cap_bytes: u64, out_art: *u8): i64
contract lower
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// hydro: function lower_sm(ir: *const u8, out_buf: *u8, cap_bytes: u64, out_art: *u8, sm: u32): i64
contract lower_sm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// hydro: function lower_with_prov(ir: *const u8, out_buf: *u8, cap_bytes: u64, out_art: *u8, sm: u32, prov: *u8): i64
contract lower_with_prov
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

contract _emit_insn
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

contract _emit_mov_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract _emit_mov_reg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract _emit_mov_cb0
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract _emit_buf_addr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _emit_cmp_pred
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _patch_rel
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit sass.text`)
// ============================================================================

region text, align=16

encode_ctrl:
	do
		let stall @ abi.arg0, yld @ abi.arg1, wr @ abi.arg2
		let rd @ abi.arg3, wt @ abi.arg4
		let acc @ abi.t0, tmp @ abi.t1, rv @ abi.ret0
		acc := stall
		acc = acc & 0xf
		acc = acc << 9
		tmp := yld
		tmp = tmp & 1
		tmp = tmp << 13
		acc = acc | tmp
		tmp := wr
		tmp = tmp & 7
		tmp = tmp << 14
		acc = acc | tmp
		tmp := rd
		tmp = tmp & 7
		tmp = tmp << 17
		acc = acc | tmp
		tmp := wt
		tmp = tmp & 0x3f
		tmp = tmp << 20
		acc = acc | tmp
		rv := acc
		ret
	end

// _emit_insn(ctx, dw0, dw1, dw2, ctrl) -> 0 or GPU_ERR_OVERFLOW
_emit_insn:
	do
		let ctx @ abi.arg0, dw0 @ abi.arg1, dw1 @ abi.arg2
		let dw2 @ abi.arg3, ctrl @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.s0, align 16
			let outp @ abi.s0
			ta = mem32[ctx + LowerCtx.err]
			if ta ~= 0 then
				rv = sext32(ta)
				goto .ei_ret
			end
			ta = mem64[ctx + LowerCtx.pos]
			ta = ta + INSN_BYTES
			tb = mem64[ctx + LowerCtx.cap_bytes]
			if ta >u tb then
				ta = gt.GPU_ERR_OVERFLOW
				mem32[ctx + LowerCtx.err] = ta
				rv = gt.GPU_ERR_OVERFLOW
				goto .ei_ret
			end
			// Inject pending_wt into ctrl[25:20]
			tb = mem32[ctx + LowerCtx.pending_wt]
			tb = tb & 0x3f
			tb = tb << 20
			tb = tb | ctrl
			// Write 16-byte instruction at out_buf + pos
			outp = mem64[ctx + LowerCtx.out_buf]
			ta = mem64[ctx + LowerCtx.pos]
			outp = outp + ta
			mem32[outp] = dw0
			mem32[outp + 4] = dw1
			mem32[outp + 8] = dw2
			mem32[outp + 12] = tb
			// Update pending_wt from wr_bar[16:14] and rd_bar[19:17]
			ta = 0
			tb := ctrl
			tb = tb >> 14
			tb = tb & 7
			if tb == 0 then
				ta = ta | 1
			elseif tb == 1 then
				ta = ta | 2
			end
			tb := ctrl
			tb = tb >> 17
			tb = tb & 7
			if tb == 0 then
				ta = ta | 1
			elseif tb == 1 then
				ta = ta | 2
			end
			mem32[ctx + LowerCtx.pending_wt] = ta
			// Record optional provenance entry when ctx.prov != 0
			outp = mem64[ctx + LowerCtx.prov]
			if outp ~= 0 then
				ta = mem64[outp + shir.ShaderProvSink.rec_cnt]
				tb = mem64[outp + shir.ShaderProvSink.rec_cap]
				if ta <u tb then
					tb := ta
					tb = tb << 4
					ta = mem64[outp + shir.ShaderProvSink.recs]
					ta = ta + tb
					tb = mem32[ctx + LowerCtx.cur_ir_idx]
					mem32[ta + shir.ShaderProvRec.ir_op_idx] = tb
					tb = mem64[ctx + LowerCtx.pos]
					mem32[ta + shir.ShaderProvRec.byte_off] = tb
					tb = INSN_BYTES
					mem32[ta + shir.ShaderProvRec.byte_len] = tb
					tb = 0
					mem32[ta + shir.ShaderProvRec.flags] = tb
					ta = mem64[outp + shir.ShaderProvSink.rec_cnt]
					ta = ta + 1
					mem64[outp + shir.ShaderProvSink.rec_cnt] = ta
				end
			end
			// Advance pos by 16
			ta = mem64[ctx + LowerCtx.pos]
			ta = ta + INSN_BYTES
			mem64[ctx + LowerCtx.pos] = ta
			rv = 0
			.ei_ret:
		end
		ret
	end

// _emit_mov_imm(ctx, dst, imm32) -> i64
_emit_mov_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, ta @ abi.t0
		frame save abi.lr, align 16
			a1 = a1 & 0xff
			a1 = a1 << 16
			movi @ta, (ALU_MOV + FORM_RIR) | (PRED_PT << 12)
			a1 = a1 | ta
			a3 = 0x00000f00
			movi @a4, CTRL_ALU_GPR
			invoke _emit_insn
		end
		ret
	end

// _emit_mov_reg(ctx, dst, src) -> i64
_emit_mov_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, ta @ abi.t0
		frame save abi.lr, align 16
			a1 = a1 & 0xff
			a1 = a1 << 16
			movi @ta, (ALU_MOV + FORM_RRR) | (PRED_PT << 12)
			a1 = a1 | ta
			a2 = a2 & 0xff
			a3 = 0x00000f00
			movi @a4, CTRL_ALU_GPR
			invoke _emit_insn
		end
		ret
	end

// _emit_mov_cb0(ctx, dst, cb_byte_off) -> i64
_emit_mov_cb0:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, ta @ abi.t0
		frame save abi.lr, align 16
			a1 = a1 & 0xff
			a1 = a1 << 16
			movi @ta, (ALU_MOV + FORM_RCR) | (PRED_PT << 12)
			a1 = a1 | ta
			a2 = a2 & 0xffff
			a2 = a2 << 6
			a3 = 0x00000f00
			movi @a4, CTRL_ALU_GPR
			invoke _emit_insn
		end
		ret
	end

// _emit_buf_addr(ctx, buf_idx, idx_reg) -> i64
// Computes 64-bit byte address buf[buf_idx] + idx_reg * 4 into even scratch pair S0:S1.
_emit_buf_addr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx @ abi.s0, bidx @ abi.s1, ireg @ abi.s2
			ctx := a0
			bidx := a1
			ireg := a2
			// S2 = c[0][bidx * 8]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 2
			a2 := bidx
			a2 = a2 << 3
			invoke _emit_mov_cb0
			if rv ~= 0 then
				goto .ba_done
			end
			// S3 = c[0][bidx * 8 + 4]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 3
			a2 := bidx
			a2 = a2 << 3
			a2 = a2 + 4
			invoke _emit_mov_cb0
			if rv ~= 0 then
				goto .ba_done
			end
			// IMAD.WIDE.U32 S0, ireg, 4, S2 (0x825)
			a0 := ctx
			ta = mem32[ctx + LowerCtx.scr]
			ta = ta << 16
			movi @tb, (ALU_IMAD64 + FORM_RIR) | (PRED_PT << 12)
			ta = ta | tb
			tb := ireg
			tb = tb & 0xff
			tb = tb << 24
			a1 := ta
			a1 = a1 | tb
			a2 = 4
			a3 = mem32[ctx + LowerCtx.scr]
			a3 = a3 + 2
			movi @tb, PRED_PT << 17
			a3 = a3 | tb
			movi @a4, CTRL_ALU_GPR
			invoke _emit_insn
			.ba_done:
		end
		ret
	end

// _emit_cmp_pred(ctx, dst_pred, lhs_reg, rhs_reg, cmp_op, cmp_type) -> i64
_emit_cmp_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = 1
			match a4
				when shir.SH_CMP_LT goto .cp_lt
				when shir.SH_CMP_LE goto .cp_le
				when shir.SH_CMP_GT goto .cp_gt
				when shir.SH_CMP_GE goto .cp_ge
				when shir.SH_CMP_EQ goto .cp_eq
				when shir.SH_CMP_NE goto .cp_ne
				else
					goto .cp_lt
			end
			.cp_lt:
			ta = 1
			goto .cp_mapped
			.cp_le:
			ta = 3
			goto .cp_mapped
			.cp_gt:
			ta = 4
			goto .cp_mapped
			.cp_ge:
			ta = 6
			goto .cp_mapped
			.cp_eq:
			ta = 2
			goto .cp_mapped
			.cp_ne:
			ta = 5
			.cp_mapped:
			// ta = NVIDIA cmp code, a1 = dst_pred, a2 = lhs_reg, a3 = rhs_reg, a5 = cmp_type
			ta = ta << 12
			tb := a1
			tb = tb & 7
			tb = tb << 17
			ta = ta | tb
			movi @tb, (PRED_PT << 20) | (PRED_PT << 23)
			ta = ta | tb
			if a5 == shir.SH_CMPTYPE_F32 then
				movi @tb, (ALU_FSETP + FORM_RRR) | (PRED_PT << 12) | (GPR_RZ << 16)
			else
				if a5 == shir.SH_CMPTYPE_S32 then
					ta = ta | (1 << 9)
				end
				ta = ta | (PRED_PT << 4)
				movi @tb, (ALU_ISETP + FORM_RRR) | (PRED_PT << 12) | (GPR_RZ << 16)
			end
			// Pack DW0 = tb | (lhs << 24), DW1 = rhs, DW2 = ta
			a1 := a2
			a1 = a1 & 0xff
			a1 = a1 << 24
			a1 = a1 | tb
			a2 := a3
			a2 = a2 & 0xff
			a3 := ta
			movi @a4, CTRL_ALU_PRED
			invoke _emit_insn
		end
		ret
	end

// _patch_rel(ctx, insn_off, target_off, is_bra)
_patch_rel:
	do
		let ctx @ abi.arg0, ioff @ abi.arg1, toff @ abi.arg2, is_bra @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		ta := toff
		tb := ioff
		tb = tb + INSN_BYTES
		ta = ta - tb
		tb = mem64[ctx + LowerCtx.out_buf]
		tb = tb + ioff
		mem32[tb + 4] = ta
		if is_bra ~= 0 then
			ta = ta >> 32
			movi @tb, 0x3ffff
			ta = ta & tb
			tb = mem64[ctx + LowerCtx.out_buf]
			tb = tb + ioff
			tb = mem32[tb + 8]
			// Clear bits [17:0] of DW2 before inserting sign-extended high delta
			tb = tb >> 18
			tb = tb << 18
			ta = ta | tb
			tb = mem64[ctx + LowerCtx.out_buf]
			tb = tb + ioff
			mem32[tb + 8] = ta
		end
		ret
	end

lower:
	do
		let a4 @ abi.arg4, a5 @ abi.arg5
		a4 = nvr.SM_AMPERE_80
		a5 = 0
		tail_invoke lower_with_prov
	end

lower_sm:
	do
		let a5 @ abi.arg5
		a5 = 0
		tail_invoke lower_with_prov
	end

lower_with_prov:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lctx: u8[480], cur_op: u64, tmp_a: u64, tmp_b: u64), align 16
			let ctx @ abi.s0, ops @ abi.s1, cnt @ abi.s2
			let idx @ abi.s3, art @ abi.s4

			// Validate inputs
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			if a4 <u 70 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			if a4 >u 89 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end

			ops = mem64[a0 + shir.ShaderIr.ops]
			cnt = mem64[a0 + shir.ShaderIr.count]
			if ops == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			if cnt == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end

			art := a3
			addr_stack @ctx, frame.lctx

			// Zero LowerCtx header (first 88 bytes)
			ta = 0
			tb = 0
			while ta <u 88 do
				mem64[ctx + ta] = tb
				ta = ta + 8
			end
			mem64[ctx + LowerCtx.out_buf] = a1
			mem64[ctx + LowerCtx.cap_bytes] = a2
			mem64[ctx + LowerCtx.prov] = a5
			mem32[ctx + LowerCtx.sm] = a4

			// Extract num_bufs & stage from ShaderIr.num_bufs
			ta = mem32[a0 + shir.ShaderIr.num_bufs]
			tb := ta
			tb = tb & 0xff
			if tb >u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			mem32[ctx + LowerCtx.num_bufs] = tb
			ta = ta >> 8
			ta = ta & 0xff
			mem32[ctx + LowerCtx.stage] = ta

			ta = mem32[a0 + shir.ShaderIr.local_x]
			if ta == 0 then
				ta = 1
			end
			mem32[ctx + LowerCtx.local_x] = ta
			ta = mem32[a0 + shir.ShaderIr.local_y]
			if ta == 0 then
				ta = 1
			end
			mem32[ctx + LowerCtx.local_y] = ta
			ta = mem32[a0 + shir.ShaderIr.local_z]
			if ta == 0 then
				ta = 1
			end
			mem32[ctx + LowerCtx.local_z] = ta

			// ---- Pre-scan pass: max_vreg (tmp_a), cf nesting (tmp_b), barrier/shared ----
			ta = 3
			mem64[stack + frame.tmp_a] = ta
			ta = 0
			mem64[stack + frame.tmp_b] = ta
			idx = 0
			while idx <u cnt do
				ta := idx
				ta = ta << 3
				ta = ta + ops
				tb = mem8[ta + shir.ShaderIrOp.op]
				if tb == shir.SH_OP_SHARED_BYTES then
					tb = mem32[ta + shir.ShaderIrOp.imm32]
					movi @a1, shir.SH_MAX_SHARED_BYTES
					if tb >u a1 then
						rv = gt.GPU_ERR_INVALID
						goto .done
					end
					mem32[ctx + LowerCtx.shared_bytes] = tb
				elseif tb == shir.SH_OP_BARRIER then
					tb = 1
					mem32[ctx + LowerCtx.used_barrier] = tb
				elseif tb == shir.SH_OP_IF then
					tb = mem64[stack + frame.tmp_b]
					tb = tb + 1
					if tb >u CF_MAX then
						rv = gt.GPU_ERR_UNSUPPORTED
						goto .done
					end
					mem64[stack + frame.tmp_b] = tb
				elseif tb == shir.SH_OP_WHILE_BEGIN then
					tb = mem64[stack + frame.tmp_b]
					tb = tb + 1
					if tb >u CF_MAX then
						rv = gt.GPU_ERR_UNSUPPORTED
						goto .done
					end
					mem64[stack + frame.tmp_b] = tb
				elseif tb == shir.SH_OP_ENDIF then
					tb = mem64[stack + frame.tmp_b]
					if tb == 0 then
						rv = gt.GPU_ERR_INVALID
						goto .done
					end
					tb = tb - 1
					mem64[stack + frame.tmp_b] = tb
				elseif tb == shir.SH_OP_WHILE_END then
					tb = mem64[stack + frame.tmp_b]
					if tb == 0 then
						rv = gt.GPU_ERR_INVALID
						goto .done
					end
					tb = tb - 1
					mem64[stack + frame.tmp_b] = tb
				end
				// Update max_vreg conservatively across dst/src0/src1 (< MAX_VREG)
				tb = mem8[ta + shir.ShaderIrOp.dst]
				if tb <u MAX_VREG then
					a1 = mem64[stack + frame.tmp_a]
					if tb >u a1 then
						mem64[stack + frame.tmp_a] = tb
					end
				end
				tb = mem8[ta + shir.ShaderIrOp.src0]
				if tb <u MAX_VREG then
					a1 = mem64[stack + frame.tmp_a]
					if tb >u a1 then
						mem64[stack + frame.tmp_a] = tb
					end
				end
				tb = mem8[ta + shir.ShaderIrOp.src1]
				if tb <u MAX_VREG then
					a1 = mem64[stack + frame.tmp_a]
					if tb >u a1 then
						mem64[stack + frame.tmp_a] = tb
					end
				end
				// Multi-register 4-wide ops
				tb = mem8[ta + shir.ShaderIrOp.op]
				if tb == shir.SH_OP_SAMPLE_TEX2D then
					tb = mem8[ta + shir.ShaderIrOp.dst]
					tb = tb + 3
					a1 = mem64[stack + frame.tmp_a]
					if tb >u a1 then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_UNPACK_UNORM4X8_F32 then
					tb = mem8[ta + shir.ShaderIrOp.dst]
					tb = tb + 3
					a1 = mem64[stack + frame.tmp_a]
					if tb >u a1 then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_PACK_UNORM4X8_F32 then
					tb = mem8[ta + shir.ShaderIrOp.src0]
					tb = tb + 3
					a1 = mem64[stack + frame.tmp_a]
					if tb >u a1 then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_FS_OUT then
					tb = mem8[ta + shir.ShaderIrOp.src0]
					tb = tb + 3
					a1 = mem64[stack + frame.tmp_a]
					if tb >u a1 then
						mem64[stack + frame.tmp_a] = tb
					end
				end
				idx = idx + 1
			end
			ta = mem64[stack + frame.tmp_b]
			if ta ~= 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end

			// Even-aligned scratch base S0..S5 = (max_vreg + 2) & ~1; +2 HW PC GPRs
			ta = mem64[stack + frame.tmp_a]
			ta = ta + 2
			ta = ta & 0xfe
			mem32[ctx + LowerCtx.scr] = ta
			ta = ta + 8
			if ta <u 8 then
				ta = 8
			end
			mem32[ctx + LowerCtx.full_regs] = ta

			// ---- Main Lowering Loop ----
			idx = 0
			while idx <u cnt do
				mem32[ctx + LowerCtx.cur_ir_idx] = idx
				ta := idx
				ta = ta << 3
				ta = ta + ops
				mem64[stack + frame.cur_op] = ta
				tb = mem8[ta + shir.ShaderIrOp.op]

				match tb
					when shir.SH_OP_END goto .op_end
					when shir.SH_OP_MOV_IMM goto .op_mov_imm
					when shir.SH_OP_MOV_UNIFORM goto .op_mov_unif
					when shir.SH_OP_MOV_SYS goto .op_mov_sys
					when shir.SH_OP_ADD_U32 goto .op_add_u32
					when shir.SH_OP_SUB_U32 goto .op_sub_u32
					when shir.SH_OP_MUL_U32 goto .op_mul_u32
					when shir.SH_OP_AND_U32 goto .op_and_u32
					when shir.SH_OP_OR_U32 goto .op_or_u32
					when shir.SH_OP_XOR_U32 goto .op_xor_u32
					when shir.SH_OP_SHL_U32_IMM goto .op_shl_imm
					when shir.SH_OP_SHR_U32_IMM goto .op_shr_u_imm
					when shir.SH_OP_ADD_U32_IMM goto .op_add_u32_imm
					when shir.SH_OP_AND_U32_IMM goto .op_and_u32_imm
					when shir.SH_OP_OR_U32_IMM goto .op_or_u32_imm
					when shir.SH_OP_STORE_U32 goto .op_store_u32
					when shir.SH_OP_LOAD_U32 goto .op_load_u32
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
					when shir.SH_OP_U32_TO_F32 goto .op_u32_to_f32
					when shir.SH_OP_F32_TO_U32 goto .op_f32_to_u32
					when shir.SH_OP_S32_TO_F32 goto .op_s32_to_f32
					when shir.SH_OP_F32_TO_S32 goto .op_f32_to_s32
					when shir.SH_OP_IF goto .op_if
					when shir.SH_OP_ELSE goto .op_else
					when shir.SH_OP_ENDIF goto .op_endif
					when shir.SH_OP_WHILE_BEGIN goto .op_while_begin
					when shir.SH_OP_WHILE_COND goto .op_while_cond
					when shir.SH_OP_WHILE_END goto .op_while_end
					when shir.SH_OP_LOAD_SHARED_U32 goto .op_load_shared
					when shir.SH_OP_STORE_SHARED_U32 goto .op_store_shared
					when shir.SH_OP_BARRIER goto .op_barrier
					when shir.SH_OP_ATOMIC_ADD_U32 goto .op_atom_add_u32
					when shir.SH_OP_SHARED_BYTES goto .next_op
					when shir.SH_OP_BARY_F goto .op_bary_f
					when shir.SH_OP_SAMPLE_TEX2D goto .op_sample_tex2d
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
					when shir.SH_OP_FS_OUT goto .op_fs_out
					when shir.SH_OP_ATOMIC_ADD_F32 goto .op_atom_add_f32
					when shir.SH_OP_ATOMIC_CAS_U32 goto .op_atom_cas_u32
					when shir.SH_OP_VS_EXPORT_PRIM_ID goto .op_vs_prim_id
					when shir.SH_OP_BFE_U32 goto .op_bfe_u32
					when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .op_unpack_unorm4x8
					when shir.SH_OP_PACK_UNORM4X8_F32 goto .op_pack_unorm4x8
					when shir.SH_OP_FSAT goto .op_fsat
					when shir.SH_OP_SHR_S32_IMM goto .op_shr_s_imm
					when shir.SH_OP_MIN_U32 goto .op_min_u32
					when shir.SH_OP_MAX_U32 goto .op_max_u32
					when shir.SH_OP_MIN_S32 goto .op_min_s32
					when shir.SH_OP_MAX_S32 goto .op_max_s32
					else
						rv = gt.GPU_ERR_UNSUPPORTED
						goto .done
				end

				// -------- 0: END --------
				.op_end:
				a0 := ctx
				movi @a1, OP_EXIT | (PRED_PT << 12)
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				goto .emit_epilogue

				// -------- 1: MOV_IMM --------
				.op_mov_imm:
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				invoke _emit_mov_imm
				goto .check_err

				// -------- 2: MOV_UNIFORM --------
				.op_mov_unif:
				ta = mem64[stack + frame.cur_op]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				if tb >=u MAX_UNIFS then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				tb = tb << 2
				tb = tb + nvr.CB0_UNIF_BASE
				a2 := tb
				invoke _emit_mov_cb0
				goto .check_err

				// -------- 3: MOV_SYS --------
				.op_mov_sys:
				ta = mem64[stack + frame.cur_op]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				if tb <=u shir.SH_SYS_LOCAL_ID_Z then
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					movi @ta, OP_S2R | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = 0
					tb = tb + SR_TID_X
					tb = tb << 8
					a3 := tb
					movi @a4, CTRL_DEC_W
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				elseif tb <=u shir.SH_SYS_WG_ID_Z then
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					movi @ta, OP_S2R | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = 0
					tb = tb - shir.SH_SYS_WG_ID_X
					tb = tb + SR_CTAID_X
					tb = tb << 8
					a3 := tb
					movi @a4, CTRL_DEC_W
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				elseif tb <=u shir.SH_SYS_GLOBAL_ID_Z then
					tb = tb - shir.SH_SYS_GLOBAL_ID_X
					mem64[stack + frame.tmp_a] = tb
					// S2R S0, SR_CTAID.d
					ta = mem32[ctx + LowerCtx.scr]
					a1 := ta
					a1 = a1 << 16
					movi @ta, OP_S2R | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = 0
					tb = tb + SR_CTAID_X
					tb = tb << 8
					a3 := tb
					movi @a4, CTRL_DEC_W
					a0 := ctx
					invoke _emit_insn
					if rv ~= 0 then
						goto .done
					end
					// S2R S1, SR_TID.d
					ta = mem32[ctx + LowerCtx.scr]
					ta = ta + 1
					a1 := ta
					a1 = a1 << 16
					movi @ta, OP_S2R | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = 0
					tb = mem64[stack + frame.tmp_a]
					tb = tb + SR_TID_X
					tb = tb << 8
					a3 := tb
					movi @a4, CTRL_DEC_W
					a0 := ctx
					invoke _emit_insn
					if rv ~= 0 then
						goto .done
					end
					// IMAD dst, S0, local_d, S1
					tb = mem64[stack + frame.tmp_a]
					if tb == 0 then
						a2 = mem32[ctx + LowerCtx.local_x]
					elseif tb == 1 then
						a2 = mem32[ctx + LowerCtx.local_y]
					else
						a2 = mem32[ctx + LowerCtx.local_z]
					end
					ta = mem64[stack + frame.cur_op]
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					ta = mem32[ctx + LowerCtx.scr]
					ta = ta << 24
					a1 = a1 | ta
					movi @ta, (ALU_IMAD + FORM_RIR) | (PRED_PT << 12)
					a1 = a1 | ta
					a3 = mem32[ctx + LowerCtx.scr]
					a3 = a3 + 1
					movi @ta, PRED_PT << 17
					a3 = a3 | ta
					movi @a4, CTRL_ALU_GPR
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				elseif tb <=u shir.SH_SYS_IN_UV_W then
					// VS ALD dst, a[0x80 + (sys_id - 9) * 4]
					tb = tb - shir.SH_SYS_IN_POS_X
					tb = tb << 2
					tb = tb + 0x80
					tb = tb << 8
					tb = tb | GPR_RZ
					a2 := tb
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					movi @ta, OP_ALD | (PRED_PT << 12) | (GPR_RZ << 24)
					a1 = a1 | ta
					a3 = 0
					movi @a4, CTRL_DEC_W
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				elseif tb == shir.SH_SYS_INSTANCE_ID then
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					movi @ta, OP_ALD | (PRED_PT << 12) | (GPR_RZ << 24)
					a1 = a1 | ta
					movi @a2, (0x2f8 << 8) | GPR_RZ
					a3 = 0
					movi @a4, CTRL_DEC_W
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				else
					// SH_SYS_PRIM_ID (22): IPA dst, a[0x60] (constant)
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					movi @ta, OP_IPA | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = GPR_RZ
					movi @a3, (0x60 >> 2) | (1 << 14) | (PRED_PT << 17)
					movi @a4, CTRL_DEC_W
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				end

				// -------- 4: ADD_U32 --------
				.op_add_u32:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_IADD3 + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a3, DW2_IADD3_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 5: SUB_U32 --------
				.op_sub_u32:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_IADD3 + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @tb, 0x80000000
				a2 = a2 | tb
				movi @a3, DW2_IADD3_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 6: MUL_U32 --------
				.op_mul_u32:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_IMAD + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a3, GPR_RZ | (PRED_PT << 17)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 7..9: AND / OR / XOR_U32 --------
				.op_and_u32:
				tb = LUT_AND
				goto .do_lop3_rr
				.op_or_u32:
				tb = LUT_OR
				goto .do_lop3_rr
				.op_xor_u32:
				tb = LUT_XOR
				.do_lop3_rr:
				a3 := tb
				a3 = a3 << 8
				movi @tb, DW2_LOP3_BASE
				a3 = a3 | tb
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_LOP3 + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 10: SHL_U32_IMM --------
				.op_shl_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a2 = a2 & 31
				movi @a3, DW2_SHF_SHL
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 11: SHR_U32_IMM --------
				.op_shr_u_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (GPR_RZ << 24) | (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a2 = a2 & 31
				a3 = mem8[ta + shir.ShaderIrOp.src0]
				movi @tb, DW2_SHF_SHRU
				a3 = a3 | tb
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 12: ADD_U32_IMM --------
				.op_add_u32_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_IADD3 + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				movi @a3, DW2_IADD3_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 13..14: AND / OR_U32_IMM --------
				.op_and_u32_imm:
				tb = LUT_AND
				goto .do_lop3_ri
				.op_or_u32_imm:
				tb = LUT_OR
				.do_lop3_ri:
				a3 := tb
				a3 = a3 << 8
				movi @tb, DW2_LOP3_BASE
				a3 = a3 | tb
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_LOP3 + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 15: STORE_U32 --------
				.op_store_u32:
				ta = mem64[stack + frame.cur_op]
				tb = mem8[ta + shir.ShaderIrOp.dst]
				if tb >=u MAX_BUFS then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				a0 := ctx
				a1 := tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _emit_buf_addr
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				ta = mem32[ctx + LowerCtx.scr]
				ta = ta << 24
				tb = mem32[ctx + LowerCtx.sm]
				if tb <u 73 then
					movi @a1, OP_STG_SM70 | (PRED_PT << 12)
					a1 = a1 | ta
					movi @a3, (1 << 8) | (4 << 9) | (0xa << 13) | (1 << 20)
				elseif tb <u 80 then
					movi @a1, OP_STG_SM75 | (PRED_PT << 12)
					a1 = a1 | ta
					movi @a3, UGPR_URZ | (1 << 8) | (4 << 9) | (0xa << 13) | (1 << 20) | (1 << 26) | (1 << 27)
				else
					movi @a1, OP_STG_SM75 | (PRED_PT << 12)
					a1 = a1 | ta
					movi @a3, UGPR_URZ | (1 << 8) | (4 << 9) | (0x7 << 13) | (1 << 20) | (1 << 26) | (1 << 27)
				end
				movi @a4, CTRL_DEC_R
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 16: LOAD_U32 --------
				.op_load_u32:
				ta = mem64[stack + frame.cur_op]
				tb = mem8[ta + shir.ShaderIrOp.src0]
				if tb >=u MAX_BUFS then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				a0 := ctx
				a1 := tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				invoke _emit_buf_addr
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				ta = mem32[ctx + LowerCtx.scr]
				ta = ta << 24
				a1 = a1 | ta
				tb = mem32[ctx + LowerCtx.sm]
				if tb <u 73 then
					movi @ta, OP_LDG_SM70 | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = 0
					movi @a3, (1 << 8) | (4 << 9) | (0xa << 13) | (PRED_PT << 17) | (1 << 20)
				elseif tb <u 80 then
					movi @ta, OP_LDG_SM75 | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = UGPR_URZ
					movi @a3, (1 << 8) | (4 << 9) | (0xa << 13) | (PRED_PT << 17) | (1 << 20) | (1 << 26) | (1 << 27)
				else
					movi @ta, OP_LDG_SM75 | (PRED_PT << 12)
					a1 = a1 | ta
					a2 = UGPR_URZ
					movi @a3, (1 << 8) | (4 << 9) | (0x7 << 13) | (PRED_PT << 17) | (1 << 20) | (1 << 26) | (1 << 27)
				end
				movi @a4, CTRL_DEC_RW
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 17: MOV_REG --------
				.op_mov_reg:
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _emit_mov_reg
				goto .check_err

				// -------- 18: FADD --------
				.op_fadd:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				a3 = 0
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 19: FSUB --------
				.op_fsub:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @tb, 0x80000000
				a2 = a2 | tb
				a3 = 0
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 20: FMUL --------
				.op_fmul:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FMUL + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a3, DW2_FMUL_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 21..22: FMIN / FMAX --------
				.op_fmin:
				movi @a3, DW2_PT_COND
				goto .do_fmnmx
				.op_fmax:
				movi @a3, DW2_NPT_COND
				.do_fmnmx:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FMNMX + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 23: FMA --------
				.op_fma:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FFMA + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				a3 = mem32[ta + shir.ShaderIrOp.imm32]
				a3 = a3 & 0xff
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 24: FNEG --------
				.op_fneg:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_LOP3 + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				movi @a2, 0x80000000
				movi @a3, DW2_LOP3_BASE | (LUT_XOR << 8)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 25: FABS --------
				.op_fabs:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_LOP3 + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				movi @a2, 0x7fffffff
				movi @a3, DW2_LOP3_BASE | (LUT_AND << 8)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 26..28, 49..50, 68..69: MUFU ops --------
				.op_frcp:
				tb = MUFU_RCP
				goto .do_mufu
				.op_frsq:
				tb = MUFU_RSQ
				goto .do_mufu
				.op_fsqrt:
				tb = MUFU_SQRT
				goto .do_mufu
				.op_fexp2:
				tb = MUFU_EX2
				goto .do_mufu
				.op_flog2:
				tb = MUFU_LG2
				goto .do_mufu
				.op_fsin_turn:
				tb = MUFU_SIN
				goto .do_mufu
				.op_fcos_turn:
				tb = MUFU_COS
				.do_mufu:
				a3 := tb
				a3 = a3 << 10
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_MUFU + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 29: FFLOOR (FRND.F32.RM) --------
				.op_ffloor:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_FRND + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (2 << 11) | (1 << 14) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 30: U32_TO_F32 --------
				.op_u32_to_f32:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_I2F + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (2 << 11) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 31: F32_TO_U32 --------
				.op_f32_to_u32:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_F2I + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (2 << 11) | (3 << 14) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 32: S32_TO_F32 --------
				.op_s32_to_f32:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_I2F + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (1 << 10) | (2 << 11) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 33: F32_TO_S32 --------
				.op_f32_to_s32:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_F2I + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (1 << 8) | (2 << 11) | (3 << 14) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 34: IF --------
				.op_if:
				tb = mem32[ctx + LowerCtx.cf_depth]
				if tb >=u CF_MAX then
					rv = gt.GPU_ERR_UNSUPPORTED
					goto .done
				end
				mem64[stack + frame.tmp_a] = tb
				// BCLEAR B_k
				a1 := tb
				a1 = a1 << 24
				movi @ta, OP_BCLEAR | (PRED_PT << 12) | (GPR_RZ << 16)
				a1 = a1 | ta
				a2 = 0
				movi @a3, 1 << 20
				movi @a4, CTRL_CF_DRAIN
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// Compute cf_stack[depth] offset = depth * 24 + 88
				ta = mem64[stack + frame.tmp_a]
				tb := ta
				tb = tb << 4
				ta = ta << 3
				tb = tb + ta
				tb = tb + LowerCtx.cf_stack
				tb = tb + ctx
				ta = 1
				mem32[tb + CfEntry.kind] = ta
				ta = mem64[stack + frame.tmp_a]
				mem32[tb + CfEntry.bar_id] = ta
				ta = mem64[ctx + LowerCtx.pos]
				mem32[tb + CfEntry.bssy_off] = ta
				ta = 0
				mem32[tb + CfEntry.has_else] = ta
				mem64[stack + frame.tmp_b] = tb
				// Emit BSSY B_k, 0
				a1 = mem64[stack + frame.tmp_a]
				a1 = a1 << 16
				movi @ta, OP_BSSY | (PRED_PT << 12)
				a1 = a1 | ta
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_YLD
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// CMP -> P0
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = PRED_P0
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				a3 = mem8[ta + shir.ShaderIrOp.src1]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				a4 := tb
				a4 = a4 & 0xff
				a5 := tb
				a5 = a5 >> 8
				a5 = a5 & 0xff
				invoke _emit_cmp_pred
				if rv ~= 0 then
					goto .done
				end
				// Record BRA offset & emit @!P0 BRA 0
				tb = mem64[stack + frame.tmp_b]
				ta = mem64[ctx + LowerCtx.pos]
				mem32[tb + CfEntry.bra_off] = ta
				a0 := ctx
				movi @a1, OP_BRA | (8 << 12)
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.tmp_a]
				ta = ta + 1
				mem32[ctx + LowerCtx.cf_depth] = ta
				goto .next_op

				// -------- 35: ELSE --------
				.op_else:
				ta = mem32[ctx + LowerCtx.cf_depth]
				if ta == 0 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				ta = ta - 1
				tb := ta
				tb = tb << 4
				ta = ta << 3
				tb = tb + ta
				tb = tb + LowerCtx.cf_stack
				tb = tb + ctx
				ta = mem32[tb + CfEntry.kind]
				if ta ~= 1 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				mem64[stack + frame.tmp_b] = tb
				ta = mem64[ctx + LowerCtx.pos]
				mem32[tb + CfEntry.else_off] = ta
				ta = 1
				mem32[tb + CfEntry.has_else] = ta
				a0 := ctx
				movi @a1, OP_BRA | (PRED_PT << 12)
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				tb = mem64[stack + frame.tmp_b]
				a0 := ctx
				a1 = mem32[tb + CfEntry.bra_off]
				a2 = mem64[ctx + LowerCtx.pos]
				a3 = 1
				invoke _patch_rel
				goto .next_op

				// -------- 36: ENDIF --------
				.op_endif:
				ta = mem32[ctx + LowerCtx.cf_depth]
				if ta == 0 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				ta = ta - 1
				mem32[ctx + LowerCtx.cf_depth] = ta
				tb := ta
				tb = tb << 4
				ta = ta << 3
				tb = tb + ta
				tb = tb + LowerCtx.cf_stack
				tb = tb + ctx
				ta = mem32[tb + CfEntry.kind]
				if ta ~= 1 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				mem64[stack + frame.tmp_b] = tb
				// Patch BSSY -> pos
				a0 := ctx
				a1 = mem32[tb + CfEntry.bssy_off]
				a2 = mem64[ctx + LowerCtx.pos]
				a3 = 0
				invoke _patch_rel
				// Patch BRA -> pos
				tb = mem64[stack + frame.tmp_b]
				ta = mem32[tb + CfEntry.has_else]
				if ta ~= 0 then
					a1 = mem32[tb + CfEntry.else_off]
				else
					a1 = mem32[tb + CfEntry.bra_off]
				end
				a0 := ctx
				a2 = mem64[ctx + LowerCtx.pos]
				a3 = 1
				invoke _patch_rel
				// Emit BSYNC B_k
				tb = mem64[stack + frame.tmp_b]
				a1 = mem32[tb + CfEntry.bar_id]
				a1 = a1 << 16
				movi @ta, OP_BSYNC | (PRED_PT << 12)
				a1 = a1 | ta
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 37: WHILE_BEGIN --------
				.op_while_begin:
				tb = mem32[ctx + LowerCtx.cf_depth]
				if tb >=u CF_MAX then
					rv = gt.GPU_ERR_UNSUPPORTED
					goto .done
				end
				mem64[stack + frame.tmp_a] = tb
				// BCLEAR B_k
				a1 := tb
				a1 = a1 << 24
				movi @ta, OP_BCLEAR | (PRED_PT << 12) | (GPR_RZ << 16)
				a1 = a1 | ta
				a2 = 0
				movi @a3, 1 << 20
				movi @a4, CTRL_CF_DRAIN
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.tmp_a]
				tb := ta
				tb = tb << 4
				ta = ta << 3
				tb = tb + ta
				tb = tb + LowerCtx.cf_stack
				tb = tb + ctx
				ta = 2
				mem32[tb + CfEntry.kind] = ta
				ta = mem64[stack + frame.tmp_a]
				mem32[tb + CfEntry.bar_id] = ta
				ta = mem64[ctx + LowerCtx.pos]
				mem32[tb + CfEntry.bssy_off] = ta
				ta = 0
				mem32[tb + CfEntry.has_else] = ta
				mem64[stack + frame.tmp_b] = tb
				// Emit BSSY B_k, 0
				a1 = mem64[stack + frame.tmp_a]
				a1 = a1 << 16
				movi @ta, OP_BSSY | (PRED_PT << 12)
				a1 = a1 | ta
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_YLD
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// Loop header offset -> else_off
				tb = mem64[stack + frame.tmp_b]
				ta = mem64[ctx + LowerCtx.pos]
				mem32[tb + CfEntry.else_off] = ta
				ta = mem64[stack + frame.tmp_a]
				ta = ta + 1
				mem32[ctx + LowerCtx.cf_depth] = ta
				goto .next_op

				// -------- 38: WHILE_COND --------
				.op_while_cond:
				ta = mem32[ctx + LowerCtx.cf_depth]
				if ta == 0 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				ta = ta - 1
				tb := ta
				tb = tb << 4
				ta = ta << 3
				tb = tb + ta
				tb = tb + LowerCtx.cf_stack
				tb = tb + ctx
				ta = mem32[tb + CfEntry.kind]
				if ta ~= 2 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				mem64[stack + frame.tmp_b] = tb
				// CMP -> P0
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = PRED_P0
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				a3 = mem8[ta + shir.ShaderIrOp.src1]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				a4 := tb
				a4 = a4 & 0xff
				a5 := tb
				a5 = a5 >> 8
				a5 = a5 & 0xff
				invoke _emit_cmp_pred
				if rv ~= 0 then
					goto .done
				end
				// @!P0 BREAK B_k
				tb = mem64[stack + frame.tmp_b]
				a1 = mem32[tb + CfEntry.bar_id]
				a1 = a1 << 16
				movi @ta, OP_BREAK | (8 << 12)
				a1 = a1 | ta
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// @!P0 BRA @exit
				tb = mem64[stack + frame.tmp_b]
				ta = mem64[ctx + LowerCtx.pos]
				mem32[tb + CfEntry.bra_off] = ta
				ta = 1
				mem32[tb + CfEntry.has_else] = ta
				a0 := ctx
				movi @a1, OP_BRA | (8 << 12)
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				invoke _emit_insn
				goto .check_err

				// -------- 39: WHILE_END --------
				.op_while_end:
				ta = mem32[ctx + LowerCtx.cf_depth]
				if ta == 0 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				ta = ta - 1
				mem32[ctx + LowerCtx.cf_depth] = ta
				tb := ta
				tb = tb << 4
				ta = ta << 3
				tb = tb + ta
				tb = tb + LowerCtx.cf_stack
				tb = tb + ctx
				ta = mem32[tb + CfEntry.kind]
				if ta ~= 2 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				mem64[stack + frame.tmp_b] = tb
				ta = mem64[ctx + LowerCtx.pos]
				mem64[stack + frame.tmp_a] = ta
				// Back-edge BRA @hdr
				a0 := ctx
				movi @a1, OP_BRA | (PRED_PT << 12)
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				tb = mem64[stack + frame.tmp_b]
				a0 := ctx
				a1 = mem64[stack + frame.tmp_a]
				a2 = mem32[tb + CfEntry.else_off]
				a3 = 1
				invoke _patch_rel
				// Patch BSSY -> pos
				tb = mem64[stack + frame.tmp_b]
				a0 := ctx
				a1 = mem32[tb + CfEntry.bssy_off]
				a2 = mem64[ctx + LowerCtx.pos]
				a3 = 0
				invoke _patch_rel
				// Patch exit BRA -> pos
				tb = mem64[stack + frame.tmp_b]
				ta = mem32[tb + CfEntry.has_else]
				if ta ~= 0 then
					a0 := ctx
					a1 = mem32[tb + CfEntry.bra_off]
					a2 = mem64[ctx + LowerCtx.pos]
					a3 = 1
					invoke _patch_rel
				end
				// BSYNC B_k
				tb = mem64[stack + frame.tmp_b]
				a1 = mem32[tb + CfEntry.bar_id]
				a1 = a1 << 16
				movi @ta, OP_BSYNC | (PRED_PT << 12)
				a1 = a1 | ta
				a2 = 0
				movi @a3, DW2_PT_COND
				movi @a4, CTRL_CF_DRAIN
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 40: LOAD_SHARED_U32 --------
				.op_load_shared:
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = 2
				movi @a3, DW2_SHF_SHL
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem32[ctx + LowerCtx.scr]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, OP_LDS | (PRED_PT << 12)
				a1 = a1 | tb
				tb = mem32[ctx + LowerCtx.sm]
				if tb <u 73 then
					a2 = 0
					a3 = 4 << 9
				else
					a2 = UGPR_URZ
					movi @a3, (4 << 9) | (1 << 27)
				end
				movi @a4, CTRL_DEC_RW
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 41: STORE_SHARED_U32 --------
				.op_store_shared:
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = 2
				movi @a3, DW2_SHF_SHL
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				ta = mem32[ctx + LowerCtx.scr]
				ta = ta << 24
				tb = mem32[ctx + LowerCtx.sm]
				if tb <u 73 then
					movi @a1, OP_STS_SM70 | (PRED_PT << 12)
					a1 = a1 | ta
					a3 = 4 << 9
				else
					movi @a1, OP_STS_SM75 | (PRED_PT << 12)
					a1 = a1 | ta
					movi @a3, UGPR_URZ | (4 << 9) | (1 << 27)
				end
				movi @a4, CTRL_DEC_R
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 42: BARRIER --------
				.op_barrier:
				a0 := ctx
				movi @a1, OP_MEMBAR | (PRED_PT << 12)
				a2 = 0
				a3 = 0
				movi @a4, CTRL_BAR_DRAIN
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				movi @a1, OP_BAR_SYNC | (PRED_PT << 12)
				a2 = 0
				a3 = 0
				movi @a4, CTRL_BAR_DRAIN
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				movi @a1, OP_NOP | (PRED_PT << 12)
				a2 = 0
				a3 = 0
				movi @a4, CTRL_NOP_DRAIN
				invoke _emit_insn
				goto .check_err

				// -------- 43 & 71: ATOMIC_ADD_U32 / ATOMIC_ADD_F32 --------
				.op_atom_add_u32:
				tb = 0
				goto .do_atom_add
				.op_atom_add_f32:
				tb = 3
				.do_atom_add:
				mem64[stack + frame.tmp_a] = tb
				ta = mem64[stack + frame.cur_op]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				if tb >=u MAX_BUFS then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				a0 := ctx
				a1 := tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _emit_buf_addr
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem32[ctx + LowerCtx.scr]
				tb = tb << 24
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				ta = mem64[stack + frame.tmp_a]
				ta = ta << 9
				tb = mem32[ctx + LowerCtx.sm]
				if tb <u 73 then
					movi @tb, OP_ATOMG_SM70 | (PRED_PT << 12)
					a1 = a1 | tb
					movi @a3, (1 << 8) | (0xa << 13) | (PRED_PT << 17) | (1 << 20)
				elseif tb <u 80 then
					movi @tb, OP_ATOMG_SM75 | (PRED_PT << 12)
					a1 = a1 | tb
					movi @a3, UGPR_URZ | (1 << 6) | (1 << 8) | (0xa << 13) | (PRED_PT << 17) | (1 << 20) | (1 << 27)
				else
					movi @tb, OP_ATOMG_SM75 | (PRED_PT << 12)
					a1 = a1 | tb
					movi @a3, UGPR_URZ | (1 << 6) | (1 << 8) | (0x7 << 13) | (PRED_PT << 17) | (1 << 20) | (1 << 27)
				end
				a3 = a3 | ta
				movi @a4, CTRL_DEC_RW
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 45: BARY_F --------
				.op_bary_f:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, OP_IPA | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = GPR_RZ
				a3 = mem32[ta + shir.ShaderIrOp.imm32]
				a3 = a3 + 32
				a3 = a3 & 0xff
				movi @tb, PRED_PT << 17
				a3 = a3 | tb
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 46: SAMPLE_TEX2D --------
				.op_sample_tex2d:
				ta = mem64[stack + frame.cur_op]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				if tb >=u MAX_TEXS then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				mem64[stack + frame.tmp_a] = tb
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _emit_mov_reg
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				invoke _emit_mov_reg
				if rv ~= 0 then
					goto .done
				end
				tb = mem64[stack + frame.tmp_a]
				tb = tb << 2
				tb = tb + nvr.CB0_TEX_BASE
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 2
				a2 := tb
				invoke _emit_mov_cb0
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				ta = mem32[ctx + LowerCtx.scr]
				tb := ta
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, OP_TEX_BINDLESS | (PRED_PT << 12)
				a1 = a1 | tb
				a2 := ta
				a2 = a2 + 2
				movi @tb, (1 << 27) | (1 << 29)
				a2 = a2 | tb
				movi @a3, GPR_RZ | (0xf << 8) | (PRED_PT << 17) | (1 << 20)
				movi @a4, CTRL_DEC_RW
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 47..48: FSIN / FCOS (radians * 1/(2*pi) -> MUFU.SIN/COS) --------
				.op_fsin:
				tb = MUFU_SIN
				goto .do_trig_rad
				.op_fcos:
				tb = MUFU_COS
				.do_trig_rad:
				mem64[stack + frame.tmp_a] = tb
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FMUL + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				movi @a2, F32_INV_2PI
				movi @a3, DW2_FMUL_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_MUFU + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ctx + LowerCtx.scr]
				a3 = mem64[stack + frame.tmp_a]
				a3 = a3 << 10
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 51: FFRACT --------
				.op_ffract:
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				movi @tb, (ALU_FRND + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (2 << 11) | (1 << 14) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ctx + LowerCtx.scr]
				movi @tb, 0x80000000
				a2 = a2 | tb
				a3 = 0
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 52: SELECT --------
				.op_select:
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = PRED_P0
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a2 = a2 & 0xff
				a3 = GPR_RZ
				a4 = shir.SH_CMP_NE
				a5 = shir.SH_CMPTYPE_U32
				invoke _emit_cmp_pred
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_SEL + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				a3 = PRED_P0 << 23
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 53: F16_LO_TO_F32 --------
				.op_f16_lo:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_F2F + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (2 << 11) | (1 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 54: F16_HI_TO_F32 --------
				.op_f16_hi:
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				movi @tb, (GPR_RZ << 24) | (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = 16
				a3 = mem8[ta + shir.ShaderIrOp.src0]
				movi @tb, DW2_SHF_SHRU
				a3 = a3 | tb
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (ALU_F2F + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ctx + LowerCtx.scr]
				movi @a3, (2 << 11) | (1 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 55: PACK_F16 --------
				.op_pack_f16:
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				movi @tb, (ALU_F2F + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @a3, (1 << 11) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a1 = a1 << 16
				movi @tb, (ALU_F2F + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a3, (1 << 11) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// PRMT dst, S0, 0x5410, S1
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				ta = mem32[ctx + LowerCtx.scr]
				tb := ta
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_PRMT + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				movi @a2, 0x5410
				a3 := ta
				a3 = a3 + 1
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 56..57: DDX / DDY --------
				.op_ddx:
				tb = 1
				goto .do_deriv
				.op_ddy:
				tb = 2
				.do_deriv:
				mem64[stack + frame.tmp_a] = tb
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, OP_SHFL_IMM | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem64[stack + frame.tmp_a]
				a2 = a2 << 21
				movi @tb, (0x1f << 8) | (3 << 26)
				a2 = a2 | tb
				movi @a3, PRED_PT << 17
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem32[ctx + LowerCtx.scr]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @tb, 0x80000000
				a2 = a2 | tb
				a3 = 0
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 58: CMP --------
				.op_cmp:
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = PRED_P0
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				a3 = mem8[ta + shir.ShaderIrOp.src1]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				a4 := tb
				a4 = a4 & 0xff
				a5 := tb
				a5 = a5 >> 8
				a5 = a5 & 0xff
				invoke _emit_cmp_pred
				if rv ~= 0 then
					goto .done
				end
				// SEL dst, RZ, 1, !P0
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (GPR_RZ << 24) | (ALU_SEL + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = 1
				movi @a3, (8 + PRED_P0) << 23
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 59: FADD_IMM --------
				.op_fadd_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRI) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a3 = GPR_RZ
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 60: FSUB_IMM --------
				.op_fsub_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRI) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				movi @tb, 0x80000000
				a2 = a2 ^ tb
				a3 = GPR_RZ
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 61: FMUL_IMM --------
				.op_fmul_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FMUL + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				movi @a3, DW2_FMUL_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 62..63: FMIN_IMM / FMAX_IMM --------
				.op_fmin_imm:
				movi @a3, DW2_PT_COND
				goto .do_fmnmx_imm
				.op_fmax_imm:
				movi @a3, DW2_NPT_COND
				.do_fmnmx_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FMNMX + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 64: FRSUB_IMM --------
				.op_frsub_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRI) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a3 = GPR_RZ | (1 << 8)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 65: FMAMK --------
				.op_fmamk:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FFMA + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a3 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 66: FMAAK --------
				.op_fmaak:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FFMA + FORM_RRI) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a3 = mem8[ta + shir.ShaderIrOp.src1]
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 67: FNMA --------
				.op_fnma:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FFMA + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				a3 = mem32[ta + shir.ShaderIrOp.imm32]
				a3 = a3 & 0xff
				a3 = a3 | (1 << 8)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 70: FS_OUT --------
				.op_fs_out:
				ta = mem64[stack + frame.cur_op]
				tb = mem8[ta + shir.ShaderIrOp.dst]
				if tb >=u shir.SH_MRT_MAX then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				tb = tb << 2
				mem64[stack + frame.tmp_a] = tb
				ta = mem8[ta + shir.ShaderIrOp.src0]
				mem64[stack + frame.tmp_b] = ta
				if tb ~= ta then
					a0 := ctx
					a1 := tb
					a2 := ta
					invoke _emit_mov_reg
					if rv ~= 0 then
						goto .done
					end
					a0 := ctx
					a1 = mem64[stack + frame.tmp_a]
					a1 = a1 + 1
					a2 = mem64[stack + frame.tmp_b]
					a2 = a2 + 1
					invoke _emit_mov_reg
					if rv ~= 0 then
						goto .done
					end
					a0 := ctx
					a1 = mem64[stack + frame.tmp_a]
					a1 = a1 + 2
					a2 = mem64[stack + frame.tmp_b]
					a2 = a2 + 2
					invoke _emit_mov_reg
					if rv ~= 0 then
						goto .done
					end
					a0 := ctx
					a1 = mem64[stack + frame.tmp_a]
					a1 = a1 + 3
					a2 = mem64[stack + frame.tmp_b]
					a2 = a2 + 3
					invoke _emit_mov_reg
					goto .check_err
				end
				goto .next_op

				// -------- 72: ATOMIC_CAS_U32 --------
				.op_atom_cas_u32:
				ta = mem64[stack + frame.cur_op]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				tb = tb & 0xff
				if tb >=u MAX_BUFS then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				a0 := ctx
				a1 := tb
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _emit_buf_addr
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem32[ctx + LowerCtx.scr]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, OP_ATOMG_CAS | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				tb = tb >> 8
				tb = tb & 0xff
				ta = mem32[ctx + LowerCtx.sm]
				if ta <u 80 then
					movi @a3, (1 << 8) | (0xa << 13) | (PRED_PT << 17) | (1 << 20)
				else
					movi @a3, (1 << 8) | (0x7 << 13) | (PRED_PT << 17) | (1 << 20)
				end
				a3 = a3 | tb
				movi @a4, CTRL_DEC_RW
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 73: VS_EXPORT_PRIM_ID --------
				.op_vs_prim_id:
				ta = mem64[stack + frame.cur_op]
				movi @a1, OP_AST | (PRED_PT << 12) | (GPR_RZ << 24)
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				movi @tb, 0x60 << 8
				a2 = a2 | tb
				a3 = GPR_RZ
				movi @a4, CTRL_DEC_R
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 74: BFE_U32 --------
				.op_bfe_u32:
				ta = mem64[stack + frame.cur_op]
				tb = mem32[ta + shir.ShaderIrOp.imm32]
				tb = tb >> 8
				tb = tb & 0xff
				if tb == 0 then
					a0 := ctx
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a2 = 0
					invoke _emit_mov_imm
					goto .check_err
				end
				if tb >=u 32 then
					movi @ta, 0xffffffff
				else
					ta = 1
					while tb >u 0 do
						ta = ta << 1
						tb = tb - 1
					end
					ta = ta - 1
				end
				mem64[stack + frame.tmp_a] = ta
				// S0 = src0 >> (off & 31)
				ta = mem64[stack + frame.cur_op]
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				movi @tb, (GPR_RZ << 24) | (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a2 = a2 & 31
				a3 = mem8[ta + shir.ShaderIrOp.src0]
				movi @tb, DW2_SHF_SHRU
				a3 = a3 | tb
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// dst = S0 & mask
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem32[ctx + LowerCtx.scr]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_LOP3 + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem64[stack + frame.tmp_a]
				movi @a3, DW2_LOP3_BASE | (LUT_AND << 8)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 75: UNPACK_UNORM4X8_F32 --------
				.op_unpack_unorm4x8:
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 4
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _emit_mov_reg
				if rv ~= 0 then
					goto .done
				end
				ta = 0
				mem64[stack + frame.tmp_a] = ta
				.uu_loop:
				ta = mem64[stack + frame.tmp_a]
				if ta >=u 4 then
					goto .next_op
				end
				// S0 = S4 >> (lane * 8)
				a2 := ta
				a2 = a2 << 3
				ta = mem32[ctx + LowerCtx.scr]
				a1 := ta
				a1 = a1 << 16
				movi @tb, (GPR_RZ << 24) | (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a3 := ta
				a3 = a3 + 4
				movi @tb, DW2_SHF_SHRU
				a3 = a3 | tb
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// S0 = S0 & 0xff
				ta = mem32[ctx + LowerCtx.scr]
				a1 := ta
				a1 = a1 << 16
				tb := ta
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_LOP3 + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = 0xff
				movi @a3, DW2_LOP3_BASE | (LUT_AND << 8)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// I2F.F32.U32 S0, S0
				ta = mem32[ctx + LowerCtx.scr]
				a1 := ta
				a1 = a1 << 16
				movi @tb, (ALU_I2F + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 := ta
				movi @a3, (2 << 11) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// FMUL (dst + lane), S0, 1/255.0
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				tb = mem64[stack + frame.tmp_a]
				a1 = a1 + tb
				a1 = a1 << 16
				tb = mem32[ctx + LowerCtx.scr]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FMUL + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				movi @a2, F32_INV_255
				movi @a3, DW2_FMUL_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.tmp_a]
				ta = ta + 1
				mem64[stack + frame.tmp_a] = ta
				goto .uu_loop

				// -------- 76: PACK_UNORM4X8_F32 --------
				.op_pack_unorm4x8:
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 4
				a2 = 0
				invoke _emit_mov_imm
				if rv ~= 0 then
					goto .done
				end
				ta = 0
				mem64[stack + frame.tmp_a] = ta
				.pu_loop:
				ta = mem64[stack + frame.tmp_a]
				if ta >=u 4 then
					goto .pu_done
				end
				// FADD.SAT S0, v[src0+lane], RZ
				tb = mem64[stack + frame.cur_op]
				tb = mem8[tb + shir.ShaderIrOp.src0]
				tb = tb + ta
				tb = tb << 24
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 << 16
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = GPR_RZ
				movi @a3, 1 << 13
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// FMUL S0, S0, 255.0
				ta = mem32[ctx + LowerCtx.scr]
				a1 := ta
				a1 = a1 << 16
				tb := ta
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FMUL + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				movi @a2, F32_255
				movi @a3, DW2_FMUL_DEF
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// F2I.U32.F32.RN S0, S0
				ta = mem32[ctx + LowerCtx.scr]
				a1 := ta
				a1 = a1 << 16
				movi @tb, (ALU_F2I + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 := ta
				movi @a3, (2 << 11) | (2 << 20)
				movi @a4, CTRL_DEC_W
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				// S0 <<= lane * 8 if lane > 0
				tb = mem64[stack + frame.tmp_a]
				if tb >u 0 then
					a2 := tb
					a2 = a2 << 3
					ta = mem32[ctx + LowerCtx.scr]
					a1 := ta
					a1 = a1 << 16
					tb := ta
					tb = tb << 24
					a1 = a1 | tb
					movi @tb, (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
					a1 = a1 | tb
					movi @a3, DW2_SHF_SHL
					movi @a4, CTRL_ALU_GPR
					a0 := ctx
					invoke _emit_insn
					if rv ~= 0 then
						goto .done
					end
				end
				// S4 = S4 | S0
				ta = mem32[ctx + LowerCtx.scr]
				tb := ta
				tb = tb + 4
				a1 := tb
				a1 = a1 << 16
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_LOP3 + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 := ta
				movi @a3, DW2_LOP3_BASE | (LUT_OR << 8)
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.tmp_a]
				ta = ta + 1
				mem64[stack + frame.tmp_a] = ta
				goto .pu_loop
				.pu_done:
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = mem32[ctx + LowerCtx.scr]
				a2 = a2 + 4
				invoke _emit_mov_reg
				goto .check_err

				// -------- 77: FSAT --------
				.op_fsat:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				tb = mem8[ta + shir.ShaderIrOp.src0]
				tb = tb << 24
				a1 = a1 | tb
				movi @tb, (ALU_FADD + FORM_RRR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = GPR_RZ
				movi @a3, 1 << 13
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 78: SHR_S32_IMM --------
				.op_shr_s_imm:
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 << 16
				movi @tb, (GPR_RZ << 24) | (ALU_SHF + FORM_RIR) | (PRED_PT << 12)
				a1 = a1 | tb
				a2 = mem32[ta + shir.ShaderIrOp.imm32]
				a2 = a2 & 31
				a3 = mem8[ta + shir.ShaderIrOp.src0]
				movi @tb, DW2_SHF_SHRS
				a3 = a3 | tb
				movi @a4, CTRL_ALU_GPR
				a0 := ctx
				invoke _emit_insn
				goto .check_err

				// -------- 79..82: MIN/MAX U32/S32 --------
				.op_min_u32:
				ta = 0
				tb = 1
				goto .do_imnmx
				.op_max_u32:
				ta = 0
				tb = 0
				goto .do_imnmx
				.op_min_s32:
				ta = 1
				tb = 1
				goto .do_imnmx
				.op_max_s32:
				ta = 1
				tb = 0
				.do_imnmx:
				mem64[stack + frame.tmp_a] = ta // signed
				mem64[stack + frame.tmp_b] = tb // is_min
				ta = mem32[ctx + LowerCtx.sm]
				if ta >=u 75 then
					ta = mem64[stack + frame.cur_op]
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					tb = mem8[ta + shir.ShaderIrOp.src0]
					tb = tb << 24
					a1 = a1 | tb
					movi @tb, (ALU_IMNMX + FORM_RRR) | (PRED_PT << 12)
					a1 = a1 | tb
					a2 = mem8[ta + shir.ShaderIrOp.src1]
					tb = mem64[stack + frame.tmp_b]
					if tb ~= 0 then
						movi @a3, DW2_PT_COND
					else
						movi @a3, DW2_NPT_COND
					end
					tb = mem64[stack + frame.tmp_a]
					if tb ~= 0 then
						a3 = a3 | (1 << 9)
					end
					movi @a4, CTRL_ALU_GPR
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				else
					// SM70 fallback: ISETP + SEL
					ta = mem64[stack + frame.cur_op]
					a0 := ctx
					a1 = PRED_P0
					a2 = mem8[ta + shir.ShaderIrOp.src0]
					a3 = mem8[ta + shir.ShaderIrOp.src1]
					tb = mem64[stack + frame.tmp_b]
					if tb ~= 0 then
						a4 = shir.SH_CMP_LT
					else
						a4 = shir.SH_CMP_GT
					end
					tb = mem64[stack + frame.tmp_a]
					if tb ~= 0 then
						a5 = shir.SH_CMPTYPE_S32
					else
						a5 = shir.SH_CMPTYPE_U32
					end
					invoke _emit_cmp_pred
					if rv ~= 0 then
						goto .done
					end
					ta = mem64[stack + frame.cur_op]
					a1 = mem8[ta + shir.ShaderIrOp.dst]
					a1 = a1 << 16
					tb = mem8[ta + shir.ShaderIrOp.src0]
					tb = tb << 24
					a1 = a1 | tb
					movi @tb, (ALU_SEL + FORM_RRR) | (PRED_PT << 12)
					a1 = a1 | tb
					a2 = mem8[ta + shir.ShaderIrOp.src1]
					a3 = PRED_P0 << 23
					movi @a4, CTRL_ALU_GPR
					a0 := ctx
					invoke _emit_insn
					goto .check_err
				end

				.check_err:
				if rv ~= 0 then
					goto .done
				end
				.next_op:
				idx = idx + 1
			end

			// Implicit EXIT if shader lacked SH_OP_END
			a0 := ctx
			movi @a1, OP_EXIT | (PRED_PT << 12)
			a2 = 0
			movi @a3, DW2_PT_COND
			movi @a4, CTRL_CF_DRAIN
			invoke _emit_insn
			if rv ~= 0 then
				goto .done
			end

			.emit_epilogue:
			// Mandatory trailing BRA $ (self-branch: byte_delta = -16)
			a0 := ctx
			movi @a1, OP_BRA | (PRED_PT << 12)
			movi @a2, 0xfffffff0
			movi @a3, 0x0003ffff | DW2_PT_COND
			movi @a4, CTRL_PAD_NOP
			invoke _emit_insn
			if rv ~= 0 then
				goto .done
			end

			// Pad with NOPs to 128-byte CODE_ALIGN boundary
			.pad_loop:
			ta = mem64[ctx + LowerCtx.pos]
			ta = ta & (CODE_ALIGN - 1)
			if ta == 0 then
				goto .pad_done
			end
			a0 := ctx
			movi @a1, OP_NOP | (PRED_PT << 12)
			a2 = 0
			a3 = 0
			movi @a4, CTRL_PAD_NOP
			invoke _emit_insn
			if rv ~= 0 then
				goto .done
			end
			goto .pad_loop
			.pad_done:

			// Populate optional ShaderArtifact (32 bytes)
			if art ~= 0 then
				ta = mem64[ctx + LowerCtx.pos]
				mem64[art + shir.ShaderArtifact.code_bytes] = ta
				ta = ta >> 4
				mem32[art + shir.ShaderArtifact.instr_units] = ta
				ta = mem32[ctx + LowerCtx.full_regs]
				mem32[art + shir.ShaderArtifact.full_regs] = ta
				ta = nvr.CB0_SIZE >> 4
				mem32[art + shir.ShaderArtifact.const_vec4s] = ta
				ta = nvr.CB0_BUF_CBASE_VEC4
				mem32[art + shir.ShaderArtifact.buf_cbase] = ta
				ta = nvr.CB0_USER_CBASE_VEC4
				mem32[art + shir.ShaderArtifact.user_cbase] = ta
				ta = mem32[ctx + LowerCtx.used_barrier]
				tb = mem32[ctx + LowerCtx.shared_bytes]
				tb = tb >> 4
				tb = tb << 8
				ta = ta | tb
				mem32[art + shir.ShaderArtifact.flags] = ta
			end

			rv = mem64[ctx + LowerCtx.pos]
			.done:
		end
		ret
	end
end
