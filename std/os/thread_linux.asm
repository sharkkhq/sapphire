// std/os/thread_linux.asm — Layer 2: Portable Dual-Arch Linux Threads, Condvar, Barrier & RwLock
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/atomic.asm), Layer 2 (std/os/sync_linux.asm)
// Regions: text (core 7 routines), ext_text (3 unified cross-OS helpers); 0 bytes emitted on import
//
// Threading & kernel ABI notes:
//   - spawn uses SYS_CLONE with:
//       CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND | CLONE_THREAD |
//       CLONE_SYSVSEM | CLONE_PARENT_SETTID | CLONE_CHILD_CLEARTID
//     Passing the same ctid_ptr for both ptid and ctid ensures the kernel writes
//     *ctid_ptr = tid BEFORE waking the child or returning to the parent, eliminating
//     any join race against a not-yet-scheduled child.
//   - join uses NON-PRIVATE FUTEX_WAIT (0), NOT FUTEX_WAIT_PRIVATE (128),
//     matching Linux mm_release()'s non-private FUTEX_WAKE(ctid_ptr, 1) so joins
//     work on both private anonymous and MAP_SHARED / memfd mappings.
//   - Child threads terminate via raw SYS_EXIT(0) (never SYS_EXIT_GROUP).
//   - Single-joiner contract (matches pthread_join; kernel wakes 1 waiter).

module_version 1, 0, 0

