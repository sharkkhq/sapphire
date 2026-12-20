// std/audio/spectrum.asm — Layer 1: Freestanding N-Band Goertzel Filterbank Spectrum Analyzer
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/math/f64_bits.asm (0 bytes on import, zero OS imports, zero globals).
// Regions: text (align=16) (callers emitting spectrum.text must also emit fb.text).
// ABI:
//   All public routines take <= 4 GP arguments (abi.arg0..arg3).
//   Float arguments/fields are IEEE-754 f32 bit patterns in GP registers / structs.
//   All FP arithmetic delegates to std/math/f64_bits.asm for bit-identical x86-64/AArch64 results.
//   Pin-safe: never touches abi.s5, r15, x28, or x18.

module_version 1, 0, 0

import "types.asm" as at
import "std/math/f64_bits.asm" as fb

// ============================================================================
// Constants & Flags
// ============================================================================

FLAG_NO_HANN = 1

DEFAULT_MIN_HZ_F32   = 0x42200000 // 40.0f
DEFAULT_MAX_HZ_F32   = 0x467A0000 // 16000.0f
DEFAULT_FLOOR_DB_F32 = 0xC2700000 // -60.0f

_F64_ZERO    = 0x0000000000000000
_F64_1E_12   = 0x3D719799812DEA11
_F64_045     = 0x3FDCCCCCCCCCCCCD
_F64_0499    = 0x3FDFEF9DB22D0E56
_F64_HALF    = 0x3FE0000000000000
_F64_099     = 0x3FEFAE147AE147AE
_F64_ONE     = 0x3FF0000000000000
_F64_TWO     = 0x4000000000000000
_F64_FOUR    = 0x4010000000000000
_F64_TAU     = 0x401921FB54442D18
_F64_20_LN10 = 0x40215F2CED384F28
_F64_40      = 0x4044000000000000
_F64_100     = 0x4059000000000000
_F64_16000   = 0x40CF400000000000
_F64_NEG_60  = 0xC04E000000000000

_F32_ABS_MASK = 0x7FFFFFFF
_F32_INF_BITS = 0x7F800000

// ============================================================================
// Caller-Owned Structs (layout=c, Compile-Time Size & Offset Proofs)
// ============================================================================

struct SpectrumBand, layout=c
	center_hz_f32: u32
	magnitude_f32: u32
	db_f32:        u32
	level_pct:     u32
end

assert SpectrumBand.SIZE == 16
assert SpectrumBand.ALIGN == 4
assert SpectrumBand.center_hz_f32 == 0
assert SpectrumBand.magnitude_f32 == 4
assert SpectrumBand.db_f32 == 8
assert SpectrumBand.level_pct == 12

struct SpectrumConfig, layout=c
	out_bands:     ptr
	prev_levels:   ptr
	sample_rate:   u32
	num_bands:     u32
	min_hz_f32:    u32
	max_hz_f32:    u32
	floor_db_f32:  u32
	smoothing_f32: u32
	flags:         u32
	_pad0:         u32
end

assert SpectrumConfig.SIZE == 48
assert SpectrumConfig.ALIGN == 8
assert SpectrumConfig.out_bands == 0
assert SpectrumConfig.prev_levels == 8
assert SpectrumConfig.sample_rate == 16
assert SpectrumConfig.num_bands == 20
assert SpectrumConfig.min_hz_f32 == 24
assert SpectrumConfig.max_hz_f32 == 28
assert SpectrumConfig.floor_db_f32 == 32
assert SpectrumConfig.smoothing_f32 == 36
assert SpectrumConfig.flags == 40

// ============================================================================
// Public Contracts (All <= 4 GP Args, Pin-Safe, Hydro FFI)
// ============================================================================

