// std/os/darwin_proc.asm — Layer 2: macOS ARM64 Process Control & Pipe Ops (raw XNU syscalls)
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Mirrors std/os/linux_proc.asm core surface with Darwin XNU ABI normalization:
//   fork (normalizes Darwin x1!=0 child flag -> x0=0), execve, wait4, kill,
//   getppid, dup2, fcntl, pipe_create (stores Darwin (x0,x1) fd pair into fds[2]).

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

if_abi darwin_a64

	contract fork
		inputs    none
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	contract execve
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract wait4
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x9, x16, flags
		stack_max 0
		stack_net 0
	end

	contract kill
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract getppid
		inputs    none
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract dup2
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract fcntl
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract pipe_create
		inputs    x0
		outputs   x0
		clobbers  x1, x9, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function setsid(): i32
	contract setsid
		inputs    none
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function spawn_capture(exe_path: *const u8, argv: **const u8, envp: **const u8, out_buf: *u8, cap: usize, out_wstatus: *i32): isize
	contract spawn_capture
		inputs    x0, x1, x2, x3, x4, x5
		outputs   x0
		clobbers  x1, x2, x3, x4, x5, x9, x10, x16, flags
		stack_max 400
		stack_net 0
	end

	contract find_on_path
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1, x2, x3, x9, x10, x11, x12, x13, x14, x15, x16, flags
		stack_max 256
		stack_net 0
	end

	region text, align=16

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
	.w4_retry:
		mov x0, x9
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

	end

end
