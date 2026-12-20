// std/net/dns.asm — Layer 1: Freestanding Dual-Arch RFC 1035 DNS A-Record Codec
// Dependencies: none (zero OS/syscall references, 100% freestanding)
// Regions: text
//
// Supported on BOTH x86_64 and aarch64 (and darwin_a64)!
// Encodes standard recursion-desired (RD=1) IN/A queries and decodes A-record
// answers including RFC 1035 §4.1.4 name compression pointers (0xC0xx).

module_version 1, 0, 0

DNS_HDR_SIZE = 12 // advise:ignore prefix-stutter
DNS_TYPE_A   = 1  // advise:ignore prefix-stutter
DNS_CLASS_IN = 1  // advise:ignore prefix-stutter

QTYPE_A     = 1
QTYPE_NS    = 2
QTYPE_CNAME = 5
QTYPE_PTR   = 12
QTYPE_MX    = 15
QTYPE_TXT   = 16
QTYPE_AAAA  = 28
QTYPE_SRV   = 33
QTYPE_OPT   = 41

struct DnsQueryOpts, layout=c
	txid: u16
	qtype: u16
	edns_udp_size: u16
	_pad: u16
end
assert DnsQueryOpts.SIZE == 8

struct DnsRr, layout=c
	name_off: u32
	rtype: u16
	rclass: u16
	ttl: u32
	rdlen: u16
	_pad: u16
	rdata_off: u32
	_pad2: u32
end
assert DnsRr.SIZE == 24

struct DnsRrIter, layout=c
	pos: u32
	remaining: u32
	ancount: u16
	nscount: u16
	arcount: u16
	_pad: u16
end
assert DnsRrIter.SIZE == 16

struct DnsQuery, layout=c
	txid: u16
	flags: u16
	qtype: u16
	qclass: u16
	qname_off: u32
	qend_off: u32
end
assert DnsQuery.SIZE == 16

struct DnsReplyDesc, layout=c
	req_pkt: u64
	req_len: u64
	ipv4_net: u32
	ttl: u32
	rcode: u8
	has_answer: u8
	_pad: u16
	_pad2: u32
end
assert DnsReplyDesc.SIZE == 32

struct DnsQueryExDesc, layout=c
	name: u64
	name_len: u64
	opts: u64
end
assert DnsQueryExDesc.SIZE == 24

struct DnsDecodeNameDesc, layout=c
	off: u64
	out_buf: u64
	out_cap: u64
	next_off: u64
end
assert DnsDecodeNameDesc.SIZE == 32

// build_query_a(arg0=out, arg1=cap, arg2=txid_u16, arg3=host_cstr) -> ret0=packet_len or -1
// hydro: function build_query_a(out: *u8, cap: usize, txid: u16, host_cstr: *const u8): isize
contract build_query_a
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.ret0, flags
	stack_max 32
	stack_net 0
end

// parse_response_a(arg0=pkt, arg1=pkt_len, arg2=expected_txid_u16) -> ret0=net-order IPv4 u32 or -1
// hydro: function parse_response_a(pkt: *const u8, pkt_len: usize, expected_txid: u16): i64
contract parse_response_a
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.ret0, flags
	stack_max 32
	stack_net 0
end

// hydro: function build_query_ex(buf: *u8, cap: usize, name: *const u8, name_len: usize, opts: *const DnsQueryOpts): isize
if_abi win64_x64
else
	contract build_query_ex
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end
end

// hydro: function build_query_desc(buf: *u8, cap: usize, desc: *const DnsQueryExDesc): isize
contract build_query_desc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function decode_name(pkt: *const u8, pkt_len: usize, off: usize, out_buf: *u8, out_cap: usize, out_next_off: *usize): isize
if_abi win64_x64
else
	contract decode_name
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end
end

