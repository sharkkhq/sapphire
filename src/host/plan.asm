// Unified build plan resolver and serializer (CLI `inspect plan` & `serve` `plan`)
// Pure portable Sapphire assembly (sysv_x64, aapcs64, darwin_a64), 100% contract-verified.

// BuildPlan (152 bytes): resolved build settings and their exact origins
struct BuildPlan
	entry:          u64
	entry_origin:   u64
	bin_name:       u64
	out_path:       u64
	out_origin:     u64
	target:         u64
	target_origin:  u64
	opt:            u64
	opt_origin:     u64
	prune:          u64
	prune_origin:   u64
	sidecar:        u64
	sidecar_origin: u64
	emit:           u64
	emit_origin:    u64
	manifest_path:  u64
	proj_root:      u64
	is_hydro:       u64
	profile:        u64
end
assert BuildPlan.SIZE == 152

BP_ENTRY          = BuildPlan.entry
BP_ENTRY_ORIGIN   = BuildPlan.entry_origin
BP_BIN_NAME       = BuildPlan.bin_name
BP_OUT_PATH       = BuildPlan.out_path
BP_OUT_ORIGIN     = BuildPlan.out_origin
BP_TARGET         = BuildPlan.target
BP_TARGET_ORIGIN  = BuildPlan.target_origin
BP_OPT            = BuildPlan.opt
BP_OPT_ORIGIN     = BuildPlan.opt_origin
BP_PRUNE          = BuildPlan.prune
BP_PRUNE_ORIGIN   = BuildPlan.prune_origin
BP_SIDECAR        = BuildPlan.sidecar
BP_SIDECAR_ORIGIN = BuildPlan.sidecar_origin
BP_EMIT           = BuildPlan.emit
BP_EMIT_ORIGIN    = BuildPlan.emit_origin
BP_MANIFEST_PATH  = BuildPlan.manifest_path
BP_PROJ_ROOT      = BuildPlan.proj_root
BP_IS_HYDRO       = BuildPlan.is_hydro
BP_PROFILE        = BuildPlan.profile
BP_SIZE           = BuildPlan.SIZE

// ============================================================================
// Contracts
// ============================================================================

contract _make_bin_origin
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _make_default_out
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _print_avail_bins
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _check_conv_entry
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _opt_level_str
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _emit_fmt_str
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _host_abi_cstr
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _first_csv_token
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _write_json_str
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract resolve_build_plan
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract print_plan_human
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract print_plan_json
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract append_plan_json
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================

align 4
_host_abi_cstr:
	do
		let res @ abi.ret0
		addr.near @res, _pl_abi_host
		ret
	end

align 4
_opt_level_str:
	do
		let lvl @ abi.arg0, r0 @ abi.ret0
		if lvl == 1 then
			addr.near @r0, _pl_opt_safe
		elseif lvl == 2 then
			addr.near @r0, _pl_opt_max
		else
			addr.near @r0, _pl_opt_none
		end
		ret
	end

align 4
_emit_fmt_str:
	do
		let fmt @ abi.arg0, r0 @ abi.ret0
		if fmt == sapphire.FMT_OBJECT then
			addr.near @r0, _pl_emit_obj
		elseif fmt == sapphire.FMT_EXE then
			addr.near @r0, _pl_emit_exe
		else
			addr.near @r0, _pl_emit_bin
		end
		ret
	end

align 4
// _make_bin_origin(arg0=bin_name) -> ret0="bin.<name>"
_make_bin_origin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, nm @ abi.s0, buf @ abi.s1, pos @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			nm = a0
			invoke sys.strlen
			a0 := r0
			a0 += 8
			invoke sys.alloc
			buf = r0
			a0 = buf
			a1 = 0
			a2 = -1
			addr.near @a3, _pl_org_bin_pfx
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = -1
			a3 = nm
			invoke sys.buf_append_cstr
			r0 = buf
		end
		ret
	end

align 4
// _make_default_out(arg0=target_cstr, arg1=name_cstr) -> ret0="build/<target>/<name>"
_make_default_out:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, tgt @ abi.s0, nm @ abi.s1, buf @ abi.s2, pos @ abi.s3, tlen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			tgt = a0
			nm = a1
			a0 = tgt
			invoke sys.strlen
			tlen = r0
			a0 = nm
			invoke sys.strlen
			a0 := r0
			a0 += tlen
			a0 += 16
			invoke sys.alloc
			buf = r0
			a0 = buf
			a1 = 0
			a2 = -1
			addr.near @a3, _pl_build_pfx
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = -1
			a3 = tgt
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = -1
			addr.near @a3, _pl_slash
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = -1
			a3 = nm
			invoke sys.buf_append_cstr
			r0 = buf
		end
		ret
	end

