// std/os/poll.asm — Layer 2: Unified Cross-OS I/O Event Loop (epoll / kqueue / WSAPoll)
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> SYS_EPOLL_CREATE1 / SYS_EPOLL_CTL / SYS_EPOLL_PWAIT
//   - macOS  (`darwin_a64`)             -> std/os/kqueue_darwin.asm (SYS_KQUEUE / SYS_KEVENT)
//   - Win64  (`win64_x64`, `win64_a64`) -> WS2_32.dll WSAPoll over caller-owned Poller slots
// Emits 0 bytes on import, zero hidden mutable globals, pin-safe (r15 / x28), zero SIMD.
// Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS API (all 5 targets, <= 4 GP args):
//   open(p: *Poller)                                               -> i64 (0 or -errno)
//   add(p: *Poller, fd: i64, flags: u32, user_data: u64)           -> i64 (0 or -errno)
//   modify(p: *Poller, fd: i64, flags: u32, user_data: u64)        -> i64 (0 or -errno)
//   remove(p: *Poller, fd: i64)                                    -> i64 (0 or -errno)
//   wait(p: *Poller, out: *PollEvent, max_ev: u32, timeout_ms: i32) -> i64 (ready count or -errno)
//   close(p: *Poller)                                              -> i64 (0 or -errno)

module_version 1, 0, 0

POLL_READ      = 1 << 0 // advise:ignore prefix-stutter
POLL_WRITE     = 1 << 1 // advise:ignore prefix-stutter
POLL_ERR       = 1 << 2 // advise:ignore prefix-stutter
POLL_HUP       = 1 << 3 // advise:ignore prefix-stutter

MAX_SLOTS      = 64
WAIT_BATCH_MAX = 64

// Canonical 16-byte portable poll event result (identical across all 5 targets).
// On Linux epoll, `fd` is set to -1 (identify descriptors via `user_data`).
// On Darwin kqueue and Win64 WSAPoll, `fd` carries the ready descriptor/socket.
struct PollEvent, layout=c
	user_data: u64
	events:    u32
	fd:        i32
end
assert PollEvent.SIZE == 16
assert PollEvent.user_data == 0
assert PollEvent.events == 8
assert PollEvent.fd == 12

