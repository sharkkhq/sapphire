// std/compress/deflate64.asm — Layer 1: Freestanding PKWARE Deflate64 (ZIP Method 9)
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// 64 KiB sliding window, distance codes 30..31 (14 extra bits), length code 285 (16 extra bits, len 3..65538).
// Regions: rodata, text

module_version 1, 0, 0

SCRATCH_BYTES = 307200
_WINDOW_SIZE  = 65536
_WINDOW_MASK  = 65535
_HASH_SIZE    = 8192
_HASH_MASK    = 8191
_MAX_MATCH    = 65538
_CHAIN_LIMIT  = 32

// ============================================================================
// Caller-Owned Parameter Struct
// ============================================================================

struct Deflate64Params, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
end

assert Deflate64Params.SIZE == 48
assert Deflate64Params.ALIGN == 8
assert Deflate64Params.src == 0
assert Deflate64Params.src_len == 8
assert Deflate64Params.dst == 16
assert Deflate64Params.dst_cap == 24
assert Deflate64Params.scratch == 32
assert Deflate64Params.scratch_len == 40

// ============================================================================
// Internal Scratch Layouts (fit in SCRATCH_BYTES)
// ============================================================================

struct _DecState, layout=c
	src_ptr:   u64
	src_end:   u64
	dst_base:  u64
	dst_ptr:   u64
	dst_end:   u64
	bitbuf:    u64
	bitcnt:    u64
	_pad0:     u64
	lengths:   u8[320]
	offs:      u16[16]
	cl_huff:   u8[96]
	lit_huff:  u8[640]
	dist_huff: u8[96]
end

assert _DecState.SIZE <= SCRATCH_BYTES

struct _EncState, layout=c
	dst_ptr:   u64
	dst_pos:   u64
	dst_cap:   u64
	bitbuf:    u64
	bitcnt:    u64
	err:       u64
	hash_head: u32[8192]
	hash_prev: u32[65536]
end

assert _EncState.SIZE <= SCRATCH_BYTES

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _read_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _huff_build
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _huff_decode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _write_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _write_bits_rev
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _flush_bits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _emit_lit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function scratch_size(): usize
contract scratch_size
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function decompress(p: *const Deflate64Params): (usize, bool)
contract decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function compress(p: *const Deflate64Params): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16

_len_base:
	word 3, 4, 5, 6, 7, 8, 9, 10
	word 11, 13, 15, 17, 19, 23, 27, 31
	word 35, 43, 51, 59, 67, 83, 99, 115
	word 131, 163, 195, 227, 3

_len_extra:
	byte 0, 0, 0, 0, 0, 0, 0, 0
	byte 1, 1, 1, 1, 2, 2, 2, 2
	byte 3, 3, 3, 3, 4, 4, 4, 4
	byte 5, 5, 5, 5, 16

	align 2
_dist_base:
	word 1, 2, 3, 4, 5, 7, 9, 13
	word 17, 25, 33, 49, 65, 97, 129, 193
	word 257, 385, 513, 769, 1025, 1537, 2049, 3073
	word 4097, 6145, 8193, 12289, 16385, 24577, 32769, 49153

_dist_extra:
	byte 0, 0, 0, 0, 1, 1, 2, 2
	byte 3, 3, 4, 4, 5, 5, 6, 6
	byte 7, 7, 8, 8, 9, 9, 10, 10
	byte 11, 11, 12, 12, 13, 13, 14, 14

_cl_order:
	byte 16, 17, 18, 0, 8, 7, 9, 6
	byte 10, 5, 11, 4, 12, 3, 13, 2
	byte 14, 1, 15
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

scratch_size:
	do
		let res @ abi.ret0
		res = 75
		res <<= 12
		ret
	end

