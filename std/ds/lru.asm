// std/ds/lru.asm — Layer 1: Freestanding O(1) Caller-Backed Fixed-Capacity LRU Cache
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 ABIs (`sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`).
// Regions: text
//
// Backing buffer layout (8-byte aligned, size = buffer_size(cap, bucket_cap_pow2)):
//   [nodes: LruNode[cap]] [buckets: u32[bucket_cap_pow2]]

module_version 1, 0, 0

NONE = 0xFFFFFFFF

struct LruNode, layout=c
	key:    u64    // +0
	val:    u64    // +8
	prev:   u32    // +16 DLL prev index (NONE if MRU head)
	next:   u32    // +20 DLL next index (NONE if LRU tail) or next free index
	hnext:  u32    // +24 hash chain next index (NONE if end)
	in_use: u32    // +28 0 = free, 1 = occupied
end
assert LruNode.SIZE == 32
assert LruNode.ALIGN == 8
assert LruNode.key == 0
assert LruNode.val == 8
assert LruNode.prev == 16
assert LruNode.next == 20
assert LruNode.hnext == 24
assert LruNode.in_use == 28

struct LruCache, layout=c
	nodes:       u64    // +0  *LruNode[cap]
	buckets:     u64    // +8  *u32[bucket_cap_pow2]
	bucket_mask: u32    // +16 bucket_cap_pow2 - 1
	cap:         u32    // +20 1..0xFFFFFFFE
	len:         u32    // +24 active count
	head:        u32    // +28 MRU head index (NONE if empty)
	tail:        u32    // +32 LRU tail index (NONE if empty)
	free_head:   u32    // +36 freelist head index (NONE if full)
end
assert LruCache.SIZE == 40
assert LruCache.ALIGN == 8
assert LruCache.nodes == 0
assert LruCache.buckets == 8
assert LruCache.bucket_mask == 16
assert LruCache.cap == 20
assert LruCache.len == 24
assert LruCache.head == 28
assert LruCache.tail == 32
assert LruCache.free_head == 36

// ============================================================================
// Routine Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function buffer_size(cap: u32, bucket_cap_pow2: u32): usize
contract buffer_size
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function init(cache: *LruCache, buf: *u8, cap: u32, bucket_cap_pow2: u32): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function get(cache: *LruCache, key: u64): (u64, bool)
contract get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// hydro: function peek(cache: *const LruCache, key: u64): (u64, bool)
contract peek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function put(cache: *LruCache, key: u64, val: u64): bool
contract put
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

// hydro: function remove(cache: *LruCache, key: u64): (u64, bool)
contract remove
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

// hydro: function clear(cache: *LruCache)
contract clear
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function len(cache: *const LruCache): u32
contract len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _hash_key
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _dll_unlink
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _dll_push_front
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding core)
// ============================================================================
region text, align=16

_hash_key:
	do
		let k @ abi.arg0, z @ abi.ret0
		let tmp @ abi.t0, c @ abi.t1
		z := k
		tmp = z
		tmp >>= 30
		z ~= tmp
		movi @c, 0xbf58476d1ce4e5b9
		z *= c
		tmp = z
		tmp >>= 27
		z ~= tmp
		movi @c, 0x94d049bb133111eb
		z *= c
		tmp = z
		tmp >>= 31
		z ~= tmp
		ret
	end

// _dll_unlink(arg0=cache, arg1=idx)
_dll_unlink:
	do
		let cache @ abi.arg0, idx @ abi.arg1
		let prev @ abi.arg2, next @ abi.arg3
		let nodes @ abi.t0, np @ abi.t1

		nodes = mem64[cache + LruCache.nodes]
		np = idx
		np <<= 5
		np += nodes
		prev:32 = mem32[np + LruNode.prev]
		next:32 = mem32[np + LruNode.next]

		movi @np, NONE
		if prev == np then
			mem32[cache + LruCache.head] = next:32
		else
			np = prev
			np <<= 5
			np += nodes
			mem32[np + LruNode.next] = next:32
		end

		movi @np, NONE
		if next == np then
			mem32[cache + LruCache.tail] = prev:32
		else
			np = next
			np <<= 5
			np += nodes
			mem32[np + LruNode.prev] = prev:32
		end

		np = idx
		np <<= 5
		np += nodes
		movi @prev, NONE
		mem32[np + LruNode.prev] = prev:32
		mem32[np + LruNode.next] = prev:32
		ret
	end

