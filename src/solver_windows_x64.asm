// A concurrent writer keeps the deadline enforceable even if the solver
// stops reading stdin or fills stdout before consuming the whole query.
import "std/os/win32_proc.asm" as child
import "std/os/win32_fs.asm" as files

import "std/abi/win32.asm" as win

struct Feed
	handle: u64
	query: ptr
	persistent: u64
	failed: u64
end

contract iat_GetTickCount64 // advise:abi win64_x64
	callback
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract iat_CancelSynchronousIo // advise:abi win64_x64
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract _feed // advise:abi win64_x64
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
contract _close
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end
contract _query
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, xmm0..xmm5, flags
	stack_net 0
end

_feed:
	frame save rbx, rbp, outargs 32, align 16
		mov rbx, rcx
		mov rbp, [rbx + Feed.query]
		mov rcx, [rbx + Feed.handle]
		mov rdx, [rbp + sys.SPA_IN_BUF]
		mov r8, [rbp + sys.SPA_IN_LEN]
		call files.write_all
		test rax, rax
		js .failed
		cmp qword [rbx + Feed.persistent], 0
		je .close
		mov rcx, [rbx + Feed.handle]
		lea rdx, [rel sys._spq_end]
		mov r8d, sys.SPQ_END_LEN
		call files.write_all
		test rax, rax
		jns .done
	.failed:
		mov qword [rbx + Feed.failed], 1
		cmp qword [rbx + Feed.persistent], 0
		jne .done
	.close:
		mov rcx, [rbx + Feed.handle]
		call files.close
	.done:
		xor eax, eax
	end
	ret

solver_proc_close:
	lea r11, [rel _close]
	jmp wx._bridge
_close:
	frame save rbx, outargs 32, align 16
		mov rbx, rdi
		mov rcx, [rbx + sys.SP_IN_WR]
		cmp rcx, -1
		je .output
		call files.close
	.output:
		mov rcx, [rbx + sys.SP_OUT_RD]
		cmp rcx, -1
		je .process
		call files.close
	.process:
		mov rcx, [rbx + sys.SP_PID]
		test rcx, rcx
		jle .done
		mov edx, 1
		call [spine.iat_TerminateProcess] // advise:contract child.iat_TerminateProcess
		mov rcx, [rbx + sys.SP_PID]
		call files.close
	.done:
		mov rdi, rbx
		call sys.solver_proc_init
	end
	ret

spawn_pipe:
	mov rsi, rdi
	xor edi, edi
solver_proc_query:
	lea r11, [rel _query]
	jmp wx._bridge
