// Internal callers use six SysV argument registers. Only Win32 and the
// native win32_fs entry points receive Microsoft registers and home space.
import "std/os/win32_fs.asm" as files
import "std/abi/win32.asm" as win
import "std/os/win32_proc.asm" as child

contract iat_GetTempFileNameA // advise:abi win64_x64
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_VirtualAlloc // advise:abi win64_x64
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_GetFullPathNameA // advise:abi win64_x64
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_GetModuleFileNameA // advise:abi win64_x64
	callback
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract _list_dir
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract temp_file
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _temp_file
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract _command_line
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _spawn
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract _spawn_wait
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract _allocate
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract remap
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _write_fd
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract _write_file
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract read
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _read
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract open_read
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract close
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract full_path
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers rax, rcx, rdx, rsi, rdi, r10, r11, flags
	stack_net 0
end
contract _full_path
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end

list_dir:
	lea r11, [rel _list_dir]
	jmp _bridge
_list_dir:
	frame save rbx, rbp, r12, r13, r14, outargs 32, locals(entry: win.Win32FindDataA), align 16
		lea rsi, [rel .wildcard]
		call sys.path_join
		mov rcx, rax
		lea rdx, [rsp + frame.entry]
		call files.find_first
		cmp rax, -1
		je .error
		mov rbx, rax
		mov edi, 512
		call sys.alloc
		mov rbp, rax
		xor r12d, r12d
		mov r13d, 512
		lea r14, [rsp + frame.entry + win.Win32FindDataA.file_name]
	.next:
		cmp byte [r14], '.'
		jne .append
		cmp byte [r14 + 1], 0
		je .advance
		cmp word [r14 + 1], '.'
		je .advance
	.append:
		cmp r12, r13
		jb .copy
		add r13, r13
		mov rdi, r13
		call sys.alloc
		mov rdi, rax
		mov rsi, rbp
		mov rcx, r12
		rep movsb
		mov rbp, rax
	.copy:
		mov rdi, r14
		call sys.strlen
		mov rsi, rax
		mov rdi, r14
		call sys.strndup
		mov [rbp + r12], rax
		xor eax, eax
		test dword [rsp + frame.entry + win.Win32FindDataA.file_attributes], win.FILE_ATTRIBUTE_DIRECTORY
		setnz al
		mov [rbp + r12 + 8], rax
		add r12, 16
	.advance:
		mov rcx, rbx
		lea rdx, [rsp + frame.entry]
		call files.find_next
		test eax, eax
		jnz .next
		call [spine.iat_GetLastError] // advise:contract files.iat_GetLastError
		mov r14d, eax
		mov rcx, rbx
		call files.find_close
		cmp r14d, win.ERROR_NO_MORE_FILES
		jne .error
		mov rax, rbp
		mov rdx, r12
		shr rdx, 4
		jmp .done
	.error:
		xor eax, eax
		xor edx, edx
	.done:
	end
	ret
.wildcard: byte "*", 0

temp_file:
	lea r11, [rel _temp_file]
	jmp _bridge
_temp_file:
	frame save rbx, outargs 32, locals(directory: u8[win.MAX_PATH]), align 16
		mov rbx, rdi
		lea rcx, [rsp + frame.directory]
		mov edx, win.MAX_PATH
		call files.get_temp_path
		test eax, eax
		jz .failed
		cmp eax, win.MAX_PATH - 14
		ja .failed
		lea rcx, [rsp + frame.directory]
		lea rdx, [rel .prefix]
		xor r8d, r8d
		mov r9, rbx
		call [spine.iat_GetTempFileNameA] // advise:contract iat_GetTempFileNameA
		test eax, eax
		jnz .done
	.failed:
		mov byte [rbx], 0
		xor eax, eax
	.done:
	end
	ret
.prefix: byte "sap", 0

