// std/net/pcap.asm — Layer 1: Freestanding Classic PCAP & PCAPNG Reader / Writer
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

MAGIC_USEC = 0xa1b2c3d4
MAGIC_NSEC = 0xa1b23c4d
LINKTYPE_ETHERNET = 1
LINKTYPE_RAW = 101

BLOCK_SHB = 0x0a0d0d0a
BLOCK_IDB = 0x00000001
BLOCK_EPB = 0x00000006
BYTE_ORDER_MAGIC = 0x1a2b3c4d

struct PcapGlobalHdr
	magic:         u32
	version_major: u16
	version_minor: u16
	thiszone:      i32
	sigfigs:       u32
	snaplen:       u32
	network:       u32
end
assert PcapGlobalHdr.SIZE == 24

struct PcapPacketHdr
	ts_sec:   u32
	ts_sub:   u32
	incl_len: u32
	orig_len: u32
end
assert PcapPacketHdr.SIZE == 16

struct PcapReader, layout=c
	buf:           ptr
	len:           usize
	offset:        usize
	snaplen:       u32
	linktype:      u32
	is_nano:       u32
	version_major: u16
	version_minor: u16
end
assert PcapReader.SIZE == 40

struct PcapngBlockHdr
	block_type:         u32
	block_total_length: u32
end
assert PcapngBlockHdr.SIZE == 8

struct PcapngEpbHdr
	block_type:         u32
	block_total_length: u32
	interface_id:       u32
	ts_high:            u32
	ts_low:             u32
	captured_len:       u32
	original_len:       u32
end
assert PcapngEpbHdr.SIZE == 28

// hydro: function write_global_hdr(buf: *u8, cap: usize, snaplen: u32, linktype: u32, nano: bool): usize
contract write_global_hdr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_packet(buf: *u8, cap: usize, hdr: *const PcapPacketHdr, pkt: *const u8): usize
contract write_packet
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function reader_init(r: *PcapReader, buf: *const u8, len: usize): bool
contract reader_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function reader_next(r: *PcapReader, out_hdr: *PcapPacketHdr, out_pkt_ptr: **const u8): i32
contract reader_next
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_shb(buf: *u8, cap: usize): usize
contract write_shb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_idb(buf: *u8, cap: usize, linktype: u16, snaplen: u32): usize
contract write_idb
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_epb(buf: *u8, cap: usize, hdr: *const PcapngEpbHdr, pkt: *const u8): usize
contract write_epb
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function pcapng_next_block(buf: *const u8, len: usize, off_ptr: *usize, out_type_ptr: *u32, out_body_ptr: **const u8, out_body_len_ptr: *usize): i32
contract pcapng_next_block
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

region text, align=16

write_global_hdr:
	do
		let buf @ abi.arg0, cap @ abi.arg1, snaplen @ abi.arg2
		let linktype @ abi.arg3, nano @ abi.arg4
		let t0 @ abi.t0, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if cap <u 24 then
			rv = 0
			ret
		end

		nano &= 0xff
		if nano ~= 0 then
			movi @t0, MAGIC_NSEC
		else
			movi @t0, MAGIC_USEC
		end
		mem32[buf + PcapGlobalHdr.magic] = t0:32
		t0 = 2
		mem16[buf + PcapGlobalHdr.version_major] = t0:32
		t0 = 4
		mem16[buf + PcapGlobalHdr.version_minor] = t0:32
		t0 = 0
		mem32[buf + PcapGlobalHdr.thiszone] = t0:32
		mem32[buf + PcapGlobalHdr.sigfigs] = t0:32
		mem32[buf + PcapGlobalHdr.snaplen] = snaplen:32
		mem32[buf + PcapGlobalHdr.network] = linktype:32

		rv = 24
		ret
	end

write_packet:
	do
		let buf @ abi.arg0, cap @ abi.arg1, hdr @ abi.arg2, pkt @ abi.arg3
		let incl @ abi.arg4, total @ abi.arg5
		let tmp @ abi.t0, orig @ abi.t1, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if hdr == 0 then
			rv = 0
			ret
		end

		incl:32 = mem32[hdr + PcapPacketHdr.incl_len]
		orig:32 = mem32[hdr + PcapPacketHdr.orig_len]
		if incl >u orig then
			rv = 0
			ret
		end
		if incl ~= 0 then
			if pkt == 0 then
				rv = 0
				ret
			end
		end

		total = incl
		total += 16
		if cap <u total then
			rv = 0
			ret
		end

		tmp:32 = mem32[hdr + PcapPacketHdr.ts_sec]
		mem32[buf + PcapPacketHdr.ts_sec] = tmp:32
		tmp:32 = mem32[hdr + PcapPacketHdr.ts_sub]
		mem32[buf + PcapPacketHdr.ts_sub] = tmp:32
		mem32[buf + PcapPacketHdr.incl_len] = incl:32
		mem32[buf + PcapPacketHdr.orig_len] = orig:32

		buf += 16
		while incl ~= 0 do
			tmp = mem8[pkt]
			mem8[buf] = tmp:32
			pkt += 1
			buf += 1
			incl -= 1
		end
		rv = total
		ret
	end

