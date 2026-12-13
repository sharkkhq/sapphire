// src/exe_ops.asm — EXE1 Inspection, Staleness Classification & Reproducible Update (Issue #93)
// Implements `sapphire inspect`, `sapphire status`, and `sapphire update` with strict privilege separation
// (zero signing key handling; emits unsigned EXE1 images only).
// Portable across sysv_x64, aapcs64, and darwin_a64; 100% PIC and contract-verified.

// ---- Classification Enum ----
enum BinaryStatus
	FRESH
	LEGACY
	NO_SOURCE
	STALE_TOOLCHAIN
	STALE_PATCH
	STALE_MINOR
	STALE_MAJOR
	INVALID
end
assert BinaryStatus.COUNT == 8

STATUS_FRESH           = BinaryStatus.FRESH
STATUS_LEGACY          = BinaryStatus.LEGACY
STATUS_NO_SOURCE       = BinaryStatus.NO_SOURCE
STATUS_STALE_TOOLCHAIN = BinaryStatus.STALE_TOOLCHAIN
STATUS_STALE_PATCH     = BinaryStatus.STALE_PATCH
STATUS_STALE_MINOR     = BinaryStatus.STALE_MINOR
STATUS_STALE_MAJOR     = BinaryStatus.STALE_MAJOR
STATUS_INVALID         = BinaryStatus.INVALID

// ---- Internal Data Structures ----
struct OpsEnv
	exe_path:       u64
	hydro_path:     u64
	std_dir:        u64
	source_root:    u64
	has_sapphire_b3:  u64
	has_hydro_b3:   u64
	has_std_merkle: u64
	_pad0:          u64
	sapphire_b3:      u8[32]
	hydro_b3:       u8[32]
	std_merkle:     u8[32]
end
assert OpsEnv.SIZE == 160

struct ExeTargetItem
	fs_path:  u64
	rel_path: u64
end
assert ExeTargetItem.SIZE == 16

struct ExeTargetList
	items: u64
	count: u64
	cap:   u64
end
assert ExeTargetList.SIZE == 24

struct ExeStatusRes
	status:          u64
	reason:          u64
	buf:             u64
	len:             u64
	has_build_id:    u64
	non_std_missing: u64
	mod_path:        u64
	old_ver:         u64
	new_ver:         u64
	build_id:        u8[32]
	info:            exefmt.ExeInfo
	seq:             u64
end
assert ExeStatusRes.SIZE == 256

struct RootInputPlan
	root_asm:  u64
	hydro_src: u64
	hydro_asm: u64
end
assert RootInputPlan.SIZE == 24

// ============================================================================
// Contracts
// ============================================================================

contract _bytes32_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _bytes32_is_zero
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _ends_with_exe
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 48
	stack_net 0
end

contract _find_substr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract _out_toml_str
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _out_toml_cstr
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _out_semver_u64
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _out_commit16
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _target_from_dep0
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _input_kind_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _seg_kind_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _status_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _str_cat2
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _fmt_ver_delta
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _fmt_define_arg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _path_basename
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _hash_file_b3
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _init_ops_env
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _collect_exe_dir
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _sort_exe_targets
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _collect_exe_targets
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _resolve_input_fs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _classify_exe
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _unpack_capsule
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _stage_disk_sources
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _find_root_inputs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _make_stage_dir
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _rm_tree
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _rebuild_exe
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_inspect
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_status
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_update
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Low-Level Utility Helpers
// ============================================================================

align 4
// _bytes32_eq(arg0=a, arg1=b) -> ret0=1 if identical, 0 otherwise
_bytes32_eq:
	do
		let a @ abi.arg0, b @ abi.arg1, idx @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		idx = 0
		while idx <u 32 do
			t0 = mem64[a + idx]
			t1 = mem64[b + idx]
			if t0 ~= t1 then
				r0 = 0
				ret
			end
			idx += 8
		end
		r0 = 1
		ret
	end

align 4
// _bytes32_is_zero(arg0=a) -> ret0=1 if all 32 bytes are zero, else 0
_bytes32_is_zero:
	do
		let a @ abi.arg0, idx @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
		idx = 0
		while idx <u 32 do
			t0 = mem64[a + idx]
			if t0 ~= 0 then
				r0 = 0
				ret
			end
			idx += 8
		end
		r0 = 1
		ret
	end

align 4
// _ends_with_exe(arg0=cstr) -> ret0=1 if ends with ".exe" and len >= 5, else 0
_ends_with_exe:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let s_str @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_str = a0
			invoke sys.strlen
			if r0 <u 5 then
				r0 = 0
				goto .ewg_ret
			end
			t0 := r0
			a0 = s_str
			a0 += t0
			a0 -= 4
			t0 = mem8[a0]
			if t0 ~= '.' then
				r0 = 0
				goto .ewg_ret
			end
			t0 = mem8[a0 + 1]
			if t0 ~= 'e' then
				r0 = 0
				goto .ewg_ret
			end
			t0 = mem8[a0 + 2]
			if t0 ~= 'x' then
				r0 = 0
				goto .ewg_ret
			end
			t0 = mem8[a0 + 3]
			if t0 ~= 'e' then
				r0 = 0
				goto .ewg_ret
			end
			r0 = 1
			.ewg_ret:
		end
		ret
	end

align 4
// _find_substr(arg0=hay, arg1=hay_len, arg2=needle, arg3=needle_len) -> ret0=1/0
_find_substr:
	do
		let hay @ abi.arg0, hlen @ abi.arg1, ndl @ abi.arg2, nlen @ abi.arg3
		let lim @ abi.arg4, i @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_j @ abi.s0
		if nlen == 0 then
			r0 = 1
			ret
		end
		if hlen <u nlen then
			r0 = 0
			ret
		end
		frame save abi.s0, align 16
			lim = hlen
			lim -= nlen
			i = 0
			while i <=u lim do
				s_j = 0
				while s_j <u nlen do
					t0 = i
					t0 += s_j
					t0 = mem8[hay + t0]
					t1 = mem8[ndl + s_j]
					if t0 ~= t1 then
						break
					end
					s_j += 1
				end
				if s_j == nlen then
					r0 = 1
					goto .fs_done
				end
				i += 1
			end
			r0 = 0
			.fs_done:
		end
		ret
	end

align 4
// _out_toml_str(arg0=ptr, arg1=len) — emits TOML-escaped body (without surrounding quotes)
_out_toml_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let s_p @ abi.s0, s_n @ abi.s1, s_i @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_p = a0
			s_n = a1
			s_i = 0
			while s_i <u s_n do
				t0 = mem8[s_p + s_i]
				if t0 == '"' then
					a0 = '\\'
					invoke sys.out_push_byte
					a0 = '"'
					invoke sys.out_push_byte
				elseif t0 == '\\' then
					a0 = '\\'
					invoke sys.out_push_byte
					a0 = '\\'
					invoke sys.out_push_byte
				elseif t0 == 10 then
					a0 = '\\'
					invoke sys.out_push_byte
					a0 = 'n'
					invoke sys.out_push_byte
				elseif t0 == 13 then
					a0 = '\\'
					invoke sys.out_push_byte
					a0 = 'r'
					invoke sys.out_push_byte
				elseif t0 == 9 then
					a0 = '\\'
					invoke sys.out_push_byte
					a0 = 't'
					invoke sys.out_push_byte
				else
					a0 = t0
					invoke sys.out_push_byte
				end
				s_i += 1
			end
		end
		ret
	end

align 4
// _out_toml_cstr(arg0=cstr) — emits TOML-escaped C-string body
_out_toml_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_p @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_p = a0
			if s_p ~= 0 then
				invoke sys.strlen
				a1 := r0
				a0 = s_p
				invoke _out_toml_str
			end
		end
		ret
	end

align 4
// _out_semver_u64(arg0=packed_wire_semver) — prints "major.minor.patch" to ST_OUT_BUF
_out_semver_u64:
	do
		let a0 @ abi.arg0
		let s_v @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_v = a0
			a0 = s_v
			a0 &= 0xffff
			invoke sys.out_dec
			a0 = '.'
			invoke sys.out_push_byte
			a0 = s_v
			a0 >>= 16
			a0 &= 0xffff
			invoke sys.out_dec
			a0 = '.'
			invoke sys.out_push_byte
			a0 = s_v
			a0 >>= 32
			a0 &= 0xffff
			invoke sys.out_dec
		end
		ret
	end

align 4
// _out_commit16(arg0=ptr16) — prints NUL-trimmed up to 16 ASCII bytes from commit field
_out_commit16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let s_p @ abi.s0, s_n @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_p = a0
			s_n = 0
			while s_n <u 16 do
				t0 = mem8[s_p + s_n]
				if t0 == 0 then
					break
				end
				s_n += 1
			end
			a0 = s_p
			a1 = s_n
			invoke _out_toml_str
		end
		ret
	end

align 4
// _target_from_dep0(arg0=arch, arg1=abi_id) -> ret0=canonical_target_cstr
_target_from_dep0:
	do
		let arch @ abi.arg0, abi_id @ abi.arg1, r0 @ abi.ret0
		match abi_id
			when sapphire.ABI_SYSV_X64 then
				addr.near @r0, s_tgt_sysv_x64
			when sapphire.ABI_WIN64_X64 then
				addr.near @r0, s_tgt_win64_x64
			when sapphire.ABI_AAPCS64 then
				addr.near @r0, s_tgt_aapcs64
			when sapphire.ABI_WIN64_A64 then
				addr.near @r0, s_tgt_win64_a64
			when sapphire.ABI_DARWIN_A64 then
				addr.near @r0, s_tgt_darwin_a64
			when sapphire.ABI_DARWIN_X64 then
				addr.near @r0, s_tgt_darwin_x64
			else
				if arch == exe.EXE_ARCH_ARM64 then
					addr.near @r0, s_tgt_aarch64
				else
					addr.near @r0, s_tgt_x86
				end
		end
		ret
	end

align 4
// _input_kind_name(arg0=kind) -> ret0=cstr
_input_kind_name:
	do
		let k @ abi.arg0, r0 @ abi.ret0
		match k
			when exe.DEP0_KIND_STD then
				addr.near @r0, s_ik_std
			when exe.DEP0_KIND_PKG then
				addr.near @r0, s_ik_pkg
			when exe.DEP0_KIND_LOCAL then
				addr.near @r0, s_ik_local
			when exe.DEP0_KIND_HYDRO then
				addr.near @r0, s_ik_hydro
			when exe.DEP0_KIND_INCBIN then
				addr.near @r0, s_ik_incbin
			when exe.DEP0_KIND_EXE_LIB then
				addr.near @r0, s_ik_exelib
			else
				addr.near @r0, s_unknown
		end
		ret
	end

align 4
// _seg_kind_name(arg0=kind) -> ret0=cstr
_seg_kind_name:
	do
		let k @ abi.arg0, r0 @ abi.ret0
		match k
			when exe.SEG_RX then
				addr.near @r0, s_sk_rx
			when exe.SEG_RO then
				addr.near @r0, s_sk_ro
			when exe.SEG_RO_REL then
				addr.near @r0, s_sk_rorel
			when exe.SEG_RW then
				addr.near @r0, s_sk_rw
			else
				addr.near @r0, s_unknown
		end
		ret
	end

align 4
// _status_name(arg0=status) -> ret0=cstr
_status_name:
	do
		let st @ abi.arg0, r0 @ abi.ret0
		match st
			when STATUS_FRESH then
				addr.near @r0, s_st_fresh
			when STATUS_LEGACY then
				addr.near @r0, s_st_legacy
			when STATUS_NO_SOURCE then
				addr.near @r0, s_st_nosrc
			when STATUS_STALE_TOOLCHAIN then
				addr.near @r0, s_st_tc
			when STATUS_STALE_PATCH then
				addr.near @r0, s_st_patch
			when STATUS_STALE_MINOR then
				addr.near @r0, s_st_minor
			when STATUS_STALE_MAJOR then
				addr.near @r0, s_st_major
			else
				addr.near @r0, s_st_invalid
		end
		ret
	end

align 4
// _str_cat2(arg0=a, arg1=b) -> ret0=arena_cstr("a" + "b")
_str_cat2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let s_a @ abi.s0, s_b @ abi.s1, s_la @ abi.s2, s_lb @ abi.s3, s_dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_a = a0
			s_b = a1
			invoke sys.strlen
			s_la = r0
			a0 = s_b
			invoke sys.strlen
			s_lb = r0
			a0 = s_la
			a0 += s_lb
			a0 += 1
			invoke sys.alloc
			s_dst = r0
			a0 = 0
			while a0 <u s_la do
				t0 = mem8[s_a + a0]
				mem8[s_dst + a0] = t0
				a0 += 1
			end
			a1 = 0
			while a1 <u s_lb do
				t0 = mem8[s_b + a1]
				mem8[s_dst + a0] = t0
				a0 += 1
				a1 += 1
			end
			t0 = 0
			mem8[s_dst + a0] = t0
			r0 = s_dst
		end
		ret
	end

align 4
// _fmt_ver_delta(arg0=mod_path, arg1=old_ver_u64, arg2=new_ver_u64) -> ret0=arena_cstr
// Formats "<mod_path> <M.m.p> -> <M.m.p>" (or "<mod_path> changed" if versions equal/zero).
_fmt_ver_delta:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_mp @ abi.s0, s_ov @ abi.s1, s_nv @ abi.s2, s_buf @ abi.s3, s_pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_mp = a0
			s_ov = a1
			s_nv = a2
			a0 = 512
			invoke sys.alloc
			s_buf = r0
			s_pos = 0

			a0 = s_buf
			a1 = s_pos
			a2 = 500
			a3 = s_mp
			invoke sys.buf_append_cstr
			s_pos = r0

			if s_ov ~= s_nv then
				if s_nv ~= 0 then
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					addr.near @a3, s_space
					invoke sys.buf_append_cstr
					s_pos = r0

					a0 = s_buf
					a1 = s_pos
					a2 = 500
					a3 = s_ov
					a3 &= 0xffff
					invoke sys.buf_append_u64
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					addr.near @a3, s_dot
					invoke sys.buf_append_cstr
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					a3 = s_ov
					a3 >>= 16
					a3 &= 0xffff
					invoke sys.buf_append_u64
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					addr.near @a3, s_dot
					invoke sys.buf_append_cstr
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					a3 = s_ov
					a3 >>= 32
					a3 &= 0xffff
					invoke sys.buf_append_u64
					s_pos = r0

					a0 = s_buf
					a1 = s_pos
					a2 = 500
					addr.near @a3, s_arrow
					invoke sys.buf_append_cstr
					s_pos = r0

					a0 = s_buf
					a1 = s_pos
					a2 = 500
					a3 = s_nv
					a3 &= 0xffff
					invoke sys.buf_append_u64
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					addr.near @a3, s_dot
					invoke sys.buf_append_cstr
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					a3 = s_nv
					a3 >>= 16
					a3 &= 0xffff
					invoke sys.buf_append_u64
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					addr.near @a3, s_dot
					invoke sys.buf_append_cstr
					s_pos = r0
					a0 = s_buf
					a1 = s_pos
					a2 = 500
					a3 = s_nv
					a3 >>= 32
					a3 &= 0xffff
					invoke sys.buf_append_u64
					s_pos = r0
					goto .fvd_done
				end
			end

			a0 = s_buf
			a1 = s_pos
			a2 = 500
			addr.near @a3, s_changed_sfx
			invoke sys.buf_append_cstr

			.fvd_done:
			r0 = s_buf
		end
		ret
	end

align 4
// _fmt_define_arg(arg0=name_ptr, arg1=name_len, arg2=has_val, arg3=val_i64) -> ret0=arena_cstr
// Formats "NAME" or "NAME=<signed_dec>" without disturbing ST_OUT_BUF.
_fmt_define_arg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_nl @ abi.s1, s_hv @ abi.s2, s_val @ abi.s3, s_dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_olen: u64), align 16
			s_np = a0
			s_nl = a1
			s_hv = a2
			s_val = a3
			if s_hv == 0 then
				a0 = s_np
				a1 = s_nl
				invoke sys.strndup
				goto .fda_done
			end
			// Temporarily format signed i64 using ST_OUT_BUF tail and snapshot into arena
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.sv_olen] = t0
			a0 = s_np
			a1 = s_nl
			invoke sys.out_bytes
			a0 = '='
			invoke sys.out_push_byte
			a0 = s_val
			invoke sys.out_dec
			t0 = mem64[stack + frame.sv_olen]
			a0 = mem64[state + sapphire.ST_OUT_BUF]
			a0 += t0
			a1 = mem64[state + sapphire.ST_OUT_LEN]
			a1 -= t0
			invoke sys.strndup
			s_dst = r0
			t0 = mem64[stack + frame.sv_olen]
			mem64[state + sapphire.ST_OUT_LEN] = t0
			r0 = s_dst
			.fda_done:
		end
		ret
	end

