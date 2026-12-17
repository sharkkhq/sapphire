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

contract init_tables
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 256
	stack_net 0
end

contract alloc
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 224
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

contract write_cstr
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract write_u64_fd
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract read_file
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 16896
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

contract strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract streq_slice
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end

contract streq_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract diag_err
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 384
	stack_net 0
end

contract grow_out
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 256
	stack_net 0
end

contract out_bytes
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
	stack_net 0
end

contract out_cstr
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 384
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

contract out_ch
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
	stack_net 0
end

contract out_u64
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 384
	stack_net 0
end

contract out_i64
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 416
	stack_net 0
end

contract out_nl
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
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

if_abi sysv_x64
	contract hash_blake3
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract hash_blake3
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
		stack_net 0
	end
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

align 4
// init_tables() — portable initialization of dynamically growing compiler tables
init_tables:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_dir @ abi.s0
		frame save abi.lr, abi.s0, align 16
			movi @a0, defs.OUT_INIT_CAP
			invoke mmap_anon
			mem64[state + defs.State.out_buf] = r0
			movi @t0, defs.OUT_INIT_CAP
			mem64[state + defs.State.out_cap] = t0
			t0 = 0
			mem64[state + defs.State.out_len] = t0

			movi @a0, defs.TOK_INIT_CAP * defs.Token.SIZE
			invoke mmap_anon
			mem64[state + defs.State.toks] = r0
			movi @t0, defs.TOK_INIT_CAP
			mem64[state + defs.State.tok_cap] = t0

			movi @a0, defs.DIR_INIT_CAP * 8
			invoke alloc
			s_dir := r0
			mem64[state + defs.State.nodes] = s_dir
			movi @t0, defs.DIR_INIT_CAP
			mem64[state + defs.State.node_page_cap] = t0
			movi @a0, defs.NODE_PAGE_BYTES
			invoke alloc
			mem64[s_dir] = r0
			movi @t0, defs.NODE_PAGE_CNT
			mem64[state + defs.State.node_cap] = t0
			t0 = 1
			mem64[state + defs.State.node_cnt] = t0

			movi @a0, defs.DIR_INIT_CAP * 8
			invoke alloc
			s_dir := r0
			mem64[state + defs.State.types] = s_dir
			movi @t0, defs.DIR_INIT_CAP
			mem64[state + defs.State.type_page_cap] = t0
			movi @a0, defs.TYPE_PAGE_BYTES
			invoke alloc
			mem64[s_dir] = r0
			movi @t0, defs.TYPE_PAGE_CNT
			mem64[state + defs.State.type_cap] = t0

			movi @a0, defs.DIR_INIT_CAP * 8
			invoke alloc
			s_dir := r0
			mem64[state + defs.State.syms] = s_dir
			movi @t0, defs.DIR_INIT_CAP
			mem64[state + defs.State.sym_page_cap] = t0
			movi @a0, defs.SYM_PAGE_BYTES
			invoke alloc
			mem64[s_dir] = r0
			movi @t0, defs.SYM_PAGE_CNT
			mem64[state + defs.State.sym_cap] = t0
			t0 = 1
			mem64[state + defs.State.sym_cnt] = t0

			movi @a0, defs.SYM_HT_BUCKETS * 8
			invoke alloc
			mem64[state + defs.State.sym_ht] = r0
			movi @a0, defs.SCOPE_INIT_CAP * 8
			invoke alloc
			mem64[state + defs.State.scope_starts] = r0
			movi @t0, defs.SCOPE_INIT_CAP
			mem64[state + defs.State.scope_cap] = t0
		end
		ret
	end

