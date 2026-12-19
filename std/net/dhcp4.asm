// std/net/dhcp4.asm — Layer 1: Freestanding RFC 2131/2132 DHCPv4 Codec
// Dependencies: none (genuinely freestanding, zero global mutable state, 0 bytes on import)
// Note: IPv4 `u32` fields (`ciaddr`, `yiaddr`, `siaddr`, `giaddr`, `server_id`,
// `subnet_mask`, `router`, `dns`, `req_ip`) and `*_be` arguments are in network byte
// order (wire bytes in memory order, matching `mem32` loads & `std/net/ip.asm`).
// `xid`, `flags`, and `lease_time` are in host byte order.
// Regions: text

module_version 1, 0, 0

DHCP_OP_REQUEST   = 1
DHCP_OP_REPLY     = 2
DHCP_MAGIC_COOKIE = 0x63825363
DHCP_FIXED_LEN    = 240

DHCP_OPT_PAD         = 0
DHCP_OPT_SUBNET_MASK = 1
DHCP_OPT_ROUTER      = 3
DHCP_OPT_DNS         = 6
DHCP_OPT_REQ_IP      = 50
DHCP_OPT_LEASE_TIME  = 51
DHCP_OPT_MSG_TYPE    = 53
DHCP_OPT_SERVER_ID   = 54
DHCP_OPT_PARAM_REQ   = 55
DHCP_OPT_END         = 255

DHCP_DISCOVER = 1
DHCP_OFFER    = 2
DHCP_REQUEST  = 3
DHCP_ACK      = 5
DHCP_NAK      = 6

struct Dhcp4Msg, layout=c
	op: u8
	htype: u8
	hlen: u8
	msg_type: u8
	xid: u32
	flags: u16
	_pad: u16
	ciaddr: u32
	yiaddr: u32
	siaddr: u32
	giaddr: u32
	chaddr: u8[6]
	_pad2: u8[2]
	server_id: u32
	subnet_mask: u32
	router: u32
	dns: u32
	lease_time: u32
	req_ip: u32
end
assert Dhcp4Msg.SIZE == 60

// hydro: function parse(buf: *const u8, len: usize, out_msg: *Dhcp4Msg): bool
contract parse
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function build_discover(buf: *u8, cap: usize, xid: u32, mac6: *const u8): usize
contract build_discover
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function build_request(buf: *u8, cap: usize, xid: u32, mac6: *const u8, req_ip_be: u32, server_id_be: u32): usize
if_abi win64_x64
	contract build_request
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
else
	contract build_request
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
end

// hydro: function build_reply(buf: *u8, cap: usize, msg: *const Dhcp4Msg): usize
contract build_reply
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

region text, align=16

