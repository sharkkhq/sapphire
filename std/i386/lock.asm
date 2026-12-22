// std/i386/lock.asm — Layer 2: Portable 32-bit OS-Backed Cross-Process Lock
// Targets: `sysv_x86` (cdecl PIC ELF) and `win32_x86` (cdecl COFF DLL/library).
//
// Same on-disk wire protocol as std/os/lock.asm so 32-bit and 64-bit holders
// interoperate on one lock file:
//   - bytes 0..0    : lifetime lock (held for the full ownership interval)
//   - bytes 8..8    : publication marker (held after clearing stale payload and while publishing)
//   - bytes 64..159 : 96-byte checksummed metadata payload (magic "SHAPLOK1", version 2)
//
// The operating system owns the exclusion lock, so a crashed or killed owner
// cannot leave a stale lock behind: kernel lock state is released automatically
// on process death. Lock files are never unlinked; leftover bytes are harmless
// and are cleared under the lock before every new holder publishes metadata.
//
// Holder diagnostics FIRST observe lifetime busy AND publication marker busy using
// nonmutating probes (Linux F_OFD_GETLK; Windows mandatory-lock read probe), then
// read + checksum-validate metadata twice and revalidate both markers to accept
// only a stable published record.
//
// Platform details:
//   - Linux (`sysv_x86`): i386 raw syscalls (open/pread64/pwrite64/fcntl/clock_gettime64),
//     F_OFD_SETLK / F_OFD_GETLK byte-range locks on the caller's file (single inode).
//   - Windows (`win32_x86`): KERNEL32 stdcall imports (CreateFileA/ReadFile/WriteFile,
//     LockFileEx/UnlockFileEx, QPC/QPF, GetSystemTimePreciseAsFileTime, Sleep) linked
//     through COFF import libraries. Diagnostics use nonmutating mandatory-lock reads.
//
// 32-bit C API (cdecl): 32-bit pointers, i32 results/error codes, u64 nanosecond budgets.
// `LockHolder` has the same offsets and 80-byte size as std/os/lock.asm; `Lock` uses
// 32-bit OS handles (fd/HANDLE) on i386.
//
// Emits 0 bytes on import. Caller emits `lock.text`.
// Public API:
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

// ---- Public Structs (caller-owned, 32-bit i386 layout) ----
// state: 0=closed, 1=open/unlocked, 2=held, 3=invalid (uncertain ownership; close only).
struct Lock, layout=c
	handle:      i32            // +0  OS fd/HANDLE for lifetime lock (-1 closed)
	meta_handle: i32            // +4  second OS handle (same handle on i386) (-1 closed)
	state:       u32            // +8  STATE_* value
	flags:       u32            // +12 reserved (0)
	_pad:        u32            // +16 reserved (0)
end
assert Lock.SIZE == 20
assert Lock.ALIGN == 4
assert Lock.handle == 0
assert Lock.meta_handle == 4
assert Lock.state == 8
assert Lock.flags == 12
assert Lock._pad == 16

// Snapshot of a held lock's published owner metadata (identical offsets/size to std/os/lock.asm).
struct LockHolder, layout=c
	pid:         u32            // +0  owner process ID
	label_len:   u32            // +4  bytes in label (0..63)
	acquired_ns: u64            // +8  UTC Unix epoch nanoseconds at acquisition
	label:       u8[64]         // +16 NUL-terminated, zero-padded
end
assert LockHolder.SIZE == 80
assert LockHolder.pid == 0
assert LockHolder.label_len == 4
assert LockHolder.acquired_ns == 8
assert LockHolder.label == 16
if_abi sysv_x86
	assert LockHolder.ALIGN == 4
elseif_abi win32_x86
	assert LockHolder.ALIGN == 8
end

// ---- On-Disk Layout & Constants (wire-identical to std/os/lock.asm) ----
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
META_MAGIC_LO = META_MAGIC & 0xffffffff
META_MAGIC_HI = META_MAGIC >> 32
_WIN_EPOCH_LO = 0xd53e8000              // 116444736000000000 low dword
_WIN_EPOCH_HI = 0x019db1de              // 116444736000000000 high dword

// Linux i386 `struct flock64` (24 bytes) for fcntl64 F_OFD_* locks.
struct _Flock64
	l_type:     i16             // +0  F_WRLCK / F_UNLCK
	l_whence:   i16             // +2  SEEK_SET
	l_start_lo: u32             // +4
	l_start_hi: u32             // +8
	l_len_lo:   u32             // +12
	l_len_hi:   u32             // +16
	l_pid:      i32             // +20
end
assert _Flock64.SIZE == 24
assert _Flock64.l_type == 0
assert _Flock64.l_whence == 2
assert _Flock64.l_start_lo == 4
assert _Flock64.l_start_hi == 8
assert _Flock64.l_len_lo == 12
assert _Flock64.l_len_hi == 16
assert _Flock64.l_pid == 20

// Win32 i386 OVERLAPPED (20 bytes).
struct _Overlapped32, layout=c
	internal:      u32          // +0
	internal_high: u32          // +4
	offset:        u32          // +8
	offset_high:   u32          // +12
	h_event:       u32          // +16
end
assert _Overlapped32.SIZE == 20
assert _Overlapped32.offset == 8
assert _Overlapped32.h_event == 16

// ---- Public Contracts ----
// hydro: function open(lock: *Lock, path: *const u8): i32
contract open
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 164
	stack_net 0
end

// hydro: function try(lock: *Lock): i32
contract try
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

// hydro: function try_labeled(lock: *Lock, label: *const u8, label_len: usize): i32
contract try_labeled
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 420
	stack_net 0
end

// hydro: function acquire(lock: *Lock, timeout_ns: u64): i32
contract acquire
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 508
	stack_net 0
end

// hydro: function acquire_labeled(lock: *Lock, timeout_ns: u64, label: *const u8, label_len: usize): i32
contract acquire_labeled
	stack_args 20
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function release(lock: *Lock): i32
contract release
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 308
	stack_net 0
end

// hydro: function close(lock: *Lock): i32
contract close
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 344
	stack_net 0
end

// hydro: function holder(lock: *Lock, info: *LockHolder): i32
contract holder
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 424
	stack_net 0
end

// ---- Private Contracts ----
contract _meta_sum
	internal
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _meta_valid
	internal
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _read_meta_valid
	internal
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 172
	stack_net 0
end

contract _write_full
	internal
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _read_full
	internal
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _clear_meta
	internal
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 268
	stack_net 0
end

contract _write_meta
	internal
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _reserve_header
	internal
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 124
	stack_net 0
end

contract _close_os_handles
	internal
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _try_impl
	internal
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _getpid
	internal
	stack_args 0
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 20
	stack_net 0
end

