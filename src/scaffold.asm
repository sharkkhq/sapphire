// src/scaffold.asm — Deterministic invariant-preserving scaffolding (`sapphire scaffold`)
// Portable across sysv_x64, aapcs64, and darwin_a64; 100% contract-verified.
// Subcommands:
//   sapphire new project <name> [--json]
//   sapphire scaffold contract <file.asm> <sym> [--target <abi,...>] [--check-unemitted] [--std-pin] [--pin-safe] [--json]
//   sapphire scaffold routine <name> [--in <0..6>] [--out <0..2>] [--save <0..5>] [--locals "<spec>"] [--hydro "<sig>"] [--pin-safe] [--json]
//   sapphire scaffold struct <Name> --fields "a:u64,b:u32,c:u8[16]" [--layout c|packed] [--json]
//   sapphire scaffold module <name> [--layer L0|L1|L2] [--regions rodata,text] [--json]

// ============================================================================
// Contracts
// ============================================================================

contract _parse_prim_size
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _emit_json_wrap
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

contract _run_scaffold_routine
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

contract _run_scaffold_struct
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

contract _run_scaffold_module
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

contract _run_scaffold_contract
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

contract _run_scaffold_project
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

contract run_scaffold_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================

align 4
// _parse_prim_size(arg0=ptr, arg1=len) -> (ret0=size_bytes (0=unknown), ret1=align_bytes)
_parse_prim_size:
	do
		let ptr @ abi.arg0, len @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let c0 @ abi.t0, c1 @ abi.t1, c2 @ abi.arg2
		if len == 2 then
			c0:32 = mem8[ptr]
			c1:32 = mem8[ptr + 1]
			if c1:32 == '8' then
				if c0:32 == 'u' then
					r0 = 1
					r1 = 1
					ret
				end
				if c0:32 == 'i' then
					r0 = 1
					r1 = 1
					ret
				end
			end
		elseif len == 3 then
			c0:32 = mem8[ptr]
			c1:32 = mem8[ptr + 1]
			c2:32 = mem8[ptr + 2]
			if c0:32 == 'p' then
				if c1:32 == 't' then
					if c2:32 == 'r' then
						r0 = 8
						r1 = 8
						ret
					end
				end
			end
			if c1:32 == '1' then
				if c2:32 == '6' then
					if c0:32 == 'u' then
						r0 = 2
						r1 = 2
						ret
					end
					if c0:32 == 'i' then
						r0 = 2
						r1 = 2
						ret
					end
				end
			elseif c1:32 == '3' then
				if c2:32 == '2' then
					if c0:32 == 'u' then
						r0 = 4
						r1 = 4
						ret
					end
					if c0:32 == 'i' then
						r0 = 4
						r1 = 4
						ret
					end
					if c0:32 == 'f' then
						r0 = 4
						r1 = 4
						ret
					end
				end
			elseif c1:32 == '6' then
				if c2:32 == '4' then
					if c0:32 == 'u' then
						r0 = 8
						r1 = 8
						ret
					end
					if c0:32 == 'i' then
						r0 = 8
						r1 = 8
						ret
					end
					if c0:32 == 'f' then
						r0 = 8
						r1 = 8
						ret
					end
				end
			end
		elseif len == 5 then
			c0:32 = mem8[ptr]
			c1:32 = mem8[ptr + 1]
			c2:32 = mem8[ptr + 2]
			if c1:32 == 's' then
				if c2:32 == 'i' then
					if c0:32 == 'u' then
						r0 = 8
						r1 = 8
						ret
					end
					if c0:32 == 'i' then
						r0 = 8
						r1 = 8
						ret
					end
				end
			end
		end
		r0 = 0
		r1 = 0
		ret
	end

align 4
// _emit_json_wrap(arg0=kind_cstr, arg1=name_cstr, arg2=is_json) — flushes ST_OUT_BUF as text or JSON {"kind":...,"name":...,"code":...}
_emit_json_wrap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let kstr @ abi.s0, nstr @ abi.s1, is_j @ abi.s2, cbuf @ abi.s3, clen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			kstr = a0
			nstr = a1
			is_j = a2
			t0 = is_j
			t0 &= cli.CFGF_JSON
			if t0 == 0 then
				t0 = is_j
				t0 &= cli.CFGF_NO_STDOUT
				if t0 == 0 then
					a2 = mem64[state + sapphire.ST_OUT_LEN]
					if a2 ~= 0 then
						a0 = 1
						a1 = mem64[state + sapphire.ST_OUT_BUF]
						invoke sys.write_fd
					end
				end
				goto .ejw_ret
			end
			// Copy code buffer to arena so we can reuse ST_OUT_BUF for JSON
			clen = mem64[state + sapphire.ST_OUT_LEN]
			a0 = clen
			a0 += 1
			invoke sys.alloc
			cbuf = r0
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			t0 = 0
			while t0 <u clen do
				t1:32 = mem8[a1 + t0]
				mem8[cbuf + t0] = t1:32
				t0 += 1
			end
			t1 = 0
			mem8[cbuf + clen] = t1:32

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, sc_j_kind
			invoke sys.out_cstr
			a0 = kstr
			invoke sys.out_json_cstr
			addr.near @a0, sc_j_name
			invoke sys.out_cstr
			a0 = nstr
			invoke sys.out_json_cstr
			addr.near @a0, sc_j_code
			invoke sys.out_cstr
			a0 = cbuf
			a1 = clen
			invoke sys.out_json_str
			addr.near @a0, sc_j_close
			invoke sys.out_cstr

			t0 = is_j
			t0 &= cli.CFGF_NO_STDOUT
			if t0 == 0 then
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			.ejw_ret:
		end
		ret
	end

// ============================================================================
// Subcommand 1: `sapphire scaffold routine <name>`
// ============================================================================

