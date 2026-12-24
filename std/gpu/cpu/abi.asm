// std/gpu/cpu/abi.asm — Layer 1: Shared CPU SIMD Wave Execution ABI & Freestanding Shader Helpers
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero OS imports, zero syscalls, zero hidden globals, 0 bytes emitted on import, pin-safe.
// Shared by BOTH AOT CPU SIMD lowerers (cpu_x64_sse2, cpu_x64_avx2, cpu_a64_neon)
// AND the 92-opcode ShaderIr 2x2-quad fallback interpreter (std/bifrost/drivers/cpu_interp.asm).

module_version 1, 0, 0

import "std/math/float64.asm" as m64
import "std/math/f64_bits.asm" as fb
import "../../mem.asm" as smem
import "std/image/tex_codec.asm" as tcodec

// ---- CPU Wave ISA Constants ----
CPU_ISA_NONE = 0 // advise:ignore enum-opportunity
CPU_ISA_SSE2 = 1 // 4-wide 128-bit x86-64 SSE2 (one 2x2 quad per wave)
CPU_ISA_AVX2 = 2 // 8-wide 256-bit x86-64 AVX2 + FMA3 (two 2x2 quads per wave)
CPU_ISA_NEON = 3 // 4-wide 128-bit AArch64 NEON (one 2x2 quad per wave)

CPU_WAVE_4 = 4
CPU_WAVE_8 = 8

// ---- Texture Formats & Sampler Flags ----
CPU_TEX_FMT_RGBA8         = 0 // advise:ignore enum-opportunity
CPU_TEX_FMT_RGBA16F       = 1
CPU_TEX_FMT_RGBA32F       = 2
CPU_TEX_FMT_BGRA8         = 3
CPU_TEX_FMT_R8            = 4
CPU_TEX_FMT_R32U          = 5
CPU_TEX_FMT_R32F          = 6
CPU_TEX_FMT_RGBA8_SRGB    = 7
CPU_TEX_FMT_BC1           = 8
CPU_TEX_FMT_BC1_SRGB      = 9
CPU_TEX_FMT_BC3           = 10
CPU_TEX_FMT_BC3_SRGB      = 11
CPU_TEX_FMT_BC4           = 12
CPU_TEX_FMT_BC5           = 13
CPU_TEX_FMT_BC7           = 14
CPU_TEX_FMT_BC7_SRGB      = 15
CPU_TEX_FMT_ASTC_4X4      = 16
CPU_TEX_FMT_ASTC_4X4_SRGB = 17

CPU_TEX_WRAP_REPEAT    = 0
CPU_TEX_WRAP_CLAMP     = 1
CPU_TEX_FILTER_NEAREST = 2

// ---- Texture Descriptor (48 bytes, 8-byte aligned) ----
struct CpuTexDesc, layout=c
	data_ptr:   u64 // +0:  host pointer to texel data (mip 0 base; contiguous 16B-aligned mip chain)
	width:      u32 // +8:  width in texels (mip 0)
	height:     u32 // +12: height in texels (mip 0)
	stride:     u32 // +16: row stride in bytes (mip 0)
	fmt:        u32 // +20: CPU_TEX_FMT_*
	flags:      u32 // +24: bit0=CLAMP, bit1=MIN_NEAREST, [3:2]=MIP_F, [6:4]=ANISO, [8:7]=MAG
	mip_levels: u32 // +28: mip count (0 or 1 = single mip)
	depth:      u32 // +32: volume depth in slices (0 or 1 = 2D)
	slice_pitch: u32 // +36: bytes between slices (pitch * height for 3D)
	_rsv1:      u64 // +40
end
assert CpuTexDesc.SIZE == 48
assert CpuTexDesc.depth == 32
assert CpuTexDesc.slice_pitch == 36

// ---- Helper Function Vtable (112 bytes, 8-byte aligned, PIC-safe) ----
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
	fn_sample2d_lod:  u64 // +64: (CpuWaveCtx*, tex_slot: u32, uv_grad_f32x6_ptr: *const u32, out_rgba_f32x4: *u32)
	fn_f16_to_f32:    u64 // +72: (u32 h_bits) -> u32 f32_bits
	fn_f32_to_f16:    u64 // +80: (u32 f32_bits) -> u32 h_bits
	fn_bda_load:      u64 // +88: (CpuWaveCtx*, va: u64) -> u32 val
	fn_bda_store:     u64 // +96: (CpuWaveCtx*, va: u64, val: u32)
	fn_image_store:   u64 // +104: (CpuWaveCtx*, slot_count: u32, xy_packed: u64, val_ptr: *const u32)
end
assert CpuShaderHelpers.SIZE == 112

// ---- Wave Execution Context (128 bytes, 16-byte aligned) ----
// Passed in abi.arg0 to every AOT CPU SIMD shader and to cpu_interp.exec_wave.
// 4-wide SoA layout: vreg[r] = vregs + r * 16 (4 x u32/f32: lane 0=(x,y), 1=(x+1,y), 2=(x,y+1), 3=(x+1,y+1))
// 8-wide SoA layout: vreg[r] = vregs + r * 32 (8 x u32/f32: quad0 lanes 0..3, quad1 lanes 4..7)
struct CpuWaveCtx, layout=c
	vregs:       u64 // +0:   SoA vreg file (16B/32B aligned)
	exec_mask:   u64 // +8:   active lane bitmask (bits 0..3 or 0..7)
	alive_mask:  u64 // +16:  live pixel mask (cleared by SH_OP_DISCARD)
	uniforms:    u64 // +24:  ptr to u32[64] scalar uniform words
	buf_ptrs:    u64 // +32:  ptr to u64[8] storage buffer host pointers
	buf_sizes:   u64 // +40:  ptr to u64[8] storage buffer byte sizes
	shared_ptr:  u64 // +48:  ptr to workgroup shared memory (LDS)
	shared_size: u64 // +56:  LDS byte size
	tex_descs:   u64 // +64:  ptr to CpuTexDesc[16]
	sys_vals:    u64 // +72:  SoA sysvals: u32[SH_SYS_COUNT][wave_width]
	bary_vals:   u64 // +80:  SoA varyings: f32[16][wave_width]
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
	stack_max 512
	stack_net 0
end

// hydro: function sample2d_lod_helper(ctx: *CpuWaveCtx, slot: u32, uv_grad: *const u32, out_rgba: *u32)
contract sample2d_lod_helper
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end

// hydro: function sample3d_rgba_f32(tex_desc: *const CpuTexDesc, u: f32, v: f32, w: f32, out_rgba: *f32)
if_abi win64_x64
	contract sample3d_rgba_f32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end
else
	contract sample3d_rgba_f32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end
end

contract _sample_desc_2d
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 448
	stack_net 0
end

contract _sample_mip_idx
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 592
	stack_net 0
end

