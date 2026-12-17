// std/hash/checksum.asm — Layer 1: BSD16, SysV, Luhn, Verhoeff, Damm, and Pearson Checksums
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: rodata, text

module_version 1, 0, 0

// hydro: function bsd16(src: *const u8, len: usize): u16
contract bsd16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function sysv(src: *const u8, len: usize): u16
contract sysv
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function luhn_check(digits: *const u8, len: usize): bool
contract luhn_check
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function luhn_digit(digits: *const u8, len: usize): i32
contract luhn_digit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function verhoeff_check(digits: *const u8, len: usize): bool
contract verhoeff_check
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function verhoeff_digit(digits: *const u8, len: usize): i32
contract verhoeff_digit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function damm_check(digits: *const u8, len: usize): bool
contract damm_check
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function damm_digit(digits: *const u8, len: usize): i32
contract damm_digit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pearson8(src: *const u8, len: usize): u8
contract pearson8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pearson64(src: *const u8, len: usize): u64
contract pearson64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

region rodata, align=16
_verhoeff_d:
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9
	byte 1, 2, 3, 4, 0, 6, 7, 8, 9, 5
	byte 2, 3, 4, 0, 1, 7, 8, 9, 5, 6
	byte 3, 4, 0, 1, 2, 8, 9, 5, 6, 7
	byte 4, 0, 1, 2, 3, 9, 5, 6, 7, 8
	byte 5, 9, 8, 7, 6, 0, 4, 3, 2, 1
	byte 6, 5, 9, 8, 7, 1, 0, 4, 3, 2
	byte 7, 6, 5, 9, 8, 2, 1, 0, 4, 3
	byte 8, 7, 6, 5, 9, 3, 2, 1, 0, 4
	byte 9, 8, 7, 6, 5, 4, 3, 2, 1, 0

_verhoeff_p:
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9
	byte 1, 5, 7, 6, 2, 8, 3, 0, 9, 4
	byte 5, 8, 0, 3, 7, 9, 6, 1, 4, 2
	byte 8, 9, 1, 6, 0, 4, 3, 5, 2, 7
	byte 9, 4, 5, 3, 1, 2, 6, 8, 7, 0
	byte 4, 2, 8, 6, 5, 7, 3, 9, 0, 1
	byte 2, 7, 9, 3, 8, 0, 6, 4, 1, 5
	byte 7, 0, 4, 6, 9, 1, 3, 2, 5, 8

_verhoeff_inv:
	byte 0, 4, 3, 2, 1, 5, 6, 7, 8, 9

_damm_tbl:
	byte 0, 3, 1, 7, 5, 9, 8, 6, 4, 2
	byte 7, 0, 9, 2, 1, 5, 4, 8, 6, 3
	byte 4, 2, 0, 6, 8, 7, 1, 3, 5, 9
	byte 1, 7, 5, 0, 9, 8, 3, 4, 2, 6
	byte 6, 1, 2, 3, 0, 4, 5, 9, 7, 8
	byte 3, 6, 7, 4, 2, 0, 9, 5, 8, 1
	byte 5, 8, 6, 9, 7, 2, 0, 1, 3, 4
	byte 8, 9, 4, 5, 3, 6, 2, 0, 1, 7
	byte 9, 4, 3, 8, 6, 1, 7, 2, 0, 5
	byte 2, 5, 8, 1, 4, 3, 6, 7, 9, 0

	// RFC 3074 / Pearson (1990) 256-byte permutation table
_pearson_tbl:
	byte 98, 6, 85, 150, 36, 23, 112, 164, 135, 207, 169, 5, 26, 64, 165, 219
	byte 61, 20, 68, 89, 130, 63, 52, 102, 24, 229, 132, 245, 80, 216, 195, 115
	byte 90, 168, 156, 203, 177, 120, 2, 190, 188, 7, 100, 185, 174, 243, 162, 10
	byte 237, 18, 253, 225, 8, 208, 172, 244, 255, 126, 101, 79, 145, 235, 228, 121
	byte 123, 251, 67, 250, 161, 0, 107, 97, 241, 111, 181, 82, 249, 33, 69, 55
	byte 59, 153, 29, 9, 213, 167, 84, 93, 30, 46, 94, 75, 151, 114, 73, 222
	byte 197, 96, 210, 45, 16, 227, 248, 202, 51, 152, 252, 125, 81, 206, 215, 186
	byte 39, 158, 178, 187, 131, 136, 1, 49, 50, 17, 141, 91, 47, 129, 60, 99
	byte 154, 35, 86, 171, 105, 34, 38, 200, 147, 58, 77, 118, 173, 246, 76, 254
	byte 133, 232, 196, 144, 198, 124, 53, 4, 108, 74, 223, 234, 134, 230, 157, 139
	byte 189, 205, 199, 128, 176, 19, 211, 236, 127, 192, 231, 70, 233, 88, 146, 44
	byte 183, 201, 22, 83, 13, 214, 116, 109, 159, 32, 95, 226, 140, 220, 57, 12
	byte 221, 31, 209, 182, 143, 92, 149, 184, 148, 62, 113, 65, 37, 27, 106, 166
	byte 3, 14, 204, 72, 21, 41, 56, 66, 28, 193, 40, 217, 25, 54, 179, 117
	byte 238, 87, 240, 155, 180, 170, 242, 212, 191, 163, 78, 218, 137, 194, 175, 110
	byte 43, 119, 224, 71, 122, 142, 42, 160, 104, 48, 247, 103, 15, 11, 138, 239
