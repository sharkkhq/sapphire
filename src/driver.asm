// Freestanding compiler driver. Host-specific operations go through sys/platform.
include once "state.asm" as st

include once "src/abi_profiles.hydro" as profiles
emit profiles.rodata
align 4
emit profiles.text

// Preserve the registry ABI used by assembly callers with live volatile registers.
contract abi_profile
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg2, flags
	stack_net 0
end
align 4
abi_profile:
	if_arch aarch64
		frame save x1, x3..x17, x30, align 16
			do
				invoke profiles.get
			end
		end
	else
		frame save rsi, rcx, r8..r11, align 16
			do
				invoke profiles.get
			end
		end
	end
	ret

contract _profile_lookup
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
align 4
_profile_lookup:
	if_arch aarch64
		frame save x4..x17, x30, align 16
			do
				invoke profiles.lookup
			end
		end
	else
		frame save r8..r11, align 16
			do
				invoke profiles.lookup
			end
		end
	end
	ret

alias lookup_abi_tag = _profile_lookup
alias abi_matches = profiles.matches
alias abi_mask = profiles.mask
alias portable_profiles = profiles.portable

include once "host/manifest.asm" as manifest
alias run_version = manifest.run_version
alias run_std_manifest = manifest.run_std_manifest
alias classify_std_layer = manifest.classify_std_layer
alias extract_asm_module_version = manifest.extract_asm_module_version