align 4
// _first_csv_token(arg0=csv_cstr) -> ret0=first token cstr
_first_csv_token:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let src @ abi.s0, n @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			src = a0
			n = 0
			repeat
				t0:32 = mem8[src + n]
				if t0:32 == 0 then
					break
				end
				if t0:32 == ',' then
					break
				end
				n += 1
			until t0:32 == 0
			a0 = src
			a1 = n
			invoke sys.strndup
		end
		ret
	end

align 4
// _print_avail_bins(): prints "  <name>\n" for each declared [bin.*] to stderr
_print_avail_bins:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let i @ abi.s0, cnt @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cnt = mem64[state + sapphire.ST_BIN_LEN]
			i = 0
			while i <u cnt do
				a0 = i
				invoke toml.get_bin_at
				if r0 ~= 0 then
					a1 = mem64[r0 + toml.BT_NAME]
					if a1 ~= 0 then
						a0 = 2
						addr.near @a1, _pl_indent2
						invoke sys.write_cstr
						a0 = i
						invoke toml.get_bin_at
						a1 = mem64[r0 + toml.BT_NAME]
						a0 = 2
						invoke sys.write_cstr
						a0 = 2
						addr.near @a1, _pl_nl
						invoke sys.write_cstr
					end
				end
				i += 1
			end
		end
		ret
	end

align 4
// _check_conv_entry() -> ret0=cstr path to conventional src/main.hydro if it exists, else 0
_check_conv_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let cand @ abi.s0
		frame save abi.lr, abi.s0, align 16
			a0 = mem64[state + sapphire.ST_PROJ_ROOT]
			if a0 ~= 0 then
				addr.near @a1, _pl_conv_entry
				invoke sys.path_join
				cand = r0
			else
				addr.near @cand, _pl_conv_entry
			end
			a0 = cand
			invoke sys.file_exists
			if r0 ~= 0 then
				r0 = cand
			else
				r0 = 0
			end
		end
		ret
	end

// ============================================================================
// Unified Build Plan Resolver
// ============================================================================

