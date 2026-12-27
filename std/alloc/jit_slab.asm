// std/alloc/jit_slab.asm — Layer 2: Shared 64 KiB W^X RX JIT Slab Allocator
// Dependencies: `std/os/vm.asm` (VM + W^X JIT helpers), `std/mem.asm` (copy).
// Emits 0 bytes on import. Single `text` region (caller emits `vm.text`,
// `vm.text_jit`, `mem.text`, and `jslab.text`). Pin-safe (never touches
// `abi.s5`/`r15`/`x28` or `x18`). Zero global mutable state; the caller owns
// the `JitSlab[]` backing table passed to `init`.
//
// Design:
//   - Shared path: allocations `<= MAX_SHARED_BYTES` pack 16-byte aligned into
//     64 KiB RX slabs from `slabs[0 ..< slab_cap]`. Every publish seals the
//     WHOLE slab via `vm.jit_write_begin(slab.base, SLAB_BYTES, jit_procs)`
//     and `vm.jit_seal(slab.base, SLAB_BYTES, jit_procs)` so no partially
//     writable RX slab can ever be executable.
//   - Oversize / full-table path: allocations `> MAX_SHARED_BYTES` (or when no
//     slab entry is free) map a dedicated page-aligned `vm.jit_alloc` region
//     and return its mapped size as the free handle.
//   - Handle encoding: `handle_sz == 0` means "inside a shared slab"; a
//     positive `handle_sz` is the dedicated mapping size.
//   - Refcounted reclaim: freeing the last reference to a slab resets its bump
//     cursor for zero-syscall warm reuse when it is the only active slab, or
//     unmaps and clears the slot when other slabs are still mapped.
//
// Uniform Public API (`<= 4` args for Win64 portability):
//   init(pool: *JitSlabPool, slabs: *JitSlab, slab_cap: u32, jit_procs: *const osvm.JitProcs)
//   publish(pool: *JitSlabPool, src: *const u8, len: usize) -> (rx_ptr: ptr, handle_sz: usize)
//   free(pool: *JitSlabPool, rx_ptr: ptr, handle_sz: usize) -> i64
//   destroy(pool: *JitSlabPool)
//   stats(pool: *const JitSlabPool) -> (bytes_published: u64, bytes_mapped: u64)

module_version 1, 0, 0

import "../os/vm.asm" as osvm
import "../mem.hydro" as mem

// ---- Constants ----

SLAB_BYTES       = 65536 // 64 KiB shared RX slab
MAX_SHARED_BYTES = 32768 // allocations larger than this use a dedicated mapping
CODE_ALIGN       = 16    // bump alignment of published code within a slab
PAGE_BYTES       = 4096  // dedicated mapping page size

// ---- Shared Slab Descriptor ----

struct JitSlab, layout=c
	base:       ptr // +0  64 KiB RX mapping base (0 = unused slot)
	used:       u32 // +8  bump cursor within slab (16-byte aligned, <= 65536)
	live_count: u32 // +12 live allocations referencing this slab
end
assert JitSlab.SIZE       == 16
assert JitSlab.ALIGN      == 8
assert JitSlab.base       == 0
assert JitSlab.used       == 8
assert JitSlab.live_count == 12

// ---- Caller-Owned JIT Slab Pool Header ----

struct JitSlabPool, layout=c
	slabs:           ptr // +0  caller-owned *JitSlab array
	slab_cap:        u32 // +8  number of JitSlab entries in slabs[]
	active_slabs:    u32 // +12 currently mapped 64 KiB slabs
	jit_procs:       ptr // +16 optional *const osvm.JitProcs (0 on Linux/Win64)
	bytes_published: u64 // +24 cumulative live/published code bytes
	bytes_mapped:    u64 // +32 currently mapped RX bytes (slabs + direct)
end
assert JitSlabPool.SIZE            == 40
assert JitSlabPool.ALIGN           == 8
assert JitSlabPool.slabs           == 0
assert JitSlabPool.slab_cap        == 8
assert JitSlabPool.active_slabs    == 12
assert JitSlabPool.jit_procs       == 16
assert JitSlabPool.bytes_published == 24
assert JitSlabPool.bytes_mapped    == 32

// ---- Routine Contracts ----

// hydro: function init(pool: *JitSlabPool, slabs: *JitSlab, slab_cap: u32, jit_procs: *const osvm.JitProcs)
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function publish(pool: *JitSlabPool, src: *const u8, len: usize): (*u8, usize)
contract publish
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_max 224
	stack_net 0
end

// hydro: function free(pool: *JitSlabPool, rx_ptr: *u8, handle_sz: usize): i64
contract free
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_max 144
	stack_net 0
end

// hydro: function destroy(pool: *JitSlabPool)
contract destroy
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function stats(pool: *const JitSlabPool): (u64, u64)
contract stats
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  flags
	stack_max 0
	stack_net 0
