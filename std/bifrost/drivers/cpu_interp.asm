// std/bifrost/drivers/cpu_interp.asm — Layer 1: Complete 94-Opcode 2x2-Quad ShaderIr Fallback Interpreter
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero OS imports, zero syscalls, zero hidden globals, 0 bytes emitted on import, pin-safe.
// Executes any portable ProgramKind.SHADER_IR (all 94 opcodes 0..93: CS/VS/FS, structured CF,
// 2x2 quad ddx/ddy, bilinear sample2d, LDS, atomics, FP16, UNORM4x8, BDA, discard) on CpuWaveCtx.

module_version 1, 0, 0

import "std/gpu/shader_ir.hydro" as shir
import "std/bifrost/resources.hydro" as res
import "std/gpu/cpu/abi.hydro" as cabi

CF_STACK_MAX = 32

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function exec_wave(ops: *const shir.ShaderIrOp, op_count: u64, ctx: *cabi.CpuWaveCtx): i32
contract exec_wave
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 2048
	stack_net 0
end

// hydro: function sample_slot(ctx: *cabi.CpuWaveCtx, slot: u32, uv: *const u32, out: *u32)
contract sample_slot
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function sample_slot_lod(ctx: *cabi.CpuWaveCtx, slot: u32, uv_grad: *const u32, out: *u32)
contract sample_slot_lod
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _f32_alu
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract _cmp_lane
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end

