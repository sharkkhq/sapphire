// src/os_ruby.asm — Ruby Capability-Handle OS Seam & Compiler Runtime (`sapphire.exe`)
// Portable across sysv_x64 and aapcs64. Zero POSIX paths, zero `/proc/self/exe`, zero ambient traversal.
// Included as sys/platform/vm by src/sapphire_exe.asm; OS calls route through RubySandboxCaps.

// ---- Ruby Capability Descriptor (passed in abi.arg0 to `_start`) ----
struct RubySandboxCaps, layout=c
	vm_space:    u64            // +0   VM address-space capability handle
	std_dir_cap: u64            // +8   Read-only directory capability for `std/`
	src_dir_cap: u64            // +16  Read-only directory capability for input sources & `sapphire.toml`
	out_dir_cap: u64            // +24  Write/create directory capability for compiler outputs
	stdout_cap:  u64            // +32  Stream capability handle for standard output (fd 1)
	stderr_cap:  u64            // +40  Stream capability handle for standard error (fd 2)
	argv_ptr:    u64            // +48  Pointer to argv[0..argc-1] C-string array
	argc:        u64            // +56  Argument count
end
assert RubySandboxCaps.SIZE == 64

// ---- Explicit Ruby Capability Syscall ABI (<= 3 args: abi.arg0..arg2 -> abi.ret0) ----
RUBY_SYS_PROC_EXIT  = 0x01   // (code) -> noreturn
RUBY_SYS_VM_MAP     = 0x10   // (vm_space_cap, bytes, prot_flags) -> addr or <0
RUBY_SYS_VM_UNMAP   = 0x11   // (vm_space_cap, addr, bytes) -> 0 or <0
RUBY_SYS_CAP_OPEN   = 0x20   // (dir_cap, rel_path, open_flags) -> file_cap or <0
RUBY_SYS_CAP_READ   = 0x21   // (file_cap, buf, len) -> bytes_read or <0
RUBY_SYS_CAP_WRITE  = 0x22   // (cap, buf, len) -> bytes_written or <0
RUBY_SYS_CAP_CLOSE  = 0x23   // (cap) -> 0
RUBY_SYS_CAP_STAT   = 0x24   // (dir_cap, rel_path) -> 0 if exists or <0

RUBY_VM_PROT_RW     = 3      // READ | WRITE (strict W^X; never EXEC)
RUBY_OPEN_READ      = 1      // Read-only relative open within dir_cap
RUBY_OPEN_WRCREAT   = 2      // Create/truncate relative open within out_dir_cap

// ---- Shared Compiler Constants, Enums, Structs & State Layout (from src/state.asm) ----
include once "state.asm" as st
HOST_RUBY = 1
// Ruby has no ambient environment or native process execution capability.
contract native_envp
	outputs abi.ret0
	clobbers abi.ret0
	stack_net 0
end
native_envp:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

contract chmod_exec
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.ret0
	stack_net 0
end
chmod_exec:
	do
		let result @ abi.ret0
		result = -1
		ret
	end

contract chmod_nonexec
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.ret0
	stack_net 0
end
chmod_nonexec:
	do
		let result @ abi.ret0
		result = -1
		ret
	end

contract spawn_wait
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.ret0
	stack_net 0
end
spawn_wait:
	do
		let result @ abi.ret0
		result = -1
		ret
	end

contract is_dir
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.ret0
	stack_net 0
end
is_dir:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

contract rmdir_one
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.ret0
	stack_net 0
end
rmdir_one:
	do
		let result @ abi.ret0
		result = -1
		ret
	end

contract list_dir
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.ret0, abi.ret1
	stack_net 0
end
list_dir:
	do
		let result @ abi.ret0, count @ abi.ret1
		result = 0
		count = 0
		ret
	end

contract out_hex_bytes
	inputs abi.arg0, abi.arg1, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
out_hex_bytes:
	do
		let data @ abi.s0, count @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, abi.s0, abi.s1, align 16
			data = a0
			count = a1
			while count ~= 0 do
				a0 = mem8[data]
				a1 = 2
				invoke out_hex_pad
				data += 1
				count -= 1
			end
		end
		ret
	end

// Ruby capabilities have no remap operation. Use storage's live-word copy path.
contract remap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	stack_max 0
	stack_net 0
end
align 4
remap:
	do
		let result @ abi.ret0
		result = 0
		ret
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

