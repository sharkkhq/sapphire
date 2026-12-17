// std/compress/snappy.asm — Layer 1: Google Snappy Raw Block & Framing Format Codec (6-ABI Portable)
// Dependencies: std/hash/crc32c.asm (freestanding, caller-owned 16 KiB scratch, zero global state)
// Regions: text

module_version 1, 0, 0

import "std/hash/crc32c.asm" as crc32c

SCRATCH_BYTES    = 16384     // 4096 * u32 hash table
MAX_CHUNK_BYTES  = 65536
MASK_DELTA       = 0xA282EAD8

CHUNK_COMPRESSED   = 0x00
CHUNK_UNCOMPRESSED = 0x01
CHUNK_PADDING      = 0xFE
CHUNK_STREAM_ID    = 0xFF

// ---- 6-ABI Snappy Compression Descriptor (40 bytes) ----
struct SnappyParams, layout=c
	src:     u64
	src_len: u64
	dst:     u64
	dst_cap: u64
	scratch: u64
end
assert SnappyParams.src == 0
assert SnappyParams.src_len == 8
assert SnappyParams.dst == 16
assert SnappyParams.dst_cap == 24
assert SnappyParams.scratch == 32
assert SnappyParams.SIZE == 40

// hydro: function compress_bound(src_len: usize): usize
contract compress_bound
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function uncompressed_length(src: *const u8, src_len: usize): (usize, bool)
contract uncompressed_length
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress(p: *const SnappyParams): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract decompress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function frame_compress(p: *const SnappyParams): (usize, bool)
contract frame_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function frame_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract frame_decompress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _emit_literals
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16

compress_bound:
	do
		let src_len @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp = src_len
		tmp >>= 2
		res := src_len
		res += tmp
		res += 32
		ret
	end

// uncompressed_length(src: *const u8, src_len: usize) -> (u_len, ok)
uncompressed_length:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			goto .ul_err
		end
		if a1 == 0 then
			goto .ul_err
		end
		a2 = 0
		a3 = 1
		.ul_loop:
		if a1 == 0 then
			goto .ul_err
		end
		t0 = mem8[a0]
		a0 += 1
		a1 -= 1
		t1 = a3
		t1 >>= 28
		if t1 ~= 0 then
			if t0 >=u 16 then
				goto .ul_err
			end
		end
		t1 = t0
		t1 &= 0x7f
		t1 *= a3
		a2 |= t1
		t1 = t0
		t1 &= 0x80
		if t1 == 0 then
			r0 = a2
			r1 = 1
			ret
		end
		a3 <<= 7
		t1 = a3
		t1 >>= 35
		if t1 ~= 0 then
			goto .ul_err
		end
		goto .ul_loop

		.ul_err:
		r0 = 0
		r1 = 0
		ret
	end

// _emit_literals(lit_src, lit_len, op, oend) -> (new_op, ok)
_emit_literals:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a1 == 0 then
			r0 = a2
			r1 = 1
			ret
		end

		t0 = a1
		t0 -= 1
		if t0 <u 60 then
			if a2 >=u a3 then
				goto .el_err
			end
			t0 <<= 2
			mem8[a2] = t0:32
			a2 += 1
		elseif t0 <u 256 then
			t1 = a3
			t1 -= a2
			if t1 <u 2 then
				goto .el_err
			end
			t1 = 240
			mem8[a2] = t1:32
			mem8[a2 + 1] = t0:32
			a2 += 2
		else
			t1 = t0
			t1 >>= 16
			if t1 == 0 then
				t1 = a3
				t1 -= a2
				if t1 <u 3 then
					goto .el_err
				end
				t1 = 244
				mem8[a2] = t1:32
				mem16[a2 + 1] = t0:32
				a2 += 3
			else
				t1 = t0
				t1 >>= 24
				if t1 == 0 then
					t1 = a3
					t1 -= a2
					if t1 <u 4 then
						goto .el_err
					end
					t1 = 248
					mem8[a2] = t1:32
					mem16[a2 + 1] = t0:32
					t0 >>= 16
					mem8[a2 + 3] = t0:32
					a2 += 4
				else
					t1 = a3
					t1 -= a2
					if t1 <u 5 then
						goto .el_err
					end
					t1 = 252
					mem8[a2] = t1:32
					mem32[a2 + 1] = t0:32
					a2 += 5
				end
			end
		end

		// Bounds check literal bytes
		t0 = a3
		t0 -= a2
		if a1 >u t0 then
			goto .el_err
		end
		while a1 >=u 8 do
			t0 = mem64[a0]
			mem64[a2] = t0
			a0 += 8
			a2 += 8
			a1 -= 8
		end
		while a1 ~= 0 do
			t0 = mem8[a0]
			mem8[a2] = t0:32
			a0 += 1
			a2 += 1
			a1 -= 1
		end
		r0 = a2
		r1 = 1
		ret

		.el_err:
		r0 = 0
		r1 = 0
		ret
	end