align 4
// _path_basename(arg0=path_cstr) -> ret0=ptr inside path_cstr after last '/'
_path_basename:
	do
		let p @ abi.arg0, cur @ abi.arg1, c @ abi.t0, r0 @ abi.ret0
		r0 := p
		cur := p
		c = mem8[cur]
		while c ~= 0 do
			if c == '/' then
				r0 = cur
				r0 += 1
			end
			cur += 1
			c = mem8[cur]
		end
		ret
	end

align 4
// _hash_file_b3(arg0=path_cstr, arg1=out32) -> ret0=1 (ok) / 0 (read fail)
_hash_file_b3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_out @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_out = a1
			invoke sys.read_file
			if r0 == 0 then
				r0 = 0
				goto .hfb_ret
			end
			a0 := r0
			a1 := r1
			a2 = s_out
			a3 = 32
			invoke blake3.hash
			r0 = 1
			.hfb_ret:
		end
		ret
	end

// ============================================================================
// Environment & Recursive Target Discovery
// ============================================================================

align 4
// _init_ops_env(arg0=OpsEnv*, arg1=source_root_or_0)
_init_ops_env:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_env @ abi.s0, s_sr @ abi.s1, s_cand @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_env = a0
			s_sr = a1
			t0 = 0
			t1 = 0
			while t0 <u OpsEnv.SIZE do
				mem64[s_env + t0] = t1
				t0 += 8
			end
			mem64[s_env + OpsEnv.source_root] = s_sr

			// Discover sapphire.toml packages (best-effort) & std/
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			invoke toml.discover_and_load
			t0 = 0
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			invoke toml.discover_std
			t0 = mem64[state + sapphire.ST_STD_DIR]
			mem64[s_env + OpsEnv.std_dir] = t0

			// Read stdlib_merkle from <std_dir>/manifest.toml if available
			a0 = s_env
			a0 += OpsEnv.std_merkle
			invoke exe_emit._dep0_read_stdlib_merkle
			a0 = s_env
			a0 += OpsEnv.std_merkle
			invoke _bytes32_is_zero
			if r0 == 0 then
				t0 = 1
				mem64[s_env + OpsEnv.has_std_merkle] = t0
			end

			// Hash active sapphire executable
			invoke sys.readlink_exe
			mem64[s_env + OpsEnv.exe_path] = r0
			if r0 ~= 0 then
				a0 := r0
				a1 = s_env
				a1 += OpsEnv.sapphire_b3
				invoke _hash_file_b3
				mem64[s_env + OpsEnv.has_sapphire_b3] = r0
			end

			// Locate active hydro compiler: <exe_dir>/hydro -> ./hydro -> <proj_root>/hydro -> <dirname(std_dir)>/hydro
			s_cand = 0
			a0 = mem64[s_env + OpsEnv.exe_path]
			if a0 ~= 0 then
				invoke sys.path_dirname
				a0 := r0
				addr.near @a1, s_hydro_bin
				invoke sys.path_join
				s_cand = r0
				a0 := r0
				invoke sys.file_exists
				if r0 == 0 then
					s_cand = 0
				end
			end
			if s_cand == 0 then
				addr.near @a0, s_dot_hydro
				invoke sys.file_exists
				if r0 ~= 0 then
					addr.near @s_cand, s_dot_hydro
				end
			end
			if s_cand == 0 then
				a0 = mem64[state + sapphire.ST_PROJ_ROOT]
				if a0 ~= 0 then
					addr.near @a1, s_hydro_bin
					invoke sys.path_join
					s_cand = r0
					a0 := r0
					invoke sys.file_exists
					if r0 == 0 then
						s_cand = 0
					end
				end
			end
			if s_cand == 0 then
				a0 = mem64[s_env + OpsEnv.std_dir]
				if a0 ~= 0 then
					invoke sys.path_dirname
					a0 := r0
					addr.near @a1, s_hydro_bin
					invoke sys.path_join
					s_cand = r0
					a0 := r0
					invoke sys.file_exists
					if r0 == 0 then
						s_cand = 0
					end
				end
			end
			mem64[s_env + OpsEnv.hydro_path] = s_cand
			if s_cand ~= 0 then
				a0 = s_cand
				a1 = s_env
				a1 += OpsEnv.hydro_b3
				invoke _hash_file_b3
				mem64[s_env + OpsEnv.has_hydro_b3] = r0
			end
		end
		ret
	end

align 4
// _collect_exe_dir(arg0=fs_dir, arg1=rel_prefix_or_0, arg2=ExeTargetList*) -> ret0=1/0
_collect_exe_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_fs @ abi.s0, s_rel @ abi.s1, s_list @ abi.s2, s_ents @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, c_fs: u64, c_rel: u64), align 16
			s_fs = a0
			s_rel = a1
			s_list = a2
			a0 = s_fs
			invoke sys.list_dir
			if r0 == 0 then
				r0 = 0
				goto .cgd_ret
			end
			s_ents = r0
			mem64[stack + frame.cnt] = r1
			s_idx = 0

			.cgd_lp:
			t0 = mem64[stack + frame.cnt]
			if s_idx >=u t0 then
				r0 = 1
				goto .cgd_ret
			end
			t1 = s_idx
			t1 <<= 4
			a1 = mem64[s_ents + t1]
			a0 = s_fs
			invoke sys.path_join
			mem64[stack + frame.c_fs] = r0

			t1 = s_idx
			t1 <<= 4
			a1 = mem64[s_ents + t1]
			if s_rel == 0 then
				mem64[stack + frame.c_rel] = a1
			else
				a0 = s_rel
				invoke sys.path_join
				mem64[stack + frame.c_rel] = r0
			end

			t1 = s_idx
			t1 <<= 4
			t1 += 8
			t0 = mem64[s_ents + t1]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.c_fs]
				a1 = mem64[stack + frame.c_rel]
				a2 = s_list
				invoke _collect_exe_dir
				if r0 == 0 then
					goto .cgd_ret
				end
			else
				t1 = s_idx
				t1 <<= 4
				a0 = mem64[s_ents + t1]
				invoke _ends_with_exe
				if r0 ~= 0 then
					t0 = mem64[s_list + ExeTargetList.count]
					t1 = mem64[s_list + ExeTargetList.cap]
					if t0 >=u t1 then
						if t1 == 0 then
							t1 = 32
						else
							t1 <<= 1
						end
						mem64[s_list + ExeTargetList.cap] = t1
						a0 = t1
						a0 <<= 4
						invoke sys.alloc
						a1 = mem64[s_list + ExeTargetList.items]
						a2 = mem64[s_list + ExeTargetList.count]
						a2 <<= 4
						t0 = 0
						while t0 <u a2 do
							t1 = mem64[a1 + t0]
							mem64[r0 + t0] = t1
							t0 += 8
						end
						mem64[s_list + ExeTargetList.items] = r0
					end
					t0 = mem64[s_list + ExeTargetList.count]
					a0 = t0
					a0 <<= 4
					a1 = mem64[s_list + ExeTargetList.items]
					a0 += a1
					t1 = mem64[stack + frame.c_fs]
					mem64[a0 + ExeTargetItem.fs_path] = t1
					t1 = mem64[stack + frame.c_rel]
					mem64[a0 + ExeTargetItem.rel_path] = t1
					t0 += 1
					mem64[s_list + ExeTargetList.count] = t0
				end
			end
			s_idx += 1
			goto .cgd_lp
			.cgd_ret:
		end
		ret
	end

align 4
// _sort_exe_targets(arg0=items, arg1=count) — ascending ASCII sort by fs_path
_sort_exe_targets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_arr @ abi.s0, s_cnt @ abi.s1, s_i @ abi.s2, s_j @ abi.s3, s_pa @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_arr = a0
			s_cnt = a1
			s_i = 1
			while s_i <u s_cnt do
				s_j = s_i
				while s_j >u 0 do
					t0 = s_j
					t0 -= 1
					t0 <<= 4
					s_pa = s_arr
					s_pa += t0
					a0 = mem64[s_pa + ExeTargetItem.fs_path]
					a1 = mem64[s_pa + ExeTargetItem.SIZE + ExeTargetItem.fs_path]
					invoke sys.strcmp
					if r0 <=s 0 then
						break
					end
					t0 = mem64[s_pa + 0]
					t1 = mem64[s_pa + 16]
					mem64[s_pa + 0] = t1
					mem64[s_pa + 16] = t0
					t0 = mem64[s_pa + 8]
					t1 = mem64[s_pa + 24]
					mem64[s_pa + 8] = t1
					mem64[s_pa + 24] = t0
					s_j -= 1
				end
				s_i += 1
			end
		end
		ret
	end

align 4
// _collect_exe_targets(arg0=in_path, arg1=ExeTargetList*) -> ret0=1/0
_collect_exe_targets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_in @ abi.s0, s_list @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_in = a0
			s_list = a1
			t0 = 0
			mem64[s_list + ExeTargetList.items] = t0
			mem64[s_list + ExeTargetList.count] = t0
			mem64[s_list + ExeTargetList.cap] = t0

			a0 = s_in
			invoke sys.is_dir
			if r0 ~= 0 then
				a0 = s_in
				a1 = 0
				a2 = s_list
				invoke _collect_exe_dir
				if r0 == 0 then
					goto .cgt_ret
				end
				a0 = mem64[s_list + ExeTargetList.items]
				a1 = mem64[s_list + ExeTargetList.count]
				invoke _sort_exe_targets
				r0 = 1
				goto .cgt_ret
			end

			// Single file target
			a0 = s_in
			invoke sys.file_exists
			if r0 == 0 then
				r0 = 0
				goto .cgt_ret
			end
			a0 = ExeTargetItem.SIZE
			invoke sys.alloc
			mem64[s_list + ExeTargetList.items] = r0
			mem64[r0 + ExeTargetItem.fs_path] = s_in
			a0 = s_in
			invoke _path_basename
			a1 = mem64[s_list + ExeTargetList.items]
			mem64[a1 + ExeTargetItem.rel_path] = r0
			t0 = 1
			mem64[s_list + ExeTargetList.count] = t0
			mem64[s_list + ExeTargetList.cap] = t0
			r0 = 1
			.cgt_ret:
		end
		ret
	end

// ============================================================================
// Input Resolution & Causal Graph Freshness Classifier
// ============================================================================

align 4
// _resolve_input_fs(arg0=OpsEnv*, arg1=exe_dir, arg2=logical_path_cstr, arg3=kind) -> ret0=fs_path_or_0
_resolve_input_fs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_env @ abi.s0, s_gdir @ abi.s1, s_lp @ abi.s2, s_kind @ abi.s3, s_cand @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkg_rel: u64), align 16
			s_env = a0
			s_gdir = a1
			s_lp = a2
			s_kind = a3

			if s_kind == exe.DEP0_KIND_STD then
				a0 = mem64[s_env + OpsEnv.std_dir]
				if a0 == 0 then
					r0 = 0
					goto .rif_ret
				end
				// Strip leading "std/" if present
				a1 = s_lp
				t0 = mem8[a1]
				if t0 == 's' then
					t0 = mem8[a1 + 1]
					if t0 == 't' then
						t0 = mem8[a1 + 2]
						if t0 == 'd' then
							t0 = mem8[a1 + 3]
							if t0 == '/' then
								a1 += 4
							end
						end
					end
				end
				invoke sys.path_join
				s_cand = r0
				a0 := r0
				invoke sys.file_exists
				if r0 ~= 0 then
					r0 = s_cand
				else
					r0 = 0
				end
				goto .rif_ret
			end

			if s_kind == exe.DEP0_KIND_PKG then
				// Logical path is "pkg:<name>/<rel>"
				t0 = mem8[s_lp]
				if t0 == 'p' then
					t0 = mem8[s_lp + 1]
					if t0 == 'k' then
						t0 = mem8[s_lp + 2]
						if t0 == 'g' then
							t0 = mem8[s_lp + 3]
							if t0 == ':' then
								a0 = s_lp
								a0 += 4
								a1 = 0
								while a1 <u 256 do
									t0 = mem8[a0 + a1]
									if t0 == 0 then
										break
									end
									if t0 == '/' then
										break
									end
									a1 += 1
								end
								if t0 == '/' then
									s_cand = a0
									s_cand += a1
									s_cand += 1
									mem64[stack + frame.pkg_rel] = s_cand
									// Try source_root/<rel> and source_root/<name>/<rel> first
									a2 = mem64[s_env + OpsEnv.source_root]
									if a2 ~= 0 then
										a0 = a2
										a1 = s_cand
										invoke sys.path_join
										s_cand = r0
										a0 := r0
										invoke sys.file_exists
										if r0 ~= 0 then
											r0 = s_cand
											goto .rif_ret
										end
										a0 = mem64[s_env + OpsEnv.source_root]
										a1 = s_lp
										a1 += 4
										invoke sys.path_join
										s_cand = r0
										a0 := r0
										invoke sys.file_exists
										if r0 ~= 0 then
											r0 = s_cand
											goto .rif_ret
										end
									end
									// Try sapphire.toml package map
									a0 = s_lp
									a0 += 4
									a1 = 0
									while a1 <u 256 do
										t0 = mem8[a0 + a1]
										if t0 == '/' then
											break
										end
										a1 += 1
									end
									invoke toml.find_pkg
									if r0 ~= 0 then
										a0 := r0
										a1 = mem64[stack + frame.pkg_rel]
										invoke sys.path_join
										s_cand = r0
										a0 := r0
										invoke sys.file_exists
										if r0 ~= 0 then
											r0 = s_cand
											goto .rif_ret
										end
									end
								end
							end
						end
					end
				end
				r0 = 0
				goto .rif_ret
			end

			// DEP0_KIND_LOCAL / HYDRO / INCBIN / EXE_LIB
			a0 = mem64[s_env + OpsEnv.source_root]
			if a0 ~= 0 then
				a1 = s_lp
				invoke sys.path_join
				s_cand = r0
				a0 := r0
				invoke sys.file_exists
				if r0 ~= 0 then
					r0 = s_cand
				else
					r0 = 0
				end
				goto .rif_ret
			end

			// No --source-root: probe CWD first, then exe_dir
			a0 = s_lp
			invoke sys.file_exists
			if r0 ~= 0 then
				r0 = s_lp
				goto .rif_ret
			end
			if s_gdir ~= 0 then
				a0 = s_gdir
				a1 = s_lp
				invoke sys.path_join
				s_cand = r0
				a0 := r0
				invoke sys.file_exists
				if r0 ~= 0 then
					r0 = s_cand
					goto .rif_ret
				end
			end
			r0 = 0
			.rif_ret:
		end
		ret
	end