// _dll_push_front(arg0=cache, arg1=idx)
_dll_push_front:
	do
		let cache @ abi.arg0, idx @ abi.arg1
		let old_head @ abi.arg2, none_v @ abi.arg3
		let nodes @ abi.t0, np @ abi.t1

		nodes = mem64[cache + LruCache.nodes]
		old_head:32 = mem32[cache + LruCache.head]
		movi @none_v, NONE

		np = idx
		np <<= 5
		np += nodes
		mem32[np + LruNode.prev] = none_v:32
		mem32[np + LruNode.next] = old_head:32

		if old_head ~= none_v then
			np = old_head
			np <<= 5
			np += nodes
			mem32[np + LruNode.prev] = idx:32
		else
			mem32[cache + LruCache.tail] = idx:32
		end
		mem32[cache + LruCache.head] = idx:32
		ret
	end

// buffer_size(arg0=cap, arg1=bucket_cap_pow2) -> ret0=bytes (0 if invalid)
buffer_size:
	do
		let cap @ abi.arg0, bcap @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		cap:32 := cap:32
		bcap:32 := bcap:32
		if cap == 0 then
			out = 0
			ret
		end
		movi @t0, 0xFFFFFFFE
		if cap >u t0 then
			out = 0
			ret
		end
		if bcap <u 2 then
			out = 0
			ret
		end
		t0 = bcap
		t0 -= 1
		t1 = bcap
		t1 &= t0
		if t1 ~= 0 then
			out = 0
			ret
		end

		// total = cap * 32 + bcap * 4 (both <= 2^32, so max ~144 GB, no u64 overflow)
		t0 = cap
		t0 <<= 5
		t1 = bcap
		t1 <<= 2
		t0 += t1
		out := t0
		ret
	end

// init(arg0=cache, arg1=buf, arg2=cap, arg3=bucket_cap_pow2) -> ret0=bool
init:
	do
		let cache @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2, bcap @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if cache == 0 then
			out = 0
			ret
		end
		if buf == 0 then
			out = 0
			ret
		end
		t0 = buf
		t0 &= 7
		if t0 ~= 0 then
			out = 0
			ret
		end
		cap:32 := cap:32
		bcap:32 := bcap:32
		if cap == 0 then
			out = 0
			ret
		end
		movi @t0, 0xFFFFFFFE
		if cap >u t0 then
			out = 0
			ret
		end
		if bcap <u 2 then
			out = 0
			ret
		end
		t0 = bcap
		t0 -= 1
		t1 = bcap
		t1 &= t0
		if t1 ~= 0 then
			out = 0
			ret
		end

		frame save abi.lr, align 16
			mem64[cache + LruCache.nodes] = buf
			t0 = cap
			t0 <<= 5
			t0 += buf
			mem64[cache + LruCache.buckets] = t0
			t1 = bcap
			t1 -= 1
			mem32[cache + LruCache.bucket_mask] = t1:32
			mem32[cache + LruCache.cap] = cap:32
			invoke clear
			out = 1
		end
		ret
	end

// clear(arg0=cache)
clear:
	do
		let cache @ abi.arg0, cap @ abi.arg1, cur @ abi.arg2, i @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if cache == 0 then
			ret
		end
		cur = mem64[cache + LruCache.nodes]
		if cur == 0 then
			ret
		end
		cap:32 = mem32[cache + LruCache.cap]
		movi @t1, NONE
		i = 0
		while i <u cap do
			mem32[cur + LruNode.prev] = t1:32
			t0 = i
			t0 += 1
			if t0 == cap then
				t0 = t1
			end
			mem32[cur + LruNode.next] = t0:32
			mem32[cur + LruNode.hnext] = t1:32
			t0 = 0
			mem32[cur + LruNode.in_use] = t0:32
			cur += LruNode.SIZE
			i += 1
		end

		// Reset all hash buckets to NONE
		cur = mem64[cache + LruCache.buckets]
		cap:32 = mem32[cache + LruCache.bucket_mask]
		cap += 1
		i = 0
		while i <u cap do
			mem32[cur] = t1:32
			cur += 4
			i += 1
		end

		t0 = 0
		mem32[cache + LruCache.len] = t0:32
		mem32[cache + LruCache.head] = t1:32
		mem32[cache + LruCache.tail] = t1:32
		mem32[cache + LruCache.free_head] = t0:32
		ret
	end