// hydro: function config_default(cfg: *SpectrumConfig, out_bands: *SpectrumBand, num_bands: u32, sample_rate: u32): i32
contract config_default
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function band_center_hz(band_idx: u32, num_bands: u32, min_hz_bits: u32, max_hz_bits: u32): u32
contract band_center_hz
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function analyze_bands(samples_f32: *const f32, frame_count: u32, channels: u32, cfg: *const SpectrumConfig): i32
contract analyze_bands
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// config_default(cfg, out_bands, num_bands, sample_rate) -> Status
align 16
config_default:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let sv_cfg @ abi.s0, sv_out @ abi.s1, sv_nb @ abi.s2, sv_sr @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_cfg = a0
			sv_out = a1
			sv_nb:32 = a2:32
			sv_sr:32 = a3:32

			if sv_cfg == 0 then
				r0 = at.Status.INVALID
				goto .cd_done
			end
			if sv_out == 0 then
				r0 = at.Status.INVALID
				goto .cd_done
			end
			if sv_nb == 0 then
				r0 = at.Status.INVALID
				goto .cd_done
			end
			if sv_sr == 0 then
				r0 = at.Status.INVALID
				goto .cd_done
			end

			mem64[sv_cfg + SpectrumConfig.out_bands] = sv_out
			t0 = 0
			mem64[sv_cfg + SpectrumConfig.prev_levels] = t0
			mem32[sv_cfg + SpectrumConfig.sample_rate] = sv_sr:32
			mem32[sv_cfg + SpectrumConfig.num_bands] = sv_nb:32
			movi @t0, DEFAULT_MIN_HZ_F32
			mem32[sv_cfg + SpectrumConfig.min_hz_f32] = t0:32

			// max_hz = min(16000.0, sample_rate * 0.45)
			a0 = sv_sr
			invoke fb.from_u64
			a0 := r0
			movi @a1, _F64_045
			invoke fb.mul
			a0 := r0
			movi @a1, _F64_16000
			invoke fb.min
			a0 := r0
			invoke fb.to_f32
			mem32[sv_cfg + SpectrumConfig.max_hz_f32] = r0:32

			movi @t0, DEFAULT_FLOOR_DB_F32
			mem32[sv_cfg + SpectrumConfig.floor_db_f32] = t0:32
			t0 = 0
			mem32[sv_cfg + SpectrumConfig.smoothing_f32] = t0:32
			mem32[sv_cfg + SpectrumConfig.flags] = t0:32
			mem32[sv_cfg + SpectrumConfig._pad0] = t0:32

			r0 = at.Status.OK
			.cd_done:
		end
		ret
	end

// band_center_hz(band_idx, num_bands, min_hz_bits, max_hz_bits) -> f32 bits
align 16
band_center_hz:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let sv_idx @ abi.s0, sv_nb @ abi.s1, sv_min @ abi.s2, sv_max @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_idx:32 = a0:32
			sv_nb:32 = a1:32
			sv_min:32 = a2:32
			sv_max:32 = a3:32

			if sv_nb == 0 then
				r0 = 0
				goto .bch_done
			end
			if sv_idx >=u sv_nb then
				sv_idx = sv_nb
				sv_idx -= 1
			end

			a0 = sv_min
			invoke fb.from_f32
			sv_min = r0

			a0 = sv_max
			invoke fb.from_f32
			sv_max = r0

			if sv_nb == 1 then
				a0 = sv_min
				invoke fb.to_f32
				goto .bch_done
			end

			// exp(log(min_hz) + (idx / (num_bands - 1)) * log(max_hz / min_hz))
			a0 = sv_max
			a1 = sv_min
			invoke fb.div
			a0 := r0
			invoke fb.log
			sv_max = r0

			a0 = sv_idx
			invoke fb.from_u64
			sv_idx = r0

			a0 = sv_nb
			a0 -= 1
			invoke fb.from_u64
			a1 = r0
			a0 = sv_idx
			invoke fb.div
			a0 := r0
			a1 = sv_max
			invoke fb.mul
			sv_max = r0

			a0 = sv_min
			invoke fb.log
			a0 := r0
			a1 = sv_max
			invoke fb.add
			a0 := r0
			invoke fb.exp
			a0 := r0
			invoke fb.to_f32
			.bch_done:
		end
		ret
	end

