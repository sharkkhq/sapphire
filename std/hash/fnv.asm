// std/hash/fnv.asm — Layer 1: FNV-1 & FNV-1a Non-Cryptographic Hashes (32, 64, 128-bit)
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

FNV32_OFFSET = 0x811c9dc5
FNV32_PRIME = 0x01000193

FNV64_OFFSET = 0xcbf29ce484222325
FNV64_PRIME = 0x00000100000001b3

FNV128_OFFSET_LO = 0x62b821756295c58d
FNV128_OFFSET_HI = 0x6c62272e07bb0142
FNV128_PRIME_LO = 0x000000000000013b

// hydro: function fnv1_32_update(hash: u32, src: *const u8, len: usize): u32
contract fnv1_32_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1_32(src: *const u8, len: usize): u32
contract fnv1_32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1a_32_update(hash: u32, src: *const u8, len: usize): u32
contract fnv1a_32_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1a_32(src: *const u8, len: usize): u32
contract fnv1a_32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1_64_update(hash: u64, src: *const u8, len: usize): u64
contract fnv1_64_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1_64(src: *const u8, len: usize): u64
contract fnv1_64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1a_64_update(hash: u64, src: *const u8, len: usize): u64
contract fnv1a_64_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1a_64(src: *const u8, len: usize): u64
contract fnv1a_64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fnv1a_128_update(lo_hi: *u64, src: *const u8, len: usize)
contract fnv1a_128_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function fnv1a_128(src: *const u8, len: usize, out_lo_hi: *u64)
contract fnv1a_128
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

region text, align=16

fnv1_32_update:
	do
		let in_h @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let prime @ abi.arg3, octet @ abi.t0
		let h @ abi.ret0

		h:32 := in_h:32
		if len ~= 0 then
			movi @prime, FNV32_PRIME
			repeat
				h:32 *= prime:32
				octet = mem8[src]
				h:32 ~= octet:32
				src += 1
				len -= 1
			until len == 0
		end
		ret
	end

fnv1_32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		movi @a0, FNV32_OFFSET
		tail_invoke fnv1_32_update
	end

fnv1a_32_update:
	do
		let in_h @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let prime @ abi.arg3, octet @ abi.t0
		let h @ abi.ret0

		h:32 := in_h:32
		if len ~= 0 then
			movi @prime, FNV32_PRIME
			repeat
				octet = mem8[src]
				h:32 ~= octet:32
				h:32 *= prime:32
				src += 1
				len -= 1
			until len == 0
		end
		ret
	end

fnv1a_32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		movi @a0, FNV32_OFFSET
		tail_invoke fnv1a_32_update
	end

fnv1_64_update:
	do
		let in_h @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let prime @ abi.arg3, octet @ abi.t0
		let h @ abi.ret0

		h := in_h
		if len ~= 0 then
			movi @prime, FNV64_PRIME
			repeat
				h *= prime
				octet = mem8[src]
				h ~= octet
				src += 1
				len -= 1
			until len == 0
		end
		ret
	end

fnv1_64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		movi @a0, FNV64_OFFSET
		tail_invoke fnv1_64_update
	end

fnv1a_64_update:
	do
		let in_h @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let prime @ abi.arg3, octet @ abi.t0
		let h @ abi.ret0

		h := in_h
		if len ~= 0 then
			movi @prime, FNV64_PRIME
			repeat
				octet = mem8[src]
				h ~= octet
				h *= prime
				src += 1
				len -= 1
			until len == 0
		end
		ret
	end

fnv1a_64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		movi @a0, FNV64_OFFSET
		tail_invoke fnv1a_64_update
	end

fnv1a_128_update:
	do
		let in_out @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let out_p @ abi.s0, lo @ abi.s1, hi @ abi.s2, prime @ abi.s3
		let p0 @ abi.arg3, p1 @ abi.t0, tmp @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			out_p = in_out
			lo = mem64[out_p]
			hi = mem64[out_p + 8]
			if len ~= 0 then
				prime = FNV128_PRIME_LO
				repeat
					tmp = mem8[src]
					lo ~= tmp

					// Multiply 128-bit (hi, lo) by FNV-128 prime (2^88 + 0x13b) mod 2^128:
					//   carry = high64(lo * 0x13b) via exact 32x9 decomposition
					//   new_lo = lo * 0x13b
					//   new_hi = carry + hi * 0x13b + (lo << 24)
					p0:32 = lo:32
					p0 *= prime
					p0 >>= 32
					p1 = lo
					p1 >>= 32
					p1 *= prime
					p1 += p0
					p1 >>= 32

					tmp = lo
					tmp <<= 24
					hi *= prime
					hi += p1
					hi += tmp
					lo *= prime

					src += 1
					len -= 1
				until len == 0
			end
			mem64[out_p] = lo
			mem64[out_p + 8] = hi
		end
		ret
	end

fnv1a_128:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0, out_p @ abi.t1

		out_p = a2
		movi @tmp, FNV128_OFFSET_LO
		mem64[out_p] = tmp
		movi @tmp, FNV128_OFFSET_HI
		mem64[out_p + 8] = tmp

		a2 = a1
		a1 = a0
		a0 = out_p
		tail_invoke fnv1a_128_update
	end

end
