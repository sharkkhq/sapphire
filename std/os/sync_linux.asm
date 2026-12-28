// std/os/sync_linux.asm — Layer 2: Portable Dual-Arch Linux Futex Synchronization Primitives
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/atomic.asm)
// Regions: text (core 24 routines), ext_text (4 unified cross-OS helpers); 0 bytes emitted on import

module_version 1, 0, 0

import "../abi/linux.asm" as sys

// ---- Constants ----

ETIMEDOUT = 110

// RwLock packed 64-bit state bitmasks
RW_WLOCKED      = 0x8000000000000000
RW_RWAITING     = 0x4000000000000000
RW_WWAIT_ONE    = 0x0000000100000000
RW_WWAIT_MSK    = 0x3fffffff00000000
RW_READERS_MSK  = 0x00000000ffffffff
RW_READ_BLOCK   = 0xbfffffff00000000    // WLOCKED | WWAIT_MSK (writer-preferring)
RW_WRITE_BLOCK  = 0x80000000ffffffff    // WLOCKED | READERS_MSK
RW_CLR_WLOCK    = 0x7fffffffffffffff    // ~RW_WLOCKED
RW_CLR_WLOCK_RW = 0x3fffffffffffffff    // ~(RW_WLOCKED | RW_RWAITING)

// ---- Synchronization Primitives (caller-owned) ----

// 3-state futex mutex: 0 = unlocked, 1 = locked (uncontended), 2 = locked (contended)
struct Mutex, layout=c
	state: u32                  // +0
	_pad:  u32                  // +4
end
assert Mutex.state == 0
assert Mutex.SIZE == 8

// One-time initializer: 0 = uninit, 1 = running, 2 = done
struct Once, layout=c
	state: u32                  // +0
	_pad:  u32                  // +4
end
assert Once.state == 0
assert Once.SIZE == 8

// Counting semaphore
struct Semaphore, layout=c
	count: u32                  // +0
	_pad:  u32                  // +4
end
assert Semaphore.count == 0
assert Semaphore.SIZE == 8

// Futex sequence-counter condition variable (8 bytes, 4-byte aligned)
struct Condvar, layout=c
	seq:  u32                   // +0 monotonic signal generation (futex word)
	_pad: u32                   // +4
end
assert Condvar.SIZE == 8
assert Condvar.seq == 0

// Writer-preferring futex RwLock with packed 64-bit state and separate w_seq/r_seq futexes (16 bytes, align 8)
// Non-recursive: acquiring rlock twice on the same thread may deadlock if a writer arrives in between.
struct RwLock, layout=c
	state: u64                  // +0 bit63=WLOCKED, bit62=RWAITING, bits32..61=WWAITERS, bits0..31=READERS
	w_seq: u32                  // +8 futex word for waiting writers
	r_seq: u32                  // +12 futex word for waiting readers
end
assert RwLock.SIZE == 16
assert RwLock.ALIGN == 8
assert RwLock.state == 0
assert RwLock.w_seq == 8
assert RwLock.r_seq == 12

// ---- Routine Contracts ----

// hydro: function futex_wait(uaddr: *u32, expected: u32): i32
contract futex_wait
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// Private out-of-line retry helper: keeps the futex wait slow path non-leaf inside hot loops
contract _futex_wait_slow
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 16
	stack_net 0
end

// hydro: function futex_wake(uaddr: *u32, count: u32): i32
contract futex_wake
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function futex_wake_one(uaddr: *u32): i32
contract futex_wake_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function futex_wake_all(uaddr: *u32): i32
contract futex_wake_all
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function mutex_init(m: *Mutex)
contract mutex_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1
	stack_max 0
	stack_net 0
end

// hydro: function mutex_trylock(m: *Mutex): bool
contract mutex_trylock
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
	stack_max 16
	stack_net 0
end

// hydro: function mutex_lock(m: *Mutex)
contract mutex_lock
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

// hydro: function mutex_unlock(m: *Mutex)
contract mutex_unlock
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

