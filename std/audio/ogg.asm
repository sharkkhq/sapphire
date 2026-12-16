// std/audio/ogg.asm — Layer 1: Freestanding RFC 3533 Ogg Page Scanner, Streaming Reader & Muxer
// Dependencies: std/audio/types.asm (L0, 0 bytes on import, zero OS imports, zero syscalls, --no-simd, pin-safe)
// Regions: rodata, text

module_version 1, 0, 0

import "types.asm" as at

// ============================================================================
// Constants
// ============================================================================

FLAG_CONTINUED = 0x01
FLAG_BOS       = 0x02
FLAG_EOS       = 0x04
FLAG_FLUSH     = 0x10

PKT_OK  = 1
PKT_EOF = 0
PKT_ERR = -1

_OGG_MAGIC        = 0x5367674F
_OGG_HDR_MIN      = 27
_OGG_PAGE_MIN_CAP = 282
_OGG_MAX_SEGMENTS = 255

// ============================================================================
// Caller-Owned Structs
// ============================================================================

struct PageInfo, layout=c
	version:      u8
	header_type:  u8
	num_segments: u8
	_pad:         u8
	serial:       u32
	seq_no:       u32
	crc:          u32
	granule_pos:  i64
	header_len:   u32
	body_len:     u32
	page_len:     u32
	_pad2:        u32
end

assert PageInfo.SIZE == 40
assert PageInfo.ALIGN == 8
assert PageInfo.version == 0
assert PageInfo.header_type == 1
assert PageInfo.num_segments == 2
assert PageInfo.serial == 4
assert PageInfo.seq_no == 8
assert PageInfo.crc == 12
assert PageInfo.granule_pos == 16
assert PageInfo.header_len == 24
assert PageInfo.body_len == 28
assert PageInfo.page_len == 32

struct StreamState, layout=c
	src:          ptr
	src_len:      usize
	page_pos:     usize
	body_pos:     usize
	page_end:     usize
	granule_pos:  i64
	serial:       u32
	seq_no:       u32
	header_type:  u8
	num_segments: u8
	seg_idx:      u8
	has_page:     u8
	bos_seen:     u8
	eos_seen:     u8
	has_serial:   u8
	_pad:         u8
end

assert StreamState.SIZE == 64
assert StreamState.ALIGN == 8
assert StreamState.src == 0
assert StreamState.src_len == 8
assert StreamState.page_pos == 16
assert StreamState.body_pos == 24
assert StreamState.page_end == 32
assert StreamState.granule_pos == 40
assert StreamState.serial == 48
assert StreamState.seq_no == 52
assert StreamState.header_type == 56
assert StreamState.num_segments == 57
assert StreamState.seg_idx == 58
assert StreamState.has_page == 59
assert StreamState.bos_seen == 60
assert StreamState.eos_seen == 61
assert StreamState.has_serial == 62

struct SourceStream, layout=c
	src:           ptr
	page_buf:      ptr
	page_cap:      usize
	page_file_off: u64
	next_file_off: u64
	granule_pos:   i64
	body_pos:      u32
	page_len:      u32
	serial:        u32
	seq_no:        u32
	header_type:   u8
	num_segments:  u8
	seg_idx:       u8
	has_page:      u8
	bos_seen:      u8
	eos_seen:      u8
	has_serial:    u8
	_pad0:         u8
	stream_start:  u64
	stream_end:    u64
	_pad1:         u64
end

assert SourceStream.SIZE == 96
assert SourceStream.ALIGN == 8
assert SourceStream.src == 0
assert SourceStream.page_buf == 8
assert SourceStream.page_cap == 16
assert SourceStream.page_file_off == 24
assert SourceStream.next_file_off == 32
assert SourceStream.granule_pos == 40
assert SourceStream.body_pos == 48
assert SourceStream.page_len == 52
assert SourceStream.serial == 56
assert SourceStream.seq_no == 60
assert SourceStream.header_type == 64
assert SourceStream.num_segments == 65
assert SourceStream.seg_idx == 66
assert SourceStream.has_page == 67
assert SourceStream.bos_seen == 68
assert SourceStream.eos_seen == 69
assert SourceStream.has_serial == 70
assert SourceStream.stream_start == 72
assert SourceStream.stream_end == 80

struct OggMuxer, layout=c
	sink:         ptr
	page_buf:     ptr
	page_cap:     usize
	serial:       u32
	seq_no:       u32
	seg_count:    u32
	body_len:     u32
	last_granule: i64
end

assert OggMuxer.SIZE == 48
assert OggMuxer.ALIGN == 8
assert OggMuxer.sink == 0
assert OggMuxer.page_buf == 8
assert OggMuxer.page_cap == 16
assert OggMuxer.serial == 24
assert OggMuxer.seq_no == 28
assert OggMuxer.seg_count == 32
assert OggMuxer.body_len == 36
assert OggMuxer.last_granule == 40

struct OggPacketDesc, layout=c
	data:        ptr
	len:         usize
	granule_pos: i64
	flags:       u32
	_pad:        u32
end

assert OggPacketDesc.SIZE == 32
assert OggPacketDesc.ALIGN == 8
assert OggPacketDesc.data == 0
assert OggPacketDesc.len == 8
assert OggPacketDesc.granule_pos == 16
assert OggPacketDesc.flags == 24

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function crc32(data: *const u8, len: usize): u32
contract crc32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function verify_page(page: *const u8, page_len: usize): bool
contract verify_page
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function parse_page(buf: *const u8, len: usize, out_page: *PageInfo): bool
contract parse_page
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function stream_init(st: *StreamState, src: *const u8, src_len: usize)
contract stream_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function next_packet(st: *StreamState, out_pkt: *u8, out_cap: usize, out_len: *usize): i32
contract next_packet
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function source_init(st: *SourceStream, src: *at.ByteSource, page_buf: *u8, page_cap: usize): i32
contract source_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function source_next_packet(st: *SourceStream, out_pkt: *u8, out_cap: usize, out_len: *usize): i32
contract source_next_packet
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function source_seek_granule(st: *SourceStream, target_granule: i64): i32
contract source_seek_granule
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function mux_init(mx: *OggMuxer, sink: *at.ByteSink, page_buf: *u8, page_cap: usize): i32
contract mux_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function mux_set_serial(mx: *OggMuxer, serial: u32)
contract mux_set_serial
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function mux_write_packet(mx: *OggMuxer, pkt_desc: *const OggPacketDesc): i32
contract mux_write_packet
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function mux_flush(mx: *OggMuxer): i32
contract mux_flush
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _crc32_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _src_read_exact
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _sink_write_all
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _src_seek_set
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _read_next_page
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _find_page_from
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _mux_emit_page
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// ============================================================================
// Read-Only Data: RFC 3533 Non-Reflected CRC-32 Table (poly 0x04C11DB7)
// ============================================================================

