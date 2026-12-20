// std/net/wire.asm — Layer 1: Freestanding L2-L4 Wire Packet Codecs
// Dependencies: std/net/checksum.asm (zero OS/syscall references, 0 bytes on import)
// Covers: Ethernet II + 802.1Q/802.1ad VLAN, ARP (RFC 826), IPv4 (RFC 791),
// IPv6 (RFC 8200), ICMPv4 (RFC 792), ICMPv6/NDP (RFC 4443/4861), UDP (RFC 768),
// TCP + MSS/WScale/SACK-Perm/Timestamps options (RFC 9293/7323).
// Note: IPv4 `u32` address fields (`src`, `dst`, `spa`, `tpa`) and ICMP `rest_u32`/
// `flags_be` are in network byte order (wire bytes in memory order; on little-endian
// hosts byte 0 is in bits 0..7, matching `mem32` loads & `std/net/checksum.asm`).
// Decoded header counts, ports, lengths, ethertypes, seq/ack, and timestamps are in host order.
// Regions: text

module_version 1, 0, 0

import "std/net/checksum.asm" as csum

// EtherTypes (host byte order)
ETH_IPV4 = 0x0800
ETH_ARP  = 0x0806
ETH_VLAN = 0x8100
ETH_QINQ = 0x88A8
ETH_IPV6 = 0x86DD

// IP protocol numbers
PROTO_ICMP   = 1
PROTO_TCP    = 6
PROTO_UDP    = 17
PROTO_ICMPV6 = 58

// ARP opcodes
ARP_REQUEST = 1
ARP_REPLY   = 2

// ICMPv4 types
ICMP4_ECHO_REPLY    = 0
ICMP4_DEST_UNREACH  = 3
ICMP4_ECHO_REQ      = 8
ICMP4_TIME_EXCEEDED = 11

// ICMPv6 / NDP types
ICMP6_ECHO_REQ   = 128
ICMP6_ECHO_REPLY = 129
ICMP6_NDP_RS     = 133 // advise:ignore enum-opportunity
ICMP6_NDP_RA     = 134
ICMP6_NDP_NS     = 135
ICMP6_NDP_NA     = 136

// TCP flags
TCP_FIN = 0x01
TCP_SYN = 0x02
TCP_RST = 0x04
TCP_PSH = 0x08
TCP_ACK = 0x10
TCP_URG = 0x20
TCP_ECE = 0x40
TCP_CWR = 0x80

// TCP option kinds
TCP_OPT_EOL       = 0 // advise:ignore enum-opportunity
TCP_OPT_NOP       = 1
TCP_OPT_MSS       = 2
TCP_OPT_WSCALE    = 3
TCP_OPT_SACK_PERM = 4
TCP_OPT_SACK      = 5
TCP_OPT_TS        = 8

struct EthFrame, layout=c
	dst: u8[6]
	src: u8[6]
	ethertype: u16
	outer_vlan: u16
	inner_vlan: u16
	vlan_count: u8
	_pad: u8
	payload_off: u32
	payload_len: u32
end
assert EthFrame.SIZE == 28

struct EthBuildDesc, layout=c
	dst_mac: u64
	src_mac: u64
	ethertype: u16
	vlan_tci: u16
	_pad: u32
end
assert EthBuildDesc.SIZE == 24

struct ArpPacket, layout=c
	htype: u16
	ptype: u16
	hlen: u8
	plen: u8
	oper: u16
	sha: u8[6]
	_pad: u8[2]
	spa: u32
	tha: u8[6]
	_pad2: u8[2]
	tpa: u32
end
assert ArpPacket.SIZE == 32

struct Ipv4Hdr, layout=c
	ihl: u8
	dscp_ecn: u8
	total_len: u16
	id: u16
	flags_frag: u16
	ttl: u8
	proto: u8
	checksum: u16
	src: u32
	dst: u32
	payload_off: u32
	payload_len: u32
end
assert Ipv4Hdr.SIZE == 28

struct Ipv6Hdr, layout=c
	ver_tc_fl: u32
	payload_len: u16
	next_hdr: u8
	hop_limit: u8
	src: u8[16]
	dst: u8[16]
	payload_off: u32
end
assert Ipv6Hdr.SIZE == 44

struct IcmpHdr, layout=c
	type: u8
	code: u8
	checksum: u16
	rest_u32: u32
	payload_off: u32
	payload_len: u32
end
assert IcmpHdr.SIZE == 16

struct NdpBuildDesc, layout=c
	type: u8
	opt_type: u8
	_pad: u16
	flags_be: u32
	target: u8[16]
	mac: u8[6]
	_pad2: u8[2]
end
assert NdpBuildDesc.SIZE == 32

struct UdpHdr, layout=c
	src_port: u16
	dst_port: u16
	length: u16
	checksum: u16
	payload_off: u32
	payload_len: u32
end
assert UdpHdr.SIZE == 16

struct UdpBuildDesc, layout=c
	ip: u64
	udp: u64
	payload: u64
	payload_len: u64
end
assert UdpBuildDesc.SIZE == 32

struct TcpHdr, layout=c
	src_port: u16
	dst_port: u16
	seq: u32
	ack: u32
	data_off: u8
	flags: u8
	window: u16
	checksum: u16
	urgent: u16
	payload_off: u32
	payload_len: u32
	mss: u16
	wscale: u8
	has_sack_perm: u8
	has_ts: u8
	_pad: u8[3]
	ts_val: u32
	ts_ecr: u32
end
assert TcpHdr.SIZE == 44

struct TcpBuildDesc, layout=c
	ip: u64
	tcp: u64
	payload: u64
	payload_len: u64
end
assert TcpBuildDesc.SIZE == 32

// hydro: function parse_eth(buf: *const u8, len: usize, out_eth: *EthFrame): bool
contract parse_eth
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function build_eth(buf: *u8, cap: usize, dst_mac: *const u8, src_mac: *const u8, ethertype: u16, vlan_tci: u16): usize
if_abi win64_x64
else
	contract build_eth
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end
end

