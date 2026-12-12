// std/compress/gzip.asm — Layer 1: Freestanding RFC 1952 GZIP Framing Codec
// Dependencies: std/compress/deflate.asm, std/hash/crc32.asm
// Zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe.
// Regions: text

module_version 1, 0, 0

import "std/compress/deflate.asm" as deflate
import "std/hash/crc32.asm" as crc32

// Error codes (negative isize)
ERR_INVALID  = -1
ERR_OVERFLOW = -2
ERR_BOMB     = -3

// RFC 1952 header flags
FLAG_FTEXT    = 0x01
FLAG_FHCRC    = 0x02
FLAG_FEXTRA   = 0x04
FLAG_FNAME    = 0x08
FLAG_FCOMMENT = 0x10
FLAG_RESERVED = 0xE0

OS_UNKNOWN = 255

struct GzipHeader, layout=c
	method:      u8
	flags:       u8
	xfl:         u8
	os:          u8
	mtime:       u32
	payload_off: usize
end

assert GzipHeader.SIZE == 16
assert GzipHeader.ALIGN == 8
assert GzipHeader.method == 0
assert GzipHeader.flags == 1
assert GzipHeader.xfl == 2
assert GzipHeader.os == 3
assert GzipHeader.mtime == 4
assert GzipHeader.payload_off == 8

struct GzipDecompressOpts, layout=c
	src:       ptr
	src_len:   usize
	dst:       ptr
	dst_cap:   usize
	win32k:    ptr
	max_ratio: u32
	_pad:      u32
end

assert GzipDecompressOpts.SIZE == 48
assert GzipDecompressOpts.ALIGN == 8
assert GzipDecompressOpts.src == 0
assert GzipDecompressOpts.src_len == 8
assert GzipDecompressOpts.dst == 16
assert GzipDecompressOpts.dst_cap == 24
assert GzipDecompressOpts.win32k == 32
assert GzipDecompressOpts.max_ratio == 40

struct GzipCompressOpts, layout=c
	src:     ptr
	src_len: usize
	dst:     ptr
	dst_cap: usize
	scratch: ptr
	os_byte: u8
	_pad0:   u8
	_pad1:   u16
	_pad2:   u32
end

assert GzipCompressOpts.SIZE == 48
assert GzipCompressOpts.ALIGN == 8
assert GzipCompressOpts.src == 0
assert GzipCompressOpts.src_len == 8
assert GzipCompressOpts.dst == 16
assert GzipCompressOpts.dst_cap == 24
assert GzipCompressOpts.scratch == 32
assert GzipCompressOpts.os_byte == 40

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function parse_header(src: *const u8, src_len: usize, out_hdr: *GzipHeader): bool
contract parse_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function decompress_scratch(opts: *const GzipDecompressOpts): isize
contract decompress_scratch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2048
	stack_net 0
end

// hydro: function decompress_bounded(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, max_ratio: u32): isize
if_abi win64_x64
	contract decompress_bounded
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 35072
		stack_net 0
	end
else
	contract decompress_bounded
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 35072
		stack_net 0
	end
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): isize
contract decompress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 35072
	stack_net 0
end

// hydro: function compress_scratch(opts: *const GzipCompressOpts): isize
contract compress_scratch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function compress_with_os(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, os_byte: u8): isize
if_abi win64_x64
	contract compress_with_os
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 8960
		stack_net 0
	end
else
	contract compress_with_os
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 8960
		stack_net 0
	end
end

// hydro: function compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): isize
contract compress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 8960
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

