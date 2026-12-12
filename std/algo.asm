// std/algo.asm — Layer 1: Freestanding bare-metal algorithms & data structures
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 canonical ABIs, pin-safe, zero-heap, contract-verified.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Layer 0: Shared Caller-Owned Struct Layouts (dual-arch, 0 bytes emitted)
// ============================================================================

// Power-of-2 lock-free SPSC circular queue header (caller-owned backing array)
struct RingBuf
	buf:   u64   // +0  caller-owned backing array pointer
	mask:  u32   // +8  cap_elems - 1 (power-of-2 mask)
	head:  u32   // +12 consumer read index (monotonic u32)
	tail:  u32   // +16 producer write index (monotonic u32)
	_pad0: u32   // +20
	_pad1: u64   // +24
end
assert RingBuf.SIZE == 32

// O(1) 64-slot hardware bit-scan allocator (caller-owned)
struct SlotBitmap
	used: u64    // +0  bit i = 1 if slot i is allocated
	cap:  u32    // +8  slot count (1..64)
	_pad: u32    // +12
end
assert SlotBitmap.SIZE == 16

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================
if_abi none
else
	// hydro: function ring_init(rb: *RingBuf, buf: *u8, cap_elems: u32): bool
	contract ring_init
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function ring_count(rb: *const RingBuf): u32
	contract ring_count
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function ring_push_u32(rb: *RingBuf, val: u32): bool
	contract ring_push_u32
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function ring_pop_u32(rb: *RingBuf, out: *u32): bool
	contract ring_pop_u32
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function ring_push_u64(rb: *RingBuf, val: u64): bool
	contract ring_push_u64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function ring_pop_u64(rb: *RingBuf, out: *u64): bool
	contract ring_pop_u64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function slotmap_init(sm: *SlotBitmap, cap: u32): bool
	contract slotmap_init
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function slotmap_alloc(sm: *SlotBitmap): i64
	contract slotmap_alloc
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function slotmap_free(sm: *SlotBitmap, slot: u32): bool
	contract slotmap_free
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function slotmap_is_used(sm: *const SlotBitmap, slot: u32): bool
	contract slotmap_is_used
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg3, abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function heapsort_u32(arr: *u32, len: usize)
	contract heapsort_u32
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 48
		stack_net 0
	end
	// hydro: function heapsort_u64(arr: *u64, len: usize)
	contract heapsort_u64
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 48
		stack_net 0
	end
	// hydro: function bsearch_u32(arr: *const u32, len: usize, key: u32): i64
	contract bsearch_u32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function bsearch_u64(arr: *const u64, len: usize, key: u64): i64
	contract bsearch_u64
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fnv1a_64(data: *const u8, len: usize): u64
	contract fnv1a_64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function xorshift32(state: *u32): u32
	contract xorshift32
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function splitmix64(state: *u64): u64
	contract splitmix64
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function pcg32(state_ptr: *u64, inc: u64): u32
	contract pcg32
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function u32_to_unit_f64(u: u32): u64
	contract u32_to_unit_f64
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function pcg32_next_f64(state_ptr: *u64, inc: u64): u64
	contract pcg32_next_f64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16
