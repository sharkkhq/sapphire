// Unified build plan resolver and serializer (CLI `inspect plan` & `serve` `plan`)
include once "src/host/plan_policy.hydro" as plan_policy
emit plan_policy.rodata
align 4
emit plan_policy.text

// BuildPlan (280 bytes): resolved build settings and their exact origins
struct BuildPlan
	entry:            u64
	entry_origin:     u64
	bin_name:         u64
	out_path:         u64
	out_origin:       u64
	target:           u64
	target_origin:    u64
	opt:              u64
	opt_origin:       u64
	prune:            u64
	prune_origin:     u64
	sidecar:          u64
	sidecar_origin:   u64
	emit:             u64
	emit_origin:      u64
	manifest_path:    u64
	proj_root:        u64
	is_hydro:         u64
	profile:          u64
	cache_enabled:    u64
	cache_dir:        u64
	cache_status:     u64
	cache_reason:     u64
	force_all_passes: u64
	opt_facts:        u64
	opt_skipped:      u64
	jobs_requested:   u64
	worker_mode:      u64
	sched_reverse:    u64
	lowering_mode:    u64
	gen_asm_bytes:    u64
	gen_parse_entries: u64
	handwritten_parse_entries: u64
	direct_hydro_mods: u64
	solver_backend:   u64
	solver_id:        u64
	cache_no_img:     u64
	obs_image_hit:    u64
	obs_frag_hits:    u64
	obs_frag_misses:  u64
	obs_lowered_fns:  u64
	obs_encoded_fns:  u64
	obs_reused_fns:   u64
	obs_relinked_fns: u64
	obs_reproved_fns: u64
	obs_proof_hits:   u64
	obs_workers_used: u64
end
assert BuildPlan.SIZE == 376

BP_ENTRY            = BuildPlan.entry
BP_ENTRY_ORIGIN     = BuildPlan.entry_origin
BP_BIN_NAME         = BuildPlan.bin_name
BP_OUT_PATH         = BuildPlan.out_path
BP_OUT_ORIGIN       = BuildPlan.out_origin
BP_TARGET           = BuildPlan.target
BP_TARGET_ORIGIN    = BuildPlan.target_origin
BP_OPT              = BuildPlan.opt
BP_OPT_ORIGIN       = BuildPlan.opt_origin
BP_PRUNE            = BuildPlan.prune
BP_PRUNE_ORIGIN     = BuildPlan.prune_origin
BP_SIDECAR          = BuildPlan.sidecar
BP_SIDECAR_ORIGIN   = BuildPlan.sidecar_origin
BP_EMIT             = BuildPlan.emit
BP_EMIT_ORIGIN      = BuildPlan.emit_origin
BP_MANIFEST_PATH    = BuildPlan.manifest_path
BP_PROJ_ROOT        = BuildPlan.proj_root
BP_IS_HYDRO         = BuildPlan.is_hydro
BP_PROFILE          = BuildPlan.profile
BP_CACHE_ENABLED    = BuildPlan.cache_enabled
BP_CACHE_DIR        = BuildPlan.cache_dir
BP_CACHE_STATUS     = BuildPlan.cache_status
BP_CACHE_REASON     = BuildPlan.cache_reason
BP_FORCE_ALL_PASSES = BuildPlan.force_all_passes
BP_OPT_FACTS        = BuildPlan.opt_facts
BP_OPT_SKIPPED      = BuildPlan.opt_skipped
BP_JOBS_REQUESTED   = BuildPlan.jobs_requested
BP_WORKER_MODE      = BuildPlan.worker_mode
BP_SCHED_REVERSE    = BuildPlan.sched_reverse
BP_LOWERING_MODE    = BuildPlan.lowering_mode
BP_GEN_ASM_BYTES    = BuildPlan.gen_asm_bytes
BP_GEN_PARSE_ENTRIES = BuildPlan.gen_parse_entries
BP_HANDWRITTEN_PARSE_ENTRIES = BuildPlan.handwritten_parse_entries
BP_DIRECT_HYDRO_MODS = BuildPlan.direct_hydro_mods
BP_SOLVER_BACKEND   = BuildPlan.solver_backend
BP_SOLVER_ID        = BuildPlan.solver_id
BP_CACHE_NO_IMG     = BuildPlan.cache_no_img
BP_OBS_IMAGE_HIT    = BuildPlan.obs_image_hit
BP_OBS_FRAG_HITS    = BuildPlan.obs_frag_hits
BP_OBS_FRAG_MISSES  = BuildPlan.obs_frag_misses
BP_OBS_LOWERED_FNS  = BuildPlan.obs_lowered_fns
BP_OBS_ENCODED_FNS  = BuildPlan.obs_encoded_fns
BP_OBS_REUSED_FNS   = BuildPlan.obs_reused_fns
BP_OBS_RELINKED_FNS = BuildPlan.obs_relinked_fns
BP_OBS_REPROVED_FNS = BuildPlan.obs_reproved_fns
BP_OBS_PROOF_HITS   = BuildPlan.obs_proof_hits
BP_OBS_WORKERS_USED = BuildPlan.obs_workers_used
BP_SIZE             = BuildPlan.SIZE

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

contract _check_conv_file
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract is_native_executable
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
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

contract _write_facts_json_fd
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _write_skipped_fd
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _buf_append_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _buf_append_facts_json
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _buf_append_skipped_json
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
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

contract resolve_build_plan_for_bin
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract _resolve_build_plan_inner
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract print_plan_human
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _print_plan_json_obj
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract print_plan_json
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _check_path_in_list
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _append_defogger_ext
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract validate_multi_plans
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract print_multi_plan_human
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract print_multi_plan_json
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract append_plan_json
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract append_multi_plan_json
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================

contract _policy_origin
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_policy_origin:
	do
		let origin @ abi.arg0, bin_origin @ abi.arg1, result @ abi.ret0
		if origin == plan_policy.ORIGIN_BIN then
			result = bin_origin
			ret
		end
		tail_invoke plan_policy.origin_str
	end

align 4
// _make_bin_origin(arg0=bin_name) -> ret0="bin.<name>"
_make_bin_origin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, nm @ abi.s0, buf @ abi.s1, capacity @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			nm = a0
			invoke sys.strlen
			capacity = r0
			capacity += 5
			a0 = capacity
			invoke sys.alloc
			buf = r0
			a0 = nm
			a1 = buf
			a2 = capacity
			invoke plan_policy.format_bin_origin
			r0 = buf
		end
		ret
	end

align 4
// _make_default_out(arg0=target_cstr, arg1=name_cstr) -> ret0="build/<target>/<name>"
_make_default_out:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, tgt @ abi.s0, nm @ abi.s1, buf @ abi.s2, capacity @ abi.s3, tlen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			tgt = a0
			nm = a1
			a0 = tgt
			invoke sys.strlen
			tlen = r0
			a0 = nm
			invoke sys.strlen
			capacity = r0
			capacity += tlen
			capacity += 8
			a0 = capacity
			invoke sys.alloc
			buf = r0
			a0 = tgt
			a1 = nm
			a2 = buf
			a3 = capacity
			invoke plan_policy.format_default_out
			r0 = buf
		end
		ret
	end