align 4
// resolve_build_plan(arg0=verb, arg1=cfg, arg2=plan_out) -> ret0=0(ok) | 1(err) | 2(usage)
resolve_build_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, pl @ abi.s1, bin @ abi.s2, bin_org @ abi.s3, tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(verb: u64, from_conv: u64), align 16
			mem64[stack + frame.verb] = a0
			cfg = a1
			pl = a2
			bin = 0
			bin_org = 0
			t0 = 0
			mem64[stack + frame.from_conv] = t0

			// Zero BuildPlan
			t1 = 0
			while t1 <u BP_SIZE do
				mem64[pl + t1] = t0
				t1 += 8
			end

			t0 = mem64[state + sapphire.ST_PROJ_MANIFEST]
			mem64[pl + BP_MANIFEST_PATH] = t0
			t0 = mem64[state + sapphire.ST_PROJ_ROOT]
			mem64[pl + BP_PROJ_ROOT] = t0

			// 1. Entry & product selection
			tmp = mem64[cfg + cli.CFG_IN]
			if tmp ~= 0 then
				// Explicit CLI input: file on disk (or '-') wins over [bin.<name>]
				t0:32 = mem8[tmp]
				if t0:32 == '-' then
					t0:32 = mem8[tmp + 1]
					if t0:32 == 0 then
						mem64[pl + BP_ENTRY] = tmp
						addr.near @t0, _pl_org_cli
						mem64[pl + BP_ENTRY_ORIGIN] = t0
						goto .rpl_entry_done
					end
				end
				a0 = tmp
				invoke sys.file_exists
				if r0 ~= 0 then
					mem64[pl + BP_ENTRY] = tmp
					addr.near @t0, _pl_org_cli
					mem64[pl + BP_ENTRY_ORIGIN] = t0
					goto .rpl_entry_done
				end
				// Try [bin.<name>]
				a0 = tmp
				invoke toml.find_bin
				if r0 ~= 0 then
					bin = r0
					t0 = mem64[bin + toml.BT_NAME]
					mem64[pl + BP_BIN_NAME] = t0
					a0 = t0
					invoke _make_bin_origin
					bin_org = r0
					t0 = mem64[bin + toml.BT_ENTRY]
					if t0 == 0 then
						a0 = 2
						addr.near @a1, _pl_err_no_entry
						invoke sys.write_cstr
						r0 = 2
						goto .rpl_ret
					end
					mem64[pl + BP_ENTRY] = t0
					mem64[pl + BP_ENTRY_ORIGIN] = bin_org
					goto .rpl_entry_done
				end
				// Not an existing file and not a known [bin.<name>]
				t0 = mem64[state + sapphire.ST_BIN_LEN]
				if t0 >u 0 then
					a0 = tmp
					invoke cli.ends_with_asm
					if r0 == 0 then
						a0 = tmp
						invoke hydro_bridge.ends_with_hydro
						if r0 == 0 then
							a0 = 2
							addr.near @a1, _pl_err_unk_bin
							invoke sys.write_cstr
							a0 = 2
							a1 = tmp
							invoke sys.write_cstr
							a0 = 2
							addr.near @a1, _pl_err_avail
							invoke sys.write_cstr
							invoke _print_avail_bins
							r0 = 2
							goto .rpl_ret
						end
					end
				end
				// Fall through as explicit file path (compiler will diagnose missing file if needed)
				mem64[pl + BP_ENTRY] = tmp
				addr.near @t0, _pl_org_cli
				mem64[pl + BP_ENTRY_ORIGIN] = t0
				goto .rpl_entry_done
			end

			// No explicit CLI input: project.default -> sole [bin.*] -> conventional src/main.hydro
			tmp = mem64[state + sapphire.ST_PROJ_DEFAULT]
			if tmp ~= 0 then
				a0 = tmp
				invoke toml.find_bin
				if r0 == 0 then
					a0 = 2
					addr.near @a1, _pl_err_bad_def
					invoke sys.write_cstr
					r0 = 1
					goto .rpl_ret
				end
				bin = r0
				t0 = mem64[bin + toml.BT_NAME]
				mem64[pl + BP_BIN_NAME] = t0
				a0 = t0
				invoke _make_bin_origin
				bin_org = r0
				t0 = mem64[bin + toml.BT_ENTRY]
				if t0 == 0 then
					a0 = 2
					addr.near @a1, _pl_err_no_entry
					invoke sys.write_cstr
					r0 = 2
					goto .rpl_ret
				end
				mem64[pl + BP_ENTRY] = t0
				addr.near @t0, _pl_org_proj_def
				mem64[pl + BP_ENTRY_ORIGIN] = t0
				goto .rpl_entry_done
			end

			t0 = mem64[state + sapphire.ST_BIN_LEN]
			if t0 == 1 then
				a0 = 0
				invoke toml.get_bin_at
				bin = r0
				t0 = mem64[bin + toml.BT_NAME]
				mem64[pl + BP_BIN_NAME] = t0
				a0 = t0
				invoke _make_bin_origin
				bin_org = r0
				t0 = mem64[bin + toml.BT_ENTRY]
				if t0 == 0 then
					a0 = 2
					addr.near @a1, _pl_err_no_entry
					invoke sys.write_cstr
					r0 = 2
					goto .rpl_ret
				end
				mem64[pl + BP_ENTRY] = t0
				addr.near @t0, _pl_org_sole_bin
				mem64[pl + BP_ENTRY_ORIGIN] = t0
				goto .rpl_entry_done
			end

			if t0 >u 1 then
				a0 = 2
				addr.near @a1, _pl_err_multi_bin
				invoke sys.write_cstr
				invoke _print_avail_bins
				r0 = 2
				goto .rpl_ret
			end

			// No [bin.*] declared: check conventional src/main.hydro
			invoke _check_conv_entry
			if r0 ~= 0 then
				mem64[pl + BP_ENTRY] = r0
				addr.near @t0, _pl_org_conv
				mem64[pl + BP_ENTRY_ORIGIN] = t0
				t0 = 1
				mem64[stack + frame.from_conv] = t0
				goto .rpl_entry_done
			end

			a0 = 2
			addr.near @a1, _pl_err_missing
			invoke sys.write_cstr
			r0 = 2
			goto .rpl_ret

			.rpl_entry_done:
			// Check is_hydro
			a0 = mem64[pl + BP_ENTRY]
			invoke hydro_bridge.ends_with_hydro
			mem64[pl + BP_IS_HYDRO] = r0

			// 2. Target resolution: cli > bin.<name>.targets > project.targets > builtin host ABI
			t0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_TARGET
			t0 &= t1
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_ABI_NAME]
				if t0 == 0 then
					invoke _host_abi_cstr
					t0 = r0
				end
				mem64[pl + BP_TARGET] = t0
				addr.near @t0, _pl_org_cli
				mem64[pl + BP_TARGET_ORIGIN] = t0
			elseif bin ~= 0 then
				a0 = mem64[bin + toml.BT_TARGETS]
				if a0 ~= 0 then
					invoke _first_csv_token
					mem64[pl + BP_TARGET] = r0
					mem64[pl + BP_TARGET_ORIGIN] = bin_org
				else
					goto .rpl_tgt_proj
				end
			else
				.rpl_tgt_proj:
				a0 = mem64[state + sapphire.ST_PROJ_TARGETS]
				if a0 ~= 0 then
					invoke _first_csv_token
					mem64[pl + BP_TARGET] = r0
					addr.near @t0, _pl_org_proj
					mem64[pl + BP_TARGET_ORIGIN] = t0
				else
					invoke _host_abi_cstr
					mem64[pl + BP_TARGET] = r0
					addr.near @t0, _pl_org_builtin
					mem64[pl + BP_TARGET_ORIGIN] = t0
				end
			end

			// 3. Opt resolution: cli > bin.<name>.opt > project.opt > builtin ("none")
			t0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_OPT
			t0 &= t1
			if t0 ~= 0 then
				a0 = mem64[state + sapphire.ST_OPT_LEVEL]
				invoke _opt_level_str
				mem64[pl + BP_OPT] = r0
				addr.near @t0, _pl_org_cli
				mem64[pl + BP_OPT_ORIGIN] = t0
			elseif bin ~= 0 then
				t0 = mem64[bin + toml.BT_OPT]
				if t0 ~= 0 then
					mem64[pl + BP_OPT] = t0
					mem64[pl + BP_OPT_ORIGIN] = bin_org
				else
					goto .rpl_opt_proj
				end
			else
				.rpl_opt_proj:
				t0 = mem64[state + sapphire.ST_PROJ_OPT]
				if t0 ~= 0 then
					mem64[pl + BP_OPT] = t0
					addr.near @t0, _pl_org_proj
					mem64[pl + BP_OPT_ORIGIN] = t0
				else
					addr.near @t0, _pl_opt_none
					mem64[pl + BP_OPT] = t0
					addr.near @t0, _pl_org_builtin
					mem64[pl + BP_OPT_ORIGIN] = t0
				end
			end

			// 4. Prune resolution: cli > bin.<name>.prune > project.prune > builtin (0)
			t0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_PRUNE
			t0 &= t1
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_GC_ENABLED]
				mem64[pl + BP_PRUNE] = t0
				addr.near @t0, _pl_org_cli
				mem64[pl + BP_PRUNE_ORIGIN] = t0
			elseif bin ~= 0 then
				t0 = mem64[bin + toml.BT_PRUNE]
				if t0 >=s 0 then
					mem64[pl + BP_PRUNE] = t0
					mem64[pl + BP_PRUNE_ORIGIN] = bin_org
				else
					goto .rpl_prune_proj
				end
			else
				.rpl_prune_proj:
				t0 = mem64[state + sapphire.ST_PROJ_PRUNE]
				if t0 >u 0 then
					t0 -= 1
					mem64[pl + BP_PRUNE] = t0
					addr.near @t0, _pl_org_proj
					mem64[pl + BP_PRUNE_ORIGIN] = t0
				else
					t0 = 1
					mem64[pl + BP_PRUNE] = t0
					addr.near @t0, _pl_org_builtin
					mem64[pl + BP_PRUNE_ORIGIN] = t0
				end
			end

			// 5. Sidecar resolution: cli --debug > bin.<name>.sidecar > builtin (0)
			t0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_DEBUG
			t0 &= t1
			if t0 ~= 0 then
				t0 = 1
				mem64[pl + BP_SIDECAR] = t0
				addr.near @t0, _pl_org_cli
				mem64[pl + BP_SIDECAR_ORIGIN] = t0
			elseif bin ~= 0 then
				t0 = mem64[bin + toml.BT_SIDECAR]
				if t0 >=s 0 then
					mem64[pl + BP_SIDECAR] = t0
					mem64[pl + BP_SIDECAR_ORIGIN] = bin_org
				else
					t0 = 0
					mem64[pl + BP_SIDECAR] = t0
					addr.near @t0, _pl_org_builtin
					mem64[pl + BP_SIDECAR_ORIGIN] = t0
				end
			else
				t0 = 0
				mem64[pl + BP_SIDECAR] = t0
				addr.near @t0, _pl_org_builtin
				mem64[pl + BP_SIDECAR_ORIGIN] = t0
			end

			// 6. Emit format resolution: cli > bin.<name>.emit > builtin ("bin")
			t0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_EMIT
			t0 &= t1
			if t0 ~= 0 then
				a0 = mem64[state + sapphire.ST_OUT_FMT]
				invoke _emit_fmt_str
				mem64[pl + BP_EMIT] = r0
				addr.near @t0, _pl_org_cli
				mem64[pl + BP_EMIT_ORIGIN] = t0
			elseif bin ~= 0 then
				t0 = mem64[bin + toml.BT_EMIT]
				if t0 ~= 0 then
					mem64[pl + BP_EMIT] = t0
					mem64[pl + BP_EMIT_ORIGIN] = bin_org
				else
					addr.near @t0, _pl_emit_bin
					mem64[pl + BP_EMIT] = t0
					addr.near @t0, _pl_org_builtin
					mem64[pl + BP_EMIT_ORIGIN] = t0
				end
			else
				addr.near @t0, _pl_emit_bin
				mem64[pl + BP_EMIT] = t0
				addr.near @t0, _pl_org_builtin
				mem64[pl + BP_EMIT_ORIGIN] = t0
			end

			// 7. Output path resolution: cli -o > bin.<name>.out > default build/<target>/<name>
			t0 = mem64[cfg + cli.CFG_OUT]
			if t0 ~= 0 then
				mem64[pl + BP_OUT_PATH] = t0
				addr.near @t0, _pl_org_cli
				mem64[pl + BP_OUT_ORIGIN] = t0
			elseif bin ~= 0 then
				t0 = mem64[bin + toml.BT_OUT]
				if t0 ~= 0 then
					mem64[pl + BP_OUT_PATH] = t0
					mem64[pl + BP_OUT_ORIGIN] = bin_org
				else
					a0 = mem64[pl + BP_TARGET]
					a1 = mem64[pl + BP_BIN_NAME]
					invoke _make_default_out
					mem64[pl + BP_OUT_PATH] = r0
					addr.near @t0, _pl_org_default
					mem64[pl + BP_OUT_ORIGIN] = t0
				end
			else
				t0 = mem64[stack + frame.from_conv]
				t1 = mem64[pl + BP_IS_HYDRO]
				t0 |= t1
				if t0 ~= 0 then
					a0 = mem64[pl + BP_TARGET]
					a1 = mem64[state + sapphire.ST_PROJ_NAME]
					if a1 == 0 then
						addr.near @a1, _pl_main_nm
					end
					invoke _make_default_out
					mem64[pl + BP_OUT_PATH] = r0
					addr.near @t0, _pl_org_default
					mem64[pl + BP_OUT_ORIGIN] = t0
				else
					t0 = mem64[state + sapphire.ST_OUT_FMT]
					if t0 == sapphire.FMT_OBJECT then
						addr.near @t0, _pl_default_aobj
					elseif t0 == sapphire.FMT_EXE then
						addr.near @t0, _pl_default_aexe
					else
						addr.near @t0, _pl_default_abin
					end
					mem64[pl + BP_OUT_PATH] = t0
					addr.near @t0, _pl_org_builtin
					mem64[pl + BP_OUT_ORIGIN] = t0
				end
			end

			t0 = mem64[state + sapphire.ST_CHK_PROFILE]
			if t0 == toml.CHK_PROF_VERIFIED then
				addr.near @t0, _pl_profile_verified
			elseif t0 == toml.CHK_PROF_FAST then
				addr.near @t0, _pl_profile_fast
			elseif t0 == toml.CHK_PROF_STRICT then
				addr.near @t0, _pl_profile_strict
			elseif t0 == toml.CHK_PROF_STDLIB then
				addr.near @t0, _pl_profile_stdlib
			else
				t0 = 0
			end
			mem64[pl + BP_PROFILE] = t0
			r0 = 0
			.rpl_ret:
		end
		ret
	end

