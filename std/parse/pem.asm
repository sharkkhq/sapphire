// std/parse/pem.asm — Layer 1: Freestanding Dual-Arch Strict PEM Parser (RFC 7468)
// Dependencies: std/enc/codec.asm (for base64_decode ONLY; zero OS/syscall, zero mutable globals, 0 bytes on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), 100% pure portable `do ... end`.
// Regions: text

module_version 1, 0, 0

import "std/enc/codec.asm" as codec

// ============================================================================
// Structs
// ============================================================================

struct PemBlock, layout=c
	label_ptr: u64
	label_len: u64
	der_len:   u64
	next_off:  u64
end
assert PemBlock.SIZE == 32
assert PemBlock.label_ptr == 0
assert PemBlock.label_len == 8
assert PemBlock.der_len == 16
assert PemBlock.next_off == 24

struct PemDecodeNextReq, layout=c
	src:     ptr
	len:     usize
	dst_der: ptr
	dst_cap: usize
	out:     ptr
end
assert PemDecodeNextReq.SIZE == 40
assert PemDecodeNextReq.src == 0
assert PemDecodeNextReq.len == 8
assert PemDecodeNextReq.dst_der == 16
assert PemDecodeNextReq.dst_cap == 24
assert PemDecodeNextReq.out == 32

struct PemCertBundleReq, layout=c
	pem_ptr:   ptr
	pem_len:   usize
	der_buf:   ptr
	der_cap:   usize
	ders_out:  ptr
	lens_out:  ptr
	max_certs: usize
end
assert PemCertBundleReq.SIZE == 56
assert PemCertBundleReq.pem_ptr == 0
assert PemCertBundleReq.pem_len == 8
assert PemCertBundleReq.der_buf == 16
assert PemCertBundleReq.der_cap == 24
assert PemCertBundleReq.ders_out == 32
assert PemCertBundleReq.lens_out == 40
assert PemCertBundleReq.max_certs == 48

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// Internal helper: check ptr[0..5) == "-----"
contract _is_5dashes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// Internal helper: check ptr[0..11) == "-----BEGIN "
contract _is_begin_pfx
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// Internal helper: check ptr[0..9) == "-----END "
contract _is_end_pfx
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// Internal helper: exact byte equality a[0..len) == b[0..len)
contract _memeq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// Internal helper: check ptr[0..11) == "CERTIFICATE"
contract _is_cert_label
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function decode_next_desc(req: *const PemDecodeNextReq): bool
contract decode_next_desc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

if_abi win64_x64
else
	// hydro: function decode_next(src: *const u8, len: usize, dst_der: *u8, dst_cap: usize, out: *PemBlock): bool
	contract decode_next
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 320
		stack_net 0
	end
end

// hydro: function decode_cert_bundle(req: *const PemCertBundleReq): usize
contract decode_cert_bundle
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Internal: check ptr[0..5) == "-----" -> 1 or 0
_is_5dashes:
	do
		let ptr @ abi.arg0, idx @ abi.arg1, bv @ abi.t0
		let rv0 @ abi.ret0

		idx = 0
		while idx <u 5 do
			bv = mem8[ptr + idx]
			if bv ~= '-' then
				rv0 = 0
				ret
			end
			idx += 1
		end
		rv0 = 1
		ret
	end

// Internal: check ptr[0..11) == "-----BEGIN " -> 1 or 0
_is_begin_pfx:
	do
		let ptr @ abi.arg0, idx @ abi.arg1, bv @ abi.t0
		let rv0 @ abi.ret0

		idx = 0
		while idx <u 5 do
			bv = mem8[ptr + idx]
			if bv ~= '-' then
				rv0 = 0
				ret
			end
			idx += 1
		end
		bv = mem8[ptr + 5]
		if bv ~= 'B' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 6]
		if bv ~= 'E' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 7]
		if bv ~= 'G' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 8]
		if bv ~= 'I' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 9]
		if bv ~= 'N' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 10]
		if bv ~= ' ' then
			rv0 = 0
			ret
		end
		rv0 = 1
		ret
	end

