// std/alloc/slab.asm — Layer 1: Lock-Free ABA-Safe Fixed-Size Slab / Pool Allocator
// Dependencies:
//   - Core (region text):  Layer 1 (std/atomic.asm) — 100% freestanding, zero OS references
//   - Linux (region linux): Layer 0 (std/abi/linux.asm) — optional mmap/mprotect/munmap helpers
// Regions: text, linux (0 bytes emitted on import)
//
// Design:
//   - ABA-safe Treiber lock-free freelist in SlabPool.free_head:
//       (aba_gen:32 << 32) | head_idx:32
//   - Freelist next-index links live in a separate u32[slot_count] table
//     OUTSIDE user payload bytes (SlabPool.next_table), eliminating the
//     paused-popper vs payload-writer data race.

module_version 1, 0, 0

import "std/atomic.asm" as atom
import "std/os/vm.asm" as vm
if_abi linux
	import "std/abi/linux.asm" as sys
end

// ---- Constants ----

NONE             = 0xFFFFFFFF
OK               = 0
ERR_INVALID      = -1
ERR_OOM          = -2
ERR_BAD_PTR      = -3
ERR_OVERFLOW     = -4
ERR_MMAP         = -5

FLAG_ZERO_ALLOC  = 1
FLAG_GUARD_PAGES = 2
SLAB_FLAGS_MASK       = 3 // advise:ignore prefix-stutter

// ---- SlabPool Header (80 bytes, 8-byte aligned) ----

struct SlabPool, layout=c
	free_head:   u64            // +0,  atomic (aba_gen:32 << 32) | head_idx:32
	in_use:      u64            // +8,  atomic active slot count
	base:        u64            // +16, usable slot array base
	endp:        u64            // +24, base + slot_count * slot_stride
	next_table:  u64            // +32, *u32[slot_count] freelist links outside payload
	slot_stride: u64            // +40, align_up(max(slot_size, 8), 8)
	slot_count:  u32            // +48, 1 .. 0xFFFFFFFE
	flags:       u32            // +52, SLAB_FLAG_*
	map_base:    u64            // +56, raw mmap base; 0 for buffer-backed
	map_len:     u64            // +64, raw mmap length incl. guard pages; 0 for buffer-backed
	page_size:   u64            // +72, page size used for guard pages; 0 for buffer-backed
end

assert SlabPool.SIZE        == 80
assert SlabPool.ALIGN       == 8
assert SlabPool.free_head   == 0
assert SlabPool.in_use      == 8
assert SlabPool.base        == 16
assert SlabPool.endp        == 24
assert SlabPool.next_table  == 32
assert SlabPool.slot_stride == 40
assert SlabPool.slot_count  == 48
assert SlabPool.flags       == 52
assert SlabPool.map_base    == 56
assert SlabPool.map_len     == 64
assert SlabPool.page_size   == 72

struct SlabBufferConfig, layout=c
	buf:        u64             // +0,  *u8 (8-byte aligned)
	buf_len:    u64             // +8,  usize
	slot_size:  u64             // +16, usize
	slot_count: u64             // +24, u64
	flags:      u32             // +32, u32 (FLAG_ZERO_ALLOC)
	_pad:       u32             // +36
end

assert SlabBufferConfig.SIZE       == 40
assert SlabBufferConfig.ALIGN      == 8
assert SlabBufferConfig.buf        == 0
assert SlabBufferConfig.buf_len    == 8
assert SlabBufferConfig.slot_size  == 16
assert SlabBufferConfig.slot_count == 24
assert SlabBufferConfig.flags      == 32

// ---- Routine Contracts ----

// hydro: function buffer_size(slot_size: usize, slot_count: u64): (usize, i64)
contract buffer_size
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_buffer_cfg(pool: *SlabPool, cfg: *const SlabBufferConfig): i64
contract init_buffer_cfg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function init_buffer(pool: *SlabPool, buf: *u8, buf_len: usize, slot_size: usize, slot_count: u64, flags: u32): i64
if_abi win64_x64
	contract init_buffer
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
		stack_max 224
		stack_net 0
	end
else
	contract init_buffer
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
		stack_max 224
		stack_net 0
	end
end

// hydro: function alloc(pool: *SlabPool): (*u8, i64)
contract alloc
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function free(pool: *SlabPool, ptr: *u8): i64
contract free
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function capacity(pool: *const SlabPool): u64
contract capacity
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function in_use(pool: *const SlabPool): u64
contract in_use
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
end

