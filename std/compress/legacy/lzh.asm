// std/compress/legacy/lzh.asm — Layer 1: Classic LHA / LZH (-lh5-, -lh6-, -lh7-) Codec
// Dependencies: std/enc/bitstream.asm, std/enc/huffman.asm (zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Exact LHA block stream: [16-bit blocksize][C_TREE][T_TREE][P_TREE][LZSS symbols]..., terminated by 16-bit 0.
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs
import "std/enc/huffman.asm" as huff

NC = 510
NT = 19
TBIT = 5
CBIT = 9
MAX_BITS = 15
BLOCK_MAX = 4096
HASH_SIZE = 4096
HASH_MASK = 4095

// Scratch layout (total 57344 bytes)
OFF_BS = 0
OFF_CTBL = 64
OFF_PTBL = 2224
// T_TREE 510-symbol canonical table at 4384 (size 3840)
OFF_TTBL_COUNTS = 4384
OFF_TTBL_OFFSETS = 4420
OFF_TTBL_FIRST = 4456
OFF_TTBL_ECODE = 4528
OFF_TTBL_DSYM = 6568
OFF_TTBL_ELEN = 7588
OFF_TTBL_MAXLEN = 8104
// Code length & frequency buffers
OFF_CLEN = 8128
OFF_PLEN = 8160
OFF_TLEN = 8192
OFF_CFREQ = 8704
OFF_PFREQ = 8784
OFF_TFREQ = 8864
// LZSS hash & block token buffers
OFF_HASH = 10912
OFF_TOKSYM = 27296
OFF_TOKDIST = 35488
// Huffman tree builder workspace
OFF_HWEIGHT = 43680
OFF_HPARENT = 47776
OFF_HDEPTH = 49824
OFF_HACT = 50848
// RLE-encoded T_TREE lengths buffer (max 510 entries: sym + extra)
OFF_CRLE_SYM = 51872
OFF_CRLE_EXT = 52400

SCRATCH_TOTAL = 57344

// ============================================================================
// Parameters Struct
// ============================================================================

struct LzhParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	method: u32
	_pad: u32
end

assert LzhParams.SIZE == 56
assert LzhParams.ALIGN == 8
assert LzhParams.src == 0
assert LzhParams.src_len == 8
assert LzhParams.dst == 16
assert LzhParams.dst_cap == 24
assert LzhParams.scratch == 32
assert LzhParams.scratch_len == 40
assert LzhParams.method == 48

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _method_params
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _build_t510
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _decode_t510
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _encode_t510
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _build_huff_lens
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _write_pt_len
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _read_pt_len
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function scratch_size(method: u32): usize
contract scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress(p: *const LzhParams): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function decompress(p: *const LzhParams): (usize, bool)
contract decompress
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

// _method_params(method: u32) -> (dicbit: u32, np_pbit: u32)
// np_pbit packs (np << 8) | pbit. Returns (0, 0) if invalid method.
_method_params:
	do
		let m @ abi.arg0
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t @ abi.t0

		t := m
		t <<= 32
		t >>= 32
		if t == 5 then
			r0 = 13
			r1 = (14 << 8) | 4
		elseif t == 6 then
			r0 = 15
			r1 = (16 << 8) | 5
		elseif t == 7 then
			r0 = 16
			r1 = (17 << 8) | 5
		else
			r0 = 0
			r1 = 0
		end
		ret
	end

// _build_t510(scratch: *u8, lens: *const u8) -> ok: bool
// Builds 510-symbol canonical MSB Huffman table inside scratch at OFF_TTBL_*.
_build_t510:
	do
		let sc_in @ abi.arg0, len_in @ abi.arg1
		let sc @ abi.s0, lens @ abi.s1, i @ abi.s2, code @ abi.s3, maxl @ abi.s4
		let off @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sc := sc_in
			lens := len_in

			// Zero counts[0..16]
			i = 0
			t0 = 0
			while i <=u 16 do
				off := i
				off <<= 1
				t1 = OFF_TTBL_COUNTS
				off += t1
				mem16[sc + off] = t0
				i += 1
			end

			// Copy lens & count bit lengths
			maxl = 0
			res = 1
			i = 0
			while i <u NC do
				t0 = mem8[lens + i]
				t1 = OFF_TTBL_ELEN
				off := t1
				off += i
				mem8[sc + off] = t0
				if t0 >u MAX_BITS then
					res = 0
					break
				end
				if t0 >u 0 then
					if t0 >u maxl then
						maxl := t0
					end
					off := t0
					off <<= 1
					t1 = OFF_TTBL_COUNTS
					off += t1
					cnt = mem16[sc + off]
					cnt += 1
					mem16[sc + off] = cnt
				end
				i += 1
			end

			if res ~= 0 then
				if maxl == 0 then
					res = 0
				end
			end

			if res ~= 0 then
				t1 = OFF_TTBL_MAXLEN
				mem32[sc + t1] = maxl

				// Compute first_code[1..16], offsets[1..16], check Kraft
				code = 0
				cnt = 0
				i = 1
				while i <=u MAX_BITS do
					code <<= 1
					off := i
					off <<= 2
					t1 = OFF_TTBL_FIRST
					off += t1
					mem32[sc + off] = code

					off := i
					off <<= 1
					t1 = OFF_TTBL_OFFSETS
					off += t1
					mem16[sc + off] = cnt

					off := i
					off <<= 1
					t1 = OFF_TTBL_COUNTS
					off += t1
					t0 = mem16[sc + off]
					code += t0
					cnt += t0

					t1 = 1
					if_arch x86
						push rcx
						mov rcx, @i
						shl @t1, cl
						pop rcx
					elseif_arch aarch64
						lsl @t1, @t1, @i
					end
					if code >u t1 then
						res = 0
						break
					end
					i += 1
				end
			end

			if res ~= 0 then
				// Fill dec_sym and enc_code using temporary offsets copy in counts? No, walk lengths 1..maxl
				i = 1
				while i <=u maxl do
					off := i
					off <<= 2
					t1 = OFF_TTBL_FIRST
					off += t1
					code = mem32[sc + off]

					off := i
					off <<= 1
					t1 = OFF_TTBL_OFFSETS
					off += t1
					cnt = mem16[sc + off]

					// Scan symbols with length == i
					t0 = 0
					while t0 <u NC do
						t1 = mem8[lens + t0]
						if t1 == i then
							off := cnt
							off <<= 1
							t1 = OFF_TTBL_DSYM
							off += t1
							mem16[sc + off] = t0

							off := t0
							off <<= 2
							t1 = OFF_TTBL_ECODE
							off += t1
							mem32[sc + off] = code

							code += 1
							cnt += 1
						end
						t0 += 1
					end
					i += 1
				end
			end
		end
		ret
	end