end

region text, align=16
bsd16:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let src @ abi.arg2, csum @ abi.arg3
		let bit @ abi.t0, bv @ abi.t1
		let rv @ abi.ret0

		src = in_src
		csum = 0
		while len >u 0 do
			bit = csum
			bit &= 1
			bit <<= 15
			csum >>= 1
			csum |= bit
			bv = mem8[src]
			csum += bv
			csum &= 0xffff
			src += 1
			len -= 1
		end
		rv = csum
		ret
	end

sysv:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let src @ abi.arg2, acc @ abi.arg3
		let tmp @ abi.t0, bv @ abi.t1
		let rv @ abi.ret0

		src = in_src
		acc = 0
		while len >u 0 do
			bv = mem8[src]
			acc:32 += bv:32
			src += 1
			len -= 1
		end
		tmp = acc
		tmp >>= 16
		acc &= 0xffff
		acc += tmp
		tmp = acc
		tmp >>= 16
		acc &= 0xffff
		acc += tmp
		rv = acc
		ret
	end

luhn_check:
	do
		let in_ptr @ abi.arg0, len @ abi.arg1
		let ptr @ abi.arg2, acc @ abi.arg3
		let par @ abi.t0, dig @ abi.t1
		let rv @ abi.ret0

		ptr = in_ptr
		if len == 0 then
			rv = 0
			ret
		end

		acc = 0
		par = 0
		while len >u 0 do
			len -= 1
			dig = mem8[ptr + len]
			if dig <u 48 then
				rv = 0
				ret
			end
			if dig >u 57 then
				rv = 0
				ret
			end
			dig -= 48
			if par ~= 0 then
				dig <<= 1
				if dig >u 9 then
					dig -= 9
				end
			end
			acc += dig
			if acc >=u 10 then
				acc -= 10
			end
			par ~= 1
		end

		if acc == 0 then
			rv = 1
		else
			rv = 0
		end
		ret
	end

luhn_digit:
	do
		let in_ptr @ abi.arg0, len @ abi.arg1
		let ptr @ abi.arg2, acc @ abi.arg3
		let par @ abi.t0, dig @ abi.t1
		let rv @ abi.ret0

		ptr = in_ptr
		if len == 0 then
			rv = 0
			rv -= 1
			ret
		end

		acc = 0
		par = 1
		while len >u 0 do
			len -= 1
			dig = mem8[ptr + len]
			if dig <u 48 then
				rv = 0
				rv -= 1
				ret
			end
			if dig >u 57 then
				rv = 0
				rv -= 1
				ret
			end
			dig -= 48
			if par ~= 0 then
				dig <<= 1
				if dig >u 9 then
					dig -= 9
				end
			end
			acc += dig
			if acc >=u 10 then
				acc -= 10
			end
			par ~= 1
		end

		if acc == 0 then
			rv = 0
		else
			rv = 10
			rv -= acc
		end
		ret
	end

verhoeff_check:
	frame save abi.s0, abi.s1, abi.s2 align 16
		do
			let in_ptr @ abi.arg0, len @ abi.arg1
			let ptr @ abi.s0, d_tbl @ abi.s1, p_tbl @ abi.s2
			let state_c @ abi.arg2, pos @ abi.arg3
			let dig @ abi.t0, idx @ abi.t1
			let rv @ abi.ret0

			ptr = in_ptr
			if len == 0 then
				rv = 0
				goto _vc_done
			end

			addr.near @d_tbl, _verhoeff_d
			addr.near @p_tbl, _verhoeff_p
			state_c = 0
			pos = 0

			while len >u 0 do
				len -= 1
				dig = mem8[ptr + len]
				if dig <u 48 then
					rv = 0
					goto _vc_done
				end
				if dig >u 57 then
					rv = 0
					goto _vc_done
				end
				dig -= 48

				// idx = (pos & 7) * 10 + dig
				idx = pos
				idx &= 7
				rv = idx
				idx <<= 2
				idx += rv
				idx <<= 1
				idx += dig
				dig = mem8[p_tbl + idx]

				// idx = state_c * 10 + dig
				idx = state_c
				idx <<= 2
				idx += state_c
				idx <<= 1
				idx += dig
				state_c = mem8[d_tbl + idx]

				pos += 1
			end

			if state_c == 0 then
				rv = 1
			else
				rv = 0
			end
		_vc_done:
		end
	end
	ret

