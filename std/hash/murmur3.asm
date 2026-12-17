// std/hash/murmur3.asm — Layer 1: MurmurHash3 (Austin Appleby Exact Specification)
// Includes: MurmurHash3_x86_32 (hash32), MurmurHash3_x64_128 (hash128_x64)
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

M3_32_C1 = 0xcc9e2d51
M3_32_C2 = 0x1b873593
M3_32_N = 0xe6546b64
M3_32_F1 = 0x85ebca6b
M3_32_F2 = 0xc2b2ae35

M3_128_C1 = 0x87c37b91114253d5
M3_128_C2 = 0x4cf5ad432745937f
M3_128_N1 = 0x52dce729
M3_128_N2 = 0x38495ab5
M3_128_F1 = 0xff51afd7ed558ccd
M3_128_F2 = 0xc4ceb9fe1a85ec53

// hydro: function hash32(src: *const u8, len: usize, seed: u32): u32
contract hash32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function hash128_x64(src: *const u8, len: usize, seed: u32, out16: *u8)
contract hash128_x64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

region text, align=16

hash32:
	do
		let in_src @ abi.arg0, rem @ abi.arg1, in_seed @ abi.arg2
		let orig_len @ abi.arg3, ka @ abi.t0, tmp @ abi.t1
		let c1 @ abi.s0, c2 @ abi.s1, cur @ abi.s2, ha @ abi.s3
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cur = in_src
			orig_len = rem
			ha:32 = in_seed:32
			movi @c1, M3_32_C1
			movi @c2, M3_32_C2

			while rem >=u 4 do
				ka = mem32[cur]
				ka:32 *= c1:32
				ka = rol32(ka, 15)
				ka:32 *= c2:32

				ha:32 ~= ka:32
				ha = rol32(ha, 13)
				tmp:32 = ha:32
				tmp:32 <<= 2
				ha:32 += tmp:32
				movi @tmp, M3_32_N
				ha:32 += tmp:32

				cur += 4
				rem -= 4
			end

			if rem ~= 0 then
				ka:32 = 0
				if rem == 3 then
					tmp = mem8[cur + 2]
					tmp:32 <<= 16
					ka:32 ~= tmp:32
				end
				if rem >=u 2 then
					tmp = mem8[cur + 1]
					tmp:32 <<= 8
					ka:32 ~= tmp:32
				end
				tmp = mem8[cur]
				ka:32 ~= tmp:32
				ka:32 *= c1:32
				ka = rol32(ka, 15)
				ka:32 *= c2:32
				ha:32 ~= ka:32
			end

			// Finalize (fmix32)
			ha:32 ~= orig_len:32
			tmp:32 = ha:32
			tmp:32 >>= 16
			ha:32 ~= tmp:32
			movi @tmp, M3_32_F1
			ha:32 *= tmp:32
			tmp:32 = ha:32
			tmp:32 >>= 13
			ha:32 ~= tmp:32
			movi @tmp, M3_32_F2
			ha:32 *= tmp:32
			tmp:32 = ha:32
			tmp:32 >>= 16
			ha:32 ~= tmp:32

			rv:32 = ha:32
		end
		ret
	end

hash128_x64:
	do
		let in_src @ abi.arg0, rem @ abi.arg1, in_seed @ abi.arg2, in_out @ abi.arg3
		let ka @ abi.arg2, kb @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let ha @ abi.s0, hb @ abi.s1, c1 @ abi.s2, c2 @ abi.s3, cur @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_len: u64, out_p: u64), align 16
			cur = in_src
			mem64[stack + frame.orig_len] = rem
			mem64[stack + frame.out_p] = in_out
			ha:32 = in_seed:32
			hb:32 = in_seed:32
			movi @c1, M3_128_C1
			movi @c2, M3_128_C2

			while rem >=u 16 do
				ka = mem64[cur]
				kb = mem64[cur + 8]

				ka *= c1
				ka = rol64(ka, 31)
				ka *= c2
				ha ~= ka

				ha = rol64(ha, 27)
				ha += hb
				t0 = ha
				t0 <<= 2
				ha += t0
				movi @t0, M3_128_N1
				ha += t0

				kb *= c2
				kb = rol64(kb, 33)
				kb *= c1
				hb ~= kb

				hb = rol64(hb, 31)
				hb += ha
				t0 = hb
				t0 <<= 2
				hb += t0
				movi @t0, M3_128_N2
				hb += t0

				cur += 16
				rem -= 16
			end

			if rem ~= 0 then
				if rem >u 8 then
					kb = 0
					t0 = rem
					repeat
						t0 -= 1
						t1 = mem8[cur + t0]
						kb <<= 8
						kb |= t1
					until t0 == 8
					kb *= c2
					kb = rol64(kb, 33)
					kb *= c1
					hb ~= kb
					rem = 8
				end
				ka = 0
				t0 = rem
				repeat
					t0 -= 1
					t1 = mem8[cur + t0]
					ka <<= 8
					ka |= t1
				until t0 == 0
				ka *= c1
				ka = rol64(ka, 31)
				ka *= c2
				ha ~= ka
			end

			// Finalize
			t0 = mem64[stack + frame.orig_len]
			ha ~= t0
			hb ~= t0
			ha += hb
			hb += ha

			// fmix64(ha)
			movi @c1, M3_128_F1
			movi @c2, M3_128_F2
			t0 = ha
			t0 >>= 33
			ha ~= t0
			ha *= c1
			t0 = ha
			t0 >>= 33
			ha ~= t0
			ha *= c2
			t0 = ha
			t0 >>= 33
			ha ~= t0

			// fmix64(hb)
			t0 = hb
			t0 >>= 33
			hb ~= t0
			hb *= c1
			t0 = hb
			t0 >>= 33
			hb ~= t0
			hb *= c2
			t0 = hb
			t0 >>= 33
			hb ~= t0

			ha += hb
			hb += ha

			t0 = mem64[stack + frame.out_p]
			mem64[t0] = ha
			mem64[t0 + 8] = hb
		end
		ret
	end

end
