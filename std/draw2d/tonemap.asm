// std/draw2d/tonemap.asm — Layer 1: Pure-Integer IEEE-754 binary16 (RGBA16F) Reinhard HDR Tonemapper
// Dependencies: std/math/fixed.asm, std/draw2d/color.asm (freestanding, zero OS, zero FP/SIMD, 0 bytes on import)
// Portable across all 6 ABIs (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64), pin-safe.
// Regions: text (caller emits math.rodata, math.text, color.rodata, color.text, tonemap.text)

module_version 1, 0, 0

import "std/math/fixed.asm" as math
import "std/draw2d/color.asm" as color

// ============================================================================
// Machine-Checked Routine Contracts
// ============================================================================

// half_to_srgb_u8(half_u16: u32) -> srgb_u8: u32 (0..255)
// NaN, -Inf, negative values, -0.0 -> 0; +Inf -> 255; positive finite x -> Reinhard x/(1+x) in 12-bit linear light.
// hydro: function half_to_srgb_u8(half_u16: u32): u32
contract half_to_srgb_u8
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// half_to_alpha_u8(half_u16: u32) -> alpha_u8: u32 (0..255, linear clamp [0.0, 1.0])
// hydro: function half_to_alpha_u8(half_u16: u32): u32
contract half_to_alpha_u8
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// rgba16f_to_xrgb8888(pixel_u64: u64) -> argb32: u32 (0xFFRRGGBB)
// hydro: function rgba16f_to_xrgb8888(pixel_u64: u64): u32
contract rgba16f_to_xrgb8888
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// rgba16f_to_argb8888(pixel_u64: u64) -> argb32: u32 (0xAARRGGBB)
// hydro: function rgba16f_to_argb8888(pixel_u64: u64): u32
contract rgba16f_to_argb8888
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Executable Code (region text)
// ============================================================================

region text, align=16

align 4
half_to_srgb_u8:
	do
		let sign_s @ abi.s0, exp_s @ abi.s1, mant_s @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			t0 := a0
			t0 &= 0xFFFF
			sign_s := t0
			sign_s >>= 15
			exp_s := t0
			exp_s >>= 10
			exp_s &= 0x1F
			mant_s := t0
			mant_s &= 0x3FF

			// Sanitize Inf / NaN (exp == 31)
			if exp_s == 31 then
				if mant_s ~= 0 then
					r0 = 0
				elseif sign_s ~= 0 then
					r0 = 0
				else
					r0 = 255
				end
				goto .done
			end

			// Negative or -0.0 -> 0
			if sign_s ~= 0 then
				r0 = 0
				goto .done
			end

			// +0.0 or subnormal
			if exp_s == 0 then
				if mant_s == 0 then
					r0 = 0
					goto .done
				end
				// Subnormal: mant * 2^-24 -> Q16.16: mant >> 8
				t0 := mant_s
				t0 >>= 8
			else
				// Normal: sig = (1024 + mant), shift = exp - 9 -> Q16.16 value
				a0 := mant_s
				a0 += 1024
				if exp_s >=u 9 then
					a1 := exp_s
					a1 -= 9
					invoke math.shift_left_var_64
					t0 := r0
				else
					a1 = 9
					a1 -= exp_s
					invoke math.shift_arith_right_var_64
					t0 := r0
				end
			end

			// Reinhard tonemap in Q16.16 -> 12-bit linear light (0..4095):
			// lin12 = (val_q16 * 4095 + ((val_q16 + 65536) >> 1)) / (val_q16 + 65536)
			a1 := t0
			movi @t1, 65536
			a1 += t1
			a0 := t0
			movi @t1, 4095
			a0 *= t1
			t1 := a1
			t1 >>= 1
			a0 += t1
			invoke math.divide_unsigned_64
			if r0 >u 4095 then
				r0 = 4095
			end
			a0 := r0
			invoke color.from_linear12
			.done:
		end
		ret
	end

align 4
half_to_alpha_u8:
	do
		let sign_s @ abi.s0, exp_s @ abi.s1, mant_s @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			t0 := a0
			t0 &= 0xFFFF
			sign_s := t0
			sign_s >>= 15
			exp_s := t0
			exp_s >>= 10
			exp_s &= 0x1F
			mant_s := t0
			mant_s &= 0x3FF

			if exp_s == 31 then
				if mant_s ~= 0 then
					r0 = 0
				elseif sign_s ~= 0 then
					r0 = 0
				else
					r0 = 255
				end
				goto .done
			end
			if sign_s ~= 0 then
				r0 = 0
				goto .done
			end
			if exp_s >=u 15 then
				r0 = 255
				goto .done
			end
			if exp_s == 0 then
				r0 = 0
				goto .done
			end

			a0 := mant_s
			a0 += 1024
			if exp_s >=u 9 then
				a1 := exp_s
				a1 -= 9
				invoke math.shift_left_var_64
			else
				a1 = 9
				a1 -= exp_s
				invoke math.shift_arith_right_var_64
			end
			t0 = 255
			r0 *= t0
			movi @t0, 32768
			r0 += t0
			r0 >>= 16
			if r0 >u 255 then
				r0 = 255
			end
			.done:
		end
		ret
	end

align 4
rgba16f_to_xrgb8888:
	do
		let pix_s @ abi.s0, out_s @ abi.s1
		let a0 @ abi.arg0, r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			pix_s := a0
			movi @out_s, 0xFF000000

			a0 := pix_s
			invoke half_to_srgb_u8
			r0 <<= 16
			out_s |= r0

			a0 := pix_s
			a0 >>= 16
			invoke half_to_srgb_u8
			r0 <<= 8
			out_s |= r0

			a0 := pix_s
			a0 >>= 32
			invoke half_to_srgb_u8
			out_s |= r0

			r0 := out_s
		end
		ret
	end

align 4
rgba16f_to_argb8888:
	do
		let pix_s @ abi.s0, out_s @ abi.s1
		let a0 @ abi.arg0, r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			pix_s := a0
			invoke rgba16f_to_xrgb8888
			out_s := r0
			movi @a0, 0x00FFFFFF
			out_s &= a0

			a0 := pix_s
			a0 >>= 48
			invoke half_to_alpha_u8
			r0 <<= 24
			out_s |= r0
			r0 := out_s
		end
		ret
	end

end