if_abi linux
	import "../abi/linux.asm" as sys

	struct Poller, layout=c
		handle: i64
	end
	assert Poller.SIZE == 8
	assert Poller.handle == 0

	// ---- Internal & Public Contracts ----

	contract _ctl
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function open(p: *Poller): i64
	contract open
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.syscall_clobbers, flags
		stack_max 16
		stack_net 0
	end

	// hydro: function add(p: *Poller, fd: i64, flags: u32, user_data: u64): i64
	contract add
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function modify(p: *Poller, fd: i64, flags: u32, user_data: u64): i64
	contract modify
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function remove(p: *Poller, fd: i64): i64
	contract remove
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function wait(p: *Poller, out_events: *PollEvent, max_events: u32, timeout_ms: i32): i64
	contract wait
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 1072
		stack_net 0
	end

	// hydro: function close(p: *Poller): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	region text, align=16

	// _ctl(epfd, op, fd, portable_flags, user_data) -> 0 or -errno
	align 4
	_ctl:
		do
			let epfd @ abi.arg0, op @ abi.arg1, fd @ abi.arg2
			let ev_flags @ abi.arg3, user_data @ abi.arg4
			let ev_ptr @ abi.t0, ev_mask @ abi.t1

			ev_mask = 0
			ev_ptr = ev_flags
			ev_ptr &= POLL_READ
			if ev_ptr ~= 0 then
				ev_mask |= sys.EPOLLIN
			end
			ev_ptr = ev_flags
			ev_ptr &= POLL_WRITE
			if ev_ptr ~= 0 then
				ev_mask |= sys.EPOLLOUT
			end

			frame locals(ev: sys.EpollEvent), align 16
				addr_stack @ev_ptr, frame.ev
				mem32[ev_ptr] = ev_mask:32
				if_arch aarch64
					str wzr, [@ev_ptr, 4]
					str @user_data, [@ev_ptr, 8]
					mov x3, @ev_ptr
				elseif_arch x86
					mov qword [@ev_ptr + 4], @user_data
					// @ev_ptr is abi.t0 == r10 (4th Linux x86-64 syscall arg)
				end
				sys_trap sys.SYS_EPOLL_CTL
			end
			ret
		end

	// open(p: *Poller) -> 0 on success or -errno
	align 4
	open:
		do
			let a0 @ abi.arg0, res @ abi.ret0, t0 @ abi.t0
			let saved_p @ abi.s0

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end

			frame save abi.s0, align 16
				saved_p = a0
				movi @a0, sys.EPOLL_CLOEXEC
				sys_trap sys.SYS_EPOLL_CREATE1
				if res <s 0 then
					t0 = -1
					mem64[saved_p + Poller.handle] = t0
				else
					mem64[saved_p + Poller.handle] = res
					res = 0
				end
			end
			ret
		end

	// add(p: *Poller, fd: i64, flags: u32, user_data: u64) -> 0 or -errno
	align 4
	add:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4
			let res @ abi.ret0, epfd @ abi.t0

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			epfd = mem64[a0 + Poller.handle]
			if epfd <s 0 then
				res = -sys.EBADF
				ret
			end
			a4 = a3
			a3:32 = a2:32
			a2 = a1
			a1 = sys.EPOLL_CTL_ADD
			a0 = epfd
			tail_invoke _ctl
		end

	// modify(p: *Poller, fd: i64, flags: u32, user_data: u64) -> 0 or -errno
	align 4
	modify:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4
			let res @ abi.ret0, epfd @ abi.t0

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			epfd = mem64[a0 + Poller.handle]
			if epfd <s 0 then
				res = -sys.EBADF
				ret
			end
			a4 = a3
			a3:32 = a2:32
			a2 = a1
			a1 = sys.EPOLL_CTL_MOD
			a0 = epfd
			tail_invoke _ctl
		end

	// remove(p: *Poller, fd: i64) -> 0 or -errno
	align 4
	remove:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0, epfd @ abi.t0

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			epfd = mem64[a0 + Poller.handle]
			if epfd <s 0 then
				res = -sys.EBADF
				ret
			end
			a2 = a1
			a1 = sys.EPOLL_CTL_DEL
			a0 = epfd
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
			sys_trap sys.SYS_EPOLL_CTL
			ret
		end

	// wait(p: *Poller, out: *PollEvent, max_events: u32, timeout_ms: i32) -> ready count >= 0 or -errno
	align 4
	wait:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let a4 @ abi.arg4, a5 @ abi.arg5
			let t0 @ abi.t0, t1 @ abi.t1
			let res @ abi.ret0
			let s_epfd @ abi.s0, s_out @ abi.s1, s_max @ abi.s2, s_timeout @ abi.s3

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			if a1 == 0 then
				res = -sys.EINVAL
				ret
			end
			a2:32 = a2:32
			if a2 == 0 then
				res = -sys.EINVAL
				ret
			end
			if a2 >u WAIT_BATCH_MAX then
				a2 = WAIT_BATCH_MAX
			end
			t0 = mem64[a0 + Poller.handle]
			if t0 <s 0 then
				res = -sys.EBADF
				ret
			end
			a3 = sext32(a3)

			frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(kbuf: u8[1024]), align 16
				s_epfd = t0
				s_out = a1
				s_max = a2
				s_timeout = a3

				repeat
					a0 = s_epfd
					addr_stack @a1, frame.kbuf
					a2 = s_max
					a3 = s_timeout
					a4 = 0
					a5 = 8
					if_arch x86
						mov r10, @a3
					elseif_arch aarch64
					end
					sys_trap sys.SYS_EPOLL_PWAIT
					t0 = -sys.EINTR
				until res ~= t0

				s_max = res
				if s_max >s 0 then
					s_timeout = s_max
					addr_stack @a4, frame.kbuf
					a5 = s_out
					while s_timeout >s 0 do
						a0:32 = mem32[a4]
						if_arch aarch64
							ldr @t1, [@a4, 8]
							add @a4, @a4, 16
						elseif_arch x86
							mov @t1, qword [@a4 + 4]
							add @a4, 12
						end
						mem64[a5 + PollEvent.user_data] = t1

						a1 = 0
						t0 = a0
						t0 &= sys.EPOLLIN
						if t0 ~= 0 then
							a1 |= POLL_READ
						end
						t0 = a0
						t0 &= sys.EPOLLOUT
						if t0 ~= 0 then
							a1 |= POLL_WRITE
						end
						t0 = a0
						t0 &= sys.EPOLLERR
						if t0 ~= 0 then
							a1 |= POLL_ERR
						end
						t0 = a0
						t0 &= sys.EPOLLHUP
						if t0 ~= 0 then
							a1 |= POLL_HUP
						end
						mem32[a5 + PollEvent.events] = a1:32
						t0 = -1
						mem32[a5 + PollEvent.fd] = t0:32

						a5 += PollEvent.SIZE
						s_timeout -= 1
					end
				end
				res = s_max
			end
			ret
		end

	// close(p: *Poller) -> 0 or -errno
	align 4
	close:
		do
			let a0 @ abi.arg0, res @ abi.ret0, epfd @ abi.t0, neg1 @ abi.t1

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			epfd = mem64[a0 + Poller.handle]
			if epfd <s 0 then
				res = 0
				ret
			end
			neg1 = -1
			mem64[a0 + Poller.handle] = neg1
			a0 = epfd
			sys_trap sys.SYS_CLOSE
			ret
		end

	end
