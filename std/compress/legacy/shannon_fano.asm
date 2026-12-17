// std/compress/legacy/shannon_fano.asm — Layer 1: Classic Shannon-Fano (1949) Codec (6-ABI Portable)
// Format: self-framing header ('S','F', orig_len:u32le, num_syms_minus_1:u8, (sym:u8, len:u8)[num_syms])
//         followed by MSB-first bitstream via std/enc/bitstream.asm.
// Dependencies: std/enc/bitstream.asm (zero OS/syscall references, zero scratch, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

MAGIC_0 = 0x53 // 'S'
MAGIC_1 = 0x46 // 'F'
NODE_NONE = 0xFFFF
MAX_NODES = 512

// Internal stack workspace layouts (< 3.5 KiB each, safe on win64_x64 without __chkstk)
struct _EncWork, layout=c
	freqs: u32[256] // +0
	codes: u32[256] // +1024
	lens: u8[256] // +2048
	order: u8[256] // +2304
	work_lo: u8[256] // +2560
	work_hi: u8[256] // +2816
	bw: bs.BitWriter // +3072
end

struct _DecWork, layout=c
	left: u16[512] // +0
	right: u16[512] // +1024
	sym: u16[512] // +2048
	br: bs.BitReader // +3072
end

// ============================================================================
// Contracts (6-ABI Portable, <= 4 Register Args, Pin-Safe)
// ============================================================================

