// std/jit/x64.asm — Layer 1: Freestanding Portable x86-64 + SSE2 Machine-Code Emitter
// Dependencies: `std/jit/codebuf.asm`.
// Emits 0 bytes on import. Single `text` region (caller emits `mem.text`, `cb.text`, `x64.text`).
// Pin-safe across all 6 ABIs (never touches `abi.s5`/`r15`/`x28` or `x18`).
// Zero OS imports, zero hidden allocation.

module_version 1, 0, 0

import "codebuf.asm" as cb

// ---- Register & Condition Code Constants ----

enum Reg
	RAX = 0
	RCX = 1
	RDX = 2
	RBX = 3
	RSP = 4
	RBP = 5
	RSI = 6
	RDI = 7
	R8  = 8
	R9  = 9
	R10 = 10
	R11 = 11
	R12 = 12
	R13 = 13
	R14 = 14
	R15 = 15 // advise:ignore std-pin-safety
end

enum Xmm
	XMM0  = 0
	XMM1  = 1
	XMM2  = 2
	XMM3  = 3
	XMM4  = 4
	XMM5  = 5
	XMM6  = 6
	XMM7  = 7
	XMM8  = 8
	XMM9  = 9
	XMM10 = 10
	XMM11 = 11
	XMM12 = 12
	XMM13 = 13
	XMM14 = 14
	XMM15 = 15
end

REG_RAX = 0 // advise:ignore enum-opportunity
REG_RCX = 1
REG_RDX = 2
REG_RBX = 3
REG_RSP = 4
REG_RBP = 5
REG_RSI = 6
REG_RDI = 7
REG_R8  = 8
REG_R9  = 9
REG_R10 = 10
REG_R11 = 11
REG_R12 = 12
REG_R13 = 13
REG_R14 = 14
REG_R15 = 15

REG_XMM0  = 0 // advise:ignore enum-opportunity
REG_XMM1  = 1
REG_XMM2  = 2
REG_XMM3  = 3
REG_XMM4  = 4
REG_XMM5  = 5
REG_XMM6  = 6
REG_XMM7  = 7
REG_XMM8  = 8
REG_XMM9  = 9
REG_XMM10 = 10
REG_XMM11 = 11
REG_XMM12 = 12
REG_XMM13 = 13
REG_XMM14 = 14
REG_XMM15 = 15

CC_O  = 0 // advise:ignore enum-opportunity
CC_NO = 1
CC_B  = 2
CC_AE = 3
CC_E  = 4
CC_NE = 5
CC_BE = 6
CC_A  = 7
CC_S  = 8
CC_NS = 9
CC_P  = 10
CC_NP = 11
CC_L  = 12
CC_GE = 13
CC_LE = 14
CC_G  = 15

// ---- Internal Helper Contracts ----

contract _rex_w
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _rex_opt
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _modrm_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _alu_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _alu_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _shift_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _sse_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _sse_rexw_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// ---- Public Routine Contracts ----

// hydro: function mov_rr64(b: *cb.CodeBuf, dst: u8, src: u8)
contract mov_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function mov_ri32(b: *cb.CodeBuf, dst: u8, imm: u32)
contract mov_ri32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function mov_ri64(b: *cb.CodeBuf, dst: u8, imm: u64)
contract mov_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function mov_rm64(b: *cb.CodeBuf, dst: u8, base: u8, disp: i32)
contract mov_rm64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 192
	stack_net 0
end

// hydro: function mov_mr64(b: *cb.CodeBuf, base: u8, disp: i32, src: u8)
contract mov_mr64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 192
	stack_net 0
end

// hydro: function lea_rm(b: *cb.CodeBuf, dst: u8, base: u8, disp: i32)
contract lea_rm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 192
	stack_net 0
end

