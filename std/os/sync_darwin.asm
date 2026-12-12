// std/os/sync_darwin.asm — Layer 2: macOS XNU ulock Synchronization Primitives
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm), Layer 1 (std/atomic.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified & pin-safe.
//
// Mirrors std/os/sync_linux.asm symbol surface & structs:
//   Mutex, Once, Semaphore, Condvar (8 bytes each), RwLock (16 bytes)
//   futex_{wait,wake,wake_one,wake_all}
//   mutex_{init,trylock,lock,unlock}
//   cond_{init,wait,wait_timeout_ns,signal,broadcast}
//   rwlock_{init,try_rlock,rlock,runlock,try_wlock,wlock,wunlock}
//   sem_{init,trywait,wait,post,close}
//   once_{init,begin,finish}

module_version 1, 0, 0

import "../abi/darwin.asm" as dar
import "../atomic.asm" as atom

if_abi darwin

	// ---- Constants ----
	ETIMEDOUT = 60

	// RwLock packed 64-bit state bitmasks (identical to std/os/sync_linux.asm)
	RW_WLOCKED      = 0x8000000000000000
	RW_RWAITING     = 0x4000000000000000
	RW_WWAIT_ONE    = 0x0000000100000000
	RW_WWAIT_MSK    = 0x3fffffff00000000
	RW_READERS_MSK  = 0x00000000ffffffff
	RW_READ_BLOCK   = 0xbfffffff00000000    // WLOCKED | WWAIT_MSK (writer-preferring)
	RW_WRITE_BLOCK  = 0x80000000ffffffff    // WLOCKED | READERS_MSK
	RW_CLR_WLOCK    = 0x7fffffffffffffff    // ~RW_WLOCKED
	RW_CLR_WLOCK_RW = 0x3fffffffffffffff    // ~(RW_WLOCKED | RW_RWAITING)

	// ---- Synchronization Primitives (identical layout to std/os/sync_linux.asm) ----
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

	struct Condvar, layout=c
		seq:  u32                           // +0 monotonic signal generation (ulock word)
		_pad: u32                           // +4
	end
	assert Condvar.SIZE == 8
	assert Condvar.seq == 0

	struct RwLock, layout=c
		state: u64                          // +0 bit63=WLOCKED, bit62=RWAITING, bits32..61=WWAITERS, bits0..31=READERS
		w_seq: u32                          // +8 ulock word for waiting writers
		r_seq: u32                          // +12 ulock word for waiting readers
	end
	assert RwLock.SIZE == 16
	assert RwLock.ALIGN == 8
	assert RwLock.state == 0
	assert RwLock.w_seq == 8
	assert RwLock.r_seq == 12

	// ---- Contracts ----

	contract _ulock_wait_us
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function futex_wait(uaddr: *u32, expected: u32): i32
	contract futex_wait
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function futex_wake(uaddr: *u32, count: u32): i32
	contract futex_wake
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function futex_wake_one(uaddr: *u32): i32
	contract futex_wake_one
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function futex_wake_all(uaddr: *u32): i32
	contract futex_wake_all
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mutex_init(m: *Mutex)
	contract mutex_init
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0
		stack_max 0
		stack_net 0
	end

	// hydro: function mutex_trylock(m: *Mutex): bool
	contract mutex_trylock
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, abi.lr, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function mutex_lock(m: *Mutex)
	contract mutex_lock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function mutex_unlock(m: *Mutex)
	contract mutex_unlock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function once_init(o: *Once)
	contract once_init
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0
		stack_max 0
		stack_net 0
	end

	// hydro: function once_begin(o: *Once): bool
	contract once_begin
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function once_finish(o: *Once)
	contract once_finish
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function sem_init(s: *Semaphore, initial: u32)
	contract sem_init
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.t0
		stack_max 0
		stack_net 0
	end

	// hydro: function sem_trywait(s: *Semaphore): bool
	contract sem_trywait
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, abi.lr, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function sem_post(s: *Semaphore)
	contract sem_post
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function sem_wait(s: *Semaphore)
	contract sem_wait
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function sem_close(s: *Semaphore)
	contract sem_close
		inputs    abi.arg0
		outputs   none
		clobbers  none
		stack_max 0
		stack_net 0
	end

	// hydro: function cond_init(cv: *Condvar)
	contract cond_init
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function cond_wait(cv: *Condvar, m: *Mutex)
	contract cond_wait
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function cond_wait_timeout_ns(cv: *Condvar, m: *Mutex, timeout_ns: u64): i64
	contract cond_wait_timeout_ns
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function cond_signal(cv: *Condvar)
	contract cond_signal
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function cond_broadcast(cv: *Condvar)
	contract cond_broadcast
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function rwlock_init(rw: *RwLock)
	contract rwlock_init
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function rwlock_try_rlock(rw: *RwLock): bool
	contract rwlock_try_rlock
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, abi.lr, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function rwlock_rlock(rw: *RwLock)
	contract rwlock_rlock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function rwlock_runlock(rw: *RwLock)
	contract rwlock_runlock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function rwlock_try_wlock(rw: *RwLock): bool
	contract rwlock_try_wlock
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, abi.lr, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function rwlock_wlock(rw: *RwLock)
	contract rwlock_wlock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function rwlock_wunlock(rw: *RwLock)
	contract rwlock_wunlock
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	region text, align=16

	// ---- Raw XNU ulock Syscall Wrappers ----

	if_arch aarch64

		// _ulock_wait_us(x0=uaddr, w1=expected, w2=timeout_us) -> x0=0 or -errno
		align 4
		_ulock_wait_us:
			mov w3, w2                          // timeout_us (0 = infinite)
			mov w2, w1                          // value = expected (zero-extended to u64)
			mov x1, x0                          // addr = uaddr
			movz x0, dar.UL_COMPARE_AND_WAIT
			movk x0, dar.ULF_NO_ERRNO >> 16, lsl 16
			mov x16, dar.SYS_ULOCK_WAIT
			svc 0x80
			b.cs .uw_err
			ret
		.uw_err:
			neg x0, x0
			ret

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

			// futex_wake_one(x0=uaddr) -> x0=0 or -errno
			align 4
		futex_wake_one:
			mov x1, x0
			mov x2, 0
			movz x0, dar.UL_COMPARE_AND_WAIT
			movk x0, dar.ULF_NO_ERRNO >> 16, lsl 16
			mov x16, dar.SYS_ULOCK_WAKE
			svc 0x80
			b.cs .fko_err
			ret
		.fko_err:
			neg x0, x0
			ret

			// futex_wake_all(x0=uaddr) -> x0=0 or -errno
			align 4
		futex_wake_all:
			mov x1, x0
			mov x2, 0
			movz x0, dar.UL_COMPARE_AND_WAIT | dar.ULF_WAKE_ALL
			movk x0, dar.ULF_NO_ERRNO >> 16, lsl 16
			mov x16, dar.SYS_ULOCK_WAKE
			svc 0x80
			b.cs .fka_err
			ret
		.fka_err:
			neg x0, x0
			ret

		elseif_arch x86_64

			// _ulock_wait_us(rdi=uaddr, esi=expected, edx=timeout_us) -> rax=0 or -errno
			align 16
		_ulock_wait_us:
			mov r10d, edx                       // timeout_us
			mov edx, esi                        // value = expected (zero-extended to u64)
			mov rsi, rdi                        // addr = uaddr
			mov edi, dar.UL_COMPARE_AND_WAIT | dar.ULF_NO_ERRNO
			mov eax, 0x2000000 | dar.SYS_ULOCK_WAIT
			syscall
			jc .uw_err
			ret
		.uw_err:
			neg rax
			ret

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

			// futex_wake_one(rdi=uaddr) -> rax=0 or -errno
			align 16
		futex_wake_one:
			mov rsi, rdi
			xor edx, edx
			mov edi, dar.UL_COMPARE_AND_WAIT | dar.ULF_NO_ERRNO
			mov eax, 0x2000000 | dar.SYS_ULOCK_WAKE
			syscall
			jc .fko_err
			ret
		.fko_err:
			neg rax
			ret

			// futex_wake_all(rdi=uaddr) -> rax=0 or -errno
			align 16
		futex_wake_all:
			mov rsi, rdi
			xor edx, edx
			mov edi, dar.UL_COMPARE_AND_WAIT | dar.ULF_WAKE_ALL | dar.ULF_NO_ERRNO
			mov eax, 0x2000000 | dar.SYS_ULOCK_WAKE
			syscall
			jc .fka_err
			ret
		.fka_err:
			neg rax
			ret

		else
			assert 0
	end

	// ---- Portable Synchronization Primitives (darwin_a64 & darwin_x64) ----

	// mutex_init(arg0=m)
	mutex_init:
		do
			let m @ abi.arg0, t0 @ abi.t0
			t0 = 0
			mem64[m] = t0
			ret
		end

	// mutex_trylock(arg0=m) -> ret0=1 if acquired, 0 otherwise
	mutex_trylock:
		do
			let a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			frame save abi.lr, align 16
				a1 = 0
				a2 = 1
				invoke atom.compare_exchange_u32
				res = ok
			end
			ret
		end

	// mutex_lock(arg0=m)
	mutex_lock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let m @ abi.s0
			frame save abi.lr, abi.s0, align 16
				m = a0
				a1 = 0
				a2 = 1
				invoke atom.compare_exchange_u32
				if ok:32 == 0 then
					repeat
						a0 = m
						a1 = 2
						invoke atom.exchange_u32
						if res:32 == 0 then
							break
						end
						a0 = m
						a1 = 2
						invoke futex_wait
					until m == 0
				end
			end
			ret
		end

	// mutex_unlock(arg0=m)
	mutex_unlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let res @ abi.ret0
			let m @ abi.s0
			frame save abi.lr, abi.s0, align 16
				m = a0
				a1 = 0
				invoke atom.exchange_u32
				if res:32 == 2 then
					a0 = m
					invoke futex_wake_one
				end
			end
			ret
		end

	// once_init(arg0=o)
	once_init:
		do
			let o @ abi.arg0, t0 @ abi.t0
			t0 = 0
			mem64[o] = t0
			ret
		end

	// once_begin(arg0=o) -> ret0=1 for the single winner, 0 for losers after init completes
	once_begin:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let o @ abi.s0
			frame save abi.lr, abi.s0, align 16
				o = a0
				repeat
					a0 = o
					invoke atom.load_acquire_u32
					if res:32 == 2 then
						res = 0
						break
					end
					if res:32 == 0 then
						a0 = o
						a1 = 0
						a2 = 1
						invoke atom.compare_exchange_u32
						if ok:32 == 1 then
							res = 1
							break
						end
					else
						a0 = o
						a1 = 1
						invoke futex_wait
					end
				until o == 0
			end
			ret
		end

	// once_finish(arg0=o)
	once_finish:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let o @ abi.s0
			frame save abi.lr, abi.s0, align 16
				o = a0
				a1 = 2
				invoke atom.store_release_u32
				a0 = o
				invoke futex_wake_all
			end
			ret
		end

	// sem_init(arg0=s, arg1=initial)
	sem_init:
		do
			let s @ abi.arg0, initial @ abi.arg1, t0 @ abi.t0
			t0 = 0
			mem32[s + Semaphore.count] = initial:32
			mem32[s + Semaphore._pad] = t0:32
			ret
		end

	// sem_trywait(arg0=s) -> ret0=1 if decremented, 0 if count was 0
	sem_trywait:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let s @ abi.s0, cur @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				s = a0
				invoke atom.load_acquire_u32
				cur = res
				while cur:32 ~= 0 do
					a0 = s
					a1 = cur
					a2 = cur
					a2:32 -= 1
					invoke atom.compare_exchange_u32
					if ok:32 == 1 then
						res = 1
						break
					end
					cur = res
				end
				if cur:32 == 0 then
					res = 0
				end
			end
			ret
		end

	// sem_post(arg0=s)
	sem_post:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let s @ abi.s0
			frame save abi.lr, abi.s0, align 16
				s = a0
				a1 = 1
				invoke atom.fetch_add_u32
				a0 = s
				invoke futex_wake_one
			end
			ret
		end

	// sem_wait(arg0=s)
	sem_wait:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let res @ abi.ret0
			let s @ abi.s0
			frame save abi.lr, abi.s0, align 16
				s = a0
				repeat
					a0 = s
					invoke sem_trywait
					if res:32 == 1 then
						break
					end
					a0 = s
					a1 = 0
					invoke futex_wait
				until s == 0
			end
			ret
		end

	// sem_close(arg0=s) — no-op on Darwin (caller-owned ulock word)
	sem_close:
		do
			ret
		end

	// ---- Condvar ----

	// cond_init(arg0=cv)
	cond_init:
		do
			let cv @ abi.arg0, t0 @ abi.t0
			if cv ~= 0 then
				t0 = 0
				mem64[cv] = t0
			end
			ret
		end

	// cond_wait(arg0=cv, arg1=mutex)
	cond_wait:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let res @ abi.ret0
			let cv_s @ abi.s0, m_s @ abi.s1, seq_s @ abi.s2

			if a0 == 0 then
				ret
			end
			if a1 == 0 then
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				cv_s = a0
				m_s = a1
				a0 = cv_s
				invoke atom.load_acquire_u32
				seq_s = res

				a0 = m_s
				invoke mutex_unlock

				a0 = cv_s
				a1 = seq_s
				invoke futex_wait

				a0 = m_s
				invoke mutex_lock
			end
			ret
		end

	// cond_wait_timeout_ns(arg0=cv, arg1=mutex, arg2=timeout_ns) -> ret0=1 if woken, 0 if timed out
	cond_wait_timeout_ns:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0
			let t0 @ abi.t0
			let cv_s @ abi.s0, m_s @ abi.s1, ns_s @ abi.s2, seq_s @ abi.s3

			if a0 == 0 then
				res = 0
				ret
			end
			if a1 == 0 then
				res = 0
				ret
			end
			if a2 == 0 then
				res = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				cv_s = a0
				m_s = a1
				ns_s = a2

				a0 = cv_s
				invoke atom.load_acquire_u32
				seq_s = res

				a0 = m_s
				invoke mutex_unlock

				// Convert timeout_ns (> 0) to timeout_us in [1, 0xffffffff]
				if_arch x86
					mov rax, @ns_s
					add rax, 999
					jnc .cw_no_ovf
					mov rax, -1
					.cw_no_ovf:
					xor edx, edx
					mov ecx, 1000
					div rcx
					mov ecx, 0xffffffff
					cmp rax, rcx
					cmova rax, rcx
					mov edx, eax
				elseif_arch aarch64
					movi x9, 1000
					adds x10, @ns_s, 999
					csinv x10, x10, xzr, cc
					udiv x10, x10, x9
					movi x11, 0xffffffff
					cmp x10, x11
					csel x2, x11, x10, hi
				end

				a0 = cv_s
				a1 = seq_s
				invoke _ulock_wait_us

				movi @t0, -ETIMEDOUT
				if res == t0 then
					seq_s = 0
				else
					seq_s = 1
				end

				a0 = m_s
				invoke mutex_lock
				res = seq_s
			end
			ret
		end

	// cond_signal(arg0=cv)
	cond_signal:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cv_s @ abi.s0

			if a0 == 0 then
				ret
			end

			frame save abi.lr, abi.s0, align 16
				cv_s = a0
				a1 = 1
				invoke atom.fetch_add_u32
				a0 = cv_s
				invoke futex_wake_one
			end
			ret
		end

	// cond_broadcast(arg0=cv)
	cond_broadcast:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cv_s @ abi.s0

			if a0 == 0 then
				ret
			end

			frame save abi.lr, abi.s0, align 16
				cv_s = a0
				a1 = 1
				invoke atom.fetch_add_u32
				a0 = cv_s
				invoke futex_wake_all
			end
			ret
		end

	// ---- RwLock (Writer-Preferring, Separate Reader/Writer ulocks) ----

	// rwlock_init(arg0=rw)
	rwlock_init:
		do
			let rw @ abi.arg0, t0 @ abi.t0
			if rw ~= 0 then
				t0 = 0
				mem64[rw + 0] = t0
				mem64[rw + 8] = t0
			end
			ret
		end

	// rwlock_try_rlock(arg0=rw) -> ret0=1 if acquired, 0 otherwise
	rwlock_try_rlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let t0 @ abi.t0, t1 @ abi.t1
			let rw_s @ abi.s0

			if a0 == 0 then
				res = 0
				ret
			end

			frame save abi.lr, abi.s0, align 16
				rw_s = a0
				res = 0
				while rw_s ~= 0 do
					a0 = rw_s
					invoke atom.load_acquire_u64

					movi @t0, RW_READ_BLOCK
					t1 = res
					t1 &= t0
					if t1 ~= 0 then
						res = 0
						break
					end

					movi @t0, RW_READERS_MSK
					t1 = res
					t1 &= t0
					if t1 == t0 then
						res = 0
						break
					end

					a1 = res
					a2 = res
					a2 += 1
					a0 = rw_s
					invoke atom.compare_exchange_u64
					if ok:32 ~= 0 then
						res = 1
						break
					end
				end
			end
			ret
		end

	// rwlock_rlock(arg0=rw)
	rwlock_rlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let t0 @ abi.t0, t1 @ abi.t1
			let rw_s @ abi.s0, rseq_s @ abi.s1

			if a0 == 0 then
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, align 16
				rw_s = a0
				while rw_s ~= 0 do
					a0 = rw_s
					a0 += RwLock.r_seq
					invoke atom.load_acquire_u32
					rseq_s = res

					a0 = rw_s
					invoke atom.load_acquire_u64

					movi @t0, RW_READ_BLOCK
					t1 = res
					t1 &= t0
					if t1 == 0 then
						movi @t0, RW_READERS_MSK
						t1 = res
						t1 &= t0
						if t1 ~= t0 then
							a1 = res
							a2 = res
							a2 += 1
							a0 = rw_s
							invoke atom.compare_exchange_u64
							if ok:32 ~= 0 then
								break
							end
						end
					else
						movi @t0, RW_RWAITING
						t1 = res
						t1 &= t0
						if t1 == 0 then
							a1 = res
							a2 = res
							a2 |= t0
							a0 = rw_s
							invoke atom.compare_exchange_u64
							if ok:32 ~= 0 then
								a0 = rw_s
								a0 += RwLock.r_seq
								a1 = rseq_s
								invoke futex_wait
							end
						else
							a0 = rw_s
							a0 += RwLock.r_seq
							a1 = rseq_s
							invoke futex_wait
						end
					end
				end
			end
			ret
		end

	// rwlock_runlock(arg0=rw)
	rwlock_runlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let rw_s @ abi.s0

			if a0 == 0 then
				ret
			end

			frame save abi.lr, abi.s0, align 16
				rw_s = a0
				a1 = 1
				invoke atom.fetch_sub_u64

				movi @t0, RW_READERS_MSK
				t1 = res
				t1 &= t0
				if t1 == 1 then
					movi @t0, RW_WWAIT_MSK
					t1 = res
					t1 &= t0
					if t1 ~= 0 then
						a0 = rw_s
						a0 += RwLock.w_seq
						a1 = 1
						invoke atom.fetch_add_u32

						a0 = rw_s
						a0 += RwLock.w_seq
						invoke futex_wake_one
					end
				end
			end
			ret
		end

	// rwlock_try_wlock(arg0=rw) -> ret0=1 if acquired, 0 otherwise
	rwlock_try_wlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let t0 @ abi.t0, t1 @ abi.t1
			let rw_s @ abi.s0

			if a0 == 0 then
				res = 0
				ret
			end

			frame save abi.lr, abi.s0, align 16
				rw_s = a0
				res = 0
				while rw_s ~= 0 do
					a0 = rw_s
					invoke atom.load_acquire_u64

					movi @t0, RW_WRITE_BLOCK
					t1 = res
					t1 &= t0
					if t1 ~= 0 then
						res = 0
						break
					end

					movi @t0, RW_WLOCKED
					a1 = res
					a2 = res
					a2 |= t0
					a0 = rw_s
					invoke atom.compare_exchange_u64
					if ok:32 ~= 0 then
						res = 1
						break
					end
				end
			end
			ret
		end

	// rwlock_wlock(arg0=rw)
	rwlock_wlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let t0 @ abi.t0, t1 @ abi.t1
			let rw_s @ abi.s0, wseq_s @ abi.s1

			if a0 == 0 then
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, align 16
				rw_s = a0
				a1 = 0
				movi @a2, RW_WLOCKED
				invoke atom.compare_exchange_u64
				if ok:32 == 0 then
					a0 = rw_s
					movi @a1, RW_WWAIT_ONE
					invoke atom.fetch_add_u64

					while rw_s ~= 0 do
						a0 = rw_s
						a0 += RwLock.w_seq
						invoke atom.load_acquire_u32
						wseq_s = res

						a0 = rw_s
						invoke atom.load_acquire_u64

						movi @t0, RW_WRITE_BLOCK
						t1 = res
						t1 &= t0
						if t1 == 0 then
							a1 = res
							movi @t0, RW_WWAIT_ONE
							a2 = res
							a2 -= t0
							movi @t0, RW_WLOCKED
							a2 |= t0
							a0 = rw_s
							invoke atom.compare_exchange_u64
							if ok:32 ~= 0 then
								break
							end
						else
							a0 = rw_s
							a0 += RwLock.w_seq
							a1 = wseq_s
							invoke futex_wait
						end
					end
				end
			end
			ret
		end

	// rwlock_wunlock(arg0=rw)
	rwlock_wunlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, ok @ abi.ret1
			let t0 @ abi.t0, t1 @ abi.t1
			let rw_s @ abi.s0, old_s @ abi.s1

			if a0 == 0 then
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, align 16
				rw_s = a0
				while rw_s ~= 0 do
					a0 = rw_s
					invoke atom.load_acquire_u64
					old_s = res

					movi @t0, RW_WWAIT_MSK
					t1 = old_s
					t1 &= t0
					if t1 ~= 0 then
						a0 = rw_s
						a1 = old_s
						movi @t0, RW_CLR_WLOCK
						a2 = old_s
						a2 &= t0
						invoke atom.compare_exchange_u64
						if ok:32 ~= 0 then
							a0 = rw_s
							a0 += RwLock.w_seq
							a1 = 1
							invoke atom.fetch_add_u32

							a0 = rw_s
							a0 += RwLock.w_seq
							invoke futex_wake_one
							break
						end
					else
						a0 = rw_s
						a1 = old_s
						movi @t0, RW_CLR_WLOCK_RW
						a2 = old_s
						a2 &= t0
						invoke atom.compare_exchange_u64
						if ok:32 ~= 0 then
							movi @t0, RW_RWAITING
							t1 = old_s
							t1 &= t0
							if t1 ~= 0 then
								a0 = rw_s
								a0 += RwLock.r_seq
								a1 = 1
								invoke atom.fetch_add_u32

								a0 = rw_s
								a0 += RwLock.r_seq
								invoke futex_wake_all
							end
							break
						end
					end
				end
			end
			ret
		end

	end

end