align 4
_run_scaffold_routine:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, nm @ abi.s1, nin @ abi.s2, nout @ abi.s3, nsave @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_j: u64, locs: u64, hydro: u64, pin_safe: u64, idx: u64, smax: u64), align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			mem64[stack + frame.is_j] = t0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_PIN_SAFE
			mem64[stack + frame.pin_safe] = t0
			t0 = mem64[cfg + cli.CFG_OPT_LOCALS]
			mem64[stack + frame.locs] = t0
			t0 = mem64[cfg + cli.CFG_OPT_HYDRO]
			mem64[stack + frame.hydro] = t0

			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 <u 2 then
				a0 = 2
				addr.near @a1, sc_err_rt_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rsr_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			nm = mem64[t0 + 8]

			// Reject reserved identifier / register name upfront
			a0 = nm
			invoke query._classify_ident
			if r0 ~= 0 then
				a0 = 2
				addr.near @a1, sc_err_bad_id
				invoke sys.write_cstr
				a0 = 2
				a1 = nm
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, sc_s_nl
				invoke sys.write_cstr
				r0 = 1
				goto .rsr_ret
			end

			nin = 0
			a0 = mem64[cfg + cli.CFG_OPT_IN]
			if a0 ~= 0 then
				invoke sys.parse_u64
				if r1 == 0 then
					a0 = 2
					addr.near @a1, sc_err_rt_in
					invoke sys.write_cstr
					r0 = 2
					goto .rsr_ret
				end
				nin = r0
			end
			if nin >u 6 then
				a0 = 2
				addr.near @a1, sc_err_rt_in
				invoke sys.write_cstr
				r0 = 2
				goto .rsr_ret
			end
			a0 = mem64[state + sapphire.ST_ABI]
			if a0 ~= 0 then
				invoke sapphire.abi_profile
				t0 = mem64[r0 + sapphire.AP_INT_ARGS]
				if t0 == 0 then
					a0 = 2
					addr.near @a1, sc_err_i386
					invoke sys.write_cstr
					r0 = 2
					goto .rsr_ret
				end
				if nin >u t0 then
					a0 = 2
					addr.near @a1, sc_err_win64_in
					invoke sys.write_cstr
					r0 = 2
					goto .rsr_ret
				end
			end

			nout = 0
			a0 = mem64[cfg + cli.CFG_OPT_OUT]
			if a0 ~= 0 then
				invoke sys.parse_u64
				if r1 == 0 then
					a0 = 2
					addr.near @a1, sc_err_rt_out
					invoke sys.write_cstr
					r0 = 2
					goto .rsr_ret
				end
				nout = r0
			end
			if nout >u 2 then
				a0 = 2
				addr.near @a1, sc_err_rt_out
				invoke sys.write_cstr
				r0 = 2
				goto .rsr_ret
			end

			nsave = 0
			a0 = mem64[cfg + cli.CFG_OPT_SAVE]
			if a0 ~= 0 then
				invoke sys.parse_u64
				if r1 == 0 then
					a0 = 2
					addr.near @a1, sc_err_rt_save
					invoke sys.write_cstr
					r0 = 2
					goto .rsr_ret
				end
				nsave = r0
			end
			if nsave >u 5 then
				a0 = 2
				addr.near @a1, sc_err_rt_save
				invoke sys.write_cstr
				r0 = 2
				goto .rsr_ret
			end

			// Estimate safe portable stack_max (rounded up for AArch64 + x64 alignment)
			t0 = nsave
			t0 += 1                     // lr
			t0 <<= 3                    // * 8
			t0 += 15
			t1 = -16
			t0 &= t1
			a0 = mem64[stack + frame.locs]
			if a0 ~= 0 then
				t0 += 128
			end
			if nsave == 0 then
				if a0 == 0 then
					t0 = 0
				end
			end
			mem64[stack + frame.smax] = t0

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			// Optional `// hydro: ...` comment
			a0 = mem64[stack + frame.hydro]
			if a0 ~= 0 then
				addr.near @a0, sc_s_hydro_pfx
				invoke sys.out_cstr
				a0 = mem64[stack + frame.hydro]
				invoke sys.out_cstr
				a0 = 10
				invoke sys.out_push_byte
			end

			// `contract <name>`
			addr.near @a0, sc_s_ct
			invoke sys.out_cstr
			a0 = nm
			invoke sys.out_cstr
			a0 = 10
			invoke sys.out_push_byte

			// `\tinputs    ...`
			addr.near @a0, sc_s_in
			invoke sys.out_cstr
			if nin == 0 then
				addr.near @a0, sc_s_none
				invoke sys.out_cstr
			else
				t0 = 0
				mem64[stack + frame.idx] = t0
				.rsr_in_lp:
				t0 = mem64[stack + frame.idx]
				if t0 >=u nin then
					goto .rsr_in_done
				end
				if t0 ~= 0 then
					addr.near @a0, sc_s_comma
					invoke sys.out_cstr
				end
				addr.near @a0, sc_s_abi_arg
				invoke sys.out_cstr
				a0 = mem64[stack + frame.idx]
				invoke sys.out_dec
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rsr_in_lp
				.rsr_in_done:
			end
			a0 = 10
			invoke sys.out_push_byte

			// `\toutputs   ...`
			addr.near @a0, sc_s_out
			invoke sys.out_cstr
			if nout == 0 then
				addr.near @a0, sc_s_none
				invoke sys.out_cstr
			else
				addr.near @a0, sc_s_abi_ret0
				invoke sys.out_cstr
				if nout == 2 then
					addr.near @a0, sc_s_comma
					invoke sys.out_cstr
					addr.near @a0, sc_s_abi_ret1
					invoke sys.out_cstr
				end
			end
			a0 = 10
			invoke sys.out_push_byte

			// `\tclobbers  flags` when frame/outputs touch flags (x86-64 sub rsp / xor eax, eax), else `none`
			a0 = mem64[stack + frame.locs]
			t0 = nsave
			t0 |= nout
			t0 |= a0
			if t0 ~= 0 then
				addr.near @a0, sc_s_clob_flags
			else
				addr.near @a0, sc_s_clob_none
			end
			invoke sys.out_cstr

			// `\tstack_max <N>\n\tstack_net 0\nend\n`
			addr.near @a0, sc_s_smax
			invoke sys.out_cstr
			a0 = mem64[stack + frame.smax]
			invoke sys.out_dec
			addr.near @a0, sc_s_snet_end
			invoke sys.out_cstr

			// Routine label + portable `do ... end` body
			a0 = nm
			invoke sys.out_cstr
			addr.near @a0, sc_s_do_open
			invoke sys.out_cstr

			if nin ~= 0 then
				addr.near @a0, sc_s_let2
				invoke sys.out_cstr
				t0 = 0
				mem64[stack + frame.idx] = t0
				.rsr_la_lp:
				t0 = mem64[stack + frame.idx]
				if t0 >=u nin then
					goto .rsr_la_done
				end
				if t0 ~= 0 then
					addr.near @a0, sc_s_comma
					invoke sys.out_cstr
				end
				a0 = 'a'
				invoke sys.out_push_byte
				a0 = mem64[stack + frame.idx]
				invoke sys.out_dec
				addr.near @a0, sc_s_at_arg
				invoke sys.out_cstr
				a0 = mem64[stack + frame.idx]
				invoke sys.out_dec
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rsr_la_lp
				.rsr_la_done:
				a0 = 10
				invoke sys.out_push_byte
			end

			if nout ~= 0 then
				addr.near @a0, sc_s_let2
				invoke sys.out_cstr
				addr.near @a0, sc_s_let_r0
				invoke sys.out_cstr
				if nout == 2 then
					addr.near @a0, sc_s_let_r1
					invoke sys.out_cstr
				end
				a0 = 10
				invoke sys.out_push_byte
			end

			if nsave ~= 0 then
				addr.near @a0, sc_s_let2
				invoke sys.out_cstr
				t0 = 0
				mem64[stack + frame.idx] = t0
				.rsr_ls_lp:
				t0 = mem64[stack + frame.idx]
				if t0 >=u nsave then
					goto .rsr_ls_done
				end
				if t0 ~= 0 then
					addr.near @a0, sc_s_comma
					invoke sys.out_cstr
				end
				addr.near @a0, sc_s_sv_nm
				invoke sys.out_cstr
				a0 = mem64[stack + frame.idx]
				invoke sys.out_dec
				addr.near @a0, sc_s_at_s
				invoke sys.out_cstr
				a0 = mem64[stack + frame.idx]
				invoke sys.out_dec
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rsr_ls_lp
				.rsr_ls_done:
				a0 = 10
				invoke sys.out_push_byte
			end

			// Optional `frame save ... end`
			a0 = mem64[stack + frame.locs]
			t0 = nsave
			t0 |= a0
			if t0 ~= 0 then
				addr.near @a0, sc_s_fr_open
				invoke sys.out_cstr
				t0 = 0
				mem64[stack + frame.idx] = t0
				.rsr_fs_lp:
				t0 = mem64[stack + frame.idx]
				if t0 >=u nsave then
					goto .rsr_fs_done
				end
				addr.near @a0, sc_s_comma_s
				invoke sys.out_cstr
				a0 = mem64[stack + frame.idx]
				invoke sys.out_dec
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rsr_fs_lp
				.rsr_fs_done:
				a0 = mem64[stack + frame.locs]
				if a0 ~= 0 then
					addr.near @a0, sc_s_fr_loc1
					invoke sys.out_cstr
					a0 = mem64[stack + frame.locs]
					invoke sys.out_cstr
					a0 = ')'
					invoke sys.out_push_byte
				end
				addr.near @a0, sc_s_fr_al16
				invoke sys.out_cstr
				if nout >=u 1 then
					addr.near @a0, sc_s_ret0_zero3
					invoke sys.out_cstr
				end
				if nout == 2 then
					addr.near @a0, sc_s_ret1_zero3
					invoke sys.out_cstr
				end
				addr.near @a0, sc_s_fr_end
				invoke sys.out_cstr
			else
				if nout >=u 1 then
					addr.near @a0, sc_s_ret0_zero2
					invoke sys.out_cstr
				end
				if nout == 2 then
					addr.near @a0, sc_s_ret1_zero2
					invoke sys.out_cstr
				end
			end

			addr.near @a0, sc_s_do_end
			invoke sys.out_cstr

			addr.near @a0, sc_sub_routine
			a1 = nm
			a2 = mem64[stack + frame.is_j]
			invoke _emit_json_wrap
			r0 = 0
			.rsr_ret:
		end
		ret
	end

