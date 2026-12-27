// Simplified TOML parser for sapphire.toml (v2) & std/ + project discovery
// Pure portable Sapphire assembly (aapcs64 + sysv_x64), 100% contract-verified.

// Section IDs
SEC_NONE     = 0
SEC_PACKAGES = 1
SEC_PROJECT  = 2
SEC_CHECK    = 3
SEC_TOOLS    = 4
SEC_DEFOGGER = 5
SEC_BIN      = 6
SEC_PACKAGE  = 7
SEC_IGNORE   = 8

// [check] profile IDs
CHK_PROF_NONE   = 0
CHK_PROF_FAST     = 1
CHK_PROF_STRICT   = 2
CHK_PROF_STDLIB   = 3
CHK_PROF_VERIFIED = 4

// [check] boolean flag bits (ST_CHK_FLAGS_SET / ST_CHK_FLAGS_VAL)
CHKF_FAILURES_ONLY = 1
CHKF_LINT          = 2
CHKF_FMT           = 4
CHKF_PIN_SAFE      = 8

// Named build target from [bin.<name>] (80 bytes)
struct BinTarget
	name:    u64
	entry:   u64
	out:     u64
	targets: u64
	opt:     u64
	prune:   i64
	gpu:     u64
	include: u64
	sidecar: i64
	emit:    u64
end
assert BinTarget.SIZE == 80

BT_NAME    = BinTarget.name
BT_ENTRY   = BinTarget.entry
BT_OUT     = BinTarget.out
BT_TARGETS = BinTarget.targets
BT_OPT     = BinTarget.opt
BT_PRUNE   = BinTarget.prune
BT_GPU     = BinTarget.gpu
BT_INCLUDE = BinTarget.include
BT_SIDECAR = BinTarget.sidecar
BT_EMIT    = BinTarget.emit
BT_SIZE    = BinTarget.SIZE

// Internal parser context passed to parse_v2_kv (48 bytes)
struct TomlCtx
	path:     u64
	lno:      u64
	bdir:     u64
	sec_id:   u64
	cur_bin:  u64
	seen_mask: u64
end
assert TomlCtx.SIZE == 48

// ============================================================================
// Contracts
// ============================================================================

contract has_dotdot
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

contract streq_n
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end

contract add_pkg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract find_pkg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 64
	stack_net 0
end

contract is_key_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract is_key_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract skip_ws
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, flags
	stack_max 0
	stack_net 0
end

contract check_eol_trailing
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, flags
	stack_max 0
	stack_net 0
end

contract parse_quoted_val
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _toml_scan_str_swar
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract parse_section_line
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end
contract add_bin
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract find_bin
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end
contract get_bin_at
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract key_bit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
contract duplicate_key
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end
contract targets_overlap
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract validate_root
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end
contract parse_str_val
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract parse_bool_val
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract parse_u64_val
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract parse_str_or_array_val
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract parse_v2_kv
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract apply_include_csv
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end
contract parse_kv_line
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract parse_toml
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract discover_and_load
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract probe_std_dir
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end
contract try_std_cand
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end
contract discover_std
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

contract relativize_to_cwd
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// String Literals
// ============================================================================

s_std:             byte "std", 0
s_packages:        byte "packages", 0
s_package:         byte "package", 0
s_project:         byte "project", 0
s_check:           byte "check", 0
s_tools:           byte "tools", 0
s_defogger:        byte "defogger", 0
s_sapphire_toml:   byte "sapphire.toml", 0
s_dot:             byte ".", 0
s_abi_linux:       byte "abi/linux.asm", 0
s_rel_up_std:      byte "../std", 0
s_rel_share_std:   byte "../share/sapphire/std", 0

s_k_name:          byte "name", 0
s_k_default:        byte "default", 0
s_k_targets:       byte "targets", 0
s_k_opt:           byte "opt", 0
s_k_prune:         byte "prune", 0
s_k_gpu:           byte "gpu", 0
s_k_include:       byte "include", 0
s_k_profile:       byte "profile", 0
s_k_fail_only:     byte "failures_only", 0
s_k_lint:          byte "lint", 0
s_k_fmt:           byte "fmt", 0
s_k_pin_safe:      byte "pin_safe", 0
s_k_max_steps:     byte "max_steps", 0
s_k_hydro:         byte "hydro", 0
s_k_unown:         byte "unown", 0
s_k_sapphire:      byte "sapphire", 0
s_k_theme:         byte "theme", 0
s_k_fonts:         byte "fonts", 0
s_k_notes:         byte "notes", 0
s_k_entry:         byte "entry", 0
s_k_out:           byte "out", 0
s_k_sidecar:       byte "sidecar", 0
s_k_emit:          byte "emit", 0

s_v_true:          byte "true", 0
s_v_false:         byte "false", 0
s_v_none:          byte "none", 0
s_v_safe:          byte "safe", 0
s_v_max:           byte "max", 0
s_v_fast:          byte "fast", 0
s_v_strict:        byte "strict", 0
s_v_stdlib:        byte "stdlib", 0
s_v_verified:       byte "verified", 0
s_v_bin:           byte "bin", 0
s_v_obj:           byte "obj", 0
s_v_exe:           byte "exe", 0
s_v_exe_lib:       byte "exe-lib", 0

err_read:          byte "cannot read sapphire.toml", 0
err_sec_unterm:    byte "unterminated section header in sapphire.toml", 0
err_sec_trail:     byte "unexpected trailing tokens after section header in sapphire.toml", 0
err_sec_unknown:   byte "unknown section in sapphire.toml", 0
err_sec_dup:       byte "duplicate section in sapphire.toml", 0
err_kv_outside:    byte "key-value pair outside any section in sapphire.toml", 0
err_key_invalid:   byte "invalid key name in sapphire.toml", 0
err_key_reserved:  byte "package name 'std' is reserved in sapphire.toml", 0
err_key_unknown:   byte "unknown key in sapphire.toml", 0
err_need_eq:       byte "expected '=' after key in sapphire.toml", 0
err_val_quote:     byte "expected double-quoted string value in sapphire.toml", 0
err_val_unterm:    byte "unterminated string literal in sapphire.toml", 0
err_val_ctrl:      byte "invalid control character in string literal in sapphire.toml", 0
err_val_empty:     byte "empty package path in sapphire.toml", 0
err_val_abs:       byte "package path in sapphire.toml must be relative", 0
err_val_trail:     byte "unexpected trailing tokens after value in sapphire.toml", 0
err_val_bool:      byte "expected boolean ('true' or 'false') in sapphire.toml", 0
err_val_int:       byte "expected positive integer in sapphire.toml", 0
err_val_arr:       byte "expected string or string array in sapphire.toml", 0
err_val_enum:      byte "invalid option value in sapphire.toml", 0
err_bin_name:      byte "invalid [bin.<name>] target name in sapphire.toml", 0
err_bin_dup:       byte "duplicate [bin.<name>] target in sapphire.toml", 0
err_pkg_add:       byte "duplicate package name in sapphire.toml", 0
err_entry_escape:  byte "package entry path must stay inside its package directory", 0
err_manifest_read: byte "cannot read package sapphire.toml", 0
err_entry_mixed:   byte "[package].entry cannot be combined with legacy sapphire/hydro", 0
err_duplicate_key: byte "duplicate key '", 0
err_default:       byte "[project].default references unknown binary '", 0
err_collision:     byte "colliding output path '", 0
s_quote:           byte "'", 0
s_empty:           byte "", 0

align 4

// ============================================================================
// Path & String Helpers
// ============================================================================

// has_dotdot(arg0=path_cstr) -> ret0=1 if any path component is "..", else 0
has_dotdot:
	do
		let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		p = a0
		c = mem8[p]
		while c:32 ~= 0 do
			while c:32 == '/' do
				p += 1
				c = mem8[p]
			end
			if c:32 == 0 then
				break
			end
			if c:32 == '.' then
				c = mem8[p + 1]
				if c:32 == '.' then
					c = mem8[p + 2]
					if c:32 == 0 then
						res = 1
						ret
					end
					if c:32 == '/' then
						res = 1
						ret
					end
				end
			end
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == '/' then
					break
				end
				p += 1
				c = mem8[p]
			end
		end
		res = 0
		ret
	end

// streq_n(arg0=cstr, arg1=ptr, arg2=len) -> ret0=1 if exact match, else 0
streq_n:
	do
		let s @ abi.arg0, p @ abi.arg1, len @ abi.arg2
		let i @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5, res @ abi.ret0
		i = 0
		while i <s len do
			c1 = mem8[s + i]
			if c1:32 == 0 then
				res = 0
				ret
			end
			c2 = mem8[p + i]
			if c1:32 ~= c2:32 then
				res = 0
				ret
			end
			i += 1
		end
		c1 = mem8[s + len]
		if c1:32 == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

// ============================================================================
// Package Registry (ST_PKG_NAMES / ST_PKG_PATHS / ST_PKG_LEN / ST_PKG_CAP)
// ============================================================================

// add_pkg(arg0=name_cstr, arg1=dir_cstr) -> ret0=1 (ok) / 0 (dup or "std")
add_pkg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, off @ abi.arg2, paths @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let name @ abi.s0, dir @ abi.s1, names @ abi.s2, len @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(new_names: u64, new_cap: u64), align 16
			name = a0
			dir = a1

			// Reject reserved name "std"
			a0 = name
			addr.near @a1, s_std
			invoke sys.streq
			if res ~= 0 then
				res = 0
			else
				names = mem64[state + sapphire.ST_PKG_NAMES]
				len = mem64[state + sapphire.ST_PKG_LEN]
				t0 = mem64[state + sapphire.ST_CUR_PKG_MANIFEST]
				t1 = sapphire.PM_SIZE
				t0 *= t1
				t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
				t0 += t1
				i = mem64[t0 + sapphire.PM_FIRST]
				res = 0
				while i <s len do
					off = i
					off <<= 3
					a0 = mem64[names + off]
					a1 = name
					invoke sys.streq
					if res ~= 0 then
						break
					end
					i += 1
				end

				if res ~= 0 then
					res = 0
				else
					t0 = mem64[state + sapphire.ST_PKG_CAP]
					if len >=u t0 then
						if t0 == 0 then
							t0 = 16
						else
							t0 <<= 1
						end
						mem64[stack + frame.new_cap] = t0
						a0 := t0
						a0 <<= 3
						invoke sys.alloc
						mem64[stack + frame.new_names] = res
						a0 = mem64[stack + frame.new_cap]
						a0 <<= 3
						invoke sys.alloc
						paths = mem64[state + sapphire.ST_PKG_PATHS]
						t0 = mem64[stack + frame.new_names]
						i = 0
						while i <s len do
							off = i
							off <<= 3
							t1 = mem64[names + off]
							mem64[t0 + off] = t1
							t1 = mem64[paths + off]
							mem64[res + off] = t1
							i += 1
						end
						names = t0
						mem64[state + sapphire.ST_PKG_NAMES] = names
						mem64[state + sapphire.ST_PKG_PATHS] = res
						t0 = mem64[stack + frame.new_cap]
						mem64[state + sapphire.ST_PKG_CAP] = t0
					end
					paths = mem64[state + sapphire.ST_PKG_PATHS]
					off = len
					off <<= 3
					mem64[names + off] = name
					mem64[paths + off] = dir
					len += 1
					mem64[state + sapphire.ST_PKG_LEN] = len
					res = 1
				end
			end
		end
		ret
	end

// find_pkg(arg0=name_ptr, arg1=name_len) -> ret0=dir_cstr_or_0
find_pkg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, off @ abi.arg3
		let res @ abi.ret0
		let nptr @ abi.s0, nlen @ abi.s1, names @ abi.s2, len @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			nptr = a0
			nlen = a1
			len = mem64[state + sapphire.ST_PKG_MANIFESTS]
			if len ~= 0 then
				len = mem64[len + sapphire.PM_LIMIT]
			end
			names = mem64[state + sapphire.ST_PKG_NAMES]
			res = 0
			if names ~= 0 then
				i = 0
				while i <s len do
					off = i
					off <<= 3
					a0 = mem64[names + off]
					a1 = nptr
					a2 = nlen
					invoke streq_n
					if res ~= 0 then
						a0 = mem64[state + sapphire.ST_PKG_PATHS]
						off = i
						off <<= 3
						res = mem64[a0 + off]
						break
					end
					i += 1
				end
			end
		end
		ret
	end

