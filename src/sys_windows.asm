// Windows ARM64 child processes. Use the same code page as the filesystem facade.
import "std/abi/win32.asm" as win
import "std/os/fs.asm" as osfs

contract temp_file
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract _command_line
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract _run
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract spawn_wait
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract spawn_pipe
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract _scratch
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

_prefix: byte "sap", 0
align 4
// GetTempFileNameA reserves the file and requires a MAX_PATH destination.
temp_file:
	frame save x19, x30, locals(directory: u8[win.MAX_PATH]), align 16
		mov x19, x0
		add x0, sp, frame.directory
		mov x1, win.MAX_PATH
		bl osfs.get_temp_path
		cbz w0, .fail
		cmp w0, win.MAX_PATH - 14
		b.hi .fail
		add x0, sp, frame.directory
		adr x1, _prefix
		mov x2, 0
		mov x3, x19
		call [spine.iat_GetTempFileNameA] using x8
		cbnz w0, .done
	.fail:
		strb wzr, [x19]
		mov x0, 0
	.done:
	end
	ret

// Quote every argument. Backslashes double only before quotes or the closing quote.
_command_line:
	frame save x19, x30, align 16
		mov x19, x0
		mov x1, x0
		mov x0, 1
	.size:
		ldr x2, [x1], 8
		cbz x2, .allocate
		add x0, x0, 3
	.count:
		ldrb w3, [x2], 1
		cbz w3, .size
		add x0, x0, 2
		b .count
	.allocate:
		bl sys.alloc
		mov x1, x0
		mov w5, 34
		mov w6, 92
	.arg:
		ldr x2, [x19], 8
		cbz x2, .done
		cmp x1, x0
		b.eq .open
		mov w3, 32
		strb w3, [x1], 1
	.open:
		strb w5, [x1], 1
		mov x4, 0
	.char:
		ldrb w3, [x2], 1
		cmp w3, w6
		b.ne .other
		strb w6, [x1], 1
		add x4, x4, 1
		b .char
	.other:
		cbz w3, .escape
		cmp w3, w5
		b.ne .copy
		add x4, x4, 1
	.escape:
		cbz x4, .escaped
		strb w6, [x1], 1
		sub x4, x4, 1
		b .escape
	.escaped:
		cbnz w3, .copy
		strb w5, [x1], 1
		b .arg
	.copy:
		strb w3, [x1], 1
		mov x4, 0
		b .char
	.done:
		strb wzr, [x1]
	end
	ret

spawn_wait:
	mov x2, 0
	mov x3, 0
	mov x4, 0
_run:
	frame save x19..x23, x30, outargs 16, locals(startup: win.StartupInfoA, process: win.ProcessInformation, code: u32), align 16
		mov x19, x0
		mov x20, x2
		mov x21, x3
		mov x22, x4
		mov x0, x1
		bl _command_line
		mov x23, x0
		add x1, sp, frame.startup
		mov x2, win.StartupInfoA.SIZE
	.zero:
		str xzr, [x1], 8
		subs x2, x2, 8
		b.ne .zero
		mov w0, win.StartupInfoA.SIZE
		str w0, [sp, frame.startup + win.StartupInfoA.cb]
		cbz x20, .start
		mov w0, win.STARTF_USESTDHANDLES
		str w0, [sp, frame.startup + win.StartupInfoA.dw_flags]
		str x20, [sp, frame.startup + win.StartupInfoA.h_std_input]
		str x21, [sp, frame.startup + win.StartupInfoA.h_std_output]
		mov w0, win.STD_ERROR_HANDLE
		call [spine.iat_GetStdHandle] using x8
		str x0, [sp, frame.startup + win.StartupInfoA.h_std_error]
	.start:
		add x0, sp, frame.startup
		str x0, [sp]
		add x0, sp, frame.process
		str x0, [sp, 8]
		mov x0, x19
		mov x1, x23
		mov x2, 0
		mov x3, 0
		mov x4, 1
		mov x5, 0
		mov x6, 0
		mov x7, 0
		call [spine.iat_CreateProcessA] using x8
		mov x23, -1
		cbz w0, .done
		ldr x0, [sp, frame.process + win.ProcessInformation.h_thread]
		bl osfs.close
		ldr x19, [sp, frame.process + win.ProcessInformation.h_process]
		mov x0, x19
		mov w1, win.INFINITE
		cbz x22, .wait
		mov x1, x22
	.wait:
		call [spine.iat_WaitForSingleObject] using x8
		cbz w0, .code
		cmp w0, win.WAIT_TIMEOUT
		b.ne .close
		mov x0, x19
		mov w1, 1
		call [spine.iat_TerminateProcess] using x8
		mov x23, -2
		b .close
	.code:
		mov x0, x19
		add x1, sp, frame.code
		call [spine.iat_GetExitCodeProcess] using x8
		cbz w0, .close
		ldr w23, [sp, frame.code]
	.close:
		mov x0, x19
		bl osfs.close
	.done:
		mov x0, x23
	end
	ret

