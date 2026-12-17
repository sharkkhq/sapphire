// std/compress/legacy/pkzip_legacy.asm — Layer 1: Classic PKZIP APPNOTE Legacy Methods 1..6
// Methods: 1 (Shrink: LZW 9..13-bit + partial clear), 2..5 (Reduce: Factors 1..4), 6 (Implode: 4K/8K + 2/3 SF trees).
// Dependencies: std/enc/bitstream.asm ONLY (zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

SCRATCH_TOTAL = 81920

// ---- Shrink (Method 1) constants & scratch offsets ----
SHRINK_MAX_CODES = 8192
SHRINK_ESC = 256
SHRINK_FIRST_FREE = 257
SHRINK_FREE = 0xFFFF

OFF_BS = 0
// Shrink arrays (size ~65600)
OFF_SH_PARENT = 64
OFF_SH_SUFFIX = 16448
OFF_SH_FLAGS = 24640
OFF_SH_STACK = 32832
OFF_SH_HEAD = 41024
OFF_SH_NEXT = 49216

// ---- Reduce (Methods 2..5) constants & scratch offsets ----
REDUCE_DLE = 0x90
// s_len[256] at 64, follower[256*32] at 320, trans[256*256] at 8512, hash[4096]*4? No, use 2048*4=8192 at 74048 -> wait 8512+65536=74048, +8192=82240 > 81920; use 1024*4=4096 at 74048 -> 78144 <= 81920!
OFF_RD_SLEN = 64
OFF_RD_FOLL = 320
OFF_RD_TRANS = 8512
OFF_RD_HASH = 74048
RD_HASH_SIZE = 1024
RD_HASH_MASK = 1023

// ---- Implode (Method 6) constants & scratch offsets ----
// Each SF table (256 max syms): counts[17]*2 (34) + offsets[17]*2 (34) + first[17]*4 (68) + ecode[256]*2 (512) + dsym[256]*2 (512) + elen[256] (256) + maxl (4) + nsym (4) = 1424 -> align to 1536
SF_COUNTS = 0
SF_OFFSETS = 36
SF_FIRST = 72
SF_ECODE = 144
SF_DSYM = 656
SF_ELEN = 1168
SF_MAXL = 1424
SF_NSYM = 1428
SF_SIZE = 1536

OFF_IM_LIT_TBL = 64
OFF_IM_LEN_TBL = 1600
OFF_IM_DST_TBL = 3136
OFF_IM_LIT_LEN = 4672
OFF_IM_LEN_LEN = 4928
OFF_IM_DST_LEN = 4992
OFF_IM_LIT_FREQ = 5056
OFF_IM_LEN_FREQ = 6080
OFF_IM_DST_FREQ = 6336
OFF_IM_HASH = 6592
IM_HASH_SIZE = 4096
IM_HASH_MASK = 4095
// Huffman builder work arrays for Implode (max 256 syms -> 512 nodes)
OFF_IM_HWEIGHT = 22976
OFF_IM_HPARENT = 25024
OFF_IM_HDEPTH = 26048
OFF_IM_HACT = 26560

// ============================================================================
// Parameters Struct
// ============================================================================

struct PkzipLegacyParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	flags: u32
	_pad: u32
	orig_len: usize
end

assert PkzipLegacyParams.SIZE == 64
assert PkzipLegacyParams.ALIGN == 8
assert PkzipLegacyParams.src == 0
assert PkzipLegacyParams.src_len == 8
assert PkzipLegacyParams.dst == 16
assert PkzipLegacyParams.dst_cap == 24
assert PkzipLegacyParams.scratch == 32
assert PkzipLegacyParams.scratch_len == 40
assert PkzipLegacyParams.flags == 48
assert PkzipLegacyParams.orig_len == 56

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _shrink_partial_clear
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _reduce_b_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _reduce_write_byte
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract _reduce_read_byte
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract _sf_build_lens
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _sf_build_table
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _sf_write_tree
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract _sf_read_tree
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _sf_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _sf_decode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function scratch_size(): usize
contract scratch_size
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function shrink_compress(p: *const PkzipLegacyParams): (usize, bool)
contract shrink_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function shrink_decompress(p: *const PkzipLegacyParams): (usize, bool)
contract shrink_decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function reduce_compress(p: *const PkzipLegacyParams): (usize, bool)
contract reduce_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function reduce_decompress(p: *const PkzipLegacyParams): (usize, bool)
contract reduce_decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function implode_compress(p: *const PkzipLegacyParams): (usize, bool)
contract implode_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function implode_decompress(p: *const PkzipLegacyParams): (usize, bool)
contract implode_decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// ============================================================================
// Text Region
// ============================================================================

region text, align=16

scratch_size:
	do
		let res @ abi.ret0
		res = 80
		res <<= 10
		ret
	end

// ============================================================================
// Method 1: PKZIP Shrink (LZW 9..13-bit LSB + Partial Leaf-Prune Clear)
// ============================================================================

// _shrink_partial_clear(scratch: *u8)
// Marks all nodes referenced as parent, then frees all unreferenced leaves in 257..8191.
_shrink_partial_clear:
	do
		let sc @ abi.arg0
		let i @ abi.arg1, p @ abi.arg2, lim @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		lim = SHRINK_MAX_CODES
		i = SHRINK_FIRST_FREE
		t0 = 0
		while i <u lim do
			t1 = OFF_SH_FLAGS
			t1 += i
			mem8[sc + t1] = t0
			i += 1
		end

		i = SHRINK_FIRST_FREE
		while i <u lim do
			t1 := i
			t1 <<= 1
			t1 += OFF_SH_PARENT
			p = mem16[sc + t1]
			t0 = SHRINK_FREE
			if p ~= t0 then
				if p >=u SHRINK_FIRST_FREE then
					t1 = OFF_SH_FLAGS
					t1 += p
					t0 = 1
					mem8[sc + t1] = t0
				end
			end
			i += 1
		end

		i = SHRINK_FIRST_FREE
		while i <u lim do
			t1 := i
			t1 <<= 1
			t1 += OFF_SH_PARENT
			p = mem16[sc + t1]
			t0 = SHRINK_FREE
			if p ~= t0 then
				t1 = OFF_SH_FLAGS
				t1 += i
				t0 = mem8[sc + t1]
				if t0 == 0 then
					t1 := i
					t1 <<= 1
					t1 += OFF_SH_PARENT
					t0 = SHRINK_FREE
					mem16[sc + t1] = t0
				end
			end
			i += 1
		end
		ret
	end