align 4
// _first_csv_token(arg0=csv_cstr) -> ret0=first token cstr
_first_csv_token:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, src @ abi.s0
		frame save abi.lr, abi.s0, align 16
			src = a0
			invoke plan_policy.first_csv_token_len
			a1 = r0
			a0 = src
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
// is_native_executable(arg0=buf, arg1=len) -> ret0=0|1
is_native_executable:
	do
		tail_invoke plan_policy.is_native_executable
	end

align 4
// _check_conv_file(arg0=rel_path) -> ret0=cstr path if it exists under project root or cwd, else 0
_check_conv_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let rel @ abi.s0, cand @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			rel = a0
			a0 = mem64[state + sapphire.ST_PROJ_ROOT]
			if a0 ~= 0 then
				a1 = rel
				invoke sys.path_join
				cand = r0
			else
				cand = rel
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
		let a2 @ abi.arg2, a3 @ abi.arg3
		a3 = a2
		a2 = 0
		tail_invoke _resolve_build_plan_inner
	end

align 4
// resolve_build_plan_for_bin(arg0=verb, arg1=cfg, arg2=bin_ptr, arg3=plan_out) -> ret0=0(ok) | 1(err) | 2(usage)
resolve_build_plan_for_bin:
	do
		tail_invoke _resolve_build_plan_inner
	end

