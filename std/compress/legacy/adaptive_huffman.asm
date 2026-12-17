// std/compress/legacy/adaptive_huffman.asm — Layer 1: Vitter (Algorithm Lambda) Adaptive Huffman (6-ABI Portable)
// Format: 1-pass streaming dynamic Huffman tree with NYT node, implicit numbering & sibling-property swaps.
//         Wire framing: 4-byte LE orig_len followed by MSB bitstream via std/enc/bitstream.asm (no frequency table header).
// Dependencies: std/enc/bitstream.asm (zero OS/syscall references, caller-owned 10 KiB scratch, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

NODE_NONE = 0xFFFF
SYM_NYT = 0xFFFE
MAX_ORDER = 512
SCRATCH_BYTES = 10240

// ---- 6-ABI Parameter Descriptor (48 bytes) ----
struct AdapHuffParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
end

assert AdapHuffParams.src == 0
assert AdapHuffParams.src_len == 8
assert AdapHuffParams.dst == 16
assert AdapHuffParams.dst_cap == 24
assert AdapHuffParams.scratch == 32
assert AdapHuffParams.scratch_len == 40
assert AdapHuffParams.SIZE == 48
assert AdapHuffParams.ALIGN == 8

// ---- Internal Vitter Tree State Layout (fits inside 10 KiB scratch) ----
struct _VitterState, layout=c
	parent: u16[513] // +0
	left: u16[513] // +1026
	right: u16[513] // +2052
	sym: u16[513] // +3078
	order: u16[513] // +4104
	by_order: u16[513] // +5130
	_pad: u16 // +6156
	weight: u32[513] // +6160
	sym_node: u16[256] // +8212
	nyt: u16 // +8724
	next_free: u16 // +8726
	path_bits: u8[513] // +8728
end

assert _VitterState.SIZE <= SCRATCH_BYTES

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

// hydro: function compress(p: *const AdapHuffParams): (usize, bool)
contract compress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function decompress(p: *const AdapHuffParams): (usize, bool)
contract decompress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// Internal helpers
contract _vitter_init
	inputs abi.arg0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _vitter_update
	inputs abi.arg0, abi.arg1
	clobbers abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract _emit_node_path
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 160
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

// _vitter_init(st)
_vitter_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		// Fill sym_node[0..255] = NODE_NONE
		movi @t0, _VitterState.sym_node
		a1 := a0
		a1 += t0
		movi @t0, NODE_NONE
		a2 = 0
		while a2 <u 256 do
			mem16[a1 + a2 * 2] = t0
			a2 += 1
		end

		// Init root node 0 as NYT with order = 512, weight = 0
		movi @t0, NODE_NONE
		mem16[a0 + 0] = t0 // parent[0]
		movi @t1, _VitterState.left
		mem16[a0 + t1] = t0 // left[0]
		movi @t1, _VitterState.right
		mem16[a0 + t1] = t0 // right[0]
		movi @t0, SYM_NYT
		movi @t1, _VitterState.sym
		mem16[a0 + t1] = t0 // sym[0]
		t0 = MAX_ORDER
		movi @t1, _VitterState.order
		mem16[a0 + t1] = t0 // order[0] = 512
		t0 = 0
		movi @t1, _VitterState.by_order + MAX_ORDER * 2
		mem16[a0 + t1] = t0 // by_order[512] = 0
		movi @t1, _VitterState.weight
		mem32[a0 + t1] = t0 // weight[0] = 0
		movi @t1, _VitterState.nyt
		mem16[a0 + t1] = t0 // nyt = 0
		t0 = 1
		movi @t1, _VitterState.next_free
		mem16[a0 + t1] = t0 // next_free = 1
		ret
	end