contract _sample_at_lod
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 784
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
	stack_max 240
	stack_net 0
end

contract _wrap_coord
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, abi.ret0, flags
	stack_max 0
	stack_net 0
end

// hydro: function bda_load_u32_helper(ctx: *CpuWaveCtx, va: u64): u32
contract bda_load_u32_helper
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function bda_store_u32_helper(ctx: *CpuWaveCtx, va: u64, val: u32)
contract bda_store_u32_helper
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function cpu_image_store(ctx: *CpuWaveCtx, slot_count: u32, xy_packed: u64, val_ptr: *const u32)
contract cpu_image_store
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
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
		addr.near @t0, sample2d_lod_helper
		mem64[out + CpuShaderHelpers.fn_sample2d_lod] = t0
		addr.near @t0, f16_to_f32_bits
		mem64[out + CpuShaderHelpers.fn_f16_to_f32] = t0
		addr.near @t0, f32_to_f16_bits
		mem64[out + CpuShaderHelpers.fn_f32_to_f16] = t0
		addr.near @t0, bda_load_u32_helper
		mem64[out + CpuShaderHelpers.fn_bda_load] = t0
		addr.near @t0, bda_store_u32_helper
		mem64[out + CpuShaderHelpers.fn_bda_store] = t0
		addr.near @t0, cpu_image_store
		mem64[out + CpuShaderHelpers.fn_image_store] = t0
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(req: tcodec.TexBlockDecodeReq, rgba: u8[64], lx: u32, ly: u32, is_srgb: u32), align 16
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
			fmt:32 = mem32[td + CpuTexDesc.fmt]
			if fmt:32 >=u CPU_TEX_FMT_BC1 then
				// 4x4 block-compressed formats: BC1/BC3/BC4/BC5/BC7 + ASTC_4X4 (linear & sRGB)
				// Map fmt -> bpe (t0), codec_fmt (t1), is_srgb (lane)
				lane:32 = 0
				if fmt:32 == CPU_TEX_FMT_BC1 then
					t0:32 = 8
					t1:32 = 1
				elseif fmt:32 == CPU_TEX_FMT_BC1_SRGB then
					t0:32 = 8
					t1:32 = 1
					lane:32 = 1
				elseif fmt:32 == CPU_TEX_FMT_BC3 then
					t0:32 = 16
					t1:32 = 3
				elseif fmt:32 == CPU_TEX_FMT_BC3_SRGB then
					t0:32 = 16
					t1:32 = 3
					lane:32 = 1
				elseif fmt:32 == CPU_TEX_FMT_BC4 then
					t0:32 = 8
					t1:32 = 4
				elseif fmt:32 == CPU_TEX_FMT_BC5 then
					t0:32 = 16
					t1:32 = 5
				elseif fmt:32 == CPU_TEX_FMT_BC7 then
					t0:32 = 16
					t1:32 = 7
				elseif fmt:32 == CPU_TEX_FMT_BC7_SRGB then
					t0:32 = 16
					t1:32 = 7
					lane:32 = 1
				elseif fmt:32 == CPU_TEX_FMT_ASTC_4X4 then
					t0:32 = 16
					t1:32 = 8
				elseif fmt:32 == CPU_TEX_FMT_ASTC_4X4_SRGB then
					t0:32 = 16
					t1:32 = 8
					lane:32 = 1
				else
					t0:32 = 0
					mem32[out + 0] = t0:32
					mem32[out + 4] = t0:32
					mem32[out + 8] = t0:32
					movi @t0:32, 0x3F800000
					mem32[out + 12] = t0:32
					goto .done
				end
				mem32[stack + frame.is_srgb] = lane:32
				mem16[stack + frame.req + tcodec.TexBlockDecodeReq.fmt] = t1:32
				mem64[stack + frame.req + tcodec.TexBlockDecodeReq.blocks_len] = t0
				// Save local 4x4 texel coords (lx = tx & 3, ly = ty & 3)
				t1:32 = a1:32
				t1:32 &= 3
				mem32[stack + frame.lx] = t1:32
				t1:32 = a2:32
				t1:32 &= 3
				mem32[stack + frame.ly] = t1:32
				// Block pointer = data_ptr + (ty >> 2) * stride + (tx >> 2) * bpe
				a1:32 >>= 2
				a2:32 >>= 2
				t1:32 = mem32[td + CpuTexDesc.stride]
				t1 *= a2
				ptr += t1
				a1 *= t0
				ptr += a1
				mem64[stack + frame.req + tcodec.TexBlockDecodeReq.blocks] = ptr
				addr_stack @t0, frame.rgba
				mem64[stack + frame.req + tcodec.TexBlockDecodeReq.dst_rgba] = t0
				t0 = 64
				mem64[stack + frame.req + tcodec.TexBlockDecodeReq.dst_cap] = t0
				t0:32 = 4
				mem32[stack + frame.req + tcodec.TexBlockDecodeReq.width] = t0:32
				mem32[stack + frame.req + tcodec.TexBlockDecodeReq.height] = t0:32
				t0:32 = 0
				mem16[stack + frame.req + tcodec.TexBlockDecodeReq._pad0] = t0:32
				mem32[stack + frame.req + tcodec.TexBlockDecodeReq._pad1] = t0:32
				addr_stack @a0, frame.req
				invoke tcodec.decode_blocks
				if r0 <s 0 then
					t0:32 = 0
					mem32[out + 0] = t0:32
					mem32[out + 4] = t0:32
					mem32[out + 8] = t0:32
					movi @t0:32, 0x3F800000
					mem32[out + 12] = t0:32
					goto .done
				end
				// Extract RGBA8 texel at (ly * 4 + lx) * 4 and convert u8 -> f32 / 255.0
				t0:32 = mem32[stack + frame.ly]
				t0:32 <<= 2
				t1:32 = mem32[stack + frame.lx]
				t0:32 += t1:32
				t0:32 <<= 2
				addr_stack @ptr, frame.rgba
				ptr += t0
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
				if fmt:32 == CPU_TEX_FMT_BC4 then
					// Match hardware BC4 DST_SEL: (R, 0, 0, 1)
					t0:32 = 0
					mem32[out + 4] = t0:32
					mem32[out + 8] = t0:32
					movi @t0:32, 0x3F800000
					mem32[out + 12] = t0:32
				elseif fmt:32 == CPU_TEX_FMT_BC5 then
					// Match hardware BC5 DST_SEL: (R, G, 0, 1)
					t0:32 = 0
					mem32[out + 8] = t0:32
					movi @t0:32, 0x3F800000
					mem32[out + 12] = t0:32
				else
					t0:32 = mem32[stack + frame.is_srgb]
					if t0:32 ~= 0 then
						// Accurate sRGB -> linear cubic on RGB (alpha stays linear)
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
				goto .done
			end
			t0:32 = mem32[td + CpuTexDesc.stride]
			t0 *= a2
			ptr += t0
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