region rodata, align=16
_ogg_crc_table:
	dword 0x00000000, 0x04c11db7, 0x09823b6e, 0x0d4326d9, 0x130476dc, 0x17c56b6b, 0x1a864db2, 0x1e475005
	dword 0x2608edb8, 0x22c9f00f, 0x2f8ad6d6, 0x2b4bcb61, 0x350c9b64, 0x31cd86d3, 0x3c8ea00a, 0x384fbdbd
	dword 0x4c11db70, 0x48d0c6c7, 0x4593e01e, 0x4152fda9, 0x5f15adac, 0x5bd4b01b, 0x569796c2, 0x52568b75
	dword 0x6a1936c8, 0x6ed82b7f, 0x639b0da6, 0x675a1011, 0x791d4014, 0x7ddc5da3, 0x709f7b7a, 0x745e66cd
	dword 0x9823b6e0, 0x9ce2ab57, 0x91a18d8e, 0x95609039, 0x8b27c03c, 0x8fe6dd8b, 0x82a5fb52, 0x8664e6e5
	dword 0xbe2b5b58, 0xbaea46ef, 0xb7a96036, 0xb3687d81, 0xad2f2d84, 0xa9ee3033, 0xa4ad16ea, 0xa06c0b5d
	dword 0xd4326d90, 0xd0f37027, 0xddb056fe, 0xd9714b49, 0xc7361b4c, 0xc3f706fb, 0xceb42022, 0xca753d95
	dword 0xf23a8028, 0xf6fb9d9f, 0xfbb8bb46, 0xff79a6f1, 0xe13ef6f4, 0xe5ffeb43, 0xe8bccd9a, 0xec7dd02d
	dword 0x34867077, 0x30476dc0, 0x3d044b19, 0x39c556ae, 0x278206ab, 0x23431b1c, 0x2e003dc5, 0x2ac12072
	dword 0x128e9dcf, 0x164f8078, 0x1b0ca6a1, 0x1fcdbb16, 0x018aeb13, 0x054bf6a4, 0x0808d07d, 0x0cc9cdca
	dword 0x7897ab07, 0x7c56b6b0, 0x71159069, 0x75d48dde, 0x6b93dddb, 0x6f52c06c, 0x6211e6b5, 0x66d0fb02
	dword 0x5e9f46bf, 0x5a5e5b08, 0x571d7dd1, 0x53dc6066, 0x4d9b3063, 0x495a2dd4, 0x44190b0d, 0x40d816ba
	dword 0xaca5c697, 0xa864db20, 0xa527fdf9, 0xa1e6e04e, 0xbfa1b04b, 0xbb60adfc, 0xb6238b25, 0xb2e29692
	dword 0x8aad2b2f, 0x8e6c3698, 0x832f1041, 0x87ee0df6, 0x99a95df3, 0x9d684044, 0x902b669d, 0x94ea7b2a
	dword 0xe0b41de7, 0xe4750050, 0xe9362689, 0xedf73b3e, 0xf3b06b3b, 0xf771768c, 0xfa325055, 0xfef34de2
	dword 0xc6bcf05f, 0xc27dede8, 0xcf3ecb31, 0xcbffd686, 0xd5b88683, 0xd1799b34, 0xdc3abded, 0xd8fba05a
	dword 0x690ce0ee, 0x6dcdfd59, 0x608edb80, 0x644fc637, 0x7a089632, 0x7ec98b85, 0x738aad5c, 0x774bb0eb
	dword 0x4f040d56, 0x4bc510e1, 0x46863638, 0x42472b8f, 0x5c007b8a, 0x58c1663d, 0x558240e4, 0x51435d53
	dword 0x251d3b9e, 0x21dc2629, 0x2c9f00f0, 0x285e1d47, 0x36194d42, 0x32d850f5, 0x3f9b762c, 0x3b5a6b9b
	dword 0x0315d626, 0x07d4cb91, 0x0a97ed48, 0x0e56f0ff, 0x1011a0fa, 0x14d0bd4d, 0x19939b94, 0x1d528623
	dword 0xf12f560e, 0xf5ee4bb9, 0xf8ad6d60, 0xfc6c70d7, 0xe22b20d2, 0xe6ea3d65, 0xeba91bbc, 0xef68060b
	dword 0xd727bbb6, 0xd3e6a601, 0xdea580d8, 0xda649d6f, 0xc423cd6a, 0xc0e2d0dd, 0xcda1f604, 0xc960ebb3
	dword 0xbd3e8d7e, 0xb9ff90c9, 0xb4bcb610, 0xb07daba7, 0xae3afba2, 0xaafbe615, 0xa7b8c0cc, 0xa379dd7b
	dword 0x9b3660c6, 0x9ff77d71, 0x92b45ba8, 0x9675461f, 0x8832161a, 0x8cf30bad, 0x81b02d74, 0x857130c3
	dword 0x5d8a9099, 0x594b8d2e, 0x5408abf7, 0x50c9b640, 0x4e8ee645, 0x4a4ffbf2, 0x470cdd2b, 0x43cdc09c
	dword 0x7b827d21, 0x7f436096, 0x7200464f, 0x76c15bf8, 0x68860bfd, 0x6c47164a, 0x61043093, 0x65c52d24
	dword 0x119b4be9, 0x155a565e, 0x18197087, 0x1cd86d30, 0x029f3d35, 0x065e2082, 0x0b1d065b, 0x0fdc1bec
	dword 0x3793a651, 0x3352bbe6, 0x3e119d3f, 0x3ad08088, 0x2497d08d, 0x2056cd3a, 0x2d15ebe3, 0x29d4f654
	dword 0xc5a92679, 0xc1683bce, 0xcc2b1d17, 0xc8ea00a0, 0xd6ad50a5, 0xd26c4d12, 0xdf2f6bcb, 0xdbee767c
	dword 0xe3a1cbc1, 0xe760d676, 0xea23f0af, 0xeee2ed18, 0xf0a5bd1d, 0xf464a0aa, 0xf9278673, 0xfde69bc4
	dword 0x89b8fd09, 0x8d79e0be, 0x803ac667, 0x84fbdbd0, 0x9abc8bd5, 0x9e7d9662, 0x933eb0bb, 0x97ffad0c
	dword 0xafb010b1, 0xab710d06, 0xa6322bdf, 0xa2f33668, 0xbcb4666d, 0xb8757bda, 0xb5365d03, 0xb1f740b4

_ogg_zero4:
	dword 0
end

// ============================================================================
// Code
// ============================================================================

region text, align=16

// _crc32_update(crc: u32, data: *const u8, len: usize) -> u32
_crc32_update:
	do
		let in_crc @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let tbl @ abi.arg3, idx @ abi.t0, entry @ abi.t1
		let crc @ abi.ret0

		crc:32 := in_crc:32
		if len ~= 0 then
			addr.near @tbl, _ogg_crc_table
			repeat
				idx:32 = crc:32
				idx:32 >>= 24
				entry = mem8[src]
				idx:32 ~= entry:32
				idx:32 &= 0xFF
				crc:32 <<= 8
				entry = mem32[tbl + idx * 4]
				crc:32 ~= entry:32
				src += 1
				len -= 1
			until len == 0
		end
		ret
	end

