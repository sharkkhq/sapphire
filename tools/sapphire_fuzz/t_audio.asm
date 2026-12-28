// tools/sapphire_fuzz/t_audio.asm
// Fuzz target "audio" — tests std/audio/{spatial,mixer,simd}.asm (dual-arch sysv_x64 & aapcs64):
//   1. Spatializer + VBAP + aliasing + LFE=0 + unit energy + listener/compute range bounds
//   2. Stateful IIR (OnePoleLpf, BinauralFoa) NaN/Inf recovery + FOA in-place decode & rotate
//   3. Mixer block-size invariance (max_blk=7 vs max_blk=24) + multichannel routing + NaN gains
//   4. SIMD mix_chan_gains_f32 guard-page bit-exact parity across channels 1..33, frames 1..8

import "std/mem.hydro" as mem
import "std/math/f64_bits.hydro" as f64b
import "std/audio/types.asm" as at
import "std/audio/spatial.hydro" as spat
import "std/audio/mixer.hydro" as mx
import "std/audio/simd.hydro" as asimd
import "core.asm" as fc

// IEEE-754 f64 bit constants for portable range checks
_F64_ZERO    = 0x0000000000000000
_F64_0001    = 0x3F50624DD2F1A9FC
_F64_025     = 0x3FD0000000000000
_F64_0999    = 0x3FEFF7CED916872B
_F64_ONE     = 0x3FF0000000000000
_F64_1001    = 0x3FF004189374BC6A
_F64_FOUR    = 0x4010000000000000
_F64_200     = 0x4069000000000000
_F64_20000   = 0x40D3880000000000

// IEEE-754 f32 bit constants
_F32_ZERO     = 0x00000000
_F32_NEG_ZERO = 0x80000000
_F32_SUBNORM  = 0x00000001
_F32_HALF     = 0x3F000000
_F32_NEG_HALF = 0xBF000000
_F32_ONE      = 0x3F800000
_F32_NEG_ONE  = 0xBF800000
_F32_2P5      = 0x40200000
_F32_1E20     = 0x60AD78EC
_F32_NEG_1E20 = 0xE0AD78EC
_F32_FLT_MAX  = 0x7F7FFFFF
_F32_NEG_FMAX = 0xFF7FFFFF
_F32_POS_INF  = 0x7F800000
_F32_NEG_INF  = 0xFF800000
_F32_QNAN     = 0x7FC00000
_F32_SNAN     = 0x7F800001
_F32_EXP_MASK = 0x7F800000

region text, align=16

preset_counts_tbl:
	byte 1, 2, 4, 6, 8, 8, 10, 12

err_preset:     byte "audio: layout_init_preset failed or count mismatch", 0
err_vbap_st:    byte "audio: vbap_gains returned non-OK status", 0
err_vbap_val:   byte "audio: vbap_gains emitted NaN/Inf or negative gain", 0
err_vbap_lfe:   byte "audio: vbap_gains emitted non-zero LFE channel gain", 0
err_vbap_nrg:   byte "audio: vbap_gains total energy sum(g^2) outside [0.999, 1.001]", 0
err_vbap_ali:   byte "audio: vbap_gains aliased (dir_xyz == out_gains) bit mismatch", 0
err_basis:      byte "audio: listener_set_basis returned non-OK status", 0
err_comp_st:    byte "audio: spatial.compute returned non-OK status", 0
err_comp_gain:  byte "audio: spatial.compute gain (dry/wet/lfe) out of [0.0, 1.0]", 0
err_comp_dop:   byte "audio: spatial.compute doppler_pitch out of [0.25, 4.0]", 0
err_comp_lpf:   byte "audio: spatial.compute lpf_cutoff_hz out of [200.0, 20000.0]", 0
err_comp_dist:  byte "audio: spatial.compute distance non-finite or negative", 0
err_lpf_st:     byte "audio: lpf_init or lpf_process_f32 returned non-OK", 0
err_lpf_nan:    byte "audio: lpf_process_f32 output or z1_f32 non-finite (NaN latch)", 0
err_bin_st:     byte "audio: binaural_init or binaural_process_foa_f32 returned non-OK", 0
err_bin_nan:    byte "audio: binaural_process_foa_f32 output or filter state non-finite", 0
err_foa_dec:    byte "audio: foa_decode_layout_f32 failed, non-finite, or in-place mismatch", 0
err_foa_rot:    byte "audio: foa_rotate_f32 failed, modified W, or emitted non-finite", 0
err_mix_st:     byte "audio: mixer init/play/config/render failed", 0
err_mix_inv:    byte "audio: mixer block-size invariance (max_blk=7 vs 24) bit mismatch", 0
err_mix_nan:    byte "audio: mixer render_f32 emitted non-finite sample", 0
err_simd_par:   byte "audio: simd.mix_chan_gains_f32 scalar parity mismatch", 0

// ---- Portable Float & PRNG Helpers ----

// _is_f32_finite(arg0=bits: u32) -> ret0=1 if finite else 0
align 4
_is_f32_finite:
	do
		let vbits @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		movi @t0, _F32_EXP_MASK
		vbits &= t0
		if vbits == t0 then
			r0 = 0
		else
			r0 = 1
		end
		ret
	end

// _f32_in_range(arg0=bits: u32, arg1=lo_f64: u64, arg2=hi_f64: u64) -> ret0=1 if finite and lo <= x <= hi else 0
align 4
_f32_in_range:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let s_val @ abi.s0, s_lo @ abi.s1, s_hi @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_val:32 = a0:32
			s_lo = a1
			s_hi = a2
			a0 = s_val
			invoke _is_f32_finite
			if r0 ~= 0 then
				a0 = s_val
				invoke f64b.from_f32
				s_val = r0
				a0 = s_val
				a1 = s_lo
				invoke f64b.cmp_ge
				if r0 ~= 0 then
					a0 = s_val
					a1 = s_hi
					invoke f64b.cmp_le
				end
			end
		end
		ret
	end

// _f32_ge_zero(arg0=bits: u32) -> ret0=1 if finite and x >= 0.0 else 0
align 4
_f32_ge_zero:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_val:32 = a0:32
			a0 = s_val
			invoke _is_f32_finite
			if r0 ~= 0 then
				a0 = s_val
				invoke f64b.from_f32
				a0 := r0
				a1 = _F64_ZERO
				invoke f64b.cmp_ge
			end
		end
		ret
	end

// _f32_mul_add(arg0=dst_bits: u32, arg1=gain_bits: u32, arg2=src_bits: u32) -> ret0=f32(dst + gain * src)
// Matches SSE2 mulps+addps and NEON fmul+fadd bit-for-bit.
if_arch aarch64
	align 4
	_f32_mul_add:
		fmov s0, w0
		fmov s1, w1
		fmov s2, w2
		fmul s1, s1, s2
		fadd s0, s0, s1
		fmov w0, s0
		ret
	elseif_arch x86_64
		align 16
	_f32_mul_add:
		movd xmm0, edi
		movd xmm1, esi
		movd xmm2, edx
		mulss xmm1, xmm2
		addss xmm0, xmm1
		movd eax, xmm0
		ret
end

