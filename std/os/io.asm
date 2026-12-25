// std/os/io.asm — Layer 2: Unified Cross-OS Zero-Byte Core I/O Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> std/os/linux.asm (zero-byte alias)
//   - macOS  (`darwin_a64`)             -> std/os/darwin.asm (zero-byte alias)
//   - Win64  (`win64_x64`, `win64_a64`) -> KERNEL32.dll GetStdHandle / ReadFile / WriteFile
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS Constants & Routines (all 5 targets):
//   STDIN_FD = 0, STDOUT_FD = 1, STDERR_FD = 2
//   read(fd, buf, len)      -> isize (bytes read >= 0, 0 on EOF, or negative on error)
//   write(fd, buf, len)     -> isize (bytes written >= 0, or negative on error)
//   write_all(fd, buf, len) -> i64   (total bytes written == len, or negative on error)
//   isatty(fd)              -> i64   (1 if fd is an interactive terminal/console, 0 otherwise)

module_version 1, 0, 0

STDIN_FD  = 0
STDOUT_FD = 1
STDERR_FD = 2

if_abi linux
	import "linux.asm" as impl

	alias read      = impl.read
	alias write     = impl.write
	alias write_all = impl.write_all
	alias isatty    = impl.isatty

	region text, align=16
		emit impl.text
	end
elseif_abi darwin
	import "darwin.asm" as impl

	alias read      = impl.read
	alias write     = impl.write
	alias write_all = impl.write_all
	alias isatty    = impl.isatty

	region text, align=16
		emit impl.text
	end
