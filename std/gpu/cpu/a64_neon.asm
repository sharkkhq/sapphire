// std/gpu/cpu/a64_neon.asm — Layer 1: Native AArch64 NEON 4-Wide AOT CPU SIMD Shader Lowerer
// Lowers portable ShaderIr (all 92 opcodes 0..91: CS/VS/FS, 2x2 quad ddx/ddy, structured CF,
// bilinear sample2d, LDS, atomics, FP16, UNORM4x8, BDA, discard) into standalone PIC AArch64
// NEON machine code (`fn(ctx: *CpuWaveCtx)` in x0). Zero W^X, zero relocations, pin-safe
// (never touches x18 or x28). Host-portable across all 6 ABIs (can cross-compile from x86-64!).

module_version 1, 0, 0

import "../shader_ir.asm" as shir
import "abi.asm" as cabi

CF_MAX = 32

// Stack frame inside emitted AArch64 shader:
//   [sp +   0.. 79]: saved x29, x30, x19..x26 (80 bytes; x25=uniforms, x26=bary_vals)
//   [sp +  80.. 95]: lane bitmask vector {1, 2, 4, 8} (16 bytes)
//   [sp +  96..127]: scratch area for uv_tmp / rgba_tmp / cn_tmp (32 bytes)
//   [sp + 96..143]:  48B scratch (u, v, du_dx, dv_dx, du_dy, dv_dy, out_rgba[4])
//   [sp + 144..655]: CF stack (32 levels x 16 bytes: [saved_mask, else_mask])
// Total frame = 672 bytes (16-byte aligned).
// Promoted virtual registers: shader v0..v15 live directly in caller-saved NEON v16..v31!
A64_FRAME_SZ   = 672
A64_OFF_BITS   = 80
A64_OFF_SCR    = 96
A64_OFF_CF     = 144

// Lowerer context (56 bytes)
struct NeonCtx, layout=c
	out_buf:    u64 // +0
	pos:        u64 // +8  byte offset (multiple of 4)
	cap:        u64 // +16 byte capacity
	ovf:        u32 // +24
	cf_depth:   u32 // +28 current static CF nesting depth
	max_vreg:   u32 // +32
	stage:      u32 // +36
	cf_stk_ptr: u64 // +40 ptr to CfSlot[CF_MAX] on stack
	cf_sp:      u32 // +48
	max_mrt:    u32 // +52 highest MRT index declared via SH_OP_FS_OUT
end
assert NeonCtx.SIZE == 56

struct CfSlot, layout=c
	kind:       u32 // 0 = IF, 1 = IF_ELSE, 2 = WHILE
	patch_off:  u32 // byte offset of cbz / b instruction to patch
	hdr_off:    u32 // loop header byte offset (for WHILE)
	_pad0:      u32
end
assert CfSlot.SIZE == 16

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function lower(ir: *const shir.ShaderIr, out_buf: *u8, out_cap: u64, out_art: *shir.ShaderArtifact): i32
contract lower
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 1280
	stack_net 0
end

contract _emit32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _emit_movi32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _emit_ld_vreg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _emit_st_vreg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract _emit_spill_one
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _emit_spill_all16
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _emit_reload_all16
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _emit_dup_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end

contract _emit_sync_v4
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _emit_cmp_v0
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _emit_helper1_v0
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

contract _patch_cbz
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _patch_b
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// _emit32(ctx: arg0, insn32: arg1)
align 4
_emit32:
	do
		let ctx @ abi.arg0, insn @ abi.arg1, pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + NeonCtx.pos]
		cap = mem64[ctx + NeonCtx.cap]
		pos += 4
		if pos >u cap then
			pos:32 = 1
			mem32[ctx + NeonCtx.ovf] = pos:32
			ret
		end
		pos -= 4
		cap = mem64[ctx + NeonCtx.out_buf]
		mem32[cap + pos] = insn:32
		pos += 4
		mem64[ctx + NeonCtx.pos] = pos
		ret
	end

// _emit_movi32(ctx: arg0, wd: arg1, imm32: arg2)
align 4
_emit_movi32:
	do
		let ctx @ abi.s0, wd @ abi.s1, imm @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			wd:32 = a1:32
			imm:32 = a2:32
			// movz wd, #(imm & 0xFFFF)
			t0:32 = imm:32
			t0:32 &= 0xFFFF
			t0:32 <<= 5
			movi @a1:32, 0x52800000
			a1:32 |= t0:32
			a1:32 |= wd:32
			a0 := ctx
			invoke _emit32
			t0:32 = imm:32
			t0:32 >>= 16
			if t0:32 ~= 0 then
				// movk wd, #(imm >> 16), lsl #16
				t0:32 <<= 5
				movi @a1:32, 0x72A00000
				a1:32 |= t0:32
				a1:32 |= wd:32
				a0 := ctx
				invoke _emit32
			end
		end
		ret
	end

// _emit_ld_vreg(ctx: arg0, vt: arg1, vreg_idx: arg2)
// Promoted v0..v15 -> 0-memory `orr v{vt}.16b, v{16+idx}.16b, v{16+idx}.16b`; v16+ -> `ldr q{vt}, [x20, #idx*16]`
align 4
_emit_ld_vreg:
	do
		let a0 @ abi.arg0, vt @ abi.arg1, idx @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			idx:32 &= 0xFFF
			if idx:32 <u 16 then
				t1:32 = idx:32
				t1:32 += 16
				if t1:32 ~= vt:32 then
					t0:32 = t1:32
					t0:32 <<= 16
					t1:32 <<= 5
					t0:32 |= t1:32
					movi @t1:32, 0x4EA01C00
					t0:32 |= t1:32
					t0:32 |= vt:32
					vt:32 = t0:32
					invoke _emit32
				end
			else
				idx:32 <<= 10
				movi @t0:32, 0x3DC00000 | (20 << 5)
				t0:32 |= idx:32
				t0:32 |= vt:32
				vt:32 = t0:32
				invoke _emit32
			end
		end
		ret
	end

// _emit_st_vreg(ctx: arg0, vs: arg1, vreg_idx: arg2)
// Promoted v0..v15 -> 0-memory `orr`/`bsl` straight into v{16+idx}; v16+ -> `[x20, #idx*16]`
align 4
_emit_st_vreg:
	do
		let ctx @ abi.s0, vs @ abi.s1, idx @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			vs:32 = a1:32
			idx:32 = a2:32
			idx:32 &= 0xFFF
			t0:32 = mem32[ctx + NeonCtx.cf_depth]
			if idx:32 <u 16 then
				if t0:32 == 0 then
					// Direct register move into v{16+idx}
					t1:32 = idx:32
					t1:32 += 16
					if vs:32 ~= t1:32 then
						t0:32 = vs:32
						t0:32 <<= 16
						a1:32 = vs:32
						a1:32 <<= 5
						t0:32 |= a1:32
						movi @a1:32, 0x4EA01C00
						a1:32 |= t0:32
						a1:32 |= t1:32
						a0 := ctx
						invoke _emit32
					end
				else
					// Predicated in-register blend (0 memory loads/stores!):
					// orr v5.16b, v4.16b, v4.16b; bsl v5.16b, v{vs}.16b, v{16+idx}.16b; orr v{16+idx}.16b, v5.16b, v5.16b
					a0 := ctx
					movi @a1:32, 0x4EA01C00 | (4 << 16) | (4 << 5) | 5
					invoke _emit32
					t0:32 = idx:32
					t0:32 += 16
					t0:32 <<= 16
					t1:32 = vs:32
					t1:32 <<= 5
					movi @a1:32, 0x6E601C00 | 5
					a1:32 |= t0:32
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = idx:32
					t1:32 += 16
					movi @a1:32, 0x4EA01C00 | (5 << 16) | (5 << 5)
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
				end
			elseif t0:32 == 0 then
				t0:32 = idx:32
				t0:32 <<= 10
				movi @a1:32, 0x3D800000 | (20 << 5)
				a1:32 |= t0:32
				a1:32 |= vs:32
				a0 := ctx
				invoke _emit32
			else
				// ldr q3, [x20, #idx*16]
				a0 := ctx
				a1 = 3
				a2:32 = idx:32
				invoke _emit_ld_vreg
				// orr v5.16b, v4.16b, v4.16b (mov v5, v4)
				a0 := ctx
				movi @a1:32, 0x4EA01C00 | (4 << 16) | (4 << 5) | 5
				invoke _emit32
				// bsl v5.16b, v{vs}.16b, v3.16b
				t0:32 = vs:32
				t0:32 <<= 5
				movi @a1:32, 0x6E601C00 | (3 << 16) | 5
				a1:32 |= t0:32
				a0 := ctx
				invoke _emit32
				// str q5, [x20, #idx*16]
				t0:32 = idx:32
				t0:32 <<= 10
				movi @a1:32, 0x3D800000 | (20 << 5) | 5
				a1:32 |= t0:32
				a0 := ctx
				invoke _emit32
			end
		end
		ret
	end

