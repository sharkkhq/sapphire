// std/enc/huffman.asm — Layer 1: Freestanding Canonical Huffman Codec (MSB & LSB/DEFLATE)
// Dependencies: std/enc/bitstream.asm ONLY (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`), caller-owned HuffTable.
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

MAX_BITS = 15
MAX_SYMS = 288

// ============================================================================
// Caller-Owned Canonical Huffman Table
// ============================================================================

struct HuffTable, layout=c
	num_syms: u32
	max_len: u32
	counts: u16[17]
	offsets: u16[17]
	first_code: u32[17]
	enc_code: u32[288]
	dec_sym: u16[288]
	enc_len: u8[288]
end

assert HuffTable.SIZE == 2160
assert HuffTable.ALIGN == 4
assert HuffTable.num_syms == 0
assert HuffTable.max_len == 4
assert HuffTable.counts == 8
assert HuffTable.offsets == 42
assert HuffTable.first_code == 76
assert HuffTable.enc_code == 144
assert HuffTable.dec_sym == 1296
assert HuffTable.enc_len == 1872

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function build_canonical(code_lens: *const u8, num_syms: u32, out_tbl: *HuffTable): bool
contract build_canonical
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function decode_symbol_msb(tbl: *const HuffTable, br: *bs.BitReader): (u32, bool)
contract decode_symbol_msb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function decode_symbol_lsb(tbl: *const HuffTable, br: *bs.BitReader): (u32, bool)
contract decode_symbol_lsb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function encode_symbol_msb(tbl: *const HuffTable, bw: *bs.BitWriter, sym: u32): bool
contract encode_symbol_msb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function encode_symbol_lsb(tbl: *const HuffTable, bw: *bs.BitWriter, sym: u32): bool
contract encode_symbol_lsb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function compress_bytes(tbl: *const HuffTable, src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): isize
if_abi win64_x64
	contract compress_bytes
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end
else
	contract compress_bytes
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end
end

// hydro: function decompress_bytes(tbl: *const HuffTable, src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, sym_count: usize): isize
if_abi win64_x64
	contract decompress_bytes
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end
else
	contract decompress_bytes
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