contract _os_open
	internal
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _os_close
	internal
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 24
	stack_net 0
end

contract _os_read_at
	internal
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 72
	stack_net 0
end

contract _os_write_at
	internal
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 72
	stack_net 0
end

contract _os_trylock
	internal
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 76
	stack_net 0
end

contract _os_unlock
	internal
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 72
	stack_net 0
end

contract _os_probe
	internal
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 120
	stack_net 0
end

contract _clock_monotonic_ns
	internal
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 180
	stack_net 0
end

contract _clock_realtime_ns
	internal
	stack_args 0
	outputs eax, edx
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _sleep_ns
	internal
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

if_abi linux
	contract _clock_gettime64_ns
		internal
		stack_args 8
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end
end

contract _mul_u64_u32
	internal
	stack_args 12
	outputs eax, edx
	clobbers abi.volatile_gp, flags
	stack_max 24
	stack_net 0
end

contract _udiv64_32
	internal
	stack_args 16
	outputs eax, edx
	clobbers abi.volatile_gp, flags
	stack_max 24
	stack_net 0
end

contract _udiv64_64
	internal
	stack_args 20
	outputs eax, edx
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end


// ---- Implementation ----
region text, align=16

// ---- Shared Portable Protocol Logic (raw i386 cdecl helpers) ----

// _meta_sum(meta) -> FNV-1a 32-bit checksum (bytes 20..23 skipped, matching std/os/lock.asm)
_meta_sum:
	mov eax, [esp + 4]
	test eax, eax
	jz .zero
	mov ecx, 0x811c9dc5
	xor edx, edx
.lp:
	cmp edx, 20
	jne .chk
	mov edx, 24
.chk:
	cmp edx, META_SIZE
	jae .done
	mov eax, [esp + 4]
	add eax, edx
	movzx eax, byte [eax]
	xor ecx, eax
	mov eax, 16777619
	imul ecx, eax
	inc edx
	jmp .lp
.done:
	mov eax, ecx
	ret
.zero:
	xor eax, eax
	ret

	// _meta_valid(meta) -> 1 valid checksummed v2 record, else 0
_meta_valid:
	push ebp
	mov ebp, esp
	push ebx
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .bad
	cmp dword [ebx + _LockMeta.magic], META_MAGIC_LO
	jne .bad
	cmp dword [ebx + _LockMeta.magic + 4], META_MAGIC_HI
	jne .bad
	cmp dword [ebx + _LockMeta.version], META_VERSION
	jne .bad
	cmp dword [ebx + _LockMeta.label_len], LABEL_MAX
	ja .bad
	cmp dword [ebx + _LockMeta.pid], 0
	je .bad
	push ebx
	call _meta_sum
	add esp, 4
	cmp eax, [ebx + _LockMeta.checksum]
	jne .bad
	mov eax, 1
	jmp .done
.bad:
	xor eax, eax
.done:
	pop ebx
	pop ebp
	ret

	// _read_meta_valid(handle, meta_ptr) -> 1 valid record, 0 EOF/IO/invalid
_read_meta_valid:
	push ebp
	mov ebp, esp
	push ebx
	mov ebx, [ebp + 12]
	test ebx, ebx
	jz .bad
	push META_OFF
	push META_SIZE
	push ebx
	push dword [ebp + 8]
	call _read_full
	add esp, 16
	test eax, eax
	jnz .bad
	push ebx
	call _meta_valid
	add esp, 4
	jmp .done
.bad:
	xor eax, eax
.done:
	pop ebx
	pop ebp
	ret

	// _reserve_header(lock) -> 0 or negative: ensure bytes 0..63 exist (write unused byte 63)
_reserve_header:
	push ebp
	mov ebp, esp
	push ebx
	sub esp, 8
	mov eax, [ebp + 8]
	test eax, eax
	jz .inval
	mov ebx, [eax + Lock.handle]
	cmp ebx, -1
	je .closed
	mov byte [ebp - 8], 0
	push 63
	push 1
	lea eax, [ebp - 8]
	push eax
	push ebx
	call _os_write_at
	add esp, 16
	cmp eax, 1
	je .ok
	test eax, eax
	js .done
	mov eax, ERR_IO
	jmp .done
.ok:
	xor eax, eax
	jmp .done
.inval:
	mov eax, ERR_INVAL
	jmp .done
.closed:
	mov eax, ERR_CLOSED
.done:
	add esp, 8
	pop ebx
	pop ebp
	ret

	// _close_os_handles(lock) -> 0 or first close error; closes and clears both OS handles
_close_os_handles:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .inval
	xor esi, esi
	mov edi, [ebx + Lock.handle]
	cmp edi, -1
	je .second
	push edi
	call _os_close
	add esp, 4
	test eax, eax
	jz .second
	mov esi, eax
.second:
	mov edi, [ebx + Lock.meta_handle]
	cmp edi, -1
	je .clear
	cmp edi, [ebx + Lock.handle]
	je .clear
	push edi
	call _os_close
	add esp, 4
	test esi, esi
	jnz .clear
	mov esi, eax
.clear:
	mov dword [ebx + Lock.handle], -1
	mov dword [ebx + Lock.meta_handle], -1
	mov eax, esi
	jmp .done
.inval:
	mov eax, ERR_INVAL
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// open(lock, path) -> 0 or negative
open:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov esi, [ebp + 8]
	mov edi, [ebp + 12]
	test esi, esi
	jz .inval
	test edi, edi
	jz .inval
	cmp dword [esi + Lock.state], STATE_CLOSED
	jne .state
	mov dword [esi + Lock.handle], -1
	mov dword [esi + Lock.meta_handle], -1
	mov dword [esi + Lock.state], 0
	mov dword [esi + Lock.flags], 0
	mov dword [esi + Lock._pad], 0
	push edi
	push esi
	call _os_open
	add esp, 8
	test eax, eax
	jz .opened
	mov dword [esi + Lock.handle], -1
	mov dword [esi + Lock.meta_handle], -1
	jmp .done
.opened:
	push esi
	call _reserve_header
	add esp, 4
	test eax, eax
	jz .success
	mov ebx, eax
	push esi
	call _close_os_handles
	add esp, 4
	mov dword [esi + Lock.state], 0
	mov dword [esi + Lock.flags], 0
	mov dword [esi + Lock._pad], 0
	mov eax, ebx
	jmp .done
.success:
	mov dword [esi + Lock.state], STATE_OPEN
	xor eax, eax
	jmp .done
.inval:
	mov eax, ERR_INVAL
	jmp .done
.state:
	mov eax, ERR_STATE
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

try:
	push 0
	push 0
	push dword [esp + 12]
	call _try_impl
	add esp, 12
	ret