// hydro: function decode_name_desc(pkt: *const u8, pkt_len: usize, desc: *DnsDecodeNameDesc): isize
contract decode_name_desc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function rr_iter_init(pkt: *const u8, pkt_len: usize, out_iter: *DnsRrIter): bool
contract rr_iter_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function rr_iter_next(pkt: *const u8, pkt_len: usize, iter: *DnsRrIter, out_rr: *DnsRr): i64
contract rr_iter_next
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function parse_query(pkt: *const u8, pkt_len: usize, out_query: *DnsQuery): bool
contract parse_query
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function build_response_a(out: *u8, cap: usize, desc: *const DnsReplyDesc): isize
contract build_response_a
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region text, align=16

align 16
build_query_a:
	do
		let retv @ abi.ret0
		let out @ abi.arg0, cap @ abi.arg1, txid @ abi.arg2, host @ abi.arg3
		let out_pos @ abi.arg2, in_pos @ abi.s0, lbl_pos @ abi.s1
		let lbl_len @ abi.t0, cur @ abi.t1

		if cap <u 20 then
			retv = -1
			ret
		end

		frame save abi.s0, abi.s1, align 16
			// Header (12 bytes): TXID(BE), flags=0x0100(RD), QDCOUNT=1, AN/NS/AR=0
			cur = txid
			cur >>= 8
			mem8[out + 0] = cur
			mem8[out + 1] = txid
			cur = 1
			mem8[out + 2] = cur          // RD=1
			cur = 0
			mem8[out + 3] = cur
			mem8[out + 4] = cur
			lbl_len = 1
			mem8[out + 5] = lbl_len      // QDCOUNT=1
			mem32[out + 6] = cur
			mem16[out + 10] = cur

			out_pos = 12
			in_pos = 0

			while cur == cur do
				cur = mem8[host + in_pos]
				if cur == 0 then
					break
				end
				// Reserve label length byte at out[out_pos]
				lbl_pos = out_pos
				out_pos += 1
				lbl_len = 0
				while cur == cur do
					cur = mem8[host + in_pos]
					if cur == 0 then
						break
					end
					if cur == '.' then
						in_pos += 1
						break
					end
					if lbl_len >=u 63 then
						retv = -1
						goto .done
					end
					cur = out_pos
					cur += 6
					if cur >u cap then
						retv = -1
						goto .done
					end
					cur = mem8[host + in_pos]
					mem8[out + out_pos] = cur
					out_pos += 1
					in_pos += 1
					lbl_len += 1
				end
				if lbl_len == 0 then
					retv = -1
					goto .done
				end
				mem8[out + lbl_pos] = lbl_len
			end

			cur = out_pos
			cur += 5
			if cur >u cap then
				retv = -1
				goto .done
			end
			lbl_len = 0
			mem8[out + out_pos] = lbl_len           // root label
			lbl_pos = out
			lbl_pos += out_pos
			mem8[lbl_pos + 1] = lbl_len
			cur = DNS_TYPE_A
			mem8[lbl_pos + 2] = cur
			mem8[lbl_pos + 3] = lbl_len
			cur = DNS_CLASS_IN
			mem8[lbl_pos + 4] = cur
			out_pos += 5
			retv = out_pos
			.done:
		end
		ret
	end

