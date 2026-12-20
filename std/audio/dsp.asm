// std/audio/dsp.asm — Layer 1: Freestanding Audio DSP (Biquad, Compressor, Delay, Reverb, Spatializer, Osc, ADSR)
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/math/f64_bits.asm (0 bytes on import, zero OS imports, zero globals).
// Regions: rodata (align=16), text (align=16) (callers emitting dsp.text must also emit dsp.rodata and fb.text).
// ABI:
//   All public and internal routines take <= 4 GP arguments (abi.arg0..arg3).
//   Float arguments in GP contracts are IEEE-754 f32 bit patterns (or packed u64 of two f32 bit patterns).
//   All FP arithmetic delegates to std/math/f64_bits.asm (volatile FP regs only; zero callee-saved FP regs touched).
//   Pin-safe: never touches abi.s5, r15, x28, or x18.

module_version 1, 0, 0

import "types.asm" as at
import "std/math/f64_bits.asm" as fb

// ---- IEEE-754 Constants ----
_F64_ZERO = 0x0000000000000000
_F64_DENORM = 0x3AF357C299A88EA7
_F64_INF_BITS = 0x7FF0000000000000
_F64_1E_12 = 0x3D719799812DEA11
_F64_1E_9 = 0x3E112E0BE826D695
_F64_001 = 0x3F50624DD2F1A9FC
_F64_015 = 0x3F8EB851EB851EB8
_F64_011 = 0x3FBC28F5C28F5C29
_F64_01848 = 0x3FC7A786C226809D
_F64_028 = 0x3FD1EB851EB851EC
_F64_040 = 0x3FD999999999999A
_F64_0499 = 0x3FDFEF9DB22D0E56
_F64_HALF = 0x3FE0000000000000
_F64_070 = 0x3FE6666666666666
_F64_099 = 0x3FEFAE147AE147AE
_F64_NEG_099 = 0xBFEFAE147AE147AE
_F64_ONE = 0x3FF0000000000000
_F64_NEG_ONE = 0xBFF0000000000000
_F64_TWO = 0x4000000000000000
_F64_FOUR = 0x4010000000000000
_F64_TAU = 0x401921FB54442D18
_F64_10 = 0x4024000000000000
_F64_60 = 0x404E000000000000
_F64_NEG_60 = 0xC04E000000000000
_F64_100 = 0x4059000000000000
_F64_44100 = 0x40E5888000000000
_F64_NEG_120 = 0xC05E000000000000
_F64_FLT_MAX = 0x47EFFFFFE0000000
_F64_NEG_FLT_MAX = 0xC7EFFFFFE0000000
_F64_LN10_20 = 0x3FBD791C5F888823
_F64_20_LN10 = 0x40215F2CED384F28
_F64_LN10_40 = 0x3FAD791C5F888823
_F64_INV_2P31 = 0x3E00000000000000

// Paul Kellet 3-pole pink noise filter constants
_F64_PK_A0 = 0x3FEFECBFB15B573F
_F64_PK_B0 = 0x3FB95B1422CCB3A2
_F64_PK_A1 = 0x3FEED0E560418937
_F64_PK_B1 = 0x3FD2FA1FEC2E91E4
_F64_PK_A2 = 0x3FE23D70A3D70A3D
_F64_PK_B2 = 0x3FF0D7D2D5248A23

_F32_ZERO = 0x00000000
_F32_ABS_MASK = 0x7FFFFFFF
_F32_INF_BITS = 0x7F800000
_F32_020 = 0x3E4CCCCD
_F32_030 = 0x3E99999A
_F32_033 = 0x3EA8F5C3
_F32_HALF = 0x3F000000
_F32_067 = 0x3F2B851F
_F32_070 = 0x3F333333
_F32_ONE = 0x3F800000
_F32_FOUR = 0x40800000
_F32_M12_LIN = 0x3E809BCC

_RNG_DEFAULT_SEED = 0x12345678

// Freeverb internal metadata layout (512 bytes total header before f32 pool):
//   16 CombMeta entries (0..7 = L, 8..15 = R), 24 bytes each = 384 bytes:
//     +0:  offset_f32 (u32)
//     +4:  len        (u32)
//     +8:  idx        (u32)
//     +12: _pad       (u32)
//     +16: fstore_f64 (u64)
//   8 ApMeta entries (0..3 = L, 4..7 = R), 16 bytes each = 128 bytes:
//     +0:  offset_f32 (u32)
//     +4:  len        (u32)
//     +8:  idx        (u32)
//     +12: _pad       (u32)
_RV_COMB_STRIDE = 24
_RV_AP_OFFSET = 384
_RV_AP_STRIDE = 16
_RV_POOL_OFFSET = 512

// ---- Internal Contracts ----

contract _flush_denormal_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _sanitize_f32_to_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

contract _sanitize_f64_to_f32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

contract _db_to_lin
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

contract _lin_to_db
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

contract _ms_to_coeff
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

contract _polyblep
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

contract _scale_rv_len
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// ---- Public Contracts ----

// hydro: function biquad_design(out_coeffs: *at.BiquadCoeffs, desc: *const at.BiquadDesign): i32
contract biquad_design
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// hydro: function biquad_reset(states: *at.BiquadState, channels: u32)
contract biquad_reset
	inputs    abi.arg0, abi.arg1
	clobbers  abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function biquad_process_f32(coeffs: *const at.BiquadCoeffs, states: *at.BiquadState, buf: *f32, frames_and_ch: u64): i32
contract biquad_process_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 320
	stack_net 0
end

// hydro: function comp_init(comp: *at.Compressor, sample_rate: u32): i32
contract comp_init
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function comp_set_curve(comp: *at.Compressor, thresh_ratio: u64, knee_makeup: u64): i32
contract comp_set_curve
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function comp_set_timing(comp: *at.Compressor, attack_release_ms: u64, gate_db_and_rms: u64): i32
contract comp_set_timing
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 224
	stack_net 0
end

// hydro: function comp_process_f32(comp: *at.Compressor, buf: *f32, frames: u32, channels: u32): i32
contract comp_process_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 320
	stack_net 0
end

// hydro: function delay_init(dl: *at.DelayLine, buf: *f32, cap_samples: u32): i32
contract delay_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

// hydro: function delay_set_params(dl: *at.DelayLine, delay_fb: u64, damp_mix: u64): i32
contract delay_set_params
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function delay_process_f32(dl: *at.DelayLine, buf: *f32, samples: u32): i32
contract delay_process_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 304
	stack_net 0
end

// hydro: function reverb_query_bytes(sample_rate: u32): usize
contract reverb_query_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

// hydro: function reverb_init(rv: *at.Reverb, mem: *u8, mem_bytes: usize, sample_rate: u32): i32
contract reverb_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// hydro: function reverb_set_params(rv: *at.Reverb, room_damp: u64, wet_dry: u64): i32
contract reverb_set_params
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function reverb_process_stereo_f32(rv: *at.Reverb, buf: *f32, frames: u32): i32
contract reverb_process_stereo_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 336
	stack_net 0
end

// hydro: function spatial_compute(params: *const at.SpatialParams, model: u32, out: *at.SpatialOut): i32
contract spatial_compute
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// hydro: function osc_init(osc: *at.Oscillator, sample_rate: u32, kind: u32, freq_bits: u32): i32
contract osc_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// hydro: function osc_set_freq(osc: *at.Oscillator, freq_bits: u32): i32
contract osc_set_freq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

// hydro: function osc_generate_f32(osc: *at.Oscillator, dst: *f32, samples: u32): i32
contract osc_generate_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// hydro: function adsr_init(env: *at.Adsr, sample_rate: u32, atk_dec_ms: u64, sus_rel: u64): i32
contract adsr_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// hydro: function adsr_trigger(env: *at.Adsr)
contract adsr_trigger
	inputs    abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function adsr_release(env: *at.Adsr)
contract adsr_release
	inputs    abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function adsr_process_f32(env: *at.Adsr, buf: *f32, frames: u32, channels: u32): i32
contract adsr_process_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Read-Only Constant Tables
// ============================================================================
region rodata, align=16

// Jezar's Freeverb 44.1 kHz delay lengths (16 combs: 8 L + 8 R; 8 allpasses: 4 L + 4 R)
_rv_comb_lens:
	dword 1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617
	dword 1139, 1211, 1300, 1379, 1445, 1514, 1580, 1640

_rv_ap_lens:
	dword 556, 441, 341, 225
	dword 579, 464, 364, 248

end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- Internal Helpers ----

// Flush subnormal / near-zero (|x| < 1e-24) and non-finite (NaN / +-Inf) f64 -> 0.0
align 16
_flush_denormal_f64:
	do
		let val @ abi.arg0, rv @ abi.ret0, mag @ abi.t0, thr @ abi.t1
		mag = val
		mag <<= 1
		mag >>= 1
		movi @thr, _F64_DENORM
		if mag <u thr then
			rv = 0
		else
			movi @thr, _F64_INF_BITS
			if mag >=u thr then
				rv = 0
			else
				rv := val
			end
		end
		ret
	end

// Convert f32 bits -> finite f64 bits (NaN / +-Inf -> 0.0)
align 16
_sanitize_f32_to_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = a0
		t0 &= _F32_ABS_MASK
		movi @t1, _F32_INF_BITS
		if t0 >=u t1 then
			r0 = 0
		else
			frame save abi.lr, align 16
				invoke fb.from_f32
			end
		end
		ret
	end

// Convert f64 bits -> finite f32 bits (flush subnormals & non-finite -> 0.0; clamp to +-FLT_MAX)
align 16
_sanitize_f64_to_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke _flush_denormal_f64
			a0 := r0
			movi @a1, _F64_NEG_FLT_MAX
			movi @a2, _F64_FLT_MAX
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
		end
		ret
	end

// Convert dB (f64) -> linear gain 10^(db / 20) = exp(db * ln(10)/20)
align 16
_db_to_lin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			movi @a1, _F64_LN10_20
			invoke fb.mul
			a0 := r0
			invoke fb.exp
		end
		ret
	end

// Convert linear gain (f64 > 0) -> dB = 20 * log10(x) = log(x) * (20 / ln(10))
align 16
_lin_to_db:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke fb.log
			a0 := r0
			movi @a1, _F64_20_LN10
			invoke fb.mul
		end
		ret
	end

// Compute one-pole smoothing coeff: exp(-1 / (ms * 0.001 * sr))
// arg0 = ms (f64), arg1 = sr (f64)
align 16
_ms_to_coeff:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let ms_v @ abi.s0, sr_v @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ms_v = a0
			sr_v = a1
			a0 = ms_v
			a1 = 0
			invoke fb.cmp_gt
			if r0 == 0 then
				r0 = 0
			else
				a0 = ms_v
				movi @a1, _F64_001
				invoke fb.mul
				a0 := r0
				a1 = sr_v
				invoke fb.mul
				a1 = r0
				movi @a0, _F64_NEG_ONE
				invoke fb.div
				a0 := r0
				invoke fb.exp
			end
		end
		ret
	end

// PolyBLEP residual for anti-aliased saw/square
// arg0 = t (f64 in [0,1)), arg1 = dt (f64)
align 16
_polyblep:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let tv @ abi.s0, dtv @ abi.s1, uv @ abi.s2, u2 @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			tv = a0
			dtv = a1
			a0 = dtv
			a1 = 0
			invoke fb.cmp_le
			if r0 ~= 0 then
				r0 = 0
			else
				a0 = tv
				a1 = dtv
				invoke fb.cmp_lt
				if r0 ~= 0 then
					// u = t / dt; return u + u - u*u - 1.0
					a0 = tv
					a1 = dtv
					invoke fb.div
					uv = r0
					a0 = uv
					a1 = uv
					invoke fb.mul
					u2 = r0
					a0 = uv
					a1 = uv
					invoke fb.add
					a0 := r0
					a1 = u2
					invoke fb.sub
					a0 := r0
					movi @a1, _F64_ONE
					invoke fb.sub
				else
					// if t > 1.0 - dt: u = (t - 1.0) / dt; return u*u + u + u + 1.0
					movi @a0, _F64_ONE
					a1 = dtv
					invoke fb.sub
					a1 = r0
					a0 = tv
					invoke fb.cmp_gt
					if r0 ~= 0 then
						a0 = tv
						movi @a1, _F64_ONE
						invoke fb.sub
						a0 := r0
						a1 = dtv
						invoke fb.div
						uv = r0
						a0 = uv
						a1 = uv
						invoke fb.mul
						u2 = r0
						a0 = uv
						a1 = uv
						invoke fb.add
						a0 := r0
						a1 = u2
						invoke fb.add
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.add
					else
						r0 = 0
					end
				end
			end
		end
		ret
	end

