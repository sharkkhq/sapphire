// std/i386/async_file.asm — i386 asynchronous whole-file jobs (#310 / #292)
// Targets: sysv_x86 PIC ELF and win32_x86 COFF. Emits 0 bytes on import.
// Native i386 is used because Sapphire portable do/frame is 64-bit-only.
// Public status/result is signed i32, pointers and sizes are 32-bit, and wait's
// u64 nanosecond budget is represented as cdecl arguments (lo, hi).

module_version 1, 1, 0

if_abi win32_x86
	// Keep the 64-bit structures in std/abi/win32.asm out of generated
	// i386 headers. These are the width-independent CreateFile flags.
	_GENERIC_READ = 0x80000000
	_GENERIC_WRITE = 0x40000000
	_DELETE_ACCESS = 0x10000
	_SHARE_ALL = 1 | 2 | 4 // FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE
	_FILE_ATTRIBUTE_NORMAL = 0x80
	_OPEN_EXISTING = 3
	_CREATE_ALWAYS = 2
	_CREATE_NEW = 1
	_MOVEFILE_REPLACE_EXISTING = 1
	_ERROR_SHARING_VIOLATION = 32
	_ERROR_ACCESS_DENIED = 5
end

KIND_NONE = 0 // advise:ignore enum-opportunity
KIND_READ = 1
KIND_WRITE = 2
KIND_COPY = 3
STATE_IDLE = 0
STATE_RUNNING = 1
STATE_DONE = 2
ERR_INVALID = -1000
ERR_NOMEM = -1001
ERR_SPAWN = -1002
ERR_BUSY = -1003
ERR_NOSPACE = -1004
ERR_IO = -1005
ERR_IN_USE = -1006 // retryable: Win32 ERROR_SHARING_VIOLATION
WAIT_FOREVER_LO = 0xffffffff
WAIT_FOREVER_HI = 0xffffffff
COPY_BYTES = 65536
MAGIC = 0x310292af

struct AsyncFileJob, layout=c
	op:       u32
	state:    i32
	kind:     i32
	result:   i32
	data:     u32
	length:   u32
	capacity: u32
	_rsv:     u32
end
assert AsyncFileJob.SIZE == 32
assert AsyncFileJob.ALIGN == 4
assert AsyncFileJob.op == 0
assert AsyncFileJob.result == 12
assert AsyncFileJob.data == 16

// Linux pthread objects are embedded and worker-owned. Windows uses a Win32
// event handle in sync and a thread handle in thread. A worker never dereferences
// the caller's job, stack, path or payload after start returns.
struct _Op, layout=c
	magic:     u32
	kind:      u32
	state:     u32
	abandoned: u32
	thread:    u32
	sync:      u32
	path1:     u32
	path2:     u32
	payload:   u32
	payload_n: u32
	data:      u32
	data_n:    u32
	data_cap:  u32
	max_bytes: u32
	result:    i32
	tmp_path:   u32
	sync_ready: u32
	mtx:        u8[24]
	cv:        u8[48]
end
assert _Op.SIZE == 140

if_abi win32_x86
	dll_import k32_async, "KERNEL32.dll"
		CreateThread, stdcall 24
		CloseHandle, stdcall 4
		WaitForSingleObject, stdcall 8
		Sleep, stdcall 4
		CreateFileA, stdcall 28
		ReadFile, stdcall 20
		WriteFile, stdcall 20
		MoveFileExA, stdcall 12
		DeleteFileA, stdcall 4
		GetLastError, stdcall 0
		CreateEventA, stdcall 16
		SetEvent, stdcall 4
		GetTickCount, stdcall 0
		InitializeCriticalSection, stdcall 4
		DeleteCriticalSection, stdcall 4
		EnterCriticalSection, stdcall 4
		LeaveCriticalSection, stdcall 4
	end
	dll_import crt_async, "MSVCRT.dll"
		malloc, cdecl 4
		calloc, cdecl 8
		realloc, cdecl 8
		free, cdecl 4
		memcpy, cdecl 12
		strlen, cdecl 4
	end
else
	extern malloc
	extern calloc
	extern realloc
	extern free
	extern memcpy
	extern strlen
	extern pthread_create
	extern pthread_detach
	extern pthread_join
	extern pthread_mutex_init
	extern pthread_mutex_destroy
	extern pthread_mutex_lock
	extern pthread_mutex_unlock
	extern pthread_cond_init
	extern pthread_cond_destroy
	extern pthread_cond_wait
	extern pthread_cond_broadcast
	extern clock_gettime
	extern nanosleep
	extern open
	extern read
	extern write
	extern close
	extern rename
	extern unlink
end

if_abi sysv_x86
	contract malloc
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract calloc
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract realloc
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract free
		callback
		stack_args 4
		outputs none
		clobbers eax, ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract memcpy
		callback
		stack_args 12
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract strlen
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_create
		callback
		stack_args 16
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_detach
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_join
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_mutex_init
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_mutex_destroy
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_mutex_lock
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_mutex_unlock
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_cond_init
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_cond_destroy
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_cond_wait
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract pthread_cond_broadcast
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract clock_gettime
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract nanosleep
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract open
		callback
		stack_args 12
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract read
		callback
		stack_args 12
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract write
		callback
		stack_args 12
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract close
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract rename
		callback
		stack_args 8
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
	contract unlink
		callback
		stack_args 4
		outputs eax
		clobbers ecx, edx, flags
		stack_max 0
		stack_net 0
	end
end

contract _copy_cstr
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 80
	stack_net 0
end
contract _alloc_tmp_path
	internal
	stack_args 8
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 96
	stack_net 0
end
contract _open_exclusive
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _copy_bytes
	internal
	stack_args 8
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 80
	stack_net 0
end
contract _new_op
	internal
	stack_args 0
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _free_op
	internal
	stack_args 4
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _lock
	internal
	stack_args 4
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _unlock
	internal
	stack_args 4
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _open_ro
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _open_write
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _read_some
	internal
	stack_args 12
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 80
	stack_net 0
end
contract _write_some
	internal
	stack_args 12
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 80
	stack_net 0
end
if_abi win32_x86
	contract _io_error_status
		internal
		stack_args 0
		outputs eax
		clobbers eax, ecx, edx, flags
		stack_max 32
		stack_net 0
	end
	contract _publish_error
		internal
		stack_args 4
		outputs eax
		clobbers eax, ecx, edx, flags
		stack_max 64
		stack_net 0
	end
end
contract _close_fd
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
if_abi win32_x86
	// Thread entry uses WINAPI cleanup. Verify its body, including ret 4;
	// a callback declaration alone would only describe an external callee.
	contract _worker
		internal
		stack_args 4
		outputs eax
		clobbers eax, ecx, edx, flags
		stack_max 256
		stack_net -4
	end
end
if_abi sysv_x86
	contract _worker
		stack_args 4
		outputs eax
		clobbers eax, ecx, edx, flags
		stack_max 256
		stack_net 0
	end
end
contract _destroy_sync
	internal
	stack_args 4
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _destroy_owned
	internal
	stack_args 4
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 128
	stack_net 0
