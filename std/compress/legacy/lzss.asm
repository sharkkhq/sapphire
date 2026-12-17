// std/compress/legacy/lzss.asm — Layer 1: Classic LZSS + GBA/NDS BIOS LZ10 & LZ11 (6-ABI Portable)
// Formats:
//   - Classic Storer & Szymanski LZSS (12-bit offset 1..4096, 4-bit length 3..18, 8-item LSB flag byte)
//   - Nintendo GBA/NDS BIOS LZ10 (0x10 4-byte header, MSB flag byte, 12-bit disp d-1, 4-bit len l-3)
//   - Nintendo NDS/3DS BIOS LZ11 (0x11 4/8-byte header, MSB flag byte, extended 2/3/4-byte matches up to 65808)
// Dependencies: none (zero OS/syscall references, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

WINDOW_SIZE = 4096
MIN_MATCH = 3
MAX_MATCH = 18
LZ10_MAGIC = 0x10
LZ11_MAGIC = 0x11
LZ11_MAX_MATCH = 65808

// ---- 6-ABI Parameter Descriptor (48 bytes) ----
struct LzssParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
end

assert LzssParams.src == 0
assert LzssParams.src_len == 8
assert LzssParams.dst == 16
assert LzssParams.dst_cap == 24
assert LzssParams.scratch == 32
assert LzssParams.scratch_len == 40
assert LzssParams.SIZE == 48
assert LzssParams.ALIGN == 8

// ============================================================================
// Contracts (6-ABI Portable, <= 4 Register Args, Pin-Safe)
// ============================================================================

// hydro: function compress(p: *const LzssParams): (usize, bool)
contract compress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract decompress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function gba_lz10_compress(p: *const LzssParams): (usize, bool)
contract gba_lz10_compress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function gba_lz10_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract gba_lz10_decompress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function gba_lz11_compress(p: *const LzssParams): (usize, bool)
contract gba_lz11_compress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function gba_lz11_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract gba_lz11_decompress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// Internal helper contract: _find_match(src, src_len, ip, max_match) -> (best_len, best_disp)
contract _find_match
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Private sliding-window match finder (4096-byte window, supports RLE overlap disp >= 1)
// Inputs:  arg0 = src, arg1 = src_len, arg2 = ip, arg3 = max_match
// Outputs: ret0 = best_len (0 if < 3), ret1 = best_disp (1..4096)
_find_match:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_ip @ abi.s1, s_maxl @ abi.s2, s_blen @ abi.s3, s_bdisp @ abi.s4

		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		t0 := a1
		t0 -= a2
		if t0 <u 3 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(win_start: u64, first_byte: u64), align 16
			s_src := a0
			s_ip := a2
			// s_maxl = min(max_match, src_len - ip)
			if t0 <u a3 then
				s_maxl := t0
			else
				s_maxl := a3
			end
			s_blen = 0
			s_bdisp = 0

			// win_start = (ip > 4096) ? (ip - 4096) : 0
			movi @t1, WINDOW_SIZE
			if s_ip >u t1 then
				t0 := s_ip
				t0 -= t1
			else
				t0 = 0
			end
			mem64[stack + frame.win_start] = t0

			t0 = mem8[s_src + s_ip]
			mem64[stack + frame.first_byte] = t0

			// Scan cand from ip - 1 down to win_start
			a0 := s_ip
			a0 -= 1
			.fm_loop:
			t0 = mem8[s_src + a0]
			t1 = mem64[stack + frame.first_byte]
			if t0 == t1 then
				// Quick reject using current best_len byte if s_blen >= 3
				if s_blen >=u 3 then
					t0 := a0
					t0 += s_blen
					t0 = mem8[s_src + t0]
					t1 := s_ip
					t1 += s_blen
					t1 = mem8[s_src + t1]
					if t0 ~= t1 then
						goto .fm_next
					end
				end
				// Measure match length up to s_maxl
				a1 = 1
				while a1 <u s_maxl do
					t0 := a0
					t0 += a1
					t0 = mem8[s_src + t0]
					t1 := s_ip
					t1 += a1
					t1 = mem8[s_src + t1]
					if t0 ~= t1 then
						break
					end
					a1 += 1
				end
				if a1 >u s_blen then
					if a1 >=u 3 then
						s_blen := a1
						s_bdisp := s_ip
						s_bdisp -= a0
						if s_blen == s_maxl then
							goto .fm_done
						end
					end
				end
			end

			.fm_next:
			t0 = mem64[stack + frame.win_start]
			if a0 <=u t0 then
				goto .fm_done
			end
			a0 -= 1
			goto .fm_loop

			.fm_done:
			r0 := s_blen
			r1 := s_bdisp
		end
		ret
	end

