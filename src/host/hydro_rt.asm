// Embedded Hydro runtime. Mapping headers live outside each returned allocation.
include once "../../tools/hydro/sys_common.asm" as sys_common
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

contract workspace_init
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract workspace_destroy
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _workspace_new
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract reset_interface_cache
	inputs state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
if_abi sysv_x64
	contract iface_fill_in
		inputs abi.arg0, abi.arg1, abi.arg2, state
		outputs abi.ret0
		clobbers abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
	contract _iface_fill_cb
		callback
		inputs abi.arg0, state
		outputs abi.ret0
		clobbers abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract iface_fill_in
		inputs abi.arg0, abi.arg1, abi.arg2, state
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
	contract _iface_fill_cb
		callback
		inputs abi.arg0, state
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
end
if_abi sysv_x64
	contract mmap_anon
		inputs state
		outputs abi.ret0
		clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_net 0
	end
else
	contract mmap_anon
		inputs abi.arg0, state
		outputs abi.ret0
		clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_net 0
	end
end
contract munmap_anon
	inputs abi.arg0, abi.arg1, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
contract read_file
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
contract file_exists
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_net 0
end
contract parent_depth
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract write_fd
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, flags
	stack_net 0
end
if_abi sysv_x64
	contract exit
		inputs abi.arg0, state
		outputs abi.ret0
		clobbers abi.ret0, abi.t0, flags
		stack_net 0
	end
else
	contract exit
		inputs abi.arg0, state
		clobbers abi.t0, flags
		stack_net 0
	end
end

contract record_import
	inputs abi.arg0, abi.arg1
	clobbers flags
	stack_net 0
end
contract emit_path
	inputs abi.arg0, abi.arg1, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
if_abi sysv_x64
	contract hash_blake3
		inputs abi.arg0, abi.arg1, abi.arg2
		clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract hash_blake3
		inputs abi.arg0, abi.arg1, abi.arg2
		clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
		stack_net 0
	end
end
contract readlink_exe
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
contract apply
	inputs state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Header [next, base, mapped size, 0]. The initial header is at base; later
// headers occupy an extra 16 KiB page so the caller retains the exact base.
SLAB_HEADER = 32
SLAB_PAGE = 0x4000

// workspace_init(host: arg0) -> workspace: ret0. Every workspace of one host
// compilation shares the host's module interface cache, created on first use.
align 4
workspace_init:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let host @ abi.s0, workspace @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			host = a0
			invoke _workspace_new
			workspace = r0
			t0 = mem64[host + sapphire.ST_CACHE_FLAGS]
			t0 &= sapphire.CACHEF_NO_HYDRO_IFACE
			if t0 ~= 0 then
				goto .done
			end
			if workspace ~= 0 then
				r0 = mem64[host + sapphire.ST_HYDRO_IFACE]
				if r0 == 0 then
					a0 = host
					invoke _workspace_new
					if r0 ~= 0 then
						t0 = 1
						mem64[r0 + defs.State.iface_building] = t0
						mem64[host + sapphire.ST_HYDRO_IFACE] = r0
					end
				end
				mem64[workspace + defs.State.iface_image] = r0
			end
		.done:
			r0 = workspace
		end
		ret
	end

// reset_interface_cache() — host State pinned; no workspace of the compilation may be live.
align 4
reset_interface_cache:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
		frame save abi.lr, align 16
			a0 = mem64[state + sapphire.ST_HYDRO_IFACE]
			if a0 ~= 0 then
				t0 = 0
				mem64[state + sapphire.ST_HYDRO_IFACE] = t0
				invoke workspace_destroy
			end
		end
		ret
	end

// iface_fill_in(cache: arg0, workspace: arg1, fill: arg2) -> usable: ret0
// Runs fill(workspace) (interop.iface_fill) with state = cache.
align 4
iface_fill_in:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, locals(saved: u64), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
				mov x28, @a0 // advise:ignore pin-clobber
			elseif_arch x86
				mov [rsp + frame.saved], r15
				mov r15, @a0 // advise:ignore pin-clobber
			end
			a0 := a1
			invoke_ind @a2 // advise:contract _iface_fill_cb
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
		end
		ret
	end

align 4
_workspace_new:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let host @ abi.s0, base @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(saved: u64), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			host = a0
			movi @a0, defs.ARENA_SLAB_INIT
			invoke sys.mmap_anon
			base = r0
			if base == 0 then
				goto .done
			end
			t0 = 0
			mem64[base] = t0
			mem64[base + 8] = base
			movi @t0, defs.ARENA_SLAB_INIT
			mem64[base + 16] = t0
			t0 = 0
			mem64[base + 24] = t0
			t0 = base
			t0 += SLAB_HEADER
			if_arch aarch64
				mov x28, @t0 // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @t0 // advise:ignore pin-clobber
			end
			mem64[state + defs.State.host_state] = host
			mem64[state + defs.State.slab_head] = base
			t0 = 1
			mem64[state + defs.State.embedded_mode] = t0
			mem64[state + defs.State.diag_suppressed] = t0
			t0 = state
			t0 += defs.State.SIZE
			t0 += 7
			t0 &= ~7
			mem64[state + defs.State.arena_cur] = t0
			t1 = base
			movi @t0, defs.ARENA_SLAB_INIT
			t1 += t0
			mem64[state + defs.State.arena_end] = t1
			invoke init_tables
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			r0 = base
			r0 += SLAB_HEADER
		.done:
		end
		ret
	end

