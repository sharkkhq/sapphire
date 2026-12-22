// std/os/lock.asm — Layer 2: Portable OS-Backed Cross-Process Lock with Holder Diagnostics
// Targets: `sysv_x64`, `aapcs64` (Linux), `darwin_a64`, `darwin_x64` (macOS), `win64_x64`, `win64_a64`.
//
// The operating system owns the exclusion lock, so a crashed or SIGKILLed owner cannot
// leave a stale lock behind: kernel lock state is tied to the open file description/handle
// and is released automatically on process death. Lock files are never unlinked; leftover
// bytes are harmless and are cleared under the lock before every new holder publishes metadata.
//
// Publication protocol uses three disjoint byte regions of the lock file:
//   - bytes 0..0    : lifetime lock (held for the full ownership interval)
//   - bytes 8..8    : publication marker (held after clearing stale payload and while publishing)
//   - bytes 64..159 : metadata payload (NOT OS-locked, so diagnostics can read it on Windows)
// Holder diagnostics FIRST observe lifetime busy AND publication marker busy using nonmutating
// probes on Linux (F_OFD_GETLK) and Windows (mandatory-lock read probe); Darwin uses a transient
// try-flock probe on the independent companion descriptor. They then read + checksum-validate
// metadata twice and revalidate both markers to accept only a stable published record. On
// Linux/Windows a paused diagnostic never holds any lock, so it can never impersonate a
// publisher or expose a dead owner's stale PID.
//
// Platform details:
//   - Linux: F_OFD_SETLK / F_OFD_GETLK byte-range locks on the caller's file (single inode).
//   - Windows: LockFileEx byte-range locks on the caller's file (single handle); diagnostics use
//     nonmutating mandatory-lock reads, never LockFileEx probes.
//   - macOS: lifetime flock on the caller's file and publication-marker flock on an independent
//     companion file named "<path>.pub" (two flocks on the same inode would conflict).
//
// Inheritance / lifetime: every OS descriptor/handle opened here is close-on-exec/non-inheritable
// (Linux/macOS O_CLOEXEC, Windows CreateFileA with NULL security attributes). Child processes
// therefore do NOT inherit lock ownership across exec/process creation. Ownership is explicitly
// caller-owned: open() must be paired with close(); release() keeps the descriptor open for reuse.
// Callers must zero-initialize Lock storage (or reuse it only after close()); open() rejects an
// already open/held/invalid live handle with ERR_STATE instead of
// leaking a handle.
// Failed unlock/close returns the first failure; uncertain unlock ownership marks the handle
// STATE_INVALID so it can only be closed (close() always closes/invalidates the OS handles).
//
// Timeout semantics: acquire()/acquire_labeled() re-read the monotonic clock and strictly reject
// acquisition when the deadline has passed, including after a suspended/resumed waiter wakes.
// Labels are never silently truncated: LABEL_MAX = 63 bytes; longer labels return ERR_LABEL.
// The macOS companion path "<path>.pub" requires path length <= COMPANION_PATH_MAX (1019);
// longer paths return ERR_PATH. Both lock and companion files persist and must not be unlinked.
//
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
// `emit lock.text` is self-contained across all targets (it emits its std/os dependencies once).
//
// Public API (<= 4 GP arguments, ALL 6 targets):
//   open(lock: *Lock, path: *const u8) -> 0 or negative error
//   try(lock: *Lock) -> 0 acquired, 1 busy, negative error
//   try_labeled(lock: *Lock, label: *const u8, label_len: usize) -> same
//   acquire(lock: *Lock, timeout_ns: u64) -> 0 acquired, 1 timed out/busy, negative
//   acquire_labeled(lock: *Lock, timeout_ns: u64, label: *const u8, label_len: usize) -> same
//   release(lock: *Lock) -> 0 or negative error (keeps descriptor open for reuse)
//   close(lock: *Lock) -> 0 or negative error (releases if held, then closes descriptor)
//   holder(lock: *Lock, info: *LockHolder) -> 0 free, 1 held+known, 2 held+unknown, negative
// Result/error codes: OK=0, BUSY=1, UNKNOWN=2, ERR_IO=-5, ERR_CLOSED=-9, ERR_STATE=-16,
//                     ERR_INVAL=-22, ERR_LABEL=-34, ERR_PATH=-36.
// Lock.state: 0 closed, 1 open/unlocked, 2 held, 3 invalid (uncertain ownership; close only).

module_version 1, 0, 0

import "fs.asm" as os_fs
import "time.asm" as os_time

if_abi linux
	import "proc.asm" as os_proc
elseif_abi darwin
	import "proc.asm" as os_proc
elseif_abi win64
	import "../abi/win32.asm" as w32
end

// ---- Public Result Codes & Handle States ----
OK      = 0
BUSY    = 1
UNKNOWN = 2

ERR_IO     = -5
ERR_CLOSED = -9
ERR_STATE  = -16
ERR_INVAL  = -22
ERR_LABEL  = -34
ERR_PATH   = -36

STATE_CLOSED  = 0 // advise:ignore enum-opportunity
STATE_OPEN    = 1
STATE_HELD    = 2
STATE_INVALID = 3

// ---- Public Structs (caller-owned; identical sizes across all 6 targets) ----
// state: 0=closed, 1=open/unlocked, 2=held, 3=invalid (uncertain ownership; close only).
struct Lock, layout=c
	handle:      i64            // +0  OS fd/HANDLE for lifetime lock (-1 closed)
	meta_handle: i64            // +8  Darwin companion fd; same handle elsewhere (-1 closed)
	state:       u32            // +16 STATE_* value
	flags:       u32            // +20 reserved (0)
	_pad:        u64            // +24 reserved (0)
end
assert Lock.SIZE == 32
assert Lock.ALIGN == 8
assert Lock.handle == 0
assert Lock.meta_handle == 8
assert Lock.state == 16
assert Lock.flags == 20

// Snapshot of a held lock's published owner metadata.
struct LockHolder, layout=c
	pid:         u32            // +0  owner process ID
	label_len:   u32            // +4  bytes in label (0..63)
	acquired_ns: u64            // +8  UTC Unix epoch nanoseconds at acquisition
	label:       u8[64]         // +16 NUL-terminated, zero-padded
