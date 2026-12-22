// std/os/win32_proc_detached.asm — Win64 x64 detached process policy and launch
// Layer 2. Import emits 0 bytes. Caller emits text/iat/idt/rdata.
// ARM64 exports explicit ERROR_NOT_SUPPORTED; no claim of independence is made.
module_version 1, 0, 0

import "../abi/win32.asm" as w32

import "proc_types.asm" as types
alias DetachedProc = types.DetachedProc
alias DetachedSpawn = types.DetachedSpawn
alias DETACHED_NOT_IN_JOB = types.DETACHED_NOT_IN_JOB
alias DETACHED_IN_RESTRICTIVE_JOB = types.DETACHED_IN_RESTRICTIVE_JOB
alias DETACHED_IN_BREAKAWAY_JOB = types.DETACHED_IN_BREAKAWAY_JOB
alias DETACHED_STDIO_INHERIT = types.DETACHED_STDIO_INHERIT
CREATE_BREAKAWAY_FROM_JOB = 0x01000000
_JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9
_JOB_LIMIT_BREAKAWAY_OK = 0x00000800
_JOB_LIMIT_SILENT_BREAKAWAY_OK = 0x00001000
_JOB_OBJECT_LIMIT_FLAGS_OFFSET = 16
_ERROR_ACCESS_DENIED = 5
_ERROR_INVALID_PARAMETER = 87
_ERROR_NOT_SUPPORTED = 50
_ERROR_INSUFFICIENT_BUFFER = 122
_EXTENDED_STARTUPINFO_PRESENT = 0x00080000
_PROC_THREAD_ATTRIBUTE_HANDLE_LIST = 0x00020002


struct _JobInfo, layout=c
	data: u8[144]
end
assert _JobInfo.SIZE == 144

struct _StartupInfoEx, layout=c
	startup: w32.StartupInfoA
	attribute_list: u64
end
assert _StartupInfoEx.SIZE == 112