// Internal: check ptr[0..9) == "-----END " -> 1 or 0
_is_end_pfx:
	do
		let ptr @ abi.arg0, idx @ abi.arg1, bv @ abi.t0
		let rv0 @ abi.ret0

		idx = 0
		while idx <u 5 do
			bv = mem8[ptr + idx]
			if bv ~= '-' then
				rv0 = 0
				ret
			end
			idx += 1
		end
		bv = mem8[ptr + 5]
		if bv ~= 'E' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 6]
		if bv ~= 'N' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 7]
		if bv ~= 'D' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 8]
		if bv ~= ' ' then
			rv0 = 0
			ret
		end
		rv0 = 1
		ret
	end

// Internal: exact byte equality a[0..len) == b[0..len) -> 1 or 0
_memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, len @ abi.arg2
		let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
		let rv0 @ abi.ret0

		idx = 0
		while idx <u len do
			ba = mem8[pa + idx]
			bb = mem8[pb + idx]
			if ba ~= bb then
				rv0 = 0
				ret
			end
			idx += 1
		end
		rv0 = 1
		ret
	end

// Decode next PEM block described by PemDecodeNextReq -> 1 on success, 0 on error/EOF
decode_next_desc:
	do
		let src @ abi.s0, len @ abi.s1, pos @ abi.s2, der_len @ abi.s3, qlen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let u0 @ abi.t0, u1 @ abi.t1
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		if a0 == 0 then
			rv0 = 0
			ret
		end
		u0 = mem64[a0 + PemDecodeNextReq.src]
		if u0 == 0 then
			rv0 = 0
			ret
		end
		u0 = mem64[a0 + PemDecodeNextReq.out]
		if u0 == 0 then
			rv0 = 0
			ret
		end
		u0 = mem64[a0 + PemDecodeNextReq.dst_der]
		if u0 == 0 then
			u1 = mem64[a0 + PemDecodeNextReq.dst_cap]
			if u1 ~= 0 then
				rv0 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_der: u64, dst_cap: u64, out_p: u64, label_ptr: u64, label_len: u64, saw_pad: u64, qbuf: u64, scan_p: u64, at_bol: u64), align 16
			src = mem64[a0 + PemDecodeNextReq.src]
			len = mem64[a0 + PemDecodeNextReq.len]
			u0 = mem64[a0 + PemDecodeNextReq.dst_der]
			mem64[stack + frame.dst_der] = u0
			u0 = mem64[a0 + PemDecodeNextReq.dst_cap]
			mem64[stack + frame.dst_cap] = u0
			u0 = mem64[a0 + PemDecodeNextReq.out]
			mem64[stack + frame.out_p] = u0
			u0 = 0
			mem64[stack + frame.label_ptr] = u0
			mem64[stack + frame.label_len] = u0
			mem64[stack + frame.saw_pad] = u0

			// Phase 1: Scan line-by-line for "-----BEGIN <LABEL>-----"
			pos = 0
			while pos <u len do
				u0 = len
				u0 -= pos
				if u0 >=u 17 then
					a0 = src
					a0 += pos
					invoke _is_begin_pfx
					if rv0 ~= 0 then
						// Found "-----BEGIN " at pos; scan for non-empty label followed by "-----"
						u0 = pos
						u0 += 11
						mem64[stack + frame.scan_p] = u0
						while u0 <u len do
							u1 = mem8[src + u0]
							if u1 == '\r' then
								break
							end
							if u1 == '\n' then
								break
							end
							if u1 == '-' then
								a2 = len
								a2 -= u0
								if a2 >=u 5 then
									mem64[stack + frame.scan_p] = u0
									a0 = src
									a0 += u0
									invoke _is_5dashes
									u0 = mem64[stack + frame.scan_p]
									if rv0 ~= 0 then
										break
									end
								end
							end
							u0 += 1
						end

						// u0 is candidate end of label; verify label_len > 0 and "-----" at u0
						a2 = pos
						a2 += 11
						if u0 >u a2 then
							a3 = len
							a3 -= u0
							if a3 >=u 5 then
								mem64[stack + frame.scan_p] = u0
								a0 = src
								a0 += u0
								invoke _is_5dashes
								u0 = mem64[stack + frame.scan_p]
								if rv0 ~= 0 then
									// Valid label: lbl_ptr = src + pos + 11, lbl_len = u0 - (pos + 11)
									a2 = pos
									a2 += 11
									a3 = u0
									a3 -= a2
									a2 += src
									mem64[stack + frame.label_ptr] = a2
									mem64[stack + frame.label_len] = a3

									// Advance past "-----" and optional trailing spaces/tabs + newline
									u0 += 5
									while u0 <u len do
										u1 = mem8[src + u0]
										if u1 == ' ' then
											u0 += 1
										else
											if u1 == '\t' then
												u0 += 1
											else
												break
											end
										end
									end

									a2 = 0
									if u0 <u len then
										u1 = mem8[src + u0]
										if u1 == '\r' then
											u0 += 1
											if u0 <u len then
												u1 = mem8[src + u0]
												if u1 == '\n' then
													u0 += 1
													a2 = 1
												else
													a2 = 1
												end
											else
												a2 = 1
											end
										else
											if u1 == '\n' then
												u0 += 1
												a2 = 1
											end
										end
									end

									if a2 ~= 0 then
										pos = u0
										break
									else
										// Trailing garbage on BEGIN line: reset label_len and skip line
										u1 = 0
										mem64[stack + frame.label_len] = u1
									end
								end
							end
						end
					end
				end

				// Skip to byte after next '\n' (or EOF)
				while pos <u len do
					u1 = mem8[src + pos]
					pos += 1
					if u1 == '\n' then
						break
					end
				end
			end

			// Check if a BEGIN banner was found
			u0 = mem64[stack + frame.label_len]
			if u0 == 0 then
				rv0 = 0
			else
				// Phase 2: Stream Base64 quartets via codec.base64_decode until "-----END <LABEL>-----"
				der_len = 0
				qlen = 0
				u0 = 1
				mem64[stack + frame.at_bol] = u0
				// Use scan_p as status: 0 = running, 1 = done ok, 2 = error
				u0 = 0
				mem64[stack + frame.scan_p] = u0

				while pos <u len do
					u1 = mem8[src + pos]

					// Check for END banner at beginning of line
					u0 = mem64[stack + frame.at_bol]
					if u0 ~= 0 then
						if u1 == '-' then
							a2 = mem64[stack + frame.label_len]
							a3 = a2
							a3 += 14
							u0 = len
							u0 -= pos
							if u0 <u a3 then
								u0 = 2
								mem64[stack + frame.scan_p] = u0
								break
							end

							// Verify "-----END "
							a0 = src
							a0 += pos
							invoke _is_end_pfx
							if rv0 == 0 then
								u0 = 2
								mem64[stack + frame.scan_p] = u0
								break
							end

							// Verify exact <LABEL> match
							a0 = src
							a0 += pos
							a0 += 9
							a1 = mem64[stack + frame.label_ptr]
							a2 = mem64[stack + frame.label_len]
							invoke _memeq
							if rv0 == 0 then
								u0 = 2
								mem64[stack + frame.scan_p] = u0
								break
							end

							// Verify trailing "-----"
							a0 = src
							a0 += pos
							a0 += 9
							u0 = mem64[stack + frame.label_len]
							a0 += u0
							invoke _is_5dashes
							if rv0 == 0 then
								u0 = 2
								mem64[stack + frame.scan_p] = u0
								break
							end

							// Advance past "-----END <LABEL>-----"
							u0 = mem64[stack + frame.label_len]
							pos += 14
							pos += u0

							// Skip optional trailing spaces/tabs
							while pos <u len do
								u1 = mem8[src + pos]
								if u1 == ' ' then
									pos += 1
								else
									if u1 == '\t' then
										pos += 1
									else
										break
									end
								end
							end

							// Consume optional line ending (\r\n, \n, \r) or EOF; reject trailing garbage
							if pos <u len then
								u1 = mem8[src + pos]
								if u1 == '\r' then
									pos += 1
									if pos <u len then
										u1 = mem8[src + pos]
										if u1 == '\n' then
											pos += 1
										end
									end
								else
									if u1 == '\n' then
										pos += 1
									else
										u0 = 2
										mem64[stack + frame.scan_p] = u0
										break
									end
								end
							end

							// Reject dangling non-multiple-of-4 Base64 characters
							if qlen ~= 0 then
								u0 = 2
								mem64[stack + frame.scan_p] = u0
								break
							end

							u0 = 1
							mem64[stack + frame.scan_p] = u0
							break
						end
					end

					pos += 1

					if u1 == '\n' then
						u0 = 1
						mem64[stack + frame.at_bol] = u0
					else
						if u1 == '\r' then
							// Whitespace; leave at_bol unchanged (next '\n' sets at_bol = 1)
							u0 = 0
						else
							if u1 == ' ' then
								u0 = 0
								mem64[stack + frame.at_bol] = u0
							else
								if u1 == '\t' then
									u0 = 0
									mem64[stack + frame.at_bol] = u0
								else
									u0 = 0
									mem64[stack + frame.at_bol] = u0
									// Reject any Base64 character after '=' padding was seen
									u0 = mem64[stack + frame.saw_pad]
									if u0 ~= 0 then
										u0 = 2
										mem64[stack + frame.scan_p] = u0
										break
									end

									// Append to 4-byte quartet buffer on stack
									addr_stack @a2, frame.qbuf
									mem8[a2 + qlen] = u1
									qlen += 1

									if qlen == 4 then
										addr_stack @a0, frame.qbuf
										a1 = 4
										a2 = mem64[stack + frame.dst_der]
										a2 += der_len
										a3 = mem64[stack + frame.dst_cap]
										a3 -= der_len
										invoke codec.base64_decode
										if rv1 == 0 then
											u0 = 2
											mem64[stack + frame.scan_p] = u0
											break
										end
										der_len += rv0
										if rv0 <u 3 then
											u0 = 1
											mem64[stack + frame.saw_pad] = u0
										end
										qlen = 0
									end
								end
							end
						end
					end
				end

				u0 = mem64[stack + frame.scan_p]
				if u0 == 1 then
					a2 = mem64[stack + frame.out_p]
					u0 = mem64[stack + frame.label_ptr]
					mem64[a2 + PemBlock.label_ptr] = u0
					u0 = mem64[stack + frame.label_len]
					mem64[a2 + PemBlock.label_len] = u0
					mem64[a2 + PemBlock.der_len] = der_len
					mem64[a2 + PemBlock.next_off] = pos
					rv0 = 1
				else
					rv0 = 0
				end
			end
		end
		ret
	end

