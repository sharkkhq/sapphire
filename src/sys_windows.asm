// Windows ARM64 child processes. Use the same code page as the filesystem facade.
import "std/abi/win32.asm" as win
import "std/os/fs.asm" as osfs
import "std/os/win32_proc.asm" as wproc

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
contract _start
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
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

contract solver_proc_query
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract solver_proc_close
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract _solver_open
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
contract _solver_read
	inputs abi.arg0, abi.arg1, abi.arg2, state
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
	frame save x19..x21, x30, locals(code: u32), align 16
		mov x19, x4
		bl _start
		mov x20, x0
		mov x21, -1
		cmn x0, 1
		b.eq .done
		mov w1, win.INFINITE
		cbz x19, .wait
		mov x1, x19
	.wait:
		call [spine.iat_WaitForSingleObject] using x8
		cbz w0, .code
		cmp w0, win.WAIT_TIMEOUT
		b.ne .close
		mov x0, x20
		mov w1, 1
		call [spine.iat_TerminateProcess] using x8
		mov x21, -2
		b .close
	.code:
		mov x0, x20
		add x1, sp, frame.code
		call [spine.iat_GetExitCodeProcess] using x8
		cbz w0, .close
		ldr w21, [sp, frame.code]
	.close:
		mov x0, x20
		bl osfs.close
	.done:
		mov x0, x21
	end
	ret

_start:
	frame save x19..x22, x30, outargs 16, locals(startup: win.StartupInfoA, process: win.ProcessInformation), align 16
		mov x19, x0
		mov x20, x2
		mov x21, x3
		mov x0, x1
		bl _command_line
		mov x22, x0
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
		mov x1, x22
		mov x2, 0
		mov x3, 0
		mov x4, 1
		mov x5, 0
		mov x6, 0
		mov x7, 0
		call [spine.iat_CreateProcessA] using x8
		cbz w0, .fail
		ldr x0, [sp, frame.process + win.ProcessInformation.h_thread]
		bl osfs.close
		ldr x0, [sp, frame.process + win.ProcessInformation.h_process]
		b .done
	.fail:
		mov x0, -1
	.done:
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

_solver_open:
	frame save x19..x21, x30, locals(input: wproc.WinPipe, output: wproc.WinPipe), align 16
		mov x19, x0
		mov x20, x1
		str xzr, [sp, frame.input + wproc.WinPipe.read_h]
		str xzr, [sp, frame.input + wproc.WinPipe.write_h]
		str xzr, [sp, frame.output + wproc.WinPipe.read_h]
		str xzr, [sp, frame.output + wproc.WinPipe.write_h]
		add x0, sp, frame.input
		mov x1, 1
		bl wproc.pipe_create
		cbz x0, .so_fail
		ldr x0, [sp, frame.input + wproc.WinPipe.write_h]
		mov x1, 0
		bl wproc.pipe_set_inherit
		cbz x0, .so_fail
		add x0, sp, frame.output
		mov x1, 1
		bl wproc.pipe_create
		cbz x0, .so_fail
		ldr x0, [sp, frame.output + wproc.WinPipe.read_h]
		mov x1, 0
		bl wproc.pipe_set_inherit
		cbz x0, .so_fail
		ldr x0, [x20, sys.SPA_EXE]
		ldr x1, [x20, sys.SPA_ARGV]
		ldr x2, [sp, frame.input + wproc.WinPipe.read_h]
		ldr x3, [sp, frame.output + wproc.WinPipe.write_h]
		bl _start
		cmn x0, 1
		b.eq .so_fail
		str x0, [x19, sys.SP_PID]
		ldr x0, [x20, sys.SPA_EXE]
		str x0, [x19, sys.SP_EXE]
		ldr x0, [sp, frame.input + wproc.WinPipe.write_h]
		str x0, [x19, sys.SP_IN_WR]
		str xzr, [sp, frame.input + wproc.WinPipe.write_h]
		ldr x0, [sp, frame.output + wproc.WinPipe.read_h]
		str x0, [x19, sys.SP_OUT_RD]
		str xzr, [sp, frame.output + wproc.WinPipe.read_h]
		mov x21, 0
		b .so_cleanup
	.so_fail:
		mov x21, -1
	.so_cleanup:
		ldr x0, [sp, frame.input + wproc.WinPipe.read_h]
		cbz x0, .so_iw
		bl osfs.close
	.so_iw:
		ldr x0, [sp, frame.input + wproc.WinPipe.write_h]
		cbz x0, .so_or
		bl osfs.close
	.so_or:
		ldr x0, [sp, frame.output + wproc.WinPipe.read_h]
		cbz x0, .so_ow
		bl osfs.close
	.so_ow:
		ldr x0, [sp, frame.output + wproc.WinPipe.write_h]
		cbz x0, .so_done
		bl osfs.close
	.so_done:
		mov x0, x21
	end
	ret

