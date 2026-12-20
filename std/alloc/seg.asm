// std/alloc/seg.asm — Layer 1: Freestanding 32-Bin Segregated Free-List Allocator
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 canonical ABIs (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64).
// Regions: text
//
// Design:
//   - Caller-owned SegAlloc struct + optional initial arena (base, size) + optional SegHooks
//     for dynamic segment acquisition/release via alloc_pages / free_pages callbacks.
//   - Exact 16-byte user pointer alignment: block headers sit at (addr % 16 == 8), so payload
//     (blk + 8) is always 16-byte aligned.
//   - 32 segregated doubly-linked free-list bins with a 32-bit occupancy bitmask:
//       bins  0..15: exact 16-byte classes (32, 48, 64, ..., 272 bytes)
//       bins 16..31: power-of-2 classes (288..511, 512..1023, ..., >= 8 MiB)
//   - Immediate boundary-tag coalescing with both physical neighbors on seg_free.
//   - In-place shrink (with tail split & forward coalesce) and in-place forward grow in seg_realloc.

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

MIN_BLOCK      = 32
MIN_ARENA      = 64
NUM_BINS       = 32

FLAG_USED      = 1
FLAG_PREV_USED = 2

struct SegHooks, layout=c
	ctx:         u64   // +0   opaque context passed to callbacks
	alloc_pages: u64   // +8   fn(ctx: *u8, min_bytes: usize) -> (ptr: *u8, actual_bytes: usize)
	free_pages:  u64   // +16  fn(ctx: *u8, ptr: *u8, size: usize)
end
assert SegHooks.SIZE == 24
assert SegHooks.ALIGN == 8
assert SegHooks.ctx == 0
assert SegHooks.alloc_pages == 8
assert SegHooks.free_pages == 16

struct SegAlloc, layout=c
	bin_mask:    u32     // +0   bit i == 1 iff bins[i] != 0
	_pad0:       u32     // +4
	bytes_used:  u64     // +8   allocated block bytes (incl. 8B block headers)
	bytes_total: u64     // +16  total usable block bytes across all segments
	dyn_segs:    u64     // +24  linked list head of dynamically allocated segments
	hook_ctx:    u64     // +32  copied from SegHooks.ctx
	alloc_pages: u64     // +40  copied from SegHooks.alloc_pages
	free_pages:  u64     // +48  copied from SegHooks.free_pages
	bins:        u64[32] // +56  32 segregated doubly-linked free-list heads (256B)
end
assert SegAlloc.SIZE == 312
assert SegAlloc.ALIGN == 8
assert SegAlloc.bin_mask == 0
assert SegAlloc.bytes_used == 8
assert SegAlloc.bytes_total == 16
assert SegAlloc.dyn_segs == 24
assert SegAlloc.hook_ctx == 32
assert SegAlloc.alloc_pages == 40
assert SegAlloc.free_pages == 48
assert SegAlloc.bins == 56

// Internal segment header (24 bytes at 16-byte aligned segment base; first block at +24)
struct _SegHdr, layout=c
	next_seg: u64 // +0   next dynamic segment (0 for initial arena or tail)
	raw_base: u64 // +8   original pointer returned by alloc_pages
	raw_size: u64 // +16  original byte length returned by alloc_pages
end
assert _SegHdr.SIZE == 24

// ============================================================================
// Callback & Routine Contracts (Unified Portable 6-ABI)
// ============================================================================

