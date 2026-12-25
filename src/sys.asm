// System runtime, bump allocator, I/O, formatting, strings, paths, diagnostics

if_abi win64_a64
	import "std/os/vm.asm" as vm
	import "std/os/fs.asm" as hostfs
	import "std/os/io.asm" as hostio
	import "std/abi/win32.asm" as hostw32
elseif_abi darwin_a64
	import "std/abi/darwin.asm" as dsys
else
	import "std/abi/linux.asm" as lsys
end

include once "src/sys_common.asm" as sysc
alias SolverProc = sysc.SolverProc
SP_PID    = sysc.SP_PID
SP_IN_WR  = sysc.SP_IN_WR
SP_OUT_RD = sysc.SP_OUT_RD
SP_EXE    = sysc.SP_EXE
SP_OBUF   = sysc.SP_OBUF
SP_OCAP   = sysc.SP_OCAP
SP_SIZE   = sysc.SP_SIZE

alias SpawnPipeArgs = sysc.SpawnPipeArgs
SPA_EXE     = sysc.SPA_EXE
SPA_ARGV    = sysc.SPA_ARGV
SPA_IN_BUF  = sysc.SPA_IN_BUF
SPA_IN_LEN  = sysc.SPA_IN_LEN
SPA_OUT_BUF = sysc.SPA_OUT_BUF
SPA_OUT_LEN = sysc.SPA_OUT_LEN
SPA_TIMEOUT = sysc.SPA_TIMEOUT
SPA_SIZE    = sysc.SPA_SIZE

alias solver_proc_init     = sysc.solver_proc_init
alias strlen               = sysc.strlen
alias strcmp               = sysc.strcmp
alias streq                = sysc.streq
alias tolower_char         = sysc.tolower_char
alias strcaseeq            = sysc.strcaseeq
alias is_ident_start       = sysc.is_ident_start
alias is_ident_char        = sysc.is_ident_char
alias is_valid_ident       = sysc.is_valid_ident
alias parse_u64            = sysc.parse_u64
alias parse_i64            = sysc.parse_i64
alias i128_fits_signed     = sysc.i128_fits_signed
alias i128_fits_unsigned   = sysc.i128_fits_unsigned
alias i128_fits_data_width = sysc.i128_fits_data_width
alias i128_cmp             = sysc.i128_cmp
alias str_has_char         = sysc.str_has_char
alias parse_u16_dec_slice  = sysc.parse_u16_dec_slice
alias semver_caret_matches = sysc.semver_caret_matches
alias buf_append_cstr      = sysc.buf_append_cstr
alias buf_append_u64       = sysc.buf_append_u64
alias hex_digits           = sysc.hex_digits

if_abi win64_a64
	// Keep the compiler's narrow syscall contracts across Win32 calls.
	contract _host_operation
		callback
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0, abi.ret1, abi.arg2, abi.arg3
		clobbers abi.volatile, abi.lr, flags
		stack_net 0
	end
	contract _host_call
		inputs abi.arg0, abi.arg1, abi.arg2, x8
		outputs abi.ret0, abi.ret1, abi.arg2, abi.arg3
		clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
		stack_net 0
	end
	align 4
	_host_call:
		frame save x4..x17, x30, align 16
			bl _host_vectors
		end
		ret
	contract _host_vectors
		inputs abi.arg0, abi.arg1, abi.arg2, x8
		outputs abi.ret0, abi.ret1, abi.arg2, abi.arg3
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
	_host_vectors:
		frame save x30, outargs 384, align 16
			stp q0, q1, [sp, 0]
			stp q2, q3, [sp, 32]
			stp q4, q5, [sp, 64]
			stp q6, q7, [sp, 96]
			stp q16, q17, [sp, 128]
			stp q18, q19, [sp, 160]
			stp q20, q21, [sp, 192]
			stp q22, q23, [sp, 224]
			stp q24, q25, [sp, 256]
			stp q26, q27, [sp, 288]
			stp q28, q29, [sp, 320]
			stp q30, q31, [sp, 352]
			blr x8 // advise:contract _host_operation
			ldp q0, q1, [sp, 0]
			ldp q2, q3, [sp, 32]
			ldp q4, q5, [sp, 64]
			ldp q6, q7, [sp, 96]
			ldp q16, q17, [sp, 128]
			ldp q18, q19, [sp, 160]
			ldp q20, q21, [sp, 192]
			ldp q22, q23, [sp, 224]
			ldp q24, q25, [sp, 256]
			ldp q26, q27, [sp, 288]
			ldp q28, q29, [sp, 320]
			ldp q30, q31, [sp, 352]
		end
		ret
end

if_const cli_defined(SAP_WINDOWS_X64)
	WINDOWS_HOST = 1
elseif_abi win64_a64
	WINDOWS_HOST = 1
else
	WINDOWS_HOST = 0
end
if_const WINDOWS_HOST
	ALT_SEPARATOR = 92
else
	ALT_SEPARATOR = '/'
end

if_const WINDOWS_HOST
contract exit
	inputs    abi.arg0
	clobbers  abi.volatile, abi.lr, flags
	noreturn
end
contract write_fd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, abi.syscall_clobbers, flags
	stack_net 0
end
contract write_cstr
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
	stack_net 0
end
contract write_dec
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract diag_err
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
else
contract exit
	inputs    abi.arg0
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	noreturn
end
contract write_fd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end
contract write_cstr
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
	stack_max 96
	stack_net 0
end
contract write_dec
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract diag_err
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 176
	stack_net 0
end
end
contract read_file
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

if_const WINDOWS_HOST
contract read_stdin_chunk
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.syscall_clobbers, flags
	stack_net 0
end
else
contract read_stdin_chunk
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
end
contract read_file_ex
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
if_const WINDOWS_HOST
contract mmap_anon
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
contract munmap_anon
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
else
contract mmap_anon
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end
contract munmap_anon
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end
end
contract out_ensure
	inputs    abi.arg0, state
	clobbers  flags
	stack_net 0
end
if_const WINDOWS_HOST
contract write_file
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_net 0
end
contract file_exists
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_net 0
end
contract getcwd
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_net 0
end
contract readlink_exe
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract canon_path
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract out_overflow_fatal
	inputs    state
	clobbers  abi.volatile, abi.lr, flags
	noreturn
end
else
contract write_file
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 112
	stack_net 0
end
contract file_exists
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract getcwd
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract readlink_exe
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract canon_path
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end
contract out_overflow_fatal
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
	noreturn
end
end

contract alloc
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract dep_record
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end
contract out_push_byte
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract out_push_u16
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_net 0
end
contract out_push_u32
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_net 0
end
contract out_push_u64
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_net 0
end
contract out_bytes
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_net 0
end
contract out_fill
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_net 0
end
contract out_cstr
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
	stack_max 48
	stack_net 0
end
contract out_json_str
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract out_json_cstr
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract out_hex
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_max 80
	stack_net 0
end
contract out_hex_raw
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_max 64
	stack_net 0
end
contract out_hex_pad
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_max 48
	stack_net 0
end
contract out_dec
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
contract out_shex
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_max 96
	stack_net 0
end
contract strndup
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 144
	stack_net 0
end
contract strdup_lower
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 144
	stack_net 0
end
contract path_dirname
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 176
	stack_net 0
end
contract path_join
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 192
	stack_net 0
end
contract path_module_name
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 176
	stack_net 0
end
contract path_normalize
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 224
	stack_net 0
end
contract str_join_dot
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 160
	stack_net 0
end
contract out_hex_bytes
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
if_const WINDOWS_HOST
else
contract open_dir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract close_fd
	inputs    abi.arg0
	clobbers  abi.arg0, abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
end
contract list_dir
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract format_semver_err
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
if_const WINDOWS_HOST
contract is_dir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract mkdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
	stack_net 0
end
else
contract is_dir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end
contract mkdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
end
contract chmod_exec
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract mkdir_p
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
if_const WINDOWS_HOST
contract rename_file
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_net 0
end
contract unlink_file
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
	stack_net 0
end
contract rmdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
	stack_net 0
end
contract getpid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_net 0
end
else
contract rename_file
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract unlink_file
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract rmdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract getpid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
end
if_const cli_defined(SAP_WINDOWS_X64)
contract spawn_wait
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
else
contract spawn_wait
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
end
if_const WINDOWS_HOST
else
contract _mono_ms
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
contract _sleep_ms
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
contract _sigpipe_set
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
end
if_const WINDOWS_HOST
contract spawn_pipe
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract find_solver
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
else
contract spawn_pipe
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract find_solver
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end
end
contract solver_proc_close
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract _sp_find_sentinel
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract solver_proc_query
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
if_abi win64_a64
contract _win_write_fd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_read_stdin_chunk
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_read_file_ex
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_mmap_anon
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_munmap_anon
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_write_file
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_file_exists
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_getcwd
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_readlink_exe
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_list_dir
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_is_dir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_mkdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_rename_file
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_unlink_file
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_rmdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_getpid
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_spawn_wait
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _win_spawn_pipe
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end
contract _full_path
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
end


align 4
if_const cli_defined(SAP_WINDOWS_X64)
	include once "sys_windows_x64.asm" as wx
	alias exit = wx.exit
	alias mmap_anon = wx.mmap_anon
	alias munmap_anon = wx.munmap_anon
	alias write_fd = wx.write_fd
	alias write_file = wx.write_file
	alias file_exists = wx.file_exists
	alias getcwd = wx.getcwd
	alias readlink_exe = wx.readlink_exe
	alias is_dir = wx.is_dir
	alias mkdir_one = wx.mkdir_one
	alias rename_file = wx.rename_file
	alias unlink_file = wx.unlink_file
	alias rmdir_one = wx.rmdir_one
	alias chmod_exec = wx.chmod_exec
	alias list_dir = wx.list_dir
	alias getpid = wx.getpid
	alias temp_file = wx.temp_file
	alias spawn_wait = wx.spawn_wait
	alias spawn_pipe = wx.spawn_pipe
	alias solver_proc_close = wx.solver_proc_close
	alias solver_proc_query = wx.solver_proc_query
	alias read_stdin_chunk = wx.read_stdin_chunk
else
// exit(arg0=code)
exit:
	do
		let code @ abi.arg0
		if_abi win64_a64
			tail [spine.iat_ExitProcess] using x8
		elseif_abi darwin_a64
			mov x16, sapphire.SYS_EXIT
			svc 0x80
		elseif_arch aarch64
			mov x8, sapphire.SYS_EXIT
			svc 0
		elseif_arch x86
			mov eax, sapphire.SYS_EXIT
			syscall
		end
	end

// mmap_anon(arg0=bytes) -> ret0=zeroed 16KiB-aligned anonymous RW mapping (fatals on failure)
align 4
mmap_anon:
if_abi win64_a64
	frame save x8, x30, align 16
		mov x1, 0
		mov x2, 0
		adr x8, _win_mmap_anon
		bl _host_call
	end
	ret
_win_mmap_anon:
end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let t0 @ abi.t0
		let s_sz @ abi.s0
		frame save abi.lr, abi.s0, locals(saved_sys: u64, saved_ptr: u64), align 16
			if_abi darwin_a64
				str x16, [sp, frame.saved_sys]
			elseif_arch aarch64
				str x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
			s_sz := a0
			if s_sz == 0 then
				movi @s_sz, 0x4000
			else
				movi @t0, 0x3fff
				t0 += s_sz
				if t0 <u s_sz then
					goto .oom
				end
				s_sz := t0
				movi @t0, ~0x3fff
				s_sz &= t0
			end
			if_abi win64_a64
				mov x0, @s_sz
				bl vm.alloc_rw
				cbz x0, .oom
			elseif_abi darwin_a64
				mov x0, 0
				mov x1, @s_sz
				mov x2, sapphire.PROT_RW
				mov x3, sapphire.MAP_PRIV_ANON
				mov x4, -1
				mov x5, 0
				mov x16, sapphire.SYS_MMAP
				svc 0x80
				b.cs .oom
			elseif_arch aarch64
				mov x0, 0
				mov x1, @s_sz
				mov x2, sapphire.PROT_RW
				mov x3, sapphire.MAP_PRIV_ANON
				mov x4, -1
				mov x5, 0
				mov x8, sapphire.SYS_MMAP
				svc 0
				cmn x0, 4096
				b.hi .oom
			elseif_arch x86
				xor edi, edi
				mov rsi, @s_sz
				mov edx, sapphire.PROT_RW
				mov r10d, sapphire.MAP_PRIV_ANON
				mov r8, -1
				xor r9d, r9d
				mov eax, sapphire.SYS_MMAP
				syscall
				cmp rax, -4096
				ja .oom
			end
			movi @t0, 2097152
			if s_sz >=u t0 then
				if_abi win64_a64
				elseif_abi darwin_a64
				elseif_arch aarch64
					str x0, [sp, frame.saved_ptr]
					mov x1, @s_sz
					mov x2, 14
					mov x8, 233
					svc 0
					ldr x0, [sp, frame.saved_ptr]
				elseif_arch x86
					mov [rsp + frame.saved_ptr], rax
					mov rdi, rax
					mov rsi, @s_sz
					mov edx, 14
					mov eax, 28
					syscall
					mov rax, [rsp + frame.saved_ptr]
				end
			end
			if_abi darwin_a64
				ldr x16, [sp, frame.saved_sys]
			elseif_arch aarch64
				ldr x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
			goto .ret
		.oom:
			a0 = 2
			addr.near @a1, .s_mmap_oom
			invoke write_cstr
			a0 = 2
			invoke exit
		.ret:
		end
		ret
	end
.s_mmap_oom: byte "fatal: out of memory (mmap failed)\n", 0

align 4
// munmap_anon(arg0=ptr, arg1=bytes)
munmap_anon:
if_abi win64_a64
	frame save x8, x30, align 16
		mov x2, 0
		adr x8, _win_munmap_anon
		bl _host_call
	end
	ret
_win_munmap_anon:
end
	if_abi win64_a64
		cbz x0, .done
		cbz x1, .done
		b vm.free
	.done:
		ret
	else
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let s_p @ abi.s0, s_sz @ abi.s1
		frame save abi.s0, abi.s1, locals(saved_sys: u64), align 16
			if_abi darwin_a64
				str x16, [sp, frame.saved_sys]
			elseif_arch aarch64
				str x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
			s_p := a0
			s_sz := a1
			if s_p ~= 0 then
				if s_sz ~= 0 then
					movi @t0, 0x3fff
					s_sz += t0
					movi @t0, ~0x3fff
					s_sz &= t0
					if_abi darwin_a64
						mov x0, @s_p
						mov x1, @s_sz
						mov x16, sapphire.SYS_MUNMAP
						svc 0x80
					elseif_arch aarch64
						mov x0, @s_p
						mov x1, @s_sz
						mov x8, sapphire.SYS_MUNMAP
						svc 0
					elseif_arch x86
						mov rdi, @s_p
						mov rsi, @s_sz
						mov eax, sapphire.SYS_MUNMAP
						syscall
					end
				end
			end
			if_abi darwin_a64
				ldr x16, [sp, frame.saved_sys]
			elseif_arch aarch64
				ldr x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
		end
		ret
	end
	end

align 4
end
// alloc(arg0=size) -> ret0=zeroed 8-byte aligned pointer (chains mmap slabs on demand)
alloc:
	do
		let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_sz @ abi.s0, s_slab @ abi.s1
		assert_distinct next, res
		sz += 7
		if sz <u 8 then
			if sz ~= 7 then
				sz = -1
				goto .slow
			end
			sz = 8
		end
		sz &= ~7
		cur = mem64[state + sapphire.ST_ARENA_CUR]
		next = cur
		next += sz
		endp = mem64[state + sapphire.ST_ARENA_END]
		if next >=u cur then
			if next <=u endp then
				mem64[state + sapphire.ST_ARENA_CUR] = next
				res = cur
				ret
			end
		end
		.slow:
		// Slow path: allocate a fresh anonymous RW slab via mmap_anon and link into ST_SLAB_HEAD
		frame save abi.lr, abi.s0, abi.s1, locals(sv_a4: u64, sv_a5: u64, sv_t0: u64, sv_t1: u64), align 16
			if_arch x86
				push r8
				push r9
				push r10
				push r11
			elseif_arch aarch64
				str x4, [sp, frame.sv_a4]
				str x5, [sp, frame.sv_a5]
				str x9, [sp, frame.sv_t0]
				str x10, [sp, frame.sv_t1]
			end
			s_sz := sz
			movi @t0, 0x7fffffffffffffff
			if s_sz >=u t0 then
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke exit
			end
			movi @s_slab, sapphire.ARENA_SLAB_MIN
			t0 = sapphire.SLAB_HDR_SIZE
			t0 += s_sz
			if t0 <u s_sz then
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke exit
			end
			if t0 >u s_slab then
				s_slab := t0
			end
			movi @t0, 0x3fff
			t0 += s_slab
			if t0 <u s_slab then
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke exit
			end
			s_slab := t0
			movi @t0, ~0x3fff
			s_slab &= t0
			sz := s_slab
			invoke mmap_anon
			t0 = mem64[state + sapphire.ST_SLAB_HEAD]
			if t0 ~= 0 then
				mem64[t0 + 16] = res
			end
			mem64[res] = t0
			mem64[res + 8] = s_slab
			mem64[state + sapphire.ST_SLAB_HEAD] = res
			// Return slab + SLAB_HDR_SIZE; only replace active bump slab if new tail is larger than old remaining space
			endp := res
			endp += s_slab
			res += sapphire.SLAB_HDR_SIZE
			cur := res
			cur += s_sz
			t0 = endp
			t0 -= cur
			t1 = mem64[state + sapphire.ST_ARENA_END]
			next = mem64[state + sapphire.ST_ARENA_CUR]
			t1 -= next
			if t0 >u t1 then
				mem64[state + sapphire.ST_ARENA_CUR] = cur
				mem64[state + sapphire.ST_ARENA_END] = endp
			end
			if_arch x86
				pop r11
				pop r10
				pop r9
				pop r8
			elseif_arch aarch64
				ldr x10, [sp, frame.sv_t1]
				ldr x9, [sp, frame.sv_t0]
				ldr x5, [sp, frame.sv_a5]
				ldr x4, [sp, frame.sv_a4]
			end
		end
		ret
	end