// hydro: function stride(pool: *const SlabPool): u64
contract stride
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

if_abi linux
	// hydro: function init_mmap(pool: *SlabPool, slot_size: usize, slot_count: u64, flags: u32, page_size: usize): i64
	contract init_mmap
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function destroy_mmap(pool: *SlabPool): i64
	contract destroy_mmap
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.syscall_clobbers, flags
		stack_max 16
		stack_net 0
	end
end

// hydro: function init_vm(pool: *SlabPool, slot_size: usize, slot_count: u64, flags: u32): i64
if_abi win64
	contract init_vm
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function destroy_vm(pool: *SlabPool): i64
	contract destroy_vm
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end
else
	contract init_vm
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function destroy_vm(pool: *SlabPool): i64
	contract destroy_vm
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end
end

// ============================================================================
// Region: text (Layer 1 freestanding core — zero OS dependencies)
// ============================================================================

region text

align 4

// buffer_size(arg0=slot_size, arg1=slot_count) -> (ret0=total_bytes, ret1=err)
buffer_size:
	do
		let slot_size @ abi.arg0, slot_count @ abi.arg1
		let lo @ abi.ret0, hi @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if slot_size == 0 then
			lo = 0
			hi = ERR_INVALID
			ret
		end
		if slot_count == 0 then
			lo = 0
			hi = ERR_INVALID
			ret
		end
		movi @t0, 0xFFFFFFFE
		if slot_count >u t0 then
			lo = 0
			hi = ERR_INVALID
			ret
		end

		// stride = align_up(max(slot_size, 8), 8), overflow-checked
		if slot_size <u 8 then
			t0 = 8
		else
			t0 = slot_size
			t0 += 7
			if t0 <u slot_size then
				lo = 0
				hi = ERR_OVERFLOW
				ret
			end
			movi @t1, -8
			t0 &= t1
		end

		// slots_bytes = slot_count * stride (checked 64x64 -> 128-bit multiply)
		t1 = slot_count
		if_arch aarch64
			mul @lo, @t0, @t1
			umulh @hi, @t0, @t1
		elseif_arch x86_64
			mov @lo, @t0
			mul @t1
		end
		if hi ~= 0 then
			lo = 0
			hi = ERR_OVERFLOW
			ret
		end

		// next_bytes = align_up(slot_count * 4, 8)
		t1 <<= 2
		t1 += 7
		movi @t0, -8
		t1 &= t0

		// total = slots_bytes + next_bytes (overflow-checked)
		t0 = lo
		lo += t1
		if lo <u t0 then
			lo = 0
			hi = ERR_OVERFLOW
			ret
		end

		hi = OK
		ret
	end

