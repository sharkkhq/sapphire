// std/hw/fdt.asm — Layer 1: Bounds-Checked Big-Endian Flattened Device Tree (DTB v17) Walker
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe, --no-simd compatible)
// Regions: text

module_version 1, 0, 0

MAGIC       = 0xd00dfeed
VERSION     = 17
HEADER_SIZE = 40
MAX_DEPTH   = 32

TOKEN_BEGIN_NODE = 1 // advise:ignore enum-opportunity
TOKEN_END_NODE   = 2
TOKEN_PROP       = 3
TOKEN_NOP        = 4
TOKEN_END        = 9

// Wire-packed big-endian DTB v17 header
struct Header
	magic:             u32
	totalsize:         u32
	off_dt_struct:     u32
	off_dt_strings:    u32
	off_mem_rsvmap:    u32
	version:           u32
	last_comp_version: u32
	boot_cpuid_phys:   u32
	size_dt_strings:   u32
	size_dt_struct:    u32
end
assert Header.SIZE == 40

struct ReserveEntry
	address: u64
	size:    u64
end
assert ReserveEntry.SIZE == 16

// Host-order decoded DTB header summary
struct Info, layout=c
	totalsize:         u32
	off_struct:        u32
	size_struct:       u32
	off_strings:       u32
	size_strings:      u32
	off_mem_rsvmap:    u32
	version:           u32
	last_comp_version: u32
	boot_cpuid_phys:   u32
	_pad:              u32
end
assert Info.SIZE == 40

struct Token, layout=c
	kind:     u32
	depth:    u32
	name_ptr: u64
	data_ptr: u64
	data_len: u32
	next_off: u32
end
assert Token.SIZE == 32

// hydro: function read_be32(src: *const u8): u32
contract read_be32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function read_be64(src: *const u8): u64
contract read_be64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_header(dtb: *const u8, len: usize, out: *Info): bool
contract parse_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function read_mem_rsv(dtb: *const u8, info: *const Info, index: usize, out: *ReserveEntry): bool
contract read_mem_rsv
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function next_token(dtb: *const u8, info: *const Info, cur_off: u32, depth: u32, out: *Token): i64
contract next_token
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

region text, align=16

read_be32:
	do
		let src @ abi.arg0, out @ abi.ret0
		if src == 0 then
			out = 0
			ret
		end
		out = mem32[src]
		out = bswap32(out)
		ret
	end

read_be64:
	do
		let src @ abi.arg0, out @ abi.ret0
		if src == 0 then
			out = 0
			ret
		end
		out = mem64[src]
		out = bswap64(out)
		ret
	end

