// std/compress/legacy/ppmd.asm — Layer 1: PPMd (Prediction by Partial Matching, Order 2..16)
// Features: Order-N context trie, Method D increments, halving rescale, 256-bit exclusion mask,
// adaptive SEE escape estimation, Order -1 excluded fallback, synchronized arena restart.
// Dependencies: std/enc/range_coder.asm ONLY (zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Regions: text

module_version 1, 0, 0

import "std/enc/range_coder.asm" as rc

MIN_SCRATCH = 262144
ARENA_HDR = 512
NONE_IDX = 0xFFFFFFFF
MAX_SUM_FREQ = 8192

// Scratch header offsets (0..511)
OFF_RC = 0
OFF_EXCL = 64
OFF_HIST = 96
OFF_PATH = 128
OFF_SEE = 256
// Arena metadata at 384
OFF_CTX_USED = 384
OFF_CTX_CAP = 388
OFF_SYM_USED = 392
OFF_SYM_CAP = 396
OFF_CTX_BASE = 400
OFF_SYM_BASE = 408
OFF_HIST_LEN = 416
OFF_MAX_ORD = 420
OFF_TOP_ORD = 424

// Context node layout (16 bytes)
CTX_FIRST = 0
CTX_NSYM = 4
CTX_SUM = 6
CTX_SUFFIX = 8
CTX_ORDER = 12
CTX_NODE_SIZE = 16

// Symbol node layout (16 bytes)
SYM_NEXT = 0
SYM_CHILD = 4
SYM_VAL = 8
SYM_FREQ = 10
SYM_NODE_SIZE = 16

// ============================================================================
// Parameters Struct
// ============================================================================

struct PpmdParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	order: u32
	_pad: u32
	orig_len: usize
end

assert PpmdParams.SIZE == 64
assert PpmdParams.ALIGN == 8
assert PpmdParams.src == 0
assert PpmdParams.src_len == 8
assert PpmdParams.dst == 16
assert PpmdParams.dst_cap == 24
assert PpmdParams.scratch == 32
assert PpmdParams.scratch_len == 40
assert PpmdParams.order == 48
assert PpmdParams.orig_len == 56

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _model_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _model_reset
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _build_path
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _ctx_update_sym
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _model_update
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 176
	stack_net 0
end

// hydro: function min_scratch_size(): usize
contract min_scratch_size
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress(p: *const PpmdParams): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function decompress(p: *const PpmdParams): (usize, bool)
contract decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// ============================================================================
// Text Region
// ============================================================================

region text, align=16

min_scratch_size:
	do
		let res @ abi.ret0
		res = 1
		res <<= 18
		ret
	end

// _model_reset(scratch: *u8)
// Resets context/symbol pools, Order-0 root, SEE table, keeping arena bases/caps & max_order.
_model_reset:
	do
		let sc @ abi.arg0
		let i @ abi.arg1, ptr_r @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = 1
		mem32[sc + OFF_CTX_USED] = t0
		t0 = 0
		mem32[sc + OFF_SYM_USED] = t0
		mem32[sc + OFF_HIST_LEN] = t0

		// Init root context 0
		ptr_r = mem64[sc + OFF_CTX_BASE]
		t0 = -1
		t0 >>= 32
		mem32[ptr_r + CTX_FIRST] = t0
		mem32[ptr_r + CTX_SUFFIX] = t0
		t0 = 0
		mem16[ptr_r + CTX_NSYM] = t0
		mem16[ptr_r + CTX_SUM] = t0
		mem8[ptr_r + CTX_ORDER] = t0

		// Init SEE table (32 entries of u16 = 128)
		i = 0
		t0 = 128
		while i <u 32 do
			t1 := i
			t1 <<= 1
			t1 += OFF_SEE
			mem16[sc + t1] = t0
			i += 1
		end
		ret
	end