align 4
// _resolve_build_plan_inner(arg0=verb, arg1=cfg, arg2=forced_bin, arg3=plan_out) -> ret0=0(ok) | 1(err) | 2(usage)
_resolve_build_plan_inner:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, pl @ abi.s1, bin @ abi.s2, bin_org @ abi.s3, tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(verb: u64, from_conv: u64, hydro_path: u64, asm_path: u64), align 16
			mem64[stack + frame.verb] = a0
			cfg = a1
			bin = a2
			pl = a3
			bin_org = 0
			t0 = 0
			mem64[stack + frame.from_conv] = t0
			mem64[stack + frame.hydro_path] = t0
			mem64[stack + frame.asm_path] = t0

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
			if bin ~= 0 then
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

			tmp = mem64[cfg + cli.CFG_IN]
			if tmp ~= 0 then
				// Explicit CLI input: file on disk (or '-') wins over [bin.<name>]
				a0 = tmp
				invoke plan_policy.is_stdin_path
				if r0 == 0 then
					a0 = tmp
					invoke sys.file_exists
				end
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
					invoke plan_policy.ends_with_asm
					if r0 == 0 then
						a0 = tmp
						invoke plan_policy.ends_with_hydro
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

			// No [bin.*] declared: check conventional src/main.hydro and src/main.asm
			addr.near @a0, _pl_conv_entry
			invoke _check_conv_file
			mem64[stack + frame.hydro_path] = r0
			addr.near @a0, _pl_conv_asm
			invoke _check_conv_file
			mem64[stack + frame.asm_path] = r0
			t0 = mem64[stack + frame.hydro_path]
			t1 = mem64[stack + frame.asm_path]
			if t0 ~= 0 then
				if t1 ~= 0 then
					a0 = 2
					addr.near @a1, _pl_err_both_conv
					invoke sys.write_cstr
					r0 = 2
					goto .rpl_ret
				end
				mem64[pl + BP_ENTRY] = t0
				addr.near @t0, _pl_org_conv
				mem64[pl + BP_ENTRY_ORIGIN] = t0
				t0 = 1
				mem64[stack + frame.from_conv] = t0
				goto .rpl_entry_done
			elseif t1 ~= 0 then
				mem64[pl + BP_ENTRY] = t1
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
			invoke plan_policy.ends_with_hydro
			mem64[pl + BP_IS_HYDRO] = r0

			// Resolve policy in Hydro; materialize only selected CSV tokens and bin origins.
			a0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_TARGET
			a0 &= t1
			a1 = mem64[state + sapphire.ST_ABI_NAME]
			if a0 ~= 0 then
				if a1 == 0 then
					t0 = mem64[state + sapphire.ST_ARCH]
					if t0 == sapphire.ARCH_AARCH64 then
						addr.near @a1, _pl_tgt_aarch64
					else
						addr.near @a1, _pl_tgt_x86
					end
				end
			end
			a2 = bin
			a3 = 0
			if bin ~= 0 then
				a3 = mem64[bin + toml.BT_TARGETS]
			end
			a4 = mem64[state + sapphire.ST_PROJ_TARGETS]
			addr.near @a5, _pl_abi_host
			invoke plan_policy.resolve_target_policy
			tmp = r1
			if tmp == plan_policy.ORIGIN_BIN then
				goto .target_csv
			elseif tmp == plan_policy.ORIGIN_PROJECT then
				.target_csv:
				a0 := r0
				invoke _first_csv_token
				mem64[pl + BP_TARGET] = r0
				a0 := r0
				invoke cli.is_valid_target
				if r0 == 0 then
					a0 = 2
					addr.near @a1, _pl_err_bad_tgt
					invoke sys.write_cstr
					r0 = 1
					goto .rpl_ret
				end
				r0 = mem64[pl + BP_TARGET]
			end
			mem64[pl + BP_TARGET] = r0
			a0 = tmp
			a1 = bin_org
			invoke _policy_origin
			mem64[pl + BP_TARGET_ORIGIN] = r0

			a0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_OPT
			a0 &= t1
			a1 = mem64[state + sapphire.ST_OPT_LEVEL]
			a2 = bin
			a3 = 0
			if bin ~= 0 then
				a3 = mem64[bin + toml.BT_OPT]
			end
			a4 = mem64[state + sapphire.ST_PROJ_OPT]
			invoke plan_policy.resolve_opt_policy
			mem64[pl + BP_OPT] = r0
			a0 = r1
			a1 = bin_org
			invoke _policy_origin
			mem64[pl + BP_OPT_ORIGIN] = r0

			a0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_PRUNE
			a0 &= t1
			a1 = mem64[state + sapphire.ST_GC_ENABLED]
			a2 = bin
			a3 = 0
			if bin ~= 0 then
				a3 = mem64[bin + toml.BT_PRUNE]
			end
			a4 = mem64[state + sapphire.ST_PROJ_PRUNE]
			invoke plan_policy.resolve_prune_policy
			mem64[pl + BP_PRUNE] = r0
			a0 = r1
			a1 = bin_org
			invoke _policy_origin
			mem64[pl + BP_PRUNE_ORIGIN] = r0

			a0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_DEBUG
			a0 &= t1
			a1 = bin
			a2 = 0
			if bin ~= 0 then
				a2 = mem64[bin + toml.BT_SIDECAR]
			end
			invoke plan_policy.resolve_sidecar_policy
			mem64[pl + BP_SIDECAR] = r0
			a0 = r1
			a1 = bin_org
			invoke _policy_origin
			mem64[pl + BP_SIDECAR_ORIGIN] = r0

			a0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_EXP_EMIT
			a0 &= t1
			a1 = mem64[state + sapphire.ST_OUT_FMT]
			a2 = bin
			a3 = 0
			if bin ~= 0 then
				a3 = mem64[bin + toml.BT_EMIT]
			end
			invoke plan_policy.resolve_emit_policy
			mem64[pl + BP_EMIT] = r0
			a0 = r1
			a1 = bin_org
			invoke _policy_origin
			mem64[pl + BP_EMIT_ORIGIN] = r0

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
					a0 = mem64[state + sapphire.ST_OUT_FMT]
					invoke plan_policy.default_out_filename
					mem64[pl + BP_OUT_PATH] = r0
					addr.near @t0, _pl_org_builtin
					mem64[pl + BP_OUT_ORIGIN] = t0
				end
			end

			a0 = mem64[state + sapphire.ST_CHK_PROFILE]
			invoke plan_policy.check_profile_str
			mem64[pl + BP_PROFILE] = r0

			// 8. Cache, pass-skipping, and worker explainability
			t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
			t1 = t0
			t1 &= sapphire.CACHEF_DISABLED
			if t1 == 0 then
				t1 = 1
			else
				t1 = 0
			end
			mem64[pl + BP_CACHE_ENABLED] = t1

			t1 = t0
			t1 &= sapphire.CACHEF_NO_IMG_CACHE
			if t1 ~= 0 then
				t1 = 1
			end
			mem64[pl + BP_CACHE_NO_IMG] = t1

			t1 = t0
			t1 &= sapphire.CACHEF_FORCE_ALL_PASSES
			if t1 ~= 0 then
				t1 = 1
			end
			mem64[pl + BP_FORCE_ALL_PASSES] = t1

			t1 = t0
			t1 &= sapphire.CACHEF_SCHED_REVERSE
			if t1 ~= 0 then
				t1 = 1
			end
			mem64[pl + BP_SCHED_REVERSE] = t1

			a0 = mem64[state + sapphire.ST_HYDRO_LOWER_MODE]
			invoke plan_policy.lowering_mode_str
			mem64[pl + BP_LOWERING_MODE] = r0
			t0 = mem64[state + sapphire.ST_GEN_ASM_BYTES]
			mem64[pl + BP_GEN_ASM_BYTES] = t0
			t0 = mem64[state + sapphire.ST_GEN_PARSE_ENTRIES]
			mem64[pl + BP_GEN_PARSE_ENTRIES] = t0
			t0 = mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES]
			mem64[pl + BP_HANDWRITTEN_PARSE_ENTRIES] = t0
			t0 = mem64[state + sapphire.ST_DIRECT_HYDRO_MODS]
			mem64[pl + BP_DIRECT_HYDRO_MODS] = t0

			t0 = mem64[state + sapphire.ST_CACHE_DIR]
			if t0 ~= 0 then
				mem64[pl + BP_CACHE_DIR] = t0
			else
				a0 = mem64[pl + BP_PROJ_ROOT]
				if a0 ~= 0 then
					addr.near @a1, _pl_def_cache_dir
					invoke sys.path_join
					mem64[pl + BP_CACHE_DIR] = r0
				else
					addr.near @t0, _pl_def_cache_dir
					mem64[pl + BP_CACHE_DIR] = t0
				end
			end

			t0 = mem64[pl + BP_CACHE_ENABLED]
			if t0 == 0 then
				tmp = sapphire.CSTAT_DISABLED
			else
				tmp = mem64[state + sapphire.ST_CACHE_STATUS]
			end
			a0 = tmp
			invoke plan_policy.cache_status_str
			mem64[pl + BP_CACHE_STATUS] = r0

			t0 = mem64[state + sapphire.ST_CACHE_MISS_REASON]
			if t0 ~= 0 then
				mem64[pl + BP_CACHE_REASON] = t0
			else
				a0 = tmp
				invoke plan_policy.cache_default_reason
				mem64[pl + BP_CACHE_REASON] = r0
			end

			t0 = mem64[state + sapphire.ST_CACHE_IMG_HIT]
			mem64[pl + BP_OBS_IMAGE_HIT] = t0
			t0 = mem64[state + sapphire.ST_CACHE_FRAG_HITS]
			mem64[pl + BP_OBS_FRAG_HITS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_FRAG_MISSES]
			mem64[pl + BP_OBS_FRAG_MISSES] = t0
			t0 = mem64[state + sapphire.ST_CACHE_LOWERED_FNS]
			mem64[pl + BP_OBS_LOWERED_FNS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_ENCODED_FNS]
			mem64[pl + BP_OBS_ENCODED_FNS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_REUSED_FNS]
			mem64[pl + BP_OBS_REUSED_FNS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_RELINKED_FNS]
			mem64[pl + BP_OBS_RELINKED_FNS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_REPROVED]
			mem64[pl + BP_OBS_REPROVED_FNS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_PROOF_HITS]
			mem64[pl + BP_OBS_PROOF_HITS] = t0
			t0 = mem64[state + sapphire.ST_PAR_FN_WORKERS]
			mem64[pl + BP_OBS_WORKERS_USED] = t0

			t0 = mem64[state + sapphire.ST_OPT_FACTS]
			mem64[pl + BP_OPT_FACTS] = t0
			t0 = mem64[state + sapphire.ST_OPT_SKIPPED]
			mem64[pl + BP_OPT_SKIPPED] = t0

			a0 = mem64[state + sapphire.ST_JOBS]
			mem64[pl + BP_JOBS_REQUESTED] = a0
			invoke plan_policy.worker_mode_str
			mem64[pl + BP_WORKER_MODE] = r0

			// 9. Solver backend & identity explainability
			t0 = mem64[cfg + cli.CFG_SOLVER]
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_TOOLS_UNOWN]
			end
			if t0 ~= 0 then
				addr.near @t1, _pl_sb_external
				mem64[pl + BP_SOLVER_BACKEND] = t1
				mem64[pl + BP_SOLVER_ID] = t0
			else
				invoke unown_solver.is_available
				if r0 ~= 0 then
					addr.near @t1, _pl_sb_embedded
					mem64[pl + BP_SOLVER_BACKEND] = t1
					invoke unown_solver.identity
					mem64[pl + BP_SOLVER_ID] = r0
				else
					addr.near @t1, _pl_sb_none
					mem64[pl + BP_SOLVER_BACKEND] = t1
					t0 = 0
					mem64[pl + BP_SOLVER_ID] = t0
				end
			end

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
// _write_facts_json_fd(arg0=fd, arg1=facts_mask)
_write_facts_json_fd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let fd @ abi.s0, mask @ abi.s1, emitted @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			fd = a0
			mask = a1
			emitted = 0
			t0 = mask
			t0 &= sapphire.OPTF_HAS_SUGAR
			if t0 ~= 0 then
				a0 = fd
				addr.near @a1, _pl_jf_sugar
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_CALLS
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				addr.near @a1, _pl_jf_calls
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_BRANCHES
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				addr.near @a1, _pl_jf_branches
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_HIGH_REGS
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				addr.near @a1, _pl_jf_high_regs
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_LOOPS
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				addr.near @a1, _pl_jf_loops
				invoke sys.write_cstr
			end
		end
		ret
	end