// _decode_t510(scratch: *const u8, br: *bs.BitReader) -> (sym: u32, ok: bool)
_decode_t510:
	do
		let sc_in @ abi.arg0, br_in @ abi.arg1
		let sc @ abi.s0, br @ abi.s1, code @ abi.s2, nb @ abi.s3, maxl @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sc := sc_in
			br := br_in
			t1 = OFF_TTBL_MAXLEN
			maxl = mem32[sc + t1]
			code = 0
			nb = 1
			r0 = 0
			r1 = 0
			while nb <=u maxl do
				a0 := br
				a1 = 1
				invoke bs.read_msb
				if r1 == 0 then
					r0 = 0
					r1 = 0
					break
				end
				code <<= 1
				code |= r0

				t0 := nb
				t0 <<= 2
				t1 = OFF_TTBL_FIRST
				t0 += t1
				t0 = mem32[sc + t0]
				if code >=u t0 then
					t1 := code
					t1 -= t0
					t0 := nb
					t0 <<= 1
					a0 = OFF_TTBL_COUNTS
					t0 += a0
					a0 = mem16[sc + t0]
					if t1 <u a0 then
						t0 := nb
						t0 <<= 1
						a0 = OFF_TTBL_OFFSETS
						t0 += a0
						a0 = mem16[sc + t0]
						a0 += t1
						a0 <<= 1
						t1 = OFF_TTBL_DSYM
						a0 += t1
						r0 = mem16[sc + a0]
						r1 = 1
						break
					end
				end
				r0 = 0
				r1 = 0
				nb += 1
			end
		end
		ret
	end

// _encode_t510(scratch: *const u8, bw: *bs.BitWriter, sym: u32) -> ok: bool
_encode_t510:
	do
		let sc_in @ abi.arg0, bw_in @ abi.arg1, sym_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.lr, align 16
			t0 := sym_in
			t0 <<= 32
			t0 >>= 32
			if t0 >=u NC then
				res = 0
			else
				t1 = OFF_TTBL_ELEN
				t1 += t0
				a2 = mem8[sc_in + t1]
				if a2 == 0 then
					res = 0
				else
					t1 := t0
					t1 <<= 2
					t0 = OFF_TTBL_ECODE
					t1 += t0
					t0 = mem32[sc_in + t1]
					a0 := bw_in
					a1 := t0
					invoke bs.write_msb
				end
			end
		end
		ret
	end

