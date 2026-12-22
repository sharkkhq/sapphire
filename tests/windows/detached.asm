// Native Win64 x64 fixture for issue #291.
// Pass: normal detached query/spawn, then assign the fixture to a restrictive
// job and verify detached_query reports RESTRICTIVE and spawn returns -5.
org 0
import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe
import "std/os/proc.asm" as proc

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
emit proc.text
contract iat_CreateJobObjectA
	callback
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_max 0
		stack_net 0
	end
contract iat_AssignProcessToJobObject
	callback
		inputs abi.arg0, abi.arg1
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
contract iat_CloseHandle
	callback
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_max 0
		stack_net 0
	end

contract iat_WaitForSingleObject
	callback
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_max 0
		stack_net 0
	end

contract iat_GetStdHandle
	callback
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_max 0
		stack_net 0
	end

align 16
main_entry:
	frame save rbx, r12, outargs 32, locals(result: proc.DetachedProc) align 16
		lea rcx, [rsp + frame.result]
		call proc.detached_query
		test rax, rax
		jnz fail_query
		cmp dword [rsp + frame.result + proc.DetachedProc.status], proc.DETACHED_IN_RESTRICTIVE_JOB
		je already_restricted

		lea rax, [rel command_line]
		mov [rel spawn_opts + proc.DetachedSpawn.path], rax
		lea rcx, [rel spawn_opts]
		lea rdx, [rsp + frame.result]
		call proc.spawn_detached
		mov r12, rax
		test r12, r12
		jle fail_spawn
		mov rcx, [rsp + frame.result + proc.DetachedProc.handle]
		mov edx, 5000
		call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
		cmp eax, 0
		jne fail_wait
		lea rcx, [rsp + frame.result]
		call proc.detached_close
		test rax, rax
		jnz fail_close

		mov ecx, -10
		call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
		mov [rel spawn_opts + proc.DetachedSpawn.stdin_h], rax
		mov ecx, -11
		call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
		mov [rel spawn_opts + proc.DetachedSpawn.stdout_h], rax
		mov ecx, -12
		call [iat_GetStdHandle] // advise:contract iat_GetStdHandle
		mov [rel spawn_opts + proc.DetachedSpawn.stderr_h], rax
		mov dword [rel spawn_opts + proc.DetachedSpawn.flags], proc.DETACHED_STDIO_INHERIT
		lea rcx, [rel spawn_opts]
		lea rdx, [rsp + frame.result]
		call proc.spawn_detached
		test rax, rax
		jle fail_inherit
		mov rcx, [rsp + frame.result + proc.DetachedProc.handle]
		mov edx, 5000
		call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
		cmp eax, 0
		jne fail_wait
		lea rcx, [rsp + frame.result]
		call proc.detached_close
		test rax, rax
		jnz fail_close
		mov dword [rel spawn_opts + proc.DetachedSpawn.flags], 0

		xor ecx, ecx
		xor edx, edx
		call [iat_CreateJobObjectA] // advise:contract iat_CreateJobObjectA
		mov rbx, rax
		test rbx, rbx
		jz fail_job
		call [iat_GetCurrentProcess] // advise:contract iat_GetCurrentProcess
		mov rdx, rax
		mov rcx, rbx
		call [iat_AssignProcessToJobObject] // advise:contract iat_AssignProcessToJobObject
		test eax, eax
		jz fail_assign
		jmp test_denied

	already_restricted:
		xor ebx, ebx
	test_denied:
		lea rcx, [rsp + frame.result]
		call proc.detached_query
		test rax, rax
		jnz fail_query2
		cmp dword [rsp + frame.result + proc.DetachedProc.status], proc.DETACHED_IN_RESTRICTIVE_JOB
		jne fail_status
		lea rax, [rel command_line]
		mov [rel spawn_opts + proc.DetachedSpawn.path], rax
		lea rcx, [rel spawn_opts]
		lea rdx, [rsp + frame.result]
		call proc.spawn_detached
		cmp rax, -5
		jne fail_denial
		test rbx, rbx
		jz done
		mov rcx, rbx
		call [iat_CloseHandle] // advise:contract iat_CloseHandle
	done:
		xor ecx, ecx
		call proc.exit
	fail_query:
		mov ecx, 10
		call proc.exit
	fail_spawn:
		mov ecx, 11
		call proc.exit
	fail_job:
		mov ecx, 12
		call proc.exit
	fail_assign:
		mov ecx, 13
		call proc.exit
	fail_query2:
		mov ecx, 14
		call proc.exit
	fail_status:
		mov ecx, 15
		call proc.exit
	fail_denial:
		mov ecx, 16
		call proc.exit
	fail_wait:
		mov ecx, 17
		call proc.exit
	fail_close:
		mov ecx, 18
		call proc.exit
	fail_inherit:
		mov ecx, 19
		call proc.exit
	end

align 0x1000
text_end:

dll_import test_k32, "KERNEL32.dll"
	CreateJobObjectA
	AssignProcessToJobObject
	GetCurrentProcess
	CloseHandle
	WaitForSingleObject
	GetStdHandle
end

align 0x1000
rdata_start:
iat_start:
emit proc.iat
dw_test_iat:
	emit test_k32_iat
iat_end:

idt_start:
emit proc.idt
	emit test_k32_idt
fill 20, 0
idt_end:

emit proc.rdata
emit test_k32_rdata
rdata_end:

align 0x1000
data_start:
spawn_opts:
	qword 0
	qword 0
	qword 0
	qword 0
	qword 0
	qword 0
	qword 0
	dword 0
	dword 0
command_line: cstr "cmd.exe /d /c echo child>>detached-child.txt"

align 4096
data_end:
