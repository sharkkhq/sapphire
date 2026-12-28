// tools/defogger/decode/pcap_inspect.asm — Portable PCAP/PCAPNG & L2-L4 Packet Inspector + KTR->PCAP Exporter
// Targets: sysv_x64, aapcs64, darwin_a64. Zero OS dependencies, 0 bytes emitted on import.
// Reuses std/net/pcap.hydro, std/net/wire.hydro, and defogger/decode/hw_events.asm.
// Regions: text, rodata

import "std/net/pcap.hydro" as pcap
import "std/net/wire.hydro" as wire
import "defogger/api/event.asm" as ev
import "defogger/decode/hw_events.asm" as hwe

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract inspect_buffer
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

contract export_ktr_to_pcap
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _put_ipv4
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _put_tcp_flags
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _dissect_frame
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract _divmod_1e9
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// _divmod_1e9(ns=arg0) -> (ret0=sec, ret1=rem_ns)
_divmod_1e9:
if_arch x86
	mov rax, rdi
	xor edx, edx
	mov ecx, 1000000000
	div rcx
	ret
elseif_arch aarch64
	movz x2, 0xca00
	movk x2, 0x3b9a, lsl 16
	udiv x1, x0, x2
	msub x2, x1, x2, x0
	mov x0, x1
	mov x1, x2
	ret
end

// _put_ipv4(ob=arg0, addr_be=arg1)
// Network-byte-order u32 (byte 0 in bits 7:0 on LE hosts) -> "a.b.c.d"
_put_ipv4:
	do
		let ob @ abi.s0, ip @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1

		frame save abi.s0, abi.s1, abi.lr, align 16
			ob := a0
			ip := a1
			a0 := ob
			a1 = ip
			a1 &= 0xff
			invoke hwe.put_dec
			a0 := ob
			a1 = 46                         // '.'
			invoke hwe.put_byte
			a0 := ob
			a1 = ip
			a1 >>= 8
			a1 &= 0xff
			invoke hwe.put_dec
			a0 := ob
			a1 = 46
			invoke hwe.put_byte
			a0 := ob
			a1 = ip
			a1 >>= 16
			a1 &= 0xff
			invoke hwe.put_dec
			a0 := ob
			a1 = 46
			invoke hwe.put_byte
			a0 := ob
			a1 = ip
			a1 >>= 24
			a1 &= 0xff
			invoke hwe.put_dec
		end
		ret
	end

// _put_tcp_flags(ob=arg0, flags=arg1)
_put_tcp_flags:
	do
		let ob @ abi.s0, fl @ abi.s1, sep @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			ob := a0
			fl := a1
			sep = 0

			a0 := ob
			a1 = 91                         // '['
			invoke hwe.put_byte

			t0 = fl
			t0 &= wire.TCP_SYN
			if t0 ~= 0 then
				a0 := ob
				addr.near @a1, s_f_syn
				invoke hwe.put_cstr
				sep = 1
			end

			t0 = fl
			t0 &= wire.TCP_ACK
			if t0 ~= 0 then
				if sep ~= 0 then
					a0 := ob
					a1 = 44                 // ','
					invoke hwe.put_byte
				end
				a0 := ob
				addr.near @a1, s_f_ack
				invoke hwe.put_cstr
				sep = 1
			end

			t0 = fl
			t0 &= wire.TCP_FIN
			if t0 ~= 0 then
				if sep ~= 0 then
					a0 := ob
					a1 = 44
					invoke hwe.put_byte
				end
				a0 := ob
				addr.near @a1, s_f_fin
				invoke hwe.put_cstr
				sep = 1
			end

			t0 = fl
			t0 &= wire.TCP_RST
			if t0 ~= 0 then
				if sep ~= 0 then
					a0 := ob
					a1 = 44
					invoke hwe.put_byte
				end
				a0 := ob
				addr.near @a1, s_f_rst
				invoke hwe.put_cstr
				sep = 1
			end

			t0 = fl
			t0 &= wire.TCP_PSH
			if t0 ~= 0 then
				if sep ~= 0 then
					a0 := ob
					a1 = 44
					invoke hwe.put_byte
				end
				a0 := ob
				addr.near @a1, s_f_psh
				invoke hwe.put_cstr
			end

			a0 := ob
			a1 = 93                         // ']'
			invoke hwe.put_byte
		end
		ret
	end

