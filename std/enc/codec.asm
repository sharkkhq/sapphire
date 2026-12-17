// std/enc/codec.asm — Layer 1: Freestanding Hex, Base64 (RFC 4648), and UTF-8 (RFC 3629)
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Regions: rodata, text

module_version 1, 0, 0

// ============================================================================
// Contracts (Unified Portable 6-ABI)
// ============================================================================

// hydro: function hex_encode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract hex_encode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function hex_decode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract hex_decode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function base64_encode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract base64_encode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function base64_decode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract base64_decode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function utf8_decode_next(src: *const u8, len: usize): (u32, usize)
contract utf8_decode_next
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function utf8_validate(src: *const u8, len: usize): bool
contract utf8_validate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Read-Only Lookup Tables
// ============================================================================
region rodata, align=16

hex_digits:
	byte "0123456789abcdef"
	assert $ - hex_digits == 16

hex_dec_tbl:
	fill 48, 0xFF
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9
	fill 7, 0xFF
	byte 10, 11, 12, 13, 14, 15
	fill 26, 0xFF
	byte 10, 11, 12, 13, 14, 15
	fill 153, 0xFF
	assert $ - hex_dec_tbl == 256

b64_enc_tbl:
	byte "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	assert $ - b64_enc_tbl == 64

b64_dec_tbl:
	fill 43, 0xFF
	byte 62                         // '+' (43)
	fill 3, 0xFF
	byte 63                         // '/' (47)
	byte 52, 53, 54, 55, 56, 57, 58, 59, 60, 61 // '0'..'9' (48..57)
	fill 7, 0xFF                    // 58..64 ('=' is 61, checked explicitly)
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25 // 'A'..'Z' (65..90)
	fill 6, 0xFF                    // 91..96
	byte 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51 // 'a'..'z' (97..122)
	fill 133, 0xFF                  // 123..255
	assert $ - b64_dec_tbl == 256

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Lowercase hex encode: src[0..len) -> dst[0..len*2), returns (written, 1) or (0, 0)
hex_encode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
		let src @ abi.s0, dst @ abi.s1, len @ abi.s2, tbl @ abi.s3
		let idx @ abi.t0, out @ abi.t1
		let b @ abi.arg0, hi @ abi.arg1, lo @ abi.arg2, ch_v @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		// Overflow-safe capacity check: len <= dst_cap >> 1
		idx = cap_in
		idx >>= 1
		if len_in >u idx then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3
			src = src_in
			dst = dst_in
			len = len_in
			addr.near @tbl, hex_digits
			idx = 0
			out = 0
			while idx <u len do
				b = mem8[src + idx]
				hi = b
				hi >>= 4
				lo = b
				lo &= 15
				ch_v = mem8[tbl + hi]
				mem8[dst + out] = ch_v
				out += 1
				ch_v = mem8[tbl + lo]
				mem8[dst + out] = ch_v
				out += 1
				idx += 1
			end
			r0 = out
			r1 = 1
		end
		ret
	end

// Hex decode: src[0..len) -> dst[0..len/2), rejects odd length or non-hex bytes
hex_decode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
		let src @ abi.s0, dst @ abi.s1, len @ abi.s2, tbl @ abi.s3
		let idx @ abi.t0, out @ abi.t1
		let c0 @ abi.arg0, c1 @ abi.arg1, hi @ abi.arg2, lo @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		// Reject odd length
		idx = len_in
		idx &= 1
		if idx ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end

		// Check output capacity
		idx = len_in
		idx >>= 1
		if idx >u cap_in then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3
			src = src_in
			dst = dst_in
			len = len_in
			addr.near @tbl, hex_dec_tbl
			idx = 0
			out = 0
			while idx <u len do
				c0 = mem8[src + idx]
				c1 = idx
				c1 += 1
				c1 = mem8[src + c1]
				hi = mem8[tbl + c0]
				lo = mem8[tbl + c1]
				c0 = hi
				c0 |= lo
				if c0 >=u 16 then
					break
				end
				hi <<= 4
				hi |= lo
				mem8[dst + out] = hi
				out += 1
				idx += 2
			end
			if idx ~= len then
				r0 = 0
				r1 = 0
			else
				r0 = out
				r1 = 1
			end
		end
		ret
	end