// ============================================================================
// Subcommand 2: `sapphire scaffold struct <Name> --fields "a:u64,b:u32,..."`
// ============================================================================

align 4
_run_scaffold_struct:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, nm @ abi.s1, p @ abi.s2, off @ abi.s3, max_al @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_j: u64, is_packed: u64, f_spec: u64, f_names: u64, f_offs: u64, f_cnt: u64, f_cap: u64, nm_s: u64, nm_l: u64, ty_s: u64, ty_l: u64, arr_n: u64, fsz: u64, fal: u64, idx: u64), align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			mem64[stack + frame.is_j] = t0

			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 <u 2 then
				a0 = 2
				addr.near @a1, sc_err_st_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rss_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			nm = mem64[t0 + 8]

			a0 = nm
			invoke query._classify_ident
			if r0 ~= 0 then
				a0 = 2
				addr.near @a1, sc_err_bad_id
				invoke sys.write_cstr
				a0 = 2
				a1 = nm
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, sc_s_nl
				invoke sys.write_cstr
				r0 = 1
				goto .rss_ret
			end

			p = mem64[cfg + cli.CFG_OPT_FIELDS]
			if p == 0 then
				a0 = 2
				addr.near @a1, sc_err_st_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rss_ret
			end
			mem64[stack + frame.f_spec] = p

			t0 = 0
			mem64[stack + frame.is_packed] = t0
			a0 = mem64[cfg + cli.CFG_OPT_LAYOUT]
			if a0 ~= 0 then
				addr.near @a1, sc_s_packed
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.is_packed] = t0
				end
			end

			// Allocate growable arrays for field names & computed offsets (no artificial cap)
			t0 = 16
			mem64[stack + frame.f_cap] = t0
			t0 = 0
			mem64[stack + frame.f_cnt] = t0
			a0 = 16 * 8
			invoke sys.alloc
			mem64[stack + frame.f_names] = r0
			a0 = 16 * 8
			invoke sys.alloc
			mem64[stack + frame.f_offs] = r0

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, sc_s_struct
			invoke sys.out_cstr
			a0 = nm
			invoke sys.out_cstr
			t0 = mem64[stack + frame.is_packed]
			if t0 ~= 0 then
				addr.near @a0, sc_s_lay_p
			else
				addr.near @a0, sc_s_lay_c
			end
			invoke sys.out_cstr

			off = 0
			max_al = 1
			p = mem64[stack + frame.f_spec]

			.rss_flp:
			// Skip leading spaces/commas
			.rss_ws:
			t0:32 = mem8[p]
			if t0:32 == ' ' then
				p += 1
				goto .rss_ws
			end
			if t0:32 == ',' then
				p += 1
				goto .rss_ws
			end
			if t0:32 == 0 then
				goto .rss_fdone
			end

			// Parse field name up to ':'
			mem64[stack + frame.nm_s] = p
			t0 = 0
			.rss_nm_lp:
			t1:32 = mem8[p]
			if t1:32 == 0 then
				a0 = 2
				addr.near @a1, sc_err_st_fld
				invoke sys.write_cstr
				r0 = 2
				goto .rss_ret
			end
			if t1:32 == ':' then
				goto .rss_nm_got
			end
			p += 1
			t0 += 1
			goto .rss_nm_lp
			.rss_nm_got:
			if t0 == 0 then
				a0 = 2
				addr.near @a1, sc_err_st_fld
				invoke sys.write_cstr
				r0 = 2
				goto .rss_ret
			end
			mem64[stack + frame.nm_l] = t0
			p += 1                      // skip ':'

			// Skip spaces after ':'
			.rss_tws:
			t0:32 = mem8[p]
			if t0:32 == ' ' then
				p += 1
				goto .rss_tws
			end

			// Parse base type up to '[' or ',' or ' ' or NUL
			mem64[stack + frame.ty_s] = p
			t0 = 0
			.rss_ty_lp:
			t1:32 = mem8[p]
			if t1:32 == 0 then
				goto .rss_ty_got
			end
			if t1:32 == ',' then
				goto .rss_ty_got
			end
			if t1:32 == '[' then
				goto .rss_ty_got
			end
			if t1:32 == ' ' then
				goto .rss_ty_got
			end
			p += 1
			t0 += 1
			goto .rss_ty_lp
			.rss_ty_got:
			mem64[stack + frame.ty_l] = t0

			a0 = mem64[stack + frame.ty_s]
			a1 = t0
			invoke _parse_prim_size
			if r0 == 0 then
				a0 = 2
				addr.near @a1, sc_err_st_ty
				invoke sys.write_cstr
				r0 = 2
				goto .rss_ret
			end
			mem64[stack + frame.fsz] = r0
			mem64[stack + frame.fal] = r1

			// Optional [N] array count
			t0 = 1
			mem64[stack + frame.arr_n] = t0
			t1:32 = mem8[p]
			if t1:32 == '[' then
				p += 1
				t0 = 0
				.rss_arr_lp:
				t1:32 = mem8[p]
				if t1:32 == ']' then
					p += 1
					goto .rss_arr_got
				end
				if t1:32 <u '0' then
					a0 = 2
					addr.near @a1, sc_err_st_fld
					invoke sys.write_cstr
					r0 = 2
					goto .rss_ret
				end
				if t1:32 >u '9' then
					a0 = 2
					addr.near @a1, sc_err_st_fld
					invoke sys.write_cstr
					r0 = 2
					goto .rss_ret
				end
				a0 = 10
				t0 *= a0
				t1 -= '0'
				t0 += t1
				p += 1
				goto .rss_arr_lp
				.rss_arr_got:
				if t0 == 0 then
					a0 = 2
					addr.near @a1, sc_err_st_fld
					invoke sys.write_cstr
					r0 = 2
					goto .rss_ret
				end
				mem64[stack + frame.arr_n] = t0
			end

			// Align offset when layout=c
			t0 = mem64[stack + frame.is_packed]
			if t0 == 0 then
				t1 = mem64[stack + frame.fal]
				if t1 >u max_al then
					max_al = t1
				end
				t1 -= 1
				off += t1
				t1 = ~t1
				off &= t1
			end

			// Copy field name into arena cstr and record (name, off)
			a0 = mem64[stack + frame.nm_l]
			a0 += 1
			invoke sys.alloc
			a1 = r0
			a2 = mem64[stack + frame.nm_s]
			t0 = 0
			t1 = mem64[stack + frame.nm_l]
			while t0 <u t1 do
				r0:32 = mem8[a2 + t0]
				mem8[a1 + t0] = r0:32
				t0 += 1
			end
			r0 = 0
			mem8[a1 + t1] = r0:32
			mem64[stack + frame.nm_s] = a1

			// Grow f_names/f_offs if needed
			t0 = mem64[stack + frame.f_cnt]
			t1 = mem64[stack + frame.f_cap]
			if t0 >=u t1 then
				t1 <<= 1
				mem64[stack + frame.f_cap] = t1
				a0 = t1
				a0 <<= 3
				invoke sys.alloc
				a1 = r0
				a2 = mem64[stack + frame.f_names]
				t0 = 0
				t1 = mem64[stack + frame.f_cnt]
				while t0 <u t1 do
					r0 = mem64[a2 + t0 * 8]
					mem64[a1 + t0 * 8] = r0
					t0 += 1
				end
				mem64[stack + frame.f_names] = a1

				a0 = mem64[stack + frame.f_cap]
				a0 <<= 3
				invoke sys.alloc
				a1 = r0
				a2 = mem64[stack + frame.f_offs]
				t0 = 0
				t1 = mem64[stack + frame.f_cnt]
				while t0 <u t1 do
					r0 = mem64[a2 + t0 * 8]
					mem64[a1 + t0 * 8] = r0
					t0 += 1
				end
				mem64[stack + frame.f_offs] = a1
			end
			t0 = mem64[stack + frame.f_cnt]
			a1 = mem64[stack + frame.f_names]
			a2 = mem64[stack + frame.nm_s]
			mem64[a1 + t0 * 8] = a2
			a1 = mem64[stack + frame.f_offs]
			mem64[a1 + t0 * 8] = off
			t0 += 1
			mem64[stack + frame.f_cnt] = t0

			// Emit `\t<name>: <type>[<N>]\n`
			a0 = 9
			invoke sys.out_push_byte
			a0 = mem64[stack + frame.nm_s]
			invoke sys.out_cstr
			addr.near @a0, sc_s_colsp
			invoke sys.out_cstr
			a0 = mem64[stack + frame.ty_s]
			a1 = mem64[stack + frame.ty_l]
			invoke sys.out_bytes
			t0 = mem64[stack + frame.arr_n]
			if t0 >u 1 then
				a0 = '['
				invoke sys.out_push_byte
				a0 = mem64[stack + frame.arr_n]
				invoke sys.out_dec
				a0 = ']'
				invoke sys.out_push_byte
			end
			a0 = 10
			invoke sys.out_push_byte

			t0 = mem64[stack + frame.fsz]
			t1 = mem64[stack + frame.arr_n]
			t0 *= t1
			off += t0
			goto .rss_flp

			.rss_fdone:
			// Tail-pad struct size to max_al when layout=c
			t0 = mem64[stack + frame.is_packed]
			if t0 == 0 then
				t1 = max_al
				t1 -= 1
				off += t1
				t1 = ~t1
				off &= t1
			end

			addr.near @a0, sc_s_end_nl
			invoke sys.out_cstr

			// Emit `assert <Name>.SIZE == <off>` and per-field offset asserts
			addr.near @a0, sc_s_asrt
			invoke sys.out_cstr
			a0 = nm
			invoke sys.out_cstr
			addr.near @a0, sc_s_size_eq
			invoke sys.out_cstr
			a0 = off
			invoke sys.out_dec
			a0 = 10
			invoke sys.out_push_byte

			t0 = 0
			mem64[stack + frame.idx] = t0
			.rss_as_lp:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.f_cnt]
			if t0 >=u t1 then
				goto .rss_done
			end
			addr.near @a0, sc_s_asrt
			invoke sys.out_cstr
			a0 = nm
			invoke sys.out_cstr
			a0 = '.'
			invoke sys.out_push_byte
			t0 = mem64[stack + frame.idx]
			a1 = mem64[stack + frame.f_names]
			a0 = mem64[a1 + t0 * 8]
			invoke sys.out_cstr
			addr.near @a0, sc_s_eqeq
			invoke sys.out_cstr
			t0 = mem64[stack + frame.idx]
			a1 = mem64[stack + frame.f_offs]
			a0 = mem64[a1 + t0 * 8]
			invoke sys.out_dec
			a0 = 10
			invoke sys.out_push_byte
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .rss_as_lp

			.rss_done:
			addr.near @a0, sc_sub_struct
			a1 = nm
			a2 = mem64[stack + frame.is_j]
			invoke _emit_json_wrap
			r0 = 0
			.rss_ret:
		end
		ret
	end