_query:
	frame save rbx, rbp, r12, r13, r14, outargs 48, locals(local_proc: u8[sys.SP_SIZE], input: child.WinPipe, output: child.WinPipe, process: child.WinProcess, feed: Feed, writer: u64, available: u32, start: u64, status: u64), align 16
		mov rbp, rsi
		mov rbx, rdi
		mov [rsp + frame.feed + Feed.persistent], rdi
		mov qword [rsp + frame.feed + Feed.failed], 0
		mov qword [rsp + frame.writer], 0
		mov qword [rsp + frame.status], -1
		test rbx, rbx
		jnz .existing
		lea rbx, [rsp + frame.local_proc]
		mov rdi, rbx
		call sys.solver_proc_init
	.existing:
		cmp qword [rbx + sys.SP_PID], 0
		jle .create
		mov rdi, [rbx + sys.SP_EXE]
		mov rsi, [rbp + sys.SPA_EXE]
		call sys.streq
		test rax, rax
		jnz .send
		mov rdi, rbx
		call _close
	.create:
		lea rcx, [rsp + frame.input]
		mov edx, 1
		call child.pipe_create
		test eax, eax
		jz .fail
		mov rcx, [rsp + frame.input + child.WinPipe.write_h]
		mov [rbx + sys.SP_IN_WR], rcx
		xor edx, edx
		call child.pipe_set_inherit
		test eax, eax
		jz .close_input
		lea rcx, [rsp + frame.output]
		mov edx, 1
		call child.pipe_create
		test eax, eax
		jz .close_input
		mov rcx, [rsp + frame.output + child.WinPipe.read_h]
		mov [rbx + sys.SP_OUT_RD], rcx
		xor edx, edx
		call child.pipe_set_inherit
		test eax, eax
		jz .close_output
		mov rdi, [rbp + sys.SPA_EXE]
		mov rsi, [rbp + sys.SPA_ARGV]
		mov rdx, [rsp + frame.input + child.WinPipe.read_h]
		mov rcx, [rsp + frame.output + child.WinPipe.write_h]
		lea r8, [rsp + frame.process]
		call wx._spawn
		test eax, eax
		jz .close_output
		mov rax, [rsp + frame.process + child.WinProcess.h_process]
		mov [rbx + sys.SP_PID], rax
		mov rax, [rbp + sys.SPA_EXE]
		mov [rbx + sys.SP_EXE], rax
		mov rcx, [rsp + frame.process + child.WinProcess.h_thread]
		call files.close
	.close_output:
		mov rcx, [rsp + frame.output + child.WinPipe.write_h]
		call files.close
	.close_input:
		mov rcx, [rsp + frame.input + child.WinPipe.read_h]
		call files.close
		cmp qword [rbx + sys.SP_PID], 0
		jle .fail
	.send:
		call [spine.iat_GetTickCount64] // advise:contract iat_GetTickCount64
		mov [rsp + frame.start], rax
		mov rax, [rbx + sys.SP_IN_WR]
		mov [rsp + frame.feed + Feed.handle], rax
		mov [rsp + frame.feed + Feed.query], rbp
		lea rcx, [rel _feed]
		lea rdx, [rsp + frame.feed]
		xor r8d, r8d
		call child.thread_create
		test rax, rax
		jz .fail
		mov [rsp + frame.writer], rax
		cmp qword [rsp + frame.feed + Feed.persistent], 0
		jne .buffer
		mov qword [rbx + sys.SP_IN_WR], -1
	.buffer:
		mov r12, [rbx + sys.SP_OBUF]
		xor r13d, r13d
		mov r14, [rbx + sys.SP_OCAP]
	.poll:
		call [spine.iat_GetTickCount64] // advise:contract iat_GetTickCount64
		sub rax, [rsp + frame.start]
		mov rcx, [rbp + sys.SPA_TIMEOUT]
		test rcx, rcx
		jz .peek
		cmp rax, rcx
		jb .peek
	.timeout:
		mov qword [rsp + frame.status], -2
		jmp .fail
	.peek:
		cmp qword [rsp + frame.feed + Feed.failed], 0
		jne .fail
		mov rcx, [rbx + sys.SP_OUT_RD]
		xor edx, edx
		xor r8d, r8d
		xor r9d, r9d
		lea rax, [rsp + frame.available]
		mov [rsp + 32], rax
		mov qword [rsp + 40], 0
		call [spine.iat_PeekNamedPipe] // advise:contract child.iat_PeekNamedPipe
		test eax, eax
		jz .eof
		mov eax, [rsp + frame.available]
		test eax, eax
		jnz .read
		mov rcx, [rbx + sys.SP_PID]
		mov edx, 1
		call [spine.iat_WaitForSingleObject] // advise:contract child.iat_WaitForSingleObject
		cmp eax, win.WAIT_TIMEOUT
		je .poll
		test eax, eax
		jnz .fail
		cmp qword [rsp + frame.feed + Feed.persistent], 0
		jne .fail
		jmp .poll
	.read:
		add rax, r13
		cmp rax, r14
		jb .fits
		lea r14, [rax * 2 + 1]
		mov rdi, r14
		call sys.alloc
		mov rdi, rax
		mov rsi, r12
		mov rcx, r13
		rep movsb
		mov r12, rax
		mov [rbx + sys.SP_OBUF], r12
		mov [rbx + sys.SP_OCAP], r14
	.fits:
		mov rcx, [rbx + sys.SP_OUT_RD]
		lea rdx, [r12 + r13]
		mov r8d, [rsp + frame.available]
		call files.read
		test rax, rax
		jle .fail
		add r13, rax
		cmp qword [rsp + frame.feed + Feed.persistent], 0
		je .poll
		mov rdi, r12
		mov rsi, r13
		call sys._sp_find_sentinel
		test rax, rax
		js .poll
		mov r13, rax
		call [spine.iat_GetTickCount64] // advise:contract iat_GetTickCount64
		sub rax, [rsp + frame.start]
		mov rdx, [rbp + sys.SPA_TIMEOUT]
		test rdx, rdx
		jz .unlimited
		sub rdx, rax
		jbe .timeout
		jmp .join
	.unlimited:
		mov edx, win.INFINITE
	.join:
		mov rcx, [rsp + frame.writer]
		call child.thread_join
		cmp eax, win.WAIT_TIMEOUT
		je .timeout
		test eax, eax
		jnz .wait_error
		cmp qword [rsp + frame.feed + Feed.failed], 0
		jne .fail
		mov qword [rsp + frame.status], 0
		jmp .publish
	.eof:
		cmp qword [rsp + frame.feed + Feed.persistent], 0
		jne .fail
		call [spine.iat_GetLastError] // advise:contract files.iat_GetLastError
		cmp eax, win.ERROR_BROKEN_PIPE
		jne .fail
		mov rcx, [rbx + sys.SP_PID]
		mov edx, 1
		call [spine.iat_WaitForSingleObject] // advise:contract child.iat_WaitForSingleObject
		cmp eax, win.WAIT_TIMEOUT
		je .poll
		test eax, eax
		jnz .fail
		mov rcx, [rbx + sys.SP_PID]
		lea rdx, [rsp + frame.available]
		call [spine.iat_GetExitCodeProcess] // advise:contract child.iat_GetExitCodeProcess
		test eax, eax
		jz .fail
		mov eax, [rsp + frame.available]
		mov [rsp + frame.status], rax
		test r12, r12
		jnz .publish
		mov edi, 1
		call sys.alloc
		mov r12, rax
	.publish:
		mov byte [r12 + r13], 0
		mov rax, [rbp + sys.SPA_OUT_BUF]
		mov [rax], r12
		mov rax, [rbp + sys.SPA_OUT_LEN]
		mov [rax], r13
		cmp qword [rsp + frame.feed + Feed.persistent], 0
		jne .release
	.fail:
		// Cancellation may race thread startup. Never close its pipe or
		// unwind the stack-owned Feed until the writer has stopped.
		mov rcx, [rsp + frame.writer]
		test rcx, rcx
		jz .cleanup
		call [spine.iat_CancelSynchronousIo] // advise:contract iat_CancelSynchronousIo
		mov rcx, [rsp + frame.writer]
		mov edx, 1
		call child.thread_join
		cmp eax, win.WAIT_TIMEOUT
		je .fail
		test eax, eax
		jnz .wait_error
	.cleanup:
		mov rdi, rbx
		call _close
	.release:
		mov rcx, [rsp + frame.writer]
		test rcx, rcx
		jz .done
		call child.thread_close
		jmp .done
	.wait_error:
		mov edi, 2
		lea rsi, [rel .wait_message]
		call sys.write_cstr
		mov edi, 2
		call wx.exit
	.wait_message: byte "fatal: cannot join Windows solver writer\n", 0
	.done:
		mov rax, [rsp + frame.status]
	end
	ret