// ============================================================================
// Scoped Package Manifests & Transitive Dependency Resolution (#331)
// ============================================================================

contract pkg_prefix_match
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end
contract pkg_find_manifest_dir
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
contract pkg_ensure_manifest
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract pkg_root_manifest
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end
contract pkg_owning_manifest
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end
contract find_pkg_scoped
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract resolve_package_ref
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1536
	stack_net 0
end
contract pkg_cycle_diag
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end
contract pkg_load_children
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract pkg_load_manifest
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// pkg_prefix_match(arg0=dir_cstr, arg1=path_cstr) -> 1 if dir is a path-component prefix
pkg_prefix_match:
	do
		let dir @ abi.arg0, path @ abi.arg1, p @ abi.arg2, r @ abi.arg3, c @ abi.arg4, d @ abi.arg5
		let res @ abi.ret0
		p = dir
		r = path
		c:32 = mem8[p]
		if c:32 == '.' then
			d:32 = mem8[p + 1]
			if d:32 == 0 then
				c:32 = mem8[r]
				if c:32 == '/' then
					res = 0
					ret
				end
				if c:32 == '.' then
					c:32 = mem8[r + 1]
					if c:32 == '.' then
						c:32 = mem8[r + 2]
						if c:32 == 0 then
							res = 0
							ret
						end
						if c:32 == '/' then
							res = 0
							ret
						end
					end
				end
				res = 1
				ret
			end
		end
		while p ~= 0 do
			d:32 = mem8[p]
			if d:32 == 0 then
				c:32 = mem8[r]
				if c:32 == 0 then
					res = 1
					ret
				end
				if c:32 == '/' then
					res = 1
					ret
				end
				res = 0
				ret
			end
			c:32 = mem8[r]
			if c:32 ~= d:32 then
				res = 0
				ret
			end
			p += 1
			r += 1
		end
		res = 0
		ret
	end

align 4
// pkg_find_manifest_dir(arg0=canon_dir) -> manifest idx or -1
pkg_find_manifest_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dir @ abi.s0, tbl @ abi.s1, len @ abi.s2, i @ abi.s3, rec @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dir = a0
			tbl = mem64[state + sapphire.ST_PKG_MANIFESTS]
			len = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
			i = 0
			while i <s len do
				rec = sapphire.PM_SIZE
				rec *= i
				rec += tbl
				a0 = mem64[rec + sapphire.PM_DIR]
				a1 = dir
				invoke sys.streq
				if r0 ~= 0 then
					r0 = i
					goto .pfmd_ret
				end
				i += 1
			end
			r0 = -1
			.pfmd_ret:
		end
		ret
	end

align 4
// pkg_root_manifest() -> idx of root manifest (parent < 0) or -1
pkg_root_manifest:
	do
		let tbl @ abi.arg0, len @ abi.arg1, i @ abi.arg2, rec @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		tbl = mem64[state + sapphire.ST_PKG_MANIFESTS]
		len = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
		i = 0
		while i <s len do
			rec = sapphire.PM_SIZE
			rec *= i
			rec += tbl
			t0 = mem64[rec + sapphire.PM_PARENT]
			if t0 <s 0 then
				r0 = i
				goto .prm_ret
			end
			i += 1
		end
		r0 = -1
		.prm_ret:
		ret
	end

align 4
// pkg_ensure_manifest(arg0=canon_dir, arg1=manifest_path, arg2=parent_i64) -> idx
pkg_ensure_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dir @ abi.s0, mpath @ abi.s1, parent @ abi.s2, len @ abi.s3, cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tbl: u64, ncap: u64, src: u64, dst: u64, bytes: u64), align 16
			dir = a0
			mpath = a1
			parent = a2
			invoke pkg_find_manifest_dir
			if r0 >=s 0 then
				t0 = r0
				t1 = sapphire.PM_SIZE
				t0 *= t1
				t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
				t0 += t1
				t1 = mem64[t0 + sapphire.PM_PATH]
				if t1 == 0 then
					mem64[t0 + sapphire.PM_PATH] = mpath
				end
				goto .pem_ret
			end
			len = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
			cap = mem64[state + sapphire.ST_PKG_MANIFEST_CAP]
			if len >=u cap then
				if cap == 0 then
					cap = 8
				else
					cap <<= 1
				end
				mem64[stack + frame.ncap] = cap
				a0 = cap
				t1 = sapphire.PM_SIZE
				a0 *= t1
				invoke sys.alloc
				mem64[stack + frame.tbl] = r0
				t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
				mem64[stack + frame.src] = t1
				mem64[stack + frame.dst] = r0
				t0 = len
				t1 = sapphire.PM_SIZE
				t0 *= t1
				mem64[stack + frame.bytes] = t0
				while t0 ~= 0 do
					t1 = mem64[stack + frame.src]
					a0 = mem64[t1]
					t1 = mem64[stack + frame.dst]
					mem64[t1] = a0
					t0 = mem64[stack + frame.src]
					t0 += 8
					mem64[stack + frame.src] = t0
					t0 = mem64[stack + frame.dst]
					t0 += 8
					mem64[stack + frame.dst] = t0
					t0 = mem64[stack + frame.bytes]
					t0 -= 8
					mem64[stack + frame.bytes] = t0
				end
				t0 = mem64[stack + frame.tbl]
				mem64[state + sapphire.ST_PKG_MANIFESTS] = t0
				t0 = mem64[stack + frame.ncap]
				mem64[state + sapphire.ST_PKG_MANIFEST_CAP] = t0
			end
			t0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
			a0 = sapphire.PM_SIZE
			t1 = len
			t1 *= a0
			t0 += t1
			mem64[t0 + sapphire.PM_DIR] = dir
			mem64[t0 + sapphire.PM_PATH] = mpath
			t1 = 0
			mem64[t0 + sapphire.PM_SAPPHIRE] = t1
			mem64[t0 + sapphire.PM_HYDRO] = t1
			mem64[t0 + sapphire.PM_ENTRY] = t1
			mem64[t0 + sapphire.PM_PARENT] = parent
			mem64[t0 + sapphire.PM_STATE] = t1
			t1 = mem64[state + sapphire.ST_PKG_LEN]
			mem64[t0 + sapphire.PM_FIRST] = t1
			mem64[t0 + sapphire.PM_LIMIT] = t1
			t1 = len
			t1 += 1
			mem64[state + sapphire.ST_PKG_MANIFEST_LEN] = t1
			r0 = len
			.pem_ret:
		end
		ret
	end

align 4
// pkg_owning_manifest(arg0=canon_path) -> deepest manifest idx whose dir prefixes path, else root
pkg_owning_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, tbl @ abi.s1, len @ abi.s2, i @ abi.s3, rec @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(best: i64, best_len: u64, dlen: u64, dir: u64), align 16
			path = a0
			tbl = mem64[state + sapphire.ST_PKG_MANIFESTS]
			len = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
			t0 = -1
			mem64[stack + frame.best] = t0
			t0 = 0
			mem64[stack + frame.best_len] = t0
			if path ~= 0 then
				i = 0
				while i <s len do
					rec = sapphire.PM_SIZE
					rec *= i
					rec += tbl
					t1 = mem64[rec + sapphire.PM_DIR]
					mem64[stack + frame.dir] = t1
					a0 = t1
					a1 = path
					invoke pkg_prefix_match
					if r0 ~= 0 then
						a0 = mem64[stack + frame.dir]
						invoke sys.strlen
						mem64[stack + frame.dlen] = r0
						t0 = mem64[stack + frame.best_len]
						if r0 >=u t0 then
							mem64[stack + frame.best_len] = r0
							t0 = i
							mem64[stack + frame.best] = t0
						end
					end
					i += 1
				end
			end
			t0 = mem64[stack + frame.best]
			if t0 <s 0 then
				invoke pkg_root_manifest
				t0 = r0
			end
			r0 = t0
		end
		ret
	end

align 4
// find_pkg_scoped(arg0=name_ptr, arg1=name_len, arg2=cur_file) -> (dir_or_0, declaring_manifest_or_-1)
find_pkg_scoped:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let nptr @ abi.s0, nlen @ abi.s1, cfile @ abi.s2, i @ abi.s3, off @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(own: i64), align 16
			nptr = a0
			nlen = a1
			cfile = a2
			r0 = 0
			r1 = -1
			t0 = -1
			mem64[stack + frame.own] = t0
			if cfile ~= 0 then
				t0:32 = mem8[cfile]
				if t0:32 ~= 0 then
					t1 = 1
					if t0:32 == '-' then
						t0:32 = mem8[cfile + 1]
						if t0:32 == 0 then
							t1 = 0
						end
					end
					if t1 ~= 0 then
						a0 = cfile
						invoke sys.canon_path
						a0 := r0
						invoke pkg_owning_manifest
						mem64[stack + frame.own] = r0
					end
				end
			end
			t0 = mem64[stack + frame.own]
			if t0 <s 0 then
				invoke pkg_root_manifest
				mem64[stack + frame.own] = r0
			end
			t0 = mem64[stack + frame.own]
			if t0 >=s 0 then
				t1 = sapphire.PM_SIZE
				t1 *= t0
				t0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
				t1 += t0
				i = mem64[t1 + sapphire.PM_FIRST]
				cfile = mem64[t1 + sapphire.PM_LIMIT]
				while i <u cfile do
					off = i
					off <<= 3
					t0 = mem64[state + sapphire.ST_PKG_NAMES]
					a0 = mem64[t0 + off]
					a1 = nptr
					a2 = nlen
					invoke streq_n
					if r0 ~= 0 then
						t0 = mem64[state + sapphire.ST_PKG_PATHS]
						r0 = mem64[t0 + off]
						r1 = mem64[stack + frame.own]
						goto .fps_ret
					end
					i += 1
				end
			end
			r0 = 0
			r1 = -1
			.fps_ret:
		end
		ret
	end

align 4
// resolve_package_ref(arg0=cur_file, arg1=rel) -> (ret0=base_dir, ret1=sub_or_marker)
resolve_package_ref:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cur_file @ abi.s0, rel @ abi.s1, pkg_dir @ abi.s2, sub @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slash: u64, rel_len: u64, midx: i64, entry: u64, mpath: u64, pos: u64, cbuf: u8[1024]), align 16
			cur_file = a0
			rel = a1
			r0 = 0
			r1 = 0
			t0 = 0
			mem64[stack + frame.slash] = t0
			i = 0
			while i == i do
				t0:32 = mem8[rel + i]
				if t0:32 == 0 then
					break
				end
				if t0:32 == '/' then
					t0 = i
					mem64[stack + frame.slash] = t0
					break
				end
				i += 1
			end
			t0 = mem64[stack + frame.slash]
			if t0 ~= 0 then
				a0 = rel
				a1 = t0
				a2 = cur_file
				invoke find_pkg_scoped
				if r0 == 0 then
					r0 = 0
					r1 = 0
					goto .rpr_ret
				end
				pkg_dir = r0
				sub = rel
				t0 = mem64[stack + frame.slash]
				sub += t0
				sub += 1
				a0 = sub
				invoke has_dotdot
				if r0 ~= 0 then
					r0 = 0
					r1 = -1
					goto .rpr_ret
				end
				r0 = pkg_dir
				r1 = sub
				goto .rpr_ret
			end
			a0 = rel
			invoke sys.strlen
			mem64[stack + frame.rel_len] = r0
			a0 = rel
			a1 = mem64[stack + frame.rel_len]
			a2 = cur_file
			invoke find_pkg_scoped
			if r0 == 0 then
				r0 = 0
				r1 = 0
				goto .rpr_ret
			end
			pkg_dir = r0
			a0 = pkg_dir
			invoke sys.canon_path
			a0 := r0
			invoke pkg_find_manifest_dir
			mem64[stack + frame.midx] = r0
			t0 = 0
			mem64[stack + frame.entry] = t0
			mem64[stack + frame.mpath] = t0
			t0 = mem64[stack + frame.midx]
			if t0 >=s 0 then
				t1 = sapphire.PM_SIZE
				t0 *= t1
				t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
				t0 += t1
				t1 = mem64[t0 + sapphire.PM_ENTRY]
				if t1 == 0 then
					t1 = mem64[t0 + sapphire.PM_SAPPHIRE]
				end
				mem64[stack + frame.entry] = t1
				t1 = mem64[t0 + sapphire.PM_PATH]
				mem64[stack + frame.mpath] = t1
			else
				a0 = pkg_dir
				addr.near @a1, s_sapphire_toml
				invoke sys.path_join
				mem64[stack + frame.mpath] = r0
			end
			t0 = mem64[stack + frame.entry]
			if t0 == 0 then
				addr_stack @a0, frame.cbuf
				a1 = 0
				a2 = 1023
				addr.near @a3, pkg_e_noentry_1
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = rel
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				addr.near @a3, pkg_e_noentry_2
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = mem64[stack + frame.mpath]
				invoke sys.buf_append_cstr
				a0 = cur_file
				a1 = mem64[state + sapphire.ST_CUR_IMPORT_LINE]
				addr_stack @a2, frame.cbuf
				invoke sys.diag_err
				r0 = 0
				r1 = -2
				goto .rpr_ret
			end
			a0 = pkg_dir
			a1 = mem64[stack + frame.entry]
			invoke sys.path_join
			mem64[stack + frame.pos] = r0
			a0 := r0
			invoke sys.file_exists
			if r0 == 0 then
				addr_stack @a0, frame.cbuf
				a1 = 0
				a2 = 1023
				addr.near @a3, pkg_e_badentry_1
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = rel
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				addr.near @a3, pkg_e_badentry_2
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = mem64[stack + frame.entry]
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				addr.near @a3, pkg_e_badentry_3
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.cbuf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = mem64[stack + frame.mpath]
				invoke sys.buf_append_cstr
				a0 = cur_file
				a1 = mem64[state + sapphire.ST_CUR_IMPORT_LINE]
				addr_stack @a2, frame.cbuf
				invoke sys.diag_err
				r0 = 0
				r1 = -2
				goto .rpr_ret
			end
			r0 = pkg_dir
			r1 = mem64[stack + frame.entry]
			.rpr_ret:
		end
		ret
	end