build_canonical:
	do
		let lens_in @ abi.arg0, nsyms_in @ abi.arg1, tbl_in @ abi.arg2
		let lens @ abi.s0, nsyms @ abi.s1, tbl @ abi.s2, noff @ abi.s3, max_l @ abi.s4
		let idx @ abi.arg0, clen @ abi.arg1, p @ abi.arg2, q @ abi.arg3
		let left @ abi.t0, code @ abi.t1
		let res @ abi.ret0

		nsyms_in <<= 32
		nsyms_in >>= 32
		if lens_in == 0 then
			res = 0
			ret
		end
		if tbl_in == 0 then
			res = 0
			ret
		end
		if nsyms_in == 0 then
			res = 0
			ret
		end
		if nsyms_in >u MAX_SYMS then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(next_off: u16[17], off_slot: u64), align 16
			lens := lens_in
			nsyms := nsyms_in
			tbl := tbl_in
			addr_stack @noff, frame.next_off

			// Zero out HuffTable (2160 bytes = 270 * 8)
			idx = 0
			left = 0
			while idx <u HuffTable.SIZE do
				mem64[tbl + idx] = left
				idx += 8
			end

			// Pass 1: validate lengths <= MAX_BITS, count lengths, track max_len
			max_l = 0
			idx = 0
			code = 0
			while idx <u nsyms do
				clen = mem8[lens + idx]
				if clen >u MAX_BITS then
					code = 1
					break
				end
				p := tbl
				p += idx
				mem8[p + HuffTable.enc_len] = clen
				if clen >u 0 then
					p := clen
					p <<= 1
					p += tbl
					q = mem16[p + HuffTable.counts]
					q += 1
					mem16[p + HuffTable.counts] = q
					if clen >u max_l then
						max_l := clen
					end
				end
				idx += 1
			end

			if code ~= 0 then
				res = 0
			elseif max_l == 0 then
				// Reject empty all-zero code-length table
				res = 0
			else
				// Pass 2: Kraft inequality check & compute first_code / offsets
				left = 1
				code = 0
				q = 0
				mem64[stack + frame.off_slot] = q
				idx = 1
				clen = 0
				while idx <=u MAX_BITS do
					left <<= 1
					p := idx
					p <<= 1
					p += tbl
					q = mem16[p + HuffTable.counts]
					if q >u left then
						clen = 1
						break
					end
					left -= q
					p = mem64[stack + frame.off_slot]
					// Write offsets[idx] and next_off[idx]
					q := idx
					q <<= 1
					mem16[noff + q] = p
					q += tbl
					mem16[q + HuffTable.offsets] = p
					// Reload count into q and advance off_slot += count
					q = mem16[q + HuffTable.counts]
					p += q
					mem64[stack + frame.off_slot] = p
					p := idx
					p <<= 2
					p += tbl
					mem32[p + HuffTable.first_code] = code
					code += q
					code <<= 1
					idx += 1
				end

				if clen ~= 0 then
					res = 0
				else
					// Pass 3: populate dec_sym and enc_code in ascending (len, sym) order
					idx = 0
					while idx <u nsyms do
						p := tbl
						p += idx
						clen = mem8[p + HuffTable.enc_len]
						if clen >u 0 then
							q := clen
							q <<= 1
							p = mem16[noff + q]
							mem64[stack + frame.off_slot] = p
							p += 1
							mem16[noff + q] = p

							p = mem64[stack + frame.off_slot]
							p <<= 1
							p += tbl
							mem16[p + HuffTable.dec_sym] = idx

							p := clen
							p <<= 1
							p += tbl
							left = mem16[p + HuffTable.offsets]

							p := clen
							p <<= 2
							p += tbl
							code = mem32[p + HuffTable.first_code]

							q = mem64[stack + frame.off_slot]
							q -= left
							code += q

							p := idx
							p <<= 2
							p += tbl
							mem32[p + HuffTable.enc_code] = code
						end
						idx += 1
					end

					mem32[tbl + HuffTable.num_syms] = nsyms
					mem32[tbl + HuffTable.max_len] = max_l
					res = 1
				end
			end
		end
		ret
	end

decode_symbol_msb:
	do
		let tbl_in @ abi.arg0, br_in @ abi.arg1
		let tbl @ abi.s0, br @ abi.s1, max_l @ abi.s2, len @ abi.s3, code @ abi.s4
		let arg0 @ abi.arg0, arg1 @ abi.arg1
		let p @ abi.t0, c @ abi.t1, fc @ abi.arg2, delta @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if tbl_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if br_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			tbl := tbl_in
			br := br_in
			max_l = mem32[tbl + HuffTable.max_len]
			if max_l == 0 then
				r0 = 0
				r1 = 0
			elseif max_l >u MAX_BITS then
				r0 = 0
				r1 = 0
			else
				len = 1
				code = 0
				r0 = 0
				r1 = 0
				while len <=u max_l do
					arg0 := br
					arg1 = 1
					invoke bs.read_msb
					if r1 == 0 then
						r0 = 0
						r1 = 0
						break
					end
					code <<= 1
					code |= r0

					p := len
					p <<= 1
					p += tbl
					c = mem16[p + HuffTable.counts]

					p := len
					p <<= 2
					p += tbl
					fc = mem32[p + HuffTable.first_code]

					if code >=u fc then
						delta := code
						delta -= fc
						if delta <u c then
							p := len
							p <<= 1
							p += tbl
							c = mem16[p + HuffTable.offsets]
							delta += c
							p := delta
							p <<= 1
							p += tbl
							delta = mem16[p + HuffTable.dec_sym]
							r0 := delta
							r1 = 1
							break
						end
					end

					r0 = 0
					r1 = 0
					len += 1
				end
			end
		end
		ret
	end

