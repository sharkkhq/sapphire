// std/ds/omap.asm — Layer 1: Freestanding Insertion-Ordered Open-Addressed Hash Map (u64 -> u64)
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 canonical ABIs (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64).
// Regions: text
//
// Design:
//   - Contiguous OMapEntry[cap] array preserving exact insertion order.
//   - Power-of-2 open-addressed u32[cap] index table storing entry indices, OMAP_EMPTY, or OMAP_TOMBSTONE.
//   - Murmur3 64-bit finalizer (fmix64) prevents clustering on sequential integer keys.
//   - Supports both caller-owned fixed buffers (omap_init, with automatic in-place compaction) and
//     pluggable allocator hooks (omap_init_alloc / omap_destroy, with automatic 2x dynamic growth).

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

EMPTY     = 0xFFFFFFFF
TOMBSTONE = 0xFFFFFFFE

struct OMapEntry, layout=c
	key:   u64 // +0
	val:   u64 // +8
	state: u64 // +16  0 = deleted, 1 = live
end
assert OMapEntry.SIZE == 24
assert OMapEntry.ALIGN == 8
assert OMapEntry.key == 0
assert OMapEntry.val == 8
assert OMapEntry.state == 16

struct OMapHooks, layout=c
	ctx:      u64 // +0   opaque context passed to alloc_fn / free_fn
	alloc_fn: u64 // +8   fn(ctx: *u8, size: usize) -> *u8
	free_fn:  u64 // +16  fn(ctx: *u8, ptr: *u8, size: usize)
end
assert OMapHooks.SIZE == 24
assert OMapHooks.ALIGN == 8
assert OMapHooks.ctx == 0
assert OMapHooks.alloc_fn == 8
assert OMapHooks.free_fn == 16

struct OMap, layout=c
	entries:     u64 // +0   *OMapEntry[cap]
	index:       u64 // +8   *u32[cap]
	cap:         u64 // +16  power-of-2 capacity (>= 2, <= 0x7FFFFFFF)
	len:         u64 // +24  live entry count
	entry_count: u64 // +32  append cursor in entries (<= cap)
	tombstones:  u64 // +40  tombstone count in index
	hook_ctx:    u64 // +48  opaque callback context
	alloc_fn:    u64 // +56  optional growth allocator callback (0 = fixed buffer)
	free_fn:     u64 // +64  optional free callback
end
assert OMap.SIZE == 72
assert OMap.ALIGN == 8
assert OMap.entries == 0
assert OMap.index == 8
assert OMap.cap == 16
assert OMap.len == 24
assert OMap.entry_count == 32
assert OMap.tombstones == 40
assert OMap.hook_ctx == 48
assert OMap.alloc_fn == 56
assert OMap.free_fn == 64

// ============================================================================
// Callback & Routine Contracts (Unified Portable 6-ABI)
// ============================================================================