parse_header:
	do
		let dtb @ abi.arg0, len @ abi.arg1, info @ abi.arg2
		let total_v @ abi.arg3, span_v @ abi.arg4
		let tmp @ abi.t0, tmp2 @ abi.t1, out @ abi.ret0

		if dtb == 0 then
			out = 0
			ret
		end
		if info == 0 then
			out = 0
			ret
		end
		if len <u HEADER_SIZE then
			out = 0
			ret
		end

		tmp = mem32[dtb + Header.magic]
		tmp = bswap32(tmp)
		movi @tmp2, MAGIC
		if tmp ~= tmp2 then
			out = 0
			ret
		end

		// totalsize
		total_v = mem32[dtb + Header.totalsize]
		total_v = bswap32(total_v)
		if total_v <u HEADER_SIZE then
			out = 0
			ret
		end
		if total_v >u len then
			out = 0
			ret
		end

		// version >= 17 and last_comp_version <= 17
		tmp = mem32[dtb + Header.version]
		tmp = bswap32(tmp)
		if tmp <u VERSION then
			out = 0
			ret
		end
		mem32[info + Info.version] = tmp

		tmp = mem32[dtb + Header.last_comp_version]
		tmp = bswap32(tmp)
		if tmp >u VERSION then
			out = 0
			ret
		end
		mem32[info + Info.last_comp_version] = tmp

		tmp = mem32[dtb + Header.boot_cpuid_phys]
		tmp = bswap32(tmp)
		mem32[info + Info.boot_cpuid_phys] = tmp
		tmp = 0
		mem32[info + Info._pad] = tmp

		// struct block bounds & 4-byte alignment
		tmp = mem32[dtb + Header.off_dt_struct]
		tmp = bswap32(tmp)
		tmp2 = tmp
		tmp2 &= 3
		if tmp2 ~= 0 then
			out = 0
			ret
		end
		span_v = mem32[dtb + Header.size_dt_struct]
		span_v = bswap32(span_v)
		tmp2 = tmp
		tmp2 += span_v
		if tmp2 <u tmp then
			out = 0
			ret
		end
		if tmp2 >u total_v then
			out = 0
			ret
		end
		mem32[info + Info.off_struct] = tmp
		mem32[info + Info.size_struct] = span_v

		// strings block bounds
		tmp = mem32[dtb + Header.off_dt_strings]
		tmp = bswap32(tmp)
		span_v = mem32[dtb + Header.size_dt_strings]
		span_v = bswap32(span_v)
		tmp2 = tmp
		tmp2 += span_v
		if tmp2 <u tmp then
			out = 0
			ret
		end
		if tmp2 >u total_v then
			out = 0
			ret
		end
		mem32[info + Info.off_strings] = tmp
		mem32[info + Info.size_strings] = span_v

		// mem_rsvmap bounds & 8-byte alignment
		tmp = mem32[dtb + Header.off_mem_rsvmap]
		tmp = bswap32(tmp)
		tmp2 = tmp
		tmp2 &= 7
		if tmp2 ~= 0 then
			out = 0
			ret
		end
		tmp2 = tmp
		tmp2 += ReserveEntry.SIZE
		if tmp2 <u tmp then
			out = 0
			ret
		end
		if tmp2 >u total_v then
			out = 0
			ret
		end
		mem32[info + Info.off_mem_rsvmap] = tmp
		mem32[info + Info.totalsize] = total_v

		out = 1
		ret
	end

read_mem_rsv:
	do
		let dtb @ abi.arg0, info @ abi.arg1, index @ abi.arg2, dest @ abi.arg3
		let total @ abi.arg4, off @ abi.arg5
		let addr_v @ abi.t0, size_v @ abi.t1, out @ abi.ret0

		if dtb == 0 then
			out = 0
			ret
		end
		if info == 0 then
			out = 0
			ret
		end
		if dest == 0 then
			out = 0
			ret
		end
		// Prevent index << 4 overflow
		movi @addr_v, 0x0fffffff
		if index >u addr_v then
			out = 0
			ret
		end

		total = mem32[info + Info.totalsize]
		off = mem32[info + Info.off_mem_rsvmap]
		addr_v = index
		addr_v <<= 4
		off += addr_v
		if off <u addr_v then
			out = 0
			ret
		end
		addr_v = off
		addr_v += ReserveEntry.SIZE
		if addr_v <u off then
			out = 0
			ret
		end
		if addr_v >u total then
			out = 0
			ret
		end

		addr_v = dtb
		addr_v += off
		size_v = mem64[addr_v + ReserveEntry.size]
		size_v = bswap64(size_v)
		addr_v = mem64[addr_v + ReserveEntry.address]
		addr_v = bswap64(addr_v)

		if addr_v == 0 then
			if size_v == 0 then
				out = 0
				ret
			end
		end
		mem64[dest + ReserveEntry.address] = addr_v
		mem64[dest + ReserveEntry.size] = size_v
		out = 1
		ret
	end