// ============================================================================
// Serializers (Human & JSON — shared by CLI `inspect plan` and `serve`)
// ============================================================================

align 4
// _write_json_str(arg0=fd, arg1=cstr_or_0)
_write_json_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let fd @ abi.s0, s @ abi.s1, i @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ch: u8[2]), align 16
			fd = a0
			s = a1
			if s == 0 then
				a0 = fd
				addr.near @a1, _pl_j_null
				invoke sys.write_cstr
				goto .wjs_ret
			end
			a0 = fd
			addr.near @a1, _pl_j_q
			invoke sys.write_cstr
			i = 0
			while i >=s 0 do
				t0:32 = mem8[s + i]
				if t0:32 == 0 then
					break
				end
				if t0:32 == '"' then
					a0 = fd
					addr.near @a1, _pl_j_esc_q
					invoke sys.write_cstr
				elseif t0:32 == '\\' then
					a0 = fd
					addr.near @a1, _pl_j_esc_bs
					invoke sys.write_cstr
				elseif t0:32 == 10 then
					a0 = fd
					addr.near @a1, _pl_j_esc_n
					invoke sys.write_cstr
				elseif t0:32 == 9 then
					a0 = fd
					addr.near @a1, _pl_j_esc_t
					invoke sys.write_cstr
				elseif t0:32 == 13 then
					a0 = fd
					addr.near @a1, _pl_j_esc_r
					invoke sys.write_cstr
				elseif t0:32 <u 32 then
					a0 = fd
					addr.near @a1, _pl_j_esc_sp
					invoke sys.write_cstr
				else
					mem8[stack + frame.ch] = t0:32
					a0 = fd
					addr_stack @a1, frame.ch
					a2 = 1
					invoke sys.write_fd
				end
				i += 1
			end
			a0 = fd
			addr.near @a1, _pl_j_q
			invoke sys.write_cstr
			.wjs_ret:
		end
		ret
	end

