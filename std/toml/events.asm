// std/toml/events.asm — Layer 1: TOML v1.0 streaming event & scalar parser
// Dependencies: std/toml/types.asm

module_version 1, 0, 0

import "types.asm" as tt


// hydro: function init(p: *TomlParser, src: *const u8, len: usize)
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function next(p: *TomlParser, ev: *TomlEvent): i64
contract next
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 384
	stack_net 0
end

// hydro: function unescape(src: *const u8, len: usize, dst: *u8, cap: usize): (usize, bool)
contract unescape
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function parse_datetime(ptr: *const u8, len: usize, out: *TomlDateTime): bool
contract parse_datetime
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _toml_scan_utf8_char
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _toml_validate_utf8_scalar
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _toml_scale_f64_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 32
	stack_net 0
end

contract _toml_scan_basic_esc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _toml_parse_key_slow
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _toml_parse_ml_str
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _toml_parse_num_or_dt
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Public & Internal Contracts — Region text_doc (6-ABI)
// ============================================================================


region text, align=16

// 256-byte character class LUT:
//   bit 0 (0x01): bare key [A-Za-z0-9_-]
//   bit 1 (0x02): val delim (' ', '\t', '\n', '\r', '#', ',', ']', '}')
//   bit 2 (0x04): comment stop (0x00..0x08, 0x0A..0x1F, 0x7F..0xFF)
//   bit 3 (0x08): hws (' ', '\t')
//   bit 4 (0x10): dec digit ('0'..'9')
//   bit 5 (0x20): hex digit ('0'..'9','A'..'F','a'..'f')
//   bit 6 (0x40): basic-str stop (0x00..0x08, 0x0A..0x1F, '"', '\\', 0x7F..0xFF)
//   bit 7 (0x80): lit-str stop (0x00..0x08, 0x0A..0x1F, '\'', 0x7F..0xFF)
align 16
_toml_lut_char:
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0x0a, 0xc6, 0xc4, 0xc4, 0xc6, 0xc4, 0xc4
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4
	byte 0x0a, 0x00, 0x40, 0x02, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x01, 0x00, 0x00
	byte 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x40, 0x02, 0x00, 0x01
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x02, 0x00, 0xc4
	fill 128, 0xc4

	align 16
_toml_lut_hex:
	fill 48, 0xff
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9
	fill 7, 0xff
	byte 10, 11, 12, 13, 14, 15
	fill 26, 0xff
	byte 10, 11, 12, 13, 14, 15
	fill 153, 0xff

	align 8
_toml_pow10_23:
	f64 1e0
	f64 1e1
	f64 1e2
	f64 1e3
	f64 1e4
	f64 1e5
	f64 1e6
	f64 1e7
	f64 1e8
	f64 1e9
	f64 1e10
	f64 1e11
	f64 1e12
	f64 1e13
	f64 1e14
	f64 1e15
	f64 1e16
	f64 1e17
	f64 1e18
	f64 1e19
	f64 1e20
	f64 1e21
	f64 1e22

_toml_pow10_tbl:
	f64 1e1
	f64 1e2
	f64 1e4
	f64 1e8
	f64 1e16
	f64 1e32
	f64 1e64
	f64 1e128
	f64 1e256

_toml_days_in_month:
	byte 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31

	align 4

	// _toml_scan_utf8_char(cur: arg0, end: arg1) -> new_cur (or 0 on invalid UTF-8)
	// Expects cur < end and mem8[cur] >= 0x80.
_toml_scan_utf8_char:
	do
		let cur @ abi.arg0, lim @ abi.arg1
		let c0 @ abi.t0, c1 @ abi.t1
		let c2 @ abi.arg2, c3 @ abi.arg3
		let res @ abi.ret0

		c0 = mem8[cur]
		if c0 <u 0xc2 then
			res = 0
			ret
		end
		if c0 <=u 0xdf then
			c2 = cur
			c2 += 2
			if c2 >u lim then
				res = 0
				ret
			end
			c1 = mem8[cur + 1]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			res := c2
			ret
		end
		if c0 <=u 0xef then
			c2 = cur
			c2 += 3
			if c2 >u lim then
				res = 0
				ret
			end
			c1 = mem8[cur + 1]
			c3 = c1
			c3 &= 0xc0
			if c3 ~= 0x80 then
				res = 0
				ret
			end
			if c0 == 0xe0 then
				if c1 <u 0xa0 then
					res = 0
					ret
				end
			elseif c0 == 0xed then
				if c1 >=u 0xa0 then
					res = 0
					ret
				end
			end
			c1 = mem8[cur + 2]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			res := c2
			ret
		end
		if c0 <=u 0xf4 then
			c2 = cur
			c2 += 4
			if c2 >u lim then
				res = 0
				ret
			end
			c1 = mem8[cur + 1]
			c3 = c1
			c3 &= 0xc0
			if c3 ~= 0x80 then
				res = 0
				ret
			end
			if c0 == 0xf0 then
				if c1 <u 0x90 then
					res = 0
					ret
				end
			elseif c0 == 0xf4 then
				if c1 >=u 0x90 then
					res = 0
					ret
				end
			end
			c1 = mem8[cur + 2]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			c1 = mem8[cur + 3]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			res := c2
			ret
		end
		res = 0
		ret
	end

// _toml_validate_utf8_scalar(ptr: arg0, len: arg1) -> 1 if valid UTF-8, 0 otherwise
_toml_validate_utf8_scalar:
	do
		let cur @ abi.arg0, lim @ abi.arg1
		let w @ abi.arg2, mask @ abi.arg3
		let c0 @ abi.t0, c1 @ abi.t1
		let res @ abi.ret0

		if lim == 0 then
			res = 1
			ret
		end
		if cur == 0 then
			res = 0
			ret
		end
		lim += cur
		movi @mask, 0x8080808080808080

		while cur <u lim do
			c0 = lim
			c0 -= cur
			if c0 >=u 8 then
				w = mem64[cur]
				c1 = w
				c1 &= mask
				if c1 == 0 then
					cur += 8
					continue
				end
			end
			c0 = mem8[cur]
			if c0 <u 0x80 then
				cur += 1
				continue
			end
			if c0 <u 0xc2 then
				res = 0
				ret
			end
			if c0 <=u 0xdf then
				w = cur
				w += 2
				if w >u lim then
					res = 0
					ret
				end
				c1 = mem8[cur + 1]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				cur = w
			elseif c0 <=u 0xef then
				w = cur
				w += 3
				if w >u lim then
					res = 0
					ret
				end
				c1 = mem8[cur + 1]
				if c1 <u 0x80 then
					res = 0
					ret
				end
				if c1 >u 0xbf then
					res = 0
					ret
				end
				if c0 == 0xe0 then
					if c1 <u 0xa0 then
						res = 0
						ret
					end
				elseif c0 == 0xed then
					if c1 >=u 0xa0 then
						res = 0
						ret
					end
				end
				c1 = mem8[cur + 2]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				cur = w
			elseif c0 <=u 0xf4 then
				w = cur
				w += 4
				if w >u lim then
					res = 0
					ret
				end
				c1 = mem8[cur + 1]
				if c1 <u 0x80 then
					res = 0
					ret
				end
				if c1 >u 0xbf then
					res = 0
					ret
				end
				if c0 == 0xf0 then
					if c1 <u 0x90 then
						res = 0
						ret
					end
				elseif c0 == 0xf4 then
					if c1 >=u 0x90 then
						res = 0
						ret
					end
				end
				c1 = mem8[cur + 2]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				c1 = mem8[cur + 3]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				cur = w
			else
				res = 0
				ret
			end
		end
		res = 1
		ret
	end

