// std/ds/slotmap.asm — Layer 1: Freestanding Generational O(1) SlotMap
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 ABIs (`sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`).
// Regions: text
//
// Handle encoding: u64 = (gen:32 << 32) | idx:32
// Generation 0 is reserved (INVALID_HANDLE = 0); wraparound skips gen == 0 (0xFFFFFFFF -> 1).

module_version 1, 0, 0

INVALID_HANDLE = 0
NONE = 0xFFFFFFFF

struct SlotEntry, layout=c
	val:      u64    // +0  user u64 value when occupied, or next free index when free
	gen:      u32    // +8  generation counter (1..0xFFFFFFFF, never 0)
	occupied: u32    // +12 0 = free, 1 = occupied
end
assert SlotEntry.SIZE == 16
assert SlotEntry.ALIGN == 8
assert SlotEntry.val == 0
assert SlotEntry.gen == 8
assert SlotEntry.occupied == 12

struct SlotMap, layout=c
	entries:   u64    // +0  *SlotEntry[cap]
	cap:       u32    // +8  1..0xFFFFFFFE
	len:       u32    // +12 active occupied count
	free_head: u32    // +16 head index of freelist (NONE if full)
	_pad:      u32    // +20
end
assert SlotMap.SIZE == 24
assert SlotMap.ALIGN == 8
assert SlotMap.entries == 0
assert SlotMap.cap == 8
assert SlotMap.len == 12
assert SlotMap.free_head == 16

// ============================================================================
// Routine Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function init(sm: *SlotMap, entries: *SlotEntry, cap: u32): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function insert(sm: *SlotMap, val: u64): (u64, bool)
contract insert
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function get(sm: *const SlotMap, handle: u64): (u64, bool)
contract get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function remove(sm: *SlotMap, handle: u64): (u64, bool)
contract remove
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function contains(sm: *const SlotMap, handle: u64): bool
contract contains
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function len(sm: *const SlotMap): u32
contract len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function clear(sm: *SlotMap)
contract clear
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding core)
// ============================================================================
region text, align=16

// init(arg0=sm, arg1=entries, arg2=cap) -> ret0=bool
init:
	do
		let sm @ abi.arg0, entries @ abi.arg1, cap @ abi.arg2
		let cur @ abi.arg3, i @ abi.t0, tmp @ abi.t1
		let out @ abi.ret0

		if sm == 0 then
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
		movi @tmp, 0xFFFFFFFE
		if cap >u tmp then
			out = 0
			ret
		end

		cur = entries
		i = 0
		while i <u cap do
			tmp = i
			tmp += 1
			if tmp == cap then
				movi @tmp, NONE
			end
			mem64[cur + SlotEntry.val] = tmp
			tmp = 1
			mem32[cur + SlotEntry.gen] = tmp:32
			tmp = 0
			mem32[cur + SlotEntry.occupied] = tmp:32
			cur += SlotEntry.SIZE
			i += 1
		end

		mem64[sm + SlotMap.entries] = entries
		mem32[sm + SlotMap.cap] = cap:32
		tmp = 0
		mem32[sm + SlotMap.len] = tmp:32
		mem32[sm + SlotMap.free_head] = tmp:32
		out = 1
		ret
	end

// insert(arg0=sm, arg1=val) -> (ret0=handle, ret1=bool)
insert:
	do
		let sm @ abi.arg0, val @ abi.arg1
		let idx @ abi.arg2, ep @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if sm == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		idx:32 = mem32[sm + SlotMap.free_head]
		movi @t0, NONE
		if idx == t0 then
			r0 = 0
			r1 = 0
			ret
		end

		// ep = entries + idx * 16
		ep = idx
		ep <<= 4
		t0 = mem64[sm + SlotMap.entries]
		ep += t0

		// Pop freelist head
		t0 = mem64[ep + SlotEntry.val]
		mem32[sm + SlotMap.free_head] = t0:32

		// Populate slot
		mem64[ep + SlotEntry.val] = val
		t0 = 1
		mem32[ep + SlotEntry.occupied] = t0:32

		t0:32 = mem32[sm + SlotMap.len]
		t0 += 1
		mem32[sm + SlotMap.len] = t0:32

		// handle = (gen << 32) | idx
		t1:32 = mem32[ep + SlotEntry.gen]
		t1 <<= 32
		t1 |= idx
		r0 := t1
		r1 = 1
		ret
	end