align 4
// _classify_exe(arg0=OpsEnv*, arg1=fs_path, arg2=ExeStatusRes*)
_classify_exe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_env @ abi.s0, s_path @ abi.s1, s_res @ abi.s2, s_dep0 @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gdir: u64, str_base: u64, in_base: u64, in_cnt: u64, cur_in: u64, cur_lp: u64, cur_kind: u64, cur_fs: u64, fbuf: u64, flen: u64, cur_b3: u8[32], ver3: u64[3], has_maj: u64, has_min: u64, has_pat: u64, has_tc: u64, std_merk_diff: u64, std_miss: u64, maj_p: u64, maj_ov: u64, maj_nv: u64, min_p: u64, min_ov: u64, min_nv: u64, pat_p: u64, pat_ov: u64, pat_nv: u64, tc_why: u64), align 16
			s_env = a0
			s_path = a1
			s_res = a2

			// Zero ExeStatusRes
			t0 = 0
			t1 = 0
			while t0 <u ExeStatusRes.SIZE do
				mem64[s_res + t0] = t1
				t0 += 8
			end
			mem64[stack + frame.has_maj] = t1
			mem64[stack + frame.has_min] = t1
			mem64[stack + frame.has_pat] = t1
			mem64[stack + frame.has_tc] = t1
			mem64[stack + frame.std_merk_diff] = t1
			mem64[stack + frame.std_miss] = t1
			mem64[stack + frame.maj_p] = t1
			mem64[stack + frame.min_p] = t1
			mem64[stack + frame.pat_p] = t1
			mem64[stack + frame.tc_why] = t1

			// 1. Read and validate EXE1 binary
			a0 = s_path
			invoke sys.read_file
			if r0 == 0 then
				t0 = STATUS_INVALID
				mem64[s_res + ExeStatusRes.status] = t0
				addr.near @t0, s_why_read
				mem64[s_res + ExeStatusRes.reason] = t0
				goto .cg_ret
			end
			mem64[s_res + ExeStatusRes.buf] = r0
			mem64[s_res + ExeStatusRes.len] = r1

			a0 := r0
			a1 := r1
			a2 = 0
			a3 = s_res
			a3 += ExeStatusRes.info
			invoke exefmt.validate
			if r0 ~= exe.EXE_OK then
				t0 = STATUS_INVALID
				mem64[s_res + ExeStatusRes.status] = t0
				addr.near @t0, s_why_bad_exe
				mem64[s_res + ExeStatusRes.reason] = t0
				goto .cg_ret
			end

			// Extract DBG0.build_id if present
			t0:32 = mem32[s_res + ExeStatusRes.info + exefmt.ExeInfo.dbg0_off]
			t1:32 = mem32[s_res + ExeStatusRes.info + exefmt.ExeInfo.dbg0_size]
			if t0:32 ~= 0 then
				if t1:32 >=u 32 then
					a0 = mem64[s_res + ExeStatusRes.buf]
					a0 += t0
					a1 = s_res
					a1 += ExeStatusRes.build_id
					t0 = 0
					while t0 <u 32 do
						t1 = mem64[a0 + t0]
						mem64[a1 + t0] = t1
						t0 += 8
					end
					t0 = 1
					mem64[s_res + ExeStatusRes.has_build_id] = t0
				end
			end

			// 2. Check DEP0 presence -> LEGACY if absent
			t0:32 = mem32[s_res + ExeStatusRes.info + exefmt.ExeInfo.dep0_off]
			if t0:32 == 0 then
				t0 = STATUS_LEGACY
				mem64[s_res + ExeStatusRes.status] = t0
				addr.near @t0, s_why_legacy
				mem64[s_res + ExeStatusRes.reason] = t0
				goto .cg_ret
			end

			// 3. Validate DEP0 structurally
			a0 = mem64[s_res + ExeStatusRes.buf]
			a1 = mem64[s_res + ExeStatusRes.len]
			a2:32 = mem32[s_res + ExeStatusRes.info + exefmt.ExeInfo.dep0_off]
			a3:32 = mem32[s_res + ExeStatusRes.info + exefmt.ExeInfo.dep0_size]
			invoke exefmt.validate_dep0
			if r0 ~= exe.EXE_OK then
				t0 = STATUS_INVALID
				mem64[s_res + ExeStatusRes.status] = t0
				addr.near @t0, s_why_bad_dep0
				mem64[s_res + ExeStatusRes.reason] = t0
				goto .cg_ret
			end

			s_dep0 = mem64[s_res + ExeStatusRes.buf]
			t0:32 = mem32[s_res + ExeStatusRes.info + exefmt.ExeInfo.dep0_off]
			s_dep0 += t0

			a0 = s_path
			invoke sys.path_dirname
			mem64[stack + frame.gdir] = r0

			// 4. Check active sapphire toolchain BLAKE3
			t0 = mem64[s_env + OpsEnv.has_sapphire_b3]
			if t0 ~= 0 then
				a0 = s_dep0
				a0 += exe.Dep0Header.sapphire_blake3
				invoke _bytes32_is_zero
				if r0 == 0 then
					a0 = s_dep0
					a0 += exe.Dep0Header.sapphire_blake3
					a1 = s_env
					a1 += OpsEnv.sapphire_b3
					invoke _bytes32_eq
					if r0 == 0 then
						t0 = 1
						mem64[stack + frame.has_tc] = t0
						addr.near @t0, s_why_ky_b3
						mem64[stack + frame.tc_why] = t0
					end
				end
			end

			// 5. Check active hydro toolchain BLAKE3 (when DEP0_F_HAS_HYDRO is set)
			t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
			t0 &= exe.DEP0_F_HAS_HYDRO
			if t0 ~= 0 then
				t0 = mem64[s_env + OpsEnv.has_hydro_b3]
				if t0 ~= 0 then
					a0 = s_dep0
					a0 += exe.Dep0Header.hydro_blake3
					invoke _bytes32_is_zero
					if r0 == 0 then
						a0 = s_dep0
						a0 += exe.Dep0Header.hydro_blake3
						a1 = s_env
						a1 += OpsEnv.hydro_b3
						invoke _bytes32_eq
						if r0 == 0 then
							t0 = 1
							mem64[stack + frame.has_tc] = t0
							t1 = mem64[stack + frame.tc_why]
							if t1 == 0 then
								addr.near @t0, s_why_hy_b3
								mem64[stack + frame.tc_why] = t0
							end
						end
					end
				end
			end

			// 6. Check active std/manifest.toml stdlib_merkle
			t0 = mem64[s_env + OpsEnv.has_std_merkle]
			if t0 ~= 0 then
				a0 = s_dep0
				a0 += exe.Dep0Header.stdlib_merkle
				invoke _bytes32_is_zero
				if r0 == 0 then
					a0 = s_dep0
					a0 += exe.Dep0Header.stdlib_merkle
					a1 = s_env
					a1 += OpsEnv.std_merkle
					invoke _bytes32_eq
					if r0 == 0 then
						t0 = 1
						mem64[stack + frame.std_merk_diff] = t0
					end
				end
			end

			// 7. Walk every transitive Dep0Input[]
			t0:32 = mem32[s_dep0 + exe.Dep0Header.strings_off]
			t0 += s_dep0
			mem64[stack + frame.str_base] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.inputs_off]
			t0 += s_dep0
			mem64[stack + frame.in_base] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.input_count]
			mem64[stack + frame.in_cnt] = t0

			s_i = 0
			.cg_in_lp:
			t0 = mem64[stack + frame.in_cnt]
			if s_i >=u t0 then
				goto .cg_resolve
			end
			t0 = s_i
			t0 <<= 5
			t1 = s_i
			t1 <<= 4
			t0 += t1
			a0 = mem64[stack + frame.in_base]
			a0 += t0
			mem64[stack + frame.cur_in] = a0

			t0 = mem8[a0 + exe.Dep0Input.kind]
			mem64[stack + frame.cur_kind] = t0

			a1:32 = mem32[a0 + exe.Dep0Input.path_off]
			t1 = mem64[stack + frame.str_base]
			a1 += t1
			a2 = mem16[a0 + exe.Dep0Input.path_len]
			a0 = a1
			a1 = a2
			invoke sys.strndup
			mem64[stack + frame.cur_lp] = r0

			a2 := r0
			a0 = s_env
			a1 = mem64[stack + frame.gdir]
			a3 = mem64[stack + frame.cur_kind]
			invoke _resolve_input_fs
			mem64[stack + frame.cur_fs] = r0

			if r0 == 0 then
				t0 = mem64[stack + frame.cur_kind]
				if t0 == exe.DEP0_KIND_STD then
					t1 = 1
					mem64[stack + frame.std_miss] = t1
					mem64[stack + frame.has_pat] = t1
					t1 = mem64[stack + frame.pat_p]
					if t1 == 0 then
						t1 = mem64[stack + frame.cur_lp]
						mem64[stack + frame.pat_p] = t1
					end
				elseif t0 ~= exe.DEP0_KIND_EXE_LIB then
					t1 = 1
					mem64[s_res + ExeStatusRes.non_std_missing] = t1
				end
				goto .cg_in_nx
			end

			// File found on disk: read, hash BLAKE3, and inspect module_version if assembly
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				t0 = mem64[stack + frame.cur_kind]
				if t0 == exe.DEP0_KIND_STD then
					t1 = 1
					mem64[stack + frame.std_miss] = t1
					mem64[stack + frame.has_pat] = t1
				elseif t0 ~= exe.DEP0_KIND_EXE_LIB then
					t1 = 1
					mem64[s_res + ExeStatusRes.non_std_missing] = t1
				end
				goto .cg_in_nx
			end
			mem64[stack + frame.fbuf] = r0
			mem64[stack + frame.flen] = r1

			a0 := r0
			a1 := r1
			addr_stack @a2, frame.cur_b3
			a3 = 32
			invoke blake3.hash

			// Check module_version SemVer delta for asm modules (STD, PKG, LOCAL)
			t0 = mem64[stack + frame.cur_kind]
			if t0 <=u exe.DEP0_KIND_LOCAL then
				a0 = mem64[stack + frame.fbuf]
				a1 = mem64[stack + frame.flen]
				addr_stack @a2, frame.ver3
				invoke sapphire.extract_asm_module_version
				if r0 == 1 then
					a0 = mem64[stack + frame.cur_in]
					a1 = mem64[a0 + exe.Dep0Input.ver]   // old packed SemVer
					// Pack new_ver: maj | (min << 16) | (pat << 32)
					t0 = mem64[stack + frame.ver3 + 16]
					t0 <<= 32
					t1 = mem64[stack + frame.ver3 + 8]
					t1 <<= 16
					t0 |= t1
					t1 = mem64[stack + frame.ver3]
					t0 |= t1                              // new packed SemVer
					if a1 ~= 0 then
						if a1 ~= t0 then
							// Compare (omaj, omin, opat) vs (nmaj, nmin, npat)
							a2 = a1
							a2 &= 0xffff                  // omaj
							a3 = t0
							a3 &= 0xffff                  // nmaj
							if a3 ~= a2 then
								// Major version changed -> STALE_MAJOR
								t1 = 1
								mem64[stack + frame.has_maj] = t1
								t1 = mem64[stack + frame.maj_p]
								if t1 == 0 then
									t1 = mem64[stack + frame.cur_lp]
									mem64[stack + frame.maj_p] = t1
									mem64[stack + frame.maj_ov] = a1
									mem64[stack + frame.maj_nv] = t0
								end
							else
								a2 = a1
								a2 >>= 16
								a2 &= 0xffff              // omin
								a3 = t0
								a3 >>= 16
								a3 &= 0xffff              // nmin
								if a3 >u a2 then
									// If omaj == 0, minor bump is breaking (STALE_MAJOR); else STALE_MINOR
									t1 = a1
									t1 &= 0xffff
									if t1 == 0 then
										t1 = 1
										mem64[stack + frame.has_maj] = t1
										t1 = mem64[stack + frame.maj_p]
										if t1 == 0 then
											t1 = mem64[stack + frame.cur_lp]
											mem64[stack + frame.maj_p] = t1
											mem64[stack + frame.maj_ov] = a1
											mem64[stack + frame.maj_nv] = t0
										end
									else
										t1 = 1
										mem64[stack + frame.has_min] = t1
										t1 = mem64[stack + frame.min_p]
										if t1 == 0 then
											t1 = mem64[stack + frame.cur_lp]
											mem64[stack + frame.min_p] = t1
											mem64[stack + frame.min_ov] = a1
											mem64[stack + frame.min_nv] = t0
										end
									end
								else
									// Patch change (or minor downgrade) -> STALE_PATCH
									t1 = 1
									mem64[stack + frame.has_pat] = t1
									t1 = mem64[stack + frame.pat_p]
									if t1 == 0 then
										t1 = mem64[stack + frame.cur_lp]
										mem64[stack + frame.pat_p] = t1
										mem64[stack + frame.pat_ov] = a1
										mem64[stack + frame.pat_nv] = t0
									end
								end
							end
						end
					end
				end
			end

			// Compare content BLAKE3-256
			a0 = mem64[stack + frame.cur_in]
			a0 += exe.Dep0Input.blake3
			addr_stack @a1, frame.cur_b3
			invoke _bytes32_eq
			if r0 == 0 then
				t0 = 1
				mem64[stack + frame.has_pat] = t0
				t1 = mem64[stack + frame.pat_p]
				if t1 == 0 then
					t1 = mem64[stack + frame.cur_lp]
					mem64[stack + frame.pat_p] = t1
					a0 = mem64[stack + frame.cur_in]
					t1 = mem64[a0 + exe.Dep0Input.ver]
					mem64[stack + frame.pat_ov] = t1
					mem64[stack + frame.pat_nv] = t1
				end
			end

			.cg_in_nx:
			s_i += 1
			goto .cg_in_lp

			// 8. Priority resolution:
			//    FRESH (if nothing changed)
			//    else STALE_MAJOR > NO_SOURCE > STALE_MINOR > STALE_PATCH > STALE_TOOLCHAIN
			.cg_resolve:
			t0 = mem64[stack + frame.has_maj]
			t1 = mem64[stack + frame.has_min]
			t0 |= t1
			t1 = mem64[stack + frame.has_pat]
			t0 |= t1
			t1 = mem64[stack + frame.has_tc]
			t0 |= t1
			t1 = mem64[stack + frame.std_merk_diff]
			t0 |= t1
			t1 = mem64[stack + frame.std_miss]
			t0 |= t1
			if t0 == 0 then
				t0 = STATUS_FRESH
				mem64[s_res + ExeStatusRes.status] = t0
				addr.near @t0, s_why_fresh
				mem64[s_res + ExeStatusRes.reason] = t0
				goto .cg_ret
			end

			t0 = mem64[stack + frame.has_maj]
			if t0 ~= 0 then
				t0 = STATUS_STALE_MAJOR
				mem64[s_res + ExeStatusRes.status] = t0
				a0 = mem64[stack + frame.maj_p]
				a1 = mem64[stack + frame.maj_ov]
				a2 = mem64[stack + frame.maj_nv]
				mem64[s_res + ExeStatusRes.mod_path] = a0
				mem64[s_res + ExeStatusRes.old_ver] = a1
				mem64[s_res + ExeStatusRes.new_ver] = a2
				invoke _fmt_ver_delta
				mem64[s_res + ExeStatusRes.reason] = r0
				goto .cg_ret
			end

			// Stale, check whether non-std source is missing and no RBY1 source capsule is embedded
			t0 = mem64[s_res + ExeStatusRes.non_std_missing]
			if t0 ~= 0 then
				t1:32 = mem32[s_dep0 + exe.Dep0Header.flags]
				t1 &= exe.DEP0_F_HAS_SRC_CAPSULE
				if t1 == 0 then
					t0 = STATUS_NO_SOURCE
					mem64[s_res + ExeStatusRes.status] = t0
					addr.near @t0, s_why_nosrc
					mem64[s_res + ExeStatusRes.reason] = t0
					goto .cg_ret
				end
			end

			t0 = mem64[stack + frame.has_min]
			if t0 ~= 0 then
				t0 = STATUS_STALE_MINOR
				mem64[s_res + ExeStatusRes.status] = t0
				a0 = mem64[stack + frame.min_p]
				a1 = mem64[stack + frame.min_ov]
				a2 = mem64[stack + frame.min_nv]
				mem64[s_res + ExeStatusRes.mod_path] = a0
				mem64[s_res + ExeStatusRes.old_ver] = a1
				mem64[s_res + ExeStatusRes.new_ver] = a2
				invoke _fmt_ver_delta
				mem64[s_res + ExeStatusRes.reason] = r0
				goto .cg_ret
			end

			t0 = mem64[stack + frame.has_pat]
			if t0 ~= 0 then
				t0 = STATUS_STALE_PATCH
				mem64[s_res + ExeStatusRes.status] = t0
				a0 = mem64[stack + frame.pat_p]
				if a0 ~= 0 then
					a1 = mem64[stack + frame.pat_ov]
					a2 = mem64[stack + frame.pat_nv]
					mem64[s_res + ExeStatusRes.mod_path] = a0
					mem64[s_res + ExeStatusRes.old_ver] = a1
					mem64[s_res + ExeStatusRes.new_ver] = a2
					invoke _fmt_ver_delta
					mem64[s_res + ExeStatusRes.reason] = r0
				else
					addr.near @t0, s_why_std_miss
					mem64[s_res + ExeStatusRes.reason] = t0
				end
				goto .cg_ret
			end

			t0 = mem64[stack + frame.std_merk_diff]
			if t0 ~= 0 then
				t0 = STATUS_STALE_PATCH
				mem64[s_res + ExeStatusRes.status] = t0
				addr.near @t0, s_why_std_merk
				mem64[s_res + ExeStatusRes.reason] = t0
				goto .cg_ret
			end

			t0 = STATUS_STALE_TOOLCHAIN
			mem64[s_res + ExeStatusRes.status] = t0
			t1 = mem64[stack + frame.tc_why]
			if t1 == 0 then
				addr.near @t1, s_why_ky_b3
			end
			mem64[s_res + ExeStatusRes.reason] = t1

			.cg_ret:
		end
		ret
	end

// ============================================================================
// Capsule Unpacking, Source Staging & Reproducible Rebuild (`sapphire update`)
// ============================================================================