align 4
workspace_destroy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let workspace @ abi.s0, node @ abi.s1, next @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			workspace = a0
			if workspace == 0 then
				goto .done
			end
			node = mem64[workspace + defs.State.slab_head]
			while node ~= 0 do
				next = mem64[node]
				a0 = mem64[node + 8]
				a1 = mem64[node + 16]
				invoke sys.munmap_anon
				node = next
			end
		.done:
		end
		ret
	end

align 4
mmap_anon:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let workspace @ abi.s0, size @ abi.s1, base @ abi.s2, node @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(saved: u64), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			workspace = state
			size = a0
			if size == 0 then
				movi @size, SLAB_PAGE
			end
			movi @t0, SLAB_PAGE - 1
			t0 += size
			if t0 <u size then
				goto .overflow
			end
			movi @t1, ~(SLAB_PAGE - 1)
			t0 &= t1
			size = t0
			movi @t1, SLAB_PAGE
			t0 += t1
			if t0 <u size then
				goto .overflow
			end
			size = t0
			t0 = mem64[state + defs.State.host_state]
			if_arch aarch64
				mov x28, @t0 // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @t0 // advise:ignore pin-clobber
			end
			a0 = size
			invoke sys.mmap_anon
			base = r0
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			if base == 0 then
				goto .done
			end
			node = base
			t0 = size
			movi @t1, SLAB_PAGE
			t0 -= t1
			node += t0
			t0 = mem64[state + defs.State.slab_head]
			mem64[node] = t0
			mem64[node + 8] = base
			mem64[node + 16] = size
			t0 = 0
			mem64[node + 24] = t0
			mem64[state + defs.State.slab_head] = node
			r0 = base
			goto .done
		.overflow:
			t0 = 1
			mem64[state + defs.State.fatal_err] = t0
			t0 = mem64[state + defs.State.err_cnt]
			t0 += 1
			mem64[state + defs.State.err_cnt] = t0
			r0 = 0
		.done:
		end
		ret
	end

align 4
munmap_anon:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let workspace @ abi.s0, base @ abi.s1, node @ abi.s2, prev @ abi.s3, next @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			workspace = state
			base = a0
			if base == 0 then
				goto .done
			end
			prev = 0
			node = mem64[state + defs.State.slab_head]
			while node ~= 0 do
				t0 = mem64[node + 8]
				if t0 == base then
					next = mem64[node]
					if prev == 0 then
						mem64[state + defs.State.slab_head] = next
					else
						mem64[prev] = next
					end
					t1 = mem64[node + 16]
					t0 = mem64[state + defs.State.host_state]
					if_arch aarch64
						mov x28, @t0 // advise:ignore pin-clobber
					elseif_arch x86
						mov r15, @t0 // advise:ignore pin-clobber
					end
					a0 = base
					a1 = t1
					invoke sys.munmap_anon
					if_arch aarch64
						ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
					elseif_arch x86
						mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
					end
					goto .done
				end
				prev = node
				node = mem64[node]
			end
		.done:
		end
		ret
	end

align 4
read_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let workspace @ abi.s0, source @ abi.s1, length @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(saved: u64, extra: u8[80]), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			workspace = state
			t0 = mem64[state + defs.State.host_state]
			if_arch aarch64
				mov x28, @t0 // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @t0 // advise:ignore pin-clobber
			end
			if_arch aarch64
				stp x6, x7, [sp, frame.extra]
				stp x8, x11, [sp, frame.extra + 16]
				stp x12, x13, [sp, frame.extra + 32]
				stp x14, x15, [sp, frame.extra + 48]
				stp x16, x17, [sp, frame.extra + 64]
			elseif_arch x86
			end
			invoke sys.read_file
			if_arch aarch64
				ldp x6, x7, [sp, frame.extra]
				ldp x8, x11, [sp, frame.extra + 16]
				ldp x12, x13, [sp, frame.extra + 32]
				ldp x14, x15, [sp, frame.extra + 48]
				ldp x16, x17, [sp, frame.extra + 64]
			elseif_arch x86
			end
			source = r0
			length = r1
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			if source == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			a0 = length
			a0 += 1
			invoke alloc
			if r0 == 0 then
				r1 = 0
				goto .done
			end
			a0 := r0
			a1 = source
			a2 = length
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
			r0 := a0
			r0 -= length
			r1 = length
		.done:
		end
		ret
	end