// hydro: function compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract compress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 3584
	stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract decompress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 3584
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_w @ abi.s4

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
		t0 := a1
		t0 >>= 32
		if t0 ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(work: _EncWork, num_syms: u64, hdr_len: u64, sp_top: u64, split_lo: u64, split_hi: u64, total_f: u64, best_mid: u64, best_diff: u64, cur_i: u64, p_codes: u64, p_lens: u64, p_order: u64, p_wlo: u64, p_whi: u64), align 16
			s_src := a0
			s_slen := a1
			s_dst := a2
			s_dcap := a3
			addr_stack @s_w, frame.work

			// Precompute sub-array base pointers
			t0 := s_w
			t0 += _EncWork.codes
			mem64[stack + frame.p_codes] = t0
			t0 := s_w
			t0 += _EncWork.lens
			mem64[stack + frame.p_lens] = t0
			t0 := s_w
			t0 += _EncWork.order
			mem64[stack + frame.p_order] = t0
			t0 := s_w
			t0 += _EncWork.work_lo
			mem64[stack + frame.p_wlo] = t0
			t0 := s_w
			t0 += _EncWork.work_hi
			mem64[stack + frame.p_whi] = t0

			// Zero freqs[256], codes[256], lens[256] (2304 bytes = 288 qwords)
			a0 := s_w
			t0 = 0
			t1 = 288
			while t1 >u 0 do
				mem64[a0] = t0
				a0 += 8
				t1 -= 1
			end

			// 1. Count byte frequencies
			a0 = 0
			while a0 <u s_slen do
				t0 = mem8[s_src + a0]
				t1 = mem32[s_w + t0 * 4]
				t1 += 1
				mem32[s_w + t0 * 4] = t1
				a0 += 1
			end

			// 2. Collect active symbols into order[0..k-1]
			a2 = mem64[stack + frame.p_order]
			a0 = 0 // sym 0..255
			a1 = 0 // k
			while a0 <u 256 do
				t0 = mem32[s_w + a0 * 4]
				if t0 >u 0 then
					mem8[a2 + a1] = a0
					a1 += 1
				end
				a0 += 1
			end
			mem64[stack + frame.num_syms] = a1

			// 3. Insertion sort order[0..k-1] descending by frequency (tie-break: smaller sym first)
			a0 = 1
			while a0 <u a1 do
				mem64[stack + frame.cur_i] = a0
				t0 = mem64[stack + frame.p_order]
				a2 = mem8[t0 + a0] // key_sym
				mem64[stack + frame.total_f] = a2
				a3 := a0
				while a3 >u 0 do
					t0 = mem64[stack + frame.p_order]
					a0 := a3
					a0 -= 1
					t1 = mem8[t0 + a0] // prev_sym
					a0 = mem32[s_w + t1 * 4] // prev_freq
					a2 = mem64[stack + frame.total_f]
					a2 = mem32[s_w + a2 * 4] // key_freq
					if a0 >=u a2 then
						break
					end
					mem8[t0 + a3] = t1
					a3 -= 1
				end
				t1 = mem64[stack + frame.p_order]
				a2 = mem64[stack + frame.total_f]
				mem8[t1 + a3] = a2
				a0 = mem64[stack + frame.cur_i]
				a0 += 1
			end

			// 4. Shannon-Fano top-down probability splitting (if k > 1)
			a1 = mem64[stack + frame.num_syms]
			if a1 >u 1 then
				a2 = mem64[stack + frame.p_wlo]
				a3 = mem64[stack + frame.p_whi]
				t0 = 0
				mem8[a2 + 0] = t0
				t1 := a1
				t1 -= 1
				mem8[a3 + 0] = t1
				t0 = 1
				mem64[stack + frame.sp_top] = t0

				.sf_split_loop:
				a0 = mem64[stack + frame.sp_top]
				if a0 == 0 then
					goto .sf_split_done
				end
				a0 -= 1
				mem64[stack + frame.sp_top] = a0
				t0 = mem64[stack + frame.p_wlo]
				a1 = mem8[t0 + a0] // lo
				t0 = mem64[stack + frame.p_whi]
				a2 = mem8[t0 + a0] // hi
				if a1 >=u a2 then
					goto .sf_split_loop
				end
				mem64[stack + frame.split_lo] = a1
				mem64[stack + frame.split_hi] = a2

				// Check depth cap: if lens[order[lo]] >= 24, split evenly to guarantee max code len <= 32
				t0 = mem64[stack + frame.p_order]
				t0 = mem8[t0 + a1]
				t1 = mem64[stack + frame.p_lens]
				t0 = mem8[t1 + t0]
				if t0 >=u 24 then
					a3 := a1
					a3 += a2
					a3 >>= 1
					mem64[stack + frame.best_mid] = a3
					goto .sf_apply_split
				end

				// Compute total frequency in [lo..hi]
				a3 = 0
				t0 := a1
				while t0 <=u a2 do
					t1 = mem64[stack + frame.p_order]
					t1 = mem8[t1 + t0]
					t1 = mem32[s_w + t1 * 4]
					a3 += t1
					t0 += 1
				end
				mem64[stack + frame.total_f] = a3

				// Find mid in [lo .. hi - 1] minimizing |2 * left_sum - total|
				mem64[stack + frame.best_mid] = a1
				movi @t0, 0xFFFFFFFFFFFFFFFF
				mem64[stack + frame.best_diff] = t0
				a0 = 0 // left_sum
				a3 := a1 // i = lo
				while a3 <u a2 do
					t0 = mem64[stack + frame.p_order]
					t0 = mem8[t0 + a3]
					t0 = mem32[s_w + t0 * 4]
					a0 += t0
					t0 := a0
					t0 <<= 1
					t1 = mem64[stack + frame.total_f]
					if t0 >=u t1 then
						t0 -= t1
					else
						t1 -= t0
						t0 := t1
					end
					t1 = mem64[stack + frame.best_diff]
					if t0 <u t1 then
						mem64[stack + frame.best_diff] = t0
						mem64[stack + frame.best_mid] = a3
					end
					a3 += 1
				end

				.sf_apply_split:
				a1 = mem64[stack + frame.split_lo]
				a2 = mem64[stack + frame.split_hi]
				a3 = mem64[stack + frame.best_mid]

				// Append 0 to [lo..mid]
				a0 := a1
				while a0 <=u a3 do
					t0 = mem64[stack + frame.p_order]
					t0 = mem8[t0 + a0]
					a2 = mem64[stack + frame.p_codes]
					t1 = mem32[a2 + t0 * 4]
					t1 <<= 1
					mem32[a2 + t0 * 4] = t1
					a2 = mem64[stack + frame.p_lens]
					t1 = mem8[a2 + t0]
					t1 += 1
					mem8[a2 + t0] = t1
					a0 += 1
				end

				// Append 1 to [mid+1..hi]
				a2 = mem64[stack + frame.split_hi]
				a0 := a3
				a0 += 1
				while a0 <=u a2 do
					t0 = mem64[stack + frame.p_order]
					t0 = mem8[t0 + a0]
					a1 = mem64[stack + frame.p_codes]
					t1 = mem32[a1 + t0 * 4]
					t1 <<= 1
					t1 |= 1
					mem32[a1 + t0 * 4] = t1
					a1 = mem64[stack + frame.p_lens]
					t1 = mem8[a1 + t0]
					t1 += 1
					mem8[a1 + t0] = t1
					a0 += 1
				end

				// Push right [mid+1..hi] and left [lo..mid] if size > 1
				a1 = mem64[stack + frame.split_lo]
				a0 = mem64[stack + frame.sp_top]
				t0 := a3
				t0 += 1
				if t0 <u a2 then
					t1 = mem64[stack + frame.p_wlo]
					mem8[t1 + a0] = t0
					t1 = mem64[stack + frame.p_whi]
					mem8[t1 + a0] = a2
					a0 += 1
				end
				if a1 <u a3 then
					t1 = mem64[stack + frame.p_wlo]
					mem8[t1 + a0] = a1
					t1 = mem64[stack + frame.p_whi]
					mem8[t1 + a0] = a3
					a0 += 1
				end
				mem64[stack + frame.sp_top] = a0
				goto .sf_split_loop
			end

			.sf_split_done:
			// 5. Write header: 'S','F', orig_len:u32le, (k-1):u8, (sym, len)[k]
			a1 = mem64[stack + frame.num_syms]
			a2 := a1
			a2 <<= 1
			a2 += 7
			if a2 >u s_dcap then
				goto .sf_c_err
			end
			mem64[stack + frame.hdr_len] = a2

			t0 = MAGIC_0
			mem8[s_dst + 0] = t0
			t0 = MAGIC_1
			mem8[s_dst + 1] = t0
			t0 := s_slen
			mem8[s_dst + 2] = t0
			t0 >>= 8
			mem8[s_dst + 3] = t0
			t0 >>= 8
			mem8[s_dst + 4] = t0
			t0 >>= 8
			mem8[s_dst + 5] = t0
			t0 := a1
			t0 -= 1
			mem8[s_dst + 6] = t0

			a0 = 0
			a3 = 7
			while a0 <u a1 do
				t0 = mem64[stack + frame.p_order]
				t0 = mem8[t0 + a0]
				mem8[s_dst + a3] = t0
				a3 += 1
				t1 = mem64[stack + frame.p_lens]
				t1 = mem8[t1 + t0]
				mem8[s_dst + a3] = t1
				a3 += 1
				a0 += 1
			end

			// Single-symbol input: no bitstream needed!
			if a1 == 1 then
				r0 = mem64[stack + frame.hdr_len]
				r1 = 1
				goto .sf_c_done
			end

			// 6. Encode symbols to MSB bitstream
			a0 := s_w
			movi @t0, _EncWork.bw
			a0 += t0
			a1 := s_dst
			a1 += a2
			a2 := s_dcap
			t0 = mem64[stack + frame.hdr_len]
			a2 -= t0
			invoke bs.writer_init

			t0 = 0
			mem64[stack + frame.cur_i] = t0
			.sf_enc_loop:
			a3 = mem64[stack + frame.cur_i]
			if a3 >=u s_slen then
				goto .sf_enc_flush
			end
			t0 = mem8[s_src + a3]
			a3 += 1
			mem64[stack + frame.cur_i] = a3
			t1 = mem64[stack + frame.p_codes]
			a1 = mem32[t1 + t0 * 4]
			t1 = mem64[stack + frame.p_lens]
			a2 = mem8[t1 + t0]
			a0 := s_w
			movi @t1, _EncWork.bw
			a0 += t1
			invoke bs.write_msb
			if r0 == 0 then
				goto .sf_c_err
			end
			goto .sf_enc_loop

			.sf_enc_flush:
			a0 := s_w
			movi @t1, _EncWork.bw
			a0 += t1
			invoke bs.flush_msb
			movi @t1, _EncWork.bw + bs.BitWriter.overflow
			t0 = mem32[s_w + t1]
			if t0 ~= 0 then
				goto .sf_c_err
			end
			t1 = mem64[stack + frame.hdr_len]
			r0 += t1
			r1 = 1
			goto .sf_c_done

			.sf_c_err:
			r0 = 0
			r1 = 0

			.sf_c_done:
		end
		ret
	end

decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_w @ abi.s3, s_op @ abi.s4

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
		if a1 <u 9 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(work: _DecWork, orig_len: u64, num_syms: u64, next_node: u64, kraft: u64, cur_node: u64, sym_i: u64, code_val: u64, code_len: u64, p_right: u64, p_sym: u64), align 16
			s_src := a0
			s_slen := a1
			s_dst := a2
			addr_stack @s_w, frame.work

			t0 := s_w
			t0 += _DecWork.right
			mem64[stack + frame.p_right] = t0
			t0 := s_w
			t0 += _DecWork.sym
			mem64[stack + frame.p_sym] = t0

			// Validate magic 'S', 'F'
			t0 = mem8[s_src + 0]
			if t0 ~= MAGIC_0 then
				goto .sf_d_err
			end
			t0 = mem8[s_src + 1]
			if t0 ~= MAGIC_1 then
				goto .sf_d_err
			end

			// Read orig_len (u32 LE)
			t0 = mem8[s_src + 2]
			t1 = mem8[s_src + 3]
			t1 <<= 8
			t0 |= t1
			t1 = mem8[s_src + 4]
			t1 <<= 16
			t0 |= t1
			t1 = mem8[s_src + 5]
			t1 <<= 24
			t0 |= t1
			if t0 == 0 then
				goto .sf_d_err
			end
			if t0 >u a3 then
				goto .sf_d_err
			end
			if s_dst == 0 then
				goto .sf_d_err
			end
			mem64[stack + frame.orig_len] = t0

			// num_syms = src[6] + 1
			a0 = mem8[s_src + 6]
			a0 += 1
			mem64[stack + frame.num_syms] = a0
			a1 := a0
			a1 <<= 1
			a1 += 7
			if a1 >u s_slen then
				goto .sf_d_err
			end

			// Special case: single symbol (num_syms == 1)
			if a0 == 1 then
				t0 = mem8[s_src + 8]
				if t0 ~= 0 then
					goto .sf_d_err
				end
				t0 = mem8[s_src + 7]
				a2 = mem64[stack + frame.orig_len]
				s_op = 0
				while s_op <u a2 do
					mem8[s_dst + s_op] = t0
					s_op += 1
				end
				r0 := s_op
				r1 = 1
				goto .sf_d_done
			end

			// Init root node 0
			movi @t0, NODE_NONE
			mem16[s_w + 0] = t0
			t1 = mem64[stack + frame.p_right]
			mem16[t1 + 0] = t0
			t1 = mem64[stack + frame.p_sym]
			mem16[t1 + 0] = t0
			t0 = 1
			mem64[stack + frame.next_node] = t0
			t0 = 0
			mem64[stack + frame.kraft] = t0
			mem64[stack + frame.sym_i] = t0

			// Reconstruct binary tree from (sym, len) pairs using Kraft accumulator
			.sf_tree_loop:
			a0 = mem64[stack + frame.sym_i]
			a1 = mem64[stack + frame.num_syms]
			if a0 >=u a1 then
				goto .sf_tree_done
			end
			a2 := a0
			a2 <<= 1
			a2 += 7
			a3 = mem8[s_src + a2] // sym
			a2 += 1
			t0 = mem8[s_src + a2] // len
			if t0 == 0 then
				goto .sf_d_err
			end
			if t0 >u 32 then
				goto .sf_d_err
			end
			mem64[stack + frame.code_len] = t0

			// sh = 32 - len; code = kraft >> sh; step = 1 << sh; kraft += step
			t1 = 32
			t1 -= t0
			a1 = mem64[stack + frame.kraft]
			a2 = 1
			while t1 >u 0 do
				a1 >>= 1
				a2 <<= 1
				t1 -= 1
			end
			mem64[stack + frame.code_val] = a1

			t0 = mem64[stack + frame.kraft]
			t0 += a2
			movi @t1, 0x100000000
			if t0 >u t1 then
				goto .sf_d_err
			end
			mem64[stack + frame.kraft] = t0

			// Walk / allocate path of length code_len from root 0
			a0 = 0 // cur_node
			a1 = mem64[stack + frame.code_len]
			while a1 >u 0 do
				a1 -= 1
				// Reject prefix collision
				a2 = mem64[stack + frame.p_sym]
				t0 = mem16[a2 + a0 * 2]
				movi @t1, NODE_NONE
				if t0 ~= t1 then
					goto .sf_d_err
				end
				// Extract bit a1 of code_val
				t0 = mem64[stack + frame.code_val]
				a2 := a1
				while a2 >u 0 do
					t0 >>= 1
					a2 -= 1
				end
				t0 &= 1
				if t0 == 0 then
					t0 = mem16[s_w + a0 * 2]
					movi @t1, NODE_NONE
					if t0 == t1 then
						t0 = mem64[stack + frame.next_node]
						if t0 >=u MAX_NODES then
							goto .sf_d_err
						end
						mem16[s_w + t0 * 2] = t1
						a2 = mem64[stack + frame.p_right]
						mem16[a2 + t0 * 2] = t1
						a2 = mem64[stack + frame.p_sym]
						mem16[a2 + t0 * 2] = t1
						mem16[s_w + a0 * 2] = t0
						t1 := t0
						t1 += 1
						mem64[stack + frame.next_node] = t1
					end
					a0 := t0
				else
					a2 = mem64[stack + frame.p_right]
					t0 = mem16[a2 + a0 * 2]
					movi @t1, NODE_NONE
					if t0 == t1 then
						t0 = mem64[stack + frame.next_node]
						if t0 >=u MAX_NODES then
							goto .sf_d_err
						end
						mem16[s_w + t0 * 2] = t1
						mem16[a2 + t0 * 2] = t1
						mem16[a2 + a0 * 2] = t0
						a2 = mem64[stack + frame.p_sym]
						mem16[a2 + t0 * 2] = t1
						t1 := t0
						t1 += 1
						mem64[stack + frame.next_node] = t1
					end
					a0 := t0
				end
			end

			// Node a0 must be an unused leaf
			movi @t1, NODE_NONE
			a2 = mem64[stack + frame.p_sym]
			t0 = mem16[a2 + a0 * 2]
			if t0 ~= t1 then
				goto .sf_d_err
			end
			t0 = mem16[s_w + a0 * 2]
			if t0 ~= t1 then
				goto .sf_d_err
			end
			a1 = mem64[stack + frame.p_right]
			t0 = mem16[a1 + a0 * 2]
			if t0 ~= t1 then
				goto .sf_d_err
			end
			mem16[a2 + a0 * 2] = a3

			a0 = mem64[stack + frame.sym_i]
			a0 += 1
			mem64[stack + frame.sym_i] = a0
			goto .sf_tree_loop

			.sf_tree_done:
			// Verify Kraft sum == 1 (exact complete prefix tree)
			t0 = mem64[stack + frame.kraft]
			movi @t1, 0x100000000
			if t0 ~= t1 then
				goto .sf_d_err
			end

			// Init BitReader after header
			a1 = mem64[stack + frame.num_syms]
			a1 <<= 1
			a1 += 7
			a2 := s_slen
			a2 -= a1
			a1 += s_src
			a0 := s_w
			movi @t0, _DecWork.br
			a0 += t0
			invoke bs.reader_init

			// Decode orig_len symbols
			s_op = 0
			.sf_dec_sym:
			t0 = mem64[stack + frame.orig_len]
			if s_op >=u t0 then
				goto .sf_d_ok
			end
			t0 = 0
			mem64[stack + frame.cur_node] = t0
			.sf_dec_bit:
			a0 = mem64[stack + frame.cur_node]
			a1 = mem64[stack + frame.p_sym]
			t0 = mem16[a1 + a0 * 2]
			movi @t1, NODE_NONE
			if t0 ~= t1 then
				mem8[s_dst + s_op] = t0
				s_op += 1
				goto .sf_dec_sym
			end
			a0 := s_w
			movi @t0, _DecWork.br
			a0 += t0
			a1 = 1
			invoke bs.read_msb
			a3 := r1
			a2 := r0
			if a3 == 0 then
				goto .sf_d_err
			end
			a0 = mem64[stack + frame.cur_node]
			if a2 == 0 then
				t0 = mem16[s_w + a0 * 2]
			else
				a1 = mem64[stack + frame.p_right]
				t0 = mem16[a1 + a0 * 2]
			end
			movi @t1, NODE_NONE
			if t0 == t1 then
				goto .sf_d_err
			end
			mem64[stack + frame.cur_node] = t0
			goto .sf_dec_bit

			.sf_d_ok:
			r0 := s_op
			r1 = 1
			goto .sf_d_done

			.sf_d_err:
			r0 = 0
			r1 = 0

			.sf_d_done:
		end
		ret
	end
end
