// std/net/rss.asm — Layer 1: Standard 40-Byte Toeplitz RSS Hash
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Note: `src_be`, `dst_be`, `sport_be`, `dport_be` are in network byte order (wire bytes
// in memory order, matching `mem32`/`mem16` loads from packet headers and `std/net/ip.asm`).
// For `hash(key40, data, len)` with `len > 36`, the 40-byte key wraps cyclically modulo 40.
// Regions: text

module_version 1, 0, 0

// hydro: function hash(key40: *const u8, data: *const u8, len: usize): u32
contract hash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function hash_ipv4(key40: *const u8, src_be: u32, dst_be: u32, sport_be: u16, dport_be: u16, include_ports: bool): u32
contract hash_ipv4
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function hash_ipv6(key40: *const u8, src16: *const u8, dst16: *const u8, sport_be: u16, dport_be: u16, include_ports: bool): u32
contract hash_ipv6
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region text, align=16

hash:
	do
		let key40 @ abi.arg0, data @ abi.arg1, len @ abi.arg2
		let k @ abi.arg3, k_idx @ abi.arg4, res @ abi.arg5
		let cur_b @ abi.t0, kb @ abi.t1, bit_cnt @ abi.s0
		let rv @ abi.ret0

		if key40 == 0 then
			rv = 0
			ret
		end
		if len ~= 0 then
			if data == 0 then
				rv = 0
				ret
			end
		end

		frame save abi.s0, align 16
			// Load initial 32-bit big-endian key window from key40[0..3]
			k:32 = mem8[key40]
			k:32 <<= 8
			cur_b = mem8[key40 + 1]
			k:32 |= cur_b:32
			k:32 <<= 8
			cur_b = mem8[key40 + 2]
			k:32 |= cur_b:32
			k:32 <<= 8
			cur_b = mem8[key40 + 3]
			k:32 |= cur_b:32

			res = 0
			k_idx = 4
			while len ~= 0 do
				cur_b = mem8[data]
				kb = mem8[key40 + k_idx]
				k_idx += 1
				if k_idx == 40 then
					k_idx = 0
				end
				bit_cnt = 8
				repeat
					if cur_b >=u 128 then
						res:32 ~= k:32
					end
					cur_b <<= 1
					cur_b &= 0xff
					k:32 <<= 1
					if kb >=u 128 then
						k:32 |= 1
					end
					kb <<= 1
					kb &= 0xff
					bit_cnt -= 1
				until bit_cnt == 0
				data += 1
				len -= 1
			end
			rv:32 = res:32
		end
		ret
	end

hash_ipv4:
	do
		let key40 @ abi.arg0, src_be @ abi.arg1, dst_be @ abi.arg2
		let sport_be @ abi.arg3, dport_be @ abi.arg4, inc_ports @ abi.arg5
		let rv @ abi.ret0

		if key40 == 0 then
			rv = 0
			ret
		end
		inc_ports &= 0xff

		frame save abi.lr, locals(buf: u8[16]), align 16
			mem32[stack + frame.buf + 0] = src_be:32
			mem32[stack + frame.buf + 4] = dst_be:32
			if inc_ports ~= 0 then
				mem16[stack + frame.buf + 8] = sport_be:32
				mem16[stack + frame.buf + 10] = dport_be:32
				dst_be = 12
			else
				dst_be = 8
			end
			addr_stack @src_be, frame.buf
			invoke hash
		end
		ret
	end

hash_ipv6:
	do
		let key40 @ abi.arg0, src16 @ abi.arg1, dst16 @ abi.arg2
		let sport_be @ abi.arg3, dport_be @ abi.arg4, inc_ports @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if key40 == 0 then
			rv = 0
			ret
		end
		if src16 == 0 then
			rv = 0
			ret
		end
		if dst16 == 0 then
			rv = 0
			ret
		end
		inc_ports &= 0xff

		frame save abi.lr, locals(buf: u8[40]), align 16
			t0 = mem64[src16 + 0]
			t1 = mem64[src16 + 8]
			mem64[stack + frame.buf + 0] = t0
			mem64[stack + frame.buf + 8] = t1

			t0 = mem64[dst16 + 0]
			t1 = mem64[dst16 + 8]
			mem64[stack + frame.buf + 16] = t0
			mem64[stack + frame.buf + 24] = t1

			if inc_ports ~= 0 then
				mem16[stack + frame.buf + 32] = sport_be:32
				mem16[stack + frame.buf + 34] = dport_be:32
				dst16 = 36
			else
				dst16 = 32
			end
			addr_stack @src16, frame.buf
			invoke hash
		end
		ret
	end

end