.s_oom: byte "fatal: out of arena memory\n", 0

align 4
// write_fd(arg0=fd, arg1=buf, arg2=len) -> ret0=0 on complete write, -1 on error
if_const cli_defined(SAP_WINDOWS_X64)
else
write_fd:
if_abi win64_a64
	adr x8, _win_write_fd
	b _host_call
_win_write_fd:
end
	if_abi win64_a64
		do
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke hostio.write_all
				if res >=s 0 then
					res = 0
				else
					res = -1
				end
			end
			ret
		end
	else
	do
		let fd @ abi.s0, buf @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, nw @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			fd = a0
			buf = a1
			rem = a2
			nw = 0
			while rem ~= 0 do
				a0 = fd
				a1 = buf
				a2 = rem
				if_abi darwin_a64
					mov x16, sapphire.SYS_WRITE
					svc 0x80
					b.cc .wfd_ok
					neg x0, x0
					.wfd_ok:
				elseif_arch aarch64
					mov x8, sapphire.SYS_WRITE
					svc 0
				elseif_arch x86
					mov eax, sapphire.SYS_WRITE
					syscall
				end
				if nw <=s 0 then
					a3 = -4
					if nw == a3 then
						continue
					end
					nw = -1
					break
				end
				buf += nw
				rem -= nw
			end
			if rem == 0 then
				nw = 0
			end
		end
		ret
	end
	end

end
// write_cstr(arg0=fd, arg1=cstr)
write_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let fd @ abi.s0, str_p @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			fd = a0
			str_p = a1
			a0 = str_p
			invoke strlen
			a2 = res
			a0 = fd
			a1 = str_p
			invoke write_fd
		end
		ret
	end

// write_dec(arg0=fd, arg1=signed i64)
write_dec:
	do
		let fd @ abi.s0
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0, is_neg @ abi.t1
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		assert_distinct is_neg, q
		assert_distinct is_neg, rem
		frame save abi.lr, abi.s0, locals(buf: u8[33]), align 16
			fd = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			is_neg = 0
			if val <s 0 then
				val = -val
				is_neg = 1
			end
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @rem, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
				end
				rem:32 += '0'
				ptr -= 1
				mem8[ptr] = rem
				val = q
			until val == 0
			if is_neg ~= 0 then
				rem:32 = '-'
				ptr -= 1
				mem8[ptr] = rem
			end
			a0 = fd
			val = ptr
			end_p -= ptr
			rem = end_p
			invoke write_fd
		end
		ret
	end

// dep_record(arg0=path) — records a read input file path (normalized + deduplicated) for --depfile
dep_record:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2, idx @ abi.t0, new_list @ abi.t1
		let res @ abi.ret0
		let norm @ abi.s0, list @ abi.s1, len @ abi.s2, i @ abi.s3, cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			invoke path_normalize
			norm = res
			list = mem64[state + sapphire.ST_DEP_LIST]
			len = mem64[state + sapphire.ST_DEP_LEN]
			i = 0
			while i <s len do
				a0 = norm
				a1 = mem64[list + i * 8]
				invoke streq
				if res ~= 0 then
					break
				end
				i += 1
			end
			if i >=s len then
				cap = mem64[state + sapphire.ST_DEP_CAP]
				if len >=s cap then
					if cap == 0 then
						cap = 256
					else
						cap <<= 1
					end
					a0 = cap
					a0 <<= 3
					invoke alloc
					new_list = res
					idx = 0
					while idx <s len do
						tmp = mem64[list + idx * 8]
						mem64[new_list + idx * 8] = tmp
						idx += 1
					end
					list = new_list
					mem64[state + sapphire.ST_DEP_LIST] = list
					mem64[state + sapphire.ST_DEP_CAP] = cap
				end
				mem64[list + len * 8] = norm
				len += 1
				mem64[state + sapphire.ST_DEP_LEN] = len
			end
		end
		ret
	end

// read_file(arg0=path) -> ret0=buf (NUL terminated, 0 on error), ret1=len
read_file:
	do
		let a1 @ abi.arg1
		a1 = 0
		tail_invoke read_file_ex
	end

if_const cli_defined(SAP_WINDOWS_X64)
	alias _open_read = wx.open_read
	alias _file_read = wx.read
	alias _file_close = wx.close
elseif_arch x86
contract _open_read
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _file_read
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _file_close
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
_open_read:
	mov rsi, rdi
	mov rdi, sapphire.AT_FDCWD
	xor edx, edx
	xor r10d, r10d
	mov eax, sapphire.SYS_OPENAT
	syscall
	ret
_file_read:
	mov eax, sapphire.SYS_READ
	syscall
	ret
_file_close:
	mov eax, sapphire.SYS_CLOSE
	syscall
	ret
end

// read_file_ex(arg0=path, arg1=tmp_mmap_mode) -> ret0=buf (0 on error), ret1=len, arg2=mmap_cap (0 if arena-allocated)
read_file_ex:
if_abi win64_a64
	mov x2, 0
	adr x8, _win_read_file_ex
	b _host_call
_win_read_file_ex:
end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res0 @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, buf @ abi.s1, cap @ abi.s2, total @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sbuf: u8[3584], sv_buf: u64, sv_cap: u64, sv_own: u64, sv_tmp: u64, sv_stdin: u64), align 16
			path = a0
			mem64[stack + frame.sv_tmp] = a1
			t0 = 0
			mem64[stack + frame.sv_cap] = t0
			mem64[stack + frame.sv_stdin] = t0
			t0:32 = mem8[path]
			if t0:32 == '-' then
				t0:32 = mem8[path + 1]
				if t0:32 == 0 then
					res0 = mem64[state + sapphire.ST_STDIN_BUF]
					if res0 ~= 0 then
						res1 = mem64[state + sapphire.ST_STDIN_LEN]
						a3 = 0
						goto .rf_ret
					end
					t0 = 1
					mem64[stack + frame.sv_stdin] = t0
					t0 = 0
					mem64[stack + frame.sv_tmp] = t0
					fd = 0
					goto .rf_opened
				end
			end
			if_abi win64_a64
				mov x0, @path
				bl hostfs.open_ro
			elseif_abi darwin_a64
				mov x1, @path
				mov x0, sapphire.AT_FDCWD
				mov x2, sapphire.O_RDONLY
				mov x3, 0
				mov x16, sapphire.SYS_OPENAT
				svc 0x80
				b.cc .rf_o_ok
				neg x0, x0
				.rf_o_ok:
			elseif_arch aarch64
				mov x1, @path
				mov x0, sapphire.AT_FDCWD
				mov x2, sapphire.O_RDONLY
				mov x3, 0
				mov x8, sapphire.SYS_OPENAT
				svc 0
			elseif_arch x86
				mov rdi, @path
				call _open_read
			end
			if res0 <s 0 then
				res0 = 0
				res1 = 0
				a3 = 0
				goto .rf_ret
			end
			fd = res0

			.rf_opened:
			// Fast path: read up to 3584 B into stack buffer (zero mmap for small files)
			addr_stack @buf, frame.sbuf
			movi @cap, 3584
			total = 0
			while total <u cap do
				a2 = cap
				a2 -= total
				a1 = buf
				a1 += total
				if_abi win64_a64
					mov x0, @fd
					cbz x0, .wrf_stdin1
					bl hostfs.read
					b .wrf_read1
				.wrf_stdin1:
					mov x0, x1
					mov x1, x2
					bl read_stdin_chunk
				.wrf_read1:
				elseif_abi darwin_a64
					mov x0, @fd
					mov x16, sapphire.SYS_READ
					svc 0x80
					b.cc .rf_r1_ok
					neg x0, x0
					.rf_r1_ok:
				elseif_arch aarch64
					mov x0, @fd
					mov x8, sapphire.SYS_READ
					svc 0
				elseif_arch x86
					mov rdi, @fd
					call _file_read
				end
				if res0 == 0 then
					break
				end
				if res0 <s 0 then
					a3 = -4
					if res0 == a3 then
						continue
					end
					goto .rf_err_close
				end
				total += res0
			end

			if total <u cap then
				// Small file (< 16 KiB): close fd (unless stdin), allocate exact total + 1 bytes, copy from stack
				t0 = mem64[stack + frame.sv_stdin]
				if t0 == 0 then
					if_abi win64_a64
						mov x0, @fd
						bl hostfs.close
					elseif_abi darwin_a64
						mov x0, @fd
						mov x16, sapphire.SYS_CLOSE
						svc 0x80
					elseif_arch aarch64
						mov x0, @fd
						mov x8, sapphire.SYS_CLOSE
						svc 0
					elseif_arch x86
						mov rdi, @fd
						call _file_close
					end
				end
				a0 = total
				a0 += 1
				invoke alloc
				a1 = buf
				a2 = res0
				buf = res0
				a3 = total
				while a3 >=u 8 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				while a3 ~= 0 do
					t0 = mem8[a1]
					mem8[a2] = t0
					a1 += 1
					a2 += 1
					a3 -= 1
				end
				t0 = 0
				mem8[a2] = t0
				goto .rf_done
			end

			// Borrow for arena reads, transfer ownership for temporary reads.
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_LEX_SCRATCH]
				if t0 ~= 0 then
					cap = mem64[state + sapphire.ST_LEX_SCRATCH_CAP]
					t1 = mem64[stack + frame.sv_tmp]
					mem64[stack + frame.sv_own] = t1
					if t1 ~= 0 then
						t1 = 0
						mem64[state + sapphire.ST_LEX_SCRATCH] = t1
						mem64[state + sapphire.ST_LEX_SCRATCH_CAP] = t1
					end
					res0 = t0
					goto .rf_big_copy
				end
			end
			movi @cap, 262144
			a0 = cap
			invoke mmap_anon
			t0 = 1
			mem64[stack + frame.sv_own] = t0
			.rf_big_copy:
			a1 = buf
			a2 = res0
			buf = res0
			movi @a3, 3584
			while a3 ~= 0 do
				t0 = mem64[a1]
				mem64[a2] = t0
				a1 += 8
				a2 += 8
				a3 -= 8
			end

			.rf_big_lp:
			if total >=u cap then
				t0 = cap
				movi @t1, 0x4000000000000000
				if t0 >=u t1 then
					goto .rf_err_unmap
				end
				t0 <<= 1
				mem64[stack + frame.sv_cap] = t0
				a0 = t0
				invoke mmap_anon
				mem64[stack + frame.sv_buf] = res0
				a1 = buf
				a2 = res0
				a3 = total
				while a3 >=u 8 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				while a3 ~= 0 do
					t0 = mem8[a1]
					mem8[a2] = t0
					a1 += 1
					a2 += 1
					a3 -= 1
				end
				t0 = mem64[stack + frame.sv_own]
				if t0 ~= 0 then
					a0 = buf
					a1 = cap
					invoke munmap_anon
				end
				t0 = 1
				mem64[stack + frame.sv_own] = t0
				buf = mem64[stack + frame.sv_buf]
				cap = mem64[stack + frame.sv_cap]
			end
			a2 = cap
			a2 -= total
			a1 = buf
			a1 += total
			if_abi win64_a64
				mov x0, @fd
				cbz x0, .wrf_stdin2
				movi x9, 0x40000000
				cmp x2, x9
				csel x2, x2, x9, lo
				bl hostfs.read
				b .wrf_read2
			.wrf_stdin2:
				mov x0, x1
				mov x1, x2
				bl read_stdin_chunk
			.wrf_read2:
			elseif_abi darwin_a64
				mov x0, @fd
				mov x16, sapphire.SYS_READ
				svc 0x80
				b.cc .rf_r2_ok
				neg x0, x0
				.rf_r2_ok:
			elseif_arch aarch64
				mov x0, @fd
				mov x8, sapphire.SYS_READ
				svc 0
			elseif_arch x86
				mov rdi, @fd
				call _file_read
			end
			if res0 == 0 then
				goto .rf_big_eof
			end
			if res0 <s 0 then
				a3 = -4
				if res0 == a3 then
					goto .rf_big_lp
				end
				goto .rf_err_unmap
			end
			total += res0
			goto .rf_big_lp

			.rf_big_eof:
			t0 = mem64[stack + frame.sv_stdin]
			if t0 == 0 then
				if_abi win64_a64
					mov x0, @fd
					bl hostfs.close
				elseif_abi darwin_a64
					mov x0, @fd
					mov x16, sapphire.SYS_CLOSE
					svc 0x80
				elseif_arch aarch64
					mov x0, @fd
					mov x8, sapphire.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					call _file_close
				end
			end
			t0 = mem64[stack + frame.sv_tmp]
			if t0 ~= 0 then
				// Temporary mmap mode: return owned mmap_anon buffer directly (zero permanent arena copy!)
				t0 = 0
				mem8[buf + total] = t0
				mem64[stack + frame.sv_cap] = cap
				goto .rf_done
			end
			a0 = total
			a0 += 1
			invoke alloc
			mem64[stack + frame.sv_buf] = res0
			a1 = buf
			a2 = res0
			a3 = total
			while a3 >=u 8 do
				t0 = mem64[a1]
				mem64[a2] = t0
				a1 += 8
				a2 += 8
				a3 -= 8
			end
			while a3 ~= 0 do
				t0 = mem8[a1]
				mem8[a2] = t0
				a1 += 1
				a2 += 1
				a3 -= 1
			end
			t0 = 0
			mem8[a2] = t0
			t0 = mem64[stack + frame.sv_own]
			if t0 ~= 0 then
				a0 = buf
				a1 = cap
				invoke munmap_anon
			end
			buf = mem64[stack + frame.sv_buf]
			t0 = 0
			mem64[stack + frame.sv_cap] = t0

			.rf_done:
			t0 = mem64[stack + frame.sv_stdin]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_STDIN_BUF] = buf
				mem64[state + sapphire.ST_STDIN_LEN] = total
			else
				a0 = mem64[state + sapphire.ST_DEP_PATH]
				if a0 ~= 0 then
					a0 = path
					invoke dep_record
				end
			end
			res0 = buf
			res1 = total
			a3 = mem64[stack + frame.sv_cap]
			goto .rf_ret

			.rf_err_unmap:
			t0 = mem64[stack + frame.sv_own]
			if t0 ~= 0 then
				a0 = buf
				a1 = cap
				invoke munmap_anon
			end
			.rf_err_close:
			t0 = mem64[stack + frame.sv_stdin]
			if t0 == 0 then
				if_abi win64_a64
					mov x0, @fd
					bl hostfs.close
				elseif_abi darwin_a64
					mov x0, @fd
					mov x16, sapphire.SYS_CLOSE
					svc 0x80
				elseif_arch aarch64
					mov x0, @fd
					mov x8, sapphire.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					call _file_close
				end
			end
			res0 = 0
			res1 = 0
			a3 = 0
			.rf_ret:
		end
		ret
	end

if_const cli_defined(SAP_WINDOWS_X64)
else
// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=0 on success, -1 on error
write_file:
if_abi win64_a64
	adr x8, _win_write_file
	b _host_call
_win_write_file:
end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, wrc @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			buf = a1
			len = a2
			if_abi win64_a64
				bl hostfs.open_write_trunc
			elseif_abi darwin_a64
				mov x1, x0
				mov x0, sapphire.AT_FDCWD
				mov x2, sapphire.O_WRCREAT
				mov x3, 0x1a4
				mov x16, sapphire.SYS_OPENAT
				svc 0x80
				b.cc .wf_o_ok
				neg x0, x0
				.wf_o_ok:
			elseif_arch aarch64
				mov x1, x0
				mov x0, sapphire.AT_FDCWD
				mov x2, sapphire.O_WRCREAT
				mov x3, 0x1a4
				mov x8, sapphire.SYS_OPENAT
				svc 0
			elseif_arch x86
				mov rsi, rdi
				mov rdi, sapphire.AT_FDCWD
				mov edx, sapphire.O_WRCREAT
				mov r10d, 0x1a4
				mov eax, sapphire.SYS_OPENAT
				syscall
			end
			if res <s 0 then
				res = -1
			else
				fd = res
				a0 = fd
				a1 = buf
				a2 = len
				if_abi win64_a64
					bl hostfs.write_all
					cmp x0, 0
					b.lt .wwf_written
					mov x0, 0
				.wwf_written:
				elseif_arch aarch64
					bl write_fd
				elseif_arch x86
					call write_fd
				end
				wrc = res
				if_abi win64_a64
					mov x0, @fd
					bl hostfs.close
					cmp x0, 0
					b.ne .wwf_closed
					mov x0, -1
				.wwf_closed:
				elseif_abi darwin_a64
					mov x0, @fd
					mov x16, sapphire.SYS_CLOSE
					svc 0x80
					b.cc .wf_c_ok
					neg x0, x0
					.wf_c_ok:
				elseif_arch aarch64
					mov x0, @fd
					mov x8, sapphire.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					mov eax, sapphire.SYS_CLOSE
					syscall
				end
				if wrc ~= 0 then
					res = -1
				elseif res <s 0 then
					res = -1
				else
					res = 0
				end
			end
		end
		ret
	end

// file_exists(arg0=path) -> ret0=1 if exists (F_OK), 0 otherwise
file_exists:
if_abi win64_a64
	mov x1, 0
	mov x2, 0
	adr x8, _win_file_exists
	b _host_call
_win_file_exists:
end
	if_abi win64_a64
		do
			tail_invoke hostfs.exists
		end
	else
	do
		let res @ abi.ret0
		if_abi darwin_a64
			mov x1, x0
			mov x0, sapphire.AT_FDCWD
			mov x2, 0
			mov x3, 0
			mov x16, sapphire.SYS_FACCESSAT
			svc 0x80
			b.cc .fe_ok
			neg x0, x0
			.fe_ok:
		elseif_arch aarch64
			mov x1, x0
			mov x0, sapphire.AT_FDCWD
			mov x2, 0
			mov x3, 0
			mov x8, sapphire.SYS_FACCESSAT
			svc 0
		elseif_arch x86
			mov rsi, rdi
			mov rdi, sapphire.AT_FDCWD
			xor edx, edx
			xor r10d, r10d
			mov eax, sapphire.SYS_FACCESSAT
			syscall
		end
		if res == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end
	end