// _read_bits(st: *_DecState, n: u64) -> (val: u64, ok: bool)
_read_bits:
	do
		let st_in @ abi.arg0, n_in @ abi.arg1
		let st @ abi.s0, n @ abi.s1, srcp @ abi.s2, srce @ abi.s3
		let bb @ abi.t0, bc @ abi.t1, sh @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st := st_in
			n := n_in
			if n == 0 then
				r0 = 0
				r1 = 1
			else
				bb = mem64[st + _DecState.bitbuf]
				bc = mem64[st + _DecState.bitcnt]
				srcp = mem64[st + _DecState.src_ptr]
				srce = mem64[st + _DecState.src_end]
				r1 = 1
				while bc <u n do
					if srcp >=u srce then
						r1 = 0
						break
					end
					r0 = mem8[srcp]
					srcp += 1
					sh := bc
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @r0, cl
					elseif_arch aarch64
						lsl @r0, @r0, @sh
					end
					bb |= r0
					bc += 8
				end
				if r1 == 0 then
					r0 = 0
				else
					r0 = 1
					sh := n
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @r0, cl
					elseif_arch aarch64
						lsl @r0, @r0, @sh
					end
					r0 -= 1
					r0 &= bb
					sh := n
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shr @bb, cl
					elseif_arch aarch64
						lsr @bb, @bb, @sh
					end
					bc -= n
					mem64[st + _DecState.bitbuf] = bb
					mem64[st + _DecState.bitcnt] = bc
					mem64[st + _DecState.src_ptr] = srcp
				end
			end
		end
		ret
	end

// _huff_build(st: *_DecState, lengths: *u8, count: u64, huff: *u16) -> ok: bool
// huff layout: u16 counts[16] (+0..31), u16 syms[count] (+32..)
_huff_build:
	do
		let st_in @ abi.arg0, lens_in @ abi.arg1, cnt_in @ abi.arg2, huff_in @ abi.arg3
		let st @ abi.s0, lens @ abi.s1, cnt @ abi.s2, huff @ abi.s3, i @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, left @ abi.arg1, off_ptr @ abi.arg2
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st := st_in
			lens := lens_in
			cnt := cnt_in
			huff := huff_in

			// Zero counts[0..15]
			i = 0
			t0 = 0
			while i <u 16 do
				t1 := i
				t1 <<= 1
				mem16[huff + t1] = t0
				i += 1
			end

			// Count lengths
			i = 0
			res = 1
			while i <u cnt do
				t0 = mem8[lens + i]
				if t0 >u 15 then
					res = 0
					break
				end
				t0 <<= 1
				t1 = mem16[huff + t0]
				t1 += 1
				mem16[huff + t0] = t1
				i += 1
			end

			if res ~= 0 then
				// Validate Kraft inequality (reject oversubscribed)
				left = 1
				i = 1
				while i <=u 15 do
					left <<= 1
					t0 := i
					t0 <<= 1
					t1 = mem16[huff + t0]
					if t1 >u left then
						res = 0
						break
					end
					left -= t1
					i += 1
				end
			end

			if res ~= 0 then
				// Compute offsets in st->offs[0..15]
				off_ptr := st
				off_ptr += _DecState.offs
				t0 = 0
				mem16[off_ptr] = t0
				mem16[off_ptr + 2] = t0
				i = 1
				while i <u 15 do
					t1 := i
					t1 <<= 1
					left = mem16[off_ptr + t1]
					t0 = mem16[huff + t1]
					left += t0
					t1 += 2
					mem16[off_ptr + t1] = left
					i += 1
				end

				// Scatter symbols
				i = 0
				while i <u cnt do
					t0 = mem8[lens + i]
					if t0 ~= 0 then
						t0 <<= 1
						t1 = mem16[off_ptr + t0]
						left := t1
						left += 1
						mem16[off_ptr + t0] = left
						t1 <<= 1
						t1 += 32
						mem16[huff + t1] = i
					end
					i += 1
				end
			end
		end
		ret
	end

// _huff_decode(st: *_DecState, huff: *u16) -> (sym: u64, ok: bool)
_huff_decode:
	do
		let st_in @ abi.arg0, huff_in @ abi.arg1
		let st @ abi.s0, huff @ abi.s1, code @ abi.s2, first @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(len: u64, out_sym: u64, out_ok: u64), align 16
			st := st_in
			huff := huff_in
			code = 0
			first = 0
			idx = 0
			t0 = 0
			mem64[stack + frame.out_sym] = t0
			mem64[stack + frame.out_ok] = t0
			t0 = 1
			mem64[stack + frame.len] = t0

			while t0 <=u 15 do
				a0 := st
				a1 = 1
				invoke _read_bits
				if r1 == 0 then
					break
				end
				code <<= 1
				code |= r0
				t0 = mem64[stack + frame.len]
				t1 := t0
				t1 <<= 1
				t1 = mem16[huff + t1]
				if code >=u first then
					a0 := code
					a0 -= first
					if a0 <u t1 then
						idx += a0
						idx <<= 1
						idx += 32
						t0 = mem16[huff + idx]
						mem64[stack + frame.out_sym] = t0
						t0 = 1
						mem64[stack + frame.out_ok] = t0
						break
					end
				end
				idx += t1
				first += t1
				first <<= 1
				t0 += 1
				mem64[stack + frame.len] = t0
			end
			r0 = mem64[stack + frame.out_sym]
			r1 = mem64[stack + frame.out_ok]
		end
		ret
	end