// _toml_scale_f64_bits(mant: arg0, eff_exp: arg1, neg: arg2) -> IEEE-754 f64 bits in ret0
// 6-ABI portable! Clinger 1-op exact fast path for mant < 2^53 && -22 <= exp <= 22.
_toml_scale_f64_bits:
	do
		let mant @ abi.arg0, exp @ abi.arg1, neg @ abi.arg2
		let idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if mant == 0 then
			res := neg
			res <<= 63
			ret
		end
		// Strip trailing decimal zeros when exp != 0 so e.g. 9007199254740993.0
		// reduces to (9007199254740993, exp=0) and converts in 1 exact RNE step!
		while exp ~= 0 do
			t0 = mant
			t0 &= 1
			if t0 ~= 0 then
				break
			end
			if_arch aarch64
				mov @t1, 10
				udiv @t0, @mant, @t1
				msub @idx, @t0, @t1, @mant
			elseif_arch x86_64
				push rdx
				mov rax, @mant
				xor edx, edx
				mov @t0, 10
				div @t0
				mov @idx, rdx
				pop rdx
				mov @t0, rax
			end
			if idx ~= 0 then
				break
			end
			mant = t0
			exp += 1
		end
		if exp >s 308 then
			movi @res, 0x7ff0000000000000
			if neg ~= 0 then
				movi @t0, 0x8000000000000000
				res |= t0
			end
			ret
		end
		t0 = -345
		if exp <s t0 then
			res := neg
			res <<= 63
			ret
		end

		// Convert u64 mant -> farg0 (d0 / xmm0)
		if_arch aarch64
			ucvtf d0, @mant
		elseif_arch x86_64
			test @mant, @mant
			js .u64_hi
			cvtsi2sd xmm0, @mant
			jmp .got_d0
			.u64_hi:
			mov @t0, @mant
			mov @t1, @mant
			and @t1, 1
			shr @t0, 1
			or @t0, @t1
			cvtsi2sd xmm0, @t0
			addsd xmm0, xmm0
			.got_d0:
		end

		if exp == 0 then
			goto .fin
		end

		// Clinger exact 1-op fast path: mant < 2^53 && -22 <= exp <= 22
		movi @t0, 0x0020000000000000
		if mant <u t0 then
			t0 = -22
			if exp >=s t0 then
				if exp <=s 22 then
					addr.near @t1, _toml_pow10_23
					if exp >s 0 then
						idx = exp
						idx <<= 3
						t1 += idx
						if_arch aarch64
							ldr d1, [@t1]
							fmul d0, d0, d1
						elseif_arch x86_64
							mulsd xmm0, [@t1]
						end
					else
						idx = exp
						idx = -idx
						idx <<= 3
						t1 += idx
						if_arch aarch64
							ldr d1, [@t1]
							fdiv d0, d0, d1
						elseif_arch x86_64
							divsd xmm0, [@t1]
						end
					end
					goto .fin
				end
			end
		end

		addr.near @t1, _toml_pow10_tbl
		if exp >s 0 then
			idx = 0
			while exp >u 0 do
				t0 = exp
				t0 &= 1
				if t0 ~= 0 then
					t0 = idx
					t0 <<= 3
					t0 += t1
					if_arch aarch64
						ldr d1, [@t0]
						fmul d0, d0, d1
					elseif_arch x86_64
						mulsd xmm0, [@t0]
					end
				end
				exp >>= 1
				idx += 1
			end
		else
			exp = -exp
			if exp >u 256 then
				if_arch aarch64
					ldr d1, [@t1, 64]
					fdiv d0, d0, d1
				elseif_arch x86_64
					divsd xmm0, [@t1 + 64]
				end
				exp -= 256
			end
			idx = 0
			while exp >u 0 do
				t0 = exp
				t0 &= 1
				if t0 ~= 0 then
					t0 = idx
					t0 <<= 3
					t0 += t1
					if_arch aarch64
						ldr d1, [@t0]
						fdiv d0, d0, d1
					elseif_arch x86_64
						divsd xmm0, [@t0]
					end
				end
				exp >>= 1
				idx += 1
			end
		end

		.fin:
		if_arch aarch64
			fmov @res, d0
		elseif_arch x86_64
			movq @res, xmm0
		end
		if neg ~= 0 then
			movi @t0, 0x8000000000000000
			res ^= t0
		end
		ret
	end