end
assert LockHolder.SIZE == 80
assert LockHolder.ALIGN == 8
assert LockHolder.pid == 0
assert LockHolder.label_len == 4
assert LockHolder.acquired_ns == 8
assert LockHolder.label == 16

// ---- On-Disk Layout & Constants ----
import "std/os/lock_format.asm" as wire

alias _LockMeta = wire.Record
LABEL_CAP = wire.LABEL_CAP
LABEL_MAX = wire.LABEL_MAX
MARKER_OFF = wire.MARKER_OFF
MARKER_LEN = wire.MARKER_LEN
META_OFF = wire.META_OFF
META_SIZE = wire.META_SIZE
META_MAGIC = wire.META_MAGIC
META_VERSION = wire.META_VERSION
POLL_NS = wire.POLL_NS
COMPANION_PATH_MAX = 1019 // Darwin companion suffix must fit PATH_MAX

// Linux fcntl OFD-write-lock descriptor (32 bytes on both Linux ABIs).
struct _Flock, layout=c
	l_type:   i16               // +0  F_WRLCK / F_UNLCK
	l_whence: i16               // +2  SEEK_SET
	_pad0:    u32               // +4
	l_start:  i64               // +8
	l_len:    i64               // +16
	l_pid:    i32               // +24 (unused for OFD locks)
	_pad1:    i32               // +28
end
assert _Flock.SIZE == 32

// ---- Public Contracts ----
// hydro: function open(lock: *Lock, path: *const u8): i64
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1136
	stack_net 0
end

// hydro: function try(lock: *Lock): i64
contract try
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 544
	stack_net 0
end

// hydro: function try_labeled(lock: *Lock, label: *const u8, label_len: usize): i64
contract try_labeled
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 544
	stack_net 0
end

// hydro: function acquire(lock: *Lock, timeout_ns: u64): i64
contract acquire
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 624
	stack_net 0
end

// hydro: function acquire_labeled(lock: *Lock, timeout_ns: u64, label: *const u8, label_len: usize): i64
contract acquire_labeled
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 624
	stack_net 0
end

// hydro: function release(lock: *Lock): i64
contract release
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 528
	stack_net 0
end

// hydro: function close(lock: *Lock): i64
contract close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 592
	stack_net 0
end

// hydro: function holder(lock: *Lock, info: *LockHolder): i64
contract holder
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 608
	stack_net 0
end

// ---- Private Contracts ----
contract _lock_try_impl
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 544
	stack_net 0
end

contract _lock_write_full
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 288
	stack_net 0
end

contract _lock_read_full
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 288
	stack_net 0
end

contract _lock_clear_meta
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 448
	stack_net 0
end

contract _lock_write_meta
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 464
	stack_net 0
end

contract _lock_os_open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1072
	stack_net 0
end

contract _lock_os_close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _lock_os_read_at
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 208
	stack_net 0
end

contract _lock_os_write_at
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 208
	stack_net 0
end

contract _lock_os_trylock
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 112
	stack_net 0
end

contract _lock_os_unlock
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 112
	stack_net 0
end

contract _lock_meta_sum
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 0
	stack_net 0
end

contract _lock_meta_valid
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

contract _lock_read_meta_valid
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 336
	stack_net 0
end

contract _lock_reserve_header
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 288
	stack_net 0
end

contract _lock_close_os_handles
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 176
	stack_net 0
end

contract _lock_os_probe
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 288
	stack_net 0
end

contract _lock_getpid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// ---- Implementation ----
region text, align=16
	emit_once os_fs.text
	emit_once os_time.text
if_abi linux
	emit_once os_proc.text
elseif_abi darwin
	emit_once os_proc.text
end

// ---- Shared Portable Logic ----

// _lock_meta_sum(meta) -> FNV-1a 32-bit checksum (checksum field bytes 20..23 treated as zero)
_lock_meta_sum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		if a0 == 0 then
			res = 0
			ret
		end
		movi @a1, 0x811c9dc5
		a2 = 0
		.ms_lp:
		if a2 == 20 then
			a2 = 24
		end
		if a2 >=u META_SIZE then
			goto .ms_done
		end
		t0 = a0
		t0 += a2
		t0 = mem8[t0]
		a1 ^= t0
		movi @t0, 16777619
		a1 *= t0
		a2 += 1
		goto .ms_lp
		.ms_done:
		movi @t0, 0xFFFFFFFF
		a1 &= t0
		res = a1
		ret
	end

// _lock_meta_valid(meta) -> 1 valid checksummed v2 record, else 0
_lock_meta_valid:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0
		if a0 == 0 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, align 16
			m0 = a0
			t0 = mem64[m0 + _LockMeta.magic]
			movi @t1, META_MAGIC
			if t0 ~= t1 then
				res = 0
				goto .mv_done
			end
			t0 = mem32[m0 + _LockMeta.version]
			if t0 ~= META_VERSION then
				res = 0
				goto .mv_done
			end
			t0 = mem32[m0 + _LockMeta.label_len]
			if t0 >u LABEL_MAX then
				res = 0
				goto .mv_done
			end
			t0 = mem32[m0 + _LockMeta.pid]
			if t0 == 0 then
				res = 0
				goto .mv_done
			end
			a0 = m0
			invoke _lock_meta_sum
			t0 = res
			t1 = mem32[m0 + _LockMeta.checksum]
			if t0 ~= t1 then
				res = 0
				goto .mv_done
			end
			res = 1
			.mv_done:
		end
		ret
	end

// _lock_read_meta_valid(handle, meta_ptr) -> 1 valid record, 0 EOF/IO/invalid
_lock_read_meta_valid:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0
		if a1 == 0 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, align 16
			m0 = a1
			a1 = m0
			a2 = META_SIZE
			a3 = META_OFF
			invoke _lock_read_full
			if res ~= 0 then
				res = 0
				goto .rmv_done
			end
			a0 = m0
			invoke _lock_meta_valid
			.rmv_done:
		end
		ret
	end

