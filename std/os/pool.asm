// std/os/pool.asm — Layer 2: Zero-Heap Caller-Owned Multi-Core Parallel Worker Pool
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero hidden globals, zero heap allocation, 0 bytes emitted on import, pin-safe, <= 4 GP args.
// Uses lock-free atomic work-stealing (`fetch_add_u32`) + futex wake/wait across all N cores,
// with the caller thread participating as worker 0 for zero idle-core overhead.

module_version 1, 0, 0

import "../atomic.asm" as atom
import "thread.asm" as thr
import "sync.asm" as sync

WORKER_STACK_BYTES = 65536
MAX_POOL_WORKERS   = 63

if_abi darwin
	CAN_SPAWN = 0
	STK_BYTES = 0
	WIN_STK_COMMIT = 0
elseif_abi linux
	CAN_SPAWN = 1
	STK_BYTES = WORKER_STACK_BYTES
	WIN_STK_COMMIT = 0
else
	CAN_SPAWN = 1
	STK_BYTES = 0
	WIN_STK_COMMIT = 0x40000
end

// Extended pool init descriptor (32 bytes; supplies optional Darwin pthread GOT procs)
struct PoolDesc, layout=c
	max_threads:      u32 // +0:  0 = auto cpu_count()
	_pad0:            u32 // +4
	mem:              u64 // +8:  caller-owned backing memory
	mem_bytes:        u64 // +16: backing memory byte capacity
	darwin_thr_procs: u64 // +24: optional *const DarwinThreadProcs on darwin (0 = single-thread)
end
assert PoolDesc.SIZE == 32

// Per-worker argument descriptor carved out of caller `mem` (16 bytes)
struct PoolWorkerArg, layout=c
	pool:      u64 // +0: *Pool
	worker_id: u32 // +8: 1..num_spawned (caller is worker 0)
	_pad0:     u32 // +12
end
assert PoolWorkerArg.SIZE == 16

// Caller-owned worker pool state (128 bytes, cache-line separated hot atomics)
struct Pool, layout=c
	epoch:        u32 // +0:  incremented on every parallel_for / destroy
	shutdown:     u32 // +4:  1 when shutting down
	total_items:  u32 // +8:  item count for current epoch
	num_spawned:  u32 // +12: background worker thread count (0..MAX_POOL_WORKERS)
	task_fn:      u64 // +16: fn(item_idx: u32, worker_id: u32, user_ctx: *u8)
	task_ctx:     u64 // +24: opaque user context pointer
	threads_ptr:  u64 // +32: *thr.Thread[num_spawned] carved from caller mem
	args_ptr:     u64 // +40: *PoolWorkerArg[num_spawned] carved from caller mem
	_pad_cl0:     u64[2] // +48..63
	next_idx:     u32 // +64: lock-free work-stealing counter (separate cache line!)
	_pad_cl1:     u32 // +68
	done_workers: u32 // +72: count of workers finished with current epoch
	_pad_cl2:     u32 // +76
	_rsv:         u64[6] // +80..127
end
assert Pool.SIZE == 128