// ---- Ruby OS Seam Contracts ----

contract _resolve_cap_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract mkdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract mkdir_p
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract rename_file
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract unlink_file
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract getpid
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract fork_worker
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract wait_worker
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract pipe_open
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract fd_close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract fd_read
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract spawn_pipe
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract find_solver
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract solver_proc_close
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract solver_proc_query
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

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
contract read_file
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract read_stdin_chunk
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract read_file_ex
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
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
contract out_ensure
	inputs    abi.arg0, state
	clobbers  flags
	stack_net 0
end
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
	stack_max 32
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
contract format_semver_err
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ---- Capability-Scoped Path Resolver (Zero Ambient Traversal) ----

align 4
// _resolve_cap_path(arg0=path, arg1=is_write) -> ret0=dir_cap (0 on deny), ret1=rel_path
// Strips logical root '/', rejects any '..' path component, and routes `std/...` -> std_dir_cap,
// other reads -> src_dir_cap, and writes -> out_dir_cap.
_resolve_cap_path:
	do
		let path @ abi.arg0, is_write @ abi.arg1, cur @ abi.arg2, seg_start @ abi.arg3
		let caps @ abi.t0, cbyte @ abi.t1
		let res_cap @ abi.ret0, res_rel @ abi.ret1
		if path == 0 then
			res_cap = 0
			res_rel = 0
			ret
		end
		addr @caps, sapphire_exe.g_ruby_caps
		caps = mem64[caps]
		if caps == 0 then
			res_cap = 0
			res_rel = 0
			ret
		end
		cbyte = mem8[path]
		while cbyte:32 == '/' do
			path += 1
			cbyte = mem8[path]
		end
		if cbyte:32 == 0 then
			res_cap = 0
			res_rel = 0
			ret
		end
		cur = path
		seg_start = 1
		cbyte = mem8[cur]
		while cbyte:32 ~= 0 do
			if seg_start ~= 0 then
				if cbyte:32 == '.' then
					cbyte = mem8[cur + 1]
					if cbyte:32 == '.' then
						cbyte = mem8[cur + 2]
						if cbyte:32 == 0 then
							res_cap = 0
							res_rel = 0
							ret
						end
						if cbyte:32 == '/' then
							res_cap = 0
							res_rel = 0
							ret
						end
					end
				end
			end
			cbyte = mem8[cur]
			if cbyte:32 == '/' then
				seg_start = 1
			else
				seg_start = 0
			end
			cur += 1
			cbyte = mem8[cur]
		end
		if is_write ~= 0 then
			cbyte := path
			res_cap = mem64[caps + RubySandboxCaps.out_dir_cap]
			res_rel := cbyte
			ret
		end
		cbyte = mem8[path]
		if cbyte:32 == 's' then
			cbyte = mem8[path + 1]
			if cbyte:32 == 't' then
				cbyte = mem8[path + 2]
				if cbyte:32 == 'd' then
					cbyte = mem8[path + 3]
					if cbyte:32 == '/' then
						path += 4
						cbyte := path
						res_cap = mem64[caps + RubySandboxCaps.std_dir_cap]
						res_rel := cbyte
						ret
					end
				end
			end
		end
		cbyte := path
		res_cap = mem64[caps + RubySandboxCaps.src_dir_cap]
		res_rel := cbyte
		ret
	end

// ---- 9 Ruby Capability-Handle OS Primitives ----

align 4
// exit(arg0=code) [noreturn]
exit:
	do
		sys_trap RUBY_SYS_PROC_EXIT
	end

align 4
// mmap_anon(arg0=bytes) -> ret0=zeroed 16KiB-aligned anonymous RW mapping via vm_space cap
mmap_anon:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let t0 @ abi.t0
		let s_sz @ abi.s0
		frame save abi.lr, abi.s0, locals(saved_sys: u64), align 16
			if_arch aarch64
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
			addr @t0, sapphire_exe.g_ruby_caps
			t0 = mem64[t0]
			if t0 == 0 then
				goto .oom
			end
			a0 = mem64[t0 + RubySandboxCaps.vm_space]
			a1 := s_sz
			a2 = RUBY_VM_PROT_RW
			sys_trap RUBY_SYS_VM_MAP
			if res <s 0 then
				goto .oom
			end
			if res == 0 then
				goto .oom
			end
			if_arch aarch64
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
.s_mmap_oom: byte "fatal: out of memory (ruby vm_map failed)\n", 0

