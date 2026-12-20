// std/image/proc.asm — Layer 1: Freestanding Procedural RGBA8 Texture Generators (All 6 ABIs)
// Dependencies: none (zero OS, zero heap, zero FP/SIMD, 0 bytes emitted on import, pin-safe).
// Regions: text (0 bytes on import)

module_version 1, 0, 0

MAX_DIM = 4096

if_abi win64_x64
	// hydro: function generate_checker(dst_rgba: *u8, width: usize, height: usize, tile_shift: usize, col_a: u32, col_b: u32): bool
	contract generate_checker
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end
else
	// hydro: function generate_checker(dst_rgba: *u8, width: usize, height: usize, tile_shift: usize, col_a: u32, col_b: u32): bool
	contract generate_checker
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end
end

// hydro: function generate_pbr_tile(dst_rgba: *u8, width: usize, height: usize): bool
contract generate_pbr_tile
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region text, align=16

// generate_checker(dst_rgba, width, height, tile_shift, col_a, col_b) -> bool (1 ok / 0 fail)
align 16
generate_checker:
	if_abi win64_x64
		mov r10, [rsp + 40]
		mov r11, [rsp + 48]
	elseif_arch x86_64
		mov r10, r8
		mov r11, r9
	else
		mov x9, x4
		mov x10, x5
	end
	do
		let dst @ abi.s0, w @ abi.s1, h @ abi.s2, tmask @ abi.s3, y @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(col_a: u64, col_b: u64, x: u64), align 16
			dst = a0
			w = a1
			h = a2
			mem64[stack + frame.col_a] = t0
			mem64[stack + frame.col_b] = t1

			if dst == 0 then
				r0 = 0
				goto .done
			end
			if w == 0 then
				r0 = 0
				goto .done
			end
			if h == 0 then
				r0 = 0
				goto .done
			end
			movi @t0, MAX_DIM
			if w >u t0 then
				r0 = 0
				goto .done
			end
			if h >u t0 then
				r0 = 0
				goto .done
			end

			// Compute tmask = 1 << (tile_shift & 15) so ((x ^ y) & tmask) != 0 matches ((x >> s) ^ (y >> s)) & 1.
			t0 = a3
			t0 &= 15
			tmask = 1
			while t0 ~= 0 do
				tmask <<= 1
				t0 -= 1
			end

			y = 0
			while y <u h do
				t1 = 0
				while t1 <u w do
					t0 = t1
					t0 ^= y
					t0 &= tmask
					if t0 ~= 0 then
						a1 = mem64[stack + frame.col_b]
					else
						a1 = mem64[stack + frame.col_a]
					end
					mem32[dst] = a1:32
					dst += 4
					t1 += 1
				end
				y += 1
			end
			r0 = 1
			.done:
		end
		ret
	end

// generate_pbr_tile(dst_rgba, width, height) -> bool (1 ok / 0 fail)
// Generates a high-contrast architectural gold-veined emerald & copper tile texture (RGBA8).
align 16
generate_pbr_tile:
	do
		let dst @ abi.s0, w @ abi.s1, h @ abi.s2, y @ abi.s3, x @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cr: u64, cg: u64, cb: u64, wave: u64), align 16
			dst = a0
			w = a1
			h = a2

			if dst == 0 then
				r0 = 0
				goto .done
			end
			if w == 0 then
				r0 = 0
				goto .done
			end
			if h == 0 then
				r0 = 0
				goto .done
			end
			movi @t0, MAX_DIM
			if w >u t0 then
				r0 = 0
				goto .done
			end
			if h >u t0 then
				r0 = 0
				goto .done
			end

			y = 0
			while y <u h do
				x = 0
				while x <u w do
					t0 = x
					t0 &= 15
					t1 = y
					t1 &= 15
					if t0 == 0 then
						t0 = 235
						mem64[stack + frame.cr] = t0
						t0 = 185
						mem64[stack + frame.cg] = t0
						t0 = 65
						mem64[stack + frame.cb] = t0
					elseif t1 == 0 then
						t0 = 235
						mem64[stack + frame.cr] = t0
						t0 = 185
						mem64[stack + frame.cg] = t0
						t0 = 65
						mem64[stack + frame.cb] = t0
					else
						t0 = x
						t0 += y
						t0 &= 15
						t0 <<= 2
						mem64[stack + frame.wave] = t0

						t0 = x
						t0 >>= 4
						t1 = y
						t1 >>= 4
						t0 ^= t1
						t0 &= 1
						if t0 == 0 then
							t1 = mem64[stack + frame.wave]
							t0 = t1
							t0 += 30
							mem64[stack + frame.cr] = t0
							t0 = t1
							t0 += 165
							mem64[stack + frame.cg] = t0
							t0 = t1
							t0 += 130
							mem64[stack + frame.cb] = t0
						else
							t1 = mem64[stack + frame.wave]
							t0 = t1
							t0 += 185
							mem64[stack + frame.cr] = t0
							t0 = t1
							t0 += 115
							mem64[stack + frame.cg] = t0
							t0 = t1
							t0 += 45
							mem64[stack + frame.cb] = t0
						end
					end

					t0 = mem64[stack + frame.cr]
					t1 = mem64[stack + frame.cg]
					t1 <<= 8
					t0 |= t1
					t1 = mem64[stack + frame.cb]
					t1 <<= 16
					t0 |= t1
					movi @t1, 0xff000000
					t0 |= t1
					mem32[dst] = t0:32
					dst += 4
					x += 1
				end
				y += 1
			end
			r0 = 1
			.done:
		end
		ret
	end

end