contract iat_LocalAlloc
	callback
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_max 0
		stack_net 0
	end
	contract iat_LocalFree
		callback
			inputs abi.arg0
			outputs abi.ret0
			clobbers abi.volatile, flags
			stack_max 0
			stack_net 0
		end
		contract iat_IsProcessInJob
			callback
				inputs abi.arg0, abi.arg1, abi.arg2
				outputs abi.ret0
				clobbers abi.volatile, flags
				stack_max 0
				stack_net 0
			end
			contract iat_GetCurrentProcess
				callback
					inputs none
					outputs abi.ret0
					clobbers abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_QueryInformationJobObject
					callback
						inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs abi.ret0
						clobbers abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_GetLastError
						callback
							inputs none
							outputs abi.ret0
							clobbers abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_CreateProcessA
							callback
								inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
								outputs abi.ret0
								clobbers abi.volatile, flags
								stack_max 0
								stack_net 0
							end
							contract iat_CloseHandle
								callback
									inputs abi.arg0
									outputs abi.ret0
									clobbers abi.volatile, flags
									stack_max 0
									stack_net 0
								end

								contract iat_InitializeProcThreadAttributeList
									callback
										inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
										outputs abi.ret0
										clobbers abi.volatile, flags
										stack_max 0
										stack_net 0
									end
									contract iat_UpdateProcThreadAttribute
										callback
											inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
											outputs abi.ret0
											clobbers abi.volatile, flags
											stack_max 0
											stack_net 0
										end
										contract iat_DeleteProcThreadAttributeList
											callback
												inputs abi.arg0
												outputs none
												clobbers abi.volatile, flags
												stack_max 0
												stack_net 0
											end

											contract iat_ResumeThread
												callback
													inputs abi.arg0
													outputs abi.ret0
													clobbers abi.volatile, flags
													stack_max 0
													stack_net 0
												end
												contract iat_TerminateProcess
													callback
														inputs abi.arg0, abi.arg1
														outputs abi.ret0
														clobbers abi.volatile, flags
														stack_max 0
														stack_net 0
													end

													// hydro: function detached_query(out: *DetachedProc): i64
													contract detached_query
														inputs abi.arg0
														outputs abi.ret0
														clobbers abi.volatile, abi.lr, flags
														stack_max 240
														stack_net 0
													end

													// `path` is a writable command line on Windows. argv is ignored by this backend.
													// The process handle remains owned by the caller; detached_close releases it.
													// hydro: function spawn_detached(opts: *const DetachedSpawn, out: *DetachedProc): i64
													contract spawn_detached
														inputs abi.arg0, abi.arg1
														outputs abi.ret0
														clobbers abi.volatile, abi.lr, flags
														stack_max 624
														stack_net 0
													end

													// hydro: function detached_close(out: *DetachedProc): i64
													contract detached_close
														inputs abi.arg0
														outputs abi.ret0
														clobbers abi.volatile, abi.lr, flags
														stack_max 64
														stack_net 0
													end

													region text, align=16
													if_arch x86_64

														align 16
														detached_query:
															frame save rbx, r12, outargs 48, locals(info: _JobInfo, in_job: u32) align 16
																mov rbx, rcx
																test rbx, rbx
																jz .dq_bad
																mov qword [rbx + DetachedProc.handle], 0
																mov qword [rbx + DetachedProc.pid], 0
																mov qword [rbx + DetachedProc.session], 0
																mov dword [rbx + DetachedProc.status], DETACHED_NOT_IN_JOB
																mov dword [rbx + DetachedProc.exit_code], 0
																mov qword [rbx + DetachedProc.reserved0], 0
																mov qword [rbx + DetachedProc.reserved1], 0
																call [iat_GetCurrentProcess] // advise:contract iat_GetCurrentProcess
																mov rcx, rax
																xor edx, edx
																lea r8, [rsp + frame.in_job]
																call [iat_IsProcessInJob] // advise:contract iat_IsProcessInJob
																test eax, eax
																jz .dq_error
																cmp dword [rsp + frame.in_job], 0
																jz .dq_ok
																xor ecx, ecx
																mov edx, _JOB_OBJECT_EXTENDED_LIMIT_INFORMATION
																lea r8, [rsp + frame.info]
																mov r9d, _JobInfo.SIZE
																mov qword [rsp + 32], 0
																call [iat_QueryInformationJobObject] // advise:contract iat_QueryInformationJobObject
																test eax, eax
																jz .dq_error
																mov r12d, [rsp + frame.info + _JOB_OBJECT_LIMIT_FLAGS_OFFSET]
																mov [rbx + DetachedProc.reserved0], r12
																mov eax, DETACHED_IN_RESTRICTIVE_JOB
																test r12d, _JOB_LIMIT_BREAKAWAY_OK | _JOB_LIMIT_SILENT_BREAKAWAY_OK
																jz .dq_store
																mov eax, DETACHED_IN_BREAKAWAY_JOB
															.dq_store:
																mov [rbx + DetachedProc.status], eax
															.dq_ok:
																xor eax, eax
																jmp .dq_end
															.dq_error:
																call [iat_GetLastError] // advise:contract iat_GetLastError
																neg rax
																jmp .dq_end
															.dq_bad:
																mov rax, -_ERROR_INVALID_PARAMETER
															.dq_end:
															end
															ret

															align 16
														spawn_detached:
															frame save rbx, r12, r13, r14, outargs 80, locals(si: _StartupInfoEx, policy: DetachedProc, attribute_list: ptr, process_info: w32.ProcessInformation, handle_list: u64[3], attribute_size: usize, saved_error: i64, list_ready: u32, child_in_job: u32) align 16
																mov rbx, rcx
																mov r14, rdx
																test r14, r14
																jz .sd_bad
																mov ecx, 6
																mov rdx, r14
															.sd_out_zero:
																mov qword [rdx], 0
																add rdx, 8
																dec ecx
																jnz .sd_out_zero
																test rbx, rbx
																jz .sd_bad
																mov qword [rsp + frame.attribute_list], 0
																mov dword [rsp + frame.list_ready], 0
																mov dword [rsp + frame.child_in_job], 0
																lea rcx, [rsp + frame.policy]
																call detached_query
																test rax, rax
																js .sd_end
																cmp dword [rsp + frame.policy + DetachedProc.status], DETACHED_IN_RESTRICTIVE_JOB
																je .sd_denied

																mov ecx, 14
																lea rdx, [rsp + frame.si]
															.sd_zero:
																mov qword [rdx], 0
																add rdx, 8
																dec ecx
																jnz .sd_zero
																mov dword [rsp + frame.si + w32.StartupInfoA.cb], w32.StartupInfoA.SIZE
																mov r12d, w32.CREATE_NO_WINDOW | w32.CREATE_SUSPENDED
																cmp dword [rsp + frame.policy + DetachedProc.status], DETACHED_IN_BREAKAWAY_JOB
																jne .sd_handles
																mov edx, [rsp + frame.policy + DetachedProc.reserved0]
																test edx, _JOB_LIMIT_BREAKAWAY_OK
																jz .sd_handles
																or r12d, CREATE_BREAKAWAY_FROM_JOB
															.sd_handles:
																mov eax, [rbx + DetachedSpawn.flags]
																and eax, DETACHED_STDIO_INHERIT
																jz .sd_call
																lea rdx, [rsp + frame.handle_list]
																xor r13d, r13d
																mov rax, [rbx + DetachedSpawn.stdin_h]
																test rax, rax
																jz .sd_hout
																mov [rdx + r13 * 8], rax
																inc r13
															.sd_hout:
																mov rax, [rbx + DetachedSpawn.stdout_h]
																test rax, rax
																jz .sd_herr
																mov [rdx + r13 * 8], rax
																inc r13
															.sd_herr:
																mov rax, [rbx + DetachedSpawn.stderr_h]
																test rax, rax
																jz .sd_hdone
																mov [rdx + r13 * 8], rax
																inc r13
															.sd_hdone:
																test r13, r13
																jz .sd_bad
																mov dword [rsp + frame.si + w32.StartupInfoA.dw_flags], w32.STARTF_USESTDHANDLES
																mov rax, [rbx + DetachedSpawn.stdin_h]
																mov [rsp + frame.si + w32.StartupInfoA.h_std_input], rax
																mov rax, [rbx + DetachedSpawn.stdout_h]
																mov [rsp + frame.si + w32.StartupInfoA.h_std_output], rax
																mov rax, [rbx + DetachedSpawn.stderr_h]
																mov [rsp + frame.si + w32.StartupInfoA.h_std_error], rax

																// Required two-call pattern. The probe records the exact size and must
																// fail with ERROR_INSUFFICIENT_BUFFER before storage is used.
																mov qword [rsp + frame.attribute_size], 0
																xor ecx, ecx
																mov edx, 1
																xor r8d, r8d
																lea r9, [rsp + frame.attribute_size]
																call [iat_InitializeProcThreadAttributeList] // advise:contract iat_InitializeProcThreadAttributeList
																test eax, eax
																jnz .sd_bad
																call [iat_GetLastError] // advise:contract iat_GetLastError
																cmp eax, _ERROR_INSUFFICIENT_BUFFER
																jne .sd_error_value
																mov rax, [rsp + frame.attribute_size]
																test rax, rax
																jz .sd_bad
																mov rdx, rax
																xor ecx, ecx
																call [iat_LocalAlloc] // advise:contract iat_LocalAlloc
																test rax, rax
																jz .sd_attr_error
																mov [rsp + frame.attribute_list], rax
																mov rcx, [rsp + frame.attribute_list]
																mov edx, 1
																xor r8d, r8d
																lea r9, [rsp + frame.attribute_size]
																call [iat_InitializeProcThreadAttributeList] // advise:contract iat_InitializeProcThreadAttributeList
																test eax, eax
																jz .sd_attr_error
																mov dword [rsp + frame.list_ready], 1
																mov rcx, [rsp + frame.attribute_list]
																xor edx, edx
																mov r8d, _PROC_THREAD_ATTRIBUTE_HANDLE_LIST
																lea r9, [rsp + frame.handle_list]
																mov rax, r13
																shl rax, 3
																mov [rsp + 32], rax
																mov qword [rsp + 40], 0
																mov qword [rsp + 48], 0
																call [iat_UpdateProcThreadAttribute] // advise:contract iat_UpdateProcThreadAttribute
																test eax, eax
																jz .sd_attr_error
																mov rax, [rsp + frame.attribute_list]
																mov [rsp + frame.si + _StartupInfoEx.attribute_list], rax
																mov dword [rsp + frame.si + w32.StartupInfoA.cb], _StartupInfoEx.SIZE
																or r12d, _EXTENDED_STARTUPINFO_PRESENT

															.sd_call:
																xor ecx, ecx
																mov rdx, [rbx + DetachedSpawn.path]
																xor r8d, r8d
																xor r9d, r9d
																mov rax, [rbx + DetachedSpawn.flags]
																and rax, DETACHED_STDIO_INHERIT
																setnz al
																movzx eax, al
																mov qword [rsp + 32], rax
																mov dword [rsp + 40], r12d
																mov rax, [rbx + DetachedSpawn.env]
																mov [rsp + 48], rax
																mov rax, [rbx + DetachedSpawn.cwd]
																mov [rsp + 56], rax
																lea rax, [rsp + frame.si]
																mov [rsp + 64], rax
																lea rax, [rsp + frame.process_info]
																mov [rsp + 72], rax
																call [iat_CreateProcessA] // advise:contract iat_CreateProcessA
																test eax, eax
																jz .sd_create_error

																// CREATE_SUSPENDED makes the no-job assertion before any child code runs.
																mov rcx, [rsp + frame.process_info + w32.ProcessInformation.h_process]
																xor edx, edx
																lea r8, [rsp + frame.child_in_job]
																call [iat_IsProcessInJob] // advise:contract iat_IsProcessInJob
																test eax, eax
																jz .sd_child_error
																cmp dword [rsp + frame.child_in_job], 0
																jne .sd_child_job
																mov rcx, [rsp + frame.process_info + w32.ProcessInformation.h_thread]
																call [iat_ResumeThread] // advise:contract iat_ResumeThread
																cmp eax, -1
																je .sd_child_error

																mov r12, [rsp + frame.process_info + w32.ProcessInformation.h_process]
																mov r13d, [rsp + frame.process_info + w32.ProcessInformation.dw_process_id]
																mov rcx, [rsp + frame.process_info + w32.ProcessInformation.h_thread]
																call [iat_CloseHandle] // advise:contract iat_CloseHandle
																cmp dword [rsp + frame.list_ready], 0
																jz .sd_commit
																mov rcx, [rsp + frame.attribute_list]
																call [iat_DeleteProcThreadAttributeList] // advise:contract iat_DeleteProcThreadAttributeList
																mov rcx, [rsp + frame.attribute_list]
																call [iat_LocalFree] // advise:contract iat_LocalFree
															.sd_commit:
																mov [r14 + DetachedProc.handle], r12
																mov [r14 + DetachedProc.pid], r13
																mov qword [r14 + DetachedProc.session], 0
																mov eax, [rsp + frame.policy + DetachedProc.status]
																mov [r14 + DetachedProc.status], eax
																mov dword [r14 + DetachedProc.exit_code], 0
																mov qword [r14 + DetachedProc.reserved0], 0
																mov qword [r14 + DetachedProc.reserved1], 0
																mov eax, r13d
																jmp .sd_end

															.sd_create_error:
																call [iat_GetLastError] // advise:contract iat_GetLastError
																mov [rsp + frame.saved_error], rax
																jmp .sd_cleanup
															.sd_child_error:
																call [iat_GetLastError] // advise:contract iat_GetLastError
																mov [rsp + frame.saved_error], rax
																jmp .sd_terminate
															.sd_child_job:
																mov qword [rsp + frame.saved_error], _ERROR_ACCESS_DENIED
															.sd_terminate:
																mov rcx, [rsp + frame.process_info + w32.ProcessInformation.h_process]
																mov edx, 0x5a
																call [iat_TerminateProcess] // advise:contract iat_TerminateProcess
																mov rcx, [rsp + frame.process_info + w32.ProcessInformation.h_thread]
																call [iat_CloseHandle] // advise:contract iat_CloseHandle
																mov rcx, [rsp + frame.process_info + w32.ProcessInformation.h_process]
																call [iat_CloseHandle] // advise:contract iat_CloseHandle
															.sd_cleanup:
																cmp dword [rsp + frame.list_ready], 0
																jz .sd_free
																mov rcx, [rsp + frame.attribute_list]
																call [iat_DeleteProcThreadAttributeList] // advise:contract iat_DeleteProcThreadAttributeList
															.sd_free:
																mov rcx, [rsp + frame.attribute_list]
																test rcx, rcx
																jz .sd_saved_error
																call [iat_LocalFree] // advise:contract iat_LocalFree
															.sd_saved_error:
																mov rax, [rsp + frame.saved_error]
																neg rax
																jmp .sd_end
															.sd_attr_error:
																call [iat_GetLastError] // advise:contract iat_GetLastError
																mov [rsp + frame.saved_error], rax
																jmp .sd_cleanup
															.sd_error_value:
																mov [rsp + frame.saved_error], rax
																jmp .sd_cleanup
															.sd_denied:
																mov rax, -_ERROR_ACCESS_DENIED
																jmp .sd_end
															.sd_bad:
																mov rax, -_ERROR_INVALID_PARAMETER
															.sd_end:
															end
															ret

															align 16
														detached_close:
															frame save rbx, outargs 32 align 16
																mov rbx, rcx
																test rbx, rbx
																jz .dc_bad
																mov rdx, [rbx + DetachedProc.handle]
																test rdx, rdx
																jz .dc_zero
																mov rcx, rdx
																call [iat_CloseHandle] // advise:contract iat_CloseHandle
																test eax, eax
																jz .dc_error
																mov qword [rbx + DetachedProc.handle], 0
																xor eax, eax
																jmp .dc_end
															.dc_zero:
																xor eax, eax
																jmp .dc_end
															.dc_error:
																call [iat_GetLastError] // advise:contract iat_GetLastError
																neg rax
																jmp .dc_end
															.dc_bad:
																mov rax, -_ERROR_INVALID_PARAMETER
															.dc_end:
															end
															ret

														elseif_arch aarch64

														detached_query:
															mov x0, -_ERROR_NOT_SUPPORTED
															ret
														spawn_detached:
															mov x0, -_ERROR_NOT_SUPPORTED
															ret
														detached_close:
															mov x0, 0
															ret
														else
															assert 0
													end
													end

													dll_import wproc_detached, "KERNEL32.dll"
														LocalAlloc
														LocalFree
														CreateProcessA
														CloseHandle
														GetCurrentProcess
														IsProcessInJob
														QueryInformationJobObject
														GetLastError
														InitializeProcThreadAttributeList
														UpdateProcThreadAttribute
														DeleteProcThreadAttributeList
														ResumeThread
														TerminateProcess
													end

													region iat, align=8
														emit wproc_detached_iat
													end
													region idt, align=4
														emit wproc_detached_idt
													end
													region rdata, align=8
														emit wproc_detached_rdata
													end