// Scale Jezar's 44.1kHz length to target sample_rate: max(4, (base * sr + 22050) / 44100)
align 16
_scale_rv_len:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			a0 *= a1
			movi @t0, 22050
			a0 += t0
			invoke fb.from_u64
			a0 := r0
			movi @a1, _F64_44100
			invoke fb.div
			a0 := r0
			invoke fb.to_u64
			if r0 <u 4 then
				r0 = 4
			end
		end
		ret
	end

// ============================================================================
// 1. RBJ Biquad IIR Filter
// ============================================================================

align 16
biquad_design:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let out_p @ abi.s0, desc_p @ abi.s1, kind_v @ abi.s2
		let cw @ abi.s3, alph @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(freq_v: u64, q_v: u64, gdb_v: u64, sr_v: u64, av: u64, tsa: u64, cb0: u64, cb1: u64, cb2: u64, ca0: u64, ca1: u64, ca2: u64, ap1: u64, am1: u64, ap1c: u64, am1c: u64), align 16
			out_p = a0
			desc_p = a1
			if out_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if desc_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			kind_v = mem32[desc_p + at.BiquadDesign.kind]
			if kind_v >u at.FilterKind.HIGH_SHELF then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem32[desc_p + at.BiquadDesign.sample_rate]
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			invoke fb.from_u64
			mem64[stack + frame.sr_v] = r0

			a0 = mem32[desc_p + at.BiquadDesign.freq_f32]
			invoke fb.from_f32
			mem64[stack + frame.freq_v] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0 = mem32[desc_p + at.BiquadDesign.q_f32]
			invoke fb.from_f32
			mem64[stack + frame.q_v] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0 = mem32[desc_p + at.BiquadDesign.gain_db_f32]
			invoke fb.from_f32
			mem64[stack + frame.gdb_v] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Validate freq > 0, freq < sr * 0.499, q > 0
			a0 = mem64[stack + frame.freq_v]
			a1 = 0
			invoke fb.cmp_gt
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem64[stack + frame.sr_v]
			movi @a1, _F64_0499
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.freq_v]
			invoke fb.cmp_lt
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem64[stack + frame.q_v]
			a1 = 0
			invoke fb.cmp_gt
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// w0 = 2 * pi * freq / sr
			movi @a0, _F64_TAU
			a1 = mem64[stack + frame.freq_v]
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.sr_v]
			invoke fb.div
			mem64[stack + frame.ap1] = r0
			a0 := r0
			invoke fb.cos
			cw = r0
			a0 = mem64[stack + frame.ap1]
			invoke fb.sin
			mem64[stack + frame.am1] = r0
			movi @a0, _F64_TWO
			a1 = mem64[stack + frame.q_v]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.am1]
			invoke fb.div
			alph = r0

			// Default a1 = -2 * cos(w0) for kinds 0..5
			movi @a0, _F64_TWO
			a1 = cw
			invoke fb.mul
			a0 := r0
			invoke fb.neg
			mem64[stack + frame.ca1] = r0

			match kind_v
				when at.FilterKind.LOWPASS then
					movi @a0, _F64_ONE
					a1 = cw
					invoke fb.sub
					mem64[stack + frame.cb1] = r0
					a0 := r0
					movi @a1, _F64_HALF
					invoke fb.mul
					mem64[stack + frame.cb0] = r0
					mem64[stack + frame.cb2] = r0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.add
					mem64[stack + frame.ca0] = r0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.sub
					mem64[stack + frame.ca2] = r0
				when at.FilterKind.HIGHPASS then
					movi @a0, _F64_ONE
					a1 = cw
					invoke fb.add
					mem64[stack + frame.ap1] = r0
					a0 := r0
					movi @a1, _F64_HALF
					invoke fb.mul
					mem64[stack + frame.cb0] = r0
					mem64[stack + frame.cb2] = r0
					a0 = mem64[stack + frame.ap1]
					invoke fb.neg
					mem64[stack + frame.cb1] = r0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.add
					mem64[stack + frame.ca0] = r0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.sub
					mem64[stack + frame.ca2] = r0
				when at.FilterKind.BANDPASS then
					mem64[stack + frame.cb0] = alph
					a0 = 0
					mem64[stack + frame.cb1] = a0
					a0 = alph
					invoke fb.neg
					mem64[stack + frame.cb2] = r0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.add
					mem64[stack + frame.ca0] = r0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.sub
					mem64[stack + frame.ca2] = r0
				when at.FilterKind.NOTCH then
					movi @a0, _F64_ONE
					mem64[stack + frame.cb0] = a0
					mem64[stack + frame.cb2] = a0
					a0 = mem64[stack + frame.ca1]
					mem64[stack + frame.cb1] = a0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.add
					mem64[stack + frame.ca0] = r0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.sub
					mem64[stack + frame.ca2] = r0
				when at.FilterKind.ALLPASS then
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.sub
					mem64[stack + frame.cb0] = r0
					mem64[stack + frame.ca2] = r0
					a0 = mem64[stack + frame.ca1]
					mem64[stack + frame.cb1] = a0
					movi @a0, _F64_ONE
					a1 = alph
					invoke fb.add
					mem64[stack + frame.cb2] = r0
					mem64[stack + frame.ca0] = r0
				when at.FilterKind.PEAKING then
					a0 = mem64[stack + frame.gdb_v]
					movi @a1, _F64_LN10_40
					invoke fb.mul
					a0 := r0
					invoke fb.exp
					mem64[stack + frame.av] = r0
					a1 = r0
					a0 = alph
					invoke fb.mul
					mem64[stack + frame.ap1] = r0
					a0 = alph
					a1 = mem64[stack + frame.av]
					invoke fb.div
					mem64[stack + frame.am1] = r0
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.ap1]
					invoke fb.add
					mem64[stack + frame.cb0] = r0
					a0 = mem64[stack + frame.ca1]
					mem64[stack + frame.cb1] = a0
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.ap1]
					invoke fb.sub
					mem64[stack + frame.cb2] = r0
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.am1]
					invoke fb.add
					mem64[stack + frame.ca0] = r0
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.am1]
					invoke fb.sub
					mem64[stack + frame.ca2] = r0
				when at.FilterKind.LOW_SHELF then
					a0 = mem64[stack + frame.gdb_v]
					movi @a1, _F64_LN10_40
					invoke fb.mul
					a0 := r0
					invoke fb.exp
					mem64[stack + frame.av] = r0
					a0 := r0
					invoke fb.sqrt
					a0 := r0
					movi @a1, _F64_TWO
					invoke fb.mul
					a0 := r0
					a1 = alph
					invoke fb.mul
					mem64[stack + frame.tsa] = r0
					a0 = mem64[stack + frame.av]
					movi @a1, _F64_ONE
					invoke fb.add
					mem64[stack + frame.ap1] = r0
					a0 = mem64[stack + frame.av]
					movi @a1, _F64_ONE
					invoke fb.sub
					mem64[stack + frame.am1] = r0
					a0 = mem64[stack + frame.ap1]
					a1 = cw
					invoke fb.mul
					mem64[stack + frame.ap1c] = r0
					a0 = mem64[stack + frame.am1]
					a1 = cw
					invoke fb.mul
					mem64[stack + frame.am1c] = r0

					// b0 = A * ((A+1) - (A-1)*cos + tsa)
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.av]
					invoke fb.mul
					mem64[stack + frame.cb0] = r0

					// b1 = 2 * A * ((A-1) - (A+1)*cos)
					a0 = mem64[stack + frame.am1]
					a1 = mem64[stack + frame.ap1c]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.av]
					invoke fb.mul
					a0 := r0
					movi @a1, _F64_TWO
					invoke fb.mul
					mem64[stack + frame.cb1] = r0

					// b2 = A * ((A+1) - (A-1)*cos - tsa)
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.av]
					invoke fb.mul
					mem64[stack + frame.cb2] = r0

					// a0 = (A+1) + (A-1)*cos + tsa
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.add
					mem64[stack + frame.ca0] = r0

					// a1 = -2 * ((A-1) + (A+1)*cos)
					a0 = mem64[stack + frame.am1]
					a1 = mem64[stack + frame.ap1c]
					invoke fb.add
					a0 := r0
					movi @a1, _F64_TWO
					invoke fb.mul
					a0 := r0
					invoke fb.neg
					mem64[stack + frame.ca1] = r0

					// a2 = (A+1) + (A-1)*cos - tsa
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.sub
					mem64[stack + frame.ca2] = r0
				when at.FilterKind.HIGH_SHELF then
					a0 = mem64[stack + frame.gdb_v]
					movi @a1, _F64_LN10_40
					invoke fb.mul
					a0 := r0
					invoke fb.exp
					mem64[stack + frame.av] = r0
					a0 := r0
					invoke fb.sqrt
					a0 := r0
					movi @a1, _F64_TWO
					invoke fb.mul
					a0 := r0
					a1 = alph
					invoke fb.mul
					mem64[stack + frame.tsa] = r0
					a0 = mem64[stack + frame.av]
					movi @a1, _F64_ONE
					invoke fb.add
					mem64[stack + frame.ap1] = r0
					a0 = mem64[stack + frame.av]
					movi @a1, _F64_ONE
					invoke fb.sub
					mem64[stack + frame.am1] = r0
					a0 = mem64[stack + frame.ap1]
					a1 = cw
					invoke fb.mul
					mem64[stack + frame.ap1c] = r0
					a0 = mem64[stack + frame.am1]
					a1 = cw
					invoke fb.mul
					mem64[stack + frame.am1c] = r0

					// b0 = A * ((A+1) + (A-1)*cos + tsa)
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.av]
					invoke fb.mul
					mem64[stack + frame.cb0] = r0

					// b1 = -2 * A * ((A-1) + (A+1)*cos)
					a0 = mem64[stack + frame.am1]
					a1 = mem64[stack + frame.ap1c]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.av]
					invoke fb.mul
					a0 := r0
					movi @a1, _F64_TWO
					invoke fb.mul
					a0 := r0
					invoke fb.neg
					mem64[stack + frame.cb1] = r0

					// b2 = A * ((A+1) + (A-1)*cos - tsa)
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.av]
					invoke fb.mul
					mem64[stack + frame.cb2] = r0

					// a0 = (A+1) - (A-1)*cos + tsa
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.add
					mem64[stack + frame.ca0] = r0

					// a1 = 2 * ((A-1) - (A+1)*cos)
					a0 = mem64[stack + frame.am1]
					a1 = mem64[stack + frame.ap1c]
					invoke fb.sub
					a0 := r0
					movi @a1, _F64_TWO
					invoke fb.mul
					mem64[stack + frame.ca1] = r0

					// a2 = (A+1) - (A-1)*cos - tsa
					a0 = mem64[stack + frame.ap1]
					a1 = mem64[stack + frame.am1c]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.tsa]
					invoke fb.sub
					mem64[stack + frame.ca2] = r0
			end

			// Normalize by a0
			movi @a0, _F64_ONE
			a1 = mem64[stack + frame.ca0]
			invoke fb.div
			mem64[stack + frame.ap1] = r0

			a0 = mem64[stack + frame.cb0]
			a1 = mem64[stack + frame.ap1]
			invoke fb.mul
			mem64[out_p + at.BiquadCoeffs.b0] = r0

			a0 = mem64[stack + frame.cb1]
			a1 = mem64[stack + frame.ap1]
			invoke fb.mul
			mem64[out_p + at.BiquadCoeffs.b1] = r0

			a0 = mem64[stack + frame.cb2]
			a1 = mem64[stack + frame.ap1]
			invoke fb.mul
			mem64[out_p + at.BiquadCoeffs.b2] = r0

			a0 = mem64[stack + frame.ca1]
			a1 = mem64[stack + frame.ap1]
			invoke fb.mul
			mem64[out_p + at.BiquadCoeffs.a1] = r0

			a0 = mem64[stack + frame.ca2]
			a1 = mem64[stack + frame.ap1]
			invoke fb.mul
			mem64[out_p + at.BiquadCoeffs.a2] = r0

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
biquad_reset:
	do
		let st @ abi.arg0, ch_cnt @ abi.arg1, z @ abi.ret0, p @ abi.t0, n @ abi.t1
		if st == 0 then
			ret
		end
		n:32 = ch_cnt:32
		p = st
		z = 0
		while n ~= 0 do
			mem64[p + at.BiquadState.z1] = z
			mem64[p + at.BiquadState.z2] = z
			p += at.BiquadState.SIZE
			n -= 1
		end
		ret
	end