// crc32(data: *const u8, len: usize) -> u32
crc32:
	do
		let data @ abi.arg0, len @ abi.arg1
		let src @ abi.arg2, tbl @ abi.arg3
		let idx @ abi.t0, entry @ abi.t1
		let crc @ abi.ret0

		src = data
		crc = 0
		if len ~= 0 then
			if src ~= 0 then
				addr.near @tbl, _ogg_crc_table
				repeat
					idx:32 = crc:32
					idx:32 >>= 24
					entry = mem8[src]
					idx:32 ~= entry:32
					idx:32 &= 0xFF
					crc:32 <<= 8
					entry = mem32[tbl + idx * 4]
					crc:32 ~= entry:32
					src += 1
					len -= 1
				until len == 0
			end
		end
		ret
	end

// parse_page(buf: *const u8, len: usize, out_page: *PageInfo) -> bool
parse_page:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_buf @ abi.s0, s_len @ abi.s1, s_out @ abi.s2
		let s_hdr @ abi.s3, s_page @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_buf = a0
			s_len = a1
			s_out = a2

			if s_buf == 0 then
				goto .pp_fail
			end
			if s_len <u _OGG_HDR_MIN then
				goto .pp_fail
			end

			// Check "OggS" magic
			t0 = mem32[s_buf]
			movi @t1, _OGG_MAGIC
			if t0:32 ~= t1:32 then
				goto .pp_fail
			end

			// Check version == 0
			t0 = mem8[s_buf + 4]
			if t0 ~= 0 then
				goto .pp_fail
			end

			// header_len = 27 + num_segments
			t0 = mem8[s_buf + 26]
			s_hdr = t0
			s_hdr += _OGG_HDR_MIN
			if s_hdr >u s_len then
				goto .pp_fail
			end

			// Sum segment table to compute body_len
			a2 = 0
			a1 = 0
			while a1 <u t0 do
				a0 = _OGG_HDR_MIN
				a0 += a1
				t1 = mem8[s_buf + a0]
				a2 += t1
				a1 += 1
			end

			// page_len = header_len + body_len
			s_page = s_hdr
			s_page += a2
			if s_page >u s_len then
				goto .pp_fail
			end

			// Compute RFC 3533 CRC-32 with bytes 22..25 treated as zero
			a0 = 0
			a1 = s_buf
			a2 = 22
			invoke _crc32_update

			a0 := r0
			addr.near @a1, _ogg_zero4
			a2 = 4
			invoke _crc32_update

			a0 := r0
			a1 = s_buf
			a1 += 26
			a2 = s_page
			a2 -= 26
			invoke _crc32_update

			// Compare against stored CRC at offset 22
			t0 = mem32[s_buf + 22]
			if r0:32 ~= t0:32 then
				goto .pp_fail
			end

			// Fill PageInfo if out_page != 0
			if s_out ~= 0 then
				t1 = 0
				mem8[s_out + PageInfo.version] = t1
				t1 = mem8[s_buf + 5]
				mem8[s_out + PageInfo.header_type] = t1
				t1 = mem8[s_buf + 26]
				mem8[s_out + PageInfo.num_segments] = t1
				t1 = 0
				mem8[s_out + PageInfo._pad] = t1
				t1 = mem32[s_buf + 14]
				mem32[s_out + PageInfo.serial] = t1
				t1 = mem32[s_buf + 18]
				mem32[s_out + PageInfo.seq_no] = t1
				mem32[s_out + PageInfo.crc] = t0
				t1 = mem64[s_buf + 6]
				mem64[s_out + PageInfo.granule_pos] = t1
				mem32[s_out + PageInfo.header_len] = s_hdr
				t1 = s_page
				t1 -= s_hdr
				mem32[s_out + PageInfo.body_len] = t1
				mem32[s_out + PageInfo.page_len] = s_page
				t1 = 0
				mem32[s_out + PageInfo._pad2] = t1
			end
			r0 = 1
			goto .pp_done
			.pp_fail:
			r0 = 0
			.pp_done:
		end
		ret
	end

// verify_page(page: *const u8, page_len: usize) -> bool
verify_page:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 = 0
			invoke parse_page
		end
		ret
	end

// stream_init(st: *StreamState, src: *const u8, src_len: usize)
stream_init:
	do
		let st @ abi.arg0, src @ abi.arg1, src_len @ abi.arg2
		let z @ abi.t0

		if st ~= 0 then
			z = 0
			mem64[st + StreamState.src] = src
			mem64[st + StreamState.src_len] = src_len
			mem64[st + StreamState.page_pos] = z
			mem64[st + StreamState.body_pos] = z
			mem64[st + StreamState.page_end] = z
			mem64[st + StreamState.granule_pos] = z
			mem64[st + StreamState.serial] = z
			mem64[st + StreamState.header_type] = z
		end
		ret
	end

// next_packet(st: *StreamState, out_pkt: *u8, out_cap: usize, out_len: *usize) -> i32
// Returns: PKT_OK (1), PKT_EOF (0), PKT_ERR (-1)
next_packet:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_st @ abi.s0, s_dst @ abi.s1, s_cap @ abi.s2
		let s_written @ abi.s3, s_in_pkt @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pinfo: PageInfo, out_len_p: u64), align 16
			s_st = a0
			s_dst = a1
			s_cap = a2
			mem64[stack + frame.out_len_p] = a3
			s_written = 0
			s_in_pkt = 0
			r0 = PKT_ERR

			if s_st == 0 then
				goto .np_done
			end
			if a3 == 0 then
				goto .np_done
			end
			t0 = 0
			mem64[a3] = t0

			.np_loop:
			// Check if we need to load the next page
			t0 = mem8[s_st + StreamState.has_page]
			if t0 ~= 0 then
				t0 = mem8[s_st + StreamState.seg_idx]
				t1 = mem8[s_st + StreamState.num_segments]
				if t0 <u t1 then
					goto .np_have_seg
				end
			end

			// Advance to next page at st.page_end
			a1 = mem64[s_st + StreamState.page_end]
			a2 = mem64[s_st + StreamState.src_len]
			if a1 >=u a2 then
				if s_in_pkt ~= 0 then
					r0 = PKT_ERR
				else
					r0 = PKT_EOF
				end
				goto .np_done
			end

			a0 = mem64[s_st + StreamState.src]
			if a0 == 0 then
				r0 = PKT_ERR
				goto .np_done
			end
			a0 += a1
			a2 -= a1
			addr_stack @a2, frame.pinfo
			// Wait: recompute remaining len in a1
			a1 = mem64[s_st + StreamState.src_len]
			t0 = mem64[s_st + StreamState.page_end]
			a1 -= t0
			invoke parse_page
			if r0 == 0 then
				r0 = PKT_ERR
				goto .np_done
			end

			// Record page bounds
			t0 = mem64[s_st + StreamState.page_end]
			mem64[s_st + StreamState.page_pos] = t0
			t1 = mem32[stack + frame.pinfo + PageInfo.page_len]
			t1 += t0
			mem64[s_st + StreamState.page_end] = t1

			// Filter by logical bitstream serial (lock onto first stream seen)
			t0 = mem8[s_st + StreamState.has_serial]
			t1 = mem32[stack + frame.pinfo + PageInfo.serial]
			if t0 == 0 then
				mem32[s_st + StreamState.serial] = t1
				t0 = 1
				mem8[s_st + StreamState.has_serial] = t0
			else
				t0 = mem32[s_st + StreamState.serial]
				if t0:32 ~= t1:32 then
					t0 = 0
					mem8[s_st + StreamState.has_page] = t0
					goto .np_loop
				end
			end

			// Update stream page metadata
			t0 = mem64[s_st + StreamState.page_pos]
			t1 = mem32[stack + frame.pinfo + PageInfo.header_len]
			t0 += t1
			mem64[s_st + StreamState.body_pos] = t0

			t0 = mem64[stack + frame.pinfo + PageInfo.granule_pos]
			mem64[s_st + StreamState.granule_pos] = t0
			t0 = mem32[stack + frame.pinfo + PageInfo.seq_no]
			mem32[s_st + StreamState.seq_no] = t0
			t0 = mem8[stack + frame.pinfo + PageInfo.header_type]
			mem8[s_st + StreamState.header_type] = t0
			t1 = t0
			t1 &= FLAG_BOS
			if t1 ~= 0 then
				t1 = 1
				mem8[s_st + StreamState.bos_seen] = t1
			end
			t1 = t0
			t1 &= FLAG_EOS
			if t1 ~= 0 then
				t1 = 1
				mem8[s_st + StreamState.eos_seen] = t1
			end

			t0 = mem8[stack + frame.pinfo + PageInfo.num_segments]
			mem8[s_st + StreamState.num_segments] = t0
			t1 = 0
			mem8[s_st + StreamState.seg_idx] = t1
			t1 = 1
			mem8[s_st + StreamState.has_page] = t1
			if t0 == 0 then
				goto .np_loop
			end

			.np_have_seg:
			// Read lacing value for current segment
			t0 = mem64[s_st + StreamState.src]
			t1 = mem64[s_st + StreamState.page_pos]
			t0 += t1
			t0 += _OGG_HDR_MIN
			t1 = mem8[s_st + StreamState.seg_idx]
			a2 = mem8[t0 + t1]

			// Advance seg_idx
			t1 += 1
			mem8[s_st + StreamState.seg_idx] = t1

			// Check output capacity
			t0 = s_written
			t0 += a2
			if t0 >u s_cap then
				r0 = PKT_ERR
				goto .np_done
			end

			// Copy a2 bytes from src + body_pos to out_pkt + s_written
			a0 = mem64[s_st + StreamState.body_pos]
			if a2 ~= 0 then
				if s_dst == 0 then
					r0 = PKT_ERR
					goto .np_done
				end
				a1 = mem64[s_st + StreamState.src]
				a1 += a0
				a3 = s_dst
				a3 += s_written
				t0 = a2
				repeat
					t1 = mem8[a1]
					mem8[a3] = t1
					a1 += 1
					a3 += 1
					t0 -= 1
				until t0 == 0
			end

			a0 += a2
			mem64[s_st + StreamState.body_pos] = a0
			s_written += a2
			s_in_pkt = 1

			// Segment < 255 terminates the packet
			if a2 <u 255 then
				t0 = mem64[stack + frame.out_len_p]
				mem64[t0] = s_written
				r0 = PKT_OK
				goto .np_done
			end
			goto .np_loop

			.np_done:
		end
		ret
	end

// ============================================================================
// Internal ByteSource / ByteSink Helpers (Zero Dependency on stream.asm)
// ============================================================================

// _src_read_exact(src: *at.ByteSource, dst: *u8, len: usize) -> i32 (Status)
_src_read_exact:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let fn_p @ abi.t0, res @ abi.ret0
		let s_src @ abi.s0, s_dst @ abi.s1, s_rem @ abi.s2, s_fn @ abi.s3

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.OK
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		fn_p = mem64[a0 + at.ByteSource.read]
		if fn_p == 0 then
			res = at.Status.UNSUPPORTED
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_src = a0
			s_dst = a1
			s_rem = a2
			s_fn = fn_p

			while s_rem >u 0 do
				a0 = mem64[s_src + at.ByteSource.ctx]
				a1 = s_dst
				a2 = s_rem
				fn_p = s_fn
				invoke_ind @fn_p // advise:contract _cb_io_3
				if res <s 0 then
					goto .sre_done
				end
				if res == 0 then
					res = at.Status.EOF
					goto .sre_done
				end
				if res >u s_rem then
					res = s_rem
				end
				s_dst += res
				s_rem -= res
			end
			res = at.Status.OK
			.sre_done:
		end
		ret
	end

// _sink_write_all(sink: *at.ByteSink, data: *const u8, len: usize) -> i32 (Status)
_sink_write_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let fn_p @ abi.t0, res @ abi.ret0
		let s_sink @ abi.s0, s_data @ abi.s1, s_rem @ abi.s2, s_fn @ abi.s3

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.OK
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		fn_p = mem64[a0 + at.ByteSink.write]
		if fn_p == 0 then
			res = at.Status.UNSUPPORTED
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_sink = a0
			s_data = a1
			s_rem = a2
			s_fn = fn_p

			while s_rem >u 0 do
				a0 = mem64[s_sink + at.ByteSink.ctx]
				a1 = s_data
				a2 = s_rem
				fn_p = s_fn
				invoke_ind @fn_p // advise:contract _cb_io_3
				if res <s 0 then
					goto .swa_done
				end
				if res == 0 then
					res = at.Status.IO
					goto .swa_done
				end
				if res >u s_rem then
					res = s_rem
				end
				s_data += res
				s_rem -= res
			end
			res = at.Status.OK
			.swa_done:
		end
		ret
	end

// _src_seek_set(src: *at.ByteSource, off: i64) -> i64
_src_seek_set:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let fn_p @ abi.t0, res @ abi.ret0

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		fn_p = mem64[a0 + at.ByteSource.seek]
		if fn_p == 0 then
			res = at.Status.UNSUPPORTED
			ret
		end

		frame save abi.lr, align 16
			a0 = mem64[a0 + at.ByteSource.ctx]
			a2 = at.SeekWhence.SET
			invoke_ind @fn_p // advise:contract _cb_io_3
		end
		ret
	end

