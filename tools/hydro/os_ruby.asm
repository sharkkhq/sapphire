// tools/hydro/os_ruby.asm — Ruby Capability-Handle OS Seam for Hydro (`hydro.exe`)
// Portable across sysv_x64 and aapcs64. Zero POSIX paths, zero `/proc/self/exe`, zero ambient traversal.
// All OS operations route strictly through the RubySandboxCaps handles passed to `_start`.

// ---- Ruby Capability Descriptor (passed in abi.arg0 to `_start`) ----
struct RubySandboxCaps, layout=c
	vm_space:    u64            // +0   VM address-space capability handle
	std_dir_cap: u64            // +8   Read-only directory capability for `std/`
	src_dir_cap: u64            // +16  Read-only directory capability for source files
	out_dir_cap: u64            // +24  Write/create directory capability for output files
	stdout_cap:  u64            // +32  Stream capability handle for stdout (fd 1)
	stderr_cap:  u64            // +40  Stream capability handle for stderr (fd 2)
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

include once "sys_common.asm"
alias init_tables = sys_common.init_tables
alias alloc = sys_common.alloc
alias write_cstr = sys_common.write_cstr
alias write_u64_fd = sys_common.write_u64_fd
alias strlen = sys_common.strlen
alias streq_slice = sys_common.streq_slice
alias streq_cstr = sys_common.streq_cstr
alias diag_err = sys_common.diag_err
alias grow_out = sys_common.grow_out
alias out_bytes = sys_common.out_bytes
alias out_cstr = sys_common.out_cstr
alias out_json_str = sys_common.out_json_str
alias out_json_cstr = sys_common.out_json_cstr
alias out_ch = sys_common.out_ch
alias out_u64 = sys_common.out_u64
alias out_i64 = sys_common.out_i64
alias out_nl = sys_common.out_nl

// ---- Function Contracts ----

contract _resolve_cap_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract exit
	inputs    abi.arg0
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	noreturn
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

contract _write_cap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract write_fd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract read_file
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 16896
	stack_net 0
end

// Ruby isolates writes in out_dir_cap; it exposes no filesystem inode.
contract plan_destination_ok
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract write_file
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract file_exists
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

contract readlink_exe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract is_dir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract list_dir
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract getpid
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract chmod_exec
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract unlink_file
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract spawn_wait
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract hash_blake3
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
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
		addr @caps, hydro_exe.g_ruby_caps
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
		// Reject any `..` segment to enforce strict capability confinement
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

// ---- Process & Memory ----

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
		frame save abi.lr, abi.s0, locals(saved_x8: u64), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_x8]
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
			addr @t0, hydro_exe.g_ruby_caps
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
				ldr x8, [sp, frame.saved_x8]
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
		frame save abi.s0, abi.s1, locals(saved_x8: u64), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
			s_p := a0
			s_sz := a1
			if s_p ~= 0 then
				if s_sz ~= 0 then
					movi @t0, 0x3fff
					t0 += s_sz
					if t0 >=u s_sz then
						s_sz := t0
						movi @t0, ~0x3fff
						s_sz &= t0
						addr @t0, hydro_exe.g_ruby_caps
						t0 = mem64[t0]
						if t0 ~= 0 then
							a0 = mem64[t0 + RubySandboxCaps.vm_space]
							a1 := s_p
							a2 := s_sz
							sys_trap RUBY_SYS_VM_UNMAP
						end
					end
				end
			end
			if_arch aarch64
				ldr x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
		end
		ret
	end

// ---- Capability-Scoped I/O ----

align 4
// _write_cap(arg0=cap, arg1=buf, arg2=len) -> ret0=1 on full write, 0 on error
_write_cap:
	do
		let cap @ abi.s0, buf @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, nw @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, locals(saved_x8: u64), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
			cap = a0
			buf = a1
			rem = a2
			if cap == 0 then
				nw = 0
				goto .done
			end
			while rem ~= 0 do
				a0 = cap
				a1 = buf
				a2 = rem
				sys_trap RUBY_SYS_CAP_WRITE
				if nw <=s 0 then
					break
				end
				buf += nw
				rem -= nw
			end
			if rem == 0 then
				nw = 1
			else
				nw = 0
			end
		.done:
			if_arch aarch64
				ldr x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
		end
		ret
	end

align 4
// write_fd(arg0=fd_or_cap, arg1=buf, arg2=len) -> ret0=1 on full write, 0 on error
write_fd:
	do
		let a0 @ abi.arg0, a3 @ abi.arg3, nw @ abi.ret0
		if a0 == 1 then
			addr @a3, hydro_exe.g_ruby_caps
			a3 = mem64[a3]
			if a3 == 0 then
				nw = 0
				ret
			end
			a0 = mem64[a3 + RubySandboxCaps.stdout_cap]
		elseif a0 == 2 then
			addr @a3, hydro_exe.g_ruby_caps
			a3 = mem64[a3]
			if a3 == 0 then
				nw = 0
				ret
			end
			a0 = mem64[a3 + RubySandboxCaps.stderr_cap]
		end
		tail_invoke _write_cap
	end

