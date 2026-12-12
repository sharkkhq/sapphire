// std/ds/interner.asm — Layer 1: Freestanding Arena-Backed String Interner
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), explicit caller-owned scratch storage.
// Regions: text

module_version 1, 0, 0

struct InternEntry, layout=c
	hash:   u64     // +0  64-bit FNV-1a hash
	offset: u64     // +8  byte offset in arena
	len:    u64     // +16 byte length (excluding trailing NUL)
end
assert InternEntry.SIZE == 24
assert InternEntry.ALIGN == 8
assert InternEntry.hash == 0
assert InternEntry.offset == 8
assert InternEntry.len == 16

struct StringInterner, layout=c
	buckets:     u64    // +0  *u32[bucket_cap] (0 = empty, id + 1 = occupied)
	entries:     u64    // +8  *InternEntry[max_strings]
	arena:       u64    // +16 *u8[arena_cap] packed strings with trailing NUL
	arena_cap:   u64    // +24
	arena_used:  u64    // +32
	bucket_mask: u64    // +40 (bucket_cap_pow2 - 1)
	count:       u32    // +48
	max_strings: u32    // +52
end
assert StringInterner.SIZE == 56
assert StringInterner.ALIGN == 8
assert StringInterner.buckets == 0
assert StringInterner.entries == 8
assert StringInterner.arena == 16
assert StringInterner.arena_cap == 24
assert StringInterner.arena_used == 32
assert StringInterner.bucket_mask == 40
assert StringInterner.count == 48
assert StringInterner.max_strings == 52

struct InternerConfig, layout=c
	scratch:         u64    // +0  *u8 (8-byte aligned)
	scratch_cap:     u64    // +8  usize
	bucket_cap_pow2: u64    // +16 usize (power-of-two >= 2)
	max_strings:     u32    // +24 u32
	_pad:            u32    // +28
end
assert InternerConfig.SIZE == 32
assert InternerConfig.ALIGN == 8
assert InternerConfig.scratch == 0
assert InternerConfig.scratch_cap == 8
assert InternerConfig.bucket_cap_pow2 == 16
assert InternerConfig.max_strings == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function init_cfg(si: *StringInterner, cfg: *const InternerConfig): bool
contract init_cfg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function init(si: *StringInterner, scratch: *u8, scratch_cap: usize, bucket_cap_pow2: usize, max_strings: u32): bool
if_abi win64_x64
	contract init
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 128
		stack_net 0
	end
else
	contract init
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 128
		stack_net 0
	end
end

// hydro: function lookup(si: *const StringInterner, ptr: *const u8, len: usize): (u32, bool)
contract lookup
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// hydro: function put(si: *StringInterner, ptr: *const u8, len: usize): (u32, bool)
contract put
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// hydro: function get(si: *const StringInterner, id: u32): (*const u8, usize)
contract get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function count(si: *const StringInterner): u32
contract count
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function bytes_used(si: *const StringInterner): u64
contract bytes_used
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Initialize StringInterner using caller-owned InternerConfig (<= 4 GP args, all 6 ABIs).
init_cfg:
	do
		let it_in @ abi.arg0, cfg @ abi.arg1
		let scratch @ abi.s0, scap @ abi.s1, bcap @ abi.s2, maxs @ abi.s3, it @ abi.s4
		let ep @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if it_in == 0 then
			out = 0
			ret
		end
		if cfg == 0 then
			out = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			it = it_in
			scratch = mem64[cfg + InternerConfig.scratch]
			scap = mem64[cfg + InternerConfig.scratch_cap]
			bcap = mem64[cfg + InternerConfig.bucket_cap_pow2]
			maxs = mem32[cfg + InternerConfig.max_strings]

			out = 0
			if scratch ~= 0 then
				t0 = scratch
				t0 &= 7
				if t0 == 0 then
					if bcap >=u 2 then
						t0 = bcap
						t0 >>= 62
						if t0 == 0 then
							t0 = bcap
							t0 -= 1
							t1 = bcap
							t1 &= t0
							if t1 == 0 then
								if maxs ~= 0 then
									movi @t0, 0xFFFFFFFE
									if maxs <=u t0 then
										t0 = bcap
										t0 >>= 1
										if maxs <=u t0 then
											t0 = scratch
											t0 += scap
											if t0 >=u scratch then
												// buckets_bytes = 4 * bucket_cap_pow2
												t0 = bcap
												t0 <<= 2
												if t0 <=u scap then
													scap -= t0
													// entries_bytes = 24 * max_strings
													t1 = maxs
													t1 <<= 1
													t1 += maxs
													t1 <<= 3
													if t1 <u scap then
														scap -= t1
														ep = scratch
														ep += t0
														t1 += ep

														mem64[it + StringInterner.buckets] = scratch
														mem64[it + StringInterner.entries] = ep
														mem64[it + StringInterner.arena] = t1
														mem64[it + StringInterner.arena_cap] = scap
														t0 = bcap
														t0 -= 1
														mem64[it + StringInterner.bucket_mask] = t0
														mem32[it + StringInterner.max_strings] = maxs:32
														t0 = 0
														mem64[it + StringInterner.arena_used] = t0
														mem32[it + StringInterner.count] = t0:32

														// Zero buckets table (4 * bucket_cap_pow2 is multiple of 8)
														bcap >>= 1
														while bcap ~= 0 do
															mem64[scratch] = t0
															scratch += 8
															bcap -= 1
														end
														out = 1
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// Initialize StringInterner using caller-owned 8-byte-aligned scratch buffer.
// Layout: [buckets: u32[bucket_cap_pow2]] [entries: InternEntry[max_strings]] [arena: remaining >= 1]
init:
	do
		let it @ abi.arg0, scratch @ abi.arg1, scap @ abi.arg2, bcap @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if_abi win64_x64
			mov @t0, [rsp + 40]
		elseif_arch x86_64
			mov @t0, r8
		elseif_arch aarch64
			mov @t0, x4
		end

		frame save abi.lr, locals(cfg: u8[32]), align 16
			addr_stack @t1, frame.cfg
			mem64[t1 + InternerConfig.scratch] = scratch
			mem64[t1 + InternerConfig.scratch_cap] = scap
			mem64[t1 + InternerConfig.bucket_cap_pow2] = bcap
			mem32[t1 + InternerConfig.max_strings] = t0:32
			scratch = t1
			invoke init_cfg // advise:ignore alias-clobber
		end
		ret
	end