// _gen_f32(arg0=FuzzCtx*, arg1=mode) -> ret0=f32_bits (u32)
//   mode 0: finite in [-10.0, 10.0]
//   mode 1: adversarial (finite, +-0, +-1e20, subnormal, qNaN, sNaN, +Inf, -Inf)
//   mode 2: finite in [-1.0, 1.0]
//   mode 3: spread (0.0, 0.5, 1.0, [0..1], -0.5, 2.5, qNaN, +Inf)
//   mode 4: adversarial without 1e20 (for mat3 * unit_vec overflow-free finiteness check)
align 4
_gen_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let s_ctx @ abi.s0, s_mode @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_ctx = a0
			s_mode = a1
			if s_mode == 0 then
				a0 = s_ctx
				a1 = 0
				a2 = 20000
				invoke fc.prng_range
				movi @t0, 10000
				r0 -= t0
				a0 := r0
				invoke f64b.from_i64
				a0 := r0
				movi @a1, _F64_0001
				invoke f64b.mul
				a0 := r0
				invoke f64b.to_f32
			elseif s_mode == 2 then
				a0 = s_ctx
				a1 = 0
				a2 = 2000
				invoke fc.prng_range
				r0 -= 1000
				a0 := r0
				invoke f64b.from_i64
				a0 := r0
				movi @a1, _F64_0001
				invoke f64b.mul
				a0 := r0
				invoke f64b.to_f32
			elseif s_mode == 3 then
				a0 = s_ctx
				a1 = 0
				a2 = 7
				invoke fc.prng_range
				match r0
					when 0 then
						r0 = _F32_ZERO
					when 1 then
						movi @r0, _F32_HALF
					when 2 then
						movi @r0, _F32_ONE
					when 3 then
						a0 = s_ctx
						a1 = 0
						a2 = 1000
						invoke fc.prng_range
						a0 := r0
						invoke f64b.from_i64
						a0 := r0
						movi @a1, _F64_0001
						invoke f64b.mul
						a0 := r0
						invoke f64b.to_f32
					when 4 then
						movi @r0, _F32_NEG_HALF
					when 5 then
						movi @r0, _F32_2P5
					when 6 then
						movi @r0, _F32_QNAN
					else
						movi @r0, _F32_POS_INF
				end
			else
				// mode 1 or mode 4 (adversarial, including +-FLT_MAX)
				a0 = s_ctx
				a1 = 0
				a2 = 17
				invoke fc.prng_range
				if r0 <u 8 then
					a0 = s_ctx
					a1 = 0
					invoke _gen_f32
				elseif r0 == 8 then
					r0 = _F32_ZERO
				elseif r0 == 9 then
					movi @r0, _F32_NEG_ZERO
				elseif r0 == 10 then
					if s_mode == 4 then
						movi @r0, _F32_ONE
					else
						a0 = s_ctx
						invoke fc.prng_u64
						t0 = r0
						t0 &= 1
						if t0 == 0 then
							movi @r0, _F32_1E20
						else
							movi @r0, _F32_NEG_1E20
						end
					end
				elseif r0 == 11 then
					r0 = _F32_SUBNORM
				elseif r0 == 12 then
					movi @r0, _F32_QNAN
				elseif r0 == 13 then
					movi @r0, _F32_POS_INF
				elseif r0 == 14 then
					movi @r0, _F32_NEG_INF
				elseif r0 == 15 then
					movi @r0, _F32_SNAN
				elseif r0 == 16 then
					movi @r0, _F32_FLT_MAX
				else
					movi @r0, _F32_NEG_FMAX
				end
			end
		end
		ret
	end