// _dissect_frame(ob=arg0, idx=arg1, pkt_ptr=arg2, pkt_len=arg3, ts_ns=arg4, ktr_base_ns=arg5)
_dissect_frame:
	do
		let ob @ abi.s0, pkt @ abi.s1, plen @ abi.s2
		let l3_ptr @ abi.s3, l3_len @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(eth: wire.EthFrame, arp: wire.ArpPacket, ip4: wire.Ipv4Hdr, ip6: wire.Ipv6Hdr, udp: wire.UdpHdr, tcp: wire.TcpHdr, icmp: wire.IcmpHdr, ts_ns: u64, base_ns: u64, p_idx: u64), align 16
			ob := a0
			mem64[stack + frame.p_idx] = a1
			pkt := a2
			plen := a3
			mem64[stack + frame.ts_ns] = a4
			mem64[stack + frame.base_ns] = a5

			// Header: "#<idx> ts=<ts_ns>ns" (+ optional KTR delta)
			a0 := ob
			a1 = 35                         // '#'
			invoke hwe.put_byte
			a0 := ob
			a1 = mem64[stack + frame.p_idx]
			invoke hwe.put_dec

			a0 := ob
			addr.near @a1, s_ts_eq
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.ts_ns]
			invoke hwe.put_dec

			t0 = mem64[stack + frame.base_ns]
			if t0 ~= 0 then
				a0 := ob
				addr.near @a1, s_ktr_dt
				invoke hwe.put_cstr
				t0 = mem64[stack + frame.base_ns]
				t1 = mem64[stack + frame.ts_ns]
				if t1 >=u t0 then
					t1 -= t0
					mem64[stack + frame.ts_ns] = t1
					a0 := ob
					a1 = 43                 // '+'
					invoke hwe.put_byte
				else
					t0 -= t1
					mem64[stack + frame.ts_ns] = t0
					a0 := ob
					a1 = 45                 // '-'
					invoke hwe.put_byte
				end
				a0 := ob
				a1 = mem64[stack + frame.ts_ns]
				invoke hwe.put_dec
				a0 := ob
				addr.near @a1, s_ns
				invoke hwe.put_cstr
			end

			a0 := ob
			addr.near @a1, s_len_sp
			invoke hwe.put_cstr
			a0 := ob
			a1 := plen
			invoke hwe.put_dec
			a0 := ob
			a1 = 32
			invoke hwe.put_byte

			// Parse Ethernet II
			a0 := pkt
			a1 := plen
			addr_stack @a2, frame.eth
			invoke wire.parse_eth
			if rv == 0 then
				a0 := ob
				addr.near @a1, s_eth_bad
				invoke hwe.put_cstr
				goto .nl
			end

			// Optional VLAN tag
			t0 = mem8[stack + frame.eth + wire.EthFrame.vlan_count]
			if t0 ~= 0 then
				a0 := ob
				addr.near @a1, s_vlan_eq
				invoke hwe.put_cstr
				a0 := ob
				a1 = mem16[stack + frame.eth + wire.EthFrame.outer_vlan]
				a1 &= 0x0fff
				invoke hwe.put_dec
				a0 := ob
				a1 = 32
				invoke hwe.put_byte
			end

			t0:32 = mem32[stack + frame.eth + wire.EthFrame.payload_off]
			l3_ptr = pkt
			l3_ptr += t0
			l3_len:32 = mem32[stack + frame.eth + wire.EthFrame.payload_len]

			t0 = mem16[stack + frame.eth + wire.EthFrame.ethertype]
			if t0 == wire.ETH_ARP then
				a0 := l3_ptr
				a1 := l3_len
				addr_stack @a2, frame.arp
				invoke wire.parse_arp
				if rv == 0 then
					a0 := ob
					addr.near @a1, s_arp_bad
					invoke hwe.put_cstr
					goto .nl
				end
				a0 := ob
				addr.near @a1, s_arp
				invoke hwe.put_cstr
				t0 = mem16[stack + frame.arp + wire.ArpPacket.oper]
				a0 := ob
				if t0 == wire.ARP_REQUEST then
					addr.near @a1, s_req
				else
					addr.near @a1, s_rep
				end
				invoke hwe.put_cstr
				a0 := ob
				a1:32 = mem32[stack + frame.arp + wire.ArpPacket.spa]
				invoke _put_ipv4
				a0 := ob
				addr.near @a1, s_arrow
				invoke hwe.put_cstr
				a0 := ob
				a1:32 = mem32[stack + frame.arp + wire.ArpPacket.tpa]
				invoke _put_ipv4
				goto .nl
			end

			movi @t1, wire.ETH_IPV4
			if t0 == t1 then
				a0 := l3_ptr
				a1 := l3_len
				addr_stack @a2, frame.ip4
				invoke wire.parse_ipv4
				if rv == 0 then
					a0 := ob
					addr.near @a1, s_ip4_bad
					invoke hwe.put_cstr
					goto .nl
				end
				a0 := ob
				addr.near @a1, s_ip4
				invoke hwe.put_cstr
				a0 := ob
				a1:32 = mem32[stack + frame.ip4 + wire.Ipv4Hdr.src]
				invoke _put_ipv4
				a0 := ob
				addr.near @a1, s_arrow
				invoke hwe.put_cstr
				a0 := ob
				a1:32 = mem32[stack + frame.ip4 + wire.Ipv4Hdr.dst]
				invoke _put_ipv4

				// Advance to L4 payload
				t0:32 = mem32[stack + frame.ip4 + wire.Ipv4Hdr.payload_off]
				l3_ptr += t0
				l3_len:32 = mem32[stack + frame.ip4 + wire.Ipv4Hdr.payload_len]
				t0 = mem8[stack + frame.ip4 + wire.Ipv4Hdr.proto]
				goto .l4_dispatch
			end

			movi @t1, wire.ETH_IPV6
			if t0 == t1 then
				a0 := l3_ptr
				a1 := l3_len
				addr_stack @a2, frame.ip6
				invoke wire.parse_ipv6
				if rv == 0 then
					a0 := ob
					addr.near @a1, s_ip6_bad
					invoke hwe.put_cstr
					goto .nl
				end
				a0 := ob
				addr.near @a1, s_ip6
				invoke hwe.put_cstr
				t0:32 = mem32[stack + frame.ip6 + wire.Ipv6Hdr.payload_off]
				l3_ptr += t0
				l3_len = mem16[stack + frame.ip6 + wire.Ipv6Hdr.payload_len]
				t0 = mem8[stack + frame.ip6 + wire.Ipv6Hdr.next_hdr]
				goto .l4_dispatch
			end

			// Other EtherType
			a0 := ob
			addr.near @a1, s_eth_type
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem16[stack + frame.eth + wire.EthFrame.ethertype]
			invoke hwe.put_hex
			goto .nl

