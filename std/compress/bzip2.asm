// std/compress/bzip2.asm — Layer 1: Freestanding BZIP2 Encoder & Decoder
// Dependencies: std/enc/bitstream.asm ONLY (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`), caller-owned scratch buffer.
// Regions: rodata, text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

// Error codes (negative isize)
ERR_INVALID  = -1
ERR_OVERFLOW = -2
ERR_SCRATCH  = -3

// Scratch buffer sizing: block_size_100k * 500_000 + 65_536
SCRATCH_BASE_BYTES     = 65536
SCRATCH_PER_100K_BYTES = 500000
DECODE_SCRATCH_BYTES   = 565536     // Level 1 minimum (1 * 500_000 + 65_536)
ENCODE_SCRATCH_BYTES   = 565536     // Level 1 minimum (1 * 500_000 + 65_536)
MAX_SCRATCH_BYTES      = 4565536    // Level 9 maximum (9 * 500_000 + 65_536)

_MAX_SELECTORS = 18002
_MAX_CODE_LEN  = 20
_QSTACK_CAP    = 4096

// ============================================================================
// Internal Scratch Header Layouts (both < 65536 bytes)
// ============================================================================

struct _DecScratch, layout=c
	br:           u8[40]        // +0     bs.BitReader
	dst_ptr:      u64           // +40
	dst_pos:      u64           // +48
	dst_cap:      u64           // +56
	max_block:    u32           // +64
	combined_crc: u32           // +68
	block_crc:    u32           // +72
	orig_ptr:     u32           // +76
	n_in_use:     u32           // +80
	alpha_size:   u32           // +84
	n_groups:     u32           // +88
	n_selectors:  u32           // +92
	nblock:       u32           // +96
	group_no:     u32           // +100
	group_pos:    u32           // +104
	curr_group:   u32           // +108
	seq_to_unseq: u8[256]       // +112
	mtf:          u8[256]       // +368
	cftab:        u32[257]      // +624
	min_len:      u32[6]        // +1652
	max_len:      u32[6]        // +1676
	limit:        u32[132]      // +1700  6 * 22
	base:         u32[132]      // +2228  6 * 22
	perm:         u16[1548]     // +2756  6 * 258
	code_len:     u8[260]       // +5852
	selector:     u8[18004]     // +6112
end

assert _DecScratch.SIZE <= SCRATCH_BASE_BYTES

struct _EncScratch, layout=c
	bw:           u8[40]        // +0     bs.BitWriter
	src_ptr:      u64           // +40
	src_pos:      u64           // +48
	src_len:      u64           // +56
	max_block:    u32           // +64
	combined_crc: u32           // +68
	block_crc:    u32           // +72
	orig_ptr:     u32           // +76
	nblock:       u32           // +80
	n_in_use:     u32           // +84
	alpha_size:   u32           // +88
	n_mtf:        u32           // +92
	block_period: u32           // +96
	_pad0:        u32           // +100
	in_use:       u8[256]       // +104
	unseq_to_seq: u8[256]       // +360
	mtf:          u8[256]       // +616
	cftab:        u32[257]      // +872
	freq:         u32[258]      // +1900
	huff_len:     u8[260]       // +2932
	huff_code:    u32[258]      // +3192
	heap:         u32[264]      // +4224
	weight:       u32[520]      // +5280
	parent:       i32[520]      // +7360
	qstack:       u32[12288]    // +9440  4096 * 3 (lo, hi, depth)
end

assert _EncScratch.SIZE <= SCRATCH_BASE_BYTES

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function scratch_size(block_size_100k: u32): usize
contract scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function crc32_update(crc: u32, src: *const u8, len: usize): u32
contract crc32_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8, scratch_len: usize): isize
contract decompress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function decompress_raw_block1(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8, scratch_len: usize): isize
contract decompress_raw_block1
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function compress_level(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8, block_size_100k: u32): isize
contract compress_level
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8, scratch_len: usize): isize
contract compress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _dec_build_huff
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _dec_next_sym
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _dec_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _dec_stream
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _enc_bwt_sort
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _enc_make_code_lens
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _enc_write_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// ============================================================================
// Read-Only Data: BZIP2 MSB-first CRC-32 Table (0x04C11DB7)
// ============================================================================

region rodata, align=16
_crc32_table:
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
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

scratch_size:
	do
		let lvl @ abi.arg0, res @ abi.ret0, mult @ abi.t0
		lvl <<= 32
		lvl >>= 32
		if lvl <u 1 then
			res = 0
			ret
		end
		if lvl >u 9 then
			res = 0
			ret
		end
		res := lvl
		movi @mult, SCRATCH_PER_100K_BYTES
		res *= mult
		movi @mult, SCRATCH_BASE_BYTES
		res += mult
		ret
	end

crc32_update:
	do
		let in_crc @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let tbl @ abi.arg3, idx @ abi.t0, entry @ abi.t1
		let crc @ abi.ret0

		crc:32 := in_crc:32
		if src == 0 then
			ret
		end
		if len == 0 then
			ret
		end
		crc:32 = ~crc:32
		addr.near @tbl, _crc32_table
		repeat
			idx:32 = crc:32
			idx:32 >>= 24
			entry = mem8[src]
			idx:32 ~= entry:32
			idx:32 &= 0xff
			crc:32 <<= 8
			entry = mem32[tbl + idx * 4]
			crc:32 ~= entry:32
			src += 1
			len -= 1
		until len == 0
		crc:32 = ~crc:32
		ret
	end

// ============================================================================
// Decoder Internals
// ============================================================================

// _dec_build_huff(st: *_DecScratch, group_idx: u32) -> bool
_dec_build_huff:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_st @ abi.s0, s_grp @ abi.s1, s_alpha @ abi.s2, s_min @ abi.s3, s_max @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_st = a0
			s_grp = a1
			s_alpha = mem32[s_st + _DecScratch.alpha_size]

			// Find min_len and max_len across code_len[0..alpha_size-1]
			s_min = 21
			s_max = 0
			a2 = 0
			movi @a3, _DecScratch.code_len
			a3 += s_st
			while a2 <u s_alpha do
				t0 = mem8[a3 + a2]
				if t0 <u 1 then
					goto .dbh_err
				end
				if t0 >u _MAX_CODE_LEN then
					goto .dbh_err
				end
				if t0 <u s_min then
					s_min = t0
				end
				if t0 >u s_max then
					s_max = t0
				end
				a2 += 1
			end

			a3 = s_st
			a3 += _DecScratch.min_len
			mem32[a3 + s_grp * 4] = s_min:32
			a3 = s_st
			a3 += _DecScratch.max_len
			mem32[a3 + s_grp * 4] = s_max:32

			// Build perm[group * 258 + pp]
			a4 = s_grp
			t0 = 258
			a4 *= t0
			a4 <<= 1
			a4 += s_st
			a4 += _DecScratch.perm
			movi @a3, _DecScratch.code_len
			a3 += s_st
			t1 = 0                      // pp = 0
			a0 = s_min                  // len = min_len..max_len
			while a0 <=u s_max do
				a1 = 0                  // sym = 0..alpha_size-1
				while a1 <u s_alpha do
					t0 = mem8[a3 + a1]
					if t0 == a0 then
						mem16[a4 + t1 * 2] = a1:32
						t1 += 1
					end
					a1 += 1
				end
				a0 += 1
			end

			// Compute base_ptr and limit_ptr for this group (22 u32 entries each)
			a4 = s_grp
			t0 = 22
			a4 *= t0
			a4 <<= 2
			a2 = s_st
			a2 += _DecScratch.base
			a2 += a4                    // a2 = &base[grp * 22]
			a3 = s_st
			a3 += _DecScratch.limit
			a3 += a4                    // a3 = &limit[grp * 22]

			// Zero base[0..21] and limit[0..21]
			a0 = 0
			t0 = 0
			while a0 <u 22 do
				mem32[a2 + a0 * 4] = t0:32
				mem32[a3 + a0 * 4] = t0:32
				a0 += 1
			end

			// Count code lengths into base[len + 1]
			a0 = 0
			movi @a4, _DecScratch.code_len
			a4 += s_st
			while a0 <u s_alpha do
				t0 = mem8[a4 + a0]
				t0 += 1
				t1 = mem32[a2 + t0 * 4]
				t1 += 1
				mem32[a2 + t0 * 4] = t1:32
				a0 += 1
			end

			// Prefix sums in base[1..21]
			a0 = 1
			while a0 <u 22 do
				a1 = a0
				a1 -= 1
				t0 = mem32[a2 + a0 * 4]
				t1 = mem32[a2 + a1 * 4]
				t0 += t1
				mem32[a2 + a0 * 4] = t0:32
				a0 += 1
			end

			// Compute limit[min_len..max_len]
			a4 = 0                      // vec = 0
			a0 = s_min
			while a0 <=u s_max do
				a1 = a0
				a1 += 1
				t0 = mem32[a2 + a1 * 4]
				t1 = mem32[a2 + a0 * 4]
				t0 -= t1
				a4 += t0
				t0 = a4
				t0 -= 1
				mem32[a3 + a0 * 4] = t0:32
				a4 <<= 1
				a0 += 1
			end

			// Adjust base[min_len + 1 .. max_len]
			a0 = s_min
			a0 += 1
			while a0 <=u s_max do
				a1 = a0
				a1 -= 1
				t0 = mem32[a3 + a1 * 4]
				t0 += 1
				t0 <<= 1
				t1 = mem32[a2 + a0 * 4]
				t0 -= t1
				mem32[a2 + a0 * 4] = t0:32
				a0 += 1
			end

			res = 1
			goto .dbh_done

			.dbh_err:
			res = 0
			.dbh_done:
		end
		ret
	end