align 4
// munmap_anon(arg0=ptr, arg1=bytes)
munmap_anon:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let s_p @ abi.s0, s_sz @ abi.s1
		frame save abi.s0, abi.s1, locals(saved_sys: u64), align 16
			if_arch aarch64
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
					addr @t0, sapphire_exe.g_ruby_caps
					t0 = mem64[t0]
					if t0 ~= 0 then
						a0 = mem64[t0 + RubySandboxCaps.vm_space]
						a1 := s_p
						a2 := s_sz
						sys_trap RUBY_SYS_VM_UNMAP
					end
				end
			end
			if_arch aarch64
				ldr x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
		end
		ret
	end

align 4
// write_fd(arg0=fd_or_cap, arg1=buf, arg2=len) -> ret0=0 on complete write, -1 on error
write_fd:
	do
		let cap @ abi.s0, buf @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t1 @ abi.t1, nw @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			buf = a1
			rem = a2
			if a0 == 1 then
				addr @t1, sapphire_exe.g_ruby_caps
				t1 = mem64[t1]
				if t1 == 0 then
					nw = -1
					goto .wfd_ret
				end
				cap = mem64[t1 + RubySandboxCaps.stdout_cap]
			elseif a0 == 2 then
				addr @t1, sapphire_exe.g_ruby_caps
				t1 = mem64[t1]
				if t1 == 0 then
					nw = -1
					goto .wfd_ret
				end
				cap = mem64[t1 + RubySandboxCaps.stderr_cap]
			else
				cap = a0
			end
			if cap == 0 then
				nw = -1
				goto .wfd_ret
			end
			nw = 0
			while rem ~= 0 do
				a0 = cap
				a1 = buf
				a2 = rem
				sys_trap RUBY_SYS_CAP_WRITE
				if nw <=s 0 then
					nw = -1
					break
				end
				buf += nw
				rem -= nw
			end
			if rem == 0 then
				nw = 0
			end
			.wfd_ret:
		end
		ret
	end

align 4
read_file_ex:
	do
		let a3 @ abi.arg3
		frame save abi.lr, align 16
			invoke read_file
			a3 = 0
		end
		ret
	end

align 4
// read_file(arg0=path) -> ret0=buf (NUL terminated, 0 on error), ret1=len
read_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res0 @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, buf @ abi.s1, cap @ abi.s2, total @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sbuf: u8[3584], sv_buf: u64, sv_cap: u64, sv_own: u64), align 16
			path = a0
			a1 = 0
			invoke _resolve_cap_path
			if res0 == 0 then
				res0 = 0
				res1 = 0
				goto .rf_ret
			end
			a0 := res0
			a1 := res1
			a2 = RUBY_OPEN_READ
			sys_trap RUBY_SYS_CAP_OPEN
			if res0 <s 0 then
				res0 = 0
				res1 = 0
				goto .rf_ret
			end
			fd = res0

			addr_stack @buf, frame.sbuf
			movi @cap, 3584
			total = 0
			while total <u cap do
				a0 = fd
				a1 = buf
				a1 += total
				a2 = cap
				a2 -= total
				sys_trap RUBY_SYS_CAP_READ
				if res0 == 0 then
					break
				end
				if res0 <s 0 then
					goto .rf_err_close
				end
				total += res0
			end

			if total <u cap then
				a0 = fd
				sys_trap RUBY_SYS_CAP_CLOSE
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

			t0 = mem64[state + st.ST_OUT_BUF]
			if t0 ~= 0 then
				t0 = mem64[state + st.ST_LEX_SCRATCH]
				if t0 ~= 0 then
					cap = mem64[state + st.ST_LEX_SCRATCH_CAP]
					res0 = t0
					t0 = 0
					mem64[stack + frame.sv_own] = t0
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
			a0 = fd
			a1 = buf
			a1 += total
			a2 = cap
			a2 -= total
			sys_trap RUBY_SYS_CAP_READ
			if res0 == 0 then
				goto .rf_big_eof
			end
			if res0 <s 0 then
				goto .rf_err_unmap
			end
			total += res0
			goto .rf_big_lp

			.rf_big_eof:
			a0 = fd
			sys_trap RUBY_SYS_CAP_CLOSE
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

			.rf_done:
			a0 = mem64[state + st.ST_DEP_PATH]
			if a0 ~= 0 then
				a0 = path
				invoke dep_record
			end
			res0 = buf
			res1 = total
			goto .rf_ret

			.rf_err_unmap:
			t0 = mem64[stack + frame.sv_own]
			if t0 ~= 0 then
				a0 = buf
				a1 = cap
				invoke munmap_anon
			end
			.rf_err_close:
			a0 = fd
			sys_trap RUBY_SYS_CAP_CLOSE
			res0 = 0
			res1 = 0
			.rf_ret:
		end
		ret
	end