end

// ---- Code ----

region text, align=16

init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end

		// Zero the 40-byte pool header (5 * 8 bytes)
		t0 = 0
		mem64[a0 + 0]  = t0
		mem64[a0 + 8]  = t0
		mem64[a0 + 16] = t0
		mem64[a0 + 24] = t0
		mem64[a0 + 32] = t0

		// Populate immutable pool configuration
		mem64[a0 + JitSlabPool.slabs] = a1
		mem32[a0 + JitSlabPool.slab_cap] = a2:32
		mem64[a0 + JitSlabPool.jit_procs] = a3

		// Zero every slab descriptor when a backing table is supplied
		if a1 ~= 0 then
			t1:32 = a2:32
			while t1 ~= 0 do
				mem64[a1 + JitSlab.base] = t0
				mem64[a1 + JitSlab.used] = t0
				a1 += JitSlab.SIZE
				t1 -= 1
			end
		end
		ret
	end

publish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pool_s @ abi.s0, src_s @ abi.s1, len_s @ abi.s2
		let slab_s @ abi.s3, need_s @ abi.s4

		if a0 == 0 then
			res = 0
			res1 = 0
			ret
		end
		if a1 == 0 then
			res = 0
			res1 = 0
			ret
		end
		if a2 == 0 then
			res = 0
			res1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(end_v: u64, base_v: u64, msz: u64, dst_v: u64), align 16
			pool_s = a0
			src_s = a1
			len_s = a2

			// Shared slab eligibility: len <= MAX_SHARED_BYTES and table non-empty
			t0 = mem64[pool_s + JitSlabPool.slabs]
			if t0 == 0 then
				goto .publish_direct
			end
			t1:32 = mem32[pool_s + JitSlabPool.slab_cap]
			if t1 == 0 then
				goto .publish_direct
			end
			movi @t0, MAX_SHARED_BYTES
			if len_s >u t0 then
				goto .publish_direct
			end

			// need = align_up(len, CODE_ALIGN); len <= 32768 so no overflow
			need_s = len_s
			need_s += CODE_ALIGN - 1
			need_s &= -CODE_ALIGN

			// Scan for a mapped slab with room for need
			slab_s = mem64[pool_s + JitSlabPool.slabs]
			t0:32 = mem32[pool_s + JitSlabPool.slab_cap]
			t0 <<= 4
			t1 = slab_s
			t1 += t0
			mem64[stack + frame.end_v] = t1
			.publish_scan_fit:
			t1 = mem64[stack + frame.end_v]
			if slab_s >=u t1 then
				goto .publish_scan_empty_start
			end
			t0 = mem64[slab_s + JitSlab.base]
			if t0 == 0 then
				slab_s += JitSlab.SIZE
				goto .publish_scan_fit
			end
			t1:32 = mem32[slab_s + JitSlab.used]
			t1 += need_s
			movi @t0, SLAB_BYTES
			if t1 <=u t0 then
				goto .publish_use_slab
			end
			slab_s += JitSlab.SIZE
			goto .publish_scan_fit

			.publish_scan_empty_start:
			slab_s = mem64[pool_s + JitSlabPool.slabs]
			t0:32 = mem32[pool_s + JitSlabPool.slab_cap]
			t0 <<= 4
			t1 = slab_s
			t1 += t0
			mem64[stack + frame.end_v] = t1
			.publish_scan_empty:
			t1 = mem64[stack + frame.end_v]
			if slab_s >=u t1 then
				goto .publish_direct
			end
			t0 = mem64[slab_s + JitSlab.base]
			if t0 == 0 then
				goto .publish_alloc_slab
			end
			slab_s += JitSlab.SIZE
			goto .publish_scan_empty

			.publish_alloc_slab:
			// Map a fresh 64 KiB W^X slab for this slot
			movi @a0, SLAB_BYTES
			invoke osvm.jit_alloc
			if res == 0 then
				goto .publish_direct
			end
			mem64[slab_s + JitSlab.base] = res
			t0 = 0
			mem32[slab_s + JitSlab.used] = t0:32
			mem32[slab_s + JitSlab.live_count] = t0:32
			t0:32 = mem32[pool_s + JitSlabPool.active_slabs]
			t0 += 1
			mem32[pool_s + JitSlabPool.active_slabs] = t0:32
			t0 = mem64[pool_s + JitSlabPool.bytes_mapped]
			movi @t1, SLAB_BYTES
			t0 += t1
			mem64[pool_s + JitSlabPool.bytes_mapped] = t0
			goto .publish_use_slab

			.publish_use_slab:
			// WHOLE-SLAB W^X SEALING INVARIANT: write window = entire 64 KiB slab
			t0 = mem64[slab_s + JitSlab.base]
			mem64[stack + frame.base_v] = t0
			a0 = t0
			movi @a1, SLAB_BYTES
			a2 = mem64[pool_s + JitSlabPool.jit_procs]
			invoke osvm.jit_write_begin
			if res <s 0 then
				goto .publish_slab_fail
			end

			t0 = mem64[stack + frame.base_v]
			t1:32 = mem32[slab_s + JitSlab.used]
			t0 += t1
			mem64[stack + frame.dst_v] = t0
			a0 = t0
			a1 = src_s
			a2 = len_s
			invoke mem.copy

			a0 = mem64[stack + frame.base_v]
			movi @a1, SLAB_BYTES
			a2 = mem64[pool_s + JitSlabPool.jit_procs]
			invoke osvm.jit_seal
			if res <s 0 then
				goto .publish_slab_fail
			end

			// Commit bump cursor, liveness count, and published byte total
			t0:32 = mem32[slab_s + JitSlab.used]
			t0 += need_s
			mem32[slab_s + JitSlab.used] = t0:32
			t0:32 = mem32[slab_s + JitSlab.live_count]
			t0 += 1
			mem32[slab_s + JitSlab.live_count] = t0:32
			t0 = mem64[pool_s + JitSlabPool.bytes_published]
			t0 += need_s
			mem64[pool_s + JitSlabPool.bytes_published] = t0
			res = mem64[stack + frame.dst_v]
			res1 = 0
			goto .publish_done

			.publish_slab_fail:
			t0:32 = mem32[slab_s + JitSlab.live_count]
			if t0 ~= 0 then
				// Never leave a live slab writable: re-seal the whole slab
				a0 = mem64[slab_s + JitSlab.base]
				movi @a1, SLAB_BYTES
				a2 = mem64[pool_s + JitSlabPool.jit_procs]
				invoke osvm.jit_seal
				res = 0
				res1 = 0
				goto .publish_done
			end
			// No live allocations reference this slab: release it and clear slot
			a0 = mem64[slab_s + JitSlab.base]
			movi @a1, SLAB_BYTES
			invoke osvm.jit_free
			t0 = 0
			mem64[slab_s + JitSlab.base] = t0
			mem32[slab_s + JitSlab.used] = t0:32
			mem32[slab_s + JitSlab.live_count] = t0:32
			t0:32 = mem32[pool_s + JitSlabPool.active_slabs]
			if t0 >u 0 then
				t0 -= 1
			end
			mem32[pool_s + JitSlabPool.active_slabs] = t0:32
			t0 = mem64[pool_s + JitSlabPool.bytes_mapped]
			movi @t1, SLAB_BYTES
			if t0 >=u t1 then
				t0 -= t1
			else
				t0 = 0
			end
			mem64[pool_s + JitSlabPool.bytes_mapped] = t0
			res = 0
			res1 = 0
			goto .publish_done

			.publish_direct:
			// Dedicated mapping: map_sz = align_up(len, PAGE_BYTES), overflow-checked
			t0 = len_s
			t0 += PAGE_BYTES - 1
			if t0 <u len_s then
				goto .publish_fail
			end
			t0 &= -PAGE_BYTES
			if t0 == 0 then
				goto .publish_fail
			end
			mem64[stack + frame.msz] = t0
			a0 = t0
			invoke osvm.jit_alloc
			if res == 0 then
				goto .publish_fail
			end
			mem64[stack + frame.base_v] = res
			a0 := res
			a1 = mem64[stack + frame.msz]
			a2 = mem64[pool_s + JitSlabPool.jit_procs]
			invoke osvm.jit_write_begin
			if res <s 0 then
				goto .publish_direct_fail
			end
			a0 = mem64[stack + frame.base_v]
			a1 = src_s
			a2 = len_s
			invoke mem.copy
			a0 = mem64[stack + frame.base_v]
			a1 = mem64[stack + frame.msz]
			a2 = mem64[pool_s + JitSlabPool.jit_procs]
			invoke osvm.jit_seal
			if res <s 0 then
				goto .publish_direct_fail
			end
			t0 = mem64[pool_s + JitSlabPool.bytes_published]
			t0 += len_s
			mem64[pool_s + JitSlabPool.bytes_published] = t0
			t0 = mem64[pool_s + JitSlabPool.bytes_mapped]
			t1 = mem64[stack + frame.msz]
			t0 += t1
			mem64[pool_s + JitSlabPool.bytes_mapped] = t0
			res = mem64[stack + frame.base_v]
			res1 = mem64[stack + frame.msz]
			goto .publish_done

			.publish_direct_fail:
			a0 = mem64[stack + frame.base_v]
			a1 = mem64[stack + frame.msz]
			invoke osvm.jit_free
			.publish_fail:
			res = 0
			res1 = 0
			.publish_done:
		end
		ret
	end

free:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let pool_s @ abi.s0, rx_s @ abi.s1, hsz_s @ abi.s2, slab_s @ abi.s3

		if a0 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(end_v: u64), align 16
			pool_s = a0
			rx_s = a1
			hsz_s = a2

			if hsz_s >u 0 then
				goto .free_direct
			end

			// Shared slab lookup by [base, base + SLAB_BYTES)
			slab_s = mem64[pool_s + JitSlabPool.slabs]
			if slab_s == 0 then
				goto .free_not_found
			end
			t0:32 = mem32[pool_s + JitSlabPool.slab_cap]
			if t0 == 0 then
				goto .free_not_found
			end
			t0 <<= 4
			t1 = slab_s
			t1 += t0
			mem64[stack + frame.end_v] = t1
			.free_scan:
			t1 = mem64[stack + frame.end_v]
			if slab_s >=u t1 then
				goto .free_not_found
			end
			t0 = mem64[slab_s + JitSlab.base]
			if t0 == 0 then
				slab_s += JitSlab.SIZE
				goto .free_scan
			end
			if rx_s <u t0 then
				slab_s += JitSlab.SIZE
				goto .free_scan
			end
			t1 = rx_s
			t1 -= t0
			movi @t0, SLAB_BYTES
			if t1 <u t0 then
				goto .free_found_slab
			end
			slab_s += JitSlab.SIZE
			goto .free_scan

			.free_found_slab:
			t0:32 = mem32[slab_s + JitSlab.live_count]
			if t0 == 0 then
				goto .free_not_found
			end
			t0 -= 1
			mem32[slab_s + JitSlab.live_count] = t0:32
			if t0 ~= 0 then
				res = 0
				goto .free_done
			end
			// Last live allocation freed
			t0:32 = mem32[pool_s + JitSlabPool.active_slabs]
			movi @t1, 1
			if t0 >u t1 then
				// Other slabs remain mapped: unmap this one and clear its slot
				a0 = mem64[slab_s + JitSlab.base]
				movi @a1, SLAB_BYTES
				invoke osvm.jit_free
				t0 = 0
				mem64[slab_s + JitSlab.base] = t0
				mem32[slab_s + JitSlab.used] = t0:32
				mem32[slab_s + JitSlab.live_count] = t0:32
				t0:32 = mem32[pool_s + JitSlabPool.active_slabs]
				if t0 >u 0 then
					t0 -= 1
				end
				mem32[pool_s + JitSlabPool.active_slabs] = t0:32
				t0 = mem64[pool_s + JitSlabPool.bytes_mapped]
				movi @t1, SLAB_BYTES
				if t0 >=u t1 then
					t0 -= t1
				else
					t0 = 0
				end
				mem64[pool_s + JitSlabPool.bytes_mapped] = t0
			else
				// Keep the sole mapped slab warm: reset cursor for zero-syscall reuse
				t0 = 0
				mem32[slab_s + JitSlab.used] = t0:32
			end
			res = 0
			goto .free_done

			.free_direct:
			a0 = rx_s
			a1 = hsz_s
			invoke osvm.jit_free
			if res >=s 0 then
				t0 = mem64[pool_s + JitSlabPool.bytes_mapped]
				if t0 >=u hsz_s then
					t0 -= hsz_s
				else
					t0 = 0
				end
				mem64[pool_s + JitSlabPool.bytes_mapped] = t0
			end
			goto .free_done

			.free_not_found:
			res = -1
			.free_done:
		end
		ret
	end

