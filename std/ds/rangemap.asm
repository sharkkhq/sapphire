// std/ds/rangemap.asm — Layer 1: Freestanding Priority-Ordered Interval Flattener & Range Map
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import, zero global state)
// Portable across all 6 canonical ABIs (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64).
// Pin-safe (never touches abi.s5 / r15 / x28 / x18), <= 4 GP args, // hydro: annotated.
// Regions: text
//
// Design:
//   - Accepts caller-owned half-open intervals [start, start + size) with signed priority,
//     caller tag, opaque payload, and base offset within payload.
//   - Higher signed priority occludes lower priority; equal priority breaks ties deterministically
//     in favor of higher input index (later insertion wins).
//   - Handles intervals reaching the top of 64-bit address space (hi == 0xFFFFFFFFFFFFFFFF) without
//     unsigned wraparound; rejects inputs where start + size wraps past 2^64.
//   - Coalesces adjacent output ranges when payload, priority, tag, and contiguous offset match.
//   - Provides O(log N) binary search `lookup` and lower-bound `lookup_next` over flattened ranges.

module_version 1, 0, 0

// ============================================================================
// Layer 0: Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

struct RangeInput, layout=c
	start:    u64 // +0   interval start address
	size:     u64 // +8   byte length (0 = ignored; start + size must not wrap past 2^64)
	payload:  u64 // +16  opaque caller payload (e.g. region pointer or ID)
	offset:   u64 // +24  base offset within payload (incremented by clip amount on left-clip)
	priority: i32 // +32  signed priority (higher occludes lower; equal -> higher input index wins)
	tag:      u32 // +36  caller tag (must match to coalesce)
end
assert RangeInput.SIZE == 40
assert RangeInput.ALIGN == 8
assert RangeInput.start == 0
assert RangeInput.size == 8
assert RangeInput.payload == 16
assert RangeInput.offset == 24
assert RangeInput.priority == 32
assert RangeInput.tag == 36

struct FlatRange, layout=c
	start:    u64 // +0   flattened interval start address
	size:     u64 // +8   flattened byte length (always > 0)
	payload:  u64 // +16  winning caller payload
	offset:   u64 // +24  adjusted offset within payload
	priority: i32 // +32  winning signed priority
	tag:      u32 // +36  winning caller tag
end
assert FlatRange.SIZE == 40
assert FlatRange.ALIGN == 8
assert FlatRange.start == 0
assert FlatRange.size == 8
assert FlatRange.payload == 16
assert FlatRange.offset == 24
assert FlatRange.priority == 32
assert FlatRange.tag == 36

struct FlattenDesc, layout=c
	inputs:      u64 // +0   *const RangeInput
	input_count: u64 // +8   number of entries in inputs
	out:         u64 // +16  *FlatRange output buffer
	out_cap:     u64 // +24  capacity of out in FlatRange elements
	scratch:     u64 // +32  *u64 scratch buffer for boundary sort
	scratch_cap: u64 // +40  capacity of scratch in u64 elements (must be >= 2 * input_count)
end
assert FlattenDesc.SIZE == 48
assert FlattenDesc.ALIGN == 8
assert FlattenDesc.inputs == 0
assert FlattenDesc.input_count == 8
assert FlattenDesc.out == 16
assert FlattenDesc.out_cap == 24
assert FlattenDesc.scratch == 32
assert FlattenDesc.scratch_cap == 40

// ============================================================================
// Routine Contracts (Unified Portable 6-ABI)
// ============================================================================

// hydro: function flatten(desc: *const FlattenDesc): (usize, bool)
contract flatten
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function lookup(ranges: *const FlatRange, count: usize, addr: u64): i64
contract lookup
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function lookup_next(ranges: *const FlatRange, count: usize, addr: u64): i64
contract lookup_next
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function contains(ranges: *const FlatRange, count: usize, addr: u64): bool
contract contains
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// ---- Internal Helpers ----

contract _sort_u64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _emit_segment
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Implementation (Layer 1 Freestanding)
// ============================================================================

region text, align=16