// _vitter_update(st, sym_byte)
_vitter_update:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let s_st @ abi.s0, s_cur @ abi.s1, s_wt @ abi.s2, s_ord @ abi.s3, s_byo @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_left: u64, p_right: u64, p_sym: u64, p_snode: u64, cur_w: u64, cur_ord: u64), align 16
			s_st := a0
			movi @t0, _VitterState.weight
			s_wt := s_st
			s_wt += t0
			movi @t0, _VitterState.order
			s_ord := s_st
			s_ord += t0
			movi @t0, _VitterState.by_order
			s_byo := s_st
			s_byo += t0

			movi @t0, _VitterState.left
			t0 += s_st
			mem64[stack + frame.p_left] = t0
			movi @t0, _VitterState.right
			t0 += s_st
			mem64[stack + frame.p_right] = t0
			movi @t0, _VitterState.sym
			t0 += s_st
			mem64[stack + frame.p_sym] = t0
			movi @t0, _VitterState.sym_node
			t0 += s_st
			mem64[stack + frame.p_snode] = t0

			// Look up sym_node[sym_byte]
			a2 = mem64[stack + frame.p_snode]
			s_cur = mem16[a2 + a1 * 2]
			movi @t0, NODE_NONE
			if s_cur == t0 then
				// Unseen symbol: spawn new_nyt (left) and new_leaf (right) from current NYT
				movi @t0, _VitterState.nyt
				a0 = mem16[s_st + t0] // p = nyt
				movi @t0, _VitterState.next_free
				a2 = mem16[s_st + t0] // new_nyt
				a3 := a2
				a3 += 1 // new_leaf
				t1 := a3
				t1 += 1
				mem16[s_st + t0] = t1 // next_free += 2

				// left[p] = new_nyt, right[p] = new_leaf, sym[p] = NODE_NONE
				t0 = mem64[stack + frame.p_left]
				mem16[t0 + a0 * 2] = a2
				movi @t1, NODE_NONE
				mem16[t0 + a2 * 2] = t1
				mem16[t0 + a3 * 2] = t1

				t0 = mem64[stack + frame.p_right]
				mem16[t0 + a0 * 2] = a3
				mem16[t0 + a2 * 2] = t1
				mem16[t0 + a3 * 2] = t1

				t0 = mem64[stack + frame.p_sym]
				mem16[t0 + a0 * 2] = t1 // internal
				movi @t1, SYM_NYT
				mem16[t0 + a2 * 2] = t1 // new_nyt
				mem16[t0 + a3 * 2] = a1 // new_leaf = sym_byte

				// parent[new_nyt] = p, parent[new_leaf] = p
				mem16[s_st + a2 * 2] = a0
				mem16[s_st + a3 * 2] = a0

				// weight[new_nyt] = 0, weight[new_leaf] = 0
				t0 = 0
				mem32[s_wt + a2 * 4] = t0
				mem32[s_wt + a3 * 4] = t0

				// order[new_nyt] = order[p] - 2, order[new_leaf] = order[p] - 1
				t0 = mem16[s_ord + a0 * 2]
				t0 -= 1
				mem16[s_ord + a3 * 2] = t0
				mem16[s_byo + t0 * 2] = a3
				t0 -= 1
				mem16[s_ord + a2 * 2] = t0
				mem16[s_byo + t0 * 2] = a2

				// sym_node[sym_byte] = new_leaf, nyt = new_nyt
				t0 = mem64[stack + frame.p_snode]
				mem16[t0 + a1 * 2] = a3
				movi @t0, _VitterState.nyt
				mem16[s_st + t0] = a2

				s_cur := a3
			end

			// Increment-and-swap loop up to root
			.vu_loop:
			movi @t0, NODE_NONE
			if s_cur == t0 then
				goto .vu_done
			end

			a0 = mem32[s_wt + s_cur * 4] // w
			a1 = mem16[s_ord + s_cur * 2] // ord
			mem64[stack + frame.cur_w] = a0
			mem64[stack + frame.cur_ord] = a1

			// Scan j from MAX_ORDER down to ord + 1 for highest-order node with weight == w and != parent[cur]
			a2 = MAX_ORDER
			a3 = mem16[s_st + s_cur * 2] // parent[cur]
			while a2 >u a1 do
				t0 = mem16[s_byo + a2 * 2] // cand
				t1 = mem32[s_wt + t0 * 4]
				if t1 == a0 then
					if t0 ~= a3 then
						// Swap s_cur (at ord a1) and cand t0 (at ord a2)
						a0 = mem16[s_st + t0 * 2] // pv = parent[cand]
						if a3 == a0 then
							// Siblings: swap left[pu] and right[pu]
							t1 = mem64[stack + frame.p_left]
							a1 = mem16[t1 + a3 * 2]
							t0 = mem64[stack + frame.p_right]
							a0 = mem16[t0 + a3 * 2]
							mem16[t1 + a3 * 2] = a0
							mem16[t0 + a3 * 2] = a1
							// Reload cand into t0
							t0 = mem16[s_byo + a2 * 2]
						else
							// Replace s_cur with cand (t0) in pu (a3)
							t1 = mem64[stack + frame.p_left]
							a1 = mem16[t1 + a3 * 2]
							if a1 == s_cur then
								mem16[t1 + a3 * 2] = t0
							else
								t1 = mem64[stack + frame.p_right]
								mem16[t1 + a3 * 2] = t0
							end
							// Replace cand (t0) with s_cur in pv (a0)
							t1 = mem64[stack + frame.p_left]
							a1 = mem16[t1 + a0 * 2]
							if a1 == t0 then
								mem16[t1 + a0 * 2] = s_cur
							else
								t1 = mem64[stack + frame.p_right]
								mem16[t1 + a0 * 2] = s_cur
							end
							// Swap parent pointers
							mem16[s_st + s_cur * 2] = a0
							mem16[s_st + t0 * 2] = a3
						end
						// Swap order & by_order
						a1 = mem64[stack + frame.cur_ord]
						mem16[s_ord + s_cur * 2] = a2
						mem16[s_ord + t0 * 2] = a1
						mem16[s_byo + a2 * 2] = s_cur
						mem16[s_byo + a1 * 2] = t0
						break
					end
				end
				a2 -= 1
			end

			// weight[s_cur] += 1; s_cur = parent[s_cur]
			a0 = mem64[stack + frame.cur_w]
			a0 += 1
			mem32[s_wt + s_cur * 4] = a0
			s_cur = mem16[s_st + s_cur * 2]
			goto .vu_loop

			.vu_done:
		end
		ret
	end

