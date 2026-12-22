// std/os/linux_proc.asm — Layer 2: Portable Dual-Arch Linux Process Control, FD Ops, Eventfd & Timerfd
// Dependencies: Layer 0 (std/abi/linux.asm)
// Regions: text (0 bytes emitted on import)

module_version 1, 0, 0

import "../abi/linux.asm" as sys

SPAWN_IO_MERGE_STDERR = 1 << 0
_SYS_CLOSE_RANGE = 436
import "proc_types.asm" as types
alias DetachedProc = types.DetachedProc
alias DetachedSpawn = types.DetachedSpawn
alias DETACHED_NOT_IN_JOB = types.DETACHED_NOT_IN_JOB
alias DETACHED_IN_RESTRICTIVE_JOB = types.DETACHED_IN_RESTRICTIVE_JOB
alias DETACHED_IN_BREAKAWAY_JOB = types.DETACHED_IN_BREAKAWAY_JOB
alias DETACHED_STDIO_INHERIT = types.DETACHED_STDIO_INHERIT


_POLLNVAL = 0x0020
if_arch x86
	_SYS_GETRUSAGE     = 98
	_SYS_GETGID        = 104
	_SYS_GETEUID       = 107
	_SYS_GETEGID       = 108
	_SYS_RT_SIGTIMEDWAIT = 128
	_SYS_PRLIMIT64     = 302
elseif_arch aarch64
	_SYS_RT_SIGTIMEDWAIT = 137
	_SYS_GETRUSAGE     = 165
	_SYS_GETEUID       = 175
	_SYS_GETGID        = 176
	_SYS_GETEGID       = 177
	_SYS_PRLIMIT64     = 261
else
	assert 0
end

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

// ---- Routine Contracts ----

// hydro: function fork(): i64
contract fork
	inputs    none
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function execve(path: *const u8, argv: **const u8, envp: **const u8): i32
contract execve
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function wait4(pid: i32, wstatus: *i32, options: i32, rusage: *u8): i64
contract wait4
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function kill(pid: i32, sig: i32): i32
contract kill
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function getppid(): i32
contract getppid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function getpid(): i64
contract getpid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function getuid(): i64
contract getuid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function geteuid(): i64
contract geteuid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function getgid(): i64
contract getgid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function getegid(): i64
contract getegid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function get_ids(out_buf: *u64): i64
contract get_ids
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function sigpipe_set(ignore: i64): i64
contract sigpipe_set
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 48
	stack_net 0
end

// hydro: function getrusage(who: i64, out_buf: *u8): i64
contract getrusage
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function rlimit_op(res: i64, is_set: i64, lim_buf: *u64): i64
contract rlimit_op
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function dup3(oldfd: i32, newfd: i32, flags: i32): i32
contract dup3
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function fcntl(fd: i32, cmd: i32, arg: u64): i64
contract fcntl
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function eventfd2(initval: u32, flags: i32): i32
contract eventfd2
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function timerfd_create(clockid: i32, flags: i32): i32
contract timerfd_create
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function timerfd_settime(fd: i32, flags: i32, new_val: *const Itimerspec, old_val: *Itimerspec): i32
contract timerfd_settime
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function rt_sigprocmask(how: i32, set: *const u64, oldset: *u64, sigsetsize: usize): i64
contract rt_sigprocmask
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function signalfd4(fd: i32, mask: *const u64, sigsetsize: usize, flags: i32): i32
contract signalfd4
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function setsid(): i32
contract setsid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function pipe_create(fds: *i32): i32
contract pipe_create
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function dup2(oldfd: i32, newfd: i32): i32
contract dup2
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg4, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function rt_sigaction(sig: i32, act: *const sys.KernelSigAction, oldact: *sys.KernelSigAction, sigsetsize: usize): i64
contract rt_sigaction
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function spawn_capture(exe_path: *const u8, argv: **const u8, envp: **const u8, out_buf: *u8, cap: usize, out_wstatus: *i32): isize
contract spawn_capture
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 512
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

contract _detached_exit_group
	inputs abi.arg0
	outputs none
	clobbers abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

// hydro: function detached_query(out: *DetachedProc): i64
contract detached_query
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, abi.syscall_clobbers, flags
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

// hydro: function spawn_detached(opts: *const DetachedSpawn, out: *DetachedProc): i64
contract spawn_detached
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.syscall_clobbers, abi.s0, abi.s1, abi.s2, flags
	stack_max 192
	stack_net 0
end

// hydro: function find_on_path(name_cstr: *const u8, envp: **const u8, dst_buf: *u8, cap: usize): usize
contract find_on_path
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 384
	stack_net 0
end

region text, align=4

_detached_exit_group:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

align 4

// fork() -> ret0=0 in child, child pid > 0 in parent, or -errno
// Portable fork via SYS_CLONE(SIGCHLD, 0, 0, 0, 0) on both AArch64 and x86-64.
fork:
	do
		if_arch x86
			mov edi, sys.SIGCHLD
			xor esi, esi
			xor edx, edx
			xor r10d, r10d
			xor r8d, r8d
			sys_trap sys.SYS_CLONE
		elseif_arch aarch64
			mov x0, sys.SIGCHLD
			mov x1, 0
			mov x2, 0
			mov x3, 0
			mov x4, 0
			sys_trap sys.SYS_CLONE
		end
		ret
	end

// execve(arg0=path, arg1=argv, arg2=envp) -> ret0=-errno on error (does not return on success)
execve:
	do
		sys_trap sys.SYS_EXECVE
		ret
	end

// wait4(arg0=pid, arg1=wstatus, arg2=options, arg3=rusage) -> ret0=pid or -errno
wait4:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_WAIT4
		ret
	end

// kill(arg0=pid, arg1=sig) -> ret0=0 or -errno
kill:
	do
		sys_trap sys.SYS_KILL
		ret
	end

// getppid() -> ret0=parent pid
getppid:
	do
		sys_trap sys.SYS_GETPPID
		ret
	end

// getpid() -> ret0=current pid
getpid:
	do
		sys_trap sys.SYS_GETPID
		ret
	end

// getuid() -> ret0=real uid
getuid:
	do
		sys_trap sys.SYS_GETUID
		ret
	end

// geteuid() -> ret0=effective uid
geteuid:
	do
		sys_trap _SYS_GETEUID
		ret
	end

// getgid() -> ret0=real gid
getgid:
	do
		sys_trap _SYS_GETGID
		ret
	end

// getegid() -> ret0=effective gid
getegid:
	do
		sys_trap _SYS_GETEGID
		ret
	end

// get_ids(arg0=out_buf: *u64) -> ret0=0 (writes [uid, euid, gid, egid, ppid])
get_ids:
	do
		let a0 @ abi.arg0, out_p @ abi.t0, res @ abi.ret0
		out_p := a0
		sys_trap sys.SYS_GETUID
		mem64[out_p + 0] = res
		sys_trap _SYS_GETEUID
		mem64[out_p + 8] = res
		sys_trap _SYS_GETGID
		mem64[out_p + 16] = res
		sys_trap _SYS_GETEGID
		mem64[out_p + 24] = res
		sys_trap sys.SYS_GETPPID
		mem64[out_p + 32] = res
		res = 0
		ret
	end