align 4
host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_argc @ abi.s0, s_argv @ abi.s1, verb @ abi.s2, in_path @ abi.s3, out_path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, dis_buf: u64, dis_len: u64, snap: u64, ti: u64, ntgts: u64, overall_rc: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64), align 16
			s_argc = a0
			s_argv = a1
			t0 = platform.HOST_RUBY
			if t0 == 0 then
				invoke sys.native_envp
				a0 := r0
				invoke cli.capture_solver_env
			end

			if s_argc <s 2 then
				t0 = platform.HOST_RUBY
				if t0 ~= 0 then
					a0 = 2
					addr.near @a1, msg_missing_verb
					invoke sys.write_cstr
					a0 = 2
					invoke cli.print_usage
					goto .exit_usage
				end
				a0 = 1
				invoke cli.print_usage
				a0 = 0
				invoke sys.exit
			end

			a0 = s_argc
			a1 = s_argv
			invoke cli.resolve_verb
			verb = r0
			if r1 ~= 0 then
				s_argc -= 1
				s_argv += 8
			end

			if verb == cli.VERB_HELP then
				a0 = 1
				invoke cli.print_usage
				a0 = 0
				invoke sys.exit
			end

			t1 := verb
			t1 &= cli.VERB_HELP_ALL
			if t1 ~= 0 then
				a0 = 1
				invoke cli.print_usage_all
				a0 = 0
				invoke sys.exit
			end

			t0 = platform.HOST_RUBY
			if t0 ~= 0 then
				match verb
					when cli.VERB_BUILD, cli.VERB_CHECK, cli.VERB_ADVISE, cli.VERB_DISASM, cli.VERB_EXPAND then
					else
						t1 = cli.VERB_EXPORT >> 16
						t1 <<= 16
						if verb ~= t1 then
							movi @t1, cli.VERB_PLAN
							if verb ~= t1 then
								goto .bad_verb
							end
						end
				end
			end
			if verb == cli.VERB_NONE then
				.bad_verb:
				a0 = 2
				addr.near @a1, msg_bad_verb
				t0 = platform.HOST_RUBY
				if t0 ~= 0 then
					addr.near @a1, msg_ruby_bad_verb
				end
				invoke sys.write_cstr
				a0 = 2
				invoke cli.print_usage
				goto .exit_usage
			end

			a0 = cli.CFG_SIZE
			invoke sys.alloc
			mem64[stack + frame.cfg] = r0

			a0 = verb
			a1 = s_argc
			a2 = s_argv
			a3 = mem64[stack + frame.cfg]
			invoke cli.parse_verb_args
			if r0 == cli.PARSE_HELP then
				a0 = 1
				t0 = platform.HOST_RUBY
				if t0 ~= 0 then
					invoke cli.print_usage
				else
					a1 = verb
					invoke cli.print_verb_help
				end
				a0 = 0
				invoke sys.exit
			end
			if r0 == cli.PARSE_HELP_ALL then
				a0 = 1
				invoke cli.print_usage_all
				a0 = 0
				invoke sys.exit
			end
			if r0 ~= cli.PARSE_OK then
				goto .exit_usage
			end

			t0 = mem64[stack + frame.cfg]
			in_path = mem64[t0 + cli.CFG_IN]
			out_path = mem64[t0 + cli.CFG_OUT]

			if verb == cli.VERB_VERSION then
				a0 = mem64[t0 + cli.CFG_FLAGS]
				invoke run_version
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_STD_MANIFEST then
				a0 = mem64[t0 + cli.CFG_FLAGS]
				invoke run_std_manifest
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_SIGN then
				a0 = in_path
				a1 = out_path
				a2 = mem64[t0 + cli.CFG_KEY]
				a3 = mem64[t0 + cli.CFG_TRUST]
				invoke exe_sign_cli.run_sign
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_VERIFY then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_KEY]
				a2 = mem64[t0 + cli.CFG_TRUST]
				invoke exe_sign_cli.run_verify
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_INSPECT then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_FLAGS]
				invoke exe_ops.run_inspect
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_STATUS then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_FLAGS]
				a2 = mem64[t0 + cli.CFG_SOURCE_ROOT]
				invoke exe_ops.run_status
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_UPDATE
			if verb == t1 then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_FLAGS]
				a2 = mem64[t0 + cli.CFG_SOURCE_ROOT]
				a3 = mem64[t0 + cli.CFG_OUT_DIR]
				invoke exe_ops.run_update
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_TEST
			if verb == t1 then
				a0 = t0
				invoke test_runner.run_test_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_API
			if verb == t1 then
				a0 = t0
				invoke api.run_api_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_QUERY
			if verb == t1 then
				a0 = t0
				invoke query.run_query_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_SCAFFOLD >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				invoke scaffold.run_scaffold_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_PLAN >> 16
			t1 <<= 16
			if verb == t1 then
				invoke toml.discover_and_load
				if r0 == 0 then
					goto .exit_err
				end
				invoke toml.discover_std
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				invoke cli.should_build_all_bins
				if r0 == 2 then
					goto .exit_usage
				end
				if r0 == 1 then
					a0 = 1
					a1 = mem64[stack + frame.cfg]
					t1 = mem64[a1 + cli.CFG_FLAGS]
					t1 &= cli.CFGF_JSON
					if t1 ~= 0 then
						invoke plan.print_multi_plan_json
					else
						invoke plan.print_multi_plan_human
					end
					if r0 == 2 then
						goto .exit_usage
					end
					if r0 ~= 0 then
						goto .exit_err
					end
					goto .plan_report
				end
				a0 = plan.BP_SIZE
				invoke sys.alloc
				in_path = r0
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				a2 = in_path
				invoke plan.resolve_build_plan
				if r0 == 2 then
					goto .exit_usage
				end
				if r0 ~= 0 then
					goto .exit_err
				end
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_FLAGS]
				t1 &= cli.CFGF_JSON
				a0 = 1
				a1 = in_path
				if t1 ~= 0 then
					invoke plan.print_plan_json
				else
					invoke plan.print_plan_human
				end
				.plan_report:
				invoke _emit_cache_report
				if r0 == 0 then
					goto .exit_err
				end
				a0 = 0
				invoke sys.exit
			end

			t1 = cli.VERB_FMT >> 16
			t1 <<= 16
			if verb == t1 then
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_FLAGS]
				movi @a0, cli.CFGF_FMT_ONLY
				t1 |= a0
				mem64[t0 + cli.CFG_FLAGS] = t1
			end

			t1 = cli.VERB_FIX >> 16
			t1 <<= 16
			movi @a0, cli.VERB_FMT
			if verb == t1 then
				goto .do_fix_fmt
			end
			if verb == a0 then
				.do_fix_fmt:
				invoke toml.discover_and_load
				if r0 == 0 then
					goto .exit_err
				end
				invoke toml.discover_std
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				invoke cli.apply_toml_defaults
				if r0 == 2 then
					goto .exit_usage
				end
				if r0 ~= 0 then
					goto .exit_err
				end
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_FLAGS]
				t1 &= cli.CFGF_FMT_ONLY
				if t1 ~= 0 then
					in_path = mem64[t0 + cli.CFG_IN]
					if in_path == 0 then
						a0 = 2
						addr.near @a1, msg_fmt_no_in
						invoke sys.write_cstr
						goto .exit_usage
					end
					t1 = 1
					mem64[state + st.ST_COLLECT_ADV] = t1
					a0 = st.ADVF_FMT
					t1 = mem64[t0 + cli.CFG_FLAGS]
					a1 = t1
					a1 &= cli.CFGF_WRITE
					if a1 ~= 0 then
						a0 |= st.ADVF_FIX
					end
					a1 = t1
					a1 &= cli.CFGF_JSON
					if a1 ~= 0 then
						movi @a2, st.ADVF_JSON
						a0 |= a2
					end
					a1 = mem64[state + st.ST_ADV_FLAGS]
					a1 &= st.ADVF_DIFF
					a0 |= a1
					mem64[state + st.ST_ADV_FLAGS] = a0
					in_path = mem64[t0 + cli.CFG_IN]
					out_path = mem64[t0 + cli.CFG_OUT]
					goto .do_asm_single
				end
				a0 = t0
				invoke fix.run_fix_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_SERVE >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				invoke serve.run_serve_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_PROJECT >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				invoke serve.run_project_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_PROVE >> 16
			t1 <<= 16
			if verb == t1 then
				invoke toml.discover_and_load
				if r0 == 0 then
					goto .exit_err
				end
				invoke toml.discover_std
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				invoke cli.apply_toml_defaults
				if r0 ~= 0 then
					goto .exit_err
				end
				a0 = mem64[stack + frame.cfg]
				invoke verify.run_prove_cmd
				s_argc = r0
				invoke _emit_cache_report
				if r0 == 0 then
					if s_argc == 0 then
						s_argc = 1
					end
				end
				a0 = s_argc
				invoke sys.exit
			end
			t1 = cli.VERB_EXPORT >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				addr.near @a1, classify_std_layer
				invoke export_lib.run_export_cmd
				a0 := r0
				invoke sys.exit
			end

			if verb == cli.VERB_DISASM then
				goto .do_disasm
			end

			// Common assembly pipeline for build, check, advise, expand
			invoke toml.discover_and_load
			if r0 == 0 then
				goto .exit_err
			end
			invoke toml.discover_std
			if verb == cli.VERB_BUILD then
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				invoke cli.should_build_all_bins
				if r0 == 2 then
					goto .exit_usage
				end
				if r0 == 1 then
					a0 = mem64[stack + frame.cfg]
					invoke _run_build_multi_bins
					a0 := r0
					invoke sys.exit
				end
			end
			a0 = verb
			a1 = mem64[stack + frame.cfg]
			invoke cli.apply_toml_defaults
			if r0 == 2 then
				goto .exit_usage
			end
			if r0 ~= 0 then
				goto .exit_err
			end
			t0 = mem64[stack + frame.cfg]
			in_path = mem64[t0 + cli.CFG_IN]
			out_path = mem64[t0 + cli.CFG_OUT]

			// Validate host executable requirement for `sapphire run`
			movi @t1, cli.VERB_RUN
			if verb == t1 then
				t0 = mem64[state + st.ST_OUT_FMT]
				if t0 ~= 0 then
					a0 = 2
					addr.near @a1, msg_run_nonhost
					invoke sys.write_cstr
					goto .exit_err
				end
				t0 = mem64[state + st.ST_ARCH]
				t1 = HOST_ARCH_ID
				if t0 ~= t1 then
					a0 = 2
					addr.near @a1, msg_run_nonhost
					invoke sys.write_cstr
					goto .exit_err
				end
				t0 = mem64[state + st.ST_ABI]
				t1 = HOST_ABI_ID
				if t0 ~= t1 then
					a0 = 2
					addr.near @a1, msg_run_nonhost
					invoke sys.write_cstr
					goto .exit_err
				end
				if out_path == 0 then
					addr.near @out_path, str_run_default_out
				end
			end

			// Route `sapphire check --prove` directly to verify.run_prove_cmd
			if verb == cli.VERB_CHECK then
				t1 = mem64[t0 + cli.CFG_FLAGS]
				t1 &= cli.CFGF_PROVE
				if t1 ~= 0 then
					t1 = mem64[state + st.ST_ADV_FLAGS]
					movi @a0, st.ADVF_STRICT | st.ADVF_CONTRACTS
					t1 |= a0
					mem64[state + st.ST_ADV_FLAGS] = t1
					a0 = t0
					invoke verify.run_prove_cmd
					s_argc = r0
					invoke _emit_cache_report
					if r0 == 0 then
						if s_argc == 0 then
							s_argc = 1
						end
					end
					a0 = s_argc
					invoke sys.exit
				end
			end

			// Multi-target matrix verification for `sapphire check --target t1,t2,...`
			if verb == cli.VERB_CHECK then
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_NTARGETS]
				if t1 >s 1 then
					mem64[stack + frame.ntgts] = t1
					// Warm CWD cache (and stdin if input is '-') in base slab before snapshotting
					invoke sys.getcwd
					t0:32 = mem8[in_path]
					if t0:32 == '-' then
						t0:32 = mem8[in_path + 1]
						if t0:32 == 0 then
							a0 = in_path
							invoke sys.read_file
						end
					end
					a0 = st.ST_SIZE
					invoke sys.alloc
					mem64[stack + frame.snap] = r0
					// Snapshot State AFTER snap allocation (preserves CLI/TOML/cfg/CWD/stdin in base slab)
					t0 = 0
					while t0 <u st.ST_SIZE do
						t1 = mem64[state + t0]
						mem64[r0 + t0] = t1
						t0 += 8
					end
					a0 = mem64[stack + frame.snap]
					a1 = mem64[stack + frame.cfg]
					a2 = in_path
					invoke _run_check_matrix
					s_argc = r0
					invoke _emit_cache_report
					if r0 == 0 then
						if s_argc == 0 then
							s_argc = 1
						end
					end
					a0 = s_argc
					invoke sys.exit
				end
			end

			.do_asm_single:
			a0 = verb
			a1 = mem64[stack + frame.cfg]
			a2 = in_path
			invoke _assemble_input
			if r0 == 0 then
				goto .exit_err
			end
			if verb == cli.VERB_BUILD then
				goto .do_build_out
			end
			movi @t1, cli.VERB_RUN
			if verb == t1 then
				goto .do_build_out
			end
			if verb == cli.VERB_EXPAND then
				goto .do_expand_out
			end

			// check or advise
			invoke advise.run_advise
			s_argc = r0
			a2 = mem64[state + st.ST_OUT_LEN]
			if a2 ~= 0 then
				a0 = 1
				a1 = mem64[state + st.ST_OUT_BUF]
				invoke sys.write_fd
			end
			t0 = mem64[state + st.ST_ADV_FLAGS]
			movi @t1, st.ADVF_JSON
			t0 &= t1
			if t0 ~= 0 then
				a0 = 1
				addr.near @a1, msg_mat_nl
				invoke sys.write_cstr
			end
			invoke _emit_cache_report
			if r0 == 0 then
				if s_argc == 0 then
					s_argc = 1
				end
			end
			a0 = s_argc
			invoke sys.exit

			.do_build_out:
			a0 = mem64[stack + frame.cfg]
			a1 = out_path
			invoke _emit_build_output
			if r0 == 2 then
				goto .write_err
			end
			if r0 ~= 0 then
				goto .exit_err
			end
			invoke _emit_cache_report
			if r0 == 0 then
				goto .exit_err
			end

			movi @t1, cli.VERB_RUN
			if verb == t1 then
				a0 = out_path
				invoke sys.chmod_exec
				a0 = out_path
				a1 = mem64[stack + frame.cfg]
				invoke _exec_built_run
				a0 := r0
				invoke sys.exit
			end

			a0 = 0
			invoke sys.exit

			.do_expand_out:
			a0 = mem64[state + st.ST_EXPAND_OUT]
			t1 = mem64[state + st.ST_EXPAND_NOTE_LEN]
			if t1 ~= 0 then
				invoke ext.write_expand_with_notes_to
			else
				invoke core_emit.write_expand_to
			end
			if r0 ~= 0 then
				goto .write_err
			end
			a0 = 0
			invoke sys.exit

			.do_disasm:
			a0 = in_path
			invoke sys.read_file
			if r0 == 0 then
				goto .read_err
			end
			mem64[stack + frame.dis_buf] = r0
			mem64[stack + frame.dis_len] = r1

			t0 = 0
			mem64[state + st.ST_OUT_LEN] = t0
			a0 = mem64[stack + frame.dis_buf]
			a1 = mem64[stack + frame.dis_len]
			// Auto-detect EXE1 magic (0x31455845 = "EXE1")
			if a1 >=u 4 then
				t0:32 = mem32[a0]
				movi @t1:32, 0x31455845
				if t0:32 == t1:32 then
					invoke exe_emit.disassemble
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_exe
						invoke sys.write_cstr
						a0 = 1
						invoke sys.exit
					end
					goto .dis_write
				end
			end
			t0 = mem64[state + st.ST_ARCH]
			if t0 == st.ARCH_AARCH64 then
				invoke a64_dis.disasm_buffer
			else
				invoke x86_dis.disasm_buffer
			end
			.dis_write:

			t1 = 0
			if out_path ~= 0 then
				t0:32 = mem8[out_path]
				if t0:32 == '-' then
					t0:32 = mem8[out_path + 1]
					if t0:32 == 0 then
						t1 = 1
					end
				end
			else
				t1 = 1
			end
			if t1 == 0 then
				a0 = out_path
				a1 = mem64[state + st.ST_OUT_BUF]
				a2 = mem64[state + st.ST_OUT_LEN]
				invoke sys.write_file
				if r0 ~= 0 then
					goto .write_err
				end
			else
				a2 = mem64[state + st.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + st.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			a0 = 0
			invoke sys.exit

			.read_err:
			a0 = 2
			addr.near @a1, msg_read_err
			invoke sys.write_cstr
			goto .exit_err
			.write_err:
			a0 = 2
			addr.near @a1, msg_write_err
			invoke sys.write_cstr
			.exit_err:
			a0 = 1
			invoke sys.exit
			.exit_usage:
			a0 = 2
			invoke sys.exit
		end
		ret
	end

contract _assemble_input
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

align 4
_assemble_input:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let verb @ abi.s0, cfg @ abi.s1, in_path @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			verb = a0
			cfg = a1
			in_path = a2
			if verb == cli.VERB_BUILD then
				t0 = mem64[cfg + cli.CFG_FLAGS]
				t0 &= cli.CFGF_SIGN_MACHO
				if t0 == 0 then
					t0 = mem64[state + st.ST_OUT_BUF]
					if t0 ~= 0 then
						a0 = in_path
						invoke cache.try_load_image
						if r0 ~= 0 then
							goto .done
						end
					end
				end
			end
			a0 = in_path
			invoke core_emit.assemble_file
			if r0 == 0 then
				t0 = mem64[state + st.ST_ADV_FLAGS]
				movi @t1, st.ADVF_JSON
				t0 &= t1
				if t0 ~= 0 then
					a0 = mem64[state + st.ST_ABI_NAME]
					if a0 == 0 then
						t0 = mem64[state + st.ST_ARCH]
						if t0 == st.ARCH_AARCH64 then
							addr.near @a0, str_aarch64
						else
							addr.near @a0, str_x86
						end
					end
					invoke emit_json_asm_err
					a0 = 1
					addr.near @a1, msg_mat_nl
					invoke sys.write_cstr
				end
				r0 = 0
				goto .done
			end

			if verb == cli.VERB_BUILD then
				t0 = mem64[cfg + cli.CFG_FLAGS]
				t0 &= cli.CFGF_SIGN_MACHO
				if t0 == 0 then
					t0 = mem64[state + st.ST_OUT_BUF]
					if t0 ~= 0 then
						a0 = in_path
						invoke cache.store_image
						a0 = in_path
						invoke cache.store_artifacts
					end
				end
			end
			r0 = 1
		.done:
		end
		ret
	end

contract _emit_build_output
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
_emit_build_output:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, out_path @ abi.s0
		frame save abi.lr, abi.s0, align 16
			out_path = a1
			if out_path == 0 then
				t0 = mem64[state + st.ST_OUT_FMT]
				if t0 == st.FMT_OBJECT then
					addr.near @out_path, str_default_obj
				elseif t0 == st.FMT_EXE then
					addr.near @out_path, str_default_exe
				else
					addr.near @out_path, str_default_out
				end
			end

			t0 = mem64[a0 + cli.CFG_FLAGS]
			t0 &= cli.CFGF_SIGN_MACHO
			if t0 ~= 0 then
				a0 = out_path
				invoke macho_sign.sign_out_buf
				if r0 == 0 then
					a0 = 2
					addr.near @a1, msg_macho_sign_err
					invoke sys.write_cstr
					goto .error
				end
			end

			a0 = out_path
			invoke linkplan.check_report_path
			if r0 == 0 then
				goto .error
			end
			a0 = out_path
			invoke _check_cache_report_path
			if r0 == 0 then
				goto .error
			end
			a0 = out_path
			invoke _ensure_parent_dir
			a0 = out_path
			a1 = mem64[state + st.ST_OUT_BUF]
			a2 = mem64[state + st.ST_OUT_LEN]
			invoke sys.write_file
			if r0 ~= 0 then
				goto .write_err
			end

			t0 = mem64[state + st.ST_OUT_FMT]
			if t0 == st.FMT_RAW then
				a0 = mem64[state + st.ST_OUT_BUF]
				a1 = mem64[state + st.ST_OUT_LEN]
				invoke plan.is_native_executable
				if r0 ~= 0 then
					a0 = out_path
					invoke sys.chmod_exec
				else
					a0 = out_path
					invoke sys.chmod_nonexec
				end
			else
				a0 = out_path
				invoke sys.chmod_nonexec
			end

			a0 = mem64[state + st.ST_DEFOGGER_PATH]
			if a0 ~= 0 then
				invoke debug_info.write_defogger_file
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = mem64[state + st.ST_LIST_PATH]
			if a0 ~= 0 then
				invoke core_emit.write_list_file
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = mem64[state + st.ST_MAP_PATH]
			if a0 ~= 0 then
				invoke core_emit.write_map_file
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = mem64[state + st.ST_DEP_PATH]
			if a0 ~= 0 then
				a1 = out_path
				invoke core_emit.write_depfile
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = mem64[state + st.ST_LINK_REPORT_PATH]
			if a0 ~= 0 then
				invoke linkplan.write_link_report
				if r0 ~= 0 then
					goto .write_err
				end
			end
			r0 = 0
			goto .done
		.error:
			r0 = 1
			goto .done
		.write_err:
			r0 = 2
		.done:
		end
		ret
	end

msg_multi_single_out: byte "error: single-output options (-o/--defogger/--map/--list/--deps/--link-report) cannot be used when building multiple binaries; specify a binary name\n", 0

contract _validate_bin_outputs
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
_validate_bin_outputs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, plans @ abi.s1, idx @ abi.s2, cnt @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_OUT]
			t1 = mem64[state + st.ST_DEFOGGER_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_MAP_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_LIST_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_DEP_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_LINK_REPORT_PATH]
			t0 |= t1
			if t0 ~= 0 then
				a0 = 2
				addr.near @a1, msg_multi_single_out
				invoke sys.write_cstr
				r0 = 2
				goto .done
			end

			cnt = mem64[state + st.ST_BIN_LEN]
			movi @t0, plan.BP_SIZE
			a0 = cnt
			a0 *= t0
			invoke sys.alloc
			plans = r0
			idx = 0
			while idx <u cnt do
				a0 = idx
				invoke toml.get_bin_at
				a2 := r0
				movi @t0, plan.BP_SIZE
				a3 = idx
				a3 *= t0
				a3 += plans
				a0 = cli.VERB_BUILD
				a1 = cfg
				invoke plan.resolve_build_plan_for_bin
				if r0 ~= 0 then
					goto .done
				end
				idx += 1
			end
			a0 = plans
			a1 = cnt
			invoke plan.validate_multi_plans
		.done:
		end
		ret
	end