end
contract _init_sync
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _pic_thunk
	internal
	stack_args 0
	outputs ebx
	clobbers none
	stack_max 0
	stack_net 0
end
contract _monotonic_ns
	internal
	stack_args 0
	outputs eax, edx
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _sleep_window_ns
	internal
	stack_args 12
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 32
	stack_net 0
end
contract _wait_sleep
	internal
	stack_args 0
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _wait_cond
	internal
	stack_args 8
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_join
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_alloc
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_realloc
	internal
	stack_args 8
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_free
	internal
	stack_args 4
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_broadcast
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_detach
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_remove
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _worker_rename
	internal
	stack_args 8
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 64
	stack_net 0
end
contract _spawn
	internal
	stack_args 4
	outputs eax
	clobbers eax, ecx, edx, flags
	stack_max 96
	stack_net 0
end
contract _commit_job
	internal
	stack_args 8
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 0
	stack_net 0
end
contract _snapshot
	internal
	stack_args 8
	outputs none
	clobbers eax, ecx, edx, flags
	stack_max 0
	stack_net 0
end
// hydro: function init(job: *AsyncFileJob)
contract init
	stack_args 4
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
// hydro: function read_start(job: *AsyncFileJob, path: *const u8, max_bytes: usize): i32
contract read_start
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
// hydro: function write_start(job: *AsyncFileJob, path: *const u8, src: *const u8, len: usize): i32
contract write_start
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
// hydro: function copy_start(job: *AsyncFileJob, src_path: *const u8, dst_path: *const u8): i32
contract copy_start
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
// hydro: function poll(job: *AsyncFileJob): i32
contract poll
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
// hydro: function wait(job: *AsyncFileJob, timeout_ns: u64): i32
contract wait
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
// hydro: function release(job: *AsyncFileJob): i32
contract release
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end
// hydro: function abandon(job: *AsyncFileJob): i32
contract abandon
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end
// hydro: function start_read(job: *AsyncFileJob, path: *const u8, max_bytes: usize): i32
contract start_read
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
// hydro: function start_write(job: *AsyncFileJob, path: *const u8, src: *const u8, len: usize): i32
contract start_write
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
// hydro: function start_copy(job: *AsyncFileJob, src_path: *const u8, dst_path: *const u8): i32
contract start_copy
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

region text, exec, align=16

init:
	mov ecx, [esp + 4]
	test ecx, ecx
	jz .done
	xor eax, eax
	mov [ecx + AsyncFileJob.op], eax
	mov [ecx + AsyncFileJob.state], eax
	mov [ecx + AsyncFileJob.kind], eax
	mov [ecx + AsyncFileJob.result], eax
	mov [ecx + AsyncFileJob.data], eax
	mov [ecx + AsyncFileJob.length], eax
	mov [ecx + AsyncFileJob.capacity], eax
	mov [ecx + AsyncFileJob._rsv], eax
.done:
	ret

	// _copy_cstr(src)->eax owned allocation. Preserves EBX/ESI/EDI via caller use;
	// length overflow and strlen overflow are rejected.
_copy_cstr:
	push ebx
	push esi
	sub esp, 4
	call _pic_thunk
_copy_cstr_pic:
	add esp, 4
	if_abi sysv_x86
		add ebx, gotpc(_copy_cstr_pic)
	end
	mov esi, [esp + 12]
	push esi
	if_abi win32_x86
		call [iat_strlen]
		add esp, 4
	else
		call plt(strlen)
		add esp, 4
	end
	inc eax
	jz .fail
	push eax
	sub esp, 12
	push eax
	if_abi win32_x86
		call [iat_malloc]
		add esp, 4
	else
		call plt(malloc)
		add esp, 4
	end
	add esp, 12
	test eax, eax
	jz .fail_alloc
	pop ecx
	push eax
	sub esp, 4
	push ecx
	push esi
	push eax
	if_abi win32_x86
		call [iat_memcpy]
		add esp, 12
	else
		call plt(memcpy)
		add esp, 12
	end
	add esp, 4
	pop eax
	pop esi
	pop ebx
	ret
.fail_alloc:
	add esp, 4
.fail:
	xor eax, eax
	pop esi
	pop ebx
	ret

_alloc_tmp_path:
	push ebx
	push esi
	push edi
	call _pic_thunk
_alloc_tmp_pic:
	if_abi sysv_x86
		add ebx, gotpc(_alloc_tmp_pic)
	end
	mov esi, [esp + 16]
	mov edi, [esp + 20]
	sub esp, 12
	push esi
	if_abi win32_x86
		call [iat_strlen]
		add esp, 4
	else
		call plt(strlen)
		add esp, 4
	end
	add esp, 12
	mov ecx, eax
	add eax, 17
	jc .tmp_fail
	push ecx
	sub esp, 8
	push eax
	if_abi win32_x86
		call [iat_malloc]
	else
		call plt(malloc)
	end
	add esp, 12
	pop ecx
	test eax, eax
	jz .tmp_fail
	push eax
	push ecx
	sub esp, 12
	push ecx
	push esi
	push eax
	if_abi win32_x86
		call [iat_memcpy]
		add esp, 12
	else
		call plt(memcpy)
		add esp, 12
	end
	add esp, 12
	pop ecx
	pop eax
	push eax
	mov edx, eax
	add edx, ecx
	mov dword [edx], 0x7466612e
	mov dword [edx + 4], 0x2d706d74
	add edx, 8
	mov ecx, 8
.tmp_hex:
	mov eax, edi
	and eax, 15
	cmp eax, 9
	jbe .tmp_digit
	add eax, 87
	jmp .tmp_char
.tmp_digit:
	add eax, 48
.tmp_char:
	mov byte [edx + ecx - 1], al
	shr edi, 4
	dec ecx
	jnz .tmp_hex
	mov byte [edx + 8], 0
	pop eax
	jmp .tmp_done
.tmp_fail:
	xor eax, eax
.tmp_done:
	pop edi
	pop esi
	pop ebx
	ret

_copy_bytes:
	push ebx
	push edi
	push esi
	call _pic_thunk
_copy_bytes_pic:
	if_abi sysv_x86
		add ebx, gotpc(_copy_bytes_pic)
	end
	mov esi, [esp + 16]
	mov edi, [esp + 20]
	test edi, edi
	jz .zero
	sub esp, 12
	push edi
	if_abi win32_x86
		call [iat_malloc]
		add esp, 4
	else
		call plt(malloc)
		add esp, 4
	end
	add esp, 12
	test eax, eax
	jz .done
	sub esp, 4
	push edi
	push esi
	push eax
	if_abi win32_x86
		call [iat_memcpy]
		add esp, 12
	else
		call plt(memcpy)
		add esp, 12
	end
	add esp, 4
.done:
	pop esi
	pop edi
	pop ebx
	ret
.zero:
	xor eax, eax
	pop esi
	pop edi
	pop ebx
	ret

_new_op:
	push ebx
	sub esp, 8
	call _pic_thunk
_new_op_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_new_op_pic)
	end
	push 140
	push 1
	if_abi win32_x86
		call [iat_calloc]
		add esp, 8
	else
		call plt(calloc)
		add esp, 8
	end
	test eax, eax
	jz .done
	mov dword [eax + _Op.magic], MAGIC
