// System runtime, bump allocator, I/O, formatting, strings, paths, diagnostics

if_abi darwin_a64
	import "std/abi/darwin.asm" as dsys
else
	import "std/abi/linux.asm" as lsys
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

contract alloc
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, flags
	stack_max 0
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
contract streq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract tolower_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
end
contract strcaseeq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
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
contract is_ident_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
contract is_ident_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
contract is_valid_ident
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 48
	stack_net 0
end
contract parse_u64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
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
contract i128_fits_signed
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end
contract i128_fits_unsigned
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, flags
	stack_max 0
	stack_net 0
end
contract i128_fits_data_width
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end
contract str_join_dot
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 160
	stack_net 0
end
contract str_has_char
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract i128_cmp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
contract parse_i64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 48
	stack_net 0
end
contract strcmp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract out_hex_bytes
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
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
contract list_dir
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_u16_dec_slice
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract semver_caret_matches
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end
contract buf_append_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract buf_append_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract format_semver_err
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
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
contract spawn_wait
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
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
contract solver_proc_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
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

struct SolverProc
	pid:     i64
	in_wr:   i64
	out_rd:  i64
	exe:     u64
	out_buf: u64
	out_cap: u64
end
assert SolverProc.SIZE == 48
SP_PID    = SolverProc.pid
SP_IN_WR  = SolverProc.in_wr
SP_OUT_RD = SolverProc.out_rd
SP_EXE    = SolverProc.exe
SP_OBUF   = SolverProc.out_buf
SP_OCAP   = SolverProc.out_cap
SP_SIZE   = SolverProc.SIZE

struct SpawnPipeArgs
	exe_path:    u64
	argv_ptr:    u64
	in_buf:      u64
	in_len:      u64
	out_buf_ptr: u64
	out_len_ptr: u64
	timeout_ms:  u64
end
assert SpawnPipeArgs.SIZE == 56
SPA_EXE      = SpawnPipeArgs.exe_path
SPA_ARGV     = SpawnPipeArgs.argv_ptr
SPA_IN_BUF   = SpawnPipeArgs.in_buf
SPA_IN_LEN   = SpawnPipeArgs.in_len
SPA_OUT_BUF  = SpawnPipeArgs.out_buf_ptr
SPA_OUT_LEN  = SpawnPipeArgs.out_len_ptr
SPA_TIMEOUT  = SpawnPipeArgs.timeout_ms
SPA_SIZE     = SpawnPipeArgs.SIZE

align 4
// exit(arg0=code)
exit:
	do
		let code @ abi.arg0
		if_abi darwin_a64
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
			if_abi darwin_a64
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
				if_abi darwin_a64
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

align 4
// alloc(arg0=size) -> ret0=zeroed 8-byte aligned pointer (chains mmap slabs on demand)
alloc:
	do
		let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_sz @ abi.s0, s_slab @ abi.s1
		assert_distinct next, res
		sz += 7
		sz &= ~7
		if sz == 0 then
			sz = 8
		end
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
			// Link 24-byte slab header (next_slab, slab_size, _pad) into ST_SLAB_HEAD
			t0 = mem64[state + sapphire.ST_SLAB_HEAD]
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
write_fd:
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

// strlen(arg0=s) -> ret0=len
strlen:
	do
		let start @ abi.arg0, cursor @ abi.arg1, byte_val @ abi.arg2
		let result @ abi.ret0
		cursor = start
		byte_val = mem8[cursor]
		if byte_val ~= 0 then
			repeat
				cursor += 1
				byte_val = mem8[cursor]
			until byte_val == 0
		end
		cursor -= start
		result = cursor
		ret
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