align 16
biquad_process_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let cur_buf @ abi.s0, stride @ abi.s1, rem @ abi.s2, z1v @ abi.s3, z2v @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st_p: u64, base_buf: u64, frames_n: u64, ch_cnt: u64, cur_ch: u64, cb0: u64, cb1: u64, cb2: u64, ca1: u64, ca2: u64, xv: u64, yv: u64, tmpv: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			mem64[stack + frame.st_p] = a1
			mem64[stack + frame.base_buf] = a2

			// Unpack frames_and_ch: low32 = frames, high32 = channels
			rem:32 = a3:32
			mem64[stack + frame.frames_n] = rem
			stride = a3
			stride >>= 32
			if stride == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			mem64[stack + frame.ch_cnt] = stride
			if rem == 0 then
				r0 = at.Status.OK
				goto .done
			end
			if a2 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Cache coefficients in locals
			a1 = mem64[a0 + at.BiquadCoeffs.b0]
			mem64[stack + frame.cb0] = a1
			a1 = mem64[a0 + at.BiquadCoeffs.b1]
			mem64[stack + frame.cb1] = a1
			a1 = mem64[a0 + at.BiquadCoeffs.b2]
			mem64[stack + frame.cb2] = a1
			a1 = mem64[a0 + at.BiquadCoeffs.a1]
			mem64[stack + frame.ca1] = a1
			a1 = mem64[a0 + at.BiquadCoeffs.a2]
			mem64[stack + frame.ca2] = a1

			// stride = channels * 4 bytes
			stride <<= 2
			a0 = 0
			mem64[stack + frame.cur_ch] = a0
			a1 = mem64[stack + frame.ch_cnt]
			while a0 <u a1 do
				// Load state for channel cur_ch
				a0 <<= 4
				a1 = mem64[stack + frame.st_p]
				a0 += a1
				z1v = mem64[a0 + at.BiquadState.z1]
				z2v = mem64[a0 + at.BiquadState.z2]
				a0 = z1v
				invoke _flush_denormal_f64
				z1v = r0
				a0 = z2v
				invoke _flush_denormal_f64
				z2v = r0

				// cur_buf = base_buf + cur_ch * 4
				cur_buf = mem64[stack + frame.cur_ch]
				cur_buf <<= 2
				a0 = mem64[stack + frame.base_buf]
				cur_buf += a0
				rem = mem64[stack + frame.frames_n]
				while rem ~= 0 do
					a0 = mem32[cur_buf]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.xv] = r0

					// y = b0 * x + z1
					a1 = r0
					a0 = mem64[stack + frame.cb0]
					invoke fb.mul
					a0 := r0
					a1 = z1v
					invoke fb.add
					mem64[stack + frame.yv] = r0

					// z1 = b1 * x - a1 * y + z2
					a0 = mem64[stack + frame.cb1]
					a1 = mem64[stack + frame.xv]
					invoke fb.mul
					mem64[stack + frame.tmpv] = r0
					a0 = mem64[stack + frame.ca1]
					a1 = mem64[stack + frame.yv]
					invoke fb.mul
					a1 = r0
					a0 = mem64[stack + frame.tmpv]
					invoke fb.sub
					a0 := r0
					a1 = z2v
					invoke fb.add
					a0 := r0
					invoke _flush_denormal_f64
					z1v = r0

					// z2 = b2 * x - a2 * y
					a0 = mem64[stack + frame.cb2]
					a1 = mem64[stack + frame.xv]
					invoke fb.mul
					mem64[stack + frame.tmpv] = r0
					a0 = mem64[stack + frame.ca2]
					a1 = mem64[stack + frame.yv]
					invoke fb.mul
					a1 = r0
					a0 = mem64[stack + frame.tmpv]
					invoke fb.sub
					a0 := r0
					invoke _flush_denormal_f64
					z2v = r0

					// Store y as f32
					a0 = mem64[stack + frame.yv]
					invoke _sanitize_f64_to_f32
					mem32[cur_buf] = r0:32

					cur_buf += stride
					rem -= 1
				end

				// Store updated state for channel cur_ch
				a0 = mem64[stack + frame.cur_ch]
				a1 = a0
				a1 <<= 4
				cur_buf = mem64[stack + frame.st_p]
				a1 += cur_buf
				mem64[a1 + at.BiquadState.z1] = z1v
				mem64[a1 + at.BiquadState.z2] = z2v

				a0 += 1
				mem64[stack + frame.cur_ch] = a0
				a1 = mem64[stack + frame.ch_cnt]
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 2. Dynamics Processor (Compressor / Limiter / Noise Gate)
// ============================================================================

align 16
comp_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let cp @ abi.s0, sr_f @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cp = a0
			if cp == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0:32 = a1:32
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			mem32[cp + at.Compressor.sample_rate] = a0:32
			invoke fb.from_u64
			sr_f = r0

			// Defaults: threshold=-12dB (0.25118864), ratio=4.0, knee=0.0, makeup=1.0, gate=0.0
			movi @t0, _F32_M12_LIN
			mem32[cp + at.Compressor.threshold_f32] = t0:32
			movi @t0, _F32_FOUR
			mem32[cp + at.Compressor.ratio_f32] = t0:32
			t0 = 0
			mem32[cp + at.Compressor.knee_f32] = t0:32
			mem32[cp + at.Compressor.env_f32] = t0:32
			mem32[cp + at.Compressor.gate_thresh_f32] = t0:32
			mem32[cp + at.Compressor.rms_mode] = t0:32
			mem32[cp + at.Compressor._pad] = t0:32
			mem64[cp + at.Compressor.lookahead_buf] = t0
			mem32[cp + at.Compressor.lookahead_frames] = t0:32
			mem32[cp + at.Compressor.lookahead_pos] = t0:32
			movi @t0, _F32_ONE
			mem32[cp + at.Compressor.makeup_gain_f32] = t0:32
			mem32[cp + at.Compressor.gain_red_f32] = t0:32

			// attack = 10 ms
			movi @a0, _F64_10
			a1 = sr_f
			invoke _ms_to_coeff
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.attack_coeff_f32] = r0:32

			// release = 100 ms
			movi @a0, _F64_100
			a1 = sr_f
			invoke _ms_to_coeff
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.release_coeff_f32] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
comp_set_curve:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let cp @ abi.s0, tr_pack @ abi.s1, km_pack @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(thresh_db: u64, ratio_v: u64, knee_db: u64, makeup_db: u64), align 16
			cp = a0
			tr_pack = a1
			km_pack = a2
			if cp == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Decode & reject non-finite curve parameters before writing any field
			a0:32 = tr_pack:32
			invoke fb.from_f32
			mem64[stack + frame.thresh_db] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0 = tr_pack
			a0 >>= 32
			invoke fb.from_f32
			mem64[stack + frame.ratio_v] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0:32 = km_pack:32
			invoke fb.from_f32
			mem64[stack + frame.knee_db] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0 = km_pack
			a0 >>= 32
			invoke fb.from_f32
			mem64[stack + frame.makeup_db] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// thresh_db clamped [-120, 0] -> linear 10^(db/20)
			a0 = mem64[stack + frame.thresh_db]
			movi @a1, _F64_NEG_120
			a2 = 0
			invoke fb.clamp
			a0 := r0
			invoke _db_to_lin
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.threshold_f32] = r0:32

			// ratio clamped [1.0, 100.0]
			a0 = mem64[stack + frame.ratio_v]
			movi @a1, _F64_ONE
			movi @a2, _F64_100
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.ratio_f32] = r0:32

			// knee_db clamped [0.0, 60.0]
			a0 = mem64[stack + frame.knee_db]
			a1 = 0
			movi @a2, _F64_60
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.knee_f32] = r0:32

			// makeup_db clamped [-60, +60] -> linear 10^(db/20)
			a0 = mem64[stack + frame.makeup_db]
			movi @a1, _F64_NEG_60
			movi @a2, _F64_60
			invoke fb.clamp
			a0 := r0
			invoke _db_to_lin
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.makeup_gain_f32] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
comp_set_timing:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let cp @ abi.s0, ar_pack @ abi.s1, gr_pack @ abi.s2, sr_f @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(attack_ms: u64, release_ms: u64, gate_db: u64), align 16
			cp = a0
			ar_pack = a1
			gr_pack = a2
			if cp == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem32[cp + at.Compressor.sample_rate]
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			invoke fb.from_u64
			sr_f = r0

			// Decode & reject non-finite timing parameters before writing any field
			a0:32 = ar_pack:32
			invoke fb.from_f32
			mem64[stack + frame.attack_ms] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0 = ar_pack
			a0 >>= 32
			invoke fb.from_f32
			mem64[stack + frame.release_ms] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0:32 = gr_pack:32
			invoke fb.from_f32
			mem64[stack + frame.gate_db] = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// attack_ms
			a0 = mem64[stack + frame.attack_ms]
			a1 = sr_f
			invoke _ms_to_coeff
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.attack_coeff_f32] = r0:32

			// release_ms
			a0 = mem64[stack + frame.release_ms]
			a1 = sr_f
			invoke _ms_to_coeff
			a0 := r0
			invoke fb.to_f32
			mem32[cp + at.Compressor.release_coeff_f32] = r0:32

			// gate_db clamped [-120, 0]; <= -120 dB disables gate (0.0)
			a0 = mem64[stack + frame.gate_db]
			movi @a1, _F64_NEG_120
			a2 = 0
			invoke fb.clamp
			mem64[stack + frame.gate_db] = r0
			a0 := r0
			movi @a1, _F64_NEG_120
			invoke fb.cmp_le
			if r0 ~= 0 then
				t0 = 0
				mem32[cp + at.Compressor.gate_thresh_f32] = t0:32
			else
				a0 = mem64[stack + frame.gate_db]
				invoke _db_to_lin
				a0 := r0
				invoke fb.to_f32
				mem32[cp + at.Compressor.gate_thresh_f32] = r0:32
			end

			// rms_mode = high32(gate_db_and_rms)
			a0 = gr_pack
			a0 >>= 32
			if a0 ~= 0 then
				a0 = 1
			end
			mem32[cp + at.Compressor.rms_mode] = a0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