.done:
	pop ebx
	ret

_free_op:
	push ebx
	sub esp, 8
	call _pic_thunk
_free_op_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_free_op_pic)
	end
	push esi
	mov esi, [esp + 12]
	mov eax, [esi + _Op.path1]
	test eax, eax
	jz .p2
	push eax
	if_abi win32_x86
		call [iat_free]
		add esp, 4
	else
		call plt(free)
		add esp, 4
	end
.p2:
	mov eax, [esi + _Op.path2]
	test eax, eax
	jz .payload
	push eax
	if_abi win32_x86
		call [iat_free]
		add esp, 4
	else
		call plt(free)
		add esp, 4
	end
.payload:
	mov eax, [esi + _Op.payload]
	test eax, eax
	jz .data
	push eax
	if_abi win32_x86
		call [iat_free]
		add esp, 4
	else
		call plt(free)
		add esp, 4
	end
.data:
	mov eax, [esi + _Op.data]
	test eax, eax
	jz .tmp
	push eax
	if_abi win32_x86
		call [iat_free]
		add esp, 4
	else
		call plt(free)
		add esp, 4
	end
.tmp:
	mov eax, [esi + _Op.tmp_path]
	test eax, eax
	jz .op
	push eax
	if_abi win32_x86
		call [iat_free]
		add esp, 4
	else
		call plt(free)
		add esp, 4
	end
.op:
	push esi
	if_abi win32_x86
		call [iat_free]
		add esp, 4
	else
		call plt(free)
		add esp, 4
	end
	pop esi
	pop ebx
	ret

_lock:
	mov ecx, [esp + 4]
	push ebx
	sub esp, 8
	call _pic_thunk
_lock_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_lock_pic)
	end
	if_abi win32_x86
		lea eax, [ecx + _Op.mtx]
		push eax
		call [iat_EnterCriticalSection]
	else
		lea eax, [ecx + _Op.mtx]
		sub esp, 4
		push eax
		call plt(pthread_mutex_lock)
		add esp, 8
	end
	pop ebx
	ret

_unlock:
	mov ecx, [esp + 4]
	push ebx
	sub esp, 8
	call _pic_thunk
_unlock_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_unlock_pic)
	end
	if_abi win32_x86
		lea eax, [ecx + _Op.mtx]
		push eax
		call [iat_LeaveCriticalSection]
	else
		lea eax, [ecx + _Op.mtx]
		sub esp, 4
		push eax
		call plt(pthread_mutex_unlock)
		add esp, 8
	end
	pop ebx
	ret

	if_abi win32_x86
	_open_ro:
		mov eax, [esp + 4]
		push 0
		push _FILE_ATTRIBUTE_NORMAL
		push _OPEN_EXISTING
		push 0
		push _SHARE_ALL
		push _GENERIC_READ
		push eax
		call [iat_CreateFileA]
		cmp eax, -1
		ret
	_open_write:
		mov eax, [esp + 4]
		push 0
		push _FILE_ATTRIBUTE_NORMAL
		push _CREATE_ALWAYS
		push 0
		push 0
		push _GENERIC_WRITE
		push eax
		call [iat_CreateFileA]
		cmp eax, -1
		ret
	else
	_open_ro:
		push ebx
		sub esp, 8
		call _pic_thunk
	_open_ro_pic:
		add esp, 8
		if_abi sysv_x86
			add ebx, gotpc(_open_ro_pic)
		end
		mov eax, [esp + 8]
		sub esp, 12
		push 0
		push 0
		push eax
		call plt(open)
		add esp, 24
		pop ebx
		ret
	_open_write:
		push ebx
		sub esp, 8
		call _pic_thunk
	_open_write_pic:
		add esp, 8
		if_abi sysv_x86
			add ebx, gotpc(_open_write_pic)
		end
		mov eax, [esp + 8]
		sub esp, 12
		push 0x1a4
		push 0x241
		push eax
		call plt(open)
		add esp, 24
		pop ebx
		ret
	end

_open_exclusive:
	mov eax, [esp + 4]
	if_abi win32_x86
		push 0
		push _FILE_ATTRIBUTE_NORMAL
		push _CREATE_NEW
		push 0
		push 0
		push _GENERIC_WRITE
		push eax
		call [iat_CreateFileA]
	else
		push ebx
		sub esp, 8
		call _pic_thunk
	_open_exclusive_pic:
		add esp, 8
		add ebx, gotpc(_open_exclusive_pic)
		sub esp, 12
		push 0x1a4
		push 0x0c1
		push eax
		call plt(open)
		add esp, 24
		pop ebx
	end
	ret

_read_some:
	if_abi win32_x86
		mov eax, [esp + 4]
		mov ecx, [esp + 8]
		mov edx, [esp + 12]
		push esi
		sub esp, 4
		mov dword [esp], 0
		push 0
		lea esi, [esp + 4]
		push esi
		push edx
		push ecx
		push eax
		call [iat_ReadFile]
		test eax, eax
		jz .win_fail
		mov eax, [esp]
		add esp, 4
		pop esi
		ret
	.win_fail:
		add esp, 4
		pop esi
		jmp _io_error_status
	else
		push ebx
		sub esp, 8
		call _pic_thunk
	_read_some_pic:
		add esp, 8
		add ebx, gotpc(_read_some_pic)
		mov eax, [esp + 8]
		mov ecx, [esp + 12]
		mov edx, [esp + 16]
		sub esp, 12
		push edx
		push ecx
		push eax
		call plt(read)
		add esp, 24
		pop ebx
	end
	ret

_write_some:
	if_abi win32_x86
		mov eax, [esp + 4]
		mov ecx, [esp + 8]
		mov edx, [esp + 12]
		push esi
		sub esp, 4
		mov dword [esp], 0
		push 0
		lea esi, [esp + 4]
		push esi
		push edx
		push ecx
		push eax
		call [iat_WriteFile]
		test eax, eax
		jz .win_fail
		mov eax, [esp]
		add esp, 4
		pop esi
		ret
	.win_fail:
		add esp, 4
		pop esi
		jmp _io_error_status
	else
		push ebx
		sub esp, 8
		call _pic_thunk
	_write_some_pic:
		add esp, 8
		add ebx, gotpc(_write_some_pic)
		mov eax, [esp + 8]
		mov ecx, [esp + 12]
		mov edx, [esp + 16]
		sub esp, 12
		push edx
		push ecx
		push eax
		call plt(write)
		add esp, 24
		pop ebx
	end
	ret

	if_abi win32_x86
	_io_error_status:
		call [iat_GetLastError]
		cmp eax, _ERROR_SHARING_VIOLATION
		jne .generic
		mov eax, ERR_IN_USE
		ret
	.generic:
		mov eax, ERR_IO
		ret

		// MoveFileEx can report ACCESS_DENIED when an existing reader denied
		// delete sharing. Ask for DELETE access without changing the file. Only
		// a confirmed sharing violation is retryable; never retry a denied ACL.
	_publish_error:
		call [iat_GetLastError]
		cmp eax, _ERROR_SHARING_VIOLATION
		je .sharing
		cmp eax, _ERROR_ACCESS_DENIED
		jne .generic
		mov eax, [esp + 4]
		push 0
		push _FILE_ATTRIBUTE_NORMAL
		push _OPEN_EXISTING
		push 0
		push _SHARE_ALL
		push _DELETE_ACCESS
		push eax
		call [iat_CreateFileA]
		cmp eax, -1
		je _io_error_status
		push eax
		call [iat_CloseHandle]
	.generic:
		mov eax, ERR_IO
		ret
	.sharing:
		mov eax, ERR_IN_USE
		ret
	end