// read_file_ex(arg0=path, arg1=tmp_mmap_mode) -> ret0=buf (0 on error), ret1=len, arg2=mmap_cap (0 if arena-allocated)
read_file_ex:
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
			if_abi darwin_a64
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
				mov rdi, sapphire.AT_FDCWD
				mov rsi, @path
				mov edx, sapphire.O_RDONLY
				xor r10d, r10d
				mov eax, sapphire.SYS_OPENAT
				syscall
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
				if_abi darwin_a64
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
					mov eax, sapphire.SYS_READ
					syscall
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
					if_abi darwin_a64
						mov x0, @fd
						mov x16, sapphire.SYS_CLOSE
						svc 0x80
					elseif_arch aarch64
						mov x0, @fd
						mov x8, sapphire.SYS_CLOSE
						svc 0
					elseif_arch x86
						mov rdi, @fd
						mov eax, sapphire.SYS_CLOSE
						syscall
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

			// Large file (>= 3584 B): reuse pooled ST_LEX_SCRATCH if available (borrow in arena mode, pop in tmp mode), else mmap_anon (256 KiB, doubling)
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				movi @a1, sapphire.ST_LEX_SCRATCH
				a1 += state
				a2 = 0
				movi @a3, 262144
				t0 = mem64[stack + frame.sv_tmp]
				if t0 == 0 then
					while a2 <u 64 do
						t0 = mem64[a1 + a2]
						if t0 ~= 0 then
							t1 = a2
							t1 += 8
							t1 = mem64[a1 + t1]
							if t1 >=u a3 then
								cap = t1
								res0 = t0
								t0 = 0
								mem64[stack + frame.sv_own] = t0
								goto .rf_big_copy
							end
						end
						a2 += 16
					end
				else
					// Pop smallest ST_LEX_SCRATCH slot >= 256 KiB (caller returns it to pool after lexing)
					a0 = -1
					cap = -1
					while a2 <u 64 do
						t0 = mem64[a1 + a2]
						if t0 ~= 0 then
							t1 = a2
							t1 += 8
							t1 = mem64[a1 + t1]
							if t1 >=u a3 then
								if t1 <u cap then
									cap = t1
									a0 = a2
								end
							end
						end
						a2 += 16
					end
					if a0 >=s 0 then
						a2 = a0
						t1 = mem64[a1 + a2]
						t0 = 0
						mem64[a1 + a2] = t0
						a2 += 8
						mem64[a1 + a2] = t0
						t0 = 1
						mem64[stack + frame.sv_own] = t0
						res0 = t1
						goto .rf_big_copy
					end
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
			if_abi darwin_a64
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
				mov eax, sapphire.SYS_READ
				syscall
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
				if_abi darwin_a64
					mov x0, @fd
					mov x16, sapphire.SYS_CLOSE
					svc 0x80
				elseif_arch aarch64
					mov x0, @fd
					mov x8, sapphire.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					mov eax, sapphire.SYS_CLOSE
					syscall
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
				if_abi darwin_a64
					mov x0, @fd
					mov x16, sapphire.SYS_CLOSE
					svc 0x80
				elseif_arch aarch64
					mov x0, @fd
					mov x8, sapphire.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					mov eax, sapphire.SYS_CLOSE
					syscall
				end
			end
			res0 = 0
			res1 = 0
			a3 = 0
			.rf_ret:
		end
		ret
	end

// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=0 on success, -1 on error
write_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, wrc @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			buf = a1
			len = a2
			if_abi darwin_a64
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
				invoke write_fd
				wrc = res
				if_abi darwin_a64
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

// getcwd() -> ret0=arena C string of CWD (cached in ST_CWD_CACHE), or 0 on error
getcwd:
	if_abi darwin_a64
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
	if_abi darwin_a64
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

// ---- Output Buffer Helpers (ST_OUT_BUF / ST_OUT_LEN) ----

out_overflow_fatal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a0 = 2
		addr.near @a1, .s_out_ovf
		a2 = 39
		if_abi darwin_a64
			mov x16, sapphire.SYS_WRITE
			svc 0x80
		elseif_arch aarch64
			mov x8, sapphire.SYS_WRITE
			svc 0
		elseif_arch x86
			mov eax, sapphire.SYS_WRITE
			syscall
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

hex_digits: byte "0123456789abcdef"

align 4
// ---- String Helpers ----

// streq(arg0=a, arg1=b) -> ret0=1 if equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
streq:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
		let result @ abi.ret0
		if a == b then
			result = 1
			ret
		end
		ca = mem8[a]
		cb = mem8[b]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		.lp:
		ca = mem8[a + 1]
		cb = mem8[b + 1]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 2]
		cb = mem8[b + 2]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 3]
		cb = mem8[b + 3]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 4]
		cb = mem8[b + 4]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		a += 4
		b += 4
		goto .lp
	end

// tolower_char(arg0=c) -> ret0=c
tolower_char:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 >=s 'A' then
			if c:32 <=s 'Z' then
				c:32 += 32
			end
		end
		res := c
		ret
	end

