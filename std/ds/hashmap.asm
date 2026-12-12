// std/ds/hashmap.asm — Layer 1: Freestanding open-addressing u64->u64 HashMap
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), explicit caller-owned storage.
// Regions: text

module_version 1, 0, 0

EMPTY = 0
USED  = 1
TOMBSTONE  = 2

struct HmEntry, layout=c
	key:   u64
	val:   u64
	state: u64
end
assert HmEntry.SIZE == 24
assert HmEntry.key == 0
assert HmEntry.val == 8
assert HmEntry.state == 16

struct HashMap, layout=c
	entries:    u64
	cap_mask:   u64
	len:        u64
	tombstones: u64
end
assert HashMap.SIZE == 32
assert HashMap.entries == 0
assert HashMap.cap_mask == 8
assert HashMap.len == 16
assert HashMap.tombstones == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function hash_u64(k: u64): u64
contract hash_u64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function hash_bytes(ptr: *const u8, len: usize): u64
contract hash_bytes
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function init(hm: *HashMap, entries: *HmEntry, cap_pow2: usize): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function get(hm: *const HashMap, key: u64): (u64, bool)
contract get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function put(hm: *HashMap, key: u64, val: u64): (u64, bool)
contract put
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// hydro: function remove(hm: *HashMap, key: u64): (u64, bool)
contract remove
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function clear(hm: *HashMap)
contract clear
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function next_entry(hm: *const HashMap, cursor: *usize, out_key: *u64, out_val: *u64): bool
contract next_entry
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function rehash(hm: *HashMap, new_entries: *HmEntry, new_cap: usize): bool
contract rehash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// SplitMix64 finalizer for strong 64-bit integer mixing
hash_u64:
	do
		let k @ abi.arg0, z @ abi.ret0
		let tmp @ abi.t0, c @ abi.t1
		assert_distinct z, tmp
		assert_distinct z, c
		assert_distinct tmp, c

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

// 64-bit FNV-1a hash over [ptr, ptr + len)
hash_bytes:
	do
		let ptr @ abi.arg0, len @ abi.arg1
		let idx @ abi.arg2, b @ abi.arg3
		let h @ abi.t0, prime @ abi.t1
		let out @ abi.ret0
		assert_distinct ptr, h
		assert_distinct len, h
		assert_distinct ptr, prime
		assert_distinct len, prime

		movi @h, 0xcbf29ce484222325
		movi @prime, 0x100000001b3
		idx = 0
		while idx <u len do
			b = mem8[ptr + idx]
			h ~= b
			h *= prime
			idx += 1
		end
		out = h
		ret
	end

// Validate cap_pow2 >= 2 and power-of-2, zero entry states, initialize HashMap
init:
	do
		let hm @ abi.arg0, entries @ abi.arg1, cap @ abi.arg2
		let mask @ abi.arg3
		let cur @ abi.t0, rem @ abi.t1
		let out @ abi.ret0

		if hm == 0 then
			out = 0
			ret
		end
		if entries == 0 then
			out = 0
			ret
		end
		if cap <u 2 then
			out = 0
			ret
		end
		mask = cap
		mask -= 1
		cur = cap
		cur &= mask
		if cur ~= 0 then
			out = 0
			ret
		end

		cur = entries
		rem = cap
		cap = EMPTY
		while rem ~= 0 do
			mem64[cur + HmEntry.state] = cap
			cur += HmEntry.SIZE
			rem -= 1
		end

		mem64[hm + HashMap.entries] = entries
		mem64[hm + HashMap.cap_mask] = mask
		mem64[hm + HashMap.len] = cap
		mem64[hm + HashMap.tombstones] = cap
		out = 1
		ret
	end

// Lookup key in HashMap -> (val, 1) or (0, 0)
get:
	do
		let hm_in @ abi.arg0, key_in @ abi.arg1
		let hm @ abi.s0, key @ abi.s1, entries @ abi.s2, cap_mask @ abi.s3
		let ep @ abi.arg1, idx @ abi.arg2, rem @ abi.arg3
		let st @ abi.t0, tmp @ abi.t1
		let h_arg @ abi.arg0, h_ret @ abi.ret0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			hm = hm_in
			key = key_in
			entries = mem64[hm + HashMap.entries]
			cap_mask = mem64[hm + HashMap.cap_mask]

			h_arg = key
			invoke hash_u64

			idx = h_ret
			idx &= cap_mask
			rem = cap_mask
			rem += 1

			while rem ~= 0 do
				// ep = entries + idx * 24 (idx * 3 * 8)
				ep = idx
				ep <<= 1
				ep += idx
				ep <<= 3
				ep += entries

				st = mem64[ep + HmEntry.state]
				if st == EMPTY then
					r0 = 0
					r1 = 0
					break
				end
				if st == USED then
					tmp = mem64[ep + HmEntry.key]
					if tmp == key then
						r0 = mem64[ep + HmEntry.val]
						r1 = 1
						break
					end
				end
				idx += 1
				idx &= cap_mask
				rem -= 1
			end
			if rem == 0 then
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