.l4_dispatch:
			match t0
				when wire.PROTO_UDP goto .l4_udp
				when wire.PROTO_TCP goto .l4_tcp
				when wire.PROTO_ICMP, wire.PROTO_ICMPV6 goto .l4_icmp
				else goto .l4_other
			end

.l4_udp:
			a0 := l3_ptr
			a1 := l3_len
			addr_stack @a2, frame.udp
			invoke wire.parse_udp
			if rv == 0 then
				a0 := ob
				addr.near @a1, s_udp_bad
				invoke hwe.put_cstr
				goto .nl
			end
			a0 := ob
			addr.near @a1, s_udp
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem16[stack + frame.udp + wire.UdpHdr.src_port]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_arrow
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem16[stack + frame.udp + wire.UdpHdr.dst_port]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_plen_eq
			invoke hwe.put_cstr
			a0 := ob
			a1:32 = mem32[stack + frame.udp + wire.UdpHdr.payload_len]
			invoke hwe.put_dec
			goto .nl

.l4_tcp:
			a0 := l3_ptr
			a1 := l3_len
			addr_stack @a2, frame.tcp
			invoke wire.parse_tcp
			if rv == 0 then
				a0 := ob
				addr.near @a1, s_tcp_bad
				invoke hwe.put_cstr
				goto .nl
			end
			a0 := ob
			addr.near @a1, s_tcp
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem16[stack + frame.tcp + wire.TcpHdr.src_port]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_arrow
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem16[stack + frame.tcp + wire.TcpHdr.dst_port]
			invoke hwe.put_dec
			a0 := ob
			a1 = 32
			invoke hwe.put_byte
			a0 := ob
			a1 = mem8[stack + frame.tcp + wire.TcpHdr.flags]
			invoke _put_tcp_flags
			a0 := ob
			addr.near @a1, s_seq_eq
			invoke hwe.put_cstr
			a0 := ob
			a1:32 = mem32[stack + frame.tcp + wire.TcpHdr.seq]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_win_eq
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem16[stack + frame.tcp + wire.TcpHdr.window]
			invoke hwe.put_dec
			goto .nl

