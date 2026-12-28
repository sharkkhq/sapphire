// std/tui/session_sys.asm — Layer 2: OS terminal ioctl, pipe, and async-signal-safe lifecycle backend
// Targets: sysv_x64, aapcs64 (full Linux support); darwin_*, win64_* (explicit ERR_UNSUPPORTED)
// Dependencies: Layer 0 (std/abi/linux.asm on Linux only)
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: data, text

module_version 1, 0, 0

ERR_UNSUPPORTED = -38

EVENT_RESIZE  = 1
EVENT_SUSPEND = 2
EVENT_RESUME  = 4

if_abi linux
	import "../abi/linux.asm" as lsys

	if_arch x86
		SYS_RT_SIGRETURN = 15
	end
end

// ---- Contracts (identical across all 6 ABIs for Hydro FFI) ----

if_abi linux
	contract _sig_handler
		inputs abi.arg0
		outputs none
		clobbers abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	if_arch x86
		contract _sigreturn
			inputs none
			outputs none
			clobbers rax, rcx, r11, flags
			stack_max 0
			noreturn
		end
	end
end

// hydro: function is_supported(): u32
contract is_supported
	inputs none
	outputs abi.ret0
	clobbers flags
	stack_max 0
	stack_net 0
end

// hydro: function ioctl(fd: i32, req: u64, arg: *u8): i64
contract ioctl
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function pipe2(fds: *i32, flags: u32): i64
contract pipe2
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function read_fd(fd: i32, buf: *u8, cap: usize): isize
contract read_fd
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_fd(fd: i32, buf: *const u8, len: usize): isize
contract write_fd
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function close_fd(fd: i32): i64
contract close_fd
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function sigaction_install(signum: i32, oldact: *u8): i64
contract sigaction_install
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function sigaction_default(signum: i32): i64
contract sigaction_default
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function sigaction_restore(signum: i32, act: *const u8): i64
contract sigaction_restore
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function unblock_and_raise(signum: i32): i64
contract unblock_and_raise
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 48
	stack_net 0
end

// hydro: function set_notify_fd(fd: i32)
contract set_notify_fd
	inputs abi.arg0
	outputs none
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function take_event_bits(): u32
contract take_event_bits
	inputs none
	outputs abi.ret0
	clobbers abi.t0, abi.t1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

// hydro: function or_event_bits(bits: u32)
contract or_event_bits
	inputs abi.arg0
	outputs none
	clobbers abi.t0, abi.t1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

// ---- Regions ----

region data, align=8
if_abi linux
	g_sig_events:
		dword 0
	g_sig_pipe_w:
		dword 0xFFFFFFFF
end
end

region text, align=16