_close_fd:
	mov eax, [esp + 4]
	if_abi win32_x86
		push eax
		call [iat_CloseHandle]
		test eax, eax
		jnz .close_ok
		mov eax, ERR_IO
		ret
	.close_ok:
		xor eax, eax
	else
		push ebx
		sub esp, 8
		call _pic_thunk
	_close_fd_pic:
		add esp, 8
		add ebx, gotpc(_close_fd_pic)
		sub esp, 4
		push eax
		call plt(close)
		add esp, 8
		pop ebx
	end
	ret

_worker:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 32
	mov ebx, [ebp + 8]
	mov eax, [ebx + _Op.kind]
	cmp eax, KIND_READ
	je .do_read
	cmp eax, KIND_WRITE
	je .do_write
	cmp eax, KIND_COPY
	je .do_copy
	mov eax, ERR_INVALID
	jmp worker_finish

.do_read:
	mov ecx, [ebx + _Op.max_bytes]
	test ecx, ecx
	jz .initial_chunk
	cmp ecx, COPY_BYTES
	jbe .read_cap
.initial_chunk:
	mov ecx, COPY_BYTES
.read_cap:
	mov [ebx + _Op.data_cap], ecx
	sub esp, 8
	push ecx
	call _worker_alloc
	add esp, 12
	test eax, eax
	jz worker_nomem
	mov [ebx + _Op.data], eax
	sub esp, 8
	push dword [ebx + _Op.path1]
	call _open_ro
	add esp, 12
	if_abi win32_x86
		cmp eax, -1
		je worker_ioerr_last
	else
		test eax, eax
		js worker_ioerr_result
	end
	mov esi, eax
	xor edi, edi
.read_loop:
	mov ecx, [ebx + _Op.data_cap]
	sub ecx, edi
	jz .read_full
	push ecx
	mov eax, [ebx + _Op.data]
	add eax, edi
	push eax
	push esi
	call _read_some
	add esp, 12
	cmp eax, 0
	jle .read_done
	mov edx, 0x7fffffff
	sub edx, edi
	cmp eax, edx
	ja .read_overflow
	add edi, eax
	mov [ebx + _Op.data_n], edi
	jmp .read_loop
.read_full:
	mov edx, [ebx + _Op.max_bytes]
	test edx, edx
	jz .read_unlimited
	cmp dword [ebx + _Op.data_cap], edx
	jae .read_limit
.read_unlimited:
	mov edx, [ebx + _Op.data_cap]
	cmp edx, 0x7fffffff
	jae .read_limit
	shl edx, 1
	jns .growth_ok
	mov edx, 0x7fffffff
.growth_ok:
	mov ecx, [ebx + _Op.max_bytes]
	test ecx, ecx
	jz .read_grow_alloc
	cmp edx, ecx
	jbe .read_grow_alloc
	mov edx, ecx
.read_grow_alloc:
	push edx
	push edx
	push dword [ebx + _Op.data]
	call _worker_realloc
	add esp, 8
	pop edx
	test eax, eax
	jz .read_nomem
	mov [ebx + _Op.data], eax
	mov [ebx + _Op.data_cap], edx
	jmp .read_loop
.read_limit:
	push 1
	lea eax, [ebp - 32]
	push eax
	push esi
	call _read_some
	add esp, 12
	cmp eax, 0
	jz .read_exact
	jl .read_probe_error
	mov edx, ERR_NOSPACE
	jmp .read_close_err
.read_probe_error:
	mov edx, eax
	jmp .read_close_err
.read_exact:
	mov edx, 0
	jmp .read_close_err
.read_nomem:
	mov edx, ERR_NOMEM
	jmp .read_close_err
.read_overflow:
	mov edx, ERR_NOSPACE
	jmp .read_close_err
.read_done:
	mov edx, eax
.read_close_err:
	push edx
	sub esp, 4
	push esi
	call _close_fd
	add esp, 8
	cmp eax, 0
	jl .read_close_error
	pop edx
	cmp edx, 0
	jnz worker_finish_result
	mov eax, edi
	jmp worker_finish
.read_close_error:
	mov edx, eax
	add esp, 4
	jmp worker_finish_result

.do_write:
	sub esp, 8
	push dword [ebx + _Op.path1]
	call _open_write
	add esp, 12
	if_abi win32_x86
		cmp eax, -1
		je worker_ioerr_last
	else
		test eax, eax
		js worker_ioerr_result
	end
	mov esi, eax
	xor edi, edi
.write_loop:
	mov ecx, [ebx + _Op.payload_n]
	sub ecx, edi
	jz .write_done
	mov eax, COPY_BYTES
	cmp ecx, eax
	jbe .write_count
	mov ecx, eax
.write_count:
	push ecx
	mov eax, [ebx + _Op.payload]
	add eax, edi
	push eax
	push esi
	call _write_some
	add esp, 12
	cmp eax, 0
	jle .write_err
	mov edx, 0x7fffffff
	sub edx, edi
	cmp eax, edx
	ja .write_overflow
	add edi, eax
	jmp .write_loop
.write_err:
	mov edx, ERR_IO
	if_abi win32_x86
		test eax, eax
		jns .write_close
		mov edx, eax
	end
	jmp .write_close
.write_overflow:
	mov edx, ERR_NOSPACE
	jmp .write_close
.write_done:
	xor edx, edx
.write_close:
	push edx
	sub esp, 4
	push esi
	call _close_fd
	add esp, 8
	cmp eax, 0
	jl .write_close_error
	pop edx
	test edx, edx
	jnz worker_finish_result
	mov eax, edi
	jmp worker_finish
.write_close_error:
	mov edx, eax
	add esp, 4
	jmp worker_finish_result

.do_copy:
	sub esp, 8
	push dword [ebx + _Op.path1]
	call _open_ro
	add esp, 12
	if_abi win32_x86
		cmp eax, -1
		je worker_ioerr_last
	else
		test eax, eax
		js worker_ioerr_result
	end
	mov esi, eax
	sub esp, 8
	push dword [ebx + _Op.tmp_path]
	call _open_exclusive
	add esp, 12
	if_abi win32_x86
		cmp eax, -1
		jne .copy_tmp_ready
		call _io_error_status
		mov [ebp - 28], eax
		jmp worker_copy_open_fail
	.copy_tmp_ready:
	else
		test eax, eax
		js worker_copy_open_fail
	end
	mov edi, eax
	sub esp, 8
	push COPY_BYTES
	call _worker_alloc
	add esp, 12
	test eax, eax
	jz worker_copy_mem_fail
	mov [ebp - 20], eax
	xor eax, eax
	mov [ebx + _Op.data_n], eax
