// std/os/sync.asm — Layer 2: Unified Cross-OS Zero-Byte Synchronization Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)       -> std/os/sync_linux.asm
//   - macOS  (`darwin_a64`, `darwin_x64`)  -> std/os/sync_darwin.asm
//   - Win64  (`win64_x64`, `win64_a64`)    -> std/os/sync_win32.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata`, plus
// optional `futex_text`/`futex_iat`/`futex_idt`/`futex_rdata` on win64).
//
// Uniform Cross-OS API (all 6 targets):
//   mutex_{init,lock,trylock,unlock}
//   cond_{init,wait,wait_timeout_ns,signal,broadcast}
//   rwlock_{init,rlock,runlock,wlock,wunlock}
//   sem_{init,wait,trywait,post,close}
//   futex_{wait,wake_one,wake_all,wake}
//   once_{init,begin,finish}

module_version 1, 0, 0

// Uniform caller-owned synchronization structs (identical sizes across all 6 targets)
struct Mutex, layout=c
	state: u32
	_pad:  u32
end
assert Mutex.SIZE == 8

struct Condvar, layout=c
	seq:  u32
	_pad: u32
end
assert Condvar.SIZE == 8

struct RwLock, layout=c
	state: u64
	w_seq: u32
	r_seq: u32
end
assert RwLock.SIZE == 16
assert RwLock.ALIGN == 8

struct Semaphore, layout=c
	count: u32
	_pad:  u32
end
assert Semaphore.SIZE == 8

struct Once, layout=c
	state: u32
	_pad:  u32
end
assert Once.SIZE == 8

if_abi linux
	import "sync_linux.asm" as impl

	// hydro: function mutex_init(m: *Mutex)
	alias mutex_init           = impl.mutex_init
	// hydro: function mutex_lock(m: *Mutex)
	alias mutex_lock           = impl.mutex_lock
	// hydro: function mutex_trylock(m: *Mutex): bool
	alias mutex_trylock        = impl.mutex_trylock
	// hydro: function mutex_unlock(m: *Mutex)
	alias mutex_unlock         = impl.mutex_unlock
	// hydro: function cond_init(cv: *Condvar)
	alias cond_init            = impl.cond_init
	// hydro: function cond_wait(cv: *Condvar, m: *Mutex)
	alias cond_wait            = impl.cond_wait
	// hydro: function cond_wait_timeout_ns(cv: *Condvar, m: *Mutex, timeout_ns: u64): i64
	alias cond_wait_timeout_ns = impl.cond_wait_timeout_ns
	// hydro: function cond_signal(cv: *Condvar)
	alias cond_signal          = impl.cond_signal
	// hydro: function cond_broadcast(cv: *Condvar)
	alias cond_broadcast       = impl.cond_broadcast
	// hydro: function rwlock_init(rw: *RwLock)
	alias rwlock_init          = impl.rwlock_init
	// hydro: function rwlock_try_rlock(rw: *RwLock): bool
	alias rwlock_try_rlock     = impl.rwlock_try_rlock
	// hydro: function rwlock_rlock(rw: *RwLock)
	alias rwlock_rlock         = impl.rwlock_rlock
	// hydro: function rwlock_runlock(rw: *RwLock)
	alias rwlock_runlock       = impl.rwlock_runlock
	// hydro: function rwlock_try_wlock(rw: *RwLock): bool
	alias rwlock_try_wlock     = impl.rwlock_try_wlock
	// hydro: function rwlock_wlock(rw: *RwLock)
	alias rwlock_wlock         = impl.rwlock_wlock
	// hydro: function rwlock_wunlock(rw: *RwLock)
	alias rwlock_wunlock       = impl.rwlock_wunlock
	// hydro: function sem_init(s: *Semaphore, initial: u32)
	alias sem_init             = impl.sem_init
	// hydro: function sem_wait(s: *Semaphore)
	alias sem_wait             = impl.sem_wait
	// hydro: function sem_trywait(s: *Semaphore): bool
	alias sem_trywait          = impl.sem_trywait
	// hydro: function sem_post(s: *Semaphore)
	alias sem_post             = impl.sem_post
	// hydro: function sem_close(s: *Semaphore)
	alias sem_close            = impl.sem_close
	// hydro: function futex_wait(uaddr: *u32, expected: u32): i32
	alias futex_wait           = impl.futex_wait
	// hydro: function futex_wake_one(uaddr: *u32): i32
	alias futex_wake_one       = impl.futex_wake_one
	// hydro: function futex_wake_all(uaddr: *u32): i32
	alias futex_wake_all       = impl.futex_wake_all
	// hydro: function futex_wake(uaddr: *u32, count: u32): i32
	alias futex_wake           = impl.futex_wake
	// hydro: function once_init(o: *Once)
	alias once_init            = impl.once_init
	// hydro: function once_begin(o: *Once): bool
	alias once_begin           = impl.once_begin
	// hydro: function once_finish(o: *Once)
	alias once_finish          = impl.once_finish

	region text, align=16
		emit impl.text
		emit impl.ext_text
	end