shrink_compress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, pos @ abi.s2, prefix @ abi.s3, csize @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_src: u64, l_slen: u64, l_maxc: u64, l_free: u64, l_ok: u64, l_ch: u64), align 16
			p := p_in
			sc = mem64[p + PkzipLegacyParams.scratch]
			invoke scratch_size
			t1 := r0
			t0 = mem64[p + PkzipLegacyParams.scratch_len]
			a0 = mem64[p + PkzipLegacyParams.dst]
			a1 = mem64[p + PkzipLegacyParams.src]
			mem64[stack + frame.l_src] = a1
			a2 = mem64[p + PkzipLegacyParams.src_len]
			mem64[stack + frame.l_slen] = a2

			if sc == 0 then
				r0 = 0
				r1 = 0
			elseif t0 <u t1 then
				r0 = 0
				r1 = 0
			elseif a0 == 0 then
				r0 = 0
				r1 = 0
			elseif a2 == 0 then
				r0 = 0
				r1 = 1
			elseif a1 == 0 then
				r0 = 0
				r1 = 0
			else
				// Init BitWriter at sc + OFF_BS
				a0 := sc
				a1 = mem64[p + PkzipLegacyParams.dst]
				a2 = mem64[p + PkzipLegacyParams.dst_cap]
				invoke bs.writer_init

				// Clear parent[257..8191] = FREE, head[0..4095] = FREE
				t0 = SHRINK_FREE
				a0 = SHRINK_FIRST_FREE
				a1 = SHRINK_MAX_CODES
				while a0 <u a1 do
					t1 := a0
					t1 <<= 1
					t1 += OFF_SH_PARENT
					mem16[sc + t1] = t0
					a0 += 1
				end
				a0 = 0
				a1 = 4096
				while a0 <u a1 do
					t1 := a0
					t1 <<= 1
					a2 = OFF_SH_HEAD
					t1 += a2
					mem16[sc + t1] = t0
					a0 += 1
				end

				csize = 9
				t0 = 511
				mem64[stack + frame.l_maxc] = t0
				t0 = SHRINK_FIRST_FREE
				mem64[stack + frame.l_free] = t0
				t0 = 1
				mem64[stack + frame.l_ok] = t0

				a0 = mem64[stack + frame.l_src]
				prefix = mem8[a0]
				pos = 1
				t1 = mem64[stack + frame.l_slen]
				while pos <u t1 do
					a0 = mem64[stack + frame.l_src]
					a1 = mem8[a0 + pos]
					mem64[stack + frame.l_ch] = a1

					// Hash lookup (prefix, ch)
					a2 := prefix
					a2 <<= 4
					a2 ^= a1
					a2 &= 4095
					a2 <<= 1
					t0 = OFF_SH_HEAD
					a2 += t0
					a3 = mem16[sc + a2]
					t0 = SHRINK_FREE
					while a3 ~= t0 do
						a0 := a3
						a0 <<= 1
						a0 += OFF_SH_PARENT
						a0 = mem16[sc + a0]
						if a0 == prefix then
							a0 = OFF_SH_SUFFIX
							a0 += a3
							a0 = mem8[sc + a0]
							if a0 == a1 then
								break
							end
						end
						a0 := a3
						a0 <<= 1
						a2 = OFF_SH_NEXT
						a0 += a2
						a3 = mem16[sc + a0]
					end

					if a3 ~= t0 then
						prefix := a3
					else
						// Emit prefix using csize bits LSB
						a0 := sc
						a1 := prefix
						a2 := csize
						invoke bs.write_lsb
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end

						// Find next free slot starting at l_free
						a0 = mem64[stack + frame.l_free]
						a1 = SHRINK_MAX_CODES
						t0 = SHRINK_FREE
						while a0 <u a1 do
							t1 := a0
							t1 <<= 1
							t1 += OFF_SH_PARENT
							t1 = mem16[sc + t1]
							if t1 == t0 then
								break
							end
							a0 += 1
						end

						// If dictionary full, emit (256, 2) partial clear and rebuild hash chains!
						if a0 >=u a1 then
							a0 := sc
							a1 = SHRINK_ESC
							a2 := csize
							invoke bs.write_lsb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							a0 := sc
							a1 = 2
							a2 := csize
							invoke bs.write_lsb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							a0 := sc
							invoke _shrink_partial_clear

							// Rebuild hash table from surviving nodes
							t0 = SHRINK_FREE
							a0 = 0
							a1 = 4096
							while a0 <u a1 do
								t1 := a0
								t1 <<= 1
								a2 = OFF_SH_HEAD
								t1 += a2
								mem16[sc + t1] = t0
								a0 += 1
							end
							a0 = SHRINK_FIRST_FREE
							a1 = SHRINK_MAX_CODES
							while a0 <u a1 do
								t1 := a0
								t1 <<= 1
								t1 += OFF_SH_PARENT
								a2 = mem16[sc + t1]
								if a2 ~= t0 then
									t1 = OFF_SH_SUFFIX
									t1 += a0
									a3 = mem8[sc + t1]
									a2 <<= 4
									a2 ^= a3
									a2 &= 4095
									a2 <<= 1
									t1 = OFF_SH_HEAD
									a2 += t1
									a3 = mem16[sc + a2]
									mem16[sc + a2] = a0
									t1 := a0
									t1 <<= 1
									a2 = OFF_SH_NEXT
									t1 += a2
									mem16[sc + t1] = a3
								end
								a0 += 1
							end

							// Re-scan for free slot
							a0 = SHRINK_FIRST_FREE
							while a0 <u a1 do
								t1 := a0
								t1 <<= 1
								t1 += OFF_SH_PARENT
								t1 = mem16[sc + t1]
								if t1 == t0 then
									break
								end
								a0 += 1
							end
						end

						if a0 <u a1 then
							mem64[stack + frame.l_free] = a0
							// Bump code size if a0 > maxc and csize < 13
							t1 = mem64[stack + frame.l_maxc]
							while a0 >u t1 do
								if csize >=u 13 then
									break
								end
								a0 := sc
								a1 = SHRINK_ESC
								a2 := csize
								invoke bs.write_lsb
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								a0 := sc
								a1 = 1
								a2 := csize
								invoke bs.write_lsb
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								csize += 1
								t1 = mem64[stack + frame.l_maxc]
								t1 <<= 1
								t1 |= 1
								mem64[stack + frame.l_maxc] = t1
								a0 = mem64[stack + frame.l_free]
							end
							t0 = mem64[stack + frame.l_ok]
							if t0 == 0 then
								break
							end

							// Insert new entry at slot l_free
							a0 = mem64[stack + frame.l_free]
							t1 := a0
							t1 <<= 1
							t1 += OFF_SH_PARENT
							mem16[sc + t1] = prefix
							a1 = mem64[stack + frame.l_ch]
							t1 = OFF_SH_SUFFIX
							t1 += a0
							mem8[sc + t1] = a1

							// Link into hash chain
							a2 := prefix
							a2 <<= 4
							a2 ^= a1
							a2 &= 4095
							a2 <<= 1
							t1 = OFF_SH_HEAD
							a2 += t1
							a3 = mem16[sc + a2]
							mem16[sc + a2] = a0
							t1 := a0
							t1 <<= 1
							a2 = OFF_SH_NEXT
							t1 += a2
							mem16[sc + t1] = a3

							a0 += 1
							mem64[stack + frame.l_free] = a0
						end

						prefix = mem64[stack + frame.l_ch]
					end
					pos += 1
					t1 = mem64[stack + frame.l_slen]
				end

				t0 = mem64[stack + frame.l_ok]
				if t0 == 0 then
					r0 = 0
					r1 = 0
				else
					// Emit final prefix
					a0 := sc
					a1 := prefix
					a2 := csize
					invoke bs.write_lsb
					if r0 == 0 then
						r0 = 0
						r1 = 0
					else
						a0 := sc
						invoke bs.flush_lsb
						t0 = mem32[sc + bs.BitWriter.overflow]
						if t0 ~= 0 then
							r0 = 0
							r1 = 0
						else
							r1 = 1
						end
					end
				end
			end
		end
		ret
	end

shrink_decompress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, out_pos @ abi.s2, prev @ abi.s3, csize @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_dst: u64, l_olen: u64, l_free: u64, l_first: u64, l_ok: u64, l_code: u64), align 16
			p := p_in
			sc = mem64[p + PkzipLegacyParams.scratch]
			invoke scratch_size
			t1 := r0
			t0 = mem64[p + PkzipLegacyParams.scratch_len]
			a0 = mem64[p + PkzipLegacyParams.orig_len]
			mem64[stack + frame.l_olen] = a0
			a1 = mem64[p + PkzipLegacyParams.dst_cap]
			a2 = mem64[p + PkzipLegacyParams.dst]
			mem64[stack + frame.l_dst] = a2
			a3 = mem64[p + PkzipLegacyParams.src]

			if sc == 0 then
				r0 = 0
				r1 = 0
			elseif t0 <u t1 then
				r0 = 0
				r1 = 0
			elseif a0 >u a1 then
				r0 = 0
				r1 = 0
			elseif a0 == 0 then
				r0 = 0
				r1 = 1
			elseif a2 == 0 then
				r0 = 0
				r1 = 0
			elseif a3 == 0 then
				r0 = 0
				r1 = 0
			else
				a0 := sc
				a1 := a3
				a2 = mem64[p + PkzipLegacyParams.src_len]
				invoke bs.reader_init

				// Clear parent[257..8191] = FREE
				t0 = SHRINK_FREE
				a0 = SHRINK_FIRST_FREE
				a1 = SHRINK_MAX_CODES
				while a0 <u a1 do
					t1 := a0
					t1 <<= 1
					t1 += OFF_SH_PARENT
					mem16[sc + t1] = t0
					a0 += 1
				end

				csize = 9
				t0 = SHRINK_FIRST_FREE
				mem64[stack + frame.l_free] = t0
				t0 = 1
				mem64[stack + frame.l_ok] = t0
				out_pos = 0

				// Read first code (must be literal 0..255; skip any leading escape?)
				a0 := sc
				a1 := csize
				invoke bs.read_lsb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				elseif r0 >=u 256 then
					r0 = 0
					r1 = 0
				else
					prev := r0
					mem64[stack + frame.l_first] = r0
					a0 = mem64[stack + frame.l_dst]
					mem8[a0] = prev
					out_pos = 1

					t1 = mem64[stack + frame.l_olen]
					while out_pos <u t1 do
						a0 := sc
						a1 := csize
						invoke bs.read_lsb
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end

						if r0 == SHRINK_ESC then
							a0 := sc
							a1 := csize
							invoke bs.read_lsb
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							if r0 == 1 then
								if csize >=u 13 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								csize += 1
							elseif r0 == 2 then
								a0 := sc
								invoke _shrink_partial_clear
								t0 = SHRINK_FIRST_FREE
								mem64[stack + frame.l_free] = t0
							else
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
						else
							mem64[stack + frame.l_code] = r0
							t0 := r0
							a0 = SHRINK_MAX_CODES
							if t0 >=u a0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							// Advance l_free to next free slot
							a1 = mem64[stack + frame.l_free]
							t0 = SHRINK_FREE
							while a1 <u a0 do
								t1 := a1
								t1 <<= 1
								t1 += OFF_SH_PARENT
								t1 = mem16[sc + t1]
								if t1 == t0 then
									break
								end
								a1 += 1
							end
							mem64[stack + frame.l_free] = a1

							// Check if code is occupied or KwKwK (code == l_free)
							a2 = 0
							a3 = mem64[stack + frame.l_code]
							if a3 >=u SHRINK_FIRST_FREE then
								t1 := a3
								t1 <<= 1
								t1 += OFF_SH_PARENT
								t1 = mem16[sc + t1]
								if t1 == t0 then
									if a3 ~= a1 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									// KwKwK: push l_first, walk from prev
									t1 = OFF_SH_STACK
									a0 = mem64[stack + frame.l_first]
									mem8[sc + t1] = a0
									a2 = 1
									a3 := prev
								end
							end

							// Unwind chain into OFF_SH_STACK (guard <= 8192)
							a0 = SHRINK_MAX_CODES
							while a3 >=u SHRINK_FIRST_FREE do
								if a2 >=u a0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								t1 = OFF_SH_SUFFIX
								t1 += a3
								t1 = mem8[sc + t1]
								t0 = OFF_SH_STACK
								t0 += a2
								mem8[sc + t0] = t1
								a2 += 1
								t1 := a3
								t1 <<= 1
								t1 += OFF_SH_PARENT
								a3 = mem16[sc + t1]
								t0 = SHRINK_FREE
								if a3 == t0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
							end
							t0 = mem64[stack + frame.l_ok]
							if t0 == 0 then
								break
							end

							// a3 is root literal byte (0..255)
							mem64[stack + frame.l_first] = a3
							t0 = OFF_SH_STACK
							t0 += a2
							mem8[sc + t0] = a3
							a2 += 1

							// Check output bounds
							t0 := out_pos
							t0 += a2
							t1 = mem64[stack + frame.l_olen]
							if t0 >u t1 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							// Pop stack in reverse to dst
							a0 = mem64[stack + frame.l_dst]
							while a2 >u 0 do
								a2 -= 1
								t1 = OFF_SH_STACK
								t1 += a2
								t0 = mem8[sc + t1]
								mem8[a0 + out_pos] = t0
								out_pos += 1
							end

							// Add (prev, l_first) to slot l_free if available
							a1 = mem64[stack + frame.l_free]
							a0 = SHRINK_MAX_CODES
							if a1 <u a0 then
								t1 := a1
								t1 <<= 1
								t1 += OFF_SH_PARENT
								mem16[sc + t1] = prev
								t1 = OFF_SH_SUFFIX
								t1 += a1
								a3 = mem64[stack + frame.l_first]
								mem8[sc + t1] = a3
								a1 += 1
								mem64[stack + frame.l_free] = a1
							end

							prev = mem64[stack + frame.l_code]
						end
						t1 = mem64[stack + frame.l_olen]
					end

					t0 = mem64[stack + frame.l_ok]
					if t0 == 0 then
						r0 = 0
						r1 = 0
					else
						r0 := out_pos
						r1 = 1
					end
				end
			end
		end
		ret
	end