// sigpipe_set(arg0=ignore: i64) -> ret0=0 or -errno
// ignore != 0 sets SIGPIPE to SIG_IGN; ignore == 0 sets SIG_DFL.
sigpipe_set:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		frame locals(act: u8[32]), align 16
			t0 = 0
			if a0 ~= 0 then
				t0 = 1
			end
			mem64[stack + frame.act + 0] = t0
			t0 = 0
			mem64[stack + frame.act + 8] = t0
			mem64[stack + frame.act + 16] = t0
			mem64[stack + frame.act + 24] = t0
			a0 = sys.SIGPIPE
			addr_stack @a1, frame.act
			a2 = 0
			if_arch x86
				mov r10d, sys.SIGSET_SIZE
			elseif_arch aarch64
				mov @a3, sys.SIGSET_SIZE
			end
			sys_trap sys.SYS_RT_SIGACTION
		end
		ret
	end

// getrusage(arg0=who, arg1=out_buf) -> ret0=0 or -errno
getrusage:
	do
		sys_trap _SYS_GETRUSAGE
		ret
	end

// rlimit_op(arg0=res, arg1=is_set, arg2=lim_buf) -> ret0=0 or -errno
rlimit_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		t0 := a1
		a1 := a0
		a0 = 0
		if t0 == 0 then
			if_arch x86
				mov r10, rdx
			elseif_arch aarch64
				mov @a3, @a2
			end
			a2 = 0
		else
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
		end
		sys_trap _SYS_PRLIMIT64
		ret
	end

// dup3(arg0=oldfd, arg1=newfd, arg2=flags) -> ret0=newfd or -errno
dup3:
	do
		sys_trap sys.SYS_DUP3
		ret
	end

// fcntl(arg0=fd, arg1=cmd, arg2=arg) -> ret0=result or -errno
fcntl:
	do
		sys_trap sys.SYS_FCNTL
		ret
	end

// eventfd2(arg0=initval, arg1=flags) -> ret0=fd or -errno
eventfd2:
	do
		sys_trap sys.SYS_EVENTFD2
		ret
	end

// timerfd_create(arg0=clockid, arg1=flags) -> ret0=fd or -errno
timerfd_create:
	do
		sys_trap sys.SYS_TIMERFD_CREATE
		ret
	end

// timerfd_settime(arg0=fd, arg1=flags, arg2=new_val, arg3=old_val) -> ret0=0 or -errno
timerfd_settime:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_TIMERFD_SETTIME
		ret
	end

// rt_sigprocmask(arg0=how, arg1=set, arg2=oldset, arg3=sigsetsize) -> ret0=0 or -errno
// Note: set and/or oldset may be NULL; sigsetsize is sys.SIGSET_SIZE (8) on 64-bit Linux.
rt_sigprocmask:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_RT_SIGPROCMASK
		ret
	end

// signalfd4(arg0=fd, arg1=mask, arg2=sigsetsize, arg3=flags) -> ret0=fd or -errno
// Pass fd=-1 to create a new signalfd, or an existing signalfd to update its mask.
signalfd4:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_SIGNALFD4
		ret
	end

// setsid() -> ret0=sid (>0) or -errno
setsid:
	do
		sys_trap sys.SYS_SETSID
		ret
	end

// detached_query(out) reports that Linux has no job object dependency.
detached_query:
	do
		let out @ abi.arg0, res @ abi.ret0, z @ abi.t0
		z = 0
		if out == 0 then
			res = -sys.EINVAL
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
			res = -sys.EINVAL
			ret
		end
		z = 0
		mem64[out + DetachedProc.handle] = z
		res = 0
		ret
	end