// _dec_next_sym(st: *_DecScratch) -> (sym: u32, ok: bool)
_dec_next_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_st @ abi.s0, s_grp @ abi.s1, s_zn @ abi.s2, s_zvec @ abi.s3, s_maxl @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_st = a0

			// Advance selector every 50 symbols
			t0 = mem32[s_st + _DecScratch.group_pos]
			if t0 == 0 then
				t1 = mem32[s_st + _DecScratch.group_no]
				a1 = mem32[s_st + _DecScratch.n_selectors]
				if t1 >=u a1 then
					goto .dns_err
				end
				movi @a2, _DecScratch.selector
				a2 += s_st
				s_grp = mem8[a2 + t1]
				t1 += 1
				mem32[s_st + _DecScratch.group_no] = t1:32
				mem32[s_st + _DecScratch.curr_group] = s_grp:32
				t0 = 50
			else
				s_grp = mem32[s_st + _DecScratch.curr_group]
			end
			t0 -= 1
			mem32[s_st + _DecScratch.group_pos] = t0:32

			// Read initial min_len bits
			a2 = s_st
			a2 += _DecScratch.min_len
			s_zn = mem32[a2 + s_grp * 4]
			a2 = s_st
			a2 += _DecScratch.max_len
			s_maxl = mem32[a2 + s_grp * 4]

			a0 = s_st
			a1 = s_zn
			invoke bs.read_msb
			if r1 == 0 then
				goto .dns_err
			end
			s_zvec = r0

			.dns_loop:
			// Compare s_zvec against limit[s_grp * 22 + s_zn]
			a2 = s_grp
			t0 = 22
			a2 *= t0
			a2 += s_zn
			a1 = s_st
			a1 += _DecScratch.limit
			t0 = mem32[a1 + a2 * 4]
			if s_zvec <=u t0 then
				// Match! Compute perm index = s_zvec - base[s_grp * 22 + s_zn]
				a1 = s_st
				a1 += _DecScratch.base
				t1 = mem32[a1 + a2 * 4]
				t0 = s_zvec
				t0 -= t1
				t1 = mem32[s_st + _DecScratch.alpha_size]
				if t0 >=u t1 then
					goto .dns_err
				end
				a2 = s_grp
				t1 = 258
				a2 *= t1
				a2 += t0
				a1 = s_st
				a1 += _DecScratch.perm
				r0 = mem16[a1 + a2 * 2]
				r1 = 1
				goto .dns_done
			end

			s_zn += 1
			if s_zn >u s_maxl then
				goto .dns_err
			end
			a0 = s_st
			a1 = 1
			invoke bs.read_msb
			if r1 == 0 then
				goto .dns_err
			end
			s_zvec <<= 1
			s_zvec |= r0
			goto .dns_loop

			.dns_err:
			r0 = 0
			r1 = 0
			.dns_done:
		end
		ret
	end