// _model_init(scratch: *u8, scratch_len: usize, max_order: u32)
_model_init:
	do
		let sc_in @ abi.arg0, slen_in @ abi.arg1, ord_in @ abi.arg2
		let sc @ abi.s0
		let avail @ abi.arg1, ccap @ abi.arg2, scap @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, align 16
			sc := sc_in
			t0 := ord_in
			t0 <<= 32
			t0 >>= 32
			mem32[sc + OFF_MAX_ORD] = t0

			// avail = slen_in - ARENA_HDR
			avail := slen_in
			avail -= ARENA_HDR
			// Allocate 1/4 of nodes as contexts, 3/4 as symbols (each node 16 bytes -> total_nodes = avail >> 4)
			t0 := avail
			t0 >>= 4
			ccap := t0
			ccap >>= 2
			if ccap <u 16 then
				ccap = 16
			end
			scap := t0
			scap -= ccap
			mem32[sc + OFF_CTX_CAP] = ccap
			mem32[sc + OFF_SYM_CAP] = scap

			t1 := sc
			t1 += ARENA_HDR
			mem64[sc + OFF_CTX_BASE] = t1

			t0 := ccap
			t0 <<= 4
			t1 += t0
			mem64[sc + OFF_SYM_BASE] = t1

			sc_in := sc
			invoke _model_reset
		end
		ret
	end

// _build_path(scratch: *u8) -> top_order: u32
// Walks trie from root 0 along hist[0..hist_len-1], filling OFF_PATH[0..top_ord].
_build_path:
	do
		let sc_in @ abi.arg0
		let sc @ abi.s0, cbase @ abi.s1, sbase @ abi.s2
		let ord @ abi.arg1, hlen @ abi.arg2, cur @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, align 16
			sc := sc_in
			cbase = mem64[sc + OFF_CTX_BASE]
			sbase = mem64[sc + OFF_SYM_BASE]
			hlen = mem32[sc + OFF_HIST_LEN]

			cur = 0
			mem32[sc + OFF_PATH] = cur
			ord = 0
			while ord <u hlen do
				// Find symbol hist[ord] in context cur
				t0 = OFF_HIST
				t0 += ord
				t0 = mem8[sc + t0]

				t1 := cur
				t1 <<= 4
				cur = mem32[cbase + t1]
				// cur is now sym_idx
				t1 = -1
				t1 >>= 32
				while cur ~= t1 do
					res := cur
					res <<= 4
					res += SYM_VAL
					res = mem8[sbase + res]
					if res == t0 then
						break
					end
					res := cur
					res <<= 4
					cur = mem32[sbase + res]
				end
				if cur == t1 then
					break
				end
				res := cur
				res <<= 4
				res += SYM_CHILD
				cur = mem32[sbase + res]
				if cur == t1 then
					break
				end
				ord += 1
				t0 := ord
				t0 <<= 2
				t0 += OFF_PATH
				mem32[sc + t0] = cur
			end
			mem32[sc + OFF_TOP_ORD] = ord
			res := ord
		end
		ret
	end

