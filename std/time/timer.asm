// std/time/timer.asm — Layer 1: Freestanding Nanosecond Monotonic Binary Min-Heap Timer Queue & Stopwatch
// Dependencies: none (genuinely freestanding, zero OS, zero hidden allocation, 0 bytes emitted on import)
// Portable across all 6 canonical ABIs (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64).
// Regions: text
//
// Design:
//   - Binary min-heap keyed by 64-bit unsigned nanosecond deadlines (deadline_ns) with O(1) peek,
//     O(log N) schedule/pop_ready, and O(N) search + O(log N) heap-restoring cancel by timer ID.
//   - Overflow-safe deadline saturation (sat_add(now_ns, delay_ns)) prevents u64 wraparound bugs.
//   - Supports both caller-owned fixed buffers (tq_init, zero alloc) and pluggable allocator hooks
//     (tq_init_alloc / tq_destroy, uncapped 2x dynamic growth).
//   - Strictly monotonic non-decreasing Stopwatch clamping backward clock jumps safely.

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

TQ_DEFAULT_CAP = 16
TQ_MAX_CAP     = 0x40000000

struct TimerEntry, layout=c
	deadline_ns: u64 // +0   monotonic nanosecond deadline (saturated)
	interval_ns: u64 // +8   periodic repeat interval in ns (0 = one-shot)
	user_data:   u64 // +16  opaque caller payload
	id:          u32 // +24  unique non-zero timer handle (>= 1)
	flags:       u32 // +28  reserved / caller flags
end
assert TimerEntry.SIZE == 32
assert TimerEntry.ALIGN == 8
assert TimerEntry.deadline_ns == 0
assert TimerEntry.interval_ns == 8
assert TimerEntry.user_data == 16
assert TimerEntry.id == 24
assert TimerEntry.flags == 28

struct TimerHooks, layout=c
	alloc_fn: u64 // +0   fn(ctx: *u8, size: usize) -> *u8
	free_fn:  u64 // +8   fn(ctx: *u8, ptr: *u8, size: usize)
	ctx:      u64 // +16  opaque context passed to alloc_fn / free_fn
end
assert TimerHooks.SIZE == 24
assert TimerHooks.ALIGN == 8
assert TimerHooks.alloc_fn == 0
assert TimerHooks.free_fn == 8
assert TimerHooks.ctx == 16

struct TimerQueue, layout=c
	entries: u64        // +0   *TimerEntry[cap]
	len:     u32        // +8   live timer count
	cap:     u32        // +12  allocated entry capacity
	next_id: u32        // +16  next timer ID to assign (>= 1)
	pad0:    u32        // +20  alignment padding
	hooks:   TimerHooks // +24  optional dynamic allocator callbacks
end
assert TimerQueue.SIZE == 48
assert TimerQueue.ALIGN == 8
assert TimerQueue.entries == 0
assert TimerQueue.len == 8
assert TimerQueue.cap == 12
assert TimerQueue.next_id == 16
assert TimerQueue.pad0 == 20
assert TimerQueue.hooks == 24

struct Stopwatch, layout=c
	origin_ns:     u64 // +0   initial monotonic timestamp
	last_delta_ns: u64 // +8   high-water mark for monotonic clamping
end
assert Stopwatch.SIZE == 16
assert Stopwatch.ALIGN == 8
assert Stopwatch.origin_ns == 0
assert Stopwatch.last_delta_ns == 8

// ============================================================================
// Callback & Routine Contracts (Unified Portable 6-ABI)
// ============================================================================