// compress(p: *const SnappyParams) -> (out_len, ok)
compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_ip @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_scr @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_len: u64, dst_base: u64, anchor: u64, ip_limit: u64, match_off: u64, match_len: u64), align 16
			if a0 == 0 then
				goto .sc_err
			end
			s_scr = mem64[a0 + SnappyParams.scratch]
			s_src = mem64[a0 + SnappyParams.src]
			a1 = mem64[a0 + SnappyParams.src_len]
			s_op = mem64[a0 + SnappyParams.dst]
			a2 = mem64[a0 + SnappyParams.dst_cap]

			if s_op == 0 then
				goto .sc_err
			end
			t0 = a1
			t0 >>= 32
			if t0 ~= 0 then
				goto .sc_err
			end
			s_oend = s_op
			s_oend += a2
			if s_oend <u s_op then
				goto .sc_err
			end
			mem64[stack + frame.dst_base] = s_op
			mem64[stack + frame.src_len] = a1

			// Emit uncompressed length varint32
			a3 = a1
			.sc_varint:
			if s_op >=u s_oend then
				goto .sc_err
			end
			if a3 <u 128 then
				mem8[s_op] = a3:32
				s_op += 1
			else
				t0 = a3
				t0 &= 0x7f
				t0 |= 0x80
				mem8[s_op] = t0:32
				s_op += 1
				a3 >>= 7
				goto .sc_varint
			end

			// Empty input -> done after 1-byte varint 0x00
			if a1 == 0 then
				r0 = 1
				r1 = 1
				goto .sc_ret
			end
			if s_src == 0 then
				goto .sc_err
			end
			if s_scr == 0 then
				goto .sc_err
			end

			// Zero 16 KiB hash table (2048 qwords)
			t0 = 0
			mem64[stack + frame.anchor] = t0
			t1 = 2048
			a0 = s_scr
			while t1 ~= 0 do
				mem64[a0] = t0
				a0 += 8
				t1 -= 1
			end

			if a1 <u 15 then
				goto .sc_tail
			end

			t0 = a1
			t0 -= 4
			mem64[stack + frame.ip_limit] = t0

			// Hash position 0, start at ip = 1
			a0 = mem32[s_src]
			movi @t1, 0x1e35a7bd
			a0:32 *= t1:32
			a0:32 >>= 20
			t0 = 0
			mem32[s_scr + a0 * 4] = t0:32

			s_ip = 1
			a3 = 0

			.sc_loop:
			t0 = mem64[stack + frame.ip_limit]
			if s_ip >u t0 then
				goto .sc_tail
			end

			a0 = mem32[s_src + s_ip]
			movi @t1, 0x1e35a7bd
			a1:32 = a0:32
			a1:32 *= t1:32
			a1:32 >>= 20
			a2 = mem32[s_scr + a1 * 4]
			mem32[s_scr + a1 * 4] = s_ip:32

			if s_ip <=u a2 then
				goto .sc_miss
			end
			t0 = mem32[s_src + a2]
			if a0:32 ~= t0:32 then
				goto .sc_miss
			end

			// Found match at a2! Compute offset and extend match length
			t0 = s_ip
			t0 -= a2
			mem64[stack + frame.match_off] = t0

			a3 = 4
			a1 = mem64[stack + frame.src_len]
			a1 -= s_ip
			a1 -= 4
			a0 = s_src
			a0 += s_ip
			a0 += 4
			a2 += s_src
			a2 += 4

			while a1 >=u 8 do
				t0 = mem64[a0]
				t1 = mem64[a2]
				if t0 ~= t1 then
					t0 ~= t1
					if_arch aarch64
						rbit @t0, @t0
						clz @t0, @t0
					elseif_arch x86_64
						bsf @t0, @t0
					end
					t0 >>= 3
					a3 += t0
					goto .sc_emit_match
				end
				a0 += 8
				a2 += 8
				a3 += 8
				a1 -= 8
			end
			while a1 ~= 0 do
				t0 = mem8[a0]
				t1 = mem8[a2]
				if t0 ~= t1 then
					goto .sc_emit_match
				end
				a0 += 1
				a2 += 1
				a3 += 1
				a1 -= 1
			end
			goto .sc_emit_match

			.sc_miss:
			a3 += 1
			t0 = a3
			t0 >>= 5
			t0 += 1
			s_ip += t0
			goto .sc_loop

			.sc_emit_match:
			mem64[stack + frame.match_len] = a3

			// Flush pending literals [anchor .. s_ip)
			a1 = s_ip
			t0 = mem64[stack + frame.anchor]
			a1 -= t0
			if a1 ~= 0 then
				a0 = s_src
				a0 += t0
				a2 = s_op
				a3 = s_oend
				invoke _emit_literals
				if r1 == 0 then
					goto .sc_err
				end
				s_op = r0
			end

			// Emit Snappy copy-1 / copy-2 / copy-4 tags for (match_off, match_len)
			a0 = mem64[stack + frame.match_off]
			a1 = mem64[stack + frame.match_len]
			while a1 ~= 0 do
				// Copy-1 if offset < 2048 and 4 <= len <= 11
				if a0 <u 2048 then
					if a1 >=u 4 then
						if a1 <=u 11 then
							t0 = s_oend
							t0 -= s_op
							if t0 <u 2 then
								goto .sc_err
							end
							t0 = a1
							t0 -= 4
							t0 <<= 2
							t1 = a0
							t1 >>= 8
							t1 <<= 5
							t0 |= t1
							t0 |= 1
							mem8[s_op] = t0:32
							mem8[s_op + 1] = a0:32
							s_op += 2
							a1 = 0
							continue
						end
					end
				end

				a2 = a1
				if a2 >u 64 then
					a2 = 64
				end
				t0 = a0
				t0 >>= 16
				if t0 == 0 then
					// Copy-2 (3 bytes)
					t0 = s_oend
					t0 -= s_op
					if t0 <u 3 then
						goto .sc_err
					end
					t0 = a2
					t0 -= 1
					t0 <<= 2
					t0 |= 2
					mem8[s_op] = t0:32
					mem16[s_op + 1] = a0:32
					s_op += 3
				else
					// Copy-4 (5 bytes)
					t0 = s_oend
					t0 -= s_op
					if t0 <u 5 then
						goto .sc_err
					end
					t0 = a2
					t0 -= 1
					t0 <<= 2
					t0 |= 3
					mem8[s_op] = t0:32
					mem32[s_op + 1] = a0:32
					s_op += 5
				end
				a1 -= a2
			end

			t0 = mem64[stack + frame.match_len]
			s_ip += t0
			mem64[stack + frame.anchor] = s_ip
			a3 = 0
			goto .sc_loop

			.sc_tail:
			a1 = mem64[stack + frame.src_len]
			t0 = mem64[stack + frame.anchor]
			a1 -= t0
			if a1 ~= 0 then
				a0 = s_src
				a0 += t0
				a2 = s_op
				a3 = s_oend
				invoke _emit_literals
				if r1 == 0 then
					goto .sc_err
				end
				s_op = r0
			end

			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .sc_ret

			.sc_err:
			r0 = 0
			r1 = 0
			.sc_ret:
		end
		ret
	end

// decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize) -> (out_len, ok)
decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_dst_base @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(u_len: u64), align 16
			if a0 == 0 then
				goto .sd_err
			end
			if a1 == 0 then
				goto .sd_err
			end
			s_ip = a0
			s_iend = a0
			s_iend += a1
			if s_iend <u s_ip then
				goto .sd_err
			end
			s_op = a2
			s_dst_base = a2
			if a3 ~= 0 then
				if a2 == 0 then
					goto .sd_err
				end
			end
			s_oend = a2
			s_oend += a3
			if s_oend <u s_op then
				goto .sd_err
			end

			// Parse uncompressed length varint32
			a0 = 0
			a1 = 1
			.sd_varint:
			if s_ip >=u s_iend then
				goto .sd_err
			end
			t0 = mem8[s_ip]
			s_ip += 1
			t1 = a1
			t1 >>= 28
			if t1 ~= 0 then
				if t0 >=u 16 then
					goto .sd_err
				end
			end
			t1 = t0
			t1 &= 0x7f
			t1 *= a1
			a0 |= t1
			t1 = t0
			t1 &= 0x80
			if t1 ~= 0 then
				a1 <<= 7
				t1 = a1
				t1 >>= 35
				if t1 ~= 0 then
					goto .sd_err
				end
				goto .sd_varint
			end

			// Check dst_cap >= u_len
			t0 = s_oend
			t0 -= s_op
			if a0 >u t0 then
				goto .sd_err
			end
			mem64[stack + frame.u_len] = a0
			// Tight output bound at dst_base + u_len
			s_oend = s_dst_base
			s_oend += a0

			.sd_loop:
			if s_ip >=u s_iend then
				goto .sd_done
			end

			t0 = mem8[s_ip]
			s_ip += 1
			a0 = t0
			a0 &= 3
			if a0 == 0 then
				// Literal
				a1 = t0
				a1 >>= 2
				if a1 <u 60 then
					a1 += 1
				elseif a1 == 60 then
					if s_ip >=u s_iend then
						goto .sd_err
					end
					a1 = mem8[s_ip]
					s_ip += 1
					a1 += 1
				elseif a1 == 61 then
					t0 = s_iend
					t0 -= s_ip
					if t0 <u 2 then
						goto .sd_err
					end
					a1 = mem16[s_ip]
					s_ip += 2
					a1 += 1
				elseif a1 == 62 then
					t0 = s_iend
					t0 -= s_ip
					if t0 <u 3 then
						goto .sd_err
					end
					a1 = mem16[s_ip]
					t1 = mem8[s_ip + 2]
					t1 <<= 16
					a1 |= t1
					s_ip += 3
					a1 += 1
				else
					t0 = s_iend
					t0 -= s_ip
					if t0 <u 4 then
						goto .sd_err
					end
					a1 = mem32[s_ip]
					s_ip += 4
					a1 += 1
				end

				t0 = s_iend
				t0 -= s_ip
				if a1 >u t0 then
					goto .sd_err
				end
				t0 = s_oend
				t0 -= s_op
				if a1 >u t0 then
					goto .sd_err
				end
				while a1 >=u 8 do
					t0 = mem64[s_ip]
					mem64[s_op] = t0
					s_ip += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[s_ip]
					mem8[s_op] = t0:32
					s_ip += 1
					s_op += 1
					a1 -= 1
				end
				goto .sd_loop
			elseif a0 == 1 then
				// Copy-1
				if s_ip >=u s_iend then
					goto .sd_err
				end
				a1 = t0
				a1 >>= 2
				a1 &= 7
				a1 += 4
				a2 = t0
				a2 &= 0xe0
				a2 <<= 3
				t1 = mem8[s_ip]
				s_ip += 1
				a2 |= t1
			elseif a0 == 2 then
				// Copy-2
				a1 = t0
				a1 >>= 2
				a1 += 1
				t0 = s_iend
				t0 -= s_ip
				if t0 <u 2 then
					goto .sd_err
				end
				a2 = mem16[s_ip]
				s_ip += 2
			else
				// Copy-4
				a1 = t0
				a1 >>= 2
				a1 += 1
				t0 = s_iend
				t0 -= s_ip
				if t0 <u 4 then
					goto .sd_err
				end
				a2 = mem32[s_ip]
				s_ip += 4
			end

			// Validate match offset and output space
			if a2 == 0 then
				goto .sd_err
			end
			t0 = s_op
			t0 -= s_dst_base
			if a2 >u t0 then
				goto .sd_err
			end
			t0 = s_oend
			t0 -= s_op
			if a1 >u t0 then
				goto .sd_err
			end

			a3 = s_op
			a3 -= a2
			if a2 >=u 8 then
				while a1 >=u 8 do
					t0 = mem64[a3]
					mem64[s_op] = t0
					a3 += 8
					s_op += 8
					a1 -= 8
				end
			end
			while a1 ~= 0 do
				t0 = mem8[a3]
				mem8[s_op] = t0:32
				a3 += 1
				s_op += 1
				a1 -= 1
			end
			goto .sd_loop

			.sd_done:
			r0 = s_op
			r0 -= s_dst_base
			t0 = mem64[stack + frame.u_len]
			if r0 ~= t0 then
				goto .sd_err
			end
			r1 = 1
			goto .sd_ret

			.sd_err:
			r0 = 0
			r1 = 0
			.sd_ret:
		end
		ret
	end