decode_symbol_lsb:
	do
		let tbl_in @ abi.arg0, br_in @ abi.arg1
		let tbl @ abi.s0, br @ abi.s1, max_l @ abi.s2, len @ abi.s3, code @ abi.s4
		let arg0 @ abi.arg0, arg1 @ abi.arg1
		let p @ abi.t0, c @ abi.t1, fc @ abi.arg2, delta @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if tbl_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if br_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			tbl := tbl_in
			br := br_in
			max_l = mem32[tbl + HuffTable.max_len]
			if max_l == 0 then
				r0 = 0
				r1 = 0
			elseif max_l >u MAX_BITS then
				r0 = 0
				r1 = 0
			else
				len = 1
				code = 0
				r0 = 0
				r1 = 0
				while len <=u max_l do
					arg0 := br
					arg1 = 1
					invoke bs.read_lsb
					if r1 == 0 then
						r0 = 0
						r1 = 0
						break
					end
					code <<= 1
					code |= r0

					p := len
					p <<= 1
					p += tbl
					c = mem16[p + HuffTable.counts]

					p := len
					p <<= 2
					p += tbl
					fc = mem32[p + HuffTable.first_code]

					if code >=u fc then
						delta := code
						delta -= fc
						if delta <u c then
							p := len
							p <<= 1
							p += tbl
							c = mem16[p + HuffTable.offsets]
							delta += c
							p := delta
							p <<= 1
							p += tbl
							delta = mem16[p + HuffTable.dec_sym]
							r0 := delta
							r1 = 1
							break
						end
					end

					r0 = 0
					r1 = 0
					len += 1
				end
			end
		end
		ret
	end

encode_symbol_msb:
	do
		let tbl @ abi.arg0, bw @ abi.arg1, sym @ abi.arg2
		let arg0 @ abi.arg0, arg1 @ abi.arg1, arg2 @ abi.arg2
		let nsyms @ abi.t0, p @ abi.t1, clen @ abi.arg3, code @ abi.t0
		let res @ abi.ret0

		sym <<= 32
		sym >>= 32
		if tbl == 0 then
			res = 0
			ret
		end
		if bw == 0 then
			res = 0
			ret
		end
		nsyms = mem32[tbl + HuffTable.num_syms]
		if sym >=u nsyms then
			res = 0
			ret
		end
		p := tbl
		p += sym
		clen = mem8[p + HuffTable.enc_len]
		if clen == 0 then
			res = 0
			ret
		end
		p := sym
		p <<= 2
		p += tbl
		code = mem32[p + HuffTable.enc_code]

		frame save abi.lr, align 16
			arg0 := bw
			arg1 := code
			arg2 := clen
			invoke bs.write_msb
		end
		ret
	end

encode_symbol_lsb:
	do
		let tbl @ abi.arg0, bw @ abi.arg1, sym @ abi.arg2
		let arg0 @ abi.arg0, arg1 @ abi.arg1, arg2 @ abi.arg2
		let nsyms @ abi.t0, p @ abi.t1, clen @ abi.arg3, code @ abi.arg2, bit @ abi.arg0
		let res @ abi.ret0

		sym <<= 32
		sym >>= 32
		if tbl == 0 then
			res = 0
			ret
		end
		if bw == 0 then
			res = 0
			ret
		end
		nsyms = mem32[tbl + HuffTable.num_syms]
		if sym >=u nsyms then
			res = 0
			ret
		end
		p := tbl
		p += sym
		clen = mem8[p + HuffTable.enc_len]
		if clen == 0 then
			res = 0
			ret
		end
		p := sym
		p <<= 2
		p += tbl
		code = mem32[p + HuffTable.enc_code]

		// Bit-reverse code across clen bits for DEFLATE/LSB-first emission
		nsyms = 0
		p := clen
		while p >u 0 do
			nsyms <<= 1
			bit := code
			bit &= 1
			nsyms |= bit
			code >>= 1
			p -= 1
		end

		frame save abi.lr, align 16
			arg0 := bw
			arg1 := nsyms
			arg2 := clen
			invoke bs.write_lsb
		end
		ret
	end