contract _cb_tq_alloc
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _cb_tq_free
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		contract _tq_sift_up
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.t0, abi.t1, flags
			stack_max 64
			stack_net 0
		end

		contract _tq_sift_down
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.t0, abi.t1, flags
			stack_max 80
			stack_net 0
		end

		contract _tq_grow
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function tq_init(q: *TimerQueue, buf: *TimerEntry, cap: u32)
		contract tq_init
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function tq_init_alloc(q: *TimerQueue, hooks: *const TimerHooks)
		contract tq_init_alloc
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function tq_destroy(q: *TimerQueue)
		contract tq_destroy
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// hydro: function tq_len(q: *const TimerQueue): u32
		contract tq_len
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		// hydro: function tq_schedule(q: *TimerQueue, now_ns: u64, delay_ns: u64, interval_ns: u64, user_data: u64): u32
		if_abi win64_x64
			contract tq_schedule
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end
		else
			contract tq_schedule
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end
		end

		// hydro: function tq_schedule_with_id(q: *TimerQueue, id: u32, deadline_ns: u64, interval_ns: u64, user_data: u64): bool
		if_abi win64_x64
			contract tq_schedule_with_id
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end
		else
			contract tq_schedule_with_id
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end
		end

		// hydro: function tq_cancel(q: *TimerQueue, id: u32): bool
		contract tq_cancel
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
			stack_max 160
			stack_net 0
		end

		// hydro: function tq_peek_deadline(q: *const TimerQueue): (u64, bool)
		contract tq_peek_deadline
			inputs    abi.arg0
			outputs   abi.ret0, abi.ret1
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function tq_pop_ready(q: *TimerQueue, now_ns: u64, out: *TimerEntry): bool
		contract tq_pop_ready
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
			stack_max 144
			stack_net 0
		end

		// hydro: function sw_init(sw: *Stopwatch, now_ns: u64)
		contract sw_init
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function sw_elapsed_ns(sw: *Stopwatch, now_ns: u64): u64
		contract sw_elapsed_ns
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg1, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// ============================================================================
		// Code Region
		// ============================================================================

		region text, align=16

		// Restore min-heap property upward from idx in entries[].
		_tq_sift_up:
			do
				let ent_in @ abi.arg0, idx_in @ abi.arg1
				let ent @ abi.s0, i @ abi.s1, p @ abi.s2, p_ptr @ abi.s3, i_ptr @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					ent := ent_in
					i   := idx_in
					while i >u 0 do
						p = i
						p -= 1
						p >>= 1
						p_ptr = p
						p_ptr <<= 5
						p_ptr += ent
						i_ptr = i
						i_ptr <<= 5
						i_ptr += ent
						t0 = mem64[i_ptr + TimerEntry.deadline_ns]
						t1 = mem64[p_ptr + TimerEntry.deadline_ns]
						if t0 >=u t1 then
							break
						end
						// Swap 32-byte TimerEntry at p_ptr and i_ptr
						mem64[p_ptr] = t0
						mem64[i_ptr] = t1
						t0 = mem64[p_ptr + 8]
						t1 = mem64[i_ptr + 8]
						mem64[p_ptr + 8] = t1
						mem64[i_ptr + 8] = t0
						t0 = mem64[p_ptr + 16]
						t1 = mem64[i_ptr + 16]
						mem64[p_ptr + 16] = t1
						mem64[i_ptr + 16] = t0
						t0 = mem64[p_ptr + 24]
						t1 = mem64[i_ptr + 24]
						mem64[p_ptr + 24] = t1
						mem64[i_ptr + 24] = t0
						i := p
					end
				end
				ret
			end

		// Restore min-heap property downward from idx in entries[0..cnt).
		_tq_sift_down:
			do
				let ent_in @ abi.arg0, cnt_in @ abi.arg1, idx_in @ abi.arg2
				let ent @ abi.s0, cnt @ abi.s1, i @ abi.s2, sm @ abi.s3, sm_ptr @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i_ptr: u64, r_idx: u64), align 16
					ent := ent_in
					cnt := cnt_in
					i   := idx_in
					while i <u cnt do
						sm = i
						sm <<= 1
						sm += 1
						if sm >=u cnt then
							break
						end
						sm_ptr = sm
						sm_ptr <<= 5
						sm_ptr += ent

						// Check right child = sm + 1
						t0 = sm
						t0 += 1
						if t0 <u cnt then
							mem64[stack + frame.r_idx] = t0
							t0 <<= 5
							t0 += ent
							t1 = mem64[t0 + TimerEntry.deadline_ns]
							mem64[stack + frame.i_ptr] = t0
							t0 = mem64[sm_ptr + TimerEntry.deadline_ns]
							if t1 <u t0 then
								sm = mem64[stack + frame.r_idx]
								sm_ptr = mem64[stack + frame.i_ptr]
							end
						end

						t0 = i
						t0 <<= 5
						t0 += ent
						mem64[stack + frame.i_ptr] = t0
						t1 = mem64[t0 + TimerEntry.deadline_ns]
						t0 = mem64[sm_ptr + TimerEntry.deadline_ns]
						if t1 <=u t0 then
							break
						end

						// Swap 32-byte TimerEntry at i_ptr and sm_ptr
						// Reuse cnt slot on stack? No, i_ptr is in local, use i_ptr via r_idx? No, load i_ptr into i? No, keep i = sm after swap.
						i := sm
						sm = mem64[stack + frame.i_ptr]
						mem64[sm] = t0
						mem64[sm_ptr] = t1
						t0 = mem64[sm + 8]
						t1 = mem64[sm_ptr + 8]
						mem64[sm + 8] = t1
						mem64[sm_ptr + 8] = t0
						t0 = mem64[sm + 16]
						t1 = mem64[sm_ptr + 16]
						mem64[sm + 16] = t1
						mem64[sm_ptr + 16] = t0
						t0 = mem64[sm + 24]
						t1 = mem64[sm_ptr + 24]
						mem64[sm + 24] = t1
						mem64[sm_ptr + 24] = t0
					end
				end
				ret
			end

		// Grow dynamic TimerQueue buffer 2x (starting at TQ_DEFAULT_CAP) via hooks.alloc_fn / hooks.free_fn.
		// Returns 1 on success, 0 if fixed-buffer / OOM / capacity overflow.
		_tq_grow:
			do
				let q_in @ abi.arg0
				let q @ abi.s0, new_cap @ abi.s1, new_ent @ abi.s2, old_ent @ abi.s3, old_cap @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					q := q_in
					t0 = mem64[q + TimerQueue.hooks + TimerHooks.alloc_fn]
					if t0 == 0 then
						r0 = 0
						goto .done
					end

					old_cap = mem32[q + TimerQueue.cap]
					if old_cap == 0 then
						new_cap = TQ_DEFAULT_CAP
					else
						movi @t1, TQ_MAX_CAP
						if old_cap >=u t1 then
							r0 = 0
							goto .done
						end
						new_cap = old_cap
						new_cap <<= 1
					end

					a0 = mem64[q + TimerQueue.hooks + TimerHooks.ctx]
					a1 = new_cap
					a1 <<= 5
					invoke_ind @t0 // advise:contract _cb_tq_alloc
					new_ent := r0
					if new_ent == 0 then
						r0 = 0
						goto .done
					end

					old_ent = mem64[q + TimerQueue.entries]
					a0 = mem32[q + TimerQueue.len]
					if old_ent ~= 0 then
						if a0 >u 0 then
							a0 <<= 5
							a1 = 0
							while a1 <u a0 do
								t0 = old_ent
								t0 += a1
								t1 = mem64[t0]
								t0 = new_ent
								t0 += a1
								mem64[t0] = t1
								a1 += 8
							end
						end
					end

					if old_ent ~= 0 then
						if old_cap >u 0 then
							t0 = mem64[q + TimerQueue.hooks + TimerHooks.free_fn]
							if t0 ~= 0 then
								a0 = mem64[q + TimerQueue.hooks + TimerHooks.ctx]
								a1 := old_ent
								a2 = old_cap
								a2 <<= 5
								invoke_ind @t0 // advise:contract _cb_tq_free
							end
						end
					end

					mem64[q + TimerQueue.entries] = new_ent
					mem32[q + TimerQueue.cap] = new_cap:32
					r0 = 1
					.done:
				end
				ret
			end

		// Initialize TimerQueue with caller-owned fixed buffer (zero dynamic allocation).
		tq_init:
			do
				let q @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
				let t0 @ abi.t0

				if q == 0 then
					ret
				end
				mem64[q + TimerQueue.entries] = buf
				t0 = 0
				mem32[q + TimerQueue.len] = t0:32
				if buf == 0 then
					mem32[q + TimerQueue.cap] = t0:32
				else
					mem32[q + TimerQueue.cap] = cap:32
				end
				mem32[q + TimerQueue.pad0] = t0:32
				mem64[q + TimerQueue.hooks + TimerHooks.alloc_fn] = t0
				mem64[q + TimerQueue.hooks + TimerHooks.free_fn] = t0
				mem64[q + TimerQueue.hooks + TimerHooks.ctx] = t0
				t0 = 1
				mem32[q + TimerQueue.next_id] = t0:32
				ret
			end

		// Initialize TimerQueue for dynamic 2x growth via caller allocator hooks.
		tq_init_alloc:
			do
				let q @ abi.arg0, hooks @ abi.arg1
				let t0 @ abi.t0

				if q == 0 then
					ret
				end
				t0 = 0
				mem64[q + TimerQueue.entries] = t0
				mem32[q + TimerQueue.len] = t0:32
				mem32[q + TimerQueue.cap] = t0:32
				mem32[q + TimerQueue.pad0] = t0:32
				if hooks ~= 0 then
					t0 = mem64[hooks + TimerHooks.alloc_fn]
					mem64[q + TimerQueue.hooks + TimerHooks.alloc_fn] = t0
					t0 = mem64[hooks + TimerHooks.free_fn]
					mem64[q + TimerQueue.hooks + TimerHooks.free_fn] = t0
					t0 = mem64[hooks + TimerHooks.ctx]
					mem64[q + TimerQueue.hooks + TimerHooks.ctx] = t0
				else
					mem64[q + TimerQueue.hooks + TimerHooks.alloc_fn] = t0
					mem64[q + TimerQueue.hooks + TimerHooks.free_fn] = t0
					mem64[q + TimerQueue.hooks + TimerHooks.ctx] = t0
				end
				t0 = 1
				mem32[q + TimerQueue.next_id] = t0:32
				ret
			end

		// Release dynamic TimerQueue buffer via hooks.free_fn (if present) and reset queue.
		tq_destroy:
			do
				let q_in @ abi.arg0
				let q @ abi.s0
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, align 16
					q := q_in
					if q == 0 then
						goto .done
					end
					t0 = mem64[q + TimerQueue.hooks + TimerHooks.free_fn]
					a1 = mem64[q + TimerQueue.entries]
					a2 = mem32[q + TimerQueue.cap]
					if t0 ~= 0 then
						if a1 ~= 0 then
							if a2 >u 0 then
								a0 = mem64[q + TimerQueue.hooks + TimerHooks.ctx]
								a2 <<= 5
								invoke_ind @t0 // advise:contract _cb_tq_free
							end
						end
					end
					t1 = 0
					mem64[q + TimerQueue.entries] = t1
					mem32[q + TimerQueue.len] = t1:32
					mem32[q + TimerQueue.cap] = t1:32
					mem64[q + TimerQueue.hooks + TimerHooks.alloc_fn] = t1
					mem64[q + TimerQueue.hooks + TimerHooks.free_fn] = t1
					mem64[q + TimerQueue.hooks + TimerHooks.ctx] = t1
					.done:
				end
				ret
			end

		// Return number of live timers in queue.
		tq_len:
			do
				let q @ abi.arg0, r0 @ abi.ret0

				if q == 0 then
					r0 = 0
					ret
				end
				r0 = mem32[q + TimerQueue.len]
				ret
			end

		// Schedule a new timer with overflow-safe deadline_ns = sat_add(now_ns, delay_ns).
		// Returns assigned timer ID (>= 1), or 0 on null queue / full fixed buffer / OOM.
		tq_schedule:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0
				let q @ abi.s0, due @ abi.s1, iv @ abi.s2, ud @ abi.s3, tid @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1

				if_abi win64_x64
					mov @t0, [rsp + 40]
				elseif_arch x86_64
					mov @t0, r8
				elseif_arch aarch64
					mov @t0, x4
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					q  := a0
					ud := t0
					iv := a3
					if q == 0 then
						r0 = 0
						goto .done
					end

					// Overflow-safe saturating addition: due = sat_add(now_ns, delay_ns)
					due = a1
					due += a2
					if due <u a1 then
						movi @due, 0xFFFFFFFFFFFFFFFF
					end

					t0 = mem32[q + TimerQueue.len]
					t1 = mem32[q + TimerQueue.cap]
					if t0 >=u t1 then
						a0 := q
						invoke _tq_grow
						if r0 == 0 then
							goto .done
						end
					end

					// Allocate unique non-zero u32 ID
					tid = mem32[q + TimerQueue.next_id]
					if tid == 0 then
						tid = 1
					end
					movi @t1, 0xFFFFFFFF
					if tid == t1 then
						t0 = 1
					else
						t0 = tid
						t0 += 1
					end
					mem32[q + TimerQueue.next_id] = t0:32

					// Append entry at entries[len] and sift up
					a1 = mem32[q + TimerQueue.len]
					a0 = mem64[q + TimerQueue.entries]
					t0 = a1
					t0 <<= 5
					t0 += a0
					mem64[t0 + TimerEntry.deadline_ns] = due
					mem64[t0 + TimerEntry.interval_ns] = iv
					mem64[t0 + TimerEntry.user_data] = ud
					mem32[t0 + TimerEntry.id] = tid:32
					t1 = 0
					mem32[t0 + TimerEntry.flags] = t1:32

					t1 = a1
					t1 += 1
					mem32[q + TimerQueue.len] = t1:32

					invoke _tq_sift_up
					r0 := tid
					.done:
				end
				ret
			end

		// Schedule (or reschedule) a timer with an explicit non-zero ID and absolute deadline_ns.
		// Returns true (1) on success, false (0) on invalid args / full fixed buffer / OOM.
		tq_schedule_with_id:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0
				let q @ abi.s0, tid @ abi.s1, due @ abi.s2, iv @ abi.s3, ud @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1

				if_abi win64_x64
					mov @t0, [rsp + 40]
				elseif_arch x86_64
					mov @t0, r8
				elseif_arch aarch64
					mov @t0, x4
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					q   := a0
					tid := a1
					due := a2
					iv  := a3
					ud  := t0

					tid <<= 32
					tid >>= 32
					if q == 0 then
						r0 = 0
						goto .done
					end
					if tid == 0 then
						r0 = 0
						goto .done
					end

					t0 = mem32[q + TimerQueue.len]
					t1 = mem32[q + TimerQueue.cap]
					if t0 >=u t1 then
						a0 := q
						invoke _tq_grow
						if r0 == 0 then
							goto .done
						end
					end

					a1 = mem32[q + TimerQueue.len]
					a0 = mem64[q + TimerQueue.entries]
					t0 = a1
					t0 <<= 5
					t0 += a0
					mem64[t0 + TimerEntry.deadline_ns] = due
					mem64[t0 + TimerEntry.interval_ns] = iv
					mem64[t0 + TimerEntry.user_data] = ud
					mem32[t0 + TimerEntry.id] = tid:32
					t1 = 0
					mem32[t0 + TimerEntry.flags] = t1:32

					t1 = a1
					t1 += 1
					mem32[q + TimerQueue.len] = t1:32

					invoke _tq_sift_up
					r0 = 1
					.done:
				end
				ret
			end

		// Cancel a timer by ID, restoring min-heap invariant in O(log N).
		// Returns true (1) if found and cancelled, false (0) otherwise.
		tq_cancel:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0
				let q @ abi.s0, target_id @ abi.s1, ent @ abi.s2, cnt @ abi.s3, i @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					q         := a0
					target_id := a1
					target_id <<= 32
					target_id >>= 32
					if q == 0 then
						r0 = 0
						goto .done
					end
					if target_id == 0 then
						r0 = 0
						goto .done
					end

					cnt = mem32[q + TimerQueue.len]
					if cnt == 0 then
						r0 = 0
						goto .done
					end
					ent = mem64[q + TimerQueue.entries]
					i = 0
					while i <u cnt do
						t0 = i
						t0 <<= 5
						t0 += ent
						t1 = mem32[t0 + TimerEntry.id]
						if t1 == target_id then
							goto .found
						end
						i += 1
					end
					r0 = 0
					goto .done

					.found:
					cnt -= 1
					mem32[q + TimerQueue.len] = cnt:32
					if i == cnt then
						r0 = 1
						goto .done
					end

					// Copy entries[cnt] into entries[i]
					a0 = i
					a0 <<= 5
					a0 += ent
					a1 = cnt
					a1 <<= 5
					a1 += ent
					t0 = mem64[a1]
					mem64[a0] = t0
					t0 = mem64[a1 + 8]
					mem64[a0 + 8] = t0
					t0 = mem64[a1 + 16]
					mem64[a0 + 16] = t0
					t0 = mem64[a1 + 24]
					mem64[a0 + 24] = t0

					// Restore heap property: sift up if smaller than parent, else sift down
					if i >u 0 then
						t0 = i
						t0 -= 1
						t0 >>= 1
						t0 <<= 5
						t0 += ent
						t1 = mem64[t0 + TimerEntry.deadline_ns]
						t0 = mem64[a0 + TimerEntry.deadline_ns]
						if t0 <u t1 then
							a0 := ent
							a1 := i
							invoke _tq_sift_up
							r0 = 1
							goto .done
						end
					end

					a0 := ent
					a1 := cnt
					a2 := i
					invoke _tq_sift_down
					r0 = 1
					.done:
				end
				ret
			end

		// Peek earliest deadline in O(1). Returns (deadline_ns, true) if non-empty, else (0, false).
		tq_peek_deadline:
			do
				let q @ abi.arg0
				let r0 @ abi.ret0, r1 @ abi.ret1
				let t0 @ abi.t0, t1 @ abi.t1

				if q == 0 then
					r0 = 0
					r1 = 0
					ret
				end
				t0 = mem32[q + TimerQueue.len]
				if t0 == 0 then
					r0 = 0
					r1 = 0
					ret
				end
				t1 = mem64[q + TimerQueue.entries]
				r0 = mem64[t1 + TimerEntry.deadline_ns]
				r1 = 1
				ret
			end

		// Pop earliest timer if deadline_ns <= now_ns, copying it into out (if non-null).
		// Returns true (1) if a ready timer was popped, false (0) otherwise.
		tq_pop_ready:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0
				let q @ abi.s0, ent @ abi.s1, cnt @ abi.s2
				let t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					q := a0
					if q == 0 then
						r0 = 0
						goto .done
					end
					cnt = mem32[q + TimerQueue.len]
					if cnt == 0 then
						r0 = 0
						goto .done
					end
					ent = mem64[q + TimerQueue.entries]
					t0 = mem64[ent + TimerEntry.deadline_ns]
					if t0 >u a1 then
						r0 = 0
						goto .done
					end

					// Copy root entry into out if non-null
					if a2 ~= 0 then
						mem64[a2] = t0
						t1 = mem64[ent + 8]
						mem64[a2 + 8] = t1
						t1 = mem64[ent + 16]
						mem64[a2 + 16] = t1
						t1 = mem64[ent + 24]
						mem64[a2 + 24] = t1
					end

					cnt -= 1
					mem32[q + TimerQueue.len] = cnt:32
					if cnt >u 0 then
						// Move last element into root and sift down
						t0 = cnt
						t0 <<= 5
						t0 += ent
						t1 = mem64[t0]
						mem64[ent] = t1
						t1 = mem64[t0 + 8]
						mem64[ent + 8] = t1
						t1 = mem64[t0 + 16]
						mem64[ent + 16] = t1
						t1 = mem64[t0 + 24]
						mem64[ent + 24] = t1

						a0 := ent
						a1 := cnt
						a2 = 0
						invoke _tq_sift_down
					end
					r0 = 1
					.done:
				end
				ret
			end

		// Initialize monotonic Stopwatch at origin timestamp now_ns.
		sw_init:
			do
				let sw @ abi.arg0, now_ns @ abi.arg1
				let t0 @ abi.t0

				if sw == 0 then
					ret
				end
				mem64[sw + Stopwatch.origin_ns] = now_ns
				t0 = 0
				mem64[sw + Stopwatch.last_delta_ns] = t0
				ret
			end

		// Return strictly monotonic non-decreasing elapsed nanoseconds since sw_init,
		// safely clamping any backward clock jumps.
		sw_elapsed_ns:
			do
				let sw @ abi.arg0, now_ns @ abi.arg1
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1

				if sw == 0 then
					r0 = 0
					ret
				end
				t0 = mem64[sw + Stopwatch.origin_ns]
				t1 = mem64[sw + Stopwatch.last_delta_ns]
				if now_ns <=u t0 then
					r0 := t1
					ret
				end
				now_ns -= t0
				if now_ns <u t1 then
					r0 := t1
					ret
				end
				mem64[sw + Stopwatch.last_delta_ns] = now_ns
				r0 := now_ns
				ret
			end

		end