align 4
// pkg_cycle_diag(arg0=manifest_idx) — report a manifest dependency cycle with manifest paths
pkg_cycle_diag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let midx @ abi.s0, tbl @ abi.s1, depth @ abi.s2, cur @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chain: u64, rec: u64, pos: u64, caller: i64, buf: u8[1024]), align 16
			midx = a0
			mem64[stack + frame.caller] = a1
			tbl = mem64[state + sapphire.ST_PKG_MANIFESTS]
			depth = 0
			cur = midx
			while cur >=s 0 do
				depth += 1
				t0 = sapphire.PM_SIZE
				t0 *= cur
				t0 += tbl
				cur = mem64[t0 + sapphire.PM_PARENT]
			end
			a0 = depth
			a0 <<= 3
			a0 += 8
			invoke sys.alloc
			mem64[stack + frame.chain] = r0
			cur = midx
			i = depth
			while i >s 0 do
				i -= 1
				t0 = i
				t0 <<= 3
				t1 = mem64[stack + frame.chain]
				mem64[t1 + t0] = cur
				t0 = sapphire.PM_SIZE
				t0 *= cur
				t0 += tbl
				cur = mem64[t0 + sapphire.PM_PARENT]
			end
			addr_stack @a0, frame.buf
			a1 = 0
			a2 = 1023
			addr.near @a3, pkg_e_cycle
			invoke sys.buf_append_cstr
			mem64[stack + frame.pos] = r0
			i = 0
			while i <s depth do
				t0 = i
				t0 <<= 3
				t1 = mem64[stack + frame.chain]
				t1 = mem64[t1 + t0]
				t0 = sapphire.PM_SIZE
				t0 *= t1
				t0 += tbl
				mem64[stack + frame.rec] = t0
				addr_stack @a0, frame.buf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = mem64[t0 + sapphire.PM_PATH]
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.buf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				addr.near @a3, pkg_e_arrow
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				i += 1
			end
			t0 = mem64[stack + frame.caller]
			if t0 >=s 0 then
				t1 = sapphire.PM_SIZE
				t1 *= t0
				t0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
				t1 += t0
				mem64[stack + frame.rec] = t1
				addr_stack @a0, frame.buf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = mem64[t1 + sapphire.PM_PATH]
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.buf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				addr.near @a3, pkg_e_arrow
				invoke sys.buf_append_cstr
				mem64[stack + frame.pos] = r0
			end
			t0 = sapphire.PM_SIZE
			t0 *= midx
			t0 += tbl
			mem64[stack + frame.rec] = t0
			addr_stack @a0, frame.buf
			a1 = mem64[stack + frame.pos]
			a2 = 1023
			a3 = mem64[t0 + sapphire.PM_PATH]
			invoke sys.buf_append_cstr
			t0 = mem64[stack + frame.rec]
			a0 = mem64[t0 + sapphire.PM_PATH]
			a1 = 1
			addr_stack @a2, frame.buf
			invoke sys.diag_err
		end
		ret
	end

align 4
// Each manifest appends a contiguous slice before descending into children.
// Keep indices, not pointers: recursion can grow both backing tables.
pkg_load_children:
	do
		let parent @ abi.s0, index @ abi.s1, limit @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			parent := a0
			t0 = sapphire.PM_SIZE
			t0 *= parent
			t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
			t0 += t1
			index = mem64[t0 + sapphire.PM_FIRST]
			limit = mem64[state + sapphire.ST_PKG_LEN]
			mem64[t0 + sapphire.PM_LIMIT] = limit
			while index <u limit do
				t0 = mem64[state + sapphire.ST_PKG_PATHS]
				a0 = mem64[t0 + index * 8]
				a1 := parent
				invoke pkg_load_manifest
				if result == 0 then
					goto .done
				end
				index += 1
			end
			result = 1
		.done:
		end
		ret
	end

align 4
// pkg_load_manifest(arg0=dir_cstr, arg1=parent_manifest_idx) -> 1 ok / 0 fail
pkg_load_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let dir @ abi.s0, parent @ abi.s1, canon @ abi.s2, mpath @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rec: u64, saved_m: u64, res: u64), align 16
			dir = a0
			parent = a1
			a0 = dir
			invoke sys.canon_path
			canon = r0
			a0 = canon
			addr.near @a1, s_sapphire_toml
			invoke sys.path_join
			mpath = r0
			a0 = canon
			invoke pkg_find_manifest_dir
			idx = r0
			if idx >=s 0 then
				t0 = sapphire.PM_SIZE
				t0 *= idx
				t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
				t0 += t1
				t1 = mem64[t0 + sapphire.PM_STATE]
				if t1 == sapphire.PM_ST_LOADED then
					r0 = 1
					goto .plm_ret
				end
				if t1 == sapphire.PM_ST_LOADING then
					if idx == parent then
						r0 = 1
						goto .plm_ret
					end
					a0 = idx
					a1 = parent
					invoke pkg_cycle_diag
					r0 = 0
					goto .plm_ret
				end
			end
			// Legacy directory mappings without a manifest do not open a new scope.
			a0 = mpath
			invoke sys.file_exists
			if r0 == 0 then
				r0 = 1
				goto .plm_ret
			end
			a0 = canon
			a1 = mpath
			a2 = parent
			invoke pkg_ensure_manifest
			idx = r0
			t0 = sapphire.PM_SIZE
			t0 *= idx
			t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
			t0 += t1
			mem64[stack + frame.rec] = t0
			a0 = mpath
			invoke sys.read_file
			if r0 == 0 then
				a0 = mpath
				a1 = 1
				addr.near @a2, err_manifest_read
				invoke sys.diag_err
				r0 = 0
				goto .plm_ret
			end
			a2 := r1
			a1 := r0
			t0 = mem64[stack + frame.rec]
			t1 = sapphire.PM_ST_LOADING
			mem64[t0 + sapphire.PM_STATE] = t1
			t1 = mem64[state + sapphire.ST_CUR_PKG_MANIFEST]
			mem64[stack + frame.saved_m] = t1
			mem64[state + sapphire.ST_CUR_PKG_MANIFEST] = idx
			a3 = canon
			a0 = mpath
			invoke parse_toml
			mem64[stack + frame.res] = r0
			t0 = mem64[stack + frame.saved_m]
			mem64[state + sapphire.ST_CUR_PKG_MANIFEST] = t0
			t0 = sapphire.PM_SIZE
			t0 *= idx
			t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
			t0 += t1
			mem64[stack + frame.rec] = t0
			t1 = mem64[stack + frame.res]
			if t1 == 0 then
				t1 = sapphire.PM_ST_NEW
				mem64[t0 + sapphire.PM_STATE] = t1
				r0 = 0
				goto .plm_ret
			end
			a0 = idx
			invoke pkg_load_children
			t0 = sapphire.PM_SIZE
			t0 *= idx
			t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
			t0 += t1
			t1 = sapphire.PM_ST_NEW
			if r0 ~= 0 then
				t1 = sapphire.PM_ST_LOADED
			end
			mem64[t0 + sapphire.PM_STATE] = t1
			.plm_ret:
		end
		ret
	end

// Diagnostic message fragments for package resolution
pkg_e_noentry_1:   byte "package '", 0
pkg_e_noentry_2:   byte "' has no sapphire entry in '", 0
pkg_e_badentry_1:  byte "package '", 0
pkg_e_badentry_2:  byte "' sapphire entry '", 0
pkg_e_badentry_3:  byte "' not found (declared in '", 0
pkg_e_cycle:       byte "package manifest dependency cycle: ", 0
pkg_e_arrow:       byte " -> ", 0

// ============================================================================
// TOML Lexing / Line-Parsing Helpers
// ============================================================================

// is_key_start(arg0=c) -> ret0=1 if [A-Za-z_], else 0
is_key_start:
	do
		let c @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		res:32 = c:32
		if res:32 >=u 256 then
			res = 0
			ret
		end
		addr.near @tbl, _toml_key_lut
		res = mem8[tbl + res]
		res:32 &= 1
		ret
	end

// is_key_char(arg0=c) -> ret0=1 if [A-Za-z0-9_-], else 0
is_key_char:
	do
		let c @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		res:32 = c:32
		if res:32 >=u 256 then
			res = 0
			ret
		end
		addr.near @tbl, _toml_key_lut
		res = mem8[tbl + res]
		res:32 &= 2
		res:32 >>= 1
		ret
	end

// skip_ws(arg0=ptr, arg1=end) -> ret0=ptr advanced past ' ' and '\t'
skip_ws:
	do
		let p @ abi.arg0, lim @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		while p <s lim do
			c = mem8[p]
			if c:32 == ' ' then
				p += 1
			elseif c:32 == 9 then
				p += 1
			else
				break
			end
		end
		res := p
		ret
	end

// check_eol_trailing(arg0=ptr, arg1=end) -> ret0=1 if only ws / # comment, else 0
check_eol_trailing:
	do
		let p @ abi.arg0, lim @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		while p <s lim do
			c = mem8[p]
			if c:32 == ' ' then
				p += 1
			elseif c:32 == 9 then
				p += 1
			elseif c:32 == '#' then
				res = 1
				ret
			else
				res = 0
				ret
			end
		end
		res = 1
		ret
	end

// parse_quoted_val(arg0=ptr, arg1=end) -> ret0=val_start (or 0), ret1=val_len (or err 1..6)
// Error codes when ret0 == 0:
//   1 = missing opening '"'
//   2 = unterminated '"'
//   3 = control char < 0x20
//   4 = empty string
//   5 = leading '/' (absolute path rejected)
//   6 = trailing non-comment tokens after closing '"'
parse_quoted_val:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let cur @ abi.s0, lim @ abi.s1, start @ abi.s2, c @ abi.t0
		let res0 @ abi.ret0, res1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			cur = a0
			lim = a1
			if cur >=s lim then
				res0 = 0
				res1 = 1
				goto .q_ret
			end
			c = mem8[cur]
			if c:32 ~= '"' then
				res0 = 0
				res1 = 1
				goto .q_ret
			end
			cur += 1
			start = cur
			// SWAR 8-byte scan for closing quote or control byte (<0x20), scalar tail
			a0 = lim
			a0 -= cur
			if a0 <s 16 then
				goto .q_scalar
			end
			a0 = cur
			a1 = lim
			invoke _toml_scan_str_swar
			cur = res0
			.q_scalar:
			while cur <s lim do
				c = mem8[cur]
				if c:32 == '"' then
					break
				end
				if c:32 <u 32 then
					res0 = 0
					res1 = 3
					goto .q_ret
				end
				cur += 1
			end
			if cur >=s lim then
				res0 = 0
				res1 = 2
				goto .q_ret
			end
			if cur == start then
				res0 = 0
				res1 = 4
				goto .q_ret
			end
			c = mem8[start]
			if c:32 == '/' then
				res0 = 0
				res1 = 5
				goto .q_ret
			end
			res1 = cur
			res1 -= start
			cur += 1
			while cur <s lim do
				c = mem8[cur]
				if c:32 == ' ' then
					cur += 1
				elseif c:32 == 9 then
					cur += 1
				elseif c:32 == '#' then
					break
				else
					res0 = 0
					res1 = 6
					goto .q_ret
				end
			end
			res0 = start
			.q_ret:
		end
		ret
	end