if_abi none
else
	// ------------------------------------------------------------------------
	// 1. RingBuf (32-byte power-of-2 lock-free SPSC circular queue)
	// ------------------------------------------------------------------------

	align 16
	ring_init:
		do
			let rb @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r @ abi.ret0
			if rb == 0 then
				r = 0
				ret
			end
			if buf == 0 then
				r = 0
				ret
			end
			if cap <u 2 then
				r = 0
				ret
			end
			t0 = 1
			t0 <<= 31
			if cap >u t0 then
				r = 0
				ret
			end
			t0 = cap
			t0 -= 1
			t1 = cap
			t1 &= t0
			if t1 ~= 0 then
				r = 0
				ret
			end
			mem64[rb + RingBuf.buf] = buf
			mem32[rb + RingBuf.mask] = t0
			t1 = 0
			mem32[rb + RingBuf.head] = t1
			mem32[rb + RingBuf.tail] = t1
			mem32[rb + RingBuf._pad0] = t1
			mem64[rb + RingBuf._pad1] = t1
			r = 1
			ret
		end

	align 16
	ring_count:
		do
			let rb @ abi.arg0, p @ abi.arg1
			let t @ abi.t0, h @ abi.t1, r @ abi.ret0
			if_arch aarch64
				add @p, @rb, RingBuf.tail
				ldar @t:32, [@p]
				add @p, @rb, RingBuf.head
				ldar @h:32, [@p]
				sub @r:32, @t:32, @h:32
			elseif_arch x86_64
				mov @t:32, dword [@rb + RingBuf.tail]
				mov @h:32, dword [@rb + RingBuf.head]
				sub @t:32, @h:32
				mov @r:32, @t:32
			end
			ret
		end

	align 16
	ring_push_u32:
		do
			let rb @ abi.arg0, val @ abi.arg1, tail @ abi.arg2, head @ abi.arg3
			let mask @ abi.t0, tmp @ abi.t1, r @ abi.ret0
			tail = mem32[rb + RingBuf.tail]
			if_arch aarch64
				add @tmp, @rb, RingBuf.head
				ldar @head:32, [@tmp]
			elseif_arch x86_64
				mov @head:32, dword [@rb + RingBuf.head]
			end
			mask = mem32[rb + RingBuf.mask]
			tmp:32 = tail:32
			tmp:32 -= head:32
			if tmp >u mask then
				r = 0
				ret
			end
			tmp:32 = tail:32
			tmp:32 &= mask:32
			head = mem64[rb + RingBuf.buf]
			mem32[head + tmp * 4] = val
			tail:32 += 1
			if_arch aarch64
				add @tmp, @rb, RingBuf.tail
				stlr @tail:32, [@tmp]
			elseif_arch x86_64
				mov dword [@rb + RingBuf.tail], @tail:32
			end
			r = 1
			ret
		end

	align 16
	ring_pop_u32:
		do
			let rb @ abi.arg0, outp @ abi.arg1, head @ abi.arg2, tail @ abi.arg3
			let mask @ abi.t0, tmp @ abi.t1, r @ abi.ret0
			head = mem32[rb + RingBuf.head]
			if_arch aarch64
				add @tmp, @rb, RingBuf.tail
				ldar @tail:32, [@tmp]
			elseif_arch x86_64
				mov @tail:32, dword [@rb + RingBuf.tail]
			end
			if head == tail then
				r = 0
				ret
			end
			mask = mem32[rb + RingBuf.mask]
			tmp:32 = head:32
			tmp:32 &= mask:32
			tail = mem64[rb + RingBuf.buf]
			mask = mem32[tail + tmp * 4]
			if outp ~= 0 then
				mem32[outp] = mask
			end
			head:32 += 1
			if_arch aarch64
				add @tmp, @rb, RingBuf.head
				stlr @head:32, [@tmp]
			elseif_arch x86_64
				mov dword [@rb + RingBuf.head], @head:32
			end
			r = 1
			ret
		end

	align 16
	ring_push_u64:
		do
			let rb @ abi.arg0, val @ abi.arg1, tail @ abi.arg2, head @ abi.arg3
			let mask @ abi.t0, tmp @ abi.t1, r @ abi.ret0
			tail = mem32[rb + RingBuf.tail]
			if_arch aarch64
				add @tmp, @rb, RingBuf.head
				ldar @head:32, [@tmp]
			elseif_arch x86_64
				mov @head:32, dword [@rb + RingBuf.head]
			end
			mask = mem32[rb + RingBuf.mask]
			tmp:32 = tail:32
			tmp:32 -= head:32
			if tmp >u mask then
				r = 0
				ret
			end
			tmp:32 = tail:32
			tmp:32 &= mask:32
			head = mem64[rb + RingBuf.buf]
			mem64[head + tmp * 8] = val
			tail:32 += 1
			if_arch aarch64
				add @tmp, @rb, RingBuf.tail
				stlr @tail:32, [@tmp]
			elseif_arch x86_64
				mov dword [@rb + RingBuf.tail], @tail:32
			end
			r = 1
			ret
		end

	align 16
	ring_pop_u64:
		do
			let rb @ abi.arg0, outp @ abi.arg1, head @ abi.arg2, tail @ abi.arg3
			let mask @ abi.t0, tmp @ abi.t1, r @ abi.ret0
			head = mem32[rb + RingBuf.head]
			if_arch aarch64
				add @tmp, @rb, RingBuf.tail
				ldar @tail:32, [@tmp]
			elseif_arch x86_64
				mov @tail:32, dword [@rb + RingBuf.tail]
			end
			if head == tail then
				r = 0
				ret
			end
			mask = mem32[rb + RingBuf.mask]
			tmp:32 = head:32
			tmp:32 &= mask:32
			tail = mem64[rb + RingBuf.buf]
			mask = mem64[tail + tmp * 8]
			if outp ~= 0 then
				mem64[outp] = mask
			end
			head:32 += 1
			if_arch aarch64
				add @tmp, @rb, RingBuf.head
				stlr @head:32, [@tmp]
			elseif_arch x86_64
				mov dword [@rb + RingBuf.head], @head:32
			end
			r = 1
			ret
		end

	// ------------------------------------------------------------------------
	// 2. SlotBitmap (16-byte O(1) 64-slot hardware bit-scan allocator)
	// ------------------------------------------------------------------------

	align 16
	slotmap_init:
		do
			let sm @ abi.arg0, cap @ abi.arg1
			let t0 @ abi.t0, t1 @ abi.t1, r @ abi.ret0
			if sm == 0 then
				r = 0
				ret
			end
			t0 = cap
			t0 -= 1
			if t0 >=u 64 then
				r = 0
				ret
			end
			t1 = 0
			mem64[sm + SlotBitmap.used] = t1
			mem32[sm + SlotBitmap.cap] = cap
			mem32[sm + SlotBitmap._pad] = t1
			r = 1
			ret
		end

	align 16
	slotmap_alloc:
		do
			let a0 @ abi.arg0, sm @ abi.arg1, used @ abi.arg2
			let cap @ abi.t0, idx @ abi.t1, r @ abi.ret0
			sm = a0
			used = mem64[sm + SlotBitmap.used]
			cap = mem32[sm + SlotBitmap.cap]
			idx = used
			idx = ~idx
			if idx == 0 then
				r = -1
				ret
			end
			if_arch x86_64
				bsf @idx, @idx
			elseif_arch aarch64
				rbit @idx, @idx
				clz @idx, @idx
			end
			if idx >=u cap then
				r = -1
				ret
			end
			cap = 1
			if_arch x86_64
				mov ecx, @idx:32
				shl @cap, cl
			elseif_arch aarch64
				lsl @cap, @cap, @idx
			end
			used |= cap
			mem64[sm + SlotBitmap.used] = used
			r := idx
			ret
		end

	align 16
	slotmap_free:
		do
			let a0 @ abi.arg0, slot @ abi.arg1, sm @ abi.arg2
			let mask @ abi.t0, used @ abi.t1, r @ abi.ret0
			sm = a0
			mask = mem32[sm + SlotBitmap.cap]
			if slot >=u mask then
				r = 0
				ret
			end
			mask = 1
			if_arch x86_64
				mov ecx, @slot:32
				shl @mask, cl
			elseif_arch aarch64
				lsl @mask, @mask, @slot
			end
			used = mem64[sm + SlotBitmap.used]
			a0 = used
			a0 &= mask
			if a0 == 0 then
				r = 0
				ret
			end
			used ~= mask
			mem64[sm + SlotBitmap.used] = used
			r = 1
			ret
		end

	align 16
	slotmap_is_used:
		do
			let sm @ abi.arg0, slot @ abi.arg1
			let used @ abi.t0, r @ abi.ret0
			used = mem32[sm + SlotBitmap.cap]
			if slot >=u used then
				r = 0
				ret
			end
			used = mem64[sm + SlotBitmap.used]
			if_arch x86_64
				mov ecx, @slot:32
				shr @used, cl
			elseif_arch aarch64
				lsr @used, @used, @slot
			end
			used &= 1
			r := used
			ret
		end

	// ------------------------------------------------------------------------
	// 3. In-Place O(n log n) Worst-Case Heapsort & Binary Search
	// ------------------------------------------------------------------------

	align 16
	heapsort_u32:
		do
			let arr @ abi.arg0, endi @ abi.arg1, start @ abi.arg2, root @ abi.arg3
			let child @ abi.t0, cval @ abi.t1
			let val @ abi.s0, right @ abi.s1, rval @ abi.s2
			frame save abi.s0, abi.s1, abi.s2, align 16
				if endi <u 2 then
					goto .done
				end
				start = endi
				start >>= 1
				.outer:
				if start ~= 0 then
					start -= 1
					root = start
					val = mem32[arr + root * 4]
				else
					endi -= 1
					val = mem32[arr + endi * 4]
					cval = mem32[arr]
					mem32[arr + endi * 4] = cval
					root = 0
				end
				.sift:
				child = root
				child <<= 1
				child += 1
				if child >=u endi then
					goto .place
				end
				cval = mem32[arr + child * 4]
				right = child
				right += 1
				if right <u endi then
					rval = mem32[arr + right * 4]
					if rval >u cval then
						child = right
						cval = rval
					end
				end
				if val >=u cval then
					goto .place
				end
				mem32[arr + root * 4] = cval
				root = child
				goto .sift
				.place:
				mem32[arr + root * 4] = val
				if endi >u 1 then
					goto .outer
				end
				.done:
			end
			ret
		end

	align 16
	heapsort_u64:
		do
			let arr @ abi.arg0, endi @ abi.arg1, start @ abi.arg2, root @ abi.arg3
			let child @ abi.t0, cval @ abi.t1
			let val @ abi.s0, right @ abi.s1, rval @ abi.s2
			frame save abi.s0, abi.s1, abi.s2, align 16
				if endi <u 2 then
					goto .done
				end
				start = endi
				start >>= 1
				.outer:
				if start ~= 0 then
					start -= 1
					root = start
					val = mem64[arr + root * 8]
				else
					endi -= 1
					val = mem64[arr + endi * 8]
					cval = mem64[arr]
					mem64[arr + endi * 8] = cval
					root = 0
				end
				.sift:
				child = root
				child <<= 1
				child += 1
				if child >=u endi then
					goto .place
				end
				cval = mem64[arr + child * 8]
				right = child
				right += 1
				if right <u endi then
					rval = mem64[arr + right * 8]
					if rval >u cval then
						child = right
						cval = rval
					end
				end
				if val >=u cval then
					goto .place
				end
				mem64[arr + root * 8] = cval
				root = child
				goto .sift
				.place:
				mem64[arr + root * 8] = val
				if endi >u 1 then
					goto .outer
				end
				.done:
			end
			ret
		end

	align 16
	bsearch_u32:
		do
			let arr @ abi.arg0, hi @ abi.arg1, key @ abi.arg2, lo @ abi.arg3
			let mid @ abi.t0, val @ abi.t1, r @ abi.ret0
			key <<= 32
			key >>= 32
			lo = 0
			while lo <u hi do
				mid = hi
				mid -= lo
				mid >>= 1
				mid += lo
				val = mem32[arr + mid * 4]
				if val == key then
					r := mid
					ret
				end
				if val <u key then
					lo = mid
					lo += 1
				else
					hi = mid
				end
			end
			r = -1
			ret
		end

	align 16
	bsearch_u64:
		do
			let arr @ abi.arg0, hi @ abi.arg1, key @ abi.arg2, lo @ abi.arg3
			let mid @ abi.t0, val @ abi.t1, r @ abi.ret0
			lo = 0
			while lo <u hi do
				mid = hi
				mid -= lo
				mid >>= 1
				mid += lo
				val = mem64[arr + mid * 8]
				if val == key then
					r := mid
					ret
				end
				if val <u key then
					lo = mid
					lo += 1
				else
					hi = mid
				end
			end
			r = -1
			ret
		end

	// ------------------------------------------------------------------------
	// 4. Deterministic Bare-Metal Hashing & PRNG
	// ------------------------------------------------------------------------

	align 16
	fnv1a_64:
		do
			let p @ abi.arg0, len @ abi.arg1, h @ abi.arg2, prime @ abi.arg3
			let b @ abi.t0, r @ abi.ret0
			movi @h, 0xcbf29ce484222325
			movi @prime, 0x100000001b3
			while len >u 0 do
				b = mem8[p]
				h ~= b
				h *= prime
				p += 1
				len -= 1
			end
			r := h
			ret
		end

	align 16
	xorshift32:
		do
			let p @ abi.arg0, x @ abi.t0, t @ abi.t1, r @ abi.ret0
			x = mem32[p]
			t:32 = x:32
			t:32 <<= 13
			x:32 ~= t:32
			t:32 = x:32
			t:32 >>= 17
			x:32 ~= t:32
			t:32 = x:32
			t:32 <<= 5
			x:32 ~= t:32
			mem32[p] = x
			r := x
			ret
		end

	align 16
	splitmix64:
		do
			let p @ abi.arg0, z @ abi.t0, t @ abi.t1, r @ abi.ret0
			z = mem64[p]
			movi @t, 0x9e3779b97f4a7c15
			z += t
			mem64[p] = z
			t = z
			t >>= 30
			z ~= t
			movi @t, 0xbf58476d1ce4e5b9
			z *= t
			t = z
			t >>= 27
			z ~= t
			movi @t, 0x94d049bb133111eb
			z *= t
			t = z
			t >>= 31
			z ~= t
			r := z
			ret
		end

	// pcg32 — O'Neill PCG-XSH-RR 32-bit PRNG advancing *state_ptr
	//   Inputs  : state_ptr (*u64), inc (u64; forced odd via inc | 1)
	//   Outputs : next u32 (zero-extended in abi.ret0)
	align 16
	pcg32:
		do
			let state_ptr @ abi.arg0, inc @ abi.arg1
			let old @ abi.arg2, xorshifted @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			let r0 @ abi.ret0

			old = mem64[state_ptr]
			movi @t0, 6364136223846793005
			t0 *= old
			t1 = inc
			t1 |= 1
			t0 += t1
			mem64[state_ptr] = t0

			xorshifted = old
			xorshifted >>= 18
			xorshifted ~= old
			xorshifted >>= 27
			xorshifted <<= 32
			xorshifted >>= 32

			// Reuse old for rot (0..31)
			old >>= 59

			// 5-stage 32-bit barrel rotate-right by rot (0..31)
			t0 = old
			t0 &= 1
			if t0 ~= 0 then
				t0 = xorshifted
				t0:32 >>= 1
				t1 = xorshifted
				t1:32 <<= 31
				xorshifted:32 = t0:32
				xorshifted:32 |= t1:32
			end
			t0 = old
			t0 &= 2
			if t0 ~= 0 then
				t0 = xorshifted
				t0:32 >>= 2
				t1 = xorshifted
				t1:32 <<= 30
				xorshifted:32 = t0:32
				xorshifted:32 |= t1:32
			end
			t0 = old
			t0 &= 4
			if t0 ~= 0 then
				t0 = xorshifted
				t0:32 >>= 4
				t1 = xorshifted
				t1:32 <<= 28
				xorshifted:32 = t0:32
				xorshifted:32 |= t1:32
			end
			t0 = old
			t0 &= 8
			if t0 ~= 0 then
				t0 = xorshifted
				t0:32 >>= 8
				t1 = xorshifted
				t1:32 <<= 24
				xorshifted:32 = t0:32
				xorshifted:32 |= t1:32
			end
			t0 = old
			t0 &= 16
			if t0 ~= 0 then
				t0 = xorshifted
				t0:32 >>= 16
				t1 = xorshifted
				t1:32 <<= 16
				xorshifted:32 = t0:32
				xorshifted:32 |= t1:32
			end

			r0 = xorshifted
			ret
		end

	// u32_to_unit_f64 — convert uniform u32 into exact IEEE-754 f64 bit pattern in [0.0, 1.0)
	//   Pure integer bit-manipulation (zero FPU instructions): computes double(u) / 2^32.
	align 16
	u32_to_unit_f64:
		do
			let u @ abi.arg0, exp @ abi.arg1
			let t0 @ abi.t0
			let r0 @ abi.ret0

			u <<= 32
			u >>= 32
			if u == 0 then
				r0 = 0
				ret
			end

			// Binary-search normalize leading 1 bit to bit 31: exp = 1023 - (lz + 1)
			exp = 1022
			t0 = u
			t0 >>= 16
			if t0 == 0 then
				u <<= 16
				exp -= 16
			end
			t0 = u
			t0 >>= 24
			if t0 == 0 then
				u <<= 8
				exp -= 8
			end
			t0 = u
			t0 >>= 28
			if t0 == 0 then
				u <<= 4
				exp -= 4
			end
			t0 = u
			t0 >>= 30
			if t0 == 0 then
				u <<= 2
				exp -= 2
			end
			t0 = u
			t0 >>= 31
			if t0 == 0 then
				u <<= 1
				exp -= 1
			end

			// Drop implicit leading 1 (bit 31) and place remaining 31 bits in mantissa bits 51..21
			u <<= 33
			u >>= 12
			exp <<= 52
			exp |= u
			r0 = exp
			ret
		end

	// pcg32_next_f64 — advance PCG32 state and return uniform IEEE-754 f64 bit pattern in [0.0, 1.0)
	align 16
	pcg32_next_f64:
		do
			let a0 @ abi.arg0
			let r0 @ abi.ret0

			frame save abi.lr, align 16
				invoke pcg32
				a0 := r0
				invoke u32_to_unit_f64
			end
			ret
		end
end
end