// ---- Classic Storer & Szymanski LZSS ----
// 8-item LSB flag byte: bit = 1 -> literal (1 byte); bit = 0 -> match (2 bytes LE: ((disp-1) << 4) | (len-3))

compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_ip @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64, flag_pos: u64, flags_val: u64, bit_mask: u64), align 16
			s_src = mem64[a0 + LzssParams.src]
			s_slen = mem64[a0 + LzssParams.src_len]
			s_dst = mem64[a0 + LzssParams.dst]
			s_dcap = mem64[a0 + LzssParams.dst_cap]

			if s_slen == 0 then
				r0 = 0
				r1 = 1
				goto .lzss_c_done
			end
			if s_src == 0 then
				goto .lzss_c_err
			end
			if s_dst == 0 then
				goto .lzss_c_err
			end

			s_ip = 0
			t0 = 0
			mem64[stack + frame.op] = t0

			while s_ip <u s_slen do
				// Reserve flag byte
				a0 = mem64[stack + frame.op]
				if a0 >=u s_dcap then
					goto .lzss_c_err
				end
				mem64[stack + frame.flag_pos] = a0
				t0 = 0
				mem8[s_dst + a0] = t0
				a0 += 1
				mem64[stack + frame.op] = a0
				mem64[stack + frame.flags_val] = t0
				t0 = 1
				mem64[stack + frame.bit_mask] = t0

				.lzss_c_item:
				t0 = mem64[stack + frame.bit_mask]
				if t0 >u 128 then
					goto .lzss_c_grp_done
				end
				if s_ip >=u s_slen then
					goto .lzss_c_grp_done
				end

				a0 := s_src
				a1 := s_slen
				a2 := s_ip
				a3 = MAX_MATCH
				invoke _find_match
				// Save r1 (best_disp) into a3 first, then r0 (best_len) into a2 (a2==rdx==r1 on sysv_x64)
				a3 := r1
				a2 := r0
				if a2 >=u 3 then
					// Match: flag bit = 0, emit 2-byte LE ((disp-1)<<4) | (len-3)
					a0 = mem64[stack + frame.op]
					t0 := a0
					t0 += 2
					if t0 >u s_dcap then
						goto .lzss_c_err
					end
					t0 := a3
					t0 -= 1
					t0 <<= 4
					t1 := a2
					t1 -= 3
					t0 |= t1
					mem8[s_dst + a0] = t0
					t0 >>= 8
					a0 += 1
					mem8[s_dst + a0] = t0
					a0 += 1
					mem64[stack + frame.op] = a0
					s_ip += a2
				else
					// Literal: flag bit = 1, emit 1 byte
					a0 = mem64[stack + frame.op]
					if a0 >=u s_dcap then
						goto .lzss_c_err
					end
					t0 = mem8[s_src + s_ip]
					mem8[s_dst + a0] = t0
					a0 += 1
					mem64[stack + frame.op] = a0
					s_ip += 1

					t0 = mem64[stack + frame.flags_val]
					t1 = mem64[stack + frame.bit_mask]
					t0 |= t1
					mem64[stack + frame.flags_val] = t0
				end

				t0 = mem64[stack + frame.bit_mask]
				t0 <<= 1
				mem64[stack + frame.bit_mask] = t0
				goto .lzss_c_item

				.lzss_c_grp_done:
				a0 = mem64[stack + frame.flag_pos]
				t0 = mem64[stack + frame.flags_val]
				mem8[s_dst + a0] = t0
			end

			r0 = mem64[stack + frame.op]
			r1 = 1
			goto .lzss_c_done

			.lzss_c_err:
			r0 = 0
			r1 = 0

			.lzss_c_done:
		end
		ret
	end

decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_op @ abi.s4

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_src := a0
			s_slen := a1
			s_dst := a2
			s_dcap := a3
			s_op = 0
			a0 = 0

			while a0 <u s_slen do
				a1 = mem8[s_src + a0]
				a0 += 1
				a2 = 0
				while a2 <u 8 do
					if a0 >=u s_slen then
						break
					end
					t0 := a1
					t0 &= 1
					a1 >>= 1
					if t0 ~= 0 then
						// Literal byte
						if s_op >=u s_dcap then
							goto .lzss_d_err
						end
						t0 = mem8[s_src + a0]
						a0 += 1
						mem8[s_dst + s_op] = t0
						s_op += 1
					else
						// 2-byte match reference
						t0 := a0
						t0 += 2
						if t0 >u s_slen then
							goto .lzss_d_err
						end
						t0 = mem8[s_src + a0]
						a0 += 1
						t1 = mem8[s_src + a0]
						a0 += 1
						t1 <<= 8
						t0 |= t1
						// disp = (raw >> 4) + 1, len = (raw & 0xF) + 3
						a3 := t0
						a3 &= 0x0F
						a3 += 3
						t0 >>= 4
						t0 += 1
						if t0 >u s_op then
							goto .lzss_d_err
						end
						t1 := s_op
						t1 += a3
						if t1 >u s_dcap then
							goto .lzss_d_err
						end
						// Byte-by-byte copy for overlapping RLE matches
						while a3 >u 0 do
							t1 := s_op
							t1 -= t0
							t1 = mem8[s_dst + t1]
							mem8[s_dst + s_op] = t1
							s_op += 1
							a3 -= 1
						end
					end
					a2 += 1
				end
			end

			r0 := s_op
			r1 = 1
			goto .lzss_d_done

			.lzss_d_err:
			r0 = 0
			r1 = 0

			.lzss_d_done:
		end
		ret
	end

// ---- GBA / NDS BIOS LZ10 ----
// Header: [0x10, size_lo, size_mid, size_hi]
// Flag byte MSB-first: bit 0 = literal, bit 1 = 2-byte BE match (len-3 in top 4 bits, disp-1 in low 12 bits)

