// std/gpu/cpu/x64_avx2.asm — Layer 1: Native x86-64 AVX2 + FMA3 8-Wide Dual-Quad AOT Shader Lowerer
// Lowers portable ShaderIr (all 92 opcodes 0..91: CS/VS/FS, dual-2x2-quad ddx/ddy, structured CF,
// bilinear sample2d, LDS, atomics, FP16, UNORM4x8, discard) into standalone PIC x86-64 AVX2+FMA3
// machine code (`fn(ctx: *CpuWaveCtx)` with wave_width=8, 32-byte vreg stride [r12 + r*32]).
// Zero W^X, zero relocations, vzeroupper before ret, 100% pin-safe (NEVER touches r15!), 6-ABI host-portable.

module_version 1, 0, 0

import "../shader_ir.asm" as shir
import "abi.asm" as cabi

CF_MAX = 32

// Stack frame inside emitted AVX2 shader (5 pushes = 40B -> rsp%16==0, sub rsp, 896 keeps rsp%16==0 before calls!):
//   [rsp +   0.. 31]: Win64 shadow space (32 bytes)
//   [rsp +  32.. 63]: lane bitmask {1, 2, 4, 8, 16, 32, 64, 128} (32 bytes)
//   [rsp +  64..127]: scratch area (uv_tmp/rgba_tmp/8-lane spill, 64 bytes)
//   [rsp + 128..135]: runtime cf_sp pointer (8 bytes)
//   [rsp + 144..655]: CF stack (32 levels x 16 bytes: [saved_mask, else_mask])
//   [rsp + 656..815]: Win64 callee-saved xmm6..xmm15 (10 x 16 = 160 bytes)
// Register map (100% pin-safe — NEVER touches r15!):
//   GP:  rbx = ctx, r12 = vregs, r13 = exec_mask, r14 = alive_mask, rbp = ctx->uniforms
//   YMM: ymm0..ymm2 = scratch, ymm3 = 256-bit exec mask, ymm4..ymm15 = promoted shader v0..v11
AVX_FRAME_SZ   = 896
AVX_OFF_BITS   = 32
AVX_OFF_SCR    = 64
AVX_OFF_CFSP   = 128
AVX_OFF_CF     = 144
AVX_OFF_XMM    = 656

struct AvxCtx, layout=c
	out_buf:    u64 // +0
	pos:        u64 // +8
	cap:        u64 // +16
	ovf:        u32 // +24
	cf_depth:   u32 // +28
	max_vreg:   u32 // +32
	is_win64:   u32 // +36
	cf_stk_ptr: u64 // +40
	cf_sp:      u32 // +48
	has_cf:     u32 // +52
end
assert AvxCtx.SIZE == 56

struct CfSlot, layout=c
	kind:      u32
	patch_off: u32
	hdr_off:   u32
	_pad0:     u32
end
assert CfSlot.SIZE == 16

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function lower(ir: *const shir.ShaderIr, out_buf: *u8, out_cap: u64, out_art: *shir.ShaderArtifact): i32
contract lower
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 1440
	stack_net 0
end

// hydro: function lower_win64(ir: *const shir.ShaderIr, out_buf: *u8, out_cap: u64, out_art: *shir.ShaderArtifact): i32
contract lower_win64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 1440
	stack_net 0
end

contract _lower_impl
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 1280
	stack_net 0
end

contract _eb
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _ed
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _eb2
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _eb3
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _emit_vex3_rrr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _ld_vreg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract _st_vreg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

contract _spill_one
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract _spill_promoted
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

contract _reload_promoted
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

contract _dup_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract _sync_ymm3
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract _cmp_ymm0
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 224
	stack_net 0
end

contract _helper1_ymm0
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 288
	stack_net 0
end

contract _patch_rel32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

align 4
_eb:
	do
		let ctx @ abi.arg0, b @ abi.arg1, pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + AvxCtx.pos]
		cap = mem64[ctx + AvxCtx.cap]
		if pos >=u cap then
			pos:32 = 1
			mem32[ctx + AvxCtx.ovf] = pos:32
			ret
		end
		cap = mem64[ctx + AvxCtx.out_buf]
		mem8[cap + pos] = b
		pos += 1
		mem64[ctx + AvxCtx.pos] = pos
		ret
	end

align 4
_ed:
	do
		let ctx @ abi.arg0, d @ abi.arg1, pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + AvxCtx.pos]
		cap = mem64[ctx + AvxCtx.cap]
		pos += 4
		if pos >u cap then
			pos:32 = 1
			mem32[ctx + AvxCtx.ovf] = pos:32
			ret
		end
		pos -= 4
		cap = mem64[ctx + AvxCtx.out_buf]
		mem32[cap + pos] = d:32
		pos += 4
		mem64[ctx + AvxCtx.pos] = pos
		ret
	end

align 4
_eb2:
	do
		let ctx @ abi.s0, c1 @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			c1:32 = a2:32
			invoke _eb
			a0 := ctx
			a1:32 = c1:32
			invoke _eb
		end
		ret
	end

align 4
_eb3:
	do
		let ctx @ abi.s0, c1 @ abi.s1, c2 @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			c1:32 = a2:32
			c2:32 = a3:32
			invoke _eb
			a0 := ctx
			a1:32 = c1:32
			invoke _eb
			a0 := ctx
			a1:32 = c2:32
			invoke _eb
		end
		ret
	end

// _emit_vex3_rrr(ctx: arg0, op_spec: arg1, regs: arg2)
// Encodes any 3-operand VEX3 256-bit YMM0..YMM15 register-register instruction:
//   op_spec = (op << 8) | (pp << 4) | map   (map=1..3, pp=0..3, op=0..255)
//   regs    = (s1 << 8) | (s0 << 4) | dst   (dst, s0, s1 in 0..15)
align 4
_emit_vex3_rrr:
	do
		let ctx @ abi.s0, modrm @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			// modrm = 0xC0 | ((dst & 7) << 3) | (s1 & 7)
			t0:32 = a2:32
			t0:32 &= 7
			t0:32 <<= 3
			t1:32 = a2:32
			t1:32 >>= 8
			t1:32 &= 7
			t0:32 |= t1:32
			t0:32 |= 0xC0
			modrm:32 = t0:32
			// b1 = (R<<7) | 0x40 | (B<<5) | map
			t0:32 = a1:32
			t0:32 &= 3
			t0:32 |= 0x40
			t1:32 = a2:32
			t1:32 &= 15
			if t1:32 <u 8 then
				t0:32 |= 0x80
			end
			t1:32 = a2:32
			t1:32 >>= 8
			t1:32 &= 15
			if t1:32 <u 8 then
				t0:32 |= 0x20
			end
			t0:32 <<= 8
			t0:32 += 0xC4
			// b2 = (((s0 ^ 15) & 15) << 3) | 4 | pp
			a2:32 >>= 4
			a2:32 &= 15
			a2:32 ^= 15
			a2:32 <<= 3
			a2:32 |= 4
			t1:32 = a1:32
			t1:32 >>= 4
			t1:32 &= 3
			a2:32 |= t1:32
			a2:32 <<= 16
			t0:32 |= a2:32
			// op << 24
			a1:32 >>= 8
			a1:32 &= 0xFF
			a1:32 <<= 24
			a1:32 |= t0:32
			a0 := ctx
			invoke _ed
			a0 := ctx
			a1:32 = modrm:32
			invoke _eb
		end
		ret
	end

// _ld_vreg(ctx: arg0, ymm: arg1 (0..15), vreg_idx: arg2)
// Promoted v0..v11 -> 0-memory `vmovaps ymm{ymm}, ymm{4+idx}`; v12+ -> `vmovups ymm{ymm}, [r12 + idx*32]`
align 4
_ld_vreg:
	do
		let ctx @ abi.s0, ymm @ abi.s1, off @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			ymm:32 = a1:32
			ymm:32 &= 15
			off:32 = a2:32
			if off:32 <u 12 then
				t0:32 = off:32
				t0:32 += 4
				if t0:32 ~= ymm:32 then
					t0:32 <<= 8
					t0:32 |= ymm:32
					a0 := ctx
					movi @a1:32, 0x2801 // vmovaps ymm{ymm}, ymm{4+off}
					a2:32 = t0:32
					invoke _emit_vex3_rrr
				end
			else
				off:32 <<= 5
				a0 := ctx
				if ymm:32 <u 8 then
					movi @a1:32, 0x107CC1C4
				else
					movi @a1:32, 0x107C41C4
				end
				invoke _ed
				t0:32 = ymm:32
				t0:32 &= 7
				t0:32 <<= 3
				t0:32 += 0x84
				a0 := ctx
				a1:32 = t0:32
				a2 = 0x24
				invoke _eb2
				a0 := ctx
				a1:32 = off:32
				invoke _ed
			end
		end
		ret
	end

// _st_vreg(ctx: arg0, ymm: arg1 (0..2), vreg_idx: arg2)
// Promoted v0..v11: cf==0 -> vmovaps ymm{4+idx}, ymm{reg}; cf>0 -> 1-insn vblendvps ymm{4+idx}, ymm{4+idx}, ymm{reg}, ymm3
// Memory v12+: cf==0 -> vmovups [r12+idx*32], ymm{reg}; cf>0 -> load/vblendvps(ymm3)/store using scratch ymm1/2
align 4
_st_vreg:
	do
		let ctx @ abi.s0, ymm @ abi.s1, off @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			ymm:32 = a1:32
			ymm:32 &= 7
			off:32 = a2:32
			t0:32 = mem32[ctx + AvxCtx.cf_depth]
			if off:32 <u 12 then
				t1:32 = off:32
				t1:32 += 4
				if t0:32 == 0 then
					if t1:32 ~= ymm:32 then
						a2:32 = ymm:32
						a2:32 <<= 8
						a2:32 |= t1:32
						a0 := ctx
						movi @a1:32, 0x2801 // vmovaps ymm{4+off}, ymm{ymm}
						invoke _emit_vex3_rrr
					end
				else
					// vblendvps ymm{d}, ymm{d}, ymm{ymm}, ymm3
					a2:32 = ymm:32
					a2:32 <<= 8
					t0:32 = t1:32
					t0:32 <<= 4
					a2:32 |= t0:32
					a2:32 |= t1:32
					a0 := ctx
					movi @a1:32, 0x4A13
					invoke _emit_vex3_rrr
					a0 := ctx
					a1 = 0x30
					invoke _eb
				end
			elseif t0:32 == 0 then
				off:32 <<= 5
				a0 := ctx
				movi @a1:32, 0x117CC1C4
				invoke _ed
				t0:32 = ymm:32
				t0:32 <<= 3
				t0:32 += 0x84
				a0 := ctx
				a1:32 = t0:32
				a2 = 0x24
				invoke _eb2
				a0 := ctx
				a1:32 = off:32
				invoke _ed
			else
				// Pick scratch scr = (ymm == 2) ? 1 : 2 (never touches ymm3 or ymm4..ymm15!)
				if ymm:32 == 2 then
					t1:32 = 1
				else
					t1:32 = 2
				end
				// Load old into ymm{scr}: vmovups ymm{scr}, [r12 + off*32]
				a0 := ctx
				a1:32 = t1:32
				a2:32 = off:32
				invoke _ld_vreg
				// vblendvps ymm{scr}, ymm{scr}, ymm{ymm}, ymm3
				if ymm:32 == 2 then
					t1:32 = 1
				else
					t1:32 = 2
				end
				a2:32 = ymm:32
				a2:32 <<= 8
				t0:32 = t1:32
				t0:32 <<= 4
				a2:32 |= t0:32
				a2:32 |= t1:32
				a0 := ctx
				movi @a1:32, 0x4A13
				invoke _emit_vex3_rrr
				a0 := ctx
				a1 = 0x30
				invoke _eb
				// vmovups [r12 + off*32], ymm{scr}
				off:32 <<= 5
				a0 := ctx
				movi @a1:32, 0x117CC1C4
				invoke _ed
				if ymm:32 == 2 then
					a1 = 0x8C // (1<<3) + 0x84
				else
					a1 = 0x94 // (2<<3) + 0x84
				end
				a0 := ctx
				a2 = 0x24
				invoke _eb2
				a0 := ctx
				a1:32 = off:32
				invoke _ed
			end
		end
		ret
	end

