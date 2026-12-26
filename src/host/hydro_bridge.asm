// Private Hydro compilation bridge for mixed .asm/.hydro builds
// Pure portable Sapphire assembly (sysv_x64, aapcs64, darwin_a64).
include once "src/host/cache.asm" as cache

contract _bridge_key
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _bridge_compiler_hash
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _bridge_copy
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _compile_embedded
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract ends_with_hydro
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract find_hydro_bin
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract compile_hydro_source
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract synthesize_hydro_root
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract check_hydro_companion_conflict
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

align 4
// ends_with_hydro(arg0=cstr) -> ret0=1 if path ends with ".hydro", else 0
ends_with_hydro:
	do
		let p @ abi.arg0, n @ abi.arg1, c @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		if p == 0 then
			r0 = 0
			ret
		end
		n = 0
		.ewh_len:
		c:32 = mem8[p + n]
		if c:32 ~= 0 then
			n += 1
			goto .ewh_len
		end
		if n <u 6 then
			r0 = 0
			ret
		end
		n -= 6
		t0 = p
		t0 += n
		c:32 = mem8[t0]
		if c:32 ~= '.' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 1]
		if c:32 ~= 'h' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 2]
		if c:32 ~= 'y' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 3]
		if c:32 ~= 'd' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 4]
		if c:32 ~= 'r' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 5]
		if c:32 ~= 'o' then
			r0 = 0
			ret
		end
		r0 = 1
		ret
	end

align 4
// find_hydro_bin() -> ret0=cstr
find_hydro_bin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_cand @ abi.s0
		frame save abi.lr, abi.s0, align 16
			t0 = mem64[state + sapphire.ST_TOOLS_HYDRO]
			if t0 ~= 0 then
				r0 = t0
				goto .fhb_ret
			end
			addr.near @a0, _hb_dot_hydro
			invoke sys.file_exists
			if r0 ~= 0 then
				addr.near @r0, _hb_dot_hydro
				goto .fhb_ret
			end
			invoke sys.readlink_exe
			if r0 ~= 0 then
				a0 := r0
				invoke sys.path_dirname
				if r0 ~= 0 then
					a0 := r0
					addr.near @a1, _hb_hydro
					invoke sys.path_join
					s_cand := r0
					a0 := s_cand
					invoke sys.file_exists
					if r0 ~= 0 then
						r0 := s_cand
						goto .fhb_ret
					end
				end
			end
			addr.near @r0, _hb_hydro
			.fhb_ret:
		end
		ret
	end

