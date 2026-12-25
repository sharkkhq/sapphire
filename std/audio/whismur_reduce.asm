// std/audio/whismur_reduce.asm — Layer 1: Deterministic Fixed-Order Lane Reducer
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/whismur_types.asm (0 bytes on import, zero OS imports, zero hidden allocation).
// Regions: text (align=16)
// Semantics:
//   Sums interleaved f32 lane outputs in fixed ascending lane order (0..count-1)
//   into dst[0..samples-1], sanitizing non-finite lane samples (NaN, +Inf, -Inf)
//   to +0.0 before accumulation, with a single final hard clamp to [-1.0, +1.0].
//   Caller validates all spans. Exact in-place output is allowed; partial overlap is not.
//   Use matching FP rounding/denormal modes for reproducibility.

module_version 1, 0, 0

import "whismur_types.asm" as wt

assert wt.Lane.SIZE == 64
assert wt.Lane.output == 8

_F32_ONE      = 0x3F800000
_F32_NEG_ONE  = 0xBF800000
_F32_ABS_MASK = 0x7FFFFFFF
_F32_INF_BITS = 0x7F800000

// hydro: function reduce(lanes: *const wt.Lane, count: usize, dst: *f32, samples: usize)
contract reduce
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile, flags
	stack_max 32
	stack_net 0
end

region text, align=16

align 16
reduce:
	do
		let lanes @ abi.arg0, count @ abi.arg1, dst @ abi.arg2, samples @ abi.arg3
		let lanes_end @ abi.arg1, end_off @ abi.arg3
		let off @ abi.s0, lane_ptr @ abi.s1, inf_bits @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1

		if samples ~= 0 then
			frame save abi.s0, abi.s1, abi.s2, align 16
				t0 = wt.Lane.SIZE
				t0 *= count
				lanes_end = lanes
				lanes_end += t0

				// end_off = samples * 4 (aliases samples @ abi.arg3)
				end_off <<= 2

				// Load hard-clamp bounds once: s1/xmm1 = -1.0f, s2/xmm2 = +1.0f
				movi @t0, _F32_NEG_ONE
				movi @t1, _F32_ONE
				if_arch aarch64
					fmov s1, @t0:32
					fmov s2, @t1:32
				elseif_arch x86_64
					movd xmm1, @t0:32
					movd xmm2, @t1:32
				end

				movi @inf_bits, _F32_INF_BITS
				off = 0
				while off <u end_off do
					// acc = +0.0f
					if_arch aarch64
						fmov s0, wzr
					elseif_arch x86_64
						xorps xmm0, xmm0
					end

					lane_ptr = lanes
					while lane_ptr <u lanes_end do
						t1 = mem64[lane_ptr + wt.Lane.output]
						t1 += off
						t0 = mem32[t1]
						t1 = t0
						t1 &= _F32_ABS_MASK
						if t1 >=u inf_bits then
							t0 = 0
						end
						if_arch aarch64
							fmov s3, @t0:32
							fadd s0, s0, s3
						elseif_arch x86_64
							movd xmm3, @t0:32
							addss xmm0, xmm3
						end
						lane_ptr += wt.Lane.SIZE
					end

					// Final hard clamp to [-1.0, +1.0]
					if_arch aarch64
						fmax s0, s0, s1
						fmin s0, s0, s2
						fmov @t0:32, s0
					elseif_arch x86_64
						maxss xmm0, xmm1
						minss xmm0, xmm2
						movd @t0:32, xmm0
					end

					t1 = dst
					t1 += off
					mem32[t1] = t0:32
					off += 4
				end
			end
		end
		ret
	end

end
