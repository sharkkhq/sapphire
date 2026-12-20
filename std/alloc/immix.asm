// std/alloc/immix.asm — Layer 1: Freestanding 32 KiB Aligned-Block Immix Mark-Region Allocator
// Dependencies: none (genuinely freestanding, zero OS, zero syscalls, zero hidden allocation)
// Portable across all 6 canonical ABIs (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

BLOCK_BYTES     = 32768
BLOCK_MASK      = 32767
LINE_BYTES      = 128
LINE_SHIFT      = 7
LINES_PER_BLOCK = 256
HEADER_BYTES    = 128
RECYC_LIMIT     = 192

enum BlockState
	FREE  = 0
	RECYC = 1
	USED  = 2
	FULL  = 3
end

struct ImmixBlock, layout=c
	all_next:   ptr    // +0:  permanent link in ImmixHeap.all_head
	list_next:  ptr    // +8:  worklist link (free_head / recyc_head / used_head)
	mark_lines: u64[4] // +16: 256-bit line bitmap (128 B lines; line 0 holds this header)
	mark_count: u16    // +48: count of marked lines (0..255)
	scan_line:  u16    // +50: next line cursor (1..256)
	state:      u32    // +52: 0=free, 1=recyc, 2=used/active, 3=full
	_pad:       u64    // +56: pad to exact 64 bytes
end
assert ImmixBlock.SIZE == 64
assert ImmixBlock.ALIGN == 8
assert ImmixBlock.all_next == 0
assert ImmixBlock.list_next == 8
assert ImmixBlock.mark_lines == 16
assert ImmixBlock.mark_count == 48
assert ImmixBlock.scan_line == 50
assert ImmixBlock.state == 52
assert ImmixBlock._pad == 56

struct ImmixHeap, layout=c
	bump:         u64 // +0:  current bump pointer
	limit:        u64 // +8:  end of current free span
	cur:          ptr // +16: active ImmixBlock
	free_head:    ptr // +24: LIFO list of empty blocks (mark_count == 0)
	recyc_head:   ptr // +32: list of recyclable blocks (1 <= mark_count < RECYC_LIMIT)
	used_head:    ptr // +40: blocks consumed since last sweep
	all_head:     ptr // +48: permanent list of all blocks across all chunks
	used_blocks:  u32 // +56: count of blocks in used_head
	total_blocks: u32 // +60: total blocks added via add_chunk
end
assert ImmixHeap.SIZE == 64
assert ImmixHeap.ALIGN == 8
assert ImmixHeap.bump == 0
assert ImmixHeap.limit == 8
assert ImmixHeap.cur == 16
assert ImmixHeap.free_head == 24
assert ImmixHeap.recyc_head == 32
assert ImmixHeap.used_head == 40
assert ImmixHeap.all_head == 48
assert ImmixHeap.used_blocks == 56
assert ImmixHeap.total_blocks == 60

// ============================================================================
// Contracts (Unified Portable 6-ABI)
// ============================================================================

// hydro: function init(heap: *ImmixHeap)
contract init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function add_chunk(heap: *ImmixHeap, raw_ptr: *u8, raw_bytes: usize): usize
contract add_chunk
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function bump_alloc(heap: *ImmixHeap, bytes: usize): *u8
contract bump_alloc
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function block_of(obj_ptr: *const u8): *ImmixBlock
contract block_of
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function mark_lines(obj_ptr: *const u8, size: usize)
contract mark_lines
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function block_next_span(heap: *ImmixHeap, blk: *ImmixBlock, min_bytes: usize): bool
contract block_next_span
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function take_block(heap: *ImmixHeap, min_bytes: usize): bool
contract take_block
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 144
	stack_net 0
end

// hydro: function alloc(heap: *ImmixHeap, bytes: usize): *u8
contract alloc
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 208
	stack_net 0
end