gba_lz10_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_ip @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64, flag_pos: u64, flags_val: u64, bit_mask: u64), align 16
			s_src = mem64[a0 + LzssParams.src]
			s_slen = mem64[a0 + LzssParams.src_len]
			s_dst = mem64[a0 + LzssParams.dst]
			s_dcap = mem64[a0 + LzssParams.dst_cap]

			if s_dst == 0 then
				goto .lz10_c_err
			end
			if s_dcap <u 4 then
				goto .lz10_c_err
			end
			movi @t0, 0xFFFFFF
			if s_slen >u t0 then
				goto .lz10_c_err
			end
			if s_slen >u 0 then
				if s_src == 0 then
					goto .lz10_c_err
				end
			end

			// Write 4-byte GBA LZ10 header
			t0 = LZ10_MAGIC
			mem8[s_dst + 0] = t0
			t0 := s_slen
			mem8[s_dst + 1] = t0
			t0 >>= 8
			mem8[s_dst + 2] = t0
			t0 >>= 8
			mem8[s_dst + 3] = t0
			t0 = 4
			mem64[stack + frame.op] = t0
			s_ip = 0

			while s_ip <u s_slen do
				a0 = mem64[stack + frame.op]
				if a0 >=u s_dcap then
					goto .lz10_c_err
				end
				mem64[stack + frame.flag_pos] = a0
				t0 = 0
				mem8[s_dst + a0] = t0
				a0 += 1
				mem64[stack + frame.op] = a0
				mem64[stack + frame.flags_val] = t0
				t0 = 0x80
				mem64[stack + frame.bit_mask] = t0

				.lz10_c_item:
				t0 = mem64[stack + frame.bit_mask]
				if t0 == 0 then
					goto .lz10_c_grp_done
				end
				if s_ip >=u s_slen then
					goto .lz10_c_grp_done
				end

				a0 := s_src
				a1 := s_slen
				a2 := s_ip
				a3 = MAX_MATCH
				invoke _find_match
				a3 := r1
				a2 := r0
				if a2 >=u 3 then
					// Match: set MSB flag bit, emit 2-byte BE: ((len-3)<<4 | (disp-1)>>8), (disp-1)&0xFF
					a0 = mem64[stack + frame.op]
					t0 := a0
					t0 += 2
					if t0 >u s_dcap then
						goto .lz10_c_err
					end
					t0 := a2
					t0 -= 3
					t0 <<= 4
					t1 := a3
					t1 -= 1
					a1 := t1
					a1 >>= 8
					t0 |= a1
					mem8[s_dst + a0] = t0
					a0 += 1
					mem8[s_dst + a0] = t1
					a0 += 1
					mem64[stack + frame.op] = a0
					s_ip += a2

					t0 = mem64[stack + frame.flags_val]
					t1 = mem64[stack + frame.bit_mask]
					t0 |= t1
					mem64[stack + frame.flags_val] = t0
				else
					// Literal: flag bit = 0
					a0 = mem64[stack + frame.op]
					if a0 >=u s_dcap then
						goto .lz10_c_err
					end
					t0 = mem8[s_src + s_ip]
					mem8[s_dst + a0] = t0
					a0 += 1
					mem64[stack + frame.op] = a0
					s_ip += 1
				end

				t0 = mem64[stack + frame.bit_mask]
				t0 >>= 1
				mem64[stack + frame.bit_mask] = t0
				goto .lz10_c_item

				.lz10_c_grp_done:
				a0 = mem64[stack + frame.flag_pos]
				t0 = mem64[stack + frame.flags_val]
				mem8[s_dst + a0] = t0
			end

			r0 = mem64[stack + frame.op]
			r1 = 1
			goto .lz10_c_done

			.lz10_c_err:
			r0 = 0
			r1 = 0

			.lz10_c_done:
		end
		ret
	end

gba_lz10_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_outlen @ abi.s3, s_op @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a1 <u 4 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_src := a0
			s_slen := a1
			s_dst := a2

			t0 = mem8[s_src + 0]
			if t0 ~= LZ10_MAGIC then
				goto .lz10_d_err
			end
			t0 = mem8[s_src + 1]
			t1 = mem8[s_src + 2]
			t1 <<= 8
			t0 |= t1
			t1 = mem8[s_src + 3]
			t1 <<= 16
			t0 |= t1
			s_outlen := t0

			if s_outlen == 0 then
				r0 = 0
				r1 = 1
				goto .lz10_d_done
			end
			if s_dst == 0 then
				goto .lz10_d_err
			end
			if s_outlen >u a3 then
				goto .lz10_d_err
			end

			s_op = 0
			a0 = 4

			while s_op <u s_outlen do
				if a0 >=u s_slen then
					goto .lz10_d_err
				end
				a1 = mem8[s_src + a0]
				a0 += 1
				a2 = 0
				while a2 <u 8 do
					if s_op >=u s_outlen then
						break
					end
					t0 := a1
					t0 &= 0x80
					a1 <<= 1
					if t0 == 0 then
						// Literal
						if a0 >=u s_slen then
							goto .lz10_d_err
						end
						t0 = mem8[s_src + a0]
						a0 += 1
						mem8[s_dst + s_op] = t0
						s_op += 1
					else
						// 2-byte BE match
						t0 := a0
						t0 += 2
						if t0 >u s_slen then
							goto .lz10_d_err
						end
						t0 = mem8[s_src + a0]
						a0 += 1
						t1 = mem8[s_src + a0]
						a0 += 1
						a3 := t0
						a3 >>= 4
						a3 += 3
						t0 &= 0x0F
						t0 <<= 8
						t0 |= t1
						t0 += 1
						if t0 >u s_op then
							goto .lz10_d_err
						end
						t1 := s_op
						t1 += a3
						if t1 >u s_outlen then
							goto .lz10_d_err
						end
						while a3 >u 0 do
							t1 := s_op
							t1 -= t0
							t1 = mem8[s_dst + t1]
							mem8[s_dst + s_op] = t1
							s_op += 1
							a3 -= 1
						end
					end
					a2 += 1
				end
			end

			r0 := s_op
			r1 = 1
			goto .lz10_d_done

			.lz10_d_err:
			r0 = 0
			r1 = 0

			.lz10_d_done:
		end
		ret
	end