// _sample_desc_2d(td: arg0, uv_ptr: arg1, out_rgba: arg2)
// Bilinear / nearest texture filter on a single mip level (all 8 CPU formats, repeat/clamp).
align 4
_sample_desc_2d:
	do
		let td @ abi.s0, out @ abi.s1, w @ abi.s2, h @ abi.s3, flg @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(c00: u32[4], c10: u32[4], c01: u32[4], c11: u32[4], fx: u32, fy: u32, x0: u32, x1: u32, y0: u32, y1: u32, u_b: u32, v_b: u32, wf: u32, hf: u32), align 16
			td := a0
			out := a2
			w:32 = mem32[td + CpuTexDesc.width]
			h:32 = mem32[td + CpuTexDesc.height]
			if w:32 == 0 then
				goto .zero
			end
			if h:32 == 0 then
				goto .zero
			end
			flg:32 = mem32[td + CpuTexDesc.flags]
			t0:32 = mem32[a1 + 0]
			mem32[stack + frame.u_b] = t0:32
			t0:32 = mem32[a1 + 4]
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
				movi w9, 0x3F000000 // 0.5f
				fmov s2, w9
				fsub s0, s0, s2
				frintm s3, s0 // floor
				fsub s4, s0, s3 // fx = u*w - 0.5 - floor
				fmov w9, s4
				str w9, [sp, frame.fx]
				fcvtzs w9, s3 // ix0 (signed)
				str w9, [sp, frame.x0]

				ldr w9, [sp, frame.v_b]
				fmov s0, w9
				ldr w10, [sp, frame.hf]
				ucvtf s1, w10
				fmul s0, s0, s1
				fsub s0, s0, s2
				frintm s3, s0
				fsub s4, s0, s3 // fy
				fmov w9, s4
				str w9, [sp, frame.fy]
				fcvtzs w9, s3 // iy0 (signed)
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
				ldr q0, [x10] // c00
				add x10, sp, frame.c10
				ldr q1, [x10] // c10
				add x10, sp, frame.c01
				ldr q2, [x10] // c01
				add x10, sp, frame.c11
				ldr q3, [x10] // c11
				ldr w10, [sp, frame.fx]
				dup v4.4s, w10 // fx
				ldr w11, [sp, frame.fy]
				dup v5.4s, w11 // fy
				fsub v1.4s, v1.4s, v0.4s
				fmla v0.4s, v1.4s, v4.4s // top = c00 + (c10 - c00) * fx
				fsub v3.4s, v3.4s, v2.4s
				fmla v2.4s, v3.4s, v4.4s // bot = c01 + (c11 - c01) * fx
				fsub v2.4s, v2.4s, v0.4s
				fmla v0.4s, v2.4s, v5.4s // res = top + (bot - top) * fy
				str q0, [x9] // out (abi.t0 = x9)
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

