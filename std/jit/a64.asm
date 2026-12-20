// std/jit/a64.asm — Layer 1: Freestanding Portable AArch64 + Scalar FP Machine-Code Emitter
// Dependencies: `std/jit/codebuf.asm`.
// Emits 0 bytes on import. Single `text` region (caller emits `mem.text`, `cb.text`, `a64.text`).
// Pin-safe across all 6 ABIs (never touches `abi.s5`/`r15`/`x28` or `x18`).
// Zero OS imports, zero hidden allocation.

module_version 1, 0, 0

import "codebuf.asm" as cb

// ---- Register & Condition Code Constants ----

enum Reg
	X0  = 0
	X1  = 1
	X2  = 2
	X3  = 3
	X4  = 4
	X5  = 5
	X6  = 6
	X7  = 7
	X8  = 8
	X9  = 9
	X10 = 10
	X11 = 11
	X12 = 12
	X13 = 13
	X14 = 14
	X15 = 15
	X16 = 16
	X17 = 17
	X18 = 18
	X19 = 19
	X20 = 20
	X21 = 21
	X22 = 22
	X23 = 23
	X24 = 24
	X25 = 25
	X26 = 26
	X27 = 27
	X28 = 28 // advise:ignore std-pin-safety
	X29 = 29
	X30 = 30
	XZR = 31
	SP  = 31
end

enum FReg
	D0  = 0
	D1  = 1
	D2  = 2
	D3  = 3
	D4  = 4
	D5  = 5
	D6  = 6
	D7  = 7
	D8  = 8
	D9  = 9
	D10 = 10
	D11 = 11
	D12 = 12
	D13 = 13
	D14 = 14
	D15 = 15
	D16 = 16
	D17 = 17
	D18 = 18
	D19 = 19
	D20 = 20
	D21 = 21
	D22 = 22
	D23 = 23
	D24 = 24
	D25 = 25
	D26 = 26
	D27 = 27
	D28 = 28
	D29 = 29
	D30 = 30
	D31 = 31
end

enum Cc
	EQ = 0
	NE = 1
	CS = 2
	CC = 3
	MI = 4
	PL = 5
	VS = 6
	VC = 7
	HI = 8
	LS = 9
	GE = 10
	LT = 11
	GT = 12
	LE = 13
	AL = 14
end

REG_X0  = 0 // advise:ignore enum-opportunity
REG_X1  = 1
REG_X2  = 2
REG_X3  = 3
REG_X4  = 4
REG_X5  = 5
REG_X6  = 6
REG_X7  = 7
REG_X8  = 8
REG_X9  = 9
REG_X10 = 10
REG_X11 = 11
REG_X12 = 12
REG_X13 = 13
REG_X14 = 14
REG_X15 = 15
REG_X16 = 16
REG_X17 = 17
REG_X18 = 18
REG_X19 = 19
REG_X20 = 20
REG_X21 = 21
REG_X22 = 22
REG_X23 = 23
REG_X24 = 24
REG_X25 = 25
REG_X26 = 26
REG_X27 = 27
REG_X28 = 28
REG_X29 = 29
REG_X30 = 30
REG_XZR = 31
REG_SP  = 31

REG_D0  = 0 // advise:ignore enum-opportunity
REG_D1  = 1
REG_D2  = 2
REG_D3  = 3
REG_D4  = 4
REG_D5  = 5
REG_D6  = 6
REG_D7  = 7
REG_D8  = 8
REG_D9  = 9
REG_D10 = 10
REG_D11 = 11
REG_D12 = 12
REG_D13 = 13
REG_D14 = 14
REG_D15 = 15
REG_D16 = 16
REG_D17 = 17
REG_D18 = 18
REG_D19 = 19
REG_D20 = 20
REG_D21 = 21
REG_D22 = 22
REG_D23 = 23
REG_D24 = 24
REG_D25 = 25
REG_D26 = 26
REG_D27 = 27
REG_D28 = 28
REG_D29 = 29
REG_D30 = 30
REG_D31 = 31

CC_EQ = 0 // advise:ignore enum-opportunity
CC_NE = 1
CC_CS = 2
CC_CC = 3
CC_MI = 4
CC_PL = 5
CC_VS = 6
CC_VC = 7
CC_HI = 8
CC_LS = 9
CC_GE = 10
CC_LT = 11
CC_GT = 12
CC_LE = 13
CC_AL = 14

// ---- Internal Helper Contracts ----

contract _emit_stub
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// ---- Public Routine Contracts ----