elseif_abi darwin
	import "../abi/darwin.asm" as dar
	import "kqueue_darwin.asm" as kq

	_DAR_ENOENT = 2
	_DAR_EBADF  = 9

	struct Poller, layout=c
		handle: i64
	end
	assert Poller.SIZE == 8
	assert Poller.handle == 0

	contract open
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	contract add
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 128
		stack_net 0
	end

	contract modify
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 128
		stack_net 0
	end

	contract remove
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 128
		stack_net 0
	end

	contract wait
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 2208
		stack_net 0
	end

	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	region text, align=16
		emit kq.text

	if_arch aarch64

		// open(x0=Poller*) -> x0=0 or -errno
		align 4
		open:
			cbz x0, .do_inval
			frame save x29, x30, x19, align 16
				mov x19, x0
				bl kq.create
				cmp x0, 0
				b.lt .do_err
				str x0, [x19, Poller.handle]
				mov x0, 0
				b .do_ret
			.do_err:
				mov x9, -1
				str x9, [x19, Poller.handle]
			.do_ret:
			end
			ret
		.do_inval:
			mov x0, -dar.EINVAL
			ret

			// add(x0=Poller*, x1=fd, w2=flags, x3=user_data) -> x0=0 or -errno
			align 4
		add:
			cbz x0, .da_inval
			ldr x9, [x0, Poller.handle]
			cmp x9, 0
			b.lt .da_badf
			frame save x29, x30, x19..x22, align 16
				mov x19, x9
				mov x20, x1
				mov w21, w2
				mov x22, x3
				tst w21, POLL_READ
				b.eq .da_chk_w
				mov x0, x19
				mov x1, x20
				mov x2, x22
				bl kq.add_read
				cmp x0, 0
				b.lt .da_ret
			.da_chk_w:
				tst w21, POLL_WRITE
				b.eq .da_ok
				mov x0, x19
				mov x1, x20
				mov x2, x22
				bl kq.add_write
				cmp x0, 0
				b.lt .da_ret
			.da_ok:
				mov x0, 0
			.da_ret:
			end
			ret
		.da_inval:
			mov x0, -dar.EINVAL
			ret
		.da_badf:
			mov x0, -_DAR_EBADF
			ret

			// modify(x0=Poller*, x1=fd, w2=flags, x3=user_data) -> x0=0 or -errno
			align 4
		modify:
			cbz x0, .dm_inval
			ldr x9, [x0, Poller.handle]
			cmp x9, 0
			b.lt .dm_badf
			frame save x29, x30, x19..x22, align 16
				mov x19, x9
				mov x20, x1
				mov w21, w2
				mov x22, x3
				tst w21, POLL_READ
				b.eq .dm_del_r
				mov x0, x19
				mov x1, x20
				mov x2, x22
				bl kq.add_read
				cmp x0, 0
				b.lt .dm_ret
				b .dm_chk_w
			.dm_del_r:
				mov x0, x19
				mov x1, x20
				bl kq.del_read
				cmp x0, 0
				b.ge .dm_chk_w
				cmn x0, _DAR_ENOENT
				b.ne .dm_ret
			.dm_chk_w:
				tst w21, POLL_WRITE
				b.eq .dm_del_w
				mov x0, x19
				mov x1, x20
				mov x2, x22
				bl kq.add_write
				cmp x0, 0
				b.lt .dm_ret
				b .dm_ok
			.dm_del_w:
				mov x0, x19
				mov x1, x20
				bl kq.del_write
				cmp x0, 0
				b.ge .dm_ok
				cmn x0, _DAR_ENOENT
				b.ne .dm_ret
			.dm_ok:
				mov x0, 0
			.dm_ret:
			end
			ret
		.dm_inval:
			mov x0, -dar.EINVAL
			ret
		.dm_badf:
			mov x0, -_DAR_EBADF
			ret

			// remove(x0=Poller*, x1=fd) -> x0=0 or -errno
			align 4
		remove:
			cbz x0, .dr_inval
			ldr x9, [x0, Poller.handle]
			cmp x9, 0
			b.lt .dr_badf
			frame save x29, x30, x19..x21, align 16
				mov x19, x9
				mov x20, x1
				mov x0, x19
				mov x1, x20
				bl kq.del_read
				mov x21, x0
				mov x0, x19
				mov x1, x20
				bl kq.del_write
				cmp x21, 0
				b.eq .dr_ok
				cmp x0, 0
				b.eq .dr_ok
				// Both failed; return first non-ENOENT error or -ENOENT
				cmn x21, _DAR_ENOENT
				b.eq .dr_ret
				mov x0, x21
				b .dr_ret
			.dr_ok:
				mov x0, 0
			.dr_ret:
			end
			ret
		.dr_inval:
			mov x0, -dar.EINVAL
			ret
		.dr_badf:
			mov x0, -_DAR_EBADF
			ret

			// wait(x0=Poller*, x1=PollEvent*, w2=max_events, w3=timeout_ms) -> x0=ready_count or -errno
			align 4
		wait:
			cbz x0, .dw_inval
			cbz x1, .dw_inval
			mov w2, w2
			cbz x2, .dw_inval
			ldr x9, [x0, Poller.handle]
			cmp x9, 0
			b.lt .dw_badf
			cmp x2, WAIT_BATCH_MAX
			b.ls .dw_cap_ok
			mov x2, WAIT_BATCH_MAX
		.dw_cap_ok:
			sxtw x3, w3
			frame save x29, x30, x19, locals(kbuf: u8[2048]), align 16
				mov x19, x1
				mov x0, x9
				add x1, sp, frame.kbuf
				bl kq.wait_ms
				cmp x0, 0
				b.le .dw_ret

				mov x9, x0
				add x10, sp, frame.kbuf
				mov x11, x19
				mov x12, x9
			.dw_lp:
				ldr x1, [x10, dar.Kevent.udata]
				str x1, [x11, PollEvent.user_data]
				ldr x1, [x10, dar.Kevent.ident]
				str w1, [x11, PollEvent.fd]

				mov w2, 0
				ldrsh w3, [x10, dar.Kevent.filter]
				cmp w3, dar.EVFILT_READ
				b.ne .dw_chk_wf
				orr w2, w2, POLL_READ
				b .dw_chk_fl
			.dw_chk_wf:
				cmp w3, dar.EVFILT_WRITE
				b.ne .dw_chk_fl
				orr w2, w2, POLL_WRITE
			.dw_chk_fl:
				ldrh w3, [x10, dar.Kevent.flags]
				tst w3, kq.EV_EOF
				b.eq .dw_chk_er
				orr w2, w2, POLL_HUP
			.dw_chk_er:
				tst w3, kq.EV_ERROR
				b.eq .dw_st_ev
				orr w2, w2, POLL_ERR
			.dw_st_ev:
				str w2, [x11, PollEvent.events]
				add x10, x10, dar.Kevent.SIZE
				add x11, x11, PollEvent.SIZE
				subs x12, x12, 1
				b.ne .dw_lp
				mov x0, x9
			.dw_ret:
			end
			ret
		.dw_inval:
			mov x0, -dar.EINVAL
			ret
		.dw_badf:
			mov x0, -_DAR_EBADF
			ret

			// close(x0=Poller*) -> x0=0 or -errno
			align 4
		close:
			cbz x0, .dc_inval
			ldr x9, [x0, Poller.handle]
			cmp x9, 0
			b.lt .dc_already
			mov x16, -1
			str x16, [x0, Poller.handle]
			mov x0, x9
			mov x16, dar.SYS_CLOSE
			svc 0x80
			b.cc .dc_ok
			neg x0, x0
			ret
		.dc_already:
			mov x0, 0
		.dc_ok:
			ret
		.dc_inval:
			mov x0, -dar.EINVAL
			ret

		elseif_arch x86_64

			// open(rdi=Poller*) -> rax=0 or -errno
			align 16
		open:
			test rdi, rdi
			jz .do_inval
			frame save rbx, align 16
				mov rbx, rdi
				call kq.create
				test rax, rax
				js .do_err
				mov [rbx + Poller.handle], rax
				xor eax, eax
				jmp .do_ret
			.do_err:
				mov qword [rbx + Poller.handle], -1
			.do_ret:
			end
			ret
		.do_inval:
			mov rax, -dar.EINVAL
			ret

			// add(rdi=Poller*, rsi=fd, edx=flags, rcx=user_data) -> rax=0 or -errno
			align 16
		add:
			test rdi, rdi
			jz .da_inval
			mov rax, [rdi + Poller.handle]
			test rax, rax
			js .da_badf
			frame save rbx, r12, r13, r14, align 16
				mov rbx, rax
				mov r12, rsi
				mov r13d, edx
				mov r14, rcx
				test r13d, POLL_READ
				jz .da_chk_w
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r14
				call kq.add_read
				test rax, rax
				js .da_ret
			.da_chk_w:
				test r13d, POLL_WRITE
				jz .da_ok
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r14
				call kq.add_write
				test rax, rax
				js .da_ret
			.da_ok:
				xor eax, eax
			.da_ret:
			end
			ret
		.da_inval:
			mov rax, -dar.EINVAL
			ret
		.da_badf:
			mov rax, -_DAR_EBADF
			ret

			// modify(rdi=Poller*, rsi=fd, edx=flags, rcx=user_data) -> rax=0 or -errno
			align 16
		modify:
			test rdi, rdi
			jz .dm_inval
			mov rax, [rdi + Poller.handle]
			test rax, rax
			js .dm_badf
			frame save rbx, r12, r13, r14, align 16
				mov rbx, rax
				mov r12, rsi
				mov r13d, edx
				mov r14, rcx
				test r13d, POLL_READ
				jz .dm_del_r
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r14
				call kq.add_read
				test rax, rax
				js .dm_ret
				jmp .dm_chk_w
			.dm_del_r:
				mov rdi, rbx
				mov rsi, r12
				call kq.del_read
				test rax, rax
				jns .dm_chk_w
				cmp rax, -_DAR_ENOENT
				jne .dm_ret
			.dm_chk_w:
				test r13d, POLL_WRITE
				jz .dm_del_w
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r14
				call kq.add_write
				test rax, rax
				js .dm_ret
				jmp .dm_ok
			.dm_del_w:
				mov rdi, rbx
				mov rsi, r12
				call kq.del_write
				test rax, rax
				jns .dm_ok
				cmp rax, -_DAR_ENOENT
				jne .dm_ret
			.dm_ok:
				xor eax, eax
			.dm_ret:
			end
			ret
		.dm_inval:
			mov rax, -dar.EINVAL
			ret
		.dm_badf:
			mov rax, -_DAR_EBADF
			ret

			// remove(rdi=Poller*, rsi=fd) -> rax=0 or -errno
			align 16
		remove:
			test rdi, rdi
			jz .dr_inval
			mov rax, [rdi + Poller.handle]
			test rax, rax
			js .dr_badf
			frame save rbx, r12, r13, align 16
				mov rbx, rax
				mov r12, rsi
				mov rdi, rbx
				mov rsi, r12
				call kq.del_read
				mov r13, rax
				mov rdi, rbx
				mov rsi, r12
				call kq.del_write
				test r13, r13
				jz .dr_ok
				test rax, rax
				jz .dr_ok
				cmp r13, -_DAR_ENOENT
				je .dr_ret
				mov rax, r13
				jmp .dr_ret
			.dr_ok:
				xor eax, eax
			.dr_ret:
			end
			ret
		.dr_inval:
			mov rax, -dar.EINVAL
			ret
		.dr_badf:
			mov rax, -_DAR_EBADF
			ret

			// wait(rdi=Poller*, rsi=PollEvent*, edx=max_events, ecx=timeout_ms) -> rax=ready_count or -errno
			align 16
		wait:
			test rdi, rdi
			jz .dw_inval
			test rsi, rsi
			jz .dw_inval
			mov edx, edx
			test rdx, rdx
			jz .dw_inval
			mov rax, [rdi + Poller.handle]
			test rax, rax
			js .dw_badf
			cmp rdx, WAIT_BATCH_MAX
			jbe .dw_cap_ok
			mov edx, WAIT_BATCH_MAX
		.dw_cap_ok:
			movsxd rcx, ecx
			frame save rbx, locals(kbuf: u8[2048]), align 16
				mov rbx, rsi
				mov rdi, rax
				lea rsi, [rsp + frame.kbuf]
				call kq.wait_ms
				test rax, rax
				jle .dw_ret

				mov r8, rax
				lea r9, [rsp + frame.kbuf]
				mov r10, rbx
				mov rcx, r8
			.dw_lp:
				mov rsi, [r9 + dar.Kevent.udata]
				mov [r10 + PollEvent.user_data], rsi
				mov rsi, [r9 + dar.Kevent.ident]
				mov [r10 + PollEvent.fd], esi

				xor edx, edx
				movsx r11d, word [r9 + dar.Kevent.filter]
				cmp r11d, dar.EVFILT_READ
				jne .dw_chk_wf
				or edx, POLL_READ
				jmp .dw_chk_fl
			.dw_chk_wf:
				cmp r11d, dar.EVFILT_WRITE
				jne .dw_chk_fl
				or edx, POLL_WRITE
			.dw_chk_fl:
				movzx r11d, word [r9 + dar.Kevent.flags]
				test r11d, kq.EV_EOF
				jz .dw_chk_er
				or edx, POLL_HUP
			.dw_chk_er:
				test r11d, kq.EV_ERROR
				jz .dw_st_ev
				or edx, POLL_ERR
			.dw_st_ev:
				mov [r10 + PollEvent.events], edx
				add r9, dar.Kevent.SIZE
				add r10, PollEvent.SIZE
				sub rcx, 1
				jnz .dw_lp
				mov rax, r8
			.dw_ret:
			end
			ret
		.dw_inval:
			mov rax, -dar.EINVAL
			ret
		.dw_badf:
			mov rax, -_DAR_EBADF
			ret

			// close(rdi=Poller*) -> rax=0 or -errno
			align 16
		close:
			test rdi, rdi
			jz .dc_inval
			mov r10, [rdi + Poller.handle]
			test r10, r10
			js .dc_already
			mov qword [rdi + Poller.handle], -1
			mov rdi, r10
			mov eax, 0x2000000 | dar.SYS_CLOSE
			syscall
			jnc .dc_ok
			neg rax
			ret
		.dc_already:
			xor eax, eax
		.dc_ok:
			ret
		.dc_inval:
			mov rax, -dar.EINVAL
			ret

		else
			assert 0
	end

	end
