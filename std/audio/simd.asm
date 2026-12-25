// std/audio/simd.asm — Layer 1 SIMD: Opt-in Vectorized Audio Kernels
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (0 bytes on import, zero OS imports, zero syscalls, zero mutable globals).
// Regions:
//   text      — requires=asimd     (AArch64 NEON baseline)
//             | requires=sse2      (x86-64 SSE2 baseline)
//   text_avx2 — requires=avx2+fma3 (x86-64 AVX2+FMA3 *_avx2 kernels, vzeroupper before ret)
// ABI:
//   All public routines take <= 4 GP arguments (abi.arg0..arg3) with f32 scalars passed as u32
//   IEEE-754 bit patterns (or two f32s packed in u64) for frictionless 6-ABI and Hydro FFI calls.
//   Win64 XMM-safe: x86-64 kernels only touch xmm0..xmm5 / ymm0..ymm5 (never xmm6..xmm15).
//   AArch64 SIMD-safe: NEON kernels only touch v0..v7 (never v8..v15).
//   Pin-safe: never touches abi.s5, r15, x28, or x18.

module_version 1, 0, 0

import "types.asm" as at

assert at.SampleFormat.I16 == 2
assert at.SampleFormat.F32 == 5

// ============================================================================
// Public Contracts
// ============================================================================

if_arch aarch64
	// hydro: function mix_add_f32(dst: *f32, src: *const f32, samples: usize, gain_bits: u32)
	contract mix_add_f32
		inputs    x0, x1, x2, x3
		clobbers  x0..x2, v0..v4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_stereo_pan_f32(dst: *f32, src_mono: *const f32, frames: usize, gains_lr: u64)
	contract mix_stereo_pan_f32
		inputs    x0, x1, x2, x3
		clobbers  x0..x2, v0..v7, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_ramp_f32(dst: *f32, src: *const f32, samples: usize, start_step_packed: u64)
	contract mix_ramp_f32
		inputs    x0, x1, x2, x3
		clobbers  x0..x2, v0..v6, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function i16_to_f32(dst: *f32, src: *const i16, samples: usize)
	contract i16_to_f32
		inputs    x0, x1, x2
		clobbers  x0..x2, x9, v0..v3, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function f32_to_i16(dst: *i16, src: *const f32, samples: usize)
	contract f32_to_i16
		inputs    x0, x1, x2
		clobbers  x0..x2, x9, v0..v6, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fir_dot_f32(a: *const f32, b: *const f32, taps: usize): u32
	contract fir_dot_f32
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x0..x2, v0..v7, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function peak_sumsq_f32(src: *const f32, samples: usize, out_peak_bits: *u32, out_sumsq_f64_bits: *u64)
	contract peak_sumsq_f32
		inputs    x0, x1, x2, x3
		clobbers  x0..x1, v0..v6, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_chan_gains_f32(dst: *f32, src_mono: *const f32, gains: *const f32, frames_and_ch: u64)
	contract mix_chan_gains_f32
		inputs    x0, x1, x2, x3
		clobbers  x0..x1, x9..x12, v0..v4, flags
		stack_max 0
		stack_net 0
	end

elseif_arch x86_64
	// hydro: function mix_add_f32(dst: *f32, src: *const f32, samples: usize, gain_bits: u32)
	contract mix_add_f32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, xmm0..xmm4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_stereo_pan_f32(dst: *f32, src_mono: *const f32, frames: usize, gains_lr: u64)
	contract mix_stereo_pan_f32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_ramp_f32(dst: *f32, src: *const f32, samples: usize, start_step_packed: u64)
	contract mix_ramp_f32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, r10, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function i16_to_f32(dst: *f32, src: *const i16, samples: usize)
	contract i16_to_f32
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, xmm0..xmm3, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function f32_to_i16(dst: *i16, src: *const f32, samples: usize)
	contract f32_to_i16
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fir_dot_f32(a: *const f32, b: *const f32, taps: usize): u32
	contract fir_dot_f32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function peak_sumsq_f32(src: *const f32, samples: usize, out_peak_bits: *u32, out_sumsq_f64_bits: *u64)
	contract peak_sumsq_f32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_chan_gains_f32(dst: *f32, src_mono: *const f32, gains: *const f32, frames_and_ch: u64)
	contract mix_chan_gains_f32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg3, rax, r10, r11, xmm0..xmm4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_add_f32_avx2(dst: *f32, src: *const f32, samples: usize, gain_bits: u32)
	contract mix_add_f32_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, ymm0..ymm4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_stereo_pan_f32_avx2(dst: *f32, src_mono: *const f32, frames: usize, gains_lr: u64)
	contract mix_stereo_pan_f32_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, ymm0..ymm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_ramp_f32_avx2(dst: *f32, src: *const f32, samples: usize, start_step_packed: u64)
	contract mix_ramp_f32_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, r10, ymm0..ymm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function i16_to_f32_avx2(dst: *f32, src: *const i16, samples: usize)
	contract i16_to_f32_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, ymm0..ymm1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function f32_to_i16_avx2(dst: *i16, src: *const f32, samples: usize)
	contract f32_to_i16_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, ymm0..ymm4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fir_dot_f32_avx2(a: *const f32, b: *const f32, taps: usize): u32
	contract fir_dot_f32_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, rax, ymm0..ymm4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function peak_sumsq_f32_avx2(src: *const f32, samples: usize, out_peak_bits: *u32, out_sumsq_f64_bits: *u64)
	contract peak_sumsq_f32_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, ymm0..ymm5, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mix_chan_gains_f32_avx2(dst: *f32, src_mono: *const f32, gains: *const f32, frames_and_ch: u64)
	contract mix_chan_gains_f32_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.arg0, abi.arg1, abi.arg3, rax, r10, r11, ymm0..ymm4, flags
		stack_max 0
		stack_net 0
	end
end

