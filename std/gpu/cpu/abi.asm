// std/gpu/cpu/abi.asm — Layer 1: Shared CPU SIMD Wave Execution ABI & Freestanding Shader Helpers
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero OS imports, zero syscalls, zero hidden globals, 0 bytes emitted on import, pin-safe.
// Shared by BOTH AOT CPU SIMD lowerers (cpu_x64_sse2, cpu_x64_avx2, cpu_a64_neon)
// AND the 92-opcode ShaderIr 2x2-quad fallback interpreter (std/bifrost/cpu_interp.asm).

module_version 1, 0, 0

import "../../math_f64.asm" as m64

// ---- CPU Wave ISA Constants ----
CPU_ISA_NONE = 0 // advise:ignore enum-opportunity
CPU_ISA_SSE2 = 1 // 4-wide 128-bit x86-64 SSE2 (one 2x2 quad per wave)
CPU_ISA_AVX2 = 2 // 8-wide 256-bit x86-64 AVX2 + FMA3 (two 2x2 quads per wave)
CPU_ISA_NEON = 3 // 4-wide 128-bit AArch64 NEON (one 2x2 quad per wave)

CPU_WAVE_4 = 4
CPU_WAVE_8 = 8

// ---- Texture Formats & Sampler Flags ----
CPU_TEX_FMT_RGBA8      = 0 // advise:ignore enum-opportunity
CPU_TEX_FMT_RGBA16F    = 1
CPU_TEX_FMT_RGBA32F    = 2
CPU_TEX_FMT_BGRA8      = 3
CPU_TEX_FMT_R8         = 4
CPU_TEX_FMT_R32U       = 5
CPU_TEX_FMT_R32F       = 6
CPU_TEX_FMT_RGBA8_SRGB = 7

CPU_TEX_WRAP_REPEAT    = 0
CPU_TEX_WRAP_CLAMP     = 1
CPU_TEX_FILTER_NEAREST = 2

// ---- Texture Descriptor (48 bytes, 8-byte aligned) ----
struct CpuTexDesc, layout=c
	data_ptr: u64 // +0:  host pointer to texel data
	width:    u32 // +8:  width in texels
	height:   u32 // +12: height in texels
	stride:   u32 // +16: row stride in bytes
	fmt:      u32 // +20: CPU_TEX_FMT_*
	flags:    u32 // +24: bit 0 = CPU_TEX_WRAP_CLAMP, bit 1 = CPU_TEX_FILTER_NEAREST
	_pad0:    u32 // +28
	_rsv0:    u64 // +32
	_rsv1:    u64 // +40
end
assert CpuTexDesc.SIZE == 48

// ---- Helper Function Vtable (64 bytes, 8-byte aligned, PIC-safe) ----
// All helpers take <= 4 GP args (6-ABI compliant) and preserve callee-saved regs + pin.
struct CpuShaderHelpers, layout=c
	fn_sin_f32:       u64 // +0:  (u32 bits) -> u32 bits
	fn_cos_f32:       u64 // +8:  (u32 bits) -> u32 bits
	fn_exp2_f32:      u64 // +16: (u32 bits) -> u32 bits
	fn_log2_f32:      u64 // +24: (u32 bits) -> u32 bits
	fn_sample2d:      u64 // +32: (CpuWaveCtx*, tex_slot: u32, uv_f32x2_ptr: *const u32, out_rgba_f32x4: *u32)
	fn_barrier:       u64 // +40: (CpuWaveCtx*)
	fn_atomic_add:    u64 // +48: (CpuWaveCtx*, buf_slot: u32, byte_off: u32, val: u32) -> u32 old
	fn_atomic_cas:    u64 // +56: (CpuWaveCtx*, buf_slot: u32, byte_off: u32, cmp_new_u32x2: *const u32) -> u32 old
end
assert CpuShaderHelpers.SIZE == 64

