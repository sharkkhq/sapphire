// std/hash/classic.asm — Layer 1: Historical Non-Cryptographic Hashes
// Includes: DJB2, DJB2-XOR, SDBM, System V ELF, Jenkins OAT, Jenkins lookup3 (hashlittle),
//           MurmurHash2 (32-bit), MurmurHash64A (64-bit)
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

DJB2_INIT = 5381
SDBM_MULT = 65599
LOOKUP3_INIT = 0xdeadbeef
MURMUR2_32_M = 0x5bd1e995
MURMUR2_64_M = 0xc6a4a7935bd1e995

// hydro: function djb2(src: *const u8, len: usize): u32
contract djb2
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function djb2_xor(src: *const u8, len: usize): u32
contract djb2_xor
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function sdbm(src: *const u8, len: usize): u32
contract sdbm
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function elf(src: *const u8, len: usize): u32
contract elf
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function jenkins_oat(src: *const u8, len: usize): u32
contract jenkins_oat
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function lookup3(src: *const u8, len: usize, initval: u32): u32
contract lookup3
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function murmur2_32(src: *const u8, len: usize, seed: u32): u32
contract murmur2_32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function murmur2_64a(src: *const u8, len: usize, seed: u64): u64
contract murmur2_64a
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16

djb2:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let cur @ abi.arg2, tmp @ abi.t0, octet @ abi.t1
		let h @ abi.ret0

		cur = in_src
		h:32 = DJB2_INIT
		if len ~= 0 then
			repeat
				tmp:32 = h:32
				tmp:32 <<= 5
				h:32 += tmp:32
				octet = mem8[cur]
				h:32 += octet:32
				cur += 1
				len -= 1
			until len == 0
		end
		ret
	end

djb2_xor:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let cur @ abi.arg2, tmp @ abi.t0, octet @ abi.t1
		let h @ abi.ret0

		cur = in_src
		h:32 = DJB2_INIT
		if len ~= 0 then
			repeat
				tmp:32 = h:32
				tmp:32 <<= 5
				h:32 += tmp:32
				octet = mem8[cur]
				h:32 ~= octet:32
				cur += 1
				len -= 1
			until len == 0
		end
		ret
	end

sdbm:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let cur @ abi.arg2, mult @ abi.arg3, octet @ abi.t0
		let h @ abi.ret0

		cur = in_src
		h:32 = 0
		if len ~= 0 then
			movi @mult, SDBM_MULT
			repeat
				h:32 *= mult:32
				octet = mem8[cur]
				h:32 += octet:32
				cur += 1
				len -= 1
			until len == 0
		end
		ret
	end

elf:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let cur @ abi.arg2, mask @ abi.arg3, hi @ abi.t0, octet @ abi.t1
		let h @ abi.ret0

		cur = in_src
		h:32 = 0
		if len ~= 0 then
			movi @mask, 0xf0000000
			repeat
				h:32 <<= 4
				octet = mem8[cur]
				h:32 += octet:32
				hi:32 = h:32
				hi:32 &= mask:32
				if hi:32 ~= 0 then
					octet:32 = hi:32
					octet:32 >>= 24
					h:32 ~= octet:32
				end
				hi:32 = ~hi:32
				h:32 &= hi:32
				cur += 1
				len -= 1
			until len == 0
		end
		ret
	end

jenkins_oat:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let cur @ abi.arg2, tmp @ abi.t0
		let h @ abi.ret0

		cur = in_src
		h:32 = 0
		if len ~= 0 then
			repeat
				tmp = mem8[cur]
				h:32 += tmp:32
				tmp:32 = h:32
				tmp:32 <<= 10
				h:32 += tmp:32
				tmp:32 = h:32
				tmp:32 >>= 6
				h:32 ~= tmp:32
				cur += 1
				len -= 1
			until len == 0
		end
		tmp:32 = h:32
		tmp:32 <<= 3
		h:32 += tmp:32
		tmp:32 = h:32
		tmp:32 >>= 11
		h:32 ~= tmp:32
		tmp:32 = h:32
		tmp:32 <<= 15
		h:32 += tmp:32
		ret
	end