align 4
// _unpack_capsule(arg0=dep0_base, arg1=stage_dir) -> ret0=1 (ok) / 0 (err)
_unpack_capsule:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_dep0 @ abi.s0, s_dir @ abi.s1, s_cur @ abi.s2, s_end @ abi.s3, s_rem @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(raw_buf: u64, raw_sz: u64, plen: u64, clen: u64, rel_cstr: u64, out_p: u64), align 16
			s_dep0 = a0
			s_dir = a1

			t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
			t0 &= exe.DEP0_F_HAS_SRC_CAPSULE
			if t0 == 0 then
				r0 = 0
				goto .uc_ret
			end
			t0:32 = mem32[s_dep0 + exe.Dep0Header.src_capsule_off]
			a0 = s_dep0
			a0 += t0
			t0:32 = mem32[a0 + exe.Dep0CapsuleHeader.magic]
			movi @t1:32, exe.DEP0_CAPSULE_MAGIC
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .uc_ret
			end
			s_rem:32 = mem32[a0 + exe.Dep0CapsuleHeader.file_count]
			t0:32 = mem32[a0 + exe.Dep0CapsuleHeader.raw_bytes]
			mem64[stack + frame.raw_sz] = t0
			t1:32 = mem32[a0 + exe.Dep0CapsuleHeader.comp_bytes]
			s_cur = a0
			s_cur += exe.Dep0CapsuleHeader.SIZE

			// Sanity-check untrusted raw_bytes against LZ4's theoretical max compression ratio (~255:1)
			if t0 == 0 then
				r0 = 0
				goto .uc_ret
			end
			if t1 == 0 then
				r0 = 0
				goto .uc_ret
			end
			a1 = t1
			a1 <<= 8
			movi @a2, 65536
			a1 += a2
			if t0 >u a1 then
				r0 = 0
				goto .uc_ret
			end

			// Allocate output buffer for decompressed raw stream
			a0 = t0
			invoke sys.alloc
			mem64[stack + frame.raw_buf] = r0

			a0 = s_cur
			a1 = t1
			a2 = mem64[stack + frame.raw_buf]
			a3 = mem64[stack + frame.raw_sz]
			invoke lz4.decompress
			if r1 == 0 then
				r0 = 0
				goto .uc_ret
			end
			t0 = mem64[stack + frame.raw_sz]
			if r0 ~= t0 then
				r0 = 0
				goto .uc_ret
			end

			s_cur = mem64[stack + frame.raw_buf]
			s_end = s_cur
			s_end += t0

			while s_rem >u 0 do
				t0 = s_end
				t0 -= s_cur
				if t0 <u 6 then
					r0 = 0
					goto .uc_ret
				end
				t0 = mem16[s_cur]
				t1:32 = mem32[s_cur + 2]
				mem64[stack + frame.plen] = t0
				mem64[stack + frame.clen] = t1
				s_cur += 6

				a0 = s_end
				a0 -= s_cur
				a1 = t0
				a1 += t1
				if a1 <u t0 then
					r0 = 0
					goto .uc_ret
				end
				if a1 >u a0 then
					r0 = 0
					goto .uc_ret
				end
				if t0 == 0 then
					r0 = 0
					goto .uc_ret
				end

				a0 = s_cur
				a1 = t0
				invoke sys.strndup
				mem64[stack + frame.rel_cstr] = r0
				t0 = mem64[stack + frame.plen]
				s_cur += t0

				// Security check: reject leading '/' or '..' components
				t0 = mem8[r0]
				if t0 == '/' then
					r0 = 0
					goto .uc_ret
				end
				a0 := r0
				invoke toml.has_dotdot
				if r0 ~= 0 then
					r0 = 0
					goto .uc_ret
				end

				a0 = s_dir
				a1 = mem64[stack + frame.rel_cstr]
				invoke sys.path_join
				mem64[stack + frame.out_p] = r0

				a0 := r0
				invoke sys.path_dirname
				a0 := r0
				invoke sys.mkdir_p
				if r0 <s 0 then
					r0 = 0
					goto .uc_ret
				end

				a0 = mem64[stack + frame.out_p]
				a1 = s_cur
				a2 = mem64[stack + frame.clen]
				invoke sys.write_file
				if r0 ~= 0 then
					r0 = 0
					goto .uc_ret
				end

				t0 = mem64[stack + frame.clen]
				s_cur += t0
				s_rem -= 1
			end
			r0 = 1
			.uc_ret:
		end
		ret
	end

align 4
// _stage_disk_sources(arg0=dep0_base, arg1=OpsEnv*, arg2=exe_dir, arg3=stage_dir) -> ret0=1/0
// Copies all non-std inputs from disk into stage_dir preserving canonical relative paths.
_stage_disk_sources:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_dep0 @ abi.s0, s_env @ abi.s1, s_gdir @ abi.s2, s_sdir @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_base: u64, in_cnt: u64, str_base: u64, rel_p: u64, dst_p: u64, fbuf: u64, flen: u64), align 16
			s_dep0 = a0
			s_env = a1
			s_gdir = a2
			s_sdir = a3

			t0:32 = mem32[s_dep0 + exe.Dep0Header.inputs_off]
			t0 += s_dep0
			mem64[stack + frame.in_base] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.input_count]
			mem64[stack + frame.in_cnt] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.strings_off]
			t0 += s_dep0
			mem64[stack + frame.str_base] = t0

			s_i = 0
			.sds_lp:
			t0 = mem64[stack + frame.in_cnt]
			if s_i >=u t0 then
				r0 = 1
				goto .sds_ret
			end
			t0 = s_i
			t0 <<= 5
			t1 = s_i
			t1 <<= 4
			t0 += t1
			a0 = mem64[stack + frame.in_base]
			a0 += t0
			a3 = mem8[a0 + exe.Dep0Input.kind]
			if a3 == exe.DEP0_KIND_STD then
				goto .sds_nx
			end
			if a3 == exe.DEP0_KIND_EXE_LIB then
				goto .sds_nx
			end

			a1:32 = mem32[a0 + exe.Dep0Input.path_off]
			t1 = mem64[stack + frame.str_base]
			a1 += t1
			a2 = mem16[a0 + exe.Dep0Input.path_len]
			a0 = a1
			a1 = a2
			invoke sys.strndup
			mem64[stack + frame.rel_p] = r0

			// Reject unsafe paths (empty, leading '/', or '..' components)
			t0 = mem8[r0]
			if t0 == 0 then
				r0 = 0
				goto .sds_ret
			end
			if t0 == '/' then
				r0 = 0
				goto .sds_ret
			end
			a0 := r0
			invoke toml.has_dotdot
			if r0 ~= 0 then
				r0 = 0
				goto .sds_ret
			end

			a0 = s_env
			a1 = s_gdir
			a2 = mem64[stack + frame.rel_p]
			// Reload kind
			t0 = s_i
			t0 <<= 5
			t1 = s_i
			t1 <<= 4
			t0 += t1
			a3 = mem64[stack + frame.in_base]
			a3 += t0
			a3 = mem8[a3 + exe.Dep0Input.kind]
			invoke _resolve_input_fs
			if r0 == 0 then
				r0 = 0
				goto .sds_ret
			end
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				r0 = 0
				goto .sds_ret
			end
			mem64[stack + frame.fbuf] = r0
			mem64[stack + frame.flen] = r1

			a0 = s_sdir
			a1 = mem64[stack + frame.rel_p]
			invoke sys.path_join
			mem64[stack + frame.dst_p] = r0
			a0 := r0
			invoke sys.path_dirname
			a0 := r0
			invoke sys.mkdir_p
			if r0 <s 0 then
				r0 = 0
				goto .sds_ret
			end
			a0 = mem64[stack + frame.dst_p]
			a1 = mem64[stack + frame.fbuf]
			a2 = mem64[stack + frame.flen]
			invoke sys.write_file
			if r0 ~= 0 then
				r0 = 0
				goto .sds_ret
			end

			.sds_nx:
			s_i += 1
			goto .sds_lp
			.sds_ret:
		end
		ret
	end

align 4
// _find_root_inputs(arg0=dep0_base, arg1=work_dir, arg2=is_lib, arg3=RootInputPlan*) -> ret0=1/0
_find_root_inputs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_dep0 @ abi.s0, s_wdir @ abi.s1, s_plan @ abi.s2, s_i @ abi.s3, s_rel @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_lib: u64, in_base: u64, in_cnt: u64, str_base: u64, cur_kind: u64, fbuf: u64, flen: u64, first_local: u64, top_local: u64, start_local: u64, first_hydro: u64, top_hydro: u64), align 16
			s_dep0 = a0
			s_wdir = a1
			mem64[stack + frame.is_lib] = a2
			s_plan = a3

			t0 = 0
			mem64[s_plan + RootInputPlan.root_asm] = t0
			mem64[s_plan + RootInputPlan.hydro_src] = t0
			mem64[s_plan + RootInputPlan.hydro_asm] = t0
			mem64[stack + frame.first_local] = t0
			mem64[stack + frame.top_local] = t0
			mem64[stack + frame.start_local] = t0
			mem64[stack + frame.first_hydro] = t0
			mem64[stack + frame.top_hydro] = t0

			t0:32 = mem32[s_dep0 + exe.Dep0Header.inputs_off]
			t0 += s_dep0
			mem64[stack + frame.in_base] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.input_count]
			mem64[stack + frame.in_cnt] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.strings_off]
			t0 += s_dep0
			mem64[stack + frame.str_base] = t0

			s_i = 0
			.fri_lp:
			t0 = mem64[stack + frame.in_cnt]
			if s_i >=u t0 then
				goto .fri_pick
			end
			t0 = s_i
			t0 <<= 5
			t1 = s_i
			t1 <<= 4
			t0 += t1
			a0 = mem64[stack + frame.in_base]
			a0 += t0
			t0 = mem8[a0 + exe.Dep0Input.kind]
			mem64[stack + frame.cur_kind] = t0

			if t0 ~= exe.DEP0_KIND_LOCAL then
				if t0 ~= exe.DEP0_KIND_HYDRO then
					goto .fri_nx
				end
			end

			a1:32 = mem32[a0 + exe.Dep0Input.path_off]
			t1 = mem64[stack + frame.str_base]
			a1 += t1
			a2 = mem16[a0 + exe.Dep0Input.path_len]
			a0 = a1
			a1 = a2
			invoke sys.strndup
			s_rel = r0

			t0 = mem64[stack + frame.cur_kind]
			if t0 == exe.DEP0_KIND_HYDRO then
				t1 = mem64[stack + frame.first_hydro]
				if t1 == 0 then
					mem64[stack + frame.first_hydro] = s_rel
				end
				a0 = s_rel
				a1 = '/'
				invoke sys.str_has_char
				if r0 == 0 then
					t1 = mem64[stack + frame.top_hydro]
					if t1 == 0 then
						mem64[stack + frame.top_hydro] = s_rel
					end
				end
				goto .fri_nx
			end

			// DEP0_KIND_LOCAL: inspect file content for @hydro-provenance and _start / export
			t1 = mem64[stack + frame.first_local]
			if t1 == 0 then
				mem64[stack + frame.first_local] = s_rel
			end
			a0 = s_rel
			a1 = '/'
			invoke sys.str_has_char
			if r0 == 0 then
				t1 = mem64[stack + frame.top_local]
				if t1 == 0 then
					mem64[stack + frame.top_local] = s_rel
				end
			end

			a0 = s_wdir
			a1 = s_rel
			invoke sys.path_join
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				goto .fri_nx
			end
			mem64[stack + frame.fbuf] = r0
			mem64[stack + frame.flen] = r1

			// Check if hydro-generated assembly
			a0 := r0
			a1 := r1
			addr.near @a2, s_hydro_prov_mark
			a3 = 23
			invoke _find_substr
			if r0 ~= 0 then
				t1 = mem64[s_plan + RootInputPlan.hydro_asm]
				if t1 == 0 then
					mem64[s_plan + RootInputPlan.hydro_asm] = s_rel
				end
				goto .fri_nx
			end

			// Non-hydro local .asm: check for "export _start" or "_start:" (or "export " for lib)
			t0 = mem64[stack + frame.is_lib]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.fbuf]
				a1 = mem64[stack + frame.flen]
				addr.near @a2, s_export_sp
				a3 = 7
				invoke _find_substr
				if r0 ~= 0 then
					t1 = mem64[stack + frame.start_local]
					if t1 == 0 then
						mem64[stack + frame.start_local] = s_rel
					end
				end
			else
				a0 = mem64[stack + frame.fbuf]
				a1 = mem64[stack + frame.flen]
				addr.near @a2, s_export_start
				a3 = 13
				invoke _find_substr
				if r0 == 0 then
					a0 = mem64[stack + frame.fbuf]
					a1 = mem64[stack + frame.flen]
					addr.near @a2, s_start_colon
					a3 = 7
					invoke _find_substr
				end
				if r0 ~= 0 then
					t1 = mem64[stack + frame.start_local]
					if t1 == 0 then
						mem64[stack + frame.start_local] = s_rel
					end
				end
			end

			.fri_nx:
			s_i += 1
			goto .fri_lp

			.fri_pick:
			t0 = mem64[stack + frame.top_hydro]
			if t0 == 0 then
				t0 = mem64[stack + frame.first_hydro]
			end
			mem64[s_plan + RootInputPlan.hydro_src] = t0

			t0 = mem64[stack + frame.start_local]
			if t0 == 0 then
				t0 = mem64[stack + frame.top_local]
			end
			if t0 == 0 then
				t0 = mem64[stack + frame.first_local]
			end
			if t0 == 0 then
				t0 = mem64[s_plan + RootInputPlan.hydro_asm]
			end
			mem64[s_plan + RootInputPlan.root_asm] = t0

			// If hydro_src exists but hydro_asm wasn't tagged, default hydro_asm to root_asm (or "hydro_out.asm")
			t1 = mem64[s_plan + RootInputPlan.hydro_src]
			if t1 ~= 0 then
				t1 = mem64[s_plan + RootInputPlan.hydro_asm]
				if t1 == 0 then
					if t0 ~= 0 then
						mem64[s_plan + RootInputPlan.hydro_asm] = t0
					else
						addr.near @t1, s_hydro_out_asm
						mem64[s_plan + RootInputPlan.hydro_asm] = t1
						mem64[s_plan + RootInputPlan.root_asm] = t1
					end
				end
			end

			t0 = mem64[s_plan + RootInputPlan.root_asm]
			if t0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

align 4
// _make_stage_dir(arg0=seq) -> ret0=arena_dir_cstr_or_0
_make_stage_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_seq @ abi.s0, s_pid @ abi.s1, s_buf @ abi.s2, s_pos @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_seq = a0
			invoke sys.getpid
			s_pid = r0
			a0 = 128
			invoke sys.alloc
			s_buf = r0
			s_pos = 0

			a0 = s_buf
			a1 = s_pos
			a2 = 120
			addr.near @a3, s_tmp_pfx
			invoke sys.buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 120
			a3 = s_pid
			a3 &= 0xffff
			invoke sys.buf_append_u64
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 120
			addr.near @a3, s_under
			invoke sys.buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 120
			a3 = s_seq
			a3 &= 0xffff
			invoke sys.buf_append_u64

			a0 = s_buf
			invoke sys.mkdir_p
			if r0 <s 0 then
				r0 = 0
			else
				r0 = s_buf
			end
		end
		ret
	end

align 4
// _rm_tree(arg0=dir_cstr) — recursively removes temporary staging directory and its contents
_rm_tree:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_dir @ abi.s0, s_ents @ abi.s1, s_cnt @ abi.s2, s_i @ abi.s3, s_child @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_dir = a0
			if s_dir == 0 then
				goto .rt_done
			end
			invoke sys.list_dir
			if r0 ~= 0 then
				s_ents = r0
				s_cnt = r1
				s_i = 0
				while s_i <u s_cnt do
					t0 = s_i
					t0 <<= 4
					a0 = s_dir
					a1 = mem64[s_ents + t0]
					invoke sys.path_join
					s_child = r0
					t0 = s_i
					t0 <<= 4
					t0 += 8
					t1 = mem64[s_ents + t0]
					if t1 ~= 0 then
						a0 = s_child
						invoke _rm_tree
					else
						a0 = s_child
						invoke sys.unlink_file
					end
					s_i += 1
				end
			end
			a0 = s_dir
			invoke sys.rmdir_one
			.rt_done:
		end
		ret
	end