// sample3d_rgba_f32(tex_desc: arg0, u: arg1, v: arg2, w: arg3, out_rgba: arg4)
// Trilinear 3D sampler: 8-tap hardware-equivalent across RGBA8/RGBA32F/R32F/BGRA8/R8/RGBA16F with CLAMP/REPEAT.
align 4
sample3d_rgba_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let out @ abi.s0, td @ abi.s1, ub @ abi.s2, vb @ abi.s3, wb @ abi.s4
		if_abi win64_x64
			mov @t0, [rsp + 40]
		elseif_arch x86_64
			mov @t0, r8
		elseif_arch aarch64
			mov @t0, x4
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d0: CpuTexDesc, d1: CpuTexDesc, uv: u32[2], c0: u32[4], c1: u32[4], ub: u32, vb: u32, wb: u32, z0: u32, z1: u32, fz: u32, flags: u32, depth: u32, spitch: u64, nearest: u32), align 16
			out := t0
			td := a0
			ub := a1
			vb := a2
			wb := a3
			if td == 0 then
				goto .zero
			end
			if out == 0 then
				goto .done
			end
			t0:32 = mem32[td + CpuTexDesc.width]
			if t0:32 == 0 then
				goto .zero
			end
			t0:32 = mem32[td + CpuTexDesc.height]
			if t0:32 == 0 then
				goto .zero
			end
			t0:32 = mem32[td + CpuTexDesc.depth]
			if t0:32 == 0 then
				t0:32 = 1
			end
			mem32[stack + frame.depth] = t0:32
			t0:32 = mem32[td + CpuTexDesc.flags]
			mem32[stack + frame.flags] = t0:32
			t0:32 &= CPU_TEX_FILTER_NEAREST
			if t0:32 ~= 0 then
				t0:32 = 1
			else
				t0:32 = 0
			end
			mem32[stack + frame.nearest] = t0:32
			mem32[stack + frame.ub] = ub:32
			mem32[stack + frame.vb] = vb:32
			mem32[stack + frame.wb] = wb:32
			mem32[stack + frame.uv + 0] = ub:32
			mem32[stack + frame.uv + 4] = vb:32

			// Guard null data_ptr before adding z * slice_pitch
			t0 = mem64[td + CpuTexDesc.data_ptr]
			if t0 == 0 then
				goto .zero
			end

			// slice_pitch = td.slice_pitch or stride * height (64-bit math)
			t0:32 = mem32[td + CpuTexDesc.slice_pitch]
			if t0:32 == 0 then
				t0:32 = mem32[td + CpuTexDesc.stride]
				t1:32 = mem32[td + CpuTexDesc.height]
				t0 *= t1
			end
			mem64[stack + frame.spitch] = t0
			if t0 == 0 then
				goto .zero
			end

			// Compute z0/fz (nearest: floor(w*depth), fz=0; linear: floor(w*depth - 0.5))
			t0:32 = mem32[stack + frame.nearest]
			if t0:32 ~= 0 then
				if_arch aarch64
					ldr w9, [sp, frame.wb]
					fmov s0, w9
					ldr w10, [sp, frame.depth]
					ucvtf s1, w10
					fmul s0, s0, s1
					frintm s3, s0
					fcvtzs w9, s3
					str w9, [sp, frame.z0]
				else
					mov r10d, dword [rsp + frame.wb]
					movd xmm0, r10d
					mov r11d, dword [rsp + frame.depth]
					cvtsi2ss xmm1, r11d
					mulss xmm0, xmm1
					cvttss2si r10d, xmm0
					cvtsi2ss xmm3, r10d
					ucomiss xmm3, xmm0
					jbe .x64_z_nok
					sub r10d, 1
					.x64_z_nok:
					mov dword [rsp + frame.z0], r10d
				end
				t0:32 = 0
				mem32[stack + frame.fz] = t0:32
				t0:32 = mem32[stack + frame.z0]
				mem32[stack + frame.z1] = t0:32
			else
				if_arch aarch64
					ldr w9, [sp, frame.wb]
					fmov s0, w9
					ldr w10, [sp, frame.depth]
					ucvtf s1, w10
					fmul s0, s0, s1
					movi w9, 0x3F000000
					fmov s2, w9
					fsub s0, s0, s2
					frintm s3, s0
					fsub s4, s0, s3
					fmov w9, s4
					str w9, [sp, frame.fz]
					fcvtzs w9, s3
					str w9, [sp, frame.z0]
				else
					mov r10d, dword [rsp + frame.wb]
					movd xmm0, r10d
					mov r11d, dword [rsp + frame.depth]
					cvtsi2ss xmm1, r11d
					mulss xmm0, xmm1
					movi r10d, 0x3F000000
					movd xmm2, r10d
					subss xmm0, xmm2
					cvttss2si r10d, xmm0
					cvtsi2ss xmm3, r10d
					ucomiss xmm3, xmm0
					jbe .x64_lz_ok
					sub r10d, 1
					cvtsi2ss xmm3, r10d
					.x64_lz_ok:
					subss xmm0, xmm3
					movd r11d, xmm0
					mov dword [rsp + frame.fz], r11d
					mov dword [rsp + frame.z0], r10d
				end
				t0:32 = mem32[stack + frame.z0]
				t1:32 = t0:32
				t1:32 += 1
				mem32[stack + frame.z1] = t1:32
			end

			// Wrap/clamp z0, z1
			a0:32 = mem32[stack + frame.z0]
			a1:32 = mem32[stack + frame.depth]
			a2:32 = mem32[stack + frame.flags]
			invoke _wrap_coord
			mem32[stack + frame.z0] = r0:32
			a0:32 = mem32[stack + frame.z1]
			a1:32 = mem32[stack + frame.depth]
			a2:32 = mem32[stack + frame.flags]
			invoke _wrap_coord
			mem32[stack + frame.z1] = r0:32

			// Copy CpuTexDesc to stack sub-descriptors d0/d1 and bias data_ptr by z * slice_pitch
			a0 = 0
			addr_stack @a2, frame.d0
			a1 = td
			while a0 <u 48 do
				t0 = mem64[a1 + a0]
				mem64[a2 + a0] = t0
				a0 += 8
			end
			addr_stack @a2, frame.d1
			a1 := td
			a0 = 0
			while a0 <u 48 do
				t0 = mem64[a1 + a0]
				mem64[a2 + a0] = t0
				a0 += 8
			end
			t0 = mem64[stack + frame.spitch]
			t1:32 = mem32[stack + frame.z0]
			t1 *= t0
			t0 = mem64[td + CpuTexDesc.data_ptr]
			t0 += t1
			mem64[stack + frame.d0 + CpuTexDesc.data_ptr] = t0
			t0 = mem64[stack + frame.spitch]
			t1:32 = mem32[stack + frame.z1]
			t1 *= t0
			t0 = mem64[td + CpuTexDesc.data_ptr]
			t0 += t1
			mem64[stack + frame.d1 + CpuTexDesc.data_ptr] = t0

			// Sample slice z0 (2D sampler handles xy linear/nearest + all formats)
			addr_stack @a0, frame.d0
			addr_stack @a1, frame.uv
			addr_stack @a2, frame.c0
			invoke _sample_desc_2d
			t0:32 = mem32[stack + frame.nearest]
			if t0:32 ~= 0 then
				a0 := out
				addr_stack @a1, frame.c0
				t0 = mem64[a1 + 0]
				mem64[a0 + 0] = t0
				t0 = mem64[a1 + 8]
				mem64[a0 + 8] = t0
				goto .done
			end
			addr_stack @a0, frame.d1
			addr_stack @a1, frame.uv
			addr_stack @a2, frame.c1
			invoke _sample_desc_2d

			// Blend c0 + (c1 - c0) * fz (unfused for dual-arch bit parity)
			if_arch aarch64
				add x10, sp, frame.c0
				ldr q0, [x10]
				add x10, sp, frame.c1
				ldr q1, [x10]
				ldr w10, [sp, frame.fz]
				dup v2.4s, w10
				fsub v1.4s, v1.4s, v0.4s
				fmul v1.4s, v1.4s, v2.4s
				fadd v0.4s, v0.4s, v1.4s
				str q0, [x19]
			else
				movups xmm0, [rsp + frame.c0]
				movups xmm1, [rsp + frame.c1]
				movss xmm2, dword [rsp + frame.fz]
				shufps xmm2, xmm2, 0
				subps xmm1, xmm0
				mulps xmm1, xmm2
				addps xmm0, xmm1
				movups [rbx], xmm0
			end
			goto .done

			.zero:
			if out == 0 then
				goto .done
			end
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

// sample2d_helper(ctx: arg0, slot: arg1, uv_ptr: arg2, out_rgba: arg3)
// Single-mip (mip 0) sampler — 100% backwards-compatible!
align 4
sample2d_helper:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			if a1:32 >=u 16 then
				goto .zero
			end
			t0 = mem64[a0 + CpuWaveCtx.tex_descs]
			if t0 == 0 then
				goto .zero
			end
			t1 := a1
			t1 <<= 5
			a1 <<= 4
			t1 += a1
			a0 := t0
			a0 += t1
			a1 := a2
			a2 := a3
			invoke _sample_desc_2d
			goto .done
			.zero:
			t0:32 = 0
			mem32[a3 + 0] = t0:32
			mem32[a3 + 4] = t0:32
			mem32[a3 + 8] = t0:32
			movi @t0:32, 0x3F800000
			mem32[a3 + 12] = t0:32
			.done:
		end
		ret
	end

