// std/hash/adler32.asm — Layer 1: RFC 1950 Adler-32 Checksum
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

// hydro: function update(adler: u32, src: *const u8, len: usize): u32
contract update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function hash(src: *const u8, len: usize): u32
contract hash
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function combine(adler1: u32, adler2: u32, len2: usize): u32
contract combine
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

region text, align=16
update:
	frame save abi.s0, abi.s1 align 16
		do
			let in_adler @ abi.arg0, src @ abi.arg1, len @ abi.arg2
			let sum1 @ abi.s0, sum2 @ abi.s1
			let chunk @ abi.arg3, tmp @ abi.t0, hi @ abi.t1
			let rv @ abi.ret0

			sum1 = in_adler
			sum1 &= 0xffff
			sum2 = in_adler
			sum2 >>= 16
			sum2 &= 0xffff

			while len >u 0 do
				chunk = len
				tmp = 5552
				if chunk >u tmp then
					chunk = tmp
				end
				len -= chunk

				repeat
					tmp = mem8[src]
					sum1 += tmp
					sum2 += sum1
					src += 1
					chunk -= 1
				until chunk == 0

				// Exact mod 65521 reduction for sum1 (< 2^32): 65536 = 15 (mod 65521)
				hi = sum1
				hi >>= 16
				sum1 &= 0xffff
				tmp = hi
				tmp <<= 4
				tmp -= hi
				sum1 += tmp

				hi = sum1
				hi >>= 16
				sum1 &= 0xffff
				tmp = hi
				tmp <<= 4
				tmp -= hi
				sum1 += tmp

				tmp = 65521
				if sum1 >=u tmp then
					sum1 -= tmp
				end

				// Exact mod 65521 reduction for sum2 (< 2^32)
				hi = sum2
				hi >>= 16
				sum2 &= 0xffff
				tmp = hi
				tmp <<= 4
				tmp -= hi
				sum2 += tmp

				hi = sum2
				hi >>= 16
				sum2 &= 0xffff
				tmp = hi
				tmp <<= 4
				tmp -= hi
				sum2 += tmp

				tmp = 65521
				if sum2 >=u tmp then
					sum2 -= tmp
				end
			end

			sum2 <<= 16
			sum2 |= sum1
			rv:32 = sum2:32
		end
	end
	ret

hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		a0 = 1
		tail_invoke update
	end

combine:
	frame save abi.s0, abi.s1 align 16
		do
			let adler1 @ abi.arg0, adler2 @ abi.arg1, len2 @ abi.arg2
			let sum1 @ abi.s0, sum2 @ abi.s1
			let rem @ abi.arg3, tmp @ abi.t0, hi @ abi.t1
			let rv @ abi.ret0

			// Compute rem = len2 % 65521 for full 64-bit len2 without hardware division.
			// Split len2 = hi * 2^32 + lo; 2^32 = 225 (mod 65521).
			hi = len2
			hi >>= 32
			// Reduce hi (< 2^32) mod 65521
			rem = hi
			rem >>= 16
			hi &= 0xffff
			tmp = rem
			tmp <<= 4
			tmp -= rem
			hi += tmp

			rem = hi
			rem >>= 16
			hi &= 0xffff
			tmp = rem
			tmp <<= 4
			tmp -= rem
			hi += tmp

			tmp = 65521
			if hi >=u tmp then
				hi -= tmp
			end

			// hi *= 225 (15 * 15)
			tmp = hi
			tmp <<= 4
			tmp -= hi
			hi = tmp
			hi <<= 4
			hi -= tmp

			// rem = (len2 & 0xffffffff) + hi
			rem:32 = len2:32
			rem += hi

			// Reduce rem (< 2^33) mod 65521
			hi = rem
			hi >>= 16
			rem &= 0xffff
			tmp = hi
			tmp <<= 4
			tmp -= hi
			rem += tmp

			hi = rem
			hi >>= 16
			rem &= 0xffff
			tmp = hi
			tmp <<= 4
			tmp -= hi
			rem += tmp

			tmp = 65521
			if rem >=u tmp then
				rem -= tmp
			end

			// sum1 = adler1 & 0xffff
			sum1 = adler1
			sum1 &= 0xffff

			// sum2 = (rem * sum1) % 65521
			sum2 = rem
			sum2 *= sum1

			hi = sum2
			hi >>= 16
			sum2 &= 0xffff
			tmp = hi
			tmp <<= 4
			tmp -= hi
			sum2 += tmp

			hi = sum2
			hi >>= 16
			sum2 &= 0xffff
			tmp = hi
			tmp <<= 4
			tmp -= hi
			sum2 += tmp

			tmp = 65521
			if sum2 >=u tmp then
				sum2 -= tmp
			end

			// sum1 += (adler2 & 0xffff) + 65520
			tmp = adler2
			tmp &= 0xffff
			sum1 += tmp
			tmp = 65520
			sum1 += tmp

			// sum2 += ((adler1 >> 16) & 0xffff) + ((adler2 >> 16) & 0xffff) + 65521 - rem
			tmp = adler1
			tmp >>= 16
			tmp &= 0xffff
			sum2 += tmp

			tmp = adler2
			tmp >>= 16
			tmp &= 0xffff
			sum2 += tmp

			tmp = 65521
			sum2 += tmp
			sum2 -= rem

			// Final conditional reductions
			hi = tmp
			hi <<= 1
			if sum1 >=u hi then
				sum1 -= hi
			end
			if sum1 >=u tmp then
				sum1 -= tmp
			end

			if sum2 >=u hi then
				sum2 -= hi
			end
			if sum2 >=u hi then
				sum2 -= hi
			end
			if sum2 >=u tmp then
				sum2 -= tmp
			end

			sum2 <<= 16
			sum2 |= sum1
			rv:32 = sum2:32
		end
	end
	ret
end