align 4
// _rebuild_exe(arg0=OpsEnv*, arg1=ExeStatusRes*, arg2=fs_path, arg3=rel_path, arg4=cfg_flags, arg5=out_dir) -> ret0=0 (ok) / 1 (err)
_rebuild_exe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_env @ abi.s0, s_res @ abi.s1, s_dep0 @ abi.s2, s_wdir @ abi.s3, s_argv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fs_path: u64, rel_path: u64, cfg_flags: u64, out_dir: u64, gdir: u64, stage_dir: u64, plan: RootInputPlan, tgt_str: u64, emit_str: u64, root_fs: u64, tmp_out: u64, new_buf: u64, new_len: u64, new_info: exefmt.ExeInfo, def_cnt: u64, def_base: u64, str_base: u64, di: u64, argc: u64, dest_p: u64, sib_tmp: u64), align 16
			s_env = a0
			s_res = a1
			mem64[stack + frame.fs_path] = a2
			mem64[stack + frame.rel_path] = a3
			mem64[stack + frame.cfg_flags] = a4
			mem64[stack + frame.out_dir] = a5
			t0 = 0
			mem64[stack + frame.stage_dir] = t0

			s_dep0 = mem64[s_res + ExeStatusRes.buf]
			t0:32 = mem32[s_res + ExeStatusRes.info + exefmt.ExeInfo.dep0_off]
			s_dep0 += t0

			a0 = mem64[s_env + OpsEnv.exe_path]
			if a0 == 0 then
				a0 = 2
				addr.near @a1, msg_u_no_exe
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end

			a0 = mem64[stack + frame.fs_path]
			invoke sys.path_dirname
			mem64[stack + frame.gdir] = r0

			// Create unique temp workspace dir for rebuilt output & optional capsule/hydro staging
			a0 = mem64[s_res + ExeStatusRes.seq]
			invoke _make_stage_dir
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_u_stage
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end
			mem64[stack + frame.stage_dir] = r0

			// Decide source root dir: unpack capsule if non-std missing, else stage if Hydro, else direct source root
			t0 = mem64[s_res + ExeStatusRes.non_std_missing]
			t1:32 = mem32[s_dep0 + exe.Dep0Header.flags]
			t1 &= exe.DEP0_F_HAS_HYDRO
			if t0 ~= 0 then
				a0 = mem64[stack + frame.stage_dir]
				addr.near @a1, s_src_sub
				invoke sys.path_join
				s_wdir = r0
				a0 := r0
				invoke sys.mkdir_p
				if r0 <s 0 then
					a0 = 2
					addr.near @a1, msg_u_capsule
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
				a0 = s_dep0
				a1 = s_wdir
				invoke _unpack_capsule
				if r0 == 0 then
					a0 = 2
					addr.near @a1, msg_u_capsule
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
			elseif t1 ~= 0 then
				// Hydro rebuild: stage disk sources into temp dir so we never mutate --source-root
				a0 = mem64[stack + frame.stage_dir]
				addr.near @a1, s_src_sub
				invoke sys.path_join
				s_wdir = r0
				a0 := r0
				invoke sys.mkdir_p
				if r0 <s 0 then
					a0 = 2
					addr.near @a1, msg_u_stage
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
				a0 = s_dep0
				a1 = s_env
				a2 = mem64[stack + frame.gdir]
				a3 = s_wdir
				invoke _stage_disk_sources
				if r0 == 0 then
					a0 = 2
					addr.near @a1, msg_u_stage
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
			else
				// Non-hydro with all sources on disk
				s_wdir = mem64[s_env + OpsEnv.source_root]
				if s_wdir == 0 then
					// Prefer CWD if first local exists there, else exe_dir
					addr.near @s_wdir, s_dot
					t0:32 = mem32[s_dep0 + exe.Dep0Header.input_count]
					if t0 >u 0 then
						t1:32 = mem32[s_dep0 + exe.Dep0Header.inputs_off]
						a2 = s_dep0
						a2 += t1
						a3 = 0
						while a3 <u t0 do
							a0 = a3
							a0 <<= 5
							a1 = a3
							a1 <<= 4
							a0 += a1
							a0 += a2
							a1 = mem8[a0 + exe.Dep0Input.kind]
							if a1 == exe.DEP0_KIND_LOCAL then
								a1:32 = mem32[a0 + exe.Dep0Input.path_off]
								t1:32 = mem32[s_dep0 + exe.Dep0Header.strings_off]
								a1 += t1
								a1 += s_dep0
								a2 = mem16[a0 + exe.Dep0Input.path_len]
								a0 = a1
								a1 = a2
								invoke sys.strndup
								a0 := r0
								invoke sys.file_exists
								if r0 == 0 then
									s_wdir = mem64[stack + frame.gdir]
								end
								break
							end
							a3 += 1
						end
					end
				end
			end

			// Identify root .asm (and .hydro + hydro_out.asm if DEP0_F_HAS_HYDRO)
			t0 = mem8[s_res + ExeStatusRes.info + exefmt.ExeInfo.kind]
			a2 = 0
			if t0 == exe.EXE_KIND_LIB then
				a2 = 1
			end
			a0 = s_dep0
			a1 = s_wdir
			addr_stack @a3, frame.plan
			invoke _find_root_inputs
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_u_noroot
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end

			// Target & emit strings from DEP0 + ExeInfo
			a0 = mem8[s_dep0 + exe.Dep0Header.arch]
			a1 = mem8[s_dep0 + exe.Dep0Header.abi_id]
			invoke _target_from_dep0
			mem64[stack + frame.tgt_str] = r0

			t0 = mem8[s_res + ExeStatusRes.info + exefmt.ExeInfo.kind]
			if t0 == exe.EXE_KIND_LIB then
				addr.near @t1, s_emit_exe_lib
			else
				addr.near @t1, s_emit_exe
			end
			mem64[stack + frame.emit_str] = t1

			// Step A: If DEP0_F_HAS_HYDRO, run `hydro compile <root.hydro> -o <hydro.asm> [-S <std_dir>]`
			t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
			t0 &= exe.DEP0_F_HAS_HYDRO
			if t0 ~= 0 then
				a0 = mem64[s_env + OpsEnv.hydro_path]
				if a0 == 0 then
					a0 = 2
					addr.near @a1, msg_u_no_hydro
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
				a0 = 16 * 8
				invoke sys.alloc
				s_argv = r0
				t1 = 0

				a0 = mem64[s_env + OpsEnv.hydro_path]
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				addr.near @a0, s_arg_compile
				mem64[s_argv + t1 * 8] = a0
				t1 += 1

				mem64[stack + frame.argc] = t1
				a0 = s_wdir
				a1 = mem64[stack + frame.plan + RootInputPlan.hydro_src]
				invoke sys.path_join
				t1 = mem64[stack + frame.argc]
				mem64[s_argv + t1 * 8] = r0
				t1 += 1

				addr.near @a0, s_arg_o
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				mem64[stack + frame.argc] = t1
				a0 = s_wdir
				a1 = mem64[stack + frame.plan + RootInputPlan.hydro_asm]
				invoke sys.path_join
				t1 = mem64[stack + frame.argc]
				mem64[s_argv + t1 * 8] = r0
				t1 += 1

				a0 = mem64[s_env + OpsEnv.std_dir]
				if a0 ~= 0 then
					addr.near @a1, s_arg_S
					mem64[s_argv + t1 * 8] = a1
					t1 += 1
					mem64[s_argv + t1 * 8] = a0
					t1 += 1
				end
				a0 = mem64[s_env + OpsEnv.source_root]
				if a0 ~= 0 then
					addr.near @a1, s_arg_I
					mem64[s_argv + t1 * 8] = a1
					t1 += 1
					mem64[s_argv + t1 * 8] = a0
					t1 += 1
				end
				a0 = 0
				mem64[s_argv + t1 * 8] = a0

				a0 = mem64[s_env + OpsEnv.hydro_path]
				a1 = s_argv
				invoke sys.spawn_wait
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, msg_u_hydro_fail
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
			end

			// Compute root_fs = path_join(s_wdir, plan.root_asm)
			a0 = s_wdir
			a1 = mem64[stack + frame.plan + RootInputPlan.root_asm]
			invoke sys.path_join
			mem64[stack + frame.root_fs] = r0

			// Prepare define table metadata
			t0:32 = mem32[s_dep0 + exe.Dep0Header.define_count]
			mem64[stack + frame.def_cnt] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.defines_off]
			t0 += s_dep0
			mem64[stack + frame.def_base] = t0
			t0:32 = mem32[s_dep0 + exe.Dep0Header.strings_off]
			t0 += s_dep0
			mem64[stack + frame.str_base] = t0

			// Step B: Optional `--verify-contracts` pre-flight check
			t0 = mem64[stack + frame.cfg_flags]
			t0 &= cli.CFGF_VERIFY_CONTRACTS
			if t0 ~= 0 then
				a0 = mem64[stack + frame.def_cnt]
				a0 <<= 1
				a0 += 32
				a0 <<= 3
				invoke sys.alloc
				s_argv = r0
				t1 = 0

				a0 = mem64[s_env + OpsEnv.exe_path]
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				addr.near @a0, s_arg_check
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				addr.near @a0, s_arg_target
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				a0 = mem64[stack + frame.tgt_str]
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				addr.near @a0, s_arg_emit
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				a0 = mem64[stack + frame.emit_str]
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				addr.near @a0, s_arg_contracts
				mem64[s_argv + t1 * 8] = a0
				t1 += 1

				t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
				a0 = t0
				a0 &= exe.DEP0_F_PRUNED
				if a0 ~= 0 then
					addr.near @a0, s_arg_p
					mem64[s_argv + t1 * 8] = a0
					t1 += 1
				end
				a0 = t0
				a0 &= exe.DEP0_F_NO_SIMD
				if a0 ~= 0 then
					addr.near @a0, s_arg_nosimd
					mem64[s_argv + t1 * 8] = a0
					t1 += 1
				end
				a0 = mem64[s_env + OpsEnv.std_dir]
				if a0 ~= 0 then
					addr.near @a1, s_arg_S
					mem64[s_argv + t1 * 8] = a1
					t1 += 1
					mem64[s_argv + t1 * 8] = a0
					t1 += 1
				end
				a0 = mem64[s_env + OpsEnv.source_root]
				if a0 ~= 0 then
					addr.near @a1, s_arg_I
					mem64[s_argv + t1 * 8] = a1
					t1 += 1
					mem64[s_argv + t1 * 8] = a0
					t1 += 1
				end
				mem64[stack + frame.argc] = t1
				t0 = 0
				mem64[stack + frame.di] = t0
				while t0 >=s 0 do
					t1 = mem64[stack + frame.def_cnt]
					if t0 >=u t1 then
						break
					end
					a1 = t0
					a1 <<= 4
					a2 = mem64[stack + frame.def_base]
					a2 += a1
					a0:32 = mem32[a2 + exe.Dep0Define.name_off]
					t1 = mem64[stack + frame.str_base]
					a0 += t1
					a1 = mem16[a2 + exe.Dep0Define.name_len]
					a3 = mem64[a2 + exe.Dep0Define.val]
					a2 = mem16[a2 + exe.Dep0Define.has_val]
					invoke _fmt_define_arg
					t0 := r0
					t1 = mem64[stack + frame.argc]
					addr.near @a0, s_arg_D
					mem64[s_argv + t1 * 8] = a0
					t1 += 1
					mem64[s_argv + t1 * 8] = t0
					t1 += 1
					mem64[stack + frame.argc] = t1
					t0 = mem64[stack + frame.di]
					t0 += 1
					mem64[stack + frame.di] = t0
				end
				t1 = mem64[stack + frame.argc]
				a0 = mem64[stack + frame.root_fs]
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				a0 = 0
				mem64[s_argv + t1 * 8] = a0

				a0 = mem64[s_env + OpsEnv.exe_path]
				a1 = s_argv
				invoke sys.spawn_wait
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, msg_u_ctr_fail
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
			end

			// Step C: Invoke `sapphire build --target <tgt> --emit <exe|exe-lib> [-p] [--embed-source] [-S <std>] [-D ...] <root.asm> -o <tmp_out>`
			a0 = mem64[stack + frame.stage_dir]
			addr.near @a1, s_rebuilt_exe
			invoke sys.path_join
			mem64[stack + frame.tmp_out] = r0

			a0 = mem64[stack + frame.def_cnt]
			a0 <<= 1
			a0 += 32
			a0 <<= 3
			invoke sys.alloc
			s_argv = r0
			t1 = 0

			a0 = mem64[s_env + OpsEnv.exe_path]
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			addr.near @a0, s_arg_build
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			addr.near @a0, s_arg_target
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			a0 = mem64[stack + frame.tgt_str]
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			addr.near @a0, s_arg_emit
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			a0 = mem64[stack + frame.emit_str]
			mem64[s_argv + t1 * 8] = a0
			t1 += 1

			t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
			a0 = t0
			a0 &= exe.DEP0_F_PRUNED
			if a0 ~= 0 then
				addr.near @a0, s_arg_p
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
			end
			a0 = t0
			a0 &= exe.DEP0_F_HAS_SRC_CAPSULE
			if a0 ~= 0 then
				addr.near @a0, s_arg_embed
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
			end
			a0 = mem64[s_env + OpsEnv.std_dir]
			if a0 ~= 0 then
				addr.near @a1, s_arg_S
				mem64[s_argv + t1 * 8] = a1
				t1 += 1
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
			end
			a0 = mem64[s_env + OpsEnv.source_root]
			if a0 ~= 0 then
				addr.near @a1, s_arg_I
				mem64[s_argv + t1 * 8] = a1
				t1 += 1
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
			end

			mem64[stack + frame.argc] = t1
			t0 = 0
			mem64[stack + frame.di] = t0
			while t0 >=s 0 do
				t1 = mem64[stack + frame.def_cnt]
				if t0 >=u t1 then
					break
				end
				a1 = t0
				a1 <<= 4
				a2 = mem64[stack + frame.def_base]
				a2 += a1
				a0:32 = mem32[a2 + exe.Dep0Define.name_off]
				t1 = mem64[stack + frame.str_base]
				a0 += t1
				a1 = mem16[a2 + exe.Dep0Define.name_len]
				a3 = mem64[a2 + exe.Dep0Define.val]
				a2 = mem16[a2 + exe.Dep0Define.has_val]
				invoke _fmt_define_arg
				t0 := r0
				t1 = mem64[stack + frame.argc]
				addr.near @a0, s_arg_D
				mem64[s_argv + t1 * 8] = a0
				t1 += 1
				mem64[s_argv + t1 * 8] = t0
				t1 += 1
				mem64[stack + frame.argc] = t1
				t0 = mem64[stack + frame.di]
				t0 += 1
				mem64[stack + frame.di] = t0
			end

			t1 = mem64[stack + frame.argc]
			a0 = mem64[stack + frame.root_fs]
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			addr.near @a0, s_arg_o
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			a0 = mem64[stack + frame.tmp_out]
			mem64[s_argv + t1 * 8] = a0
			t1 += 1
			a0 = 0
			mem64[s_argv + t1 * 8] = a0

			a0 = mem64[s_env + OpsEnv.exe_path]
			a1 = s_argv
			invoke sys.spawn_wait
			if r0 ~= 0 then
				a0 = 2
				addr.near @a1, msg_u_build_fail
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end

			// Step D: Read & validate newly built EXE1 image
			a0 = mem64[stack + frame.tmp_out]
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_u_val_fail
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end
			mem64[stack + frame.new_buf] = r0
			mem64[stack + frame.new_len] = r1

			a0 := r0
			a1 := r1
			a2 = 0
			addr_stack @a3, frame.new_info
			invoke exefmt.validate
			if r0 ~= exe.EXE_OK then
				a0 = mem64[stack + frame.tmp_out]
				invoke sys.unlink_file
				a0 = 2
				addr.near @a1, msg_u_val_fail
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end

			// Step E: DBG0.build_id equivalence filter
			t0 = mem64[s_res + ExeStatusRes.has_build_id]
			if t0 ~= 0 then
				t0:32 = mem32[stack + frame.new_info + exefmt.ExeInfo.dbg0_off]
				t1:32 = mem32[stack + frame.new_info + exefmt.ExeInfo.dbg0_size]
				if t0:32 ~= 0 then
					if t1:32 >=u 32 then
						a0 = s_res
						a0 += ExeStatusRes.build_id
						a1 = mem64[stack + frame.new_buf]
						a1 += t0
						invoke _bytes32_eq
						if r0 ~= 0 then
							// Byte-identical mapped segments! Leave original untouched.
							a0 = mem64[stack + frame.tmp_out]
							invoke sys.unlink_file
							a0 = 1
							addr.near @a1, msg_u_noop_pfx
							invoke sys.write_cstr
							a0 = 1
							a1 = mem64[stack + frame.fs_path]
							invoke sys.write_cstr
							a0 = 1
							addr.near @a1, s_nl
							invoke sys.write_cstr
							r0 = 0
							goto .rg_ret
						end
					end
				end
			end

			// Step F: Stage into --out-dir OR atomic sibling swap
			a0 = mem64[stack + frame.out_dir]
			if a0 ~= 0 then
				a1 = mem64[stack + frame.rel_path]
				invoke sys.path_join
				mem64[stack + frame.dest_p] = r0
				a0 := r0
				invoke sys.path_dirname
				a0 := r0
				invoke sys.mkdir_p
				if r0 <s 0 then
					a0 = mem64[stack + frame.tmp_out]
					invoke sys.unlink_file
					a0 = 2
					addr.near @a1, msg_u_write_fail
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
				a0 = mem64[stack + frame.dest_p]
				addr.near @a1, s_ky_tmp_sfx
				invoke _str_cat2
				mem64[stack + frame.sib_tmp] = r0
				a0 := r0
				a1 = mem64[stack + frame.new_buf]
				a2 = mem64[stack + frame.new_len]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = mem64[stack + frame.sib_tmp]
					invoke sys.unlink_file
					a0 = mem64[stack + frame.tmp_out]
					invoke sys.unlink_file
					a0 = 2
					addr.near @a1, msg_u_write_fail
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
				a0 = mem64[stack + frame.sib_tmp]
				a1 = mem64[stack + frame.dest_p]
				invoke sys.rename_file
				if r0 <s 0 then
					a0 = mem64[stack + frame.sib_tmp]
					invoke sys.unlink_file
					a0 = mem64[stack + frame.tmp_out]
					invoke sys.unlink_file
					a0 = 2
					addr.near @a1, msg_u_write_fail
					invoke sys.write_cstr
					r0 = 1
					goto .rg_ret
				end
				a0 = mem64[stack + frame.tmp_out]
				invoke sys.unlink_file
				a0 = 1
				addr.near @a1, msg_u_upd_pfx
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[stack + frame.fs_path]
				invoke sys.write_cstr
				a0 = 1
				addr.near @a1, s_arrow
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[stack + frame.dest_p]
				invoke sys.write_cstr
				a0 = 1
				addr.near @a1, s_nl
				invoke sys.write_cstr
				r0 = 0
				goto .rg_ret
			end

			// Local host update: atomic sibling temp file + rename_file (never mutates in place!)
			a0 = mem64[stack + frame.fs_path]
			addr.near @a1, s_ky_tmp_sfx
			invoke _str_cat2
			mem64[stack + frame.sib_tmp] = r0
			a0 := r0
			a1 = mem64[stack + frame.new_buf]
			a2 = mem64[stack + frame.new_len]
			invoke sys.write_file
			if r0 ~= 0 then
				a0 = mem64[stack + frame.sib_tmp]
				invoke sys.unlink_file
				a0 = mem64[stack + frame.tmp_out]
				invoke sys.unlink_file
				a0 = 2
				addr.near @a1, msg_u_write_fail
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end
			a0 = mem64[stack + frame.sib_tmp]
			a1 = mem64[stack + frame.fs_path]
			invoke sys.rename_file
			if r0 <s 0 then
				a0 = mem64[stack + frame.sib_tmp]
				invoke sys.unlink_file
				a0 = mem64[stack + frame.tmp_out]
				invoke sys.unlink_file
				a0 = 2
				addr.near @a1, msg_u_write_fail
				invoke sys.write_cstr
				r0 = 1
				goto .rg_ret
			end
			a0 = mem64[stack + frame.tmp_out]
			invoke sys.unlink_file
			a0 = 1
			addr.near @a1, msg_u_upd_pfx
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.fs_path]
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, s_nl
			invoke sys.write_cstr
			r0 = 0
			.rg_ret:
			s_wdir := r0
			a0 = mem64[stack + frame.stage_dir]
			if a0 ~= 0 then
				invoke _rm_tree
			end
			r0 := s_wdir
		end
		ret
	end