elseif_abi win64
	import "../abi/win32.asm" as w32

	contract iat_GetStdHandle
		callback
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract iat_GetLastError
			callback
			inputs none
			outputs abi.ret0
			clobbers abi.volatile, flags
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

				contract iat_GetConsoleMode
					callback
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract _resolve_handle
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 48
						stack_net 0
					end

					// hydro: function read(fd: i64, buf: *u8, len: usize): isize
					contract read
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 144
						stack_net 0
					end

					// hydro: function write(fd: i64, buf: *const u8, len: usize): isize
					contract write
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 144
						stack_net 0
					end

					// hydro: function write_all(fd: i64, buf: *const u8, len: usize): i64
					contract write_all
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 160
						stack_net 0
					end

					// hydro: function isatty(fd: i64): i64
					contract isatty
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 112
						stack_net 0
					end

					region text, align=16

					if_arch aarch64
						// _resolve_handle(x0=fd_or_handle) -> x0=valid HANDLE or -1
						align 4
						_resolve_handle:
							frame save x29, x30, align 16
								cmp x0, STDIN_FD
								b.ne .rh_chk1
								mov x0, w32.STD_INPUT_HANDLE
								call [iat_GetStdHandle] using x8
								b .rh_chk
							.rh_chk1:
								cmp x0, STDOUT_FD
								b.ne .rh_chk2
								mov x0, w32.STD_OUTPUT_HANDLE
								call [iat_GetStdHandle] using x8
								b .rh_chk
							.rh_chk2:
								cmp x0, STDERR_FD
								b.ne .rh_chk
								mov x0, w32.STD_ERROR_HANDLE
								call [iat_GetStdHandle] using x8
							.rh_chk:
								cbz x0, .rh_bad
								cmp x0, -1
								b.ne .rh_ok
							.rh_bad:
								mov x0, -1
							.rh_ok:
							end
							ret

							// read(x0=fd, x1=buf, x2=len) -> x0=bytes_read (>=0) or -1
							align 4
						read:
							frame save x29, x30, x19, x20, locals(nread: u32), align 16
								mov x19, x1
								mov x20, x2
								bl _resolve_handle
								cmp x0, -1
								b.eq .rd_err
								cbz x20, .rd_zero
								movi x9, 0x40000000
								cmp x20, x9
								csel x2, x20, x9, lo
								str wzr, [sp, frame.nread]
								mov x1, x19
								add x3, sp, frame.nread
								mov x4, 0
								call [iat_ReadFile] using x8
								cbnz w0, .rd_ok
								call [iat_GetLastError] using x8
								cmp w0, w32.ERROR_BROKEN_PIPE
								b.ne .rd_err
								b .rd_zero
							.rd_ok:
								ldr w0, [sp, frame.nread]
								b .rd_ret
							.rd_zero:
								mov x0, 0
								b .rd_ret
							.rd_err:
								mov x0, -1
							.rd_ret:
							end
							ret

							// write(x0=fd, x1=buf, x2=len) -> x0=bytes_written (>=0) or -1
							align 4
						write:
							frame save x29, x30, x19, x20, locals(written: u32), align 16
								mov x19, x1
								mov x20, x2
								bl _resolve_handle
								cmp x0, -1
								b.eq .wr_err
								cbz x20, .wr_zero
								movi x9, 0x40000000
								cmp x20, x9
								csel x2, x20, x9, lo
								str wzr, [sp, frame.written]
								mov x1, x19
								add x3, sp, frame.written
								mov x4, 0
								call [iat_WriteFile] using x8
								cbz w0, .wr_err
								ldr w0, [sp, frame.written]
								b .wr_ret
							.wr_zero:
								mov x0, 0
								b .wr_ret
							.wr_err:
								mov x0, -1
							.wr_ret:
							end
							ret

							// write_all(x0=fd, x1=buf, x2=len) -> x0=total_written or -1
							align 4
						write_all:
							frame save x29, x30, x19..x22, locals(written: u32), align 16
								mov x19, x1
								mov x20, x2
								mov x21, x2
								bl _resolve_handle
								cmp x0, -1
								b.eq .wa_err
								mov x22, x0
							.wa_lp:
								cbz x20, .wa_ok
								movi x9, 0x40000000
								cmp x20, x9
								csel x2, x20, x9, lo
								str wzr, [sp, frame.written]
								mov x0, x22
								mov x1, x19
								add x3, sp, frame.written
								mov x4, 0
								call [iat_WriteFile] using x8
								cbz w0, .wa_err
								ldr w9, [sp, frame.written]
								cbz w9, .wa_err
								add x19, x19, x9
								sub x20, x20, x9
								b .wa_lp
							.wa_ok:
								mov x0, x21
								b .wa_ret
							.wa_err:
								mov x0, -1
							.wa_ret:
							end
							ret

							// isatty(x0=fd) -> x0=1 if console/tty, 0 otherwise
							align 4
						isatty:
							frame save x29, x30, locals(mode: u32), align 16
								bl _resolve_handle
								cmp x0, -1
								b.eq .it_no
								add x1, sp, frame.mode
								call [iat_GetConsoleMode] using x8
								cmp w0, 0
								cset x0, ne
								b .it_ret
							.it_no:
								mov x0, 0
							.it_ret:
							end
							ret
						elseif_arch x86_64
							// _resolve_handle(rcx=fd_or_handle) -> rax=valid HANDLE or -1
							align 16
						_resolve_handle:
							frame outargs 32, align 16
								cmp rcx, STDIN_FD
								jne .rh_chk1
								mov ecx, w32.STD_INPUT_HANDLE
								call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
								jmp .rh_chk
							.rh_chk1:
								cmp rcx, STDOUT_FD
								jne .rh_chk2
								mov ecx, w32.STD_OUTPUT_HANDLE
								call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
								jmp .rh_chk
							.rh_chk2:
								cmp rcx, STDERR_FD
								jne .rh_raw
								mov ecx, w32.STD_ERROR_HANDLE
								call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
								jmp .rh_chk
							.rh_raw:
								mov rax, rcx
							.rh_chk:
								test rax, rax
								jz .rh_bad
								cmp rax, -1
								jne .rh_ok
							.rh_bad:
								mov rax, -1
							.rh_ok:
							end
							ret

							// read(rcx=fd, rdx=buf, r8=len) -> rax=bytes_read (>=0) or -1
							align 16
						read:
							frame save rbx, r12, outargs 48, locals(nread: u32), align 16
								mov rbx, rdx
								mov r12, r8
								call _resolve_handle
								cmp rax, -1
								je .rd_err
								test r12, r12
								jz .rd_zero
								mov r8d, 0x40000000
								cmp r12, r8
								cmovb r8, r12
								mov dword [rsp + frame.nread], 0
								mov rcx, rax
								mov rdx, rbx
								lea r9, [rsp + frame.nread]
								mov qword [rsp + 32], 0
								call [iat_ReadFile] // advise:contract iat_ReadFile
								test eax, eax
								jnz .rd_ok
								call [iat_GetLastError] // advise:contract iat_GetLastError
								cmp eax, w32.ERROR_BROKEN_PIPE
								jne .rd_err
								jmp .rd_zero
							.rd_ok:
								mov eax, [rsp + frame.nread]
								jmp .rd_ret
							.rd_zero:
								xor eax, eax
								jmp .rd_ret
							.rd_err:
								mov rax, -1
							.rd_ret:
							end
							ret

							// write(rcx=fd, rdx=buf, r8=len) -> rax=bytes_written (>=0) or -1
							align 16
						write:
							frame save rbx, r12, outargs 48, locals(written: u32), align 16
								mov rbx, rdx
								mov r12, r8
								call _resolve_handle
								cmp rax, -1
								je .wr_err
								test r12, r12
								jz .wr_zero
								mov r8d, 0x40000000
								cmp r12, r8
								cmovb r8, r12
								mov dword [rsp + frame.written], 0
								mov rcx, rax
								mov rdx, rbx
								lea r9, [rsp + frame.written]
								mov qword [rsp + 32], 0
								call [iat_WriteFile] // advise:contract iat_WriteFile
								test eax, eax
								jz .wr_err
								mov eax, [rsp + frame.written]
								jmp .wr_ret
							.wr_zero:
								xor eax, eax
								jmp .wr_ret
							.wr_err:
								mov rax, -1
							.wr_ret:
							end
							ret

							// write_all(rcx=fd, rdx=buf, r8=len) -> rax=total_written or -1
							align 16
						write_all:
							frame save rbx, r12, r13, r14, outargs 48, locals(written: u32), align 16
								mov rbx, rdx
								mov r12, r8
								mov r13, r8
								call _resolve_handle
								cmp rax, -1
								je .wa_err
								mov r14, rax
							.wa_lp:
								test r12, r12
								jz .wa_ok
								mov r8d, 0x40000000
								cmp r12, r8
								cmovb r8, r12
								mov dword [rsp + frame.written], 0
								mov rcx, r14
								mov rdx, rbx
								lea r9, [rsp + frame.written]
								mov qword [rsp + 32], 0
								call [iat_WriteFile] // advise:contract iat_WriteFile
								test eax, eax
								jz .wa_err
								mov eax, [rsp + frame.written]
								test eax, eax
								jz .wa_err
								add rbx, rax
								sub r12, rax
								jmp .wa_lp
							.wa_ok:
								mov rax, r13
								jmp .wa_ret
							.wa_err:
								mov rax, -1
							.wa_ret:
							end
							ret

							// isatty(rcx=fd) -> rax=1 if console/tty, 0 otherwise
							align 16
						isatty:
							frame outargs 32, locals(mode: u32), align 16
								call _resolve_handle
								cmp rax, -1
								je .it_no
								mov rcx, rax
								lea rdx, [rsp + frame.mode]
								call [iat_GetConsoleMode] // advise:contract iat_GetConsoleMode
								test eax, eax
								setne al
								movzx eax, al
								jmp .it_ret
							.it_no:
								xor eax, eax
							.it_ret:
							end
							ret
						else
							assert 0
					end

					end

					dll_import wio_k32, "KERNEL32.dll"
						GetStdHandle
						GetLastError
						ReadFile
						WriteFile
						GetConsoleMode
					end

					region iat, align=8
						emit wio_k32_iat
					end

					region idt, align=4
						emit wio_k32_idt
					end

					region rdata, align=8
						emit wio_k32_rdata
					end
				end