align 16
parse_response_a:
	do
		let retv @ abi.ret0
		let pkt @ abi.arg0, pkt_len @ abi.arg1, txid @ abi.arg2
		let pos @ abi.arg2, qdcount @ abi.arg3, ancount @ abi.s0
		let tmp0 @ abi.s1, tmp1 @ abi.t0, tmp2 @ abi.t1

		if pkt_len <u 12 then
			retv = -1
			ret
		end

		frame save abi.s0, abi.s1, align 16
			// Verify TXID (BE)
			tmp0 = mem8[pkt + 0]
			tmp0 <<= 8
			tmp1 = mem8[pkt + 1]
			tmp0 |= tmp1
			tmp2 = txid
			tmp2 &= 0xffff
			if tmp0 ~= tmp2 then
				retv = -1
				goto .done
			end

			// QR=1 (bit 7 of byte 2), RCODE=0 (low 4 bits of byte 3)
			tmp0 = mem8[pkt + 2]
			tmp0 &= 0x80
			if tmp0 == 0 then
				retv = -1
				goto .done
			end
			tmp0 = mem8[pkt + 3]
			tmp0 &= 0x0f
			if tmp0 ~= 0 then
				retv = -1
				goto .done
			end

			// qdcount = BE16([4..5]), ancount = BE16([6..7])
			qdcount = mem8[pkt + 4]
			qdcount <<= 8
			tmp0 = mem8[pkt + 5]
			qdcount |= tmp0
			ancount = mem8[pkt + 6]
			ancount <<= 8
			tmp0 = mem8[pkt + 7]
			ancount |= tmp0
			if ancount == 0 then
				retv = -1
				goto .done
			end

			pos = 12

			// Skip qdcount questions
			while qdcount ~= 0 do
				while pos == pos do
					if pos >=u pkt_len then
						retv = -1
						goto .done
					end
					tmp0 = mem8[pkt + pos]
					if tmp0 == 0 then
						pos += 1
						break
					end
					tmp1 = tmp0
					tmp1 &= 0xc0
					if tmp1 == 0xc0 then
						pos += 2
						break
					end
					pos += 1
					pos += tmp0
				end
				pos += 4                            // QTYPE + QCLASS
				if pos >u pkt_len then
					retv = -1
					goto .done
				end
				qdcount -= 1
			end

			// Scan ancount answer records
			while ancount ~= 0 do
				// Skip answer NAME (supports compression pointer 0xC0xx)
				while pos == pos do
					if pos >=u pkt_len then
						retv = -1
						goto .done
					end
					tmp0 = mem8[pkt + pos]
					if tmp0 == 0 then
						pos += 1
						break
					end
					tmp1 = tmp0
					tmp1 &= 0xc0
					if tmp1 == 0xc0 then
						pos += 2
						break
					end
					pos += 1
					pos += tmp0
				end

				// TYPE(BE16) at +0, CLASS(BE16) at +2, TTL at +4, RDLENGTH(BE16) at +8
				tmp0 = pos
				tmp0 += 10
				if tmp0 >u pkt_len then
					retv = -1
					goto .done
				end

				// Reuse qdcount (now 0) as base pointer pkt + pos
				qdcount = pkt
				qdcount += pos
				tmp0 = mem8[qdcount + 0]
				tmp0 <<= 8
				tmp1 = mem8[qdcount + 1]
				tmp0 |= tmp1                        // rr_type

				tmp1 = mem8[qdcount + 8]
				tmp1 <<= 8
				tmp2 = mem8[qdcount + 9]
				tmp1 |= tmp2                        // rdlen

				pos += 10
				tmp2 = pos
				tmp2 += tmp1                        // next_pos
				if tmp2 >u pkt_len then
					retv = -1
					goto .done
				end
				if tmp0 == DNS_TYPE_A then
					if tmp1 == 4 then
						// Found A record! Load 4 bytes in network byte order (u32 matches sockaddr_in.sin_addr)
						tmp0 = mem32[pkt + pos]
						retv = tmp0
						goto .done
					end
				end
				pos = tmp2
				ancount -= 1
			end

			retv = -1
			.done:
		end
		ret
	end