// _lock_reserve_header(lock) -> 0 or negative: ensure bytes 0..63 exist (write unused byte 63)
_lock_reserve_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, locals(sample: u8[8]), align 16
			m0 = a0
			m1 = mem64[m0 + Lock.handle]
			if m1 <s 0 then
				res = ERR_CLOSED
				goto .rh_done
			end
			addr_stack @a1, frame.sample
			a0 = 0
			mem8[a1] = a0
			a0 = m1
			addr_stack @a1, frame.sample
			a2 = 1
			a3 = 63
			invoke _lock_os_write_at
			if res ~= 1 then
				if res >=s 0 then
					res = ERR_IO
				end
			else
				res = 0
			end
			.rh_done:
		end
		ret
	end

// _lock_close_os_handles(lock) -> 0 or first close error; closes and clears both OS handles
_lock_close_os_handles:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			m0 = a0
			m1 = 0
			m2 = mem64[m0 + Lock.handle]
			m3 = mem64[m0 + Lock.meta_handle]
			if m2 >=s 0 then
				a0 = m2
				invoke _lock_os_close
				if res ~= 0 then
					m1 = res
				end
			end
			if m3 >=s 0 then
				if m3 ~= m2 then
					a0 = m3
					invoke _lock_os_close
					if m1 == 0 then
						m1 = res
					end
				end
			end
			t0 = -1
			mem64[m0 + Lock.handle] = t0
			mem64[m0 + Lock.meta_handle] = t0
			res = m1
		end
		ret
	end

// open(lock, path) -> 0 or negative
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		if a1 == 0 then
			res = ERR_INVAL
			ret
		end
		t0 = mem32[a0 + Lock.state]
		if t0 ~= STATE_CLOSED then
			res = ERR_STATE
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			m0 = a0
			m1 = a1
			t0 = -1
			mem64[m0 + Lock.handle] = t0
			mem64[m0 + Lock.meta_handle] = t0
			t0 = 0
			mem32[m0 + Lock.state] = t0:32
			mem32[m0 + Lock.flags] = t0:32
			mem64[m0 + Lock._pad] = t0

			a0 = m0
			a1 = m1
			invoke _lock_os_open
			if res ~= 0 then
				t0 = -1
				mem64[m0 + Lock.handle] = t0
				mem64[m0 + Lock.meta_handle] = t0
				goto .op_done
			end
			a0 = m0
			invoke _lock_reserve_header
			if res ~= 0 then
				m1 = res
				a0 = m0
				invoke _lock_close_os_handles
				t0 = 0
				mem32[m0 + Lock.state] = t0:32
				mem32[m0 + Lock.flags] = t0:32
				mem64[m0 + Lock._pad] = t0
				res = m1
				goto .op_done
			end
			t0 = STATE_OPEN
			mem32[m0 + Lock.state] = t0:32
			res = 0
			.op_done:
		end
		ret
	end

try:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a1 = 0
		a2 = 0
		tail_invoke _lock_try_impl
	end

try_labeled:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		tail_invoke _lock_try_impl
	end

acquire:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a2 = 0
		a3 = 0
		tail_invoke acquire_labeled
	end

// acquire_labeled(lock, timeout_ns, label, label_len) -> 0, 1 (busy/timeout), or negative
acquire_labeled:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		t0 = mem32[a0 + Lock.state]
		if t0 ~= STATE_OPEN then
			res = ERR_STATE
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			m0 = a0
			m1 = a1
			m2 = a2
			m3 = a3

			// First attempt (also the entire operation when timeout_ns == 0)
			a0 = m0
			a1 = m2
			a2 = m3
			invoke _lock_try_impl
			if res ~= BUSY then
				goto .x_al_done
			end
			if m1 == 0 then
				goto .x_al_done
			end

			invoke os_time.clock_monotonic_ns
			m4 = res
			m4 += m1
			if m4 <u res then
				m4 = -1
			end

			.x_al_repeat:
			invoke os_time.clock_monotonic_ns
			if res >=u m4 then
				res = BUSY
				goto .x_al_done
			end
			t0 = m4
			t0 -= res
			movi @t1, POLL_NS
			if t0 >u t1 then
				t0 = t1
			end
			a0 = t0
			invoke os_time.sleep_ns
			// Recheck deadline AFTER sleep and BEFORE any retry try_impl.
			invoke os_time.clock_monotonic_ns
			if res >=u m4 then
				res = BUSY
				goto .x_al_done
			end
			a0 = m0
			a1 = m2
			a2 = m3
			invoke _lock_try_impl
			if res == BUSY then
				goto .x_al_repeat
			end
			.x_al_done:
		end
		ret
	end

// _lock_try_impl(lock, label, label_len) -> 0 acquired, 1 busy, negative
_lock_try_impl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			m0 = a0
			m1 = a1
			m2 = a2
			m4 = 0
			t0 = mem32[m0 + Lock.state]
			if t0 ~= STATE_OPEN then
				res = ERR_STATE
				goto .x_ti_done
			end
			// Validate label contract explicitly; never truncate.
			if m1 == 0 then
				if m2 ~= 0 then
					res = ERR_INVAL
					goto .x_ti_done
				end
			else
				t0 = LABEL_MAX
				if m2 >u t0 then
					res = ERR_LABEL
					goto .x_ti_done
				end
			end
			m3 = mem64[m0 + Lock.handle]

			// 1. Acquire lifetime byte range (offset 0)
			a0 = m0
			a1 = 0
			a2 = 1
			invoke _lock_os_trylock
			if res ~= 0 then
				goto .x_ti_done
			end

			// 2. Clear stale payload while lifetime held and marker still free
			a0 = m3
			invoke _lock_clear_meta
			if res ~= 0 then
				m4 = res
				goto .x_ti_cleanup_lifetime
			end

			// 3. Acquire publication marker (offset 8) after stale payload is cleared
			a0 = m0
			a1 = MARKER_OFF
			a2 = MARKER_LEN
			invoke _lock_os_trylock
			if res ~= 0 then
				if res == BUSY then
					res = ERR_STATE
				end
				m4 = res
				goto .x_ti_cleanup_lifetime
			end

			// 4. Publish checksummed PID/label/timestamp payload
			a0 = m3
			a1 = m1
			a2 = m2
			invoke _lock_write_meta
			if res ~= 0 then
				m4 = res
				goto .x_ti_cleanup_marker
			end

			t0 = STATE_HELD
			mem32[m0 + Lock.state] = t0:32
			res = 0
			goto .x_ti_done

			.x_ti_cleanup_marker:
			a0 = m0
			a1 = MARKER_OFF
			a2 = MARKER_LEN
			invoke _lock_os_unlock
			if res ~= 0 then
				if m4 == 0 then
					m4 = res
				end
				t0 = STATE_INVALID
				mem32[m0 + Lock.state] = t0:32
			end
			a0 = m0
			a1 = 0
			a2 = 1
			invoke _lock_os_unlock
			if res ~= 0 then
				if m4 == 0 then
					m4 = res
				end
				t0 = STATE_INVALID
				mem32[m0 + Lock.state] = t0:32
			end
			res = m4
			goto .x_ti_done

			.x_ti_cleanup_lifetime:
			a0 = m0
			a1 = 0
			a2 = 1
			invoke _lock_os_unlock
			if res ~= 0 then
				if m4 == 0 then
					m4 = res
				end
				t0 = STATE_INVALID
				mem32[m0 + Lock.state] = t0:32
			end
			res = m4
			.x_ti_done:
		end
		ret
	end