try_labeled:
	push ebp
	mov ebp, esp
	mov eax, [ebp + 16]
	push eax
	mov eax, [ebp + 12]
	push eax
	mov eax, [ebp + 8]
	push eax
	call _try_impl
	add esp, 12
	pop ebp
	ret

acquire:
	push ebp
	mov ebp, esp
	push 0
	push 0
	mov eax, [ebp + 16]
	push eax
	mov eax, [ebp + 12]
	push eax
	mov eax, [ebp + 8]
	push eax
	call acquire_labeled
	add esp, 20
	pop ebp
	ret

	// acquire_labeled(lock, timeout_ns, label, label_len) -> 0, 1 (busy/timeout), or negative
acquire_labeled:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 40
	mov esi, [ebp + 8]
	test esi, esi
	jz .inval
	cmp dword [esi + Lock.state], STATE_OPEN
	jne .state
	mov eax, [ebp + 12]
	mov [ebp - 24], eax
	mov eax, [ebp + 16]
	mov [ebp - 28], eax
	mov eax, [ebp + 20]
	mov [ebp - 32], eax
	mov eax, [ebp + 24]
	mov [ebp - 36], eax
	// First attempt (also the entire operation when timeout_ns == 0)
	push dword [ebp - 36]
	push dword [ebp - 32]
	push esi
	call _try_impl
	add esp, 12
	cmp eax, BUSY
	jne .done
	mov ecx, [ebp - 24]
	or ecx, [ebp - 28]
	jz .done
	// deadline = monotonic_now + timeout_ns (saturate on unsigned overflow to UINT64_MAX)
	lea eax, [ebp - 52]
	push eax
	call _clock_monotonic_ns
	add esp, 4
	test eax, eax
	jnz .done
	mov eax, [ebp - 52]
	mov edx, [ebp - 48]
	add eax, [ebp - 24]
	adc edx, [ebp - 28]
	jnc .no_ovf
	mov eax, -1
	mov edx, -1
.no_ovf:
	mov [ebp - 16], eax
	mov [ebp - 20], edx
.repeat:
	lea eax, [ebp - 52]
	push eax
	call _clock_monotonic_ns
	add esp, 4
	test eax, eax
	jnz .done
	mov eax, [ebp - 52]
	mov edx, [ebp - 48]
	cmp edx, [ebp - 20]
	ja .timeout
	jb .check_rem
	cmp eax, [ebp - 16]
	jae .timeout
.check_rem:
	mov ecx, [ebp - 16]
	mov ebx, [ebp - 20]
	sub ecx, eax
	sbb ebx, edx
	mov [ebp - 40], ecx
	mov [ebp - 44], ebx
	test ebx, ebx
	jnz .cap
	cmp ecx, POLL_NS
	jbe .sleep
.cap:
	mov dword [ebp - 40], POLL_NS
	mov dword [ebp - 44], 0
.sleep:
	mov eax, [ebp - 44]
	push eax
	mov eax, [ebp - 40]
	push eax
	call _sleep_ns
	add esp, 8
	// Recheck deadline AFTER sleep and BEFORE any retry try_impl.
	lea eax, [ebp - 52]
	push eax
	call _clock_monotonic_ns
	add esp, 4
	test eax, eax
	jnz .done
	mov eax, [ebp - 52]
	mov edx, [ebp - 48]
	cmp edx, [ebp - 20]
	ja .timeout
	jb .retry
	cmp eax, [ebp - 16]
	jae .timeout
.retry:
	push dword [ebp - 36]
	push dword [ebp - 32]
	push esi
	call _try_impl
	add esp, 12
	cmp eax, BUSY
	je .repeat
	jmp .done
.timeout:
	mov eax, BUSY
	jmp .done
.inval:
	mov eax, ERR_INVAL
	jmp .done
.state:
	mov eax, ERR_STATE
.done:
	add esp, 40
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// _try_impl(lock, label, label_len) -> 0 acquired, 1 busy, negative
_try_impl:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 16
	mov esi, [ebp + 8]
	test esi, esi
	jz .inval
	cmp dword [esi + Lock.state], STATE_OPEN
	jne .state
	mov edi, [ebp + 12]
	mov eax, [ebp + 16]
	mov [ebp - 16], eax
	test edi, edi
	jnz .have_label
	test eax, eax
	jnz .inval
	jmp .label_ok
.have_label:
	cmp eax, LABEL_MAX
	ja .label
.label_ok:
	mov eax, [esi + Lock.handle]
	mov [ebp - 20], eax
	// 1. Acquire lifetime byte range (offset 0)
	push 1
	push 0
	push esi
	call _os_trylock
	add esp, 12
	test eax, eax
	jnz .done
	// 2. Clear stale payload while lifetime held and marker still free
	push dword [ebp - 20]
	call _clear_meta
	add esp, 4
	test eax, eax
	jz .clear_ok
	mov [ebp - 24], eax
	jmp .cleanup_life
.clear_ok:
	// 3. Acquire publication marker (offset 8) after stale payload is cleared
	push MARKER_LEN
	push MARKER_OFF
	push esi
	call _os_trylock
	add esp, 12
	test eax, eax
	jz .marker_ok
	cmp eax, BUSY
	jne .marker_err
	mov eax, ERR_STATE
.marker_err:
	mov [ebp - 24], eax
	jmp .cleanup_life
.marker_ok:
	// 4. Publish checksummed PID/label/timestamp payload
	push dword [ebp - 16]
	push edi
	push dword [ebp - 20]
	call _write_meta
	add esp, 12
	test eax, eax
	jz .held
	mov [ebp - 24], eax
	jmp .cleanup_marker
.held:
	mov dword [esi + Lock.state], STATE_HELD
	xor eax, eax
	jmp .done
.cleanup_marker:
	push MARKER_LEN
	push MARKER_OFF
	push esi
	call _os_unlock
	add esp, 12
	test eax, eax
	jz .cm_life
	cmp dword [ebp - 24], 0
	jne .cm_inv
	mov [ebp - 24], eax
.cm_inv:
	mov dword [esi + Lock.state], STATE_INVALID
.cm_life:
	push 1
	push 0
	push esi
	call _os_unlock
	add esp, 12
	test eax, eax
	jz .cm_done
	cmp dword [ebp - 24], 0
	jne .cm_inv2
	mov [ebp - 24], eax
.cm_inv2:
	mov dword [esi + Lock.state], STATE_INVALID
.cm_done:
	mov eax, [ebp - 24]
	jmp .done
.cleanup_life:
	push 1
	push 0
	push esi
	call _os_unlock
	add esp, 12
	test eax, eax
	jz .cl_done
	cmp dword [ebp - 24], 0
	jne .cl_inv
	mov [ebp - 24], eax