verhoeff_digit:
	frame save abi.s0, abi.s1, abi.s2 align 16
		do
			let in_ptr @ abi.arg0, len @ abi.arg1
			let ptr @ abi.s0, d_tbl @ abi.s1, p_tbl @ abi.s2
			let state_c @ abi.arg2, pos @ abi.arg3
			let dig @ abi.t0, idx @ abi.t1
			let rv @ abi.ret0

			ptr = in_ptr
			if len == 0 then
				rv = 0
				rv -= 1
				goto _vd_done
			end

			addr.near @d_tbl, _verhoeff_d
			addr.near @p_tbl, _verhoeff_p
			state_c = 0
			pos = 1

			while len >u 0 do
				len -= 1
				dig = mem8[ptr + len]
				if dig <u 48 then
					rv = 0
					rv -= 1
					goto _vd_done
				end
				if dig >u 57 then
					rv = 0
					rv -= 1
					goto _vd_done
				end
				dig -= 48

				// idx = (pos & 7) * 10 + dig
				idx = pos
				idx &= 7
				rv = idx
				idx <<= 2
				idx += rv
				idx <<= 1
				idx += dig
				dig = mem8[p_tbl + idx]

				// idx = state_c * 10 + dig
				idx = state_c
				idx <<= 2
				idx += state_c
				idx <<= 1
				idx += dig
				state_c = mem8[d_tbl + idx]

				pos += 1
			end

			addr.near @p_tbl, _verhoeff_inv
			rv = mem8[p_tbl + state_c]
		_vd_done:
		end
	end
	ret

damm_check:
	do
		let in_ptr @ abi.arg0, len @ abi.arg1
		let ptr @ abi.arg2, tbl @ abi.arg3
		let interim @ abi.t0, dig @ abi.t1
		let rv @ abi.ret0

		ptr = in_ptr
		if len == 0 then
			rv = 0
			ret
		end

		addr.near @tbl, _damm_tbl
		interim = 0
		while len >u 0 do
			dig = mem8[ptr]
			if dig <u 48 then
				rv = 0
				ret
			end
			if dig >u 57 then
				rv = 0
				ret
			end
			dig -= 48

			// interim = tbl[interim * 10 + dig]
			rv = interim
			rv <<= 2
			rv += interim
			rv <<= 1
			rv += dig
			interim = mem8[tbl + rv]

			ptr += 1
			len -= 1
		end

		if interim == 0 then
			rv = 1
		else
			rv = 0
		end
		ret
	end

damm_digit:
	do
		let in_ptr @ abi.arg0, len @ abi.arg1
		let ptr @ abi.arg2, tbl @ abi.arg3
		let interim @ abi.t0, dig @ abi.t1
		let rv @ abi.ret0

		ptr = in_ptr
		if len == 0 then
			rv = 0
			rv -= 1
			ret
		end

		addr.near @tbl, _damm_tbl
		interim = 0
		while len >u 0 do
			dig = mem8[ptr]
			if dig <u 48 then
				rv = 0
				rv -= 1
				ret
			end
			if dig >u 57 then
				rv = 0
				rv -= 1
				ret
			end
			dig -= 48

			rv = interim
			rv <<= 2
			rv += interim
			rv <<= 1
			rv += dig
			interim = mem8[tbl + rv]

			ptr += 1
			len -= 1
		end

		rv = interim
		ret
	end

pearson8:
	do
		let in_src @ abi.arg0, len @ abi.arg1
		let src @ abi.arg2, tbl @ abi.arg3
		let acc @ abi.t0, bv @ abi.t1
		let rv @ abi.ret0

		src = in_src
		addr.near @tbl, _pearson_tbl
		acc = 0
		while len >u 0 do
			bv = mem8[src]
			acc ~= bv
			acc = mem8[tbl + acc]
			src += 1
			len -= 1
		end
		rv = acc
		ret
	end

pearson64:
	frame save abi.s0, abi.s1, abi.s2, abi.s3 align 16
		do
			let in_src @ abi.arg0, in_len @ abi.arg1
			let src @ abi.s0, len @ abi.s1, tbl @ abi.s2, out_h @ abi.s3
			let pass @ abi.arg2, idx @ abi.arg3
			let acc @ abi.t0, bv @ abi.t1
			let rv @ abi.ret0

			src = in_src
			len = in_len
			addr.near @tbl, _pearson_tbl
			out_h = 0
			pass = 0

			while pass <u 8 do
				if len == 0 then
					acc = mem8[tbl + pass]
				else
					bv = mem8[src]
					bv += pass
					bv &= 0xff
					acc = mem8[tbl + bv]
					idx = 1
					while idx <u len do
						bv = mem8[src + idx]
						acc ~= bv
						acc = mem8[tbl + acc]
						idx += 1
					end
				end
				out_h <<= 8
				out_h |= acc
				pass += 1
			end

			rv = out_h
		end
	end
	ret
end
