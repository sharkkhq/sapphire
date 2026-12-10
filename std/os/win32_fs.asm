// std/os/win32_fs.asm — Layer 2: Dual-Arch Windows Filesystem, Directory Enumeration & Positioned I/O
// Targets: `win64_a64` and `win64_x64`.
// Dependencies: Layer 0 (std/abi/win32.asm) only. Zero hidden mutable globals.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wfs.text
//   IAT    -> emit wfs.iat
//   IDT    -> emit wfs.idt
//   .rdata -> emit wfs.rdata

module_version 1, 0, 0

import "../abi/win32.asm" as w32

if_arch x86
	bits 64
end

// ============================================================================
// Callback & Public Contracts
// ============================================================================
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
		contract iat_ReadFile
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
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
				contract iat_SetFilePointerEx
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_FlushFileBuffers
						callback
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_GetFileSizeEx
							callback
								inputs    abi.arg0, abi.arg1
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
								contract iat_GetOverlappedResult
									callback
										inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
										outputs   abi.ret0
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
										contract iat_GetFileAttributesA
											callback
												inputs    abi.arg0
												outputs   abi.ret0
												clobbers  abi.volatile, flags
												stack_max 0
												stack_net 0
											end
											contract iat_DeleteFileA
												callback
													inputs    abi.arg0
													outputs   abi.ret0
													clobbers  abi.volatile, flags
													stack_max 0
													stack_net 0
												end
												contract iat_MoveFileExA
													callback
														inputs    abi.arg0, abi.arg1, abi.arg2
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end
													contract iat_CreateDirectoryA
														callback
															inputs    abi.arg0, abi.arg1
															outputs   abi.ret0
															clobbers  abi.volatile, flags
															stack_max 0
															stack_net 0
														end
														contract iat_RemoveDirectoryA
															callback
																inputs    abi.arg0
																outputs   abi.ret0
																clobbers  abi.volatile, flags
																stack_max 0
																stack_net 0
															end
															contract iat_GetCurrentDirectoryA
																callback
																	inputs    abi.arg0, abi.arg1
																	outputs   abi.ret0
																	clobbers  abi.volatile, flags
																	stack_max 0
																	stack_net 0
																end
																contract iat_SetCurrentDirectoryA
																	callback
																		inputs    abi.arg0
																		outputs   abi.ret0
																		clobbers  abi.volatile, flags
																		stack_max 0
																		stack_net 0
																	end
																	contract iat_GetTempPathA
																		callback
																			inputs    abi.arg0, abi.arg1
																			outputs   abi.ret0
																			clobbers  abi.volatile, flags
																			stack_max 0
																			stack_net 0
																		end
																		contract iat_FindFirstFileA
																			callback
																				inputs    abi.arg0, abi.arg1
																				outputs   abi.ret0
																				clobbers  abi.volatile, flags
																				stack_max 0
																				stack_net 0
																			end
																			contract iat_FindNextFileA
																				callback
																					inputs    abi.arg0, abi.arg1
																					outputs   abi.ret0
																					clobbers  abi.volatile, flags
																					stack_max 0
																					stack_net 0
																				end
																				contract iat_FindClose
																					callback
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, flags
																						stack_max 0
																						stack_net 0
																					end

																					// ---- Public Routine Contracts ----
																					contract open
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 80
																						stack_net 0
																					end
																					contract close
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract read
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 80
																						stack_net 0
																					end
																					contract write
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 80
																						stack_net 0
																					end
																					contract write_all
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					contract seek
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 80
																						stack_net 0
																					end
																					contract flush
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract file_size
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 80
																						stack_net 0
																					end
																					contract pread
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 160
																						stack_net 0
																					end
																					contract pwrite
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 160
																						stack_net 0
																					end
																					contract exists
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract is_dir
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract delete
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract rename
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract mkdir
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract rmdir
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract getcwd
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract chdir
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract get_temp_path
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract find_first
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract find_next
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract find_close
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end

																					// ============================================================================
																					// Implementation Region
																					// ============================================================================
																					region text, align=16

																					if_arch aarch64

																						// open(x0=path, w1=access, w2=creation, w3=flags_attr) -> x0=HANDLE or INVALID_HANDLE_VALUE (-1)
																						align 4
																						open:
																							mov w4, w2
																							mov w5, w3
																							mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
																							mov x3, 0
																							mov x6, 0
																							tail [iat_CreateFileA] using x8

																							// close(x0=handle) -> x0=1/0
																							align 4
																						close:
																							frame save x29, x30 align 16
																								call [iat_CloseHandle] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// read(x0=handle, x1=dst, x2=len) -> x0=bytes_read >= 0 or -1
																							align 4
																						read:
																							frame save x29, x30, locals(nread: u32) align 16
																								str wzr, [sp, frame.nread]
																								add x3, sp, frame.nread
																								mov x4, 0
																								call [iat_ReadFile] using x8
																								cbz w0, .fr_err
																								ldr w0, [sp, frame.nread]
																								b .fr_ret
																							.fr_err:
																								mov x0, -1
																							.fr_ret:
																							end
																							ret

																							// write(x0=handle, x1=src, x2=len) -> x0=bytes_written >= 0 or -1
																							align 4
																						write:
																							frame save x29, x30, locals(nwr: u32) align 16
																								str wzr, [sp, frame.nwr]
																								add x3, sp, frame.nwr
																								mov x4, 0
																								call [iat_WriteFile] using x8
																								cbz w0, .fw_err
																								ldr w0, [sp, frame.nwr]
																								b .fw_ret
																							.fw_err:
																								mov x0, -1
																							.fw_ret:
																							end
																							ret

																							// write_all(x0=handle, x1=src, x2=len) -> x0=total_written or -1
																							align 4
																						write_all:
																							frame save x29, x30, x19..x22, locals(nwr: u32) align 16
																								mov x19, x0                     // handle
																								mov x20, x1                     // cur
																								mov x21, x2                     // rem
																								mov x22, x2                     // total
																							.fwa_lp:
																								cbz x21, .fwa_ok
																								str wzr, [sp, frame.nwr]
																								movi x9, 0x40000000
																								cmp x21, x9
																								csel x2, x21, x9, lo
																								mov x0, x19
																								mov x1, x20
																								add x3, sp, frame.nwr
																								mov x4, 0
																								call [iat_WriteFile] using x8
																								cbz w0, .fwa_err
																								ldr w9, [sp, frame.nwr]
																								cbz w9, .fwa_err
																								add x20, x20, x9
																								sub x21, x21, x9
																								b .fwa_lp
																							.fwa_ok:
																								mov x0, x22
																								b .fwa_ret
																							.fwa_err:
																								mov x0, -1
																							.fwa_ret:
																							end
																							ret

																							// seek(x0=handle, x1=offset_i64, w2=move_method) -> x0=new_pos or -1
																							align 4
																						seek:
																							frame save x29, x30, locals(new_pos: u64) align 16
																								mov w3, w2
																								add x2, sp, frame.new_pos
																								str xzr, [x2]
																								call [iat_SetFilePointerEx] using x8
																								cbz w0, .fsk_err
																								ldr x0, [sp, frame.new_pos]
																								b .fsk_ret
																							.fsk_err:
																								mov x0, -1
																							.fsk_ret:
																							end
																							ret

																							// flush(x0=handle) -> x0=1/0
																							align 4
																						flush:
																							frame save x29, x30 align 16
																								call [iat_FlushFileBuffers] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// file_size(x0=handle) -> x0=size_i64 or -1
																							align 4
																						file_size:
																							frame save x29, x30, locals(sz: u64) align 16
																								add x1, sp, frame.sz
																								str xzr, [x1]
																								call [iat_GetFileSizeEx] using x8
																								cbz w0, .fsz_err
																								ldr x0, [sp, frame.sz]
																								b .fsz_ret
																							.fsz_err:
																								mov x0, -1
																							.fsz_ret:
																							end
																							ret

																							// pread(x0=handle, x1=dst, x2=len, x3=offset_u64) -> x0=bytes_read >= 0 or -1
																							// Uses OVERLAPPED + manual-reset event + GetOverlappedResult (true positioned I/O on FILE_FLAG_OVERLAPPED handles).
																							align 4
																						pread:
																							frame save x29, x30, x19..x23, locals(ov: w32.Overlapped, nread: u32) align 16
																								mov x19, x0                     // handle
																								mov x20, x1                     // dst
																								mov x21, x2                     // len
																								mov x22, x3                     // offset

																								// Create manual-reset unsignaled event
																								mov x0, 0
																								mov w1, 1
																								mov w2, 0
																								mov x3, 0
																								call [iat_CreateEventA] using x8
																								cbz x0, .fpr_noev
																								mov x23, x0                     // hEvent

																								str xzr, [sp, frame.ov + w32.Overlapped.internal]
																								str xzr, [sp, frame.ov + w32.Overlapped.internal_high]
																								str w22, [sp, frame.ov + w32.Overlapped.offset]
																								lsr x9, x22, 32
																								str w9,  [sp, frame.ov + w32.Overlapped.offset_high]
																								orr x9, x23, 1                  // low bit suppresses IOCP packet queueing
																								str x9,  [sp, frame.ov + w32.Overlapped.h_event]
																								str wzr, [sp, frame.nread]

																								mov x0, x19
																								mov x1, x20
																								mov w2, w21
																								add x3, sp, frame.nread
																								add x4, sp, frame.ov
																								call [iat_ReadFile] using x8
																								cbnz w0, .fpr_done_ok

																								call [iat_GetLastError] using x8
																								cmp w0, w32.ERROR_HANDLE_EOF
																								b.eq .fpr_eof
																								cmp w0, w32.ERROR_IO_PENDING
																								b.ne .fpr_fail

																								mov x0, x19
																								add x1, sp, frame.ov
																								add x2, sp, frame.nread
																								mov w3, 1                       // bWait = TRUE
																								call [iat_GetOverlappedResult] using x8
																								cbnz w0, .fpr_done_ok
																								call [iat_GetLastError] using x8
																								cmp w0, w32.ERROR_HANDLE_EOF
																								b.eq .fpr_eof
																								b .fpr_fail

																							.fpr_eof:
																								mov x20, 0
																								b .fpr_close
																							.fpr_done_ok:
																								ldr w20, [sp, frame.nread]
																								b .fpr_close
																							.fpr_fail:
																								mov x20, -1
																							.fpr_close:
																								mov x0, x23
																								call [iat_CloseHandle] using x8
																								mov x0, x20
																								b .fpr_ret
																							.fpr_noev:
																								mov x0, -1
																							.fpr_ret:
																							end
																							ret

																							// pwrite(x0=handle, x1=src, x2=len, x3=offset_u64) -> x0=bytes_written >= 0 or -1
																							align 4
																						pwrite:
																							frame save x29, x30, x19..x23, locals(ov: w32.Overlapped, nwr: u32) align 16
																								mov x19, x0                     // handle
																								mov x20, x1                     // src
																								mov x21, x2                     // len
																								mov x22, x3                     // offset

																								mov x0, 0
																								mov w1, 1
																								mov w2, 0
																								mov x3, 0
																								call [iat_CreateEventA] using x8
																								cbz x0, .fpw_noev
																								mov x23, x0

																								str xzr, [sp, frame.ov + w32.Overlapped.internal]
																								str xzr, [sp, frame.ov + w32.Overlapped.internal_high]
																								str w22, [sp, frame.ov + w32.Overlapped.offset]
																								lsr x9, x22, 32
																								str w9,  [sp, frame.ov + w32.Overlapped.offset_high]
																								orr x9, x23, 1                  // low bit suppresses IOCP packet queueing
																								str x9,  [sp, frame.ov + w32.Overlapped.h_event]
																								str wzr, [sp, frame.nwr]

																								mov x0, x19
																								mov x1, x20
																								mov w2, w21
																								add x3, sp, frame.nwr
																								add x4, sp, frame.ov
																								call [iat_WriteFile] using x8
																								cbnz w0, .fpw_done_ok

																								call [iat_GetLastError] using x8
																								cmp w0, w32.ERROR_IO_PENDING
																								b.ne .fpw_fail

																								mov x0, x19
																								add x1, sp, frame.ov
																								add x2, sp, frame.nwr
																								mov w3, 1
																								call [iat_GetOverlappedResult] using x8
																								cbnz w0, .fpw_done_ok
																								b .fpw_fail

																							.fpw_done_ok:
																								ldr w20, [sp, frame.nwr]
																								b .fpw_close
																							.fpw_fail:
																								mov x20, -1
																							.fpw_close:
																								mov x0, x23
																								call [iat_CloseHandle] using x8
																								mov x0, x20
																								b .fpw_ret
																							.fpw_noev:
																								mov x0, -1
																							.fpw_ret:
																							end
																							ret

																							// exists(x0=path_cstr) -> x0=1/0
																							align 4
																						exists:
																							frame save x29, x30 align 16
																								call [iat_GetFileAttributesA] using x8
																								cmn w0, 1                       // compare against INVALID_FILE_ATTRIBUTES (0xFFFFFFFF)
																								cset x0, ne
																							end
																							ret

																							// is_dir(x0=path_cstr) -> x0=1/0
																							align 4
																						is_dir:
																							frame save x29, x30 align 16
																								call [iat_GetFileAttributesA] using x8
																								cmn w0, 1
																								b.eq .fid_no
																								tst w0, w32.FILE_ATTRIBUTE_DIRECTORY
																								cset x0, ne
																								b .fid_ret
																							.fid_no:
																								mov x0, 0
																							.fid_ret:
																							end
																							ret

																							// delete(x0=path_cstr) -> x0=1/0
																							align 4
																						delete:
																							frame save x29, x30 align 16
																								call [iat_DeleteFileA] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// rename(x0=old_cstr, x1=new_cstr) -> x0=1/0
																							align 4
																						rename:
																							frame save x29, x30 align 16
																								mov w2, w32.MOVEFILE_REPLACE_EXISTING | w32.MOVEFILE_WRITE_THROUGH
																								call [iat_MoveFileExA] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// mkdir(x0=path_cstr) -> x0=1/0
																							align 4
																						mkdir:
																							frame save x29, x30 align 16
																								mov x1, 0
																								call [iat_CreateDirectoryA] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// rmdir(x0=path_cstr) -> x0=1/0
																							align 4
																						rmdir:
																							frame save x29, x30 align 16
																								call [iat_RemoveDirectoryA] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// getcwd(x0=buf, x1=cap) -> x0=len > 0 or 0
																							align 4
																						getcwd:
																							mov x2, x0
																							mov w0, w1
																							mov x1, x2
																							tail [iat_GetCurrentDirectoryA] using x8

																							// chdir(x0=path_cstr) -> x0=1/0
																							align 4
																						chdir:
																							frame save x29, x30 align 16
																								call [iat_SetCurrentDirectoryA] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// get_temp_path(x0=buf, x1=cap) -> x0=len > 0 or 0
																							align 4
																						get_temp_path:
																							mov x2, x0
																							mov w0, w1
																							mov x1, x2
																							tail [iat_GetTempPathA] using x8

																							// find_first(x0=pattern_cstr, x1=Win32FindDataA*) -> x0=HANDLE or INVALID_HANDLE_VALUE (-1)
																							align 4
																						find_first:
																							tail [iat_FindFirstFileA] using x8

																							// find_next(x0=find_h, x1=Win32FindDataA*) -> x0=1/0
																							align 4
																						find_next:
																							frame save x29, x30 align 16
																								call [iat_FindNextFileA] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																							// find_close(x0=find_h) -> x0=1/0
																							align 4
																						find_close:
																							frame save x29, x30 align 16
																								call [iat_FindClose] using x8
																								cmp w0, 0
																								cset x0, ne
																							end
																							ret

																						elseif_arch x86_64

																							// open(rcx=path, edx=access, r8d=creation, r9d=flags_attr) -> rax=HANDLE or -1
																							align 16
																						open:
																							frame outargs 64 align 16
																								mov [rsp + 32], r8d             // dwCreationDisposition
																								mov [rsp + 40], r9d             // dwFlagsAndAttributes
																								mov qword [rsp + 48], 0         // hTemplateFile = NULL
																								mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
																								xor r9d, r9d                    // lpSecurityAttributes = NULL
																								call [iat_CreateFileA] // advise:contract iat_CreateFileA
																							end
																							ret

																							// close(rcx=handle) -> rax=1/0
																							align 16
																						close:
																							frame outargs 32 align 16
																								call [iat_CloseHandle] // advise:contract iat_CloseHandle
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// read(rcx=handle, rdx=dst, r8=len) -> rax=bytes_read >= 0 or -1
																							align 16
																						read:
																							frame outargs 48, locals(nread: u32) align 16
																								mov dword [rsp + frame.nread], 0
																								lea r9, [rsp + frame.nread]
																								mov qword [rsp + 32], 0
																								call [iat_ReadFile] // advise:contract iat_ReadFile
																								test eax, eax
																								jz .fr_err
																								mov eax, [rsp + frame.nread]
																								jmp .fr_ret
																							.fr_err:
																								mov rax, -1
																							.fr_ret:
																							end
																							ret

																							// write(rcx=handle, rdx=src, r8=len) -> rax=bytes_written >= 0 or -1
																							align 16
																						write:
																							frame outargs 48, locals(nwr: u32) align 16
																								mov dword [rsp + frame.nwr], 0
																								lea r9, [rsp + frame.nwr]
																								mov qword [rsp + 32], 0
																								call [iat_WriteFile] // advise:contract iat_WriteFile
																								test eax, eax
																								jz .fw_err
																								mov eax, [rsp + frame.nwr]
																								jmp .fw_ret
																							.fw_err:
																								mov rax, -1
																							.fw_ret:
																							end
																							ret

																							// write_all(rcx=handle, rdx=src, r8=len) -> rax=total_written or -1
																							align 16
																						write_all:
																							frame save rbx, r12, r13, r14, outargs 48, locals(nwr: u32) align 16
																								mov rbx, rcx
																								mov r12, rdx
																								mov r13, r8
																								mov r14, r8
																							.fwa_lp:
																								test r13, r13
																								jz .fwa_ok
																								mov dword [rsp + frame.nwr], 0
																								mov r8d, 0x40000000
																								cmp r13, r8
																								cmovb r8, r13
																								mov rcx, rbx
																								mov rdx, r12
																								lea r9, [rsp + frame.nwr]
																								mov qword [rsp + 32], 0
																								call [iat_WriteFile] // advise:contract iat_WriteFile
																								test eax, eax
																								jz .fwa_err
																								mov eax, [rsp + frame.nwr]
																								test eax, eax
																								jz .fwa_err
																								add r12, rax
																								sub r13, rax
																								jmp .fwa_lp
																							.fwa_ok:
																								mov rax, r14
																								jmp .fwa_ret
																							.fwa_err:
																								mov rax, -1
																							.fwa_ret:
																							end
																							ret

																							// seek(rcx=handle, rdx=offset_i64, r8d=move_method) -> rax=new_pos or -1
																							align 16
																						seek:
																							frame outargs 32, locals(new_pos: u64) align 16
																								mov qword [rsp + frame.new_pos], 0
																								mov r9d, r8d
																								lea r8, [rsp + frame.new_pos]
																								call [iat_SetFilePointerEx] // advise:contract iat_SetFilePointerEx
																								test eax, eax
																								jz .fsk_err
																								mov rax, [rsp + frame.new_pos]
																								jmp .fsk_ret
																							.fsk_err:
																								mov rax, -1
																							.fsk_ret:
																							end
																							ret

																							// flush(rcx=handle) -> rax=1/0
																							align 16
																						flush:
																							frame outargs 32 align 16
																								call [iat_FlushFileBuffers] // advise:contract iat_FlushFileBuffers
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// file_size(rcx=handle) -> rax=size_i64 or -1
																							align 16
																						file_size:
																							frame outargs 32, locals(sz: u64) align 16
																								mov qword [rsp + frame.sz], 0
																								lea rdx, [rsp + frame.sz]
																								call [iat_GetFileSizeEx] // advise:contract iat_GetFileSizeEx
																								test eax, eax
																								jz .fsz_err
																								mov rax, [rsp + frame.sz]
																								jmp .fsz_ret
																							.fsz_err:
																								mov rax, -1
																							.fsz_ret:
																							end
																							ret

																							// pread(rcx=handle, rdx=dst, r8=len, r9=offset_u64) -> rax=bytes_read >= 0 or -1
																							align 16
																						pread:
																							frame save rbx, rdi, rsi, r12, r13, outargs 48, locals(ov: w32.Overlapped, nread: u32) align 16
																								mov rbx, rcx                    // handle
																								mov rdi, rdx                    // dst
																								mov rsi, r8                     // len
																								mov r12, r9                     // offset

																								xor ecx, ecx
																								mov edx, 1                      // manual-reset
																								xor r8d, r8d
																								xor r9d, r9d
																								call [iat_CreateEventA] // advise:contract iat_CreateEventA
																								test rax, rax
																								jz .fpr_noev
																								mov r13, rax                    // hEvent

																								mov qword [rsp + frame.ov + w32.Overlapped.internal], 0
																								mov qword [rsp + frame.ov + w32.Overlapped.internal_high], 0
																								mov [rsp + frame.ov + w32.Overlapped.offset], r12d
																								mov rax, r12
																								shr rax, 32
																								mov [rsp + frame.ov + w32.Overlapped.offset_high], eax
																								mov rax, r13
																								or rax, 1                       // low bit suppresses IOCP packet queueing
																								mov [rsp + frame.ov + w32.Overlapped.h_event], rax
																								mov dword [rsp + frame.nread], 0

																								mov rcx, rbx
																								mov rdx, rdi
																								mov r8d, esi
																								lea r9, [rsp + frame.nread]
																								lea rax, [rsp + frame.ov]
																								mov [rsp + 32], rax
																								call [iat_ReadFile] // advise:contract iat_ReadFile
																								test eax, eax
																								jnz .fpr_done_ok

																								call [iat_GetLastError] // advise:contract iat_GetLastError
																								cmp eax, w32.ERROR_HANDLE_EOF
																								je .fpr_eof
																								cmp eax, w32.ERROR_IO_PENDING
																								jne .fpr_fail

																								mov rcx, rbx
																								lea rdx, [rsp + frame.ov]
																								lea r8, [rsp + frame.nread]
																								mov r9d, 1
																								call [iat_GetOverlappedResult] // advise:contract iat_GetOverlappedResult
																								test eax, eax
																								jnz .fpr_done_ok
																								call [iat_GetLastError] // advise:contract iat_GetLastError
																								cmp eax, w32.ERROR_HANDLE_EOF
																								je .fpr_eof
																								jmp .fpr_fail

																							.fpr_eof:
																								xor edi, edi
																								jmp .fpr_close
																							.fpr_done_ok:
																								mov edi, [rsp + frame.nread]
																								jmp .fpr_close
																							.fpr_fail:
																								mov rdi, -1
																							.fpr_close:
																								mov rcx, r13
																								call [iat_CloseHandle] // advise:contract iat_CloseHandle
																								mov rax, rdi
																								jmp .fpr_ret
																							.fpr_noev:
																								mov rax, -1
																							.fpr_ret:
																							end
																							ret

																							// pwrite(rcx=handle, rdx=src, r8=len, r9=offset_u64) -> rax=bytes_written >= 0 or -1
																							align 16
																						pwrite:
																							frame save rbx, rdi, rsi, r12, r13, outargs 48, locals(ov: w32.Overlapped, nwr: u32) align 16
																								mov rbx, rcx
																								mov rdi, rdx
																								mov rsi, r8
																								mov r12, r9

																								xor ecx, ecx
																								mov edx, 1
																								xor r8d, r8d
																								xor r9d, r9d
																								call [iat_CreateEventA] // advise:contract iat_CreateEventA
																								test rax, rax
																								jz .fpw_noev
																								mov r13, rax

																								mov qword [rsp + frame.ov + w32.Overlapped.internal], 0
																								mov qword [rsp + frame.ov + w32.Overlapped.internal_high], 0
																								mov [rsp + frame.ov + w32.Overlapped.offset], r12d
																								mov rax, r12
																								shr rax, 32
																								mov [rsp + frame.ov + w32.Overlapped.offset_high], eax
																								mov rax, r13
																								or rax, 1                       // low bit suppresses IOCP packet queueing
																								mov [rsp + frame.ov + w32.Overlapped.h_event], rax
																								mov dword [rsp + frame.nwr], 0

																								mov rcx, rbx
																								mov rdx, rdi
																								mov r8d, esi
																								lea r9, [rsp + frame.nwr]
																								lea rax, [rsp + frame.ov]
																								mov [rsp + 32], rax
																								call [iat_WriteFile] // advise:contract iat_WriteFile
																								test eax, eax
																								jnz .fpw_done_ok

																								call [iat_GetLastError] // advise:contract iat_GetLastError
																								cmp eax, w32.ERROR_IO_PENDING
																								jne .fpw_fail

																								mov rcx, rbx
																								lea rdx, [rsp + frame.ov]
																								lea r8, [rsp + frame.nwr]
																								mov r9d, 1
																								call [iat_GetOverlappedResult] // advise:contract iat_GetOverlappedResult
																								test eax, eax
																								jnz .fpw_done_ok
																								jmp .fpw_fail

																							.fpw_done_ok:
																								mov edi, [rsp + frame.nwr]
																								jmp .fpw_close
																							.fpw_fail:
																								mov rdi, -1
																							.fpw_close:
																								mov rcx, r13
																								call [iat_CloseHandle] // advise:contract iat_CloseHandle
																								mov rax, rdi
																								jmp .fpw_ret
																							.fpw_noev:
																								mov rax, -1
																							.fpw_ret:
																							end
																							ret

																							// exists(rcx=path_cstr) -> rax=1/0
																							align 16
																						exists:
																							frame outargs 32 align 16
																								call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
																								cmp eax, -1
																								setne al
																								movzx eax, al
																							end
																							ret

																							// is_dir(rcx=path_cstr) -> rax=1/0
																							align 16
																						is_dir:
																							frame outargs 32 align 16
																								call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
																								cmp eax, -1
																								je .fid_no
																								test eax, w32.FILE_ATTRIBUTE_DIRECTORY
																								setnz al
																								movzx eax, al
																								jmp .fid_ret
																							.fid_no:
																								xor eax, eax
																							.fid_ret:
																							end
																							ret

																							// delete(rcx=path_cstr) -> rax=1/0
																							align 16
																						delete:
																							frame outargs 32 align 16
																								call [iat_DeleteFileA] // advise:contract iat_DeleteFileA
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// rename(rcx=old_cstr, rdx=new_cstr) -> rax=1/0
																							align 16
																						rename:
																							frame outargs 32 align 16
																								mov r8d, w32.MOVEFILE_REPLACE_EXISTING | w32.MOVEFILE_WRITE_THROUGH
																								call [iat_MoveFileExA] // advise:contract iat_MoveFileExA
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// mkdir(rcx=path_cstr) -> rax=1/0
																							align 16
																						mkdir:
																							frame outargs 32 align 16
																								xor edx, edx
																								call [iat_CreateDirectoryA] // advise:contract iat_CreateDirectoryA
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// rmdir(rcx=path_cstr) -> rax=1/0
																							align 16
																						rmdir:
																							frame outargs 32 align 16
																								call [iat_RemoveDirectoryA] // advise:contract iat_RemoveDirectoryA
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// getcwd(rcx=buf, rdx=cap) -> rax=len > 0 or 0
																							align 16
																						getcwd:
																							frame outargs 32 align 16
																								mov r8, rcx
																								mov ecx, edx
																								mov rdx, r8
																								call [iat_GetCurrentDirectoryA] // advise:contract iat_GetCurrentDirectoryA
																							end
																							ret

																							// chdir(rcx=path_cstr) -> rax=1/0
																							align 16
																						chdir:
																							frame outargs 32 align 16
																								call [iat_SetCurrentDirectoryA] // advise:contract iat_SetCurrentDirectoryA
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// get_temp_path(rcx=buf, rdx=cap) -> rax=len > 0 or 0
																							align 16
																						get_temp_path:
																							frame outargs 32 align 16
																								mov r8, rcx
																								mov ecx, edx
																								mov rdx, r8
																								call [iat_GetTempPathA] // advise:contract iat_GetTempPathA
																							end
																							ret

																							// find_first(rcx=pattern_cstr, rdx=Win32FindDataA*) -> rax=HANDLE or -1
																							align 16
																						find_first:
																							frame outargs 32 align 16
																								call [iat_FindFirstFileA] // advise:contract iat_FindFirstFileA
																							end
																							ret

																							// find_next(rcx=find_h, rdx=Win32FindDataA*) -> rax=1/0
																							align 16
																						find_next:
																							frame outargs 32 align 16
																								call [iat_FindNextFileA] // advise:contract iat_FindNextFileA
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																							// find_close(rcx=find_h) -> rax=1/0
																							align 16
																						find_close:
																							frame outargs 32 align 16
																								call [iat_FindClose] // advise:contract iat_FindClose
																								test eax, eax
																								setnz al
																								movzx eax, al
																							end
																							ret

																						else
																							assert 0
																					end

																					end

																					// ---- Composable PE32+ Import Regions for KERNEL32.dll ----
																					dll_import wfs, "KERNEL32.dll"
																						CreateFileA
																						CloseHandle
																						ReadFile
																						WriteFile
																						SetFilePointerEx
																						FlushFileBuffers
																						GetFileSizeEx
																						CreateEventA
																						GetOverlappedResult
																						GetLastError
																						GetFileAttributesA
																						DeleteFileA
																						MoveFileExA
																						CreateDirectoryA
																						RemoveDirectoryA
																						GetCurrentDirectoryA
																						SetCurrentDirectoryA
																						GetTempPathA
																						FindFirstFileA
																						FindNextFileA
																						FindClose
																					end

																					region iat, align=8
																						emit wfs_iat
																					end

																					region idt, align=4
																						emit wfs_idt
																					end

																					region rdata, align=8
																						emit wfs_rdata
																					end