// init_buffer_cfg(arg0=pool, arg1=cfg) -> ret0=err
init_buffer_cfg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pool_s @ abi.s0, buf_s @ abi.s1, blen_s @ abi.s2, ssz_s @ abi.s3, scnt_s @ abi.s4

		if a0 == 0 then
			res = ERR_INVALID
			ret
		end
		if a1 == 0 then
			res = ERR_INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flg: u64), align 16
			pool_s = a0
			buf_s = mem64[a1 + SlabBufferConfig.buf]
			blen_s = mem64[a1 + SlabBufferConfig.buf_len]
			ssz_s = mem64[a1 + SlabBufferConfig.slot_size]
			scnt_s = mem64[a1 + SlabBufferConfig.slot_count]
			t0:32 = mem32[a1 + SlabBufferConfig.flags]
			mem64[stack + frame.flg] = t0

			if buf_s == 0 then
				res = ERR_INVALID
			else
				t0 = buf_s
				t0 &= 7
				if t0 ~= 0 then
					res = ERR_INVALID
				else
					t0 = mem64[stack + frame.flg]
					t1 = SLAB_FLAGS_MASK
					t1 = ~t1
					t0 &= t1
					if t0 ~= 0 then
						res = ERR_INVALID
					else
						t0 = mem64[stack + frame.flg]
						t0 &= FLAG_GUARD_PAGES
						if t0 ~= 0 then
							res = ERR_INVALID
						else
							a0 = ssz_s
							a1 = scnt_s
							invoke buffer_size // advise:ignore alias-clobber
							if res1 ~= OK then
								res = res1
							elseif blen_s <u res then
								res = ERR_INVALID
							else
								// Check buf + total does not wrap 64-bit address space
								t0 = buf_s
								t0 += res
								if t0 <u buf_s then
									res = ERR_OVERFLOW
								else
									// stride = align_up(max(slot_size, 8), 8)
									if ssz_s <u 8 then
										t0 = 8
									else
										t0 = ssz_s
										t0 += 7
										movi @t1, -8
										t0 &= t1
									end

									// slots_bytes = slot_count * stride; endp = buf + slots_bytes
									t1 = scnt_s
									t1 *= t0
									a2 = buf_s
									a2 += t1

									// Populate SlabPool header
									a0 = 0
									mem64[pool_s + SlabPool.in_use] = a0
									mem64[pool_s + SlabPool.base] = buf_s
									mem64[pool_s + SlabPool.endp] = a2
									mem64[pool_s + SlabPool.next_table] = a2
									mem64[pool_s + SlabPool.slot_stride] = t0
									mem32[pool_s + SlabPool.slot_count] = scnt_s:32
									t1 = mem64[stack + frame.flg]
									mem32[pool_s + SlabPool.flags] = t1:32
									mem64[pool_s + SlabPool.map_base] = a0
									mem64[pool_s + SlabPool.map_len] = a0
									mem64[pool_s + SlabPool.page_size] = a0

									// Initialize next_table[0..slot_count-2] = i + 1, next_table[slot_count-1] = NONE
									t0 = 0
									t1 = scnt_s
									t1 -= 1
									while t0 <u t1 do
										a1 = t0
										a1 += 1
										mem32[a2] = a1:32
										a2 += 4
										t0 += 1
									end
									movi @a1, NONE
									mem32[a2] = a1:32

									// Publish free_head = 0 (gen=0, head=0) with release semantics
									a0 = pool_s
									a1 = 0
									invoke atom.store_release_u64 // advise:ignore alias-clobber

									res = OK
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// init_buffer(arg0=pool, arg1=buf, arg2=buf_len, arg3=slot_size, arg4=slot_count, arg5=flags) -> ret0=err
init_buffer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if_abi win64_x64
			mov @t0, [rsp + 40]
			mov @t1, [rsp + 48]
		elseif_arch x86_64
			mov @t0, r8
			mov @t1, r9
		elseif_arch aarch64
			mov @t0, x4
			mov @t1, x5
		end

		frame save abi.lr, abi.s0, locals(cfg: u8[40]), align 16
			let cfg_p @ abi.s0
			addr_stack @cfg_p, frame.cfg
			mem64[cfg_p + SlabBufferConfig.buf] = a1
			mem64[cfg_p + SlabBufferConfig.buf_len] = a2
			mem64[cfg_p + SlabBufferConfig.slot_size] = a3
			mem64[cfg_p + SlabBufferConfig.slot_count] = t0
			mem32[cfg_p + SlabBufferConfig.flags] = t1:32
			a1 = cfg_p
			invoke init_buffer_cfg // advise:ignore alias-clobber
		end
		ret
	end

// alloc(arg0=pool) -> (ret0=ptr, ret1=err)
alloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pool_s @ abi.s0, ntbl_s @ abi.s1, old_s @ abi.s2, idx_s @ abi.s3

		if a0 == 0 then
			res = 0
			res1 = ERR_INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			pool_s = a0
			ntbl_s = mem64[pool_s + SlabPool.next_table]

			// Acquire load initial free_head
			a0 = pool_s
			invoke atom.load_acquire_u64
			old_s = res

			// Lock-free pop loop
			movi @idx_s, NONE
			while old_s >=u 0 do
				t0:32 = old_s:32
				movi @t1, NONE
				if t0 == t1 then
					break
				end
				idx_s = t0

				// Load next_idx from next_table[idx] (outside user payload)
				a0 = idx_s
				a0 <<= 2
				a0 += ntbl_s
				invoke atom.load_acquire_u32

				// desired = (((old >> 32) + 1) & 0xFFFFFFFF) << 32 | next_idx
				t1 = old_s
				t1 >>= 32
				t1 += 1
				t1 <<= 32
				t0:32 = res:32
				t1 |= t0

				// CAS free_head
				a0 = pool_s
				a1 = old_s
				a2 = t1
				invoke atom.compare_exchange_u64 // advise:ignore alias-clobber
				if res1 ~= 0 then
					break
				end
				old_s = res
				movi @idx_s, NONE
				invoke atom.spin_hint
			end

			movi @t1, NONE
			if idx_s == t1 then
				res = 0
				res1 = ERR_OOM
			else
				// Increment in_use
				a0 = pool_s
				a0 += SlabPool.in_use
				a1 = 1
				invoke atom.fetch_add_u64 // advise:ignore alias-clobber

				// slot_ptr = base + idx * slot_stride
				t0 = mem64[pool_s + SlabPool.slot_stride]
				t1 = idx_s
				t1 *= t0
				old_s = mem64[pool_s + SlabPool.base]
				old_s += t1

				// Optional zeroing (slot_stride is a multiple of 8)
				a0:32 = mem32[pool_s + SlabPool.flags]
				a0 &= FLAG_ZERO_ALLOC
				if a0 ~= 0 then
					a1 = 0
					a2 = 0
					while a1 <u t0 do
						mem64[old_s + a1] = a2
						a1 += 8
					end
				end

				res = old_s
				res1 = OK
			end
		end
		ret
	end