if_abi win64_x64
else
	// Legacy 5-arg wrapper for non-win64_x64 ABIs; prefer decode_next_desc for 6-ABI portability
	decode_next:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let rv0 @ abi.ret0

			frame save abi.lr, locals(req: PemDecodeNextReq), align 16
				mem64[stack + frame.req + PemDecodeNextReq.src] = a0
				mem64[stack + frame.req + PemDecodeNextReq.len] = a1
				mem64[stack + frame.req + PemDecodeNextReq.dst_der] = a2
				mem64[stack + frame.req + PemDecodeNextReq.dst_cap] = a3
				mem64[stack + frame.req + PemDecodeNextReq.out] = a4
				addr_stack @a0, frame.req
				invoke decode_next_desc
			end
			ret
		end
end

// Internal: check ptr[0..11) == "CERTIFICATE" -> 1 or 0
_is_cert_label:
	do
		let ptr @ abi.arg0, bv @ abi.t0, rv0 @ abi.ret0

		bv = mem8[ptr + 0]
		if bv ~= 'C' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 1]
		if bv ~= 'E' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 2]
		if bv ~= 'R' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 3]
		if bv ~= 'T' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 4]
		if bv ~= 'I' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 5]
		if bv ~= 'F' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 6]
		if bv ~= 'I' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 7]
		if bv ~= 'C' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 8]
		if bv ~= 'A' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 9]
		if bv ~= 'T' then
			rv0 = 0
			ret
		end
		bv = mem8[ptr + 10]
		if bv ~= 'E' then
			rv0 = 0
			ret
		end
		rv0 = 1
		ret
	end