.cl_inv:
	mov dword [esi + Lock.state], STATE_INVALID
.cl_done:
	mov eax, [ebp - 24]
	jmp .done
.inval:
	mov eax, ERR_INVAL
	jmp .done
.label:
	mov eax, ERR_LABEL
	jmp .done
.state:
	mov eax, ERR_STATE
.done:
	add esp, 16
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// release(lock) -> 0 or first error; marks STATE_INVALID on uncertain unlock ownership
release:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .inval
	cmp dword [ebx + Lock.state], STATE_HELD
	jne .state
	xor esi, esi
	xor edi, edi
	push dword [ebx + Lock.handle]
	call _clear_meta
	add esp, 4
	test eax, eax
	jz .unlock_marker
	mov esi, eax
.unlock_marker:
	push MARKER_LEN
	push MARKER_OFF
	push ebx
	call _os_unlock
	add esp, 12
	test eax, eax
	jz .unlock_life
	test esi, esi
	jnz .mark_invalid
	mov esi, eax
.mark_invalid:
	mov edi, 1
.unlock_life:
	push 1
	push 0
	push ebx
	call _os_unlock
	add esp, 12
	test eax, eax
	jz .set_state
	test esi, esi
	jnz .mark_invalid2
	mov esi, eax
.mark_invalid2:
	mov edi, 1
.set_state:
	test edi, edi
	jnz .invalid
	mov dword [ebx + Lock.state], STATE_OPEN
	jmp .ret_err
.invalid:
	mov dword [ebx + Lock.state], STATE_INVALID
.ret_err:
	mov eax, esi
	jmp .done
.inval:
	mov eax, ERR_INVAL
	jmp .done
.state:
	mov eax, ERR_STATE
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// close(lock) -> 0 or first error (release error before close error); always invalidates handle
close:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .inval
	mov eax, [ebx + Lock.state]
	cmp eax, STATE_CLOSED
	jne .not_closed
	mov dword [ebx + Lock.handle], -1
	mov dword [ebx + Lock.meta_handle], -1
	xor eax, eax
	jmp .done
.not_closed:
	xor esi, esi
	cmp eax, STATE_HELD
	jne .other_state
	push ebx
	call release
	add esp, 4
	test eax, eax
	jz .close_handles
	mov esi, eax
	jmp .close_handles
.other_state:
	cmp eax, STATE_OPEN
	je .close_handles
	cmp eax, STATE_INVALID
	je .close_handles
	mov eax, ERR_STATE
	jmp .done
.close_handles:
	push ebx
	call _close_os_handles
	add esp, 4
	test eax, eax
	jz .cleared
	test esi, esi
	jnz .cleared
	mov esi, eax
.cleared:
	mov dword [ebx + Lock.state], 0
	mov dword [ebx + Lock.flags], 0
	mov dword [ebx + Lock._pad], 0
	mov eax, esi
	jmp .done
.inval:
	mov eax, ERR_INVAL
.done:
	pop esi
	pop ebx
	pop ebp
	ret

	// holder(lock, info) -> 0 free, 1 held+known, 2 held+unknown, negative
holder:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 208
	mov esi, [ebp + 8]
	mov edi, [ebp + 12]
	test esi, esi
	jz .inval
	test edi, edi
	jz .inval
	mov eax, [esi + Lock.state]
	cmp eax, STATE_CLOSED
	je .state
	cmp eax, STATE_OPEN
	je .state_ok
	cmp eax, STATE_HELD
	jne .state
.state_ok:
	mov [ebp - 16], eax
	mov ebx, [esi + Lock.handle]
	// Zero caller's snapshot.
	mov ecx, edi
	mov edx, 20
.z_lp:
	mov dword [ecx], 0
	add ecx, 4
	dec edx
	jnz .z_lp
	cmp dword [ebp - 16], STATE_HELD
	jne .probe_path
	lea eax, [ebp - 112]
	push eax
	push ebx
	call _read_meta_valid
	add esp, 8
	cmp eax, 1
	je .fill
	mov eax, UNKNOWN
	jmp .done
.probe_path:
	// Nonmutating probe: free -> report 0 without trusting stale payload.
	push 1
	push 0
	push esi
	call _os_probe
	add esp, 12
	test eax, eax
	jz .done
	cmp eax, BUSY
	jne .done
	// Publication marker must also be held; otherwise initializing -> UNKNOWN.
	push MARKER_LEN
	push MARKER_OFF
	push esi
	call _os_probe
	add esp, 12
	test eax, eax
	jz .unknown
	cmp eax, BUSY
	jne .done
	// Read + validate record once.
	lea eax, [ebp - 112]
	push eax
	push ebx
	call _read_meta_valid
	add esp, 8
	cmp eax, 1
	jne .unknown
	// Revalidate both markers are still held before accepting the record.
	push 1
	push 0
	push esi
	call _os_probe
	add esp, 12
	cmp eax, BUSY
	je .reval_marker
	test eax, eax
	js .done
	jmp .unknown
.reval_marker:
	push MARKER_LEN
	push MARKER_OFF
	push esi
	call _os_probe
	add esp, 12
	cmp eax, BUSY
	je .read_meta2
	test eax, eax
	js .done
	jmp .unknown
.read_meta2:
	lea eax, [ebp - 208]
	push eax
	push ebx
	call _read_meta_valid
	add esp, 8
	cmp eax, 1
	jne .unknown
	// Require byte-identical stable published record.
	lea ecx, [ebp - 112]
	lea eax, [ebp - 208]
	mov edx, 24
.cmp_lp:
	mov ebx, [ecx]
	cmp ebx, [eax]
	jne .unknown
	add ecx, 4
	add eax, 4
	dec edx
	jnz .cmp_lp
.fill:
	lea ecx, [ebp - 112]
	mov eax, [ecx + _LockMeta.pid]
	mov [edi + LockHolder.pid], eax
	mov eax, [ecx + _LockMeta.label_len]
	mov [edi + LockHolder.label_len], eax
	mov eax, [ecx + _LockMeta.acquired_ns]
	mov [edi + LockHolder.acquired_ns], eax
	mov eax, [ecx + _LockMeta.acquired_ns + 4]
	mov [edi + LockHolder.acquired_ns + 4], eax
	add ecx, _LockMeta.label
	mov eax, edi
	add eax, LockHolder.label
	mov edx, 16
.cp_lp:
	mov ebx, [ecx]
	mov [eax], ebx
	add ecx, 4
	add eax, 4
	dec edx
	jnz .cp_lp
	mov eax, 1
	jmp .done
.unknown:
	mov eax, UNKNOWN
	jmp .done
.inval:
	mov eax, ERR_INVAL
	jmp .done
.state:
	mov eax, ERR_STATE