solver_proc_close:
	frame save x19..x21, x30, align 16
		mov x19, x0
		mov x20, x1
		ldr x0, [x19, sys.SP_IN_WR]
		cmn x0, 1
		b.eq .sc_output
		bl osfs.close
		mov x0, -1
		str x0, [x19, sys.SP_IN_WR]
	.sc_output:
		ldr x0, [x19, sys.SP_OUT_RD]
		cmn x0, 1
		b.eq .sc_process
		bl osfs.close
		mov x0, -1
		str x0, [x19, sys.SP_OUT_RD]
	.sc_process:
		ldr x0, [x19, sys.SP_PID]
		cmp x0, 0
		b.le .sc_clear
		mov x21, x0
		cbnz x20, .sc_kill
		mov x1, 200
		call [spine.iat_WaitForSingleObject] using x8
		cbz w0, .sc_release
	.sc_kill:
		mov x0, x21
		mov w1, 1
		call [spine.iat_TerminateProcess] using x8
		mov x0, x21
		mov w1, win.INFINITE
		call [spine.iat_WaitForSingleObject] using x8
	.sc_release:
		mov x0, x21
		bl osfs.close
		mov x0, -1
		str x0, [x19, sys.SP_PID]
	.sc_clear:
		str xzr, [x19, sys.SP_EXE]
	end
	ret

// Drain only bytes already available, preserving at least one trailing NUL byte.
_solver_read:
	frame save x19..x24, x30, locals(available: u32), align 16
		mov x19, x0
		mov x20, x1
		mov x21, x2
		ldr x0, [x19, sys.SP_OUT_RD]
		mov x1, 0
		mov x2, 0
		mov x3, 0
		add x4, sp, frame.available
		mov x5, 0
		call [spine.iat_PeekNamedPipe] using x8
		cbnz w0, .available
		mov x0, -1
		b .sr_done
	.available:
		ldr w0, [sp, frame.available]
		cmp x0, 0
		b.le .sr_done
		mov x22, x0
		ldr x23, [x19, sys.SP_OBUF]
		ldr x24, [x19, sys.SP_OCAP]
		cbnz x23, .sr_size
		mov x24, 4096
		str x24, [x19, sys.SP_OCAP]
		mov x0, x24
		bl sys.alloc
		mov x23, x0
		str x23, [x19, sys.SP_OBUF]
	.sr_size:
		add x11, x21, x22
		add x11, x11, 1
		cmp x11, x24
		b.ls .sr_read
	.sr_grow:
		lsl x24, x24, 1
		cmp x24, x11
		b.lo .sr_grow
		str x24, [x19, sys.SP_OCAP]
		mov x0, x24
		bl sys.alloc
		mov x11, 0
	.sr_copy:
		cmp x11, x21
		b.hs .sr_copied
		ldrb w12, [x23, x11]
		strb w12, [x0, x11]
		add x11, x11, 1
		b .sr_copy
	.sr_copied:
		mov x23, x0
		str x23, [x19, sys.SP_OBUF]
	.sr_read:
		ldr x0, [x19, sys.SP_OUT_RD]
		add x1, x23, x21
		mov x2, x22
		bl osfs.read
		cmp x0, 0
		b.le .sr_done
		add x21, x21, x0
		str x21, [x20]
		strb wzr, [x23, x21]
		mov x0, x21
	.sr_done:
	end
	ret

// The child can fill stdout before reading all of stdin. Keep the main
// thread free to drain it and enforce the deadline even on a stalled write.
struct Feed
	handle: u64
	query: ptr
	failed: u64