_command_line:
	frame save rbx, align 16
		mov rbx, rdi
		mov rsi, rdi
		mov edi, 1
	.size:
		lodsq
		test rax, rax
		jz .allocate
		add rdi, 3
	.count:
		cmp byte [rax], 0
		je .size
		inc rax
		add rdi, 2
		jmp .count
	.allocate:
		call sys.alloc
		mov rdi, rax
		mov rdx, rax
	.arg:
		mov rsi, [rbx]
		add rbx, 8
		test rsi, rsi
		jz .done
		cmp rdi, rdx
		je .open
		mov byte [rdi], 32
		inc rdi
	.open:
		mov byte [rdi], 34
		inc rdi
		xor ecx, ecx
	.char:
		lodsb
		cmp al, 92
		jne .other
		stosb
		inc rcx
		jmp .char
	.other:
		test al, al
		jz .escape
		cmp al, 34
		jne .copy
		inc rcx
	.escape:
		mov r8b, al
		mov al, 92
		rep stosb
		mov al, r8b
		test al, al
		jnz .copy
		mov al, 34
		stosb
		jmp .arg
	.copy:
		stosb
		xor ecx, ecx
		jmp .char
	.done:
		mov byte [rdi], 0
		mov rax, rdx
	end
	ret

_spawn:
	frame save rbx, rbp, r12, r13, r14, outargs 80, locals(startup: win.StartupInfoA), align 16
		mov rbx, rdi
		mov rbp, rdx
		mov r12, rcx
		mov r13, r8
		mov rdi, rsi
		call _command_line
		mov r14, rax
		lea rdi, [rsp + frame.startup]
		xor eax, eax
		mov ecx, win.StartupInfoA.SIZE
		rep stosb
		mov dword [rsp + frame.startup + win.StartupInfoA.cb], win.StartupInfoA.SIZE
		test rbp, rbp
		jz .start
		mov dword [rsp + frame.startup + win.StartupInfoA.dw_flags], win.STARTF_USESTDHANDLES
		mov [rsp + frame.startup + win.StartupInfoA.h_std_input], rbp
		mov [rsp + frame.startup + win.StartupInfoA.h_std_output], r12
		mov ecx, win.STD_ERROR_HANDLE
		call [spine.iat_GetStdHandle] // advise:contract child.iat_GetStdHandle
		mov [rsp + frame.startup + win.StartupInfoA.h_std_error], rax
	.start:
		mov rcx, rbx
		mov rdx, r14
		xor r8d, r8d
		xor r9d, r9d
		mov qword [rsp + 32], 1
		mov qword [rsp + 40], 0
		mov qword [rsp + 48], 0
		mov qword [rsp + 56], 0
		lea rax, [rsp + frame.startup]
		mov [rsp + 64], rax
		mov [rsp + 72], r13
		call [spine.iat_CreateProcessA] // advise:contract child.iat_CreateProcessA
	end
	ret

spawn_wait:
	lea r11, [rel _spawn_wait]
	jmp _bridge
_spawn_wait:
	frame save rbx, outargs 32, locals(process: child.WinProcess, code: u32), align 16
		xor edx, edx
		xor ecx, ecx
		lea r8, [rsp + frame.process]
		call _spawn
		mov rbx, -1
		test eax, eax
		jz .done
		lea rcx, [rsp + frame.process]
		mov edx, -1
		call child.wait
		test eax, eax
		jnz .close
		lea rcx, [rsp + frame.process]
		lea rdx, [rsp + frame.code]
		call child.exit_code
		test eax, eax
		jz .close
		mov ebx, [rsp + frame.code]
	.close:
		lea rcx, [rsp + frame.process]
		call child.close
	.done:
		mov rax, rbx
	end
	ret

include once "solver_windows_x64.asm" as solver_x64
alias spawn_pipe = solver_x64.spawn_pipe
alias solver_proc_query = solver_x64.solver_proc_query
alias solver_proc_close = solver_x64.solver_proc_close

contract iat_ExitProcess // advise:abi win64_x64
	callback
	inputs abi.arg0
	clobbers abi.volatile, flags
	noreturn