// ---- Part 1: Spatializer + VBAP + Aliasing + LFE/Energy + Listener/Compute ----
// _fuzz_spatial(arg0=FuzzCtx*) -> ret0=0 ok / 1 fail
align 4
_fuzz_spatial:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_fr @ abi.s1, s_lay @ abi.s2, s_spk @ abi.s3, s_cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_preset: u64, f_dir: u64, f_out: u64, f_ali: u64, f_spread: u64, f_sumsq: u64, f_i: u64, f_lst: u64, f_src: u64, f_res: u64, fwd: u32[4], upv: u32[4]), align 16
			s_ctx = a0
			s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

			while a0 == a0 do
				// Pick random preset 0..7
				a0 = s_ctx
				a1 = 0
				a2 = 7
				invoke fc.prng_range
				mem64[stack + frame.f_preset] = r0
				addr.near @t0, preset_counts_tbl
				s_cnt = mem8[t0 + r0]

				// Place SpeakerLayout tightly in aux, SpeakerDesc[count] tightly in in0
				a0 = s_ctx
				a0 += fc.FuzzCtx.aux_base
				a1 = spat.SpeakerLayout.SIZE
				a2 = 8
				invoke fc.guard_place_aligned
				s_lay = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.in0_base
				a1 = s_cnt
				a1 <<= 4
				a2 = 4
				invoke fc.guard_place_aligned
				s_spk = r0

				mem64[s_fr + fc.AbiFrame.in_x0] = s_lay
				mem64[s_fr + fc.AbiFrame.in_x1] = s_spk
				mem64[s_fr + fc.AbiFrame.in_x2] = s_cnt
				t0 = mem64[stack + frame.f_preset]
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.layout_init_preset
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				t1 = mem32[s_lay + spat.SpeakerLayout.count]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_preset
					a2 = t0
					a3 = mem64[stack + frame.f_preset]
					invoke fc.set_fail
					break
				end
				if t1 ~= s_cnt then
					a0 = s_ctx
					addr.near @a1, err_preset
					a2 = t1
					a3 = s_cnt
					invoke fc.set_fail
					break
				end

				// Place dir_xyz (12 bytes) tightly in in1
				a0 = s_ctx
				a0 += fc.FuzzCtx.in1_base
				a1 = 12
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_dir] = r0

				a0 = s_ctx
				a1 = 0
				a2 = 7
				invoke fc.prng_range
				t1 = mem64[stack + frame.f_dir]
				if r0 <u 3 then
					// Normal random finite vector
					a0 = s_ctx
					a1 = 0
					invoke _gen_f32
					t1 = mem64[stack + frame.f_dir]
					mem32[t1 + 0] = r0:32
					a0 = s_ctx
					a1 = 0
					invoke _gen_f32
					t1 = mem64[stack + frame.f_dir]
					mem32[t1 + 4] = r0:32
					a0 = s_ctx
					a1 = 0
					invoke _gen_f32
					t1 = mem64[stack + frame.f_dir]
					mem32[t1 + 8] = r0:32
				elseif r0 == 3 then
					// Zero vector (0, 0, 0)
					t0 = 0
					mem32[t1 + 0] = t0:32
					mem32[t1 + 4] = t0:32
					mem32[t1 + 8] = t0:32
				elseif r0 == 4 then
					// Zenith (0, +-1, 0)
					a0 = s_ctx
					invoke fc.prng_u64
					t1 = mem64[stack + frame.f_dir]
					t0 = 0
					mem32[t1 + 0] = t0:32
					mem32[t1 + 8] = t0:32
					r0 &= 1
					if r0 == 0 then
						movi @t0, _F32_ONE
					else
						movi @t0, _F32_NEG_ONE
					end
					mem32[t1 + 4] = t0:32
				elseif r0 == 5 then
					// Huge +-1e20
					a0 = s_ctx
					invoke fc.prng_u64
					t1 = mem64[stack + frame.f_dir]
					movi @t0, _F32_1E20
					a1 = r0
					a1 &= 1
					if a1 ~= 0 then
						movi @t0, _F32_NEG_1E20
					end
					mem32[t1 + 0] = t0:32
					movi @t0, _F32_1E20
					a1 = r0
					a1 &= 2
					if a1 ~= 0 then
						movi @t0, _F32_NEG_1E20
					end
					mem32[t1 + 4] = t0:32
					movi @t0, _F32_1E20
					a1 = r0
					a1 &= 4
					if a1 ~= 0 then
						movi @t0, _F32_NEG_1E20
					end
					mem32[t1 + 8] = t0:32
				elseif r0 == 6 then
					// Adversarial mix
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					t1 = mem64[stack + frame.f_dir]
					mem32[t1 + 0] = r0:32
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					t1 = mem64[stack + frame.f_dir]
					mem32[t1 + 4] = r0:32
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					t1 = mem64[stack + frame.f_dir]
					mem32[t1 + 8] = r0:32
				else
					// Explicit (qNaN, +Inf, -Inf)
					movi @t0, _F32_QNAN
					mem32[t1 + 0] = t0:32
					movi @t0, _F32_POS_INF
					mem32[t1 + 4] = t0:32
					movi @t0, _F32_NEG_INF
					mem32[t1 + 8] = t0:32
				end

				// Random spread (0.0, 0.5, 1.0, [0..1], <0, >1, NaN, +Inf)
				a0 = s_ctx
				a1 = 3
				invoke _gen_f32
				mem64[stack + frame.f_spread] = r0

				// Place out_gains tightly in out0
				a0 = s_ctx
				a0 += fc.FuzzCtx.out0_base
				a1 = s_cnt
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_out] = r0

				// Non-aliased vbap_gains
				mem64[s_fr + fc.AbiFrame.in_x0] = s_lay
				t0 = mem64[stack + frame.f_dir]
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				t0 = mem64[stack + frame.f_spread]
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				mem64[s_fr + fc.AbiFrame.in_x3] = r0
				a0 = s_ctx
				addr.near @a1, spat.vbap_gains
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_vbap_st
					a2 = t0
					a3 = mem64[stack + frame.f_preset]
					invoke fc.set_fail
					break
				end

				// Check every gain: finite >= 0, LFE strictly 0 bits, sum(g^2) in [0.999, 1.001]
				t0 = _F64_ZERO
				mem64[stack + frame.f_sumsq] = t0
				t0 = 0
				mem64[stack + frame.f_i] = t0
				r0 = 0
				while s_ctx == s_ctx do
					t0 = mem64[stack + frame.f_i]
					if t0 >=u s_cnt then
						break
					end
					t1 = mem64[stack + frame.f_out]
					a0 = mem32[t1 + t0 * 4]
					invoke _f32_ge_zero
					if r0 == 0 then
						t0 = mem64[stack + frame.f_i]
						t1 = mem64[stack + frame.f_out]
						a2 = mem32[t1 + t0 * 4]
						a0 = s_ctx
						addr.near @a1, err_vbap_val
						a3 = t0
						invoke fc.set_fail
						break
					end

					// Check LFE flag
					t0 = mem64[stack + frame.f_i]
					t1 = t0
					t1 <<= 4
					t1 += spat.SpeakerDesc.flags
					a1 = mem32[s_spk + t1]
					a1 &= spat.SpeakerFlags.LFE
					t1 = mem64[stack + frame.f_out]
					a2 = mem32[t1 + t0 * 4]
					if a1 ~= 0 then
						if a2 ~= 0 then
							a0 = s_ctx
							addr.near @a1, err_vbap_lfe
							a3 = t0
							invoke fc.set_fail
							break
						end
					end

					// Mix gain bits & accumulate sum(g^2)
					a0 = s_ctx
					a1 = a2
					invoke fc.mix

					t0 = mem64[stack + frame.f_i]
					t1 = mem64[stack + frame.f_out]
					a0 = mem32[t1 + t0 * 4]
					invoke f64b.from_f32
					a1 = r0
					a0 := r0
					invoke f64b.mul
					a1 = r0
					a0 = mem64[stack + frame.f_sumsq]
					invoke f64b.add
					mem64[stack + frame.f_sumsq] = r0

					t0 = mem64[stack + frame.f_i]
					t0 += 1
					mem64[stack + frame.f_i] = t0
					r0 = 0
				end
				if r0 ~= 0 then
					break
				end

				// Assert sum(g^2) in [0.999, 1.001]
				a0 = mem64[stack + frame.f_sumsq]
				movi @a1, _F64_0999
				invoke f64b.cmp_ge
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_vbap_nrg
					a2 = mem64[stack + frame.f_sumsq]
					a3 = mem64[stack + frame.f_preset]
					invoke fc.set_fail
					break
				end
				a0 = mem64[stack + frame.f_sumsq]
				movi @a1, _F64_1001
				invoke f64b.cmp_le
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_vbap_nrg
					a2 = mem64[stack + frame.f_sumsq]
					a3 = mem64[stack + frame.f_preset]
					invoke fc.set_fail
					break
				end

				// Aliased vbap_gains (dir_xyz == out_gains when count >= 3)
				if s_cnt >=u 3 then
					a0 = s_ctx
					a0 += fc.FuzzCtx.out1_base
					a1 = s_cnt
					a1 <<= 2
					a2 = 4
					invoke fc.guard_place_aligned
					mem64[stack + frame.f_ali] = r0

					a0 := r0
					a1 = mem64[stack + frame.f_dir]
					a2 = 12
					invoke mem.copy

					t0 = mem64[stack + frame.f_ali]
					mem64[s_fr + fc.AbiFrame.in_x0] = s_lay
					mem64[s_fr + fc.AbiFrame.in_x1] = t0
					t1 = mem64[stack + frame.f_spread]
					mem64[s_fr + fc.AbiFrame.in_x2] = t1
					mem64[s_fr + fc.AbiFrame.in_x3] = t0
					a0 = s_ctx
					addr.near @a1, spat.vbap_gains
					invoke fc.call_target
					if r0 ~= 0 then
						break
					end
					t0 = mem64[s_fr + fc.AbiFrame.out_x0]
					if t0 ~= 0 then
						a0 = s_ctx
						addr.near @a1, err_vbap_st
						a2 = t0
						a3 = 1
						invoke fc.set_fail
						break
					end
					a0 = mem64[stack + frame.f_out]
					a1 = mem64[stack + frame.f_ali]
					a2 = s_cnt
					a2 <<= 2
					invoke mem.eq
					if r0 == 0 then
						a0 = s_ctx
						addr.near @a1, err_vbap_ali
						a2 = mem64[stack + frame.f_preset]
						a3 = s_cnt
						invoke fc.set_fail
						break
					end
				end

				// ---- Fuzz listener_set_basis + spatial.compute ----
				a0 = s_ctx
				a0 += fc.FuzzCtx.in0_base
				a1 = spat.Listener3D.SIZE
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_lst] = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.in1_base
				a1 = spat.Source3D.SIZE
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_src] = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.out0_base
				a1 = spat.SpatialResult.SIZE
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_res] = r0

				t0 = mem64[stack + frame.f_lst]
				mem64[s_fr + fc.AbiFrame.in_x0] = t0
				a0 = s_ctx
				addr.near @a1, spat.listener_init
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_st
					a2 = t0
					a3 = 1
					invoke fc.set_fail
					break
				end

				t0 = mem64[stack + frame.f_src]
				mem64[s_fr + fc.AbiFrame.in_x0] = t0
				a0 = s_ctx
				addr.near @a1, spat.source_init
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_st
					a2 = t0
					a3 = 2
					invoke fc.set_fail
					break
				end

				// Build fwd/up (normal, collinear, zero, or adversarial)
				a0 = s_ctx
				a1 = 0
				a2 = 3
				invoke fc.prng_range
				if r0 == 0 then
					// Zero vectors
					addr_stack @t0, frame.fwd
					addr_stack @t1, frame.upv
					a1 = 0
					mem32[t0 + 0] = a1:32
					mem32[t0 + 4] = a1:32
					mem32[t0 + 8] = a1:32
					mem32[t1 + 0] = a1:32
					mem32[t1 + 4] = a1:32
					mem32[t1 + 8] = a1:32
				elseif r0 == 1 then
					// Collinear: up == fwd
					a0 = s_ctx
					a1 = 0
					invoke _gen_f32
					addr_stack @t0, frame.fwd
					addr_stack @t1, frame.upv
					mem32[t0 + 0] = r0:32
					mem32[t1 + 0] = r0:32
					a0 = s_ctx
					a1 = 0
					invoke _gen_f32
					addr_stack @t0, frame.fwd
					addr_stack @t1, frame.upv
					mem32[t0 + 4] = r0:32
					mem32[t1 + 4] = r0:32
					a0 = s_ctx
					a1 = 0
					invoke _gen_f32
					addr_stack @t0, frame.fwd
					addr_stack @t1, frame.upv
					mem32[t0 + 8] = r0:32
					mem32[t1 + 8] = r0:32
				else
					// Adversarial fwd & up (includes NaN/Inf/huge/finite)
					t0 = 0
					mem64[stack + frame.f_i] = t0
					while a0 == a0 do
						t0 = mem64[stack + frame.f_i]
						if t0 >=u 3 then
							break
						end
						a0 = s_ctx
						a1 = 1
						invoke _gen_f32
						t0 = mem64[stack + frame.f_i]
						addr_stack @t1, frame.fwd
						mem32[t1 + t0 * 4] = r0:32
						a0 = s_ctx
						a1 = 1
						invoke _gen_f32
						t0 = mem64[stack + frame.f_i]
						addr_stack @t1, frame.upv
						mem32[t1 + t0 * 4] = r0:32
						t0 += 1
						mem64[stack + frame.f_i] = t0
					end
				end

				t0 = mem64[stack + frame.f_lst]
				mem64[s_fr + fc.AbiFrame.in_x0] = t0
				addr_stack @t0, frame.fwd
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				addr_stack @t0, frame.upv
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				a0 = s_ctx
				addr.near @a1, spat.listener_set_basis
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_basis
					a2 = t0
					a3 = 0
					invoke fc.set_fail
					break
				end

				// Randomize Listener3D pos/vel/params (6 u32s at +0..+20, and 3 u32s at +60..+68)
				t0 = 0
				mem64[stack + frame.f_i] = t0
				while a0 == a0 do
					t0 = mem64[stack + frame.f_i]
					if t0 >=u 6 then
						break
					end
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					t0 = mem64[stack + frame.f_i]
					t1 = mem64[stack + frame.f_lst]
					mem32[t1 + t0 * 4] = r0:32
					t0 += 1
					mem64[stack + frame.f_i] = t0
				end
				t0 = 15
				mem64[stack + frame.f_i] = t0
				while a0 == a0 do
					t0 = mem64[stack + frame.f_i]
					if t0 >=u 18 then
						break
					end
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					t0 = mem64[stack + frame.f_i]
					t1 = mem64[stack + frame.f_lst]
					mem32[t1 + t0 * 4] = r0:32
					t0 += 1
					mem64[stack + frame.f_i] = t0
				end

				// Randomize all 23 float fields of Source3D (offsets 0..88)
				t0 = 0
				mem64[stack + frame.f_i] = t0
				while a0 == a0 do
					t0 = mem64[stack + frame.f_i]
					if t0 >=u 23 then
						break
					end
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					t0 = mem64[stack + frame.f_i]
					t1 = mem64[stack + frame.f_src]
					mem32[t1 + t0 * 4] = r0:32
					t0 += 1
					mem64[stack + frame.f_i] = t0
				end
				// Also randomize Source3D.flags (bit 0 = SLEEPING) to fuzz sleep/wake hysteresis
				a0 = s_ctx
				a1 = 0
				a2 = 1
				invoke fc.prng_range
				t1 = mem64[stack + frame.f_src]
				mem32[t1 + spat.Source3D.flags] = r0:32

				// Random attenuation model 0..3
				a0 = s_ctx
				a1 = 0
				a2 = 3
				invoke fc.prng_range

				t0 = mem64[stack + frame.f_lst]
				mem64[s_fr + fc.AbiFrame.in_x0] = t0
				t0 = mem64[stack + frame.f_src]
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				mem64[s_fr + fc.AbiFrame.in_x2] = r0
				t0 = mem64[stack + frame.f_res]
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.compute
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_st
					a2 = t0
					a3 = 0
					invoke fc.set_fail
					break
				end

				// Check SpatialResult invariants
				s_lay = mem64[stack + frame.f_res]

				// dry_gain in [0.0, 1.0]
				a0 = mem32[s_lay + spat.SpatialResult.dry_gain]
				a1 = _F64_ZERO
				movi @a2, _F64_ONE
				invoke _f32_in_range
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_gain
					a2 = mem32[s_lay + spat.SpatialResult.dry_gain]
					a3 = 0
					invoke fc.set_fail
					break
				end

				// wet_gain in [0.0, 1.0]
				a0 = mem32[s_lay + spat.SpatialResult.wet_gain]
				a1 = _F64_ZERO
				movi @a2, _F64_ONE
				invoke _f32_in_range
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_gain
					a2 = mem32[s_lay + spat.SpatialResult.wet_gain]
					a3 = 1
					invoke fc.set_fail
					break
				end

				// lfe_gain in [0.0, 1.0]
				a0 = mem32[s_lay + spat.SpatialResult.lfe_gain]
				a1 = _F64_ZERO
				movi @a2, _F64_ONE
				invoke _f32_in_range
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_gain
					a2 = mem32[s_lay + spat.SpatialResult.lfe_gain]
					a3 = 2
					invoke fc.set_fail
					break
				end

				// doppler_pitch in [0.25, 4.0]
				a0 = mem32[s_lay + spat.SpatialResult.doppler_pitch]
				movi @a1, _F64_025
				movi @a2, _F64_FOUR
				invoke _f32_in_range
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_dop
					a2 = mem32[s_lay + spat.SpatialResult.doppler_pitch]
					a3 = 0
					invoke fc.set_fail
					break
				end

				// lpf_cutoff_hz in [200.0, 20000.0]
				a0 = mem32[s_lay + spat.SpatialResult.lpf_cutoff_hz]
				movi @a1, _F64_200
				movi @a2, _F64_20000
				invoke _f32_in_range
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_lpf
					a2 = mem32[s_lay + spat.SpatialResult.lpf_cutoff_hz]
					a3 = 0
					invoke fc.set_fail
					break
				end

				// distance finite and >= 0.0
				a0 = mem32[s_lay + spat.SpatialResult.distance]
				invoke _f32_ge_zero
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_comp_dist
					a2 = mem32[s_lay + spat.SpatialResult.distance]
					a3 = 0
					invoke fc.set_fail
					break
				end

				// Mix SpatialResult outputs into transcript hash
				a0 = s_ctx
				a1 = mem32[s_lay + spat.SpatialResult.dry_gain]
				invoke fc.mix
				a0 = s_ctx
				a1 = mem32[s_lay + spat.SpatialResult.doppler_pitch]
				invoke fc.mix
				a0 = s_ctx
				a1 = mem32[s_lay + spat.SpatialResult.lpf_cutoff_hz]
				invoke fc.mix
				a0 = s_ctx
				a1 = mem32[s_lay + spat.SpatialResult.distance]
				invoke fc.mix

				r0 = 0
				break
			end
		end
		ret
	end