// ============================================================================
// AArch64 NEON Implementation (requires=asimd)
// ============================================================================

if_arch aarch64
	region text, requires=asimd
	align 4

	// 1. mix_add_f32(dst, src, samples, gain_bits)
	mix_add_f32:
		fmov s0, w3
	.v8:
		cmp x2, 8
		b.lo .v4
		ldp q1, q2, [x0]
		ldp q3, q4, [x1], 32
		fmul v3.4s, v3.4s, v0.s[0]
		fmul v4.4s, v4.4s, v0.s[0]
		fadd v1.4s, v1.4s, v3.4s
		fadd v2.4s, v2.4s, v4.4s
		stp q1, q2, [x0], 32
		sub x2, x2, 8
		b .v8
	.v4:
		cmp x2, 4
		b.lo .s1
		ldr q1, [x0]
		ldr q3, [x1], 16
		fmul v3.4s, v3.4s, v0.s[0]
		fadd v1.4s, v1.4s, v3.4s
		str q1, [x0], 16
		sub x2, x2, 4
	.s1:
		cbz x2, .done
		ldr s1, [x0]
		ldr s3, [x1], 4
		fmul s3, s3, s0
		fadd s1, s1, s3
		str s1, [x0], 4
		sub x2, x2, 1
		b .s1
	.done:
		ret

		// 2. mix_stereo_pan_f32(dst, src_mono, frames, gains_lr)
	mix_stereo_pan_f32:
		fmov d0, x3
	.v4:
		cmp x2, 4
		b.lo .s1_prep
		ldr q1, [x1], 16
		fmul v2.4s, v1.4s, v0.s[0]
		fmul v3.4s, v1.4s, v0.s[1]
		zip1 v4.4s, v2.4s, v3.4s
		zip2 v5.4s, v2.4s, v3.4s
		ldp q6, q7, [x0]
		fadd v6.4s, v6.4s, v4.4s
		fadd v7.4s, v7.4s, v5.4s
		stp q6, q7, [x0], 32
		sub x2, x2, 4
		b .v4
	.s1_prep:
		cbz x2, .done
		ext v7.16b, v0.16b, v0.16b, 4
	.s1:
		ldr s1, [x1], 4
		ldr s2, [x0]
		ldr s3, [x0, 4]
		fmul s4, s1, s0
		fmul s5, s1, s7
		fadd s2, s2, s4
		fadd s3, s3, s5
		str s2, [x0]
		str s3, [x0, 4]
		add x0, x0, 8
		sub x2, x2, 1
		cbnz x2, .s1
	.done:
		ret

		// 3. mix_ramp_f32(dst, src, samples, start_step_packed)
	mix_ramp_f32:
		cbz x2, .done
		fmov d6, x3
		dup v0.4s, v6.s[0]
		dup v1.4s, v6.s[1]
		movi v2.4s, 0
		fmov s4, 1.0
		ins v2.s[1], v4.s[0]
		fmov s4, 2.0
		ins v2.s[2], v4.s[0]
		fmov s4, 3.0
		ins v2.s[3], v4.s[0]
		fmov s3, 4.0
		dup v3.4s, v3.s[0]
	.v4:
		cmp x2, 4
		b.lo .s1_prep
		ldr q4, [x1], 16
		ldr q5, [x0]
		fmul v6.4s, v2.4s, v1.4s
		fadd v6.4s, v6.4s, v0.4s
		fmul v4.4s, v4.4s, v6.4s
		fadd v5.4s, v5.4s, v4.4s
		str q5, [x0], 16
		fadd v2.4s, v2.4s, v3.4s
		sub x2, x2, 4
		b .v4
	.s1_prep:
		cbz x2, .done
		fmov s3, 1.0
	.s1:
		ldr s4, [x1], 4
		ldr s5, [x0]
		fmul s6, s2, s1
		fadd s6, s6, s0
		fmul s4, s4, s6
		fadd s5, s5, s4
		str s5, [x0], 4
		fadd s2, s2, s3
		sub x2, x2, 1
		cbnz x2, .s1
	.done:
		ret

		// 4. i16_to_f32(dst, src, samples)
	i16_to_f32:
		movz w9, 0x3800, lsl 16
		fmov s0, w9
		dup v0.4s, v0.s[0]
	.v8:
		cmp x2, 8
		b.lo .v4
		ldr q1, [x1], 16
		sshll v2.4s, v1.4h, 0
		sshll2 v3.4s, v1.8h, 0
		scvtf v2.4s, v2.4s
		scvtf v3.4s, v3.4s
		fmul v2.4s, v2.4s, v0.4s
		fmul v3.4s, v3.4s, v0.4s
		stp q2, q3, [x0], 32
		sub x2, x2, 8
		b .v8
	.v4:
		cmp x2, 4
		b.lo .s1
		ldr d1, [x1], 8
		sshll v2.4s, v1.4h, 0
		scvtf v2.4s, v2.4s
		fmul v2.4s, v2.4s, v0.4s
		str q2, [x0], 16
		sub x2, x2, 4
	.s1:
		cbz x2, .done
		ldrsh w9, [x1], 2
		scvtf s1, w9
		fmul s1, s1, s0
		str s1, [x0], 4
		sub x2, x2, 1
		b .s1
	.done:
		ret

		// 5. f32_to_i16(dst, src, samples)
	f32_to_i16:
		fmov s0, -1.0
		dup v0.4s, v0.s[0]
		fmov s1, 1.0
		dup v1.4s, v1.s[0]
		movz w9, 0x4700, lsl 16
		fmov s2, w9
		dup v2.4s, v2.s[0]
	.v8:
		cmp x2, 8
		b.lo .v4
		ldp q3, q4, [x1], 32
		fcmeq v5.4s, v3.4s, v3.4s
		fcmeq v6.4s, v4.4s, v4.4s
		and v3.16b, v3.16b, v5.16b
		and v4.16b, v4.16b, v6.16b
		fmax v3.4s, v3.4s, v0.4s
		fmax v4.4s, v4.4s, v0.4s
		fmin v3.4s, v3.4s, v1.4s
		fmin v4.4s, v4.4s, v1.4s
		fmul v3.4s, v3.4s, v2.4s
		fmul v4.4s, v4.4s, v2.4s
		fcvtns v3.4s, v3.4s
		fcvtns v4.4s, v4.4s
		sqxtn v3.4h, v3.4s
		sqxtn2 v3.8h, v4.4s
		str q3, [x0], 16
		sub x2, x2, 8
		b .v8
	.v4:
		cmp x2, 4
		b.lo .s1
		ldr q3, [x1], 16
		fcmeq v5.4s, v3.4s, v3.4s
		and v3.16b, v3.16b, v5.16b
		fmax v3.4s, v3.4s, v0.4s
		fmin v3.4s, v3.4s, v1.4s
		fmul v3.4s, v3.4s, v2.4s
		fcvtns v3.4s, v3.4s
		sqxtn v3.4h, v3.4s
		str d3, [x0], 8
		sub x2, x2, 4
	.s1:
		cbz x2, .done
		ldr s3, [x1], 4
		fcmeq v5.4s, v3.4s, v3.4s
		and v3.16b, v3.16b, v5.16b
		fmax s3, s3, s0
		fmin s3, s3, s1
		fmul s3, s3, s2
		fcvtns v3.4s, v3.4s
		sqxtn v3.4h, v3.4s
		fmov w9, s3
		strh w9, [x0], 2
		sub x2, x2, 1
		b .s1
	.done:
		ret

		// 6. fir_dot_f32(a, b, taps) -> u32 (IEEE-754 f32 bits)
	fir_dot_f32:
		movi v0.16b, 0
		movi v1.16b, 0
		movi v2.16b, 0
		movi v3.16b, 0
	.v16:
		cmp x2, 16
		b.lo .combine
		ldp q4, q5, [x0], 32
		ldp q6, q7, [x1], 32
		fmul v4.4s, v4.4s, v6.4s
		fmul v5.4s, v5.4s, v7.4s
		fadd v0.4s, v0.4s, v4.4s
		fadd v1.4s, v1.4s, v5.4s
		ldp q4, q5, [x0], 32
		ldp q6, q7, [x1], 32
		fmul v4.4s, v4.4s, v6.4s
		fmul v5.4s, v5.4s, v7.4s
		fadd v2.4s, v2.4s, v4.4s
		fadd v3.4s, v3.4s, v5.4s
		sub x2, x2, 16
		b .v16
	.combine:
		fadd v0.4s, v0.4s, v1.4s
		fadd v2.4s, v2.4s, v3.4s
		fadd v0.4s, v0.4s, v2.4s
	.v4:
		cmp x2, 4
		b.lo .reduce
		ldr q4, [x0], 16
		ldr q5, [x1], 16
		fmul v4.4s, v4.4s, v5.4s
		fadd v0.4s, v0.4s, v4.4s
		sub x2, x2, 4
		b .v4
	.reduce:
		faddp v0.4s, v0.4s, v0.4s
		faddp v0.4s, v0.4s, v0.4s
	.s1:
		cbz x2, .done
		ldr s4, [x0], 4
		ldr s5, [x1], 4
		fmul s4, s4, s5
		fadd s0, s0, s4
		sub x2, x2, 1
		b .s1
	.done:
		fmov w0, s0
		ret

		// 7. peak_sumsq_f32(src, samples, out_peak_bits, out_sumsq_f64_bits)
	peak_sumsq_f32:
		movi v0.16b, 0
		movi v1.16b, 0
		movi v2.16b, 0
		cbz x1, .store
	.v4:
		cmp x1, 4
		b.lo .reduce
		ldr q3, [x0], 16
		fcmeq v4.4s, v3.4s, v3.4s
		and v3.16b, v3.16b, v4.16b
		fabs v4.4s, v3.4s
		fmax v0.4s, v0.4s, v4.4s
		fcvtl v5.2d, v3.2s
		fcvtl2 v6.2d, v3.4s
		fmul v5.2d, v5.2d, v5.2d
		fmul v6.2d, v6.2d, v6.2d
		fadd v1.2d, v1.2d, v5.2d
		fadd v2.2d, v2.2d, v6.2d
		sub x1, x1, 4
		b .v4
	.reduce:
		ext v4.16b, v0.16b, v0.16b, 8
		fmax v0.4s, v0.4s, v4.4s
		ext v4.16b, v0.16b, v0.16b, 4
		fmax s0, s0, s4
		fadd v1.2d, v1.2d, v2.2d
		ext v4.16b, v1.16b, v1.16b, 8
		fadd d1, d1, d4
	.s1:
		cbz x1, .store
		ldr s3, [x0], 4
		fcmeq v4.4s, v3.4s, v3.4s
		and v3.16b, v3.16b, v4.16b
		fabs s4, s3
		fmax s0, s0, s4
		fcvt d5, s3
		fmul d5, d5, d5
		fadd d1, d1, d5
		sub x1, x1, 1
		b .s1
	.store:
		cbz x2, .no_peak
		str s0, [x2]
	.no_peak:
		cbz x3, .done
		str d1, [x3]
	.done:
		ret

		// 8. mix_chan_gains_f32(dst, src_mono, gains, frames_and_ch)
	mix_chan_gains_f32:
		cbz x0, .done
		cbz x1, .done
		cbz x2, .done
		mov w9, w3
		lsr x10, x3, 32
		cbz x9, .done
		cbz x10, .done
	.frame_loop:
		ldr s0, [x1], 4
		mov x11, x2
		mov x12, x10
	.v8:
		cmp x12, 8
		b.lo .v4
		ldp q1, q2, [x0]
		ldp q3, q4, [x11], 32
		fmul v3.4s, v3.4s, v0.s[0]
		fmul v4.4s, v4.4s, v0.s[0]
		fadd v1.4s, v1.4s, v3.4s
		fadd v2.4s, v2.4s, v4.4s
		stp q1, q2, [x0], 32
		sub x12, x12, 8
		b .v8
	.v4:
		cmp x12, 4
		b.lo .s1
		ldr q1, [x0]
		ldr q3, [x11], 16
		fmul v3.4s, v3.4s, v0.s[0]
		fadd v1.4s, v1.4s, v3.4s
		str q1, [x0], 16
		sub x12, x12, 4
	.s1:
		cbz x12, .next_frame
		ldr s1, [x0]
		ldr s3, [x11], 4
		fmul s3, s3, s0
		fadd s1, s1, s3
		str s1, [x0], 4
		sub x12, x12, 1
		b .s1
	.next_frame:
		sub x9, x9, 1
		cbnz x9, .frame_loop
	.done:
		ret
	end

	// ============================================================================
	// x86-64 SSE2 Implementation (requires=sse2)
	// ============================================================================