// ============================================================================
// Methods 2..5: PKZIP Reduce (Factors 1..4)
// ============================================================================

// _reduce_b_bits(n: u32) -> bits: u32 (APPNOTE B(N) table for 1..32)
_reduce_b_bits:
	do
		let n @ abi.arg0
		let res @ abi.ret0

		if n <=u 2 then
			res = 1
		elseif n <=u 4 then
			res = 2
		elseif n <=u 8 then
			res = 3
		elseif n <=u 16 then
			res = 4
		else
			res = 5
		end
		ret
	end

// _reduce_write_byte(scratch: *u8, last: u32, cur: u32) -> ok: bool
_reduce_write_byte:
	do
		let sc_in @ abi.arg0, last_in @ abi.arg1, cur_in @ abi.arg2
		let sc @ abi.s0, last @ abi.s1, cur @ abi.s2, slen @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sc := sc_in
			last := last_in
			last &= 0xFF
			cur := cur_in
			cur &= 0xFF

			t0 = OFF_RD_SLEN
			t0 += last
			slen = mem8[sc + t0]
			if slen == 0 then
				a0 := sc
				a1 := cur
				a2 = 8
				invoke bs.write_lsb
			else
				// Search follower[last][0..slen-1]
				idx = 0
				t1 := last
				t1 <<= 5
				t0 = OFF_RD_FOLL
				t1 += t0
				while idx <u slen do
					t0 := t1
					t0 += idx
					t0 = mem8[sc + t0]
					if t0 == cur then
						break
					end
					idx += 1
				end

				if idx <u slen then
					// Write 0 bit, then B(slen)-bit index
					a0 := sc
					a1 = 0
					a2 = 1
					invoke bs.write_lsb
					if res ~= 0 then
						a0 := slen
						invoke _reduce_b_bits
						a2 := res
						a0 := sc
						a1 := idx
						invoke bs.write_lsb
					end
				else
					// Write 1 bit, then 8-bit literal
					a0 := sc
					a1 = 1
					a2 = 1
					invoke bs.write_lsb
					if res ~= 0 then
						a0 := sc
						a1 := cur
						a2 = 8
						invoke bs.write_lsb
					end
				end
			end
		end
		ret
	end

// _reduce_read_byte(scratch: *u8, last: u32) -> (byte: u32, ok: bool)
_reduce_read_byte:
	do
		let sc_in @ abi.arg0, last_in @ abi.arg1
		let sc @ abi.s0, last @ abi.s1, slen @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sc := sc_in
			last := last_in
			last &= 0xFF
			t0 = OFF_RD_SLEN
			t0 += last
			slen = mem8[sc + t0]
			if slen == 0 then
				a0 := sc
				a1 = 8
				invoke bs.read_lsb
			else
				a0 := sc
				a1 = 1
				invoke bs.read_lsb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				elseif r0 ~= 0 then
					a0 := sc
					a1 = 8
					invoke bs.read_lsb
				else
					a0 := slen
					invoke _reduce_b_bits
					a1 := r0
					a0 := sc
					invoke bs.read_lsb
					if r1 == 0 then
						r0 = 0
						r1 = 0
					elseif r0 >=u slen then
						r0 = 0
						r1 = 0
					else
						t0 := last
						t0 <<= 5
						t0 += r0
						a0 = OFF_RD_FOLL
						t0 += a0
						r0 = mem8[sc + t0]
						r1 = 1
					end
				end
			end
		end
		ret
	end