elseif_abi darwin
	import "sync_darwin.asm" as impl

	// hydro: function mutex_init(m: *Mutex)
	alias mutex_init           = impl.mutex_init
	// hydro: function mutex_lock(m: *Mutex)
	alias mutex_lock           = impl.mutex_lock
	// hydro: function mutex_trylock(m: *Mutex): bool
	alias mutex_trylock        = impl.mutex_trylock
	// hydro: function mutex_unlock(m: *Mutex)
	alias mutex_unlock         = impl.mutex_unlock
	// hydro: function cond_init(cv: *Condvar)
	alias cond_init            = impl.cond_init
	// hydro: function cond_wait(cv: *Condvar, m: *Mutex)
	alias cond_wait            = impl.cond_wait
	// hydro: function cond_wait_timeout_ns(cv: *Condvar, m: *Mutex, timeout_ns: u64): i64
	alias cond_wait_timeout_ns = impl.cond_wait_timeout_ns
	// hydro: function cond_signal(cv: *Condvar)
	alias cond_signal          = impl.cond_signal
	// hydro: function cond_broadcast(cv: *Condvar)
	alias cond_broadcast       = impl.cond_broadcast
	// hydro: function rwlock_init(rw: *RwLock)
	alias rwlock_init          = impl.rwlock_init
	// hydro: function rwlock_try_rlock(rw: *RwLock): bool
	alias rwlock_try_rlock     = impl.rwlock_try_rlock
	// hydro: function rwlock_rlock(rw: *RwLock)
	alias rwlock_rlock         = impl.rwlock_rlock
	// hydro: function rwlock_runlock(rw: *RwLock)
	alias rwlock_runlock       = impl.rwlock_runlock
	// hydro: function rwlock_try_wlock(rw: *RwLock): bool
	alias rwlock_try_wlock     = impl.rwlock_try_wlock
	// hydro: function rwlock_wlock(rw: *RwLock)
	alias rwlock_wlock         = impl.rwlock_wlock
	// hydro: function rwlock_wunlock(rw: *RwLock)
	alias rwlock_wunlock       = impl.rwlock_wunlock
	// hydro: function sem_init(s: *Semaphore, initial: u32)
	alias sem_init             = impl.sem_init
	// hydro: function sem_wait(s: *Semaphore)
	alias sem_wait             = impl.sem_wait
	// hydro: function sem_trywait(s: *Semaphore): bool
	alias sem_trywait          = impl.sem_trywait
	// hydro: function sem_post(s: *Semaphore)
	alias sem_post             = impl.sem_post
	// hydro: function sem_close(s: *Semaphore)
	alias sem_close            = impl.sem_close
	// hydro: function futex_wait(uaddr: *u32, expected: u32): i32
	alias futex_wait           = impl.futex_wait
	// hydro: function futex_wake_one(uaddr: *u32): i32
	alias futex_wake_one       = impl.futex_wake_one
	// hydro: function futex_wake_all(uaddr: *u32): i32
	alias futex_wake_all       = impl.futex_wake_all
	// hydro: function futex_wake(uaddr: *u32, count: u32): i32
	alias futex_wake           = impl.futex_wake
	// hydro: function once_init(o: *Once)
	alias once_init            = impl.once_init
	// hydro: function once_begin(o: *Once): bool
	alias once_begin           = impl.once_begin
	// hydro: function once_finish(o: *Once)
	alias once_finish          = impl.once_finish

	region text, align=16
		emit impl.text
	end