// _sample_mip_idx(td: arg0, mip_and_flags: arg1, uv_ptr: arg2, out_rgba: arg3)
// mip_and_flags: lo16 = mip_idx, hi16 = resolved single-level flags (bit0=CLAMP, bit1=NEAREST)
// Walks contiguous 16B-aligned linear mip chain matching core.tex_mip_layout exactly!
align 4
_sample_mip_idx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sub_td: CpuTexDesc, rows: u32), align 16
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, is_b4 @ abi.s4
			sv0 := a0 // base td
			sv1:32 = a1:32 // mip_and_flags
			sv2 := a2 // uv_ptr
			sv3 := a3 // out_rgba
			// Determine bpe (a3) & is_b4 (4x4 block flag) from td.fmt
			is_b4:32 = 0
			t0:32 = mem32[sv0 + CpuTexDesc.fmt]
			if t0:32 >=u CPU_TEX_FMT_BC1 then
				is_b4:32 = 1
				if t0:32 == CPU_TEX_FMT_BC1 then
					a3:32 = 8
				elseif t0:32 == CPU_TEX_FMT_BC1_SRGB then
					a3:32 = 8
				elseif t0:32 == CPU_TEX_FMT_BC4 then
					a3:32 = 8
				else
					a3:32 = 16
				end
			elseif t0:32 == CPU_TEX_FMT_RGBA32F then
				a3:32 = 16
			elseif t0:32 == CPU_TEX_FMT_RGBA16F then
				a3:32 = 8
			elseif t0:32 == CPU_TEX_FMT_R8 then
				a3:32 = 1
			else
				a3:32 = 4
			end
			// Walk m = 0 .. mip_idx
			a0:32 = mem32[sv0 + CpuTexDesc.width]
			a1:32 = mem32[sv0 + CpuTexDesc.height]
			a2 = mem64[sv0 + CpuTexDesc.data_ptr] // running byte ptr
			t1:32 = sv1:32
			t1:32 &= 0xFFFF // target mip
			// First compute mip 0 pitch (honor td.stride if nonzero)
			t0:32 = mem32[sv0 + CpuTexDesc.stride]
			if t0:32 == 0 then
				t0:32 = a0:32
				if is_b4:32 ~= 0 then
					t0:32 += 3
					t0:32 >>= 2
				end
				t0:32 *= a3:32
				t0:32 += 15
				t0:32 &= -16
			end
			while t1:32 >u 0 do
				// Advance ptr by pitch * rows (rows = blocks_h for 4x4 block formats, else h)
				mem32[stack + frame.rows] = a1:32
				if is_b4:32 ~= 0 then
					a1:32 += 3
					a1:32 >>= 2
				end
				t0 *= a1
				a2 += t0
				a1:32 = mem32[stack + frame.rows]
				if a0:32 >u 1 then
					a0:32 >>= 1
				end
				if a1:32 >u 1 then
					a1:32 >>= 1
				end
				// Mip > 0 pitch = align16(blocks_w_or_w * bpe)
				t0:32 = a0:32
				if is_b4:32 ~= 0 then
					t0:32 += 3
					t0:32 >>= 2
				end
				t0:32 *= a3:32
				t0:32 += 15
				t0:32 &= -16
				t1:32 -= 1
			end
			// Populate stack CpuTexDesc for this mip level
			mem64[stack + frame.sub_td + CpuTexDesc.data_ptr] = a2
			mem32[stack + frame.sub_td + CpuTexDesc.width] = a0:32
			mem32[stack + frame.sub_td + CpuTexDesc.height] = a1:32
			mem32[stack + frame.sub_td + CpuTexDesc.stride] = t0:32
			t0:32 = mem32[sv0 + CpuTexDesc.fmt]
			mem32[stack + frame.sub_td + CpuTexDesc.fmt] = t0:32
			t0:32 = sv1:32
			t0:32 >>= 16
			mem32[stack + frame.sub_td + CpuTexDesc.flags] = t0:32
			t0:32 = 1
			mem32[stack + frame.sub_td + CpuTexDesc.mip_levels] = t0:32
			addr_stack @a0, frame.sub_td
			a1 := sv2
			a2 := sv3
			invoke _sample_desc_2d
		end
		ret
	end

// _sample_at_lod(td: arg0, uv_ptr: arg1, lod_bits: arg2, out_rgba: arg3)
// Samples td at continuous f32 LOD respecting MAG_OVERRIDE, MIP_NEAREST, and MIP_LINEAR (trilinear)!
align 4
_sample_at_lod:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(c0: u32[4], c1: u32[4], lod_b: u32, frac_b: u32, m0: u32, m1: u32, max_m: u32, sflg: u32), align 16
			let td @ abi.s0, uvp @ abi.s1, out @ abi.s2, flg @ abi.s3, mip_f @ abi.s4
			td := a0
			uvp := a1
			mem32[stack + frame.lod_b] = a2:32
			out := a3
			flg:32 = mem32[td + CpuTexDesc.flags]
			mip_f:32 = flg:32
			mip_f:32 >>= 2
			mip_f:32 &= 3
			t0:32 = mem32[td + CpuTexDesc.mip_levels]
			if t0:32 <=u 1 then
				t0:32 = 0
			else
				t0:32 -= 1
			end
			mem32[stack + frame.max_m] = t0:32

			// Check if lod <= 0.0 (magnification) -> resolve MAG filter & sample mip 0
			if_arch aarch64
				ldr w9, [sp, frame.lod_b]
				fmov s0, w9
				fcmp s0, #0.0
				mov w9, #0
				cset w9, le
			else
				mov r10d, dword [rsp + frame.lod_b]
				movd xmm0, r10d
				xorps xmm1, xmm1
				xor r10d, r10d
				ucomiss xmm0, xmm1
				ja .x64_not_mag
				mov r10d, 1
				.x64_not_mag:
			end
			if t0:32 ~= 0 then
				// Magnification: use MAG_OVERRIDE (bit7 -> bit8) if set, else MIN filter (bit1)
				t0:32 = flg:32
				t0:32 &= 1 // wrap
				t1:32 = flg:32
				t1:32 &= 128 // MAG_OVERRIDE
				if t1:32 ~= 0 then
					t1:32 = flg:32
					t1:32 &= 256 // MAG_LINEAR
					if t1:32 == 0 then
						t0:32 |= CPU_TEX_FILTER_NEAREST
					end
				else
					t1:32 = flg:32
					t1:32 &= CPU_TEX_FILTER_NEAREST
					t0:32 |= t1:32
				end
				t0:32 <<= 16 // mip 0 in lo16, flags in hi16
				a0 := td
				a1:32 = t0:32
				a2 := uvp
				a3 := out
				invoke _sample_mip_idx
				goto .done
			end

			// Minification: resolved single-level flags = wrap(bit0) | min_nearest(bit1)
			t0:32 = flg:32
			t0:32 &= 3
			mem32[stack + frame.sflg] = t0:32

			// If mip_f == 0 or max_m == 0, sample mip 0
			t1:32 = mem32[stack + frame.max_m]
			if mip_f:32 == 0 then
				t0:32 <<= 16
				a0 := td
				a1:32 = t0:32
				a2 := uvp
				a3 := out
				invoke _sample_mip_idx
				goto .done
			end
			if t1:32 == 0 then
				t0:32 <<= 16
				a0 := td
				a1:32 = t0:32
				a2 := uvp
				a3 := out
				invoke _sample_mip_idx
				goto .done
			end

			if mip_f:32 == 1 then
				// MIP_NEAREST: m0 = clamp(floor(lod + 0.5), 0, max_m)
				if_arch aarch64
					ldr w9, [sp, frame.lod_b]
					fmov s0, w9
					movi w10, 0x3F000000 // 0.5f
					fmov s1, w10
					fadd s0, s0, s1
					frintm s0, s0
					fcvtzs w9, s0
				else
					mov r10d, dword [rsp + frame.lod_b]
					movd xmm0, r10d
					movi r11d, 0x3F000000
					movd xmm1, r11d
					addss xmm0, xmm1
					cvttss2si r10d, xmm0
				end
				if t0:32 <s 0 then
					t0:32 = 0
				end
				t1:32 = mem32[stack + frame.max_m]
				if t0:32 >u t1:32 then
					t0:32 = t1:32
				end
				t1:32 = mem32[stack + frame.sflg]
				t1:32 <<= 16
				t0:32 |= t1:32
				a0 := td
				a1:32 = t0:32
				a2 := uvp
				a3 := out
				invoke _sample_mip_idx
				goto .done
			end

			// MIP_LINEAR (trilinear): m0 = floor(lod), frac = lod - m0, m1 = min(m0 + 1, max_m)
			if_arch aarch64
				ldr w9, [sp, frame.lod_b]
				fmov s0, w9
				ldr w10, [sp, frame.max_m]
				ucvtf s2, w10
				fminnm s0, s0, s2
				frintm s1, s0
				fsub s3, s0, s1 // frac
				fcvtzs w9, s1 // m0
				str w9, [sp, frame.m0]
				fmov w10, s3
				str w10, [sp, frame.frac_b]
			else
				mov r10d, dword [rsp + frame.lod_b]
				movd xmm0, r10d
				mov r11d, dword [rsp + frame.max_m]
				cvtsi2ss xmm2, r11d
				minss xmm0, xmm2
				cvttss2si r10d, xmm0
				cvtsi2ss xmm1, r10d
				subss xmm0, xmm1
				mov dword [rsp + frame.m0], r10d
				movd r11d, xmm0
				mov dword [rsp + frame.frac_b], r11d
			end
			t0:32 = mem32[stack + frame.m0]
			t1:32 = mem32[stack + frame.max_m]
			if t0:32 >=u t1:32 then
				t0:32 = t1:32
				t1:32 = mem32[stack + frame.sflg]
				t1:32 <<= 16
				t0:32 |= t1:32
				a0 := td
				a1:32 = t0:32
				a2 := uvp
				a3 := out
				invoke _sample_mip_idx
				goto .done
			end
			t1:32 = t0:32
			t1:32 += 1
			mem32[stack + frame.m1] = t1:32

			// Sample m0 -> c0, m1 -> c1, then lerp!
			t1:32 = mem32[stack + frame.sflg]
			t1:32 <<= 16
			a0 := td
			a1:32 = t0:32
			a1:32 |= t1:32
			a2 := uvp
			addr_stack @a3, frame.c0
			invoke _sample_mip_idx

			t0:32 = mem32[stack + frame.m1]
			t1:32 = mem32[stack + frame.sflg]
			t1:32 <<= 16
			a0 := td
			a1:32 = t0:32
			a1:32 |= t1:32
			a2 := uvp
			addr_stack @a3, frame.c1
			invoke _sample_mip_idx

			t0 := out
			if_arch aarch64
				add x10, sp, frame.c0
				ldr q0, [x10]
				add x10, sp, frame.c1
				ldr q1, [x10]
				ldr w10, [sp, frame.frac_b]
				dup v2.4s, w10
				fsub v1.4s, v1.4s, v0.4s
				fmla v0.4s, v1.4s, v2.4s
				str q0, [x9]
			else
				movups xmm0, [rsp + frame.c0]
				movups xmm1, [rsp + frame.c1]
				movss xmm2, dword [rsp + frame.frac_b]
				shufps xmm2, xmm2, 0
				subps xmm1, xmm0
				mulps xmm1, xmm2
				addps xmm0, xmm1
				movups [r10], xmm0
			end
			.done:
		end
		ret
	end