// strcaseeq(arg0=a, arg1=b) -> ret0=1 if ASCII case-insensitive equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
strcaseeq:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
		let res @ abi.ret0
		if a == b then
			res = 1
			ret
		end
		ca = mem8[a]
		cb = mem8[b]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		.lp:
		ca = mem8[a + 1]
		cb = mem8[b + 1]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		ca = mem8[a + 2]
		cb = mem8[b + 2]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		a += 2
		b += 2
		goto .lp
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

// is_ident_start(arg0=c) -> ret0=1/0
is_ident_start:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 == '_' then
			res = 1
			ret
		end
		res := c
		res:32 |= 32
		res:32 -= 'a'
		if res:32 <u 26 then
			res = 1
			ret
		end
		res = 0
		ret
	end

// is_ident_char(arg0=c) -> ret0=1/0
is_ident_char:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 == '_' then
			res = 1
			ret
		end
		res := c
		res:32 -= '0'
		if res:32 <u 10 then
			res = 1
			ret
		end
		res:32 += '0'
		res:32 |= 32
		res:32 -= 'a'
		if res:32 <u 26 then
			res = 1
			ret
		end
		res = 0
		ret
	end

// is_valid_ident(arg0=s) -> ret0=1/0
is_valid_ident:
	do
		let a0 @ abi.arg0, res @ abi.ret0, p @ abi.s0
		frame save abi.lr, abi.s0, align 16
			p = a0
			a0 = mem8[p]
			invoke is_ident_start
			if res ~= 0 then
				repeat
					p += 1
					a0 = mem8[p]
					if a0 == 0 then
						res = 1
						break
					end
					invoke is_ident_char
				until res == 0
			end
		end
		ret
	end

// parse_u64(arg0=cstr) -> ret0=val, ret1=ok(1/0)
parse_u64:
	do
		let s @ abi.arg0, next_c @ abi.arg1
		let val @ abi.arg3, c @ abi.arg4, ten @ abi.arg5
		let res0 @ abi.ret0, res1 @ abi.ret1
		assert_distinct val, res0
		assert_distinct val, res1
		val = 0
		c = mem8[s]
		if c:32 == 0 then
			res0 = 0
			res1 = 0
			ret
		end
		if c:32 == '0' then
			next_c = mem8[s + 1]
			next_c:32 |= 32
			if next_c:32 == 'x' then
				s += 2
				c = mem8[s]
				if c:32 == 0 then
					res0 = 0
					res1 = 0
					ret
				end
				while c:32 ~= 0 do
					if c:32 >=s '0' then
						if c:32 <=s '9' then
							c:32 -= '0'
						else
							c:32 |= 32
							if c:32 <s 'a' then
								res0 = 0
								res1 = 0
								ret
							end
							if c:32 >s 'f' then
								res0 = 0
								res1 = 0
								ret
							end
							c:32 -= 'a'
							c:32 += 10
						end
					else
						res0 = 0
						res1 = 0
						ret
					end
					val <<= 4
					val |= c
					s += 1
					c = mem8[s]
				end
				res0 = val
				res1 = 1
				ret
			end
		end
		ten = 10
		while c:32 ~= 0 do
			c:32 -= '0'
			if c:32 >u 9 then
				res0 = 0
				res1 = 0
				ret
			end
			val *= ten
			val += c
			s += 1
			c = mem8[s]
		end
		res0 = val
		res1 = 1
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_abs: u64, parts_cap: u64), align 16
			orig = a0
			c = mem8[orig]
			if c:32 == '/' then
				a0 = 1
			else
				a0 = 0
			end
			mem64[stack + frame.is_abs] = a0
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
// ---- 128-bit Exact Arithmetic Helpers ----
// Value is (arg0=lo, arg1=hi) two's complement signed 128-bit

// i128_fits_signed(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_signed:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, pow2 @ abi.arg4, bound @ abi.arg5
		let res @ abi.ret0
		if nbits == 64 then
			if hi == 0 then
				if lo >=s 0 then
					res = 1
				else
					res = 0
				end
				ret
			end
			bound = -1
			if hi == bound then
				if lo <s 0 then
					res = 1
				else
					res = 0
				end
				ret
			end
			res = 0
			ret
		end
		sh = nbits
		sh -= 1
		pow2 = 1
		if_arch aarch64
			lsl @pow2, @pow2, @sh
		elseif_arch x86
			shl @pow2, cl
		end
		if hi == 0 then
			bound = pow2
			bound -= 1
			if lo <=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		bound = -1
		if hi == bound then
			bound = pow2
			bound = -bound
			if lo >=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		res = 0
		ret
	end