reduce_compress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, pos @ abi.s2, last @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_src: u64, l_slen: u64, l_vbits: u64, l_lmask: u64, l_dmax: u64, l_ok: u64, l_mlen: u64, l_dist: u64), align 16
			p := p_in
			a0 = mem32[p + PkzipLegacyParams.flags]
			if a0 <u 1 then
				r0 = 0
				r1 = 0
			elseif a0 >u 4 then
				r0 = 0
				r1 = 0
			else
				// vbits = 8 - factor, lmask = (1 << vbits) - 1, dmax = ((255 >> vbits) << 8) + 256
				t0 = 8
				t0 -= a0
				mem64[stack + frame.l_vbits] = t0
				t1 = 1
				if_arch x86
					mov rcx, @t0
					shl @t1, cl
				elseif_arch aarch64
					lsl @t1, @t1, @t0
				end
				t1 -= 1
				mem64[stack + frame.l_lmask] = t1
				t1 = 255
				if_arch x86
					mov rcx, @t0
					shr @t1, cl
				elseif_arch aarch64
					lsr @t1, @t1, @t0
				end
				t1 <<= 8
				t1 += 256
				mem64[stack + frame.l_dmax] = t1

				sc = mem64[p + PkzipLegacyParams.scratch]
				invoke scratch_size
				t1 := r0
				t0 = mem64[p + PkzipLegacyParams.scratch_len]
				a0 = mem64[p + PkzipLegacyParams.dst]
				a1 = mem64[p + PkzipLegacyParams.src]
				mem64[stack + frame.l_src] = a1
				a2 = mem64[p + PkzipLegacyParams.src_len]
				mem64[stack + frame.l_slen] = a2

				if sc == 0 then
					r0 = 0
					r1 = 0
				elseif t0 <u t1 then
					r0 = 0
					r1 = 0
				elseif a0 == 0 then
					r0 = 0
					r1 = 0
				elseif a2 >u 0 then
					if a1 == 0 then
						r0 = 0
						r1 = 0
					else
						r1 = 1
					end
				else
					r1 = 1
				end

				if r1 ~= 0 then
					// Init BitWriter
					a0 := sc
					a1 = mem64[p + PkzipLegacyParams.dst]
					a2 = mem64[p + PkzipLegacyParams.dst_cap]
					invoke bs.writer_init

					// Zero transition matrix (65536 bytes)
					i = 0
					t0 = 0
					a1 = 1
					a1 <<= 16
					while i <u a1 do
						t1 = OFF_RD_TRANS
						t1 += i
						mem64[sc + t1] = t0
						i += 8
					end

					// Pass 1: count (prev -> next) transitions on raw src bytes (simple & fast)
					last = 0
					pos = 0
					t1 = mem64[stack + frame.l_slen]
					a0 = mem64[stack + frame.l_src]
					while pos <u t1 do
						a1 = mem8[a0 + pos]
						a2 := last
						a2 <<= 8
						a2 |= a1
						t0 = OFF_RD_TRANS
						a2 += t0
						a3 = mem8[sc + a2]
						if a3 <u 255 then
							a3 += 1
							mem8[sc + a2] = a3
						end
						last := a1
						pos += 1
					end

					// Build follower sets for each byte 0..255 (up to 16 top followers with count >= 2)
					i = 0
					while i <u 256 do
						a0 = 0
						// Pick up to 16 highest-count followers
						while a0 <u 16 do
							a1 = 1
							a2 = 256
							a3 = 0
							while a3 <u 256 do
								t0 := i
								t0 <<= 8
								t0 |= a3
								t1 = OFF_RD_TRANS
								t0 += t1
								t0 = mem8[sc + t0]
								if t0 >u a1 then
									a1 := t0
									a2 := a3
								end
								a3 += 1
							end
							if a2 == 256 then
								break
							end
							// Clear selected transition so it isn't picked again
							t0 := i
							t0 <<= 8
							t0 |= a2
							t1 = OFF_RD_TRANS
							t0 += t1
							t1 = 0
							mem8[sc + t0] = t1

							t0 := i
							t0 <<= 5
							t0 += a0
							t1 = OFF_RD_FOLL
							t0 += t1
							mem8[sc + t0] = a2
							a0 += 1
						end
						t0 = OFF_RD_SLEN
						t0 += i
						mem8[sc + t0] = a0
						i += 1
					end

					// Write follower sets in APPNOTE order: 255 down to 0
					t0 = 1
					mem64[stack + frame.l_ok] = t0
					i = 256
					while i >u 0 do
						i -= 1
						t0 = OFF_RD_SLEN
						t0 += i
						a1 = mem8[sc + t0]
						mem64[stack + frame.l_mlen] = a1
						a0 := sc
						a2 = 6
						invoke bs.write_lsb
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						pos = 0
						t1 = mem64[stack + frame.l_mlen]
						while pos <u t1 do
							t0 := i
							t0 <<= 5
							t0 += pos
							a1 = OFF_RD_FOLL
							t0 += a1
							a1 = mem8[sc + t0]
							a0 := sc
							a2 = 8
							invoke bs.write_lsb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							pos += 1
							t1 = mem64[stack + frame.l_mlen]
						end
						t0 = mem64[stack + frame.l_ok]
						if t0 == 0 then
							break
						end
					end

					t0 = mem64[stack + frame.l_ok]
					if t0 == 0 then
						r0 = 0
						r1 = 0
					else
						// Clear LZ77 hash table
						i = 0
						t0 = -1
						t0 >>= 32
						a1 = RD_HASH_SIZE
						while i <u a1 do
							a0 := i
							a0 <<= 2
							t1 = 1157
							t1 <<= 6
							a0 += t1
							mem32[sc + a0] = t0
							i += 1
						end

						// Pass 2: LZ77 DLE encode + follower-set encode
						last = 0
						pos = 0
						t1 = mem64[stack + frame.l_slen]
						while pos <u t1 do
							a0 = mem64[stack + frame.l_src]
							a3 = 0
							a2 := pos
							a2 += 3
							if a2 <=u t1 then
								t0 = mem8[a0 + pos]
								t0 <<= 4
								a1 := pos
								a1 += 1
								a1 = mem8[a0 + a1]
								t0 ^= a1
								t0 <<= 4
								a1 := pos
								a1 += 2
								a1 = mem8[a0 + a1]
								t0 ^= a1
								t0 &= RD_HASH_MASK
								t0 <<= 2
								a1 = 1157
								a1 <<= 6
								t0 += a1
								a2 = mem32[sc + t0]
								mem32[sc + t0] = pos

								if a2 <u pos then
									a1 := pos
									a1 -= a2
									t0 = mem64[stack + frame.l_dmax]
									if a1 <=u t0 then
										a1 -= 1
										mem64[stack + frame.l_dist] = a1
										// Max match len = lmask + 255 + 3
										t0 = mem64[stack + frame.l_lmask]
										t0 += 258
										i := t1
										i -= pos
										if i >u t0 then
											i := t0
										end
										t0 = 0
										while t0 <u i do
											a1 := a2
											a1 += t0
											a1 = mem8[a0 + a1]
											t1 := pos
											t1 += t0
											t1 = mem8[a0 + t1]
											if a1 ~= t1 then
												break
											end
											t0 += 1
										end
										if t0 >=u 4 then
											a3 := t0
										end
									end
								end
							end

							if a3 >=u 3 then
								mem64[stack + frame.l_mlen] = a3
								// Emit DLE (0x90)
								a0 := sc
								a1 := last
								a2 = REDUCE_DLE
								invoke _reduce_write_byte
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								last = REDUCE_DLE

								// v = (dist_hi << vbits) | len_low
								a3 = mem64[stack + frame.l_mlen]
								a3 -= 3
								t0 = mem64[stack + frame.l_lmask]
								if a3 >=u t0 then
									a2 := t0
								else
									a2 := a3
								end
								a1 = mem64[stack + frame.l_dist]
								a1 >>= 8
								t1 = mem64[stack + frame.l_vbits]
								if_arch x86
									mov rcx, @t1
									shl @a1, cl
								elseif_arch aarch64
									lsl @a1, @a1, @t1
								end
								a2 |= a1
								mem64[stack + frame.l_ok] = a2
								a0 := sc
								a1 := last
								invoke _reduce_write_byte
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								last = mem64[stack + frame.l_ok]
								t0 = 1
								mem64[stack + frame.l_ok] = t0

								// If len - 3 >= lmask, emit extra length byte
								a3 = mem64[stack + frame.l_mlen]
								a3 -= 3
								t0 = mem64[stack + frame.l_lmask]
								if a3 >=u t0 then
									a2 := a3
									a2 -= t0
									mem64[stack + frame.l_ok] = a2
									a0 := sc
									a1 := last
									invoke _reduce_write_byte
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									last = mem64[stack + frame.l_ok]
									t0 = 1
									mem64[stack + frame.l_ok] = t0
								end

								// Emit dist_lo
								a2 = mem64[stack + frame.l_dist]
								a2 &= 0xFF
								mem64[stack + frame.l_ok] = a2
								a0 := sc
								a1 := last
								invoke _reduce_write_byte
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								last = mem64[stack + frame.l_ok]
								t0 = 1
								mem64[stack + frame.l_ok] = t0

								a3 = mem64[stack + frame.l_mlen]
								pos += a3
							else
								a0 = mem64[stack + frame.l_src]
								a2 = mem8[a0 + pos]
								mem64[stack + frame.l_mlen] = a2
								a0 := sc
								a1 := last
								invoke _reduce_write_byte
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								last = mem64[stack + frame.l_mlen]
								if last == REDUCE_DLE then
									a0 := sc
									a1 := last
									a2 = 0
									invoke _reduce_write_byte
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									last = 0
								end
								pos += 1
							end
							t1 = mem64[stack + frame.l_slen]
						end

						t0 = mem64[stack + frame.l_ok]
						if t0 == 0 then
							r0 = 0
							r1 = 0
						else
							a0 := sc
							invoke bs.flush_lsb
							t1 := r0
							t0 = mem32[sc + bs.BitWriter.overflow]
							if t0 ~= 0 then
								r0 = 0
								r1 = 0
							else
								r0 := t1
								r1 = 1
							end
						end
					end
				else
					r0 = 0
					r1 = 0
				end
			end
		end
		ret
	end

reduce_decompress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, out_pos @ abi.s2, last @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_dst: u64, l_olen: u64, l_vbits: u64, l_lmask: u64, l_ok: u64, l_mlen: u64, l_dhi: u64), align 16
			p := p_in
			a0 = mem32[p + PkzipLegacyParams.flags]
			if a0 <u 1 then
				r0 = 0
				r1 = 0
			elseif a0 >u 4 then
				r0 = 0
				r1 = 0
			else
				t0 = 8
				t0 -= a0
				mem64[stack + frame.l_vbits] = t0
				t1 = 1
				if_arch x86
					mov rcx, @t0
					shl @t1, cl
				elseif_arch aarch64
					lsl @t1, @t1, @t0
				end
				t1 -= 1
				mem64[stack + frame.l_lmask] = t1

				sc = mem64[p + PkzipLegacyParams.scratch]
				invoke scratch_size
				t1 := r0
				t0 = mem64[p + PkzipLegacyParams.scratch_len]
				a0 = mem64[p + PkzipLegacyParams.orig_len]
				mem64[stack + frame.l_olen] = a0
				a1 = mem64[p + PkzipLegacyParams.dst_cap]
				a2 = mem64[p + PkzipLegacyParams.dst]
				mem64[stack + frame.l_dst] = a2
				a3 = mem64[p + PkzipLegacyParams.src]

				if sc == 0 then
					r0 = 0
					r1 = 0
				elseif t0 <u t1 then
					r0 = 0
					r1 = 0
				elseif a0 >u a1 then
					r0 = 0
					r1 = 0
				elseif a3 == 0 then
					r0 = 0
					r1 = 0
				elseif a0 >u 0 then
					if a2 == 0 then
						r0 = 0
						r1 = 0
					else
						r1 = 1
					end
				else
					r1 = 1
				end

				if r1 ~= 0 then
					a0 := sc
					a1 := a3
					a2 = mem64[p + PkzipLegacyParams.src_len]
					invoke bs.reader_init

					// Read follower sets 255 down to 0
					t0 = 1
					mem64[stack + frame.l_ok] = t0
					i = 256
					while i >u 0 do
						i -= 1
						a0 := sc
						a1 = 6
						invoke bs.read_lsb
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						if r0 >u 32 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						t0 = OFF_RD_SLEN
						t0 += i
						mem8[sc + t0] = r0
						mem64[stack + frame.l_mlen] = r0

						out_pos = 0
						t1 = mem64[stack + frame.l_mlen]
						while out_pos <u t1 do
							a0 := sc
							a1 = 8
							invoke bs.read_lsb
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							t0 := i
							t0 <<= 5
							t0 += out_pos
							a1 = OFF_RD_FOLL
							t0 += a1
							mem8[sc + t0] = r0
							out_pos += 1
							t1 = mem64[stack + frame.l_mlen]
						end
						t0 = mem64[stack + frame.l_ok]
						if t0 == 0 then
							break
						end
					end

					t0 = mem64[stack + frame.l_ok]
					if t0 == 0 then
						r0 = 0
						r1 = 0
					else
						out_pos = 0
						last = 0
						t1 = mem64[stack + frame.l_olen]
						while out_pos <u t1 do
							a0 := sc
							a1 := last
							invoke _reduce_read_byte
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							last := r0
							if r0 ~= REDUCE_DLE then
								a0 = mem64[stack + frame.l_dst]
								mem8[a0 + out_pos] = last
								out_pos += 1
							else
								a0 := sc
								a1 := last
								invoke _reduce_read_byte
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								last := r0
								if r0 == 0 then
									a0 = mem64[stack + frame.l_dst]
									t0 = REDUCE_DLE
									mem8[a0 + out_pos] = t0
									out_pos += 1
								else
									t0 = mem64[stack + frame.l_lmask]
									a2 := r0
									a2 &= t0
									mem64[stack + frame.l_mlen] = a2

									t1 = mem64[stack + frame.l_vbits]
									t0 := r0
									if_arch x86
										mov rcx, @t1
										shr @t0, cl
									elseif_arch aarch64
										lsr @t0, @t0, @t1
									end
									mem64[stack + frame.l_dhi] = t0

									t0 = mem64[stack + frame.l_lmask]
									if a2 == t0 then
										a0 := sc
										a1 := last
										invoke _reduce_read_byte
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end
										last := r0
										a2 = mem64[stack + frame.l_mlen]
										a2 += r0
										mem64[stack + frame.l_mlen] = a2
									end

									a0 := sc
									a1 := last
									invoke _reduce_read_byte
									if r1 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									last := r0
									a3 = mem64[stack + frame.l_dhi]
									a3 <<= 8
									a3 |= last
									a3 += 1

									// Strict bounds check: dist <= out_pos, out_pos + mlen <= orig_len
									a2 = mem64[stack + frame.l_mlen]
									a2 += 3
									if a3 >u out_pos then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									t0 := out_pos
									t0 += a2
									t1 = mem64[stack + frame.l_olen]
									if t0 >u t1 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									a0 = mem64[stack + frame.l_dst]
									i = 0
									while i <u a2 do
										a1 := out_pos
										a1 -= a3
										t0 = mem8[a0 + a1]
										mem8[a0 + out_pos] = t0
										out_pos += 1
										i += 1
									end
								end
							end
							t1 = mem64[stack + frame.l_olen]
						end

						t0 = mem64[stack + frame.l_ok]
						if t0 == 0 then
							r0 = 0
							r1 = 0
						else
							r0 := out_pos
							r1 = 1
						end
					end
				else
					r0 = 0
					r1 = 0
				end
			end
		end
		ret
	end