// parse_datetime(ptr: arg0, len: arg1, out: arg2) -> 1 if valid RFC 3339 TOML v1.0 date/time, else 0
parse_datetime:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, yr @ abi.s3, mo @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			r0 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 <u 8 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cur = a0
			lim = a0
			lim += a1
			out = a2

			// Zero 16-byte TomlDateTime
			t0 = 0
			mem64[out + 0] = t0
			mem64[out + 8] = t0

			// Check Local Time: HH:MM:SS[.frac] (byte 2 == ':')
			t0 = mem8[cur + 2]
			if t0 == 58 then
				yr = tt.TOML_KV_LOCAL_TIME
				goto .parse_time
			end

			// Must start with Date: YYYY-MM-DD (len >= 10)
			if a1 <u 10 then
				goto .fail
			end
			t0 = mem8[cur + 4]
			if t0 ~= 45 then
				goto .fail
			end
			t0 = mem8[cur + 7]
			if t0 ~= 45 then
				goto .fail
			end

			// SWAR 4-digit year validation
			t0:32 = mem32[cur]
			movi @a3, 0xf0f0f0f0
			movi @t1, 0x30303030
			a2 = t0
			a2 &= a3
			if a2 ~= t1 then
				goto .fail
			end
			movi @a2, 0x06060606
			a2 += t0
			a2 &= a3
			if a2 ~= t1 then
				goto .fail
			end
			// Compute year = d0*1000 + d1*100 + d2*10 + d3
			t0 -= t1
			yr = t0
			yr &= 0xff
			a2 = yr
			yr <<= 3
			a2 <<= 1
			yr += a2
			a2 = t0
			a2 >>= 8
			a2 &= 0xff
			yr += a2
			a2 = yr
			yr <<= 3
			a2 <<= 1
			yr += a2
			a2 = t0
			a2 >>= 16
			a2 &= 0xff
			yr += a2
			a2 = yr
			yr <<= 3
			a2 <<= 1
			yr += a2
			a2 = t0
			a2 >>= 24
			yr += a2

			// SWAR 2-digit month at cur+5
			t0 = mem16[cur + 5]
			movi @a0, 0xf0f0
			movi @a1, 0x3030
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			movi @t1, 0x0606
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			mo = t0
			mo &= 0x0f
			a2 = mo
			mo <<= 3
			a2 <<= 1
			mo += a2
			t0 >>= 8
			t0 &= 0x0f
			mo += t0
			if mo == 0 then
				goto .fail
			end
			if mo >u 12 then
				goto .fail
			end

			// SWAR 2-digit day at cur+8
			t0 = mem16[cur + 8]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 == 0 then
				goto .fail
			end

			// Calendar days-in-month & leap year check
			addr.near @t1, _toml_days_in_month
			t0 = mo
			t0 -= 1
			t0 = mem8[t1 + t0]
			if mo == 2 then
				a2 = yr
				a2 &= 3
				if a2 == 0 then
					// Exact q = yr / 100 for yr in 0..9999 via (yr * 41944) >> 22
					a2 = yr
					movi @t1, 41944
					a2 *= t1
					a2 >>= 22
					t1 = 100
					t1 *= a2
					if t1 ~= yr then
						t0 = 29
					else
						a2 &= 3
						if a2 == 0 then
							t0 = 29
						end
					end
				end
			end
			if a3 >u t0 then
				goto .fail
			end

			mem16[out + tt.TomlDateTime.year] = yr
			mem8[out + tt.TomlDateTime.month] = mo
			mem8[out + tt.TomlDateTime.day]   = a3
			cur += 10

			// Pure Local Date?
			if cur == lim then
				t0 = tt.TOML_KV_LOCAL_DATE
				mem8[out + tt.TomlDateTime.kind] = t0
				r0 = 1
				goto .done
			end

			// Date-Time separator: 'T' (84), 't' (116), or ' ' (32)
			t0 = mem8[cur]
			if t0 ~= 84 then
				if t0 ~= 116 then
					if t0 ~= 32 then
						goto .fail
					end
				end
			end
			cur += 1
			yr = tt.TOML_KV_LOCAL_DT

			.parse_time:
			// Need at least 8 bytes: HH:MM:SS
			t0 = lim
			t0 -= cur
			if t0 <u 8 then
				goto .fail
			end
			t0 = mem8[cur + 2]
			if t0 ~= 58 then
				goto .fail
			end
			t0 = mem8[cur + 5]
			if t0 ~= 58 then
				goto .fail
			end

			// Hour (00..23)
			movi @a0, 0xf0f0
			movi @a1, 0x3030
			movi @t1, 0x0606
			t0 = mem16[cur]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 23 then
				goto .fail
			end
			mem8[out + tt.TomlDateTime.hour] = a3

			// Minute (00..59)
			t0 = mem16[cur + 3]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 59 then
				goto .fail
			end
			mem8[out + tt.TomlDateTime.minute] = a3

			// Second (00..60; leap second 60 permitted per RFC 3339 & TOML v1.0)
			t0 = mem16[cur + 6]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 60 then
				goto .fail
			end
			mem8[out + tt.TomlDateTime.second] = a3
			cur += 8

			// Optional fractional seconds .digits
			if cur <u lim then
				t0 = mem8[cur]
				if t0 == 46 then
					cur += 1
					a2 = 0
					a3 = 0
					while cur <u lim do
						t0 = mem8[cur]
						t0 -= 48
						if t0 >u 9 then
							break
						end
						if a3 <u 9 then
							t1 = a2
							a2 <<= 3
							t1 <<= 1
							a2 += t1
							a2 += t0
						end
						a3 += 1
						cur += 1
					end
					if a3 == 0 then
						goto .fail
					end
					while a3 <u 9 do
						t1 = a2
						a2 <<= 3
						t1 <<= 1
						a2 += t1
						a3 += 1
					end
					mem32[out + tt.TomlDateTime.nsec] = a2
				end
			end

			if cur == lim then
				mem8[out + tt.TomlDateTime.kind] = yr
				r0 = 1
				goto .done
			end

			// Timezone only allowed on DateTime (not Local Time)
			if yr == tt.TOML_KV_LOCAL_TIME then
				goto .fail
			end

			t0 = mem8[cur]
			if t0 == 90 then
				cur += 1
				if cur ~= lim then
					goto .fail
				end
				t0 = 1
				mem8[out + tt.TomlDateTime.tz_is_z] = t0
				t0 = tt.TOML_KV_OFFSET_DT
				mem8[out + tt.TomlDateTime.kind] = t0
				r0 = 1
				goto .done
			end
			if t0 == 122 then
				cur += 1
				if cur ~= lim then
					goto .fail
				end
				t0 = 1
				mem8[out + tt.TomlDateTime.tz_is_z] = t0
				t0 = tt.TOML_KV_OFFSET_DT
				mem8[out + tt.TomlDateTime.kind] = t0
				r0 = 1
				goto .done
			end

			// [+-]HH:MM (exact 6 bytes remaining)
			mo = 0
			if t0 == 45 then
				mo = 1
			elseif t0 ~= 43 then
				goto .fail
			end
			cur += 1
			t0 = lim
			t0 -= cur
			if t0 ~= 5 then
				goto .fail
			end
			t0 = mem8[cur + 2]
			if t0 ~= 58 then
				goto .fail
			end

			// TZ Hour (00..23)
			movi @a0, 0xf0f0
			movi @a1, 0x3030
			movi @t1, 0x0606
			t0 = mem16[cur]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 23 then
				goto .fail
			end

			// TZ Minute (00..59)
			t0 = mem16[cur + 3]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			t1 = t0
			t1 &= 0x0f
			a2 = t1
			t1 <<= 3
			a2 <<= 1
			t1 += a2
			t0 >>= 8
			t0 &= 0x0f
			t1 += t0
			if t1 >u 59 then
				goto .fail
			end

			a2 = 60
			a3 *= a2
			a3 += t1
			if mo ~= 0 then
				a3 = -a3
			end
			mem16[out + tt.TomlDateTime.tz_offset] = a3
			t0 = tt.TOML_KV_OFFSET_DT
			mem8[out + tt.TomlDateTime.kind] = t0
			r0 = 1
			goto .done

			.fail:
			r0 = 0
			.done:
		end
		ret
	end

// _toml_scan_basic_esc(cur_after_bs: arg0, end: arg1, allow_ml: arg2) -> (new_cur_or_0: ret0, line_inc: ret1)
_toml_scan_basic_esc:
	do
		let cur @ abi.arg0, lim @ abi.arg1, allow_ml @ abi.arg2
		let lut @ abi.arg3
		let cb @ abi.t0, tmp @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if cur >=u lim then
			r0 = 0
			r1 = 0
			ret
		end
		cb = mem8[cur]
		match cb
			when 34, 92, 98, 102, 110, 114, 116 then
				cur += 1
				r0 := cur
				r1 = 0
				ret
			when 117 then
				// \uXXXX
				cur += 1
				tmp = cur
				tmp += 4
				if tmp >u lim then
					r0 = 0
					r1 = 0
					ret
				end
				addr.near @lut, _toml_lut_hex
				allow_ml = 0
				while cur <u tmp do
					cb = mem8[cur]
					cb = mem8[lut + cb]
					if cb >=u 16 then
						r0 = 0
						r1 = 0
						ret
					end
					allow_ml <<= 4
					allow_ml |= cb
					cur += 1
				end
				tmp = 0xd800
				if allow_ml >=u tmp then
					tmp = 0xdfff
					if allow_ml <=u tmp then
						r0 = 0
						r1 = 0
						ret
					end
				end
				r0 := cur
				r1 = 0
				ret
			when 85 then
				// \UXXXXXXXX
				cur += 1
				tmp = cur
				tmp += 8
				if tmp >u lim then
					r0 = 0
					r1 = 0
					ret
				end
				addr.near @lut, _toml_lut_hex
				allow_ml = 0
				while cur <u tmp do
					cb = mem8[cur]
					cb = mem8[lut + cb]
					if cb >=u 16 then
						r0 = 0
						r1 = 0
						ret
					end
					allow_ml <<= 4
					allow_ml |= cb
					cur += 1
				end
				movi @tmp, 0x10ffff
				if allow_ml >u tmp then
					r0 = 0
					r1 = 0
					ret
				end
				tmp = 0xd800
				if allow_ml >=u tmp then
					tmp = 0xdfff
					if allow_ml <=u tmp then
						r0 = 0
						r1 = 0
						ret
					end
				end
				r0 := cur
				r1 = 0
				ret
		end

		if allow_ml ~= 0 then
			while cur <u lim do
				cb = mem8[cur]
				if cb == 32 then
					cur += 1
				elseif cb == 9 then
					cur += 1
				else
					break
				end
			end
			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					r0 := cur
					r1 = 1
					ret
				elseif cb == 13 then
					cur += 1
					if cur <u lim then
						cb = mem8[cur]
						if cb == 10 then
							cur += 1
							r0 := cur
							r1 = 1
							ret
						end
					end
				end
			end
		end
		r0 = 0
		r1 = 0
		ret
	end

