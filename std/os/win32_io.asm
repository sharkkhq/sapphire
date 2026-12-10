// std/os/win32_io.asm — Layer 2: Dual-Arch Composable Windows Console I/O, Files, Memory, Clock, DLLs & Events
// Targets: `win64_a64` (and raw `aarch64`) + `win64_x64` (AMD64).
// Dependencies: Layer 0 (std/abi/win32.asm) only — zero USER32 or graphics-API deps.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wio.text
//   IAT    -> emit wio.iat
//   IDT    -> emit wio.idt
//   .rdata -> emit wio.rdata

module_version 1, 0, 0

import "../abi/win32.asm" as w32

if_arch x86
	bits 64
end

// Caller-owned console handle state (16 bytes)
struct WinConsole
	stdout_h: u64
	stderr_h: u64
end
assert WinConsole.SIZE == 16

// Caller-owned high-resolution QPC timer state (16 bytes)
struct WinClock
	freq:  u64
	start: u64
end
assert WinClock.SIZE == 16

// ============================================================================
// Contracts (active under ABI-profiled targets win64_a64 / win64_x64;
// omitted under raw ABI_NONE `--target aarch64` to preserve legacy example counts)
// ============================================================================
if_abi none
else
	// Callback contracts for KERNEL32.dll IAT slots
	contract iat_GetStdHandle
		callback
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end
		contract iat_WriteFile
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end
			contract iat_ReadFile
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_ExitProcess
					callback
						inputs    abi.arg0
						outputs   none
						clobbers  abi.volatile, flags
						stack_max 0
						noreturn
					end
					contract iat_GetModuleHandleA
						callback
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_GetCommandLineA
							callback
								inputs    none
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end
							contract iat_CreateEventA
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
									contract iat_CreateFileA
										callback
											inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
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
											contract iat_VirtualAlloc
												callback
													inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
													outputs   abi.ret0
													clobbers  abi.volatile, flags
													stack_max 0
													stack_net 0
												end
												contract iat_VirtualFree
													callback
														inputs    abi.arg0, abi.arg1, abi.arg2
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end
													contract iat_VirtualProtect
														callback
															inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
															outputs   abi.ret0
															clobbers  abi.volatile, flags
															stack_max 0
															stack_net 0
														end
														contract iat_QueryPerformanceCounter
															callback
																inputs    abi.arg0
																outputs   abi.ret0
																clobbers  abi.volatile, flags
																stack_max 0
																stack_net 0
															end
															contract iat_QueryPerformanceFrequency
																callback
																	inputs    abi.arg0
																	outputs   abi.ret0
																	clobbers  abi.volatile, flags
																	stack_max 0
																	stack_net 0
																end
																contract iat_Sleep
																	callback
																		inputs    abi.arg0
																		outputs   none
																		clobbers  abi.volatile, flags
																		stack_max 0
																		stack_net 0
																	end
																	contract iat_GetLastError
																		callback
																			inputs    none
																			outputs   abi.ret0
																			clobbers  abi.volatile, flags
																			stack_max 0
																			stack_net 0
																		end
																		contract iat_GetCurrentProcessId
																			callback
																				inputs    none
																				outputs   abi.ret0
																				clobbers  abi.volatile, flags
																				stack_max 0
																				stack_net 0
																			end
																			contract iat_GetConsoleMode
																				callback
																					inputs    abi.arg0, abi.arg1
																					outputs   abi.ret0
																					clobbers  abi.volatile, flags
																					stack_max 0
																					stack_net 0
																				end
																				contract iat_SetConsoleMode
																					callback
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, flags
																						stack_max 0
																						stack_net 0
																					end
																					contract iat_GetConsoleScreenBufferInfo
																						callback
																							inputs    abi.arg0, abi.arg1
																							outputs   abi.ret0
																							clobbers  abi.volatile, flags
																							stack_max 0
																							stack_net 0
																						end
																						contract iat_LoadLibraryA
																							callback
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, flags
																								stack_max 0
																								stack_net 0
																							end
																							contract iat_GetProcAddress
																								callback
																									inputs    abi.arg0, abi.arg1
																									outputs   abi.ret0
																									clobbers  abi.volatile, flags
																									stack_max 0
																									stack_net 0
																								end
																								contract iat_FreeLibrary
																									callback
																										inputs    abi.arg0
																										outputs   abi.ret0
																										clobbers  abi.volatile, flags
																										stack_max 0
																										stack_net 0
																									end

																									// Public routine contracts
																									contract con_init
																										inputs    abi.arg0
																										outputs   none
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 64
																										stack_net 0
																									end
																									contract con_write
																										inputs    abi.arg0, abi.arg1, abi.arg2
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 80
																										stack_net 0
																									end
																									contract con_write_err
																										inputs    abi.arg0, abi.arg1, abi.arg2
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 80
																										stack_net 0
																									end
																									contract con_read
																										inputs    abi.arg0, abi.arg1
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 96
																										stack_net 0
																									end
																									contract con_enable_vt
																										inputs    abi.arg0
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 80
																										stack_net 0
																									end
																									contract con_get_size
																										inputs    abi.arg0, abi.arg1, abi.arg2
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 112
																										stack_net 0
																									end
																									contract con_puts
																										inputs    abi.arg0, abi.arg1
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 80
																										stack_net 0
																									end
																									contract con_put_u64
																										inputs    abi.arg0, abi.arg1
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 160
																										stack_net 0
																									end
																									contract con_put_i64
																										inputs    abi.arg0, abi.arg1
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 224
																										stack_net 0
																									end
																									contract con_fail
																										inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																										outputs   none
																										clobbers  abi.volatile, abi.callee_saved_gp, abi.lr, flags
																										stack_max 320
																										noreturn
																									end
																									contract file_write_two
																										inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 160
																										stack_net 0
																									end
																									contract file_write_all
																										inputs    abi.arg0, abi.arg1, abi.arg2
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 224
																										stack_net 0
																									end
																									contract file_read_all
																										inputs    abi.arg0, abi.arg1, abi.arg2
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 160
																										stack_net 0
																									end
																									contract vmem_alloc
																										inputs    abi.arg0
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract vmem_free
																										inputs    abi.arg0
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract vmem_protect
																										inputs    abi.arg0, abi.arg1, abi.arg2
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 80
																										stack_net 0
																									end
																									contract clock_init
																										inputs    abi.arg0
																										outputs   none
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 64
																										stack_net 0
																									end
																									contract clock_elapsed_f32
																										inputs    abi.arg0
																										outputs   abi.fret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 80
																										stack_net 0
																									end
																									contract clock_monotonic_ns
																										inputs    abi.arg0
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 80
																										stack_net 0
																									end
																									contract sleep_ms
																										inputs    abi.arg0
																										outputs   none
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract get_last_error
																										inputs    none
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract get_pid
																										inputs    none
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract event_create
																										inputs    none
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract event_wait
																										inputs    abi.arg0, abi.arg1
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract get_cmdline
																										inputs    none
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract get_module_handle
																										inputs    none
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract load_library
																										inputs    abi.arg0
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract get_proc_address
																										inputs    abi.arg0, abi.arg1
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract free_library
																										inputs    abi.arg0
																										outputs   abi.ret0
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										stack_net 0
																									end
																									contract exit_process
																										inputs    abi.arg0
																										outputs   none
																										clobbers  abi.volatile, abi.lr, flags
																										stack_max 48
																										noreturn
																									end
																								end

																								// ============================================================================
																								// Implementation Region
																								// ============================================================================
																								region text, align=16

																								if_arch aarch64

																									// con_init(x0 = WinConsole*)
																									align 4
																									con_init:
																										frame save x29, x30, x19 align 16
																											mov x19, x0
																											mov x0, w32.STD_OUTPUT_HANDLE
																											call [iat_GetStdHandle] using x8
																											str x0, [x19, WinConsole.stdout_h]
																											mov x0, w32.STD_ERROR_HANDLE
																											call [iat_GetStdHandle] using x8
																											str x0, [x19, WinConsole.stderr_h]
																										end
																										ret

																										// con_write(x0 = WinConsole*, x1 = buf, x2 = len) -> x0 = bytes_written
																										align 4
																									con_write:
																										frame save x29, x30, locals(written: u32) align 16
																											ldr x0, [x0, WinConsole.stdout_h]
																											str wzr, [sp, frame.written]
																											add x3, sp, frame.written
																											mov x4, 0
																											call [iat_WriteFile] using x8
																											ldr w0, [sp, frame.written]
																										end
																										ret

																										// con_write_err(x0 = WinConsole*, x1 = buf, x2 = len) -> x0 = bytes_written
																										align 4
																									con_write_err:
																										frame save x29, x30, locals(written: u32) align 16
																											ldr x0, [x0, WinConsole.stderr_h]
																											str wzr, [sp, frame.written]
																											add x3, sp, frame.written
																											mov x4, 0
																											call [iat_WriteFile] using x8
																											ldr w0, [sp, frame.written]
																										end
																										ret

																										// con_read(x0 = dst_buf, x1 = max_len) -> x0 = bytes_read or -1
																										align 4
																									con_read:
																										frame save x29, x30, x19, x20, locals(nread: u32) align 16
																											mov x19, x0
																											mov x20, x1
																											mov x0, w32.STD_INPUT_HANDLE
																											call [iat_GetStdHandle] using x8
																											cbz x0, .cr_fail
																											cmp x0, -1
																											b.eq .cr_fail
																											str wzr, [sp, frame.nread]
																											mov x1, x19
																											mov x2, x20
																											add x3, sp, frame.nread
																											mov x4, 0
																											call [iat_ReadFile] using x8
																											cbz w0, .cr_fail
																											ldr w0, [sp, frame.nread]
																											b .cr_ret
																										.cr_fail:
																											mov x0, -1
																										.cr_ret:
																										end
																										ret

																										// con_enable_vt(x0 = WinConsole*) -> x0 = 1 if VT enabled, 0 otherwise (e.g. redirected pipe)
																										align 4
																									con_enable_vt:
																										frame save x29, x30, x19, locals(mode: u32) align 16
																											ldr x19, [x0, WinConsole.stdout_h]
																											cbz x19, .vt_no
																											cmp x19, -1
																											b.eq .vt_no
																											mov x0, x19
																											add x1, sp, frame.mode
																											call [iat_GetConsoleMode] using x8
																											cbz w0, .vt_no
																											ldr w1, [sp, frame.mode]
																											mov w9, w32.ENABLE_PROCESSED_OUTPUT | w32.ENABLE_VIRTUAL_TERMINAL_PROCESSING
																											orr w1, w1, w9
																											mov x0, x19
																											call [iat_SetConsoleMode] using x8
																											cbz w0, .vt_no
																											mov x0, 1
																											b .vt_ret
																										.vt_no:
																											mov x0, 0
																										.vt_ret:
																										end
																										ret

																										// con_get_size(x0 = WinConsole*, x1 = cols_out: *u32, x2 = rows_out: *u32) -> x0 = 1 on success, 0 on failure
																										align 4
																									con_get_size:
																										frame save x29, x30, x19, x20, locals(csbi: w32.ConsoleScreenBufferInfo) align 16
																											mov x19, x1
																											mov x20, x2
																											ldr x0, [x0, WinConsole.stdout_h]
																											cbz x0, .gs_no
																											cmp x0, -1
																											b.eq .gs_no
																											add x1, sp, frame.csbi
																											call [iat_GetConsoleScreenBufferInfo] using x8
																											cbz w0, .gs_no
																											ldrsh w9,  [sp, frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.left]
																											ldrsh w10, [sp, frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.right]
																											sub w10, w10, w9
																											add w10, w10, 1
																											str w10, [x19]
																											ldrsh w9,  [sp, frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.top]
																											ldrsh w10, [sp, frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.bottom]
																											sub w10, w10, w9
																											add w10, w10, 1
																											str w10, [x20]
																											mov x0, 1
																											b .gs_ret
																										.gs_no:
																											mov x0, 0
																										.gs_ret:
																										end
																										ret

																										// con_puts(x0 = WinConsole*, x1 = cstr)
																										align 4
																									con_puts:
																										mov x2, 0
																									.cp_len:
																										ldrb w3, [x1, x2]
																										cbz w3, .cp_go
																										add x2, x2, 1
																										b .cp_len
																									.cp_go:
																										b con_write

																										// con_put_u64(x0 = WinConsole*, x1 = val)
																										align 4
																									con_put_u64:
																										frame save x29, x30, locals(buf: u8[32]) align 16
																											add x3, sp, frame.buf + 32
																											mov x4, x3
																											mov x2, 10
																											cbnz x1, .pu_lp
																											mov w5, '0'
																											strb w5, [x4, -1]!
																											b .pu_wr
																										.pu_lp:
																											cbz x1, .pu_wr
																											udiv x5, x1, x2
																											msub x6, x5, x2, x1
																											add w6, w6, '0'
																											strb w6, [x4, -1]!
																											mov x1, x5
																											b .pu_lp
																										.pu_wr:
																											sub x2, x3, x4
																											mov x1, x4
																											bl con_write
																										end
																										ret

																										// con_put_i64(x0 = WinConsole*, x1 = val) -> x0 = total bytes written
																										align 4
																									con_put_i64:
																										frame save x29, x30, x19, x20, x21 align 16
																											mov x19, x0
																											mov x20, x1
																											mov x21, 0
																											tbz x20, 63, .pi_pos
																											neg x20, x20
																											addr x1, s_wio_minus
																											mov x2, 1
																											bl con_write
																											mov x21, x0
																										.pi_pos:
																											mov x0, x19
																											mov x1, x20
																											bl con_put_u64
																											add x0, x0, x21
																										end
																										ret

																										// con_fail(x0 = WinConsole*, x1 = pfx_cstr, x2 = step_cstr, x3 = code_i64) [noreturn]
																										align 4
																									con_fail:
																										frame save x29, x30, x19..x22 align 16
																											mov x19, x0
																											mov x20, x2
																											mov x21, x3
																											bl con_puts
																											mov x0, x19
																											mov x1, x20
																											bl con_puts
																											mov x0, x19
																											addr x1, s_wio_rc
																											bl con_puts
																											mov x0, x19
																											mov x1, x21
																											bl con_put_i64
																											mov x0, x19
																											addr x1, s_wio_nl
																											bl con_puts
																											mov w0, 1
																											bl exit_process
																										end

																										// file_write_two(x0 = path_cstr, x1 = hdr, x2 = hdr_len, x3 = body, x4 = body_len) -> x0 = ok (1/0)
																										align 4
																									file_write_two:
																										frame save x29, x30, x19..x24, locals(written: u32) align 16
																											mov x19, x1                 // hdr
																											mov x20, x2                 // hdr_len
																											mov x21, x3                 // body
																											mov x22, x4                 // body_len

																											mov w1, w32.GENERIC_WRITE
																											mov w2, 0
																											mov x3, 0
																											mov w4, w32.CREATE_ALWAYS
																											mov w5, w32.FILE_ATTRIBUTE_NORMAL
																											mov x6, 0
																											call [iat_CreateFileA] using x8
																											cmp x0, -1
																											b.eq .fwt_fail
																											mov x23, x0                 // handle
																											mov x24, 1                  // ok = 1

																										.fwt_hdr_lp:
																											cbz x20, .fwt_body_lp
																											str wzr, [sp, frame.written]
																											movi x9, 0x40000000
																											cmp x20, x9
																											csel x2, x20, x9, lo
																											mov x0, x23
																											mov x1, x19
																											add x3, sp, frame.written
																											mov x4, 0
																											call [iat_WriteFile] using x8
																											cbz w0, .fwt_err
																											ldr w9, [sp, frame.written]
																											cbz w9, .fwt_err
																											add x19, x19, x9
																											sub x20, x20, x9
																											b .fwt_hdr_lp

																										.fwt_body_lp:
																											cbz x22, .fwt_close
																											str wzr, [sp, frame.written]
																											movi x9, 0x40000000
																											cmp x22, x9
																											csel x2, x22, x9, lo
																											mov x0, x23
																											mov x1, x21
																											add x3, sp, frame.written
																											mov x4, 0
																											call [iat_WriteFile] using x8
																											cbz w0, .fwt_err
																											ldr w9, [sp, frame.written]
																											cbz w9, .fwt_err
																											add x21, x21, x9
																											sub x22, x22, x9
																											b .fwt_body_lp

																										.fwt_err:
																											mov x24, 0
																										.fwt_close:
																											mov x0, x23
																											call [iat_CloseHandle] using x8
																											mov x0, x24
																											b .fwt_ret
																										.fwt_fail:
																											mov x0, 0
																										.fwt_ret:
																										end
																										ret

																										// file_write_all(x0 = path_cstr, x1 = buf, x2 = len) -> x0 = ok (1/0)
																										align 4
																									file_write_all:
																										mov x3, 0
																										mov x4, 0
																										b file_write_two

																										// file_read_all(x0 = path_cstr, x1 = dst_buf, x2 = max_len) -> x0 = bytes_read or -1
																										align 4
																									file_read_all:
																										frame save x29, x30, x19..x23, locals(nread: u32) align 16
																											mov x19, x1                 // cur dst
																											mov x20, x2                 // rem cap
																											mov x23, 0                  // total read

																											mov w1, w32.GENERIC_READ
																											mov w2, w32.FILE_SHARE_READ
																											mov x3, 0
																											mov w4, w32.OPEN_EXISTING
																											mov w5, w32.FILE_ATTRIBUTE_NORMAL
																											mov x6, 0
																											call [iat_CreateFileA] using x8
																											cmp x0, -1
																											b.eq .fra_fail
																											mov x21, x0
																											mov x22, 1                  // ok

																										.fra_lp:
																											cbz x20, .fra_close
																											str wzr, [sp, frame.nread]
																											movi x9, 0x40000000
																											cmp x20, x9
																											csel x2, x20, x9, lo
																											mov x0, x21
																											mov x1, x19
																											add x3, sp, frame.nread
																											mov x4, 0
																											call [iat_ReadFile] using x8
																											cbz w0, .fra_err
																											ldr w9, [sp, frame.nread]
																											cbz w9, .fra_close          // clean EOF
																											add x19, x19, x9
																											sub x20, x20, x9
																											add x23, x23, x9
																											b .fra_lp

																										.fra_err:
																											mov x22, 0
																										.fra_close:
																											mov x0, x21
																											call [iat_CloseHandle] using x8
																											cbz x22, .fra_fail
																											mov x0, x23
																											b .fra_ret
																										.fra_fail:
																											mov x0, -1
																										.fra_ret:
																										end
																										ret

																										// vmem_alloc(x0 = bytes) -> x0 = ptr or 0
																										align 4
																									vmem_alloc:
																										mov x1, x0
																										mov x0, 0
																										mov w2, w32.MEM_COMMIT | w32.MEM_RESERVE
																										mov w3, w32.PAGE_READWRITE
																										tail [iat_VirtualAlloc] using x8

																										// vmem_free(x0 = ptr)
																										align 4
																									vmem_free:
																										mov x1, 0
																										mov w2, w32.MEM_RELEASE
																										tail [iat_VirtualFree] using x8

																										// vmem_protect(x0 = ptr, x1 = bytes, w2 = new_prot) -> x0 = 1 on success, 0 on failure
																										align 4
																									vmem_protect:
																										frame save x29, x30, locals(old_prot: u32) align 16
																											add x3, sp, frame.old_prot
																											call [iat_VirtualProtect] using x8
																											cmp w0, 0
																											cset x0, ne
																										end
																										ret

																										// clock_init(x0 = WinClock*)
																										align 4
																									clock_init:
																										frame save x29, x30, x19 align 16
																											mov x19, x0
																											add x0, x19, WinClock.freq
																											call [iat_QueryPerformanceFrequency] using x8
																											add x0, x19, WinClock.start
																											call [iat_QueryPerformanceCounter] using x8
																										end
																										ret

																										// clock_elapsed_f32(x0 = WinClock*) -> s0 = elapsed seconds
																										align 4
																									clock_elapsed_f32:
																										frame save x29, x30, x19, locals(now: u64) align 16
																											mov x19, x0
																											add x0, sp, frame.now
																											call [iat_QueryPerformanceCounter] using x8
																											ldr x1, [sp, frame.now]
																											ldr x2, [x19, WinClock.start]
																											sub x1, x1, x2
																											ldr x3, [x19, WinClock.freq]
																											ucvtf d0, x1
																											ucvtf d1, x3
																											fdiv d0, d0, d1
																											fcvt s0, d0
																										end
																										ret

																										// clock_monotonic_ns(x0 = WinClock*) -> x0 = elapsed nanoseconds (overflow-safe)
																										align 4
																									clock_monotonic_ns:
																										frame save x29, x30, x19, locals(now: u64) align 16
																											mov x19, x0
																											add x0, sp, frame.now
																											call [iat_QueryPerformanceCounter] using x8
																											ldr x1, [sp, frame.now]
																											ldr x2, [x19, WinClock.start]
																											sub x1, x1, x2                  // delta ticks
																											ldr x3, [x19, WinClock.freq]
																											cbz x3, .cmn_z
																											udiv x4, x1, x3                 // whole seconds
																											msub x5, x4, x3, x1             // rem ticks (< freq)
																											movi x6, 1000000000
																											mul x4, x4, x6
																											mul x5, x5, x6
																											udiv x5, x5, x3
																											add x0, x4, x5
																											b .cmn_ret
																										.cmn_z:
																											mov x0, 0
																										.cmn_ret:
																										end
																										ret

																										// sleep_ms(w0 = ms)
																										align 4
																									sleep_ms:
																										tail [iat_Sleep] using x8

																										// get_last_error() -> w0 = last Win32 error code
																										align 4
																									get_last_error:
																										tail [iat_GetLastError] using x8

																										// get_pid() -> w0 = current process ID
																										align 4
																									get_pid:
																										tail [iat_GetCurrentProcessId] using x8

																										// event_create() -> x0 = HANDLE
																										align 4
																									event_create:
																										mov x0, 0
																										mov w1, 0
																										mov w2, 0
																										mov x3, 0
																										tail [iat_CreateEventA] using x8

																										// event_wait(x0 = HANDLE, w1 = timeout_ms) -> w0 = wait result
																										align 4
																									event_wait:
																										tail [iat_WaitForSingleObject] using x8

																										// get_cmdline() -> x0 = cstr
																										align 4
																									get_cmdline:
																										tail [iat_GetCommandLineA] using x8

																										// get_module_handle() -> x0 = HINSTANCE
																										align 4
																									get_module_handle:
																										mov x0, 0
																										tail [iat_GetModuleHandleA] using x8

																										// load_library(x0 = dll_cstr) -> x0 = HMODULE or 0
																										align 4
																									load_library:
																										tail [iat_LoadLibraryA] using x8

																										// get_proc_address(x0 = hmod, x1 = sym_cstr) -> x0 = fn_ptr or 0
																										align 4
																									get_proc_address:
																										tail [iat_GetProcAddress] using x8

																										// free_library(x0 = hmod) -> x0 = nonzero on success
																										align 4
																									free_library:
																										tail [iat_FreeLibrary] using x8

																										// exit_process(w0 = exit_code) [noreturn]
																										align 4
																									exit_process:
																										tail [iat_ExitProcess] using x8

																									elseif_arch x86_64

																										// con_init(rcx = WinConsole*)
																										align 16
																									con_init:
																										frame save rbx, outargs 32 align 16
																											mov rbx, rcx
																											mov ecx, w32.STD_OUTPUT_HANDLE
																											call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
																											mov [rbx + WinConsole.stdout_h], rax
																											mov ecx, w32.STD_ERROR_HANDLE
																											call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
																											mov [rbx + WinConsole.stderr_h], rax
																										end
																										ret

																										// con_write(rcx = WinConsole*, rdx = buf, r8 = len) -> rax = bytes_written
																										align 16
																									con_write:
																										frame outargs 48, locals(written: u32) align 16
																											mov rcx, [rcx + WinConsole.stdout_h]
																											mov dword [rsp + frame.written], 0
																											lea r9, [rsp + frame.written]
																											mov qword [rsp + 32], 0
																											call [iat_WriteFile] // advise:contract iat_WriteFile
																											mov eax, [rsp + frame.written]
																										end
																										ret

																										// con_write_err(rcx = WinConsole*, rdx = buf, r8 = len) -> rax = bytes_written
																										align 16
																									con_write_err:
																										frame outargs 48, locals(written: u32) align 16
																											mov rcx, [rcx + WinConsole.stderr_h]
																											mov dword [rsp + frame.written], 0
																											lea r9, [rsp + frame.written]
																											mov qword [rsp + 32], 0
																											call [iat_WriteFile] // advise:contract iat_WriteFile
																											mov eax, [rsp + frame.written]
																										end
																										ret

																										// con_read(rcx = dst_buf, rdx = max_len) -> rax = bytes_read or -1
																										align 16
																									con_read:
																										frame save rbx, r12, outargs 48, locals(nread: u32) align 16
																											mov rbx, rcx
																											mov r12, rdx
																											mov ecx, w32.STD_INPUT_HANDLE
																											call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
																											test rax, rax
																											jz .cr_fail
																											cmp rax, -1
																											je .cr_fail
																											mov dword [rsp + frame.nread], 0
																											mov rcx, rax
																											mov rdx, rbx
																											mov r8, r12
																											lea r9, [rsp + frame.nread]
																											mov qword [rsp + 32], 0
																											call [iat_ReadFile] // advise:contract iat_ReadFile
																											test eax, eax
																											jz .cr_fail
																											mov eax, [rsp + frame.nread]
																											jmp .cr_ret
																										.cr_fail:
																											mov rax, -1
																										.cr_ret:
																										end
																										ret

																										// con_enable_vt(rcx = WinConsole*) -> rax = 1 if enabled, 0 otherwise
																										align 16
																									con_enable_vt:
																										frame save rbx, outargs 32, locals(mode: u32) align 16
																											mov rbx, [rcx + WinConsole.stdout_h]
																											test rbx, rbx
																											jz .vt_no
																											cmp rbx, -1
																											je .vt_no
																											mov rcx, rbx
																											lea rdx, [rsp + frame.mode]
																											call [iat_GetConsoleMode] // advise:contract iat_GetConsoleMode
																											test eax, eax
																											jz .vt_no
																											mov edx, [rsp + frame.mode]
																											or edx, w32.ENABLE_PROCESSED_OUTPUT | w32.ENABLE_VIRTUAL_TERMINAL_PROCESSING
																											mov rcx, rbx
																											call [iat_SetConsoleMode] // advise:contract iat_SetConsoleMode
																											test eax, eax
																											jz .vt_no
																											mov eax, 1
																											jmp .vt_ret
																										.vt_no:
																											xor eax, eax
																										.vt_ret:
																										end
																										ret

																										// con_get_size(rcx = WinConsole*, rdx = cols_out, r8 = rows_out) -> rax = 1/0
																										align 16
																									con_get_size:
																										frame save rbx, r12, outargs 32, locals(csbi: w32.ConsoleScreenBufferInfo) align 16
																											mov rbx, rdx
																											mov r12, r8
																											mov rcx, [rcx + WinConsole.stdout_h]
																											test rcx, rcx
																											jz .gs_no
																											cmp rcx, -1
																											je .gs_no
																											lea rdx, [rsp + frame.csbi]
																											call [iat_GetConsoleScreenBufferInfo] // advise:contract iat_GetConsoleScreenBufferInfo
																											test eax, eax
																											jz .gs_no
																											movsx eax, word [rsp + frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.right]
																											movsx ecx, word [rsp + frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.left]
																											sub eax, ecx
																											add eax, 1
																											mov [rbx], eax
																											movsx eax, word [rsp + frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.bottom]
																											movsx ecx, word [rsp + frame.csbi + w32.ConsoleScreenBufferInfo.window + w32.SmallRect.top]
																											sub eax, ecx
																											add eax, 1
																											mov [r12], eax
																											mov eax, 1
																											jmp .gs_ret
																										.gs_no:
																											xor eax, eax
																										.gs_ret:
																										end
																										ret

																										// con_puts(rcx = WinConsole*, rdx = cstr) -> rax = bytes_written
																										align 16
																									con_puts:
																										xor r8d, r8d
																									.cp_len:
																										cmp byte [rdx + r8], 0
																										je .cp_go
																										add r8, 1
																										jmp .cp_len
																									.cp_go:
																										jmp con_write

																										// con_put_u64(rcx = WinConsole*, rdx = val) -> rax = bytes_written
																										align 16
																									con_put_u64:
																										frame save rbx, outargs 32, locals(buf: u8[32]) align 16
																											mov rbx, rcx
																											lea r9, [rsp + frame.buf + 32]
																											mov r10, r9
																											mov rax, rdx
																											mov r8d, 10
																											test rax, rax
																											jnz .pu_lp
																											sub r10, 1
																											mov byte [r10], '0'
																											jmp .pu_wr
																										.pu_lp:
																											test rax, rax
																											jz .pu_wr
																											xor edx, edx
																											div r8
																											add dl, '0'
																											sub r10, 1
																											mov [r10], dl
																											jmp .pu_lp
																										.pu_wr:
																											mov rcx, rbx
																											mov rdx, r10
																											mov r8, r9
																											sub r8, r10
																											call con_write
																										end
																										ret

																										// con_put_i64(rcx = WinConsole*, rdx = val) -> rax = total bytes written
																										align 16
																									con_put_i64:
																										frame save rbx, r12, r13, outargs 32 align 16
																											mov rbx, rcx
																											mov r12, rdx
																											xor r13d, r13d
																											test r12, r12
																											jns .pi_pos
																											neg r12
																											mov rcx, rbx
																											lea rdx, [rel s_wio_minus]
																											mov r8d, 1
																											call con_write
																											mov r13, rax
																										.pi_pos:
																											mov rcx, rbx
																											mov rdx, r12
																											call con_put_u64
																											add rax, r13
																										end
																										ret

																										// con_fail(rcx = WinConsole*, rdx = pfx, r8 = step, r9 = code_i64) [noreturn]
																										align 16
																									con_fail:
																										frame save rbx, r12, r13, outargs 32 align 16
																											mov rbx, rcx
																											mov r12, r8
																											mov r13, r9
																											call con_puts
																											mov rcx, rbx
																											mov rdx, r12
																											call con_puts
																											mov rcx, rbx
																											lea rdx, [rel s_wio_rc]
																											call con_puts
																											mov rcx, rbx
																											mov rdx, r13
																											call con_put_i64
																											mov rcx, rbx
																											lea rdx, [rel s_wio_nl]
																											call con_puts
																											mov ecx, 1
																											call exit_process
																										end

																										// file_write_two(rcx=path, rdx=hdr, r8=hdr_len, r9=body, [rsp+40]=body_len) -> rax = ok (1/0)
																										align 16
																									file_write_two:
																										// Load 5th arg body_len from caller's stack before frame adjusts rsp
																										mov rax, [rsp + 40]
																										frame save rbx, rdi, rsi, r12, r13, r14, outargs 64, locals(written: u32) align 16
																											mov rbx, rdx                    // hdr
																											mov r12, r8                     // hdr_len
																											mov r13, r9                     // body
																											mov r14, rax                    // body_len

																											// CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL)
																											mov edx, w32.GENERIC_WRITE
																											xor r8d, r8d
																											xor r9d, r9d
																											mov dword [rsp + 32], w32.CREATE_ALWAYS
																											mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
																											mov qword [rsp + 48], 0
																											call [iat_CreateFileA] // advise:contract iat_CreateFileA
																											cmp rax, -1
																											je .fwt_fail
																											mov rdi, rax                    // handle
																											mov esi, 1                      // ok = 1

																										.fwt_hdr_lp:
																											test r12, r12
																											jz .fwt_body_lp
																											mov dword [rsp + frame.written], 0
																											mov r8d, 0x40000000
																											cmp r12, r8
																											cmovb r8, r12
																											mov rcx, rdi
																											mov rdx, rbx
																											lea r9, [rsp + frame.written]
																											mov qword [rsp + 32], 0
																											call [iat_WriteFile] // advise:contract iat_WriteFile
																											test eax, eax
																											jz .fwt_err
																											mov eax, [rsp + frame.written]
																											test eax, eax
																											jz .fwt_err
																											add rbx, rax
																											sub r12, rax
																											jmp .fwt_hdr_lp

																										.fwt_body_lp:
																											test r14, r14
																											jz .fwt_close
																											mov dword [rsp + frame.written], 0
																											mov r8d, 0x40000000
																											cmp r14, r8
																											cmovb r8, r14
																											mov rcx, rdi
																											mov rdx, r13
																											lea r9, [rsp + frame.written]
																											mov qword [rsp + 32], 0
																											call [iat_WriteFile] // advise:contract iat_WriteFile
																											test eax, eax
																											jz .fwt_err
																											mov eax, [rsp + frame.written]
																											test eax, eax
																											jz .fwt_err
																											add r13, rax
																											sub r14, rax
																											jmp .fwt_body_lp

																										.fwt_err:
																											xor esi, esi
																										.fwt_close:
																											mov rcx, rdi
																											call [iat_CloseHandle] // advise:contract iat_CloseHandle
																											mov eax, esi
																											jmp .fwt_ret
																										.fwt_fail:
																											xor eax, eax
																										.fwt_ret:
																										end
																										ret

																										// file_write_all(rcx = path_cstr, rdx = buf, r8 = len) -> rax = ok (1/0)
																										align 16
																									file_write_all:
																										frame outargs 48 align 16
																											xor r9d, r9d
																											mov qword [rsp + 32], 0
																											call file_write_two
																										end
																										ret

																										// file_read_all(rcx = path_cstr, rdx = dst_buf, r8 = max_len) -> rax = bytes_read or -1
																										align 16
																									file_read_all:
																										frame save rbx, rdi, rsi, r12, r13, outargs 64, locals(nread: u32) align 16
																											mov rbx, rdx                    // cur dst
																											mov r12, r8                     // rem cap
																											xor r13d, r13d                  // total read

																											mov edx, w32.GENERIC_READ
																											mov r8d, w32.FILE_SHARE_READ
																											xor r9d, r9d
																											mov dword [rsp + 32], w32.OPEN_EXISTING
																											mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
																											mov qword [rsp + 48], 0
																											call [iat_CreateFileA] // advise:contract iat_CreateFileA
																											cmp rax, -1
																											je .fra_fail
																											mov rdi, rax                    // handle
																											mov esi, 1                      // ok

																										.fra_lp:
																											test r12, r12
																											jz .fra_close
																											mov dword [rsp + frame.nread], 0
																											mov r8d, 0x40000000
																											cmp r12, r8
																											cmovb r8, r12
																											mov rcx, rdi
																											mov rdx, rbx
																											lea r9, [rsp + frame.nread]
																											mov qword [rsp + 32], 0
																											call [iat_ReadFile] // advise:contract iat_ReadFile
																											test eax, eax
																											jz .fra_err
																											mov eax, [rsp + frame.nread]
																											test eax, eax
																											jz .fra_close
																											add rbx, rax
																											sub r12, rax
																											add r13, rax
																											jmp .fra_lp

																										.fra_err:
																											xor esi, esi
																										.fra_close:
																											mov rcx, rdi
																											call [iat_CloseHandle] // advise:contract iat_CloseHandle
																											test esi, esi
																											jz .fra_fail
																											mov rax, r13
																											jmp .fra_ret
																										.fra_fail:
																											mov rax, -1
																										.fra_ret:
																										end
																										ret

																										// vmem_alloc(rcx = bytes) -> rax = ptr or 0
																										align 16
																									vmem_alloc:
																										frame outargs 32 align 16
																											mov rdx, rcx
																											xor ecx, ecx
																											mov r8d, w32.MEM_COMMIT | w32.MEM_RESERVE
																											mov r9d, w32.PAGE_READWRITE
																											call [iat_VirtualAlloc] // advise:contract iat_VirtualAlloc
																										end
																										ret

																										// vmem_free(rcx = ptr) -> rax
																										align 16
																									vmem_free:
																										frame outargs 32 align 16
																											xor edx, edx
																											mov r8d, w32.MEM_RELEASE
																											call [iat_VirtualFree] // advise:contract iat_VirtualFree
																										end
																										ret

																										// vmem_protect(rcx = ptr, rdx = bytes, r8d = new_prot) -> rax = 1/0
																										align 16
																									vmem_protect:
																										frame outargs 32, locals(old_prot: u32) align 16
																											lea r9, [rsp + frame.old_prot]
																											call [iat_VirtualProtect] // advise:contract iat_VirtualProtect
																											test eax, eax
																											setnz al
																											movzx eax, al
																										end
																										ret

																										// clock_init(rcx = WinClock*)
																										align 16
																									clock_init:
																										frame save rbx, outargs 32 align 16
																											mov rbx, rcx
																											lea rcx, [rbx + WinClock.freq]
																											call [iat_QueryPerformanceFrequency] // advise:contract iat_QueryPerformanceFrequency
																											lea rcx, [rbx + WinClock.start]
																											call [iat_QueryPerformanceCounter] // advise:contract iat_QueryPerformanceCounter
																										end
																										ret

																										// clock_elapsed_f32(rcx = WinClock*) -> xmm0 = elapsed seconds
																										align 16
																									clock_elapsed_f32:
																										frame save rbx, outargs 32, locals(now: u64) align 16
																											mov rbx, rcx
																											lea rcx, [rsp + frame.now]
																											call [iat_QueryPerformanceCounter] // advise:contract iat_QueryPerformanceCounter
																											mov rax, [rsp + frame.now]
																											sub rax, [rbx + WinClock.start]
																											cvtsi2sd xmm0, rax
																											mov rax, [rbx + WinClock.freq]
																											cvtsi2sd xmm1, rax
																											divsd xmm0, xmm1
																											cvtsd2ss xmm0, xmm0
																										end
																										ret

																										// clock_monotonic_ns(rcx = WinClock*) -> rax = elapsed nanoseconds (overflow-safe)
																										align 16
																									clock_monotonic_ns:
																										frame save rbx, outargs 32, locals(now: u64) align 16
																											mov rbx, rcx
																											lea rcx, [rsp + frame.now]
																											call [iat_QueryPerformanceCounter] // advise:contract iat_QueryPerformanceCounter
																											mov rax, [rsp + frame.now]
																											sub rax, [rbx + WinClock.start]
																											mov r8, [rbx + WinClock.freq]
																											test r8, r8
																											jz .cmn_z
																											xor edx, edx
																											div r8                          // rax = whole secs, rdx = rem ticks
																											mov r9d, 1000000000
																											imul rcx, rax, 1000000000
																											mov rax, rdx
																											mul r9
																											div r8
																											add rax, rcx
																											jmp .cmn_ret
																										.cmn_z:
																											xor eax, eax
																										.cmn_ret:
																										end
																										ret

																										// sleep_ms(ecx = ms)
																										align 16
																									sleep_ms:
																										frame outargs 32 align 16
																											call [iat_Sleep] // advise:contract iat_Sleep
																										end
																										ret

																										// get_last_error() -> eax
																										align 16
																									get_last_error:
																										frame outargs 32 align 16
																											call [iat_GetLastError] // advise:contract iat_GetLastError
																										end
																										ret

																										// get_pid() -> eax
																										align 16
																									get_pid:
																										frame outargs 32 align 16
																											call [iat_GetCurrentProcessId] // advise:contract iat_GetCurrentProcessId
																										end
																										ret

																										// event_create() -> rax = HANDLE
																										align 16
																									event_create:
																										frame outargs 32 align 16
																											xor ecx, ecx
																											xor edx, edx
																											xor r8d, r8d
																											xor r9d, r9d
																											call [iat_CreateEventA] // advise:contract iat_CreateEventA
																										end
																										ret

																										// event_wait(rcx = HANDLE, edx = timeout_ms) -> eax = wait result
																										align 16
																									event_wait:
																										frame outargs 32 align 16
																											call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
																										end
																										ret

																										// get_cmdline() -> rax = cstr
																										align 16
																									get_cmdline:
																										frame outargs 32 align 16
																											call [iat_GetCommandLineA] // advise:contract iat_GetCommandLineA
																										end
																										ret

																										// get_module_handle() -> rax = HINSTANCE
																										align 16
																									get_module_handle:
																										frame outargs 32 align 16
																											xor ecx, ecx
																											call [iat_GetModuleHandleA] // advise:contract iat_GetModuleHandleA
																										end
																										ret

																										// load_library(rcx = dll_cstr) -> rax = HMODULE or 0
																										align 16
																									load_library:
																										frame outargs 32 align 16
																											call [iat_LoadLibraryA] // advise:contract iat_LoadLibraryA
																										end
																										ret

																										// get_proc_address(rcx = hmod, rdx = sym_cstr) -> rax = fn_ptr or 0
																										align 16
																									get_proc_address:
																										frame outargs 32 align 16
																											call [iat_GetProcAddress] // advise:contract iat_GetProcAddress
																										end
																										ret

																										// free_library(rcx = hmod) -> eax
																										align 16
																									free_library:
																										frame outargs 32 align 16
																											call [iat_FreeLibrary] // advise:contract iat_FreeLibrary
																										end
																										ret

																										// exit_process(ecx = exit_code) [noreturn]
																										align 16
																									exit_process:
																										frame outargs 32 align 16
																											call [iat_ExitProcess] // advise:contract iat_ExitProcess
																										end

																									else
																										assert 0
																								end

																								end

																								// ---- Composable PE32+ Import Regions for KERNEL32.dll (shared by ARM64 & AMD64) ----
																								dll_import k32, "KERNEL32.dll"
																									GetStdHandle
																									WriteFile
																									ReadFile
																									ExitProcess
																									GetModuleHandleA
																									GetCommandLineA
																									CreateEventA
																									WaitForSingleObject
																									CreateFileA
																									CloseHandle
																									VirtualAlloc
																									VirtualFree
																									VirtualProtect
																									QueryPerformanceCounter
																									QueryPerformanceFrequency
																									Sleep
																									GetLastError
																									GetCurrentProcessId
																									GetConsoleMode
																									SetConsoleMode
																									GetConsoleScreenBufferInfo
																									LoadLibraryA
																									GetProcAddress
																									FreeLibrary
																								end

																								region iat, align=8
																									emit k32_iat
																								end

																								region idt, align=4
																									emit k32_idt
																								end

																								region rdata, align=8
																									emit k32_rdata
																								s_wio_minus: cstr "-"
																								s_wio_rc:    cstr " rc="
																								s_wio_nl:    cstr "\n"
																								end