align 4
// print_plan_human(arg0=fd, arg1=BuildPlan*)
print_plan_human:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let fd @ abi.s0, pl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			fd = a0
			pl = a1

			t0 = mem64[pl + BP_MANIFEST_PATH]
			if t0 ~= 0 then
				a0 = fd
				addr.near @a1, _pl_h_manifest
				invoke sys.write_cstr
				a0 = fd
				a1 = mem64[pl + BP_MANIFEST_PATH]
				invoke sys.write_cstr
				a0 = fd
				addr.near @a1, _pl_nl
				invoke sys.write_cstr
			end

			t0 = mem64[pl + BP_BIN_NAME]
			if t0 ~= 0 then
				a0 = fd
				addr.near @a1, _pl_h_bin
				invoke sys.write_cstr
				a0 = fd
				a1 = mem64[pl + BP_BIN_NAME]
				invoke sys.write_cstr
				a0 = fd
				addr.near @a1, _pl_nl
				invoke sys.write_cstr
			end

			a0 = fd
			addr.near @a1, _pl_h_entry
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_ENTRY]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_from
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_ENTRY_ORIGIN]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			t0 = mem64[pl + BP_PROFILE]
			if t0 ~= 0 then
				a0 = fd
				addr.near @a1, _pl_h_profile
				invoke sys.write_cstr
				a0 = fd
				a1 = mem64[pl + BP_PROFILE]
				invoke sys.write_cstr
				a0 = fd
				addr.near @a1, _pl_nl
				invoke sys.write_cstr
			end
			a0 = fd
			addr.near @a1, _pl_h_target
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_TARGET]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_from
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_TARGET_ORIGIN]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			a0 = fd
			addr.near @a1, _pl_h_opt
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_from
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT_ORIGIN]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			a0 = fd
			addr.near @a1, _pl_h_prune
			invoke sys.write_cstr
			t0 = mem64[pl + BP_PRUNE]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_from
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_PRUNE_ORIGIN]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			a0 = fd
			addr.near @a1, _pl_h_sidecar
			invoke sys.write_cstr
			t0 = mem64[pl + BP_SIDECAR]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_from
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_SIDECAR_ORIGIN]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			a0 = fd
			addr.near @a1, _pl_h_emit
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_EMIT]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_from
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_EMIT_ORIGIN]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			a0 = fd
			addr.near @a1, _pl_h_out
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OUT_PATH]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_from
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OUT_ORIGIN]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr
		end
		ret
	end