// _read_next_page(st: *SourceStream, out_pinfo: *PageInfo) -> i32 (Status)
_read_next_page:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_st @ abi.s0, s_pinfo @ abi.s1, s_buf @ abi.s2
		let s_got @ abi.s3, s_page_len @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_st = a0
			s_pinfo = a1
			s_buf = mem64[s_st + SourceStream.page_buf]
			s_got = 0

			// Read 27-byte fixed Ogg header, distinguishing clean EOF (0 bytes) from truncation
			t0 = mem64[s_st + SourceStream.src]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .rnp_done
			end
			t1 = mem64[t0 + at.ByteSource.read]
			if t1 == 0 then
				r0 = at.Status.UNSUPPORTED
				goto .rnp_done
			end

			while s_got <u _OGG_HDR_MIN do
				t0 = mem64[s_st + SourceStream.src]
				a0 = mem64[t0 + at.ByteSource.ctx]
				a1 = s_buf
				a1 += s_got
				a2 = _OGG_HDR_MIN
				a2 -= s_got
				t1 = mem64[t0 + at.ByteSource.read]
				invoke_ind @t1 // advise:contract _cb_io_3
				if r0 <s 0 then
					goto .rnp_done
				end
				if r0 == 0 then
					if s_got == 0 then
						r0 = at.Status.EOF
					else
						r0 = at.Status.CORRUPT
					end
					goto .rnp_done
				end
				t0 = _OGG_HDR_MIN
				t0 -= s_got
				if r0 >u t0 then
					r0 = t0
				end
				s_got += r0
			end

			// Validate "OggS" magic and version == 0
			t0 = mem32[s_buf]
			movi @t1, _OGG_MAGIC
			if t0:32 ~= t1:32 then
				r0 = at.Status.CORRUPT
				goto .rnp_done
			end
			t0 = mem8[s_buf + 4]
			if t0 ~= 0 then
				r0 = at.Status.CORRUPT
				goto .rnp_done
			end

			// Read segment table
			s_got = mem8[s_buf + 26]
			s_page_len = _OGG_HDR_MIN
			s_page_len += s_got
			t0 = mem64[s_st + SourceStream.page_cap]
			if s_page_len >u t0 then
				r0 = at.Status.BUFFER
				goto .rnp_done
			end
			if s_got ~= 0 then
				a0 = mem64[s_st + SourceStream.src]
				a1 = s_buf
				a1 += _OGG_HDR_MIN
				a2 = s_got
				invoke _src_read_exact
				if r0 ~= 0 then
					t0 = at.Status.EOF
					if r0 == t0 then
						r0 = at.Status.CORRUPT
					end
					goto .rnp_done
				end
			end

			// Sum segment table -> body_len
			a2 = 0
			a1 = 0
			while a1 <u s_got do
				t0 = _OGG_HDR_MIN
				t0 += a1
				t1 = mem8[s_buf + t0]
				a2 += t1
				a1 += 1
			end

			// Check total page_len <= page_cap and read body
			s_got = s_page_len
			s_page_len += a2
			t0 = mem64[s_st + SourceStream.page_cap]
			if s_page_len >u t0 then
				r0 = at.Status.BUFFER
				goto .rnp_done
			end
			if a2 ~= 0 then
				a0 = mem64[s_st + SourceStream.src]
				a1 = s_buf
				a1 += s_got
				// a2 already holds body_len
				invoke _src_read_exact
				if r0 ~= 0 then
					t0 = at.Status.EOF
					if r0 == t0 then
						r0 = at.Status.CORRUPT
					end
					goto .rnp_done
				end
			end

			// Verify CRC-32 and populate PageInfo
			a0 = s_buf
			a1 = s_page_len
			a2 = s_pinfo
			invoke parse_page
			if r0 == 0 then
				r0 = at.Status.CORRUPT
				goto .rnp_done
			end

			// Advance stream file offsets
			t0 = mem64[s_st + SourceStream.next_file_off]
			mem64[s_st + SourceStream.page_file_off] = t0
			t0 += s_page_len
			mem64[s_st + SourceStream.next_file_off] = t0
			r0 = at.Status.OK
			.rnp_done:
		end
		ret
	end

// ============================================================================
// Streaming ByteSource-Backed Ogg Reader
// ============================================================================

// source_init(st: *SourceStream, src: *at.ByteSource, page_buf: *u8, page_cap: usize) -> i32
source_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_st @ abi.s0, s_src @ abi.s1

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a3 <u _OGG_PAGE_MIN_CAP then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem64[a1 + at.ByteSource.read]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		// Zero SourceStream (96 bytes)
		t0 = 0
		mem64[a0 + 0] = t0
		mem64[a0 + 8] = t0
		mem64[a0 + 16] = t0
		mem64[a0 + 24] = t0
		mem64[a0 + 32] = t0
		mem64[a0 + 40] = t0
		mem64[a0 + 48] = t0
		mem64[a0 + 56] = t0
		mem64[a0 + 64] = t0
		mem64[a0 + 72] = t0
		mem64[a0 + 80] = t0
		mem64[a0 + 88] = t0

		mem64[a0 + SourceStream.src] = a1
		mem64[a0 + SourceStream.page_buf] = a2
		mem64[a0 + SourceStream.page_cap] = a3

		frame save abi.lr, abi.s0, abi.s1, align 16
			s_st = a0
			s_src = a1

			// Query initial tell offset if supported
			t1 = mem64[s_src + at.ByteSource.tell]
			if t1 ~= 0 then
				a0 = mem64[s_src + at.ByteSource.ctx]
				invoke_ind @t1 // advise:contract _cb_io_1
				if r0 >=s 0 then
					mem64[s_st + SourceStream.stream_start] = r0
					mem64[s_st + SourceStream.page_file_off] = r0
					mem64[s_st + SourceStream.next_file_off] = r0
				end
			end

			// Query total source size if supported
			t1 = mem64[s_src + at.ByteSource.size]
			if t1 ~= 0 then
				a0 = mem64[s_src + at.ByteSource.ctx]
				invoke_ind @t1 // advise:contract _cb_io_1
				if r0 >s 0 then
					mem64[s_st + SourceStream.stream_end] = r0
				end
			end

			r0 = at.Status.OK
		end
		ret
	end