// Insert or update (key, val) in HashMap, reusing first tombstone -> (old_val, 1) or (0, 0)
put:
	do
		let hm_in @ abi.arg0, key_in @ abi.arg1, val_in @ abi.arg2
		let hm @ abi.s0, key @ abi.s1, val @ abi.s2
		let entries @ abi.s3, first_tomb @ abi.s4
		let ep @ abi.arg1, idx @ abi.arg2, rem @ abi.arg3
		let st @ abi.t0, tmp @ abi.t1
		let h_arg @ abi.arg0, h_ret @ abi.ret0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cmask: u64), align 16
			hm = hm_in
			key = key_in
			val = val_in
			entries = mem64[hm + HashMap.entries]
			first_tomb = 0

			h_arg = key
			invoke hash_u64

			tmp = mem64[hm + HashMap.cap_mask]
			mem64[stack + frame.cmask] = tmp
			idx = h_ret
			idx &= tmp
			rem = tmp
			rem += 1

			while rem ~= 0 do
				ep = idx
				ep <<= 1
				ep += idx
				ep <<= 3
				ep += entries

				st = mem64[ep + HmEntry.state]
				if st == EMPTY then
					if first_tomb ~= 0 then
						mem64[first_tomb + HmEntry.key] = key
						mem64[first_tomb + HmEntry.val] = val
						tmp = USED
						mem64[first_tomb + HmEntry.state] = tmp
						tmp = mem64[hm + HashMap.len]
						tmp += 1
						mem64[hm + HashMap.len] = tmp
						tmp = mem64[hm + HashMap.tombstones]
						tmp -= 1
						mem64[hm + HashMap.tombstones] = tmp
					else
						mem64[ep + HmEntry.key] = key
						mem64[ep + HmEntry.val] = val
						tmp = USED
						mem64[ep + HmEntry.state] = tmp
						tmp = mem64[hm + HashMap.len]
						tmp += 1
						mem64[hm + HashMap.len] = tmp
					end
					r0 = 0
					r1 = 1
					break
				end
				if st == USED then
					tmp = mem64[ep + HmEntry.key]
					if tmp == key then
						tmp = mem64[ep + HmEntry.val]
						mem64[ep + HmEntry.val] = val
						r0 = tmp
						r1 = 1
						break
					end
				else
					// TOMBSTONE
					if first_tomb == 0 then
						first_tomb = ep
					end
				end
				idx += 1
				tmp = mem64[stack + frame.cmask]
				idx &= tmp
				rem -= 1
			end

			if rem == 0 then
				if first_tomb ~= 0 then
					mem64[first_tomb + HmEntry.key] = key
					mem64[first_tomb + HmEntry.val] = val
					tmp = USED
					mem64[first_tomb + HmEntry.state] = tmp
					tmp = mem64[hm + HashMap.len]
					tmp += 1
					mem64[hm + HashMap.len] = tmp
					tmp = mem64[hm + HashMap.tombstones]
					tmp -= 1
					mem64[hm + HashMap.tombstones] = tmp
					r0 = 0
					r1 = 1
				else
					r0 = 0
					r1 = 0
				end
			end
		end
		ret
	end

// Delete key from HashMap (marks TOMBSTONE) -> (old_val, 1) or (0, 0)
remove:
	do
		let hm_in @ abi.arg0, key_in @ abi.arg1
		let hm @ abi.s0, key @ abi.s1, entries @ abi.s2, cap_mask @ abi.s3
		let ep @ abi.arg1, idx @ abi.arg2, rem @ abi.arg3
		let st @ abi.t0, tmp @ abi.t1
		let h_arg @ abi.arg0, h_ret @ abi.ret0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			hm = hm_in
			key = key_in
			entries = mem64[hm + HashMap.entries]
			cap_mask = mem64[hm + HashMap.cap_mask]

			h_arg = key
			invoke hash_u64

			idx = h_ret
			idx &= cap_mask
			rem = cap_mask
			rem += 1

			while rem ~= 0 do
				ep = idx
				ep <<= 1
				ep += idx
				ep <<= 3
				ep += entries

				st = mem64[ep + HmEntry.state]
				if st == EMPTY then
					r0 = 0
					r1 = 0
					break
				end
				if st == USED then
					tmp = mem64[ep + HmEntry.key]
					if tmp == key then
						r0 = mem64[ep + HmEntry.val]
						tmp = TOMBSTONE
						mem64[ep + HmEntry.state] = tmp
						tmp = mem64[hm + HashMap.len]
						tmp -= 1
						mem64[hm + HashMap.len] = tmp
						tmp = mem64[hm + HashMap.tombstones]
						tmp += 1
						mem64[hm + HashMap.tombstones] = tmp
						r1 = 1
						break
					end
				end
				idx += 1
				idx &= cap_mask
				rem -= 1
			end
			if rem == 0 then
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