// _sort_u64(arr: arg0, len: arg1) — in-place O(N log N) heapsort ascending on u64
align 4
_sort_u64:
	do
		let arr @ abi.arg0, n @ abi.arg1
		let root @ abi.arg2, child @ abi.arg3
		let end_idx @ abi.s0, cur @ abi.s1
		let lhs @ abi.s2, rhs @ abi.s3
		let tmp @ abi.t0, ptr_p @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if n <=u 1 then
				goto .done
			end

			// Phase 1: build max-heap
			cur = n
			cur >>= 1
			while cur >u 0 do
				cur -= 1
				root = cur
				repeat
					child = root
					child <<= 1
					child += 1
					if child >=u n then
						break
					end
					tmp = child
					tmp += 1
					if tmp <u n then
						ptr_p = child
						ptr_p <<= 3
						ptr_p += arr
						lhs = mem64[ptr_p]
						rhs = mem64[ptr_p + 8]
						if rhs >u lhs then
							child = tmp
						end
					end
					ptr_p = root
					ptr_p <<= 3
					ptr_p += arr
					lhs = mem64[ptr_p]
					tmp = child
					tmp <<= 3
					tmp += arr
					rhs = mem64[tmp]
					if lhs >=u rhs then
						break
					end
					mem64[ptr_p] = rhs
					mem64[tmp] = lhs
					root = child
				until root == n
			end

			// Phase 2: extract max to end_idx
			end_idx = n
			end_idx -= 1
			while end_idx >u 0 do
				ptr_p = end_idx
				ptr_p <<= 3
				ptr_p += arr
				lhs = mem64[arr]
				rhs = mem64[ptr_p]
				mem64[arr] = rhs
				mem64[ptr_p] = lhs

				root = 0
				repeat
					child = root
					child <<= 1
					child += 1
					if child >=u end_idx then
						break
					end
					tmp = child
					tmp += 1
					if tmp <u end_idx then
						ptr_p = child
						ptr_p <<= 3
						ptr_p += arr
						lhs = mem64[ptr_p]
						rhs = mem64[ptr_p + 8]
						if rhs >u lhs then
							child = tmp
						end
					end
					ptr_p = root
					ptr_p <<= 3
					ptr_p += arr
					lhs = mem64[ptr_p]
					tmp = child
					tmp <<= 3
					tmp += arr
					rhs = mem64[tmp]
					if lhs >=u rhs then
						break
					end
					mem64[ptr_p] = rhs
					mem64[tmp] = lhs
					root = child
				until root == end_idx
				end_idx -= 1
			end

			.done:
		end
	end
	ret