// _emit_spill_one(ctx: arg0, vreg_idx: arg1) — if vreg_idx < 16, str q{16+idx}, [x20, #idx*16]
align 4
_emit_spill_one:
	do
		let a0 @ abi.arg0, idx @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			if idx:32 <u 16 then
				t0:32 = idx:32
				t0:32 <<= 10
				t1:32 = idx:32
				t1:32 += 16
				movi @idx:32, 0x3D800000 | (20 << 5)
				idx:32 |= t0:32
				idx:32 |= t1:32
				invoke _emit32
			end
		end
		ret
	end

// _emit_spill_all16(ctx: arg0) — spills promoted v16..v31 to [x20, #0..240] before helper blr
align 4
_emit_spill_all16:
	do
		let ctx @ abi.s0, i @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			i = 0
			while i <u 16 do
				t0:32 = i:32
				t0:32 <<= 10
				t1:32 = i:32
				t1:32 += 16
				movi @a1:32, 0x3D800000 | (20 << 5)
				a1:32 |= t0:32
				a1:32 |= t1:32
				a0 := ctx
				invoke _emit32
				i += 1
			end
		end
		ret
	end

// _emit_reload_all16(ctx: arg0) — reloads promoted v16..v31 from [x20, #0..240] after helper blr
align 4
_emit_reload_all16:
	do
		let ctx @ abi.s0, i @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			i = 0
			while i <u 16 do
				t0:32 = i:32
				t0:32 <<= 10
				t1:32 = i:32
				t1:32 += 16
				movi @a1:32, 0x3DC00000 | (20 << 5)
				a1:32 |= t0:32
				a1:32 |= t1:32
				a0 := ctx
				invoke _emit32
				i += 1
			end
		end
		ret
	end

// _emit_dup_imm(ctx: arg0, vd: arg1, imm32: arg2) -> movi w9, imm32; dup v{vd}.4s, w9
align 4
_emit_dup_imm:
	do
		let ctx @ abi.s0, vd @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			vd:32 = a1:32
			a1 = 9
			invoke _emit_movi32
			a0 := ctx
			movi @a1:32, 0x4E040C00 | (9 << 5)
			a1:32 |= vd:32
			invoke _emit32
		end
		ret
	end

// _emit_sync_v4(ctx: arg0) -> dup v4.4s, w21; cmtst v4.4s, v4.4s, v6.4s
align 4
_emit_sync_v4:
	do
		let ctx @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, abi.s0, align 16
			ctx := a0
			// ldr q6, [sp, #A64_OFF_BITS]
			movi @a1:32, 0x3DC00000 | ((A64_OFF_BITS >> 4) << 10) | (31 << 5) | 6
			invoke _emit32
			// dup v4.4s, w21
			a0 := ctx
			movi @a1:32, 0x4E040C00 | (21 << 5) | 4
			invoke _emit32
			// cmtst v4.4s, v4.4s, v6.4s
			a0 := ctx
			movi @a1:32, 0x4EA08C00 | (6 << 16) | (4 << 5) | 4
			invoke _emit32
		end
		ret
	end

// _emit_cmp_v0(ctx: arg0, cond_type: arg1)
// Compares v0.4s vs v1.4s per cond_type (cmp | (cmptype << 8)), writes 0xFFFFFFFF/0 mask into v0.4s!
align 4
_emit_cmp_v0:
	do
		let ctx @ abi.s0, cmp_k @ abi.s1, cty @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			cmp_k:32 = a1:32
			cmp_k:32 &= 0xFF
			cty:32 = a1:32
			cty:32 >>= 8
			cty:32 &= 0xFF
			if cty:32 == shir.SH_CMPTYPE_F32 then
				if cmp_k:32 == shir.SH_CMP_LT then
					// fcmgt v0.4s, v1.4s, v0.4s
					movi @a1:32, 0x6EA0E400 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_LE then
					// fcmge v0.4s, v1.4s, v0.4s
					movi @a1:32, 0x6E20E400 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_GT then
					// fcmgt v0.4s, v0.4s, v1.4s
					movi @a1:32, 0x6EA0E400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_GE then
					// fcmge v0.4s, v0.4s, v1.4s
					movi @a1:32, 0x6E20E400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_EQ then
					// fcmeq v0.4s, v0.4s, v1.4s
					movi @a1:32, 0x4E20E400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				else
					// fcmeq + not
					movi @a1:32, 0x4E20E400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x6E205800 | (0 << 5) | 0
					invoke _emit32
				end
			elseif cty:32 == shir.SH_CMPTYPE_S32 then
				if cmp_k:32 == shir.SH_CMP_LT then
					movi @a1:32, 0x4EA03400 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_LE then
					movi @a1:32, 0x4EA03C00 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_GT then
					movi @a1:32, 0x4EA03400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_GE then
					movi @a1:32, 0x4EA03C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_EQ then
					movi @a1:32, 0x6EA08C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				else
					movi @a1:32, 0x6EA08C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x6E205800 | (0 << 5) | 0
					invoke _emit32
				end
			else
				// U32
				if cmp_k:32 == shir.SH_CMP_LT then
					movi @a1:32, 0x6EA03400 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_LE then
					movi @a1:32, 0x6EA03C00 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_GT then
					movi @a1:32, 0x6EA03400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_GE then
					movi @a1:32, 0x6EA03C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				elseif cmp_k:32 == shir.SH_CMP_EQ then
					movi @a1:32, 0x6EA08C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
				else
					movi @a1:32, 0x6EA08C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x6E205800 | (0 << 5) | 0
					invoke _emit32
				end
			end
		end
		ret
	end

// _emit_helper1_v0(ctx: arg0, helper_byte_off: arg1)
// Calls [x23 + helper_byte_off](lane_val) on all 4 lanes of v0 (spilled via [sp + A64_OFF_SCR]),
// stores result into v0, and restores v4 mask if cf_depth > 0.
align 4
_emit_helper1_v0:
	do
		let ctx @ abi.s0, hoff @ abi.s1, lane @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			hoff:32 = a1:32
			// str q0, [sp, #A64_OFF_SCR]
			movi @a1:32, 0x3D800000 | ((A64_OFF_SCR >> 4) << 10) | (31 << 5) | 0
			invoke _emit32
			// Preserve promoted v16..v31 across scalar math helper blr calls
			a0 := ctx
			invoke _emit_spill_all16
			// Unrolled 4-lane call (0 branches, 4x ldr + blr + str!)
			lane = 0
			while lane <u 4 do
				// ldr w0, [sp, #A64_OFF_SCR + lane*4]
				t0:32 = A64_OFF_SCR
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 >>= 2
				t0:32 <<= 10
				movi @a1:32, 0xB9400000 | (31 << 5) | 0
				a1:32 |= t0:32
				a0 := ctx
				invoke _emit32
				// ldr x9, [x23, #hoff]
				t0:32 = hoff:32
				t0:32 >>= 3
				t0:32 <<= 10
				movi @a1:32, 0xF9400000 | (23 << 5) | 9
				a1:32 |= t0:32
				a0 := ctx
				invoke _emit32
				// blr x9
				a0 := ctx
				movi @a1:32, 0xD63F0000 | (9 << 5)
				invoke _emit32
				// str w0, [sp, #A64_OFF_SCR + lane*4]
				t0:32 = A64_OFF_SCR
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 >>= 2
				t0:32 <<= 10
				movi @a1:32, 0xB9000000 | (31 << 5) | 0
				a1:32 |= t0:32
				a0 := ctx
				invoke _emit32
				lane += 1
			end
			// Restore promoted v16..v31 & load result into v0
			a0 := ctx
			invoke _emit_reload_all16
			// ldr q0, [sp, #A64_OFF_SCR]
			a0 := ctx
			movi @a1:32, 0x3DC00000 | ((A64_OFF_SCR >> 4) << 10) | (31 << 5) | 0
			invoke _emit32
			// Restore v4 lane mask if inside CF
			t0:32 = mem32[ctx + NeonCtx.cf_depth]
			if t0:32 ~= 0 then
				a0 := ctx
				invoke _emit_sync_v4
			end
		end
		ret
	end

// _patch_cbz(ctx: arg0, insn_off: arg1, target_off: arg2)
align 4
_patch_cbz:
	do
		let ctx @ abi.arg0, off @ abi.arg1, tgt @ abi.arg2
		let d @ abi.t0, p @ abi.t1
		d = tgt
		d -= off
		d >>>= 2
		d &= 0x7FFFF
		d <<= 5
		p = mem64[ctx + NeonCtx.out_buf]
		p += off
		off:32 = mem32[p]
		off:32 |= d:32
		mem32[p] = off:32
		ret
	end

// _patch_b(ctx: arg0, insn_off: arg1, target_off: arg2)
align 4
_patch_b:
	do
		let ctx @ abi.arg0, off @ abi.arg1, tgt @ abi.arg2
		let d @ abi.t0, p @ abi.t1
		d = tgt
		d -= off
		d >>>= 2
		d &= 0x3FFFFFF
		p = mem64[ctx + NeonCtx.out_buf]
		p += off
		off:32 = mem32[p]
		off:32 |= d:32
		mem32[p] = off:32
		ret
	end