// ---- Wave Execution Context (128 bytes, 16-byte aligned) ----
// Passed in abi.arg0 to every AOT CPU SIMD shader and to cpu_interp.exec_wave.
// 4-wide SoA layout: vreg[r] = vregs + r * 16 (4 x u32/f32: lane 0=(x,y), 1=(x+1,y), 2=(x,y+1), 3=(x+1,y+1))
// 8-wide SoA layout: vreg[r] = vregs + r * 32 (8 x u32/f32: quad0 lanes 0..3, quad1 lanes 4..7)
struct CpuWaveCtx, layout=c
	vregs:       u64 // +0:   SoA vreg file (16B/32B aligned)
	exec_mask:   u64 // +8:   active lane bitmask (bits 0..3 or 0..7)
	alive_mask:  u64 // +16:  live pixel mask (cleared by SH_OP_DISCARD)
	uniforms:    u64 // +24:  ptr to u32[64] scalar uniform words
	buf_ptrs:    u64 // +32:  ptr to u64[4] storage buffer host pointers
	buf_sizes:   u64 // +40:  ptr to u64[4] storage buffer byte sizes
	shared_ptr:  u64 // +48:  ptr to workgroup shared memory (LDS)
	shared_size: u64 // +56:  LDS byte size
	tex_descs:   u64 // +64:  ptr to CpuTexDesc[4]
	sys_vals:    u64 // +72:  SoA sysvals: u32[SH_SYS_COUNT][wave_width]
	bary_vals:   u64 // +80:  SoA varyings: f32[12][wave_width]
	helpers:     u64 // +88:  ptr to CpuShaderHelpers
	stage:       u32 // +96:  SH_STAGE_COMPUTE/VERTEX/FRAGMENT
	wave_width:  u32 // +100: 4 or 8
	wg_x:        u32 // +104: local_x
	wg_y:        u32 // +108: local_y
	wg_z:        u32 // +112: local_z
	_pad0:       u32 // +116
	barrier_ctx: u64 // +120: optional workgroup barrier handle
end
assert CpuWaveCtx.SIZE == 128

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function init_helpers(out: *CpuShaderHelpers)
contract init_helpers
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function f16_to_f32_bits(h: u32): u32
contract f16_to_f32_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function f32_to_f16_bits(f_bits: u32): u32
contract f32_to_f16_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function sin_f32_bits(x: u32): u32
contract sin_f32_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function cos_f32_bits(x: u32): u32
contract cos_f32_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function exp2_f32_bits(x: u32): u32
contract exp2_f32_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function log2_f32_bits(x: u32): u32
contract log2_f32_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function sample2d_helper(ctx: *CpuWaveCtx, slot: u32, uv: *const u32, out_rgba: *u32)
contract sample2d_helper
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

// hydro: function barrier_nop(ctx: *CpuWaveCtx)
contract barrier_nop
	inputs    abi.arg0
	outputs   none
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function atomic_add_u32_helper(ctx: *CpuWaveCtx, slot: u32, byte_off: u32, val: u32): u32
contract atomic_add_u32_helper
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function atomic_cas_u32_helper(ctx: *CpuWaveCtx, slot: u32, byte_off: u32, cmp_new: *const u32): u32
contract atomic_cas_u32_helper
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _fetch_texel_rgba
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _wrap_coord
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, abi.ret0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// init_helpers(out: arg0)
align 4
init_helpers:
	do
		let out @ abi.arg0, t0 @ abi.t0
		addr.near @t0, sin_f32_bits
		mem64[out + CpuShaderHelpers.fn_sin_f32] = t0
		addr.near @t0, cos_f32_bits
		mem64[out + CpuShaderHelpers.fn_cos_f32] = t0
		addr.near @t0, exp2_f32_bits
		mem64[out + CpuShaderHelpers.fn_exp2_f32] = t0
		addr.near @t0, log2_f32_bits
		mem64[out + CpuShaderHelpers.fn_log2_f32] = t0
		addr.near @t0, sample2d_helper
		mem64[out + CpuShaderHelpers.fn_sample2d] = t0
		addr.near @t0, barrier_nop
		mem64[out + CpuShaderHelpers.fn_barrier] = t0
		addr.near @t0, atomic_add_u32_helper
		mem64[out + CpuShaderHelpers.fn_atomic_add] = t0
		addr.near @t0, atomic_cas_u32_helper
		mem64[out + CpuShaderHelpers.fn_atomic_cas] = t0
		ret
	end