// getcwd() -> ret0=arena C string of CWD (cached in ST_CWD_CACHE), or 0 on error
getcwd:
if_abi win64_a64
	mov x0, 0
	mov x1, 0
	mov x2, 0
	adr x8, _win_getcwd
	b _host_call
_win_getcwd:
end
	if_abi win64_a64
		ldr x0, [x28, sapphire.ST_OUT_BUF]
		cbz x0, .uncached
		ldr x0, [x28, sapphire.ST_CWD_CACHE]
		cbnz x0, .cached
	.uncached:
		frame save x30, align 16
			adr x0, .dot
			bl _full_path
			ldr x1, [x28, sapphire.ST_OUT_BUF]
			cbz x1, .skip_cache
			str x0, [x28, sapphire.ST_CWD_CACHE]
		.skip_cache:
		end
	.cached:
		ret
	.dot: byte ".", 0
	align 4
	elseif_abi darwin_a64
		ldr x1, [x28, sapphire.ST_OUT_BUF]
		cbz x1, .gcwd_miss
		ldr x0, [x28, sapphire.ST_CWD_CACHE]
		cbnz x0, .gcwd_cached
	.gcwd_miss:
		ldr x9, [x28, sapphire.ST_ARENA_CUR]
		ldr x2, [x28, sapphire.ST_ARENA_END]
		add x1, x9, 4096
		cmp x1, x2
		b.gt .gcwd_fail
		mov x0, sapphire.AT_FDCWD
		adr x1, .s_dot
		mov x2, sapphire.O_RDONLY
		mov x3, 0
		mov x16, sapphire.SYS_OPENAT
		svc 0x80
		b.cs .gcwd_fail
		mov x10, x0
		mov x1, sapphire.F_GETPATH
		mov x2, x9
		mov x16, sapphire.SYS_FCNTL
		svc 0x80
		cset x3, cs
		mov x0, x10
		mov x16, sapphire.SYS_CLOSE
		svc 0x80
		cbnz x3, .gcwd_fail
		mov x1, 0
	.gcwd_len:
		ldrb w2, [x9, x1]
		add x1, x1, 1
		cbnz w2, .gcwd_len
		add x1, x1, 7
		and x1, x1, ~7
		add x1, x9, x1
		str x1, [x28, sapphire.ST_ARENA_CUR]
		ldr x2, [x28, sapphire.ST_OUT_BUF]
		cbz x2, .gcwd_nocache
		str x9, [x28, sapphire.ST_CWD_CACHE]
	.gcwd_nocache:
		mov x0, x9
	.gcwd_cached:
		ret
	.gcwd_fail:
		mov x0, 0
		ret
	.s_dot: byte ".", 0
	align 4
else
	do
		let buf @ abi.arg0, sz @ abi.arg1, end_p @ abi.arg2, t0 @ abi.t0, res @ abi.ret0
		t0 = mem64[state + sapphire.ST_OUT_BUF]
		if t0 ~= 0 then
			res = mem64[state + sapphire.ST_CWD_CACHE]
			if res ~= 0 then
				ret
			end
		end
		buf = mem64[state + sapphire.ST_ARENA_CUR]
		end_p = mem64[state + sapphire.ST_ARENA_END]
		movi @sz, 4096
		sz += buf
		if sz >s end_p then
			res = 0
			ret
		end
		if_arch aarch64
			mov x1, 4096
			mov x8, sapphire.SYS_GETCWD
			svc 0
		elseif_arch x86
			mov esi, 4096
			mov eax, sapphire.SYS_GETCWD
			syscall
		end
		if res <=s 0 then
			res = 0
			ret
		end
		end_p = mem64[state + sapphire.ST_ARENA_CUR]
		sz = res
		sz += 7
		sz &= ~7
		sz += end_p
		mem64[state + sapphire.ST_ARENA_CUR] = sz
		t0 = mem64[state + sapphire.ST_OUT_BUF]
		if t0 ~= 0 then
			mem64[state + sapphire.ST_CWD_CACHE] = end_p
		end
		res = end_p
		ret
	end
	end

// readlink_exe() -> ret0=arena C string of executable path, or 0 on error
readlink_exe:
if_abi win64_a64
	mov x0, 0
	mov x1, 0
	mov x2, 0
	adr x8, _win_readlink_exe
	b _host_call
_win_readlink_exe:
end
	if_abi win64_a64
		mov x0, 0
	elseif_abi darwin_a64
		ldr x9, [x28, sapphire.ST_ARENA_CUR]
		ldr x2, [x28, sapphire.ST_ARENA_END]
		add x1, x9, 4096
		cmp x1, x2
		b.gt .rlexe_fail
		mov x16, sapphire.SYS_GETPID
		svc 0x80
		mov x1, x0
		mov x0, sapphire.PROC_INFO_CALL_PIDINFO
		mov x2, sapphire.PROC_PIDPATHINFO
		mov x3, 0
		mov x4, x9
		mov x5, 4096
		mov x16, sapphire.SYS_PROC_INFO
		svc 0x80
		b.cs .rlexe_fail
		mov x1, 0
	.rlexe_len:
		ldrb w2, [x9, x1]
		add x1, x1, 1
		cbnz w2, .rlexe_len
		cmp x1, 1
		b.le .rlexe_fail
		add x1, x1, 7
		and x1, x1, ~7
		add x1, x9, x1
		str x1, [x28, sapphire.ST_ARENA_CUR]
		mov x0, x9
		ret
	.rlexe_fail:
		mov x0, 0
		ret
	else
		do
			let p @ abi.arg1, buf @ abi.arg2, end_p @ abi.arg3, res @ abi.ret0
			buf = mem64[state + sapphire.ST_ARENA_CUR]
			end_p = mem64[state + sapphire.ST_ARENA_END]
			movi @p, 4096
			p += buf
			if p >s end_p then
				res = 0
				ret
			end
			addr.near @p, .s_proc_self_exe
			if_arch aarch64
				mov x0, sapphire.AT_FDCWD
				mov x3, 4095
				mov x8, sapphire.SYS_READLINKAT
				svc 0
			elseif_arch x86
				mov rdi, sapphire.AT_FDCWD
				mov r10d, 4095
				mov eax, sapphire.SYS_READLINKAT
				syscall
			end
			if res <=s 0 then
				res = 0
				ret
			end
			if res >=s 4095 then
				res = 0
				ret
			end
			buf = mem64[state + sapphire.ST_ARENA_CUR]
			p = 0
			mem8[buf + res] = p
			p = res
			p += 8
			p &= ~7
			p += buf
			mem64[state + sapphire.ST_ARENA_CUR] = p
			res = buf
			ret
		end
	.s_proc_self_exe: byte "/proc/self/exe", 0
	align 4
	end

end
// canon_path(arg0=path) -> ret0=canonical deduplication path (relative if inside CWD, else normalized abs)
if_abi win64_a64
	// A null input selects the executable. Keep UNC prefixes intact.
	_full_path:
		frame save x19, x20, x21, x30, align 16
			mov x19, x0
			mov x20, 260
		.retry:
			mov x0, x20
			bl alloc
			mov x21, x0
			mov x0, x19
			cbz x19, .module
			mov x1, x20
			mov x2, x21
			mov x3, 0
			call [spine.iat_GetFullPathNameA] using x8
			b .length
		.module:
			mov x1, x21
			mov x2, x20
			call [spine.iat_GetModuleFileNameA] using x8
		.length:
			and x0, x0, 0xffffffff
			cbz x0, .done
			cmp w0, w20
			b.lo .normalize
			add x20, x0, x20
			b .retry
		.normalize:
			mov x1, x21
		.loop:
			ldrb w2, [x1]
			cmp w2, 92
			b.ne .next
			mov w2, '/'
			strb w2, [x1]
		.next:
			add x1, x1, 1
			cbnz w2, .loop
			mov x0, x21
		.done:
		end
		ret
end

if_const cli_defined(SAP_WINDOWS_X64)
	alias _absolute_path = wx.full_path
elseif_abi win64_a64
	contract _absolute_path
		inputs abi.arg0, state
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
_absolute_path:
	mov x1, 0
	mov x2, 0
	adr x8, _full_path
	b _host_call
else
	alias _absolute_path = path_normalize
end

canon_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let c0 @ abi.arg2, c1 @ abi.arg3, idx @ abi.arg4, windows @ abi.t0
		let p_in @ abi.s0, cwd @ abi.s1, norm @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			p_in = a0
			invoke getcwd
			cwd = res
			if cwd == 0 then
				a0 = p_in
				invoke path_normalize
			else
				windows = WINDOWS_HOST
				if windows ~= 0 then
					a0 = p_in
					invoke _absolute_path
					if res == 0 then
						res = p_in
						goto .canon_done
					end
				else
					c0 = mem8[p_in]
					if c0:32 == '/' then
						a0 = p_in
					else
						a0 = cwd
						a1 = p_in
						invoke path_join
						a0 := res
					end
					invoke path_normalize
				end
				norm = res

				idx = 0
				repeat
					c1 = mem8[cwd + idx]
					if c1:32 == '/' then
						windows = WINDOWS_HOST
						if windows ~= 0 then
							c0 = cwd
							c0 += idx
							c0 = mem8[c0 + 1]
							if c0 == 0 then
								c1 = 0
							end
						end
					end
					if c1:32 == 0 then
						c0 = mem8[norm + idx]
						if c0:32 == 0 then
							addr.near @res, .s_canon_dot
							break
						end
						if c0:32 == '/' then
							idx += 1
							c0 = mem8[norm + idx]
							if c0:32 ~= 0 then
								res = norm
								res += idx
								break
							end
						end
						res = norm
						break
					end
					c0 = mem8[norm + idx]
					if c0:32 ~= c1:32 then
						windows = WINDOWS_HOST
						if windows ~= 0 then
							if c0:32 >=u 'A' then
								if c0:32 <=u 'Z' then
									c0 += 32
								end
							end
							if c1:32 >=u 'A' then
								if c1:32 <=u 'Z' then
									c1 += 32
								end
							end
						end
						if c0:32 ~= c1:32 then
							res = norm
							break
						end
					end
					idx += 1
				until idx <s 0
			end
		.canon_done:
		end
		ret
	end
.s_canon_dot: byte ".", 0
align 4

// ---- Output Buffer Helpers (ST_OUT_BUF / ST_OUT_LEN) ----

out_overflow_fatal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a0 = 2
		addr.near @a1, .s_out_ovf
		a2 = 39
		if_abi win64_a64
			bl write_fd
		elseif_abi darwin_a64
			mov x16, sapphire.SYS_WRITE
			svc 0x80
		elseif_arch aarch64
			mov x8, sapphire.SYS_WRITE
			svc 0
		elseif_arch x86
			call write_fd
		end
		a0 = 2
		tail_invoke exit
	end
.s_out_ovf: byte "fatal: output buffer capacity exceeded\n", 0

align 4
// out_ensure(arg0=needed_len) — grows ST_OUT_BUF via mmap_anon (preserving all GP regs)
out_ensure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_need @ abi.s0, s_obuf @ abi.s1, s_ocap @ abi.s2, s_olen @ abi.s3, s_ncap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_a0: u64, sv_a1: u64, sv_a2: u64, sv_a3: u64, sv_a4: u64, sv_a5: u64, sv_t0: u64, sv_t1: u64, sv_nbuf: u64), align 16
			mem64[stack + frame.sv_a0] = a0
			if_arch x86
				push rsi
				push rdx
				push rcx
				push r8
				push r9
				push r10
				push r11
				push rax
			elseif_arch aarch64
				str x1, [sp, frame.sv_a1]
				str x2, [sp, frame.sv_a2]
				str x3, [sp, frame.sv_a3]
				str x4, [sp, frame.sv_a4]
				str x5, [sp, frame.sv_a5]
				str x9, [sp, frame.sv_t0]
				str x10, [sp, frame.sv_t1]
			end

			s_need := a0
			s_obuf = mem64[state + sapphire.ST_OUT_BUF]
			s_ocap = mem64[state + sapphire.ST_OUT_CAP]
			s_olen = mem64[state + sapphire.ST_OUT_LEN]
			if s_need >u s_ocap then
				s_ncap = s_ocap
				movi @t0, sapphire.OUT_INIT_CAP
				if s_ncap <u t0 then
					s_ncap = t0
				end
				movi @t1, 0x4000000000000000
				while s_ncap <u s_need do
					if s_ncap >=u t1 then
						invoke out_overflow_fatal
					end
					s_ncap <<= 1
				end
				a0 = s_ncap
				invoke mmap_anon
				a1 = s_obuf
				a2 = r0
				a3 = s_olen
				s_olen = r0
				while a3 >=u 8 do
					a4 = mem64[a1]
					mem64[a2] = a4
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				while a3 ~= 0 do
					a4 = mem8[a1]
					mem8[a2] = a4
					a1 += 1
					a2 += 1
					a3 -= 1
				end
				t1 = mem64[state + sapphire.ST_OUT_MMAP]
				if t1 ~= 0 then
					if t1 == s_obuf then
						a0 = s_obuf
						a1 = s_ocap
						invoke munmap_anon
						mem64[state + sapphire.ST_OUT_MMAP] = s_olen
					end
				else
					mem64[state + sapphire.ST_OUT_MMAP] = s_olen
				end
				mem64[state + sapphire.ST_OUT_BUF] = s_olen
				mem64[state + sapphire.ST_OUT_CAP] = s_ncap
			end

			if_arch x86
				pop rax
				pop r11
				pop r10
				pop r9
				pop r8
				pop rcx
				pop rdx
				pop rsi
			elseif_arch aarch64
				ldr x10, [sp, frame.sv_t1]
				ldr x9, [sp, frame.sv_t0]
				ldr x5, [sp, frame.sv_a5]
				ldr x4, [sp, frame.sv_a4]
				ldr x3, [sp, frame.sv_a3]
				ldr x2, [sp, frame.sv_a2]
				ldr x1, [sp, frame.sv_a1]
			end
			a0 = mem64[stack + frame.sv_a0]
		end
		ret
	end

align 4
// out_push_byte(arg0=byte)
out_push_byte:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		if len >=u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = len
				val += 1
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem8[buf + len] = val
		len += 1
		mem64[state + sapphire.ST_OUT_LEN] = len
		ret
	end

// out_push_u16(arg0=val) — direct little-endian 16-bit leaf store
out_push_u16:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		next = len
		next += 2
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem16[buf + len] = val:32
		mem64[state + sapphire.ST_OUT_LEN] = next
		ret
	end

// out_push_u32(arg0=val) — direct little-endian 32-bit leaf store
out_push_u32:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		next = len
		next += 4
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem32[buf + len] = val:32
		mem64[state + sapphire.ST_OUT_LEN] = next
		ret
	end

// out_push_u64(arg0=val) — direct little-endian 64-bit leaf store
out_push_u64:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		next = len
		next += 8
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem64[buf + len] = val
		mem64[state + sapphire.ST_OUT_LEN] = next
		ret
	end

// out_bytes(arg0=ptr, arg1=len) — 8-byte word-wide copy + byte tail
out_bytes:
	do
		let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let cap @ abi.arg4, end_len @ abi.arg5
		dst = mem64[state + sapphire.ST_OUT_BUF]
		cur = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		end_len = cur
		end_len += cnt
		if end_len <u cur then
			tail_invoke out_overflow_fatal
		end
		if end_len >u cap then
			frame save abi.lr, locals(sv_src: u64), align 16
				mem64[stack + frame.sv_src] = src
				src = end_len
				invoke out_ensure
				src = mem64[stack + frame.sv_src]
			end
			dst = mem64[state + sapphire.ST_OUT_BUF]
		end
		dst += cur
		while cnt >=u 8 do
			cap = mem64[src]
			mem64[dst] = cap
			src += 8
			dst += 8
			cnt -= 8
		end
		while cnt ~= 0 do
			cap = mem8[src]
			mem8[dst] = cap
			src += 1
			dst += 1
			cnt -= 1
		end
		mem64[state + sapphire.ST_OUT_LEN] = end_len
		ret
	end

// out_fill(arg0=byte, arg1=count) — 8-byte word-wide fill + byte tail
out_fill:
	do
		let b @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let wfill @ abi.arg4, end_len @ abi.arg5, tmp @ abi.t0
		dst = mem64[state + sapphire.ST_OUT_BUF]
		cur = mem64[state + sapphire.ST_OUT_LEN]
		wfill = mem64[state + sapphire.ST_OUT_CAP]
		end_len = cur
		end_len += cnt
		if end_len <u cur then
			tail_invoke out_overflow_fatal
		end
		if end_len >u wfill then
			frame save abi.lr, locals(sv_b: u64), align 16
				mem64[stack + frame.sv_b] = b
				b = end_len
				invoke out_ensure
				b = mem64[stack + frame.sv_b]
			end
			dst = mem64[state + sapphire.ST_OUT_BUF]
		end
		dst += cur
		b &= 0xff
		wfill = b
		wfill <<= 8
		wfill |= b
		tmp = wfill
		tmp <<= 16
		wfill |= tmp
		tmp = wfill
		tmp <<= 32
		wfill |= tmp
		while cnt >=u 8 do
			mem64[dst] = wfill
			dst += 8
			cnt -= 8
		end
		while cnt ~= 0 do
			mem8[dst] = b
			dst += 1
			cnt -= 1
		end
		mem64[state + sapphire.ST_OUT_LEN] = end_len
		ret
	end

// out_cstr(arg0=cstr)
out_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved = a0
			invoke strlen
			a1 = res
			a0 = saved
			invoke out_bytes
		end
		ret
	end