contract _cb_alloc_pages
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _cb_free_pages
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		contract _seg_bin_index
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _seg_bin_insert
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
			stack_max 64
			stack_net 0
		end

		contract _seg_bin_unlink
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
			stack_max 64
			stack_net 0
		end

		contract _seg_add_segment
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
			stack_max 144
			stack_net 0
		end

		contract _seg_find_block
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
			stack_max 80
			stack_net 0
		end

		// hydro: function seg_init(a: *SegAlloc, base: *u8, size: usize, hooks: *const SegHooks): bool
		contract seg_init
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function seg_destroy(a: *SegAlloc)
		contract seg_destroy
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function seg_alloc(a: *SegAlloc, size: usize): *u8
		contract seg_alloc
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function seg_free(a: *SegAlloc, ptr: *u8)
		contract seg_free
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
			stack_max 144
			stack_net 0
		end

		// hydro: function seg_realloc(a: *SegAlloc, ptr: *u8, new_size: usize): *u8
		contract seg_realloc
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function seg_stats(a: *const SegAlloc): (usize, usize)
		contract seg_stats
			inputs    abi.arg0
			outputs   abi.ret0, abi.ret1
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// ============================================================================
		// Code Region
		// ============================================================================

		region text, align=16

		// Compute segregated bin index 0..31 for a 16-byte aligned block size >= 32.
		_seg_bin_index:
			do
				let sz @ abi.arg0, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if sz <=u 272 then
					t0 = sz
					t0 -= 32
					t0 >>= 4
					r0 = t0
					ret
				end

				t0 = sz
				t0 >>= 9
				if t0 == 0 then
					r0 = 16
					ret
				end
				if_arch x86
					bsr @t1, @t0
					add @t1, 17
				elseif_arch aarch64
					clz @t1, @t0
					mov @t0, 80
					sub @t1, @t0, @t1
				end
				if t1 >u 31 then
					t1 = 31
				end
				r0 = t1
				ret
			end

		// Insert free block blk into its size-class bin and write its boundary-tag footer.
		_seg_bin_insert:
			do
				let a_in @ abi.arg0, blk_in @ abi.arg1
				let a @ abi.s0, blk @ abi.s1, sz @ abi.s2
				let a0 @ abi.arg0, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					a   := a_in
					blk := blk_in

					sz = mem64[blk]
					movi @t0, -16
					sz &= t0

					// Write boundary-tag footer at blk + sz - 8
					t0 = blk
					t0 += sz
					t0 -= 8
					mem64[t0] = sz

					// Find bin index
					a0 := sz
					invoke _seg_bin_index

					// Set bit in bin_mask
					t0 = 1
					if_arch x86
						mov ecx, @r0:32
						shl @t0, cl
					elseif_arch aarch64
						lsl @t0, @t0, @r0
					end
					t1 = mem32[a + SegAlloc.bin_mask]
					t1 |= t0
					mem32[a + SegAlloc.bin_mask] = t1:32

					// Head-insert into a.bins[r0]
					t0 = r0
					t0 <<= 3
					t0 += SegAlloc.bins
					t0 += a
					t1 = mem64[t0]
					mem64[blk + 8] = t1
					a0 = 0
					mem64[blk + 16] = a0
					if t1 ~= 0 then
						mem64[t1 + 16] = blk
					end
					mem64[t0] = blk
				end
				ret
			end

		// Unlink free block blk from its size-class bin.
		_seg_bin_unlink:
			do
				let a_in @ abi.arg0, blk_in @ abi.arg1
				let a @ abi.s0, blk @ abi.s1, nxt @ abi.s2
				let a0 @ abi.arg0, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					a   := a_in
					blk := blk_in

					nxt = mem64[blk + 8]
					t0 = mem64[blk + 16]

					if t0 ~= 0 then
						mem64[t0 + 8] = nxt
					else
						a0 = mem64[blk]
						movi @t1, -16
						a0 &= t1
						invoke _seg_bin_index

						t1 = r0
						t1 <<= 3
						t1 += SegAlloc.bins
						t1 += a
						mem64[t1] = nxt

						if nxt == 0 then
							t0 = 1
							if_arch x86
								mov ecx, @r0:32
								shl @t0, cl
							elseif_arch aarch64
								lsl @t0, @t0, @r0
							end
							movi @t1, -1
							t0 ~= t1
							t1 = mem32[a + SegAlloc.bin_mask]
							t1 &= t0
							mem32[a + SegAlloc.bin_mask] = t1:32
						end
					end

					if nxt ~= 0 then
						t0 = mem64[blk + 16]
						mem64[nxt + 16] = t0
					end

					t0 = 0
					mem64[blk + 8] = t0
					mem64[blk + 16] = t0
				end
				ret
			end

		// Register a raw memory region as a segment (is_dyn: 0 = initial arena, 1 = dynamic segment).
		// Returns 1 on success, 0 if region is too small or invalid.
		_seg_add_segment:
			do
				let a_in @ abi.arg0, raw_in @ abi.arg1, rsz_in @ abi.arg2, dyn_in @ abi.arg3
				let a @ abi.s0, raw @ abi.s1, rsz @ abi.s2, is_dyn @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if a_in == 0 then
					r0 = 0
					ret
				end
				if raw_in == 0 then
					r0 = 0
					ret
				end
				if rsz_in <u MIN_ARENA then
					r0 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					a      := a_in
					raw    := raw_in
					rsz    := rsz_in
					is_dyn := dyn_in

					// Check raw + rsz overflow
					t1 = raw
					t1 += rsz
					if t1 <u raw then
						r0 = 0
						goto .done
					end

					// Align start up to 16, end down to 16
					t0 = raw
					t0 += 15
					if t0 <u raw then
						r0 = 0
						goto .done
					end
					movi @a0, -16
					t0 &= a0
					t1 &= a0

					if t1 <=u t0 then
						r0 = 0
						goto .done
					end
					a0 = t1
					a0 -= t0
					if a0 <u MIN_ARENA then
						r0 = 0
						goto .done
					end

					// Write _SegHdr at aligned base t0
					if is_dyn ~= 0 then
						a1 = mem64[a + SegAlloc.dyn_segs]
						mem64[t0 + _SegHdr.next_seg] = a1
						mem64[a + SegAlloc.dyn_segs] = t0
					else
						a1 = 0
						mem64[t0 + _SegHdr.next_seg] = a1
					end
					mem64[t0 + _SegHdr.raw_base] = raw
					mem64[t0 + _SegHdr.raw_size] = rsz

					// Initial free block at t0 + 24, size = (t1 - t0) - 32
					a0 -= 32
					a1 = t0
					a1 += 24
					t0 = a0
					t0 |= FLAG_PREV_USED
					mem64[a1] = t0

					// Epilogue sentinel at t1 - 8: USED=1, PREV_USED=0
					t1 -= 8
					t0 = FLAG_USED
					mem64[t1] = t0

					// Account usable bytes
					t0 = mem64[a + SegAlloc.bytes_total]
					t0 += a0
					mem64[a + SegAlloc.bytes_total] = t0

					// Insert initial free block into its bin
					a0 := a
					invoke _seg_bin_insert
					r0 = 1
					.done:
				end
				ret
			end

		// Find a free block with block_size >= needed. Returns block pointer or 0.
		_seg_find_block:
			do
				let a_in @ abi.arg0, need_in @ abi.arg1
				let a @ abi.s0, need @ abi.s1, bin @ abi.s2, mask @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					a    := a_in
					need := need_in

					a0 := need
					invoke _seg_bin_index
					bin := r0

					mask = mem32[a + SegAlloc.bin_mask]
					t0 = mask
					if_arch x86
						mov ecx, @bin:32
						shr @t0, cl
					elseif_arch aarch64
						lsr @t0, @t0, @bin
					end
					if t0 == 0 then
						r0 = 0
						goto .done
					end

					// Check exact bin first (bins 0..15 hold exact 16-byte classes -> O(1) immediate hit;
					// bins 16..31 hold power-of-2 ranges so scan until block_size >= need).
					t1 = t0
					t1 &= 1
					if t1 ~= 0 then
						t1 = bin
						t1 <<= 3
						t1 += SegAlloc.bins
						t1 += a
						r0 = mem64[t1]
						if bin <u 16 then
							goto .done
						end
						while r0 ~= 0 do
							t1 = mem64[r0]
							movi @a1, -16
							t1 &= a1
							if t1 >=u need then
								goto .done
							end
							r0 = mem64[r0 + 8]
						end
					end

					// Jump directly to lowest strictly larger non-empty bin via bsf / rbit+clz
					// (every block in a strictly larger bin is guaranteed >= need).
					bin += 1
					t0 >>= 1
					if t0 ~= 0 then
						if_arch x86
							bsf @t1, @t0
						elseif_arch aarch64
							rbit @t1, @t0
							clz @t1, @t1
						end
						bin += t1
						t1 = bin
						t1 <<= 3
						t1 += SegAlloc.bins
						t1 += a
						r0 = mem64[t1]
						goto .done
					end
					r0 = 0
					.done:
				end
				ret
			end

		// Initialize a SegAlloc with an optional initial arena (base, size) and optional SegHooks.
		// Returns true on success; returns false if a == 0, or if neither a valid arena nor alloc_pages hook is provided.
		seg_init: // advise:ignore prefix-stutter
			do
				let a_in @ abi.arg0, base_in @ abi.arg1, sz_in @ abi.arg2, hooks_in @ abi.arg3
				let a @ abi.s0, base @ abi.s1, sz @ abi.s2, hooks @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if a_in == 0 then
					r0 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					a     := a_in
					base  := base_in
					sz    := sz_in
					hooks := hooks_in

					// Zero entire SegAlloc struct (312 bytes = 39 u64s)
					t0 = 0
					t1 = 0
					while t0 <u SegAlloc.SIZE do
						a0 = a
						a0 += t0
						mem64[a0] = t1
						t0 += 8
					end

					// Copy optional hooks
					if hooks ~= 0 then
						t0 = mem64[hooks + SegHooks.ctx]
						mem64[a + SegAlloc.hook_ctx] = t0
						t0 = mem64[hooks + SegHooks.alloc_pages]
						mem64[a + SegAlloc.alloc_pages] = t0
						t0 = mem64[hooks + SegHooks.free_pages]
						mem64[a + SegAlloc.free_pages] = t0
					end

					// Add initial arena if provided
					if base ~= 0 then
						a0 := a
						a1 := base
						a2 := sz
						a3 = 0
						invoke _seg_add_segment
						if r0 == 0 then
							goto .done
						end
						r0 = 1
						goto .done
					end

					// No initial arena: valid only if alloc_pages hook is configured
					t0 = mem64[a + SegAlloc.alloc_pages]
					if t0 ~= 0 then
						r0 = 1
					else
						r0 = 0
					end
					.done:
				end
				ret
			end

		// Release all dynamically acquired segments via free_pages hook and zero SegAlloc.
		// The caller's initial arena (if any) is never passed to free_pages.
		seg_destroy: // advise:ignore prefix-stutter
			do
				let a_in @ abi.arg0
				let a @ abi.s0, seg @ abi.s1, nxt @ abi.s2, free_fn @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let t0 @ abi.t0, t1 @ abi.t1

				if a_in == 0 then
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					a       := a_in
					free_fn = mem64[a + SegAlloc.free_pages]
					seg     = mem64[a + SegAlloc.dyn_segs]

					if free_fn ~= 0 then
						while seg ~= 0 do
							nxt = mem64[seg + _SegHdr.next_seg]
							a0  = mem64[a + SegAlloc.hook_ctx]
							a1  = mem64[seg + _SegHdr.raw_base]
							a2  = mem64[seg + _SegHdr.raw_size]
							invoke_ind @free_fn // advise:contract _cb_free_pages
							seg := nxt
						end
					end

					// Zero SegAlloc struct
					t0 = 0
					t1 = 0
					while t0 <u SegAlloc.SIZE do
						a0 = a
						a0 += t0
						mem64[a0] = t1
						t0 += 8
					end
				end
				ret
			end

		// Allocate a 16-byte aligned block of at least size bytes. Returns 0 on OOM or size == 0.
		seg_alloc: // advise:ignore prefix-stutter
			do
				let a_in @ abi.arg0, sz_in @ abi.arg1
				let a @ abi.s0, need @ abi.s1, blk @ abi.s2, bsz @ abi.s3, rem @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, r1 @ abi.ret1
				let t0 @ abi.t0, t1 @ abi.t1

				if a_in == 0 then
					r0 = 0
					ret
				end
				if sz_in == 0 then
					r0 = 0
					ret
				end
				// Overflow guard for align_up_16(sz_in + 8) + 64
				movi @t0, 0xFFFFFFFFFFFFFF80
				if sz_in >u t0 then
					r0 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					a := a_in

					// needed = max(32, align_up_16(sz_in + 8))
					need = sz_in
					need += 23
					movi @t0, -16
					need &= t0
					if need <u MIN_BLOCK then
						need = MIN_BLOCK
					end

					a0 := a
					a1 := need
					invoke _seg_find_block
					blk := r0

					// If no suitable block, try dynamic segment growth via alloc_pages hook
					if blk == 0 then
						t0 = mem64[a + SegAlloc.alloc_pages]
						if t0 == 0 then
							r0 = 0
							goto .done
						end
						a0 = mem64[a + SegAlloc.hook_ctx]
						a1 = need
						a1 += 64
						invoke_ind @t0 // advise:contract _cb_alloc_pages
						bsz := r0
						rem := r1
						if bsz == 0 then
							r0 = 0
							goto .done
						end
						t0 = need
						t0 += 32
						if rem <u t0 then
							// Returned segment too small to satisfy request; still register if >= MIN_ARENA
							if rem >=u MIN_ARENA then
								a0 := a
								a1 := bsz
								a2 := rem
								a3 = 1
								invoke _seg_add_segment
							end
							r0 = 0
							goto .done
						end
						a0 := a
						a1 := bsz
						a2 := rem
						a3 = 1
						invoke _seg_add_segment
						if r0 == 0 then
							r0 = 0
							goto .done
						end
						a0 := a
						a1 := need
						invoke _seg_find_block
						blk := r0
						if blk == 0 then
							r0 = 0
							goto .done
						end
					end

					// Unlink chosen block
					a0 := a
					a1 := blk
					invoke _seg_bin_unlink

					bsz = mem64[blk]
					movi @t0, -16
					bsz &= t0
					rem = bsz
					rem -= need

					if rem >=u MIN_BLOCK then
						// Split block: allocated prefix [blk, blk + need), free tail [blk + need, blk + bsz)
						t0 = need
						t0 |= FLAG_USED
						t0 |= FLAG_PREV_USED
						mem64[blk] = t0

						t1 = blk
						t1 += need
						t0 = rem
						t0 |= FLAG_PREV_USED
						mem64[t1] = t0

						a0 := a
						a1 := t1
						invoke _seg_bin_insert

						t0 = mem64[a + SegAlloc.bytes_used]
						t0 += need
						mem64[a + SegAlloc.bytes_used] = t0
					else
						// Use entire block
						t0 = bsz
						t0 |= FLAG_USED
						t0 |= FLAG_PREV_USED
						mem64[blk] = t0

						// Set PREV_USED on next block
						t1 = blk
						t1 += bsz
						t0 = mem64[t1]
						t0 |= FLAG_PREV_USED
						mem64[t1] = t0

						t0 = mem64[a + SegAlloc.bytes_used]
						t0 += bsz
						mem64[a + SegAlloc.bytes_used] = t0
					end

					r0 = blk
					r0 += 8
					.done:
				end
				ret
			end

		// Free a previously allocated pointer with immediate bidirectional boundary-tag coalescing.
		seg_free: // advise:ignore prefix-stutter
			do
				let a_in @ abi.arg0, ptr_in @ abi.arg1
				let a @ abi.s0, blk @ abi.s1, bsz @ abi.s2, hdr @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1
				let t0 @ abi.t0, t1 @ abi.t1

				if a_in == 0 then
					ret
				end
				if ptr_in == 0 then
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					a   := a_in
					blk = ptr_in
					blk -= 8
					hdr = mem64[blk]

					// Guard against freeing an already-free block
					t0 = hdr
					t0 &= FLAG_USED
					if t0 == 0 then
						goto .done
					end

					bsz = hdr
					movi @t0, -16
					bsz &= t0

					t0 = mem64[a + SegAlloc.bytes_used]
					t0 -= bsz
					mem64[a + SegAlloc.bytes_used] = t0

					// Coalesce with next physical block if free
					a1 = blk
					a1 += bsz
					t0 = mem64[a1]
					t1 = t0
					t1 &= FLAG_USED
					if t1 == 0 then
						movi @t1, -16
						t0 &= t1
						bsz += t0
						a0 := a
						invoke _seg_bin_unlink
					end

					// Coalesce with previous physical block if free
					t0 = hdr
					t0 &= FLAG_PREV_USED
					if t0 == 0 then
						t0 = mem64[blk - 8]
						blk -= t0
						bsz += t0
						a0 := a
						a1 := blk
						invoke _seg_bin_unlink
					end

					// Mark coalesced block free (predecessor is guaranteed used)
					t0 = bsz
					t0 |= FLAG_PREV_USED
					mem64[blk] = t0

					// Clear PREV_USED on the block immediately following the coalesced free block
					t1 = blk
					t1 += bsz
					t0 = mem64[t1]
					movi @a0, -3
					t0 &= a0
					mem64[t1] = t0

					// Insert coalesced free block into bin (also writes footer)
					a0 := a
					a1 := blk
					invoke _seg_bin_insert
					.done:
				end
				ret
			end

		// Resize an allocation in-place (shrink with split or forward grow) or relocate preserving payload.
		seg_realloc: // advise:ignore prefix-stutter
			do
				let a_in @ abi.arg0, ptr_in @ abi.arg1, nsz_in @ abi.arg2
				let a @ abi.s0, blk @ abi.s1, bsz @ abi.s2, need @ abi.s3, nsz @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if a_in == 0 then
					r0 = 0
					ret
				end
				if ptr_in == 0 then
					a1 := nsz_in
					tail_invoke seg_alloc
				end
				if nsz_in == 0 then
					frame save abi.lr, align 16
						invoke seg_free
						r0 = 0
					end
					ret
				end
				movi @t0, 0xFFFFFFFFFFFFFF80
				if nsz_in >u t0 then
					r0 = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prev_used: u64, new_ptr: u64), align 16
					a   := a_in
					nsz := nsz_in
					blk = ptr_in
					blk -= 8

					// needed = max(32, align_up_16(nsz + 8))
					need = nsz
					need += 23
					movi @t0, -16
					need &= t0
					if need <u MIN_BLOCK then
						need = MIN_BLOCK
					end

					t0 = mem64[blk]
					t1 = t0
					t1 &= FLAG_PREV_USED
					mem64[stack + frame.prev_used] = t1
					movi @t1, -16
					bsz = t0
					bsz &= t1

					// Case 1: Shrink or same size
					if need <=u bsz then
						t0 = bsz
						t0 -= need
						if t0 >=u MIN_BLOCK then
							// Shrink current block
							t1 = mem64[stack + frame.prev_used]
							t1 |= need
							t1 |= FLAG_USED
							mem64[blk] = t1

							// Update bytes_used -= rem
							t1 = mem64[a + SegAlloc.bytes_used]
							t1 -= t0
							mem64[a + SegAlloc.bytes_used] = t1

							// Build tail free block at blk + need, coalescing forward if next is free
							a1 = blk
							a1 += bsz
							a2 = mem64[a1]
							t1 = a2
							t1 &= FLAG_USED
							if t1 == 0 then
								movi @t1, -16
								a2 &= t1
								t0 += a2
								// Preserve t0 across unlink in new_ptr local temporarily
								mem64[stack + frame.new_ptr] = t0
								a0 := a
								invoke _seg_bin_unlink
								t0 = mem64[stack + frame.new_ptr]
							end

							a1 = blk
							a1 += need
							t1 = t0
							t1 |= FLAG_PREV_USED
							mem64[a1] = t1

							// Clear PREV_USED on block after tail
							a2 = a1
							a2 += t0
							t1 = mem64[a2]
							movi @a0, -3
							t1 &= a0
							mem64[a2] = t1

							a0 := a
							invoke _seg_bin_insert
						end
						r0 = blk
						r0 += 8
						goto .done
					end

					// Case 2: Try in-place forward grow into free next block
					a1 = blk
					a1 += bsz
					t0 = mem64[a1]
					t1 = t0
					t1 &= FLAG_USED
					if t1 == 0 then
						movi @t1, -16
						t0 &= t1
						t1 = bsz
						t1 += t0
						if t1 >=u need then
							// Save combined size in new_ptr local across unlink
							mem64[stack + frame.new_ptr] = t1
							a0 := a
							invoke _seg_bin_unlink

							t1 = mem64[stack + frame.new_ptr]
							t0 = t1
							t0 -= need
							if t0 >=u MIN_BLOCK then
								// Split combined block
								a0 = mem64[stack + frame.prev_used]
								a0 |= need
								a0 |= FLAG_USED
								mem64[blk] = a0

								// bytes_used += (need - bsz)
								a0 = need
								a0 -= bsz
								a2 = mem64[a + SegAlloc.bytes_used]
								a2 += a0
								mem64[a + SegAlloc.bytes_used] = a2

								a1 = blk
								a1 += need
								a0 = t0
								a0 |= FLAG_PREV_USED
								mem64[a1] = a0

								a0 := a
								invoke _seg_bin_insert
							else
								// Consume entire combined block
								a0 = mem64[stack + frame.prev_used]
								a0 |= t1
								a0 |= FLAG_USED
								mem64[blk] = a0

								// bytes_used += (combined - bsz)
								a0 = t1
								a0 -= bsz
								a2 = mem64[a + SegAlloc.bytes_used]
								a2 += a0
								mem64[a + SegAlloc.bytes_used] = a2

								// Set PREV_USED on block after combined
								a1 = blk
								a1 += t1
								a0 = mem64[a1]
								a0 |= FLAG_PREV_USED
								mem64[a1] = a0
							end
							r0 = blk
							r0 += 8
							goto .done
						end
					end

					// Case 3: Fallback allocate new block, copy payload, free old block
					a0 := a
					a1 := nsz
					invoke seg_alloc
					if r0 == 0 then
						goto .done
					end
					mem64[stack + frame.new_ptr] = r0

					// Copy min(bsz - 8, nsz) bytes from (blk + 8) to r0
					a0 := r0
					a1 = blk
					a1 += 8
					a2 = bsz
					a2 -= 8
					if nsz <u a2 then
						a2 := nsz
					end
					while a2 >=u 8 do
						t0 = mem64[a1]
						mem64[a0] = t0
						a0 += 8
						a1 += 8
						a2 -= 8
					end
					while a2 ~= 0 do
						t0 = mem8[a1]
						mem8[a0] = t0
						a0 += 1
						a1 += 1
						a2 -= 1
					end

					a0 := a
					a1 = blk
					a1 += 8
					invoke seg_free
					r0 = mem64[stack + frame.new_ptr]
					.done:
				end
				ret
			end

		// Return (bytes_used, bytes_total) for the allocator.
		seg_stats: // advise:ignore prefix-stutter
			do
				let a @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
				let t0 @ abi.t0

				if a == 0 then
					r0 = 0
					r1 = 0
					ret
				end
				t0 = a
				r0 = mem64[t0 + SegAlloc.bytes_used]
				r1 = mem64[t0 + SegAlloc.bytes_total]
				ret
			end

		end