align 4
// _write_skipped_fd(arg0=fd, arg1=skipped_mask, arg2=quoted: 1=JSON, 0=human)
_write_skipped_fd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let fd @ abi.s0, mask @ abi.s1, quoted @ abi.s2, emitted @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			fd = a0
			mask = a1
			quoted = a2
			emitted = 0
			if mask == 0 then
				if quoted == 0 then
					a0 = fd
					addr.near @a1, _pl_opt_none
					invoke sys.write_cstr
				end
				goto .wsf_ret
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_CFG
			if t0 ~= 0 then
				a0 = fd
				if quoted ~= 0 then
					addr.near @a1, _pl_js_cfg
				else
					addr.near @a1, _pl_hs_cfg
				end
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_INLINE
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				if quoted ~= 0 then
					addr.near @a1, _pl_js_inline
				else
					addr.near @a1, _pl_hs_inline
				end
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_PEEPHOLE
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				if quoted ~= 0 then
					addr.near @a1, _pl_js_peephole
				else
					addr.near @a1, _pl_hs_peephole
				end
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_BRANCH_INV
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				if quoted ~= 0 then
					addr.near @a1, _pl_js_branch_inv
				else
					addr.near @a1, _pl_hs_branch_inv
				end
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_JUMP_THREAD
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				if quoted ~= 0 then
					addr.near @a1, _pl_js_jump_thread
				else
					addr.near @a1, _pl_hs_jump_thread
				end
				invoke sys.write_cstr
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_LOWREG
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				if quoted ~= 0 then
					addr.near @a1, _pl_js_lowreg
				else
					addr.near @a1, _pl_hs_lowreg
				end
				invoke sys.write_cstr
			end
			.wsf_ret:
		end
		ret
	end

align 4
// print_plan_human(arg0=fd, arg1=BuildPlan*)
print_plan_human:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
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

			a0 = fd
			addr.near @a1, _pl_h_embedded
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

			// cache:         enabled (<dir>) [status: <status>, reason: <reason>] (or disabled)
			a0 = fd
			addr.near @a1, _pl_h_cache
			invoke sys.write_cstr
			t0 = mem64[pl + BP_CACHE_ENABLED]
			if t0 ~= 0 then
				a0 = fd
				addr.near @a1, _pl_h_enabled_lp
				invoke sys.write_cstr
				a0 = fd
				a1 = mem64[pl + BP_CACHE_DIR]
				invoke sys.write_cstr
				a0 = fd
				addr.near @a1, _pl_h_rp_stat
				invoke sys.write_cstr
			else
				a0 = fd
				addr.near @a1, _pl_h_disabled_stat
				invoke sys.write_cstr
			end
			a0 = fd
			a1 = mem64[pl + BP_CACHE_STATUS]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_reason
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_CACHE_REASON]
			invoke sys.write_cstr
			t0 = mem64[pl + BP_CACHE_NO_IMG]
			if t0 ~= 0 then
				a0 = fd
				addr.near @a1, _pl_h_no_img
				invoke sys.write_cstr
			end
			a0 = fd
			addr.near @a1, _pl_h_rbrack_nl
			invoke sys.write_cstr

			// observed:      image_hit=<bool>, fragment_hits=N, fragment_misses=N, lowered_fns=N, encoded_fns=N, reused_fns=N, relinked_fns=N, reproved_fns=N, proof_hits=N, workers_used=N
			a0 = fd
			addr.near @a1, _pl_h_obs
			invoke sys.write_cstr
			t0 = mem64[pl + BP_OBS_IMAGE_HIT]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_obs_fh
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_FRAG_HITS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_fm
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_FRAG_MISSES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_lf
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_LOWERED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_ef
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_ENCODED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_rf
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_REUSED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_rl
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_RELINKED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_rp
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_REPROVED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_ph
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_PROOF_HITS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_obs_wu
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_WORKERS_USED]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_nl
			invoke sys.write_cstr

			// passes:        <normal|force-all> (skipped: <list|none>)
			a0 = fd
			addr.near @a1, _pl_h_passes
			invoke sys.write_cstr
			t0 = mem64[pl + BP_FORCE_ALL_PASSES]
			if t0 ~= 0 then
				addr.near @a1, _pl_h_force_all
			else
				addr.near @a1, _pl_h_normal
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_skipped
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT_SKIPPED]
			a2 = 0
			invoke _write_skipped_fd
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			// workers:       <N|auto> (<serial|auto|parallel>)
			a0 = fd
			addr.near @a1, _pl_h_workers
			invoke sys.write_cstr
			t0 = mem64[pl + BP_JOBS_REQUESTED]
			if t0 == 0 then
				a0 = fd
				addr.near @a1, _pl_wm_auto
				invoke sys.write_cstr
			else
				a0 = fd
				a1 = t0
				invoke sys.write_dec
			end
			a0 = fd
			addr.near @a1, _pl_h_sp_lp
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_WORKER_MODE]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_h_close
			invoke sys.write_cstr

			// lowering_mode: <direct|direct_strict>
			a0 = fd
			addr.near @a1, _pl_h_lmode
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_LOWERING_MODE]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_nl
			invoke sys.write_cstr

			// origin:        gen_asm_bytes=N, gen_parse_entries=N, handwritten_parse_entries=N, direct_hydro_mods=N
			a0 = fd
			addr.near @a1, _pl_h_origin
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_GEN_ASM_BYTES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_gpe
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_GEN_PARSE_ENTRIES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_hpe
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_HANDWRITTEN_PARSE_ENTRIES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_h_dhm
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_DIRECT_HYDRO_MODS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_nl
			invoke sys.write_cstr

			// solver_backend: <embedded|external|none>
			a0 = fd
			addr.near @a1, _pl_h_sback
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_SOLVER_BACKEND]
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_nl
			invoke sys.write_cstr

			// solver_id:      <id|none>
			a0 = fd
			addr.near @a1, _pl_h_sid
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_SOLVER_ID]
			if a1 == 0 then
				addr.near @a1, _pl_sb_none
			end
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_nl
			invoke sys.write_cstr
		end
		ret
	end