.copy_loop:
	push COPY_BYTES
	push dword [ebp - 20]
	push esi
	call _read_some
	add esp, 12
	test eax, eax
	jz worker_copy_read_end
	js worker_copy_read_end
	mov [ebp - 28], eax
	mov edx, [ebp - 20]
	mov [ebp - 16], edx
	mov ecx, eax
.copy_write_loop:
	push ecx
	push dword [ebp - 16]
	push edi
	call _write_some
	add esp, 12
	test eax, eax
	jz worker_copy_fail
	if_abi win32_x86
		js worker_copy_read_end
	else
		js worker_copy_fail
	end
	sub [ebp - 28], eax
	add dword [ebp - 16], eax
	cmp dword [ebp - 28], 0
	jz .copy_next
	mov ecx, [ebp - 28]
	jmp .copy_write_loop
.copy_next:
	mov edx, [ebp - 16]
	sub edx, [ebp - 20]
	mov eax, 0x7fffffff
	sub eax, [ebx + _Op.data_n]
	cmp edx, eax
	ja worker_copy_overflow
	add [ebx + _Op.data_n], edx
	jmp .copy_loop
worker_copy_overflow:
	mov eax, ERR_NOSPACE
	jmp worker_copy_read_end
worker_copy_read_end:
	// A copy is publishable only after EOF and two successful closes.
	mov [ebp - 28], eax
	sub esp, 8
	push dword [ebp - 20]
	call _worker_free
	add esp, 12
	sub esp, 8
	push edi
	call _close_fd
	add esp, 12
	test eax, eax
	jz .close_source
	mov dword [ebp - 28], ERR_IO
.close_source:
	sub esp, 8
	push esi
	call _close_fd
	add esp, 12
	test eax, eax
	jnz .copy_remove
	cmp dword [ebp - 28], 0
	jne .copy_remove
	sub esp, 4
	push dword [ebx + _Op.path2]
	push dword [ebx + _Op.tmp_path]
	call _worker_rename
	add esp, 12
	if_abi win32_x86
		test eax, eax
		jnz .copy_publish_ok
		push dword [ebx + _Op.path2]
		call _publish_error
		add esp, 4
		mov [ebp - 28], eax
		jmp .copy_remove
	else
		test eax, eax
		jz .copy_publish_ok
		mov dword [ebp - 28], ERR_IO
		jmp .copy_remove
	end
.copy_publish_ok:
	mov eax, [ebx + _Op.data_n]
	jmp worker_finish
.copy_remove:
	sub esp, 8
	push dword [ebx + _Op.tmp_path]
	call _worker_remove
	add esp, 12
	mov eax, [ebp - 28]
	test eax, eax
	jnz worker_finish
	jmp worker_ioerr
worker_copy_open_fail:
	if_abi sysv_x86
		mov dword [ebp - 28], ERR_IO
	end
	sub esp, 8
	push esi
	call _close_fd
	add esp, 12
	mov eax, [ebp - 28]
	jmp worker_finish
worker_copy_mem_fail:
	sub esp, 8
	push edi
	call _close_fd
	add esp, 12
	sub esp, 8
	push esi
	call _close_fd
	add esp, 12
	sub esp, 8
	push dword [ebx + _Op.tmp_path]
	call _worker_remove
	add esp, 12
worker_nomem:
	mov eax, ERR_NOMEM
	jmp worker_finish
worker_copy_fail:
	mov eax, ERR_IO
	jmp worker_copy_read_end
worker_ioerr:
	mov eax, ERR_IO
	jmp worker_finish
	if_abi win32_x86
	worker_ioerr_last:
		call _io_error_status
		jmp worker_finish
	end
worker_ioerr_result:
	mov edx, eax
	jmp worker_finish_result

worker_finish_result:
	mov eax, edx
worker_finish:
	push eax
	sub esp, 4
	push ebx
	call _lock
	add esp, 8
	pop eax
	mov [ebx + _Op.result], eax
	cmp eax, 0
	jl .negative
	cmp dword [ebx + _Op.kind], KIND_READ
	jne .length_result
	jmp .state
.length_result:
	mov [ebx + _Op.data_n], eax
.negative:
.state:
	mov dword [ebx + _Op.state], STATE_DONE
	sub esp, 8
	push ebx
	call _unlock
	add esp, 12
	sub esp, 8
	if_abi win32_x86
		push dword [ebx + _Op.sync]
	else
		lea ecx, [ebx + _Op.cv]
		push ecx
	end
	call _worker_broadcast
	add esp, 12
	cmp dword [ebx + _Op.abandoned], 0
	jz .return
	// Linux and Windows both use the detached path below; no caller page is read.
	sub esp, 8
	push dword [ebx + _Op.thread]
	call _worker_detach
	add esp, 12
	sub esp, 8
	push ebx
	call _destroy_owned
	add esp, 12
.return:
	add esp, 32
	pop edi
	pop esi
	pop ebx
	pop ebp
	xor eax, eax
	if_abi win32_x86
		ret 4
	else
		ret
	end

_destroy_sync:
	push ebx
	push esi
	sub esp, 4
	call _pic_thunk
_destroy_sync_pic:
	add esp, 4
	if_abi sysv_x86
		add ebx, gotpc(_destroy_sync_pic)
	end
	mov esi, [esp + 12]
	mov ecx, [esi + _Op.sync_ready]
	test ecx, ecx
	jz .destroy_done
	if_abi win32_x86
		test ecx, 2
		jz .destroy_mtx
		push dword [esi + _Op.sync]
		call [iat_CloseHandle]
	.destroy_mtx:
		lea eax, [esi + _Op.mtx]
		push eax
		call [iat_DeleteCriticalSection]
	else
		test ecx, 2
		jz .destroy_mtx
		lea eax, [esi + _Op.cv]
		push eax
		call plt(pthread_cond_destroy)
		add esp, 4
	.destroy_mtx:
		lea eax, [esi + _Op.mtx]
		push eax
		call plt(pthread_mutex_destroy)
		add esp, 4
	end
	mov dword [esi + _Op.sync_ready], 0
.destroy_done:
	pop esi
	pop ebx
	ret

_destroy_owned:
	sub esp, 8
	push dword [esp + 12]
	call _destroy_sync
	add esp, 12
	mov eax, [esp + 4]
	sub esp, 8
	push eax
	call _free_op
	add esp, 12
	ret

_init_sync:
	push ebx
	push esi
	sub esp, 4
	call _pic_thunk
