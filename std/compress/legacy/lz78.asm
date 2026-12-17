// std/compress/legacy/lz78.asm — Layer 1: Classic Ziv-Lempel LZ78 (1978) Codec (6-ABI Portable)
// Format: variable-width LSB bitstream of (has_byte:1, parent_idx:w, [next_byte:8]) tuples,
//         dictionary resets automatically at 65536 entries.
// Dependencies: std/enc/bitstream.asm (zero OS/syscall references, caller-owned scratch, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

HASH_SLOTS = 131072
HASH_MASK = 131071
MAX_CODES = 65536
SCRATCH_BYTES = 786432 // 131072*4 (keys) + 131072*2 (vals) = 768 KiB (decoder uses 256 KiB)

// ---- 6-ABI Parameter Descriptor (48 bytes) ----
struct Lz78Params, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
end

assert Lz78Params.src == 0
assert Lz78Params.src_len == 8
assert Lz78Params.dst == 16
assert Lz78Params.dst_cap == 24
assert Lz78Params.scratch == 32
assert Lz78Params.scratch_len == 40
assert Lz78Params.SIZE == 48
assert Lz78Params.ALIGN == 8

// ============================================================================
// Contracts (6-ABI Portable, <= 4 Register Args, Pin-Safe)
// ============================================================================

// hydro: function scratch_size(): usize
contract scratch_size
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress(p: *const Lz78Params): (usize, bool)
contract compress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function decompress(p: *const Lz78Params): (usize, bool)
contract decompress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _clear_hash
	inputs abi.arg0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

scratch_size:
	do
		let r0 @ abi.ret0
		movi @r0, SCRATCH_BYTES
		ret
	end

_clear_hash:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1

		movi @t0, 0xFFFFFFFFFFFFFFFF
		movi @t1, 65536
		while t1 >u 0 do
			mem64[a0] = t0
			a0 += 8
			t1 -= 1
		end
		ret
	end

compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_keys @ abi.s2, s_vals @ abi.s3, s_ip @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bw: bs.BitWriter, next_code: u64, cur_bits: u64, limit: u64, cur_node: u64, ch_val: u64), align 16
			s_src = mem64[a0 + Lz78Params.src]
			s_slen = mem64[a0 + Lz78Params.src_len]
			s_keys = mem64[a0 + Lz78Params.scratch]
			t0 = mem64[a0 + Lz78Params.scratch_len]
			a1 = mem64[a0 + Lz78Params.dst]
			a2 = mem64[a0 + Lz78Params.dst_cap]

			if s_slen == 0 then
				r0 = 0
				r1 = 1
				goto .lz78_c_done
			end
			if s_src == 0 then
				goto .lz78_c_err
			end
			if a1 == 0 then
				goto .lz78_c_err
			end
			movi @t1, SCRATCH_BYTES
			if s_keys == 0 then
				goto .lz78_c_err
			end
			if t0 <u t1 then
				goto .lz78_c_err
			end

			movi @t0, 524288
			s_vals := s_keys
			s_vals += t0

			addr_stack @a0, frame.bw
			invoke bs.writer_init

			a0 := s_keys
			invoke _clear_hash

			t0 = 1
			mem64[stack + frame.next_code] = t0
			mem64[stack + frame.cur_bits] = t0
			t0 = 2
			mem64[stack + frame.limit] = t0
			s_ip = 0

			.lz78_c_outer:
			if s_ip >=u s_slen then
				// Exact boundary EOF: emit (0, 0)
				addr_stack @a0, frame.bw
				a1 = 0
				a2 = 1
				invoke bs.write_lsb
				if r0 == 0 then
					goto .lz78_c_err
				end
				addr_stack @a0, frame.bw
				a1 = 0
				a2 = mem64[stack + frame.cur_bits]
				invoke bs.write_lsb
				if r0 == 0 then
					goto .lz78_c_err
				end
				goto .lz78_c_flush
			end

			// Match longest existing prefix starting from root node 0
			a0 = 0 // cur_node
			.lz78_c_match:
			if s_ip >=u s_slen then
				// Trailing prefix at EOF: emit (0, cur_node)
				mem64[stack + frame.cur_node] = a0
				addr_stack @a0, frame.bw
				a1 = 0
				a2 = 1
				invoke bs.write_lsb
				if r0 == 0 then
					goto .lz78_c_err
				end
				addr_stack @a0, frame.bw
				a1 = mem64[stack + frame.cur_node]
				a2 = mem64[stack + frame.cur_bits]
				invoke bs.write_lsb
				if r0 == 0 then
					goto .lz78_c_err
				end
				goto .lz78_c_flush
			end

			a1 = mem8[s_src + s_ip]
			// key = (cur_node << 8) | ch
			a2 := a0
			a2 <<= 8
			a2 |= a1
			t0 := a2
			movi @t1, 2654435761
			t0 *= t1
			t0 >>= 15
			movi @t1, HASH_MASK
			t0 &= t1
			a3 := t0

			.lz78_c_probe:
			t0 = mem32[s_keys + a3 * 4]
			movi @t1, 0xFFFFFFFF
			if t0 == t1 then
				goto .lz78_c_miss
			end
			if t0 == a2 then
				a0 = mem16[s_vals + a3 * 2]
				s_ip += 1
				goto .lz78_c_match
			end
			a3 += 1
			movi @t1, HASH_MASK
			a3 &= t1
			goto .lz78_c_probe

			.lz78_c_miss:
			// Consume ch, insert (cur_node, ch) -> next_code, emit (1, cur_node, ch)
			s_ip += 1
			mem64[stack + frame.cur_node] = a0
			mem64[stack + frame.ch_val] = a1
			t0 = mem64[stack + frame.next_code]
			mem32[s_keys + a3 * 4] = a2
			mem16[s_vals + a3 * 2] = t0

			addr_stack @a0, frame.bw
			a1 = 1
			a2 = 1
			invoke bs.write_lsb
			if r0 == 0 then
				goto .lz78_c_err
			end
			addr_stack @a0, frame.bw
			a1 = mem64[stack + frame.cur_node]
			a2 = mem64[stack + frame.cur_bits]
			invoke bs.write_lsb
			if r0 == 0 then
				goto .lz78_c_err
			end
			addr_stack @a0, frame.bw
			a1 = mem64[stack + frame.ch_val]
			a2 = 8
			invoke bs.write_lsb
			if r0 == 0 then
				goto .lz78_c_err
			end

			// Advance next_code; reset dictionary on 65536
			t0 = mem64[stack + frame.next_code]
			t0 += 1
			movi @t1, MAX_CODES
			if t0 >=u t1 then
				a0 := s_keys
				invoke _clear_hash
				t0 = 1
				mem64[stack + frame.next_code] = t0
				mem64[stack + frame.cur_bits] = t0
				t0 = 2
				mem64[stack + frame.limit] = t0
			else
				mem64[stack + frame.next_code] = t0
				t1 = mem64[stack + frame.limit]
				if t0 >u t1 then
					t1 <<= 1
					mem64[stack + frame.limit] = t1
					t0 = mem64[stack + frame.cur_bits]
					t0 += 1
					mem64[stack + frame.cur_bits] = t0
				end
			end
			goto .lz78_c_outer

			.lz78_c_flush:
			addr_stack @a0, frame.bw
			invoke bs.flush_lsb
			t0 = mem32[stack + frame.bw + bs.BitWriter.overflow]
			if t0 ~= 0 then
				goto .lz78_c_err
			end
			r1 = 1
			goto .lz78_c_done

			.lz78_c_err:
			r0 = 0
			r1 = 0

			.lz78_c_done:
		end
		ret
	end

decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_dst @ abi.s0, s_dcap @ abi.s1, s_pfx @ abi.s2, s_sfx @ abi.s3, s_op @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(br: bs.BitReader, stk_ptr: u64, next_code: u64, cur_bits: u64, limit: u64, has_byte: u64, parent_idx: u64), align 16
			a1 = mem64[a0 + Lz78Params.src]
			a2 = mem64[a0 + Lz78Params.src_len]
			s_dst = mem64[a0 + Lz78Params.dst]
			s_dcap = mem64[a0 + Lz78Params.dst_cap]
			s_pfx = mem64[a0 + Lz78Params.scratch]
			t0 = mem64[a0 + Lz78Params.scratch_len]

			if a2 == 0 then
				r0 = 0
				r1 = 1
				goto .lz78_d_done
			end
			if a1 == 0 then
				goto .lz78_d_err
			end
			movi @t1, 262144
			if s_pfx == 0 then
				goto .lz78_d_err
			end
			if t0 <u t1 then
				goto .lz78_d_err
			end

			movi @t0, 131072
			s_sfx := s_pfx
			s_sfx += t0
			movi @t0, 65536
			t1 := s_sfx
			t1 += t0
			mem64[stack + frame.stk_ptr] = t1

			addr_stack @a0, frame.br
			invoke bs.reader_init

			t0 = 1
			mem64[stack + frame.next_code] = t0
			mem64[stack + frame.cur_bits] = t0
			t0 = 2
			mem64[stack + frame.limit] = t0
			s_op = 0

			.lz78_d_loop:
			// Read 1-bit has_byte
			addr_stack @a0, frame.br
			a1 = 1
			invoke bs.read_lsb
			a3 := r1
			a2 := r0
			if a3 == 0 then
				goto .lz78_d_err
			end
			mem64[stack + frame.has_byte] = a2

			// Read parent_idx (cur_bits bits)
			addr_stack @a0, frame.br
			a1 = mem64[stack + frame.cur_bits]
			invoke bs.read_lsb
			a3 := r1
			a2 := r0
			if a3 == 0 then
				goto .lz78_d_err
			end
			t0 = mem64[stack + frame.next_code]
			if a2 >=u t0 then
				goto .lz78_d_err
			end
			mem64[stack + frame.parent_idx] = a2

			// Walk parent_idx down to 0 into out_stk
			a3 = mem64[stack + frame.stk_ptr]
			t0 = 0
			while a2 >u 0 do
				movi @t1, MAX_CODES
				if t0 >=u t1 then
					goto .lz78_d_err
				end
				t1 = mem8[s_sfx + a2]
				mem8[a3 + t0] = t1
				t0 += 1
				a2 = mem16[s_pfx + a2 * 2]
			end

			// Output prefix bytes in reverse
			if t0 >u 0 then
				t1 := s_op
				t1 += t0
				if t1 >u s_dcap then
					goto .lz78_d_err
				end
				if s_dst == 0 then
					goto .lz78_d_err
				end
				while t0 >u 0 do
					t0 -= 1
					t1 = mem8[a3 + t0]
					mem8[s_dst + s_op] = t1
					s_op += 1
				end
			end

			// If has_byte == 0 -> clean EOF!
			t0 = mem64[stack + frame.has_byte]
			if t0 == 0 then
				goto .lz78_d_ok
			end

			// Read 8-bit next_byte
			addr_stack @a0, frame.br
			a1 = 8
			invoke bs.read_lsb
			a3 := r1
			a2 := r0
			if a3 == 0 then
				goto .lz78_d_err
			end
			if s_op >=u s_dcap then
				goto .lz78_d_err
			end
			if s_dst == 0 then
				goto .lz78_d_err
			end
			mem8[s_dst + s_op] = a2
			s_op += 1

			// Insert (parent_idx, ch) -> next_code
			a0 = mem64[stack + frame.next_code]
			a1 = mem64[stack + frame.parent_idx]
			mem16[s_pfx + a0 * 2] = a1
			mem8[s_sfx + a0] = a2
			a0 += 1
			movi @t1, MAX_CODES
			if a0 >=u t1 then
				t0 = 1
				mem64[stack + frame.next_code] = t0
				mem64[stack + frame.cur_bits] = t0
				t0 = 2
				mem64[stack + frame.limit] = t0
			else
				mem64[stack + frame.next_code] = a0
				t1 = mem64[stack + frame.limit]
				if a0 >u t1 then
					t1 <<= 1
					mem64[stack + frame.limit] = t1
					t0 = mem64[stack + frame.cur_bits]
					t0 += 1
					mem64[stack + frame.cur_bits] = t0
				end
			end
			goto .lz78_d_loop

			.lz78_d_ok:
			r0 := s_op
			r1 = 1
			goto .lz78_d_done

			.lz78_d_err:
			r0 = 0
			r1 = 0

			.lz78_d_done:
		end
		ret
	end
end
