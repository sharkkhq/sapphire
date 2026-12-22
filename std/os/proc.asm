// std/os/proc.asm — Layer 2: Unified Cross-OS Zero-Byte Process Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)       -> std/os/linux_proc.asm
//   - macOS  (`darwin_a64`, `darwin_x64`)  -> std/os/darwin_proc.asm
//   - Win64  (`win64_x64`, `win64_a64`)    -> std/os/win32_proc.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS Aliases:
//   exit, find_on_path, pipe_create, spawn_io (all 6 targets), setsid & spawn_capture (linux, darwin)
// Plus OS-native process/descriptor exports forwarded directly without thunks.

module_version 1, 0, 0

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

if_abi linux
	import "../abi/linux.asm" as sys
	import "linux_proc.asm" as impl

	alias find_on_path    = impl.find_on_path
	alias pipe_create     = impl.pipe_create
	alias fork            = impl.fork
	alias execve          = impl.execve
	alias wait4           = impl.wait4
	alias kill            = impl.kill
	alias getppid         = impl.getppid
	alias getpid          = impl.getpid
	alias getuid          = impl.getuid
	alias geteuid         = impl.geteuid
	alias getgid          = impl.getgid
	alias getegid         = impl.getegid
	alias get_ids         = impl.get_ids
	alias sigpipe_set     = impl.sigpipe_set
	alias getrusage       = impl.getrusage
	alias rlimit_op       = impl.rlimit_op
	alias dup2            = impl.dup2
	alias dup3            = impl.dup3
	alias fcntl           = impl.fcntl
	alias setsid          = impl.setsid
	alias detached_query  = impl.detached_query
	alias spawn_detached  = impl.spawn_detached
	alias detached_close  = impl.detached_close
	alias spawn_capture   = impl.spawn_capture
	// hydro: function spawn_io(exe_path: *const u8, argv: *const u64, envp: *const u64, opts: *SpawnIoOpts): i64
	alias spawn_io        = impl.spawn_io
	alias rt_sigaction    = impl.rt_sigaction
	alias rt_sigprocmask  = impl.rt_sigprocmask
	alias eventfd2        = impl.eventfd2
	alias signalfd4       = impl.signalfd4
	alias timerfd_create  = impl.timerfd_create
	alias timerfd_settime = impl.timerfd_settime

	// hydro: function exit(code: i64)
	contract exit
		inputs    abi.arg0
		outputs   none
		clobbers  abi.arg0, abi.syscall_clobbers, flags
		stack_max 0
		noreturn
	end

	region text, align=16
		emit impl.text

	align 4
	exit:
		do
			sys_trap sys.SYS_EXIT_GROUP
		end
	end
elseif_abi darwin
	import "../abi/darwin.asm" as dar
	import "darwin_proc.asm" as impl

	alias find_on_path  = impl.find_on_path
	alias pipe_create   = impl.pipe_create
	alias fork          = impl.fork
	alias execve        = impl.execve
	alias wait4         = impl.wait4
	alias kill          = impl.kill
	alias getppid       = impl.getppid
	alias getpid        = impl.getpid
	alias getuid        = impl.getuid
	alias geteuid       = impl.geteuid
	alias getgid        = impl.getgid
	alias getegid       = impl.getegid
	alias get_ids       = impl.get_ids
	alias sigpipe_set   = impl.sigpipe_set
	alias getrusage     = impl.getrusage
	alias rlimit_op     = impl.rlimit_op
	alias dup2          = impl.dup2
	alias fcntl         = impl.fcntl
	alias setsid        = impl.setsid
	alias detached_query = impl.detached_query
	alias spawn_detached = impl.spawn_detached
	alias detached_close = impl.detached_close
	alias spawn_capture = impl.spawn_capture
	// hydro: function spawn_io(exe_path: *const u8, argv: *const u64, envp: *const u64, opts: *SpawnIoOpts): i64
	alias spawn_io      = impl.spawn_io

	contract exit
		inputs    abi.arg0
		outputs   none
		clobbers  abi.arg0, abi.ret0, abi.syscall_clobbers, flags
		stack_max 0
		noreturn
	end

	region text, align=16
		emit impl.text

	if_arch aarch64
		align 4
		exit:
			mov x16, dar.SYS_EXIT
			svc 0x80
		elseif_arch x86_64
			align 16
		exit:
			mov eax, 0x2000000 | dar.SYS_EXIT
			syscall
		else
			assert 0
	end
	end
elseif_abi win64
	import "win32_proc.asm" as impl
	import "win32_proc_detached.asm" as detached_impl

	alias find_on_path     = impl.find_on_path
	alias pipe_create      = impl.pipe_create
	alias pipe_set_inherit = impl.pipe_set_inherit
	alias spawn            = impl.spawn
	alias spawn_stdio      = impl.spawn_stdio
	alias detached_query   = detached_impl.detached_query
	alias spawn_detached   = detached_impl.spawn_detached
	alias detached_close   = detached_impl.detached_close
	// hydro: function spawn_io(exe_path: *const u8, argv: *const u64, envp: *const u64, opts: *SpawnIoOpts): i64
	alias spawn_io         = impl.spawn_io
	alias wait             = impl.wait
	alias wait_multiple    = impl.wait_multiple
	alias exit_code        = impl.exit_code
	alias terminate        = impl.terminate
	alias close            = impl.close
	alias env_get          = impl.env_get
	alias env_set          = impl.env_set

	contract iat_ExitProcess
		callback
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, flags
			stack_max 0
			noreturn
		end

		contract exit
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, abi.lr, flags
			stack_max 48
			noreturn
		end

		region text, align=16
			emit impl.text
			emit detached_impl.text

		if_arch aarch64
			align 4
			exit:
				tail [iat_ExitProcess] using x8
			elseif_arch x86_64
				align 16
			exit:
				frame outargs 32 align 16
					call [iat_ExitProcess] // advise:contract iat_ExitProcess
				end
			else
				assert 0
		end
		end

		dll_import wproc_exit, "KERNEL32.dll"
			ExitProcess
		end

		region iat, align=8
			emit impl.iat
			emit detached_impl.iat
			emit wproc_exit_iat
		end

		region idt, align=4
			emit impl.idt
			emit detached_impl.idt
			emit wproc_exit_idt
		end

		region rdata, align=8
			emit impl.rdata
			emit detached_impl.rdata
			emit wproc_exit_rdata
		end
	end