// ============================================================================
// Method 6: PKZIP Implode (4K/8K Window + 2 or 3 Shannon-Fano Trees)
// ============================================================================

// _sf_build_lens(scratch: *u8, freqs: *const u32, nsyms: u32, out_lens: *u8)
// Builds length-limited (<= 16, all >= 1) Kraft-exact lengths for nsyms (64 or 256) where all freqs >= 1.
_sf_build_lens:
	do
		let sc_in @ abi.arg0, freq_in @ abi.arg1, nsym_in @ abi.arg2, out_in @ abi.arg3
		let sc @ abi.s0, nact @ abi.s1, nnode @ abi.s2, i @ abi.s3, j @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_out: u64, l_m1: u64, l_m2: u64, l_w1: u64, l_w2: u64), align 16
			sc := sc_in
			mem64[stack + frame.l_out] = out_in
			nact := nsym_in
			nact <<= 32
			nact >>= 32

			i = 0
			while i <u nact do
				t0 := i
				t0 <<= 2
				t0 = mem32[freq_in + t0]
				if t0 == 0 then
					t0 = 1
				end
				a2 := i
				a2 <<= 2
				t1 = OFF_IM_HWEIGHT
				a2 += t1
				mem32[sc + a2] = t0

				a2 := i
				a2 <<= 1
				t1 = OFF_IM_HPARENT
				a2 += t1
				a3 = 0xFFFF
				mem16[sc + a2] = a3
				i += 1
			end

			nnode := nact
			i = 1
			while i <u nact do
				a0 = -1
				a0 >>= 32
				mem64[stack + frame.l_w1] = a0
				mem64[stack + frame.l_w2] = a0
				a0 = 0xFFFF
				mem64[stack + frame.l_m1] = a0
				mem64[stack + frame.l_m2] = a0

				j = 0
				while j <u nnode do
					a0 := j
					a0 <<= 1
					t1 = OFF_IM_HPARENT
					a0 += t1
					a0 = mem16[sc + a0]
					t0 = 0xFFFF
					if a0 == t0 then
						a1 := j
						a1 <<= 2
						t1 = OFF_IM_HWEIGHT
						a1 += t1
						a1 = mem32[sc + a1]

						t0 = mem64[stack + frame.l_w1]
						if a1 <u t0 then
							a2 = mem64[stack + frame.l_m1]
							mem64[stack + frame.l_w2] = t0
							mem64[stack + frame.l_m2] = a2
							mem64[stack + frame.l_w1] = a1
							mem64[stack + frame.l_m1] = j
						else
							t0 = mem64[stack + frame.l_w2]
							if a1 <u t0 then
								mem64[stack + frame.l_w2] = a1
								mem64[stack + frame.l_m2] = j
							end
						end
					end
					j += 1
				end

				a0 = mem64[stack + frame.l_m1]
				a1 = mem64[stack + frame.l_m2]
				t1 = OFF_IM_HPARENT
				a2 := a0
				a2 <<= 1
				a2 += t1
				mem16[sc + a2] = nnode
				a2 := a1
				a2 <<= 1
				a2 += t1
				mem16[sc + a2] = nnode
				a2 := nnode
				a2 <<= 1
				a2 += t1
				a3 = 0xFFFF
				mem16[sc + a2] = a3

				a0 = mem64[stack + frame.l_w1]
				a1 = mem64[stack + frame.l_w2]
				a0 += a1
				a2 := nnode
				a2 <<= 2
				t1 = OFF_IM_HWEIGHT
				a2 += t1
				mem32[sc + a2] = a0

				nnode += 1
				i += 1
			end

			// Depths from root down
			i := nnode
			i -= 1
			t1 = OFF_IM_HDEPTH
			t1 += i
			t0 = 0
			mem8[sc + t1] = t0
			while i >u 0 do
				i -= 1
				a0 := i
				a0 <<= 1
				t1 = OFF_IM_HPARENT
				a0 += t1
				a0 = mem16[sc + a0]
				t1 = OFF_IM_HDEPTH
				t1 += a0
				a1 = mem8[sc + t1]
				a1 += 1
				t1 = OFF_IM_HDEPTH
				t1 += i
				mem8[sc + t1] = a1
			end

			// Clamp depths to 16 and compute Kraft sum scaled to 1 << 16
			a2 = 0
			i = 0
			while i <u nact do
				t1 = OFF_IM_HDEPTH
				t1 += i
				a0 = mem8[sc + t1]
				if a0 >u 16 then
					a0 = 16
					mem8[sc + t1] = a0
				end
				a1 = 16
				a1 -= a0
				t0 = 1
				if_arch x86
					push rcx
					mov rcx, @a1
					shl @t0, cl
					pop rcx
				elseif_arch aarch64
					lsl @t0, @t0, @a1
				end
				a2 += t0
				i += 1
			end

			a3 = 1
			a3 <<= 16
			while a2 >u a3 do
				j = 0
				a0 = 0
				a1 = 0
				i = 0
				while i <u nact do
					t1 = OFF_IM_HDEPTH
					t1 += i
					t0 = mem8[sc + t1]
					if t0 <u 16 then
						if t0 >u a0 then
							a0 := t0
							a1 := i
							j = 1
						end
					end
					i += 1
				end
				if j == 0 then
					break
				end
				a0 += 1
				t1 = OFF_IM_HDEPTH
				t1 += a1
				mem8[sc + t1] = a0
				t0 = 16
				t0 -= a0
				a1 = 1
				if_arch x86
					push rcx
					mov rcx, @t0
					shl @a1, cl
					pop rcx
				elseif_arch aarch64
					lsl @a1, @a1, @t0
				end
				a2 -= a1
			end

			while a2 <u a3 do
				j = 0
				i = 0
				while i <u nact do
					t1 = OFF_IM_HDEPTH
					t1 += i
					a0 = mem8[sc + t1]
					if a0 >u 1 then
						t0 = 16
						t0 -= a0
						a1 = 1
						if_arch x86
							push rcx
							mov rcx, @t0
							shl @a1, cl
							pop rcx
						elseif_arch aarch64
							lsl @a1, @a1, @t0
						end
						t0 := a2
						t0 += a1
						if t0 <=u a3 then
							a0 -= 1
							t1 = OFF_IM_HDEPTH
							t1 += i
							mem8[sc + t1] = a0
							a2 := t0
							j = 1
							break
						end
					end
					i += 1
				end
				if j == 0 then
					break
				end
			end

			a3 = mem64[stack + frame.l_out]
			i = 0
			while i <u nact do
				t1 = OFF_IM_HDEPTH
				t1 += i
				a0 = mem8[sc + t1]
				mem8[a3 + i] = a0
				i += 1
			end
		end
		ret
	end