// out_json_str(arg0=ptr, arg1=len) — emits RFC 8259 quoted & escaped JSON string to ST_OUT_BUF
out_json_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let ptr @ abi.s0, rem @ abi.s1, byte_v @ abi.s2, tbl @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr = a0
			rem = a1
			addr.near @tbl, hex_digits
			a0 = '"'
			invoke out_push_byte
			while rem ~= 0 do
				byte_v = mem8[ptr]
				if byte_v == '"' then
					a0 = '\\'
					invoke out_push_byte
					a0 = '"'
					invoke out_push_byte
				elseif byte_v == '\\' then
					a0 = '\\'
					invoke out_push_byte
					a0 = '\\'
					invoke out_push_byte
				elseif byte_v == 10 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'n'
					invoke out_push_byte
				elseif byte_v == 13 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'r'
					invoke out_push_byte
				elseif byte_v == 9 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 't'
					invoke out_push_byte
				elseif byte_v == 8 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'b'
					invoke out_push_byte
				elseif byte_v == 12 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'f'
					invoke out_push_byte
				elseif byte_v <u 32 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'u'
					invoke out_push_byte
					a0 = '0'
					invoke out_push_byte
					a0 = '0'
					invoke out_push_byte
					t0 = byte_v
					t0 >>= 4
					t0 &= 15
					a0 = mem8[tbl + t0]
					invoke out_push_byte
					t0 = byte_v
					t0 &= 15
					a0 = mem8[tbl + t0]
					invoke out_push_byte
				else
					a0 = byte_v
					invoke out_push_byte
				end
				ptr += 1
				rem -= 1
			end
			a0 = '"'
			invoke out_push_byte
		end
		ret
	end

// out_json_cstr(arg0=cstr) — emits RFC 8259 quoted & escaped JSON string ("" if NULL)
out_json_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				a0 = '"'
				invoke out_push_byte
				a0 = '"'
				invoke out_push_byte
			else
				saved = a0
				invoke strlen
				a1 := res
				a0 = saved
				invoke out_json_str
			end
		end
		ret
	end

// out_hex(arg0=u64 val) — prints "0x..." lowercase minimal hex
out_hex:
	do
		let a0 @ abi.arg0, saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved = a0
			a0:32 = '0'
			invoke out_push_byte
			a0:32 = 'x'
			invoke out_push_byte
			a0 = saved
			invoke out_hex_raw
		end
		ret
	end

// out_hex_raw(arg0=u64 val) — minimal hex without 0x prefix
out_hex_raw:
	do
		let val @ abi.arg0, ptr @ abi.arg1, end_p @ abi.arg2
		let tbl @ abi.arg3, nib @ abi.arg4, c @ abi.arg5
		frame save abi.lr, locals(buf: u8[33]), align 16
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			addr.near @tbl, hex_digits
			repeat
				nib = val
				nib &= 15
				c = mem8[tbl + nib]
				ptr -= 1
				mem8[ptr] = c
				val >>= 4
			until val == 0
			val = ptr
			end_p -= ptr
			ptr = end_p
			invoke out_bytes
		end
		ret
	end

// out_hex_pad(arg0=u64 val, arg1=width nibbles)
out_hex_pad:
	do
		let val @ abi.s0, rem @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, tbl @ abi.arg2
		let sh @ abi.arg3, nib @ abi.arg4
		frame save abi.lr, abi.s0, abi.s1, align 16
			val = a0
			rem = a1
			if rem ~= 0 then
				repeat
					rem -= 1
					sh = rem
					sh <<= 2
					if_arch aarch64
						lsr @nib, @val, @sh
					elseif_arch x86
						mov @nib, @val
						shr @nib, cl
					end
					nib &= 15
					addr.near @tbl, hex_digits
					a0 = mem8[tbl + nib]
					invoke out_push_byte
				until rem == 0
			end
		end
		ret
	end

// out_dec(arg0=signed i64)
out_dec:
	do
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0, is_neg @ abi.t1
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		assert_distinct is_neg, q
		assert_distinct is_neg, rem
		frame save abi.lr, locals(buf: u8[33]), align 16
			val = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			is_neg = 0
			if val <s 0 then
				val = -val
				is_neg = 1
			end
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @rem, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
				end
				rem:32 += '0'
				ptr -= 1
				mem8[ptr] = rem
				val = q
			until val == 0
			if is_neg ~= 0 then
				rem:32 = '-'
				ptr -= 1
				mem8[ptr] = rem
			end
			a0 = ptr
			end_p -= ptr
			val = end_p
			invoke out_bytes
		end
		ret
	end

// out_shex(arg0=signed i64) — prints -0x... if negative, else 0x...
out_shex:
	do
		let a0 @ abi.arg0, saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved = a0
			if saved <s 0 then
				a0:32 = '-'
				invoke out_push_byte
				saved = -saved
			end
			a0 = saved
			invoke out_hex
		end
		ret
	end

// ---- String Helpers ----

// strndup(arg0=src, arg1=len) -> ret0=new NUL-terminated string (8-byte word-wide copy)
strndup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2, res @ abi.ret0
		let src @ abi.s0, len @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			src = a0
			len = a1
			a0 = len
			a0 += 1
			invoke alloc
			a1 = res
			while len >=u 8 do
				tmp = mem64[src]
				mem64[a1] = tmp
				src += 8
				a1 += 8
				len -= 8
			end
			while len ~= 0 do
				tmp = mem8[src]
				mem8[a1] = tmp
				src += 1
				a1 += 1
				len -= 1
			end
			tmp = 0
			mem8[a1] = tmp
		end
		ret
	end

// strdup_lower(arg0=src) -> ret0=lowercased NUL-terminated string (zero-alloc if already lowercase)
strdup_lower:
	do
		let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		let src @ abi.s0, len @ abi.s1
		p = a0
		c = mem8[p]
		while c:32 ~= 0 do
			c:32 -= 'A'
			if c:32 <u 26 then
				goto .need_copy
			end
			p += 1
			c = mem8[p]
		end
		res := a0
		ret
		.need_copy:
		frame save abi.lr, abi.s0, abi.s1, align 16
			src = a0
			invoke strlen
			len = res
			a0 = len
			a0 += 1
			invoke alloc
			p = res
			while len ~= 0 do
				c = mem8[src]
				if c:32 >=s 'A' then
					if c:32 <=s 'Z' then
						c:32 += 32
					end
				end
				mem8[p] = c
				src += 1
				p += 1
				len -= 1
			end
			c = 0
			mem8[p] = c
		end
		ret
	end

// ---- Path Helpers ----

// path_dirname(arg0=path) -> ret0=dir string
path_dirname:
	do
		let p @ abi.arg0, c @ abi.arg1, a1 @ abi.arg1, drive @ abi.arg2
		let orig @ abi.s0, last_sl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			orig = p
			last_sl = 0
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == '/' then
					last_sl = p
				elseif c:32 == ALT_SEPARATOR then
					last_sl = p
				end
				p += 1
				c = mem8[p]
			end
			if last_sl == 0 then
				addr.near @p, .dot
				a1 = 1
				invoke strndup
			elseif last_sl == orig then
				addr.near @p, .slash
				a1 = 1
				invoke strndup
			else
				p = orig
				a1 = last_sl
				a1 -= orig
				if a1 == 2 then
					drive = WINDOWS_HOST
					if drive ~= 0 then
						drive = mem8[p + 1]
						if drive == ':' then
							a1 += 1
						end
					end
				end
				invoke strndup
			end
		end
		ret
	end
.dot:   byte ".", 0
.slash: byte "/", 0

align 4
// path_join(arg0=dir, arg1=rel) -> ret0=joined path
path_join:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, idx @ abi.arg2, c @ abi.arg3
		let off @ abi.arg4, dst_idx @ abi.arg5, res @ abi.ret0
		let dir @ abi.s0, rel @ abi.s1, dlen @ abi.s2, rlen @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dir = a0
			rel = a1
			c = mem8[rel]
			a0 = WINDOWS_HOST
			if a0 ~= 0 then
				if c:32 == 92 then
					c = '/'
				elseif c:32 ~= 0 then
					a0 = mem8[rel + 1]
					if a0 == ':' then
						c = '/'
					end
				end
			end
			a0 = 0
			if c:32 == '/' then
				a0 = 1
			else
				c = mem8[dir]
				if c:32 == '.' then
					c = mem8[dir + 1]
					if c:32 == 0 then
						a0 = 1
					end
				end
			end
			if a0 ~= 0 then
				a0 = rel
				invoke strlen
				a1 = res
				a0 = rel
				invoke strndup
			else
				a0 = dir
				invoke strlen
				dlen = res
				a0 = rel
				invoke strlen
				rlen = res
				a0 = dlen
				a0 += rlen
				a0 += 2
				invoke alloc
				idx = 0
				while idx <s dlen do
					c = mem8[dir + idx]
					mem8[res + idx] = c
					idx += 1
				end
				c:32 = '/'
				mem8[res + dlen] = c
				off = dlen
				off += 1
				idx = 0
				while idx <s rlen do
					c = mem8[rel + idx]
					dst_idx = off
					dst_idx += idx
					mem8[res + dst_idx] = c
					idx += 1
				end
				dst_idx = off
				dst_idx += rlen
				c = 0
				mem8[res + dst_idx] = c
			end
		end
		ret
	end

// path_module_name(arg0=path) -> ret0=basename without final .ext
path_module_name:
	do
		let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2
		let base @ abi.s0, last_dot @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			base = a0
			p = a0
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == ALT_SEPARATOR then
					c:32 = '/'
				end
				if c:32 == '/' then
					base = p
					base += 1
				end
				p += 1
				c = mem8[p]
			end
			last_dot = 0
			p = base
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == '.' then
					last_dot = p
				end
				p += 1
				c = mem8[p]
			end
			if last_dot == 0 then
				a0 = base
				p -= base
				invoke strndup
			elseif last_dot == base then
				a0 = base
				p -= base
				invoke strndup
			else
				a0 = base
				p = last_dot
				p -= base
				invoke strndup
			end
		end
		ret
	end

// Normalize a private path copy and return the prefix that '..' must not pop.
contract _path_root
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
_path_root:
	do
		let path @ abi.arg0, result @ abi.ret0, c @ abi.arg1, pos @ abi.arg2, parts @ abi.arg3
		pos = 0
		parts = WINDOWS_HOST
		if parts ~= 0 then
			c = mem8[path]
			while c ~= 0 do
				if c == 92 then
					c = '/'
					mem8[path + pos] = c
				end
				pos += 1
				c = mem8[path + pos]
			end
			if pos >=u 3 then
				c = mem8[path + 1]
				if c == ':' then
					c = mem8[path + 2]
					if c == '/' then
						result = 3
						ret
					end
				end
			end
			if pos <u 2 then
				goto .single_root
			end
			c = mem16[path]
			movi @parts, 0x2f2f
			if c == parts then
				pos = 2
				parts = 2
				while parts ~= 0 do
					c = mem8[path + pos]
					if c == 0 then
						break
					end
					pos += 1
					if c == '/' then
						parts -= 1
					end
				end
				result = pos
				ret
			end
		end
	.single_root:
		c = mem8[path]
		result = 0
		if c == '/' then
			result = 1
		end
		ret
	end

// path_normalize(arg0=path) -> ret0=normalized path (collapses ./ and foo/..)
path_normalize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, c @ abi.arg2, idx @ abi.arg3
		let res @ abi.ret0
		let orig @ abi.s0, parts @ abi.s1, nparts @ abi.s2, p @ abi.s3, tok @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(root: u64, prefix: u64, parts_cap: u64), align 16
			orig = a0
			// Allocate parts array (initial 128 ptrs, grows dynamically) and copy of path
			a0 = 128
			mem64[stack + frame.parts_cap] = a0
			a0 = 128 * 8
			invoke alloc
			parts = res
			nparts = 0
			a0 = orig
			invoke strlen
			a1 = res
			a0 = orig
			invoke strndup
			p = res
			mem64[stack + frame.root] = p
			a0 = p
			invoke _path_root
			mem64[stack + frame.prefix] = res
			p += res
			// Tokenize by '/'
			c = mem8[p]
			while c:32 ~= 0 do
				while c:32 == '/' do
					p += 1
					c = mem8[p]
				end
				if c:32 == 0 then
					break
				end
				tok = p
				while c:32 ~= 0 do
					if c:32 == '/' then
						a0 = 0
						mem8[p] = a0
						p += 1
						break
					end
					p += 1
					c = mem8[p]
				end
				// "." -> skip
				a0 = tok
				addr.near @a1, .s_dot
				invoke streq
				if res == 0 then
					// ".." -> pop if possible
					a0 = tok
					addr.near @a1, .s_dotdot
					invoke streq
					if res ~= 0 then
						a0 = 0
						if nparts ~= 0 then
							idx = nparts
							idx -= 1
							a0 = mem64[parts + idx * 8]
							addr.near @a1, .s_dotdot
							invoke streq
							if res == 0 then
								nparts -= 1
								a0 = 1
							else
								a0 = 0
							end
						end
						if a0 == 0 then
							a1 = mem64[stack + frame.prefix]
							if a1 == 0 then
								a0 = 0
							else
								a0 = 1
							end
						end
					else
						a0 = 0
					end
					if a0 == 0 then
						a1 = mem64[stack + frame.parts_cap]
						if nparts >=s a1 then
							a1 <<= 1
							mem64[stack + frame.parts_cap] = a1
							a0 = a1
							a0 <<= 3
							invoke alloc
							idx = 0
							while idx <s nparts do
								c = mem64[parts + idx * 8]
								mem64[res + idx * 8] = c
								idx += 1
							end
							parts = res
						end
						mem64[parts + nparts * 8] = tok
						nparts += 1
					end
				end
				c = mem8[p]
			end
			// Build normalized path
			a0 = orig
			invoke strlen
			idx = res
			idx += 4
			a0 = idx
			invoke alloc
			orig = res                  // out
			p = res                     // cur
			a1 = mem64[stack + frame.prefix]
			a0 = mem64[stack + frame.root]
			while a1 ~= 0 do
				c = mem8[a0]
				mem8[p] = c
				p += 1
				a0 += 1
				a1 -= 1
			end
			tok = 0                     // part index
			while tok <s nparts do
				if tok ~= 0 then
					c:32 = '/'
					mem8[p] = c
					p += 1
				end
				a1 = mem64[parts + tok * 8]
				c = mem8[a1]
				while c:32 ~= 0 do
					mem8[p] = c
					p += 1
					a1 += 1
					c = mem8[a1]
				end
				tok += 1
			end
			if p == orig then
				c:32 = '.'
				mem8[p] = c
				p += 1
			end
			c = 0
			mem8[p] = c
			res = orig
		end
		ret
	end
.s_dot:    byte ".", 0
.s_dotdot: byte "..", 0

align 4
// ---- Diagnostics ----

// diag_err(arg0=file, arg1=line, arg2=msg)
diag_err:
	do
		let file @ abi.s0, line @ abi.s1, msg @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, errs @ abi.arg3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			file = a0
			line = a1
			msg = a2
			errs = mem64[state + sapphire.ST_ERR_COUNT]
			errs += 1
			mem64[state + sapphire.ST_ERR_COUNT] = errs
			errs = mem64[state + sapphire.ST_DIAG_QUIET]
			if errs == 0 then
				errs = mem64[state + sapphire.ST_OUT_BUF]
				if errs ~= 0 then
					errs = mem64[state + sapphire.ST_LAST_ERR_MSG]
					if errs == 0 then
						mem64[state + sapphire.ST_LAST_ERR_FILE] = file
						mem64[state + sapphire.ST_LAST_ERR_LINE] = line
						mem64[state + sapphire.ST_LAST_ERR_MSG] = msg
					end
				end
				if file ~= 0 then
					a0 = 2
					a1 = file
					invoke write_cstr
					a0 = 2
					addr.near @a1, .s_colon
					invoke write_cstr
					a0 = 2
					a1 = line
					invoke write_dec
					a0 = 2
					addr.near @a1, .s_colsp
					invoke write_cstr
				end
				a0 = 2
				addr.near @a1, .s_err
				invoke write_cstr
				a0 = 2
				a1 = msg
				invoke write_cstr
				a0 = 2
				addr.near @a1, .s_nl
				invoke write_cstr
			end
		end
		ret
	end
.s_colon: byte ":", 0
.s_colsp: byte ": ", 0
.s_err:   byte "error: ", 0
.s_nl:    byte "\n", 0

align 4
// str_join_dot(arg0=a, arg1=b) -> ret0="a.b" (arena-allocated)
str_join_dot:
	do
		let a0 @ abi.arg0, p @ abi.arg1, cnt @ abi.arg2, c @ abi.arg3, res @ abi.ret0
		let sa @ abi.s0, sb @ abi.s1, la @ abi.s2, lb @ abi.s3, dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sa = a0
			sb = p
			invoke strlen
			la = res
			a0 = sb
			invoke strlen
			lb = res
			a0 = la
			a0 += lb
			a0 += 2
			invoke alloc
			dst = res
			a0 = dst
			p = sa
			cnt = la
			while cnt ~= 0 do
				c = mem8[p]
				mem8[a0] = c
				p += 1
				a0 += 1
				cnt -= 1
			end
			c:32 = '.'
			mem8[a0] = c
			a0 += 1
			p = sb
			cnt = lb
			while cnt ~= 0 do
				c = mem8[p]
				mem8[a0] = c
				p += 1
				a0 += 1
				cnt -= 1
			end
			c = 0
			mem8[a0] = c
			res = dst
		end
		ret
	end

// out_hex_bytes(arg0=ptr, arg1=len) -> appends 2*len lowercase hex chars to ST_OUT_BUF
align 4
out_hex_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let s_p @ abi.s0, s_n @ abi.s1, s_i @ abi.s2, s_tbl @ abi.s3, s_b @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_p = a0
			s_n = a1
			s_i = 0
			addr.near @s_tbl, hex_digits
			while s_i <u s_n do
				s_b = mem8[s_p + s_i]
				t0 := s_b
				t0 >>= 4
				t0 &= 15
				a0 = mem8[s_tbl + t0]
				invoke out_push_byte
				t1 := s_b
				t1 &= 15
				a0 = mem8[s_tbl + t1]
				invoke out_push_byte
				s_i += 1
			end
		end
		ret
	end