// ============================================================================
// Public CLI Entrypoints: run_inspect, run_status, run_update
// ============================================================================

align 4
// run_inspect(arg0=in_path, arg1=cfg_flags) -> ret0=0 (ok) / 1 (err)
run_inspect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_len @ abi.s1, s_toml @ abi.s2, s_dep0 @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(info: exefmt.ExeInfo, scnt: u64, str_base: u64, tbl_base: u64, tbl_cnt: u64, ent: u64), align 16
			s_toml = a1
			s_toml &= cli.CFGF_TOML

			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_i_read
				invoke sys.write_cstr
				r0 = 1
				goto .ri_ret
			end
			s_buf = r0
			s_len = r1

			a0 = s_buf
			a1 = s_len
			a2 = 0
			addr_stack @a3, frame.info
			invoke exefmt.validate
			if r0 ~= exe.EXE_OK then
				a0 = 2
				addr.near @a1, msg_i_bad_exe
				invoke sys.write_cstr
				r0 = 1
				goto .ri_ret
			end

			// Validate DEP0 early if present
			s_dep0 = 0
			t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.dep0_off]
			if t0:32 ~= 0 then
				a0 = s_buf
				a1 = s_len
				a2 = t0
				a3:32 = mem32[stack + frame.info + exefmt.ExeInfo.dep0_size]
				invoke exefmt.validate_dep0
				if r0 ~= exe.EXE_OK then
					a0 = 2
					addr.near @a1, msg_i_bad_dep0
					invoke sys.write_cstr
					r0 = 1
					goto .ri_ret
				end
				s_dep0 = s_buf
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.dep0_off]
				s_dep0 += t0
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			if s_toml ~= 0 then
				// ---- Machine-Readable TOML Output ----
				addr.near @a0, s_it_arch
				invoke sys.out_cstr
				t0 = mem8[stack + frame.info + exefmt.ExeInfo.arch]
				if t0 == exe.EXE_ARCH_ARM64 then
					addr.near @a0, s_arch_a64
				else
					addr.near @a0, s_arch_x64
				end
				invoke sys.out_cstr
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				addr.near @a0, s_it_kind
				invoke sys.out_cstr
				t0 = mem8[stack + frame.info + exefmt.ExeInfo.kind]
				match t0
					when exe.EXE_KIND_KERNEL then
						addr.near @a0, s_kind_kernel
					when exe.EXE_KIND_LIB then
						addr.near @a0, s_kind_lib
					else
						addr.near @a0, s_kind_user
				end
				invoke sys.out_cstr
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				addr.near @a0, s_it_flags
				invoke sys.out_cstr
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.flags]
				if t0:32 == exe.EXE_F_FIXED then
					addr.near @a0, s_flg_fixed
				else
					addr.near @a0, s_flg_pic
				end
				invoke sys.out_cstr
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				addr.near @a0, s_it_abiver
				invoke sys.out_cstr
				a0:32 = mem32[s_buf + exe.ExeHeader.abi_version]
				a0:32 >>= 16
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0:32 = mem32[s_buf + exe.ExeHeader.abi_version]
				a0 &= 0xffff
				invoke sys.out_dec
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				addr.near @a0, s_it_imgbase
				invoke sys.out_cstr
				a0 = mem64[stack + frame.info + exefmt.ExeInfo.image_base]
				invoke sys.out_hex
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				addr.near @a0, s_it_entry
				invoke sys.out_cstr
				a0 = mem64[stack + frame.info + exefmt.ExeInfo.entry_rva]
				invoke sys.out_hex
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				addr.near @a0, s_it_span
				invoke sys.out_cstr
				a0 = mem64[stack + frame.info + exefmt.ExeInfo.image_span]
				invoke sys.out_dec
				a0 = 10
				invoke sys.out_push_byte

				addr.near @a0, s_it_fbytes
				invoke sys.out_cstr
				a0 = mem64[stack + frame.info + exefmt.ExeInfo.file_bytes]
				invoke sys.out_dec
				a0 = 10
				invoke sys.out_push_byte

				// DBG0.build_id
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_off]
				t1:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_size]
				if t0:32 ~= 0 then
					if t1:32 >=u 32 then
						addr.near @a0, s_it_bid
						invoke sys.out_cstr
						t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_off]
						a0 = s_buf
						a0 += t0
						a1 = 32
						invoke sys.out_hex_bytes
						addr.near @a0, s_q_nl
						invoke sys.out_cstr
					end
				end

				// ISA0
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.isa0_off]
				if t0:32 ~= 0 then
					addr.near @a0, s_it_isareq
					invoke sys.out_cstr
					t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.isa0_off]
					a0 = mem64[s_buf + t0]
					invoke sys.out_hex
					addr.near @a0, s_q_nl
					invoke sys.out_cstr
					addr.near @a0, s_it_isaopt
					invoke sys.out_cstr
					t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.isa0_off]
					a0 = s_buf
					a0 += t0
					a0 = mem64[a0 + 8]
					invoke sys.out_hex
					addr.near @a0, s_q_nl
					invoke sys.out_cstr
				end

				// SIG0
				addr.near @a0, s_it_signed
				invoke sys.out_cstr
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.sig0_off]
				t1:32 = mem32[stack + frame.info + exefmt.ExeInfo.sig0_size]
				if t0:32 ~= 0 then
					if t1:32 == exe.Sig0Payload.SIZE then
						addr.near @a0, s_true_nl
						invoke sys.out_cstr
						addr.near @a0, s_it_trust
						invoke sys.out_cstr
						t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.sig0_off]
						a0 = s_buf
						a0 += t0
						t1 = mem16[a0 + exe.Sig0Payload.trust_tier]
						if t1 == exe.SIG0_TRUST_VENDOR then
							addr.near @a0, s_trust_vendor
						elseif t1 == exe.SIG0_TRUST_LOCAL_REBUILD then
							addr.near @a0, s_trust_local
						else
							addr.near @a0, s_unknown
						end
						invoke sys.out_cstr
						addr.near @a0, s_q_nl
						invoke sys.out_cstr
					else
						addr.near @a0, s_false_nl
						invoke sys.out_cstr
					end
				else
					addr.near @a0, s_false_nl
					invoke sys.out_cstr
				end

				// Segments
				t0 = mem8[stack + frame.info + exefmt.ExeInfo.seg_count]
				mem64[stack + frame.scnt] = t0
				s_i = 0
				while s_i <u 16 do
					t0 = mem64[stack + frame.scnt]
					if s_i >=u t0 then
						break
					end
					a0 = s_buf
					a1 = s_i
					invoke exefmt.segment
					mem64[stack + frame.ent] = r0

					addr.near @a0, s_it_seg_hdr
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem8[a1 + exe.ExeSegment.kind]
					invoke _seg_kind_name
					a0 := r0
					invoke sys.out_cstr
					addr.near @a0, s_it_seg_va
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem64[a1 + exe.ExeSegment.vaddr_rva]
					invoke sys.out_hex
					addr.near @a0, s_it_seg_msz
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem64[a1 + exe.ExeSegment.mem_size]
					invoke sys.out_dec
					addr.near @a0, s_it_seg_fo
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem64[a1 + exe.ExeSegment.file_off]
					invoke sys.out_dec
					addr.near @a0, s_it_seg_fsz
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0:32 = mem32[a1 + exe.ExeSegment.file_size]
					invoke sys.out_dec
					a0 = 10
					invoke sys.out_push_byte
					s_i += 1
				end

				// DEP0 TOML table
				if s_dep0 ~= 0 then
					addr.near @a0, s_it_dep0_hdr
					invoke sys.out_cstr

					// target
					addr.near @a0, s_it_target
					invoke sys.out_cstr
					a0 = mem8[s_dep0 + exe.Dep0Header.arch]
					a1 = mem8[s_dep0 + exe.Dep0Header.abi_id]
					invoke _target_from_dep0
					a0 := r0
					invoke sys.out_cstr
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					// flags
					addr.near @a0, s_it_pruned
					invoke sys.out_cstr
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_PRUNED
					if t0 ~= 0 then
						addr.near @a0, s_true_nl
					else
						addr.near @a0, s_false_nl
					end
					invoke sys.out_cstr

					addr.near @a0, s_it_nosimd
					invoke sys.out_cstr
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_NO_SIMD
					if t0 ~= 0 then
						addr.near @a0, s_true_nl
					else
						addr.near @a0, s_false_nl
					end
					invoke sys.out_cstr

					addr.near @a0, s_it_pic
					invoke sys.out_cstr
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_PIC
					if t0 ~= 0 then
						addr.near @a0, s_true_nl
					else
						addr.near @a0, s_false_nl
					end
					invoke sys.out_cstr

					addr.near @a0, s_it_hashydro
					invoke sys.out_cstr
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_HAS_HYDRO
					if t0 ~= 0 then
						addr.near @a0, s_true_nl
					else
						addr.near @a0, s_false_nl
					end
					invoke sys.out_cstr

					addr.near @a0, s_it_hascap
					invoke sys.out_cstr
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_HAS_SRC_CAPSULE
					if t0 ~= 0 then
						addr.near @a0, s_true_nl
					else
						addr.near @a0, s_false_nl
					end
					invoke sys.out_cstr

					addr.near @a0, s_it_org
					invoke sys.out_cstr
					a0 = mem64[s_dep0 + exe.Dep0Header.org]
					invoke sys.out_hex
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					addr.near @a0, s_it_stk
					invoke sys.out_cstr
					a0:32 = mem32[s_dep0 + exe.Dep0Header.stack_bytes]
					invoke sys.out_dec
					a0 = 10
					invoke sys.out_push_byte

					// sapphire fingerprint
					addr.near @a0, s_it_kyver
					invoke sys.out_cstr
					a0 = mem64[s_dep0 + exe.Dep0Header.sapphire_ver]
					invoke _out_semver_u64
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					addr.near @a0, s_it_kycom
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.sapphire_commit
					invoke _out_commit16
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					addr.near @a0, s_it_kyb3
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.sapphire_blake3
					a1 = 32
					invoke sys.out_hex_bytes
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					// hydro fingerprint if DEP0_F_HAS_HYDRO
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_HAS_HYDRO
					if t0 ~= 0 then
						addr.near @a0, s_it_hyver
						invoke sys.out_cstr
						a0 = mem64[s_dep0 + exe.Dep0Header.hydro_ver]
						invoke _out_semver_u64
						addr.near @a0, s_q_nl
						invoke sys.out_cstr

						addr.near @a0, s_it_hycom
						invoke sys.out_cstr
						a0 = s_dep0
						a0 += exe.Dep0Header.hydro_commit
						invoke _out_commit16
						addr.near @a0, s_q_nl
						invoke sys.out_cstr

						addr.near @a0, s_it_hyb3
						invoke sys.out_cstr
						a0 = s_dep0
						a0 += exe.Dep0Header.hydro_blake3
						a1 = 32
						invoke sys.out_hex_bytes
						addr.near @a0, s_q_nl
						invoke sys.out_cstr
					end

					// digests
					addr.near @a0, s_it_rcp
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.recipe_digest
					a1 = 32
					invoke sys.out_hex_bytes
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					addr.near @a0, s_it_smerk
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.stdlib_merkle
					a1 = 32
					invoke sys.out_hex_bytes
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					addr.near @a0, s_it_imerk
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.inputs_merkle
					a1 = 32
					invoke sys.out_hex_bytes
					addr.near @a0, s_q_nl
					invoke sys.out_cstr

					// Capsule metadata
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_HAS_SRC_CAPSULE
					if t0 ~= 0 then
						t0:32 = mem32[s_dep0 + exe.Dep0Header.src_capsule_off]
						a1 = s_dep0
						a1 += t0
						mem64[stack + frame.ent] = a1
						addr.near @a0, s_it_cap_fc
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0CapsuleHeader.file_count]
						invoke sys.out_dec
						addr.near @a0, s_it_cap_raw
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0CapsuleHeader.raw_bytes]
						invoke sys.out_dec
						addr.near @a0, s_it_cap_cmp
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0CapsuleHeader.comp_bytes]
						invoke sys.out_dec
						a0 = 10
						invoke sys.out_push_byte
					end

					// Defines
					t0:32 = mem32[s_dep0 + exe.Dep0Header.strings_off]
					t0 += s_dep0
					mem64[stack + frame.str_base] = t0
					t0:32 = mem32[s_dep0 + exe.Dep0Header.defines_off]
					t0 += s_dep0
					mem64[stack + frame.tbl_base] = t0
					t0:32 = mem32[s_dep0 + exe.Dep0Header.define_count]
					mem64[stack + frame.tbl_cnt] = t0
					s_i = 0
					while s_i >=s 0 do
						t0 = mem64[stack + frame.tbl_cnt]
						if s_i >=u t0 then
							break
						end
						t1 = s_i
						t1 <<= 4
						a1 = mem64[stack + frame.tbl_base]
						a1 += t1
						mem64[stack + frame.ent] = a1
						addr.near @a0, s_it_def_hdr
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0Define.name_off]
						t0 = mem64[stack + frame.str_base]
						a0 += t0
						a1 = mem16[a1 + exe.Dep0Define.name_len]
						invoke _out_toml_str
						addr.near @a0, s_it_def_hv
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						t0 = mem16[a1 + exe.Dep0Define.has_val]
						if t0 ~= 0 then
							addr.near @a0, s_true_nl
						else
							addr.near @a0, s_false_nl
						end
						invoke sys.out_cstr
						addr.near @a0, s_it_def_val
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0 = mem64[a1 + exe.Dep0Define.val]
						invoke sys.out_dec
						a0 = 10
						invoke sys.out_push_byte
						s_i += 1
					end

					// Inputs
					t0:32 = mem32[s_dep0 + exe.Dep0Header.inputs_off]
					t0 += s_dep0
					mem64[stack + frame.tbl_base] = t0
					t0:32 = mem32[s_dep0 + exe.Dep0Header.input_count]
					mem64[stack + frame.tbl_cnt] = t0
					s_i = 0
					while s_i >=s 0 do
						t0 = mem64[stack + frame.tbl_cnt]
						if s_i >=u t0 then
							break
						end
						t0 = s_i
						t0 <<= 5
						t1 = s_i
						t1 <<= 4
						t0 += t1
						a1 = mem64[stack + frame.tbl_base]
						a1 += t0
						mem64[stack + frame.ent] = a1

						addr.near @a0, s_it_in_hdr
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0 = mem8[a1 + exe.Dep0Input.kind]
						invoke _input_kind_name
						a0 := r0
						invoke sys.out_cstr
						addr.near @a0, s_it_in_path
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0Input.path_off]
						t0 = mem64[stack + frame.str_base]
						a0 += t0
						a1 = mem16[a1 + exe.Dep0Input.path_len]
						invoke _out_toml_str
						addr.near @a0, s_it_in_ver
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0 = mem64[a1 + exe.Dep0Input.ver]
						invoke _out_semver_u64
						addr.near @a0, s_it_in_b3
						invoke sys.out_cstr
						a0 = mem64[stack + frame.ent]
						a0 += exe.Dep0Input.blake3
						a1 = 32
						invoke sys.out_hex_bytes
						addr.near @a0, s_it_in_surv
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						t0 = mem8[a1 + exe.Dep0Input.flags]
						t0 &= exe.DEP0_IN_F_SURVIVED_PRUNE
						if t0 ~= 0 then
							addr.near @a0, s_true_nl
						else
							addr.near @a0, s_false_nl
						end
						invoke sys.out_cstr
						s_i += 1
					end
				end
			else
				// ---- Human-Readable Output ----
				addr.near @a0, s_ih_hdr
				invoke sys.out_cstr
				t0 = mem8[stack + frame.info + exefmt.ExeInfo.arch]
				if t0 == exe.EXE_ARCH_ARM64 then
					addr.near @a0, s_arch_a64
				else
					addr.near @a0, s_arch_x64
				end
				invoke sys.out_cstr
				addr.near @a0, s_ih_kind
				invoke sys.out_cstr
				t0 = mem8[stack + frame.info + exefmt.ExeInfo.kind]
				match t0
					when exe.EXE_KIND_KERNEL then
						addr.near @a0, s_kind_kernel
					when exe.EXE_KIND_LIB then
						addr.near @a0, s_kind_lib
					else
						addr.near @a0, s_kind_user
				end
				invoke sys.out_cstr
				addr.near @a0, s_ih_flags
				invoke sys.out_cstr
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.flags]
				if t0:32 == exe.EXE_F_FIXED then
					addr.near @a0, s_flg_fixed
				else
					addr.near @a0, s_flg_pic
				end
				invoke sys.out_cstr
				addr.near @a0, s_ih_abi
				invoke sys.out_cstr
				a0:32 = mem32[s_buf + exe.ExeHeader.abi_version]
				a0:32 >>= 16
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0:32 = mem32[s_buf + exe.ExeHeader.abi_version]
				a0 &= 0xffff
				invoke sys.out_dec
				addr.near @a0, s_ih_entry
				invoke sys.out_cstr
				a0 = mem64[stack + frame.info + exefmt.ExeInfo.entry_rva]
				invoke sys.out_hex
				addr.near @a0, s_ih_span
				invoke sys.out_cstr
				a0 = mem64[stack + frame.info + exefmt.ExeInfo.image_span]
				invoke sys.out_dec
				addr.near @a0, s_ih_fbytes
				invoke sys.out_cstr
				a0 = mem64[stack + frame.info + exefmt.ExeInfo.file_bytes]
				invoke sys.out_dec
				a0 = 10
				invoke sys.out_push_byte

				// DBG0 / ISA0 / SIG0
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_off]
				t1:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_size]
				if t0:32 ~= 0 then
					if t1:32 >=u 32 then
						addr.near @a0, s_ih_bid
						invoke sys.out_cstr
						t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_off]
						a0 = s_buf
						a0 += t0
						a1 = 32
						invoke sys.out_hex_bytes
						a0 = 10
						invoke sys.out_push_byte
					end
				end

				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.isa0_off]
				if t0:32 ~= 0 then
					addr.near @a0, s_ih_isa
					invoke sys.out_cstr
					t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.isa0_off]
					a0 = mem64[s_buf + t0]
					invoke sys.out_hex
					a0 = 10
					invoke sys.out_push_byte
				end

				addr.near @a0, s_ih_sig
				invoke sys.out_cstr
				t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.sig0_off]
				t1:32 = mem32[stack + frame.info + exefmt.ExeInfo.sig0_size]
				if t0:32 ~= 0 then
					if t1:32 == exe.Sig0Payload.SIZE then
						a0 = s_buf
						a0 += t0
						t1 = mem16[a0 + exe.Sig0Payload.trust_tier]
						if t1 == exe.SIG0_TRUST_VENDOR then
							addr.near @a0, s_sig_vendor
						elseif t1 == exe.SIG0_TRUST_LOCAL_REBUILD then
							addr.near @a0, s_sig_local
						else
							addr.near @a0, s_sig_other
						end
					else
						addr.near @a0, s_unsigned
					end
				else
					addr.near @a0, s_unsigned
				end
				invoke sys.out_cstr

				// Segments
				addr.near @a0, s_ih_segs
				invoke sys.out_cstr
				t0 = mem8[stack + frame.info + exefmt.ExeInfo.seg_count]
				mem64[stack + frame.scnt] = t0
				s_i = 0
				while s_i <u 16 do
					t0 = mem64[stack + frame.scnt]
					if s_i >=u t0 then
						break
					end
					a0 = s_buf
					a1 = s_i
					invoke exefmt.segment
					mem64[stack + frame.ent] = r0

					addr.near @a0, s_ih_indent
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem8[a1 + exe.ExeSegment.kind]
					invoke _seg_kind_name
					a0 := r0
					invoke sys.out_cstr
					addr.near @a0, s_ih_s_va
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem64[a1 + exe.ExeSegment.vaddr_rva]
					invoke sys.out_hex
					addr.near @a0, s_ih_s_msz
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem64[a1 + exe.ExeSegment.mem_size]
					invoke sys.out_dec
					addr.near @a0, s_ih_s_fo
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0 = mem64[a1 + exe.ExeSegment.file_off]
					invoke sys.out_dec
					addr.near @a0, s_ih_s_fsz
					invoke sys.out_cstr
					a1 = mem64[stack + frame.ent]
					a0:32 = mem32[a1 + exe.ExeSegment.file_size]
					invoke sys.out_dec
					a0 = 10
					invoke sys.out_push_byte
					s_i += 1
				end

				// DEP0 human output
				if s_dep0 ~= 0 then
					addr.near @a0, s_ih_dep0
					invoke sys.out_cstr

					addr.near @a0, s_ih_d_ky
					invoke sys.out_cstr
					a0 = mem64[s_dep0 + exe.Dep0Header.sapphire_ver]
					invoke _out_semver_u64
					addr.near @a0, s_ih_d_com
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.sapphire_commit
					invoke _out_commit16
					addr.near @a0, s_ih_d_b3
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.sapphire_blake3
					a1 = 32
					invoke sys.out_hex_bytes
					a0 = 10
					invoke sys.out_push_byte

					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_HAS_HYDRO
					if t0 ~= 0 then
						addr.near @a0, s_ih_d_hy
						invoke sys.out_cstr
						a0 = mem64[s_dep0 + exe.Dep0Header.hydro_ver]
						invoke _out_semver_u64
						addr.near @a0, s_ih_d_com
						invoke sys.out_cstr
						a0 = s_dep0
						a0 += exe.Dep0Header.hydro_commit
						invoke _out_commit16
						addr.near @a0, s_ih_d_b3
						invoke sys.out_cstr
						a0 = s_dep0
						a0 += exe.Dep0Header.hydro_blake3
						a1 = 32
						invoke sys.out_hex_bytes
						a0 = 10
						invoke sys.out_push_byte
					end

					addr.near @a0, s_ih_d_rcp
					invoke sys.out_cstr
					a0 = mem8[s_dep0 + exe.Dep0Header.arch]
					a1 = mem8[s_dep0 + exe.Dep0Header.abi_id]
					invoke _target_from_dep0
					a0 := r0
					invoke sys.out_cstr
					addr.near @a0, s_ih_d_org
					invoke sys.out_cstr
					a0 = mem64[s_dep0 + exe.Dep0Header.org]
					invoke sys.out_hex
					addr.near @a0, s_ih_d_stk
					invoke sys.out_cstr
					a0:32 = mem32[s_dep0 + exe.Dep0Header.stack_bytes]
					invoke sys.out_dec
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					a1 = t0
					a1 &= exe.DEP0_F_PRUNED
					if a1 ~= 0 then
						addr.near @a0, s_fl_pruned
						invoke sys.out_cstr
					end
					a1 = t0
					a1 &= exe.DEP0_F_NO_SIMD
					if a1 ~= 0 then
						addr.near @a0, s_fl_nosimd
						invoke sys.out_cstr
					end
					a1 = t0
					a1 &= exe.DEP0_F_PIC
					if a1 ~= 0 then
						addr.near @a0, s_fl_pic
						invoke sys.out_cstr
					end
					a1 = t0
					a1 &= exe.DEP0_F_HAS_HYDRO
					if a1 ~= 0 then
						addr.near @a0, s_fl_hydro
						invoke sys.out_cstr
					end
					a1 = t0
					a1 &= exe.DEP0_F_HAS_SRC_CAPSULE
					if a1 ~= 0 then
						addr.near @a0, s_fl_capsule
						invoke sys.out_cstr
					end
					a0 = 10
					invoke sys.out_push_byte

					addr.near @a0, s_ih_d_rdig
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.recipe_digest
					a1 = 32
					invoke sys.out_hex_bytes
					a0 = 10
					invoke sys.out_push_byte

					addr.near @a0, s_ih_d_smerk
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.stdlib_merkle
					a1 = 32
					invoke sys.out_hex_bytes
					a0 = 10
					invoke sys.out_push_byte

					addr.near @a0, s_ih_d_imerk
					invoke sys.out_cstr
					a0 = s_dep0
					a0 += exe.Dep0Header.inputs_merkle
					a1 = 32
					invoke sys.out_hex_bytes
					a0 = 10
					invoke sys.out_push_byte

					// Capsule summary
					t0:32 = mem32[s_dep0 + exe.Dep0Header.flags]
					t0 &= exe.DEP0_F_HAS_SRC_CAPSULE
					if t0 ~= 0 then
						t0:32 = mem32[s_dep0 + exe.Dep0Header.src_capsule_off]
						a1 = s_dep0
						a1 += t0
						mem64[stack + frame.ent] = a1
						addr.near @a0, s_ih_d_capsule
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0CapsuleHeader.file_count]
						invoke sys.out_dec
						addr.near @a0, s_ih_d_craw
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0CapsuleHeader.raw_bytes]
						invoke sys.out_dec
						addr.near @a0, s_ih_d_ccmp
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0CapsuleHeader.comp_bytes]
						invoke sys.out_dec
						a0 = 10
						invoke sys.out_push_byte
					end

					// Defines
					t0:32 = mem32[s_dep0 + exe.Dep0Header.strings_off]
					t0 += s_dep0
					mem64[stack + frame.str_base] = t0
					t0:32 = mem32[s_dep0 + exe.Dep0Header.defines_off]
					t0 += s_dep0
					mem64[stack + frame.tbl_base] = t0
					t0:32 = mem32[s_dep0 + exe.Dep0Header.define_count]
					mem64[stack + frame.tbl_cnt] = t0
					if t0 ~= 0 then
						addr.near @a0, s_ih_d_defs
						invoke sys.out_cstr
						s_i = 0
						while s_i >=s 0 do
							t0 = mem64[stack + frame.tbl_cnt]
							if s_i >=u t0 then
								break
							end
							t1 = s_i
							t1 <<= 4
							a1 = mem64[stack + frame.tbl_base]
							a1 += t1
							mem64[stack + frame.ent] = a1
							addr.near @a0, s_ih_indent
							invoke sys.out_cstr
							a1 = mem64[stack + frame.ent]
							a0:32 = mem32[a1 + exe.Dep0Define.name_off]
							t0 = mem64[stack + frame.str_base]
							a0 += t0
							a1 = mem16[a1 + exe.Dep0Define.name_len]
							invoke sys.out_bytes
							a1 = mem64[stack + frame.ent]
							t0 = mem16[a1 + exe.Dep0Define.has_val]
							if t0 ~= 0 then
								a0 = '='
								invoke sys.out_push_byte
								a1 = mem64[stack + frame.ent]
								a0 = mem64[a1 + exe.Dep0Define.val]
								invoke sys.out_dec
							end
							a0 = 10
							invoke sys.out_push_byte
							s_i += 1
						end
					end

					// Inputs
					t0:32 = mem32[s_dep0 + exe.Dep0Header.inputs_off]
					t0 += s_dep0
					mem64[stack + frame.tbl_base] = t0
					t0:32 = mem32[s_dep0 + exe.Dep0Header.input_count]
					mem64[stack + frame.tbl_cnt] = t0
					addr.near @a0, s_ih_d_ins
					invoke sys.out_cstr
					s_i = 0
					while s_i >=s 0 do
						t0 = mem64[stack + frame.tbl_cnt]
						if s_i >=u t0 then
							break
						end
						t0 = s_i
						t0 <<= 5
						t1 = s_i
						t1 <<= 4
						t0 += t1
						a1 = mem64[stack + frame.tbl_base]
						a1 += t0
						mem64[stack + frame.ent] = a1

						addr.near @a0, s_ih_indent
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0 = mem8[a1 + exe.Dep0Input.kind]
						invoke _input_kind_name
						a0 := r0
						invoke sys.out_cstr
						a0 = ' '
						invoke sys.out_push_byte
						a1 = mem64[stack + frame.ent]
						a0:32 = mem32[a1 + exe.Dep0Input.path_off]
						t0 = mem64[stack + frame.str_base]
						a0 += t0
						a1 = mem16[a1 + exe.Dep0Input.path_len]
						invoke sys.out_bytes
						addr.near @a0, s_ih_in_v
						invoke sys.out_cstr
						a1 = mem64[stack + frame.ent]
						a0 = mem64[a1 + exe.Dep0Input.ver]
						invoke _out_semver_u64
						addr.near @a0, s_ih_d_b3
						invoke sys.out_cstr
						a0 = mem64[stack + frame.ent]
						a0 += exe.Dep0Input.blake3
						a1 = 32
						invoke sys.out_hex_bytes
						a1 = mem64[stack + frame.ent]
						t0 = mem8[a1 + exe.Dep0Input.flags]
						t0 &= exe.DEP0_IN_F_SURVIVED_PRUNE
						if t0 ~= 0 then
							addr.near @a0, s_ih_in_live
						else
							addr.near @a0, s_ih_in_pruned
						end
						invoke sys.out_cstr
						s_i += 1
					end
				else
					addr.near @a0, s_ih_nodep0
					invoke sys.out_cstr
				end
			end

			a0 = 1
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_fd
			r0 = 0
			.ri_ret:
		end
		ret
	end