// _dec_block(st: *_DecScratch) -> isize (0 on ok, negative ERR_* on failure)
_dec_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_st @ abi.s0, s_v0 @ abi.s1, s_v1 @ abi.s2, s_v2 @ abi.s3, s_v3 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp0: u64, tmp1: u64, tmp2: u64, pos_mtf: u8[8]), align 16
			s_st = a0

			// 1. Read 32-bit block_crc
			a0 = s_st
			a1 = 32
			invoke bs.read_msb
			if r1 == 0 then
				goto .dbk_invalid
			end
			mem32[s_st + _DecScratch.block_crc] = r0:32

			// 2. Read 1-bit randomized flag (must be 0)
			a0 = s_st
			a1 = 1
			invoke bs.read_msb
			if r1 == 0 then
				goto .dbk_invalid
			end
			if r0 ~= 0 then
				goto .dbk_invalid
			end

			// 3. Read 24-bit orig_ptr
			a0 = s_st
			a1 = 24
			invoke bs.read_msb
			if r1 == 0 then
				goto .dbk_invalid
			end
			mem32[s_st + _DecScratch.orig_ptr] = r0:32

			// 4. Read 16x16 inUse symbol bitmap
			a0 = s_st
			a1 = 16
			invoke bs.read_msb
			if r1 == 0 then
				goto .dbk_invalid
			end
			s_v0 = r0                   // in_use_16
			s_v1 = 0                    // i = 0..15
			s_v2 = 0                    // n_in_use = 0
			while s_v1 <u 16 do
				t0 = s_v0
				t0 &= 0x8000
				s_v0 <<= 1
				if t0 ~= 0 then
					a0 = s_st
					a1 = 16
					invoke bs.read_msb
					if r1 == 0 then
						goto .dbk_invalid
					end
					s_v3 = r0
					a2 = 0              // j = 0..15
					while a2 <u 16 do
						t0 = s_v3
						t0 &= 0x8000
						s_v3 <<= 1
						if t0 ~= 0 then
							t1 = s_v1
							t1 <<= 4
							t1 |= a2
							a3 = s_st
							a3 += _DecScratch.seq_to_unseq
							mem8[a3 + s_v2] = t1:32
							s_v2 += 1
						end
						a2 += 1
					end
				end
				s_v1 += 1
			end

			if s_v2 == 0 then
				goto .dbk_invalid
			end
			mem32[s_st + _DecScratch.n_in_use] = s_v2:32
			t0 = s_v2
			t0 += 2
			mem32[s_st + _DecScratch.alpha_size] = t0:32

			// 5. Read n_groups (3 bits, 2..6) and n_selectors (15 bits, 1..18002)
			a0 = s_st
			a1 = 3
			invoke bs.read_msb
			if r1 == 0 then
				goto .dbk_invalid
			end
			if r0 <u 2 then
				goto .dbk_invalid
			end
			if r0 >u 6 then
				goto .dbk_invalid
			end
			mem32[s_st + _DecScratch.n_groups] = r0:32
			s_v3 = r0                   // n_groups

			a0 = s_st
			a1 = 15
			invoke bs.read_msb
			if r1 == 0 then
				goto .dbk_invalid
			end
			if r0 == 0 then
				goto .dbk_invalid
			end
			movi @t0, _MAX_SELECTORS
			if r0 >u t0 then
				goto .dbk_invalid
			end
			mem32[s_st + _DecScratch.n_selectors] = r0:32
			s_v0 = r0                   // n_selectors

			// Read selector MTF unary codes into selector[0..n_selectors-1]
			s_v1 = 0
			while s_v1 <u s_v0 do
				s_v2 = 0                // unary count j
				.dbk_sel_bit:
				a0 = s_st
				a1 = 1
				invoke bs.read_msb
				if r1 == 0 then
					goto .dbk_invalid
				end
				if r0 ~= 0 then
					s_v2 += 1
					if s_v2 >=u s_v3 then
						goto .dbk_invalid
					end
					goto .dbk_sel_bit
				end
				movi @a2, _DecScratch.selector
				a2 += s_st
				mem8[a2 + s_v1] = s_v2:32
				s_v1 += 1
			end

			// Undo MTF on selectors
			addr_stack @a3, frame.pos_mtf
			a2 = 0
			while a2 <u s_v3 do
				mem8[a3 + a2] = a2:32
				a2 += 1
			end
			s_v1 = 0
			movi @a4, _DecScratch.selector
			a4 += s_st
			while s_v1 <u s_v0 do
				a2 = mem8[a4 + s_v1]
				t0 = mem8[a3 + a2]
				while a2 >u 0 do
					a1 = a2
					a1 -= 1
					t1 = mem8[a3 + a1]
					mem8[a3 + a2] = t1:32
					a2 = a1
				end
				mem8[a3] = t0:32
				mem8[a4 + s_v1] = t0:32
				s_v1 += 1
			end

			// 6. Read delta-coded Huffman code lengths for each group and build tables
			s_v0 = 0                    // group t = 0..n_groups-1
			while s_v0 <u s_v3 do
				a0 = s_st
				a1 = 5
				invoke bs.read_msb
				if r1 == 0 then
					goto .dbk_invalid
				end
				s_v1 = r0               // curr length
				s_v2 = 0                // sym = 0..alpha_size-1
				t0 = mem32[s_st + _DecScratch.alpha_size]
				mem64[stack + frame.tmp0] = t0
				.dbk_cl_sym_loop:
				t0 = mem64[stack + frame.tmp0]
				if s_v2 >=u t0 then
					goto .dbk_cl_sym_done
				end
				.dbk_cl_loop:
				if s_v1 <u 1 then
					goto .dbk_invalid
				end
				if s_v1 >u _MAX_CODE_LEN then
					goto .dbk_invalid
				end
				a0 = s_st
				a1 = 1
				invoke bs.read_msb
				if r1 == 0 then
					goto .dbk_invalid
				end
				if r0 == 0 then
					goto .dbk_cl_store
				end
				a0 = s_st
				a1 = 1
				invoke bs.read_msb
				if r1 == 0 then
					goto .dbk_invalid
				end
				if r0 == 0 then
					s_v1 += 1
				else
					s_v1 -= 1
				end
				goto .dbk_cl_loop

				.dbk_cl_store:
				movi @a2, _DecScratch.code_len
				a2 += s_st
				mem8[a2 + s_v2] = s_v1:32
				s_v2 += 1
				goto .dbk_cl_sym_loop
				.dbk_cl_sym_done:

				a0 = s_st
				a1 = s_v0
				invoke _dec_build_huff
				if r0 == 0 then
					goto .dbk_invalid
				end
				s_v0 += 1
			end

			// 7. Decode MTF + RUNA/RUNB symbols into bwt_buf (scratch + 65536)
			// Init mtf[k] = seq_to_unseq[k]
			a2 = mem32[s_st + _DecScratch.n_in_use]
			a0 = 0
			a3 = s_st
			a3 += _DecScratch.seq_to_unseq
			a4 = s_st
			a4 += _DecScratch.mtf
			while a0 <u a2 do
				t0 = mem8[a3 + a0]
				mem8[a4 + a0] = t0:32
				a0 += 1
			end

			// Zero cftab[0..255]
			a0 = 0
			a3 = s_st
			a3 += _DecScratch.cftab
			t0 = 0
			while a0 <u 256 do
				mem32[a3 + a0 * 4] = t0:32
				a0 += 1
			end

			mem32[s_st + _DecScratch.group_no] = t0:32
			mem32[s_st + _DecScratch.group_pos] = t0:32
			mem32[s_st + _DecScratch.curr_group] = t0:32

			s_v0 = 0                    // nblock = 0
			s_v1 = mem32[s_st + _DecScratch.max_block]
			t0 = mem32[s_st + _DecScratch.alpha_size]
			t0 -= 1                     // EOB symbol
			mem64[stack + frame.tmp0] = t0

			// Read first symbol
			a0 = s_st
			invoke _dec_next_sym
			if r1 == 0 then
				goto .dbk_invalid
			end
			s_v2 = r0                   // next_sym

			.dbk_sym_loop:
			t0 = mem64[stack + frame.tmp0]
			if s_v2 == t0 then
				goto .dbk_sym_done
			end

			if s_v2 <=u 1 then
				// RUNA (0) / RUNB (1) run
				s_v3 = 0                // run_len
				t1 = 1                  // power
				mem64[stack + frame.tmp1] = t1
				.dbk_run_loop:
				t1 = mem64[stack + frame.tmp1]
				if s_v2 == 0 then
					s_v3 += t1
				else
					t0 = t1
					t0 <<= 1
					s_v3 += t0
				end
				// Check run_len overflow against remaining block space
				t0 = s_v1
				t0 -= s_v0
				if s_v3 >u t0 then
					goto .dbk_invalid
				end
				t1 <<= 1
				mem64[stack + frame.tmp1] = t1

				a0 = s_st
				invoke _dec_next_sym
				if r1 == 0 then
					goto .dbk_invalid
				end
				s_v2 = r0
				if s_v2 <=u 1 then
					goto .dbk_run_loop
				end

				// Emit s_v3 copies of mtf[0] into bwt_buf
				a3 = s_st
				a3 += _DecScratch.mtf
				a2 = mem8[a3]           // ch = mtf[0]
				a4 = s_st
				a4 += _DecScratch.cftab
				t0 = mem32[a4 + a2 * 4]
				t0 += s_v3
				mem32[a4 + a2 * 4] = t0:32

				movi @a4, SCRATCH_BASE_BYTES
				a4 += s_st
				while s_v3 >u 0 do
					mem8[a4 + s_v0] = a2:32
					s_v0 += 1
					s_v3 -= 1
				end
				goto .dbk_sym_loop
			end

			// Normal MTF symbol: idx = s_v2 - 1 (1..n_in_use-1)
			if s_v0 >=u s_v1 then
				goto .dbk_invalid
			end
			a2 = s_v2
			a2 -= 1
			a3 = s_st
			a3 += _DecScratch.mtf
			t0 = mem8[a3 + a2]          // ch = mtf[idx]
			while a2 >u 0 do
				a1 = a2
				a1 -= 1
				t1 = mem8[a3 + a1]
				mem8[a3 + a2] = t1:32
				a2 = a1
			end
			mem8[a3] = t0:32

			movi @a4, SCRATCH_BASE_BYTES
			a4 += s_st
			mem8[a4 + s_v0] = t0:32
			s_v0 += 1

			a4 = s_st
			a4 += _DecScratch.cftab
			t1 = mem32[a4 + t0 * 4]
			t1 += 1
			mem32[a4 + t0 * 4] = t1:32

			a0 = s_st
			invoke _dec_next_sym
			if r1 == 0 then
				goto .dbk_invalid
			end
			s_v2 = r0
			goto .dbk_sym_loop

			.dbk_sym_done:
			mem32[s_st + _DecScratch.nblock] = s_v0:32

			// 8. Inverse BWT + RLE1 undo + Block CRC32 verification
			if s_v0 == 0 then
				goto .dbk_invalid
			end

			t0 = mem32[s_st + _DecScratch.orig_ptr]
			if t0 >=u s_v0 then
				goto .dbk_invalid
			end

			// Prefix sum of cftab[0..255]
			a3 = s_st
			a3 += _DecScratch.cftab
			a0 = 0
			a1 = 0                      // running sum
			while a0 <u 256 do
				t0 = mem32[a3 + a0 * 4]
				mem32[a3 + a0 * 4] = a1:32
				a1 += t0
				a0 += 1
			end

			// Build LF-mapping tt[cftab[bwt_buf[i]]++] = i
			movi @a4, SCRATCH_BASE_BYTES
			a4 += s_st                  // bwt_buf
			a2 = a4
			a2 += s_v1                  // tt = bwt_buf + max_block
			a0 = 0
			while a0 <u s_v0 do
				t0 = mem8[a4 + a0]
				t1 = mem32[a3 + t0 * 4]
				mem32[a2 + t1 * 4] = a0:32
				t1 += 1
				mem32[a3 + t0 * 4] = t1:32
				a0 += 1
			end

			// Traverse inverse BWT with RLE1 undo and running BZIP2 CRC32
			// s_v0 = remaining count (nblock)
			// s_v1 = t_pos
			// s_v2 = crc (starts at 0xffffffff)
			// s_v3 = run_len (0..4)
			// tmp0 = last_byte, tmp1 = dst_pos, tmp2 = tt_ptr
			mem64[stack + frame.tmp2] = a2
			s_v1 = mem32[s_st + _DecScratch.orig_ptr]
			movi @s_v2, 0xffffffff
			s_v3 = 0
			t0 = 0
			mem64[stack + frame.tmp0] = t0
			t0 = mem64[s_st + _DecScratch.dst_pos]
			mem64[stack + frame.tmp1] = t0
			addr.near @a3, _crc32_table

			while s_v0 >u 0 do
				a2 = mem64[stack + frame.tmp2]
				s_v1 = mem32[a2 + s_v1 * 4]
				movi @a4, SCRATCH_BASE_BYTES
				a4 += s_st
				a0 = mem8[a4 + s_v1]    // ch
				s_v0 -= 1

				if s_v3 == 4 then
					// ch is repeat count (0..255) of last_byte
					a1 = mem64[stack + frame.tmp0]
					a2 = mem64[stack + frame.tmp1]
					a4 = mem64[s_st + _DecScratch.dst_cap]
					t0 = a4
					t0 -= a2
					if a0 >u t0 then
						goto .dbk_overflow
					end
					a4 = mem64[s_st + _DecScratch.dst_ptr]
					while a0 >u 0 do
						mem8[a4 + a2] = a1:32
						a2 += 1
						t0:32 = s_v2:32
						t0:32 >>= 24
						t0:32 ~= a1:32
						t0:32 &= 0xff
						s_v2:32 <<= 8
						t1 = mem32[a3 + t0 * 4]
						s_v2:32 ~= t1:32
						a0 -= 1
					end
					mem64[stack + frame.tmp1] = a2
					s_v3 = 0
				else
					a2 = mem64[stack + frame.tmp1]
					a4 = mem64[s_st + _DecScratch.dst_cap]
					if a2 >=u a4 then
						goto .dbk_overflow
					end
					a4 = mem64[s_st + _DecScratch.dst_ptr]
					mem8[a4 + a2] = a0:32
					a2 += 1
					mem64[stack + frame.tmp1] = a2

					t0:32 = s_v2:32
					t0:32 >>= 24
					t0:32 ~= a0:32
					t0:32 &= 0xff
					s_v2:32 <<= 8
					t1 = mem32[a3 + t0 * 4]
					s_v2:32 ~= t1:32

					if s_v3 >u 0 then
						t0 = mem64[stack + frame.tmp0]
						if a0 == t0 then
							s_v3 += 1
						else
							mem64[stack + frame.tmp0] = a0
							s_v3 = 1
						end
					else
						mem64[stack + frame.tmp0] = a0
						s_v3 = 1
					end
				end
			end

			t0 = mem64[stack + frame.tmp1]
			mem64[s_st + _DecScratch.dst_pos] = t0

			// Verify block CRC32
			s_v2:32 = ~s_v2:32
			t0 = mem32[s_st + _DecScratch.block_crc]
			if s_v2:32 ~= t0:32 then
				goto .dbk_invalid
			end

			.dbk_update_combined:
			t0 = mem32[s_st + _DecScratch.combined_crc]
			t1:32 = t0:32
			t1:32 >>= 31
			t0:32 <<= 1
			t0:32 |= t1:32
			t1 = mem32[s_st + _DecScratch.block_crc]
			t0:32 ~= t1:32
			mem32[s_st + _DecScratch.combined_crc] = t0:32

			r0 = 0
			goto .dbk_done

			.dbk_overflow:
			r0 = ERR_OVERFLOW
			goto .dbk_done

			.dbk_invalid:
			r0 = ERR_INVALID
			.dbk_done:
		end
		ret
	end