comp_process_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let cur_buf @ abi.s0, rem @ abi.s1, ch_cnt @ abi.s2, env_v @ abi.s3, gr_lin @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cp: u64, thresh_db: u64, slope: u64, knee_db: u64, atk_c: u64, rel_c: u64, makeup: u64, gate_th: u64, rms_m: u64, inv_ch: u64, det_v: u64, ch_i: u64, tot_gain: u64, ov_db: u64), align 16
			mem64[stack + frame.cp] = a0
			cur_buf = a1
			rem:32 = a2:32
			ch_cnt:32 = a3:32
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if ch_cnt == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if rem == 0 then
				r0 = at.Status.OK
				goto .done
			end
			if cur_buf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Load compressor parameters into f64 locals
			a0 = mem32[a0 + at.Compressor.threshold_f32]
			invoke fb.from_f32
			a0 := r0
			movi @a1, _F64_1E_12
			invoke fb.max
			a0 := r0
			invoke _lin_to_db
			mem64[stack + frame.thresh_db] = r0

			// slope = 1.0 / ratio - 1.0
			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.ratio_f32]
			invoke fb.from_f32
			a0 := r0
			movi @a1, _F64_ONE
			invoke fb.max
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.div
			a0 := r0
			movi @a1, _F64_ONE
			invoke fb.sub
			mem64[stack + frame.slope] = r0

			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.knee_f32]
			invoke fb.from_f32
			mem64[stack + frame.knee_db] = r0

			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.attack_coeff_f32]
			invoke fb.from_f32
			mem64[stack + frame.atk_c] = r0

			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.release_coeff_f32]
			invoke fb.from_f32
			mem64[stack + frame.rel_c] = r0

			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.makeup_gain_f32]
			invoke fb.from_f32
			mem64[stack + frame.makeup] = r0

			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.gate_thresh_f32]
			invoke fb.from_f32
			mem64[stack + frame.gate_th] = r0

			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.env_f32]
			invoke fb.from_f32
			a0 := r0
			invoke _flush_denormal_f64
			env_v = r0

			a1 = mem64[stack + frame.cp]
			a0 = mem32[a1 + at.Compressor.rms_mode]
			mem64[stack + frame.rms_m] = a0

			a0 = ch_cnt
			invoke fb.from_u64
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.div
			mem64[stack + frame.inv_ch] = r0

			movi @gr_lin, _F64_ONE

			while rem ~= 0 do
				// Linked multi-channel detector
				a0 = 0
				mem64[stack + frame.det_v] = a0
				mem64[stack + frame.ch_i] = a0
				a1 = mem64[stack + frame.rms_m]
				if a1 ~= 0 then
					while a0 <u ch_cnt do
						a0 <<= 2
						a0 += cur_buf
						a0 = mem32[a0]
						invoke _sanitize_f32_to_f64
						a0 := r0
						a1 = r0
						invoke fb.mul
						a0 := r0
						a1 = mem64[stack + frame.det_v]
						invoke fb.add
						mem64[stack + frame.det_v] = r0
						a0 = mem64[stack + frame.ch_i]
						a0 += 1
						mem64[stack + frame.ch_i] = a0
					end
					a0 = mem64[stack + frame.det_v]
					a1 = mem64[stack + frame.inv_ch]
					invoke fb.mul
					a0 := r0
					invoke fb.sqrt
					mem64[stack + frame.det_v] = r0
				else
					while a0 <u ch_cnt do
						a0 <<= 2
						a0 += cur_buf
						a0 = mem32[a0]
						invoke _sanitize_f32_to_f64
						a0 := r0
						invoke fb.abs
						a0 := r0
						a1 = mem64[stack + frame.det_v]
						invoke fb.max
						mem64[stack + frame.det_v] = r0
						a0 = mem64[stack + frame.ch_i]
						a0 += 1
						mem64[stack + frame.ch_i] = a0
					end
				end

				// Smooth attack/release envelope follower
				a0 = mem64[stack + frame.det_v]
				a1 = env_v
				invoke fb.cmp_gt
				if r0 ~= 0 then
					a0 = mem64[stack + frame.atk_c]
					a1 = env_v
					invoke fb.mul
					mem64[stack + frame.tot_gain] = r0
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.atk_c]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.det_v]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.tot_gain]
					invoke fb.add
				else
					a0 = mem64[stack + frame.rel_c]
					a1 = env_v
					invoke fb.mul
					mem64[stack + frame.tot_gain] = r0
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.rel_c]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.det_v]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.tot_gain]
					invoke fb.add
				end
				a0 := r0
				invoke _flush_denormal_f64
				env_v = r0

				// Compute soft-knee dB gain reduction
				movi @gr_lin, _F64_ONE
				a0 = env_v
				movi @a1, _F64_1E_12
				invoke fb.cmp_gt
				if r0 ~= 0 then
					a0 = env_v
					invoke _lin_to_db
					a0 := r0
					a1 = mem64[stack + frame.thresh_db]
					invoke fb.sub
					mem64[stack + frame.ov_db] = r0

					a0 = mem64[stack + frame.knee_db]
					a1 = 0
					invoke fb.cmp_gt
					if r0 ~= 0 then
						movi @a0, _F64_TWO
						a1 = mem64[stack + frame.ov_db]
						invoke fb.mul
						mem64[stack + frame.tot_gain] = r0
						a0 = mem64[stack + frame.knee_db]
						invoke fb.neg
						a1 = r0
						a0 = mem64[stack + frame.tot_gain]
						invoke fb.cmp_le
						if r0 ~= 0 then
							movi @gr_lin, _F64_ONE
						else
							a0 = mem64[stack + frame.tot_gain]
							a1 = mem64[stack + frame.knee_db]
							invoke fb.cmp_ge
							if r0 ~= 0 then
								a0 = mem64[stack + frame.ov_db]
								a1 = mem64[stack + frame.slope]
								invoke fb.mul
								a0 := r0
								invoke _db_to_lin
								gr_lin = r0
							else
								a0 = mem64[stack + frame.knee_db]
								movi @a1, _F64_HALF
								invoke fb.mul
								a0 := r0
								a1 = mem64[stack + frame.ov_db]
								invoke fb.add
								a0 := r0
								a1 = r0
								invoke fb.mul
								a0 := r0
								a1 = mem64[stack + frame.slope]
								invoke fb.mul
								mem64[stack + frame.tot_gain] = r0
								movi @a0, _F64_TWO
								a1 = mem64[stack + frame.knee_db]
								invoke fb.mul
								a1 = r0
								a0 = mem64[stack + frame.tot_gain]
								invoke fb.div
								a0 := r0
								invoke _db_to_lin
								gr_lin = r0
							end
						end
					else
						a0 = mem64[stack + frame.ov_db]
						a1 = 0
						invoke fb.cmp_gt
						if r0 ~= 0 then
							a0 = mem64[stack + frame.ov_db]
							a1 = mem64[stack + frame.slope]
							invoke fb.mul
							a0 := r0
							invoke _db_to_lin
							gr_lin = r0
						end
					end
				end

				// Noise gate attenuation
				a0 = mem64[stack + frame.gate_th]
				a1 = 0
				invoke fb.cmp_gt
				if r0 ~= 0 then
					a0 = env_v
					a1 = mem64[stack + frame.gate_th]
					invoke fb.cmp_lt
					if r0 ~= 0 then
						a0 = env_v
						a1 = mem64[stack + frame.gate_th]
						invoke fb.div
						a0 := r0
						a1 = r0
						invoke fb.mul
						a0 := r0
						a1 = gr_lin
						invoke fb.mul
						gr_lin = r0
					end
				end

				// Apply gr_lin * makeup to all channels of this frame
				a0 = gr_lin
				a1 = mem64[stack + frame.makeup]
				invoke fb.mul
				mem64[stack + frame.tot_gain] = r0

				a0 = 0
				mem64[stack + frame.ch_i] = a0
				while a0 <u ch_cnt do
					a0 <<= 2
					a0 += cur_buf
					a0 = mem32[a0]
					invoke _sanitize_f32_to_f64
					a0 := r0
					a1 = mem64[stack + frame.tot_gain]
					invoke fb.mul
					a0 := r0
					invoke _sanitize_f64_to_f32
					a2 = mem64[stack + frame.ch_i]
					a1 = a2
					a1 <<= 2
					a1 += cur_buf
					mem32[a1] = r0:32
					a2 += 1
					mem64[stack + frame.ch_i] = a2
					a0 = a2
				end

				a0 = ch_cnt
				a0 <<= 2
				cur_buf += a0
				rem -= 1
			end

			// Store updated env and last gain reduction
			a0 = env_v
			invoke _sanitize_f64_to_f32
			a1 = mem64[stack + frame.cp]
			mem32[a1 + at.Compressor.env_f32] = r0:32

			a0 = gr_lin
			invoke _sanitize_f64_to_f32
			a1 = mem64[stack + frame.cp]
			mem32[a1 + at.Compressor.gain_red_f32] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 3. Fractional Delay Line
// ============================================================================

align 16
delay_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let dline @ abi.s0, bptr @ abi.s1, cap_n @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			dline = a0
			bptr = a1
			cap_n:32 = a2:32
			if dline == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if bptr == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if cap_n <u 4 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Zero buffer
			a0 = bptr
			a1 = cap_n
			t0 = 0
			while a1 ~= 0 do
				mem32[a0] = t0:32
				a0 += 4
				a1 -= 1
			end

			mem64[dline + at.DelayLine.buf] = bptr
			mem32[dline + at.DelayLine.cap_samples] = cap_n:32
			mem32[dline + at.DelayLine.write_pos] = t0:32

			// Default delay = cap / 2
			a0 = cap_n
			a0 >>= 1
			invoke fb.from_u64
			a0 := r0
			invoke fb.to_f32
			mem32[dline + at.DelayLine.delay_samples_f32] = r0:32

			movi @t0, _F32_030
			mem32[dline + at.DelayLine.feedback_f32] = t0:32
			movi @t0, _F32_020
			mem32[dline + at.DelayLine.damping_f32] = t0:32
			movi @t0, _F32_HALF
			mem32[dline + at.DelayLine.wet_f32] = t0:32
			movi @t0, _F32_ONE
			mem32[dline + at.DelayLine.dry_f32] = t0:32
			t0 = 0
			mem32[dline + at.DelayLine.lp_state_f32] = t0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
delay_set_params:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let dline @ abi.s0, df_pack @ abi.s1, dm_pack @ abi.s2, max_d @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dline = a0
			df_pack = a1
			dm_pack = a2
			if dline == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem32[dline + at.DelayLine.cap_samples]
			if a0 <u 4 then
				r0 = at.Status.INVALID
				goto .done
			end

			// max_delay = cap - 2
			a0 -= 2
			invoke fb.from_u64
			max_d = r0
			a0:32 = df_pack:32
			invoke fb.from_f32
			a0 := r0
			movi @a1, _F64_ONE
			a2 = max_d
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[dline + at.DelayLine.delay_samples_f32] = r0:32

			// feedback clamped [-0.99, 0.99]
			a0 = df_pack
			a0 >>= 32
			invoke fb.from_f32
			a0 := r0
			movi @a1, _F64_NEG_099
			movi @a2, _F64_099
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[dline + at.DelayLine.feedback_f32] = r0:32

			// damping clamped [0, 1]
			a0:32 = dm_pack:32
			invoke fb.from_f32
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[dline + at.DelayLine.damping_f32] = r0:32

			// wet clamped [0, 1], dry = 1 - wet
			a0 = dm_pack
			a0 >>= 32
			invoke fb.from_f32
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			max_d = r0
			a0 := r0
			invoke fb.to_f32
			mem32[dline + at.DelayLine.wet_f32] = r0:32

			movi @a0, _F64_ONE
			a1 = max_d
			invoke fb.sub
			a0 := r0
			invoke fb.to_f32
			mem32[dline + at.DelayLine.dry_f32] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