// f16_to_f32_bits(h: arg0) -> u32 f32 bits (exact IEEE-754 binary16 -> binary32 incl. subnormals/inf/NaN)
align 4
f16_to_f32_bits:
	do
		let h @ abi.arg0, sign @ abi.arg1, exp @ abi.arg2
		let mant @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		h:32 &= 0xFFFF
		sign:32 = h:32
		sign:32 &= 0x8000
		sign:32 <<= 16
		exp:32 = h:32
		exp:32 >>= 10
		exp:32 &= 31
		mant:32 = h:32
		mant:32 &= 0x3FF
		if exp:32 == 0 then
			if mant:32 == 0 then
				res:32 = sign:32
				ret
			end
			// Subnormal: normalize mantissa
			exp:32 = 113
			t1:32 = mant:32
			t1:32 &= 0x400
			while t1:32 == 0 do
				mant:32 <<= 1
				exp:32 -= 1
				t1:32 = mant:32
				t1:32 &= 0x400
			end
			mant:32 &= 0x3FF
			exp:32 <<= 23
			mant:32 <<= 13
			res:32 = sign:32
			res:32 |= exp:32
			res:32 |= mant:32
			ret
		end
		if exp:32 == 31 then
			movi @t1:32, 0x7F800000
			mant:32 <<= 13
			res:32 = sign:32
			res:32 |= t1:32
			res:32 |= mant:32
			ret
		end
		exp:32 += 112
		exp:32 <<= 23
		mant:32 <<= 13
		res:32 = sign:32
		res:32 |= exp:32
		res:32 |= mant:32
		ret
	end

// f32_to_f16_bits(f_bits: arg0) -> u32 f16 bits (round-to-nearest-even, handles zero/subnormal/inf/NaN)
align 4
f32_to_f16_bits:
	do
		let x @ abi.arg0, sign @ abi.arg1, exp @ abi.arg2
		let mant @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		sign:32 = x:32
		sign:32 >>= 16
		sign:32 &= 0x8000
		exp:32 = x:32
		exp:32 >>= 23
		exp:32 &= 0xFF
		mant:32 = x:32
		mant:32 &= 0x7FFFFF
		if exp:32 == 255 then
			// Inf or NaN
			t1:32 = 0x7C00
			if mant:32 ~= 0 then
				mant:32 >>= 13
				if mant:32 == 0 then
					mant:32 = 1
				end
				t1:32 |= mant:32
			end
			res:32 = sign:32
			res:32 |= t1:32
			ret
		end
		if exp:32 <=u 112 then
			// Underflow / zero / subnormal
			if exp:32 <u 103 then
				res:32 = sign:32
				ret
			end
			mant:32 |= 0x800000
			t1:32 = 126
			t1:32 -= exp:32
			// Shift right by t1 (14..23)
			while t1:32 >u 0 do
				mant:32 >>= 1
				t1:32 -= 1
			end
			res:32 = sign:32
			res:32 |= mant:32
			ret
		end
		exp:32 -= 112
		if exp:32 >=u 31 then
			// Overflow -> Inf
			res:32 = sign:32
			res:32 |= 0x7C00
			ret
		end
		// Round-to-nearest-even on bit 12
		t1:32 = mant:32
		t1:32 += 0xFFF
		mant:32 >>= 13
		mant:32 &= 1
		t1:32 += mant:32
		t1:32 >>= 13
		exp:32 <<= 10
		res:32 = sign:32
		res:32 += exp:32
		res:32 += t1:32
		ret
	end

// Transcendental wrappers: exact f32 -> f64 -> std/math_f64 -> f32 (0.5 ULP across all 6 ABIs!)
align 4
sin_f32_bits:
	do
		frame save abi.lr, align 16
			if_arch aarch64
				fmov s0, w0
				fcvt d0, s0
			else
				if_abi win64
					movd xmm0, ecx
				else
					movd xmm0, edi
				end
				cvtss2sd xmm0, xmm0
			end
			invoke m64.sin_f64
			if_arch aarch64
				fcvt s0, d0
				fmov w0, s0
			else
				cvtsd2ss xmm0, xmm0
				movd eax, xmm0
			end
		end
		ret
	end

align 4
cos_f32_bits:
	do
		frame save abi.lr, align 16
			if_arch aarch64
				fmov s0, w0
				fcvt d0, s0
			else
				if_abi win64
					movd xmm0, ecx
				else
					movd xmm0, edi
				end
				cvtss2sd xmm0, xmm0
			end
			invoke m64.cos_f64
			if_arch aarch64
				fcvt s0, d0
				fmov w0, s0
			else
				cvtsd2ss xmm0, xmm0
				movd eax, xmm0
			end
		end
		ret
	end