.done:
	add esp, 208
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// _write_full(handle, src, len, offset) -> 0 or negative
_write_full:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 4
	mov ebx, [ebp + 8]
	mov esi, [ebp + 12]
	mov edi, [ebp + 16]
	mov dword [ebp - 16], 0
.wf_lp:
	mov eax, [ebp - 16]
	cmp eax, edi
	jae .wf_ok
	mov ecx, [ebp + 20]
	add ecx, eax
	push ecx
	mov ecx, edi
	sub ecx, eax
	push ecx
	mov ecx, esi
	add ecx, eax
	push ecx
	push ebx
	call _os_write_at
	add esp, 16
	test eax, eax
	jle .wf_err
	add [ebp - 16], eax
	jmp .wf_lp
.wf_err:
	jnz .wf_done
	mov eax, ERR_IO
	jmp .wf_done
.wf_ok:
	xor eax, eax
.wf_done:
	add esp, 4
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// _read_full(handle, dst, len, offset) -> 0 or negative
_read_full:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 4
	mov ebx, [ebp + 8]
	mov esi, [ebp + 12]
	mov edi, [ebp + 16]
	mov dword [ebp - 16], 0
.rf_lp:
	mov eax, [ebp - 16]
	cmp eax, edi
	jae .rf_ok
	mov ecx, [ebp + 20]
	add ecx, eax
	push ecx
	mov ecx, edi
	sub ecx, eax
	push ecx
	mov ecx, esi
	add ecx, eax
	push ecx
	push ebx
	call _os_read_at
	add esp, 16
	test eax, eax
	jle .rf_err
	add [ebp - 16], eax
	jmp .rf_lp
.rf_err:
	mov eax, ERR_IO
	jmp .rf_done
.rf_ok:
	xor eax, eax
.rf_done:
	add esp, 4
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// _clear_meta(handle) -> 0 or negative
_clear_meta:
	push ebp
	mov ebp, esp
	push ebx
	sub esp, 96
	mov ebx, [ebp + 8]
	lea eax, [ebp - 100]
	mov ecx, eax
	mov edx, 24
.z_lp:
	mov dword [ecx], 0
	add ecx, 4
	dec edx
	jnz .z_lp
	push META_OFF
	push META_SIZE
	push eax
	push ebx
	call _write_full
	add esp, 16
	add esp, 96
	pop ebx
	pop ebp
	ret

	// _write_meta(handle, label, label_len) -> 0 or negative (never truncates)
_write_meta:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 96
	mov ebx, [ebp + 8]
	mov esi, [ebp + 12]
	mov edi, [ebp + 16]
	test esi, esi
	jnz .have_label
	test edi, edi
	jnz .inval
	jmp .label_ok
.have_label:
	cmp edi, LABEL_MAX
	ja .label
.label_ok:
	lea eax, [ebp - 108]
	mov ecx, eax
	mov edx, 24
.z_lp:
	mov dword [ecx], 0
	add ecx, 4
	dec edx
	jnz .z_lp
	mov dword [ebp - 108 + _LockMeta.magic], META_MAGIC_LO
	mov dword [ebp - 108 + _LockMeta.magic + 4], META_MAGIC_HI
	mov dword [ebp - 108 + _LockMeta.version], META_VERSION
	mov eax, edi
	mov [ebp - 108 + _LockMeta.label_len], eax
	call _getpid
	mov [ebp - 108 + _LockMeta.pid], eax
	call _clock_realtime_ns
	mov [ebp - 108 + _LockMeta.acquired_ns], eax
	mov [ebp - 108 + _LockMeta.acquired_ns + 4], edx
	lea ecx, [ebp - 108]
	add ecx, _LockMeta.label
	mov edx, edi
	test edx, edx
	jz .copy_done
.copy_lp:
	movzx eax, byte [esi]
	mov byte [ecx], al
	inc esi
	inc ecx
	dec edx
	jnz .copy_lp
.copy_done:
	lea eax, [ebp - 108]
	push eax
	call _meta_sum
	add esp, 4
	mov [ebp - 108 + _LockMeta.checksum], eax
	push META_OFF
	push META_SIZE
	lea eax, [ebp - 108]
	push eax
	push ebx
	call _write_full
	add esp, 16
	jmp .done
.inval:
	mov eax, ERR_INVAL
	jmp .done
.label:
	mov eax, ERR_LABEL