delay_process_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let cur_buf @ abi.s0, rem @ abi.s1, ring_p @ abi.s2, wpos @ abi.s3, lp_v @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dline: u64, cap_n: u64, d_int: u64, d_frac: u64, fb_v: u64, damp_v: u64, om_damp: u64, wet_v: u64, dry_v: u64, xv: u64, del_v: u64, smp0: u64), align 16
			mem64[stack + frame.dline] = a0
			cur_buf = a1
			rem:32 = a2:32
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			ring_p = mem64[a0 + at.DelayLine.buf]
			if ring_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a1 = mem32[a0 + at.DelayLine.cap_samples]
			mem64[stack + frame.cap_n] = a1
			if a1 <u 4 then
				r0 = at.Status.INVALID
				goto .done
			end
			if rem == 0 then
				r0 = at.Status.OK
				goto .done
			end
			if cur_buf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			wpos = mem32[a0 + at.DelayLine.write_pos]
			if wpos >=u a1 then
				wpos = 0
			end

			// Compute integer & fractional delay
			a0 = mem32[a0 + at.DelayLine.delay_samples_f32]
			invoke fb.from_f32
			mem64[stack + frame.smp0] = r0
			a0 := r0
			invoke fb.floor
			mem64[stack + frame.del_v] = r0
			a1 = r0
			a0 = mem64[stack + frame.smp0]
			invoke fb.sub
			mem64[stack + frame.d_frac] = r0
			a0 = mem64[stack + frame.del_v]
			invoke fb.to_u64
			if r0 <u 1 then
				r0 = 1
			end
			a1 = mem64[stack + frame.cap_n]
			a1 -= 2
			if r0 >u a1 then
				r0 = a1
			end
			mem64[stack + frame.d_int] = r0

			a1 = mem64[stack + frame.dline]
			a0 = mem32[a1 + at.DelayLine.feedback_f32]
			invoke fb.from_f32
			mem64[stack + frame.fb_v] = r0

			a1 = mem64[stack + frame.dline]
			a0 = mem32[a1 + at.DelayLine.damping_f32]
			invoke fb.from_f32
			mem64[stack + frame.damp_v] = r0
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.sub
			mem64[stack + frame.om_damp] = r0

			a1 = mem64[stack + frame.dline]
			a0 = mem32[a1 + at.DelayLine.wet_f32]
			invoke fb.from_f32
			mem64[stack + frame.wet_v] = r0

			a1 = mem64[stack + frame.dline]
			a0 = mem32[a1 + at.DelayLine.dry_f32]
			invoke fb.from_f32
			mem64[stack + frame.dry_v] = r0

			a1 = mem64[stack + frame.dline]
			a0 = mem32[a1 + at.DelayLine.lp_state_f32]
			invoke fb.from_f32
			a0 := r0
			invoke _flush_denormal_f64
			lp_v = r0

			while rem ~= 0 do
				a0 = mem32[cur_buf]
				invoke _sanitize_f32_to_f64
				mem64[stack + frame.xv] = r0

				// Read indices idx0 = (wpos - d_int) mod cap, idx1 = (idx0 - 1) mod cap
				a2 = mem64[stack + frame.d_int]
				a1 = mem64[stack + frame.cap_n]
				if wpos >=u a2 then
					a0 = wpos
					a0 -= a2
				else
					a0 = wpos
					a0 += a1
					a0 -= a2
				end
				if a0 == 0 then
					a1 -= 1
				else
					a1 = a0
					a1 -= 1
				end

				// Load s0 and s1
				a0 <<= 2
				a0 += ring_p
				a1 <<= 2
				a1 += ring_p
				mem64[stack + frame.del_v] = a1
				a0 = mem32[a0]
				invoke _sanitize_f32_to_f64
				mem64[stack + frame.smp0] = r0
				a0 = mem64[stack + frame.del_v]
				a0 = mem32[a0]
				invoke _sanitize_f32_to_f64

				// delayed = s0 + (s1 - s0) * d_frac
				a0 := r0
				a1 = mem64[stack + frame.smp0]
				invoke fb.sub
				a0 := r0
				a1 = mem64[stack + frame.d_frac]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.smp0]
				invoke fb.add
				mem64[stack + frame.del_v] = r0

				// One-pole LP damping: lp = delayed*(1-damp) + lp*damp
				a0 := r0
				a1 = mem64[stack + frame.om_damp]
				invoke fb.mul
				mem64[stack + frame.smp0] = r0
				a0 = lp_v
				a1 = mem64[stack + frame.damp_v]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.smp0]
				invoke fb.add
				a0 := r0
				invoke _flush_denormal_f64
				lp_v = r0

				// Write x + lp * fb into ring_p[wpos]
				a0 = lp_v
				a1 = mem64[stack + frame.fb_v]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.xv]
				invoke fb.add
				a0 := r0
				invoke _sanitize_f64_to_f32
				a1 = wpos
				a1 <<= 2
				a1 += ring_p
				mem32[a1] = r0:32

				wpos += 1
				a0 = mem64[stack + frame.cap_n]
				if wpos >=u a0 then
					wpos = 0
				end

				// Output = dry*x + wet*delayed
				a0 = mem64[stack + frame.dry_v]
				a1 = mem64[stack + frame.xv]
				invoke fb.mul
				mem64[stack + frame.smp0] = r0
				a0 = mem64[stack + frame.wet_v]
				a1 = mem64[stack + frame.del_v]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.smp0]
				invoke fb.add
				a0 := r0
				invoke _sanitize_f64_to_f32
				mem32[cur_buf] = r0:32

				cur_buf += 4
				rem -= 1
			end

			a1 = mem64[stack + frame.dline]
			mem32[a1 + at.DelayLine.write_pos] = wpos:32
			a0 = lp_v
			invoke _sanitize_f64_to_f32
			a1 = mem64[stack + frame.dline]
			mem32[a1 + at.DelayLine.lp_state_f32] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 4. Freeverb Stereo Algorithmic Reverb (Caller-Owned Memory)
// ============================================================================

align 16
reverb_query_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let sr_v @ abi.s0, total @ abi.s1, tbl @ abi.s2, idx @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sr_v:32 = a0:32
			if sr_v == 0 then
				r0 = 0
				goto .done
			end
			total = 0

			// 16 comb delay lines
			addr @tbl, _rv_comb_lens
			idx = 0
			while idx <u 16 do
				a0 = mem32[tbl]
				a1 = sr_v
				invoke _scale_rv_len
				total += r0
				tbl += 4
				idx += 1
			end

			// 8 allpass delay lines
			addr @tbl, _rv_ap_lens
			idx = 0
			while idx <u 8 do
				a0 = mem32[tbl]
				a1 = sr_v
				invoke _scale_rv_len
				total += r0
				tbl += 4
				idx += 1
			end

			// total bytes = _RV_POOL_OFFSET + total * 4, aligned up to 16
			total <<= 2
			total += _RV_POOL_OFFSET
			total += 15
			total &= ~15
			r0 = total
			.done:
		end
		ret
	end

align 16
reverb_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let rv_p @ abi.s0, mem_p @ abi.s1, sr_v @ abi.s2, cur_off @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m_bytes: u64, tbl_p: u64, meta_p: u64), align 16
			rv_p = a0
			mem_p = a1
			mem64[stack + frame.m_bytes] = a2
			sr_v:32 = a3:32
			if rv_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if mem_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sr_v == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0 = sr_v
			invoke reverb_query_bytes
			a1 = mem64[stack + frame.m_bytes]
			if a1 <u r0 then
				r0 = at.Status.BUFFER
				goto .done
			end

			// Zero needed bytes in 8-byte chunks (always multiple of 16)
			a1 = r0
			a0 = mem_p
			t0 = 0
			while a1 ~= 0 do
				mem64[a0] = t0
				a0 += 8
				a1 -= 8
			end

			// Partition 16 comb buffers
			cur_off = 0
			addr @a0, _rv_comb_lens
			mem64[stack + frame.tbl_p] = a0
			mem64[stack + frame.meta_p] = mem_p
			idx = 0
			while idx <u 16 do
				a0 = mem64[stack + frame.tbl_p]
				a0 = mem32[a0]
				a1 = sr_v
				invoke _scale_rv_len
				a1 = mem64[stack + frame.meta_p]
				mem32[a1] = cur_off:32
				mem32[a1 + 4] = r0:32
				cur_off += r0
				a0 = mem64[stack + frame.tbl_p]
				a0 += 4
				mem64[stack + frame.tbl_p] = a0
				a1 += _RV_COMB_STRIDE
				mem64[stack + frame.meta_p] = a1
				idx += 1
			end

			// Partition 8 allpass buffers
			addr @a0, _rv_ap_lens
			mem64[stack + frame.tbl_p] = a0
			a1 = mem_p
			a1 += _RV_AP_OFFSET
			mem64[stack + frame.meta_p] = a1
			idx = 0
			while idx <u 8 do
				a0 = mem64[stack + frame.tbl_p]
				a0 = mem32[a0]
				a1 = sr_v
				invoke _scale_rv_len
				a1 = mem64[stack + frame.meta_p]
				mem32[a1] = cur_off:32
				mem32[a1 + 4] = r0:32
				cur_off += r0
				a0 = mem64[stack + frame.tbl_p]
				a0 += 4
				mem64[stack + frame.tbl_p] = a0
				a1 += _RV_AP_STRIDE
				mem64[stack + frame.meta_p] = a1
				idx += 1
			end

			mem64[rv_p + at.Reverb.mem] = mem_p
			a0 = mem64[stack + frame.m_bytes]
			mem64[rv_p + at.Reverb.mem_bytes] = a0
			mem32[rv_p + at.Reverb.sample_rate] = sr_v:32
			movi @t0, _F32_070
			mem32[rv_p + at.Reverb.room_f32] = t0:32
			movi @t0, _F32_030
			mem32[rv_p + at.Reverb.damp_f32] = t0:32
			movi @t0, _F32_033
			mem32[rv_p + at.Reverb.wet_f32] = t0:32
			movi @t0, _F32_067
			mem32[rv_p + at.Reverb.dry_f32] = t0:32
			movi @t0, _F32_ONE
			mem32[rv_p + at.Reverb.width_f32] = t0:32
			t0 = 1
			mem32[rv_p + at.Reverb.initialized] = t0:32
			t0 = 0
			mem32[rv_p + at.Reverb._pad] = t0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
