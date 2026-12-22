// Minimal Win32 adapter for bounded interval cancellation and wall-clock
// scheduling. It never touches the target process.
module_version 1, 0, 0

dll_import kernel, "KERNEL32.dll"
	GetTickCount64
	Sleep
	SetConsoleCtrlHandler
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

region data, align=8
g_cancel_flag: byte 0
end

region text
_cancel_handler:
	mov byte [rel g_cancel_flag], 1
	mov eax, 1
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