parse_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_src @ abi.s0, s_len @ abi.s1, s_out @ abi.s2, s_off @ abi.s3, s_flg @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				goto .ph_err
			end
			if a2 == 0 then
				goto .ph_err
			end
			if a1 <u 10 then
				goto .ph_err
			end

			s_src = a0
			s_len = a1
			s_out = a2

			// Validate magic 0x1f 0x8b
			t0 = mem8[s_src]
			if t0 ~= 0x1f then
				goto .ph_err
			end
			t0 = mem8[s_src + 1]
			if t0 ~= 0x8b then
				goto .ph_err
			end

			// Validate CM == 8 (DEFLATE)
			t0 = mem8[s_src + 2]
			if t0 ~= 8 then
				goto .ph_err
			end

			// Validate reserved flag bits (0xE0) are zero
			s_flg = mem8[s_src + 3]
			t0 = s_flg
			t0 &= FLAG_RESERVED
			if t0 ~= 0 then
				goto .ph_err
			end

			s_off = 10

			// Optional FEXTRA: 2-byte LE XLEN followed by XLEN bytes
			t0 = s_flg
			t0 &= FLAG_FEXTRA
			if t0 ~= 0 then
				t1 = s_len
				t1 -= s_off
				if t1 <u 2 then
					goto .ph_err
				end
				t0 = mem8[s_src + s_off]
				s_off += 1
				t1 = mem8[s_src + s_off]
				t1 <<= 8
				t0 |= t1
				s_off += 1
				t1 = s_len
				t1 -= s_off
				if t0 >u t1 then
					goto .ph_err
				end
				s_off += t0
			end

			// Optional FNAME: NUL-terminated string
			t0 = s_flg
			t0 &= FLAG_FNAME
			if t0 ~= 0 then
				.ph_fname_loop:
				if s_off >=u s_len then
					goto .ph_err
				end
				t0 = mem8[s_src + s_off]
				s_off += 1
				if t0 ~= 0 then
					goto .ph_fname_loop
				end
			end

			// Optional FCOMMENT: NUL-terminated string
			t0 = s_flg
			t0 &= FLAG_FCOMMENT
			if t0 ~= 0 then
				.ph_fcomment_loop:
				if s_off >=u s_len then
					goto .ph_err
				end
				t0 = mem8[s_src + s_off]
				s_off += 1
				if t0 ~= 0 then
					goto .ph_fcomment_loop
				end
			end

			// Optional FHCRC: low 16 bits of IEEE CRC32 over header bytes [0..s_off)
			t0 = s_flg
			t0 &= FLAG_FHCRC
			if t0 ~= 0 then
				t1 = s_len
				t1 -= s_off
				if t1 <u 2 then
					goto .ph_err
				end
				a0 = s_src
				a1 = s_off
				invoke crc32.hash
				res:32 &= 0xffff
				t0 = mem8[s_src + s_off]
				s_off += 1
				t1 = mem8[s_src + s_off]
				t1 <<= 8
				t0 |= t1
				if res:32 ~= t0:32 then
					goto .ph_err
				end
				s_off += 1
			end

			// Populate output GzipHeader
			t0 = 8
			mem8[s_out + GzipHeader.method] = t0:32
			mem8[s_out + GzipHeader.flags] = s_flg:32
			t0 = mem8[s_src + 8]
			mem8[s_out + GzipHeader.xfl] = t0:32
			t0 = mem8[s_src + 9]
			mem8[s_out + GzipHeader.os] = t0:32

			// 4-byte LE mtime at s_src + 4..7
			t0 = mem8[s_src + 4]
			t1 = mem8[s_src + 5]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[s_src + 6]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[s_src + 7]
			t1:32 <<= 24
			t0:32 |= t1:32
			mem32[s_out + GzipHeader.mtime] = t0:32
			mem64[s_out + GzipHeader.payload_off] = s_off

			res = 1
			goto .ph_done

			.ph_err:
			res = 0
			.ph_done:
		end
		ret
	end