// _sf_build_table(tbl: *u8, lens: *const u8, nsyms: u32) -> ok: bool
// Builds APPNOTE canonical Shannon-Fano table (lengths 1..16, longest first, descending sym order).
// Stores canonical MSB codes for decoding and bit-reversed LSB codes in SF_ECODE for encoding!
_sf_build_table:
	do
		let tbl_in @ abi.arg0, len_in @ abi.arg1, nsym_in @ abi.arg2
		let tbl @ abi.s0, lens @ abi.s1, nsym @ abi.s2, i @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_inc: u64, l_last: u64, l_off: u64, l_ok: u64), align 16
			tbl := tbl_in
			lens := len_in
			nsym := nsym_in
			nsym <<= 32
			nsym >>= 32
			mem32[tbl + SF_NSYM] = nsym

			// Zero counts[0..16]
			i = 0
			t0 = 0
			while i <=u 16 do
				a0 := i
				a0 <<= 1
				mem16[tbl + a0] = t0
				i += 1
			end

			// Validate & copy lens (must be 1..16)
			t0 = 1
			mem64[stack + frame.l_ok] = t0
			a2 = 0
			i = 0
			while i <u nsym do
				t0 = mem8[lens + i]
				if t0 == 0 then
					t1 = 0
					mem64[stack + frame.l_ok] = t1
					break
				elseif t0 >u 16 then
					t1 = 0
					mem64[stack + frame.l_ok] = t1
					break
				end
				if t0 >u a2 then
					a2 := t0
				end
				t1 = SF_ELEN
				t1 += i
				mem8[tbl + t1] = t0
				a0 := t0
				a0 <<= 1
				a1 = mem16[tbl + a0]
				a1 += 1
				mem16[tbl + a0] = a1
				i += 1
			end

			t0 = mem64[stack + frame.l_ok]
			if t0 ~= 0 then
				mem32[tbl + SF_MAXL] = a2

				// Assign APPNOTE Shannon-Fano codes: walk len = 16 down to 1, sym = nsym-1 down to 0
				code = 0
				t0 = 0
				mem64[stack + frame.l_inc] = t0
				mem64[stack + frame.l_last] = t0
				mem64[stack + frame.l_off] = t0

				i = 16
				while i >=u 1 do
					// Record offsets[i] = l_off, first_code[i] = (code + inc) >> (16 - i) if count > 0
					a0 := i
					a0 <<= 1
					a1 = mem16[tbl + a0]
					t0 = mem64[stack + frame.l_off]
					a0 += SF_OFFSETS
					mem16[tbl + a0] = t0

					if a1 >u 0 then
						a2 = 0
						a3 := nsym
						while a3 >u 0 do
							a3 -= 1
							t0 = mem8[lens + a3]
							if t0 == i then
								t1 = mem64[stack + frame.l_inc]
								code += t1
								t1 = mem64[stack + frame.l_last]
								if i ~= t1 then
									mem64[stack + frame.l_last] = i
									t0 = 16
									t0 -= i
									t1 = 1
									if_arch x86
										push rcx
										mov rcx, @t0
										shl @t1, cl
										pop rcx
									elseif_arch aarch64
										lsl @t1, @t1, @t0
									end
									mem64[stack + frame.l_inc] = t1
								end
								t0 = 1
								t0 <<= 16
								if code >=u t0 then
									t1 = 0
									mem64[stack + frame.l_ok] = t1
									break
								end

								// msb_code = code >> (16 - i)
								t0 = 16
								t0 -= i
								t1 := code
								if_arch x86
									push rcx
									mov rcx, @t0
									shr @t1, cl
									pop rcx
								elseif_arch aarch64
									lsr @t1, @t1, @t0
								end
								a0 := t1

								if a2 == 0 then
									t1 := i
									t1 <<= 2
									t1 += SF_FIRST
									mem32[tbl + t1] = a0
									a2 = 1
								end

								// Store dec_sym[l_off] = a3
								t0 = mem64[stack + frame.l_off]
								t1 := t0
								t1 <<= 1
								t1 += SF_DSYM
								mem16[tbl + t1] = a3
								t0 += 1
								mem64[stack + frame.l_off] = t0

								// Bit-reverse lowest i bits of a0 for LSB writing
								t0 = 0
								t1 = 0
								while t1 <u i do
									t0 <<= 1
									a1 := a0
									a1 &= 1
									t0 |= a1
									a0 >>= 1
									t1 += 1
								end
								t1 := a3
								t1 <<= 1
								t1 += SF_ECODE
								mem16[tbl + t1] = t0
							end
						end
						t0 = mem64[stack + frame.l_ok]
						if t0 == 0 then
							break
						end
					else
						t1 := i
						t1 <<= 2
						t1 += SF_FIRST
						t0 = 0
						mem32[tbl + t1] = t0
					end
					i -= 1
				end

				// Verify total Kraft sum <= 1 << 16
				t0 = mem64[stack + frame.l_ok]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.l_inc]
					code += t1
					t0 = 1
					t0 <<= 16
					if code >u t0 then
						t1 = 0
						mem64[stack + frame.l_ok] = t1
					end
				end
			end
			res = mem64[stack + frame.l_ok]
		end
		ret
	end

// _sf_write_tree(bw: *bs.BitWriter, lens: *const u8, nsyms: u32) -> ok: bool
_sf_write_tree:
	do
		let bw_in @ abi.arg0, len_in @ abi.arg1, nsym_in @ abi.arg2
		let bw @ abi.s0, lens @ abi.s1, nsym @ abi.s2, i @ abi.s3, nbytes @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			bw := bw_in
			lens := len_in
			nsym := nsym_in
			nsym <<= 32
			nsym >>= 32

			// First count RLE bytes
			nbytes = 0
			i = 0
			while i <u nsym do
				t0 = mem8[lens + i]
				t1 = 1
				while t1 <u 16 do
					a0 := i
					a0 += t1
					if a0 >=u nsym then
						break
					end
					a0 = mem8[lens + a0]
					if a0 ~= t0 then
						break
					end
					t1 += 1
				end
				i += t1
				nbytes += 1
			end

			// Write (nbytes - 1) as 8 bits
			a0 := bw
			a1 := nbytes
			a1 -= 1
			a2 = 8
			invoke bs.write_lsb
			if res ~= 0 then
				i = 0
				res = 1
				while i <u nsym do
					t0 = mem8[lens + i]
					t1 = 1
					while t1 <u 16 do
						a0 := i
						a0 += t1
						if a0 >=u nsym then
							break
						end
						a0 = mem8[lens + a0]
						if a0 ~= t0 then
							break
						end
						t1 += 1
					end
					i += t1
					a1 := t1
					a1 -= 1
					a1 <<= 4
					t0 -= 1
					a1 |= t0
					a0 := bw
					a2 = 8
					invoke bs.write_lsb
					if res == 0 then
						break
					end
				end
			end
		end
		ret
	end

// _sf_read_tree(br: *bs.BitReader, lens: *u8, tbl: *u8, nsyms: u32) -> ok: bool
_sf_read_tree:
	do
		let br_in @ abi.arg0, len_in @ abi.arg1, tbl_in @ abi.arg2, nsym_in @ abi.arg3
		let br @ abi.s0, lens @ abi.s1, tbl @ abi.s2, nsym @ abi.s3, pos @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_nb: u64, l_i: u64), align 16
			br := br_in
			lens := len_in
			tbl := tbl_in
			nsym := nsym_in
			nsym <<= 32
			nsym >>= 32

			a0 := br
			a1 = 8
			invoke bs.read_lsb
			if r1 == 0 then
				r0 = 0
			else
				r0 += 1
				mem64[stack + frame.l_nb] = r0
				t0 = 0
				mem64[stack + frame.l_i] = t0
				pos = 0
				r1 = 1
				t1 = mem64[stack + frame.l_nb]
				while t0 <u t1 do
					t0 += 1
					mem64[stack + frame.l_i] = t0

					a0 := br
					a1 = 8
					invoke bs.read_lsb
					if r1 == 0 then
						break
					end
					t0 := r0
					t0 >>= 4
					t0 += 1
					t1 := r0
					t1 &= 0x0F
					t1 += 1
					a0 := pos
					a0 += t0
					if a0 >u nsym then
						r1 = 0
						break
					end
					while t0 >u 0 do
						mem8[lens + pos] = t1
						pos += 1
						t0 -= 1
					end
					t0 = mem64[stack + frame.l_i]
					t1 = mem64[stack + frame.l_nb]
				end

				if r1 == 0 then
					r0 = 0
				elseif pos ~= nsym then
					r0 = 0
				else
					a0 := tbl
					a1 := lens
					a2 := nsym
					invoke _sf_build_table
				end
			end
		end
		ret
	end

// _sf_encode(tbl: *const u8, bw: *bs.BitWriter, sym: u32) -> ok: bool
_sf_encode:
	do
		let tbl_in @ abi.arg0, bw_in @ abi.arg1, sym_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.lr, align 16
			t0 := sym_in
			t0 <<= 32
			t0 >>= 32
			t1 = SF_ELEN
			t1 += t0
			a2 = mem8[tbl_in + t1]
			t1 := t0
			t1 <<= 1
			t1 += SF_ECODE
			t0 = mem16[tbl_in + t1]
			a0 := bw_in
			a1 := t0
			invoke bs.write_lsb
		end
		ret
	end

// _sf_decode(tbl: *const u8, br: *bs.BitReader) -> (sym: u32, ok: bool)
_sf_decode:
	do
		let tbl_in @ abi.arg0, br_in @ abi.arg1
		let tbl @ abi.s0, br @ abi.s1, code @ abi.s2, nb @ abi.s3, maxl @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			tbl := tbl_in
			br := br_in
			maxl = mem32[tbl + SF_MAXL]
			code = 0
			nb = 1
			r0 = 0
			r1 = 0
			while nb <=u maxl do
				a0 := br
				a1 = 1
				invoke bs.read_lsb
				if r1 == 0 then
					r0 = 0
					r1 = 0
					break
				end
				code <<= 1
				code |= r0

				t0 := nb
				t0 <<= 1
				a0 = mem16[tbl + t0]
				if a0 >u 0 then
					t1 := nb
					t1 <<= 2
					t1 += SF_FIRST
					t1 = mem32[tbl + t1]
					if code >=u t1 then
						t0 := code
						t0 -= t1
						if t0 <u a0 then
							t1 := nb
							t1 <<= 1
							t1 += SF_OFFSETS
							t1 = mem16[tbl + t1]
							t1 += t0
							t1 <<= 1
							t1 += SF_DSYM
							r0 = mem16[tbl + t1]
							r1 = 1
							break
						end
					end
				end
				r0 = 0
				r1 = 0
				nb += 1
			end
		end
		ret
	end