align 4
// _bridge_key(source, hydro executable, key32) -> 1 if safe to cache
_bridge_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let source @ abi.s0, tool @ abi.s1, key @ abi.s2, data @ abi.s3, length @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(payload: u8[80]), align 16
			source = a0
			tool = a1
			key = a2
			t0 = mem64[state + sapphire.ST_INC_LEN]
			t1 = mem64[state + sapphire.ST_CLI_DEF_LEN]
			t0 |= t1
			t1 = mem64[state + sapphire.ST_DEP_PATH]
			t0 |= t1
			if t0 ~= 0 then
				r0 = 0
				goto .bk_ret
			end
			invoke sys.read_file
			if r0 == 0 then
				goto .bk_ret
			end
			data = r0
			length = r1
			// Only single-file self-contained .hydro modules (no `import` / `export from`)
			// are eligible for single-file hydro/ cache reuse; imported .asm/.hydro/package
			// files may change independently of the root .hydro bytes.
			a0 = data
			a1 = length
			a2 = 0
			while a2 <u a1 do
				t0 = mem8[a0 + a2]
				if t0 == 'i' then
					t1 = a1
					t1 -= a2
					if t1 >=u 6 then
						a3 = a0
						a3 += a2
						t0 = mem8[a3 + 1]
						if t0 == 'm' then
							t0 = mem8[a3 + 2]
							if t0 == 'p' then
								t0 = mem8[a3 + 3]
								if t0 == 'o' then
									t0 = mem8[a3 + 4]
									if t0 == 'r' then
										t0 = mem8[a3 + 5]
										if t0 == 't' then
											r0 = 0
											goto .bk_ret
										end
									end
								end
							end
						end
					end
				elseif t0 == 'f' then
					t1 = a1
					t1 -= a2
					if t1 >=u 4 then
						a3 = a0
						a3 += a2
						t0 = mem8[a3 + 1]
						if t0 == 'r' then
							t0 = mem8[a3 + 2]
							if t0 == 'o' then
								t0 = mem8[a3 + 3]
								if t0 == 'm' then
									r0 = 0
									goto .bk_ret
								end
							end
						end
					end
				end
				a2 += 1
			end
			// payload[0..32) = embedded compiler or explicit external Hydro digest
			if tool == 0 then
				addr_stack @a0, frame.payload
				invoke _bridge_compiler_hash
			else
				a0 = tool
				addr_stack @a1, frame.payload
				invoke cache._dependency
			end
			if r0 == 0 then
				goto .bk_ret
			end
			// payload[32..40) = target ABI
			t0 = mem64[state + sapphire.ST_ABI]
			mem64[stack + frame.payload + 32] = t0
			// payload[40..72) = source file content digest
			a0 = data
			a1 = length
			addr_stack @a2, frame.payload
			a2 += 40
			invoke cache._hash
			t0 = mem64[state + sapphire.ST_HYDRO_LOWER_MODE]
			mem64[stack + frame.payload + 72] = t0
			addr_stack @a0, frame.payload
			a1 = 80
			a2 = key
			invoke cache._hash
			r0 = 1
			.bk_ret:
		end
		ret
	end

align 4
_bridge_compiler_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let out @ abi.s0
		frame save abi.lr, abi.s0, align 16
			out = a0
			invoke sys.readlink_exe
			if r0 == 0 then
				goto .done
			end
			a0 := r0
			a1 = out
			invoke cache._dependency
		.done:
		end
		ret
	end

align 4
// _bridge_copy(arg0=ptr, arg1=len) -> arena-owned NUL-terminated copy
_bridge_copy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let source @ abi.s0, length @ abi.s1, out @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			source = a0
			length = a1
			if source == 0 then
				r0 = 0
				goto .done
			end
			a0 = length
			a0 += 1
			invoke sys.alloc
			out = r0
			a0 = out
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
			r0 = out
		.done:
		end
		ret
	end

