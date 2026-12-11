// std/audio/ogg.asm — Layer 1: Freestanding RFC 3533 Ogg Page Scanner & Packet Reassembler
// Dependencies: none (zero OS imports, zero syscalls, 0 bytes on import, --no-simd, pin-safe)
// Regions: rodata, text

module_version 1, 0, 0

// ============================================================================
// Constants
// ============================================================================

FLAG_CONTINUED = 0x01
FLAG_BOS       = 0x02
FLAG_EOS       = 0x04

PKT_OK  = 1
PKT_EOF = 0
PKT_ERR = -1

_OGG_MAGIC   = 0x5367674F
_OGG_HDR_MIN = 27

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
	stack_max 96
	stack_net 0
end

// hydro: function parse_page(buf: *const u8, len: usize, out_page: *PageInfo): bool
contract parse_page
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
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
	stack_max 192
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
end