align 16
build_query_desc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let out_pos @ abi.s0, in_pos @ abi.s1, lbl_pos @ abi.s2
		let lbl_len @ abi.s3, edns_sz @ abi.s4

		if a0 == 0 then
			rv = -1
			ret
		end
		if a2 == 0 then
			rv = -1
			ret
		end
		t0 = mem64[a2 + DnsQueryExDesc.opts]
		if t0 == 0 then
			rv = -1
			ret
		end
		t1 = mem64[a2 + DnsQueryExDesc.name_len]
		if t1 ~= 0 then
			t0 = mem64[a2 + DnsQueryExDesc.name]
			if t0 == 0 then
				rv = -1
				ret
			end
		end
		if a1 <u 17 then
			rv = -1
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(qd: u64), align 16
			mem64[stack + frame.qd] = a2
			t1 = mem64[a2 + DnsQueryExDesc.name_len]
			a3 = t1
			t1 = mem64[a2 + DnsQueryExDesc.name]
			a2 = t1
			t0 = mem64[stack + frame.qd]
			t0 = mem64[t0 + DnsQueryExDesc.opts]
			edns_sz = mem16[t0 + DnsQueryOpts.edns_udp_size]

			// 12-byte DNS header: TXID(BE), flags=0x0100(RD), QDCOUNT=1, AN=0, NS=0, AR=(1 if edns>0 else 0)
			t1 = mem16[t0 + DnsQueryOpts.txid]
			t0 = t1
			t0 >>= 8
			mem8[a0 + 0] = t0
			mem8[a0 + 1] = t1
			t1 = 1
			mem8[a0 + 2] = t1
			t1 = 0
			mem8[a0 + 3] = t1
			mem8[a0 + 4] = t1
			t1 = 1
			mem8[a0 + 5] = t1
			t1 = 0
			mem32[a0 + 6] = t1
			mem8[a0 + 10] = t1
			if edns_sz ~= 0 then
				t1 = 1
			end
			mem8[a0 + 11] = t1

			out_pos = 12
			in_pos = 0

			// Handle root "." specially
			if a3 == 1 then
				t1 = mem8[a2 + 0]
				if t1 == '.' then
					in_pos = 1
				end
			end

			while in_pos <u a3 do
				lbl_pos = out_pos
				out_pos += 1
				if out_pos >u a1 then
					rv = -1
					goto .done
				end
				lbl_len = 0
				while in_pos <u a3 do
					t1 = mem8[a2 + in_pos]
					if t1 == '.' then
						in_pos += 1
						break
					end
					if lbl_len >=u 63 then
						rv = -1
						goto .done
					end
					if out_pos >=u a1 then
						rv = -1
						goto .done
					end
					mem8[a0 + out_pos] = t1
					out_pos += 1
					in_pos += 1
					lbl_len += 1
				end
				if lbl_len == 0 then
					rv = -1
					goto .done
				end
				mem8[a0 + lbl_pos] = lbl_len
			end

			// Root label (1B) + QTYPE (2B) + QCLASS (2B) = 5B
			t1 = out_pos
			t1 += 5
			if t1 >u a1 then
				rv = -1
				goto .done
			end
			t1 = a0
			t1 += out_pos
			t0 = 0
			mem8[t1 + 0] = t0
			t0 = mem64[stack + frame.qd]
			t0 = mem64[t0 + DnsQueryExDesc.opts]
			t0 = mem16[t0 + DnsQueryOpts.qtype]
			lbl_len = t0
			lbl_len >>= 8
			mem8[t1 + 1] = lbl_len
			mem8[t1 + 2] = t0
			t0 = 0
			mem8[t1 + 3] = t0
			t0 = DNS_CLASS_IN
			mem8[t1 + 4] = t0
			out_pos += 5

			// Optional EDNS0 OPT pseudo-RR (RFC 6891, 11 bytes)
			if edns_sz ~= 0 then
				t1 = out_pos
				t1 += 11
				if t1 >u a1 then
					rv = -1
					goto .done
				end
				t1 = a0
				t1 += out_pos
				t0 = 0
				mem8[t1 + 0] = t0          // root name
				mem8[t1 + 1] = t0          // TYPE hi = 0
				t0 = QTYPE_OPT
				mem8[t1 + 2] = t0          // TYPE lo = 41
				t0 = edns_sz
				t0 >>= 8
				mem8[t1 + 3] = t0          // CLASS (UDP payload size) hi
				mem8[t1 + 4] = edns_sz     // CLASS (UDP payload size) lo
				t0 = 0
				mem32[t1 + 5] = t0         // TTL (ext RCODE/ver/flags = 0)
				mem16[t1 + 9] = t0         // RDLENGTH = 0
				out_pos += 11
			end

			rv = out_pos
			.done:
		end
		ret
	end

if_abi win64_x64
else
	align 16
	build_query_ex:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4
			let rv @ abi.ret0
			frame save abi.lr, locals(qd: DnsQueryExDesc), align 16
				mem64[stack + frame.qd + DnsQueryExDesc.name] = a2
				mem64[stack + frame.qd + DnsQueryExDesc.name_len] = a3
				mem64[stack + frame.qd + DnsQueryExDesc.opts] = a4
				addr_stack @a2, frame.qd
				invoke build_query_desc
			end
			ret
		end