align 4
// _print_plan_json_obj(arg0=fd, arg1=BuildPlan*) — emits JSON object without trailing newline
_print_plan_json_obj:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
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

			a0 = fd
			addr.near @a1, _pl_j_embedded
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

			// ,"cache":{"enabled":...,"dir":...,"status":...,"reason":...}
			a0 = fd
			addr.near @a1, _pl_j_k_cache
			invoke sys.write_cstr
			t0 = mem64[pl + BP_CACHE_ENABLED]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_j_k_cdir
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_CACHE_DIR]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_cstat
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_CACHE_STATUS]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_crsn
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_CACHE_REASON]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_cnoimg
			invoke sys.write_cstr
			t0 = mem64[pl + BP_CACHE_NO_IMG]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_j_k_obs
			invoke sys.write_cstr
			t0 = mem64[pl + BP_OBS_IMAGE_HIT]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_j_k_ofh
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_FRAG_HITS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_ofm
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_FRAG_MISSES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_olf
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_LOWERED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_oef
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_ENCODED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_orf
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_REUSED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_orl
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_RELINKED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_orp
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_REPROVED_FNS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_oph
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_PROOF_HITS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_owu
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OBS_WORKERS_USED]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_rbrace
			invoke sys.write_cstr

			// },"passes":{"force_all":...,"facts_mask":...,"facts":[...],"skipped_mask":...,"skipped":[...]}
			a0 = fd
			addr.near @a1, _pl_j_k_passes
			invoke sys.write_cstr
			t0 = mem64[pl + BP_FORCE_ALL_PASSES]
			if t0 ~= 0 then
				addr.near @a1, _pl_true
			else
				addr.near @a1, _pl_false
			end
			a0 = fd
			invoke sys.write_cstr
			a0 = fd
			addr.near @a1, _pl_j_k_fmask
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT_FACTS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_facts
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT_FACTS]
			invoke _write_facts_json_fd
			a0 = fd
			addr.near @a1, _pl_j_k_smask
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT_SKIPPED]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_skip
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_OPT_SKIPPED]
			a2 = 1
			invoke _write_skipped_fd

			// ]},"workers":{"requested":...,"mode":...}}
			a0 = fd
			addr.near @a1, _pl_j_k_workers
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_JOBS_REQUESTED]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_wmode
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_WORKER_MODE]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_lmode
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_LOWERING_MODE]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_gab
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_GEN_ASM_BYTES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_gpe
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_GEN_PARSE_ENTRIES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_hpe
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_HANDWRITTEN_PARSE_ENTRIES]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_dhm
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_DIRECT_HYDRO_MODS]
			invoke sys.write_dec
			a0 = fd
			addr.near @a1, _pl_j_k_sb
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_SOLVER_BACKEND]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_sid
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[pl + BP_SOLVER_ID]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_rbrace
			invoke sys.write_cstr
		end
		ret
	end

align 4
// print_plan_json(arg0=fd, arg1=BuildPlan*)
print_plan_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let fd @ abi.s0
		frame save abi.lr, abi.s0, align 16
			fd = a0
			invoke _print_plan_json_obj
			a0 = fd
			addr.near @a1, _pl_nl
			invoke sys.write_cstr
		end
		ret
	end

align 4
// _check_path_in_list(arg0=list, arg1=len, arg2=canon_path) -> ret0=0(not found)|1(found)
_check_path_in_list:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let list @ abi.s0, len @ abi.s1, path @ abi.s2, idx @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			list = a0
			len = a1
			path = a2
			idx = 0
			while idx <u len do
				a0 = path
				a1 = mem64[list + idx * 8]
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .cpil_ret
				end
				idx += 1
			end
			r0 = 0
			.cpil_ret:
		end
		ret
	end

align 4
// _append_defogger_ext(arg0=path) -> ret0=newly allocated "<path>.defogger" cstr
_append_defogger_ext:
	do
		let a0 @ abi.arg0, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, slen @ abi.s1, out @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			path = a0
			invoke sys.strlen
			slen = r0
			a0 = slen
			a0 += 10
			invoke sys.alloc
			out = r0
			t0 = 0
			while t0 <u slen do
				t1:32 = mem8[path + t0]
				mem8[out + t0] = t1:32
				t0 += 1
			end
			addr.near @a2, _pl_dot_defogger
			t0 = 0
			while t0 <u 10 do
				t1:32 = mem8[a2 + t0]
				mem8[out + slen] = t1:32
				slen += 1
				t0 += 1
			end
			r0 = out
		end
		ret
	end

align 4
// validate_multi_plans(arg0=plans, arg1=cnt) -> ret0=0(ok)|2(collide)
// Rejects colliding outputs (including generated .defogger sidecars) and outputs colliding with any bin entry.
validate_multi_plans:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let plans @ abi.s0, cnt @ abi.s1, idx @ abi.s2, path @ abi.s3, pl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(entries: u64, seen: u64, seen_len: u64), align 16
			plans = a0
			cnt = a1
			a0 = cnt
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.entries] = r0
			a0 = cnt
			a0 <<= 4
			invoke sys.alloc
			mem64[stack + frame.seen] = r0
			t0 = 0
			mem64[stack + frame.seen_len] = t0

			// Pass 1: canonicalize every bin's source entry path
			idx = 0
			while idx <u cnt do
				movi @t0, BP_SIZE
				pl = idx
				pl *= t0
				pl += plans
				a0 = mem64[pl + BP_ENTRY]
				invoke sys.canon_path
				t0 = mem64[stack + frame.entries]
				mem64[t0 + idx * 8] = r0
				idx += 1
			end

			// Pass 2: validate each bin's primary output and optional sidecar output
			idx = 0
			while idx <u cnt do
				movi @t0, BP_SIZE
				pl = idx
				pl *= t0
				pl += plans
				a0 = mem64[pl + BP_OUT_PATH]
				invoke sys.canon_path
				path = r0
				a0 = mem64[stack + frame.entries]
				a1 = cnt
				a2 = path
				invoke _check_path_in_list
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, _pl_err_out_entry
					invoke sys.write_cstr
					a0 = 2
					a1 = path
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, _pl_nl
					invoke sys.write_cstr
					r0 = 2
					goto .vmp_ret
				end
				a0 = mem64[stack + frame.seen]
				a1 = mem64[stack + frame.seen_len]
				a2 = path
				invoke _check_path_in_list
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, _pl_err_collide
					invoke sys.write_cstr
					a0 = 2
					a1 = path
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, _pl_nl
					invoke sys.write_cstr
					r0 = 2
					goto .vmp_ret
				end
				t0 = mem64[stack + frame.seen]
				t1 = mem64[stack + frame.seen_len]
				mem64[t0 + t1 * 8] = path
				t1 += 1
				mem64[stack + frame.seen_len] = t1

				t0 = mem64[pl + BP_SIDECAR]
				if t0 ~= 0 then
					a0 = mem64[pl + BP_OUT_PATH]
					invoke _append_defogger_ext
					a0 := r0
					invoke sys.canon_path
					path = r0
					a0 = mem64[stack + frame.entries]
					a1 = cnt
					a2 = path
					invoke _check_path_in_list
					if r0 ~= 0 then
						a0 = 2
						addr.near @a1, _pl_err_out_entry
						invoke sys.write_cstr
						a0 = 2
						a1 = path
						invoke sys.write_cstr
						a0 = 2
						addr.near @a1, _pl_nl
						invoke sys.write_cstr
						r0 = 2
						goto .vmp_ret
					end
					a0 = mem64[stack + frame.seen]
					a1 = mem64[stack + frame.seen_len]
					a2 = path
					invoke _check_path_in_list
					if r0 ~= 0 then
						a0 = 2
						addr.near @a1, _pl_err_collide
						invoke sys.write_cstr
						a0 = 2
						a1 = path
						invoke sys.write_cstr
						a0 = 2
						addr.near @a1, _pl_nl
						invoke sys.write_cstr
						r0 = 2
						goto .vmp_ret
					end
					t0 = mem64[stack + frame.seen]
					t1 = mem64[stack + frame.seen_len]
					mem64[t0 + t1 * 8] = path
					t1 += 1
					mem64[stack + frame.seen_len] = t1
				end
				idx += 1
			end
			r0 = 0
			.vmp_ret:
		end
		ret
	end