// RFC 4648 Base64 encode with '=' padding -> (written, 1) or (0, 0)
base64_encode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
		let src @ abi.s0, dst @ abi.s1, rem @ abi.s2, rem_cap @ abi.s3, tbl @ abi.s4
		let in0 @ abi.arg0, in1 @ abi.arg1, in2 @ abi.arg2, acc @ abi.arg3
		let idx @ abi.t0, ch_v @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if len_in == 0 then
			r0 = 0
			r1 = 1
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_v: u64)
			src = src_in
			dst = dst_in
			rem = len_in
			rem_cap = cap_in
			idx = 0
			mem64[stack + frame.out_v] = idx
			addr.near @tbl, b64_enc_tbl

			while rem >=u 3 do
				if rem_cap <u 4 then
					goto .b64e_fail
				end
				in0 = mem8[src]
				in1 = mem8[src + 1]
				in2 = mem8[src + 2]
				acc = in0
				acc <<= 16
				in1 <<= 8
				acc |= in1
				acc |= in2

				idx = acc
				idx >>= 18
				idx &= 63
				ch_v = mem8[tbl + idx]
				mem8[dst] = ch_v

				idx = acc
				idx >>= 12
				idx &= 63
				ch_v = mem8[tbl + idx]
				mem8[dst + 1] = ch_v

				idx = acc
				idx >>= 6
				idx &= 63
				ch_v = mem8[tbl + idx]
				mem8[dst + 2] = ch_v

				idx = acc
				idx &= 63
				ch_v = mem8[tbl + idx]
				mem8[dst + 3] = ch_v

				src += 3
				dst += 4
				idx = mem64[stack + frame.out_v]
				idx += 4
				mem64[stack + frame.out_v] = idx
				rem -= 3
				rem_cap -= 4
			end

			if rem == 1 then
				if rem_cap <u 4 then
					goto .b64e_fail
				end
				in0 = mem8[src]
				idx = in0
				idx >>= 2
				ch_v = mem8[tbl + idx]
				mem8[dst] = ch_v

				idx = in0
				idx &= 3
				idx <<= 4
				ch_v = mem8[tbl + idx]
				mem8[dst + 1] = ch_v

				ch_v = '='
				mem8[dst + 2] = ch_v
				mem8[dst + 3] = ch_v
				idx = mem64[stack + frame.out_v]
				idx += 4
				mem64[stack + frame.out_v] = idx
			elseif rem == 2 then
				if rem_cap <u 4 then
					goto .b64e_fail
				end
				in0 = mem8[src]
				in1 = mem8[src + 1]

				idx = in0
				idx >>= 2
				ch_v = mem8[tbl + idx]
				mem8[dst] = ch_v

				idx = in0
				idx &= 3
				idx <<= 4
				acc = in1
				acc >>= 4
				idx |= acc
				ch_v = mem8[tbl + idx]
				mem8[dst + 1] = ch_v

				idx = in1
				idx &= 15
				idx <<= 2
				ch_v = mem8[tbl + idx]
				mem8[dst + 2] = ch_v

				ch_v = '='
				mem8[dst + 3] = ch_v
				idx = mem64[stack + frame.out_v]
				idx += 4
				mem64[stack + frame.out_v] = idx
			end

			r0 = mem64[stack + frame.out_v]
			r1 = 1
			goto .b64e_done

			.b64e_fail:
			r0 = 0
			r1 = 0
			.b64e_done:
		end
		ret
	end