end

align 16
decode_name_desc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let cur @ abi.s0, out_len @ abi.s1, hops @ abi.s2
		let jumped @ abi.s3, next_off @ abi.s4

		if a0 == 0 then
			rv = -1
			ret
		end
		if a2 == 0 then
			rv = -1
			ret
		end
		t0 = mem64[a2 + DnsDecodeNameDesc.off]
		if t0 >=u a1 then
			rv = -1
			ret
		end
		t1 = mem64[a2 + DnsDecodeNameDesc.out_buf]
		if t1 == 0 then
			rv = -1
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_desc: u64), align 16
			mem64[stack + frame.saved_desc] = a2
			cur = mem64[a2 + DnsDecodeNameDesc.off]
			out_len = 0
			hops = 0
			jumped = 0
			next_off = 0
			a3 = mem64[a2 + DnsDecodeNameDesc.out_cap]
			t1 = mem64[a2 + DnsDecodeNameDesc.out_buf]
			a2 = t1

			while cur <u a1 do
				t0 = mem8[a0 + cur]
				if t0 == 0 then
					if jumped == 0 then
						next_off = cur
						next_off += 1
					end
					goto .ok
				end

				t1 = t0
				t1 &= 0xc0
				if t1 == 0xc0 then
					// Compression pointer (RFC 1035 §4.1.4)
					t1 = cur
					t1 += 1
					if t1 >=u a1 then
						rv = -1
						goto .done
					end
					if jumped == 0 then
						next_off = cur
						next_off += 2
						jumped = 1
					end
					hops += 1
					if hops >u 16 then
						rv = -1
						goto .done
					end
					t0 &= 0x3f
					t0 <<= 8
					t1 = cur
					t1 += 1
					t1 = mem8[a0 + t1]
					t0 |= t1
					if t0 == cur then
						rv = -1
						goto .done
					end
					if t0 >=u a1 then
						rv = -1
						goto .done
					end
					cur = t0
				elseif t1 ~= 0 then
					// Reserved label type (0x40 or 0x80)
					rv = -1
					goto .done
				else
					// Standard label (length 1..63)
					t1 = cur
					t1 += 1
					t1 += t0
					if t1 >u a1 then
						rv = -1
						goto .done
					end
					if out_len ~= 0 then
						if out_len >=u a3 then
							rv = -1
							goto .done
						end
						if out_len >=u 255 then
							rv = -1
							goto .done
						end
						t1 = '.'
						mem8[a2 + out_len] = t1
						out_len += 1
					end
					t1 = out_len
					t1 += t0
					if t1 >u a3 then
						rv = -1
						goto .done
					end
					if t1 >u 255 then
						rv = -1
						goto .done
					end
					cur += 1
					while t0 ~= 0 do
						t1 = mem8[a0 + cur]
						mem8[a2 + out_len] = t1
						cur += 1
						out_len += 1
						t0 -= 1
					end
				end
			end

			// Reached end of packet without terminating root label
			rv = -1
			goto .done

			.ok:
			t0 = mem64[stack + frame.saved_desc]
			mem64[t0 + DnsDecodeNameDesc.next_off] = next_off
			rv = out_len
			.done:
		end
		ret
	end

if_abi win64_x64
else
	align 16
	decode_name:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let t0 @ abi.t0, rv @ abi.ret0
			let out_next_s @ abi.s0
			frame save abi.lr, abi.s0, locals(nd: DnsDecodeNameDesc), align 16
				out_next_s = a5
				mem64[stack + frame.nd + DnsDecodeNameDesc.off] = a2
				mem64[stack + frame.nd + DnsDecodeNameDesc.out_buf] = a3
				mem64[stack + frame.nd + DnsDecodeNameDesc.out_cap] = a4
				t0 = 0
				mem64[stack + frame.nd + DnsDecodeNameDesc.next_off] = t0
				addr_stack @a2, frame.nd
				invoke decode_name_desc
				if rv >=s 0 then
					if out_next_s ~= 0 then
						t0 = mem64[stack + frame.nd + DnsDecodeNameDesc.next_off]
						mem64[out_next_s] = t0
					end
				end
			end
			ret
		end