align 4
// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=0 on success, -1 on error
write_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, wrc @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			buf = a1
			len = a2
			a1 = 1
			invoke _resolve_cap_path
			if res == 0 then
				res = -1
				goto .wf_ret
			end
			a0 := res
			a1 := res1
			a2 = RUBY_OPEN_WRCREAT
			sys_trap RUBY_SYS_CAP_OPEN
			if res <s 0 then
				res = -1
			else
				fd = res
				a0 = fd
				a1 = buf
				a2 = len
				invoke write_fd
				wrc = res
				a0 = fd
				sys_trap RUBY_SYS_CAP_CLOSE
				if wrc ~= 0 then
					res = -1
				elseif res <s 0 then
					res = -1
				else
					res = 0
				end
			end
			.wf_ret:
		end
		ret
	end

align 4
// file_exists(arg0=path) -> ret0=1 if exists within capability dir, 0 otherwise
file_exists:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, res1 @ abi.ret1
		frame save abi.lr, align 16
			a1 = 0
			invoke _resolve_cap_path
			if res == 0 then
				res = 0
				goto .fe_ret
			end
			a0 := res
			a1 := res1
			sys_trap RUBY_SYS_CAP_STAT
			if res == 0 then
				res = 1
			else
				res = 0
			end
			.fe_ret:
		end
		ret
	end

align 4
// getcwd() -> ret0="/" logical sandbox root (zero ambient cwd traversal)
getcwd:
	do
		let res @ abi.ret0
		addr.near @res, .s_logical_root
		ret
	end
.s_logical_root: byte "/", 0

align 4
// readlink_exe() -> ret0=0 (disabled on Ruby: no `/proc/self/exe` probing)
readlink_exe:
	do
		let res @ abi.ret0
		res = 0
		ret
	end

align 4
out_overflow_fatal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		addr @a0, sapphire_exe.g_ruby_caps
		a0 = mem64[a0]
		if a0 ~= 0 then
			a0 = mem64[a0 + RubySandboxCaps.stderr_cap]
			if a0 ~= 0 then
				addr.near @a1, .s_out_ovf
				a2 = 39
				sys_trap RUBY_SYS_CAP_WRITE
			end
		end
		a0 = 2
		tail_invoke exit
	end
.s_out_ovf: byte "fatal: output buffer capacity exceeded\n", 0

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
		cur = mem64[state + st.ST_ARENA_CUR]
		next = cur
		next += sz
		endp = mem64[state + st.ST_ARENA_END]
		if next >=u cur then
			if next <=u endp then
				mem64[state + st.ST_ARENA_CUR] = next
				res = cur
				ret
			end
		end
		.slow:
		// Slow path: allocate a fresh anonymous RW slab via mmap_anon and link into st.ST_SLAB_HEAD
		frame save abi.lr, abi.s0, abi.s1, locals(sv_a4: u64, sv_a5: u64, sv_t0: u64, sv_t1: u64), align 16
			mem64[stack + frame.sv_a4] = a4
			mem64[stack + frame.sv_a5] = a5
			mem64[stack + frame.sv_t0] = t0
			mem64[stack + frame.sv_t1] = t1
			s_sz := sz
			movi @t0, 0x7fffffffffffffff
			if s_sz >=u t0 then
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke exit
			end
			movi @s_slab, st.ARENA_SLAB_MIN
			t0 = st.SLAB_HDR_SIZE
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
			t0 = mem64[state + st.ST_SLAB_HEAD]
			if t0 ~= 0 then
				mem64[t0 + 16] = res
			end
			mem64[res] = t0
			mem64[res + 8] = s_slab
			mem64[state + st.ST_SLAB_HEAD] = res
			// Return slab + st.SLAB_HDR_SIZE; only replace active bump slab if new tail is larger than old remaining space
			endp := res
			endp += s_slab
			res += st.SLAB_HDR_SIZE
			cur := res
			cur += s_sz
			t0 = endp
			t0 -= cur
			t1 = mem64[state + st.ST_ARENA_END]
			next = mem64[state + st.ST_ARENA_CUR]
			t1 -= next
			if t0 >u t1 then
				mem64[state + st.ST_ARENA_CUR] = cur
				mem64[state + st.ST_ARENA_END] = endp
			end
			t1 = mem64[stack + frame.sv_t1]
			t0 = mem64[stack + frame.sv_t0]
			a5 = mem64[stack + frame.sv_a5]
			a4 = mem64[stack + frame.sv_a4]
		end
		ret
	end