_init_sync_pic:
	add esp, 4
	if_abi sysv_x86
		add ebx, gotpc(_init_sync_pic)
	end
	mov esi, [esp + 12]
	if_abi win32_x86
		lea eax, [esi + _Op.mtx]
		push eax
		call [iat_InitializeCriticalSection]
		mov dword [esi + _Op.sync_ready], 1
		push 0
		push 0
		push 1
		push 0
		call [iat_CreateEventA]
		mov [esi + _Op.sync], eax
		test eax, eax
		jz .win_event_fail
		mov dword [esi + _Op.sync_ready], 3
		xor eax, eax
		jmp .done
	.win_event_fail:
		lea eax, [esi + _Op.mtx]
		push eax
		call [iat_DeleteCriticalSection]
		mov dword [esi + _Op.sync_ready], 0
		mov eax, ERR_SPAWN
		jmp .done
	else
		sub esp, 12
		push 0
		lea eax, [esi + _Op.mtx]
		push eax
		call plt(pthread_mutex_init)
		add esp, 20
		test eax, eax
		jnz .linux_mutex_fail
		mov dword [esi + _Op.sync_ready], 1
		sub esp, 12
		push 0
		lea eax, [esi + _Op.cv]
		push eax
		call plt(pthread_cond_init)
		add esp, 20
		test eax, eax
		jz .linux_sync_ok
		lea eax, [esi + _Op.mtx]
		push eax
		call plt(pthread_mutex_destroy)
		add esp, 4
		mov dword [esi + _Op.sync_ready], 0
	.linux_mutex_fail:
		mov eax, ERR_SPAWN
		jmp .done
	.linux_sync_ok:
		mov dword [esi + _Op.sync_ready], 3
		xor eax, eax
	end
.done:
	pop esi
	pop ebx
	ret

_monotonic_ns:
	if_abi win32_x86
		call [iat_GetTickCount]
		push esi
		mov ecx, 1000000
		mul ecx
		pop esi
	else
		push ebx
		sub esp, 8
		call _pic_thunk
	_monotonic_pic:
		add esp, 8
		add ebx, gotpc(_monotonic_pic)
		sub esp, 8
		mov eax, esp
		sub esp, 8
		push eax
		push 1
		call plt(clock_gettime)
		add esp, 16
		test eax, eax
		jnz .clock_fail
		mov eax, [esp]
		mov ecx, 1000000000
		mul ecx
		add eax, [esp + 4]
		adc edx, 0
		add esp, 8
		pop ebx
		ret
	.clock_fail:
		add esp, 8
		pop ebx
		mov eax, ERR_IO
		mov edx, -1
	end
	ret

_sleep_window_ns:
	if_abi win32_x86
		// Unsigned EDX:EAX nanoseconds to milliseconds. Reserve INFINITE for
		// the explicit infinite case; recheck the monotonic clock on timeout.
		mov eax, [esp + 8]
		mov edx, [esp + 12]
		mov ecx, 1000000
		cmp edx, ecx
		jae .sleep_long
		div ecx
		cmp eax, 0xfffffffe
		jae .sleep_long
		test edx, edx
		jz .sleep_short
		inc eax
		jmp .sleep_short
	.sleep_long:
		mov eax, 0xfffffffe
	.sleep_short:
		push eax
		push dword [esp + 8]
		call [iat_WaitForSingleObject]
	else
		xor eax, eax
	end
	ret

_wait_sleep:
	push ebx
	sub esp, 8
	call _pic_thunk
_wait_sleep_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_wait_sleep_pic)
	end
	sub esp, 8
	mov dword [esp], 0
	mov dword [esp + 4], 1000000
	mov eax, esp
	sub esp, 8
	push 0
	push eax
	if_abi win32_x86
		add esp, 8
		push 1
		call [iat_Sleep]
	else
		call plt(nanosleep)
		add esp, 8
	end
	add esp, 16
	pop ebx
	ret

_wait_cond:
	push ebx
	sub esp, 8
	call _pic_thunk
_wait_cond_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_wait_cond_pic)
	end
	mov eax, [esp + 8]
	mov ecx, [esp + 12]
	push ecx
	push eax
	if_abi win32_x86
		add esp, 8
		push 10
		call [iat_Sleep]
	else
		call plt(pthread_cond_wait)
		add esp, 8
	end
	pop ebx
	ret

_worker_join:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_join_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_join_pic)
	end
	mov eax, [esp + 8]
	if_abi win32_x86
		push eax
		push -1
		push dword [esp + 4]
		call [iat_WaitForSingleObject]
		cmp eax, 0
		jne .join_fail_win
		call [iat_CloseHandle]
		xor eax, eax
		jmp .join_done
	.join_fail_win:
		add esp, 4
		mov eax, ERR_IO
	.join_done:
	else
		push 0
		push eax
		call plt(pthread_join)
		add esp, 8
	end
	pop ebx
	ret

_worker_alloc:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_alloc_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_alloc_pic)
	end
	sub esp, 4
	push dword [esp + 12]
	if_abi win32_x86
		call [iat_malloc]
	else
		call plt(malloc)
	end
	add esp, 8
	pop ebx
	ret

_worker_realloc:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_realloc_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_realloc_pic)
	end
	mov eax, [esp + 8]
	mov ecx, [esp + 12]
	push ecx
	push eax
	if_abi win32_x86
		call [iat_realloc]
		add esp, 8
	else
		call plt(realloc)
		add esp, 8
	end
	pop ebx
	ret

_worker_free:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_free_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_free_pic)
	end
	sub esp, 4
	push dword [esp + 12]
	if_abi win32_x86
		call [iat_free]
	else
		call plt(free)
	end
	add esp, 8
	pop ebx
	ret

_worker_broadcast:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_broadcast_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_broadcast_pic)
	end
	sub esp, 4
	push dword [esp + 12]
	if_abi win32_x86
		call [iat_SetEvent]
	else
		call plt(pthread_cond_broadcast)
		add esp, 4
	end
	add esp, 4
	pop ebx
	ret

_worker_detach:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_detach_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_detach_pic)
	end
	sub esp, 4
	push dword [esp + 12]
	if_abi win32_x86
		call [iat_CloseHandle]
	else
		call plt(pthread_detach)
		add esp, 4
	end
	add esp, 4
	pop ebx
	ret

_worker_remove:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_remove_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_remove_pic)
	end
	sub esp, 4
	push dword [esp + 12]
	if_abi win32_x86
		call [iat_DeleteFileA]
	else
		call plt(unlink)
		add esp, 4
	end
	add esp, 4
	pop ebx
	ret

_worker_rename:
	push ebx
	sub esp, 8
	call _pic_thunk
_worker_rename_pic:
	add esp, 8
	if_abi sysv_x86
		add ebx, gotpc(_worker_rename_pic)
	end
	mov eax, [esp + 8]
	mov ecx, [esp + 12]
	if_abi win32_x86
		push _MOVEFILE_REPLACE_EXISTING
		push ecx
		push eax
		call [iat_MoveFileExA]
	else
		push ecx
		push eax
		call plt(rename)
		add esp, 8
	end
	pop ebx
	ret

_pic_thunk:
	mov ebx, [esp]
	ret

_spawn:
	push ebx
	push esi
	sub esp, 4
	call _pic_thunk
_spawn_pic:
	add esp, 4
	if_abi sysv_x86
		add ebx, gotpc(_spawn_pic)
	end
	mov esi, [esp + 12]
	if_abi win32_x86
		push 0
		push 0
		push esi
		lea eax, [_worker]
		push eax
		push 0
		push 0
		call [iat_CreateThread]
		mov [esi + _Op.thread], eax
		test eax, eax
	else
		sub esp, 4
		push esi
		lea eax, [ebx + gotoff(_worker)]
		push eax
		push 0
		lea eax, [esi + _Op.thread]
		push eax
		call plt(pthread_create)
		add esp, 20
	end
	pop esi
	pop ebx
	ret