// ---- NDS / 3DS BIOS LZ11 ----
// Header: [0x11, size_lo, size_mid, size_hi] (or 0 in 24-bit + 4-byte LE size if > 0xFFFFFF)
// Flag byte MSB-first: bit 0 = literal, bit 1 = extended 2/3/4-byte match (len up to 65808, disp 1..4096)

gba_lz11_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_ip @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64, flag_pos: u64, flags_val: u64, bit_mask: u64), align 16
			s_src = mem64[a0 + LzssParams.src]
			s_slen = mem64[a0 + LzssParams.src_len]
			s_dst = mem64[a0 + LzssParams.dst]
			s_dcap = mem64[a0 + LzssParams.dst_cap]

			if s_dst == 0 then
				goto .lz11_c_err
			end
			if s_slen >u 0 then
				if s_src == 0 then
					goto .lz11_c_err
				end
			end
			t0 := s_slen
			t0 >>= 32
			if t0 ~= 0 then
				goto .lz11_c_err
			end

			movi @t0, 0xFFFFFF
			if s_slen <=u t0 then
				if s_dcap <u 4 then
					goto .lz11_c_err
				end
				t0 = LZ11_MAGIC
				mem8[s_dst + 0] = t0
				t0 := s_slen
				mem8[s_dst + 1] = t0
				t0 >>= 8
				mem8[s_dst + 2] = t0
				t0 >>= 8
				mem8[s_dst + 3] = t0
				t0 = 4
				mem64[stack + frame.op] = t0
			else
				if s_dcap <u 8 then
					goto .lz11_c_err
				end
				t0 = LZ11_MAGIC
				mem8[s_dst + 0] = t0
				t0 = 0
				mem8[s_dst + 1] = t0
				mem8[s_dst + 2] = t0
				mem8[s_dst + 3] = t0
				t0 := s_slen
				mem8[s_dst + 4] = t0
				t0 >>= 8
				mem8[s_dst + 5] = t0
				t0 >>= 8
				mem8[s_dst + 6] = t0
				t0 >>= 8
				mem8[s_dst + 7] = t0
				t0 = 8
				mem64[stack + frame.op] = t0
			end

			s_ip = 0
			while s_ip <u s_slen do
				a0 = mem64[stack + frame.op]
				if a0 >=u s_dcap then
					goto .lz11_c_err
				end
				mem64[stack + frame.flag_pos] = a0
				t0 = 0
				mem8[s_dst + a0] = t0
				a0 += 1
				mem64[stack + frame.op] = a0
				mem64[stack + frame.flags_val] = t0
				t0 = 0x80
				mem64[stack + frame.bit_mask] = t0

				.lz11_c_item:
				t0 = mem64[stack + frame.bit_mask]
				if t0 == 0 then
					goto .lz11_c_grp_done
				end
				if s_ip >=u s_slen then
					goto .lz11_c_grp_done
				end

				a0 := s_src
				a1 := s_slen
				a2 := s_ip
				movi @a3, LZ11_MAX_MATCH
				invoke _find_match
				a3 := r0
				a2 := r1
				if a3 >=u 3 then
					// Set MSB flag bit
					t0 = mem64[stack + frame.flags_val]
					t1 = mem64[stack + frame.bit_mask]
					t0 |= t1
					mem64[stack + frame.flags_val] = t0

					a0 = mem64[stack + frame.op]
					a2 -= 1
					if a3 <=u 16 then
						// 2-byte match: b0 = ((len-1)<<4) | (d>>8), b1 = d&0xFF
						t0 := a0
						t0 += 2
						if t0 >u s_dcap then
							goto .lz11_c_err
						end
						t0 := a3
						t0 -= 1
						t0 <<= 4
						t1 := a2
						t1 >>= 8
						t0 |= t1
						mem8[s_dst + a0] = t0
						a0 += 1
						mem8[s_dst + a0] = a2
						a0 += 1
						mem64[stack + frame.op] = a0
					elseif a3 <=u 272 then
						// 3-byte match: v = len - 0x11
						// b0 = v >> 4, b1 = ((v & 0xF) << 4) | (d >> 8), b2 = d & 0xFF
						t0 := a0
						t0 += 3
						if t0 >u s_dcap then
							goto .lz11_c_err
						end
						a1 := a3
						a1 -= 0x11
						t0 := a1
						t0 >>= 4
						mem8[s_dst + a0] = t0
						a0 += 1
						t0 := a1
						t0 &= 0x0F
						t0 <<= 4
						t1 := a2
						t1 >>= 8
						t0 |= t1
						mem8[s_dst + a0] = t0
						a0 += 1
						mem8[s_dst + a0] = a2
						a0 += 1
						mem64[stack + frame.op] = a0
					else
						// 4-byte match: v = len - 0x111
						// b0 = 0x10 | (v >> 12), b1 = (v >> 4) & 0xFF, b2 = ((v & 0xF) << 4) | (d >> 8), b3 = d & 0xFF
						t0 := a0
						t0 += 4
						if t0 >u s_dcap then
							goto .lz11_c_err
						end
						a1 := a3
						a1 -= 0x111
						t0 := a1
						t0 >>= 12
						t0 |= 0x10
						mem8[s_dst + a0] = t0
						a0 += 1
						t0 := a1
						t0 >>= 4
						mem8[s_dst + a0] = t0
						a0 += 1
						t0 := a1
						t0 &= 0x0F
						t0 <<= 4
						t1 := a2
						t1 >>= 8
						t0 |= t1
						mem8[s_dst + a0] = t0
						a0 += 1
						mem8[s_dst + a0] = a2
						a0 += 1
						mem64[stack + frame.op] = a0
					end
					s_ip += a3
				else
					a0 = mem64[stack + frame.op]
					if a0 >=u s_dcap then
						goto .lz11_c_err
					end
					t0 = mem8[s_src + s_ip]
					mem8[s_dst + a0] = t0
					a0 += 1
					mem64[stack + frame.op] = a0
					s_ip += 1
				end

				t0 = mem64[stack + frame.bit_mask]
				t0 >>= 1
				mem64[stack + frame.bit_mask] = t0
				goto .lz11_c_item

				.lz11_c_grp_done:
				a0 = mem64[stack + frame.flag_pos]
				t0 = mem64[stack + frame.flags_val]
				mem8[s_dst + a0] = t0
			end

			r0 = mem64[stack + frame.op]
			r1 = 1
			goto .lz11_c_done

			.lz11_c_err:
			r0 = 0
			r1 = 0

			.lz11_c_done:
		end
		ret
	end