// free(arg0=pool, arg1=ptr) -> ret0=err
free:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pool_s @ abi.s0, idx_s @ abi.s1, link_s @ abi.s2, old_s @ abi.s3

		if a0 == 0 then
			res = ERR_INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			pool_s = a0
			t0 = mem64[pool_s + SlabPool.base]
			t1 = mem64[pool_s + SlabPool.endp]

			if a1 <u t0 then
				res = ERR_BAD_PTR
			elseif a1 >=u t1 then
				res = ERR_BAD_PTR
			else
				t1 = mem64[pool_s + SlabPool.slot_stride]
				if t1 == 0 then
					res = ERR_BAD_PTR
				else
					// offset = ptr - base; (idx, rem) = udivmod(offset, slot_stride)
					a2 = mem64[pool_s + SlabPool.base]
					t0 = a1
					t0 -= a2
					if_arch aarch64
						udiv @res, @t0, @t1
						msub @res1, @res, @t1, @t0
					elseif_arch x86_64
						mov @res, @t0
						xor edx, edx
						div @t1
					end

					t0:32 = mem32[pool_s + SlabPool.slot_count]
					if res1 ~= 0 then
						res = ERR_BAD_PTR
					elseif res >=u t0 then
						res = ERR_BAD_PTR
					else
						idx_s = res

						// Decrement in_use BEFORE publishing slot to freelist
						a0 = pool_s
						a0 += SlabPool.in_use
						a1 = 1
						invoke atom.fetch_sub_u64 // advise:ignore alias-clobber

						// link_s = next_table + idx * 4
						link_s = idx_s
						link_s <<= 2
						t0 = mem64[pool_s + SlabPool.next_table]
						link_s += t0

						// Acquire load current free_head
						a0 = pool_s
						invoke atom.load_acquire_u64
						old_s = res

						// Lock-free push loop
						while old_s >=u 0 do
							// next_table[idx] = old_idx (release)
							a0 = link_s
							a1:32 = old_s:32
							invoke atom.store_release_u32 // advise:ignore alias-clobber

							// desired = (((old >> 32) + 1) & 0xFFFFFFFF) << 32 | idx
							t0 = old_s
							t0 >>= 32
							t0 += 1
							t0 <<= 32
							t0 |= idx_s

							// CAS free_head
							a0 = pool_s
							a1 = old_s
							a2 = t0
							invoke atom.compare_exchange_u64 // advise:ignore alias-clobber
							if res1 ~= 0 then
								break
							end
							old_s = res
							invoke atom.spin_hint
						end

						res = OK
					end
				end
			end
		end
		ret
	end

// capacity(arg0=pool) -> ret0=slot_count (0 if pool == NULL)
capacity:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0

		if a0 == 0 then
			res = 0
			ret
		end
		res:32 = mem32[a0 + SlabPool.slot_count]
		ret
	end

// in_use(arg0=pool) -> ret0=in_use (0 if pool == NULL)
in_use:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0

		if a0 == 0 then
			res = 0
			ret
		end
		a0 += SlabPool.in_use
		tail_invoke atom.load_acquire_u64
	end

