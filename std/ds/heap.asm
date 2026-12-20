// std/ds/heap.asm — Layer 1: Freestanding caller-backed binary min-heaps
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 ABIs (`sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`),
// pin-safe, `--no-simd` compatible.
// Regions:
//   - text:    (key: u64, value: u64) MinHeap (`init`, `len`, `is_empty`, `push`, `peek`, `pop`, `remove_at`)
//   - indexed: (key: u64, id: u32) IndexedHeap with optional `pos_map` for O(log N) `decrease_key`
//              (`indexed_init`, `indexed_push`, `indexed_pop`, `indexed_peek`, `decrease_key`,
//               `indexed_increase_key`, `indexed_remove`, `indexed_heapify`, `indexed_len`, `indexed_clear`)

module_version 1, 0, 0

NONE = 0xFFFFFFFF

struct HeapItem, layout=c
	key:   u64
	value: u64
end
assert HeapItem.SIZE == 16
assert HeapItem.ALIGN == 8
assert HeapItem.key == 0
assert HeapItem.value == 8

struct MinHeap, layout=c
	items: ptr
	cap:   u64
	len:   u64
end
assert MinHeap.SIZE == 24
assert MinHeap.ALIGN == 8
assert MinHeap.items == 0
assert MinHeap.cap == 8
assert MinHeap.len == 16

struct HeapEntry, layout=c
	key:  u64    // +0  priority key (smaller = higher priority)
	id:   u32    // +8  caller item identifier
	_pad: u32    // +12
end
assert HeapEntry.SIZE == 16
assert HeapEntry.ALIGN == 8
assert HeapEntry.key == 0
assert HeapEntry.id == 8

struct IndexedHeap, layout=c
	entries: u64    // +0  *HeapEntry[cap]
	pos_map: u64    // +8  optional *u32[cap] (0 if unused)
	cap:     u32    // +16 max entries (1..0xFFFFFFFE)
	len:     u32    // +20 current entries
	pos_cap: u32    // +24 cap when pos_map != 0, else 0
	_pad:    u32    // +28
end
assert IndexedHeap.SIZE == 32
assert IndexedHeap.ALIGN == 8
assert IndexedHeap.entries == 0
assert IndexedHeap.pos_map == 8
assert IndexedHeap.cap == 16
assert IndexedHeap.len == 20
assert IndexedHeap.pos_cap == 24

// ============================================================================
// Contracts (Unified Portable ABI) — Core MinHeap (`region text`)
// ============================================================================

// hydro: function init(h: *MinHeap, items: *HeapItem, cap: usize)
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function len(h: *const MinHeap): usize
contract len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function is_empty(h: *const MinHeap): bool
contract is_empty
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function push(h: *MinHeap, key: u64, value: u64): bool
contract push
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function peek(h: *const MinHeap, out_item: *HeapItem): bool
contract peek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pop(h: *MinHeap, out_item: *HeapItem): bool
contract pop
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function remove_at(h: *MinHeap, idx: usize, out_item: *HeapItem): bool
contract remove_at
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Contracts (Unified Portable ABI) — IndexedHeap (`region indexed`)
// ============================================================================

// hydro: function indexed_init(h: *IndexedHeap, entries: *HeapEntry, cap: u32, pos_map: *u32): bool
contract indexed_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function indexed_push(h: *IndexedHeap, key: u64, id: u32): bool
contract indexed_push
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function indexed_pop(h: *IndexedHeap, out_key: *u64, out_id: *u32): bool
contract indexed_pop
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

// hydro: function indexed_peek(h: *const IndexedHeap, out_key: *u64, out_id: *u32): bool
contract indexed_peek
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function decrease_key(h: *IndexedHeap, id: u32, new_key: u64): bool
contract decrease_key
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function indexed_len(h: *const IndexedHeap): u32
contract indexed_len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function indexed_clear(h: *IndexedHeap)
contract indexed_clear
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function indexed_remove(h: *IndexedHeap, id: u32): (u64, bool)
contract indexed_remove
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end