// analyze_bands(samples_f32, frame_count, channels, cfg) -> Status
align 16
analyze_bands:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv_smp @ abi.s0, sv_nf @ abi.s1, sv_ch @ abi.s2, sv_b @ abi.s3, sv_n @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_p: u64, prev_p: u64, num_b: u64, use_hann: u64, sr_f: u64, nyq_f: u64, min_hz: u64, max_hz: u64, floor_db: u64, neg_floor: u64, alpha: u64, om_alpha: u64, scale_f: u64, inv_ch: u64, hann_c: u64, hann_2c: u64, log_min: u64, log_rat: u64, inv_bm1: u64, f_hz: u64, coeff: u64, s1: u64, s2: u64, hc_prev: u64, hc_curr: u64, x_val: u64, ch_i: u64, ptr_f: u64, mag: u64, db_v: u64), align 16
			sv_smp = a0
			sv_nf:32 = a1:32
			sv_ch:32 = a2:32

			if sv_smp == 0 then
				r0 = at.Status.INVALID
				goto .ab_done
			end
			if sv_nf == 0 then
				r0 = at.Status.INVALID
				goto .ab_done
			end
			if sv_ch == 0 then
				r0 = at.Status.INVALID
				goto .ab_done
			end
			if a3 == 0 then
				r0 = at.Status.INVALID
				goto .ab_done
			end

			t0 = mem64[a3 + SpectrumConfig.out_bands]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .ab_done
			end
			mem64[stack + frame.out_p] = t0

			t0 = mem64[a3 + SpectrumConfig.prev_levels]
			mem64[stack + frame.prev_p] = t0

			t0 = mem32[a3 + SpectrumConfig.num_bands]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .ab_done
			end
			mem64[stack + frame.num_b] = t0

			t0 = mem32[a3 + SpectrumConfig.sample_rate]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .ab_done
			end

			// Stash cfg pointer temporarily in sv_b during config parsing
			sv_b = a3

			// sr_f = f64(sample_rate), nyq_f = sr_f * 0.499
			a0 = t0
			invoke fb.from_u64
			mem64[stack + frame.sr_f] = r0
			a0 := r0
			movi @a1, _F64_0499
			invoke fb.mul
			mem64[stack + frame.nyq_f] = r0

			// min_hz (default 40.0, clamped [1.0, nyq_f])
			a0 = mem32[sv_b + SpectrumConfig.min_hz_f32]
			if a0 == 0 then
				movi @r0, _F64_40
			else
				invoke fb.from_f32
				mem64[stack + frame.min_hz] = r0
				a0 := r0
				invoke fb.is_finite
				if r0 == 0 then
					movi @r0, _F64_40
				else
					a0 = mem64[stack + frame.min_hz]
					a1 = 0
					invoke fb.cmp_gt
					if r0 == 0 then
						movi @r0, _F64_40
					else
						r0 = mem64[stack + frame.min_hz]
					end
				end
			end
			a0 := r0
			movi @a1, _F64_ONE
			a2 = mem64[stack + frame.nyq_f]
			invoke fb.clamp
			mem64[stack + frame.min_hz] = r0

			// max_hz (default min(16000.0, sr_f * 0.45), clamped [min_hz, nyq_f])
			a0 = mem32[sv_b + SpectrumConfig.max_hz_f32]
			if a0 == 0 then
				a0 = mem64[stack + frame.sr_f]
				movi @a1, _F64_045
				invoke fb.mul
				a0 := r0
				movi @a1, _F64_16000
				invoke fb.min
			else
				invoke fb.from_f32
				mem64[stack + frame.max_hz] = r0
				a0 := r0
				invoke fb.is_finite
				if r0 == 0 then
					a0 = mem64[stack + frame.sr_f]
					movi @a1, _F64_045
					invoke fb.mul
					a0 := r0
					movi @a1, _F64_16000
					invoke fb.min
				else
					a0 = mem64[stack + frame.max_hz]
					a1 = 0
					invoke fb.cmp_gt
					if r0 == 0 then
						a0 = mem64[stack + frame.sr_f]
						movi @a1, _F64_045
						invoke fb.mul
						a0 := r0
						movi @a1, _F64_16000
						invoke fb.min
					else
						r0 = mem64[stack + frame.max_hz]
					end
				end
			end
			a0 := r0
			a1 = mem64[stack + frame.min_hz]
			a2 = mem64[stack + frame.nyq_f]
			invoke fb.clamp
			mem64[stack + frame.max_hz] = r0

			// floor_db (default -60.0; must be < 0.0)
			a0 = mem32[sv_b + SpectrumConfig.floor_db_f32]
			if a0 == 0 then
				movi @r0, _F64_NEG_60
			else
				invoke fb.from_f32
				mem64[stack + frame.floor_db] = r0
				a0 := r0
				invoke fb.is_finite
				if r0 == 0 then
					movi @r0, _F64_NEG_60
				else
					a0 = mem64[stack + frame.floor_db]
					a1 = 0
					invoke fb.cmp_lt
					if r0 == 0 then
						movi @r0, _F64_NEG_60
					else
						r0 = mem64[stack + frame.floor_db]
					end
				end
			end
			mem64[stack + frame.floor_db] = r0
			a0 := r0
			invoke fb.neg
			mem64[stack + frame.neg_floor] = r0

			// smoothing alpha in [0.0, 0.99] when prev_levels != 0
			t0 = mem64[stack + frame.prev_p]
			if t0 == 0 then
				t0 = 0
				mem64[stack + frame.alpha] = t0
				movi @t0, _F64_ONE
				mem64[stack + frame.om_alpha] = t0
			else
				a0 = mem32[sv_b + SpectrumConfig.smoothing_f32]
				invoke fb.from_f32
				mem64[stack + frame.alpha] = r0
				a0 := r0
				invoke fb.is_finite
				if r0 == 0 then
					r0 = 0
				else
					a0 = mem64[stack + frame.alpha]
					a1 = 0
					movi @a2, _F64_099
					invoke fb.clamp
				end
				mem64[stack + frame.alpha] = r0
				a1 = r0
				movi @a0, _F64_ONE
				invoke fb.sub
				mem64[stack + frame.om_alpha] = r0
			end

			// Hann window flag & normalization scale
			t0 = mem32[sv_b + SpectrumConfig.flags]
			t0 &= FLAG_NO_HANN
			if t0 == 0 then
				if sv_nf >u 1 then
					t1 = 1
				else
					t1 = 0
				end
			else
				t1 = 0
			end
			mem64[stack + frame.use_hann] = t1

			a0 = sv_nf
			invoke fb.from_u64
			a1 = r0
			t0 = mem64[stack + frame.use_hann]
			if t0 ~= 0 then
				movi @a0, _F64_FOUR
			else
				movi @a0, _F64_TWO
			end
			invoke fb.div
			mem64[stack + frame.scale_f] = r0

			// Precompute Hann cosine recurrence step if enabled
			t0 = mem64[stack + frame.use_hann]
			if t0 ~= 0 then
				a0 = sv_nf
				a0 -= 1
				invoke fb.from_u64
				a1 = r0
				movi @a0, _F64_TAU
				invoke fb.div
				a0 := r0
				invoke fb.cos
				mem64[stack + frame.hann_c] = r0
				a0 := r0
				movi @a1, _F64_TWO
				invoke fb.mul
				mem64[stack + frame.hann_2c] = r0
			end

			// inv_ch = 1.0 / channels
			a0 = sv_ch
			invoke fb.from_u64
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.div
			mem64[stack + frame.inv_ch] = r0

			// Precompute log-spacing constants
			a0 = mem64[stack + frame.min_hz]
			invoke fb.log
			mem64[stack + frame.log_min] = r0

			t0 = mem64[stack + frame.num_b]
			if t0 >u 1 then
				a0 = mem64[stack + frame.max_hz]
				a1 = mem64[stack + frame.min_hz]
				invoke fb.div
				a0 := r0
				invoke fb.log
				mem64[stack + frame.log_rat] = r0

				a0 = mem64[stack + frame.num_b]
				a0 -= 1
				invoke fb.from_u64
				a1 = r0
				movi @a0, _F64_ONE
				invoke fb.div
				mem64[stack + frame.inv_bm1] = r0
			end

			// ---- Band Loop: b = 0 .. num_bands - 1 ----
			sv_b = 0
			.ab_band_loop:
			t0 = mem64[stack + frame.num_b]
			if sv_b >=u t0 then
				r0 = at.Status.OK
				goto .ab_done
			end

			// Center frequency f_hz
			if t0 == 1 then
				r0 = mem64[stack + frame.min_hz]
			else
				a0 = sv_b
				invoke fb.from_u64
				a0 := r0
				a1 = mem64[stack + frame.inv_bm1]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.log_rat]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.log_min]
				invoke fb.add
				a0 := r0
				invoke fb.exp
			end
			mem64[stack + frame.f_hz] = r0

			// Goertzel coeff = 2.0 * cos(2*pi * f_hz / sample_rate)
			a0 := r0
			movi @a1, _F64_TAU
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.sr_f]
			invoke fb.div
			a0 := r0
			invoke fb.cos
			a0 := r0
			movi @a1, _F64_TWO
			invoke fb.mul
			mem64[stack + frame.coeff] = r0

			// Initialize Goertzel & Hann recurrence state
			t0 = 0
			mem64[stack + frame.s1] = t0
			mem64[stack + frame.s2] = t0
			t0 = mem64[stack + frame.hann_c]
			mem64[stack + frame.hc_prev] = t0
			movi @t0, _F64_ONE
			mem64[stack + frame.hc_curr] = t0

			// ---- Sample Loop: n = 0 .. frame_count - 1 ----
			mem64[stack + frame.ptr_f] = sv_smp
			sv_n = 0
			.ab_frame_loop:
			if sv_n >=u sv_nf then
				goto .ab_frame_done
			end

			// Downmix channels to mono f64 (sanitizing NaN/Inf -> 0.0)
			if sv_ch == 1 then
				t0 = mem64[stack + frame.ptr_f]
				a0 = mem32[t0]
				t0 += 4
				mem64[stack + frame.ptr_f] = t0
				t1 = a0
				t1 &= _F32_ABS_MASK
				movi @a1, _F32_INF_BITS
				if t1 >=u a1 then
					r0 = 0
				else
					invoke fb.from_f32
				end
				mem64[stack + frame.x_val] = r0
			else
				t0 = 0
				mem64[stack + frame.x_val] = t0
				mem64[stack + frame.ch_i] = t0
				.ab_ch_loop:
				t0 = mem64[stack + frame.ch_i]
				if t0 >=u sv_ch then
					goto .ab_ch_done
				end
				t1 = mem64[stack + frame.ptr_f]
				a0 = mem32[t1]
				t1 += 4
				mem64[stack + frame.ptr_f] = t1
				t0 += 1
				mem64[stack + frame.ch_i] = t0

				t1 = a0
				t1 &= _F32_ABS_MASK
				movi @a1, _F32_INF_BITS
				if t1 <u a1 then
					invoke fb.from_f32
					a0 := r0
					a1 = mem64[stack + frame.x_val]
					invoke fb.add
					mem64[stack + frame.x_val] = r0
				end
				goto .ab_ch_loop
				.ab_ch_done:
				a0 = mem64[stack + frame.x_val]
				a1 = mem64[stack + frame.inv_ch]
				invoke fb.mul
				mem64[stack + frame.x_val] = r0
			end

			// Apply Hann window via 2-term cosine recurrence
			t0 = mem64[stack + frame.use_hann]
			if t0 ~= 0 then
				movi @a0, _F64_ONE
				a1 = mem64[stack + frame.hc_curr]
				invoke fb.sub
				a0 := r0
				movi @a1, _F64_HALF
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.x_val]
				invoke fb.mul
				mem64[stack + frame.x_val] = r0

				// hc_next = hann_2c * hc_curr - hc_prev
				a0 = mem64[stack + frame.hann_2c]
				a1 = mem64[stack + frame.hc_curr]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.hc_prev]
				invoke fb.sub
				t0 = mem64[stack + frame.hc_curr]
				mem64[stack + frame.hc_prev] = t0
				mem64[stack + frame.hc_curr] = r0
			end

			// Goertzel step: s0 = x_val + coeff * s1 - s2; s2 = s1; s1 = s0
			a0 = mem64[stack + frame.coeff]
			a1 = mem64[stack + frame.s1]
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.s2]
			invoke fb.sub
			a0 := r0
			a1 = mem64[stack + frame.x_val]
			invoke fb.add
			t0 = mem64[stack + frame.s1]
			mem64[stack + frame.s2] = t0
			mem64[stack + frame.s1] = r0

			sv_n += 1
			goto .ab_frame_loop

			.ab_frame_done:
			// power = s1*s1 + s2*s2 - coeff*s1*s2
			a0 = mem64[stack + frame.s1]
			a1 = a0
			invoke fb.mul
			mem64[stack + frame.x_val] = r0

			a0 = mem64[stack + frame.s2]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.x_val]
			invoke fb.add
			mem64[stack + frame.x_val] = r0

			a0 = mem64[stack + frame.coeff]
			a1 = mem64[stack + frame.s1]
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.s2]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.x_val]
			invoke fb.sub
			mem64[stack + frame.x_val] = r0

			// Guard power >= 0.0 -> mag = sqrt(power) * scale_f
			a0 := r0
			a1 = 0
			invoke fb.cmp_gt
			if r0 == 0 then
				r0 = 0
			else
				a0 = mem64[stack + frame.x_val]
				invoke fb.sqrt
				a0 := r0
				a1 = mem64[stack + frame.scale_f]
				invoke fb.mul
			end
			mem64[stack + frame.mag] = r0

			// Optional temporal smoothing via prev_levels[b]
			t0 = mem64[stack + frame.prev_p]
			if t0 ~= 0 then
				t1 = sv_b
				t1 <<= 2
				t0 += t1
				a0 = mem32[t0]
				invoke fb.from_f32
				mem64[stack + frame.x_val] = r0
				a0 := r0
				invoke fb.is_finite
				if r0 == 0 then
					t0 = 0
					mem64[stack + frame.x_val] = t0
				else
					a0 = mem64[stack + frame.x_val]
					a1 = 0
					invoke fb.cmp_gt
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.x_val] = t0
					end
				end

				// smoothed = alpha * prev + (1 - alpha) * mag
				a0 = mem64[stack + frame.alpha]
				a1 = mem64[stack + frame.x_val]
				invoke fb.mul
				mem64[stack + frame.x_val] = r0

				a0 = mem64[stack + frame.om_alpha]
				a1 = mem64[stack + frame.mag]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.x_val]
				invoke fb.add
				mem64[stack + frame.mag] = r0

				a0 := r0
				invoke fb.to_f32
				t0 = mem64[stack + frame.prev_p]
				t1 = sv_b
				t1 <<= 2
				t0 += t1
				mem32[t0] = r0:32
			end

			// dBFS = max(floor_db, 20 * log10(mag))
			a0 = mem64[stack + frame.mag]
			movi @a1, _F64_1E_12
			invoke fb.cmp_gt
			if r0 == 0 then
				r0 = mem64[stack + frame.floor_db]
			else
				a0 = mem64[stack + frame.mag]
				invoke fb.log
				a0 := r0
				movi @a1, _F64_20_LN10
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.floor_db]
				invoke fb.max
			end
			mem64[stack + frame.db_v] = r0

			// level_pct = clamp(round(((db - floor_db) / (-floor_db)) * 100.0), 0, 100)
			a0 := r0
			a1 = mem64[stack + frame.floor_db]
			invoke fb.sub
			a0 := r0
			a1 = mem64[stack + frame.neg_floor]
			invoke fb.div
			a0 := r0
			movi @a1, _F64_100
			invoke fb.mul
			a0 := r0
			a1 = 0
			movi @a2, _F64_100
			invoke fb.clamp
			a0 := r0
			movi @a1, _F64_HALF
			invoke fb.add
			a0 := r0
			invoke fb.floor
			a0 := r0
			invoke fb.to_u64
			if r0 >u 100 then
				r0 = 100
			end
			mem64[stack + frame.x_val] = r0

			// Write SpectrumBand[b]
			a0 = mem64[stack + frame.f_hz]
			invoke fb.to_f32
			t0 = sv_b
			t0 <<= 4
			t1 = mem64[stack + frame.out_p]
			t0 += t1
			mem32[t0 + SpectrumBand.center_hz_f32] = r0:32

			a0 = mem64[stack + frame.mag]
			invoke fb.to_f32
			t0 = sv_b
			t0 <<= 4
			t1 = mem64[stack + frame.out_p]
			t0 += t1
			mem32[t0 + SpectrumBand.magnitude_f32] = r0:32

			a0 = mem64[stack + frame.db_v]
			invoke fb.to_f32
			t0 = sv_b
			t0 <<= 4
			t1 = mem64[stack + frame.out_p]
			t0 += t1
			mem32[t0 + SpectrumBand.db_f32] = r0:32

			r0 = mem64[stack + frame.x_val]
			mem32[t0 + SpectrumBand.level_pct] = r0:32

			sv_b += 1
			goto .ab_band_loop

			.ab_done:
		end
		ret
	end

end