if_const cli_defined(SAP_WINDOWS_X64)
elseif_abi win64_a64
	is_dir:
	mov x1, 0
	mov x2, 0
	adr x8, _win_is_dir
	b _host_call
_win_is_dir:
		b hostfs.is_dir
	mkdir_one:
	mov x1, 0
	mov x2, 0
	adr x8, _win_mkdir_one
	b _host_call
_win_mkdir_one:
		frame save x30, align 16
			bl hostfs.mkdir
		end
		b _bool_status
	rename_file:
	mov x2, 0
	adr x8, _win_rename_file
	b _host_call
_win_rename_file:
		frame save x30, align 16
			bl hostfs.rename
		end
		b _bool_status
	unlink_file:
	mov x1, 0
	mov x2, 0
	adr x8, _win_unlink_file
	b _host_call
_win_unlink_file:
		frame save x30, align 16
			bl hostfs.remove
		end
		b _bool_status
	rmdir_one:
	mov x1, 0
	mov x2, 0
	adr x8, _win_rmdir_one
	b _host_call
_win_rmdir_one:
		frame save x30, align 16
			bl hostfs.rmdir
		end
	_bool_status:
		sub x0, x0, 1
		ret
	chmod_exec:
		// PE execution does not require an executable mode bit.
		mov x0, 0
		ret

	_wildcard: byte "*", 0
	align 4
	list_dir:
	mov x1, 0
	mov x2, 0
	adr x8, _win_list_dir
	b _host_call
_win_list_dir:
		frame save x19..x23, x30, locals(entry: hostw32.Win32FindDataA), align 16
			adr x1, _wildcard
			bl path_join
			add x1, sp, frame.entry
			bl hostfs.find_first
			cmn x0, 1
			b.eq .error
			mov x19, x0
			mov x0, 512
			bl alloc
			mov x20, x0
			mov x21, 0
			mov x22, 512
		.next:
			add x23, sp, frame.entry + hostw32.Win32FindDataA.file_name
			ldrb w0, [x23]
			cmp w0, '.'
			b.ne .append
			ldrb w0, [x23, 1]
			cbz w0, .advance
			cmp w0, '.'
			b.ne .append
			ldrb w0, [x23, 2]
			cbz w0, .advance
		.append:
			cmp x21, x22
			b.lo .copy_name
			lsl x22, x22, 1
			mov x0, x22
			bl alloc
			mov x1, 0
		.copy:
			cmp x1, x21
			b.hs .grown
			ldr x2, [x20, x1]
			str x2, [x0, x1]
			add x1, x1, 8
			b .copy
		.grown:
			mov x20, x0
		.copy_name:
			mov x0, x23
			bl strlen
			mov x1, x0
			mov x0, x23
			bl strndup
			str x0, [x20, x21]
			add x21, x21, 8
			ldr w0, [sp, frame.entry + hostw32.Win32FindDataA.file_attributes]
			tst w0, hostw32.FILE_ATTRIBUTE_DIRECTORY
			cset x0, ne
			str x0, [x20, x21]
			add x21, x21, 8
		.advance:
			mov x0, x19
			add x1, sp, frame.entry
			bl hostfs.find_next
			cbnz w0, .next
			call [spine.iat_GetLastError] using x8
			mov w23, w0
			mov x0, x19
			bl hostfs.find_close
			cmp w23, hostw32.ERROR_NO_MORE_FILES
			b.ne .error
			mov x0, x20
			lsr x1, x21, 4
			b .done
		.error:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret
else
// open_dir(arg0=path) -> ret0 = fd (>=0) or -1
align 4
open_dir:
	do
		let path @ abi.arg0, res @ abi.ret0
		if_abi darwin_a64
			mov x1, @path
			mov x0, sapphire.AT_FDCWD
			mov x2, sapphire.O_RDONLY | sapphire.O_DIRECTORY
			mov x3, 0
			mov x16, sapphire.SYS_OPENAT
			svc 0x80
			b.cc .od_ok
			mov x0, -1
			.od_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, sapphire.AT_FDCWD
			mov x2, sapphire.O_RDONLY | sapphire.O_DIRECTORY
			mov x3, 0
			mov x8, sapphire.SYS_OPENAT
			svc 0
			cmp x0, 0
			b.ge .od_ok
			mov x0, -1
			.od_ok:
		elseif_arch x86
			mov rsi, @path
			mov rdi, sapphire.AT_FDCWD
			mov edx, sapphire.O_RDONLY | sapphire.O_DIRECTORY
			xor r10d, r10d
			mov eax, sapphire.SYS_OPENAT
			syscall
			test rax, rax
			jns .od_ok
			mov rax, -1
			.od_ok:
		end
		ret
	end

// close_fd(arg0=fd)
align 4
close_fd:
	do
		let fd @ abi.arg0
		if_abi darwin_a64
			mov x16, sapphire.SYS_CLOSE
			svc 0x80
		elseif_arch aarch64
			mov x8, sapphire.SYS_CLOSE
			svc 0
		elseif_arch x86
			mov eax, sapphire.SYS_CLOSE
			syscall
		end
		ret
	end

// list_dir(arg0=dir_path) -> ret0=DirEntry* (16B: name_cstr, is_dir; 0 on error), ret1=count
align 4
list_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_dir @ abi.s0, s_fd @ abi.s1, s_arr @ abi.s2, s_cnt @ abi.s3, s_cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dbuf: u8[3584], basep: u64, off: u64, nread: u64, reclen: u64, dtype: u64, namep: u64, isdir: u64), align 16
			s_dir = a0
			invoke open_dir
			if r0 <s 0 then
				r0 = 0
				r1 = 0
				goto .ld_ret
			end
			s_fd = r0
			s_cnt = 0
			s_cap = 32
			a0 = 32 * 16
			invoke alloc
			s_arr = r0
			t0 = 0
			mem64[stack + frame.basep] = t0

			.ld_read_lp:
			addr_stack @a1, frame.dbuf
			movi @a2, 3584
			addr_stack @a3, frame.basep
			if_abi darwin_a64
				mov x0, @s_fd
				mov x16, sapphire.SYS_GETDIRENTRIES64
				svc 0x80
				b.cc .ld_rd_ok
				neg x0, x0
				.ld_rd_ok:
			elseif_arch aarch64
				mov x0, @s_fd
				mov x8, sapphire.SYS_GETDENTS64
				svc 0
			elseif_arch x86
				mov rdi, @s_fd
				mov eax, sapphire.SYS_GETDENTS64
				syscall
			end
			if r0 <=s 0 then
				goto .ld_done
			end
			mem64[stack + frame.nread] = r0
			t0 = 0
			mem64[stack + frame.off] = t0

			.ld_ent_lp:
			t0 = mem64[stack + frame.off]
			t1 = mem64[stack + frame.nread]
			if t0 >=u t1 then
				goto .ld_read_lp
			end
			addr_stack @a0, frame.dbuf
			a0 += t0
			t1 = mem16[a0 + 16]
			if t1 == 0 then
				goto .ld_done
			end
			mem64[stack + frame.reclen] = t1
			t1 = mem8[a0 + sapphire.DIRENT_DTYPE_OFF]
			mem64[stack + frame.dtype] = t1
			a0 += sapphire.DIRENT_NAME_OFF
			mem64[stack + frame.namep] = a0

			// Skip "." and ".."
			t0:32 = mem8[a0]
			if t0:32 == '.' then
				t0:32 = mem8[a0 + 1]
				if t0:32 == 0 then
					goto .ld_next
				end
				if t0:32 == '.' then
					t0:32 = mem8[a0 + 2]
					if t0:32 == 0 then
						goto .ld_next
					end
				end
			end

			// Determine is_dir (DT_DIR == 4; DT_UNKNOWN == 0 -> probe open_dir)
			t0 = mem64[stack + frame.dtype]
			if t0 == 4 then
				t1 = 1
				mem64[stack + frame.isdir] = t1
			elseif t0 == 0 then
				a0 = s_dir
				a1 = mem64[stack + frame.namep]
				invoke path_join
				a0 := r0
				invoke open_dir
				if r0 >=s 0 then
					a0 := r0
					invoke close_fd
					t1 = 1
					mem64[stack + frame.isdir] = t1
				else
					t1 = 0
					mem64[stack + frame.isdir] = t1
				end
			else
				t1 = 0
				mem64[stack + frame.isdir] = t1
			end

			// Grow array if full
			if s_cnt >=u s_cap then
				a0 = s_cap
				a0 <<= 1
				s_cap = a0
				a0 <<= 4
				invoke alloc
				a1 = r0
				a2 = 0
				while a2 <u s_cnt do
					t0 = a2
					t0 <<= 4
					t1 = mem64[s_arr + t0]
					mem64[a1 + t0] = t1
					t0 += 8
					t1 = mem64[s_arr + t0]
					mem64[a1 + t0] = t1
					a2 += 1
				end
				s_arr = a1
			end

			// Copy entry name into arena
			a0 = mem64[stack + frame.namep]
			invoke strlen
			a1 := r0
			a0 = mem64[stack + frame.namep]
			invoke strndup
			t0 = s_cnt
			t0 <<= 4
			mem64[s_arr + t0] = r0
			t0 += 8
			t1 = mem64[stack + frame.isdir]
			mem64[s_arr + t0] = t1
			s_cnt += 1

			.ld_next:
			t0 = mem64[stack + frame.off]
			t1 = mem64[stack + frame.reclen]
			t0 += t1
			mem64[stack + frame.off] = t0
			goto .ld_ent_lp

			.ld_done:
			a0 = s_fd
			invoke close_fd
			r0 = s_arr
			r1 = s_cnt
			.ld_ret:
		end
		ret
	end

end

// format_semver_err(arg0=buf_384, arg1=rel_cstr, arg2=mod_ptr, arg3=req_3xu64_ptr)
align 4
format_semver_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_buf @ abi.s0, s_rel @ abi.s1, s_mod @ abi.s2, s_req @ abi.s3, s_pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_buf = a0
			s_rel = a1
			s_mod = a2
			s_req = a3
			s_pos = 0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			addr.near @a3, .sv_pfx
			invoke buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = s_rel
			invoke buf_append_cstr
			s_pos = r0

			t0 = mem64[s_mod + sapphire.MOD_FLAGS]
			t0 &= sapphire.MODF_HAS_VER
			if t0 == 0 then
				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_nover
				invoke buf_append_cstr
				s_pos = r0
			else
				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_ver
				invoke buf_append_cstr
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				a3 = mem64[s_mod + sapphire.MOD_FLAGS]
				a3 >>= 16
				a3 &= 0xffff
				invoke buf_append_u64
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_dot
				invoke buf_append_cstr
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				a3 = mem64[s_mod + sapphire.MOD_FLAGS]
				a3 >>= 32
				a3 &= 0xffff
				invoke buf_append_u64
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_dot
				invoke buf_append_cstr
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				a3 = mem64[s_mod + sapphire.MOD_FLAGS]
				a3 >>= 48
				a3 &= 0xffff
				invoke buf_append_u64
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_unsat
				invoke buf_append_cstr
				s_pos = r0
			end

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = mem64[s_req]
			invoke buf_append_u64
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			addr.near @a3, .sv_dot
			invoke buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = mem64[s_req + 8]
			invoke buf_append_u64
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			addr.near @a3, .sv_dot
			invoke buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = mem64[s_req + 16]
			invoke buf_append_u64
		end
		ret
	end
.sv_pfx:   byte "module '", 0
.sv_nover: byte "' declares no 'module_version', but import requires ^", 0
.sv_ver:   byte "' version ", 0
.sv_unsat: byte " does not satisfy required ^", 0
.sv_dot:   byte ".", 0

// ---- Directory, Atomic File & Subprocess Helpers ----

if_const WINDOWS_HOST
else
// is_dir(arg0=path) -> ret0=1 if directory, 0 otherwise
align 4
is_dir:
	do
		let a0 @ abi.arg0, res @ abi.ret0
		frame save abi.lr, align 16
			invoke open_dir
			if res >=s 0 then
				a0 := res
				invoke close_fd
				res = 1
			else
				res = 0
			end
		end
		ret
	end

// mkdir_one(arg0=path) -> ret0=0 on success, -errno on error
align 4
mkdir_one:
	do
		let path @ abi.arg0, res @ abi.ret0
		if_abi darwin_a64
			mov x1, 0x1ed
			mov x16, dsys.SYS_MKDIR
			svc 0x80
			b.cc .mo_ok
			neg x0, x0
			.mo_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, lsys.AT_FDCWD
			mov x2, 0x1ed
			mov x8, lsys.SYS_MKDIRAT
			svc 0
		elseif_arch x86
			mov rsi, @path
			mov rdi, lsys.AT_FDCWD
			mov edx, 0x1ed
			mov eax, lsys.SYS_MKDIRAT
			syscall
		end
		ret
	end

// chmod_exec(arg0=path) -> ret0=0 on success, -errno on error (chmod 0755)
align 4
chmod_exec:
	do
		let path @ abi.arg0, res @ abi.ret0
		if_abi darwin_a64
			mov x1, 0x1ed
			mov x16, 15
			svc 0x80
			b.cc .ce_ok
			neg x0, x0
			.ce_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, lsys.AT_FDCWD
			mov x2, 0x1ed
			mov x3, 0
			mov x8, 53
			svc 0
		elseif_arch x86
			mov rsi, @path
			mov rdi, lsys.AT_FDCWD
			mov edx, 0x1ed
			xor r10d, r10d
			mov eax, 268
			syscall
		end
		ret
	end

end

// mkdir_p(arg0=path) -> ret0=0 on success, -1 on error
align 4
mkdir_p:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_path @ abi.s0, s_len @ abi.s1, s_buf @ abi.s2, s_idx @ abi.s3, s_ch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[2048]), align 16
			s_path = a0
			if s_path == 0 then
				r0 = 0
				goto .mp_ret
			end
			invoke strlen
			s_len = r0
			if s_len == 0 then
				r0 = 0
				goto .mp_ret
			end
			movi @t0, 2047
			if s_len >u t0 then
				r0 = -1
				goto .mp_ret
			end
			addr_stack @s_buf, frame.buf
			t0 = 0
			while t0 <=u s_len do
				t1 = mem8[s_path + t0]
				mem8[s_buf + t0] = t1
				t0 += 1
			end
			a0 = s_buf
			invoke _path_root
			s_idx = r0
			while s_len >u s_idx do
				t0 = s_len
				t0 -= 1
				t1 = mem8[s_buf + t0]
				if t1 ~= '/' then
					break
				end
				t1 = 0
				mem8[s_buf + t0] = t1
				s_len = t0
			end
			if s_idx == s_len then
				r0 = 0
				goto .mp_ret
			end
			while s_idx <=u s_len do
				s_ch = mem8[s_buf + s_idx]
				if s_ch == '/' then
					goto .mp_step
				end
				if s_ch == 0 then
					.mp_step:
					t0 = 0
					mem8[s_buf + s_idx] = t0
					a0 = s_buf
					invoke mkdir_one
					if r0 <s 0 then
						a0 = s_buf
						invoke is_dir
						if r0 == 0 then
							r0 = -1
							goto .mp_ret
						end
					end
					mem8[s_buf + s_idx] = s_ch
					while s_idx <u s_len do
						t0 = s_idx
						t0 += 1
						t1 = mem8[s_buf + t0]
						if t1 ~= '/' then
							break
						end
						s_idx = t0
					end
				end
				s_idx += 1
			end
			r0 = 0
			.mp_ret:
		end
		ret
	end

if_const WINDOWS_HOST
else
// rename_file(arg0=old_path, arg1=new_path) -> ret0=0 on success, -errno on error
align 4
rename_file:
	do
		if_abi darwin_a64
			mov x16, dsys.SYS_RENAME
			svc 0x80
			b.cc .rn_ok
			neg x0, x0
			.rn_ok:
		elseif_arch aarch64
			mov x3, x1
			mov x1, x0
			mov x0, lsys.AT_FDCWD
			mov x2, lsys.AT_FDCWD
			mov x4, 0
			mov x8, lsys.SYS_RENAMEAT2
			svc 0
		elseif_arch x86
			mov r10, rsi
			mov rsi, rdi
			mov rdi, lsys.AT_FDCWD
			mov rdx, lsys.AT_FDCWD
			xor r8d, r8d
			mov eax, lsys.SYS_RENAMEAT2
			syscall
		end
		ret
	end

// unlink_file(arg0=path) -> ret0=0 on success, -errno on error
align 4
unlink_file:
	do
		let path @ abi.arg0
		if_abi darwin_a64
			mov x16, dsys.SYS_UNLINK
			svc 0x80
			b.cc .ul_ok
			neg x0, x0
			.ul_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, lsys.AT_FDCWD
			mov x2, 0
			mov x8, lsys.SYS_UNLINKAT
			svc 0
		elseif_arch x86
			mov rsi, @path
			mov rdi, lsys.AT_FDCWD
			xor edx, edx
			mov eax, lsys.SYS_UNLINKAT
			syscall
		end
		ret
	end

// rmdir_one(arg0=path) -> ret0=0 on success, -errno on error
align 4
rmdir_one:
	do
		let path @ abi.arg0
		if_abi darwin_a64
			mov x16, dsys.SYS_RMDIR
			svc 0x80
			b.cc .rd_ok
			neg x0, x0
			.rd_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, lsys.AT_FDCWD
			mov x2, lsys.AT_REMOVEDIR
			mov x8, lsys.SYS_UNLINKAT
			svc 0
		elseif_arch x86
			mov rsi, @path
			mov rdi, lsys.AT_FDCWD
			mov edx, lsys.AT_REMOVEDIR
			mov eax, lsys.SYS_UNLINKAT
			syscall
		end
		ret
	end

// getpid() -> ret0=pid
end
align 4
if_const cli_defined(SAP_WINDOWS_X64)
else
getpid:
if_abi win64_a64
	frame save x1..x3, x8, x30, align 16
		mov x0, 0
		mov x1, 0
		mov x2, 0
		adr x8, _win_getpid
		bl _host_call
	end
	ret