reader_init:
	do
		let r @ abi.arg0, buf @ abi.arg1, len @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		if r == 0 then
			rv = 0
			ret
		end
		if buf == 0 then
			rv = 0
			ret
		end
		if len <u 24 then
			rv = 0
			ret
		end

		t0:32 = mem32[buf + PcapGlobalHdr.magic]
		movi @t1, MAGIC_USEC
		if t0 == t1 then
			t1 = 0
		else
			movi @t1, MAGIC_NSEC
			if t0 ~= t1 then
				rv = 0
				ret
			end
			t1 = 1
		end

		mem64[r + PcapReader.buf] = buf
		mem64[r + PcapReader.len] = len
		t0 = 24
		mem64[r + PcapReader.offset] = t0
		mem32[r + PcapReader.is_nano] = t1:32

		t0 = mem16[buf + PcapGlobalHdr.version_major]
		mem16[r + PcapReader.version_major] = t0:32
		t0 = mem16[buf + PcapGlobalHdr.version_minor]
		mem16[r + PcapReader.version_minor] = t0:32
		t0:32 = mem32[buf + PcapGlobalHdr.snaplen]
		mem32[r + PcapReader.snaplen] = t0:32
		t0:32 = mem32[buf + PcapGlobalHdr.network]
		mem32[r + PcapReader.linktype] = t0:32

		rv = 1
		ret
	end

reader_next:
	do
		let r @ abi.arg0, out_hdr @ abi.arg1, out_pkt @ abi.arg2
		let base @ abi.arg3, off @ abi.arg4, rem @ abi.arg5
		let incl @ abi.t0, tmp @ abi.t1, rv @ abi.ret0

		if r == 0 then
			rv = -1
			ret
		end

		base = mem64[r + PcapReader.buf]
		rem = mem64[r + PcapReader.len]
		off = mem64[r + PcapReader.offset]

		if off == rem then
			rv = 0
			ret
		end
		if off >u rem then
			rv = -1
			ret
		end
		rem -= off
		if rem <u 16 then
			rv = -1
			ret
		end

		base += off
		incl:32 = mem32[base + PcapPacketHdr.incl_len]
		rem -= 16
		if incl >u rem then
			rv = -1
			ret
		end

		if out_hdr ~= 0 then
			tmp:32 = mem32[base + PcapPacketHdr.ts_sec]
			mem32[out_hdr + PcapPacketHdr.ts_sec] = tmp:32
			tmp:32 = mem32[base + PcapPacketHdr.ts_sub]
			mem32[out_hdr + PcapPacketHdr.ts_sub] = tmp:32
			mem32[out_hdr + PcapPacketHdr.incl_len] = incl:32
			tmp:32 = mem32[base + PcapPacketHdr.orig_len]
			mem32[out_hdr + PcapPacketHdr.orig_len] = tmp:32
		end

		base += 16
		if out_pkt ~= 0 then
			mem64[out_pkt] = base
		end

		off += 16
		off += incl
		mem64[r + PcapReader.offset] = off

		rv = 1
		ret
	end

write_shb:
	do
		let buf @ abi.arg0, cap @ abi.arg1
		let t0 @ abi.t0, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if cap <u 28 then
			rv = 0
			ret
		end

		movi @t0, BLOCK_SHB
		mem32[buf + 0] = t0:32
		t0 = 28
		mem32[buf + 4] = t0:32
		movi @t0, BYTE_ORDER_MAGIC
		mem32[buf + 8] = t0:32
		t0 = 1
		mem16[buf + 12] = t0:32
		t0 = 0
		mem16[buf + 14] = t0:32
		t0 = -1
		mem64[buf + 16] = t0
		t0 = 28
		mem32[buf + 24] = t0:32

		rv = 28
		ret
	end