elseif_abi win64
	import "sync_win32.asm" as impl

	// Uniform cross-OS synchronization API
	// hydro: function mutex_init(m: *Mutex)
	alias mutex_init           = impl.mutex_init
	// hydro: function mutex_lock(m: *Mutex)
	alias mutex_lock           = impl.mutex_lock
	// hydro: function mutex_trylock(m: *Mutex): bool
	alias mutex_trylock        = impl.mutex_trylock
	// hydro: function mutex_unlock(m: *Mutex)
	alias mutex_unlock         = impl.mutex_unlock
	// hydro: function cond_init(cv: *Condvar)
	alias cond_init            = impl.cond_init
	// hydro: function cond_wait(cv: *Condvar, m: *Mutex)
	alias cond_wait            = impl.cond_wait_s
	// hydro: function cond_wait_timeout_ns(cv: *Condvar, m: *Mutex, timeout_ns: u64): i64
	alias cond_wait_timeout_ns = impl.cond_wait_timeout_ns
	// hydro: function cond_signal(cv: *Condvar)
	alias cond_signal          = impl.cond_wake_one
	// hydro: function cond_broadcast(cv: *Condvar)
	alias cond_broadcast       = impl.cond_wake_all
	// hydro: function rwlock_init(rw: *RwLock)
	alias rwlock_init          = impl.rwlock_init
	// hydro: function rwlock_rlock(rw: *RwLock)
	alias rwlock_rlock         = impl.rwlock_rlock
	// hydro: function rwlock_runlock(rw: *RwLock)
	alias rwlock_runlock       = impl.rwlock_runlock
	// hydro: function rwlock_wlock(rw: *RwLock)
	alias rwlock_wlock         = impl.rwlock_wlock
	// hydro: function rwlock_wunlock(rw: *RwLock)
	alias rwlock_wunlock       = impl.rwlock_wunlock
	// hydro: function sem_init(s: *Semaphore, initial: u32)
	alias sem_init             = impl.sem_init_s
	// hydro: function sem_wait(s: *Semaphore)
	alias sem_wait             = impl.sem_wait_s
	// hydro: function sem_trywait(s: *Semaphore): bool
	alias sem_trywait          = impl.sem_trywait_s
	// hydro: function sem_post(s: *Semaphore)
	alias sem_post             = impl.sem_post_s
	// hydro: function sem_close(s: *Semaphore)
	alias sem_close            = impl.sem_close_s
	// hydro: function futex_wait(uaddr: *u32, expected: u32): i32
	alias futex_wait           = impl.futex_wait
	// hydro: function futex_wake_one(uaddr: *u32): i32
	alias futex_wake_one       = impl.futex_wake_one
	// hydro: function futex_wake_all(uaddr: *u32): i32
	alias futex_wake_all       = impl.futex_wake_all
	// hydro: function futex_wake(uaddr: *u32, count: u32): i32
	alias futex_wake           = impl.futex_wake
	// hydro: function once_init(o: *Once)
	alias once_init            = impl.once_init
	// hydro: function once_begin(o: *Once): bool
	alias once_begin           = impl.once_begin
	// hydro: function once_finish(o: *Once)
	alias once_finish          = impl.once_finish

	// Backwards-compatible Win64 aliases
	alias cond_wake_one        = impl.cond_wake_one
	alias cond_wake_all        = impl.cond_wake_all
	alias rwlock_lock_shared   = impl.rwlock_lock_shared
	alias rwlock_unlock_shared = impl.rwlock_unlock_shared
	alias sem_create           = impl.sem_create
	alias event_create         = impl.event_create
	alias event_set            = impl.event_set
	alias event_reset          = impl.event_reset
	alias event_wait           = impl.event_wait
	alias handle_close         = impl.handle_close
	alias wait_on_address      = impl.wait_on_address
	alias wake_address_one     = impl.wake_address_one
	alias wake_address_all     = impl.wake_address_all

	region text, align=16
		emit impl.text
	end

	region futex_text, exec, align=16
		emit impl.futex_text
	end

	region iat, align=8
		emit impl.iat
	end

	region idt, align=4
		emit impl.idt
	end

	region rdata, align=8
		emit impl.rdata
	end

	region futex_iat, align=8
		emit impl.futex_iat
	end

	region futex_idt, align=4
		emit impl.futex_idt
	end

	region futex_rdata, align=8
		emit impl.futex_rdata
	end
end