align 4
// print_plan_json(arg0=fd, arg1=BuildPlan*)
print_plan_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let fd @ abi.s0, pl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			fd = a0
			pl = a1

			a0 = fd
			addr.near @a1, _pl_j_k_man
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_MANIFEST_PATH]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_root
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_PROJ_ROOT]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_bin
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_BIN_NAME]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_ent
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_ENTRY]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_ento
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_ENTRY_ORIGIN]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_hyd
			invoke sys.write_cstr
			t0 = mem64[pl + BP_IS_HYDRO]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr

			t0 = mem64[pl + BP_PROFILE]
			if t0 ~= 0 then
				a0 = fd
				addr.near @a1, _pl_j_profile
				invoke sys.write_cstr
				a0 = fd
				a1 = mem64[pl + BP_PROFILE]
				invoke _write_json_str
			end
			a0 = fd
			addr.near @a1, _pl_j_k_tgt
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_TARGET]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_tgto
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_TARGET_ORIGIN]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_opt
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_opto
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT_ORIGIN]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_prn
			invoke sys.write_cstr
			t0 = mem64[pl + BP_PRUNE]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr

			a0 = fd
			addr.near @a1, _pl_j_k_prno
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_PRUNE_ORIGIN]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_sdc
			invoke sys.write_cstr
			t0 = mem64[pl + BP_SIDECAR]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr

			a0 = fd
			addr.near @a1, _pl_j_k_sdco
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_SIDECAR_ORIGIN]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_emt
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_EMIT]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_emto
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_EMIT_ORIGIN]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_out
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OUT_PATH]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_k_outo
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OUT_ORIGIN]
			invoke _write_json_str

			a0 = fd
			addr.near @a1, _pl_j_end
			invoke sys.write_cstr
		end
		ret
	end