// get(arg0=sm, arg1=handle) -> (ret0=val, ret1=bool)
get:
	do
		let sm @ abi.arg0, handle @ abi.arg1
		let idx @ abi.arg2
		let gen @ abi.t0, ep @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if sm == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		gen = handle
		gen >>= 32
		if gen == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		idx:32 = handle:32
		ep:32 = mem32[sm + SlotMap.cap]
		if idx >=u ep then
			r0 = 0
			r1 = 0
			ret
		end

		ep = idx
		ep <<= 4
		idx = mem64[sm + SlotMap.entries]
		ep += idx

		idx:32 = mem32[ep + SlotEntry.occupied]
		if idx == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		idx:32 = mem32[ep + SlotEntry.gen]
		if idx ~= gen then
			r0 = 0
			r1 = 0
			ret
		end

		r0 = mem64[ep + SlotEntry.val]
		r1 = 1
		ret
	end

// remove(arg0=sm, arg1=handle) -> (ret0=old_val, ret1=bool)
remove:
	do
		let sm @ abi.arg0, handle @ abi.arg1
		let idx @ abi.arg2, old_val @ abi.arg3
		let gen @ abi.t0, ep @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if sm == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		gen = handle
		gen >>= 32
		if gen == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		idx:32 = handle:32
		ep:32 = mem32[sm + SlotMap.cap]
		if idx >=u ep then
			r0 = 0
			r1 = 0
			ret
		end

		ep = idx
		ep <<= 4
		old_val = mem64[sm + SlotMap.entries]
		ep += old_val

		old_val:32 = mem32[ep + SlotEntry.occupied]
		if old_val == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		old_val:32 = mem32[ep + SlotEntry.gen]
		if old_val ~= gen then
			r0 = 0
			r1 = 0
			ret
		end

		old_val = mem64[ep + SlotEntry.val]

		// Mark free and increment generation, wrapping 0xFFFFFFFF -> 1 (skip 0)
		gen:32 += 1
		if gen:32 == 0 then
			gen = 1
		end
		mem32[ep + SlotEntry.gen] = gen:32
		gen = 0
		mem32[ep + SlotEntry.occupied] = gen:32

		// Push idx onto freelist
		gen:32 = mem32[sm + SlotMap.free_head]
		mem64[ep + SlotEntry.val] = gen
		mem32[sm + SlotMap.free_head] = idx:32

		gen:32 = mem32[sm + SlotMap.len]
		gen -= 1
		mem32[sm + SlotMap.len] = gen:32

		r0 := old_val
		r1 = 1
		ret
	end

// contains(arg0=sm, arg1=handle) -> ret0=bool
contains:
	do
		let sm @ abi.arg0, handle @ abi.arg1
		let idx @ abi.arg2
		let gen @ abi.t0, ep @ abi.t1
		let r0 @ abi.ret0

		if sm == 0 then
			r0 = 0
			ret
		end

		gen = handle
		gen >>= 32
		if gen == 0 then
			r0 = 0
			ret
		end

		idx:32 = handle:32
		ep:32 = mem32[sm + SlotMap.cap]
		if idx >=u ep then
			r0 = 0
			ret
		end

		ep = idx
		ep <<= 4
		idx = mem64[sm + SlotMap.entries]
		ep += idx

		idx:32 = mem32[ep + SlotEntry.occupied]
		if idx == 0 then
			r0 = 0
			ret
		end
		idx:32 = mem32[ep + SlotEntry.gen]
		if idx ~= gen then
			r0 = 0
			ret
		end

		r0 = 1
		ret
	end

// len(arg0=sm) -> ret0=u32
len:
	do
		let sm @ abi.arg0
		let r0 @ abi.ret0

		if sm == 0 then
			r0 = 0
			ret
		end
		r0:32 = mem32[sm + SlotMap.len]
		ret
	end

// clear(arg0=sm) — invalidates all live handles by bumping their generations (skipping 0) and rebuilds freelist
clear:
	do
		let sm @ abi.arg0, cap @ abi.arg1, cur @ abi.arg2, i @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if sm == 0 then
			ret
		end
		cur = mem64[sm + SlotMap.entries]
		if cur == 0 then
			ret
		end
		cap:32 = mem32[sm + SlotMap.cap]
		i = 0
		while i <u cap do
			t0:32 = mem32[cur + SlotEntry.occupied]
			if t0 ~= 0 then
				t1:32 = mem32[cur + SlotEntry.gen]
				t1:32 += 1
				if t1:32 == 0 then
					t1 = 1
				end
				mem32[cur + SlotEntry.gen] = t1:32
				t0 = 0
				mem32[cur + SlotEntry.occupied] = t0:32
			end
			t0 = i
			t0 += 1
			if t0 == cap then
				movi @t0, NONE
			end
			mem64[cur + SlotEntry.val] = t0
			cur += SlotEntry.SIZE
			i += 1
		end

		t0 = 0
		mem32[sm + SlotMap.len] = t0:32
		mem32[sm + SlotMap.free_head] = t0:32
		ret
	end
end