// _write_bits(enc: *_EncState, val: u64, n: u64) -> ok: bool
_write_bits:
	do
		let enc_in @ abi.arg0, val_in @ abi.arg1, n_in @ abi.arg2
		let enc @ abi.s0, bb @ abi.s1, bc @ abi.s2, n @ abi.s3
		let dst @ abi.arg1, dpos @ abi.arg2, dcap @ abi.arg3, sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			enc := enc_in
			n := n_in
			t0 = mem64[enc + _EncState.err]
			if t0 ~= 0 then
				res = 0
			elseif n == 0 then
				res = 1
			else
				bb = mem64[enc + _EncState.bitbuf]
				bc = mem64[enc + _EncState.bitcnt]
				t0 := val_in
				sh := bc
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @t0, cl
				elseif_arch aarch64
					lsl @t0, @t0, @sh
				end
				bb |= t0
				bc += n

				dst = mem64[enc + _EncState.dst_ptr]
				dpos = mem64[enc + _EncState.dst_pos]
				dcap = mem64[enc + _EncState.dst_cap]
				res = 1
				while bc >=u 8 do
					if dpos >=u dcap then
						t0 = 1
						mem64[enc + _EncState.err] = t0
						res = 0
						break
					end
					t0 := bb
					t0 &= 0xFF
					mem8[dst + dpos] = t0
					dpos += 1
					bb >>= 8
					bc -= 8
				end
				mem64[enc + _EncState.dst_pos] = dpos
				mem64[enc + _EncState.bitbuf] = bb
				mem64[enc + _EncState.bitcnt] = bc
			end
		end
		ret
	end

// _write_bits_rev(enc: *_EncState, val: u64, n: u64) -> ok: bool
// Reverses the bottom n bits of val before writing LSB-first (for Huffman codes).
_write_bits_rev:
	do
		let enc_in @ abi.arg0, val_in @ abi.arg1, n_in @ abi.arg2
		let enc @ abi.s0, n @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rev @ abi.t0, v @ abi.t1, i @ abi.arg3
		let res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			enc := enc_in
			n := n_in
			v := val_in
			rev = 0
			i = 0
			while i <u n do
				rev <<= 1
				a0 := v
				a0 &= 1
				rev |= a0
				v >>= 1
				i += 1
			end
			a0 := enc
			a1 := rev
			a2 := n
			invoke _write_bits
		end
		ret
	end

// _flush_bits(es: *_EncState) -> ok: bool
_flush_bits:
	do
		let es_in @ abi.arg0
		let dst @ abi.arg1, dpos @ abi.arg2, dcap @ abi.arg3
		let bb @ abi.t0, bc @ abi.t1
		let res @ abi.ret0

		bb = mem64[es_in + _EncState.err]
		if bb ~= 0 then
			res = 0
			ret
		end
		bc = mem64[es_in + _EncState.bitcnt]
		if bc == 0 then
			res = 1
			ret
		end
		dst = mem64[es_in + _EncState.dst_ptr]
		dpos = mem64[es_in + _EncState.dst_pos]
		dcap = mem64[es_in + _EncState.dst_cap]
		if dpos >=u dcap then
			bb = 1
			mem64[es_in + _EncState.err] = bb
			res = 0
			ret
		end
		bb = mem64[es_in + _EncState.bitbuf]
		bb &= 0xFF
		mem8[dst + dpos] = bb
		dpos += 1
		mem64[es_in + _EncState.dst_pos] = dpos
		bb = 0
		mem64[es_in + _EncState.bitbuf] = bb
		mem64[es_in + _EncState.bitcnt] = bb
		res = 1
		ret
	end