align 8
_bin_cache_fields:
	qword st.ST_CACHE_IMG_HIT, st.ST_CACHE_FRAG_HITS, st.ST_CACHE_FRAG_MISSES
	qword st.ST_CACHE_LOWERED_FNS, st.ST_CACHE_ENCODED_FNS, st.ST_CACHE_REUSED_FNS, st.ST_CACHE_RELINKED_FNS
_bin_cache_fields_end:
BIN_CACHE_BYTES = 7 * 8
assert _bin_cache_fields_end - _bin_cache_fields == BIN_CACHE_BYTES

contract _run_build_multi_bins
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

align 4
_run_build_multi_bins:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, snap @ abi.s1, snap_cfg @ abi.s2, idx @ abi.s3, rc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_obuf: ptr, sv_ocap: u64, sv_ommap: ptr, parent_head: ptr, parent_cur: ptr, parent_end: ptr, totals: u8[BIN_CACHE_BYTES], last_status: u64), align 16
			cfg = a0
			invoke _validate_bin_outputs
			if r0 ~= 0 then
				goto .done
			end
			invoke sys.getcwd
			a0 = st.ST_SIZE
			invoke sys.alloc
			snap = r0
			a0 = cli.CFG_SIZE
			invoke sys.alloc
			snap_cfg = r0
			a0 = cli.CFG_SIZE
			invoke sys.alloc
			t0 = 0
			while t0 <u st.ST_SIZE do
				t1 = mem64[state + t0]
				mem64[snap + t0] = t1
				t0 += 8
			end
			t0 = 0
			while t0 <u cli.CFG_SIZE do
				t1 = mem64[cfg + t0]
				mem64[snap_cfg + t0] = t1
				t0 += 8
			end
			cfg = r0
			addr_stack @a0, frame.totals
			t0 = 0
			t1 = 0
			while t0 <u BIN_CACHE_BYTES do
				mem64[a0 + t0] = t1
				t0 += 8
			end
			mem64[stack + frame.last_status] = t1
			idx = 0
			rc = 0

		.restore:
			// A compilation may grow the output mapping or temporarily redirect its buffer.
			t0 = mem64[state + st.ST_SLAB_HEAD]
			mem64[stack + frame.parent_head] = t0
			t0 = mem64[state + st.ST_ARENA_CUR]
			mem64[stack + frame.parent_cur] = t0
			t0 = mem64[state + st.ST_ARENA_END]
			mem64[stack + frame.parent_end] = t0
			t0 = mem64[state + st.ST_OUT_BUF]
			t1 = mem64[state + st.ST_OUT_MMAP]
			if t0 == t1 then
				mem64[stack + frame.sv_obuf] = t0
				t0 = mem64[state + st.ST_OUT_CAP]
				mem64[stack + frame.sv_ocap] = t0
			else
				mem64[stack + frame.sv_obuf] = t1
				t0 = 0
				mem64[stack + frame.sv_ocap] = t0
			end
			mem64[stack + frame.sv_ommap] = t1
			t0 = 0
			while t0 <u st.ST_SIZE do
				t1 = mem64[snap + t0]
				mem64[state + t0] = t1
				t0 += 8
			end
			t0 = mem64[stack + frame.sv_obuf]
			mem64[state + st.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.sv_ocap]
			if t0 ~= 0 then
				mem64[state + st.ST_OUT_CAP] = t0
			end
			t0 = mem64[stack + frame.sv_ommap]
			mem64[state + st.ST_OUT_MMAP] = t0
			t0 = 0
			mem64[state + st.ST_OUT_LEN] = t0
			// The parent makes no allocations between bins, so the final restore also
			// recovers its arena and removes all references into released slabs.
			if rc ~= 0 then
				r0 = rc
				goto .done
			end
			t1 = mem64[state + st.ST_BIN_LEN]
			if idx == t1 then
				goto .report
			end
			mem64[state + st.ST_SLAB_HEAD] = t0
			mem64[state + st.ST_ARENA_CUR] = t0
			mem64[state + st.ST_ARENA_END] = t0
			while t0 <u cli.CFG_SIZE do
				t1 = mem64[snap_cfg + t0]
				mem64[cfg + t0] = t1
				t0 += 8
			end

			a0 = idx
			invoke toml.get_bin_at
			a2 := r0
			a0 = cli.VERB_BUILD
			a1 = cfg
			invoke cli.apply_toml_bin_defaults
			rc = r0
			if rc ~= 0 then
				goto .release
			end
			rc = 1
			a0 = cli.VERB_BUILD
			a1 = cfg
			a2 = mem64[cfg + cli.CFG_IN]
			invoke _assemble_input
			if r0 == 0 then
				goto .release
			end
			a0 = cfg
			a1 = mem64[cfg + cli.CFG_OUT]
			invoke _emit_build_output
			if r0 == 2 then
				a0 = 2
				addr.near @a1, msg_write_err
				invoke sys.write_cstr
				goto .release
			end
			if r0 ~= 0 then
				goto .release
			end
			addr.near @a0, _bin_cache_fields
			addr_stack @a1, frame.totals
			t0 = 0
			while t0 <u BIN_CACHE_BYTES do
				t1 = mem64[a0 + t0]
				a2 = mem64[state + t1]
				a3 = mem64[a1 + t0]
				a3 += a2
				mem64[a1 + t0] = a3
				t0 += 8
			end
			t0 = mem64[state + st.ST_CACHE_STATUS]
			mem64[stack + frame.last_status] = t0
			idx += 1
			rc = 0
		.release:
			invoke storage.release_compilation
			t0 = mem64[stack + frame.parent_head]
			mem64[state + st.ST_SLAB_HEAD] = t0
			t0 = mem64[stack + frame.parent_cur]
			mem64[state + st.ST_ARENA_CUR] = t0
			t0 = mem64[stack + frame.parent_end]
			mem64[state + st.ST_ARENA_END] = t0
			goto .restore

		.report:
			addr.near @a0, _bin_cache_fields
			addr_stack @a1, frame.totals
			t0 = 0
			while t0 <u BIN_CACHE_BYTES do
				t1 = mem64[a0 + t0]
				a2 = mem64[a1 + t0]
				mem64[state + t1] = a2
				t0 += 8
			end
			t0 = mem64[stack + frame.last_status]
			mem64[state + st.ST_CACHE_STATUS] = t0
			invoke _emit_cache_report
			if r0 == 0 then
				r0 = 1
			else
				r0 = 0
			end
		.done:
		end
		ret
	end