align 4
_compile_embedded:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, file @ abi.s1, line @ abi.s2, workspace @ abi.s3, index @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(req: u8[defs.HydroCompileReq.SIZE], res: u8[defs.HydroCompileRes.SIZE], key: u8[32], cacheable: u64, output: u64, length: u64, err_file: u64, err_line: u64, err_msg: u64, saved: u64, vectors: u8[256]), align 16
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			path = a0
			file = a1
			line = a2
			t0 = 0
			mem64[stack + frame.cacheable] = t0
			t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
			t0 &= sapphire.CACHEF_DISABLED
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_EXE then
					a0 = path
					a1 = 0
					addr_stack @a2, frame.key
					invoke _bridge_key
					mem64[stack + frame.cacheable] = r0
					if r0 ~= 0 then
						addr_stack @a0, frame.key
						invoke cache.hydro_lookup
						if r0 ~= 0 then
							goto .done
						end
					end
				end
			end
			a0 = path
			invoke sys.read_file
			if r0 == 0 then
				a0 = file
				a1 = line
				addr.near @a2, _hb_m_read_fail
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .done
			end
			mem64[stack + frame.req + defs.HydroCompileReq.src_ptr] = r0
			mem64[stack + frame.req + defs.HydroCompileReq.src_len] = r1
			a0 = state
			invoke hsys.workspace_init
			workspace = r0
			if workspace == 0 then
				a0 = file
				a1 = line
				addr.near @a2, _hb_m_compile_fail
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .done
			end
			mem64[stack + frame.req + defs.HydroCompileReq.src_path] = path
			t0 = defs.ABI_PORTABLE
			mem64[stack + frame.req + defs.HydroCompileReq.target_abi] = t0
			t0 = defs.CMD_COMPILE
			mem64[stack + frame.req + defs.HydroCompileReq.cmd_mode] = t0
			t0 = 1
			mem64[stack + frame.req + defs.HydroCompileReq.reproducible] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.embedded_mode] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.diag_suppressed] = t0
			t0 = 0
			mem64[stack + frame.req + defs.HydroCompileReq.stop_after_sema] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.parent_depth] = t0
			t0 = mem64[state + sapphire.ST_STD_DIR]
			mem64[stack + frame.req + defs.HydroCompileReq.std_dir] = t0
			t0 = mem64[state + sapphire.ST_INC_DIRS]
			mem64[stack + frame.req + defs.HydroCompileReq.inc_dirs] = t0
			t0 = mem64[state + sapphire.ST_INC_LEN]
			mem64[stack + frame.req + defs.HydroCompileReq.inc_len] = t0
			addr_stack @a0, frame.req
			addr_stack @a1, frame.res
			if_arch aarch64
				mov x28, @workspace // advise:ignore pin-clobber
			elseif_arch x86
				movdqu oword [rsp + frame.vectors], xmm0
				movdqu oword [rsp + frame.vectors + 16], xmm1
				movdqu oword [rsp + frame.vectors + 32], xmm2
				movdqu oword [rsp + frame.vectors + 48], xmm3
				movdqu oword [rsp + frame.vectors + 64], xmm4
				movdqu oword [rsp + frame.vectors + 80], xmm5
				movdqu oword [rsp + frame.vectors + 96], xmm6
				movdqu oword [rsp + frame.vectors + 112], xmm7
				movdqu oword [rsp + frame.vectors + 128], xmm8
				movdqu oword [rsp + frame.vectors + 144], xmm9
				movdqu oword [rsp + frame.vectors + 160], xmm10
				movdqu oword [rsp + frame.vectors + 176], xmm11
				movdqu oword [rsp + frame.vectors + 192], xmm12
				movdqu oword [rsp + frame.vectors + 208], xmm13
				movdqu oword [rsp + frame.vectors + 224], xmm14
				movdqu oword [rsp + frame.vectors + 240], xmm15
				mov r15, @workspace // advise:ignore pin-clobber
			end
			t0 = mem8[path]
			if t0 ~= '/' then
				invoke hsys.parent_depth
				mem64[stack + frame.req + defs.HydroCompileReq.parent_depth] = r0
			end
			addr_stack @a0, frame.req
			addr_stack @a1, frame.res
			invoke hydro_fe.compile_module
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
				movdqu xmm0, oword [rsp + frame.vectors]
				movdqu xmm1, oword [rsp + frame.vectors + 16]
				movdqu xmm2, oword [rsp + frame.vectors + 32]
				movdqu xmm3, oword [rsp + frame.vectors + 48]
				movdqu xmm4, oword [rsp + frame.vectors + 64]
				movdqu xmm5, oword [rsp + frame.vectors + 80]
				movdqu xmm6, oword [rsp + frame.vectors + 96]
				movdqu xmm7, oword [rsp + frame.vectors + 112]
				movdqu xmm8, oword [rsp + frame.vectors + 128]
				movdqu xmm9, oword [rsp + frame.vectors + 144]
				movdqu xmm10, oword [rsp + frame.vectors + 160]
				movdqu xmm11, oword [rsp + frame.vectors + 176]
				movdqu xmm12, oword [rsp + frame.vectors + 192]
				movdqu xmm13, oword [rsp + frame.vectors + 208]
				movdqu xmm14, oword [rsp + frame.vectors + 224]
				movdqu xmm15, oword [rsp + frame.vectors + 240]
			end
			t0 = mem64[stack + frame.res + defs.HydroCompileRes.ok]
			if t0 == 0 then
				t0 = mem64[stack + frame.res + defs.HydroCompileRes.err_msg]
				if t0 == 0 then
					mem64[stack + frame.err_msg] = t0
					goto .destroy_error
				end
				a0 = t0
				invoke sys.strlen
				a1 = r0
				a0 = mem64[stack + frame.res + defs.HydroCompileRes.err_msg]
				invoke _bridge_copy
				mem64[stack + frame.err_msg] = r0
				a0 = mem64[stack + frame.res + defs.HydroCompileRes.err_file]
				if a0 ~= 0 then
					invoke sys.strlen
					a1 = r0
					a0 = mem64[stack + frame.res + defs.HydroCompileRes.err_file]
					invoke _bridge_copy
				else
					r0 = file
				end
				mem64[stack + frame.err_file] = r0
				t0 = mem64[stack + frame.res + defs.HydroCompileRes.err_line]
				mem64[stack + frame.err_line] = t0
			.destroy_error:
				a0 = workspace
				invoke hsys.workspace_destroy
				t0 = mem64[stack + frame.err_msg]
				if t0 == 0 then
					a0 = file
					a1 = line
					addr.near @a2, _hb_m_compile_fail
				else
					a0 = mem64[stack + frame.err_file]
					a1 = mem64[stack + frame.err_line]
					a2 = t0
				end
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .done
			end
			t0 = mem64[stack + frame.res + defs.HydroCompileRes.out_ptr]
			t1 = mem64[stack + frame.res + defs.HydroCompileRes.out_len]
			mem64[stack + frame.length] = t1
			a0 = t0
			a1 = t1
			invoke _bridge_copy
			mem64[stack + frame.output] = r0
			t0 = mem64[state + sapphire.ST_DEP_PATH]
			if t0 ~= 0 then
				index = 0
				t0 = mem64[stack + frame.res + defs.HydroCompileRes.mod_cache_cnt]
				while index <u t0 do
					t0 = mem64[stack + frame.res + defs.HydroCompileRes.mod_cache]
					t1 = index
					t1 <<= 6
					t0 += t1
					t1 = mem64[t0 + defs.ModCacheEntry.hash_ptr]
					if t1 ~= 0 then
						a0 = mem64[t0 + defs.ModCacheEntry.path_ptr]
						a1 = mem64[t0 + defs.ModCacheEntry.path_len]
						invoke _bridge_copy
						a0 := r0
						invoke sys.dep_record
					end
					index += 1
					t0 = mem64[stack + frame.res + defs.HydroCompileRes.mod_cache_cnt]
				end
			end
			a0 = workspace
			invoke hsys.workspace_destroy
			t0 = mem64[stack + frame.cacheable]
			if t0 ~= 0 then
				addr_stack @a0, frame.key
				a1 = mem64[stack + frame.output]
				a2 = mem64[stack + frame.length]
				invoke cache.hydro_store
			end
			r0 = mem64[stack + frame.output]
			r1 = mem64[stack + frame.length]
		.done:
		end
		ret
	end

