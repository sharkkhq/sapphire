// std/os/darwin_proc.asm — Layer 2: macOS Process Control & Pipe Ops (raw XNU syscalls)
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Mirrors std/os/linux_proc.asm core surface with Darwin XNU ABI normalization:
//   fork (normalizes Darwin ret1!=0 child flag -> ret0=0), execve, wait4, kill,
//   getppid, dup2, fcntl, pipe_create (stores Darwin (ret0,ret1) fd pair into fds[2]).

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

if_abi darwin

	SPAWN_IO_MERGE_STDERR = 1 << 0
	import "proc_types.asm" as types
	alias DetachedProc = types.DetachedProc
	alias DetachedSpawn = types.DetachedSpawn
	alias DETACHED_NOT_IN_JOB = types.DETACHED_NOT_IN_JOB
	alias DETACHED_IN_RESTRICTIVE_JOB = types.DETACHED_IN_RESTRICTIVE_JOB
	alias DETACHED_IN_BREAKAWAY_JOB = types.DETACHED_IN_BREAKAWAY_JOB
	alias DETACHED_STDIO_INHERIT = types.DETACHED_STDIO_INHERIT


	struct SpawnIoOpts, layout=c
		stdin_ptr:  ptr
		stdin_len:  usize
		stdout_buf: ptr
		stdout_cap: usize
		stderr_buf: ptr
		stderr_cap: usize
		stdout_len: usize
		stderr_len: usize
		exit_code:  i32
		flags:      u32
	end
	assert SpawnIoOpts.SIZE == 72

	struct _DarPollFd, layout=c
		fd:      i32
		events:  u16
		revents: u16
	end
	assert _DarPollFd.SIZE == 8

	_SYS_GETUID     = 24
	_SYS_GETEUID    = 25
	_SYS_GETEGID    = 43
	_SYS_SIGACTION  = 46
	_SYS_GETGID     = 47
	_SYS_GETRUSAGE  = 117
	_SYS_GETRLIMIT  = 194
	_SYS_SETRLIMIT  = 195
	_SYS_POLL       = 230
	_SIGPIPE        = 13
	_POLLIN         = 0x0001
	_POLLOUT        = 0x0004
	_POLLERR        = 0x0008
	_POLLHUP        = 0x0010
	_POLLNVAL       = 0x0020
	_ENOSYS = 78

	_EAGAIN         = 35
	_F_SETNOSIGPIPE = 73

	contract fork
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract execve
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract wait4
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.ret1, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract kill
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract getppid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function getpid(): i64
	contract getpid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function getuid(): i64
	contract getuid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function geteuid(): i64
	contract geteuid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function getgid(): i64
	contract getgid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function getegid(): i64
	contract getegid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function get_ids(out_buf: *u64): i64
	contract get_ids
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function sigpipe_set(ignore: i64): i64
	contract sigpipe_set
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function getrusage(who: i64, out_buf: *u8): i64
	contract getrusage
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function rlimit_op(res: i64, is_set: i64, lim_buf: *u64): i64
	contract rlimit_op
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract dup2
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract fcntl
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function detached_query(out: *DetachedProc): i64
	contract detached_query
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.t0, abi.ret1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function detached_close(out: *DetachedProc): i64
	contract detached_close
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// Darwin's current raw-syscall facade does not implement fork exec-error
	// handshaking; report ENOSYS rather than promising a detach that is not true.
	// hydro: function spawn_detached(opts: *const DetachedSpawn, out: *DetachedProc): i64
	contract spawn_detached
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers flags
		stack_max 0
		stack_net 0
	end

	contract pipe_create
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.ret1, abi.arg4, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function setsid(): i32
	contract setsid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function spawn_capture(exe_path: *const u8, argv: **const u8, envp: **const u8, out_buf: *u8, cap: usize, out_wstatus: *i32): isize
	contract spawn_capture
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 416
		stack_net 0
	end

	// hydro: function spawn_io(exe_path: *const u8, argv: *const u64, envp: *const u64, opts: *SpawnIoOpts): i64
	contract spawn_io
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 640
		stack_net 0
	end

	contract find_on_path
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 288
		stack_net 0
	end

	region text, align=16

	detached_query:
		do
			let out @ abi.arg0, res @ abi.ret0, z @ abi.t0
			z = 0
			if out == 0 then
				res = -dar.EINVAL
				ret
			end
			mem64[out + DetachedProc.handle] = z
			mem64[out + DetachedProc.pid] = z
			mem64[out + DetachedProc.session] = z
			z:32 = DETACHED_NOT_IN_JOB
			mem32[out + DetachedProc.status] = z:32
			mem32[out + DetachedProc.exit_code] = z:32
			mem64[out + DetachedProc.reserved0] = z
			mem64[out + DetachedProc.reserved1] = z
			res = 0
			ret
		end

	detached_close:
		do
			let out @ abi.arg0, res @ abi.ret0, z @ abi.t0
			if out == 0 then
				res = -dar.EINVAL
				ret
			end
			z = 0
			mem64[out + DetachedProc.handle] = z
			res = 0
			ret
		end

	spawn_detached:
		do
			let res @ abi.ret0
			res = -_ENOSYS
			ret
		end


	if_arch aarch64

		// fork() -> x0 = 0 in child, child_pid (>0) in parent, or -errno on error
		// XNU SYS_FORK returns (x0=pid, x1=1) in child and (x0=child_pid, x1=0) in parent!
		align 4
		fork:
			mov x16, dar.SYS_FORK
			svc 0x80
			b.cs .err
			cmp x1, 0
			csel x0, xzr, x0, ne                // child gets 0, parent gets child_pid
			ret
		.err:
			neg x0, x0
			ret

			// execve(x0=path, x1=argv, x2=envp) -> only returns on error (-errno)
			align 4
		execve:
			mov x16, dar.SYS_EXECVE
			svc 0x80
			neg x0, x0
			ret

			// wait4(x0=pid, x1=wstatus_ptr, x2=options, x3=rusage_ptr) -> x0=pid or -errno (retries EINTR)
			align 4
		wait4:
			mov x9, x0
			mov x10, x1
		.w4_retry:
			mov x0, x9
			mov x1, x10
			mov x16, dar.SYS_WAIT4
			svc 0x80
			b.cs .w4_chk
			ret
		.w4_chk:
			cmp x0, dar.EINTR
			b.eq .w4_retry
			neg x0, x0
			ret

			// kill(x0=pid, x1=sig) -> x0=0 or -errno
			align 4
		kill:
			mov x16, dar.SYS_KILL
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// getppid() -> x0=parent_pid
			align 4
		getppid:
			mov x16, dar.SYS_GETPPID
			svc 0x80
			ret

			// getpid() -> x0=current_pid
			align 4
		getpid:
			mov x16, dar.SYS_GETPID
			svc 0x80
			ret

			// getuid() -> x0=real_uid
			align 4
		getuid:
			mov x16, _SYS_GETUID
			svc 0x80
			ret

			// geteuid() -> x0=effective_uid
			align 4
		geteuid:
			mov x16, _SYS_GETEUID
			svc 0x80
			ret

			// getgid() -> x0=real_gid
			align 4
		getgid:
			mov x16, _SYS_GETGID
			svc 0x80
			ret

			// getegid() -> x0=effective_gid
			align 4
		getegid:
			mov x16, _SYS_GETEGID
			svc 0x80
			ret

			// get_ids(x0=out_buf: *u64) -> x0=0 (writes [uid, euid, gid, egid, ppid])
			align 4
		get_ids:
			mov x9, x0
			mov x16, _SYS_GETUID
			svc 0x80
			str x0, [x9, 0]
			mov x16, _SYS_GETEUID
			svc 0x80
			str x0, [x9, 8]
			mov x16, _SYS_GETGID
			svc 0x80
			str x0, [x9, 16]
			mov x16, _SYS_GETEGID
			svc 0x80
			str x0, [x9, 24]
			mov x16, dar.SYS_GETPPID
			svc 0x80
			str x0, [x9, 32]
			mov x0, 0
			ret

			// sigpipe_set(x0=ignore: i64) -> x0=0 or -errno
			align 4
		sigpipe_set:
			frame locals(act: u8[32]), align 16
				cmp x0, 0
				cset x9, ne
				str x9, [sp, frame.act + 0]
				str xzr, [sp, frame.act + 8]
				str xzr, [sp, frame.act + 16]
				str xzr, [sp, frame.act + 24]
				mov x0, _SIGPIPE
				add x1, sp, frame.act
				mov x2, 0
				mov x16, _SYS_SIGACTION
				svc 0x80
				b.cc .sp_ok
				neg x0, x0
			.sp_ok:
			end
			ret

			// getrusage(x0=who, x1=out_buf) -> x0=0 or -errno
			align 4
		getrusage:
			mov x16, _SYS_GETRUSAGE
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// rlimit_op(x0=res, x1=is_set, x2=lim_buf) -> x0=0 or -errno
			align 4
		rlimit_op:
			cmp x1, 0
			mov x1, x2
			mov x16, _SYS_GETRLIMIT
			b.eq .rl_call
			mov x16, _SYS_SETRLIMIT
		.rl_call:
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// dup2(x0=oldfd, x1=newfd) -> x0=newfd or -errno
			align 4
		dup2:
			mov x16, dar.SYS_DUP2
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// fcntl(x0=fd, x1=cmd, x2=arg) -> x0=val or -errno
			align 4
		fcntl:
			mov x16, dar.SYS_FCNTL
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// pipe_create(x0=i32[2]* fds_out) -> x0=0 or -errno
			// XNU SYS_PIPE returns (x0=read_fd, x1=write_fd) directly in registers!
			align 4
		pipe_create:
			mov x9, x0
			mov x16, dar.SYS_PIPE
			svc 0x80
			b.cs .err
			str w0, [x9, 0]
			str w1, [x9, 4]
			mov x0, 0
			ret
		.err:
			neg x0, x0
			ret

			// setsid() -> x0=sid (>0) or -errno
			align 4
		setsid:
			mov x16, dar.SYS_SETSID
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// spawn_capture(x0=exe_path, x1=argv, x2=envp, x3=out_buf, x4=cap, x5=out_wstatus) -> x0=bytes_captured or -errno
			// Forks a child via XNU SYS_FORK, redirects child stdout to pipe and stderr to /dev/null,
			// execs exe_path, captures up to cap bytes into out_buf while draining excess output to prevent
			// pipe deadlock, reaps child via SYS_WAIT4, and optionally writes raw wait status to *out_wstatus.
			align 4
		spawn_capture:
			cmp x4, 0
			b.ge .sc_cap_ok
			mov x0, -dar.EINVAL
			ret
		.sc_cap_ok:
			frame save x19, x20, x21, x22, x23, x24, locals(exe_p: u64, argv_p: u64, envp_p: u64, wstat_out_p: u64, wstat: i32, drain: u8[256]), align 16
				str x0, [sp, frame.exe_p]
				str x1, [sp, frame.argv_p]
				str x2, [sp, frame.envp_p]
				mov x19, x3                     // buf_s
				mov x20, x4                     // cap_s
				str x5, [sp, frame.wstat_out_p]

				// Create pipe: XNU SYS_PIPE returns (x0=read_fd, x1=write_fd)
				mov x16, dar.SYS_PIPE
				svc 0x80
				b.cs .sc_pipe_err
				mov x22, x0                     // pipe_r
				mov x21, x1                     // pipe_w (later total)

				// Fork: XNU SYS_FORK returns (x0=pid, x1=1) in child, (x0=child_pid, x1=0) in parent
				mov x16, dar.SYS_FORK
				svc 0x80
				b.cs .sc_fork_err
				cbnz x1, .sc_child

				// ---- Parent process ----
				mov x23, x0                     // child pid
				mov x0, x21
				mov x16, dar.SYS_CLOSE
				svc 0x80

				mov x21, 0                      // total
				mov x24, 0                      // read_err

			.sc_rd_lp:
				cmp x21, x20
				b.hs .sc_drain_chk
				mov x0, x22
				add x1, x19, x21
				sub x2, x20, x21
				mov x16, dar.SYS_READ
				svc 0x80
				b.cs .sc_rd_err
				cbz x0, .sc_close_r
				add x21, x21, x0
				b .sc_rd_lp
			.sc_rd_err:
				cmp x0, dar.EINTR
				b.eq .sc_rd_lp
				neg x24, x0
				b .sc_close_r

			.sc_drain_chk:
				cbnz x24, .sc_close_r
			.sc_drain_lp:
				mov x0, x22
				add x1, sp, frame.drain
				mov x2, 256
				mov x16, dar.SYS_READ
				svc 0x80
				b.cs .sc_dr_err
				cbz x0, .sc_close_r
				b .sc_drain_lp
			.sc_dr_err:
				cmp x0, dar.EINTR
				b.eq .sc_drain_lp
				neg x24, x0

			.sc_close_r:
				mov x0, x22
				mov x16, dar.SYS_CLOSE
				svc 0x80

				// Reap child via SYS_WAIT4(pid, &wstat, 0, 0), retrying EINTR
				str wzr, [sp, frame.wstat]
			.sc_wait_lp:
				mov x0, x23
				add x1, sp, frame.wstat
				mov x2, 0
				mov x3, 0
				mov x16, dar.SYS_WAIT4
				svc 0x80
				b.cs .sc_wait_err
				ldr x9, [sp, frame.wstat_out_p]
				cbz x9, .sc_ret_ok
				ldr w10, [sp, frame.wstat]
				str w10, [x9]
				b .sc_ret_ok
			.sc_wait_err:
				cmp x0, dar.EINTR
				b.eq .sc_wait_lp
				neg x0, x0
				cbz x24, .sc_done
				mov x0, x24
				b .sc_done
			.sc_ret_ok:
				cbnz x24, .sc_ret_rerr
				mov x0, x21
				b .sc_done
			.sc_ret_rerr:
				mov x0, x24
				b .sc_done

			.sc_child:
				// ---- Child process ----
				mov x0, x22
				mov x16, dar.SYS_CLOSE
				svc 0x80

				// Redirect STDOUT (fd 1) to pipe_w (x21)
				cmp x21, dar.STDOUT
				b.eq .sc_ch_stderr
				mov x0, x21
				mov x1, dar.STDOUT
				mov x16, dar.SYS_DUP2
				svc 0x80
				b.cs .sc_ch_exit127
				mov x0, x21
				mov x16, dar.SYS_CLOSE
				svc 0x80

			.sc_ch_stderr:
				// Redirect STDERR (fd 2) to /dev/null
				mov x0, dar.AT_FDCWD
				adr x1, _dsc_dev_null
				movi x2, dar.O_WRONLY | dar.O_CLOEXEC
				mov x3, 0
				mov x16, dar.SYS_OPENAT
				svc 0x80
				b.cs .sc_ch_exec
				mov x22, x0
				cmp x22, dar.STDERR
				b.ne .sc_ch_dup_err
				mov x0, dar.STDERR
				mov x1, dar.F_SETFD
				mov x2, 0
				mov x16, dar.SYS_FCNTL
				svc 0x80
				b .sc_ch_exec
			.sc_ch_dup_err:
				mov x0, x22
				mov x1, dar.STDERR
				mov x16, dar.SYS_DUP2
				svc 0x80
				mov x0, x22
				mov x16, dar.SYS_CLOSE
				svc 0x80

			.sc_ch_exec:
				ldr x0, [sp, frame.exe_p]
				ldr x1, [sp, frame.argv_p]
				ldr x2, [sp, frame.envp_p]
				mov x16, dar.SYS_EXECVE
				svc 0x80
			.sc_ch_exit127:
				mov x0, 127
				mov x16, dar.SYS_EXIT
				svc 0x80

			.sc_fork_err:
				neg x24, x0
				mov x0, x22
				mov x16, dar.SYS_CLOSE
				svc 0x80
				mov x0, x21
				mov x16, dar.SYS_CLOSE
				svc 0x80
				mov x0, x24
				b .sc_done
			.sc_pipe_err:
				neg x0, x0
			.sc_done:
			end
			ret
		_dsc_dev_null:
			byte "/dev/null", 0

			// find_on_path(x0=name_cstr, x1=envp, x2=dst_buf, x3=cap) -> x0=len (> 0 && < cap) or 0
			// Resolves executable on POSIX PATH (or directly when name_cstr contains '/').
			// Empty PATH components (leading ':', trailing ':', or '::') map to '.' per POSIX.
			// Rejects directories/non-regular files via SYS_STAT64 (S_IFREG) and checks X_OK via SYS_ACCESS.
			align 4
		find_on_path:
			cbz x2, .pfp_early0
			cbz x3, .pfp_early0
			strb wzr, [x2]
			cmp x3, 1
			b.ls .pfp_early0
			cbz x0, .pfp_early0

			frame save x19, x20, x21, x22, x23, x24, x25, x26, locals(st: u8[dar.STAT64_SIZE]), align 16
				mov x19, x0                     // name_cstr
				mov x20, x1                     // envp
				mov x21, x2                     // dst_buf
				mov x22, x3                     // cap

				// Compute name_len (x23) and detect '/' (w24)
				mov x23, 0
				mov w24, 0
			.pfp_len_lp:
				ldrb w9, [x19, x23]
				cbz w9, .pfp_len_done
				cmp w9, '/'
				b.ne .pfp_len_nx
				mov w24, 1
			.pfp_len_nx:
				add x23, x23, 1
				b .pfp_len_lp
			.pfp_len_done:
				cbz x23, .pfp_fail

				cbz w24, .pfp_search_path

				// Slash-containing name: check directly without searching PATH
				add x9, x23, 1
				cmp x9, x22
				b.hi .pfp_fail

				mov x0, x19
				add x1, sp, frame.st
				mov x16, dar.SYS_STAT64
				svc 0x80
				b.cs .pfp_fail
				ldrh w9, [sp, frame.st + dar.STAT64_OFF_MODE]
				and w9, w9, dar.S_IFMT
				cmp w9, dar.S_IFREG
				b.ne .pfp_fail

				mov x0, x19
				mov x1, 1                       // X_OK
				mov x16, dar.SYS_ACCESS
				svc 0x80
				b.cs .pfp_fail

				mov x9, 0
			.pfp_cp_direct:
				cmp x9, x23
				b.hs .pfp_cp_direct_done
				ldrb w10, [x19, x9]
				strb w10, [x21, x9]
				add x9, x9, 1
				b .pfp_cp_direct
			.pfp_cp_direct_done:
				strb wzr, [x21, x23]
				mov x0, x23
				b .pfp_done

			.pfp_search_path:
				// Scan envp for "PATH="
				cbz x20, .pfp_fail
				mov x24, 0                      // path_cur
			.pfp_env_lp:
				ldr x9, [x20], 8
				cbz x9, .pfp_env_done
				ldrb w10, [x9, 0]
				cmp w10, 'P'
				b.ne .pfp_env_lp
				ldrb w10, [x9, 1]
				cmp w10, 'A'
				b.ne .pfp_env_lp
				ldrb w10, [x9, 2]
				cmp w10, 'T'
				b.ne .pfp_env_lp
				ldrb w10, [x9, 3]
				cmp w10, 'H'
				b.ne .pfp_env_lp
				ldrb w10, [x9, 4]
				cmp w10, '='
				b.ne .pfp_env_lp
				add x24, x9, 5
			.pfp_env_done:
				cbz x24, .pfp_fail
				ldrb w9, [x24]
				cbz w9, .pfp_fail

			.pfp_comp_lp:
				// Scan component end -> x25 = end_p, w26 = delim (0 or ':')
				mov x25, x24
			.pfp_scan_c:
				ldrb w26, [x25]
				cbz w26, .pfp_scan_done
				cmp w26, ':'
				b.eq .pfp_scan_done
				add x25, x25, 1
				b .pfp_scan_c
			.pfp_scan_done:
				sub x9, x25, x24                // dir_len
				cbnz x9, .pfp_nonempty_dir

				// Empty PATH component -> "./<name>"
				add x12, x23, 2                 // cand_len
				add x13, x12, 1
				cmp x13, x22
				b.hi .pfp_next_comp
				mov w10, '.'
				strb w10, [x21, 0]
				mov w10, '/'
				strb w10, [x21, 1]
				mov x10, 0
			.pfp_cp_dot:
				cmp x10, x23
				b.hs .pfp_cp_dot_done
				ldrb w11, [x19, x10]
				add x14, x10, 2
				strb w11, [x21, x14]
				add x10, x10, 1
				b .pfp_cp_dot
			.pfp_cp_dot_done:
				strb wzr, [x21, x12]
				b .pfp_probe

			.pfp_nonempty_dir:
				// Non-empty component -> "<dir>/<name>" (avoid double '/')
				mov x11, 1                      // need_slash
				sub x10, x9, 1
				ldrb w14, [x24, x10]
				cmp w14, '/'
				b.ne .pfp_calc_len
				mov x11, 0
			.pfp_calc_len:
				add x12, x9, x11
				add x12, x12, x23               // cand_len
				add x13, x12, 1
				cmp x13, x22
				b.hi .pfp_next_comp

				mov x10, 0
			.pfp_cp_dir:
				cmp x10, x9
				b.hs .pfp_cp_dir_done
				ldrb w14, [x24, x10]
				strb w14, [x21, x10]
				add x10, x10, 1
				b .pfp_cp_dir
			.pfp_cp_dir_done:
				cbz x11, .pfp_cp_nm_init
				mov w14, '/'
				strb w14, [x21, x10]
				add x10, x10, 1
			.pfp_cp_nm_init:
				mov x14, 0
			.pfp_cp_nm:
				cmp x14, x23
				b.hs .pfp_cp_nm_done
				ldrb w15, [x19, x14]
				strb w15, [x21, x10]
				add x10, x10, 1
				add x14, x14, 1
				b .pfp_cp_nm
			.pfp_cp_nm_done:
				strb wzr, [x21, x10]

			.pfp_probe:
				// x12 holds cand_len (preserved across syscalls? No — save in x9? Actually save in stack or x20 since envp no longer needed!)
				mov x20, x12                    // cand_len (callee-saved)
				mov x0, x21
				add x1, sp, frame.st
				mov x16, dar.SYS_STAT64
				svc 0x80
				b.cs .pfp_next_comp
				ldrh w9, [sp, frame.st + dar.STAT64_OFF_MODE]
				and w9, w9, dar.S_IFMT
				cmp w9, dar.S_IFREG
				b.ne .pfp_next_comp

				mov x0, x21
				mov x1, 1                       // X_OK
				mov x16, dar.SYS_ACCESS
				svc 0x80
				b.cs .pfp_next_comp

				mov x0, x20
				b .pfp_done

			.pfp_next_comp:
				cbz w26, .pfp_fail
				add x24, x25, 1
				b .pfp_comp_lp

			.pfp_fail:
				strb wzr, [x21]
				mov x0, 0
			.pfp_done:
			end
			ret

		.pfp_early0:
			mov x0, 0
			ret

		elseif_arch x86_64

			// fork() -> rax = 0 in child, child_pid (>0) in parent, or -errno on error
			// XNU SYS_FORK returns (rax=pid, rdx=1) in child and (rax=child_pid, rdx=0) in parent!
			align 16
		fork:
			mov eax, 0x2000000 | dar.SYS_FORK
			syscall
			jc .err
			test rdx, rdx
			jz .parent
			xor eax, eax
		.parent:
			ret
		.err:
			neg rax
			ret

			// execve(rdi=path, rsi=argv, rdx=envp) -> only returns on error (-errno)
			align 16
		execve:
			mov eax, 0x2000000 | dar.SYS_EXECVE
			syscall
			neg rax
			ret

			// wait4(rdi=pid, rsi=wstatus_ptr, rdx=options, rcx=rusage_ptr) -> rax=pid or -errno (retries EINTR)
			align 16
		wait4:
			mov r10, rcx
			mov r8, rdi
			mov r9, rdx
		.w4_retry:
			mov rdi, r8
			mov rdx, r9
			mov eax, 0x2000000 | dar.SYS_WAIT4
			syscall
			jnc .w4_ok
			cmp rax, dar.EINTR
			je .w4_retry
			neg rax
		.w4_ok:
			ret

			// kill(rdi=pid, rsi=sig) -> rax=0 or -errno
			align 16
		kill:
			mov eax, 0x2000000 | dar.SYS_KILL
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// getppid() -> rax=parent_pid
			align 16
		getppid:
			mov eax, 0x2000000 | dar.SYS_GETPPID
			syscall
			ret

			// getpid() -> rax=current_pid
			align 16
		getpid:
			mov eax, 0x2000000 | dar.SYS_GETPID
			syscall
			ret

			// getuid() -> rax=real_uid
			align 16
		getuid:
			mov eax, 0x2000000 | _SYS_GETUID
			syscall
			ret

			// geteuid() -> rax=effective_uid
			align 16
		geteuid:
			mov eax, 0x2000000 | _SYS_GETEUID
			syscall
			ret

			// getgid() -> rax=real_gid
			align 16
		getgid:
			mov eax, 0x2000000 | _SYS_GETGID
			syscall
			ret

			// getegid() -> rax=effective_gid
			align 16
		getegid:
			mov eax, 0x2000000 | _SYS_GETEGID
			syscall
			ret

			// get_ids(rdi=out_buf: *u64) -> rax=0 (writes [uid, euid, gid, egid, ppid])
			align 16
		get_ids:
			mov eax, 0x2000000 | _SYS_GETUID
			syscall
			mov qword [rdi + 0], rax
			mov eax, 0x2000000 | _SYS_GETEUID
			syscall
			mov qword [rdi + 8], rax
			mov eax, 0x2000000 | _SYS_GETGID
			syscall
			mov qword [rdi + 16], rax
			mov eax, 0x2000000 | _SYS_GETEGID
			syscall
			mov qword [rdi + 24], rax
			mov eax, 0x2000000 | dar.SYS_GETPPID
			syscall
			mov qword [rdi + 32], rax
			xor eax, eax
			ret

			// sigpipe_set(rdi=ignore: i64) -> rax=0 or -errno
			align 16
		sigpipe_set:
			frame locals(act: u8[32]), align 16
				xor eax, eax
				test rdi, rdi
				setne al
				mov qword [rsp + frame.act + 0], rax
				mov qword [rsp + frame.act + 8], 0
				mov qword [rsp + frame.act + 16], 0
				mov qword [rsp + frame.act + 24], 0
				mov edi, _SIGPIPE
				lea rsi, [rsp + frame.act]
				xor edx, edx
				mov eax, 0x2000000 | _SYS_SIGACTION
				syscall
				jnc .sp_ok
				neg rax
			.sp_ok:
			end
			ret

			// getrusage(rdi=who, rsi=out_buf) -> rax=0 or -errno
			align 16
		getrusage:
			mov eax, 0x2000000 | _SYS_GETRUSAGE
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// rlimit_op(rdi=res, rsi=is_set, rdx=lim_buf) -> rax=0 or -errno
			align 16
		rlimit_op:
			test rsi, rsi
			mov rsi, rdx
			mov eax, 0x2000000 | _SYS_GETRLIMIT
			jz .rl_call
			mov eax, 0x2000000 | _SYS_SETRLIMIT
		.rl_call:
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// dup2(rdi=oldfd, rsi=newfd) -> rax=newfd or -errno
			align 16
		dup2:
			mov eax, 0x2000000 | dar.SYS_DUP2
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// fcntl(rdi=fd, rsi=cmd, rdx=arg) -> rax=val or -errno
			align 16
		fcntl:
			mov eax, 0x2000000 | dar.SYS_FCNTL
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// pipe_create(rdi=i32[2]* fds_out) -> rax=0 or -errno
			// XNU SYS_PIPE returns (rax=read_fd, rdx=write_fd) directly in registers!
			align 16
		pipe_create:
			mov r8, rdi
			mov eax, 0x2000000 | dar.SYS_PIPE
			syscall
			jc .err
			mov [r8], eax
			mov [r8 + 4], edx
			xor eax, eax
			ret
		.err:
			neg rax
			ret

			// setsid() -> rax=sid (>0) or -errno
			align 16
		setsid:
			mov eax, 0x2000000 | dar.SYS_SETSID
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// spawn_capture(rdi=exe_path, rsi=argv, rdx=envp, rcx=out_buf, r8=cap, r9=out_wstatus) -> rax=bytes_captured or -errno
			align 16
		spawn_capture:
			test r8, r8
			jns .sc_cap_ok
			mov rax, -dar.EINVAL
			ret
		.sc_cap_ok:
			frame save rbx, r12, r13, r14, locals(exe_p: u64, argv_p: u64, envp_p: u64, wstat_out_p: u64, child_pid: u64, read_err: i64, wstat: i32, drain: u8[256]), align 16
				mov [rsp + frame.exe_p], rdi
				mov [rsp + frame.argv_p], rsi
				mov [rsp + frame.envp_p], rdx
				mov rbx, rcx                    // buf_s
				mov r12, r8                     // cap_s
				mov [rsp + frame.wstat_out_p], r9

				// Create pipe: XNU SYS_PIPE returns (rax=read_fd, rdx=write_fd)
				mov eax, 0x2000000 | dar.SYS_PIPE
				syscall
				jc .sc_pipe_err
				mov r13, rax                    // pipe_r
				mov r14, rdx                    // pipe_w (later total)

				// Fork: XNU SYS_FORK returns (rax=pid, rdx=1) in child, (rax=child_pid, rdx=0) in parent
				mov eax, 0x2000000 | dar.SYS_FORK
				syscall
				jc .sc_fork_err
				test rdx, rdx
				jnz .sc_child

				// ---- Parent process ----
				mov [rsp + frame.child_pid], rax
				mov rdi, r14
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall

				xor r14d, r14d                  // total
				mov qword [rsp + frame.read_err], 0

			.sc_rd_lp:
				cmp r14, r12
				jae .sc_drain_chk
				mov rdi, r13
				lea rsi, [rbx + r14]
				mov rdx, r12
				sub rdx, r14
				mov eax, 0x2000000 | dar.SYS_READ
				syscall
				jc .sc_rd_err
				test rax, rax
				jz .sc_close_r
				add r14, rax
				jmp .sc_rd_lp
			.sc_rd_err:
				cmp rax, dar.EINTR
				je .sc_rd_lp
				neg rax
				mov [rsp + frame.read_err], rax
				jmp .sc_close_r

			.sc_drain_chk:
				cmp qword [rsp + frame.read_err], 0
				jne .sc_close_r
			.sc_drain_lp:
				mov rdi, r13
				lea rsi, [rsp + frame.drain]
				mov edx, 256
				mov eax, 0x2000000 | dar.SYS_READ
				syscall
				jc .sc_dr_err
				test rax, rax
				jz .sc_close_r
				jmp .sc_drain_lp
			.sc_dr_err:
				cmp rax, dar.EINTR
				je .sc_drain_lp
				neg rax
				mov [rsp + frame.read_err], rax

			.sc_close_r:
				mov rdi, r13
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall

				// Reap child via SYS_WAIT4(pid, &wstat, 0, 0), retrying EINTR
				mov dword [rsp + frame.wstat], 0
			.sc_wait_lp:
				mov rdi, [rsp + frame.child_pid]
				lea rsi, [rsp + frame.wstat]
				xor edx, edx
				xor r10d, r10d
				mov eax, 0x2000000 | dar.SYS_WAIT4
				syscall
				jc .sc_wait_err
				mov r8, [rsp + frame.wstat_out_p]
				test r8, r8
				jz .sc_ret_ok
				mov eax, [rsp + frame.wstat]
				mov [r8], eax
				jmp .sc_ret_ok
			.sc_wait_err:
				cmp rax, dar.EINTR
				je .sc_wait_lp
				neg rax
				mov r8, [rsp + frame.read_err]
				test r8, r8
				jz .sc_done
				mov rax, r8
				jmp .sc_done
			.sc_ret_ok:
				mov rax, [rsp + frame.read_err]
				test rax, rax
				jnz .sc_done
				mov rax, r14
				jmp .sc_done

			.sc_child:
				// ---- Child process ----
				mov rdi, r13
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall

				cmp r14, dar.STDOUT
				je .sc_ch_stderr
				mov rdi, r14
				mov esi, dar.STDOUT
				mov eax, 0x2000000 | dar.SYS_DUP2
				syscall
				jc .sc_ch_exit127
				mov rdi, r14
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall

			.sc_ch_stderr:
				mov rdi, dar.AT_FDCWD
				lea rsi, [rel _dsc_dev_null]
				mov edx, dar.O_WRONLY | dar.O_CLOEXEC
				xor r10d, r10d
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .sc_ch_exec
				mov r13, rax
				cmp r13, dar.STDERR
				jne .sc_ch_dup_err
				mov edi, dar.STDERR
				mov esi, dar.F_SETFD
				xor edx, edx
				mov eax, 0x2000000 | dar.SYS_FCNTL
				syscall
				jmp .sc_ch_exec
			.sc_ch_dup_err:
				mov rdi, r13
				mov esi, dar.STDERR
				mov eax, 0x2000000 | dar.SYS_DUP2
				syscall
				mov rdi, r13
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall

			.sc_ch_exec:
				mov rdi, [rsp + frame.exe_p]
				mov rsi, [rsp + frame.argv_p]
				mov rdx, [rsp + frame.envp_p]
				mov eax, 0x2000000 | dar.SYS_EXECVE
				syscall
			.sc_ch_exit127:
				mov edi, 127
				mov eax, 0x2000000 | dar.SYS_EXIT
				syscall

			.sc_fork_err:
				neg rax
				mov [rsp + frame.read_err], rax
				mov rdi, r13
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				mov rdi, r14
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				mov rax, [rsp + frame.read_err]
				jmp .sc_done
			.sc_pipe_err:
				neg rax
			.sc_done:
			end
			ret
		_dsc_dev_null:
			byte "/dev/null", 0

			// find_on_path(rdi=name_cstr, rsi=envp, rdx=dst_buf, rcx=cap) -> rax=len (> 0 && < cap) or 0
			align 16
		find_on_path:
			test rdx, rdx
			jz .pfp_early0
			test rcx, rcx
			jz .pfp_early0
			mov byte [rdx], 0
			cmp rcx, 1
			jbe .pfp_early0
			test rdi, rdi
			jz .pfp_early0

			frame save rbx, r12, r13, r14, locals(envp_p: u64, name_len: u64, end_p: u64, delim: u64, cand_len: u64, st: u8[dar.STAT64_SIZE]), align 16
				mov rbx, rdi                    // name_cstr
				mov [rsp + frame.envp_p], rsi
				mov r12, rdx                    // dst_buf
				mov r13, rcx                    // cap

				// Compute name_len (rcx) and detect '/' (r8d)
				xor ecx, ecx
				xor r8d, r8d
			.pfp_len_lp:
				mov al, [rbx + rcx]
				test al, al
				jz .pfp_len_done
				cmp al, '/'
				jne .pfp_len_nx
				mov r8d, 1
			.pfp_len_nx:
				add rcx, 1
				jmp .pfp_len_lp
			.pfp_len_done:
				test rcx, rcx
				jz .pfp_fail
				mov [rsp + frame.name_len], rcx

				test r8d, r8d
				jz .pfp_search_path

				// Slash-containing name: check directly without searching PATH
				lea rax, [rcx + 1]
				cmp rax, r13
				ja .pfp_fail

				mov rdi, rbx
				lea rsi, [rsp + frame.st]
				mov eax, 0x2000000 | dar.SYS_STAT64
				syscall
				jc .pfp_fail
				movzx eax, word [rsp + frame.st + dar.STAT64_OFF_MODE]
				and eax, dar.S_IFMT
				cmp eax, dar.S_IFREG
				jne .pfp_fail

				mov rdi, rbx
				mov esi, 1                      // X_OK
				mov eax, 0x2000000 | dar.SYS_ACCESS
				syscall
				jc .pfp_fail

				mov rcx, [rsp + frame.name_len]
				xor edx, edx
			.pfp_cp_direct:
				cmp rdx, rcx
				jae .pfp_cp_direct_done
				mov al, [rbx + rdx]
				mov [r12 + rdx], al
				add rdx, 1
				jmp .pfp_cp_direct
			.pfp_cp_direct_done:
				mov byte [r12 + rcx], 0
				mov rax, rcx
				jmp .pfp_done

			.pfp_search_path:
				mov rsi, [rsp + frame.envp_p]
				test rsi, rsi
				jz .pfp_fail
				xor r14d, r14d                  // path_cur
			.pfp_env_lp:
				mov rax, [rsi]
				add rsi, 8
				test rax, rax
				jz .pfp_env_done
				cmp byte [rax + 0], 'P'
				jne .pfp_env_lp
				cmp byte [rax + 1], 'A'
				jne .pfp_env_lp
				cmp byte [rax + 2], 'T'
				jne .pfp_env_lp
				cmp byte [rax + 3], 'H'
				jne .pfp_env_lp
				cmp byte [rax + 4], '='
				jne .pfp_env_lp
				lea r14, [rax + 5]
			.pfp_env_done:
				test r14, r14
				jz .pfp_fail
				cmp byte [r14], 0
				je .pfp_fail

			.pfp_comp_lp:
				mov r8, r14
			.pfp_scan_c:
				movzx eax, byte [r8]
				test eax, eax
				jz .pfp_scan_done
				cmp eax, ':'
				je .pfp_scan_done
				add r8, 1
				jmp .pfp_scan_c
			.pfp_scan_done:
				mov [rsp + frame.end_p], r8
				mov [rsp + frame.delim], rax
				mov r9, r8
				sub r9, r14                     // dir_len
				mov rcx, [rsp + frame.name_len]
				test r9, r9
				jnz .pfp_nonempty_dir

				// Empty PATH component -> "./<name>"
				lea r10, [rcx + 2]              // cand_len
				lea rax, [r10 + 1]
				cmp rax, r13
				ja .pfp_next_comp
				mov byte [r12 + 0], '.'
				mov byte [r12 + 1], '/'
				xor edx, edx
			.pfp_cp_dot:
				cmp rdx, rcx
				jae .pfp_cp_dot_done
				mov al, [rbx + rdx]
				mov [r12 + rdx + 2], al
				add rdx, 1
				jmp .pfp_cp_dot
			.pfp_cp_dot_done:
				mov byte [r12 + r10], 0
				mov [rsp + frame.cand_len], r10
				jmp .pfp_probe

			.pfp_nonempty_dir:
				mov r11d, 1                     // need_slash
				cmp byte [r14 + r9 - 1], '/'
				jne .pfp_calc_len
				xor r11d, r11d
			.pfp_calc_len:
				lea r10, [r9 + r11]
				add r10, rcx                    // cand_len
				lea rax, [r10 + 1]
				cmp rax, r13
				ja .pfp_next_comp

				xor edx, edx
			.pfp_cp_dir:
				cmp rdx, r9
				jae .pfp_cp_dir_done
				mov al, [r14 + rdx]
				mov [r12 + rdx], al
				add rdx, 1
				jmp .pfp_cp_dir
			.pfp_cp_dir_done:
				test r11, r11
				jz .pfp_cp_nm_init
				mov byte [r12 + rdx], '/'
				add rdx, 1
			.pfp_cp_nm_init:
				xor r8d, r8d
			.pfp_cp_nm:
				cmp r8, rcx
				jae .pfp_cp_nm_done
				mov al, [rbx + r8]
				mov [r12 + rdx], al
				add rdx, 1
				add r8, 1
				jmp .pfp_cp_nm
			.pfp_cp_nm_done:
				mov byte [r12 + rdx], 0
				mov [rsp + frame.cand_len], r10

			.pfp_probe:
				mov rdi, r12
				lea rsi, [rsp + frame.st]
				mov eax, 0x2000000 | dar.SYS_STAT64
				syscall
				jc .pfp_next_comp
				movzx eax, word [rsp + frame.st + dar.STAT64_OFF_MODE]
				and eax, dar.S_IFMT
				cmp eax, dar.S_IFREG
				jne .pfp_next_comp

				mov rdi, r12
				mov esi, 1                      // X_OK
				mov eax, 0x2000000 | dar.SYS_ACCESS
				syscall
				jc .pfp_next_comp

				mov rax, [rsp + frame.cand_len]
				jmp .pfp_done

			.pfp_next_comp:
				cmp qword [rsp + frame.delim], 0
				je .pfp_fail
				mov r14, [rsp + frame.end_p]
				add r14, 1
				jmp .pfp_comp_lp

			.pfp_fail:
				mov byte [r12], 0
				xor eax, eax
			.pfp_done:
			end
			ret

		.pfp_early0:
			xor eax, eax
			ret

		else
			assert 0
	end

	_sio_dev_null:
		byte "/dev/null", 0
		align 16

		// spawn_io(arg0=exe_path, arg1=argv, arg2=envp, arg3=opts: *SpawnIoOpts) -> ret0=0 or -errno
		// Portable dual-arch Darwin (`darwin_a64`, `darwin_x64`) implementation using XNU SYS_PIPE,
		// SYS_FORK, SYS_POLL (non-blocking stdin/stdout/stderr multiplexing), and SYS_WAIT4.
	spawn_io:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
			let opts_s @ abi.s0, in_pos @ abi.s1, out_len @ abi.s2, err_len @ abi.s3, pid_s @ abi.s4

			if a0 == 0 then
				rv = -dar.EINVAL
				ret
			end
			if a3 == 0 then
				rv = -dar.EINVAL
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(exe_p: u64, argv_p: u64, envp_p: u64, err_ret: i64, in_r: i32, in_w: i32, out_r: i32, out_w: i32, err_r: i32, err_w: i32, idx_in: i32, idx_out: i32, idx_err: i32, wstat: i32, pfds: _DarPollFd[3], drain: u8[256]), align 16
				mem64[stack + frame.exe_p] = a0
				mem64[stack + frame.argv_p] = a1
				mem64[stack + frame.envp_p] = a2
				opts_s = a3

				t0 = 0
				mem64[opts_s + SpawnIoOpts.stdout_len] = t0
				mem64[opts_s + SpawnIoOpts.stderr_len] = t0
				t0 = -1
				mem32[opts_s + SpawnIoOpts.exit_code] = t0:32
				mem32[stack + frame.in_r] = t0:32
				mem32[stack + frame.in_w] = t0:32
				mem32[stack + frame.out_r] = t0:32
				mem32[stack + frame.out_w] = t0:32
				mem32[stack + frame.err_r] = t0:32
				mem32[stack + frame.err_w] = t0:32

				// Create stdin pipe if stdin_ptr != 0 && stdin_len > 0
				t0 = mem64[opts_s + SpawnIoOpts.stdin_ptr]
				t1 = mem64[opts_s + SpawnIoOpts.stdin_len]
				if t0 ~= 0 then
					if t1 ~= 0 then
						if_arch aarch64
							mov x16, dar.SYS_PIPE
							svc 0x80
							b.cc .pi_ok
							neg x0, x0
							.pi_ok:
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_PIPE
							syscall
							jnc .pi_ok
							neg rax
							.pi_ok:
						end
						if rv <s 0 then
							mem64[stack + frame.err_ret] = rv
							goto .fail_pipes
						end
						mem32[stack + frame.in_r] = rv:32
						mem32[stack + frame.in_w] = rv1:32
						// Suppress SIGPIPE on parent's stdin write fd via F_SETNOSIGPIPE (73)
						a0 = rv1
						a1 = _F_SETNOSIGPIPE
						a2 = 1
						if_arch aarch64
							mov x16, dar.SYS_FCNTL
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_FCNTL
							syscall
						end
					end
				end

				// Create stdout pipe if stdout_buf != 0 && stdout_cap > 0
				t0 = mem64[opts_s + SpawnIoOpts.stdout_buf]
				t1 = mem64[opts_s + SpawnIoOpts.stdout_cap]
				if t0 ~= 0 then
					if t1 ~= 0 then
						if_arch aarch64
							mov x16, dar.SYS_PIPE
							svc 0x80
							b.cc .po_ok
							neg x0, x0
							.po_ok:
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_PIPE
							syscall
							jnc .po_ok
							neg rax
							.po_ok:
						end
						if rv <s 0 then
							mem64[stack + frame.err_ret] = rv
							goto .fail_pipes
						end
						mem32[stack + frame.out_r] = rv:32
						mem32[stack + frame.out_w] = rv1:32
					end
				end

				// Create stderr pipe if NOT merge_stderr && stderr_buf != 0 && stderr_cap > 0
				t0:32 = mem32[opts_s + SpawnIoOpts.flags]
				t0 &= SPAWN_IO_MERGE_STDERR
				if t0 == 0 then
					t0 = mem64[opts_s + SpawnIoOpts.stderr_buf]
					t1 = mem64[opts_s + SpawnIoOpts.stderr_cap]
					if t0 ~= 0 then
						if t1 ~= 0 then
							if_arch aarch64
								mov x16, dar.SYS_PIPE
								svc 0x80
								b.cc .pe_ok
								neg x0, x0
								.pe_ok:
							elseif_arch x86_64
								mov eax, 0x2000000 | dar.SYS_PIPE
								syscall
								jnc .pe_ok
								neg rax
								.pe_ok:
							end
							if rv <s 0 then
								mem64[stack + frame.err_ret] = rv
								goto .fail_pipes
							end
							mem32[stack + frame.err_r] = rv:32
							mem32[stack + frame.err_w] = rv1:32
						end
					end
				end

				// Fork: XNU SYS_FORK returns (rv=pid, rv1=1) in child, (rv=child_pid, rv1=0) in parent
				if_arch aarch64
					mov x16, dar.SYS_FORK
					svc 0x80
					b.cc .fk_ok
					neg x0, x0
					b .fk_done
					.fk_ok:
					cmp x1, 0
					csel x0, xzr, x0, ne
					.fk_done:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_FORK
					syscall
					jnc .fk_ok
					neg rax
					jmp .fk_done
					.fk_ok:
					test rdx, rdx
					jz .fk_done
					xor eax, eax
					.fk_done:
				end

				if rv <s 0 then
					mem64[stack + frame.err_ret] = rv
					goto .fail_pipes
				end

				if rv == 0 then
					// ---- Child process ----
					t0:32 = mem32[stack + frame.in_w]
					a0 = sext32(t0)
					if a0 >=s 0 then
						if_arch aarch64
							mov x16, dar.SYS_CLOSE
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_CLOSE
							syscall
						end
					end
					t0:32 = mem32[stack + frame.out_r]
					a0 = sext32(t0)
					if a0 >=s 0 then
						if_arch aarch64
							mov x16, dar.SYS_CLOSE
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_CLOSE
							syscall
						end
					end
					t0:32 = mem32[stack + frame.err_r]
					a0 = sext32(t0)
					if a0 >=s 0 then
						if_arch aarch64
							mov x16, dar.SYS_CLOSE
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_CLOSE
							syscall
						end
					end

					// Redirect STDIN (fd 0)
					t0:32 = mem32[stack + frame.in_r]
					pid_s = sext32(t0)
					if pid_s >=s 0 then
						if pid_s ~= dar.STDIN then
							a0 = pid_s
							a1 = dar.STDIN
							if_arch aarch64
								mov x16, dar.SYS_DUP2
								svc 0x80
							elseif_arch x86_64
								mov eax, 0x2000000 | dar.SYS_DUP2
								syscall
							end
							a0 = pid_s
							if_arch aarch64
								mov x16, dar.SYS_CLOSE
								svc 0x80
							elseif_arch x86_64
								mov eax, 0x2000000 | dar.SYS_CLOSE
								syscall
							end
						end
					else
						a0 = dar.AT_FDCWD
						addr.near @a1, _sio_dev_null
						a2 = dar.O_RDONLY
						a3 = 0
						if_arch aarch64
							mov x16, dar.SYS_OPENAT
							svc 0x80
							b.cc .ci_op
							neg x0, x0
							.ci_op:
						elseif_arch x86_64
							xor r10d, r10d
							mov eax, 0x2000000 | dar.SYS_OPENAT
							syscall
							jnc .ci_op
							neg rax
							.ci_op:
						end
						if rv >=s 0 then
							pid_s = rv
							if pid_s ~= dar.STDIN then
								a0 = pid_s
								a1 = dar.STDIN
								if_arch aarch64
									mov x16, dar.SYS_DUP2
									svc 0x80
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_DUP2
									syscall
								end
								a0 = pid_s
								if_arch aarch64
									mov x16, dar.SYS_CLOSE
									svc 0x80
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_CLOSE
									syscall
								end
							end
						end
					end

					// Redirect STDOUT (fd 1)
					t0:32 = mem32[stack + frame.out_w]
					pid_s = sext32(t0)
					if pid_s >=s 0 then
						if pid_s ~= dar.STDOUT then
							a0 = pid_s
							a1 = dar.STDOUT
							if_arch aarch64
								mov x16, dar.SYS_DUP2
								svc 0x80
							elseif_arch x86_64
								mov eax, 0x2000000 | dar.SYS_DUP2
								syscall
							end
							a0 = pid_s
							if_arch aarch64
								mov x16, dar.SYS_CLOSE
								svc 0x80
							elseif_arch x86_64
								mov eax, 0x2000000 | dar.SYS_CLOSE
								syscall
							end
						end
					else
						a0 = dar.AT_FDCWD
						addr.near @a1, _sio_dev_null
						a2 = dar.O_WRONLY
						a3 = 0
						if_arch aarch64
							mov x16, dar.SYS_OPENAT
							svc 0x80
							b.cc .co_op
							neg x0, x0
							.co_op:
						elseif_arch x86_64
							xor r10d, r10d
							mov eax, 0x2000000 | dar.SYS_OPENAT
							syscall
							jnc .co_op
							neg rax
							.co_op:
						end
						if rv >=s 0 then
							pid_s = rv
							if pid_s ~= dar.STDOUT then
								a0 = pid_s
								a1 = dar.STDOUT
								if_arch aarch64
									mov x16, dar.SYS_DUP2
									svc 0x80
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_DUP2
									syscall
								end
								a0 = pid_s
								if_arch aarch64
									mov x16, dar.SYS_CLOSE
									svc 0x80
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_CLOSE
									syscall
								end
							end
						end
					end

					// Redirect STDERR (fd 2): merge into STDOUT, separate pipe, or /dev/null
					t0:32 = mem32[opts_s + SpawnIoOpts.flags]
					t0 &= SPAWN_IO_MERGE_STDERR
					if t0 ~= 0 then
						a0 = dar.STDOUT
						a1 = dar.STDERR
						if_arch aarch64
							mov x16, dar.SYS_DUP2
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_DUP2
							syscall
						end
					else
						t0:32 = mem32[stack + frame.err_w]
						pid_s = sext32(t0)
						if pid_s >=s 0 then
							if pid_s ~= dar.STDERR then
								a0 = pid_s
								a1 = dar.STDERR
								if_arch aarch64
									mov x16, dar.SYS_DUP2
									svc 0x80
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_DUP2
									syscall
								end
								a0 = pid_s
								if_arch aarch64
									mov x16, dar.SYS_CLOSE
									svc 0x80
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_CLOSE
									syscall
								end
							end
						else
							a0 = dar.AT_FDCWD
							addr.near @a1, _sio_dev_null
							a2 = dar.O_WRONLY
							a3 = 0
							if_arch aarch64
								mov x16, dar.SYS_OPENAT
								svc 0x80
								b.cc .ce_op
								neg x0, x0
								.ce_op:
							elseif_arch x86_64
								xor r10d, r10d
								mov eax, 0x2000000 | dar.SYS_OPENAT
								syscall
								jnc .ce_op
								neg rax
								.ce_op:
							end
							if rv >=s 0 then
								pid_s = rv
								if pid_s ~= dar.STDERR then
									a0 = pid_s
									a1 = dar.STDERR
									if_arch aarch64
										mov x16, dar.SYS_DUP2
										svc 0x80
									elseif_arch x86_64
										mov eax, 0x2000000 | dar.SYS_DUP2
										syscall
									end
									a0 = pid_s
									if_arch aarch64
										mov x16, dar.SYS_CLOSE
										svc 0x80
									elseif_arch x86_64
										mov eax, 0x2000000 | dar.SYS_CLOSE
										syscall
									end
								end
							end
						end
					end

					// Exec target binary
					a0 = mem64[stack + frame.exe_p]
					a1 = mem64[stack + frame.argv_p]
					a2 = mem64[stack + frame.envp_p]
					if_arch aarch64
						mov x16, dar.SYS_EXECVE
						svc 0x80
						mov x0, 127
						mov x16, dar.SYS_EXIT
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_EXECVE
						syscall
						mov edi, 127
						mov eax, 0x2000000 | dar.SYS_EXIT
						syscall
					end
				end

				// ---- Parent process ----
				pid_s = rv

				// Close child ends
				t0:32 = mem32[stack + frame.in_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.out_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.err_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end

				// Set parent pipe ends O_NONBLOCK
				t0:32 = mem32[stack + frame.in_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					a1 = dar.F_GETFL
					a2 = 0
					if_arch aarch64
						mov x16, dar.SYS_FCNTL
						svc 0x80
						b.cc .nb_iw
						neg x0, x0
						.nb_iw:
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_FCNTL
						syscall
						jnc .nb_iw
						neg rax
						.nb_iw:
					end
					if rv >=s 0 then
						a2 = rv
						a2 |= dar.O_NONBLOCK
						t0:32 = mem32[stack + frame.in_w]
						a0 = sext32(t0)
						a1 = dar.F_SETFL
						if_arch aarch64
							mov x16, dar.SYS_FCNTL
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_FCNTL
							syscall
						end
					end
				end
				t0:32 = mem32[stack + frame.out_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					a1 = dar.F_GETFL
					a2 = 0
					if_arch aarch64
						mov x16, dar.SYS_FCNTL
						svc 0x80
						b.cc .nb_or
						neg x0, x0
						.nb_or:
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_FCNTL
						syscall
						jnc .nb_or
						neg rax
						.nb_or:
					end
					if rv >=s 0 then
						a2 = rv
						a2 |= dar.O_NONBLOCK
						t0:32 = mem32[stack + frame.out_r]
						a0 = sext32(t0)
						a1 = dar.F_SETFL
						if_arch aarch64
							mov x16, dar.SYS_FCNTL
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_FCNTL
							syscall
						end
					end
				end
				t0:32 = mem32[stack + frame.err_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					a1 = dar.F_GETFL
					a2 = 0
					if_arch aarch64
						mov x16, dar.SYS_FCNTL
						svc 0x80
						b.cc .nb_er
						neg x0, x0
						.nb_er:
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_FCNTL
						syscall
						jnc .nb_er
						neg rax
						.nb_er:
					end
					if rv >=s 0 then
						a2 = rv
						a2 |= dar.O_NONBLOCK
						t0:32 = mem32[stack + frame.err_r]
						a0 = sext32(t0)
						a1 = dar.F_SETFL
						if_arch aarch64
							mov x16, dar.SYS_FCNTL
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_FCNTL
							syscall
						end
					end
				end

				in_pos = 0
				out_len = 0
				err_len = 0

				// Non-blocking poll loop: feed stdin + drain stdout + drain stderr simultaneously
				while pid_s ~= 0 do
					a5 = 0
					t0 = -1
					mem32[stack + frame.idx_in] = t0:32
					mem32[stack + frame.idx_out] = t0:32
					mem32[stack + frame.idx_err] = t0:32
					addr_stack @a4, frame.pfds

					t0:32 = mem32[stack + frame.in_w]
					t0 = sext32(t0)
					if t0 >=s 0 then
						mem32[stack + frame.idx_in] = a5:32
						t1 = a5
						t1 <<= 3
						a3 = a4
						a3 += t1
						mem32[a3 + _DarPollFd.fd] = t0:32
						t1 = _POLLOUT
						mem16[a3 + _DarPollFd.events] = t1:32
						t1 = 0
						mem16[a3 + _DarPollFd.revents] = t1:32
						a5 += 1
					end

					t0:32 = mem32[stack + frame.out_r]
					t0 = sext32(t0)
					if t0 >=s 0 then
						mem32[stack + frame.idx_out] = a5:32
						t1 = a5
						t1 <<= 3
						a3 = a4
						a3 += t1
						mem32[a3 + _DarPollFd.fd] = t0:32
						t1 = _POLLIN
						mem16[a3 + _DarPollFd.events] = t1:32
						t1 = 0
						mem16[a3 + _DarPollFd.revents] = t1:32
						a5 += 1
					end

					t0:32 = mem32[stack + frame.err_r]
					t0 = sext32(t0)
					if t0 >=s 0 then
						mem32[stack + frame.idx_err] = a5:32
						t1 = a5
						t1 <<= 3
						a3 = a4
						a3 += t1
						mem32[a3 + _DarPollFd.fd] = t0:32
						t1 = _POLLIN
						mem16[a3 + _DarPollFd.events] = t1:32
						t1 = 0
						mem16[a3 + _DarPollFd.revents] = t1:32
						a5 += 1
					end

					if a5 == 0 then
						break
					end

					// SYS_POLL(pfds, nfds, -1)
					a0 = a4
					a1 = a5
					a2 = -1
					if_arch aarch64
						mov x16, _SYS_POLL
						svc 0x80
						b.cc .pl_ok
						neg x0, x0
						.pl_ok:
					elseif_arch x86_64
						mov eax, 0x2000000 | _SYS_POLL
						syscall
						jnc .pl_ok
						neg rax
						.pl_ok:
					end
					if rv <s 0 then
						t0 = -dar.EINTR
						if rv == t0 then
							continue
						end
						break
					end

					// Service stdin write (check POLLERR|POLLHUP|POLLNVAL before POLLOUT)
					t0:32 = mem32[stack + frame.idx_in]
					t0 = sext32(t0)
					if t0 >=s 0 then
						addr_stack @a4, frame.pfds
						t0 <<= 3
						a4 += t0
						t1:32 = mem16[a4 + _DarPollFd.revents]
						if t1:32 ~= 0 then
							a3 = t1
							a3 &= _POLLERR | _POLLHUP | _POLLNVAL
							if a3 ~= 0 then
								t0:32 = mem32[stack + frame.in_w]
								a0 = sext32(t0)
								if_arch aarch64
									mov x16, dar.SYS_CLOSE
									svc 0x80
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_CLOSE
									syscall
								end
								t0 = -1
								mem32[stack + frame.in_w] = t0:32
							else
								a3 = t1
								a3 &= _POLLOUT
								if a3 ~= 0 then
									t0:32 = mem32[stack + frame.in_w]
									a0 = sext32(t0)
									a1 = mem64[opts_s + SpawnIoOpts.stdin_ptr]
									a1 += in_pos
									a2 = mem64[opts_s + SpawnIoOpts.stdin_len]
									a2 -= in_pos
									if_arch aarch64
										mov x16, dar.SYS_WRITE
										svc 0x80
										b.cc .wr_ok
										neg x0, x0
										.wr_ok:
									elseif_arch x86_64
										mov eax, 0x2000000 | dar.SYS_WRITE
										syscall
										jnc .wr_ok
										neg rax
										.wr_ok:
									end
									if rv >s 0 then
										in_pos += rv
										t0 = mem64[opts_s + SpawnIoOpts.stdin_len]
										if in_pos >=u t0 then
											t0:32 = mem32[stack + frame.in_w]
											a0 = sext32(t0)
											if_arch aarch64
												mov x16, dar.SYS_CLOSE
												svc 0x80
											elseif_arch x86_64
												mov eax, 0x2000000 | dar.SYS_CLOSE
												syscall
											end
											t0 = -1
											mem32[stack + frame.in_w] = t0:32
										end
									else
										t0 = -_EAGAIN
										if rv ~= t0 then
											t0 = -dar.EINTR
											if rv ~= t0 then
												t0:32 = mem32[stack + frame.in_w]
												a0 = sext32(t0)
												if_arch aarch64
													mov x16, dar.SYS_CLOSE
													svc 0x80
												elseif_arch x86_64
													mov eax, 0x2000000 | dar.SYS_CLOSE
													syscall
												end
												t0 = -1
												mem32[stack + frame.in_w] = t0:32
											end
										end
									end
								end
							end
						end
					end

					// Service stdout read
					t0:32 = mem32[stack + frame.idx_out]
					t0 = sext32(t0)
					if t0 >=s 0 then
						addr_stack @a4, frame.pfds
						t0 <<= 3
						a4 += t0
						t1:32 = mem16[a4 + _DarPollFd.revents]
						if t1:32 ~= 0 then
							t0:32 = mem32[stack + frame.out_r]
							a0 = sext32(t0)
							t1 = mem64[opts_s + SpawnIoOpts.stdout_cap]
							if out_len <u t1 then
								a1 = mem64[opts_s + SpawnIoOpts.stdout_buf]
								a1 += out_len
								a2 = t1
								a2 -= out_len
								if_arch aarch64
									mov x16, dar.SYS_READ
									svc 0x80
									b.cc .ro_ok
									neg x0, x0
									.ro_ok:
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_READ
									syscall
									jnc .ro_ok
									neg rax
									.ro_ok:
								end
								if rv >s 0 then
									out_len += rv
								elseif rv == 0 then
									t0:32 = mem32[stack + frame.out_r]
									a0 = sext32(t0)
									if_arch aarch64
										mov x16, dar.SYS_CLOSE
										svc 0x80
									elseif_arch x86_64
										mov eax, 0x2000000 | dar.SYS_CLOSE
										syscall
									end
									t0 = -1
									mem32[stack + frame.out_r] = t0:32
								else
									t0 = -_EAGAIN
									if rv ~= t0 then
										t0 = -dar.EINTR
										if rv ~= t0 then
											t0:32 = mem32[stack + frame.out_r]
											a0 = sext32(t0)
											if_arch aarch64
												mov x16, dar.SYS_CLOSE
												svc 0x80
											elseif_arch x86_64
												mov eax, 0x2000000 | dar.SYS_CLOSE
												syscall
											end
											t0 = -1
											mem32[stack + frame.out_r] = t0:32
										end
									end
								end
							else
								addr_stack @a1, frame.drain
								a2 = 256
								if_arch aarch64
									mov x16, dar.SYS_READ
									svc 0x80
									b.cc .do_ok
									neg x0, x0
									.do_ok:
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_READ
									syscall
									jnc .do_ok
									neg rax
									.do_ok:
								end
								if rv == 0 then
									t0:32 = mem32[stack + frame.out_r]
									a0 = sext32(t0)
									if_arch aarch64
										mov x16, dar.SYS_CLOSE
										svc 0x80
									elseif_arch x86_64
										mov eax, 0x2000000 | dar.SYS_CLOSE
										syscall
									end
									t0 = -1
									mem32[stack + frame.out_r] = t0:32
								elseif rv <s 0 then
									t0 = -_EAGAIN
									if rv ~= t0 then
										t0 = -dar.EINTR
										if rv ~= t0 then
											t0:32 = mem32[stack + frame.out_r]
											a0 = sext32(t0)
											if_arch aarch64
												mov x16, dar.SYS_CLOSE
												svc 0x80
											elseif_arch x86_64
												mov eax, 0x2000000 | dar.SYS_CLOSE
												syscall
											end
											t0 = -1
											mem32[stack + frame.out_r] = t0:32
										end
									end
								end
							end
						end
					end

					// Service stderr read
					t0:32 = mem32[stack + frame.idx_err]
					t0 = sext32(t0)
					if t0 >=s 0 then
						addr_stack @a4, frame.pfds
						t0 <<= 3
						a4 += t0
						t1:32 = mem16[a4 + _DarPollFd.revents]
						if t1:32 ~= 0 then
							t0:32 = mem32[stack + frame.err_r]
							a0 = sext32(t0)
							t1 = mem64[opts_s + SpawnIoOpts.stderr_cap]
							if err_len <u t1 then
								a1 = mem64[opts_s + SpawnIoOpts.stderr_buf]
								a1 += err_len
								a2 = t1
								a2 -= err_len
								if_arch aarch64
									mov x16, dar.SYS_READ
									svc 0x80
									b.cc .re_ok
									neg x0, x0
									.re_ok:
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_READ
									syscall
									jnc .re_ok
									neg rax
									.re_ok:
								end
								if rv >s 0 then
									err_len += rv
								elseif rv == 0 then
									t0:32 = mem32[stack + frame.err_r]
									a0 = sext32(t0)
									if_arch aarch64
										mov x16, dar.SYS_CLOSE
										svc 0x80
									elseif_arch x86_64
										mov eax, 0x2000000 | dar.SYS_CLOSE
										syscall
									end
									t0 = -1
									mem32[stack + frame.err_r] = t0:32
								else
									t0 = -_EAGAIN
									if rv ~= t0 then
										t0 = -dar.EINTR
										if rv ~= t0 then
											t0:32 = mem32[stack + frame.err_r]
											a0 = sext32(t0)
											if_arch aarch64
												mov x16, dar.SYS_CLOSE
												svc 0x80
											elseif_arch x86_64
												mov eax, 0x2000000 | dar.SYS_CLOSE
												syscall
											end
											t0 = -1
											mem32[stack + frame.err_r] = t0:32
										end
									end
								end
							else
								addr_stack @a1, frame.drain
								a2 = 256
								if_arch aarch64
									mov x16, dar.SYS_READ
									svc 0x80
									b.cc .de_ok
									neg x0, x0
									.de_ok:
								elseif_arch x86_64
									mov eax, 0x2000000 | dar.SYS_READ
									syscall
									jnc .de_ok
									neg rax
									.de_ok:
								end
								if rv == 0 then
									t0:32 = mem32[stack + frame.err_r]
									a0 = sext32(t0)
									if_arch aarch64
										mov x16, dar.SYS_CLOSE
										svc 0x80
									elseif_arch x86_64
										mov eax, 0x2000000 | dar.SYS_CLOSE
										syscall
									end
									t0 = -1
									mem32[stack + frame.err_r] = t0:32
								elseif rv <s 0 then
									t0 = -_EAGAIN
									if rv ~= t0 then
										t0 = -dar.EINTR
										if rv ~= t0 then
											t0:32 = mem32[stack + frame.err_r]
											a0 = sext32(t0)
											if_arch aarch64
												mov x16, dar.SYS_CLOSE
												svc 0x80
											elseif_arch x86_64
												mov eax, 0x2000000 | dar.SYS_CLOSE
												syscall
											end
											t0 = -1
											mem32[stack + frame.err_r] = t0:32
										end
									end
								end
							end
						end
					end
				end

				// Close any remaining parent pipe fds
				t0:32 = mem32[stack + frame.in_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.out_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.err_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end

				mem64[opts_s + SpawnIoOpts.stdout_len] = out_len
				mem64[opts_s + SpawnIoOpts.stderr_len] = err_len

				// Reap child via SYS_WAIT4(pid, &wstat, 0, 0), retrying EINTR
				t0 = 0
				mem32[stack + frame.wstat] = t0:32
				repeat
					a0 = pid_s
					addr_stack @a1, frame.wstat
					a2 = 0
					if_arch aarch64
						mov x3, 0
						mov x16, dar.SYS_WAIT4
						svc 0x80
						b.cc .w4_ok
						neg x0, x0
						.w4_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_WAIT4
						syscall
						jnc .w4_ok
						neg rax
						.w4_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0

				if rv >=s 0 then
					t0:32 = mem32[stack + frame.wstat]
					t1 = t0
					t1 &= 0x7f
					if t1 == 0 then
						t0 >>= 8
						t0 &= 0xff
					else
						t0 = t1
						t0 += 128
					end
					mem32[opts_s + SpawnIoOpts.exit_code] = t0:32
					rv = 0
				end
				goto .done

				.fail_pipes:
				t0:32 = mem32[stack + frame.in_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.in_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.out_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.out_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.err_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				t0:32 = mem32[stack + frame.err_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
				end
				rv = mem64[stack + frame.err_ret]

				.done:
			end
			ret
		end

	end

end