// _emit_lit(es: *_EncState, sym: u64) -> ok: bool
// Emits fixed Huffman code for literal/length symbol 0..285.
_emit_lit:
	do
		let es_in @ abi.arg0, sym_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let res @ abi.ret0

		frame save abi.lr, align 16
			a0 := es_in
			t0 := sym_in
			if t0 <=u 143 then
				a1 := t0
				a1 += 48
				a2 = 8
			elseif t0 <=u 255 then
				a1 := t0
				a1 += 256
				a2 = 9
			elseif t0 <=u 279 then
				a1 := t0
				a1 -= 256
				a2 = 7
			else
				a1 := t0
				a1 -= 88
				a2 = 8
			end
			invoke _write_bits_rev
		end
		ret
	end

// decompress(p: *const Deflate64Params) -> (out_len: usize, ok: bool)
decompress:
	do
		let p_in @ abi.arg0
		let st @ abi.s0, bfinal @ abi.s1, btype @ abi.s2, i @ abi.s3, n @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hlit: u64, hdist: u64, hclen: u64, mlen: u64, mdist: u64, ok: u64), align 16
			t0 = mem64[p_in + Deflate64Params.scratch]
			t1 = mem64[p_in + Deflate64Params.scratch_len]
			a1 = 75
			a1 <<= 12
			if t0 == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u a1 then
				r0 = 0
				r1 = 0
			else
				st := t0
				a1 = mem64[p_in + Deflate64Params.src_len]
				a2 = mem64[p_in + Deflate64Params.dst]
				a3 = mem64[p_in + Deflate64Params.dst_cap]
				a0 = mem64[p_in + Deflate64Params.src]

				t0 = 1
				if a1 >u 0 then
					if a0 == 0 then
						t0 = 0
					end
				end
				if a3 >u 0 then
					if a2 == 0 then
						t0 = 0
					end
				end
				t1 := a0
				t1 += a1
				if t1 <u a0 then
					t0 = 0
				end
				t1 := a2
				t1 += a3
				if t1 <u a2 then
					t0 = 0
				end
				mem64[stack + frame.ok] = t0

				if t0 ~= 0 then
					mem64[st + _DecState.src_ptr] = a0
					t1 := a0
					t1 += a1
					mem64[st + _DecState.src_end] = t1
					mem64[st + _DecState.dst_base] = a2
					mem64[st + _DecState.dst_ptr] = a2
					t1 := a2
					t1 += a3
					mem64[st + _DecState.dst_end] = t1
					t1 = 0
					mem64[st + _DecState.bitbuf] = t1
					mem64[st + _DecState.bitcnt] = t1

					bfinal = 0
					while bfinal == 0 do
						a0 := st
						a1 = 1
						invoke _read_bits
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						bfinal := r0

						a0 := st
						a1 = 2
						invoke _read_bits
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						btype := r0

						if btype == 3 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end

						if btype == 0 then
							// Stored block: align to byte boundary
							t0 = mem64[st + _DecState.bitcnt]
							t1 := t0
							t1 &= 7
							if t1 ~= 0 then
								a0 := st
								a1 := t1
								invoke _read_bits
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
							end
							a0 := st
							a1 = 16
							invoke _read_bits
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							n := r0
							a0 := st
							a1 = 16
							invoke _read_bits
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t0 := n
							t0 ^= r0
							t1 = 1
							t1 <<= 16
							t1 -= 1
							if t0 ~= t1 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							// Copy n bytes (drain bitbuf first if any, though bitcnt is multiple of 8)
							i = 0
							while i <u n do
								a0 := st
								a1 = 8
								invoke _read_bits
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								t0 = mem64[st + _DecState.dst_ptr]
								t1 = mem64[st + _DecState.dst_end]
								if t0 >=u t1 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								mem8[t0] = r0
								t0 += 1
								mem64[st + _DecState.dst_ptr] = t0
								i += 1
							end
							t0 = mem64[stack + frame.ok]
							if t0 == 0 then
								break
							end
						else
							// Huffman block (btype == 1 fixed, btype == 2 dynamic)
							if btype == 1 then
								a1 := st
								a1 += _DecState.lengths
								i = 0
								while i <u 144 do
									t0 = 8
									mem8[a1 + i] = t0
									i += 1
								end
								while i <u 256 do
									t0 = 9
									mem8[a1 + i] = t0
									i += 1
								end
								while i <u 280 do
									t0 = 7
									mem8[a1 + i] = t0
									i += 1
								end
								while i <u 288 do
									t0 = 8
									mem8[a1 + i] = t0
									i += 1
								end
								a0 := st
								a2 = 288
								a3 := st
								a3 += _DecState.lit_huff
								invoke _huff_build
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end

								a1 := st
								a1 += _DecState.lengths
								i = 0
								while i <u 32 do
									t0 = 5
									mem8[a1 + i] = t0
									i += 1
								end
								a0 := st
								a2 = 32
								a3 := st
								a3 += _DecState.dist_huff
								invoke _huff_build
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
							else
								// Dynamic Huffman block
								a0 := st
								a1 = 5
								invoke _read_bits
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								r0 += 257
								if r0 >u 286 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								mem64[stack + frame.hlit] = r0

								a0 := st
								a1 = 5
								invoke _read_bits
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								r0 += 1
								if r0 >u 32 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								mem64[stack + frame.hdist] = r0

								a0 := st
								a1 = 4
								invoke _read_bits
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								r0 += 4
								mem64[stack + frame.hclen] = r0

								// Zero lengths[0..18]
								a1 := st
								a1 += _DecState.lengths
								i = 0
								t0 = 0
								while i <u 19 do
									mem8[a1 + i] = t0
									i += 1
								end

								// Read hclen 3-bit code lengths
								n = mem64[stack + frame.hclen]
								i = 0
								while i <u n do
									a0 := st
									a1 = 3
									invoke _read_bits
									if r1 == 0 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									addr.near @a2, _cl_order
									t0 = mem8[a2 + i]
									a3 := st
									a3 += _DecState.lengths
									mem8[a3 + t0] = r0
									i += 1
								end
								t0 = mem64[stack + frame.ok]
								if t0 == 0 then
									break
								end

								a0 := st
								a1 := st
								a1 += _DecState.lengths
								a2 = 19
								a3 := st
								a3 += _DecState.cl_huff
								invoke _huff_build
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end

								// Decode hlit + hdist code lengths
								n = mem64[stack + frame.hlit]
								t0 = mem64[stack + frame.hdist]
								n += t0
								i = 0
								while i <u n do
									a0 := st
									a1 := st
									a1 += _DecState.cl_huff
									invoke _huff_decode
									if r1 == 0 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									if r0 <u 16 then
										a2 := st
										a2 += _DecState.lengths
										mem8[a2 + i] = r0
										i += 1
									elseif r0 == 16 then
										if i == 0 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										a0 := st
										a1 = 2
										invoke _read_bits
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										r0 += 3
										t0 := i
										t0 += r0
										if t0 >u n then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										a2 := st
										a2 += _DecState.lengths
										t1 := i
										t1 -= 1
										t1 = mem8[a2 + t1]
										while r0 >u 0 do
											mem8[a2 + i] = t1
											i += 1
											r0 -= 1
										end
									elseif r0 == 17 then
										a0 := st
										a1 = 3
										invoke _read_bits
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										r0 += 3
										t0 := i
										t0 += r0
										if t0 >u n then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										a2 := st
										a2 += _DecState.lengths
										t1 = 0
										while r0 >u 0 do
											mem8[a2 + i] = t1
											i += 1
											r0 -= 1
										end
									else
										a0 := st
										a1 = 7
										invoke _read_bits
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										r0 += 11
										t0 := i
										t0 += r0
										if t0 >u n then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										a2 := st
										a2 += _DecState.lengths
										t1 = 0
										while r0 >u 0 do
											mem8[a2 + i] = t1
											i += 1
											r0 -= 1
										end
									end
								end
								t0 = mem64[stack + frame.ok]
								if t0 == 0 then
									break
								end

								// Build lit/len tree
								a0 := st
								a1 := st
								a1 += _DecState.lengths
								a2 = mem64[stack + frame.hlit]
								a3 := st
								a3 += _DecState.lit_huff
								invoke _huff_build
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end

								// Build dist tree
								a0 := st
								a1 := st
								a1 += _DecState.lengths
								t0 = mem64[stack + frame.hlit]
								a1 += t0
								a2 = mem64[stack + frame.hdist]
								a3 := st
								a3 += _DecState.dist_huff
								invoke _huff_build
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
							end

							// Decode Huffman symbols until EOB (256)
							t0 = 1
							while t0 ~= 0 do
								a0 := st
								a1 := st
								a1 += _DecState.lit_huff
								invoke _huff_decode
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								if r0 <u 256 then
									t0 = mem64[st + _DecState.dst_ptr]
									t1 = mem64[st + _DecState.dst_end]
									if t0 >=u t1 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									mem8[t0] = r0
									t0 += 1
									mem64[st + _DecState.dst_ptr] = t0
								elseif r0 == 256 then
									break
								else
									// Length code 257..285 (286..287 are invalid)
									if r0 >u 285 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									n := r0
									n -= 257
									addr.near @a2, _len_base
									t0 := n
									t0 <<= 1
									t1 = mem16[a2 + t0]
									mem64[stack + frame.mlen] = t1
									addr.near @a2, _len_extra
									t0 = mem8[a2 + n]
									if t0 >u 0 then
										a0 := st
										a1 := t0
										invoke _read_bits
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										t1 = mem64[stack + frame.mlen]
										t1 += r0
										mem64[stack + frame.mlen] = t1
									end

									// Decode distance code 0..31
									a0 := st
									a1 := st
									a1 += _DecState.dist_huff
									invoke _huff_decode
									if r1 == 0 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									if r0 >u 31 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									n := r0
									addr.near @a2, _dist_base
									t0 := n
									t0 <<= 1
									t1 = mem16[a2 + t0]
									mem64[stack + frame.mdist] = t1
									addr.near @a2, _dist_extra
									t0 = mem8[a2 + n]
									if t0 >u 0 then
										a0 := st
										a1 := t0
										invoke _read_bits
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										t1 = mem64[stack + frame.mdist]
										t1 += r0
										mem64[stack + frame.mdist] = t1
									end

									// Validate distance & copy match
									a0 = mem64[st + _DecState.dst_ptr]
									a1 = mem64[st + _DecState.dst_base]
									a2 = mem64[st + _DecState.dst_end]
									t0 = mem64[stack + frame.mdist]
									t1 := a0
									t1 -= a1
									if t0 == 0 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									if t0 >u t1 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									t1 = 1
									t1 <<= 16
									if t0 >u t1 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									n = mem64[stack + frame.mlen]
									t1 := a2
									t1 -= a0
									if n >u t1 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end

									a3 := a0
									a3 -= t0
									i = 0
									while i <u n do
										t1 = mem8[a3 + i]
										mem8[a0 + i] = t1
										i += 1
									end
									a0 += n
									mem64[st + _DecState.dst_ptr] = a0
								end
								t0 = 1
							end
							t0 = mem64[stack + frame.ok]
							if t0 == 0 then
								break
							end
						end
					end
				end

				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					r0 = 0
					r1 = 0
				else
					r0 = mem64[st + _DecState.dst_ptr]
					t1 = mem64[st + _DecState.dst_base]
					r0 -= t1
					r1 = 1
				end
			end
		end
		ret
	end

