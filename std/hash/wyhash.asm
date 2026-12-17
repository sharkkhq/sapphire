// std/hash/wyhash.asm — Layer 1: wyhash v4 Final (Wang Yi Exact Specification)
// Uses native 64x64->128 multiply (x86_64 mul / AArch64 mul+umulh) across all 6 ABIs.
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

WYP0 = 0xa0761d6478bd642f
WYP1 = 0xe7037ed1a0b428db
WYP2 = 0x8ebc6af09c88c6e3
WYP3 = 0x589965cc75374cc3

WY64_C0 = 0x2d358dccaa6c78a5
WY64_C1 = 0x8bb84b93962eacc9

contract _wymum
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _wymix
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function hash(src: *const u8, len: usize, seed: u64): u64
contract hash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function hash_u64(val: u64, seed: u64): u64
contract hash_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, align=16

_wymum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let lo @ abi.ret0, hi @ abi.ret1

		t0 = a0
		t1 = a1
		if_arch aarch64
			mul @lo, @t0, @t1
			umulh @hi, @t0, @t1
		elseif_arch x86_64
			mov @lo, @t0
			mul @t1
		end
		ret
	end

_wymix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let lo @ abi.ret0, hi @ abi.ret1

		t0 = a0
		t1 = a1
		if_arch aarch64
			mul @lo, @t0, @t1
			umulh @hi, @t0, @t1
		elseif_arch x86_64
			mov @lo, @t0
			mul @t1
		end
		lo ~= hi
		ret
	end

hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0, rv1 @ abi.ret1
		let cur @ abi.s0, rem @ abi.s1, sd @ abi.s2, p0 @ abi.s3, p1 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_len: u64, see1: u64, see2: u64, va: u64, vb: u64), align 16
			cur = a0
			rem = a1
			sd = a2
			mem64[stack + frame.orig_len] = rem
			movi @p0, WYP0
			movi @p1, WYP1

			a0 = sd
			a0 ~= p0
			a1 = p1
			invoke _wymix
			sd ~= rv

			if rem <=u 16 then
				if rem >=u 4 then
					t0 = rem
					t0 >>= 3
					t0 <<= 2
					a0 = mem32[cur]
					a0 <<= 32
					t1 = mem32[cur + t0]
					a0 |= t1
					mem64[stack + frame.va] = a0

					t1 = cur
					t1 += rem
					t1 -= 4
					a0 = mem32[t1]
					a0 <<= 32
					t1 -= t0
					t0 = mem32[t1]
					a0 |= t0
					mem64[stack + frame.vb] = a0
				elseif rem ~= 0 then
					a0 = mem8[cur]
					a0 <<= 16
					t0 = rem
					t0 >>= 1
					t1 = mem8[cur + t0]
					t1 <<= 8
					a0 |= t1
					t0 = rem
					t0 -= 1
					t1 = mem8[cur + t0]
					a0 |= t1
					mem64[stack + frame.va] = a0
					t0 = 0
					mem64[stack + frame.vb] = t0
				else
					t0 = 0
					mem64[stack + frame.va] = t0
					mem64[stack + frame.vb] = t0
				end
			else
				if rem >u 48 then
					mem64[stack + frame.see1] = sd
					mem64[stack + frame.see2] = sd
					repeat
						a0 = mem64[cur]
						a0 ~= p1
						a1 = mem64[cur + 8]
						a1 ~= sd
						invoke _wymix
						sd = rv

						a0 = mem64[cur + 16]
						movi @t0, WYP2
						a0 ~= t0
						a1 = mem64[cur + 24]
						t0 = mem64[stack + frame.see1]
						a1 ~= t0
						invoke _wymix
						mem64[stack + frame.see1] = rv

						a0 = mem64[cur + 32]
						movi @t0, WYP3
						a0 ~= t0
						a1 = mem64[cur + 40]
						t0 = mem64[stack + frame.see2]
						a1 ~= t0
						invoke _wymix
						mem64[stack + frame.see2] = rv

						cur += 48
						rem -= 48
					until rem <=u 48
					t0 = mem64[stack + frame.see1]
					sd ~= t0
					t0 = mem64[stack + frame.see2]
					sd ~= t0
				end

				while rem >u 16 do
					a0 = mem64[cur]
					a0 ~= p1
					a1 = mem64[cur + 8]
					a1 ~= sd
					invoke _wymix
					sd = rv
					cur += 16
					rem -= 16
				end

				t0 = cur
				t0 += rem
				t0 -= 16
				t1 = mem64[t0]
				mem64[stack + frame.va] = t1
				t1 = mem64[t0 + 8]
				mem64[stack + frame.vb] = t1
			end

			a0 = mem64[stack + frame.va]
			a0 ~= p1
			a1 = mem64[stack + frame.vb]
			a1 ~= sd
			invoke _wymum

			t0 = mem64[stack + frame.orig_len]
			t1 = rv
			t1 ~= p0
			t1 ~= t0
			a1 := rv1
			a1 ~= p1
			a0 = t1
			invoke _wymix
		end
		ret
	end

hash_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0
		let rv @ abi.ret0, rv1 @ abi.ret1
		let c0 @ abi.s0, c1 @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			movi @c0, WY64_C0
			movi @c1, WY64_C1
			a0 ~= c0
			a1 ~= c1
			invoke _wymum

			t0 = rv
			t0 ~= c0
			a1 := rv1
			a1 ~= c1
			a0 = t0
			invoke _wymix
		end
		ret
	end

end