align 4
// print_multi_plan_human(arg0=fd, arg1=cfg) -> ret0=0(ok) | 1(err) | 2(usage)
print_multi_plan_human:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let fd @ abi.s0, cfg @ abi.s1, plans @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			fd = a0
			cfg = a1
			t0 = mem64[cfg + cli.CFG_OUT]
			if t0 ~= 0 then
				a0 = 2
				addr.near @a1, _pl_err_multi_out
				invoke sys.write_cstr
				r0 = 2
				goto .pmh_ret
			end
			cnt = mem64[state + sapphire.ST_BIN_LEN]
			if cnt == 0 then
				r0 = 2
				goto .pmh_ret
			end
			movi @t0, BP_SIZE
			a0 = cnt
			a0 *= t0
			invoke sys.alloc
			plans = r0
			idx = 0
			while idx <u cnt do
				a0 = idx
				invoke toml.get_bin_at
				a2 := r0
				movi @t0, BP_SIZE
				a3 = idx
				a3 *= t0
				a3 += plans
				movi @a0, cli.VERB_PLAN
				a1 = cfg
				invoke resolve_build_plan_for_bin
				if r0 ~= 0 then
					goto .pmh_ret
				end
				idx += 1
			end
			a0 = plans
			a1 = cnt
			invoke validate_multi_plans
			if r0 ~= 0 then
				goto .pmh_ret
			end
			idx = 0
			while idx <u cnt do
				if idx >u 0 then
					a0 = fd
					addr.near @a1, _pl_nl
					invoke sys.write_cstr
				end
				a0 = fd
				movi @t0, BP_SIZE
				a1 = idx
				a1 *= t0
				a1 += plans
				invoke print_plan_human
				idx += 1
			end
			r0 = 0
			.pmh_ret:
		end
		ret
	end

align 4
// print_multi_plan_json(arg0=fd, arg1=cfg) -> ret0=0(ok) | 1(err) | 2(usage)
print_multi_plan_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let fd @ abi.s0, cfg @ abi.s1, plans @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			fd = a0
			cfg = a1
			t0 = mem64[cfg + cli.CFG_OUT]
			if t0 ~= 0 then
				a0 = 2
				addr.near @a1, _pl_err_multi_out
				invoke sys.write_cstr
				r0 = 2
				goto .pmj_ret
			end
			cnt = mem64[state + sapphire.ST_BIN_LEN]
			if cnt == 0 then
				r0 = 2
				goto .pmj_ret
			end
			movi @t0, BP_SIZE
			a0 = cnt
			a0 *= t0
			invoke sys.alloc
			plans = r0
			idx = 0
			while idx <u cnt do
				a0 = idx
				invoke toml.get_bin_at
				a2 := r0
				movi @t0, BP_SIZE
				a3 = idx
				a3 *= t0
				a3 += plans
				movi @a0, cli.VERB_PLAN
				a1 = cfg
				invoke resolve_build_plan_for_bin
				if r0 ~= 0 then
					goto .pmj_ret
				end
				idx += 1
			end
			a0 = plans
			a1 = cnt
			invoke validate_multi_plans
			if r0 ~= 0 then
				goto .pmj_ret
			end
			a0 = fd
			addr.near @a1, _pl_j_k_man
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[state + sapphire.ST_PROJ_MANIFEST]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_root
			invoke sys.write_cstr
			a0 = fd
			a1 = mem64[state + sapphire.ST_PROJ_ROOT]
			invoke _write_json_str
			a0 = fd
			addr.near @a1, _pl_j_k_plans
			invoke sys.write_cstr
			idx = 0
			while idx <u cnt do
				if idx >u 0 then
					a0 = fd
					addr.near @a1, _pl_comma
					invoke sys.write_cstr
				end
				a0 = fd
				movi @t0, BP_SIZE
				a1 = idx
				a1 *= t0
				a1 += plans
				invoke _print_plan_json_obj
				idx += 1
			end
			a0 = fd
			addr.near @a1, _pl_j_multi_end
			invoke sys.write_cstr
			r0 = 0
			.pmj_ret:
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
// _buf_append_u64(arg0=buf, arg1=pos, arg2=cap, arg3=val) -> ret0=new_pos
_buf_append_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let q @ abi.ret0, ten @ abi.t0, ptr @ abi.t1
		let buf @ abi.s0, pos @ abi.s1, cap @ abi.s2, val @ abi.s3, n @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(digs: u8[24]), align 16
			buf = a0
			pos = a1
			cap = a2
			val = a3
			n = 0
			addr_stack @ptr, frame.digs
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @a2, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
				end
				a2:32 += '0'
				mem8[ptr + n] = a2:32
				n += 1
				val = q
			until val == 0
			while n >u 0 do
				n -= 1
				a2:32 = mem8[ptr + n]
				if pos <u cap then
					mem8[buf + pos] = a2:32
					pos += 1
				end
			end
			q = pos
		end
		ret
	end

align 4
// _buf_append_facts_json(arg0=buf, arg1=pos, arg2=cap, arg3=mask) -> ret0=new_pos
_buf_append_facts_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let buf @ abi.s0, pos @ abi.s1, cap @ abi.s2, mask @ abi.s3, emitted @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			pos = a1
			cap = a2
			mask = a3
			emitted = 0
			t0 = mask
			t0 &= sapphire.OPTF_HAS_SUGAR
			if t0 ~= 0 then
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_jf_sugar
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_CALLS
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_jf_calls
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_BRANCHES
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_jf_branches
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_HIGH_REGS
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_jf_high_regs
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTF_HAS_LOOPS
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_jf_loops
				invoke sys.buf_append_cstr
				pos = r0
			end
			r0 = pos
		end
		ret
	end