// hydro: function once_init(o: *Once)
contract once_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1
	stack_max 0
	stack_net 0
end

// hydro: function once_begin(o: *Once): bool
contract once_begin
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

// hydro: function once_finish(o: *Once)
contract once_finish
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

// hydro: function sem_init(s: *Semaphore, initial: u32)
contract sem_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg2
	stack_max 0
	stack_net 0
end

// hydro: function sem_trywait(s: *Semaphore): bool
contract sem_trywait
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function sem_wait(s: *Semaphore)
contract sem_wait
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function sem_post(s: *Semaphore)
contract sem_post
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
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
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 96
	stack_net 0
end

// hydro: function cond_wait_timeout_ns(cv: *Condvar, m: *Mutex, timeout_ns: u64): i64
contract cond_wait_timeout_ns
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 112
	stack_net 0
end

// hydro: function cond_signal(cv: *Condvar)
contract cond_signal
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

// hydro: function cond_broadcast(cv: *Condvar)
contract cond_broadcast
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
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
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function rwlock_rlock(rw: *RwLock)
contract rwlock_rlock
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function rwlock_runlock(rw: *RwLock)
contract rwlock_runlock
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

// hydro: function rwlock_try_wlock(rw: *RwLock): bool
contract rwlock_try_wlock
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function rwlock_wlock(rw: *RwLock)
contract rwlock_wlock
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function rwlock_wunlock(rw: *RwLock)
contract rwlock_wunlock
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 48
	stack_net 0
end

region text

align 4

// ---- Raw Futex Wrappers ----

// futex_wait(arg0=uaddr, arg1=expected) -> ret0=0 or -errno
futex_wait:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a2 = a1
		a1 = sys.FUTEX_WAIT_PRIVATE
		if_arch x86
			xor r10d, r10d
		elseif_arch aarch64
			mov @a3, 0
		end
		sys_trap sys.SYS_FUTEX
		ret
	end

// _futex_wait_slow(arg0=uaddr, arg1=expected) -> ret0=0 or -errno
_futex_wait_slow:
	do
		frame save abi.lr, align 16
			invoke futex_wait
		end
		ret
	end

// futex_wake(arg0=uaddr, arg1=count) -> ret0=woken count or -errno
futex_wake:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = sys.FUTEX_WAKE_PRIVATE
		sys_trap sys.SYS_FUTEX
		ret
	end

// ---- Mutex ----

// mutex_init(arg0=m)
mutex_init:
	do
		let m @ abi.arg0, zero @ abi.arg1
		zero = 0
		mem64[m] = zero
		ret
	end

// mutex_trylock(arg0=m) -> ret0=1 if acquired, 0 otherwise
mutex_trylock:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, ok @ abi.ret1
		frame save abi.lr, align 16
			a1 = 0
			a2 = 1
			if_arch x86
				mov eax, @a1:32
				lock cmpxchg dword [@a0], @a2:32
				sete dl
				movzx edx, dl
			elseif_arch aarch64
				.mt_cas_lp:
				ldaxr w9, [@a0]
				cmp w9, @a1:32
				b.ne .mt_cas_fail
				stlxr w10, @a2:32, [@a0]
				cbnz w10, .mt_cas_lp
				mov @res:32, w9
				mov @ok:32, 1
				b .mt_cas_done
				.mt_cas_fail:
				clrex
				mov @res:32, w9
				mov @ok:32, 0
				.mt_cas_done:
			end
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
			// Fast path: uncontended 0 -> 1
			a1 = 0
			a2 = 1
			if_arch x86
				mov eax, @a1:32
				lock cmpxchg dword [@a0], @a2:32
				sete dl
				movzx edx, dl
			elseif_arch aarch64
				.ml_cas_lp:
				ldaxr w9, [@a0]
				cmp w9, @a1:32
				b.ne .ml_cas_fail
				stlxr w10, @a2:32, [@a0]
				cbnz w10, .ml_cas_lp
				mov @res:32, w9
				mov @ok:32, 1
				b .ml_cas_done
				.ml_cas_fail:
				clrex
				mov @res:32, w9
				mov @ok:32, 0
				.ml_cas_done:
			end
			if ok:32 == 0 then
				// Slow path: set state to 2 (contended) and sleep until we swap 0 -> 2
				repeat
					a0 = m
					a1 = 2
					if_arch x86
						mov eax, @a1:32
						xchg dword [@a0], eax
					elseif_arch aarch64
						.ml_xchg_lp:
						ldaxr w9, [@a0]
						stlxr w10, @a1:32, [@a0]
						cbnz w10, .ml_xchg_lp
						mov @res:32, w9
					end
					if res:32 == 0 then
						break
					end
					a0 = m
					a1 = 2
					invoke _futex_wait_slow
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
			if_arch x86
				mov eax, @a1:32
				xchg dword [@a0], eax
			elseif_arch aarch64
				.mu_xchg_lp:
				ldaxr w9, [@a0]
				stlxr w10, @a1:32, [@a0]
				cbnz w10, .mu_xchg_lp
				mov @res:32, w9
			end
			if res:32 == 2 then
				a0 = m
				a1 = 1
				invoke futex_wake
			end
		end
		ret
	end