// hydro: function add_rr64(b: *cb.CodeBuf, dst: u8, src: u8)
contract add_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function sub_rr64(b: *cb.CodeBuf, dst: u8, src: u8)
contract sub_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function and_rr64(b: *cb.CodeBuf, dst: u8, src: u8)
contract and_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function or_rr64(b: *cb.CodeBuf, dst: u8, src: u8)
contract or_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function xor_rr64(b: *cb.CodeBuf, dst: u8, src: u8)
contract xor_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function cmp_rr64(b: *cb.CodeBuf, a: u8, c: u8)
contract cmp_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function test_rr64(b: *cb.CodeBuf, a: u8, c: u8)
contract test_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function add_ri64(b: *cb.CodeBuf, dst: u8, imm32: i32)
contract add_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function sub_ri64(b: *cb.CodeBuf, dst: u8, imm32: i32)
contract sub_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function cmp_ri64(b: *cb.CodeBuf, dst: u8, imm32: i32)
contract cmp_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function imul_rr64(b: *cb.CodeBuf, dst: u8, src: u8)
contract imul_rr64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function shl_ri64(b: *cb.CodeBuf, dst: u8, imm8: u8)
contract shl_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function shr_ri64(b: *cb.CodeBuf, dst: u8, imm8: u8)
contract shr_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function sar_ri64(b: *cb.CodeBuf, dst: u8, imm8: u8)
contract sar_ri64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function push_r64(b: *cb.CodeBuf, reg: u8)
contract push_r64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function pop_r64(b: *cb.CodeBuf, reg: u8)
contract pop_r64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function call_r64(b: *cb.CodeBuf, reg: u8)
contract call_r64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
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

// hydro: function jmp_rel32_stub(b: *cb.CodeBuf): u32
contract jmp_rel32_stub
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function jcc_rel32_stub(b: *cb.CodeBuf, cc: u8): u32
contract jcc_rel32_stub
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function movq_xmm_r64(b: *cb.CodeBuf, xmm: u8, r64: u8)
contract movq_xmm_r64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function movq_r64_xmm(b: *cb.CodeBuf, r64: u8, xmm: u8)
contract movq_r64_xmm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function addsd(b: *cb.CodeBuf, dst: u8, src: u8)
contract addsd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function subsd(b: *cb.CodeBuf, dst: u8, src: u8)
contract subsd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function mulsd(b: *cb.CodeBuf, dst: u8, src: u8)
contract mulsd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function divsd(b: *cb.CodeBuf, dst: u8, src: u8)
contract divsd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function sqrtsd(b: *cb.CodeBuf, dst: u8, src: u8)
contract sqrtsd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function ucomisd(b: *cb.CodeBuf, a: u8, c: u8)
contract ucomisd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function cvtsi2sd_r64(b: *cb.CodeBuf, xmm: u8, r64: u8)
contract cvtsi2sd_r64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function cvttsd2si_r64(b: *cb.CodeBuf, r64: u8, xmm: u8)
contract cvttsd2si_r64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function xorpd(b: *cb.CodeBuf, dst: u8, src: u8)
contract xorpd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// ---- Code ----

region text, align=16

_rex_w:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		a1 >>= 3
		a1 &= 1
		a1 <<= 2
		a2 >>= 3
		a2 &= 1
		t0 = 0x48
		t0 |= a1
		t0 |= a2
		a1 := t0
		tail_invoke cb.write_u8
	end

_rex_opt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		a1 >>= 3
		a1 &= 1
		a1 <<= 2
		a2 >>= 3
		a2 &= 1
		t0 = 0x40
		t0 |= a1
		t0 |= a2
		if t0 == 0x40 then
			ret
		end
		a1 := t0
		tail_invoke cb.write_u8
	end

_modrm_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let b_s @ abi.s0, rlo_s @ abi.s1, blo_s @ abi.s2, disp_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			rlo_s = a1
			rlo_s &= 7
			rlo_s <<= 3
			blo_s = a2
			blo_s &= 7
			disp_s = sext32(a3)

			// mod=00 when disp == 0 and base_lo != 5 (RBP/R13)
			if disp_s == 0 then
				if blo_s ~= 5 then
					a0 = b_s
					a1 = rlo_s
					a1 |= blo_s
					invoke cb.write_u8
					if blo_s == 4 then
						a0 = b_s
						a1 = 0x24
						invoke cb.write_u8
					end
					goto .modrm_done
				end
			end

			// mod=01 when disp fits in signed 8-bit [-128, 127]
			t0 = -128
			t1 = 127
			if disp_s >=s t0 then
				if disp_s <=s t1 then
					a0 = b_s
					a1 = 0x40
					a1 |= rlo_s
					a1 |= blo_s
					invoke cb.write_u8
					if blo_s == 4 then
						a0 = b_s
						a1 = 0x24
						invoke cb.write_u8
					end
					a0 = b_s
					a1 = disp_s
					a1 &= 0xFF
					invoke cb.write_u8
					goto .modrm_done
				end
			end

			// mod=10 with 32-bit displacement
			a0 = b_s
			a1 = 0x80
			a1 |= rlo_s
			a1 |= blo_s
			invoke cb.write_u8
			if blo_s == 4 then
				a0 = b_s
				a1 = 0x24
				invoke cb.write_u8
			end
			a0 = b_s
			a1 = disp_s
			invoke cb.write_u32

			.modrm_done:
		end
		ret
	end