// ============================================================================
// Subcommand 3: `sapphire scaffold module <name>`
// ============================================================================

align 4
_run_scaffold_module:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, nm @ abi.s1, layer @ abi.s2, regs @ abi.s3, p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_j: u64, seg: u64, slen: u64), align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			mem64[stack + frame.is_j] = t0

			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 <u 2 then
				a0 = 2
				addr.near @a1, sc_err_mod_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rsm_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			nm = mem64[t0 + 8]
			layer = mem64[cfg + cli.CFG_OPT_LAYER]
			if layer == 0 then
				addr.near @layer, sc_s_l1
			end
			regs = mem64[cfg + cli.CFG_OPT_REGIONS]
			if regs == 0 then
				addr.near @regs, sc_s_def_regs
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, sc_s_mod_hdr1
			invoke sys.out_cstr
			a0 = nm
			invoke sys.out_cstr
			addr.near @a0, sc_s_mod_hdr2
			invoke sys.out_cstr
			a0 = layer
			invoke sys.out_cstr
			addr.near @a0, sc_s_mod_hdr3
			invoke sys.out_cstr
			a0 = regs
			invoke sys.out_cstr
			addr.near @a0, sc_s_mod_ver
			invoke sys.out_cstr

			p = regs
			.rsm_rlp:
			t0:32 = mem8[p]
			if t0:32 == ' ' then
				p += 1
				goto .rsm_rlp
			end
			if t0:32 == ',' then
				p += 1
				goto .rsm_rlp
			end
			if t0:32 == 0 then
				goto .rsm_done
			end
			mem64[stack + frame.seg] = p
			t0 = 0
			.rsm_scan:
			t1:32 = mem8[p]
			if t1:32 == 0 then
				goto .rsm_have
			end
			if t1:32 == ',' then
				goto .rsm_have
			end
			if t1:32 == ' ' then
				goto .rsm_have
			end
			p += 1
			t0 += 1
			goto .rsm_scan
			.rsm_have:
			mem64[stack + frame.slen] = t0
			if t0 ~= 0 then
				addr.near @a0, sc_s_reg_open
				invoke sys.out_cstr
				a0 = mem64[stack + frame.seg]
				a1 = mem64[stack + frame.slen]
				invoke sys.out_bytes
				addr.near @a0, sc_s_reg_close
				invoke sys.out_cstr
			end
			goto .rsm_rlp

			.rsm_done:
			addr.near @a0, sc_sub_module
			a1 = nm
			a2 = mem64[stack + frame.is_j]
			invoke _emit_json_wrap
			r0 = 0
			.rsm_ret:
		end
		ret
	end