// hydro: function build_eth_desc(buf: *u8, cap: usize, desc: *const EthBuildDesc): usize
contract build_eth_desc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_arp(buf: *const u8, len: usize, out_arp: *ArpPacket): bool
contract parse_arp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function build_arp(buf: *u8, cap: usize, arp: *const ArpPacket): usize
contract build_arp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_ipv4(buf: *const u8, len: usize, out_ip: *Ipv4Hdr): bool
contract parse_ipv4
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function build_ipv4(buf: *u8, cap: usize, hdr: *const Ipv4Hdr): usize
contract build_ipv4
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function parse_ipv6(buf: *const u8, len: usize, out_ip6: *Ipv6Hdr): bool
contract parse_ipv6
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function build_ipv6(buf: *u8, cap: usize, hdr: *const Ipv6Hdr): usize
contract build_ipv6
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_icmp(buf: *const u8, len: usize, out_icmp: *IcmpHdr): bool
contract parse_icmp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function build_icmp4(buf: *u8, cap: usize, hdr: *const IcmpHdr, payload: *const u8, payload_len: usize): usize
if_abi win64_x64
else
	contract build_icmp4
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end
end

// hydro: function build_icmp6_ndp(buf: *u8, cap: usize, src16: *const u8, dst16: *const u8, ndp_desc: *const NdpBuildDesc): usize
if_abi win64_x64
else
	contract build_icmp6_ndp
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end
end

// hydro: function parse_udp(buf: *const u8, len: usize, out_udp: *UdpHdr): bool
contract parse_udp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function build_udp_v4(buf: *u8, cap: usize, ip: *const Ipv4Hdr, udp: *const UdpHdr, payload: *const u8, payload_len: usize): usize
if_abi win64_x64
else
	contract build_udp_v4
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end
end

// hydro: function build_udp_v4_desc(buf: *u8, cap: usize, desc: *const UdpBuildDesc): usize
contract build_udp_v4_desc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function parse_tcp(buf: *const u8, len: usize, out_tcp: *TcpHdr): bool
contract parse_tcp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function build_tcp_syn_v4(buf: *u8, cap: usize, ip: *const Ipv4Hdr, tcp: *const TcpHdr): usize
contract build_tcp_syn_v4
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function build_tcp_v4(buf: *u8, cap: usize, desc: *const TcpBuildDesc): usize
contract build_tcp_v4
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region text, align=16

// ---- Ethernet II + 802.1Q / 802.1ad VLAN ----

parse_eth:
	do
		let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2
		let off @ abi.s0, etype @ abi.s1, vcnt @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if out == 0 then
			rv = 0
			ret
		end
		if len <u 14 then
			rv = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			// Copy dst (6B) and src (6B) MAC addresses
			t0 = mem32[buf + 0]
			mem32[out + EthFrame.dst + 0] = t0
			t0 = mem16[buf + 4]
			mem16[out + EthFrame.dst + 4] = t0
			t0 = mem32[buf + 6]
			mem32[out + EthFrame.src + 0] = t0
			t0 = mem16[buf + 10]
			mem16[out + EthFrame.src + 4] = t0

			// Initial EtherType at bytes 12..13
			etype = mem8[buf + 12]
			etype <<= 8
			t0 = mem8[buf + 13]
			etype |= t0

			off = 14
			vcnt = 0
			t0 = 0
			mem16[out + EthFrame.outer_vlan] = t0
			mem16[out + EthFrame.inner_vlan] = t0
			mem8[out + EthFrame._pad] = t0

			// Strip up to 2 stacked 802.1Q (0x8100) / 802.1ad (0x88A8) VLAN tags
			t0 = ETH_VLAN
			t1 = ETH_QINQ
			if etype == t0 then
				goto .vlan1
			end
			if etype == t1 then
				goto .vlan1
			end
			goto .done_vlan

			.vlan1:
			t0 = off
			t0 += 4
			if t0 >u len then
				rv = 0
				goto .done
			end
			t0 = buf
			t0 += off
			t1 = mem8[t0 + 0]
			t1 <<= 8
			vcnt = mem8[t0 + 1]
			t1 |= vcnt
			mem16[out + EthFrame.outer_vlan] = t1

			etype = mem8[t0 + 2]
			etype <<= 8
			t1 = mem8[t0 + 3]
			etype |= t1
			off += 4
			vcnt = 1

			// Check for second stacked VLAN tag
			t0 = ETH_VLAN
			t1 = ETH_QINQ
			if etype == t0 then
				goto .vlan2
			end
			if etype == t1 then
				goto .vlan2
			end
			goto .done_vlan

			.vlan2:
			t0 = off
			t0 += 4
			if t0 >u len then
				rv = 0
				goto .done
			end
			t0 = buf
			t0 += off
			t1 = mem8[t0 + 0]
			t1 <<= 8
			vcnt = mem8[t0 + 1]
			t1 |= vcnt
			mem16[out + EthFrame.inner_vlan] = t1

			etype = mem8[t0 + 2]
			etype <<= 8
			t1 = mem8[t0 + 3]
			etype |= t1
			off += 4
			vcnt = 2

			.done_vlan:
			mem16[out + EthFrame.ethertype] = etype
			mem8[out + EthFrame.vlan_count] = vcnt
			mem32[out + EthFrame.payload_off] = off
			t0 = len
			t0 -= off
			mem32[out + EthFrame.payload_len] = t0
			rv = 1
			.done:
		end
		ret
	end