write_idb:
	do
		let buf @ abi.arg0, cap @ abi.arg1
		let linktype @ abi.arg2, snaplen @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0

		if buf == 0 then
			rv = 0
			ret
		end
		if cap <u 20 then
			rv = 0
			ret
		end

		t0 = BLOCK_IDB
		mem32[buf + 0] = t0:32
		t0 = 20
		mem32[buf + 4] = t0:32
		mem16[buf + 8] = linktype:32
		t0 = 0
		mem16[buf + 10] = t0:32
		mem32[buf + 12] = snaplen:32
		t0 = 20
		mem32[buf + 16] = t0:32

		rv = 20
		ret
	end

write_epb:
	do
		let buf @ abi.arg0, cap @ abi.arg1, hdr @ abi.arg2, pkt @ abi.arg3
		let cap_len @ abi.arg4, total @ abi.arg5
		let tmp @ abi.t0, pad @ abi.t1, rv @ abi.ret0
		let orig @ abi.s0

		if buf == 0 then
			rv = 0
			ret
		end
		if hdr == 0 then
			rv = 0
			ret
		end

		cap_len:32 = mem32[hdr + PcapngEpbHdr.captured_len]
		movi @tmp, 0xffffffdc
		if cap_len >u tmp then
			rv = 0
			ret
		end
		if cap_len ~= 0 then
			if pkt == 0 then
				rv = 0
				ret
			end
		end

		// padded_len = (cap_len + 3) & ~3; total = 32 + padded_len
		total = cap_len
		total += 3
		total &= ~3
		pad = total
		pad -= cap_len
		total += 32

		if cap <u total then
			rv = 0
			ret
		end

		frame save abi.s0, align 16
			tmp = BLOCK_EPB
			mem32[buf + PcapngEpbHdr.block_type] = tmp:32
			mem32[buf + PcapngEpbHdr.block_total_length] = total:32
			tmp:32 = mem32[hdr + PcapngEpbHdr.interface_id]
			mem32[buf + PcapngEpbHdr.interface_id] = tmp:32
			tmp:32 = mem32[hdr + PcapngEpbHdr.ts_high]
			mem32[buf + PcapngEpbHdr.ts_high] = tmp:32
			tmp:32 = mem32[hdr + PcapngEpbHdr.ts_low]
			mem32[buf + PcapngEpbHdr.ts_low] = tmp:32
			mem32[buf + PcapngEpbHdr.captured_len] = cap_len:32
			orig:32 = mem32[hdr + PcapngEpbHdr.original_len]
			mem32[buf + PcapngEpbHdr.original_len] = orig:32

			buf += 28
			while cap_len ~= 0 do
				tmp = mem8[pkt]
				mem8[buf] = tmp:32
				pkt += 1
				buf += 1
				cap_len -= 1
			end
			tmp = 0
			while pad ~= 0 do
				mem8[buf] = tmp:32
				buf += 1
				pad -= 1
			end
			mem32[buf] = total:32
			rv = total
		end
		ret
	end

pcapng_next_block:
	do
		let buf @ abi.arg0, len @ abi.arg1, off_ptr @ abi.arg2
		let out_type @ abi.arg3, out_body @ abi.arg4, out_blen @ abi.arg5
		let blen @ abi.t0, tmp @ abi.t1, rv @ abi.ret0
		let off @ abi.s0, rem @ abi.s1

		if buf == 0 then
			rv = -1
			ret
		end
		if off_ptr == 0 then
			rv = -1
			ret
		end

		frame save abi.s0, abi.s1, align 16
			off = mem64[off_ptr]
			if off == len then
				rv = 0
			elseif off >u len then
				rv = -1
			else
				rem = len
				rem -= off
				if rem <u 12 then
					rv = -1
				else
					tmp = buf
					tmp += off
					blen:32 = mem32[tmp + 4]
					tmp = blen
					tmp &= 3
					if blen <u 12 then
						rv = -1
					elseif tmp ~= 0 then
						rv = -1
					elseif blen >u rem then
						rv = -1
					else
						// Verify trailing block_total_length matches leading length
						rem = off
						rem += blen
						rem -= 4
						tmp:32 = mem32[buf + rem]
						if tmp ~= blen then
							rv = -1
						else
							if out_type ~= 0 then
								tmp:32 = mem32[buf + off]
								mem32[out_type] = tmp:32
							end
							if out_body ~= 0 then
								tmp = buf
								tmp += off
								tmp += 8
								mem64[out_body] = tmp
							end
							if out_blen ~= 0 then
								tmp = blen
								tmp -= 12
								mem64[out_blen] = tmp
							end
							off += blen
							mem64[off_ptr] = off
							rv = 1
						end
					end
				end
			end
		end
		ret
	end

end