.s_oom: byte "fatal: out of arena memory\n", 0

align 4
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
			list = mem64[state + st.ST_DEP_LIST]
			len = mem64[state + st.ST_DEP_LEN]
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
				cap = mem64[state + st.ST_DEP_CAP]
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
					mem64[state + st.ST_DEP_LIST] = list
					mem64[state + st.ST_DEP_CAP] = cap
				end
				mem64[list + len * 8] = norm
				len += 1
				mem64[state + st.ST_DEP_LEN] = len
			end
		end
		ret
	end


// canon_path(arg0=path) -> ret0=canonical deduplication path (relative if inside CWD, else normalized abs)
canon_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let c0 @ abi.arg2, c1 @ abi.arg3, idx @ abi.arg4
		let p_in @ abi.s0, cwd @ abi.s1, norm @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			p_in = a0
			invoke getcwd
			cwd = res
			if cwd == 0 then
				a0 = p_in
				invoke path_normalize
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
				norm = res

				idx = 0
				repeat
					c1 = mem8[cwd + idx]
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
						res = norm
						break
					end
					idx += 1
				until idx <s 0
			end
		end
		ret
	end
.s_canon_dot: byte ".", 0
align 4

align 4
// out_ensure(arg0=needed_len) — grows st.ST_OUT_BUF via mmap_anon (preserving all GP regs)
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
			s_obuf = mem64[state + st.ST_OUT_BUF]
			s_ocap = mem64[state + st.ST_OUT_CAP]
			s_olen = mem64[state + st.ST_OUT_LEN]
			if s_need >u s_ocap then
				s_ncap = s_ocap
				movi @t0, st.OUT_INIT_CAP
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
				t1 = mem64[state + st.ST_OUT_MMAP]
				if t1 ~= 0 then
					if t1 == s_obuf then
						a0 = s_obuf
						a1 = s_ocap
						invoke munmap_anon
						mem64[state + st.ST_OUT_MMAP] = s_olen
					end
				else
					mem64[state + st.ST_OUT_MMAP] = s_olen
				end
				mem64[state + st.ST_OUT_BUF] = s_olen
				mem64[state + st.ST_OUT_CAP] = s_ncap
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
		buf = mem64[state + st.ST_OUT_BUF]
		len = mem64[state + st.ST_OUT_LEN]
		cap = mem64[state + st.ST_OUT_CAP]
		if len >=u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = len
				val += 1
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + st.ST_OUT_BUF]
		end
		mem8[buf + len] = val
		len += 1
		mem64[state + st.ST_OUT_LEN] = len
		ret
	end

// out_push_u16(arg0=val) — direct little-endian 16-bit leaf store
out_push_u16:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + st.ST_OUT_BUF]
		len = mem64[state + st.ST_OUT_LEN]
		cap = mem64[state + st.ST_OUT_CAP]
		next = len
		next += 2
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + st.ST_OUT_BUF]
		end
		mem16[buf + len] = val:32
		mem64[state + st.ST_OUT_LEN] = next
		ret
	end

// out_push_u32(arg0=val) — direct little-endian 32-bit leaf store
out_push_u32:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + st.ST_OUT_BUF]
		len = mem64[state + st.ST_OUT_LEN]
		cap = mem64[state + st.ST_OUT_CAP]
		next = len
		next += 4
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + st.ST_OUT_BUF]
		end
		mem32[buf + len] = val:32
		mem64[state + st.ST_OUT_LEN] = next
		ret
	end

// out_push_u64(arg0=val) — direct little-endian 64-bit leaf store
out_push_u64:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + st.ST_OUT_BUF]
		len = mem64[state + st.ST_OUT_LEN]
		cap = mem64[state + st.ST_OUT_CAP]
		next = len
		next += 8
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + st.ST_OUT_BUF]
		end
		mem64[buf + len] = val
		mem64[state + st.ST_OUT_LEN] = next
		ret
	end