// release(lock) -> 0 or first error; marks STATE_INVALID on uncertain unlock ownership
release:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			m0 = a0
			t0 = mem32[m0 + Lock.state]
			if t0 ~= STATE_HELD then
				res = ERR_STATE
				goto .x_rel_done
			end
			m1 = mem64[m0 + Lock.handle]
			m2 = 0
			m3 = 0

			// Clear payload BEFORE releasing marker/lifetime.
			a0 = m1
			invoke _lock_clear_meta
			if res ~= 0 then
				m2 = res
			end

			a0 = m0
			a1 = MARKER_OFF
			a2 = MARKER_LEN
			invoke _lock_os_unlock
			if res ~= 0 then
				if m2 == 0 then
					m2 = res
				end
				m3 = 1
			end

			a0 = m0
			a1 = 0
			a2 = 1
			invoke _lock_os_unlock
			if res ~= 0 then
				if m2 == 0 then
					m2 = res
				end
				m3 = 1
			end

			if m3 ~= 0 then
				t0 = STATE_INVALID
			else
				t0 = STATE_OPEN
			end
			mem32[m0 + Lock.state] = t0:32
			res = m2
			.x_rel_done:
		end
		ret
	end

// close(lock) -> 0 or first error (release error before close error); always invalidates handle
close:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			m0 = a0
			t0 = mem32[m0 + Lock.state]
			if t0 == STATE_CLOSED then
				t0 = -1
				mem64[m0 + Lock.handle] = t0
				mem64[m0 + Lock.meta_handle] = t0
				res = 0
				goto .x_cl_done
			end
			m1 = 0
			if t0 == STATE_HELD then
				a0 = m0
				invoke release
				if res ~= 0 then
					m1 = res
				end
			elseif t0 ~= STATE_OPEN then
				if t0 ~= STATE_INVALID then
					res = ERR_STATE
					goto .x_cl_done
				end
			end
			a0 = m0
			invoke _lock_close_os_handles
			if res ~= 0 then
				if m1 == 0 then
					m1 = res
				end
			end
			t0 = 0
			mem32[m0 + Lock.state] = t0:32
			mem32[m0 + Lock.flags] = t0:32
			mem64[m0 + Lock._pad] = t0
			res = m1
			.x_cl_done:
		end
		ret
	end

// holder(lock, info) -> 0 free, 1 held+known (stable checksummed record), 2 held+unknown, negative
holder:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		if a0 == 0 then
			res = ERR_INVAL
			ret
		end
		if a1 == 0 then
			res = ERR_INVAL
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(meta1: _LockMeta, meta2: _LockMeta), align 16
			m0 = a0
			m1 = a1
			m3 = mem32[m0 + Lock.state]
			if m3 == STATE_CLOSED then
				res = ERR_STATE
				goto .x_h_done
			end
			if m3 ~= STATE_OPEN then
				if m3 ~= STATE_HELD then
					res = ERR_STATE
					goto .x_h_done
				end
			end
			m2 = mem64[m0 + Lock.handle]

			// Zero caller's snapshot.
			a0 = 0
			t0 = 0
			while t0 <u LockHolder.SIZE do
				t1 = m1
				t1 += t0
				mem64[t1] = a0
				t0 += 8
			end

			if m3 == STATE_HELD then
				addr_stack @m4, frame.meta1
				a0 = m2
				a1 = m4
				invoke _lock_read_meta_valid
				if res ~= 1 then
					res = UNKNOWN
					goto .x_h_done
				end
				goto .x_h_fill
			end

			// Nonmutating probe: free -> report 0 without trusting stale payload.
			a0 = m0
			a1 = 0
			a2 = 1
			invoke _lock_os_probe
			if res == 0 then
				res = 0
				goto .x_h_done
			end
			if res ~= BUSY then
				goto .x_h_done
			end

			// Publication marker must also be held; otherwise initializing -> UNKNOWN.
			a0 = m0
			a1 = MARKER_OFF
			a2 = MARKER_LEN
			invoke _lock_os_probe
			if res == 0 then
				res = UNKNOWN
				goto .x_h_done
			end
			if res ~= BUSY then
				goto .x_h_done
			end

			// Read + validate record once.
			addr_stack @m4, frame.meta1
			a0 = m2
			a1 = m4
			invoke _lock_read_meta_valid
			if res ~= 1 then
				res = UNKNOWN
				goto .x_h_done
			end

			// Revalidate both markers are still held before accepting the record.
			a0 = m0
			a1 = 0
			a2 = 1
			invoke _lock_os_probe
			if res ~= BUSY then
				if res <s 0 then
					goto .x_h_done
				end
				res = UNKNOWN
				goto .x_h_done
			end
			a0 = m0
			a1 = MARKER_OFF
			a2 = MARKER_LEN
			invoke _lock_os_probe
			if res ~= BUSY then
				if res <s 0 then
					goto .x_h_done
				end
				res = UNKNOWN
				goto .x_h_done
			end

			// Read second copy and require byte-identical stable published record.
			addr_stack @m4, frame.meta2
			a0 = m2
			a1 = m4
			invoke _lock_read_meta_valid
			if res ~= 1 then
				res = UNKNOWN
				goto .x_h_done
			end
			addr_stack @a0, frame.meta1
			addr_stack @a1, frame.meta2
			a2 = 0
			.cmp_lp:
			if a2 >=u META_SIZE then
				goto .x_h_fill
			end
			t0 = a0
			t0 += a2
			t0 = mem8[t0]
			t1 = a1
			t1 += a2
			t1 = mem8[t1]
			if t0 ~= t1 then
				res = UNKNOWN
				goto .x_h_done
			end
			a2 += 1
			goto .cmp_lp

			.x_h_fill:
			// meta1 is valid (validated above); copy public fields
			addr_stack @m4, frame.meta1
			t0 = mem32[m4 + _LockMeta.pid]
			mem32[m1 + LockHolder.pid] = t0:32
			t0 = mem32[m4 + _LockMeta.label_len]
			mem32[m1 + LockHolder.label_len] = t0:32
			t0 = mem64[m4 + _LockMeta.acquired_ns]
			mem64[m1 + LockHolder.acquired_ns] = t0
			a0 = m4
			a0 += _LockMeta.label
			a1 = m1
			a1 += LockHolder.label
			t0 = 0
			while t0 <u LABEL_CAP do
				t1 = mem8[a0]
				mem8[a1] = t1
				a0 += 1
				a1 += 1
				t0 += 1
			end
			res = 1
			.x_h_done:
		end
		ret
	end