if_abi linux

	import "../abi/linux.asm" as sys
	import "sync_linux.asm" as sync

	// ---- Constants ----

	CLONE_THREAD_FLAGS = sys.CLONE_VM | sys.CLONE_FS | sys.CLONE_FILES | sys.CLONE_SIGHAND | sys.CLONE_THREAD | sys.CLONE_SYSVSEM | sys.CLONE_PARENT_SETTID | sys.CLONE_CHILD_CLEARTID

	// ---- Unified Cross-OS Threading Structs (caller-owned) ----

	// Caller-owned cross-OS thread handle (64 bytes, 8-byte aligned).
	// Linux layout: ctid (u32 @ +0, CLONE_CHILD_CLEARTID futex word), tid (u32 @ +4),
	// aux0 (+8) = stack_base, aux1 (+16) = stack_size.
	struct Thread, layout=c
		handle: u64
		aux0:   u64
		aux1:   u64
		aux2:   u64
		aux3:   u64
		aux4:   u64
		aux5:   u64
		aux6:   u64
	end
	assert Thread.SIZE == 64
	assert Thread.ALIGN == 8

	// Caller-owned stack descriptor (16 bytes, 8-byte aligned).
	struct ThreadStack, layout=c
		base: u64
		size: u64
	end
	assert ThreadStack.SIZE == 16
	assert ThreadStack.ALIGN == 8

	// ---- Synchronization Structs (caller-owned) ----

	// Futex sequence-counter condition variable (8 bytes, 4-byte aligned)
	struct Condvar, layout=c
		seq:  u32               // +0 monotonic signal generation (futex word)
		_pad: u32               // +4
	end
	assert Condvar.SIZE == 8
	assert Condvar.seq == 0

	// Reusable multi-epoch thread barrier (16 bytes, 4-byte aligned)
	struct Barrier, layout=c
		target:  u32            // +0 participant count N (>= 1)
		arrived: u32            // +4 arrivals in current epoch
		epoch:   u32            // +8 monotonic epoch counter (futex word)
		_pad:    u32            // +12
	end
	assert Barrier.SIZE == 16
	assert Barrier.target == 0
	assert Barrier.arrived == 4
	assert Barrier.epoch == 8

	// Writer-preferring futex RwLock (16 bytes, align 8)
	struct RwLock, layout=c
		state: u64              // +0 bit63=WLOCKED, bit62=RWAITING, bits32..61=WWAITERS, bits0..31=READERS
		w_seq: u32              // +8 futex word for waiting writers
		r_seq: u32              // +12 futex word for waiting readers
	end
	assert RwLock.SIZE == 16
	assert RwLock.ALIGN == 8
	assert RwLock.state == 0
	assert RwLock.w_seq == 8
	assert RwLock.r_seq == 12

	// ---- Backwards-Compatible Sync Aliases (owned by sync_linux.asm) ----

	// hydro: function cond_init(cv: *Condvar)
	alias cond_init = sync.cond_init
	// hydro: function cond_wait(cv: *Condvar, m: *sync.Mutex)
	alias cond_wait = sync.cond_wait
	// hydro: function cond_wait_timeout_ns(cv: *Condvar, m: *sync.Mutex, timeout_ns: u64): i64
	alias cond_wait_timeout_ns = sync.cond_wait_timeout_ns
	// hydro: function cond_signal(cv: *Condvar)
	alias cond_signal = sync.cond_signal
	// hydro: function cond_broadcast(cv: *Condvar)
	alias cond_broadcast = sync.cond_broadcast
	// hydro: function rwlock_init(rw: *RwLock)
	alias rwlock_init = sync.rwlock_init
	// hydro: function rwlock_try_rlock(rw: *RwLock): bool
	alias rwlock_try_rlock = sync.rwlock_try_rlock
	// hydro: function rwlock_rlock(rw: *RwLock)
	alias rwlock_rlock = sync.rwlock_rlock
	// hydro: function rwlock_runlock(rw: *RwLock)
	alias rwlock_runlock = sync.rwlock_runlock
	// hydro: function rwlock_try_wlock(rw: *RwLock): bool
	alias rwlock_try_wlock = sync.rwlock_try_wlock
	// hydro: function rwlock_wlock(rw: *RwLock)
	alias rwlock_wlock = sync.rwlock_wlock
	// hydro: function rwlock_wunlock(rw: *RwLock)
	alias rwlock_wunlock = sync.rwlock_wunlock

	// ---- Callback Contract ----

	contract entry_cb
		callback
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, abi.lr, flags
			stack_max 0
			stack_net 0
		end

		// ---- Routine Contracts ----

		// hydro: function exit(code: i32)
		contract exit
			inputs    abi.arg0
			outputs   none
			clobbers  abi.ret0, abi.syscall_clobbers, flags
			stack_max 0
			noreturn
		end

		if_arch aarch64
			contract _thread_trampoline
				inputs    none
				outputs   none
				clobbers  x0..x17, x19..x30, v0..v7, v16..v31, flags
				stack_max 16
				noreturn
			end
		elseif_arch x86_64
			contract _thread_trampoline
				inputs    none
				outputs   none
				clobbers  abi.volatile, abi.callee_saved_gp, abi.syscall_clobbers, flags
				stack_max 16
				noreturn
			end
		end

		// Private out-of-line futex wait helper (keeps hot-loop slow paths non-leaf)
		contract _futex_wait_slow
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
			stack_max 16
			stack_net 0
		end

		// hydro: function self(): i32
		contract self
			inputs    none
			outputs   abi.ret0
			clobbers  abi.syscall_clobbers, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function spawn(fn_ptr: *const u8, arg: u64, stack_top: *u8, ctid_ptr: *u32): i64
		contract spawn
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
			stack_max 16
			stack_net 0
		end

		// hydro: function join(ctid_ptr: *u32): i64
		contract join
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
			stack_max 32
			stack_net 0
		end

		// hydro: function barrier_init(b: *Barrier, count: u32): i64
		contract barrier_init
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function barrier_wait(b: *Barrier): bool
		contract barrier_wait
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function spawn_thread(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
		contract spawn_thread
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function join_thread(t: *Thread): i64
		contract join_thread
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
			stack_max 48
			stack_net 0
		end

		// hydro: function current_id(): u64
		contract current_id
			inputs    none
			outputs   abi.ret0
			clobbers  abi.syscall_clobbers, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function cpu_count(): u32
		contract cpu_count
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
			stack_max 192
			stack_net 0
		end

		// hydro: function effective_cpus(): u32
		contract effective_cpus
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
			stack_max 960
			stack_net 0
		end

		// ============================================================================
		// Region: text (Layer 2 Linux threading & barrier)
		// ============================================================================

		region text, align=16

		// Private out-of-line futex wait helper
		align 4
		_futex_wait_slow:
			do
				frame save abi.lr, align 16
					invoke sync.futex_wait
				end
				ret
			end

		// exit(arg0=code) — terminates ONLY the calling thread (SYS_EXIT, not SYS_EXIT_GROUP)
		exit:
			do
				sys_trap sys.SYS_EXIT
			end

		// _thread_trampoline — internal noreturn entry for newly cloned child threads.
		// Entered with child SP 16-byte aligned pointing to [0]=fn_ptr, [8]=arg.
		_thread_trampoline:
			do
				if_arch x86
					xor ebp, ebp
					mov rax, [rsp]
					mov rdi, [rsp + 8]
					call rax // advise:contract entry_cb
					xor edi, edi
					jmp exit
				elseif_arch aarch64
					mov x29, 0
					mov x30, 0
					ldp x9, x0, [sp]
					blr x9 // advise:contract entry_cb
					mov x0, 0
					b exit
				end
			end

		// self() -> ret0=tid (Linux kernel thread ID via SYS_GETTID)
		self:
			do
				sys_trap sys.SYS_GETTID
				ret
			end

		// spawn(arg0=fn_ptr, arg1=arg, arg2=stack_top, arg3=ctid_ptr) -> ret0=tid (>0) or -errno
		spawn:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
				let res @ abi.ret0
				let t0 @ abi.t0

				if a0 == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				if a2 <u 32 then
					movi @res, -sys.EINVAL
					ret
				end
				if a3 == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				// SYS_FUTEX requires 4-byte aligned ctid_ptr
				t0 = a3
				t0 &= 3
				if t0 ~= 0 then
					movi @res, -sys.EINVAL
					ret
				end

				// Align child stack down to 16B and stash [fn_ptr, arg] on child stack before clone
				movi @t0, -16
				a2 &= t0
				a2 -= 16
				mem64[a2 + 0] = a0
				mem64[a2 + 8] = a1

				// Marshal arch-specific SYS_CLONE args (x86-64: ctid in r10, tls in r8; AArch64: tls in x3, ctid in x4)
				if_arch x86
					mov rsi, rdx                    // child_stack
					mov rdx, rcx                    // ptid = ctid_ptr
					mov r10, rcx                    // ctid = ctid_ptr
					xor r8d, r8d                    // tls  = 0
					mov edi, CLONE_THREAD_FLAGS
					sys_trap sys.SYS_CLONE
					test rax, rax
					jz _thread_trampoline
				elseif_arch aarch64
					mov x1, x2                      // child_stack
					mov x2, x3                      // ptid = ctid_ptr
					mov x4, x3                      // ctid = ctid_ptr
					mov x3, 0                       // tls  = 0
					movi x0, CLONE_THREAD_FLAGS
					sys_trap sys.SYS_CLONE
					cbz x0, _thread_trampoline
				end
				ret
			end

		// join(arg0=ctid_ptr) -> ret0=0 on success or -errno
		// Waits until kernel CLONE_CHILD_CLEARTID clears *ctid_ptr to 0 and wakes via non-private FUTEX_WAKE.
		join:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let res @ abi.ret0
				let t0 @ abi.t0
				let ctid_s @ abi.s0

				if a0 == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				t0 = a0
				t0 &= 3
				if t0 ~= 0 then
					movi @res, -sys.EINVAL
					ret
				end

				frame save abi.lr, abi.s0, align 16
					ctid_s = a0
					res = 0
					while ctid_s ~= 0 do
						a0 = ctid_s
						if_arch x86
							mov @res:32, dword [@a0]
						elseif_arch aarch64
							ldar @res:32, [@a0]
						end
						if res:32 == 0 then
							res = 0
							break
						end

						// Raw non-private FUTEX_WAIT(ctid_ptr, observed_tid, NULL)
						// Assign a2 = res BEFORE a0 = ctid_s (res aliases a0 on aapcs64!)
						a2 = res
						a0 = ctid_s
						a1 = sys.FUTEX_WAIT
						if_arch x86
							xor r10d, r10d
						elseif_arch aarch64
							mov @a3, 0
						end
						sys_trap sys.SYS_FUTEX

						// Continue on 0, -EAGAIN, -EINTR; surface fatal errors (e.g., -EINVAL, -EFAULT)
						if res <s 0 then
							movi @t0, -sys.EAGAIN
							if res ~= t0 then
								movi @t0, -sys.EINTR
								if res ~= t0 then
									break
								end
							end
						end
					end
				end
				ret
			end

		// ---- Barrier ----

		// barrier_init(arg0=b, arg1=count) -> ret0=0 ok or -EINVAL
		barrier_init:
			do
				let b @ abi.arg0, cnt @ abi.arg1
				let res @ abi.ret0
				let t0 @ abi.t0

				if b == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				if cnt:32 == 0 then
					movi @res, -sys.EINVAL
					ret
				end

				t0 = 0
				mem32[b + Barrier.target] = cnt:32
				mem32[b + Barrier.arrived] = t0:32
				mem32[b + Barrier.epoch] = t0:32
				mem32[b + Barrier._pad] = t0:32
				res = 0
				ret
			end

		// barrier_wait(arg0=b) -> ret0=1 for the single leader thread per epoch, 0 for all others
		barrier_wait:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let res @ abi.ret0
				let t0 @ abi.t0
				let b_s @ abi.s0, ep_s @ abi.s1, tgt_s @ abi.s2

				if a0 == 0 then
					res = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					b_s = a0
					tgt_s:32 = mem32[b_s + Barrier.target]

					// MUST load epoch BEFORE incrementing arrived so we never sample next epoch!
					a0 = b_s
					a0 += Barrier.epoch
					if_arch x86
						mov @res:32, dword [@a0]
					elseif_arch aarch64
						ldar @res:32, [@a0]
					end
					ep_s = res

					a0 = b_s
					a0 += Barrier.arrived
					a1 = 1
					if_arch x86
						mov eax, @a1:32
						lock xadd dword [@a0], eax
					elseif_arch aarch64
						.bw_add_lp:
						ldaxr w9, [@a0]
						add w2, w9, @a1:32
						stlxr w10, w2, [@a0]
						cbnz w10, .bw_add_lp
						mov @res:32, w9
					end
					res:32 += 1

					if res:32 == tgt_s:32 then
						// Single leader: reset arrived BEFORE publishing next epoch
						a0 = b_s
						a0 += Barrier.arrived
						a1 = 0
						if_arch x86
							mov dword [@a0], @a1:32
						elseif_arch aarch64
							stlr @a1:32, [@a0]
						end

						a0 = b_s
						a0 += Barrier.epoch
						a1 = ep_s
						a1:32 += 1
						if_arch x86
							mov dword [@a0], @a1:32
						elseif_arch aarch64
							stlr @a1:32, [@a0]
						end

						if tgt_s:32 >u 1 then
							a0 = b_s
							a0 += Barrier.epoch
							movi @a1, 0x7fffffff
							invoke sync.futex_wake
						end
						res = 1
					else
						while b_s ~= 0 do
							a0 = b_s
							a0 += Barrier.epoch
							if_arch x86
								mov @res:32, dword [@a0]
							elseif_arch aarch64
								ldar @res:32, [@a0]
							end
							if res:32 ~= ep_s:32 then
								break
							end
							a0 = b_s
							a0 += Barrier.epoch
							a1 = ep_s
							invoke _futex_wait_slow
						end
						res = 0
					end
				end
				ret
			end

		end

		// ============================================================================
		// Region: ext_text (Unified Cross-OS Threading Entrypoints)
		// ============================================================================

		region ext_text, exec, align=16

		// spawn_thread(arg0=Thread*, arg1=entry, arg2=arg, arg3=const ThreadStack*) -> ret0=0 or -errno
		spawn_thread:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let res @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let thr_s @ abi.s0

				if a0 == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				if a1 == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				if a3 == 0 then
					movi @res, -sys.EINVAL
					ret
				end

				t0 = mem64[a3 + ThreadStack.base]
				t1 = mem64[a3 + ThreadStack.size]
				if t0 == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				if t1 <u 64 then
					movi @res, -sys.EINVAL
					ret
				end

				frame save abi.lr, abi.s0, align 16
					thr_s = a0
					mem64[thr_s + Thread.aux0] = t0
					mem64[thr_s + Thread.aux1] = t1
					t0 += t1                        // stack_top = base + size
					t1 = 0
					mem64[thr_s + Thread.handle] = t1

					// spawn(entry, arg, stack_top, &t.handle)
					a0 = a1
					a1 = a2
					a2 = t0
					a3 = thr_s
					invoke spawn
					if res >=s 0 then
						mem32[thr_s + 4] = res:32   // stash tid at +4; ctid at +0 is kernel-managed
						res = 0
					end
				end
				ret
			end

		// join_thread(arg0=Thread*) -> ret0=0 or -errno
		join_thread:
			do
				let a0 @ abi.arg0
				let res @ abi.ret0

				if a0 == 0 then
					movi @res, -sys.EINVAL
					ret
				end
				frame save abi.lr, align 16
					invoke join
				end
				ret
			end

		// current_id() -> ret0=u64 kernel thread ID (SYS_GETTID)
		current_id:
			do
				sys_trap sys.SYS_GETTID
				ret
			end

		// cpu_count() -> ret0=u32 available logical CPUs (>= 1, via SYS_SCHED_GETAFFINITY)
		cpu_count:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				frame locals(mask: u64[16]), align 16
					addr_stack @a2, frame.mask
					t0 = 0
					t1 = 0
					while t0 <u 16 do
						mem64[a2 + t0 * 8] = t1
						t0 += 1
					end
					a0 = 0
					a1 = 128
					addr_stack @a2, frame.mask
					sys_trap sys.SYS_SCHED_GETAFFINITY
					if res <=s 0 then
						res:32 = 1
						goto .done
					end
					// Count set bits across returned bytes
					a1 := res
					a1 >>= 3
					if a1 >u 16 then
						a1 = 16
					end
					addr_stack @a2, frame.mask
					res = 0
					a3 = 0
					while a3 <u a1 do
						t0 = mem64[a2 + a3 * 8]
						while t0 ~= 0 do
							t1 := t0
							t1 -= 1
							t0 &= t1
							res += 1
						end
						a3 += 1
					end
					if res == 0 then
						res = 1
					end
					.done:
				end
				ret
			end

		// effective_cpus() -> ret0=u32 container-aware CPU count (>= 1)
		// Returns min(cpu_count(), ceil(cgroup_v2 cpu.max quota / period)), falling back cleanly
		// to cpu_count() when unthrottled ("max") or outside cgroup v2. Zero rodata, pin-safe.
		align 4
		effective_cpus:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pbuf: u8[320], rbuf: u8[256], cbuf: u8[64]), align 16
					let aff @ abi.s0, p @ abi.s1, n @ abi.s2, q @ abi.s3, per @ abi.s4

					invoke cpu_count
					aff = res
					if aff == 0 then
						aff = 1
					end

					// 1. Build "/proc/self/cgroup\0" in pbuf
					addr_stack @p, frame.pbuf
					movi @t0, 0x666C65732F636F72 // "roc/self"
					t1 = '/'
					mem8[p + 0] = t1
					t1 = 'p'
					mem8[p + 1] = t1
					mem64[p + 2] = t0            // p[2..9] = "roc/self"
					movi @t0, 0x70756F7267632F   // "/cgroup\0"
					mem64[p + 10] = t0           // p[10..17] = "/cgroup\0"

					// openat(AT_FDCWD, "/proc/self/cgroup", O_RDONLY|O_CLOEXEC, 0)
					movi @a0, sys.AT_FDCWD
					a1 = p
					movi @a2, sys.O_RDONLY | sys.O_CLOEXEC
					a3 = 0
					sys_trap sys.SYS_OPENAT
					n = 0
					if res >=s 0 then
						q = res
						a0 = q
						addr_stack @a1, frame.rbuf
						a2 = 255
						sys_trap sys.SYS_READ
						if res >s 0 then
							n = res
						end
						a0 = q
						sys_trap sys.SYS_CLOSE
					end

					// 2. Build "/sys/fs/cgroup" prefix in pbuf[0..13]
					addr_stack @p, frame.pbuf
					movi @t0, 0x2F73662F7379732F // "/sys/fs/"
					mem64[p + 0] = t0
					movi @t0, 0x000070756F726763 // "cgroup\0\0"
					mem64[p + 8] = t0
					q = 14                       // write cursor in pbuf

					// Find "0::" line in rbuf[0..n) and append relative cgroup path
					if n >=u 3 then
						addr_stack @a0, frame.rbuf
						a1 = 0
						while a1 <u n do
							t0 = n
							t0 -= a1
							if t0 >=u 3 then
								t0 = mem8[a0 + a1]
								if t0 == '0' then
									t1 = a1
									t1 += 1
									t0 = mem8[a0 + t1]
									if t0 == ':' then
										t1 += 1
										t0 = mem8[a0 + t1]
										if t0 == ':' then
											a1 += 3
											while a1 <u n do
												t0 = mem8[a0 + a1]
												if t0 == 10 then
													break
												elseif t0 == 13 then
													break
												elseif t0 == 0 then
													break
												end
												if q <u 300 then
													mem8[p + q] = t0
													q += 1
												end
												a1 += 1
											end
											break
										end
									end
								end
							end
							// Advance to next newline
							while a1 <u n do
								t0 = mem8[a0 + a1]
								a1 += 1
								if t0 == 10 then
									break
								end
							end
						end
					end

					// Strip trailing '/' from pbuf[14..q)
					while q >u 14 do
						t1 = q
						t1 -= 1
						t0 = mem8[p + t1]
						if t0 == '/' then
							q = t1
						else
							break
						end
					end

					// Append "/cpu.max\0"
					movi @t0, 0x78616D2E7570632F // "/cpu.max"
					mem64[p + q] = t0
					q += 8
					t0 = 0
					mem8[p + q] = t0

					// 3. Open and read cpu.max
					movi @a0, sys.AT_FDCWD
					a1 = p
					movi @a2, sys.O_RDONLY | sys.O_CLOEXEC
					a3 = 0
					sys_trap sys.SYS_OPENAT
					n = 0
					if res >=s 0 then
						q = res
						a0 = q
						addr_stack @a1, frame.cbuf
						a2 = 63
						sys_trap sys.SYS_READ
						if res >s 0 then
							n = res
						end
						a0 = q
						sys_trap sys.SYS_CLOSE
					end

					// 4. Parse "<quota> <period>" (skip if "max" or unreadable)
					if n >=u 3 then
						addr_stack @p, frame.cbuf
						a0 = 0
						t0 = mem8[p]
						if t0 >=u '0' then
							if t0 <=u '9' then
								q = 0
								while a0 <u n do
									t0 = mem8[p + a0]
									if t0 <u '0' then
										break
									elseif t0 >u '9' then
										break
									end
									t0 -= '0'
									t1 = q
									movi @a2, 1000000000000000
									if t1 <u a2 then
										t1 = 10
										q *= t1
										q += t0
									end
									a0 += 1
								end
								// Skip spaces
								while a0 <u n do
									t0 = mem8[p + a0]
									if t0 == ' ' then
										a0 += 1
									elseif t0 == 9 then
										a0 += 1
									else
										break
									end
								end
								per = 0
								while a0 <u n do
									t0 = mem8[p + a0]
									if t0 <u '0' then
										break
									elseif t0 >u '9' then
										break
									end
									t0 -= '0'
									t1 = per
									movi @a2, 1000000000000000
									if t1 <u a2 then
										t1 = 10
										per *= t1
										per += t0
									end
									a0 += 1
								end
								if q >u 0 then
									if per >u 0 then
										// cg = (q + per - 1) / per
										t0 = q
										t0 += per
										t0 -= 1
										t1 = per
										if_arch x86
											mov rax, @t0
											xor edx, edx
											div @t1
											mov @t0, rax
										elseif_arch aarch64
											udiv @t0, @t0, @t1
										end
										if t0 == 0 then
											t0 = 1
										end
										if t0 <u aff then
											aff = t0
										end
									end
								end
							end
						end
					end

					res = aff
				end
				ret
			end

		end

	end