// frame_compress(p: *const SnappyParams) -> (out_len, ok)
frame_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_rem @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_scr @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_base: u64, blk_len: u64, masked_crc: u64, sub: u8[40]), align 16
			if a0 == 0 then
				goto .sf_err
			end
			s_src = mem64[a0 + SnappyParams.src]
			s_rem = mem64[a0 + SnappyParams.src_len]
			s_op = mem64[a0 + SnappyParams.dst]
			a1 = mem64[a0 + SnappyParams.dst_cap]
			s_scr = mem64[a0 + SnappyParams.scratch]

			if s_op == 0 then
				goto .sf_err
			end
			if s_rem ~= 0 then
				if s_src == 0 then
					goto .sf_err
				end
				if s_scr == 0 then
					goto .sf_err
				end
			end
			s_oend = s_op
			s_oend += a1
			if s_oend <u s_op then
				goto .sf_err
			end
			mem64[stack + frame.dst_base] = s_op

			// Write 10-byte Stream Identifier: FF 06 00 00 "sNaPpY"
			t0 = s_oend
			t0 -= s_op
			if t0 <u 10 then
				goto .sf_err
			end
			movi @t0, 0x000006ff
			mem32[s_op] = t0:32
			movi @t0, 0x50614e73
			mem32[s_op + 4] = t0:32
			movi @t0, 0x5970
			mem16[s_op + 8] = t0:32
			s_op += 10

			while s_rem ~= 0 do
				movi @a2, MAX_CHUNK_BYTES
				if s_rem <u a2 then
					a2 = s_rem
				end
				mem64[stack + frame.blk_len] = a2

				// Compute masked CRC32C of uncompressed chunk
				a0 = s_src
				a1 = a2
				invoke crc32c.hash
				t0:32 = r0:32
				t0:32 >>= 15
				t1:32 = r0:32
				t1:32 <<= 17
				t0:32 |= t1:32
				movi @t1, MASK_DELTA
				t0:32 += t1:32
				mem64[stack + frame.masked_crc] = t0

				// Need at least 8 bytes for chunk header + crc
				t0 = s_oend
				t0 -= s_op
				if t0 <u 8 then
					goto .sf_err
				end

				// Try compressing into s_op + 8
				addr_stack @a0, frame.sub
				mem64[a0 + SnappyParams.src] = s_src
				a2 = mem64[stack + frame.blk_len]
				mem64[a0 + SnappyParams.src_len] = a2
				a3 = s_op
				a3 += 8
				mem64[a0 + SnappyParams.dst] = a3
				t0 = s_oend
				t0 -= a3
				mem64[a0 + SnappyParams.dst_cap] = t0
				mem64[a0 + SnappyParams.scratch] = s_scr
				invoke compress

				t0 = r0
				t1 = r1
				a2 = mem64[stack + frame.blk_len]

				if t1 ~= 0 then
					if t0 <u a2 then
						// Emit Compressed chunk (type 0x00)
						a3 = t0
						a3 += 4
						a1 = CHUNK_COMPRESSED
						mem8[s_op] = a1:32
						mem16[s_op + 1] = a3:32
						a3 >>= 16
						mem8[s_op + 3] = a3:32
						a1 = mem64[stack + frame.masked_crc]
						mem32[s_op + 4] = a1:32
						s_op += 8
						s_op += t0
						s_src += a2
						s_rem -= a2
						continue
					end
				end

				// Emit Uncompressed chunk (type 0x01)
				t0 = s_oend
				t0 -= s_op
				t1 = a2
				t1 += 8
				if t0 <u t1 then
					goto .sf_err
				end
				a3 = a2
				a3 += 4
				a1 = CHUNK_UNCOMPRESSED
				mem8[s_op] = a1:32
				mem16[s_op + 1] = a3:32
				a3 >>= 16
				mem8[s_op + 3] = a3:32
				a1 = mem64[stack + frame.masked_crc]
				mem32[s_op + 4] = a1:32
				s_op += 8
				a0 = s_src
				t1 = a2
				while t1 >=u 8 do
					t0 = mem64[a0]
					mem64[s_op] = t0
					a0 += 8
					s_op += 8
					t1 -= 8
				end
				while t1 ~= 0 do
					t0 = mem8[a0]
					mem8[s_op] = t0:32
					a0 += 1
					s_op += 1
					t1 -= 1
				end
				s_src += a2
				s_rem -= a2
			end

			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .sf_ret

			.sf_err:
			r0 = 0
			r1 = 0
			.sf_ret:
		end
		ret
	end