// peek(arg0=cache, arg1=key) -> (ret0=val, ret1=bool) — does not update recency
peek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let cache @ abi.s0, key @ abi.s1, nodes @ abi.s2, idx @ abi.s3, found @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_val: u64), align 16
			cache = a0
			key = a1
			nodes = mem64[cache + LruCache.nodes]

			a0 = key
			invoke _hash_key
			t0:32 = mem32[cache + LruCache.bucket_mask]
			t0 &= r0
			t0 <<= 2
			t1 = mem64[cache + LruCache.buckets]
			idx:32 = mem32[t1 + t0]

			found = 0
			t0 = 0
			mem64[stack + frame.out_val] = t0
			movi @t1, NONE
			while idx ~= t1 do
				t0 = idx
				t0 <<= 5
				t0 += nodes
				a1 = mem64[t0 + LruNode.key]
				if a1 == key then
					t0 = mem64[t0 + LruNode.val]
					mem64[stack + frame.out_val] = t0
					found = 1
					break
				end
				idx:32 = mem32[t0 + LruNode.hnext]
			end
			r0 = mem64[stack + frame.out_val]
			r1 = found
		end
		ret
	end

// get(arg0=cache, arg1=key) -> (ret0=val, ret1=bool) — promotes found entry to MRU head
get:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let cache @ abi.s0, key @ abi.s1, nodes @ abi.s2, found_idx @ abi.s3, found @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_val: u64), align 16
			cache = a0
			key = a1
			nodes = mem64[cache + LruCache.nodes]

			a0 = key
			invoke _hash_key
			t0:32 = mem32[cache + LruCache.bucket_mask]
			t0 &= r0
			t0 <<= 2
			t1 = mem64[cache + LruCache.buckets]
			found_idx:32 = mem32[t1 + t0]

			movi @t1, NONE
			found = 0
			t0 = 0
			mem64[stack + frame.out_val] = t0
			while found_idx ~= t1 do
				t0 = found_idx
				t0 <<= 5
				t0 += nodes
				a1 = mem64[t0 + LruNode.key]
				if a1 == key then
					t0 = mem64[t0 + LruNode.val]
					mem64[stack + frame.out_val] = t0
					// Promote to MRU head if not already head
					t0:32 = mem32[cache + LruCache.head]
					if found_idx ~= t0 then
						a0 = cache
						a1 = found_idx
						invoke _dll_unlink // advise:ignore alias-clobber
						a0 = cache
						a1 = found_idx
						invoke _dll_push_front // advise:ignore alias-clobber
					end
					found = 1
					break
				end
				found_idx:32 = mem32[t0 + LruNode.hnext]
			end
			r0 = mem64[stack + frame.out_val]
			r1 = found
		end
		ret
	end

// put(arg0=cache, arg1=key, arg2=val) -> ret0=bool
put:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cache @ abi.s0, key @ abi.s1, val @ abi.s2, nodes @ abi.s3, bidx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if a0 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64), align 16
			cache = a0
			key = a1
			val = a2
			nodes = mem64[cache + LruCache.nodes]

			a0 = key
			invoke _hash_key
			t0:32 = mem32[cache + LruCache.bucket_mask]
			bidx = r0
			bidx &= t0

			// Search hash bucket chain for existing key
			t0 = bidx
			t0 <<= 2
			t1 = mem64[cache + LruCache.buckets]
			a2:32 = mem32[t1 + t0]
			movi @t1, NONE
			a1 = 0
			while a2 ~= t1 do
				t0 = a2
				t0 <<= 5
				t0 += nodes
				a0 = mem64[t0 + LruNode.key]
				if a0 == key then
					mem64[t0 + LruNode.val] = val
					mem64[stack + frame.idx] = a2
					t0:32 = mem32[cache + LruCache.head]
					if a2 ~= t0 then
						a0 = cache
						a1 = a2
						invoke _dll_unlink // advise:ignore alias-clobber
						a0 = cache
						a1 = mem64[stack + frame.idx]
						invoke _dll_push_front // advise:ignore alias-clobber
					end
					a1 = 1
					break
				end
				a2:32 = mem32[t0 + LruNode.hnext]
			end

			if a1 == 0 then
				// Not found: pop from freelist or evict LRU tail
				a2:32 = mem32[cache + LruCache.free_head]
				movi @t1, NONE
				if a2 ~= t1 then
					mem64[stack + frame.idx] = a2
					t0 = a2
					t0 <<= 5
					t0 += nodes
					t1:32 = mem32[t0 + LruNode.next]
					mem32[cache + LruCache.free_head] = t1:32
					t1:32 = mem32[cache + LruCache.len]
					t1 += 1
					mem32[cache + LruCache.len] = t1:32
				else
					// Evict LRU tail
					a2:32 = mem32[cache + LruCache.tail]
					mem64[stack + frame.idx] = a2
					// Unlink evicted tail from DLL
					a0 = cache
					a1 = a2
					invoke _dll_unlink // advise:ignore alias-clobber

					// Unlink evicted node from its old hash bucket chain
					a2 = mem64[stack + frame.idx]
					t0 = a2
					t0 <<= 5
					t0 += nodes
					a0 = mem64[t0 + LruNode.key]
					invoke _hash_key
					t0:32 = mem32[cache + LruCache.bucket_mask]
					r0 &= t0
					r0 <<= 2
					t1 = mem64[cache + LruCache.buckets]
					t1 += r0

					a2 = mem64[stack + frame.idx]
					a0:32 = mem32[t1]
					if a0 == a2 then
						t0 = a2
						t0 <<= 5
						t0 += nodes
						a0:32 = mem32[t0 + LruNode.hnext]
						mem32[t1] = a0:32
					else
						movi @a1, NONE
						while a0 ~= a1 do
							t0 = a0
							t0 <<= 5
							t0 += nodes
							r0:32 = mem32[t0 + LruNode.hnext]
							if r0 == a2 then
								t1 = a2
								t1 <<= 5
								t1 += nodes
								r0:32 = mem32[t1 + LruNode.hnext]
								mem32[t0 + LruNode.hnext] = r0:32
								break
							end
							a0 := r0
						end
					end
				end

				// Populate node and link into bucket bidx + MRU head
				a2 = mem64[stack + frame.idx]
				t0 = a2
				t0 <<= 5
				t0 += nodes
				mem64[t0 + LruNode.key] = key
				mem64[t0 + LruNode.val] = val
				t1 = 1
				mem32[t0 + LruNode.in_use] = t1:32

				t1 = bidx
				t1 <<= 2
				a0 = mem64[cache + LruCache.buckets]
				a0 += t1
				t1:32 = mem32[a0]
				mem32[t0 + LruNode.hnext] = t1:32
				mem32[a0] = a2:32

				a0 = cache
				a1 = a2
				invoke _dll_push_front // advise:ignore alias-clobber
			end

			r0 = 1
		end
		ret
	end

