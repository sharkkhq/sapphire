// std/os/thread.asm — Layer 2: Unified Cross-OS Zero-Byte Threading Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)       -> std/os/thread_linux.asm
//   - macOS  (`darwin_a64`, `darwin_x64`)  -> std/os/thread_darwin.asm
//   - Win64  (`win64_x64`, `win64_a64`)    -> std/os/win32_proc.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Uniform Cross-OS API (all 6 targets, <= 4 GP args):
//   spawn(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
//   join(t: *Thread): i64
//   current_id(): u64

module_version 1, 0, 0

// Caller-owned cross-OS thread handle (64 bytes, 8-byte aligned).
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

// Caller-owned stack / platform descriptor (16 bytes, 8-byte aligned).
//   - Linux:  base = stack buffer base (non-null), size = stack size in bytes (>= 64)
//   - Darwin: base = DarwinThreadProcs* (non-null), size = optional stack hint (0 = default)
//   - Win64:  stack_desc may be NULL (0), or base = 0, size = dwStackSize (0 = default)
struct ThreadStack, layout=c
	base: u64
	size: u64
end
assert ThreadStack.SIZE == 16
assert ThreadStack.ALIGN == 8

if_abi linux
	import "thread_linux.asm" as impl

	// Uniform cross-OS threading API
	// hydro: function spawn(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
	alias spawn        = impl.spawn_thread
	// hydro: function spawn_thread(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
	alias spawn_thread = impl.spawn_thread // advise:ignore prefix-stutter
	// hydro: function join(t: *Thread): i64
	alias join         = impl.join_thread
	// hydro: function join_thread(t: *Thread): i64
	alias join_thread  = impl.join_thread // advise:ignore prefix-stutter
	// hydro: function current_id(): u64
	alias current_id   = impl.current_id
	// hydro: function cpu_count(): u32
	alias cpu_count      = impl.cpu_count
	// hydro: function effective_cpus(): u32
	alias effective_cpus = impl.effective_cpus

	// Low-level & backwards-compatible Linux aliases
	// hydro: function spawn_raw(fn_ptr: *const u8, arg: u64, stack_top: *u8, ctid_ptr: *u32): i64
	alias spawn_raw            = impl.spawn
	// hydro: function join_raw(ctid_ptr: *u32): i64
	alias join_raw             = impl.join
	// hydro: function exit(code: i32)
	alias exit                 = impl.exit
	// hydro: function self(): i32
	alias self                 = impl.self
	alias cond_init            = impl.cond_init
	alias cond_wait            = impl.cond_wait
	alias cond_wait_timeout_ns = impl.cond_wait_timeout_ns
	alias cond_signal          = impl.cond_signal
	alias cond_broadcast       = impl.cond_broadcast
	alias barrier_init         = impl.barrier_init
	alias barrier_wait         = impl.barrier_wait
	alias rwlock_init          = impl.rwlock_init
	alias rwlock_rlock         = impl.rwlock_rlock
	alias rwlock_try_rlock     = impl.rwlock_try_rlock
	alias rwlock_runlock       = impl.rwlock_runlock
	alias rwlock_wlock         = impl.rwlock_wlock
	alias rwlock_try_wlock     = impl.rwlock_try_wlock
	alias rwlock_wunlock       = impl.rwlock_wunlock

	region text, align=16
		emit impl.text
		emit impl.ext_text
	end
elseif_abi darwin
	import "thread_darwin.asm" as impl

	// Uniform cross-OS threading API
	// hydro: function spawn(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
	alias spawn        = impl.spawn_thread
	// hydro: function spawn_thread(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
	alias spawn_thread = impl.spawn_thread // advise:ignore prefix-stutter
	// hydro: function join(t: *Thread): i64
	alias join         = impl.join_thread
	// hydro: function join_thread(t: *Thread): i64
	alias join_thread  = impl.join_thread // advise:ignore prefix-stutter
	// hydro: function current_id(): u64
	alias current_id   = impl.current_id
	// hydro: function cpu_count(): u32
	alias cpu_count      = impl.cpu_count
	// hydro: function effective_cpus(): u32
	alias effective_cpus = impl.cpu_count

	// Low-level & backwards-compatible Darwin aliases
	alias spawn_raw            = impl.spawn
	alias join_raw             = impl.join
	alias cond_init            = impl.cond_init
	alias cond_wait            = impl.cond_wait
	alias cond_wait_timeout_ns = impl.cond_wait_timeout_ns
	alias cond_signal          = impl.cond_signal
	alias cond_broadcast       = impl.cond_broadcast
	alias barrier_init         = impl.barrier_init
	alias barrier_wait         = impl.barrier_wait
	alias rwlock_init          = impl.rwlock_init
	alias rwlock_rlock         = impl.rwlock_rlock
	alias rwlock_try_rlock     = impl.rwlock_try_rlock
	alias rwlock_runlock       = impl.rwlock_runlock
	alias rwlock_wlock         = impl.rwlock_wlock
	alias rwlock_try_wlock     = impl.rwlock_try_wlock
	alias rwlock_wunlock       = impl.rwlock_wunlock

	region text, align=16
		emit impl.text
	end
