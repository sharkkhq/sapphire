// std/net/ip.asm — Layer 1: IPv4 / IPv6 (RFC 4291 / RFC 5952), CIDR & MAC Parsing / Formatting
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Note: IPv4 `u32_be` values are in network byte order (wire bytes in memory order; on
// little-endian hosts byte 0 is in bits 0..7, matching `mem32` loads & `std/os/net.asm`).
// Regions: rodata, text

module_version 1, 0, 0

// hydro: function parse_ipv4(buf: *const u8, len: usize, out_u32_be: *u32): bool
contract parse_ipv4
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function format_ipv4(ip_be: u32, out_buf: *u8, cap: usize): usize
contract format_ipv4
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function parse_ipv6(buf: *const u8, len: usize, out16: *u8): bool
contract parse_ipv6
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function format_ipv6(ip16: *const u8, out_buf: *u8, cap: usize): usize
contract format_ipv6
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function parse_cidr_v4(buf: *const u8, len: usize, out_ip_be: *u32, out_prefix_len: *u8): bool
contract parse_cidr_v4
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function match_cidr_v4(ip_be: u32, net_be: u32, prefix_len: u8): bool
contract match_cidr_v4
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_cidr_v6(buf: *const u8, len: usize, out_ip16: *u8, out_prefix_len: *u8): bool
contract parse_cidr_v6
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function match_cidr_v6(ip16: *const u8, net16: *const u8, prefix_len: u8): bool
contract match_cidr_v6
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_mac(buf: *const u8, len: usize, out6: *u8): bool
contract parse_mac
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function format_mac(mac6: *const u8, out_buf: *u8, cap: usize): usize
contract format_mac
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _parse_prefix_dec
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region rodata, align=16
_hex_digits:
	byte "0123456789abcdef"
end

region text, align=16

// Internal: parse strict decimal prefix length in [0..max_val], no leading zeros.
// Returns value 0..max_val on success, or -1 on error.
_parse_prefix_dec:
	do
		let s @ abi.arg0, slen @ abi.arg1, max_v @ abi.arg2
		let acc @ abi.arg3, chv @ abi.t0, tmp @ abi.t1
		let rv @ abi.ret0

		if slen == 0 then
			rv = -1
			ret
		end
		if slen >u 3 then
			rv = -1
			ret
		end
		chv = mem8[s]
		if chv == '0' then
			if slen ~= 1 then
				rv = -1
				ret
			end
			rv = 0
			ret
		end

		acc = 0
		while slen ~= 0 do
			chv = mem8[s]
			if chv <u '0' then
				rv = -1
				ret
			end
			chv -= '0'
			if chv >u 9 then
				rv = -1
				ret
			end
			// acc = acc * 10 + chv
			tmp = acc
			acc <<= 3
			tmp <<= 1
			acc += tmp
			acc += chv
			s += 1
			slen -= 1
		end
		if acc >u max_v then
			rv = -1
			ret
		end
		rv = acc
		ret
	end

parse_ipv4:
	do
		let buf @ abi.arg0, len @ abi.arg1, out_p @ abi.arg2
		let pos @ abi.arg3, oct @ abi.arg4, res @ abi.arg5
		let val @ abi.t0, chv @ abi.t1, rv @ abi.ret0
		let digs @ abi.s0, tmp @ abi.s1

		if buf == 0 then
			rv = 0
			ret
		end
		if out_p == 0 then
			rv = 0
			ret
		end
		if len <u 7 then
			rv = 0
			ret
		end
		if len >u 15 then
			rv = 0
			ret
		end

		frame save abi.s0, abi.s1, align 16
			pos = 0
			oct = 0
			res = 0

			while oct <u 4 do
				if pos >=u len then
					goto .fail
				end
				val = 0
				digs = 0
				while pos <u len do
					chv = mem8[buf + pos]
					if chv == '.' then
						break
					end
					if chv <u '0' then
						goto .fail
					end
					chv -= '0'
					if chv >u 9 then
						goto .fail
					end
					// Reject leading zeros (e.g. "01", "00")
					if digs == 1 then
						if val == 0 then
							goto .fail
						end
					end
					tmp = val
					val <<= 3
					tmp <<= 1
					val += tmp
					val += chv
					if val >u 255 then
						goto .fail
					end
					digs += 1
					if digs >u 3 then
						goto .fail
					end
					pos += 1
				end
				if digs == 0 then
					goto .fail
				end

				match oct
					when 1 then
						val <<= 8
					when 2 then
						val <<= 16
					when 3 then
						val <<= 24
				end
				res |= val

				if oct <u 3 then
					if pos >=u len then
						goto .fail
					end
					chv = mem8[buf + pos]
					if chv ~= '.' then
						goto .fail
					end
					pos += 1
				else
					if pos ~= len then
						goto .fail
					end
				end
				oct += 1
			end

			mem32[out_p] = res:32
			rv = 1
			goto .done
			.fail:
			rv = 0
			.done:
		end
		ret
	end

format_ipv4:
	do
		let ip_be @ abi.arg0, out_buf @ abi.arg1, cap @ abi.arg2
		let w @ abi.arg3, oct @ abi.arg4, v @ abi.arg5
		let d @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let tens @ abi.s0, tmp_p @ abi.s1

		if out_buf == 0 then
			rv = 0
			ret
		end

		frame save abi.s0, abi.s1, locals(scratch: u8[16]), align 16
			addr_stack @tmp_p, frame.scratch
			w = 0
			oct = 0
			while oct <u 4 do
				if oct ~= 0 then
					t1 = '.'
					mem8[tmp_p + w] = t1:32
					w += 1
				end
				v = ip_be
				v &= 0xff
				ip_be >>= 8

				d = 0
				while v >=u 100 do
					v -= 100
					d += 1
				end
				tens = 0
				while v >=u 10 do
					v -= 10
					tens += 1
				end
				if d ~= 0 then
					d += '0'
					mem8[tmp_p + w] = d:32
					w += 1
					tens += '0'
					mem8[tmp_p + w] = tens:32
					w += 1
				elseif tens ~= 0 then
					tens += '0'
					mem8[tmp_p + w] = tens:32
					w += 1
				end
				v += '0'
				mem8[tmp_p + w] = v:32
				w += 1
				oct += 1
			end

			if cap <u w then
				rv = 0
			else
				oct = 0
				while oct <u w do
					t1 = mem8[tmp_p + oct]
					mem8[out_buf + oct] = t1:32
					oct += 1
				end
				rv = w
			end
		end
		ret
	end

parse_ipv6:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let pos @ abi.arg3, val @ abi.arg4, digs @ abi.arg5
		let chv @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let buf_s @ abi.s0, len_s @ abi.s1, out_s @ abi.s2
		let head_n @ abi.s3, tail_n @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end
		if a1 <u 2 then
			rv = 0
			ret
		end
		if a1 >u 45 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(head: u8[16], tail: u8[16], v4tmp: u8[8], seen_dc: u64, grp_start: u64), align 16
			buf_s = a0
			len_s = a1
			out_s = a2
			head_n = 0
			tail_n = 0
			t1 = 0
			mem64[stack + frame.seen_dc] = t1
			pos = 0
			rv = 0

			// Handle leading "::"
			chv = mem8[buf_s]
			if chv == ':' then
				chv = mem8[buf_s + 1]
				if chv ~= ':' then
					goto .fail
				end
				t1 = 1
				mem64[stack + frame.seen_dc] = t1
				pos = 2
				if pos <u len_s then
					chv = mem8[buf_s + pos]
					if chv == ':' then
						goto .fail
					end
				end
			end

			while pos <u len_s do
				mem64[stack + frame.grp_start] = pos
				val = 0
				digs = 0
				while pos <u len_s do
					chv = mem8[buf_s + pos]
					if chv == ':' then
						break
					end
					if chv == '.' then
						break
					end
					if chv >=u '0' then
						if chv <=u '9' then
							chv -= '0'
							goto .hex_ok
						end
					end
					if chv >=u 'a' then
						if chv <=u 'f' then
							chv -= 'a'
							chv += 10
							goto .hex_ok
						end
					end
					if chv >=u 'A' then
						if chv <=u 'F' then
							chv -= 'A'
							chv += 10
							goto .hex_ok
						end
					end
					goto .fail
					.hex_ok:
					digs += 1
					if digs >u 4 then
						goto .fail
					end
					val <<= 4
					val |= chv
					pos += 1
				end

				// Optional IPv4 dotted-quad suffix (RFC 4291)
				if pos <u len_s then
					chv = mem8[buf_s + pos]
					if chv == '.' then
						if digs == 0 then
							goto .fail
						end
						t1 = head_n
						t1 += tail_n
						if t1 >u 6 then
							goto .fail
						end
						a0 = mem64[stack + frame.grp_start]
						a1 = len_s
						a1 -= a0
						a0 += buf_s
						addr_stack @a2, frame.v4tmp
						invoke parse_ipv4
						if rv == 0 then
							goto .fail
						end
						// Append two 16-bit big-endian groups from v4tmp[0..3]
						t1 = mem64[stack + frame.seen_dc]
						if t1 == 0 then
							addr_stack @a0, frame.head
							t1 = head_n
							t1 <<= 1
							a0 += t1
							chv = mem8[stack + frame.v4tmp + 0]
							mem8[a0 + 0] = chv:32
							chv = mem8[stack + frame.v4tmp + 1]
							mem8[a0 + 1] = chv:32
							chv = mem8[stack + frame.v4tmp + 2]
							mem8[a0 + 2] = chv:32
							chv = mem8[stack + frame.v4tmp + 3]
							mem8[a0 + 3] = chv:32
							head_n += 2
						else
							addr_stack @a0, frame.tail
							t1 = tail_n
							t1 <<= 1
							a0 += t1
							chv = mem8[stack + frame.v4tmp + 0]
							mem8[a0 + 0] = chv:32
							chv = mem8[stack + frame.v4tmp + 1]
							mem8[a0 + 1] = chv:32
							chv = mem8[stack + frame.v4tmp + 2]
							mem8[a0 + 2] = chv:32
							chv = mem8[stack + frame.v4tmp + 3]
							mem8[a0 + 3] = chv:32
							tail_n += 2
						end
						rv = 0
						break
					end
				end

				// Standard 1..4 hex digit group
				if digs == 0 then
					goto .fail
				end
				t1 = head_n
				t1 += tail_n
				if t1 >=u 8 then
					goto .fail
				end

				t1 = mem64[stack + frame.seen_dc]
				if t1 == 0 then
					addr_stack @a0, frame.head
					t1 = head_n
					t1 <<= 1
					a0 += t1
					chv = val
					chv >>= 8
					mem8[a0 + 0] = chv:32
					mem8[a0 + 1] = val:32
					head_n += 1
				else
					addr_stack @a0, frame.tail
					t1 = tail_n
					t1 <<= 1
					a0 += t1
					chv = val
					chv >>= 8
					mem8[a0 + 0] = chv:32
					mem8[a0 + 1] = val:32
					tail_n += 1
				end

				if pos == len_s then
					break
				end

				// Must be ':'
				pos += 1
				if pos == len_s then
					goto .fail
				end
				chv = mem8[buf_s + pos]
				if chv == ':' then
					t1 = mem64[stack + frame.seen_dc]
					if t1 ~= 0 then
						goto .fail
					end
					t1 = 1
					mem64[stack + frame.seen_dc] = t1
					pos += 1
					if pos <u len_s then
						chv = mem8[buf_s + pos]
						if chv == ':' then
							goto .fail
						end
					else
						break
					end
				end
			end

			// Validate total group count
			t1 = mem64[stack + frame.seen_dc]
			val = head_n
			val += tail_n
			if t1 == 0 then
				if val ~= 8 then
					goto .fail
				end
			else
				if val >=u 8 then
					goto .fail
				end
			end

			// Assemble 16-byte network-order IPv6 address into out_s
			t1 = 0
			mem64[out_s + 0] = t1
			mem64[out_s + 8] = t1

			addr_stack @a0, frame.head
			pos = 0
			val = head_n
			val <<= 1
			while pos <u val do
				chv = mem8[a0 + pos]
				mem8[out_s + pos] = chv:32
				pos += 1
			end

			addr_stack @a0, frame.tail
			digs = 8
			digs -= tail_n
			digs <<= 1
			pos = 0
			val = tail_n
			val <<= 1
			while pos <u val do
				chv = mem8[a0 + pos]
				t1 = digs
				t1 += pos
				mem8[out_s + t1] = chv:32
				pos += 1
			end

			rv = 1
			goto .done
			.fail:
			rv = 0
			.done:
		end
		ret
	end

format_ipv6:
	do
		let ip16 @ abi.arg0, out_buf @ abi.arg1, cap @ abi.arg2
		let i @ abi.arg3, w @ abi.arg4, val @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let best_start @ abi.s0, best_len @ abi.s1
		let scratch_p @ abi.s2, grp_p @ abi.s3, hex_p @ abi.s4

		if ip16 == 0 then
			rv = 0
			ret
		end
		if out_buf == 0 then
			rv = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(grps: u8[16], scratch: u8[48]), align 16
			addr_stack @grp_p, frame.grps
			addr_stack @scratch_p, frame.scratch
			addr.near @hex_p, _hex_digits

			// Load 8 big-endian u16 groups into host-order u16 array grps[0..7]
			i = 0
			while i <u 8 do
				t0 = i
				t0 <<= 1
				val = mem8[ip16 + t0]
				val <<= 8
				t0 += 1
				t1 = mem8[ip16 + t0]
				val |= t1
				t0 -= 1
				mem16[grp_p + t0] = val:32
				i += 1
			end

			// RFC 5952 §4.2: find leftmost longest run of >= 2 zero groups
			best_start = 8
			best_len = 0
			i = 0
			while i <u 8 do
				t0 = i
				t0 <<= 1
				val = mem16[grp_p + t0]
				if val == 0 then
					w = i
					while i <u 8 do
						t0 = i
						t0 <<= 1
						val = mem16[grp_p + t0]
						if val ~= 0 then
							break
						end
						i += 1
					end
					t1 = i
					t1 -= w
					if t1 >=u 2 then
						if t1 >u best_len then
							best_start = w
							best_len = t1
						end
					end
				else
					i += 1
				end
			end

			// Format canonical RFC 5952 string into scratch_p
			w = 0
			i = 0
			while i <u 8 do
				if best_len >=u 2 then
					if i == best_start then
						t0 = ':'
						mem8[scratch_p + w] = t0:32
						w += 1
						mem8[scratch_p + w] = t0:32
						w += 1
						i += best_len
						continue
					end
				end

				if i ~= 0 then
					t0 = best_start
					t0 += best_len
					if best_len <u 2 then
						t1 = ':'
						mem8[scratch_p + w] = t1:32
						w += 1
					elseif i ~= t0 then
						t1 = ':'
						mem8[scratch_p + w] = t1:32
						w += 1
					end
				end

				t0 = i
				t0 <<= 1
				val = mem16[grp_p + t0]

				// Emit 1..4 lowercase hex digits with no leading zeros
				// Nibble 3 (bits 12..15)
				t0 = val
				t0 >>= 12
				t0 &= 0xf
				t1 = 0
				if t0 ~= 0 then
					t0 = mem8[hex_p + t0]
					mem8[scratch_p + w] = t0:32
					w += 1
					t1 = 1
				end
				// Nibble 2 (bits 8..11)
				t0 = val
				t0 >>= 8
				t0 &= 0xf
				if t1 ~= 0 then
					t0 = mem8[hex_p + t0]
					mem8[scratch_p + w] = t0:32
					w += 1
				elseif t0 ~= 0 then
					t0 = mem8[hex_p + t0]
					mem8[scratch_p + w] = t0:32
					w += 1
					t1 = 1
				end
				// Nibble 1 (bits 4..7)
				t0 = val
				t0 >>= 4
				t0 &= 0xf
				if t1 ~= 0 then
					t0 = mem8[hex_p + t0]
					mem8[scratch_p + w] = t0:32
					w += 1
				elseif t0 ~= 0 then
					t0 = mem8[hex_p + t0]
					mem8[scratch_p + w] = t0:32
					w += 1
				end
				// Nibble 0 (bits 0..3) — always emitted
				t0 = val
				t0 &= 0xf
				t0 = mem8[hex_p + t0]
				mem8[scratch_p + w] = t0:32
				w += 1

				i += 1
			end

			if cap <u w then
				rv = 0
			else
				i = 0
				while i <u w do
					t0 = mem8[scratch_p + i]
					mem8[out_buf + i] = t0:32
					i += 1
				end
				rv = w
			end
		end
		ret
	end

parse_cidr_v4:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0
		let buf_s @ abi.s0, len_s @ abi.s1, ip_s @ abi.s2
		let pfx_s @ abi.s3, slash_s @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end
		if a3 == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf_s = a0
			len_s = a1
			ip_s = a2
			pfx_s = a3
			rv = 0

			slash_s = 0
			while slash_s <u len_s do
				t0 = mem8[buf_s + slash_s]
				if t0 == '/' then
					break
				end
				slash_s += 1
			end
			if slash_s == 0 then
				goto .fail
			end
			if slash_s >=u len_s then
				goto .fail
			end

			// Parse prefix length first so ip_s isn't clobbered on bad prefix
			a0 = buf_s
			a0 += slash_s
			a0 += 1
			a1 = len_s
			a1 -= slash_s
			a1 -= 1
			a2 = 32
			invoke _parse_prefix_dec
			if rv <s 0 then
				rv = 0
				goto .fail
			end
			len_s = rv

			a0 = buf_s
			a1 = slash_s
			a2 = ip_s
			invoke parse_ipv4
			if rv == 0 then
				goto .fail
			end
			mem8[pfx_s] = len_s:32
			rv = 1
			goto .done
			.fail:
			rv = 0
			.done:
		end
		ret
	end

match_cidr_v4:
	do
		let ip_be @ abi.arg0, net_be @ abi.arg1, pfx @ abi.arg2
		let diff @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		pfx &= 0xff
		if pfx >u 32 then
			rv = 0
			ret
		end
		if pfx == 0 then
			rv = 1
			ret
		end

		// XOR in network byte order, then bswap32 so MSB is octet 0 bit 7
		ip_be:32 ~= net_be:32
		diff = ip_be
		diff &= 0xff
		diff <<= 24
		t1 = ip_be
		t1 >>= 8
		t1 &= 0xff
		t1 <<= 16
		diff |= t1
		t1 = ip_be
		t1 >>= 16
		t1 &= 0xff
		t1 <<= 8
		diff |= t1
		t1 = ip_be
		t1 >>= 24
		t1 &= 0xff
		diff |= t1

		t1 = 32
		t1 -= pfx
		while t1 ~= 0 do
			diff:32 >>= 1
			t1 -= 1
		end
		if diff == 0 then
			rv = 1
		else
			rv = 0
		end
		ret
	end

parse_cidr_v6:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0
		let buf_s @ abi.s0, len_s @ abi.s1, ip_s @ abi.s2
		let pfx_s @ abi.s3, slash_s @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end
		if a3 == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf_s = a0
			len_s = a1
			ip_s = a2
			pfx_s = a3
			rv = 0

			slash_s = 0
			while slash_s <u len_s do
				t0 = mem8[buf_s + slash_s]
				if t0 == '/' then
					break
				end
				slash_s += 1
			end
			if slash_s == 0 then
				goto .fail
			end
			if slash_s >=u len_s then
				goto .fail
			end

			a0 = buf_s
			a0 += slash_s
			a0 += 1
			a1 = len_s
			a1 -= slash_s
			a1 -= 1
			a2 = 128
			invoke _parse_prefix_dec
			if rv <s 0 then
				rv = 0
				goto .fail
			end
			len_s = rv

			a0 = buf_s
			a1 = slash_s
			a2 = ip_s
			invoke parse_ipv6
			if rv == 0 then
				goto .fail
			end
			mem8[pfx_s] = len_s:32
			rv = 1
			goto .done
			.fail:
			rv = 0
			.done:
		end
		ret
	end

match_cidr_v6:
	do
		let ip16 @ abi.arg0, net16 @ abi.arg1, pfx @ abi.arg2
		let idx @ abi.arg3, nb @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if ip16 == 0 then
			rv = 0
			ret
		end
		if net16 == 0 then
			rv = 0
			ret
		end
		pfx &= 0xff
		if pfx >u 128 then
			rv = 0
			ret
		end

		idx = 0
		t0 = pfx
		t0 >>= 3
		while idx <u t0 do
			t1 = mem8[ip16 + idx]
			nb = mem8[net16 + idx]
			if t1 ~= nb then
				rv = 0
				ret
			end
			idx += 1
		end

		t0 = pfx
		t0 &= 7
		if t0 ~= 0 then
			t1 = mem8[ip16 + idx]
			nb = mem8[net16 + idx]
			t1 ~= nb
			nb = 8
			nb -= t0
			while nb ~= 0 do
				t1 >>= 1
				nb -= 1
			end
			if t1 ~= 0 then
				rv = 0
				ret
			end
		end

		rv = 1
		ret
	end

parse_mac:
	do
		let buf @ abi.arg0, len @ abi.arg1, out6 @ abi.arg2
		let idx @ abi.arg3, sep @ abi.arg4, pos @ abi.arg5
		let chv @ abi.t0, val @ abi.t1, rv @ abi.ret0
		let tmp_p @ abi.s0

		if buf == 0 then
			rv = 0
			ret
		end
		if out6 == 0 then
			rv = 0
			ret
		end
		if len ~= 17 then
			rv = 0
			ret
		end

		sep = mem8[buf + 2]
		if sep ~= ':' then
			if sep ~= '-' then
				rv = 0
				ret
			end
		end

		frame save abi.s0, locals(mac_tmp: u8[8]), align 16
			addr_stack @tmp_p, frame.mac_tmp
			idx = 0
			pos = 0
			while idx <u 6 do
				// High hex nibble
				chv = mem8[buf + pos]
				if chv >=u '0' then
					if chv <=u '9' then
						chv -= '0'
						goto .hi_ok
					end
				end
				if chv >=u 'a' then
					if chv <=u 'f' then
						chv -= 'a'
						chv += 10
						goto .hi_ok
					end
				end
				if chv >=u 'A' then
					if chv <=u 'F' then
						chv -= 'A'
						chv += 10
						goto .hi_ok
					end
				end
				goto .fail
				.hi_ok:
				val = chv
				val <<= 4

				// Low hex nibble
				pos += 1
				chv = mem8[buf + pos]
				if chv >=u '0' then
					if chv <=u '9' then
						chv -= '0'
						goto .lo_ok
					end
				end
				if chv >=u 'a' then
					if chv <=u 'f' then
						chv -= 'a'
						chv += 10
						goto .lo_ok
					end
				end
				if chv >=u 'A' then
					if chv <=u 'F' then
						chv -= 'A'
						chv += 10
						goto .lo_ok
					end
				end
				goto .fail
				.lo_ok:
				val |= chv
				mem8[tmp_p + idx] = val:32

				if idx <u 5 then
					pos += 1
					chv = mem8[buf + pos]
					if chv ~= sep then
						goto .fail
					end
				end
				pos += 1
				idx += 1
			end

			idx = 0
			while idx <u 6 do
				chv = mem8[tmp_p + idx]
				mem8[out6 + idx] = chv:32
				idx += 1
			end
			rv = 1
			goto .done
			.fail:
			rv = 0
			.done:
		end
		ret
	end

format_mac:
	do
		let mac6 @ abi.arg0, out_buf @ abi.arg1, cap @ abi.arg2
		let idx @ abi.arg3, hex_p @ abi.arg4
		let b @ abi.t0, chv @ abi.t1, rv @ abi.ret0

		if mac6 == 0 then
			rv = 0
			ret
		end
		if out_buf == 0 then
			rv = 0
			ret
		end
		if cap <u 17 then
			rv = 0
			ret
		end

		addr.near @hex_p, _hex_digits
		idx = 0
		while idx <u 6 do
			b = mem8[mac6 + idx]
			chv = b
			chv >>= 4
			chv &= 0xf
			chv = mem8[hex_p + chv]
			mem8[out_buf] = chv:32
			out_buf += 1

			chv = b
			chv &= 0xf
			chv = mem8[hex_p + chv]
			mem8[out_buf] = chv:32
			out_buf += 1

			if idx <u 5 then
				chv = ':'
				mem8[out_buf] = chv:32
				out_buf += 1
			end
			idx += 1
		end
		rv = 17
		ret
	end

end