parse:
	do
		let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2
		let pos @ abi.arg3, opt @ abi.s0, olen @ abi.s1
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		frame save abi.s0, abi.s1, align 16

			if buf == 0 then
				rv = 0
				goto .parse_done
			end
			if out == 0 then
				rv = 0
				goto .parse_done
			end
			if len <u 240 then
				rv = 0
				goto .parse_done
			end

			// Verify RFC 2131 magic cookie 0x63 0x82 0x53 0x63 at offset 236
			t0 = mem8[buf + 236]
			if t0 ~= 0x63 then
				rv = 0
				goto .parse_done
			end
			t0 = mem8[buf + 237]
			if t0 ~= 0x82 then
				rv = 0
				goto .parse_done
			end
			t0 = mem8[buf + 238]
			if t0 ~= 0x53 then
				rv = 0
				goto .parse_done
			end
			t0 = mem8[buf + 239]
			if t0 ~= 0x63 then
				rv = 0
				goto .parse_done
			end

			// Zero output struct (60 bytes)
			pos = 0
			t0 = 0
			while pos <u Dhcp4Msg.SIZE do
				mem32[out + pos] = t0
				pos += 4
			end

			// Fixed BOOTP/DHCPv4 header fields
			t0 = mem8[buf + 0]
			mem8[out + Dhcp4Msg.op] = t0
			t0 = mem8[buf + 1]
			mem8[out + Dhcp4Msg.htype] = t0
			t0 = mem8[buf + 2]
			mem8[out + Dhcp4Msg.hlen] = t0

			t0 = mem8[buf + 4]
			t0 <<= 8
			t1 = mem8[buf + 5]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[buf + 6]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[buf + 7]
			t0 |= t1
			mem32[out + Dhcp4Msg.xid] = t0

			t0 = mem8[buf + 10]
			t0 <<= 8
			t1 = mem8[buf + 11]
			t0 |= t1
			mem16[out + Dhcp4Msg.flags] = t0

			t0 = mem32[buf + 12]
			mem32[out + Dhcp4Msg.ciaddr] = t0
			t0 = mem32[buf + 16]
			mem32[out + Dhcp4Msg.yiaddr] = t0
			t0 = mem32[buf + 20]
			mem32[out + Dhcp4Msg.siaddr] = t0
			t0 = mem32[buf + 24]
			mem32[out + Dhcp4Msg.giaddr] = t0

			t0 = mem32[buf + 28]
			mem32[out + Dhcp4Msg.chaddr + 0] = t0
			t0 = mem16[buf + 32]
			mem16[out + Dhcp4Msg.chaddr + 4] = t0

			// Walk TLV options starting at offset 240
			pos = 240
			while pos <u len do
				opt = mem8[buf + pos]
				if opt == DHCP_OPT_PAD then
					pos += 1
				elseif opt == DHCP_OPT_END then
					break
				else
					t0 = pos
					t0 += 2
					if t0 >u len then
						rv = 0
						goto .parse_done
					end
					t0 = buf
					t0 += pos
					olen = mem8[t0 + 1]
					t1 = pos
					t1 += 2
					t1 += olen
					if t1 >u len then
						rv = 0
						goto .parse_done
					end

					match opt
						when DHCP_OPT_MSG_TYPE then
							if olen == 1 then
								t1 = mem8[t0 + 2]
								mem8[out + Dhcp4Msg.msg_type] = t1
							end
						when DHCP_OPT_SUBNET_MASK then
							if olen >=u 4 then
								t1 = mem32[t0 + 2]
								mem32[out + Dhcp4Msg.subnet_mask] = t1
							end
						when DHCP_OPT_ROUTER then
							if olen >=u 4 then
								t1 = mem32[t0 + 2]
								mem32[out + Dhcp4Msg.router] = t1
							end
						when DHCP_OPT_DNS then
							if olen >=u 4 then
								t1 = mem32[t0 + 2]
								mem32[out + Dhcp4Msg.dns] = t1
							end
						when DHCP_OPT_REQ_IP then
							if olen == 4 then
								t1 = mem32[t0 + 2]
								mem32[out + Dhcp4Msg.req_ip] = t1
							end
						when DHCP_OPT_LEASE_TIME then
							if olen == 4 then
								t1 = mem8[t0 + 2]
								t1 <<= 8
								opt = mem8[t0 + 3]
								t1 |= opt
								t1 <<= 8
								opt = mem8[t0 + 4]
								t1 |= opt
								t1 <<= 8
								opt = mem8[t0 + 5]
								t1 |= opt
								mem32[out + Dhcp4Msg.lease_time] = t1
							end
						when DHCP_OPT_SERVER_ID then
							if olen == 4 then
								t1 = mem32[t0 + 2]
								mem32[out + Dhcp4Msg.server_id] = t1
							end
					end

					pos += 2
					pos += olen
				end
			end

			rv = 1
			.parse_done:
		end
		ret
	end