elseif_abi win64
	import "../abi/win32.asm" as w32

	// Callback contracts for KERNEL32.dll IAT slots (self-contained so thread.asm composes with proc.asm)
	contract iat_CreateThread
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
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

				contract iat_GetCurrentThreadId
					callback
						inputs    none
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract iat_GetSystemInfo
						callback
							inputs    abi.arg0
							outputs   none
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// Uniform cross-OS threading API + backwards-compatible Win64 exports
						// hydro: function thread_create(start_fn: *const u8, arg: *u8, tid_out: *u32): u64
						contract thread_create // advise:ignore prefix-stutter
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function thread_join(handle: u64, timeout_ms: u32): u32
						contract thread_join // advise:ignore prefix-stutter
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 48
							stack_net 0
						end

						// hydro: function thread_close(handle: u64): bool
						contract thread_close // advise:ignore prefix-stutter
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 48
							stack_net 0
						end

						// hydro: function thread_id(): u64
						contract thread_id // advise:ignore prefix-stutter
							inputs    none
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 48
							stack_net 0
						end

						// hydro: function spawn_thread(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
						contract spawn_thread // advise:ignore prefix-stutter
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function join_thread(t: *Thread): i64
						contract join_thread // advise:ignore prefix-stutter
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function cpu_count(): u32
						contract cpu_count
							inputs    none
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 128
							stack_net 0
						end

						// hydro: function spawn(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
						alias spawn      = spawn_thread
						// hydro: function join(t: *Thread): i64
						alias join       = join_thread
						// hydro: function current_id(): u64
						alias current_id     = thread_id
						// hydro: function effective_cpus(): u32
						alias effective_cpus = cpu_count

						region text, align=16

						if_arch aarch64
							align 4
							// thread_create(x0=start_fn, x1=arg_ptr, x2=tid_out_or_0) -> x0=HANDLE or 0
							thread_create: // advise:ignore prefix-stutter
								mov x5, x2                          // lpThreadId
								mov x3, x1                          // lpParameter
								mov x2, x0                          // lpStartAddress
								mov x0, 0                           // lpThreadAttributes
								mov x1, 0                           // dwStackSize (default)
								mov w4, 0                           // dwCreationFlags
								tail [iat_CreateThread] using x8

								align 4
								// thread_join(x0=thread_h, w1=timeout_ms) -> w0=wait_result
							thread_join: // advise:ignore prefix-stutter
								tail [iat_WaitForSingleObject] using x8

								align 4
								// thread_close(x0=thread_h) -> x0=1/0
							thread_close: // advise:ignore prefix-stutter
								frame save x29, x30 align 16
									call [iat_CloseHandle] using x8
									cmp w0, 0
									cset x0, ne
								end
								ret

								align 4
								// thread_id() -> w0=tid
							thread_id: // advise:ignore prefix-stutter
								tail [iat_GetCurrentThreadId] using x8

								align 4
								// spawn_thread(x0=Thread*, x1=entry, x2=arg, x3=const ThreadStack*) -> x0=0 or -1
							spawn_thread:
								frame save x19, x29, x30 align 16
									cbz x0, .st_err
									cbz x1, .st_err
									mov x19, x0
									str xzr, [x19, Thread.handle]
									str xzr, [x19, Thread.aux0]
									mov x9, 0
									cbz x3, .st_sz_ok
									ldr x9, [x3, ThreadStack.size]
								.st_sz_ok:
									add x5, x19, Thread.aux0        // lpThreadId
									mov x3, x2                      // lpParameter
									mov x2, x1                      // lpStartAddress
									mov x1, x9                      // dwStackSize
									mov x0, 0                       // lpThreadAttributes
									mov w4, 0                       // dwCreationFlags
									call [iat_CreateThread] using x8
									cbz x0, .st_err
									str x0, [x19, Thread.handle]
									mov x0, 0
									b .st_done
								.st_err:
									mov x0, -1
								.st_done:
								end
								ret

								align 4
								// join_thread(x0=Thread*) -> x0=0 or -1
							join_thread:
								frame save x19, x20, x29, x30 align 16
									cbz x0, .jt_err
									mov x19, x0
									ldr x0, [x19, Thread.handle]
									cbz x0, .jt_err
									mov w1, w32.INFINITE
									call [iat_WaitForSingleObject] using x8
									mov w20, w0
									ldr x0, [x19, Thread.handle]
									str xzr, [x19, Thread.handle]
									call [iat_CloseHandle] using x8
									cmp w20, w32.WAIT_OBJECT_0
									mov x9, -1
									csel x0, xzr, x9, eq
									b .jt_done
								.jt_err:
									mov x0, -1
								.jt_done:
								end
								ret

								align 4
							cpu_count:
								frame save x30, locals(si: u8[48]), align 16
									add x0, sp, frame.si
									call [iat_GetSystemInfo] using x8
									ldr w0, [sp, frame.si + 32]
									cbnz w0, .cc_a64_ok
									mov w0, 1
								.cc_a64_ok:
								end
								ret

							elseif_arch x86_64
								align 16
								// thread_create(rcx=start_fn, rdx=arg_ptr, r8=tid_out_or_0) -> rax=HANDLE or 0
							thread_create: // advise:ignore prefix-stutter
								frame outargs 48 align 16
									mov qword [rsp + 32], 0         // dwCreationFlags = 0
									mov [rsp + 40], r8              // lpThreadId
									mov r9, rdx                     // lpParameter
									mov r8, rcx                     // lpStartAddress
									xor ecx, ecx                    // lpThreadAttributes
									xor edx, edx                    // dwStackSize
									call [iat_CreateThread] // advise:contract iat_CreateThread
								end
								ret

								align 16
								// thread_join(rcx=thread_h, edx=timeout_ms) -> eax=wait_result
							thread_join: // advise:ignore prefix-stutter
								frame outargs 32 align 16
									call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
								end
								ret

								align 16
								// thread_close(rcx=thread_h) -> rax=1/0
							thread_close: // advise:ignore prefix-stutter
								frame outargs 32 align 16
									call [iat_CloseHandle] // advise:contract iat_CloseHandle
									test eax, eax
									setnz al
									movzx eax, al
								end
								ret

								align 16
								// thread_id() -> eax=tid
							thread_id: // advise:ignore prefix-stutter
								frame outargs 32 align 16
									call [iat_GetCurrentThreadId] // advise:contract iat_GetCurrentThreadId
								end
								ret

								align 16
								// spawn_thread(rcx=Thread*, rdx=entry, r8=arg, r9=const ThreadStack*) -> rax=0 or -1
							spawn_thread:
								frame save rbx, outargs 48 align 16
									test rcx, rcx
									jz .st_err
									test rdx, rdx
									jz .st_err
									mov rbx, rcx
									mov qword [rbx + Thread.handle], 0
									mov qword [rbx + Thread.aux0], 0
									xor eax, eax
									test r9, r9
									jz .st_sz_ok
									mov rax, [r9 + ThreadStack.size]
								.st_sz_ok:
									mov qword [rsp + 32], 0         // dwCreationFlags
									lea r10, [rbx + Thread.aux0]
									mov [rsp + 40], r10             // lpThreadId
									mov r9, r8                      // lpParameter
									mov r8, rdx                     // lpStartAddress
									mov rdx, rax                    // dwStackSize
									xor ecx, ecx                    // lpThreadAttributes
									call [iat_CreateThread] // advise:contract iat_CreateThread
									test rax, rax
									jz .st_err
									mov [rbx + Thread.handle], rax
									xor eax, eax
									jmp .st_done
								.st_err:
									mov rax, -1
								.st_done:
								end
								ret

								align 16
								// join_thread(rcx=Thread*) -> rax=0 or -1
							join_thread:
								frame save rbx, r12, outargs 32 align 16
									test rcx, rcx
									jz .jt_err
									mov rbx, rcx
									mov rcx, [rbx + Thread.handle]
									test rcx, rcx
									jz .jt_err
									mov edx, w32.INFINITE
									call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
									mov r12d, eax
									mov rcx, [rbx + Thread.handle]
									mov qword [rbx + Thread.handle], 0
									call [iat_CloseHandle] // advise:contract iat_CloseHandle
									test r12d, r12d
									jnz .jt_err
									xor eax, eax
									jmp .jt_done
								.jt_err:
									mov rax, -1
								.jt_done:
								end
								ret

								align 16
								// cpu_count() -> eax=dwNumberOfProcessors (>= 1)
							cpu_count:
								frame locals(si: u8[48]), outargs 32 align 16
									lea rcx, [rsp + frame.si]
									call [iat_GetSystemInfo] // advise:contract iat_GetSystemInfo
									mov eax, dword [rsp + frame.si + 32]
									test eax, eax
									jnz .cc_ok
									mov eax, 1
								.cc_ok:
								end
								ret

							else
								assert 0
						end

						end

						dll_import wthr_k32, "KERNEL32.dll"
							CreateThread
							WaitForSingleObject
							CloseHandle
							GetCurrentThreadId
							GetSystemInfo
						end

						region iat, align=8
							emit wthr_k32_iat
						end

						region idt, align=4
							emit wthr_k32_idt
						end

						region rdata, align=8
							emit wthr_k32_rdata
						end
					end