destroy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0
		let pool_s @ abi.s0, slabs_s @ abi.s1, cap_s @ abi.s2, slab_s @ abi.s3

		if a0 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			pool_s = a0
			slabs_s = mem64[pool_s + JitSlabPool.slabs]
			if slabs_s ~= 0 then
				t0:32 = mem32[pool_s + JitSlabPool.slab_cap]
				cap_s = t0
				slab_s = slabs_s
				while cap_s ~= 0 do
					t0 = mem64[slab_s + JitSlab.base]
					if t0 ~= 0 then
						a0 = t0
						movi @a1, SLAB_BYTES
						invoke osvm.jit_free
						t0 = 0
						mem64[slab_s + JitSlab.base] = t0
						mem32[slab_s + JitSlab.used] = t0:32
						mem32[slab_s + JitSlab.live_count] = t0:32
					end
					slab_s += JitSlab.SIZE
					cap_s -= 1
				end
			end
			t0 = 0
			mem32[pool_s + JitSlabPool.active_slabs] = t0:32
			mem64[pool_s + JitSlabPool.bytes_mapped] = t0
		end
		ret
	end

stats:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0, res1 @ abi.ret1

		if a0 == 0 then
			res = 0
			res1 = 0
			ret
		end
		res1 = mem64[a0 + JitSlabPool.bytes_mapped]
		res = mem64[a0 + JitSlabPool.bytes_published]
		ret
	end

end