// _ctx_update_sym(scratch: *u8, ctx_idx: u32, sym: u32) -> sym_idx: u32 (or NONE_IDX if pool full)
// Increments freq of sym in ctx_idx (+2, or inserts with freq=2), rescales if sum_freq >= MAX_SUM_FREQ.
_ctx_update_sym:
	do
		let sc_in @ abi.arg0, cidx_in @ abi.arg1, sym_in @ abi.arg2
		let sc @ abi.s0, cbase @ abi.s1, sbase @ abi.s2, cptr @ abi.s3, sidx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sc := sc_in
			cbase = mem64[sc + OFF_CTX_BASE]
			sbase = mem64[sc + OFF_SYM_BASE]
			cptr := cidx_in
			cptr <<= 32
			cptr >>= 32
			cptr <<= 4
			cptr += cbase

			a1 := sym_in
			a1 &= 0xFF

			// Search symbol list
			sidx = mem32[cptr + CTX_FIRST]
			t1 = -1
			t1 >>= 32
			while sidx ~= t1 do
				t0 := sidx
				t0 <<= 4
				t0 += SYM_VAL
				t0 = mem8[sbase + t0]
				if t0 == a1 then
					break
				end
				t0 := sidx
				t0 <<= 4
				sidx = mem32[sbase + t0]
			end

			if sidx == t1 then
				// Allocate new symbol node
				sidx = mem32[sc + OFF_SYM_USED]
				t0 = mem32[sc + OFF_SYM_CAP]
				if sidx >=u t0 then
					res := t1
				else
					t0 := sidx
					t0 += 1
					mem32[sc + OFF_SYM_USED] = t0

					t0 := sidx
					t0 <<= 4
					t0 += sbase
					a0 = mem32[cptr + CTX_FIRST]
					mem32[t0 + SYM_NEXT] = a0
					mem32[t0 + SYM_CHILD] = t1
					mem8[t0 + SYM_VAL] = a1
					a0 = 2
					mem16[t0 + SYM_FREQ] = a0
					mem32[cptr + CTX_FIRST] = sidx

					a0 = mem16[cptr + CTX_NSYM]
					a0 += 1
					mem16[cptr + CTX_NSYM] = a0
					a0 = mem16[cptr + CTX_SUM]
					a0 += 2
					mem16[cptr + CTX_SUM] = a0
					res := sidx
				end
			else
				t0 := sidx
				t0 <<= 4
				t0 += sbase
				a0 = mem16[t0 + SYM_FREQ]
				a0 += 2
				mem16[t0 + SYM_FREQ] = a0
				a0 = mem16[cptr + CTX_SUM]
				a0 += 2
				mem16[cptr + CTX_SUM] = a0
				res := sidx
			end

			// Rescale if sum_freq >= MAX_SUM_FREQ
			if sidx ~= t1 then
				a0 = mem16[cptr + CTX_SUM]
				t0 = MAX_SUM_FREQ
				if a0 >=u t0 then
					a0 = 0
					a1 = mem32[cptr + CTX_FIRST]
					while a1 ~= t1 do
						t0 := a1
						t0 <<= 4
						t0 += sbase
						a1 = mem16[t0 + SYM_FREQ]
						a1 += 1
						a1 >>= 1
						mem16[t0 + SYM_FREQ] = a1
						a0 += a1
						a1 = mem32[t0 + SYM_NEXT]
					end
					mem16[cptr + CTX_SUM] = a0
				end
			end
			res := sidx
		end
		ret
	end

// _model_update(scratch: *u8, sym: u32)
// Updates contexts 0..top_ord with sym, creates child context at top_ord if deeper order allowed,
// resets model if arena fills, and pushes sym into hist[0].
_model_update:
	do
		let sc_in @ abi.arg0, sym_in @ abi.arg1
		let sc @ abi.s0, sym @ abi.s1, o @ abi.s2, top @ abi.s3, full @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_maxo: u64, l_hlen: u64), align 16
			sc := sc_in
			sym := sym_in
			sym &= 0xFF
			top = mem32[sc + OFF_TOP_ORD]
			t0 = mem32[sc + OFF_MAX_ORD]
			mem64[stack + frame.l_maxo] = t0
			t0 = mem32[sc + OFF_HIST_LEN]
			mem64[stack + frame.l_hlen] = t0

			full = 0
			o = 0
			while o <=u top do
				t0 := o
				t0 <<= 2
				t0 += OFF_PATH
				a1 = mem32[sc + t0]
				a0 := sc
				a2 := sym
				invoke _ctx_update_sym
				t1 = -1
				t1 >>= 32
				if r0 == t1 then
					full = 1
					break
				end
				o += 1
			end

			// Grow trie by one level along hist[top] if top < hlen and top < max_ord
			if full == 0 then
				t0 = mem64[stack + frame.l_maxo]
				t1 = mem64[stack + frame.l_hlen]
				if top <u t0 then
					if top <u t1 then
						// Find or create symbol hist[top] in ctx_path[top], attach new child ctx, then add sym to child!
						t0 = OFF_HIST
						t0 += top
						a2 = mem8[sc + t0]
						t0 := top
						t0 <<= 2
						t0 += OFF_PATH
						a1 = mem32[sc + t0]
						a0 := sc
						invoke _ctx_update_sym
						t1 = -1
						t1 >>= 32
						if r0 == t1 then
							full = 1
						else
							// Allocate new child context if SYM_CHILD == NONE
							t0 := r0
							t0 <<= 4
							a0 = mem64[sc + OFF_SYM_BASE]
							t0 += a0
							a1 = mem32[t0 + SYM_CHILD]
							if a1 == t1 then
								a1 = mem32[sc + OFF_CTX_USED]
								a2 = mem32[sc + OFF_CTX_CAP]
								if a1 >=u a2 then
									full = 1
								else
									a2 := a1
									a2 += 1
									mem32[sc + OFF_CTX_USED] = a2
									mem32[t0 + SYM_CHILD] = a1

									// Init new context node a1
									t0 := a1
									t0 <<= 4
									a0 = mem64[sc + OFF_CTX_BASE]
									t0 += a0
									mem32[t0 + CTX_FIRST] = t1
									a2 := top
									a2 <<= 2
									a2 += OFF_PATH
									a2 = mem32[sc + a2]
									mem32[t0 + CTX_SUFFIX] = a2
									a2 = 0
									mem16[t0 + CTX_NSYM] = a2
									mem16[t0 + CTX_SUM] = a2
									a2 := top
									a2 += 1
									mem8[t0 + CTX_ORDER] = a2

									// Add sym to the new deeper context
									a0 := sc
									a2 := sym
									invoke _ctx_update_sym
									t1 = -1
									t1 >>= 32
									if r0 == t1 then
										full = 1
									end
								end
							end
						end
					end
				end
			end

			if full ~= 0 then
				a0 := sc
				invoke _model_reset
			else
				// Shift hist right by 1 and insert sym at hist[0]
				o = 15
				while o >u 0 do
					t0 := o
					t0 -= 1
					t0 += OFF_HIST
					a0 = mem8[sc + t0]
					t1 := o
					t1 += OFF_HIST
					mem8[sc + t1] = a0
					o -= 1
				end
				mem8[sc + OFF_HIST] = sym
				t0 = mem64[stack + frame.l_hlen]
				t1 = mem64[stack + frame.l_maxo]
				if t0 <u t1 then
					t0 += 1
					mem32[sc + OFF_HIST_LEN] = t0
				end
			end
		end
		ret
	end