align 4
// alloc(arg0=bytes) -> ret0=zeroed 8-byte aligned pointer (chains mmap slabs on demand)
alloc:
	do
		let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0
		let s_sz @ abi.s0, s_slab @ abi.s1
		movi @t0, 0x7ffffffffffffff0
		if sz >u t0 then
			goto .oom_slow
		end
		sz += 7
		sz &= ~7
		if sz == 0 then
			sz = 8
		end
		cur = mem64[state + defs.State.arena_cur]
		next = cur
		next += sz
		endp = mem64[state + defs.State.arena_end]
		if next >=u cur then
			if next <=u endp then
				mem64[state + defs.State.arena_cur] = next
				res = cur
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_sz := sz
			movi @s_slab, defs.ARENA_SLAB_MIN
			movi @t0, 0x4000
			t0 += s_sz
			if t0 >u s_slab then
				s_slab := t0
			end
			movi @t0, 0x3fff
			s_slab += t0
			movi @t0, ~0x3fff
			s_slab &= t0
			sz := s_slab
			invoke mmap_anon
			// Only replace active bump slab if the new slab has more remaining space
			// than the current slab; otherwise return res directly as a dedicated slab.
			t0 := s_slab
			t0 -= s_sz
			cur = mem64[state + defs.State.arena_cur]
			endp = mem64[state + defs.State.arena_end]
			endp -= cur
			if t0 >u endp then
				cur := res
				cur += s_sz
				endp := res
				endp += s_slab
				mem64[state + defs.State.arena_cur] = cur
				mem64[state + defs.State.arena_end] = endp
			end
		end
		ret
	.oom_slow:
		frame save abi.lr, align 16
			sz = 2
			addr.near @cur, .s_oom
			invoke write_cstr
			sz = 2
			invoke exit
		end
	end
.s_oom: byte "fatal: out of arena memory\n", 0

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

// strlen(arg0=cstr) -> ret0=len (aligned 64-bit SWAR word-at-a-time scan)
strlen:
	do
		let start @ abi.arg0, cursor @ abi.arg1, chunk @ abi.arg2, tmp @ abi.arg3
		let mask @ abi.t1, res @ abi.ret0
		cursor := start
		tmp := cursor
		tmp &= 7
		while tmp ~= 0 do
			chunk = mem8[cursor]
			if chunk:32 == 0 then
				cursor -= start
				res := cursor
				ret
			end
			cursor += 1
			tmp := cursor
			tmp &= 7
		end
		movi @mask, 0x0101010101010101
	.word_loop:
		chunk = mem64[cursor]
		tmp := chunk
		tmp -= mask
		chunk = ~chunk
		tmp &= chunk
		chunk := mask
		chunk <<= 7
		tmp &= chunk
		if tmp == 0 then
			cursor += 8
			goto .word_loop
		end
		chunk = mem8[cursor]
		while chunk:32 ~= 0 do
			cursor += 1
			chunk = mem8[cursor]
		end
		cursor -= start
		res := cursor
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

// write_u64_fd(arg0=fd, arg1=u64 val)
write_u64_fd:
	do
		let fd @ abi.s0
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		frame save abi.lr, abi.s0, locals(buf: u8[33]), align 16
			fd = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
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
			a0 = fd
			val = ptr
			end_p -= ptr
			rem = end_p
			invoke write_fd
		end
		ret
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

// ---- String Comparisons ----

// streq_slice(arg0=p1, arg1=l1, arg2=p2, arg3=l2) -> ret0=1 if equal, 0 otherwise
streq_slice:
	do
		let p1 @ abi.arg0, l1 @ abi.arg1, p2 @ abi.arg2, l2 @ abi.arg3
		let lhs @ abi.arg4, rhs @ abi.arg5, res @ abi.ret0
		if l1 ~= l2 then
			res = 0
			ret
		end
		if l1 == 0 then
			res = 1
			ret
		end
		if p1 == p2 then
			res = 1
			ret
		end
		while l1 >=u 8 do
			lhs = mem64[p1]
			rhs = mem64[p2]
			if lhs ~= rhs then
				res = 0
				ret
			end
			p1 += 8
			p2 += 8
			l1 -= 8
		end
		if l1 >=u 4 then
			lhs:32 = mem32[p1]
			rhs:32 = mem32[p2]
			if lhs:32 ~= rhs:32 then
				res = 0
				ret
			end
			p1 += 4
			p2 += 4
			l1 -= 4
		end
		while l1 ~= 0 do
			lhs = mem8[p1]
			rhs = mem8[p2]
			if lhs:32 ~= rhs:32 then
				res = 0
				ret
			end
			p1 += 1
			p2 += 1
			l1 -= 1
		end
		res = 1
		ret
	end