lookup3:
	do
		let in_src @ abi.arg0, rem @ abi.arg1, initval @ abi.arg2
		let w @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let ha @ abi.s0, hb @ abi.s1, hc @ abi.s2, cur @ abi.s3
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cur = in_src
			movi @ha, LOOKUP3_INIT
			ha:32 += rem:32
			ha:32 += initval:32
			hb:32 = ha:32
			hc:32 = ha:32

			while rem >u 12 do
				w = mem32[cur]
				ha:32 += w:32
				w = mem32[cur + 4]
				hb:32 += w:32
				w = mem32[cur + 8]
				hc:32 += w:32

				// mix(ha, hb, hc)
				ha:32 -= hc:32
				t0 = rol32(hc, 4)
				ha:32 ~= t0:32
				hc:32 += hb:32

				hb:32 -= ha:32
				t0 = rol32(ha, 6)
				hb:32 ~= t0:32
				ha:32 += hc:32

				hc:32 -= hb:32
				t0 = rol32(hb, 8)
				hc:32 ~= t0:32
				hb:32 += ha:32

				ha:32 -= hc:32
				t0 = rol32(hc, 16)
				ha:32 ~= t0:32
				hc:32 += hb:32

				hb:32 -= ha:32
				t0 = rol32(ha, 19)
				hb:32 ~= t0:32
				ha:32 += hc:32

				hc:32 -= hb:32
				t0 = rol32(hb, 4)
				hc:32 ~= t0:32
				hb:32 += ha:32

				cur += 12
				rem -= 12
			end

			if rem ~= 0 then
				// Fold remaining 1..12 bytes into ha, hb, hc in LE order
				if rem >=u 4 then
					w = mem32[cur]
					ha:32 += w:32
				else
					w:32 = 0
					if rem == 3 then
						t0 = mem8[cur + 2]
						t0:32 <<= 16
						w:32 |= t0:32
					end
					if rem >=u 2 then
						t0 = mem8[cur + 1]
						t0:32 <<= 8
						w:32 |= t0:32
					end
					t0 = mem8[cur]
					w:32 |= t0:32
					ha:32 += w:32
				end

				if rem >=u 8 then
					w = mem32[cur + 4]
					hb:32 += w:32
				elseif rem >u 4 then
					w:32 = 0
					if rem == 7 then
						t0 = mem8[cur + 6]
						t0:32 <<= 16
						w:32 |= t0:32
					end
					if rem >=u 6 then
						t0 = mem8[cur + 5]
						t0:32 <<= 8
						w:32 |= t0:32
					end
					t0 = mem8[cur + 4]
					w:32 |= t0:32
					hb:32 += w:32
				end

				if rem == 12 then
					w = mem32[cur + 8]
					hc:32 += w:32
				elseif rem >u 8 then
					w:32 = 0
					if rem == 11 then
						t0 = mem8[cur + 10]
						t0:32 <<= 16
						w:32 |= t0:32
					end
					if rem >=u 10 then
						t0 = mem8[cur + 9]
						t0:32 <<= 8
						w:32 |= t0:32
					end
					t0 = mem8[cur + 8]
					w:32 |= t0:32
					hc:32 += w:32
				end

				// final(ha, hb, hc)
				hc:32 ~= hb:32
				t0 = rol32(hb, 14)
				hc:32 -= t0:32

				ha:32 ~= hc:32
				t0 = rol32(hc, 11)
				ha:32 -= t0:32

				hb:32 ~= ha:32
				t0 = rol32(ha, 25)
				hb:32 -= t0:32

				hc:32 ~= hb:32
				t0 = rol32(hb, 16)
				hc:32 -= t0:32

				ha:32 ~= hc:32
				t0 = rol32(hc, 4)
				ha:32 -= t0:32

				hb:32 ~= ha:32
				t0 = rol32(ha, 14)
				hb:32 -= t0:32

				hc:32 ~= hb:32
				t0 = rol32(hb, 24)
				hc:32 -= t0:32
			end

			rv:32 = hc:32
		end
		ret
	end

murmur2_32:
	do
		let in_src @ abi.arg0, rem @ abi.arg1, seed @ abi.arg2
		let mult @ abi.arg3, cur @ abi.t0, kv @ abi.t1
		let h @ abi.ret0

		cur = in_src
		h:32 = seed:32
		h:32 ~= rem:32
		movi @mult, MURMUR2_32_M

		while rem >=u 4 do
			kv = mem32[cur]
			kv:32 *= mult:32
			seed:32 = kv:32
			seed:32 >>= 24
			kv:32 ~= seed:32
			kv:32 *= mult:32
			h:32 *= mult:32
			h:32 ~= kv:32
			cur += 4
			rem -= 4
		end

		if rem ~= 0 then
			if rem == 3 then
				kv = mem8[cur + 2]
				kv:32 <<= 16
				h:32 ~= kv:32
			end
			if rem >=u 2 then
				kv = mem8[cur + 1]
				kv:32 <<= 8
				h:32 ~= kv:32
			end
			kv = mem8[cur]
			h:32 ~= kv:32
			h:32 *= mult:32
		end

		kv:32 = h:32
		kv:32 >>= 13
		h:32 ~= kv:32
		h:32 *= mult:32
		kv:32 = h:32
		kv:32 >>= 15
		h:32 ~= kv:32
		ret
	end

murmur2_64a:
	do
		let in_src @ abi.arg0, rem @ abi.arg1, seed @ abi.arg2
		let mult @ abi.arg3, cur @ abi.t0, kv @ abi.t1
		let h @ abi.ret0

		cur = in_src
		movi @mult, MURMUR2_64_M
		h = rem
		h *= mult
		h ~= seed

		while rem >=u 8 do
			kv = mem64[cur]
			kv *= mult
			seed = kv
			seed >>= 47
			kv ~= seed
			kv *= mult
			h ~= kv
			h *= mult
			cur += 8
			rem -= 8
		end

		if rem ~= 0 then
			if rem == 7 then
				kv = mem8[cur + 6]
				kv <<= 48
				h ~= kv
			end
			if rem >=u 6 then
				kv = mem8[cur + 5]
				kv <<= 40
				h ~= kv
			end
			if rem >=u 5 then
				kv = mem8[cur + 4]
				kv <<= 32
				h ~= kv
			end
			if rem >=u 4 then
				kv = mem8[cur + 3]
				kv <<= 24
				h ~= kv
			end
			if rem >=u 3 then
				kv = mem8[cur + 2]
				kv <<= 16
				h ~= kv
			end
			if rem >=u 2 then
				kv = mem8[cur + 1]
				kv <<= 8
				h ~= kv
			end
			kv = mem8[cur]
			h ~= kv
			h *= mult
		end

		kv = h
		kv >>= 47
		h ~= kv
		h *= mult
		kv = h
		kv >>= 47
		h ~= kv
		ret
	end

end