.l4_icmp:
			a0 := l3_ptr
			a1 := l3_len
			addr_stack @a2, frame.icmp
			invoke wire.parse_icmp
			if rv == 0 then
				a0 := ob
				addr.near @a1, s_icmp_bad
				invoke hwe.put_cstr
				goto .nl
			end
			a0 := ob
			addr.near @a1, s_icmp
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem8[stack + frame.icmp + wire.IcmpHdr.type]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_code_eq
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem8[stack + frame.icmp + wire.IcmpHdr.code]
			invoke hwe.put_dec
			goto .nl

.l4_other:
			mem64[stack + frame.ts_ns] = t0
			a0 := ob
			addr.near @a1, s_proto_eq
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.ts_ns]
			invoke hwe.put_dec

.nl:
			a0 := ob
			a1 = 10
			invoke hwe.put_byte
		end
		ret
	end

// inspect_buffer(in_buf=arg0, in_len=arg1, ktr_base_ns=arg2, out_buf=arg3, out_cap=arg4) -> ret0=written
inspect_buffer:
	do
		let in_buf @ abi.s0, in_len @ abi.s1, base_ns @ abi.s2
		let ob @ abi.s3, count @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(obuf: hwe.OutBuf, rdr: pcap.PcapReader, phdr: pcap.PcapPacketHdr, pkt_ptr: u64, ng_off: u64, ng_type: u64, ng_body: u64, ng_blen: u64), align 16
			in_buf := a0
			in_len := a1
			base_ns := a2
			addr_stack @ob, frame.obuf
			mem64[ob + hwe.OutBuf.buf] = a3
			mem64[ob + hwe.OutBuf.cap] = a4
			t0 = 0
			mem64[ob + hwe.OutBuf.len] = t0
			count = 0

			if in_buf == 0 then
				rv = 0
				goto .done
			end
			if in_len <u 12 then
				a0 := ob
				addr.near @a1, s_pcap_bad
				invoke hwe.put_cstr
				goto .ret_len
			end

			t0:32 = mem32[in_buf]
			movi @t1, pcap.BLOCK_SHB
			if t0 == t1 then
				goto .do_pcapng
			end

			// Classic PCAP
			addr_stack @a0, frame.rdr
			a1 := in_buf
			a2 := in_len
			invoke pcap.reader_init
			if rv == 0 then
				a0 := ob
				addr.near @a1, s_pcap_bad
				invoke hwe.put_cstr
				goto .ret_len
			end
			a0 := ob
			addr.near @a1, s_hdr_pcap
			invoke hwe.put_cstr