contract parse_arch_arg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 48
	stack_net 0
end

// parse_arch_arg(arg0=str) -> ret0 = st.ARCH_X86 / st.ARCH_AARCH64 / -1
parse_arch_arg:
	do
		let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let saved_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved_s = s_in
			addr.near @a1, str_x86
			invoke sys.strcaseeq
			if res ~= 0 then
				res = st.ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_x86_64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = st.ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_x86d64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = st.ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_amd64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = st.ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_aarch64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = st.ARCH_AARCH64
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_arm64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = st.ARCH_AARCH64
				goto .pa_done
			end
			res = -1
			.pa_done:
		end
		ret
	end

contract lookup_gpu_tag
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 48
	stack_net 0
end

// lookup_gpu_tag(arg0=str) -> ret0=tag (0=none, 1..5=exact GPU, 10=amd/rdna, -1=unknown)
lookup_gpu_tag:
	do
		let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let saved_s @ abi.s0, tbl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			saved_s = s_in
			addr.near @tbl, gpu_name_tbl
			repeat
				a1 = mem64[tbl]
				if a1 == 0 then
					res = -1
					break
				end
				addr.near @a2, gpu_name_tbl
				a1 += a2
				a0 = saved_s
				invoke sys.strcaseeq
				if res ~= 0 then
					res = mem64[tbl + 8]
					break
				end
				tbl += 16
			until tbl == 0
		end
		ret
	end