// hydro: function indexed_increase_key(h: *IndexedHeap, id: u32, new_key: u64): bool
contract indexed_increase_key
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

// hydro: function indexed_heapify(h: *IndexedHeap): bool
contract indexed_heapify
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end

contract _idx_sift_up
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _idx_sift_down
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// ============================================================================
// Code Region: text (Core MinHeap)
// ============================================================================
region text, align=16

init:
	do
		let h @ abi.arg0, items @ abi.arg1, cap @ abi.arg2
		let zero @ abi.t0
		zero = 0
		mem64[h + MinHeap.items] = items
		mem64[h + MinHeap.cap] = cap
		mem64[h + MinHeap.len] = zero
		ret
	end

len:
	do
		let h @ abi.arg0, res @ abi.ret0
		res = mem64[h + MinHeap.len]
		ret
	end

is_empty:
	do
		let h @ abi.arg0, n @ abi.t0, res @ abi.ret0
		n = mem64[h + MinHeap.len]
		if n == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

push:
	do
		let h @ abi.arg0, key @ abi.arg1, val @ abi.arg2
		let i @ abi.arg3
		let parent @ abi.s0, items @ abi.s1
		let pptr @ abi.t0, pkey @ abi.t1, res @ abi.ret0

		if h == 0 then
			res = 0
			ret
		end
		i = mem64[h + MinHeap.len]
		pkey = mem64[h + MinHeap.cap]
		if i >=u pkey then
			res = 0
			ret
		end
		pptr = mem64[h + MinHeap.items]
		if pptr == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, align 16
			items = pptr
			pkey = i
			pkey += 1
			mem64[h + MinHeap.len] = pkey
			while i >u 0 do
				parent = i
				parent -= 1
				parent >>= 1
				pptr = parent
				pptr <<= 4
				pptr += items
				pkey = mem64[pptr + HeapItem.key]
				if pkey <=u key then
					break
				end
				h = i
				h <<= 4
				h += items
				mem64[h + HeapItem.key] = pkey
				pkey = mem64[pptr + HeapItem.value]
				mem64[h + HeapItem.value] = pkey
				i = parent
			end
			pptr = i
			pptr <<= 4
			pptr += items
			mem64[pptr + HeapItem.key] = key
			mem64[pptr + HeapItem.value] = val
			res = 1
		end
		ret
	end

peek:
	do
		let h @ abi.arg0, out_item @ abi.arg1, n @ abi.arg2
		let items @ abi.t0, v @ abi.t1, res @ abi.ret0
		if h == 0 then
			res = 0
			ret
		end
		n = mem64[h + MinHeap.len]
		if n == 0 then
			res = 0
			ret
		end
		if out_item ~= 0 then
			items = mem64[h + MinHeap.items]
			v = mem64[items + HeapItem.key]
			mem64[out_item + HeapItem.key] = v
			v = mem64[items + HeapItem.value]
			mem64[out_item + HeapItem.value] = v
		end
		res = 1
		ret
	end

pop:
	do
		let i @ abi.arg0, right @ abi.arg1, n @ abi.arg2, left @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let items @ abi.s0, k @ abi.s1, v @ abi.s2, best @ abi.s3, best_key @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if i == 0 then
				res = 0
				goto .done
			end
			n = mem64[i + MinHeap.len]
			if n == 0 then
				res = 0
				goto .done
			end
			items = mem64[i + MinHeap.items]
			if right ~= 0 then
				t0 = mem64[items + HeapItem.key]
				mem64[right + HeapItem.key] = t0
				t0 = mem64[items + HeapItem.value]
				mem64[right + HeapItem.value] = t0
			end
			n -= 1
			mem64[i + MinHeap.len] = n
			if n == 0 then
				res = 1
				goto .done
			end
			t0 = n
			t0 <<= 4
			t0 += items
			k = mem64[t0 + HeapItem.key]
			v = mem64[t0 + HeapItem.value]
			i = 0
			while i <u n do
				left = i
				left <<= 1
				left += 1
				if left >=u n then
					break
				end
				best = left
				t0 = left
				t0 <<= 4
				t0 += items
				best_key = mem64[t0 + HeapItem.key]
				right = left
				right += 1
				if right <u n then
					t1 = mem64[t0 + 16]
					if t1 <u best_key then
						best = right
						best_key = t1
					end
				end
				if k <=u best_key then
					break
				end
				t0 = best
				t0 <<= 4
				t0 += items
				t1 = i
				t1 <<= 4
				t1 += items
				mem64[t1 + HeapItem.key] = best_key
				right = mem64[t0 + HeapItem.value]
				mem64[t1 + HeapItem.value] = right
				i = best
			end
			t0 = i
			t0 <<= 4
			t0 += items
			mem64[t0 + HeapItem.key] = k
			mem64[t0 + HeapItem.value] = v
			res = 1
			.done:
		end
		ret
	end