// _emit_segment(desc: arg0, out_len: arg1, seg_start: arg2, seg_size: arg3) -> (new_out_len: ret0, ok: ret1)
// Evaluates highest-priority active RangeInput covering seg_start and emits/coalesces into desc.out.
align 4
_emit_segment:
	do
		let desc_p @ abi.arg0, olen @ abi.arg1, seg_s @ abi.arg2, seg_sz @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let in_ptr @ abi.s0, in_cnt @ abi.s1, in_idx @ abi.s2
		let found @ abi.s3, cur_ptr @ abi.s4
		let val0 @ abi.t0, val1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(loc_desc: u64, loc_out_len: u64, loc_start: u64, loc_size: u64, loc_best_ptr: u64, loc_best_prio: u64), align 16
			mem64[stack + frame.loc_desc] = desc_p
			mem64[stack + frame.loc_out_len] = olen
			mem64[stack + frame.loc_start] = seg_s
			mem64[stack + frame.loc_size] = seg_sz
			val0 = 0
			mem64[stack + frame.loc_best_ptr] = val0
			mem64[stack + frame.loc_best_prio] = val0

			if seg_sz == 0 then
				r0 = 0
				r1 = 0
				goto .ret_out
			end

			in_ptr = mem64[desc_p + FlattenDesc.inputs]
			in_cnt = mem64[desc_p + FlattenDesc.input_count]
			in_idx = 0
			found = 0
			cur_ptr = in_ptr

			while in_idx <u in_cnt do
				val1 = mem64[cur_ptr + RangeInput.size]
				if val1 ~= 0 then
					val0 = mem64[cur_ptr + RangeInput.start]
					// Active iff seg_s >= val0 && (seg_s - val0) < val1
					if seg_s >=u val0 then
						val1 = val0
						val0 = seg_s
						val0 -= val1
						val1 = mem64[cur_ptr + RangeInput.size]
						if val0 <u val1 then
							// Load signed 32-bit priority sign-extended to 64-bit
							val0 = mem32[cur_ptr + RangeInput.priority]
							val0 = sext32(val0)
							if found == 0 then
								found = 1
								mem64[stack + frame.loc_best_ptr] = cur_ptr
								mem64[stack + frame.loc_best_prio] = val0
							else
								val1 = mem64[stack + frame.loc_best_prio]
								// Higher priority wins; equal priority -> later index wins
								if val0 >=s val1 then
									mem64[stack + frame.loc_best_ptr] = cur_ptr
									mem64[stack + frame.loc_best_prio] = val0
								end
							end
						end
					end
				end
				cur_ptr += RangeInput.SIZE
				in_idx += 1
			end

			if found == 0 then
				r0 = mem64[stack + frame.loc_out_len]
				r1 = 1
				goto .ret_out
			end

			// Compute adjusted offset = best.offset + (seg_start - best.start)
			cur_ptr = mem64[stack + frame.loc_best_ptr]
			val0 = mem64[stack + frame.loc_start]
			val1 = mem64[cur_ptr + RangeInput.start]
			val0 -= val1
			in_idx = mem64[cur_ptr + RangeInput.offset]
			in_idx += val0

			desc_p = mem64[stack + frame.loc_desc]
			olen = mem64[stack + frame.loc_out_len]
			seg_s = mem64[stack + frame.loc_start]
			seg_sz = mem64[stack + frame.loc_size]
			in_ptr = mem64[desc_p + FlattenDesc.out]

			// Attempt coalescing with previous FlatRange when olen > 0
			if olen >u 0 then
				if in_ptr == 0 then
					r0 = 0
					r1 = 0
					goto .ret_out
				end
				// prev_ptr = in_ptr + (olen - 1) * 40
				in_cnt = olen
				in_cnt -= 1
				val0 = in_cnt
				val0 <<= 2
				in_cnt += val0
				in_cnt <<= 3
				in_cnt += in_ptr

				// Check payload match
				val0 = mem64[in_cnt + FlatRange.payload]
				val1 = mem64[cur_ptr + RangeInput.payload]
				if val0 ~= val1 then
					goto .append_new
				end

				// Check priority match (separate 32-bit field access)
				val0 = mem32[in_cnt + FlatRange.priority]
				val1 = mem32[cur_ptr + RangeInput.priority]
				if val0 ~= val1 then
					goto .append_new
				end

				// Check tag match (separate 32-bit field access)
				val0 = mem32[in_cnt + FlatRange.tag]
				val1 = mem32[cur_ptr + RangeInput.tag]
				if val0 ~= val1 then
					goto .append_new
				end

				// Check contiguous address: seg_start >= prev.start && seg_start - prev.start == prev.size
				val1 = mem64[in_cnt + FlatRange.start]
				if seg_s <u val1 then
					goto .append_new
				end
				val0 = seg_s
				val0 -= val1
				val1 = mem64[in_cnt + FlatRange.size]
				if val0 ~= val1 then
					goto .append_new
				end

				// Check contiguous offset without wrap: win_off >= prev.offset && win_off - prev.offset == prev.size
				seg_s = mem64[in_cnt + FlatRange.offset]
				if in_idx <u seg_s then
					seg_s = mem64[stack + frame.loc_start]
					goto .append_new
				end
				val0 = in_idx
				val0 -= seg_s
				seg_s = mem64[stack + frame.loc_start]
				if val0 ~= val1 then
					goto .append_new
				end

				// Guard u64 overflow of prev.size + seg_size: seg_size <= ~prev.size
				val0 = val1
				val0 = ~val0
				if seg_sz >u val0 then
					goto .append_new
				end

				// Coalesce in place
				val1 += seg_sz
				mem64[in_cnt + FlatRange.size] = val1
				r0 = olen
				r1 = 1
				goto .ret_out
			end

			.append_new:
			if in_ptr == 0 then
				r0 = 0
				r1 = 0
				goto .ret_out
			end
			val0 = mem64[desc_p + FlattenDesc.out_cap]
			if olen >=u val0 then
				r0 = 0
				r1 = 0
				goto .ret_out
			end

			// dst_ptr = in_ptr + olen * 40
			in_cnt = olen
			in_cnt <<= 2
			in_cnt += olen
			in_cnt <<= 3
			in_cnt += in_ptr

			mem64[in_cnt + FlatRange.start] = seg_s
			mem64[in_cnt + FlatRange.size] = seg_sz
			val0 = mem64[cur_ptr + RangeInput.payload]
			mem64[in_cnt + FlatRange.payload] = val0
			mem64[in_cnt + FlatRange.offset] = in_idx
			val0 = mem32[cur_ptr + RangeInput.priority]
			mem32[in_cnt + FlatRange.priority] = val0:32
			val0 = mem32[cur_ptr + RangeInput.tag]
			mem32[in_cnt + FlatRange.tag] = val0:32

			olen += 1
			r0 = olen
			r1 = 1

			.ret_out:
		end
	end
	ret