// _dec_stream(st: *_DecScratch) -> isize (decompressed byte count or negative ERR_*)
_dec_stream:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_st @ abi.s0, s_hi @ abi.s1, s_lo @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_st = a0

			.ds_loop:
			a0 = s_st
			a1 = 24
			invoke bs.read_msb
			if r1 == 0 then
				goto .ds_invalid
			end
			s_hi = r0

			a0 = s_st
			a1 = 24
			invoke bs.read_msb
			if r1 == 0 then
				goto .ds_invalid
			end
			s_lo = r0

			// Block magic: 0x314159265359
			movi @t0, 0x314159
			if s_hi == t0 then
				movi @t0, 0x265359
				if s_lo == t0 then
					a0 = s_st
					invoke _dec_block
					if r0 <s 0 then
						goto .ds_done
					end
					goto .ds_loop
				end
			end

			// End-of-stream magic: 0x177245385090
			movi @t0, 0x177245
			if s_hi == t0 then
				movi @t0, 0x385090
				if s_lo == t0 then
					a0 = s_st
					a1 = 32
					invoke bs.read_msb
					if r1 == 0 then
						goto .ds_invalid
					end
					t0 = mem32[s_st + _DecScratch.combined_crc]
					if r0:32 ~= t0:32 then
						goto .ds_invalid
					end
					// Reject trailing garbage bytes after EOS CRC
					a0 = s_st
					invoke bs.align_byte
					a0 = s_st
					invoke bs.bits_remaining
					if r0 ~= 0 then
						goto .ds_invalid
					end
					r0 = mem64[s_st + _DecScratch.dst_pos]
					goto .ds_done
				end
			end

			.ds_invalid:
			r0 = ERR_INVALID
			.ds_done:
		end
		ret
	end

// ============================================================================
// Public Decoder Entry Points
// ============================================================================

decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_st @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				goto .dec_invalid
			end
			if a4 == 0 then
				goto .dec_scratch
			end
			if a3 ~= 0 then
				if a2 == 0 then
					goto .dec_invalid
				end
			end
			if a1 <u 4 then
				goto .dec_invalid
			end

			s_src = a0
			s_slen = a1
			s_dst = a2
			s_dcap = a3
			s_st = a4

			// Validate "BZh[1-9]" header
			t0 = mem8[s_src]
			if t0 ~= 0x42 then
				goto .dec_invalid
			end
			t0 = mem8[s_src + 1]
			if t0 ~= 0x5a then
				goto .dec_invalid
			end
			t0 = mem8[s_src + 2]
			if t0 ~= 0x68 then
				goto .dec_invalid
			end
			t0 = mem8[s_src + 3]
			if t0 <u 0x31 then
				goto .dec_invalid
			end
			if t0 >u 0x39 then
				goto .dec_invalid
			end
			t0 -= 0x30                  // block_size_100k (1..9)

			// Check scratch_len >= block_size_100k * 500_000 + 65_536
			movi @a0, SCRATCH_PER_100K_BYTES
			t1 = t0
			t1 *= a0
			movi @a0, SCRATCH_BASE_BYTES
			t1 += a0
			if a5 <u t1 then
				goto .dec_scratch
			end

			movi @a0, 100000
			t0 *= a0
			mem32[s_st + _DecScratch.max_block] = t0:32
			mem64[s_st + _DecScratch.dst_ptr] = s_dst
			mem64[s_st + _DecScratch.dst_cap] = s_dcap
			t0 = 0
			mem64[s_st + _DecScratch.dst_pos] = t0
			mem32[s_st + _DecScratch.combined_crc] = t0:32

			// Init BitReader after 4-byte BZhN header
			a0 = s_st
			a1 = s_src
			a1 += 4
			a2 = s_slen
			a2 -= 4
			invoke bs.reader_init

			a0 = s_st
			invoke _dec_stream
			goto .dec_done

			.dec_scratch:
			res = ERR_SCRATCH
			goto .dec_done

			.dec_invalid:
			res = ERR_INVALID
			.dec_done:
		end
		ret
	end

decompress_raw_block1:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0
		let res @ abi.ret0
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_st @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				goto .drb_invalid
			end
			if a4 == 0 then
				goto .drb_scratch
			end
			if a3 ~= 0 then
				if a2 == 0 then
					goto .drb_invalid
				end
			end
			movi @t0, DECODE_SCRATCH_BYTES
			if a5 <u t0 then
				goto .drb_scratch
			end

			s_src = a0
			s_slen = a1
			s_dst = a2
			s_dcap = a3
			s_st = a4

			movi @t0, 100000
			mem32[s_st + _DecScratch.max_block] = t0:32
			mem64[s_st + _DecScratch.dst_ptr] = s_dst
			mem64[s_st + _DecScratch.dst_cap] = s_dcap
			t0 = 0
			mem64[s_st + _DecScratch.dst_pos] = t0
			mem32[s_st + _DecScratch.combined_crc] = t0:32

			a0 = s_st
			a1 = s_src
			a2 = s_slen
			invoke bs.reader_init

			a0 = s_st
			invoke _dec_stream
			goto .drb_done

			.drb_scratch:
			res = ERR_SCRATCH
			goto .drb_done

			.drb_invalid:
			res = ERR_INVALID
			.drb_done:
		end
		ret
	end

// ============================================================================
// Encoder Internals
// ============================================================================