end

align 16
rr_iter_init:
	do
		let pkt @ abi.arg0, pkt_len @ abi.arg1, out_iter @ abi.arg2
		let pos @ abi.arg3, qd @ abi.s0, cnt @ abi.s1
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if pkt == 0 then
			rv = 0
			ret
		end
		if out_iter == 0 then
			rv = 0
			ret
		end
		if pkt_len <u 12 then
			rv = 0
			ret
		end

		frame save abi.s0, abi.s1, align 16
			qd = mem8[pkt + 4]
			qd <<= 8
			t0 = mem8[pkt + 5]
			qd |= t0

			pos = 12
			while qd ~= 0 do
				while pos == pos do
					if pos >=u pkt_len then
						rv = 0
						goto .done
					end
					t0 = mem8[pkt + pos]
					if t0 == 0 then
						pos += 1
						break
					end
					t1 = t0
					t1 &= 0xc0
					if t1 == 0xc0 then
						pos += 2
						if pos >u pkt_len then
							rv = 0
							goto .done
						end
						break
					end
					if t1 ~= 0 then
						rv = 0
						goto .done
					end
					pos += 1
					pos += t0
					if pos >u pkt_len then
						rv = 0
						goto .done
					end
				end
				pos += 4
				if pos >u pkt_len then
					rv = 0
					goto .done
				end
				qd -= 1
			end

			mem32[out_iter + DnsRrIter.pos] = pos

			// ancount, nscount, arcount
			t0 = mem8[pkt + 6]
			t0 <<= 8
			t1 = mem8[pkt + 7]
			t0 |= t1
			mem16[out_iter + DnsRrIter.ancount] = t0
			cnt = t0

			t0 = mem8[pkt + 8]
			t0 <<= 8
			t1 = mem8[pkt + 9]
			t0 |= t1
			mem16[out_iter + DnsRrIter.nscount] = t0
			cnt += t0

			t0 = mem8[pkt + 10]
			t0 <<= 8
			t1 = mem8[pkt + 11]
			t0 |= t1
			mem16[out_iter + DnsRrIter.arcount] = t0
			cnt += t0

			mem32[out_iter + DnsRrIter.remaining] = cnt
			t0 = 0
			mem16[out_iter + DnsRrIter._pad] = t0
			rv = 1
			.done:
		end
		ret
	end

align 16
rr_iter_next:
	do
		let pkt @ abi.arg0, pkt_len @ abi.arg1, iter @ abi.arg2, out_rr @ abi.arg3
		let pos @ abi.s2, base @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let rem @ abi.s0, name_off @ abi.s1

		if pkt == 0 then
			rv = -1
			ret
		end
		if iter == 0 then
			rv = -1
			ret
		end
		if out_rr == 0 then
			rv = -1
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			rem = mem32[iter + DnsRrIter.remaining]
			if rem == 0 then
				rv = 0
				goto .done
			end

			pos = mem32[iter + DnsRrIter.pos]
			name_off = pos

			// Skip RR NAME (supports compression pointer 0xC0xx)
			while pos == pos do
				if pos >=u pkt_len then
					rv = -1
					goto .done
				end
				t0 = mem8[pkt + pos]
				if t0 == 0 then
					pos += 1
					break
				end
				t1 = t0
				t1 &= 0xc0
				if t1 == 0xc0 then
					pos += 2
					if pos >u pkt_len then
						rv = -1
						goto .done
					end
					break
				end
				if t1 ~= 0 then
					rv = -1
					goto .done
				end
				pos += 1
				pos += t0
				if pos >u pkt_len then
					rv = -1
					goto .done
				end
			end

			// 10-byte RR fixed header: TYPE(2), CLASS(2), TTL(4), RDLENGTH(2)
			t0 = pos
			t0 += 10
			if t0 >u pkt_len then
				rv = -1
				goto .done
			end

			base = pkt
			base += pos

			mem32[out_rr + DnsRr.name_off] = name_off

			t0 = mem8[base + 0]
			t0 <<= 8
			t1 = mem8[base + 1]
			t0 |= t1
			mem16[out_rr + DnsRr.rtype] = t0

			t0 = mem8[base + 2]
			t0 <<= 8
			t1 = mem8[base + 3]
			t0 |= t1
			mem16[out_rr + DnsRr.rclass] = t0

			t0 = mem8[base + 4]
			t0 <<= 8
			t1 = mem8[base + 5]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[base + 6]
			t0 |= t1
			t0 <<= 8
			t1 = mem8[base + 7]
			t0 |= t1
			mem32[out_rr + DnsRr.ttl] = t0

			t0 = mem8[base + 8]
			t0 <<= 8
			t1 = mem8[base + 9]
			t0 |= t1
			mem16[out_rr + DnsRr.rdlen] = t0

			pos += 10
			t1 = pos
			t1 += t0
			if t1 >u pkt_len then
				rv = -1
				goto .done
			end

			mem32[out_rr + DnsRr.rdata_off] = pos
			t0 = 0
			mem16[out_rr + DnsRr._pad] = t0
			mem32[out_rr + DnsRr._pad2] = t0

			mem32[iter + DnsRrIter.pos] = t1
			rem -= 1
			mem32[iter + DnsRrIter.remaining] = rem
			rv = 1
			.done:
		end
		ret
	end