// source_next_packet(st: *SourceStream, out_pkt: *u8, out_cap: usize, out_len: *usize) -> i32
// Returns: PKT_OK (1), PKT_EOF (0), PKT_ERR (-1)
source_next_packet:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_st @ abi.s0, s_dst @ abi.s1, s_cap @ abi.s2
		let s_written @ abi.s3, s_in_pkt @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pinfo: PageInfo, out_len_p: u64), align 16
			s_st = a0
			s_dst = a1
			s_cap = a2
			mem64[stack + frame.out_len_p] = a3
			s_written = 0
			s_in_pkt = 0
			r0 = PKT_ERR

			if s_st == 0 then
				goto .snp_done
			end
			if a3 == 0 then
				goto .snp_done
			end
			t0 = 0
			mem64[a3] = t0

			.snp_loop:
			// Check if current page still has unread segments
			t0 = mem8[s_st + SourceStream.has_page]
			if t0 ~= 0 then
				t0 = mem8[s_st + SourceStream.seg_idx]
				t1 = mem8[s_st + SourceStream.num_segments]
				if t0 <u t1 then
					goto .snp_have_seg
				end
			end

			// Read next page from ByteSource
			a0 = s_st
			addr_stack @a1, frame.pinfo
			invoke _read_next_page
			t0 = at.Status.EOF
			if r0 == t0 then
				if s_in_pkt ~= 0 then
					r0 = PKT_ERR
				else
					r0 = PKT_EOF
				end
				goto .snp_done
			end
			if r0 ~= 0 then
				r0 = PKT_ERR
				goto .snp_done
			end

			// Filter by logical bitstream serial (lock onto first stream seen)
			t0 = mem8[s_st + SourceStream.has_serial]
			t1 = mem32[stack + frame.pinfo + PageInfo.serial]
			if t0 == 0 then
				mem32[s_st + SourceStream.serial] = t1:32
				t0 = 1
				mem8[s_st + SourceStream.has_serial] = t0
			else
				t0 = mem32[s_st + SourceStream.serial]
				if t0:32 ~= t1:32 then
					t0 = 0
					mem8[s_st + SourceStream.has_page] = t0
					goto .snp_loop
				end
			end

			// Update SourceStream page metadata
			t0 = mem32[stack + frame.pinfo + PageInfo.header_len]
			mem32[s_st + SourceStream.body_pos] = t0:32
			t0 = mem32[stack + frame.pinfo + PageInfo.page_len]
			mem32[s_st + SourceStream.page_len] = t0:32
			t0 = mem64[stack + frame.pinfo + PageInfo.granule_pos]
			mem64[s_st + SourceStream.granule_pos] = t0
			t0 = mem32[stack + frame.pinfo + PageInfo.seq_no]
			mem32[s_st + SourceStream.seq_no] = t0:32
			t0 = mem8[stack + frame.pinfo + PageInfo.header_type]
			mem8[s_st + SourceStream.header_type] = t0
			t1 = t0
			t1 &= FLAG_BOS
			if t1 ~= 0 then
				t1 = 1
				mem8[s_st + SourceStream.bos_seen] = t1
			end
			t1 = t0
			t1 &= FLAG_EOS
			if t1 ~= 0 then
				t1 = 1
				mem8[s_st + SourceStream.eos_seen] = t1
			end

			t0 = mem8[stack + frame.pinfo + PageInfo.num_segments]
			mem8[s_st + SourceStream.num_segments] = t0
			t1 = 0
			mem8[s_st + SourceStream.seg_idx] = t1
			t1 = 1
			mem8[s_st + SourceStream.has_page] = t1
			if t0 == 0 then
				goto .snp_loop
			end

			.snp_have_seg:
			// Read lacing value for current segment
			t0 = mem64[s_st + SourceStream.page_buf]
			t0 += _OGG_HDR_MIN
			t1 = mem8[s_st + SourceStream.seg_idx]
			a2 = mem8[t0 + t1]

			// Advance seg_idx
			t1 += 1
			mem8[s_st + SourceStream.seg_idx] = t1

			// Check output capacity
			t0 = s_written
			t0 += a2
			if t0 >u s_cap then
				r0 = PKT_ERR
				goto .snp_done
			end

			// Copy a2 bytes from page_buf + body_pos to out_pkt + s_written
			a0 = mem32[s_st + SourceStream.body_pos]
			if a2 ~= 0 then
				if s_dst == 0 then
					r0 = PKT_ERR
					goto .snp_done
				end
				a1 = mem64[s_st + SourceStream.page_buf]
				a1 += a0
				a3 = s_dst
				a3 += s_written
				t0 = a2
				repeat
					t1 = mem8[a1]
					mem8[a3] = t1
					a1 += 1
					a3 += 1
					t0 -= 1
				until t0 == 0
			end

			a0 += a2
			mem32[s_st + SourceStream.body_pos] = a0:32
			s_written += a2
			s_in_pkt = 1

			// Segment < 255 terminates the packet
			if a2 <u 255 then
				t0 = mem64[stack + frame.out_len_p]
				mem64[t0] = s_written
				r0 = PKT_OK
				goto .snp_done
			end
			goto .snp_loop

			.snp_done:
		end
		ret
	end

// _find_page_from(st: *SourceStream, start_off: u64, scan_limit: u64, out_pinfo: *PageInfo) -> i64
// Scans [start_off, scan_limit) for the first valid Ogg page matching st.serial with granule_pos >= 0.
// Returns page file offset (>= 0) on success, or -1 if none found.
_find_page_from:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_st @ abi.s0, s_cur @ abi.s1, s_lim @ abi.s2, s_pinfo @ abi.s3, s_chunk @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64), align 16
			s_st = a0
			s_cur = a1
			s_lim = a2
			s_pinfo = a3

			.fpf_outer:
			if s_cur >=u s_lim then
				r0 = -1
				goto .fpf_done
			end
			t0 = mem64[s_st + SourceStream.stream_end]
			t1 = s_cur
			t1 += _OGG_HDR_MIN
			if t1 >u t0 then
				r0 = -1
				goto .fpf_done
			end

			// Compute chunk_len = min(stream_end - s_cur, page_cap, (s_lim - s_cur) + 4)
			s_chunk = t0
			s_chunk -= s_cur
			t1 = mem64[s_st + SourceStream.page_cap]
			if s_chunk >u t1 then
				s_chunk = t1
			end
			t1 = s_lim
			t1 -= s_cur
			t1 += 4
			if t1 >=u 4 then
				if s_chunk >u t1 then
					s_chunk = t1
				end
			end

			// Seek to s_cur and read chunk into page_buf
			a0 = mem64[s_st + SourceStream.src]
			a1 = s_cur
			invoke _src_seek_set
			if r0 <s 0 then
				r0 = -1
				goto .fpf_done
			end

			a0 = mem64[s_st + SourceStream.src]
			a1 = mem64[s_st + SourceStream.page_buf]
			a2 = s_chunk
			invoke _src_read_exact
			if r0 ~= 0 then
				r0 = -1
				goto .fpf_done
			end

			// Scan chunk for "OggS" capture pattern
			t0 = 0
			mem64[stack + frame.idx] = t0
			.fpf_scan:
			a0 = mem64[stack + frame.idx]
			t0 = a0
			t0 += 4
			if t0 >u s_chunk then
				goto .fpf_next_chunk
			end
			t0 = s_cur
			t0 += a0
			if t0 >=u s_lim then
				goto .fpf_next_chunk
			end

			a1 = mem64[s_st + SourceStream.page_buf]
			t0 = mem32[a1 + a0]
			movi @t1, _OGG_MAGIC
			if t0:32 == t1:32 then
				// Candidate page at cand_off = s_cur + idx
				s_cur += a0
				a0 = mem64[s_st + SourceStream.src]
				a1 = s_cur
				invoke _src_seek_set
				if r0 <s 0 then
					r0 = -1
					goto .fpf_done
				end
				mem64[s_st + SourceStream.next_file_off] = s_cur
				a0 = s_st
				a1 = s_pinfo
				invoke _read_next_page
				if r0 == 0 then
					// Check serial match (if locked)
					t0 = mem8[s_st + SourceStream.has_serial]
					if t0 ~= 0 then
						t0 = mem32[s_st + SourceStream.serial]
						t1 = mem32[s_pinfo + PageInfo.serial]
						if t0:32 ~= t1:32 then
							s_cur = mem64[s_st + SourceStream.next_file_off]
							goto .fpf_outer
						end
					end
					// Check granule_pos >= 0
					t0 = mem64[s_pinfo + PageInfo.granule_pos]
					if t0 >=s 0 then
						r0 = s_cur
						goto .fpf_done
					end
					// Continuation page (granule_pos == -1): advance past it
					s_cur = mem64[s_st + SourceStream.next_file_off]
					goto .fpf_outer
				end
				// False positive capture pattern: resume scan at cand_off + 1
				s_cur += 1
				goto .fpf_outer
			end

			a0 += 1
			mem64[stack + frame.idx] = a0
			goto .fpf_scan

			.fpf_next_chunk:
			if s_chunk <=u 3 then
				r0 = -1
				goto .fpf_done
			end
			t0 = s_chunk
			t0 -= 3
			s_cur += t0
			goto .fpf_outer

			.fpf_done:
		end
		ret
	end