_alu_rr64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, dst_s @ abi.s1, src_s @ abi.s2, op_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			dst_s = a1
			src_s = a2
			op_s = a3

			a0 = b_s
			a1 = src_s
			a2 = dst_s
			invoke _rex_w

			a0 = b_s
			a1 = op_s
			invoke cb.write_u8

			a0 = b_s
			a1 = src_s
			a1 &= 7
			a1 <<= 3
			a2 = dst_s
			a2 &= 7
			a1 |= a2
			a1 |= 0xC0
			invoke cb.write_u8
		end
		ret
	end

_alu_ri64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let b_s @ abi.s0, dst_s @ abi.s1, imm_s @ abi.s2, ext_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			dst_s = a1
			imm_s = sext32(a2)
			ext_s = a3

			a0 = b_s
			a1 = 0
			a2 = dst_s
			invoke _rex_w

			t0 = -128
			t1 = 127
			if imm_s >=s t0 then
				if imm_s <=s t1 then
					a0 = b_s
					a1 = 0x83
					invoke cb.write_u8

					a0 = b_s
					a1 = ext_s
					a1 &= 7
					a1 <<= 3
					a2 = dst_s
					a2 &= 7
					a1 |= a2
					a1 |= 0xC0
					invoke cb.write_u8

					a0 = b_s
					a1 = imm_s
					a1 &= 0xFF
					invoke cb.write_u8
					goto .alu_ri_done
				end
			end

			a0 = b_s
			a1 = 0x81
			invoke cb.write_u8

			a0 = b_s
			a1 = ext_s
			a1 &= 7
			a1 <<= 3
			a2 = dst_s
			a2 &= 7
			a1 |= a2
			a1 |= 0xC0
			invoke cb.write_u8

			a0 = b_s
			a1 = imm_s
			invoke cb.write_u32

			.alu_ri_done:
		end
		ret
	end

_shift_ri64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, dst_s @ abi.s1, imm_s @ abi.s2, ext_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			dst_s = a1
			imm_s = a2
			ext_s = a3

			a0 = b_s
			a1 = 0
			a2 = dst_s
			invoke _rex_w

			a0 = b_s
			a1 = 0xC1
			invoke cb.write_u8

			a0 = b_s
			a1 = ext_s
			a1 &= 7
			a1 <<= 3
			a2 = dst_s
			a2 &= 7
			a1 |= a2
			a1 |= 0xC0
			invoke cb.write_u8

			a0 = b_s
			a1 = imm_s
			a1 &= 0xFF
			invoke cb.write_u8
		end
		ret
	end

_sse_rr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, dst_s @ abi.s1, src_s @ abi.s2, po_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			dst_s = a1
			src_s = a2
			po_s = a3

			a0 = b_s
			a1 = po_s
			a1 >>= 8
			a1 &= 0xFF
			invoke cb.write_u8

			a0 = b_s
			a1 = dst_s
			a2 = src_s
			invoke _rex_opt

			a0 = b_s
			a1 = 0x0F
			invoke cb.write_u8

			a0 = b_s
			a1 = po_s
			a1 &= 0xFF
			invoke cb.write_u8

			a0 = b_s
			a1 = dst_s
			a1 &= 7
			a1 <<= 3
			a2 = src_s
			a2 &= 7
			a1 |= a2
			a1 |= 0xC0
			invoke cb.write_u8
		end
		ret
	end

_sse_rexw_rr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, reg_s @ abi.s1, rm_s @ abi.s2, po_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			reg_s = a1
			rm_s = a2
			po_s = a3

			a0 = b_s
			a1 = po_s
			a1 >>= 8
			a1 &= 0xFF
			invoke cb.write_u8

			a0 = b_s
			a1 = reg_s
			a2 = rm_s
			invoke _rex_w

			a0 = b_s
			a1 = 0x0F
			invoke cb.write_u8

			a0 = b_s
			a1 = po_s
			a1 &= 0xFF
			invoke cb.write_u8

			a0 = b_s
			a1 = reg_s
			a1 &= 7
			a1 <<= 3
			a2 = rm_s
			a2 &= 7
			a1 |= a2
			a1 |= 0xC0
			invoke cb.write_u8
		end
		ret
	end

// ---- Public GP Emitters ----