if_abi linux

	_sig_handler:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1
			frame locals(tag: u8[16]), align 16
				t0:32 = a0:32
				a1 = 0
				a2 = 0
				if t0:32 == lsys.SIGWINCH then
					a1 = EVENT_RESIZE
					a2 = 0x57
				elseif t0:32 == lsys.SIGTSTP then
					a1 = EVENT_SUSPEND
					a2 = 0x5A
				elseif t0:32 == lsys.SIGCONT then
					a1 = EVENT_RESUME
					a2 = 0x43
				end

				if a1 ~= 0 then
					// Atomically OR event bit into g_sig_events
					addr @t0, g_sig_events
					if_arch x86
						lock or dword [@t0], @a1:32
					elseif_arch aarch64
						.sh_or_loop:
						ldaxr @t1:32, [@t0]
						orr @t1:32, @t1:32, @a1:32
						stlxr w0, @t1:32, [@t0]
						cbnz w0, .sh_or_loop
					end

					// Write 1-byte wakeup tag to non-blocking self-pipe if active
					addr @t0, g_sig_pipe_w
					t1:32 = mem32[t0]
					if t1:32 >=s 0 then
						mem8[stack + frame.tag] = a2
						a0:32 = t1:32
						addr_stack @a1, frame.tag
						a2 = 1
						sys_trap lsys.SYS_WRITE
					end
				end
			end
			ret
		end

	if_arch x86
		_sigreturn:
			mov eax, SYS_RT_SIGRETURN
			syscall
			ud2
	end

	is_supported:
		do
			let res @ abi.ret0
			res = 1
			ret
		end

	ioctl:
		do
			sys_trap lsys.SYS_IOCTL
			ret
		end

	pipe2:
		do
			sys_trap lsys.SYS_PIPE2
			ret
		end

	read_fd:
		do
			let cap @ abi.arg2, res @ abi.ret0
			if cap == 0 then
				res = 0
				ret
			end
			sys_trap lsys.SYS_READ
			ret
		end

	write_fd:
		do
			let len @ abi.arg2, res @ abi.ret0
			if len == 0 then
				res = 0
				ret
			end
			sys_trap lsys.SYS_WRITE
			ret
		end

	close_fd:
		do
			sys_trap lsys.SYS_CLOSE
			ret
		end

	sigaction_install:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			frame locals(sa: lsys.KernelSigAction), align 16
				a2 = a1
				addr_stack @a1, frame.sa
				addr @t0, _sig_handler
				mem64[a1 + lsys.KernelSigAction.sa_handler] = t0
				t0 = 0
				t1 = 0
				if_arch x86
					mov @t0, lsys.SA_RESTORER
					lea @t1, [rel _sigreturn]
				elseif_arch aarch64
					mov @t0, 0
					mov @t1, 0
				end
				mem64[a1 + lsys.KernelSigAction.sa_flags] = t0
				mem64[a1 + lsys.KernelSigAction.sa_restorer] = t1
				t0 = 0
				mem64[a1 + lsys.KernelSigAction.sa_mask] = t0
				if_arch x86
					mov r10d, lsys.SIGSET_SIZE
				elseif_arch aarch64
					mov @a3, lsys.SIGSET_SIZE
				end
				sys_trap lsys.SYS_RT_SIGACTION
			end
			ret
		end

	sigaction_default:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0
			frame locals(sa: lsys.KernelSigAction), align 16
				addr_stack @a1, frame.sa
				t0 = 0
				mem64[a1 + lsys.KernelSigAction.sa_handler] = t0
				mem64[a1 + lsys.KernelSigAction.sa_flags] = t0
				mem64[a1 + lsys.KernelSigAction.sa_restorer] = t0
				mem64[a1 + lsys.KernelSigAction.sa_mask] = t0
				a2 = 0
				if_arch x86
					mov r10d, lsys.SIGSET_SIZE
				elseif_arch aarch64
					mov @a3, lsys.SIGSET_SIZE
				end
				sys_trap lsys.SYS_RT_SIGACTION
			end
			ret
		end

	sigaction_restore:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			a2 = 0
			if_arch x86
				mov r10d, lsys.SIGSET_SIZE
			elseif_arch aarch64
				mov @a3, lsys.SIGSET_SIZE
			end
			sys_trap lsys.SYS_RT_SIGACTION
			ret
		end

	unblock_and_raise:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			let res @ abi.ret0
			let sig @ abi.s0
			frame save abi.s0, locals(mask: u64), align 16
				sig:32 = a0:32
				t0:32 = sig:32
				t0 -= 1
				t1 = 0
				if t0 <u 64 then
					t1 = 1
					if_arch x86
						mov ecx, @t0:32
						shl @t1, cl
					elseif_arch aarch64
						lsl @t1, @t1, @t0
					end
				end
				mem64[stack + frame.mask] = t1

				a0 = lsys.SIG_UNBLOCK
				addr_stack @a1, frame.mask
				a2 = 0
				if_arch x86
					mov r10d, lsys.SIGSET_SIZE
				elseif_arch aarch64
					mov @a3, lsys.SIGSET_SIZE
				end
				sys_trap lsys.SYS_RT_SIGPROCMASK

				sys_trap lsys.SYS_GETPID
				a0 := res
				a1:32 = sig:32
				sys_trap lsys.SYS_KILL
			end
			ret
		end

	set_notify_fd:
		do
			let fd @ abi.arg0, p @ abi.t0
			addr @p, g_sig_pipe_w
			mem32[p] = fd:32
			ret
		end

	take_event_bits:
		do
			let p @ abi.t0, tmp @ abi.t1, st @ abi.arg2
			let res @ abi.ret0
			addr @p, g_sig_events
			if_arch x86
				xor @res:32, @res:32
				xchg dword [@p], @res:32
			elseif_arch aarch64
				.teb_loop:
				ldaxr @tmp:32, [@p]
				stlxr @st:32, wzr, [@p]
				cbnz @st:32, .teb_loop
				mov @res:32, @tmp:32
			end
			ret
		end

	or_event_bits:
		do
			let ev_bits @ abi.arg0, p @ abi.t0, tmp @ abi.t1, st @ abi.arg2
			addr @p, g_sig_events
			if_arch x86
				lock or dword [@p], @ev_bits:32
			elseif_arch aarch64
				.oeb_loop:
				ldaxr @tmp:32, [@p]
				orr @tmp:32, @tmp:32, @ev_bits:32
				stlxr @st:32, @tmp:32, [@p]
				cbnz @st:32, .oeb_loop
			end
			ret
		end

else

	// Non-Linux platforms: explicitly report unsupported functionality.

	is_supported:
		do
			let res @ abi.ret0
			res = 0
			ret
		end

	ioctl:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	pipe2:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	read_fd:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	write_fd:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	close_fd:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	sigaction_install:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	sigaction_default:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	sigaction_restore:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	unblock_and_raise:
		do
			let res @ abi.ret0
			movi @res, ERR_UNSUPPORTED
			ret
		end

	set_notify_fd:
		do
			ret
		end

	take_event_bits:
		do
			let res @ abi.ret0
			res = 0
			ret
		end

	or_event_bits:
		do
			ret
		end

end
end