reverb_set_params:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let rv_p @ abi.s0, rd_pack @ abi.s1, wd_pack @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			rv_p = a0
			rd_pack = a1
			wd_pack = a2
			if rv_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// room clamped [0, 1]
			a0:32 = rd_pack:32
			invoke fb.from_f32
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[rv_p + at.Reverb.room_f32] = r0:32

			// damp clamped [0, 1]
			a0 = rd_pack
			a0 >>= 32
			invoke fb.from_f32
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[rv_p + at.Reverb.damp_f32] = r0:32

			// wet clamped [0, 1]
			a0:32 = wd_pack:32
			invoke fb.from_f32
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[rv_p + at.Reverb.wet_f32] = r0:32

			// dry clamped [0, 1]
			a0 = wd_pack
			a0 >>= 32
			invoke fb.from_f32
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[rv_p + at.Reverb.dry_f32] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
reverb_process_stereo_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let cur_buf @ abi.s0, rem @ abi.s1, mem_p @ abi.s2, pool_p @ abi.s3, meta_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fb_v: u64, damp1: u64, damp2: u64, wet1: u64, wet2: u64, dry_v: u64, in_l: u64, in_r: u64, mono_in: u64, out_l: u64, out_r: u64, ci: u64, bufout: u64, fstore: u64, tmp_v: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			cur_buf = a1
			rem:32 = a2:32
			a1 = mem32[a0 + at.Reverb.initialized]
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			mem_p = mem64[a0 + at.Reverb.mem]
			if mem_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if rem == 0 then
				r0 = at.Status.OK
				goto .done
			end
			if cur_buf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			pool_p = mem_p
			pool_p += _RV_POOL_OFFSET
			meta_p = a0

			// feedback = room * 0.28 + 0.7
			a0 = mem32[meta_p + at.Reverb.room_f32]
			invoke fb.from_f32
			a0 := r0
			movi @a1, _F64_028
			invoke fb.mul
			a0 := r0
			movi @a1, _F64_070
			invoke fb.add
			mem64[stack + frame.fb_v] = r0

			// damp1 = damp * 0.4, damp2 = 1.0 - damp1
			a0 = mem32[meta_p + at.Reverb.damp_f32]
			invoke fb.from_f32
			a0 := r0
			movi @a1, _F64_040
			invoke fb.mul
			mem64[stack + frame.damp1] = r0
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.sub
			mem64[stack + frame.damp2] = r0

			// dry
			a0 = mem32[meta_p + at.Reverb.dry_f32]
			invoke fb.from_f32
			mem64[stack + frame.dry_v] = r0

			// wet1 = wet * (width * 0.5 + 0.5), wet2 = wet * ((1 - width) * 0.5)
			a0 = mem32[meta_p + at.Reverb.wet_f32]
			invoke fb.from_f32
			mem64[stack + frame.tmp_v] = r0
			a0 = mem32[meta_p + at.Reverb.width_f32]
			invoke fb.from_f32
			mem64[stack + frame.bufout] = r0
			a0 := r0
			movi @a1, _F64_HALF
			invoke fb.mul
			a0 := r0
			movi @a1, _F64_HALF
			invoke fb.add
			a0 := r0
			a1 = mem64[stack + frame.tmp_v]
			invoke fb.mul
			mem64[stack + frame.wet1] = r0

			movi @a0, _F64_ONE
			a1 = mem64[stack + frame.bufout]
			invoke fb.sub
			a0 := r0
			movi @a1, _F64_HALF
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.tmp_v]
			invoke fb.mul
			mem64[stack + frame.wet2] = r0

			while rem ~= 0 do
				a0 = mem32[cur_buf]
				invoke _sanitize_f32_to_f64
				mem64[stack + frame.in_l] = r0
				a0 = mem32[cur_buf + 4]
				invoke _sanitize_f32_to_f64
				mem64[stack + frame.in_r] = r0

				// mono_in = (in_l + in_r) * 0.015
				a1 = r0
				a0 = mem64[stack + frame.in_l]
				invoke fb.add
				a0 := r0
				movi @a1, _F64_015
				invoke fb.mul
				mem64[stack + frame.mono_in] = r0

				a0 = 0
				mem64[stack + frame.out_l] = a0
				mem64[stack + frame.out_r] = a0

				// 8 combs L (0..7)
				meta_p = mem_p
				mem64[stack + frame.ci] = a0
				while a0 <u 8 do
					a0 = mem32[meta_p]
					a1 = mem32[meta_p + 8]
					a0 += a1
					a0 <<= 2
					a0 += pool_p
					mem64[stack + frame.tmp_v] = a0
					a0 = mem32[a0]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.bufout] = r0

					a1 = r0
					a0 = mem64[stack + frame.out_l]
					invoke fb.add
					mem64[stack + frame.out_l] = r0

					// fstore = bufout * damp2 + fstore * damp1
					a0 = mem64[stack + frame.bufout]
					a1 = mem64[stack + frame.damp2]
					invoke fb.mul
					mem64[stack + frame.fstore] = r0
					a0 = mem64[meta_p + 16]
					invoke _flush_denormal_f64
					a0 := r0
					a1 = mem64[stack + frame.damp1]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.fstore]
					invoke fb.add
					a0 := r0
					invoke _flush_denormal_f64
					mem64[stack + frame.fstore] = r0
					mem64[meta_p + 16] = r0

					// pool[slot] = mono_in + fstore * fb_v
					a0 := r0
					a1 = mem64[stack + frame.fb_v]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.mono_in]
					invoke fb.add
					a0 := r0
					invoke _sanitize_f64_to_f32
					a1 = mem64[stack + frame.tmp_v]
					mem32[a1] = r0:32

					a0 = mem32[meta_p + 8]
					a0 += 1
					a1 = mem32[meta_p + 4]
					if a0 >=u a1 then
						a0 = 0
					end
					mem32[meta_p + 8] = a0:32

					meta_p += _RV_COMB_STRIDE
					a0 = mem64[stack + frame.ci]
					a0 += 1
					mem64[stack + frame.ci] = a0
				end

				// 8 combs R (8..15)
				a0 = 0
				mem64[stack + frame.ci] = a0
				while a0 <u 8 do
					a0 = mem32[meta_p]
					a1 = mem32[meta_p + 8]
					a0 += a1
					a0 <<= 2
					a0 += pool_p
					mem64[stack + frame.tmp_v] = a0
					a0 = mem32[a0]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.bufout] = r0

					a1 = r0
					a0 = mem64[stack + frame.out_r]
					invoke fb.add
					mem64[stack + frame.out_r] = r0

					a0 = mem64[stack + frame.bufout]
					a1 = mem64[stack + frame.damp2]
					invoke fb.mul
					mem64[stack + frame.fstore] = r0
					a0 = mem64[meta_p + 16]
					invoke _flush_denormal_f64
					a0 := r0
					a1 = mem64[stack + frame.damp1]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.fstore]
					invoke fb.add
					a0 := r0
					invoke _flush_denormal_f64
					mem64[stack + frame.fstore] = r0
					mem64[meta_p + 16] = r0

					a0 := r0
					a1 = mem64[stack + frame.fb_v]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.mono_in]
					invoke fb.add
					a0 := r0
					invoke _sanitize_f64_to_f32
					a1 = mem64[stack + frame.tmp_v]
					mem32[a1] = r0:32

					a0 = mem32[meta_p + 8]
					a0 += 1
					a1 = mem32[meta_p + 4]
					if a0 >=u a1 then
						a0 = 0
					end
					mem32[meta_p + 8] = a0:32

					meta_p += _RV_COMB_STRIDE
					a0 = mem64[stack + frame.ci]
					a0 += 1
					mem64[stack + frame.ci] = a0
				end

				// 4 series allpasses L (0..3)
				meta_p = mem_p
				meta_p += _RV_AP_OFFSET
				a0 = 0
				mem64[stack + frame.ci] = a0
				while a0 <u 4 do
					a0 = mem32[meta_p]
					a1 = mem32[meta_p + 8]
					a0 += a1
					a0 <<= 2
					a0 += pool_p
					mem64[stack + frame.tmp_v] = a0
					a0 = mem32[a0]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.bufout] = r0

					// pool[slot] = out_l + bufout * 0.5
					a0 := r0
					movi @a1, _F64_HALF
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.out_l]
					invoke fb.add
					a0 := r0
					invoke _sanitize_f64_to_f32
					a1 = mem64[stack + frame.tmp_v]
					mem32[a1] = r0:32

					// out_l = bufout - out_l
					a0 = mem64[stack + frame.bufout]
					a1 = mem64[stack + frame.out_l]
					invoke fb.sub
					mem64[stack + frame.out_l] = r0

					a0 = mem32[meta_p + 8]
					a0 += 1
					a1 = mem32[meta_p + 4]
					if a0 >=u a1 then
						a0 = 0
					end
					mem32[meta_p + 8] = a0:32

					meta_p += _RV_AP_STRIDE
					a0 = mem64[stack + frame.ci]
					a0 += 1
					mem64[stack + frame.ci] = a0
				end

				// 4 series allpasses R (4..7)
				a0 = 0
				mem64[stack + frame.ci] = a0
				while a0 <u 4 do
					a0 = mem32[meta_p]
					a1 = mem32[meta_p + 8]
					a0 += a1
					a0 <<= 2
					a0 += pool_p
					mem64[stack + frame.tmp_v] = a0
					a0 = mem32[a0]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.bufout] = r0

					a0 := r0
					movi @a1, _F64_HALF
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.out_r]
					invoke fb.add
					a0 := r0
					invoke _sanitize_f64_to_f32
					a1 = mem64[stack + frame.tmp_v]
					mem32[a1] = r0:32

					a0 = mem64[stack + frame.bufout]
					a1 = mem64[stack + frame.out_r]
					invoke fb.sub
					mem64[stack + frame.out_r] = r0

					a0 = mem32[meta_p + 8]
					a0 += 1
					a1 = mem32[meta_p + 4]
					if a0 >=u a1 then
						a0 = 0
					end
					mem32[meta_p + 8] = a0:32

					meta_p += _RV_AP_STRIDE
					a0 = mem64[stack + frame.ci]
					a0 += 1
					mem64[stack + frame.ci] = a0
				end

				// Stereo width cross-mix:
				// final_l = out_l * wet1 + out_r * wet2 + in_l * dry
				a0 = mem64[stack + frame.out_l]
				a1 = mem64[stack + frame.wet1]
				invoke fb.mul
				mem64[stack + frame.fstore] = r0
				a0 = mem64[stack + frame.out_r]
				a1 = mem64[stack + frame.wet2]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.fstore]
				invoke fb.add
				mem64[stack + frame.fstore] = r0
				a0 = mem64[stack + frame.in_l]
				a1 = mem64[stack + frame.dry_v]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.fstore]
				invoke fb.add
				a0 := r0
				invoke _sanitize_f64_to_f32
				mem32[cur_buf] = r0:32

				// final_r = out_r * wet1 + out_l * wet2 + in_r * dry
				a0 = mem64[stack + frame.out_r]
				a1 = mem64[stack + frame.wet1]
				invoke fb.mul
				mem64[stack + frame.fstore] = r0
				a0 = mem64[stack + frame.out_l]
				a1 = mem64[stack + frame.wet2]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.fstore]
				invoke fb.add
				mem64[stack + frame.fstore] = r0
				a0 = mem64[stack + frame.in_r]
				a1 = mem64[stack + frame.dry_v]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.fstore]
				invoke fb.add
				a0 := r0
				invoke _sanitize_f64_to_f32
				mem32[cur_buf + 4] = r0:32

				cur_buf += 8
				rem -= 1
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 5. 3D Spatializer
// ============================================================================