// ============================================================================
// Named Binary Targets Registry (ST_BIN_TBL / ST_BIN_LEN / ST_BIN_CAP)
// ============================================================================

// add_bin(arg0=name_cstr) -> ret0=BinTarget* (or 0 if duplicate)
add_bin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let name @ abi.s0, tbl @ abi.s1, len @ abi.s2, i @ abi.s3, cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			name = a0
			tbl = mem64[state + sapphire.ST_BIN_TBL]
			len = mem64[state + sapphire.ST_BIN_LEN]
			i = 0
			while i <s len do
				t0 = i
				t0 <<= 6
				t1 = i
				t1 <<= 4
				t0 += t1
				a0 = tbl
				a0 += t0
				a0 = mem64[a0 + BT_NAME]
				a1 = name
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 0
					goto .ab_ret
				end
				i += 1
			end

			cap = mem64[state + sapphire.ST_BIN_CAP]
			if len >=u cap then
				if cap == 0 then
					cap = 8
				else
					cap <<= 1
				end
				a0 = cap
				a0 <<= 6
				t1 = cap
				t1 <<= 4
				a0 += t1
				invoke sys.alloc
				a1 := r0
				// Copy old entries byte-for-byte
				t0 = len
				t0 <<= 6
				t1 = len
				t1 <<= 4
				t0 += t1
				i = 0
				while i <u t0 do
					t1 = mem64[tbl + i]
					mem64[a1 + i] = t1
					i += 8
				end
				tbl = a1
				mem64[state + sapphire.ST_BIN_TBL] = tbl
				mem64[state + sapphire.ST_BIN_CAP] = cap
			end

			t0 = len
			t0 <<= 6
			t1 = len
			t1 <<= 4
			t0 += t1
			a2 = tbl
			a2 += t0
			// Zero new BinTarget slot and set sentinel defaults (-1 for prune/sidecar)
			i = 0
			t1 = 0
			while i <u BT_SIZE do
				mem64[a2 + i] = t1
				i += 8
			end
			mem64[a2 + BT_NAME] = name
			t1 = -1
			mem64[a2 + BT_PRUNE] = t1
			mem64[a2 + BT_SIDECAR] = t1
			len += 1
			mem64[state + sapphire.ST_BIN_LEN] = len
			r0 = a2
			.ab_ret:
		end
		ret
	end

// find_bin(arg0=name_cstr) -> ret0=BinTarget* (or 0 if not found)
find_bin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let name @ abi.s0, tbl @ abi.s1, len @ abi.s2, i @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			name = a0
			tbl = mem64[state + sapphire.ST_BIN_TBL]
			len = mem64[state + sapphire.ST_BIN_LEN]
			r0 = 0
			if tbl ~= 0 then
				i = 0
				while i <s len do
					t0 = i
					t0 <<= 6
					t1 = i
					t1 <<= 4
					t0 += t1
					a0 = tbl
					a0 += t0
					a0 = mem64[a0 + BT_NAME]
					a1 = name
					invoke sys.streq
					if r0 ~= 0 then
						t0 = i
						t0 <<= 6
						t1 = i
						t1 <<= 4
						t0 += t1
						r0 = tbl
						r0 += t0
						break
					end
					i += 1
				end
			end
		end
		ret
	end

// get_bin_at(arg0=index) -> ret0=BinTarget* or 0
get_bin_at:
	do
		let idx @ abi.arg0, count @ abi.arg1, table @ abi.arg2, result @ abi.ret0
		count = mem64[state + sapphire.ST_BIN_LEN]
		if idx <u count then
			table = mem64[state + sapphire.ST_BIN_TBL]
			count = BT_SIZE
			idx *= count
			idx += table
			result := idx
		else
			result = 0
		end
		ret
	end

key_names:
	qword s_k_name - key_names, s_k_default - key_names, s_k_targets - key_names
	qword s_k_opt - key_names, s_k_prune - key_names, s_k_gpu - key_names
	qword s_k_include - key_names, s_k_profile - key_names, s_k_fail_only - key_names
	qword s_k_lint - key_names, s_k_fmt - key_names, s_k_pin_safe - key_names
	qword s_k_max_steps - key_names, s_k_hydro - key_names, s_k_unown - key_names
	qword s_k_sapphire - key_names, s_k_theme - key_names, s_k_fonts - key_names
	qword s_k_notes - key_names, s_k_entry - key_names, s_k_out - key_names
	qword s_k_sidecar - key_names, s_k_emit - key_names, 0

// key_bit(arg0=section, arg1=key, arg2=len) -> ret0=bit (0 for an unknown key)
key_bit:
	do
		let section @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let result @ abi.ret0, table @ abi.s0, index @ abi.s1, key @ abi.s2, len @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if section == SEC_IGNORE then
				result = 0
				goto .done
			end
			key = a1
			len = a2
			addr.near @table, key_names
			index = 0
			while index <s 23 do
				a0 = mem64[table + index * 8]
				if a0 == 0 then
					break
				end
				a0 += table
				a1 = key
				a2 = len
				invoke streq_n
				if result ~= 0 then
					result = 1
					result <<= index
					goto .done
				end
				index += 1
			end
			result = 0
			.done:
		end
		ret
	end

// duplicate_key(arg0=path, arg1=line, arg2=key, arg3=len)
duplicate_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		let path @ abi.s0, line @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			path = a0
			line = a1
			a0 = a2
			a1 = a3
			invoke sys.strndup
			a3 = result
			a0 = path
			a1 = line
			addr.near @a2, err_duplicate_key
			invoke _toml_diag_quote
		end
		ret
	end

contract _toml_diag_quote
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// _toml_diag_quote(arg0=path, arg1=line, arg2=prefix, arg3=value)
_toml_diag_quote:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		let path @ abi.s0, line @ abi.s1, prefix @ abi.s2, value @ abi.s3, pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u64), align 16
			path = a0
			line = a1
			prefix = a2
			value = a3
			a0 = prefix
			invoke sys.strlen
			pos = result
			a0 = value
			invoke sys.strlen
			a0 := result
			a0 += pos
			a0 += 2
			invoke sys.alloc
			mem64[stack + frame.buf] = result
			a0 := result
			a1 = 0
			a2 = -1
			a3 = prefix
			invoke sys.buf_append_cstr
			pos = result
			a0 = mem64[stack + frame.buf]
			a1 = pos
			a2 = -1
			a3 = value
			invoke sys.buf_append_cstr
			pos = result
			a0 = mem64[stack + frame.buf]
			a1 = pos
			a2 = -1
			addr.near @a3, s_quote
			invoke sys.buf_append_cstr
			a0 = path
			a1 = line
			a2 = mem64[stack + frame.buf]
			invoke sys.diag_err
		end
		ret
	end

// targets_overlap(arg0=csv, arg1=csv) -> ret0=1 if targets intersect (0 means any)
targets_overlap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let left @ abi.s0, right @ abi.s1, start @ abi.s2, endp @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			left = a0
			right = a1
			r0 = 1
			if left == 0 then
				goto .done
			end
			if right == 0 then
				goto .done
			end
			start = left
			endp = left
			while endp ~= 0 do
				t0 = mem8[endp]
				if t0 == ',' then
					goto .segment
				end
				if t0 == 0 then
					goto .segment
				end
				endp += 1
				continue
				.segment:
				a0 = right
				a1 = start
				a2 = endp
				invoke _toml_target_contains
				if r0 ~= 0 then
					goto .done
				end
				t0 = mem8[endp]
				if t0 == 0 then
					break
				end
				endp += 1
				start = endp
			end
			r0 = 0
			.done:
		end
		ret
	end

contract _toml_target_contains
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

_toml_target_contains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let list @ abi.s0, key @ abi.s1, endp @ abi.s2, start @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			list = a0
			key = a1
			endp = a2
			start = list
			cur = list
			while cur ~= 0 do
				t0 = mem8[cur]
				if t0 == ',' then
					goto .segment
				end
				if t0 == 0 then
					goto .segment
				end
				cur += 1
				continue
				.segment:
				a0 = cur
				a0 -= start
				a1 = endp
				a1 -= key
				if a0 == a1 then
					a2 = 0
					while a2 <u a0 do
						t0:32 = mem8[start + a2]
						a1:32 = mem8[key + a2]
						if t0:32 ~= a1:32 then
							break
						end
						a2 += 1
					end
					if a2 == a0 then
						r0 = 1
						goto .done
					end
				end
				t0 = mem8[cur]
				if t0 == 0 then
					break
				end
				cur += 1
				start = cur
			end
			r0 = 0
			.done:
		end
		ret
	end

// validate_root(arg0=path) -> ret0=1/0
validate_root:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, i @ abi.s1, j @ abi.s2, bin @ abi.s3, other @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(count: u64), align 16
			path = a0
			a0 = mem64[state + sapphire.ST_PROJ_DEFAULT]
			if a0 ~= 0 then
				invoke find_bin
				if r0 == 0 then
					a0 = path
					a1 = 1
					addr.near @a2, err_default
					a3 = mem64[state + sapphire.ST_PROJ_DEFAULT]
					invoke _toml_diag_quote
					r0 = 0
					goto .done
				end
			end
			i = 0
			while i >=s 0 do
				t0 = mem64[state + sapphire.ST_BIN_LEN]
				if i >=u t0 then
					break
				end
				a0 = i
				invoke get_bin_at
				bin = r0
				t0 = mem64[bin + BT_OUT]
				if t0 ~= 0 then
					j = i
					j += 1
					while j >=s 0 do
						t0 = mem64[state + sapphire.ST_BIN_LEN]
						if j >=u t0 then
							break
						end
						a0 = j
						invoke get_bin_at
						other = r0
						a0 = mem64[bin + BT_OUT]
						a1 = mem64[other + BT_OUT]
						if a1 ~= 0 then
							invoke sys.streq
							if r0 ~= 0 then
								a0 = mem64[bin + BT_TARGETS]
								a1 = mem64[other + BT_TARGETS]
								invoke targets_overlap
								if r0 ~= 0 then
									a0 = path
									a1 = 1
									addr.near @a2, err_collision
									a3 = mem64[bin + BT_OUT]
									invoke _toml_diag_quote
									r0 = 0
									goto .done
								end
							end
						end
						j += 1
					end
				end
				i += 1
			end
			r0 = 1
			.done:
		end
		ret
	end

// parse_str_val(arg0=p, arg1=eol) -> ret0=cstr_or_0 (strndup'd double-quoted string; rejects ctrl chars, unterm, trailing garbage)
parse_str_val:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let p @ abi.arg2, lane @ abi.t1
		let cur @ abi.s0, lim @ abi.s1, start @ abi.s2, slen @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cur = a0
			lim = a1
			r0 = 0
			if cur >=s lim then
				goto .psv_ret
			end
			t0:32 = mem8[cur]
			if t0:32 ~= '"' then
				goto .psv_ret
			end
			cur += 1
			start = cur
			// SWAR 8-byte scan for closing quote or control byte (<0x20), scalar tail
			a0 = lim
			a0 -= cur
			if a0 <s 16 then
				goto .sv_scalar
			end
			a0 = cur
			a1 = lim
			invoke _toml_scan_str_swar
			cur = r0
			.sv_scalar:
			while cur <s lim do
				t0:32 = mem8[cur]
				if t0:32 == '"' then
					break
				end
				if t0:32 <u 32 then
					r0 = 0
					goto .psv_ret
				end
				cur += 1
			end
			if cur >=s lim then
				r0 = 0
				goto .psv_ret
			end
			slen = cur
			slen -= start
			if slen == 0 then
				r0 = 0
				goto .psv_ret
			end
			cur += 1
			a0 = cur
			a1 = lim
			invoke check_eol_trailing
			if r0 == 0 then
				goto .psv_ret
			end
			a0 = start
			a1 = slen
			invoke sys.strndup
			.psv_ret:
		end
		ret
	end