// hydro: function classify_used(heap: *ImmixHeap)
contract classify_used
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function reset_all_marks(heap: *ImmixHeap)
contract reset_all_marks
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function rebuild_all(heap: *ImmixHeap)
contract rebuild_all
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Zero-initialize an ImmixHeap.
init:
	do
		let heap @ abi.arg0
		let z @ abi.t0
		if heap == 0 then
			ret
		end
		z = 0
		mem64[heap + ImmixHeap.bump] = z
		mem64[heap + ImmixHeap.limit] = z
		mem64[heap + ImmixHeap.cur] = z
		mem64[heap + ImmixHeap.free_head] = z
		mem64[heap + ImmixHeap.recyc_head] = z
		mem64[heap + ImmixHeap.used_head] = z
		mem64[heap + ImmixHeap.all_head] = z
		mem64[heap + ImmixHeap.used_blocks] = z
		ret
	end

// Carve caller-provided memory [raw_ptr, raw_ptr + raw_bytes) into naturally 32 KiB-aligned
// ImmixBlocks, linking each onto heap.all_head and heap.free_head. Returns block count added.
add_chunk:
	do
		let heap_in @ abi.arg0, raw_ptr @ abi.arg1, raw_bytes @ abi.arg2
		let end_p @ abi.arg3
		let cur_p @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if heap_in == 0 then
			r0 = 0
			ret
		end
		if raw_ptr == 0 then
			r0 = 0
			ret
		end
		movi @t1, BLOCK_BYTES
		if raw_bytes <u t1 then
			r0 = 0
			ret
		end

		// end_p = raw_ptr + raw_bytes (overflow-safe)
		end_p = raw_ptr
		end_p += raw_bytes
		if end_p <u raw_ptr then
			r0 = 0
			ret
		end

		// Align cur_p up to 32 KiB boundary (overflow-safe)
		movi @t1, BLOCK_MASK
		cur_p = raw_ptr
		cur_p += t1
		if cur_p <u raw_ptr then
			r0 = 0
			ret
		end
		t1 = ~t1
		cur_p &= t1

		frame save abi.s0, abi.s1, align 16
			let heap @ abi.s0, added @ abi.s1
			heap  := heap_in
			added = 0

			while cur_p <u end_p do
				t1 = end_p
				t1 -= cur_p
				movi @raw_bytes, BLOCK_BYTES
				if t1 <u raw_bytes then
					break
				end

				// Initialize ImmixBlock header at cur_p
				t1 = 0
				mem64[cur_p + ImmixBlock.mark_lines] = t1
				mem64[cur_p + ImmixBlock.mark_lines + 8] = t1
				mem64[cur_p + ImmixBlock.mark_lines + 16] = t1
				mem64[cur_p + ImmixBlock.mark_lines + 24] = t1
				mem16[cur_p + ImmixBlock.mark_count] = t1
				mem32[cur_p + ImmixBlock.state] = t1:32
				mem64[cur_p + ImmixBlock._pad] = t1
				t1 = 1
				mem16[cur_p + ImmixBlock.scan_line] = t1

				// Link onto heap.all_head
				t1 = mem64[heap + ImmixHeap.all_head]
				mem64[cur_p + ImmixBlock.all_next] = t1
				mem64[heap + ImmixHeap.all_head] = cur_p

				// Link onto heap.free_head
				t1 = mem64[heap + ImmixHeap.free_head]
				mem64[cur_p + ImmixBlock.list_next] = t1
				mem64[heap + ImmixHeap.free_head] = cur_p

				added += 1
				cur_p += raw_bytes
			end

			t1 = mem32[heap + ImmixHeap.total_blocks]
			t1 += added
			mem32[heap + ImmixHeap.total_blocks] = t1:32
			r0 := added
		end
		ret
	end

// 0-stack fast 16-byte-aligned bump allocator; returns 0 if current span exhausted.
bump_alloc:
	do
		let heap @ abi.arg0, bytes @ abi.arg1
		let cur @ abi.t0, lim @ abi.t1
		let r0 @ abi.ret0

		if heap == 0 then
			r0 = 0
			ret
		end

		// aligned = max((bytes + 15) & ~15, 16), overflow-safe
		cur = bytes
		bytes += 15
		if bytes <u cur then
			r0 = 0
			ret
		end
		bytes &= -16
		if bytes <u 16 then
			bytes = 16
		end

		cur = mem64[heap + ImmixHeap.bump]
		if cur == 0 then
			r0 = 0
			ret
		end
		lim = mem64[heap + ImmixHeap.limit]

		bytes += cur
		if bytes <u cur then
			r0 = 0
			ret
		end
		if bytes >u lim then
			r0 = 0
			ret
		end

		mem64[heap + ImmixHeap.bump] = bytes
		r0 := cur
		ret
	end