// _lock_write_full(handle, src, len, offset) -> 0 or negative
_lock_write_full:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			m0 = a0
			m1 = a1
			m2 = a2
			m3 = a3
			m4 = 0
			while m4 <u m2 do
				a0 = m0
				a1 = m1
				a1 += m4
				a2 = m2
				a2 -= m4
				a3 = m3
				a3 += m4
				invoke _lock_os_write_at
				if res <=s 0 then
					if res == 0 then
						res = ERR_IO
					end
					goto .x_wf_done
				end
				m4 += res
			end
			res = 0
			.x_wf_done:
		end
		ret
	end

// _lock_read_full(handle, dst, len, offset) -> 0 or negative
_lock_read_full:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			m0 = a0
			m1 = a1
			m2 = a2
			m3 = a3
			m4 = 0
			while m4 <u m2 do
				a0 = m0
				a1 = m1
				a1 += m4
				a2 = m2
				a2 -= m4
				a3 = m3
				a3 += m4
				invoke _lock_os_read_at
				if res <=s 0 then
					res = ERR_IO
					goto .x_rf_done
				end
				m4 += res
			end
			res = 0
			.x_rf_done:
		end
		ret
	end

// _lock_clear_meta(handle) -> 0 or negative
_lock_clear_meta:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(zeros: u8[META_SIZE]), align 16
			m0 = a0
			addr_stack @m1, frame.zeros
			a0 = 0
			t0 = 0
			while t0 <u META_SIZE do
				t1 = m1
				t1 += t0
				mem64[t1] = a0
				t0 += 8
			end
			a0 = m0
			a1 = m1
			a2 = META_SIZE
			a3 = META_OFF
			invoke _lock_write_full
		end
		ret
	end

// _lock_write_meta(handle, label, label_len) -> 0 or negative (never truncates)
_lock_write_meta:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(meta: _LockMeta), align 16
			m0 = a0
			m1 = a1
			m2 = a2
			m3 = 0
			if m1 == 0 then
				if m2 ~= 0 then
					res = ERR_INVAL
					goto .wm_done
				end
			else
				m3 = m2
				t0 = LABEL_MAX
				if m3 >u t0 then
					res = ERR_LABEL
					goto .wm_done
				end
			end
			addr_stack @m4, frame.meta

			// Zero metadata record
			a0 = 0
			t0 = 0
			while t0 <u _LockMeta.SIZE do
				t1 = m4
				t1 += t0
				mem64[t1] = a0
				t0 += 8
			end

			movi @t0, META_MAGIC
			mem64[m4 + _LockMeta.magic] = t0
			t0 = META_VERSION
			mem32[m4 + _LockMeta.version] = t0:32
			t0 = m3
			mem32[m4 + _LockMeta.label_len] = t0:32

			invoke _lock_getpid
			t0 = res
			mem32[m4 + _LockMeta.pid] = t0:32

			invoke os_time.clock_realtime_ns
			mem64[m4 + _LockMeta.acquired_ns] = res

			a0 = m4
			a0 += _LockMeta.label
			a1 = m1
			t0 = 0
			while t0 <u m3 do
				t1 = mem8[a1]
				mem8[a0] = t1
				a0 += 1
				a1 += 1
				t0 += 1
			end

			a0 = m4
			invoke _lock_meta_sum
			t0 = res
			mem32[m4 + _LockMeta.checksum] = t0:32

			a0 = m0
			a1 = m4
			a2 = META_SIZE
			a3 = META_OFF
			invoke _lock_write_full
			.wm_done:
		end
		ret
	end

