// std/i386/proc.asm — 32-bit detached process API
// Layer 2. Import emits 0 bytes. Caller emits `text`; COFF import slots are linker-owned.
// C ABI: Linux symbols are i386 System V cdecl; Windows symbols use cdecl entry
// points and KERNEL32 stdcall imports. Pointers, handles and PID/session values
// are 32-bit. Negative returns are -errno/-Win32 error values.
module_version 1, 0, 0

DETACHED_NOT_IN_JOB = 0
DETACHED_IN_RESTRICTIVE_JOB = 2
DETACHED_IN_BREAKAWAY_JOB = 3
DETACHED_STDIO_INHERIT = 1 << 0

struct DetachedProc, layout=c
	handle: u32
	pid: u32
	session: u32
	status: u32
	exit_code: u32
	reserved0: u32
	reserved1: u32
end
assert DetachedProc.SIZE == 28

struct DetachedSpawn, layout=c
	path: ptr
	argv: ptr
	env: ptr
	cwd: ptr
	stdin_h: u32
	stdout_h: u32
	stderr_h: u32
	flags: u32
	reserved: u32
end
assert DetachedSpawn.SIZE == 36

// hydro: function detached_query(out: *DetachedProc): i32
contract detached_query
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
// hydro: function spawn_detached(options: *const DetachedSpawn, out: *DetachedProc): i32
contract spawn_detached
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end
// hydro: function detached_close(process: *DetachedProc): i32
contract detached_close
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

