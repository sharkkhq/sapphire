// std/audio/resample.asm — Layer 1: Freestanding Streaming Audio Resampler
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/math/f64_bits.asm (0 bytes on import, zero OS imports).
// Regions: text (align=16; callers emitting resample.text must also emit fb.text)
// ABI:
//   All public and internal routines take <= 4 GP arguments (abi.arg0..arg3).
//   Float arguments are passed as IEEE-754 f32 bit patterns in GP registers.
//   Only volatile scalar FP registers (xmm0..xmm5 / s0..s5, d0..d5) are used.
//   Pin-safe: never touches abi.s5, r15, x28, or x18.

module_version 1, 0, 0

import "types.asm" as at
import "std/math/f64_bits.asm" as fb

// ---- IEEE-754 & Resampler Constants ----
_F32_ONE      = 0x3F800000
_F32_INF_BITS = 0x7F800000
_F32_SIGN_BIT = 0x80000000

_F64_0P16     = 0x3FC47AE147AE147B
_F64_0P34     = 0x3FD5C28F5C28F5C3
_F64_0P95     = 0x3FEE666666666666
_F64_THREE    = 0x4008000000000000
_F64_FOUR     = 0x4010000000000000
_F64_FIVE     = 0x4014000000000000
_F64_256      = 0x4070000000000000
_F64_2P32     = 0x41F0000000000000
_F64_INV_2P32 = 0x3DF0000000000000
_F64_EPS      = 0x3E7AD7F29ABCAF48

_WEIGHT_TILE  = 64
_MAX_TAPS_U32 = 0x7FFFFFFE

// Sinc + Blackman 2-step Chebyshev recurrence state (9 u64s = 72 bytes)
_SS_X         = 0
_SS_THETA     = 8
_SS_DTHETA    = 16
_SS_TWO_CD    = 24
_SS_S_CURR    = 32
_SS_S_NEXT    = 40
_SS_TWO_CA    = 48
_SS_C_CURR    = 56
_SS_C_NEXT    = 64

// ---- Public Contracts ----

// hydro: function query_history_floats(channels: u32, quality: u32, taps: u32): usize
contract query_history_floats
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function init(rs: *at.Resampler, src_rate: u32, dst_rate: u32, channels: u32): i32
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 208
	stack_net 0
end

// hydro: function configure(rs: *at.Resampler, history: *f32, history_cap: usize, quality_and_taps: u64): i32
contract configure
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function set_ratio(rs: *at.Resampler, src_rate: u32, dst_rate: u32): i32
contract set_ratio
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

// hydro: function set_ratio_f32(rs: *at.Resampler, ratio_bits: u32): i32
contract set_ratio_f32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 80
	stack_net 0
end

// hydro: function process_f32(rs: *at.Resampler, io: *at.ResampleIO): i32
contract process_f32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 1024
	stack_net 0
end

// hydro: function reset(rs: *at.Resampler)
contract reset
	inputs    abi.arg0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function latency_frames(rs: *const at.Resampler): u32
contract latency_frames
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ---- Internal Helper Contracts ----

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _effective_taps
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _compute_cutoff_ratio
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

contract _sinc_state_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

contract _sinc_state_next
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end

contract _shift_history_frame
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- Internal Helpers ----

// _udiv64(num: u64, den: u64) -> quot: u64 (den must be non-zero)
align 16
_udiv64:
	do
		let num @ abi.arg0, den @ abi.arg1, r @ abi.ret0, t0 @ abi.t0
		if_arch aarch64
			udiv @r, @num, @den
		elseif_arch x86_64
			mov @t0, @den
			mov rax, @num
			xor rdx, rdx
			div @t0
		end
		ret
	end

// _effective_taps(quality: u32, taps: u32) -> u64 (0 if invalid)
align 16
_effective_taps:
	do
		let q @ abi.arg0, taps @ abi.arg1, r @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0:32 = q:32
		match t0
			when at.ResampleQuality.FAST then
				r = 2
			when at.ResampleQuality.MEDIUM then
				r = 4
			when at.ResampleQuality.HIGH then
				t1:32 = taps:32
				if t1 == 0 then
					r = 16
				else
					movi @t0, _MAX_TAPS_U32
					if t1 >u t0 then
						r = 0
					else
						if t1 <u 8 then
							t1 = 8
						end
						t1 += 1
						t1 >>= 1
						t1 <<= 1
						r := t1
					end
				end
			else
				r = 0
		end
		ret
	end

// _compute_cutoff_ratio(src_rate: u32, dst_rate: u32) -> cutoff_f32: u32
align 16
_compute_cutoff_ratio:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let sv_src @ abi.s0, sv_dst @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_src:32 = a0:32
			sv_dst:32 = a1:32
			if sv_dst >=u sv_src then
				movi @r0, _F32_ONE
			else
				a0 = sv_dst
				invoke fb.from_u64
				sv_dst = r0
				a0 = sv_src
				invoke fb.from_u64
				a1 = r0
				a0 = sv_dst
				invoke fb.div
				a0 := r0
				movi @a1, _F64_0P95
				invoke fb.mul
				a0 := r0
				invoke fb.to_f32
			end
		end
		ret
	end

// _sinc_state_init(st: *u64, taps: u64, frac_f64: u64, cutoff_f64: u64)
// Initializes the O(1)-trig Chebyshev 2-step recurrence for Blackman-windowed sinc weights
// starting at tap index k0 = mem64[st + _SS_X]:
//   x_k    = k - (taps/2 - 1) - frac,  theta_k = pi * cutoff * x_k
//   ang1_k = 2 * pi * (k + (1 - frac)) / taps
align 16
_sinc_state_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_st @ abi.s0, sv_taps @ abi.s1, sv_frac @ abi.s2, sv_cut @ abi.s3, sv_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dtheta: u64, theta0: u64, dang1: u64, ang1_0: u64, k0: u64), align 16
			sv_st = a0
			sv_taps = a1
			sv_frac = a2
			sv_cut = a3
			t0 = mem64[sv_st + _SS_X]
			mem64[stack + frame.k0] = t0

			// x_k0 = f64(i64(k0) - i64(taps/2 - 1)) - frac
			t0 = sv_taps
			t0 >>= 1
			t0 -= 1
			a0 = mem64[stack + frame.k0]
			a0 -= t0
			invoke fb.from_i64
			a0 := r0
			a1 = sv_frac
			invoke fb.sub
			mem64[sv_st + _SS_X] = r0
			sv_tmp = r0

			// d_theta = pi * cutoff
			movi @a0, fb.PI
			a1 = sv_cut
			invoke fb.mul
			mem64[sv_st + _SS_DTHETA] = r0
			mem64[stack + frame.dtheta] = r0

			// theta_k0 = d_theta * x_k0
			a0 := r0
			a1 = sv_tmp
			invoke fb.mul
			mem64[sv_st + _SS_THETA] = r0
			mem64[stack + frame.theta0] = r0

			// two_cd = 2.0 * cos(d_theta)
			a0 = mem64[stack + frame.dtheta]
			invoke fb.cos
			a0 := r0
			movi @a1, fb.TWO
			invoke fb.mul
			mem64[sv_st + _SS_TWO_CD] = r0

			// s_curr = sin(theta_k0), s_next = sin(theta_k0 + d_theta)
			a0 = mem64[stack + frame.theta0]
			invoke fb.sin
			mem64[sv_st + _SS_S_CURR] = r0
			a0 = mem64[stack + frame.theta0]
			a1 = mem64[stack + frame.dtheta]
			invoke fb.add
			a0 := r0
			invoke fb.sin
			mem64[sv_st + _SS_S_NEXT] = r0

			// d_ang1 = 2 * pi / f64(taps)
			a0 = sv_taps
			invoke fb.from_u64
			a1 := r0
			movi @a0, fb.TAU
			invoke fb.div
			mem64[stack + frame.dang1] = r0

			// ang1_k0 = d_ang1 * (f64(k0) + (1.0 - frac))
			movi @a0, fb.ONE
			a1 = sv_frac
			invoke fb.sub
			sv_tmp = r0
			a0 = mem64[stack + frame.k0]
			invoke fb.from_u64
			a0 := r0
			a1 = sv_tmp
			invoke fb.add
			a0 := r0
			a1 = mem64[stack + frame.dang1]
			invoke fb.mul
			mem64[stack + frame.ang1_0] = r0

			// two_ca = 2.0 * cos(d_ang1)
			a0 = mem64[stack + frame.dang1]
			invoke fb.cos
			a0 := r0
			movi @a1, fb.TWO
			invoke fb.mul
			mem64[sv_st + _SS_TWO_CA] = r0

			// c_curr = cos(ang1_k0), c_next = cos(ang1_k0 + d_ang1)
			a0 = mem64[stack + frame.ang1_0]
			invoke fb.cos
			mem64[sv_st + _SS_C_CURR] = r0
			a0 = mem64[stack + frame.ang1_0]
			a1 = mem64[stack + frame.dang1]
			invoke fb.add
			a0 := r0
			invoke fb.cos
			mem64[sv_st + _SS_C_NEXT] = r0
		end
		ret
	end

