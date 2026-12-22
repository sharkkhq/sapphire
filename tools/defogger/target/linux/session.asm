// Linux live CLI attachment. Caller supplies sparse LINUX_TID_LIMIT storage.
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/os/linux_fs.asm" as lfs
import "defogger/api/types.asm" as kapi
import "defogger/core/pe.asm" as pe
import "defogger/core/compat32.asm" as c32
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/kfd/signal.asm" as kfdsig

contract _stop
	inputs rdi, rsi
	outputs rax
	clobbers rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 600
	stack_net 0
end
contract attach
	inputs rdi, rsi
	outputs rax
	clobbers rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 5200
	stack_net 0
end

region text
// Seize without event options until the entire group is quiescent.
// Otherwise a racing clone can be auto-seized before its /proc entry
// is visited, indistinguishable from a conflicting tracer on EPERM.
_stop:
	frame save rbx, r12, r13, locals(scratch: u8[240]), align 16
		mov rbx, rdi
		mov r12d, esi
		mov edi, pt.PTRACE_SEIZE
		xor edx, edx
		xor ecx, ecx
		call psys.ptrace
		test rax, rax
		js .done
		mov edi, pt.PTRACE_INTERRUPT
		mov esi, r12d
		xor edx, edx
		xor ecx, ecx
		call psys.ptrace
		test rax, rax
		js .release
	.wait:
		mov edi, r12d
		mov rsi, rsp
		mov edx, pt.__WALL
		xor ecx, ecx
		call psys.wait4
		cmp rax, -sys.EINTR
		jne .wait_done
		cmp dword [kfdsig.g_cpu_signal], 0
		jne .release
		jmp .wait
	.wait_done:
		test rax, rax
		js .release
		mov rax, -sys.ESRCH
		cmp byte [rsp], 0x7f
		jne .done
		// From this point rollback owns this stopped TID, even if register
		// access or membership validation fails.
		mov rdi, rbx
		mov esi, r12d
		call ptc.threads_add
		test rax, rax
		jz .full
		mov r13, rax
		xor ecx, ecx
		cmp word [rsp + 2], pt.PTRACE_EVENT_STOP
		je .signal
		movzx ecx, byte [rsp + 1]
		cmp ecx, 64
		jae .signal
		mov rdx, qword [rbx + kapi.TargetCtx.sig_policy]
		cmp byte [rdx + rcx], kapi.SIG_POLICY_NOPASS
		jne .signal
		xor ecx, ecx
	.signal:
		mov dword [r13 + kapi.ThreadEntry.pending_sig], ecx
		cmp r12d, dword [rbx + kapi.TargetCtx.tgid]
		jne .check
		mov dword [rbx + kapi.TargetCtx.pending_sig], ecx
	.check:
		// Validate group membership after stopping: a directory entry may
		// have disappeared and its TID been reused. Signal zero only checks.
		mov edi, dword [rbx + kapi.TargetCtx.tgid]
		mov esi, r12d
		xor edx, edx
		call psys.tgkill
		test rax, rax
		js .done
		mov edi, r12d
		lea rsi, [rsp + 16]
		call ptc.get_regs
		test rax, rax
		js .done
		mov rdx, qword [rsp + 16 + pt.UserRegsX64.rip]
		mov qword [r13 + kapi.ThreadEntry.last_rip], rdx
		cmp r12d, dword [rbx + kapi.TargetCtx.tgid]
		jne .ok
		mov qword [rbx + kapi.TargetCtx.last_rip], rdx
		lea rdi, [rsp + 16]
		call c32.is_compat_regs
		mov dword [rbx + kapi.TargetCtx.compat32], eax
	.ok:
		xor eax, eax
		jmp .done
	.full:
		mov rax, -sys.ENOSPC
	.release:
		mov r13, rax
		mov edi, pt.PTRACE_DETACH
		mov esi, r12d
		xor edx, edx
		xor ecx, ecx
		call psys.ptrace
		test rax, rax
		jns .released
		// A failed interrupt/wait can leave a seized task behind. Keep
		// its TID in the rollback set unless the kernel confirms exit.
		mov edi, dword [rbx + kapi.TargetCtx.tgid]
		mov esi, r12d
		xor edx, edx
		call psys.tgkill
		cmp rax, -sys.ESRCH
		je .released
		mov rdi, rbx
		mov esi, r12d
		call ptc.threads_add
	.released:
		mov rax, r13
	.done:
	end
	ret