contract finalize_gpu_opt
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 80
	stack_net 0
end

// finalize_gpu_opt() -> ret0=1 (ok) / 0 (invalid)
finalize_gpu_opt:
	do
		let a0 @ abi.arg0, res @ abi.ret0
		let tbl @ abi.arg1, idx @ abi.arg2, cname @ abi.arg3, t0 @ abi.t0
		frame save abi.lr, align 16
			a0 = mem64[state + st.ST_GPU_NAME]
			if a0 == 0 then
				res = 1
				goto .fgo_done
			end
			invoke lookup_gpu_tag
			if res <s 0 then
				res = 0
				goto .fgo_done
			end
			if res == 0 then
				t0 = 0
				mem64[state + st.ST_GPU] = t0
				mem64[state + st.ST_GPU_NAME] = t0
				res = 1
				goto .fgo_done
			end
			if res >s 18 then
				res = 0
				goto .fgo_done
			end
			addr.near @tbl, gpu_canon_tbl
			idx = res
			idx -= 1
			cname = mem64[tbl + idx * 8]
			cname += tbl
			mem64[state + st.ST_GPU] = res
			mem64[state + st.ST_GPU_NAME] = cname
			res = 1
			.fgo_done:
		end
		ret
	end

// ---- Language Tag Tables & Host Messages ----
str_gpu_a7xx:    byte "adreno_a7xx", 0
str_gpu_adreno:  byte "adreno", 0
str_gpu_a7:      byte "a7xx", 0
str_gpu_rdna2:   byte "amd_rdna2", 0
str_gpu_r2:      byte "rdna2", 0
str_gpu_g1030:   byte "gfx1030", 0
str_gpu_rdna3:   byte "amd_rdna3", 0
str_gpu_r3:      byte "rdna3", 0
str_gpu_g1100:   byte "gfx1100", 0
str_gpu_spv:     byte "spirv10", 0
str_gpu_spirv:   byte "spirv", 0
str_gpu_vk:      byte "vulkan", 0
str_gpu_ir:      byte "shader_ir", 0
str_gpu_msl:     byte "apple_msl", 0
str_gpu_dxil:    byte "dxil", 0
str_gpu_csse2:   byte "cpu_x64_sse2", 0
str_gpu_cavx2:   byte "cpu_x64_avx2", 0
str_gpu_cneon:   byte "cpu_a64_neon", 0
str_gpu_cpu:     byte "cpu", 0
str_gpu_xe:      byte "intel_xe", 0
str_gpu_gen9:    byte "intel_gen9", 0
str_gpu_gen12:   byte "intel_gen12", 0
str_gpu_xe2:     byte "intel_xe2", 0
str_gpu_intel:   byte "intel", 0
str_gpu_nv80:    byte "nvidia_sm80", 0
str_gpu_nv30:    byte "nvidia_sm30", 0
str_gpu_nv35:    byte "nvidia_sm35", 0
str_gpu_nv50:    byte "nvidia_sm50", 0
str_gpu_nv:      byte "nvidia", 0
str_gpu_amp:     byte "ampere", 0
str_gpu_ada:     byte "ada", 0
str_gpu_volta:   byte "volta", 0
str_gpu_turing:  byte "turing", 0
str_gpu_maxwell: byte "maxwell", 0
str_gpu_pascal:  byte "pascal", 0
str_gpu_kepler:  byte "kepler", 0
str_gpu_keplera: byte "kepler_a", 0
str_gpu_keplerb: byte "kepler_b", 0
str_gpu_metal:   byte "metal", 0
str_gpu_apple:   byte "apple", 0
str_gpu_amd:     byte "amd", 0
str_gpu_rdna:    byte "rdna", 0
str_gpu_none: byte "none", 0
align 8
gpu_name_tbl:
	qword str_gpu_none - gpu_name_tbl, 0
	qword str_gpu_a7xx - gpu_name_tbl, st.GPU_ADRENO_A7XX
	qword str_gpu_adreno - gpu_name_tbl, st.GPU_ADRENO_A7XX
	qword str_gpu_a7 - gpu_name_tbl, st.GPU_ADRENO_A7XX
	qword str_gpu_rdna2 - gpu_name_tbl, st.GPU_AMD_RDNA2
	qword str_gpu_r2 - gpu_name_tbl, st.GPU_AMD_RDNA2
	qword str_gpu_g1030 - gpu_name_tbl, st.GPU_AMD_RDNA2
	qword str_gpu_rdna3 - gpu_name_tbl, st.GPU_AMD_RDNA3
	qword str_gpu_r3 - gpu_name_tbl, st.GPU_AMD_RDNA3
	qword str_gpu_g1100 - gpu_name_tbl, st.GPU_AMD_RDNA3
	qword str_gpu_spv - gpu_name_tbl, st.GPU_SPIRV10
	qword str_gpu_spirv - gpu_name_tbl, st.GPU_SPIRV10
	qword str_gpu_vk - gpu_name_tbl, st.GPU_SPIRV10
	qword str_gpu_ir - gpu_name_tbl, st.GPU_SHADER_IR
	qword str_gpu_msl - gpu_name_tbl, st.GPU_APPLE_MSL
	qword str_gpu_metal - gpu_name_tbl, st.GPU_APPLE_MSL
	qword str_gpu_apple - gpu_name_tbl, st.GPU_APPLE_MSL
	qword str_gpu_xe - gpu_name_tbl, st.GPU_INTEL_XE
	qword str_gpu_gen9 - gpu_name_tbl, st.GPU_INTEL_GEN9
	qword str_gpu_gen12 - gpu_name_tbl, st.GPU_INTEL_GEN12
	qword str_gpu_xe2 - gpu_name_tbl, st.GPU_INTEL_XE2
	qword str_gpu_dxil - gpu_name_tbl, st.GPU_DXIL
	qword str_gpu_csse2 - gpu_name_tbl, st.GPU_CPU_SSE2
	qword str_gpu_cavx2 - gpu_name_tbl, st.GPU_CPU_AVX2
	qword str_gpu_cneon - gpu_name_tbl, st.GPU_CPU_NEON
	qword str_gpu_nv80 - gpu_name_tbl, st.GPU_NVIDIA_SM80
	qword str_gpu_nv30 - gpu_name_tbl, st.GPU_NVIDIA_SM30
	qword str_gpu_nv35 - gpu_name_tbl, st.GPU_NVIDIA_SM35
	qword str_gpu_nv50 - gpu_name_tbl, st.GPU_NVIDIA_SM50
	qword str_gpu_amp - gpu_name_tbl, st.GPU_NVIDIA_SM80
	qword str_gpu_ada - gpu_name_tbl, st.GPU_NVIDIA_SM80
	qword str_gpu_volta - gpu_name_tbl, st.GPU_NVIDIA_SM80
	qword str_gpu_turing - gpu_name_tbl, st.GPU_NVIDIA_SM80
	qword str_gpu_maxwell - gpu_name_tbl, st.GPU_NVIDIA_SM50
	qword str_gpu_pascal - gpu_name_tbl, st.GPU_NVIDIA_SM50
	qword str_gpu_keplera - gpu_name_tbl, st.GPU_NVIDIA_SM30
	qword str_gpu_keplerb - gpu_name_tbl, st.GPU_NVIDIA_SM35
	qword str_gpu_amd - gpu_name_tbl, 64
	qword str_gpu_rdna - gpu_name_tbl, 64
	qword str_gpu_nv - gpu_name_tbl, 65
	qword str_gpu_kepler - gpu_name_tbl, 66
	qword str_gpu_intel - gpu_name_tbl, 67
	qword str_gpu_cpu - gpu_name_tbl, 68
	qword 0, 0