remove_at:
	do
		let i @ abi.arg0, right @ abi.arg1, best_key @ abi.arg2, n @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let items @ abi.s0, k @ abi.s1, v @ abi.s2, left @ abi.s3, best @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if i == 0 then
				res = 0
				goto .done
			end
			n = mem64[i + MinHeap.len]
			if right >=u n then
				res = 0
				goto .done
			end
			items = mem64[i + MinHeap.items]
			if best_key ~= 0 then
				t0 = right
				t0 <<= 4
				t0 += items
				t1 = mem64[t0 + HeapItem.key]
				mem64[best_key + HeapItem.key] = t1
				t1 = mem64[t0 + HeapItem.value]
				mem64[best_key + HeapItem.value] = t1
			end
			n -= 1
			mem64[i + MinHeap.len] = n
			if right == n then
				res = 1
				goto .done
			end
			t0 = n
			t0 <<= 4
			t0 += items
			k = mem64[t0 + HeapItem.key]
			v = mem64[t0 + HeapItem.value]
			i = right
			if i >u 0 then
				left = i
				left -= 1
				left >>= 1
				t0 = left
				t0 <<= 4
				t0 += items
				t1 = mem64[t0 + HeapItem.key]
				if k <u t1 then
					while i >u 0 do
						left = i
						left -= 1
						left >>= 1
						t0 = left
						t0 <<= 4
						t0 += items
						t1 = mem64[t0 + HeapItem.key]
						if t1 <=u k then
							break
						end
						best_key = i
						best_key <<= 4
						best_key += items
						mem64[best_key + HeapItem.key] = t1
						t1 = mem64[t0 + HeapItem.value]
						mem64[best_key + HeapItem.value] = t1
						i = left
					end
					goto .store
				end
			end
			while i <u n do
				left = i
				left <<= 1
				left += 1
				if left >=u n then
					break
				end
				best = left
				t0 = left
				t0 <<= 4
				t0 += items
				best_key = mem64[t0 + HeapItem.key]
				right = left
				right += 1
				if right <u n then
					t1 = mem64[t0 + 16]
					if t1 <u best_key then
						best = right
						best_key = t1
					end
				end
				if k <=u best_key then
					break
				end
				t0 = best
				t0 <<= 4
				t0 += items
				t1 = i
				t1 <<= 4
				t1 += items
				mem64[t1 + HeapItem.key] = best_key
				right = mem64[t0 + HeapItem.value]
				mem64[t1 + HeapItem.value] = right
				i = best
			end
			.store:
			t0 = i
			t0 <<= 4
			t0 += items
			mem64[t0 + HeapItem.key] = k
			mem64[t0 + HeapItem.value] = v
			res = 1
			.done:
		end
		ret
	end

end

// ============================================================================
// Code Region: indexed (IndexedHeap with optional pos_map & O(log N) decrease_key)
// ============================================================================
region indexed, align=16