_commit_job:
	mov ecx, [esp + 4]
	mov edx, [esp + 8]
	mov [ecx + AsyncFileJob.op], edx
	mov eax, STATE_RUNNING
	mov [ecx + AsyncFileJob.state], eax
	mov eax, [edx + _Op.kind]
	mov [ecx + AsyncFileJob.kind], eax
	xor eax, eax
	mov [ecx + AsyncFileJob.result], eax
	mov [ecx + AsyncFileJob.data], eax
	mov [ecx + AsyncFileJob.length], eax
	mov [ecx + AsyncFileJob.capacity], eax
	ret

read_start:
	push ebx
	push esi
	mov ebx, [esp + 12]
	mov esi, [esp + 16]
	test ebx, ebx
	jz .invalid
	cmp dword [ebx + AsyncFileJob.op], 0
	jne .busy
	test esi, esi
	jz .invalid
	cmp byte [esi], 0
	je .invalid
	sub esp, 4
	call _new_op
	add esp, 4
	test eax, eax
	jz .nomem
	mov dword [eax + _Op.kind], KIND_READ
	mov edx, [esp + 20]
	mov [eax + _Op.max_bytes], edx
	mov edx, eax
	push edx
	sub esp, 12
	push esi
	call _copy_cstr
	add esp, 16
	mov edx, [esp]
	test eax, eax
	jz .failop
	mov [edx + _Op.path1], eax
	sub esp, 12
	push edx
	call _init_sync
	add esp, 16
	mov edx, [esp]
	test eax, eax
	jnz .failop
	sub esp, 12
	push edx
	call _spawn
	add esp, 16
	mov edx, [esp]
	if_abi win32_x86
		test eax, eax
		jz .spawnfail
	else
		test eax, eax
		jnz .spawnfail
	end
	sub esp, 8
	push edx
	push ebx
	call _commit_job
	add esp, 20
	xor eax, eax
	jmp .done
.invalid:
	mov eax, ERR_INVALID
	jmp .done
.busy:
	mov eax, ERR_BUSY
	jmp .done
.nomem:
	mov eax, ERR_NOMEM
	jmp .done
.failop:
	sub esp, 12
	push edx
	call _free_op
	add esp, 20
	mov eax, ERR_NOMEM
	jmp .done
.spawnfail:
	sub esp, 12
	push edx
	call _destroy_owned
	add esp, 20
	mov eax, ERR_SPAWN
.done:
	pop esi
	pop ebx
	ret

write_start:
	push ebx
	push esi
	push edi
	mov ebx, [esp + 16]
	mov esi, [esp + 20]
	mov edi, [esp + 24]
	test ebx, ebx
	jz .invalid
	cmp dword [ebx + AsyncFileJob.op], 0
	jne .busy
	test esi, esi
	jz .invalid
	cmp byte [esi], 0
	je .invalid
	mov ecx, [esp + 28]
	test ecx, ecx
	js .invalid
	jz .copy_path
	test edi, edi
	jz .invalid
.copy_path:
	call _new_op
	test eax, eax
	jz .nomem
	mov edx, eax
	push edx
	mov dword [edx + _Op.kind], KIND_WRITE
	mov ecx, [esp + 32]
	mov [edx + _Op.payload_n], ecx
	sub esp, 8
	push esi
	call _copy_cstr
	add esp, 12
	mov edx, [esp]
	test eax, eax
	jz .fail
	mov [edx + _Op.path1], eax
	mov ecx, [edx + _Op.payload_n]
	test ecx, ecx
	jz .sync
	sub esp, 4
	push ecx
	push edi
	call _copy_bytes
	add esp, 12
	mov edx, [esp]
	test eax, eax
	jz .fail
	mov [edx + _Op.payload], eax
.sync:
	sub esp, 8
	push edx
	call _init_sync
	add esp, 12
	mov edx, [esp]
	test eax, eax
	jnz .fail
	sub esp, 8
	push edx
	call _spawn
	add esp, 12
	mov edx, [esp]
	if_abi win32_x86
		test eax, eax
		jz .spawnfail
	else
		test eax, eax
		jnz .spawnfail
	end
	sub esp, 4
	push edx
	push ebx
	call _commit_job
	add esp, 16
	xor eax, eax
	jmp .done
.invalid:
	mov eax, ERR_INVALID
	jmp .done
.busy:
	mov eax, ERR_BUSY
	jmp .done
.nomem:
	mov eax, ERR_NOMEM
	jmp .done
.fail:
	sub esp, 8
	push edx
	call _free_op
	add esp, 16
	mov eax, ERR_NOMEM
	jmp .done
.spawnfail:
	sub esp, 8
	push edx
	call _destroy_owned
	add esp, 16
	mov eax, ERR_SPAWN
.done:
	pop edi
	pop esi
	pop ebx
	ret

copy_start:
	push ebx
	push esi
	push edi
	mov ebx, [esp + 16]
	mov esi, [esp + 20]
	mov edi, [esp + 24]
	test ebx, ebx
	jz .invalid
	cmp dword [ebx + AsyncFileJob.op], 0
	jne .busy
	test esi, esi
	jz .invalid
	test edi, edi
	jz .invalid
	cmp byte [esi], 0
	je .invalid
	cmp byte [edi], 0
	je .invalid
	call _new_op
	test eax, eax
	jz .nomem
	mov edx, eax
	mov dword [edx + _Op.kind], KIND_COPY
	push edx
	sub esp, 8
	push esi
	call _copy_cstr
	add esp, 12
	mov edx, [esp]
	test eax, eax
	jz .fail
	mov [edx + _Op.path1], eax
	sub esp, 8
	push edi
	call _copy_cstr
	add esp, 12
	mov edx, [esp]
	test eax, eax
	jz .fail
	mov [edx + _Op.path2], eax
	// Exclusive owned sibling scratch path; never truncate the destination.
	sub esp, 4
	push edx
	push dword [edx + _Op.path2]
	call _alloc_tmp_path
	add esp, 12
	mov edx, [esp]
	test eax, eax
	jz .fail
	mov [edx + _Op.tmp_path], eax
	sub esp, 8
	push edx
	call _init_sync
	add esp, 12
	mov edx, [esp]
	test eax, eax
	jnz .fail
	sub esp, 8
	push edx
	call _spawn
	add esp, 12
	mov edx, [esp]
	if_abi win32_x86
		test eax, eax
		jz .spawnfail
	else
		test eax, eax
		jnz .spawnfail
	end
	sub esp, 4
	push edx
	push ebx
	call _commit_job
	add esp, 16
	xor eax, eax
	jmp .done
.invalid:
	mov eax, ERR_INVALID
	jmp .done
.busy:
	mov eax, ERR_BUSY
	jmp .done
.nomem:
	mov eax, ERR_NOMEM
	jmp .done