compress_bytes:
	do
		let tbl_in @ abi.arg0, src_in @ abi.arg1, slen_in @ abi.arg2
		let dst_in @ abi.arg3
		let tbl @ abi.s0, src @ abi.s1, slen @ abi.s2, idx @ abi.s3, bw_p @ abi.s4
		let arg0 @ abi.arg0, arg1 @ abi.arg1, arg2 @ abi.arg2
		let tmp @ abi.t0, dcap_in @ abi.t1
		let res @ abi.ret0

		if_abi win64_x64
			mov @dcap_in, [rsp + 40]
		elseif_arch x86_64
			mov @dcap_in, r8
		elseif_arch aarch64
			mov @dcap_in, x4
		end

		if tbl_in == 0 then
			res = -1
			ret
		end
		if slen_in == 0 then
			res = 0
			ret
		end
		if src_in == 0 then
			res = -1
			ret
		end
		if dst_in == 0 then
			res = -1
			ret
		end
		if dcap_in == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bw: u8[40]), align 16
			tbl := tbl_in
			src := src_in
			slen := slen_in
			addr_stack @bw_p, frame.bw

			arg0 := bw_p
			arg1 := dst_in
			arg2 := dcap_in
			invoke bs.writer_init

			idx = 0
			while idx <u slen do
				arg0 := tbl
				arg1 := bw_p
				arg2 = mem8[src + idx]
				invoke encode_symbol_msb
				if res == 0 then
					break
				end
				idx += 1
			end

			if idx <u slen then
				res = -1
			else
				arg0 := bw_p
				invoke bs.flush_msb
				tmp = mem32[bw_p + bs.BitWriter.overflow]
				if tmp ~= 0 then
					res = -1
				end
			end
		end
		ret
	end

decompress_bytes:
	do
		let tbl_in @ abi.arg0, src_in @ abi.arg1, slen_in @ abi.arg2
		let dst_in @ abi.arg3
		let tbl @ abi.s0, dst @ abi.s1, scnt @ abi.s2, idx @ abi.s3, br_p @ abi.s4
		let arg0 @ abi.arg0, arg1 @ abi.arg1, arg2 @ abi.arg2
		let dcap_in @ abi.t0, scnt_in @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if_abi win64_x64
			mov @dcap_in, [rsp + 40]
			mov @scnt_in, [rsp + 48]
		elseif_arch x86_64
			mov @dcap_in, r8
			mov @scnt_in, r9
		elseif_arch aarch64
			mov @dcap_in, x4
			mov @scnt_in, x5
		end

		if tbl_in == 0 then
			r0 = -1
			ret
		end
		if scnt_in >u dcap_in then
			r0 = -1
			ret
		end
		if scnt_in == 0 then
			r0 = 0
			ret
		end
		if src_in == 0 then
			r0 = -1
			ret
		end
		if dst_in == 0 then
			r0 = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(br: u8[40]), align 16
			tbl := tbl_in
			dst := dst_in
			scnt := scnt_in
			addr_stack @br_p, frame.br

			arg0 := br_p
			arg1 := src_in
			arg2 := slen_in
			invoke bs.reader_init

			idx = 0
			while idx <u scnt do
				arg0 := tbl
				arg1 := br_p
				invoke decode_symbol_msb
				if r1 == 0 then
					break
				end
				if r0 >u 255 then
					break
				end
				mem8[dst + idx] = r0
				idx += 1
			end

			if idx <u scnt then
				r0 = -1
			else
				r0 := scnt
			end
		end
		ret
	end

end