// streq_cstr(arg0=p1, arg1=l1, arg2=cstr) -> ret0=1 if equal, 0 otherwise
streq_cstr:
	do
		let p1 @ abi.arg0, l1 @ abi.arg1, cstr_p @ abi.arg2
		let lhs @ abi.arg3, rhs @ abi.arg4, tmp @ abi.t0, res @ abi.ret0
		if l1 >=u 8 then
			tmp := cstr_p
			tmp &= 7
			while tmp ~= 0 do
				lhs = mem8[p1]
				rhs = mem8[cstr_p]
				if lhs:32 ~= rhs:32 then
					res = 0
					ret
				end
				if rhs:32 == 0 then
					res = 0
					ret
				end
				p1 += 1
				cstr_p += 1
				l1 -= 1
				if l1 <u 8 then
					break
				end
				tmp := cstr_p
				tmp &= 7
			end
			while l1 >=u 8 do
				lhs = mem64[p1]
				rhs = mem64[cstr_p]
				if lhs ~= rhs then
					res = 0
					ret
				end
				movi @tmp, 0x0101010101010101
				lhs -= tmp
				rhs = ~rhs
				lhs &= rhs
				tmp <<= 7
				lhs &= tmp
				if lhs ~= 0 then
					res = 0
					ret
				end
				p1 += 8
				cstr_p += 8
				l1 -= 8
			end
		end
		while l1 ~= 0 do
			lhs = mem8[p1]
			rhs = mem8[cstr_p]
			if lhs:32 ~= rhs:32 then
				res = 0
				ret
			end
			if rhs:32 == 0 then
				res = 0
				ret
			end
			p1 += 1
			cstr_p += 1
			l1 -= 1
		end
		rhs = mem8[cstr_p]
		if rhs:32 == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

// ---- Diagnostics ----