align 4
exp2_f32_bits:
	do
		frame save abi.lr, align 16
			if_arch aarch64
				fmov s0, w0
				fcvt d0, s0
			else
				if_abi win64
					movd xmm0, ecx
				else
					movd xmm0, edi
				end
				cvtss2sd xmm0, xmm0
			end
			invoke m64.exp2_f64
			if_arch aarch64
				fcvt s0, d0
				fmov w0, s0
			else
				cvtsd2ss xmm0, xmm0
				movd eax, xmm0
			end
		end
		ret
	end

align 4
log2_f32_bits:
	do
		frame save abi.lr, align 16
			if_arch aarch64
				fmov s0, w0
				fcvt d0, s0
			else
				if_abi win64
					movd xmm0, ecx
				else
					movd xmm0, edi
				end
				cvtss2sd xmm0, xmm0
			end
			invoke m64.log2_f64
			if_arch aarch64
				fcvt s0, d0
				fmov w0, s0
			else
				cvtsd2ss xmm0, xmm0
				movd eax, xmm0
			end
		end
		ret
	end

// _fetch_texel_rgba(tex_desc: arg0, tx: arg1, ty: arg2, out_rgba_f32x4: arg3)
align 4
_fetch_texel_rgba:
	do
		let td @ abi.s0, out @ abi.s1, ptr @ abi.s2, fmt @ abi.s3, lane @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			td := a0
			out := a3
			ptr = mem64[td + CpuTexDesc.data_ptr]
			if ptr == 0 then
				t0:32 = 0
				mem32[out + 0] = t0:32
				mem32[out + 4] = t0:32
				mem32[out + 8] = t0:32
				movi @t0:32, 0x3F800000
				mem32[out + 12] = t0:32
				goto .done
			end
			t0:32 = mem32[td + CpuTexDesc.stride]
			t0 *= a2
			ptr += t0
			fmt:32 = mem32[td + CpuTexDesc.fmt]
			if fmt:32 == CPU_TEX_FMT_RGBA32F then
				a1 <<= 4
				ptr += a1
				t0:32 = mem32[ptr + 0]
				mem32[out + 0] = t0:32
				t0:32 = mem32[ptr + 4]
				mem32[out + 4] = t0:32
				t0:32 = mem32[ptr + 8]
				mem32[out + 8] = t0:32
				t0:32 = mem32[ptr + 12]
				mem32[out + 12] = t0:32
			elseif fmt:32 == CPU_TEX_FMT_RGBA16F then
				a1 <<= 3
				ptr += a1
				lane = 0
				while lane <u 4 do
					a0:32 = mem16[ptr + lane * 2]
					invoke f16_to_f32_bits
					mem32[out + lane * 4] = r0:32
					lane += 1
				end
			elseif fmt:32 == CPU_TEX_FMT_R8 then
				ptr += a1
				t0:32 = mem8[ptr]
				if_arch aarch64
					ucvtf s0, w9
					movi w10, 0x3B808081 // 1/255.0f
					fmov s1, w10
					fmul s0, s0, s1
					fmov w9, s0
				else
					cvtsi2ss xmm0, r10d
					movi r11d, 0x3B808081
					movd xmm1, r11d
					mulss xmm0, xmm1
					movd r10d, xmm0
				end
				mem32[out + 0] = t0:32
				t0:32 = 0
				mem32[out + 4] = t0:32
				mem32[out + 8] = t0:32
				movi @t0:32, 0x3F800000
				mem32[out + 12] = t0:32
			elseif fmt:32 == CPU_TEX_FMT_R32U then
				a1 <<= 2
				ptr += a1
				t0:32 = mem32[ptr]
				mem32[out + 0] = t0:32
				t0:32 = 0
				mem32[out + 4] = t0:32
				mem32[out + 8] = t0:32
				movi @t0:32, 0x3F800000
				mem32[out + 12] = t0:32
			elseif fmt:32 == CPU_TEX_FMT_R32F then
				a1 <<= 2
				ptr += a1
				t0:32 = mem32[ptr]
				mem32[out + 0] = t0:32
				t0:32 = 0
				mem32[out + 4] = t0:32
				mem32[out + 8] = t0:32
				movi @t0:32, 0x3F800000
				mem32[out + 12] = t0:32
			else
				// CPU_TEX_FMT_RGBA8 / BGRA8 / RGBA8_SRGB: u8 -> f32 / 255.0
				a1 <<= 2
				ptr += a1
				lane = 0
				while lane <u 4 do
					t0:32 = mem8[ptr + lane]
					if_arch aarch64
						ucvtf s0, w9
						movi w10, 0x3B808081 // 1/255.0f
						fmov s1, w10
						fmul s0, s0, s1
						fmov w9, s0
					else
						cvtsi2ss xmm0, r10d
						movi r11d, 0x3B808081
						movd xmm1, r11d
						mulss xmm0, xmm1
						movd r10d, xmm0
					end
					mem32[out + lane * 4] = t0:32
					lane += 1
				end
				if fmt:32 == CPU_TEX_FMT_BGRA8 then
					t0:32 = mem32[out + 0]
					t1:32 = mem32[out + 8]
					mem32[out + 0] = t1:32
					mem32[out + 8] = t0:32
				elseif fmt:32 == CPU_TEX_FMT_RGBA8_SRGB then
					// Accurate sRGB -> linear cubic on RGB (alpha stays linear): c*(c*(c*0.305306011+0.682171111)+0.012522878)
					lane = 0
					while lane <u 3 do
						t0:32 = mem32[out + lane * 4]
						if_arch aarch64
							fmov s0, w9
							movi w10, 0x3E9C512D
							fmov s1, w10
							movi w10, 0x3F2EA2C4
							fmov s2, w10
							fmadd s1, s0, s1, s2
							movi w10, 0x3C4D2CA0
							fmov s2, w10
							fmadd s1, s0, s1, s2
							fmul s0, s0, s1
							fmov w9, s0
						else
							movd xmm0, r10d
							movi r11d, 0x3E9C512D
							movd xmm1, r11d
							mulss xmm1, xmm0
							movi r11d, 0x3F2EA2C4
							movd xmm2, r11d
							addss xmm1, xmm2
							mulss xmm1, xmm0
							movi r11d, 0x3C4D2CA0
							movd xmm2, r11d
							addss xmm1, xmm2
							mulss xmm0, xmm1
							movd r10d, xmm0
						end
						mem32[out + lane * 4] = t0:32
						lane += 1
					end
				end
			end
			.done:
		end
		ret
	end