end
exit:
	mov ecx, edi
	and rsp, -16
	sub rsp, 32
	call [spine.iat_ExitProcess] // advise:contract iat_ExitProcess

contract iat_GetACP // advise:abi win64_x64
	callback
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_GetCommandLineW // advise:abi win64_x64
	callback
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_CommandLineToArgvW // advise:abi win64_x64
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_WideCharToMultiByte // advise:abi win64_x64
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract arguments
	inputs state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
arguments:
	frame save rbx, rbp, r12, r13, r14, outargs 64, locals(count: u32), align 16
		call [spine.iat_GetACP] // advise:contract iat_GetACP
		cmp eax, 65001
		jne .error
		call [spine.iat_GetCommandLineW] // advise:contract iat_GetCommandLineW
		mov rcx, rax
		lea rdx, [rsp + frame.count]
		call [spine.iat_CommandLineToArgvW] // advise:contract iat_CommandLineToArgvW
		test rax, rax
		jz .error
		mov rbx, rax
		mov ebp, [rsp + frame.count]
		xor r12d, r12d
	.loop:
		cmp r12, rbp
		jae .done
		mov r13, [rbx + r12 * 8]
		xor r14d, r14d
		xor eax, eax
	.encode:
		mov ecx, 65001
		mov edx, 0x80
		mov r8, r13
		mov r9d, -1
		mov [rsp + 32], rax
		mov [rsp + 40], r14
		mov qword [rsp + 48], 0
		mov qword [rsp + 56], 0
		call [spine.iat_WideCharToMultiByte] // advise:contract iat_WideCharToMultiByte
		test eax, eax
		jz .error
		test r14, r14
		jnz .next
		mov r14d, eax
		mov edi, eax
		call sys.alloc
		mov [rbx + r12 * 8], rax
		jmp .encode
	.next:
		inc r12
		jmp .loop
	.error:
		mov edi, 2
		lea rsi, [rel .message]
		call sys.write_cstr
		mov edi, 2
		call exit
	.done:
		mov rax, rbp
		mov rdx, rbx
	end
	ret

.message: byte "fatal: Windows UTF-8 command-line conversion unavailable\n", 0

// Preserve the narrower compiler syscall clobber set across OS calls.
_bridge:
	frame save r8, r9, r10, xmm0..xmm5, outargs 32, align 16
		call r11
	end
	ret

mmap_anon:
	lea r11, [rel _allocate]
	jmp _bridge
_allocate:
	frame outargs 32, align 16
		lea rdx, [rdi + 16383]
		and rdx, -16384
		cmp rdx, rdi
		jb .failed
		xor ecx, ecx
		mov r8d, 0x3000
		mov r9d, 4
		call [spine.iat_VirtualAlloc] // advise:contract iat_VirtualAlloc
		test rax, rax
		jnz .done
	.failed:
		mov edi, 2
		lea rsi, [rel .message]
		call sys.write_cstr
		mov edi, 2
		call exit
	.done:
	end
	ret
.message: byte "fatal: VirtualAlloc failed\n", 0
contract iat_VirtualFree // advise:abi win64_x64
	callback
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
munmap_anon:
	frame save r8, r9, r10, xmm0..xmm5, outargs 32, align 16
		mov rcx, rdi
		xor edx, edx
		mov r8d, 0x8000
		call [spine.iat_VirtualFree] // advise:contract iat_VirtualFree
	end
	ret
remap:
	frame save rbx, rbp, r12, align 16
		mov rbx, rdi
		mov rbp, rsi
		mov rdi, rdx
		call mmap_anon
		mov r12, rax
		mov rdi, rax
		mov rsi, rbx
		mov rcx, rbp
		rep movsb
		mov rdi, rbx
		call munmap_anon
		mov rax, r12
	end
	ret

write_fd:
	lea r11, [rel _write_fd]
	jmp _bridge
_write_fd:
	frame save rbx, outargs 32, align 16
		mov rbx, rdx
		mov ecx, -10
		sub ecx, edi
		call [spine.iat_GetStdHandle] // advise:contract child.iat_GetStdHandle
		mov rcx, rax
		mov rdx, rsi
		mov r8, rbx
		call files.write_all
		sar rax, 63
	end
	ret
