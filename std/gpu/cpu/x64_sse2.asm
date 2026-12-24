// std/gpu/cpu/x64_sse2.asm — Layer 1: Native x86-64 SSE2 4-Wide AOT CPU SIMD Shader Lowerer
// Lowers portable ShaderIr (all 92 opcodes 0..91: CS/VS/FS, 2x2 quad ddx/ddy, structured CF,
// bilinear sample2d, LDS, atomics, FP16, UNORM4x8, BDA, discard) into standalone PIC x86-64
// SSE2 machine code (`fn(ctx: *CpuWaveCtx)` in rdi on SysV/Darwin or rcx on Win64).
// Zero W^X, zero relocations, 100% pin-safe (NEVER touches r15!), host-portable across all 6 ABIs.

module_version 1, 0, 0

import "../shader_ir.asm" as shir
import "abi.asm" as cabi

CF_MAX = 32

// Emitted x86-64 stack frame (5 pushes = 40B -> rsp%16==0, sub rsp, 656 keeps rsp%16==0 for SSE2 aligned loads & calls!):
//   [rsp +   0.. 31]: Win64 shadow space (32 bytes, harmless on SysV)
//   [rsp +  32.. 47]: lane bitmask {1, 2, 4, 8} (16 bytes, 16-byte aligned!)
//   [rsp +  48.. 95]: scratch area (uv_tmp/rgba_tmp/cn_tmp/lane_spill, 48 bytes)
//   [rsp +  96..103]: runtime cf_sp pointer (8 bytes)
//   [rsp + 112..623]: CF stack (32 levels x 16 bytes: [saved_mask, else_mask])
X64_FRAME_SZ   = 656
X64_OFF_BITS   = 32
X64_OFF_SCR    = 48
X64_OFF_CFSP   = 96
X64_OFF_CF     = 112

struct SseCtx, layout=c
	out_buf:    u64 // +0
	pos:        u64 // +8
	cap:        u64 // +16
	ovf:        u32 // +24
	cf_depth:   u32 // +28
	max_vreg:   u32 // +32
	is_win64:   u32 // +36
	cf_stk_ptr: u64 // +40
	cf_sp:      u32 // +48
	_pad0:      u32 // +52
end
assert SseCtx.SIZE == 56

struct CfSlot, layout=c
	kind:      u32
	patch_off: u32 // byte offset of rel32 inside jz / jmp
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

contract _eb4
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _ld_vreg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _st_vreg
	inputs    abi.arg0, abi.arg1, abi.arg2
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

contract _sync_xmm4
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract _cmp_xmm0
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 224
	stack_net 0
end

contract _helper1_xmm0
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 224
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

// _eb(ctx: arg0, byte: arg1)
align 4
_eb:
	do
		let ctx @ abi.arg0, b @ abi.arg1, pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + SseCtx.pos]
		cap = mem64[ctx + SseCtx.cap]
		if pos >=u cap then
			pos:32 = 1
			mem32[ctx + SseCtx.ovf] = pos:32
			ret
		end
		cap = mem64[ctx + SseCtx.out_buf]
		mem8[cap + pos] = b
		pos += 1
		mem64[ctx + SseCtx.pos] = pos
		ret
	end

// _ed(ctx: arg0, dword: arg1)
align 4
_ed:
	do
		let ctx @ abi.arg0, d @ abi.arg1, pos @ abi.t0, cap @ abi.t1
		pos = mem64[ctx + SseCtx.pos]
		cap = mem64[ctx + SseCtx.cap]
		pos += 4
		if pos >u cap then
			pos:32 = 1
			mem32[ctx + SseCtx.ovf] = pos:32
			ret
		end
		pos -= 4
		cap = mem64[ctx + SseCtx.out_buf]
		mem32[cap + pos] = d:32
		pos += 4
		mem64[ctx + SseCtx.pos] = pos
		ret
	end

// _eb2(ctx: arg0, c0: arg1, c1: arg2)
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

// _eb3(ctx: arg0, c0: arg1, c1: arg2, c2: arg3)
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

// _eb4(ctx: arg0, packed4: arg1) — emits 4 little-endian bytes from arg1 (same as _ed)
align 4
_eb4:
	do
		frame save abi.lr, align 16
			invoke _ed
		end
		ret
	end

// _ld_vreg(ctx: arg0, xmm: arg1 (0..7), vreg_idx: arg2) -> movups xmm{reg}, [r12 + vreg_idx*16]
// Encoding: 41 0F 10 (84 | (xmm<<3)) 24 <disp32>
align 4
_ld_vreg:
	do
		let ctx @ abi.s0, xmm @ abi.s1, off @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			xmm:32 = a1:32
			xmm:32 &= 7
			off:32 = a2:32
			off:32 <<= 4
			// Pack 41 0F 10 modrm
			t0:32 = xmm:32
			t0:32 <<= 3
			t0:32 += 0x84
			t0:32 <<= 24
			movi @a1:32, 0x00100F41
			a1:32 |= t0:32
			a0 := ctx
			invoke _ed
			a0 := ctx
			a1 = 0x24
			invoke _eb
			a0 := ctx
			a1:32 = off:32
			invoke _ed
		end
		ret
	end

// _st_vreg(ctx: arg0, xmm: arg1 (0..7), vreg_idx: arg2)
// Fast path (cf_depth == 0): movups [r12 + vreg_idx*16], xmm{reg}
// Predicated path (cf_depth > 0): xmm3 = old; xmm5 = xmm{reg} & xmm4; xmm3 = ~xmm4 & xmm3; xmm5 |= xmm3; store xmm5
align 4
_st_vreg:
	do
		let ctx @ abi.s0, xmm @ abi.s1, off @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			xmm:32 = a1:32
			xmm:32 &= 7
			off:32 = a2:32
			t0:32 = mem32[ctx + SseCtx.cf_depth]
			if t0:32 == 0 then
				off:32 <<= 4
				t0:32 = xmm:32
				t0:32 <<= 3
				t0:32 += 0x84
				t0:32 <<= 24
				movi @a1:32, 0x00110F41
				a1:32 |= t0:32
				a0 := ctx
				invoke _ed
				a0 := ctx
				a1 = 0x24
				invoke _eb
				a0 := ctx
				a1:32 = off:32
				invoke _ed
			else
				// xmm3 = old[vreg_idx]
				a0 := ctx
				a1 = 3
				a2:32 = off:32
				invoke _ld_vreg
				// movaps xmm5, xmm{xmm}: 0F 28 (E8 | xmm)
				a0 := ctx
				a1 = 0x0F
				invoke _eb
				a0 := ctx
				a1 = 0x28
				invoke _eb
				a0 := ctx
				a1:32 = 0xE8
				a1:32 |= xmm:32
				invoke _eb
				// andps xmm5, xmm4: 0F 54 EC
				a0 := ctx
				a1 = 0x0F
				invoke _eb
				a0 := ctx
				a1 = 0x54
				invoke _eb
				a0 := ctx
				a1 = 0xEC
				invoke _eb
				// movaps xmm2, xmm4: 0F 28 D4; andnps xmm2, xmm3: 0F 55 D3; orps xmm5, xmm2: 0F 56 EA
				a0 := ctx
				movi @a1:32, 0x0FD4280F
				invoke _ed
				a0 := ctx
				movi @a1:32, 0x560FD355
				invoke _ed
				a0 := ctx
				a1 = 0xEA
				invoke _eb
				// movups [r12 + off*16], xmm5
				off:32 <<= 4
				a0 := ctx
				movi @a1:32, 0xAC110F41 // 84 | (5<<3) = AC
				invoke _ed
				a0 := ctx
				a1 = 0x24
				invoke _eb
				a0 := ctx
				a1:32 = off:32
				invoke _ed
			end
		end
		ret
	end