// _build_huff_lens(scratch: *u8, freqs: *const u32, nsyms: u32, out_lens: *u8) -> (active_cnt: u32, single_sym: u32)
// Builds length-limited (<= MAX_BITS) canonical Huffman code lengths from symbol frequencies.
_build_huff_lens:
	do
		let sc_in @ abi.arg0, freq_in @ abi.arg1, nsym_in @ abi.arg2, out_in @ abi.arg3
		let sc @ abi.s0, nact @ abi.s1, nnode @ abi.s2, i @ abi.s3, j @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_out: u64, l_nsym: u64, l_m1: u64, l_m2: u64, l_w1: u64, l_w2: u64, l_single: u64), align 16
			sc := sc_in
			mem64[stack + frame.l_out] = out_in
			t0 := nsym_in
			t0 <<= 32
			t0 >>= 32
			mem64[stack + frame.l_nsym] = t0

			// Zero out_lens and collect active symbols
			nact = 0
			i = 0
			a0 = 0
			mem64[stack + frame.l_single] = a0
			while i <u t0 do
				a2 = 0
				mem8[out_in + i] = a2
				a2 := i
				a2 <<= 2
				a2 = mem32[freq_in + a2]
				if a2 >u 0 then
					mem64[stack + frame.l_single] = i
					a0 := nact
					a0 <<= 1
					t1 = OFF_HACT
					a0 += t1
					mem16[sc + a0] = i

					a0 := nact
					a0 <<= 2
					t1 = OFF_HWEIGHT
					a0 += t1
					mem32[sc + a0] = a2

					a0 := nact
					a0 <<= 1
					t1 = OFF_HPARENT
					a0 += t1
					t1 = 0xFFFF
					mem16[sc + a0] = t1

					nact += 1
				end
				i += 1
				t0 = mem64[stack + frame.l_nsym]
			end

			if nact <=u 1 then
				r0 := nact
				r1 = mem64[stack + frame.l_single]
			else
				// Build binary Huffman tree: nact-1 merges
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
						t1 = OFF_HPARENT
						a0 += t1
						a0 = mem16[sc + a0]
						t0 = 0xFFFF
						if a0 == t0 then
							a1 := j
							a1 <<= 2
							t1 = OFF_HWEIGHT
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

					// Create parent node nnode
					a0 = mem64[stack + frame.l_m1]
					a1 = mem64[stack + frame.l_m2]
					a2 := a0
					a2 <<= 1
					t1 = OFF_HPARENT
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
					t1 = OFF_HWEIGHT
					a2 += t1
					mem32[sc + a2] = a0

					nnode += 1
					i += 1
				end

				// Compute depths from root (nnode - 1) down to 0
				i := nnode
				i -= 1
				t1 = OFF_HDEPTH
				t1 += i
				t0 = 0
				mem8[sc + t1] = t0
				while i >u 0 do
					i -= 1
					a0 := i
					a0 <<= 1
					t1 = OFF_HPARENT
					a0 += t1
					a0 = mem16[sc + a0]
					t1 = OFF_HDEPTH
					t1 += a0
					a1 = mem8[sc + t1]
					a1 += 1
					t1 = OFF_HDEPTH
					t1 += i
					mem8[sc + t1] = a1
				end

				// Clamp depths to MAX_BITS and compute Kraft sum (scaled to 1 << MAX_BITS)
				a2 = 0
				i = 0
				while i <u nact do
					t1 = OFF_HDEPTH
					t1 += i
					a0 = mem8[sc + t1]
					if a0 >u MAX_BITS then
						a0 = MAX_BITS
						mem8[sc + t1] = a0
					end
					a1 = MAX_BITS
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

				// If Kraft sum > (1 << MAX_BITS), increment lengths < MAX_BITS until exact
				a3 = 1
				a3 <<= MAX_BITS
				while a2 >u a3 do
					// Find leaf with largest depth < MAX_BITS (smallest cost increase)
					j = 0
					a0 = 0
					a1 = 0
					i = 0
					while i <u nact do
						t1 = OFF_HDEPTH
						t1 += i
						t0 = mem8[sc + t1]
						if t0 <u MAX_BITS then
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
					t1 = OFF_HDEPTH
					t1 += a1
					mem8[sc + t1] = a0
					// Kraft sum decreases by 1 << (MAX_BITS - new_depth)
					t0 = MAX_BITS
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

				// If Kraft sum < (1 << MAX_BITS), decrement lengths > 1 if it fits
				while a2 <u a3 do
					j = 0
					i = 0
					while i <u nact do
						t1 = OFF_HDEPTH
						t1 += i
						a0 = mem8[sc + t1]
						if a0 >u 1 then
							t0 = MAX_BITS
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
								t1 = OFF_HDEPTH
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

				// Write final lengths into out_lens
				a3 = mem64[stack + frame.l_out]
				i = 0
				while i <u nact do
					a0 := i
					a0 <<= 1
					t1 = OFF_HACT
					a0 += t1
					a0 = mem16[sc + a0]
					t1 = OFF_HDEPTH
					t1 += i
					a1 = mem8[sc + t1]
					mem8[a3 + a0] = a1
					i += 1
				end

				r0 := nact
				r1 = mem64[stack + frame.l_single]
			end
		end
		ret
	end

// _write_pt_len(bw: *bs.BitWriter, lens: *const u8, packed: u64, active_single: u64) -> ok: bool
// packed = (nn) | (nbit << 8) | (i_special << 16)  (i_special = 255 if none)
// active_single = (active_cnt) | (single_sym << 16)
_write_pt_len:
	do
		let bw_in @ abi.arg0, len_in @ abi.arg1, pk_in @ abi.arg2, as_in @ abi.arg3
		let bw @ abi.s0, lens @ abi.s1, n @ abi.s2, i @ abi.s3, nbit @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_ispec: u64, l_single: u64), align 16
			bw := bw_in
			lens := len_in
			n := pk_in
			n &= 0xFF
			nbit := pk_in
			nbit >>= 8
			nbit &= 0xFF
			t0 := pk_in
			t0 >>= 16
			t0 &= 0xFF
			mem64[stack + frame.l_ispec] = t0

			t0 := as_in
			t0 >>= 16
			mem64[stack + frame.l_single] = t0
			t1 := as_in
			t1 &= 0xFFFF

			if t1 <=u 1 then
				// Write 0 (nbit bits), then constant symbol (nbit bits)
				a0 := bw
				a1 = 0
				a2 := nbit
				invoke bs.write_msb
				if res ~= 0 then
					a0 := bw
					a1 = mem64[stack + frame.l_single]
					a2 := nbit
					invoke bs.write_msb
				end
			else
				// Trim trailing zeros
				while n >u 0 do
					t0 := n
					t0 -= 1
					t0 = mem8[lens + t0]
					if t0 ~= 0 then
						break
					end
					n -= 1
				end

				a0 := bw
				a1 := n
				a2 := nbit
				invoke bs.write_msb
				if res ~= 0 then
					i = 0
					res = 1
					while i <u n do
						t0 = mem8[lens + i]
						if t0 <u 7 then
							a0 := bw
							a1 := t0
							a2 = 3
							invoke bs.write_msb
							if res == 0 then
								break
							end
						else
							// Write 7 (3 bits), then (t0 - 7) ones, then a 0 bit
							a0 := bw
							a1 = 7
							a2 = 3
							invoke bs.write_msb
							if res == 0 then
								break
							end
							t0 = mem8[lens + i]
							t0 -= 7
							a1 = 1
							if_arch x86
								mov rcx, @t0
								shl @a1, cl
							elseif_arch aarch64
								lsl @a1, @a1, @t0
							end
							a1 -= 1
							a1 <<= 1
							a2 := t0
							a2 += 1
							a0 := bw
							invoke bs.write_msb
							if res == 0 then
								break
							end
						end
						i += 1
						t1 = mem64[stack + frame.l_ispec]
						if i == t1 then
							// Count up to 3 zeros starting at i
							t0 = 0
							while t0 <u 3 do
								a1 := i
								a1 += t0
								if a1 >=u n then
									break
								end
								a1 = mem8[lens + a1]
								if a1 ~= 0 then
									break
								end
								t0 += 1
							end
							i += t0
							a0 := bw
							a1 := t0
							a2 = 2
							invoke bs.write_msb
							if res == 0 then
								break
							end
						end
					end
				end
			end
		end
		ret
	end