// Decode all "CERTIFICATE" PEM blocks from req->pem_ptr[0..req->pem_len) into req->der_buf
// -> total number of decoded CERTIFICATE entries
decode_cert_bundle:
	do
		let req_in @ abi.arg0
		let req @ abi.s0, off @ abi.s1, der_dst @ abi.s2, der_rem @ abi.s3, count @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let u0 @ abi.t0, u1 @ abi.t1
		let rv0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pblk: u8[32], dreq: PemDecodeNextReq), align 16
			count = 0
			if req_in ~= 0 then
				req = req_in
				u0 = mem64[req + PemCertBundleReq.pem_ptr]
				u1 = mem64[req + PemCertBundleReq.pem_len]
				der_dst = mem64[req + PemCertBundleReq.der_buf]
				der_rem = mem64[req + PemCertBundleReq.der_cap]
				a0 = mem64[req + PemCertBundleReq.ders_out]
				a1 = mem64[req + PemCertBundleReq.lens_out]
				a2 = mem64[req + PemCertBundleReq.max_certs]
				if u0 ~= 0 then
					if u1 ~= 0 then
						if der_dst ~= 0 then
							if der_rem ~= 0 then
								if a0 ~= 0 then
									if a1 ~= 0 then
										if a2 ~= 0 then
											off = 0
											while off <u u1 do
												u0 = mem64[req + PemCertBundleReq.max_certs]
												if count >=u u0 then
													break
												end
												if der_rem == 0 then
													break
												end

												u0 = mem64[req + PemCertBundleReq.pem_ptr]
												u0 += off
												mem64[stack + frame.dreq + PemDecodeNextReq.src] = u0
												u0 = mem64[req + PemCertBundleReq.pem_len]
												u0 -= off
												mem64[stack + frame.dreq + PemDecodeNextReq.len] = u0
												mem64[stack + frame.dreq + PemDecodeNextReq.dst_der] = der_dst
												mem64[stack + frame.dreq + PemDecodeNextReq.dst_cap] = der_rem
												addr_stack @u0, frame.pblk
												mem64[stack + frame.dreq + PemDecodeNextReq.out] = u0
												addr_stack @a0, frame.dreq
												invoke decode_next_desc
												if rv0 == 0 then
													break
												end

												u0 = mem64[stack + frame.pblk + PemBlock.next_off]
												if u0 == 0 then
													break
												end
												off += u0

												u0 = mem64[stack + frame.pblk + PemBlock.label_len]
												if u0 == 11 then
													a0 = mem64[stack + frame.pblk + PemBlock.label_ptr]
													invoke _is_cert_label
													if rv0 ~= 0 then
														u0 = mem64[stack + frame.pblk + PemBlock.der_len]
														if u0 ~= 0 then
															if u0 <=u der_rem then
																u1 = count
																u1 <<= 3
																a0 = mem64[req + PemCertBundleReq.ders_out]
																mem64[a0 + u1] = der_dst
																a1 = mem64[req + PemCertBundleReq.lens_out]
																mem64[a1 + u1] = u0
																der_dst += u0
																der_rem -= u0
																count += 1
															else
																break
															end
														end
													end
												end
												u1 = mem64[req + PemCertBundleReq.pem_len]
											end
										end
									end
								end
							end
						end
					end
				end
			end
			rv0 = count
		end
		ret
	end

end