decompress_scratch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_inoff @ abi.s3, s_outoff @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[16], dst_cap: u64, consumed: u64, has_limit: u64, max_allowed: u64, member_start: u64, hit_bomb: u64, win_ptr: u64, st: u8[1200]), align 16
			if a0 == 0 then
				goto .db_invalid
			end

			s_src = mem64[a0 + GzipDecompressOpts.src]
			s_slen = mem64[a0 + GzipDecompressOpts.src_len]
			s_dst = mem64[a0 + GzipDecompressOpts.dst]
			a3 = mem64[a0 + GzipDecompressOpts.dst_cap]
			t0 = mem64[a0 + GzipDecompressOpts.win32k]
			mem64[stack + frame.win_ptr] = t0
			a1 = mem32[a0 + GzipDecompressOpts.max_ratio]

			if s_src == 0 then
				goto .db_invalid
			end
			if t0 == 0 then
				goto .db_invalid
			end
			if s_slen <u 18 then
				goto .db_invalid
			end
			if a3 ~= 0 then
				if s_dst == 0 then
					goto .db_invalid
				end
			end
			t0 = s_src
			t0 += s_slen
			if t0 <u s_src then
				goto .db_invalid
			end
			t0 = s_dst
			t0 += a3
			if t0 <u s_dst then
				goto .db_invalid
			end

			mem64[stack + frame.dst_cap] = a3
			t0 = 0
			mem64[stack + frame.has_limit] = t0
			mem64[stack + frame.max_allowed] = t0

			// Exact 64-bit unsigned src_len * max_ratio overflow check (max_ratio is u32)
			a1 <<= 32
			a1 >>= 32
			if a1 ~= 0 then
				t0 = s_slen
				t0 >>= 32               // hi = src_len >> 32
				t0 *= a1                // p_hi = hi * max_ratio (cannot overflow u64)
				t1 = t0
				t1 >>= 32
				if t1 == 0 then
					t0 <<= 32           // p_hi << 32
					t1 = s_slen
					t1 <<= 32
					t1 >>= 32           // lo = src_len & 0xffffffff
					t1 *= a1            // p_lo = lo * max_ratio
					a0 = t0
					a0 += t1            // sum = (p_hi << 32) + p_lo
					if a0 >=u t1 then
						mem64[stack + frame.max_allowed] = a0
						t0 = 1
						mem64[stack + frame.has_limit] = t0
					end
				end
			end

			s_inoff = 0
			s_outoff = 0

			// RFC 1952 §2.2 concatenated GZIP member loop
			.db_member_loop:
			if s_inoff >=u s_slen then
				r0 = s_outoff
				goto .db_done
			end

			t0 = s_slen
			t0 -= s_inoff
			if t0 <u 18 then
				goto .db_invalid
			end

			// Parse and validate RFC 1952 header for this member
			a0 = s_src
			a0 += s_inoff
			a1 = t0
			addr_stack @a2, frame.hdr
			invoke parse_header
			if r0 == 0 then
				goto .db_invalid
			end

			// Ensure at least 8 bytes remain for member trailer after header
			t0 = mem64[stack + frame.hdr + GzipHeader.payload_off]
			t1 = s_slen
			t1 -= s_inoff
			t1 -= 8
			if t0 >u t1 then
				goto .db_invalid
			end

			s_inoff += t0
			mem64[stack + frame.member_start] = s_outoff

			// Initialize raw DEFLATE stream for this member
			addr_stack @a0, frame.st
			a1 = mem64[stack + frame.win_ptr]
			invoke deflate.stream_init
			if r0 ~= 1 then
				goto .db_invalid
			end

			.db_step_loop:
			// Compute available output capacity and whether bomb cap is tighter than dst_cap
			a2 = mem64[stack + frame.dst_cap]
			a2 -= s_outoff
			t0 = 0
			mem64[stack + frame.hit_bomb] = t0
			t0 = mem64[stack + frame.has_limit]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.max_allowed]
				if s_outoff >u t1 then
					goto .db_bomb
				end
				t1 -= s_outoff
				if t1 <=u a2 then
					a2 = t1
					t0 = 1
					mem64[stack + frame.hit_bomb] = t0
				end
			end

			t0 = a2
			addr_stack @t1, frame.consumed
			addr_stack @a0, frame.st
			a1 = s_src
			a1 += s_inoff
			a2 = s_slen
			a2 -= 8
			a2 -= s_inoff
			a3 = s_dst
			a3 += s_outoff
			if_abi win64_x64
				sub rsp, 48
				mov [rsp + 32], @t0
				mov [rsp + 40], @t1
				call deflate.stream_step
				add rsp, 48
			elseif_arch x86_64
				mov r8, @t0
				mov r9, @t1
				call deflate.stream_step
			elseif_arch aarch64
				mov x4, @t0
				mov x5, @t1
				bl deflate.stream_step
			end

			// Preserve (produced=r0, status=r1) across register reuse
			a3 = r1
			a2 = r0
			t0 = mem64[stack + frame.consumed]
			s_inoff += t0
			s_outoff += a2

			t0 = deflate.DEFLATE_STREAM_ERR
			if a3 == t0 then
				goto .db_invalid
			end
			if a3 == deflate.DEFLATE_STREAM_DONE then
				goto .db_member_trailer
			end
			if a3 == deflate.DEFLATE_STREAM_NEED_IN then
				goto .db_invalid
			end
			if a3 == deflate.DEFLATE_STREAM_NEED_OUT then
				t0 = mem64[stack + frame.hit_bomb]
				if t0 ~= 0 then
					goto .db_bomb
				end
				goto .db_overflow
			end
			goto .db_invalid

			.db_member_trailer:
			// Verify member output fits within max_allowed
			t0 = mem64[stack + frame.has_limit]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.max_allowed]
				if s_outoff >u t1 then
					goto .db_bomb
				end
			end

			// Ensure 8-byte trailer is present
			t0 = s_slen
			t0 -= s_inoff
			if t0 <u 8 then
				goto .db_invalid
			end

			// Verify IEEE CRC32 of this member's decompressed bytes
			t0 = mem64[stack + frame.member_start]
			a0 = s_dst
			a0 += t0
			a1 = s_outoff
			a1 -= t0
			invoke crc32.hash

			a1 = s_src
			a1 += s_inoff
			t0 = mem8[a1]
			t1 = mem8[a1 + 1]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[a1 + 2]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[a1 + 3]
			t1:32 <<= 24
			t0:32 |= t1:32
			if r0:32 ~= t0:32 then
				goto .db_invalid
			end

			// Verify ISIZE == member_out_len mod 2^32
			t0 = mem8[a1 + 4]
			t1 = mem8[a1 + 5]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[a1 + 6]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[a1 + 7]
			t1:32 <<= 24
			t0:32 |= t1:32
			a0 = s_outoff
			a2 = mem64[stack + frame.member_start]
			a0 -= a2
			if a0:32 ~= t0:32 then
				goto .db_invalid
			end

			s_inoff += 8
			goto .db_member_loop

			.db_bomb:
			r0 = ERR_BOMB
			goto .db_done

			.db_overflow:
			r0 = ERR_OVERFLOW
			goto .db_done

			.db_invalid:
			r0 = ERR_INVALID
			.db_done:
		end
		ret
	end