// _enc_bwt_sort(st: *_EncScratch) -> bool
// Sorts suffix indices sa[0..nblock-1] by cyclic rotation of bwt_in[0..nblock-1]
// using 256-bucket radix sort + iterative 3-way multikey quicksort with period detection.
// Pushes the 3 sub-partitions in descending order of size so stack depth is O(log n).
_enc_bwt_sort:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_st @ abi.s0, s_bwt @ abi.s1, s_sa @ abi.s2, s_nb @ abi.s3, s_sp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lo: u64, hi: u64, depth: u64, piv: u64, lt: u64, gt: u64, parts: u64[12]), align 16
			s_st = a0
			s_nb = mem32[s_st + _EncScratch.nblock]
			movi @s_bwt, SCRATCH_BASE_BYTES
			s_bwt += s_st
			s_sa = s_bwt
			t0 = mem32[s_st + _EncScratch.max_block]
			s_sa += t0

			t0 = 0
			mem32[s_st + _EncScratch.block_period] = t0:32

			if s_nb <=u 1 then
				if s_nb == 1 then
					mem32[s_sa] = t0:32
				end
				mem32[s_st + _EncScratch.orig_ptr] = t0:32
				res = 1
				goto .bwt_done
			end

			// 256-bucket counting sort on byte 0
			a0 = s_st
			a0 += _EncScratch.cftab
			a1 = 0
			t0 = 0
			while a1 <u 257 do
				mem32[a0 + a1 * 4] = t0:32
				a1 += 1
			end

			a1 = 0
			while a1 <u s_nb do
				t0 = mem8[s_bwt + a1]
				t1 = mem32[a0 + t0 * 4]
				t1 += 1
				mem32[a0 + t0 * 4] = t1:32
				a1 += 1
			end

			// Prefix sums into cftab[0..256]
			a1 = 0
			a2 = 0
			while a1 <u 256 do
				t0 = mem32[a0 + a1 * 4]
				mem32[a0 + a1 * 4] = a2:32
				a2 += t0
				a1 += 1
			end
			mem32[a0 + 1024] = a2:32

			// Push buckets with size > 1 onto qstack BEFORE mutating cftab
			s_sp = 0
			movi @a3, _EncScratch.qstack
			a3 += s_st
			a1 = 0
			while a1 <u 256 do
				t0 = mem32[a0 + a1 * 4]
				a4 = a1
				a4 += 1
				t1 = mem32[a0 + a4 * 4]
				a5 = t1
				a5 -= t0
				if a5 >u 1 then
					a4 = s_sp
					a5 = 12
					a4 *= a5
					mem32[a3 + a4] = t0:32
					a4 += 4
					mem32[a3 + a4] = t1:32
					a4 += 4
					a5 = 1
					mem32[a3 + a4] = a5:32
					s_sp += 1
				end
				a1 += 1
			end

			// Scatter suffix indices into buckets
			a1 = 0
			while a1 <u s_nb do
				t0 = mem8[s_bwt + a1]
				t1 = mem32[a0 + t0 * 4]
				mem32[s_sa + t1 * 4] = a1:32
				t1 += 1
				mem32[a0 + t0 * 4] = t1:32
				a1 += 1
			end

			// Iterative 3-way multikey quicksort
			.bwt_qloop:
			if s_sp == 0 then
				goto .bwt_find_orig
			end
			s_sp -= 1
			movi @a3, _EncScratch.qstack
			a3 += s_st
			a4 = s_sp
			t0 = 12
			a4 *= t0
			a0 = mem32[a3 + a4]         // lo
			a4 += 4
			a1 = mem32[a3 + a4]         // hi
			a4 += 4
			a2 = mem32[a3 + a4]         // depth

			t0 = a1
			t0 -= a0
			if t0 <=u 1 then
				goto .bwt_qloop
			end
			if a2 >=u s_nb then
				goto .bwt_qloop
			end
			t0 = mem32[s_st + _EncScratch.block_period]
			if t0 ~= 0 then
				if a2 >=u t0 then
					goto .bwt_qloop
				end
			end

			mem64[stack + frame.lo] = a0
			mem64[stack + frame.hi] = a1
			mem64[stack + frame.depth] = a2

			// Period detection if depth == 64 and period not yet found
			if a2 == 64 then
				t0 = mem32[s_st + _EncScratch.block_period]
				if t0 == 0 then
					a4 = mem32[s_sa + a0 * 4]
					a5 = a0
					a5 += 1
					a5 = mem32[s_sa + a5 * 4]
					if a4 >u a5 then
						t0 = a4
						t0 -= a5
					else
						t0 = a5
						t0 -= a4
					end
					if t0 >u 0 then
						// Verify if bwt_in[k] == bwt_in[(k + t0) % s_nb] for all k
						a4 = 0
						a5 = t0
						.bwt_per_chk:
						if a4 >=u s_nb then
							mem32[s_st + _EncScratch.block_period] = t0:32
							if a2 >=u t0 then
								goto .bwt_qloop
							end
							goto .bwt_per_done
						end
						if a5 >=u s_nb then
							a5 -= s_nb
						end
						t1 = mem8[s_bwt + a4]
						a3 = mem8[s_bwt + a5]
						if t1 ~= a3 then
							goto .bwt_per_done
						end
						a4 += 1
						a5 += 1
						goto .bwt_per_chk
					end
				end
			end
			.bwt_per_done:

			// Choose pivot = byte at depth of middle element sa[(lo + hi) >> 1]
			a0 = mem64[stack + frame.lo]
			a1 = mem64[stack + frame.hi]
			a2 = mem64[stack + frame.depth]
			a3 = a0
			a3 += a1
			a3 >>= 1
			a4 = mem32[s_sa + a3 * 4]
			a4 += a2
			if a4 >=u s_nb then
				a4 -= s_nb
			end
			a5 = mem8[s_bwt + a4]       // piv
			mem64[stack + frame.piv] = a5

			// 3-way Dutch National Flag partition: [lo, lt) < piv, [lt, gt) == piv, [gt, hi) > piv
			// a0 = lt, a3 = i, a1 = gt, a2 = depth, a5 = piv
			a3 = a0
			while a3 <u a1 do
				a4 = mem32[s_sa + a3 * 4]
				t0 = a4
				t0 += a2
				if t0 >=u s_nb then
					t0 -= s_nb
				end
				t1 = mem8[s_bwt + t0]
				if t1 <u a5 then
					t0 = mem32[s_sa + a0 * 4]
					mem32[s_sa + a0 * 4] = a4:32
					mem32[s_sa + a3 * 4] = t0:32
					a0 += 1
					a3 += 1
				elseif t1 >u a5 then
					a1 -= 1
					t0 = mem32[s_sa + a1 * 4]
					mem32[s_sa + a1 * 4] = a4:32
					mem32[s_sa + a3 * 4] = t0:32
				else
					a3 += 1
				end
			end

			mem64[stack + frame.lt] = a0
			mem64[stack + frame.gt] = a1

			// Build 3 partition records in parts[0..11] (each 4 u64s: lo, hi, depth, size):
			// Slot 0 = A: [lo, lt, depth]
			// Slot 1 = B: [lt, gt, depth + 1]
			// Slot 2 = C: [gt, hi, depth]
			addr_stack @a4, frame.parts
			t0 = mem64[stack + frame.lo]
			t1 = mem64[stack + frame.lt]
			a2 = mem64[stack + frame.depth]
			a5 = t1
			a5 -= t0
			mem64[a4] = t0
			mem64[a4 + 8] = t1
			mem64[a4 + 16] = a2
			mem64[a4 + 24] = a5

			t0 = mem64[stack + frame.lt]
			t1 = mem64[stack + frame.gt]
			a2 = mem64[stack + frame.depth]
			a2 += 1
			a5 = t1
			a5 -= t0
			mem64[a4 + 32] = t0
			mem64[a4 + 40] = t1
			mem64[a4 + 48] = a2
			mem64[a4 + 56] = a5

			t0 = mem64[stack + frame.gt]
			t1 = mem64[stack + frame.hi]
			a2 = mem64[stack + frame.depth]
			a5 = t1
			a5 -= t0
			mem64[a4 + 64] = t0
			mem64[a4 + 72] = t1
			mem64[a4 + 80] = a2
			mem64[a4 + 88] = a5

			// Sort 3 records descending by size (3 compare-and-swaps: (0,1), (1,2), (0,1))
			// Largest pushed first -> smallest on top -> O(log n) stack depth.
			t0 = mem64[a4 + 24]
			t1 = mem64[a4 + 56]
			if t0 <u t1 then
				a0 = mem64[a4]
				a1 = mem64[a4 + 32]
				mem64[a4] = a1
				mem64[a4 + 32] = a0
				a0 = mem64[a4 + 8]
				a1 = mem64[a4 + 40]
				mem64[a4 + 8] = a1
				mem64[a4 + 40] = a0
				a0 = mem64[a4 + 16]
				a1 = mem64[a4 + 48]
				mem64[a4 + 16] = a1
				mem64[a4 + 48] = a0
				mem64[a4 + 24] = t1
				mem64[a4 + 56] = t0
			end

			t0 = mem64[a4 + 56]
			t1 = mem64[a4 + 88]
			if t0 <u t1 then
				a0 = mem64[a4 + 32]
				a1 = mem64[a4 + 64]
				mem64[a4 + 32] = a1
				mem64[a4 + 64] = a0
				a0 = mem64[a4 + 40]
				a1 = mem64[a4 + 72]
				mem64[a4 + 40] = a1
				mem64[a4 + 72] = a0
				a0 = mem64[a4 + 48]
				a1 = mem64[a4 + 80]
				mem64[a4 + 48] = a1
				mem64[a4 + 80] = a0
				mem64[a4 + 56] = t1
				mem64[a4 + 88] = t0
			end

			t0 = mem64[a4 + 24]
			t1 = mem64[a4 + 56]
			if t0 <u t1 then
				a0 = mem64[a4]
				a1 = mem64[a4 + 32]
				mem64[a4] = a1
				mem64[a4 + 32] = a0
				a0 = mem64[a4 + 8]
				a1 = mem64[a4 + 40]
				mem64[a4 + 8] = a1
				mem64[a4 + 40] = a0
				a0 = mem64[a4 + 16]
				a1 = mem64[a4 + 48]
				mem64[a4 + 16] = a1
				mem64[a4 + 48] = a0
				mem64[a4 + 24] = t1
				mem64[a4 + 56] = t0
			end

			// Push sorted records with size > 1 (fail explicitly if qstack overflows)
			movi @a3, _EncScratch.qstack
			a3 += s_st
			a0 = 0
			while a0 <u 96 do
				a1 = a4
				a1 += a0
				a2 = mem64[a1 + 24]     // size
				if a2 >u 1 then
					movi @a5, _QSTACK_CAP
					if s_sp >=u a5 then
						res = 0
						goto .bwt_done
					end
					a5 = s_sp
					t0 = 12
					a5 *= t0
					t0 = mem64[a1]
					mem32[a3 + a5] = t0:32
					a5 += 4
					t1 = mem64[a1 + 8]
					mem32[a3 + a5] = t1:32
					a5 += 4
					t0 = mem64[a1 + 16]
					mem32[a3 + a5] = t0:32
					s_sp += 1
				end
				a0 += 32
			end

			goto .bwt_qloop

			.bwt_find_orig:
			a0 = 0
			while a0 <u s_nb do
				t0 = mem32[s_sa + a0 * 4]
				if t0 == 0 then
					mem32[s_st + _EncScratch.orig_ptr] = a0:32
					res = 1
					goto .bwt_done
				end
				a0 += 1
			end
			res = 0

			.bwt_done:
		end
		ret
	end