// sample2d_lod_helper(ctx: arg0, slot: arg1, uv_grad: arg2, out_rgba: arg3)
// uv_grad points to f32[6]: [u, v, du_dx, dv_dx, du_dy, dv_dy].
// Supports full mip-chain selection, trilinear filtering, AND 2x..16x anisotropic filtering!
align 4
sample2d_lod_helper:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: u32[4], tap: u32[4], tap_uv: u32[2], pmax2: u32, pmin2: u32, maj_du: u32, maj_dv: u32, lod_b: u32, n_taps: u32, tap_i: u32, inv_n: u32, wf: u32, hf: u32), align 16
			let td @ abi.s0, uvg @ abi.s1, out @ abi.s2, flg @ abi.s3, max_an @ abi.s4
			out := a3
			uvg := a2
			if a1:32 >=u 16 then
				goto .zero
			end
			t0 = mem64[a0 + CpuWaveCtx.tex_descs]
			if t0 == 0 then
				goto .zero
			end
			t1 := a1
			t1 <<= 5
			a1 <<= 4
			t1 += a1
			td := t0
			td += t1

			t0:32 = mem32[td + CpuTexDesc.width]
			t1:32 = mem32[td + CpuTexDesc.height]
			if t0:32 == 0 then
				goto .zero
			end
			if t1:32 == 0 then
				goto .zero
			end
			mem32[stack + frame.wf] = t0:32
			mem32[stack + frame.hf] = t1:32

			flg:32 = mem32[td + CpuTexDesc.flags]
			t0:32 = mem32[td + CpuTexDesc.mip_levels]
			// Fast path: single-mip or no mip/aniso flags -> direct single-level sample!
			t1:32 = flg:32
			t1:32 &= 0x7C // MIP_FILTER[3:2] | ANISO[6:4]
			if t0:32 <=u 1 then
				a0 := td
				a1 := uvg
				a2 := out
				invoke _sample_desc_2d
				goto .done
			end
			if t1:32 == 0 then
				a0 := td
				a1 := uvg
				a2 := out
				invoke _sample_desc_2d
				goto .done
			end

			// Compute max_aniso = 1 << clamp((flags >> 4) & 7, 0, 4)
			t0:32 = flg:32
			t0:32 >>= 4
			t0:32 &= 7
			if t0:32 >u 4 then
				t0:32 = 4
			end
			max_an:32 = 1
			while t0:32 >u 0 do
				max_an:32 <<= 1
				t0:32 -= 1
			end

			// Compute texel-space squared lengths px2 = (du_dx*w)^2 + (dv_dx*h)^2, py2 = (du_dy*w)^2 + (dv_dy*h)^2
			// Select major axis (maj_du, maj_dv) and store pmax2, pmin2
			t0 := uvg
			if_arch aarch64
				ldr w10, [sp, frame.wf]
				ucvtf s4, w10 // wf
				ldr w10, [sp, frame.hf]
				ucvtf s5, w10 // hf
				ldr s0, [x9, #8] // du_dx
				ldr s1, [x9, #12] // dv_dx
				fmul s0, s0, s4
				fmul s1, s1, s5
				fmul s0, s0, s0
				fmadd s0, s1, s1, s0 // px2
				ldr s2, [x9, #16] // du_dy
				ldr s3, [x9, #20] // dv_dy
				fmul s2, s2, s4
				fmul s3, s3, s5
				fmul s2, s2, s2
				fmadd s2, s3, s3, s2 // py2
				fcmp s0, s2
				b.lt .a64_py_maj
				str s0, [sp, frame.pmax2]
				str s2, [sp, frame.pmin2]
				ldr w10, [x9, #8]
				str w10, [sp, frame.maj_du]
				ldr w10, [x9, #12]
				str w10, [sp, frame.maj_dv]
				b .a64_jac_done
				.a64_py_maj:
				str s2, [sp, frame.pmax2]
				str s0, [sp, frame.pmin2]
				ldr w10, [x9, #16]
				str w10, [sp, frame.maj_du]
				ldr w10, [x9, #20]
				str w10, [sp, frame.maj_dv]
				.a64_jac_done:
			else
				mov r11d, dword [rsp + frame.wf]
				cvtsi2ss xmm4, r11d
				mov r11d, dword [rsp + frame.hf]
				cvtsi2ss xmm5, r11d
				movss xmm0, dword [r10 + 8]
				movss xmm1, dword [r10 + 12]
				mulss xmm0, xmm4
				mulss xmm1, xmm5
				mulss xmm0, xmm0
				mulss xmm1, xmm1
				addss xmm0, xmm1 // px2
				movss xmm2, dword [r10 + 16]
				movss xmm3, dword [r10 + 20]
				mulss xmm2, xmm4
				mulss xmm3, xmm5
				mulss xmm2, xmm2
				mulss xmm3, xmm3
				addss xmm2, xmm3 // py2
				ucomiss xmm0, xmm2
				jb .x64_py_maj
				movss dword [rsp + frame.pmax2], xmm0
				movss dword [rsp + frame.pmin2], xmm2
				mov r11d, dword [r10 + 8]
				mov dword [rsp + frame.maj_du], r11d
				mov r11d, dword [r10 + 12]
				mov dword [rsp + frame.maj_dv], r11d
				jmp .x64_jac_done
				.x64_py_maj:
				movss dword [rsp + frame.pmax2], xmm2
				movss dword [rsp + frame.pmin2], xmm0
				mov r11d, dword [r10 + 16]
				mov dword [rsp + frame.maj_du], r11d
				mov r11d, dword [r10 + 20]
				mov dword [rsp + frame.maj_dv], r11d
				.x64_jac_done:
			end

			// Compute N_taps = 1 (isotropic) or clamp(ceil(sqrt(pmax2 / pmin2)), 1, max_aniso)
			t0:32 = 1
			mem32[stack + frame.n_taps] = t0:32
			if max_an:32 >u 1 then
				if_arch aarch64
					ldr s0, [sp, frame.pmax2]
					ldr s1, [sp, frame.pmin2]
					movi w10, 0x2B8CBCCC // 1e-12f
					fmov s2, w10
					fmaxnm s1, s1, s2
					fdiv s0, s0, s1
					fsqrt s0, s0
					frintp s0, s0 // ceil(ratio)
					fcvtzs w9, s0
				else
					movss xmm0, dword [rsp + frame.pmax2]
					movss xmm1, dword [rsp + frame.pmin2]
					movi r11d, 0x2B8CBCCC
					movd xmm2, r11d
					maxss xmm1, xmm2
					divss xmm0, xmm1
					sqrtss xmm0, xmm0
					cvttss2si r10d, xmm0
					cvtsi2ss xmm3, r10d
					ucomiss xmm3, xmm0
					jae .x64_ceil_ok
					add r10d, 1
					.x64_ceil_ok:
				end
				if t0:32 <s 1 then
					t0:32 = 1
				end
				if t0:32 >u max_an:32 then
					t0:32 = max_an:32
				end
				mem32[stack + frame.n_taps] = t0:32
			end

			// Effective squared footprint = pmax2 / (N * N) -> lod = 0.5 * log2(max(eff2, 1e-24))
			if_arch aarch64
				ldr s0, [sp, frame.pmax2]
				ldr w10, [sp, frame.n_taps]
				ucvtf s1, w10
				fmul s1, s1, s1
				fdiv s0, s0, s1
				movi w10, 0x17A24260 // 1e-24f
				fmov s2, w10
				fmaxnm s0, s0, s2
				fmov w9, s0
			else
				movss xmm0, dword [rsp + frame.pmax2]
				mov r11d, dword [rsp + frame.n_taps]
				cvtsi2ss xmm1, r11d
				mulss xmm1, xmm1
				divss xmm0, xmm1
				movi r11d, 0x17A24260
				movd xmm2, r11d
				maxss xmm0, xmm2
				movd r10d, xmm0
			end
			a0:32 = t0:32
			invoke log2_f32_bits
			t0:32 = r0:32
			// lod = 0.5 * log2(eff2)
			if_arch aarch64
				fmov s0, w9
				movi w10, 0x3F000000 // 0.5f
				fmov s1, w10
				fmul s0, s0, s1
				fmov w9, s0
			else
				movd xmm0, r10d
				movi r11d, 0x3F000000
				movd xmm1, r11d
				mulss xmm0, xmm1
				movd r10d, xmm0
			end
			mem32[stack + frame.lod_b] = t0:32

			// Isotropic fast path (N == 1): 1 call to _sample_at_lod!
			t1:32 = mem32[stack + frame.n_taps]
			if t1:32 <=u 1 then
				a0 := td
				a1 := uvg
				a2:32 = t0:32
				a3 := out
				invoke _sample_at_lod
				goto .done
			end

			// Anisotropic multi-tap loop: average N taps along major axis (maj_du, maj_dv)
			t0:32 = 0
			mem32[stack + frame.acc + 0] = t0:32
			mem32[stack + frame.acc + 4] = t0:32
			mem32[stack + frame.acc + 8] = t0:32
			mem32[stack + frame.acc + 12] = t0:32
			if_arch aarch64
				ldr w10, [sp, frame.n_taps]
				ucvtf s1, w10
				movi w10, 0x3F800000 // 1.0f
				fmov s0, w10
				fdiv s0, s0, s1
				str s0, [sp, frame.inv_n]
			else
				mov r11d, dword [rsp + frame.n_taps]
				cvtsi2ss xmm1, r11d
				movi r11d, 0x3F800000
				movd xmm0, r11d
				divss xmm0, xmm1
				movss dword [rsp + frame.inv_n], xmm0
			end

			t0:32 = 0
			mem32[stack + frame.tap_i] = t0:32
			.aniso_lp:
			t0:32 = mem32[stack + frame.tap_i]
			t1:32 = mem32[stack + frame.n_taps]
			if t0:32 >=u t1:32 then
				goto .aniso_done
			end
			// t = ((tap_i + 0.5) * inv_n) - 0.5; tap_uv = (u + maj_du*t, v + maj_dv*t)
			t0 := uvg
			if_arch aarch64
				ldr w10, [sp, frame.tap_i]
				ucvtf s0, w10
				movi w10, 0x3F000000 // 0.5f
				fmov s1, w10
				fadd s0, s0, s1
				ldr s2, [sp, frame.inv_n]
				fmul s0, s0, s2
				fsub s0, s0, s1 // t
				ldr s2, [x9, #0] // u
				ldr s3, [sp, frame.maj_du]
				fmadd s2, s3, s0, s2
				str s2, [sp, frame.tap_uv + 0]
				ldr s2, [x9, #4] // v
				ldr s3, [sp, frame.maj_dv]
				fmadd s2, s3, s0, s2
				str s2, [sp, frame.tap_uv + 4]
			else
				mov r11d, dword [rsp + frame.tap_i]
				cvtsi2ss xmm0, r11d
				movi r11d, 0x3F000000
				movd xmm1, r11d
				addss xmm0, xmm1
				mulss xmm0, dword [rsp + frame.inv_n]
				subss xmm0, xmm1 // t
				movss xmm2, dword [rsp + frame.maj_du]
				mulss xmm2, xmm0
				addss xmm2, dword [r10 + 0]
				movss dword [rsp + frame.tap_uv + 0], xmm2
				movss xmm3, dword [rsp + frame.maj_dv]
				mulss xmm3, xmm0
				addss xmm3, dword [r10 + 4]
				movss dword [rsp + frame.tap_uv + 4], xmm3
			end
			a0 := td
			addr_stack @a1, frame.tap_uv
			a2:32 = mem32[stack + frame.lod_b]
			addr_stack @a3, frame.tap
			invoke _sample_at_lod
			if_arch aarch64
				add x10, sp, frame.acc
				ldr q0, [x10]
				add x11, sp, frame.tap
				ldr q1, [x11]
				fadd v0.4s, v0.4s, v1.4s
				str q0, [x10]
			else
				movups xmm0, [rsp + frame.acc]
				movups xmm1, [rsp + frame.tap]
				addps xmm0, xmm1
				movups [rsp + frame.acc], xmm0
			end
			t0:32 = mem32[stack + frame.tap_i]
			t0:32 += 1
			mem32[stack + frame.tap_i] = t0:32
			goto .aniso_lp

			.aniso_done:
			t0 := out
			if_arch aarch64
				add x10, sp, frame.acc
				ldr q0, [x10]
				ldr w10, [sp, frame.inv_n]
				dup v1.4s, w10
				fmul v0.4s, v0.4s, v1.4s
				str q0, [x9]
			else
				movups xmm0, [rsp + frame.acc]
				movss xmm1, dword [rsp + frame.inv_n]
				shufps xmm1, xmm1, 0
				mulps xmm0, xmm1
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
		if slot:32 >=u 8 then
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
		if slot:32 >=u 8 then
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

// bda_load_u32_helper(ctx: arg0, va: arg1) -> u32 val (default raw host-VA fallback)
align 4
bda_load_u32_helper:
	do
		let va @ abi.arg1, res @ abi.ret0
		if va ~= 0 then
			res:32 = mem32[va]
		else
			res:32 = 0
		end
		ret
	end

// bda_store_u32_helper(ctx: arg0, va: arg1, val: arg2) (default raw host-VA fallback)
align 4
bda_store_u32_helper:
	do
		let va @ abi.arg1, val @ abi.arg2
		if va ~= 0 then
			mem32[va] = val:32
		end
		ret
	end

// cpu_image_store(ctx: arg0, slot_count: arg1, xy_packed: arg2, val_ptr: arg3)
align 4
cpu_image_store:
	do
		let ctx @ abi.arg0, sc @ abi.arg1, xy @ abi.arg2, vp @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		if ctx == 0 then
			ret
		end
		if vp == 0 then
			ret
		end
		t0:32 = sc:32
		t0:32 &= 0xFF
		if t0:32 >=u 16 then
			ret
		end
		sc:32 >>= 8
		sc:32 &= 0xFF
		ctx = mem64[ctx + CpuWaveCtx.tex_descs]
		if ctx == 0 then
			ret
		end
		movi @t1, CpuTexDesc.SIZE
		t0 *= t1
		ctx += t0
		t0:32 = xy:32
		t1:32 = mem32[ctx + CpuTexDesc.width]
		if t0:32 >=u t1:32 then
			ret
		end
		xy >>= 32
		t1:32 = mem32[ctx + CpuTexDesc.height]
		if xy:32 >=u t1:32 then
			ret
		end
		if sc:32 == 1 then
			t1:32 = mem32[ctx + CpuTexDesc.fmt]
			if t1:32 ~= CPU_TEX_FMT_RGBA8 then
				if t1:32 ~= CPU_TEX_FMT_BGRA8 then
					if t1:32 ~= CPU_TEX_FMT_R32U then
						if t1:32 ~= CPU_TEX_FMT_R32F then
							ret
						end
					end
				end
			end
			t1:32 = mem32[ctx + CpuTexDesc.width]
			t1 <<= 2
			sc:32 = mem32[ctx + CpuTexDesc.stride]
			if sc <u t1 then
				ret
			end
			t1 = mem64[ctx + CpuTexDesc.data_ptr]
			if t1 == 0 then
				ret
			end
			xy *= sc
			t1 += xy
			t0 <<= 2
			t1 += t0
			t0:32 = mem32[vp]
			mem32[t1] = t0:32
		elseif sc:32 == 4 then
			t1:32 = mem32[ctx + CpuTexDesc.fmt]
			if t1:32 ~= CPU_TEX_FMT_RGBA32F then
				ret
			end
			t1:32 = mem32[ctx + CpuTexDesc.width]
			t1 <<= 4
			sc:32 = mem32[ctx + CpuTexDesc.stride]
			if sc <u t1 then
				ret
			end
			t1 = mem64[ctx + CpuTexDesc.data_ptr]
			if t1 == 0 then
				ret
			end
			xy *= sc
			t1 += xy
			t0 <<= 4
			t1 += t0
			t0:32 = mem32[vp + 0]
			mem32[t1 + 0] = t0:32
			t0:32 = mem32[vp + 4]
			mem32[t1 + 4] = t0:32
			t0:32 = mem32[vp + 8]
			mem32[t1 + 8] = t0:32
			t0:32 = mem32[vp + 12]
			mem32[t1 + 12] = t0:32
		end
		ret
	end

end

// Composable region emitting math_f64_bits (which embeds math_f64.{text,rodata}) + tex_codec decoders + cpu helpers
region helpers, align=16
	emit_once fb.text
	emit_once smem.text
	emit_once tcodec.decode
	emit_once text
end