// Task callback contract: fn(item_idx: arg0, worker_id: arg1, user_ctx: arg2)
contract pool_task_cb
	callback
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 4096
		stack_net 0
	end

	// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

	// hydro: function init(p: *Pool, max_threads: u32, mem: *u8, mem_bytes: usize): u32
	contract init
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	// hydro: function init_desc(p: *Pool, desc: *const PoolDesc): u32
	contract init_desc
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	// hydro: function parallel_for(p: *Pool, count: u32, fn_ptr: *const u8, user_ctx: *u8)
	contract parallel_for
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 4352
		stack_net 0
	end

	// hydro: function destroy(p: *Pool)
	contract destroy
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _worker_entry
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 4352
		stack_net 0
	end

	contract _futex_wait_slow
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// Private out-of-line futex wait helper (keeps hot-loop slow paths non-leaf)
	align 4
	_futex_wait_slow:
		do
			frame save abi.lr, align 16
				invoke sync.futex_wait
			end
			ret
		end

	// _worker_entry(arg: arg0 = *PoolWorkerArg) -> 0
	align 4
	_worker_entry:
		do
			let p @ abi.s0, wid @ abi.s1, last_ep @ abi.s2, total @ abi.s3, fn_p @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				p = mem64[a0 + PoolWorkerArg.pool]
				wid:32 = mem32[a0 + PoolWorkerArg.worker_id]
				last_ep:32 = 0

				.ep_wait:
				// Spin briefly (~512 iters) before sleeping on futex for ultra-low frame latency
				t0 = 0
				.spin_lp:
				a0 := p
				if_arch x86
					mov @r0:32, dword [@a0]
				elseif_arch aarch64
					ldar @r0:32, [@a0]
				end
				if r0:32 ~= last_ep:32 then
					goto .ep_wake
				end
				if t0 <u 512 then
					if_arch x86
						pause
					elseif_arch aarch64
						yield
					end
					t0 += 1
					goto .spin_lp
				end
				a0 := p
				a1:32 = last_ep:32
				invoke _futex_wait_slow
				goto .ep_wait

				.ep_wake:
				last_ep:32 = r0:32
				a0 := p
				a0 += Pool.shutdown
				if_arch x86
					mov @r0:32, dword [@a0]
				elseif_arch aarch64
					ldar @r0:32, [@a0]
				end
				if r0:32 ~= 0 then
					r0 = 0
					goto .exit
				end

				total:32 = mem32[p + Pool.total_items]
				fn_p = mem64[p + Pool.task_fn]

				.steal_lp:
				a0 := p
				a0 += Pool.next_idx
				if_arch x86
					mov eax, 1
					lock xadd dword [@a0], eax
				elseif_arch aarch64
					.w_steal_lp:
					ldaxr w9, [@a0]
					add w2, w9, 1
					stlxr w10, w2, [@a0]
					cbnz w10, .w_steal_lp
					mov @r0:32, w9
				end
				if r0:32 >=u total:32 then
					goto .ep_done
				end
				a0:32 = r0:32
				a1:32 = wid:32
				a2 = mem64[p + Pool.task_ctx]
				invoke_ind @fn_p // advise:contract pool_task_cb
				goto .steal_lp

				.ep_done:
				a0 := p
				a0 += Pool.done_workers
				if_arch x86
					mov eax, 1
					lock xadd dword [@a0], eax
				elseif_arch aarch64
					.w_done_lp:
					ldaxr w9, [@a0]
					add w2, w9, 1
					stlxr w10, w2, [@a0]
					cbnz w10, .w_done_lp
					mov @r0:32, w9
				end
				r0:32 += 1
				t0:32 = mem32[p + Pool.num_spawned]
				if r0:32 >=u t0:32 then
					a0 := p
					a0 += Pool.done_workers
					invoke sync.futex_wake_all
				end
				goto .ep_wait

				.exit:
			end
			ret
		end

	// init(p: arg0, max_threads: arg1 (0 = auto cpu_count()), mem: arg2, mem_bytes: arg3) -> total_threads (>= 1)
	align 4
	init:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0
			frame save abi.lr, locals(d: PoolDesc), align 16
				mem32[stack + frame.d + PoolDesc.max_threads] = a1:32
				t0 = 0
				mem32[stack + frame.d + PoolDesc._pad0] = t0:32
				mem64[stack + frame.d + PoolDesc.mem] = a2
				mem64[stack + frame.d + PoolDesc.mem_bytes] = a3
				mem64[stack + frame.d + PoolDesc.darwin_thr_procs] = t0
				addr_stack @a1, frame.d
				invoke init_desc
			end
			ret
		end

	// init_desc(p: arg0, desc: arg1 = *const PoolDesc) -> total_threads (>= 1)
	align 4
	init_desc:
		do
			let p @ abi.s0, want @ abi.s1, mem_p @ abi.s2, mem_rem @ abi.s3, i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: thr.ThreadStack, dar_procs: u64), align 16
				if a0 == 0 then
					r0 = 1
					goto .done
				end
				p := a0
				if a1 == 0 then
					want:32 = 0
					mem_p = 0
					mem_rem = 0
					t0 = 0
				else
					want:32 = mem32[a1 + PoolDesc.max_threads]
					mem_p = mem64[a1 + PoolDesc.mem]
					mem_rem = mem64[a1 + PoolDesc.mem_bytes]
					t0 = mem64[a1 + PoolDesc.darwin_thr_procs]
				end
				mem64[stack + frame.dar_procs] = t0
				// Zero Pool header
				t0 = 0
				t1 = 0
				while t0 <u Pool.SIZE do
					mem64[p + t0] = t1
					t0 += 8
				end
				if want:32 == 0 then
					invoke thr.cpu_count
					want:32 = r0:32
				end
				if want:32 <=u 1 then
					r0 = 1
					goto .done
				end
				// Background workers = want - 1 (caller is worker 0)
				want:32 -= 1
				if want:32 >u MAX_POOL_WORKERS then
					want:32 = MAX_POOL_WORKERS
				end
				if mem_p == 0 then
					r0 = 1
					goto .done
				end

				t0 = CAN_SPAWN
				if t0 == 0 then
					t1 = mem64[stack + frame.dar_procs]
					if t1 == 0 then
						r0 = 1
						goto .done
					end
				end
				// Carve Thread[want] (64B each) + PoolWorkerArg[want] (16B each) + stacks (Linux: 64KiB each)
				movi @t0, thr.Thread.SIZE + PoolWorkerArg.SIZE + STK_BYTES
				// Clamp want to fit mem_rem
				while want:32 >u 0 do
					t1 := want
					t1 *= t0
					if t1 <=u mem_rem then
						break
					end
					want:32 -= 1
				end
				if want:32 == 0 then
					r0 = 1
					goto .done
				end
				// Layout: threads @ mem_p, args @ threads + want*64, stacks @ args + want*16 (16B aligned)
				mem64[p + Pool.threads_ptr] = mem_p
				t0 := want
				t0 <<= 6 // * 64
				mem_p += t0
				mem64[p + Pool.args_ptr] = mem_p
				t0 := want
				t0 <<= 4 // * 16
				mem_p += t0
				// Align stack pool to 16 bytes
				t0 := mem_p
				t0 += 15
				t0 &= -16
				mem_p := t0

				i = 0
				while i <u want do
					t0 := i
					t0 <<= 4
					t1 = mem64[p + Pool.args_ptr]
					t1 += t0
					mem64[t1 + PoolWorkerArg.pool] = p
					t0:32 = i:32
					t0:32 += 1
					mem32[t1 + PoolWorkerArg.worker_id] = t0:32

					a0 := i
					a0 <<= 6
					t0 = mem64[p + Pool.threads_ptr]
					a0 += t0
					addr.near @a1, _worker_entry
					a2 := t1
					movi @t0, STK_BYTES
					if t0 ~= 0 then
						mem64[stack + frame.st + thr.ThreadStack.base] = mem_p
						mem64[stack + frame.st + thr.ThreadStack.size] = t0
						mem_p += t0
						addr_stack @a3, frame.st
					else
						movi @t0, WIN_STK_COMMIT
						if t0 ~= 0 then
							t1 = 0
							mem64[stack + frame.st + thr.ThreadStack.base] = t1
							mem64[stack + frame.st + thr.ThreadStack.size] = t0
							addr_stack @a3, frame.st
						else
							t1 = mem64[stack + frame.dar_procs]
							if t1 ~= 0 then
								t0 = 0
								mem64[stack + frame.st + thr.ThreadStack.base] = t1
								mem64[stack + frame.st + thr.ThreadStack.size] = t0
								addr_stack @a3, frame.st
							else
								a3 = 0
							end
						end
					end
					invoke thr.spawn
					if r0 ~= 0 then
						break
					end
					i += 1
				end
				mem32[p + Pool.num_spawned] = i:32
				r0:32 = i:32
				r0:32 += 1
				.done:
			end
			ret
		end

	// parallel_for(p: arg0, count: arg1, fn_ptr: arg2, user_ctx: arg3)
	align 4
	parallel_for:
		do
			let p @ abi.s0, cnt @ abi.s1, fn_p @ abi.s2, uctx @ abi.s3, i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				if a1:32 == 0 then
					goto .done
				end
				if a2 == 0 then
					goto .done
				end
				p := a0
				cnt:32 = a1:32
				fn_p := a2
				uctx := a3

				if p == 0 then
					goto .inline
				end
				t0:32 = mem32[p + Pool.num_spawned]
				if t0:32 == 0 then
					goto .inline
				end
				if cnt:32 <=u 1 then
					goto .inline
				end

				// Publish job parameters with release barrier on epoch
				mem32[p + Pool.total_items] = cnt:32
				mem64[p + Pool.task_fn] = fn_p
				mem64[p + Pool.task_ctx] = uctx
				t0:32 = 0
				mem32[p + Pool.next_idx] = t0:32
				mem32[p + Pool.done_workers] = t0:32
				invoke atom.fence_release

				// Wake all background workers
				a0 := p
				a1 = 1
				invoke atom.fetch_add_u32
				a0 := p
				invoke sync.futex_wake_all

				// Caller participates as worker 0!
				.main_steal:
				a0 := p
				a0 += Pool.next_idx
				if_arch x86
					mov eax, 1
					lock xadd dword [@a0], eax
				elseif_arch aarch64
					.w_main_lp:
					ldaxr w9, [@a0]
					add w2, w9, 1
					stlxr w10, w2, [@a0]
					cbnz w10, .w_main_lp
					mov @r0:32, w9
				end
				if r0:32 >=u cnt:32 then
					goto .wait_done
				end
				a0:32 = r0:32
				a1 = 0
				a2 := uctx
				invoke_ind @fn_p // advise:contract pool_task_cb
				goto .main_steal

				.wait_done:
				i:32 = mem32[p + Pool.num_spawned]
				.wd_lp:
				// Spin briefly (~512 iters) before futex_wait so fast triangle strips never enter kernel!
				a2 = 0
				.wd_spin:
				a0 := p
				a0 += Pool.done_workers
				if_arch x86
					mov @r0:32, dword [@a0]
				elseif_arch aarch64
					ldar @r0:32, [@a0]
				end
				if r0:32 >=u i:32 then
					goto .done
				end
				if a2 <u 512 then
					if_arch x86
						pause
					elseif_arch aarch64
						yield
					end
					a2 += 1
					goto .wd_spin
				end
				a1:32 = r0:32
				a0 := p
				a0 += Pool.done_workers
				invoke _futex_wait_slow
				goto .wd_lp

				.inline:
				i = 0
				while i <u cnt do
					a0:32 = i:32
					a1 = 0
					a2 := uctx
					invoke_ind @fn_p // advise:contract pool_task_cb
					i += 1
				end

				.done:
			end
			ret
		end

	// destroy(p: arg0)
	align 4
	destroy:
		do
			let p @ abi.s0, n @ abi.s1, i @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if a0 == 0 then
					goto .done
				end
				p := a0
				n:32 = mem32[p + Pool.num_spawned]
				if n:32 == 0 then
					goto .done
				end
				a0 := p
				a0 += Pool.shutdown
				a1 = 1
				invoke atom.store_release_u32
				a0 := p
				a1 = 1
				invoke atom.fetch_add_u32
				a0 := p
				invoke sync.futex_wake_all
				i = 0
				while i <u n do
					a0 := i
					a0 <<= 6
					t0 = mem64[p + Pool.threads_ptr]
					a0 += t0
					invoke thr.join
					i += 1
				end
				t0:32 = 0
				mem32[p + Pool.num_spawned] = t0:32
				.done:
			end
			ret
		end

	end

	// Composable region emitting atomic + thread + sync + pool (including Win64 futex_text)
	region all_text, exec, align=16
		emit_once atom.text
		emit_once thr.text
		emit_once sync.text
	if_abi win64
		emit_once sync.futex_text
	end
		emit_once text
	end

	// Composable Win64 PE64 import regions (0 bytes on non-Win64)
	region pe_iat, align=8
	if_abi win64
		emit_once thr.iat
		emit_once sync.iat
		emit_once sync.futex_iat
	end
	end

	region pe_idt, align=4
	if_abi win64
		emit_once thr.idt
		emit_once sync.idt
		emit_once sync.futex_idt
	end
	end

	region pe_rdata, align=8
	if_abi win64
		emit_once thr.rdata
		emit_once sync.rdata
		emit_once sync.futex_rdata
	end
	end
