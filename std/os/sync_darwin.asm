// std/os/sync_darwin.asm — Layer 2: macOS XNU ulock Synchronization Primitives
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm), Layer 1 (std/atomic.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Mirrors std/os/sync_linux.asm symbol surface & structs:
//   Mutex, Once, Semaphore (8 bytes each)
//   futex_wait(uaddr, expected) / futex_wake(uaddr, count)
//   mutex_init / mutex_trylock / mutex_lock / mutex_unlock
//   sem_init / sem_post / sem_wait / once_init

module_version 1, 0, 0

import "../abi/darwin.asm" as dar
import "../atomic.asm" as atom

if_abi darwin

	// ---- Synchronization Primitives (identical 8B layout to std/os/sync_linux.asm) ----
	struct Mutex, layout=c
		state: u32                          // +0  0=unlocked, 1=locked, 2=contended
		_pad:  u32                          // +4
	end
	assert Mutex.state == 0
	assert Mutex.SIZE == 8

	struct Once, layout=c
		state: u32                          // +0  0=uninit, 1=running, 2=done
		_pad:  u32                          // +4
	end
	assert Once.state == 0
	assert Once.SIZE == 8

	struct Semaphore, layout=c
		count: u32                          // +0
		_pad:  u32                          // +4
	end
	assert Semaphore.count == 0
	assert Semaphore.SIZE == 8

	// ---- Contracts ----
	contract futex_wait
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract futex_wake
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract mutex_init
		inputs    abi.arg0
		outputs   none
		clobbers  none
		stack_max 0
		stack_net 0
	end

	contract mutex_trylock
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, abi.lr, flags
		stack_max 32
		stack_net 0
	end

	contract mutex_lock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract mutex_unlock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	contract sem_init
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  none
		stack_max 0
		stack_net 0
	end

	contract sem_post
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	contract sem_wait
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract once_init
		inputs    abi.arg0
		outputs   none
		clobbers  none
		stack_max 0
		stack_net 0
	end

	region text, align=16

	if_arch aarch64

		// futex_wait(x0=uaddr, w1=expected) -> x0=0 or -errno
		align 4
		futex_wait:
			mov w2, w1                          // value = expected (zero-extended to u64)
			mov x1, x0                          // addr = uaddr
			movz x0, dar.UL_COMPARE_AND_WAIT
			movk x0, dar.ULF_NO_ERRNO >> 16, lsl 16
			mov x3, 0                           // timeout_us = 0 (infinite)
			mov x16, dar.SYS_ULOCK_WAIT
			svc 0x80
			b.cs .fw_err
			ret
		.fw_err:
			neg x0, x0
			ret

			// futex_wake(x0=uaddr, w1=count) -> x0=0 or -errno (count > 1 uses ULF_WAKE_ALL)
			align 4
		futex_wake:
			mov x2, 0                           // wake_value = 0
			cmp w1, 1
			movz x1, dar.UL_COMPARE_AND_WAIT
			movz x16, dar.UL_COMPARE_AND_WAIT | dar.ULF_WAKE_ALL
			csel x1, x16, x1, hi
			movk x1, dar.ULF_NO_ERRNO >> 16, lsl 16
			// swap x0 (uaddr) and x1 (op)
			eor x0, x0, x1
			eor x1, x0, x1
			eor x0, x0, x1
			mov x16, dar.SYS_ULOCK_WAKE
			svc 0x80
			b.cs .fk_err
			ret
		.fk_err:
			neg x0, x0
			ret

			align 4
		mutex_init:
			str xzr, [x0]
			ret

			align 4
		once_init:
			str xzr, [x0]
			ret

			// mutex_trylock(x0=Mutex*) -> x0=1 if acquired else 0
			align 4
		mutex_trylock:
			frame save x29, x30, align 16
				mov w1, 0
				mov w2, 1
				bl atom.compare_exchange_u32
				mov x0, x1                      // compare_exchange_u32 returns (old=x0, ok=x1)
			end
			ret

			// mutex_lock(x0=Mutex*)
			align 4
		mutex_lock:
			frame save x19, x20, x29, x30, align 16
				mov x19, x0
				// Fast path: CAS 0 -> 1
				mov w1, 0
				mov w2, 1
				bl atom.compare_exchange_u32
				cbnz x1, .ml_done
			.ml_slow:
				// Mark contended (2) if currently 1, then sleep on 2
				mov x0, x19
				mov w1, 2
				bl atom.exchange_u32
				cbz w0, .ml_done                // we transitioned 0 -> 2, acquired!
				mov x0, x19
				mov w1, 2
				bl futex_wait
				b .ml_slow
			.ml_done:
			end
			ret

			// mutex_unlock(x0=Mutex*)
			align 4
		mutex_unlock:
			frame save x19, x29, x30, align 16
				mov x19, x0
				mov w1, 0
				bl atom.exchange_u32
				cmp w0, 1
				b.eq .mu_done                   // uncontended fast path!
				mov x0, x19
				mov w1, 1
				bl futex_wake
			.mu_done:
			end
			ret

			// sem_init(x0=Semaphore*, w1=initial_count)
			align 4
		sem_init:
			str w1, [x0, Semaphore.count]
			str wzr, [x0, Semaphore._pad]
			ret

			// sem_post(x0=Semaphore*)
			align 4
		sem_post:
			frame save x19, x29, x30, align 16
				mov x19, x0
				mov w1, 1
				bl atom.fetch_add_u32
				mov x0, x19
				mov w1, 1
				bl futex_wake
			end
			ret

			// sem_wait(x0=Semaphore*)
			align 4
		sem_wait:
			frame save x19, x29, x30, align 16
				mov x19, x0
			.sw_lp:
				mov x0, x19
				bl atom.load_acquire_u32
				cbz w0, .sw_sleep
				mov w1, w0                      // expected = cur
				sub w2, w0, 1                   // desired = cur - 1
				mov x0, x19
				bl atom.compare_exchange_u32
				cbnz x1, .sw_done
				b .sw_lp
			.sw_sleep:
				mov x0, x19
				mov w1, 0
				bl futex_wait
				b .sw_lp
			.sw_done:
			end
			ret

		elseif_arch x86_64

			// futex_wait(rdi=uaddr, esi=expected) -> rax=0 or -errno
			align 16
		futex_wait:
			mov edx, esi                        // value = expected (zero-extended to u64)
			mov rsi, rdi                        // addr = uaddr
			mov edi, dar.UL_COMPARE_AND_WAIT | dar.ULF_NO_ERRNO
			xor r10d, r10d                      // timeout_us = 0 (infinite)
			mov eax, 0x2000000 | dar.SYS_ULOCK_WAIT
			syscall
			jc .fw_err
			ret
		.fw_err:
			neg rax
			ret

			// futex_wake(rdi=uaddr, esi=count) -> rax=0 or -errno (count > 1 uses ULF_WAKE_ALL)
			align 16
		futex_wake:
			xor edx, edx                        // wake_value = 0
			mov eax, dar.UL_COMPARE_AND_WAIT | dar.ULF_NO_ERRNO
			mov ecx, dar.UL_COMPARE_AND_WAIT | dar.ULF_WAKE_ALL | dar.ULF_NO_ERRNO
			cmp esi, 1
			cmova eax, ecx
			mov rsi, rdi                        // addr = uaddr
			mov edi, eax                        // operation
			mov eax, 0x2000000 | dar.SYS_ULOCK_WAKE
			syscall
			jc .fk_err
			ret
		.fk_err:
			neg rax
			ret

			align 16
		mutex_init:
			mov qword [rdi], 0
			ret

			align 16
		once_init:
			mov qword [rdi], 0
			ret

			// mutex_trylock(rdi=Mutex*) -> rax=1 if acquired else 0
			align 16
		mutex_trylock:
			frame align 16
				xor esi, esi
				mov edx, 1
				call atom.compare_exchange_u32
				mov rax, rdx                    // compare_exchange_u32 returns (old=rax, ok=rdx)
			end
			ret

			// mutex_lock(rdi=Mutex*)
			align 16
		mutex_lock:
			frame save rbx, align 16
				mov rbx, rdi
				xor esi, esi
				mov edx, 1
				call atom.compare_exchange_u32
				test rdx, rdx
				jnz .ml_done
			.ml_slow:
				mov rdi, rbx
				mov esi, 2
				call atom.exchange_u32
				test eax, eax
				jz .ml_done
				mov rdi, rbx
				mov esi, 2
				call futex_wait
				jmp .ml_slow
			.ml_done:
			end
			ret

			// mutex_unlock(rdi=Mutex*)
			align 16
		mutex_unlock:
			frame save rbx, align 16
				mov rbx, rdi
				xor esi, esi
				call atom.exchange_u32
				cmp eax, 1
				je .mu_done
				mov rdi, rbx
				mov esi, 1
				call futex_wake
			.mu_done:
			end
			ret

			// sem_init(rdi=Semaphore*, esi=initial_count)
			align 16
		sem_init:
			mov [rdi + Semaphore.count], esi
			mov dword [rdi + Semaphore._pad], 0
			ret

			// sem_post(rdi=Semaphore*)
			align 16
		sem_post:
			frame save rbx, align 16
				mov rbx, rdi
				mov esi, 1
				call atom.fetch_add_u32
				mov rdi, rbx
				mov esi, 1
				call futex_wake
			end
			ret

			// sem_wait(rdi=Semaphore*)
			align 16
		sem_wait:
			frame save rbx, align 16
				mov rbx, rdi
			.sw_lp:
				mov rdi, rbx
				call atom.load_acquire_u32
				test eax, eax
				jz .sw_sleep
				mov esi, eax                    // expected = cur
				lea edx, [rax - 1]              // desired = cur - 1
				mov rdi, rbx
				call atom.compare_exchange_u32
				test rdx, rdx
				jnz .sw_done
				jmp .sw_lp
			.sw_sleep:
				mov rdi, rbx
				xor esi, esi
				call futex_wait
				jmp .sw_lp
			.sw_done:
			end
			ret

		else
			assert 0
	end

	end

end