compress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, pos @ abi.s2, ord @ abi.s3, sym @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_src: u64, l_slen: u64, l_ok: u64, l_found: u64, l_fcum: u64, l_ffreq: u64, l_vsum: u64, l_sidx: u64, l_cptr: u64), align 16
			p := p_in
			a0 = mem32[p + PpmdParams.order]
			if a0 <u 2 then
				r0 = 0
				r1 = 0
			elseif a0 >u 16 then
				r0 = 0
				r1 = 0
			else
				sc = mem64[p + PpmdParams.scratch]
				invoke min_scratch_size
				t1 := r0
				t0 = mem64[p + PpmdParams.scratch_len]
				a0 = mem64[p + PpmdParams.dst]
				a1 = mem64[p + PpmdParams.src]
				mem64[stack + frame.l_src] = a1
				a2 = mem64[p + PpmdParams.src_len]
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
					// Init model & RangeEnc
					a0 := sc
					a1 := t0
					a2 = mem32[p + PpmdParams.order]
					invoke _model_init

					a0 := sc
					a1 = mem64[p + PpmdParams.dst]
					a2 = mem64[p + PpmdParams.dst_cap]
					invoke rc.enc_init

					t0 = 1
					mem64[stack + frame.l_ok] = t0
					pos = 0
					t1 = mem64[stack + frame.l_slen]
					while pos <u t1 do
						a0 = mem64[stack + frame.l_src]
						sym = mem8[a0 + pos]

						// Clear 256-bit exclusion mask
						t0 = 0
						mem64[sc + OFF_EXCL] = t0
						mem64[sc + OFF_EXCL + 8] = t0
						mem64[sc + OFF_EXCL + 16] = t0
						mem64[sc + OFF_EXCL + 24] = t0

						a0 := sc
						invoke _build_path
						ord := r0

						t0 = 0
						mem64[stack + frame.l_found] = t0

						// Walk orders from top down to 0
						while ord <=u 16 do
							t0 := ord
							t0 <<= 2
							t0 += OFF_PATH
							a0 = mem32[sc + t0]
							a0 <<= 4
							t1 = mem64[sc + OFF_CTX_BASE]
							a0 += t1
							mem64[stack + frame.l_cptr] = a0

							a1 = mem16[a0 + CTX_NSYM]
							if a1 >u 0 then
								// Scan symbol list computing visible sum & checking for sym
								a2 = 0
								a3 = mem32[a0 + CTX_FIRST]
								t0 = 0
								mem64[stack + frame.l_found] = t0
								t1 = -1
								t1 >>= 32
								while a3 ~= t1 do
									a0 := a3
									a0 <<= 4
									t0 = mem64[sc + OFF_SYM_BASE]
									a0 += t0
									t0 = mem8[a0 + SYM_VAL]
									// Test exclusion bit t0
									a1 := t0
									a1 >>= 6
									a1 <<= 3
									a1 += OFF_EXCL
									a1 = mem64[sc + a1]
									t1 := t0
									t1 &= 63
									if_arch x86
										push rcx
										mov rcx, @t1
										shr @a1, cl
										pop rcx
									elseif_arch aarch64
										lsr @a1, @a1, @t1
									end
									a1 &= 1
									if a1 == 0 then
										t1 = mem16[a0 + SYM_FREQ]
										if t0 == sym then
											mem64[stack + frame.l_fcum] = a2
											mem64[stack + frame.l_ffreq] = t1
											t0 = 1
											mem64[stack + frame.l_found] = t0
										end
										a2 += t1
									end
									a3 = mem32[a0 + SYM_NEXT]
									t1 = -1
									t1 >>= 32
								end
								mem64[stack + frame.l_vsum] = a2

								if a2 >u 0 then
									// SEE index = (min(nsym, 7) << 2) | min(ord, 3)
									a0 = mem64[stack + frame.l_cptr]
									a1 = mem16[a0 + CTX_NSYM]
									t0 := a1
									if t0 >u 7 then
										t0 = 7
									end
									t0 <<= 2
									t1 := ord
									if t1 >u 3 then
										t1 = 3
									end
									t0 |= t1
									mem64[stack + frame.l_sidx] = t0

									t0 <<= 1
									t0 += OFF_SEE
									a3 = mem16[sc + t0]
									// esc_w = max(1, (nsym * see_esc) >> 8)
									a3 *= a1
									a3 >>= 8
									if a3 == 0 then
										a3 = 1
									end

									t0 = mem64[stack + frame.l_found]
									if t0 ~= 0 then
										// Encode hit: (fcum, ffreq, vsum + esc_w)
										a0 := sc
										a1 = mem64[stack + frame.l_fcum]
										a2 = mem64[stack + frame.l_ffreq]
										t0 = mem64[stack + frame.l_vsum]
										a3 += t0
										invoke rc.enc_cum
										if r0 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end
										// Update SEE (-4, min 32)
										t0 = mem64[stack + frame.l_sidx]
										t0 <<= 1
										t0 += OFF_SEE
										t1 = mem16[sc + t0]
										if t1 >u 36 then
											t1 -= 4
										else
											t1 = 32
										end
										mem16[sc + t0] = t1
										break
									else
										// Encode escape: (vsum, esc_w, vsum + esc_w)
										a1 = mem64[stack + frame.l_vsum]
										a2 := a3
										a3 += a1
										a0 := sc
										invoke rc.enc_cum
										if r0 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end
										// Update SEE (+12, max 512)
										t0 = mem64[stack + frame.l_sidx]
										t0 <<= 1
										t0 += OFF_SEE
										t1 = mem16[sc + t0]
										t1 += 12
										if t1 >u 512 then
											t1 = 512
										end
										mem16[sc + t0] = t1

										// Mark all symbols in ctx as excluded
										a0 = mem64[stack + frame.l_cptr]
										a3 = mem32[a0 + CTX_FIRST]
										t1 = -1
										t1 >>= 32
										while a3 ~= t1 do
											a0 := a3
											a0 <<= 4
											t0 = mem64[sc + OFF_SYM_BASE]
											a0 += t0
											t0 = mem8[a0 + SYM_VAL]
											a1 := t0
											a1 >>= 6
											a1 <<= 3
											a1 += OFF_EXCL
											a2 = mem64[sc + a1]
											t0 &= 63
											t1 = 1
											if_arch x86
												push rcx
												mov rcx, @t0
												shl @t1, cl
												pop rcx
											elseif_arch aarch64
												lsl @t1, @t1, @t0
											end
											a2 |= t1
											mem64[sc + a1] = a2
											a3 = mem32[a0 + SYM_NEXT]
											t1 = -1
											t1 >>= 32
										end
									end
								end
							end

							if ord == 0 then
								break
							end
							ord -= 1
						end

						t0 = mem64[stack + frame.l_ok]
						if t0 == 0 then
							break
						end

						// Order -1 equiprobable fallback over non-excluded symbols
						t0 = mem64[stack + frame.l_found]
						if t0 == 0 then
							a1 = 0
							a3 = 0
							a0 = 0
							while a0 <u 256 do
								t0 := a0
								t0 >>= 6
								t0 <<= 3
								t0 += OFF_EXCL
								t0 = mem64[sc + t0]
								t1 := a0
								t1 &= 63
								if_arch x86
									push rcx
									mov rcx, @t1
									shr @t0, cl
									pop rcx
								elseif_arch aarch64
									lsr @t0, @t0, @t1
								end
								t0 &= 1
								if t0 == 0 then
									if a0 <u sym then
										a1 += 1
									end
									a3 += 1
								end
								a0 += 1
							end
							a0 := sc
							a2 = 1
							invoke rc.enc_cum
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.l_ok] = t0
								break
							end
						end

						a0 := sc
						a1 := sym
						invoke _model_update

						pos += 1
						t1 = mem64[stack + frame.l_slen]
					end

					t0 = mem64[stack + frame.l_ok]
					if t0 == 0 then
						r0 = 0
						r1 = 0
					else
						a0 := sc
						invoke rc.enc_finish
					end
				end
			end
		end
		ret
	end