// _idx_sift_up(arg0=h, arg1=idx)
_idx_sift_up:
	do
		let h @ abi.arg0, idx @ abi.arg1, parent @ abi.arg2, p_ep @ abi.arg3
		let entries @ abi.s0, pmap @ abi.s1, c_ep @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, align 16
			entries = mem64[h + IndexedHeap.entries]
			pmap = mem64[h + IndexedHeap.pos_map]
			idx:32 := idx:32

			while idx >u 0 do
				parent = idx
				parent -= 1
				parent >>= 1

				c_ep = idx
				c_ep <<= 4
				c_ep += entries

				p_ep = parent
				p_ep <<= 4
				p_ep += entries

				t0 = mem64[c_ep + HeapEntry.key]
				t1 = mem64[p_ep + HeapEntry.key]
				if t0 >=u t1 then
					break
				end

				mem64[c_ep + HeapEntry.key] = t1
				mem64[p_ep + HeapEntry.key] = t0
				t0:32 = mem32[c_ep + HeapEntry.id]
				t1:32 = mem32[p_ep + HeapEntry.id]
				mem32[c_ep + HeapEntry.id] = t1:32
				mem32[p_ep + HeapEntry.id] = t0:32

				if pmap ~= 0 then
					t0 <<= 2
					mem32[pmap + t0] = parent:32
					t1 <<= 2
					mem32[pmap + t1] = idx:32
				end

				idx = parent
			end
		end
		ret
	end

// _idx_sift_down(arg0=h, arg1=idx)
_idx_sift_down:
	do
		let h @ abi.arg0, idx @ abi.arg1, smallest @ abi.arg2, child @ abi.arg3
		let entries @ abi.s0, pmap @ abi.s1, n @ abi.s2, s_ep @ abi.s3, c_ep @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			entries = mem64[h + IndexedHeap.entries]
			pmap = mem64[h + IndexedHeap.pos_map]
			n:32 = mem32[h + IndexedHeap.len]
			idx:32 := idx:32

			while idx <u n do
				smallest = idx
				child = idx
				child <<= 1
				child += 1
				if child <u n then
					c_ep = child
					c_ep <<= 4
					c_ep += entries
					s_ep = smallest
					s_ep <<= 4
					s_ep += entries
					t0 = mem64[c_ep + HeapEntry.key]
					t1 = mem64[s_ep + HeapEntry.key]
					if t0 <u t1 then
						smallest = child
					end
				end

				child += 1
				if child <u n then
					c_ep = child
					c_ep <<= 4
					c_ep += entries
					s_ep = smallest
					s_ep <<= 4
					s_ep += entries
					t0 = mem64[c_ep + HeapEntry.key]
					t1 = mem64[s_ep + HeapEntry.key]
					if t0 <u t1 then
						smallest = child
					end
				end

				if smallest == idx then
					break
				end

				c_ep = idx
				c_ep <<= 4
				c_ep += entries
				s_ep = smallest
				s_ep <<= 4
				s_ep += entries

				t0 = mem64[c_ep + HeapEntry.key]
				t1 = mem64[s_ep + HeapEntry.key]
				mem64[c_ep + HeapEntry.key] = t1
				mem64[s_ep + HeapEntry.key] = t0

				t0:32 = mem32[c_ep + HeapEntry.id]
				t1:32 = mem32[s_ep + HeapEntry.id]
				mem32[c_ep + HeapEntry.id] = t1:32
				mem32[s_ep + HeapEntry.id] = t0:32

				if pmap ~= 0 then
					t0 <<= 2
					mem32[pmap + t0] = smallest:32
					t1 <<= 2
					mem32[pmap + t1] = idx:32
				end

				idx = smallest
			end
		end
		ret
	end

// indexed_init(arg0=h, arg1=entries, arg2=cap, arg3=pos_map) -> ret0=bool
indexed_init:
	do
		let h @ abi.arg0, entries @ abi.arg1, cap @ abi.arg2, pmap @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if h == 0 then
			out = 0
			ret
		end
		if entries == 0 then
			out = 0
			ret
		end
		cap:32 := cap:32
		if cap == 0 then
			out = 0
			ret
		end
		movi @t0, 0xFFFFFFFE
		if cap >u t0 then
			out = 0
			ret
		end

		mem64[h + IndexedHeap.entries] = entries
		mem64[h + IndexedHeap.pos_map] = pmap
		mem32[h + IndexedHeap.cap] = cap:32
		t0 = 0
		mem32[h + IndexedHeap.len] = t0:32
		if pmap ~= 0 then
			mem32[h + IndexedHeap.pos_cap] = cap:32
			movi @t1, NONE
			t0 = 0
			while t0 <u cap do
				mem32[pmap + t0 * 4] = t1:32
				t0 += 1
			end
		else
			mem32[h + IndexedHeap.pos_cap] = t0:32
		end
		out = 1
		ret
	end