// compress(p: *const Deflate64Params) -> (out_len: usize, ok: bool)
// Emits a single BFINAL=1 Fixed-Huffman Deflate64 stream exploiting 64 KiB window
// (distance codes 30..31) and length code 285 (matches up to 65538 bytes).
compress:
	do
		let p_in @ abi.arg0
		let enc @ abi.s0, src @ abi.s1, slen @ abi.s2, pos @ abi.s3, best_len @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(best_dist: u64, hhead: u64, hprev: u64, steps: u64, cand: u64, ok: u64), align 16
			t0 = mem64[p_in + Deflate64Params.scratch]
			t1 = mem64[p_in + Deflate64Params.scratch_len]
			a1 = 75
			a1 <<= 12
			if t0 == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u a1 then
				r0 = 0
				r1 = 0
			else
				enc := t0
				src = mem64[p_in + Deflate64Params.src]
				slen = mem64[p_in + Deflate64Params.src_len]
				a2 = mem64[p_in + Deflate64Params.dst]
				a3 = mem64[p_in + Deflate64Params.dst_cap]

				t0 = 1
				if slen >u 0 then
					if src == 0 then
						t0 = 0
					end
				end
				if a3 >u 0 then
					if a2 == 0 then
						t0 = 0
					end
				end
				mem64[stack + frame.ok] = t0

				if t0 ~= 0 then
					mem64[enc + _EncState.dst_ptr] = a2
					t1 = 0
					mem64[enc + _EncState.dst_pos] = t1
					mem64[enc + _EncState.dst_cap] = a3
					mem64[enc + _EncState.bitbuf] = t1
					mem64[enc + _EncState.bitcnt] = t1
					mem64[enc + _EncState.err] = t1

					// Zero hash_head[0..8191]
					a0 := enc
					a0 += _EncState.hash_head
					mem64[stack + frame.hhead] = a0
					a1 := enc
					t0 = 1
					t0 <<= 15
					a1 += t0
					a1 += _EncState.hash_head
					mem64[stack + frame.hprev] = a1

					pos = 0
					t0 = 0
					a2 = 1
					a2 <<= 13
					while pos <u a2 do
						t1 := pos
						t1 <<= 2
						mem32[a0 + t1] = t0
						pos += 1
					end

					// Emit block header: BFINAL=1 (1 bit), BTYPE=01 fixed Huffman (2 bits) => 0b011 = 3
					a0 := enc
					a1 = 3
					a2 = 3
					invoke _write_bits
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
					end

					pos = 0
					while pos <u slen do
						t0 = mem64[stack + frame.ok]
						if t0 == 0 then
							break
						end

						best_len = 0
						t0 = 0
						mem64[stack + frame.best_dist] = t0

						// Need at least 3 bytes remaining for hash & match
						t0 := slen
						t0 -= pos
						if t0 >=u 3 then
							// Compute 3-byte hash
							t0 = mem8[src + pos]
							t1 := pos
							t1 += 1
							a0 = mem8[src + t1]
							t1 += 1
							a1 = mem8[src + t1]
							t0 <<= 5
							t0 ^= a0
							t0 <<= 5
							t0 ^= a1
							t0 &= _HASH_MASK
							t0 <<= 2

							a2 = mem64[stack + frame.hhead]
							a3 = mem64[stack + frame.hprev]
							a0 = mem32[a2 + t0]
							// Insert current pos+1 into hash chain
							t1 := pos
							t1 &= _WINDOW_MASK
							t1 <<= 2
							mem32[a3 + t1] = a0
							t1 := pos
							t1 += 1
							mem32[a2 + t0] = t1

							// Walk hash chain (cand stores 1-based position)
							mem64[stack + frame.cand] = a0
							t0 = _CHAIN_LIMIT
							mem64[stack + frame.steps] = t0

							while a0 ~= 0 do
								t0 = mem64[stack + frame.steps]
								if t0 == 0 then
									break
								end
								t0 -= 1
								mem64[stack + frame.steps] = t0

								a0 -= 1
								if a0 >=u pos then
									break
								end
								a1 := pos
								a1 -= a0
								t0 = 1
								t0 <<= 16
								if a1 >u t0 then
									break
								end

								// Compute max possible match length (min(slen - pos, _MAX_MATCH))
								a2 := slen
								a2 -= pos
								t0 += 2
								if a2 >u t0 then
									a2 := t0
								end

								// Compare bytes
								a3 = 0
								while a3 <u a2 do
									t0 := a0
									t0 += a3
									t0 = mem8[src + t0]
									t1 := pos
									t1 += a3
									t1 = mem8[src + t1]
									if t0 ~= t1 then
										break
									end
									a3 += 1
								end

								if a3 >=u 3 then
									if a3 >u best_len then
										best_len := a3
										mem64[stack + frame.best_dist] = a1
										t0 = 1
										t0 <<= 12
										if best_len >=u t0 then
											break
										end
									end
								end

								// Next in chain
								t0 := a0
								t0 &= _WINDOW_MASK
								t0 <<= 2
								a2 = mem64[stack + frame.hprev]
								a0 = mem32[a2 + t0]
								mem64[stack + frame.cand] = a0
							end
						end

						if best_len <u 3 then
							// Emit literal
							t0 = mem8[src + pos]
							a0 := enc
							a1 := t0
							invoke _emit_lit
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							pos += 1
						else
							// Emit length symbol
							if best_len >=u 258 then
								// Deflate64 code 285 + 16 extra bits (len - 3)
								a0 := enc
								a1 = 285
								invoke _emit_lit
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								a0 := enc
								a1 := best_len
								a1 -= 3
								a2 = 16
								invoke _write_bits
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
							else
								// Find length code 0..27 (symbols 257..284)
								// Use a1 as index (not a0, since win64_x64 clobbers rcx = a0 on shl!)
								addr.near @a2, _len_base
								a1 = 0
								while a1 <u 28 do
									t0 := a1
									t0 <<= 1
									t1 = mem16[a2 + t0]
									addr.near @a3, _len_extra
									a3 = mem8[a3 + a1]
									t0 = 1
									if_arch x86
										if_abi win64_x64
											mov rcx, @a3
										else
										end
										shl @t0, cl
									elseif_arch aarch64
										lsl @t0, @t0, @a3
									end
									t0 += t1
									if best_len <u t0 then
										break
									end
									a1 += 1
								end
								// Emit symbol 257 + a1
								mem64[stack + frame.steps] = a1
								a1 += 257
								a0 := enc
								invoke _emit_lit
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								a0 = mem64[stack + frame.steps]
								addr.near @a2, _len_extra
								t0 = mem8[a2 + a0]
								if t0 >u 0 then
									addr.near @a3, _len_base
									a1 := a0
									a1 <<= 1
									t1 = mem16[a3 + a1]
									a1 := best_len
									a1 -= t1
									a0 := enc
									a2 := t0
									invoke _write_bits
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
								end
							end

							// Emit distance code 0..31 (5-bit fixed Huffman + extra bits)
							// Use a1 as index (not a0, since win64_x64 clobbers rcx = a0 on shl!)
							addr.near @a2, _dist_base
							a1 = 0
							while a1 <u 31 do
								t0 := a1
								t0 <<= 1
								t1 = mem16[a2 + t0]
								addr.near @a3, _dist_extra
								a3 = mem8[a3 + a1]
								r0 = 1
								if_arch x86
									if_abi win64_x64
										mov rcx, @a3
									else
									end
									shl @r0, cl
								elseif_arch aarch64
									lsl @r0, @r0, @a3
								end
								r0 += t1
								t0 = mem64[stack + frame.best_dist]
								if t0 <u r0 then
									break
								end
								a1 += 1
							end
							mem64[stack + frame.steps] = a1
							a0 := enc
							a2 = 5
							invoke _write_bits_rev
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							a0 = mem64[stack + frame.steps]
							addr.near @a2, _dist_extra
							t0 = mem8[a2 + a0]
							if t0 >u 0 then
								addr.near @a3, _dist_base
								a1 := a0
								a1 <<= 1
								t1 = mem16[a3 + a1]
								a1 = mem64[stack + frame.best_dist]
								a1 -= t1
								a0 := enc
								a2 := t0
								invoke _write_bits
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
							end

							// Advance pos and insert intermediate positions into hash table (up to 64 for speed)
							t0 = 1
							mem64[stack + frame.steps] = t0
							t1 := best_len
							if t1 >u 64 then
								t1 = 64
							end
							mem64[stack + frame.cand] = t1
							while t0 <u t1 do
								a0 := pos
								a0 += t0
								a1 := slen
								a1 -= a0
								if a1 <u 3 then
									break
								end
								a2 = mem8[src + a0]
								a1 := a0
								a1 += 1
								a3 = mem8[src + a1]
								a1 += 1
								t1 = mem8[src + a1]
								a2 <<= 5
								a2 ^= a3
								a2 <<= 5
								a2 ^= t1
								a2 &= _HASH_MASK
								a2 <<= 2
								a3 = mem64[stack + frame.hhead]
								t1 = mem32[a3 + a2]
								a1 := a0
								a1 &= _WINDOW_MASK
								a1 <<= 2
								a3 = mem64[stack + frame.hprev]
								mem32[a3 + a1] = t1
								a3 = mem64[stack + frame.hhead]
								a0 += 1
								mem32[a3 + a2] = a0
								t0 = mem64[stack + frame.steps]
								t0 += 1
								mem64[stack + frame.steps] = t0
								t1 = mem64[stack + frame.cand]
							end
							pos += best_len
						end
					end

					// Emit EOB (256) and flush remaining bits
					t0 = mem64[stack + frame.ok]
					if t0 ~= 0 then
						a0 := enc
						a1 = 256
						invoke _emit_lit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
						else
							a0 := enc
							invoke _flush_bits
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
							end
						end
					end
				end

				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					r0 = 0
					r1 = 0
				else
					r0 = mem64[enc + _EncState.dst_pos]
					r1 = 1
				end
			end
		end
		ret
	end
end