align 4
// _buf_append_skipped_json(arg0=buf, arg1=pos, arg2=cap, arg3=mask) -> ret0=new_pos
_buf_append_skipped_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let buf @ abi.s0, pos @ abi.s1, cap @ abi.s2, mask @ abi.s3, emitted @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			pos = a1
			cap = a2
			mask = a3
			emitted = 0
			t0 = mask
			t0 &= sapphire.OPTSKIP_CFG
			if t0 ~= 0 then
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_js_cfg
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_INLINE
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_js_inline
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_PEEPHOLE
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_js_peephole
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_BRANCH_INV
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_js_branch_inv
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_JUMP_THREAD
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_js_jump_thread
				invoke sys.buf_append_cstr
				pos = r0
				emitted = 1
			end
			t0 = mask
			t0 &= sapphire.OPTSKIP_LOWREG
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				addr.near @a3, _pl_js_lowreg
				invoke sys.buf_append_cstr
				pos = r0
			end
			r0 = pos
		end
		ret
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

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_embedded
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

			// ,"cache":{"enabled":...,"dir":...,"status":...,"reason":...}
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_cache
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[pl + BP_CACHE_ENABLED]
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
			addr.near @a3, _pl_j_k_cdir
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_CACHE_DIR]
			invoke _buf_append_json_str
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_cstat
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_CACHE_STATUS]
			invoke _buf_append_json_str
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_crsn
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_CACHE_REASON]
			invoke _buf_append_json_str
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_cnoimg
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[pl + BP_CACHE_NO_IMG]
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
			addr.near @a3, _pl_j_k_obs
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[pl + BP_OBS_IMAGE_HIT]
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
			addr.near @a3, _pl_j_k_ofh
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_FRAG_HITS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_ofm
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_FRAG_MISSES]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_olf
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_LOWERED_FNS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_oef
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_ENCODED_FNS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_orf
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_REUSED_FNS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_orl
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_RELINKED_FNS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_orp
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_REPROVED_FNS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_oph
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_PROOF_HITS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_owu
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OBS_WORKERS_USED]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_rbrace
			invoke sys.buf_append_cstr
			pos = r0

			// },"passes":{"force_all":...,"facts_mask":...,"facts":[...],"skipped_mask":...,"skipped":[...]}
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_passes
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[pl + BP_FORCE_ALL_PASSES]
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
			addr.near @a3, _pl_j_k_fmask
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OPT_FACTS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_facts
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OPT_FACTS]
			invoke _buf_append_facts_json
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_smask
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OPT_SKIPPED]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_skip
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_OPT_SKIPPED]
			invoke _buf_append_skipped_json
			pos = r0

			// ]},"workers":{"requested":...,"mode":...}}
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_workers
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_JOBS_REQUESTED]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_wmode
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_WORKER_MODE]
			invoke _buf_append_json_str
			pos = r0

			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_lmode
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_LOWERING_MODE]
			invoke _buf_append_json_str
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_gab
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_GEN_ASM_BYTES]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_gpe
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_GEN_PARSE_ENTRIES]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_hpe
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_HANDWRITTEN_PARSE_ENTRIES]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_dhm
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_DIRECT_HYDRO_MODS]
			invoke _buf_append_u64
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_sb
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_SOLVER_BACKEND]
			invoke _buf_append_json_str
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_sid
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[pl + BP_SOLVER_ID]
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

align 4
// append_multi_plan_json(arg0=buf, arg1=pos, arg2=cap, arg3=cfg) -> ret0=new_pos, ret1=rc(0|1|2)
append_multi_plan_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let buf @ abi.s0, pos @ abi.s1, cap @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, plans: u64), align 16
			buf = a0
			pos = a1
			cap = a2
			mem64[stack + frame.cfg] = a3
			t0 = mem64[a3 + cli.CFG_OUT]
			if t0 ~= 0 then
				a0 = 2
				addr.near @a1, _pl_err_multi_out
				invoke sys.write_cstr
				r0 = pos
				r1 = 2
				goto .ampj_ret
			end
			cnt = mem64[state + sapphire.ST_BIN_LEN]
			if cnt == 0 then
				r0 = pos
				r1 = 2
				goto .ampj_ret
			end
			movi @t0, BP_SIZE
			a0 = cnt
			a0 *= t0
			invoke sys.alloc
			mem64[stack + frame.plans] = r0
			idx = 0
			while idx <u cnt do
				a0 = idx
				invoke toml.get_bin_at
				a2 := r0
				movi @t0, BP_SIZE
				a3 = idx
				a3 *= t0
				t0 = mem64[stack + frame.plans]
				a3 += t0
				movi @a0, cli.VERB_PLAN
				a1 = mem64[stack + frame.cfg]
				invoke resolve_build_plan_for_bin
				if r0 ~= 0 then
					r1 := r0
					r0 = pos
					goto .ampj_ret
				end
				idx += 1
			end
			a0 = mem64[stack + frame.plans]
			a1 = cnt
			invoke validate_multi_plans
			if r0 ~= 0 then
				r1 := r0
				r0 = pos
				goto .ampj_ret
			end
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_man
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = mem64[state + sapphire.ST_PROJ_MANIFEST]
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
			a3 = mem64[state + sapphire.ST_PROJ_ROOT]
			invoke _buf_append_json_str
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_k_plans
			invoke sys.buf_append_cstr
			pos = r0
			idx = 0
			while idx <u cnt do
				if idx >u 0 then
					a0 = buf
					a1 = pos
					a2 = cap
					addr.near @a3, _pl_comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				a0 = buf
				a1 = pos
				a2 = cap
				movi @t0, BP_SIZE
				a3 = idx
				a3 *= t0
				t0 = mem64[stack + frame.plans]
				a3 += t0
				invoke append_plan_json
				pos = r0
				idx += 1
			end
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, _pl_j_multi_close
			invoke sys.buf_append_cstr
			if r0 >=u cap then
				r1 = 1
				goto .ampj_ret
			end
			r1 = 0
			.ampj_ret:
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
_pl_h_profile: byte "  profile: ", 0
_pl_j_profile: byte ",\"profile\":", 0
_pl_org_cli:        byte "cli", 0
_pl_org_proj_def:   byte "project.default", 0
_pl_org_sole_bin:   byte "sole_bin", 0
_pl_org_conv:       byte "convention", 0
_pl_org_default:    byte "default", 0
_pl_org_builtin:    byte "builtin", 0
_pl_conv_entry:     byte "src/main.hydro", 0
_pl_conv_asm:       byte "src/main.asm", 0
_pl_main_nm:        byte "main", 0
_pl_indent2:        byte "  ", 0
_pl_nl:             byte "\n", 0
_pl_true:           byte "true", 0
_pl_false:          byte "false", 0