// Reset all entries to EMPTY and zero len & tombstones
clear:
	do
		let hm @ abi.arg0, zero @ abi.arg1
		let cur @ abi.t0, rem @ abi.t1

		if hm == 0 then
			ret
		end
		cur = mem64[hm + HashMap.entries]
		if cur == 0 then
			ret
		end
		rem = mem64[hm + HashMap.cap_mask]
		rem += 1
		zero = EMPTY
		while rem ~= 0 do
			mem64[cur + HmEntry.state] = zero
			cur += HmEntry.SIZE
			rem -= 1
		end
		mem64[hm + HashMap.len] = zero
		mem64[hm + HashMap.tombstones] = zero
		ret
	end

// Cursor iteration over USED entries -> 1 if entry written, 0 if exhausted
next_entry:
	do
		let hm @ abi.arg0, cursor @ abi.arg1, out_key @ abi.arg2, out_val @ abi.arg3
		let idx @ abi.s0, cap @ abi.s1, entries @ abi.s2
		let ep @ abi.t0, st @ abi.t1
		let r0 @ abi.ret0

		if hm == 0 then
			r0 = 0
			ret
		end
		if cursor == 0 then
			r0 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			entries = mem64[hm + HashMap.entries]
			if entries == 0 then
				r0 = 0
			else
				cap = mem64[hm + HashMap.cap_mask]
				cap += 1
				idx = mem64[cursor]
				r0 = 0

				while idx <u cap do
					ep = idx
					ep <<= 1
					ep += idx
					ep <<= 3
					ep += entries
					st = mem64[ep + HmEntry.state]
					idx += 1
					if st == USED then
						if out_key ~= 0 then
							st = mem64[ep + HmEntry.key]
							mem64[out_key] = st
						end
						if out_val ~= 0 then
							st = mem64[ep + HmEntry.val]
							mem64[out_val] = st
						end
						mem64[cursor] = idx
						r0 = 1
						break
					end
				end
				if r0 == 0 then
					mem64[cursor] = cap
				end
			end
		end
		ret
	end

// Rehash HashMap into caller-supplied power-of-2 new_entries[new_cap] -> 1 on success, 0 on error
rehash:
	do
		let hm_in @ abi.arg0, new_ent_in @ abi.arg1, new_cap_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let hm @ abi.s0, old_cur @ abi.s1, old_rem @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if hm_in == 0 then
			r0 = 0
			ret
		end
		if new_ent_in == 0 then
			r0 = 0
			ret
		end
		if new_cap_in <u 2 then
			r0 = 0
			ret
		end
		t0 = new_cap_in
		t0 -= 1
		t1 = new_cap_in
		t1 &= t0
		if t1 ~= 0 then
			r0 = 0
			ret
		end
		t1 = mem64[hm_in + HashMap.len]
		if new_cap_in <u t1 then
			r0 = 0
			ret
		end
		t0 = mem64[hm_in + HashMap.entries]
		if t0 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			hm = hm_in
			old_cur = t0
			old_rem = mem64[hm + HashMap.cap_mask]
			old_rem += 1

			// Reject overlapping [new_ent, new_end) and [old_cur, old_end) before mutating new_ent
			// old_end = old_cur + old_rem * 24; new_end = new_ent_in + new_cap_in * 24
			t0 = old_rem
			t0 <<= 1
			t0 += old_rem
			t0 <<= 3
			t0 += old_cur

			t1 = new_cap_in
			t1 <<= 1
			t1 += new_cap_in
			t1 <<= 3
			t1 += new_ent_in

			if t0 <u old_cur then
				r0 = 0
			elseif t1 <u new_ent_in then
				r0 = 0
			elseif new_ent_in <u t0 then
				if old_cur <u t1 then
					r0 = 0
				else
					// Non-overlapping: initialize new table via init(hm, new_ent_in, new_cap_in)
					invoke init
					while old_rem ~= 0 do
						t0 = mem64[old_cur + HmEntry.state]
						if t0 == USED then
							a0 = hm
							a1 = mem64[old_cur + HmEntry.key]
							a2 = mem64[old_cur + HmEntry.val]
							invoke put // advise:ignore alias-clobber
						end
						old_cur += HmEntry.SIZE
						old_rem -= 1
					end
					r0 = 1
				end
			else
				// Non-overlapping: initialize new table via init(hm, new_ent_in, new_cap_in)
				invoke init
				while old_rem ~= 0 do
					t0 = mem64[old_cur + HmEntry.state]
					if t0 == USED then
						a0 = hm
						a1 = mem64[old_cur + HmEntry.key]
						a2 = mem64[old_cur + HmEntry.val]
						invoke put // advise:ignore alias-clobber
					end
					old_cur += HmEntry.SIZE
					old_rem -= 1
				end
				r0 = 1
			end
		end
		ret
	end
end