// _read_pt_len(br: *bs.BitReader, lens: *u8, tbl: *huff.HuffTable, packed: u64) -> (const_sym: u32, ok: bool)
// packed = (nn) | (nbit << 8) | (i_special << 16)
// Returns (0xFFFF, true) if Huffman table built, (sym, true) if constant symbol, (0, false) on error.
_read_pt_len:
	do
		let br_in @ abi.arg0, len_in @ abi.arg1, tbl_in @ abi.arg2, pk_in @ abi.arg3
		let br @ abi.s0, lens @ abi.s1, nn @ abi.s2, n @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_tbl: u64, l_nbit: u64, l_ispec: u64, l_c: u64), align 16
			br := br_in
			lens := len_in
			mem64[stack + frame.l_tbl] = tbl_in
			nn := pk_in
			nn &= 0xFF
			t0 := pk_in
			t0 >>= 8
			t0 &= 0xFF
			mem64[stack + frame.l_nbit] = t0
			t1 := pk_in
			t1 >>= 16
			t1 &= 0xFF
			mem64[stack + frame.l_ispec] = t1

			// Zero lens[0..nn-1]
			i = 0
			a0 = 0
			while i <u nn do
				mem8[lens + i] = a0
				i += 1
			end

			a0 := br
			a1 = mem64[stack + frame.l_nbit]
			invoke bs.read_msb
			if r1 == 0 then
				r0 = 0
				r1 = 0
			elseif r0 >u nn then
				r0 = 0
				r1 = 0
			elseif r0 == 0 then
				a0 := br
				a1 = mem64[stack + frame.l_nbit]
				invoke bs.read_msb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				elseif r0 >=u nn then
					r0 = 0
					r1 = 0
				else
					r1 = 1
				end
			else
				n := r0
				i = 0
				r1 = 1
				while i <u n do
					a0 := br
					a1 = 3
					invoke bs.read_msb
					if r1 == 0 then
						break
					end
					mem64[stack + frame.l_c] = r0
					if r0 == 7 then
						while r0 ~= 0 do
							a0 := br
							a1 = 1
							invoke bs.read_msb
							if r1 == 0 then
								break
							end
							if r0 ~= 0 then
								t0 = mem64[stack + frame.l_c]
								t0 += 1
								if t0 >u MAX_BITS then
									r1 = 0
									break
								end
								mem64[stack + frame.l_c] = t0
							end
						end
						if r1 == 0 then
							break
						end
					end
					t0 = mem64[stack + frame.l_c]
					mem8[lens + i] = t0
					i += 1
					t1 = mem64[stack + frame.l_ispec]
					if i == t1 then
						a0 := br
						a1 = 2
						invoke bs.read_msb
						if r1 == 0 then
							break
						end
						i += r0
						if i >u nn then
							r1 = 0
							break
						end
					end
				end

				if r1 == 0 then
					r0 = 0
					r1 = 0
				else
					a0 := lens
					a1 := nn
					a2 = mem64[stack + frame.l_tbl]
					invoke huff.build_canonical
					if r0 == 0 then
						r0 = 0
						r1 = 0
					else
						r0 = 0xFFFF
						r1 = 1
					end
				end
			end
		end
		ret
	end

scratch_size:
	do
		let m @ abi.arg0
		let res @ abi.ret0
		let t @ abi.t0

		t := m
		t <<= 32
		t >>= 32
		if t >=u 5 then
			if t <=u 7 then
				res = SCRATCH_TOTAL
			else
				res = 0
			end
		else
			res = 0
		end
		ret
	end

