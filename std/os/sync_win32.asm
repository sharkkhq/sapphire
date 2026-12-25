// std/os/sync_win32.asm — Layer 2: Dual-Arch Windows Native Synchronization Primitives
// Targets: `win64_a64` and `win64_x64`.
// Dependencies: Layer 0 (std/abi/win32.asm) only. Zero hidden mutable globals.
// Provides:
//   - Core region (`text`, `iat`, `idt`, `rdata` -> KERNEL32.dll):
//       SRWLock mutex/rwlock, ConditionVariable, InitOnce, Event, Semaphore
//   - Optional futex region (`futex_text`, `futex_iat`, `futex_idt`, `futex_rdata` -> api-ms-win-core-synch-l1-2-0.dll):
//       WaitOnAddress, WakeByAddressSingle, WakeByAddressAll
// Emits 0 bytes on import.

module_version 1, 0, 0

import "../abi/win32.asm" as w32

// Caller-owned INIT_ONCE state (8 bytes, zero-initializable)
struct WinOnce, layout=c
	ptr: u64
end
assert WinOnce.SIZE == 8

// Uniform cross-OS synchronization structs (binary-compatible with Win32 SRWLOCK / CONDITION_VARIABLE / INIT_ONCE / HANDLE)
struct Mutex, layout=c
	ptr: u64
end
assert Mutex.SIZE == 8

struct Condvar, layout=c
	ptr: u64
end
assert Condvar.SIZE == 8

struct RwLock, layout=c
	srw:  u64
	_pad: u64
end
assert RwLock.SIZE == 16

struct Semaphore, layout=c
	handle: u64
end
assert Semaphore.SIZE == 8

struct Once, layout=c
	ptr: u64
end
assert Once.SIZE == 8