decompress_bounded:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if_abi win64_x64
			mov @t1, [rsp + 40]
		elseif_arch x86_64
			mov @t1, r8
		elseif_arch aarch64
			mov @t1, x4
		end

		frame save abi.lr, locals(opts: u8[48]), align 16
			mem64[stack + frame.opts + GzipDecompressOpts.src] = a0
			mem64[stack + frame.opts + GzipDecompressOpts.src_len] = a1
			mem64[stack + frame.opts + GzipDecompressOpts.dst] = a2
			mem64[stack + frame.opts + GzipDecompressOpts.dst_cap] = a3
			mem32[stack + frame.opts + GzipDecompressOpts.max_ratio] = t1:32
			t0 = 0
			mem32[stack + frame.opts + GzipDecompressOpts._pad] = t0:32
			addr_stack @a0, frame.opts

			// Reserve 32 KiB window on stack (probing every 4 KiB guard page downward on Win64!)
			if_abi win64_x64
				mov @t0, rsp
				mov @t1, 8
				.probe_dec_x64:
				sub @t0, 4096
				mov byte [@t0], 0
				sub @t1, 1
				jnz .probe_dec_x64
				sub rsp, 32768
				mov @t0, rsp
			elseif_abi win64_a64
				mov @t0, sp
				mov @t1, #8
				.probe_dec_a64:
				sub @t0, @t0, #4096
				str xzr, [@t0]
				subs @t1, @t1, #1
				b.ne .probe_dec_a64
				sub sp, sp, #32768
				mov @t0, sp
			elseif_arch x86
				sub rsp, 32768
				mov @t0, rsp
			elseif_arch aarch64
				sub sp, sp, #32768
				mov @t0, sp
			end
			mem64[a0 + GzipDecompressOpts.win32k] = t0
			invoke decompress_scratch
			if_arch x86
				add rsp, 32768
			elseif_arch aarch64
				add sp, sp, #32768
			end
		end
		ret
	end

decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, locals(opts: u8[48]), align 16
			mem64[stack + frame.opts + GzipDecompressOpts.src] = a0
			mem64[stack + frame.opts + GzipDecompressOpts.src_len] = a1
			mem64[stack + frame.opts + GzipDecompressOpts.dst] = a2
			mem64[stack + frame.opts + GzipDecompressOpts.dst_cap] = a3
			t0 = 0
			mem32[stack + frame.opts + GzipDecompressOpts.max_ratio] = t0:32
			mem32[stack + frame.opts + GzipDecompressOpts._pad] = t0:32
			addr_stack @a0, frame.opts

			// Reserve 32 KiB window on stack (probing every 4 KiB guard page downward on Win64!)
			if_abi win64_x64
				mov @t0, rsp
				mov @t1, 8
				.probe_d_x64:
				sub @t0, 4096
				mov byte [@t0], 0
				sub @t1, 1
				jnz .probe_d_x64
				sub rsp, 32768
				mov @t0, rsp
			elseif_abi win64_a64
				mov @t0, sp
				mov @t1, #8
				.probe_d_a64:
				sub @t0, @t0, #4096
				str xzr, [@t0]
				subs @t1, @t1, #1
				b.ne .probe_d_a64
				sub sp, sp, #32768
				mov @t0, sp
			elseif_arch x86
				sub rsp, 32768
				mov @t0, rsp
			elseif_arch aarch64
				sub sp, sp, #32768
				mov @t0, sp
			end
			mem64[a0 + GzipDecompressOpts.win32k] = t0
			invoke decompress_scratch
			if_arch x86
				add rsp, 32768
			elseif_arch aarch64
				add sp, sp, #32768
			end
		end
		ret
	end

compress_scratch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_clen @ abi.s3, s_os @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				goto .co_invalid
			end

			s_src = mem64[a0 + GzipCompressOpts.src]
			s_slen = mem64[a0 + GzipCompressOpts.src_len]
			s_dst = mem64[a0 + GzipCompressOpts.dst]
			a3 = mem64[a0 + GzipCompressOpts.dst_cap]
			t1 = mem64[a0 + GzipCompressOpts.scratch]
			s_os = mem8[a0 + GzipCompressOpts.os_byte]

			if s_dst == 0 then
				goto .co_invalid
			end
			if t1 == 0 then
				goto .co_invalid
			end
			if s_slen ~= 0 then
				if s_src == 0 then
					goto .co_invalid
				end
			end
			if a3 <u 18 then
				goto .co_overflow
			end

			// Emit 10-byte RFC 1952 header
			t0 = 0x1f
			mem8[s_dst] = t0:32
			t0 = 0x8b
			mem8[s_dst + 1] = t0:32
			t0 = 8
			mem8[s_dst + 2] = t0:32
			t0 = 0
			mem8[s_dst + 3] = t0:32
			mem32[s_dst + 4] = t0:32
			mem8[s_dst + 8] = t0:32
			mem8[s_dst + 9] = s_os:32

			// Compress raw DEFLATE payload into dst + 10 (cap = dst_cap - 18)
			a0 = s_src
			a1 = s_slen
			a2 = s_dst
			a2 += 10
			a3 -= 18
			if_abi win64_x64
				sub rsp, 48
				mov [rsp + 32], @t1
				call deflate.compress
				add rsp, 48
			elseif_arch x86_64
				mov r8, @t1
				call deflate.compress
			elseif_arch aarch64
				mov x4, @t1
				bl deflate.compress
			end
			if r1 == 0 then
				goto .co_overflow
			end
			s_clen = r0

			// Compute IEEE CRC32 of original input
			a0 = s_src
			a1 = s_slen
			invoke crc32.hash

			// Write 4-byte LE CRC32 and 4-byte LE ISIZE at dst + 10 + s_clen
			a1 = s_dst
			a1 += 10
			a1 += s_clen
			mem8[a1] = r0:32
			t0:32 = r0:32
			t0:32 >>= 8
			mem8[a1 + 1] = t0:32
			t0:32 = r0:32
			t0:32 >>= 16
			mem8[a1 + 2] = t0:32
			t0:32 = r0:32
			t0:32 >>= 24
			mem8[a1 + 3] = t0:32

			mem8[a1 + 4] = s_slen:32
			t0:32 = s_slen:32
			t0:32 >>= 8
			mem8[a1 + 5] = t0:32
			t0:32 = s_slen:32
			t0:32 >>= 16
			mem8[a1 + 6] = t0:32
			t0:32 = s_slen:32
			t0:32 >>= 24
			mem8[a1 + 7] = t0:32

			r0 = s_clen
			r0 += 18
			goto .co_done

			.co_overflow:
			r0 = ERR_OVERFLOW
			goto .co_done

			.co_invalid:
			r0 = ERR_INVALID
			.co_done:
		end
		ret
	end