.fail:
	sub esp, 8
	push edx
	call _free_op
	add esp, 16
	mov eax, ERR_NOMEM
	jmp .done
.spawnfail:
	sub esp, 8
	push edx
	call _destroy_owned
	add esp, 16
	mov eax, ERR_SPAWN
.done:
	pop edi
	pop esi
	pop ebx
	ret

_snapshot:
	mov eax, [esp + 4]
	mov edx, [esp + 8]
	mov ecx, [eax + _Op.result]
	mov [edx + AsyncFileJob.result], ecx
	mov ecx, [eax + _Op.data]
	mov [edx + AsyncFileJob.data], ecx
	mov ecx, [eax + _Op.data_n]
	mov [edx + AsyncFileJob.length], ecx
	mov ecx, [eax + _Op.data_cap]
	mov [edx + AsyncFileJob.capacity], ecx
	mov dword [edx + AsyncFileJob.state], STATE_DONE
	ret

poll:
	push ebx
	mov ebx, [esp + 8]
	test ebx, ebx
	jz .invalid
	mov eax, [ebx + AsyncFileJob.op]
	test eax, eax
	jz .invalid
	sub esp, 4
	push eax
	call _lock
	add esp, 8
	mov eax, [ebx + AsyncFileJob.op]
	cmp dword [eax + _Op.state], STATE_DONE
	jne .running
	push ebx
	push eax
	call _snapshot
	add esp, 8
	mov ecx, 1
	jmp .unlock
.running:
	xor ecx, ecx
.unlock:
	push ecx
	push dword [ebx + AsyncFileJob.op]
	call _unlock
	add esp, 4
	pop eax
	pop ebx
	ret
.invalid:
	mov eax, ERR_INVALID
	pop ebx
	ret

wait:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 40
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz wait_invalid
	mov esi, [ebp + 12]
	mov edi, [ebp + 16]
	mov eax, [ebx + AsyncFileJob.op]
	test eax, eax
	jz wait_invalid
	mov [ebp - 16], eax
	sub esp, 4
	call _monotonic_ns
	add esp, 4
	cmp edx, 0
	jl wait_error
	if_abi win32_x86
		mov [ebp - 28], eax
		mov [ebp - 32], edx
		mov dword [ebp - 36], 0
	end
	add esi, eax
	adc edi, edx
	jnc .deadline_ok
	mov esi, 0xffffffff
	mov edi, 0xffffffff
.deadline_ok:
	mov [ebp - 20], esi
	mov [ebp - 24], edi
wait_loop:
	mov eax, [ebp - 16]
	push eax
	call _lock
	add esp, 4
	mov eax, [ebp - 16]
	cmp dword [eax + _Op.state], STATE_DONE
	jne wait_running
	sub esp, 12
	push ebx
	push eax
	call _snapshot
	add esp, 20
	mov eax, [ebp - 16]
	push eax
	call _unlock
	add esp, 4
	mov eax, 1
	jmp wait_done
wait_running:
	mov esi, [ebp + 12]
	mov edi, [ebp + 16]
	test esi, esi
	jnz wait_not_zero
	test edi, edi
	jnz wait_not_zero
	mov eax, [ebp - 16]
	push eax
	call _unlock
	add esp, 4
	jmp wait_timeout
wait_not_zero:
	cmp esi, 0xffffffff
	jne wait_finite
	cmp edi, 0xffffffff
	jne wait_finite
	if_abi sysv_x86
		mov eax, [ebp - 16]
		lea edx, [eax + _Op.mtx]
		lea ecx, [eax + _Op.cv]
		sub esp, 12
		push edx
		push ecx
		call _wait_cond
		add esp, 20
		mov eax, [ebp - 16]
		push eax
		call _unlock
		add esp, 4
	else
		mov eax, [ebp - 16]
		push eax
		call _unlock
		add esp, 4
		mov eax, [ebp - 16]
		push -1
		push dword [eax + _Op.sync]
		call [iat_WaitForSingleObject]
		test eax, eax
		jnz wait_error
	end
	jmp wait_loop
wait_finite:
	mov eax, [ebp - 16]
	push eax
	call _unlock
	add esp, 4
	sub esp, 4
	call _monotonic_ns
	add esp, 4
	cmp edx, 0
	jl wait_error
	if_abi win32_x86
		cmp edx, [ebp - 32]
		jb wait_clock_wrap
		ja wait_clock_new
		cmp eax, [ebp - 28]
		jae wait_clock_new
	wait_clock_wrap:
		add dword [ebp - 36], 1000000
	wait_clock_new:
		mov [ebp - 28], eax
		mov [ebp - 32], edx
		add edx, [ebp - 36]
	end
	mov esi, [ebp - 20]
	mov edi, [ebp - 24]
	cmp edi, edx
	jb wait_timeout
	ja wait_sleep_once
	cmp esi, eax
	jbe wait_timeout
wait_sleep_once:
	sub esi, eax
	sbb edi, edx
	if_abi win32_x86
		mov eax, [ebp - 16]
		push edi
		push esi
		push dword [eax + _Op.sync]
		call _sleep_window_ns
		add esp, 12
		cmp eax, -1
		je wait_error
	else
		sub esp, 4
		call _wait_sleep
		add esp, 4
	end
	jmp wait_loop
wait_timeout:
	xor eax, eax
wait_done:
	add esp, 40
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret
wait_error:
	mov eax, ERR_IO
	jmp wait_done
wait_invalid:
	mov eax, ERR_INVALID
	jmp wait_done

release:
	jmp _release_impl
_release_impl:
	push ebx
	push esi
	mov ebx, [esp + 12]
	test ebx, ebx
	jz .invalid
	mov eax, [ebx + AsyncFileJob.op]
	test eax, eax
	jz .zero
	mov esi, eax
	push eax
	call _lock
	mov eax, [esp]
	cmp dword [eax + _Op.state], STATE_DONE
	je .done_path
	mov dword [eax + _Op.abandoned], 1
	call _unlock
	add esp, 4
	jmp .zero
.done_path:
	call _unlock
	add esp, 4
	mov eax, esi
	push dword [eax + _Op.thread]
	call _worker_join
	add esp, 4
	test eax, eax
	jnz .join_failed
	push esi
	call _destroy_owned
	add esp, 4
	jmp .zero
.join_failed:
	mov eax, ERR_IO
	pop esi
	pop ebx
	ret
.zero:
	mov dword [ebx + AsyncFileJob.op], 0
	mov dword [ebx + AsyncFileJob.state], STATE_IDLE
	mov dword [ebx + AsyncFileJob.kind], KIND_NONE
	mov dword [ebx + AsyncFileJob.result], 0
	mov dword [ebx + AsyncFileJob.data], 0
	mov dword [ebx + AsyncFileJob.length], 0
	mov dword [ebx + AsyncFileJob.capacity], 0
	xor eax, eax
	pop esi
	pop ebx
	ret
.invalid:
	mov eax, ERR_INVALID
	pop esi
	pop ebx
	ret

abandon:
	jmp _release_impl
start_read:
	jmp read_start
start_write:
	jmp write_start
start_copy:
	jmp copy_start
end