// indexed_push(arg0=h, arg1=key, arg2=id) -> ret0=bool
indexed_push:
	do
		let h @ abi.arg0, key @ abi.arg1, id @ abi.arg2
		let idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if h == 0 then
			out = 0
			ret
		end
		idx:32 = mem32[h + IndexedHeap.len]
		t0:32 = mem32[h + IndexedHeap.cap]
		if idx >=u t0 then
			out = 0
			ret
		end

		id:32 := id:32
		t1 = mem64[h + IndexedHeap.pos_map]
		if t1 ~= 0 then
			t0:32 = mem32[h + IndexedHeap.pos_cap]
			if id >=u t0 then
				out = 0
				ret
			end
			t0:32 = mem32[t1 + id * 4]
			movi @t1, NONE
			if t0 ~= t1 then
				out = 0
				ret
			end
		end

		t0 = idx
		t0 <<= 4
		t1 = mem64[h + IndexedHeap.entries]
		t0 += t1
		mem64[t0 + HeapEntry.key] = key
		mem32[t0 + HeapEntry.id] = id:32

		t1 = mem64[h + IndexedHeap.pos_map]
		if t1 ~= 0 then
			mem32[t1 + id * 4] = idx:32
		end

		t0 = idx
		t0 += 1
		mem32[h + IndexedHeap.len] = t0:32

		frame save abi.lr, align 16
			key = idx
			invoke _idx_sift_up // advise:ignore alias-clobber
			out = 1
		end
		ret
	end

// indexed_pop(arg0=h, arg1=out_key, arg2=out_id) -> ret0=bool
indexed_pop:
	do
		let h @ abi.arg0, out_key @ abi.arg1, out_id @ abi.arg2
		let last_idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if h == 0 then
			out = 0
			ret
		end
		last_idx:32 = mem32[h + IndexedHeap.len]
		if last_idx == 0 then
			out = 0
			ret
		end

		t0 = mem64[h + IndexedHeap.entries]
		if out_key ~= 0 then
			t1 = mem64[t0 + HeapEntry.key]
			mem64[out_key] = t1
		end
		t1:32 = mem32[t0 + HeapEntry.id]
		if out_id ~= 0 then
			mem32[out_id] = t1:32
		end

		out_key = mem64[h + IndexedHeap.pos_map]
		if out_key ~= 0 then
			movi @out_id, NONE
			mem32[out_key + t1 * 4] = out_id:32
		end

		last_idx -= 1
		mem32[h + IndexedHeap.len] = last_idx:32
		if last_idx == 0 then
			out = 1
			ret
		end

		t1 = last_idx
		t1 <<= 4
		t1 += t0
		out_id = mem64[t1 + HeapEntry.key]
		mem64[t0 + HeapEntry.key] = out_id
		out_id:32 = mem32[t1 + HeapEntry.id]
		mem32[t0 + HeapEntry.id] = out_id:32

		if out_key ~= 0 then
			t1 = 0
			mem32[out_key + out_id * 4] = t1:32
		end

		frame save abi.lr, align 16
			out_key = 0
			invoke _idx_sift_down // advise:ignore alias-clobber
			out = 1
		end
		ret
	end