// ============================================================================
// Subcommand 4: `sapphire scaffold contract <file.asm> <sym>`
// Analyzes an existing routine body using the contract prover (ST_QUERY_LINE=-1)
// and synthesizes a verified portable `contract` block (single or multi-target).
// ============================================================================

align 4
_run_scaffold_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, sym_nm @ abi.s1, qso @ abi.s2, abid @ abi.s3, lifted @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_j: u64, in_p: u64, actx: u64, found_sym: u64, mod_idx: u64, existing_ct: u64, in_mask: u64, out_mask: u64, clob_mask: u64, flags_bit: u64, peak_stk: u64, snet: u64, pin_safe: u64, profile: u64, roles: u64), align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			mem64[stack + frame.is_j] = t0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_PIN_SAFE
			mem64[stack + frame.pin_safe] = t0

			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 <u 3 then
				a0 = 2
				addr.near @a1, sc_err_ct_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rsc_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			a0 = mem64[t0 + 8]
			mem64[stack + frame.in_p] = a0
			sym_nm = mem64[t0 + 16]

			invoke toml.discover_and_load
			invoke toml.discover_std

			abid = mem64[state + sapphire.ST_ABI]
			if abid == 0 then
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					abid = sapphire.ABI_AAPCS64
				else
					abid = sapphire.ABI_SYSV_X64
				end
				mem64[state + sapphire.ST_ABI] = abid
			end

			a0 = abid
			invoke sapphire.abi_profile
			mem64[stack + frame.profile] = r0
			t0 = mem64[r0 + sapphire.AP_ROLES]
			t0 += r0
			mem64[stack + frame.roles] = t0
			a0 = mem64[stack + frame.in_p]
			invoke core_emit.assemble_file
			if r0 == 0 then
				r0 = 1
				goto .rsc_ret
			end

			// Find symbol in ST_SYMS
			t0 = 0
			mem64[stack + frame.found_sym] = t0
			mem64[stack + frame.mod_idx] = t0
			mem64[stack + frame.existing_ct] = t0
			a2 = mem64[state + sapphire.ST_SYM_LEN]
			t0 = 0
			.rsc_slp:
			if t0 >=u a2 then
				goto .rsc_sdone
			end
			mem64[stack + frame.peak_stk] = t0
			a0 = t0
			invoke core.sym_ptr
			mem64[stack + frame.actx] = r0
			t1 = mem64[r0 + sapphire.SM_KIND]
			if t1 == sapphire.SYM_LABEL then
				a0 = mem64[r0 + sapphire.SM_NAME]
				a1 = sym_nm
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.actx]
					mem64[stack + frame.found_sym] = a0
					t1 = mem64[a0 + sapphire.SM_MOD]
					mem64[stack + frame.mod_idx] = t1
					goto .rsc_sdone
				end
			end
			t0 = mem64[stack + frame.peak_stk]
			t0 += 1
			a2 = mem64[state + sapphire.ST_SYM_LEN]
			goto .rsc_slp
			.rsc_sdone:

			t0 = mem64[stack + frame.found_sym]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, sc_err_ct_nf
				invoke sys.write_cstr
				a0 = 2
				a1 = sym_nm
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, sc_s_nl
				invoke sys.write_cstr
				r0 = 1
				goto .rsc_ret
			end

			// Check if contract already exists; if not, append synthetic permissive ContractDecl
			a2 = mem64[state + sapphire.ST_CONTRACT_LEN]
			t0 = 0
			.rsc_clp:
			if t0 >=u a2 then
				goto .rsc_cdone
			end
			mem64[stack + frame.peak_stk] = t0
			t1 = sapphire.CT_SIZE
			a0 = t0
			a0 *= t1
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			a0 += t1
			mem64[stack + frame.actx] = a0
			t1 = mem64[a0 + sapphire.CT_MOD]
			a1 = mem64[stack + frame.mod_idx]
			if t1 == a1 then
				a0 = mem64[a0 + sapphire.CT_NAME]
				a1 = sym_nm
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.actx]
					mem64[stack + frame.existing_ct] = a0
					goto .rsc_cdone
				end
			end
			t0 = mem64[stack + frame.peak_stk]
			t0 += 1
			a2 = mem64[state + sapphire.ST_CONTRACT_LEN]
			goto .rsc_clp
			.rsc_cdone:

			t0 = mem64[stack + frame.existing_ct]
			if t0 == 0 then
				// Ensure ST_CONTRACTS has space for 1 synthetic entry
				t1 = mem64[state + sapphire.ST_CONTRACT_LEN]
				a2 = mem64[state + sapphire.ST_CONTRACT_CAP]
				if t1 >=u a2 then
					if a2 == 0 then
						a2 = 64
					else
						a2 <<= 1
					end
					mem64[state + sapphire.ST_CONTRACT_CAP] = a2
					a0 = a2
					t0 = sapphire.CT_SIZE
					a0 *= t0
					invoke sys.alloc
					a1 = r0
					a2 = mem64[state + sapphire.ST_CONTRACTS]
					t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
					t1 = sapphire.CT_SIZE
					t0 *= t1
					t1 = 0
					while t1 <u t0 do
						r0 = mem64[a2 + t1]
						mem64[a1 + t1] = r0
						t1 += 8
					end
					mem64[state + sapphire.ST_CONTRACTS] = a1
				end
				t1 = mem64[state + sapphire.ST_CONTRACT_LEN]
				a0 = t1
				t0 = sapphire.CT_SIZE
				a0 *= t0
				t0 = mem64[state + sapphire.ST_CONTRACTS]
				a0 += t0
				t1 += 1
				mem64[state + sapphire.ST_CONTRACT_LEN] = t1
				mem64[stack + frame.existing_ct] = a0

				t0 = mem64[stack + frame.mod_idx]
				mem64[a0 + sapphire.CT_MOD] = t0
				mem64[a0 + sapphire.CT_NAME] = sym_nm
				a1 = mem64[stack + frame.found_sym]
				t0 = mem64[a1 + sapphire.SM_FILE]
				mem64[a0 + sapphire.CT_FILE] = t0
				t0 = mem64[a1 + sapphire.SM_LINE]
				mem64[a0 + sapphire.CT_LINE] = t0
				a0 = mem64[state + sapphire.ST_CONTRACT_LEN]
				a0 -= 1
				invoke core_abi.ct_ht_insert
				a0 = mem64[stack + frame.existing_ct]
				// Seed inputs (honoring --in <0..6> if given) and outputs (honoring --out <0..2> if given)
				a1 = mem64[cfg + cli.CFG_OPT_IN]
				if a1 ~= 0 then
					a0 = a1
					invoke sys.parse_u64
					t0 = r0
				else
					t0 = 6
				end
				// The scaffold's portable interface has at most six GP arguments.
				a1 = mem64[stack + frame.profile]
				a1 = mem64[a1 + sapphire.AP_INT_ARGS]
				if t0 >u a1 then
					t0 = a1
				end
				a2 = 0
				t1 = 0
				while t1 <u t0 do
					a0 = mem64[stack + frame.roles]
					a1:32 = mem8[a0 + t1]
					addr.near @a0, advise.d_bit32_tbl
					a1:32 = mem32[a0 + a1 * 4]
					a2 |= a1
					t1 += 1
				end
				a0 = mem64[stack + frame.existing_ct]
				mem64[a0 + sapphire.CT_IN_MASK] = a2

				// Optional --out <0..2>
				a1 = mem64[cfg + cli.CFG_OPT_OUT]
				if a1 ~= 0 then
					a0 = a1
					invoke sys.parse_u64
					a2 = 0
					if r0 >=u 1 then
						a2 |= 1
					end
					if r0 >=u 2 then
						a0 = mem64[stack + frame.roles]
						a1:32 = mem8[a0 + sapphire.AR_RETURNS + 1]
						addr.near @a0, advise.d_bit32_tbl
						a1:32 = mem32[a0 + a1 * 4]
						a2 |= a1
					end
				else
					a2 = 0
				end
				a0 = mem64[stack + frame.existing_ct]
				mem64[a0 + sapphire.CT_OUT_MASK] = a2

				t1 = mem64[stack + frame.profile]
				t1 = mem64[t1 + sapphire.AP_VOLATILE_GP]
				mem64[a0 + sapphire.CT_CLOB_MASK] = t1
				t0 = 0
				mem64[a0 + sapphire.CT_IN_VEC] = t0
				mem64[a0 + sapphire.CT_OUT_VEC] = t0
				mem64[a0 + sapphire.CT_CLOB_VEC] = t0
				mem64[a0 + sapphire.CT_STACK_MAX] = t0
				mem64[a0 + sapphire.CT_STACK_NET] = t0
				t0 = sapphire.CT_FLG_CLOB_FLAGS
				mem64[a0 + sapphire.CT_FLAGS] = t0
			end

			// Scope check_contracts to ONLY sym_nm and capture inference stats via ST_QUERY_LINE = -1
			a0 = sym_nm
			invoke cli.add_only_syms
			a0 = advise_contracts.QSO_SIZE
			invoke sys.alloc
			qso = r0
			mem64[state + sapphire.ST_QUERY_OUT] = qso
			t0 = -1
			mem64[state + sapphire.ST_QUERY_LINE] = t0

			a0 = advise.AC_SIZE
			invoke sys.alloc
			mem64[stack + frame.actx] = r0
			a0 = 1024
			a0 <<= 6
			invoke sys.alloc
			a1 = mem64[stack + frame.actx]
			mem64[a1 + advise.AC_FINDINGS] = r0
			movi @t0, 1024
			mem64[a1 + advise.AC_FIND_CAP] = t0

			t0 = 0
			mem64[state + sapphire.ST_ADV_FLAGS] = t0
			a0 = a1
			invoke advise.build_cfg
			a0 = mem64[stack + frame.actx]
			invoke advise_contracts.check_contracts

			t0 = 0
			mem64[state + sapphire.ST_QUERY_LINE] = t0
			mem64[state + sapphire.ST_QUERY_OUT] = t0

			t0 = mem64[qso + advise_contracts.QSO_FOUND]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, sc_err_ct_unpl
				invoke sys.write_cstr
				r0 = 1
				goto .rsc_ret
			end

			// Lift actual clobbers (excluding outputs if existing contract had outputs)
			a1 = mem64[stack + frame.existing_ct]
			t0 = mem64[a1 + sapphire.CT_IN_MASK]
			mem64[stack + frame.in_mask] = t0
			t0 = mem64[a1 + sapphire.CT_OUT_MASK]
			mem64[stack + frame.out_mask] = t0

			a0 = mem64[qso + advise_contracts.QSO_ACT_REGS]
			t1 = mem64[stack + frame.out_mask]
			t1 = ~t1
			a0 &= t1
			mem64[stack + frame.clob_mask] = a0
			a1 = mem64[qso + advise_contracts.QSO_ACT_FLAGS]
			mem64[stack + frame.flags_bit] = a1
			invoke advise_contracts.lift_gp_mask_portable
			lifted = r0
			if lifted == 0 then
				a0 = 2
				addr.near @a1, sc_err_ct_unsafe
				invoke sys.write_cstr
				r0 = 1
				goto .rsc_ret
			end

			t0 = mem64[qso + advise_contracts.QSO_PEAK_STACK]
			mem64[stack + frame.peak_stk] = t0
			t0 = mem64[qso + advise_contracts.QSO_ACT_NET]
			mem64[stack + frame.snet] = t0

			// Format canonical portable `contract <sym> ... end` into ST_OUT_BUF
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, sc_s_ct
			invoke sys.out_cstr
			a0 = sym_nm
			invoke sys.out_cstr
			a0 = 10
			invoke sys.out_push_byte

			addr.near @a0, sc_s_in
			invoke sys.out_cstr
			a0 = mem64[stack + frame.in_mask]
			a1 = 0
			invoke advise_contracts.lift_gp_mask_portable
			if r0 == 0 then
				addr.near @a0, sc_s_none
			else
				a0 := r0
			end
			invoke sys.out_cstr
			a0 = 10
			invoke sys.out_push_byte

			addr.near @a0, sc_s_out
			invoke sys.out_cstr
			t0 = mem64[stack + frame.out_mask]
			if t0 == 0 then
				addr.near @a0, sc_s_none
				invoke sys.out_cstr
			else
				t1 = t0
				t1 &= 1
				if t1 ~= 0 then
					addr.near @a0, sc_s_abi_ret0
					invoke sys.out_cstr
				end
				a0 = mem64[stack + frame.roles]
				a1:32 = mem8[a0 + sapphire.AR_RETURNS + 1]
				addr.near @a0, advise.d_bit32_tbl
				a1:32 = mem32[a0 + a1 * 4]
				t0 = mem64[stack + frame.out_mask]
				t0 &= a1
				if t0 ~= 0 then
					t1 = mem64[stack + frame.out_mask]
					t1 &= 1
					if t1 ~= 0 then
						addr.near @a0, sc_s_comma
						invoke sys.out_cstr
					end
					addr.near @a0, sc_s_abi_ret1
					invoke sys.out_cstr
				end
			end
			a0 = 10
			invoke sys.out_push_byte

			addr.near @a0, sc_s_clob_hdr
			invoke sys.out_cstr
			a0 = lifted
			invoke sys.out_cstr
			a0 = 10
			invoke sys.out_push_byte

			t0 = mem64[stack + frame.profile]
			t0 = mem64[t0 + sapphire.AP_WORD]
			if t0 == 4 then
				t0 = mem64[stack + frame.existing_ct]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					addr.near @a0, sc_s_args
					invoke sys.out_cstr
					a0 = mem64[stack + frame.existing_ct]
					a0 = mem64[a0 + sapphire.CT_STACK_ARGS]
					invoke sys.out_dec
					a0 = 10
					invoke sys.out_push_byte
				else
					a0 = mem64[cfg + cli.CFG_OPT_IN]
					if a0 ~= 0 then
						addr.near @a0, sc_s_args
						invoke sys.out_cstr
						a0 = mem64[cfg + cli.CFG_OPT_IN]
						invoke sys.parse_u64
						a0 := r0
						a0 <<= 2
						invoke sys.out_dec
						a0 = 10
						invoke sys.out_push_byte
					end
				end
			end
			addr.near @a0, sc_s_smax
			invoke sys.out_cstr
			a0 = mem64[stack + frame.peak_stk]
			invoke sys.out_dec
			a0 = 10
			invoke sys.out_push_byte

			addr.near @a0, sc_s_snet_hdr
			invoke sys.out_cstr
			t0 = mem64[stack + frame.snet]
			if t0 <s 0 then
				a0 = '-'
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.snet]
				a0 = 0
				a0 -= t0
			else
				a0 = t0
			end
			invoke sys.out_dec
			addr.near @a0, sc_s_nl_end
			invoke sys.out_cstr

			addr.near @a0, sc_sub_contract
			a1 = sym_nm
			a2 = mem64[stack + frame.is_j]
			invoke _emit_json_wrap
			r0 = 0
			.rsc_ret:
		end
		ret
	end