next_token:
	do
		let dtb @ abi.arg0, info @ abi.arg1, cur_off @ abi.arg2, depth @ abi.arg3, tok_out @ abi.arg4
		let tmp @ abi.t0, tmp2 @ abi.t1, out @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let sbase @ abi.s0, ssz @ abi.s1, kind @ abi.s2, pos @ abi.s3

			cur_off:32 = cur_off:32
			depth:32 = depth:32
			if dtb == 0 then
				out = -1
				goto .done
			end
			if info == 0 then
				out = -1
				goto .done
			end
			if tok_out == 0 then
				out = -1
				goto .done
			end
			tmp = cur_off
			tmp &= 3
			if tmp ~= 0 then
				out = -1
				goto .done
			end

			sbase = mem32[info + Info.off_struct]
			sbase += dtb
			ssz = mem32[info + Info.size_struct]
			pos = cur_off

			.next_loop:
			tmp = pos
			tmp += 4
			if tmp <u pos then
				out = -1
				goto .done
			end
			if tmp >u ssz then
				out = -1
				goto .done
			end
			kind = mem32[sbase + pos]
			kind = bswap32(kind)
			pos = tmp

			if kind == TOKEN_NOP then
				goto .next_loop
			end
			if kind == TOKEN_END then
				out = 0
				goto .done
			end

			if kind == TOKEN_BEGIN_NODE then
				if depth >=u MAX_DEPTH then
					out = -1
					goto .done
				end
				// Scan NUL-terminated node name inside dt_struct
				tmp = pos
				while tmp <u ssz do
					tmp2 = mem8[sbase + tmp]
					if tmp2 == 0 then
						goto .node_nul_found
					end
					tmp += 1
				end
				out = -1
				goto .done
				.node_nul_found:
				tmp2 = sbase
				tmp2 += pos
				mem64[tok_out + Token.name_ptr] = tmp2
				tmp += 1
				tmp += 3
				tmp2 = 3
				tmp2 = ~tmp2
				tmp &= tmp2
				if tmp >u ssz then
					out = -1
					goto .done
				end
				mem32[tok_out + Token.kind] = kind
				depth += 1
				mem32[tok_out + Token.depth] = depth
				tmp2 = 0
				mem64[tok_out + Token.data_ptr] = tmp2
				mem32[tok_out + Token.data_len] = tmp2
				mem32[tok_out + Token.next_off] = tmp
				out = 1
				goto .done
			end

			if kind == TOKEN_END_NODE then
				if depth == 0 then
					out = -1
					goto .done
				end
				mem32[tok_out + Token.kind] = kind
				depth -= 1
				mem32[tok_out + Token.depth] = depth
				tmp2 = 0
				mem64[tok_out + Token.name_ptr] = tmp2
				mem64[tok_out + Token.data_ptr] = tmp2
				mem32[tok_out + Token.data_len] = tmp2
				mem32[tok_out + Token.next_off] = pos
				out = 1
				goto .done
			end

			if kind == TOKEN_PROP then
				tmp = pos
				tmp += 8
				if tmp <u pos then
					out = -1
					goto .done
				end
				if tmp >u ssz then
					out = -1
					goto .done
				end
				// data_len in cur_off (reused), name_off in tmp2
				cur_off = mem32[sbase + pos]
				cur_off = bswap32(cur_off)
				pos += 4
				tmp2 = mem32[sbase + pos]
				tmp2 = bswap32(tmp2)
				pos += 4

				// Validate property name inside dt_strings (must be NUL-terminated)
				tmp = mem32[info + Info.size_strings]
				if tmp2 >=u tmp then
					out = -1
					goto .done
				end
				// Scan dt_strings from name_off to size_strings for NUL
				let str_base @ abi.arg5
				str_base = mem32[info + Info.off_strings]
				str_base += dtb
				while tmp2 <u tmp do
					kind = mem8[str_base + tmp2]
					if kind == 0 then
						goto .prop_name_ok
					end
					tmp2 += 1
				end
				out = -1
				goto .done
				.prop_name_ok:
				// Re-read name_off to store exact name_ptr
				tmp2 = pos
				tmp2 -= 4
				tmp2 = mem32[sbase + tmp2]
				tmp2 = bswap32(tmp2)
				str_base += tmp2
				mem64[tok_out + Token.name_ptr] = str_base

				// Validate property data bounds + 4-byte aligned advance
				tmp = cur_off
				tmp += 3
				if tmp <u cur_off then
					out = -1
					goto .done
				end
				tmp2 = 3
				tmp2 = ~tmp2
				tmp &= tmp2
				tmp2 = pos
				tmp2 += tmp
				if tmp2 <u pos then
					out = -1
					goto .done
				end
				if tmp2 >u ssz then
					out = -1
					goto .done
				end

				kind = TOKEN_PROP
				mem32[tok_out + Token.kind] = kind
				mem32[tok_out + Token.depth] = depth
				tmp = sbase
				tmp += pos
				mem64[tok_out + Token.data_ptr] = tmp
				mem32[tok_out + Token.data_len] = cur_off
				mem32[tok_out + Token.next_off] = tmp2
				out = 1
				goto .done
			end

			out = -1
			.done:
		end
		ret
	end
end