// flatten(desc: arg0) -> (flat_count: ret0, ok: ret1)
align 4
flatten:
	do
		let desc_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let desc_p @ abi.s0, scratch_p @ abi.s1, idx @ abi.s2
		let limit @ abi.s3, cur_p @ abi.s4
		let val0 @ abi.t0, val1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(loc_has_max: u64, loc_pts_len: u64, loc_out_len: u64), align 16
			desc_p := desc_in
			if desc_p == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end

			limit = mem64[desc_p + FlattenDesc.input_count]
			if limit == 0 then
				r0 = 0
				r1 = 1
				goto .done
			end

			cur_p = mem64[desc_p + FlattenDesc.inputs]
			scratch_p = mem64[desc_p + FlattenDesc.scratch]
			if cur_p == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			if scratch_p == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end

			// Require scratch_cap >= 2 * input_count without u64 overflow
			val0 = mem64[desc_p + FlattenDesc.scratch_cap]
			val1 = val0
			val1 >>= 1
			if limit >u val1 then
				r0 = 0
				r1 = 0
				goto .done
			end

			// Pass 1: validate inputs & collect boundary points into scratch
			idx = 0
			val0 = 0
			mem64[stack + frame.loc_has_max] = val0
			mem64[stack + frame.loc_pts_len] = val0

			while idx <u limit do
				val1 = mem64[cur_p + RangeInput.size]
				if val1 ~= 0 then
					val0 = mem64[cur_p + RangeInput.start]
					// Check start + size wrap past 2^64: (size - 1) <= ~start
					a2 = val1
					a2 -= 1
					a3 = val0
					a3 = ~a3
					if a2 >u a3 then
						r0 = 0
						r1 = 0
						goto .done
					end

					// Check offset + size wrap past 2^64: (size - 1) <= ~offset
					a3 = mem64[cur_p + RangeInput.offset]
					a3 = ~a3
					if a2 >u a3 then
						r0 = 0
						r1 = 0
						goto .done
					end

					// Push start point
					a1 = mem64[stack + frame.loc_pts_len]
					a0 = a1
					a0 <<= 3
					a0 += scratch_p
					mem64[a0] = val0
					a1 += 1

					// Inclusive end = start + (size - 1)
					val0 += a2
					a3 = 0
					a3 = ~a3
					if val0 == a3 then
						a0 = 1
						mem64[stack + frame.loc_has_max] = a0
					else
						val0 += 1
						a0 = a1
						a0 <<= 3
						a0 += scratch_p
						mem64[a0] = val0
						a1 += 1
					end
					mem64[stack + frame.loc_pts_len] = a1
				end
				cur_p += RangeInput.SIZE
				idx += 1
			end

			limit = mem64[stack + frame.loc_pts_len]
			if limit == 0 then
				r0 = 0
				r1 = 1
				goto .done
			end

			// Pass 2: sort & deduplicate boundary points in scratch[0..limit]
			a0 = scratch_p
			a1 = limit
			invoke _sort_u64

			idx = 1
			cur_p = 1
			val0 = mem64[scratch_p]
			while idx <u limit do
				a0 = idx
				a0 <<= 3
				a0 += scratch_p
				val1 = mem64[a0]
				if val1 ~= val0 then
					a1 = cur_p
					a1 <<= 3
					a1 += scratch_p
					mem64[a1] = val1
					cur_p += 1
					val0 = val1
				end
				idx += 1
			end
			// cur_p now holds unique boundary count (>= 1)
			limit = cur_p

			// Pass 3: sweep consecutive pairs [p[k], p[k+1])
			val0 = 0
			mem64[stack + frame.loc_out_len] = val0
			idx = 0
			if limit >u 1 then
				cur_p = limit
				cur_p -= 1
				while idx <u cur_p do
					a0 = idx
					a0 <<= 3
					a0 += scratch_p
					val0 = mem64[a0]
					val1 = mem64[a0 + 8]
					val1 -= val0
					a0 = desc_p
					a1 = mem64[stack + frame.loc_out_len]
					a2 = val0
					a3 = val1
					invoke _emit_segment
					if r1 == 0 then
						r0 = 0
						r1 = 0
						goto .done
					end
					mem64[stack + frame.loc_out_len] = r0
					idx += 1
				end
			end

			// Optional top segment [p[limit - 1], 0xFFFFFFFFFFFFFFFF]
			val0 = mem64[stack + frame.loc_has_max]
			if val0 ~= 0 then
				idx = limit
				idx -= 1
				a0 = idx
				a0 <<= 3
				a0 += scratch_p
				val0 = mem64[a0]
				val1 = val0
				val1 = ~val1
				val1 += 1
				a0 = desc_p
				a1 = mem64[stack + frame.loc_out_len]
				a2 = val0
				a3 = val1
				invoke _emit_segment
				if r1 == 0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				mem64[stack + frame.loc_out_len] = r0
			end

			r0 = mem64[stack + frame.loc_out_len]
			r1 = 1

			.done:
		end
	end
	ret