// Helper for `serve.asm` to append the exact same JSON into a response buffer:
// append_plan_json(arg0=buf, arg1=pos, arg2=cap, arg3=BuildPlan*) -> ret0=new_pos
align 4
_buf_append_json_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let buf @ abi.s0, pos @ abi.s1, cap @ abi.s2, s @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			pos = a1
			cap = a2
			s = a3
			if s == 0 then
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_j_null
				invoke sys.buf_append_cstr
				goto .bajs_ret
			end
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_q
			invoke sys.buf_append_cstr
			pos = r0
			i = 0
			while i >=s 0 do
				t0:32 = mem8[s + i]
				if t0:32 == 0 then
					break
				end
				if t0:32 == '"' then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_j_esc_q
					invoke sys.buf_append_cstr
					pos = r0
				elseif t0:32 == '\\' then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_j_esc_bs
					invoke sys.buf_append_cstr
					pos = r0
				elseif t0:32 == 10 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_j_esc_n
					invoke sys.buf_append_cstr
					pos = r0
				elseif t0:32 == 9 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_j_esc_t
					invoke sys.buf_append_cstr
					pos = r0
				elseif t0:32 == 13 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_j_esc_r
					invoke sys.buf_append_cstr
					pos = r0
				elseif t0:32 <u 32 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_j_esc_sp
					invoke sys.buf_append_cstr
					pos = r0
				else
					if pos <u cap then
						mem8[buf + pos] = t0:32
						pos += 1
					end
				end
				i += 1
			end
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_q
			invoke sys.buf_append_cstr
			.bajs_ret:
		end
		ret
	end

contract _buf_append_json_str
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

align 4
append_plan_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let buf @ abi.s0, pos @ abi.s1, cap @ abi.s2, pl @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			buf = a0
			pos = a1
			cap = a2
			pl = a3

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_man
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_MANIFEST_PATH]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_root
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_PROJ_ROOT]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_bin
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_BIN_NAME]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_ent
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_ENTRY]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_ento
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_ENTRY_ORIGIN]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_hyd
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[pl + BP_IS_HYDRO]
			if t0 ~= 0 then
				addr.near @a3, _pl_true
			else
				addr.near @a3, _pl_false
			end
			a0 = buf
			a1 = pos
			a2 = cap
			invoke sys.buf_append_cstr
			pos = r0

			t0 = mem64[pl + BP_PROFILE]
			if t0 ~= 0 then
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_j_profile
				invoke sys.buf_append_cstr
				pos = r0
				a0 = buf
				a1 = pos
				a2 = cap
				a3 = mem64[pl + BP_PROFILE]
				invoke _buf_append_json_str
				pos = r0
			end
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_tgt
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_TARGET]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_tgto
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_TARGET_ORIGIN]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_opt
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OPT]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_opto
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OPT_ORIGIN]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_prn
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[pl + BP_PRUNE]
			if t0 ~= 0 then
				addr.near @a3, _pl_true
			else
				addr.near @a3, _pl_false
			end
			a0 = buf
			a1 = pos
			a2 = cap
			invoke sys.buf_append_cstr
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_prno
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_PRUNE_ORIGIN]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_sdc
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[pl + BP_SIDECAR]
			if t0 ~= 0 then
				addr.near @a3, _pl_true
			else
				addr.near @a3, _pl_false
			end
			a0 = buf
			a1 = pos
			a2 = cap
			invoke sys.buf_append_cstr
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_sdco
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_SIDECAR_ORIGIN]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_emt
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_EMIT]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_emto
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_EMIT_ORIGIN]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_out
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OUT_PATH]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_outo
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OUT_ORIGIN]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_rbrace
			invoke sys.buf_append_cstr
		end
		ret
	end

// ============================================================================
// String Tables
// ============================================================================

_pl_abi_host:
if_abi darwin_a64
	byte "darwin_a64", 0
elseif_arch aarch64
	byte "aapcs64", 0
else
	byte "sysv_x64", 0
end
_pl_opt_none:       byte "none", 0
_pl_profile_verified: byte "verified", 0
_pl_profile_fast: byte "fast", 0
_pl_profile_strict: byte "strict", 0
_pl_profile_stdlib: byte "stdlib", 0
_pl_h_profile: byte "  profile: ", 0
_pl_j_profile: byte ",\"profile\":", 0
_pl_opt_safe:       byte "safe", 0
_pl_opt_max:        byte "max", 0
_pl_emit_bin:       byte "bin", 0
_pl_emit_obj:       byte "obj", 0
_pl_emit_exe:       byte "exe", 0
_pl_org_cli:        byte "cli", 0
_pl_org_proj:       byte "project", 0
_pl_org_proj_def:   byte "project.default", 0
_pl_org_sole_bin:   byte "sole_bin", 0
_pl_org_conv:       byte "convention", 0
_pl_org_default:    byte "default", 0
_pl_org_builtin:    byte "builtin", 0
_pl_org_bin_pfx:    byte "bin.", 0
_pl_build_pfx:      byte "build/", 0
_pl_slash:          byte "/", 0
_pl_conv_entry:     byte "src/main.hydro", 0
_pl_main_nm:        byte "main", 0
_pl_default_abin:   byte "a.bin", 0
_pl_default_aobj:   byte "a.o", 0
_pl_default_aexe:   byte "a.exe", 0
_pl_indent2:        byte "  ", 0
_pl_nl:             byte "\n", 0
_pl_true:           byte "true", 0
_pl_false:          byte "false", 0

_pl_err_no_entry:   byte "error: selected binary has no entry file\n", 0
_pl_err_unk_bin:    byte "error: unknown binary or missing file: ", 0
_pl_err_avail:      byte "\nAvailable binaries:\n", 0
_pl_err_bad_def:    byte "error: [project].default references an unknown binary\n", 0
_pl_err_multi_bin:  byte "error: multiple binaries declared; specify one or set [project].default:\n", 0
_pl_err_missing:    byte "error: missing input file (specify a file, a [bin.<name>], or create src/main.hydro)\n", 0

_pl_h_manifest:     byte "manifest: ", 0
_pl_h_bin:          byte "bin:      ", 0
_pl_h_entry:        byte "entry:    ", 0
_pl_h_target:       byte "target:   ", 0
_pl_h_opt:          byte "opt:      ", 0
_pl_h_prune:        byte "prune:    ", 0
_pl_h_sidecar:      byte "sidecar:  ", 0
_pl_h_emit:         byte "emit:     ", 0
_pl_h_out:          byte "out:      ", 0
_pl_h_from:         byte "  (from ", 0
_pl_h_close:        byte ")\n", 0

_pl_j_null:         byte "null", 0
_pl_j_q:            byte "\"", 0
_pl_j_esc_q:        byte "\\\"", 0
_pl_j_esc_bs:       byte "\\\\", 0
_pl_j_esc_n:        byte "\\n", 0
_pl_j_esc_t:        byte "\\t", 0
_pl_j_esc_r:        byte "\\r", 0
_pl_j_esc_sp:       byte " ", 0
_pl_j_k_man:        byte "{\"manifest\":", 0
_pl_j_k_root:       byte ",\"root\":", 0
_pl_j_k_bin:        byte ",\"bin\":", 0
_pl_j_k_ent:        byte ",\"entry\":", 0
_pl_j_k_ento:       byte ",\"entry_origin\":", 0
_pl_j_k_hyd:        byte ",\"is_hydro\":", 0
_pl_j_k_tgt:        byte ",\"target\":", 0
_pl_j_k_tgto:       byte ",\"target_origin\":", 0
_pl_j_k_opt:        byte ",\"opt\":", 0
_pl_j_k_opto:       byte ",\"opt_origin\":", 0
_pl_j_k_prn:        byte ",\"prune\":", 0
_pl_j_k_prno:       byte ",\"prune_origin\":", 0
_pl_j_k_sdc:        byte ",\"sidecar\":", 0
_pl_j_k_sdco:       byte ",\"sidecar_origin\":", 0
_pl_j_k_emt:        byte ",\"emit\":", 0
_pl_j_k_emto:       byte ",\"emit_origin\":", 0
_pl_j_k_out:        byte ",\"out\":", 0
_pl_j_k_outo:       byte ",\"out_origin\":", 0
_pl_j_end:          byte "}\n", 0
_pl_j_rbrace:       byte "}", 0