// parse_bool_val(arg0=p, arg1=eol) -> ret0=0(false) | 1(true) | -1(error)
// Accepts bare true/false or quoted "true"/"false" followed by optional ws/#comment.
parse_bool_val:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let cur @ abi.s0, lim @ abi.s1, start @ abi.s2, blen @ abi.s3, quoted @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cur = a0
			lim = a1
			quoted = 0
			if cur >=s lim then
				r0 = -1
				goto .pbv_ret
			end
			t0:32 = mem8[cur]
			if t0:32 == '"' then
				quoted = 1
				cur += 1
			end
			start = cur
			while cur <s lim do
				t0:32 = mem8[cur]
				if quoted ~= 0 then
					if t0:32 == '"' then
						break
					end
				else
					if t0:32 == ' ' then
						break
					end
					if t0:32 == 9 then
						break
					end
					if t0:32 == '#' then
						break
					end
				end
				cur += 1
			end
			blen = cur
			blen -= start
			if quoted ~= 0 then
				if cur >=s lim then
					r0 = -1
					goto .pbv_ret
				end
				t0:32 = mem8[cur]
				if t0:32 ~= '"' then
					r0 = -1
					goto .pbv_ret
				end
				cur += 1
			end
			a0 = cur
			a1 = lim
			invoke check_eol_trailing
			if r0 == 0 then
				r0 = -1
				goto .pbv_ret
			end
			addr.near @a0, s_v_true
			a1 = start
			a2 = blen
			invoke streq_n
			if r0 ~= 0 then
				r0 = 1
				goto .pbv_ret
			end
			addr.near @a0, s_v_false
			a1 = start
			a2 = blen
			invoke streq_n
			if r0 ~= 0 then
				r0 = 0
				goto .pbv_ret
			end
			r0 = -1
			.pbv_ret:
		end
		ret
	end

// parse_u64_val(arg0=p, arg1=eol) -> (ret0=val, ret1=ok)
// Parses a positive decimal integer (1..0x7FFFFFFF, allowing '_' separators) followed by ws/#comment.
parse_u64_val:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let cur @ abi.s0, lim @ abi.s1, acc @ abi.s2, ndig @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cur = a0
			lim = a1
			acc = 0
			ndig = 0
			if cur >=s lim then
				r0 = 0
				r1 = 0
				goto .puv_ret
			end
			while cur <s lim do
				t0:32 = mem8[cur]
				if t0:32 == ' ' then
					break
				end
				if t0:32 == 9 then
					break
				end
				if t0:32 == '#' then
					break
				end
				if t0:32 == '_' then
					if ndig == 0 then
						r0 = 0
						r1 = 0
						goto .puv_ret
					end
					cur += 1
					continue
				end
				if t0:32 <u '0' then
					r0 = 0
					r1 = 0
					goto .puv_ret
				end
				if t0:32 >u '9' then
					r0 = 0
					r1 = 0
					goto .puv_ret
				end
				t0 -= '0'
				t1 = acc
				t1 <<= 2
				t1 += acc
				t1 <<= 1
				t1 += t0
				movi @t0, 0x7FFFFFFF
				if t1 >u t0 then
					r0 = 0
					r1 = 0
					goto .puv_ret
				end
				acc = t1
				ndig += 1
				cur += 1
			end
			if ndig == 0 then
				r0 = 0
				r1 = 0
				goto .puv_ret
			end
			if acc == 0 then
				r0 = 0
				r1 = 0
				goto .puv_ret
			end
			a0 = cur
			a1 = lim
			invoke check_eol_trailing
			if r0 == 0 then
				r0 = 0
				r1 = 0
				goto .puv_ret
			end
			r0 = acc
			r1 = 1
			.puv_ret:
		end
		ret
	end

// parse_str_or_array_val(arg0=p, arg1=eol) -> ret0=csv_cstr_or_0
// Accepts either "a,b" or ["a", "b"] on one line, normalized to comma-separated cstr.
parse_str_or_array_val:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, olen @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cur = a0
			lim = a1
			if cur >=s lim then
				r0 = 0
				goto .psa_ret
			end
			t0:32 = mem8[cur]
			if t0:32 == '"' then
				a0 = cur
				a1 = lim
				invoke parse_str_val
				goto .psa_ret
			end
			if t0:32 ~= '[' then
				r0 = 0
				goto .psa_ret
			end
			// Output buffer cannot exceed (lim - cur) + 1 bytes
			a0 = lim
			a0 -= cur
			a0 += 2
			invoke sys.alloc
			out = r0
			olen = 0
			count = 0
			cur += 1
			.psa_lp:
			a0 = cur
			a1 = lim
			invoke skip_ws
			cur = r0
			if cur >=s lim then
				r0 = 0
				goto .psa_ret
			end
			t0:32 = mem8[cur]
			if t0:32 == ']' then
				if count == 0 then
					r0 = 0
					goto .psa_ret
				end
				cur += 1
				a0 = cur
				a1 = lim
				invoke check_eol_trailing
				if r0 == 0 then
					goto .psa_ret
				end
				t0 = 0
				mem8[out + olen] = t0:32
				r0 = out
				goto .psa_ret
			end
			if t0:32 ~= '"' then
				r0 = 0
				goto .psa_ret
			end
			if count ~= 0 then
				t0 = ','
				mem8[out + olen] = t0:32
				olen += 1
			end
			cur += 1
			t1 = 0
			// SWAR run scan + bulk copy for long array strings, scalar tail
			a0 = lim
			a0 -= cur
			if a0 <s 16 then
				goto .psa_scalar
			end
			a0 = cur
			a1 = lim
			invoke _toml_scan_str_swar
			t1 = 0
			a3 = r0
			a4 = a3
			a4 -= cur
			a1 = out
			a1 += olen
			a2 = cur
			a0 = a4
			while a0 >=u 8 do
				t0 = mem64[a2]
				mem64[a1] = t0
				a2 += 8
				a1 += 8
				a0 -= 8
			end
			while a0 ~= 0 do
				t0 = mem8[a2]
				mem8[a1] = t0
				a2 += 1
				a1 += 1
				a0 -= 1
			end
			cur = a3
			olen += a4
			t1 += a4
			.psa_scalar:
			while cur <s lim do
				t0:32 = mem8[cur]
				if t0:32 == '"' then
					break
				end
				if t0:32 <u 32 then
					r0 = 0
					goto .psa_ret
				end
				mem8[out + olen] = t0:32
				olen += 1
				t1 += 1
				cur += 1
			end
			if cur >=s lim then
				r0 = 0
				goto .psa_ret
			end
			if t1 == 0 then
				r0 = 0
				goto .psa_ret
			end
			cur += 1
			count += 1
			a0 = cur
			a1 = lim
			invoke skip_ws
			cur = r0
			if cur >=s lim then
				r0 = 0
				goto .psa_ret
			end
			t0:32 = mem8[cur]
			if t0:32 == ',' then
				cur += 1
				goto .psa_lp
			end
			if t0:32 == ']' then
				goto .psa_lp
			end
			r0 = 0
			.psa_ret:
		end
		ret
	end

// apply_include_csv(arg0=csv_cstr) — splits comma-separated include dirs, joins with ST_PROJ_ROOT, adds to inc_dirs
apply_include_csv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let p @ abi.s0, seg @ abi.s1, slen @ abi.s2, root @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			p = a0
			if p == 0 then
				goto .aic_ret
			end
			root = mem64[state + sapphire.ST_PROJ_ROOT]
			if root == 0 then
				addr.near @root, s_dot
			end
			.aic_next:
			// Skip leading spaces/tabs/commas
			repeat
				t0:32 = mem8[p]
				if t0:32 == ' ' then
					p += 1
				elseif t0:32 == 9 then
					p += 1
				elseif t0:32 == ',' then
					p += 1
				else
					break
				end
			until t0:32 == 0
			if t0:32 == 0 then
				goto .aic_ret
			end
			seg = p
			slen = 0
			repeat
				t0:32 = mem8[p]
				if t0:32 == 0 then
					break
				end
				if t0:32 == ',' then
					break
				end
				p += 1
				slen += 1
			until t0:32 == 0
			// Trim trailing spaces/tabs
			while slen >s 0 do
				a0 = seg
				a0 += slen
				t0:32 = mem8[a0 - 1]
				if t0:32 == ' ' then
					slen -= 1
				elseif t0:32 == 9 then
					slen -= 1
				else
					break
				end
			end
			if slen >s 0 then
				a0 = seg
				a1 = slen
				invoke sys.strndup
				a1 := r0
				a0 = root
				invoke sys.path_join
				a0 := r0
				invoke sys.path_normalize
				a0 := r0
				invoke core_decl.add_inc_dir
			end
			t0:32 = mem8[p]
			if t0:32 == ',' then
				p += 1
				goto .aic_next
			end
			.aic_ret:
		end
		ret
	end

// ============================================================================
// TOML Section & Key-Value Parsers
// ============================================================================