// _wrap_coord(x: arg0 i32, dim: arg1 u32, flg: arg2 u32) -> u32 in [0, dim-1]
align 4
_wrap_coord:
	do
		let x @ abi.arg0, dim @ abi.arg1, flg @ abi.arg2
		let t0 @ abi.t0, res @ abi.ret0
		t0:32 = flg:32
		t0:32 &= CPU_TEX_WRAP_CLAMP
		if t0:32 ~= 0 then
			if x:32 <s 0 then
				res:32 = 0
			elseif x:32 >=s dim:32 then
				res:32 = dim:32
				res:32 -= 1
			else
				res:32 = x:32
			end
			ret
		end
		// Repeat modulo dim (exact for any signed i32)
		if_arch aarch64
			sxtw x0, w0
			mov w1, w1
			sdiv x9, x0, x1
			msub x0, x9, x1, x0
			cmp x0, 0
			b.ge .wc_ok
			add x0, x0, x1
			.wc_ok:
		else
			if_abi win64
				movsxd rax, ecx
				mov r10d, edx
				cqo
				idiv r10
				mov rax, rdx
				test rax, rax
				jns .wc_ok
				add rax, r10
				.wc_ok:
			else
				movsxd rax, edi
				mov r10d, esi
				cqo
				idiv r10
				mov rax, rdx
				test rax, rax
				jns .wc_ok
				add rax, r10
				.wc_ok:
			end
		end
		ret
	end