// out_bytes(arg0=ptr, arg1=len) — 8-byte word-wide copy + byte tail
out_bytes:
	do
		let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let cap @ abi.arg4, end_len @ abi.arg5
		dst = mem64[state + st.ST_OUT_BUF]
		cur = mem64[state + st.ST_OUT_LEN]
		cap = mem64[state + st.ST_OUT_CAP]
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
			dst = mem64[state + st.ST_OUT_BUF]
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
		mem64[state + st.ST_OUT_LEN] = end_len
		ret
	end

// out_fill(arg0=byte, arg1=count) — 8-byte word-wide fill + byte tail
out_fill:
	do
		let b @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let wfill @ abi.arg4, end_len @ abi.arg5, tmp @ abi.t0
		dst = mem64[state + st.ST_OUT_BUF]
		cur = mem64[state + st.ST_OUT_LEN]
		wfill = mem64[state + st.ST_OUT_CAP]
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
			dst = mem64[state + st.ST_OUT_BUF]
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
		mem64[state + st.ST_OUT_LEN] = end_len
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

// out_json_str(arg0=ptr, arg1=len) — emits RFC 8259 quoted & escaped JSON string to st.ST_OUT_BUF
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

align 4
// mkdir_one(arg0=path) -> ret0=-1 (unsupported in Ruby EXE1 sandbox)
mkdir_one:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
mkdir_p:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
rename_file:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
unlink_file:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
getpid:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
fork_worker:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
wait_worker:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
pipe_open:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
fd_close:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
fd_read:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
// spawn_pipe(arg0=SpawnPipeArgs*) -> ret0=-1 (unsupported in Ruby EXE1 sandbox)
spawn_pipe:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
// find_solver(arg0=override_cstr_or_0) -> ret0=0 (unsupported in Ruby EXE1 sandbox)
find_solver:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
solver_proc_close:
	do
		ret
	end

align 4
solver_proc_query:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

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
		let p @ abi.arg0, c @ abi.arg1, a1 @ abi.arg1
		let orig @ abi.s0, last_sl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			orig = p
			last_sl = 0
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == '/' then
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

// path_normalize(arg0=path) -> ret0=normalized path (collapses ./ and foo/..)
path_normalize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, c @ abi.arg2, idx @ abi.arg3
		let res @ abi.ret0
		let orig @ abi.s0, parts @ abi.s1, nparts @ abi.s2, p @ abi.s3, tok @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_abs: u64), align 16
			orig = a0
			c = mem8[orig]
			if c:32 == '/' then
				a0 = 1
			else
				a0 = 0
			end
			mem64[stack + frame.is_abs] = a0
			// Allocate parts array (up to 128 ptrs) and copy of path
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
							a1 = mem64[stack + frame.is_abs]
							if a1 == 0 then
								if nparts <s 128 then
									mem64[parts + nparts * 8] = tok
									nparts += 1
								end
							end
						end
					else
						if nparts <s 128 then
							mem64[parts + nparts * 8] = tok
							nparts += 1
						end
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
			a1 = mem64[stack + frame.is_abs]
			if a1 ~= 0 then
				c:32 = '/'
				mem8[p] = c
				p += 1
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
			errs = mem64[state + st.ST_ERR_COUNT]
			errs += 1
			mem64[state + st.ST_ERR_COUNT] = errs
			errs = mem64[state + st.ST_OUT_BUF]
			if errs ~= 0 then
				errs = mem64[state + st.ST_LAST_ERR_MSG]
				if errs == 0 then
					mem64[state + st.ST_LAST_ERR_FILE] = file
					mem64[state + st.ST_LAST_ERR_LINE] = line
					mem64[state + st.ST_LAST_ERR_MSG] = msg
				end
			end
			errs = mem64[state + st.ST_DIAG_QUIET]
			if errs == 0 then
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

			t0 = mem64[s_mod + st.MOD_FLAGS]
			t0 &= st.MODF_HAS_VER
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
				a3 = mem64[s_mod + st.MOD_FLAGS]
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
				a3 = mem64[s_mod + st.MOD_FLAGS]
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
				a3 = mem64[s_mod + st.MOD_FLAGS]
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

align 4
read_stdin_chunk:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