align 16
spatial_compute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let prm @ abi.s0, mdl @ abi.s1, out_p @ abi.s2, dist_v @ abi.s3, ref_d @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dx_v: u64, dy_v: u64, dz_v: u64, max_d: u64, roll_v: u64, clamp_d: u64, gain_v: u64, fx_v: u64, fz_v: u64, rx_v: u64, rz_v: u64, pan_v: u64), align 16
			prm = a0
			mdl:32 = a1:32
			out_p = a2
			if prm == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if out_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if mdl >u at.AttenuationModel.EXPONENTIAL then
				r0 = at.Status.INVALID
				goto .done
			end

			// dx = src_x - lst_x, dy = src_y - lst_y, dz = src_z - lst_z
			a0 = mem32[prm + at.SpatialParams.src_x]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dx_v] = r0
			a0 = mem32[prm + at.SpatialParams.lst_x]
			invoke _sanitize_f32_to_f64
			a1 = r0
			a0 = mem64[stack + frame.dx_v]
			invoke fb.sub
			mem64[stack + frame.dx_v] = r0

			a0 = mem32[prm + at.SpatialParams.src_y]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dy_v] = r0
			a0 = mem32[prm + at.SpatialParams.lst_y]
			invoke _sanitize_f32_to_f64
			a1 = r0
			a0 = mem64[stack + frame.dy_v]
			invoke fb.sub
			mem64[stack + frame.dy_v] = r0

			a0 = mem32[prm + at.SpatialParams.src_z]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dz_v] = r0
			a0 = mem32[prm + at.SpatialParams.lst_z]
			invoke _sanitize_f32_to_f64
			a1 = r0
			a0 = mem64[stack + frame.dz_v]
			invoke fb.sub
			mem64[stack + frame.dz_v] = r0

			// dist = sqrt(dx^2 + dy^2 + dz^2)
			a0 = mem64[stack + frame.dx_v]
			a1 = a0
			invoke fb.mul
			dist_v = r0
			a0 = mem64[stack + frame.dy_v]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = dist_v
			invoke fb.add
			dist_v = r0
			a0 = mem64[stack + frame.dz_v]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = dist_v
			invoke fb.add
			a0 := r0
			invoke fb.sqrt
			dist_v = r0

			// ref_dist = max(params.ref_dist, 1e-9)
			a0 = mem32[prm + at.SpatialParams.ref_dist]
			invoke _sanitize_f32_to_f64
			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.max
			ref_d = r0

			// max_dist = max(params.max_dist, ref_dist + 1e-9)
			a0 = ref_d
			movi @a1, _F64_1E_9
			invoke fb.add
			mem64[stack + frame.max_d] = r0
			a0 = mem32[prm + at.SpatialParams.max_dist]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = mem64[stack + frame.max_d]
			invoke fb.max
			mem64[stack + frame.max_d] = r0

			// rolloff = max(params.rolloff, 0.0)
			a0 = mem32[prm + at.SpatialParams.rolloff]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			invoke fb.max
			mem64[stack + frame.roll_v] = r0

			// clamp_d = clamp(dist, ref_dist, max_dist)
			a0 = dist_v
			a1 = ref_d
			a2 = mem64[stack + frame.max_d]
			invoke fb.clamp
			mem64[stack + frame.clamp_d] = r0

			match mdl
				when at.AttenuationModel.NONE then
					movi @a0, _F64_ONE
					mem64[stack + frame.gain_v] = a0
				when at.AttenuationModel.INVERSE then
					a0 = mem64[stack + frame.clamp_d]
					a1 = ref_d
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.roll_v]
					invoke fb.mul
					a0 := r0
					a1 = ref_d
					invoke fb.add
					a1 = r0
					a0 = ref_d
					invoke fb.div
					mem64[stack + frame.gain_v] = r0
				when at.AttenuationModel.LINEAR then
					a0 = mem64[stack + frame.clamp_d]
					a1 = ref_d
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.roll_v]
					invoke fb.mul
					mem64[stack + frame.gain_v] = r0
					a0 = mem64[stack + frame.max_d]
					a1 = ref_d
					invoke fb.sub
					a1 = r0
					a0 = mem64[stack + frame.gain_v]
					invoke fb.div
					a1 = r0
					movi @a0, _F64_ONE
					invoke fb.sub
					mem64[stack + frame.gain_v] = r0
				when at.AttenuationModel.EXPONENTIAL then
					a0 = mem64[stack + frame.clamp_d]
					a1 = ref_d
					invoke fb.div
					mem64[stack + frame.gain_v] = r0
					a0 = mem64[stack + frame.roll_v]
					invoke fb.neg
					a1 = r0
					a0 = mem64[stack + frame.gain_v]
					invoke fb.pow
					mem64[stack + frame.gain_v] = r0
			end

			// Clamp gain to [0.0, 1.0]
			a0 = mem64[stack + frame.gain_v]
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			mem64[stack + frame.gain_v] = r0

			// Stereo azimuth pan relative to listener right = normalize((-fwd_z, 0, fwd_x))
			a0 = mem32[prm + at.SpatialParams.fwd_x]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.fx_v] = r0
			a0 = mem32[prm + at.SpatialParams.fwd_z]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.fz_v] = r0

			a0 = mem64[stack + frame.fx_v]
			a1 = a0
			invoke fb.mul
			mem64[stack + frame.rx_v] = r0
			a0 = mem64[stack + frame.fz_v]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.rx_v]
			invoke fb.add
			a0 := r0
			invoke fb.sqrt
			mem64[stack + frame.rz_v] = r0

			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				movi @a0, _F64_ONE
				mem64[stack + frame.rx_v] = a0
				a0 = 0
				mem64[stack + frame.rz_v] = a0
			else
				a0 = mem64[stack + frame.fz_v]
				invoke fb.neg
				a0 := r0
				a1 = mem64[stack + frame.rz_v]
				invoke fb.div
				mem64[stack + frame.rx_v] = r0
				a0 = mem64[stack + frame.fx_v]
				a1 = mem64[stack + frame.rz_v]
				invoke fb.div
				mem64[stack + frame.rz_v] = r0
			end

			a0 = dist_v
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				a0 = 0
				mem64[stack + frame.pan_v] = a0
			else
				a0 = mem64[stack + frame.dx_v]
				a1 = mem64[stack + frame.rx_v]
				invoke fb.mul
				mem64[stack + frame.pan_v] = r0
				a0 = mem64[stack + frame.dz_v]
				a1 = mem64[stack + frame.rz_v]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.pan_v]
				invoke fb.add
				a0 := r0
				a1 = dist_v
				invoke fb.div
				a0 := r0
				movi @a1, _F64_NEG_ONE
				movi @a2, _F64_ONE
				invoke fb.clamp
				mem64[stack + frame.pan_v] = r0
			end

			a0 = mem64[stack + frame.gain_v]
			invoke fb.to_f32
			mem32[out_p + at.SpatialOut.gain_f32] = r0:32

			a0 = mem64[stack + frame.pan_v]
			invoke fb.to_f32
			mem32[out_p + at.SpatialOut.pan_f32] = r0:32

			movi @t0, _F32_ONE
			mem32[out_p + at.SpatialOut.doppler_f32] = t0:32
			t0 = 0
			mem32[out_p + at.SpatialOut._pad] = t0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 6. Oscillators & ADSR Envelope
// ============================================================================

align 16
osc_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let osc_p @ abi.s0, freq_b @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			osc_p = a0
			freq_b:32 = a3:32
			if osc_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a1:32 = a1:32
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a2:32 = a2:32
			if a2 >u at.WaveKind.PINK_NOISE then
				r0 = at.Status.INVALID
				goto .done
			end

			t0 = 0
			mem64[osc_p + at.Oscillator.phase_f64] = t0
			mem64[osc_p + at.Oscillator.inc_f64] = t0
			mem32[osc_p + at.Oscillator.kind] = a2:32
			mem32[osc_p + at.Oscillator.sample_rate] = a1:32
			mem32[osc_p + at.Oscillator.pink_state] = t0:32
			mem32[osc_p + at.Oscillator.pink_state + 4] = t0:32
			mem32[osc_p + at.Oscillator.pink_state + 8] = t0:32
			movi @t0, _RNG_DEFAULT_SEED
			mem32[osc_p + at.Oscillator.rng_state] = t0:32

			a0 = osc_p
			a1 = freq_b
			invoke osc_set_freq
			.done:
		end
		ret
	end

align 16
osc_set_freq:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let osc_p @ abi.s0, sr_f @ abi.s1, freq_v @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			osc_p = a0
			freq_v:32 = a1:32
			if osc_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem32[osc_p + at.Oscillator.sample_rate]
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			invoke fb.from_u64
			sr_f = r0

			a0 = freq_v
			invoke fb.from_f32
			freq_v = r0
			a0 := r0
			invoke fb.is_finite
			if r0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Clamp freq to [0.0, sr * 0.499]
			a0 = sr_f
			movi @a1, _F64_0499
			invoke fb.mul
			a2 = r0
			a0 = freq_v
			a1 = 0
			invoke fb.clamp
			a0 := r0
			a1 = sr_f
			invoke fb.div
			mem64[osc_p + at.Oscillator.inc_f64] = r0

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
osc_generate_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let osc_p @ abi.s0, dst_p @ abi.s1, rem @ abi.s2, ph @ abi.s3, dtv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kind_v: u64, rng_s: u64, pk0: u64, pk1: u64, pk2: u64, yv: u64, wn: u64), align 16
			osc_p = a0
			dst_p = a1
			rem:32 = a2:32
			if osc_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem32[osc_p + at.Oscillator.kind]
			mem64[stack + frame.kind_v] = a0
			if a0 >u at.WaveKind.PINK_NOISE then
				r0 = at.Status.INVALID
				goto .done
			end
			if rem == 0 then
				r0 = at.Status.OK
				goto .done
			end
			if dst_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			ph = mem64[osc_p + at.Oscillator.phase_f64]
			dtv = mem64[osc_p + at.Oscillator.inc_f64]
			a1 = mem32[osc_p + at.Oscillator.rng_state]
			if a1 == 0 then
				movi @a1, _RNG_DEFAULT_SEED
			end
			mem64[stack + frame.rng_s] = a1

			match a0
				when at.WaveKind.SINE then
					while rem ~= 0 do
						movi @a0, _F64_TAU
						a1 = ph
						invoke fb.mul
						a0 := r0
						invoke fb.sin
						a0 := r0
						invoke fb.to_f32
						mem32[dst_p] = r0:32

						a0 = ph
						a1 = dtv
						invoke fb.add
						ph = r0
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.cmp_ge
						if r0 ~= 0 then
							a0 = ph
							movi @a1, _F64_ONE
							invoke fb.sub
							ph = r0
						end
						dst_p += 4
						rem -= 1
					end
				when at.WaveKind.TRIANGLE then
					while rem ~= 0 do
						// y = 1.0 - 4.0 * |p - 0.5|
						a0 = ph
						movi @a1, _F64_HALF
						invoke fb.sub
						a0 := r0
						invoke fb.abs
						a0 := r0
						movi @a1, _F64_FOUR
						invoke fb.mul
						a1 = r0
						movi @a0, _F64_ONE
						invoke fb.sub
						a0 := r0
						invoke fb.to_f32
						mem32[dst_p] = r0:32

						a0 = ph
						a1 = dtv
						invoke fb.add
						ph = r0
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.cmp_ge
						if r0 ~= 0 then
							a0 = ph
							movi @a1, _F64_ONE
							invoke fb.sub
							ph = r0
						end
						dst_p += 4
						rem -= 1
					end
				when at.WaveKind.SAW then
					while rem ~= 0 do
						// y = 2.0 * p - 1.0 - polyblep(p, dt)
						movi @a0, _F64_TWO
						a1 = ph
						invoke fb.mul
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.sub
						mem64[stack + frame.yv] = r0
						a0 = ph
						a1 = dtv
						invoke _polyblep
						a1 = r0
						a0 = mem64[stack + frame.yv]
						invoke fb.sub
						a0 := r0
						invoke fb.to_f32
						mem32[dst_p] = r0:32

						a0 = ph
						a1 = dtv
						invoke fb.add
						ph = r0
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.cmp_ge
						if r0 ~= 0 then
							a0 = ph
							movi @a1, _F64_ONE
							invoke fb.sub
							ph = r0
						end
						dst_p += 4
						rem -= 1
					end
				when at.WaveKind.SQUARE then
					while rem ~= 0 do
						a0 = ph
						movi @a1, _F64_HALF
						invoke fb.cmp_lt
						if r0 ~= 0 then
							movi @a0, _F64_ONE
						else
							movi @a0, _F64_NEG_ONE
						end
						mem64[stack + frame.yv] = a0
						a0 = ph
						a1 = dtv
						invoke _polyblep
						a0 := r0
						a1 = mem64[stack + frame.yv]
						invoke fb.add
						mem64[stack + frame.yv] = r0

						// p2 = (ph + 0.5) mod 1.0
						a0 = ph
						movi @a1, _F64_HALF
						invoke fb.add
						mem64[stack + frame.wn] = r0
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.cmp_ge
						if r0 ~= 0 then
							a0 = mem64[stack + frame.wn]
							movi @a1, _F64_ONE
							invoke fb.sub
							mem64[stack + frame.wn] = r0
						end
						a0 = mem64[stack + frame.wn]
						a1 = dtv
						invoke _polyblep
						a1 = r0
						a0 = mem64[stack + frame.yv]
						invoke fb.sub
						a0 := r0
						invoke fb.to_f32
						mem32[dst_p] = r0:32

						a0 = ph
						a1 = dtv
						invoke fb.add
						ph = r0
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.cmp_ge
						if r0 ~= 0 then
							a0 = ph
							movi @a1, _F64_ONE
							invoke fb.sub
							ph = r0
						end
						dst_p += 4
						rem -= 1
					end
				when at.WaveKind.WHITE_NOISE then
					while rem ~= 0 do
						// xorshift32
						a0 = mem64[stack + frame.rng_s]
						a1 = a0
						a1 <<= 13
						a0 ^= a1
						a0:32 = a0:32
						a1 = a0
						a1 >>= 17
						a0 ^= a1
						a1 = a0
						a1 <<= 5
						a0 ^= a1
						a0:32 = a0:32
						mem64[stack + frame.rng_s] = a0

						a0 = sext32(a0)
						invoke fb.from_i64
						a0 := r0
						movi @a1, _F64_INV_2P31
						invoke fb.mul
						a0 := r0
						invoke fb.to_f32
						mem32[dst_p] = r0:32

						dst_p += 4
						rem -= 1
					end
				when at.WaveKind.PINK_NOISE then
					a0 = mem32[osc_p + at.Oscillator.pink_state]
					invoke fb.from_f32
					mem64[stack + frame.pk0] = r0
					a0 = mem32[osc_p + at.Oscillator.pink_state + 4]
					invoke fb.from_f32
					mem64[stack + frame.pk1] = r0
					a0 = mem32[osc_p + at.Oscillator.pink_state + 8]
					invoke fb.from_f32
					mem64[stack + frame.pk2] = r0

					while rem ~= 0 do
						a0 = mem64[stack + frame.rng_s]
						a1 = a0
						a1 <<= 13
						a0 ^= a1
						a0:32 = a0:32
						a1 = a0
						a1 >>= 17
						a0 ^= a1
						a1 = a0
						a1 <<= 5
						a0 ^= a1
						a0:32 = a0:32
						mem64[stack + frame.rng_s] = a0

						a0 = sext32(a0)
						invoke fb.from_i64
						a0 := r0
						movi @a1, _F64_INV_2P31
						invoke fb.mul
						mem64[stack + frame.wn] = r0

						// b0 = 0.99765 * b0 + w * 0.0990460
						a0 = mem64[stack + frame.pk0]
						movi @a1, _F64_PK_A0
						invoke fb.mul
						mem64[stack + frame.yv] = r0
						a0 = mem64[stack + frame.wn]
						movi @a1, _F64_PK_B0
						invoke fb.mul
						a0 := r0
						a1 = mem64[stack + frame.yv]
						invoke fb.add
						a0 := r0
						invoke _flush_denormal_f64
						mem64[stack + frame.pk0] = r0

						// b1 = 0.96300 * b1 + w * 0.2965164
						a0 = mem64[stack + frame.pk1]
						movi @a1, _F64_PK_A1
						invoke fb.mul
						mem64[stack + frame.yv] = r0
						a0 = mem64[stack + frame.wn]
						movi @a1, _F64_PK_B1
						invoke fb.mul
						a0 := r0
						a1 = mem64[stack + frame.yv]
						invoke fb.add
						a0 := r0
						invoke _flush_denormal_f64
						mem64[stack + frame.pk1] = r0

						// b2 = 0.57000 * b2 + w * 1.0526913
						a0 = mem64[stack + frame.pk2]
						movi @a1, _F64_PK_A2
						invoke fb.mul
						mem64[stack + frame.yv] = r0
						a0 = mem64[stack + frame.wn]
						movi @a1, _F64_PK_B2
						invoke fb.mul
						a0 := r0
						a1 = mem64[stack + frame.yv]
						invoke fb.add
						a0 := r0
						invoke _flush_denormal_f64
						mem64[stack + frame.pk2] = r0

						// y = (b0 + b1 + b2 + w * 0.1848) * 0.11
						a0 = mem64[stack + frame.pk0]
						a1 = mem64[stack + frame.pk1]
						invoke fb.add
						a0 := r0
						a1 = mem64[stack + frame.pk2]
						invoke fb.add
						mem64[stack + frame.yv] = r0
						a0 = mem64[stack + frame.wn]
						movi @a1, _F64_01848
						invoke fb.mul
						a0 := r0
						a1 = mem64[stack + frame.yv]
						invoke fb.add
						a0 := r0
						movi @a1, _F64_011
						invoke fb.mul
						a0 := r0
						invoke fb.to_f32
						mem32[dst_p] = r0:32

						dst_p += 4
						rem -= 1
					end

					a0 = mem64[stack + frame.pk0]
					invoke fb.to_f32
					mem32[osc_p + at.Oscillator.pink_state] = r0:32
					a0 = mem64[stack + frame.pk1]
					invoke fb.to_f32
					mem32[osc_p + at.Oscillator.pink_state + 4] = r0:32
					a0 = mem64[stack + frame.pk2]
					invoke fb.to_f32
					mem32[osc_p + at.Oscillator.pink_state + 8] = r0:32
			end

			mem64[osc_p + at.Oscillator.phase_f64] = ph
			a0 = mem64[stack + frame.rng_s]
			mem32[osc_p + at.Oscillator.rng_state] = a0:32
			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