.done:
	add esp, 96
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// ---- Platform: Linux sysv_x86 (i386 syscalls, PIC ELF) ----
	if_abi sysv_x86
		_SYS_PREAD64      = 180
		_SYS_PWRITE64     = 181
		_SYS_FCNTL        = 221
		_SYS_CLOCK_GETTIME64 = 403
		_SYS_NANOSLEEP    = 162
		_SYS_OPEN         = 5
		_SYS_CLOSE        = 6
		_SYS_GETPID       = 20
		_F_OFD_GETLK      = 36
		_F_OFD_SETLK      = 37
		_F_WRLCK          = 1
		_F_UNLCK          = 2
		_O_RDWR_CREAT_CLOEXEC = 0x80042
		_MODE_0644        = 0x1a4
		_CLOCK_REALTIME   = 0
		_CLOCK_MONOTONIC  = 1

	_getpid:
		mov eax, _SYS_GETPID
		int 0x80
		ret

	_os_open:
		push ebp
		mov ebp, esp
		push ebx
		mov ebx, [ebp + 12]
		mov eax, _SYS_OPEN
		mov ecx, _O_RDWR_CREAT_CLOEXEC
		mov edx, _MODE_0644
		int 0x80
		test eax, eax
		js .done
		mov ecx, [ebp + 8]
		mov [ecx + Lock.handle], eax
		mov [ecx + Lock.meta_handle], eax
		xor eax, eax
	.done:
		pop ebx
		pop ebp
		ret

	_os_close:
		push ebp
		mov ebp, esp
		push ebx
		mov ebx, [ebp + 8]
		mov eax, _SYS_CLOSE
		int 0x80
		pop ebx
		pop ebp
		ret

	_os_read_at:
		push ebp
		mov ebp, esp
		push ebx
		push esi
		push edi
		mov ebx, [ebp + 8]
		mov ecx, [ebp + 12]
		mov edx, [ebp + 16]
		mov esi, [ebp + 20]
		xor edi, edi
		mov eax, _SYS_PREAD64
		int 0x80
		pop edi
		pop esi
		pop ebx
		pop ebp
		ret

	_os_write_at:
		push ebp
		mov ebp, esp
		push ebx
		push esi
		push edi
		mov ebx, [ebp + 8]
		mov ecx, [ebp + 12]
		mov edx, [ebp + 16]
		mov esi, [ebp + 20]
		xor edi, edi
		mov eax, _SYS_PWRITE64
		int 0x80
		pop edi
		pop esi
		pop ebx
		pop ebp
		ret

	_os_trylock:
		push ebp
		mov ebp, esp
		push ebx
		sub esp, 24
		mov eax, [ebp + 8]
		test eax, eax
		jz .inval
		mov ebx, [eax + Lock.handle]
		cmp ebx, 0
		jl .closed
		lea eax, [ebp - 28]
		mov dword [eax], 0
		mov dword [eax + 4], 0
		mov dword [eax + 8], 0
		mov dword [eax + 12], 0
		mov dword [eax + 16], 0
		mov dword [eax + 20], 0
		mov word [eax], _F_WRLCK
		mov ecx, [ebp + 12]
		mov [eax + _Flock64.l_start_lo], ecx
		mov ecx, [ebp + 16]
		mov [eax + _Flock64.l_len_lo], ecx
	.retry:
		lea edx, [ebp - 28]
		mov ecx, _F_OFD_SETLK
		mov eax, _SYS_FCNTL
		int 0x80
		cmp eax, -4
		je .retry
		test eax, eax
		jz .ok
		cmp eax, -11
		je .busy
		cmp eax, -13
		je .busy
		jmp .done
	.ok:
		xor eax, eax
		jmp .done
	.busy:
		mov eax, BUSY
		jmp .done
	.inval:
		mov eax, ERR_INVAL
		jmp .done
	.closed:
		mov eax, ERR_CLOSED
	.done:
		add esp, 24
		pop ebx
		pop ebp
		ret

	_os_unlock:
		push ebp
		mov ebp, esp
		push ebx
		sub esp, 24
		mov eax, [ebp + 8]
		test eax, eax
		jz .inval
		mov ebx, [eax + Lock.handle]
		cmp ebx, 0
		jl .closed
		lea eax, [ebp - 28]
		mov dword [eax], 0
		mov dword [eax + 4], 0
		mov dword [eax + 8], 0
		mov dword [eax + 12], 0
		mov dword [eax + 16], 0
		mov dword [eax + 20], 0
		mov word [eax], _F_UNLCK
		mov ecx, [ebp + 12]
		mov [eax + _Flock64.l_start_lo], ecx
		mov ecx, [ebp + 16]
		mov [eax + _Flock64.l_len_lo], ecx
	.retry:
		lea edx, [ebp - 28]
		mov ecx, _F_OFD_SETLK
		mov eax, _SYS_FCNTL
		int 0x80
		cmp eax, -4
		je .retry
		jmp .done
	.inval:
		mov eax, ERR_INVAL
		jmp .done
	.closed:
		mov eax, ERR_CLOSED
	.done:
		add esp, 24
		pop ebx
		pop ebp
		ret

	_os_probe:
		push ebp
		mov ebp, esp
		push ebx
		sub esp, 24
		mov eax, [ebp + 8]
		test eax, eax
		jz .inval
		mov ebx, [eax + Lock.handle]
		cmp ebx, 0
		jl .closed
		lea eax, [ebp - 28]
		mov dword [eax], 0
		mov dword [eax + 4], 0
		mov dword [eax + 8], 0
		mov dword [eax + 12], 0
		mov dword [eax + 16], 0
		mov dword [eax + 20], 0
		mov word [eax], _F_WRLCK
		mov ecx, [ebp + 12]
		mov [eax + _Flock64.l_start_lo], ecx
		mov ecx, [ebp + 16]
		mov [eax + _Flock64.l_len_lo], ecx
	.retry:
		lea edx, [ebp - 28]
		mov ecx, _F_OFD_GETLK
		mov eax, _SYS_FCNTL
		int 0x80
		cmp eax, -4
		je .retry
		test eax, eax
		js .done
		movzx eax, word [ebp - 28]
		cmp eax, _F_UNLCK
		je .free
		mov eax, BUSY
		jmp .done
	.free:
		xor eax, eax
		jmp .done
	.inval:
		mov eax, ERR_INVAL
		jmp .done
	.closed:
		mov eax, ERR_CLOSED
	.done:
		add esp, 24
		pop ebx
		pop ebp
		ret

		// _clock_monotonic_ns(out_ptr) -> 0 or ERR_IO
	_clock_monotonic_ns:
		push ebp
		mov ebp, esp
		push dword [ebp + 8]
		push _CLOCK_MONOTONIC
		call _clock_gettime64_ns
		add esp, 8
		pop ebp
		ret

		// _clock_realtime_ns() -> edx:eax UTC Unix epoch ns (0 on failure)
	_clock_realtime_ns:
		push ebp
		mov ebp, esp
		sub esp, 8
		lea eax, [ebp - 8]
		push eax
		push _CLOCK_REALTIME
		call _clock_gettime64_ns
		add esp, 8
		test eax, eax
		jnz .zero
		mov eax, [ebp - 8]
		mov edx, [ebp - 4]
		jmp .done
	.zero:
		xor eax, eax
		xor edx, edx
	.done:
		add esp, 8
		pop ebp
		ret

		// _clock_gettime64_ns(clockid, out_ptr) -> 0 or ERR_IO
	_clock_gettime64_ns:
		push ebp
		mov ebp, esp
		push ebx
		push esi
		sub esp, 36
		mov ebx, [ebp + 8]
		mov esi, [ebp + 12]
		lea ecx, [ebp - 44]
		mov eax, _SYS_CLOCK_GETTIME64
		int 0x80
		test eax, eax
		jnz .err
		push 1000000000
		mov eax, [ebp - 40]
		push eax
		mov eax, [ebp - 44]
		push eax
		call _mul_u64_u32
		add esp, 12
		add eax, [ebp - 36]
		adc edx, [ebp - 32]
		mov [esi], eax
		mov [esi + 4], edx
		xor eax, eax
		jmp .done
	.err:
		mov eax, ERR_IO
	.done:
		add esp, 36
		pop esi
		pop ebx
		pop ebp
		ret

	_sleep_ns:
		push ebp
		mov ebp, esp
		push ebx
		sub esp, 8
		mov eax, [ebp + 8]
		mov edx, [ebp + 12]
		mov ecx, eax
		or ecx, edx
		jz .ok
		test edx, edx
		jnz .ok
		cmp eax, 999999999
		jbe .cap_ok
		mov eax, 999999999
	.cap_ok:
		mov dword [ebp - 12], 0
		mov [ebp - 8], eax
	.retry:
		lea ebx, [ebp - 12]
		xor ecx, ecx
		mov eax, _SYS_NANOSLEEP
		int 0x80
		cmp eax, -4
		je .retry
	.ok:
		xor eax, eax
		add esp, 8
		pop ebx
		pop ebp
		ret
	end

	// ---- Platform: Windows win32_x86 (KERNEL32 stdcall imports, COFF) ----
	if_abi win32_x86
		_LOCKFILE_FAIL_IMMEDIATELY = 1
		_LOCKFILE_EXCLUSIVE_LOCK   = 2
		_ERROR_LOCK_VIOLATION      = 33

	_getpid:
		push ebp
		mov ebp, esp
		call [iat_GetCurrentProcessId]
		pop ebp
		ret

	_os_open:
		push ebp
		mov ebp, esp
		push 0
		push 0x80
		push 4
		push 0
		push 7
		mov eax, 0xC0000000
		push eax
		mov eax, [ebp + 12]
		push eax
		call [iat_CreateFileA]
		cmp eax, -1
		je .err
		mov ecx, [ebp + 8]
		mov [ecx + Lock.handle], eax
		mov [ecx + Lock.meta_handle], eax
		xor eax, eax
		pop ebp
		ret
	.err:
		mov eax, ERR_IO
		pop ebp
		ret

	_os_close:
		push ebp
		mov ebp, esp
		mov eax, [ebp + 8]
		push eax
		call [iat_CloseHandle]
		test eax, eax
		jz .err
		xor eax, eax
		pop ebp
		ret
	.err:
		mov eax, ERR_IO
		pop ebp
		ret

	_os_read_at:
		push ebp
		mov ebp, esp
		sub esp, 32
		mov dword [ebp - 28], 0
		mov dword [ebp - 24], 0
		mov eax, [ebp + 20]
		mov [ebp - 20], eax
		mov dword [ebp - 16], 0
		mov dword [ebp - 12], 0
		mov dword [ebp - 32], 0
		lea eax, [ebp - 28]
		push eax
		lea eax, [ebp - 32]
		push eax
		mov eax, [ebp + 16]
		push eax
		mov eax, [ebp + 12]
		push eax
		mov eax, [ebp + 8]
		push eax
		call [iat_ReadFile]
		test eax, eax
		jz .err
		mov eax, [ebp - 32]
		jmp .done
	.err:
		mov eax, ERR_IO
	.done:
		add esp, 32
		pop ebp
		ret

	_os_write_at:
		push ebp
		mov ebp, esp
		sub esp, 32
		mov dword [ebp - 28], 0
		mov dword [ebp - 24], 0
		mov eax, [ebp + 20]
		mov [ebp - 20], eax
		mov dword [ebp - 16], 0
		mov dword [ebp - 12], 0
		mov dword [ebp - 32], 0
		lea eax, [ebp - 28]
		push eax
		lea eax, [ebp - 32]
		push eax
		mov eax, [ebp + 16]
		push eax
		mov eax, [ebp + 12]
		push eax
		mov eax, [ebp + 8]
		push eax
		call [iat_WriteFile]
		test eax, eax
		jz .err
		mov eax, [ebp - 32]
		jmp .done
	.err:
		mov eax, ERR_IO
	.done:
		add esp, 32
		pop ebp
		ret

	_os_trylock:
		push ebp
		mov ebp, esp
		sub esp, 32
		mov eax, [ebp + 8]
		test eax, eax
		jz .inval
		mov ecx, [eax + Lock.handle]
		cmp ecx, -1
		je .closed
		mov [ebp - 8], ecx
		mov dword [ebp - 28], 0
		mov dword [ebp - 24], 0
		mov eax, [ebp + 12]
		mov [ebp - 20], eax
		mov dword [ebp - 16], 0
		mov dword [ebp - 12], 0
		lea eax, [ebp - 28]
		push eax
		push 0
		mov eax, [ebp + 16]
		push eax
		push 0
		push (_LOCKFILE_EXCLUSIVE_LOCK | _LOCKFILE_FAIL_IMMEDIATELY)
		mov eax, [ebp - 8]
		push eax
		call [iat_LockFileEx]
		test eax, eax
		jnz .ok
		call [iat_GetLastError]
		cmp eax, _ERROR_LOCK_VIOLATION
		je .busy
		mov eax, ERR_IO
		jmp .done
	.busy:
		mov eax, BUSY
		jmp .done
	.ok:
		xor eax, eax
		jmp .done
	.inval:
		mov eax, ERR_INVAL
		jmp .done
	.closed:
		mov eax, ERR_CLOSED
	.done:
		add esp, 32
		pop ebp
		ret

	_os_unlock:
		push ebp
		mov ebp, esp
		sub esp, 32
		mov eax, [ebp + 8]
		test eax, eax
		jz .inval
		mov ecx, [eax + Lock.handle]
		cmp ecx, -1
		je .closed
		mov [ebp - 8], ecx
		mov dword [ebp - 28], 0
		mov dword [ebp - 24], 0
		mov eax, [ebp + 12]
		mov [ebp - 20], eax
		mov dword [ebp - 16], 0
		mov dword [ebp - 12], 0
		lea eax, [ebp - 28]
		push eax
		push 0
		mov eax, [ebp + 16]
		push eax
		push 0
		mov eax, [ebp - 8]
		push eax
		call [iat_UnlockFileEx]
		test eax, eax
		jz .err
		xor eax, eax
		jmp .done
	.err:
		mov eax, ERR_IO
		jmp .done
	.inval:
		mov eax, ERR_INVAL
		jmp .done
	.closed:
		mov eax, ERR_CLOSED
	.done:
		add esp, 32
		pop ebp
		ret

		// Nonmutating probe: Windows file locks are mandatory, so ReadFile fails with
		// ERROR_LOCK_VIOLATION when byte range is exclusive-locked. Any other read
		// failure (for example ERROR_INVALID_HANDLE) propagates as ERR_IO.
	_os_probe:
		push ebp
		mov ebp, esp
		sub esp, 40
		mov eax, [ebp + 8]
		test eax, eax
		jz .inval
		mov ecx, [eax + Lock.handle]
		cmp ecx, -1
		je .closed
		mov [ebp - 4], ecx
		mov dword [ebp - 28], 0
		mov dword [ebp - 24], 0
		mov eax, [ebp + 12]
		mov [ebp - 20], eax
		mov dword [ebp - 16], 0
		mov dword [ebp - 12], 0
		mov dword [ebp - 32], 0
		mov byte [ebp - 36], 0
		lea eax, [ebp - 28]
		push eax
		lea eax, [ebp - 32]
		push eax
		push 1
		lea eax, [ebp - 36]
		push eax
		mov eax, [ebp - 4]
		push eax
		call [iat_ReadFile]
		test eax, eax
		jnz .free
		call [iat_GetLastError]
		cmp eax, _ERROR_LOCK_VIOLATION
		je .busy
		mov eax, ERR_IO
		jmp .done
	.busy:
		mov eax, BUSY
		jmp .done
	.free:
		xor eax, eax
		jmp .done
	.inval:
		mov eax, ERR_INVAL
		jmp .done
	.closed:
		mov eax, ERR_CLOSED
	.done:
		add esp, 40
		pop ebp
		ret

	_clock_realtime_ns:
		push ebp
		mov ebp, esp
		sub esp, 8
		lea eax, [ebp - 8]
		push eax
		call [iat_GetSystemTimePreciseAsFileTime]
		mov eax, [ebp - 8]
		mov edx, [ebp - 4]
		sub eax, _WIN_EPOCH_LO
		sbb edx, _WIN_EPOCH_HI
		jb .zero
		mov ecx, eax
		or ecx, edx
		jz .zero
		push 100
		push edx
		push eax
		call _mul_u64_u32
		add esp, 12
		jmp .done
	.zero:
		xor eax, eax
		xor edx, edx
	.done:
		add esp, 8
		pop ebp
		ret

		// _clock_monotonic_ns(out_ptr) -> 0 or ERR_IO
	_clock_monotonic_ns:
		push ebp
		mov ebp, esp
		push ebx
		push esi
		sub esp, 64
		mov esi, [ebp + 8]
		lea eax, [ebp - 16]
		push eax
		call [iat_QueryPerformanceCounter]
		test eax, eax
		jz .err
		lea eax, [ebp - 24]
		push eax
		call [iat_QueryPerformanceFrequency]
		test eax, eax
		jz .err
		mov eax, [ebp - 24]
		or eax, [ebp - 20]
		jz .err
		lea eax, [ebp - 40]
		push eax
		push dword [ebp - 20]
		push dword [ebp - 24]
		push dword [ebp - 12]
		push dword [ebp - 16]
		call _udiv64_64
		add esp, 20
		mov [ebp - 32], eax
		mov [ebp - 28], edx
		push 1000000000
		push edx
		push eax
		call _mul_u64_u32
		add esp, 12
		mov [ebp - 48], eax
		mov [ebp - 44], edx
		push 1000000000
		push dword [ebp - 36]
		push dword [ebp - 40]
		call _mul_u64_u32
		add esp, 12
		push 0
		push dword [ebp - 20]
		push dword [ebp - 24]
		push edx
		push eax
		call _udiv64_64
		add esp, 20
		add eax, [ebp - 48]
		adc edx, [ebp - 44]
		mov [esi], eax
		mov [esi + 4], edx
		xor eax, eax
		jmp .done
	.err:
		mov eax, ERR_IO
	.done:
		add esp, 64
		pop esi
		pop ebx
		pop ebp
		ret
	_sleep_ns:
		push ebp
		mov ebp, esp
		sub esp, 16
		mov eax, [ebp + 8]
		mov edx, [ebp + 12]
		mov ecx, eax
		or ecx, edx
		jz .zero
		lea ecx, [ebp - 4]
		push ecx
		push 1000000
		push edx
		push eax
		call _udiv64_32
		add esp, 16
		cmp dword [ebp - 4], 0
		je .no_round
		inc eax
	.no_round:
		test edx, edx
		jz .small
		mov eax, 0xFFFFFFFE
	.small:
		test eax, eax
		jnz .do_sleep
		mov eax, 1
	.do_sleep:
		push eax
		call [iat_Sleep]
		xor eax, eax
		jmp .done
	.zero:
		xor eax, eax
	.done:
		add esp, 16
		pop ebp
		ret
	end

	// ---- Portable 64-bit arithmetic helpers ----

	// _mul_u64_u32(lo, hi, m) -> edx:eax = (hi:lo) * m (low 64 bits)