// Strict RFC 4648 Base64 decode -> (written, 1) or (0, 0)
base64_decode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
		let src @ abi.s0, dst @ abi.s1, rem @ abi.s2, rem_cap @ abi.s3, tbl @ abi.s4
		let dv0 @ abi.arg0, dv1 @ abi.arg1, c2 @ abi.arg2, c3 @ abi.arg3
		let dv2 @ abi.t0, dv3 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if len_in == 0 then
			r0 = 0
			r1 = 1
			ret
		end

		// Length must be a multiple of 4
		dv2 = len_in
		dv2 &= 3
		if dv2 ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_v: u64)
			src = src_in
			dst = dst_in
			rem = len_in
			rem_cap = cap_in
			dv2 = 0
			mem64[stack + frame.out_v] = dv2
			addr.near @tbl, b64_dec_tbl

			while rem ~= 0 do
				dv0 = mem8[src]
				dv1 = mem8[src + 1]
				c2 = mem8[src + 2]
				c3 = mem8[src + 3]

				dv0 = mem8[tbl + dv0]
				dv1 = mem8[tbl + dv1]
				if dv0 >=u 64 then
					break
				end
				if dv1 >=u 64 then
					break
				end

				if c2 == '=' then
					// Must be final quartet and c3 must also be '='
					if rem ~= 4 then
						break
					end
					if c3 ~= '=' then
						break
					end
					// Trailing 4 pad bits of dv1 must be zero
					dv2 = dv1
					dv2 &= 15
					if dv2 ~= 0 then
						break
					end
					if rem_cap <u 1 then
						break
					end
					dv0 <<= 2
					dv1 >>= 4
					dv0 |= dv1
					mem8[dst] = dv0
					dv2 = mem64[stack + frame.out_v]
					dv2 += 1
					mem64[stack + frame.out_v] = dv2
					rem -= 4
					break
				else
					dv2 = mem8[tbl + c2]
					if dv2 >=u 64 then
						break
					end
					if c3 == '=' then
						// Must be final quartet
						if rem ~= 4 then
							break
						end
						// Trailing 2 pad bits of dv2 must be zero
						dv3 = dv2
						dv3 &= 3
						if dv3 ~= 0 then
							break
						end
						if rem_cap <u 2 then
							break
						end
						dv0 <<= 2
						dv3 = dv1
						dv3 >>= 4
						dv0 |= dv3
						mem8[dst] = dv0

						dv1 &= 15
						dv1 <<= 4
						dv2 >>= 2
						dv1 |= dv2
						mem8[dst + 1] = dv1

						dv2 = mem64[stack + frame.out_v]
						dv2 += 2
						mem64[stack + frame.out_v] = dv2
						rem -= 4
						break
					else
						dv3 = mem8[tbl + c3]
						if dv3 >=u 64 then
							break
						end
						if rem_cap <u 3 then
							break
						end
						dv0 <<= 2
						c2 = dv1
						c2 >>= 4
						dv0 |= c2
						mem8[dst] = dv0

						c2 = dv1
						c2 &= 15
						c2 <<= 4
						c3 = dv2
						c3 >>= 2
						c2 |= c3
						mem8[dst + 1] = c2

						c2 = dv2
						c2 &= 3
						c2 <<= 6
						c2 |= dv3
						mem8[dst + 2] = c2

						src += 4
						dst += 3
						dv2 = mem64[stack + frame.out_v]
						dv2 += 3
						mem64[stack + frame.out_v] = dv2
						rem -= 4
						rem_cap -= 3
					end
				end
			end

			if rem ~= 0 then
				r0 = 0
				r1 = 0
			else
				r0 = mem64[stack + frame.out_v]
				r1 = 1
			end
		end
		ret
	end