// _toml_parse_key_slow(cur: arg0, end: arg1, ev: arg2) -> new_cur_or_0: ret0
// Handles quoted ("..." or '...'), bare, and dotted keys; writes ev.key_ptr & ev.key_len.
_toml_parse_key_slow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ev @ abi.s2, lut @ abi.s3, seg_cnt @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_start: u64, k_end: u64, q_start: u64, q_len: u64, is_q: u64), align 16
			cur = a0
			lim = a1
			ev = a2
			addr.near @lut, _toml_lut_char
			seg_cnt = 0
			mem64[stack + frame.k_start] = cur
			mem64[stack + frame.k_end] = cur
			tmp = 0
			mem64[stack + frame.q_start] = tmp
			mem64[stack + frame.q_len] = tmp
			mem64[stack + frame.is_q] = tmp

			while cur <u lim do
				cb = mem8[cur]
				if cb == 34 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 64
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 34 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						elseif cb == 92 then
							cur += 1
							a0 = cur
							a1 = lim
							a2 = 0
							invoke _toml_scan_basic_esc
							if r0 == 0 then
								a2 = 0
								break
							end
							cur = r0
							a2 = 0
						elseif cb >=u 0x80 then
							a0 = cur
							a1 = lim
							invoke _toml_scan_utf8_char
							if r0 == 0 then
								a2 = 0
								break
							end
							cur = r0
							a2 = 0
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				elseif cb == 39 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 128
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 39 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						elseif cb >=u 0x80 then
							a0 = cur
							a1 = lim
							invoke _toml_scan_utf8_char
							if r0 == 0 then
								a2 = 0
								break
							end
							cur = r0
							a2 = 0
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				else
					a2 = cur
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur == a2 then
						r0 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				end

				// Check for optional hws + '.'
				a2 = cur
				while a2 <u lim do
					cb = mem8[a2]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a2 += 1
				end
				if a2 <u lim then
					cb = mem8[a2]
					if cb == 46 then
						a2 += 1
						while a2 <u lim do
							cb = mem8[a2]
							tmp = mem8[lut + cb]
							tmp &= 8
							if tmp == 0 then
								break
							end
							a2 += 1
						end
						if a2 >=u lim then
							r0 = 0
							goto .done
						end
						cur = a2
						continue
					end
				end
				break
			end

			if seg_cnt == 0 then
				r0 = 0
				goto .done
			end

			tmp = mem64[stack + frame.is_q]
			if seg_cnt == 1 then
				if tmp ~= 0 then
					tmp = mem64[stack + frame.q_start]
					mem64[ev + tt.TomlEvent.key_ptr] = tmp
					tmp = mem64[stack + frame.q_len]
					mem64[ev + tt.TomlEvent.key_len] = tmp
					r0 = cur
					goto .done
				end
			end

			tmp = mem64[stack + frame.k_start]
			cb = mem64[stack + frame.k_end]
			cb -= tmp
			mem64[ev + tt.TomlEvent.key_ptr] = tmp
			mem64[ev + tt.TomlEvent.key_len] = cb
			r0 = cur
			.done:
		end
		ret
	end

// _toml_parse_ml_str(cur: arg0, end: arg1, ev: arg2, is_lit: arg3) -> (new_cur_or_0: ret0, line_inc: ret1)
// cur points to the first quote of """ or '''.
_toml_parse_ml_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ev @ abi.s2, ln_inc @ abi.s3, qch @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_start: u64, is_lit: u64), align 16
			cur = a0
			lim = a1
			ev = a2
			mem64[stack + frame.is_lit] = a3
			ln_inc = 0
			qch = 34
			if a3 ~= 0 then
				qch = 39
			end
			cur += 3
			// Trim immediate leading newline (\n or \r\n)
			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						if cb == 10 then
							cur += 2
							ln_inc += 1
						end
					end
				end
			end
			mem64[stack + frame.v_start] = cur

			while cur <u lim do
				cb = mem8[cur]
				if cb == qch then
					a3 = 0
					tmp = cur
					while tmp <u lim do
						cb = mem8[tmp]
						if cb ~= qch then
							break
						end
						a3 += 1
						tmp += 1
					end
					if a3 >=u 3 then
						if a3 >u 5 then
							goto .fail
						end
						a3 -= 3
						cur += a3
						tmp = mem64[stack + frame.v_start]
						cb = cur
						cb -= tmp
						mem64[ev + tt.TomlEvent.val_ptr] = tmp
						mem64[ev + tt.TomlEvent.val_len] = cb
						cur += 3
						r0 = cur
						r1 = ln_inc
						goto .done
					end
					cur += a3
				elseif cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 10 then
						goto .fail
					end
					cur += 1
					ln_inc += 1
				elseif cb == 92 then
					tmp = mem64[stack + frame.is_lit]
					if tmp == 0 then
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 1
						invoke _toml_scan_basic_esc
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						ln_inc += r1
					else
						cur += 1
					end
				elseif cb >=u 0x80 then
					a0 = cur
					a1 = lim
					invoke _toml_scan_utf8_char
					if r0 == 0 then
						goto .fail
					end
					cur = r0
				else
					if cb <u 32 then
						if cb ~= 9 then
							goto .fail
						end
					elseif cb == 0x7f then
						goto .fail
					end
					cur += 1
				end
			end

			.fail:
			r0 = 0
			r1 = ln_inc
			.done:
		end
		ret
	end

