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
	import "win32_proc.asm" as impl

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

	// Backwards-compatible Win64 aliases
	// hydro: function thread_create(start_fn: *const u8, arg: *u8, tid_out: *u32): u64
	alias thread_create = impl.thread_create // advise:ignore prefix-stutter
	// hydro: function thread_join(handle: u64, timeout_ms: u32): u32
	alias thread_join   = impl.thread_join // advise:ignore prefix-stutter
	// hydro: function thread_close(handle: u64): bool
	alias thread_close  = impl.thread_close // advise:ignore prefix-stutter
	// hydro: function thread_id(): u64
	alias thread_id     = impl.thread_id // advise:ignore prefix-stutter

	region text, align=16
		emit impl.text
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
end
