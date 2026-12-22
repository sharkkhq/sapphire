// Read-only Windows target. A session owns one process handle, never a debug
// object: closing it cannot suspend or terminate the inspected application.
module_version 1, 0, 0

struct MemoryRegion, layout=c
	base: u64
	allocation_base: u64
	allocation_protect: u32
	partition: u16
	pad: u16
	size: u64
	state: u32
	protect: u32
	kind: u32
	reserved: u32
end
assert MemoryRegion.SIZE == 48
assert MemoryRegion.size == 24
assert MemoryRegion.kind == 40

struct ThreadEntry, layout=c
	size: u32
	usage: u32
	id: u32
	owner: u32
	base_priority: i32
	delta_priority: i32
	flags: u32
end
assert ThreadEntry.SIZE == 28
assert ThreadEntry.id == 8
assert ThreadEntry.owner == 12

dll_import kernel, "KERNEL32.dll"
	GetCommandLineA
	GetLastError
	OpenProcess
	CloseHandle
	IsWow64Process
	VirtualQueryEx
	ReadProcessMemory
	WaitForSingleObject
	CreateToolhelp32Snapshot
	Thread32First
	Thread32Next
	OpenThread
end

dll_import ntdll, "ntdll.dll"
	NtQueryInformationProcess
	NtQueryInformationThread
end

contract iat_GetCommandLineA
	callback
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_GetLastError
	callback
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
contract iat_CloseHandle
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_IsWow64Process
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_VirtualQueryEx
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_ReadProcessMemory
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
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
contract iat_CreateToolhelp32Snapshot
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_Thread32First
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_Thread32Next
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_OpenThread
	callback
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_NtQueryInformationProcess
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_NtQueryInformationThread
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

// hydro: function command_line(): *const u8
contract command_line
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function last_error(): u32
contract last_error
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function attach(pid: u32): u64
contract attach
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function detach(handle: u64): u32
contract detach
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function wow64(handle: u64, result: *u32): u32
contract wow64
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function query(handle: u64, address: u64, result: *MemoryRegion): u64
contract query
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function read(handle: u64, address: u64, dst: *u8, count: u64): u64
contract read
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function wait_zero(handle: u64): u32
contract wait_zero
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function peb32(handle: u64): u64
contract peb32
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function snapshot_threads(): u64
contract snapshot_threads
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function thread_first(snapshot: u64, entry: *ThreadEntry): u32
contract thread_first
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function thread_next(snapshot: u64, entry: *ThreadEntry): u32
contract thread_next
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function open_thread(id: u32): u64
contract open_thread
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
// hydro: function thread_teb(handle: u64, teb: *u64): u32
contract thread_teb
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

region text
command_line:
	frame outargs 32 align 16
		call [iat_GetCommandLineA] // advise:contract iat_GetCommandLineA
	end
	ret
last_error:
	frame outargs 32 align 16
		call [iat_GetLastError] // advise:contract iat_GetLastError
	end
	ret
attach:
	frame outargs 32 align 16
		mov r8d, ecx
		xor edx, edx
		mov ecx, 0x100000 | 0x0400 | 0x10 // SYNCHRONIZE | QUERY_INFORMATION | VM_READ
		call [iat_OpenProcess] // advise:contract iat_OpenProcess
	end
	ret
detach:
	frame outargs 32 align 16
		call [iat_CloseHandle] // advise:contract iat_CloseHandle
	end
	ret
wow64:
	frame outargs 32 align 16
		call [iat_IsWow64Process] // advise:contract iat_IsWow64Process
	end
	ret
query:
	frame outargs 32 align 16
		mov r9d, MemoryRegion.SIZE
		call [iat_VirtualQueryEx] // advise:contract iat_VirtualQueryEx
	end
	ret
read:
	frame outargs 48, locals(copied: u64), align 16
		lea rax, [rsp + frame.copied]
		mov [rsp + 32], rax
		call [iat_ReadProcessMemory] // advise:contract iat_ReadProcessMemory
		test eax, eax
		jz .failed
		mov rax, [rsp + frame.copied]
		jmp .done
	.failed:
		xor eax, eax
	.done:
	end
	ret
wait_zero:
	frame outargs 32 align 16
		xor edx, edx
		call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
	end
	ret
peb32:
	frame outargs 48, locals(peb: u64), align 16
		mov qword [rsp + frame.peb], 0
		mov edx, 26 // ProcessWow64Information
		lea r8, [rsp + frame.peb]
		mov r9d, 8
		mov qword [rsp + 32], 0
		call [iat_NtQueryInformationProcess] // advise:contract iat_NtQueryInformationProcess
		test eax, eax
		jnz .failed
		mov rax, [rsp + frame.peb]
		mov rdx, rax
		shr rdx, 32
		test rdx, rdx
		jnz .failed
		test rax, rax
		jz .failed
		jmp .done
	.failed:
		xor eax, eax
	.done:
	end
	ret
snapshot_threads:
	frame outargs 32 align 16
		mov ecx, 4 // TH32CS_SNAPTHREAD
		xor edx, edx
		call [iat_CreateToolhelp32Snapshot] // advise:contract iat_CreateToolhelp32Snapshot
		cmp rax, -1
		jne .ok
		xor eax, eax
	.ok:
	end
	ret
thread_first:
	frame outargs 32 align 16
		mov dword [rdx], ThreadEntry.SIZE
		call [iat_Thread32First] // advise:contract iat_Thread32First
		test eax, eax
		setne al
		movzx eax, al
	end
	ret
thread_next:
	frame outargs 32 align 16
		mov dword [rdx], ThreadEntry.SIZE
		call [iat_Thread32Next] // advise:contract iat_Thread32Next
		test eax, eax
		setne al
		movzx eax, al
	end
	ret
open_thread:
	frame outargs 32 align 16
		mov r8d, ecx
		mov ecx, 0x40 // THREAD_QUERY_INFORMATION
		xor edx, edx
		call [iat_OpenThread] // advise:contract iat_OpenThread
	end
	ret
thread_teb:
	frame outargs 48, locals(tbi: u8[48], out: u64), align 16
		mov [rsp + frame.out], rdx
		xor edx, edx // ThreadBasicInformation
		lea r8, [rsp + frame.tbi]
		mov r9d, 48
		mov qword [rsp + 32], 0
		call [iat_NtQueryInformationThread] // advise:contract iat_NtQueryInformationThread
		test eax, eax
		jnz .failed
		mov rdx, [rsp + frame.out]
		mov rax, [rsp + frame.tbi + 8]
		mov [rdx], rax
		mov eax, 1
		jmp .done
	.failed:
		xor eax, eax
	.done:
	end
	ret
end