build_eth_desc:
	do
		let buf @ abi.arg0, cap @ abi.arg1, desc @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if desc == 0 then
			rv = 0
			ret
		end
		t0 = mem64[desc + EthBuildDesc.dst_mac]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[desc + EthBuildDesc.src_mac]
		if t0 == 0 then
			rv = 0
			ret
		end

		t0 = mem16[desc + EthBuildDesc.vlan_tci]
		if t0 == 0 then
			if cap <u 14 then
				rv = 0
				ret
			end
		else
			if cap <u 18 then
				rv = 0
				ret
			end
		end

		// Write dst MAC (6B) and src MAC (6B)
		t0 = mem64[desc + EthBuildDesc.dst_mac]
		t1 = mem32[t0 + 0]
		mem32[buf + 0] = t1
		t1 = mem16[t0 + 4]
		mem16[buf + 4] = t1
		t0 = mem64[desc + EthBuildDesc.src_mac]
		t1 = mem32[t0 + 0]
		mem32[buf + 6] = t1
		t1 = mem16[t0 + 4]
		mem16[buf + 10] = t1

		t0 = mem16[desc + EthBuildDesc.vlan_tci]
		if t0 == 0 then
			t0 = mem16[desc + EthBuildDesc.ethertype]
			t1 = t0
			t1 >>= 8
			mem8[buf + 12] = t1
			mem8[buf + 13] = t0
			rv = 14
			ret
		end

		// 802.1Q VLAN tag (0x8100, TCI, EtherType)
		t1 = 0x81
		mem8[buf + 12] = t1
		t1 = 0x00
		mem8[buf + 13] = t1
		t1 = t0
		t1 >>= 8
		mem8[buf + 14] = t1
		mem8[buf + 15] = t0
		t0 = mem16[desc + EthBuildDesc.ethertype]
		t1 = t0
		t1 >>= 8
		mem8[buf + 16] = t1
		mem8[buf + 17] = t0
		rv = 18
		ret
	end

if_abi win64_x64
else
	build_eth:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0
			frame save abi.lr, locals(ed: EthBuildDesc), align 16
				mem64[stack + frame.ed + EthBuildDesc.dst_mac] = a2
				mem64[stack + frame.ed + EthBuildDesc.src_mac] = a3
				mem16[stack + frame.ed + EthBuildDesc.ethertype] = a4
				mem16[stack + frame.ed + EthBuildDesc.vlan_tci] = a5
				addr_stack @a2, frame.ed
				invoke build_eth_desc
			end
			ret
		end
end

// ---- ARP (RFC 826) ----

parse_arp:
	do
		let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if out == 0 then
			rv = 0
			ret
		end
		if len <u 28 then
			rv = 0
			ret
		end

		t0 = mem8[buf + 4]
		if t0 ~= 6 then
			rv = 0
			ret
		end
		t1 = mem8[buf + 5]
		if t1 ~= 4 then
			rv = 0
			ret
		end
		mem8[out + ArpPacket.hlen] = t0
		mem8[out + ArpPacket.plen] = t1

		t0 = mem8[buf + 0]
		t0 <<= 8
		t1 = mem8[buf + 1]
		t0 |= t1
		mem16[out + ArpPacket.htype] = t0

		t0 = mem8[buf + 2]
		t0 <<= 8
		t1 = mem8[buf + 3]
		t0 |= t1
		mem16[out + ArpPacket.ptype] = t0

		t0 = mem8[buf + 6]
		t0 <<= 8
		t1 = mem8[buf + 7]
		t0 |= t1
		mem16[out + ArpPacket.oper] = t0

		t0 = mem32[buf + 8]
		mem32[out + ArpPacket.sha + 0] = t0
		t0 = mem16[buf + 12]
		mem16[out + ArpPacket.sha + 4] = t0
		t0 = 0
		mem16[out + ArpPacket._pad] = t0

		t0 = mem32[buf + 14]
		mem32[out + ArpPacket.spa] = t0

		t0 = mem32[buf + 18]
		mem32[out + ArpPacket.tha + 0] = t0
		t0 = mem16[buf + 22]
		mem16[out + ArpPacket.tha + 4] = t0
		t0 = 0
		mem16[out + ArpPacket._pad2] = t0

		t0 = mem32[buf + 24]
		mem32[out + ArpPacket.tpa] = t0

		rv = 1
		ret
	end

build_arp:
	do
		let buf @ abi.arg0, cap @ abi.arg1, arp @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if arp == 0 then
			rv = 0
			ret
		end
		if cap <u 28 then
			rv = 0
			ret
		end

		// htype=1 (Ethernet), ptype=0x0800 (IPv4), hlen=6, plen=4
		t1 = 0
		mem8[buf + 0] = t1
		t1 = 1
		mem8[buf + 1] = t1
		t1 = 0x08
		mem8[buf + 2] = t1
		t1 = 0x00
		mem8[buf + 3] = t1
		t1 = 6
		mem8[buf + 4] = t1
		t1 = 4
		mem8[buf + 5] = t1

		t0 = mem16[arp + ArpPacket.oper]
		t1 = t0
		t1 >>= 8
		mem8[buf + 6] = t1
		mem8[buf + 7] = t0

		t1 = mem32[arp + ArpPacket.sha + 0]
		mem32[buf + 8] = t1
		t1 = mem16[arp + ArpPacket.sha + 4]
		mem16[buf + 12] = t1
		t1 = mem32[arp + ArpPacket.spa]
		mem32[buf + 14] = t1

		t1 = mem32[arp + ArpPacket.tha + 0]
		mem32[buf + 18] = t1
		t1 = mem16[arp + ArpPacket.tha + 4]
		mem16[buf + 22] = t1
		t1 = mem32[arp + ArpPacket.tpa]
		mem32[buf + 24] = t1

		rv = 28
		ret
	end

// ---- IPv4 (RFC 791) ----

