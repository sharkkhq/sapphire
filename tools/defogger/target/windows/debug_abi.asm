// Native Win64 seams used exclusively by explicit WOW64 debugging sessions.
module_version 1, 0, 0

dll_import debug_kernel, "KERNEL32.dll"
	OpenProcess
	DebugActiveProcess
	DebugActiveProcessStop
	DebugSetProcessKillOnExit
	WaitForDebugEvent
	ContinueDebugEvent
	Wow64GetThreadContext
	Wow64SetThreadContext
	SuspendThread
	ResumeThread
	WriteProcessMemory
	FlushInstructionCache
	GetStdHandle
	GetFileType
	PeekNamedPipe
	GetNumberOfConsoleInputEvents
	ReadConsoleInputW
end

contract iat_GetNumberOfConsoleInputEvents
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_ReadConsoleInputW
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function console_key(): i32
contract console_key
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

contract iat_OpenProcess
	callback
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_DebugActiveProcess
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_DebugActiveProcessStop
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_DebugSetProcessKillOnExit
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_WaitForDebugEvent
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_ContinueDebugEvent
	callback
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_Wow64GetThreadContext
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_Wow64SetThreadContext
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_SuspendThread
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_ResumeThread
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_WriteProcessMemory
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_FlushInstructionCache
	callback
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_GetStdHandle
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_GetFileType
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_PeekNamedPipe
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function open_process(pid: u32): u64
contract open_process
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function attach(pid: u32): u32
contract attach
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function detach(pid: u32): u32
contract detach
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function kill_on_exit(enabled: u32): u32
contract kill_on_exit
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function wait_event(event: *u8, timeout: u32): u32
contract wait_event
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function continue_event(pid: u32, tid: u32, status: u32): u32
contract continue_event
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function get_context(thread: u64, state: *u8): u32
contract get_context
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function set_context(thread: u64, state: *u8): u32
contract set_context
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function suspend_thread(thread: u64): u32
contract suspend_thread
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function resume_thread(thread: u64): u32
contract resume_thread
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function write_byte(process: u64, address: u32, value: u8): u32
contract write_byte
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function flush_code(process: u64, address: u32, len: u64): u32
contract flush_code
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function input_ready(): i32
contract input_ready
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

region text, align=16
open_process:
	frame outargs 32, align 16
		mov r8d, ecx
		xor edx, edx
		mov ecx, 0x100438 // synchronize, query, VM read/write/operation
		call [iat_OpenProcess] // advise:contract iat_OpenProcess
	end
	ret
attach:
	frame outargs 32, align 16
		call [iat_DebugActiveProcess] // advise:contract iat_DebugActiveProcess
	end
	ret
detach:
	frame outargs 32, align 16
		call [iat_DebugActiveProcessStop] // advise:contract iat_DebugActiveProcessStop
	end
	ret
kill_on_exit:
	frame outargs 32, align 16
		call [iat_DebugSetProcessKillOnExit] // advise:contract iat_DebugSetProcessKillOnExit
	end
	ret
wait_event:
	frame outargs 32, align 16
		call [iat_WaitForDebugEvent] // advise:contract iat_WaitForDebugEvent
	end
	ret
continue_event:
	frame outargs 32, align 16
		call [iat_ContinueDebugEvent] // advise:contract iat_ContinueDebugEvent
	end
	ret
get_context:
	frame outargs 32, align 16
		call [iat_Wow64GetThreadContext] // advise:contract iat_Wow64GetThreadContext
	end
	ret
set_context:
	frame outargs 32, align 16
		call [iat_Wow64SetThreadContext] // advise:contract iat_Wow64SetThreadContext
	end
	ret
suspend_thread:
	frame outargs 32, align 16
		call [iat_SuspendThread] // advise:contract iat_SuspendThread
	end
	ret
resume_thread:
	frame outargs 32, align 16
		call [iat_ResumeThread] // advise:contract iat_ResumeThread
	end
	ret
write_byte:
	frame outargs 48, locals(value: u8, done: u64), align 16
		mov edx, edx
		mov byte [rsp + frame.value], r8b
		lea r8, [rsp + frame.value]
		mov r9d, 1
		lea rax, [rsp + frame.done]
		mov [rsp + 32], rax
		call [iat_WriteProcessMemory] // advise:contract iat_WriteProcessMemory
		test eax, eax
		jz .done
		cmp qword [rsp + frame.done], 1
		sete al
		movzx eax, al
	.done:
	end
	ret
flush_code:
	frame outargs 32, align 16
		mov edx, edx
		call [iat_FlushInstructionCache] // advise:contract iat_FlushInstructionCache
	end
	ret

// Return -1 on closed input, 0 on idle, 1 on file/pipe data, 2/3 on ready/idle console.
input_ready:
	frame save rbx, outargs 48, locals(available: u32), align 16
		mov ecx, -10
		call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
		mov rbx, rax
		mov rcx, rax
		call [iat_GetFileType] // advise:contract iat_GetFileType
		cmp eax, 2
		je .console
		cmp eax, 3
		jne .read
		mov rcx, rbx
		xor edx, edx
		xor r8d, r8d
		xor r9d, r9d
		lea rax, [rsp + frame.available]
		mov [rsp + 32], rax
		mov qword [rsp + 40], 0
		call [iat_PeekNamedPipe] // advise:contract iat_PeekNamedPipe
		test eax, eax
		jz .closed
		xor eax, eax
		cmp dword [rsp + frame.available], 0
		je .done
	.read:
		mov eax, 1
		jmp .done
	.console:
		mov rcx, rbx
		lea rdx, [rsp + frame.available]
		call [iat_GetNumberOfConsoleInputEvents] // advise:contract iat_GetNumberOfConsoleInputEvents
		test eax, eax
		jz .read // redirected character device, e.g. NUL
		mov eax, 3
		cmp dword [rsp + frame.available], 0
		je .done
		mov eax, 2
		jmp .done
	.closed:
		mov eax, -1
	.done:
	end
	ret
// Read a single INPUT_RECORD after a readiness check. Line-oriented ReadFile
// would otherwise block the debug event pump until the user presses Enter.
console_key:
	frame outargs 32, locals(record: u8[20], count: u32), align 16
		mov ecx, -10
		call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
		mov rcx, rax
		lea rdx, [rsp + frame.record]
		mov r8d, 1
		lea r9, [rsp + frame.count]
		call [iat_ReadConsoleInputW] // advise:contract iat_ReadConsoleInputW
		test eax, eax
		jz .closed
		xor eax, eax
		cmp dword [rsp + frame.count], 1
		jne .done
		cmp word [rsp + frame.record], 1
		jne .done
		cmp dword [rsp + frame.record + 4], 0
		je .done
		movzx eax, word [rsp + frame.record + 14]
		jmp .done
	.closed:
		mov eax, -1
	.done:
	end
	ret
end
