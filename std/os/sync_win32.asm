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

if_arch x86
	bits 64
end

// Caller-owned INIT_ONCE state (8 bytes, zero-initializable)
struct WinOnce, layout=c
	ptr: u64
end
assert WinOnce.SIZE == 8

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
																							contract mutex_init
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract mutex_lock
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract mutex_trylock
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract mutex_unlock
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract rwlock_lock_shared
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract rwlock_unlock_shared
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract cond_init
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract cond_wait
																								inputs    abi.arg0, abi.arg1, abi.arg2
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract cond_wake_one
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract cond_wake_all
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract once_init
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract once_begin
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 80
																								stack_net 0
																							end
																							contract once_finish
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract event_create
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract event_set
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract event_reset
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract event_wait
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract sem_create
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract sem_wait
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract sem_post
																								inputs    abi.arg0, abi.arg1
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract handle_close
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract wait_on_address
																								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																								outputs   abi.ret0
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract wake_address_one
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end
																							contract wake_address_all
																								inputs    abi.arg0
																								outputs   none
																								clobbers  abi.volatile, abi.lr, flags
																								stack_max 48
																								stack_net 0
																							end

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

																								else
																									assert 0
																							end

																							end

																							// ============================================================================
																							// Optional Address-Wait / Futex Region (api-ms-win-core-synch-l1-2-0.dll)
																							// ============================================================================
																							region futex_text, align=16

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