align 4
file_exists:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let workspace @ abi.s0
		frame save abi.lr, abi.s0, locals(saved: u64, extra: u64), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			workspace = state
			t0 = mem64[state + defs.State.host_state]
			if_arch aarch64
				mov x28, @t0 // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @t0 // advise:ignore pin-clobber
			end
			if_abi darwin_a64
				str x16, [sp, frame.extra]
			elseif_arch aarch64
				str x8, [sp, frame.extra]
			elseif_arch x86
			end
			invoke sys.file_exists
			if_abi darwin_a64
				ldr x16, [sp, frame.extra]
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch aarch64
				ldr x8, [sp, frame.extra]
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
		end
		ret
	end

align 4
parent_depth:
	do
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let workspace @ abi.s0, path @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(saved: u64), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			workspace = state
			t0 = mem64[state + defs.State.host_state]
			if_arch aarch64
				mov x28, @t0 // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @t0 // advise:ignore pin-clobber
			end
			invoke sys.getcwd
			path = r0
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			r0 = 0
			if path == 0 then
				goto .done
			end
			repeat
				t0 = mem8[path]
				if t0 == '/' then
					t1 = mem8[path + 1]
					if t1 ~= 0 then
						r0 += 1
					end
				end
				path += 1
			until t0 == 0
		.done:
		end
		ret
	end

align 4
write_fd:
	do
		let length @ abi.arg2, r0 @ abi.ret0
		r0 = length
		ret
	end

align 4
exit:
	do
		let t0 @ abi.t0, r0 @ abi.ret0
		t0 = 1
		mem64[state + defs.State.fatal_err] = t0
		t0 = mem64[state + defs.State.err_cnt]
		t0 += 1
		mem64[state + defs.State.err_cnt] = t0
		if_arch x86
			mov rax, 0
		elseif_arch aarch64
		end
		ret
	end

// The single-module host never enables Hydro's graph mode.
align 4
record_import:
	do
		ret
	end

align 4
emit_path:
	do
		tail_invoke out_bytes
	end

align 4
hash_blake3:
	do
		let a3 @ abi.arg3
		a3 = 32
		tail_invoke blake3.hash
	end

align 4
apply:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let workspace @ abi.s0, source @ abi.s1, length @ abi.s2, host @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(result: u8[48], saved: u64), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			workspace = state
			host = mem64[state + defs.State.host_state]
			a0 = mem64[state + defs.State.out_buf]
			a1 = mem64[state + defs.State.out_len]
			addr_stack @a2, frame.result
			if_arch aarch64
				mov x28, @host // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @host // advise:ignore pin-clobber
			end
			invoke hydro_fmt.format_source
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			source = mem64[stack + frame.result]
			length = mem64[stack + frame.result + 8]
			a0 = length
			a0 += 1
			invoke alloc
			mem64[state + defs.State.out_buf] = r0
			mem64[state + defs.State.out_len] = length
			mem64[state + defs.State.out_cap] = length
			a0 := r0
			a1 = source
			a2 = length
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
		end
		ret
	end

align 4
readlink_exe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let workspace @ abi.s0, out @ abi.s1, capacity @ abi.s2, source @ abi.s3, length @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, extra: u8[80]), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			workspace = state
			out = a0
			capacity = a1
			if capacity <=u 1 then
				r0 = 0
				goto .done
			end
			t0 = mem64[state + defs.State.host_state]
			if_arch aarch64
				mov x28, @t0 // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @t0 // advise:ignore pin-clobber
			end
			if_arch aarch64
				stp x6, x7, [sp, frame.extra]
				stp x8, x11, [sp, frame.extra + 16]
				stp x12, x13, [sp, frame.extra + 32]
				stp x14, x15, [sp, frame.extra + 48]
				stp x16, x17, [sp, frame.extra + 64]
			elseif_arch x86
			end
			invoke sys.readlink_exe
			if_arch aarch64
				ldp x6, x7, [sp, frame.extra]
				ldp x8, x11, [sp, frame.extra + 16]
				ldp x12, x13, [sp, frame.extra + 32]
				ldp x14, x15, [sp, frame.extra + 48]
				ldp x16, x17, [sp, frame.extra + 64]
			elseif_arch x86
			end
			source = r0
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			if source == 0 then
				r0 = 0
				goto .done
			end
			a0 = source
			invoke strlen
			length = r0
			if length >=u capacity then
				r0 = 0
				goto .done
			end
			a0 = 0
			while a0 <u length do
				t0 = mem8[source + a0]
				mem8[out + a0] = t0
				a0 += 1
			end
			t0 = 0
			mem8[out + length] = t0
			r0 = length
		.done:
		end
		ret
	end