// O(1) block header lookup: (obj_ptr & ~32767).
block_of:
	do
		let obj_ptr @ abi.arg0
		let mask @ abi.t0
		let r0 @ abi.ret0

		movi @mask, BLOCK_MASK
		mask = ~mask
		r0 := obj_ptr
		r0 &= mask
		ret
	end

// Mark all 128 B lines [l0..l1] spanned by [obj_ptr, obj_ptr + size) in block_of(obj_ptr).
mark_lines:
	do
		let obj_in @ abi.arg0, sz_in @ abi.arg1
		let blk @ abi.s0, l @ abi.s1, l1 @ abi.s2
		let bit @ abi.arg1, woff @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if obj_in == 0 then
			ret
		end
		if sz_in == 0 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			// blk = obj_in & ~BLOCK_MASK; off0 = obj_in & BLOCK_MASK
			movi @t0, BLOCK_MASK
			t1 = obj_in
			t1 &= t0
			t0 = ~t0
			blk = obj_in
			blk &= t0

			// l0 = off0 >> LINE_SHIFT
			l = t1
			l >>= LINE_SHIFT

			// l1 = min((off0 + size - 1) >> LINE_SHIFT, 255), overflow-safe
			movi @t0, BLOCK_BYTES
			if sz_in >=u t0 then
				l1 = 255
			else
				l1 = t1
				l1 += sz_in
				l1 -= 1
				l1 >>= LINE_SHIFT
				if l1 >u 255 then
					l1 = 255
				end
			end

			while l <=u l1 do
				// woff = ImmixBlock.mark_lines + (l >> 6) * 8
				woff = l
				woff >>= 6
				woff <<= 3
				woff += ImmixBlock.mark_lines

				// bit = 1 << (l & 63)
				t0 = l
				t0 &= 63
				bit = 1
				if_arch aarch64
					lsl @bit, @bit, @t0
				elseif_arch x86_64
					mov rcx, @t0
					shl @bit, cl
				end

				t1 = mem64[blk + woff]
				t0 = t1
				t0 &= bit
				if t0 == 0 then
					t1 |= bit
					mem64[blk + woff] = t1
					t0 = mem16[blk + ImmixBlock.mark_count]
					t0 += 1
					mem16[blk + ImmixBlock.mark_count] = t0
				end
				l += 1
			end
		end
		ret
	end