// sample2d_helper(ctx: arg0, slot: arg1, uv_ptr: arg2, out_rgba: arg3)
// Bilinear texture filter supporting RGBA8 / RGBA16F / RGBA32F with repeat or clamp-to-edge!
align 4
sample2d_helper:
	do
		let td @ abi.s0, out @ abi.s1, w @ abi.s2, h @ abi.s3, flg @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(c00: u32[4], c10: u32[4], c01: u32[4], c11: u32[4], fx: u32, fy: u32, x0: u32, x1: u32, y0: u32, y1: u32, u_b: u32, v_b: u32, wf: u32, hf: u32), align 16
			out := a3
			if a1:32 >=u 4 then
				goto .zero
			end
			t0 = mem64[a0 + CpuWaveCtx.tex_descs]
			if t0 == 0 then
				goto .zero
			end
			// td = tex_descs + slot * 48
			t1 := a1
			t1 <<= 5
			a1 <<= 4
			t1 += a1
			td := t0
			td += t1
			w:32 = mem32[td + CpuTexDesc.width]
			h:32 = mem32[td + CpuTexDesc.height]
			if w:32 == 0 then
				goto .zero
			end
			if h:32 == 0 then
				goto .zero
			end
			flg:32 = mem32[td + CpuTexDesc.flags]
			t0:32 = mem32[a2 + 0]
			mem32[stack + frame.u_b] = t0:32
			t0:32 = mem32[a2 + 4]
			mem32[stack + frame.v_b] = t0:32
			mem32[stack + frame.wf] = w:32
			mem32[stack + frame.hf] = h:32

			// Fast 1-texel nearest-neighbor path when CPU_TEX_FILTER_NEAREST (bit 1) is set
			t0:32 = flg:32
			t0:32 &= CPU_TEX_FILTER_NEAREST
			if t0:32 ~= 0 then
				if_arch aarch64
					ldr w9, [sp, frame.u_b]
					fmov s0, w9
					ldr w10, [sp, frame.wf]
					ucvtf s1, w10
					fmul s0, s0, s1
					frintm s3, s0
					fcvtzs w9, s3
					str w9, [sp, frame.x0]

					ldr w9, [sp, frame.v_b]
					fmov s0, w9
					ldr w10, [sp, frame.hf]
					ucvtf s1, w10
					fmul s0, s0, s1
					frintm s3, s0
					fcvtzs w9, s3
					str w9, [sp, frame.y0]
				else
					mov r10d, dword [rsp + frame.u_b]
					movd xmm0, r10d
					mov r11d, dword [rsp + frame.wf]
					cvtsi2ss xmm1, r11d
					mulss xmm0, xmm1
					cvttss2si r10d, xmm0
					cvtsi2ss xmm3, r10d
					ucomiss xmm3, xmm0
					jbe .x64_nfx_ok
					sub r10d, 1
					.x64_nfx_ok:
					mov dword [rsp + frame.x0], r10d

					mov r10d, dword [rsp + frame.v_b]
					movd xmm0, r10d
					mov r11d, dword [rsp + frame.hf]
					cvtsi2ss xmm1, r11d
					mulss xmm0, xmm1
					cvttss2si r10d, xmm0
					cvtsi2ss xmm3, r10d
					ucomiss xmm3, xmm0
					jbe .x64_nfy_ok
					sub r10d, 1
					.x64_nfy_ok:
					mov dword [rsp + frame.y0], r10d
				end
				a0:32 = mem32[stack + frame.x0]
				a1:32 = w:32
				a2:32 = flg:32
				invoke _wrap_coord
				mem32[stack + frame.x0] = r0:32

				a0:32 = mem32[stack + frame.y0]
				a1:32 = h:32
				a2:32 = flg:32
				invoke _wrap_coord
				a2:32 = r0:32
				a0 := td
				a1:32 = mem32[stack + frame.x0]
				a3 := out
				invoke _fetch_texel_rgba
				goto .done
			end

			// Compute texel coords + bilinear weights (u * w - 0.5, v * h - 0.5)
			if_arch aarch64
				ldr w9, [sp, frame.u_b]
				fmov s0, w9
				ldr w10, [sp, frame.wf]
				ucvtf s1, w10
				fmul s0, s0, s1
				movi w9, 0x3F000000     // 0.5f
				fmov s2, w9
				fsub s0, s0, s2
				frintm s3, s0           // floor
				fsub s4, s0, s3         // fx = u*w - 0.5 - floor
				fmov w9, s4
				str w9, [sp, frame.fx]
				fcvtzs w9, s3           // ix0 (signed)
				str w9, [sp, frame.x0]

				ldr w9, [sp, frame.v_b]
				fmov s0, w9
				ldr w10, [sp, frame.hf]
				ucvtf s1, w10
				fmul s0, s0, s1
				fsub s0, s0, s2
				frintm s3, s0
				fsub s4, s0, s3         // fy
				fmov w9, s4
				str w9, [sp, frame.fy]
				fcvtzs w9, s3           // iy0 (signed)
				str w9, [sp, frame.y0]
			else
				// SSE2 floor (works on every x86-64 CPU without SSE4.1)
				mov r10d, dword [rsp + frame.u_b]
				movd xmm0, r10d
				mov r11d, dword [rsp + frame.wf]
				cvtsi2ss xmm1, r11d
				mulss xmm0, xmm1
				movi r10d, 0x3F000000
				movd xmm2, r10d
				subss xmm0, xmm2
				cvttss2si r10d, xmm0
				cvtsi2ss xmm3, r10d
				ucomiss xmm3, xmm0
				jbe .x64_flx_ok
				sub r10d, 1
				cvtsi2ss xmm3, r10d
				.x64_flx_ok:
				subss xmm0, xmm3
				movd r11d, xmm0
				mov dword [rsp + frame.fx], r11d
				mov dword [rsp + frame.x0], r10d

				mov r10d, dword [rsp + frame.v_b]
				movd xmm0, r10d
				mov r11d, dword [rsp + frame.hf]
				cvtsi2ss xmm1, r11d
				mulss xmm0, xmm1
				subss xmm0, xmm2
				cvttss2si r10d, xmm0
				cvtsi2ss xmm3, r10d
				ucomiss xmm3, xmm0
				jbe .x64_fly_ok
				sub r10d, 1
				cvtsi2ss xmm3, r10d
				.x64_fly_ok:
				subss xmm0, xmm3
				movd r11d, xmm0
				mov dword [rsp + frame.fy], r11d
				mov dword [rsp + frame.y0], r10d
			end

			// Wrap or clamp x0, x1 in [0, w-1] and y0, y1 in [0, h-1]
			t0:32 = mem32[stack + frame.x0]
			t1:32 = t0:32
			t1:32 += 1
			mem32[stack + frame.x1] = t1:32
			a0:32 = t0:32
			a1:32 = w:32
			a2:32 = flg:32
			invoke _wrap_coord
			mem32[stack + frame.x0] = r0:32

			a0:32 = mem32[stack + frame.x1]
			a1:32 = w:32
			a2:32 = flg:32
			invoke _wrap_coord
			mem32[stack + frame.x1] = r0:32

			t0:32 = mem32[stack + frame.y0]
			t1:32 = t0:32
			t1:32 += 1
			mem32[stack + frame.y1] = t1:32
			a0:32 = t0:32
			a1:32 = h:32
			a2:32 = flg:32
			invoke _wrap_coord
			mem32[stack + frame.y0] = r0:32

			a0:32 = mem32[stack + frame.y1]
			a1:32 = h:32
			a2:32 = flg:32
			invoke _wrap_coord
			mem32[stack + frame.y1] = r0:32

			// Fetch 4 corners c00, c10, c01, c11
			a0 := td
			a1:32 = mem32[stack + frame.x0]
			a2:32 = mem32[stack + frame.y0]
			addr_stack @a3, frame.c00
			invoke _fetch_texel_rgba

			a0 := td
			a1:32 = mem32[stack + frame.x1]
			a2:32 = mem32[stack + frame.y0]
			addr_stack @a3, frame.c10
			invoke _fetch_texel_rgba

			a0 := td
			a1:32 = mem32[stack + frame.x0]
			a2:32 = mem32[stack + frame.y1]
			addr_stack @a3, frame.c01
			invoke _fetch_texel_rgba

			a0 := td
			a1:32 = mem32[stack + frame.x1]
			a2:32 = mem32[stack + frame.y1]
			addr_stack @a3, frame.c11
			invoke _fetch_texel_rgba

			// Bilinear blend across all 4 channels (R, G, B, A)
			t0 := out
			if_arch aarch64
				add x10, sp, frame.c00
				ldr q0, [x10]            // c00
				add x10, sp, frame.c10
				ldr q1, [x10]            // c10
				add x10, sp, frame.c01
				ldr q2, [x10]            // c01
				add x10, sp, frame.c11
				ldr q3, [x10]            // c11
				ldr w10, [sp, frame.fx]
				dup v4.4s, w10           // fx
				ldr w11, [sp, frame.fy]
				dup v5.4s, w11           // fy
				fsub v1.4s, v1.4s, v0.4s
				fmla v0.4s, v1.4s, v4.4s // top = c00 + (c10 - c00) * fx
				fsub v3.4s, v3.4s, v2.4s
				fmla v2.4s, v3.4s, v4.4s // bot = c01 + (c11 - c01) * fx
				fsub v2.4s, v2.4s, v0.4s
				fmla v0.4s, v2.4s, v5.4s // res = top + (bot - top) * fy
				str q0, [x9]             // out (abi.t0 = x9)
			else
				movups xmm0, [rsp + frame.c00]
				movups xmm1, [rsp + frame.c10]
				movups xmm2, [rsp + frame.c01]
				movups xmm3, [rsp + frame.c11]
				movss xmm4, dword [rsp + frame.fx]
				shufps xmm4, xmm4, 0
				movss xmm5, dword [rsp + frame.fy]
				shufps xmm5, xmm5, 0
				subps xmm1, xmm0
				mulps xmm1, xmm4
				addps xmm0, xmm1
				subps xmm3, xmm2
				mulps xmm3, xmm4
				addps xmm2, xmm3
				subps xmm2, xmm0
				mulps xmm2, xmm5
				addps xmm0, xmm2
				movups [r10], xmm0
			end
			goto .done

			.zero:
			t0:32 = 0
			mem32[out + 0] = t0:32
			mem32[out + 4] = t0:32
			mem32[out + 8] = t0:32
			movi @t0:32, 0x3F800000
			mem32[out + 12] = t0:32

			.done:
		end
		ret
	end