// parse_section_line(arg0=p, arg1=eol, arg2=seen_mask, arg3=path, arg4=line_no, arg5=ctx) -> ret0=SEC_* (or 0), ret1=BinTarget*_or_0
parse_section_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let c @ abi.t0, t1 @ abi.t1, res @ abi.ret0, res1 @ abi.ret1
		let p @ abi.s0, eol @ abi.s1, nstart @ abi.s2, nlen @ abi.s3, seen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, lno: u64, sec_id: u64, dep: u64), align 16
			p = a0
			eol = a1
			seen = a2
			mem64[stack + frame.path] = a3
			mem64[stack + frame.lno] = a4
			c = 0
			mem64[a5 + TomlCtx.seen_mask] = c
			t1 = mem64[state + sapphire.ST_CUR_PKG_MANIFEST]
			a5 = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
			if t1 >=s a5 then
				goto .psl_dep_done
			end
			if t1 <s 0 then
				goto .psl_dep_done
			end
			a5 = sapphire.PM_SIZE
			a5 *= t1
			t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
			a5 += t1
			t1 = mem64[a5 + sapphire.PM_PARENT]
			if t1 >=s 0 then
				c = 1
			end
			.psl_dep_done:
			mem64[stack + frame.dep] = c

			p += 1
			a0 = p
			a1 = eol
			invoke skip_ws
			p = res
			nstart = p
			while p <s eol do
				c = mem8[p]
				if c:32 == ']' then
					break
				end
				if c:32 == ' ' then
					break
				end
				if c:32 == 9 then
					break
				end
				p += 1
			end
			nlen = p
			nlen -= nstart

			a0 = p
			a1 = eol
			invoke skip_ws
			p = res

			if p >=s eol then
				a0 = mem64[stack + frame.path]
				a1 = mem64[stack + frame.lno]
				addr.near @a2, err_sec_unterm
				invoke sys.diag_err
				res = 0
				res1 = 0
				goto .psl_ret
			end
			c = mem8[p]
			if c:32 ~= ']' then
				a0 = mem64[stack + frame.path]
				a1 = mem64[stack + frame.lno]
				addr.near @a2, err_sec_unterm
				invoke sys.diag_err
				res = 0
				res1 = 0
				goto .psl_ret
			end
			p += 1
			a0 = p
			a1 = eol
			invoke check_eol_trailing
			if res == 0 then
				a0 = mem64[stack + frame.path]
				a1 = mem64[stack + frame.lno]
				addr.near @a2, err_sec_trail
				invoke sys.diag_err
				res = 0
				res1 = 0
				goto .psl_ret
			end

			// Match singleton sections: packages, project, check, tools, defogger
			t1 = 0
			addr.near @a0, s_packages
			a1 = nstart
			a2 = nlen
			invoke streq_n
			if res ~= 0 then
				t1 = SEC_PACKAGES
				goto .psl_singleton
			end
			addr.near @a0, s_package
			a1 = nstart
			a2 = nlen
			invoke streq_n
			if res ~= 0 then
				t1 = SEC_PACKAGE
				goto .psl_singleton
			end
			addr.near @a0, s_project
			a1 = nstart
			a2 = nlen
			invoke streq_n
			if res ~= 0 then
				t1 = SEC_PROJECT
				a5 = mem64[stack + frame.dep]
				if a5 ~= 0 then
					t1 = SEC_IGNORE
					res = t1
					res1 = 0
					goto .psl_ret
				end
				goto .psl_singleton
			end
			addr.near @a0, s_check
			a1 = nstart
			a2 = nlen
			invoke streq_n
			if res ~= 0 then
				t1 = SEC_CHECK
				a5 = mem64[stack + frame.dep]
				if a5 ~= 0 then
					t1 = SEC_IGNORE
					res = t1
					res1 = 0
					goto .psl_ret
				end
				goto .psl_singleton
			end
			addr.near @a0, s_tools
			a1 = nstart
			a2 = nlen
			invoke streq_n
			if res ~= 0 then
				t1 = SEC_TOOLS
				a5 = mem64[stack + frame.dep]
				if a5 ~= 0 then
					t1 = SEC_IGNORE
					res = t1
					res1 = 0
					goto .psl_ret
				end
				goto .psl_singleton
			end
			addr.near @a0, s_defogger
			a1 = nstart
			a2 = nlen
			invoke streq_n
			if res ~= 0 then
				t1 = SEC_DEFOGGER
				a5 = mem64[stack + frame.dep]
				if a5 ~= 0 then
					t1 = SEC_IGNORE
					res = t1
					res1 = 0
					goto .psl_ret
				end
				goto .psl_singleton
			end

			// Check [bin.<name>]
			if nlen >s 4 then
				c:32 = mem8[nstart]
				if c:32 == 'b' then
					c:32 = mem8[nstart + 1]
					if c:32 == 'i' then
						c:32 = mem8[nstart + 2]
						if c:32 == 'n' then
							c:32 = mem8[nstart + 3]
							if c:32 == '.' then
								p = nstart
								p += 4
								eol = nstart
								eol += nlen
								addr.near @a4, _toml_key_lut
								a0 = mem8[p]
								a1 = mem8[a4 + a0]
								a1:32 &= 1
								if a1:32 == 0 then
									a0 = mem64[stack + frame.path]
									a1 = mem64[stack + frame.lno]
									addr.near @a2, err_bin_name
									invoke sys.diag_err
									res = 0
									res1 = 0
									goto .psl_ret
								end
								p += 1
								while p <s eol do
									a0 = mem8[p]
									a1 = mem8[a4 + a0]
									a1:32 &= 2
									if a1:32 == 0 then
										a0 = mem64[stack + frame.path]
										a1 = mem64[stack + frame.lno]
										addr.near @a2, err_bin_name
										invoke sys.diag_err
										res = 0
										res1 = 0
										goto .psl_ret
									end
									p += 1
								end
								a5 = mem64[stack + frame.dep]
								if a5 ~= 0 then
									res = SEC_BIN
									t1 = -1
									res1 = t1
									goto .psl_ret
								end
								a0 = nstart
								a0 += 4
								a1 = nlen
								a1 -= 4
								invoke sys.strndup
								a0 := res
								invoke add_bin
								if res == 0 then
									a0 = mem64[stack + frame.path]
									a1 = mem64[stack + frame.lno]
									addr.near @a2, err_bin_dup
									invoke sys.diag_err
									res = 0
									res1 = 0
									goto .psl_ret
								end
								res1 := res
								res = SEC_BIN
								goto .psl_ret
							end
						end
					end
				end
			end

			a0 = mem64[stack + frame.path]
			a1 = mem64[stack + frame.lno]
			addr.near @a2, err_sec_unknown
			invoke sys.diag_err
			res = 0
			res1 = 0
			goto .psl_ret

			.psl_singleton:
			mem64[stack + frame.sec_id] = t1
			c = 0
			match t1
				when SEC_PACKAGES then
					c = 2
				when SEC_PROJECT then
					c = 4
				when SEC_CHECK then
					c = 8
				when SEC_TOOLS then
					c = 16
				when SEC_DEFOGGER then
					c = 32
				when SEC_PACKAGE then
					c = 64
			end
			c &= seen
			if c ~= 0 then
				a0 = mem64[stack + frame.path]
				a1 = mem64[stack + frame.lno]
				addr.near @a2, err_sec_dup
				invoke sys.diag_err
				res = 0
				res1 = 0
				goto .psl_ret
			end
			res = mem64[stack + frame.sec_id]
			res1 = 0
			.psl_ret:
		end
		ret
	end

// parse_kv_line(arg0=p, arg1=eol, arg2=path, arg3=line_no, arg4=base_dir) -> ret0=1/0
parse_kv_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let res0 @ abi.ret0, res1 @ abi.ret1
		let p @ abi.s0, eol @ abi.s1, kstart @ abi.s2, klen @ abi.s3, vstart @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, lno: u64, bdir: u64, vlen: u64), align 16
			p = a0
			eol = a1
			mem64[stack + frame.path] = a2
			mem64[stack + frame.lno] = a3
			mem64[stack + frame.bdir] = a4

			kstart = p
			addr.near @a3, _toml_key_lut
			a0 = mem8[p]
			a1 = mem8[a3 + a0]
			a1:32 &= 1
			if a1:32 == 0 then
				a0 = mem64[stack + frame.path]
				a1 = mem64[stack + frame.lno]
				addr.near @a2, err_key_invalid
				invoke sys.diag_err
				res0 = 0
			else
				p += 1
				while p <s eol do
					a0 = mem8[p]
					a1 = mem8[a3 + a0]
					a1:32 &= 2
					if a1:32 == 0 then
						break
					end
					p += 1
				end
				klen = p
				klen -= kstart

				addr.near @a0, s_std
				a1 = kstart
				a2 = klen
				invoke streq_n
				if res0 ~= 0 then
					a0 = mem64[stack + frame.path]
					a1 = mem64[stack + frame.lno]
					addr.near @a2, err_key_reserved
					invoke sys.diag_err
					res0 = 0
				else
					a0 = p
					a1 = eol
					invoke skip_ws
					p = res0
					a0 = 0
					if p <s eol then
						a0 = mem8[p]
					end
					if a0:32 ~= '=' then
						a0 = mem64[stack + frame.path]
						a1 = mem64[stack + frame.lno]
						addr.near @a2, err_need_eq
						invoke sys.diag_err
						res0 = 0
					else
						p += 1
						a0 = p
						a1 = eol
						invoke skip_ws
						a0 := res0
						a1 = eol
						invoke parse_quoted_val
						vstart = res0
						mem64[stack + frame.vlen] = res1
						if vstart == 0 then
							a3 = mem64[stack + frame.vlen]
							if a3 == 1 then
								addr.near @a2, err_val_quote
							elseif a3 == 2 then
								addr.near @a2, err_val_unterm
							elseif a3 == 3 then
								addr.near @a2, err_val_ctrl
							elseif a3 == 4 then
								addr.near @a2, err_val_empty
							elseif a3 == 5 then
								addr.near @a2, err_val_abs
							else
								addr.near @a2, err_val_trail
							end
							a0 = mem64[stack + frame.path]
							a1 = mem64[stack + frame.lno]
							invoke sys.diag_err
							res0 = 0
						else
							a0 = kstart
							a1 = klen
							invoke sys.strndup
							kstart = res0

							a0 = vstart
							a1 = mem64[stack + frame.vlen]
							invoke sys.strndup
							a1 := res0
							a0 = mem64[stack + frame.bdir]
							invoke sys.path_join
							a0 := res0
							invoke sys.path_normalize
							a1 := res0
							a0 = kstart
							invoke add_pkg
							if res0 == 0 then
								a0 = mem64[stack + frame.path]
								a1 = mem64[stack + frame.lno]
								addr.near @a2, err_pkg_add
								invoke sys.diag_err
								res0 = 0
							else
								res0 = 1
							end
						end
					end
				end
			end
		end
		ret
	end