build_discover:
	do
		let buf @ abi.arg0, cap @ abi.arg1, xid @ abi.arg2, mac6 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if mac6 == 0 then
			rv = 0
			ret
		end
		if cap <u 249 then
			rv = 0
			ret
		end

		// Zero 240-byte fixed header
		t0 = 0
		t1 = 0
		while t0 <u 240 do
			mem64[buf + t0] = t1
			t0 += 8
		end

		// op=BOOTREQUEST(1), htype=Ethernet(1), hlen=6
		t0 = DHCP_OP_REQUEST
		mem8[buf + 0] = t0
		t0 = 1
		mem8[buf + 1] = t0
		t0 = 6
		mem8[buf + 2] = t0

		// xid (BE32)
		t0 = xid
		t0 >>= 24
		mem8[buf + 4] = t0
		t0 = xid
		t0 >>= 16
		mem8[buf + 5] = t0
		t0 = xid
		t0 >>= 8
		mem8[buf + 6] = t0
		mem8[buf + 7] = xid

		// flags = 0x8000 (Broadcast)
		t0 = 0x80
		mem8[buf + 10] = t0

		// chaddr (6B MAC)
		t0 = mem32[mac6 + 0]
		mem32[buf + 28] = t0
		t0 = mem16[mac6 + 4]
		mem16[buf + 32] = t0

		// Magic cookie 0x63825363
		t0 = 0x63
		mem8[buf + 236] = t0
		t0 = 0x82
		mem8[buf + 237] = t0
		t0 = 0x53
		mem8[buf + 238] = t0
		t0 = 0x63
		mem8[buf + 239] = t0

		// Option 53: DHCP Message Type = DISCOVER (1)
		t0 = DHCP_OPT_MSG_TYPE
		mem8[buf + 240] = t0
		t0 = 1
		mem8[buf + 241] = t0
		t0 = DHCP_DISCOVER
		mem8[buf + 242] = t0

		// Option 55: Parameter Request List = [Subnet Mask, Router, DNS]
		t0 = DHCP_OPT_PARAM_REQ
		mem8[buf + 243] = t0
		t0 = 3
		mem8[buf + 244] = t0
		t0 = DHCP_OPT_SUBNET_MASK
		mem8[buf + 245] = t0
		t0 = DHCP_OPT_ROUTER
		mem8[buf + 246] = t0
		t0 = DHCP_OPT_DNS
		mem8[buf + 247] = t0

		// Option 255: End
		t0 = DHCP_OPT_END
		mem8[buf + 248] = t0

		rv = 249
		ret
	end

build_request:
	if_abi win64_x64
		do native
			test rcx, rcx
			jz .br_fail_w64
			test r9, r9
			jz .br_fail_w64
			cmp rdx, 261
			jb .br_fail_w64
			xor eax, eax
			xor r10d, r10d
			.br_zero_w64:
			mov qword [rcx + r10], rax
			add r10, 8
			cmp r10, 240
			jb .br_zero_w64
			mov byte [rcx + 0], DHCP_OP_REQUEST
			mov byte [rcx + 1], 1
			mov byte [rcx + 2], 6
			mov eax, r8d
			bswap eax
			mov dword [rcx + 4], eax
			mov byte [rcx + 10], 0x80
			mov eax, dword [r9 + 0]
			mov dword [rcx + 28], eax
			mov ax, word [r9 + 4]
			mov word [rcx + 32], ax
			mov byte [rcx + 236], 0x63
			mov byte [rcx + 237], 0x82
			mov byte [rcx + 238], 0x53
			mov byte [rcx + 239], 0x63
			mov byte [rcx + 240], DHCP_OPT_MSG_TYPE
			mov byte [rcx + 241], 1
			mov byte [rcx + 242], DHCP_REQUEST
			mov byte [rcx + 243], DHCP_OPT_REQ_IP
			mov byte [rcx + 244], 4
			mov eax, dword [rsp + 40]
			mov dword [rcx + 245], eax
			mov byte [rcx + 249], DHCP_OPT_SERVER_ID
			mov byte [rcx + 250], 4
			mov eax, dword [rsp + 48]
			mov dword [rcx + 251], eax
			mov byte [rcx + 255], DHCP_OPT_PARAM_REQ
			mov byte [rcx + 256], 3
			mov byte [rcx + 257], DHCP_OPT_SUBNET_MASK
			mov byte [rcx + 258], DHCP_OPT_ROUTER
			mov byte [rcx + 259], DHCP_OPT_DNS
			mov byte [rcx + 260], DHCP_OPT_END
			mov eax, 261
			ret
			.br_fail_w64:
			xor eax, eax
			ret
		end