contract _skip_cf
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract _barrier_cb
	callback
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16
		emit_once shir.packed_math
		emit_once res.text

	// The CPU ABI helper accepts slot 0..15. Remap an explicitly bounded descriptor to slot 0.
	align 4
	sample_slot:
		do
			let ctx @ abi.arg0, slot @ abi.arg1, uv @ abi.arg2, out @ abi.arg3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1
			frame save abi.lr, locals(mapped: cabi.CpuWaveCtx, original: u64, target: u64, uv_ptr: u64, out_ptr: u64), align 16
				if slot:32 >=u shir.TEX_MAX then
					t0 = 0
					mem64[out] = t0
					mem64[out + 8] = t0
					goto .done
				end
				if slot:32 >=u 16 then
					t0 = mem64[ctx + cabi.CpuWaveCtx.tex_descs]
					if t0 == 0 then
						goto .call
					end
					t1:32 = slot:32
					movi @t0, cabi.CpuTexDesc.SIZE
					t1 *= t0
					t0 = mem64[ctx + cabi.CpuWaveCtx.tex_descs]
					t0 += t1
					mem64[stack + frame.original] = ctx
					mem64[stack + frame.target] = t0
					mem64[stack + frame.uv_ptr] = uv
					mem64[stack + frame.out_ptr] = out
					addr_stack @a0, frame.mapped
					a1 = mem64[stack + frame.original]
					a2 = cabi.CpuWaveCtx.SIZE
					invoke res._copy
					ctx = mem64[stack + frame.original]
					uv = mem64[stack + frame.uv_ptr]
					out = mem64[stack + frame.out_ptr]
					t0 = mem64[stack + frame.target]
					addr_stack @t1, frame.mapped
					mem64[t1 + cabi.CpuWaveCtx.tex_descs] = t0
					ctx := t1
					slot = 0
				end
				.call:
				invoke cabi.sample2d_helper
				.done:
			end
			ret
		end

	align 4
	sample_slot_lod:
		do
			let ctx @ abi.arg0, slot @ abi.arg1, uv @ abi.arg2, out @ abi.arg3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1
			frame save abi.lr, locals(mapped: cabi.CpuWaveCtx, original: u64, target: u64, uv_ptr: u64, out_ptr: u64), align 16
				if slot:32 >=u shir.TEX_MAX then
					t0 = 0
					mem64[out] = t0
					mem64[out + 8] = t0
					goto .done
				end
				if slot:32 >=u 16 then
					t0 = mem64[ctx + cabi.CpuWaveCtx.tex_descs]
					if t0 == 0 then
						goto .call
					end
					t1:32 = slot:32
					movi @t0, cabi.CpuTexDesc.SIZE
					t1 *= t0
					t0 = mem64[ctx + cabi.CpuWaveCtx.tex_descs]
					t0 += t1
					mem64[stack + frame.original] = ctx
					mem64[stack + frame.target] = t0
					mem64[stack + frame.uv_ptr] = uv
					mem64[stack + frame.out_ptr] = out
					addr_stack @a0, frame.mapped
					a1 = mem64[stack + frame.original]
					a2 = cabi.CpuWaveCtx.SIZE
					invoke res._copy
					ctx = mem64[stack + frame.original]
					uv = mem64[stack + frame.uv_ptr]
					out = mem64[stack + frame.out_ptr]
					t0 = mem64[stack + frame.target]
					addr_stack @t1, frame.mapped
					mem64[t1 + cabi.CpuWaveCtx.tex_descs] = t0
					ctx := t1
					slot = 0
				end
				.call:
				invoke cabi.sample2d_lod_helper
				.done:
			end
			ret
		end

	// _cmp_lane(cond_type: arg0, a: arg1, b: arg2) -> 1 or 0
	align 4
	_cmp_lane:
		do
			let ct @ abi.arg0, a @ abi.arg1, b @ abi.arg2
			let cmp_k @ abi.t0, cty @ abi.t1, res @ abi.ret0
			cmp_k:32 = ct:32
			cmp_k:32 &= 0xFF
			cty:32 = ct:32
			cty:32 >>= 8
			cty:32 &= 0xFF
			if cty:32 == shir.SH_CMPTYPE_F32 then
				if_arch aarch64
					fmov s0, w1
					fmov s1, w2
					cmp w9, shir.SH_CMP_LT
					b.ne .af_le
					fcmp s0, s1
					cset w0, mi
					ret
					.af_le:
					cmp w9, shir.SH_CMP_LE
					b.ne .af_gt
					fcmp s0, s1
					cset w0, ls
					ret
					.af_gt:
					cmp w9, shir.SH_CMP_GT
					b.ne .af_ge
					fcmp s0, s1
					cset w0, gt
					ret
					.af_ge:
					cmp w9, shir.SH_CMP_GE
					b.ne .af_eq
					fcmp s0, s1
					cset w0, ge
					ret
					.af_eq:
					cmp w9, shir.SH_CMP_EQ
					b.ne .af_ne
					fcmp s0, s1
					cset w0, eq
					ret
					.af_ne:
					fcmp s0, s1
					cset w0, ne
					ret
				else
					if_abi win64
						movd xmm0, edx
						movd xmm1, r8d
					else
						movd xmm0, esi
						movd xmm1, edx
					end
					xor eax, eax
					cmp r10d, shir.SH_CMP_LT
					jne .xf_le
					ucomiss xmm0, xmm1
					jp .xf_ret
					setb al
					ret
					.xf_le:
					cmp r10d, shir.SH_CMP_LE
					jne .xf_gt
					ucomiss xmm0, xmm1
					jp .xf_ret
					setbe al
					ret
					.xf_gt:
					cmp r10d, shir.SH_CMP_GT
					jne .xf_ge
					ucomiss xmm0, xmm1
					jp .xf_ret
					seta al
					ret
					.xf_ge:
					cmp r10d, shir.SH_CMP_GE
					jne .xf_eq
					ucomiss xmm0, xmm1
					jp .xf_ret
					setae al
					ret
					.xf_eq:
					cmp r10d, shir.SH_CMP_EQ
					jne .xf_ne
					ucomiss xmm0, xmm1
					jp .xf_ret
					sete al
					ret
					.xf_ne:
					ucomiss xmm0, xmm1
					jp .xf_one
					setne al
					ret
					.xf_one:
					mov eax, 1
					.xf_ret:
					ret
				end
			elseif cty:32 == shir.SH_CMPTYPE_S32 then
				res:32 = 0
				match cmp_k
					when shir.SH_CMP_LT then
						if a:32 <s b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_LE then
						if a:32 <=s b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_GT then
						if a:32 >s b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_GE then
						if a:32 >=s b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_EQ then
						if a:32 == b:32 then
							res:32 = 1
						end
					else
						if a:32 ~= b:32 then
							res:32 = 1
						end
				end
				ret
			else
				res:32 = 0
				match cmp_k
					when shir.SH_CMP_LT then
						if a:32 <u b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_LE then
						if a:32 <=u b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_GT then
						if a:32 >u b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_GE then
						if a:32 >=u b:32 then
							res:32 = 1
						end
					when shir.SH_CMP_EQ then
						if a:32 == b:32 then
							res:32 = 1
						end
					else
						if a:32 ~= b:32 then
							res:32 = 1
						end
				end
				ret
			end
		end

	// _skip_cf(ops: arg0, cnt: arg1, pc: arg2, stop_at_else: arg3) -> new_pc: ret0
	// Scans forward from pc+1 to matching ELSE (if stop_at_else=1), ENDIF, or WHILE_END.
	align 4
	_skip_cf:
		do
			let ops @ abi.arg0, cnt @ abi.arg1, pc @ abi.arg2, stop_else @ abi.arg3
			let depth @ abi.t0, op @ abi.t1, res @ abi.ret0
			depth = 0
			pc += 1
			while pc <u cnt do
				op := pc
				op <<= 3
				op += ops
				op:32 = mem8[op]
				if op:32 == shir.SH_OP_IF then
					depth += 1
				elseif op:32 == shir.SH_OP_WHILE_BEGIN then
					depth += 1
				elseif op:32 == shir.SH_OP_ELSE then
					if depth == 0 then
						if stop_else ~= 0 then
							res := pc
							ret
						end
					end
				elseif op:32 == shir.SH_OP_ENDIF then
					if depth == 0 then
						res := pc
						ret
					end
					depth -= 1
				elseif op:32 == shir.SH_OP_WHILE_END then
					if depth == 0 then
						res := pc
						ret
					end
					depth -= 1
				end
				pc += 1
			end
			res := cnt
			ret
		end

	// _f32_alu(op: arg0, a: arg1, b: arg2, c: arg3) -> u32 bits
	// Handles all scalar f32 ALU/SFU/conversion ops cleanly across all 6 ABIs.
	align 4
	_f32_alu:
		do
			let op_s @ abi.s0, a_s @ abi.s1, b_s @ abi.s2, c_s @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(va: u32, vb: u32, vc: u32, vr: u32), align 16
				op_s:32 = a0:32
				a_s:32 = a1:32
				b_s:32 = a2:32
				c_s:32 = a3:32
				mem32[stack + frame.va] = a1:32
				mem32[stack + frame.vb] = a2:32
				mem32[stack + frame.vc] = a3:32

				// Transcendentals via cabi (0.5 ULP via std/math_f64!)
				if op_s:32 == shir.SH_OP_FSIN then
					a0:32 = a_s:32
					invoke cabi.sin_f32_bits
					goto .ret
				elseif op_s:32 == shir.SH_OP_FCOS then
					a0:32 = a_s:32
					invoke cabi.cos_f32_bits
					goto .ret
				elseif op_s:32 == shir.SH_OP_FEXP2 then
					a0:32 = a_s:32
					invoke cabi.exp2_f32_bits
					goto .ret
				elseif op_s:32 == shir.SH_OP_FLOG2 then
					a0:32 = a_s:32
					invoke cabi.log2_f32_bits
					goto .ret
				elseif op_s:32 == shir.SH_OP_FSIN_TURN then
					// sin(2*pi * a)
					if_arch aarch64
						ldr w9, [sp, frame.va]
						fmov s0, w9
						movi w9, 0x40C90FDB // 2*pi
						fmov s1, w9
						fmul s0, s0, s1
						fmov w9, s0
					else
						mov r10d, dword [rsp + frame.va]
						movd xmm0, r10d
						movi r10d, 0x40C90FDB
						movd xmm1, r10d
						mulss xmm0, xmm1
						movd r10d, xmm0
					end
					a0:32 = t0:32
					invoke cabi.sin_f32_bits
					goto .ret
				elseif op_s:32 == shir.SH_OP_FCOS_TURN then
					if_arch aarch64
						ldr w9, [sp, frame.va]
						fmov s0, w9
						movi w9, 0x40C90FDB
						fmov s1, w9
						fmul s0, s0, s1
						fmov w9, s0
					else
						mov r10d, dword [rsp + frame.va]
						movd xmm0, r10d
						movi r10d, 0x40C90FDB
						movd xmm1, r10d
						mulss xmm0, xmm1
						movd r10d, xmm0
					end
					a0:32 = t0:32
					invoke cabi.cos_f32_bits
					goto .ret
				end

				// Bit-level unary ops (FNEG, FABS)
				if op_s:32 == shir.SH_OP_FNEG then
					movi @t0:32, 0x80000000
					r0:32 = a_s:32
					r0:32 ^= t0:32
					goto .ret
				elseif op_s:32 == shir.SH_OP_FABS then
					movi @t0:32, 0x7FFFFFFF
					r0:32 = a_s:32
					r0:32 &= t0:32
					goto .ret
				end

				// IEEE-754 hardware scalar f32 ALU/SFU/conv
				t0:32 = op_s:32
				if_arch aarch64
					ldr w10, [sp, frame.va]
					fmov s0, w10
					ldr w10, [sp, frame.vb]
					fmov s1, w10
					ldr w10, [sp, frame.vc]
					fmov s2, w10
					cmp w9, shir.SH_OP_FADD
					b.ne .a_fsub
					fadd s0, s0, s1
					b .a_done_f
					.a_fsub:
					cmp w9, shir.SH_OP_FSUB
					b.ne .a_fmul
					fsub s0, s0, s1
					b .a_done_f
					.a_fmul:
					cmp w9, shir.SH_OP_FMUL
					b.ne .a_fmin
					fmul s0, s0, s1
					b .a_done_f
					.a_fmin:
					cmp w9, shir.SH_OP_FMIN
					b.ne .a_fmax
					fminnm s0, s0, s1
					b .a_done_f
					.a_fmax:
					cmp w9, shir.SH_OP_FMAX
					b.ne .a_fma
					fmaxnm s0, s0, s1
					b .a_done_f
					.a_fma:
					cmp w9, shir.SH_OP_FMA
					b.ne .a_fnma
					fmul s3, s0, s1
					fadd s0, s3, s2             // unfused a*b+c matching x86-64 SSE2
					b .a_done_f
					.a_fnma:
					cmp w9, shir.SH_OP_FNMA
					b.ne .a_frcp
					fmul s3, s0, s1
					fsub s0, s2, s3             // c - a * b (unfused)
					b .a_done_f
					.a_frcp:
					cmp w9, shir.SH_OP_FRCP
					b.ne .a_frsq
					movi w10, 0x3F800000
					fmov s3, w10
					fdiv s0, s3, s0
					b .a_done_f
					.a_frsq:
					cmp w9, shir.SH_OP_FRSQ
					b.ne .a_fsqrt
					fsqrt s0, s0
					movi w10, 0x3F800000
					fmov s3, w10
					fdiv s0, s3, s0
					b .a_done_f
					.a_fsqrt:
					cmp w9, shir.SH_OP_FSQRT
					b.ne .a_ffloor
					fsqrt s0, s0
					b .a_done_f
					.a_ffloor:
					cmp w9, shir.SH_OP_FFLOOR
					b.ne .a_ffract
					frintm s0, s0
					b .a_done_f
					.a_ffract:
					cmp w9, shir.SH_OP_FFRACT
					b.ne .a_fsat
					frintm s3, s0
					fsub s0, s0, s3
					b .a_done_f
					.a_fsat:
					cmp w9, shir.SH_OP_FSAT
					b.ne .a_u2f
					movi w10, 0
					fmov s3, w10
					fmaxnm s0, s0, s3
					movi w10, 0x3F800000
					fmov s3, w10
					fminnm s0, s0, s3
					b .a_done_f
					.a_u2f:
					cmp w9, shir.SH_OP_U32_TO_F32
					b.ne .a_f2u
					ldr w10, [sp, frame.va]
					ucvtf s0, w10
					b .a_done_f
					.a_f2u:
					cmp w9, shir.SH_OP_F32_TO_U32
					b.ne .a_s2f
					fcvtzu w0, s0
					b .a_done_i
					.a_s2f:
					cmp w9, shir.SH_OP_S32_TO_F32
					b.ne .a_f2s
					ldr w10, [sp, frame.va]
					scvtf s0, w10
					b .a_done_f
					.a_f2s:
					fcvtzs w0, s0
					b .a_done_i
					.a_done_f:
					fmov w0, s0
					.a_done_i:
				else
					mov r11d, dword [rsp + frame.va]
					movd xmm0, r11d
					mov r11d, dword [rsp + frame.vb]
					movd xmm1, r11d
					mov r11d, dword [rsp + frame.vc]
					movd xmm2, r11d
					cmp r10d, shir.SH_OP_FADD
					jne .x_fsub
					addss xmm0, xmm1
					jmp .x_done_f
					.x_fsub:
					cmp r10d, shir.SH_OP_FSUB
					jne .x_fmul
					subss xmm0, xmm1
					jmp .x_done_f
					.x_fmul:
					cmp r10d, shir.SH_OP_FMUL
					jne .x_fmin
					mulss xmm0, xmm1
					jmp .x_done_f
					.x_fmin:
					cmp r10d, shir.SH_OP_FMIN
					jne .x_fmax
					minss xmm0, xmm1
					jmp .x_done_f
					.x_fmax:
					cmp r10d, shir.SH_OP_FMAX
					jne .x_fma
					maxss xmm0, xmm1
					jmp .x_done_f
					.x_fma:
					cmp r10d, shir.SH_OP_FMA
					jne .x_fnma
					mulss xmm0, xmm1
					addss xmm0, xmm2
					jmp .x_done_f
					.x_fnma:
					cmp r10d, shir.SH_OP_FNMA
					jne .x_frcp
					mulss xmm0, xmm1
					subss xmm2, xmm0
					movaps xmm0, xmm2
					jmp .x_done_f
					.x_frcp:
					cmp r10d, shir.SH_OP_FRCP
					jne .x_frsq
					movi r11d, 0x3F800000
					movd xmm3, r11d
					divss xmm3, xmm0
					movaps xmm0, xmm3
					jmp .x_done_f
					.x_frsq:
					cmp r10d, shir.SH_OP_FRSQ
					jne .x_fsqrt
					sqrtss xmm0, xmm0
					movi r11d, 0x3F800000
					movd xmm3, r11d
					divss xmm3, xmm0
					movaps xmm0, xmm3
					jmp .x_done_f
					.x_fsqrt:
					cmp r10d, shir.SH_OP_FSQRT
					jne .x_ffloor
					sqrtss xmm0, xmm0
					jmp .x_done_f
					.x_ffloor:
					cmp r10d, shir.SH_OP_FFLOOR
					jne .x_ffract
					cvttss2si r11, xmm0
					cvtsi2ss xmm3, r11
					ucomiss xmm3, xmm0
					jbe .x_fl_ok
					sub r11, 1
					cvtsi2ss xmm3, r11
					.x_fl_ok:
					movaps xmm0, xmm3
					jmp .x_done_f
					.x_ffract:
					cmp r10d, shir.SH_OP_FFRACT
					jne .x_fsat
					cvttss2si r11, xmm0
					cvtsi2ss xmm3, r11
					ucomiss xmm3, xmm0
					jbe .x_fr_ok
					sub r11, 1
					cvtsi2ss xmm3, r11
					.x_fr_ok:
					subss xmm0, xmm3
					jmp .x_done_f
					.x_fsat:
					cmp r10d, shir.SH_OP_FSAT
					jne .x_u2f
					xorps xmm3, xmm3
					maxss xmm0, xmm3
					movi r11d, 0x3F800000
					movd xmm3, r11d
					minss xmm0, xmm3
					jmp .x_done_f
					.x_u2f:
					cmp r10d, shir.SH_OP_U32_TO_F32
					jne .x_f2u
					mov r11d, dword [rsp + frame.va]
					cvtsi2ss xmm0, r11
					jmp .x_done_f
					.x_f2u:
					cmp r10d, shir.SH_OP_F32_TO_U32
					jne .x_s2f
					xorps xmm3, xmm3
					maxss xmm0, xmm3
					cvttss2si rax, xmm0
					jmp .x_done_i
					.x_s2f:
					cmp r10d, shir.SH_OP_S32_TO_F32
					jne .x_f2s
					mov r11d, dword [rsp + frame.va]
					cvtsi2ss xmm0, r11d
					jmp .x_done_f
					.x_f2s:
					cvttss2si eax, xmm0
					jmp .x_done_i
					.x_done_f:
					movd eax, xmm0
					.x_done_i:
				end
				.ret:
			end
			ret
		end

	// exec_wave(ops: arg0, op_count: arg1, ctx: arg2) -> i32 (0 = OK, -1 = invalid)
	align 4
	exec_wave:
		do
			let ops @ abi.s0, cnt @ abi.s1, ctx @ abi.s2, pc @ abi.s3, vregs @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cf_sp: u64, lane: u64, pmask: u64, op_v: u32, dst_v: u32, s0_v: u32, s1_v: u32, imm_v: u32, _pad: u32, uv_tmp: u32[6], rgba_tmp: u32[4], cn_tmp: u32[2], cf_save: u64[CF_STACK_MAX], cf_else: u64[CF_STACK_MAX], cf_pc: u64[CF_STACK_MAX]), align 16
				if a0 == 0 then
					r0 = -1
					goto .done
				end
				if a2 == 0 then
					r0 = -1
					goto .done
				end
				ops := a0
				cnt := a1
				ctx := a2
				vregs = mem64[ctx + cabi.CpuWaveCtx.vregs]
				if vregs == 0 then
					r0 = -1
					goto .done
				end
				pc = 0
				t0 = 0
				mem64[stack + frame.cf_sp] = t0

				.op_lp:
				if pc >=u cnt then
					r0 = 0
					goto .done
				end
				t0 = pc
				t0 <<= 3
				t0 += ops
				t1:32 = mem8[t0 + shir.ShaderIrOp.op]
				mem32[stack + frame.op_v] = t1:32
				a0:32 = mem8[t0 + shir.ShaderIrOp.dst]
				mem32[stack + frame.dst_v] = a0:32
				a1:32 = mem8[t0 + shir.ShaderIrOp.src0]
				mem32[stack + frame.s0_v] = a1:32
				a2:32 = mem8[t0 + shir.ShaderIrOp.src1]
				mem32[stack + frame.s1_v] = a2:32
				a3:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				mem32[stack + frame.imm_v] = a3:32

				if t1:32 == shir.SH_OP_END then
					r0 = 0
					goto .done
				end
				// Declarative / no-op opcodes
				if t1:32 == shir.SH_OP_SHARED_BYTES then
					goto .next_op
				elseif t1:32 == shir.SH_OP_FS_OUT then
					goto .next_op
				elseif t1:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
					goto .next_op
				elseif t1:32 == shir.SH_OP_BARRIER then
					t0 = mem64[ctx + cabi.CpuWaveCtx.helpers]
					if t0 ~= 0 then
						t1 = mem64[t0 + cabi.CpuShaderHelpers.fn_barrier]
						if t1 ~= 0 then
							a0 := ctx
							invoke_ind @t1 // advise:contract _barrier_cb
						end
					end
					goto .next_op
				elseif t1:32 == shir.SH_OP_DISCARD then
					t0 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
					t1 = mem64[ctx + cabi.CpuWaveCtx.alive_mask]
					a0 = 0xFF
					t0 ^= a0
					t1 &= t0
					mem64[ctx + cabi.CpuWaveCtx.alive_mask] = t1
					t0 = 0
					mem64[ctx + cabi.CpuWaveCtx.exec_mask] = t0
					goto .next_op
				end

				// ---- Structured Control Flow (34..39) ----
				if t1:32 == shir.SH_OP_IF then
					t0 = mem64[stack + frame.cf_sp]
					if t0 >=u CF_STACK_MAX then
						r0 = -1
						goto .done
					end
					t1 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
					addr_stack @a0, frame.cf_save
					mem64[a0 + t0 * 8] = t1
					// Evaluate per-lane condition
					a1 = 0
					mem64[stack + frame.pmask] = a1
					mem64[stack + frame.lane] = a1
					.if_lane:
					a1 = mem64[stack + frame.lane]
					if a1 >=u 4 then
						goto .if_done
					end
					t0 = 1
					t1 := a1
					while t1 >u 0 do
						t0 <<= 1
						t1 -= 1
					end
					t1 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
					t1 &= t0
					if t1 ~= 0 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a2 = mem64[stack + frame.lane]
						a1:32 = mem32[a0 + a2 * 4]
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a2 * 4]
						a0:32 = mem32[stack + frame.imm_v]
						invoke _cmp_lane
						if r0:32 ~= 0 then
							t0 = 1
							t1 = mem64[stack + frame.lane]
							while t1 >u 0 do
								t0 <<= 1
								t1 -= 1
							end
							t1 = mem64[stack + frame.pmask]
							t1 |= t0
							mem64[stack + frame.pmask] = t1
						end
					end
					a1 = mem64[stack + frame.lane]
					a1 += 1
					mem64[stack + frame.lane] = a1
					goto .if_lane
					.if_done:
					t0 = mem64[stack + frame.cf_sp]
					a1 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
					a2 = mem64[stack + frame.pmask]
					t1 := a1
					t1 ^= a2
					addr_stack @a0, frame.cf_else
					mem64[a0 + t0 * 8] = t1
					t0 += 1
					mem64[stack + frame.cf_sp] = t0
					mem64[ctx + cabi.CpuWaveCtx.exec_mask] = a2
					if a2 == 0 then
						// All lanes false -> skip straight to ELSE or ENDIF
						a0 := ops
						a1 := cnt
						a2 := pc
						a3 = 1
						invoke _skip_cf
						pc := r0
						goto .op_lp
					end
					goto .next_op
				elseif t1:32 == shir.SH_OP_ELSE then
					t0 = mem64[stack + frame.cf_sp]
					if t0 == 0 then
						r0 = -1
						goto .done
					end
					t0 -= 1
					addr_stack @a0, frame.cf_else
					t1 = mem64[a0 + t0 * 8]
					mem64[ctx + cabi.CpuWaveCtx.exec_mask] = t1
					if t1 == 0 then
						a0 := ops
						a1 := cnt
						a2 := pc
						a3 = 0
						invoke _skip_cf
						pc := r0
						goto .op_lp
					end
					goto .next_op
				elseif t1:32 == shir.SH_OP_ENDIF then
					t0 = mem64[stack + frame.cf_sp]
					if t0 == 0 then
						r0 = -1
						goto .done
					end
					t0 -= 1
					mem64[stack + frame.cf_sp] = t0
					addr_stack @a0, frame.cf_save
					t1 = mem64[a0 + t0 * 8]
					// Intersect with alive_mask so discarded lanes never resurrect!
					a1 = mem64[ctx + cabi.CpuWaveCtx.alive_mask]
					t1 &= a1
					mem64[ctx + cabi.CpuWaveCtx.exec_mask] = t1
					goto .next_op
				elseif t1:32 == shir.SH_OP_WHILE_BEGIN then
					t0 = mem64[stack + frame.cf_sp]
					if t0 >=u CF_STACK_MAX then
						r0 = -1
						goto .done
					end
					t1 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
					addr_stack @a0, frame.cf_save
					mem64[a0 + t0 * 8] = t1
					addr_stack @a0, frame.cf_pc
					mem64[a0 + t0 * 8] = pc
					t0 += 1
					mem64[stack + frame.cf_sp] = t0
					goto .next_op
				elseif t1:32 == shir.SH_OP_WHILE_COND then
					a1 = 0
					mem64[stack + frame.pmask] = a1
					mem64[stack + frame.lane] = a1
					.wc_lane:
					a1 = mem64[stack + frame.lane]
					if a1 >=u 4 then
						goto .wc_done
					end
					t0 = 1
					t1 := a1
					while t1 >u 0 do
						t0 <<= 1
						t1 -= 1
					end
					t1 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
					t1 &= t0
					if t1 ~= 0 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a2 = mem64[stack + frame.lane]
						a1:32 = mem32[a0 + a2 * 4]
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a2 * 4]
						a0:32 = mem32[stack + frame.imm_v]
						invoke _cmp_lane
						if r0:32 ~= 0 then
							t0 = 1
							t1 = mem64[stack + frame.lane]
							while t1 >u 0 do
								t0 <<= 1
								t1 -= 1
							end
							t1 = mem64[stack + frame.pmask]
							t1 |= t0
							mem64[stack + frame.pmask] = t1
						end
					end
					a1 = mem64[stack + frame.lane]
					a1 += 1
					mem64[stack + frame.lane] = a1
					goto .wc_lane
					.wc_done:
					t0 = mem64[stack + frame.pmask]
					mem64[ctx + cabi.CpuWaveCtx.exec_mask] = t0
					if t0 == 0 then
						a0 := ops
						a1 := cnt
						a2 := pc
						a3 = 0
						invoke _skip_cf
						pc := r0
						goto .op_lp
					end
					goto .next_op
				elseif t1:32 == shir.SH_OP_WHILE_END then
					t0 = mem64[stack + frame.cf_sp]
					if t0 == 0 then
						r0 = -1
						goto .done
					end
					t1 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
					if t1 ~= 0 then
						t0 -= 1
						addr_stack @a0, frame.cf_pc
						pc = mem64[a0 + t0 * 8]
						goto .next_op
					end
					t0 -= 1
					mem64[stack + frame.cf_sp] = t0
					addr_stack @a0, frame.cf_save
					t1 = mem64[a0 + t0 * 8]
					a1 = mem64[ctx + cabi.CpuWaveCtx.alive_mask]
					t1 &= a1
					mem64[ctx + cabi.CpuWaveCtx.exec_mask] = t1
					goto .next_op
				end

				// ---- Wave-wide 2x2 Quad Derivatives (DDX / DDY: 56..57, reads all 4 lanes WQM) ----
				if t1:32 == shir.SH_OP_DDX then
					a0:32 = mem32[stack + frame.s0_v]
					a0 <<= 4
					a0 += vregs
					a1:32 = mem32[stack + frame.dst_v]
					a1 <<= 4
					a1 += vregs
					// dx_top = v[1] - v[0], dx_bot = v[3] - v[2]
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s0_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 4]
					a2:32 = mem32[t0 + 0]
					a3 = 0
					invoke _f32_alu
					t0:32 = mem32[stack + frame.dst_v]
					t0 <<= 4
					t0 += vregs
					mem32[t0 + 0] = r0:32
					mem32[t0 + 4] = r0:32
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s0_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 12]
					a2:32 = mem32[t0 + 8]
					a3 = 0
					invoke _f32_alu
					t0:32 = mem32[stack + frame.dst_v]
					t0 <<= 4
					t0 += vregs
					mem32[t0 + 8] = r0:32
					mem32[t0 + 12] = r0:32
					goto .next_op
				elseif t1:32 == shir.SH_OP_DDY then
					// dy_left = v[2] - v[0], dy_right = v[3] - v[1]
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s0_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 8]
					a2:32 = mem32[t0 + 0]
					a3 = 0
					invoke _f32_alu
					t0:32 = mem32[stack + frame.dst_v]
					t0 <<= 4
					t0 += vregs
					mem32[t0 + 0] = r0:32
					mem32[t0 + 8] = r0:32
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s0_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 12]
					a2:32 = mem32[t0 + 4]
					a3 = 0
					invoke _f32_alu
					t0:32 = mem32[stack + frame.dst_v]
					t0 <<= 4
					t0 += vregs
					mem32[t0 + 4] = r0:32
					mem32[t0 + 12] = r0:32
					goto .next_op
				end

				// Precompute 2x2 quad UV derivatives BEFORE lane loop so dst aliasing s0/s1 cannot corrupt them!
				if t1:32 == shir.SH_OP_SAMPLE_TEX2D_LZ then
					t0 = 0
					mem64[stack + frame.uv_tmp + 8] = t0
					mem64[stack + frame.uv_tmp + 16] = t0
				end
				if t1:32 == shir.SH_OP_SAMPLE_TEX2D then
					goto .precomp_uvg
				end
				if t1:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
					.precomp_uvg:
					// du_dx = u[1] - u[0]
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s0_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 4]
					a2:32 = mem32[t0 + 0]
					a3 = 0
					invoke _f32_alu
					mem32[stack + frame.uv_tmp + 8] = r0:32
					// dv_dx = v[1] - v[0]
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s1_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 4]
					a2:32 = mem32[t0 + 0]
					a3 = 0
					invoke _f32_alu
					mem32[stack + frame.uv_tmp + 12] = r0:32
					// du_dy = u[2] - u[0]
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s0_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 8]
					a2:32 = mem32[t0 + 0]
					a3 = 0
					invoke _f32_alu
					mem32[stack + frame.uv_tmp + 16] = r0:32
					// dv_dy = v[2] - v[0]
					a0 = shir.SH_OP_FSUB
					t0:32 = mem32[stack + frame.s1_v]
					t0 <<= 4
					t0 += vregs
					a1:32 = mem32[t0 + 8]
					a2:32 = mem32[t0 + 0]
					a3 = 0
					invoke _f32_alu
					mem32[stack + frame.uv_tmp + 20] = r0:32
				end

				// ---- Per-Lane Execution Loop (lanes 0..3 masked by exec_mask) ----
				t0 = 0
				mem64[stack + frame.lane] = t0
				.lane_lp:
				a3 = mem64[stack + frame.lane]
				if a3 >=u 4 then
					goto .next_op
				end
				t0 = 1
				t1 := a3
				while t1 >u 0 do
					t0 <<= 1
					t1 -= 1
				end
				t1 = mem64[ctx + cabi.CpuWaveCtx.exec_mask]
				t1 &= t0
				if t1 == 0 then
					goto .next_lane
				end

				t0:32 = mem32[stack + frame.op_v]
				match t0
					when shir.SH_OP_MOV_IMM then
						r0:32 = mem32[stack + frame.imm_v]
						goto .store_dst
					when shir.SH_OP_MOV_REG then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						r0:32 = mem32[a0 + a3 * 4]
						goto .store_dst
					when shir.SH_OP_MOV_UNIFORM, shir.SH_OP_LOAD_PC_U32 then
						a0 = mem64[ctx + cabi.CpuWaveCtx.uniforms]
						if a0 == 0 then
							r0:32 = 0
						else
							if t0:32 == shir.SH_OP_LOAD_PC_U32 then
								a1:32 = mem32[stack + frame.imm_v]
							else
								a1:32 = mem32[stack + frame.s0_v]
							end
							if a1:32 <u 64 then
								r0:32 = mem32[a0 + a1 * 4]
							else
								r0:32 = 0
							end
						end
						goto .store_dst
					when shir.SH_OP_MOV_SYS then
						a0 = mem64[ctx + cabi.CpuWaveCtx.sys_vals]
						if a0 == 0 then
							r0:32 = 0
						else
							a1:32 = mem32[stack + frame.s0_v]
							a1 <<= 4
							a0 += a1
							r0:32 = mem32[a0 + a3 * 4]
						end
						goto .store_dst
					when shir.SH_OP_BARY_F then
						a0 = mem64[ctx + cabi.CpuWaveCtx.bary_vals]
						if a0 == 0 then
							r0:32 = 0
						else
							a1:32 = mem32[stack + frame.s0_v]
							if a1:32 <u 16 then
								a1 <<= 4
								a0 += a1
								r0:32 = mem32[a0 + a3 * 4]
							else
								r0:32 = 0
							end
						end
						goto .store_dst
					when shir.SH_OP_DOT4_I8, shir.SH_OP_DOT4_U8 then
						a1:32 = mem32[stack + frame.s0_v]
						a2:32 = mem32[stack + frame.s1_v]
						t1:32 = mem32[stack + frame.imm_v]
						a0:32 = mem32[stack + frame.dst_v]
						a0:32 |= a1:32
						a0:32 |= a2:32
						a0:32 |= t1:32
						if a0:32 >=u shir.VREG_MAX then
							r0 = -1
							goto .done
						end
						a1 <<= 4
						a2 <<= 4
						t1 <<= 4
						a3 <<= 2
						a3 += vregs
						a0:32 = t0:32
						a1:32 = mem32[a3 + a1]
						a2:32 = mem32[a3 + a2]
						a3:32 = mem32[a3 + t1]
						invoke shir.eval_dot4
						goto .store_dst
					when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a1:32 = mem32[a0 + a3 * 4]
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4]
						if t0:32 == shir.SH_OP_ADD_U32 then
							r0:32 = a1:32
							r0:32 += a2:32
						elseif t0:32 == shir.SH_OP_SUB_U32 then
							r0:32 = a1:32
							r0:32 -= a2:32
						elseif t0:32 == shir.SH_OP_MUL_U32 then
							r0:32 = a1:32
							r0:32 *= a2:32
						elseif t0:32 == shir.SH_OP_AND_U32 then
							r0:32 = a1:32
							r0:32 &= a2:32
						elseif t0:32 == shir.SH_OP_OR_U32 then
							r0:32 = a1:32
							r0:32 |= a2:32
						elseif t0:32 == shir.SH_OP_XOR_U32 then
							r0:32 = a1:32
							r0:32 ^= a2:32
						elseif t0:32 == shir.SH_OP_MIN_U32 then
							if a1:32 <u a2:32 then
								r0:32 = a1:32
							else
								r0:32 = a2:32
							end
						elseif t0:32 == shir.SH_OP_MAX_U32 then
							if a1:32 >u a2:32 then
								r0:32 = a1:32
							else
								r0:32 = a2:32
							end
						elseif t0:32 == shir.SH_OP_MIN_S32 then
							if a1:32 <s a2:32 then
								r0:32 = a1:32
							else
								r0:32 = a2:32
							end
						else
							if a1:32 >s a2:32 then
								r0:32 = a1:32
							else
								r0:32 = a2:32
							end
						end
						goto .store_dst
					when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM, shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						r0:32 = mem32[a0 + a3 * 4]
						a2:32 = mem32[stack + frame.imm_v]
						if t0:32 == shir.SH_OP_SHL_U32_IMM then
							a2:32 &= 31
							while a2:32 >u 0 do
								r0:32 <<= 1
								a2:32 -= 1
							end
						elseif t0:32 == shir.SH_OP_SHR_U32_IMM then
							a2:32 &= 31
							while a2:32 >u 0 do
								r0:32 >>= 1
								a2:32 -= 1
							end
						elseif t0:32 == shir.SH_OP_SHR_S32_IMM then
							a2:32 &= 31
							while a2:32 >u 0 do
								r0:32 >>>= 1
								a2:32 -= 1
							end
						elseif t0:32 == shir.SH_OP_ADD_U32_IMM then
							r0:32 += a2:32
						elseif t0:32 == shir.SH_OP_AND_U32_IMM then
							r0:32 &= a2:32
						else
							r0:32 |= a2:32
						end
						goto .store_dst
					when shir.SH_OP_LOAD_U32, shir.SH_OP_LOAD_BINDLESS_U32 then
						a1:32 = mem32[stack + frame.s1_v]
						a1 <<= 4
						a1 += vregs
						a2:32 = mem32[a1 + a3 * 4] // byte offset
						a2:32 &= 0xFFFFFFFC
						if t0:32 == shir.SH_OP_LOAD_U32 then
							a1:32 = mem32[stack + frame.s0_v] // buf_slot
						else
							a1:32 = mem32[stack + frame.s0_v]
							a1 <<= 4
							a1 += vregs
							a1:32 = mem32[a1 + a3 * 4]
						end
						r0:32 = 0
						if a1:32 <u 4 then
							t0 = mem64[ctx + cabi.CpuWaveCtx.buf_sizes]
							if t0 ~= 0 then
								t1 = mem64[t0 + a1 * 8]
								a3 := a2
								a3 += 4
								if a3 <=u t1 then
									t0 = mem64[ctx + cabi.CpuWaveCtx.buf_ptrs]
									t0 = mem64[t0 + a1 * 8]
									if t0 ~= 0 then
										r0:32 = mem32[t0 + a2]
									end
								end
							end
						end
						goto .store_dst
					when shir.SH_OP_STORE_U32, shir.SH_OP_STORE_BINDLESS_U32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4] // byte offset
						a2:32 &= 0xFFFFFFFC
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						r0:32 = mem32[a0 + a3 * 4] // val
						if t0:32 == shir.SH_OP_STORE_U32 then
							a1:32 = mem32[stack + frame.dst_v] // buf_slot
						else
							a1:32 = mem32[stack + frame.dst_v]
							a1 <<= 4
							a1 += vregs
							a1:32 = mem32[a1 + a3 * 4]
						end
						if a1:32 <u 4 then
							t0 = mem64[ctx + cabi.CpuWaveCtx.buf_sizes]
							if t0 ~= 0 then
								t1 = mem64[t0 + a1 * 8]
								a3 := a2
								a3 += 4
								if a3 <=u t1 then
									t0 = mem64[ctx + cabi.CpuWaveCtx.buf_ptrs]
									t0 = mem64[t0 + a1 * 8]
									if t0 ~= 0 then
										mem32[t0 + a2] = r0:32
									end
								end
							end
						end
						goto .next_lane
					when shir.SH_OP_LOAD_BDA_U32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[a0 + a3 * 4] // lo32
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						t1:32 = mem32[a0 + a3 * 4] // hi32
						t1 <<= 32
						t0 |= t1
						a0:32 = mem32[stack + frame.imm_v]
						t0 += a0
						a0 = mem64[ctx + cabi.CpuWaveCtx.helpers]
						if a0 ~= 0 then
							t1 = mem64[a0 + cabi.CpuShaderHelpers.fn_bda_load]
							if t1 ~= 0 then
								a0 := ctx
								a1 := t0
								invoke_ind @t1 // advise:contract _bda_load_cb
								goto .store_dst
							end
						end
						if t0 ~= 0 then
							r0:32 = mem32[t0]
						else
							r0:32 = 0
						end
						goto .store_dst
					when shir.SH_OP_STORE_BDA_U32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[a0 + a3 * 4]
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						t1:32 = mem32[a0 + a3 * 4]
						t1 <<= 32
						t0 |= t1
						a0:32 = mem32[stack + frame.imm_v]
						t0 += a0
						a0:32 = mem32[stack + frame.dst_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4]
						a0 = mem64[ctx + cabi.CpuWaveCtx.helpers]
						if a0 ~= 0 then
							t1 = mem64[a0 + cabi.CpuShaderHelpers.fn_bda_store]
							if t1 ~= 0 then
								a0 := ctx
								a1 := t0
								invoke_ind @t1 // advise:contract _bda_store_cb
								goto .next_lane
							end
						end
						if t0 ~= 0 then
							mem32[t0] = a2:32
						end
						goto .next_lane
					when shir.SH_OP_LOAD_SHARED_U32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4]
						a2:32 &= 0xFFFFFFFC
						t0 = mem64[ctx + cabi.CpuWaveCtx.shared_ptr]
						t1 = mem64[ctx + cabi.CpuWaveCtx.shared_size]
						a3 := a2
						a3 += 4
						r0:32 = 0
						if t0 ~= 0 then
							if a3 <=u t1 then
								r0:32 = mem32[t0 + a2]
							end
						end
						goto .store_dst
					when shir.SH_OP_STORE_SHARED_U32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4]
						a2:32 &= 0xFFFFFFFC
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						r0:32 = mem32[a0 + a3 * 4]
						t0 = mem64[ctx + cabi.CpuWaveCtx.shared_ptr]
						t1 = mem64[ctx + cabi.CpuWaveCtx.shared_size]
						a3 := a2
						a3 += 4
						if t0 ~= 0 then
							if a3 <=u t1 then
								mem32[t0 + a2] = r0:32
							end
						end
						goto .next_lane
					when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_BINDLESS_U32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4] // byte off
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a3:32 = mem32[a0 + a3 * 4] // val
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xFF
						a0 := ctx
						invoke cabi.atomic_add_u32_helper
						goto .store_dst
					when shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_ATOMIC_CAS_BINDLESS then
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[a0 + a3 * 4] // expected
						mem32[stack + frame.cn_tmp + 0] = t0:32
						a0:32 = mem32[stack + frame.imm_v]
						a0:32 &= 0xFF
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[a0 + a3 * 4] // desired
						mem32[stack + frame.cn_tmp + 4] = t0:32
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4] // byte off
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 >>= 8
						a1:32 &= 0xFF
						a0 := ctx
						addr_stack @a3, frame.cn_tmp
						invoke cabi.atomic_cas_u32_helper
						goto .store_dst
					when shir.SH_OP_ATOMIC_ADD_F32 then
						// CAS loop for exact atomic f32 add
						.af32_lp:
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a3 = mem64[stack + frame.lane]
						a2:32 = mem32[a0 + a3 * 4] // byte_off
						a2:32 &= 0xFFFFFFFC
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xFF
						t0 = mem64[ctx + cabi.CpuWaveCtx.buf_ptrs]
						if t0 == 0 then
							r0:32 = 0
							goto .store_dst
						end
						t0 = mem64[t0 + a1 * 8]
						if t0 == 0 then
							r0:32 = 0
							goto .store_dst
						end
						a1:32 = mem32[t0 + a2] // old f32 bits
						mem32[stack + frame.cn_tmp + 0] = a1:32
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4] // delta f32 bits
						a0 = shir.SH_OP_FADD
						a3 = 0
						invoke _f32_alu
						mem32[stack + frame.cn_tmp + 4] = r0:32
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a3 = mem64[stack + frame.lane]
						a2:32 = mem32[a0 + a3 * 4]
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xFF
						a0 := ctx
						addr_stack @a3, frame.cn_tmp
						invoke cabi.atomic_cas_u32_helper
						t0:32 = mem32[stack + frame.cn_tmp + 0]
						if r0:32 ~= t0:32 then
							goto .af32_lp
						end
						goto .store_dst
					when shir.SH_OP_SAMPLE_TEX2D, shir.SH_OP_SAMPLE_TEX2D_LZ, shir.SH_OP_SAMPLE_BINDLESS_2D then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[a0 + a3 * 4]
						mem32[stack + frame.uv_tmp + 0] = t0:32
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[a0 + a3 * 4]
						mem32[stack + frame.uv_tmp + 4] = t0:32
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						addr_stack @a2, frame.uv_tmp
						addr_stack @a3, frame.rgba_tmp
						invoke sample_slot_lod
						// Scatter RGBA f32 into dst..dst+3 at current lane
						a3 = mem64[stack + frame.lane]
						a0:32 = mem32[stack + frame.dst_v]
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[stack + frame.rgba_tmp + 0]
						mem32[a0 + a3 * 4] = t0:32
						a0 += 16
						t0:32 = mem32[stack + frame.rgba_tmp + 4]
						mem32[a0 + a3 * 4] = t0:32
						a0 += 16
						t0:32 = mem32[stack + frame.rgba_tmp + 8]
						mem32[a0 + a3 * 4] = t0:32
						a0 += 16
						t0:32 = mem32[stack + frame.rgba_tmp + 12]
						mem32[a0 + a3 * 4] = t0:32
						goto .next_lane
					when shir.SH_OP_CMP then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a1:32 = mem32[a0 + a3 * 4]
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4]
						a0:32 = mem32[stack + frame.imm_v]
						invoke _cmp_lane
						goto .store_dst
					when shir.SH_OP_SELECT then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						t0:32 = mem32[a0 + a3 * 4]
						if t0:32 ~= 0 then
							a0:32 = mem32[stack + frame.s1_v]
						else
							a0:32 = mem32[stack + frame.imm_v]
						end
						a0 <<= 4
						a0 += vregs
						r0:32 = mem32[a0 + a3 * 4]
						goto .store_dst
					when shir.SH_OP_F16_LO_TO_F32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a0:32 = mem32[a0 + a3 * 4]
						invoke cabi.f16_to_f32_bits
						goto .store_dst
					when shir.SH_OP_F16_HI_TO_F32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a0:32 = mem32[a0 + a3 * 4]
						a0:32 >>= 16
						invoke cabi.f16_to_f32_bits
						goto .store_dst
					when shir.SH_OP_PACK_F16 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a0:32 = mem32[a0 + a3 * 4]
						invoke cabi.f32_to_f16_bits
						mem32[stack + frame.cn_tmp + 0] = r0:32
						a3 = mem64[stack + frame.lane]
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a0:32 = mem32[a0 + a3 * 4]
						invoke cabi.f32_to_f16_bits
						r0:32 <<= 16
						t0:32 = mem32[stack + frame.cn_tmp + 0]
						r0:32 |= t0:32
						goto .store_dst
					when shir.SH_OP_BFE_U32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						r0:32 = mem32[a0 + a3 * 4]
						t0:32 = mem32[stack + frame.imm_v]
						t1:32 = t0:32
						t1:32 &= 31
						while t1:32 >u 0 do
							r0:32 >>= 1
							t1:32 -= 1
						end
						t0:32 >>= 8
						t0:32 &= 31
						if t0:32 == 0 then
							r0:32 = 0
						else
							a1:32 = 1
							while t0:32 >u 0 do
								a1:32 <<= 1
								t0:32 -= 1
							end
							a1:32 -= 1
							r0:32 &= a1:32
						end
						goto .store_dst
					when shir.SH_OP_UNPACK_UNORM4X8_F32 then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a1:32 = mem32[a0 + a3 * 4]
						t0:32 = mem32[stack + frame.imm_v]
						t0:32 &= 3
						t0:32 <<= 3
						while t0:32 >u 0 do
							a1:32 >>= 1
							t0:32 -= 1
						end
						a1:32 &= 0xFF
						a0 = shir.SH_OP_U32_TO_F32
						a2 = 0
						a3 = 0
						invoke _f32_alu
						a1:32 = r0:32
						a0 = shir.SH_OP_FMUL
						movi @a2:32, 0x3B808081 // 1/255.0f
						a3 = 0
						invoke _f32_alu
						goto .store_dst
					when shir.SH_OP_PACK_UNORM4X8_F32 then
						t0:32 = 0
						mem32[stack + frame.cn_tmp + 0] = t0:32 // acc
						mem32[stack + frame.cn_tmp + 4] = t0:32 // k=0..3
						.pku4_lp:
						t0:32 = mem32[stack + frame.cn_tmp + 4]
						if t0:32 >=u 4 then
							r0:32 = mem32[stack + frame.cn_tmp + 0]
							goto .store_dst
						end
						a3 = mem64[stack + frame.lane]
						a0:32 = mem32[stack + frame.s0_v]
						a0:32 += t0:32
						a0 <<= 4
						a0 += vregs
						a1:32 = mem32[a0 + a3 * 4]
						a0 = shir.SH_OP_FSAT
						a2 = 0
						a3 = 0
						invoke _f32_alu
						a1:32 = r0:32
						a0 = shir.SH_OP_FMA
						movi @a2:32, 0x437F0000 // 255.0f
						movi @a3:32, 0x3F000000 // 0.5f
						invoke _f32_alu
						a1:32 = r0:32
						a0 = shir.SH_OP_F32_TO_U32
						a2 = 0
						a3 = 0
						invoke _f32_alu
						r0:32 &= 0xFF
						t0:32 = mem32[stack + frame.cn_tmp + 4]
						t1:32 = t0:32
						t1:32 <<= 3
						while t1:32 >u 0 do
							r0:32 <<= 1
							t1:32 -= 1
						end
						t1:32 = mem32[stack + frame.cn_tmp + 0]
						t1:32 |= r0:32
						mem32[stack + frame.cn_tmp + 0] = t1:32
						t0:32 += 1
						mem32[stack + frame.cn_tmp + 4] = t0:32
						goto .pku4_lp
					when shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_FMA, shir.SH_OP_FNMA, shir.SH_OP_FNEG, shir.SH_OP_FABS, shir.SH_OP_FRCP, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FFLOOR, shir.SH_OP_FFRACT, shir.SH_OP_FSAT, shir.SH_OP_U32_TO_F32, shir.SH_OP_F32_TO_U32, shir.SH_OP_S32_TO_F32, shir.SH_OP_F32_TO_S32, shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a1:32 = mem32[a0 + a3 * 4]
						a0:32 = mem32[stack + frame.s1_v]
						a0 <<= 4
						a0 += vregs
						a2:32 = mem32[a0 + a3 * 4]
						t1:32 = mem32[stack + frame.op_v]
						if t1:32 == shir.SH_OP_FMA then
							a0:32 = mem32[stack + frame.imm_v]
							a0 <<= 4
							a0 += vregs
							a3:32 = mem32[a0 + a3 * 4]
						elseif t1:32 == shir.SH_OP_FNMA then
							a0:32 = mem32[stack + frame.imm_v]
							a0 <<= 4
							a0 += vregs
							a3:32 = mem32[a0 + a3 * 4]
						else
							a3 = 0
						end
						a0:32 = t1:32
						invoke _f32_alu
						goto .store_dst
					when shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK then
						a0:32 = mem32[stack + frame.s0_v]
						a0 <<= 4
						a0 += vregs
						a1:32 = mem32[a0 + a3 * 4]
						a2:32 = mem32[stack + frame.imm_v]
						if t0:32 == shir.SH_OP_FADD_IMM then
							a0 = shir.SH_OP_FADD
							a3 = 0
						elseif t0:32 == shir.SH_OP_FSUB_IMM then
							a0 = shir.SH_OP_FSUB
							a3 = 0
						elseif t0:32 == shir.SH_OP_FMUL_IMM then
							a0 = shir.SH_OP_FMUL
							a3 = 0
						elseif t0:32 == shir.SH_OP_FMIN_IMM then
							a0 = shir.SH_OP_FMIN
							a3 = 0
						elseif t0:32 == shir.SH_OP_FMAX_IMM then
							a0 = shir.SH_OP_FMAX
							a3 = 0
						elseif t0:32 == shir.SH_OP_FRSUB_IMM then
							a0 := a1
							a1:32 = a2:32
							a2:32 = a0:32
							a0 = shir.SH_OP_FSUB
							a3 = 0
						elseif t0:32 == shir.SH_OP_FMAMK then
							a0:32 = mem32[stack + frame.s1_v]
							a0 <<= 4
							a0 += vregs
							a3:32 = mem32[a0 + a3 * 4]
							a0 = shir.SH_OP_FMA
						else
							// SH_OP_FMAAK: src0 * src1 + imm32
							a0:32 = mem32[stack + frame.s1_v]
							a0 <<= 4
							a0 += vregs
							a2:32 = mem32[a0 + a3 * 4]
							a3:32 = mem32[stack + frame.imm_v]
							a0 = shir.SH_OP_FMA
						end
						invoke _f32_alu
						goto .store_dst
					else
						r0 = -1
						goto .done
				end
				goto .next_lane

				.store_dst:
				a3 = mem64[stack + frame.lane]
				t0:32 = mem32[stack + frame.dst_v]
				t0 <<= 4
				t0 += vregs
				mem32[t0 + a3 * 4] = r0:32

				.next_lane:
				a3 = mem64[stack + frame.lane]
				a3 += 1
				mem64[stack + frame.lane] = a3
				goto .lane_lp

				.next_op:
				pc += 1
				goto .op_lp

				.done:
			end
			ret
		end

	end

	contract _bda_load_cb
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 128
			stack_net 0
		end

		contract _bda_store_cb
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   none
				clobbers  abi.volatile, abi.lr, flags
				stack_max 128
				stack_net 0
			end
