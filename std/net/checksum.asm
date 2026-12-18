// std/net/checksum.asm — Layer 1: RFC 1071 Internet Checksum & RFC 1624 Incremental Update
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Note: `src_be`/`dst_be` u32 arguments are in network byte order (wire bytes in memory order;
// on little-endian hosts byte 0 is in bits 0..7, matching `mem32` wire loads & `std/os/net.asm`).
// `l4_len` and returned checksums are in host byte order.
// Regions: text

module_version 1, 0, 0

// hydro: function sum_update(acc: u64, data: *const u8, len: usize): u64
contract sum_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function finish(acc: u64): u16
contract finish
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function checksum(data: *const u8, len: usize): u16
if_abi win64_x64
	contract checksum
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 48
		stack_net 0
	end
else
	contract checksum
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 32
		stack_net 0
	end
end

// hydro: function pseudo_ipv4(src_be: u32, dst_be: u32, proto: u8, l4_len: u16): u64
contract pseudo_ipv4
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pseudo_ipv6(src16: *const u8, dst16: *const u8, next_hdr: u8, l4_len: u32): u64
if_abi win64_x64
	contract pseudo_ipv6
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end
else
	contract pseudo_ipv6
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 48
		stack_net 0
	end
end

// hydro: function incremental_update(old_csum: u16, old_u16: u16, new_u16: u16): u16
contract incremental_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16

sum_update:
	do
		let in_acc @ abi.arg0, data @ abi.arg1, len @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, acc @ abi.ret0

		acc := in_acc
		if len == 0 then
			ret
		end

		// If previous chunk ended on an odd byte (bit 63 set), pair first byte as low byte
		if acc <s 0 then
			t0 = 1
			t0 <<= 63
			acc ~= t0
			t0 = mem8[data]
			acc += t0
			data += 1
			len -= 1
		end

		while len >=u 2 do
			t0 = mem8[data]
			t1 = mem8[data + 1]
			t0 <<= 8
			t0 |= t1
			acc += t0
			data += 2
			len -= 2
		end
		if len ~= 0 then
			t0 = mem8[data]
			t0 <<= 8
			acc += t0
			t0 = 1
			t0 <<= 63
			acc |= t0
		end
		ret
	end

finish:
	do
		let in_acc @ abi.arg0, carry @ abi.t0, acc @ abi.ret0

		acc := in_acc
		// Clear odd-byte streaming phase flag in bit 63 before folding carries
		carry = 1
		carry <<= 63
		carry = ~carry
		acc &= carry
		repeat
			carry = acc
			carry >>= 16
			acc &= 0xffff
			acc += carry
		until carry == 0
		acc = ~acc
		acc &= 0xffff
		ret
	end

checksum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0

		frame save abi.lr, align 16
			a2 = a1
			a1 = a0
			a0 = 0
			invoke sum_update
			a0 := rv
			invoke finish
		end
		ret
	end

pseudo_ipv4:
	do
		let src_be @ abi.arg0, dst_be @ abi.arg1
		let acc @ abi.arg2, l4_len @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		acc &= 0xff
		t0 = l4_len
		t0 &= 0xffff
		acc += t0

		// src_be bytes [b0, b1, b2, b3] -> words (b0<<8)|b1 and (b2<<8)|b3
		t0 = src_be
		t0 &= 0xff
		t0 <<= 8
		t1 = src_be
		t1 >>= 8
		t1 &= 0xff
		t0 |= t1
		acc += t0

		t0 = src_be
		t0 >>= 16
		t0 &= 0xff
		t0 <<= 8
		t1 = src_be
		t1 >>= 24
		t1 &= 0xff
		t0 |= t1
		acc += t0

		// dst_be bytes [b0, b1, b2, b3] -> words (b0<<8)|b1 and (b2<<8)|b3
		t0 = dst_be
		t0 &= 0xff
		t0 <<= 8
		t1 = dst_be
		t1 >>= 8
		t1 &= 0xff
		t0 |= t1
		acc += t0

		t0 = dst_be
		t0 >>= 16
		t0 &= 0xff
		t0 <<= 8
		t1 = dst_be
		t1 >>= 24
		t1 &= 0xff
		t0 |= t1
		acc += t0

		rv = acc
		ret
	end

pseudo_ipv6:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0
		let dst_s @ abi.s0, nh_s @ abi.s1, len_s @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			dst_s = a1
			nh_s = a2
			len_s = a3

			a1 = a0
			a0 = 0
			a2 = 16
			invoke sum_update

			a0 := rv
			a1 = dst_s
			a2 = 16
			invoke sum_update

			t0 = nh_s
			t0 &= 0xff
			rv += t0

			t0 = len_s
			t0 &= 0xffff
			rv += t0

			t0 = len_s
			t0 >>= 16
			t0 &= 0xffff
			rv += t0
		end
		ret
	end

incremental_update:
	do
		let old_c @ abi.arg0, old_w @ abi.arg1, new_w @ abi.arg2
		let acc @ abi.t0, tmp @ abi.t1, rv @ abi.ret0

		acc = old_c
		acc = ~acc
		acc &= 0xffff
		tmp = old_w
		tmp = ~tmp
		tmp &= 0xffff
		acc += tmp
		tmp = new_w
		tmp &= 0xffff
		acc += tmp

		tmp = acc
		tmp >>= 16
		acc &= 0xffff
		acc += tmp

		tmp = acc
		tmp >>= 16
		acc &= 0xffff
		acc += tmp

		acc = ~acc
		acc &= 0xffff
		rv = acc
		ret
	end

end