// ---- Platform: Linux (OFD byte-range fcntl locks) ----
if_abi linux
	_LINUX_F_OFD_GETLK = 36
	_LINUX_F_OFD_SETLK = 37
	_LINUX_F_WRLCK     = 1
	_LINUX_F_UNLCK     = 2

	_lock_getpid:
		do
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_proc.getpid
			end
			ret
		end

	_lock_os_open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			let m0 @ abi.s0
			frame save abi.lr, abi.s0, align 16
				m0 = a0
				a0 = a1
				invoke os_fs.open_rw_create
				if res >=s 0 then
					mem64[m0 + Lock.handle] = res
					mem64[m0 + Lock.meta_handle] = res
					res = 0
				end
			end
			ret
		end

	_lock_os_close:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.close
			end
			ret
		end

	_lock_os_read_at:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.pread
			end
			ret
		end

	_lock_os_write_at:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.pwrite
			end
			ret
		end

	_lock_os_trylock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let m0 @ abi.s0, m1 @ abi.s1
			if a0 == 0 then
				res = ERR_INVAL
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, locals(fl: _Flock), align 16
				m1 = mem64[a0 + Lock.handle]
				if m1 <s 0 then
					res = ERR_CLOSED
					goto .x_ltl_done
				end
				addr_stack @m0, frame.fl
				t0 = 0
				mem64[m0 + 0] = t0
				mem64[m0 + 8] = t0
				mem64[m0 + 16] = t0
				mem64[m0 + 24] = t0
				mem64[m0 + _Flock.l_start] = a1
				mem64[m0 + _Flock.l_len] = a2
				t0 = _LINUX_F_WRLCK
				mem16[m0 + _Flock.l_type] = t0
				t0 = 0
				mem16[m0 + _Flock.l_whence] = t0
				repeat
					a0 = m1
					a1 = _LINUX_F_OFD_SETLK
					a2 = m0
					invoke os_proc.fcntl
					t1 = -4
				until res ~= t1
				if res == 0 then
					res = 0
					goto .x_ltl_done
				end
				t1 = -11
				if res == t1 then
					res = BUSY
					goto .x_ltl_done
				end
				t1 = -13
				if res == t1 then
					res = BUSY
				end
				.x_ltl_done:
			end
			ret
		end

	_lock_os_unlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let m0 @ abi.s0, m1 @ abi.s1
			if a0 == 0 then
				res = ERR_INVAL
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, locals(fl: _Flock), align 16
				m1 = mem64[a0 + Lock.handle]
				if m1 <s 0 then
					res = ERR_CLOSED
					goto .x_lul_done
				end
				addr_stack @m0, frame.fl
				t0 = 0
				mem64[m0 + 0] = t0
				mem64[m0 + 8] = t0
				mem64[m0 + 16] = t0
				mem64[m0 + 24] = t0
				mem64[m0 + _Flock.l_start] = a1
				mem64[m0 + _Flock.l_len] = a2
				t0 = _LINUX_F_UNLCK
				mem16[m0 + _Flock.l_type] = t0
				t0 = 0
				mem16[m0 + _Flock.l_whence] = t0
				repeat
					a0 = m1
					a1 = _LINUX_F_OFD_SETLK
					a2 = m0
					invoke os_proc.fcntl
					t1 = -4
				until res ~= t1
				.x_lul_done:
			end
			ret
		end
	_lock_os_probe:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let m0 @ abi.s0, m1 @ abi.s1
			if a0 == 0 then
				res = ERR_INVAL
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, locals(fl: _Flock), align 16
				m1 = mem64[a0 + Lock.handle]
				if m1 <s 0 then
					res = ERR_CLOSED
					goto .x_lpl_done
				end
				addr_stack @m0, frame.fl
				t0 = 0
				mem64[m0 + 0] = t0
				mem64[m0 + 8] = t0
				mem64[m0 + 16] = t0
				mem64[m0 + 24] = t0
				mem64[m0 + _Flock.l_start] = a1
				mem64[m0 + _Flock.l_len] = a2
				t0 = _LINUX_F_WRLCK
				mem16[m0 + _Flock.l_type] = t0
				t0 = 0
				mem16[m0 + _Flock.l_whence] = t0
				repeat
					a0 = m1
					a1 = _LINUX_F_OFD_GETLK
					a2 = m0
					invoke os_proc.fcntl
					t1 = -4
				until res ~= t1
				if res <s 0 then
					goto .x_lpl_done
				end
				t0 = mem16[m0 + _Flock.l_type]
				t1 = _LINUX_F_UNLCK
				if t0 == t1 then
					res = 0
				else
					res = BUSY
				end
				.x_lpl_done:
			end
			ret
		end

end