// spawn_detached(opts,out) returns pid only after exec succeeds. The child
// creates a session, applies optional cwd, and redirects standard fds unless
// inheritance is explicitly requested. Errors before exec are written over a
// CLOEXEC pipe and the failed child is reaped; there is no detached fallback.
spawn_detached:
	do
		let opts @ abi.s0, out @ abi.s1, child @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			res = -sys.EINVAL
			ret
		end
		if a1 == 0 then
			res = -sys.EINVAL
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, locals(pipefds: i32[2], error_value: i32, path_value: u64, argv_value: u64, env_value: u64, cwd_value: u64, flags_value: u32, result_value: i64), align 16
			opts = a0
			out = a1
			t0 = mem64[opts + DetachedSpawn.path]
			mem64[stack + frame.path_value] = t0
			t0 = mem64[opts + DetachedSpawn.argv]
			mem64[stack + frame.argv_value] = t0
			t0 = mem64[opts + DetachedSpawn.env]
			mem64[stack + frame.env_value] = t0
			t0 = mem64[opts + DetachedSpawn.cwd]
			mem64[stack + frame.cwd_value] = t0
			t0:32 = mem32[opts + DetachedSpawn.flags]
			mem32[stack + frame.flags_value] = t0:32
			t0 = 0
			mem64[out + DetachedProc.handle] = t0
			mem64[out + DetachedProc.pid] = t0
			mem64[out + DetachedProc.session] = t0
			mem32[out + DetachedProc.status] = t0:32
			mem32[out + DetachedProc.exit_code] = t0:32
			mem64[out + DetachedProc.reserved0] = t0
			mem64[out + DetachedProc.reserved1] = t0
			mem64[stack + frame.result_value] = t0

			addr_stack @a0, frame.pipefds
			movi @a1, sys.O_CLOEXEC
			sys_trap sys.SYS_PIPE2
			if res <s 0 then
				mem64[stack + frame.result_value] = res
			else
				if_arch x86
					mov edi, sys.SIGCHLD
					xor esi, esi
					xor edx, edx
					xor r10d, r10d
					xor r8d, r8d
					sys_trap sys.SYS_CLONE
				elseif_arch aarch64
					mov x0, sys.SIGCHLD
					mov x1, 0
					mov x2, 0
					mov x3, 0
					mov x4, 0
					sys_trap sys.SYS_CLONE
				end
				if res <s 0 then
					mem64[stack + frame.result_value] = res
					a0:32 = mem32[stack + frame.pipefds]
					sys_trap sys.SYS_CLOSE
					a0:32 = mem32[stack + frame.pipefds + 4]
					sys_trap sys.SYS_CLOSE
				elseif res == 0 then
					a0:32 = mem32[stack + frame.pipefds]
					sys_trap sys.SYS_CLOSE
					// The write end may have landed on 0/1/2 when the caller
					// closed standard descriptors. Move it above 2 before dup3.
					child:32 = mem32[stack + frame.pipefds + 4]
					if child <=s 2 then
						a0 = child
						movi @a1, sys.F_DUPFD_CLOEXEC
						a2 = 3
						sys_trap sys.SYS_FCNTL
						if res <s 0 then
							mem32[stack + frame.error_value] = res:32
							goto _detached_child_error
						end
						t0 = res
						a0 = child
						sys_trap sys.SYS_CLOSE
						mem32[stack + frame.pipefds + 4] = t0:32
					end
					sys_trap sys.SYS_SETSID
					t0 = res
					mem64[stack + frame.result_value] = t0
					if res >=s 0 then
						a0 = mem64[stack + frame.cwd_value]
						if a0 ~= 0 then
							sys_trap sys.SYS_CHDIR
							mem64[stack + frame.result_value] = res
						end
					end
					t0 = mem64[stack + frame.result_value]
					if t0 >=s 0 then
						t0:32 = mem32[stack + frame.flags_value]
						movi @t1, DETACHED_STDIO_INHERIT
						t0 &= t1
						if t0 == 0 then
							movi @a0, sys.AT_FDCWD
							addr.near @a1, _detached_dev_null
							movi @a2, sys.O_RDWR
							if_arch x86
								xor r10d, r10d
							elseif_arch aarch64
								mov x3, 0
							end
							sys_trap sys.SYS_OPENAT
							if res <s 0 then
								mem64[stack + frame.result_value] = res
							else
								child = res
								if child ~= 0 then
									a0 = child
									a1 = 0
									a2 = 0
									sys_trap sys.SYS_DUP3
									if res <s 0 then
										mem64[stack + frame.result_value] = res
									end
								end
								if res >=s 0 then
									if child ~= 1 then
										a0 = child
										a1 = 1
										a2 = 0
										sys_trap sys.SYS_DUP3
										if res <s 0 then
											mem64[stack + frame.result_value] = res
										end
									end
								end
								if res >=s 0 then
									if child ~= 2 then
										a0 = child
										a1 = 2
										a2 = 0
										sys_trap sys.SYS_DUP3
										if res <s 0 then
											mem64[stack + frame.result_value] = res
										end
									end
								end
								if child >s 2 then
									a0 = child
									sys_trap sys.SYS_CLOSE
								end
							end
						end
					end
					t0 = mem64[stack + frame.result_value]
					if t0 >=s 0 then
						// Keep only standard fds 0..2 and the CLOEXEC exec-error fd.
						t0:32 = mem32[stack + frame.pipefds + 4]
						if t0 >s 3 then
							a0 = 3
							a1 = t0
							a1 -= 1
							a2 = 0
							sys_trap _SYS_CLOSE_RANGE
							mem64[stack + frame.result_value] = res
						end
						t0 = mem64[stack + frame.result_value]
						if t0 >=s 0 then
							a0:32 = mem32[stack + frame.pipefds + 4]
							a0 += 1
							a1 = -1
							a2 = 0
							sys_trap _SYS_CLOSE_RANGE
							mem64[stack + frame.result_value] = res
						end
					end
					t0 = mem64[stack + frame.result_value]
					if t0 <s 0 then
						mem32[stack + frame.error_value] = t0:32
					else
						a0 = mem64[stack + frame.path_value]
						a1 = mem64[stack + frame.argv_value]
						a2 = mem64[stack + frame.env_value]
						sys_trap sys.SYS_EXECVE
						mem32[stack + frame.error_value] = res:32
					end
				_detached_child_error:
					t0 = 0
					while t0 <u 4 do
						a0:32 = mem32[stack + frame.pipefds + 4]
						addr_stack @a1, frame.error_value
						a1 += t0
						a2 = 4
						a2 -= t0
						sys_trap sys.SYS_WRITE
						movi @t1, -sys.EINTR
						if res == t1 then
							continue
						end
						if res <=s 0 then
							break
						end
						t0 += res
					end
					a0 = 127
					invoke _detached_exit_group
				else
					child = res
					mem64[stack + frame.result_value] = res
					a0:32 = mem32[stack + frame.pipefds + 4]
					sys_trap sys.SYS_CLOSE
					t0 = 0
					while t0 <u 4 do
						a0:32 = mem32[stack + frame.pipefds]
						addr_stack @a1, frame.error_value
						a1 += t0
						a2 = 4
						a2 -= t0
						sys_trap sys.SYS_READ
						movi @t1, -sys.EINTR
						if res == t1 then
							continue
						end
						if res <=s 0 then
							break
						end
						t0 += res
					end
					if res <s 0 then
						mem64[stack + frame.result_value] = res
					elseif t0 == 0 then
						// A successful exec produces EOF. Recommit the saved PID here
						// after all syscalls because syscall/alias overlaps must not
						// determine the return value indirectly.
						mem64[stack + frame.result_value] = child
						mem64[out + DetachedProc.pid] = child
						mem64[out + DetachedProc.session] = child
						t1:32 = DETACHED_NOT_IN_JOB
						mem32[out + DetachedProc.status] = t1:32
					elseif t0 == 4 then
						t1:32 = mem32[stack + frame.error_value]
						if_arch x86
							movsxd @t1, r11d
						elseif_arch aarch64
							sxtw @t1, w10
						end
						mem64[stack + frame.result_value] = t1
					else
						movi @t1, -sys.EIO
						mem64[stack + frame.result_value] = t1
					end
					t1 = mem64[stack + frame.result_value]
					if t1 <s 0 then
						// No launch is left running after an error. A child may be
						// blocked in setup or already a zombie; SIGKILL and wait4
						// cover both without changing the original error result.
						a0 = child
						a1 = 9 // SIGKILL
						sys_trap sys.SYS_KILL
						while child ~= 0 do
							a0 = child
							a1 = 0
							a2 = 0
							if_arch x86
								xor r10d, r10d
							elseif_arch aarch64
								mov x3, 0
							end
							sys_trap sys.SYS_WAIT4
							movi @t1, -sys.EINTR
							if res ~= t1 then
								break
							end
						end
					end
					a0:32 = mem32[stack + frame.pipefds]
					sys_trap sys.SYS_CLOSE
				end
			end
			res = mem64[stack + frame.result_value]
		end
		ret
	end

_detached_dev_null:
	byte "/dev/null", 0
	align 4

	// pipe_create(arg0=i32[2]* fds_out) -> ret0=0 or -errno
pipe_create:
	do
		let a1 @ abi.arg1
		a1 = 0
		sys_trap sys.SYS_PIPE2
		ret
	end

// dup2(arg0=oldfd, arg1=newfd) -> ret0=newfd or -errno
// Portable across AArch64 (no SYS_DUP2) and x86-64:
//   - when oldfd == newfd (32-bit): validates oldfd via fcntl(oldfd, F_GETFD, 0) -> oldfd or -EBADF.
//   - otherwise: SYS_DUP3(oldfd, newfd, 0).
dup2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a4 @ abi.arg4
		let res @ abi.ret0

		if a0:32 == a1:32 then
			a4:32 := a0:32
			a1 = sys.F_GETFD
			a2 = 0
			sys_trap sys.SYS_FCNTL
			if res >=s 0 then
				res = a4
			end
			ret
		end

		a2 = 0
		sys_trap sys.SYS_DUP3
		ret
	end