// Lookup [ptr, ptr + len) in StringInterner -> (id, 1) or (0, 0).
// Accepts (NULL, 0) as the empty string.
lookup:
	do
		let it_in @ abi.arg0, ptr_in @ abi.arg1, len_in @ abi.arg2
		let it @ abi.s0, ptr @ abi.s1, len @ abi.s2
		let hash @ abi.s3, buckets @ abi.s4
		let idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ci @ abi.arg0, sptr @ abi.arg1, matched @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rem: u64, id: u64), align 16
			it = it_in
			ptr = ptr_in
			len = len_in

			// Structured validation: matched = 1 if valid, 0 otherwise
			matched = 1
			if it == 0 then
				matched = 0
			else
				if len ~= 0 then
					if ptr == 0 then
						matched = 0
					end
				end
			end

			if matched == 0 then
				r0 = 0
				r1 = 0
			else
				// Inline FNV-1a 64-bit hash over [ptr, ptr + len)
				movi @hash, 0xcbf29ce484222325
				movi @t1, 0x100000001b3
				ci = 0
				while ci <u len do
					t0 = mem8[ptr + ci]
					hash ~= t0
					hash *= t1
					ci += 1
				end

				buckets = mem64[it + StringInterner.buckets]
				t0 = mem64[it + StringInterner.bucket_mask]
				idx = hash
				idx &= t0
				t0 += 1
				mem64[stack + frame.rem] = t0
				t0 = 0
				mem64[stack + frame.id] = t0
				matched = 0

				t0 = mem64[stack + frame.rem]
				while t0 ~= 0 do
					t0 = idx
					t0 <<= 2
					t1 = mem32[buckets + t0]
					if t1 == 0 then
						break
					end

					t1 -= 1
					mem64[stack + frame.id] = t1
					// ep = entries + id * 24
					t0 = t1
					t0 <<= 1
					t0 += t1
					t0 <<= 3
					t1 = mem64[it + StringInterner.entries]
					t0 += t1

					t1 = mem64[t0 + InternEntry.hash]
					if t1 == hash then
						t1 = mem64[t0 + InternEntry.len]
						if t1 == len then
							sptr = mem64[it + StringInterner.arena]
							t1 = mem64[t0 + InternEntry.offset]
							sptr += t1
							ci = 0
							matched = 1
							while ci <u len do
								t0 = mem8[ptr + ci]
								t1 = mem8[sptr + ci]
								if t0 ~= t1 then
									matched = 0
									break
								end
								ci += 1
							end
							if matched ~= 0 then
								break
							end
						end
					end

					idx += 1
					t0 = mem64[it + StringInterner.bucket_mask]
					idx &= t0
					t0 = mem64[stack + frame.rem]
					t0 -= 1
					mem64[stack + frame.rem] = t0
				end

				if matched ~= 0 then
					r0 = mem64[stack + frame.id]
					r1 = 1
				else
					r0 = 0
					r1 = 0
				end
			end
		end
		ret
	end