// hydro: function movz(b: *cb.CodeBuf, rd: u8, imm16: u16, shift16: u8)
contract movz
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function movk(b: *cb.CodeBuf, rd: u8, imm16: u16, shift16: u8)
contract movk
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function mov_u64(b: *cb.CodeBuf, rd: u8, imm64: u64)
contract mov_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function mov_rr(b: *cb.CodeBuf, rd: u8, rn: u8)
contract mov_rr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function add_rr(b: *cb.CodeBuf, rd: u8, rn: u8, rm: u8)
contract add_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function add_imm(b: *cb.CodeBuf, rd: u8, rn: u8, imm12: u16)
contract add_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function sub_rr(b: *cb.CodeBuf, rd: u8, rn: u8, rm: u8)
contract sub_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function sub_imm(b: *cb.CodeBuf, rd: u8, rn: u8, imm12: u16)
contract sub_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function and_rr(b: *cb.CodeBuf, rd: u8, rn: u8, rm: u8)
contract and_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function orr_rr(b: *cb.CodeBuf, rd: u8, rn: u8, rm: u8)
contract orr_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function eor_rr(b: *cb.CodeBuf, rd: u8, rn: u8, rm: u8)
contract eor_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function lsl_imm(b: *cb.CodeBuf, rd: u8, rn: u8, shift: u8)
contract lsl_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function lsr_imm(b: *cb.CodeBuf, rd: u8, rn: u8, shift: u8)
contract lsr_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function asr_imm(b: *cb.CodeBuf, rd: u8, rn: u8, shift: u8)
contract asr_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function mul_rr(b: *cb.CodeBuf, rd: u8, rn: u8, rm: u8)
contract mul_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ldr64(b: *cb.CodeBuf, rt: u8, rn: u8, byte_off: u32)
contract ldr64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function str64(b: *cb.CodeBuf, rt: u8, rn: u8, byte_off: u32)
contract str64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function stp_pre(b: *cb.CodeBuf, rt1: u8, rt2: u8, neg_off: i32)
contract stp_pre
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ldp_post(b: *cb.CodeBuf, rt1: u8, rt2: u8, pos_off: i32)
contract ldp_post
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmp_rr(b: *cb.CodeBuf, rn: u8, rm: u8)
contract cmp_rr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmp_imm(b: *cb.CodeBuf, rn: u8, imm12: u16)
contract cmp_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function blr(b: *cb.CodeBuf, rn: u8)
contract blr
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ret_op(b: *cb.CodeBuf)
contract ret_op
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function nop_op(b: *cb.CodeBuf)
contract nop_op
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function b_stub(b: *cb.CodeBuf): u32
contract b_stub
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function bl_stub(b: *cb.CodeBuf): u32
contract bl_stub
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function bcond_stub(b: *cb.CodeBuf, cc: u8): u32
contract bcond_stub
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function cbz_stub(b: *cb.CodeBuf, rt: u8): u32
contract cbz_stub
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function cbnz_stub(b: *cb.CodeBuf, rt: u8): u32
contract cbnz_stub
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function fmov_d_x(b: *cb.CodeBuf, dd: u8, xn: u8)
contract fmov_d_x
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fmov_x_d(b: *cb.CodeBuf, xd: u8, dn: u8)
contract fmov_x_d
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fadd_d(b: *cb.CodeBuf, dd: u8, dn: u8, dm: u8)
contract fadd_d
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fsub_d(b: *cb.CodeBuf, dd: u8, dn: u8, dm: u8)
contract fsub_d
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fmul_d(b: *cb.CodeBuf, dd: u8, dn: u8, dm: u8)
contract fmul_d
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fdiv_d(b: *cb.CodeBuf, dd: u8, dn: u8, dm: u8)
contract fdiv_d
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fsqrt_d(b: *cb.CodeBuf, dd: u8, dn: u8)
contract fsqrt_d
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fcmp_d(b: *cb.CodeBuf, dn: u8, dm: u8)
contract fcmp_d
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function scvtf_d_x(b: *cb.CodeBuf, dd: u8, xn: u8)
contract scvtf_d_x
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fcvtzs_x_d(b: *cb.CodeBuf, xd: u8, dn: u8)
contract fcvtzs_x_d
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ---- Code ----

region text, align=16

_emit_stub:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let b_s @ abi.s0, insn_s @ abi.s1, off_s @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			b_s = a0
			insn_s = a1

			a0 = b_s
			invoke cb.pos
			off_s = res

			a0 = b_s
			a1 = insn_s
			invoke cb.write_u32

			res = off_s
		end
		ret
	end

// ---- GP Emitters ----

movz:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xD2800000
		a3 &= 3
		a3 <<= 21
		t0 |= a3
		a2 &= 0xFFFF
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

movk:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xF2800000
		a3 &= 3
		a3 <<= 21
		t0 |= a3
		a2 &= 0xFFFF
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

mov_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, rd_s @ abi.s1, imm_s @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			b_s = a0
			rd_s = a1
			imm_s = a2

			a0 = b_s
			a1 = rd_s
			a2 = imm_s
			a2 &= 0xFFFF
			a3 = 0
			invoke movz

			a2 = imm_s
			a2 >>= 16
			a2 &= 0xFFFF
			if a2 ~= 0 then
				a0 = b_s
				a1 = rd_s
				a3 = 1
				invoke movk
			end

			a2 = imm_s
			a2 >>= 32
			a2 &= 0xFFFF
			if a2 ~= 0 then
				a0 = b_s
				a1 = rd_s
				a3 = 2
				invoke movk
			end

			a2 = imm_s
			a2 >>= 48
			a2 &= 0xFFFF
			if a2 ~= 0 then
				a0 = b_s
				a1 = rd_s
				a3 = 3
				invoke movk
			end
		end
		ret
	end