write_file:
	lea r11, [rel _write_file]
	jmp _bridge
_write_file:
	frame save rbx, rbp, outargs 32, align 16
		mov rbp, rdx
		mov rcx, rdi
		call files.open_write_trunc
		cmp rax, -1
		je .done
		mov rbx, rax
		mov rcx, rax
		mov rdx, rsi
		mov r8, rbp
		call files.write_all
		mov rbp, rax
		mov rcx, rbx
		call files.close
		dec rax
		sar rbp, 63
		or rax, rbp
	.done:
	end
	ret
read_stdin_chunk:
	mov rdx, rsi
	mov rsi, rdi
	xor edi, edi
read:
	lea r11, [rel _read]
	jmp _bridge
_read:
	frame save rbx, outargs 32, align 16
		mov rbx, rdx
		mov rcx, rdi
		test rdi, rdi
		jnz .file
		mov ecx, -10
		call [spine.iat_GetStdHandle] // advise:contract child.iat_GetStdHandle
		mov rcx, rax
	.file:
		mov rdx, rsi
		mov r8d, 0x40000000
		cmp rbx, r8
		cmovb r8, rbx
		call files.read
		test rax, rax
		jns .done
		call [spine.iat_GetLastError] // advise:contract files.iat_GetLastError
		cmp eax, win.ERROR_BROKEN_PIPE
		setne al
		movzx eax, al
		neg rax
	.done:
	end
	ret
open_read:
	lea r11, [rel files.open_ro]
	jmp _one
close:
	lea r11, [rel files.close]
	jmp _one
file_exists:
	lea r11, [rel files.exists]
	jmp _one
is_dir:
	lea r11, [rel files.is_dir]
_one:
	mov rcx, rdi
	jmp _bridge
mkdir_one:
	lea r11, [rel files.mkdir]
	jmp _status
rename_file:
	mov rdx, rsi
	lea r11, [rel files.rename]
	jmp _status
unlink_file:
	lea r11, [rel files.remove]
	jmp _status
rmdir_one:
	lea r11, [rel files.rmdir]
_status:
	mov rcx, rdi
	frame save r8, r9, r10, xmm0..xmm5, outargs 32, align 16
		call r11
		dec rax
	end
	ret
chmod_exec:
	xor eax, eax
	ret
contract iat_GetCurrentProcessId // advise:abi win64_x64
	callback
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
getpid:
	frame save rdx, r8, r9, r10, xmm0..xmm5, outargs 32, align 16
		call [spine.iat_GetCurrentProcessId] // advise:contract iat_GetCurrentProcessId
	end
	ret
getcwd:
	lea rdi, [rel .dot]
	jmp full_path
.dot: byte ".", 0
readlink_exe:
	xor edi, edi
full_path:
	lea r11, [rel _full_path]
	jmp _bridge
_full_path:
	frame save rbx, rbp, r12, outargs 32, align 16
		mov rbx, rdi
		mov ebp, win.MAX_PATH
	.retry:
		mov rdi, rbp
		call sys.alloc
		mov r12, rax
		mov rcx, rbx
		test rcx, rcx
		jz .module
		mov edx, ebp
		mov r8, r12
		xor r9d, r9d
		call [spine.iat_GetFullPathNameA] // advise:contract iat_GetFullPathNameA
		jmp .length
	.module:
		mov rdx, r12
		mov r8d, ebp
		call [spine.iat_GetModuleFileNameA] // advise:contract iat_GetModuleFileNameA
	.length:
		test eax, eax
		jz .done
		cmp eax, ebp
		jb .normalize
		add rbp, rax
		jmp .retry
	.normalize:
		mov rax, r12
	.loop:
		cmp byte [r12], 92
		jne .next
		mov byte [r12], '/'
	.next:
		inc r12
		cmp byte [r12 - 1], 0
		jne .loop
	.done:
	end
	ret