elseif_abi win64
	import "../abi/win32.asm" as w32

	_W_ENOENT = 2
	_W_EEXIST = 17
	_W_EINVAL = 22
	_W_ENOSPC = 28

	// Caller-owned WSAPoll poller state (0 hidden globals, 64 socket slots).
	struct Poller, layout=c
		count:     u32
		_pad:      u32
		fds:       u8[1024]          // 64 * WsaPollFd (16B)
		user_data: u64[MAX_SLOTS]
	end
	assert Poller.SIZE == 1544
	assert Poller.count == 0
	assert Poller.fds == 8
	assert Poller.user_data == 1032

	contract iat_WSAPoll
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract open
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		contract add
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 0
			stack_net 0
		end

		contract modify
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 0
			stack_net 0
		end

		contract remove
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 0
			stack_net 0
		end

		contract wait
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 80
			stack_net 0
		end

		contract close
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		region text, align=16

		// open(p: *Poller) -> 0 or -EINVAL
		align 16
		open:
			if_arch aarch64
				cbz x0, .wo_inval
				str wzr, [x0, Poller.count]
				mov x0, 0
				ret
			.wo_inval:
				mov x0, -_W_EINVAL
				ret
			elseif_arch x86_64
				test rcx, rcx
				jz .wo_inval
				mov dword [rcx + Poller.count], 0
				xor eax, eax
				ret
			.wo_inval:
				mov rax, -_W_EINVAL
				ret
			else
				assert 0
			end

			// add(p: *Poller, fd: i64, flags: u32, user_data: u64) -> 0 or -errno
			align 16
		add:
			if_arch aarch64
				cbz x0, .wa_inval
				ldr w9, [x0, Poller.count]
				cmp w9, MAX_SLOTS
				b.hs .wa_nospc
				// Reject duplicate fd
				mov x10, 0
				add x11, x0, Poller.fds
			.wa_dup:
				cmp x10, x9
				b.hs .wa_ins
				ldr x12, [x11, w32.WsaPollFd.fd]
				cmp x12, x1
				b.eq .wa_exist
				add x11, x11, w32.WsaPollFd.SIZE
				add x10, x10, 1
				b .wa_dup
			.wa_ins:
				// Translate portable flags -> WSAPoll events u16
				mov w12, 0
				tst w2, POLL_READ
				b.eq .wa_chk_w
				orr w12, w12, w32.POLLRDNORM
			.wa_chk_w:
				tst w2, POLL_WRITE
				b.eq .wa_store
				orr w12, w12, w32.POLLWRNORM
			.wa_store:
				str x1, [x11, w32.WsaPollFd.fd]
				strh w12, [x11, w32.WsaPollFd.events]
				strh wzr, [x11, w32.WsaPollFd.revents]
				add x11, x0, Poller.user_data
				str x3, [x11, x9, lsl 3]
				add w9, w9, 1
				str w9, [x0, Poller.count]
				mov x0, 0
				ret
			.wa_inval:
				mov x0, -_W_EINVAL
				ret
			.wa_nospc:
				mov x0, -_W_ENOSPC
				ret
			.wa_exist:
				mov x0, -_W_EEXIST
				ret
			elseif_arch x86_64
				test rcx, rcx
				jz .wa_inval
				mov eax, [rcx + Poller.count]
				cmp eax, MAX_SLOTS
				jae .wa_nospc
				xor r10d, r10d
				lea r11, [rcx + Poller.fds]
			.wa_dup:
				cmp r10, rax
				jae .wa_ins
				cmp [r11 + w32.WsaPollFd.fd], rdx
				je .wa_exist
				add r11, w32.WsaPollFd.SIZE
				add r10, 1
				jmp .wa_dup
			.wa_ins:
				xor r10d, r10d
				test r8d, POLL_READ
				jz .wa_chk_w
				or r10d, w32.POLLRDNORM
			.wa_chk_w:
				test r8d, POLL_WRITE
				jz .wa_store
				or r10d, w32.POLLWRNORM
			.wa_store:
				mov [r11 + w32.WsaPollFd.fd], rdx
				mov [r11 + w32.WsaPollFd.events], r10w
				mov word [r11 + w32.WsaPollFd.revents], 0
				mov [rcx + Poller.user_data + rax * 8], r9
				add eax, 1
				mov [rcx + Poller.count], eax
				xor eax, eax
				ret
			.wa_inval:
				mov rax, -_W_EINVAL
				ret
			.wa_nospc:
				mov rax, -_W_ENOSPC
				ret
			.wa_exist:
				mov rax, -_W_EEXIST
				ret
			else
				assert 0
			end

			// modify(p: *Poller, fd: i64, flags: u32, user_data: u64) -> 0 or -errno
			align 16
		modify:
			if_arch aarch64
				cbz x0, .wm_inval
				ldr w9, [x0, Poller.count]
				mov x10, 0
				add x11, x0, Poller.fds
			.wm_lp:
				cmp x10, x9
				b.hs .wm_noent
				ldr x12, [x11, w32.WsaPollFd.fd]
				cmp x12, x1
				b.eq .wm_hit
				add x11, x11, w32.WsaPollFd.SIZE
				add x10, x10, 1
				b .wm_lp
			.wm_hit:
				mov w12, 0
				tst w2, POLL_READ
				b.eq .wm_chk_w
				orr w12, w12, w32.POLLRDNORM
			.wm_chk_w:
				tst w2, POLL_WRITE
				b.eq .wm_store
				orr w12, w12, w32.POLLWRNORM
			.wm_store:
				strh w12, [x11, w32.WsaPollFd.events]
				strh wzr, [x11, w32.WsaPollFd.revents]
				add x11, x0, Poller.user_data
				str x3, [x11, x10, lsl 3]
				mov x0, 0
				ret
			.wm_inval:
				mov x0, -_W_EINVAL
				ret
			.wm_noent:
				mov x0, -_W_ENOENT
				ret
			elseif_arch x86_64
				test rcx, rcx
				jz .wm_inval
				mov eax, [rcx + Poller.count]
				xor r10d, r10d
				lea r11, [rcx + Poller.fds]
			.wm_lp:
				cmp r10, rax
				jae .wm_noent
				cmp [r11 + w32.WsaPollFd.fd], rdx
				je .wm_hit
				add r11, w32.WsaPollFd.SIZE
				add r10, 1
				jmp .wm_lp
			.wm_hit:
				xor eax, eax
				test r8d, POLL_READ
				jz .wm_chk_w
				or eax, w32.POLLRDNORM
			.wm_chk_w:
				test r8d, POLL_WRITE
				jz .wm_store
				or eax, w32.POLLWRNORM
			.wm_store:
				mov [r11 + w32.WsaPollFd.events], ax
				mov word [r11 + w32.WsaPollFd.revents], 0
				mov [rcx + Poller.user_data + r10 * 8], r9
				xor eax, eax
				ret
			.wm_inval:
				mov rax, -_W_EINVAL
				ret
			.wm_noent:
				mov rax, -_W_ENOENT
				ret
			else
				assert 0
			end

			// remove(p: *Poller, fd: i64) -> 0 or -errno
			align 16
		remove:
			if_arch aarch64
				cbz x0, .wr_inval
				ldr w9, [x0, Poller.count]
				mov x10, 0
				add x11, x0, Poller.fds
			.wr_lp:
				cmp x10, x9
				b.hs .wr_noent
				ldr x12, [x11, w32.WsaPollFd.fd]
				cmp x12, x1
				b.eq .wr_hit
				add x11, x11, w32.WsaPollFd.SIZE
				add x10, x10, 1
				b .wr_lp
			.wr_hit:
				sub w9, w9, 1
				str w9, [x0, Poller.count]
				cmp x10, x9
				b.eq .wr_ok
				// Swap last slot into removed slot
				add x12, x0, Poller.fds
				add x12, x12, x9, lsl 4
				ldr x2, [x12, 0]
				ldr x3, [x12, 8]
				str x2, [x11, 0]
				str x3, [x11, 8]
				add x12, x0, Poller.user_data
				ldr x2, [x12, x9, lsl 3]
				str x2, [x12, x10, lsl 3]
			.wr_ok:
				mov x0, 0
				ret
			.wr_inval:
				mov x0, -_W_EINVAL
				ret
			.wr_noent:
				mov x0, -_W_ENOENT
				ret
			elseif_arch x86_64
				test rcx, rcx
				jz .wr_inval
				mov eax, [rcx + Poller.count]
				xor r10d, r10d
				lea r11, [rcx + Poller.fds]
			.wr_lp:
				cmp r10, rax
				jae .wr_noent
				cmp [r11 + w32.WsaPollFd.fd], rdx
				je .wr_hit
				add r11, w32.WsaPollFd.SIZE
				add r10, 1
				jmp .wr_lp
			.wr_hit:
				sub eax, 1
				mov [rcx + Poller.count], eax
				cmp r10, rax
				je .wr_ok
				// Swap last slot into removed slot
				mov r8, rax
				shl r8, 4
				lea r9, [rcx + Poller.fds]
				add r9, r8
				mov rdx, [r9 + 0]
				mov [r11 + 0], rdx
				mov rdx, [r9 + 8]
				mov [r11 + 8], rdx
				mov rdx, [rcx + Poller.user_data + rax * 8]
				mov [rcx + Poller.user_data + r10 * 8], rdx
			.wr_ok:
				xor eax, eax
				ret
			.wr_inval:
				mov rax, -_W_EINVAL
				ret
			.wr_noent:
				mov rax, -_W_ENOENT
				ret
			else
				assert 0
			end

			// wait(p: *Poller, out: *PollEvent, max_events: u32, timeout_ms: i32) -> ready count or -errno
			align 16
		wait:
			if_arch aarch64
				cbz x0, .ww_inval
				cbz x1, .ww_inval
				mov w2, w2
				cbz x2, .ww_inval
				frame save x29, x30, x19..x21, align 16
					mov x19, x0
					mov x20, x1
					mov x21, x2
					ldr w1, [x19, Poller.count]
					cbz w1, .ww_zero
					add x0, x19, Poller.fds
					mov w2, w3
					call [iat_WSAPoll] using x8
					sxtw x0, w0
					cmp x0, 0
					b.le .ww_ret

					ldr w9, [x19, Poller.count]
					mov x10, 0                      // slot idx
					mov x11, 0                      // out idx
					add x12, x19, Poller.fds
					add x13, x19, Poller.user_data
				.ww_lp:
					cmp x10, x9
					b.hs .ww_done
					cmp x11, x21
					b.hs .ww_done
					ldrh w1, [x12, w32.WsaPollFd.revents]
					cbz w1, .ww_next
					mov w2, 0
					tst w1, w32.POLLIN
					b.eq .ww_c_out
					orr w2, w2, POLL_READ
				.ww_c_out:
					tst w1, w32.POLLOUT
					b.eq .ww_c_err
					orr w2, w2, POLL_WRITE
				.ww_c_err:
					mov w3, w32.POLLERR | w32.POLLNVAL
					tst w1, w3
					b.eq .ww_c_hup
					orr w2, w2, POLL_ERR
				.ww_c_hup:
					tst w1, w32.POLLHUP
					b.eq .ww_emit
					orr w2, w2, POLL_HUP
				.ww_emit:
					ldr x3, [x13, x10, lsl 3]
					str x3, [x20, PollEvent.user_data]
					str w2, [x20, PollEvent.events]
					ldr x3, [x12, w32.WsaPollFd.fd]
					str w3, [x20, PollEvent.fd]
					add x20, x20, PollEvent.SIZE
					add x11, x11, 1
				.ww_next:
					add x12, x12, w32.WsaPollFd.SIZE
					add x10, x10, 1
					b .ww_lp
				.ww_done:
					mov x0, x11
					b .ww_ret
				.ww_zero:
					mov x0, 0
				.ww_ret:
				end
				ret
			.ww_inval:
				mov x0, -_W_EINVAL
				ret
			elseif_arch x86_64
				test rcx, rcx
				jz .ww_inval
				test rdx, rdx
				jz .ww_inval
				mov r8d, r8d
				test r8, r8
				jz .ww_inval
				frame save rbx, r12, r13, outargs 32, align 16
					mov rbx, rcx
					mov r12, rdx
					mov r13, r8
					mov edx, [rbx + Poller.count]
					test edx, edx
					jz .ww_zero
					lea rcx, [rbx + Poller.fds]
					mov r8d, r9d
					call [iat_WSAPoll] // advise:contract iat_WSAPoll
					movsxd rax, eax
					test rax, rax
					jle .ww_ret

					mov ecx, [rbx + Poller.count]
					xor r8d, r8d                    // slot idx
					xor eax, eax                    // out idx
					lea r9, [rbx + Poller.fds]
				.ww_lp:
					cmp r8, rcx
					jae .ww_ret
					cmp rax, r13
					jae .ww_ret
					movzx r10d, word [r9 + w32.WsaPollFd.revents]
					test r10d, r10d
					jz .ww_next
					xor r11d, r11d
					test r10d, w32.POLLIN
					jz .ww_c_out
					or r11d, POLL_READ
				.ww_c_out:
					test r10d, w32.POLLOUT
					jz .ww_c_err
					or r11d, POLL_WRITE
				.ww_c_err:
					test r10d, w32.POLLERR | w32.POLLNVAL
					jz .ww_c_hup
					or r11d, POLL_ERR
				.ww_c_hup:
					test r10d, w32.POLLHUP
					jz .ww_emit
					or r11d, POLL_HUP
				.ww_emit:
					mov rdx, [rbx + Poller.user_data + r8 * 8]
					mov [r12 + PollEvent.user_data], rdx
					mov [r12 + PollEvent.events], r11d
					mov edx, [r9 + w32.WsaPollFd.fd]
					mov [r12 + PollEvent.fd], edx
					add r12, PollEvent.SIZE
					add rax, 1
				.ww_next:
					add r9, w32.WsaPollFd.SIZE
					add r8, 1
					jmp .ww_lp
				.ww_zero:
					xor eax, eax
				.ww_ret:
				end
				ret
			.ww_inval:
				mov rax, -_W_EINVAL
				ret
			else
				assert 0
			end

			// close(p: *Poller) -> 0 or -EINVAL
			align 16
		close:
			if_arch aarch64
				cbz x0, .wc_inval
				str wzr, [x0, Poller.count]
				mov x0, 0
				ret
			.wc_inval:
				mov x0, -_W_EINVAL
				ret
			elseif_arch x86_64
				test rcx, rcx
				jz .wc_inval
				mov dword [rcx + Poller.count], 0
				xor eax, eax
				ret
			.wc_inval:
				mov rax, -_W_EINVAL
				ret
			else
				assert 0
			end

		end

		dll_import ws2, "WS2_32.dll"
			WSAPoll
		end

		region iat, align=8
			emit ws2_iat
		end

		region idt, align=4
			emit ws2_idt
		end

		region rdata, align=8
			emit ws2_rdata
		end
	end