end
contract _feed
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end
_feed:
	frame save x19, x30, align 16
		mov x19, x0
		ldr x9, [x19, Feed.query]
		ldr x0, [x19, Feed.handle]
		ldr x1, [x9, sys.SPA_IN_BUF]
		ldr x2, [x9, sys.SPA_IN_LEN]
		bl osfs.write_all
		tbnz x0, 63, .failed
		ldr x0, [x19, Feed.handle]
		adr x1, sys._spq_end
		mov x2, sys.SPQ_END_LEN
		bl osfs.write_all
		tbz x0, 63, .done
	.failed:
		mov x0, 1
		str x0, [x19, Feed.failed]
	.done:
		mov x0, 0
	end
	ret

solver_proc_query:
	frame save x19..x25, x30, locals(feed: Feed, length: u64), align 16
		mov x19, x0
		mov x20, x1
		mov x21, 0
		mov x22, -1
		str xzr, [sp, frame.length]
		ldr x23, [x20, sys.SPA_TIMEOUT]
		call [spine.iat_GetTickCount64] using x8
		mov x24, x0
		ldr x0, [x19, sys.SP_PID]
		cmp x0, 0
		b.le .open
		ldr x0, [x19, sys.SP_EXE]
		ldr x1, [x20, sys.SPA_EXE]
		bl sys.streq
		cbnz x0, .send
		mov x0, x19
		mov x1, 0
		bl solver_proc_close
	.open:
		mov x0, x19
		mov x1, x20
		bl _solver_open
		cbnz x0, .cleanup
	.send:
		ldr x0, [x19, sys.SP_IN_WR]
		str x0, [sp, frame.feed + Feed.handle]
		str x20, [sp, frame.feed + Feed.query]
		str xzr, [sp, frame.feed + Feed.failed]
		adr x0, _feed
		add x1, sp, frame.feed
		mov x2, 0
		bl wproc.thread_create
		mov x21, x0
		cbz x21, .cleanup
	.loop:
		cbz x23, .read
		call [spine.iat_GetTickCount64] using x8
		sub x0, x0, x24
		cmp x0, x23
		b.hs .timeout
	.read:
		ldr x0, [sp, frame.feed + Feed.failed]
		cbnz x0, .cancel
		mov x0, x19
		add x1, sp, frame.length
		ldr x2, [sp, frame.length]
		bl _solver_read
		tbnz x0, 63, .cancel
		cbz x0, .wait
		mov x1, x0
		ldr x0, [x19, sys.SP_OBUF]
		bl sys._sp_find_sentinel
		tbnz x0, 63, .loop
		mov x25, x0
		mov w1, win.INFINITE
		cbz x23, .join
		call [spine.iat_GetTickCount64] using x8
		sub x0, x0, x24
		subs x1, x23, x0
		b.ls .timeout
	.join:
		mov x0, x21
		bl wproc.thread_join
		cmp w0, win.WAIT_TIMEOUT
		b.eq .timeout
		cbnz w0, .wait_error
		ldr x0, [sp, frame.feed + Feed.failed]
		cbnz x0, .release
		ldr x0, [x19, sys.SP_OBUF]
		strb wzr, [x0, x25]
		ldr x1, [x20, sys.SPA_OUT_BUF]
		str x0, [x1]
		ldr x1, [x20, sys.SPA_OUT_LEN]
		str x25, [x1]
		mov x22, 0
		b .release
	.wait:
		ldr x0, [x19, sys.SP_PID]
		mov x1, 1
		call [spine.iat_WaitForSingleObject] using x8
		cmp w0, win.WAIT_TIMEOUT
		b.eq .loop
		b .cancel
	.timeout:
		mov x22, -2
	.cancel:
		mov x0, x21
		call [spine.iat_CancelSynchronousIo] using x8
		mov x0, x21
		mov x1, 1
		bl wproc.thread_join
		cmp w0, win.WAIT_TIMEOUT
		b.eq .cancel
		cbnz w0, .wait_error
	.release:
		mov x0, x21
		bl wproc.thread_close
		cbz x22, .done
	.cleanup:
		mov x0, x19
		mov x1, 1
		bl solver_proc_close
		b .done
	.wait_error:
		mov x0, 2
		adr x1, .wait_message
		bl sys.write_cstr
		mov x0, 2
		bl sys.exit
	.done:
		mov x0, x22
	end
	ret
.wait_message: byte "fatal: cannot join Windows solver writer\n", 0
align 4