// remove(arg0=cache, arg1=key) -> (ret0=old_val, ret1=bool)
remove:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cache @ abi.s0, key @ abi.s1, nodes @ abi.s2, prev_idx @ abi.s3, found @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bptr: u64, idx: u64, out_val: u64), align 16
			cache = a0
			key = a1
			nodes = mem64[cache + LruCache.nodes]

			a0 = key
			invoke _hash_key
			t0:32 = mem32[cache + LruCache.bucket_mask]
			r0 &= t0
			r0 <<= 2
			t1 = mem64[cache + LruCache.buckets]
			t1 += r0
			mem64[stack + frame.bptr] = t1

			movi @prev_idx, NONE
			a2:32 = mem32[t1]
			movi @t1, NONE
			found = 0
			t0 = 0
			mem64[stack + frame.out_val] = t0
			while a2 ~= t1 do
				t0 = a2
				t0 <<= 5
				t0 += nodes
				a0 = mem64[t0 + LruNode.key]
				if a0 == key then
					a0 = mem64[t0 + LruNode.val]
					mem64[stack + frame.out_val] = a0
					mem64[stack + frame.idx] = a2

					// Unlink from hash bucket chain
					a1:32 = mem32[t0 + LruNode.hnext]
					if prev_idx == t1 then
						t0 = mem64[stack + frame.bptr]
						mem32[t0] = a1:32
					else
						t0 = prev_idx
						t0 <<= 5
						t0 += nodes
						mem32[t0 + LruNode.hnext] = a1:32
					end

					// Unlink from DLL
					a0 = cache
					a1 = mem64[stack + frame.idx]
					invoke _dll_unlink // advise:ignore alias-clobber

					// Push back onto freelist
					a2 = mem64[stack + frame.idx]
					t0 = a2
					t0 <<= 5
					t0 += nodes
					t1 = 0
					mem32[t0 + LruNode.in_use] = t1:32
					movi @t1, NONE
					mem32[t0 + LruNode.hnext] = t1:32
					t1:32 = mem32[cache + LruCache.free_head]
					mem32[t0 + LruNode.next] = t1:32
					mem32[cache + LruCache.free_head] = a2:32

					t1:32 = mem32[cache + LruCache.len]
					t1 -= 1
					mem32[cache + LruCache.len] = t1:32

					found = 1
					break
				end
				prev_idx = a2
				a2:32 = mem32[t0 + LruNode.hnext]
			end
			r0 = mem64[stack + frame.out_val]
			r1 = found
		end
		ret
	end

// len(arg0=cache) -> ret0=u32
len:
	do
		let cache @ abi.arg0
		let r0 @ abi.ret0

		if cache == 0 then
			r0 = 0
			ret
		end
		r0:32 = mem32[cache + LruCache.len]
		ret
	end
end