// barrier_nop(ctx: arg0)
align 4
barrier_nop:
	do
		ret
	end

// atomic_add_u32_helper(ctx: arg0, slot: arg1, byte_off: arg2, val: arg3) -> old u32
align 4
atomic_add_u32_helper:
	do
		let ctx @ abi.arg0, slot @ abi.arg1, off @ abi.arg2, val @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if slot:32 >=u 4 then
			res:32 = 0
			ret
		end
		t0 = mem64[ctx + CpuWaveCtx.buf_sizes]
		if t0 == 0 then
			res:32 = 0
			ret
		end
		t1 = mem64[t0 + slot * 8]
		off:32 &= 0xFFFFFFFC
		t0 := off
		t0 += 4
		if t0 >u t1 then
			res:32 = 0
			ret
		end
		t0 = mem64[ctx + CpuWaveCtx.buf_ptrs]
		t0 = mem64[t0 + slot * 8]
		if t0 == 0 then
			res:32 = 0
			ret
		end
		t0 += off
		if_arch aarch64
			.aa_lp:
			ldaxr w0, [x9]
			add w10, w0, w3
			stlxr w1, w10, [x9]
			cbnz w1, .aa_lp
		else
			if_abi win64
				mov eax, r9d
				lock xadd dword [r10], eax
			else
				mov eax, ecx
				lock xadd dword [r10], eax
			end
		end
		ret
	end