// ---- Once ----

// once_init(arg0=o)
once_init:
	do
		let o @ abi.arg0, zero @ abi.arg1
		zero = 0
		mem64[o] = zero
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
				if_arch x86
					mov @res:32, dword [@a0]
				elseif_arch aarch64
					ldar @res:32, [@a0]
				end
				if res:32 == 2 then
					res = 0
					break
				end
				if res:32 == 0 then
					a0 = o
					a1 = 0
					a2 = 1
					if_arch x86
						mov eax, @a1:32
						lock cmpxchg dword [@a0], @a2:32
						sete dl
						movzx edx, dl
					elseif_arch aarch64
						.ob_cas_lp:
						ldaxr w9, [@a0]
						cmp w9, @a1:32
						b.ne .ob_cas_fail
						stlxr w10, @a2:32, [@a0]
						cbnz w10, .ob_cas_lp
						mov @res:32, w9
						mov @ok:32, 1
						b .ob_cas_done
						.ob_cas_fail:
						clrex
						mov @res:32, w9
						mov @ok:32, 0
						.ob_cas_done:
					end
					if ok:32 == 1 then
						res = 1
						break
					end
				else
					a0 = o
					a1 = 1
					invoke _futex_wait_slow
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
			if_arch x86
				mov dword [@a0], @a1:32
			elseif_arch aarch64
				stlr @a1:32, [@a0]
			end
			a0 = o
			movi @a1, 0x7fffffff
			invoke futex_wake
		end
		ret
	end

// ---- Semaphore ----

// sem_init(arg0=s, arg1=initial)
sem_init:
	do
		let s @ abi.arg0, initial @ abi.arg1, zero @ abi.arg2
		zero = 0
		mem32[s + Semaphore.count] = initial:32
		mem32[s + Semaphore._pad] = zero:32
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
			if_arch x86
				mov @res:32, dword [@a0]
			elseif_arch aarch64
				ldar @res:32, [@a0]
			end
			cur = res
			while cur:32 ~= 0 do
				a0 = s
				a1 = cur
				a2 = cur
				a2:32 -= 1
				if_arch x86
					mov eax, @a1:32
					lock cmpxchg dword [@a0], @a2:32
					sete dl
					movzx edx, dl
				elseif_arch aarch64
					.st_cas_lp:
					ldaxr w9, [@a0]
					cmp w9, @a1:32
					b.ne .st_cas_fail
					stlxr w10, @a2:32, [@a0]
					cbnz w10, .st_cas_lp
					mov @res:32, w9
					mov @ok:32, 1
					b .st_cas_done
					.st_cas_fail:
					clrex
					mov @res:32, w9
					mov @ok:32, 0
					.st_cas_done:
				end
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
				invoke _futex_wait_slow
			until s == 0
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
			if_arch x86
				mov eax, @a1:32
				lock xadd dword [@a0], eax
			elseif_arch aarch64
				.sp_add_lp:
				ldaxr w9, [@a0]
				add w2, w9, @a1:32
				stlxr w10, w2, [@a0]
				cbnz w10, .sp_add_lp
			end
			a0 = s
			a1 = 1
			invoke futex_wake
		end
		ret
	end

