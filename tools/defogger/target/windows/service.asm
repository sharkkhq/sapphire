// Minimal Win32 adapter for bounded interval cancellation and wall-clock
// scheduling. It never touches the target process.
module_version 1, 0, 0

dll_import kernel, "KERNEL32.dll"
	GetTickCount64
	Sleep
	SetConsoleCtrlHandler
	CreateEventW
	SetEvent
	WaitForSingleObject
end

contract iat_CreateEventW
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_SetEvent
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_WaitForSingleObject
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

contract iat_GetTickCount64
	callback
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_Sleep
	callback
	inputs abi.arg0
	outputs none
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_SetConsoleCtrlHandler
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function ticks_ms(): u64
contract ticks_ms
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function sleep_ms(ms: u32): u32
contract sleep_ms
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function install_cancel_handler(): u32
contract install_cancel_handler
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function cancel_requested(): u32
contract cancel_requested
	inputs none
	outputs abi.ret0
	clobbers flags
	stack_net 0
end
// hydro: function reset_cancel(): u32
contract reset_cancel
	inputs none
	outputs abi.ret0
	clobbers flags
	stack_net 0
end

// hydro: function install_debug_handler(): u32
contract install_debug_handler
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function cleanup_complete(): u32
contract cleanup_complete
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract _cancel_handler
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

region data, align=8
g_cleanup_event: qword 0
g_cancel_flag: byte 0
end

region text
_cancel_handler:
	mov byte [rel g_cancel_flag], 1
	// Windows can terminate the process as soon as its close handler returns.
	// Only the debug loop may continue events or change target state. Keep
	// this OS callback alive until the loop signals that cleanup has finished.
	cmp ecx, 2 // CTRL_CLOSE_EVENT; Ctrl+C and Break only request cancellation
	jb .done
	mov rcx, [rel g_cleanup_event]
	test rcx, rcx
	jz .done
	frame outargs 32 align 16
		mov edx, -1 // INFINITE; Windows enforces the console shutdown deadline
		call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
	end
.done:
	mov eax, 1
	ret
install_debug_handler:
	// One session per process. Retain this manual-reset event until process
	// exit so late or concurrent handlers can safely wait on the same handle.
	frame outargs 32 align 16
		xor ecx, ecx
		mov edx, 1
		xor r8d, r8d
		xor r9d, r9d
		call [iat_CreateEventW] // advise:contract iat_CreateEventW
		mov [rel g_cleanup_event], rax
		test rax, rax
		jz .done
		call install_cancel_handler
	.done:
	end
	ret
cleanup_complete:
	frame outargs 32 align 16
		mov rcx, [rel g_cleanup_event]
		call [iat_SetEvent] // advise:contract iat_SetEvent
	end
	ret
ticks_ms:
	frame outargs 32 align 16
		call [iat_GetTickCount64] // advise:contract iat_GetTickCount64
	end
	ret
sleep_ms:
	frame outargs 32 align 16
		call [iat_Sleep] // advise:contract iat_Sleep
		xor eax, eax
	end
	ret
install_cancel_handler:
	frame outargs 32 align 16
		lea rcx, [rel _cancel_handler]
		mov edx, 1
		call [iat_SetConsoleCtrlHandler] // advise:contract iat_SetConsoleCtrlHandler
	end
	ret
cancel_requested:
	movzx eax, byte [rel g_cancel_flag]
	ret
reset_cancel:
	mov byte [rel g_cancel_flag], 0
	xor eax, eax
	ret
end