// Scan blk.mark_lines from blk.scan_line for the next free span >= min_bytes.
// Updates heap.bump, heap.limit, and blk.scan_line. Returns true (1) if found, false (0) otherwise.
block_next_span:
	do
		let heap_in @ abi.arg0, blk_in @ abi.arg1, min_in @ abi.arg2
		let heap @ abi.s0, blk @ abi.s1, min_b @ abi.s2, l @ abi.s3, start_l @ abi.s4
		let bo @ abi.arg1, w @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if heap_in == 0 then
			r0 = 0
			ret
		end
		if blk_in == 0 then
			r0 = 0
			ret
		end
		movi @t0, BLOCK_BYTES - HEADER_BYTES
		if min_in >u t0 then
			r0 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			heap  := heap_in
			blk   := blk_in
			min_b := min_in

			l = mem16[blk + ImmixBlock.scan_line]
			if l <u 1 then
				l = 1
			end

			while l <u LINES_PER_BLOCK do
				// Phase 1: skip occupied (marked) lines
				while l <u LINES_PER_BLOCK do
					t0 = l
					t0 >>= 6
					t0 <<= 3
					t0 += ImmixBlock.mark_lines
					w = mem64[blk + t0]
					bo = l
					bo &= 63
					if bo == 0 then
						t1 = -1
						if w == t1 then
							l += 64
							continue
						end
					end
					t1 = w
					if_arch aarch64
						lsr @t1, @t1, @bo
					elseif_arch x86_64
						mov rcx, @bo
						shr @t1, cl
					end
					t0 = t1
					t0 &= 1
					if t0 == 0 then
						break
					end
					if bo <=u 56 then
						t0 = t1
						t0 &= 0xFF
						if t0 == 0xFF then
							l += 8
							continue
						end
					end
					l += 1
				end

				if l >=u LINES_PER_BLOCK then
					t0 = LINES_PER_BLOCK
					mem16[blk + ImmixBlock.scan_line] = t0
					r0 = 0
					goto .done
				end

				// Phase 2: measure contiguous free (unmarked) lines
				start_l := l
				while l <u LINES_PER_BLOCK do
					t0 = l
					t0 >>= 6
					t0 <<= 3
					t0 += ImmixBlock.mark_lines
					w = mem64[blk + t0]
					bo = l
					bo &= 63
					if bo == 0 then
						if w == 0 then
							l += 64
							continue
						end
					end
					t1 = w
					if_arch aarch64
						lsr @t1, @t1, @bo
					elseif_arch x86_64
						mov rcx, @bo
						shr @t1, cl
					end
					t0 = t1
					t0 &= 1
					if t0 ~= 0 then
						break
					end
					if bo <=u 56 then
						t0 = t1
						t0 &= 0xFF
						if t0 == 0 then
							l += 8
							continue
						end
					end
					l += 1
				end

				// span_bytes = (l - start_l) << LINE_SHIFT
				t0 = l
				t0 -= start_l
				t0 <<= LINE_SHIFT
				if t0 >=u min_b then
					t0 = start_l
					t0 <<= LINE_SHIFT
					t0 += blk
					t1 = l
					t1 <<= LINE_SHIFT
					t1 += blk
					mem64[heap + ImmixHeap.bump] = t0
					mem64[heap + ImmixHeap.limit] = t1
					mem16[blk + ImmixBlock.scan_line] = l
					r0 = 1
					goto .done
				end
			end

			t0 = LINES_PER_BLOCK
			mem16[blk + ImmixBlock.scan_line] = t0
			r0 = 0
			.done:
		end
		ret
	end

// Acquire a block with a free span >= min_bytes from free_head (O(1)) or recyc_head.
take_block:
	do
		let heap_in @ abi.arg0, min_in @ abi.arg1
		let heap @ abi.s0, min_b @ abi.s1, blk @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if heap_in == 0 then
			r0 = 0
			ret
		end
		movi @t0, BLOCK_BYTES - HEADER_BYTES
		if min_in >u t0 then
			r0 = 0
			ret
		end

		// Fast path: pop empty block from free_head
		t0 = mem64[heap_in + ImmixHeap.free_head]
		if t0 ~= 0 then
			t1 = mem64[t0 + ImmixBlock.list_next]
			mem64[heap_in + ImmixHeap.free_head] = t1
			t1 = 0
			mem64[t0 + ImmixBlock.list_next] = t1
			t1 = BlockState.USED
			mem32[t0 + ImmixBlock.state] = t1:32
			t1 = LINES_PER_BLOCK
			mem16[t0 + ImmixBlock.scan_line] = t1
			mem64[heap_in + ImmixHeap.cur] = t0
			t1 = t0
			t1 += HEADER_BYTES
			mem64[heap_in + ImmixHeap.bump] = t1
			movi @t1, BLOCK_BYTES
			t1 += t0
			mem64[heap_in + ImmixHeap.limit] = t1
			r0 = 1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			heap  := heap_in
			min_b := min_in

			blk = mem64[heap + ImmixHeap.recyc_head]
			while blk ~= 0 do
				t0 = mem64[blk + ImmixBlock.list_next]
				mem64[heap + ImmixHeap.recyc_head] = t0
				t0 = 0
				mem64[blk + ImmixBlock.list_next] = t0
				t0 = BlockState.USED
				mem32[blk + ImmixBlock.state] = t0:32

				a0 := heap
				a1 := blk
				a2 := min_b
				invoke block_next_span
				if r0 ~= 0 then
					mem64[heap + ImmixHeap.cur] = blk
					r0 = 1
					goto .done
				end

				// Exhausted recyclable block -> retire to used_head
				t0 = mem64[heap + ImmixHeap.used_head]
				mem64[blk + ImmixBlock.list_next] = t0
				mem64[heap + ImmixHeap.used_head] = blk
				t0 = mem32[heap + ImmixHeap.used_blocks]
				t0 += 1
				mem32[heap + ImmixHeap.used_blocks] = t0:32
				blk = mem64[heap + ImmixHeap.recyc_head]
			end

			t0 = 0
			mem64[heap + ImmixHeap.cur] = t0
			mem64[heap + ImmixHeap.bump] = t0
			mem64[heap + ImmixHeap.limit] = t0
			r0 = 0
			.done:
		end
		ret
	end