// _toml_parse_num_or_dt(cur: arg0, end: arg1, ev: arg2) -> (new_cur_or_0: ret0, kind: ret1)
// Parses: radix ints (0x/0o/0b lowercase only), decimal ints (strict leading-zero & i64 overflow),
// floats (including inf/nan), and RFC 3339 date/times (TOML_KV_*_DT / DATE / TIME).
_toml_parse_num_or_dt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ev @ abi.s2, acc @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_start: u64, mant: u64, sig_d: u64, dec_exp: u64, exp_val: u64, dt_buf: u8[16]), align 16
			cur = a0
			lim = a1
			ev = a2
			mem64[stack + frame.v_start] = cur
			fl = 0

			if cur >=u lim then
				goto .fail
			end

			// 1. Check DateTime first (starts with 2 digits + ':' or 4 digits + '-')
			cb = mem8[cur]
			if cb >=u 48 then
				if cb <=u 57 then
					tmp = lim
					tmp -= cur
					a3 = 0
					if tmp >=u 8 then
						a0 = mem8[cur + 2]
						if a0 == 58 then
							a0 = mem8[cur + 1]
							a0 -= 48
							if a0 <=u 9 then
								a3 = 1
							end
						elseif tmp >=u 10 then
							a0 = mem8[cur + 4]
							if a0 == 45 then
								a0 = mem8[cur + 1]
								a0 -= 48
								if a0 <=u 9 then
									a0 = mem8[cur + 2]
									a0 -= 48
									if a0 <=u 9 then
										a0 = mem8[cur + 3]
										a0 -= 48
										if a0 <=u 9 then
											a3 = 1
										end
									end
								end
							end
						end
					end
					if a3 ~= 0 then
						// Scan datetime span until delimiter (allowing single space between date & time!)
						addr.near @a2, _toml_lut_char
						a3 = cur
						while a3 <u lim do
							cb = mem8[a3]
							tmp = mem8[a2 + cb]
							tmp &= 2
							if tmp ~= 0 then
								// Allow ' ' at offset 10 if followed by digit (YYYY-MM-DD HH:MM:SS)
								if cb == 32 then
									tmp = a3
									tmp -= cur
									if tmp == 10 then
										tmp = a3
										tmp += 1
										if tmp <u lim then
											cb = mem8[tmp]
											if cb >=u 48 then
												if cb <=u 57 then
													a3 += 1
													continue
												end
											end
										end
									end
								end
								break
							end
							a3 += 1
						end
						acc = a3
						a0 = cur
						a1 = acc
						a1 -= cur
						addr_stack @a2, frame.dt_buf
						invoke parse_datetime
						if r0 == 0 then
							goto .fail
						end
						mem64[ev + tt.TomlEvent.val_ptr] = cur
						tmp = acc
						tmp -= cur
						mem64[ev + tt.TomlEvent.val_len] = tmp
						addr_stack @a2, frame.dt_buf
						r1 = mem8[a2 + tt.TomlDateTime.kind]
						r0 = acc
						goto .done
					end
				end
			end

			// 2. Optional sign (+/-)
			cb = mem8[cur]
			if cb == 45 then
				fl = 3
				cur += 1
			elseif cb == 43 then
				fl = 2
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			// Special float: inf / nan
			if cb == 105 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 110 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 102 then
					goto .fail
				end
				cur = tmp
				movi @acc, 0x7ff0000000000000
				tmp = fl
				tmp &= 1
				if tmp ~= 0 then
					movi @a0, 0x8000000000000000
					acc |= a0
				end
				mem64[ev + tt.TomlEvent.int_val] = acc
				r0 = cur
				r1 = tt.TOML_KV_FLOAT
				goto .done
			end
			if cb == 110 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 97 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 110 then
					goto .fail
				end
				cur = tmp
				movi @acc, 0x7ff8000000000000
				tmp = fl
				tmp &= 1
				if tmp ~= 0 then
					movi @a0, 0x8000000000000000
					acc |= a0
				end
				mem64[ev + tt.TomlEvent.int_val] = acc
				r0 = cur
				r1 = tt.TOML_KV_FLOAT
				goto .done
			end

			// 3. Radix integers: ONLY lowercase 0x, 0o, 0b (unsigned only)
			if fl == 0 then
				if cb == 48 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						a2 = 0
						if cb == 120 then
							a2 = 16
						elseif cb == 111 then
							a2 = 8
						elseif cb == 98 then
							a2 = 2
						end
						if a2 ~= 0 then
							cur += 2
							acc = 0
							a1 = 0
							a3 = 1
							addr.near @a0, _toml_lut_hex
							while cur <u lim do
								cb = mem8[cur]
								if cb == 95 then
									if a3 ~= 0 then
										goto .fail
									end
									a3 = 1
									cur += 1
									continue
								end
								cb = mem8[a0 + cb]
								if cb >=u a2 then
									break
								end
								if a2 == 16 then
									tmp = acc
									tmp >>= 60
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 4
								elseif a2 == 8 then
									tmp = acc
									tmp >>= 61
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 3
								else
									tmp = acc
									tmp >>= 63
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 1
								end
								acc |= cb
								a1 += 1
								a3 = 0
								cur += 1
							end
							if a1 == 0 then
								goto .fail
							end
							if a3 ~= 0 then
								goto .fail
							end
							if acc <s 0 then
								goto .fail
							end
							mem64[ev + tt.TomlEvent.int_val] = acc
							r0 = cur
							r1 = tt.TOML_KV_INT
							goto .done
						end
					end
				end
			end

			// 4. Decimal int or float (strict leading-zero check!)
			cb = mem8[cur]
			if cb <u 48 then
				goto .fail
			end
			if cb >u 57 then
				goto .fail
			end
			if cb == 48 then
				tmp = cur
				tmp += 1
				if tmp <u lim then
					a0 = mem8[tmp]
					// Leading zero cannot be followed by digit or '_'
					if a0 == 95 then
						goto .fail
					end
					if a0 >=u 48 then
						if a0 <=u 57 then
							goto .fail
						end
					end
				end
			end

			acc = 0
			a1 = 0
			a3 = 1
			tmp = 0
			mem64[stack + frame.mant] = tmp
			mem64[stack + frame.sig_d] = tmp
			mem64[stack + frame.dec_exp] = tmp
			mem64[stack + frame.exp_val] = tmp
			// fl bit 2 = int_overflow
			movi @a0, 922337203685477580
			while cur <u lim do
				cb = mem8[cur]
				if cb == 95 then
					if a3 ~= 0 then
						goto .fail
					end
					a3 = 1
					cur += 1
					continue
				end
				cb -= 48
				if cb >u 9 then
					break
				end
				// Check i64 overflow for integer path
				if acc >u a0 then
					fl |= 4
				elseif acc == a0 then
					tmp = fl
					tmp &= 1
					tmp += 7
					if cb >u tmp then
						fl |= 4
					end
				end
				tmp = acc
				acc <<= 3
				tmp <<= 1
				acc += tmp
				acc += cb
				// Float significand (up to 19 digits)
				tmp = mem64[stack + frame.sig_d]
				if tmp == 0 then
					if cb ~= 0 then
						mem64[stack + frame.mant] = cb
						tmp = 1
						mem64[stack + frame.sig_d] = tmp
					end
				elseif tmp <u 19 then
					a2 = mem64[stack + frame.mant]
					tmp = a2
					a2 <<= 3
					tmp <<= 1
					a2 += tmp
					a2 += cb
					mem64[stack + frame.mant] = a2
					tmp = mem64[stack + frame.sig_d]
					tmp += 1
					mem64[stack + frame.sig_d] = tmp
				else
					a2 = mem64[stack + frame.dec_exp]
					tmp = 10000
					if a2 <s tmp then
						a2 += 1
						mem64[stack + frame.dec_exp] = a2
					end
				end
				a1 += 1
				a3 = 0
				cur += 1
			end
			if a1 == 0 then
				goto .fail
			end
			if a3 ~= 0 then
				goto .fail
			end

			// Check for '.' or 'e'/'E' -> float
			a2 = 0
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					a2 = 1
				elseif cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
			end

			if a2 == 0 then
				// Pure decimal integer
				tmp = fl
				tmp &= 4
				if tmp ~= 0 then
					goto .fail
				end
				tmp = fl
				tmp &= 1
				if tmp ~= 0 then
					acc = -acc
				end
				mem64[ev + tt.TomlEvent.int_val] = acc
				r0 = cur
				r1 = tt.TOML_KV_INT
				goto .done
			end

			// Fractional part
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					cur += 1
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						tmp = mem64[stack + frame.sig_d]
						if tmp == 0 then
							if cb == 0 then
								a2 = mem64[stack + frame.dec_exp]
								tmp = -10000
								if a2 >s tmp then
									a2 -= 1
									mem64[stack + frame.dec_exp] = a2
								end
							else
								mem64[stack + frame.mant] = cb
								tmp = 1
								mem64[stack + frame.sig_d] = tmp
								a2 = mem64[stack + frame.dec_exp]
								a2 -= 1
								mem64[stack + frame.dec_exp] = a2
							end
						elseif tmp <u 19 then
							a2 = mem64[stack + frame.mant]
							tmp = a2
							a2 <<= 3
							tmp <<= 1
							a2 += tmp
							a2 += cb
							mem64[stack + frame.mant] = a2
							tmp = mem64[stack + frame.sig_d]
							tmp += 1
							mem64[stack + frame.sig_d] = tmp
							a2 = mem64[stack + frame.dec_exp]
							a2 -= 1
							mem64[stack + frame.dec_exp] = a2
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
				end
			end

			// Exponent part
			if cur <u lim then
				cb = mem8[cur]
				a2 = 0
				if cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
				if a2 ~= 0 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					a2 = 0
					cb = mem8[cur]
					if cb == 45 then
						a2 = 1
						cur += 1
					elseif cb == 43 then
						cur += 1
					end
					acc = 0
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						tmp = 10000
						if acc <u tmp then
							tmp = acc
							acc <<= 3
							tmp <<= 1
							acc += tmp
							acc += cb
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
					if a2 ~= 0 then
						acc = -acc
					end
					mem64[stack + frame.exp_val] = acc
				end
			end

			a0 = mem64[stack + frame.mant]
			a1 = mem64[stack + frame.dec_exp]
			tmp = mem64[stack + frame.exp_val]
			a1 += tmp
			a2 = fl
			a2 &= 1
			invoke _toml_scale_f64_bits
			mem64[ev + tt.TomlEvent.int_val] = r0
			r0 = cur
			r1 = tt.TOML_KV_FLOAT
			goto .done

			.fail:
			r0 = 0
			r1 = tt.TOML_ERR
			.done:
		end
		ret
	end