align 16
parse_query:
	do
		let pkt @ abi.arg0, pkt_len @ abi.arg1, out_q @ abi.arg2
		let pos @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if pkt == 0 then
			rv = 0
			ret
		end
		if out_q == 0 then
			rv = 0
			ret
		end
		if pkt_len <u 17 then
			rv = 0
			ret
		end

		// Reject responses (QR=bit7) and non-standard opcodes (bits 6:3) and QDCOUNT ~= 1
		t0 = mem8[pkt + 2]
		t0 &= 0xf8
		if t0 ~= 0 then
			rv = 0
			ret
		end
		t0 = mem8[pkt + 4]
		t0 <<= 8
		t1 = mem8[pkt + 5]
		t0 |= t1
		if t0 ~= 1 then
			rv = 0
			ret
		end

		// Walk QNAME labels starting at offset 12 (reject compression pointers / >255B names)
		pos = 12
		while pos == pos do
			if pos >=u pkt_len then
				rv = 0
				ret
			end
			t0 = mem8[pkt + pos]
			if t0 == 0 then
				pos += 1
				break
			end
			t1 = t0
			t1 &= 0xc0
			if t1 ~= 0 then
				rv = 0
				ret
			end
			pos += 1
			pos += t0
			if pos >u pkt_len then
				rv = 0
				ret
			end
			t1 = pos
			t1 -= 12
			// Reserve 1 octet for the terminating 0x00 root label (RFC 1035 §2.3.4: max 255 wire octets)
			if t1 >u 254 then
				rv = 0
				ret
			end
		end

		// Need 4 bytes for QTYPE + QCLASS
		t0 = pos
		t0 += 4
		if t0 >u pkt_len then
			rv = 0
			ret
		end

		// txid, flags
		t0 = mem8[pkt + 0]
		t0 <<= 8
		t1 = mem8[pkt + 1]
		t0 |= t1
		mem16[out_q + DnsQuery.txid] = t0

		t0 = mem8[pkt + 2]
		t0 <<= 8
		t1 = mem8[pkt + 3]
		t0 |= t1
		mem16[out_q + DnsQuery.flags] = t0

		// qtype, qclass
		t0 = mem8[pkt + pos]
		t0 <<= 8
		t1 = pos
		t1 += 1
		t1 = mem8[pkt + t1]
		t0 |= t1
		mem16[out_q + DnsQuery.qtype] = t0

		t1 = pos
		t1 += 2
		t0 = mem8[pkt + t1]
		t0 <<= 8
		t1 = pos
		t1 += 3
		t1 = mem8[pkt + t1]
		t0 |= t1
		mem16[out_q + DnsQuery.qclass] = t0

		t0 = 12
		mem32[out_q + DnsQuery.qname_off] = t0
		pos += 4
		mem32[out_q + DnsQuery.qend_off] = pos
		rv = 1
		ret
	end