// _emit_node_path(st, bw, node) -> bool
_emit_node_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_st @ abi.s0, s_bw @ abi.s1, s_path @ abi.s2, s_plen @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_st := a0
			s_bw := a1
			movi @t0, _VitterState.path_bits
			s_path := s_st
			s_path += t0
			s_plen = 0

			// Walk from node up to root, collecting bits (0=left, 1=right)
			movi @a3, _VitterState.right
			a3 += s_st
			.ep_walk:
			t0 = mem16[s_st + a2 * 2] // p = parent[node]
			movi @t1, NODE_NONE
			if t0 == t1 then
				goto .ep_emit
			end
			t1 = mem16[a3 + t0 * 2] // right[p]
			if t1 == a2 then
				t1 = 1
			else
				t1 = 0
			end
			mem8[s_path + s_plen] = t1
			s_plen += 1
			a2 := t0
			goto .ep_walk

			.ep_emit:
			// Emit collected bits in reverse (root -> node)
			while s_plen >u 0 do
				s_plen -= 1
				a0 := s_bw
				a1 = mem8[s_path + s_plen]
				a2 = 1
				invoke bs.write_msb
				if r0 == 0 then
					goto .ep_err
				end
			end

			r0 = 1
			goto .ep_done

			.ep_err:
			r0 = 0

			.ep_done:
		end
		ret
	end

compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_st @ abi.s2, s_ip @ abi.s3, s_snode @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bw: bs.BitWriter, ch: u64), align 16
			s_src = mem64[a0 + AdapHuffParams.src]
			s_slen = mem64[a0 + AdapHuffParams.src_len]
			s_st = mem64[a0 + AdapHuffParams.scratch]
			t0 = mem64[a0 + AdapHuffParams.scratch_len]
			a1 = mem64[a0 + AdapHuffParams.dst]
			a2 = mem64[a0 + AdapHuffParams.dst_cap]

			if s_slen == 0 then
				r0 = 0
				r1 = 1
				goto .ah_c_done
			end
			if s_src == 0 then
				goto .ah_c_err
			end
			if a1 == 0 then
				goto .ah_c_err
			end
			if a2 <u 4 then
				goto .ah_c_err
			end
			t1 := s_slen
			t1 >>= 32
			if t1 ~= 0 then
				goto .ah_c_err
			end
			movi @t1, SCRATCH_BYTES
			if s_st == 0 then
				goto .ah_c_err
			end
			if t0 <u t1 then
				goto .ah_c_err
			end

			// Write 4-byte LE orig_len
			t0 := s_slen
			mem8[a1 + 0] = t0
			t0 >>= 8
			mem8[a1 + 1] = t0
			t0 >>= 8
			mem8[a1 + 2] = t0
			t0 >>= 8
			mem8[a1 + 3] = t0
			a1 += 4
			a2 -= 4

			addr_stack @a0, frame.bw
			invoke bs.writer_init

			a0 := s_st
			invoke _vitter_init

			movi @t0, _VitterState.sym_node
			s_snode := s_st
			s_snode += t0
			s_ip = 0

			.ah_c_loop:
			if s_ip >=u s_slen then
				goto .ah_c_flush
			end
			t0 = mem8[s_src + s_ip]
			s_ip += 1
			mem64[stack + frame.ch] = t0

			a2 = mem16[s_snode + t0 * 2]
			movi @t1, NODE_NONE
			if a2 ~= t1 then
				// Symbol already in tree: emit path to node a2
				a0 := s_st
				addr_stack @a1, frame.bw
				invoke _emit_node_path
				if r0 == 0 then
					goto .ah_c_err
				end
			else
				// Unseen symbol: emit path to NYT, then 8-bit literal
				movi @t1, _VitterState.nyt
				a2 = mem16[s_st + t1]
				a0 := s_st
				addr_stack @a1, frame.bw
				invoke _emit_node_path
				if r0 == 0 then
					goto .ah_c_err
				end
				addr_stack @a0, frame.bw
				a1 = mem64[stack + frame.ch]
				a2 = 8
				invoke bs.write_msb
				if r0 == 0 then
					goto .ah_c_err
				end
			end

			a0 := s_st
			a1 = mem64[stack + frame.ch]
			invoke _vitter_update
			goto .ah_c_loop

			.ah_c_flush:
			addr_stack @a0, frame.bw
			invoke bs.flush_msb
			t0 = mem32[stack + frame.bw + bs.BitWriter.overflow]
			if t0 ~= 0 then
				goto .ah_c_err
			end
			r0 += 4
			r1 = 1
			goto .ah_c_done

			.ah_c_err:
			r0 = 0
			r1 = 0

			.ah_c_done:
		end
		ret
	end

decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_dst @ abi.s0, s_outlen @ abi.s1, s_st @ abi.s2, s_op @ abi.s3, s_cur @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(br: bs.BitReader, p_left: u64, p_right: u64, p_sym: u64), align 16
			a1 = mem64[a0 + AdapHuffParams.src]
			a2 = mem64[a0 + AdapHuffParams.src_len]
			s_dst = mem64[a0 + AdapHuffParams.dst]
			a3 = mem64[a0 + AdapHuffParams.dst_cap]
			s_st = mem64[a0 + AdapHuffParams.scratch]
			t0 = mem64[a0 + AdapHuffParams.scratch_len]

			if a2 == 0 then
				r0 = 0
				r1 = 1
				goto .ah_d_done
			end
			if a1 == 0 then
				goto .ah_d_err
			end
			if a2 <u 4 then
				goto .ah_d_err
			end
			movi @t1, SCRATCH_BYTES
			if s_st == 0 then
				goto .ah_d_err
			end
			if t0 <u t1 then
				goto .ah_d_err
			end

			// Read 4-byte LE orig_len
			t0 = mem8[a1 + 0]
			t1 = mem8[a1 + 1]
			t1 <<= 8
			t0 |= t1
			t1 = mem8[a1 + 2]
			t1 <<= 16
			t0 |= t1
			t1 = mem8[a1 + 3]
			t1 <<= 24
			t0 |= t1
			s_outlen := t0

			if s_outlen == 0 then
				r0 = 0
				r1 = 1
				goto .ah_d_done
			end
			if s_dst == 0 then
				goto .ah_d_err
			end
			if s_outlen >u a3 then
				goto .ah_d_err
			end

			a1 += 4
			a2 -= 4
			addr_stack @a0, frame.br
			invoke bs.reader_init

			a0 := s_st
			invoke _vitter_init

			movi @t0, _VitterState.left
			t0 += s_st
			mem64[stack + frame.p_left] = t0
			movi @t0, _VitterState.right
			t0 += s_st
			mem64[stack + frame.p_right] = t0
			movi @t0, _VitterState.sym
			t0 += s_st
			mem64[stack + frame.p_sym] = t0

			s_op = 0
			.ah_d_sym:
			if s_op >=u s_outlen then
				goto .ah_d_ok
			end
			s_cur = 0 // root

			.ah_d_walk:
			a0 = mem64[stack + frame.p_left]
			t0 = mem16[a0 + s_cur * 2]
			movi @t1, NODE_NONE
			if t0 == t1 then
				goto .ah_d_leaf
			end
			addr_stack @a0, frame.br
			a1 = 1
			invoke bs.read_msb
			a3 := r1
			a2 := r0
			if a3 == 0 then
				goto .ah_d_err
			end
			if a2 == 0 then
				a0 = mem64[stack + frame.p_left]
				s_cur = mem16[a0 + s_cur * 2]
			else
				a0 = mem64[stack + frame.p_right]
				s_cur = mem16[a0 + s_cur * 2]
			end
			goto .ah_d_walk

			.ah_d_leaf:
			a0 = mem64[stack + frame.p_sym]
			a1 = mem16[a0 + s_cur * 2]
			movi @t0, SYM_NYT
			if a1 == t0 then
				// NYT: read 8-bit literal
				addr_stack @a0, frame.br
				a1 = 8
				invoke bs.read_msb
				a3 := r1
				a1 := r0
				if a3 == 0 then
					goto .ah_d_err
				end
			end
			mem8[s_dst + s_op] = a1
			s_op += 1
			a0 := s_st
			invoke _vitter_update
			goto .ah_d_sym

			.ah_d_ok:
			r0 := s_op
			r1 = 1
			goto .ah_d_done

			.ah_d_err:
			r0 = 0
			r1 = 0

			.ah_d_done:
		end
		ret
	end
end