// ---- Condvar ----

// cond_init(arg0=cv)
cond_init:
	do
		let cv @ abi.arg0
		let t0 @ abi.t0

		if cv ~= 0 then
			t0 = 0
			mem64[cv] = t0
		end
		ret
	end

// cond_wait(arg0=cv, arg1=mutex)
// Caller MUST hold `mutex` on entry; `mutex` is atomically released around sleep and re-acquired on return.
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

			// Sample seq BEFORE unlocking mutex to prevent lost wakeups
			a0 = cv_s
			if_arch x86
				mov @res:32, dword [@a0]
			elseif_arch aarch64
				ldar @res:32, [@a0]
			end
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
			if_arch x86
				mov eax, @a1:32
				lock xadd dword [@a0], eax
			elseif_arch aarch64
				.csig_lp:
				ldaxr w9, [@a0]
				add w2, w9, @a1:32
				stlxr w10, w2, [@a0]
				cbnz w10, .csig_lp
			end

			a0 = cv_s
			a1 = 1
			invoke futex_wake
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
			if_arch x86
				mov eax, @a1:32
				lock xadd dword [@a0], eax
			elseif_arch aarch64
				.cbc_lp:
				ldaxr w9, [@a0]
				add w2, w9, @a1:32
				stlxr w10, w2, [@a0]
				cbnz w10, .cbc_lp
			end

			a0 = cv_s
			movi @a1, 0x7fffffff
			invoke futex_wake
		end
		ret
	end

// ---- RwLock (Writer-Preferring, Separate Reader/Writer Futexes) ----