decompress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, sc @ abi.s1, out_pos @ abi.s2, ord @ abi.s3, sym @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_dst: u64, l_olen: u64, l_ok: u64, l_found: u64, l_vsum: u64, l_escw: u64, l_sidx: u64, l_cptr: u64, l_tgt: u64), align 16
			p := p_in
			a0 = mem32[p + PpmdParams.order]
			if a0 <u 2 then
				r0 = 0
				r1 = 0
			elseif a0 >u 16 then
				r0 = 0
				r1 = 0
			else
				sc = mem64[p + PpmdParams.scratch]
				invoke min_scratch_size
				t1 := r0
				t0 = mem64[p + PpmdParams.scratch_len]
				a0 = mem64[p + PpmdParams.orig_len]
				mem64[stack + frame.l_olen] = a0
				a1 = mem64[p + PpmdParams.dst_cap]
				a2 = mem64[p + PpmdParams.dst]
				mem64[stack + frame.l_dst] = a2
				a3 = mem64[p + PpmdParams.src]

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
					// Init model & RangeDec
					a0 := sc
					a1 := t0
					a2 = mem32[p + PpmdParams.order]
					invoke _model_init

					a0 := sc
					a1 = mem64[p + PpmdParams.src]
					a2 = mem64[p + PpmdParams.src_len]
					invoke rc.dec_init
					if r0 == 0 then
						r0 = 0
						r1 = 0
					else
						t0 = 1
						mem64[stack + frame.l_ok] = t0
						out_pos = 0
						sym = 0
						t1 = mem64[stack + frame.l_olen]
						while out_pos <u t1 do
							t0 = 0
							mem64[sc + OFF_EXCL] = t0
							mem64[sc + OFF_EXCL + 8] = t0
							mem64[sc + OFF_EXCL + 16] = t0
							mem64[sc + OFF_EXCL + 24] = t0

							a0 := sc
							invoke _build_path
							ord := r0

							t0 = 0
							mem64[stack + frame.l_found] = t0

							while ord <=u 16 do
								t0 := ord
								t0 <<= 2
								t0 += OFF_PATH
								a0 = mem32[sc + t0]
								a0 <<= 4
								t1 = mem64[sc + OFF_CTX_BASE]
								a0 += t1
								mem64[stack + frame.l_cptr] = a0

								a1 = mem16[a0 + CTX_NSYM]
								if a1 >u 0 then
									// Compute visible sum
									a2 = 0
									a3 = mem32[a0 + CTX_FIRST]
									t1 = -1
									t1 >>= 32
									while a3 ~= t1 do
										a0 := a3
										a0 <<= 4
										t0 = mem64[sc + OFF_SYM_BASE]
										a0 += t0
										t0 = mem8[a0 + SYM_VAL]
										a1 := t0
										a1 >>= 6
										a1 <<= 3
										a1 += OFF_EXCL
										a1 = mem64[sc + a1]
										t0 &= 63
										if_arch x86
											push rcx
											mov rcx, @t0
											shr @a1, cl
											pop rcx
										elseif_arch aarch64
											lsr @a1, @a1, @t0
										end
										a1 &= 1
										if a1 == 0 then
											t0 = mem16[a0 + SYM_FREQ]
											a2 += t0
										end
										a3 = mem32[a0 + SYM_NEXT]
									end
									mem64[stack + frame.l_vsum] = a2

									if a2 >u 0 then
										a0 = mem64[stack + frame.l_cptr]
										a1 = mem16[a0 + CTX_NSYM]
										t0 := a1
										if t0 >u 7 then
											t0 = 7
										end
										t0 <<= 2
										t1 := ord
										if t1 >u 3 then
											t1 = 3
										end
										t0 |= t1
										mem64[stack + frame.l_sidx] = t0

										t0 <<= 1
										t0 += OFF_SEE
										a3 = mem16[sc + t0]
										a3 *= a1
										a3 >>= 8
										if a3 == 0 then
											a3 = 1
										end
										mem64[stack + frame.l_escw] = a3

										a1 := a2
										a1 += a3
										a0 := sc
										invoke rc.dec_get_freq
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end
										mem64[stack + frame.l_tgt] = r0
										t0 = mem64[stack + frame.l_vsum]
										t1 = mem64[stack + frame.l_escw]
										t1 += t0
										if r0 >=u t1 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end

										if r0 <u t0 then
											// Find symbol whose interval contains l_tgt
											a2 = 0
											a0 = mem64[stack + frame.l_cptr]
											a3 = mem32[a0 + CTX_FIRST]
											t1 = -1
											t1 >>= 32
											while a3 ~= t1 do
												a0 := a3
												a0 <<= 4
												t0 = mem64[sc + OFF_SYM_BASE]
												a0 += t0
												t0 = mem8[a0 + SYM_VAL]
												a1 := t0
												a1 >>= 6
												a1 <<= 3
												a1 += OFF_EXCL
												a1 = mem64[sc + a1]
												t1 := t0
												t1 &= 63
												if_arch x86
													push rcx
													mov rcx, @t1
													shr @a1, cl
													pop rcx
												elseif_arch aarch64
													lsr @a1, @a1, @t1
												end
												a1 &= 1
												if a1 == 0 then
													t1 = mem16[a0 + SYM_FREQ]
													a1 := a2
													a1 += t1
													t1 = mem64[stack + frame.l_tgt]
													if t1 <u a1 then
														sym := t0
														t0 = 1
														mem64[stack + frame.l_found] = t0
														break
													end
													a2 := a1
												end
												a3 = mem32[a0 + SYM_NEXT]
												t1 = -1
												t1 >>= 32
											end
											t0 = mem64[stack + frame.l_found]
											if t0 == 0 then
												t0 = 0
												mem64[stack + frame.l_ok] = t0
												break
											end

											// a2 = cum_low, r0 = freq (reload from a0 to be alias-safe!)
											a1 := a2
											a2 = mem16[a0 + SYM_FREQ]
											a3 = mem64[stack + frame.l_vsum]
											t0 = mem64[stack + frame.l_escw]
											a3 += t0
											a0 := sc
											invoke rc.dec_update
											if r0 == 0 then
												t0 = 0
												mem64[stack + frame.l_ok] = t0
												break
											end

											// Update SEE (-4, min 32)
											t0 = mem64[stack + frame.l_sidx]
											t0 <<= 1
											t0 += OFF_SEE
											t1 = mem16[sc + t0]
											if t1 >u 36 then
												t1 -= 4
											else
												t1 = 32
											end
											mem16[sc + t0] = t1
											break
										else
											// Escape!
											a1 = mem64[stack + frame.l_vsum]
											a2 = mem64[stack + frame.l_escw]
											a3 := a1
											a3 += a2
											a0 := sc
											invoke rc.dec_update
											if r0 == 0 then
												t0 = 0
												mem64[stack + frame.l_ok] = t0
												break
											end

											// Update SEE (+12, max 512)
											t0 = mem64[stack + frame.l_sidx]
											t0 <<= 1
											t0 += OFF_SEE
											t1 = mem16[sc + t0]
											t1 += 12
											if t1 >u 512 then
												t1 = 512
											end
											mem16[sc + t0] = t1

											// Mark all symbols in ctx as excluded
											a0 = mem64[stack + frame.l_cptr]
											a3 = mem32[a0 + CTX_FIRST]
											t1 = -1
											t1 >>= 32
											while a3 ~= t1 do
												a0 := a3
												a0 <<= 4
												t0 = mem64[sc + OFF_SYM_BASE]
												a0 += t0
												t0 = mem8[a0 + SYM_VAL]
												a1 := t0
												a1 >>= 6
												a1 <<= 3
												a1 += OFF_EXCL
												a2 = mem64[sc + a1]
												t0 &= 63
												t1 = 1
												if_arch x86
													push rcx
													mov rcx, @t0
													shl @t1, cl
													pop rcx
												elseif_arch aarch64
													lsl @t1, @t1, @t0
												end
												a2 |= t1
												mem64[sc + a1] = a2
												a3 = mem32[a0 + SYM_NEXT]
												t1 = -1
												t1 >>= 32
											end
										end
									end
								end

								if ord == 0 then
									break
								end
								ord -= 1
							end

							t0 = mem64[stack + frame.l_ok]
							if t0 == 0 then
								break
							end

							// Order -1 equiprobable fallback
							t0 = mem64[stack + frame.l_found]
							if t0 == 0 then
								// Count non-excluded symbols
								a3 = 0
								a0 = 0
								while a0 <u 256 do
									t0 := a0
									t0 >>= 6
									t0 <<= 3
									t0 += OFF_EXCL
									t0 = mem64[sc + t0]
									t1 := a0
									t1 &= 63
									if_arch x86
										push rcx
										mov rcx, @t1
										shr @t0, cl
										pop rcx
									elseif_arch aarch64
										lsr @t0, @t0, @t1
									end
									t0 &= 1
									if t0 == 0 then
										a3 += 1
									end
									a0 += 1
								end
								if a3 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								mem64[stack + frame.l_vsum] = a3
								a1 := a3
								a0 := sc
								invoke rc.dec_get_freq
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								t1 = mem64[stack + frame.l_vsum]
								if r0 >=u t1 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
								mem64[stack + frame.l_tgt] = r0

								// Find l_tgt-th non-excluded byte
								a1 = 0
								a2 = 0
								while a2 <u 256 do
									t0 := a2
									t0 >>= 6
									t0 <<= 3
									t0 += OFF_EXCL
									t0 = mem64[sc + t0]
									t1 := a2
									t1 &= 63
									if_arch x86
										mov rcx, @t1
										shr @t0, cl
									elseif_arch aarch64
										lsr @t0, @t0, @t1
									end
									t0 &= 1
									if t0 == 0 then
										t1 = mem64[stack + frame.l_tgt]
										if a1 == t1 then
											sym := a2
											break
										end
										a1 += 1
									end
									a2 += 1
								end

								a0 := sc
								a1 = mem64[stack + frame.l_tgt]
								a2 = 1
								a3 = mem64[stack + frame.l_vsum]
								invoke rc.dec_update
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.l_ok] = t0
									break
								end
							end

							a0 = mem64[stack + frame.l_dst]
							mem8[a0 + out_pos] = sym
							out_pos += 1

							a0 := sc
							a1 := sym
							invoke _model_update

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
		end
		ret
	end

end