_mul_u64_u32:
	push ebp
	mov ebp, esp
	push ebx
	mov eax, [ebp + 8]
	mov ecx, [ebp + 16]
	mul ecx
	mov ebx, [ebp + 12]
	imul ebx, ecx
	add edx, ebx
	pop ebx
	pop ebp
	ret

	// _udiv64_32(lo, hi, divisor, rem_ptr) -> edx:eax = quotient; *rem_ptr = remainder
_udiv64_32:
	push ebp
	mov ebp, esp
	push ebx
	mov ecx, [ebp + 16]
	test ecx, ecx
	jz .zero
	mov eax, [ebp + 12]
	xor edx, edx
	div ecx
	mov ebx, eax
	mov eax, [ebp + 8]
	div ecx
	mov ecx, [ebp + 20]
	test ecx, ecx
	jz .no_store
	mov [ecx], edx
.no_store:
	mov edx, ebx
	jmp .done
.zero:
	xor eax, eax
	xor edx, edx
.done:
	pop ebx
	pop ebp
	ret

	// _udiv64_64(lo, hi, d_lo, d_hi, rem_ptr) -> edx:eax = quotient; *rem_ptr = remainder
_udiv64_64:
	push ebp
	mov ebp, esp
	cmp dword [ebp + 20], 0
	jne .long_div
	push dword [ebp + 24]
	push dword [ebp + 16]
	push dword [ebp + 12]
	push dword [ebp + 8]
	call _udiv64_32
	add esp, 16
	mov ecx, [ebp + 24]
	test ecx, ecx
	jz .fast_no_store
	mov dword [ecx + 4], 0