gpu_canon_tbl:
	qword str_gpu_a7xx - gpu_canon_tbl, str_gpu_rdna2 - gpu_canon_tbl, str_gpu_rdna3 - gpu_canon_tbl, str_gpu_spv - gpu_canon_tbl, str_gpu_ir - gpu_canon_tbl, str_gpu_msl - gpu_canon_tbl, str_gpu_xe - gpu_canon_tbl, str_gpu_nv80 - gpu_canon_tbl, str_gpu_nv30 - gpu_canon_tbl, str_gpu_nv35 - gpu_canon_tbl, str_gpu_nv50 - gpu_canon_tbl, str_gpu_gen9 - gpu_canon_tbl, str_gpu_gen12 - gpu_canon_tbl, str_gpu_xe2 - gpu_canon_tbl, str_gpu_dxil - gpu_canon_tbl, str_gpu_csse2 - gpu_canon_tbl, str_gpu_cavx2 - gpu_canon_tbl, str_gpu_cneon - gpu_canon_tbl
str_default_out: byte "a.bin", 0
str_default_obj: byte "a.o", 0
str_default_exe: byte "a.exe", 0
msg_bad_exe:     byte "error: malformed EXE1 executable image\n", 0
str_x86:         byte "x86", 0
str_x86_64:      byte "x86_64", 0
str_x86d64:      byte "x86-64", 0
str_amd64:       byte "amd64", 0
str_aarch64:     byte "aarch64", 0
str_arm64:       byte "arm64", 0

msg_oom:          byte "fatal: mmap failed\n", 0
msg_missing_verb: byte "error: missing command\n", 0
msg_mat_hdr:      byte "# target: ", 0
msg_mat_nl:       byte "\n", 0
msg_mat_comma:    byte ",", 0
msg_mat_json_open: byte "{\"results\":[", 0
msg_mat_json_ok:   byte "],\"ok\":true}\n", 0
msg_mat_json_fail: byte "],\"ok\":false}\n", 0
contract format_json_asm_err
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// format_json_asm_err(arg0=target_cstr) — formats JSON assembly failure object into st.ST_OUT_BUF
format_json_asm_err:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
		let tgt @ abi.s0, msg @ abi.s1, file @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			tgt = a0
			t0 = 0
			mem64[state + st.ST_OUT_LEN] = t0
			addr.near @a0, msg_json_asmerr_1
			invoke sys.out_cstr
			a0 = tgt
			invoke sys.out_json_cstr
			addr.near @a0, msg_json_asmerr_2
			invoke sys.out_cstr
			msg = mem64[state + st.ST_LAST_ERR_MSG]
			if msg ~= 0 then
				file = mem64[state + st.ST_LAST_ERR_FILE]
				if file ~= 0 then
					addr.near @a0, msg_json_err_file
					invoke sys.out_cstr
					a0 = file
					invoke sys.out_json_cstr
					addr.near @a0, msg_json_err_line
					invoke sys.out_cstr
					a0 = mem64[state + st.ST_LAST_ERR_LINE]
					invoke sys.out_dec
				end
				addr.near @a0, msg_json_err_msg
				invoke sys.out_cstr
				a0 = msg
				invoke sys.out_json_cstr
			end
			a0 = '}'
			invoke sys.out_push_byte
		end
		ret
	end