compress_with_os:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if_abi win64_x64
			mov @t1, [rsp + 40]
		elseif_arch x86_64
			mov @t1, r8
		elseif_arch aarch64
			mov @t1, x4
		end

		frame save abi.lr, locals(opts: u8[48]), align 16
			mem64[stack + frame.opts + GzipCompressOpts.src] = a0
			mem64[stack + frame.opts + GzipCompressOpts.src_len] = a1
			mem64[stack + frame.opts + GzipCompressOpts.dst] = a2
			mem64[stack + frame.opts + GzipCompressOpts.dst_cap] = a3
			mem8[stack + frame.opts + GzipCompressOpts.os_byte] = t1:32
			t0 = 0
			mem8[stack + frame.opts + GzipCompressOpts._pad0] = t0:32
			mem16[stack + frame.opts + GzipCompressOpts._pad1] = t0:32
			mem32[stack + frame.opts + GzipCompressOpts._pad2] = t0:32
			addr_stack @a0, frame.opts

			// Reserve 8 KiB deflate scratch on stack (probing every 4 KiB guard page downward on Win64!)
			if_abi win64_x64
				mov @t0, rsp
				mov @t1, 2
				.probe_cmp_x64:
				sub @t0, 4096
				mov byte [@t0], 0
				sub @t1, 1
				jnz .probe_cmp_x64
				sub rsp, 8192
				mov @t0, rsp
			elseif_abi win64_a64
				mov @t0, sp
				mov @t1, #2
				.probe_cmp_a64:
				sub @t0, @t0, #4096
				str xzr, [@t0]
				subs @t1, @t1, #1
				b.ne .probe_cmp_a64
				sub sp, sp, #8192
				mov @t0, sp
			elseif_arch x86
				sub rsp, 8192
				mov @t0, rsp
			elseif_arch aarch64
				sub sp, sp, #8192
				mov @t0, sp
			end
			mem64[a0 + GzipCompressOpts.scratch] = t0
			invoke compress_scratch
			if_arch x86
				add rsp, 8192
			elseif_arch aarch64
				add sp, sp, #8192
			end
		end
		ret
	end

compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, locals(opts: u8[48]), align 16
			mem64[stack + frame.opts + GzipCompressOpts.src] = a0
			mem64[stack + frame.opts + GzipCompressOpts.src_len] = a1
			mem64[stack + frame.opts + GzipCompressOpts.dst] = a2
			mem64[stack + frame.opts + GzipCompressOpts.dst_cap] = a3
			t0 = OS_UNKNOWN
			mem8[stack + frame.opts + GzipCompressOpts.os_byte] = t0:32
			t0 = 0
			mem8[stack + frame.opts + GzipCompressOpts._pad0] = t0:32
			mem16[stack + frame.opts + GzipCompressOpts._pad1] = t0:32
			mem32[stack + frame.opts + GzipCompressOpts._pad2] = t0:32
			addr_stack @a0, frame.opts

			// Reserve 8 KiB deflate scratch on stack (probing every 4 KiB guard page downward on Win64!)
			if_abi win64_x64
				mov @t0, rsp
				mov @t1, 2
				.probe_c_x64:
				sub @t0, 4096
				mov byte [@t0], 0
				sub @t1, 1
				jnz .probe_c_x64
				sub rsp, 8192
				mov @t0, rsp
			elseif_abi win64_a64
				mov @t0, sp
				mov @t1, #2
				.probe_c_a64:
				sub @t0, @t0, #4096
				str xzr, [@t0]
				subs @t1, @t1, #1
				b.ne .probe_c_a64
				sub sp, sp, #8192
				mov @t0, sp
			elseif_arch x86
				sub rsp, 8192
				mov @t0, rsp
			elseif_arch aarch64
				sub sp, sp, #8192
				mov @t0, sp
			end
			mem64[a0 + GzipCompressOpts.scratch] = t0
			invoke compress_scratch
			if_arch x86
				add rsp, 8192
			elseif_arch aarch64
				add sp, sp, #8192
			end
		end
		ret
	end
end