// stride(arg0=pool) -> ret0=slot_stride (0 if pool == NULL)
stride:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0

		if a0 == 0 then
			res = 0
			ret
		end
		res = mem64[a0 + SlabPool.slot_stride]
		ret
	end

end

// ============================================================================
// Region: linux (Optional Linux VM helpers: mmap / mprotect / munmap)
// ============================================================================

region linux, exec
if_abi linux

	align 4

	// init_mmap(arg0=pool, arg1=slot_size, arg2=slot_count, arg3=flags, arg4=page_size) -> ret0=err
	init_mmap:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, res1 @ abi.ret1
			let t0 @ abi.t0, t1 @ abi.t1
			let pool_s @ abi.s0, ssz_s @ abi.s1, scnt_s @ abi.s2, flg_s @ abi.s3, pgsz_s @ abi.s4

			if a0 == 0 then
				res = ERR_INVALID
				ret
			end
			t0:32 = a3:32
			t1 = SLAB_FLAGS_MASK
			t1 = ~t1
			t0 &= t1
			if t0 ~= 0 then
				res = ERR_INVALID
				ret
			end
			// Validate page_size (0 -> 4096; else >= 4096 and power of two)
			if a4 == 0 then
				movi @t0, 4096
			else
				movi @t1, 4096
				if a4 <u t1 then
					res = ERR_INVALID
					ret
				end
				t1 = a4
				t1 -= 1
				t1 &= a4
				if t1 ~= 0 then
					res = ERR_INVALID
					ret
				end
				t0 = a4
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mbase: u64, mlen: u64, ubase: u64, dlen: u64), align 16
				pool_s = a0
				ssz_s = a1
				scnt_s = a2
				flg_s:32 = a3:32
				pgsz_s = t0

				a0 = ssz_s
				a1 = scnt_s
				invoke buffer_size
				if res1 ~= OK then
					res = res1
				else
					// data_len = align_up(total, page_size) (overflow-checked)
					t0 = pgsz_s
					t0 -= 1
					t1 = res
					t1 += t0
					if t1 <u res then
						res = ERR_OVERFLOW
					else
						t0 = ~t0
						t1 &= t0
						mem64[stack + frame.dlen] = t1

						t0 = flg_s
						t0 &= FLAG_GUARD_PAGES
						if t0 ~= 0 then
							// Guarded: map_len = data_len + 2 * page_size (overflow-checked)
							t0 = pgsz_s
							t0 <<= 1
							if t0 <u pgsz_s then
								res = ERR_OVERFLOW
							else
								a0 = mem64[stack + frame.dlen]
								t1 = a0
								t1 += t0
								if t1 <u a0 then
									res = ERR_OVERFLOW
								else
									mem64[stack + frame.mlen] = t1

									// mmap(NULL, map_len, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0)
									a0 = 0
									a1 = t1
									a2 = sys.PROT_NONE
									a4 = -1
									a5 = 0
									if_arch x86
										mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
									elseif_arch aarch64
										mov @a3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
									end
									sys_trap sys.SYS_MMAP
									movi @t0, -4095
									if res >=u t0 then
										res = ERR_MMAP
									else
										mem64[stack + frame.mbase] = res
										t0 = res
										t0 += pgsz_s
										mem64[stack + frame.ubase] = t0

										// mprotect(map_base + page_size, data_len, PROT_READ | PROT_WRITE)
										a0 = t0
										a1 = mem64[stack + frame.dlen]
										a2 = sys.PROT_READ | sys.PROT_WRITE
										sys_trap sys.SYS_MPROTECT
										if res <s 0 then
											a0 = mem64[stack + frame.mbase]
											a1 = mem64[stack + frame.mlen]
											sys_trap sys.SYS_MUNMAP
											res = ERR_MMAP
										else
											res = OK
										end
									end
								end
							end
						else
							// Unguarded: map_len = data_len
							t1 = mem64[stack + frame.dlen]
							mem64[stack + frame.mlen] = t1

							// mmap(NULL, map_len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0)
							a0 = 0
							a1 = t1
							a2 = sys.PROT_READ | sys.PROT_WRITE
							a4 = -1
							a5 = 0
							if_arch x86
								mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
							elseif_arch aarch64
								mov @a3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
							end
							sys_trap sys.SYS_MMAP
							movi @t0, -4095
							if res >=u t0 then
								res = ERR_MMAP
							else
								mem64[stack + frame.mbase] = res
								mem64[stack + frame.ubase] = res
								res = OK
							end
						end

						if res == OK then
							// Initialize pool over usable region with guard bit cleared
							a0 = pool_s
							a1 = mem64[stack + frame.ubase]
							a2 = mem64[stack + frame.dlen]
							a3 = ssz_s
							a4 = scnt_s
							a5 = flg_s
							a5 &= FLAG_ZERO_ALLOC
							invoke init_buffer
							if res ~= OK then
								mem64[stack + frame.dlen] = res
								a0 = mem64[stack + frame.mbase]
								a1 = mem64[stack + frame.mlen]
								sys_trap sys.SYS_MUNMAP
								res = mem64[stack + frame.dlen]
							else
								mem32[pool_s + SlabPool.flags] = flg_s:32
								t0 = mem64[stack + frame.mbase]
								mem64[pool_s + SlabPool.map_base] = t0
								t0 = mem64[stack + frame.mlen]
								mem64[pool_s + SlabPool.map_len] = t0
								mem64[pool_s + SlabPool.page_size] = pgsz_s
								res = OK
							end
						end
					end
				end
			end
			ret
		end

	// destroy_mmap(arg0=pool) -> ret0=err
	destroy_mmap:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let res @ abi.ret0
			let t0 @ abi.t0
			let pool_s @ abi.s0

			if a0 == 0 then
				res = ERR_INVALID
				ret
			end
			t0 = mem64[a0 + SlabPool.map_base]
			if t0 == 0 then
				res = ERR_INVALID
				ret
			end
			a1 = mem64[a0 + SlabPool.map_len]
			if a1 == 0 then
				res = ERR_INVALID
				ret
			end

			frame save abi.s0, align 16
				pool_s = a0
				a0 = t0
				// a1 already holds map_len
				sys_trap sys.SYS_MUNMAP
				if res <s 0 then
					res = ERR_MMAP
				else
					t0 = 0
					mem64[pool_s + 0]  = t0
					mem64[pool_s + 8]  = t0
					mem64[pool_s + 16] = t0
					mem64[pool_s + 24] = t0
					mem64[pool_s + 32] = t0
					mem64[pool_s + 40] = t0
					mem64[pool_s + 48] = t0
					mem64[pool_s + 56] = t0
					mem64[pool_s + 64] = t0
					mem64[pool_s + 72] = t0
					res = OK
				end
			end
			ret
		end