// ============================================================================
// Callback & Public Contracts
// ============================================================================
contract iat_InitializeSRWLock
	callback
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end
	contract iat_AcquireSRWLockExclusive
		callback
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end
		contract iat_TryAcquireSRWLockExclusive
			callback
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end
			contract iat_ReleaseSRWLockExclusive
				callback
					inputs    abi.arg0
					outputs   none
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_AcquireSRWLockShared
					callback
						inputs    abi.arg0
						outputs   none
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_ReleaseSRWLockShared
						callback
							inputs    abi.arg0
							outputs   none
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_InitializeConditionVariable
							callback
								inputs    abi.arg0
								outputs   none
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end
							contract iat_SleepConditionVariableSRW
								callback
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end
								contract iat_WakeConditionVariable
									callback
										inputs    abi.arg0
										outputs   none
										clobbers  abi.volatile, flags
										stack_max 0
										stack_net 0
									end
									contract iat_WakeAllConditionVariable
										callback
											inputs    abi.arg0
											outputs   none
											clobbers  abi.volatile, flags
											stack_max 0
											stack_net 0
										end
										contract iat_InitOnceInitialize
											callback
												inputs    abi.arg0
												outputs   none
												clobbers  abi.volatile, flags
												stack_max 0
												stack_net 0
											end
											contract iat_InitOnceBeginInitialize
												callback
													inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
													outputs   abi.ret0
													clobbers  abi.volatile, flags
													stack_max 0
													stack_net 0
												end
												contract iat_InitOnceComplete
													callback
														inputs    abi.arg0, abi.arg1, abi.arg2
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end
													contract iat_CreateEventA
														callback
															inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
															outputs   abi.ret0
															clobbers  abi.volatile, flags
															stack_max 0
															stack_net 0
														end
														contract iat_SetEvent
															callback
																inputs    abi.arg0
																outputs   abi.ret0
																clobbers  abi.volatile, flags
																stack_max 0
																stack_net 0
															end
															contract iat_ResetEvent
																callback
																	inputs    abi.arg0
																	outputs   abi.ret0
																	clobbers  abi.volatile, flags
																	stack_max 0
																	stack_net 0
																end
																contract iat_CreateSemaphoreA
																	callback
																		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																		outputs   abi.ret0
																		clobbers  abi.volatile, flags
																		stack_max 0
																		stack_net 0
																	end
																	contract iat_ReleaseSemaphore
																		callback
																			inputs    abi.arg0, abi.arg1, abi.arg2
																			outputs   abi.ret0
																			clobbers  abi.volatile, flags
																			stack_max 0
																			stack_net 0
																		end
																		contract iat_WaitForSingleObject
																			callback
																				inputs    abi.arg0, abi.arg1
																				outputs   abi.ret0
																				clobbers  abi.volatile, flags
																				stack_max 0
																				stack_net 0
																			end
																			contract iat_CloseHandle
																				callback
																					inputs    abi.arg0
																					outputs   abi.ret0
																					clobbers  abi.volatile, flags
																					stack_max 0
																					stack_net 0
																				end
																				contract iat_WaitOnAddress
																					callback
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, flags
																						stack_max 0
																						stack_net 0
																					end
																					contract iat_WakeByAddressSingle
																						callback
																							inputs    abi.arg0
																							outputs   none
																							clobbers  abi.volatile, flags
																							stack_max 0
																							stack_net 0
																						end
																						contract iat_WakeByAddressAll
																							callback
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, flags
																								stack_max 0
																								stack_net 0
																							end

																							// ---- Public Routine Contracts ----
																							// hydro: function mutex_init(m: *Mutex)
																							contract mutex_init
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function mutex_lock(m: *Mutex)
																							contract mutex_lock
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function mutex_trylock(m: *Mutex): bool
																							contract mutex_trylock
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function mutex_unlock(m: *Mutex)
																							contract mutex_unlock
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function rwlock_lock_shared(rw: *RwLock)
																							contract rwlock_lock_shared
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function rwlock_unlock_shared(rw: *RwLock)
																							contract rwlock_unlock_shared
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function cond_init(cv: *Condvar)
																							contract cond_init
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function cond_wait(cv: *Condvar, m: *Mutex, timeout_ms: u32): bool
																							contract cond_wait
																								inputs    abi.arg0, abi.arg1, abi.arg2
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function cond_wait_s(cv: *Condvar, m: *Mutex)
																							contract cond_wait_s
																								inputs    abi.arg0, abi.arg1
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function cond_wait_timeout_ns(cv: *Condvar, m: *Mutex, timeout_ns: u64): i64
																							contract cond_wait_timeout_ns
																								inputs    abi.arg0, abi.arg1, abi.arg2
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 64
																								stack_net 0
																							end
																							// hydro: function cond_wake_one(cv: *Condvar)
																							contract cond_wake_one
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function cond_wake_all(cv: *Condvar)
																							contract cond_wake_all
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function once_init(o: *Once)
																							contract once_init
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function once_begin(o: *Once): bool
																							contract once_begin
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 80
																								stack_net 0
																							end
																							// hydro: function once_finish(o: *Once): bool
																							contract once_finish
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function event_create(manual_reset: u32, initial_state: u32): u64
																							contract event_create
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function event_set(handle: u64): bool
																							contract event_set
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function event_reset(handle: u64): bool
																							contract event_reset
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function event_wait(handle: u64, timeout_ms: u32): u32
																							contract event_wait
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function sem_create(initial_count: u32, max_count: u32): u64
																							contract sem_create
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function sem_wait(handle: u64, timeout_ms: u32): u32
																							contract sem_wait
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function sem_post(handle: u64, release_count: u32): bool
																							contract sem_post
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function sem_init_s(s: *Semaphore, initial: u32)
																							contract sem_init_s
																								inputs    abi.arg0, abi.arg1
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 64
																								stack_net 0
																							end
																							// hydro: function sem_wait_s(s: *Semaphore)
																							contract sem_wait_s
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function sem_trywait_s(s: *Semaphore): bool
																							contract sem_trywait_s
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function sem_post_s(s: *Semaphore)
																							contract sem_post_s
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function sem_close_s(s: *Semaphore)
																							contract sem_close_s
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function handle_close(handle: u64): bool
																							contract handle_close
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function wait_on_address(addr: *const u8, cmp_addr: *const u8, size: usize, timeout_ms: u32): bool
																							contract wait_on_address
																								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function wake_address_one(addr: *const u8)
																							contract wake_address_one
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function wake_address_all(addr: *const u8)
																							contract wake_address_all
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function futex_wait(uaddr: *u32, expected: u32): i32
																							contract futex_wait
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 80
																								stack_net 0
																							end
																							// hydro: function futex_wake_one(uaddr: *u32): i32
																							contract futex_wake_one
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function futex_wake_all(uaddr: *u32): i32
																							contract futex_wake_all
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							// hydro: function futex_wake(uaddr: *u32, count: u32): i32
																							contract futex_wake
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end

																							// ---- Zero-Byte Cross-OS Compatibility Aliases ----
																							// hydro: function cond_signal(cv: *Condvar)
																							alias cond_signal = cond_wake_one
																							// hydro: function cond_broadcast(cv: *Condvar)
																							alias cond_broadcast = cond_wake_all
																							// hydro: function rwlock_init(rw: *RwLock)
																							alias rwlock_init = mutex_init
																							// hydro: function rwlock_rlock(rw: *RwLock)
																							alias rwlock_rlock = rwlock_lock_shared
																							// hydro: function rwlock_runlock(rw: *RwLock)
																							alias rwlock_runlock = rwlock_unlock_shared
																							// hydro: function rwlock_wlock(rw: *RwLock)
																							alias rwlock_wlock = mutex_lock
																							// hydro: function rwlock_wunlock(rw: *RwLock)
																							alias rwlock_wunlock = mutex_unlock

																							// ============================================================================
																							// Core Implementation Region (KERNEL32.dll)
																							// ============================================================================
																							region text, align=16

																							if_arch aarch64

																								align 4
																								mutex_init:
																									tail [iat_InitializeSRWLock] using x8

																									align 4
																								mutex_lock:
																									tail [iat_AcquireSRWLockExclusive] using x8

																									// mutex_trylock(x0=SrwLock*) -> x0=1 if acquired, 0 otherwise (TryAcquireSRWLockExclusive returns BOOLEAN u8)
																									align 4
																								mutex_trylock:
																									frame save x29, x30 align 16
																										call [iat_TryAcquireSRWLockExclusive] using x8
																										uxtb w0, w0
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									align 4
																								mutex_unlock:
																									tail [iat_ReleaseSRWLockExclusive] using x8

																									align 4
																								rwlock_lock_shared:
																									tail [iat_AcquireSRWLockShared] using x8

																									align 4
																								rwlock_unlock_shared:
																									tail [iat_ReleaseSRWLockShared] using x8

																									align 4
																								cond_init:
																									tail [iat_InitializeConditionVariable] using x8

																									// cond_wait(x0=ConditionVariable*, x1=SrwLock*, w2=timeout_ms) -> x0=1 if woken, 0 on timeout/error
																									align 4
																								cond_wait:
																									frame save x29, x30 align 16
																										mov w3, 0                       // Flags=0 (SRWLock held exclusively)
																										call [iat_SleepConditionVariableSRW] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									align 4
																								cond_wake_one:
																									tail [iat_WakeConditionVariable] using x8

																									align 4
																								cond_wake_all:
																									tail [iat_WakeAllConditionVariable] using x8

																									align 4
																								once_init:
																									tail [iat_InitOnceInitialize] using x8

																									// once_begin(x0=WinOnce*) -> x0=1 if winner (must init & call once_finish), 0 if already done, -1 on error
																									align 4
																								once_begin:
																									frame save x29, x30, locals(pending: u32) align 16
																										str wzr, [sp, frame.pending]
																										mov w1, 0                       // dwFlags = 0 (synchronous)
																										add x2, sp, frame.pending
																										mov x3, 0                       // lpContext = NULL
																										call [iat_InitOnceBeginInitialize] using x8
																										cbz w0, .ob_err
																										ldr w0, [sp, frame.pending]
																										cmp w0, 0
																										cset x0, ne
																										b .ob_ret
																									.ob_err:
																										mov x0, -1
																									.ob_ret:
																									end
																									ret

																									align 4
																								once_finish:
																									frame save x29, x30 align 16
																										mov w1, 0
																										mov x2, 0
																										call [iat_InitOnceComplete] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									// event_create(w0=manual_reset, w1=initial_state) -> x0=HANDLE or 0
																									align 4
																								event_create:
																									mov w2, w1
																									mov w1, w0
																									mov x0, 0
																									mov x3, 0
																									tail [iat_CreateEventA] using x8

																									align 4
																								event_set:
																									frame save x29, x30 align 16
																										call [iat_SetEvent] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									align 4
																								event_reset:
																									frame save x29, x30 align 16
																										call [iat_ResetEvent] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									align 4
																								event_wait:
																									tail [iat_WaitForSingleObject] using x8

																									// sem_create(w0=initial_count, w1=max_count) -> x0=HANDLE or 0
																									align 4
																								sem_create:
																									mov w2, w1
																									mov w1, w0
																									mov x0, 0
																									mov x3, 0
																									tail [iat_CreateSemaphoreA] using x8

																									align 4
																								sem_wait:
																									tail [iat_WaitForSingleObject] using x8

																									// sem_post(x0=HANDLE, w1=release_count) -> x0=1/0
																									align 4
																								sem_post:
																									frame save x29, x30 align 16
																										mov x2, 0
																										call [iat_ReleaseSemaphore] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									align 4
																								handle_close:
																									frame save x29, x30 align 16
																										call [iat_CloseHandle] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									// cond_wait_s(x0=Condvar*, x1=Mutex*)
																									align 4
																								cond_wait_s:
																									frame save x29, x30 align 16
																										mov w2, w32.INFINITE
																										mov w3, 0
																										call [iat_SleepConditionVariableSRW] using x8
																									end
																									ret

																									// cond_wait_timeout_ns(x0=Condvar*, x1=Mutex*, x2=timeout_ns) -> x0=1 if woken, 0 if timed out
																									align 4
																								cond_wait_timeout_ns:
																									frame save x29, x30 align 16
																										cbz x2, .cwt_zero
																										movi x9, 999999
																										adds x10, x2, x9
																										csinv x10, x10, xzr, cc
																										movi x9, 1000000
																										udiv x10, x10, x9
																										movi x11, 0xfffffffe
																										cmp x10, x11
																										csel x2, x11, x10, hi
																										b .cwt_call
																									.cwt_zero:
																										mov w2, 0
																									.cwt_call:
																										mov w3, 0
																										call [iat_SleepConditionVariableSRW] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									// sem_init_s(x0=Semaphore*, w1=initial)
																									align 4
																								sem_init_s:
																									frame save x19, x29, x30 align 16
																										cbz x0, .sis_done
																										mov x19, x0
																										mov x0, 0
																										// w1 = lInitialCount
																										movi w2, 0x7fffffff
																										mov x3, 0
																										call [iat_CreateSemaphoreA] using x8
																										str x0, [x19, Semaphore.handle]
																									.sis_done:
																									end
																									ret

																									// sem_wait_s(x0=Semaphore*)
																									align 4
																								sem_wait_s:
																									frame save x29, x30 align 16
																										cbz x0, .sws_done
																										ldr x0, [x0, Semaphore.handle]
																										cbz x0, .sws_done
																										mov w1, w32.INFINITE
																										call [iat_WaitForSingleObject] using x8
																									.sws_done:
																									end
																									ret

																									// sem_trywait_s(x0=Semaphore*) -> x0=1 if acquired, 0 otherwise
																									align 4
																								sem_trywait_s:
																									frame save x29, x30 align 16
																										cbz x0, .sts_no
																										ldr x0, [x0, Semaphore.handle]
																										cbz x0, .sts_no
																										mov w1, 0
																										call [iat_WaitForSingleObject] using x8
																										cmp w0, w32.WAIT_OBJECT_0
																										cset x0, eq
																										b .sts_done
																									.sts_no:
																										mov x0, 0
																									.sts_done:
																									end
																									ret

																									// sem_post_s(x0=Semaphore*)
																									align 4
																								sem_post_s:
																									frame save x29, x30 align 16
																										cbz x0, .sps_done
																										ldr x0, [x0, Semaphore.handle]
																										cbz x0, .sps_done
																										mov w1, 1
																										mov x2, 0
																										call [iat_ReleaseSemaphore] using x8
																									.sps_done:
																									end
																									ret

																									// sem_close_s(x0=Semaphore*)
																									align 4
																								sem_close_s:
																									frame save x29, x30 align 16
																										cbz x0, .scs_done
																										ldr x9, [x0, Semaphore.handle]
																										cbz x9, .scs_done
																										str xzr, [x0, Semaphore.handle]
																										mov x0, x9
																										call [iat_CloseHandle] using x8
																									.scs_done:
																									end
																									ret

																								elseif_arch x86_64

																									align 16
																								mutex_init:
																									frame outargs 32 align 16
																										call [iat_InitializeSRWLock] // advise:contract iat_InitializeSRWLock
																									end
																									ret

																									align 16
																								mutex_lock:
																									frame outargs 32 align 16
																										call [iat_AcquireSRWLockExclusive] // advise:contract iat_AcquireSRWLockExclusive
																									end
																									ret

																									align 16
																								mutex_trylock:
																									frame outargs 32 align 16
																										call [iat_TryAcquireSRWLockExclusive] // advise:contract iat_TryAcquireSRWLockExclusive
																										test al, al
																										setnz al
																										movzx eax, al
																									end
																									ret

																									align 16
																								mutex_unlock:
																									frame outargs 32 align 16
																										call [iat_ReleaseSRWLockExclusive] // advise:contract iat_ReleaseSRWLockExclusive
																									end
																									ret

																									align 16
																								rwlock_lock_shared:
																									frame outargs 32 align 16
																										call [iat_AcquireSRWLockShared] // advise:contract iat_AcquireSRWLockShared
																									end
																									ret

																									align 16
																								rwlock_unlock_shared:
																									frame outargs 32 align 16
																										call [iat_ReleaseSRWLockShared] // advise:contract iat_ReleaseSRWLockShared
																									end
																									ret

																									align 16
																								cond_init:
																									frame outargs 32 align 16
																										call [iat_InitializeConditionVariable] // advise:contract iat_InitializeConditionVariable
																									end
																									ret

																									align 16
																								cond_wait:
																									frame outargs 32 align 16
																										xor r9d, r9d
																										call [iat_SleepConditionVariableSRW] // advise:contract iat_SleepConditionVariableSRW
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									align 16
																								cond_wake_one:
																									frame outargs 32 align 16
																										call [iat_WakeConditionVariable] // advise:contract iat_WakeConditionVariable
																									end
																									ret

																									align 16
																								cond_wake_all:
																									frame outargs 32 align 16
																										call [iat_WakeAllConditionVariable] // advise:contract iat_WakeAllConditionVariable
																									end
																									ret

																									align 16
																								once_init:
																									frame outargs 32 align 16
																										call [iat_InitOnceInitialize] // advise:contract iat_InitOnceInitialize
																									end
																									ret

																									align 16
																								once_begin:
																									frame outargs 32, locals(pending: u32) align 16
																										mov dword [rsp + frame.pending], 0
																										xor edx, edx
																										lea r8, [rsp + frame.pending]
																										xor r9d, r9d
																										call [iat_InitOnceBeginInitialize] // advise:contract iat_InitOnceBeginInitialize
																										test eax, eax
																										jz .ob_err
																										cmp dword [rsp + frame.pending], 0
																										setnz al
																										movzx eax, al
																										jmp .ob_ret
																									.ob_err:
																										mov rax, -1
																									.ob_ret:
																									end
																									ret

																									align 16
																								once_finish:
																									frame outargs 32 align 16
																										xor edx, edx
																										xor r8d, r8d
																										call [iat_InitOnceComplete] // advise:contract iat_InitOnceComplete
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									align 16
																								event_create:
																									frame outargs 32 align 16
																										mov r8d, edx
																										mov edx, ecx
																										xor ecx, ecx
																										xor r9d, r9d
																										call [iat_CreateEventA] // advise:contract iat_CreateEventA
																									end
																									ret

																									align 16
																								event_set:
																									frame outargs 32 align 16
																										call [iat_SetEvent] // advise:contract iat_SetEvent
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									align 16
																								event_reset:
																									frame outargs 32 align 16
																										call [iat_ResetEvent] // advise:contract iat_ResetEvent
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									align 16
																								event_wait:
																									frame outargs 32 align 16
																										call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																									end
																									ret

																									align 16
																								sem_create:
																									frame outargs 32 align 16
																										mov r8d, edx
																										mov edx, ecx
																										xor ecx, ecx
																										xor r9d, r9d
																										call [iat_CreateSemaphoreA] // advise:contract iat_CreateSemaphoreA
																									end
																									ret

																									align 16
																								sem_wait:
																									frame outargs 32 align 16
																										call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																									end
																									ret

																									align 16
																								sem_post:
																									frame outargs 32 align 16
																										xor r8d, r8d
																										call [iat_ReleaseSemaphore] // advise:contract iat_ReleaseSemaphore
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									align 16
																								handle_close:
																									frame outargs 32 align 16
																										call [iat_CloseHandle] // advise:contract iat_CloseHandle
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									// cond_wait_s(rcx=Condvar*, rdx=Mutex*)
																									align 16
																								cond_wait_s:
																									frame outargs 32 align 16
																										mov r8d, w32.INFINITE
																										xor r9d, r9d
																										call [iat_SleepConditionVariableSRW] // advise:contract iat_SleepConditionVariableSRW
																									end
																									ret

																									// cond_wait_timeout_ns(rcx=Condvar*, rdx=Mutex*, r8=timeout_ns) -> rax=1 if woken, 0 if timed out
																									align 16
																								cond_wait_timeout_ns:
																									frame save rbx, rdi, outargs 32 align 16
																										mov rbx, rcx
																										mov rdi, rdx
																										test r8, r8
																										jz .cwt_zero
																										mov rax, r8
																										add rax, 999999
																										jnc .cwt_no_ovf
																										mov rax, -1
																									.cwt_no_ovf:
																										xor edx, edx
																										mov ecx, 1000000
																										div rcx
																										mov ecx, 0xfffffffe
																										cmp rax, rcx
																										cmova rax, rcx
																										mov r8d, eax
																										jmp .cwt_call
																									.cwt_zero:
																										xor r8d, r8d
																									.cwt_call:
																										mov rcx, rbx
																										mov rdx, rdi
																										xor r9d, r9d
																										call [iat_SleepConditionVariableSRW] // advise:contract iat_SleepConditionVariableSRW
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									// sem_init_s(rcx=Semaphore*, edx=initial)
																									align 16
																								sem_init_s:
																									frame save rbx, outargs 32 align 16
																										test rcx, rcx
																										jz .sis_done
																										mov rbx, rcx
																										xor ecx, ecx
																										// edx = lInitialCount
																										mov r8d, 0x7fffffff
																										xor r9d, r9d
																										call [iat_CreateSemaphoreA] // advise:contract iat_CreateSemaphoreA
																										mov [rbx + Semaphore.handle], rax
																									.sis_done:
																									end
																									ret

																									// sem_wait_s(rcx=Semaphore*)
																									align 16
																								sem_wait_s:
																									frame outargs 32 align 16
																										test rcx, rcx
																										jz .sws_done
																										mov rcx, [rcx + Semaphore.handle]
																										test rcx, rcx
																										jz .sws_done
																										mov edx, w32.INFINITE
																										call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																									.sws_done:
																									end
																									ret

																									// sem_trywait_s(rcx=Semaphore*) -> rax=1 if acquired, 0 otherwise
																									align 16
																								sem_trywait_s:
																									frame outargs 32 align 16
																										test rcx, rcx
																										jz .sts_no
																										mov rcx, [rcx + Semaphore.handle]
																										test rcx, rcx
																										jz .sts_no
																										xor edx, edx
																										call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																										test eax, eax
																										sete al
																										movzx eax, al
																										jmp .sts_done
																									.sts_no:
																										xor eax, eax
																									.sts_done:
																									end
																									ret

																									// sem_post_s(rcx=Semaphore*)
																									align 16
																								sem_post_s:
																									frame outargs 32 align 16
																										test rcx, rcx
																										jz .sps_done
																										mov rcx, [rcx + Semaphore.handle]
																										test rcx, rcx
																										jz .sps_done
																										mov edx, 1
																										xor r8d, r8d
																										call [iat_ReleaseSemaphore] // advise:contract iat_ReleaseSemaphore
																									.sps_done:
																									end
																									ret

																									// sem_close_s(rcx=Semaphore*)
																									align 16
																								sem_close_s:
																									frame outargs 32 align 16
																										test rcx, rcx
																										jz .scs_done
																										mov rax, [rcx + Semaphore.handle]
																										test rax, rax
																										jz .scs_done
																										mov qword [rcx + Semaphore.handle], 0
																										mov rcx, rax
																										call [iat_CloseHandle] // advise:contract iat_CloseHandle
																									.scs_done:
																									end
																									ret

																								else
																									assert 0
																							end

																							end

																							// ============================================================================
																							// Optional Address-Wait / Futex Region (api-ms-win-core-synch-l1-2-0.dll)
																							// ============================================================================
																							region futex_text, exec, align=16

																							if_arch aarch64

																								// wait_on_address(x0=addr, x1=cmp_addr, x2=size_1_2_4_8, w3=timeout_ms) -> x0=1/0
																								align 4
																								wait_on_address:
																									frame save x29, x30 align 16
																										call [iat_WaitOnAddress] using x8
																										cmp w0, 0
																										cset x0, ne
																									end
																									ret

																									align 4
																								wake_address_one:
																									tail [iat_WakeByAddressSingle] using x8

																									align 4
																								wake_address_all:
																									tail [iat_WakeByAddressAll] using x8

																									// futex_wait(x0=uaddr, w1=expected) -> x0=0 on success, -1 on error
																									align 4
																								futex_wait:
																									frame save x29, x30, locals(exp: u32) align 16
																										str w1, [sp, frame.exp]
																										add x1, sp, frame.exp
																										mov x2, 4
																										mov w3, w32.INFINITE
																										call [iat_WaitOnAddress] using x8
																										cmp w0, 0
																										mov x9, -1
																										csel x0, xzr, x9, ne
																									end
																									ret

																									// futex_wake_one(x0=uaddr) -> x0=0
																									align 4
																								futex_wake_one:
																									frame save x29, x30 align 16
																										call [iat_WakeByAddressSingle] using x8
																										mov x0, 0
																									end
																									ret

																									// futex_wake_all(x0=uaddr) -> x0=0
																									align 4
																								futex_wake_all:
																									frame save x29, x30 align 16
																										call [iat_WakeByAddressAll] using x8
																										mov x0, 0
																									end
																									ret

																									// futex_wake(x0=uaddr, w1=count) -> x0=0
																									align 4
																								futex_wake:
																									frame save x29, x30 align 16
																										cmp w1, 1
																										b.hi .fw_all
																										call [iat_WakeByAddressSingle] using x8
																										b .fw_done
																									.fw_all:
																										call [iat_WakeByAddressAll] using x8
																									.fw_done:
																										mov x0, 0
																									end
																									ret

																								elseif_arch x86_64

																									align 16
																								wait_on_address:
																									frame outargs 32 align 16
																										call [iat_WaitOnAddress] // advise:contract iat_WaitOnAddress
																										test eax, eax
																										setnz al
																										movzx eax, al
																									end
																									ret

																									align 16
																								wake_address_one:
																									frame outargs 32 align 16
																										call [iat_WakeByAddressSingle] // advise:contract iat_WakeByAddressSingle
																									end
																									ret

																									align 16
																								wake_address_all:
																									frame outargs 32 align 16
																										call [iat_WakeByAddressAll] // advise:contract iat_WakeByAddressAll
																									end
																									ret

																									// futex_wait(rcx=uaddr, edx=expected) -> rax=0 on success, -1 on error
																									align 16
																								futex_wait:
																									frame outargs 32, locals(exp: u32) align 16
																										mov [rsp + frame.exp], edx
																										lea rdx, [rsp + frame.exp]
																										mov r8d, 4
																										mov r9d, w32.INFINITE
																										call [iat_WaitOnAddress] // advise:contract iat_WaitOnAddress
																										test eax, eax
																										jz .fw_err
																										xor eax, eax
																										jmp .fw_done
																									.fw_err:
																										mov rax, -1
																									.fw_done:
																									end
																									ret

																									// futex_wake_one(rcx=uaddr) -> rax=0
																									align 16
																								futex_wake_one:
																									frame outargs 32 align 16
																										call [iat_WakeByAddressSingle] // advise:contract iat_WakeByAddressSingle
																										xor eax, eax
																									end
																									ret

																									// futex_wake_all(rcx=uaddr) -> rax=0
																									align 16
																								futex_wake_all:
																									frame outargs 32 align 16
																										call [iat_WakeByAddressAll] // advise:contract iat_WakeByAddressAll
																										xor eax, eax
																									end
																									ret

																									// futex_wake(rcx=uaddr, edx=count) -> rax=0
																									align 16
																								futex_wake:
																									frame outargs 32 align 16
																										cmp edx, 1
																										ja .fw_all
																										call [iat_WakeByAddressSingle] // advise:contract iat_WakeByAddressSingle
																										jmp .fw_done
																									.fw_all:
																										call [iat_WakeByAddressAll] // advise:contract iat_WakeByAddressAll
																									.fw_done:
																										xor eax, eax
																									end
																									ret

																								else
																									assert 0
																							end

																							end

																							// ---- Composable PE32+ Import Regions for KERNEL32.dll ----
																							dll_import wsync, "KERNEL32.dll"
																								InitializeSRWLock
																								AcquireSRWLockExclusive
																								TryAcquireSRWLockExclusive
																								ReleaseSRWLockExclusive
																								AcquireSRWLockShared
																								ReleaseSRWLockShared
																								InitializeConditionVariable
																								SleepConditionVariableSRW
																								WakeConditionVariable
																								WakeAllConditionVariable
																								InitOnceInitialize
																								InitOnceBeginInitialize
																								InitOnceComplete
																								CreateEventA
																								SetEvent
																								ResetEvent
																								CreateSemaphoreA
																								ReleaseSemaphore
																								WaitForSingleObject
																								CloseHandle
																							end

																							region iat, align=8
																								emit wsync_iat
																							end

																							region idt, align=4
																								emit wsync_idt
																							end

																							region rdata, align=8
																								emit wsync_rdata
																							end

																							// ---- Optional PE32+ Import Regions for api-ms-win-core-synch-l1-2-0.dll (WaitOnAddress) ----
																							dll_import futex, "api-ms-win-core-synch-l1-2-0.dll"
																								WaitOnAddress
																								WakeByAddressSingle
																								WakeByAddressAll
																							end