align 4
// run_status(arg0=in_path, arg1=cfg_flags, arg2=source_root) -> ret0=0 (ok) / 1 (err)
run_status:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_in @ abi.s0, s_toml @ abi.s1, s_i @ abi.s2, s_cnt @ abi.s3, s_rc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(env: OpsEnv, list: ExeTargetList, res: ExeStatusRes, cur_path: u64), align 16
			s_in = a0
			s_toml = a1
			s_toml &= cli.CFGF_TOML
			s_rc = 0

			addr_stack @a0, frame.env
			a1 = a2
			invoke _init_ops_env

			a0 = s_in
			addr_stack @a1, frame.list
			invoke _collect_exe_targets
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_target
				invoke sys.write_cstr
				r0 = 1
				goto .rst_ret
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			s_cnt = mem64[stack + frame.list + ExeTargetList.count]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t0 <<= 4
				a1 = mem64[stack + frame.list + ExeTargetList.items]
				a1 += t0
				a1 = mem64[a1 + ExeTargetItem.fs_path]
				mem64[stack + frame.cur_path] = a1

				addr_stack @a0, frame.env
				addr_stack @a2, frame.res
				invoke _classify_exe

				t0 = mem64[stack + frame.res + ExeStatusRes.status]
				if t0 == STATUS_INVALID then
					s_rc = 1
				end

				if s_toml ~= 0 then
					addr.near @a0, s_st_toml_hdr
					invoke sys.out_cstr
					a0 = mem64[stack + frame.cur_path]
					invoke _out_toml_cstr
					addr.near @a0, s_st_toml_st
					invoke sys.out_cstr
					a0 = mem64[stack + frame.res + ExeStatusRes.status]
					invoke _status_name
					a0 := r0
					invoke sys.out_cstr
					addr.near @a0, s_st_toml_why
					invoke sys.out_cstr
					a0 = mem64[stack + frame.res + ExeStatusRes.reason]
					invoke _out_toml_cstr
					addr.near @a0, s_q_nl
					invoke sys.out_cstr
					t0 = mem64[stack + frame.res + ExeStatusRes.has_build_id]
					if t0 ~= 0 then
						addr.near @a0, s_it_bid
						invoke sys.out_cstr
						addr_stack @a0, frame.res
						a0 += ExeStatusRes.build_id
						a1 = 32
						invoke sys.out_hex_bytes
						addr.near @a0, s_q_nl
						invoke sys.out_cstr
					end
				else
					a0 = mem64[stack + frame.res + ExeStatusRes.status]
					invoke _status_name
					a0 := r0
					invoke sys.out_cstr
					a0 = ' '
					invoke sys.out_push_byte
					a0 = mem64[stack + frame.cur_path]
					invoke sys.out_cstr
					a0 = mem64[stack + frame.res + ExeStatusRes.reason]
					if a0 ~= 0 then
						addr.near @a0, s_colsp
						invoke sys.out_cstr
						a0 = mem64[stack + frame.res + ExeStatusRes.reason]
						invoke sys.out_cstr
					end
					a0 = 10
					invoke sys.out_push_byte
				end
				s_i += 1
			end

			a2 = mem64[state + sapphire.ST_OUT_LEN]
			if a2 ~= 0 then
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				invoke sys.write_fd
			end
			r0 = s_rc
			.rst_ret:
		end
		ret
	end