// _sinc_state_next(st: *u64) -> weight_f64: u64
// Evaluates sinc(theta_k) * Blackman(ang1_k) and advances the 2-step Chebyshev recurrence.
align 16
_sinc_state_next:
	do
		let st @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		// 1. sinc_val = (|x| < 1e-7) ? 1.0 : s_curr / theta -> d0 / xmm0
		t0 = mem64[st + _SS_X]
		t0 <<= 1
		t0 >>= 1
		movi @t1, _F64_EPS
		if t0 <u t1 then
			movi @t0, fb.ONE
			if_arch aarch64
				fmov d0, @t0
			elseif_arch x86_64
				movq xmm0, @t0
			end
		else
			if_arch aarch64
				ldr d0, [@st, #_SS_S_CURR]
				ldr d1, [@st, #_SS_THETA]
				fdiv d0, d0, d1
			elseif_arch x86_64
				movsd xmm0, qword [@st + _SS_S_CURR]
				divsd xmm0, qword [@st + _SS_THETA]
			end
		end

		// 2. Blackman(ang1) = 0.42 - 0.5*c + 0.08*(2*c^2 - 1) = 0.34 - 0.5*c + 0.16*c^2
		movi @t0, _F64_0P16
		movi @t1, fb.HALF
		if_arch aarch64
			ldr d1, [@st, #_SS_C_CURR]
			fmul d2, d1, d1
			fmov d3, @t0
			fmul d2, d2, d3
			fmov d3, @t1
			fmul d1, d1, d3
			movi @t0, _F64_0P34
			fmov d3, @t0
			fsub d3, d3, d1
			fadd d3, d3, d2
			fmul d0, d0, d3
		elseif_arch x86_64
			movsd xmm1, qword [@st + _SS_C_CURR]
			movsd xmm2, xmm1
			mulsd xmm2, xmm2
			movq xmm3, @t0
			mulsd xmm2, xmm3
			movq xmm3, @t1
			mulsd xmm1, xmm3
			movi @t0, _F64_0P34
			movq xmm3, @t0
			subsd xmm3, xmm1
			addsd xmm3, xmm2
			mulsd xmm0, xmm3
		end

		// 3. Advance x, theta, sin recurrence, and cos recurrence (preserve weight in d0/xmm0)
		movi @t0, fb.ONE
		if_arch aarch64
			ldr d1, [@st, #_SS_X]
			fmov d2, @t0
			fadd d1, d1, d2
			str d1, [@st, #_SS_X]

			ldr d1, [@st, #_SS_THETA]
			ldr d2, [@st, #_SS_DTHETA]
			fadd d1, d1, d2
			str d1, [@st, #_SS_THETA]

			ldr d1, [@st, #_SS_TWO_CD]
			ldr d2, [@st, #_SS_S_NEXT]
			ldr d3, [@st, #_SS_S_CURR]
			fmul d1, d1, d2
			fsub d1, d1, d3
			str d2, [@st, #_SS_S_CURR]
			str d1, [@st, #_SS_S_NEXT]

			ldr d1, [@st, #_SS_TWO_CA]
			ldr d2, [@st, #_SS_C_NEXT]
			ldr d3, [@st, #_SS_C_CURR]
			fmul d1, d1, d2
			fsub d1, d1, d3
			str d2, [@st, #_SS_C_CURR]
			str d1, [@st, #_SS_C_NEXT]

			fmov @r0, d0
		elseif_arch x86_64
			movsd xmm1, qword [@st + _SS_X]
			movq xmm2, @t0
			addsd xmm1, xmm2
			movsd qword [@st + _SS_X], xmm1

			movsd xmm1, qword [@st + _SS_THETA]
			addsd xmm1, qword [@st + _SS_DTHETA]
			movsd qword [@st + _SS_THETA], xmm1

			movsd xmm1, qword [@st + _SS_TWO_CD]
			movsd xmm2, qword [@st + _SS_S_NEXT]
			mulsd xmm1, xmm2
			subsd xmm1, qword [@st + _SS_S_CURR]
			movsd qword [@st + _SS_S_CURR], xmm2
			movsd qword [@st + _SS_S_NEXT], xmm1

			movsd xmm1, qword [@st + _SS_TWO_CA]
			movsd xmm2, qword [@st + _SS_C_NEXT]
			mulsd xmm1, xmm2
			subsd xmm1, qword [@st + _SS_C_CURR]
			movsd qword [@st + _SS_C_CURR], xmm2
			movsd qword [@st + _SS_C_NEXT], xmm1

			movq @r0, xmm0
		end
		ret
	end

// _shift_history_frame(rs: *at.Resampler, src_frame: *const f32)
// Shifts history left by 1 frame and appends src_frame at the newest slot.
align 16
_shift_history_frame:
	do
		let rs @ abi.arg0, src_f @ abi.arg1
		let dst_p @ abi.arg2, src_p @ abi.arg3
		let cnt @ abi.t0, tmp @ abi.t1

		dst_p = mem64[rs + at.Resampler.history]
		tmp = mem32[rs + at.Resampler.channels]
		cnt = mem32[rs + at.Resampler.taps]
		cnt -= 1
		cnt *= tmp

		// src_p = hist + channels * 4
		src_p = tmp
		src_p <<= 2
		src_p += dst_p

		// Shift (taps - 1) * channels floats left by 1 frame
		while cnt ~= 0 do
			rs = mem32[src_p]
			mem32[dst_p] = rs:32
			src_p += 4
			dst_p += 4
			cnt -= 1
		end

		// Append new frame (channels floats) at dst_p
		while tmp ~= 0 do
			rs = mem32[src_f]
			mem32[dst_p] = rs:32
			src_f += 4
			dst_p += 4
			tmp -= 1
		end
		ret
	end

// ---- 1. query_history_floats ----

align 16
query_history_floats:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_ch @ abi.s0

		frame save abi.lr, abi.s0, align 16
			sv_ch:32 = a0:32
			if sv_ch == 0 then
				r0 = 0
			else
				a0 = a1
				a1 = a2
				invoke _effective_taps
				r0 *= sv_ch
			end
		end
		ret
	end

// ---- 2. init ----

align 16
init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_rs @ abi.s0, sv_sr @ abi.s1, sv_dr @ abi.s2, sv_ch @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_rs = a0
			sv_sr:32 = a1:32
			sv_dr:32 = a2:32
			sv_ch:32 = a3:32

			if sv_rs == 0 then
				r0 = at.Status.INVALID
			elseif sv_sr == 0 then
				r0 = at.Status.INVALID
			elseif sv_dr == 0 then
				r0 = at.Status.INVALID
			elseif sv_ch == 0 then
				r0 = at.Status.INVALID
			else
				t0 = 0
				mem64[sv_rs + at.Resampler.history] = t0
				mem64[sv_rs + at.Resampler.history_cap] = t0
				mem64[sv_rs + at.Resampler.phase_q32] = t0
				mem32[sv_rs + at.Resampler.channels] = sv_ch:32
				mem32[sv_rs + at.Resampler.quality] = t0:32
				mem32[sv_rs + at.Resampler.hist_len] = t0:32
				mem32[sv_rs + at.Resampler._pad] = t0:32
				t0 = 2
				mem32[sv_rs + at.Resampler.taps] = t0:32

				a0 = sv_rs
				a1 = sv_sr
				a2 = sv_dr
				invoke set_ratio
			end
		end
		ret
	end

// ---- 3. configure ----

align 16
configure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_rs @ abi.s0, sv_hist @ abi.s1, sv_cap @ abi.s2, sv_q @ abi.s3, sv_ch @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_rs = a0
			sv_hist = a1
			sv_cap = a2
			sv_q:32 = a3:32
			t1 = a3
			t1 >>= 32

			if sv_rs == 0 then
				r0 = at.Status.INVALID
			elseif sv_hist == 0 then
				r0 = at.Status.INVALID
			else
				sv_ch = mem32[sv_rs + at.Resampler.channels]
				if sv_ch == 0 then
					r0 = at.Status.INVALID
				else
					a0 = sv_q
					a1 = t1
					invoke _effective_taps
					if r0 == 0 then
						r0 = at.Status.INVALID
					else
						t0 = r0
						t0 *= sv_ch
						if sv_cap <u t0 then
							r0 = at.Status.BUFFER
						else
							mem64[sv_rs + at.Resampler.history] = sv_hist
							mem64[sv_rs + at.Resampler.history_cap] = sv_cap
							mem32[sv_rs + at.Resampler.quality] = sv_q:32
							mem32[sv_rs + at.Resampler.taps] = r0:32
							t1 = 0
							mem64[sv_rs + at.Resampler.phase_q32] = t1
							if r0 >=u 2 then
								a0 := r0
								a0 >>= 1
								a0 -= 1
							else
								a0 = 0
							end
							mem32[sv_rs + at.Resampler.hist_len] = a0:32

							// Zero history[0..taps*channels)
							a0 = sv_hist
							while t0 ~= 0 do
								mem32[a0] = t1:32
								a0 += 4
								t0 -= 1
							end
							r0 = at.Status.OK
						end
					end
				end
			end
		end
		ret
	end

// ---- 4. set_ratio ----

align 16
set_ratio:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let sv_rs @ abi.s0, sv_sr @ abi.s1, sv_dr @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_rs = a0
			sv_sr:32 = a1:32
			sv_dr:32 = a2:32

			if sv_rs == 0 then
				r0 = at.Status.INVALID
			elseif sv_sr == 0 then
				r0 = at.Status.INVALID
			elseif sv_dr == 0 then
				r0 = at.Status.INVALID
			else
				mem32[sv_rs + at.Resampler.src_rate] = sv_sr:32
				mem32[sv_rs + at.Resampler.dst_rate] = sv_dr:32

				a0 = sv_sr
				a0 <<= 32
				a1 = sv_dr
				a1 >>= 1
				a0 += a1
				a1 = sv_dr
				invoke _udiv64
				if r0 == 0 then
					r0 = 1
				end
				mem64[sv_rs + at.Resampler.step_q32] = r0

				a0 = sv_sr
				a1 = sv_dr
				invoke _compute_cutoff_ratio
				mem32[sv_rs + at.Resampler.cutoff_f32] = r0:32
				r0 = at.Status.OK
			end
		end
		ret
	end

// ---- 5. set_ratio_f32 ----

align 16
set_ratio_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_rs @ abi.s0, sv_ratio @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_rs = a0
			t0:32 = a1:32

			if sv_rs == 0 then
				r0 = at.Status.INVALID
			elseif t0 == 0 then
				r0 = at.Status.INVALID
			else
				movi @t1, _F32_SIGN_BIT
				t1 &= t0
				if t1 ~= 0 then
					r0 = at.Status.INVALID
				else
					movi @t1, _F32_INF_BITS
					if t0 >=u t1 then
						r0 = at.Status.INVALID
					else
						a0 = t0
						invoke fb.from_f32
						sv_ratio = r0

						// Reject ratio > 256.0
						a0 = sv_ratio
						movi @a1, _F64_256
						invoke fb.cmp_gt
						if r0 ~= 0 then
							r0 = at.Status.INVALID
						else
							// step_q32 = u64(ratio * 2^32)
							a0 = sv_ratio
							movi @a1, _F64_2P32
							invoke fb.mul
							a0 := r0
							invoke fb.to_u64
							if r0 == 0 then
								r0 = 1
							end
							mem64[sv_rs + at.Resampler.step_q32] = r0

							// cutoff_f32 = min(1.0, 0.95 / ratio)
							movi @a0, _F64_0P95
							a1 = sv_ratio
							invoke fb.div
							sv_ratio = r0
							a0 = sv_ratio
							movi @a1, fb.ONE
							invoke fb.cmp_gt
							if r0 ~= 0 then
								movi @r0, _F32_ONE
							else
								a0 = sv_ratio
								invoke fb.to_f32
							end
							mem32[sv_rs + at.Resampler.cutoff_f32] = r0:32
							r0 = at.Status.OK
						end
					end
				end
			end
		end
		ret
	end

// ---- 6. process_f32 ----

align 16
process_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_rs @ abi.s0, sv_io @ abi.s1, sv_phase @ abi.s2, sv_cons @ abi.s3, sv_writ @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(weights: u64[64], sinc_st: u64[9], src_ptr: u64, dst_ptr: u64, src_frames: u64, dst_cap: u64, hist_ptr: u64, channels: u64, frame_bytes: u64, quality: u64, taps: u64, hist_len: u64, step_q32: u64, cutoff_f64: u64, frac_f64: u64, w_sum: u64, k_idx: u64, k_end: u64, tmp0: u64, tmp1: u64), align 16
			sv_rs = a0
			sv_io = a1

			if sv_rs == 0 then
				r0 = at.Status.INVALID
			elseif sv_io == 0 then
				r0 = at.Status.INVALID
			else
				t0 = 0
				mem32[sv_io + at.ResampleIO.src_consumed] = t0:32
				mem32[sv_io + at.ResampleIO.dst_written] = t0:32

				t0 = mem64[sv_rs + at.Resampler.history]
				mem64[stack + frame.hist_ptr] = t0
				t1 = mem32[sv_rs + at.Resampler.channels]
				mem64[stack + frame.channels] = t1
				a0 = mem32[sv_rs + at.Resampler.quality]
				mem64[stack + frame.quality] = a0
				a1 = mem32[sv_rs + at.Resampler.taps]
				mem64[stack + frame.taps] = a1
				a2 = mem64[sv_rs + at.Resampler.step_q32]
				mem64[stack + frame.step_q32] = a2

				// Validate resampler configuration
				if t0 == 0 then
					r0 = at.Status.INVALID
				elseif t1 == 0 then
					r0 = at.Status.INVALID
				elseif a2 == 0 then
					r0 = at.Status.INVALID
				elseif a0 >u at.ResampleQuality.HIGH then
					r0 = at.Status.INVALID
				else
					// Verify taps match quality invariants & history_cap
					a3 = 1
					if a0 == at.ResampleQuality.FAST then
						if a1 ~= 2 then
							a3 = 0
						end
					elseif a0 == at.ResampleQuality.MEDIUM then
						if a1 ~= 4 then
							a3 = 0
						end
					else
						if a1 <u 8 then
							a3 = 0
						else
							t0 = a1
							t0 &= 1
							if t0 ~= 0 then
								a3 = 0
							end
						end
					end

					if a3 == 0 then
						r0 = at.Status.INVALID
					else
						t0 = a1
						t0 *= t1
						a2 = mem64[sv_rs + at.Resampler.history_cap]
						if a2 <u t0 then
							r0 = at.Status.BUFFER
						else
							// Load IO fields and validate buffer pointers
							t0 = mem64[sv_io + at.ResampleIO.src]
							mem64[stack + frame.src_ptr] = t0
							t1 = mem64[sv_io + at.ResampleIO.dst]
							mem64[stack + frame.dst_ptr] = t1
							a0 = mem32[sv_io + at.ResampleIO.src_frames]
							mem64[stack + frame.src_frames] = a0
							a1 = mem32[sv_io + at.ResampleIO.dst_cap]
							mem64[stack + frame.dst_cap] = a1

							a3 = 1
							if a0 ~= 0 then
								if t0 == 0 then
									a3 = 0
								end
							end
							if a1 ~= 0 then
								if t1 == 0 then
									a3 = 0
								end
							end

							if a3 == 0 then
								r0 = at.Status.INVALID
							elseif a1 == 0 then
								r0 = at.Status.OK
							else
								// Setup derived constants
								t0 = mem64[stack + frame.channels]
								t0 <<= 2
								mem64[stack + frame.frame_bytes] = t0

								sv_phase = mem64[sv_rs + at.Resampler.phase_q32]
								t0 = mem32[sv_rs + at.Resampler.hist_len]
								mem64[stack + frame.hist_len] = t0
								sv_cons = 0
								sv_writ = 0

								// Pre-convert cutoff_f32 -> f64
								a0 = mem32[sv_rs + at.Resampler.cutoff_f32]
								invoke fb.from_f32
								mem64[stack + frame.cutoff_f64] = r0

								// Phase 1: Prime history until hist_len == taps
								t0 = mem64[stack + frame.hist_len]
								t1 = mem64[stack + frame.taps]
								while t0 <u t1 do
									a0 = mem64[stack + frame.src_frames]
									if sv_cons >=u a0 then
										break
									end
									// dst_slot = hist_ptr + hist_len * frame_bytes
									a1 = mem64[stack + frame.frame_bytes]
									a2 = t0
									a2 *= a1
									a0 = mem64[stack + frame.hist_ptr]
									a2 += a0
									// src_slot = src_ptr + sv_cons * frame_bytes
									a3 = sv_cons
									a3 *= a1
									a0 = mem64[stack + frame.src_ptr]
									a3 += a0
									a0 = mem64[stack + frame.channels]
									while a0 ~= 0 do
										a1 = mem32[a3]
										mem32[a2] = a1:32
										a3 += 4
										a2 += 4
										a0 -= 1
									end
									t0 += 1
									sv_cons += 1
								end
								mem64[stack + frame.hist_len] = t0

								// Phase 2: Streaming resampling loop
								if t0 >=u t1 then
									a0 = mem64[stack + frame.dst_cap]
									while sv_writ <u a0 do
										// Drain integer part of phase_q32 by shifting in input frames
										t0 = sv_phase
										t0 >>= 32
										while t0 ~= 0 do
											a0 = mem64[stack + frame.src_frames]
											if sv_cons >=u a0 then
												break
											end
											mem64[stack + frame.tmp0] = t0
											a0 = sv_rs
											a1 = mem64[stack + frame.frame_bytes]
											a1 *= sv_cons
											a2 = mem64[stack + frame.src_ptr]
											a1 += a2
											invoke _shift_history_frame
											sv_cons += 1
											a2 = 1
											a2 <<= 32
											sv_phase -= a2
											t0 = mem64[stack + frame.tmp0]
											t0 -= 1
										end
										if t0 ~= 0 then
											break
										end

										// frac_f64 = f64(u32(phase_q32)) * 2^-32
										a0:32 = sv_phase:32
										invoke fb.from_u64
										a0 := r0
										movi @a1, _F64_INV_2P32
										invoke fb.mul
										mem64[stack + frame.frac_f64] = r0

										// Compute output frame weights & dot product based on quality
										t0 = mem64[stack + frame.quality]
										if t0 == at.ResampleQuality.FAST then
											// w0 = 1.0 - frac, w1 = frac
											movi @a0, fb.ONE
											a1 = mem64[stack + frame.frac_f64]
											invoke fb.sub
											addr_stack @a2, frame.weights
											mem64[a2] = r0
											t1 = mem64[stack + frame.frac_f64]
											mem64[a2 + 8] = t1
											t0 = 1
										elseif t0 == at.ResampleQuality.MEDIUM then
											// 4-point Catmull-Rom basis weights:
											//   w0 = 0.5 * t * (-1 + t*(2 - t))
											//   w1 = 0.5 * (2 + t^2*(-5 + 3*t))
											//   w2 = 0.5 * t * (1 + t*(4 - 3*t))
											//   w3 = 0.5 * t^2 * (t - 1)
											// Compute t^2 -> tmp0
											a0 = mem64[stack + frame.frac_f64]
											a1 = a0
											invoke fb.mul
											mem64[stack + frame.tmp0] = r0

											// w0 = 0.5 * t * (-1 + t*(2 - t))
											movi @a0, fb.TWO
											a1 = mem64[stack + frame.frac_f64]
											invoke fb.sub
											a0 := r0
											a1 = mem64[stack + frame.frac_f64]
											invoke fb.mul
											a0 := r0
											movi @a1, fb.ONE
											invoke fb.sub
											a0 := r0
											a1 = mem64[stack + frame.frac_f64]
											invoke fb.mul
											a0 := r0
											movi @a1, fb.HALF
											invoke fb.mul
											addr_stack @a2, frame.weights
											mem64[a2] = r0

											// w1 = 0.5 * (2 + t^2 * (3*t - 5))
											a0 = mem64[stack + frame.frac_f64]
											movi @a1, _F64_THREE
											invoke fb.mul
											a0 := r0
											movi @a1, _F64_FIVE
											invoke fb.sub
											a0 := r0
											a1 = mem64[stack + frame.tmp0]
											invoke fb.mul
											a0 := r0
											movi @a1, fb.TWO
											invoke fb.add
											a0 := r0
											movi @a1, fb.HALF
											invoke fb.mul
											addr_stack @a2, frame.weights
											mem64[a2 + 8] = r0

											// w2 = 0.5 * t * (1 + t*(4 - 3*t))
											a0 = mem64[stack + frame.frac_f64]
											movi @a1, _F64_THREE
											invoke fb.mul
											a1 = r0
											movi @a0, _F64_FOUR
											invoke fb.sub
											a0 := r0
											a1 = mem64[stack + frame.frac_f64]
											invoke fb.mul
											a0 := r0
											movi @a1, fb.ONE
											invoke fb.add
											a0 := r0
											a1 = mem64[stack + frame.frac_f64]
											invoke fb.mul
											a0 := r0
											movi @a1, fb.HALF
											invoke fb.mul
											addr_stack @a2, frame.weights
											mem64[a2 + 16] = r0

											// w3 = 0.5 * t^2 * (t - 1)
											a0 = mem64[stack + frame.frac_f64]
											movi @a1, fb.ONE
											invoke fb.sub
											a0 := r0
											a1 = mem64[stack + frame.tmp0]
											invoke fb.mul
											a0 := r0
											movi @a1, fb.HALF
											invoke fb.mul
											addr_stack @a2, frame.weights
											mem64[a2 + 24] = r0
											t0 = 1
										else
											// HIGH: Blackman-windowed sinc FIR (O(1) trig via Chebyshev recurrence,
											// reseeded cleanly at each 64-tap tile to eliminate recurrence drift)
											t1 = mem64[stack + frame.taps]
											if t1 <=u _WEIGHT_TILE then
												// Fast single-pass path (taps <= 64): compute & normalize into frame.weights
												addr_stack @a0, frame.sinc_st
												t0 = 0
												mem64[a0 + _SS_X] = t0
												a1 = t1
												a2 = mem64[stack + frame.frac_f64]
												a3 = mem64[stack + frame.cutoff_f64]
												invoke _sinc_state_init

												t0 = 0
												mem64[stack + frame.w_sum] = t0
												mem64[stack + frame.k_idx] = t0
												t1 = mem64[stack + frame.taps]
												while t0 <u t1 do
													addr_stack @a0, frame.sinc_st
													invoke _sinc_state_next
													t0 = mem64[stack + frame.k_idx]
													addr_stack @a2, frame.weights
													a3 = t0
													a3 <<= 3
													a2 += a3
													mem64[a2] = r0
													a0 := r0
													a1 = mem64[stack + frame.w_sum]
													invoke fb.add
													mem64[stack + frame.w_sum] = r0
													t0 = mem64[stack + frame.k_idx]
													t0 += 1
													mem64[stack + frame.k_idx] = t0
													t1 = mem64[stack + frame.taps]
												end

												// Normalize weights by w_sum
												t0 = mem64[stack + frame.w_sum]
												if t0 == 0 then
													movi @t0, fb.ONE
													mem64[stack + frame.w_sum] = t0
												end
												t0 = 0
												mem64[stack + frame.k_idx] = t0
												t1 = mem64[stack + frame.taps]
												while t0 <u t1 do
													addr_stack @a2, frame.weights
													a3 = t0
													a3 <<= 3
													a2 += a3
													a0 = mem64[a2]
													a1 = mem64[stack + frame.w_sum]
													invoke fb.div
													t0 = mem64[stack + frame.k_idx]
													addr_stack @a2, frame.weights
													a3 = t0
													a3 <<= 3
													a2 += a3
													mem64[a2] = r0
													t0 += 1
													mem64[stack + frame.k_idx] = t0
													t1 = mem64[stack + frame.taps]
												end
												t0 = 1
											else
												// Uncapped tiled path (taps > 64):
												// Pass 1: compute total w_sum across all taps, reseeding each 64-tap tile
												t0 = 0
												mem64[stack + frame.w_sum] = t0
												mem64[stack + frame.tmp1] = t0
												t1 = mem64[stack + frame.taps]
												while t0 <u t1 do
													t1 -= t0
													if t1 >u _WEIGHT_TILE then
														t1 = _WEIGHT_TILE
													end
													mem64[stack + frame.k_end] = t1

													addr_stack @a0, frame.sinc_st
													mem64[a0 + _SS_X] = t0
													a1 = mem64[stack + frame.taps]
													a2 = mem64[stack + frame.frac_f64]
													a3 = mem64[stack + frame.cutoff_f64]
													invoke _sinc_state_init

													a0 = 0
													mem64[stack + frame.k_idx] = a0
													t1 = mem64[stack + frame.k_end]
													while a0 <u t1 do
														addr_stack @a0, frame.sinc_st
														invoke _sinc_state_next
														a0 := r0
														a1 = mem64[stack + frame.w_sum]
														invoke fb.add
														mem64[stack + frame.w_sum] = r0
														t0 = mem64[stack + frame.k_idx]
														t0 += 1
														mem64[stack + frame.k_idx] = t0
														a0 = t0
														t1 = mem64[stack + frame.k_end]
													end

													t0 = mem64[stack + frame.tmp1]
													t1 = mem64[stack + frame.k_end]
													t0 += t1
													mem64[stack + frame.tmp1] = t0
													t1 = mem64[stack + frame.taps]
												end
												t0 = mem64[stack + frame.w_sum]
												if t0 == 0 then
													movi @t0, fb.ONE
													mem64[stack + frame.w_sum] = t0
												end

												// Zero output frame before accumulating tiles
												a0 = mem64[stack + frame.frame_bytes]
												a0 *= sv_writ
												a2 = mem64[stack + frame.dst_ptr]
												a0 += a2
												a1 = mem64[stack + frame.channels]
												t0 = 0
												while a1 ~= 0 do
													mem32[a0] = t0:32
													a0 += 4
													a1 -= 1
												end

												// Pass 2: tile taps in chunks of 64, reseeding each tile at tile_start
												t0 = 0
												mem64[stack + frame.tmp1] = t0
												t1 = mem64[stack + frame.taps]
												while t0 <u t1 do
													t1 -= t0
													if t1 >u _WEIGHT_TILE then
														t1 = _WEIGHT_TILE
													end
													mem64[stack + frame.k_end] = t1

													addr_stack @a0, frame.sinc_st
													mem64[a0 + _SS_X] = t0
													a1 = mem64[stack + frame.taps]
													a2 = mem64[stack + frame.frac_f64]
													a3 = mem64[stack + frame.cutoff_f64]
													invoke _sinc_state_init

													// Compute normalized tile weights[0..tile_len-1]
													a0 = 0
													mem64[stack + frame.k_idx] = a0
													t1 = mem64[stack + frame.k_end]
													while a0 <u t1 do
														addr_stack @a0, frame.sinc_st
														invoke _sinc_state_next
														a0 := r0
														a1 = mem64[stack + frame.w_sum]
														invoke fb.div
														t0 = mem64[stack + frame.k_idx]
														addr_stack @a2, frame.weights
														a3 = t0
														a3 <<= 3
														a2 += a3
														mem64[a2] = r0
														t0 += 1
														mem64[stack + frame.k_idx] = t0
														a0 = t0
														t1 = mem64[stack + frame.k_end]
													end

													// Accumulate tile into dst_frame[0..channels-1]
													a0 = 0
													a1 = mem64[stack + frame.frame_bytes]
													a1 *= sv_writ
													a2 = mem64[stack + frame.dst_ptr]
													a1 += a2
													t0 = mem64[stack + frame.tmp1]
													t1 = mem64[stack + frame.frame_bytes]
													t0 *= t1
													t1 = mem64[stack + frame.hist_ptr]
													t0 += t1
													mem64[stack + frame.tmp0] = t0
													t1 = mem64[stack + frame.channels]
													while a0 <u t1 do
														t0 = mem32[a1]
														if_arch aarch64
															fmov s0, @t0:32
															fcvt d0, s0
														elseif_arch x86_64
															movd xmm0, @t0:32
															cvtss2sd xmm0, xmm0
														end
														a2 = a0
														a2 <<= 2
														t0 = mem64[stack + frame.tmp0]
														a2 += t0
														addr_stack @a3, frame.weights
														t0 = mem64[stack + frame.k_end]
														t1 = mem64[stack + frame.frame_bytes]
														while t0 ~= 0 do
															if_arch aarch64
																ldr s1, [@a2]
																fcvt d1, s1
																ldr d2, [@a3]
																fmul d1, d1, d2
																fadd d0, d0, d1
															elseif_arch x86_64
																movss xmm1, dword [@a2]
																cvtss2sd xmm1, xmm1
																movsd xmm2, qword [@a3]
																mulsd xmm1, xmm2
																addsd xmm0, xmm1
															end
															a2 += t1
															a3 += 8
															t0 -= 1
														end
														if_arch aarch64
															fcvt s0, d0
															fmov @t0:32, s0
														elseif_arch x86_64
															cvtsd2ss xmm0, xmm0
															movd @t0:32, xmm0
														end
														mem32[a1] = t0:32
														a1 += 4
														a0 += 1
														t1 = mem64[stack + frame.channels]
													end

													t0 = mem64[stack + frame.tmp1]
													t1 = mem64[stack + frame.k_end]
													t0 += t1
													mem64[stack + frame.tmp1] = t0
													t1 = mem64[stack + frame.taps]
												end
												t0 = 0
											end
										end

										// Shared single-pass f64 dot product for FAST, MEDIUM, and HIGH (taps <= 64)
										if t0 ~= 0 then
											a0 = 0
											a1 = mem64[stack + frame.frame_bytes]
											a1 *= sv_writ
											a2 = mem64[stack + frame.dst_ptr]
											a1 += a2
											t1 = mem64[stack + frame.channels]
											while a0 <u t1 do
												if_arch aarch64
													fmov d0, xzr
												elseif_arch x86_64
													xorpd xmm0, xmm0
												end
												a2 = a0
												a2 <<= 2
												t0 = mem64[stack + frame.hist_ptr]
												a2 += t0
												addr_stack @a3, frame.weights
												t0 = mem64[stack + frame.taps]
												t1 = mem64[stack + frame.frame_bytes]
												while t0 ~= 0 do
													if_arch aarch64
														ldr s1, [@a2]
														fcvt d1, s1
														ldr d2, [@a3]
														fmul d1, d1, d2
														fadd d0, d0, d1
													elseif_arch x86_64
														movss xmm1, dword [@a2]
														cvtss2sd xmm1, xmm1
														movsd xmm2, qword [@a3]
														mulsd xmm1, xmm2
														addsd xmm0, xmm1
													end
													a2 += t1
													a3 += 8
													t0 -= 1
												end
												if_arch aarch64
													fcvt s0, d0
													fmov @t0:32, s0
												elseif_arch x86_64
													cvtsd2ss xmm0, xmm0
													movd @t0:32, xmm0
												end
												mem32[a1] = t0:32
												a1 += 4
												a0 += 1
												t1 = mem64[stack + frame.channels]
											end
										end

										sv_writ += 1
										t0 = mem64[stack + frame.step_q32]
										sv_phase += t0
										a0 = mem64[stack + frame.dst_cap]
									end
								end

								// Commit updated resampler & IO state
								mem64[sv_rs + at.Resampler.phase_q32] = sv_phase
								t0 = mem64[stack + frame.hist_len]
								mem32[sv_rs + at.Resampler.hist_len] = t0:32
								mem32[sv_io + at.ResampleIO.src_consumed] = sv_cons:32
								mem32[sv_io + at.ResampleIO.dst_written] = sv_writ:32
								r0 = at.Status.OK
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- 7. reset ----

align 16
reset:
	do
		let rs @ abi.arg0, hist @ abi.arg1
		let cnt @ abi.t0, cap @ abi.t1

		if rs ~= 0 then
			cnt = 0
			mem64[rs + at.Resampler.phase_q32] = cnt
			cnt = mem32[rs + at.Resampler.taps]
			if cnt >=u 2 then
				cnt >>= 1
				cnt -= 1
			else
				cnt = 0
			end
			mem32[rs + at.Resampler.hist_len] = cnt:32

			hist = mem64[rs + at.Resampler.history]
			if hist ~= 0 then
				cnt = mem32[rs + at.Resampler.taps]
				cap = mem32[rs + at.Resampler.channels]
				cnt *= cap
				cap = mem64[rs + at.Resampler.history_cap]
				if cnt >u cap then
					cnt = cap
				end
				cap = 0
				while cnt ~= 0 do
					mem32[hist] = cap:32
					hist += 4
					cnt -= 1
				end
			end
		end
		ret
	end

// ---- 8. latency_frames ----

align 16
latency_frames:
	do
		let rs @ abi.arg0, r @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if rs == 0 then
			r = 0
		else
			t0 = mem32[rs + at.Resampler.quality]
			match t0
				when at.ResampleQuality.FAST then
					r = 0
				when at.ResampleQuality.MEDIUM then
					r = 1
				when at.ResampleQuality.HIGH then
					t1 = mem32[rs + at.Resampler.taps]
					if t1 >=u 2 then
						t1 >>= 1
						t1 -= 1
						r := t1
					else
						r = 0
					end
				else
					r = 0
			end
		end
		ret
	end

end