// Strict RFC 3629 UTF-8 next codepoint decoder -> (codepoint, bytes_consumed) or (0xFFFD, 0)
utf8_decode_next:
	do
		let src @ abi.arg0, len @ abi.arg1
		let ub0 @ abi.arg2, ub1 @ abi.arg3
		let cp @ abi.t0, tmp @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if len == 0 then
			r0 = 0xFFFD
			r1 = 0
			ret
		end

		ub0 = mem8[src]
		// 1-byte ASCII: 0x00..0x7F
		if ub0 <u 0x80 then
			r0 = ub0
			r1 = 1
			ret
		end

		// 2-byte: 0xC2..0xDF, 0x80..0xBF
		if ub0 >=u 0xC2 then
			if ub0 <=u 0xDF then
				if len <u 2 then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				ub1 = mem8[src + 1]
				if ub1 <u 0x80 then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				if ub1 >u 0xBF then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				cp = ub0
				cp &= 0x1F
				cp <<= 6
				tmp = ub1
				tmp &= 0x3F
				cp |= tmp
				r0 = cp
				r1 = 2
				ret
			end
		end

		// 3-byte: 0xE0..0xEF
		if ub0 >=u 0xE0 then
			if ub0 <=u 0xEF then
				if len <u 3 then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				ub1 = mem8[src + 1]
				if ub0 == 0xE0 then
					// Reject overlong (< U+0800): ub1 must be 0xA0..0xBF
					if ub1 <u 0xA0 then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
					if ub1 >u 0xBF then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
				elseif ub0 == 0xED then
					// Reject UTF-16 surrogates (U+D800..U+DFFF): ub1 must be 0x80..0x9F
					if ub1 <u 0x80 then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
					if ub1 >u 0x9F then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
				else
					if ub1 <u 0x80 then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
					if ub1 >u 0xBF then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
				end
				tmp = mem8[src + 2]
				if tmp <u 0x80 then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				if tmp >u 0xBF then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				cp = ub0
				cp &= 0x0F
				cp <<= 12
				ub1 &= 0x3F
				ub1 <<= 6
				cp |= ub1
				tmp &= 0x3F
				cp |= tmp
				r0 = cp
				r1 = 3
				ret
			end
		end

		// 4-byte: 0xF0..0xF4
		if ub0 >=u 0xF0 then
			if ub0 <=u 0xF4 then
				if len <u 4 then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				ub1 = mem8[src + 1]
				if ub0 == 0xF0 then
					// Reject overlong (< U+10000): ub1 must be 0x90..0xBF
					if ub1 <u 0x90 then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
					if ub1 >u 0xBF then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
				elseif ub0 == 0xF4 then
					// Reject > U+10FFFF: ub1 must be 0x80..0x8F
					if ub1 <u 0x80 then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
					if ub1 >u 0x8F then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
				else
					if ub1 <u 0x80 then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
					if ub1 >u 0xBF then
						r0 = 0xFFFD
						r1 = 0
						ret
					end
				end
				cp = ub0
				cp &= 0x07
				cp <<= 18
				ub1 &= 0x3F
				ub1 <<= 12
				cp |= ub1
				tmp = mem8[src + 2]
				if tmp <u 0x80 then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				if tmp >u 0xBF then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				tmp &= 0x3F
				tmp <<= 6
				cp |= tmp
				tmp = mem8[src + 3]
				if tmp <u 0x80 then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				if tmp >u 0xBF then
					r0 = 0xFFFD
					r1 = 0
					ret
				end
				tmp &= 0x3F
				cp |= tmp
				r0 = cp
				r1 = 4
				ret
			end
		end

		// Invalid lead byte (0x80..0xC1, 0xF5..0xFF)
		r0 = 0xFFFD
		r1 = 0
		ret
	end

// Strict RFC 3629 UTF-8 validator -> 1 if valid, 0 otherwise
utf8_validate:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1
		let ptr @ abi.s0, rem @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let consumed @ abi.ret1, r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			ptr = src_in
			rem = len_in
			while rem ~= 0 do
				a0 = ptr
				a1 = rem
				invoke utf8_decode_next
				if consumed == 0 then
					break
				end
				ptr += consumed
				rem -= consumed
			end
			if rem == 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end
end