align 4
// compile_hydro_source(arg0=canon_path, arg1=inc_file, arg2=inc_line) -> (ret0=buf_ptr, ret1=buf_len)
compile_hydro_source:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_path @ abi.s0, s_file @ abi.s1, s_line @ abi.s2, s_argv @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(spa: u8[sys.SPA_SIZE], out_buf: u64, out_len: u64, hydro_bin: u64, key: u8[32], cacheable: u64), align 16
			s_path = a0
			s_file = a1
			s_line = a2
			t0 = mem64[state + sapphire.ST_HYDRO_LOWER_MODE]
			if t0 == sapphire.HYDRO_LOWER_DIRECT_STRICT then
				a0 = s_file
				a1 = s_line
				addr.near @a2, _hb_m_disabled
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .chs_ret
			end
			t0 = mem64[state + sapphire.ST_TOOLS_HYDRO]
			if t0 == 0 then
				a0 = s_path
				a1 = s_file
				a2 = s_line
				invoke _compile_embedded
				goto .chs_ret
			end

			invoke find_hydro_bin
			mem64[stack + frame.hydro_bin] = r0
			t0 = 0
			mem64[stack + frame.cacheable] = t0
			t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
			t0 &= sapphire.CACHEF_DISABLED
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_EXE then
					a0 = s_path
					a1 = mem64[stack + frame.hydro_bin]
					addr_stack @a2, frame.key
					invoke _bridge_key
					mem64[stack + frame.cacheable] = r0
					if r0 ~= 0 then
						addr_stack @a0, frame.key
						invoke cache.hydro_lookup
						if r0 ~= 0 then
							goto .chs_ret
						end
					end
				end
			end

			a0 = mem64[state + sapphire.ST_INC_LEN]
			a0 <<= 1
			a0 += 7
			a0 <<= 3
			invoke sys.alloc
			s_argv = r0

			t0 = mem64[stack + frame.hydro_bin]
			mem64[s_argv] = t0
			addr.near @t0, _hb_arg_compile
			mem64[s_argv + 8] = t0
			mem64[s_argv + 16] = s_path
			addr.near @t0, _hb_arg_repro
			mem64[s_argv + 24] = t0
			s_idx = 4

			t0 = mem64[state + sapphire.ST_STD_DIR]
			if t0 ~= 0 then
				addr.near @t1, _hb_arg_std
				mem64[s_argv + s_idx * 8] = t1
				s_idx += 1
				mem64[s_argv + s_idx * 8] = t0
				s_idx += 1
			end

			a1 = mem64[state + sapphire.ST_INC_LEN]
			a2 = 0
			while a2 <s a1 do
				a0 = mem64[state + sapphire.ST_INC_DIRS]
				t0 = mem64[a0 + a2 * 8]
				addr.near @t1, _hb_arg_inc
				mem64[s_argv + s_idx * 8] = t1
				s_idx += 1
				mem64[s_argv + s_idx * 8] = t0
				s_idx += 1
				a2 += 1
			end
			t0 = 0
			mem64[s_argv + s_idx * 8] = t0

			mem64[stack + frame.out_buf] = t0
			mem64[stack + frame.out_len] = t0
			t1 = mem64[stack + frame.hydro_bin]
			mem64[stack + frame.spa + sys.SPA_EXE] = t1
			mem64[stack + frame.spa + sys.SPA_ARGV] = s_argv
			mem64[stack + frame.spa + sys.SPA_IN_BUF] = t0
			mem64[stack + frame.spa + sys.SPA_IN_LEN] = t0
			addr_stack @t1, frame.out_buf
			mem64[stack + frame.spa + sys.SPA_OUT_BUF] = t1
			addr_stack @t1, frame.out_len
			mem64[stack + frame.spa + sys.SPA_OUT_LEN] = t1
			mem64[stack + frame.spa + sys.SPA_TIMEOUT] = t0

			addr_stack @a0, frame.spa
			invoke sys.spawn_pipe
			if r0 ~= 0 then
				a0 = s_file
				a1 = s_line
				addr.near @a2, _hb_m_compile_fail
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .chs_ret
			end
			r0 = mem64[stack + frame.out_buf]
			r1 = mem64[stack + frame.out_len]
			if r0 == 0 then
				a0 = s_file
				a1 = s_line
				addr.near @a2, _hb_m_compile_fail
				invoke sys.diag_err
				r0 = 0
				r1 = 0
			else
				t0 = mem64[stack + frame.cacheable]
				if t0 ~= 0 then
					addr_stack @a0, frame.key
					a1 = mem64[stack + frame.out_buf]
					a2 = mem64[stack + frame.out_len]
					invoke cache.hydro_store
					r0 = mem64[stack + frame.out_buf]
					r1 = mem64[stack + frame.out_len]
				end
			end
			.chs_ret:
		end
		ret
	end