// Intern [ptr, ptr + len) -> (id, 1) or (0, 0).
// Searches existing buckets first; accepts (NULL, 0) as the empty string.
put:
	do
		let it_in @ abi.arg0, ptr_in @ abi.arg1, len_in @ abi.arg2
		let it @ abi.s0, ptr @ abi.s1, len @ abi.s2
		let hash @ abi.s3, buckets @ abi.s4
		let idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ci @ abi.arg0, sptr @ abi.arg1, status @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rem: u64, id: u64), align 16
			it = it_in
			ptr = ptr_in
			len = len_in

			status = 1
			if it == 0 then
				status = 0
			else
				if len ~= 0 then
					if ptr == 0 then
						status = 0
					end
				end
			end

			if status == 0 then
				r0 = 0
				r1 = 0
			else
				// Inline FNV-1a 64-bit hash over [ptr, ptr + len)
				movi @hash, 0xcbf29ce484222325
				movi @t1, 0x100000001b3
				ci = 0
				while ci <u len do
					t0 = mem8[ptr + ci]
					hash ~= t0
					hash *= t1
					ci += 1
				end

				buckets = mem64[it + StringInterner.buckets]
				t0 = mem64[it + StringInterner.bucket_mask]
				idx = hash
				idx &= t0
				t0 += 1
				mem64[stack + frame.rem] = t0
				t0 = 0
				mem64[stack + frame.id] = t0
				// status: 0 = not found / failed, 1 = found or inserted
				status = 0

				t0 = mem64[stack + frame.rem]
				while t0 ~= 0 do
					t0 = idx
					t0 <<= 2
					t1 = mem32[buckets + t0]
					if t1 == 0 then
						// Empty bucket at idx: check capacity before mutating anything
						ci = mem32[it + StringInterner.count]
						t1 = mem32[it + StringInterner.max_strings]
						if ci >=u t1 then
							break
						end
						mem64[stack + frame.id] = ci
						t0 = mem64[it + StringInterner.arena_cap]
						t1 = mem64[it + StringInterner.arena_used]
						if t1 >=u t0 then
							break
						end
						t0 -= t1
						// Strict `<` reserves 1 byte for trailing NUL without risking len + 1 overflow
						if len >=u t0 then
							break
						end

						// Copy len bytes into arena + arena_used and append NUL
						sptr = mem64[it + StringInterner.arena]
						sptr += t1
						ci = 0
						while ci <u len do
							t0 = mem8[ptr + ci]
							mem8[sptr + ci] = t0
							ci += 1
						end
						t0 = 0
						mem8[sptr + len] = t0

						// Write InternEntry at entries[id]
						ci = mem64[stack + frame.id]
						t0 = ci
						t0 <<= 1
						t0 += ci
						t0 <<= 3
						sptr = mem64[it + StringInterner.entries]
						t0 += sptr
						mem64[t0 + InternEntry.hash] = hash
						mem64[t0 + InternEntry.offset] = t1
						mem64[t0 + InternEntry.len] = len

						// Update arena_used += len + 1
						t1 += len
						t1 += 1
						mem64[it + StringInterner.arena_used] = t1

						// Store id + 1 into bucket and update count = id + 1
						t1 = ci
						t1 += 1
						t0 = idx
						t0 <<= 2
						mem32[buckets + t0] = t1:32
						mem32[it + StringInterner.count] = t1:32

						status = 1
						break
					end

					t1 -= 1
					mem64[stack + frame.id] = t1
					// ep = entries + id * 24
					t0 = t1
					t0 <<= 1
					t0 += t1
					t0 <<= 3
					t1 = mem64[it + StringInterner.entries]
					t0 += t1

					t1 = mem64[t0 + InternEntry.hash]
					if t1 == hash then
						t1 = mem64[t0 + InternEntry.len]
						if t1 == len then
							sptr = mem64[it + StringInterner.arena]
							t1 = mem64[t0 + InternEntry.offset]
							sptr += t1
							ci = 0
							status = 1
							while ci <u len do
								t0 = mem8[ptr + ci]
								t1 = mem8[sptr + ci]
								if t0 ~= t1 then
									status = 0
									break
								end
								ci += 1
							end
							if status ~= 0 then
								break
							end
						end
					end

					idx += 1
					t0 = mem64[it + StringInterner.bucket_mask]
					idx &= t0
					t0 = mem64[stack + frame.rem]
					t0 -= 1
					mem64[stack + frame.rem] = t0
				end

				if status ~= 0 then
					r0 = mem64[stack + frame.id]
					r1 = 1
				else
					r0 = 0
					r1 = 0
				end
			end
		end
		ret
	end

// Retrieve (ptr, len) for interned string `id`, or (0, 0) if invalid.
get:
	do
		let it @ abi.arg0, id @ abi.arg1, cnt @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if it == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		cnt = mem32[it + StringInterner.count]
		if id >=u cnt then
			r0 = 0
			r1 = 0
			ret
		end

		// ep = entries + id * 24
		t0 = id
		t0 <<= 1
		t0 += id
		t0 <<= 3
		t1 = mem64[it + StringInterner.entries]
		t0 += t1

		t1 = mem64[t0 + InternEntry.len]
		cnt = mem64[t0 + InternEntry.offset]
		t0 = mem64[it + StringInterner.arena]
		t0 += cnt

		r0 = t0
		r1 = t1
		ret
	end

// Return number of interned strings (0 if si == NULL).
count:
	do
		let it @ abi.arg0, out @ abi.ret0

		if it == 0 then
			out = 0
			ret
		end
		out = mem32[it + StringInterner.count]
		ret
	end

// Return bytes used in the string arena (0 if si == NULL).
bytes_used:
	do
		let it @ abi.arg0, out @ abi.ret0

		if it == 0 then
			out = 0
			ret
		end
		out = mem64[it + StringInterner.arena_used]
		ret
	end
end