// ---- Part 2: Stateful IIR NaN/Inf Recovery + FOA In-Place Decode & Rotate ----
// _fuzz_iir_foa(arg0=FuzzCtx*) -> ret0=0 ok / 1 fail
align 4
_fuzz_iir_foa:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_fr @ abi.s1, s_obj @ abi.s2, s_buf @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_dst: u64, f_dly: u64, f_dflt: u64, f_lay: u64, f_spk: u64, f_mat: u64, saved_w: u32[8]), align 16
			s_ctx = a0
			s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

			while a0 == a0 do
				// ---- 2A. OnePoleLpf NaN/Inf recovery ----
				a0 = s_ctx
				a0 += fc.FuzzCtx.aux_base
				a1 = spat.OnePoleLpf.SIZE
				a2 = 4
				invoke fc.guard_place_aligned
				s_obj = r0

				a0 = s_ctx
				a1 = 1
				invoke _gen_f32
				mem64[s_fr + fc.AbiFrame.in_x0] = s_obj
				t0 = 48000
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				mem64[s_fr + fc.AbiFrame.in_x2] = r0
				a0 = s_ctx
				addr.near @a1, spat.lpf_init
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_lpf_st
					a2 = t0
					a3 = 0
					invoke fc.set_fail
					break
				end

				// Adversarial block of 16 samples tightly against PROT_NONE in in0
				a0 = s_ctx
				a0 += fc.FuzzCtx.in0_base
				a1 = 64
				a2 = 4
				invoke fc.guard_place_aligned
				s_buf = r0

				s_i = 0
				while s_i <u 16 do
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					mem32[s_buf + s_i * 4] = r0:32
					s_i += 1
				end

				mem64[s_fr + fc.AbiFrame.in_x0] = s_obj
				mem64[s_fr + fc.AbiFrame.in_x1] = s_buf
				t0 = 16
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				a0 = s_ctx
				addr.near @a1, spat.lpf_process_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_lpf_st
					a2 = t0
					a3 = 1
					invoke fc.set_fail
					break
				end

				// Assert all 16 output samples and z1_f32 are finite
				s_i = 0
				r0 = 0
				while s_i <u 16 do
					a0 = mem32[s_buf + s_i * 4]
					invoke _is_f32_finite
					if r0 == 0 then
						a0 = s_ctx
						addr.near @a1, err_lpf_nan
						a2 = mem32[s_buf + s_i * 4]
						a3 = s_i
						invoke fc.set_fail
						break
					end
					r0 = 0
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end
				a0 = mem32[s_obj + spat.OnePoleLpf.z1_f32]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_lpf_nan
					a2 = mem32[s_obj + spat.OnePoleLpf.z1_f32]
					a3 = 99
					invoke fc.set_fail
					break
				end

				// Follow-up finite block of 16 samples
				s_i = 0
				while s_i <u 16 do
					a0 = s_ctx
					a1 = 2
					invoke _gen_f32
					mem32[s_buf + s_i * 4] = r0:32
					s_i += 1
				end
				mem64[s_fr + fc.AbiFrame.in_x0] = s_obj
				mem64[s_fr + fc.AbiFrame.in_x1] = s_buf
				t0 = 16
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				a0 = s_ctx
				addr.near @a1, spat.lpf_process_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_lpf_st
					a2 = t0
					a3 = 2
					invoke fc.set_fail
					break
				end
				s_i = 0
				r0 = 0
				while s_i <u 16 do
					a0 = mem32[s_buf + s_i * 4]
					invoke _is_f32_finite
					if r0 == 0 then
						a0 = s_ctx
						addr.near @a1, err_lpf_nan
						a2 = mem32[s_buf + s_i * 4]
						a3 = 100
						invoke fc.set_fail
						break
					end
					r0 = 0
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end
				a0 = mem32[s_obj + spat.OnePoleLpf.z1_f32]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_lpf_nan
					a2 = mem32[s_obj + spat.OnePoleLpf.z1_f32]
					a3 = 199
					invoke fc.set_fail
					break
				end
				a0 = s_ctx
				a1 = mem32[s_buf + 60]
				invoke fc.mix

				// ---- 2B. BinauralFoa NaN/Inf recovery ----
				t0 = 48000
				mem64[s_fr + fc.AbiFrame.in_x0] = t0
				a0 = s_ctx
				addr.near @a1, spat.binaural_query_floats
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				mem64[stack + frame.f_dflt] = t0

				a0 = s_ctx
				a0 += fc.FuzzCtx.aux_base
				a1 = spat.BinauralFoa.SIZE
				a2 = 8
				invoke fc.guard_place_aligned
				s_obj = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.out1_base
				a1 = mem64[stack + frame.f_dflt]
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_dly] = r0

				mem64[s_fr + fc.AbiFrame.in_x0] = s_obj
				mem64[s_fr + fc.AbiFrame.in_x1] = r0
				t0 = mem64[stack + frame.f_dflt]
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				t0 = 48000
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.binaural_init
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_st
					a2 = t0
					a3 = 0
					invoke fc.set_fail
					break
				end

				// 8 FOA frames (32 f32s = 128B) in in0, 8 stereo frames (16 f32s = 64B) in out0
				a0 = s_ctx
				a0 += fc.FuzzCtx.in0_base
				a1 = 128
				a2 = 4
				invoke fc.guard_place_aligned
				s_buf = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.out0_base
				a1 = 64
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_dst] = r0

				// Adversarial FOA block
				s_i = 0
				while s_i <u 32 do
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					mem32[s_buf + s_i * 4] = r0:32
					s_i += 1
				end

				mem64[s_fr + fc.AbiFrame.in_x0] = s_obj
				mem64[s_fr + fc.AbiFrame.in_x1] = s_buf
				t0 = mem64[stack + frame.f_dst]
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				t0 = 8
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.binaural_process_foa_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_st
					a2 = t0
					a3 = 1
					invoke fc.set_fail
					break
				end

				// Check all 16 stereo samples & all 4 filter states
				s_i = 0
				r0 = 0
				while s_i <u 16 do
					t0 = mem64[stack + frame.f_dst]
					a0 = mem32[t0 + s_i * 4]
					invoke _is_f32_finite
					if r0 == 0 then
						t0 = mem64[stack + frame.f_dst]
						a2 = mem32[t0 + s_i * 4]
						a0 = s_ctx
						addr.near @a1, err_bin_nan
						a3 = s_i
						invoke fc.set_fail
						break
					end
					r0 = 0
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end

				a0 = mem32[s_obj + spat.BinauralFoa.z_shadow_l]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_shadow_l]
					a3 = 100
					invoke fc.set_fail
					break
				end
				a0 = mem32[s_obj + spat.BinauralFoa.z_shadow_r]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_shadow_r]
					a3 = 101
					invoke fc.set_fail
					break
				end
				a0 = mem32[s_obj + spat.BinauralFoa.z_rear]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_rear]
					a3 = 102
					invoke fc.set_fail
					break
				end
				a0 = mem32[s_obj + spat.BinauralFoa.z_down]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_down]
					a3 = 103
					invoke fc.set_fail
					break
				end

				// Follow-up finite FOA block
				s_i = 0
				while s_i <u 32 do
					a0 = s_ctx
					a1 = 2
					invoke _gen_f32
					mem32[s_buf + s_i * 4] = r0:32
					s_i += 1
				end
				mem64[s_fr + fc.AbiFrame.in_x0] = s_obj
				mem64[s_fr + fc.AbiFrame.in_x1] = s_buf
				t0 = mem64[stack + frame.f_dst]
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				t0 = 8
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.binaural_process_foa_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_st
					a2 = t0
					a3 = 2
					invoke fc.set_fail
					break
				end
				s_i = 0
				r0 = 0
				while s_i <u 16 do
					t0 = mem64[stack + frame.f_dst]
					a0 = mem32[t0 + s_i * 4]
					invoke _is_f32_finite
					if r0 == 0 then
						t0 = mem64[stack + frame.f_dst]
						a2 = mem32[t0 + s_i * 4]
						a3 = 200
						a0 = s_ctx
						addr.near @a1, err_bin_nan
						invoke fc.set_fail
						break
					end
					r0 = 0
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end
				a0 = mem32[s_obj + spat.BinauralFoa.z_shadow_l]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_shadow_l]
					a3 = 201
					invoke fc.set_fail
					break
				end
				a0 = mem32[s_obj + spat.BinauralFoa.z_shadow_r]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_shadow_r]
					a3 = 202
					invoke fc.set_fail
					break
				end
				a0 = mem32[s_obj + spat.BinauralFoa.z_rear]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_rear]
					a3 = 203
					invoke fc.set_fail
					break
				end
				a0 = mem32[s_obj + spat.BinauralFoa.z_down]
				invoke _is_f32_finite
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_bin_nan
					a2 = mem32[s_obj + spat.BinauralFoa.z_down]
					a3 = 204
					invoke fc.set_fail
					break
				end

				t0 = mem64[stack + frame.f_dst]
				a0 = s_ctx
				a1 = mem32[t0 + 0]
				invoke fc.mix
				t0 = mem64[stack + frame.f_dst]
				a0 = s_ctx
				a1 = mem32[t0 + 60]
				invoke fc.mix

				// ---- 2C. FOA Decode on QUAD: non-aliased vs in-place bit-exact ----
				a0 = s_ctx
				a0 += fc.FuzzCtx.aux_base
				a1 = spat.SpeakerLayout.SIZE
				a2 = 8
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_lay] = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.in1_base
				a1 = 64
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_spk] = r0

				t0 = mem64[stack + frame.f_lay]
				mem64[s_fr + fc.AbiFrame.in_x0] = t0
				mem64[s_fr + fc.AbiFrame.in_x1] = r0
				t0 = 4
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				t0 = spat.SpeakerPreset.QUAD
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.layout_init_preset
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_preset
					a2 = t0
					a3 = spat.SpeakerPreset.QUAD
					invoke fc.set_fail
					break
				end

				// 8 frames FOA (128B) in in0, non-aliased dst (128B) in out0, in-place (128B) in out1
				a0 = s_ctx
				a0 += fc.FuzzCtx.in0_base
				a1 = 128
				a2 = 4
				invoke fc.guard_place_aligned
				s_buf = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.out0_base
				a1 = 128
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_dst] = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.out1_base
				a1 = 128
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_dly] = r0

				// Fill s_buf with finite + adversarial (NaN/Inf/subnormal) floats
				s_i = 0
				while s_i <u 32 do
					a0 = s_ctx
					a1 = 1
					invoke _gen_f32
					mem32[s_buf + s_i * 4] = r0:32
					s_i += 1
				end

				// Copy s_buf -> out1 for in-place decode
				a0 = mem64[stack + frame.f_dly]
				a1 = s_buf
				a2 = 128
				invoke mem.copy

				// Non-aliased decode: s_buf -> out0
				mem64[s_fr + fc.AbiFrame.in_x0] = s_buf
				t0 = mem64[stack + frame.f_dst]
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				t0 = 8
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				t0 = mem64[stack + frame.f_lay]
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.foa_decode_layout_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_foa_dec
					a2 = t0
					a3 = 0
					invoke fc.set_fail
					break
				end

				// In-place decode: out1 -> out1
				t0 = mem64[stack + frame.f_dly]
				mem64[s_fr + fc.AbiFrame.in_x0] = t0
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				t0 = 8
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				t0 = mem64[stack + frame.f_lay]
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, spat.foa_decode_layout_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_foa_dec
					a2 = t0
					a3 = 1
					invoke fc.set_fail
					break
				end

				a0 = mem64[stack + frame.f_dst]
				a1 = mem64[stack + frame.f_dly]
				a2 = 128
				invoke mem.eq
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_foa_dec
					a2 = 0
					a3 = 2
					invoke fc.set_fail
					break
				end

				// Assert all 32 decoded output floats are strictly finite
				s_i = 0
				r0 = 0
				while s_i <u 32 do
					t0 = mem64[stack + frame.f_dst]
					a0 = mem32[t0 + s_i * 4]
					invoke _is_f32_finite
					if r0 == 0 then
						t0 = mem64[stack + frame.f_dst]
						a2 = mem32[t0 + s_i * 4]
						a0 = s_ctx
						addr.near @a1, err_foa_dec
						a3 = s_i
						invoke fc.set_fail
						break
					end
					r0 = 0
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end

				t0 = mem64[stack + frame.f_dst]
				a0 = s_ctx
				a1 = mem32[t0 + 0]
				invoke fc.mix

				// ---- 2D. FOA Rotate with random/NaN/Inf mat3 ----
				a0 = s_ctx
				a0 += fc.FuzzCtx.in1_base
				a1 = 36
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_mat] = r0

				// Save original W for all 8 frames in s_buf
				s_i = 0
				while s_i <u 8 do
					t0 = s_i
					t0 <<= 4
					t1 = mem32[s_buf + t0]
					addr_stack @a1, frame.saved_w
					mem32[a1 + s_i * 4] = t1:32
					s_i += 1
				end

				// Fill 9-float mat3 with mode 4 (finite [-10,10], 0, subnormal, NaN, +-Inf)
				s_i = 0
				while s_i <u 9 do
					a0 = s_ctx
					a1 = 4
					invoke _gen_f32
					t0 = mem64[stack + frame.f_mat]
					mem32[t0 + s_i * 4] = r0:32
					s_i += 1
				end

				mem64[s_fr + fc.AbiFrame.in_x0] = s_buf
				t0 = 8
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				t0 = mem64[stack + frame.f_mat]
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				a0 = s_ctx
				addr.near @a1, spat.foa_rotate_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_foa_rot
					a2 = t0
					a3 = 0
					invoke fc.set_fail
					break
				end

				// Assert W unchanged for all 8 frames
				s_i = 0
				r0 = 0
				while s_i <u 8 do
					t0 = s_i
					t0 <<= 4
					t1 = mem32[s_buf + t0]
					addr_stack @a1, frame.saved_w
					a2 = mem32[a1 + s_i * 4]
					if t1 ~= a2 then
						a0 = s_ctx
						addr.near @a1, err_foa_rot
						a2 = t1
						a3 = s_i
						invoke fc.set_fail
						break
					end
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end

				// Assert all rotated dipole floats (Y', Z', X'; ch 1..3) are finite (W=ch0 is preserved verbatim)
				s_i = 0
				r0 = 0
				while s_i <u 32 do
					t0 = s_i
					t0 &= 3
					if t0 ~= 0 then
						a0 = mem32[s_buf + s_i * 4]
						invoke _is_f32_finite
						if r0 == 0 then
							a0 = s_ctx
							addr.near @a1, err_foa_rot
							a2 = mem32[s_buf + s_i * 4]
							a3 = 100
							invoke fc.set_fail
							break
						end
					end
					r0 = 0
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end

				a0 = s_ctx
				a1 = mem32[s_buf + 4]
				invoke fc.mix

				r0 = 0
				break
			end
		end
		ret
	end