// Allocate bytes (16-byte aligned) from heap, advancing spans/blocks as needed.
// Returns 0 when heap needs GC or a new chunk (or if bytes > 32640).
alloc:
	do
		let heap_in @ abi.arg0, bytes_in @ abi.arg1
		let heap @ abi.s0, aligned @ abi.s1, cur_blk @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if heap_in == 0 then
			r0 = 0
			ret
		end

		// Compute 16-byte aligned size (min 16), overflow-safe & <= 32640
		t0 = bytes_in
		t0 += 15
		if t0 <u bytes_in then
			r0 = 0
			ret
		end
		t0 &= -16
		if t0 <u 16 then
			t0 = 16
		end
		movi @t1, BLOCK_BYTES - HEADER_BYTES
		if t0 >u t1 then
			r0 = 0
			ret
		end

		// Fast path: inline bump check without frame setup
		t1 = mem64[heap_in + ImmixHeap.bump]
		if t1 ~= 0 then
			a2 = t1
			a2 += t0
			if a2 >=u t1 then
				a1 = mem64[heap_in + ImmixHeap.limit]
				if a2 <=u a1 then
					mem64[heap_in + ImmixHeap.bump] = a2
					r0 := t1
					ret
				end
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			heap    := heap_in
			aligned := t0

			// Try next span in active block
			cur_blk = mem64[heap + ImmixHeap.cur]
			if cur_blk ~= 0 then
				a0 := heap
				a1 := cur_blk
				a2 := aligned
				invoke block_next_span
				if r0 ~= 0 then
					a0 := heap
					a1 := aligned
					invoke bump_alloc
					goto .done
				end

				// Retire exhausted active block to used_head
				t0 = mem64[heap + ImmixHeap.used_head]
				mem64[cur_blk + ImmixBlock.list_next] = t0
				mem64[heap + ImmixHeap.used_head] = cur_blk
				t0 = mem32[heap + ImmixHeap.used_blocks]
				t0 += 1
				mem32[heap + ImmixHeap.used_blocks] = t0:32
				t0 = 0
				mem64[heap + ImmixHeap.cur] = t0
				mem64[heap + ImmixHeap.bump] = t0
				mem64[heap + ImmixHeap.limit] = t0
			end

			// Acquire a free or recyclable block
			a0 := heap
			a1 := aligned
			invoke take_block
			if r0 ~= 0 then
				a0 := heap
				a1 := aligned
				invoke bump_alloc
				goto .done
			end

			r0 = 0
			.done:
		end
		ret
	end

// Minor-GC sweep: classify cur U used_head into free_head (LIFO), recyc_head, or full.
classify_used:
	do
		let heap @ abi.arg0
		let ub @ abi.arg1, ubn @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if heap == 0 then
			ret
		end

		// Retire active block onto used_head
		t0 = mem64[heap + ImmixHeap.cur]
		if t0 ~= 0 then
			t1 = mem64[heap + ImmixHeap.used_head]
			mem64[t0 + ImmixBlock.list_next] = t1
			mem64[heap + ImmixHeap.used_head] = t0
			t1 = 0
			mem64[heap + ImmixHeap.cur] = t1
		end

		t0 = 0
		mem64[heap + ImmixHeap.bump] = t0
		mem64[heap + ImmixHeap.limit] = t0
		ub = mem64[heap + ImmixHeap.used_head]
		mem64[heap + ImmixHeap.used_head] = t0
		mem32[heap + ImmixHeap.used_blocks] = t0:32

		while ub ~= 0 do
			ubn = mem64[ub + ImmixBlock.list_next]
			t0 = mem16[ub + ImmixBlock.mark_count]
			if t0 == 0 then
				t1 = 1
				mem16[ub + ImmixBlock.scan_line] = t1
				t1 = BlockState.FREE
				mem32[ub + ImmixBlock.state] = t1:32
				t1 = mem64[heap + ImmixHeap.free_head]
				mem64[ub + ImmixBlock.list_next] = t1
				mem64[heap + ImmixHeap.free_head] = ub
			elseif t0 <u RECYC_LIMIT then
				t1 = 1
				mem16[ub + ImmixBlock.scan_line] = t1
				t1 = BlockState.RECYC
				mem32[ub + ImmixBlock.state] = t1:32
				t1 = mem64[heap + ImmixHeap.recyc_head]
				mem64[ub + ImmixBlock.list_next] = t1
				mem64[heap + ImmixHeap.recyc_head] = ub
			else
				t1 = BlockState.FULL
				mem32[ub + ImmixBlock.state] = t1:32
				t1 = 0
				mem64[ub + ImmixBlock.list_next] = t1
			end
			ub := ubn
		end
		ret
	end