// lower(ir: arg0, out_buf: arg1, out_cap: arg2, out_art: arg3) -> i32 (0 = OK, -1 = err)
align 4
lower:
	do
		let ir @ abi.s0, ctx @ abi.s1, ops @ abi.s2, cnt @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(art: u64, nctx: NeonCtx, op_v: u32, dst_v: u32, s0_v: u32, s1_v: u32, imm_v: u32, lane: u32, cf_stk: CfSlot[CF_MAX]), align 16
			if a0 == 0 then
				r0 = -1
				goto .done
			end
			if a1 == 0 then
				r0 = -1
				goto .done
			end
			ir := a0
			mem64[stack + frame.art] = a3
			addr_stack @ctx, frame.nctx
			mem64[ctx + NeonCtx.out_buf] = a1
			t0 = 0
			mem64[ctx + NeonCtx.pos] = t0
			mem64[ctx + NeonCtx.cap] = a2
			mem32[ctx + NeonCtx.ovf] = t0:32
			mem32[ctx + NeonCtx.cf_depth] = t0:32
			mem32[ctx + NeonCtx.max_vreg] = t0:32
			mem32[ctx + NeonCtx.cf_sp] = t0:32
			t0:32 = mem32[ir + shir.ShaderIr.num_bufs]
			t0:32 >>= 8
			mem32[ctx + NeonCtx.stage] = t0:32
			addr_stack @t0, frame.cf_stk
			mem64[ctx + NeonCtx.cf_stk_ptr] = t0

			ops = mem64[ir + shir.ShaderIr.ops]
			cnt = mem64[ir + shir.ShaderIr.count]
			if ops == 0 then
				r0 = -1
				goto .done
			end

			// ---- Emit AArch64 NEON Prologue ----
			// sub sp, sp, #A64_FRAME_SZ (640)
			a0 := ctx
			movi @a1:32, 0xD10003FF | (A64_FRAME_SZ << 10)
			invoke _emit32
			// stp x29, x30, [sp, #0]
			a0 := ctx
			movi @a1:32, 0xA90003E0 | (0 << 15) | (30 << 10) | 29
			invoke _emit32
			// stp x19, x20, [sp, #16]
			a0 := ctx
			movi @a1:32, 0xA90003E0 | (2 << 15) | (20 << 10) | 19
			invoke _emit32
			// stp x21, x22, [sp, #32]
			a0 := ctx
			movi @a1:32, 0xA90003E0 | (4 << 15) | (22 << 10) | 21
			invoke _emit32
			// stp x23, x24, [sp, #48]
			a0 := ctx
			movi @a1:32, 0xA90003E0 | (6 << 15) | (24 << 10) | 23
			invoke _emit32
			// stp x25, x26, [sp, #64]
			a0 := ctx
			movi @a1:32, 0xA90003E0 | (8 << 15) | (26 << 10) | 25
			invoke _emit32
			// mov x19, x0 (CpuWaveCtx*)
			a0 := ctx
			movi @a1:32, 0xAA0003E0 | (0 << 16) | 19
			invoke _emit32
			// ldr x20, [x19, #CpuWaveCtx.vregs]
			a0 := ctx
			movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.vregs >> 3) << 10) | (19 << 5) | 20
			invoke _emit32
			// ldr x21, [x19, #CpuWaveCtx.exec_mask]
			a0 := ctx
			movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.exec_mask >> 3) << 10) | (19 << 5) | 21
			invoke _emit32
			// ldr x22, [x19, #CpuWaveCtx.alive_mask]
			a0 := ctx
			movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.alive_mask >> 3) << 10) | (19 << 5) | 22
			invoke _emit32
			// ldr x23, [x19, #CpuWaveCtx.helpers]
			a0 := ctx
			movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.helpers >> 3) << 10) | (19 << 5) | 23
			invoke _emit32
			// ldr x25, [x19, #CpuWaveCtx.uniforms] (cached ONCE!)
			a0 := ctx
			movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.uniforms >> 3) << 10) | (19 << 5) | 25
			invoke _emit32
			// ldr x26, [x19, #CpuWaveCtx.bary_vals] (cached ONCE!)
			a0 := ctx
			movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.bary_vals >> 3) << 10) | (19 << 5) | 26
			invoke _emit32
			// Zero-init promoted v16..v31 (0-cycle rename on ARM64; guarantees deterministic masked CF writes!)
			t0 = 16
			while t0 <u 32 do
				t1:32 = t0:32
				t1:32 <<= 16
				a1:32 = t0:32
				a1:32 <<= 5
				a1:32 |= t1:32
				a1:32 |= t0:32
				movi @t1:32, 0x6E201C00 // eor v{r}.16b, v{r}.16b, v{r}.16b
				a1:32 |= t1:32
				a0 := ctx
				mem32[stack + frame.lane] = t0:32
				invoke _emit32
				t0:32 = mem32[stack + frame.lane]
				t0:32 += 1
			end
			// add x24, sp, #A64_OFF_CF (runtime CF stack pointer)
			a0 := ctx
			movi @a1:32, 0x910003E0 | (A64_OFF_CF << 10) | 24
			invoke _emit32
			// Store lane bitmask constants {1, 2, 4, 8} at [sp, #A64_OFF_BITS]
			a0 := ctx
			movi @a1:32, 0x52800000 | (1 << 5) | 9
			invoke _emit32
			a0 := ctx
			movi @a1:32, 0xB9000000 | ((A64_OFF_BITS >> 2) << 10) | (31 << 5) | 9
			invoke _emit32
			a0 := ctx
			movi @a1:32, 0x52800000 | (2 << 5) | 9
			invoke _emit32
			a0 := ctx
			movi @a1:32, 0xB9000000 | (((A64_OFF_BITS + 4) >> 2) << 10) | (31 << 5) | 9
			invoke _emit32
			a0 := ctx
			movi @a1:32, 0x52800000 | (4 << 5) | 9
			invoke _emit32
			a0 := ctx
			movi @a1:32, 0xB9000000 | (((A64_OFF_BITS + 8) >> 2) << 10) | (31 << 5) | 9
			invoke _emit32
			a0 := ctx
			movi @a1:32, 0x52800000 | (8 << 5) | 9
			invoke _emit32
			a0 := ctx
			movi @a1:32, 0xB9000000 | (((A64_OFF_BITS + 12) >> 2) << 10) | (31 << 5) | 9
			invoke _emit32

			// ---- Main IR Lowering Loop ----
			idx = 0
			.op_lp:
			if idx >=u cnt then
				goto .epilogue
			end
			t0 := idx
			t0 <<= 3
			t0 += ops
			a0:32 = mem8[t0 + shir.ShaderIrOp.op]
			mem32[stack + frame.op_v] = a0:32
			a1:32 = mem8[t0 + shir.ShaderIrOp.dst]
			mem32[stack + frame.dst_v] = a1:32
			a2:32 = mem8[t0 + shir.ShaderIrOp.src0]
			mem32[stack + frame.s0_v] = a2:32
			a3:32 = mem8[t0 + shir.ShaderIrOp.src1]
			mem32[stack + frame.s1_v] = a3:32
			t1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
			mem32[stack + frame.imm_v] = t1:32

			// Track max_vreg for metadata
			t1:32 = mem32[ctx + NeonCtx.max_vreg]
			if a1:32 >u t1:32 then
				if a1:32 <u 128 then
					mem32[ctx + NeonCtx.max_vreg] = a1:32
				end
			end

			match a0
				when shir.SH_OP_END goto .epilogue
				when shir.SH_OP_SHARED_BYTES, shir.SH_OP_VS_EXPORT_PRIM_ID goto .next_op
				when shir.SH_OP_FS_OUT then
					t0:32 = mem32[stack + frame.dst_v]
					t1:32 = mem32[ctx + NeonCtx.max_mrt]
					if t0:32 >u t1:32 then
						mem32[ctx + NeonCtx.max_mrt] = t0:32
					end
					goto .next_op

				when shir.SH_OP_BARRIER then
					// Spill promoted v16..v31 around barrier callback
					a0 := ctx
					invoke _emit_spill_all16
					// ldr x9, [x23, #fn_barrier]; cbz x9, +8; mov x0, x19; blr x9
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuShaderHelpers.fn_barrier >> 3) << 10) | (23 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB4000000 | (3 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (19 << 16) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD63F0000 | (9 << 5)
					invoke _emit32
					a0 := ctx
					invoke _emit_reload_all16
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _emit_sync_v4
					end
					goto .next_op

				when shir.SH_OP_DISCARD then
					// bic x22, x22, x21; mov x21, #0
					a0 := ctx
					movi @a1:32, 0x8A200000 | (21 << 16) | (22 << 5) | 22
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD2800000 | 21
					invoke _emit32
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _emit_sync_v4
					end
					goto .next_op

				when shir.SH_OP_MOV_IMM then
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					if t0:32 == 0 then
						if t1:32 <u 16 then
							a0 := ctx
							a1:32 = t1:32
							a1:32 += 16
							a2:32 = mem32[stack + frame.imm_v]
							invoke _emit_dup_imm
							goto .next_op
						end
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.imm_v]
					invoke _emit_dup_imm
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_MOV_REG then
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					if t0:32 == 0 then
						a1:32 = mem32[stack + frame.dst_v]
						a2:32 = mem32[stack + frame.s0_v]
						if a1:32 <u 16 then
							a0 := ctx
							a1:32 += 16
							invoke _emit_ld_vreg
							goto .next_op
						end
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_MOV_UNIFORM, shir.SH_OP_LOAD_PC_U32 then
					// Cached x25 = ctx->uniforms -> 2 insns total: ldr w10, [x25, #slot*4]; dup v{vd}.4s, w10
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_LOAD_PC_U32 then
						t0:32 = mem32[stack + frame.imm_v]
					else
						t0:32 = mem32[stack + frame.s0_v]
					end
					t0:32 &= 63
					t0:32 <<= 10
					movi @a1:32, 0xB9400000 | (25 << 5) | 10
					a1:32 |= t0:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					if t0:32 == 0 then
						if t1:32 <u 16 then
							t1:32 += 16
							movi @a1:32, 0x4E040C00 | (10 << 5)
							a1:32 |= t1:32
							a0 := ctx
							invoke _emit32
							goto .next_op
						end
					end
					a0 := ctx
					movi @a1:32, 0x4E040C00 | (10 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_MOV_SYS then
					// ldr x9, [x19, #sys_vals]; ldr q{vd}, [x9, #sys_id*16]
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.sys_vals >> 3) << 10) | (19 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 31
					t0:32 <<= 10
					a2:32 = mem32[ctx + NeonCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					if a2:32 == 0 then
						if t1:32 <u 16 then
							t1:32 += 16
							movi @a1:32, 0x3DC00000 | (9 << 5)
							a1:32 |= t0:32
							a1:32 |= t1:32
							a0 := ctx
							invoke _emit32
							goto .next_op
						end
					end
					movi @a1:32, 0x3DC00000 | (9 << 5) | 0
					a1:32 |= t0:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_BARY_F then
					// Cached x26 = ctx->bary_vals -> 1 SINGLE INSN: ldr q{16+dst}, [x26, #slot*16]
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 15
					t0:32 <<= 10
					a2:32 = mem32[ctx + NeonCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					if a2:32 == 0 then
						if t1:32 <u 16 then
							t1:32 += 16
							movi @a1:32, 0x3DC00000 | (26 << 5)
							a1:32 |= t0:32
							a1:32 |= t1:32
							a0 := ctx
							invoke _emit32
							goto .next_op
						end
					end
					movi @a1:32, 0x3DC00000 | (26 << 5) | 0
					a1:32 |= t0:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- Binary Vector ALU (1 SINGLE register-to-register NEON instruction when promoted!) ----
				when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32, shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX then
					// Choose hardware regs: direct v16..v31 if <16 (0 copies!), else load into v0/v1
					a2:32 = mem32[stack + frame.s0_v]
					if a2:32 <u 16 then
						a2:32 += 16
					else
						a0 := ctx
						a1 = 0
						invoke _emit_ld_vreg
						a2:32 = 0
					end
					mem32[stack + frame.lane] = a2:32 // rn
					a2:32 = mem32[stack + frame.s1_v]
					if a2:32 <u 16 then
						a2:32 += 16
					else
						a0 := ctx
						a1 = 1
						invoke _emit_ld_vreg
						a2:32 = 1
					end
					// rm in a2, rd = (cf==0 && dst<16) ? (16+dst) : 0
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					a3:32 = 0
					if t0:32 == 0 then
						if t1:32 <u 16 then
							a3:32 = t1:32
							a3:32 += 16
						end
					end
					t0:32 = mem32[stack + frame.op_v]
					match t0
						when shir.SH_OP_ADD_U32 then
							movi @a1:32, 0x4EA08400
						when shir.SH_OP_SUB_U32 then
							movi @a1:32, 0x6EA08400
						when shir.SH_OP_MUL_U32 then
							movi @a1:32, 0x4EA09C00
						when shir.SH_OP_AND_U32 then
							movi @a1:32, 0x4E201C00
						when shir.SH_OP_OR_U32 then
							movi @a1:32, 0x4EA01C00
						when shir.SH_OP_XOR_U32 then
							movi @a1:32, 0x6E201C00
						when shir.SH_OP_MIN_U32 then
							movi @a1:32, 0x6EA06C00
						when shir.SH_OP_MAX_U32 then
							movi @a1:32, 0x6EA06400
						when shir.SH_OP_MIN_S32 then
							movi @a1:32, 0x4EA06C00
						when shir.SH_OP_MAX_S32 then
							movi @a1:32, 0x4EA06400
						when shir.SH_OP_FADD then
							movi @a1:32, 0x4E20D400
						when shir.SH_OP_FSUB then
							movi @a1:32, 0x4EA0D400
						when shir.SH_OP_FMUL then
							movi @a1:32, 0x6E20DC00
						when shir.SH_OP_FMIN then
							movi @a1:32, 0x4EA0C400
						else
							movi @a1:32, 0x4E20C400
					end
					a2:32 <<= 16 // rm
					a1:32 |= a2:32
					t0:32 = mem32[stack + frame.lane]
					t0:32 <<= 5 // rn
					a1:32 |= t0:32
					a1:32 |= a3:32 // rd
					a0 := ctx
					invoke _emit32
					if a3:32 == 0 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _emit_st_vreg
					end
					goto .next_op

					// ---- Immediate Integer & Float ALU ----
				when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 31
					if t1:32 ~= 0 then
						t0:32 = mem32[stack + frame.op_v]
						if t0:32 == shir.SH_OP_SHL_U32_IMM then
							t1:32 <<= 16
							movi @a1:32, 0x4F205400 | (0 << 5) | 0
							a1:32 |= t1:32
						elseif t0:32 == shir.SH_OP_SHR_U32_IMM then
							t0:32 = 64
							t0:32 -= t1:32
							t0:32 <<= 16
							movi @a1:32, 0x6F000400 | (0 << 5) | 0
							a1:32 |= t0:32
						else
							t0:32 = 64
							t0:32 -= t1:32
							t0:32 <<= 16
							movi @a1:32, 0x4F000400 | (0 << 5) | 0
							a1:32 |= t0:32
						end
						a0 := ctx
						invoke _emit32
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM, shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.imm_v]
					invoke _emit_dup_imm
					t0:32 = mem32[stack + frame.op_v]
					match t0
						when shir.SH_OP_ADD_U32_IMM then
							movi @a1:32, 0x4EA08400 | (1 << 16) | (0 << 5) | 0
						when shir.SH_OP_AND_U32_IMM then
							movi @a1:32, 0x4E201C00 | (1 << 16) | (0 << 5) | 0
						when shir.SH_OP_OR_U32_IMM then
							movi @a1:32, 0x4EA01C00 | (1 << 16) | (0 << 5) | 0
						when shir.SH_OP_FADD_IMM then
							movi @a1:32, 0x4E20D400 | (1 << 16) | (0 << 5) | 0
						when shir.SH_OP_FSUB_IMM then
							movi @a1:32, 0x4EA0D400 | (1 << 16) | (0 << 5) | 0
						when shir.SH_OP_FMUL_IMM then
							movi @a1:32, 0x6E20DC00 | (1 << 16) | (0 << 5) | 0
						when shir.SH_OP_FMIN_IMM then
							movi @a1:32, 0x4EA0C400 | (1 << 16) | (0 << 5) | 0
						when shir.SH_OP_FMAX_IMM then
							movi @a1:32, 0x4E20C400 | (1 << 16) | (0 << 5) | 0
						else
							// FRSUB_IMM: imm - src0 = fsub v0, v1, v0
							movi @a1:32, 0x4EA0D400 | (0 << 16) | (1 << 5) | 0
					end
					a0 := ctx
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- FMA / FNMA (True 1-insn register-to-register NEON fmla / fmls when promoted!) ----
				when shir.SH_OP_FMA, shir.SH_OP_FNMA then
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					if t0:32 == 0 then
						a1:32 = mem32[stack + frame.dst_v]
						a2:32 = mem32[stack + frame.s0_v]
						a3:32 = mem32[stack + frame.s1_v]
						t1:32 = mem32[stack + frame.imm_v]
						if a1:32 <u 16 then
							if a2:32 <u 16 then
								if a3:32 <u 16 then
									if t1:32 <u 16 then
										// Direct in-register FMA when dst == s2 (most common!) or dst != s0 && dst != s1!
										if a1:32 == t1:32 then
											t0:32 = mem32[stack + frame.op_v]
											if t0:32 == shir.SH_OP_FMA then
												movi @a1:32, 0x4E20CC00
											else
												movi @a1:32, 0x4EA0CC00
											end
											a3:32 += 16
											a3:32 <<= 16 // rm = s1 + 16
											a2:32 += 16
											a2:32 <<= 5  // rn = s0 + 16
											t1:32 += 16  // rd = dst + 16
											a1:32 |= a3:32
											a1:32 |= a2:32
											a1:32 |= t1:32
											a0 := ctx
											invoke _emit32
											goto .next_op
										end
									end
								end
							end
						end
					end
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.imm_v]
					invoke _emit_ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_FMA then
						movi @a1:32, 0x4E20CC00 | (2 << 16) | (1 << 5) | 0
					else
						movi @a1:32, 0x4EA0CC00 | (2 << 16) | (1 << 5) | 0
					end
					a0 := ctx
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_FMAMK then
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.imm_v]
					invoke _emit_dup_imm
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x4E20CC00 | (2 << 16) | (1 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_FMAAK then
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.imm_v]
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4E20CC00 | (2 << 16) | (1 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- Unary NEON Float / SFU / Conversion Ops ----
				when shir.SH_OP_FNEG, shir.SH_OP_FABS, shir.SH_OP_FSQRT, shir.SH_OP_FFLOOR, shir.SH_OP_U32_TO_F32, shir.SH_OP_F32_TO_U32, shir.SH_OP_S32_TO_F32, shir.SH_OP_F32_TO_S32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					match t0
						when shir.SH_OP_FNEG then
							movi @a1:32, 0x6EA0F800 | (0 << 5) | 0
						when shir.SH_OP_FABS then
							movi @a1:32, 0x4EA0F800 | (0 << 5) | 0
						when shir.SH_OP_FSQRT then
							movi @a1:32, 0x6EA1F800 | (0 << 5) | 0
						when shir.SH_OP_FFLOOR then
							movi @a1:32, 0x4E219800 | (0 << 5) | 0
						when shir.SH_OP_U32_TO_F32 then
							movi @a1:32, 0x6E21D800 | (0 << 5) | 0
						when shir.SH_OP_F32_TO_U32 then
							movi @a1:32, 0x6EA1B800 | (0 << 5) | 0
						when shir.SH_OP_S32_TO_F32 then
							movi @a1:32, 0x4E21D800 | (0 << 5) | 0
						else
							movi @a1:32, 0x4EA1B800 | (0 << 5) | 0
					end
					a0 := ctx
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_FRCP then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x6E20FC00 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_FRSQ then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x6EA1F800 | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x6E20FC00 | (0 << 16) | (1 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_FFRACT then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x4E219800 | (0 << 5) | 1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4EA0D400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_FSAT then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					a2 = 0
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4E20C400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4EA0C400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- Transcendentals via 0.5-ULP CpuShaderHelpers ----
				when shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_FSIN_TURN then
						a0 := ctx
						a1 = 1
						movi @a2:32, 0x40C90FDB
						invoke _emit_dup_imm
						a0 := ctx
						movi @a1:32, 0x6E20DC00 | (1 << 16) | (0 << 5) | 0
						invoke _emit32
						a1 = cabi.CpuShaderHelpers.fn_sin_f32
					elseif t0:32 == shir.SH_OP_FCOS_TURN then
						a0 := ctx
						a1 = 1
						movi @a2:32, 0x40C90FDB
						invoke _emit_dup_imm
						a0 := ctx
						movi @a1:32, 0x6E20DC00 | (1 << 16) | (0 << 5) | 0
						invoke _emit32
						a1 = cabi.CpuShaderHelpers.fn_cos_f32
					elseif t0:32 == shir.SH_OP_FSIN then
						a1 = cabi.CpuShaderHelpers.fn_sin_f32
					elseif t0:32 == shir.SH_OP_FCOS then
						a1 = cabi.CpuShaderHelpers.fn_cos_f32
					elseif t0:32 == shir.SH_OP_FEXP2 then
						a1 = cabi.CpuShaderHelpers.fn_exp2_f32
					else
						a1 = cabi.CpuShaderHelpers.fn_log2_f32
					end
					a0 := ctx
					invoke _emit_helper1_v0
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- 2x2 Quad Derivatives (3 NEON instructions!) ----
				when shir.SH_OP_DDX then
					// v0 = [a,b,c,d]; trn1 v1,v0,v0 = [a,a,c,c]; trn2 v2,v0,v0 = [b,b,d,d]; fsub v0,v2,v1 = [b-a,b-a,d-c,d-c]
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x4E802800 | (0 << 16) | (0 << 5) | 1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4E806800 | (0 << 16) | (0 << 5) | 2
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4EA0D400 | (1 << 16) | (2 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_DDY then
					// v0 = [a,b,c,d]; zip1.2d v1,v0,v0 = [a,b,a,b]; zip2.2d v2,v0,v0 = [c,d,c,d]; fsub v0,v2,v1 = [c-a,d-b,c-a,d-b]
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x4EC03800 | (0 << 16) | (0 << 5) | 1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4EC07800 | (0 << 16) | (0 << 5) | 2
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4EA0D400 | (1 << 16) | (2 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- CMP & SELECT ----
				when shir.SH_OP_CMP then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					invoke _emit_cmp_v0
					// ushr v0.4s, v0.4s, #31 (0xFFFFFFFF -> 1, 0 -> 0)
					a0 := ctx
					movi @a1:32, 0x6F000400 | ((64 - 31) << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_SELECT then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.imm_v]
					invoke _emit_ld_vreg
					// cmeq v0.4s, v0.4s, #0 (true where cond==0 -> pick v2; else pick v1!)
					a0 := ctx
					movi @a1:32, 0x4EA09800 | (0 << 5) | 0
					invoke _emit32
					// bsl v0.16b, v2.16b, v1.16b
					a0 := ctx
					movi @a1:32, 0x6E601C00 | (1 << 16) | (2 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- Bitfield, UNORM4x8 & FP16 Native NEON ----
				when shir.SH_OP_BFE_U32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					t1:32 = mem32[stack + frame.imm_v]
					t0:32 = t1:32
					t0:32 &= 31
					if t0:32 ~= 0 then
						t1:32 = 64
						t1:32 -= t0:32
						t1:32 <<= 16
						movi @a1:32, 0x6F000400 | (0 << 5) | 0
						a1:32 |= t1:32
						a0 := ctx
						invoke _emit32
					end
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 >>= 8
					t0:32 &= 31
					if t0:32 == 0 then
						a2 = 0
					else
						a2 = 1
						while t0:32 >u 0 do
							a2 <<= 1
							t0:32 -= 1
						end
						a2 -= 1
					end
					a0 := ctx
					a1 = 1
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4E201C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_UNPACK_UNORM4X8_F32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 &= 3
					t0:32 <<= 3
					if t0:32 ~= 0 then
						t1:32 = 64
						t1:32 -= t0:32
						t1:32 <<= 16
						movi @a1:32, 0x6F000400 | (0 << 5) | 0
						a1:32 |= t1:32
						a0 := ctx
						invoke _emit32
					end
					a0 := ctx
					a1 = 1
					a2 = 0xFF
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4E201C00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x6E21D800 | (0 << 5) | 0 // ucvtf v0.4s, v0.4s
					invoke _emit32
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3B808081 // 1/255.0f
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x6E20DC00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_PACK_UNORM4X8_F32 then
					// Pack 4 channels v[s0+0..3] in parallel across all 4 lanes!
					a0 := ctx
					a1 = 2
					a2 = 0
					invoke _emit_dup_imm // v2 = acc
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.pk4_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						a1 = 2
						a2:32 = mem32[stack + frame.dst_v]
						invoke _emit_st_vreg
						goto .next_op
					end
					a2:32 = mem32[stack + frame.s0_v]
					a2:32 += t0:32
					a0 := ctx
					a1 = 0
					invoke _emit_ld_vreg
					// Clamp [0, 1] * 255 + 0.5 -> fcvtzu
					a0 := ctx
					a1 = 1
					a2 = 0
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4E20C400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4EA0C400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x437F0000 // 255.0f
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x6E20DC00 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F000000 // 0.5f
					invoke _emit_dup_imm
					a0 := ctx
					movi @a1:32, 0x4E20D400 | (1 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x6EA1B800 | (0 << 5) | 0 // fcvtzu
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					if t0:32 ~= 0 then
						t1:32 = t0:32
						t1:32 <<= 3
						t1:32 <<= 16
						movi @a1:32, 0x4F205400 | (0 << 5) | 0
						a1:32 |= t1:32
						a0 := ctx
						invoke _emit32
					end
					a0 := ctx
					movi @a1:32, 0x4EA01C00 | (0 << 16) | (2 << 5) | 2 // orr v2, v2, v0
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .pk4_lp

				when shir.SH_OP_F16_LO_TO_F32 then
					// uzp1 v0.8h, v0.8h, v0.8h; fcvtl v0.4s, v0.4h (2 NEON insns for 4 lanes!)
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x4E401800 | (0 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x0E217800 | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_F16_HI_TO_F32 then
					// uzp2 v0.8h, v0.8h, v0.8h; fcvtl v0.4s, v0.4h
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x4E405800 | (0 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x0E217800 | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

				when shir.SH_OP_PACK_F16 then
					// fcvtn v0.4h, v0.4s; fcvtn v1.4h, v1.4s; zip1 v0.8h, v0.8h, v1.8h (3 NEON insns!)
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					movi @a1:32, 0x0E216800 | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x0E216800 | (1 << 5) | 1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4E403800 | (1 << 16) | (0 << 5) | 0 // zip1 v0.8h, v0.8h, v1.8h
					invoke _emit32
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _emit_st_vreg
					goto .next_op

					// ---- Memory Ops: Storage Buffers, Shared LDS, BDA, Sample2D, Atomics ----
				when shir.SH_OP_LOAD_U32 then
					// Bounds-checked 4-lane gather from buf_ptrs[s0] using byte offset v[s1]
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					invoke _emit_spill_one
					// x9 = buf_ptrs[slot], x10 = buf_sizes[slot], loop 4 lanes masked by x21
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.buf_ptrs >> 3) << 10) | (19 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 7
					t0:32 <<= 10
					movi @a1:32, 0xF9400000 | (9 << 5) | 9
					a1:32 |= t0:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.buf_sizes >> 3) << 10) | (19 << 5) | 10
					invoke _emit32
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 7
					t0:32 <<= 10
					movi @a1:32, 0xF9400000 | (10 << 5) | 10
					a1:32 |= t0:32
					a0 := ctx
					invoke _emit32
					// Zero v0 first (eor v0.16b, v0.16b, v0.16b — preserves x9!)
					a0 := ctx
					movi @a1:32, 0x6E201C00
					invoke _emit32
					// Unrolled 4-lane masked gather
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.ld_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _emit_st_vreg
						goto .next_op
					end
					// tbz x21, #lane, +8 insns (skip if inactive)
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (8 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// ldr w11, [x20, #(s1*16 + lane*4)]
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 11
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// and w11, w11, #~3 (bic #3 -> and #0xfffffffc: immr=0, imms=29 -> 0x121E756B)
					a0 := ctx
					movi @a1:32, 0x121E756B // and w11, w11, #0xfffffffc
					invoke _emit32
					// add x12, x11, #4; cmp x12, x10; b.hi +3
					a0 := ctx
					movi @a1:32, 0x91001000 | (11 << 5) | 12
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xEB00001F | (10 << 16) | (12 << 5)
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x54000068 // b.hi +3 insns
					invoke _emit32
					// ldr w12, [x9, x11]
					a0 := ctx
					movi @a1:32, 0xB8606800 | (11 << 16) | (9 << 5) | 12
					invoke _emit32
					// ins v0.s[lane], w12
					t0:32 = mem32[stack + frame.lane]
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x4E041C00 | (12 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .ld_lp

				when shir.SH_OP_STORE_U32 then
					// Bounds-checked 4-lane masked scatter to buf_ptrs[dst] at offset v[s0], val v[s1]
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					invoke _emit_spill_one
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					invoke _emit_spill_one
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.buf_ptrs >> 3) << 10) | (19 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 &= 7
					t0:32 <<= 10
					movi @a1:32, 0xF9400000 | (9 << 5) | 9
					a1:32 |= t0:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.buf_sizes >> 3) << 10) | (19 << 5) | 10
					invoke _emit32
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 &= 7
					t0:32 <<= 10
					movi @a1:32, 0xF9400000 | (10 << 5) | 10
					a1:32 |= t0:32
					a0 := ctx
					invoke _emit32
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.st_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						goto .next_op
					end
					// tbz x21, #lane, +8 insns
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (8 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// ldr w11, [x20, #(s0*16 + lane*4)]
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 11
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// and w11, w11, #0xfffffffc
					a0 := ctx
					movi @a1:32, 0x121E756B
					invoke _emit32
					// add x12, x11, #4; cmp x12, x10; b.hi +3
					a0 := ctx
					movi @a1:32, 0x91001000 | (11 << 5) | 12
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xEB00001F | (10 << 16) | (12 << 5)
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x54000068
					invoke _emit32
					// ldr w12, [x20, #(s1*16 + lane*4)]
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 12
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// str w12, [x9, x11]
					a0 := ctx
					movi @a1:32, 0xB8206800 | (11 << 16) | (9 << 5) | 12
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .st_lp

				when shir.SH_OP_LOAD_SHARED_U32 then
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					invoke _emit_spill_one
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.shared_ptr >> 3) << 10) | (19 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.shared_size >> 3) << 10) | (19 << 5) | 10
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x6E201C00 // eor v0.16b, v0.16b, v0.16b (preserves x9!)
					invoke _emit32
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.lds_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _emit_st_vreg
						goto .next_op
					end
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (8 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 11
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x121E756B
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x91001000 | (11 << 5) | 12
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xEB00001F | (10 << 16) | (12 << 5)
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x54000068
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB8606800 | (11 << 16) | (9 << 5) | 12
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x4E041C00 | (12 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .lds_lp

				when shir.SH_OP_STORE_SHARED_U32 then
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					invoke _emit_spill_one
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					invoke _emit_spill_one
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.shared_ptr >> 3) << 10) | (19 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuWaveCtx.shared_size >> 3) << 10) | (19 << 5) | 10
					invoke _emit32
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.sts_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						goto .next_op
					end
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (8 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 11
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x121E756B
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x91001000 | (11 << 5) | 12
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xEB00001F | (10 << 16) | (12 << 5)
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x54000068
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 12
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB8206800 | (11 << 16) | (9 << 5) | 12
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .sts_lp

				when shir.SH_OP_SAMPLE_TEX2D, shir.SH_OP_SAMPLE_BINDLESS_2D then
					// 4-lane masked call to [x23 + fn_sample2d_lod](x19, slot, &uv_grad, &rgba)
					a0 := ctx
					invoke _emit_spill_all16
					// Precompute 2x2 quad UV derivatives [du_dx, dv_dx, du_dy, dv_dy] into [sp + A64_OFF_SCR + 8..20]
					// BEFORE the lane loop so dst aliasing s0/s1 cannot corrupt them!
					// du_dx = s0[1] - s0[0] -> [sp + A64_OFF_SCR + 8]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += 1
					t1:32 <<= 10
					movi @a1:32, 0xBD400000 | (20 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 12
					movi @a1:32, 0xBD400000 | (20 << 5) | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x1E213800 // fsub s0, s0, s1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xBD000000 | (((A64_OFF_SCR + 8) >> 2) << 10) | (31 << 5) | 0
					invoke _emit32
					// dv_dx = s1[1] - s1[0] -> [sp + A64_OFF_SCR + 12]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += 1
					t1:32 <<= 10
					movi @a1:32, 0xBD400000 | (20 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 12
					movi @a1:32, 0xBD400000 | (20 << 5) | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x1E213800 // fsub s0, s0, s1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xBD000000 | (((A64_OFF_SCR + 12) >> 2) << 10) | (31 << 5) | 0
					invoke _emit32
					// du_dy = s0[2] - s0[0] -> [sp + A64_OFF_SCR + 16]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += 2
					t1:32 <<= 10
					movi @a1:32, 0xBD400000 | (20 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 12
					movi @a1:32, 0xBD400000 | (20 << 5) | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x1E213800 // fsub s0, s0, s1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xBD000000 | (((A64_OFF_SCR + 16) >> 2) << 10) | (31 << 5) | 0
					invoke _emit32
					// dv_dy = s1[2] - s1[0] -> [sp + A64_OFF_SCR + 20]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += 2
					t1:32 <<= 10
					movi @a1:32, 0xBD400000 | (20 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 12
					movi @a1:32, 0xBD400000 | (20 << 5) | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x1E213800 // fsub s0, s0, s1
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xBD000000 | (((A64_OFF_SCR + 20) >> 2) << 10) | (31 << 5) | 0
					invoke _emit32

					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.smp_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						invoke _emit_reload_all16
						t0:32 = mem32[ctx + NeonCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _emit_sync_v4
						end
						goto .next_op
					end
					// tbz x21, #lane, +20 insns (per-lane body stays EXACTLY 20 insns!)
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (20 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// Store u, v into [sp + A64_OFF_SCR + 0/4]
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB9000000 | ((A64_OFF_SCR >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB9000000 | (((A64_OFF_SCR + 4) >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					// x0=x19, w1=tex_slot, x2=sp+A64_OFF_SCR, x3=sp+A64_OFF_SCR+24
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (19 << 16) | 0
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 15
					t1:32 <<= 5
					movi @a1:32, 0x52800000 | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x910003E0 | (A64_OFF_SCR << 10) | 2
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x910003E0 | ((A64_OFF_SCR + 24) << 10) | 3
					invoke _emit32
					// ldr x9, [x23, #fn_sample2d_lod]; blr x9
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuShaderHelpers.fn_sample2d_lod >> 3) << 10) | (23 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD63F0000 | (9 << 5)
					invoke _emit32
					// Scatter 4 RGBA words from [sp + A64_OFF_SCR + 24..36] into dst+0..3 at lane
					t0:32 = mem32[stack + frame.lane]
					// R
					a0 := ctx
					movi @a1:32, 0xB9400000 | (((A64_OFF_SCR + 24) >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9000000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// G
					a0 := ctx
					movi @a1:32, 0xB9400000 | (((A64_OFF_SCR + 28) >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 += 1
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9000000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// B
					a0 := ctx
					movi @a1:32, 0xB9400000 | (((A64_OFF_SCR + 32) >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 += 2
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9000000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// A
					a0 := ctx
					movi @a1:32, 0xB9400000 | (((A64_OFF_SCR + 36) >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 += 3
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9000000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .smp_lp

				when shir.SH_OP_LOAD_BDA_U32 then
					a0 := ctx
					invoke _emit_spill_all16
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.bda_ld_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						invoke _emit_reload_all16
						t0:32 = mem32[ctx + NeonCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _emit_sync_v4
						end
						goto .next_op
					end
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (11 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (19 << 16) | 0
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 2
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA028021
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 0xFFFF
					t1:32 <<= 5
					movi @a1:32, 0x52800002
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 16
					t1:32 &= 0xFFFF
					t1:32 <<= 5
					movi @a1:32, 0x72A00002
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x8B020021
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuShaderHelpers.fn_bda_load >> 3) << 10) | (23 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD63F0000 | (9 << 5)
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9000000 | (20 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .bda_ld_lp

				when shir.SH_OP_STORE_BDA_U32 then
					a0 := ctx
					invoke _emit_spill_all16
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.bda_st_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						invoke _emit_reload_all16
						t0:32 = mem32[ctx + NeonCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _emit_sync_v4
						end
						goto .next_op
					end
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (11 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (19 << 16) | 0
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 2
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA028021
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 0xFFFF
					t1:32 <<= 5
					movi @a1:32, 0x52800002
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 16
					t1:32 &= 0xFFFF
					t1:32 <<= 5
					movi @a1:32, 0x72A00002
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x8B020021
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 2
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuShaderHelpers.fn_bda_store >> 3) << 10) | (23 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD63F0000 | (9 << 5)
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .bda_st_lp

				when shir.SH_OP_IMAGE_STORE then
					// 4-lane masked call to [x23 + fn_image_store](x19, imm32, x|(y<<32), sp+A64_OFF_SCR)
					a0 := ctx
					invoke _emit_spill_all16
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.imgst_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						invoke _emit_reload_all16
						t0:32 = mem32[ctx + NeonCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _emit_sync_v4
						end
						goto .next_op
					end
					// tbz w21, #lane, #(12 for count!=4, 18 for count==4)
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 8
					t1:32 &= 0xFF
					if t1:32 == 4 then
						movi @a1:32, 0x36000000 | (18 << 5) | 21
					else
						movi @a1:32, 0x36000000 | (12 << 5) | 21
					end
					t1:32 = t0:32
					t1:32 <<= 19
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// mov x0, x19
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (19 << 16) | 0
					invoke _emit32
					// movz/movk w1, imm32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 0xFFFF
					t1:32 <<= 5
					movi @a1:32, 0x52800001
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 16
					t1:32 &= 0xFFFF
					t1:32 <<= 5
					movi @a1:32, 0x72A00001
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// Pack x2 = x | (y << 32)
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 2
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// orr x2, x2, x9, lsl #32
					a0 := ctx
					movi @a1:32, 0xAA098042
					invoke _emit32
					// Store dst[lane] -> [sp + A64_OFF_SCR + 0]
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB9000000 | ((A64_OFF_SCR >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 8
					t1:32 &= 0xFF
					if t1:32 == 4 then
						// dst+1[lane] -> [sp + A64_OFF_SCR + 4]
						t0:32 = mem32[stack + frame.lane]
						t1:32 = mem32[stack + frame.dst_v]
						t1:32 += 1
						t1:32 <<= 2
						t1:32 += t0:32
						t1:32 <<= 10
						movi @a1:32, 0xB9400000 | (20 << 5) | 9
						a1:32 |= t1:32
						a0 := ctx
						invoke _emit32
						a0 := ctx
						movi @a1:32, 0xB9000000 | (((A64_OFF_SCR + 4) >> 2) << 10) | (31 << 5) | 9
						invoke _emit32
						// dst+2[lane] -> [sp + A64_OFF_SCR + 8]
						t0:32 = mem32[stack + frame.lane]
						t1:32 = mem32[stack + frame.dst_v]
						t1:32 += 2
						t1:32 <<= 2
						t1:32 += t0:32
						t1:32 <<= 10
						movi @a1:32, 0xB9400000 | (20 << 5) | 9
						a1:32 |= t1:32
						a0 := ctx
						invoke _emit32
						a0 := ctx
						movi @a1:32, 0xB9000000 | (((A64_OFF_SCR + 8) >> 2) << 10) | (31 << 5) | 9
						invoke _emit32
						// dst+3[lane] -> [sp + A64_OFF_SCR + 12]
						t0:32 = mem32[stack + frame.lane]
						t1:32 = mem32[stack + frame.dst_v]
						t1:32 += 3
						t1:32 <<= 2
						t1:32 += t0:32
						t1:32 <<= 10
						movi @a1:32, 0xB9400000 | (20 << 5) | 9
						a1:32 |= t1:32
						a0 := ctx
						invoke _emit32
						a0 := ctx
						movi @a1:32, 0xB9000000 | (((A64_OFF_SCR + 12) >> 2) << 10) | (31 << 5) | 9
						invoke _emit32
					end
					// add x3, sp, #A64_OFF_SCR
					a0 := ctx
					movi @a1:32, 0x910003E0 | (A64_OFF_SCR << 10) | 3
					invoke _emit32
					// ldr x9, [x23, #fn_image_store]; blr x9
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuShaderHelpers.fn_image_store >> 3) << 10) | (23 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD63F0000 | (9 << 5)
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .imgst_lp

				when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_BINDLESS_U32 then
					a0 := ctx
					invoke _emit_spill_all16
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.aa_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						invoke _emit_reload_all16
						t0:32 = mem32[ctx + NeonCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _emit_sync_v4
						end
						goto .next_op
					end
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (8 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (19 << 16) | 0
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 7
					t1:32 <<= 5
					movi @a1:32, 0x52800000 | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 2
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 3
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuShaderHelpers.fn_atomic_add >> 3) << 10) | (23 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD63F0000 | (9 << 5)
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9000000 | (20 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .aa_lp

				when shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_ATOMIC_CAS_BINDLESS then
					a0 := ctx
					invoke _emit_spill_all16
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.ac_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						invoke _emit_reload_all16
						t0:32 = mem32[ctx + NeonCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _emit_sync_v4
						end
						goto .next_op
					end
					t1:32 = t0:32
					t1:32 <<= 19
					movi @a1:32, 0x36000000 | (12 << 5) | 21
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					// cn_tmp[0] = expected (s1), cn_tmp[1] = desired (imm & 0xFF)
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s1_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB9000000 | ((A64_OFF_SCR >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 0xFF
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 9
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xB9000000 | (((A64_OFF_SCR + 4) >> 2) << 10) | (31 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (19 << 16) | 0
					invoke _emit32
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 8
					t1:32 &= 7
					t1:32 <<= 5
					movi @a1:32, 0x52800000 | 1
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.s0_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9400000 | (20 << 5) | 2
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x910003E0 | (A64_OFF_SCR << 10) | 3
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | ((cabi.CpuShaderHelpers.fn_atomic_cas >> 3) << 10) | (23 << 5) | 9
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xD63F0000 | (9 << 5)
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t1:32 = mem32[stack + frame.dst_v]
					t1:32 <<= 2
					t1:32 += t0:32
					t1:32 <<= 10
					movi @a1:32, 0xB9000000 | (20 << 5) | 0
					a1:32 |= t1:32
					a0 := ctx
					invoke _emit32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .ac_lp

					// ---- Structured Control Flow (Lane-Masked + All-Zero Fast Skip!) ----
				when shir.SH_OP_IF then
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					if t0:32 >=u CF_MAX then
						r0 = -1
						goto .done
					end
					// Load s0, s1 -> cmp -> extract 4-bit mask into w9
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					invoke _emit_cmp_v0
					// ldr q6, [sp, #A64_OFF_BITS]; and v0,v0,v6; addv s0,v0.4s; fmov w9,s0
					a0 := ctx
					movi @a1:32, 0x3DC00000 | ((A64_OFF_BITS >> 4) << 10) | (31 << 5) | 6
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4E201C00 | (6 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4EB1B800 | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x1E260009
					invoke _emit32
					// str x21, [x24, #0] (saved_mask)
					a0 := ctx
					movi @a1:32, 0xF9000000 | (24 << 5) | 21
					invoke _emit32
					// and x10, x21, x9 (then_mask)
					a0 := ctx
					movi @a1:32, 0x8A000000 | (9 << 16) | (21 << 5) | 10
					invoke _emit32
					// eor x11, x21, x10 (else_mask = saved ^ then)
					a0 := ctx
					movi @a1:32, 0xCA000000 | (10 << 16) | (21 << 5) | 11
					invoke _emit32
					// str x11, [x24, #8]; add x24, x24, #16; mov x21, x10
					a0 := ctx
					movi @a1:32, 0xF9000400 | (24 << 5) | 11
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x91004000 | (24 << 5) | 24
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xAA0003E0 | (10 << 16) | 21
					invoke _emit32
					// Sync v4 lane mask, then emit cbz x21, <patch>
					a0 := ctx
					invoke _emit_sync_v4
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 0 // IF
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + NeonCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					t0:32 += 1
					mem32[ctx + NeonCtx.cf_sp] = t0:32
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					t0:32 += 1
					mem32[ctx + NeonCtx.cf_depth] = t0:32
					a0 := ctx
					movi @a1:32, 0xB4000000 | 21 // cbz x21, <else/endif>
					invoke _emit32
					goto .next_op

				when shir.SH_OP_ELSE then
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					// Patch IF's cbz to land here!
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + NeonCtx.pos]
					a0 := ctx
					invoke _patch_cbz
					// Load else_mask = [x24 - 8] into x21; sync v4; emit cbz x21, <endif>
					a0 := ctx
					movi @a1:32, 0xF85F8315 // ldur x21, [x24, #-8]
					invoke _emit32
					a0 := ctx
					invoke _emit_sync_v4
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 1 // IF_ELSE
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + NeonCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					a0 := ctx
					movi @a1:32, 0xB4000000 | 21 // cbz x21, <endif>
					invoke _emit32
					goto .next_op

				when shir.SH_OP_ENDIF then
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					mem32[ctx + NeonCtx.cf_sp] = t0:32
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + NeonCtx.pos]
					a0 := ctx
					invoke _patch_cbz
					// Pop saved_mask: sub x24, x24, #16; ldr x21, [x24, #0]; and x21, x21, x22
					a0 := ctx
					movi @a1:32, 0xD1004000 | (24 << 5) | 24
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | (24 << 5) | 21
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x8A000000 | (22 << 16) | (21 << 5) | 21
					invoke _emit32
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[ctx + NeonCtx.cf_depth] = t0:32
					end
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _emit_sync_v4
					end
					goto .next_op

				when shir.SH_OP_WHILE_BEGIN then
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					if t0:32 >=u CF_MAX then
						r0 = -1
						goto .done
					end
					// Push saved_mask onto runtime CF stack
					a0 := ctx
					movi @a1:32, 0xF9000000 | (24 << 5) | 21
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x91004000 | (24 << 5) | 24
					invoke _emit32
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 2 // WHILE
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + NeonCtx.pos]
					mem32[a0 + CfSlot.hdr_off] = t1:32
					t0:32 += 1
					mem32[ctx + NeonCtx.cf_sp] = t0:32
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					t0:32 += 1
					mem32[ctx + NeonCtx.cf_depth] = t0:32
					a0 := ctx
					invoke _emit_sync_v4
					goto .next_op

				when shir.SH_OP_WHILE_COND then
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _emit_ld_vreg
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					invoke _emit_cmp_v0
					a0 := ctx
					movi @a1:32, 0x3DC00000 | ((A64_OFF_BITS >> 4) << 10) | (31 << 5) | 6
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4E201C00 | (6 << 16) | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x4EB1B800 | (0 << 5) | 0
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x1E260009
					invoke _emit32
					// x21 &= x9; sync v4; cbz x21, <while_end>
					a0 := ctx
					movi @a1:32, 0x8A000000 | (9 << 16) | (21 << 5) | 21
					invoke _emit32
					a0 := ctx
					invoke _emit_sync_v4
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					t1 = mem64[ctx + NeonCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					a0 := ctx
					movi @a1:32, 0xB4000000 | 21
					invoke _emit32
					goto .next_op

				when shir.SH_OP_WHILE_END then
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					mem32[ctx + NeonCtx.cf_sp] = t0:32
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					// Emit unconditional back-edge `b hdr_off`
					t1:32 = mem32[a0 + CfSlot.hdr_off]
					a1 = mem64[ctx + NeonCtx.pos]
					a0 := ctx
					movi @a1:32, 0x14000000
					invoke _emit32
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					a2:32 = mem32[a0 + CfSlot.hdr_off]
					a1 = mem64[ctx + NeonCtx.pos]
					a1 -= 4
					a0 := ctx
					invoke _patch_b
					// Patch WHILE_COND's cbz to land right after back-edge!
					t0:32 = mem32[ctx + NeonCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + NeonCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + NeonCtx.pos]
					a0 := ctx
					invoke _patch_cbz
					// Pop saved_mask & intersect with alive_mask
					a0 := ctx
					movi @a1:32, 0xD1004000 | (24 << 5) | 24
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0xF9400000 | (24 << 5) | 21
					invoke _emit32
					a0 := ctx
					movi @a1:32, 0x8A000000 | (22 << 16) | (21 << 5) | 21
					invoke _emit32
					t0:32 = mem32[ctx + NeonCtx.cf_depth]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[ctx + NeonCtx.cf_depth] = t0:32
					end
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _emit_sync_v4
					end
					goto .next_op

				else
					r0 = -1
					goto .done
			end

			.next_op:
			idx += 1
			goto .op_lp

			// ---- Emit AArch64 NEON Epilogue ----
			.epilogue:
			t0:32 = mem32[ctx + NeonCtx.cf_sp]
			if t0:32 ~= 0 then
				r0 = -1
				goto .done
			end
			// Flush promoted outputs (v16..v31) to ctx->vregs[0..]:
			//   - Fragment stage: ONLY active MRTs 0..((max_mrt+1)*4 - 1) (just 4 stores for 1-MRT PBR!)
			//   - Vertex stage: v4..min(max_vreg, 15) (clip_pos + varyings only!)
			//   - Compute stage: 0..min(max_vreg, 15)
			t0:32 = mem32[ctx + NeonCtx.stage]
			if t0:32 == shir.SH_STAGE_FRAGMENT then
				t1:32 = mem32[ctx + NeonCtx.max_mrt]
				t1:32 += 1
				t1:32 <<= 2 // (max_mrt + 1) * 4 (4 for 1 MRT, 8 for 2 MRTs, etc.)
				if t1:32 >u 16 then
					t1:32 = 16
				end
				a2:32 = 0
			elseif t0:32 == shir.SH_STAGE_VERTEX then
				t1:32 = mem32[ctx + NeonCtx.max_vreg]
				t1:32 += 1
				if t1:32 >u 16 then
					t1:32 = 16
				end
				a2:32 = 4 // VS outputs start at v4 (clip_pos)
			else
				t1:32 = mem32[ctx + NeonCtx.max_vreg]
				t1:32 += 1
				if t1:32 >u 16 then
					t1:32 = 16
				end
				a2:32 = 0
			end
			mem32[stack + frame.lane] = t1:32
			mem32[stack + frame.s0_v] = a2:32
			.ep_fl:
			a1:32 = mem32[stack + frame.s0_v]
			t0:32 = mem32[stack + frame.lane]
			if a1:32 >=u t0:32 then
				goto .ep_fl_done
			end
			a0 := ctx
			invoke _emit_spill_one
			a1:32 = mem32[stack + frame.s0_v]
			a1:32 += 1
			mem32[stack + frame.s0_v] = a1:32
			goto .ep_fl
			.ep_fl_done:
			// str x22, [x19, #CpuWaveCtx.alive_mask]
			a0 := ctx
			movi @a1:32, 0xF9000000 | ((cabi.CpuWaveCtx.alive_mask >> 3) << 10) | (19 << 5) | 22
			invoke _emit32
			// ldp x25, x26, [sp, #64]
			a0 := ctx
			movi @a1:32, 0xA94003E0 | (8 << 15) | (26 << 10) | 25
			invoke _emit32
			// ldp x23, x24, [sp, #48]
			a0 := ctx
			movi @a1:32, 0xA94003E0 | (6 << 15) | (24 << 10) | 23
			invoke _emit32
			// ldp x21, x22, [sp, #32]
			a0 := ctx
			movi @a1:32, 0xA94003E0 | (4 << 15) | (22 << 10) | 21
			invoke _emit32
			// ldp x19, x20, [sp, #16]
			a0 := ctx
			movi @a1:32, 0xA94003E0 | (2 << 15) | (20 << 10) | 19
			invoke _emit32
			// ldp x29, x30, [sp, #0]
			a0 := ctx
			movi @a1:32, 0xA94003E0 | (0 << 15) | (30 << 10) | 29
			invoke _emit32
			// add sp, sp, #A64_FRAME_SZ
			a0 := ctx
			movi @a1:32, 0x910003FF | (A64_FRAME_SZ << 10)
			invoke _emit32
			// ret
			a0 := ctx
			movi @a1:32, 0xD65F03C0
			invoke _emit32

			t0:32 = mem32[ctx + NeonCtx.ovf]
			if t0:32 ~= 0 then
				r0 = -1
				goto .done
			end

			t0 = mem64[stack + frame.art]
			if t0 ~= 0 then
				t1 = mem64[ctx + NeonCtx.pos]
				mem64[t0 + shir.ShaderArtifact.code_bytes] = t1
				t1 >>= 2
				mem32[t0 + shir.ShaderArtifact.instr_units] = t1:32
				t1:32 = mem32[ctx + NeonCtx.max_vreg]
				t1:32 += 1
				mem32[t0 + shir.ShaderArtifact.full_regs] = t1:32
				t1:32 = cabi.CPU_ISA_NEON
				mem32[t0 + shir.ShaderArtifact.flags] = t1:32
			end
			r0 = 0

			.done:
		end
		ret
	end

end