// rt_sigaction(arg0=sig, arg1=act, arg2=oldact, arg3=sigsetsize) -> ret0=0 or -errno
// sigsetsize must be sys.SIGSET_SIZE (8) on 64-bit Linux.
rt_sigaction:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_RT_SIGACTION
		ret
	end

// spawn_capture(arg0=exe_path, arg1=argv, arg2=envp, arg3=out_buf, arg4=cap, arg5=out_wstatus) -> ret0=bytes_captured or -errno
// Forks a child via SYS_CLONE(SIGCHLD), redirects child stdout to a CLOEXEC pipe and stderr to /dev/null,
// execs exe_path, captures up to cap bytes into out_buf while draining any excess output to prevent pipe
// deadlock, reaps the child with wait4, and optionally writes raw wait status to *out_wstatus.
spawn_capture:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let buf_s @ abi.s0, cap_s @ abi.s1, total @ abi.s2, pipe_r @ abi.s3, pid @ abi.s4

		if a4 <s 0 then
			res = -sys.EINVAL
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(exe_p: u64, argv_p: u64, envp_p: u64, wstat_out_p: u64, read_err: u64, pipefds: i32[2], wstat: i32, drain: u8[256]), align 16
			mem64[stack + frame.exe_p] = a0
			mem64[stack + frame.argv_p] = a1
			mem64[stack + frame.envp_p] = a2
			buf_s = a3
			cap_s = a4
			mem64[stack + frame.wstat_out_p] = a5

			addr_stack @a0, frame.pipefds
			movi @a1, sys.O_CLOEXEC
			sys_trap sys.SYS_PIPE2

			if res >=s 0 then
				pipe_r:32 = mem32[stack + frame.pipefds]
				total:32 = mem32[stack + frame.pipefds + 4]

				// Fork child via SYS_CLONE(SIGCHLD, 0, 0, 0, 0)
				if_arch x86
					mov edi, sys.SIGCHLD
					xor esi, esi
					xor edx, edx
					xor r10d, r10d
					xor r8d, r8d
					sys_trap sys.SYS_CLONE
				elseif_arch aarch64
					mov x0, sys.SIGCHLD
					mov x1, 0
					mov x2, 0
					mov x3, 0
					mov x4, 0
					sys_trap sys.SYS_CLONE
				end

				if res <s 0 then
					mem64[stack + frame.read_err] = res
					a0 = pipe_r
					sys_trap sys.SYS_CLOSE
					a0 = total
					sys_trap sys.SYS_CLOSE
					res = mem64[stack + frame.read_err]
				elseif res == 0 then
					// ---- Child process ----
					// Close read end of pipe
					a0 = pipe_r
					sys_trap sys.SYS_CLOSE

					// Redirect STDOUT (fd 1) to pipe write end (held in total)
					if total == sys.STDOUT then
						a0 = sys.STDOUT
						a1 = sys.F_SETFD
						a2 = 0
						sys_trap sys.SYS_FCNTL
						if res <s 0 then
							a0 = 127
							sys_trap sys.SYS_EXIT_GROUP
						end
					else
						a0 = total
						a1 = sys.STDOUT
						a2 = 0
						sys_trap sys.SYS_DUP3
						if res <s 0 then
							a0 = 127
							sys_trap sys.SYS_EXIT_GROUP
						end
						a0 = total
						sys_trap sys.SYS_CLOSE
					end

					// Redirect STDERR (fd 2) to /dev/null
					movi @a0, sys.AT_FDCWD
					addr.near @a1, _sc_dev_null
					movi @a2, sys.O_WRONLY | sys.O_CLOEXEC
					if_arch x86
						xor r10d, r10d
					elseif_arch aarch64
						mov x3, 0
					end
					sys_trap sys.SYS_OPENAT
					if res >=s 0 then
						pipe_r = res
						if pipe_r == sys.STDERR then
							a0 = sys.STDERR
							a1 = sys.F_SETFD
							a2 = 0
							sys_trap sys.SYS_FCNTL
						else
							a0 = pipe_r
							a1 = sys.STDERR
							a2 = 0
							sys_trap sys.SYS_DUP3
							a0 = pipe_r
							sys_trap sys.SYS_CLOSE
						end
					end

					// Exec target binary
					a0 = mem64[stack + frame.exe_p]
					a1 = mem64[stack + frame.argv_p]
					a2 = mem64[stack + frame.envp_p]
					sys_trap sys.SYS_EXECVE

					// On execve failure, exit 127 (never return in child)
					a0 = 127
					sys_trap sys.SYS_EXIT_GROUP
				else
					// ---- Parent process ----
					pid = res

					// Close write end of pipe (held in total)
					a0 = total
					sys_trap sys.SYS_CLOSE

					total = 0
					t0 = 0
					mem64[stack + frame.read_err] = t0

					// Read up to cap bytes into out_buf
					while total <u cap_s do
						a0 = pipe_r
						a1 = buf_s
						a1 += total
						a2 = cap_s
						a2 -= total
						sys_trap sys.SYS_READ
						if res >s 0 then
							total += res
						elseif res == 0 then
							break
						else
							movi @t0, -sys.EINTR
							if res ~= t0 then
								mem64[stack + frame.read_err] = res
								break
							end
						end
					end

					// Drain any excess child stdout past cap so child never deadlocks on full pipe
					t0 = mem64[stack + frame.read_err]
					if t0 == 0 then
						if total == cap_s then
							while total == cap_s do
								a0 = pipe_r
								addr_stack @a1, frame.drain
								a2 = 256
								sys_trap sys.SYS_READ
								if res == 0 then
									break
								elseif res <s 0 then
									movi @t0, -sys.EINTR
									if res ~= t0 then
										mem64[stack + frame.read_err] = res
										break
									end
								end
							end
						end
					end

					// Close read end of pipe
					a0 = pipe_r
					sys_trap sys.SYS_CLOSE

					// Reap child via SYS_WAIT4(pid, &wstat, 0, 0), retrying on -EINTR
					t0 = 0
					mem32[stack + frame.wstat] = t0:32
					while pid ~= 0 do
						a0 = pid
						addr_stack @a1, frame.wstat
						a2 = 0
						if_arch x86
							xor r10d, r10d
						elseif_arch aarch64
							mov x3, 0
						end
						sys_trap sys.SYS_WAIT4
						movi @t0, -sys.EINTR
						if res ~= t0 then
							break
						end
					end

					// Write out_wstatus if wait4 succeeded and pointer is non-NULL
					if res >=s 0 then
						t0 = mem64[stack + frame.wstat_out_p]
						if t0 ~= 0 then
							t1:32 = mem32[stack + frame.wstat]
							mem32[t0] = t1:32
						end
					end

					// Return priority: read_err (< 0) > wait_res (< 0) > total
					t0 = mem64[stack + frame.read_err]
					if t0 <s 0 then
						res = t0
					elseif res >=s 0 then
						res = total
					end
				end
			end
		end
		ret
	end