else
	do
		let buf @ abi.arg0, cap @ abi.arg1, xid @ abi.arg2
		let mac6 @ abi.arg3, req_ip @ abi.arg4, srv_id @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if mac6 == 0 then
			rv = 0
			ret
		end
		if cap <u 261 then
			rv = 0
			ret
		end

		// Zero 240-byte fixed header
		t0 = 0
		t1 = 0
		while t0 <u 240 do
			mem64[buf + t0] = t1
			t0 += 8
		end

		// op=BOOTREQUEST(1), htype=Ethernet(1), hlen=6
		t0 = DHCP_OP_REQUEST
		mem8[buf + 0] = t0
		t0 = 1
		mem8[buf + 1] = t0
		t0 = 6
		mem8[buf + 2] = t0

		// xid (BE32)
		t0 = xid
		t0 >>= 24
		mem8[buf + 4] = t0
		t0 = xid
		t0 >>= 16
		mem8[buf + 5] = t0
		t0 = xid
		t0 >>= 8
		mem8[buf + 6] = t0
		mem8[buf + 7] = xid

		// flags = 0x8000 (Broadcast)
		t0 = 0x80
		mem8[buf + 10] = t0

		// chaddr (6B MAC)
		t0 = mem32[mac6 + 0]
		mem32[buf + 28] = t0
		t0 = mem16[mac6 + 4]
		mem16[buf + 32] = t0

		// Magic cookie 0x63825363
		t0 = 0x63
		mem8[buf + 236] = t0
		t0 = 0x82
		mem8[buf + 237] = t0
		t0 = 0x53
		mem8[buf + 238] = t0
		t0 = 0x63
		mem8[buf + 239] = t0

		// Option 53: DHCP Message Type = REQUEST (3)
		t0 = DHCP_OPT_MSG_TYPE
		mem8[buf + 240] = t0
		t0 = 1
		mem8[buf + 241] = t0
		t0 = DHCP_REQUEST
		mem8[buf + 242] = t0

		// Option 50: Requested IP Address (4B)
		t0 = DHCP_OPT_REQ_IP
		mem8[buf + 243] = t0
		t0 = 4
		mem8[buf + 244] = t0
		mem32[buf + 245] = req_ip

		// Option 54: Server Identifier (4B)
		t0 = DHCP_OPT_SERVER_ID
		mem8[buf + 249] = t0
		t0 = 4
		mem8[buf + 250] = t0
		mem32[buf + 251] = srv_id

		// Option 55: Parameter Request List = [Subnet Mask, Router, DNS]
		t0 = DHCP_OPT_PARAM_REQ
		mem8[buf + 255] = t0
		t0 = 3
		mem8[buf + 256] = t0
		t0 = DHCP_OPT_SUBNET_MASK
		mem8[buf + 257] = t0
		t0 = DHCP_OPT_ROUTER
		mem8[buf + 258] = t0
		t0 = DHCP_OPT_DNS
		mem8[buf + 259] = t0

		// Option 255: End
		t0 = DHCP_OPT_END
		mem8[buf + 260] = t0

		rv = 261
		ret
	end
	end