implode_compress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, pos @ abi.s2, i @ abi.s3, fl @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_src: u64, l_slen: u64, l_win: u64, l_dlbits: u64, l_minm: u64, l_ok: u64, l_mlen: u64, l_dist: u64), align 16
			p := p_in
			fl = mem32[p + PkzipLegacyParams.flags]
			t0 := fl
			t0 &= 1
			if t0 ~= 0 then
				t0 = 8192
				t1 = 7
			else
				t0 = 4096
				t1 = 6
			end
			mem64[stack + frame.l_win] = t0
			mem64[stack + frame.l_dlbits] = t1

			t0 := fl
			t0 &= 2
			if t0 ~= 0 then
				t0 = 3
			else
				t0 = 2
			end
			mem64[stack + frame.l_minm] = t0

			sc = mem64[p + PkzipLegacyParams.scratch]
			invoke scratch_size
			t1 := r0
			t0 = mem64[p + PkzipLegacyParams.scratch_len]
			a0 = mem64[p + PkzipLegacyParams.dst]
			a1 = mem64[p + PkzipLegacyParams.src]
			mem64[stack + frame.l_src] = a1
			a2 = mem64[p + PkzipLegacyParams.src_len]
			mem64[stack + frame.l_slen] = a2

			if sc == 0 then
				r0 = 0
				r1 = 0
			elseif t0 <u t1 then
				r0 = 0
				r1 = 0
			elseif a0 == 0 then
				r0 = 0
				r1 = 0
			elseif a2 >u 0 then
				if a1 == 0 then
					r0 = 0
					r1 = 0
				else
					r1 = 1
				end
			else
				r1 = 1
			end

			if r1 ~= 0 then
				// Init BitWriter
				a0 := sc
				a1 = mem64[p + PkzipLegacyParams.dst]
				a2 = mem64[p + PkzipLegacyParams.dst_cap]
				invoke bs.writer_init

				// Init all symbol freqs to 1
				i = 0
				t0 = 1
				while i <u 256 do
					a0 := i
					a0 <<= 2
					t1 = OFF_IM_LIT_FREQ
					a0 += t1
					mem32[sc + a0] = t0
					i += 1
				end
				i = 0
				while i <u 64 do
					a0 := i
					a0 <<= 2
					t1 = OFF_IM_LEN_FREQ
					a0 += t1
					mem32[sc + a0] = t0
					a0 := i
					a0 <<= 2
					t1 = OFF_IM_DST_FREQ
					a0 += t1
					mem32[sc + a0] = t0
					i += 1
				end

				// Clear hash table for pass 1
				i = 0
				t0 = -1
				t0 >>= 32
				a1 = IM_HASH_SIZE
				while i <u a1 do
					a0 := i
					a0 <<= 2
					t1 = OFF_IM_HASH
					a0 += t1
					mem32[sc + a0] = t0
					i += 1
				end

				// Pass 1: collect literal, length, distance_hi frequencies
				pos = 0
				t1 = mem64[stack + frame.l_slen]
				while pos <u t1 do
					a0 = mem64[stack + frame.l_src]
					a3 = 0
					a2 := pos
					a2 += 3
					if a2 <=u t1 then
						t0 = mem8[a0 + pos]
						t0 <<= 4
						a1 := pos
						a1 += 1
						a1 = mem8[a0 + a1]
						t0 ^= a1
						t0 <<= 4
						a1 := pos
						a1 += 2
						a1 = mem8[a0 + a1]
						t0 ^= a1
						t0 &= IM_HASH_MASK
						t0 <<= 2
						a1 = OFF_IM_HASH
						t0 += a1
						a2 = mem32[sc + t0]
						mem32[sc + t0] = pos

						if a2 <u pos then
							a1 := pos
							a1 -= a2
							t0 = mem64[stack + frame.l_win]
							if a1 <=u t0 then
								a1 -= 1
								mem64[stack + frame.l_dist] = a1
								// Max match = 63 + 255 + minm
								t0 = mem64[stack + frame.l_minm]
								t0 += 318
								i := t1
								i -= pos
								if i >u t0 then
									i := t0
								end
								t0 = 0
								while t0 <u i do
									a1 := a2
									a1 += t0
									a1 = mem8[a0 + a1]
									t1 := pos
									t1 += t0
									t1 = mem8[a0 + t1]
									if a1 ~= t1 then
										break
									end
									t0 += 1
								end
								a1 = mem64[stack + frame.l_minm]
								if t0 >=u a1 then
									a3 := t0
								end
							end
						end
					end

					if a3 >=u 2 then
						t0 = mem64[stack + frame.l_minm]
						a1 := a3
						a1 -= t0
						if a1 >u 63 then
							a1 = 63
						end
						a1 <<= 2
						t0 = OFF_IM_LEN_FREQ
						a1 += t0
						t0 = mem32[sc + a1]
						t0 += 1
						mem32[sc + a1] = t0

						a1 = mem64[stack + frame.l_dist]
						t0 = mem64[stack + frame.l_dlbits]
						if_arch x86
							mov rcx, @t0
							shr @a1, cl
						elseif_arch aarch64
							lsr @a1, @a1, @t0
						end
						a1 <<= 2
						t0 = OFF_IM_DST_FREQ
						a1 += t0
						t0 = mem32[sc + a1]
						t0 += 1
						mem32[sc + a1] = t0

						pos += a3
					else
						a1 = mem8[a0 + pos]
						a1 <<= 2
						t0 = OFF_IM_LIT_FREQ
						a1 += t0
						t0 = mem32[sc + a1]
						t0 += 1
						mem32[sc + a1] = t0
						pos += 1
					end
					t1 = mem64[stack + frame.l_slen]
				end

				// Build & write Shannon-Fano trees
				t0 = 1
				mem64[stack + frame.l_ok] = t0

				t0 := fl
				t0 &= 2
				if t0 ~= 0 then
					a0 := sc
					a1 := sc
					t1 = OFF_IM_LIT_FREQ
					a1 += t1
					a2 = 256
					a3 := sc
					t1 = OFF_IM_LIT_LEN
					a3 += t1
					invoke _sf_build_lens

					a0 := sc
					t1 = OFF_IM_LIT_TBL
					a0 += t1
					a1 := sc
					t1 = OFF_IM_LIT_LEN
					a1 += t1
					a2 = 256
					invoke _sf_build_table
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.l_ok] = t0
					else
						a0 := sc
						a1 := sc
						t1 = OFF_IM_LIT_LEN
						a1 += t1
						a2 = 256
						invoke _sf_write_tree
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
						end
					end
				end

				t0 = mem64[stack + frame.l_ok]
				if t0 ~= 0 then
					a0 := sc
					a1 := sc
					t1 = OFF_IM_LEN_FREQ
					a1 += t1
					a2 = 64
					a3 := sc
					t1 = OFF_IM_LEN_LEN
					a3 += t1
					invoke _sf_build_lens

					a0 := sc
					t1 = OFF_IM_LEN_TBL
					a0 += t1
					a1 := sc
					t1 = OFF_IM_LEN_LEN
					a1 += t1
					a2 = 64
					invoke _sf_build_table
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.l_ok] = t0
					else
						a0 := sc
						a1 := sc
						t1 = OFF_IM_LEN_LEN
						a1 += t1
						a2 = 64
						invoke _sf_write_tree
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
						end
					end
				end

				t0 = mem64[stack + frame.l_ok]
				if t0 ~= 0 then
					a0 := sc
					a1 := sc
					t1 = OFF_IM_DST_FREQ
					a1 += t1
					a2 = 64
					a3 := sc
					t1 = OFF_IM_DST_LEN
					a3 += t1
					invoke _sf_build_lens

					a0 := sc
					t1 = OFF_IM_DST_TBL
					a0 += t1
					a1 := sc
					t1 = OFF_IM_DST_LEN
					a1 += t1
					a2 = 64
					invoke _sf_build_table
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.l_ok] = t0
					else
						a0 := sc
						a1 := sc
						t1 = OFF_IM_DST_LEN
						a1 += t1
						a2 = 64
						invoke _sf_write_tree
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
						end
					end
				end

				t0 = mem64[stack + frame.l_ok]
				if t0 == 0 then
					r0 = 0
					r1 = 0
				else
					// Clear hash table for pass 2
					i = 0
					t0 = -1
					t0 >>= 32
					a1 = IM_HASH_SIZE
					while i <u a1 do
						a0 := i
						a0 <<= 2
						t1 = OFF_IM_HASH
						a0 += t1
						mem32[sc + a0] = t0
						i += 1
					end

					// Pass 2: emit Implode token stream
					pos = 0
					t1 = mem64[stack + frame.l_slen]
					while pos <u t1 do
						a0 = mem64[stack + frame.l_src]
						a3 = 0
						a2 := pos
						a2 += 3
						if a2 <=u t1 then
							t0 = mem8[a0 + pos]
							t0 <<= 4
							a1 := pos
							a1 += 1
							a1 = mem8[a0 + a1]
							t0 ^= a1
							t0 <<= 4
							a1 := pos
							a1 += 2
							a1 = mem8[a0 + a1]
							t0 ^= a1
							t0 &= IM_HASH_MASK
							t0 <<= 2
							a1 = OFF_IM_HASH
							t0 += a1
							a2 = mem32[sc + t0]
							mem32[sc + t0] = pos

							if a2 <u pos then
								a1 := pos
								a1 -= a2
								t0 = mem64[stack + frame.l_win]
								if a1 <=u t0 then
									a1 -= 1
									mem64[stack + frame.l_dist] = a1
									t0 = mem64[stack + frame.l_minm]
									t0 += 318
									i := t1
									i -= pos
									if i >u t0 then
										i := t0
									end
									t0 = 0
									while t0 <u i do
										a1 := a2
										a1 += t0
										a1 = mem8[a0 + a1]
										t1 := pos
										t1 += t0
										t1 = mem8[a0 + t1]
										if a1 ~= t1 then
											break
										end
										t0 += 1
									end
									a1 = mem64[stack + frame.l_minm]
									if t0 >=u a1 then
										a3 := t0
									end
								end
							end
						end

						if a3 >=u 2 then
							mem64[stack + frame.l_mlen] = a3
							// 0 bit = match
							a0 := sc
							a1 = 0
							a2 = 1
							invoke bs.write_lsb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							// Low 6 or 7 bits of dist_minus1
							a0 := sc
							a1 = mem64[stack + frame.l_dist]
							a2 = mem64[stack + frame.l_dlbits]
							invoke bs.write_lsb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							// High 6 bits of dist_minus1 via distance SF tree
							a2 = mem64[stack + frame.l_dist]
							t0 = mem64[stack + frame.l_dlbits]
							if_arch x86
								mov rcx, @t0
								shr @a2, cl
							elseif_arch aarch64
								lsr @a2, @a2, @t0
							end
							a0 := sc
							t1 = OFF_IM_DST_TBL
							a0 += t1
							a1 := sc
							invoke _sf_encode
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							// Length via length SF tree (+ 8-bit extra if >= 63)
							a2 = mem64[stack + frame.l_mlen]
							t0 = mem64[stack + frame.l_minm]
							a2 -= t0
							if a2 >u 63 then
								a2 = 63
							end
							a0 := sc
							t1 = OFF_IM_LEN_TBL
							a0 += t1
							a1 := sc
							invoke _sf_encode
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							a1 = mem64[stack + frame.l_mlen]
							t0 = mem64[stack + frame.l_minm]
							a1 -= t0
							if a1 >=u 63 then
								a1 -= 63
								a0 := sc
								a2 = 8
								invoke bs.write_lsb
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
							end

							a3 = mem64[stack + frame.l_mlen]
							pos += a3
						else
							// 1 bit = literal
							a0 := sc
							a1 = 1
							a2 = 1
							invoke bs.write_lsb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							a0 = mem64[stack + frame.l_src]
							a2 = mem8[a0 + pos]
							t0 := fl
							t0 &= 2
							if t0 ~= 0 then
								a0 := sc
								t1 = OFF_IM_LIT_TBL
								a0 += t1
								a1 := sc
								invoke _sf_encode
							else
								a1 := a2
								a0 := sc
								a2 = 8
								invoke bs.write_lsb
							end
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							pos += 1
						end
						t1 = mem64[stack + frame.l_slen]
					end

					t0 = mem64[stack + frame.l_ok]
					if t0 == 0 then
						r0 = 0
						r1 = 0
					else
						a0 := sc
						invoke bs.flush_lsb
						t1 := r0
						t0 = mem32[sc + bs.BitWriter.overflow]
						if t0 ~= 0 then
							r0 = 0
							r1 = 0
						else
							r0 := t1
							r1 = 1
						end
					end
				end
			else
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