.pcap_loop:
			addr_stack @a0, frame.rdr
			addr_stack @a1, frame.phdr
			addr_stack @a2, frame.pkt_ptr
			invoke pcap.reader_next
			if rv <=s 0 then
				goto .summary
			end

			// Convert ts_sec/ts_sub to ns
			t0:32 = mem32[stack + frame.phdr + pcap.PcapPacketHdr.ts_sec]
			movi @t1, 1000000000
			t0 *= t1
			t1:32 = mem32[stack + frame.phdr + pcap.PcapPacketHdr.ts_sub]
			a0:32 = mem32[stack + frame.rdr + pcap.PcapReader.is_nano]
			if a0 == 0 then
				a1 = 1000
				t1 *= a1
			end
			t0 += t1

			a0 := ob
			a1 := count
			a2 = mem64[stack + frame.pkt_ptr]
			a3:32 = mem32[stack + frame.phdr + pcap.PcapPacketHdr.incl_len]
			a4 := t0
			a5 := base_ns
			invoke _dissect_frame
			count += 1
			goto .pcap_loop

.do_pcapng:
			a0 := ob
			addr.near @a1, s_hdr_pcapng
			invoke hwe.put_cstr
			t0 = 0
			mem64[stack + frame.ng_off] = t0

.ng_loop:
			a0 := in_buf
			a1 := in_len
			addr_stack @a2, frame.ng_off
			addr_stack @a3, frame.ng_type
			addr_stack @a4, frame.ng_body
			addr_stack @a5, frame.ng_blen
			invoke pcap.pcapng_next_block
			if rv <=s 0 then
				goto .summary
			end
			t0:32 = mem32[stack + frame.ng_type]
			if t0 ~= pcap.BLOCK_EPB then
				goto .ng_loop
			end
			t0 = mem64[stack + frame.ng_blen]
			if t0 <u 20 then
				goto .ng_loop
			end
			t1 = mem64[stack + frame.ng_body]
			// EPB body: +0=if_id, +4=ts_hi, +8=ts_lo, +12=cap_len, +16=orig_len, +20=pkt
			a3:32 = mem32[t1 + 12]
			t0 -= 20
			if a3 >u t0 then
				a3 := t0
			end
			// ts_us = (ts_hi << 32) | ts_lo; default PCAPNG resolution is 1us -> * 1000 ns
			a4:32 = mem32[t1 + 4]
			a4 <<= 32
			a0:32 = mem32[t1 + 8]
			a4 |= a0
			a0 = 1000
			a4 *= a0

			a2 = t1
			a2 += 20
			a0 := ob
			a1 := count
			a5 := base_ns
			invoke _dissect_frame
			count += 1
			goto .ng_loop

.summary:
			a0 := ob
			addr.near @a1, s_total_pkts
			invoke hwe.put_cstr
			a0 := ob
			a1 := count
			invoke hwe.put_dec
			a0 := ob
			a1 = 10
			invoke hwe.put_byte

.ret_len:
			rv = mem64[ob + hwe.OutBuf.len]
.done:
		end
		ret
	end

