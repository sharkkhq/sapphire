// std/os/thread_darwin.asm — Layer 2: macOS OS Threads, Condvar, RwLock & Reusable Barrier
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm), Layer 1 (std/atomic.asm), Layer 2 (std/os/sync_darwin.asm).
// Zero C, zero hidden globals, 0 bytes emitted on import, 100% contract-verified & pin-safe.
//
// Thread spawning binds `libSystem.B.dylib` (`_pthread_create`, `_pthread_join`) through a caller-supplied
// 16-byte `DarwinThreadProcs` table (typically populated via LC_DYLD_CHAINED_FIXUPS GOT), while Condvar,
// RwLock, and Barrier run directly on XNU's raw `SYS_ULOCK_WAIT` / `SYS_ULOCK_WAKE` via `std/os/sync_darwin.asm`.

module_version 1, 0, 0

import "../abi/darwin.asm" as dar
import "../atomic.asm" as atom
import "sync_darwin.asm" as sync

if_abi darwin

	SYS_THREAD_SELFID = 372

	// ---- Unified Cross-OS Threading Structs (caller-owned) ----
	struct Thread, layout=c
		handle: u64                         // +0  pthread_t
		aux0:   u64                         // +8  DarwinThreadProcs*
		aux1:   u64                         // +16
		aux2:   u64                         // +24
		aux3:   u64                         // +32
		aux4:   u64                         // +40
		aux5:   u64                         // +48
		aux6:   u64                         // +56
	end
	assert Thread.SIZE == 64
	assert Thread.ALIGN == 8

	struct ThreadStack, layout=c
		base: u64                           // +0  DarwinThreadProcs*
		size: u64                           // +8  optional stack size hint (0 = default)
	end
	assert ThreadStack.SIZE == 16
	assert ThreadStack.ALIGN == 8

	// ---- Caller-supplied libSystem.B.dylib pthread GOT table (16 bytes) ----
	struct DarwinThreadProcs, layout=c
		pthread_create: u64                 // +0  int pthread_create(pthread_t*, const attr*, void*(*fn)(void*), void* arg)
		pthread_join:   u64                 // +8  int pthread_join(pthread_t, void** retval)
	end
	assert DarwinThreadProcs.SIZE == 16

	// ---- Synchronization Structs (identical layout to std/os/thread_linux.asm) ----
	struct Condvar, layout=c
		seq:  u32                           // +0 monotonic signal generation (ulock word)
		_pad: u32                           // +4
	end
	assert Condvar.SIZE == 8
	assert Condvar.seq == 0

	struct Barrier, layout=c
		target:  u32                        // +0 participant count N (>= 1)
		arrived: u32                        // +4 arrivals in current epoch
		epoch:   u32                        // +8 monotonic epoch counter (ulock word)
		_pad:    u32                        // +12
	end
	assert Barrier.SIZE == 16
	assert Barrier.target == 0
	assert Barrier.arrived == 4
	assert Barrier.epoch == 8

	struct RwLock, layout=c
		state: u64                          // +0
		w_seq: u32                          // +8
		r_seq: u32                          // +12
	end
	assert RwLock.SIZE == 16
	assert RwLock.ALIGN == 8

	// ---- Backwards-Compatible Sync Aliases (owned by sync_darwin.asm) ----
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

	// ---- Callback Contracts ----
	contract cb_pthread_create
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 0
			stack_net 0
		end

		contract cb_pthread_join
			callback
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 0
				stack_net 0
			end

			// ---- Routine Contracts ----

			// hydro: function spawn(procs: *const DarwinThreadProcs, out_tid: *u64, fn_ptr: *const u8, arg: *u8): i64
			contract spawn
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 32
				stack_net 0
			end

			// hydro: function join(procs: *const DarwinThreadProcs, tid: u64, retval_or_null: *u64): i64
			contract join
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 32
				stack_net 0
			end

			// hydro: function spawn_thread(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
			contract spawn_thread
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 64
				stack_net 0
			end

			// hydro: function join_thread(t: *Thread): i64
			contract join_thread
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 64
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
				stack_max 64
				stack_net 0
			end

			// hydro: function barrier_init(b: *Barrier, count: u32)
			contract barrier_init
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.t0
				stack_max 0
				stack_net 0
			end

			// hydro: function barrier_wait(b: *Barrier): bool
			contract barrier_wait
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
				stack_max 64
				stack_net 0
			end

			region text, align=16

			if_arch aarch64

				// spawn(x0=const DarwinThreadProcs*, x1=u64* out_tid, x2=void*(*fn)(void*), x3=void* arg) -> x0=0 or -errno
				align 4
				spawn:
					frame save x29, x30, align 16
						ldr x9, [x0, DarwinThreadProcs.pthread_create]
						mov x0, x1                      // pthread_t *thread
						mov x1, 0                       // const pthread_attr_t *attr = NULL
						// x2 = start_routine, x3 = arg
						blr x9 // advise:contract cb_pthread_create
						neg x9, x0
						cmp w0, 0
						csel x0, x9, xzr, ne            // 0 on success, -errno on failure
					end
					ret

					// join(x0=const DarwinThreadProcs*, x1=u64 tid, x2=void** retval_or_null) -> x0=0 or -errno
					align 4
				join:
					frame save x29, x30, align 16
						ldr x9, [x0, DarwinThreadProcs.pthread_join]
						mov x0, x1                      // pthread_t thread
						mov x1, x2                      // void **value_ptr
						blr x9 // advise:contract cb_pthread_join
						neg x9, x0
						cmp w0, 0
						csel x0, x9, xzr, ne
					end
					ret

					// current_id() -> x0=u64 kernel thread ID (SYS_THREAD_SELFID = 372)
					align 4
				current_id:
					mov x16, SYS_THREAD_SELFID
					svc 0x80
					ret

				elseif_arch x86_64

					// spawn(rdi=const DarwinThreadProcs*, rsi=u64* out_tid, rdx=void*(*fn)(void*), rcx=void* arg) -> rax=0 or -errno
					align 16
				spawn:
					frame align 16
						mov rax, [rdi + DarwinThreadProcs.pthread_create]
						mov rdi, rsi                    // pthread_t *thread
						xor esi, esi                    // const pthread_attr_t *attr = NULL
						// rdx = start_routine, rcx = arg
						call rax // advise:contract cb_pthread_create
						movsxd rax, eax
						neg rax                         // 0 on success, -errno on failure
					end
					ret

					// join(rdi=const DarwinThreadProcs*, rsi=u64 tid, rdx=void** retval_or_null) -> rax=0 or -errno
					align 16
				join:
					frame align 16
						mov rax, [rdi + DarwinThreadProcs.pthread_join]
						mov rdi, rsi                    // pthread_t thread
						mov rsi, rdx                    // void **value_ptr
						call rax // advise:contract cb_pthread_join
						movsxd rax, eax
						neg rax
					end
					ret

					// current_id() -> rax=u64 kernel thread ID (SYS_THREAD_SELFID = 372)
					align 16
				current_id:
					mov eax, 0x2000000 | SYS_THREAD_SELFID
					syscall
					ret

				else
					assert 0
			end

			// ---- Portable Unified Threading & Barrier (darwin_a64 & darwin_x64) ----

			// spawn_thread(arg0=Thread*, arg1=entry, arg2=arg, arg3=const ThreadStack*) -> ret0=0 or -errno
			spawn_thread:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let res @ abi.ret0
					let t0 @ abi.t0
					let thr_s @ abi.s0, procs_s @ abi.s1

					if a0 == 0 then
						movi @res, -dar.EINVAL
						ret
					end
					if a1 == 0 then
						movi @res, -dar.EINVAL
						ret
					end
					if a3 == 0 then
						movi @res, -dar.EINVAL
						ret
					end

					t0 = mem64[a3 + ThreadStack.base]
					if t0 == 0 then
						movi @res, -dar.EINVAL
						ret
					end

					frame save abi.lr, abi.s0, abi.s1, align 16
						thr_s = a0
						procs_s = t0
						t0 = 0
						mem64[thr_s + Thread.handle] = t0
						mem64[thr_s + Thread.aux0] = procs_s

						// spawn(procs, &t.handle, entry, arg)
						a3 = a2
						a2 = a1
						a1 = thr_s
						a0 = procs_s
						invoke spawn
					end
					ret
				end

			// join_thread(arg0=Thread*) -> ret0=0 or -errno
			join_thread:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let res @ abi.ret0
					let t0 @ abi.t0, t1 @ abi.t1
					let thr_s @ abi.s0

					if a0 == 0 then
						movi @res, -dar.EINVAL
						ret
					end

					t0 = mem64[a0 + Thread.handle]
					t1 = mem64[a0 + Thread.aux0]
					if t0 == 0 then
						movi @res, -dar.EINVAL
						ret
					end
					if t1 == 0 then
						movi @res, -dar.EINVAL
						ret
					end

					frame save abi.lr, abi.s0, align 16
						thr_s = a0
						a0 = t1
						a1 = t0
						a2 = 0
						invoke join
						t0 = 0
						mem64[thr_s + Thread.handle] = t0
					end
					ret
				end

			// barrier_init(arg0=Barrier*, arg1=target_count)
			barrier_init:
				do
					let b @ abi.arg0, cnt @ abi.arg1, t0 @ abi.t0
					t0 = 0
					mem32[b + Barrier.target] = cnt:32
					mem32[b + Barrier.arrived] = t0:32
					mem32[b + Barrier.epoch] = t0:32
					mem32[b + Barrier._pad] = t0:32
					ret
				end

			// barrier_wait(arg0=Barrier*) -> ret0=1 for serial/last thread, 0 for others
			barrier_wait:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1
					let res @ abi.ret0
					let b_s @ abi.s0, ep_s @ abi.s1, tgt_s @ abi.s2

					frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
						b_s = a0
						tgt_s:32 = mem32[b_s + Barrier.target]

						a0 = b_s
						a0 += Barrier.epoch
						invoke atom.load_acquire_u32
						ep_s = res

						a0 = b_s
						a0 += Barrier.arrived
						a1 = 1
						invoke atom.fetch_add_u32
						res:32 += 1

						if res:32 == tgt_s:32 then
							a0 = b_s
							a0 += Barrier.arrived
							a1 = 0
							invoke atom.store_release_u32

							a0 = b_s
							a0 += Barrier.epoch
							a1 = 1
							invoke atom.fetch_add_u32

							a0 = b_s
							a0 += Barrier.epoch
							invoke sync.futex_wake_all
							res = 1
						else
							while b_s ~= 0 do
								a0 = b_s
								a0 += Barrier.epoch
								invoke atom.load_acquire_u32
								if res:32 ~= ep_s:32 then
									break
								end
								a0 = b_s
								a0 += Barrier.epoch
								a1 = ep_s
								invoke sync.futex_wait
							end
							res = 0
						end
					end
					ret
				end

			// cpu_count() -> ret0=u32 logical CPU count (>= 1, via BSD sysctl CTL_HW/HW_NCPU)
			cpu_count:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
					let t0 @ abi.t0, res @ abi.ret0
					frame locals(mib: u32[2], ncpu: u32, _pad: u32, olen: u64), align 16
						t0:32 = 6 // CTL_HW
						mem32[stack + frame.mib + 0] = t0:32
						t0:32 = 3 // HW_NCPU
						mem32[stack + frame.mib + 4] = t0:32
						t0:32 = 1
						mem32[stack + frame.ncpu] = t0:32
						t0 = 4
						mem64[stack + frame.olen] = t0
						addr_stack @a0, frame.mib
						a1 = 2
						addr_stack @a2, frame.ncpu
						addr_stack @a3, frame.olen
						a4 = 0
						a5 = 0
						if_arch aarch64
							sys_trap 202
						else
							sys_trap 0x20000CA
						end
						res:32 = mem32[stack + frame.ncpu]
						if res:32 == 0 then
							res:32 = 1
						end
					end
					ret
				end

			end

		end