align 4
// synthesize_hydro_root(arg0=canon_path) -> (ret0=buf_ptr, ret1=buf_len)
synthesize_hydro_root:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_path @ abi.s0, s_buf @ abi.s1, s_cap @ abi.s2, s_pos @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_path = a0
			t0 = mem64[state + sapphire.ST_HYDRO_LOWER_MODE]
			if t0 == sapphire.HYDRO_LOWER_DIRECT_STRICT then
				a0 = s_path
				a1 = 1
				addr.near @a2, _hb_m_disabled
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .shr_ret
			end
			invoke sys.strlen
			s_cap = r0
			s_cap += 512
			a0 = s_cap
			a0 += 1
			invoke sys.alloc
			s_buf = r0
			s_pos = 0

			a0 = s_buf
			a1 = s_pos
			a2 = s_cap
			addr.near @a3, _hb_root_pre
			invoke sys.buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = s_cap
			a3 = s_path
			invoke sys.buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = s_cap
			addr.near @a3, _hb_root_post
			invoke sys.buf_append_cstr
			s_pos = r0

			r0 = s_buf
			r1 = s_pos
		.shr_ret:
		end
		ret
	end

align 4
// check_hydro_companion_conflict(arg0=canon_asm_path, arg1=src_ptr, arg2=src_len, arg3=inc_file, arg4=inc_line) -> ret0=1(ok)/0(conflict)
check_hydro_companion_conflict:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_path @ abi.s0, s_file @ abi.s1, s_line @ abi.s2, s_hpath @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_path = a0
			s_file = a3
			s_line = a4

			if a2 <u 21 then
				r0 = 1
				goto .chc_ret
			end
			addr.near @a0, _hb_gen_hdr
			s_idx = 0
			while s_idx <u 21 do
				t0:32 = mem8[a1 + s_idx]
				t1:32 = mem8[a0 + s_idx]
				if t0:32 ~= t1:32 then
					r0 = 1
					goto .chc_ret
				end
				s_idx += 1
			end

			a0 = s_path
			invoke sys.strlen
			if r0 <u 4 then
				r0 = 1
				goto .chc_ret
			end
			s_idx = r0
			s_idx -= 4
			a0 = s_path
			a0 += s_idx
			t0:32 = mem8[a0]
			if t0:32 ~= '.' then
				r0 = 1
				goto .chc_ret
			end
			t0:32 = mem8[a0 + 1]
			if t0:32 ~= 'a' then
				r0 = 1
				goto .chc_ret
			end
			t0:32 = mem8[a0 + 2]
			if t0:32 ~= 's' then
				r0 = 1
				goto .chc_ret
			end
			t0:32 = mem8[a0 + 3]
			if t0:32 ~= 'm' then
				r0 = 1
				goto .chc_ret
			end

			a0 = s_idx
			a0 += 7
			invoke sys.alloc
			s_hpath = r0
			a1 = 0
			while a1 <u s_idx do
				t0:32 = mem8[s_path + a1]
				mem8[s_hpath + a1] = t0
				a1 += 1
			end
			a0 = s_hpath
			a0 += s_idx
			t0 = '.'
			mem8[a0] = t0
			t0 = 'h'
			mem8[a0 + 1] = t0
			t0 = 'y'
			mem8[a0 + 2] = t0
			t0 = 'd'
			mem8[a0 + 3] = t0
			t0 = 'r'
			mem8[a0 + 4] = t0
			t0 = 'o'
			mem8[a0 + 5] = t0
			t0 = 0
			mem8[a0 + 6] = t0

			s_idx = 0
			.chc_mod_lp:
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if s_idx <s t0 then
				t1 = mem64[state + sapphire.ST_MODS]
				a0 = s_idx
				t0 = sapphire.MOD_SIZE
				a0 *= t0
				t1 += a0
				a1 = mem64[t1 + sapphire.MOD_NORM]
				a0 = s_hpath
				invoke sys.streq
				if r0 ~= 0 then
					a0 = s_file
					a1 = s_line
					addr.near @a2, _hb_m_conflict
					invoke sys.diag_err
					r0 = 0
					goto .chc_ret
				end
				s_idx += 1
				goto .chc_mod_lp
			end
			r0 = 1
			.chc_ret:
		end
		ret
	end