// rwlock_init(arg0=rw)
rwlock_init:
	do
		let rw @ abi.arg0
		let t0 @ abi.t0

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
				if_arch x86
					mov @res, qword [@a0]
				elseif_arch aarch64
					ldar @res, [@a0]
				end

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
				if_arch x86
					mov rax, @a1
					lock cmpxchg qword [@a0], @a2
					sete dl
					movzx edx, dl
				elseif_arch aarch64
					.tr_r_cas_lp:
					ldaxr x9, [@a0]
					cmp x9, @a1
					b.ne .tr_r_cas_fail
					stlxr w10, @a2, [@a0]
					cbnz w10, .tr_r_cas_lp
					mov @res, x9
					mov @ok:32, 1
					b .tr_r_cas_done
					.tr_r_cas_fail:
					clrex
					mov @res, x9
					mov @ok:32, 0
					.tr_r_cas_done:
				end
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
				// MUST sample r_seq BEFORE loading state to prevent lost wakeup vs wunlock!
				a0 = rw_s
				a0 += RwLock.r_seq
				if_arch x86
					mov @res:32, dword [@a0]
				elseif_arch aarch64
					ldar @res:32, [@a0]
				end
				rseq_s = res

				a0 = rw_s
				if_arch x86
					mov @res, qword [@a0]
				elseif_arch aarch64
					ldar @res, [@a0]
				end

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
						if_arch x86
							mov rax, @a1
							lock cmpxchg qword [@a0], @a2
							sete dl
							movzx edx, dl
						elseif_arch aarch64
							.rl_r_cas_lp:
							ldaxr x9, [@a0]
							cmp x9, @a1
							b.ne .rl_r_cas_fail
							stlxr w10, @a2, [@a0]
							cbnz w10, .rl_r_cas_lp
							mov @res, x9
							mov @ok:32, 1
							b .rl_r_cas_done
							.rl_r_cas_fail:
							clrex
							mov @res, x9
							mov @ok:32, 0
							.rl_r_cas_done:
						end
						if ok:32 ~= 0 then
							break
						end
					end
				else
					// Ensure RW_RWAITING bit is published before sleeping on r_seq
					movi @t0, RW_RWAITING
					t1 = res
					t1 &= t0
					if t1 == 0 then
						a1 = res
						a2 = res
						a2 |= t0
						a0 = rw_s
						if_arch x86
							mov rax, @a1
							lock cmpxchg qword [@a0], @a2
							sete dl
							movzx edx, dl
						elseif_arch aarch64
							.rl_w_cas_lp:
							ldaxr x9, [@a0]
							cmp x9, @a1
							b.ne .rl_w_cas_fail
							stlxr w10, @a2, [@a0]
							cbnz w10, .rl_w_cas_lp
							mov @res, x9
							mov @ok:32, 1
							b .rl_w_cas_done
							.rl_w_cas_fail:
							clrex
							mov @res, x9
							mov @ok:32, 0
							.rl_w_cas_done:
						end
						if ok:32 == 0 then
							// State changed; re-check before sleeping
						else
							a0 = rw_s
							a0 += RwLock.r_seq
							a1 = rseq_s
							invoke _futex_wait_slow
						end
					else
						a0 = rw_s
						a0 += RwLock.r_seq
						a1 = rseq_s
						invoke _futex_wait_slow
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
			if_arch x86
				mov rax, @a1
				neg rax
				lock xadd qword [@a0], rax
			elseif_arch aarch64
				.ru_rsub_lp:
				ldaxr x9, [@a0]
				sub x2, x9, @a1
				stlxr w10, x2, [@a0]
				cbnz w10, .ru_rsub_lp
				mov @res, x9
			end

			// If we were the last reader (old readers == 1) and writers are waiting, wake one writer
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
					if_arch x86
						mov eax, @a1:32
						lock xadd dword [@a0], eax
					elseif_arch aarch64
						.ru_add_lp:
						ldaxr w9, [@a0]
						add w2, w9, @a1:32
						stlxr w10, w2, [@a0]
						cbnz w10, .ru_add_lp
					end

					a0 = rw_s
					a0 += RwLock.w_seq
					a1 = 1
					invoke futex_wake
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
				if_arch x86
					mov @res, qword [@a0]
				elseif_arch aarch64
					ldar @res, [@a0]
				end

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
				if_arch x86
					mov rax, @a1
					lock cmpxchg qword [@a0], @a2
					sete dl
					movzx edx, dl
				elseif_arch aarch64
					.tw_cas_lp:
					ldaxr x9, [@a0]
					cmp x9, @a1
					b.ne .tw_cas_fail
					stlxr w10, @a2, [@a0]
					cbnz w10, .tw_cas_lp
					mov @res, x9
					mov @ok:32, 1
					b .tw_cas_done
					.tw_cas_fail:
					clrex
					mov @res, x9
					mov @ok:32, 0
					.tw_cas_done:
				end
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

			// Fast path: uncontended 0 -> RW_WLOCKED
			a1 = 0
			movi @a2, RW_WLOCKED
			if_arch x86
				mov rax, @a1
				lock cmpxchg qword [@a0], @a2
				sete dl
				movzx edx, dl
			elseif_arch aarch64
				.wl_f_cas_lp:
				ldaxr x9, [@a0]
				cmp x9, @a1
				b.ne .wl_f_cas_fail
				stlxr w10, @a2, [@a0]
				cbnz w10, .wl_f_cas_lp
				mov @res, x9
				mov @ok:32, 1
				b .wl_f_cas_done
				.wl_f_cas_fail:
				clrex
				mov @res, x9
				mov @ok:32, 0
				.wl_f_cas_done:
			end
			if ok:32 == 0 then
				// Slow path: register once in WWAITERS (blocks new readers -> prevents writer starvation)
				a0 = rw_s
				movi @a1, RW_WWAIT_ONE
				if_arch x86
					mov rax, @a1
					lock xadd qword [@a0], rax
				elseif_arch aarch64
					.wl_add_lp:
					ldaxr x9, [@a0]
					add x2, x9, @a1
					stlxr w10, x2, [@a0]
					cbnz w10, .wl_add_lp
				end

				while rw_s ~= 0 do
					// MUST sample w_seq BEFORE loading state to prevent lost wakeup!
					a0 = rw_s
					a0 += RwLock.w_seq
					if_arch x86
						mov @res:32, dword [@a0]
					elseif_arch aarch64
						ldar @res:32, [@a0]
					end
					wseq_s = res

					a0 = rw_s
					if_arch x86
						mov @res, qword [@a0]
					elseif_arch aarch64
						ldar @res, [@a0]
					end

					movi @t0, RW_WRITE_BLOCK
					t1 = res
					t1 &= t0
					if t1 == 0 then
						// Atomically decrement WWAITERS and set WLOCKED
						a1 = res
						movi @t0, RW_WWAIT_ONE
						a2 = res
						a2 -= t0
						movi @t0, RW_WLOCKED
						a2 |= t0
						a0 = rw_s
						if_arch x86
							mov rax, @a1
							lock cmpxchg qword [@a0], @a2
							sete dl
							movzx edx, dl
						elseif_arch aarch64
							.wl_s_cas_lp:
							ldaxr x9, [@a0]
							cmp x9, @a1
							b.ne .wl_s_cas_fail
							stlxr w10, @a2, [@a0]
							cbnz w10, .wl_s_cas_lp
							mov @res, x9
							mov @ok:32, 1
							b .wl_s_cas_done
							.wl_s_cas_fail:
							clrex
							mov @res, x9
							mov @ok:32, 0
							.wl_s_cas_done:
						end
						if ok:32 ~= 0 then
							break
						end
					else
						a0 = rw_s
						a0 += RwLock.w_seq
						a1 = wseq_s
						invoke _futex_wait_slow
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
				if_arch x86
					mov @res, qword [@a0]
				elseif_arch aarch64
					ldar @res, [@a0]
				end
				old_s = res

				movi @t0, RW_WWAIT_MSK
				t1 = old_s
				t1 &= t0
				if t1 ~= 0 then
					// Waiting writer exists: clear WLOCKED ONLY (preserve RWAITING & WWAITERS!)
					a0 = rw_s
					a1 = old_s
					movi @t0, RW_CLR_WLOCK
					a2 = old_s
					a2 &= t0
					if_arch x86
						mov rax, @a1
						lock cmpxchg qword [@a0], @a2
						sete dl
						movzx edx, dl
					elseif_arch aarch64
						.wu_w_cas_lp:
						ldaxr x9, [@a0]
						cmp x9, @a1
						b.ne .wu_w_cas_fail
						stlxr w10, @a2, [@a0]
						cbnz w10, .wu_w_cas_lp
						mov @res, x9
						mov @ok:32, 1
						b .wu_w_cas_done
						.wu_w_cas_fail:
						clrex
						mov @res, x9
						mov @ok:32, 0
						.wu_w_cas_done:
					end
					if ok:32 ~= 0 then
						a0 = rw_s
						a0 += RwLock.w_seq
						a1 = 1
						if_arch x86
							mov eax, @a1:32
							lock xadd dword [@a0], eax
						elseif_arch aarch64
							.wu_w_add_lp:
							ldaxr w9, [@a0]
							add w2, w9, @a1:32
							stlxr w10, w2, [@a0]
							cbnz w10, .wu_w_add_lp
						end

						a0 = rw_s
						a0 += RwLock.w_seq
						a1 = 1
						invoke futex_wake
						break
					end
				else
					// No waiting writers: clear WLOCKED and RWAITING; wake all readers if RWAITING was set
					a0 = rw_s
					a1 = old_s
					movi @t0, RW_CLR_WLOCK_RW
					a2 = old_s
					a2 &= t0
					if_arch x86
						mov rax, @a1
						lock cmpxchg qword [@a0], @a2
						sete dl
						movzx edx, dl
					elseif_arch aarch64
						.wu_r_cas_lp:
						ldaxr x9, [@a0]
						cmp x9, @a1
						b.ne .wu_r_cas_fail
						stlxr w10, @a2, [@a0]
						cbnz w10, .wu_r_cas_lp
						mov @res, x9
						mov @ok:32, 1
						b .wu_r_cas_done
						.wu_r_cas_fail:
						clrex
						mov @res, x9
						mov @ok:32, 0
						.wu_r_cas_done:
					end
					if ok:32 ~= 0 then
						movi @t0, RW_RWAITING
						t1 = old_s
						t1 &= t0
						if t1 ~= 0 then
							a0 = rw_s
							a0 += RwLock.r_seq
							a1 = 1
							if_arch x86
								mov eax, @a1:32
								lock xadd dword [@a0], eax
							elseif_arch aarch64
								.wu_r_add_lp:
								ldaxr w9, [@a0]
								add w2, w9, @a1:32
								stlxr w10, w2, [@a0]
								cbnz w10, .wu_r_add_lp
							end

							a0 = rw_s
							a0 += RwLock.r_seq
							movi @a1, 0x7fffffff
							invoke futex_wake
						end
						break
					end
				end
			end
		end
		ret
	end