mov_rr64:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		a1 &= 15
		a2 &= 15
		if a1 == a2 then
			ret
		end
		a3 = 0x89
		tail_invoke _alu_rr64
	end

mov_ri32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b_s @ abi.s0, dst_s @ abi.s1, imm_s @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			b_s = a0
			dst_s = a1
			imm_s = a2

			a0 = b_s
			a1 = 0
			a2 = dst_s
			invoke _rex_opt

			a0 = b_s
			a1 = dst_s
			a1 &= 7
			a1 += 0xB8
			invoke cb.write_u8

			a0 = b_s
			a1 = imm_s
			invoke cb.write_u32
		end
		ret
	end

mov_ri64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let b_s @ abi.s0, dst_s @ abi.s1, imm_s @ abi.s2

		movi @t0, 0xFFFFFFFF
		if a2 <=u t0 then
			tail_invoke mov_ri32
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			b_s = a0
			dst_s = a1
			imm_s = a2

			a0 = b_s
			a1 = 0
			a2 = dst_s
			invoke _rex_w

			a0 = b_s
			a1 = dst_s
			a1 &= 7
			a1 += 0xB8
			invoke cb.write_u8

			a0 = b_s
			a1 = imm_s
			invoke cb.write_u64
		end
		ret
	end

mov_rm64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, dst_s @ abi.s1, base_s @ abi.s2, disp_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			dst_s = a1
			base_s = a2
			disp_s = a3

			a0 = b_s
			a1 = dst_s
			a2 = base_s
			invoke _rex_w

			a0 = b_s
			a1 = 0x8B
			invoke cb.write_u8

			a0 = b_s
			a1 = dst_s
			a2 = base_s
			a3 = disp_s
			invoke _modrm_mem
		end
		ret
	end

mov_mr64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, base_s @ abi.s1, disp_s @ abi.s2, src_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			base_s = a1
			disp_s = a2
			src_s = a3

			a0 = b_s
			a1 = src_s
			a2 = base_s
			invoke _rex_w

			a0 = b_s
			a1 = 0x89
			invoke cb.write_u8

			a0 = b_s
			a1 = src_s
			a2 = base_s
			a3 = disp_s
			invoke _modrm_mem
		end
		ret
	end

lea_rm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let b_s @ abi.s0, dst_s @ abi.s1, base_s @ abi.s2, disp_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			b_s = a0
			dst_s = a1
			base_s = a2
			disp_s = a3

			a0 = b_s
			a1 = dst_s
			a2 = base_s
			invoke _rex_w

			a0 = b_s
			a1 = 0x8D
			invoke cb.write_u8

			a0 = b_s
			a1 = dst_s
			a2 = base_s
			a3 = disp_s
			invoke _modrm_mem
		end
		ret
	end

add_rr64:
	do
		let a3 @ abi.arg3
		a3 = 0x01
		tail_invoke _alu_rr64
	end

sub_rr64:
	do
		let a3 @ abi.arg3
		a3 = 0x29
		tail_invoke _alu_rr64
	end

and_rr64:
	do
		let a3 @ abi.arg3
		a3 = 0x21
		tail_invoke _alu_rr64
	end

or_rr64:
	do
		let a3 @ abi.arg3
		a3 = 0x09
		tail_invoke _alu_rr64
	end

xor_rr64:
	do
		let a3 @ abi.arg3
		a3 = 0x31
		tail_invoke _alu_rr64
	end

cmp_rr64:
	do
		let a3 @ abi.arg3
		a3 = 0x39
		tail_invoke _alu_rr64
	end

test_rr64:
	do
		let a3 @ abi.arg3
		a3 = 0x85
		tail_invoke _alu_rr64
	end

add_ri64:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke _alu_ri64
	end

sub_ri64:
	do
		let a3 @ abi.arg3
		a3 = 5
		tail_invoke _alu_ri64
	end

cmp_ri64:
	do
		let a3 @ abi.arg3
		a3 = 7
		tail_invoke _alu_ri64
	end

imul_rr64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b_s @ abi.s0, dst_s @ abi.s1, src_s @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			b_s = a0
			dst_s = a1
			src_s = a2

			a0 = b_s
			a1 = dst_s
			a2 = src_s
			invoke _rex_w

			a0 = b_s
			a1 = 0x0F
			invoke cb.write_u8

			a0 = b_s
			a1 = 0xAF
			invoke cb.write_u8

			a0 = b_s
			a1 = dst_s
			a1 &= 7
			a1 <<= 3
			a2 = src_s
			a2 &= 7
			a1 |= a2
			a1 |= 0xC0
			invoke cb.write_u8
		end
		ret
	end