contract emit_json_asm_err
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

align 4
// emit_json_asm_err(arg0=target_cstr) — emits JSON assembly failure object to stdout
emit_json_asm_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			invoke format_json_asm_err
			a0 = 1
			a1 = mem64[state + st.ST_OUT_BUF]
			a2 = mem64[state + st.ST_OUT_LEN]
			invoke sys.write_fd
		end
		ret
	end

struct ChkMatCtx, layout=c
	snap:    u64
	cfg:     u64
	in_path: u64
end

contract _chk_mat_worker
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _chk_mat_worker(arg0=idx, arg1=ChkMatCtx*, arg2=state) -> ret0=rc
_chk_mat_worker:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, mctx @ abi.s1, rc @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sv_obuf: u64, sv_ocap: u64, sv_ommap: u64, parent_head: ptr, parent_cur: ptr, parent_end: ptr), align 16
			idx = a0
			mctx = a1
			// Serial dispatch copies results into the caller's arena between targets.
			t0 = mem64[state + st.ST_SLAB_HEAD]
			mem64[stack + frame.parent_head] = t0
			t0 = mem64[state + st.ST_ARENA_CUR]
			mem64[stack + frame.parent_cur] = t0
			t0 = mem64[state + st.ST_ARENA_END]
			mem64[stack + frame.parent_end] = t0
			t0 = mem64[state + st.ST_OUT_BUF]
			t1 = mem64[state + st.ST_OUT_MMAP]
			if t0 == t1 then
				mem64[stack + frame.sv_obuf] = t0
				t0 = mem64[state + st.ST_OUT_CAP]
				mem64[stack + frame.sv_ocap] = t0
			else
				mem64[stack + frame.sv_obuf] = t1
				t0 = 0
				mem64[stack + frame.sv_ocap] = t0
			end
			mem64[stack + frame.sv_ommap] = t1
			a1 = mem64[mctx + ChkMatCtx.snap]
			t0 = 0
			while t0 <u st.ST_SIZE do
				t1 = mem64[a1 + t0]
				mem64[state + t0] = t1
				t0 += 8
			end
			t0 = mem64[stack + frame.sv_obuf]
			mem64[state + st.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.sv_ocap]
			if t0 ~= 0 then
				mem64[state + st.ST_OUT_CAP] = t0
			end
			t0 = mem64[stack + frame.sv_ommap]
			mem64[state + st.ST_OUT_MMAP] = t0
			t0 = 0
			mem64[state + st.ST_OUT_LEN] = t0
			mem64[state + st.ST_SLAB_HEAD] = t0
			mem64[state + st.ST_ARENA_CUR] = t0
			mem64[state + st.ST_ARENA_END] = t0

			t0 = idx
			t0 <<= 3
			t0 += cli.CFG_TARGETS
			t1 = mem64[mctx + ChkMatCtx.cfg]
			a0 = mem64[t1 + t0]
			invoke cli.parse_target

			a0 = mem64[mctx + ChkMatCtx.in_path]
			invoke core_emit.assemble_file
			if r0 == 0 then
				// The parent replays assembly failures in target order so sys.diag_err
				// never interleaves stderr writes from different workers.
				t0 = mem64[state + st.ST_DIAG_QUIET]
				if t0 ~= 0 then
					rc = -1
					goto .release
				end
				rc = 1
				t0 = mem64[state + st.ST_ADV_FLAGS]
				movi @t1, st.ADVF_JSON
				t0 &= t1
				if t0 ~= 0 then
					t0 = idx
					t0 <<= 3
					t0 += cli.CFG_TARGETS
					t1 = mem64[mctx + ChkMatCtx.cfg]
					a0 = mem64[t1 + t0]
					invoke format_json_asm_err
				end
			else
				invoke advise.run_advise
				rc = r0
			end
			.release:
			invoke storage.release_compilation
			t0 = mem64[stack + frame.parent_head]
			mem64[state + st.ST_SLAB_HEAD] = t0
			t0 = mem64[stack + frame.parent_cur]
			mem64[state + st.ST_ARENA_CUR] = t0
			t0 = mem64[stack + frame.parent_end]
			mem64[state + st.ST_ARENA_END] = t0
			r0 = rc
		end
		ret
	end

contract _run_check_matrix
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _run_check_matrix(arg0=snap, arg1=cfg, arg2=in_path) -> ret0=overall_rc
_run_check_matrix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ntgts @ abi.s0, cfg @ abi.s1, ti @ abi.s2, overall @ abi.s3, is_json @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mctx: u8[ChkMatCtx.SIZE], batch: u8[40], codes: u64, bufs: u64, lens: u64), align 16
			cfg = a1
			ntgts = mem64[cfg + cli.CFG_NTARGETS]
			addr_stack @t0, frame.mctx
			mem64[t0 + ChkMatCtx.snap] = a0
			mem64[t0 + ChkMatCtx.cfg] = cfg
			mem64[t0 + ChkMatCtx.in_path] = a2

			a0 = ntgts
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.codes] = r0
			a0 = ntgts
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.bufs] = r0
			a0 = ntgts
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.lens] = r0

			addr_stack @a3, frame.batch
			addr.near @t0, _chk_mat_worker
			mem64[a3 + parallel.Jobs.worker] = t0
			addr_stack @t0, frame.mctx
			mem64[a3 + parallel.Jobs.context] = t0
			t0 = mem64[stack + frame.codes]
			mem64[a3 + parallel.Jobs.codes] = t0
			t0 = mem64[stack + frame.bufs]
			mem64[a3 + parallel.Jobs.buffers] = t0
			t0 = mem64[stack + frame.lens]
			mem64[a3 + parallel.Jobs.lengths] = t0

			a0 = ntgts
			a1 = mem64[state + st.ST_JOBS]
			a2 = mem64[state + st.ST_CACHE_FLAGS]
			// The matrix owns the worker budget; do not nest function pools.
			t0 = mem64[stack + frame.mctx + ChkMatCtx.snap]
			t1 = 1
			mem64[t0 + st.ST_JOBS] = t1
			if a1 ~= 1 then
				mem64[t0 + st.ST_DIAG_QUIET] = t1
			end
			invoke parallel.run_jobs
			overall = r0
			t0 = mem64[stack + frame.mctx + ChkMatCtx.snap]
			t1 = 0
			mem64[t0 + st.ST_DIAG_QUIET] = t1
			mem64[state + st.ST_DIAG_QUIET] = t1
			t0 = -1
			if overall == t0 then
				overall = 0
				ti = 0
				while ti <u ntgts do
					t0 = mem64[stack + frame.codes]
					t1 = mem64[t0 + ti * 8]
					t0 = -1
					if t1 == t0 then
						addr_stack @a0, frame.batch
						a1 = ti
						a2 = ti
						a2 += 1
						invoke parallel.run_serial
						t0 = mem64[stack + frame.codes]
						t1 = mem64[t0 + ti * 8]
					end
					overall |= t1
					ti += 1
				end
			end

			is_json = mem64[state + st.ST_ADV_FLAGS]
			movi @t1, st.ADVF_JSON
			is_json &= t1
			if is_json ~= 0 then
				a0 = 1
				addr.near @a1, msg_mat_json_open
				invoke sys.write_cstr
			end

			ti = 0
			while ti <s ntgts do
				if is_json == 0 then
					a0 = 1
					addr.near @a1, msg_mat_hdr
					invoke sys.write_cstr
					t0 = ti
					t0 <<= 3
					t0 += cli.CFG_TARGETS
					a1 = mem64[cfg + t0]
					a0 = 1
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, msg_mat_nl
					invoke sys.write_cstr
				else
					if ti ~= 0 then
						a0 = 1
						addr.near @a1, msg_mat_comma
						invoke sys.write_cstr
					end
				end
				t0 = mem64[stack + frame.lens]
				a2 = mem64[t0 + ti * 8]
				if a2 ~= 0 then
					t0 = mem64[stack + frame.bufs]
					a1 = mem64[t0 + ti * 8]
					a0 = 1
					invoke sys.write_fd
				end
				ti += 1
			end

			if is_json ~= 0 then
				a0 = 1
				if overall == 0 then
					addr.near @a1, msg_mat_json_ok
				else
					addr.near @a1, msg_mat_json_fail
				end
				invoke sys.write_cstr
			end
			r0 = overall
		end
		ret
	end