// _enc_make_code_lens(st: *_EncScratch)
// Computes canonical Huffman code lengths (1..20) and MSB codes from freq[0..alpha_size-1].
_enc_make_code_lens:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let s_st @ abi.s0, s_alpha @ abi.s1, s_nheap @ abi.s2, s_nnodes @ abi.s3, s_wptr @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n1: u64, n2: u64, toolong: u64), align 16
			s_st = a0
			s_alpha = mem32[s_st + _EncScratch.alpha_size]
			movi @s_wptr, _EncScratch.weight
			s_wptr += s_st

			// Initialize weight[1..alpha_size] = max(freq[i], 1) << 8
			a0 = 0
			a1 = s_st
			a1 += _EncScratch.freq
			while a0 <u s_alpha do
				t0 = mem32[a1 + a0 * 4]
				if t0 == 0 then
					t0 = 1
				end
				t0 <<= 8
				a2 = a0
				a2 += 1
				mem32[s_wptr + a2 * 4] = t0:32
				a0 += 1
			end

			.mcl_retry:
			s_nnodes = s_alpha
			s_nheap = 0

			// heap[0] = 0, weight[0] = 0, parent[0] = -2
			movi @a3, _EncScratch.heap
			a3 += s_st
			movi @a4, _EncScratch.parent
			a4 += s_st
			t0 = 0
			mem32[a3] = t0:32
			mem32[s_wptr] = t0:32
			t0 = -2
			mem32[a4] = t0:32

			// Push leaves 1..alpha_size into min-heap
			a0 = 1
			while a0 <=u s_alpha do
				t0 = -1
				mem32[a4 + a0 * 4] = t0:32
				s_nheap += 1
				mem32[a3 + s_nheap * 4] = a0:32

				// Sift up
				a1 = s_nheap            // zz
				a2 = mem32[a3 + a1 * 4] // tmp = node
				a5 = mem32[s_wptr + a2 * 4]
				.mcl_up1:
				t0 = a1
				t0 >>= 1
				t1 = mem32[a3 + t0 * 4]
				t1 = mem32[s_wptr + t1 * 4]
				if a5 <u t1 then
					t1 = mem32[a3 + t0 * 4]
					mem32[a3 + a1 * 4] = t1:32
					a1 = t0
					goto .mcl_up1
				end
				mem32[a3 + a1 * 4] = a2:32
				a0 += 1
			end

			// Merge two smallest nodes until s_nheap == 1
			.mcl_merge:
			if s_nheap <=u 1 then
				goto .mcl_depths
			end

			// Pop n1
			t0 = mem32[a3 + 4]
			mem64[stack + frame.n1] = t0
			t1 = mem32[a3 + s_nheap * 4]
			mem32[a3 + 4] = t1:32
			s_nheap -= 1
			// Sift down
			a1 = 1                      // zz
			a2 = mem32[a3 + 4]          // tmp
			a5 = mem32[s_wptr + a2 * 4]
			.mcl_dn1:
			a0 = a1
			a0 <<= 1                    // yy = zz << 1
			if a0 >u s_nheap then
				goto .mcl_dn1_done
			end
			if a0 <u s_nheap then
				t0 = a0
				t0 += 1
				t0 = mem32[a3 + t0 * 4]
				t0 = mem32[s_wptr + t0 * 4]
				t1 = mem32[a3 + a0 * 4]
				t1 = mem32[s_wptr + t1 * 4]
				if t0 <u t1 then
					a0 += 1
				end
			end
			t1 = mem32[a3 + a0 * 4]
			t0 = mem32[s_wptr + t1 * 4]
			if a5 <u t0 then
				goto .mcl_dn1_done
			end
			mem32[a3 + a1 * 4] = t1:32
			a1 = a0
			goto .mcl_dn1
			.mcl_dn1_done:
			mem32[a3 + a1 * 4] = a2:32

			// Pop n2
			t0 = mem32[a3 + 4]
			mem64[stack + frame.n2] = t0
			t1 = mem32[a3 + s_nheap * 4]
			mem32[a3 + 4] = t1:32
			s_nheap -= 1
			// Sift down
			a1 = 1
			a2 = mem32[a3 + 4]
			a5 = mem32[s_wptr + a2 * 4]
			.mcl_dn2:
			a0 = a1
			a0 <<= 1
			if a0 >u s_nheap then
				goto .mcl_dn2_done
			end
			if a0 <u s_nheap then
				t0 = a0
				t0 += 1
				t0 = mem32[a3 + t0 * 4]
				t0 = mem32[s_wptr + t0 * 4]
				t1 = mem32[a3 + a0 * 4]
				t1 = mem32[s_wptr + t1 * 4]
				if t0 <u t1 then
					a0 += 1
				end
			end
			t1 = mem32[a3 + a0 * 4]
			t0 = mem32[s_wptr + t1 * 4]
			if a5 <u t0 then
				goto .mcl_dn2_done
			end
			mem32[a3 + a1 * 4] = t1:32
			a1 = a0
			goto .mcl_dn2
			.mcl_dn2_done:
			mem32[a3 + a1 * 4] = a2:32

			// Create combined parent node
			s_nnodes += 1
			a0 = mem64[stack + frame.n1]
			a1 = mem64[stack + frame.n2]
			mem32[a4 + a0 * 4] = s_nnodes:32
			mem32[a4 + a1 * 4] = s_nnodes:32
			t0 = -1
			mem32[a4 + s_nnodes * 4] = t0:32

			// Combine weights: ((w1 & ~0xff) + (w2 & ~0xff)) | (1 + max(w1 & 0xff, w2 & 0xff))
			a0 = mem32[s_wptr + a0 * 4]
			a1 = mem32[s_wptr + a1 * 4]
			t0 = a0
			t0 &= 0xff
			t1 = a1
			t1 &= 0xff
			if t1 >u t0 then
				t0 = t1
			end
			t0 += 1
			movi @t1, 0xffffff00
			a0 &= t1
			a1 &= t1
			a0 += a1
			a0 |= t0
			mem32[s_wptr + s_nnodes * 4] = a0:32

			// Push s_nnodes onto heap
			s_nheap += 1
			mem32[a3 + s_nheap * 4] = s_nnodes:32
			a1 = s_nheap
			a2 = s_nnodes
			a5 = a0
			.mcl_up2:
			t0 = a1
			t0 >>= 1
			t1 = mem32[a3 + t0 * 4]
			t1 = mem32[s_wptr + t1 * 4]
			if a5 <u t1 then
				t1 = mem32[a3 + t0 * 4]
				mem32[a3 + a1 * 4] = t1:32
				a1 = t0
				goto .mcl_up2
			end
			mem32[a3 + a1 * 4] = a2:32
			goto .mcl_merge

			// Compute depth of each leaf 1..alpha_size
			.mcl_depths:
			t0 = 0
			mem64[stack + frame.toolong] = t0
			a5 = s_st
			a5 += _EncScratch.huff_len
			a0 = 1
			while a0 <=u s_alpha do
				a1 = 0                  // depth j = 0
				a2 = a0                 // k = i
				.mcl_walk:
				t0 = mem32[a4 + a2 * 4]
				movi @t1, 0x80000000
				if t0 <u t1 then
					a2 = t0
					a1 += 1
					goto .mcl_walk
				end
				t1 = a0
				t1 -= 1
				mem8[a5 + t1] = a1:32
				if a1 >u _MAX_CODE_LEN then
					t0 = 1
					mem64[stack + frame.toolong] = t0
				end
				a0 += 1
			end

			t0 = mem64[stack + frame.toolong]
			if t0 ~= 0 then
				// Halve weights and retry
				a0 = 1
				while a0 <=u s_alpha do
					t0 = mem32[s_wptr + a0 * 4]
					t0 >>= 9
					t0 += 1
					t0 <<= 8
					mem32[s_wptr + a0 * 4] = t0:32
					a0 += 1
				end
				goto .mcl_retry
			end

			// Assign canonical MSB Huffman codes into huff_code[0..alpha_size-1]
			a3 = s_st
			a3 += _EncScratch.huff_code
			a0 = 0                      // code = 0
			a1 = 1                      // len = 1..20
			while a1 <=u _MAX_CODE_LEN do
				a2 = 0                  // sym = 0..alpha_size-1
				while a2 <u s_alpha do
					t0 = mem8[a5 + a2]
					if t0 == a1 then
						mem32[a3 + a2 * 4] = a0:32
						a0 += 1
					end
					a2 += 1
				end
				a0 <<= 1
				a1 += 1
			end
		end
		ret
	end