_sc_dev_null:
	byte "/dev/null", 0
	align 4

	// spawn_io(arg0=exe_path, arg1=argv, arg2=envp, arg3=opts: *SpawnIoOpts) -> ret0=0 or -errno
	// Feeds optional stdin, captures stdout and optional stderr (or merges stderr into stdout when
	// SPAWN_IO_MERGE_STDERR is set) using a non-blocking SYS_PPOLL loop to prevent pipe deadlock,
	// reaps the child via SYS_WAIT4 (retrying EINTR), and populates opts.{stdout_len,stderr_len,exit_code}.
spawn_io:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let opts_s @ abi.s0, in_pos @ abi.s1, out_len @ abi.s2, err_len @ abi.s3, pid_s @ abi.s4

		if a0 == 0 then
			res = -sys.EINVAL
			ret
		end
		if a3 == 0 then
			res = -sys.EINVAL
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(exe_p: u64, argv_p: u64, envp_p: u64, err_ret: i64, pipe_mask: u64, old_mask: u64, sig_blocked: u64, zero_ts: sys.Timespec, in_r: i32, in_w: i32, out_r: i32, out_w: i32, err_r: i32, err_w: i32, idx_in: i32, idx_out: i32, idx_err: i32, wstat: i32, pipefds: i32[2], pfds: sys.PollFd[3], drain: u8[256]), align 16
			mem64[stack + frame.exe_p] = a0
			mem64[stack + frame.argv_p] = a1
			mem64[stack + frame.envp_p] = a2
			opts_s = a3

			t0 = 0
			mem64[stack + frame.sig_blocked] = t0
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
					addr_stack @a0, frame.pipefds
					movi @a1, sys.O_CLOEXEC
					sys_trap sys.SYS_PIPE2
					if res <s 0 then
						mem64[stack + frame.err_ret] = res
						goto .fail_pipes
					end
					t0:32 = mem32[stack + frame.pipefds]
					mem32[stack + frame.in_r] = t0:32
					t0:32 = mem32[stack + frame.pipefds + 4]
					mem32[stack + frame.in_w] = t0:32
				end
			end

			// Create stdout pipe if stdout_buf != 0 && stdout_cap > 0
			t0 = mem64[opts_s + SpawnIoOpts.stdout_buf]
			t1 = mem64[opts_s + SpawnIoOpts.stdout_cap]
			if t0 ~= 0 then
				if t1 ~= 0 then
					addr_stack @a0, frame.pipefds
					movi @a1, sys.O_CLOEXEC
					sys_trap sys.SYS_PIPE2
					if res <s 0 then
						mem64[stack + frame.err_ret] = res
						goto .fail_pipes
					end
					t0:32 = mem32[stack + frame.pipefds]
					mem32[stack + frame.out_r] = t0:32
					t0:32 = mem32[stack + frame.pipefds + 4]
					mem32[stack + frame.out_w] = t0:32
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
						addr_stack @a0, frame.pipefds
						movi @a1, sys.O_CLOEXEC
						sys_trap sys.SYS_PIPE2
						if res <s 0 then
							mem64[stack + frame.err_ret] = res
							goto .fail_pipes
						end
						t0:32 = mem32[stack + frame.pipefds]
						mem32[stack + frame.err_r] = t0:32
						t0:32 = mem32[stack + frame.pipefds + 4]
						mem32[stack + frame.err_w] = t0:32
					end
				end
			end

			// Fork child via SYS_CLONE(SIGCHLD, 0, 0, 0, 0)
			if_arch x86
				mov edi, sys.SIGCHLD
				xor esi, esi
				xor edx, edx
				xor r10d, r10d
				xor r8d, r8d
				sys_trap sys.SYS_CLONE
			elseif_arch aarch64
				mov x0, sys.SIGCHLD
				mov x1, 0
				mov x2, 0
				mov x3, 0
				mov x4, 0
				sys_trap sys.SYS_CLONE
			end

			if res <s 0 then
				mem64[stack + frame.err_ret] = res
				goto .fail_pipes
			end

			if res == 0 then
				// ---- Child process ----
				t0:32 = mem32[stack + frame.in_w]
				a0 = sext32(t0)
				if a0 >=s 0 then
					sys_trap sys.SYS_CLOSE
				end
				t0:32 = mem32[stack + frame.out_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					sys_trap sys.SYS_CLOSE
				end
				t0:32 = mem32[stack + frame.err_r]
				a0 = sext32(t0)
				if a0 >=s 0 then
					sys_trap sys.SYS_CLOSE
				end

				// Redirect STDIN (fd 0)
				t0:32 = mem32[stack + frame.in_r]
				pid_s = sext32(t0)
				if pid_s >=s 0 then
					if pid_s == sys.STDIN then
						a0 = sys.STDIN
						a1 = sys.F_SETFD
						a2 = 0
						sys_trap sys.SYS_FCNTL
					else
						a0 = pid_s
						a1 = sys.STDIN
						a2 = 0
						sys_trap sys.SYS_DUP3
						a0 = pid_s
						sys_trap sys.SYS_CLOSE
					end
				else
					movi @a0, sys.AT_FDCWD
					addr.near @a1, _sc_dev_null
					movi @a2, sys.O_RDONLY | sys.O_CLOEXEC
					if_arch x86
						xor r10d, r10d
					elseif_arch aarch64
						mov x3, 0
					end
					sys_trap sys.SYS_OPENAT
					if res >=s 0 then
						pid_s = res
						if pid_s == sys.STDIN then
							a0 = sys.STDIN
							a1 = sys.F_SETFD
							a2 = 0
							sys_trap sys.SYS_FCNTL
						else
							a0 = pid_s
							a1 = sys.STDIN
							a2 = 0
							sys_trap sys.SYS_DUP3
							a0 = pid_s
							sys_trap sys.SYS_CLOSE
						end
					end
				end

				// Redirect STDOUT (fd 1)
				t0:32 = mem32[stack + frame.out_w]
				pid_s = sext32(t0)
				if pid_s >=s 0 then
					if pid_s == sys.STDOUT then
						a0 = sys.STDOUT
						a1 = sys.F_SETFD
						a2 = 0
						sys_trap sys.SYS_FCNTL
					else
						a0 = pid_s
						a1 = sys.STDOUT
						a2 = 0
						sys_trap sys.SYS_DUP3
						a0 = pid_s
						sys_trap sys.SYS_CLOSE
					end
				else
					movi @a0, sys.AT_FDCWD
					addr.near @a1, _sc_dev_null
					movi @a2, sys.O_WRONLY | sys.O_CLOEXEC
					if_arch x86
						xor r10d, r10d
					elseif_arch aarch64
						mov x3, 0
					end
					sys_trap sys.SYS_OPENAT
					if res >=s 0 then
						pid_s = res
						if pid_s == sys.STDOUT then
							a0 = sys.STDOUT
							a1 = sys.F_SETFD
							a2 = 0
							sys_trap sys.SYS_FCNTL
						else
							a0 = pid_s
							a1 = sys.STDOUT
							a2 = 0
							sys_trap sys.SYS_DUP3
							a0 = pid_s
							sys_trap sys.SYS_CLOSE
						end
					end
				end

				// Redirect STDERR (fd 2): merge into STDOUT, separate pipe, or /dev/null
				t0:32 = mem32[opts_s + SpawnIoOpts.flags]
				t0 &= SPAWN_IO_MERGE_STDERR
				if t0 ~= 0 then
					a0 = sys.STDOUT
					a1 = sys.STDERR
					a2 = 0
					sys_trap sys.SYS_DUP3
				else
					t0:32 = mem32[stack + frame.err_w]
					pid_s = sext32(t0)
					if pid_s >=s 0 then
						if pid_s == sys.STDERR then
							a0 = sys.STDERR
							a1 = sys.F_SETFD
							a2 = 0
							sys_trap sys.SYS_FCNTL
						else
							a0 = pid_s
							a1 = sys.STDERR
							a2 = 0
							sys_trap sys.SYS_DUP3
							a0 = pid_s
							sys_trap sys.SYS_CLOSE
						end
					else
						movi @a0, sys.AT_FDCWD
						addr.near @a1, _sc_dev_null
						movi @a2, sys.O_WRONLY | sys.O_CLOEXEC
						if_arch x86
							xor r10d, r10d
						elseif_arch aarch64
							mov x3, 0
						end
						sys_trap sys.SYS_OPENAT
						if res >=s 0 then
							pid_s = res
							if pid_s == sys.STDERR then
								a0 = sys.STDERR
								a1 = sys.F_SETFD
								a2 = 0
								sys_trap sys.SYS_FCNTL
							else
								a0 = pid_s
								a1 = sys.STDERR
								a2 = 0
								sys_trap sys.SYS_DUP3
								a0 = pid_s
								sys_trap sys.SYS_CLOSE
							end
						end
					end
				end

				// Exec target binary
				a0 = mem64[stack + frame.exe_p]
				a1 = mem64[stack + frame.argv_p]
				a2 = mem64[stack + frame.envp_p]
				sys_trap sys.SYS_EXECVE

				a0 = 127
				sys_trap sys.SYS_EXIT_GROUP
			end

			// ---- Parent process ----
			pid_s = res

			// Close child ends
			t0:32 = mem32[stack + frame.in_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.out_w]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.err_w]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end

			// Set parent pipe ends O_NONBLOCK
			t0:32 = mem32[stack + frame.in_w]
			a0 = sext32(t0)
			if a0 >=s 0 then
				a1 = sys.F_GETFL
				a2 = 0
				sys_trap sys.SYS_FCNTL
				if res >=s 0 then
					movi @a2, sys.O_NONBLOCK
					a2 |= res
					t0:32 = mem32[stack + frame.in_w]
					a0 = sext32(t0)
					a1 = sys.F_SETFL
					sys_trap sys.SYS_FCNTL
				end
			end
			t0:32 = mem32[stack + frame.out_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				a1 = sys.F_GETFL
				a2 = 0
				sys_trap sys.SYS_FCNTL
				if res >=s 0 then
					movi @a2, sys.O_NONBLOCK
					a2 |= res
					t0:32 = mem32[stack + frame.out_r]
					a0 = sext32(t0)
					a1 = sys.F_SETFL
					sys_trap sys.SYS_FCNTL
				end
			end
			t0:32 = mem32[stack + frame.err_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				a1 = sys.F_GETFL
				a2 = 0
				sys_trap sys.SYS_FCNTL
				if res >=s 0 then
					movi @a2, sys.O_NONBLOCK
					a2 |= res
					t0:32 = mem32[stack + frame.err_r]
					a0 = sext32(t0)
					a1 = sys.F_SETFL
					sys_trap sys.SYS_FCNTL
				end
			end

			// Block SIGPIPE around stdin pipe writes while preserving caller's signal mask
			t0:32 = mem32[stack + frame.in_w]
			a0 = sext32(t0)
			if a0 >=s 0 then
				movi @t0, 1 << (sys.SIGPIPE - 1)
				mem64[stack + frame.pipe_mask] = t0
				t0 = 0
				mem64[stack + frame.old_mask] = t0
				a0 = sys.SIG_BLOCK
				addr_stack @a1, frame.pipe_mask
				addr_stack @a2, frame.old_mask
				a3 = sys.SIGSET_SIZE
				if_arch x86
					mov r10, @a3
				elseif_arch aarch64
				end
				sys_trap sys.SYS_RT_SIGPROCMASK
				if res == 0 then
					t0 = 1
					mem64[stack + frame.sig_blocked] = t0
				end
			end

			in_pos = 0
			out_len = 0
			err_len = 0

			// Non-blocking poll loop: feed stdin + drain stdout + drain stderr simultaneously
			while pid_s ~= 0 do
				a5 = 0                          // nfds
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
					mem32[a3 + sys.PollFd.fd] = t0:32
					t1 = sys.POLLOUT
					mem16[a3 + sys.PollFd.events] = t1:32
					t1 = 0
					mem16[a3 + sys.PollFd.revents] = t1:32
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
					mem32[a3 + sys.PollFd.fd] = t0:32
					t1 = sys.POLLIN
					mem16[a3 + sys.PollFd.events] = t1:32
					t1 = 0
					mem16[a3 + sys.PollFd.revents] = t1:32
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
					mem32[a3 + sys.PollFd.fd] = t0:32
					t1 = sys.POLLIN
					mem16[a3 + sys.PollFd.events] = t1:32
					t1 = 0
					mem16[a3 + sys.PollFd.revents] = t1:32
					a5 += 1
				end

				if a5 == 0 then
					break
				end

				// SYS_PPOLL(pfds, nfds, NULL, NULL, SIGSET_SIZE)
				a0 = a4
				a1 = a5
				a2 = 0
				a3 = 0
				a4 = sys.SIGSET_SIZE
				if_arch x86
					xor r10d, r10d
				elseif_arch aarch64
				end
				sys_trap sys.SYS_PPOLL
				if res <s 0 then
					movi @t0, -sys.EINTR
					if res == t0 then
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
					t1:32 = mem16[a4 + sys.PollFd.revents]
					if t1:32 ~= 0 then
						a3 = t1
						a3 &= sys.POLLERR | sys.POLLHUP | _POLLNVAL
						if a3 ~= 0 then
							t0:32 = mem32[stack + frame.in_w]
							a0 = sext32(t0)
							sys_trap sys.SYS_CLOSE
							t0 = -1
							mem32[stack + frame.in_w] = t0:32
						else
							a3 = t1
							a3 &= sys.POLLOUT
							if a3 ~= 0 then
								t0:32 = mem32[stack + frame.in_w]
								a0 = sext32(t0)
								a1 = mem64[opts_s + SpawnIoOpts.stdin_ptr]
								a1 += in_pos
								a2 = mem64[opts_s + SpawnIoOpts.stdin_len]
								a2 -= in_pos
								sys_trap sys.SYS_WRITE
								if res >s 0 then
									in_pos += res
									t0 = mem64[opts_s + SpawnIoOpts.stdin_len]
									if in_pos >=u t0 then
										t0:32 = mem32[stack + frame.in_w]
										a0 = sext32(t0)
										sys_trap sys.SYS_CLOSE
										t0 = -1
										mem32[stack + frame.in_w] = t0:32
									end
								else
									movi @t0, -sys.EAGAIN
									if res ~= t0 then
										movi @t0, -sys.EINTR
										if res ~= t0 then
											t0:32 = mem32[stack + frame.in_w]
											a0 = sext32(t0)
											sys_trap sys.SYS_CLOSE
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
					t1:32 = mem16[a4 + sys.PollFd.revents]
					if t1:32 ~= 0 then
						t0:32 = mem32[stack + frame.out_r]
						a0 = sext32(t0)
						t1 = mem64[opts_s + SpawnIoOpts.stdout_cap]
						if out_len <u t1 then
							a1 = mem64[opts_s + SpawnIoOpts.stdout_buf]
							a1 += out_len
							a2 = t1
							a2 -= out_len
							sys_trap sys.SYS_READ
							if res >s 0 then
								out_len += res
							elseif res == 0 then
								t0:32 = mem32[stack + frame.out_r]
								a0 = sext32(t0)
								sys_trap sys.SYS_CLOSE
								t0 = -1
								mem32[stack + frame.out_r] = t0:32
							else
								movi @t0, -sys.EAGAIN
								if res ~= t0 then
									movi @t0, -sys.EINTR
									if res ~= t0 then
										t0:32 = mem32[stack + frame.out_r]
										a0 = sext32(t0)
										sys_trap sys.SYS_CLOSE
										t0 = -1
										mem32[stack + frame.out_r] = t0:32
									end
								end
							end
						else
							addr_stack @a1, frame.drain
							a2 = 256
							sys_trap sys.SYS_READ
							if res == 0 then
								t0:32 = mem32[stack + frame.out_r]
								a0 = sext32(t0)
								sys_trap sys.SYS_CLOSE
								t0 = -1
								mem32[stack + frame.out_r] = t0:32
							elseif res <s 0 then
								movi @t0, -sys.EAGAIN
								if res ~= t0 then
									movi @t0, -sys.EINTR
									if res ~= t0 then
										t0:32 = mem32[stack + frame.out_r]
										a0 = sext32(t0)
										sys_trap sys.SYS_CLOSE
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
					t1:32 = mem16[a4 + sys.PollFd.revents]
					if t1:32 ~= 0 then
						t0:32 = mem32[stack + frame.err_r]
						a0 = sext32(t0)
						t1 = mem64[opts_s + SpawnIoOpts.stderr_cap]
						if err_len <u t1 then
							a1 = mem64[opts_s + SpawnIoOpts.stderr_buf]
							a1 += err_len
							a2 = t1
							a2 -= err_len
							sys_trap sys.SYS_READ
							if res >s 0 then
								err_len += res
							elseif res == 0 then
								t0:32 = mem32[stack + frame.err_r]
								a0 = sext32(t0)
								sys_trap sys.SYS_CLOSE
								t0 = -1
								mem32[stack + frame.err_r] = t0:32
							else
								movi @t0, -sys.EAGAIN
								if res ~= t0 then
									movi @t0, -sys.EINTR
									if res ~= t0 then
										t0:32 = mem32[stack + frame.err_r]
										a0 = sext32(t0)
										sys_trap sys.SYS_CLOSE
										t0 = -1
										mem32[stack + frame.err_r] = t0:32
									end
								end
							end
						else
							addr_stack @a1, frame.drain
							a2 = 256
							sys_trap sys.SYS_READ
							if res == 0 then
								t0:32 = mem32[stack + frame.err_r]
								a0 = sext32(t0)
								sys_trap sys.SYS_CLOSE
								t0 = -1
								mem32[stack + frame.err_r] = t0:32
							elseif res <s 0 then
								movi @t0, -sys.EAGAIN
								if res ~= t0 then
									movi @t0, -sys.EINTR
									if res ~= t0 then
										t0:32 = mem32[stack + frame.err_r]
										a0 = sext32(t0)
										sys_trap sys.SYS_CLOSE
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
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.out_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.err_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end

			// Drain any pending SIGPIPE (if not already blocked by caller) and restore signal mask
			t0 = mem64[stack + frame.sig_blocked]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.old_mask]
				movi @t1, 1 << (sys.SIGPIPE - 1)
				t0 &= t1
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.zero_ts + sys.Timespec.tv_sec] = t0
					mem64[stack + frame.zero_ts + sys.Timespec.tv_nsec] = t0
					repeat
						addr_stack @a0, frame.pipe_mask
						a1 = 0
						addr_stack @a2, frame.zero_ts
						a3 = sys.SIGSET_SIZE
						if_arch x86
							mov r10, @a3
						elseif_arch aarch64
						end
						sys_trap _SYS_RT_SIGTIMEDWAIT
						movi @t0, -sys.EINTR
					until res ~= t0
				end
				a0 = sys.SIG_SETMASK
				addr_stack @a1, frame.old_mask
				a2 = 0
				a3 = sys.SIGSET_SIZE
				if_arch x86
					mov r10, @a3
				elseif_arch aarch64
				end
				sys_trap sys.SYS_RT_SIGPROCMASK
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
				if_arch x86
					xor r10d, r10d
				elseif_arch aarch64
					mov x3, 0
				end
				sys_trap sys.SYS_WAIT4
				movi @t0, -sys.EINTR
			until res ~= t0

			if res >=s 0 then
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
				res = 0
			end
			goto .done

			.fail_pipes:
			t0:32 = mem32[stack + frame.in_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.in_w]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.out_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.out_w]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.err_r]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			t0:32 = mem32[stack + frame.err_w]
			a0 = sext32(t0)
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			res = mem64[stack + frame.err_ret]

			.done:
		end
		ret
	end