// diag_err(arg0=line, arg1=msg_cstr)
diag_err:
	do
		let line @ abi.s0, msg @ abi.s1, src_p @ abi.s2
		let slen @ abi.s3, mlen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, ptr @ abi.arg4, end_p @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		assert_distinct a1, r0
		assert_distinct a1, a2
		assert_distinct a3, r0
		assert_distinct a3, a2
		assert_distinct t0, r0
		assert_distinct t0, a2
		assert_distinct ptr, r0
		assert_distinct ptr, a2
		assert_distinct end_p, r0
		assert_distinct end_p, a2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[256]), align 16
			line = a0
			msg = a1
			a2 = mem64[state + defs.State.err_cnt]
			a2 += 1
			mem64[state + defs.State.err_cnt] = a2
			a2 = mem64[state + defs.State.last_err_msg]
			if a2 == 0 then
				mem64[state + defs.State.last_err_line] = line
				mem64[state + defs.State.last_err_msg] = msg
			end
			src_p = mem64[state + defs.State.src_path]
			a0 = msg
			invoke strlen
			mlen := r0
			if src_p ~= 0 then
				a0 = src_p
				invoke strlen
				slen := r0
				t0 := slen
				t0 += mlen
				if t0 <u slen then
					goto .fallback_src
				end
				if t0 >u 224 then
					goto .fallback_src
				end
				addr_stack @a3, frame.buf
				a1 := src_p
				a2 := slen
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[a3] = t0
					a3 += 1
					a1 += 1
					a2 -= 1
				end
				t0 = ':'
				mem8[a3] = t0
				a3 += 1
				addr_stack @end_p, frame.buf + 255
				ptr := end_p
				a1 := line
				t0 = 10
				repeat
					if_arch aarch64
						udiv @r0, @a1, @t0
						msub @a2, @r0, @t0, @a1
					elseif_arch x86
						mov rax, @a1
						xor edx, edx
						div @t0
					end
					a2:32 += '0'
					ptr -= 1
					mem8[ptr] = a2
					a1 = r0
				until a1 == 0
				while ptr <u end_p do
					t0 = mem8[ptr]
					mem8[a3] = t0
					a3 += 1
					ptr += 1
				end
				addr.near @a1, .s_col_err
				a2 = 9
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[a3] = t0
					a3 += 1
					a1 += 1
					a2 -= 1
				end
				a1 := msg
				a2 := mlen
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[a3] = t0
					a3 += 1
					a1 += 1
					a2 -= 1
				end
				t0 = 10
				mem8[a3] = t0
				a3 += 1
				addr_stack @a1, frame.buf
				a2 := a3
				a2 -= a1
				a0 = 2
				invoke write_fd
				goto .done
			.fallback_src:
				a0 = 2
				a1 = src_p
				a2 = slen
				invoke write_fd
				a0 = 2
				addr.near @a1, .s_colon
				a2 = 1
				invoke write_fd
				addr_stack @end_p, frame.buf + 255
				ptr := end_p
				a1 := line
				t0 = 10
				repeat
					if_arch aarch64
						udiv @r0, @a1, @t0
						msub @a2, @r0, @t0, @a1
					elseif_arch x86
						mov rax, @a1
						xor edx, edx
						div @t0
					end
					a2:32 += '0'
					ptr -= 1
					mem8[ptr] = a2
					a1 = r0
				until a1 == 0
				a0 = 2
				a1 := ptr
				a2 := end_p
				a2 -= ptr
				invoke write_fd
				a0 = 2
				addr.near @a1, .s_col_err
				a2 = 9
				invoke write_fd
				a0 = 2
				a1 = msg
				a2 = mlen
				invoke write_fd
				a0 = 2
				addr.near @a1, .s_nl
				a2 = 1
				invoke write_fd
			else
				if mlen >u 248 then
					a0 = 2
					addr.near @a1, .s_err
					a2 = 7
					invoke write_fd
					a0 = 2
					a1 = msg
					a2 = mlen
					invoke write_fd
					a0 = 2
					addr.near @a1, .s_nl
					a2 = 1
					invoke write_fd
				else
					addr_stack @a3, frame.buf
					addr.near @a1, .s_err
					a2 = 7
					while a2 ~= 0 do
						t0 = mem8[a1]
						mem8[a3] = t0
						a3 += 1
						a1 += 1
						a2 -= 1
					end
					a1 := msg
					a2 := mlen
					while a2 ~= 0 do
						t0 = mem8[a1]
						mem8[a3] = t0
						a3 += 1
						a1 += 1
						a2 -= 1
					end
					t0 = 10
					mem8[a3] = t0
					a3 += 1
					addr_stack @a1, frame.buf
					a2 := a3
					a2 -= a1
					a0 = 2
					invoke write_fd
				end
			end
		.done:
		end
		ret
	end
.s_colon:   byte ":", 0
.s_col_err: byte ": error: ", 0
.s_err:     byte "error: ", 0
.s_nl:      byte "\n", 0

// ---- Output Buffer Writers ----

align 4
// grow_out(arg0=additional_bytes_needed)
grow_out:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_old @ abi.s0, s_ocap @ abi.s1, s_len @ abi.s2, s_ncap @ abi.s3, s_new @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_old = mem64[state + defs.State.out_buf]
			s_ocap = mem64[state + defs.State.out_cap]
			s_len = mem64[state + defs.State.out_len]
			t0 := s_len
			t0 += a0
			if t0 <u s_len then
				goto .ovf
			end
			s_ncap := s_ocap
			if s_ncap == 0 then
				movi @s_ncap, defs.OUT_INIT_CAP
			end
			while s_ncap <u t0 do
				a1 := s_ncap
				a1 <<= 1
				if a1 <=u s_ncap then
					goto .ovf
				end
				s_ncap := a1
			end
			a0 := s_ncap
			invoke mmap_anon
			s_new := r0
			a0 := s_new
			a1 := s_old
			a2 := s_len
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
			mem64[state + defs.State.out_buf] = s_new
			mem64[state + defs.State.out_cap] = s_ncap
			a0 := s_old
			a1 := s_ocap
			invoke munmap_anon
			goto .ret
		.ovf:
			a0 = 2
			addr.near @a1, .s_out_ovf
			invoke write_cstr
			a0 = 2
			invoke exit
		.ret:
		end
		ret
	end