// ============================================================================
// Create a project only in a fresh directory.
// ============================================================================

align 4
_run_scaffold_project:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let cfg @ abi.s0, name @ abi.s1, manifest @ abi.s2, entry @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 ~= 2 then
				a0 = 2
				addr.near @a1, .project_usage
				invoke sys.write_cstr
				r0 = 2
				goto .project_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			name = mem64[t0 + 8]
			path = name
			a0 = name
			invoke sys.is_valid_ident
			if r0 == 0 then
				addr.near @a1, .project_invalid
				goto .project_error
			end
			a0 = name
			invoke sys.mkdir_one
			movi @t0, -17 // EEXIST on Linux and Darwin
			if r0 == t0 then
				addr.near @a1, .project_exists
				goto .project_error
			end
			if r0 ~= 0 then
				goto .project_io
			end
			a0 = name
			addr.near @a1, .project_src
			invoke sys.path_join
			path = r0
			a0 = path
			invoke sys.mkdir_one
			if r0 ~= 0 then
				goto .project_io
			end
			a0 = path
			addr.near @a1, .project_main
			invoke sys.path_join
			entry = r0
			a0 = name
			addr.near @a1, .project_toml
			invoke sys.path_join
			manifest = r0

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, .project_header
			invoke sys.out_cstr
			a0 = name
			invoke sys.out_json_cstr
			addr.near @a0, sc_s_nl
			invoke sys.out_cstr
			path = manifest
			a0 = path
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_file
			if r0 ~= 0 then
				goto .project_io
			end
			path = entry
			addr.near @a0, .project_source
			invoke sys.strlen
			a2 = r0
			a0 = path
			addr.near @a1, .project_source
			invoke sys.write_file
			if r0 ~= 0 then
				goto .project_io
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_JSON
			if t0 ~= 0 then
				addr.near @a0, .project_json
				invoke sys.out_cstr
				a0 = name
				invoke sys.out_json_cstr
				addr.near @a0, .project_manifest
				invoke sys.out_cstr
				a0 = manifest
				invoke sys.out_json_cstr
				addr.near @a0, .project_entry
				invoke sys.out_cstr
				a0 = entry
				invoke sys.out_json_cstr
				addr.near @a0, sc_j_close
				invoke sys.out_cstr
			else
				addr.near @a0, .project_created
				invoke sys.out_cstr
				a0 = manifest
				invoke sys.out_cstr
				addr.near @a0, sc_s_nl
				invoke sys.out_cstr
				addr.near @a0, .project_created
				invoke sys.out_cstr
				a0 = entry
				invoke sys.out_cstr
				addr.near @a0, sc_s_nl
				invoke sys.out_cstr
			end
			a0 = 1
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_fd
			r0 = 0
			goto .project_ret
			.project_io:
			addr.near @a1, .project_failed
			.project_error:
			a0 = 2
			invoke sys.write_cstr
			a0 = 2
			a1 = path
			invoke sys.write_cstr
			a0 = 2
			addr.near @a1, sc_s_nl
			invoke sys.write_cstr
			r0 = 1
			.project_ret:
		end
		ret
	end