implode_decompress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, out_pos @ abi.s2, fl @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_dst: u64, l_olen: u64, l_win: u64, l_dlbits: u64, l_minm: u64, l_ok: u64, l_dist: u64, l_mlen: u64), align 16
			p := p_in
			fl = mem32[p + PkzipLegacyParams.flags]
			t0 := fl
			t0 &= 1
			if t0 ~= 0 then
				t0 = 8192
				t1 = 7
			else
				t0 = 4096
				t1 = 6
			end
			mem64[stack + frame.l_win] = t0
			mem64[stack + frame.l_dlbits] = t1

			t0 := fl
			t0 &= 2
			if t0 ~= 0 then
				t0 = 3
			else
				t0 = 2
			end
			mem64[stack + frame.l_minm] = t0

			sc = mem64[p + PkzipLegacyParams.scratch]
			invoke scratch_size
			t1 := r0
			t0 = mem64[p + PkzipLegacyParams.scratch_len]
			a0 = mem64[p + PkzipLegacyParams.orig_len]
			mem64[stack + frame.l_olen] = a0
			a1 = mem64[p + PkzipLegacyParams.dst_cap]
			a2 = mem64[p + PkzipLegacyParams.dst]
			mem64[stack + frame.l_dst] = a2
			a3 = mem64[p + PkzipLegacyParams.src]

			if sc == 0 then
				r0 = 0
				r1 = 0
			elseif t0 <u t1 then
				r0 = 0
				r1 = 0
			elseif a0 >u a1 then
				r0 = 0
				r1 = 0
			elseif a3 == 0 then
				r0 = 0
				r1 = 0
			elseif a0 >u 0 then
				if a2 == 0 then
					r0 = 0
					r1 = 0
				else
					r1 = 1
				end
			else
				r1 = 1
			end

			if r1 ~= 0 then
				a0 := sc
				a1 := a3
				a2 = mem64[p + PkzipLegacyParams.src_len]
				invoke bs.reader_init

				t0 = 1
				mem64[stack + frame.l_ok] = t0

				// Read optional literal SF tree
				t0 := fl
				t0 &= 2
				if t0 ~= 0 then
					a0 := sc
					a1 := sc
					t1 = OFF_IM_LIT_LEN
					a1 += t1
					a2 := sc
					t1 = OFF_IM_LIT_TBL
					a2 += t1
					a3 = 256
					invoke _sf_read_tree
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.l_ok] = t0
					end
				end

				t0 = mem64[stack + frame.l_ok]
				if t0 ~= 0 then
					a0 := sc
					a1 := sc
					t1 = OFF_IM_LEN_LEN
					a1 += t1
					a2 := sc
					t1 = OFF_IM_LEN_TBL
					a2 += t1
					a3 = 64
					invoke _sf_read_tree
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.l_ok] = t0
					end
				end

				t0 = mem64[stack + frame.l_ok]
				if t0 ~= 0 then
					a0 := sc
					a1 := sc
					t1 = OFF_IM_DST_LEN
					a1 += t1
					a2 := sc
					t1 = OFF_IM_DST_TBL
					a2 += t1
					a3 = 64
					invoke _sf_read_tree
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.l_ok] = t0
					end
				end

				t0 = mem64[stack + frame.l_ok]
				if t0 == 0 then
					r0 = 0
					r1 = 0
				else
					out_pos = 0
					t1 = mem64[stack + frame.l_olen]
					while out_pos <u t1 do
						a0 := sc
						a1 = 1
						invoke bs.read_lsb
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end

						if r0 ~= 0 then
							// Literal
							t0 := fl
							t0 &= 2
							if t0 ~= 0 then
								a0 := sc
								t1 = OFF_IM_LIT_TBL
								a0 += t1
								a1 := sc
								invoke _sf_decode
							else
								a0 := sc
								a1 = 8
								invoke bs.read_lsb
							end
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							t0 := r0
							a0 = mem64[stack + frame.l_dst]
							mem8[a0 + out_pos] = t0
							out_pos += 1
						else
							// Match: read low dist bits
							a0 := sc
							a1 = mem64[stack + frame.l_dlbits]
							invoke bs.read_lsb
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							mem64[stack + frame.l_dist] = r0

							// High dist bits via distance SF tree
							a0 := sc
							t1 = OFF_IM_DST_TBL
							a0 += t1
							a1 := sc
							invoke _sf_decode
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							t1 := r0
							t0 = mem64[stack + frame.l_dlbits]
							if_arch x86
								mov rcx, @t0
								shl @t1, cl
							elseif_arch aarch64
								lsl @t1, @t1, @t0
							end
							a0 = mem64[stack + frame.l_dist]
							a0 |= t1
							a0 += 1
							mem64[stack + frame.l_dist] = a0

							// Length via length SF tree
							a0 := sc
							t1 = OFF_IM_LEN_TBL
							a0 += t1
							a1 := sc
							invoke _sf_decode
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							mem64[stack + frame.l_mlen] = r0
							if r0 == 63 then
								a0 := sc
								a1 = 8
								invoke bs.read_lsb
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								t1 := r0
								a0 = mem64[stack + frame.l_mlen]
								a0 += t1
								mem64[stack + frame.l_mlen] = a0
							end

							a2 = mem64[stack + frame.l_mlen]
							t0 = mem64[stack + frame.l_minm]
							a2 += t0
							a3 = mem64[stack + frame.l_dist]

							// Strict bounds check
							t0 = mem64[stack + frame.l_win]
							if a3 >u out_pos then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							elseif a3 >u t0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							t0 := out_pos
							t0 += a2
							t1 = mem64[stack + frame.l_olen]
							if t0 >u t1 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							a0 = mem64[stack + frame.l_dst]
							i = 0
							while i <u a2 do
								a1 := out_pos
								a1 -= a3
								t0 = mem8[a0 + a1]
								mem8[a0 + out_pos] = t0
								out_pos += 1
								i += 1
							end
						end
						t1 = mem64[stack + frame.l_olen]
					end

					t0 = mem64[stack + frame.l_ok]
					if t0 == 0 then
						r0 = 0
						r1 = 0
					else
						r0 := out_pos
						r1 = 1
					end
				end
			else
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

end