build_reply:
	do
		let out @ abi.arg0, cap @ abi.arg1, msg @ abi.arg2
		let pos @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let needed @ abi.s0
		frame save abi.s0, align 16
			if out == 0 then
				rv = 0
				goto .done
			end
			if msg == 0 then
				rv = 0
				goto .done
			end

			// Compute required option bytes: 240 fixed + 3 (msg_type) + 6 per present 4B opt + 1 (end)
			needed = 244
			t0 = mem32[msg + Dhcp4Msg.server_id]
			if t0 ~= 0 then
				needed += 6
			end
			t0 = mem32[msg + Dhcp4Msg.subnet_mask]
			if t0 ~= 0 then
				needed += 6
			end
			t0 = mem32[msg + Dhcp4Msg.router]
			if t0 ~= 0 then
				needed += 6
			end
			t0 = mem32[msg + Dhcp4Msg.dns]
			if t0 ~= 0 then
				needed += 6
			end
			t0 = mem32[msg + Dhcp4Msg.lease_time]
			if t0 ~= 0 then
				needed += 6
			end
			if cap <u needed then
				rv = 0
				goto .done
			end

			// Zero 240-byte fixed header
			pos = 0
			t0 = 0
			while pos <u 240 do
				mem64[out + pos] = t0
				pos += 8
			end

			// op=BOOTREPLY(2), htype=Ethernet(1), hlen=6
			t0 = DHCP_OP_REPLY
			mem8[out + 0] = t0
			t0 = 1
			mem8[out + 1] = t0
			t0 = 6
			mem8[out + 2] = t0

			// xid (BE32)
			t0 = mem32[msg + Dhcp4Msg.xid]
			t1 = t0
			t1 >>= 24
			mem8[out + 4] = t1
			t1 = t0
			t1 >>= 16
			mem8[out + 5] = t1
			t1 = t0
			t1 >>= 8
			mem8[out + 6] = t1
			mem8[out + 7] = t0

			// flags (BE16)
			t0 = mem16[msg + Dhcp4Msg.flags]
			t1 = t0
			t1 >>= 8
			mem8[out + 10] = t1
			mem8[out + 11] = t0

			// ciaddr, yiaddr, siaddr, giaddr (already wire BE32)
			t0 = mem32[msg + Dhcp4Msg.ciaddr]
			mem32[out + 12] = t0
			t0 = mem32[msg + Dhcp4Msg.yiaddr]
			mem32[out + 16] = t0
			t0 = mem32[msg + Dhcp4Msg.siaddr]
			mem32[out + 20] = t0
			t0 = mem32[msg + Dhcp4Msg.giaddr]
			mem32[out + 24] = t0

			// chaddr (6B MAC)
			t0 = mem32[msg + Dhcp4Msg.chaddr + 0]
			mem32[out + 28] = t0
			t0 = mem16[msg + Dhcp4Msg.chaddr + 4]
			mem16[out + 32] = t0

			// Magic cookie 0x63825363
			t0 = 0x63
			mem8[out + 236] = t0
			t0 = 0x82
			mem8[out + 237] = t0
			t0 = 0x53
			mem8[out + 238] = t0
			t0 = 0x63
			mem8[out + 239] = t0

			// Option 53: DHCP Message Type
			t0 = DHCP_OPT_MSG_TYPE
			mem8[out + 240] = t0
			t0 = 1
			mem8[out + 241] = t0
			t0 = mem8[msg + Dhcp4Msg.msg_type]
			mem8[out + 242] = t0
			pos = 243

			// Option 54: Server Identifier
			t0 = mem32[msg + Dhcp4Msg.server_id]
			if t0 ~= 0 then
				t1 = out
				t1 += pos
				needed = DHCP_OPT_SERVER_ID
				mem8[t1 + 0] = needed
				needed = 4
				mem8[t1 + 1] = needed
				mem32[t1 + 2] = t0
				pos += 6
			end

			// Option 1: Subnet Mask
			t0 = mem32[msg + Dhcp4Msg.subnet_mask]
			if t0 ~= 0 then
				t1 = out
				t1 += pos
				needed = DHCP_OPT_SUBNET_MASK
				mem8[t1 + 0] = needed
				needed = 4
				mem8[t1 + 1] = needed
				mem32[t1 + 2] = t0
				pos += 6
			end

			// Option 3: Router
			t0 = mem32[msg + Dhcp4Msg.router]
			if t0 ~= 0 then
				t1 = out
				t1 += pos
				needed = DHCP_OPT_ROUTER
				mem8[t1 + 0] = needed
				needed = 4
				mem8[t1 + 1] = needed
				mem32[t1 + 2] = t0
				pos += 6
			end

			// Option 6: DNS Server
			t0 = mem32[msg + Dhcp4Msg.dns]
			if t0 ~= 0 then
				t1 = out
				t1 += pos
				needed = DHCP_OPT_DNS
				mem8[t1 + 0] = needed
				needed = 4
				mem8[t1 + 1] = needed
				mem32[t1 + 2] = t0
				pos += 6
			end

			// Option 51: Lease Time (BE32 from host-order u32)
			t0 = mem32[msg + Dhcp4Msg.lease_time]
			if t0 ~= 0 then
				t1 = out
				t1 += pos
				needed = DHCP_OPT_LEASE_TIME
				mem8[t1 + 0] = needed
				needed = 4
				mem8[t1 + 1] = needed
				needed = t0
				needed >>= 24
				mem8[t1 + 2] = needed
				needed = t0
				needed >>= 16
				mem8[t1 + 3] = needed
				needed = t0
				needed >>= 8
				mem8[t1 + 4] = needed
				mem8[t1 + 5] = t0
				pos += 6
			end

			// Option 255: End
			t0 = DHCP_OPT_END
			mem8[out + pos] = t0
			pos += 1
			rv = pos
			.done:
		end
		ret
	end

end