// atomic_cas_u32_helper(ctx: arg0, slot: arg1, byte_off: arg2, cmp_new_ptr: arg3) -> old u32
align 4
atomic_cas_u32_helper:
	do
		let ctx @ abi.arg0, slot @ abi.arg1, off @ abi.arg2, cn @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if slot:32 >=u 4 then
			res:32 = 0
			ret
		end
		t0 = mem64[ctx + CpuWaveCtx.buf_sizes]
		if t0 == 0 then
			res:32 = 0
			ret
		end
		t1 = mem64[t0 + slot * 8]
		off:32 &= 0xFFFFFFFC
		t0 := off
		t0 += 4
		if t0 >u t1 then
			res:32 = 0
			ret
		end
		t0 = mem64[ctx + CpuWaveCtx.buf_ptrs]
		t0 = mem64[t0 + slot * 8]
		if t0 == 0 then
			res:32 = 0
			ret
		end
		t0 += off
		if_arch aarch64
			ldr w1, [x3, 0]       // expected
			ldr w2, [x3, 4]       // desired
			.ac_lp:
			ldaxr w0, [x9]
			cmp w0, w1
			b.ne .ac_done
			stlxr w10, w2, [x9]
			cbnz w10, .ac_lp
			.ac_done:
		else
			if_abi win64
				mov eax, dword [r9 + 0]
				mov r11d, dword [r9 + 4]
				lock cmpxchg dword [r10], r11d
			else
				mov eax, dword [rcx + 0]
				mov r11d, dword [rcx + 4]
				lock cmpxchg dword [r10], r11d
			end
		end
		ret
	end

end

// Composable region emitting math_f64 + cpu helpers
region helpers, align=16
	emit m64.text
	emit m64.rodata
	emit text
end