_win_getpid:
end
	do
		if_abi win64_a64
			tail [spine.iat_GetCurrentProcessId] using x8
		elseif_abi darwin_a64
			mov x16, dsys.SYS_GETPID
			svc 0x80
		elseif_arch aarch64
			mov x8, lsys.SYS_GETPID
			svc 0
		elseif_arch x86
			mov eax, lsys.SYS_GETPID
			syscall
		end
		ret
	end

end
if_const cli_defined(SAP_WINDOWS_X64)
elseif_abi win64_a64
	include once "sys_windows.asm" as windows
	contract temp_file
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
	temp_file:
		mov x1, 0
		mov x2, 0
		adr x8, windows.temp_file
		b _host_call
spawn_wait:
	mov x2, 0
	adr x8, _win_spawn_wait
	b _host_call
_win_spawn_wait:
	b windows.spawn_wait
spawn_pipe:
	mov x1, 0
	mov x2, 0
	adr x8, _win_spawn_pipe
	b _host_call
_win_spawn_pipe:
	b windows.spawn_pipe
	solver_proc_close:
		mov x2, 0
		adr x8, windows.solver_proc_close
		b _host_call
	solver_proc_query:
		mov x2, 0
		adr x8, windows.solver_proc_query
		b _host_call
else
// spawn_wait(arg0=exe_path, arg1=argv_ptr) -> ret0=child_exit_code (or -1 on fork/wait error)
align 4
spawn_wait:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_exe @ abi.s0, s_argv @ abi.s1, s_pid @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(wstat: i32, empty_env: u64), align 16
			s_exe = a0
			s_argv = a1
			t0 = 0
			mem64[stack + frame.empty_env] = t0
			mem32[stack + frame.wstat] = t0:32

			if_abi darwin_a64
				mov x16, dsys.SYS_FORK
				svc 0x80
				b.cc .sw_fork_ok
				mov x0, -1
				b .sw_fork_done
				.sw_fork_ok:
				cbz x1, .sw_fork_done
				mov x0, 0
				.sw_fork_done:
			elseif_arch aarch64
				mov x0, lsys.SIGCHLD
				mov x1, 0
				mov x2, 0
				mov x3, 0
				mov x4, 0
				mov x8, lsys.SYS_CLONE
				svc 0
			elseif_arch x86
				mov edi, lsys.SIGCHLD
				xor esi, esi
				xor edx, edx
				xor r10d, r10d
				xor r8d, r8d
				mov eax, lsys.SYS_CLONE
				syscall
			end

			if r0 <s 0 then
				r0 = -1
				goto .sw_ret
			end
			if r0 == 0 then
				// Child process: execve(exe_path, argv_ptr, {0})
				a0 = s_exe
				a1 = s_argv
				addr_stack @a2, frame.empty_env
				if_abi darwin_a64
					mov x16, dsys.SYS_EXECVE
					svc 0x80
				elseif_arch aarch64
					mov x8, lsys.SYS_EXECVE
					svc 0
				elseif_arch x86
					mov eax, lsys.SYS_EXECVE
					syscall
				end
				a0 = 127
				invoke exit
			end

			// Parent process: reap child with wait4, retrying on -EINTR (-4)
			s_pid = r0
			.sw_wait:
			a0 = s_pid
			addr_stack @a1, frame.wstat
			if_abi darwin_a64
				mov x2, 0
				mov x3, 0
				mov x16, dsys.SYS_WAIT4
				svc 0x80
				b.cc .sw_w_ok
				neg x0, x0
				.sw_w_ok:
			elseif_arch aarch64
				mov x2, 0
				mov x3, 0
				mov x8, lsys.SYS_WAIT4
				svc 0
			elseif_arch x86
				xor edx, edx
				xor r10d, r10d
				mov eax, lsys.SYS_WAIT4
				syscall
			end
			if r0 <s 0 then
				t0 = -4
				if r0 == t0 then
					goto .sw_wait
				end
				r0 = -1
				goto .sw_ret
			end
			t0:32 = mem32[stack + frame.wstat]
			t1:32 = t0:32
			t1:32 &= 0x7f
			if t1:32 == 0 then
				r0:32 = t0:32
				r0:32 >>= 8
				r0:32 &= 0xff
			else
				r0:32 = t1:32
				r0:32 += 128
			end
			.sw_ret:
		end
		ret
	end

end
align 4
if_const cli_defined(SAP_WINDOWS_X64)
else
// read_stdin_chunk(arg0=buf, arg1=max_len) -> ret0=bytes_read (0=EOF, <0=err)
read_stdin_chunk:
if_abi win64_a64
	mov x2, 0
	adr x8, _win_read_stdin_chunk
	b _host_call
_win_read_stdin_chunk:
end
	if_abi win64_a64
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
			frame save abi.lr, align 16
				a2 = a1
				a1 = a0
				a0 = 0
				invoke hostio.read
				if res <s 0 then
					if_arch aarch64
						call [spine.iat_GetLastError] using x8
						cmp w0, hostw32.ERROR_BROKEN_PIPE
						csetm x0, ne
					elseif_arch x86
					end
				end
			end
			ret
		end
	else
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		.rsc_retry:
		a2 := a1
		a1 := a0
		if_abi darwin_a64
			mov x0, 0
			mov x16, sapphire.SYS_READ
			svc 0x80
			b.cc .rsc_ok
			neg x0, x0
			.rsc_ok:
		elseif_arch aarch64
			mov x0, 0
			mov x8, sapphire.SYS_READ
			svc 0
		elseif_arch x86
			xor edi, edi
			mov eax, sapphire.SYS_READ
			syscall
		end
		t0 = -4
		if r0 == t0 then
			a0 := a1
			a1 := a2
			goto .rsc_retry
		end
		ret
	end
	end

end
align 4
if_const WINDOWS_HOST
else
// _mono_ms() -> ret0=monotonic milliseconds (Linux clock_gettime, Darwin gettimeofday)
_mono_ms:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(ts_sec: u64, ts_nsec: u64), align 16
			t0 = 0
			mem64[stack + frame.ts_sec] = t0
			mem64[stack + frame.ts_nsec] = t0
			addr_stack @a1, frame.ts_sec
			if_abi darwin_a64
				mov x0, @a1
				mov x1, 0
				mov x2, 0
				mov x16, 116             // SYS_GETTIMEOFDAY (returns x0=sec, x1=usec on arm64)
				svc 0x80
				str x0, [sp, frame.ts_sec]
				mov x2, 1000
				mul x1, x1, x2
				str x1, [sp, frame.ts_nsec]
			elseif_arch aarch64
				mov x0, lsys.CLOCK_MONOTONIC
				mov x8, lsys.SYS_CLOCK_GETTIME
				svc 0
			elseif_arch x86
				mov edi, lsys.CLOCK_MONOTONIC
				mov eax, lsys.SYS_CLOCK_GETTIME
				syscall
			end
			t0 = mem64[stack + frame.ts_sec]
			t1 = 1000
			t0 *= t1
			a0 = mem64[stack + frame.ts_nsec]
			movi @t1, 1000000
			if_arch aarch64
				udiv @r0, @a0, @t1
			elseif_arch x86
				mov rax, @a0
				xor edx, edx
				div @t1
			end
			r0 += t0
		end
		ret
	end

align 4
// _sleep_ms(arg0=ms) -> best-effort short sleep (Linux nanosleep, Darwin select)
_sleep_ms:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(ts: u64[2]), align 16
			t0 = 0
			while a0 >=u 1000 do
				a0 -= 1000
				t0 += 1
			end
			mem64[stack + frame.ts] = t0
			t1 = 0
			mem64[stack + frame.ts + 8] = t1
			if_abi darwin_a64
				mov x1, 1000
				mul x0, x0, x1
				str w0, [sp, frame.ts + 8]
				mov x0, 0
				mov x1, 0
				mov x2, 0
				mov x3, 0
				add x4, sp, frame.ts
				mov x16, 93              // SYS_SELECT(timeval)
				svc 0x80
			elseif_arch aarch64
				mov x1, 15625
				lsl x1, x1, 6
				mul x0, x0, x1
				str x0, [sp, frame.ts + 8]
				add x0, sp, frame.ts
				mov x1, 0
				mov x8, lsys.SYS_NANOSLEEP
				svc 0
			elseif_arch x86
				mov rax, @a0
				mov r8d, 1000000
				imul rax, r8
				mov [rsp + frame.ts + 8], rax
				lea rdi, [rsp + frame.ts]
				xor esi, esi
				mov eax, lsys.SYS_NANOSLEEP
				syscall
			end
		end
		ret
	end

align 4
// _sigpipe_set(arg0=act_ptr, arg1=old_ptr_or_0) -> ret0=0 or -errno
// On darwin_a64, SYS_SIGACTION input is struct __sigaction (24B: handler, tramp, mask, flags)
// while output is struct sigaction (16B: handler, mask, flags). When old_ptr != 0, we repack
// old_ptr in place into struct __sigaction so passing old_ptr back on restore is exact.
_sigpipe_set:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t1 @ abi.t1
		t1 := a1
		a2 = a1
		a1 = a0
		a0 = 13
		if_abi darwin_a64
			cbnz x2, .sps_call
			ldr x9, [x1]
			cmp x9, 1
			b.ls .sps_call
			mov x0, 0
			b .sps_done
			.sps_call:
			mov x16, 46              // SYS_SIGACTION
			svc 0x80
			b.cc .sps_ok
			neg x0, x0
			b .sps_done
			.sps_ok:
			cbz @t1, .sps_done
			ldr x9, [@t1, 8]
			str xzr, [@t1, 8]
			str x9, [@t1, 16]
			.sps_done:
		elseif_arch aarch64
			mov x3, 8
			mov x8, lsys.SYS_RT_SIGACTION
			svc 0
		elseif_arch x86
			mov r10d, 8
			mov eax, lsys.SYS_RT_SIGACTION
			syscall
		end
		ret
	end