compress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, pos @ abi.s2, ntok @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_src: u64, l_slen: u64, l_win: u64, l_np: u64, l_pbit: u64, l_ok: u64, l_c_as: u64, l_p_as: u64, l_t_as: u64, l_rle_n: u64, l_tn: u64, l_tmp: u64), align 16
			p := p_in
			a0 = mem32[p + LzhParams.method]
			invoke _method_params
			if r0 == 0 then
				r0 = 0
				r1 = 0
			else
				// win = 1 << dicbit
				t0 = 1
				if_arch x86
					mov rcx, @r0
					shl @t0, cl
				elseif_arch aarch64
					lsl @t0, @t0, @r0
				end
				mem64[stack + frame.l_win] = t0
				t0 := r1
				t0 >>= 8
				mem64[stack + frame.l_np] = t0
				t1 := r1
				t1 &= 0xFF
				mem64[stack + frame.l_pbit] = t1

				sc = mem64[p + LzhParams.scratch]
				t0 = mem64[p + LzhParams.scratch_len]
				t1 = SCRATCH_TOTAL
				a0 = mem64[p + LzhParams.dst]
				a1 = mem64[p + LzhParams.src]
				mem64[stack + frame.l_src] = a1
				a2 = mem64[p + LzhParams.src_len]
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
					// Init BitWriter at sc + OFF_BS
					a0 := sc
					a1 = mem64[p + LzhParams.dst]
					a2 = mem64[p + LzhParams.dst_cap]
					invoke bs.writer_init

					// Clear hash table to 0xFFFFFFFF
					i = 0
					t0 = -1
					t0 >>= 32
					a2 = HASH_SIZE
					while i <u a2 do
						a0 := i
						a0 <<= 2
						t1 = OFF_HASH
						a0 += t1
						mem32[sc + a0] = t0
						i += 1
					end

					t0 = 1
					mem64[stack + frame.l_ok] = t0
					pos = 0
					t1 = mem64[stack + frame.l_slen]
					while pos <u t1 do
						// Zero T_FREQ and P_FREQ
						i = 0
						t0 = 0
						while i <u NC do
							a0 := i
							a0 <<= 2
							a1 = OFF_TFREQ
							a0 += a1
							mem32[sc + a0] = t0
							i += 1
						end
						i = 0
						while i <u 20 do
							a0 := i
							a0 <<= 2
							a1 = OFF_PFREQ
							a0 += a1
							mem32[sc + a0] = t0
							i += 1
						end

						// Collect up to BLOCK_MAX LZSS tokens
						ntok = 0
						t1 = mem64[stack + frame.l_slen]
						t0 = BLOCK_MAX
						while ntok <u t0 do
							if pos >=u t1 then
								break
							end
							a0 = mem64[stack + frame.l_src]
							// Try 3-byte match if pos + 3 <= slen
							a3 = 0
							a2 := pos
							a2 += 3
							if a2 <=u t1 then
								// Hash 3 bytes at src[pos..pos+2]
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
								t0 &= HASH_MASK
								t0 <<= 2
								a1 = OFF_HASH
								t0 += a1
								a2 = mem32[sc + t0]
								mem32[sc + t0] = pos

								if a2 <u pos then
									a1 := pos
									a1 -= a2
									t0 = mem64[stack + frame.l_win]
									if a1 <=u t0 then
										// Check match length up to min(256, slen - pos)
										t0 := t1
										t0 -= pos
										if t0 >u 256 then
											t0 = 256
										end
										i = 0
										while i <u t0 do
											a1 := a2
											a1 += i
											a1 = mem8[a0 + a1]
											a3 := pos
											a3 += i
											a3 = mem8[a0 + a3]
											if a1 ~= a3 then
												break
											end
											i += 1
										end
										if i >=u 3 then
											a3 := i
											// dist_minus1 = pos - a2 - 1
											a1 := pos
											a1 -= a2
											a1 -= 1
											mem64[stack + frame.l_tmp] = a1
										else
											a3 = 0
										end
									end
								end
							end

							if a3 >=u 3 then
								// Match token: sym = a3 + 253
								a1 := a3
								a1 += 253
								a2 := ntok
								a2 <<= 1
								t0 = OFF_TOKSYM
								a2 += t0
								mem16[sc + a2] = a1

								a0 = mem64[stack + frame.l_tmp]
								a2 := ntok
								a2 <<= 1
								t0 = OFF_TOKDIST
								a2 += t0
								mem16[sc + a2] = a0

								// Increment TFREQ[sym]
								a1 <<= 2
								t0 = OFF_TFREQ
								a1 += t0
								t0 = mem32[sc + a1]
								t0 += 1
								mem32[sc + a1] = t0

								// Compute p_sym = bit_len(dist_minus1): 0 if 0, else floor(log2(d))+1
								a1 = 0
								while a0 >u 0 do
									a0 >>= 1
									a1 += 1
								end
								a1 <<= 2
								t0 = OFF_PFREQ
								a1 += t0
								t0 = mem32[sc + a1]
								t0 += 1
								mem32[sc + a1] = t0

								pos += a3
							else
								// Literal token
								a1 = mem8[a0 + pos]
								a2 := ntok
								a2 <<= 1
								t0 = OFF_TOKSYM
								a2 += t0
								mem16[sc + a2] = a1

								a1 <<= 2
								t0 = OFF_TFREQ
								a1 += t0
								t0 = mem32[sc + a1]
								t0 += 1
								mem32[sc + a1] = t0

								pos += 1
							end
							ntok += 1
							t1 = mem64[stack + frame.l_slen]
							t0 = BLOCK_MAX
						end

						// Write 16-bit blocksize
						a0 := sc
						a1 := ntok
						a2 = 16
						invoke bs.write_msb
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end

						// Build T_TREE code lengths
						a0 := sc
						a1 := sc
						t0 = OFF_TFREQ
						a1 += t0
						a2 = NC
						a3 := sc
						t0 = OFF_TLEN
						a3 += t0
						invoke _build_huff_lens
						r1 <<= 16
						r0 |= r1
						mem64[stack + frame.l_t_as] = r0

						// Build P_TREE code lengths
						a0 := sc
						a1 := sc
						t0 = OFF_PFREQ
						a1 += t0
						a2 = mem64[stack + frame.l_np]
						a3 := sc
						t0 = OFF_PLEN
						a3 += t0
						invoke _build_huff_lens
						r1 <<= 16
						r0 |= r1
						mem64[stack + frame.l_p_as] = r0

						// Trim trailing zeros of TLEN and RLE-encode into CRLE_SYM / CRLE_EXT + CFREQ
						i = 0
						t0 = 0
						while i <u NT do
							a0 := i
							a0 <<= 2
							a1 = OFF_CFREQ
							a0 += a1
							mem32[sc + a0] = t0
							i += 1
						end

						t0 = mem64[stack + frame.l_t_as]
						t0 &= 0xFFFF
						if t0 <=u 1 then
							// C_TREE not used when T_TREE has <= 1 active symbol; emit dummy C_TREE (0, 0)
							a0 := sc
							a1 := sc
							t1 = OFF_CLEN
							a1 += t1
							a2 = 3
							a2 <<= 16
							t1 = NT | (TBIT << 8)
							a2 |= t1
							a3 = 0
							invoke _write_pt_len
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							// Emit T_TREE constant symbol: 9-bit 0, 9-bit single_sym
							a0 := sc
							a1 = 0
							a2 = CBIT
							invoke bs.write_msb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							a0 := sc
							a1 = mem64[stack + frame.l_t_as]
							a1 >>= 16
							a2 = CBIT
							invoke bs.write_msb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
						else
							// Find trimmed length tn of TLEN
							a0 = NC
							while a0 >u 0 do
								a1 := a0
								a1 -= 1
								t1 = OFF_TLEN
								a1 += t1
								t0 = mem8[sc + a1]
								if t0 ~= 0 then
									break
								end
								a0 -= 1
							end
							mem64[stack + frame.l_tn] = a0

							// RLE-encode TLEN[0..tn-1]
							a2 = 0
							i = 0
							while i <u a0 do
								t1 = OFF_TLEN
								t1 += i
								t0 = mem8[sc + t1]
								if t0 == 0 then
									a1 = 1
									a3 := i
									a3 += a1
									while a3 <u a0 do
										t1 = OFF_TLEN
										t1 += a3
										t0 = mem8[sc + t1]
										if t0 ~= 0 then
											break
										end
										a1 += 1
										a3 := i
										a3 += a1
									end
									i += a1
									if a1 <=u 2 then
										while a1 >u 0 do
											a3 = OFF_CRLE_SYM
											a3 += a2
											t0 = 0
											mem8[sc + a3] = t0
											a3 = OFF_CFREQ
											t0 = mem32[sc + a3]
											t0 += 1
											mem32[sc + a3] = t0
											a2 += 1
											a1 -= 1
										end
									elseif a1 <=u 18 then
										a3 = OFF_CRLE_SYM
										a3 += a2
										t0 = 1
										mem8[sc + a3] = t0
										a3 := a2
										a3 <<= 1
										t0 = OFF_CRLE_EXT
										a3 += t0
										t0 := a1
										t0 -= 3
										mem16[sc + a3] = t0
										a3 = OFF_CFREQ + 4
										t0 = mem32[sc + a3]
										t0 += 1
										mem32[sc + a3] = t0
										a2 += 1
									elseif a1 == 19 then
										a3 = OFF_CRLE_SYM
										a3 += a2
										t0 = 0
										mem8[sc + a3] = t0
										a3 = OFF_CFREQ
										t0 = mem32[sc + a3]
										t0 += 1
										mem32[sc + a3] = t0
										a2 += 1
										a3 = OFF_CRLE_SYM
										a3 += a2
										t0 = 1
										mem8[sc + a3] = t0
										a3 := a2
										a3 <<= 1
										t0 = OFF_CRLE_EXT
										a3 += t0
										t0 = 15
										mem16[sc + a3] = t0
										a3 = OFF_CFREQ + 4
										t0 = mem32[sc + a3]
										t0 += 1
										mem32[sc + a3] = t0
										a2 += 1
									else
										a3 = OFF_CRLE_SYM
										a3 += a2
										t0 = 2
										mem8[sc + a3] = t0
										a3 := a2
										a3 <<= 1
										t0 = OFF_CRLE_EXT
										a3 += t0
										t0 := a1
										t0 -= 20
										mem16[sc + a3] = t0
										a3 = OFF_CFREQ + 8
										t0 = mem32[sc + a3]
										t0 += 1
										mem32[sc + a3] = t0
										a2 += 1
									end
								else
									t0 += 2
									a3 = OFF_CRLE_SYM
									a3 += a2
									mem8[sc + a3] = t0
									t0 <<= 2
									a3 = OFF_CFREQ
									t0 += a3
									a3 = mem32[sc + t0]
									a3 += 1
									mem32[sc + t0] = a3
									a2 += 1
									i += 1
								end
							end
							mem64[stack + frame.l_rle_n] = a2

							// Build C_TREE lengths & write C_TREE
							a0 := sc
							a1 := sc
							t0 = OFF_CFREQ
							a1 += t0
							a2 = NT
							a3 := sc
							t0 = OFF_CLEN
							a3 += t0
							invoke _build_huff_lens
							r1 <<= 16
							r0 |= r1
							mem64[stack + frame.l_c_as] = r0

							a3 := r0
							a0 := sc
							a1 := sc
							t0 = OFF_CLEN
							a1 += t0
							a2 = 3
							a2 <<= 16
							t0 = NT | (TBIT << 8)
							a2 |= t0
							invoke _write_pt_len
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							// Build C_TREE canonical table if active >= 2
							t0 = mem64[stack + frame.l_c_as]
							t0 &= 0xFFFF
							if t0 >=u 2 then
								a0 := sc
								t1 = OFF_CLEN
								a0 += t1
								a1 = NT
								a2 := sc
								t1 = OFF_CTBL
								a2 += t1
								invoke huff.build_canonical
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
							end

							// Write T_TREE header: tn (9 bits), then RLE symbols via C_TREE
							a0 := sc
							a1 = mem64[stack + frame.l_tn]
							a2 = CBIT
							invoke bs.write_msb
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							i = 0
							t1 = mem64[stack + frame.l_rle_n]
							while i <u t1 do
								a3 = OFF_CRLE_SYM
								a3 += i
								a2 = mem8[sc + a3]
								mem64[stack + frame.l_tmp] = a2

								t0 = mem64[stack + frame.l_c_as]
								t0 &= 0xFFFF
								if t0 >=u 2 then
									a0 := sc
									a3 = OFF_CTBL
									a0 += a3
									a1 := sc
									invoke huff.encode_symbol_msb
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
								end

								a2 = mem64[stack + frame.l_tmp]
								if a2 == 1 then
									a1 := i
									a1 <<= 1
									a3 = OFF_CRLE_EXT
									a1 += a3
									a1 = mem16[sc + a1]
									a0 := sc
									a2 = 4
									invoke bs.write_msb
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
								elseif a2 == 2 then
									a1 := i
									a1 <<= 1
									a3 = OFF_CRLE_EXT
									a1 += a3
									a1 = mem16[sc + a1]
									a0 := sc
									a2 = 9
									invoke bs.write_msb
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
								end
								i += 1
								t1 = mem64[stack + frame.l_rle_n]
							end
							t0 = mem64[stack + frame.l_ok]
							if t0 == 0 then
								break
							end

							// Build 510-symbol canonical table for T_TREE
							a0 := sc
							a1 := sc
							t0 = OFF_TLEN
							a1 += t0
							invoke _build_t510
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
						end

						// Write P_TREE
						a0 := sc
						a1 := sc
						t0 = OFF_PLEN
						a1 += t0
						a2 = mem64[stack + frame.l_pbit]
						a2 <<= 8
						t0 = mem64[stack + frame.l_np]
						a2 |= t0
						t0 = 255
						t0 <<= 16
						a2 |= t0
						a3 = mem64[stack + frame.l_p_as]
						invoke _write_pt_len
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end

						t0 = mem64[stack + frame.l_p_as]
						t0 &= 0xFFFF
						if t0 >=u 2 then
							a0 := sc
							t1 = OFF_PLEN
							a0 += t1
							a1 = mem64[stack + frame.l_np]
							a2 := sc
							t1 = OFF_PTBL
							a2 += t1
							invoke huff.build_canonical
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
						end

						// Encode ntok symbols
						i = 0
						while i <u ntok do
							a0 := i
							a0 <<= 1
							t0 = OFF_TOKSYM
							a0 += t0
							a2 = mem16[sc + a0]
							mem64[stack + frame.l_tmp] = a2

							t0 = mem64[stack + frame.l_t_as]
							t0 &= 0xFFFF
							if t0 >=u 2 then
								a0 := sc
								a1 := sc
								invoke _encode_t510
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
							end

							a2 = mem64[stack + frame.l_tmp]
							if a2 >=u 256 then
								a0 := i
								a0 <<= 1
								t0 = OFF_TOKDIST
								a0 += t0
								a1 = mem16[sc + a0]
								mem64[stack + frame.l_tmp] = a1

								// Compute p_sym
								a2 = 0
								t0 := a1
								while t0 >u 0 do
									t0 >>= 1
									a2 += 1
								end
								// Save p_sym in l_tn (free now)
								mem64[stack + frame.l_tn] = a2

								t0 = mem64[stack + frame.l_p_as]
								t0 &= 0xFFFF
								if t0 >=u 2 then
									a0 := sc
									t1 = OFF_PTBL
									a0 += t1
									a1 := sc
									invoke huff.encode_symbol_msb
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
								end

								a2 = mem64[stack + frame.l_tn]
								if a2 >=u 2 then
									a2 -= 1
									a1 = mem64[stack + frame.l_tmp]
									a0 := sc
									invoke bs.write_msb
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
								end
							end
							i += 1
						end
						t0 = mem64[stack + frame.l_ok]
						if t0 == 0 then
							break
						end
						t1 = mem64[stack + frame.l_slen]
					end

					t0 = mem64[stack + frame.l_ok]
					if t0 == 0 then
						r0 = 0
						r1 = 0
					else
						// Write terminating 16-bit 0 blocksize and flush MSB
						a0 := sc
						a1 = 0
						a2 = 16
						invoke bs.write_msb
						if r0 == 0 then
							r0 = 0
							r1 = 0
						else
							a0 := sc
							invoke bs.flush_msb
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
		end
		ret
	end