_pl_err_no_entry:   byte "error: selected binary has no entry file\n", 0
_pl_err_unk_bin:    byte "error: unknown binary or missing file: ", 0
_pl_err_avail:      byte "\nAvailable binaries:\n", 0
_pl_err_bad_def:    byte "error: [project].default references an unknown binary\n", 0
_pl_err_bad_tgt:    byte "error: unknown target (use x86, aarch64, or an ABI from 'sapphire inspect abi')\n", 0
_pl_tgt_x86:        byte "x86", 0
_pl_tgt_aarch64:    byte "aarch64", 0
_pl_err_multi_bin:  byte "error: multiple binaries declared; specify one or set [project].default:\n", 0
_pl_err_both_conv:  byte "error: both src/main.hydro and src/main.asm exist; specify an input file or declare [bin.<name>] in sapphire.toml\n", 0
_pl_err_multi_out:  byte "error: -o cannot be used when planning multiple binaries; specify a binary name\n", 0
_pl_err_collide:    byte "error: multiple binaries resolve to the same output path: ", 0
_pl_err_out_entry:  byte "error: output path collides with source entry: ", 0
_pl_dot_defogger:   byte ".defogger", 0
_pl_err_missing:    byte "error: missing input file (specify a file, a [bin.<name>], or create src/main.hydro or src/main.asm)\n", 0

_pl_h_manifest:     byte "manifest: ", 0
_pl_h_bin:          byte "bin:      ", 0
_pl_h_entry:        byte "entry:    ", 0
_pl_h_embedded:     byte "hydro_frontend: embedded (in-process)\n", 0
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
_pl_j_embedded:     byte ",\"hydro_frontend\":\"embedded\"", 0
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
_pl_j_end2:         byte "}}\n", 0
_pl_j_rbrace:       byte "}", 0
_pl_j_rbrace2:      byte "}}", 0
_pl_j_k_plans:      byte ",\"plans\":[", 0
_pl_j_multi_close:  byte "]}", 0
_pl_j_multi_end:    byte "]}\n", 0

_pl_def_cache_dir:  byte ".sapphire/cache", 0


_pl_wm_auto:        byte "auto", 0

_pl_h_cache:        byte "cache:         ", 0
_pl_h_enabled_lp:   byte "enabled (", 0
_pl_h_rp_stat:      byte ") [status: ", 0
_pl_h_disabled_stat: byte "disabled [status: ", 0
_pl_h_reason:       byte ", reason: ", 0
_pl_h_no_img:       byte ", no_image_cache: true", 0
_pl_h_rbrack_nl:    byte "]\n", 0
_pl_h_obs:          byte "observed:      image_hit=", 0
_pl_h_obs_fh:       byte ", fragment_hits=", 0
_pl_h_obs_fm:       byte ", fragment_misses=", 0
_pl_h_obs_lf:       byte ", lowered_fns=", 0
_pl_h_obs_ef:       byte ", encoded_fns=", 0
_pl_h_obs_rf:       byte ", reused_fns=", 0
_pl_h_obs_rl:       byte ", relinked_fns=", 0
_pl_h_obs_rp:       byte ", reproved_fns=", 0
_pl_h_obs_ph:       byte ", proof_hits=", 0
_pl_h_obs_wu:       byte ", workers_used=", 0
_pl_h_passes:       byte "passes:        ", 0
_pl_h_normal:       byte "normal", 0
_pl_h_force_all:    byte "force-all", 0
_pl_h_skipped:      byte " (skipped: ", 0
_pl_h_workers:      byte "workers:       ", 0
_pl_h_sp_lp:        byte " (", 0
_pl_comma:          byte ",", 0

_pl_jf_sugar:       byte "\"sugar\"", 0
_pl_jf_calls:       byte "\"calls\"", 0
_pl_jf_branches:    byte "\"branches\"", 0
_pl_jf_high_regs:   byte "\"high_regs\"", 0
_pl_jf_loops:       byte "\"loops\"", 0

_pl_js_cfg:         byte "\"cfg\"", 0
_pl_js_inline:      byte "\"inline\"", 0
_pl_js_peephole:    byte "\"peephole\"", 0
_pl_js_branch_inv:  byte "\"branch_inv\"", 0
_pl_js_jump_thread: byte "\"jump_thread\"", 0
_pl_js_lowreg:      byte "\"lowreg\"", 0

_pl_hs_cfg:         byte "cfg", 0
_pl_hs_inline:      byte "inline", 0
_pl_hs_peephole:    byte "peephole", 0
_pl_hs_branch_inv:  byte "branch_inv", 0
_pl_hs_jump_thread: byte "jump_thread", 0
_pl_hs_lowreg:      byte "lowreg", 0

_pl_j_k_cache:      byte ",\"cache\":{\"enabled\":", 0
_pl_j_k_cdir:       byte ",\"dir\":", 0
_pl_j_k_cstat:      byte ",\"status\":", 0
_pl_j_k_crsn:       byte ",\"reason\":", 0
_pl_j_k_cnoimg:     byte ",\"no_image_cache\":", 0
_pl_j_k_obs:        byte ",\"observed\":{\"image_hit\":", 0
_pl_j_k_ofh:        byte ",\"fragment_hits\":", 0
_pl_j_k_ofm:        byte ",\"fragment_misses\":", 0
_pl_j_k_olf:        byte ",\"lowered_fns\":", 0
_pl_j_k_oef:        byte ",\"encoded_fns\":", 0
_pl_j_k_orf:        byte ",\"reused_fns\":", 0
_pl_j_k_orl:        byte ",\"relinked_fns\":", 0
_pl_j_k_orp:        byte ",\"reproved_fns\":", 0
_pl_j_k_oph:        byte ",\"proof_hits\":", 0
_pl_j_k_owu:        byte ",\"workers_used\":", 0
_pl_j_k_passes:     byte "},\"passes\":{\"force_all\":", 0
_pl_j_k_fmask:      byte ",\"facts_mask\":", 0
_pl_j_k_facts:      byte ",\"facts\":[", 0
_pl_j_k_smask:      byte "],\"skipped_mask\":", 0
_pl_j_k_skip:       byte ",\"skipped\":[", 0
_pl_j_k_workers:    byte "]},\"workers\":{\"requested\":", 0
_pl_j_k_wmode:      byte ",\"mode\":", 0
_pl_h_lmode:        byte "lowering_mode: ", 0
_pl_h_origin:       byte "origin:        gen_asm_bytes=", 0
_pl_h_gpe:          byte ", gen_parse_entries=", 0
_pl_h_hpe:          byte ", handwritten_parse_entries=", 0
_pl_h_dhm:          byte ", direct_hydro_mods=", 0
_pl_j_k_lmode:      byte "},\"lowering_mode\":", 0
_pl_j_k_gab:        byte ",\"gen_asm_bytes\":", 0
_pl_j_k_gpe:        byte ",\"gen_parse_entries\":", 0
_pl_j_k_hpe:        byte ",\"handwritten_parse_entries\":", 0
_pl_j_k_dhm:        byte ",\"direct_hydro_mods\":", 0
_pl_sb_embedded:    byte "embedded", 0
_pl_sb_external:    byte "external", 0
_pl_sb_none:        byte "none", 0
_pl_h_sback:        byte "solver_backend: ", 0
_pl_h_sid:          byte "solver_id:      ", 0
_pl_j_k_sb:         byte ",\"solver_backend\":", 0
_pl_j_k_sid:        byte ",\"solver_id\":", 0
