// std/ds/heap.asm — Layer 1: Freestanding caller-backed binary min-heap of (key: u64, value: u64)
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`sysv_x64`, `aapcs64`, `darwin_a64`), pin-safe, `--no-simd` compatible.
// Regions: text

module_version 1, 0, 0

struct HeapItem, layout=c
	key: u64
	value: u64
end
assert HeapItem.SIZE == 16
assert HeapItem.ALIGN == 8
assert HeapItem.key == 0
assert HeapItem.value == 8

struct MinHeap, layout=c
	items: ptr
	cap: u64
	len: u64
end
assert MinHeap.SIZE == 24
assert MinHeap.ALIGN == 8
assert MinHeap.items == 0
assert MinHeap.cap == 8
assert MinHeap.len == 16

// ============================================================================
// Contracts (Unified Portable ABI)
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
	clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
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
	stack_max 48
	stack_net 0
end

// hydro: function remove_at(h: *MinHeap, idx: usize, out_item: *HeapItem): bool
contract remove_at
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// ============================================================================
// Code Region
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
		let i @ abi.arg3, parent @ abi.arg4, items @ abi.arg5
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
		items = mem64[h + MinHeap.items]
		if items == 0 then
			res = 0
			ret
		end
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
		let i @ abi.arg0, right @ abi.arg1, n @ abi.arg2
		let left @ abi.arg3, best @ abi.arg4, best_key @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let items @ abi.s0, k @ abi.s1, v @ abi.s2
		frame save abi.s0, abi.s1, abi.s2, align 16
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
		let i @ abi.arg0, right @ abi.arg1, best_key @ abi.arg2
		let n @ abi.arg3, left @ abi.arg4, best @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let items @ abi.s0, k @ abi.s1, v @ abi.s2
		frame save abi.s0, abi.s1, abi.s2, align 16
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