// _dup_imm(ctx: arg0, xmm: arg1 (0..7), imm32: arg2)
// Emits: mov eax, imm32; movd xmm{r}, eax; shufps xmm{r}, xmm{r}, 0
align 4
_dup_imm:
	do
		let ctx @ abi.s0, xmm @ abi.s1, imm @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			xmm:32 = a1:32
			xmm:32 &= 7
			imm:32 = a2:32
			// B8 <imm32> (mov eax, imm32)
			a0 := ctx
			a1 = 0xB8
			invoke _eb
			a0 := ctx
			a1:32 = imm:32
			invoke _ed
			// 66 0F 6E (C0 | (xmm<<3)) (movd xmm, eax)
			t0:32 = xmm:32
			t0:32 <<= 3
			t0:32 |= 0xC0
			t0:32 <<= 24
			movi @a1:32, 0x006E0F66
			a1:32 |= t0:32
			a0 := ctx
			invoke _ed
			// 0F C6 (C0 | (xmm<<3) | xmm) 00 (shufps xmm, xmm, 0)
			t0:32 = xmm:32
			t0:32 <<= 3
			t0:32 |= xmm:32
			t0:32 |= 0xC0
			t0:32 <<= 16
			movi @a1:32, 0x0000C60F
			a1:32 |= t0:32
			a0 := ctx
			invoke _ed
		end
		ret
	end

// _sync_xmm4(ctx: arg0) -> expand 4-bit r13 (exec_mask) into 128-bit lane mask xmm4 (0xFFFFFFFF/0)
// movd xmm4, r13d; shufps xmm4, xmm4, 0; pand xmm4, [rsp+X64_OFF_BITS]; pcmpeqd xmm4, [rsp+X64_OFF_BITS]
align 4
_sync_xmm4:
	do
		let ctx @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, align 16
			ctx := a0
			// 66 41 0F 6E E5 (movd xmm4, r13d)
			movi @a1:32, 0x6E0F4166
			invoke _ed
			a0 := ctx
			a1 = 0xE5
			invoke _eb
			// 0F C6 E4 00 (shufps xmm4, xmm4, 0)
			a0 := ctx
			movi @a1:32, 0x00E4C60F
			invoke _ed
			// F3 0F 6F 6C 24 X64_OFF_BITS (movdqu xmm5, [rsp+32] — safe for ANY stack alignment!)
			a0 := ctx
			movi @a1:32, 0x6C6F0FF3
			invoke _ed
			a0 := ctx
			a1 = 0x24
			a2 = X64_OFF_BITS
			invoke _eb2
			// 66 0F DB E5 (pand xmm4, xmm5)
			a0 := ctx
			movi @a1:32, 0xE5DB0F66
			invoke _ed
			// 66 0F 76 E5 (pcmpeqd xmm4, xmm5)
			a0 := ctx
			movi @a1:32, 0xE5760F66
			invoke _ed
		end
		ret
	end

// _cmp_xmm0(ctx: arg0, cond_type: arg1) -> compares xmm0 vs xmm1, mask in xmm0 (0xFFFFFFFF / 0)
align 4
_cmp_xmm0:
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
					// cmpltps xmm0, xmm1: 0F C2 C1 01
					movi @a1:32, 0x01C1C20F
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_LE then
					movi @a1:32, 0x02C1C20F
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_GT then
					// cmpltps xmm1, xmm0 -> 0F C2 C8 01; movaps xmm0, xmm1
					movi @a1:32, 0x01C8C20F
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					invoke _eb
					a0 := ctx
					a1 = 0x28
					invoke _eb
					a0 := ctx
					a1 = 0xC1
					invoke _eb
				elseif cmp_k:32 == shir.SH_CMP_GE then
					movi @a1:32, 0x02C8C20F
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					invoke _eb
					a0 := ctx
					a1 = 0x28
					invoke _eb
					a0 := ctx
					a1 = 0xC1
					invoke _eb
				elseif cmp_k:32 == shir.SH_CMP_EQ then
					movi @a1:32, 0x00C1C20F
					invoke _ed
				else
					movi @a1:32, 0x04C1C20F
					invoke _ed
				end
			else
				// Integer (S32 or U32 — for U32 flip sign bit 0x80000000 on both xmm0 and xmm1 first!)
				if cty:32 == shir.SH_CMPTYPE_U32 then
					if cmp_k:32 ~= shir.SH_CMP_EQ then
						if cmp_k:32 ~= shir.SH_CMP_NE then
							a0 := ctx
							a1 = 2
							movi @a2:32, 0x80000000
							invoke _dup_imm
							// xorps xmm0, xmm2; xorps xmm1, xmm2
							a0 := ctx
							movi @a1:32, 0x0FC2570F
							invoke _ed
							a0 := ctx
							a1 = 0x57
							invoke _eb
							a0 := ctx
							a1 = 0xCA
							invoke _eb
						end
					end
				end
				if cmp_k:32 == shir.SH_CMP_EQ then
					// pcmpeqd xmm0, xmm1: 66 0F 76 C1
					a0 := ctx
					movi @a1:32, 0xC1760F66
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_NE then
					a0 := ctx
					movi @a1:32, 0xC1760F66
					invoke _ed
					// pcmpeqd xmm2, xmm2 (all-1s); pxor xmm0, xmm2
					a0 := ctx
					movi @a1:32, 0xD2760F66
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC2EF0F66
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_GT then
					// pcmpgtd xmm0, xmm1: 66 0F 66 C1
					a0 := ctx
					movi @a1:32, 0xC1660F66
					invoke _ed
				elseif cmp_k:32 == shir.SH_CMP_LT then
					// pcmpgtd xmm1, xmm0; movaps xmm0, xmm1
					a0 := ctx
					movi @a1:32, 0xC8660F66
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					invoke _eb
					a0 := ctx
					a1 = 0x28
					invoke _eb
					a0 := ctx
					a1 = 0xC1
					invoke _eb
				elseif cmp_k:32 == shir.SH_CMP_LE then
					// !(a > b): pcmpgtd xmm0, xmm1; xor all-1s
					a0 := ctx
					movi @a1:32, 0xC1660F66
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD2760F66
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC2EF0F66
					invoke _ed
				else
					// GE = !(b > a): pcmpgtd xmm1, xmm0; movaps xmm0, xmm1; xor all-1s
					a0 := ctx
					movi @a1:32, 0xC8660F66
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					invoke _eb
					a0 := ctx
					a1 = 0x28
					invoke _eb
					a0 := ctx
					a1 = 0xC1
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xD2760F66
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC2EF0F66
					invoke _ed
				end
			end
		end
		ret
	end

// _helper1_xmm0(ctx: arg0, helper_byte_off: arg1)
// Calls [rbp + helper_byte_off](lane_val) on all 4 lanes of xmm0 (edi on SysV, ecx on Win64)
align 4
_helper1_xmm0:
	do
		let ctx @ abi.s0, hoff @ abi.s1, lane @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			hoff:32 = a1:32
			// movups [rsp + X64_OFF_SCR], xmm0: 0F 11 44 24 30
			movi @a1:32, 0x2444110F
			invoke _ed
			a0 := ctx
			a1 = X64_OFF_SCR
			invoke _eb
			lane = 0
			while lane <u 4 do
				t0:32 = X64_OFF_SCR
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				t0:32 += lane:32
				// mov edi/ecx, dword [rsp + t0]
				a0:32 = mem32[ctx + SseCtx.is_win64]
				if a0:32 ~= 0 then
					// 8B 4C 24 <off> (mov ecx, [rsp+off])
					movi @a1:32, 0x00244C8B
				else
					// 8B 7C 24 <off> (mov edi, [rsp+off])
					movi @a1:32, 0x00247C8B
				end
				t0:32 <<= 24
				a1:32 |= t0:32
				a0 := ctx
				invoke _ed
				// call qword [rbp + hoff]: FF 55 <hoff>
				a0 := ctx
				a1 = 0xFF
				invoke _eb
				a0 := ctx
				a1 = 0x55
				invoke _eb
				a0 := ctx
				a1:32 = hoff:32
				invoke _eb
				// mov dword [rsp + t0], eax: 89 44 24 <off>
				t0:32 = X64_OFF_SCR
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
			// movups xmm0, [rsp + X64_OFF_SCR]: 0F 10 44 24 30
			a0 := ctx
			movi @a1:32, 0x2444100F
			invoke _ed
			a0 := ctx
			a1 = X64_OFF_SCR
			invoke _eb
			t0:32 = mem32[ctx + SseCtx.cf_depth]
			if t0:32 ~= 0 then
				a0 := ctx
				invoke _sync_xmm4
			end
		end
		ret
	end