// export_ktr_to_pcap(events=arg0, ev_cnt=arg1, pkt_blob=arg2, blob_len=arg3, out_buf=arg4, out_cap=arg5) -> ret0=written
// Exports KTR packet records (addr=offset in pkt_blob, value=length, local_tick=ts_ns) to classic nanosecond PCAP.
export_ktr_to_pcap:
	do
		let evp @ abi.s0, ev_rem @ abi.s1, blob @ abi.s2, blob_len @ abi.s3
		let out_pos @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(out_base: u64, out_cap: u64, pkt_off: u64, pkt_len: u64, phdr: pcap.PcapPacketHdr), align 16
			evp := a0
			ev_rem := a1
			blob := a2
			blob_len := a3
			mem64[stack + frame.out_base] = a4
			mem64[stack + frame.out_cap] = a5

			// Write global header (nanosecond precision, LINKTYPE_ETHERNET)
			a0 := a4
			a1 := a5
			movi @a2, 65535
			a3 = pcap.LINKTYPE_ETHERNET
			a4 = 1
			invoke pcap.write_global_hdr
			if rv == 0 then
				goto .done
			end
			out_pos := rv

			while ev_rem >u 0 do
				t0 = mem64[evp + ev.KtrEvent.addr]
				t1 = mem64[evp + ev.KtrEvent.value]
				if t0 <=u blob_len then
					a0 = blob_len
					a0 -= t0
					if t1 <=u a0 then
						movi @a1, 65535
						if t1 <=u a1 then
							if t1 >u 0 then
								mem64[stack + frame.pkt_off] = t0
								mem64[stack + frame.pkt_len] = t1
								a0 = mem64[evp + ev.KtrEvent.local_tick]
								invoke _divmod_1e9
								mem32[stack + frame.phdr + pcap.PcapPacketHdr.ts_sec] = rv:32
								mem32[stack + frame.phdr + pcap.PcapPacketHdr.ts_sub] = rv1:32
								t1 = mem64[stack + frame.pkt_len]
								mem32[stack + frame.phdr + pcap.PcapPacketHdr.incl_len] = t1:32
								mem32[stack + frame.phdr + pcap.PcapPacketHdr.orig_len] = t1:32

								a0 = mem64[stack + frame.out_base]
								a0 += out_pos
								a1 = mem64[stack + frame.out_cap]
								a1 -= out_pos
								addr_stack @a2, frame.phdr
								t0 = mem64[stack + frame.pkt_off]
								a3 = blob
								a3 += t0
								invoke pcap.write_packet
								if rv == 0 then
									goto .ret_pos
								end
								out_pos += rv
							end
						end
					end
				end
				evp += ev.KtrEvent.SIZE
				ev_rem -= 1
			end

.ret_pos:
			rv := out_pos
.done:
		end
		ret
	end

end

region rodata, align=8
s_hdr_pcap:   byte "FORMAT PCAP\n", 0
s_hdr_pcapng: byte "FORMAT PCAPNG\n", 0
s_pcap_bad:   byte "error: invalid PCAP/PCAPNG buffer\n", 0
s_ts_eq:      byte " ts=", 0
s_ktr_dt:     byte "ns ktr_dt=", 0
s_ns:         byte "ns", 0
s_len_sp:     byte " len=", 0
s_vlan_eq:    byte "VLAN=", 0
s_eth_bad:    byte "ETH(malformed)", 0
s_eth_type:   byte "ETH type=", 0
s_arp:        byte "ARP ", 0
s_arp_bad:    byte "ARP(malformed)", 0
s_req:        byte "REQ ", 0
s_rep:        byte "REP ", 0
s_arrow:      byte "->", 0
s_ip4:        byte "IPv4 ", 0
s_ip4_bad:    byte "IPv4(malformed)", 0
s_ip6:        byte "IPv6", 0
s_ip6_bad:    byte "IPv6(malformed)", 0
s_udp:        byte " UDP ", 0
s_udp_bad:    byte " UDP(malformed)", 0
s_tcp:        byte " TCP ", 0
s_tcp_bad:    byte " TCP(malformed)", 0
s_icmp:       byte " ICMP type=", 0
s_icmp_bad:   byte " ICMP(malformed)", 0
s_code_eq:    byte " code=", 0
s_plen_eq:    byte " plen=", 0
s_seq_eq:     byte " seq=", 0
s_win_eq:     byte " win=", 0
s_proto_eq:   byte " proto=", 0
s_f_syn:      byte "SYN", 0
s_f_ack:      byte "ACK", 0
s_f_fin:      byte "FIN", 0
s_f_rst:      byte "RST", 0
s_f_psh:      byte "PSH", 0
s_total_pkts: byte "Total packets: ", 0
end