// find_on_path(arg0=name_cstr, arg1=envp, arg2=dst_buf, arg3=cap) -> ret0=len (> 0 && < cap) or 0
// Resolves an executable on POSIX PATH (or directly when name_cstr contains '/').
// Empty PATH components (leading ':', trailing ':', or '::') map to '.' per POSIX.
// Rejects directories and non-regular files (via statx S_IFREG) and checks X_OK via faccessat.
// Never returns a truncated path; writes dst_buf[0] = 0 on failure when dst_buf != NULL && cap >= 1.
find_on_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let name_s @ abi.s0, envp_s @ abi.s1, dst_s @ abi.s2, cap_s @ abi.s3, nlen_s @ abi.s4, path_cur @ abi.s1

		if a2 ~= 0 then
			if a3 >=u 1 then
				t0 = 0
				mem8[a2] = t0
			end
		end

		if a0 == 0 then
			res = 0
			ret
		end
		if a2 == 0 then
			res = 0
			ret
		end
		if a3 <=u 1 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stx: u8[256], end_p: u64, is_last: u64, cand_len: u64, found_len: u64), align 16
			name_s = a0
			envp_s = a1
			dst_s = a2
			cap_s = a3
			t0 = 0
			mem64[stack + frame.found_len] = t0

			// Compute name_len and detect '/'
			nlen_s = 0
			a5 = 0
			a4 = mem8[name_s]
			while a4 ~= 0 do
				if a4:32 == '/' then
					a5 = 1
				end
				nlen_s += 1
				a4 = mem8[name_s + nlen_s]
			end

			if nlen_s ~= 0 then
				if a5 ~= 0 then
					// Name contains '/': check directly without searching PATH
					a0 = nlen_s
					a0 += 1
					if a0 <=u cap_s then
						movi @a0, sys.AT_FDCWD
						a1 = name_s
						a2 = 0
						addr_stack @a4, frame.stx
						if_arch x86
							mov r10d, 1
						elseif_arch aarch64
							mov @a3, 1
						end
						sys_trap sys.SYS_STATX
						if res == 0 then
							a0 = mem16[stack + frame.stx + 28]
							movi @a1, sys.S_IFMT
							a0 &= a1
							movi @a1, sys.S_IFREG
							if a0 == a1 then
								movi @a0, sys.AT_FDCWD
								a1 = name_s
								a2 = 1
								if_arch x86
									xor r10d, r10d
								elseif_arch aarch64
									mov @a3, 0
								end
								sys_trap sys.SYS_FACCESSAT
								if res == 0 then
									a0 = 0
									while a0 <u nlen_s do
										a1 = mem8[name_s + a0]
										mem8[dst_s + a0] = a1
										a0 += 1
									end
									a1 = 0
									mem8[dst_s + nlen_s] = a1
									mem64[stack + frame.found_len] = nlen_s
								end
							end
						end
					end
				else
					// Scan envp for "PATH="
					a2 = envp_s
					path_cur = 0
					if a2 ~= 0 then
						a0 = mem64[a2]
						while a0 ~= 0 do
							a1 = mem8[a0]
							if a1:32 == 'P' then
								a1 = mem8[a0 + 1]
								if a1:32 == 'A' then
									a1 = mem8[a0 + 2]
									if a1:32 == 'T' then
										a1 = mem8[a0 + 3]
										if a1:32 == 'H' then
											a1 = mem8[a0 + 4]
											if a1:32 == '=' then
												path_cur = a0
												path_cur += 5
												break
											end
										end
									end
								end
							end
							a2 += 8
							a0 = mem64[a2]
						end
					end

					if path_cur ~= 0 then
						a0 = mem8[path_cur]
						if a0 ~= 0 then
							a0 = 0
							mem64[stack + frame.is_last] = a0
							while a0 == 0 do
								// Find next ':' or NUL
								t0 = path_cur
								t1 = mem8[t0]
								while t1 ~= 0 do
									if t1:32 == ':' then
										break
									end
									t0 += 1
									t1 = mem8[t0]
								end
								mem64[stack + frame.end_p] = t0
								if t1 == 0 then
									a1 = 1
								else
									a1 = 0
								end
								mem64[stack + frame.is_last] = a1

								a2 = t0
								a2 -= path_cur          // dir_len
								a3 = 0                  // fit_ok

								if a2 == 0 then
									// Empty PATH component -> "./<name>"
									a4 = nlen_s
									a4 += 2
									a5 = a4
									a5 += 1
									if a5 <=u cap_s then
										t0 = '.'
										mem8[dst_s] = t0
										t0 = '/'
										mem8[dst_s + 1] = t0
										a0 = 0
										while a0 <u nlen_s do
											t0 = mem8[name_s + a0]
											a1 = a0
											a1 += 2
											mem8[dst_s + a1] = t0
											a0 += 1
										end
										t0 = 0
										mem8[dst_s + a4] = t0
										mem64[stack + frame.cand_len] = a4
										a3 = 1
									end
								else
									// Non-empty PATH component -> "<dir>/<name>" (avoid double '/')
									a5 = 1
									t1 = a2
									t1 -= 1
									t1 = mem8[path_cur + t1]
									if t1:32 == '/' then
										a5 = 0
									end
									a4 = a2
									a4 += a5
									a4 += nlen_s
									t1 = a4
									t1 += 1
									if t1 <=u cap_s then
										a0 = 0
										while a0 <u a2 do
											t0 = mem8[path_cur + a0]
											mem8[dst_s + a0] = t0
											a0 += 1
										end
										if a5 ~= 0 then
											t0 = '/'
											mem8[dst_s + a0] = t0
											a0 += 1
										end
										a1 = 0
										while a1 <u nlen_s do
											t0 = mem8[name_s + a1]
											mem8[dst_s + a0] = t0
											a0 += 1
											a1 += 1
										end
										t0 = 0
										mem8[dst_s + a0] = t0
										mem64[stack + frame.cand_len] = a4
										a3 = 1
									end
								end

								if a3 ~= 0 then
									movi @a0, sys.AT_FDCWD
									a1 = dst_s
									a2 = 0
									addr_stack @a4, frame.stx
									if_arch x86
										mov r10d, 1
									elseif_arch aarch64
										mov @a3, 1
									end
									sys_trap sys.SYS_STATX
									if res == 0 then
										a0 = mem16[stack + frame.stx + 28]
										movi @a1, sys.S_IFMT
										a0 &= a1
										movi @a1, sys.S_IFREG
										if a0 == a1 then
											movi @a0, sys.AT_FDCWD
											a1 = dst_s
											a2 = 1
											if_arch x86
												xor r10d, r10d
											elseif_arch aarch64
												mov @a3, 0
											end
											sys_trap sys.SYS_FACCESSAT
											if res == 0 then
												t0 = mem64[stack + frame.cand_len]
												mem64[stack + frame.found_len] = t0
												break
											end
										end
									end
								end

								a0 = mem64[stack + frame.is_last]
								if a0 == 0 then
									path_cur = mem64[stack + frame.end_p]
									path_cur += 1
								end
							end
						end
					end
				end
			end

			t0 = mem64[stack + frame.found_len]
			if t0 == 0 then
				t1 = 0
				mem8[dst_s] = t1
			end
			res = t0
		end
		ret
	end

end