if_abi sysv_x86
	region text, align=16
	detached_query:
		push ebx
		mov ebx, [esp + 8]
		test ebx, ebx
		jz .dq_bad
		xor eax, eax
		mov [ebx + DetachedProc.handle], eax
		mov [ebx + DetachedProc.pid], eax
		mov [ebx + DetachedProc.session], eax
		mov dword [ebx + DetachedProc.status], DETACHED_NOT_IN_JOB
		mov [ebx + DetachedProc.exit_code], eax
		mov [ebx + DetachedProc.reserved0], eax
		mov [ebx + DetachedProc.reserved1], eax
		pop ebx
		ret
	.dq_bad:
		mov eax, -22
		pop ebx
		ret

	detached_close:
		push ebx
		mov ebx, [esp + 8]
		test ebx, ebx
		jz .dc_bad
		mov dword [ebx + DetachedProc.handle], 0
		xor eax, eax
		pop ebx
		ret
	.dc_bad:
		mov eax, -22
		pop ebx
		ret

		// Returns only after the CLOEXEC exec-handshake reaches EOF.  Child setup
		// failures are synchronously reported and the child is killed and reaped.
	spawn_detached:
		push ebp
		mov ebp, esp
		push ebx
		push esi
		push edi
		sub esp, 64
		mov ebx, [ebp + 8]
		mov edi, [ebp + 12]
		test ebx, ebx
		jz .sd_bad
		test edi, edi
		jz .sd_bad
		xor eax, eax
		mov ecx, DetachedProc.SIZE >> 2
	.le_zero:
		mov [edi + ecx * 4 - 4], eax
		dec ecx
		jnz .le_zero
		lea ebx, [ebp - 20]
		mov ecx, 0x80000
		mov eax, 331
		int 0x80
		test eax, eax
		js .sd_end
		mov eax, 2 // fork
		int 0x80
		test eax, eax
		js .sd_fork_error
		mov edi, [ebp + 12]
		test eax, eax
		jnz .sd_parent

		// Child: close the read end, create a session, chdir, stdio policy,
		// then close all unrelated descriptors and execve.  The remaining
		// write end stays CLOEXEC and is the exec success/failure channel.
		mov ebx, [ebp - 20]
		mov eax, 6
		int 0x80
		mov ebx, [ebp - 16]
		cmp ebx, 2
		ja .sd_session
		mov ecx, 1030
		mov edx, 3
		mov eax, 55
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
		mov ecx, eax
		mov ebx, [ebp - 16]
		mov eax, 6
		int 0x80
		mov [ebp - 16], ecx
	.sd_session:
		mov eax, 66
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
		mov eax, [ebp + 8]
		mov ebx, [eax + DetachedSpawn.cwd]
		test ebx, ebx
		jz .sd_stdio
		mov eax, 12
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
	.sd_stdio:
		mov eax, [ebp + 8]
		mov eax, [eax + DetachedSpawn.flags]
		and eax, DETACHED_STDIO_INHERIT
		jnz .sd_close_range
		call .sd_pic
	.sd_pic:
		pop ebx
		add ebx, _i386_dev_null - .sd_pic
		mov eax, 295
		mov ecx, ebx
		mov edx, 2
		xor esi, esi
		mov ebx, -100
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
		mov ebx, eax
		cmp ebx, 0
		je .sd_dup1
		mov ecx, 0
		xor edx, edx
		mov eax, 330
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
	.sd_dup1:
		cmp ebx, 1
		je .sd_dup2
		mov ecx, 1
		xor edx, edx
		mov eax, 330
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
	.sd_dup2:
		cmp ebx, 2
		je .sd_dup_done
		mov ecx, 2
		xor edx, edx
		mov eax, 330
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
	.sd_dup_done:
		cmp ebx, 2
		jbe .sd_close_range
		mov eax, 6
		int 0x80
	.sd_close_range:
		mov edx, [ebp - 16]
		cmp edx, 3
		jbe .sd_above
		mov ebx, 3
		mov ecx, edx
		dec ecx
		xor edx, edx
		mov eax, 436
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
	.sd_above:
		mov ebx, [ebp - 16]
		inc ebx
		mov ecx, -1
		xor edx, edx
		mov eax, 436
		int 0x80
		test eax, eax
		js .sd_child_fail_errno
		mov eax, [ebp + 8]
		mov ebx, [eax + DetachedSpawn.path]
		mov ecx, [eax + DetachedSpawn.argv]
		mov edx, [eax + DetachedSpawn.env]
		mov eax, 11
		int 0x80
	.sd_child_fail_errno:
		mov [ebp - 40], eax
	.sd_child_error:
		xor esi, esi
	.sd_child_write:
		mov ebx, [ebp - 16]
		lea ecx, [ebp - 40]
		add ecx, esi
		mov edx, 4
		sub edx, esi
		mov eax, 4
		int 0x80
		cmp eax, -4
		je .sd_child_write
		cmp eax, 0
		jle .sd_child_exit
		add esi, eax
		cmp esi, 4
		jb .sd_child_write
	.sd_child_exit:
		mov ebx, 127
		mov eax, 252
		int 0x80

	.sd_parent:
		mov esi, eax
		mov [ebp - 36], eax
		mov ebx, [ebp - 16]
		mov eax, 6
		int 0x80
		xor eax, eax
		mov [ebp - 40], eax
		mov dword [ebp - 44], 0
	.sd_read:
		mov ebx, [ebp - 20]
		lea ecx, [ebp - 40]
		add ecx, [ebp - 44]
		mov edx, 4
		sub edx, [ebp - 44]
		mov eax, 3
		int 0x80
		cmp eax, -4
		je .sd_read
		test eax, eax
		js .sd_failure
		jnz .sd_read_data
		cmp dword [ebp - 44], 0
		je .sd_success
		mov eax, -5
		jmp .sd_failure
	.sd_read_data:
		add [ebp - 44], eax
		cmp dword [ebp - 44], 4
		jb .sd_read
		mov eax, [ebp - 40]
		test eax, eax
		js .sd_failure
	.sd_bad_handshake:
		mov eax, -5
		jmp .sd_failure
	.sd_success:
		mov [edi + DetachedProc.pid], esi
		mov [edi + DetachedProc.session], esi
		mov dword [edi + DetachedProc.status], DETACHED_NOT_IN_JOB
		mov eax, esi
		jmp .sd_parent_close
	.sd_failure:
		push eax
		mov ebx, esi
		mov ecx, 9
		mov eax, 37
		int 0x80
		pop esi
	.sd_wait:
		mov eax, 7
		mov ebx, [ebp - 36]
		xor ecx, ecx
		xor edx, edx
		int 0x80
		cmp eax, -4
		je .sd_wait
		mov eax, esi
		jmp .sd_parent_close
	.sd_fork_error:
		push eax
		mov ebx, [ebp - 20]
		mov eax, 6
		int 0x80
		mov ebx, [ebp - 16]
		mov eax, 6
		int 0x80
		pop eax
		jmp .sd_end
	.sd_parent_close:
		push eax
		mov ebx, [ebp - 20]
		mov eax, 6
		int 0x80
		pop eax
		jmp .sd_end
	.sd_bad:
		mov eax, -22
	.sd_end:
		add esp, 64
		pop edi
		pop esi
		pop ebx
		pop ebp
		ret

	_i386_dev_null:
		byte "/dev/null", 0
	end