// ---- Part 3A: Mixer Block-Size Invariance (max_blk=7 vs max_blk=24) ----
// _render_mixer_pass(arg0=FuzzCtx*, arg1=dst*, arg2=channels, arg3=max_blk, arg4=params*) -> ret0=0 ok / 1 fail
// params u64[4]: [0]=pcm_src*, [1]=chan_gains*, [2]=(start_delay | (gain_ramp << 32)), [3]=target_gain_bits
align 4
_render_mixer_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_fr @ abi.s1, s_ch @ abi.s2, s_mx @ abi.s3, s_h @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_dst: u64, f_blk: u64, f_par: u64, f_cfg: u64, f_desc: u64, f_wflt: u64), align 16
			s_ctx = a0
			s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]
			mem64[stack + frame.f_dst] = a1
			s_ch = a2
			mem64[stack + frame.f_blk] = a3
			mem64[stack + frame.f_par] = a4

			while a0 == a0 do
				// Carve Mixer, MixerConfig, PlayPcmDesc, Voice[2], Bus[1] from scratch_buf + 1024
				t0 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
				t0 += 1024
				s_mx = t0
				t0 += 128
				mem64[stack + frame.f_cfg] = t0
				t0 += 64
				mem64[stack + frame.f_desc] = t0
				t0 += 128
				// Voices at t0 (2 * 160 = 320B), Buses at t0 + 384 (1 * 64B)

				// Place work_buf tightly against PROT_NONE in in0:
				// work_floats = max_blk * (bus_cap + 1) * channels = max_blk * 2 * channels
				a1 = mem64[stack + frame.f_blk]
				a1 <<= 1
				a1 *= s_ch
				mem64[stack + frame.f_wflt] = a1
				a1 <<= 2
				a0 = s_ctx
				a0 += fc.FuzzCtx.in0_base
				a2 = 4
				invoke fc.guard_place_aligned

				// Populate MixerConfig
				t1 = mem64[stack + frame.f_cfg]
				t0 = 48000
				mem32[t1 + at.MixerConfig.sample_rate] = t0:32
				mem32[t1 + at.MixerConfig.channels] = s_ch:32
				t0 = 2
				mem32[t1 + at.MixerConfig.voice_cap] = t0:32
				t0 = 1
				mem32[t1 + at.MixerConfig.bus_cap] = t0:32
				t0 = s_mx
				t0 += 320
				mem64[t1 + at.MixerConfig.voices] = t0
				t0 += 384
				mem64[t1 + at.MixerConfig.buses] = t0
				mem64[t1 + at.MixerConfig.work_buf] = r0
				t0 = mem64[stack + frame.f_wflt]
				mem64[t1 + at.MixerConfig.work_floats] = t0

				mem64[s_fr + fc.AbiFrame.in_x0] = s_mx
				mem64[s_fr + fc.AbiFrame.in_x1] = t1
				a0 = s_ctx
				addr.near @a1, mx.init
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_mix_st
					a2 = t0
					a3 = 1
					invoke fc.set_fail
					break
				end

				// Populate PlayPcmDesc (mono F32, 24 frames, 48000 Hz)
				t1 = mem64[stack + frame.f_desc]
				a0 = mem64[stack + frame.f_par]
				t0 = mem64[a0 + 0]
				mem64[t1 + at.PlayPcmDesc.data] = t0
				t0 = 24
				mem64[t1 + at.PlayPcmDesc.frames] = t0
				t0 = 48000
				mem32[t1 + at.PlayPcmDesc.sample_rate] = t0:32
				t0 = 1
				mem32[t1 + at.PlayPcmDesc.channels] = t0:32
				t0 = at.SampleFormat.F32
				mem32[t1 + at.PlayPcmDesc.format] = t0:32
				t0 = 0
				mem32[t1 + at.PlayPcmDesc.bus_id] = t0:32
				movi @t0, _F32_HALF
				mem32[t1 + at.PlayPcmDesc.gain_f32] = t0:32
				t0 = 0
				mem32[t1 + at.PlayPcmDesc.pan_f32] = t0:32
				movi @t0, _F32_ONE
				mem32[t1 + at.PlayPcmDesc.pitch_f32] = t0:32
				t0 = 0
				mem32[t1 + at.PlayPcmDesc.loop_count] = t0:32
				mem64[t1 + at.PlayPcmDesc.loop_start] = t0
				mem64[t1 + at.PlayPcmDesc.loop_end] = t0
				mem64[t1 + at.PlayPcmDesc.resampler] = t0

				mem64[s_fr + fc.AbiFrame.in_x0] = s_mx
				mem64[s_fr + fc.AbiFrame.in_x1] = t1
				a0 = s_ctx
				addr.near @a1, mx.play_pcm
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				s_h = mem64[s_fr + fc.AbiFrame.out_x0]
				if s_h == 0 then
					a0 = s_ctx
					addr.near @a1, err_mix_st
					a2 = 0
					a3 = 2
					invoke fc.set_fail
					break
				end

				// Set start_delay
				a0 = mem64[stack + frame.f_par]
				t0 = mem32[a0 + 16]
				mem64[s_fr + fc.AbiFrame.in_x0] = s_mx
				mem64[s_fr + fc.AbiFrame.in_x1] = s_h
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				a0 = s_ctx
				addr.near @a1, mx.voice_set_start_delay
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_mix_st
					a2 = t0
					a3 = 3
					invoke fc.set_fail
					break
				end

				// Set gain ramp
				a0 = mem64[stack + frame.f_par]
				t0 = mem64[a0 + 24]
				t1 = mem32[a0 + 20]
				mem64[s_fr + fc.AbiFrame.in_x0] = s_mx
				mem64[s_fr + fc.AbiFrame.in_x1] = s_h
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				mem64[s_fr + fc.AbiFrame.in_x3] = t1
				a0 = s_ctx
				addr.near @a1, mx.voice_set_gain
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_mix_st
					a2 = t0
					a3 = 4
					invoke fc.set_fail
					break
				end

				// Set chan_gains
				a0 = mem64[stack + frame.f_par]
				t0 = mem64[a0 + 8]
				mem64[s_fr + fc.AbiFrame.in_x0] = s_mx
				mem64[s_fr + fc.AbiFrame.in_x1] = s_h
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				t0 = 0
				mem64[s_fr + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, mx.voice_set_channel_gains
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 0 then
					a0 = s_ctx
					addr.near @a1, err_mix_st
					a2 = t0
					a3 = 5
					invoke fc.set_fail
					break
				end

				// Render 24 frames into dst
				mem64[s_fr + fc.AbiFrame.in_x0] = s_mx
				t0 = mem64[stack + frame.f_dst]
				mem64[s_fr + fc.AbiFrame.in_x1] = t0
				t0 = 24
				mem64[s_fr + fc.AbiFrame.in_x2] = t0
				a0 = s_ctx
				addr.near @a1, mx.render_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end
				t0 = mem64[s_fr + fc.AbiFrame.out_x0]
				if t0 ~= 24 then
					a0 = s_ctx
					addr.near @a1, err_mix_st
					a2 = t0
					a3 = 6
					invoke fc.set_fail
					break
				end

				r0 = 0
				break
			end
		end
		ret
	end

// _fuzz_mixer(arg0=FuzzCtx*) -> ret0=0 ok / 1 fail
align 4
_fuzz_mixer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_ch @ abi.s1, s_d0 @ abi.s2, s_d1 @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(params: u64[4], f_nsmp: u64), align 16
			s_ctx = a0

			while a0 == a0 do
				// Random channels in 1..12
				a0 = s_ctx
				a1 = 1
				a2 = 12
				invoke fc.prng_range
				s_ch = r0

				// Fill 24 frames of mono F32 PCM in scratch_buf + 0
				t0 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
				addr_stack @t1, frame.params
				mem64[t1 + 0] = t0
				s_i = 0
				while s_i <u 24 do
					a0 = s_ctx
					a1 = 2
					invoke _gen_f32
					t0 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
					mem32[t0 + s_i * 4] = r0:32
					s_i += 1
				end

				// Place chan_gains (channels * 4 bytes) tightly against PROT_NONE in in1
				a0 = s_ctx
				a0 += fc.FuzzCtx.in1_base
				a1 = s_ch
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				addr_stack @t1, frame.params
				mem64[t1 + 8] = r0

				// Fill chan_gains with finite [-1, 1] + occasional NaN/Inf
				s_i = 0
				while s_i <u s_ch do
					a0 = s_ctx
					a1 = 0
					a2 = 7
					invoke fc.prng_range
					if r0 == 0 then
						movi @r0, _F32_QNAN
					elseif r0 == 1 then
						movi @r0, _F32_POS_INF
					elseif r0 == 2 then
						movi @r0, _F32_NEG_INF
					else
						a0 = s_ctx
						a1 = 2
						invoke _gen_f32
					end
					addr_stack @t1, frame.params
					t0 = mem64[t1 + 8]
					mem32[t0 + s_i * 4] = r0:32
					s_i += 1
				end

				// Random start_delay in 0..15, gain_ramp in 0..24, target_gain in [0.0, 1.0]
				a0 = s_ctx
				a1 = 0
				a2 = 15
				invoke fc.prng_range
				addr_stack @t1, frame.params
				mem32[t1 + 16] = r0:32

				a0 = s_ctx
				a1 = 0
				a2 = 24
				invoke fc.prng_range
				addr_stack @t1, frame.params
				mem32[t1 + 20] = r0:32

				a0 = s_ctx
				a1 = 0
				a2 = 1000
				invoke fc.prng_range
				a0 := r0
				invoke f64b.from_i64
				a0 := r0
				movi @a1, _F64_0001
				invoke f64b.mul
				a0 := r0
				invoke f64b.to_f32
				addr_stack @t1, frame.params
				mem64[t1 + 24] = r0

				// Allocate dst_a (out0) and dst_b (out1) tightly against PROT_NONE: 24 * ch * 4 bytes
				t0 = s_ch
				t1 = 24
				t0 *= t1
				mem64[stack + frame.f_nsmp] = t0
				t0 <<= 2

				a0 = s_ctx
				a0 += fc.FuzzCtx.out0_base
				a1 = t0
				a2 = 4
				invoke fc.guard_place_aligned
				s_d0 = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.out1_base
				a1 = mem64[stack + frame.f_nsmp]
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				s_d1 = r0

				// Pass A: max_blk = 7
				a0 = s_ctx
				a1 = s_d0
				a2 = s_ch
				a3 = 7
				addr_stack @a4, frame.params
				invoke _render_mixer_pass
				if r0 ~= 0 then
					break
				end

				// Pass B: max_blk = 24
				a0 = s_ctx
				a1 = s_d1
				a2 = s_ch
				a3 = 24
				addr_stack @a4, frame.params
				invoke _render_mixer_pass
				if r0 ~= 0 then
					break
				end

				// Assert exact bit-for-bit equality
				a0 = s_d0
				a1 = s_d1
				a2 = mem64[stack + frame.f_nsmp]
				a2 <<= 2
				invoke mem.eq
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_mix_inv
					a2 = s_ch
					a3 = mem64[stack + frame.f_nsmp]
					invoke fc.set_fail
					break
				end

				// Assert every output sample is finite
				s_i = 0
				r0 = 0
				while s_ctx == s_ctx do
					t0 = mem64[stack + frame.f_nsmp]
					if s_i >=u t0 then
						break
					end
					a0 = mem32[s_d0 + s_i * 4]
					invoke _is_f32_finite
					if r0 == 0 then
						a0 = s_ctx
						addr.near @a1, err_mix_nan
						a2 = mem32[s_d0 + s_i * 4]
						a3 = s_i
						invoke fc.set_fail
						break
					end
					r0 = 0
					s_i += 1
				end
				if r0 ~= 0 then
					break
				end

				// Mix first and last samples into hash
				a0 = s_ctx
				a1 = mem32[s_d0 + 0]
				invoke fc.mix
				t0 = mem64[stack + frame.f_nsmp]
				t0 -= 1
				a0 = s_ctx
				a1 = mem32[s_d0 + t0 * 4]
				invoke fc.mix

				r0 = 0
				break
			end
		end
		ret
	end

// ---- Part 3B: SIMD mix_chan_gains_f32 Guard-Page Bit-Exact Parity ----
// _fuzz_simd(arg0=FuzzCtx*) -> ret0=0 ok / 1 fail
align 4
_fuzz_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_ch @ abi.s1, s_frm @ abi.s2, s_dst @ abi.s3, s_ref @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_src: u64, f_g: u64, f_tot: u64, f_f: u64, f_c: u64), align 16
			s_ctx = a0

			while a0 == a0 do
				// Random channels in 1..33, frames in 1..8
				a0 = s_ctx
				a1 = 1
				a2 = 33
				invoke fc.prng_range
				s_ch = r0

				a0 = s_ctx
				a1 = 1
				a2 = 8
				invoke fc.prng_range
				s_frm = r0

				t0 = s_frm
				t0 *= s_ch
				mem64[stack + frame.f_tot] = t0

				// Place dst (out0), ref (out1), src_mono (in0), gains (in1) ALL tightly against PROT_NONE!
				a0 = s_ctx
				a0 += fc.FuzzCtx.out0_base
				a1 = t0
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				s_dst = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.out1_base
				a1 = mem64[stack + frame.f_tot]
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				s_ref = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.in0_base
				a1 = s_frm
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_src] = r0

				a0 = s_ctx
				a0 += fc.FuzzCtx.in1_base
				a1 = s_ch
				a1 <<= 2
				a2 = 4
				invoke fc.guard_place_aligned
				mem64[stack + frame.f_g] = r0

				// Fill initial dst & ref with finite floats in [-1.0, 1.0]
				t0 = 0
				mem64[stack + frame.f_f] = t0
				while a0 == a0 do
					t0 = mem64[stack + frame.f_f]
					t1 = mem64[stack + frame.f_tot]
					if t0 >=u t1 then
						break
					end
					a0 = s_ctx
					a1 = 2
					invoke _gen_f32
					t0 = mem64[stack + frame.f_f]
					mem32[s_dst + t0 * 4] = r0:32
					mem32[s_ref + t0 * 4] = r0:32
					t0 += 1
					mem64[stack + frame.f_f] = t0
				end

				// Fill src_mono
				t0 = 0
				mem64[stack + frame.f_f] = t0
				while a0 == a0 do
					t0 = mem64[stack + frame.f_f]
					if t0 >=u s_frm then
						break
					end
					a0 = s_ctx
					a1 = 2
					invoke _gen_f32
					t0 = mem64[stack + frame.f_f]
					t1 = mem64[stack + frame.f_src]
					mem32[t1 + t0 * 4] = r0:32
					t0 += 1
					mem64[stack + frame.f_f] = t0
				end

				// Fill gains
				t0 = 0
				mem64[stack + frame.f_c] = t0
				while a0 == a0 do
					t0 = mem64[stack + frame.f_c]
					if t0 >=u s_ch then
						break
					end
					a0 = s_ctx
					a1 = 2
					invoke _gen_f32
					t0 = mem64[stack + frame.f_c]
					t1 = mem64[stack + frame.f_g]
					mem32[t1 + t0 * 4] = r0:32
					t0 += 1
					mem64[stack + frame.f_c] = t0
				end

				// Compute scalar reference on s_ref
				t0 = 0
				mem64[stack + frame.f_f] = t0
				while a0 == a0 do
					t0 = mem64[stack + frame.f_f]
					if t0 >=u s_frm then
						break
					end
					t1 = 0
					mem64[stack + frame.f_c] = t1
					while a0 == a0 do
						t1 = mem64[stack + frame.f_c]
						if t1 >=u s_ch then
							break
						end
						// idx = f * ch + c
						t0 = mem64[stack + frame.f_f]
						a0 = t0
						a0 *= s_ch
						a0 += t1
						a0 = mem32[s_ref + a0 * 4]
						a1 = mem64[stack + frame.f_g]
						a1 = mem32[a1 + t1 * 4]
						a2 = mem64[stack + frame.f_src]
						a2 = mem32[a2 + t0 * 4]
						invoke _f32_mul_add
						t0 = mem64[stack + frame.f_f]
						t1 = mem64[stack + frame.f_c]
						a1 = t0
						a1 *= s_ch
						a1 += t1
						mem32[s_ref + a1 * 4] = r0:32
						t1 += 1
						mem64[stack + frame.f_c] = t1
					end
					t0 = mem64[stack + frame.f_f]
					t0 += 1
					mem64[stack + frame.f_f] = t0
				end

				// Call asimd.mix_chan_gains_f32(dst, src_mono, gains, (ch << 32) | frames) via ABI canary
				t1 = mem64[s_ctx + fc.FuzzCtx.frame_base]
				mem64[t1 + fc.AbiFrame.in_x0] = s_dst
				t0 = mem64[stack + frame.f_src]
				mem64[t1 + fc.AbiFrame.in_x1] = t0
				t0 = mem64[stack + frame.f_g]
				mem64[t1 + fc.AbiFrame.in_x2] = t0
				t0 = s_ch
				t0 <<= 32
				t0 |= s_frm
				mem64[t1 + fc.AbiFrame.in_x3] = t0
				a0 = s_ctx
				addr.near @a1, asimd.mix_chan_gains_f32
				invoke fc.call_target
				if r0 ~= 0 then
					break
				end

				// Assert bit-exact parity
				a0 = s_dst
				a1 = s_ref
				a2 = mem64[stack + frame.f_tot]
				a2 <<= 2
				invoke mem.eq
				if r0 == 0 then
					a0 = s_ctx
					addr.near @a1, err_simd_par
					a2 = s_ch
					a3 = s_frm
					invoke fc.set_fail
					break
				end

				// Mix first and last samples into hash
				a0 = s_ctx
				a1 = mem32[s_dst + 0]
				invoke fc.mix
				t0 = mem64[stack + frame.f_tot]
				t0 -= 1
				a0 = s_ctx
				a1 = mem32[s_dst + t0 * 4]
				invoke fc.mix

				r0 = 0
				break
			end
		end
		ret
	end

// ---- Target Entry Point ----
// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let s_ctx @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_ctx = a0
			while a0 == a0 do
				a0 = s_ctx
				invoke _fuzz_spatial
				if r0 ~= 0 then
					break
				end

				a0 = s_ctx
				invoke _fuzz_iir_foa
				if r0 ~= 0 then
					break
				end

				a0 = s_ctx
				invoke _fuzz_mixer
				if r0 ~= 0 then
					break
				end

				a0 = s_ctx
				invoke _fuzz_simd
				if r0 ~= 0 then
					break
				end

				t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
				t0 += 1
				mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
				r0 = 0
				break
			end
		end
		ret
	end

end