elseif_arch x86_64
	region text, requires=sse2
	// 1. mix_add_f32(dst, src, samples, gain_bits)
	mix_add_f32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				movd xmm0, @a3:32
				shufps xmm0, xmm0, 0
				.v8:
				cmp @a2, 8
				jb .v4
				movups xmm1, oword [@a1]
				movups xmm2, oword [@a1 + 16]
				mulps xmm1, xmm0
				mulps xmm2, xmm0
				movups xmm3, oword [@a0]
				movups xmm4, oword [@a0 + 16]
				addps xmm3, xmm1
				addps xmm4, xmm2
				movups oword [@a0], xmm3
				movups oword [@a0 + 16], xmm4
				add @a0, 32
				add @a1, 32
				sub @a2, 8
				jmp .v8
				.v4:
				cmp @a2, 4
				jb .s1
				movups xmm1, oword [@a1]
				mulps xmm1, xmm0
				movups xmm3, oword [@a0]
				addps xmm3, xmm1
				movups oword [@a0], xmm3
				add @a0, 16
				add @a1, 16
				sub @a2, 4
				.s1:
				test @a2, @a2
				jz .done
				movss xmm1, dword [@a1]
				mulss xmm1, xmm0
				addss xmm1, dword [@a0]
				movss dword [@a0], xmm1
				add @a0, 4
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 2. mix_stereo_pan_f32(dst, src_mono, frames, gains_lr)
	mix_stereo_pan_f32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				movq xmm0, @a3
				movaps xmm1, xmm0
				shufps xmm0, xmm0, 0x00
				shufps xmm1, xmm1, 0x55
				.v4:
				cmp @a2, 4
				jb .s1
				movups xmm2, oword [@a1]
				movaps xmm3, xmm2
				mulps xmm2, xmm0
				mulps xmm3, xmm1
				movaps xmm4, xmm2
				unpcklps xmm4, xmm3
				unpckhps xmm2, xmm3
				movups xmm5, oword [@a0]
				addps xmm5, xmm4
				movups oword [@a0], xmm5
				movups xmm5, oword [@a0 + 16]
				addps xmm5, xmm2
				movups oword [@a0 + 16], xmm5
				add @a0, 32
				add @a1, 16
				sub @a2, 4
				jmp .v4
				.s1:
				test @a2, @a2
				jz .done
				movss xmm2, dword [@a1]
				movaps xmm3, xmm2
				mulss xmm2, xmm0
				mulss xmm3, xmm1
				addss xmm2, dword [@a0]
				addss xmm3, dword [@a0 + 4]
				movss dword [@a0], xmm2
				movss dword [@a0 + 4], xmm3
				add @a0, 8
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 3. mix_ramp_f32(dst, src, samples, start_step_packed)
	mix_ramp_f32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				test @a2, @a2
				jz .done
				movq xmm0, @a3
				movaps xmm1, xmm0
				shufps xmm0, xmm0, 0x00
				shufps xmm1, xmm1, 0x55
				mov rax, 0x0000000100000000
				movq xmm2, rax
				mov r10, 0x0000000300000002
				movq xmm4, r10
				movlhps xmm2, xmm4
				cvtdq2ps xmm2, xmm2
				mov eax, 0x40800000
				movd xmm3, eax
				shufps xmm3, xmm3, 0
				.v4:
				cmp @a2, 4
				jb .s1_prep
				movaps xmm4, xmm2
				mulps xmm4, xmm1
				addps xmm4, xmm0
				movups xmm5, oword [@a1]
				mulps xmm5, xmm4
				movups xmm4, oword [@a0]
				addps xmm4, xmm5
				movups oword [@a0], xmm4
				addps xmm2, xmm3
				add @a0, 16
				add @a1, 16
				sub @a2, 4
				jmp .v4
				.s1_prep:
				test @a2, @a2
				jz .done
				mov eax, 0x3f800000
				movd xmm3, eax
				.s1:
				movaps xmm4, xmm2
				mulss xmm4, xmm1
				addss xmm4, xmm0
				movss xmm5, dword [@a1]
				mulss xmm5, xmm4
				addss xmm5, dword [@a0]
				movss dword [@a0], xmm5
				addss xmm2, xmm3
				add @a0, 4
				add @a1, 4
				sub @a2, 1
				jnz .s1
				.done:
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 4. i16_to_f32(dst, src, samples)
	i16_to_f32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			if_arch x86_64
				mov eax, 0x38000000
				movd xmm0, eax
				shufps xmm0, xmm0, 0
				.v8:
				cmp @a2, 8
				jb .v4
				movdqu xmm1, oword [@a1]
				movdqa xmm2, xmm1
				movdqa xmm3, xmm1
				punpcklwd xmm2, xmm1
				punpckhwd xmm3, xmm1
				psrad xmm2, 16
				psrad xmm3, 16
				cvtdq2ps xmm2, xmm2
				cvtdq2ps xmm3, xmm3
				mulps xmm2, xmm0
				mulps xmm3, xmm0
				movups oword [@a0], xmm2
				movups oword [@a0 + 16], xmm3
				add @a0, 32
				add @a1, 16
				sub @a2, 8
				jmp .v8
				.v4:
				cmp @a2, 4
				jb .s1
				movq xmm1, qword [@a1]
				punpcklwd xmm1, xmm1
				psrad xmm1, 16
				cvtdq2ps xmm1, xmm1
				mulps xmm1, xmm0
				movups oword [@a0], xmm1
				add @a0, 16
				add @a1, 8
				sub @a2, 4
				.s1:
				test @a2, @a2
				jz .done
				movsx eax, word [@a1]
				cvtsi2ss xmm1, eax
				mulss xmm1, xmm0
				movss dword [@a0], xmm1
				add @a0, 4
				add @a1, 2
				sub @a2, 1
				jmp .s1
				.done:
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 5. f32_to_i16(dst, src, samples)
	f32_to_i16:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			if_arch x86_64
				mov eax, 0xbf800000
				movd xmm0, eax
				shufps xmm0, xmm0, 0
				mov eax, 0x3f800000
				movd xmm1, eax
				shufps xmm1, xmm1, 0
				mov eax, 0x47000000
				movd xmm2, eax
				shufps xmm2, xmm2, 0
				.v8:
				cmp @a2, 8
				jb .v4
				movups xmm3, oword [@a1]
				movaps xmm5, xmm3
				cmpps xmm5, xmm3, 0
				andps xmm3, xmm5
				maxps xmm3, xmm0
				minps xmm3, xmm1
				mulps xmm3, xmm2
				cvtps2dq xmm3, xmm3
				movups xmm4, oword [@a1 + 16]
				movaps xmm5, xmm4
				cmpps xmm5, xmm4, 0
				andps xmm4, xmm5
				maxps xmm4, xmm0
				minps xmm4, xmm1
				mulps xmm4, xmm2
				cvtps2dq xmm4, xmm4
				packssdw xmm3, xmm4
				movdqu oword [@a0], xmm3
				add @a0, 16
				add @a1, 32
				sub @a2, 8
				jmp .v8
				.v4:
				cmp @a2, 4
				jb .s1
				movups xmm3, oword [@a1]
				movaps xmm5, xmm3
				cmpps xmm5, xmm3, 0
				andps xmm3, xmm5
				maxps xmm3, xmm0
				minps xmm3, xmm1
				mulps xmm3, xmm2
				cvtps2dq xmm3, xmm3
				packssdw xmm3, xmm3
				movq qword [@a0], xmm3
				add @a0, 8
				add @a1, 16
				sub @a2, 4
				.s1:
				test @a2, @a2
				jz .done
				movss xmm3, dword [@a1]
				movaps xmm5, xmm3
				cmpss xmm5, xmm3, 0
				andps xmm3, xmm5
				maxss xmm3, xmm0
				minss xmm3, xmm1
				mulss xmm3, xmm2
				cvtss2si eax, xmm3
				cmp eax, 32767
				jle .s1_store
				mov eax, 32767
				.s1_store:
				mov word [@a0], ax
				add @a0, 2
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 6. fir_dot_f32(a, b, taps) -> u32 (IEEE-754 f32 bits)
	fir_dot_f32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			if_arch x86_64
				xorps xmm0, xmm0
				xorps xmm1, xmm1
				xorps xmm2, xmm2
				xorps xmm3, xmm3
				.v16:
				cmp @a2, 16
				jb .combine
				movups xmm4, oword [@a0]
				movups xmm5, oword [@a1]
				mulps xmm4, xmm5
				addps xmm0, xmm4
				movups xmm4, oword [@a0 + 16]
				movups xmm5, oword [@a1 + 16]
				mulps xmm4, xmm5
				addps xmm1, xmm4
				movups xmm4, oword [@a0 + 32]
				movups xmm5, oword [@a1 + 32]
				mulps xmm4, xmm5
				addps xmm2, xmm4
				movups xmm4, oword [@a0 + 48]
				movups xmm5, oword [@a1 + 48]
				mulps xmm4, xmm5
				addps xmm3, xmm4
				add @a0, 64
				add @a1, 64
				sub @a2, 16
				jmp .v16
				.combine:
				addps xmm0, xmm1
				addps xmm2, xmm3
				addps xmm0, xmm2
				.v4:
				cmp @a2, 4
				jb .reduce
				movups xmm4, oword [@a0]
				movups xmm5, oword [@a1]
				mulps xmm4, xmm5
				addps xmm0, xmm4
				add @a0, 16
				add @a1, 16
				sub @a2, 4
				jmp .v4
				.reduce:
				movhlps xmm4, xmm0
				addps xmm0, xmm4
				pshufd xmm4, xmm0, 1
				addss xmm0, xmm4
				.s1:
				test @a2, @a2
				jz .done
				movss xmm4, dword [@a0]
				mulss xmm4, dword [@a1]
				addss xmm0, xmm4
				add @a0, 4
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				movd eax, xmm0
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 7. peak_sumsq_f32(src, samples, out_peak_bits, out_sumsq_f64_bits)
	peak_sumsq_f32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				xorps xmm0, xmm0
				xorpd xmm1, xmm1
				xorpd xmm2, xmm2
				test @a1, @a1
				jz .store
				pcmpeqd xmm3, xmm3
				psrld xmm3, 1
				.v4:
				cmp @a1, 4
				jb .reduce
				movups xmm4, oword [@a0]
				movaps xmm5, xmm4
				cmpps xmm5, xmm4, 0
				andps xmm4, xmm5
				movaps xmm5, xmm4
				andps xmm5, xmm3
				maxps xmm0, xmm5
				cvtps2pd xmm5, xmm4
				mulpd xmm5, xmm5
				addpd xmm1, xmm5
				movhlps xmm4, xmm4
				cvtps2pd xmm5, xmm4
				mulpd xmm5, xmm5
				addpd xmm2, xmm5
				add @a0, 16
				sub @a1, 4
				jmp .v4
				.reduce:
				movhlps xmm4, xmm0
				maxps xmm0, xmm4
				pshufd xmm4, xmm0, 1
				maxss xmm0, xmm4
				addpd xmm1, xmm2
				movhlps xmm4, xmm1
				addsd xmm1, xmm4
				.s1:
				test @a1, @a1
				jz .store
				movss xmm4, dword [@a0]
				movaps xmm5, xmm4
				cmpss xmm5, xmm4, 0
				andps xmm4, xmm5
				movaps xmm5, xmm4
				andps xmm5, xmm3
				maxss xmm0, xmm5
				cvtss2sd xmm5, xmm4
				mulsd xmm5, xmm5
				addsd xmm1, xmm5
				add @a0, 4
				sub @a1, 1
				jmp .s1
				.store:
				test @a2, @a2
				jz .no_peak
				movss dword [@a2], xmm0
				.no_peak:
				test @a3, @a3
				jz .done
				movsd qword [@a3], xmm1
				.done:
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 8. mix_chan_gains_f32(dst, src_mono, gains, frames_and_ch)
	mix_chan_gains_f32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				test @a0, @a0
				jz .done
				test @a1, @a1
				jz .done
				test @a2, @a2
				jz .done
				mov rax, @a3
				shr rax, 32
				jz .done
				mov @a3:32, @a3:32
				test @a3, @a3
				jz .done
				.frame_loop:
				movss xmm0, dword [@a1]
				shufps xmm0, xmm0, 0
				add @a1, 4
				mov r10, @a2
				mov r11, rax
				.v8:
				cmp r11, 8
				jb .v4
				movups xmm1, oword [r10]
				movups xmm2, oword [r10 + 16]
				mulps xmm1, xmm0
				mulps xmm2, xmm0
				movups xmm3, oword [@a0]
				movups xmm4, oword [@a0 + 16]
				addps xmm3, xmm1
				addps xmm4, xmm2
				movups oword [@a0], xmm3
				movups oword [@a0 + 16], xmm4
				add @a0, 32
				add r10, 32
				sub r11, 8
				jmp .v8
				.v4:
				cmp r11, 4
				jb .s1
				movups xmm1, oword [r10]
				mulps xmm1, xmm0
				movups xmm3, oword [@a0]
				addps xmm3, xmm1
				movups oword [@a0], xmm3
				add @a0, 16
				add r10, 16
				sub r11, 4
				.s1:
				test r11, r11
				jz .next_frame
				movss xmm1, dword [r10]
				mulss xmm1, xmm0
				addss xmm1, dword [@a0]
				movss dword [@a0], xmm1
				add @a0, 4
				add r10, 4
				sub r11, 1
				jmp .s1
				.next_frame:
				sub @a3, 1
				jnz .frame_loop
				.done:
				ret
			elseif_arch aarch64
				ret
			end
		end
	end

	// ============================================================================
	// x86-64 AVX2 + FMA3 Implementation (requires=avx2+fma3)
	// ============================================================================

	region text_avx2, exec, requires=avx2+fma3
	// 1. mix_add_f32_avx2(dst, src, samples, gain_bits)
	mix_add_f32_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				vmovd xmm0, @a3:32
				vbroadcastss ymm0, xmm0
				.v16:
				cmp @a2, 16
				jb .v8
				vmovups ymm1, ymmword [@a0]
				vmovups ymm2, ymmword [@a0 + 32]
				vmovups ymm3, ymmword [@a1]
				vmovups ymm4, ymmword [@a1 + 32]
				vfmadd231ps ymm1, ymm3, ymm0
				vfmadd231ps ymm2, ymm4, ymm0
				vmovups ymmword [@a0], ymm1
				vmovups ymmword [@a0 + 32], ymm2
				add @a0, 64
				add @a1, 64
				sub @a2, 16
				jmp .v16
				.v8:
				cmp @a2, 8
				jb .s1
				vmovups ymm1, ymmword [@a0]
				vmovups ymm3, ymmword [@a1]
				vfmadd231ps ymm1, ymm3, ymm0
				vmovups ymmword [@a0], ymm1
				add @a0, 32
				add @a1, 32
				sub @a2, 8
				.s1:
				test @a2, @a2
				jz .done
				vmovss xmm1, dword [@a0]
				vmovss xmm3, dword [@a1]
				vfmadd231ss xmm1, xmm3, xmm0
				vmovss dword [@a0], xmm1
				add @a0, 4
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 2. mix_stereo_pan_f32_avx2(dst, src_mono, frames, gains_lr)
	mix_stereo_pan_f32_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				vmovq xmm0, @a3
				vpshufd xmm1, xmm0, 0x55
				vpshufd xmm2, xmm0, 0x44
				vinsertf128 ymm2, ymm2, xmm2, 1
				.v4:
				cmp @a2, 4
				jb .s1
				vmovups xmm3, oword [@a1]
				vunpcklps xmm4, xmm3, xmm3
				vunpckhps xmm5, xmm3, xmm3
				vinsertf128 ymm4, ymm4, xmm5, 1
				vmovups ymm5, ymmword [@a0]
				vfmadd231ps ymm5, ymm4, ymm2
				vmovups ymmword [@a0], ymm5
				add @a0, 32
				add @a1, 16
				sub @a2, 4
				jmp .v4
				.s1:
				test @a2, @a2
				jz .done
				vmovss xmm3, dword [@a1]
				vmovss xmm4, dword [@a0]
				vmovss xmm5, dword [@a0 + 4]
				vfmadd231ss xmm4, xmm3, xmm0
				vfmadd231ss xmm5, xmm3, xmm1
				vmovss dword [@a0], xmm4
				vmovss dword [@a0 + 4], xmm5
				add @a0, 8
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 3. mix_ramp_f32_avx2(dst, src, samples, start_step_packed)
	mix_ramp_f32_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				test @a2, @a2
				jz .done
				vmovq xmm0, @a3
				vpshufd xmm1, xmm0, 0x55
				vbroadcastss ymm0, xmm0
				vbroadcastss ymm1, xmm1
				mov rax, 0x0000000100000000
				vmovq xmm2, rax
				mov r10, 0x0000000300000002
				vmovq xmm4, r10
				vmovlhps xmm2, xmm2, xmm4
				mov eax, 4
				vmovd xmm4, eax
				vpshufd xmm4, xmm4, 0
				vpaddd xmm4, xmm2, xmm4
				vinserti128 ymm2, ymm2, xmm4, 1
				vcvtdq2ps ymm2, ymm2
				mov eax, 0x41000000
				vmovd xmm3, eax
				vbroadcastss ymm3, xmm3
				.v8:
				cmp @a2, 8
				jb .s1_prep
				vmovaps ymm4, ymm0
				vfmadd231ps ymm4, ymm2, ymm1
				vmovups ymm5, ymmword [@a0]
				vfmadd231ps ymm5, ymm4, ymmword [@a1]
				vmovups ymmword [@a0], ymm5
				vaddps ymm2, ymm2, ymm3
				add @a0, 32
				add @a1, 32
				sub @a2, 8
				jmp .v8
				.s1_prep:
				test @a2, @a2
				jz .done
				mov eax, 0x3f800000
				vmovd xmm3, eax
				.s1:
				vmovaps xmm4, xmm0
				vfmadd231ss xmm4, xmm2, xmm1
				vmovss xmm5, dword [@a0]
				vfmadd231ss xmm5, xmm4, dword [@a1]
				vmovss dword [@a0], xmm5
				vaddss xmm2, xmm2, xmm3
				add @a0, 4
				add @a1, 4
				sub @a2, 1
				jnz .s1
				.done:
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 4. i16_to_f32_avx2(dst, src, samples)
	i16_to_f32_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			if_arch x86_64
				mov eax, 0x38000000
				vmovd xmm0, eax
				vbroadcastss ymm0, xmm0
				.v8:
				cmp @a2, 8
				jb .s1
				vpmovsxwd ymm1, oword [@a1]
				vcvtdq2ps ymm1, ymm1
				vmulps ymm1, ymm1, ymm0
				vmovups ymmword [@a0], ymm1
				add @a0, 32
				add @a1, 16
				sub @a2, 8
				jmp .v8
				.s1:
				test @a2, @a2
				jz .done
				movsx eax, word [@a1]
				vcvtsi2ss xmm1, xmm1, eax
				vmulss xmm1, xmm1, xmm0
				vmovss dword [@a0], xmm1
				add @a0, 4
				add @a1, 2
				sub @a2, 1
				jmp .s1
				.done:
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 5. f32_to_i16_avx2(dst, src, samples)
	f32_to_i16_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			if_arch x86_64
				mov eax, 0xbf800000
				vmovd xmm0, eax
				vbroadcastss ymm0, xmm0
				mov eax, 0x3f800000
				vmovd xmm1, eax
				vbroadcastss ymm1, xmm1
				mov eax, 0x47000000
				vmovd xmm2, eax
				vbroadcastss ymm2, xmm2
				.v8:
				cmp @a2, 8
				jb .s1
				vmovups ymm3, ymmword [@a1]
				vcmpps ymm4, ymm3, ymm3, 0
				vandps ymm3, ymm3, ymm4
				vmaxps ymm3, ymm3, ymm0
				vminps ymm3, ymm3, ymm1
				vmulps ymm3, ymm3, ymm2
				vcvtps2dq ymm3, ymm3
				vextracti128 xmm4, ymm3, 1
				vpackssdw xmm3, xmm3, xmm4
				vmovdqu oword [@a0], xmm3
				add @a0, 16
				add @a1, 32
				sub @a2, 8
				jmp .v8
				.s1:
				test @a2, @a2
				jz .done
				vmovss xmm3, dword [@a1]
				vcmpss xmm4, xmm3, xmm3, 0
				vandps xmm3, xmm3, xmm4
				vmaxss xmm3, xmm3, xmm0
				vminss xmm3, xmm3, xmm1
				vmulss xmm3, xmm3, xmm2
				vcvtss2si eax, xmm3
				cmp eax, 32767
				jle .s1_store
				mov eax, 32767
				.s1_store:
				mov word [@a0], ax
				add @a0, 2
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 6. fir_dot_f32_avx2(a, b, taps) -> u32 (IEEE-754 f32 bits)
	fir_dot_f32_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			if_arch x86_64
				vxorps ymm0, ymm0, ymm0
				vxorps ymm1, ymm1, ymm1
				vxorps ymm2, ymm2, ymm2
				vxorps ymm3, ymm3, ymm3
				.v32:
				cmp @a2, 32
				jb .combine
				vmovups ymm4, ymmword [@a0]
				vfmadd231ps ymm0, ymm4, ymmword [@a1]
				vmovups ymm4, ymmword [@a0 + 32]
				vfmadd231ps ymm1, ymm4, ymmword [@a1 + 32]
				vmovups ymm4, ymmword [@a0 + 64]
				vfmadd231ps ymm2, ymm4, ymmword [@a1 + 64]
				vmovups ymm4, ymmword [@a0 + 96]
				vfmadd231ps ymm3, ymm4, ymmword [@a1 + 96]
				add @a0, 128
				add @a1, 128
				sub @a2, 32
				jmp .v32
				.combine:
				vaddps ymm0, ymm0, ymm1
				vaddps ymm2, ymm2, ymm3
				vaddps ymm0, ymm0, ymm2
				.v8:
				cmp @a2, 8
				jb .reduce
				vmovups ymm4, ymmword [@a0]
				vfmadd231ps ymm0, ymm4, ymmword [@a1]
				add @a0, 32
				add @a1, 32
				sub @a2, 8
				jmp .v8
				.reduce:
				vextractf128 xmm4, ymm0, 1
				vaddps xmm0, xmm0, xmm4
				vpshufd xmm4, xmm0, 0x4E
				vaddps xmm0, xmm0, xmm4
				vpshufd xmm4, xmm0, 0x01
				vaddss xmm0, xmm0, xmm4
				.s1:
				test @a2, @a2
				jz .done
				vmovss xmm4, dword [@a0]
				vfmadd231ss xmm0, xmm4, dword [@a1]
				add @a0, 4
				add @a1, 4
				sub @a2, 1
				jmp .s1
				.done:
				vmovd eax, xmm0
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 7. peak_sumsq_f32_avx2(src, samples, out_peak_bits, out_sumsq_f64_bits)
	peak_sumsq_f32_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				vxorps ymm0, ymm0, ymm0
				vxorpd ymm1, ymm1, ymm1
				vxorpd ymm2, ymm2, ymm2
				test @a1, @a1
				jz .store
				vpcmpeqd ymm3, ymm3, ymm3
				vpsrld ymm3, ymm3, 1
				.v8:
				cmp @a1, 8
				jb .reduce
				vmovups ymm4, ymmword [@a0]
				vcmpps ymm5, ymm4, ymm4, 0
				vandps ymm4, ymm4, ymm5
				vandps ymm5, ymm4, ymm3
				vmaxps ymm0, ymm0, ymm5
				vcvtps2pd ymm5, xmm4
				vfmadd231pd ymm1, ymm5, ymm5
				vextractf128 xmm4, ymm4, 1
				vcvtps2pd ymm5, xmm4
				vfmadd231pd ymm2, ymm5, ymm5
				add @a0, 32
				sub @a1, 8
				jmp .v8
				.reduce:
				vextractf128 xmm4, ymm0, 1
				vmaxps xmm0, xmm0, xmm4
				vpshufd xmm4, xmm0, 0x4E
				vmaxps xmm0, xmm0, xmm4
				vpshufd xmm4, xmm0, 0x01
				vmaxss xmm0, xmm0, xmm4
				vaddpd ymm1, ymm1, ymm2
				vextractf128 xmm4, ymm1, 1
				vaddpd xmm1, xmm1, xmm4
				vpshufd xmm4, xmm1, 0x4E
				vaddsd xmm1, xmm1, xmm4
				.s1:
				test @a1, @a1
				jz .store
				vmovss xmm4, dword [@a0]
				vcmpss xmm5, xmm4, xmm4, 0
				vandps xmm4, xmm4, xmm5
				vandps xmm5, xmm4, xmm3
				vmaxss xmm0, xmm0, xmm5
				vcvtss2sd xmm5, xmm5, xmm4
				vfmadd231sd xmm1, xmm5, xmm5
				add @a0, 4
				sub @a1, 1
				jmp .s1
				.store:
				test @a2, @a2
				jz .no_peak
				vmovss dword [@a2], xmm0
				.no_peak:
				test @a3, @a3
				jz .done
				vmovsd qword [@a3], xmm1
				.done:
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end

	// 8. mix_chan_gains_f32_avx2(dst, src_mono, gains, frames_and_ch)
	mix_chan_gains_f32_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch x86_64
				test @a0, @a0
				jz .done
				test @a1, @a1
				jz .done
				test @a2, @a2
				jz .done
				mov rax, @a3
				shr rax, 32
				jz .done
				mov @a3:32, @a3:32
				test @a3, @a3
				jz .done
				.frame_loop:
				vbroadcastss ymm0, dword [@a1]
				add @a1, 4
				mov r10, @a2
				mov r11, rax
				.v16:
				cmp r11, 16
				jb .v8
				vmovups ymm1, ymmword [@a0]
				vmovups ymm2, ymmword [@a0 + 32]
				vmovups ymm3, ymmword [r10]
				vmovups ymm4, ymmword [r10 + 32]
				vfmadd231ps ymm1, ymm3, ymm0
				vfmadd231ps ymm2, ymm4, ymm0
				vmovups ymmword [@a0], ymm1
				vmovups ymmword [@a0 + 32], ymm2
				add @a0, 64
				add r10, 64
				sub r11, 16
				jmp .v16
				.v8:
				cmp r11, 8
				jb .v4
				vmovups ymm1, ymmword [@a0]
				vmovups ymm3, ymmword [r10]
				vfmadd231ps ymm1, ymm3, ymm0
				vmovups ymmword [@a0], ymm1
				add @a0, 32
				add r10, 32
				sub r11, 8
				.v4:
				cmp r11, 4
				jb .s1
				vmovups xmm1, oword [@a0]
				vmovups xmm3, oword [r10]
				vfmadd231ps xmm1, xmm3, xmm0
				vmovups oword [@a0], xmm1
				add @a0, 16
				add r10, 16
				sub r11, 4
				.s1:
				test r11, r11
				jz .next_frame
				vmovss xmm1, dword [@a0]
				vmovss xmm3, dword [r10]
				vfmadd231ss xmm1, xmm3, xmm0
				vmovss dword [@a0], xmm1
				add @a0, 4
				add r10, 4
				sub r11, 1
				jmp .s1
				.next_frame:
				sub @a3, 1
				jnz .frame_loop
				.done:
				vzeroupper
				ret
			elseif_arch aarch64
				ret
			end
		end
	end
else
	assert 0
end