// indexed_peek(arg0=h, arg1=out_key, arg2=out_id) -> ret0=bool
indexed_peek:
	do
		let h @ abi.arg0, out_key @ abi.arg1, out_id @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if h == 0 then
			out = 0
			ret
		end
		t0:32 = mem32[h + IndexedHeap.len]
		if t0 == 0 then
			out = 0
			ret
		end
		t0 = mem64[h + IndexedHeap.entries]
		if out_key ~= 0 then
			t1 = mem64[t0 + HeapEntry.key]
			mem64[out_key] = t1
		end
		if out_id ~= 0 then
			t1:32 = mem32[t0 + HeapEntry.id]
			mem32[out_id] = t1:32
		end
		out = 1
		ret
	end

// decrease_key(arg0=h, arg1=id, arg2=new_key) -> ret0=bool
decrease_key:
	do
		let h @ abi.arg0, id @ abi.arg1, new_key @ abi.arg2
		let idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if h == 0 then
			out = 0
			ret
		end
		t1 = mem64[h + IndexedHeap.pos_map]
		if t1 == 0 then
			out = 0
			ret
		end
		id:32 := id:32
		t0:32 = mem32[h + IndexedHeap.pos_cap]
		if id >=u t0 then
			out = 0
			ret
		end
		idx:32 = mem32[t1 + id * 4]
		t0:32 = mem32[h + IndexedHeap.len]
		if idx >=u t0 then
			out = 0
			ret
		end

		t0 = idx
		t0 <<= 4
		t1 = mem64[h + IndexedHeap.entries]
		t0 += t1
		t1 = mem64[t0 + HeapEntry.key]
		if new_key >u t1 then
			out = 0
			ret
		end
		mem64[t0 + HeapEntry.key] = new_key

		frame save abi.lr, align 16
			id = idx
			invoke _idx_sift_up // advise:ignore alias-clobber
			out = 1
		end
		ret
	end

// indexed_len(arg0=h) -> ret0=u32
indexed_len:
	do
		let h @ abi.arg0
		let out @ abi.ret0

		if h == 0 then
			out = 0
			ret
		end
		out:32 = mem32[h + IndexedHeap.len]
		ret
	end

// indexed_clear(arg0=h)
indexed_clear:
	do
		let h @ abi.arg0, pmap @ abi.arg1, entries @ abi.arg2, n @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if h == 0 then
			ret
		end
		pmap = mem64[h + IndexedHeap.pos_map]
		if pmap ~= 0 then
			entries = mem64[h + IndexedHeap.entries]
			n:32 = mem32[h + IndexedHeap.len]
			movi @t1, NONE
			while n ~= 0 do
				t0:32 = mem32[entries + HeapEntry.id]
				mem32[pmap + t0 * 4] = t1:32
				entries += HeapEntry.SIZE
				n -= 1
			end
		end
		t0 = 0
		mem32[h + IndexedHeap.len] = t0:32
		ret
	end

// indexed_remove(arg0=h, arg1=id) -> (ret0=removed_key, ret1=ok)
indexed_remove:
	do
		let h @ abi.arg0, id @ abi.arg1
		let idx @ abi.arg2, nlen @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out_key @ abi.ret0, out_ok @ abi.ret1
		let entries @ abi.s0, pmap @ abi.s1, skey @ abi.s2
		let sidx @ abi.s3, last_id @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if h == 0 then
				out_key = 0
				out_ok = 0
				goto .done
			end
			pmap = mem64[h + IndexedHeap.pos_map]
			if pmap == 0 then
				out_key = 0
				out_ok = 0
				goto .done
			end
			id:32 := id:32
			t0:32 = mem32[h + IndexedHeap.pos_cap]
			if id >=u t0 then
				out_key = 0
				out_ok = 0
				goto .done
			end
			sidx:32 = mem32[pmap + id * 4]
			t0:32 = mem32[h + IndexedHeap.len]
			if sidx >=u t0 then
				out_key = 0
				out_ok = 0
				goto .done
			end
			entries = mem64[h + IndexedHeap.entries]
			t0 = sidx
			t0 <<= 4
			t0 += entries
			skey = mem64[t0 + HeapEntry.key]

			movi @t1, NONE
			mem32[pmap + id * 4] = t1:32

			nlen:32 = mem32[h + IndexedHeap.len]
			nlen -= 1
			mem32[h + IndexedHeap.len] = nlen:32

			if sidx <u nlen then
				t0 = nlen
				t0 <<= 4
				t0 += entries
				t1 = sidx
				t1 <<= 4
				t1 += entries
				idx = mem64[t0 + HeapEntry.key]
				mem64[t1 + HeapEntry.key] = idx
				last_id:32 = mem32[t0 + HeapEntry.id]
				mem32[t1 + HeapEntry.id] = last_id:32

				t0 = last_id
				t0 <<= 2
				mem32[pmap + t0] = sidx:32

				id = sidx
				invoke _idx_sift_up // advise:ignore alias-clobber
				t0 = last_id
				t0 <<= 2
				id = mem32[pmap + t0]
				invoke _idx_sift_down // advise:ignore alias-clobber
			end
			out_key = skey
			out_ok = 1
			.done:
		end
		ret
	end