// ---- Platform: macOS (lifetime flock + companion "<path>.pub" marker flock) ----
if_abi darwin
	_LOCK_DAR_EWOULDBLOCK = 35
	_LOCK_DAR_LOCK_EX_NB  = 6
	_LOCK_DAR_LOCK_UN     = 8

	_lock_getpid:
		do
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_proc.getpid
			end
			ret
		end

	// Open main path for lifetime lock and independent companion "<path>.pub" for marker.
	// Returned descriptors inherit O_CLOEXEC from os_fs.open_rw_create.
	_lock_os_open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(companion: u8[1024]), align 16
				m0 = a0
				m1 = a1
				t0 = 0
				.x_dlen_lp:
				t1 = m1
				t1 += t0
				t1 = mem8[t1]
				if t1 == 0 then
					goto .x_dlen_done
				end
				t0 += 1
				t1 = COMPANION_PATH_MAX
				if t0 >u t1 then
					res = ERR_PATH
					goto .x_dopen_done
				end
				goto .x_dlen_lp
				.x_dlen_done:
				m2 = t0
				addr_stack @m3, frame.companion
				t0 = 0
				.x_dcp_lp:
				if t0 >=u m2 then
					goto .x_dcp_done
				end
				t1 = m1
				t1 += t0
				t1 = mem8[t1]
				a0 = m3
				a0 += t0
				mem8[a0] = t1
				t0 += 1
				goto .x_dcp_lp
				.x_dcp_done:
				a0 = m3
				a0 += m2
				t0 = 46
				mem8[a0] = t0
				t0 = 112
				mem8[a0 + 1] = t0
				t0 = 117
				mem8[a0 + 2] = t0
				t0 = 98
				mem8[a0 + 3] = t0
				t0 = 0
				mem8[a0 + 4] = t0
				a0 = m1
				invoke os_fs.open_rw_create
				if res <s 0 then
					goto .x_dopen_done
				end
				m4 = res
				a0 = m3
				invoke os_fs.open_rw_create
				if res <s 0 then
					m2 = res
					a0 = m4
					invoke os_fs.close
					res = m2
					goto .x_dopen_done
				end
				mem64[m0 + Lock.handle] = m4
				mem64[m0 + Lock.meta_handle] = res
				res = 0
				.x_dopen_done:
			end
			ret
		end

	_lock_os_close:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.close
			end
			ret
		end

	_lock_os_read_at:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.pread
			end
			ret
		end

	_lock_os_write_at:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.pwrite
			end
			ret
		end

	_lock_os_trylock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0
			let m0 @ abi.s0, m1 @ abi.s1
			if a0 == 0 then
				res = ERR_INVAL
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, align 16
				m0 = a0
				m1 = 0
				if a1 == 0 then
					m1 = mem64[m0 + Lock.handle]
				else
					m1 = mem64[m0 + Lock.meta_handle]
				end
				if m1 <s 0 then
					res = ERR_CLOSED
					goto .x_dtl_done
				end
				a0 = m1
				a1 = _LOCK_DAR_LOCK_EX_NB
				invoke os_fs.flock
				if res == 0 then
					res = 0
					goto .x_dtl_done
				end
				t0 = -_LOCK_DAR_EWOULDBLOCK
				if res == t0 then
					res = BUSY
				end
				.x_dtl_done:
			end
			ret
		end

	_lock_os_unlock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			let m0 @ abi.s0, m1 @ abi.s1
			if a0 == 0 then
				res = ERR_INVAL
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, align 16
				m0 = a0
				m1 = 0
				if a1 == 0 then
					m1 = mem64[m0 + Lock.handle]
				else
					m1 = mem64[m0 + Lock.meta_handle]
				end
				if m1 <s 0 then
					res = ERR_CLOSED
					goto .x_dul_done
				end
				a0 = m1
				a1 = _LOCK_DAR_LOCK_UN
				invoke os_fs.flock
				.x_dul_done:
			end
			ret
		end

	// Darwin has no nonmutating flock query; use transient try-flock+unlock on the
	// independent descriptor (main or companion) so the two files never self-conflict.
	_lock_os_probe:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0
			let m0 @ abi.s0, m1 @ abi.s1
			if a0 == 0 then
				res = ERR_INVAL
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, align 16
				m0 = a0
				m1 = 0
				if a1 == 0 then
					m1 = mem64[m0 + Lock.handle]
				else
					m1 = mem64[m0 + Lock.meta_handle]
				end
				if m1 <s 0 then
					res = ERR_CLOSED
					goto .x_dpl_done
				end
				a0 = m1
				a1 = _LOCK_DAR_LOCK_EX_NB
				invoke os_fs.flock
				if res == 0 then
					a0 = m1
					a1 = _LOCK_DAR_LOCK_UN
					invoke os_fs.flock
					goto .x_dpl_done
				end
				t0 = -_LOCK_DAR_EWOULDBLOCK
				if res == t0 then
					res = BUSY
				end
				.x_dpl_done:
			end
			ret
		end
end