parse_ipv4:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let buf @ abi.s0, len @ abi.s1, out @ abi.s2
		let hdr_len @ abi.s3, tot_len @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end
		if a1 <u 20 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			len = a1
			out = a2

			t0 = mem8[buf + 0]
			t1 = t0
			t1 >>= 4
			if t1 ~= 4 then
				rv = 0
				goto .done
			end
			t0 &= 0x0f
			if t0 <u 5 then
				rv = 0
				goto .done
			end
			mem8[out + Ipv4Hdr.ihl] = t0
			hdr_len = t0
			hdr_len <<= 2
			if hdr_len >u len then
				rv = 0
				goto .done
			end

			tot_len = mem8[buf + 2]
			tot_len <<= 8
			t1 = mem8[buf + 3]
			tot_len |= t1
			if tot_len <u hdr_len then
				rv = 0
				goto .done
			end
			if tot_len >u len then
				rv = 0
				goto .done
			end

			// Verify RFC 1071 IPv4 header checksum == 0
			a0 = buf
			a1 = hdr_len
			invoke csum.checksum
			if rv ~= 0 then
				rv = 0
				goto .done
			end

			t0 = mem8[buf + 1]
			mem8[out + Ipv4Hdr.dscp_ecn] = t0
			mem16[out + Ipv4Hdr.total_len] = tot_len

			t0 = mem8[buf + 4]
			t0 <<= 8
			t1 = mem8[buf + 5]
			t0 |= t1
			mem16[out + Ipv4Hdr.id] = t0

			t0 = mem8[buf + 6]
			t0 <<= 8
			t1 = mem8[buf + 7]
			t0 |= t1
			mem16[out + Ipv4Hdr.flags_frag] = t0

			t0 = mem8[buf + 8]
			mem8[out + Ipv4Hdr.ttl] = t0
			t0 = mem8[buf + 9]
			mem8[out + Ipv4Hdr.proto] = t0

			t0 = mem8[buf + 10]
			t0 <<= 8
			t1 = mem8[buf + 11]
			t0 |= t1
			mem16[out + Ipv4Hdr.checksum] = t0

			t0 = mem32[buf + 12]
			mem32[out + Ipv4Hdr.src] = t0
			t0 = mem32[buf + 16]
			mem32[out + Ipv4Hdr.dst] = t0

			mem32[out + Ipv4Hdr.payload_off] = hdr_len
			t0 = tot_len
			t0 -= hdr_len
			mem32[out + Ipv4Hdr.payload_len] = t0
			rv = 1
			.done:
		end
		ret
	end

build_ipv4:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let buf @ abi.s0

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end
		if a1 <u 20 then
			rv = 0
			ret
		end

		t0 = mem32[a2 + Ipv4Hdr.payload_len]
		t1 = 65515
		if t0 >u t1 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, align 16
			buf = a0

			// ver=4, ihl=5, dscp_ecn
			t1 = 0x45
			mem8[buf + 0] = t1
			t1 = mem8[a2 + Ipv4Hdr.dscp_ecn]
			mem8[buf + 1] = t1

			// total_len = 20 + payload_len (BE16)
			t0 += 20
			t1 = t0
			t1 >>= 8
			mem8[buf + 2] = t1
			mem8[buf + 3] = t0

			// id (BE16)
			t0 = mem16[a2 + Ipv4Hdr.id]
			t1 = t0
			t1 >>= 8
			mem8[buf + 4] = t1
			mem8[buf + 5] = t0

			// flags_frag (BE16)
			t0 = mem16[a2 + Ipv4Hdr.flags_frag]
			t1 = t0
			t1 >>= 8
			mem8[buf + 6] = t1
			mem8[buf + 7] = t0

			// ttl, proto, checksum=0
			t0 = mem8[a2 + Ipv4Hdr.ttl]
			mem8[buf + 8] = t0
			t0 = mem8[a2 + Ipv4Hdr.proto]
			mem8[buf + 9] = t0
			t0 = 0
			mem16[buf + 10] = t0

			// src, dst (wire-order u32)
			t0 = mem32[a2 + Ipv4Hdr.src]
			mem32[buf + 12] = t0
			t0 = mem32[a2 + Ipv4Hdr.dst]
			mem32[buf + 16] = t0

			// Compute RFC 1071 header checksum
			a0 = buf
			a1 = 20
			invoke csum.checksum
			t0 = rv
			t0 >>= 8
			mem8[buf + 10] = t0
			mem8[buf + 11] = rv
			rv = 20
		end
		ret
	end

// ---- IPv6 (RFC 8200) ----

parse_ipv6:
	do
		let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2
		let plen @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if out == 0 then
			rv = 0
			ret
		end
		if len <u 40 then
			rv = 0
			ret
		end

		t0 = mem8[buf + 0]
		t1 = t0
		t1 >>= 4
		if t1 ~= 6 then
			rv = 0
			ret
		end

		plen = mem8[buf + 4]
		plen <<= 8
		t1 = mem8[buf + 5]
		plen |= t1

		t1 = plen
		t1 += 40
		if t1 >u len then
			rv = 0
			ret
		end

		t1 = t0
		t1 <<= 8
		t0 = mem8[buf + 1]
		t1 |= t0
		t1 <<= 8
		t0 = mem8[buf + 2]
		t1 |= t0
		t1 <<= 8
		t0 = mem8[buf + 3]
		t1 |= t0
		mem32[out + Ipv6Hdr.ver_tc_fl] = t1
		mem16[out + Ipv6Hdr.payload_len] = plen

		t0 = mem8[buf + 6]
		mem8[out + Ipv6Hdr.next_hdr] = t0
		t0 = mem8[buf + 7]
		mem8[out + Ipv6Hdr.hop_limit] = t0

		t0 = mem64[buf + 8]
		mem64[out + Ipv6Hdr.src + 0] = t0
		t0 = mem64[buf + 16]
		mem64[out + Ipv6Hdr.src + 8] = t0
		t0 = mem64[buf + 24]
		mem64[out + Ipv6Hdr.dst + 0] = t0
		t0 = mem64[buf + 32]
		mem64[out + Ipv6Hdr.dst + 8] = t0

		t0 = 40
		mem32[out + Ipv6Hdr.payload_off] = t0
		rv = 1
		ret
	end

