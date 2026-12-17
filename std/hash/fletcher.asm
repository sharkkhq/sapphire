// std/hash/fletcher.asm — Layer 1: Fletcher-16, Fletcher-32, and Fletcher-64 Checksums
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

// hydro: function fletcher16_update(state: u16, src: *const u8, len: usize): u16
contract fletcher16_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function fletcher16(src: *const u8, len: usize): u16
contract fletcher16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function fletcher32_update(state: u32, src: *const u8, len: usize): u32
contract fletcher32_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function fletcher32(src: *const u8, len: usize): u32
contract fletcher32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function fletcher64_update(state: u64, src: *const u8, len: usize): u64
contract fletcher64_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function fletcher64(src: *const u8, len: usize): u64
contract fletcher64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

region text, align=16
fletcher16_update:
	frame save abi.s0, abi.s1 align 16
		do
			let in_st @ abi.arg0, src @ abi.arg1, len @ abi.arg2
			let sum1 @ abi.s0, sum2 @ abi.s1
			let chunk @ abi.arg3, tmp @ abi.t0, hi @ abi.t1
			let rv @ abi.ret0

			sum1 = in_st
			sum1 &= 0xff
			sum2 = in_st
			sum2 >>= 8
			sum2 &= 0xff

			while len >u 0 do
				chunk = len
				if chunk >u 4095 then
					chunk = 4095
				end
				len -= chunk

				repeat
					tmp = mem8[src]
					sum1 += tmp
					sum2 += sum1
					src += 1
					chunk -= 1
				until chunk == 0

				// Fold sum1 (< 2^31) mod 255
				hi = sum1
				hi >>= 16
				sum1 &= 0xffff
				sum1 += hi
				hi = sum1
				hi >>= 8
				sum1 &= 0xff
				sum1 += hi
				hi = sum1
				hi >>= 8
				sum1 &= 0xff
				sum1 += hi
				if sum1 >=u 255 then
					sum1 -= 255
				end

				// Fold sum2 (< 2^31) mod 255
				hi = sum2
				hi >>= 16
				sum2 &= 0xffff
				sum2 += hi
				hi = sum2
				hi >>= 8
				sum2 &= 0xff
				sum2 += hi
				hi = sum2
				hi >>= 8
				sum2 &= 0xff
				sum2 += hi
				if sum2 >=u 255 then
					sum2 -= 255
				end
			end

			sum2 <<= 8
			sum2 |= sum1
			rv = sum2
		end
	end
	ret

fletcher16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		a0 = 0
		tail_invoke fletcher16_update
	end

fletcher32_update:
	frame save abi.s0, abi.s1, abi.s2 align 16
		do
			let in_st @ abi.arg0, src @ abi.arg1, len @ abi.arg2
			let sum1 @ abi.s0, sum2 @ abi.s1, tail @ abi.s2
			let words @ abi.arg3, tmp @ abi.t0, chunk @ abi.t1
			let rv @ abi.ret0

			sum1 = in_st
			sum1 &= 0xffff
			sum2 = in_st
			sum2 >>= 16
			sum2 &= 0xffff

			tail = len
			tail &= 1
			words = len
			words >>= 1

			while words >u 0 do
				chunk = words
				if chunk >u 359 then
					chunk = 359
				end
				words -= chunk

				repeat
					tmp = mem16[src]
					sum1 += tmp
					sum2 += sum1
					src += 2
					chunk -= 1
				until chunk == 0

				// Fold sum1 (< 2^32) mod 65535
				tmp = sum1
				tmp >>= 16
				sum1 &= 0xffff
				sum1 += tmp
				tmp = sum1
				tmp >>= 16
				sum1 &= 0xffff
				sum1 += tmp
				tmp = 65535
				if sum1 >=u tmp then
					sum1 -= tmp
				end

				// Fold sum2 (< 2^32) mod 65535
				tmp = sum2
				tmp >>= 16
				sum2 &= 0xffff
				sum2 += tmp
				tmp = sum2
				tmp >>= 16
				sum2 &= 0xffff
				sum2 += tmp
				tmp = 65535
				if sum2 >=u tmp then
					sum2 -= tmp
				end
			end

			// Handle odd trailing byte (zero-padded little-endian u16)
			if tail ~= 0 then
				tmp = mem8[src]
				sum1 += tmp
				sum2 += sum1

				tmp = sum1
				tmp >>= 16
				sum1 &= 0xffff
				sum1 += tmp
				tmp = 65535
				if sum1 >=u tmp then
					sum1 -= tmp
				end

				tmp = sum2
				tmp >>= 16
				sum2 &= 0xffff
				sum2 += tmp
				tmp = 65535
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

fletcher32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		a0 = 0
		tail_invoke fletcher32_update
	end

fletcher64_update:
	frame save abi.s0, abi.s1, abi.s2, abi.s3 align 16
		do
			let in_st @ abi.arg0, src @ abi.arg1, len @ abi.arg2
			let sum1 @ abi.s0, sum2 @ abi.s1, tail @ abi.s2, mask32 @ abi.s3
			let words @ abi.arg3, tmp @ abi.t0, chunk @ abi.t1
			let rv @ abi.ret0

			mask32 = 1
			mask32 <<= 32
			mask32 -= 1

			sum1 = in_st
			sum1 &= mask32
			sum2 = in_st
			sum2 >>= 32

			tail = len
			tail &= 3
			words = len
			words >>= 2

			while words >u 0 do
				chunk = words
				tmp = 32768
				if chunk >u tmp then
					chunk = tmp
				end
				words -= chunk

				repeat
					tmp = mem32[src]
					sum1 += tmp
					sum2 += sum1
					src += 4
					chunk -= 1
				until chunk == 0

				// Fold sum1 (< 2^62) mod 0xffffffff
				tmp = sum1
				tmp >>= 32
				sum1 &= mask32
				sum1 += tmp
				tmp = sum1
				tmp >>= 32
				sum1 &= mask32
				sum1 += tmp
				if sum1 >=u mask32 then
					sum1 -= mask32
				end

				// Fold sum2 (< 2^62) mod 0xffffffff
				tmp = sum2
				tmp >>= 32
				sum2 &= mask32
				sum2 += tmp
				tmp = sum2
				tmp >>= 32
				sum2 &= mask32
				sum2 += tmp
				if sum2 >=u mask32 then
					sum2 -= mask32
				end
			end

			// Handle 1..3 trailing bytes (zero-padded little-endian u32)
			if tail ~= 0 then
				chunk = mem8[src]
				if tail >=u 2 then
					tmp = mem8[src + 1]
					tmp <<= 8
					chunk |= tmp
				end
				if tail >=u 3 then
					tmp = mem8[src + 2]
					tmp <<= 16
					chunk |= tmp
				end

				sum1 += chunk
				sum2 += sum1

				tmp = sum1
				tmp >>= 32
				sum1 &= mask32
				sum1 += tmp
				if sum1 >=u mask32 then
					sum1 -= mask32
				end

				tmp = sum2
				tmp >>= 32
				sum2 &= mask32
				sum2 += tmp
				if sum2 >=u mask32 then
					sum2 -= mask32
				end
			end

			sum2 <<= 32
			sum2 |= sum1
			rv = sum2
		end
	end
	ret

fletcher64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		a0 = 0
		tail_invoke fletcher64_update
	end
end