align 4
// spawn_pipe(arg0=SpawnPipeArgs*) -> ret0=child_exit_code (or -1 on error, -2 on timeout)
// Deadlock-free bidirectional pipe runner with non-blocking ppoll/poll & wall-clock timeout.
spawn_pipe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let args @ abi.s0, in_wr @ abi.s1, out_rd @ abi.s2, obuf @ abi.s3, olen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_in: i32[2], p_out: i32[2], pfd: u64[2], ts: u64[2], wstat: i32, empty_env: u64, pid: u64, in_off: u64, ocap: u64, deadline: u64, timed_out: u64, sigact: u64[4], sigold: u64[4], sig_err: u64, retv: u64, rem_ms: u64), align 16
			args = a0
			t0 = 0
			mem64[stack + frame.empty_env] = t0
			mem32[stack + frame.wstat] = t0:32
			mem64[stack + frame.in_off] = t0
			mem64[stack + frame.timed_out] = t0
			mem64[stack + frame.deadline] = t0
			mem64[stack + frame.rem_ms] = t0
			t0 = -1
			mem64[stack + frame.sig_err] = t0
			in_wr = -1
			out_rd = -1

			// Create stdin pipe (p_in)
			addr_stack @a0, frame.p_in
			if_abi darwin_a64
				mov x1, 0
				mov x16, dsys.SYS_PIPE
				svc 0x80
				b.cc .sp_pi_ok
				mov x0, -1
				b .sp_pi_done
				.sp_pi_ok:
				str w0, [sp, frame.p_in]
				str w1, [sp, frame.p_in + 4]
				mov x0, 0
				.sp_pi_done:
			elseif_arch aarch64
				mov w1, lsys.O_CLOEXEC
				mov x8, lsys.SYS_PIPE2
				svc 0
			elseif_arch x86
				mov esi, lsys.O_CLOEXEC
				mov eax, lsys.SYS_PIPE2
				syscall
			end
			if r0 <s 0 then
				r0 = -1
				goto .sp_ret
			end

			// Create stdout pipe (p_out)
			addr_stack @a0, frame.p_out
			if_abi darwin_a64
				mov x1, 0
				mov x16, dsys.SYS_PIPE
				svc 0x80
				b.cc .sp_po_ok
				mov x0, -1
				b .sp_po_done
				.sp_po_ok:
				str w0, [sp, frame.p_out]
				str w1, [sp, frame.p_out + 4]
				mov x0, 0
				.sp_po_done:
			elseif_arch aarch64
				mov w1, lsys.O_CLOEXEC
				mov x8, lsys.SYS_PIPE2
				svc 0
			elseif_arch x86
				mov esi, lsys.O_CLOEXEC
				mov eax, lsys.SYS_PIPE2
				syscall
			end
			if r0 <s 0 then
				a0:32 = mem32[stack + frame.p_in]
				invoke close_fd
				a0:32 = mem32[stack + frame.p_in + 4]
				invoke close_fd
				r0 = -1
				goto .sp_ret
			end

			// Fork child
			if_abi darwin_a64
				mov x1, 0
				mov x16, dsys.SYS_FORK
				svc 0x80
				b.cc .sp_fk_ok
				mov x0, -1
				b .sp_fk_done
				.sp_fk_ok:
				cbz x1, .sp_fk_done
				mov x0, 0
				.sp_fk_done:
			elseif_arch aarch64
				mov x0, lsys.SIGCHLD
				mov x1, 0
				mov x2, 0
				mov x3, 0
				mov x4, 0
				mov x8, lsys.SYS_CLONE
				svc 0
			elseif_arch x86
				mov edi, lsys.SIGCHLD
				xor esi, esi
				xor edx, edx
				xor r10d, r10d
				xor r8d, r8d
				mov eax, lsys.SYS_CLONE
				syscall
			end

			if r0 <s 0 then
				a0:32 = mem32[stack + frame.p_in]
				invoke close_fd
				a0:32 = mem32[stack + frame.p_in + 4]
				invoke close_fd
				a0:32 = mem32[stack + frame.p_out]
				invoke close_fd
				a0:32 = mem32[stack + frame.p_out + 4]
				invoke close_fd
				r0 = -1
				goto .sp_ret
			end

			if r0 == 0 then
				// Child: redirect stdin <- p_in[0], stdout <- p_out[1], close pipe fds, execve
				a0:32 = mem32[stack + frame.p_in]
				if a0:32 == 0 then
					// Clear FD_CLOEXEC if pipe fd landed directly on stdin (0)
					if_abi darwin_a64
						mov x1, 2
						mov x2, 0
						mov x16, dsys.SYS_FCNTL
						svc 0x80
					elseif_arch aarch64
						mov x1, 2
						mov x2, 0
						mov x8, lsys.SYS_FCNTL
						svc 0
					elseif_arch x86
						mov esi, 2
						xor edx, edx
						mov eax, lsys.SYS_FCNTL
						syscall
					end
				else
					if_abi darwin_a64
						mov x1, 0
						mov x16, dsys.SYS_DUP2
						svc 0x80
					elseif_arch aarch64
						mov x1, 0
						mov x2, 0
						mov x8, lsys.SYS_DUP3
						svc 0
					elseif_arch x86
						xor esi, esi
						xor edx, edx
						mov eax, lsys.SYS_DUP3
						syscall
					end
				end
				a0:32 = mem32[stack + frame.p_out + 4]
				if a0:32 == 1 then
					// Clear FD_CLOEXEC if pipe fd landed directly on stdout (1)
					if_abi darwin_a64
						mov x1, 2
						mov x2, 0
						mov x16, dsys.SYS_FCNTL
						svc 0x80
					elseif_arch aarch64
						mov x1, 2
						mov x2, 0
						mov x8, lsys.SYS_FCNTL
						svc 0
					elseif_arch x86
						mov esi, 2
						xor edx, edx
						mov eax, lsys.SYS_FCNTL
						syscall
					end
				else
					if_abi darwin_a64
						mov x1, 1
						mov x16, dsys.SYS_DUP2
						svc 0x80
					elseif_arch aarch64
						mov x1, 1
						mov x2, 0
						mov x8, lsys.SYS_DUP3
						svc 0
					elseif_arch x86
						mov esi, 1
						xor edx, edx
						mov eax, lsys.SYS_DUP3
						syscall
					end
				end
				a0:32 = mem32[stack + frame.p_in]
				if a0:32 >s 2 then
					invoke close_fd
				end
				a0:32 = mem32[stack + frame.p_in + 4]
				if a0:32 >s 2 then
					invoke close_fd
				end
				a0:32 = mem32[stack + frame.p_out]
				if a0:32 >s 2 then
					invoke close_fd
				end
				a0:32 = mem32[stack + frame.p_out + 4]
				if a0:32 >s 2 then
					invoke close_fd
				end
				a0 = mem64[args + SPA_EXE]
				a1 = mem64[args + SPA_ARGV]
				addr_stack @a2, frame.empty_env
				if_abi darwin_a64
					mov x16, dsys.SYS_EXECVE
					svc 0x80
				elseif_arch aarch64
					mov x8, lsys.SYS_EXECVE
					svc 0
				elseif_arch x86
					mov eax, lsys.SYS_EXECVE
					syscall
				end
				a0 = 127
				invoke exit
			end

			// Parent process
			mem64[stack + frame.pid] = r0
			// Ignore SIGPIPE (13) in parent so early solver exit yields -EPIPE
			// instead of killing parent; save prior disposition for restore.
			t0 = 0
			t1 = 1
			mem64[stack + frame.sigact] = t1
			mem64[stack + frame.sigact + 8] = t0
			mem64[stack + frame.sigact + 16] = t0
			mem64[stack + frame.sigact + 24] = t0
			addr_stack @a0, frame.sigact
			addr_stack @a1, frame.sigold
			invoke _sigpipe_set
			mem64[stack + frame.sig_err] = r0
			a0:32 = mem32[stack + frame.p_in]
			invoke close_fd
			a0:32 = mem32[stack + frame.p_out + 4]
			invoke close_fd

			in_wr:32 = mem32[stack + frame.p_in + 4]
			in_wr = sext32(in_wr)
			out_rd:32 = mem32[stack + frame.p_out]
			out_rd = sext32(out_rd)

			t0 = mem64[args + SPA_IN_LEN]
			if t0 == 0 then
				a0 = in_wr
				invoke close_fd
				in_wr = -1
			else
				a0 = in_wr
				if_abi darwin_a64
					mov x1, 4
					mov x2, dsys.O_NONBLOCK
					mov x16, dsys.SYS_FCNTL
					svc 0x80
				elseif_arch aarch64
					mov x1, 4
					mov x2, lsys.O_NONBLOCK
					mov x8, lsys.SYS_FCNTL
					svc 0
				elseif_arch x86
					mov esi, 4
					mov edx, lsys.O_NONBLOCK
					mov eax, lsys.SYS_FCNTL
					syscall
				end
			end
			a0 = out_rd
			if_abi darwin_a64
				mov x1, 4
				mov x2, dsys.O_NONBLOCK
				mov x16, dsys.SYS_FCNTL
				svc 0x80
			elseif_arch aarch64
				mov x1, 4
				mov x2, lsys.O_NONBLOCK
				mov x8, lsys.SYS_FCNTL
				svc 0
			elseif_arch x86
				mov esi, 4
				mov edx, lsys.O_NONBLOCK
				mov eax, lsys.SYS_FCNTL
				syscall
			end

			// Allocate growable output buffer (4096 initial, zero cap)
			movi @t0, 4096
			mem64[stack + frame.ocap] = t0
			a0 = t0
			invoke alloc
			obuf = r0
			olen = 0

			// Compute deadline if timeout_ms > 0
			t0 = mem64[args + SPA_TIMEOUT]
			if t0 ~= 0 then
				invoke _mono_ms
				t1 = mem64[args + SPA_TIMEOUT]
				r0 += t1
				mem64[stack + frame.deadline] = r0
			end

			// Non-blocking poll loop
			.sp_io_loop:
			if out_rd <s 0 then
				if in_wr <s 0 then
					goto .sp_io_done
				end
			end

			// pollfd[0] = (out_rd, POLLIN), pollfd[1] = (in_wr, POLLOUT)
			mem32[stack + frame.pfd] = out_rd:32
			movi @t0, 1
			mem32[stack + frame.pfd + 4] = t0:32
			mem32[stack + frame.pfd + 8] = in_wr:32
			movi @t0, 4
			mem32[stack + frame.pfd + 12] = t0:32

			t1 = mem64[args + SPA_TIMEOUT]
			if t1 ~= 0 then
				invoke _mono_ms
				t0 = mem64[stack + frame.deadline]
				if r0 >=u t0 then
					goto .sp_timeout
				end
				t0 -= r0
				mem64[stack + frame.rem_ms] = t0
				t1 = 1000
				if_arch aarch64
					udiv @a0, @t0, @t1
					msub @a1, @a0, @t1, @t0
				elseif_arch x86
					mov rax, @t0
					xor edx, edx
					div @t1
					mov @a0, rax
					mov @a1, rdx
				end
				mem64[stack + frame.ts] = a0
				movi @t1, 1000000
				a1 *= t1
				mem64[stack + frame.ts + 8] = a1
				addr_stack @a2, frame.ts
			else
				t0 = 0
				mem64[stack + frame.rem_ms] = t0
				a2 = 0
			end

			addr_stack @a0, frame.pfd
			t1 = mem64[stack + frame.rem_ms]
			if_abi darwin_a64
				mov x2, -1
				cbz @t1, .sp_pl_go
				mov x2, @t1
				.sp_pl_go:
				mov x1, 2
				mov x16, 230
				svc 0x80
				b.cc .sp_pl_ok
				neg x0, x0
				.sp_pl_ok:
			elseif_arch aarch64
				mov x1, 2
				mov x3, 0
				mov x4, 8
				mov x8, lsys.SYS_PPOLL
				svc 0
			elseif_arch x86
				mov esi, 2
				xor r10d, r10d
				mov r8d, 8
				mov eax, lsys.SYS_PPOLL
				syscall
			end
			if r0 <s 0 then
				t0 = -4
				if r0 == t0 then
					goto .sp_io_loop
				end
				goto .sp_io_done
			end
			if r0 == 0 then
				t1 = mem64[args + SPA_TIMEOUT]
				if t1 ~= 0 then
					goto .sp_timeout
				end
				goto .sp_io_loop
			end

			// Stdin write (close immediately on POLLERR/POLLHUP before writing!)
			if in_wr >=s 0 then
				t0:32 = mem32[stack + frame.pfd + 12]
				t0:32 >>= 16
				t1:32 = t0:32
				t1:32 &= 0x18
				if t1:32 ~= 0 then
					a0 = in_wr
					invoke close_fd
					in_wr = -1
				else
					t0:32 &= 4
					if t0:32 ~= 0 then
					a0 = in_wr
					a1 = mem64[args + SPA_IN_BUF]
					t1 = mem64[stack + frame.in_off]
					a1 += t1
					a2 = mem64[args + SPA_IN_LEN]
					a2 -= t1
					if_abi darwin_a64
						mov x16, sapphire.SYS_WRITE
						svc 0x80
						b.cc .sp_wr_ok
						neg x0, x0
						.sp_wr_ok:
					elseif_arch aarch64
						mov x8, sapphire.SYS_WRITE
						svc 0
					elseif_arch x86
						mov eax, sapphire.SYS_WRITE
						syscall
					end
					if r0 >s 0 then
						t1 = mem64[stack + frame.in_off]
						t1 += r0
						mem64[stack + frame.in_off] = t1
						t0 = mem64[args + SPA_IN_LEN]
						if t1 >=u t0 then
							a0 = in_wr
							invoke close_fd
							in_wr = -1
						end
					else
						t0 = -11
						if r0 ~= t0 then
							t0 = -4
							if r0 ~= t0 then
								t0 = -35
								if r0 ~= t0 then
									a0 = in_wr
									invoke close_fd
									in_wr = -1
								end
							end
						end
					end
					end
				end
			end

			// Stdout read
			if out_rd >=s 0 then
				t0:32 = mem32[stack + frame.pfd + 4]
				t0:32 >>= 16
				movi @t1, 0x19
				t0:32 &= t1:32
				if t0:32 ~= 0 then
					movi @a1, 4097
					t0 = olen
					t0 += a1
					t1 = mem64[stack + frame.ocap]
					if t0 >u t1 then
						while t1 <u t0 do
							t1 <<= 1
						end
						mem64[stack + frame.ocap] = t1
						a0 = t1
						invoke alloc
						a1 = r0
						t0 = 0
						while t0 <u olen do
							a2:32 = mem8[obuf + t0]
							mem8[a1 + t0] = a2
							t0 += 1
						end
						obuf = a1
					end
					a0 = out_rd
					a1 = obuf
					a1 += olen
					a2 = mem64[stack + frame.ocap]
					a2 -= olen
					a2 -= 1
					if_abi darwin_a64
						mov x16, sapphire.SYS_READ
						svc 0x80
						b.cc .sp_rd_ok
						neg x0, x0
						.sp_rd_ok:
					elseif_arch aarch64
						mov x8, sapphire.SYS_READ
						svc 0
					elseif_arch x86
						mov eax, sapphire.SYS_READ
						syscall
					end
					if r0 >s 0 then
						olen += r0
					elseif r0 == 0 then
						a0 = out_rd
						invoke close_fd
						out_rd = -1
					else
						t0 = -11
						if r0 ~= t0 then
							t0 = -4
							if r0 ~= t0 then
								t0 = -35
								if r0 ~= t0 then
									a0 = out_rd
									invoke close_fd
									out_rd = -1
								end
							end
						end
					end
				end
			end
			goto .sp_io_loop

			.sp_timeout:
			t0 = 1
			mem64[stack + frame.timed_out] = t0
			a0 = mem64[stack + frame.pid]
			if_abi darwin_a64
				mov x1, 9
				mov x16, dsys.SYS_KILL
				svc 0x80
			elseif_arch aarch64
				mov x1, lsys.SIGKILL
				mov x8, lsys.SYS_KILL
				svc 0
			elseif_arch x86
				mov esi, lsys.SIGKILL
				mov eax, lsys.SYS_KILL
				syscall
			end

			.sp_io_done:
			if in_wr >=s 0 then
				a0 = in_wr
				invoke close_fd
			end
			if out_rd >=s 0 then
				a0 = out_rd
				invoke close_fd
			end
			t0 = 0
			mem8[obuf + olen] = t0
			a0 = mem64[args + SPA_OUT_BUF]
			if a0 ~= 0 then
				mem64[a0] = obuf
			end
			a0 = mem64[args + SPA_OUT_LEN]
			if a0 ~= 0 then
				mem64[a0] = olen
			end

			.sp_wait:
			a0 = mem64[stack + frame.pid]
			addr_stack @a1, frame.wstat
			if_abi darwin_a64
				mov x2, 0
				mov x3, 0
				mov x16, dsys.SYS_WAIT4
				svc 0x80
				b.cc .sp_w_ok
				neg x0, x0
				.sp_w_ok:
			elseif_arch aarch64
				mov x2, 0
				mov x3, 0
				mov x8, lsys.SYS_WAIT4
				svc 0
			elseif_arch x86
				xor edx, edx
				xor r10d, r10d
				mov eax, lsys.SYS_WAIT4
				syscall
			end
			if r0 <s 0 then
				t0 = -4
				if r0 == t0 then
					goto .sp_wait
				end
				r0 = -1
				goto .sp_ret
			end
			t0 = mem64[stack + frame.timed_out]
			if t0 ~= 0 then
				r0 = -2
				goto .sp_ret
			end
			t0:32 = mem32[stack + frame.wstat]
			t1:32 = t0:32
			t1:32 &= 0x7f
			if t1:32 == 0 then
				r0:32 = t0:32
				r0:32 >>= 8
				r0:32 &= 0xff
			else
				r0:32 = t1:32
				r0:32 += 128
			end
			.sp_ret:
			t0 = mem64[stack + frame.sig_err]
			if t0 == 0 then
				mem64[stack + frame.retv] = r0
				addr_stack @a0, frame.sigold
				a1 = 0
				invoke _sigpipe_set
				r0 = mem64[stack + frame.retv]
			end
		end
		ret
	end

end
align 4
// find_solver(arg0=override_cstr_or_0) -> ret0=path_cstr_or_0
// Resolves Unown exclusively by default (exe-relative then standard bin dirs);
// honors explicit `--solver <path>` override (e.g. for Z3 comparison corpus).
find_solver:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let dir @ abi.s0, cand @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 ~= 0 then
				r0 := a0
				goto .fs_ret
			end
			invoke readlink_exe
			if r0 ~= 0 then
				a0 := r0
				invoke path_dirname
				dir := r0
				if dir ~= 0 then
					a0 := dir
					addr.near @a1, .fs_r1
					invoke path_join
					cand := r0
					a0 := cand
					invoke file_exists
					if r0 ~= 0 then
						r0 := cand
						goto .fs_ret
					end
					a0 := dir
					addr.near @a1, .fs_r2
					invoke path_join
					cand := r0
					a0 := cand
					invoke file_exists
					if r0 ~= 0 then
						r0 := cand
						goto .fs_ret
					end
					a0 := dir
					addr.near @a1, .fs_r3
					invoke path_join
					cand := r0
					a0 := cand
					invoke file_exists
					if r0 ~= 0 then
						r0 := cand
						goto .fs_ret
					end
				end
			end
			addr.near @a0, .fs_p1
			invoke file_exists
			if r0 ~= 0 then
				addr.near @r0, .fs_p1
				goto .fs_ret
			end
			addr.near @a0, .fs_p2
			invoke file_exists
			if r0 ~= 0 then
				addr.near @r0, .fs_p2
				goto .fs_ret
			end
			addr.near @a0, .fs_p3
			invoke file_exists
			if r0 ~= 0 then
				addr.near @r0, .fs_p3
				goto .fs_ret
			end
			addr.near @a0, .fs_p4
			invoke file_exists
			if r0 ~= 0 then
				addr.near @r0, .fs_p4
				goto .fs_ret
			end
			r0 = 0
			.fs_ret:
		end
		ret
	end
if_const WINDOWS_HOST
.fs_r1: byte "unown.exe", 0
else
.fs_r1: byte "unown", 0
end
.fs_r2: byte "../unown/build/unown", 0
.fs_r3: byte "../bin/unown", 0
.fs_p1: byte "/usr/local/bin/unown", 0
.fs_p2: byte "/usr/bin/unown", 0
.fs_p3: byte "/opt/homebrew/bin/unown", 0
.fs_p4: byte "/bin/unown", 0
align 4

align 4
if_const WINDOWS_HOST
else
// solver_proc_close(arg0=SolverProc*, arg1=force_kill)
solver_proc_close:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let proc @ abi.s0, fkill @ abi.s1, pid @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(wstat: i32, tries: u64, phase: u64), align 16
			proc := a0
			fkill := a1
			t0 = 0
			mem32[stack + frame.wstat] = t0:32
			mem64[stack + frame.tries] = t0
			mem64[stack + frame.phase] = t0
			a0 = mem64[proc + SP_IN_WR]
			if a0 >=s 0 then
				invoke close_fd
				t0 = -1
				mem64[proc + SP_IN_WR] = t0
			end
			a0 = mem64[proc + SP_OUT_RD]
			if a0 >=s 0 then
				invoke close_fd
				t0 = -1
				mem64[proc + SP_OUT_RD] = t0
			end
			pid = mem64[proc + SP_PID]
			if pid >s 0 then
				if fkill ~= 0 then
					goto .spc_kill_now
				end
				// Graceful: bounded WNOHANG polling (~200ms), then SIGTERM,
				// ~100ms grace, SIGKILL, and blocking reap.
				.spc_poll:
				a0 := pid
				addr_stack @a1, frame.wstat
				if_abi darwin_a64
					mov x2, 1               // WNOHANG
					mov x3, 0
					mov x16, dsys.SYS_WAIT4
					svc 0x80
					b.cc .spc_p_ok
					neg x0, x0
					.spc_p_ok:
				elseif_arch aarch64
					mov x2, lsys.WNOHANG
					mov x3, 0
					mov x8, lsys.SYS_WAIT4
					svc 0
				elseif_arch x86
					mov edx, lsys.WNOHANG
					xor r10d, r10d
					mov eax, lsys.SYS_WAIT4
					syscall
				end
				if r0 >s 0 then
					goto .spc_reaped
				end
				if r0 <s 0 then
					t0 = -4
					if r0 == t0 then
						goto .spc_poll
					end
					goto .spc_reaped
				end
				t0 = mem64[stack + frame.tries]
				t0 += 1
				mem64[stack + frame.tries] = t0
				t1 = mem64[stack + frame.phase]
				if t1 == 0 then
					t1 = 20
				else
					t1 = 10
				end
				if t0 <s t1 then
					a0 = 10
					invoke _sleep_ms
					goto .spc_poll
				end
				t0 = mem64[stack + frame.phase]
				if t0 ~= 0 then
					goto .spc_kill_now
				end
				t0 = 1
				mem64[stack + frame.phase] = t0
				t0 = 0
				mem64[stack + frame.tries] = t0
				a0 := pid
				if_abi darwin_a64
					mov x1, 15              // SIGTERM
					mov x16, dsys.SYS_KILL
					svc 0x80
				elseif_arch aarch64
					mov x1, lsys.SIGTERM
					mov x8, lsys.SYS_KILL
					svc 0
				elseif_arch x86
					mov esi, lsys.SIGTERM
					mov eax, lsys.SYS_KILL
					syscall
				end
				goto .spc_poll
				.spc_kill_now:
				a0 := pid
				if_abi darwin_a64
					mov x1, 9
					mov x16, dsys.SYS_KILL
					svc 0x80
				elseif_arch aarch64
					mov x1, lsys.SIGKILL
					mov x8, lsys.SYS_KILL
					svc 0
				elseif_arch x86
					mov esi, lsys.SIGKILL
					mov eax, lsys.SYS_KILL
					syscall
				end
				.spc_wait:
				a0 := pid
				addr_stack @a1, frame.wstat
				if_abi darwin_a64
					mov x2, 0
					mov x3, 0
					mov x16, dsys.SYS_WAIT4
					svc 0x80
					b.cc .spc_w_ok
					neg x0, x0
					.spc_w_ok:
				elseif_arch aarch64
					mov x2, 0
					mov x3, 0
					mov x8, lsys.SYS_WAIT4
					svc 0
				elseif_arch x86
					xor edx, edx
					xor r10d, r10d
					mov eax, lsys.SYS_WAIT4
					syscall
				end
				if r0 <s 0 then
					t0 = -4
					if r0 == t0 then
						goto .spc_wait
					end
				end
				.spc_reaped:
				t0 = -1
				mem64[proc + SP_PID] = t0
			end
			t0 = 0
			mem64[proc + SP_EXE] = t0
		end
		ret
	end

end
align 4
// _sp_find_sentinel(arg0=buf, arg1=len) -> ret0=line_start (>=0) or -1
_sp_find_sentinel:
	do
		let buf @ abi.arg0, len @ abi.arg1, p @ abi.arg2, q @ abi.arg3, c @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if len <u 17 then
			r0 = -1
			ret
		end
		q = len
		q -= 1
		t0 = mem8[buf + q]
		if t0 ~= 10 then
			r0 = -1
			ret
		end
		if q >u 0 then
			t1 = buf
			t1 += q
			t0 = mem8[t1 - 1]
			if t0 == 13 then
				q -= 1
			end
		end
		p = q
		while p >u 0 do
			t1 = buf
			t1 += p
			t0 = mem8[t1 - 1]
			if t0 == 10 then
				break
			end
			p -= 1
		end
		// Save line start in len (done using original len)
		len := p
		// Strip optional surrounding quotes around "__SAPPHIRE_END__"
		t0 = q
		t0 -= p
		if t0 == 18 then
			t1 = mem8[buf + p]
			if t1 == 34 then
				t0 = buf
				t0 += q
				t1 = mem8[t0 - 1]
				if t1 == 34 then
					p += 1
					q -= 1
				end
			end
		end
		t0 = q
		t0 -= p
		if t0 ~= 16 then
			r0 = -1
			ret
		end
		addr.near @q, _spq_mark
		t1 = 0
		while t1 <u 16 do
			t0 = mem8[buf + p]
			c = mem8[q + t1]
			if t0 ~= c then
				r0 = -1
				ret
			end
			p += 1
			t1 += 1
		end
		r0 := len
		ret
	end