gba_lz11_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_outlen @ abi.s3, s_op @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a1 <u 4 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_src := a0
			s_slen := a1
			s_dst := a2

			t0 = mem8[s_src + 0]
			if t0 ~= LZ11_MAGIC then
				goto .lz11_d_err
			end
			t0 = mem8[s_src + 1]
			t1 = mem8[s_src + 2]
			t1 <<= 8
			t0 |= t1
			t1 = mem8[s_src + 3]
			t1 <<= 16
			t0 |= t1
			s_outlen := t0
			a0 = 4

			if s_outlen == 0 then
				if s_slen == 4 then
					r0 = 0
					r1 = 1
					goto .lz11_d_done
				end
				if s_slen <u 8 then
					goto .lz11_d_err
				end
				t0 = mem8[s_src + 4]
				t1 = mem8[s_src + 5]
				t1 <<= 8
				t0 |= t1
				t1 = mem8[s_src + 6]
				t1 <<= 16
				t0 |= t1
				t1 = mem8[s_src + 7]
				t1 <<= 24
				t0 |= t1
				s_outlen := t0
				a0 = 8
				if s_outlen == 0 then
					r0 = 0
					r1 = 1
					goto .lz11_d_done
				end
			end

			if s_dst == 0 then
				goto .lz11_d_err
			end
			if s_outlen >u a3 then
				goto .lz11_d_err
			end

			s_op = 0
			while s_op <u s_outlen do
				if a0 >=u s_slen then
					goto .lz11_d_err
				end
				a1 = mem8[s_src + a0]
				a0 += 1
				a2 = 0
				while a2 <u 8 do
					if s_op >=u s_outlen then
						break
					end
					t0 := a1
					t0 &= 0x80
					a1 <<= 1
					if t0 == 0 then
						// Literal
						if a0 >=u s_slen then
							goto .lz11_d_err
						end
						t0 = mem8[s_src + a0]
						a0 += 1
						mem8[s_dst + s_op] = t0
						s_op += 1
					else
						// Extended match
						if a0 >=u s_slen then
							goto .lz11_d_err
						end
						t0 = mem8[s_src + a0]
						a0 += 1
						t1 := t0
						t1 >>= 4
						if t1 == 0 then
							// 3-byte match: len = (((b0 & 0xF) << 4) | (b1 >> 4)) + 0x11
							// disp = (((b1 & 0xF) << 8) | b2) + 1
							t1 := a0
							t1 += 2
							if t1 >u s_slen then
								goto .lz11_d_err
							end
							a3 := t0
							a3 &= 0x0F
							a3 <<= 4
							t0 = mem8[s_src + a0]
							a0 += 1
							t1 := t0
							t1 >>= 4
							a3 |= t1
							a3 += 0x11
							t0 &= 0x0F
							t0 <<= 8
							t1 = mem8[s_src + a0]
							a0 += 1
							t0 |= t1
							t0 += 1
						elseif t1 == 1 then
							// 4-byte match: len = (((b0 & 0xF) << 12) | (b1 << 4) | (b2 >> 4)) + 0x111
							// disp = (((b2 & 0xF) << 8) | b3) + 1
							t1 := a0
							t1 += 3
							if t1 >u s_slen then
								goto .lz11_d_err
							end
							a3 := t0
							a3 &= 0x0F
							a3 <<= 12
							t0 = mem8[s_src + a0]
							a0 += 1
							t0 <<= 4
							a3 |= t0
							t0 = mem8[s_src + a0]
							a0 += 1
							t1 := t0
							t1 >>= 4
							a3 |= t1
							a3 += 0x111
							t0 &= 0x0F
							t0 <<= 8
							t1 = mem8[s_src + a0]
							a0 += 1
							t0 |= t1
							t0 += 1
						else
							// 2-byte match: len = (b0 >> 4) + 1, disp = (((b0 & 0xF) << 8) | b1) + 1
							if a0 >=u s_slen then
								goto .lz11_d_err
							end
							a3 := t1
							a3 += 1
							t0 &= 0x0F
							t0 <<= 8
							t1 = mem8[s_src + a0]
							a0 += 1
							t0 |= t1
							t0 += 1
						end

						if t0 >u s_op then
							goto .lz11_d_err
						end
						t1 := s_op
						t1 += a3
						if t1 >u s_outlen then
							goto .lz11_d_err
						end
						while a3 >u 0 do
							t1 := s_op
							t1 -= t0
							t1 = mem8[s_dst + t1]
							mem8[s_dst + s_op] = t1
							s_op += 1
							a3 -= 1
						end
					end
					a2 += 1
				end
			end

			r0 := s_op
			r1 = 1
			goto .lz11_d_done

			.lz11_d_err:
			r0 = 0
			r1 = 0

			.lz11_d_done:
		end
		ret
	end
end