_task: byte "task", 0

attach:
	frame save rbx, r12, r13, r14, locals(entries: u8[4096], path: u8[176], prior: u32, tid: u32), align 16
		mov rbx, rdi
		mov rax, -sys.ESRCH
		cmp rsi, 1
		jb .done
		cmp rsi, kapi.LINUX_TID_LIMIT
		jae .done
		mov dword [rbx + kapi.TargetCtx.attached], 1
		mov dword [rbx + kapi.TargetCtx.pid], esi
		mov dword [rbx + kapi.TargetCtx.tgid], esi
		mov dword [rbx + kapi.TargetCtx.thread_slots], 0
		mov dword [rbx + kapi.TargetCtx.thread_cnt], 0
		call _stop
		test rax, rax
		js .rollback
		mov edi, dword [rbx + kapi.TargetCtx.tgid]
		lea rsi, [_task]
		lea rdx, [rsp + frame.path]
		call pe._build_proc_path
	.scan:
		mov eax, dword [rbx + kapi.TargetCtx.thread_cnt]
		mov dword [rsp + frame.prior], eax
		mov rdi, sys.AT_FDCWD
		lea rsi, [rsp + frame.path]
		mov edx, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
		xor ecx, ecx
		call linux.openat
		test rax, rax
		js .rollback
		mov r12, rax
	.read:
		mov rdi, r12
		lea rsi, [rsp + frame.entries]
		mov edx, 4096
		call lfs.getdents64
		cmp rax, -sys.EINTR
		jne .read_done
		cmp dword [kfdsig.g_cpu_signal], 0
		jne .close_error
		jmp .read
	.read_done:
		test rax, rax
		js .close_error
		jz .eof
		lea r13, [rsp + frame.entries]
		lea r14, [r13 + rax]
	.next:
		cmp r13, r14
		jae .read
		lea rdi, [r13 + 19]
		movzx eax, word [r13 + 16]
		add r13, rax
		xor esi, esi
	.digit:
		movzx eax, byte [rdi]
		test eax, eax
		jz .tid
		sub eax, '0'
		cmp eax, 9
		ja .next
		imul esi, esi, 10
		add esi, eax
		inc rdi
		jmp .digit
	.tid:
		mov rdi, rbx
		mov [rsp + frame.tid], esi
		call ptc.threads_find
		test rax, rax
		jnz .next
		mov rdi, rbx
		mov esi, [rsp + frame.tid]
		call _stop
		test rax, rax
		js .close_error
		jmp .next
	.eof:
		mov rdi, r12
		call linux.close
		// Reopen from the beginning until a complete pass adds no TIDs.
		mov eax, dword [rbx + kapi.TargetCtx.thread_cnt]
		cmp eax, dword [rsp + frame.prior]
		jne .scan
		mov r12, qword [rbx + kapi.TargetCtx.threads]
		mov r13d, eax
	.options:
		mov edi, pt.PTRACE_SETOPTIONS
		mov esi, dword [r12 + kapi.ThreadEntry.tid]
		xor edx, edx
		mov ecx, pt.PTRACE_O_TRACEEXEC | pt.PTRACE_O_TRACECLONE | pt.PTRACE_O_TRACEFORK | pt.PTRACE_O_TRACEVFORK | pt.PTRACE_O_TRACESYSGOOD
		call psys.ptrace
		test rax, rax
		js .rollback
		add r12, kapi.ThreadEntry.SIZE
		dec r13d
		jnz .options
		mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
		mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
		mov dword [rbx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
		mov dword [rbx + kapi.TargetCtx.stop_reason], kapi.STOP_INTERRUPT
		xor eax, eax
		jmp .done
	.close_error:
		mov r13, rax
		mov rdi, r12
		call linux.close
		mov rax, r13
	.rollback:
		mov r13, rax
		mov rdi, rbx
		call ptc.detach
		mov rax, r13
	.done:
	end
	ret
end