build_ipv6:
	do
		let buf @ abi.arg0, cap @ abi.arg1, hdr @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if hdr == 0 then
			rv = 0
			ret
		end
		if cap <u 40 then
			rv = 0
			ret
		end

		// Version=6, TC=0, FlowLabel=0
		t1 = 0x60
		mem8[buf + 0] = t1
		t1 = 0
		mem8[buf + 1] = t1
		mem16[buf + 2] = t1

		// payload_len (BE16), next_hdr, hop_limit
		t0 = mem16[hdr + Ipv6Hdr.payload_len]
		t1 = t0
		t1 >>= 8
		mem8[buf + 4] = t1
		mem8[buf + 5] = t0
		t1 = mem8[hdr + Ipv6Hdr.next_hdr]
		mem8[buf + 6] = t1
		t1 = mem8[hdr + Ipv6Hdr.hop_limit]
		mem8[buf + 7] = t1

		// Copy 16-byte src and dst addresses
		t1 = mem64[hdr + Ipv6Hdr.src + 0]
		mem64[buf + 8] = t1
		t1 = mem64[hdr + Ipv6Hdr.src + 8]
		mem64[buf + 16] = t1
		t1 = mem64[hdr + Ipv6Hdr.dst + 0]
		mem64[buf + 24] = t1
		t1 = mem64[hdr + Ipv6Hdr.dst + 8]
		mem64[buf + 32] = t1

		rv = 40
		ret
	end

// ---- ICMPv4 & ICMPv6 / NDP ----

parse_icmp:
	do
		let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if out == 0 then
			rv = 0
			ret
		end
		if len <u 8 then
			rv = 0
			ret
		end

		t0 = mem8[buf + 0]
		mem8[out + IcmpHdr.type] = t0
		t0 = mem8[buf + 1]
		mem8[out + IcmpHdr.code] = t0

		t0 = mem8[buf + 2]
		t0 <<= 8
		t1 = mem8[buf + 3]
		t0 |= t1
		mem16[out + IcmpHdr.checksum] = t0

		t0 = mem32[buf + 4]
		mem32[out + IcmpHdr.rest_u32] = t0

		t0 = 8
		mem32[out + IcmpHdr.payload_off] = t0
		t0 = len
		t0 -= 8
		mem32[out + IcmpHdr.payload_len] = t0
		rv = 1
		ret
	end

if_abi win64_x64
else
	build_icmp4:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
			let buf @ abi.s0, tot @ abi.s1

			if a0 == 0 then
				rv = 0
				ret
			end
			if a2 == 0 then
				rv = 0
				ret
			end
			if a4 ~= 0 then
				if a3 == 0 then
					rv = 0
					ret
				end
			end
			t1 = 65527
			if a4 >u t1 then
				rv = 0
				ret
			end
			t1 = a4
			t1 += 8
			if t1 >u a1 then
				rv = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, align 16
				buf = a0
				tot = a4
				tot += 8

				t0 = mem8[a2 + IcmpHdr.type]
				mem8[buf + 0] = t0
				t0 = mem8[a2 + IcmpHdr.code]
				mem8[buf + 1] = t0
				t0 = 0
				mem16[buf + 2] = t0
				t0 = mem32[a2 + IcmpHdr.rest_u32]
				mem32[buf + 4] = t0

				// Copy payload bytes
				a1 = 0
				while a1 <u a4 do
					t0 = mem8[a3 + a1]
					t1 = buf
					t1 += a1
					mem8[t1 + 8] = t0
					a1 += 1
				end

				a0 = buf
				a1 = tot
				invoke csum.checksum
				t0 = rv
				t0 >>= 8
				mem8[buf + 2] = t0
				mem8[buf + 3] = rv
				rv = tot
			end
			ret
		end
end

if_abi win64_x64
else
	build_icmp6_ndp:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
			let buf @ abi.s0, tot @ abi.s1, src16 @ abi.s2, dst16 @ abi.s3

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
			if a4 == 0 then
				rv = 0
				ret
			end

			t0 = mem8[a4 + NdpBuildDesc.opt_type]
			if t0 == 0 then
				t1 = 24
			else
				t1 = 32
			end
			if a1 <u t1 then
				rv = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				buf = a0
				tot = t1
				src16 = a2
				dst16 = a3

				// 8-byte ICMPv6 header + 16-byte Target Address
				t1 = mem8[a4 + NdpBuildDesc.type]
				mem8[buf + 0] = t1
				t1 = 0
				mem8[buf + 1] = t1
				mem16[buf + 2] = t1
				t1 = mem32[a4 + NdpBuildDesc.flags_be]
				mem32[buf + 4] = t1

				t1 = mem64[a4 + NdpBuildDesc.target + 0]
				mem64[buf + 8] = t1
				t1 = mem64[a4 + NdpBuildDesc.target + 8]
				mem64[buf + 16] = t1

				// Optional 8-byte Link-Layer Address option (type, len=1, mac6)
				if t0 ~= 0 then
					mem8[buf + 24] = t0
					t1 = 1
					mem8[buf + 25] = t1
					t1 = mem32[a4 + NdpBuildDesc.mac + 0]
					mem32[buf + 26] = t1
					t1 = mem16[a4 + NdpBuildDesc.mac + 4]
					mem16[buf + 30] = t1
				end

				// ICMPv6 checksum over IPv6 pseudo-header
				a0 = src16
				a1 = dst16
				a2 = PROTO_ICMPV6
				a3 = tot
				invoke csum.pseudo_ipv6

				a0 := rv
				a1 = buf
				a2 = tot
				invoke csum.sum_update

				a0 := rv
				invoke csum.finish

				t1 = rv
				t1 >>= 8
				mem8[buf + 2] = t1
				mem8[buf + 3] = rv
				rv = tot
			end
			ret
		end
end

// ---- UDP (RFC 768) ----

parse_udp:
	do
		let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2
		let ulen @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if out == 0 then
			rv = 0
			ret
		end
		if len <u 8 then
			rv = 0
			ret
		end

		ulen = mem8[buf + 4]
		ulen <<= 8
		t0 = mem8[buf + 5]
		ulen |= t0
		if ulen <u 8 then
			rv = 0
			ret
		end
		if ulen >u len then
			rv = 0
			ret
		end

		t0 = mem8[buf + 0]
		t0 <<= 8
		t1 = mem8[buf + 1]
		t0 |= t1
		mem16[out + UdpHdr.src_port] = t0

		t0 = mem8[buf + 2]
		t0 <<= 8
		t1 = mem8[buf + 3]
		t0 |= t1
		mem16[out + UdpHdr.dst_port] = t0

		mem16[out + UdpHdr.length] = ulen

		t0 = mem8[buf + 6]
		t0 <<= 8
		t1 = mem8[buf + 7]
		t0 |= t1
		mem16[out + UdpHdr.checksum] = t0

		t0 = 8
		mem32[out + UdpHdr.payload_off] = t0
		t0 = ulen
		t0 -= 8
		mem32[out + UdpHdr.payload_len] = t0
		rv = 1
		ret
	end

build_udp_v4_desc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let buf @ abi.s0, tot @ abi.s1, src_be @ abi.s2, dst_be @ abi.s3, plen @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[a2 + UdpBuildDesc.ip]
		if t0 == 0 then
			rv = 0
			ret
		end
		t1 = mem64[a2 + UdpBuildDesc.udp]
		if t1 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[a2 + UdpBuildDesc.payload_len]
		t1 = 65527
		if t0 >u t1 then
			rv = 0
			ret
		end
		t1 = t0
		t1 += 8
		if t1 >u a1 then
			rv = 0
			ret
		end
		if t0 ~= 0 then
			t1 = mem64[a2 + UdpBuildDesc.payload]
			if t1 == 0 then
				rv = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			tot = t0
			tot += 8
			plen = t0
			a3 = mem64[a2 + UdpBuildDesc.ip]
			src_be = mem32[a3 + Ipv4Hdr.src]
			dst_be = mem32[a3 + Ipv4Hdr.dst]
			a3 = mem64[a2 + UdpBuildDesc.udp]

			// sport (BE16), dport (BE16), length (BE16), checksum=0
			t0 = mem16[a3 + UdpHdr.src_port]
			t1 = t0
			t1 >>= 8
			mem8[buf + 0] = t1
			mem8[buf + 1] = t0

			t0 = mem16[a3 + UdpHdr.dst_port]
			t1 = t0
			t1 >>= 8
			mem8[buf + 2] = t1
			mem8[buf + 3] = t0

			t1 = tot
			t1 >>= 8
			mem8[buf + 4] = t1
			mem8[buf + 5] = tot

			t1 = 0
			mem16[buf + 6] = t1

			// Copy payload bytes
			a3 = mem64[a2 + UdpBuildDesc.payload]
			a1 = 0
			while a1 <u plen do
				t0 = mem8[a3 + a1]
				t1 = buf
				t1 += a1
				mem8[t1 + 8] = t0
				a1 += 1
			end

			// Compute UDP checksum over IPv4 pseudo-header
			a0 = src_be
			a1 = dst_be
			a2 = PROTO_UDP
			a3 = tot
			invoke csum.pseudo_ipv4

			a0 := rv
			a1 = buf
			a2 = tot
			invoke csum.sum_update

			a0 := rv
			invoke csum.finish

			// RFC 768: 0x0000 checksum is transmitted as 0xFFFF
			if rv == 0 then
				rv = 0xffff
			end
			t1 = rv
			t1 >>= 8
			mem8[buf + 6] = t1
			mem8[buf + 7] = rv
			rv = tot
		end
		ret
	end

if_abi win64_x64
else
	build_udp_v4:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0
			frame save abi.lr, locals(ud: UdpBuildDesc), align 16
				mem64[stack + frame.ud + UdpBuildDesc.ip] = a2
				mem64[stack + frame.ud + UdpBuildDesc.udp] = a3
				mem64[stack + frame.ud + UdpBuildDesc.payload] = a4
				mem64[stack + frame.ud + UdpBuildDesc.payload_len] = a5
				addr_stack @a2, frame.ud
				invoke build_udp_v4_desc
			end
			ret
		end
end

// ---- TCP + Options (RFC 9293 / RFC 7323) ----