end
end

// ============================================================================
// Region: vm (Cross-OS Virtual Memory helpers backed by std/os/vm.asm)
// ============================================================================

region vm, exec

align 4

// init_vm(arg0=pool, arg1=slot_size, arg2=slot_count, arg3=flags) -> ret0=err
init_vm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pool_s @ abi.s0, ssz_s @ abi.s1, scnt_s @ abi.s2, flg_s @ abi.s3, pgsz_s @ abi.s4

		if a0 == 0 then
			res = ERR_INVALID
			ret
		end
		t0:32 = a3:32
		t1 = SLAB_FLAGS_MASK
		t1 = ~t1
		t0 &= t1
		if t0 ~= 0 then
			res = ERR_INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mbase: u64, mlen: u64, ubase: u64, dlen: u64, cfg: u8[40]), align 16
			pool_s = a0
			ssz_s = a1
			scnt_s = a2
			flg_s:32 = a3:32
			if_abi darwin_a64
				movi @pgsz_s, 16384
			else
				movi @pgsz_s, 4096
			end

			a0 = ssz_s
			a1 = scnt_s
			invoke buffer_size // advise:ignore alias-clobber
			if res1 ~= OK then
				res = res1
			else
				// data_len = align_up(total, 4096) (overflow-checked)
				t0 = pgsz_s
				t0 -= 1
				t1 = res
				t1 += t0
				if t1 <u res then
					res = ERR_OVERFLOW
				else
					t0 = ~t0
					t1 &= t0
					mem64[stack + frame.dlen] = t1

					t0 = flg_s
					t0 &= FLAG_GUARD_PAGES
					if t0 ~= 0 then
						// Guarded: map_len = data_len + 2 * 4096 (overflow-checked)
						t0 = pgsz_s
						t0 <<= 1
						a0 = mem64[stack + frame.dlen]
						t1 = a0
						t1 += t0
						if t1 <u a0 then
							res = ERR_OVERFLOW
						else
							mem64[stack + frame.mlen] = t1
							a0 = t1
							invoke vm.alloc_rw
							if res == 0 then
								res = ERR_MMAP
							else
								mem64[stack + frame.mbase] = res
								t0 = res
								t0 += pgsz_s
								mem64[stack + frame.ubase] = t0

								// Guard low page
								a0 := res
								a1 = pgsz_s
								a2 = vm.PROT_NONE
								invoke vm.protect // advise:ignore alias-clobber
								if res <s 0 then
									a0 = mem64[stack + frame.mbase]
									a1 = mem64[stack + frame.mlen]
									invoke vm.free // advise:ignore alias-clobber
									res = ERR_MMAP
								else
									// Guard high page
									a0 = mem64[stack + frame.ubase]
									t0 = mem64[stack + frame.dlen]
									a0 += t0
									a1 = pgsz_s
									a2 = vm.PROT_NONE
									invoke vm.protect // advise:ignore alias-clobber
									if res <s 0 then
										a0 = mem64[stack + frame.mbase]
										a1 = mem64[stack + frame.mlen]
										invoke vm.free // advise:ignore alias-clobber
										res = ERR_MMAP
									else
										res = OK
									end
								end
							end
						end
					else
						// Unguarded: map_len = data_len
						t1 = mem64[stack + frame.dlen]
						mem64[stack + frame.mlen] = t1
						a0 = t1
						invoke vm.alloc_rw
						if res == 0 then
							res = ERR_MMAP
						else
							mem64[stack + frame.mbase] = res
							mem64[stack + frame.ubase] = res
							res = OK
						end
					end

					if res == OK then
						// Initialize pool over usable region with guard bit cleared via init_buffer_cfg
						addr_stack @a1, frame.cfg
						t0 = mem64[stack + frame.ubase]
						mem64[a1 + SlabBufferConfig.buf] = t0
						t0 = mem64[stack + frame.dlen]
						mem64[a1 + SlabBufferConfig.buf_len] = t0
						mem64[a1 + SlabBufferConfig.slot_size] = ssz_s
						mem64[a1 + SlabBufferConfig.slot_count] = scnt_s
						t0 = flg_s
						t0 &= FLAG_ZERO_ALLOC
						mem32[a1 + SlabBufferConfig.flags] = t0:32
						a0 = pool_s
						invoke init_buffer_cfg // advise:ignore alias-clobber
						if res ~= OK then
							mem64[stack + frame.dlen] = res
							a0 = mem64[stack + frame.mbase]
							a1 = mem64[stack + frame.mlen]
							invoke vm.free // advise:ignore alias-clobber
							res = mem64[stack + frame.dlen]
						else
							mem32[pool_s + SlabPool.flags] = flg_s:32
							t0 = mem64[stack + frame.mbase]
							mem64[pool_s + SlabPool.map_base] = t0
							t0 = mem64[stack + frame.mlen]
							mem64[pool_s + SlabPool.map_len] = t0
							mem64[pool_s + SlabPool.page_size] = pgsz_s
							res = OK
						end
					end
				end
			end
		end
		ret
	end

// destroy_vm(arg0=pool) -> ret0=err
destroy_vm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0
		let pool_s @ abi.s0

		if a0 == 0 then
			res = ERR_INVALID
			ret
		end
		t0 = mem64[a0 + SlabPool.map_base]
		if t0 == 0 then
			res = ERR_INVALID
			ret
		end
		a1 = mem64[a0 + SlabPool.map_len]
		if a1 == 0 then
			res = ERR_INVALID
			ret
		end

		frame save abi.lr, abi.s0, align 16
			pool_s = a0
			a0 = t0
			invoke vm.free // advise:ignore alias-clobber
			if res <s 0 then
				res = ERR_MMAP
			else
				t0 = 0
				mem64[pool_s + 0]  = t0
				mem64[pool_s + 8]  = t0
				mem64[pool_s + 16] = t0
				mem64[pool_s + 24] = t0
				mem64[pool_s + 32] = t0
				mem64[pool_s + 40] = t0
				mem64[pool_s + 48] = t0
				mem64[pool_s + 56] = t0
				mem64[pool_s + 64] = t0
				mem64[pool_s + 72] = t0
				res = OK
			end
		end
		ret
	end

end