shl_ri64:
	do
		let a3 @ abi.arg3
		a3 = 4
		tail_invoke _shift_ri64
	end

shr_ri64:
	do
		let a3 @ abi.arg3
		a3 = 5
		tail_invoke _shift_ri64
	end

sar_ri64:
	do
		let a3 @ abi.arg3
		a3 = 7
		tail_invoke _shift_ri64
	end

push_r64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b_s @ abi.s0, reg_s @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			b_s = a0
			reg_s = a1

			a0 = b_s
			a1 = 0
			a2 = reg_s
			invoke _rex_opt

			a0 = b_s
			a1 = reg_s
			a1 &= 7
			a1 += 0x50
			invoke cb.write_u8
		end
		ret
	end

pop_r64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b_s @ abi.s0, reg_s @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			b_s = a0
			reg_s = a1

			a0 = b_s
			a1 = 0
			a2 = reg_s
			invoke _rex_opt

			a0 = b_s
			a1 = reg_s
			a1 &= 7
			a1 += 0x58
			invoke cb.write_u8
		end
		ret
	end

call_r64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b_s @ abi.s0, reg_s @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			b_s = a0
			reg_s = a1

			a0 = b_s
			a1 = 0
			a2 = reg_s
			invoke _rex_opt

			a0 = b_s
			a1 = 0xFF
			invoke cb.write_u8

			a0 = b_s
			a1 = reg_s
			a1 &= 7
			a1 += 0xD0
			invoke cb.write_u8
		end
		ret
	end

ret_op:
	do
		let a1 @ abi.arg1
		a1 = 0xC3
		tail_invoke cb.write_u8
	end

nop_op:
	do
		let a1 @ abi.arg1
		a1 = 0x90
		tail_invoke cb.write_u8
	end

// ---- Branch Stubs ----

jmp_rel32_stub:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let b_s @ abi.s0, off_s @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			b_s = a0

			a0 = b_s
			a1 = 0xE9
			invoke cb.write_u8

			a0 = b_s
			invoke cb.pos
			off_s = res

			a0 = b_s
			a1 = 0
			invoke cb.write_u32

			res = off_s
		end
		ret
	end

jcc_rel32_stub:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let b_s @ abi.s0, cc_s @ abi.s1, off_s @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			b_s = a0
			cc_s = a1

			a0 = b_s
			a1 = 0x0F
			invoke cb.write_u8

			a0 = b_s
			a1 = cc_s
			a1 &= 0x0F
			a1 |= 0x80
			invoke cb.write_u8

			a0 = b_s
			invoke cb.pos
			off_s = res

			a0 = b_s
			a1 = 0
			invoke cb.write_u32

			res = off_s
		end
		ret
	end

// ---- SSE2 Scalar Double Emitters ----

movq_xmm_r64:
	do
		let a3 @ abi.arg3
		movi @a3, 0x666E
		tail_invoke _sse_rexw_rr
	end

movq_r64_xmm:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		// 66 REX.W 0F 7E /r encodes reg=xmm, rm=r64
		t0 = a1
		a1 = a2
		a2 = t0
		movi @a3, 0x667E
		tail_invoke _sse_rexw_rr
	end

addsd:
	do
		let a3 @ abi.arg3
		movi @a3, 0xF258
		tail_invoke _sse_rr
	end

subsd:
	do
		let a3 @ abi.arg3
		movi @a3, 0xF25C
		tail_invoke _sse_rr
	end

mulsd:
	do
		let a3 @ abi.arg3
		movi @a3, 0xF259
		tail_invoke _sse_rr
	end

divsd:
	do
		let a3 @ abi.arg3
		movi @a3, 0xF25E
		tail_invoke _sse_rr
	end

sqrtsd:
	do
		let a3 @ abi.arg3
		movi @a3, 0xF251
		tail_invoke _sse_rr
	end

ucomisd:
	do
		let a3 @ abi.arg3
		movi @a3, 0x662E
		tail_invoke _sse_rr
	end

cvtsi2sd_r64:
	do
		let a3 @ abi.arg3
		movi @a3, 0xF22A
		tail_invoke _sse_rexw_rr
	end

cvttsd2si_r64:
	do
		let a3 @ abi.arg3
		movi @a3, 0xF22C
		tail_invoke _sse_rexw_rr
	end

xorpd:
	do
		let a3 @ abi.arg3
		movi @a3, 0x6657
		tail_invoke _sse_rr
	end

end