parse_tcp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let pos @ abi.arg3, kind @ abi.s1, olen @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let hdr_len @ abi.s0

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end
		if a1 <u 20 then
			rv = 0
			ret
		end

		t0 = mem8[a0 + 12]
		t0 >>= 4
		if t0 <u 5 then
			rv = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			hdr_len = t0
			hdr_len <<= 2
			if hdr_len >u a1 then
				rv = 0
				goto .done
			end

			mem8[a2 + TcpHdr.data_off] = t0
			t0 = mem8[a0 + 13]
			mem8[a2 + TcpHdr.flags] = t0

			t0 = mem8[a0 + 0]
			t0 <<= 8
			t1 = mem8[a0 + 1]
			t0 |= t1
			mem16[a2 + TcpHdr.src_port] = t0

			t0 = mem8[a0 + 2]
			t0 <<= 8
			t1 = mem8[a0 + 3]
			t0 |= t1
			mem16[a2 + TcpHdr.dst_port] = t0

			t0 = mem8[a0 + 4]
			t0 <<= 8
			t1 = mem8[a0 + 5]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[a0 + 6]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[a0 + 7]
			t0 |= t1
			mem32[a2 + TcpHdr.seq] = t0

			t0 = mem8[a0 + 8]
			t0 <<= 8
			t1 = mem8[a0 + 9]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[a0 + 10]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[a0 + 11]
			t0 |= t1
			mem32[a2 + TcpHdr.ack] = t0

			t0 = mem8[a0 + 14]
			t0 <<= 8
			t1 = mem8[a0 + 15]
			t0 |= t1
			mem16[a2 + TcpHdr.window] = t0

			t0 = mem8[a0 + 16]
			t0 <<= 8
			t1 = mem8[a0 + 17]
			t0 |= t1
			mem16[a2 + TcpHdr.checksum] = t0

			t0 = mem8[a0 + 18]
			t0 <<= 8
			t1 = mem8[a0 + 19]
			t0 |= t1
			mem16[a2 + TcpHdr.urgent] = t0

			mem32[a2 + TcpHdr.payload_off] = hdr_len
			t0 = a1
			t0 -= hdr_len
			mem32[a2 + TcpHdr.payload_len] = t0

			// Zero parsed option fields
			t0 = 0
			mem16[a2 + TcpHdr.mss] = t0
			mem8[a2 + TcpHdr.wscale] = t0
			mem8[a2 + TcpHdr.has_sack_perm] = t0
			mem8[a2 + TcpHdr.has_ts] = t0
			mem8[a2 + TcpHdr._pad + 0] = t0
			mem8[a2 + TcpHdr._pad + 1] = t0
			mem8[a2 + TcpHdr._pad + 2] = t0
			mem32[a2 + TcpHdr.ts_val] = t0
			mem32[a2 + TcpHdr.ts_ecr] = t0

			// Bounds-checked TCP options loop
			pos = 20
			while pos <u hdr_len do
				kind = mem8[a0 + pos]
				if kind == TCP_OPT_EOL then
					break
				end
				if kind == TCP_OPT_NOP then
					pos += 1
				else
					t0 = pos
					t0 += 2
					if t0 >u hdr_len then
						rv = 0
						goto .done
					end
					t0 = a0
					t0 += pos
					olen = mem8[t0 + 1]
					if olen <u 2 then
						rv = 0
						goto .done
					end
					t1 = pos
					t1 += olen
					if t1 >u hdr_len then
						rv = 0
						goto .done
					end

					match kind
						when TCP_OPT_MSS then
							if olen == 4 then
								t1 = mem8[t0 + 2]
								t1 <<= 8
								kind = mem8[t0 + 3]
								t1 |= kind
								mem16[a2 + TcpHdr.mss] = t1
							end
						when TCP_OPT_WSCALE then
							if olen == 3 then
								t1 = mem8[t0 + 2]
								mem8[a2 + TcpHdr.wscale] = t1
							end
						when TCP_OPT_SACK_PERM then
							if olen == 2 then
								t1 = 1
								mem8[a2 + TcpHdr.has_sack_perm] = t1
							end
						when TCP_OPT_TS then
							if olen == 10 then
								t1 = 1
								mem8[a2 + TcpHdr.has_ts] = t1
								t1 = mem8[t0 + 2]
								t1 <<= 8
								kind = mem8[t0 + 3]
								t1 |= kind
								t1 <<= 8
								kind = mem8[t0 + 4]
								t1 |= kind
								t1 <<= 8
								kind = mem8[t0 + 5]
								t1 |= kind
								mem32[a2 + TcpHdr.ts_val] = t1

								t1 = mem8[t0 + 6]
								t1 <<= 8
								kind = mem8[t0 + 7]
								t1 |= kind
								t1 <<= 8
								kind = mem8[t0 + 8]
								t1 |= kind
								t1 <<= 8
								kind = mem8[t0 + 9]
								t1 |= kind
								mem32[a2 + TcpHdr.ts_ecr] = t1
							end
					end

					pos += olen
				end
			end

			rv = 1
			.done:
		end
		ret
	end

build_tcp_syn_v4:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let buf @ abi.s0, tot @ abi.s1, src_be @ abi.s2, dst_be @ abi.s3, pos @ abi.s4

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

		// Compute header length: 20 + (4 if mss!=0) + (4 if wscale!=0)
		t0 = 20
		t1 = mem16[a3 + TcpHdr.mss]
		if t1 ~= 0 then
			t0 += 4
		end
		t1 = mem8[a3 + TcpHdr.wscale]
		if t1 ~= 0 then
			t0 += 4
		end
		if a1 <u t0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			tot = t0
			src_be = mem32[a2 + Ipv4Hdr.src]
			dst_be = mem32[a2 + Ipv4Hdr.dst]

			// sport, dport (BE16)
			t0 = mem16[a3 + TcpHdr.src_port]
			t1 = t0
			t1 >>= 8
			mem8[buf + 0] = t1
			mem8[buf + 1] = t0
			t0 = mem16[a3 + TcpHdr.dst_port]
			t1 = t0
			t1 >>= 8
			mem8[buf + 2] = t1
			mem8[buf + 3] = t0

			// seq (BE32), ack = 0
			t0 = mem32[a3 + TcpHdr.seq]
			t1 = t0
			t1 >>= 24
			mem8[buf + 4] = t1
			t1 = t0
			t1 >>= 16
			mem8[buf + 5] = t1
			t1 = t0
			t1 >>= 8
			mem8[buf + 6] = t1
			mem8[buf + 7] = t0
			t1 = 0
			mem32[buf + 8] = t1

			// data_off << 4, flags = TCP_SYN, window = 65535, csum = 0, urgent = 0
			t0 = tot
			t0 <<= 2
			mem8[buf + 12] = t0
			t0 = TCP_SYN
			mem8[buf + 13] = t0
			t0 = 0xff
			mem8[buf + 14] = t0
			mem8[buf + 15] = t0
			mem32[buf + 16] = t1

			// Optional MSS (4B) and NOP+WScale (4B)
			pos = 20
			t0 = mem16[a3 + TcpHdr.mss]
			if t0 ~= 0 then
				t1 = buf
				t1 += pos
				a0 = TCP_OPT_MSS
				mem8[t1 + 0] = a0
				a0 = 4
				mem8[t1 + 1] = a0
				a0 = t0
				a0 >>= 8
				mem8[t1 + 2] = a0
				mem8[t1 + 3] = t0
				pos += 4
			end

			t0 = mem8[a3 + TcpHdr.wscale]
			if t0 ~= 0 then
				t1 = buf
				t1 += pos
				a0 = TCP_OPT_NOP
				mem8[t1 + 0] = a0
				a0 = TCP_OPT_WSCALE
				mem8[t1 + 1] = a0
				a0 = 3
				mem8[t1 + 2] = a0
				mem8[t1 + 3] = t0
			end

			// Compute TCP checksum over IPv4 pseudo-header
			a0 = src_be
			a1 = dst_be
			a2 = PROTO_TCP
			a3 = tot
			invoke csum.pseudo_ipv4

			a0 := rv
			a1 = buf
			a2 = tot
			invoke csum.sum_update

			a0 := rv
			invoke csum.finish

			t0 = rv
			t0 >>= 8
			mem8[buf + 16] = t0
			mem8[buf + 17] = rv
			rv = tot
		end
		ret
	end