// frame_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize) -> (out_len, ok)
frame_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_clen @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_base: u64, exp_crc: u64, dec_len: u64), align 16
			if a0 == 0 then
				goto .sfd_err
			end
			if a1 <u 10 then
				goto .sfd_err
			end
			s_ip = a0
			s_iend = a0
			s_iend += a1
			if s_iend <u s_ip then
				goto .sfd_err
			end
			s_op = a2
			mem64[stack + frame.dst_base] = a2
			if a3 ~= 0 then
				if a2 == 0 then
					goto .sfd_err
				end
			end
			s_oend = a2
			s_oend += a3
			if s_oend <u s_op then
				goto .sfd_err
			end

			// Must begin with 10-byte Stream Identifier chunk: FF 06 00 00 "sNaPpY"
			t0 = mem32[s_ip]
			movi @t1, 0x000006ff
			if t0:32 ~= t1:32 then
				goto .sfd_err
			end
			t0 = mem32[s_ip + 4]
			movi @t1, 0x50614e73
			if t0:32 ~= t1:32 then
				goto .sfd_err
			end
			t0 = mem16[s_ip + 8]
			movi @t1, 0x5970
			if t0:32 ~= t1:32 then
				goto .sfd_err
			end
			s_ip += 10

			.sfd_loop:
			if s_ip >=u s_iend then
				goto .sfd_done
			end
			t0 = s_iend
			t0 -= s_ip
			if t0 <u 4 then
				goto .sfd_err
			end

			a0 = mem8[s_ip]
			s_clen = mem16[s_ip + 1]
			t0 = mem8[s_ip + 3]
			t0 <<= 16
			s_clen |= t0
			s_ip += 4

			t0 = s_iend
			t0 -= s_ip
			if s_clen >u t0 then
				goto .sfd_err
			end

			if a0 == CHUNK_STREAM_ID then
				if s_clen ~= 6 then
					goto .sfd_err
				end
				t0 = mem32[s_ip]
				movi @t1, 0x50614e73
				if t0:32 ~= t1:32 then
					goto .sfd_err
				end
				t0 = mem16[s_ip + 4]
				movi @t1, 0x5970
				if t0:32 ~= t1:32 then
					goto .sfd_err
				end
				s_ip += 6
				goto .sfd_loop
			elseif a0 == CHUNK_COMPRESSED then
				if s_clen <u 4 then
					goto .sfd_err
				end
				t0 = mem32[s_ip]
				mem64[stack + frame.exp_crc] = t0
				a0 = s_ip
				a0 += 4
				a1 = s_clen
				a1 -= 4
				a2 = s_op
				a3 = s_oend
				a3 -= s_op
				invoke decompress
				if r1 == 0 then
					goto .sfd_err
				end
				movi @t1, MAX_CHUNK_BYTES
				if r0 >u t1 then
					goto .sfd_err
				end
				mem64[stack + frame.dec_len] = r0

				// Verify masked CRC32C
				a1 = r0
				a0 = s_op
				invoke crc32c.hash
				t0:32 = r0:32
				t0:32 >>= 15
				t1:32 = r0:32
				t1:32 <<= 17
				t0:32 |= t1:32
				movi @t1, MASK_DELTA
				t0:32 += t1:32
				t1 = mem64[stack + frame.exp_crc]
				if t0:32 ~= t1:32 then
					goto .sfd_err
				end
				t0 = mem64[stack + frame.dec_len]
				s_op += t0
				s_ip += s_clen
				goto .sfd_loop
			elseif a0 == CHUNK_UNCOMPRESSED then
				if s_clen <u 4 then
					goto .sfd_err
				end
				a1 = s_clen
				a1 -= 4
				movi @t1, MAX_CHUNK_BYTES
				if a1 >u t1 then
					goto .sfd_err
				end
				t0 = s_oend
				t0 -= s_op
				if a1 >u t0 then
					goto .sfd_err
				end
				t0 = mem32[s_ip]
				mem64[stack + frame.exp_crc] = t0
				mem64[stack + frame.dec_len] = a1

				a0 = s_ip
				a0 += 4
				invoke crc32c.hash
				t0:32 = r0:32
				t0:32 >>= 15
				t1:32 = r0:32
				t1:32 <<= 17
				t0:32 |= t1:32
				movi @t1, MASK_DELTA
				t0:32 += t1:32
				t1 = mem64[stack + frame.exp_crc]
				if t0:32 ~= t1:32 then
					goto .sfd_err
				end

				a0 = s_ip
				a0 += 4
				t1 = mem64[stack + frame.dec_len]
				while t1 >=u 8 do
					t0 = mem64[a0]
					mem64[s_op] = t0
					a0 += 8
					s_op += 8
					t1 -= 8
				end
				while t1 ~= 0 do
					t0 = mem8[a0]
					mem8[s_op] = t0:32
					a0 += 1
					s_op += 1
					t1 -= 1
				end
				s_ip += s_clen
				goto .sfd_loop
			elseif a0 >=u 0x80 then
				// Padding (0xFE) or reserved skippable (0x80..0xFD)
				s_ip += s_clen
				goto .sfd_loop
			else
				// Reserved unskippable (0x02..0x7F)
				goto .sfd_err
			end

			.sfd_done:
			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .sfd_ret

			.sfd_err:
			r0 = 0
			r1 = 0
			.sfd_ret:
		end
		ret
	end
end