// source_seek_granule(st: *SourceStream, target_granule: i64) -> i32 (Status)
source_seek_granule:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_st @ abi.s0, s_target @ abi.s1, s_lo @ abi.s2, s_hi @ abi.s3, s_best @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem64[a0 + SourceStream.src]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t1 = mem64[t0 + at.ByteSource.seek]
		if t1 == 0 then
			r0 = at.Status.UNSUPPORTED
			ret
		end
		t0 = mem64[a0 + SourceStream.stream_end]
		t1 = mem64[a0 + SourceStream.stream_start]
		if t0 == 0 then
			r0 = at.Status.UNSUPPORTED
			ret
		end
		if t0 <=u t1 then
			r0 = at.Status.UNSUPPORTED
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pinfo: PageInfo, mid: u64), align 16
			s_st = a0
			s_target = a1
			s_best = mem64[s_st + SourceStream.stream_start]

			// Fast path: target_granule <= 0 seeks directly to stream_start
			if s_target <=s 0 then
				goto .ssg_finish
			end

			// If serial not yet locked, inspect first page at stream_start
			t0 = mem8[s_st + SourceStream.has_serial]
			if t0 == 0 then
				a0 = mem64[s_st + SourceStream.src]
				a1 = s_best
				invoke _src_seek_set
				if r0 <s 0 then
					r0 = at.Status.SEEK
					goto .ssg_done
				end
				mem64[s_st + SourceStream.next_file_off] = s_best
				a0 = s_st
				addr_stack @a1, frame.pinfo
				invoke _read_next_page
				if r0 == 0 then
					t1 = mem32[stack + frame.pinfo + PageInfo.serial]
					mem32[s_st + SourceStream.serial] = t1:32
					t0 = 1
					mem8[s_st + SourceStream.has_serial] = t0
				end
			end

			// RFC 3533 granule-position bisection over [stream_start, stream_end)
			s_lo = s_best
			s_hi = mem64[s_st + SourceStream.stream_end]

			while s_lo <u s_hi do
				t0 = s_hi
				t0 -= s_lo
				t0 >>= 1
				t0 += s_lo
				mem64[stack + frame.mid] = t0

				a0 = s_st
				a1 = t0
				a2 = s_hi
				addr_stack @a3, frame.pinfo
				invoke _find_page_from

				if r0 <s 0 then
					s_hi = mem64[stack + frame.mid]
				else
					t1 = mem64[stack + frame.pinfo + PageInfo.granule_pos]
					if t1 <=s s_target then
						s_best = r0
						t0 = mem32[stack + frame.pinfo + PageInfo.page_len]
						s_lo = r0
						s_lo += t0
					else
						s_hi = mem64[stack + frame.mid]
					end
				end
			end

			.ssg_finish:
			a0 = mem64[s_st + SourceStream.src]
			a1 = s_best
			invoke _src_seek_set
			if r0 <s 0 then
				r0 = at.Status.SEEK
				goto .ssg_done
			end

			// Position stream cleanly at s_best
			t0 = 0
			mem8[s_st + SourceStream.has_page] = t0
			mem8[s_st + SourceStream.eos_seen] = t0
			mem8[s_st + SourceStream.seg_idx] = t0
			mem8[s_st + SourceStream.num_segments] = t0
			mem64[s_st + SourceStream.page_file_off] = s_best
			mem64[s_st + SourceStream.next_file_off] = s_best
			r0 = at.Status.OK

			.ssg_done:
		end
		ret
	end

// ============================================================================
// RFC 3533 Ogg Page Muxer / Writer
// ============================================================================

// _mux_emit_page(mx: *OggMuxer, header_type: u8, granule_pos: i64) -> i32 (Status)
// Staging layout in mx.page_buf:
//   [0..26]             27-byte Ogg page header
//   [27..27+seg_count)  segment lacing table
//   [282..282+body_len) page body bytes
_mux_emit_page:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_mx @ abi.s0, s_buf @ abi.s1, s_hdr_len @ abi.s2, s_body_len @ abi.s3

		t0 = mem32[a0 + OggMuxer.seg_count]
		if t0:32 == 0 then
			r0 = at.Status.OK
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_mx = a0
			s_buf = mem64[s_mx + OggMuxer.page_buf]
			s_hdr_len = mem32[s_mx + OggMuxer.seg_count]
			s_body_len = mem32[s_mx + OggMuxer.body_len]

			// Fill 27-byte RFC 3533 page header (CRC field zeroed for calculation)
			movi @t0, _OGG_MAGIC
			mem32[s_buf + 0] = t0:32
			t0 = 0
			mem8[s_buf + 4] = t0
			mem8[s_buf + 5] = a1
			mem64[s_buf + 6] = a2
			t0 = mem32[s_mx + OggMuxer.serial]
			mem32[s_buf + 14] = t0:32
			t0 = mem32[s_mx + OggMuxer.seq_no]
			mem32[s_buf + 18] = t0:32
			t0 = 0
			mem32[s_buf + 22] = t0:32
			mem8[s_buf + 26] = s_hdr_len

			s_hdr_len += _OGG_HDR_MIN

			// Compute CRC-32 across header+segments and body
			a0 = 0
			a1 = s_buf
			a2 = s_hdr_len
			invoke _crc32_update

			if s_body_len ~= 0 then
				a0 := r0
				a1 = s_buf
				a1 += _OGG_PAGE_MIN_CAP
				a2 = s_body_len
				invoke _crc32_update
			end

			mem32[s_buf + 22] = r0:32

			// Write header + segment table to sink
			a0 = mem64[s_mx + OggMuxer.sink]
			a1 = s_buf
			a2 = s_hdr_len
			invoke _sink_write_all
			if r0 ~= 0 then
				goto .mep_done
			end

			// Write body bytes to sink
			if s_body_len ~= 0 then
				a0 = mem64[s_mx + OggMuxer.sink]
				a1 = s_buf
				a1 += _OGG_PAGE_MIN_CAP
				a2 = s_body_len
				invoke _sink_write_all
				if r0 ~= 0 then
					goto .mep_done
				end
			end

			// Advance seq_no and clear staging counters
			t0 = mem32[s_mx + OggMuxer.seq_no]
			t0 += 1
			mem32[s_mx + OggMuxer.seq_no] = t0:32
			t0 = 0
			mem32[s_mx + OggMuxer.seg_count] = t0:32
			mem32[s_mx + OggMuxer.body_len] = t0:32
			r0 = at.Status.OK

			.mep_done:
		end
		ret
	end