align 16
build_response_a:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let out @ abi.s0, cap @ abi.s1, desc @ abi.s2, req @ abi.s3, qend @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(q: DnsQuery), align 16
			if a0 == 0 then
				rv = -1
				goto .done
			end
			if a2 == 0 then
				rv = -1
				goto .done
			end
			out = a0
			cap = a1
			desc = a2
			req = mem64[desc + DnsReplyDesc.req_pkt]
			a1 = mem64[desc + DnsReplyDesc.req_len]
			a0 = req
			addr_stack @a2, frame.q
			invoke parse_query
			if rv == 0 then
				rv = -1
				goto .done
			end

			qend = mem32[stack + frame.q + DnsQuery.qend_off]
			t0 = mem8[desc + DnsReplyDesc.rcode]
			t0 &= 0x0f
			t1 = mem8[desc + DnsReplyDesc.has_answer]
			if t0 ~= 0 then
				t1 = 0
			end
			// Only emit an IN/A answer RR when the question itself asked for IN/A
			a0 = mem16[stack + frame.q + DnsQuery.qtype]
			if a0 ~= DNS_TYPE_A then
				t1 = 0
			end
			a0 = mem16[stack + frame.q + DnsQuery.qclass]
			if a0 ~= DNS_CLASS_IN then
				t1 = 0
			end
			a0 = qend
			if t1 ~= 0 then
				a0 += 16
			end
			if a0 >u cap then
				rv = -1
				goto .done
			end

			// 12-byte DNS response header: TXID echoed, QR=1 | RD echoed | RA=1 | rcode, QDCOUNT=1, ANCOUNT=0/1
			t0 = mem8[req + 0]
			mem8[out + 0] = t0
			t0 = mem8[req + 1]
			mem8[out + 1] = t0
			t0 = mem8[req + 2]
			t0 &= 0x01
			t0 |= 0x80
			mem8[out + 2] = t0
			t0 = mem8[desc + DnsReplyDesc.rcode]
			t0 &= 0x0f
			t0 |= 0x80
			mem8[out + 3] = t0
			t0 = 0
			mem8[out + 4] = t0
			t0 = 1
			mem8[out + 5] = t0
			t0 = 0
			mem8[out + 6] = t0
			if t1 ~= 0 then
				t0 = 1
			end
			mem8[out + 7] = t0
			t0 = 0
			mem32[out + 8] = t0

			// Copy original Question section [12 .. qend)
			a1 = 12
			while a1 <u qend do
				t0 = mem8[req + a1]
				mem8[out + a1] = t0
				a1 += 1
			end

			// Append 16-byte compressed IN/A answer RR when requested
			if t1 ~= 0 then
				a2 = out
				a2 += qend
				t0 = 0xc0
				mem8[a2 + 0] = t0
				t0 = 0x0c
				mem8[a2 + 1] = t0
				t0 = 0
				mem8[a2 + 2] = t0
				t0 = DNS_TYPE_A
				mem8[a2 + 3] = t0
				t0 = 0
				mem8[a2 + 4] = t0
				t0 = DNS_CLASS_IN
				mem8[a2 + 5] = t0
				t0 = mem32[desc + DnsReplyDesc.ttl]
				a1 = t0
				a1 >>= 24
				mem8[a2 + 6] = a1
				a1 = t0
				a1 >>= 16
				mem8[a2 + 7] = a1
				a1 = t0
				a1 >>= 8
				mem8[a2 + 8] = a1
				mem8[a2 + 9] = t0
				t0 = 0
				mem8[a2 + 10] = t0
				t0 = 4
				mem8[a2 + 11] = t0
				t0 = mem32[desc + DnsReplyDesc.ipv4_net]
				mem32[a2 + 12] = t0
			end

			rv := a0
			.done:
		end
		ret
	end

end