READ_STACK_CAP = 16360

// read_file(arg0=path) -> ret0=buf (NUL-terminated, 0 on error), ret1=len
read_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res0 @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let fd @ abi.s0, cap @ abi.s1, buf @ abi.s2, total @ abi.s3, had_err @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_x8: u64, nbuf: u64, ncap: u64, sbuf: u8[READ_STACK_CAP]), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
			a1 = 0
			invoke _resolve_cap_path
			if res0 == 0 then
				res0 = 0
				res1 = 0
				goto .restore_x8
			end
			a0 := res0
			a1 := res1
			a2 = RUBY_OPEN_READ
			sys_trap RUBY_SYS_CAP_OPEN
			if res0 <s 0 then
				res0 = 0
				res1 = 0
				goto .restore_x8
			end
			fd := res0
			addr_stack @buf, frame.sbuf
			movi @cap, READ_STACK_CAP
			total = 0
			had_err = 0

		.rd_stack_loop:
			if total >=u cap then
				goto .promote_mmap
			end
			a0 := fd
			a1 := buf
			a1 += total
			a2 := cap
			a2 -= total
			sys_trap RUBY_SYS_CAP_READ
			if res0 <s 0 then
				had_err = 1
				goto .rd_stack_done
			end
			if res0 == 0 then
				goto .rd_stack_done
			end
			total += res0
			goto .rd_stack_loop

		.rd_stack_done:
			a0 := fd
			sys_trap RUBY_SYS_CAP_CLOSE
			if had_err ~= 0 then
				res0 = 0
				res1 = 0
				goto .restore_x8
			end
			a0 := total
			a0 += 1
			invoke alloc
			mem64[stack + frame.nbuf] = res0
			a0 := res0
			a1 := buf
			a2 := total
			while a2 >=u 8 do
				t0 = mem64[a1]
				mem64[a0] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0 = mem8[a1]
				mem8[a0] = t0
				a0 += 1
				a1 += 1
				a2 -= 1
			end
			t0 = 0
			mem8[a0] = t0
			res0 = mem64[stack + frame.nbuf]
			res1 := total
			goto .restore_x8

		.promote_mmap:
			movi @cap, 65536
			a0 := cap
			invoke mmap_anon
			a0 := res0
			a1 := buf
			a2 := total
			buf := res0
			while a2 >=u 8 do
				t0 = mem64[a1]
				mem64[a0] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0 = mem8[a1]
				mem8[a0] = t0
				a0 += 1
				a1 += 1
				a2 -= 1
			end

		.rd_loop:
			t0 := total
			t0 += 1
			if t0 >=u cap then
				t1 := cap
				t1 <<= 1
				if t1 <=u cap then
					had_err = 1
					goto .rd_done
				end
				mem64[stack + frame.ncap] = t1
				a0 := t1
				invoke mmap_anon
				mem64[stack + frame.nbuf] = res0
				a0 := res0
				a1 := buf
				a2 := total
				while a2 >=u 8 do
					t0 = mem64[a1]
					mem64[a0] = t0
					a0 += 8
					a1 += 8
					a2 -= 8
				end
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[a0] = t0
					a0 += 1
					a1 += 1
					a2 -= 1
				end
				a0 := buf
				a1 := cap
				invoke munmap_anon
				buf = mem64[stack + frame.nbuf]
				cap = mem64[stack + frame.ncap]
			end

			a0 := fd
			a1 := buf
			a1 += total
			a2 := cap
			a2 -= 1
			a2 -= total
			sys_trap RUBY_SYS_CAP_READ
			if res0 <s 0 then
				had_err = 1
				goto .rd_done
			end
			if res0 == 0 then
				goto .rd_done
			end
			total += res0
			goto .rd_loop

		.rd_done:
			a0 := fd
			sys_trap RUBY_SYS_CAP_CLOSE
			if had_err ~= 0 then
				a0 := buf
				a1 := cap
				invoke munmap_anon
				res0 = 0
				res1 = 0
			else
				t0 = 0
				mem8[buf + total] = t0
				t0 := total
				t0 += 1
				movi @t1, 65536
				if t0 <u t1 then
					a0 := t0
					invoke alloc
					mem64[stack + frame.nbuf] = res0
					a0 := res0
					a1 := buf
					a2 := total
					a2 += 1
					while a2 >=u 8 do
						t0 = mem64[a1]
						mem64[a0] = t0
						a0 += 8
						a1 += 8
						a2 -= 8
					end
					while a2 ~= 0 do
						t0 = mem8[a1]
						mem8[a0] = t0
						a0 += 1
						a1 += 1
						a2 -= 1
					end
					a0 := buf
					a1 := cap
					invoke munmap_anon
					res0 = mem64[stack + frame.nbuf]
					res1 := total
				else
					res0 := buf
					res1 := total
				end
			end
		.restore_x8:
			if_arch aarch64
				ldr x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
		end
		ret
	end

plan_destination_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		frame save abi.lr, align 16
			a0 = mem64[state + defs.State.plan_path]
			a1 = 1
			invoke _resolve_cap_path
			if result ~= 0 then
				result = 1
			end
		end
		ret
	end

// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=1 on success, 0 on failure
write_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(saved_x8: u64), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
			buf = a1
			len = a2
			a1 = 1
			invoke _resolve_cap_path
			if res == 0 then
				res = 0
				goto .done
			end
			a0 := res
			a1 := res1
			a2 = RUBY_OPEN_WRCREAT
			sys_trap RUBY_SYS_CAP_OPEN
			if res <s 0 then
				res = 0
			else
				fd = res
				a0 = fd
				a1 = buf
				a2 = len
				invoke _write_cap
				buf = res
				a0 = fd
				sys_trap RUBY_SYS_CAP_CLOSE
				if res <s 0 then
					res = 0
				else
					res = buf
				end
			end
		.done:
			if_arch aarch64
				ldr x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
		end
		ret
	end

// file_exists(arg0=path) -> ret0=1 if exists within capability dir, 0 otherwise
file_exists:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, res1 @ abi.ret1
		frame save abi.lr, locals(saved_x8: u64), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
			a1 = 0
			invoke _resolve_cap_path
			if res == 0 then
				res = 0
				goto .done
			end
			a0 := res
			a1 := res1
			sys_trap RUBY_SYS_CAP_STAT
			if res == 0 then
				res = 1
			else
				res = 0
			end
		.done:
			if_arch aarch64
				ldr x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
		end
		ret
	end

// readlink_exe(arg0=buf, arg1=cap) -> ret0=0 (disabled on Ruby: no `/proc/self/exe` probing)
readlink_exe:
	do
		let res @ abi.ret0
		res = 0
		ret
	end

// ---- Sandbox Stubs for `hydro test` OS Seam Parity ----

// The working directory capability is the root of the accessible tree.
contract parent_depth
	outputs abi.ret0
	clobbers flags
	stack_net 0
end
align 4
parent_depth:
is_dir:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
list_dir:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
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
chmod_exec:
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
spawn_wait:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
if_abi sysv_x64
contract _hash_blake3_avx2_saved
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 16
_hash_blake3_avx2_saved:
	sub rsp, 520
	vmovdqu yword [rsp + 0], ymm0
	vmovdqu yword [rsp + 32], ymm1
	vmovdqu yword [rsp + 64], ymm2
	vmovdqu yword [rsp + 96], ymm3
	vmovdqu yword [rsp + 128], ymm4
	vmovdqu yword [rsp + 160], ymm5
	vmovdqu yword [rsp + 192], ymm6
	vmovdqu yword [rsp + 224], ymm7
	vmovdqu yword [rsp + 256], ymm8
	vmovdqu yword [rsp + 288], ymm9
	vmovdqu yword [rsp + 320], ymm10
	vmovdqu yword [rsp + 352], ymm11
	vmovdqu yword [rsp + 384], ymm12
	vmovdqu yword [rsp + 416], ymm13
	vmovdqu yword [rsp + 448], ymm14
	vmovdqu yword [rsp + 480], ymm15
	call blake3.hash_avx2
	vmovdqu ymm0, yword [rsp + 0]
	vmovdqu ymm1, yword [rsp + 32]
	vmovdqu ymm2, yword [rsp + 64]
	vmovdqu ymm3, yword [rsp + 96]
	vmovdqu ymm4, yword [rsp + 128]
	vmovdqu ymm5, yword [rsp + 160]
	vmovdqu ymm6, yword [rsp + 192]
	vmovdqu ymm7, yword [rsp + 224]
	vmovdqu ymm8, yword [rsp + 256]
	vmovdqu ymm9, yword [rsp + 288]
	vmovdqu ymm10, yword [rsp + 320]
	vmovdqu ymm11, yword [rsp + 352]
	vmovdqu ymm12, yword [rsp + 384]
	vmovdqu ymm13, yword [rsp + 416]
	vmovdqu ymm14, yword [rsp + 448]
	vmovdqu ymm15, yword [rsp + 480]
	add rsp, 520
	ret

hash_blake3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_ptr @ abi.s0, s_len @ abi.s1, s_out @ abi.s2
		movi @t0, 8192
		if a1 >=u t0 then
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				s_ptr := a0
				s_len := a1
				s_out := a2
				// EXE1 is position-independent: resolve the target relative to code.
				invoke cpu.has_avx2
				if r0 ~= 0 then
					addr @t0, _hash_blake3_avx2_saved
				else
					addr @t0, blake3.hash
				end
				a0 := s_ptr
				a1 := s_len
				a2 := s_out
				a3 = 32
				invoke_ind @t0 // advise:contract _hash_blake3_avx2_saved
			end
			ret
		end
		a3 = 32
		tail_invoke blake3.hash
	end
else
hash_blake3:
	do
		let a3 @ abi.arg3
		a3 = 32
		tail_invoke blake3.hash
	end
end

// The standalone compiler has no host compilation spanning several workspaces.
contract iface_fill_in
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers flags
	stack_net 0
end
contract reset_interface_cache
	clobbers flags
	stack_net 0
end
align 4
iface_fill_in:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
reset_interface_cache:
	do
		ret
	end
