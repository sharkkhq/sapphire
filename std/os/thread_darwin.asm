// std/os/thread_darwin.asm — Layer 2: macOS OS Threads, Condvar & Reusable Barrier
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm), Layer 1 (std/atomic.asm), Layer 2 (std/os/sync_darwin.asm).
// Zero C, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Thread spawning binds `libSystem.B.dylib` (`_pthread_create`, `_pthread_join`) through a caller-supplied
// 16-byte `DarwinThreadProcs` table (typically populated via LC_DYLD_CHAINED_FIXUPS GOT), while Condvar and
// Barrier run directly on XNU's raw `SYS_ULOCK_WAIT` / `SYS_ULOCK_WAKE` via `std/os/sync_darwin.asm`.

module_version 1, 0, 0

import "../atomic.asm" as atom
import "sync_darwin.asm" as sync

if_abi darwin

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
			contract spawn
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 32
				stack_net 0
			end

			contract join
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 32
				stack_net 0
			end

			contract cond_init
				inputs    abi.arg0
				outputs   none
				clobbers  none
				stack_max 0
				stack_net 0
			end

			contract cond_signal
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
				stack_max 48
				stack_net 0
			end

			contract cond_broadcast
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
				stack_max 48
				stack_net 0
			end

			contract cond_wait
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
				stack_max 112
				stack_net 0
			end

			contract barrier_init
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  none
				stack_max 0
				stack_net 0
			end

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

					align 4
				cond_init:
					str xzr, [x0]
					ret

					// cond_signal(x0=Condvar*)
					align 4
				cond_signal:
					frame save x19, x29, x30, align 16
						mov x19, x0
						mov w1, 1
						bl atom.fetch_add_u32
						mov x0, x19
						mov w1, 1
						bl sync.futex_wake
					end
					ret

					// cond_broadcast(x0=Condvar*)
					align 4
				cond_broadcast:
					frame save x19, x29, x30, align 16
						mov x19, x0
						mov w1, 1
						bl atom.fetch_add_u32
						mov x0, x19
						mov w1, 2                       // > 1 triggers ULF_WAKE_ALL
						bl sync.futex_wake
					end
					ret

					// cond_wait(x0=Condvar*, x1=sync.Mutex*)
					align 4
				cond_wait:
					frame save x19..x21, x29, x30, align 16
						mov x19, x0                     // cond
						mov x20, x1                     // mutex
						bl atom.load_acquire_u32
						mov w21, w0                     // saved seq before unlock
						mov x0, x20
						bl sync.mutex_unlock
						mov x0, x19
						mov w1, w21
						bl sync.futex_wait
						mov x0, x20
						bl sync.mutex_lock
					end
					ret

					// barrier_init(x0=Barrier*, w1=target_count)
					align 4
				barrier_init:
					str w1, [x0, Barrier.target]
					str wzr, [x0, Barrier.arrived]
					str wzr, [x0, Barrier.epoch]
					str wzr, [x0, Barrier._pad]
					ret

					// barrier_wait(x0=Barrier*) -> x0=1 for serial/last thread, 0 for others
					align 4
				barrier_wait:
					frame save x19..x21, x29, x30, align 16
						mov x19, x0
						add x0, x19, Barrier.epoch
						bl atom.load_acquire_u32
						mov w20, w0                     // observed epoch

						// arrived_before = atomic_fetch_add(&b.arrived, 1)
						add x0, x19, Barrier.arrived
						mov w1, 1
						bl atom.fetch_add_u32
						add w21, w0, 1                  // arrival rank (1..target)
						ldr w9, [x19, Barrier.target]
						cmp w21, w9
						b.ne .bw_spin

						// Last thread to arrive: reset arrived=0, bump epoch, wake all waiters!
						add x0, x19, Barrier.arrived
						mov w1, 0
						bl atom.store_release_u32
						add x0, x19, Barrier.epoch
						mov w1, 1
						bl atom.fetch_add_u32
						add x0, x19, Barrier.epoch
						mov w1, 2                       // ULF_WAKE_ALL
						bl sync.futex_wake
						mov x0, 1
						b .bw_done

					.bw_spin:
						add x0, x19, Barrier.epoch
						bl atom.load_acquire_u32
						cmp w0, w20
						b.ne .bw_follower
						add x0, x19, Barrier.epoch
						mov w1, w20
						bl sync.futex_wait
						b .bw_spin

					.bw_follower:
						mov x0, 0
					.bw_done:
					end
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

					align 16
				cond_init:
					mov qword [rdi], 0
					ret

					// cond_signal(rdi=Condvar*)
					align 16
				cond_signal:
					frame save rbx, align 16
						mov rbx, rdi
						mov esi, 1
						call atom.fetch_add_u32
						mov rdi, rbx
						mov esi, 1
						call sync.futex_wake
					end
					ret

					// cond_broadcast(rdi=Condvar*)
					align 16
				cond_broadcast:
					frame save rbx, align 16
						mov rbx, rdi
						mov esi, 1
						call atom.fetch_add_u32
						mov rdi, rbx
						mov esi, 2                      // > 1 triggers ULF_WAKE_ALL
						call sync.futex_wake
					end
					ret

					// cond_wait(rdi=Condvar*, rsi=sync.Mutex*)
					align 16
				cond_wait:
					frame save rbx, r12, r13, align 16
						mov rbx, rdi                    // cond
						mov r12, rsi                    // mutex
						call atom.load_acquire_u32
						mov r13d, eax                   // saved seq before unlock
						mov rdi, r12
						call sync.mutex_unlock
						mov rdi, rbx
						mov esi, r13d
						call sync.futex_wait
						mov rdi, r12
						call sync.mutex_lock
					end
					ret

					// barrier_init(rdi=Barrier*, esi=target_count)
					align 16
				barrier_init:
					mov [rdi + Barrier.target], esi
					mov dword [rdi + Barrier.arrived], 0
					mov dword [rdi + Barrier.epoch], 0
					mov dword [rdi + Barrier._pad], 0
					ret

					// barrier_wait(rdi=Barrier*) -> rax=1 for serial/last thread, 0 for others
					align 16
				barrier_wait:
					frame save rbx, r12, align 16
						mov rbx, rdi
						lea rdi, [rbx + Barrier.epoch]
						call atom.load_acquire_u32
						mov r12d, eax                   // observed epoch

						lea rdi, [rbx + Barrier.arrived]
						mov esi, 1
						call atom.fetch_add_u32
						add eax, 1                      // arrival rank (1..target)
						cmp eax, [rbx + Barrier.target]
						jne .bw_spin

						lea rdi, [rbx + Barrier.arrived]
						xor esi, esi
						call atom.store_release_u32
						lea rdi, [rbx + Barrier.epoch]
						mov esi, 1
						call atom.fetch_add_u32
						lea rdi, [rbx + Barrier.epoch]
						mov esi, 2                      // ULF_WAKE_ALL
						call sync.futex_wake
						mov eax, 1
						jmp .bw_done

					.bw_spin:
						lea rdi, [rbx + Barrier.epoch]
						call atom.load_acquire_u32
						cmp eax, r12d
						jne .bw_follower
						lea rdi, [rbx + Barrier.epoch]
						mov esi, r12d
						call sync.futex_wait
						jmp .bw_spin

					.bw_follower:
						xor eax, eax
					.bw_done:
					end
					ret

				else
					assert 0
			end

			end

		end