// _enc_write_block(st: *_EncScratch) -> bool
// Performs BWT, MTF+RUNA/RUNB, Huffman coding, and writes one BZIP2 block to bw.
_enc_write_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_st @ abi.s0, s_v0 @ abi.s1, s_v1 @ abi.s2, s_v2 @ abi.s3, s_v3 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nblock: u64, bwt_ptr: u64, sa_ptr: u64, zpend: u64, nmtf: u64), align 16
			s_st = a0
			a1 = mem32[s_st + _EncScratch.nblock]
			mem64[stack + frame.nblock] = a1
			movi @a2, SCRATCH_BASE_BYTES
			a2 += s_st
			mem64[stack + frame.bwt_ptr] = a2
			a3 = mem32[s_st + _EncScratch.max_block]
			a2 += a3
			mem64[stack + frame.sa_ptr] = a2

			// 1. Run BWT suffix sort
			a0 = s_st
			invoke _enc_bwt_sort
			if res == 0 then
				goto .ewb_err
			end

			// 2. Build in_use[0..255] and unseq_to_seq[0..255]
			a3 = s_st
			a3 += _EncScratch.in_use
			a0 = 0
			t0 = 0
			while a0 <u 256 do
				mem8[a3 + a0] = t0:32
				a0 += 1
			end

			a2 = mem64[stack + frame.bwt_ptr]
			a1 = mem64[stack + frame.nblock]
			a0 = 0
			t1 = 1
			while a0 <u a1 do
				t0 = mem8[a2 + a0]
				mem8[a3 + t0] = t1:32
				a0 += 1
			end

			a4 = s_st
			a4 += _EncScratch.unseq_to_seq
			a5 = s_st
			a5 += _EncScratch.mtf
			a0 = 0
			s_v0 = 0                    // n_in_use
			while a0 <u 256 do
				t0 = mem8[a3 + a0]
				if t0 ~= 0 then
					mem8[a4 + a0] = s_v0:32
					mem8[a5 + s_v0] = s_v0:32
					s_v0 += 1
				end
				a0 += 1
			end
			mem32[s_st + _EncScratch.n_in_use] = s_v0:32
			t0 = s_v0
			t0 += 2
			mem32[s_st + _EncScratch.alpha_size] = t0:32

			// Zero freq[0..alpha_size-1]
			a3 = s_st
			a3 += _EncScratch.freq
			a0 = 0
			t1 = 0
			while a0 <u t0 do
				mem32[a3 + a0 * 4] = t1:32
				a0 += 1
			end

			// 3. MTF + RUNA/RUNB encoding in-place over sa[] as u16 mtf_syms[]
			s_v0 = 0                    // i = 0..nblock-1
			s_v1 = mem64[stack + frame.nblock]
			t0 = 0
			mem64[stack + frame.zpend] = t0
			mem64[stack + frame.nmtf] = t0

			while s_v0 <u s_v1 do
				a2 = mem64[stack + frame.sa_ptr]
				a0 = mem32[a2 + s_v0 * 4]
				if a0 == 0 then
					a0 = s_v1
				end
				a0 -= 1
				a4 = mem64[stack + frame.bwt_ptr]
				t0 = mem8[a4 + a0]
				a4 = s_st
				a4 += _EncScratch.unseq_to_seq
				a1 = mem8[a4 + t0]      // ll = unseq_to_seq[L[i]]

				a5 = s_st
				a5 += _EncScratch.mtf
				t0 = mem8[a5]
				if t0 == a1 then
					t1 = mem64[stack + frame.zpend]
					t1 += 1
					mem64[stack + frame.zpend] = t1
				else
					// Flush pending zero run if zpend > 0
					s_v2 = mem64[stack + frame.zpend]
					if s_v2 >u 0 then
						s_v2 -= 1
						s_v3 = mem64[stack + frame.nmtf]
						a3 = s_st
						a3 += _EncScratch.freq
						.ewb_zflush1:
						t0 = s_v2
						t0 &= 1
						mem16[a2 + s_v3 * 2] = t0:32
						s_v3 += 1
						t1 = mem32[a3 + t0 * 4]
						t1 += 1
						mem32[a3 + t0 * 4] = t1:32
						if s_v2 >=u 2 then
							s_v2 -= 2
							s_v2 >>= 1
							goto .ewb_zflush1
						end
						mem64[stack + frame.nmtf] = s_v3
						t0 = 0
						mem64[stack + frame.zpend] = t0
					end

					// Move ll to front of mtf[]
					a0 = 1
					t0 = mem8[a5]
					mem8[a5] = a1:32
					.ewb_mtf_find:
					t1 = mem8[a5 + a0]
					mem8[a5 + a0] = t0:32
					if t1 ~= a1 then
						t0 = t1
						a0 += 1
						goto .ewb_mtf_find
					end

					// Emit symbol (a0 + 1)
					a0 += 1
					s_v3 = mem64[stack + frame.nmtf]
					mem16[a2 + s_v3 * 2] = a0:32
					s_v3 += 1
					mem64[stack + frame.nmtf] = s_v3
					a3 = s_st
					a3 += _EncScratch.freq
					t1 = mem32[a3 + a0 * 4]
					t1 += 1
					mem32[a3 + a0 * 4] = t1:32
				end
				s_v0 += 1
			end

			// Flush trailing zero run if any
			s_v2 = mem64[stack + frame.zpend]
			a2 = mem64[stack + frame.sa_ptr]
			a3 = s_st
			a3 += _EncScratch.freq
			s_v3 = mem64[stack + frame.nmtf]
			if s_v2 >u 0 then
				s_v2 -= 1
				.ewb_zflush2:
				t0 = s_v2
				t0 &= 1
				mem16[a2 + s_v3 * 2] = t0:32
				s_v3 += 1
				t1 = mem32[a3 + t0 * 4]
				t1 += 1
				mem32[a3 + t0 * 4] = t1:32
				if s_v2 >=u 2 then
					s_v2 -= 2
					s_v2 >>= 1
					goto .ewb_zflush2
				end
			end

			// Emit EOB symbol (alpha_size - 1)
			t0 = mem32[s_st + _EncScratch.alpha_size]
			t0 -= 1
			mem16[a2 + s_v3 * 2] = t0:32
			s_v3 += 1
			mem32[s_st + _EncScratch.n_mtf] = s_v3:32
			t1 = mem32[a3 + t0 * 4]
			t1 += 1
			mem32[a3 + t0 * 4] = t1:32

			// 4. Build canonical Huffman table
			a0 = s_st
			invoke _enc_make_code_lens

			// 5. Write block header to bitstream
			// Block magic 0x314159265359
			a0 = s_st
			movi @a1, 0x314159
			a2 = 24
			invoke bs.write_msb
			if res == 0 then
				goto .ewb_err
			end
			a0 = s_st
			movi @a1, 0x265359
			a2 = 24
			invoke bs.write_msb
			if res == 0 then
				goto .ewb_err
			end

			// Block CRC (32 bits)
			a0 = s_st
			a1 = mem32[s_st + _EncScratch.block_crc]
			a2 = 32
			invoke bs.write_msb
			if res == 0 then
				goto .ewb_err
			end

			// Randomized = 0 (1 bit) + orig_ptr (24 bits)
			a0 = s_st
			a1 = mem32[s_st + _EncScratch.orig_ptr]
			a2 = 25
			invoke bs.write_msb
			if res == 0 then
				goto .ewb_err
			end

			// inUse 16x16 bitmap
			s_v0 = 0                    // in_use_16 mask
			s_v1 = 0                    // i = 0..15
			a3 = s_st
			a3 += _EncScratch.in_use
			while s_v1 <u 16 do
				s_v0 <<= 1
				a0 = 0
				a1 = s_v1
				a1 <<= 4
				while a0 <u 16 do
					t0 = mem8[a3 + a1]
					if t0 ~= 0 then
						s_v0 |= 1
						break
					end
					a1 += 1
					a0 += 1
				end
				s_v1 += 1
			end

			a0 = s_st
			a1 = s_v0
			a2 = 16
			invoke bs.write_msb
			if res == 0 then
				goto .ewb_err
			end

			s_v1 = 0
			while s_v1 <u 16 do
				t0 = s_v0
				t0 &= 0x8000
				s_v0 <<= 1
				if t0 ~= 0 then
					a3 = s_st
					a3 += _EncScratch.in_use
					a1 = s_v1
					a1 <<= 4
					a2 = 0
					s_v2 = 0
					while a2 <u 16 do
						s_v2 <<= 1
						t1 = mem8[a3 + a1]
						if t1 ~= 0 then
							s_v2 |= 1
						end
						a1 += 1
						a2 += 1
					end
					a0 = s_st
					a1 = s_v2
					a2 = 16
					invoke bs.write_msb
					if res == 0 then
						goto .ewb_err
					end
				end
				s_v1 += 1
			end

			// n_groups = 2 (3 bits)
			a0 = s_st
			a1 = 2
			a2 = 3
			invoke bs.write_msb
			if res == 0 then
				goto .ewb_err
			end

			// n_selectors = (n_mtf + 49) / 50 (15 bits)
			a1 = mem32[s_st + _EncScratch.n_mtf]
			a1 += 49
			s_v0 = 0
			while a1 >=u 50 do
				a1 -= 50
				s_v0 += 1
			end

			a0 = s_st
			a1 = s_v0
			a2 = 15
			invoke bs.write_msb
			if res == 0 then
				goto .ewb_err
			end

			// All selectors are 0 (unary 0 = single 0 bit each)
			while s_v0 >u 0 do
				a2 = s_v0
				if a2 >u 32 then
					a2 = 32
				end
				s_v0 -= a2
				a0 = s_st
				a1 = 0
				invoke bs.write_msb
				if res == 0 then
					goto .ewb_err
				end
			end

			// Write 2 identical delta-coded Huffman code-length tables
			s_v0 = 0                    // group t = 0..1
			while s_v0 <u 2 do
				a3 = s_st
				a3 += _EncScratch.huff_len
				s_v1 = mem8[a3]         // curr = huff_len[0]
				a0 = s_st
				a1 = s_v1
				a2 = 5
				invoke bs.write_msb
				if res == 0 then
					goto .ewb_err
				end

				s_v2 = 0                // sym = 0..alpha_size-1
				s_v3 = mem32[s_st + _EncScratch.alpha_size]
				while s_v2 <u s_v3 do
					a3 = s_st
					a3 += _EncScratch.huff_len
					a4 = mem8[a3 + s_v2]
					while s_v1 <u a4 do
						a0 = s_st
						a1 = 2
						a2 = 2
						invoke bs.write_msb
						if res == 0 then
							goto .ewb_err
						end
						s_v1 += 1
						a3 = s_st
						a3 += _EncScratch.huff_len
						a4 = mem8[a3 + s_v2]
					end
					while s_v1 >u a4 do
						a0 = s_st
						a1 = 3
						a2 = 2
						invoke bs.write_msb
						if res == 0 then
							goto .ewb_err
						end
						s_v1 -= 1
						a3 = s_st
						a3 += _EncScratch.huff_len
						a4 = mem8[a3 + s_v2]
					end
					a0 = s_st
					a1 = 0
					a2 = 1
					invoke bs.write_msb
					if res == 0 then
						goto .ewb_err
					end
					s_v2 += 1
				end
				s_v0 += 1
			end

			// 6. Write Huffman-coded MTF symbols
			s_v0 = 0
			s_v1 = mem32[s_st + _EncScratch.n_mtf]
			while s_v0 <u s_v1 do
				a2 = mem64[stack + frame.sa_ptr]
				s_v2 = mem16[a2 + s_v0 * 2]
				a3 = s_st
				a3 += _EncScratch.huff_code
				a1 = mem32[a3 + s_v2 * 4]
				a4 = s_st
				a4 += _EncScratch.huff_len
				a2 = mem8[a4 + s_v2]
				a0 = s_st
				invoke bs.write_msb
				if res == 0 then
					goto .ewb_err
				end
				s_v0 += 1
			end

			res = 1
			goto .ewb_done

			.ewb_err:
			res = 0
			.ewb_done:
		end
		ret
	end