_spq_mark: byte "__SAPPHIRE_END__"
_spq_end:  byte "\n(reset)\n(echo \"__SAPPHIRE_END__\")\n"
_spq_end_e:
SPQ_END_LEN = 35
assert _spq_end_e - _spq_end == SPQ_END_LEN
if_const WINDOWS_HOST
else
align 4
// solver_proc_query(arg0=SolverProc*, arg1=SpawnPipeArgs*) -> ret0=0 ok, -1 error, -2 timeout
// Persistent bidirectional SMT-LIB2 coprocess streaming with (reset)+(echo) synchronization.
solver_proc_query:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let proc @ abi.s0, args @ abi.s1, obuf @ abi.s2, olen @ abi.s3, phase @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_in: i32[2], p_out: i32[2], pfd: u64[2], ts: u64[2], empty_env: u64, in_off: u64, ocap: u64, deadline: u64, sigact: u64[4], sigold: u64[4], sig_err: u64, retv: u64, rem_ms: u64), align 16
			proc := a0
			args := a1
			t0 = 0
			mem64[stack + frame.empty_env] = t0
			mem64[stack + frame.in_off] = t0
			mem64[stack + frame.deadline] = t0
			mem64[stack + frame.rem_ms] = t0
			t0 = -1
			mem64[stack + frame.sig_err] = t0

			// Close existing process if solver path changed
			t0 = mem64[proc + SP_PID]
			if t0 >s 0 then
				a0 = mem64[proc + SP_EXE]
				a1 = mem64[args + SPA_EXE]
				if a0 ~= a1 then
					invoke streq
					if r0 == 0 then
						a0 := proc
						a1 = 0
						invoke solver_proc_close
					end
				end
			end

			// Lazily spawn persistent solver coprocess if not running
			t0 = mem64[proc + SP_PID]
			if t0 <=s 0 then
				// Create stdin pipe (p_in)
				addr_stack @a0, frame.p_in
				if_abi darwin_a64
					mov x1, 0
					mov x16, dsys.SYS_PIPE
					svc 0x80
					b.cc .sq_pi_ok
					mov x0, -1
					b .sq_pi_dn
					.sq_pi_ok:
					str w0, [sp, frame.p_in]
					str w1, [sp, frame.p_in + 4]
					mov x0, 0
					.sq_pi_dn:
				elseif_arch aarch64
					mov w1, lsys.O_CLOEXEC
					mov x8, lsys.SYS_PIPE2
					svc 0
				elseif_arch x86
					mov esi, lsys.O_CLOEXEC
					mov eax, lsys.SYS_PIPE2
					syscall
				end
				if r0 <s 0 then
					r0 = -1
					goto .sq_ret
				end

				// Create stdout pipe (p_out)
				addr_stack @a0, frame.p_out
				if_abi darwin_a64
					mov x1, 0
					mov x16, dsys.SYS_PIPE
					svc 0x80
					b.cc .sq_po_ok
					mov x0, -1
					b .sq_po_dn
					.sq_po_ok:
					str w0, [sp, frame.p_out]
					str w1, [sp, frame.p_out + 4]
					mov x0, 0
					.sq_po_dn:
				elseif_arch aarch64
					mov w1, lsys.O_CLOEXEC
					mov x8, lsys.SYS_PIPE2
					svc 0
				elseif_arch x86
					mov esi, lsys.O_CLOEXEC
					mov eax, lsys.SYS_PIPE2
					syscall
				end
				if r0 <s 0 then
					a0:32 = mem32[stack + frame.p_in]
					invoke close_fd
					a0:32 = mem32[stack + frame.p_in + 4]
					invoke close_fd
					r0 = -1
					goto .sq_ret
				end

				// Fork child
				if_abi darwin_a64
					mov x1, 0
					mov x16, dsys.SYS_FORK
					svc 0x80
					b.cc .sq_fk_ok
					mov x0, -1
					b .sq_fk_dn
					.sq_fk_ok:
					cbz x1, .sq_fk_dn
					mov x0, 0
					.sq_fk_dn:
				elseif_arch aarch64
					mov x0, lsys.SIGCHLD
					mov x1, 0
					mov x2, 0
					mov x3, 0
					mov x4, 0
					mov x8, lsys.SYS_CLONE
					svc 0
				elseif_arch x86
					mov edi, lsys.SIGCHLD
					xor esi, esi
					xor edx, edx
					xor r10d, r10d
					xor r8d, r8d
					mov eax, lsys.SYS_CLONE
					syscall
				end
				if r0 <s 0 then
					a0:32 = mem32[stack + frame.p_in]
					invoke close_fd
					a0:32 = mem32[stack + frame.p_in + 4]
					invoke close_fd
					a0:32 = mem32[stack + frame.p_out]
					invoke close_fd
					a0:32 = mem32[stack + frame.p_out + 4]
					invoke close_fd
					r0 = -1
					goto .sq_ret
				end
				if r0 == 0 then
					// Child: dup stdin/stdout, close pipe fds, execve
					a0:32 = mem32[stack + frame.p_in]
					if a0:32 == 0 then
						if_abi darwin_a64
							mov x1, 2
							mov x2, 0
							mov x16, dsys.SYS_FCNTL
							svc 0x80
						elseif_arch aarch64
							mov x1, 2
							mov x2, 0
							mov x8, lsys.SYS_FCNTL
							svc 0
						elseif_arch x86
							mov esi, 2
							xor edx, edx
							mov eax, lsys.SYS_FCNTL
							syscall
						end
					else
						if_abi darwin_a64
							mov x1, 0
							mov x16, dsys.SYS_DUP2
							svc 0x80
						elseif_arch aarch64
							mov x1, 0
							mov x2, 0
							mov x8, lsys.SYS_DUP3
							svc 0
						elseif_arch x86
							xor esi, esi
							xor edx, edx
							mov eax, lsys.SYS_DUP3
							syscall
						end
					end
					a0:32 = mem32[stack + frame.p_out + 4]
					if a0:32 == 1 then
						if_abi darwin_a64
							mov x1, 2
							mov x2, 0
							mov x16, dsys.SYS_FCNTL
							svc 0x80
						elseif_arch aarch64
							mov x1, 2
							mov x2, 0
							mov x8, lsys.SYS_FCNTL
							svc 0
						elseif_arch x86
							mov esi, 2
							xor edx, edx
							mov eax, lsys.SYS_FCNTL
							syscall
						end
					else
						if_abi darwin_a64
							mov x1, 1
							mov x16, dsys.SYS_DUP2
							svc 0x80
						elseif_arch aarch64
							mov x1, 1
							mov x2, 0
							mov x8, lsys.SYS_DUP3
							svc 0
						elseif_arch x86
							mov esi, 1
							xor edx, edx
							mov eax, lsys.SYS_DUP3
							syscall
						end
					end
					a0:32 = mem32[stack + frame.p_in]
					if a0:32 >s 2 then
						invoke close_fd
					end
					a0:32 = mem32[stack + frame.p_in + 4]
					if a0:32 >s 2 then
						invoke close_fd
					end
					a0:32 = mem32[stack + frame.p_out]
					if a0:32 >s 2 then
						invoke close_fd
					end
					a0:32 = mem32[stack + frame.p_out + 4]
					if a0:32 >s 2 then
						invoke close_fd
					end
					a0 = mem64[args + SPA_EXE]
					a1 = mem64[args + SPA_ARGV]
					addr_stack @a2, frame.empty_env
					if_abi darwin_a64
						mov x16, dsys.SYS_EXECVE
						svc 0x80
					elseif_arch aarch64
						mov x8, lsys.SYS_EXECVE
						svc 0
					elseif_arch x86
						mov eax, lsys.SYS_EXECVE
						syscall
					end
					a0 = 127
					invoke exit
				end

				// Parent: save pid & pipe fds, set O_NONBLOCK
				mem64[proc + SP_PID] = r0
				t0 = mem64[args + SPA_EXE]
				mem64[proc + SP_EXE] = t0
				a0:32 = mem32[stack + frame.p_in]
				invoke close_fd
				a0:32 = mem32[stack + frame.p_out + 4]
				invoke close_fd

				t0:32 = mem32[stack + frame.p_in + 4]
				t0 = sext32(t0)
				mem64[proc + SP_IN_WR] = t0
				a0 := t0
				if_abi darwin_a64
					mov x1, 4
					mov x2, dsys.O_NONBLOCK
					mov x16, dsys.SYS_FCNTL
					svc 0x80
				elseif_arch aarch64
					mov x1, 4
					mov x2, lsys.O_NONBLOCK
					mov x8, lsys.SYS_FCNTL
					svc 0
				elseif_arch x86
					mov esi, 4
					mov edx, lsys.O_NONBLOCK
					mov eax, lsys.SYS_FCNTL
					syscall
				end

				t0:32 = mem32[stack + frame.p_out]
				t0 = sext32(t0)
				mem64[proc + SP_OUT_RD] = t0
				a0 := t0
				if_abi darwin_a64
					mov x1, 4
					mov x2, dsys.O_NONBLOCK
					mov x16, dsys.SYS_FCNTL
					svc 0x80
				elseif_arch aarch64
					mov x1, 4
					mov x2, lsys.O_NONBLOCK
					mov x8, lsys.SYS_FCNTL
					svc 0
				elseif_arch x86
					mov esi, 4
					mov edx, lsys.O_NONBLOCK
					mov eax, lsys.SYS_FCNTL
					syscall
				end
			end

			// Ignore SIGPIPE (13) in parent for every query (after fork so child inherits original),
			// saving prior disposition for restore at .sq_ret.
			t0 = 0
			t1 = 1
			mem64[stack + frame.sigact] = t1
			mem64[stack + frame.sigact + 8] = t0
			mem64[stack + frame.sigact + 16] = t0
			mem64[stack + frame.sigact + 24] = t0
			addr_stack @a0, frame.sigact
			addr_stack @a1, frame.sigold
			invoke _sigpipe_set
			mem64[stack + frame.sig_err] = r0

			// Reuse per-process growable output buffer (4096 initial)
			obuf = mem64[proc + SP_OBUF]
			t0 = mem64[proc + SP_OCAP]
			mem64[stack + frame.ocap] = t0
			if obuf == 0 then
				movi @t0, 4096
				mem64[stack + frame.ocap] = t0
				mem64[proc + SP_OCAP] = t0
				a0 := t0
				invoke alloc
				obuf := r0
				mem64[proc + SP_OBUF] = obuf
			end
			olen = 0

			// Phase 0 = user in_buf, Phase 1 = reset+echo suffix, Phase 2 = write complete
			t0 = mem64[args + SPA_IN_LEN]
			if t0 == 0 then
				phase = 1
			else
				phase = 0
			end

			// Deadline if timeout_ms > 0
			t0 = mem64[args + SPA_TIMEOUT]
			if t0 ~= 0 then
				invoke _mono_ms
				t1 = mem64[args + SPA_TIMEOUT]
				r0 += t1
				mem64[stack + frame.deadline] = r0
			end

			.sq_io_loop:
			t0 = mem64[proc + SP_OUT_RD]
			mem32[stack + frame.pfd] = t0:32
			movi @t0, 1
			mem32[stack + frame.pfd + 4] = t0:32
			if phase <u 2 then
				t0 = mem64[proc + SP_IN_WR]
			else
				t0 = -1
			end
			mem32[stack + frame.pfd + 8] = t0:32
			movi @t0, 4
			mem32[stack + frame.pfd + 12] = t0:32

			t1 = mem64[args + SPA_TIMEOUT]
			if t1 ~= 0 then
				invoke _mono_ms
				t0 = mem64[stack + frame.deadline]
				if r0 >=u t0 then
					goto .sq_timeout
				end
				t0 -= r0
				mem64[stack + frame.rem_ms] = t0
				t1 = 1000
				if_arch aarch64
					udiv @a0, @t0, @t1
					msub @a1, @a0, @t1, @t0
				elseif_arch x86
					mov rax, @t0
					xor edx, edx
					div @t1
					mov @a0, rax
					mov @a1, rdx
				end
				mem64[stack + frame.ts] = a0
				movi @t1, 1000000
				a1 *= t1
				mem64[stack + frame.ts + 8] = a1
				addr_stack @a2, frame.ts
			else
				t0 = 0
				mem64[stack + frame.rem_ms] = t0
				a2 = 0
			end

			addr_stack @a0, frame.pfd
			t1 = mem64[stack + frame.rem_ms]
			if_abi darwin_a64
				mov x2, -1
				cbz @t1, .sq_pl_go
				mov x2, @t1
				.sq_pl_go:
				mov x1, 2
				mov x16, 230
				svc 0x80
				b.cc .sq_pl_ok
				neg x0, x0
				.sq_pl_ok:
			elseif_arch aarch64
				mov x1, 2
				mov x3, 0
				mov x4, 8
				mov x8, lsys.SYS_PPOLL
				svc 0
			elseif_arch x86
				mov esi, 2
				xor r10d, r10d
				mov r8d, 8
				mov eax, lsys.SYS_PPOLL
				syscall
			end
			if r0 <s 0 then
				t0 = -4
				if r0 == t0 then
					goto .sq_io_loop
				end
				goto .sq_err
			end
			if r0 == 0 then
				t1 = mem64[args + SPA_TIMEOUT]
				if t1 ~= 0 then
					goto .sq_timeout
				end
				goto .sq_io_loop
			end

			// Stdin write chunk 0 (user SMT) or chunk 1 (reset + echo sentinel)
			if phase <u 2 then
				t0:32 = mem32[stack + frame.pfd + 12]
				t0:32 >>= 16
				t1:32 = t0:32
				t1:32 &= 0x18
				if t1:32 ~= 0 then
					goto .sq_err
				end
				t0:32 &= 4
				if t0:32 ~= 0 then
					a0 = mem64[proc + SP_IN_WR]
					t1 = mem64[stack + frame.in_off]
					if phase == 0 then
						a1 = mem64[args + SPA_IN_BUF]
						a2 = mem64[args + SPA_IN_LEN]
					else
						addr.near @a1, _spq_end
						a2 = SPQ_END_LEN
					end
					a1 += t1
					a2 -= t1
					if_abi darwin_a64
						mov x16, sapphire.SYS_WRITE
						svc 0x80
						b.cc .sq_wr_ok
						neg x0, x0
						.sq_wr_ok:
					elseif_arch aarch64
						mov x8, sapphire.SYS_WRITE
						svc 0
					elseif_arch x86
						mov eax, sapphire.SYS_WRITE
						syscall
					end
					if r0 >s 0 then
						t1 = mem64[stack + frame.in_off]
						t1 += r0
						if phase == 0 then
							t0 = mem64[args + SPA_IN_LEN]
						else
							t0 = SPQ_END_LEN
						end
						if t1 >=u t0 then
							phase += 1
							t1 = 0
						end
						mem64[stack + frame.in_off] = t1
					else
						t0 = -11
						if r0 ~= t0 then
							t0 = -4
							if r0 ~= t0 then
								t0 = -35
								if r0 ~= t0 then
									goto .sq_err
								end
							end
						end
					end
				end
			end

			// Stdout read
			t0:32 = mem32[stack + frame.pfd + 4]
			t0:32 >>= 16
			movi @t1, 0x19
			t0:32 &= t1:32
			if t0:32 ~= 0 then
				movi @a1, 4097
				t0 = olen
				t0 += a1
				t1 = mem64[stack + frame.ocap]
				if t0 >u t1 then
					while t1 <u t0 do
						t1 <<= 1
					end
					mem64[stack + frame.ocap] = t1
					mem64[proc + SP_OCAP] = t1
					a0 := t1
					invoke alloc
					a1 := r0
					t0 = 0
					while t0 <u olen do
						a2:32 = mem8[obuf + t0]
						mem8[a1 + t0] = a2
						t0 += 1
					end
					obuf := a1
					mem64[proc + SP_OBUF] = obuf
				end
				a0 = mem64[proc + SP_OUT_RD]
				a1 := obuf
				a1 += olen
				a2 = mem64[stack + frame.ocap]
				a2 -= olen
				a2 -= 1
				if_abi darwin_a64
					mov x16, sapphire.SYS_READ
					svc 0x80
					b.cc .sq_rd_ok
					neg x0, x0
					.sq_rd_ok:
				elseif_arch aarch64
					mov x8, sapphire.SYS_READ
					svc 0
				elseif_arch x86
					mov eax, sapphire.SYS_READ
					syscall
				end
				if r0 >s 0 then
					olen += r0
					if phase >=u 2 then
						a0 := obuf
						a1 := olen
						invoke _sp_find_sentinel
						if r0 >=s 0 then
							olen := r0
							t0 = 0
							mem8[obuf + olen] = t0
							a0 = mem64[args + SPA_OUT_BUF]
							if a0 ~= 0 then
								mem64[a0] = obuf
							end
							a0 = mem64[args + SPA_OUT_LEN]
							if a0 ~= 0 then
								mem64[a0] = olen
							end
							r0 = 0
							goto .sq_ret
						end
					end
				elseif r0 == 0 then
					goto .sq_err
				else
					t0 = -11
					if r0 ~= t0 then
						t0 = -4
						if r0 ~= t0 then
							t0 = -35
							if r0 ~= t0 then
								goto .sq_err
							end
						end
					end
				end
			end
			goto .sq_io_loop

			.sq_timeout:
			a0 := proc
			a1 = 1
			invoke solver_proc_close
			r0 = -2
			goto .sq_ret

			.sq_err:
			a0 := proc
			a1 = 1
			invoke solver_proc_close
			r0 = -1
			.sq_ret:
			t0 = mem64[stack + frame.sig_err]
			if t0 == 0 then
				mem64[stack + frame.retv] = r0
				addr_stack @a0, frame.sigold
				a1 = 0
				invoke _sigpipe_set
				r0 = mem64[stack + frame.retv]
			end
		end
		ret
	end
end