.fast_no_store:
	pop ebp
	ret
.long_div:
	push ebx
	push esi
	push edi
	mov esi, [ebp + 8]
	mov edi, [ebp + 12]
	xor eax, eax
	xor ecx, ecx
	xor edx, edx
	mov ebx, 64
.long_lp:
	shl esi, 1
	rcl edi, 1
	rcl eax, 1
	rcl ecx, 1
	shl edx, 1
	jc .long_sub
	cmp ecx, [ebp + 20]
	ja .long_sub
	jb .long_next
	cmp eax, [ebp + 16]
	jb .long_next
.long_sub:
	sub eax, [ebp + 16]
	sbb ecx, [ebp + 20]
	or edx, 1
.long_next:
	dec ebx
	jnz .long_lp
	mov esi, [ebp + 24]
	test esi, esi
	jz .long_no_store
	mov [esi], eax
	mov [esi + 4], ecx
.long_no_store:
	mov eax, edx
	xor edx, edx
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

end

if_abi win32_x86
	dll_import wlock32, "KERNEL32.dll"
		CreateFileA, stdcall 28
		CloseHandle, stdcall 4
		ReadFile, stdcall 20
		WriteFile, stdcall 20
		LockFileEx, stdcall 24
		UnlockFileEx, stdcall 20
		GetLastError, stdcall 0
		GetCurrentProcessId, stdcall 0
		GetSystemTimePreciseAsFileTime, stdcall 4
		QueryPerformanceCounter, stdcall 4
		QueryPerformanceFrequency, stdcall 4
		Sleep, stdcall 4
	end
end