// Batch solver input and output are seekable to avoid pipe backpressure while waiting.
_scratch:
	frame save x19, x30, locals(path: u8[win.MAX_PATH], security: win.SecurityAttributes), align 16
		add x19, sp, frame.path
		mov x0, x19
		bl temp_file
		cbz x0, .fail
		add x3, sp, frame.security
		mov x0, win.SecurityAttributes.SIZE
		str x0, [x3, win.SecurityAttributes.n_length]
		str xzr, [x3, win.SecurityAttributes.lp_security_descriptor]
		mov x0, 1
		str x0, [x3, win.SecurityAttributes.b_inherit_handle]
		mov x0, x19
		mov w1, win.GENERIC_READ | win.GENERIC_WRITE
		mov x2, 0
		mov w4, win.OPEN_EXISTING
		mov w5, win.FILE_FLAG_DELETE_ON_CLOSE
		mov x6, 0
		call [spine.iat_CreateFileA] using x8
		cmn x0, 1
		b.ne .done
		mov x0, x19
		bl osfs.remove
	.fail:
		mov x0, -1
	.done:
	end
	ret

spawn_pipe:
	frame save x19..x25, x30, align 16
		mov x19, x0
		mov x22, -1
		bl _scratch
		cmn x0, 1
		b.eq .done
		mov x20, x0
		bl _scratch
		cmn x0, 1
		b.eq .close_input
		mov x21, x0
		mov x0, x20
		ldr x1, [x19, sys.SPA_IN_BUF]
		ldr x2, [x19, sys.SPA_IN_LEN]
		bl osfs.write_all
		tbnz x0, 63, .close
		mov x0, x20
		mov x1, 0
		mov x2, win.FILE_BEGIN
		bl osfs.seek
		cbnz x0, .close
		ldr x0, [x19, sys.SPA_EXE]
		ldr x1, [x19, sys.SPA_ARGV]
		mov x2, x20
		mov x3, x21
		ldr x4, [x19, sys.SPA_TIMEOUT]
		bl _run
		mov x25, x0
		tbnz x0, 63, .result
		mov x0, x21
		mov x1, 0
		mov x2, win.FILE_BEGIN
		bl osfs.seek
		cbnz x0, .close
		mov x0, x21
		bl osfs.handle_size
		tbnz x0, 63, .close
		mov x23, x0
		add x0, x0, 1
		bl sys.alloc
		mov x24, x0
		mov x0, x21
		mov x1, x24
		mov x2, x23
		bl osfs.read
		cmp x0, x23
		b.ne .close
		strb wzr, [x24, x23]
		ldr x0, [x19, sys.SPA_OUT_BUF]
		str x24, [x0]
		ldr x0, [x19, sys.SPA_OUT_LEN]
		str x23, [x0]
	.result:
		mov x22, x25
	.close:
		mov x0, x21
		bl osfs.close
	.close_input:
		mov x0, x20
		bl osfs.close
	.done:
		mov x0, x22
	end
	ret

// Select the verifier's batch-EOF fallback; no persistent process to close.
solver_proc_query:
	mov x0, -1
solver_proc_close:
	ret