// ============================================================================
// Public Encoder Entry Points
// ============================================================================

compress_level:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_st @ abi.s0, s_bwt @ abi.s1, s_nb @ abi.s2, s_crc @ abi.s3, s_run @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(last_b: u64, limit: u64, lvl: u64), align 16
			if a2 == 0 then
				goto .cl_invalid
			end
			if a4 == 0 then
				goto .cl_scratch
			end
			if a1 ~= 0 then
				if a0 == 0 then
					goto .cl_invalid
				end
			end
			a5 <<= 32
			a5 >>= 32
			if a5 <u 1 then
				goto .cl_invalid
			end
			if a5 >u 9 then
				goto .cl_invalid
			end

			s_st = a4
			mem64[stack + frame.lvl] = a5
			mem64[s_st + _EncScratch.src_ptr] = a0
			mem64[s_st + _EncScratch.src_len] = a1
			t0 = 0
			mem64[s_st + _EncScratch.src_pos] = t0
			mem32[s_st + _EncScratch.combined_crc] = t0:32

			t0 = a5
			movi @t1, 100000
			t0 *= t1
			mem32[s_st + _EncScratch.max_block] = t0:32
			t0 -= 20
			mem64[stack + frame.limit] = t0

			// Initialize BitWriter on (dst, dst_cap)
			a0 = s_st
			a1 = a2
			a2 = a3
			invoke bs.writer_init

			// Write 4-byte stream header: "BZh<level>"
			a0 = s_st
			movi @a1, 0x425a68
			a2 = 24
			invoke bs.write_msb
			if res == 0 then
				goto .cl_overflow
			end
			a0 = s_st
			a1 = mem64[stack + frame.lvl]
			a1 += 0x30
			a2 = 8
			invoke bs.write_msb
			if res == 0 then
				goto .cl_overflow
			end

			movi @s_bwt, SCRATCH_BASE_BYTES
			s_bwt += s_st

			// Encode blocks until src_pos == src_len
			.cl_block_loop:
			a0 = mem64[s_st + _EncScratch.src_pos]
			a1 = mem64[s_st + _EncScratch.src_len]
			if a0 >=u a1 then
				goto .cl_eos
			end

			// RLE1 pack input into bwt_in while computing block CRC32
			s_nb = 0
			movi @s_crc, 0xffffffff
			s_run = 0
			t0 = 0
			mem64[stack + frame.last_b] = t0
			a2 = mem64[s_st + _EncScratch.src_ptr]
			addr.near @a3, _crc32_table
			a4 = mem64[stack + frame.limit]

			.cl_rle_loop:
			if a0 >=u a1 then
				goto .cl_rle_flush_end
			end
			a5 = mem8[a2 + a0]          // b
			a0 += 1

			// Update BZIP2 CRC32
			t0:32 = s_crc:32
			t0:32 >>= 24
			t0:32 ~= a5:32
			t0:32 &= 0xff
			s_crc:32 <<= 8
			t1 = mem32[a3 + t0 * 4]
			s_crc:32 ~= t1:32

			if s_run == 0 then
				mem64[stack + frame.last_b] = a5
				s_run = 1
				goto .cl_rle_loop
			end

			t0 = mem64[stack + frame.last_b]
			if a5 == t0 then
				if s_run <u 255 then
					s_run += 1
					goto .cl_rle_loop
				end
			end

			// Flush (last_b, s_run) into bwt_in
			if s_run <u 4 then
				while s_run >u 0 do
					mem8[s_bwt + s_nb] = t0:32
					s_nb += 1
					s_run -= 1
				end
			else
				mem8[s_bwt + s_nb] = t0:32
				s_nb += 1
				mem8[s_bwt + s_nb] = t0:32
				s_nb += 1
				mem8[s_bwt + s_nb] = t0:32
				s_nb += 1
				mem8[s_bwt + s_nb] = t0:32
				s_nb += 1
				s_run -= 4
				mem8[s_bwt + s_nb] = s_run:32
				s_nb += 1
			end

			mem64[stack + frame.last_b] = a5
			s_run = 1
			if s_nb >=u a4 then
				goto .cl_rle_flush_end
			end
			goto .cl_rle_loop

			.cl_rle_flush_end:
			mem64[s_st + _EncScratch.src_pos] = a0
			if s_run >u 0 then
				t0 = mem64[stack + frame.last_b]
				if s_run <u 4 then
					while s_run >u 0 do
						mem8[s_bwt + s_nb] = t0:32
						s_nb += 1
						s_run -= 1
					end
				else
					mem8[s_bwt + s_nb] = t0:32
					s_nb += 1
					mem8[s_bwt + s_nb] = t0:32
					s_nb += 1
					mem8[s_bwt + s_nb] = t0:32
					s_nb += 1
					mem8[s_bwt + s_nb] = t0:32
					s_nb += 1
					s_run -= 4
					mem8[s_bwt + s_nb] = s_run:32
					s_nb += 1
				end
			end

			mem32[s_st + _EncScratch.nblock] = s_nb:32
			s_crc:32 = ~s_crc:32
			mem32[s_st + _EncScratch.block_crc] = s_crc:32

			// Update combined_crc = rol32(combined_crc, 1) ^ block_crc
			t0 = mem32[s_st + _EncScratch.combined_crc]
			t1:32 = t0:32
			t1:32 >>= 31
			t0:32 <<= 1
			t0:32 |= t1:32
			t0:32 ~= s_crc:32
			mem32[s_st + _EncScratch.combined_crc] = t0:32

			a0 = s_st
			invoke _enc_write_block
			if res == 0 then
				goto .cl_overflow
			end
			goto .cl_block_loop

			// End-of-stream magic 0x177245385090 + combined_crc + flush
			.cl_eos:
			a0 = s_st
			movi @a1, 0x177245
			a2 = 24
			invoke bs.write_msb
			if res == 0 then
				goto .cl_overflow
			end
			a0 = s_st
			movi @a1, 0x385090
			a2 = 24
			invoke bs.write_msb
			if res == 0 then
				goto .cl_overflow
			end
			a0 = s_st
			a1 = mem32[s_st + _EncScratch.combined_crc]
			a2 = 32
			invoke bs.write_msb
			if res == 0 then
				goto .cl_overflow
			end

			a0 = s_st
			invoke bs.flush_msb
			t0 = mem32[s_st + bs.BitWriter.overflow]
			if t0 ~= 0 then
				goto .cl_overflow
			end
			goto .cl_done

			.cl_overflow:
			res = ERR_OVERFLOW
			goto .cl_done

			.cl_scratch:
			res = ERR_SCRATCH
			goto .cl_done

			.cl_invalid:
			res = ERR_INVALID
			.cl_done:
		end
		ret
	end

compress:
	do
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0
		let res @ abi.ret0
		if a4 == 0 then
			res = ERR_SCRATCH
			ret
		end
		movi @t0, ENCODE_SCRATCH_BYTES
		if a5 <u t0 then
			res = ERR_SCRATCH
			ret
		end
		a5 = 1
		tail_invoke compress_level
	end
end