align 4
// run_update(arg0=in_path, arg1=cfg_flags, arg2=source_root, arg3=out_dir) -> ret0=0 (ok) / 1 (err)
run_update:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_in @ abi.s0, s_flgs @ abi.s1, s_i @ abi.s2, s_cnt @ abi.s3, s_rc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(env: OpsEnv, list: ExeTargetList, res: ExeStatusRes, out_dir: u64, cur_fs: u64, cur_rel: u64), align 16
			s_in = a0
			s_flgs = a1
			mem64[stack + frame.out_dir] = a3
			s_rc = 0

			addr_stack @a0, frame.env
			a1 = a2
			invoke _init_ops_env

			a0 = s_in
			addr_stack @a1, frame.list
			invoke _collect_exe_targets
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_target
				invoke sys.write_cstr
				r0 = 1
				goto .ru_ret
			end

			s_cnt = mem64[stack + frame.list + ExeTargetList.count]
			s_i = 0
			.ru_lp:
			if s_i >=u s_cnt then
				r0 = s_rc
				goto .ru_ret
			end
			t0 = s_i
			t0 <<= 4
			a1 = mem64[stack + frame.list + ExeTargetList.items]
			a1 += t0
			a2 = mem64[a1 + ExeTargetItem.fs_path]
			mem64[stack + frame.cur_fs] = a2
			a3 = mem64[a1 + ExeTargetItem.rel_path]
			mem64[stack + frame.cur_rel] = a3

			addr_stack @a0, frame.env
			a1 = a2
			addr_stack @a2, frame.res
			invoke _classify_exe
			mem64[stack + frame.res + ExeStatusRes.seq] = s_i

			t0 = mem64[stack + frame.res + ExeStatusRes.status]
			match t0
				when STATUS_FRESH then
					a0 = 1
					addr.near @a1, msg_u_fresh_pfx
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.cur_fs]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, s_nl
					invoke sys.write_cstr
				when STATUS_LEGACY then
					a0 = 2
					addr.near @a1, msg_u_legacy_pfx
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.cur_fs]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, msg_u_legacy_sfx
					invoke sys.write_cstr
					s_rc = 1
				when STATUS_NO_SOURCE then
					a0 = 2
					addr.near @a1, msg_u_nosrc_pfx
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.cur_fs]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, msg_u_nosrc_sfx
					invoke sys.write_cstr
					s_rc = 1
				when STATUS_INVALID then
					a0 = 2
					addr.near @a1, msg_u_inval_pfx
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.cur_fs]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, s_nl
					invoke sys.write_cstr
					s_rc = 1
				when STATUS_STALE_MAJOR then
					t1 = s_flgs
					t1 &= cli.CFGF_ALLOW_MAJOR
					if t1 == 0 then
						a0 = 2
						addr.near @a1, msg_u_maj_1
						invoke sys.write_cstr
						a0 = 2
						a1 = mem64[stack + frame.cur_fs]
						invoke sys.write_cstr
						a0 = 2
						addr.near @a1, s_colsp
						invoke sys.write_cstr
						a0 = 2
						a1 = mem64[stack + frame.res + ExeStatusRes.reason]
						invoke sys.write_cstr
						a0 = 2
						addr.near @a1, msg_u_maj_2
						invoke sys.write_cstr
						s_rc = 1
						goto .ru_nx
					end
					goto .ru_do_rebuild
				else
					.ru_do_rebuild:
					t1 = s_flgs
					t1 &= cli.CFGF_DRY_RUN
					if t1 ~= 0 then
						a0 = 1
						addr.near @a1, msg_u_dry_pfx
						invoke sys.write_cstr
						a0 = 1
						a1 = mem64[stack + frame.cur_fs]
						invoke sys.write_cstr
						a0 = 1
						addr.near @a1, s_lparen
						invoke sys.write_cstr
						a0 = mem64[stack + frame.res + ExeStatusRes.status]
						invoke _status_name
						a1 := r0
						a0 = 1
						invoke sys.write_cstr
						a0 = 1
						addr.near @a1, s_colsp
						invoke sys.write_cstr
						a0 = 1
						a1 = mem64[stack + frame.res + ExeStatusRes.reason]
						invoke sys.write_cstr
						a0 = 1
						addr.near @a1, s_rparen_nl
						invoke sys.write_cstr
					else
						addr_stack @a0, frame.env
						addr_stack @a1, frame.res
						a2 = mem64[stack + frame.cur_fs]
						a3 = mem64[stack + frame.cur_rel]
						a4 = s_flgs
						a5 = mem64[stack + frame.out_dir]
						invoke _rebuild_exe
						if r0 ~= 0 then
							s_rc = 1
						end
					end
			end
			.ru_nx:
			s_i += 1
			goto .ru_lp
			.ru_ret:
		end
		ret
	end

// ============================================================================
// String Constants (PIC-relative via addr.near)
// ============================================================================

s_tgt_x86:        byte "x86", 0
s_tgt_aarch64:    byte "aarch64", 0
s_tgt_sysv_x64:   byte "sysv_x64", 0
s_tgt_win64_x64:  byte "win64_x64", 0
s_tgt_darwin_x64: byte "darwin_x64", 0
s_tgt_aapcs64:    byte "aapcs64", 0
s_tgt_win64_a64:  byte "win64_a64", 0
s_tgt_darwin_a64: byte "darwin_a64", 0

s_arch_x64:       byte "x86_64", 0
s_arch_a64:       byte "aarch64", 0
s_kind_kernel:    byte "kernel", 0
s_kind_user:      byte "user", 0
s_kind_lib:       byte "lib", 0
s_flg_fixed:      byte "fixed", 0
s_flg_pic:        byte "pic", 0
s_trust_vendor:   byte "vendor", 0
s_trust_local:    byte "local", 0
s_unknown:        byte "unknown", 0

s_ik_std:         byte "std", 0
s_ik_pkg:         byte "pkg", 0
s_ik_local:       byte "local", 0
s_ik_hydro:       byte "hydro", 0
s_ik_incbin:      byte "incbin", 0
s_ik_exelib:      byte "exe_lib", 0

s_sk_rx:          byte "SEG_RX", 0
s_sk_ro:          byte "SEG_RO", 0
s_sk_rorel:       byte "SEG_RO_REL", 0
s_sk_rw:          byte "SEG_RW", 0

s_st_fresh:       byte "FRESH", 0
s_st_legacy:      byte "LEGACY", 0
s_st_nosrc:       byte "NO_SOURCE", 0
s_st_tc:          byte "STALE_TOOLCHAIN", 0
s_st_patch:       byte "STALE_PATCH", 0
s_st_minor:       byte "STALE_MINOR", 0
s_st_major:       byte "STALE_MAJOR", 0
s_st_invalid:     byte "INVALID", 0

s_why_fresh:      byte "up to date", 0
s_why_read:       byte "cannot read file", 0
s_why_bad_exe:    byte "invalid EXE1 image", 0
s_why_legacy:     byte "missing DEP0 provenance extension", 0
s_why_bad_dep0:   byte "malformed DEP0 extension", 0
s_why_ky_b3:      byte "sapphire binary blake3 changed", 0
s_why_hy_b3:      byte "hydro binary blake3 changed", 0
s_why_nosrc:      byte "source missing and no RBY1 capsule embedded", 0
s_why_std_miss:   byte "missing std module", 0
s_why_std_merk:   byte "stdlib_merkle changed", 0

s_space:          byte " ", 0
s_dot:            byte ".", 0
s_under:          byte "_", 0
s_nl:             byte "\n", 0
s_q_nl:           byte "\"\n", 0
s_colsp:          byte ": ", 0
s_arrow:          byte " -> ", 0
s_changed_sfx:    byte " changed", 0
s_true_nl:        byte "true\n", 0
s_false_nl:       byte "false\n", 0
s_lparen:         byte " (", 0
s_rparen_nl:      byte ")\n", 0

s_hydro_bin:      byte "hydro", 0
s_dot_hydro:      byte "./hydro", 0
s_hydro_prov_mark: byte "// @hydro-provenance v1"
s_export_start:   byte "export _start"
s_start_colon:    byte "_start:"
s_export_sp:      byte "export "
s_hydro_out_asm:  byte "hydro_out.asm", 0
s_tmp_pfx:        byte "/tmp/opencode/ky_upd_", 0
s_src_sub:        byte "src", 0
s_rebuilt_exe:    byte "rebuilt.exe", 0
s_ky_tmp_sfx:     byte ".sapphire_tmp", 0

s_arg_compile:    byte "compile", 0
s_arg_build:      byte "build", 0
s_arg_check:      byte "check", 0
s_arg_target:     byte "--target", 0
s_arg_emit:       byte "--emit", 0
s_emit_exe:       byte "exe", 0
s_emit_exe_lib:   byte "exe-lib", 0
s_arg_p:          byte "-p", 0
s_arg_embed:      byte "--embed-source", 0
s_arg_contracts:  byte "--contracts", 0
s_arg_nosimd:     byte "--no-simd", 0
s_arg_S:          byte "-S", 0
s_arg_I:          byte "-I", 0
s_arg_D:          byte "-D", 0
s_arg_o:          byte "-o", 0

// Inspect TOML labels
s_it_arch:        byte "arch = \"", 0
s_it_kind:        byte "kind = \"", 0
s_it_flags:       byte "flags = \"", 0
s_it_abiver:      byte "abi_version = \"", 0
s_it_imgbase:     byte "image_base = \"", 0
s_it_entry:       byte "entry_rva = \"", 0
s_it_span:        byte "image_span = ", 0
s_it_fbytes:      byte "file_bytes = ", 0
s_it_bid:         byte "build_id = \"", 0
s_it_isareq:      byte "isa_required = \"", 0
s_it_isaopt:      byte "isa_optional = \"", 0
s_it_signed:      byte "signed = ", 0
s_it_trust:       byte "trust_tier = \"", 0
s_it_seg_hdr:     byte "\n[[segment]]\nkind = \"", 0
s_it_seg_va:      byte "\"\nvaddr_rva = \"", 0
s_it_seg_msz:     byte "\"\nmem_size = ", 0
s_it_seg_fo:      byte "\nfile_off = ", 0
s_it_seg_fsz:     byte "\nfile_size = ", 0
s_it_dep0_hdr:    byte "\n[dep0]\n", 0
s_it_target:      byte "target = \"", 0
s_it_pruned:      byte "pruned = ", 0
s_it_nosimd:      byte "no_simd = ", 0
s_it_pic:         byte "pic = ", 0
s_it_hashydro:    byte "has_hydro = ", 0
s_it_hascap:      byte "has_src_capsule = ", 0
s_it_org:         byte "org = \"", 0
s_it_stk:         byte "stack_bytes = ", 0
s_it_kyver:       byte "sapphire_version = \"", 0
s_it_kycom:       byte "sapphire_commit = \"", 0
s_it_kyb3:        byte "sapphire_blake3 = \"", 0
s_it_hyver:       byte "hydro_version = \"", 0
s_it_hycom:       byte "hydro_commit = \"", 0
s_it_hyb3:        byte "hydro_blake3 = \"", 0
s_it_rcp:         byte "recipe_digest = \"", 0
s_it_smerk:       byte "stdlib_merkle = \"", 0
s_it_imerk:       byte "inputs_merkle = \"", 0
s_it_cap_fc:      byte "capsule_file_count = ", 0
s_it_cap_raw:     byte "\ncapsule_raw_bytes = ", 0
s_it_cap_cmp:     byte "\ncapsule_comp_bytes = ", 0
s_it_def_hdr:     byte "\n[[dep0.define]]\nname = \"", 0
s_it_def_hv:      byte "\"\nhas_val = ", 0
s_it_def_val:     byte "val = ", 0
s_it_in_hdr:      byte "\n[[dep0.input]]\nkind = \"", 0
s_it_in_path:     byte "\"\npath = \"", 0
s_it_in_ver:      byte "\"\nversion = \"", 0
s_it_in_b3:       byte "\"\nblake3 = \"", 0
s_it_in_surv:     byte "\"\nsurvived_prune = ", 0

// Inspect human labels
s_ih_hdr:         byte "EXE1 arch=", 0
s_ih_kind:        byte " kind=", 0
s_ih_flags:       byte " flags=", 0
s_ih_abi:         byte " abi=", 0
s_ih_entry:       byte " entry_rva=", 0
s_ih_span:        byte " image_span=", 0
s_ih_fbytes:      byte " file_bytes=", 0
s_ih_bid:         byte "DBG0.build_id: ", 0
s_ih_isa:         byte "ISA0.required: ", 0
s_ih_sig:         byte "SIG0: ", 0
s_sig_vendor:     byte "signed (trust=vendor)\n", 0
s_sig_local:      byte "signed (trust=local)\n", 0
s_sig_other:      byte "signed (trust=unknown)\n", 0
s_unsigned:       byte "unsigned\n", 0
s_ih_segs:        byte "Segments:\n", 0
s_ih_indent:      byte "  ", 0
s_ih_s_va:        byte " vaddr_rva=", 0
s_ih_s_msz:       byte " mem_size=", 0
s_ih_s_fo:        byte " file_off=", 0
s_ih_s_fsz:       byte " file_size=", 0
s_ih_dep0:        byte "DEP0:\n", 0
s_ih_nodep0:      byte "DEP0: absent (LEGACY)\n", 0
s_ih_d_ky:        byte "  sapphire: ", 0
s_ih_d_hy:        byte "  hydro:  ", 0
s_ih_d_com:       byte " commit=", 0
s_ih_d_b3:        byte " blake3=", 0
s_ih_d_rcp:       byte "  recipe: target=", 0
s_ih_d_org:       byte " org=", 0
s_ih_d_stk:       byte " stack_bytes=", 0
s_fl_pruned:      byte " pruned", 0
s_fl_nosimd:      byte " no_simd", 0
s_fl_pic:         byte " pic", 0
s_fl_hydro:       byte " has_hydro", 0
s_fl_capsule:     byte " has_src_capsule", 0
s_ih_d_rdig:      byte "  recipe_digest: ", 0
s_ih_d_smerk:     byte "  stdlib_merkle: ", 0
s_ih_d_imerk:     byte "  inputs_merkle: ", 0
s_ih_d_capsule:   byte "  capsule(RBY1): files=", 0
s_ih_d_craw:      byte " raw_bytes=", 0
s_ih_d_ccmp:      byte " comp_bytes=", 0
s_ih_d_defs:      byte "  Defines:\n", 0
s_ih_d_ins:       byte "  Inputs:\n", 0
s_ih_in_v:        byte " v", 0
s_ih_in_live:     byte " [survived_prune]\n", 0
s_ih_in_pruned:   byte " [pruned]\n", 0

// Status TOML labels
s_st_toml_hdr:    byte "[[binary]]\npath = \"", 0
s_st_toml_st:     byte "\"\nstatus = \"", 0
s_st_toml_why:    byte "\"\nreason = \"", 0

// Diagnostics & update messages
msg_i_read:       byte "error: inspect cannot read input file\n", 0
msg_i_bad_exe:    byte "error: inspect input is not a valid EXE1 image\n", 0
msg_i_bad_dep0:   byte "error: inspect found malformed DEP0 extension\n", 0
msg_s_target:     byte "error: cannot access target file or directory\n", 0
msg_u_fresh_pfx:  byte "FRESH ", 0
msg_u_noop_pfx:   byte "NOOP_EQUIVALENT ", 0
msg_u_upd_pfx:    byte "UPDATED ", 0
msg_u_dry_pfx:    byte "DRY_RUN ", 0
msg_u_legacy_pfx: byte "error: LEGACY ", 0
msg_u_legacy_sfx: byte ": missing DEP0 provenance (cannot rebuild)\n", 0
msg_u_nosrc_pfx:  byte "error: NO_SOURCE ", 0
msg_u_nosrc_sfx:  byte ": source missing and no RBY1 source capsule embedded\n", 0
msg_u_inval_pfx:  byte "error: INVALID ", 0
msg_u_maj_1:      byte "error: STALE_MAJOR refusing update for ", 0
msg_u_maj_2:      byte " (pass --allow-major to override)\n", 0
msg_u_no_exe:     byte "error: cannot locate executing sapphire binary\n", 0
msg_u_no_hydro:   byte "error: cannot locate hydro compiler binary for Hydro rebuild\n", 0
msg_u_stage:      byte "error: failed to prepare temporary staging directory\n", 0
msg_u_capsule:    byte "error: failed to unpack embedded RBY1 source capsule\n", 0
msg_u_noroot:     byte "error: cannot identify root source input from DEP0\n", 0
msg_u_hydro_fail: byte "error: hydro compilation failed during update\n", 0
msg_u_ctr_fail:   byte "error: contract verification failed during update\n", 0
msg_u_build_fail: byte "error: sapphire build failed during update\n", 0
msg_u_val_fail:   byte "error: rebuilt EXE1 image failed validation\n", 0
msg_u_write_fail: byte "error: failed to write or atomically replace updated EXE1 binary\n", 0

align 4