// parse_v2_kv(arg0=p, arg1=eol, arg2=TomlCtx*) -> ret0=1/0
parse_v2_kv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, eol @ abi.s1, kstart @ abi.s2, klen @ abi.s3, ctx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_s: u64, bit: u64), align 16
			p = a0
			eol = a1
			ctx = a2

			kstart = p
			addr.near @t1, _toml_key_lut
			a0 = mem8[p]
			a1 = mem8[t1 + a0]
			a1:32 &= 1
			if a1:32 == 0 then
				addr.near @a2, err_key_invalid
				goto .v2_err
			end
			p += 1
			while p <s eol do
				a0 = mem8[p]
				a1 = mem8[t1 + a0]
				a1:32 &= 2
				if a1:32 == 0 then
					break
				end
				p += 1
			end
			klen = p
			klen -= kstart

			a0 = mem64[ctx + TomlCtx.sec_id]
			a1 = kstart
			a2 = klen
			invoke key_bit
			if r0 ~= 0 then
				t0 = mem64[ctx + TomlCtx.seen_mask]
				t1 = t0
				t1 &= r0
				if t1 ~= 0 then
					a0 = mem64[ctx + TomlCtx.path]
					a1 = mem64[ctx + TomlCtx.lno]
					a2 = kstart
					a3 = klen
					invoke duplicate_key
					r0 = 0
					goto .v2_ret
				end
				t0 |= r0
				mem64[ctx + TomlCtx.seen_mask] = t0
			end

			a0 = p
			a1 = eol
			invoke skip_ws
			p = r0
			a0 = 0
			if p <s eol then
				a0 = mem8[p]
			end
			if a0:32 ~= '=' then
				addr.near @a2, err_need_eq
				goto .v2_err
			end
			p += 1
			a0 = p
			a1 = eol
			invoke skip_ws
			p = r0

			t0 = mem64[ctx + TomlCtx.sec_id]
			match t0
				when SEC_PACKAGE then
					// [package] entry|sapphire|hydro = "<entry file relative to package dir>"
					addr.near @a0, s_k_sapphire
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						t0 = 0
						mem64[stack + frame.bit] = t0
					else
						addr.near @a0, s_k_hydro
						a1 = kstart
						a2 = klen
						invoke streq_n
						if r0 ~= 0 then
							t0 = 1
							mem64[stack + frame.bit] = t0
						else
							addr.near @a0, s_k_entry
							a1 = kstart
							a2 = klen
							invoke streq_n
							if r0 == 0 then
								addr.near @a2, err_key_unknown
								goto .v2_err
							end
							t0 = 2
							mem64[stack + frame.bit] = t0
						end
					end
					a0 = p
					a1 = eol
					invoke parse_quoted_val
					if r0 == 0 then
						t0 = r1
						if t0 == 1 then
							addr.near @a2, err_val_quote
						elseif t0 == 2 then
							addr.near @a2, err_val_unterm
						elseif t0 == 3 then
							addr.near @a2, err_val_ctrl
						elseif t0 == 4 then
							addr.near @a2, err_val_empty
						elseif t0 == 5 then
							addr.near @a2, err_val_abs
						else
							addr.near @a2, err_val_trail
						end
						goto .v2_err
					end
					a0 := r0
					a1 := r1
					invoke sys.strndup
					mem64[stack + frame.tmp_s] = r0
					a0 := r0
					invoke has_dotdot
					if r0 ~= 0 then
						addr.near @a2, err_entry_escape
						goto .v2_err
					end
					t0 = mem64[state + sapphire.ST_CUR_PKG_MANIFEST]
					t1 = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
					if t0 >=u t1 then
						addr.near @a2, err_key_unknown
						goto .v2_err
					end
					t1 = sapphire.PM_SIZE
					t1 *= t0
					t0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
					t1 += t0
					t0 = mem64[stack + frame.bit]
					if t0 == 2 then
						t0 = mem64[t1 + sapphire.PM_SAPPHIRE]
						if t0 ~= 0 then
							addr.near @a2, err_entry_mixed
							goto .v2_err
						end
						t0 = mem64[t1 + sapphire.PM_HYDRO]
						if t0 ~= 0 then
							addr.near @a2, err_entry_mixed
							goto .v2_err
						end
						t0 = mem64[stack + frame.tmp_s]
						mem64[t1 + sapphire.PM_ENTRY] = t0
					else
						t0 = mem64[t1 + sapphire.PM_ENTRY]
						if t0 ~= 0 then
							addr.near @a2, err_entry_mixed
							goto .v2_err
						end
						t0 = mem64[stack + frame.bit]
						if t0 == 0 then
							t0 = mem64[stack + frame.tmp_s]
							mem64[t1 + sapphire.PM_SAPPHIRE] = t0
						else
							t0 = mem64[stack + frame.tmp_s]
							mem64[t1 + sapphire.PM_HYDRO] = t0
						end
					end
					r0 = 1
					goto .v2_ret

				when SEC_PROJECT then
					addr.near @a0, s_k_default
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						mem64[state + sapphire.ST_PROJ_DEFAULT] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_name
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						mem64[state + sapphire.ST_PROJ_NAME] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_targets
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_or_array_val
						if r0 == 0 then
							addr.near @a2, err_val_arr
							goto .v2_err
						end
						mem64[state + sapphire.ST_PROJ_TARGETS] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_opt
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						mem64[stack + frame.tmp_s] = r0
						a0 := r0
						addr.near @a1, s_v_none
						invoke sys.streq
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_s]
							addr.near @a1, s_v_safe
							invoke sys.streq
						end
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_s]
							addr.near @a1, s_v_max
							invoke sys.streq
						end
						if r0 == 0 then
							addr.near @a2, err_val_enum
							goto .v2_err
						end
						t0 = mem64[stack + frame.tmp_s]
						mem64[state + sapphire.ST_PROJ_OPT] = t0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_prune
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_bool_val
						if r0 <s 0 then
							addr.near @a2, err_val_bool
							goto .v2_err
						end
						r0 += 1
						mem64[state + sapphire.ST_PROJ_PRUNE] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_gpu
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						mem64[state + sapphire.ST_PROJ_GPU] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_include
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_or_array_val
						if r0 == 0 then
							addr.near @a2, err_val_arr
							goto .v2_err
						end
						mem64[state + sapphire.ST_PROJ_INCLUDE] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a2, err_key_unknown
					goto .v2_err

				when SEC_CHECK then
					addr.near @a0, s_k_profile
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						mem64[stack + frame.tmp_s] = r0
						a0 := r0
						addr.near @a1, s_v_fast
						invoke sys.streq
						if r0 ~= 0 then
							t0 = CHK_PROF_FAST
							mem64[state + sapphire.ST_CHK_PROFILE] = t0
							r0 = 1
							goto .v2_ret
						end
						a0 = mem64[stack + frame.tmp_s]
						addr.near @a1, s_v_strict
						invoke sys.streq
						if r0 ~= 0 then
							t0 = CHK_PROF_STRICT
							mem64[state + sapphire.ST_CHK_PROFILE] = t0
							r0 = 1
							goto .v2_ret
						end
						a0 = mem64[stack + frame.tmp_s]
						addr.near @a1, s_v_stdlib
						invoke sys.streq
						if r0 ~= 0 then
							t0 = CHK_PROF_STDLIB
							mem64[state + sapphire.ST_CHK_PROFILE] = t0
							r0 = 1
							goto .v2_ret
						end
						a0 = mem64[stack + frame.tmp_s]
						addr.near @a1, s_v_verified
						invoke sys.streq
						if r0 ~= 0 then
							t0 = CHK_PROF_VERIFIED
							mem64[state + sapphire.ST_CHK_PROFILE] = t0
							r0 = 1
							goto .v2_ret
						end
						addr.near @a2, err_val_enum
						goto .v2_err
					end
					addr.near @a0, s_k_max_steps
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_u64_val
						if r1 == 0 then
							addr.near @a2, err_val_int
							goto .v2_err
						end
						mem64[state + sapphire.ST_CHK_MAX_STEPS] = r0
						r0 = 1
						goto .v2_ret
					end
					t1 = 0
					addr.near @a0, s_k_fail_only
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						t1 = CHKF_FAILURES_ONLY
					end
					if t1 == 0 then
						addr.near @a0, s_k_lint
						a1 = kstart
						a2 = klen
						invoke streq_n
						if r0 ~= 0 then
							t1 = CHKF_LINT
						end
					end
					if t1 == 0 then
						addr.near @a0, s_k_fmt
						a1 = kstart
						a2 = klen
						invoke streq_n
						if r0 ~= 0 then
							t1 = CHKF_FMT
						end
					end
					if t1 == 0 then
						addr.near @a0, s_k_pin_safe
						a1 = kstart
						a2 = klen
						invoke streq_n
						if r0 ~= 0 then
							t1 = CHKF_PIN_SAFE
						end
					end
					if t1 == 0 then
						addr.near @a2, err_key_unknown
						goto .v2_err
					end
					mem64[stack + frame.bit] = t1
					a0 = p
					a1 = eol
					invoke parse_bool_val
					if r0 <s 0 then
						addr.near @a2, err_val_bool
						goto .v2_err
					end
					t1 = mem64[stack + frame.bit]
					t0 = mem64[state + sapphire.ST_CHK_FLAGS_SET]
					t0 |= t1
					mem64[state + sapphire.ST_CHK_FLAGS_SET] = t0
					t0 = mem64[state + sapphire.ST_CHK_FLAGS_VAL]
					if r0 ~= 0 then
						t0 |= t1
					else
						t1 = ~t1
						t0 &= t1
					end
					mem64[state + sapphire.ST_CHK_FLAGS_VAL] = t0
					r0 = 1
					goto .v2_ret

				when SEC_TOOLS then
					addr.near @a0, s_k_hydro
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.bit] = t0
					else
						t0 = 0
						mem64[stack + frame.bit] = t0
						addr.near @a0, s_k_unown
						a1 = kstart
						a2 = klen
						invoke streq_n
						if r0 ~= 0 then
							t0 = 2
							mem64[stack + frame.bit] = t0
						end
					end
					if r0 == 0 then
						addr.near @a0, s_k_sapphire
						a1 = kstart
						a2 = klen
						invoke streq_n
					end
					if r0 == 0 then
						addr.near @a2, err_key_unknown
						goto .v2_err
					end
					a0 = p
					a1 = eol
					invoke parse_str_val
					if r0 == 0 then
						addr.near @a2, err_val_quote
						goto .v2_err
					end
					t0 = mem64[stack + frame.bit]
					if t0 == 1 then
						t1:32 = mem8[r0]
						if t1:32 ~= '/' then
							a1 := r0
							a0 = mem64[ctx + TomlCtx.bdir]
							if a0 ~= 0 then
								invoke sys.path_join
								a0 := r0
								invoke sys.path_normalize
							else
								r0 := a1
							end
						end
						mem64[state + sapphire.ST_TOOLS_HYDRO] = r0
					elseif t0 == 2 then
						t1:32 = mem8[r0]
						if t1:32 ~= '/' then
							a1 := r0
							a0 = mem64[ctx + TomlCtx.bdir]
							if a0 ~= 0 then
								invoke sys.path_join
								a0 := r0
								invoke sys.path_normalize
							else
								r0 := a1
							end
						end
						mem64[state + sapphire.ST_TOOLS_UNOWN] = r0
					end
					r0 = 1
					goto .v2_ret

				when SEC_DEFOGGER then
					addr.near @a0, s_k_theme
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 == 0 then
						addr.near @a0, s_k_fonts
						a1 = kstart
						a2 = klen
						invoke streq_n
					end
					if r0 == 0 then
						addr.near @a0, s_k_notes
						a1 = kstart
						a2 = klen
						invoke streq_n
					end
					if r0 == 0 then
						addr.near @a2, err_key_unknown
						goto .v2_err
					end
					a0 = p
					a1 = eol
					invoke parse_str_val
					if r0 == 0 then
						addr.near @a2, err_val_quote
						goto .v2_err
					end
					r0 = 1
					goto .v2_ret

				else
									// SEC_BIN
						t0 = mem64[ctx + TomlCtx.cur_bin]
						if t0 <s 0 then
							r0 = 1
							goto .v2_ret
						end
						addr.near @a0, s_k_entry
						a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						a1 := r0
						a0 = mem64[ctx + TomlCtx.bdir]
						invoke sys.path_join
						a0 := r0
						invoke sys.path_normalize
						t0 = mem64[ctx + TomlCtx.cur_bin]
						mem64[t0 + BT_ENTRY] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_out
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						a1 := r0
						a0 = mem64[ctx + TomlCtx.bdir]
						invoke sys.path_join
						a0 := r0
						invoke sys.path_normalize
						t0 = mem64[ctx + TomlCtx.cur_bin]
						mem64[t0 + BT_OUT] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_targets
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_or_array_val
						if r0 == 0 then
							addr.near @a2, err_val_arr
							goto .v2_err
						end
						t0 = mem64[ctx + TomlCtx.cur_bin]
						mem64[t0 + BT_TARGETS] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_opt
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						mem64[stack + frame.tmp_s] = r0
						a0 := r0
						addr.near @a1, s_v_none
						invoke sys.streq
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_s]
							addr.near @a1, s_v_safe
							invoke sys.streq
						end
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_s]
							addr.near @a1, s_v_max
							invoke sys.streq
						end
						if r0 == 0 then
							addr.near @a2, err_val_enum
							goto .v2_err
						end
						t0 = mem64[ctx + TomlCtx.cur_bin]
						t1 = mem64[stack + frame.tmp_s]
						mem64[t0 + BT_OPT] = t1
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_prune
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_bool_val
						if r0 <s 0 then
							addr.near @a2, err_val_bool
							goto .v2_err
						end
						t0 = mem64[ctx + TomlCtx.cur_bin]
						mem64[t0 + BT_PRUNE] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_gpu
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						t0 = mem64[ctx + TomlCtx.cur_bin]
						mem64[t0 + BT_GPU] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_include
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_or_array_val
						if r0 == 0 then
							addr.near @a2, err_val_arr
							goto .v2_err
						end
						t0 = mem64[ctx + TomlCtx.cur_bin]
						mem64[t0 + BT_INCLUDE] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_sidecar
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_bool_val
						if r0 <s 0 then
							addr.near @a2, err_val_bool
							goto .v2_err
						end
						t0 = mem64[ctx + TomlCtx.cur_bin]
						mem64[t0 + BT_SIDECAR] = r0
						r0 = 1
						goto .v2_ret
					end
					addr.near @a0, s_k_emit
					a1 = kstart
					a2 = klen
					invoke streq_n
					if r0 ~= 0 then
						a0 = p
						a1 = eol
						invoke parse_str_val
						if r0 == 0 then
							addr.near @a2, err_val_quote
							goto .v2_err
						end
						mem64[stack + frame.tmp_s] = r0
						a0 := r0
						addr.near @a1, s_v_bin
						invoke sys.streq
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_s]
							addr.near @a1, s_v_obj
							invoke sys.streq
						end
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_s]
							addr.near @a1, s_v_exe
							invoke sys.streq
						end
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_s]
							addr.near @a1, s_v_exe_lib
							invoke sys.streq
						end
						if r0 == 0 then
							addr.near @a2, err_val_enum
							goto .v2_err
						end
						t0 = mem64[ctx + TomlCtx.cur_bin]
						t1 = mem64[stack + frame.tmp_s]
						mem64[t0 + BT_EMIT] = t1
						r0 = 1
						goto .v2_ret
					end
					addr.near @a2, err_key_unknown
					goto .v2_err
			end

			.v2_err:
			a0 = mem64[ctx + TomlCtx.path]
			a1 = mem64[ctx + TomlCtx.lno]
			invoke sys.diag_err
			r0 = 0
			.v2_ret:
		end
		ret
	end