contract check_hydro_vs_asm_conflict
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// check_hydro_vs_asm_conflict(arg0=canon_hydro_path, arg1=inc_file, arg2=inc_line) -> ret0=1(ok)/0(conflict)
// Symmetric check when a generated .asm companion was imported BEFORE its .hydro source.
align 4
check_hydro_vs_asm_conflict:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_path @ abi.s0, s_file @ abi.s1, s_line @ abi.s2, s_apath @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_path = a0
			s_file = a1
			s_line = a2
			a0 = s_path
			invoke sys.strlen
			if r0 <u 6 then
				r0 = 1
				goto .cha_ret
			end
			s_idx = r0
			s_idx -= 6
			a0 = s_idx
			a0 += 5
			invoke sys.alloc
			s_apath = r0
			a1 = 0
			while a1 <u s_idx do
				t0:32 = mem8[s_path + a1]
				mem8[s_apath + a1] = t0:32
				a1 += 1
			end
			a0 = s_apath
			a0 += s_idx
			t0 = '.'
			mem8[a0] = t0:32
			t0 = 'a'
			mem8[a0 + 1] = t0:32
			t0 = 's'
			mem8[a0 + 2] = t0:32
			t0 = 'm'
			mem8[a0 + 3] = t0:32
			t0 = 0
			mem8[a0 + 4] = t0:32

			s_idx = 0
			.cha_mod_lp:
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if s_idx <s t0 then
				t1 = mem64[state + sapphire.ST_MODS]
				a0 = s_idx
				t0 = sapphire.MOD_SIZE
				a0 *= t0
				t1 += a0
				a1 = mem64[t1 + sapphire.MOD_NORM]
				a0 = s_apath
				invoke sys.streq
				if r0 ~= 0 then
					a0 = s_apath
					invoke sys.read_file
					if r0 ~= 0 then
						if r1 >=u 21 then
							a1 = 0
							addr.near @a2, _hb_gen_hdr
							while a1 <u 21 do
								t0:32 = mem8[r0 + a1]
								t1:32 = mem8[a2 + a1]
								if t0:32 ~= t1:32 then
									break
								end
								a1 += 1
							end
							if a1 == 21 then
								a0 = s_file
								a1 = s_line
								addr.near @a2, _hb_m_conflict
								invoke sys.diag_err
								r0 = 0
								goto .cha_ret
							end
						end
					end
				end
				s_idx += 1
				goto .cha_mod_lp
			end
			r0 = 1
			.cha_ret:
		end
		ret
	end

_hb_dot_hydro:    byte "./hydro", 0
_hb_hydro:        byte "hydro", 0
_hb_arg_compile:  byte "compile", 0
_hb_arg_repro:    byte "--reproducible", 0
_hb_arg_std:      byte "-S", 0
_hb_arg_inc:      byte "-I", 0
_hb_gen_hdr:      byte "// Generated by hydro", 0
_hb_m_disabled: byte "legacy hydro text renderer disabled by --no-legacy-hydro-text", 0
_hb_m_compile_fail: byte "hydro compilation failed", 0
_hb_m_read_fail: byte "failed to read hydro source", 0
_hb_m_conflict:   byte "conflicting import: generated .asm companion imported alongside its .hydro source", 0
_hb_root_pre:     byte "import \"std/host_exe.asm\" as host\nimport \"", 0
_hb_root_post:    byte "\" as app\norg host.ORG_BASE\nlink app.main as image\nemit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)\nemit host.start_main(entry_fn=app.main)\nemit image.text\nemit image.rodata\ntext_end:\nalign host.PAGE_SIZE\ndata_start:\nemit image.data\ndata_end:\nemit image.bss\nmem_end:\nemit host.footer\n", 0
align 4