// indexed_increase_key(arg0=h, arg1=id, arg2=new_key) -> ret0=bool
indexed_increase_key:
	do
		let h @ abi.arg0, id @ abi.arg1, new_key @ abi.arg2
		let idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if h == 0 then
			out = 0
			ret
		end
		t1 = mem64[h + IndexedHeap.pos_map]
		if t1 == 0 then
			out = 0
			ret
		end
		id:32 := id:32
		t0:32 = mem32[h + IndexedHeap.pos_cap]
		if id >=u t0 then
			out = 0
			ret
		end
		idx:32 = mem32[t1 + id * 4]
		t0:32 = mem32[h + IndexedHeap.len]
		if idx >=u t0 then
			out = 0
			ret
		end

		t0 = idx
		t0 <<= 4
		t1 = mem64[h + IndexedHeap.entries]
		t0 += t1
		t1 = mem64[t0 + HeapEntry.key]
		if new_key <u t1 then
			out = 0
			ret
		end
		mem64[t0 + HeapEntry.key] = new_key

		frame save abi.lr, align 16
			id = idx
			invoke _idx_sift_down // advise:ignore alias-clobber
			out = 1
		end
		ret
	end

// indexed_heapify(arg0=h) -> ret0=bool
indexed_heapify:
	do
		let h @ abi.arg0, idx @ abi.arg1, j @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0
		let entries @ abi.s0, n @ abi.s1, pmap @ abi.s2
		let capv @ abi.s3, i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if h == 0 then
				out = 0
				goto .done
			end
			entries = mem64[h + IndexedHeap.entries]
			if entries == 0 then
				out = 0
				goto .done
			end
			n = mem32[h + IndexedHeap.len]
			capv = mem32[h + IndexedHeap.cap]
			if n >u capv then
				out = 0
				goto .done
			end
			pmap = mem64[h + IndexedHeap.pos_map]
			if pmap ~= 0 then
				capv = mem32[h + IndexedHeap.pos_cap]
				if capv == 0 then
					out = 0
					goto .done
				end
				idx = 0
				while idx <u n do
					t0 = idx
					t0 <<= 4
					t0 += entries
					t1 = mem32[t0 + HeapEntry.id]
					if t1 >=u capv then
						out = 0
						goto .done
					end
					idx += 1
				end
				movi @t1, NONE
				idx = 0
				while idx <u capv do
					mem32[pmap + idx * 4] = t1:32
					idx += 1
				end
				idx = 0
				while idx <u n do
					t0 = idx
					t0 <<= 4
					t0 += entries
					t0 = mem32[t0 + HeapEntry.id]
					t1 = t0
					t1 <<= 2
					t1 = mem32[pmap + t1]
					movi @j, NONE
					if t1 ~= j then
						out = 0
						goto .done
					end
					t1 = t0
					t1 <<= 2
					mem32[pmap + t1] = idx:32
					idx += 1
				end
			end
			i = n
			i >>= 1
			while i >u 0 do
				i -= 1
				idx = i
				invoke _idx_sift_down // advise:ignore alias-clobber
			end
			out = 1
			.done:
		end
		ret
	end
end