// parse_toml(arg0=path_cstr, arg1=src_ptr, arg2=src_len, arg3=base_dir_cstr) -> ret0=1/0
parse_toml:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let c @ abi.t0, t1 @ abi.t1, res @ abi.ret0, res1 @ abi.ret1
		let cur @ abi.s0, src_end @ abi.s1, eol @ abi.s2, next_cur @ abi.s3, lno @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, bdir: u64, cur_sec: u64, seen_secs: u64, cur_bin: u64, tctx: u8[TomlCtx.SIZE]), align 16
			mem64[stack + frame.path] = a0
			cur = a1
			src_end = a1
			src_end += a2
			mem64[stack + frame.bdir] = a3
			a0 = 0
			mem64[stack + frame.cur_sec] = a0
			mem64[stack + frame.seen_secs] = a0
			mem64[stack + frame.cur_bin] = a0
			lno = 1
			res = 1

			while cur <s src_end do
				eol = cur
				// SWAR 8-byte fast scan for '\n'
				a4 = src_end
				a4 -= 8
				if eol <=s a4 then
					movi @a1, 0x0a0a0a0a0a0a0a0a
					movi @a2, 0x0101010101010101
					movi @a3, 0x8080808080808080
					while eol <=s a4 do
						a0 = mem64[eol]
						a0 ~= a1
						t1 = a0
						t1 -= a2
						a0 = ~a0
						t1 &= a0
						t1 &= a3
						if t1 ~= 0 then
							a0 = ctz64(t1)
							a0 >>= 3
							eol += a0
							goto .line_found
						end
						eol += 8
					end
				end
				.line_scalar:
				while eol <s src_end do
					c = mem8[eol]
					if c:32 == 10 then
						break
					end
					eol += 1
				end
				.line_found:
				next_cur = eol
				if next_cur <s src_end then
					next_cur += 1
				end
				if eol >s cur then
					c = mem8[eol - 1]
					if c:32 == 13 then
						eol -= 1
					end
				end

				a0 = cur
				a1 = eol
				invoke skip_ws
				cur = res
				if cur <s eol then
					c = mem8[cur]
					if c:32 == '#' then
						res = 1
					elseif c:32 == '[' then
						a0 = cur
						a1 = eol
						a2 = mem64[stack + frame.seen_secs]
						a3 = mem64[stack + frame.path]
						a4 = lno
						addr_stack @a5, frame.tctx
						invoke parse_section_line
						if res == 0 then
							break
						end
						mem64[stack + frame.cur_sec] = res
						mem64[stack + frame.cur_bin] = res1
						if res ~= SEC_BIN then
							c = 0
							match res
								when SEC_PACKAGES then
									c = 2
								when SEC_PROJECT then
									c = 4
								when SEC_CHECK then
									c = 8
								when SEC_TOOLS then
									c = 16
								when SEC_DEFOGGER then
									c = 32
								when SEC_PACKAGE then
									c = 64
							end
							t1 = mem64[stack + frame.seen_secs]
							t1 |= c
							mem64[stack + frame.seen_secs] = t1
						end
						res = 1
					else
						a0 = mem64[stack + frame.cur_sec]
						if a0 == SEC_NONE then
							a0 = mem64[stack + frame.path]
							a1 = lno
							addr.near @a2, err_kv_outside
							invoke sys.diag_err
							res = 0
							break
						end
						if a0 == SEC_PACKAGES then
							a0 = cur
							a1 = eol
							a2 = mem64[stack + frame.path]
							a3 = lno
							a4 = mem64[stack + frame.bdir]
							invoke parse_kv_line
						elseif a0 == SEC_IGNORE then
							res = 1
						else
							addr_stack @a2, frame.tctx
							c = mem64[stack + frame.path]
							mem64[a2 + TomlCtx.path] = c
							mem64[a2 + TomlCtx.lno] = lno
							c = mem64[stack + frame.bdir]
							mem64[a2 + TomlCtx.bdir] = c
							c = mem64[stack + frame.cur_sec]
							mem64[a2 + TomlCtx.sec_id] = c
							c = mem64[stack + frame.cur_bin]
							mem64[a2 + TomlCtx.cur_bin] = c
							a0 = cur
							a1 = eol
							invoke parse_v2_kv
						end
						if res == 0 then
							break
						end
					end
				else
					res = 1
				end

				cur = next_cur
				lno += 1
			end
			if res ~= 0 then
				t1 = mem64[state + sapphire.ST_CUR_PKG_MANIFEST]
				if t1 >=s 0 then
					c = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
					if t1 <u c then
						c = sapphire.PM_SIZE
						c *= t1
						t1 = mem64[state + sapphire.ST_PKG_MANIFESTS]
						c += t1
						t1 = mem64[c + sapphire.PM_PARENT]
						if t1 >=s 0 then
							goto .pt_ret
						end
					end
				end
				a0 = mem64[stack + frame.path]
				invoke validate_root
			end
			.pt_ret:
		end
		ret
	end

align 4
// _toml_scan_str_swar(cur, lim) -> pointer to first byte in {'"', control<0x20} or cur if <8 bytes remain
_toml_scan_str_swar:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let cur @ abi.s0, lim @ abi.s1, limit @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			cur = a0
			lim = a1
			a2 = lim
			a2 -= cur
			if a2 <s 8 then
				r0 = cur
				goto .done
			end
			limit = lim
			limit -= 8
			movi @a1, 0x0101010101010101
			movi @a2, 0x8080808080808080
			movi @a3, 0x2020202020202020
			movi @a4, 0x2222222222222222
			while cur <=u limit do
				a0 = mem64[cur]
				a0 ~= a4
				t0 = a0
				t0 -= a1
				a0 = ~a0
				t0 &= a0
				t0 &= a2
				t1 = t0
				a0 = mem64[cur]
				t0 = a0
				t0 -= a3
				a0 = ~a0
				t0 &= a0
				t0 &= a2
				t1 |= t0
				if t1 ~= 0 then
					a0 = ctz64(t1)
					a0 >>= 3
					cur += a0
					r0 = cur
					goto .done
				end
				cur += 8
			end
			r0 = cur
			.done:
		end
		ret
	end

// ============================================================================
// Project & Standard Library Discovery
// ============================================================================

// discover_and_load() -> ret0=1 (ok) / 0 (parse or read error)
discover_and_load:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res0 @ abi.ret0, res1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cwd @ abi.s0, cur @ abi.s1, depth @ abi.s2, cand @ abi.s3, parent @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(root_m: u64, saved_m: u64, res: u64), align 16
			// Idempotent fast-path: skip re-discovery when already loaded (e.g. warm `sapphire serve`)
			res0 = mem64[state + sapphire.ST_CONFIG_PATH]
			if res0 ~= 0 then
				res0 = 1
				goto .dl_ret
			end
			invoke sys.getcwd
			if res0 == 0 then
				res0 = 1
			else
				cwd = res0
				cur = cwd
				depth = 0
				cand = 0
				while cur ~= 0 do
					a0 = cur
					addr.near @a1, s_sapphire_toml
					invoke sys.path_join
					cand = res0
					a0 := res0
					invoke sys.file_exists
					if res0 ~= 0 then
						if depth == 0 then
							addr.near @cur, s_dot
							addr.near @cand, s_sapphire_toml
						end
						mem64[state + sapphire.ST_PROJ_ROOT] = cur
						mem64[state + sapphire.ST_CONFIG_PATH] = cand
						mem64[state + sapphire.ST_PROJ_MANIFEST] = cand
						a0 = cur
						invoke sys.canon_path
						a0 := res0
						a1 = cand
						a2 = -1
						invoke pkg_ensure_manifest
						mem64[stack + frame.root_m] = res0
						t0 = mem64[stack + frame.root_m]
						t1 = sapphire.PM_SIZE
						t1 *= t0
						t0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
						t1 += t0
						t0 = sapphire.PM_ST_LOADING
						mem64[t1 + sapphire.PM_STATE] = t0
						t1 = mem64[state + sapphire.ST_CUR_PKG_MANIFEST]
						mem64[stack + frame.saved_m] = t1
						t0 = mem64[stack + frame.root_m]
						mem64[state + sapphire.ST_CUR_PKG_MANIFEST] = t0
						a0 = cand
						invoke sys.read_file
						if res0 == 0 then
							a0 = cand
							a1 = 1
							addr.near @a2, err_read
							invoke sys.diag_err
							t0 = 0
							mem64[stack + frame.res] = t0
						else
							a2 := res1
							a1 := res0
							a0 = cand
							a3 = cur
							invoke parse_toml
							mem64[stack + frame.res] = res0
						end
						t1 = mem64[stack + frame.saved_m]
						mem64[state + sapphire.ST_CUR_PKG_MANIFEST] = t1
						t0 = mem64[stack + frame.root_m]
						t1 = sapphire.PM_SIZE
						t1 *= t0
						a0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
						t1 += a0
						a0 = mem64[stack + frame.res]
						if a0 == 0 then
							a0 = sapphire.PM_ST_NEW
							mem64[t1 + sapphire.PM_STATE] = a0
							t0 = 0
							mem64[state + sapphire.ST_CONFIG_PATH] = t0
							mem64[state + sapphire.ST_PROJ_MANIFEST] = t0
						else
							a0 = mem64[stack + frame.root_m]
							invoke pkg_load_children
							mem64[stack + frame.res] = res0
							t1 = mem64[stack + frame.res]
							if t1 == 0 then
								t0 = mem64[stack + frame.root_m]
								t1 = sapphire.PM_SIZE
								t1 *= t0
								a0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
								t1 += a0
								t0 = sapphire.PM_ST_NEW
								mem64[t1 + sapphire.PM_STATE] = t0
							else
								t0 = mem64[stack + frame.root_m]
								t1 = sapphire.PM_SIZE
								t1 *= t0
								a0 = mem64[state + sapphire.ST_PKG_MANIFESTS]
								t1 += a0
								t0 = sapphire.PM_ST_LOADED
								mem64[t1 + sapphire.PM_STATE] = t0
							end
						end
						res0 = mem64[stack + frame.res]
						goto .dl_ret
					end

					a0 = cur
					invoke sys.path_dirname
					parent = res0
					a0 = parent
					a1 = cur
					invoke sys.streq
					if res0 ~= 0 then
						break
					end
					a0 = parent
					addr.near @a1, s_dot
					invoke sys.streq
					if res0 ~= 0 then
						break
					end
					cur = parent
					depth += 1
				end

				addr.near @a0, s_dot
				mem64[state + sapphire.ST_PROJ_ROOT] = a0
				a0 = 0
				mem64[state + sapphire.ST_CONFIG_PATH] = a0
				res0 = 1
			end
			.dl_ret:
		end
		ret
	end

// relativize_to_cwd(arg0=path_cstr, arg1=cwd_cstr) -> ret0=relative_or_orig_cstr
relativize_to_cwd:
	do
		let p @ abi.arg0, cwd @ abi.arg1, idx @ abi.arg2, cp @ abi.arg3, cc @ abi.t0, res @ abi.ret0
		if cwd == 0 then
			res := p
			ret
		end
		idx = 0
		repeat
			cc = mem8[cwd + idx]
			if cc:32 == 0 then
				cp = mem8[p + idx]
				if cp:32 == 0 then
					addr.near @res, s_dot
					ret
				end
				if cp:32 == '/' then
					idx += 1
					cp = mem8[p + idx]
					if cp:32 ~= 0 then
						res := p
						res += idx
						ret
					end
				end
				res := p
				ret
			end
			cp = mem8[p + idx]
			if cp:32 ~= cc:32 then
				res := p
				ret
			end
			idx += 1
		until idx <s 0
		res := p
		ret
	end

// probe_std_dir(arg0=dir) -> ret0=1 if <dir>/abi/linux.asm exists, else 0
probe_std_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a1, s_abi_linux
			invoke sys.path_join
			a0 := res
			invoke sys.file_exists
		end
		ret
	end

// try_std_cand(arg0=base_dir, arg1=rel_sub, arg2=cwd_or_0) -> ret0=1 if found & stored in ST_STD_DIR, else 0
try_std_cand:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let cand @ abi.s0, cwd @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cwd = a2
			invoke sys.path_join
			a0 := res
			invoke sys.path_normalize
			cand = res
			a0 := res
			invoke probe_std_dir
			if res ~= 0 then
				a0 = cand
				a1 = cwd
				invoke relativize_to_cwd
				mem64[state + sapphire.ST_STD_DIR] = res
				res = 1
			end
		end
		ret
	end

// discover_std() -> ret0=1
discover_std:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let exe_dir @ abi.s0, done @ abi.s1, cwd @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			a0 = mem64[state + sapphire.ST_STD_DIR]
			if a0 == 0 then
				done = 0
				invoke sys.getcwd
				cwd = res
				invoke sys.readlink_exe
				if res ~= 0 then
					a0 := res
					invoke sys.path_dirname
					exe_dir = res

					a0 = exe_dir
					addr.near @a1, s_std
					a2 = cwd
					invoke try_std_cand
					if res ~= 0 then
						done = 1
					end
					if done == 0 then
						a0 = exe_dir
						addr.near @a1, s_rel_up_std
						a2 = cwd
						invoke try_std_cand
						if res ~= 0 then
							done = 1
						end
					end
					if done == 0 then
						a0 = exe_dir
						addr.near @a1, s_rel_share_std
						a2 = cwd
						invoke try_std_cand
						if res ~= 0 then
							done = 1
						end
					end
				end
				if done == 0 then
					a0 = mem64[state + sapphire.ST_PROJ_ROOT]
					if a0 ~= 0 then
						addr.near @a1, s_std
						a2 = cwd
						invoke try_std_cand
					end
				end
			end
			res = 1
		end
		ret
	end

// 256-byte TOML bare-key class LUT: bit0=key_start [A-Za-z_], bit1=key_char [A-Za-z0-9_-]
align 16
_toml_key_lut:
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x02,0x00,0x00
	byte 0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03
	byte 0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x00,0x00,0x00,0x00,0x03
	byte 0x00,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03
	byte 0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