decompress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, out_pos @ abi.s2, blk @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_dst: u64, l_dcap: u64, l_win: u64, l_np: u64, l_pbit: u64, l_cconst: u64, l_tconst: u64, l_pconst: u64, l_ok: u64, l_mlen: u64, l_tn: u64), align 16
			p := p_in
			a0 = mem32[p + LzhParams.method]
			invoke _method_params
			if r0 == 0 then
				r0 = 0
				r1 = 0
			else
				t0 = 1
				if_arch x86
					mov rcx, @r0
					shl @t0, cl
				elseif_arch aarch64
					lsl @t0, @t0, @r0
				end
				mem64[stack + frame.l_win] = t0
				t0 := r1
				t0 >>= 8
				mem64[stack + frame.l_np] = t0
				t1 := r1
				t1 &= 0xFF
				mem64[stack + frame.l_pbit] = t1

				sc = mem64[p + LzhParams.scratch]
				t0 = mem64[p + LzhParams.scratch_len]
				t1 = SCRATCH_TOTAL
				a0 = mem64[p + LzhParams.src]
				a1 = mem64[p + LzhParams.src_len]
				a2 = mem64[p + LzhParams.dst]
				mem64[stack + frame.l_dst] = a2
				a3 = mem64[p + LzhParams.dst_cap]
				mem64[stack + frame.l_dcap] = a3

				if sc == 0 then
					r0 = 0
					r1 = 0
				elseif t0 <u t1 then
					r0 = 0
					r1 = 0
				elseif a0 == 0 then
					r0 = 0
					r1 = 0
				elseif a1 <u 2 then
					r0 = 0
					r1 = 0
				else
					// Init BitReader at sc + OFF_BS
					a2 := a1
					a1 := a0
					a0 := sc
					invoke bs.reader_init

					out_pos = 0
					t0 = 1
					mem64[stack + frame.l_ok] = t0
					blk = 1
					while blk ~= 0 do
						a0 := sc
						a1 = 16
						invoke bs.read_msb
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						blk := r0
						if blk == 0 then
							break
						end

						// Read C_TREE
						a0 := sc
						a1 := sc
						t0 = OFF_CLEN
						a1 += t0
						a2 := sc
						t0 = OFF_CTBL
						a2 += t0
						a3 = 3
						a3 <<= 16
						t0 = NT | (TBIT << 8)
						a3 |= t0
						invoke _read_pt_len
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						mem64[stack + frame.l_cconst] = r0

						// Read T_TREE
						a0 := sc
						a1 = CBIT
						invoke bs.read_msb
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						if r0 >u NC then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						if r0 == 0 then
							a0 := sc
							a1 = CBIT
							invoke bs.read_msb
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							if r0 >=u NC then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
							mem64[stack + frame.l_tconst] = r0
						else
							mem64[stack + frame.l_tn] = r0
							t0 = 0xFFFF
							mem64[stack + frame.l_tconst] = t0
							// Zero TLEN[0..NC-1]
							i = 0
							t0 = 0
							while i <u NC do
								t1 = OFF_TLEN
								t1 += i
								mem8[sc + t1] = t0
								i += 1
							end

							i = 0
							t1 = mem64[stack + frame.l_tn]
							while i <u t1 do
								t0 = mem64[stack + frame.l_cconst]
								a0 = 0xFFFF
								if t0 ~= a0 then
									r0 := t0
									r1 = 1
								else
									a0 := sc
									a1 = OFF_CTBL
									a0 += a1
									a1 := sc
									invoke huff.decode_symbol_msb
								end
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								if r0 <=u 2 then
									if r0 == 0 then
										r0 = 1
									elseif r0 == 1 then
										a0 := sc
										a1 = 4
										invoke bs.read_msb
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end
										r0 += 3
									else
										a0 := sc
										a1 = 9
										invoke bs.read_msb
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end
										r0 += 20
									end
									i += r0
									t1 = mem64[stack + frame.l_tn]
									if i >u t1 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
								else
									r0 -= 2
									if r0 >u MAX_BITS then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									t0 = OFF_TLEN
									t0 += i
									mem8[sc + t0] = r0
									i += 1
									t1 = mem64[stack + frame.l_tn]
								end
							end
							t0 = mem64[stack + frame.l_ok]
							if t0 == 0 then
								break
							end

							a0 := sc
							a1 := sc
							t0 = OFF_TLEN
							a1 += t0
							invoke _build_t510
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
						end

						// Read P_TREE
						a0 := sc
						a1 := sc
						t0 = OFF_PLEN
						a1 += t0
						a2 := sc
						t0 = OFF_PTBL
						a2 += t0
						a3 = mem64[stack + frame.l_pbit]
						a3 <<= 8
						t0 = mem64[stack + frame.l_np]
						a3 |= t0
						t0 = 255
						t0 <<= 16
						a3 |= t0
						invoke _read_pt_len
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.l_ok] = t0
							break
						end
						mem64[stack + frame.l_pconst] = r0

						// Decode blk symbols
						i = 0
						while i <u blk do
							t0 = mem64[stack + frame.l_tconst]
							a0 = 0xFFFF
							if t0 ~= a0 then
								r0 := t0
								r1 = 1
							else
								a0 := sc
								a1 := sc
								invoke _decode_t510
							end
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end

							if r0 <u 256 then
								t0 = mem64[stack + frame.l_dcap]
								t1 = mem64[stack + frame.l_dst]
								if out_pos >=u t0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								if t1 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								mem8[t1 + out_pos] = r0
								out_pos += 1
							else
								r0 -= 253
								mem64[stack + frame.l_mlen] = r0

								t0 = mem64[stack + frame.l_pconst]
								a0 = 0xFFFF
								if t0 ~= a0 then
									r0 := t0
									r1 = 1
								else
									a0 := sc
									a1 = OFF_PTBL
									a0 += a1
									a1 := sc
									invoke huff.decode_symbol_msb
								end
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end

								if r0 == 0 then
									a2 = 1
								elseif r0 == 1 then
									a2 = 2
								else
									a1 := r0
									a1 -= 1
									mem64[stack + frame.l_tn] = a1
									a0 := sc
									invoke bs.read_msb
									if r1 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end
									a1 = mem64[stack + frame.l_tn]
									t0 = 1
									if_arch x86
										mov rcx, @a1
										shl @t0, cl
									elseif_arch aarch64
										lsl @t0, @t0, @a1
									end
									a2 := t0
									a2 |= r0
									a2 += 1
								end

								// Validate distance & dst_cap
								t0 = mem64[stack + frame.l_win]
								if a2 >u out_pos then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								elseif a2 >u t0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								a3 = mem64[stack + frame.l_mlen]
								t0 := out_pos
								t0 += a3
								t1 = mem64[stack + frame.l_dcap]
								if t0 >u t1 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								t1 = mem64[stack + frame.l_dst]
								if t1 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end

								// Copy a3 bytes from out_pos - a2
								a0 = 0
								while a0 <u a3 do
									a1 := out_pos
									a1 -= a2
									t0 = mem8[t1 + a1]
									mem8[t1 + out_pos] = t0
									out_pos += 1
									a0 += 1
								end
							end
							i += 1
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
						r0 := out_pos
						r1 = 1
					end
				end
			end
		end
		ret
	end

end