// mux_init(mx: *OggMuxer, sink: *at.ByteSink, page_buf: *u8, page_cap: usize) -> i32
mux_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a3 <u _OGG_PAGE_MIN_CAP then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem64[a1 + at.ByteSink.write]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		mem64[a0 + OggMuxer.sink] = a1
		mem64[a0 + OggMuxer.page_buf] = a2
		mem64[a0 + OggMuxer.page_cap] = a3
		t0 = 1
		mem32[a0 + OggMuxer.serial] = t0:32
		t0 = 0
		mem32[a0 + OggMuxer.seq_no] = t0:32
		mem32[a0 + OggMuxer.seg_count] = t0:32
		mem32[a0 + OggMuxer.body_len] = t0:32
		mem64[a0 + OggMuxer.last_granule] = t0

		r0 = at.Status.OK
		ret
	end

// mux_set_serial(mx: *OggMuxer, serial: u32)
mux_set_serial:
	do
		let mx @ abi.arg0, serial @ abi.arg1

		if mx ~= 0 then
			mem32[mx + OggMuxer.serial] = serial:32
		end
		ret
	end

// mux_write_packet(mx: *OggMuxer, pkt_desc: *const OggPacketDesc) -> i32
mux_write_packet:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_mx @ abi.s0, s_data @ abi.s1, s_rem @ abi.s2, s_max_body @ abi.s3, s_desc @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem64[a1 + OggPacketDesc.len]
		if t0 ~= 0 then
			t1 = mem64[a1 + OggPacketDesc.data]
			if t1 == 0 then
				r0 = at.Status.INVALID
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr_type: u64, has_comp: u64, started: u64, is_final: u64), align 16
			s_mx = a0
			s_desc = a1
			s_data = mem64[s_desc + OggPacketDesc.data]
			s_rem = mem64[s_desc + OggPacketDesc.len]
			s_max_body = mem64[s_mx + OggMuxer.page_cap]
			s_max_body -= _OGG_PAGE_MIN_CAP

			// If FLAG_BOS is set and previous segments are buffered, flush them first
			t0 = mem32[s_desc + OggPacketDesc.flags]
			t1 = t0
			t1 &= FLAG_BOS
			if t1 ~= 0 then
				t0 = mem32[s_mx + OggMuxer.seg_count]
				if t0:32 ~= 0 then
					a0 = s_mx
					a1 = 0
					a2 = mem64[s_mx + OggMuxer.last_granule]
					invoke _mux_emit_page
					if r0 ~= 0 then
						goto .mwp_done
					end
				end
				t0 = FLAG_BOS
			else
				t0 = 0
			end
			mem64[stack + frame.hdr_type] = t0

			t0 = mem32[s_mx + OggMuxer.seg_count]
			if t0:32 ~= 0 then
				t1 = 1
			else
				t1 = 0
			end
			mem64[stack + frame.has_comp] = t1
			t0 = 0
			mem64[stack + frame.started] = t0

			.mwp_seg_loop:
			// Next segment: 255 bytes if rem >= 255 (not final), else rem bytes (final)
			if s_rem >=u 255 then
				a3 = 255
				t0 = 0
			else
				a3 = s_rem
				t0 = 1
			end
			mem64[stack + frame.is_final] = t0

			if a3 >u s_max_body then
				r0 = at.Status.BUFFER
				goto .mwp_done
			end

			// Check if current page has room for this segment
			t0 = mem32[s_mx + OggMuxer.seg_count]
			t1 = mem32[s_mx + OggMuxer.body_len]
			t1 += a3
			if t0 >=u _OGG_MAX_SEGMENTS then
				goto .mwp_flush_mid
			end
			if t1 >u s_max_body then
				.mwp_flush_mid:
				// Determine granule_pos for flushed page:
				// last_granule if a prior packet completed on this page, else -1
				t0 = mem64[stack + frame.has_comp]
				if t0 ~= 0 then
					a2 = mem64[s_mx + OggMuxer.last_granule]
				else
					a2 = -1
				end
				a0 = s_mx
				a1 = mem64[stack + frame.hdr_type]
				invoke _mux_emit_page
				if r0 ~= 0 then
					goto .mwp_done
				end
				t0 = 0
				mem64[stack + frame.has_comp] = t0
				t1 = mem64[stack + frame.started]
				if t1 ~= 0 then
					t0 = FLAG_CONTINUED
				end
				mem64[stack + frame.hdr_type] = t0

				// Re-derive segment length in a3
				if s_rem >=u 255 then
					a3 = 255
				else
					a3 = s_rem
				end
			end

			// Append segment lacing byte & body bytes into staging buffer
			t0 = mem32[s_mx + OggMuxer.seg_count]
			a0 = mem64[s_mx + OggMuxer.page_buf]
			t1 = a0
			t1 += _OGG_HDR_MIN
			mem8[t1 + t0] = a3
			t0 += 1
			mem32[s_mx + OggMuxer.seg_count] = t0:32

			t0 = mem32[s_mx + OggMuxer.body_len]
			if a3 ~= 0 then
				a1 = a0
				a1 += _OGG_PAGE_MIN_CAP
				a1 += t0
				a2 = a3
				repeat
					t1 = mem8[s_data]
					mem8[a1] = t1
					s_data += 1
					a1 += 1
					a2 -= 1
				until a2 == 0
				t0 += a3
				mem32[s_mx + OggMuxer.body_len] = t0:32
				s_rem -= a3
			end

			t0 = 1
			mem64[stack + frame.started] = t0

			t0 = mem64[stack + frame.is_final]
			if t0 == 0 then
				goto .mwp_seg_loop
			end

			// Final segment added: record granule_pos and flush if BOS/EOS/CONTINUED/FLUSH
			t0 = mem64[s_desc + OggPacketDesc.granule_pos]
			mem64[s_mx + OggMuxer.last_granule] = t0
			t1 = mem32[s_desc + OggPacketDesc.flags]
			a1 = mem64[stack + frame.hdr_type]
			a2 = t1
			a2 &= FLAG_EOS
			a1 |= a2

			t1 &= FLAG_FLUSH
			t1 |= a1
			if t1 ~= 0 then
				a0 = s_mx
				// a1 holds final header_type
				a2 = t0
				invoke _mux_emit_page
				goto .mwp_done
			end

			r0 = at.Status.OK
			.mwp_done:
		end
		ret
	end

// mux_flush(mx: *OggMuxer) -> i32
mux_flush:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, align 16
			a1 = 0
			a2 = mem64[a0 + OggMuxer.last_granule]
			invoke _mux_emit_page
		end
		ret
	end
end

// ============================================================================
// Typed Callback Contracts for ByteSource / ByteSink Vtable Dispatch
// ============================================================================

contract _cb_io_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _cb_io_3
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end