// i128_fits_unsigned(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_unsigned:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, mask @ abi.arg4, res @ abi.ret0
		if hi ~= 0 then
			res = 0
			ret
		end
		if nbits == 64 then
			res = 1
			ret
		end
		sh = nbits
		mask = 1
		if_arch aarch64
			lsl @mask, @mask, @sh
		elseif_arch x86
			shl @mask, cl
		end
		mask -= 1
		if lo <=u mask then
			res = 1
		else
			res = 0
		end
		ret
	end

// i128_fits_data_width(arg0=lo, arg1=hi, arg2=nbits [8,16,32,64]) -> ret0=1/0
// Accepts [-2^(W-1), 2^W - 1]
i128_fits_data_width:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, bound @ abi.arg4, neg1 @ abi.arg5
		let res @ abi.ret0
		if nbits == 64 then
			if hi == 0 then
				res = 1
				ret
			end
			neg1 = -1
			if hi == neg1 then
				if lo <s 0 then
					res = 1
					ret
				end
			end
			res = 0
			ret
		end
		if hi == 0 then
			sh = nbits
			bound = 1
			if_arch aarch64
				lsl @bound, @bound, @sh
			elseif_arch x86
				shl @bound, cl
			end
			bound -= 1
			if lo <=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		neg1 = -1
		if hi == neg1 then
			sh = nbits
			sh -= 1
			bound = 1
			if_arch aarch64
				lsl @bound, @bound, @sh
			elseif_arch x86
				shl @bound, cl
			end
			bound = -bound
			if lo >=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		res = 0
		ret
	end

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

// str_has_char(arg0=s, arg1=c) -> ret0=1 if found else 0
str_has_char:
	do
		let s @ abi.arg0, target @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		repeat
			c = mem8[s]
			s += 1
			if c:32 == 0 then
				res = 0
				ret
			end
		until c:32 == target:32
		res = 1
		ret
	end

// i128_cmp(arg0=a.lo, arg1=a.hi, arg2=b.lo, arg3=b.hi) -> ret0 = -1, 0, or +1 (signed 128-bit)
i128_cmp:
	do
		let a_lo @ abi.arg0, a_hi @ abi.arg1, b_lo @ abi.arg2, b_hi @ abi.arg3
		let res @ abi.ret0
		if a_hi <s b_hi then
			res = -1
			ret
		end
		if a_hi >s b_hi then
			res = 1
			ret
		end
		if a_lo <u b_lo then
			res = -1
			ret
		end
		if a_lo >u b_lo then
			res = 1
			ret
		end
		res = 0
		ret
	end

// parse_i64(arg0=str) -> ret0=val, ret1=ok(1/0); handles optional leading '-' and 0x/dec
parse_i64:
	do
		let s @ abi.arg0, c @ abi.arg1
		let val @ abi.ret0, ok @ abi.ret1
		let is_neg @ abi.s0
		frame save abi.lr, abi.s0, align 16
			is_neg = 0
			c = mem8[s]
			if c:32 == 0 then
				val = 0
				ok = 0
			else
				if c:32 == '-' then
					is_neg = 1
					s += 1
				end
				invoke parse_u64
				if ok == 0 then
					val = 0
					ok = 0
				else
					if is_neg ~= 0 then
						val = -val
					end
					ok = 1
				end
			end
		end
		ret
	end

// strcmp(arg0=a, arg1=b) -> ret0 = -1 (a < b), 0 (a == b), 1 (a > b)
align 4
strcmp:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3, res @ abi.ret0
		repeat
			ca = mem8[a]
			cb = mem8[b]
			if ca:32 ~= cb:32 then
				if ca:32 <u cb:32 then
					res = -1
				else
					res = 1
				end
				ret
			end
			if ca:32 == 0 then
				res = 0
				ret
			end
			a += 1
			b += 1
		until ca:32 == 0
		res = 0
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