end

// ---- Extended Unified Cross-OS Helpers (emitted automatically by std/os/sync.asm) ----
region ext_text, exec, align=16

// futex_wake_one(arg0=uaddr) -> ret0=woken count or -errno
futex_wake_one:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		a1 = sys.FUTEX_WAKE_PRIVATE
		a2 = 1
		sys_trap sys.SYS_FUTEX
		ret
	end

// futex_wake_all(arg0=uaddr) -> ret0=woken count or -errno
futex_wake_all:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2
		a1 = sys.FUTEX_WAKE_PRIVATE
		movi @a2, 0x7fffffff
		sys_trap sys.SYS_FUTEX
		ret
	end

// sem_close(arg0=s) — no-op on Linux (caller-owned futex word)
sem_close:
	do
		ret
	end

// cond_wait_timeout_ns(arg0=cv, arg1=mutex, arg2=timeout_ns) -> ret0=1 if woken, 0 if timed out
cond_wait_timeout_ns:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ts: sys.Timespec), align 16
			cv_s = a0
			m_s = a1
			ns_s = a2

			// Sample seq BEFORE unlocking mutex to prevent lost wakeups
			a0 = cv_s
			if_arch x86
				mov @res:32, dword [@a0]
			elseif_arch aarch64
				ldar @res:32, [@a0]
			end
			seq_s = res

			a0 = m_s
			invoke mutex_unlock

			// Convert timeout_ns to Timespec { tv_sec, tv_nsec }
			if_arch x86
				mov rax, @ns_s
				xor edx, edx
				mov ecx, 1000000000
				div rcx
				mov [rsp + frame.ts + sys.Timespec.tv_sec], rax
				mov [rsp + frame.ts + sys.Timespec.tv_nsec], rdx
				mov rdi, @cv_s
				mov esi, sys.FUTEX_WAIT_PRIVATE
				mov rdx, @seq_s
				lea r10, [rsp + frame.ts]
				sys_trap sys.SYS_FUTEX
			elseif_arch aarch64
				movi x9, 1000000000
				udiv x10, @ns_s, x9
				msub x9, x10, x9, @ns_s
				str x10, [sp, frame.ts + sys.Timespec.tv_sec]
				str x9, [sp, frame.ts + sys.Timespec.tv_nsec]
				mov x0, @cv_s
				mov x1, sys.FUTEX_WAIT_PRIVATE
				mov x2, @seq_s
				add x3, sp, frame.ts
				sys_trap sys.SYS_FUTEX
			end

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

end
