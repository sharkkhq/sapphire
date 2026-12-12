// std/os/kqueue_darwin.asm — Layer 2: macOS kqueue(2)/kevent(2) Event Loop
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Provides:
//   create()                                       -> kq_fd or -errno
//   ctl(kq_fd, ident, filter, flags, data, udata)  -> 0 or -errno
//   add_read(kq_fd, fd, udata)                     -> 0 or -errno
//   add_write(kq_fd, fd, udata)                    -> 0 or -errno
//   del_read(kq_fd, fd)                            -> 0 or -errno
//   del_write(kq_fd, fd)                           -> 0 or -errno
//   add_timer_ms(kq_fd, timer_id, ms, udata)       -> 0 or -errno (oneshot ms timer)
//   wait_ms(kq_fd, events_out, max_events, ms)     -> ready_count or -errno (-1 ms = block forever)

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

if_abi darwin

	EV_ERROR = 0x4000
	EV_EOF   = 0x8000

	contract create
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract ctl
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract add_read
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract add_write
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract del_read
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract del_write
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract add_timer_ms
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	contract wait_ms
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 96
		stack_net 0
	end

	region text, align=16

	if_arch aarch64

		// create() -> x0=kq_fd or -errno
		align 4
		create:
			mov x16, dar.SYS_KQUEUE
			svc 0x80
			b.cs .kqc_err
			ret
		.kqc_err:
			neg x0, x0
			ret

			// ctl(x0=kq_fd, x1=ident, x2=filter, x3=flags, x4=data, x5=udata) -> x0=0 or -errno
			align 4
		ctl:
			frame locals(kev: dar.Kevent), align 16
				str x1, [sp, frame.kev + dar.Kevent.ident]
				strh w2, [sp, frame.kev + dar.Kevent.filter]
				strh w3, [sp, frame.kev + dar.Kevent.flags]
				str wzr, [sp, frame.kev + dar.Kevent.fflags]
				str x4, [sp, frame.kev + dar.Kevent.data]
				str x5, [sp, frame.kev + dar.Kevent.udata]

				// kevent(kq_fd, &kev, 1, NULL, 0, NULL)
				add x1, sp, frame.kev
				mov x2, 1
				mov x3, 0
				mov x4, 0
				mov x5, 0
				mov x16, dar.SYS_KEVENT
				svc 0x80
				b.cs .kctl_err
				mov x0, 0
				b .kctl_done
			.kctl_err:
				neg x0, x0
			.kctl_done:
			end
			ret

			// add_read(x0=kq_fd, x1=fd, x2=udata) -> x0=0 or -errno
			align 4
		add_read:
			mov x5, x2
			mov x2, dar.EVFILT_READ
			mov x3, dar.EV_ADD | dar.EV_ENABLE
			mov x4, 0
			b ctl

			// add_write(x0=kq_fd, x1=fd, x2=udata) -> x0=0 or -errno
			align 4
		add_write:
			mov x5, x2
			mov x2, dar.EVFILT_WRITE
			mov x3, dar.EV_ADD | dar.EV_ENABLE
			mov x4, 0
			b ctl

			// del_read(x0=kq_fd, x1=fd) -> x0=0 or -errno
			align 4
		del_read:
			mov x2, dar.EVFILT_READ
			mov x3, dar.EV_DELETE
			mov x4, 0
			mov x5, 0
			b ctl

			// del_write(x0=kq_fd, x1=fd) -> x0=0 or -errno
			align 4
		del_write:
			mov x2, dar.EVFILT_WRITE
			mov x3, dar.EV_DELETE
			mov x4, 0
			mov x5, 0
			b ctl

			// add_timer_ms(x0=kq_fd, x1=timer_id, x2=period_ms, x3=udata) -> x0=0 or -errno
			align 4
		add_timer_ms:
			mov x5, x3
			mov x4, x2
			mov x2, dar.EVFILT_TIMER
			mov x3, dar.EV_ADD | dar.EV_ENABLE | dar.EV_ONESHOT
			b ctl

			// wait_ms(x0=kq_fd, x1=Kevent* events_out, x2=max_events, x3=timeout_ms_or_neg1) -> x0=count or -errno
			align 4
		wait_ms:
			frame locals(ts: dar.Timespec), align 16
				mov x9, x0                      // kq_fd
				mov x10, x1                     // events_out
				mov x11, x2                     // max_events
				cmp x3, 0
				b.lt .kw_block
				// Convert timeout_ms (x3) -> tv_sec = ms / 1000, tv_nsec = (ms % 1000) * 1_000_000
				mov x4, 1000
				udiv x5, x3, x4                 // tv_sec
				msub x2, x5, x4, x3             // rem_ms
				movz x4, 0x4240
				movk x4, 0x000f, lsl 16         // 1,000,000
				mul x2, x2, x4                  // tv_nsec
				str x5, [sp, frame.ts + dar.Timespec.tv_sec]
				str x2, [sp, frame.ts + dar.Timespec.tv_nsec]
				add x5, sp, frame.ts
				b .kw_retry
			.kw_block:
				mov x5, 0                       // NULL timespec = block indefinitely
			.kw_retry:
				mov x0, x9
				mov x1, 0                       // changelist = NULL
				mov x2, 0                       // nchanges = 0
				mov x3, x10                     // eventlist
				mov x4, x11                     // nevents
				mov x16, dar.SYS_KEVENT
				svc 0x80
				b.cs .kw_chk
				b .kw_done
			.kw_chk:
				cmp x0, dar.EINTR
				b.eq .kw_retry
				neg x0, x0
			.kw_done:
			end
			ret

		elseif_arch x86_64

			// create() -> rax=kq_fd or -errno
			align 16
		create:
			mov eax, 0x2000000 | dar.SYS_KQUEUE
			syscall
			jc .kqc_err
			ret
		.kqc_err:
			neg rax
			ret

			// ctl(rdi=kq_fd, rsi=ident, rdx=filter, rcx=flags, r8=data, r9=udata) -> rax=0 or -errno
			align 16
		ctl:
			frame locals(kev: dar.Kevent), align 16
				mov [rsp + frame.kev + dar.Kevent.ident], rsi
				mov [rsp + frame.kev + dar.Kevent.filter], dx
				mov [rsp + frame.kev + dar.Kevent.flags], cx
				mov dword [rsp + frame.kev + dar.Kevent.fflags], 0
				mov [rsp + frame.kev + dar.Kevent.data], r8
				mov [rsp + frame.kev + dar.Kevent.udata], r9

				// kevent(kq_fd, &kev, 1, NULL, 0, NULL)
				lea rsi, [rsp + frame.kev]
				mov edx, 1
				xor r10d, r10d
				xor r8d, r8d
				xor r9d, r9d
				mov eax, 0x2000000 | dar.SYS_KEVENT
				syscall
				jc .kctl_err
				xor eax, eax
				jmp .kctl_done
			.kctl_err:
				neg rax
			.kctl_done:
			end
			ret

			// add_read(rdi=kq_fd, rsi=fd, rdx=udata) -> rax=0 or -errno
			align 16
		add_read:
			mov r9, rdx
			mov rdx, dar.EVFILT_READ
			mov ecx, dar.EV_ADD | dar.EV_ENABLE
			xor r8d, r8d
			jmp ctl

			// add_write(rdi=kq_fd, rsi=fd, rdx=udata) -> rax=0 or -errno
			align 16
		add_write:
			mov r9, rdx
			mov rdx, dar.EVFILT_WRITE
			mov ecx, dar.EV_ADD | dar.EV_ENABLE
			xor r8d, r8d
			jmp ctl

			// del_read(rdi=kq_fd, rsi=fd) -> rax=0 or -errno
			align 16
		del_read:
			mov rdx, dar.EVFILT_READ
			mov ecx, dar.EV_DELETE
			xor r8d, r8d
			xor r9d, r9d
			jmp ctl

			// del_write(rdi=kq_fd, rsi=fd) -> rax=0 or -errno
			align 16
		del_write:
			mov rdx, dar.EVFILT_WRITE
			mov ecx, dar.EV_DELETE
			xor r8d, r8d
			xor r9d, r9d
			jmp ctl

			// add_timer_ms(rdi=kq_fd, rsi=timer_id, rdx=period_ms, rcx=udata) -> rax=0 or -errno
			align 16
		add_timer_ms:
			mov r9, rcx
			mov r8, rdx
			mov rdx, dar.EVFILT_TIMER
			mov ecx, dar.EV_ADD | dar.EV_ENABLE | dar.EV_ONESHOT
			jmp ctl

			// wait_ms(rdi=kq_fd, rsi=Kevent* events_out, rdx=max_events, rcx=timeout_ms_or_neg1) -> rax=count or -errno
			align 16
		wait_ms:
			frame save rbx, r12, r13, r14, locals(ts: dar.Timespec), align 16
				mov rbx, rdi                    // kq_fd
				mov r12, rsi                    // events_out
				mov r13, rdx                    // max_events
				test rcx, rcx
				js .kw_block
				mov rax, rcx
				xor edx, edx
				mov r8d, 1000
				div r8
				imul rdx, rdx, 1000000
				mov [rsp + frame.ts + dar.Timespec.tv_sec], rax
				mov [rsp + frame.ts + dar.Timespec.tv_nsec], rdx
				lea r14, [rsp + frame.ts]
				jmp .kw_retry
			.kw_block:
				xor r14d, r14d                  // NULL timespec = block indefinitely
			.kw_retry:
				mov rdi, rbx
				xor esi, esi                    // changelist = NULL
				xor edx, edx                    // nchanges = 0
				mov r10, r12                    // eventlist
				mov r8, r13                     // nevents
				mov r9, r14                     // timeout
				mov eax, 0x2000000 | dar.SYS_KEVENT
				syscall
				jnc .kw_done
				cmp rax, dar.EINTR
				je .kw_retry
				neg rax
			.kw_done:
			end
			ret

		else
			assert 0
	end

	end

end