// _spill_one(ctx: arg0, vreg_idx: arg1) -> if vreg_idx < 12, vmovups [r12 + idx*32], ymm{4+idx}
align 4
_spill_one:
	do
		let ctx @ abi.s0, idx @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			idx:32 = a1:32
			if idx:32 <u 12 then
				t0:32 = idx:32
				t0:32 += 4
				a0 := ctx
				if t0:32 <u 8 then
					movi @a1:32, 0x117CC1C4
				else
					movi @a1:32, 0x117C41C4
				end
				invoke _ed
				t0:32 = idx:32
				t0:32 += 4
				t0:32 &= 7
				t0:32 <<= 3
				t0:32 += 0x84
				a0 := ctx
				a1:32 = t0:32
				a2 = 0x24
				invoke _eb2
				t0:32 = idx:32
				t0:32 <<= 5
				a0 := ctx
				a1:32 = t0:32
				invoke _ed
			end
		end
		ret
	end

// _spill_promoted(ctx: arg0) -> spill ymm4..ymm15 to [r12 + 0..352] before helper calls
align 4
_spill_promoted:
	do
		let ctx @ abi.s0, i @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			i = 0
			.sp_lp:
			t0:32 = mem32[ctx + AvxCtx.max_vreg]
			t0:32 += 1
			if t0:32 >u 12 then
				t0:32 = 12
			end
			if i:32 >=u t0:32 then
				goto .sp_dn
			end
			a0 := ctx
			a1:32 = i:32
			invoke _spill_one
			i += 1
			goto .sp_lp
			.sp_dn:
		end
		ret
	end

// _reload_promoted(ctx: arg0) -> reload live promoted ymm4..ymm{4+n-1} from [r12 + 0..] after helper calls
align 4
_reload_promoted:
	do
		let ctx @ abi.s0, i @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			i = 0
			.rl_lp:
			t1:32 = mem32[ctx + AvxCtx.max_vreg]
			t1:32 += 1
			if t1:32 >u 12 then
				t1:32 = 12
			end
			if i:32 >=u t1:32 then
				goto .rl_dn
			end
			t0:32 = i:32
			t0:32 += 4
			a0 := ctx
			if t0:32 <u 8 then
				movi @a1:32, 0x107CC1C4
			else
				movi @a1:32, 0x107C41C4
			end
			invoke _ed
			t0:32 = i:32
			t0:32 += 4
			t0:32 &= 7
			t0:32 <<= 3
			t0:32 += 0x84
			a0 := ctx
			a1:32 = t0:32
			a2 = 0x24
			invoke _eb2
			t0:32 = i:32
			t0:32 <<= 5
			a0 := ctx
			a1:32 = t0:32
			invoke _ed
			i += 1
			goto .rl_lp
			.rl_dn:
		end
		ret
	end

// _dup_imm(ctx: arg0, ymm: arg1 (0..15), imm32: arg2)
// Emits: mov eax, imm32; vmovd xmm{r}, eax; vbroadcastss ymm{r}, xmm{r}
align 4
_dup_imm:
	do
		let ctx @ abi.s0, ymm @ abi.s1, imm @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			ymm:32 = a1:32
			ymm:32 &= 15
			imm:32 = a2:32
			a0 := ctx
			a1 = 0xB8
			invoke _eb
			a0 := ctx
			a1:32 = imm:32
			invoke _ed
			// vmovd xmm{r}, eax: C4 <R?E1:61> 79 6E (C0 + ((r&7)<<3))
			a0 := ctx
			if ymm:32 <u 8 then
				movi @a1:32, 0x6E79E1C4
			else
				movi @a1:32, 0x6E7961C4
			end
			invoke _ed
			t0:32 = ymm:32
			t0:32 &= 7
			t0:32 <<= 3
			t0:32 += 0xC0
			a0 := ctx
			a1:32 = t0:32
			invoke _eb
			// vbroadcastss ymm{r}, xmm{r}: C4 <R?E2:42> 7D 18 (C0 + ((r&7)<<3) + (r&7))
			a0 := ctx
			if ymm:32 <u 8 then
				movi @a1:32, 0x187DE2C4
			else
				movi @a1:32, 0x187D42C4
			end
			invoke _ed
			t0:32 = ymm:32
			t0:32 &= 7
			a1:32 = t0:32
			a1:32 <<= 3
			a1:32 += t0:32
			a1:32 += 0xC0
			a0 := ctx
			invoke _eb
		end
		ret
	end

// _sync_ymm3(ctx: arg0) -> expand 8-bit r13 into 256-bit lane mask ymm3
// vmovd xmm3, r13d; vbroadcastss ymm3, xmm3; vpand ymm3, ymm3, [rsp+32]; vpcmpeqd ymm3, ymm3, [rsp+32]
align 4
_sync_ymm3:
	do
		let ctx @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, align 16
			ctx := a0
			// vmovd xmm3, r13d: C4 C1 79 6E DD
			movi @a1:32, 0x6E79C1C4
			invoke _ed
			a0 := ctx
			a1 = 0xDD
			invoke _eb
			// vbroadcastss ymm3, xmm3: C4 E2 7D 18 DB
			a0 := ctx
			movi @a1:32, 0x187DE2C4
			invoke _ed
			a0 := ctx
			a1 = 0xDB
			invoke _eb
			// vpand ymm3, ymm3, [rsp+32]: C5 E5 DB 5C 24 20
			a0 := ctx
			movi @a1:32, 0x5CDBE5C5
			invoke _ed
			a0 := ctx
			a1 = 0x24
			a2 = AVX_OFF_BITS
			invoke _eb2
			// vpcmpeqd ymm3, ymm3, [rsp+32]: C5 E5 76 5C 24 20
			a0 := ctx
			movi @a1:32, 0x5C76E5C5
			invoke _ed
			a0 := ctx
			a1 = 0x24
			a2 = AVX_OFF_BITS
			invoke _eb2
		end
		ret
	end

// _cmp_ymm0(ctx: arg0, cond_type: arg1) -> compares ymm0 vs ymm1, 256-bit mask in ymm0
align 4
_cmp_ymm0:
	do
		let ctx @ abi.s0, cmp_k @ abi.s1, cty @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			cmp_k:32 = a1:32
			cmp_k:32 &= 0xFF
			cty:32 = a1:32
			cty:32 >>= 8
			cty:32 &= 0xFF
			if cty:32 == shir.SH_CMPTYPE_F32 then
				if cmp_k:32 == shir.SH_CMP_LT then
					// vcmpltps ymm0, ymm0, ymm1: C5 FC C2 C1 01
					movi @a1:32, 0xC1C2FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x01
					invoke _eb
				elseif cmp_k:32 == shir.SH_CMP_LE then
					movi @a1:32, 0xC1C2FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x02
					invoke _eb
				elseif cmp_k:32 == shir.SH_CMP_GT then
					// vcmpltps ymm0, ymm1, ymm0: C5 F4 C2 C0 01
					movi @a1:32, 0xC0C2F4C5
					invoke _ed
					a0 := ctx
					a1 = 0x01
					invoke _eb
				elseif cmp_k:32 == shir.SH_CMP_GE then
					movi @a1:32, 0xC0C2F4C5
					invoke _ed
					a0 := ctx
					a1 = 0x02
					invoke _eb
				elseif cmp_k:32 == shir.SH_CMP_EQ then
					movi @a1:32, 0xC1C2FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x00
					invoke _eb
				else
					movi @a1:32, 0xC1C2FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x04
					invoke _eb
				end
			else
				if cty:32 == shir.SH_CMPTYPE_U32 then
					if cmp_k:32 ~= shir.SH_CMP_EQ then
						if cmp_k:32 ~= shir.SH_CMP_NE then
							a0 := ctx
							a1 = 2
							movi @a2:32, 0x80000000
							invoke _dup_imm
							// vpxor ymm0, ymm0, ymm2; vpxor ymm1, ymm1, ymm2
							a0 := ctx
							movi @a1:32, 0xC2EFFDC5
							invoke _ed
							a0 := ctx
							movi @a1:32, 0xCAEFF5C5
							invoke _ed
						end
					end
				end
				if cmp_k:32 == shir.SH_CMP_EQ then
					a0 := ctx
					movi @a1:32, 0xC176FDC5
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_NE then
					a0 := ctx
					movi @a1:32, 0xC176FDC5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD276EDC5 // vpcmpeqd ymm2, ymm2, ymm2
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC2EFFDC5 // vpxor ymm0, ymm0, ymm2
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_GT then
					a0 := ctx
					movi @a1:32, 0xC166FDC5
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_LT then
					// vpcmpgtd ymm0, ymm1, ymm0: C5 F5 66 C0
					a0 := ctx
					movi @a1:32, 0xC066F5C5
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_LE then
					a0 := ctx
					movi @a1:32, 0xC166FDC5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD276EDC5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC2EFFDC5
					invoke _ed
				else
					a0 := ctx
					movi @a1:32, 0xC066F5C5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD276EDC5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC2EFFDC5
					invoke _ed
				end
			end
		end
		ret
	end

// _helper1_ymm0(ctx: arg0, helper_byte_off: arg1) -> 8-lane helper call on ymm0
align 4
_helper1_ymm0:
	do
		let ctx @ abi.s0, hoff @ abi.s1, lane @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			hoff:32 = a1:32
			// vmovups [rsp + AVX_OFF_SCR], ymm0: C5 FC 11 44 24 40
			movi @a1:32, 0x4411FCC5
			invoke _ed
			a0 := ctx
			a1 = 0x24
			a2 = AVX_OFF_SCR
			invoke _eb2
			// Spill promoted ymm4..ymm15 before helper calls
			a0 := ctx
			invoke _spill_promoted
			// vzeroupper before calling non-AVX helper
			a0 := ctx
			a1 = 0xC5
			a2 = 0xF8
			invoke _eb2
			a0 := ctx
			a1 = 0x77
			invoke _eb
			lane = 0
			while lane <u 8 do
				t0:32 = AVX_OFF_SCR
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				a0:32 = mem32[ctx + AvxCtx.is_win64]
				if a0:32 ~= 0 then
					movi @a1:32, 0x00244C8B
				else
					movi @a1:32, 0x00247C8B
				end
				t0:32 <<= 24
				a1:32 |= t0:32
				a0 := ctx
				invoke _ed
				// mov rax, [rbx + CpuWaveCtx.helpers (0x58)]; call [rax + hoff]
				a0 := ctx
				movi @a1:32, 0x58438B48
				invoke _ed
				a0 := ctx
				a1 = 0xFF
				a2 = 0x50
				invoke _eb2
				a0 := ctx
				a1:32 = hoff:32
				invoke _eb
				t0:32 = AVX_OFF_SCR
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 <<= 24
				movi @a1:32, 0x00244489
				a1:32 |= t0:32
				a0 := ctx
				invoke _ed
				lane += 1
			end
			// Reload promoted ymm4..ymm15 after helper calls
			a0 := ctx
			invoke _reload_promoted
			// vmovups ymm0, [rsp + AVX_OFF_SCR]
			a0 := ctx
			movi @a1:32, 0x4410FCC5
			invoke _ed
			a0 := ctx
			a1 = 0x24
			a2 = AVX_OFF_SCR
			invoke _eb2
			t0:32 = mem32[ctx + AvxCtx.cf_depth]
			if t0:32 ~= 0 then
				a0 := ctx
				invoke _sync_ymm3
			end
		end
		ret
	end

align 4
_patch_rel32:
	do
		let ctx @ abi.arg0, off @ abi.arg1, tgt @ abi.arg2
		let d @ abi.t0, p @ abi.t1
		d = tgt
		d -= off
		d -= 4
		p = mem64[ctx + AvxCtx.out_buf]
		mem32[p + off] = d:32
		ret
	end

align 4
lower:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, locals(args: u64[5]), align 16
			mem64[stack + frame.args + 0] = a0
			mem64[stack + frame.args + 8] = a1
			mem64[stack + frame.args + 16] = a2
			mem64[stack + frame.args + 24] = a3
			a0 = 0
			mem64[stack + frame.args + 32] = a0
			addr_stack @a0, frame.args
			a1 = 0
			a2 = 0
			a3 = 0
			invoke _lower_impl
		end
		ret
	end

align 4
lower_win64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, locals(args: u64[5]), align 16
			mem64[stack + frame.args + 0] = a0
			mem64[stack + frame.args + 8] = a1
			mem64[stack + frame.args + 16] = a2
			mem64[stack + frame.args + 24] = a3
			a0 = 1
			mem64[stack + frame.args + 32] = a0
			addr_stack @a0, frame.args
			a1 = 0
			a2 = 0
			a3 = 0
			invoke _lower_impl
		end
		ret
	end

// _lower_impl(args_ptr: arg0) -> i32 (0 = OK, -1 = err)
align 4
_lower_impl:
	do
		let ir @ abi.s0, ctx @ abi.s1, ops @ abi.s2, cnt @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(art: u64, actx: AvxCtx, op_v: u32, dst_v: u32, s0_v: u32, s1_v: u32, imm_v: u32, lane: u32, tmp_v: u32, rs0_v: u32, rs1_v: u32, rs2_v: u32, cf_stk: CfSlot[CF_MAX]), align 16
			ir = mem64[a0 + 0]
			t0 = mem64[a0 + 8]
			t1 = mem64[a0 + 16]
			a1 = mem64[a0 + 24]
			a2 = mem64[a0 + 32]
			if ir == 0 then
				r0 = -1
				goto .done
			end
			if t0 == 0 then
				r0 = -1
				goto .done
			end
			mem64[stack + frame.art] = a1
			addr_stack @ctx, frame.actx
			mem64[ctx + AvxCtx.out_buf] = t0
			mem64[ctx + AvxCtx.cap] = t1
			mem32[ctx + AvxCtx.is_win64] = a2:32
			t0 = 0
			mem64[ctx + AvxCtx.pos] = t0
			mem32[ctx + AvxCtx.ovf] = t0:32
			mem32[ctx + AvxCtx.cf_depth] = t0:32
			mem32[ctx + AvxCtx.max_vreg] = t0:32
			mem32[ctx + AvxCtx.cf_sp] = t0:32
			mem32[ctx + AvxCtx.has_cf] = t0:32
			addr_stack @t0, frame.cf_stk
			mem64[ctx + AvxCtx.cf_stk_ptr] = t0

			ops = mem64[ir + shir.ShaderIr.ops]
			cnt = mem64[ir + shir.ShaderIr.count]
			if ops == 0 then
				r0 = -1
				goto .done
			end

			// ---- Pre-scan ops[0..cnt) to compute exact live max_vreg and has_cf ----
			idx = 0
			.pre_lp:
			if idx >=u cnt then
				goto .pre_dn
			end
			t0 := idx
			t0 <<= 3
			t0 += ops
			a0:32 = mem8[t0 + shir.ShaderIrOp.op]
			if a0:32 == shir.SH_OP_END then
				goto .pre_dn
			end
			if a0:32 >=u shir.SH_OP_IF then
				if a0:32 <=u shir.SH_OP_WHILE_END then
					t1:32 = 1
					mem32[ctx + AvxCtx.has_cf] = t1:32
					// IF / WHILE_COND read src0, src1 as vregs!
					if a0:32 == shir.SH_OP_IF then
						goto .pre_src01
					elseif a0:32 == shir.SH_OP_WHILE_COND then
						goto .pre_src01
					end
					goto .pre_nx
				end
			end
			// Skip declarative / no-vreg-dst ops
			if a0:32 == shir.SH_OP_SHARED_BYTES then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_FS_OUT then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_VS_EXPORT_PRIM_ID then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_BARRIER then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_DISCARD then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_STORE_U32 then
				goto .pre_src01
			elseif a0:32 == shir.SH_OP_STORE_SHARED_U32 then
				goto .pre_src01
			elseif a0:32 == shir.SH_OP_STORE_BINDLESS_U32 then
				goto .pre_src01
			end
			a1:32 = mem8[t0 + shir.ShaderIrOp.dst]
			if a0:32 == shir.SH_OP_SAMPLE_TEX2D then
				a1:32 += 3
			elseif a0:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
				a1:32 += 3
			end
			if a1:32 <u 128 then
				t1:32 = mem32[ctx + AvxCtx.max_vreg]
				if a1:32 >u t1:32 then
					mem32[ctx + AvxCtx.max_vreg] = a1:32
				end
			end
			// Skip non-vreg src0/src1 ops (MOV_IMM, MOV_UNIFORM, MOV_SYS, BARY_F, LOAD_PC_U32)
			if a0:32 == shir.SH_OP_MOV_IMM then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_MOV_UNIFORM then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_MOV_SYS then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_BARY_F then
				goto .pre_nx
			elseif a0:32 == shir.SH_OP_LOAD_PC_U32 then
				goto .pre_nx
			end
			.pre_src01:
			a2:32 = mem8[t0 + shir.ShaderIrOp.src0]
			if a2:32 <u 128 then
				t1:32 = mem32[ctx + AvxCtx.max_vreg]
				if a2:32 >u t1:32 then
					mem32[ctx + AvxCtx.max_vreg] = a2:32
				end
			end
			a3:32 = mem8[t0 + shir.ShaderIrOp.src1]
			if a3:32 <u 128 then
				t1:32 = mem32[ctx + AvxCtx.max_vreg]
				if a3:32 >u t1:32 then
					mem32[ctx + AvxCtx.max_vreg] = a3:32
				end
			end
			if a0:32 == shir.SH_OP_FMA then
				a1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				a1:32 &= 0xFF
				if a1:32 <u 128 then
					t1:32 = mem32[ctx + AvxCtx.max_vreg]
					if a1:32 >u t1:32 then
						mem32[ctx + AvxCtx.max_vreg] = a1:32
					end
				end
			elseif a0:32 == shir.SH_OP_FNMA then
				a1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				a1:32 &= 0xFF
				if a1:32 <u 128 then
					t1:32 = mem32[ctx + AvxCtx.max_vreg]
					if a1:32 >u t1:32 then
						mem32[ctx + AvxCtx.max_vreg] = a1:32
					end
				end
			elseif a0:32 == shir.SH_OP_SELECT then
				a1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				a1:32 &= 0xFF
				if a1:32 <u 128 then
					t1:32 = mem32[ctx + AvxCtx.max_vreg]
					if a1:32 >u t1:32 then
						mem32[ctx + AvxCtx.max_vreg] = a1:32
					end
				end
			elseif a0:32 == shir.SH_OP_ATOMIC_CAS_U32 then
				a1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				a1:32 &= 0xFF
				if a1:32 <u 128 then
					t1:32 = mem32[ctx + AvxCtx.max_vreg]
					if a1:32 >u t1:32 then
						mem32[ctx + AvxCtx.max_vreg] = a1:32
					end
				end
			elseif a0:32 == shir.SH_OP_ATOMIC_CAS_BINDLESS then
				a1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				a1:32 &= 0xFF
				if a1:32 <u 128 then
					t1:32 = mem32[ctx + AvxCtx.max_vreg]
					if a1:32 >u t1:32 then
						mem32[ctx + AvxCtx.max_vreg] = a1:32
					end
				end
			elseif a0:32 == shir.SH_OP_PACK_UNORM4X8_F32 then
				a2:32 += 3
				if a2:32 <u 128 then
					t1:32 = mem32[ctx + AvxCtx.max_vreg]
					if a2:32 >u t1:32 then
						mem32[ctx + AvxCtx.max_vreg] = a2:32
					end
				end
			elseif a0:32 == shir.SH_OP_IMAGE_STORE then
				a1:32 = mem32[t0 + shir.ShaderIrOp.imm32]
				a1:32 >>= 8
				a1:32 &= 0xFF
				if a1:32 == 4 then
					a1:32 = mem8[t0 + shir.ShaderIrOp.dst]
					a1:32 += 3
					if a1:32 <u 128 then
						t1:32 = mem32[ctx + AvxCtx.max_vreg]
						if a1:32 >u t1:32 then
							mem32[ctx + AvxCtx.max_vreg] = a1:32
						end
					end
				end
			end
			.pre_nx:
			idx += 1
			goto .pre_lp
			.pre_dn:

			// ---- Emit x86-64 AVX2 Pin-Safe Prologue (NEVER touches r15!) ----
			a0 := ctx
			movi @a1:32, 0x54415553
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x56415541
			invoke _ed
			a0 := ctx
			a1 = 0x48
			a2 = 0x81
			a3 = 0xEC
			invoke _eb3
			a0 := ctx
			a1 = AVX_FRAME_SZ
			invoke _ed
			t0:32 = mem32[ctx + AvxCtx.is_win64]
			if t0:32 ~= 0 then
				// Save ONLY live Win64 callee-saved xmm6..xmm{min(15, 4 + max_vreg)}!
				t1:32 = mem32[ctx + AvxCtx.max_vreg]
				t1:32 += 5 // exclusive upper xmm reg (e.g. max_vreg=3 -> xmm4..xmm7 -> save xmm6,xmm7 -> count 2)
				if t1:32 >u 16 then
					t1:32 = 16
				end
				if t1:32 >u 6 then
					t1:32 -= 6
				else
					t1:32 = 0
				end
				mem32[stack + frame.tmp_v] = t1:32
				t0:32 = 0
				mem32[stack + frame.lane] = t0:32
				.w64_sv:
				t0:32 = mem32[stack + frame.lane]
				t1:32 = mem32[stack + frame.tmp_v]
				if t0:32 >=u t1:32 then
					goto .w64_sv_done
				end
				t1:32 = t0:32
				t1:32 += 6
				a0 := ctx
				if t1:32 <u 8 then
					movi @a1:32, 0x1178E1C4
				else
					movi @a1:32, 0x117861C4
				end
				invoke _ed
				t0:32 = mem32[stack + frame.lane]
				t1:32 = t0:32
				t1:32 += 6
				t1:32 &= 7
				t1:32 <<= 3
				t1:32 += 0x84
				a0 := ctx
				a1:32 = t1:32
				a2 = 0x24
				invoke _eb2
				t0:32 = mem32[stack + frame.lane]
				t0:32 <<= 4
				t0:32 += AVX_OFF_XMM
				a0 := ctx
				a1:32 = t0:32
				invoke _ed
				t0:32 = mem32[stack + frame.lane]
				t0:32 += 1
				mem32[stack + frame.lane] = t0:32
				goto .w64_sv
				.w64_sv_done:
			end
			t0:32 = mem32[ctx + AvxCtx.is_win64]
			a0 := ctx
			a1 = 0x48
			a2 = 0x89
			if t0:32 ~= 0 then
				a3 = 0xCB
			else
				a3 = 0xFB
			end
			invoke _eb3
			// r12=vregs, r13=exec_mask, r14=alive_mask, rbp=uniforms (CpuWaveCtx.uniforms == 0x18)
			a0 := ctx
			a1 = 0x4C
			a2 = 0x8B
			a3 = 0x23
			invoke _eb3
			a0 := ctx
			movi @a1:32, 0x086B8B4C
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x10738B4C
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x186B8B48
			invoke _ed
			// Zero-init ONLY live promoted ymm4..ymm{4 + min(max_vreg, 11)} via vxorps (0-cycle rename!)
			t1:32 = mem32[ctx + AvxCtx.max_vreg]
			t1:32 += 5
			if t1:32 >u 16 then
				t1:32 = 16
			end
			mem32[stack + frame.tmp_v] = t1:32
			t0:32 = 4
			mem32[stack + frame.lane] = t0:32
			.z_ymm:
			t0:32 = mem32[stack + frame.lane]
			t1:32 = mem32[stack + frame.tmp_v]
			if t0:32 >=u t1:32 then
				goto .z_ymm_done
			end
			a2:32 = t0:32
			a2:32 <<= 8
			t1:32 = t0:32
			t1:32 <<= 4
			a2:32 |= t1:32
			a2:32 |= t0:32
			a0 := ctx
			movi @a1:32, 0x5701
			invoke _emit_vex3_rrr
			t0:32 = mem32[stack + frame.lane]
			t0:32 += 1
			mem32[stack + frame.lane] = t0:32
			goto .z_ymm
			.z_ymm_done:
			// Emit CF stack pointer & lane bitmask table ONLY when shader has control flow (has_cf != 0)!
			t0:32 = mem32[ctx + AvxCtx.has_cf]
			if t0:32 ~= 0 then
				// lea rax, [rsp + AVX_OFF_CF]; mov [rsp + AVX_OFF_CFSP], rax (disp32 since 128..144 > 127)
				a0 := ctx
				movi @a1:32, 0x24848D48
				invoke _ed
				a0 := ctx
				a1 = AVX_OFF_CF
				invoke _ed
				a0 := ctx
				movi @a1:32, 0x24848948
				invoke _ed
				a0 := ctx
				a1 = AVX_OFF_CFSP
				invoke _ed
				// Init 8 lane bitmasks {1, 2, 4, 8, 16, 32, 64, 128} at [rsp + 32..60]
				t0:32 = 0
				mem32[stack + frame.lane] = t0:32
				.init_bits:
				t0:32 = mem32[stack + frame.lane]
				if t0:32 >=u 8 then
					goto .init_done
				end
				t1:32 = t0:32
				t1:32 <<= 2
				t1:32 += AVX_OFF_BITS
				t1:32 <<= 24
				movi @a1:32, 0x002444C7
				a1:32 |= t1:32
				a0 := ctx
				invoke _ed
				t0:32 = mem32[stack + frame.lane]
				a1 = 1
				while t0:32 >u 0 do
					a1 <<= 1
					t0:32 -= 1
				end
				a0 := ctx
				invoke _ed
				t0:32 = mem32[stack + frame.lane]
				t0:32 += 1
				mem32[stack + frame.lane] = t0:32
				goto .init_bits
				.init_done:
			end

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

			match a0
				when shir.SH_OP_END goto .epilogue
				when shir.SH_OP_SHARED_BYTES, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID goto .next_op

				when shir.SH_OP_BARRIER then
					// Spill promoted ymm4..ymm15 around barrier callback
					a0 := ctx
					invoke _spill_promoted
					a0 := ctx
					a1 = 0xC5
					a2 = 0xF8
					a3 = 0x77 // vzeroupper
					invoke _eb3
					// mov rax, [rbx + 0x58] (helpers); mov rax, [rax + 0x28] (fn_barrier)
					a0 := ctx
					movi @a1:32, 0x58438B48
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x28408B48
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x74C08548
					invoke _ed
					a0 := ctx
					a1 = 5
					invoke _eb
					t0:32 = mem32[ctx + AvxCtx.is_win64]
					a0 := ctx
					a1 = 0x48
					a2 = 0x89
					if t0:32 ~= 0 then
						a3 = 0xD9
					else
						a3 = 0xDF
					end
					invoke _eb3
					a0 := ctx
					a1 = 0xFF
					a2 = 0xD0
					invoke _eb2
					a0 := ctx
					invoke _reload_promoted
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_ymm3
					end
					goto .next_op

				when shir.SH_OP_DISCARD then
					a0 := ctx
					a1 = 0x4C
					a2 = 0x89
					a3 = 0xE8
					invoke _eb3
					a0 := ctx
					a1 = 0x48
					a2 = 0xF7
					a3 = 0xD0
					invoke _eb3
					a0 := ctx
					a1 = 0x49
					a2 = 0x21
					a3 = 0xC6
					invoke _eb3
					a0 := ctx
					a1 = 0x45
					a2 = 0x31
					a3 = 0xED
					invoke _eb3
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_ymm3
					end
					goto .next_op

				when shir.SH_OP_MOV_IMM then
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					if t0:32 == 0 then
						if t1:32 <u 12 then
							a0 := ctx
							a1:32 = t1:32
							a1:32 += 4
							a2:32 = mem32[stack + frame.imm_v]
							invoke _dup_imm
							goto .next_op
						end
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.imm_v]
					invoke _dup_imm
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_MOV_REG then
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					if t0:32 == 0 then
						a1:32 = mem32[stack + frame.dst_v]
						if a1:32 <u 12 then
							a0 := ctx
							a1:32 += 4
							a2:32 = mem32[stack + frame.s0_v]
							invoke _ld_vreg
							goto .next_op
						end
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_MOV_UNIFORM, shir.SH_OP_LOAD_PC_U32 then
					// Cached rbp = ctx->uniforms -> 1 SINGLE insn: vbroadcastss ymm{rd}, dword ptr [rbp + slot*4]
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					a3:32 = 0
					if t0:32 == 0 then
						if t1:32 <u 12 then
							a3:32 = t1:32
							a3:32 += 4
						end
					end
					mem32[stack + frame.rs0_v] = a3:32 // rd
					a0 := ctx
					if a3:32 <u 8 then
						movi @a1:32, 0x187DE2C4
					else
						movi @a1:32, 0x187D62C4
					end
					invoke _ed
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_LOAD_PC_U32 then
						t0:32 = mem32[stack + frame.imm_v]
					else
						t0:32 = mem32[stack + frame.s0_v]
					end
					t0:32 &= 63
					t0:32 <<= 2
					mem32[stack + frame.tmp_v] = t0:32 // byte offset 0..252
					t1:32 = mem32[stack + frame.rs0_v]
					t1:32 &= 7
					t1:32 <<= 3
					if t0:32 <u 128 then
						t1:32 += 0x45 // [rbp + disp8]
						a0 := ctx
						a1:32 = t1:32
						a2:32 = t0:32
						invoke _eb2
					else
						t1:32 += 0x85 // [rbp + disp32]
						a0 := ctx
						a1:32 = t1:32
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.tmp_v]
						invoke _ed
					end
					t0:32 = mem32[stack + frame.rs0_v]
					if t0:32 == 0 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
					end
					goto .next_op

				when shir.SH_OP_MOV_SYS then
					// mov rax, [rbx+0x48]; vmovups ymm{rd}, [rax + slot*32]
					a0 := ctx
					movi @a1:32, 0x48438B48
					invoke _ed
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					a3:32 = 0
					if t0:32 == 0 then
						if t1:32 <u 12 then
							a3:32 = t1:32
							a3:32 += 4
						end
					end
					mem32[stack + frame.rs0_v] = a3:32
					a0 := ctx
					if a3:32 <u 8 then
						movi @a1:32, 0x107CE1C4
					else
						movi @a1:32, 0x107C61C4
					end
					invoke _ed
					t1:32 = mem32[stack + frame.rs0_v]
					t1:32 &= 7
					t1:32 <<= 3
					t1:32 |= 0x80 // [rax + disp32]
					a0 := ctx
					a1:32 = t1:32
					invoke _eb
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 31
					t0:32 <<= 5
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					t0:32 = mem32[stack + frame.rs0_v]
					if t0:32 == 0 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
					end
					goto .next_op

				when shir.SH_OP_BARY_F then
					// mov rax, [rbx+0x50]; vmovups ymm{rd}, [rax + slot*32]
					a0 := ctx
					movi @a1:32, 0x50438B48
					invoke _ed
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					a3:32 = 0
					if t0:32 == 0 then
						if t1:32 <u 12 then
							a3:32 = t1:32
							a3:32 += 4
						end
					end
					mem32[stack + frame.rs0_v] = a3:32
					a0 := ctx
					if a3:32 <u 8 then
						movi @a1:32, 0x107CE1C4
					else
						movi @a1:32, 0x107C61C4
					end
					invoke _ed
					t1:32 = mem32[stack + frame.rs0_v]
					t1:32 &= 7
					t1:32 <<= 3
					t1:32 |= 0x80 // [rax + disp32]
					a0 := ctx
					a1:32 = t1:32
					invoke _eb
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 15
					t0:32 <<= 5
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					t0:32 = mem32[stack + frame.rs0_v]
					if t0:32 == 0 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
					end
					goto .next_op

					// ---- Native 8-Wide AVX2 Binary Float & Integer ALU (1 direct reg-to-reg instruction!) ----
				when shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_MUL_U32, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
					a2:32 = mem32[stack + frame.s0_v]
					if a2:32 <u 12 then
						a2:32 += 4
					else
						a0 := ctx
						a1 = 0
						invoke _ld_vreg
						a2:32 = 0
					end
					mem32[stack + frame.rs0_v] = a2:32
					a2:32 = mem32[stack + frame.s1_v]
					if a2:32 <u 12 then
						a2:32 += 4
					else
						a0 := ctx
						a1 = 1
						invoke _ld_vreg
						a2:32 = 1
					end
					mem32[stack + frame.rs1_v] = a2:32
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					a3:32 = 0
					if t0:32 == 0 then
						if t1:32 <u 12 then
							a3:32 = t1:32
							a3:32 += 4
						end
					end
					mem32[stack + frame.rs2_v] = a3:32 // rd
					t0:32 = mem32[stack + frame.op_v]
					match t0
						when shir.SH_OP_FADD then
							movi @a1:32, 0x5801
						when shir.SH_OP_FSUB then
							movi @a1:32, 0x5C01
						when shir.SH_OP_FMUL then
							movi @a1:32, 0x5901
						when shir.SH_OP_FMIN then
							movi @a1:32, 0x5D01
						when shir.SH_OP_FMAX then
							movi @a1:32, 0x5F01
						when shir.SH_OP_ADD_U32 then
							movi @a1:32, 0xFE11
						when shir.SH_OP_SUB_U32 then
							movi @a1:32, 0xFA11
						when shir.SH_OP_AND_U32 then
							movi @a1:32, 0xDB11
						when shir.SH_OP_OR_U32 then
							movi @a1:32, 0xEB11
						when shir.SH_OP_XOR_U32 then
							movi @a1:32, 0xEF11
						when shir.SH_OP_MUL_U32 then
							movi @a1:32, 0x4012
						when shir.SH_OP_MIN_U32 then
							movi @a1:32, 0x3B12
						when shir.SH_OP_MAX_U32 then
							movi @a1:32, 0x3F12
						when shir.SH_OP_MIN_S32 then
							movi @a1:32, 0x3912
						else
							movi @a1:32, 0x3D12
					end
					a2:32 = mem32[stack + frame.rs1_v]
					a2:32 <<= 8
					t0:32 = mem32[stack + frame.rs0_v]
					t0:32 <<= 4
					a2:32 |= t0:32
					t0:32 = mem32[stack + frame.rs2_v]
					a2:32 |= t0:32
					a0 := ctx
					invoke _emit_vex3_rrr
					t0:32 = mem32[stack + frame.rs2_v]
					if t0:32 == 0 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
					end
					goto .next_op

					// ---- Immediate Shifts & ALU ----
				when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 &= 31
					if t1:32 ~= 0 then
						t0:32 = mem32[stack + frame.op_v]
						if t0:32 == shir.SH_OP_SHL_U32_IMM then
							movi @a1:32, 0xF072FDC5
						elseif t0:32 == shir.SH_OP_SHR_U32_IMM then
							movi @a1:32, 0xD072FDC5
						else
							movi @a1:32, 0xE072FDC5
						end
						a0 := ctx
						invoke _ed
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 31
						invoke _eb
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM, shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM then
					a2:32 = mem32[stack + frame.s0_v]
					if a2:32 <u 12 then
						a2:32 += 4
					else
						a0 := ctx
						a1 = 0
						invoke _ld_vreg
						a2:32 = 0
					end
					mem32[stack + frame.rs0_v] = a2:32
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.imm_v]
					invoke _dup_imm
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					a3:32 = 0
					if t0:32 == 0 then
						if t1:32 <u 12 then
							a3:32 = t1:32
							a3:32 += 4
						end
					end
					mem32[stack + frame.rs2_v] = a3:32 // rd
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_FRSUB_IMM then
						// vsubps ymm{rd}, ymm1, ymm{rs0}
						a2:32 = mem32[stack + frame.rs0_v]
						a2:32 <<= 8
						a2:32 |= 0x10 // s0 = ymm1
						t1:32 = mem32[stack + frame.rs2_v]
						a2:32 |= t1:32
						a0 := ctx
						movi @a1:32, 0x5C01
						invoke _emit_vex3_rrr
					else
						match t0
							when shir.SH_OP_ADD_U32_IMM then
								movi @a1:32, 0xFE11
							when shir.SH_OP_AND_U32_IMM then
								movi @a1:32, 0xDB11
							when shir.SH_OP_OR_U32_IMM then
								movi @a1:32, 0xEB11
							when shir.SH_OP_FADD_IMM then
								movi @a1:32, 0x5801
							when shir.SH_OP_FSUB_IMM then
								movi @a1:32, 0x5C01
							when shir.SH_OP_FMUL_IMM then
								movi @a1:32, 0x5901
							when shir.SH_OP_FMIN_IMM then
								movi @a1:32, 0x5D01
							else
								movi @a1:32, 0x5F01
						end
						a2:32 = 0x100 // s1 = ymm1
						t1:32 = mem32[stack + frame.rs0_v]
						t1:32 <<= 4
						a2:32 |= t1:32
						t1:32 = mem32[stack + frame.rs2_v]
						a2:32 |= t1:32
						a0 := ctx
						invoke _emit_vex3_rrr
					end
					t0:32 = mem32[stack + frame.rs2_v]
					if t0:32 == 0 then
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
					end
					goto .next_op

					// ---- Native 8-Wide FMA3 (direct 1-insn vfmadd231ps/vfmadd213ps when promoted!) ----
				when shir.SH_OP_FMA, shir.SH_OP_FNMA then
					a2:32 = mem32[stack + frame.s0_v]
					if a2:32 <u 12 then
						a2:32 += 4
					else
						a0 := ctx
						a1 = 0
						invoke _ld_vreg
						a2:32 = 0
					end
					mem32[stack + frame.rs0_v] = a2:32
					a2:32 = mem32[stack + frame.s1_v]
					if a2:32 <u 12 then
						a2:32 += 4
					else
						a0 := ctx
						a1 = 1
						invoke _ld_vreg
						a2:32 = 1
					end
					mem32[stack + frame.rs1_v] = a2:32
					a2:32 = mem32[stack + frame.imm_v]
					a2:32 &= 0xFF
					if a2:32 <u 12 then
						a2:32 += 4
					else
						a0 := ctx
						a1 = 2
						invoke _ld_vreg
						a2:32 = 2
					end
					mem32[stack + frame.rs2_v] = a2:32
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t1:32 = mem32[stack + frame.dst_v]
					if t0:32 == 0 then
						if t1:32 <u 12 then
							t1:32 += 4 // rd
							mem32[stack + frame.tmp_v] = t1:32
							t0:32 = mem32[stack + frame.rs2_v]
							if t1:32 == t0:32 then
								// rd == rs2: 1-insn vfmadd231ps / vfnmadd231ps rd, rs0, rs1
								t0:32 = mem32[stack + frame.op_v]
								if t0:32 == shir.SH_OP_FMA then
									movi @a1:32, 0xB812
								else
									movi @a1:32, 0xBC12
								end
								a2:32 = mem32[stack + frame.rs1_v]
								a2:32 <<= 8
								t0:32 = mem32[stack + frame.rs0_v]
								t0:32 <<= 4
								a2:32 |= t0:32
								t0:32 = mem32[stack + frame.tmp_v]
								a2:32 |= t0:32
								a0 := ctx
								invoke _emit_vex3_rrr
								goto .next_op
							end
							t0:32 = mem32[stack + frame.rs0_v]
							if t1:32 == t0:32 then
								// rd == rs0: 1-insn vfmadd213ps / vfnmadd213ps rd, rs1, rs2
								t0:32 = mem32[stack + frame.op_v]
								if t0:32 == shir.SH_OP_FMA then
									movi @a1:32, 0xA812
								else
									movi @a1:32, 0xAC12
								end
								a2:32 = mem32[stack + frame.rs2_v]
								a2:32 <<= 8
								t0:32 = mem32[stack + frame.rs1_v]
								t0:32 <<= 4
								a2:32 |= t0:32
								t0:32 = mem32[stack + frame.tmp_v]
								a2:32 |= t0:32
								a0 := ctx
								invoke _emit_vex3_rrr
								goto .next_op
							end
							t0:32 = mem32[stack + frame.rs1_v]
							if t1:32 == t0:32 then
								// rd == rs1: 1-insn vfmadd213ps / vfnmadd213ps rd, rs0, rs2
								t0:32 = mem32[stack + frame.op_v]
								if t0:32 == shir.SH_OP_FMA then
									movi @a1:32, 0xA812
								else
									movi @a1:32, 0xAC12
								end
								a2:32 = mem32[stack + frame.rs2_v]
								a2:32 <<= 8
								t0:32 = mem32[stack + frame.rs0_v]
								t0:32 <<= 4
								a2:32 |= t0:32
								t0:32 = mem32[stack + frame.tmp_v]
								a2:32 |= t0:32
								a0 := ctx
								invoke _emit_vex3_rrr
								goto .next_op
							end
							// Distinct rd: vmovaps ymm{rd}, ymm{rs0}; vfmadd213ps ymm{rd}, ymm{rs1}, ymm{rs2}
							a2:32 = mem32[stack + frame.rs0_v]
							a2:32 <<= 8
							a2:32 |= t1:32
							a0 := ctx
							movi @a1:32, 0x2801
							invoke _emit_vex3_rrr
							t0:32 = mem32[stack + frame.op_v]
							if t0:32 == shir.SH_OP_FMA then
								movi @a1:32, 0xA812
							else
								movi @a1:32, 0xAC12
							end
							a2:32 = mem32[stack + frame.rs2_v]
							a2:32 <<= 8
							t0:32 = mem32[stack + frame.rs1_v]
							t0:32 <<= 4
							a2:32 |= t0:32
							t0:32 = mem32[stack + frame.tmp_v]
							a2:32 |= t0:32
							a0 := ctx
							invoke _emit_vex3_rrr
							goto .next_op
						end
					end
					// Predicated or dst >= 12: compute in ymm0, then _st_vreg
					t0:32 = mem32[stack + frame.rs0_v]
					if t0:32 ~= 0 then
						a2:32 = t0:32
						a2:32 <<= 8
						a0 := ctx
						movi @a1:32, 0x2801 // vmovaps ymm0, ymm{rs0}
						invoke _emit_vex3_rrr
					end
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_FMA then
						movi @a1:32, 0xA812
					else
						movi @a1:32, 0xAC12
					end
					a2:32 = mem32[stack + frame.rs2_v]
					a2:32 <<= 8
					t0:32 = mem32[stack + frame.rs1_v]
					t0:32 <<= 4
					a2:32 |= t0:32
					a0 := ctx
					invoke _emit_vex3_rrr
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FMAMK then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.imm_v]
					invoke _dup_imm
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xA875E2C4
					invoke _ed
					a0 := ctx
					a1 = 0xC2
					invoke _eb
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FMAAK then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.imm_v]
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xA875E2C4
					invoke _ed
					a0 := ctx
					a1 = 0xC2
					invoke _eb
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- Unary Float / SFU / 1-Insn vroundps Floor / Conversions ----
				when shir.SH_OP_FNEG then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x80000000
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC1EFFDC5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FABS then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x7FFFFFFF
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC1DBFDC5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FSQRT then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xC051FCC5 // vsqrtps ymm0, ymm0
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FRCP then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC05EF4C5 // vdivps ymm0, ymm1, ymm0
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FRSQ then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xC051FCC5
					invoke _ed
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC05EF4C5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FFLOOR then
					// 1-instruction 8-wide vroundps ymm0, ymm0, 1!
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0x087DE3C4
					invoke _ed
					a0 := ctx
					a1 = 0xC0
					a2 = 0x01
					invoke _eb2
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FFRACT then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					// vroundps ymm1, ymm0, 1; vsubps ymm0, ymm0, ymm1
					a0 := ctx
					movi @a1:32, 0x087DE3C4
					invoke _ed
					a0 := ctx
					a1 = 0xC8
					a2 = 0x01
					invoke _eb2
					a0 := ctx
					movi @a1:32, 0xC15CFCC5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FSAT then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xC957F4C5 // vxorps ymm1, ymm1, ymm1
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC15FFCC5 // vmaxps ymm0, ymm0, ymm1
					invoke _ed
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC15DFCC5 // vminps ymm0, ymm0, ymm1
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_S32_TO_F32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xC05BFCC5 // vcvtdq2ps ymm0, ymm0
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_U32_TO_F32 then
					// Exact IEEE-754 u32->f32 across 0..0xFFFFFFFF:
					// hi16 = u >> 16, lo16 = u & 0xFFFF -> f32(hi16) * 65536.0 + f32(lo16)
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x0000FFFF
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC9DBFDC5 // vpand ymm1, ymm0, ymm1
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD072FDC5 // vpsrld ymm0, ymm0, 16
					invoke _ed
					a0 := ctx
					a1 = 16
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xC05BFCC5 // vcvtdq2ps ymm0, ymm0
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC95BFCC5 // vcvtdq2ps ymm1, ymm1
					invoke _ed
					a0 := ctx
					a1 = 2
					movi @a2:32, 0x47800000 // 65536.0f
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC259FCC5 // vmulps ymm0, ymm0, ymm2
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC158FCC5 // vaddps ymm0, ymm0, ymm1
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_F32_TO_S32, shir.SH_OP_F32_TO_U32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xC05BFEC5 // vcvttps2dq ymm0, ymm0
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- Transcendentals via 0.5-ULP CpuShaderHelpers ----
				when shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_FSIN_TURN then
						a0 := ctx
						a1 = 1
						movi @a2:32, 0x40C90FDB
						invoke _dup_imm
						a0 := ctx
						movi @a1:32, 0xC159FCC5
						invoke _ed
						a1 = cabi.CpuShaderHelpers.fn_sin_f32
					elseif t0:32 == shir.SH_OP_FCOS_TURN then
						a0 := ctx
						a1 = 1
						movi @a2:32, 0x40C90FDB
						invoke _dup_imm
						a0 := ctx
						movi @a1:32, 0xC159FCC5
						invoke _ed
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
					invoke _helper1_ymm0
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- Dual-2x2-Quad Derivatives (8 pixels in 3 AVX2 instructions!) ----
				when shir.SH_OP_DDX then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					// vshufps ymm1, ymm0, ymm0, 0xA0; vshufps ymm0, ymm0, ymm0, 0xF5; vsubps ymm0, ymm0, ymm1
					a0 := ctx
					movi @a1:32, 0xC8C6FCC5
					invoke _ed
					a0 := ctx
					a1 = 0xA0
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xC0C6FCC5
					invoke _ed
					a0 := ctx
					a1 = 0xF5
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xC15CFCC5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_DDY then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xC8C6FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x44
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xC0C6FCC5
					invoke _ed
					a0 := ctx
					a1 = 0xEE
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xC15CFCC5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- CMP & 1-Instruction vblendvps SELECT ----
				when shir.SH_OP_CMP then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					invoke _cmp_ymm0
					a0 := ctx
					movi @a1:32, 0xD072FDC5 // vpsrld ymm0, ymm0, 31
					invoke _ed
					a0 := ctx
					a1 = 31
					invoke _eb
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_SELECT then
					// Never clobber ymm3 (exec mask)! Compute (s0 == 0) mask in ymm0 using ymm1, then load s1/imm.
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					// vpxor ymm1, ymm1, ymm1 (C5 F5 EF C9); vpcmpeqd ymm0, ymm0, ymm1 (C5 FD 76 C1)
					a0 := ctx
					movi @a1:32, 0xC9EFF5C5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC176FDC5
					invoke _ed
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.imm_v]
					a2:32 &= 0xFF
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0x4A75E3C4 // vblendvps ymm0, ymm1, ymm2, ymm0 (vvvv=1->0x75, modrm=C2, imm=00)
					invoke _ed
					a0 := ctx
					a1 = 0xC2
					a2 = 0x00
					invoke _eb2
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- Bitfield & UNORM4x8 ----
				when shir.SH_OP_BFE_U32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 &= 31
					if t0:32 ~= 0 then
						a0 := ctx
						movi @a1:32, 0xD072FDC5
						invoke _ed
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 31
						invoke _eb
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
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC1DBFDC5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_UNPACK_UNORM4X8_F32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 &= 3
					t0:32 <<= 3
					if t0:32 ~= 0 then
						a0 := ctx
						movi @a1:32, 0xD072FDC5
						invoke _ed
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 3
						a1:32 <<= 3
						invoke _eb
					end
					a0 := ctx
					a1 = 1
					a2 = 0xFF
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC1DBFDC5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC05BFCC5
					invoke _ed
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3B808081
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC159FCC5
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_PACK_UNORM4X8_F32 then
					a0 := ctx
					movi @a1:32, 0xD257ECC5 // vxorps ymm2, ymm2, ymm2
					invoke _ed
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.pk4_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						a1 = 2
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
						goto .next_op
					end
					a2:32 = mem32[stack + frame.s0_v]
					a2:32 += t0:32
					a0 := ctx
					a1 = 0
					invoke _ld_vreg
					a0 := ctx
					movi @a1:32, 0xC957F4C5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC15FFCC5
					invoke _ed
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC15DFCC5
					invoke _ed
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x437F0000
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC159FCC5 // vmulps ymm0, ymm0, ymm1 (255*x)
					invoke _ed
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F000000
					invoke _dup_imm
					a0 := ctx
					movi @a1:32, 0xC158FCC5 // vaddps ymm0, ymm0, ymm1 (+ 0.5, never touches ymm3!)
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC05BFEC5
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					if t0:32 ~= 0 then
						a0 := ctx
						movi @a1:32, 0xF072FDC5
						invoke _ed
						a0 := ctx
						a1:32 = mem32[stack + frame.lane]
						a1:32 <<= 3
						invoke _eb
					end
					a0 := ctx
					movi @a1:32, 0xD0EBEDC5 // vpor ymm2, ymm2, ymm0
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .pk4_lp

					// ---- 8-Lane Storage Buffer Load/Store & Shared LDS ----
				when shir.SH_OP_LOAD_U32 then
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					invoke _spill_one
					a0 := ctx
					movi @a1:32, 0x20438B4C
					invoke _ed
					a0 := ctx
					a1 = 0x4D
					a2 = 0x8B
					a3 = 0x40
					invoke _eb3
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 7
					t0:32 <<= 3
					a0 := ctx
					a1:32 = t0:32
					invoke _eb
					a0 := ctx
					movi @a1:32, 0x284B8B4C
					invoke _ed
					a0 := ctx
					a1 = 0x4D
					a2 = 0x8B
					a3 = 0x49
					invoke _eb3
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 7
					t0:32 <<= 3
					a0 := ctx
					a1:32 = t0:32
					invoke _eb
					// Zero [rsp+64..95]
					a0 := ctx
					movi @a1:32, 0xC057FCC5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x4411FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = AVX_OFF_SCR
					invoke _eb2
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.ld_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 8 then
						a0 := ctx
						movi @a1:32, 0x4410FCC5
						invoke _ed
						a0 := ctx
						a1 = 0x24
						a2 = AVX_OFF_SCR
						invoke _eb2
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
						goto .next_op
					end
					a0 := ctx
					a1 = 0x41
					a2 = 0xF7
					a3 = 0xC5
					invoke _eb3
					t0:32 = mem32[stack + frame.lane]
					a1 = 1
					while t0:32 >u 0 do
						a1 <<= 1
						t0:32 -= 1
					end
					a0 := ctx
					invoke _ed
					a0 := ctx
					a1 = 0x74
					a2 = 28
					invoke _eb2
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					a1 = 0x83
					a2 = 0xE0
					a3 = 0xFC
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x04508D48
					invoke _ed
					a0 := ctx
					a1 = 0x4C
					a2 = 0x39
					a3 = 0xCA
					invoke _eb3
					a0 := ctx
					a1 = 0x77
					a2 = 8
					invoke _eb2
					a0 := ctx
					movi @a1:32, 0x00048B41
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					t0:32 <<= 2
					t0:32 += AVX_OFF_SCR
					t0:32 <<= 24
					movi @a1:32, 0x00244489
					a1:32 |= t0:32
					a0 := ctx
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .ld_lp

				when shir.SH_OP_STORE_U32 then
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					invoke _spill_one
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					invoke _spill_one
					a0 := ctx
					movi @a1:32, 0x20438B4C
					invoke _ed
					a0 := ctx
					a1 = 0x4D
					a2 = 0x8B
					a3 = 0x40
					invoke _eb3
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 &= 7
					t0:32 <<= 3
					a0 := ctx
					a1:32 = t0:32
					invoke _eb
					a0 := ctx
					movi @a1:32, 0x284B8B4C
					invoke _ed
					a0 := ctx
					a1 = 0x4D
					a2 = 0x8B
					a3 = 0x49
					invoke _eb3
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 &= 7
					t0:32 <<= 3
					a0 := ctx
					a1:32 = t0:32
					invoke _eb
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.st_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 8 then
						goto .next_op
					end
					a0 := ctx
					a1 = 0x41
					a2 = 0xF7
					a3 = 0xC5
					invoke _eb3
					t0:32 = mem32[stack + frame.lane]
					a1 = 1
					while t0:32 >u 0 do
						a1 <<= 1
						t0:32 -= 1
					end
					a0 := ctx
					invoke _ed
					a0 := ctx
					a1 = 0x74
					a2 = 32
					invoke _eb2
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					a1 = 0x83
					a2 = 0xE0
					a3 = 0xFC
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x04508D48
					invoke _ed
					a0 := ctx
					a1 = 0x4C
					a2 = 0x39
					a3 = 0xCA
					invoke _eb3
					a0 := ctx
					a1 = 0x77
					a2 = 12
					invoke _eb2
					a0 := ctx
					movi @a1:32, 0x24948B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x00148941
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .st_lp

					// ---- Structured Control Flow (8-Wide vmovmskps + jz Fast Skip!) ----
				when shir.SH_OP_IF then
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					if t0:32 >=u CF_MAX then
						r0 = -1
						goto .done
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					invoke _cmp_ymm0
					// vmovmskps eax, ymm0 (C5 FC 50 C0)
					a0 := ctx
					movi @a1:32, 0xC050FCC5
					invoke _ed
					// mov rdx, [rsp+AVX_OFF_CFSP] (disp32)
					a0 := ctx
					movi @a1:32, 0x24948B48
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					a1 = 0x4C
					a2 = 0x89
					a3 = 0x2A
					invoke _eb3
					a0 := ctx
					a1 = 0x4C
					a2 = 0x21
					a3 = 0xE8
					invoke _eb3
					a0 := ctx
					a1 = 0x49
					a2 = 0x31
					a3 = 0xC5
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x086A894C
					invoke _ed
					a0 := ctx
					a1 = 0x49
					a2 = 0x89
					a3 = 0xC5
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x10C28348
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24948948
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					invoke _sync_ymm3
					a0 := ctx
					a1 = 0x45
					a2 = 0x85
					a3 = 0xED
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 0
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + AvxCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					t0:32 += 1
					mem32[ctx + AvxCtx.cf_sp] = t0:32
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t0:32 += 1
					mem32[ctx + AvxCtx.cf_depth] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					goto .next_op

				when shir.SH_OP_ELSE then
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + AvxCtx.pos]
					a0 := ctx
					invoke _patch_rel32
					a0 := ctx
					movi @a1:32, 0x24948B48
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xF86A8B4C
					invoke _ed
					a0 := ctx
					invoke _sync_ymm3
					a0 := ctx
					a1 = 0x45
					a2 = 0x85
					a3 = 0xED
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 1
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + AvxCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					a0 := ctx
					a1 = 0
					invoke _ed
					goto .next_op

				when shir.SH_OP_ENDIF then
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					mem32[ctx + AvxCtx.cf_sp] = t0:32
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + AvxCtx.pos]
					a0 := ctx
					invoke _patch_rel32
					a0 := ctx
					movi @a1:32, 0x24948B48
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x10EA8348
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24948948
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					a1 = 0x4C
					a2 = 0x8B
					a3 = 0x2A
					invoke _eb3
					a0 := ctx
					a1 = 0x4D
					a2 = 0x21
					a3 = 0xF5
					invoke _eb3
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[ctx + AvxCtx.cf_depth] = t0:32
					end
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_ymm3
					end
					goto .next_op

				when shir.SH_OP_WHILE_BEGIN then
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					if t0:32 >=u CF_MAX then
						r0 = -1
						goto .done
					end
					a0 := ctx
					movi @a1:32, 0x24948B48
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					a1 = 0x4C
					a2 = 0x89
					a3 = 0x2A
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x10C28348
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24948948
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 2
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + AvxCtx.pos]
					mem32[a0 + CfSlot.hdr_off] = t1:32
					t0:32 += 1
					mem32[ctx + AvxCtx.cf_sp] = t0:32
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					t0:32 += 1
					mem32[ctx + AvxCtx.cf_depth] = t0:32
					a0 := ctx
					invoke _sync_ymm3
					goto .next_op

				when shir.SH_OP_WHILE_COND then
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					invoke _cmp_ymm0
					a0 := ctx
					movi @a1:32, 0xC050FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x49
					a2 = 0x21
					a3 = 0xC5
					invoke _eb3
					a0 := ctx
					invoke _sync_ymm3
					a0 := ctx
					a1 = 0x45
					a2 = 0x85
					a3 = 0xED
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					t1 = mem64[ctx + AvxCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					a0 := ctx
					a1 = 0
					invoke _ed
					goto .next_op

				when shir.SH_OP_WHILE_END then
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					mem32[ctx + AvxCtx.cf_sp] = t0:32
					a0 := ctx
					a1 = 0xE9
					invoke _eb
					a0 := ctx
					a1 = 0
					invoke _ed
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					a2:32 = mem32[a0 + CfSlot.hdr_off]
					a1 = mem64[ctx + AvxCtx.pos]
					a1 -= 4
					a0 := ctx
					invoke _patch_rel32
					t0:32 = mem32[ctx + AvxCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + AvxCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + AvxCtx.pos]
					a0 := ctx
					invoke _patch_rel32
					a0 := ctx
					movi @a1:32, 0x24948B48
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x10EA8348
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24948948
					invoke _ed
					a0 := ctx
					a1 = AVX_OFF_CFSP
					invoke _ed
					a0 := ctx
					a1 = 0x4C
					a2 = 0x8B
					a3 = 0x2A
					invoke _eb3
					a0 := ctx
					a1 = 0x4D
					a2 = 0x21
					a3 = 0xF5
					invoke _eb3
					t0:32 = mem32[ctx + AvxCtx.cf_depth]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[ctx + AvxCtx.cf_depth] = t0:32
					end
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_ymm3
					end
					goto .next_op

				when shir.SH_OP_SAMPLE_TEX2D, shir.SH_OP_SAMPLE_BINDLESS_2D then
					// Track dst+3 in max_vreg (writes 4 channels dst..dst+3)
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 += 3
					t1:32 = mem32[ctx + AvxCtx.max_vreg]
					if t0:32 >u t1:32 then
						if t0:32 <u 128 then
							mem32[ctx + AvxCtx.max_vreg] = t0:32
						end
					end
					// Spill promoted ymm4..ymm15 before 8-lane sample2d helper calls, then vzeroupper ONCE!
					a0 := ctx
					invoke _spill_promoted
					a0 := ctx
					a1 = 0xC5
					a2 = 0xF8
					a3 = 0x77
					invoke _eb3
					// Precompute BOTH quads' UV derivatives BEFORE the 8-lane loop so dst aliasing s0/s1 cannot corrupt them!
					// Quad 0 (lanes 0..2) -> [rsp+72..84], Quad 1 (lanes 4..6) -> [rsp+104..116]
					// Q0 du_dx = s0[1] - s0[0] -> [rsp+72]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					a1:32 += 4
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 72
					invoke _eb2
					// Q0 dv_dx = s1[1] - s1[0] -> [rsp+76]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					a1:32 += 4
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 76
					invoke _eb2
					// Q0 du_dy = s0[2] - s0[0] -> [rsp+80]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					a1:32 += 8
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 80
					invoke _eb2
					// Q0 dv_dy = s1[2] - s1[0] -> [rsp+84]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					a1:32 += 8
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 84
					invoke _eb2
					// Q1 du_dx = s0[5] - s0[4] -> [rsp+104]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					a1:32 += 20
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					a1:32 += 16
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 104
					invoke _eb2
					// Q1 dv_dx = s1[5] - s1[4] -> [rsp+108]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					a1:32 += 20
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					a1:32 += 16
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 108
					invoke _eb2
					// Q1 du_dy = s0[6] - s0[4] -> [rsp+112]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					a1:32 += 24
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 5
					a1:32 += 16
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 112
					invoke _eb2
					// Q1 dv_dy = s1[6] - s1[4] -> [rsp+116]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					a1:32 += 24
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x5C0F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 5
					a1:32 += 16
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 116
					invoke _eb2

					// 8-lane masked call to [helpers + fn_sample2d_lod](rbx, slot, rsp+64, rsp+88)
					// Skip inactive lanes via `test r13d, (1 << lane)` so 4-wide FS waves only sample lanes 0..3!
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.smp_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 8 then
						// Reload promoted ymm4..ymm15 (including any RGBA outputs in v0..v11!)
						a0 := ctx
						invoke _reload_promoted
						t0:32 = mem32[ctx + AvxCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_ymm3
						end
						goto .next_op
					end
					// Before lane 4's active-mask guard, copy Quad 1 derivatives [rsp+104..119] -> [rsp+72..87]!
					if t0:32 == 4 then
						a0 := ctx
						movi @a1:32, 0x2444100F // movups xmm0, [rsp+104]
						invoke _ed
						a0 := ctx
						a1 = 104
						invoke _eb
						a0 := ctx
						movi @a1:32, 0x2444110F // movups [rsp+72], xmm0
						invoke _ed
						a0 := ctx
						a1 = 72
						invoke _eb
					end
					// test r13d, (1 << lane); jz +skip_len
					// (Emit unconditional lane test? Simpler: check `bt r13d, lane; jnc .skip`!)
					// Actually emit: `test r13d, imm32` (41 F7 C5 imm32) + `jz rel32` (0F 84 rel32) -> patch!
					a0 := ctx
					a1 = 0x41
					a2 = 0xF7
					a3 = 0xC5
					invoke _eb3
					t1:32 = 1
					a2:32 = mem32[stack + frame.lane]
					while a2:32 >u 0 do
						t1:32 <<= 1
						a2:32 -= 1
					end
					a0 := ctx
					a1:32 = t1:32
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0 = mem64[ctx + AvxCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32 // patch site
					a0 := ctx
					a1 = 0
					invoke _ed

					// Copy u -> [rsp+64], v -> [rsp+68]
					a0 := ctx
					movi @a1:32, 0x24848B41 // mov eax, [r12+disp32]
					invoke _ed
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x40244489 // mov [rsp+64], eax
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44244489 // mov [rsp+68], eax
					invoke _ed
					// Set args for SysV (rdi, esi, rdx, rcx) or Win64 (rcx, edx, r8, r9)
					t0:32 = mem32[ctx + AvxCtx.is_win64]
					if t0:32 ~= 0 then
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xD9
						invoke _eb3
						a0 := ctx
						a1 = 0xBA
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 15
						invoke _ed
						a0 := ctx
						movi @a1:32, 0x24448D4C // lea r8, [rsp+64]
						invoke _ed
						a0 := ctx
						a1 = 64
						invoke _eb
						a0 := ctx
						movi @a1:32, 0x244C8D4C // lea r9, [rsp+88]
						invoke _ed
						a0 := ctx
						a1 = 88
						invoke _eb
					else
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xDF
						invoke _eb3
						a0 := ctx
						a1 = 0xBE
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 15
						invoke _ed
						a0 := ctx
						movi @a1:32, 0x24548D48 // lea rdx, [rsp+64]
						invoke _ed
						a0 := ctx
						a1 = 64
						invoke _eb
						a0 := ctx
						movi @a1:32, 0x244C8D48 // lea rcx, [rsp+88]
						invoke _ed
						a0 := ctx
						a1 = 88
						invoke _eb
					end
					// mov rax, [rbx + 0x58] (helpers); call [rax + fn_sample2d_lod]
					a0 := ctx
					movi @a1:32, 0x58438B48
					invoke _ed
					a0 := ctx
					a1 = 0xFF
					a2 = 0x50
					a3 = cabi.CpuShaderHelpers.fn_sample2d_lod
					invoke _eb3
					// Scatter RGBA [rsp+88..100] into dst+0..3 at lane
					// Channel 0 (R)
					a0 := ctx
					movi @a1:32, 0x5824448B // mov eax, [rsp+88]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Channel 1 (G)
					a0 := ctx
					movi @a1:32, 0x5C24448B // mov eax, [rsp+92]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 += 1
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Channel 2 (B)
					a0 := ctx
					movi @a1:32, 0x6024448B // mov eax, [rsp+96]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 += 2
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Channel 3 (A)
					a0 := ctx
					movi @a1:32, 0x6424448B // mov eax, [rsp+100]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 += 3
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Patch jz rel32 to here!
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + AvxCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .smp_lp

				when shir.SH_OP_F16_LO_TO_F32, shir.SH_OP_F16_HI_TO_F32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_F16_HI_TO_F32 then
						a0 := ctx
						movi @a1:32, 0xD072FDC5
						invoke _ed
						a0 := ctx
						a1 = 16
						invoke _eb
					end
					a0 := ctx
					a1 = cabi.CpuShaderHelpers.fn_f16_to_f32
					invoke _helper1_ymm0
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_PACK_F16 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = cabi.CpuShaderHelpers.fn_f32_to_f16
					invoke _helper1_ymm0
					a0 := ctx
					movi @a1:32, 0x4411FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = AVX_OFF_SCR + 32
					invoke _eb2
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = cabi.CpuShaderHelpers.fn_f32_to_f16
					invoke _helper1_ymm0
					a0 := ctx
					movi @a1:32, 0xF072FDC5
					invoke _ed
					a0 := ctx
					a1 = 16
					invoke _eb
					a0 := ctx
					movi @a1:32, 0x4456FCC5
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = AVX_OFF_SCR + 32
					invoke _eb2
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_LOAD_BDA_U32, shir.SH_OP_STORE_BDA_U32 then
					a0 := ctx
					invoke _spill_promoted
					a0 := ctx
					a1 = 0xC5
					a2 = 0xF8
					a3 = 0x77
					invoke _eb3
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.bda_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 8 then
						a0 := ctx
						invoke _reload_promoted
						t0:32 = mem32[ctx + AvxCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_ymm3
						end
						goto .next_op
					end
					a0 := ctx
					a1 = 0x41
					a2 = 0xF7
					a3 = 0xC5
					invoke _eb3
					t1:32 = 1
					a2:32 = mem32[stack + frame.lane]
					while a2:32 >u 0 do
						t1:32 <<= 1
						a2:32 -= 1
					end
					a0 := ctx
					a1:32 = t1:32
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0 = mem64[ctx + AvxCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x20E0C148
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x248C8B41
					invoke _ed
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					a1 = 0x48
					a2 = 0x09
					a3 = 0xC8
					invoke _eb3
					t0:32 = mem32[stack + frame.imm_v]
					if t0:32 ~= 0 then
						a0 := ctx
						a1 = 0xB9
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						invoke _ed
						a0 := ctx
						a1 = 0x48
						a2 = 0x01
						a3 = 0xC8
						invoke _eb3
					end
					t0:32 = mem32[ctx + AvxCtx.is_win64]
					if t0:32 ~= 0 then
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xD9
						invoke _eb3
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xC2
						invoke _eb3
						t0:32 = mem32[stack + frame.op_v]
						if t0:32 == shir.SH_OP_STORE_BDA_U32 then
							a0 := ctx
							movi @a1:32, 0x24848B45
							invoke _ed
							t0:32 = mem32[stack + frame.dst_v]
							t0:32 <<= 5
							t1:32 = mem32[stack + frame.lane]
							t1:32 <<= 2
							t0:32 += t1:32
							a0 := ctx
							a1:32 = t0:32
							invoke _ed
						end
					else
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xDF
						invoke _eb3
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xC6
						invoke _eb3
						t0:32 = mem32[stack + frame.op_v]
						if t0:32 == shir.SH_OP_STORE_BDA_U32 then
							a0 := ctx
							movi @a1:32, 0x24948B41
							invoke _ed
							t0:32 = mem32[stack + frame.dst_v]
							t0:32 <<= 5
							t1:32 = mem32[stack + frame.lane]
							t1:32 <<= 2
							t0:32 += t1:32
							a0 := ctx
							a1:32 = t0:32
							invoke _ed
						end
					end
					a0 := ctx
					movi @a1:32, 0x58438B48
					invoke _ed
					a0 := ctx
					a1 = 0xFF
					a2 = 0x50
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_LOAD_BDA_U32 then
						a3 = cabi.CpuShaderHelpers.fn_bda_load
					else
						a3 = cabi.CpuShaderHelpers.fn_bda_store
					end
					invoke _eb3
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_LOAD_BDA_U32 then
						a0 := ctx
						movi @a1:32, 0x24848941
						invoke _ed
						t0:32 = mem32[stack + frame.dst_v]
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
					end
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + AvxCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .bda_lp

				when shir.SH_OP_IMAGE_STORE then
					// 8-lane masked call to [helpers + fn_image_store](rbx, imm32, x|(y<<32), rsp+AVX_OFF_SCR)
					a0 := ctx
					invoke _spill_promoted
					a0 := ctx
					a1 = 0xC5
					a2 = 0xF8
					a3 = 0x77
					invoke _eb3
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.imgst_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 8 then
						a0 := ctx
						invoke _reload_promoted
						t0:32 = mem32[ctx + AvxCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_ymm3
						end
						goto .next_op
					end
					// test r13d, (1 << lane); jz rel32
					a0 := ctx
					a1 = 0x41
					a2 = 0xF7
					a3 = 0xC5
					invoke _eb3
					t1:32 = 1
					a2:32 = mem32[stack + frame.lane]
					while a2:32 >u 0 do
						t1:32 <<= 1
						a2:32 -= 1
					end
					a0 := ctx
					a1:32 = t1:32
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0 = mem64[ctx + AvxCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					// Copy dst[lane] -> [rsp + AVX_OFF_SCR + 0]
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					a1 = 0x89
					a2 = 0x44
					a3 = 0x24
					invoke _eb3
					a0 := ctx
					a1 = AVX_OFF_SCR
					invoke _eb
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 >>= 8
					t0:32 &= 0xFF
					if t0:32 == 4 then
						// Copy dst+1[lane] -> [rsp + AVX_OFF_SCR + 4]
						a0 := ctx
						movi @a1:32, 0x24848B41
						invoke _ed
						t0:32 = mem32[stack + frame.dst_v]
						t0:32 += 1
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						a0 := ctx
						a1 = 0x89
						a2 = 0x44
						a3 = 0x24
						invoke _eb3
						a0 := ctx
						a1 = AVX_OFF_SCR + 4
						invoke _eb
						// Copy dst+2[lane] -> [rsp + AVX_OFF_SCR + 8]
						a0 := ctx
						movi @a1:32, 0x24848B41
						invoke _ed
						t0:32 = mem32[stack + frame.dst_v]
						t0:32 += 2
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						a0 := ctx
						a1 = 0x89
						a2 = 0x44
						a3 = 0x24
						invoke _eb3
						a0 := ctx
						a1 = AVX_OFF_SCR + 8
						invoke _eb
						// Copy dst+3[lane] -> [rsp + AVX_OFF_SCR + 12]
						a0 := ctx
						movi @a1:32, 0x24848B41
						invoke _ed
						t0:32 = mem32[stack + frame.dst_v]
						t0:32 += 3
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						a0 := ctx
						a1 = 0x89
						a2 = 0x44
						a3 = 0x24
						invoke _eb3
						a0 := ctx
						a1 = AVX_OFF_SCR + 12
						invoke _eb
					end
					// Pack rax = x | (y << 32): mov eax, [r12+s1]; shl rax, 32; mov ecx, [r12+s0]; or rax, rcx
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x20E0C148
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x248C8B41
					invoke _ed
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					a1 = 0x48
					a2 = 0x09
					a3 = 0xC8
					invoke _eb3
					// Set args for Win64 (rcx, edx, r8, r9) or SysV (rdi, esi, rdx, rcx)
					t0:32 = mem32[ctx + AvxCtx.is_win64]
					if t0:32 ~= 0 then
						// mov rcx, rbx
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xD9
						invoke _eb3
						// mov edx, imm32
						a0 := ctx
						a1 = 0xBA
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						invoke _ed
						// mov r8, rax
						a0 := ctx
						a1 = 0x49
						a2 = 0x89
						a3 = 0xC0
						invoke _eb3
						// lea r9, [rsp + AVX_OFF_SCR]
						a0 := ctx
						movi @a1:32, 0x244C8D4C
						invoke _ed
						a0 := ctx
						a1 = AVX_OFF_SCR
						invoke _eb
					else
						// mov rdi, rbx
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xDF
						invoke _eb3
						// mov esi, imm32
						a0 := ctx
						a1 = 0xBE
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						invoke _ed
						// mov rdx, rax
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xC2
						invoke _eb3
						// lea rcx, [rsp + AVX_OFF_SCR]
						a0 := ctx
						movi @a1:32, 0x244C8D48
						invoke _ed
						a0 := ctx
						a1 = AVX_OFF_SCR
						invoke _eb
					end
					// mov rax, [rbx + 0x58] (helpers); call [rax + fn_image_store]
					a0 := ctx
					movi @a1:32, 0x58438B48
					invoke _ed
					a0 := ctx
					a1 = 0xFF
					a2 = 0x50
					a3 = cabi.CpuShaderHelpers.fn_image_store
					invoke _eb3
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + AvxCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .imgst_lp

				when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_BINDLESS_U32 then
					// Spill promoted ymm4..ymm15 before 8-lane atomic_add helper calls, then vzeroupper ONCE!
					a0 := ctx
					invoke _spill_promoted
					a0 := ctx
					a1 = 0xC5
					a2 = 0xF8
					a3 = 0x77
					invoke _eb3
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.aa_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 8 then
						a0 := ctx
						invoke _reload_promoted
						t0:32 = mem32[ctx + AvxCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_ymm3
						end
						goto .next_op
					end
					// test r13d, (1 << lane); jz rel32
					a0 := ctx
					a1 = 0x41
					a2 = 0xF7
					a3 = 0xC5
					invoke _eb3
					t1:32 = 1
					a2:32 = mem32[stack + frame.lane]
					while a2:32 >u 0 do
						t1:32 <<= 1
						a2:32 -= 1
					end
					a0 := ctx
					a1:32 = t1:32
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0 = mem64[ctx + AvxCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					// Set args for Win64 (rcx, edx, r8d, r9d) or SysV (rdi, esi, edx, ecx)
					t0:32 = mem32[ctx + AvxCtx.is_win64]
					if t0:32 ~= 0 then
						// mov rcx, rbx
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xD9
						invoke _eb3
						// mov edx, slot
						a0 := ctx
						a1 = 0xBA
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 7
						invoke _ed
						// mov r8d, [r12 + s0_off]
						a0 := ctx
						movi @a1:32, 0x24848B45
						invoke _ed
						t0:32 = mem32[stack + frame.s0_v]
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						// mov r9d, [r12 + s1_off]
						a0 := ctx
						movi @a1:32, 0x248C8B45
						invoke _ed
						t0:32 = mem32[stack + frame.s1_v]
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
					else
						// mov rdi, rbx
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xDF
						invoke _eb3
						// mov esi, slot
						a0 := ctx
						a1 = 0xBE
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 7
						invoke _ed
						// mov edx, [r12 + s0_off]
						a0 := ctx
						movi @a1:32, 0x24948B41
						invoke _ed
						t0:32 = mem32[stack + frame.s0_v]
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						// mov ecx, [r12 + s1_off]
						a0 := ctx
						movi @a1:32, 0x248C8B41
						invoke _ed
						t0:32 = mem32[stack + frame.s1_v]
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
					end
					// mov rax, [rbx + 0x58] (helpers); call [rax + fn_atomic_add]
					a0 := ctx
					movi @a1:32, 0x58438B48
					invoke _ed
					a0 := ctx
					a1 = 0xFF
					a2 = 0x50
					a3 = cabi.CpuShaderHelpers.fn_atomic_add
					invoke _eb3
					// mov [r12 + dst_off], eax
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Patch jz rel32
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + AvxCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .aa_lp

				when shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_ATOMIC_CAS_BINDLESS then
					// Spill promoted ymm4..ymm15 before 8-lane atomic_cas helper calls, then vzeroupper ONCE!
					a0 := ctx
					invoke _spill_promoted
					a0 := ctx
					a1 = 0xC5
					a2 = 0xF8
					a3 = 0x77
					invoke _eb3
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.ac_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 8 then
						a0 := ctx
						invoke _reload_promoted
						t0:32 = mem32[ctx + AvxCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_ymm3
						end
						goto .next_op
					end
					// test r13d, (1 << lane); jz rel32
					a0 := ctx
					a1 = 0x41
					a2 = 0xF7
					a3 = 0xC5
					invoke _eb3
					t1:32 = 1
					a2:32 = mem32[stack + frame.lane]
					while a2:32 >u 0 do
						t1:32 <<= 1
						a2:32 -= 1
					end
					a0 := ctx
					a1:32 = t1:32
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0 = mem64[ctx + AvxCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					// cn_tmp[0] = expected (s1) -> [rsp+64], cn_tmp[1] = desired (imm & 0xFF) -> [rsp+68]
					a0 := ctx
					movi @a1:32, 0x24848B41 // mov eax, [r12 + s1_off]
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x40244489 // mov [rsp+64], eax
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848B41 // mov eax, [r12 + des_off]
					invoke _ed
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 &= 0xFF
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44244489 // mov [rsp+68], eax
					invoke _ed
					// Set args for Win64 (rcx, edx, r8d, r9) or SysV (rdi, esi, edx, rcx)
					t0:32 = mem32[ctx + AvxCtx.is_win64]
					if t0:32 ~= 0 then
						// mov rcx, rbx
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xD9
						invoke _eb3
						// mov edx, slot ((imm >> 8) & 7)
						a0 := ctx
						a1 = 0xBA
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 >>= 8
						a1:32 &= 7
						invoke _ed
						// mov r8d, [r12 + s0_off]
						a0 := ctx
						movi @a1:32, 0x24848B45
						invoke _ed
						t0:32 = mem32[stack + frame.s0_v]
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						// lea r9, [rsp+64]
						a0 := ctx
						movi @a1:32, 0x244C8D4C
						invoke _ed
						a0 := ctx
						a1 = AVX_OFF_SCR
						invoke _eb
					else
						// mov rdi, rbx
						a0 := ctx
						a1 = 0x48
						a2 = 0x89
						a3 = 0xDF
						invoke _eb3
						// mov esi, slot ((imm >> 8) & 7)
						a0 := ctx
						a1 = 0xBE
						invoke _eb
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 >>= 8
						a1:32 &= 7
						invoke _ed
						// mov edx, [r12 + s0_off]
						a0 := ctx
						movi @a1:32, 0x24948B41
						invoke _ed
						t0:32 = mem32[stack + frame.s0_v]
						t0:32 <<= 5
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						// lea rcx, [rsp+64]
						a0 := ctx
						movi @a1:32, 0x244C8D48
						invoke _ed
						a0 := ctx
						a1 = AVX_OFF_SCR
						invoke _eb
					end
					// mov rax, [rbx + 0x58] (helpers); call [rax + fn_atomic_cas]
					a0 := ctx
					movi @a1:32, 0x58438B48
					invoke _ed
					a0 := ctx
					a1 = 0xFF
					a2 = 0x50
					a3 = cabi.CpuShaderHelpers.fn_atomic_cas
					invoke _eb3
					// mov [r12 + dst_off], eax
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 5
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Patch jz rel32
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + AvxCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .ac_lp

				else
					r0 = -1
					goto .done
			end

			.next_op:
			idx += 1
			goto .op_lp

			// ---- Emit x86-64 AVX2 Epilogue (flush promoted v0..v11, Win64 xmm6..15 restore, vzeroupper!) ----
			.epilogue:
			t0:32 = mem32[ctx + AvxCtx.cf_sp]
			if t0:32 ~= 0 then
				r0 = -1
				goto .done
			end
			// Flush promoted v0 .. min(max_vreg, 11) from ymm4..ymm{4+k} to [r12 + k*32]
			t1:32 = mem32[ctx + AvxCtx.max_vreg]
			t1:32 += 1
			if t1:32 >u 12 then
				t1:32 = 12
			end
			mem32[stack + frame.tmp_v] = t1:32
			t0:32 = 0
			mem32[stack + frame.lane] = t0:32
			.ep_fl:
			t0:32 = mem32[stack + frame.lane]
			t1:32 = mem32[stack + frame.tmp_v]
			if t0:32 >=u t1:32 then
				goto .ep_fl_done
			end
			a0 := ctx
			a1:32 = t0:32
			invoke _spill_one
			t0:32 = mem32[stack + frame.lane]
			t0:32 += 1
			mem32[stack + frame.lane] = t0:32
			goto .ep_fl
			.ep_fl_done:
			// Restore ONLY live Win64 callee-saved xmm6..xmm{min(15, 4 + max_vreg)} BEFORE vzeroupper
			t0:32 = mem32[ctx + AvxCtx.is_win64]
			if t0:32 ~= 0 then
				t1:32 = mem32[ctx + AvxCtx.max_vreg]
				t1:32 += 5
				if t1:32 >u 16 then
					t1:32 = 16
				end
				if t1:32 >u 6 then
					t1:32 -= 6
				else
					t1:32 = 0
				end
				mem32[stack + frame.tmp_v] = t1:32
				t0:32 = 0
				mem32[stack + frame.lane] = t0:32
				.w64_rs:
				t0:32 = mem32[stack + frame.lane]
				t1:32 = mem32[stack + frame.tmp_v]
				if t0:32 >=u t1:32 then
					goto .w64_rs_done
				end
				t1:32 = t0:32
				t1:32 += 6
				a0 := ctx
				if t1:32 <u 8 then
					movi @a1:32, 0x1078E1C4
				else
					movi @a1:32, 0x107861C4
				end
				invoke _ed
				t0:32 = mem32[stack + frame.lane]
				t1:32 = t0:32
				t1:32 += 6
				t1:32 &= 7
				t1:32 <<= 3
				t1:32 += 0x84
				a0 := ctx
				a1:32 = t1:32
				a2 = 0x24
				invoke _eb2
				t0:32 = mem32[stack + frame.lane]
				t0:32 <<= 4
				t0:32 += AVX_OFF_XMM
				a0 := ctx
				a1:32 = t0:32
				invoke _ed
				t0:32 = mem32[stack + frame.lane]
				t0:32 += 1
				mem32[stack + frame.lane] = t0:32
				goto .w64_rs
				.w64_rs_done:
			end
			// vzeroupper (C5 F8 77)
			a0 := ctx
			a1 = 0xC5
			a2 = 0xF8
			a3 = 0x77
			invoke _eb3
			// mov [rbx + CpuWaveCtx.alive_mask], r14
			a0 := ctx
			movi @a1:32, 0x1073894C
			invoke _ed
			a0 := ctx
			a1 = 0x48
			a2 = 0x81
			a3 = 0xC4
			invoke _eb3
			a0 := ctx
			a1 = AVX_FRAME_SZ
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x5D415E41
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x5B5D5C41
			invoke _ed
			a0 := ctx
			a1 = 0xC3
			invoke _eb

			t0:32 = mem32[ctx + AvxCtx.ovf]
			if t0:32 ~= 0 then
				r0 = -1
				goto .done
			end
			t0 = mem64[stack + frame.art]
			if t0 ~= 0 then
				t1 = mem64[ctx + AvxCtx.pos]
				mem64[t0 + shir.ShaderArtifact.code_bytes] = t1
				mem32[t0 + shir.ShaderArtifact.instr_units] = t1:32
				t1:32 = mem32[ctx + AvxCtx.max_vreg]
				t1:32 += 1
				mem32[t0 + shir.ShaderArtifact.full_regs] = t1:32
				t1:32 = cabi.CPU_ISA_AVX2
				mem32[t0 + shir.ShaderArtifact.flags] = t1:32
			end
			r0 = 0

			.done:
		end
		ret
	end

end