// ---- Platform: Win64 (LockFileEx byte-range locks) ----
if_abi win64
	align 16
	_lock_getpid:
		if_arch aarch64
			tail [iat_GetCurrentProcessId] using x8
		elseif_arch x86_64
			frame outargs 32 align 16
				call [iat_GetCurrentProcessId] // advise:contract iat_GetCurrentProcessId
			end
			ret
		else
			assert 0
		end

	_lock_os_open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0
			let m0 @ abi.s0
			frame save abi.lr, abi.s0, align 16
				m0 = a0
				a0 = a1
				invoke os_fs.open_rw_create
				t0 = -1
				if res == t0 then
					res = ERR_IO
				else
					mem64[m0 + Lock.handle] = res
					mem64[m0 + Lock.meta_handle] = res
					res = 0
				end
			end
			ret
		end

	_lock_os_close:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.close
				if res == 0 then
					res = ERR_IO
				else
					res = 0
				end
			end
			ret
		end

	_lock_os_read_at:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.pread
				if res <s 0 then
					res = ERR_IO
				end
			end
			ret
		end

	_lock_os_write_at:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke os_fs.pwrite
				if res <s 0 then
					res = ERR_IO
				end
			end
			ret
		end

	// Nonmutating probe: Windows file locks are mandatory, so ReadFile fails with
	// ERROR_LOCK_VIOLATION when byte range is exclusive-locked. Header bytes 0..63
	// are always present (open reserves byte 63 without touching locked bytes/payload).
	_lock_os_probe:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			if a0 == 0 then
				res = ERR_INVAL
				ret
			end
			a0 = mem64[a0 + Lock.handle]
			if a0 <s 0 then
				res = ERR_CLOSED
				ret
			end
			// The lock file is synchronous. Read the marker directly so no
			// event cleanup can overwrite the distinguishing Win32 error.
			frame save abi.lr, outargs 48, locals(ov: w32.Overlapped, used: u32, sample: u8), align 16
				t0 = 0
				mem64[stack + frame.ov + w32.Overlapped.internal] = t0
				mem64[stack + frame.ov + w32.Overlapped.internal_high] = t0
				mem64[stack + frame.ov + w32.Overlapped.offset] = a1
				mem64[stack + frame.ov + w32.Overlapped.h_event] = t0
				addr_stack @a1, frame.sample
				a2 = 1
				addr_stack @a3, frame.used
				addr_stack @t0, frame.ov
				if_arch x86_64
					mov [rsp + 32], @t0
				elseif_arch aarch64
					mov x4, @t0
				end
				addr @t1, iat_ReadFile
				t1 = mem64[t1]
				invoke_ind @t1 // advise:contract iat_ReadFile
				if res:32 == 0 then
					addr @t1, iat_GetLastError
					t1 = mem64[t1]
					invoke_ind @t1 // advise:contract iat_GetLastError
					if res:32 == 33 then
						res = BUSY
					else
						res = ERR_IO
					end
				else
					res = OK
				end
			end
			ret
		end

	align 16
	_lock_os_trylock:
		if_arch aarch64
			frame save x29, x30, x19, x20, x21, locals(ov: w32.Overlapped) align 16
				cbz x0, .wlt_inval
				mov x19, x0
				mov x20, x1
				mov x21, x2
				ldr x0, [x19, Lock.handle]
				mov x9, -1
				cmp x0, x9
				b.eq .wlt_closed
				str xzr, [sp, frame.ov + 0]
				str xzr, [sp, frame.ov + 8]
				str xzr, [sp, frame.ov + 16]
				str xzr, [sp, frame.ov + 24]
				str w20, [sp, frame.ov + w32.Overlapped.offset]
				lsr x9, x20, 32
				str w9, [sp, frame.ov + w32.Overlapped.offset_high]
				mov w1, 3
				mov w2, 0
				mov w3, w21
				mov w4, 0
				add x5, sp, frame.ov
				call [iat_LockFileEx] using x8
				cbnz w0, .wlt_ok
				call [iat_GetLastError] using x8
				cmp w0, 33
				b.eq .wlt_busy
				mov x0, ERR_IO
				b .wlt_ret
			.wlt_busy:
				mov x0, BUSY
				b .wlt_ret
			.wlt_ok:
				mov x0, 0
				b .wlt_ret
			.wlt_inval:
				mov x0, ERR_INVAL
				b .wlt_ret
			.wlt_closed:
				mov x0, ERR_CLOSED
			.wlt_ret:
			end
			ret
		elseif_arch x86_64
			frame save rbx, r12, r13, outargs 48, locals(ov: w32.Overlapped) align 16
				test rcx, rcx
				jz .wlt_inval
				mov rbx, rcx
				mov r12, rdx
				mov r13, r8
				mov rcx, [rbx + Lock.handle]
				cmp rcx, -1
				je .wlt_closed
				mov qword [rsp + frame.ov + 0], 0
				mov qword [rsp + frame.ov + 8], 0
				mov qword [rsp + frame.ov + 16], 0
				mov qword [rsp + frame.ov + 24], 0
				mov [rsp + frame.ov + w32.Overlapped.offset], r12d
				mov rax, r12
				shr rax, 32
				mov [rsp + frame.ov + w32.Overlapped.offset_high], eax
				mov edx, 3
				xor r8d, r8d
				mov r9d, r13d
				mov dword [rsp + 32], 0
				lea rax, [rsp + frame.ov]
				mov [rsp + 40], rax
				call [iat_LockFileEx] // advise:contract iat_LockFileEx
				test eax, eax
				jnz .wlt_ok
				call [iat_GetLastError] // advise:contract iat_GetLastError
				cmp eax, 33
				je .wlt_busy
				mov rax, ERR_IO
				jmp .wlt_ret
			.wlt_busy:
				mov eax, BUSY
				jmp .wlt_ret
			.wlt_ok:
				xor eax, eax
				jmp .wlt_ret
			.wlt_inval:
				mov rax, ERR_INVAL
				jmp .wlt_ret
			.wlt_closed:
				mov rax, ERR_CLOSED
			.wlt_ret:
			end
			ret
		else
			assert 0
		end

		align 16
	_lock_os_unlock:
		if_arch aarch64
			frame save x29, x30, x19, x20, x21, locals(ov: w32.Overlapped) align 16
				cbz x0, .wlu_inval
				mov x19, x0
				mov x20, x1
				mov x21, x2
				ldr x0, [x19, Lock.handle]
				mov x9, -1
				cmp x0, x9
				b.eq .wlu_closed
				str xzr, [sp, frame.ov + 0]
				str xzr, [sp, frame.ov + 8]
				str xzr, [sp, frame.ov + 16]
				str xzr, [sp, frame.ov + 24]
				str w20, [sp, frame.ov + w32.Overlapped.offset]
				lsr x9, x20, 32
				str w9, [sp, frame.ov + w32.Overlapped.offset_high]
				mov w1, 0
				mov w2, w21
				mov w3, 0
				add x4, sp, frame.ov
				call [iat_UnlockFileEx] using x8
				cbnz w0, .wlu_ok
				mov x0, ERR_IO
				b .wlu_ret
			.wlu_ok:
				mov x0, 0
				b .wlu_ret
			.wlu_inval:
				mov x0, ERR_INVAL
				b .wlu_ret
			.wlu_closed:
				mov x0, ERR_CLOSED
			.wlu_ret:
			end
			ret
		elseif_arch x86_64
			frame save rbx, r12, r13, outargs 48, locals(ov: w32.Overlapped) align 16
				test rcx, rcx
				jz .wlu_inval
				mov rbx, rcx
				mov r12, rdx
				mov r13, r8
				mov rcx, [rbx + Lock.handle]
				cmp rcx, -1
				je .wlu_closed
				mov qword [rsp + frame.ov + 0], 0
				mov qword [rsp + frame.ov + 8], 0
				mov qword [rsp + frame.ov + 16], 0
				mov qword [rsp + frame.ov + 24], 0
				mov [rsp + frame.ov + w32.Overlapped.offset], r12d
				mov rax, r12
				shr rax, 32
				mov [rsp + frame.ov + w32.Overlapped.offset_high], eax
				xor edx, edx
				mov r8d, r13d
				xor r9d, r9d
				lea rax, [rsp + frame.ov]
				mov [rsp + 32], rax
				call [iat_UnlockFileEx] // advise:contract iat_UnlockFileEx
				test eax, eax
				jz .wlu_err
				xor eax, eax
				jmp .wlu_ret
			.wlu_err:
				mov rax, ERR_IO
				jmp .wlu_ret
			.wlu_inval:
				mov rax, ERR_INVAL
				jmp .wlu_ret
			.wlu_closed:
				mov rax, ERR_CLOSED
			.wlu_ret:
			end
			ret
		else
			assert 0
		end
end
end

if_abi win64
	contract iat_LockFileEx
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end
		contract iat_UnlockFileEx
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end
			contract iat_ReadFile
				callback
					inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs abi.ret0
					clobbers abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_GetLastError
					callback
						inputs    none
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_GetCurrentProcessId
						callback
							inputs    none
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						dll_import wlock, "KERNEL32.dll"
							ReadFile
							LockFileEx
							UnlockFileEx
							GetLastError
							GetCurrentProcessId
						end

						region iat, align=8
							emit_once os_fs.iat
							emit_once os_time.iat
							emit wlock_iat
						end

						region idt, align=4
							emit_once os_fs.idt
							emit_once os_time.idt
							emit wlock_idt
						end

						region rdata, align=8
							emit_once os_fs.rdata
							emit_once os_time.rdata
							emit wlock_rdata
						end
					end
