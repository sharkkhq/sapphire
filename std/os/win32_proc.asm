// std/os/win32_proc.asm — Layer 2: Dual-Arch Windows Process Control, Pipes, Threads & Environment
// Targets: `win64_a64` and `win64_x64`.
// Dependencies: Layer 0 (std/abi/win32.asm) only. Zero hidden mutable globals.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wproc.text
//   IAT    -> emit wproc.iat
//   IDT    -> emit wproc.idt
//   .rdata -> emit wproc.rdata

module_version 1, 0, 0

import "../abi/win32.asm" as w32

// Caller-owned cross-OS thread handle (64 bytes, 8-byte aligned).
// Win64 layout: handle (+0) = HANDLE, aux0 (+8) = tid (u32).
struct Thread, layout=c
	handle: u64
	aux0:   u64
	aux1:   u64
	aux2:   u64
	aux3:   u64
	aux4:   u64
	aux5:   u64
	aux6:   u64
end
assert Thread.SIZE == 64
assert Thread.ALIGN == 8

// Caller-owned stack descriptor (16 bytes, 8-byte aligned; optional on Win64).
struct ThreadStack, layout=c
	base: u64
	size: u64
end
assert ThreadStack.SIZE == 16
assert ThreadStack.ALIGN == 8

// Caller-owned process handle pair (24 bytes; binary-compatible with PROCESS_INFORMATION)
struct WinProcess, layout=c
	h_process: u64
	h_thread:  u64
	pid:       u32
	tid:       u32
end
assert WinProcess.SIZE == w32.ProcessInformation.SIZE

// Caller-owned anonymous pipe handle pair (16 bytes)
struct WinPipe, layout=c
	read_h:  u64
	write_h: u64
end
assert WinPipe.SIZE == 16