adsr_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let env_p @ abi.s0, ad_pack @ abi.s1, sr_pack @ abi.s2, sr_ms @ abi.s3, sus_v @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_ms: u64), align 16
			env_p = a0
			ad_pack = a2
			sr_pack = a3
			if env_p == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0:32 = a1:32
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			mem32[env_p + at.Adsr.sample_rate] = a0:32
			t0 = 0
			mem32[env_p + at.Adsr.stage] = t0:32
			mem32[env_p + at.Adsr.level_f32] = t0:32
			mem32[env_p + at.Adsr._pad] = t0:32

			// sr_ms = sample_rate * 0.001
			invoke fb.from_u64
			a0 := r0
			movi @a1, _F64_001
			invoke fb.mul
			sr_ms = r0

			// sustain_level = clamp(low32(sus_rel), 0, 1)
			a0:32 = sr_pack:32
			invoke fb.from_f32
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			sus_v = r0
			a0 := r0
			invoke fb.to_f32
			mem32[env_p + at.Adsr.sustain_level] = r0:32

			// attack_inc = !(atk_ms > 0) ? 1.0 : 1.0 / (atk_ms * sr_ms)
			a0:32 = ad_pack:32
			invoke fb.from_f32
			mem64[stack + frame.tmp_ms] = r0
			a0 := r0
			a1 = 0
			invoke fb.cmp_gt
			if r0 == 0 then
				movi @t0, _F32_ONE
				mem32[env_p + at.Adsr.attack_inc] = t0:32
			else
				a0 = mem64[stack + frame.tmp_ms]
				a1 = sr_ms
				invoke fb.mul
				a1 = r0
				movi @a0, _F64_ONE
				invoke fb.div
				a0 := r0
				invoke fb.to_f32
				mem32[env_p + at.Adsr.attack_inc] = r0:32
			end

			// decay_inc = !(dec_ms > 0) ? 1.0 : (1.0 - sustain) / (dec_ms * sr_ms)
			a0 = ad_pack
			a0 >>= 32
			invoke fb.from_f32
			mem64[stack + frame.tmp_ms] = r0
			a0 := r0
			a1 = 0
			invoke fb.cmp_gt
			if r0 == 0 then
				movi @t0, _F32_ONE
				mem32[env_p + at.Adsr.decay_inc] = t0:32
			else
				a0 = mem64[stack + frame.tmp_ms]
				a1 = sr_ms
				invoke fb.mul
				mem64[stack + frame.tmp_ms] = r0
				movi @a0, _F64_ONE
				a1 = sus_v
				invoke fb.sub
				a0 := r0
				a1 = mem64[stack + frame.tmp_ms]
				invoke fb.div
				a0 := r0
				invoke fb.to_f32
				mem32[env_p + at.Adsr.decay_inc] = r0:32
			end

			// release_inc = !(rel_ms > 0) ? 1.0 : 1.0 / (rel_ms * sr_ms)
			a0 = sr_pack
			a0 >>= 32
			invoke fb.from_f32
			mem64[stack + frame.tmp_ms] = r0
			a0 := r0
			a1 = 0
			invoke fb.cmp_gt
			if r0 == 0 then
				movi @t0, _F32_ONE
				mem32[env_p + at.Adsr.release_inc] = t0:32
			else
				a0 = mem64[stack + frame.tmp_ms]
				a1 = sr_ms
				invoke fb.mul
				a1 = r0
				movi @a0, _F64_ONE
				invoke fb.div
				a0 := r0
				invoke fb.to_f32
				mem32[env_p + at.Adsr.release_inc] = r0:32
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
adsr_trigger:
	do
		let env_p @ abi.arg0, st @ abi.t0
		if env_p == 0 then
			ret
		end
		st = at.AdsrStage.ATTACK
		mem32[env_p + at.Adsr.stage] = st:32
		ret
	end

align 16
adsr_release:
	do
		let env_p @ abi.arg0, st @ abi.t0
		if env_p == 0 then
			ret
		end
		st = mem32[env_p + at.Adsr.stage]
		if st ~= at.AdsrStage.IDLE then
			st = at.AdsrStage.RELEASE
			mem32[env_p + at.Adsr.stage] = st:32
		end
		ret
	end

align 16
adsr_process_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let cur_buf @ abi.s0, rem @ abi.s1, ch_cnt @ abi.s2, stg @ abi.s3, lvl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(env_p: u64, atk_i: u64, dec_i: u64, sus_l: u64, rel_i: u64, ci: u64), align 16
			mem64[stack + frame.env_p] = a0
			cur_buf = a1
			rem:32 = a2:32
			ch_cnt:32 = a3:32
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if rem == 0 then
				r0 = at.Status.OK
				goto .done
			end
			if cur_buf ~= 0 then
				if ch_cnt == 0 then
					r0 = at.Status.INVALID
					goto .done
				end
			end

			stg = mem32[a0 + at.Adsr.stage]
			a0 = mem32[a0 + at.Adsr.level_f32]
			invoke fb.from_f32
			lvl = r0

			a1 = mem64[stack + frame.env_p]
			a0 = mem32[a1 + at.Adsr.attack_inc]
			invoke fb.from_f32
			mem64[stack + frame.atk_i] = r0

			a1 = mem64[stack + frame.env_p]
			a0 = mem32[a1 + at.Adsr.decay_inc]
			invoke fb.from_f32
			mem64[stack + frame.dec_i] = r0

			a1 = mem64[stack + frame.env_p]
			a0 = mem32[a1 + at.Adsr.sustain_level]
			invoke fb.from_f32
			mem64[stack + frame.sus_l] = r0

			a1 = mem64[stack + frame.env_p]
			a0 = mem32[a1 + at.Adsr.release_inc]
			invoke fb.from_f32
			mem64[stack + frame.rel_i] = r0

			while rem ~= 0 do
				match stg
					when at.AdsrStage.IDLE then
						lvl = 0
					when at.AdsrStage.ATTACK then
						a0 = lvl
						a1 = mem64[stack + frame.atk_i]
						invoke fb.add
						lvl = r0
						a0 := r0
						movi @a1, _F64_ONE
						invoke fb.cmp_ge
						if r0 ~= 0 then
							movi @lvl, _F64_ONE
							stg = at.AdsrStage.DECAY
						end
					when at.AdsrStage.DECAY then
						a0 = lvl
						a1 = mem64[stack + frame.dec_i]
						invoke fb.sub
						lvl = r0
						a0 := r0
						a1 = mem64[stack + frame.sus_l]
						invoke fb.cmp_le
						if r0 ~= 0 then
							lvl = mem64[stack + frame.sus_l]
							stg = at.AdsrStage.SUSTAIN
						end
					when at.AdsrStage.SUSTAIN then
						lvl = mem64[stack + frame.sus_l]
					when at.AdsrStage.RELEASE then
						a0 = lvl
						a1 = mem64[stack + frame.rel_i]
						invoke fb.sub
						lvl = r0
						a0 := r0
						a1 = 0
						invoke fb.cmp_le
						if r0 ~= 0 then
							lvl = 0
							stg = at.AdsrStage.IDLE
						end
				end

				if cur_buf ~= 0 then
					a0 = 0
					mem64[stack + frame.ci] = a0
					while a0 <u ch_cnt do
						a0 = mem32[cur_buf]
						invoke fb.from_f32
						a0 := r0
						a1 = lvl
						invoke fb.mul
						a0 := r0
						invoke fb.to_f32
						mem32[cur_buf] = r0:32
						cur_buf += 4
						a0 = mem64[stack + frame.ci]
						a0 += 1
						mem64[stack + frame.ci] = a0
					end
				end
				rem -= 1
			end

			a0 = mem64[stack + frame.env_p]
			mem32[a0 + at.Adsr.stage] = stg:32
			a0 = lvl
			invoke fb.to_f32
			a1 = mem64[stack + frame.env_p]
			mem32[a1 + at.Adsr.level_f32] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

end