contract _cb_omap_alloc
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _cb_omap_free
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		contract _omap_rebuild_index
			inputs    abi.arg0
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
			stack_max 112
			stack_net 0
		end

		contract _omap_compact_inplace
			inputs    abi.arg0
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
			stack_max 192
			stack_net 0
		end

		contract _omap_grow
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function omap_hash_u64(key: u64): u64
		contract omap_hash_u64
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function omap_init(map: *OMap, entries: *OMapEntry, index: *u32, cap_pow2: usize): bool
		contract omap_init
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function omap_init_alloc(map: *OMap, initial_cap: usize, hooks: *const OMapHooks): bool
		contract omap_init_alloc
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function omap_destroy(map: *OMap)
		contract omap_destroy
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function omap_clear(map: *OMap)
		contract omap_clear
			inputs    abi.arg0
			outputs   none
			clobbers  abi.arg1, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function omap_len(map: *const OMap): usize
		contract omap_len
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		// hydro: function omap_get(map: *const OMap, key: u64): (u64, bool)
		contract omap_get
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0, abi.ret1
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
			stack_max 112
			stack_net 0
		end

		// hydro: function omap_set(map: *OMap, key: u64, val: u64): bool
		contract omap_set
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function omap_del(map: *OMap, key: u64): bool
		contract omap_del
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
			stack_max 112
			stack_net 0
		end

		// hydro: function omap_iter_next(map: *const OMap, cursor: *usize, out_key: *u64, out_val: *u64): bool
		contract omap_iter_next
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 64
			stack_net 0
		end

		// ============================================================================
		// Code Region
		// ============================================================================

		region text, align=16

		// Murmur3 64-bit finalizer (fmix64) for strong avalanche on sequential integer keys.
		omap_hash_u64: // advise:ignore prefix-stutter
			do
				let k @ abi.arg0, h @ abi.ret0
				let tmp @ abi.t0, c @ abi.t1

				h := k
				tmp = h
				tmp >>= 33
				h ~= tmp
				movi @c, 0xff51afd7ed558ccd
				h *= c
				tmp = h
				tmp >>= 33
				h ~= tmp
				movi @c, 0xc4ceb9fe1a85ec53
				h *= c
				tmp = h
				tmp >>= 33
				h ~= tmp
				ret
			end

		// Rebuild index table from entries[0..entry_count), clearing all tombstones.
		_omap_rebuild_index:
			do
				let m_in @ abi.arg0
				let m @ abi.s0, entries @ abi.s1, idx_tbl @ abi.s2, mask @ abi.s3, i @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					m       := m_in
					entries = mem64[m + OMap.entries]
					idx_tbl = mem64[m + OMap.index]
					mask    = mem64[m + OMap.cap]

					// Fill index table with EMPTY
					i = 0
					movi @t0, EMPTY
					while i <u mask do
						t1 = i
						t1 <<= 2
						t1 += idx_tbl
						mem32[t1] = t0:32
						i += 1
					end

					t0 = 0
					mem64[m + OMap.tombstones] = t0
					mask -= 1

					// Re-insert every live entry
					i = 0
					while i <=u mask do
						t1 = mem64[m + OMap.entry_count]
						if i >=u t1 then
							break
						end
						// entry offset = i * 24 = (i * 3) << 3
						t0 = i
						t0 <<= 1
						t0 += i
						t0 <<= 3
						t0 += entries
						t1 = mem64[t0 + OMapEntry.state]
						if t1 ~= 0 then
							a0 = mem64[t0 + OMapEntry.key]
							invoke omap_hash_u64
							t0 = r0
							t0 &= mask
							while t0 <=u mask do
								t1 = t0
								t1 <<= 2
								t1 += idx_tbl
								a0 = mem32[t1]
								movi @a1, EMPTY
								if a0 == a1 then
									mem32[t1] = i:32
									break
								end
								t0 += 1
								t0 &= mask
							end
						end
						i += 1
					end
				end
				ret
			end

		// Compact live entries in-place preserving insertion order, then rebuild index table.
		_omap_compact_inplace:
			do
				let m_in @ abi.arg0
				let m @ abi.s0, entries @ abi.s1, r_idx @ abi.s2, w_idx @ abi.s3, cnt @ abi.s4
				let a0 @ abi.arg0
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					m       := m_in
					entries = mem64[m + OMap.entries]
					cnt     = mem64[m + OMap.entry_count]
					r_idx   = 0
					w_idx   = 0

					while r_idx <u cnt do
						// src = entries + r_idx * 24
						t0 = r_idx
						t0 <<= 1
						t0 += r_idx
						t0 <<= 3
						t0 += entries
						t1 = mem64[t0 + OMapEntry.state]
						if t1 ~= 0 then
							if w_idx ~= r_idx then
								// dst = entries + w_idx * 24
								a0 = w_idx
								a0 <<= 1
								a0 += w_idx
								a0 <<= 3
								a0 += entries
								t1 = mem64[t0 + OMapEntry.key]
								mem64[a0 + OMapEntry.key] = t1
								t1 = mem64[t0 + OMapEntry.val]
								mem64[a0 + OMapEntry.val] = t1
								t1 = 1
								mem64[a0 + OMapEntry.state] = t1
							end
							w_idx += 1
						end
						r_idx += 1
					end

					mem64[m + OMap.entry_count] = w_idx
					a0 := m
					invoke _omap_rebuild_index
				end
				ret
			end

		// Double capacity using alloc_fn / free_fn callbacks, compacting live entries in insertion order.
		// Returns 1 on success, 0 on OOM / overflow.
		_omap_grow:
			do
				let m_in @ abi.arg0
				let m @ abi.s0, new_cap @ abi.s1, new_ent @ abi.s2, new_idx @ abi.s3, i @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_ent: u64, old_idx: u64, old_cap: u64, w_idx: u64), align 16
					m := m_in
					t0 = mem64[m + OMap.alloc_fn]
					if t0 == 0 then
						r0 = 0
						goto .done
					end

					t1 = mem64[m + OMap.cap]
					mem64[stack + frame.old_cap] = t1
					new_cap = t1
					new_cap <<= 1
					movi @a0, 0x40000000
					if new_cap >u a0 then
						r0 = 0
						goto .done
					end

					// Allocate new entries: new_cap * 24
					a0 = mem64[m + OMap.hook_ctx]
					a1 = new_cap
					a1 <<= 1
					a1 += new_cap
					a1 <<= 3
					invoke_ind @t0 // advise:contract _cb_omap_alloc
					new_ent := r0
					if new_ent == 0 then
						r0 = 0
						goto .done
					end

					// Allocate new index: new_cap * 4
					t0 = mem64[m + OMap.alloc_fn]
					a0 = mem64[m + OMap.hook_ctx]
					a1 = new_cap
					a1 <<= 2
					invoke_ind @t0 // advise:contract _cb_omap_alloc
					new_idx := r0
					if new_idx == 0 then
						t0 = mem64[m + OMap.free_fn]
						if t0 ~= 0 then
							a0 = mem64[m + OMap.hook_ctx]
							a1 := new_ent
							a2 = new_cap
							a2 <<= 1
							a2 += new_cap
							a2 <<= 3
							invoke_ind @t0 // advise:contract _cb_omap_free
						end
						r0 = 0
						goto .done
					end

					// Save old buffers
					t0 = mem64[m + OMap.entries]
					mem64[stack + frame.old_ent] = t0
					t1 = mem64[m + OMap.index]
					mem64[stack + frame.old_idx] = t1

					// Copy live entries in insertion order into new_ent
					i = 0
					a1 = 0
					a2 = mem64[m + OMap.entry_count]
					while i <u a2 do
						t0 = i
						t0 <<= 1
						t0 += i
						t0 <<= 3
						t1 = mem64[stack + frame.old_ent]
						t0 += t1
						t1 = mem64[t0 + OMapEntry.state]
						if t1 ~= 0 then
							a0 = a1
							a0 <<= 1
							a0 += a1
							a0 <<= 3
							a0 += new_ent
							t1 = mem64[t0 + OMapEntry.key]
							mem64[a0 + OMapEntry.key] = t1
							t1 = mem64[t0 + OMapEntry.val]
							mem64[a0 + OMapEntry.val] = t1
							t1 = 1
							mem64[a0 + OMapEntry.state] = t1
							a1 += 1
						end
						i += 1
					end
					mem64[stack + frame.w_idx] = a1

					// Install new buffers
					mem64[m + OMap.entries] = new_ent
					mem64[m + OMap.index] = new_idx
					mem64[m + OMap.cap] = new_cap
					mem64[m + OMap.entry_count] = a1

					a0 := m
					invoke _omap_rebuild_index

					// Free old buffers if free_fn != 0
					t0 = mem64[m + OMap.free_fn]
					if t0 ~= 0 then
						a0 = mem64[m + OMap.hook_ctx]
						a1 = mem64[stack + frame.old_ent]
						a2 = mem64[stack + frame.old_cap]
						t1 = a2
						a2 <<= 1
						a2 += t1
						a2 <<= 3
						invoke_ind @t0 // advise:contract _cb_omap_free

						t0 = mem64[m + OMap.free_fn]
						a0 = mem64[m + OMap.hook_ctx]
						a1 = mem64[stack + frame.old_idx]
						a2 = mem64[stack + frame.old_cap]
						a2 <<= 2
						invoke_ind @t0 // advise:contract _cb_omap_free
					end

					r0 = 1
					.done:
				end
				ret
			end

		// Initialize OMap with caller-owned backing buffers (entries: OMapEntry[cap], index: u32[cap]).
		// cap_pow2 must be a power of 2 in [2, 0x40000000]. Returns true on success.
		omap_init: // advise:ignore prefix-stutter
			do
				let m @ abi.arg0, entries @ abi.arg1, idx_tbl @ abi.arg2, cap @ abi.arg3
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if m == 0 then
					r0 = 0
					ret
				end
				if entries == 0 then
					r0 = 0
					ret
				end
				if idx_tbl == 0 then
					r0 = 0
					ret
				end
				if cap <u 2 then
					r0 = 0
					ret
				end
				movi @t0, 0x40000000
				if cap >u t0 then
					r0 = 0
					ret
				end
				// Power-of-2 check: (cap & (cap - 1)) == 0
				t0 = cap
				t0 -= 1
				t0 &= cap
				if t0 ~= 0 then
					r0 = 0
					ret
				end

				mem64[m + OMap.entries] = entries
				mem64[m + OMap.index] = idx_tbl
				mem64[m + OMap.cap] = cap
				t0 = 0
				mem64[m + OMap.len] = t0
				mem64[m + OMap.entry_count] = t0
				mem64[m + OMap.tombstones] = t0
				mem64[m + OMap.hook_ctx] = t0
				mem64[m + OMap.alloc_fn] = t0
				mem64[m + OMap.free_fn] = t0

				// Initialize index slots to EMPTY
				t0 = 0
				movi @t1, EMPTY
				while t0 <u cap do
					mem32[idx_tbl + t0 * 4] = t1:32
					t0 += 1
				end

				r0 = 1
				ret
			end

		// Initialize OMap with dynamic growth using pluggable alloc_fn / free_fn hooks.
		omap_init_alloc: // advise:ignore prefix-stutter
			do
				let m_in @ abi.arg0, cap_in @ abi.arg1, hooks_in @ abi.arg2
				let m @ abi.s0, cap @ abi.s1, hooks @ abi.s2, ent @ abi.s3, idx_tbl @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if m_in == 0 then
					r0 = 0
					ret
				end
				if hooks_in == 0 then
					r0 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					m     := m_in
					hooks := hooks_in

					t0 = mem64[hooks + OMapHooks.alloc_fn]
					if t0 == 0 then
						r0 = 0
						goto .done
					end

					// Round initial_cap up to next power of 2 >= 8
					cap = 8
					while cap <u cap_in do
						movi @t1, 0x40000000
						if cap >=u t1 then
							r0 = 0
							goto .done
						end
						cap <<= 1
					end

					// Allocate entries (cap * 24)
					a0 = mem64[hooks + OMapHooks.ctx]
					a1 = cap
					a1 <<= 1
					a1 += cap
					a1 <<= 3
					invoke_ind @t0 // advise:contract _cb_omap_alloc
					ent := r0
					if ent == 0 then
						r0 = 0
						goto .done
					end

					// Allocate index (cap * 4)
					t0 = mem64[hooks + OMapHooks.alloc_fn]
					a0 = mem64[hooks + OMapHooks.ctx]
					a1 = cap
					a1 <<= 2
					invoke_ind @t0 // advise:contract _cb_omap_alloc
					idx_tbl := r0
					if idx_tbl == 0 then
						t0 = mem64[hooks + OMapHooks.free_fn]
						if t0 ~= 0 then
							a0 = mem64[hooks + OMapHooks.ctx]
							a1 := ent
							a2 = cap
							a2 <<= 1
							a2 += cap
							a2 <<= 3
							invoke_ind @t0 // advise:contract _cb_omap_free
						end
						r0 = 0
						goto .done
					end

					a0 := m
					a1 := ent
					a2 := idx_tbl
					a3 := cap
					invoke omap_init
					if r0 == 0 then
						goto .done
					end

					t0 = mem64[hooks + OMapHooks.ctx]
					mem64[m + OMap.hook_ctx] = t0
					t0 = mem64[hooks + OMapHooks.alloc_fn]
					mem64[m + OMap.alloc_fn] = t0
					t0 = mem64[hooks + OMapHooks.free_fn]
					mem64[m + OMap.free_fn] = t0
					r0 = 1
					.done:
				end
				ret
			end

		// Free dynamically allocated buffers (if free_fn != 0) and zero OMap.
		omap_destroy: // advise:ignore prefix-stutter
			do
				let m_in @ abi.arg0
				let m @ abi.s0, free_fn @ abi.s1, cap @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let t0 @ abi.t0, t1 @ abi.t1

				if m_in == 0 then
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					m       := m_in
					free_fn = mem64[m + OMap.free_fn]
					cap     = mem64[m + OMap.cap]

					if free_fn ~= 0 then
						if cap ~= 0 then
							a1 = mem64[m + OMap.entries]
							if a1 ~= 0 then
								a0 = mem64[m + OMap.hook_ctx]
								a2 = cap
								a2 <<= 1
								a2 += cap
								a2 <<= 3
								invoke_ind @free_fn // advise:contract _cb_omap_free
							end
							a1 = mem64[m + OMap.index]
							if a1 ~= 0 then
								a0 = mem64[m + OMap.hook_ctx]
								a2 = cap
								a2 <<= 2
								invoke_ind @free_fn // advise:contract _cb_omap_free
							end
						end
					end

					t0 = 0
					t1 = 0
					while t0 <u OMap.SIZE do
						a0 = m
						a0 += t0
						mem64[a0] = t1
						t0 += 8
					end
				end
				ret
			end

		// Clear all entries and reset index table to EMPTY.
		omap_clear: // advise:ignore prefix-stutter
			do
				let m @ abi.arg0, idx_tbl @ abi.arg1
				let t0 @ abi.t0, t1 @ abi.t1

				if m == 0 then
					ret
				end
				t0 = 0
				mem64[m + OMap.len] = t0
				mem64[m + OMap.entry_count] = t0
				mem64[m + OMap.tombstones] = t0

				idx_tbl = mem64[m + OMap.index]
				if idx_tbl == 0 then
					ret
				end
				t1 = mem64[m + OMap.cap]
				while t0 <u t1 do
					movi @t1, EMPTY
					mem32[idx_tbl + t0 * 4] = t1:32
					t1 = mem64[m + OMap.cap]
					t0 += 1
				end
				ret
			end

		// Return live entry count.
		omap_len: // advise:ignore prefix-stutter
			do
				let m @ abi.arg0, r0 @ abi.ret0
				if m == 0 then
					r0 = 0
					ret
				end
				r0 = mem64[m + OMap.len]
				ret
			end

		// Lookup key in OMap. Returns (val, 1) if found, or (0, 0) if absent.
		omap_get: // advise:ignore prefix-stutter
			do
				let m_in @ abi.arg0, k_in @ abi.arg1
				let m @ abi.s0, k @ abi.s1, mask @ abi.s2, slot @ abi.s3, probes @ abi.s4
				let a0 @ abi.arg0
				let r0 @ abi.ret0, r1 @ abi.ret1
				let t0 @ abi.t0, t1 @ abi.t1

				if m_in == 0 then
					r0 = 0
					r1 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					m := m_in
					k := k_in

					t0 = mem64[m + OMap.len]
					if t0 == 0 then
						r0 = 0
						r1 = 0
						goto .done
					end

					mask = mem64[m + OMap.cap]
					if mask == 0 then
						r0 = 0
						r1 = 0
						goto .done
					end
					mask -= 1

					a0 := k
					invoke omap_hash_u64
					slot = r0
					slot &= mask
					probes = 0

					while probes <=u mask do
						t0 = mem64[m + OMap.index]
						t1 = slot
						t1 <<= 2
						t1 += t0
						t0 = mem32[t1]

						movi @t1, EMPTY
						if t0 == t1 then
							r0 = 0
							r1 = 0
							goto .done
						end

						movi @t1, TOMBSTONE
						if t0 ~= t1 then
							// entry = entries + t0 * 24
							t1 = t0
							t1 <<= 1
							t1 += t0
							t1 <<= 3
							a0 = mem64[m + OMap.entries]
							t1 += a0
							a0 = mem64[t1 + OMapEntry.key]
							if a0 == k then
								r0 = mem64[t1 + OMapEntry.val]
								r1 = 1
								goto .done
							end
						end

						slot += 1
						slot &= mask
						probes += 1
					end

					r0 = 0
					r1 = 0
					.done:
				end
				ret
			end

		// Insert or update (key, val) preserving insertion order.
		// Automatically compacts tombstones or grows 2x (if alloc_fn != 0). Returns true on success.
		omap_set: // advise:ignore prefix-stutter
			do
				let m_in @ abi.arg0, k_in @ abi.arg1, v_in @ abi.arg2
				let m @ abi.s0, k @ abi.s1, v @ abi.s2, mask @ abi.s3, slot @ abi.s4
				let a0 @ abi.arg0
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if m_in == 0 then
					r0 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(first_tomb: u64, probes: u64), align 16
					m := m_in
					k := k_in
					v := v_in

					mask = mem64[m + OMap.cap]
					if mask == 0 then
						r0 = 0
						goto .done
					end

					// If dynamic allocator is available, check 75% load threshold before probing
					t0 = mem64[m + OMap.alloc_fn]
					if t0 ~= 0 then
						// Check (len + tombstones + 1) * 4 > cap * 3  OR  entry_count >= cap
						t0 = mem64[m + OMap.len]
						t1 = mem64[m + OMap.tombstones]
						t0 += t1
						t0 += 1
						t0 <<= 2
						t1 = mask
						t1 <<= 1
						t1 += mask
						a0 = mem64[m + OMap.entry_count]
						if t0 >u t1 then
							// If live count is low (< cap/2), compact in-place instead of growing
							t0 = mem64[m + OMap.len]
							t0 <<= 1
							if t0 <u mask then
								a0 := m
								invoke _omap_compact_inplace
							else
								a0 := m
								invoke _omap_grow
								if r0 == 0 then
									goto .done
								end
							end
						elseif a0 >=u mask then
							t0 = mem64[m + OMap.len]
							t0 <<= 1
							if t0 <u mask then
								a0 := m
								invoke _omap_compact_inplace
							else
								a0 := m
								invoke _omap_grow
								if r0 == 0 then
									goto .done
								end
							end
						end
					else
						// Fixed-buffer mode: if entry_count == cap but len < cap, compact in-place
						t0 = mem64[m + OMap.entry_count]
						if t0 >=u mask then
							t1 = mem64[m + OMap.len]
							if t1 <u mask then
								a0 := m
								invoke _omap_compact_inplace
							end
						end
					end

					mask = mem64[m + OMap.cap]
					mask -= 1

					a0 := k
					invoke omap_hash_u64
					slot = r0
					slot &= mask

					movi @t0, EMPTY
					mem64[stack + frame.first_tomb] = t0
					t0 = 0
					mem64[stack + frame.probes] = t0

					while t0 <=u mask do
						t0 = mem64[m + OMap.index]
						t1 = slot
						t1 <<= 2
						t1 += t0
						t0 = mem32[t1]

						movi @t1, EMPTY
						if t0 == t1 then
							// Key absent; insert new entry
							t0 = mem64[m + OMap.entry_count]
							t1 = mem64[m + OMap.cap]
							if t0 >=u t1 then
								r0 = 0
								goto .done
							end

							// Write OMapEntry at entries[entry_count]
							t1 = t0
							t1 <<= 1
							t1 += t0
							t1 <<= 3
							a0 = mem64[m + OMap.entries]
							t1 += a0
							mem64[t1 + OMapEntry.key] = k
							mem64[t1 + OMapEntry.val] = v
							a0 = 1
							mem64[t1 + OMapEntry.state] = a0

							// Choose first tombstone if encountered, else current empty slot
							a0 = mem64[stack + frame.first_tomb]
							movi @t1, EMPTY
							if a0 ~= t1 then
								slot := a0
								t1 = mem64[m + OMap.tombstones]
								t1 -= 1
								mem64[m + OMap.tombstones] = t1
							end

							t1 = slot
							t1 <<= 2
							a0 = mem64[m + OMap.index]
							t1 += a0
							mem32[t1] = t0:32

							t0 += 1
							mem64[m + OMap.entry_count] = t0
							t1 = mem64[m + OMap.len]
							t1 += 1
							mem64[m + OMap.len] = t1
							r0 = 1
							goto .done
						end

						movi @t1, TOMBSTONE
						if t0 == t1 then
							t0 = mem64[stack + frame.first_tomb]
							movi @t1, EMPTY
							if t0 == t1 then
								mem64[stack + frame.first_tomb] = slot
							end
						else
							// Check existing key
							t1 = t0
							t1 <<= 1
							t1 += t0
							t1 <<= 3
							a0 = mem64[m + OMap.entries]
							t1 += a0
							a0 = mem64[t1 + OMapEntry.key]
							if a0 == k then
								mem64[t1 + OMapEntry.val] = v
								r0 = 1
								goto .done
							end
						end

						slot += 1
						slot &= mask
						t0 = mem64[stack + frame.probes]
						t0 += 1
						mem64[stack + frame.probes] = t0
					end

					// Table had no EMPTY slot (all live or tombstones); if a tombstone was found and space exists, insert there
					a0 = mem64[stack + frame.first_tomb]
					movi @t1, EMPTY
					if a0 ~= t1 then
						t0 = mem64[m + OMap.entry_count]
						t1 = mem64[m + OMap.cap]
						if t0 <u t1 then
							t1 = t0
							t1 <<= 1
							t1 += t0
							t1 <<= 3
							slot = mem64[m + OMap.entries]
							t1 += slot
							mem64[t1 + OMapEntry.key] = k
							mem64[t1 + OMapEntry.val] = v
							slot = 1
							mem64[t1 + OMapEntry.state] = slot

							t1 = a0
							t1 <<= 2
							slot = mem64[m + OMap.index]
							t1 += slot
							mem32[t1] = t0:32

							t0 += 1
							mem64[m + OMap.entry_count] = t0
							t1 = mem64[m + OMap.len]
							t1 += 1
							mem64[m + OMap.len] = t1
							t1 = mem64[m + OMap.tombstones]
							t1 -= 1
							mem64[m + OMap.tombstones] = t1
							r0 = 1
							goto .done
						end
					end

					r0 = 0
					.done:
				end
				ret
			end

		// Delete key from OMap. Returns true if removed, false if not present.
		omap_del: // advise:ignore prefix-stutter, c-ism-naming
			do
				let m_in @ abi.arg0, k_in @ abi.arg1
				let m @ abi.s0, k @ abi.s1, mask @ abi.s2, slot @ abi.s3, probes @ abi.s4
				let a0 @ abi.arg0
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if m_in == 0 then
					r0 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					m := m_in
					k := k_in

					t0 = mem64[m + OMap.len]
					if t0 == 0 then
						r0 = 0
						goto .done
					end

					mask = mem64[m + OMap.cap]
					if mask == 0 then
						r0 = 0
						goto .done
					end
					mask -= 1

					a0 := k
					invoke omap_hash_u64
					slot = r0
					slot &= mask
					probes = 0

					while probes <=u mask do
						t0 = mem64[m + OMap.index]
						t1 = slot
						t1 <<= 2
						t1 += t0
						t0 = mem32[t1]

						movi @t1, EMPTY
						if t0 == t1 then
							r0 = 0
							goto .done
						end

						movi @t1, TOMBSTONE
						if t0 ~= t1 then
							t1 = t0
							t1 <<= 1
							t1 += t0
							t1 <<= 3
							a0 = mem64[m + OMap.entries]
							t1 += a0
							a0 = mem64[t1 + OMapEntry.key]
							if a0 == k then
								// Mark entry deleted
								a0 = 0
								mem64[t1 + OMapEntry.state] = a0

								// Mark index slot TOMBSTONE
								t1 = slot
								t1 <<= 2
								a0 = mem64[m + OMap.index]
								t1 += a0
								movi @a0, TOMBSTONE
								mem32[t1] = a0:32

								t0 = mem64[m + OMap.len]
								t0 -= 1
								mem64[m + OMap.len] = t0
								t0 = mem64[m + OMap.tombstones]
								t0 += 1
								mem64[m + OMap.tombstones] = t0
								r0 = 1
								goto .done
							end
						end

						slot += 1
						slot &= mask
						probes += 1
					end

					r0 = 0
					.done:
				end
				ret
			end

		// Iterate live entries in exact insertion order.
		// Reads *cursor, skips deleted entries, writes *out_key and *out_val, advances *cursor, returns true.
		// Returns false when no more entries remain.
		omap_iter_next: // advise:ignore prefix-stutter
			do
				let m @ abi.arg0, cur_p @ abi.arg1, out_k @ abi.arg2, out_v @ abi.arg3
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let idx @ abi.s0, cnt @ abi.s1, ent @ abi.s2

				if m == 0 then
					r0 = 0
					ret
				end
				if cur_p == 0 then
					r0 = 0
					ret
				end

				frame save abi.s0, abi.s1, abi.s2, align 16
					idx = mem64[cur_p]
					cnt = mem64[m + OMap.entry_count]
					ent = mem64[m + OMap.entries]

					while idx <u cnt do
						t0 = idx
						t0 <<= 1
						t0 += idx
						t0 <<= 3
						t0 += ent
						t1 = mem64[t0 + OMapEntry.state]
						if t1 ~= 0 then
							if out_k ~= 0 then
								t1 = mem64[t0 + OMapEntry.key]
								mem64[out_k] = t1
							end
							if out_v ~= 0 then
								t1 = mem64[t0 + OMapEntry.val]
								mem64[out_v] = t1
							end
							idx += 1
							mem64[cur_p] = idx
							r0 = 1
							goto .done
						end
						idx += 1
					end

					mem64[cur_p] = idx
					r0 = 0
					.done:
				end
				ret
			end

		end
