// tools/hydro/frontend.asm — Reusable single-module Hydro frontend entry point
// Takes immutable source snapshots, resolved options, target, and caller-owned
// workspace (`state` pinned to defs.State). Returns a structured result or
// located error; never reads root source from disk, writes output files, or
// exits the host process.

if_abi sysv_x64
	contract compile_module
		inputs    abi.arg0, abi.arg1, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract compile_module
		inputs    abi.arg0, abi.arg1, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
end

align 4
// compile_module(arg0=HydroCompileReq*, arg1=HydroCompileRes*) -> ret0=0(ok)/1(err)
compile_module:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let req @ abi.s0, res @ abi.s1, root @ abi.s2, mode @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			req := a0
			res := a1
			root = 0

			// Populate workspace State from immutable request
			t0 = mem64[req + defs.HydroCompileReq.src_path]
			mem64[state + defs.State.src_path] = t0
			t0 = mem64[req + defs.HydroCompileReq.src_ptr]
			mem64[state + defs.State.src_ptr] = t0
			t0 = mem64[req + defs.HydroCompileReq.src_len]
			mem64[state + defs.State.src_len] = t0
			t0 = mem64[req + defs.HydroCompileReq.target_abi]
			mem64[state + defs.State.target_abi] = t0
			mode = mem64[req + defs.HydroCompileReq.cmd_mode]
			mem64[state + defs.State.cmd_mode] = mode
			t0 = mem64[req + defs.HydroCompileReq.reproducible]
			mem64[state + defs.State.reproducible] = t0
			t0 = mem64[req + defs.HydroCompileReq.std_dir]
			mem64[state + defs.State.std_dir] = t0
			t0 = mem64[req + defs.HydroCompileReq.inc_dirs]
			if t0 ~= 0 then
				mem64[state + defs.State.inc_dirs] = t0
			end
			t0 = mem64[req + defs.HydroCompileReq.inc_len]
			mem64[state + defs.State.inc_len] = t0
			t0 = mem64[req + defs.HydroCompileReq.parent_depth]
			mem64[state + defs.State.parent_depth] = t0
			t0 = mem64[req + defs.HydroCompileReq.embedded_mode]
			mem64[state + defs.State.embedded_mode] = t0
			t0 = mem64[req + defs.HydroCompileReq.diag_suppressed]
			mem64[state + defs.State.diag_suppressed] = t0

			// Reset per-compile diagnostic & output counters
			t0 = 0
			mem64[state + defs.State.err_cnt] = t0
			mem64[state + defs.State.fatal_err] = t0
			mem64[state + defs.State.last_err_file] = t0
			mem64[state + defs.State.last_err_line] = t0
			mem64[state + defs.State.last_err_msg] = t0
			mem64[state + defs.State.out_len] = t0
			mem64[state + defs.State.root_node] = t0

			// Stage 1: Lex
			a0 = mem64[state + defs.State.iface_image]
			if a0 ~= 0 then
				a1 := state
				addr.near @a2, interop_tokens.acquire
				invoke hsys.iface_fill_in
				if r0 ~= 0 then
					goto .lexed
				end
			end
			invoke hlex.tokenize
			if r0 == 0 then
				goto .fail
			end
		.lexed:
			t0 = mem64[state + defs.State.err_cnt]
			if t0 ~= 0 then
				goto .fail
			end
			if mode == defs.CMD_LEX then
				invoke hlex.dump_tokens
				t0 = mem64[state + defs.State.err_cnt]
				if t0 ~= 0 then
					goto .fail
				end
				goto .ok
			end

			// Embedded semantic-only compiles reuse imported interfaces for the host's compilation.
			t0 = mem64[state + defs.State.iface_image]
			if t0 ~= 0 then
				t0 = mem64[req + defs.HydroCompileReq.stop_after_sema]
				if t0 ~= 0 then
					if mode == defs.CMD_COMPILE then
						invoke interop_iface.iface_prepare
						t0 = mem64[state + defs.State.err_cnt]
						if t0 ~= 0 then
							goto .fail
						end
					end
				end
			end

			// Stage 2: Parse
			invoke parser.module
			root = r0
			if root == 0 then
				goto .fail
			end
			t0 = mem64[state + defs.State.err_cnt]
			if t0 ~= 0 then
				goto .fail
			end
			mem64[state + defs.State.root_node] = root
			if mode == defs.CMD_PARSE then
				a0 = root
				a1 = 0
				invoke parser.dump_ast
				t0 = mem64[state + defs.State.err_cnt]
				if t0 ~= 0 then
					goto .fail
				end
				goto .ok
			end

			// Stage 3: Semantic Analysis
			a0 = root
			invoke sema.check
			if r0 == 0 then
				goto .fail
			end
			t0 = mem64[state + defs.State.err_cnt]
			if t0 ~= 0 then
				goto .fail
			end
			// Only embedded semantic-only hosts skip import digests; all others settle before any consumer.
			t0 = mem64[state + defs.State.embedded_mode]
			if t0 ~= 0 then
				t0 = mem64[req + defs.HydroCompileReq.stop_after_sema]
				if t0 == 0 then
					invoke interop.settle_digests
				end
			else
				invoke interop.settle_digests
			end
			if mode == defs.CMD_CHECK then
				goto .ok
			end
			if mode == defs.CMD_API then
				goto .ok
			end
			t0 = mem64[req + defs.HydroCompileReq.stop_after_sema]
			if t0 ~= 0 then
				invoke emit_post.compute_wide_clobbers
				goto .ok
			end

			// Stage 4: Code Generation (Sapphire portable assembly)
			a0 = root
			invoke codegen.module
			if r0 == 0 then
				goto .fail
			end
			t0 = mem64[state + defs.State.err_cnt]
			if t0 ~= 0 then
				goto .fail
			end

		.ok:
			t0 = 1
			mem64[res + defs.HydroCompileRes.ok] = t0
			mem64[res + defs.HydroCompileRes.root_node] = root
			t0 = mem64[state + defs.State.out_buf]
			mem64[res + defs.HydroCompileRes.out_ptr] = t0
			t0 = mem64[state + defs.State.out_len]
			mem64[res + defs.HydroCompileRes.out_len] = t0
			t0 = 0
			mem64[res + defs.HydroCompileRes.err_cnt] = t0
			mem64[res + defs.HydroCompileRes.err_file] = t0
			mem64[res + defs.HydroCompileRes.err_line] = t0
			mem64[res + defs.HydroCompileRes.err_msg] = t0
			t0 = mem64[state + defs.State.mod_cache]
			mem64[res + defs.HydroCompileRes.mod_cache] = t0
			t0 = mem64[state + defs.State.mod_cache_cnt]
			mem64[res + defs.HydroCompileRes.mod_cache_cnt] = t0
			t0 = mem64[state + defs.State.fatal_err]
			mem64[res + defs.HydroCompileRes.fatal_err] = t0
			r0 = 0
			goto .done

		.fail:
			t0 = 0
			mem64[res + defs.HydroCompileRes.ok] = t0
			mem64[res + defs.HydroCompileRes.root_node] = root
			mem64[res + defs.HydroCompileRes.out_ptr] = t0
			mem64[res + defs.HydroCompileRes.out_len] = t0
			t0 = mem64[state + defs.State.err_cnt]
			mem64[res + defs.HydroCompileRes.err_cnt] = t0
			t0 = mem64[state + defs.State.last_err_file]
			if t0 == 0 then
				t0 = mem64[req + defs.HydroCompileReq.src_path]
			end
			mem64[res + defs.HydroCompileRes.err_file] = t0
			t0 = mem64[state + defs.State.last_err_line]
			mem64[res + defs.HydroCompileRes.err_line] = t0
			t0 = mem64[state + defs.State.last_err_msg]
			mem64[res + defs.HydroCompileRes.err_msg] = t0
			t0 = mem64[state + defs.State.mod_cache]
			mem64[res + defs.HydroCompileRes.mod_cache] = t0
			t0 = mem64[state + defs.State.mod_cache_cnt]
			mem64[res + defs.HydroCompileRes.mod_cache_cnt] = t0
			t0 = mem64[state + defs.State.fatal_err]
			mem64[res + defs.HydroCompileRes.fatal_err] = t0
			r0 = 1

		.done:
		end
		ret
	end