build_tcp_v4:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let out @ abi.s0, tot @ abi.s1, src_be @ abi.s2, dst_be @ abi.s3, hdr_len @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		if a2 == 0 then
			rv = 0
			ret
		end

		t0 = mem64[a2 + TcpBuildDesc.ip]
		if t0 == 0 then
			rv = 0
			ret
		end
		t1 = mem64[a2 + TcpBuildDesc.tcp]
		if t1 == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			out = a0
			src_be = mem32[t0 + Ipv4Hdr.src]
			dst_be = mem32[t0 + Ipv4Hdr.dst]

			// Compute TCP header length: 20 + optional MSS/WScale when SYN flag is set
			hdr_len = 20
			a3 = mem8[t1 + TcpHdr.flags]
			t0 = a3
			t0 &= TCP_SYN
			if t0 ~= 0 then
				t0 = mem16[t1 + TcpHdr.mss]
				if t0 ~= 0 then
					hdr_len += 4
				end
				t0 = mem8[t1 + TcpHdr.wscale]
				if t0 ~= 0 then
					hdr_len += 4
				end
			end

			a3 = mem64[a2 + TcpBuildDesc.payload_len]
			t0 = mem64[a2 + TcpBuildDesc.payload]
			if a3 ~= 0 then
				if t0 == 0 then
					rv = 0
					goto .done
				end
			end
			// Bound total TCP length to IPv4 maximum (65515 = 65535 - 20)
			t0 = 65495
			if a3 >u t0 then
				rv = 0
				goto .done
			end
			tot = hdr_len
			tot += a3
			t0 = 65515
			if tot >u t0 then
				rv = 0
				goto .done
			end
			if tot >u a1 then
				rv = 0
				goto .done
			end

			// sport, dport (BE16)
			t0 = mem16[t1 + TcpHdr.src_port]
			a0 = t0
			a0 >>= 8
			mem8[out + 0] = a0
			mem8[out + 1] = t0
			t0 = mem16[t1 + TcpHdr.dst_port]
			a0 = t0
			a0 >>= 8
			mem8[out + 2] = a0
			mem8[out + 3] = t0

			// seq (BE32)
			t0 = mem32[t1 + TcpHdr.seq]
			a0 = t0
			a0 >>= 24
			mem8[out + 4] = a0
			a0 = t0
			a0 >>= 16
			mem8[out + 5] = a0
			a0 = t0
			a0 >>= 8
			mem8[out + 6] = a0
			mem8[out + 7] = t0

			// ack (BE32)
			t0 = mem32[t1 + TcpHdr.ack]
			a0 = t0
			a0 >>= 24
			mem8[out + 8] = a0
			a0 = t0
			a0 >>= 16
			mem8[out + 9] = a0
			a0 = t0
			a0 >>= 8
			mem8[out + 10] = a0
			mem8[out + 11] = t0

			// data_off << 4, flags, window (BE16), checksum = 0, urgent (BE16)
			t0 = hdr_len
			t0 <<= 2
			mem8[out + 12] = t0
			t0 = mem8[t1 + TcpHdr.flags]
			mem8[out + 13] = t0
			t0 = mem16[t1 + TcpHdr.window]
			a0 = t0
			a0 >>= 8
			mem8[out + 14] = a0
			mem8[out + 15] = t0
			a0 = 0
			mem16[out + 16] = a0
			t0 = mem16[t1 + TcpHdr.urgent]
			a0 = t0
			a0 >>= 8
			mem8[out + 18] = a0
			mem8[out + 19] = t0

			// Optional SYN options (MSS 4B, NOP+WScale 4B)
			if hdr_len >u 20 then
				a1 = 20
				t0 = mem16[t1 + TcpHdr.mss]
				if t0 ~= 0 then
					a0 = out
					a0 += a1
					mem8[a0 + 3] = t0
					t0 >>= 8
					mem8[a0 + 2] = t0
					t0 = TCP_OPT_MSS
					mem8[a0 + 0] = t0
					t0 = 4
					mem8[a0 + 1] = t0
					a1 += 4
				end
				t0 = mem8[t1 + TcpHdr.wscale]
				if t0 ~= 0 then
					a0 = out
					a0 += a1
					mem8[a0 + 3] = t0
					t0 = TCP_OPT_NOP
					mem8[a0 + 0] = t0
					t0 = TCP_OPT_WSCALE
					mem8[a0 + 1] = t0
					t0 = 3
					mem8[a0 + 2] = t0
				end
			end

			// Copy payload bytes
			t0 = mem64[a2 + TcpBuildDesc.payload]
			a1 = 0
			while a1 <u a3 do
				t1 = mem8[t0 + a1]
				a0 = out
				a0 += hdr_len
				a0 += a1
				mem8[a0] = t1
				a1 += 1
			end

			// Compute TCP checksum over IPv4 pseudo-header + full segment
			a0 = src_be
			a1 = dst_be
			a2 = PROTO_TCP
			a3 = tot
			invoke csum.pseudo_ipv4

			a0 := rv
			a1 = out
			a2 = tot
			invoke csum.sum_update

			a0 := rv
			invoke csum.finish

			t0 = rv
			t0 >>= 8
			mem8[out + 16] = t0
			mem8[out + 17] = rv
			rv = tot
			.done:
		end
		ret
	end

end