.project_usage: byte "usage: sapphire new project <name> [--json]\n", 0
.project_invalid: byte "error: invalid project name: ", 0
.project_exists: byte "error: directory already exists: ", 0
.project_failed: byte "error: cannot create: ", 0
.project_src: byte "src", 0
.project_main: byte "main.hydro", 0
.project_toml: byte "sapphire.toml", 0
.project_header: byte "[project]\nname = ", 0
.project_source: byte "region text\n\nexport function main(): i64\n\treturn 0\nend\n\nend\n", 0
.project_json: byte "{\"kind\":\"project\",\"name\":", 0
.project_manifest: byte ",\"manifest\":", 0
.project_entry: byte ",\"entry\":", 0
.project_created: byte "Created ", 0

// ============================================================================
// Top-Level Dispatcher: `run_scaffold_cmd(CliCfg*) -> exit_code`
// ============================================================================

align 4
run_scaffold_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let cfg @ abi.s0, sub @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, sc_err_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rscf_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			sub = mem64[t0]

			a0 = sub
			addr.near @a1, sc_sub_project
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_scaffold_project
				goto .rscf_ret
			end
			a0 = sub
			addr.near @a1, sc_sub_routine
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_scaffold_routine
				goto .rscf_ret
			end
			a0 = sub
			addr.near @a1, sc_sub_struct
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_scaffold_struct
				goto .rscf_ret
			end
			a0 = sub
			addr.near @a1, sc_sub_module
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_scaffold_module
				goto .rscf_ret
			end
			a0 = sub
			addr.near @a1, sc_sub_contract
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_scaffold_contract
				goto .rscf_ret
			end

			a0 = 2
			addr.near @a1, sc_err_usage
			invoke sys.write_cstr
			r0 = 2
			.rscf_ret:
		end
		ret
	end