// _patch_rel32(ctx: arg0, rel32_off: arg1, target_off: arg2)
align 4
_patch_rel32:
	do
		let ctx @ abi.arg0, off @ abi.arg1, tgt @ abi.arg2
		let d @ abi.t0, p @ abi.t1
		d = tgt
		d -= off
		d -= 4
		p = mem64[ctx + SseCtx.out_buf]
		mem32[p + off] = d:32
		ret
	end

align 4
lower:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ir @ abi.s0, ob @ abi.s1, oc @ abi.s2, oa @ abi.s3, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(args: u64[5]), align 16
			mem64[stack + frame.args + 0] = a0
			mem64[stack + frame.args + 8] = a1
			mem64[stack + frame.args + 16] = a2
			mem64[stack + frame.args + 24] = a3
			a0 = 0
			mem64[stack + frame.args + 32] = a0 // SysV / Darwin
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
			mem64[stack + frame.args + 32] = a0 // Win64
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(art: u64, sctx: SseCtx, op_v: u32, dst_v: u32, s0_v: u32, s1_v: u32, imm_v: u32, lane: u32, tmp_v: u32, cf_stk: CfSlot[CF_MAX]), align 16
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
			addr_stack @ctx, frame.sctx
			mem64[ctx + SseCtx.out_buf] = t0
			mem64[ctx + SseCtx.cap] = t1
			mem32[ctx + SseCtx.is_win64] = a2:32
			t0 = 0
			mem64[ctx + SseCtx.pos] = t0
			mem32[ctx + SseCtx.ovf] = t0:32
			mem32[ctx + SseCtx.cf_depth] = t0:32
			mem32[ctx + SseCtx.max_vreg] = t0:32
			mem32[ctx + SseCtx.cf_sp] = t0:32
			addr_stack @t0, frame.cf_stk
			mem64[ctx + SseCtx.cf_stk_ptr] = t0

			ops = mem64[ir + shir.ShaderIr.ops]
			cnt = mem64[ir + shir.ShaderIr.count]
			if ops == 0 then
				r0 = -1
				goto .done
			end

			// ---- Emit x86-64 Pin-Safe Prologue (NEVER touches r15!) ----
			// push rbx (53); push rbp (55); push r12 (41 54); push r13 (41 55); push r14 (41 56)
			a0 := ctx
			movi @a1:32, 0x54415553
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x56415541
			invoke _ed
			// sub rsp, X64_FRAME_SZ (48 81 EC <imm32>)
			a0 := ctx
			a1 = 0x48
			a2 = 0x81
			a3 = 0xEC
			invoke _eb3
			a0 := ctx
			a1 = X64_FRAME_SZ
			invoke _ed
			// mov rbx, rdi (48 89 FB) on SysV OR mov rbx, rcx (48 89 CB) on Win64
			t0:32 = mem32[ctx + SseCtx.is_win64]
			a0 := ctx
			a1 = 0x48
			a2 = 0x89
			if t0:32 ~= 0 then
				a3 = 0xCB
			else
				a3 = 0xFB
			end
			invoke _eb3
			// mov r12, [rbx + CpuWaveCtx.vregs] (4C 8B 23)
			a0 := ctx
			a1 = 0x4C
			a2 = 0x8B
			a3 = 0x23
			invoke _eb3
			// mov r13, [rbx + CpuWaveCtx.exec_mask] (4C 8B 6B 08)
			a0 := ctx
			movi @a1:32, 0x086B8B4C
			invoke _ed
			// mov r14, [rbx + CpuWaveCtx.alive_mask] (4C 8B 73 10)
			a0 := ctx
			movi @a1:32, 0x10738B4C
			invoke _ed
			// mov rbp, [rbx + CpuWaveCtx.helpers] (48 8B 6B 58)
			a0 := ctx
			movi @a1:32, 0x586B8B48
			invoke _ed
			// lea rax, [rsp + X64_OFF_CF]; mov [rsp + X64_OFF_CFSP], rax
			a0 := ctx
			movi @a1:32, 0x24448D48
			invoke _ed
			a0 := ctx
			a1 = X64_OFF_CF
			invoke _eb
			a0 := ctx
			movi @a1:32, 0x24448948
			invoke _ed
			a0 := ctx
			a1 = X64_OFF_CFSP
			invoke _eb
			// Initialize lane bitmask {1, 2, 4, 8} at [rsp + X64_OFF_BITS]
			// C7 44 24 <off> <imm32>
			a0 := ctx
			movi @a1:32, 0x202444C7 // off = 32
			invoke _ed
			a0 := ctx
			a1 = 1
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x242444C7 // off = 36
			invoke _ed
			a0 := ctx
			a1 = 2
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x282444C7 // off = 40
			invoke _ed
			a0 := ctx
			a1 = 4
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x2C2444C7 // off = 44
			invoke _ed
			a0 := ctx
			a1 = 8
			invoke _ed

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

			t1:32 = mem32[ctx + SseCtx.max_vreg]
			if a1:32 >u t1:32 then
				if a1:32 <u 128 then
					mem32[ctx + SseCtx.max_vreg] = a1:32
				end
			end

			match a0
				when shir.SH_OP_END goto .epilogue
				when shir.SH_OP_SHARED_BYTES, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID goto .next_op

				when shir.SH_OP_BARRIER then
					// mov rax, [rbp + fn_barrier]; test rax, rax; jz +5; mov rdi/rcx, rbx; call rax
					a0 := ctx
					movi @a1:32, 0x28458B48 // fn_barrier = 40 = 0x28
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x74C08548 // test rax, rax; jz +5
					invoke _ed
					a0 := ctx
					a1 = 5
					invoke _eb
					t0:32 = mem32[ctx + SseCtx.is_win64]
					a0 := ctx
					a1 = 0x48
					a2 = 0x89
					if t0:32 ~= 0 then
						a3 = 0xD9 // mov rcx, rbx
					else
						a3 = 0xDF // mov rdi, rbx
					end
					invoke _eb3
					a0 := ctx
					a1 = 0xFF
					a2 = 0xD0 // call rax
					invoke _eb2
					t0:32 = mem32[ctx + SseCtx.cf_depth]
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_xmm4
					end
					goto .next_op

				when shir.SH_OP_DISCARD then
					// mov rax, r13; not rax; and r14, rax; xor r13d, r13d
					a0 := ctx
					a1 = 0x4C
					a2 = 0x89
					a3 = 0xE8 // mov rax, r13
					invoke _eb3
					a0 := ctx
					a1 = 0x48
					a2 = 0xF7
					a3 = 0xD0 // not rax
					invoke _eb3
					a0 := ctx
					a1 = 0x49
					a2 = 0x21
					a3 = 0xC6 // and r14, rax
					invoke _eb3
					a0 := ctx
					a1 = 0x45
					a2 = 0x31
					a3 = 0xED // xor r13d, r13d
					invoke _eb3
					t0:32 = mem32[ctx + SseCtx.cf_depth]
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_xmm4
					end
					goto .next_op

				when shir.SH_OP_MOV_IMM then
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
					// mov rax, [rbx + 24]; mov eax, [rax + slot*4]; movd xmm0, eax; shufps xmm0, xmm0, 0
					a0 := ctx
					movi @a1:32, 0x18438B48
					invoke _ed
					a0 := ctx
					a1 = 0x8B
					a2 = 0x80
					invoke _eb2
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_LOAD_PC_U32 then
						t0:32 = mem32[stack + frame.imm_v]
					else
						t0:32 = mem32[stack + frame.s0_v]
					end
					t0:32 &= 63
					t0:32 <<= 2
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xC06E0F66 // movd xmm0, eax
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x00C0C60F // shufps xmm0, xmm0, 0
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_MOV_SYS then
					// mov rax, [rbx + 72]; movups xmm0, [rax + sys*16]
					a0 := ctx
					movi @a1:32, 0x48438B48
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x10
					a3 = 0x80
					invoke _eb3
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 31
					t0:32 <<= 4
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_BARY_F then
					// mov rax, [rbx + 80]; movups xmm0, [rax + slot*16]
					a0 := ctx
					movi @a1:32, 0x50438B48
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x10
					a3 = 0x80
					invoke _eb3
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 &= 15
					t0:32 <<= 4
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- Binary SSE2 Float & Integer ALU ----
				when shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_ADD_U32 then
						a0 := ctx
						movi @a1:32, 0xC1FE0F66 // paddd xmm0, xmm1
						invoke _ed
					elseif t0:32 == shir.SH_OP_SUB_U32 then
						a0 := ctx
						movi @a1:32, 0xC1FA0F66 // psubd xmm0, xmm1
						invoke _ed
					else
						a0 := ctx
						a1 = 0x0F
						match t0
							when shir.SH_OP_FADD then
								a2 = 0x58
							when shir.SH_OP_FSUB then
								a2 = 0x5C
							when shir.SH_OP_FMUL then
								a2 = 0x59
							when shir.SH_OP_FMIN then
								a2 = 0x5D
							when shir.SH_OP_FMAX then
								a2 = 0x5F
							when shir.SH_OP_AND_U32 then
								a2 = 0x54
							when shir.SH_OP_OR_U32 then
								a2 = 0x56
							else
								a2 = 0x57
						end
						a3 = 0xC1
						invoke _eb3
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// SSE2 32-bit integer multiply (pmuludq even/odd pair, baseline SSE2 without SSE4.1!)
				when shir.SH_OP_MUL_U32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					// xmm2 = psrlq(xmm0, 32); xmm3 = psrlq(xmm1, 32); pmuludq xmm0, xmm1; pmuludq xmm2, xmm3
					// shufps xmm0, xmm2, 0x88; shufps xmm0, xmm0, 0xD8
					a0 := ctx
					a1 = 0x0F
					a2 = 0x28
					a3 = 0xD0 // movaps xmm2, xmm0
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x28
					a3 = 0xD9 // movaps xmm3, xmm1
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0xD2730F66 // psrlq xmm2, imm8
					invoke _ed
					a0 := ctx
					a1 = 32
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xD3730F66 // psrlq xmm3, imm8
					invoke _ed
					a0 := ctx
					a1 = 32
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xC1F40F66 // pmuludq xmm0, xmm1
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD3F40F66 // pmuludq xmm2, xmm3
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x88C2C60F // shufps xmm0, xmm2, 0x88 -> [e0, e2, o1, o3]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD8C0C60F // shufps xmm0, xmm0, 0xD8 -> [e0, o1, e2, o3]
					invoke _ed
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// Integer MIN/MAX via _cmp_xmm0 + blend (works on baseline SSE2!)
				when shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_MIN_U32 then
						a1 = shir.SH_CMP_LT | (shir.SH_CMPTYPE_U32 << 8)
					elseif t0:32 == shir.SH_OP_MAX_U32 then
						a1 = shir.SH_CMP_GT | (shir.SH_CMPTYPE_U32 << 8)
					elseif t0:32 == shir.SH_OP_MIN_S32 then
						a1 = shir.SH_CMP_LT | (shir.SH_CMPTYPE_S32 << 8)
					else
						a1 = shir.SH_CMP_GT | (shir.SH_CMPTYPE_S32 << 8)
					end
					a0 := ctx
					invoke _cmp_xmm0 // mask in xmm0 (true -> pick s0, false -> pick s1)
					a0 := ctx
					a1 = 2
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					// andps xmm2, xmm0; andnps xmm0, xmm1; orps xmm0, xmm2
					a0 := ctx
					a1 = 0x0F
					a2 = 0x54
					a3 = 0xD0
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x55
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x56
					a3 = 0xC2
					invoke _eb3
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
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
							movi @a1:32, 0xF0720F66
						elseif t0:32 == shir.SH_OP_SHR_U32_IMM then
							movi @a1:32, 0xD0720F66
						else
							movi @a1:32, 0xE0720F66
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
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.imm_v]
					invoke _dup_imm
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_ADD_U32_IMM then
						a0 := ctx
						movi @a1:32, 0xC1FE0F66
						invoke _ed
					elseif t0:32 == shir.SH_OP_FRSUB_IMM then
						// subps xmm1, xmm0; movaps xmm0, xmm1
						a0 := ctx
						a1 = 0x0F
						a2 = 0x5C
						a3 = 0xC8
						invoke _eb3
						a0 := ctx
						a1 = 0x0F
						a2 = 0x28
						a3 = 0xC1
						invoke _eb3
					else
						a0 := ctx
						a1 = 0x0F
						match t0
							when shir.SH_OP_AND_U32_IMM then
								a2 = 0x54
							when shir.SH_OP_OR_U32_IMM then
								a2 = 0x56
							when shir.SH_OP_FADD_IMM then
								a2 = 0x58
							when shir.SH_OP_FSUB_IMM then
								a2 = 0x5C
							when shir.SH_OP_FMUL_IMM then
								a2 = 0x59
							when shir.SH_OP_FMIN_IMM then
								a2 = 0x5D
							else
								a2 = 0x5F
						end
						a3 = 0xC1
						invoke _eb3
					end
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- FMA / FNMA / FMAMK / FMAAK ----
				when shir.SH_OP_FMA, shir.SH_OP_FNMA then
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
					invoke _ld_vreg
					// mulps xmm0, xmm1
					a0 := ctx
					a1 = 0x0F
					a2 = 0x59
					a3 = 0xC1
					invoke _eb3
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_FMA then
						a0 := ctx
						a1 = 0x0F
						a2 = 0x58
						a3 = 0xC2 // addps xmm0, xmm2
						invoke _eb3
					else
						a0 := ctx
						a1 = 0x0F
						a2 = 0x5C
						a3 = 0xD0 // subps xmm2, xmm0
						invoke _eb3
						a0 := ctx
						a1 = 0x0F
						a2 = 0x28
						a3 = 0xC2 // movaps xmm0, xmm2
						invoke _eb3
					end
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
					a1 = 0x0F
					a2 = 0x59
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x58
					a3 = 0xC2
					invoke _eb3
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
					a1 = 0x0F
					a2 = 0x59
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x58
					a3 = 0xC2
					invoke _eb3
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- Unary Float / SFU / Conversions ----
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
					a1 = 0x0F
					a2 = 0x57
					a3 = 0xC1
					invoke _eb3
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
					a1 = 0x0F
					a2 = 0x54
					a3 = 0xC1
					invoke _eb3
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
					a1 = 0x0F
					a2 = 0x51
					a3 = 0xC0
					invoke _eb3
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
					a1 = 0x0F
					a2 = 0x5E
					a3 = 0xC8 // divps xmm1, xmm0
					invoke _eb3
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FRSQ then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 0x0F
					a2 = 0x51
					a3 = 0xC0
					invoke _eb3
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5E
					a3 = 0xC8
					invoke _eb3
					a0 := ctx
					a1 = 1
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_FFLOOR, shir.SH_OP_FFRACT then
					// Baseline SSE2 floor: t = cvtdq2ps(cvttps2dq(x)); adj = (t > x) & 1.0f; floor = t - adj
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					// cvttps2dq xmm1, xmm0 (F3 0F 5B C8); cvtdq2ps xmm1, xmm1 (0F 5B C9)
					a0 := ctx
					movi @a1:32, 0xC85B0FF3
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5B
					a3 = 0xC9
					invoke _eb3
					// xmm2 = (xmm0 < xmm1): movaps xmm2, xmm0; cmpltps xmm2, xmm1
					a0 := ctx
					a1 = 0x0F
					a2 = 0x28
					a3 = 0xD0
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x01D1C20F
					invoke _ed
					a0 := ctx
					a1 = 3
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					// andps xmm2, xmm3; subps xmm1, xmm2 -> floor in xmm1
					a0 := ctx
					a1 = 0x0F
					a2 = 0x54
					a3 = 0xD3
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5C
					a3 = 0xCA
					invoke _eb3
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_FFRACT then
						// subps xmm0, xmm1
						a0 := ctx
						a1 = 0x0F
						a2 = 0x5C
						a3 = 0xC1
						invoke _eb3
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
					else
						a0 := ctx
						a1 = 1
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
					end
					goto .next_op

				when shir.SH_OP_FSAT then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					// xorps xmm1, xmm1; maxps xmm0, xmm1
					a0 := ctx
					a1 = 0x0F
					a2 = 0x57
					a3 = 0xC9
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5F
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5D
					a3 = 0xC1
					invoke _eb3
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
					a1 = 0x0F
					a2 = 0x5B
					a3 = 0xC0 // cvtdq2ps xmm0, xmm0
					invoke _eb3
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
					movi @a1:32, 0xC8DB0F66 // pand xmm1, xmm0
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xD0720F66 // psrld xmm0, 16
					invoke _ed
					a0 := ctx
					a1 = 16
					invoke _eb
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5B
					a3 = 0xC0 // cvtdq2ps xmm0, xmm0
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5B
					a3 = 0xC9 // cvtdq2ps xmm1, xmm1
					invoke _eb3
					a0 := ctx
					a1 = 2
					movi @a2:32, 0x47800000 // 65536.0f
					invoke _dup_imm
					a0 := ctx
					a1 = 0x0F
					a2 = 0x59
					a3 = 0xC2 // mulps xmm0, xmm2
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x58
					a3 = 0xC1 // addps xmm0, xmm1
					invoke _eb3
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
					movi @a1:32, 0xC05B0FF3 // cvttps2dq xmm0, xmm0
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
						a1 = 0x0F
						a2 = 0x59
						a3 = 0xC1
						invoke _eb3
						a1 = cabi.CpuShaderHelpers.fn_sin_f32
					elseif t0:32 == shir.SH_OP_FCOS_TURN then
						a0 := ctx
						a1 = 1
						movi @a2:32, 0x40C90FDB
						invoke _dup_imm
						a0 := ctx
						a1 = 0x0F
						a2 = 0x59
						a3 = 0xC1
						invoke _eb3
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
					invoke _helper1_xmm0
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- 2x2 Quad Derivatives (3 SSE2 instructions!) ----
				when shir.SH_OP_DDX then
					// xmm0 = [a,b,c,d]; xmm1 = shufps(xmm0,xmm0, 0xA0) = [a,a,c,c]; shufps(xmm0,xmm0, 0xF5) = [b,b,d,d]; subps xmm0, xmm1
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 0x0F
					a2 = 0x28
					a3 = 0xC8 // movaps xmm1, xmm0
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0xA0C9C60F // shufps xmm1, xmm1, 0xA0
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xF5C0C60F // shufps xmm0, xmm0, 0xF5
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5C
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_DDY then
					// xmm0 = [a,b,c,d]; xmm1 = [a,b,a,b] (shufps 0x44); xmm0 = [c,d,c,d] (shufps 0xEE); subps xmm0, xmm1
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = 0x0F
					a2 = 0x28
					a3 = 0xC8
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x44C9C60F
					invoke _ed
					a0 := ctx
					movi @a1:32, 0xEEC0C60F
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5C
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- CMP & SELECT ----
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
					invoke _cmp_xmm0
					// psrld xmm0, 31
					a0 := ctx
					movi @a1:32, 0xD0720F66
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
					invoke _ld_vreg
					// xorps xmm3, xmm3; pcmpeqd xmm0, xmm3 (all-1 where cond==0 -> pick xmm2!)
					a0 := ctx
					a1 = 0x0F
					a2 = 0x57
					a3 = 0xDB
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0xC3760F66
					invoke _ed
					// andps xmm2, xmm0; andnps xmm0, xmm1; orps xmm0, xmm2
					a0 := ctx
					a1 = 0x0F
					a2 = 0x54
					a3 = 0xD0
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x55
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x56
					a3 = 0xC2
					invoke _eb3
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
						movi @a1:32, 0xD0720F66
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
					a1 = 0x0F
					a2 = 0x54
					a3 = 0xC1
					invoke _eb3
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
						movi @a1:32, 0xD0720F66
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
					a1 = 0x0F
					a2 = 0x54
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5B
					a3 = 0xC0 // cvtdq2ps xmm0, xmm0
					invoke _eb3
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3B808081
					invoke _dup_imm
					a0 := ctx
					a1 = 0x0F
					a2 = 0x59
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

				when shir.SH_OP_PACK_UNORM4X8_F32 then
					// xorps xmm2, xmm2 (acc)
					a0 := ctx
					a1 = 0x0F
					a2 = 0x57
					a3 = 0xD2
					invoke _eb3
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
					// clamp [0, 1] * 255 + 0.5 -> cvttps2dq
					a0 := ctx
					a1 = 0x0F
					a2 = 0x57
					a3 = 0xC9
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5F
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F800000
					invoke _dup_imm
					a0 := ctx
					a1 = 0x0F
					a2 = 0x5D
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x437F0000
					invoke _dup_imm
					a0 := ctx
					a1 = 0x0F
					a2 = 0x59
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 1
					movi @a2:32, 0x3F000000
					invoke _dup_imm
					a0 := ctx
					a1 = 0x0F
					a2 = 0x58
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0xC05B0FF3
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					if t0:32 ~= 0 then
						a0 := ctx
						movi @a1:32, 0xF0720F66 // pslld xmm0, imm8
						invoke _ed
						a0 := ctx
						a1:32 = mem32[stack + frame.lane]
						a1:32 <<= 3
						invoke _eb
					end
					a0 := ctx
					a1 = 0x0F
					a2 = 0x56
					a3 = 0xD0 // orps xmm2, xmm0
					invoke _eb3
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .pk4_lp

					// ---- FP16 Exact IEEE-754 via CpuShaderHelpers (normals, subnormals, inf, NaN; zero F16C requirement) ----
				when shir.SH_OP_F16_LO_TO_F32, shir.SH_OP_F16_HI_TO_F32 then
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s0_v]
					invoke _ld_vreg
					t0:32 = mem32[stack + frame.op_v]
					if t0:32 == shir.SH_OP_F16_HI_TO_F32 then
						a0 := ctx
						movi @a1:32, 0xD0720F66
						invoke _ed
						a0 := ctx
						a1 = 16
						invoke _eb
					end
					a0 := ctx
					a1 = cabi.CpuShaderHelpers.fn_f16_to_f32
					invoke _helper1_xmm0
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
					invoke _helper1_xmm0
					a0 := ctx
					movi @a1:32, 0x2444110F
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_SCR + 16
					invoke _eb
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.s1_v]
					invoke _ld_vreg
					a0 := ctx
					a1 = cabi.CpuShaderHelpers.fn_f32_to_f16
					invoke _helper1_xmm0
					a0 := ctx
					movi @a1:32, 0xF0720F66
					invoke _ed
					a0 := ctx
					a1 = 16
					invoke _eb
					a0 := ctx
					movi @a1:32, 0x244C100F
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_SCR + 16
					invoke _eb
					a0 := ctx
					a1 = 0x0F
					a2 = 0x56
					a3 = 0xC1
					invoke _eb3
					a0 := ctx
					a1 = 0
					a2:32 = mem32[stack + frame.dst_v]
					invoke _st_vreg
					goto .next_op

					// ---- Memory Ops: Storage Buffers, Shared LDS, Sample2D, Atomics ----
				when shir.SH_OP_LOAD_U32 then
					// r8 = buf_ptrs[slot], r9 = buf_sizes[slot], 4-lane masked gather into [rsp+X64_OFF_SCR] -> xmm0
					a0 := ctx
					movi @a1:32, 0x20438B4C // mov r8, [rbx+32]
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
					movi @a1:32, 0x284B8B4C // mov r9, [rbx+40]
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
					// Zero [rsp+X64_OFF_SCR] (16 bytes): xorps xmm0, xmm0; movups [rsp+48], xmm0
					a0 := ctx
					a1 = 0x0F
					a2 = 0x57
					a3 = 0xC0
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x2444110F
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_SCR
					invoke _eb
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.ld_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						movi @a1:32, 0x2444100F
						invoke _ed
						a0 := ctx
						a1 = X64_OFF_SCR
						invoke _eb
						a0 := ctx
						a1 = 0
						a2:32 = mem32[stack + frame.dst_v]
						invoke _st_vreg
						goto .next_op
					end
					// test r13d, (1<<lane); jz .skip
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
					// jz +28 (exact fixed-length 28-byte body!)
					a0 := ctx
					a1 = 0x74
					a2 = 28
					invoke _eb2
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 4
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
					t0:32 += X64_OFF_SCR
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
					if t0:32 >=u 4 then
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
					// Body = 8 + 3 + 4 + 3 + 2 + 8 + 4 = 32 bytes!
					a0 := ctx
					a1 = 0x74
					a2 = 32
					invoke _eb2
					a0 := ctx
					movi @a1:32, 0x24848B41 // mov eax, [r12 + s0_off]
					invoke _ed
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 <<= 4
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
					movi @a1:32, 0x24948B41 // mov edx, [r12 + s1_off]
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x00148941 // mov [r8 + rax], edx
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .st_lp

				when shir.SH_OP_LOAD_SHARED_U32 then
					// r8 = [rbx+48], r9 = [rbx+56]
					a0 := ctx
					movi @a1:32, 0x30438B4C
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x384B8B4C
					invoke _ed
					a0 := ctx
					a1 = 0x0F
					a2 = 0x57
					a3 = 0xC0
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x2444110F
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_SCR
					invoke _eb
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.lds_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						a0 := ctx
						movi @a1:32, 0x2444100F
						invoke _ed
						a0 := ctx
						a1 = X64_OFF_SCR
						invoke _eb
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
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 <<= 4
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
					t0:32 += X64_OFF_SCR
					t0:32 <<= 24
					movi @a1:32, 0x00244489
					a1:32 |= t0:32
					a0 := ctx
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .lds_lp

				when shir.SH_OP_STORE_SHARED_U32 then
					a0 := ctx
					movi @a1:32, 0x30438B4C
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x384B8B4C
					invoke _ed
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.sts_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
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
					t0:32 <<= 4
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
					t0:32 <<= 4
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
					goto .sts_lp

				when shir.SH_OP_SAMPLE_TEX2D, shir.SH_OP_SAMPLE_BINDLESS_2D then
					// Precompute 2x2 quad UV derivatives [du_dx, dv_dx, du_dy, dv_dy] into [rsp+56..68] BEFORE lane loop
					// (prevents dst aliasing s0/s1 from corrupting derivatives!)
					// du_dx = s0[1] - s0[0] -> [rsp+56]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 4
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
					a1:32 <<= 4
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 56
					invoke _eb2
					// dv_dx = s1[1] - s1[0] -> [rsp+60]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 4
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
					a1:32 <<= 4
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 60
					invoke _eb2
					// du_dy = s0[2] - s0[0] -> [rsp+64]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s0_v]
					a1:32 <<= 4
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
					a1:32 <<= 4
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 64
					invoke _eb2
					// dv_dy = s1[2] - s1[0] -> [rsp+68]
					a0 := ctx
					movi @a1:32, 0x100F41F3
					invoke _ed
					a0 := ctx
					a1 = 0x84
					a2 = 0x24
					invoke _eb2
					a0 := ctx
					a1:32 = mem32[stack + frame.s1_v]
					a1:32 <<= 4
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
					a1:32 <<= 4
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x44110FF3
					invoke _ed
					a0 := ctx
					a1 = 0x24
					a2 = 68
					invoke _eb2

					// 4-lane call to [rbp + fn_sample2d_lod](rbx, slot, rsp+48, rsp+72)
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.smp_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						t0:32 = mem32[ctx + SseCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_xmm4
						end
						goto .next_op
					end
					// Copy u, v to [rsp+48], [rsp+52]
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s0_v]
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x30244489 // mov [rsp+48], eax
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x34244489 // mov [rsp+52], eax
					invoke _ed
					// Set args for SysV (rdi, esi, rdx, rcx) or Win64 (rcx, edx, r8, r9)
					t0:32 = mem32[ctx + SseCtx.is_win64]
					if t0:32 ~= 0 then
						// mov rcx, rbx; mov edx, slot; lea r8, [rsp+48]; lea r9, [rsp+72]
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
						movi @a1:32, 0x24448D4C
						invoke _ed
						a0 := ctx
						a1 = 48
						invoke _eb
						a0 := ctx
						movi @a1:32, 0x244C8D4C
						invoke _ed
						a0 := ctx
						a1 = 72
						invoke _eb
					else
						// mov rdi, rbx; mov esi, slot; lea rdx, [rsp+48]; lea rcx, [rsp+72]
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
						movi @a1:32, 0x24548D48
						invoke _ed
						a0 := ctx
						a1 = 48
						invoke _eb
						a0 := ctx
						movi @a1:32, 0x244C8D48
						invoke _ed
						a0 := ctx
						a1 = 72
						invoke _eb
					end
					// call [rbp + fn_sample2d_lod (64 = 0x40)]
					a0 := ctx
					a1 = 0xFF
					a2 = 0x55
					a3 = cabi.CpuShaderHelpers.fn_sample2d_lod
					invoke _eb3
					// Scatter RGBA [rsp+72..84] into dst+0..3 at lane
					// Channel 0 (R)
					a0 := ctx
					movi @a1:32, 0x4824448B // mov eax, [rsp+72]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941 // mov [r12+disp32], eax
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Channel 1 (G)
					a0 := ctx
					movi @a1:32, 0x4C24448B // mov eax, [rsp+76]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 += 1
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Channel 2 (B)
					a0 := ctx
					movi @a1:32, 0x5024448B // mov eax, [rsp+80]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 += 2
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Channel 3 (A)
					a0 := ctx
					movi @a1:32, 0x5424448B // mov eax, [rsp+84]
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 += 3
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .smp_lp

				when shir.SH_OP_LOAD_BDA_U32, shir.SH_OP_STORE_BDA_U32 then
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.bda_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						t0:32 = mem32[ctx + SseCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_xmm4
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
					t0 = mem64[ctx + SseCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 4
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
					t0:32 <<= 4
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
					t0:32 = mem32[ctx + SseCtx.is_win64]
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
							t0:32 <<= 4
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
							t0:32 <<= 4
							t1:32 = mem32[stack + frame.lane]
							t1:32 <<= 2
							t0:32 += t1:32
							a0 := ctx
							a1:32 = t0:32
							invoke _ed
						end
					end
					a0 := ctx
					a1 = 0xFF
					a2 = 0x55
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
						t0:32 <<= 4
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
					end
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + SseCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .bda_lp

				when shir.SH_OP_IMAGE_STORE then
					// 4-lane masked call to [rbp + fn_image_store](rbx, imm32, x|(y<<32), rsp+X64_OFF_SCR)
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.imgst_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						t0:32 = mem32[ctx + SseCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_xmm4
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
					t0 = mem64[ctx + SseCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					// Copy dst[lane] -> [rsp + X64_OFF_SCR + 0]
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 4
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
					a1 = X64_OFF_SCR
					invoke _eb
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 >>= 8
					t0:32 &= 0xFF
					if t0:32 == 4 then
						// Copy dst+1[lane] -> [rsp + X64_OFF_SCR + 4]
						a0 := ctx
						movi @a1:32, 0x24848B41
						invoke _ed
						t0:32 = mem32[stack + frame.dst_v]
						t0:32 += 1
						t0:32 <<= 4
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
						a1 = X64_OFF_SCR + 4
						invoke _eb
						// Copy dst+2[lane] -> [rsp + X64_OFF_SCR + 8]
						a0 := ctx
						movi @a1:32, 0x24848B41
						invoke _ed
						t0:32 = mem32[stack + frame.dst_v]
						t0:32 += 2
						t0:32 <<= 4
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
						a1 = X64_OFF_SCR + 8
						invoke _eb
						// Copy dst+3[lane] -> [rsp + X64_OFF_SCR + 12]
						a0 := ctx
						movi @a1:32, 0x24848B41
						invoke _ed
						t0:32 = mem32[stack + frame.dst_v]
						t0:32 += 3
						t0:32 <<= 4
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
						a1 = X64_OFF_SCR + 12
						invoke _eb
					end
					// Pack rax = x | (y << 32)
					a0 := ctx
					movi @a1:32, 0x24848B41
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 4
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
					t0:32 <<= 4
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
					t0:32 = mem32[ctx + SseCtx.is_win64]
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
						// lea r9, [rsp + X64_OFF_SCR]
						a0 := ctx
						movi @a1:32, 0x244C8D4C
						invoke _ed
						a0 := ctx
						a1 = X64_OFF_SCR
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
						// lea rcx, [rsp + X64_OFF_SCR]
						a0 := ctx
						movi @a1:32, 0x244C8D48
						invoke _ed
						a0 := ctx
						a1 = X64_OFF_SCR
						invoke _eb
					end
					// call [rbp + fn_image_store]
					a0 := ctx
					a1 = 0xFF
					a2 = 0x55
					a3 = cabi.CpuShaderHelpers.fn_image_store
					invoke _eb3
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + SseCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .imgst_lp

				when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_BINDLESS_U32 then
					// 4-lane masked call to [rbp + fn_atomic_add](rbx, slot, byte_off, val) -> eax
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.aa_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						t0:32 = mem32[ctx + SseCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_xmm4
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
					t0 = mem64[ctx + SseCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					// Set args for Win64 (rcx, edx, r8d, r9d) or SysV (rdi, esi, edx, ecx)
					t0:32 = mem32[ctx + SseCtx.is_win64]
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
						t0:32 <<= 4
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
						t0:32 <<= 4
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
						t0:32 <<= 4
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
						t0:32 <<= 4
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
					end
					// call [rbp + fn_atomic_add (48 = 0x30)]
					a0 := ctx
					a1 = 0xFF
					a2 = 0x55
					a3 = cabi.CpuShaderHelpers.fn_atomic_add
					invoke _eb3
					// mov [r12 + dst_off], eax
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Patch jz rel32
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + SseCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .aa_lp

				when shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_ATOMIC_CAS_BINDLESS then
					// 4-lane masked call to [rbp + fn_atomic_cas](rbx, slot, byte_off, rsp+48) -> eax
					t0:32 = 0
					mem32[stack + frame.lane] = t0:32
					.ac_lp:
					t0:32 = mem32[stack + frame.lane]
					if t0:32 >=u 4 then
						t0:32 = mem32[ctx + SseCtx.cf_depth]
						if t0:32 ~= 0 then
							a0 := ctx
							invoke _sync_xmm4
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
					t0 = mem64[ctx + SseCtx.pos]
					mem32[stack + frame.tmp_v] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					// cn_tmp[0] = expected (s1) -> [rsp+48], cn_tmp[1] = desired (imm & 0xFF) -> [rsp+52]
					a0 := ctx
					movi @a1:32, 0x24848B41 // mov eax, [r12 + s1_off]
					invoke _ed
					t0:32 = mem32[stack + frame.s1_v]
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x30244489 // mov [rsp+48], eax
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24848B41 // mov eax, [r12 + des_off]
					invoke _ed
					t0:32 = mem32[stack + frame.imm_v]
					t0:32 &= 0xFF
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x34244489 // mov [rsp+52], eax
					invoke _ed
					// Set args for Win64 (rcx, edx, r8d, r9) or SysV (rdi, esi, edx, rcx)
					t0:32 = mem32[ctx + SseCtx.is_win64]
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
						t0:32 <<= 4
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						// lea r9, [rsp+48]
						a0 := ctx
						movi @a1:32, 0x244C8D4C
						invoke _ed
						a0 := ctx
						a1 = X64_OFF_SCR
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
						t0:32 <<= 4
						t1:32 = mem32[stack + frame.lane]
						t1:32 <<= 2
						t0:32 += t1:32
						a0 := ctx
						a1:32 = t0:32
						invoke _ed
						// lea rcx, [rsp+48]
						a0 := ctx
						movi @a1:32, 0x244C8D48
						invoke _ed
						a0 := ctx
						a1 = X64_OFF_SCR
						invoke _eb
					end
					// call [rbp + fn_atomic_cas (56 = 0x38)]
					a0 := ctx
					a1 = 0xFF
					a2 = 0x55
					a3 = cabi.CpuShaderHelpers.fn_atomic_cas
					invoke _eb3
					// mov [r12 + dst_off], eax
					a0 := ctx
					movi @a1:32, 0x24848941
					invoke _ed
					t0:32 = mem32[stack + frame.dst_v]
					t0:32 <<= 4
					t1:32 = mem32[stack + frame.lane]
					t1:32 <<= 2
					t0:32 += t1:32
					a0 := ctx
					a1:32 = t0:32
					invoke _ed
					// Patch jz rel32
					a0 := ctx
					a1:32 = mem32[stack + frame.tmp_v]
					a2 = mem64[ctx + SseCtx.pos]
					invoke _patch_rel32
					t0:32 = mem32[stack + frame.lane]
					t0:32 += 1
					mem32[stack + frame.lane] = t0:32
					goto .ac_lp

					// ---- Structured Control Flow (Lane-Masked + movmskps + jz Fast Skip!) ----
				when shir.SH_OP_IF then
					t0:32 = mem32[ctx + SseCtx.cf_sp]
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
					invoke _cmp_xmm0
					// movmskps eax, xmm0 (0F 50 C0)
					a0 := ctx
					a1 = 0x0F
					a2 = 0x50
					a3 = 0xC0
					invoke _eb3
					// rdx = [rsp+X64_OFF_CFSP]; [rdx] = r13; rcx = r13 & rax; r13 ^= rcx; [rdx+8] = r13 (else); r13 = rcx (then); rdx += 16; [rsp+CFSP] = rdx
					a0 := ctx
					movi @a1:32, 0x24548B48 // mov rdx, [rsp+96]
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					a0 := ctx
					a1 = 0x4C
					a2 = 0x89
					a3 = 0x2A // mov [rdx], r13
					invoke _eb3
					a0 := ctx
					a1 = 0x4C
					a2 = 0x21
					a3 = 0xE8 // and rax, r13 (then_mask)
					invoke _eb3
					a0 := ctx
					a1 = 0x49
					a2 = 0x31
					a3 = 0xC5 // xor r13, rax (else_mask)
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x086A894C // mov [rdx+8], r13
					invoke _ed
					a0 := ctx
					a1 = 0x49
					a2 = 0x89
					a3 = 0xC5 // mov r13, rax (then_mask)
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x10C28348 // add rdx, 16
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24548948 // mov [rsp+96], rdx
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					a0 := ctx
					invoke _sync_xmm4
					// test r13d, r13d (45 85 ED); jz rel32 (0F 84 <rel32>)
					a0 := ctx
					a1 = 0x45
					a2 = 0x85
					a3 = 0xED
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 0
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + SseCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					t0:32 += 1
					mem32[ctx + SseCtx.cf_sp] = t0:32
					t0:32 = mem32[ctx + SseCtx.cf_depth]
					t0:32 += 1
					mem32[ctx + SseCtx.cf_depth] = t0:32
					a0 := ctx
					a1 = 0
					invoke _ed
					goto .next_op

				when shir.SH_OP_ELSE then
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + SseCtx.pos]
					a0 := ctx
					invoke _patch_rel32
					// mov rdx, [rsp+CFSP]; mov r13, [rdx-8]
					a0 := ctx
					movi @a1:32, 0x24548B48
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					a0 := ctx
					movi @a1:32, 0xF86A8B4C // mov r13, [rdx-8]
					invoke _ed
					a0 := ctx
					invoke _sync_xmm4
					// test r13d, r13d; jz <endif>
					a0 := ctx
					a1 = 0x45
					a2 = 0x85
					a3 = 0xED
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 1
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + SseCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					a0 := ctx
					a1 = 0
					invoke _ed
					goto .next_op

				when shir.SH_OP_ENDIF then
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					mem32[ctx + SseCtx.cf_sp] = t0:32
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + SseCtx.pos]
					a0 := ctx
					invoke _patch_rel32
					// Pop saved_mask & intersect with r14 (alive_mask)
					a0 := ctx
					movi @a1:32, 0x24548B48
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					a0 := ctx
					movi @a1:32, 0x10EA8348 // sub rdx, 16
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24548948
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					a0 := ctx
					a1 = 0x4C
					a2 = 0x8B
					a3 = 0x2A // mov r13, [rdx]
					invoke _eb3
					a0 := ctx
					a1 = 0x4D
					a2 = 0x21
					a3 = 0xF5 // and r13, r14
					invoke _eb3
					t0:32 = mem32[ctx + SseCtx.cf_depth]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[ctx + SseCtx.cf_depth] = t0:32
					end
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_xmm4
					end
					goto .next_op

				when shir.SH_OP_WHILE_BEGIN then
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					if t0:32 >=u CF_MAX then
						r0 = -1
						goto .done
					end
					// Push r13 onto CF stack
					a0 := ctx
					movi @a1:32, 0x24548B48
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					a0 := ctx
					a1 = 0x4C
					a2 = 0x89
					a3 = 0x2A
					invoke _eb3
					a0 := ctx
					movi @a1:32, 0x10C28348
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24548948
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					t1:32 = 2
					mem32[a0 + CfSlot.kind] = t1:32
					t1 = mem64[ctx + SseCtx.pos]
					mem32[a0 + CfSlot.hdr_off] = t1:32
					t0:32 += 1
					mem32[ctx + SseCtx.cf_sp] = t0:32
					t0:32 = mem32[ctx + SseCtx.cf_depth]
					t0:32 += 1
					mem32[ctx + SseCtx.cf_depth] = t0:32
					a0 := ctx
					invoke _sync_xmm4
					goto .next_op

				when shir.SH_OP_WHILE_COND then
					t0:32 = mem32[ctx + SseCtx.cf_sp]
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
					invoke _cmp_xmm0
					a0 := ctx
					a1 = 0x0F
					a2 = 0x50
					a3 = 0xC0 // movmskps eax, xmm0
					invoke _eb3
					a0 := ctx
					a1 = 0x49
					a2 = 0x21
					a3 = 0xC5 // and r13, rax
					invoke _eb3
					a0 := ctx
					invoke _sync_xmm4
					a0 := ctx
					a1 = 0x45
					a2 = 0x85
					a3 = 0xED
					invoke _eb3
					a0 := ctx
					a1 = 0x0F
					a2 = 0x84
					invoke _eb2
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					t0:32 -= 1
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					t1 = mem64[ctx + SseCtx.pos]
					mem32[a0 + CfSlot.patch_off] = t1:32
					a0 := ctx
					a1 = 0
					invoke _ed
					goto .next_op

				when shir.SH_OP_WHILE_END then
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					if t0:32 == 0 then
						r0 = -1
						goto .done
					end
					t0:32 -= 1
					mem32[ctx + SseCtx.cf_sp] = t0:32
					// Emit jmp rel32 back to hdr_off (E9 <rel32>)
					a0 := ctx
					a1 = 0xE9
					invoke _eb
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					a2:32 = mem32[a0 + CfSlot.hdr_off]
					a1 = mem64[ctx + SseCtx.pos]
					a0 := ctx
					a1 = 0
					invoke _ed
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					a2:32 = mem32[a0 + CfSlot.hdr_off]
					a1 = mem64[ctx + SseCtx.pos]
					a1 -= 4
					a0 := ctx
					invoke _patch_rel32
					// Patch WHILE_COND jz to land right here!
					t0:32 = mem32[ctx + SseCtx.cf_sp]
					t1 := t0
					t1 <<= 4
					a0 = mem64[ctx + SseCtx.cf_stk_ptr]
					a0 += t1
					a1:32 = mem32[a0 + CfSlot.patch_off]
					a2 = mem64[ctx + SseCtx.pos]
					a0 := ctx
					invoke _patch_rel32
					// Pop saved_mask & intersect with r14
					a0 := ctx
					movi @a1:32, 0x24548B48
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
					a0 := ctx
					movi @a1:32, 0x10EA8348
					invoke _ed
					a0 := ctx
					movi @a1:32, 0x24548948
					invoke _ed
					a0 := ctx
					a1 = X64_OFF_CFSP
					invoke _eb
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
					t0:32 = mem32[ctx + SseCtx.cf_depth]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[ctx + SseCtx.cf_depth] = t0:32
					end
					if t0:32 ~= 0 then
						a0 := ctx
						invoke _sync_xmm4
					end
					goto .next_op

				else
					r0 = -1
					goto .done
			end

			.next_op:
			idx += 1
			goto .op_lp

			// ---- Emit x86-64 Epilogue ----
			.epilogue:
			t0:32 = mem32[ctx + SseCtx.cf_sp]
			if t0:32 ~= 0 then
				r0 = -1
				goto .done
			end
			// mov [rbx + CpuWaveCtx.alive_mask], r14 (4C 89 73 10)
			a0 := ctx
			movi @a1:32, 0x1073894C
			invoke _ed
			// add rsp, X64_FRAME_SZ (48 81 C4 <imm32>)
			a0 := ctx
			a1 = 0x48
			a2 = 0x81
			a3 = 0xC4
			invoke _eb3
			a0 := ctx
			a1 = X64_FRAME_SZ
			invoke _ed
			// pop r14 (41 5E); pop r13 (41 5D); pop r12 (41 5C); pop rbp (5D); pop rbx (5B); ret (C3)
			a0 := ctx
			movi @a1:32, 0x5D415E41
			invoke _ed
			a0 := ctx
			movi @a1:32, 0x5B5D5C41
			invoke _ed
			a0 := ctx
			a1 = 0xC3
			invoke _eb

			t0:32 = mem32[ctx + SseCtx.ovf]
			if t0:32 ~= 0 then
				r0 = -1
				goto .done
			end
			t0 = mem64[stack + frame.art]
			if t0 ~= 0 then
				t1 = mem64[ctx + SseCtx.pos]
				mem64[t0 + shir.ShaderArtifact.code_bytes] = t1
				mem32[t0 + shir.ShaderArtifact.instr_units] = t1:32
				t1:32 = mem32[ctx + SseCtx.max_vreg]
				t1:32 += 1
				mem32[t0 + shir.ShaderArtifact.full_regs] = t1:32
				t1:32 = cabi.CPU_ISA_SSE2
				mem32[t0 + shir.ShaderArtifact.flags] = t1:32
			end
			r0 = 0

			.done:
		end
		ret
	end

end