// Major-GC pre-mark: clear mark_lines/mark_count on all_head and reset all worklists.
reset_all_marks:
	do
		let heap @ abi.arg0
		let ib @ abi.arg1
		let z @ abi.t0, one @ abi.t1

		if heap == 0 then
			ret
		end

		z = 0
		mem64[heap + ImmixHeap.bump] = z
		mem64[heap + ImmixHeap.limit] = z
		mem64[heap + ImmixHeap.cur] = z
		mem64[heap + ImmixHeap.free_head] = z
		mem64[heap + ImmixHeap.recyc_head] = z
		mem64[heap + ImmixHeap.used_head] = z
		mem32[heap + ImmixHeap.used_blocks] = z:32

		one = 1
		ib = mem64[heap + ImmixHeap.all_head]
		while ib ~= 0 do
			mem64[ib + ImmixBlock.mark_lines] = z
			mem64[ib + ImmixBlock.mark_lines + 8] = z
			mem64[ib + ImmixBlock.mark_lines + 16] = z
			mem64[ib + ImmixBlock.mark_lines + 24] = z
			mem16[ib + ImmixBlock.mark_count] = z
			mem16[ib + ImmixBlock.scan_line] = one
			mem32[ib + ImmixBlock.state] = z:32
			mem64[ib + ImmixBlock.list_next] = z
			ib = mem64[ib + ImmixBlock.all_next]
		end
		ret
	end

// Major-GC post-mark: rebuild free_head, recyc_head, and full blocks from all_head.
rebuild_all:
	do
		let heap @ abi.arg0
		let ib @ abi.arg1, next_ib @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if heap == 0 then
			ret
		end

		t0 = 0
		mem64[heap + ImmixHeap.bump] = t0
		mem64[heap + ImmixHeap.limit] = t0
		mem64[heap + ImmixHeap.cur] = t0
		mem64[heap + ImmixHeap.free_head] = t0
		mem64[heap + ImmixHeap.recyc_head] = t0
		mem64[heap + ImmixHeap.used_head] = t0
		mem32[heap + ImmixHeap.used_blocks] = t0:32

		ib = mem64[heap + ImmixHeap.all_head]
		while ib ~= 0 do
			next_ib = mem64[ib + ImmixBlock.all_next]
			t0 = mem16[ib + ImmixBlock.mark_count]
			if t0 == 0 then
				t1 = 1
				mem16[ib + ImmixBlock.scan_line] = t1
				t1 = BlockState.FREE
				mem32[ib + ImmixBlock.state] = t1:32
				t1 = mem64[heap + ImmixHeap.free_head]
				mem64[ib + ImmixBlock.list_next] = t1
				mem64[heap + ImmixHeap.free_head] = ib
			elseif t0 <u RECYC_LIMIT then
				t1 = 1
				mem16[ib + ImmixBlock.scan_line] = t1
				t1 = BlockState.RECYC
				mem32[ib + ImmixBlock.state] = t1:32
				t1 = mem64[heap + ImmixHeap.recyc_head]
				mem64[ib + ImmixBlock.list_next] = t1
				mem64[heap + ImmixHeap.recyc_head] = ib
			else
				t1 = BlockState.FULL
				mem32[ib + ImmixBlock.state] = t1:32
				t1 = 0
				mem64[ib + ImmixBlock.list_next] = t1
			end
			ib := next_ib
		end
		ret
	end

end