.s_out_ovf: byte "fatal: output buffer overflow\n", 0

align 4
// out_bytes(arg0=buf, arg1=len)
out_bytes:
	do
		let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let cap @ abi.arg4, end_len @ abi.arg5
		let s_src @ abi.s0, s_cnt @ abi.s1
		dst = mem64[state + defs.State.out_buf]
		cur = mem64[state + defs.State.out_len]
		cap = mem64[state + defs.State.out_cap]
		end_len = cur
		end_len += cnt
		if end_len >=u cur then
			if end_len <=u cap then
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
				mem64[state + defs.State.out_len] = end_len
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_src := src
			s_cnt := cnt
			src := s_cnt
			invoke grow_out
			dst = mem64[state + defs.State.out_buf]
			cur = mem64[state + defs.State.out_len]
			end_len := cur
			end_len += s_cnt
			dst += cur
			src := s_src
			cnt := s_cnt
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
			mem64[state + defs.State.out_len] = end_len
		end
		ret
	end

// out_cstr(arg0=cstr) — single-pass 4x-unrolled pointer copy into growable out_buf
out_cstr:
	do
		let src @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let dst @ abi.arg2, len @ abi.arg3, cap @ abi.arg4, bval @ abi.arg5
		let t0 @ abi.t0
		let s_src @ abi.s0
		bval = mem8[src]
		if bval:32 == 0 then
			ret
		end
		dst = mem64[state + defs.State.out_buf]
		len = mem64[state + defs.State.out_len]
		cap = mem64[state + defs.State.out_cap]
		dst += len
		// Fast 4-byte unrolled loop while >= 4 bytes of headroom remain
		.fast4:
		t0 = len
		t0 += 4
		if t0 >u cap then
			goto .byte_lp
		end
		mem8[dst] = bval
		bval = mem8[src + 1]
		if bval:32 == 0 then
			len += 1
			mem64[state + defs.State.out_len] = len
			ret
		end
		mem8[dst + 1] = bval
		bval = mem8[src + 2]
		if bval:32 == 0 then
			len += 2
			mem64[state + defs.State.out_len] = len
			ret
		end
		mem8[dst + 2] = bval
		bval = mem8[src + 3]
		if bval:32 == 0 then
			len += 3
			mem64[state + defs.State.out_len] = len
			ret
		end
		mem8[dst + 3] = bval
		src += 4
		dst += 4
		len += 4
		bval = mem8[src]
		if bval:32 ~= 0 then
			goto .fast4
		end
		mem64[state + defs.State.out_len] = len
		ret
		.byte_lp:
		repeat
			if len >=u cap then
				goto .slow
			end
			mem8[dst] = bval
			dst += 1
			len += 1
			src += 1
			bval = mem8[src]
		until bval:32 == 0
		mem64[state + defs.State.out_len] = len
		ret
	.slow:
		mem64[state + defs.State.out_len] = len
		frame save abi.lr, abi.s0, align 16
			s_src := src
			invoke strlen
			a1 := r0
			src := s_src
			invoke out_bytes
		end
		ret
	end