end
if_abi win32_x86
	_CREATE_SUSPENDED = 4
	_CREATE_NO_WINDOW = 0x08000000
	_CREATE_BREAKAWAY_FROM_JOB = 0x01000000
	_EXTENDED_STARTUPINFO_PRESENT = 0x00080000
	_STARTF_USESTDHANDLES = 0x00000100
	_JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9
	_JOB_LIMIT_BREAKAWAY_OK = 0x00000800
	_JOB_LIMIT_SILENT_BREAKAWAY_OK = 0x00001000
	_ERROR_ACCESS_DENIED = 5
	_ERROR_INVALID_PARAMETER = 87
	_ERROR_INSUFFICIENT_BUFFER = 122
	_PROC_THREAD_ATTRIBUTE_HANDLE_LIST = 0x00020002

	struct JobExtendedLimits32, layout=packed
		process_user_time: u64
		job_user_time: u64
		limit_flags: u32
		minimum_working_set: u32
		maximum_working_set: u32
		active_process_limit: u32
		affinity: u32
		priority_class: u32
		scheduling_class: u32
		basic_tail: u32
		io_counters: u8[48]
		process_memory_limit: u32
		job_memory_limit: u32
		peak_process_memory: u32
		peak_job_memory: u32
	end
	assert JobExtendedLimits32.SIZE == 112
	assert JobExtendedLimits32.limit_flags == 16

	struct StartupInfoA32, layout=packed
		cb: u32
		reserved_start: u32
		desktop: u32
		title: u32
		x: u32
		y: u32
		x_size: u32
		y_size: u32
		x_count_chars: u32
		y_count_chars: u32
		fill_attributes: u32
		flags: u32
		show_window: u16
		reserved0: u16
		reserved1: u32
		standard_input: u32
		standard_output: u32
		standard_error: u32
	end
	assert StartupInfoA32.SIZE == 68
	assert StartupInfoA32.flags == 44
	assert StartupInfoA32.standard_input == 56
	assert StartupInfoA32.standard_output == 60
	assert StartupInfoA32.standard_error == 64

	struct StartupInfoExA32, layout=packed
		startup: StartupInfoA32
		attribute_list: u32
	end
	assert StartupInfoExA32.SIZE == 72
	assert StartupInfoExA32.attribute_list == 68

	struct ProcessInformation32, layout=c
		process: u32
		thread: u32
		pid: u32
		thread_id: u32
	end
	assert ProcessInformation32.SIZE == 16

	// Stack fields live entirely below the three cdecl saves at ebp-4..-12.
	struct LaunchFrame, layout=c
		child: ProcessInformation32
		policy: DetachedProc
		handles: u32[3]
		startup: StartupInfoExA32
		attributes: ptr
		ready: u32
		attribute_bytes: u32
		handle_count: u32
		error: u32
		child_in_job: u32
	end
	_FRAME = 12 + LaunchFrame.SIZE
	assert LaunchFrame.child_in_job + 4 <= LaunchFrame.SIZE

	dll_import i386proc, "KERNEL32.dll"
		GetCurrentProcess, stdcall 0
		IsProcessInJob, stdcall 12
		QueryInformationJobObject, stdcall 20
		GetLastError, stdcall 0
		CreateProcessA, stdcall 40
		CloseHandle, stdcall 4
		ResumeThread, stdcall 4
		TerminateProcess, stdcall 8
		InitializeProcThreadAttributeList, stdcall 16
		UpdateProcThreadAttribute, stdcall 28
		DeleteProcThreadAttributeList, stdcall 4
		LocalAlloc, stdcall 8
		LocalFree, stdcall 4
	end

	// Win32 imports are stdcall; the three public entry points remain cdecl.
	region text, align=16
	detached_query:
		push ebp
		mov ebp, esp
		push ebx
		sub esp, 120
		mov ebx, [ebp + 8]
		test ebx, ebx
		jz .wdq_bad
		xor eax, eax
		mov [ebx + DetachedProc.handle], eax
		mov [ebx + DetachedProc.pid], eax
		mov [ebx + DetachedProc.session], eax
		mov dword [ebx + DetachedProc.status], DETACHED_NOT_IN_JOB
		mov [ebx + DetachedProc.exit_code], eax
		mov [ebx + DetachedProc.reserved0], eax
		mov [ebx + DetachedProc.reserved1], eax
		call [iat_GetCurrentProcess]
		lea ecx, [ebp - 8]
		push ecx
		push 0
		push eax
		call [iat_IsProcessInJob]
		test eax, eax
		jz .wdq_error
		cmp dword [ebp - 8], 0
		je .wdq_ok
		push 0
		lea eax, [ebp - 120]
		push JobExtendedLimits32.SIZE
		push eax
		push _JOB_OBJECT_EXTENDED_LIMIT_INFORMATION
		push 0
		call [iat_QueryInformationJobObject]
		test eax, eax
		jz .wdq_error
		mov eax, [ebp - 120 + JobExtendedLimits32.limit_flags]
		mov [ebx + DetachedProc.reserved0], eax
		mov ecx, DETACHED_IN_RESTRICTIVE_JOB
		test eax, _JOB_LIMIT_BREAKAWAY_OK | _JOB_LIMIT_SILENT_BREAKAWAY_OK
		jz .wdq_store
		mov ecx, DETACHED_IN_BREAKAWAY_JOB
	.wdq_store:
		mov [ebx + DetachedProc.status], ecx
	.wdq_ok:
		xor eax, eax
		jmp .wdq_end
	.wdq_error:
		call [iat_GetLastError]
		neg eax
		jmp .wdq_end
	.wdq_bad:
		mov eax, -_ERROR_INVALID_PARAMETER
	.wdq_end:
		add esp, 120
		pop ebx
		pop ebp
		ret

	spawn_detached:
		push ebp
		mov ebp, esp
		push ebx
		push esi
		push edi
		sub esp, LaunchFrame.SIZE
		mov dword [ebp - _FRAME + LaunchFrame.attributes], 0
		mov dword [ebp - _FRAME + LaunchFrame.ready], 0
		mov dword [ebp - _FRAME + LaunchFrame.attribute_bytes], 0
		mov dword [ebp - _FRAME + LaunchFrame.handle_count], 0
		mov dword [ebp - _FRAME + LaunchFrame.error], 0
		mov ebx, [ebp + 8]
		mov edi, [ebp + 12]
		test edi, edi
		jz .ws_bad
		xor eax, eax
		mov ecx, DetachedProc.SIZE >> 2
	.ws_zero:
		mov [edi + ecx * 4 - 4], eax
		dec ecx
		jnz .ws_zero
		test ebx, ebx
		jz .ws_bad
		lea eax, [ebp - _FRAME + LaunchFrame.policy]
		push eax
		call detached_query
		add esp, 4
		test eax, eax
		js .ws_end
		cmp dword [ebp - _FRAME + LaunchFrame.policy + DetachedProc.status], DETACHED_IN_RESTRICTIVE_JOB
		je .ws_denied
		mov esi, _CREATE_SUSPENDED | _CREATE_NO_WINDOW
		cmp dword [ebp - _FRAME + LaunchFrame.policy + DetachedProc.status], DETACHED_IN_BREAKAWAY_JOB
		jne .ws_build
		mov eax, [ebp - _FRAME + LaunchFrame.policy + DetachedProc.reserved0]
		test eax, _JOB_LIMIT_BREAKAWAY_OK
		jz .ws_build
		or esi, _CREATE_BREAKAWAY_FROM_JOB
	.ws_build:
		lea eax, [ebp - _FRAME + LaunchFrame.startup]
		mov ecx, StartupInfoExA32.SIZE >> 2
		xor edx, edx
	.ws_zero_si:
		mov [eax + ecx * 4 - 4], edx
		dec ecx
		jnz .ws_zero_si
		mov dword [ebp - _FRAME + LaunchFrame.startup], StartupInfoA32.SIZE
		mov eax, [ebx + DetachedSpawn.flags]
		and eax, DETACHED_STDIO_INHERIT
		jz .ws_create
		mov ecx, 0
		lea edx, [ebp - _FRAME + LaunchFrame.handles]
		mov eax, [ebx + DetachedSpawn.stdin_h]
		test eax, eax
		jz .ws_hout
		mov [edx + ecx * 4], eax
		inc ecx
	.ws_hout:
		mov eax, [ebx + DetachedSpawn.stdout_h]
		test eax, eax
		jz .ws_herr
		mov [edx + ecx * 4], eax
		inc ecx
	.ws_herr:
		mov eax, [ebx + DetachedSpawn.stderr_h]
		test eax, eax
		jz .ws_hdone
		mov [edx + ecx * 4], eax
		inc ecx
	.ws_hdone:
		test ecx, ecx
		jz .ws_bad
		mov dword [ebp - _FRAME + LaunchFrame.startup + StartupInfoA32.flags], _STARTF_USESTDHANDLES
		mov eax, [ebx + DetachedSpawn.stdin_h]
		mov [ebp - _FRAME + LaunchFrame.startup + StartupInfoA32.standard_input], eax
		mov eax, [ebx + DetachedSpawn.stdout_h]
		mov [ebp - _FRAME + LaunchFrame.startup + StartupInfoA32.standard_output], eax
		mov eax, [ebx + DetachedSpawn.stderr_h]
		mov [ebp - _FRAME + LaunchFrame.startup + StartupInfoA32.standard_error], eax
		mov [ebp - _FRAME + LaunchFrame.handle_count], ecx
		lea eax, [ebp - _FRAME + LaunchFrame.attribute_bytes]
		push eax
		push 0
		push 1
		push 0
		call [iat_InitializeProcThreadAttributeList]
		test eax, eax
		jnz .ws_bad
		call [iat_GetLastError]
		cmp eax, _ERROR_INSUFFICIENT_BUFFER
		jne .ws_error
		push dword [ebp - _FRAME + LaunchFrame.attribute_bytes]
		push 0
		call [iat_LocalAlloc]
		test eax, eax
		jz .ws_attr_error
		mov [ebp - _FRAME + LaunchFrame.attributes], eax
		lea ecx, [ebp - _FRAME + LaunchFrame.attribute_bytes]
		push ecx
		push 0
		push 1
		push eax
		call [iat_InitializeProcThreadAttributeList]
		test eax, eax
		jz .ws_attr_error
		mov dword [ebp - _FRAME + LaunchFrame.ready], 1
		mov eax, [ebp - _FRAME + LaunchFrame.handle_count]
		shl eax, 2
		push 0
		push 0
		push eax
		lea eax, [ebp - _FRAME + LaunchFrame.handles]
		push eax
		push _PROC_THREAD_ATTRIBUTE_HANDLE_LIST
		push 0
		push dword [ebp - _FRAME + LaunchFrame.attributes]
		call [iat_UpdateProcThreadAttribute]
		test eax, eax
		jz .ws_attr_error
		mov eax, [ebp - _FRAME + LaunchFrame.attributes]
		mov [ebp - _FRAME + LaunchFrame.startup + StartupInfoExA32.attribute_list], eax
		mov dword [ebp - _FRAME + LaunchFrame.startup], StartupInfoExA32.SIZE
		or esi, _EXTENDED_STARTUPINFO_PRESENT
	.ws_create:
		lea eax, [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.process]
		push eax
		lea eax, [ebp - _FRAME + LaunchFrame.startup]
		push eax
		push dword [ebx + DetachedSpawn.cwd]
		push dword [ebx + DetachedSpawn.env]
		push esi
		mov eax, [ebx + DetachedSpawn.flags]
		and eax, DETACHED_STDIO_INHERIT
		setnz al
		movzx eax, al
		push eax
		push 0
		push 0
		push dword [ebx + DetachedSpawn.path]
		push 0
		call [iat_CreateProcessA]
		test eax, eax
		jz .ws_create_error
		lea eax, [ebp - _FRAME + LaunchFrame.child_in_job]
		push eax
		push 0
		push dword [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.process]
		call [iat_IsProcessInJob]
		test eax, eax
		jz .ws_child_error
		cmp dword [ebp - _FRAME + LaunchFrame.child_in_job], 0
		jne .ws_child_job
		push dword [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.thread]
		call [iat_ResumeThread]
		cmp eax, -1
		je .ws_child_error
		mov eax, [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.process]
		mov [edi + DetachedProc.handle], eax
		mov eax, [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.pid]
		mov [edi + DetachedProc.pid], eax
		mov eax, [ebp - _FRAME + LaunchFrame.policy + DetachedProc.status]
		mov [edi + DetachedProc.status], eax
		push dword [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.thread]
		call [iat_CloseHandle]
		cmp dword [ebp - _FRAME + LaunchFrame.ready], 0
		je .ws_success
		push dword [ebp - _FRAME + LaunchFrame.attributes]
		call [iat_DeleteProcThreadAttributeList]
		push dword [ebp - _FRAME + LaunchFrame.attributes]
		call [iat_LocalFree]
	.ws_success:
		mov eax, [edi + DetachedProc.pid]
		jmp .ws_end
	.ws_child_job:
		mov dword [ebp - _FRAME + LaunchFrame.error], _ERROR_ACCESS_DENIED
		jmp .ws_terminate
	.ws_child_error:
		call [iat_GetLastError]
		mov [ebp - _FRAME + LaunchFrame.error], eax
	.ws_terminate:
		push 0x5a
		push dword [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.process]
		call [iat_TerminateProcess]
		push dword [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.thread]
		call [iat_CloseHandle]
		push dword [ebp - _FRAME + LaunchFrame.child + ProcessInformation32.process]
		call [iat_CloseHandle]
		jmp .ws_cleanup
	.ws_create_error:
		call [iat_GetLastError]
		mov [ebp - _FRAME + LaunchFrame.error], eax
		jmp .ws_cleanup
	.ws_attr_error:
		call [iat_GetLastError]
		mov [ebp - _FRAME + LaunchFrame.error], eax
	.ws_cleanup:
		cmp dword [ebp - _FRAME + LaunchFrame.ready], 0
		jz .ws_free
		push dword [ebp - _FRAME + LaunchFrame.attributes]
		call [iat_DeleteProcThreadAttributeList]
	.ws_free:
		mov eax, [ebp - _FRAME + LaunchFrame.attributes]
		test eax, eax
		jz .ws_error_result
		push eax
		call [iat_LocalFree]
	.ws_error_result:
		mov eax, [ebp - _FRAME + LaunchFrame.error]
		neg eax
		jmp .ws_end
	.ws_denied:
		mov eax, -_ERROR_ACCESS_DENIED
		jmp .ws_end
	.ws_error:
		neg eax
		jmp .ws_end
	.ws_bad:
		mov eax, -_ERROR_INVALID_PARAMETER
	.ws_end:
		add esp, LaunchFrame.SIZE
		pop edi
		pop esi
		pop ebx
		pop ebp
		ret

	detached_close:
		push ebp
		mov ebp, esp
		push ebx
		mov ebx, [ebp + 8]
		test ebx, ebx
		jz .wdc_bad
		mov eax, [ebx + DetachedProc.handle]
		test eax, eax
		jz .wdc_ok
		push eax
		call [iat_CloseHandle]
		test eax, eax
		jz .wdc_error
		mov dword [ebx + DetachedProc.handle], 0
	.wdc_ok:
		xor eax, eax
		jmp .wdc_end
	.wdc_error:
		call [iat_GetLastError]
		neg eax
		jmp .wdc_end
	.wdc_bad:
		mov eax, -_ERROR_INVALID_PARAMETER
	.wdc_end:
		pop ebx
		pop ebp
		ret
	end
end