msg_json_asmerr_1: byte "{\"target\":", 0
msg_json_asmerr_2: byte ",\"ok\":false,\"error\":\"assembly failed\"", 0
msg_json_err_file: byte ",\"error_file\":", 0
msg_json_err_line: byte ",\"error_line\":", 0
msg_json_err_msg:  byte ",\"error_message\":", 0
msg_ruby_bad_verb: byte "error: unknown command (expected 'build', 'inspect plan', 'check', 'advise', 'disassemble'/'disasm', or 'expand')\n", 0
msg_bad_verb:     byte "error: unknown command (expected 'build', 'check', 'advise', 'disassemble'/'disasm', 'expand', 'version', 'std-manifest', 'sign', 'verify', 'inspect', 'status', or 'update')\n", 0
msg_read_err:     byte "error: cannot read input file\n", 0
msg_write_err:      byte "error: cannot write output file\n", 0
msg_cache_report_collide: byte "sapphire: --cache-report must be distinct from output paths\n", 0
msg_run_nonhost:    byte "error: sapphire run requires a host-target executable\n", 0
msg_fmt_no_in:      byte "error: missing input file for fmt\n", 0
str_run_default_out: byte "build/run.out", 0

if_abi darwin_a64
HOST_ABI_ID = st.ABI_DARWIN_A64
HOST_ARCH_ID = st.ARCH_AARCH64
elseif_arch aarch64
HOST_ABI_ID = st.ABI_AAPCS64
HOST_ARCH_ID = st.ARCH_AARCH64
else
HOST_ABI_ID = st.ABI_SYSV_X64
HOST_ARCH_ID = st.ARCH_X86
end

contract _check_cache_report_path
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// _check_cache_report_path(arg0=out_path) -> ret0 = 1 if distinct, 0 if colliding
align 4
_check_cache_report_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let report @ abi.s0, cursor @ abi.s1, count @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(outputs: u64[6]), align 16
			addr_stack @cursor, frame.outputs
			mem64[cursor] = a0
			a0 = mem64[state + st.ST_CACHE_REPORT_PATH]
			if a0 == 0 then
				goto .ok
			end
			invoke sys.canon_path
			report := r0
			t0 = mem64[state + st.ST_LIST_PATH]
			mem64[cursor + 8] = t0
			t0 = mem64[state + st.ST_MAP_PATH]
			mem64[cursor + 16] = t0
			t0 = mem64[state + st.ST_DEP_PATH]
			mem64[cursor + 24] = t0
			t0 = mem64[state + st.ST_DEFOGGER_PATH]
			mem64[cursor + 32] = t0
			t0 = mem64[state + st.ST_LINK_REPORT_PATH]
			mem64[cursor + 40] = t0
			count = 6
			while count ~= 0 do
				a0 = mem64[cursor]
				if a0 ~= 0 then
					invoke sys.canon_path
					a0 := r0
					a1 := report
					invoke sys.streq
					if r0 ~= 0 then
						a0 = 2
						addr.near @a1, msg_cache_report_collide
						invoke sys.write_cstr
						r0 = 0
						goto .done
					end
				end
				cursor += 8
				count -= 1
			end
		.ok:
			r0 = 1
		.done:
		end
		ret
	end

contract _emit_cache_report
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// _emit_cache_report() -> ret0 = 1 on success (or disabled), 0 on write error
align 4
_emit_cache_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_REPORT
			t1 = mem64[state + st.ST_CACHE_REPORT_PATH]
			t0 |= t1
			if t0 == 0 then
				r0 = 1
				goto .done
			end
			invoke frag_cache.emit_cache_report
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_write_err
				invoke sys.write_cstr
				r0 = 0
				goto .done
			end
			r0 = 1
		.done:
		end
		ret
	end

contract _ensure_parent_dir
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// _ensure_parent_dir(arg0=path): creates parent directory via sys.mkdir_p if path contains '/'
align 4
_ensure_parent_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, last @ abi.s1, i @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			path = a0
			last = -1
			i = 0
			while i >=s 0 do
				t0:32 = mem8[path + i]
				if t0:32 == 0 then
					break
				end
				if t0:32 == '/' then
					last = i
				end
				i += 1
			end
			if last >s 0 then
				a0 = path
				a1 = last
				invoke sys.strndup
				a0 := r0
				invoke sys.mkdir_p
			end
		end
		ret
	end

contract _exec_built_run
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// _exec_built_run(arg0=out_path, arg1=cfg) -> ret0=child_exit_code
align 4
_exec_built_run:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let exe @ abi.s0, cfg @ abi.s1, rargc @ abi.s2, rargv @ abi.s3, cargv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cfg = a1
			invoke sys.canon_path
			exe = r0
			rargc = mem64[cfg + cli.CFG_RUN_ARGC]
			rargv = mem64[cfg + cli.CFG_RUN_ARGV]
			a0 = rargc
			a0 += 2
			a0 <<= 3
			invoke sys.alloc
			cargv = r0
			mem64[cargv] = exe
			a1 = cargv
			a1 += 8
			t0 = 0
			while t0 <u rargc do
				t1 = mem64[rargv + t0 * 8]
				mem64[a1 + t0 * 8] = t1
				t0 += 1
			end
			t1 = 0
			mem64[a1 + rargc * 8] = t1
			a0 = exe
			a1 = cargv
			invoke sys.spawn_wait
		end
		ret
	end
msg_macho_sign_err: byte "error: --sign-macho requires an unsigned 64-bit Mach-O executable with __LINKEDIT and headerpad\n", 0