align 4
out_json_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let p @ abi.s0, len @ abi.s1, idx @ abi.s2, run_start @ abi.s3, chr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p = a0
			len = a1
			a0 = '"'
			invoke out_ch
			idx = 0
			run_start = 0
			while idx <u len do
				chr:32 = mem8[p + idx]
				if chr:32 >=u 32 then
					if chr:32 ~= '"' then
						if chr:32 ~= '\\' then
							idx += 1
							continue
						end
					end
				end
				if idx >u run_start then
					a0 := p
					a0 += run_start
					a1 := idx
					a1 -= run_start
					invoke out_bytes
				end
				if chr:32 == '"' then
					addr.near @a0, .s_je_quot
					a1 = 2
					invoke out_bytes
				elseif chr:32 == '\\' then
					addr.near @a0, .s_je_bsl
					a1 = 2
					invoke out_bytes
				elseif chr:32 == 10 then
					addr.near @a0, .s_je_n
					a1 = 2
					invoke out_bytes
				elseif chr:32 == 13 then
					addr.near @a0, .s_je_r
					a1 = 2
					invoke out_bytes
				elseif chr:32 == 9 then
					addr.near @a0, .s_je_t
					a1 = 2
					invoke out_bytes
				else
					a0 = ' '
					invoke out_ch
				end
				idx += 1
				run_start := idx
			end
			if idx >u run_start then
				a0 := p
				a0 += run_start
				a1 := idx
				a1 -= run_start
				invoke out_bytes
			end
			a0 = '"'
			invoke out_ch
		end
		ret
	end
.s_je_quot: byte "\\\""
.s_je_bsl:  byte "\\\\"
.s_je_n:    byte "\\n"
.s_je_r:    byte "\\r"
.s_je_t:    byte "\\t"

align 4
out_json_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s = a0
			if s == 0 then
				a0 = '"'
				invoke out_ch
				a0 = '"'
				invoke out_ch
			else
				invoke strlen
				a1 := r0
				a0 = s
				invoke out_json_str
			end
		end
		ret
	end

// out_ch(arg0=ch)
out_ch:
	do
		let bval @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
		let s_ch @ abi.s0
		buf = mem64[state + defs.State.out_buf]
		len = mem64[state + defs.State.out_len]
		cap = mem64[state + defs.State.out_cap]
		if len <u cap then
			mem8[buf + len] = bval
			len += 1
			mem64[state + defs.State.out_len] = len
			ret
		end
		frame save abi.lr, abi.s0, align 16
			s_ch := bval
			bval = 1
			invoke grow_out
			buf = mem64[state + defs.State.out_buf]
			len = mem64[state + defs.State.out_len]
			mem8[buf + len] = s_ch
			len += 1
			mem64[state + defs.State.out_len] = len
		end
		ret
	end

// out_u64(arg0=val)
out_u64:
	do
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2, cap @ abi.arg3
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		if a0 <u 10 then
			val = mem64[state + defs.State.out_buf]
			rem = mem64[state + defs.State.out_len]
			cap = mem64[state + defs.State.out_cap]
			if rem <u cap then
				a0:32 += '0'
				mem8[val + rem] = a0
				rem += 1
				mem64[state + defs.State.out_len] = rem
				ret
			end
		end
		frame save abi.lr, locals(buf: u8[33]), align 16
			val = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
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
			a0 = ptr
			end_p -= ptr
			val = end_p
			invoke out_bytes
		end
		ret
	end

// out_i64(arg0=val)
out_i64:
	do
		let a0 @ abi.arg0, val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			val = a0
			if val <s 0 then
				a0:32 = '-'
				invoke out_ch
				val = -val
			end
			a0 = val
			invoke out_u64
		end
		ret
	end

// out_nl()
out_nl:
	do
		let a0 @ abi.arg0
		a0:32 = 10
		tail_invoke out_ch
	end

// ---- Sandbox Stubs for `hydro test` OS Seam Parity ----

align 4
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
				invoke cpu.has_avx2
				t0 := r0
				a0 := s_ptr
				a1 := s_len
				a2 := s_out
				a3 = 32
				if t0 ~= 0 then
					invoke blake3.hash_avx2 // advise:ignore cpu-feature-mismatch
				else
					invoke blake3.hash
				end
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