mov_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		// ORR Xd, XZR, Xm
		movi @t0, 0xAA0003E0
		a2 &= 31
		a2 <<= 16
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

add_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0x8B000000
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

add_imm:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0x91000000
		a3 &= 0xFFF
		a3 <<= 10
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

sub_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xCB000000
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

sub_imm:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xD1000000
		a3 &= 0xFFF
		a3 <<= 10
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

and_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0x8A000000
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

orr_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xAA000000
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

eor_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xCA000000
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

lsl_imm:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		// UBFM Xd, Xn, #((64 - shift) & 63), #(63 - shift)
		a3 &= 63
		t1 = 64
		t1 -= a3
		t1 &= 63
		t1 <<= 16
		movi @t0, 0xD3400000
		t0 |= t1
		t1 = 63
		t1 -= a3
		t1 <<= 10
		t0 |= t1
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

lsr_imm:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		// UBFM Xd, Xn, #shift, #63
		movi @t0, 0xD340FC00
		a3 &= 63
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

asr_imm:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		// SBFM Xd, Xn, #shift, #63
		movi @t0, 0x9340FC00
		a3 &= 63
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

mul_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		// MADD Xd, Xn, Xm, XZR
		movi @t0, 0x9B007C00
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

ldr64:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xF9400000
		a3 >>= 3
		a3 &= 0xFFF
		a3 <<= 10
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

str64:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0xF9000000
		a3 >>= 3
		a3 &= 0xFFF
		a3 <<= 10
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

stp_pre:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		// STP Xt1, Xt2, [SP, #neg_off]!
		movi @t0, 0xA98003E0
		a3 = sext32(a3)
		a3 >>>= 3
		a3 &= 0x7F
		a3 <<= 15
		t0 |= a3
		a2 &= 31
		a2 <<= 10
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

ldp_post:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		// LDP Xt1, Xt2, [SP], #pos_off
		movi @t0, 0xA8C003E0
		a3 = sext32(a3)
		a3 >>>= 3
		a3 &= 0x7F
		a3 <<= 15
		t0 |= a3
		a2 &= 31
		a2 <<= 10
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

cmp_rr:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		// SUBS XZR, Xn, Xm
		movi @t0, 0xEB00001F
		a2 &= 31
		a2 <<= 16
		t0 |= a2
		a1 &= 31
		a1 <<= 5
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

cmp_imm:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		// SUBS XZR, Xn, #imm12
		movi @t0, 0xF100001F
		a2 &= 0xFFF
		a2 <<= 10
		t0 |= a2
		a1 &= 31
		a1 <<= 5
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

blr:
	do
		let a1 @ abi.arg1
		let t0 @ abi.t0

		movi @t0, 0xD63F0000
		a1 &= 31
		a1 <<= 5
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

ret_op:
	do
		let a1 @ abi.arg1
		movi @a1, 0xD65F03C0
		tail_invoke cb.write_u32
	end

nop_op:
	do
		let a1 @ abi.arg1
		movi @a1, 0xD503201F
		tail_invoke cb.write_u32
	end

// ---- Branch Stubs ----

b_stub:
	do
		let a1 @ abi.arg1
		movi @a1, 0x14000000
		tail_invoke _emit_stub
	end

bl_stub:
	do
		let a1 @ abi.arg1
		movi @a1, 0x94000000
		tail_invoke _emit_stub
	end

bcond_stub:
	do
		let a1 @ abi.arg1
		let t0 @ abi.t0

		movi @t0, 0x54000000
		a1 &= 0x0F
		t0 |= a1
		a1 := t0
		tail_invoke _emit_stub
	end

cbz_stub:
	do
		let a1 @ abi.arg1
		let t0 @ abi.t0

		movi @t0, 0xB4000000
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke _emit_stub
	end

cbnz_stub:
	do
		let a1 @ abi.arg1
		let t0 @ abi.t0

		movi @t0, 0xB5000000
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke _emit_stub
	end

// ---- Scalar Double FP Emitters ----

fmov_d_x:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		movi @t0, 0x9E670000
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fmov_x_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		movi @t0, 0x9E660000
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fadd_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0x1E602800
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fsub_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0x1E603800
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fmul_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0x1E600800
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fdiv_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		movi @t0, 0x1E601800
		a3 &= 31
		a3 <<= 16
		t0 |= a3
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fsqrt_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		movi @t0, 0x1E61C000
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fcmp_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		movi @t0, 0x1E602000
		a2 &= 31
		a2 <<= 16
		t0 |= a2
		a1 &= 31
		a1 <<= 5
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

scvtf_d_x:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		movi @t0, 0x9E620000
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

fcvtzs_x_d:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		movi @t0, 0x9E780000
		a2 &= 31
		a2 <<= 5
		t0 |= a2
		a1 &= 31
		t0 |= a1
		a1 := t0
		tail_invoke cb.write_u32
	end

end