// init(p: arg0, src: arg1, len: arg2)
init:
	do
		let p @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let t0 @ abi.t0

		if p == 0 then
			ret
		end
		mem64[p + tt.TomlParser.src] = src
		mem64[p + tt.TomlParser.len] = len
		t0 = 0
		mem64[p + tt.TomlParser.pos] = t0
		t0 = 1
		mem64[p + tt.TomlParser.line] = t0
		ret
	end

// unescape(src: arg0, len: arg1, dst: arg2, cap: arg3) -> (written: ret0, ok: ret1)
// Fast register-resident bulk-copy unescaper (8-byte word copies between '\').
unescape:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, out_lim @ abi.s3, out_base @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cur = a0
			lim = a0
			lim += a1
			out = a2
			out_base = a2
			out_lim = a2
			out_lim += a3

			while cur <u lim do
				// Scan clean run until '\'
				a0 = cur
				while cur <u lim do
					cb = mem8[cur]
					if cb == 92 then
						break
					end
					cur += 1
				end
				// Bulk-copy [a0, cur) -> out
				a1 = cur
				a1 -= a0
				if a1 >u 0 then
					tmp = out_lim
					tmp -= out
					if a1 >u tmp then
						goto .fail
					end
					while a1 >=u 8 do
						tmp = mem64[a0]
						mem64[out] = tmp
						a0 += 8
						out += 8
						a1 -= 8
					end
					while a1 >u 0 do
						cb = mem8[a0]
						mem8[out] = cb
						a0 += 1
						out += 1
						a1 -= 1
					end
				end
				if cur >=u lim then
					break
				end

				// Handle escape at '\'
				cur += 1
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				cur += 1
				match cb
					when 34 then
						cb = 34
					when 92 then
						cb = 92
					when 98 then
						cb = 8
					when 102 then
						cb = 12
					when 110 then
						cb = 10
					when 114 then
						cb = 13
					when 116 then
						cb = 9
					when 117, 85 then
						a2 = 4
						if cb == 85 then
							a2 = 8
						end
						tmp = cur
						tmp += a2
						if tmp >u lim then
							goto .fail
						end
						addr.near @a1, _toml_lut_hex
						a0 = 0
						while cur <u tmp do
							cb = mem8[cur]
							cb = mem8[a1 + cb]
							if cb >=u 16 then
								goto .fail
							end
							a0 <<= 4
							a0 |= cb
							cur += 1
						end
						movi @tmp, 0x10ffff
						if a0 >u tmp then
							goto .fail
						end
						tmp = 0xd800
						if a0 >=u tmp then
							tmp = 0xdfff
							if a0 <=u tmp then
								goto .fail
							end
						end
						// Encode UTF-8 directly to out
						a3 = out_lim
						a3 -= out
						movi @tmp, 0x10000
						if a0 <u 0x80 then
							if a3 <u 1 then
								goto .fail
							end
							mem8[out] = a0
							out += 1
						elseif a0 <u 0x800 then
							if a3 <u 2 then
								goto .fail
							end
							cb = a0
							cb >>= 6
							cb |= 0xc0
							mem8[out + 0] = cb
							cb = a0
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 1] = cb
							out += 2
						elseif a0 <u tmp then
							if a3 <u 3 then
								goto .fail
							end
							cb = a0
							cb >>= 12
							cb |= 0xe0
							mem8[out + 0] = cb
							cb = a0
							cb >>= 6
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 1] = cb
							cb = a0
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 2] = cb
							out += 3
						else
							if a3 <u 4 then
								goto .fail
							end
							cb = a0
							cb >>= 18
							cb |= 0xf0
							mem8[out + 0] = cb
							cb = a0
							cb >>= 12
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 1] = cb
							cb = a0
							cb >>= 6
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 2] = cb
							cb = a0
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 3] = cb
							out += 4
						end
						continue
					when 32, 9, 10, 13 then
						cur -= 1
						while cur <u lim do
							cb = mem8[cur]
							if cb == 32 then
								cur += 1
							elseif cb == 9 then
								cur += 1
							else
								break
							end
						end
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
						end
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							match cb
								when 32, 9, 10, 13 then
									cur += 1
								else
									break
							end
						end
						continue
					else
						goto .fail
				end
				if out >=u out_lim then
					goto .fail
				end
				mem8[out] = cb
				out += 1
			end

			r0 = out
			r0 -= out_base
			r1 = 1
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// next(p: arg0, ev: arg1) -> ev.kind (i64)
// Inlined hot path for top-level [table], [[array_table]], and bare_key = str|int|bool!
next:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ln @ abi.s2, ev @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = tt.TOML_ERR
			ret
		end
		if a0 == 0 then
			tmp = tt.TOML_ERR
			mem64[a1 + tt.TomlEvent.kind] = tmp
			r0 = tt.TOML_ERR
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_loc: u64, src_loc: u64, res_kind: u64), align 16
			mem64[stack + frame.p_loc] = a0
			ev = a1
			a2 = mem64[a0 + tt.TomlParser.src]
			a3 = mem64[a0 + tt.TomlParser.len]
			cur = mem64[a0 + tt.TomlParser.pos]
			ln  = mem64[a0 + tt.TomlParser.line]
			mem64[stack + frame.src_loc] = a2

			if a2 == 0 then
				if a3 >u 0 then
					tmp:32 := ln:32
					mem64[ev + tt.TomlEvent.line] = tmp
					goto .ret_err
				end
			end
			lim = a2
			lim += a3
			cur += a2
			addr.near @lut, _toml_lut_char

			// Extract depth = (ln >> 32) & 0x1f
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			if tmp ~= 0 then
				goto .in_container
			end

			// ================================================================
			// TOP-LEVEL HOT PATH (depth == 0)
			// ================================================================
			// Skip whitespace, blank lines, and comments inline
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						ln += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .ret_err_upd
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .ret_err_upd
						end
						cur += 1
						ln += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								ln += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .ret_err_upd
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .ret_err_upd
								end
								cur += 1
								ln += 1
								break
							elseif cb >=u 0x80 then
								a0 = cur
								a1 = lim
								invoke _toml_scan_utf8_char
								if r0 == 0 then
									goto .ret_err_upd
								end
								cur = r0
							else
								goto .ret_err_upd
							end
						end
					else
						break
				end
			end

			tmp:32 := ln:32
			mem64[ev + tt.TomlEvent.line] = tmp

			if cur >=u lim then
				tmp = tt.TOML_EOF
				mem64[ev + tt.TomlEvent.kind] = tmp
				a0 = mem64[stack + frame.p_loc]
				a1 = mem64[stack + frame.src_loc]
				cur -= a1
				mem64[a0 + tt.TomlParser.pos] = cur
				mem64[a0 + tt.TomlParser.line] = ln
				r0 = tt.TOML_EOF
				goto .done
			end

			cb = mem8[cur]

			// ---- Table Header: [table] or [[array_table]] ----
			if cb == 91 then
				cur += 1
				a3 = tt.TOML_TABLE
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						a3 = tt.TOML_ARRAY_TABLE
					end
				end
				mem64[stack + frame.res_kind] = a3
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .ret_err_upd
				end
				// Fast bare table key
				a2 = cur
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 1
				if tmp ~= 0 then
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					// Check if dotted key follows
					a0 = cur
					while a0 <u lim do
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						a0 += 1
					end
					if a0 <u lim then
						cb = mem8[a0]
						if cb == 46 then
							a0 = a2
							a1 = lim
							a2 = ev
							invoke _toml_parse_key_slow
							if r0 == 0 then
								goto .ret_err_upd
							end
							cur = r0
						else
							mem64[ev + tt.TomlEvent.key_ptr] = a2
							tmp = cur
							tmp -= a2
							mem64[ev + tt.TomlEvent.key_len] = tmp
							cur = a0
						end
					else
						goto .ret_err_upd
					end
				else
					a0 = cur
					a1 = lim
					a2 = ev
					invoke _toml_parse_key_slow
					if r0 == 0 then
						goto .ret_err_upd
					end
					cur = r0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
				end
				if cur >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .ret_err_upd
				end
				cur += 1
				a3 = mem64[stack + frame.res_kind]
				if a3 == tt.TOML_ARRAY_TABLE then
					if cur >=u lim then
						goto .ret_err_upd
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .ret_err_upd
					end
					cur += 1
				end
				goto .consume_eol
			end

			// ---- Top-Level Key-Value Pair ----
			.parse_kv_entry:
			a2 = cur
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				a0 = cur
				while a0 <u lim do
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a0 += 1
				end
				if a0 >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[a0]
				if cb == 61 then
					// HOT PATH: single bare key followed by '='!
					mem64[ev + tt.TomlEvent.key_ptr] = a2
					tmp = cur
					tmp -= a2
					mem64[ev + tt.TomlEvent.key_len] = tmp
					cur = a0
					cur += 1
					goto .after_eq
				elseif cb == 46 then
					a0 = a2
					a1 = lim
					a2 = ev
					invoke _toml_parse_key_slow
					if r0 == 0 then
						goto .ret_err_upd
					end
					cur = r0
				else
					goto .ret_err_upd
				end
			else
				a0 = cur
				a1 = lim
				a2 = ev
				invoke _toml_parse_key_slow
				if r0 == 0 then
					goto .ret_err_upd
				end
				cur = r0
			end

			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .ret_err_upd
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .ret_err_upd
			end
			cur += 1

			.after_eq:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .ret_err_upd
			end

			// ================================================================
			// VALUE DISPATCH (shared by top-level KV, array item, inline table KV)
			// ================================================================
			.parse_val:
			cb = mem8[cur]

			// ---- Basic String "..." or """...""" ----
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = ev
							a3 = 0
							invoke _toml_parse_ml_str
							if r0 == 0 then
								ln += r1
								goto .ret_err_upd
							end
							cur = r0
							ln += r1
							a3 = tt.TOML_KV_STR
							mem64[stack + frame.res_kind] = a3
							goto .finish_scalar
						end
					end
				end
				cur += 1
				a2 = cur
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 64
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 34 then
						mem64[ev + tt.TomlEvent.val_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[ev + tt.TomlEvent.val_len] = tmp
						cur += 1
						a3 = tt.TOML_KV_STR
						mem64[stack + frame.res_kind] = a3
						goto .finish_scalar
					elseif cb == 92 then
						mem64[stack + frame.res_kind] = a2
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 0
						invoke _toml_scan_basic_esc
						if r0 == 0 then
							goto .ret_err_upd
						end
						cur = r0
						a2 = mem64[stack + frame.res_kind]
					elseif cb >=u 0x80 then
						mem64[stack + frame.res_kind] = a2
						a0 = cur
						a1 = lim
						invoke _toml_scan_utf8_char
						if r0 == 0 then
							goto .ret_err_upd
						end
						cur = r0
						a2 = mem64[stack + frame.res_kind]
					else
						goto .ret_err_upd
					end
				end
				goto .ret_err_upd
			end

			// ---- Literal String '...' or '''...''' ----
			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = ev
							a3 = 1
							invoke _toml_parse_ml_str
							if r0 == 0 then
								ln += r1
								goto .ret_err_upd
							end
							cur = r0
							ln += r1
							a3 = tt.TOML_KV_STR
							mem64[stack + frame.res_kind] = a3
							goto .finish_scalar
						end
					end
				end
				cur += 1
				a2 = cur
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 128
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 39 then
						mem64[ev + tt.TomlEvent.val_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[ev + tt.TomlEvent.val_len] = tmp
						cur += 1
						a3 = tt.TOML_KV_STR
						mem64[stack + frame.res_kind] = a3
						goto .finish_scalar
					elseif cb >=u 0x80 then
						mem64[stack + frame.res_kind] = a2
						a0 = cur
						a1 = lim
						invoke _toml_scan_utf8_char
						if r0 == 0 then
							goto .ret_err_upd
						end
						cur = r0
						a2 = mem64[stack + frame.res_kind]
					else
						goto .ret_err_upd
					end
				end
				goto .ret_err_upd
			end

			// ---- Boolean: true / false (fast u32 compare) ----
			if cb == 116 then
				tmp = cur
				tmp += 4
				if tmp >u lim then
					goto .ret_err_upd
				end
				a0:32 = mem32[cur]
				movi @a1, 0x65757274
				if a0 ~= a1 then
					goto .ret_err_upd
				end
				cur = tmp
				tmp = 1
				mem64[ev + tt.TomlEvent.int_val] = tmp
				a3 = tt.TOML_KV_BOOL
				mem64[stack + frame.res_kind] = a3
				goto .finish_scalar
			end
			if cb == 102 then
				tmp = cur
				tmp += 5
				if tmp >u lim then
					goto .ret_err_upd
				end
				a0:32 = mem32[cur]
				movi @a1, 0x736c6166
				if a0 ~= a1 then
					goto .ret_err_upd
				end
				cb = mem8[cur + 4]
				if cb ~= 101 then
					goto .ret_err_upd
				end
				cur = tmp
				tmp = 0
				mem64[ev + tt.TomlEvent.int_val] = tmp
				a3 = tt.TOML_KV_BOOL
				mem64[stack + frame.res_kind] = a3
				goto .finish_scalar
			end

			// ---- Container: Array '[' ----
			if cb == 91 then
				tmp = ln
				tmp >>= 32
				tmp &= 0x1f
				if tmp >=u 24 then
					goto .ret_err_upd
				end
				cur += 1
				// Push ARRAY (bit = 0 at 38 + depth), depth += 1, clear expect_sep
				a2 = tmp
				a2 += 38
				a0 = 1
				a0 <<= a2
				a0 = ~a0
				ln &= a0
				movi @a0, 0xffffffc0ffffffff
				ln &= a0
				tmp += 1
				tmp <<= 32
				ln |= tmp
				a3 = tt.TOML_ARRAY_BEGIN
				goto .ret_ok
			end

			// ---- Container: Inline Table '{' ----
			if cb == 123 then
				tmp = ln
				tmp >>= 32
				tmp &= 0x1f
				if tmp >=u 24 then
					goto .ret_err_upd
				end
				cur += 1
				// Push INLINE_TABLE (bit = 1 at 38 + depth), depth += 1, clear expect_sep
				a2 = tmp
				a2 += 38
				a0 = 1
				a0 <<= a2
				ln |= a0
				movi @a0, 0xffffffc0ffffffff
				ln &= a0
				tmp += 1
				tmp <<= 32
				ln |= tmp
				a3 = tt.TOML_INLINE_TABLE_BEGIN
				goto .ret_ok
			end

			// ---- Numbers (fast inline decimal int!) & Floats / Radix / DateTimes ----
			a0 = cur
			a1 = lim
			a2 = ev
			invoke _toml_parse_num_or_dt
			if r0 == 0 then
				goto .ret_err_upd
			end
			cur = r0
			mem64[stack + frame.res_kind] = r1

			.finish_scalar:
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			if tmp ~= 0 then
				// Inside container: verify value delimiter and set expect_sep = 1
				if cur <u lim then
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .ret_err_upd
					end
				end
				tmp = 1
				tmp <<= 37
				ln |= tmp
				a3 = mem64[stack + frame.res_kind]
				goto .ret_ok
			end

			// ---- Top-level EOL consumption ----
			.consume_eol:
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						ln += 1
						a3 = mem64[stack + frame.res_kind]
						goto .ret_ok
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .ret_err_upd
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .ret_err_upd
						end
						cur += 1
						ln += 1
						a3 = mem64[stack + frame.res_kind]
						goto .ret_ok
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								ln += 1
								a3 = mem64[stack + frame.res_kind]
								goto .ret_ok
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .ret_err_upd
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .ret_err_upd
								end
								cur += 1
								ln += 1
								a3 = mem64[stack + frame.res_kind]
								goto .ret_ok
							elseif cb >=u 0x80 then
								a0 = cur
								a1 = lim
								invoke _toml_scan_utf8_char
								if r0 == 0 then
									goto .ret_err_upd
								end
								cur = r0
							else
								goto .ret_err_upd
							end
						end
						a3 = mem64[stack + frame.res_kind]
						goto .ret_ok
					else
						goto .ret_err_upd
				end
			end
			a3 = mem64[stack + frame.res_kind]
			goto .ret_ok

			// ================================================================
			// INSIDE CONTAINER (depth > 0)
			// ================================================================
			.in_container:
			// Check container kind: bit (38 + depth - 1) of ln
			a2 = tmp
			a2 += 37
			a0 = ln
			a0 >>= a2
			a0 &= 1
			if a0 ~= 0 then
				goto .in_inline_table
			end

			// ---- Inside ARRAY [...] ----
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						ln += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .ret_err_upd
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .ret_err_upd
						end
						cur += 1
						ln += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								ln += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .ret_err_upd
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .ret_err_upd
								end
								cur += 1
								ln += 1
								break
							elseif cb >=u 0x80 then
								a0 = cur
								a1 = lim
								invoke _toml_scan_utf8_char
								if r0 == 0 then
									goto .ret_err_upd
								end
								cur = r0
							else
								goto .ret_err_upd
							end
						end
					else
						break
				end
			end
			tmp:32 := ln:32
			mem64[ev + tt.TomlEvent.line] = tmp
			if cur >=u lim then
				goto .ret_err_upd
			end
			cb = mem8[cur]
			if cb == 93 then
				goto .close_arr
			end
			// Check expect_sep (bit 37)
			tmp = ln
			tmp >>= 37
			tmp &= 1
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .ret_err_upd
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9 then
							cur += 1
						when 10 then
							cur += 1
							ln += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .ret_err_upd
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .ret_err_upd
							end
							cur += 1
							ln += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									ln += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .ret_err_upd
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .ret_err_upd
									end
									cur += 1
									ln += 1
									break
								elseif cb >=u 0x80 then
									a0 = cur
									a1 = lim
									invoke _toml_scan_utf8_char
									if r0 == 0 then
										goto .ret_err_upd
									end
									cur = r0
								else
									goto .ret_err_upd
								end
							end
						else
							break
					end
				end
				tmp:32 := ln:32
				mem64[ev + tt.TomlEvent.line] = tmp
				if cur >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[cur]
				if cb == 93 then
					goto .close_arr
				end
				tmp = 1
				tmp <<= 37
				tmp = ~tmp
				ln &= tmp
			end
			tmp = 0
			mem64[ev + tt.TomlEvent.key_ptr] = tmp
			mem64[ev + tt.TomlEvent.key_len] = tmp
			goto .parse_val

			.close_arr:
			cur += 1
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			tmp -= 1
			movi @a0, 0xffffffc0ffffffff
			ln &= a0
			a0 = tmp
			a0 <<= 32
			ln |= a0
			a3 = tt.TOML_ARRAY_END
			mem64[stack + frame.res_kind] = a3
			if tmp == 0 then
				goto .consume_eol
			end
			tmp = 1
			tmp <<= 37
			ln |= tmp
			goto .ret_ok

			// ---- Inside INLINE TABLE { ... } ----
			.in_inline_table:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			tmp:32 := ln:32
			mem64[ev + tt.TomlEvent.line] = tmp
			if cur >=u lim then
				goto .ret_err_upd
			end
			cb = mem8[cur]
			if cb == 125 then
				goto .close_itbl
			end
			tmp = ln
			tmp >>= 37
			tmp &= 1
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .ret_err_upd
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[cur]
				if cb == 125 then
					goto .ret_err_upd
				end
				tmp = 1
				tmp <<= 37
				tmp = ~tmp
				ln &= tmp
			end
			goto .parse_kv_entry

			.close_itbl:
			cur += 1
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			tmp -= 1
			movi @a0, 0xffffffc0ffffffff
			ln &= a0
			a0 = tmp
			a0 <<= 32
			ln |= a0
			a3 = tt.TOML_INLINE_TABLE_END
			mem64[stack + frame.res_kind] = a3
			if tmp == 0 then
				goto .consume_eol
			end
			tmp = 1
			tmp <<= 37
			ln |= tmp
			goto .ret_ok

			.ret_ok:
			a0 = mem64[stack + frame.p_loc]
			a1 = mem64[stack + frame.src_loc]
			cur -= a1
			mem64[a0 + tt.TomlParser.pos]  = cur
			mem64[a0 + tt.TomlParser.line] = ln
			mem64[ev + tt.TomlEvent.kind]  = a3
			r0 = a3
			goto .done

			.ret_err_upd:
			a0 = mem64[stack + frame.p_loc]
			a1 = mem64[stack + frame.src_loc]
			cur -= a1
			mem64[a0 + tt.TomlParser.pos]  = cur
			mem64[a0 + tt.TomlParser.line] = ln
			.ret_err:
			tmp = tt.TOML_ERR
			mem64[ev + tt.TomlEvent.kind] = tmp
			r0 = tt.TOML_ERR
			.done:
		end
		ret
	end
end