// ============================================================================
// String Literals
// ============================================================================

sc_sub_project: byte "project", 0
sc_sub_routine:  byte "routine", 0
sc_sub_struct:   byte "struct", 0
sc_sub_module:   byte "module", 0
sc_sub_contract: byte "contract", 0

sc_j_kind:  byte "{\"kind\":", 0
sc_j_name:  byte ",\"name\":", 0
sc_j_code:  byte ",\"code\":", 0
sc_j_close: byte "}\n", 0

sc_s_nl:         byte "\n", 0
sc_s_comma:      byte ", ", 0
sc_s_none:       byte "none", 0
sc_s_packed:     byte "packed", 0
sc_s_hydro_pfx:  byte "// hydro: ", 0
sc_s_ct:         byte "contract ", 0
sc_s_in:         byte "\tinputs    ", 0
sc_s_out:        byte "\toutputs   ", 0
sc_s_clob_none:  byte "\tclobbers  none\n", 0
sc_s_clob_flags: byte "\tclobbers  flags\n", 0
sc_s_clob_hdr:   byte "\tclobbers  ", 0
sc_s_args: byte "\tstack_args ", 0
sc_s_smax:       byte "\tstack_max ", 0
sc_s_snet_end:   byte "\n\tstack_net 0\nend\n", 0
sc_s_snet_hdr:   byte "\tstack_net ", 0
sc_s_nl_end:     byte "\nend\n", 0
sc_s_abi_arg:    byte "abi.arg", 0
sc_s_abi_ret0:   byte "abi.ret0", 0
sc_s_abi_ret1:   byte "abi.ret1", 0
sc_s_do_open:    byte ":\n\tdo\n", 0
sc_s_let2:       byte "\t\tlet ", 0
sc_s_at_arg:     byte " @ abi.arg", 0
sc_s_let_r0:     byte "r0 @ abi.ret0", 0
sc_s_let_r1:     byte ", r1 @ abi.ret1", 0
sc_s_sv_nm:      byte "sv", 0
sc_s_at_s:       byte " @ abi.s", 0
sc_s_fr_open:    byte "\t\tframe save abi.lr", 0
sc_s_comma_s:    byte ", abi.s", 0
sc_s_fr_loc1:    byte ", locals(", 0
sc_s_fr_al16:    byte ", align 16\n", 0
sc_s_ret0_zero3: byte "\t\t\tr0 = 0\n", 0
sc_s_ret1_zero3: byte "\t\t\tr1 = 0\n", 0
sc_s_fr_end:     byte "\t\tend\n", 0
sc_s_ret0_zero2: byte "\t\tr0 = 0\n", 0
sc_s_ret1_zero2: byte "\t\tr1 = 0\n", 0
sc_s_do_end:     byte "\t\tret\n\tend\n", 0

sc_s_struct:     byte "struct ", 0
sc_s_lay_c:      byte ", layout=c\n", 0
sc_s_lay_p:      byte ", layout=packed\n", 0
sc_s_colsp:      byte ": ", 0
sc_s_end_nl:     byte "end\n", 0
sc_s_asrt:       byte "assert ", 0
sc_s_size_eq:    byte ".SIZE == ", 0
sc_s_eqeq:       byte " == ", 0

sc_s_l1:         byte "L1", 0
sc_s_def_regs:   byte "text", 0
sc_s_mod_hdr1:   byte "// ", 0
sc_s_mod_hdr2:   byte " — Layer ", 0
sc_s_mod_hdr3:   byte " portable Sapphire module (0 bytes emitted on import)\n// Regions: ", 0
sc_s_mod_ver:    byte "\n\nmodule_version 1, 0, 0\n", 0
sc_s_reg_open:   byte "\nregion ", 0
sc_s_reg_close:  byte ", align=16\nend\n", 0

sc_err_usage:    byte "usage: sapphire new <project|contract|routine|struct|module> [args...] [--json]\n", 0
sc_err_bad_id:   byte "sapphire scaffold: reserved or invalid identifier: ", 0
sc_err_rt_usage: byte "usage: sapphire scaffold routine <name> [--in <0..6>] [--out <0..2>] [--save <0..5>] [--locals \"...\"] [--hydro \"...\"] [--json]\n", 0
sc_err_rt_in:    byte "sapphire scaffold routine: --in must be 0..6\n", 0
sc_err_i386: byte "sapphire scaffold: portable routines require register arguments; write explicit i386 stack accesses and a stack_args contract instead\n", 0
sc_err_win64_in: byte "sapphire scaffold routine: --in > 4 is unavailable on win64_x64 (pass a descriptor struct pointer)\n", 0
sc_err_rt_out:   byte "sapphire scaffold routine: --out must be 0..2\n", 0
sc_err_rt_save:  byte "sapphire scaffold routine: --save must be 0..5 (abi.s5 is pin-reserved)\n", 0
sc_err_st_usage: byte "usage: sapphire scaffold struct <Name> --fields \"a:u64,b:u32,...\" [--layout c|packed] [--json]\n", 0
sc_err_st_fld:   byte "sapphire scaffold struct: invalid --fields entry (expected name:type or name:type[N])\n", 0
sc_err_st_ty:    byte "sapphire scaffold struct: unknown primitive type (expected u8..u64, i8..i64, f32, f64, usize, isize, ptr)\n", 0
sc_err_mod_usage: byte "usage: sapphire scaffold module <name> [--layer L0|L1|L2] [--regions rodata,text] [--json]\n", 0
sc_err_ct_usage: byte "usage: sapphire scaffold contract <file.asm> <sym> [--target <abi>] [--check-unemitted] [--std-pin] [--json]\n", 0
sc_err_ct_nf:    byte "sapphire scaffold contract: label not found: ", 0
sc_err_ct_unpl:  byte "sapphire scaffold contract: symbol is not placed in an emitted region (try --check-unemitted)\n", 0
sc_err_ct_unsafe: byte "sapphire scaffold contract: routine clobbers callee-saved or platform-reserved register; cannot synthesize safe portable contract\n", 0
align 4