// parse_u16_dec_slice(arg0=ptr, arg1=len) -> ret0=val, ret1=ok(1/0)
align 4
parse_u16_dec_slice:
	do
		let ptr_in @ abi.arg0, len_in @ abi.arg1
		let p @ abi.arg2, n @ abi.arg3, idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		p := ptr_in
		n := len_in
		if n == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		r0 = 0
		idx = 0
		while idx <u n do
			t0:32 = mem8[p + idx]
			if t0 <u '0' then
				r0 = 0
				r1 = 0
				ret
			end
			if t0 >u '9' then
				r0 = 0
				r1 = 0
				ret
			end
			t0 -= '0'
			t1 := r0
			t1 <<= 3
			r0 <<= 1
			r0 += t1
			r0 += t0
			movi @t1, 65535
			if r0 >u t1 then
				r0 = 0
				r1 = 0
				ret
			end
			idx += 1
		end
		r1 = 1
		ret
	end

// semver_caret_matches(arg0=mod_maj, arg1=mod_min, arg2=mod_pat, arg3=req_maj, arg4=req_min, arg5=req_pat) -> ret0=1/0
align 4
semver_caret_matches:
	do
		let mmaj @ abi.arg0, mmin @ abi.arg1, mpat @ abi.arg2
		let rmaj @ abi.arg3, rmin @ abi.arg4, rpat @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 := mmaj
		if rmaj >u 0 then
			if t0 ~= rmaj then
				r0 = 0
				ret
			end
			if mmin >u rmin then
				r0 = 1
				ret
			end
			if mmin == rmin then
				if mpat >=u rpat then
					r0 = 1
					ret
				end
			end
			r0 = 0
			ret
		end
		if rmin >u 0 then
			if t0 ~= 0 then
				r0 = 0
				ret
			end
			if mmin == rmin then
				if mpat >=u rpat then
					r0 = 1
					ret
				end
			end
			r0 = 0
			ret
		end
		if t0 == 0 then
			if mmin == 0 then
				if mpat == rpat then
					r0 = 1
					ret
				end
			end
		end
		r0 = 0
		ret
	end

// buf_append_cstr(arg0=buf, arg1=pos, arg2=cap, arg3=cstr) -> ret0=new_pos
align 4
buf_append_cstr:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, src @ abi.arg3
		let buf @ abi.arg4, t0 @ abi.t0, r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		repeat
			t0:32 = mem8[src]
			if t0:32 == 0 then
				break
			end
			if r0 >=u cap then
				break
			end
			mem8[buf + r0] = t0
			r0 += 1
			src += 1
		until t0:32 == 0
		t0 = 0
		mem8[buf + r0] = t0
		ret
	end

// buf_append_u64(arg0=buf, arg1=pos, arg2=cap, arg3=u16_val) -> ret0=new_pos
align 4
buf_append_u64:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, val @ abi.arg3
		let buf @ abi.arg4, started @ abi.arg5, dig @ abi.t0, p10 @ abi.t1
		let r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		started = 0
		movi @p10, 10000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 1000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 100
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 10
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		if r0 <u cap then
			val += '0'
			mem8[buf + r0] = val
			r0 += 1
		end
		dig = 0
		mem8[buf + r0] = dig
		ret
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
			// Trim trailing slashes except root "/"
			while s_len >u 1 do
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
			// Root "/" already exists
			if s_len == 1 then
				t0 = mem8[s_buf]
				if t0 == '/' then
					r0 = 0
					goto .mp_ret
				end
			end
			s_idx = 1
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
align 4
getpid:
	do
		if_abi darwin_a64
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

align 4
// read_stdin_chunk(arg0=buf, arg1=max_len) -> ret0=bytes_read (0=EOF, <0=err)
read_stdin_chunk:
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

align 4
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
.fs_r1: byte "unown", 0
.fs_r2: byte "../unown/build/unown", 0
.fs_r3: byte "../bin/unown", 0
.fs_p1: byte "/usr/local/bin/unown", 0
.fs_p2: byte "/usr/bin/unown", 0
.fs_p3: byte "/opt/homebrew/bin/unown", 0
.fs_p4: byte "/bin/unown", 0
align 4

// solver_proc_init(arg0=SolverProc*)
solver_proc_init:
	do
		let p @ abi.arg0, t0 @ abi.t0
		t0 = -1
		mem64[p + SP_PID] = t0
		mem64[p + SP_IN_WR] = t0
		mem64[p + SP_OUT_RD] = t0
		t0 = 0
		mem64[p + SP_EXE] = t0
		mem64[p + SP_OBUF] = t0
		mem64[p + SP_OCAP] = t0
		ret
	end

align 4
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