// lookup(ranges: arg0, count: arg1, addr: arg2) -> index (i64) or -1
align 4
lookup:
	do
		let base @ abi.arg0, hi @ abi.arg1, addr @ abi.arg2
		let r0 @ abi.ret0
		let lo @ abi.arg3, mid @ abi.s0, ptr_r @ abi.s1
		let r_start @ abi.t0, r_size @ abi.t1

		frame save abi.s0, abi.s1, align 16
			if base == 0 then
				r0 = -1
				goto .done
			end
			if hi == 0 then
				r0 = -1
				goto .done
			end

			lo = 0
			while lo <u hi do
				mid = hi
				mid -= lo
				mid >>= 1
				mid += lo

				// ptr_r = base + mid * 40
				ptr_r = mid
				ptr_r <<= 2
				ptr_r += mid
				ptr_r <<= 3
				ptr_r += base

				r_start = mem64[ptr_r + FlatRange.start]
				if addr <u r_start then
					hi = mid
				else
					r_size = mem64[ptr_r + FlatRange.size]
					ptr_r = addr
					ptr_r -= r_start
					if ptr_r <u r_size then
						r0 = mid
						goto .done
					end
					lo = mid
					lo += 1
				end
			end

			r0 = -1

			.done:
		end
	end
	ret

// lookup_next(ranges: arg0, count: arg1, addr: arg2) -> first index with end > addr, or -1
align 4
lookup_next:
	do
		let base @ abi.arg0, hi @ abi.arg1, addr @ abi.arg2
		let r0 @ abi.ret0
		let lo @ abi.arg3, mid @ abi.s0, ptr_r @ abi.s1, count @ abi.s2
		let r_start @ abi.t0, r_size @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, align 16
			if base == 0 then
				r0 = -1
				goto .done
			end
			if hi == 0 then
				r0 = -1
				goto .done
			end

			count = hi
			lo = 0
			while lo <u hi do
				mid = hi
				mid -= lo
				mid >>= 1
				mid += lo

				// ptr_r = base + mid * 40
				ptr_r = mid
				ptr_r <<= 2
				ptr_r += mid
				ptr_r <<= 3
				ptr_r += base

				r_start = mem64[ptr_r + FlatRange.start]
				if addr <u r_start then
					hi = mid
				else
					r_size = mem64[ptr_r + FlatRange.size]
					ptr_r = addr
					ptr_r -= r_start
					if ptr_r <u r_size then
						hi = mid
					else
						lo = mid
						lo += 1
					end
				end
			end

			if lo <u count then
				r0 = lo
			else
				r0 = -1
			end

			.done:
		end
	end
	ret

// contains(ranges: arg0, count: arg1, addr: arg2) -> bool (1 or 0)
align 4
contains:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke lookup
			if r0 >=s 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
	end
	ret
end
