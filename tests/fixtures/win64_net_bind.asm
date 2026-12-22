// tests/fixtures/win64_net_bind.asm — Self-contained Windows x64 PE test executable
// for std/os/net.asm exclusive fast-restart listeners, opt-in sharing, normalized
// ERR_ADDR_IN_USE (-98), and IPv4/IPv6 loopback binding.
//
// Build: ./sapphire build --target win64_x64 tests/fixtures/win64_net_bind.asm -o tests/fixtures/win64_net_bind.exe
// Run in a Windows x64 VM: win64_net_bind.exe (exit 0 and prints WIN64_NET_BIND_OK,
// or exit code 1..24 identifying the failed check).

org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/os/net_win32.asm" as wnet
import "std/os/win32_io.asm" as wio

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
emit wio.text
emit wnet.text

if_arch x86_64

align 16
fail:
	// ecx = exit code
	sub rsp, 40
	call wio.exit_process
	add rsp, 40
	ret

align 16
main_entry:
	frame save rbx, r12, r13, r14, outargs 48, locals(con: wio.WinConsole, port: u32) align 16
		call wnet.init
		test eax, eax
		jnz .fail_init

		// 1. Default IPv4 loopback listener: one owner + fast restart.
		mov ecx, 0x0100007F
		xor edx, edx
		mov r8d, 8
		call wnet.tcp_listen
		test rax, rax
		js .fail_1
		mov rbx, rax
		mov rcx, rbx
		call wnet.local_port
		cmp rax, 0
		jle .fail_2
		mov dword [rsp + frame.port], eax

		// Real competing default listener must fail with normalized -98.
		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen
		cmp rax, -98
		jne .fail_3

		// Explicit shared listener also refused while exclusive owner listens.
		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen_shared
		cmp rax, -98
		jne .fail_4

		// Drain a real connection before the listener is restarted. The
		// client closes first so its ephemeral port owns TIME_WAIT.
		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		call wnet.tcp_connect
		test rax, rax
		js .connect_error
		mov r12, rax
		mov rcx, rbx
		xor edx, edx
		call wnet.tcp_accept
		test rax, rax
		js .accept_error
		mov r13, rax
		mov rcx, r12
		call wnet.close
		mov rcx, r13
		lea rdx, [rsp + frame.con]
		mov r8d, 1
		call wnet.recv_some
		test rax, rax
		jnz .drain_error
		mov rcx, r13
		call wnet.close
		// Close exclusive listener and immediately rebind the same port.
		mov rcx, rbx
		call wnet.close
		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen
		test rax, rax
		js .fail_5
		mov rbx, rax
		mov rcx, rbx
		call wnet.close

		// 2. Explicit shared IPv4 listeners.
		mov ecx, 0x0100007F
		xor edx, edx
		mov r8d, 8
		call wnet.tcp_listen_shared
		test rax, rax
		js .fail_6
		mov r12, rax
		mov rcx, r12
		call wnet.local_port
		cmp rax, 0
		jle .fail_7
		mov dword [rsp + frame.port], eax

		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen_shared
		test rax, rax
		js .fail_8
		mov r13, rax

		// Default exclusive bind fails against the shared holders.
		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen
		cmp rax, -98
		jne .fail_9

		// Flags form: mode 0 exclusive refused; mode 1 shared succeeds.
		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		xor r9d, r9d
		call wnet.tcp_listen_ex
		cmp rax, -98
		jne .fail_10

		mov ecx, 0x0100007F
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		mov r9d, 1
		call wnet.tcp_listen_ex
		test rax, rax
		js .fail_11
		mov r14, rax

		mov rcx, r12
		call wnet.close
		mov rcx, r13
		call wnet.close
		mov rcx, r14
		call wnet.close

		// 3. Default IPv6 loopback listener: one owner + fast restart.
		lea rcx, [rel s_v6_loop]
		xor edx, edx
		mov r8d, 8
		call wnet.tcp_listen6
		test rax, rax
		js .fail_12
		mov rbx, rax
		mov rcx, rbx
		call wnet.local_port
		cmp rax, 0
		jle .fail_13
		mov dword [rsp + frame.port], eax

		lea rcx, [rel s_v6_loop]
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen6
		cmp rax, -98
		jne .fail_14

		lea rcx, [rel s_v6_loop]
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen6_shared
		cmp rax, -98
		jne .fail_15

		mov rcx, rbx
		call wnet.close
		lea rcx, [rel s_v6_loop]
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen6
		test rax, rax
		js .fail_16
		mov rbx, rax
		mov rcx, rbx
		call wnet.close

		// 4. Explicit shared IPv6 listeners + default conflict.
		lea rcx, [rel s_v6_loop]
		xor edx, edx
		mov r8d, 8
		call wnet.tcp_listen6_shared
		test rax, rax
		js .fail_17
		mov r12, rax
		mov rcx, r12
		call wnet.local_port
		cmp rax, 0
		jle .fail_18
		mov dword [rsp + frame.port], eax

		lea rcx, [rel s_v6_loop]
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen6_shared
		test rax, rax
		js .fail_19
		mov r13, rax

		lea rcx, [rel s_v6_loop]
		mov edx, dword [rsp + frame.port]
		mov r8d, 8
		call wnet.tcp_listen6
		cmp rax, -98
		jne .fail_20

		mov rcx, r12
		call wnet.close
		mov rcx, r13
		call wnet.close

		// 5. IPv6 wildcard (NULL address pointer) accepts any IPv6 address.
		xor ecx, ecx
		xor edx, edx
		mov r8d, 8
		call wnet.tcp_listen6
		test rax, rax
		js .fail_21
		mov rcx, rax
		call wnet.close

		call wnet.cleanup

		// Report pass and exit 0.
		lea rcx, [rsp + frame.con]
		call wio.con_init
		lea rcx, [rsp + frame.con]
		lea rdx, [rel s_pass]
		call wio.con_puts
		xor ecx, ecx
		call wio.exit_process

	.fail_init:
		mov ecx, 1
		call fail
	.fail_1:
		mov ecx, 2
		call fail
	.fail_2:
		mov ecx, 3
		call fail
	.fail_3:
		mov ecx, 4
		call fail
	.fail_4:
		mov ecx, 5
		call fail
	.fail_5:
		mov ecx, 6
		call fail
	.fail_6:
		mov ecx, 7
		call fail
	.fail_7:
		mov ecx, 8
		call fail
	.fail_8:
		mov ecx, 9
		call fail
	.fail_9:
		mov ecx, 10
		call fail
	.fail_10:
		mov ecx, 11
		call fail
	.fail_11:
		mov ecx, 12
		call fail
	.fail_12:
		mov ecx, 13
		call fail
	.fail_13:
		mov ecx, 14
		call fail
	.fail_14:
		mov ecx, 15
		call fail
	.fail_15:
		mov ecx, 16
		call fail
	.fail_16:
		mov ecx, 17
		call fail
	.fail_17:
		mov ecx, 18
		call fail
	.fail_18:
		mov ecx, 19
		call fail
	.fail_19:
		mov ecx, 20
		call fail
	.fail_20:
		mov ecx, 21
		call fail
	.fail_21:
		mov ecx, 22
		call fail
	.connect_error:
		mov ecx, 23
		call fail
	.accept_error:
		mov ecx, 24
		call fail
	.drain_error:
		mov ecx, 25
		call fail
	end
	ret

end

align 0x1000
text_end:

rdata_start:
iat_start:
emit wio.iat
emit wnet.iat
iat_end:

idt_start:
emit wio.idt
emit wnet.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wnet.rdata
s_v6_loop: byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1
s_pass:    cstr "WIN64_NET_BIND_OK\n"
align 0x1000
rdata_end:

data_start:
	fill 0x200, 0