// ============================================================================
// Callback & Public Contracts
// ============================================================================
contract iat_CreatePipe
	callback
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end
	contract iat_SetHandleInformation
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end
		contract iat_CreateProcessA
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end
			contract iat_WaitForSingleObject
				callback
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_WaitForMultipleObjects
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_GetExitCodeProcess
						callback
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_TerminateProcess
							callback
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end
							contract iat_CloseHandle
								callback
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end
								contract iat_GetStdHandle
									callback
										inputs    abi.arg0
										outputs   abi.ret0
										clobbers  abi.volatile, flags
										stack_max 0
										stack_net 0
									end
									contract iat_GetEnvironmentVariableA
										callback
											inputs    abi.arg0, abi.arg1, abi.arg2
											outputs   abi.ret0
											clobbers  abi.volatile, flags
											stack_max 0
											stack_net 0
										end
										contract iat_SetEnvironmentVariableA
											callback
												inputs    abi.arg0, abi.arg1
												outputs   abi.ret0
												clobbers  abi.volatile, flags
												stack_max 0
												stack_net 0
											end
											contract iat_CreateThread
												callback
													inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
													outputs   abi.ret0
													clobbers  abi.volatile, flags
													stack_max 0
													stack_net 0
												end
												contract iat_GetCurrentThreadId
													callback
														inputs    none
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end
													contract iat_SearchPathA
														callback
															inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
															outputs   abi.ret0
															clobbers  abi.volatile, flags
															stack_max 0
															stack_net 0
														end
														contract iat_GetFileAttributesA
															callback
																inputs    abi.arg0
																outputs   abi.ret0
																clobbers  abi.volatile, flags
																stack_max 0
																stack_net 0
															end

															// ---- Public Routine Contracts ----
															// hydro: function pipe_create(p: *WinPipe, inheritable: u32): bool
															contract pipe_create
																inputs    abi.arg0, abi.arg1
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 96
																stack_net 0
															end
															// hydro: function pipe_set_inherit(handle: u64, inherit: u32): bool
															contract pipe_set_inherit
																inputs    abi.arg0, abi.arg1
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function spawn(cmdline_rw: *u8, cwd_or_null: *const u8, out_proc: *WinProcess): bool
															contract spawn
																inputs    abi.arg0, abi.arg1, abi.arg2
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 256
																stack_net 0
															end
															// hydro: function spawn_stdio(cmdline_rw: *u8, h_stdin: u64, h_stdout: u64, out_proc: *WinProcess): bool
															contract spawn_stdio
																inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 256
																stack_net 0
															end
															// hydro: function wait(p: *const WinProcess, timeout_ms: u32): u32
															contract wait
																inputs    abi.arg0, abi.arg1
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function exit_code(p: *const WinProcess, out_code: *u32): bool
															contract exit_code
																inputs    abi.arg0, abi.arg1
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function terminate(p: *const WinProcess, code: u32): bool
															contract terminate
																inputs    abi.arg0, abi.arg1
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function close(p: *WinProcess)
															contract close
																inputs    abi.arg0
																outputs   none
																clobbers  abi.volatile, abi.lr, flags
																stack_max 64
																stack_net 0
															end
															// hydro: function env_get(name_cstr: *const u8, dst_buf: *u8, cap: u32): u32
															contract env_get
																inputs    abi.arg0, abi.arg1, abi.arg2
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function env_set(name_cstr: *const u8, val_cstr_or_null: *const u8): bool
															contract env_set
																inputs    abi.arg0, abi.arg1
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function thread_create(start_fn: *const u8, arg: *u8, tid_out: *u32): u64
															contract thread_create
																inputs    abi.arg0, abi.arg1, abi.arg2
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 80
																stack_net 0
															end
															// hydro: function thread_join(handle: u64, timeout_ms: u32): u32
															contract thread_join
																inputs    abi.arg0, abi.arg1
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function thread_close(handle: u64): bool
															contract thread_close
																inputs    abi.arg0
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function thread_id(): u64
															contract thread_id
																inputs    none
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// hydro: function spawn_thread(t: *Thread, entry: *const u8, arg: *u8, stack_desc: *const ThreadStack): i64
															contract spawn_thread
																inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 96
																stack_net 0
															end
															// hydro: function join_thread(t: *Thread): i64
															contract join_thread
																inputs    abi.arg0
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 64
																stack_net 0
															end
															// hydro: function current_id(): u64
															alias current_id = thread_id
															// hydro: function wait_multiple(count: u32, handles: *const u64, wait_all: u32, timeout_ms: u32): u32
															contract wait_multiple
																inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 48
																stack_net 0
															end
															// find_on_path(name_cstr: *const u8, dst_buf: *u8, cap_u32: u32) -> u64
															// Resolves executable on Windows PATH via SearchPathA (with ".exe" fallback when name has no '.').
															// Rejects directories and buffer overflows; returns > 0 && < cap_u32 on match, or 0 on failure.
															// hydro: function find_on_path(name_cstr: *const u8, dst_buf: *u8, cap: u32): u64
															contract find_on_path
																inputs    abi.arg0, abi.arg1, abi.arg2
																outputs   abi.ret0
																clobbers  abi.volatile, abi.lr, flags
																stack_max 96
																stack_net 0
															end

															// ============================================================================
															// Implementation Region
															// ============================================================================
															region text, align=16

															if_arch aarch64

																// pipe_create(x0=WinPipe*, w1=inheritable_bool) -> x0=1/0
																align 4
																pipe_create:
																	frame save x29, x30, locals(sa: w32.SecurityAttributes) align 16
																		mov w9, w32.SecurityAttributes.SIZE
																		str w9,  [sp, frame.sa + w32.SecurityAttributes.n_length]
																		str wzr, [sp, frame.sa + w32.SecurityAttributes._pad0]
																		str xzr, [sp, frame.sa + w32.SecurityAttributes.lp_security_descriptor]
																		cmp w1, 0
																		cset w9, ne
																		str w9,  [sp, frame.sa + w32.SecurityAttributes.b_inherit_handle]
																		str wzr, [sp, frame.sa + w32.SecurityAttributes._pad1]

																		add x1, x0, WinPipe.write_h
																		add x2, sp, frame.sa
																		mov w3, 0
																		call [iat_CreatePipe] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// pipe_set_inherit(x0=handle, w1=inherit_bool) -> x0=1/0
																	align 4
																pipe_set_inherit:
																	frame save x29, x30 align 16
																		cmp w1, 0
																		cset w2, ne                     // HANDLE_FLAG_INHERIT == 1
																		mov w1, w32.HANDLE_FLAG_INHERIT
																		call [iat_SetHandleInformation] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// spawn(x0=cmdline_rw, x1=cwd_or_0, x2=WinProcess*) -> x0=1/0
																	align 4
																spawn:
																	frame save x29, x30, x19, x20, x21, outargs 16, locals(si: w32.StartupInfoA) align 16
																		mov x19, x0                     // cmdline_rw
																		mov x20, x1                     // cwd
																		mov x21, x2                     // WinProcess*

																		// Zero StartupInfoA (104 bytes = 13 qwords)
																		add x9, sp, frame.si
																		mov x10, 13
																	.ps_z:
																		str xzr, [x9], 8
																		subs x10, x10, 1
																		b.ne .ps_z
																		mov w9, w32.StartupInfoA.SIZE
																		str w9, [sp, frame.si + w32.StartupInfoA.cb]

																		// Zero WinProcess*
																		str xzr, [x21, 0]
																		str xzr, [x21, 8]
																		str xzr, [x21, 16]

																		add x9, sp, frame.si
																		str x9,  [sp, 0]                // arg8: lpStartupInfo
																		str x21, [sp, 8]                // arg9: lpProcessInformation
																		mov x0, 0                       // lpApplicationName
																		mov x1, x19                     // lpCommandLine (writable)
																		mov x2, 0                       // lpProcessAttributes
																		mov x3, 0                       // lpThreadAttributes
																		mov w4, 0                       // bInheritHandles = FALSE
																		mov w5, w32.CREATE_NO_WINDOW
																		mov x6, 0                       // lpEnvironment
																		mov x7, x20                     // lpCurrentDirectory
																		call [iat_CreateProcessA] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// spawn_stdio(x0=cmdline_rw, x1=h_stdin_or_0, x2=h_stdout, x3=WinProcess*) -> x0=1/0
																	align 4
																spawn_stdio:
																	frame save x29, x30, x19..x22, outargs 16, locals(si: w32.StartupInfoA) align 16
																		mov x19, x0                     // cmdline_rw
																		mov x20, x1                     // h_stdin
																		mov x21, x2                     // h_stdout
																		mov x22, x3                     // WinProcess*

																		add x9, sp, frame.si
																		mov x10, 13
																	.pss_z:
																		str xzr, [x9], 8
																		subs x10, x10, 1
																		b.ne .pss_z
																		mov w9, w32.StartupInfoA.SIZE
																		str w9, [sp, frame.si + w32.StartupInfoA.cb]
																		mov w9, w32.STARTF_USESTDHANDLES
																		str w9, [sp, frame.si + w32.StartupInfoA.dw_flags]

																		cbnz x20, .pss_hi
																		mov x0, w32.STD_INPUT_HANDLE
																		call [iat_GetStdHandle] using x8
																		mov x20, x0
																	.pss_hi:
																		str x20, [sp, frame.si + w32.StartupInfoA.h_std_input]
																		str x21, [sp, frame.si + w32.StartupInfoA.h_std_output]
																		str x21, [sp, frame.si + w32.StartupInfoA.h_std_error]

																		str xzr, [x22, 0]
																		str xzr, [x22, 8]
																		str xzr, [x22, 16]

																		add x9, sp, frame.si
																		str x9,  [sp, 0]
																		str x22, [sp, 8]
																		mov x0, 0
																		mov x1, x19
																		mov x2, 0
																		mov x3, 0
																		mov w4, 1                       // bInheritHandles = TRUE
																		mov w5, w32.CREATE_NO_WINDOW
																		mov x6, 0
																		mov x7, 0
																		call [iat_CreateProcessA] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// wait(x0=WinProcess*, w1=timeout_ms) -> w0=wait_result
																	align 4
																wait:
																	ldr x0, [x0, WinProcess.h_process]
																	tail [iat_WaitForSingleObject] using x8

																	// exit_code(x0=WinProcess*, x1=code_out: *u32) -> x0=1/0
																	align 4
																exit_code:
																	frame save x29, x30 align 16
																		ldr x0, [x0, WinProcess.h_process]
																		call [iat_GetExitCodeProcess] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// terminate(x0=WinProcess*, w1=exit_code) -> x0=1/0
																	align 4
																terminate:
																	frame save x29, x30 align 16
																		ldr x0, [x0, WinProcess.h_process]
																		call [iat_TerminateProcess] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// close(x0=WinProcess*)
																	align 4
																close:
																	frame save x29, x30, x19 align 16
																		mov x19, x0
																		ldr x0, [x19, WinProcess.h_thread]
																		cbz x0, .pc_p
																		call [iat_CloseHandle] using x8
																		str xzr, [x19, WinProcess.h_thread]
																	.pc_p:
																		ldr x0, [x19, WinProcess.h_process]
																		cbz x0, .pc_ret
																		call [iat_CloseHandle] using x8
																		str xzr, [x19, WinProcess.h_process]
																	.pc_ret:
																	end
																	ret

																	// env_get(x0=name_cstr, x1=dst_buf, w2=cap_u32) -> w0=len (0 if missing)
																	align 4
																env_get:
																	tail [iat_GetEnvironmentVariableA] using x8

																	// env_set(x0=name_cstr, x1=val_cstr_or_0) -> x0=1/0
																	align 4
																env_set:
																	frame save x29, x30 align 16
																		call [iat_SetEnvironmentVariableA] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// thread_create(x0=start_fn, x1=arg_ptr, x2=tid_out_or_0) -> x0=HANDLE or 0
																	align 4
																thread_create:
																	mov x5, x2                          // lpThreadId
																	mov x3, x1                          // lpParameter
																	mov x2, x0                          // lpStartAddress
																	mov x0, 0                           // lpThreadAttributes
																	mov x1, 0                           // dwStackSize (default)
																	mov w4, 0                           // dwCreationFlags
																	tail [iat_CreateThread] using x8

																	// thread_join(x0=thread_h, w1=timeout_ms) -> w0=wait_result
																	align 4
																thread_join:
																	tail [iat_WaitForSingleObject] using x8

																	// thread_close(x0=thread_h) -> x0=1/0
																	align 4
																thread_close:
																	frame save x29, x30 align 16
																		call [iat_CloseHandle] using x8
																		cmp w0, 0
																		cset x0, ne
																	end
																	ret

																	// thread_id() -> w0=tid
																	align 4
																thread_id:
																	tail [iat_GetCurrentThreadId] using x8

																	// spawn_thread(x0=Thread*, x1=entry, x2=arg, x3=const ThreadStack*) -> x0=0 or -1
																	align 4
																spawn_thread:
																	frame save x19, x29, x30 align 16
																		cbz x0, .st_err
																		cbz x1, .st_err
																		mov x19, x0
																		str xzr, [x19, Thread.handle]
																		str xzr, [x19, Thread.aux0]
																		mov x9, 0
																		cbz x3, .st_sz_ok
																		ldr x9, [x3, ThreadStack.size]
																	.st_sz_ok:
																		add x5, x19, Thread.aux0        // lpThreadId
																		mov x3, x2                      // lpParameter
																		mov x2, x1                      // lpStartAddress
																		mov x1, x9                      // dwStackSize
																		mov x0, 0                       // lpThreadAttributes
																		mov w4, 0                       // dwCreationFlags
																		call [iat_CreateThread] using x8
																		cbz x0, .st_err
																		str x0, [x19, Thread.handle]
																		mov x0, 0
																		b .st_done
																	.st_err:
																		mov x0, -1
																	.st_done:
																	end
																	ret

																	// join_thread(x0=Thread*) -> x0=0 or -1
																	align 4
																join_thread:
																	frame save x19, x20, x29, x30 align 16
																		cbz x0, .jt_err
																		mov x19, x0
																		ldr x0, [x19, Thread.handle]
																		cbz x0, .jt_err
																		mov w1, w32.INFINITE
																		call [iat_WaitForSingleObject] using x8
																		mov w20, w0
																		ldr x0, [x19, Thread.handle]
																		str xzr, [x19, Thread.handle]
																		call [iat_CloseHandle] using x8
																		cmp w20, w32.WAIT_OBJECT_0
																		mov x9, -1
																		csel x0, xzr, x9, eq
																		b .jt_done
																	.jt_err:
																		mov x0, -1
																	.jt_done:
																	end
																	ret

																	// wait_multiple(w0=count, x1=handles_ptr, w2=wait_all, w3=timeout_ms) -> w0=wait_result
																	align 4
																wait_multiple:
																	tail [iat_WaitForMultipleObjects] using x8

																	// find_on_path(x0=name_cstr, x1=dst_buf, w2=cap_u32) -> x0=len (> 0 && < cap) or 0
																	// Searches PATH via SearchPathA (retrying with ".exe" when name has no '.').
																	// Rejects directories and buffer overflows; always NUL-terminates dst_buf when cap >= 1.
																	align 4
																find_on_path:
																	frame save x29, x30, x19, x20, x21, x22 align 16
																		mov x19, x0                     // name_cstr
																		mov x20, x1                     // dst_buf
																		mov w21, w2                     // cap_u32

																		cbz x20, .pfp_fail_no_buf
																		cbz w21, .pfp_fail_no_buf
																		strb wzr, [x20]
																		cmp w21, 1
																		b.ls .pfp_fail
																		cbz x19, .pfp_fail
																		ldrb w9, [x19]
																		cbz w9, .pfp_fail

																		// Attempt 1: SearchPathA(NULL, name_cstr, NULL, cap_u32, dst_buf, NULL)
																		mov x0, 0
																		mov x1, x19
																		mov x2, 0
																		mov w3, w21
																		mov x4, x20
																		mov x5, 0
																		call [iat_SearchPathA] using x8
																		cbz w0, .pfp_try_exe
																		cmp w0, w21
																		b.hs .pfp_fail                  // buffer too small
																		mov w22, w0

																		mov x0, x20
																		call [iat_GetFileAttributesA] using x8
																		cmn w0, 1                       // INVALID_FILE_ATTRIBUTES
																		b.eq .pfp_try_exe
																		tst w0, w32.FILE_ATTRIBUTE_DIRECTORY
																		b.ne .pfp_try_exe
																		mov w0, w22
																		b .pfp_ret

																	.pfp_try_exe:
																		mov x9, x19
																	.pfp_dot_lp:
																		ldrb w10, [x9], 1
																		cbz w10, .pfp_do_exe
																		cmp w10, '.'
																		b.eq .pfp_fail
																		b .pfp_dot_lp

																	.pfp_do_exe:
																		mov x0, 0
																		mov x1, x19
																		addr x2, _wproc_ext_exe
																		mov w3, w21
																		mov x4, x20
																		mov x5, 0
																		call [iat_SearchPathA] using x8
																		cbz w0, .pfp_fail
																		cmp w0, w21
																		b.hs .pfp_fail
																		mov w22, w0

																		mov x0, x20
																		call [iat_GetFileAttributesA] using x8
																		cmn w0, 1
																		b.eq .pfp_fail
																		tst w0, w32.FILE_ATTRIBUTE_DIRECTORY
																		b.ne .pfp_fail
																		mov w0, w22
																		b .pfp_ret

																	.pfp_fail:
																		strb wzr, [x20]
																	.pfp_fail_no_buf:
																		mov x0, 0
																	.pfp_ret:
																	end
																	ret

																elseif_arch x86_64

																	// pipe_create(rcx=WinPipe*, edx=inheritable_bool) -> rax=1/0
																	align 16
																pipe_create:
																	frame outargs 32, locals(sa: w32.SecurityAttributes) align 16
																		mov dword [rsp + frame.sa + w32.SecurityAttributes.n_length], w32.SecurityAttributes.SIZE
																		mov dword [rsp + frame.sa + w32.SecurityAttributes._pad0], 0
																		mov qword [rsp + frame.sa + w32.SecurityAttributes.lp_security_descriptor], 0
																		test edx, edx
																		setnz al
																		movzx eax, al
																		mov [rsp + frame.sa + w32.SecurityAttributes.b_inherit_handle], eax
																		mov dword [rsp + frame.sa + w32.SecurityAttributes._pad1], 0

																		lea rdx, [rcx + WinPipe.write_h]
																		lea r8,  [rsp + frame.sa]
																		xor r9d, r9d
																		call [iat_CreatePipe] // advise:contract iat_CreatePipe
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// pipe_set_inherit(rcx=handle, edx=inherit_bool) -> rax=1/0
																	align 16
																pipe_set_inherit:
																	frame outargs 32 align 16
																		test edx, edx
																		setnz r8b
																		movzx r8d, r8b
																		mov edx, w32.HANDLE_FLAG_INHERIT
																		call [iat_SetHandleInformation] // advise:contract iat_SetHandleInformation
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// spawn(rcx=cmdline_rw, rdx=cwd_or_0, r8=WinProcess*) -> rax=1/0
																	align 16
																spawn:
																	frame save rbx, r12, r13, outargs 80, locals(si: w32.StartupInfoA) align 16
																		mov rbx, rcx                    // cmdline_rw
																		mov r12, rdx                    // cwd
																		mov r13, r8                     // WinProcess*

																		lea r9, [rsp + frame.si]
																		xor ecx, ecx
																	.ps_z:
																		cmp ecx, 13
																		jae .ps_zd
																		mov qword [r9 + rcx * 8], 0
																		add ecx, 1
																		jmp .ps_z
																	.ps_zd:
																		mov dword [rsp + frame.si + w32.StartupInfoA.cb], w32.StartupInfoA.SIZE
																		mov qword [r13 + 0], 0
																		mov qword [r13 + 8], 0
																		mov qword [r13 + 16], 0

																		xor ecx, ecx                    // lpApplicationName
																		mov rdx, rbx                    // lpCommandLine
																		xor r8d, r8d                    // lpProcessAttributes
																		xor r9d, r9d                    // lpThreadAttributes
																		mov qword [rsp + 32], 0         // bInheritHandles = FALSE
																		mov dword [rsp + 40], w32.CREATE_NO_WINDOW
																		mov qword [rsp + 48], 0         // lpEnvironment
																		mov [rsp + 56], r12             // lpCurrentDirectory
																		lea rax, [rsp + frame.si]
																		mov [rsp + 64], rax             // lpStartupInfo
																		mov [rsp + 72], r13             // lpProcessInformation
																		call [iat_CreateProcessA] // advise:contract iat_CreateProcessA
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// spawn_stdio(rcx=cmdline_rw, rdx=h_stdin_or_0, r8=h_stdout, r9=WinProcess*) -> rax=1/0
																	align 16
																spawn_stdio:
																	frame save rbx, r12, r13, r14, outargs 80, locals(si: w32.StartupInfoA) align 16
																		mov rbx, rcx                    // cmdline_rw
																		mov r12, rdx                    // h_stdin
																		mov r13, r8                     // h_stdout
																		mov r14, r9                     // WinProcess*

																		lea r9, [rsp + frame.si]
																		xor ecx, ecx
																	.pss_z:
																		cmp ecx, 13
																		jae .pss_zd
																		mov qword [r9 + rcx * 8], 0
																		add ecx, 1
																		jmp .pss_z
																	.pss_zd:
																		mov dword [rsp + frame.si + w32.StartupInfoA.cb], w32.StartupInfoA.SIZE
																		mov dword [rsp + frame.si + w32.StartupInfoA.dw_flags], w32.STARTF_USESTDHANDLES

																		test r12, r12
																		jnz .pss_hi
																		mov ecx, w32.STD_INPUT_HANDLE
																		call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
																		mov r12, rax
																	.pss_hi:
																		mov [rsp + frame.si + w32.StartupInfoA.h_std_input], r12
																		mov [rsp + frame.si + w32.StartupInfoA.h_std_output], r13
																		mov [rsp + frame.si + w32.StartupInfoA.h_std_error], r13

																		mov qword [r14 + 0], 0
																		mov qword [r14 + 8], 0
																		mov qword [r14 + 16], 0

																		xor ecx, ecx
																		mov rdx, rbx
																		xor r8d, r8d
																		xor r9d, r9d
																		mov qword [rsp + 32], 1         // bInheritHandles = TRUE
																		mov dword [rsp + 40], w32.CREATE_NO_WINDOW
																		mov qword [rsp + 48], 0
																		mov qword [rsp + 56], 0
																		lea rax, [rsp + frame.si]
																		mov [rsp + 64], rax
																		mov [rsp + 72], r14
																		call [iat_CreateProcessA] // advise:contract iat_CreateProcessA
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// wait(rcx=WinProcess*, edx=timeout_ms) -> eax=wait_result
																	align 16
																wait:
																	frame outargs 32 align 16
																		mov rcx, [rcx + WinProcess.h_process]
																		call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																	end
																	ret

																	// exit_code(rcx=WinProcess*, rdx=code_out) -> rax=1/0
																	align 16
																exit_code:
																	frame outargs 32 align 16
																		mov rcx, [rcx + WinProcess.h_process]
																		call [iat_GetExitCodeProcess] // advise:contract iat_GetExitCodeProcess
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// terminate(rcx=WinProcess*, edx=exit_code) -> rax=1/0
																	align 16
																terminate:
																	frame outargs 32 align 16
																		mov rcx, [rcx + WinProcess.h_process]
																		call [iat_TerminateProcess] // advise:contract iat_TerminateProcess
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// close(rcx=WinProcess*)
																	align 16
																close:
																	frame save rbx, outargs 32 align 16
																		mov rbx, rcx
																		mov rcx, [rbx + WinProcess.h_thread]
																		test rcx, rcx
																		jz .pc_p
																		call [iat_CloseHandle] // advise:contract iat_CloseHandle
																		mov qword [rbx + WinProcess.h_thread], 0
																	.pc_p:
																		mov rcx, [rbx + WinProcess.h_process]
																		test rcx, rcx
																		jz .pc_ret
																		call [iat_CloseHandle] // advise:contract iat_CloseHandle
																		mov qword [rbx + WinProcess.h_process], 0
																	.pc_ret:
																	end
																	ret

																	// env_get(rcx=name_cstr, rdx=dst_buf, r8d=cap) -> eax=len
																	align 16
																env_get:
																	frame outargs 32 align 16
																		call [iat_GetEnvironmentVariableA] // advise:contract iat_GetEnvironmentVariableA
																	end
																	ret

																	// env_set(rcx=name_cstr, rdx=val_cstr_or_0) -> rax=1/0
																	align 16
																env_set:
																	frame outargs 32 align 16
																		call [iat_SetEnvironmentVariableA] // advise:contract iat_SetEnvironmentVariableA
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// thread_create(rcx=start_fn, rdx=arg_ptr, r8=tid_out_or_0) -> rax=HANDLE or 0
																	align 16
																thread_create:
																	frame outargs 48 align 16
																		mov qword [rsp + 32], 0         // dwCreationFlags = 0
																		mov [rsp + 40], r8              // lpThreadId
																		mov r9, rdx                     // lpParameter
																		mov r8, rcx                     // lpStartAddress
																		xor ecx, ecx                    // lpThreadAttributes
																		xor edx, edx                    // dwStackSize
																		call [iat_CreateThread] // advise:contract iat_CreateThread
																	end
																	ret

																	// thread_join(rcx=thread_h, edx=timeout_ms) -> eax=wait_result
																	align 16
																thread_join:
																	frame outargs 32 align 16
																		call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																	end
																	ret

																	// thread_close(rcx=thread_h) -> rax=1/0
																	align 16
																thread_close:
																	frame outargs 32 align 16
																		call [iat_CloseHandle] // advise:contract iat_CloseHandle
																		test eax, eax
																		setnz al
																		movzx eax, al
																	end
																	ret

																	// thread_id() -> eax=tid
																	align 16
																thread_id:
																	frame outargs 32 align 16
																		call [iat_GetCurrentThreadId] // advise:contract iat_GetCurrentThreadId
																	end
																	ret

																	// spawn_thread(rcx=Thread*, rdx=entry, r8=arg, r9=const ThreadStack*) -> rax=0 or -1
																	align 16
																spawn_thread:
																	frame save rbx, outargs 48 align 16
																		test rcx, rcx
																		jz .st_err
																		test rdx, rdx
																		jz .st_err
																		mov rbx, rcx
																		mov qword [rbx + Thread.handle], 0
																		mov qword [rbx + Thread.aux0], 0
																		xor eax, eax
																		test r9, r9
																		jz .st_sz_ok
																		mov rax, [r9 + ThreadStack.size]
																	.st_sz_ok:
																		mov qword [rsp + 32], 0         // dwCreationFlags
																		lea r10, [rbx + Thread.aux0]
																		mov [rsp + 40], r10             // lpThreadId
																		mov r9, r8                      // lpParameter
																		mov r8, rdx                     // lpStartAddress
																		mov rdx, rax                    // dwStackSize
																		xor ecx, ecx                    // lpThreadAttributes
																		call [iat_CreateThread] // advise:contract iat_CreateThread
																		test rax, rax
																		jz .st_err
																		mov [rbx + Thread.handle], rax
																		xor eax, eax
																		jmp .st_done
																	.st_err:
																		mov rax, -1
																	.st_done:
																	end
																	ret

																	// join_thread(rcx=Thread*) -> rax=0 or -1
																	align 16
																join_thread:
																	frame save rbx, r12, outargs 32 align 16
																		test rcx, rcx
																		jz .jt_err
																		mov rbx, rcx
																		mov rcx, [rbx + Thread.handle]
																		test rcx, rcx
																		jz .jt_err
																		mov edx, w32.INFINITE
																		call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																		mov r12d, eax
																		mov rcx, [rbx + Thread.handle]
																		mov qword [rbx + Thread.handle], 0
																		call [iat_CloseHandle] // advise:contract iat_CloseHandle
																		test r12d, r12d
																		jnz .jt_err
																		xor eax, eax
																		jmp .jt_done
																	.jt_err:
																		mov rax, -1
																	.jt_done:
																	end
																	ret

																	// wait_multiple(ecx=count, rdx=handles_ptr, r8d=wait_all, r9d=timeout_ms) -> eax=wait_result
																	align 16
																wait_multiple:
																	frame outargs 32 align 16
																		call [iat_WaitForMultipleObjects] // advise:contract iat_WaitForMultipleObjects
																	end
																	ret

																	// find_on_path(rcx=name_cstr, rdx=dst_buf, r8d=cap_u32) -> rax=len (> 0 && < cap) or 0
																	// Searches PATH via SearchPathA (retrying with ".exe" when name has no '.').
																	// Rejects directories and buffer overflows; always NUL-terminates dst_buf when cap >= 1.
																	align 16
																find_on_path:
																	frame save rbx, r12, r13, r14, outargs 48 align 16
																		mov rbx, rcx                    // name_cstr
																		mov r12, rdx                    // dst_buf
																		mov r13d, r8d                   // cap_u32

																		test r12, r12
																		jz .pfp_fail_no_buf
																		test r13d, r13d
																		jz .pfp_fail_no_buf
																		mov byte [r12], 0
																		cmp r13d, 1
																		jbe .pfp_fail
																		test rbx, rbx
																		jz .pfp_fail
																		cmp byte [rbx], 0
																		je .pfp_fail

																		// Attempt 1: SearchPathA(NULL, name_cstr, NULL, cap_u32, dst_buf, NULL)
																		xor ecx, ecx
																		mov rdx, rbx
																		xor r8d, r8d
																		mov r9d, r13d
																		mov [rsp + 32], r12
																		mov qword [rsp + 40], 0
																		call [iat_SearchPathA] // advise:contract iat_SearchPathA
																		test eax, eax
																		jz .pfp_try_exe
																		cmp eax, r13d
																		jae .pfp_fail                   // buffer too small
																		mov r14d, eax

																		mov rcx, r12
																		call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
																		cmp eax, -1
																		je .pfp_try_exe
																		test eax, w32.FILE_ATTRIBUTE_DIRECTORY
																		jnz .pfp_try_exe
																		mov eax, r14d
																		jmp .pfp_ret

																	.pfp_try_exe:
																		mov rax, rbx
																	.pfp_dot_lp:
																		mov cl, [rax]
																		test cl, cl
																		jz .pfp_do_exe
																		cmp cl, '.'
																		je .pfp_fail
																		add rax, 1
																		jmp .pfp_dot_lp

																	.pfp_do_exe:
																		xor ecx, ecx
																		mov rdx, rbx
																		lea r8, [rel _wproc_ext_exe]
																		mov r9d, r13d
																		mov [rsp + 32], r12
																		mov qword [rsp + 40], 0
																		call [iat_SearchPathA] // advise:contract iat_SearchPathA
																		test eax, eax
																		jz .pfp_fail
																		cmp eax, r13d
																		jae .pfp_fail
																		mov r14d, eax

																		mov rcx, r12
																		call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
																		cmp eax, -1
																		je .pfp_fail
																		test eax, w32.FILE_ATTRIBUTE_DIRECTORY
																		jnz .pfp_fail
																		mov eax, r14d
																		jmp .pfp_ret

																	.pfp_fail:
																		mov byte [r12], 0
																	.pfp_fail_no_buf:
																		xor eax, eax
																	.pfp_ret:
																	end
																	ret

																else
																	assert 0
															end

															end

															// ---- Composable PE32+ Import Regions for KERNEL32.dll ----
															dll_import wproc, "KERNEL32.dll"
																CreatePipe
																SetHandleInformation
																CreateProcessA
																WaitForSingleObject
																WaitForMultipleObjects
																GetExitCodeProcess
																TerminateProcess
																CloseHandle
																GetStdHandle
																GetEnvironmentVariableA
																SetEnvironmentVariableA
																CreateThread
																GetCurrentThreadId
																SearchPathA
																GetFileAttributesA
															end

															region iat, align=8
																emit wproc_iat
															end

															region idt, align=4
																emit wproc_idt
															end

															region rdata, align=8
																emit wproc_rdata
															_wproc_ext_exe: cstr ".exe"
															end
