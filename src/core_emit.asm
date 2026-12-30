// Sapphire Assembler Core — Layout, Branch Relaxation, Emission, --map, --list & --expand

include once "src/state.asm" as st

// ============================================================================
// Parameter Records (>6-arg routines)
// ============================================================================

// record_match_case(args: RmcArgs*) — matches MatchCase prefix layout
RMC_MID     = sapphire.MC_MID
RMC_MOD     = sapphire.MC_MOD
RMC_SCOPE   = sapphire.MC_SCOPE
RMC_IS_ZERO = sapphire.MC_IS_ZERO
RMC_EXPR    = sapphire.MC_EXPR
RMC_LINE    = sapphire.MC_LINE
RMC_FILE    = sapphire.MC_FILE
RMC_SIZE    = 56

// Shared ST_TMP_BUF offset where x86_enc.encode_stmt stages fixed-insn bytes (matches x86_enc.XR_CACHE_OFF)
X86_CACHE_TMP_OFF = 3104
assert sapphire.SM_SIZE == 128
assert st.LayoutSpan.SIZE == 8
assert st.RelaxBranch.SIZE == 8

// ============================================================================
// Contracts (16/16 in src/core_emit.asm)
// ============================================================================

contract apply_exports
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract expand_address_region_emits
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract validate_match_cases
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract next_match_id
	inputs    state
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract record_match_case
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract out_cpu_features
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract write_map_file
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract out_dep_escaped
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract write_depfile
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract out_origin
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract out_src_line
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract out_pad_to
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract out_nop_pad
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract assemble_file
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract layout_and_emit_obj
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract emit_stmt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract write_expand_to
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract write_expand_stdout
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract write_list_file
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// ---- Multi-pass Layout, Branch Relaxation, and Final Emission ----
// assemble_file(arg0=root_path) -> ret0=ok(1/0)
assemble_file:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let a4 @ abi.arg4
		let a5 @ abi.arg5
		let r0 @ abi.ret0
		let r1 @ abi.ret1
		let t0 @ abi.t0
		let t1 @ abi.t1
		let p0 @ abi.s0
		let p1 @ abi.s1
		let p2 @ abi.s2
		let p3 @ abi.s3
		let p4 @ abi.s4

		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct r0, a3
		assert_distinct a1, a2
		assert_distinct a1, a3
		assert_distinct a2, a3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pass: u64, any_chg: u64, any_wid: u64, had_lbl_sz_dep: u64, seen_nb: u64, off_bef: u64, d_width: u64, d_items: u64, d_cnt: u64, d_lo: u64, d_hi: u64, x86_cache: u64, rel_list: u64, rel_len: u64, spans: ptr, cursor: ptr, body: ptr, body_end: ptr, spans_plan: ptr, plan_len: u64, plan_pos: u64, plan_gap: u64, plan_on: u64), align 16
			p0 = a0                     // root_path

			// Allocate core tables
			a0 = core.MOD_INITIAL * sapphire.MOD_SIZE
			invoke sys.alloc
			mem64[state + sapphire.ST_MODS] = r0
			t0 = core.MOD_INITIAL
			mem64[state + sapphire.ST_MOD_CAP] = t0
			a0 = 0
			a1 = 0
			a2 = sapphire.SM_SIZE
			movi @a3, core.SYM_MAX
			invoke storage.grow_array
			mem64[state + sapphire.ST_SYMS] = r0
			mem64[state + sapphire.ST_SYM_CAP] = r1
			a0 = 0
			a1 = 0
			a2 = sapphire.SN_SIZE
			movi @a3, core.STMT_MAX
			invoke storage.grow_array
			mem64[state + sapphire.ST_STMTS] = r0
			mem64[state + sapphire.ST_STMT_CAP] = r1
			movi @a0, core.REG_MAX * sapphire.RG_SIZE
			invoke sys.alloc
			mem64[state + sapphire.ST_REGIONS] = r0
			t0 = core.REG_MAX
			mem64[state + sapphire.ST_REG_CAP] = t0
			a0 = shdr.SHADER_INIT * shdr.SD_SIZE
			invoke sys.alloc
			mem64[state + sapphire.ST_SHADERS] = r0
			t0 = 0
			mem64[state + sapphire.ST_SHADER_LEN] = t0
			t0 = shdr.SHADER_INIT
			mem64[state + sapphire.ST_SHADER_CAP] = t0
			movi @a0, 4096 * sapphire.ED_SIZE
			invoke sys.alloc
			mem64[state + sapphire.ST_EXPORTS] = r0
			t0 = 4096
			mem64[state + sapphire.ST_EXPORT_CAP] = t0
			// L1/L2-resident dynamic symbol & local hash tables (start 4096 slots = 16 KiB each, double at 50% load)
			movi @a0, 4096 * 4
			invoke sys.alloc
			mem64[state + sapphire.ST_SYM_HT] = r0
			movi @a0, 4096 * 4
			invoke sys.alloc
			mem64[state + sapphire.ST_LOC_HT] = r0
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				movi @t0, 4095
				mem64[state + sapphire.ST_SYM_HT_MASK] = t0
				mem64[state + sapphire.ST_LOC_HT_MASK] = t0
				t0 = 0
				mem64[state + sapphire.ST_SYM_HT_CNT] = t0
				mem64[state + sapphire.ST_LOC_HT_CNT] = t0
				// A serve or fix trial may inherit pointers into a discarded arena.
				mem64[state + sapphire.ST_NEG_PROBES] = t0
				mem64[state + sapphire.ST_NEG_PROBE_LEN] = t0
				mem64[state + sapphire.ST_NEG_PROBE_CAP] = t0
				mem64[state + sapphire.ST_FRAG_CAPS] = t0
				mem64[state + sapphire.ST_FRAG_CAP_LEN] = t0
				mem64[state + sapphire.ST_FRAG_CAP_CAP] = t0
				mem64[state + sapphire.ST_CACHE_FN_LOG] = t0
				mem64[state + sapphire.ST_CACHE_FN_LOG_LEN] = t0
				mem64[state + sapphire.ST_CACHE_FN_LOG_CAP] = t0
				mem64[state + sapphire.ST_CACHE_FRAG_HITS] = t0
				mem64[state + sapphire.ST_CACHE_FRAG_MISSES] = t0
				mem64[state + sapphire.ST_CACHE_REUSED_FNS] = t0
				mem64[state + sapphire.ST_CACHE_REBUILT_FNS] = t0
				mem64[state + sapphire.ST_CACHE_LOWERED_FNS] = t0
				mem64[state + sapphire.ST_CACHE_ENCODED_FNS] = t0
				mem64[state + sapphire.ST_CACHE_RELINKED_FNS] = t0
				mem64[state + sapphire.ST_CACHE_PROOF_HITS] = t0
				mem64[state + sapphire.ST_CACHE_REPROVED] = t0
				mem64[state + sapphire.ST_PAR_FN_WORKERS] = t0
				mem64[state + sapphire.ST_PARALLEL_LOWERED_FNS] = t0
			end
			t0 = -1
			mem64[state + sapphire.ST_ACT_REG] = t0
			mem64[state + sapphire.ST_EMIT_REG] = t0
			mem64[state + sapphire.ST_EV_RSYM] = t0
			mem64[state + sapphire.ST_EV_RREG] = t0

			invoke linkplan.begin_image
			// Imports inherit this mode from the root, including export wrappers.
			invoke core_abi.inject_cli_pins
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			a3 = mem64[r0 + sapphire.AP_WORD]
			if a3 ~= 8 then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 == sapphire.FMT_EXE then
					a0 = p0
					a1 = 1
					addr.near @a2, .m_exe_width
					invoke sys.diag_err
					goto .fail
				end
			end
			a3 <<= 3
			a0 = p0
			a1 = p0
			a2 = 0
			a4 = 1
			invoke core.parse_include
			if r0 == 0 then
				goto .fail
			end
			// If --fuzz-cov is enabled, auto-emit missing __fuzz_cov_prev / __fuzz_cov_map symbols
			t0 = mem64[state + sapphire.ST_FUZZ_COV]
			if t0 ~= 0 then
				a0 = 0
				addr.near @a1, s_fcov_prev
				invoke core.find_ordinary_sym
				if r0 <s 0 then
					t0 = mem64[state + sapphire.ST_OUT_FMT]
					addr.near @a0, s_fcov_file
					if t0 == sapphire.FMT_RAW then
						addr.near @a1, s_fcov_prev_raw
						a2 = 33
					else
						addr.near @a1, s_fcov_prev_reg
						a2 = 77
					end
					invoke lexer.lex_source
					a3 := r1
					a2 := r0
					a0 = 0
					a1 = 64
					a4 = 0
					a5 = 0
					invoke core.parse_file_tokens
				end
				a0 = 0
				addr.near @a1, s_fcov_map
				invoke core.find_ordinary_sym
				if r0 <s 0 then
					t0 = mem64[state + sapphire.ST_OUT_FMT]
					addr.near @a0, s_fcov_file
					if t0 == sapphire.FMT_RAW then
						addr.near @a1, s_fcov_map_raw
						a2 = 38
					else
						addr.near @a1, s_fcov_map_reg
						a2 = 81
					end
					invoke lexer.lex_source
					a3 := r1
					a2 := r0
					a0 = 0
					a1 = 64
					a4 = 0
					a5 = 0
					invoke core.parse_file_tokens
				end
			end
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				goto .fail
			end
			invoke linkplan.finish_image
			invoke ext.validate_port_checks
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				goto .fail
			end

			invoke storage.release_scratch

			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 == sapphire.FMT_OBJECT then
				invoke layout_and_emit_obj
				goto .ret
			end

			if t0 == sapphire.FMT_EXE then
				invoke exe_emit.prepare_stmts
				if r0 == 0 then
					goto .fail
				end
			else
				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				movi @t1, sapphire.ADVF_CHECK_UNEMITTED
				t0 &= t1
				if t0 ~= 0 then
					t0 = -1
					mem64[state + sapphire.ST_ACT_REG] = t0
					p0 = 0
					while p0 <s 2 do
						p1 = 0
						p2 = mem64[state + sapphire.ST_REG_LEN]
						while p1 <s p2 do
							a0 = p1
							invoke core.reg_ptr
							p3 = r0
							t0 = mem64[p3 + sapphire.RG_EMITTED]
							if t0 ~= 0 then
								goto .cu_next
							end
							t0 = mem64[p3 + sapphire.RG_PARAM_LEN]
							if t0 ~= 0 then
								goto .cu_next
							end
							t0 = mem64[p3 + sapphire.RG_STMT_LEN]
							if t0 == 0 then
								goto .cu_next
							end
							t0 = mem64[p3 + sapphire.RG_ATTRS]
							t0 &= sapphire.REG_ATTR_ADDRESS
							if t0 ~= 0 then
								goto .cu_next
							end
							if p0 == 0 then
								t0 = mem64[p3 + sapphire.RG_ATTRS]
								t0 &= sapphire.REG_ATTR_NOBITS
								if t0 ~= 0 then
									goto .cu_next
								end
								a1 = mem64[p3 + sapphire.RG_STMTS]
								a2 = mem64[p3 + sapphire.RG_STMT_LEN]
								a3 = 0
								while a3 <s a2 do
									t0:32 = mem32[a1 + sapphire.SN_KIND]
									if t0 == sapphire.STMT_RESERVE then
										goto .cu_next
									end
									a1 += sapphire.SN_SIZE
									a3 += 1
								end
							end
							a0 = p1
							invoke core_decl.emit_region_into_current
							.cu_next:
							p1 += 1
						end
						p0 += 1
					end
				end
				t0 = mem64[state + sapphire.ST_GC_ENABLED]
				if t0 ~= 0 then
					invoke core_gc.run_gc
				end
			end
			invoke core_opt.run_opt

			// ---- Layout & Relaxation Passes ----
			t0 = 0
			mem64[stack + frame.x86_cache] = t0
			mem64[stack + frame.rel_list] = t0
			mem64[stack + frame.rel_len] = t0
			mem64[stack + frame.spans_plan] = t0
			mem64[stack + frame.plan_len] = t0
			mem64[stack + frame.plan_gap] = t0
			mem64[stack + frame.plan_on] = t0
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 ~= sapphire.ARCH_AARCH64 then
				p2 = mem64[state + sapphire.ST_STMT_LEN]
				if p2 >s 0 then
					a0 = p2
					a0 <<= 4                // 16 B/stmt: [0..14]=bytes, [15]=len(1..15, 0=uncached)
					invoke sys.alloc
					mem64[stack + frame.x86_cache] = r0
					a0 = p2
					a0 <<= 3                // RelaxBranch.SIZE per statement at most
					invoke sys.alloc
					mem64[stack + frame.rel_list] = r0
					a0 = p2
					a0 <<= 3                // LayoutSpan.SIZE
					invoke sys.alloc
					mem64[stack + frame.spans_plan] = r0
				end
			end
			t0 = 0
			mem64[stack + frame.pass] = t0
			.pass_loop:
			t0 = mem64[stack + frame.pass]
			if t0 >=s 64 then
				goto .err_conv
			end
			invoke core.reset_const_caches
			t0 = mem64[stack + frame.pass]
			t1 = 0
			if t0 == 0 then
				t1 = 1
			end
			mem64[state + sapphire.ST_ALLOW_UNRES] = t1

			p0 = 0                      // cur_off
			t0 = 0
			mem64[stack + frame.any_chg] = t0
			mem64[stack + frame.had_lbl_sz_dep] = t0
			mem64[stack + frame.plan_pos] = t0
			p1 = 0                      // i = 0
			p2 = mem64[state + sapphire.ST_STMT_LEN]
			p3 = mem64[state + sapphire.ST_STMTS]
			.lay_stmt:
			t0 = mem64[stack + frame.plan_on]
			if t0 ~= 0 then
				goto .lay_plan_next
			end
			if p1 >=s p2 then
				goto .lay_after
			end
			.lay_body:
			t0 = mem64[p3 + sapphire.SN_SRC_REG]
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			t0:32 = mem32[p3 + sapphire.SN_KIND]
			if t0 == 0 then
				a0 = p1
				a0 += 1
				if a0 <s p2 then
					a1 = p3
					a1 += sapphire.SN_SIZE
					t0:32 = mem32[a1 + sapphire.SN_KIND]
					if t0 == sapphire.STMT_RESERVE then
						t0 = mem64[a1 + sapphire.SN_ARG2]
						t1 = mem64[state + sapphire.ST_ORG]
						t1 += p0
						a1 = t0
						a1 -= 1
						a1 &= t1
						if a1 ~= 0 then
							t0 -= a1
							p0 += t0
						end
					end
				end
			end

			t0 = mem64[p3 + sapphire.SN_OFFSET]
			if t0 ~= p0 then
				mem64[p3 + sapphire.SN_OFFSET] = p0
				t0 = 1
				mem64[stack + frame.any_chg] = t0
			end

			t0:32 = mem32[p3 + sapphire.SN_KIND]
			p4 = 0                      // sz
			if t0 ~= sapphire.STMT_INSN then
				if t0 == sapphire.STMT_FRAG then
					t0 = mem64[p3 + sapphire.SN_ARG1]
					p4 = mem64[t0 + st.LoadedFrag.code_len]
					goto .l_sz_done
				end
				if t0 == sapphire.STMT_LABEL then
					goto .l_label
				end
				if t0 == sapphire.STMT_ANCHOR then
					goto .l_sz_done
				end
				if t0 == sapphire.STMT_DATA then
					goto .l_data
				end
				if t0 == sapphire.STMT_FILL then
					goto .l_fill
				end
				if t0 == sapphire.STMT_ALIGN then
					goto .l_align
				end
				if t0 == sapphire.STMT_PADTO then
					goto .l_padto
				end
				if t0 == sapphire.STMT_RESERVE then
					goto .l_reserve
				end
			end
			// STMT_INSN
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				p4 = 4
				goto .l_sz_done
			end
			t0 = mem64[stack + frame.pass]
			if t0 ~= 0 then
				a0 = p1
				a0 <<= 4
				t1 = mem64[stack + frame.x86_cache]
				a0 += t1
				t0:32 = mem8[a0 + 15]
				if t0:32 ~= 0 then
					t0 &= 0x7f
					p4 = t0
					goto .l_sz_done
				end
			end
			t0 = smem32[p3 + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			a0 = p3
			a1 = 0                      // emit_mode = 0 (size only)
			invoke x86_enc.encode_stmt
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			if a1 == 0 then
				goto .fail
			end
			p4 = r0
			t0 = mem64[stack + frame.pass]
			if t0 == 0 then
				t1 = a2
				t1 &= 2                 // bit1 = potentially relaxable short branch
				if t1 ~= 0 then
					// Already-wide branches never shrink; the widening pass skipped them.
					t1 = mem64[p3 + sapphire.SN_ARG2]
					if t1 == 0 then
						a0 = mem64[stack + frame.rel_len]
						a0 <<= 3                // RelaxBranch.SIZE
						t1 = mem64[stack + frame.rel_list]
						a0 += t1
						mem32[a0 + st.RelaxBranch.stmt] = p1:32
						a1 = 0
						// A raw two-byte branch to a private label needs only a
						// displacement check. Cache the ID, never the moving address.
						t0 = mem64[state + sapphire.ST_OUT_FMT]
						if t0 == sapphire.FMT_RAW then
							if p4 == 2 then
								t0 = mem64[p3 + sapphire.SN_ARG1]
								t0 = mem64[t0 + x86_enc.XI_OPS + x86_enc.XO_BASE_CLS]
								t1:32 = mem32[t0 + sapphire.EX_KIND]
								if t1 == sapphire.EXPR_PRIV_SYM then
									a1 = mem64[t0 + sapphire.EX_LO]
									a1 += 1
								end
							end
						end
						mem32[a0 + st.RelaxBranch.label] = a1:32
						t1 = mem64[stack + frame.rel_len]
						t1 += 1
						mem64[stack + frame.rel_len] = t1
					end
				end
			end
			t1 = a2
			t1 &= 4                     // bit2 = fixed cacheable instruction (1..15 bytes)
			if t1 ~= 0 then
				a0 = p1
				a0 <<= 4
				t1 = mem64[stack + frame.x86_cache]
				a0 += t1
				a1 = mem64[state + sapphire.ST_TMP_BUF]
				t0 = mem64[a1 + X86_CACHE_TMP_OFF]
				mem64[a0] = t0
				t0 = mem64[a1 + X86_CACHE_TMP_OFF + 8]
				mem64[a0 + 8] = t0
				mem8[a0 + 15] = p4:32
			else
				t1 = a2
				// A short branch keeps its size until the widening pass invalidates it.
				t0 = 8 | 2
				t1 &= t0
				if t1 ~= 0 then
					a0 = p1
					a0 <<= 4
					t1 = mem64[stack + frame.x86_cache]
					a0 += t1
					t0 = p4
					t0 |= 0x80
					mem8[a0 + 15] = t0:32
				else
					t0 = 1
					mem64[stack + frame.had_lbl_sz_dep] = t0
				end
			end
			goto .l_sz_done

			.l_label:
			// Inline the symbol pointer: retries visit every label, even when unchanged.
			a0 = mem64[p3 + sapphire.SN_ARG1]
			a0 <<= 7
			t0 = mem64[state + sapphire.ST_SYMS]
			a0 += t0
			t0 = mem64[state + sapphire.ST_ORG]
			t0 += p0
			t1 = mem64[a0 + sapphire.SM_ADDR_DEF]
			if t1 ~= 0 then
				a1 = mem64[a0 + sapphire.SM_ADDR]
				if a1 == t0 then
					goto .l_sz_done
				end
			end
			mem64[a0 + sapphire.SM_ADDR] = t0
			t1 = 1
			mem64[a0 + sapphire.SM_ADDR_DEF] = t1
			mem64[stack + frame.any_chg] = t1
			goto .l_sz_done

			.l_data:
			// Directive widths and item kinds/lengths are immutable after optimization.
			t0 = mem64[stack + frame.pass]
			if t0 ~= 0 then
				p4 = mem64[p3 + sapphire.SN_SIZE_B]
				goto .l_sz_done
			end
			a1 = mem64[p3 + sapphire.SN_ARG1] // width
			a2 = mem64[p3 + sapphire.SN_ARG2] // items
			a3 = mem64[p3 + sapphire.SN_ARG3] // count
			a4 = 0
			.ld_loop:
			if a4 >=s a3 then
				goto .l_sz_done
			end
			t0 = sapphire.DI_SIZE
			t1 = a4
			t1 *= t0
			t1 += a2
			t0 = mem64[t1 + sapphire.DI_KIND]
			if t0 == 0 then
				p4 += a1
			else
				t0 = mem64[t1 + sapphire.DI_LEN]
				p4 += t0
			end
			a4 += 1
			goto .ld_loop

			.l_fill:
			p4 = mem64[p3 + sapphire.SN_ARG1]
			goto .l_sz_done

			.l_align:
			t0 = mem64[p3 + sapphire.SN_ARG1]
			t1 = mem64[state + sapphire.ST_ORG]
			t1 += p0
			a1 = t0
			a1 -= 1
			a1 &= t1
			if a1 ~= 0 then
				p4 = t0
				p4 -= a1
			end
			goto .l_sz_done

			.l_padto:
			t0 = mem64[p3 + sapphire.SN_ARG1]
			if p0 <=u t0 then
				p4 = t0
				p4 -= p0
			end
			goto .l_sz_done

			.l_reserve:
			t0 = mem64[p3 + sapphire.SN_ARG2]
			t1 = mem64[state + sapphire.ST_ORG]
			t1 += p0
			a1 = t0
			a1 -= 1
			a1 &= t1
			if a1 ~= 0 then
				t0 -= a1
				a1 = t0
			end
			p4 = mem64[p3 + sapphire.SN_ARG1]
			p4 += a1

			.l_sz_done:
			t0 = mem64[p3 + sapphire.SN_SIZE_B]
			if t0 ~= p4 then
				mem64[p3 + sapphire.SN_SIZE_B] = p4
				t0 = 1
				mem64[stack + frame.any_chg] = t0
			end
			t0 = mem64[stack + frame.pass]
			if t0 == 0 then
				t0 = mem64[stack + frame.spans_plan]
				if t0 ~= 0 then
					goto .plan_add
				end
			end
			.l_next:
			p0 += p4
			p1 += 1
			p3 += sapphire.SN_SIZE
			goto .lay_stmt

			// Pass 0 records each statement that retries must revisit. Other
			// sizes are fixed after pass 0, so their bytes become plan gaps.
			.plan_add:
			t0:32 = mem32[p3 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_LABEL then
				a0 = p1
				a0 += 1
				if a0 >=s p2 then
					goto .plan_fixed
				end
				t0:32 = mem32[p3 + sapphire.SN_SIZE + sapphire.SN_KIND]
				if t0 == sapphire.STMT_RESERVE then
					goto .plan_var
				end
				goto .plan_fixed
			end
			if t0 == sapphire.STMT_DATA then
				goto .plan_fixed
			end
			if t0 == sapphire.STMT_FILL then
				goto .plan_fixed
			end
			if t0 == sapphire.STMT_FRAG then
				goto .plan_fixed
			end
			if t0 == sapphire.STMT_ANCHOR then
				goto .plan_fixed
			end
			if t0 == sapphire.STMT_ALIGN then
				goto .plan_var
			end
			if t0 == sapphire.STMT_PADTO then
				goto .plan_var
			end
			if t0 == sapphire.STMT_RESERVE then
				goto .plan_var
			end
			// Encoded statements stay fixed only with an unflagged cached length.
			a0 = p1
			a0 <<= 4
			t1 = mem64[stack + frame.x86_cache]
			a0 += t1
			t0:32 = mem8[a0 + 15]
			if t0:32 == 0 then
				goto .plan_var
			end
			t0 &= 0x80
			if t0 ~= 0 then
				goto .plan_var
			end
			.plan_fixed:
			t0 = mem64[stack + frame.plan_gap]
			t0 += p4
			movi @t1, 0xffffffff
			if t0 >u t1 then
				goto .plan_var
			end
			mem64[stack + frame.plan_gap] = t0
			goto .l_next
			.plan_var:
			t0 = mem64[stack + frame.plan_len]
			a0 = t0
			a0 <<= 3                // LayoutSpan.SIZE
			t1 = mem64[stack + frame.spans_plan]
			a0 += t1
			mem32[a0 + st.LayoutSpan.stmt] = p1:32
			t1 = mem64[stack + frame.plan_gap]
			mem32[a0 + st.LayoutSpan.gap] = t1:32
			t0 += 1
			mem64[stack + frame.plan_len] = t0
			t0 = 0
			mem64[stack + frame.plan_gap] = t0
			goto .l_next

			// Retries walk fixed statements only when their first offset moved;
			// equal starts imply equal offsets and labels across the whole gap.
			.lay_plan_next:
			a0 = mem64[stack + frame.plan_pos]
			a1 = p2
			a2 = mem64[stack + frame.plan_gap]
			t1 = mem64[stack + frame.plan_len]
			if a0 <u t1 then
				t1 = a0
				t1 <<= 3                // LayoutSpan.SIZE
				t0 = mem64[stack + frame.spans_plan]
				t1 += t0
				a1:32 = mem32[t1 + st.LayoutSpan.stmt]
				a2:32 = mem32[t1 + st.LayoutSpan.gap]
				a0 += 1
				mem64[stack + frame.plan_pos] = a0
			end
			if p1 <s a1 then
				t0 = mem64[p3 + sapphire.SN_OFFSET]
				if t0 == p0 then
					p0 += a2
					t0 = a1
					t0 -= p1
					a3 = sapphire.SN_SIZE
					t0 *= a3
					p3 += t0
					p1 = a1
				else
					.lp_gap:
					t0 = mem64[p3 + sapphire.SN_OFFSET]
					if t0 ~= p0 then
						mem64[p3 + sapphire.SN_OFFSET] = p0
						t0 = 1
						mem64[stack + frame.any_chg] = t0
					end
					t0:32 = mem32[p3 + sapphire.SN_KIND]
					if t0 == sapphire.STMT_LABEL then
						a0 = mem64[p3 + sapphire.SN_ARG1]
						a0 <<= 7
						t0 = mem64[state + sapphire.ST_SYMS]
						a0 += t0
						t0 = mem64[state + sapphire.ST_ORG]
						t0 += p0
						t1 = mem64[a0 + sapphire.SM_ADDR_DEF]
						if t1 ~= 0 then
							t1 = mem64[a0 + sapphire.SM_ADDR]
							if t1 == t0 then
								goto .lp_lbl_done
							end
						end
						mem64[a0 + sapphire.SM_ADDR] = t0
						t1 = 1
						mem64[a0 + sapphire.SM_ADDR_DEF] = t1
						mem64[stack + frame.any_chg] = t1
					end
					.lp_lbl_done:
					t0 = mem64[p3 + sapphire.SN_SIZE_B]
					p0 += t0
					p1 += 1
					p3 += sapphire.SN_SIZE
					if p1 <s a1 then
						goto .lp_gap
					end
				end
			end
			if p1 <s p2 then
				goto .lay_body
			end
			if p2 >s 0 then
				a0 = p3
				a0 -= sapphire.SN_SIZE
				t0 = mem64[a0 + sapphire.SN_SRC_REG]
				mem64[state + sapphire.ST_EVAL_REGION] = t0
			end

			.lay_after:
			t0 = mem64[stack + frame.spans_plan]
			if t0 ~= 0 then
				mem64[stack + frame.plan_on] = t0
			end
			invoke expand_address_region_emits
			invoke core.layout_address_regions
			if r0 == 0 then
				goto .fail
			end
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				goto .fail
			end

			// For AArch64, all sizes are fixed so pass 0 already placed every label!
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				goto .emit_pass
			end

			// For x86: check ONLY collected automatic short branches against THIS SAME layout
			invoke core.reset_const_caches
			t0 = 0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			mem64[stack + frame.any_wid] = t0
			// Compact the list in place: a widened branch never needs another check.
			p1 = 0
			p4 = 0
			p2 = mem64[stack + frame.rel_len]
			.widen_loop:
			if p1 >=s p2 then
				goto .widen_done
			end
			t0 = mem64[stack + frame.rel_list]
			a0 = p1
			a0 <<= 3                    // RelaxBranch.SIZE
			a0 += t0
			t1:32 = mem32[a0 + st.RelaxBranch.label]
			a0:32 = mem32[a0 + st.RelaxBranch.stmt]
			p3 = sapphire.SN_SIZE
			p3 *= a0
			t0 = mem64[state + sapphire.ST_STMTS]
			p3 += t0
			if t1 ~= 0 then
				t1 -= 1
				a0 = sapphire.SM_SIZE
				a0 *= t1
				t0 = mem64[state + sapphire.ST_SYMS]
				a0 += t0
				t0 = mem64[a0 + sapphire.SM_KIND]
				if t0 == sapphire.SYM_PRIVATE_LABEL then
					t0 = mem64[a0 + sapphire.SM_ADDR_DEF]
					if t0 ~= 0 then
						t0 = mem64[a0 + sapphire.SM_ADDR]
						t1 = mem64[state + sapphire.ST_ORG]
						t0 -= t1
						t1 = mem64[p3 + sapphire.SN_OFFSET]
						t0 -= t1
						t0 += 126 // target - (pc + 2) biased by 128
						if t0 <=u 255 then
							goto .w_keep
						end
						goto .w_mark
					end
				end
			end
			t0 = smem32[p3 + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			a0 = p3
			a1 = 0                      // emit_mode = 0
			invoke x86_enc.encode_stmt
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			// returns r0=size, a1=ok, a2=flags (bit0=needs_widen)
			if a1 == 0 then
				goto .fail
			end
			a2 &= 1
			if a2 == 0 then
				goto .w_keep
			end
			.w_mark:
			t0 = 1
			mem64[p3 + sapphire.SN_ARG2] = t0
			mem64[stack + frame.any_wid] = t0
			t0 = mem64[stack + frame.rel_list]
			a0 = p1
			a0 <<= 3                    // RelaxBranch.SIZE
			a0 += t0
			t1:32 = mem32[a0 + st.RelaxBranch.stmt]
			t1 <<= 4
			t0 = mem64[stack + frame.x86_cache]
			t0 += t1
			t1 = 0
			mem8[t0 + 15] = t1:32
			goto .w_nx
			.w_keep:
			t0 = mem64[stack + frame.rel_list]
			a0 = p1
			a0 <<= 3                    // RelaxBranch.SIZE
			a0 += t0
			a1 = mem64[a0]
			a0 = p4
			a0 <<= 3                    // RelaxBranch.SIZE
			a0 += t0
			mem64[a0] = a1
			p4 += 1
			.w_nx:
			p1 += 1
			goto .widen_loop

			.widen_done:
			mem64[stack + frame.rel_len] = p4
			t0 = mem64[stack + frame.pass]
			if t0 ~= 0 then
				a1 = mem64[stack + frame.any_wid]
				if a1 == 0 then
					t1 = mem64[stack + frame.any_chg]
					if t1 == 0 then
						goto .emit_pass
					end
					t1 = mem64[stack + frame.had_lbl_sz_dep]
					if t1 == 0 then
						goto .emit_pass
					end
				end
			end
			t0 += 1
			mem64[stack + frame.pass] = t0
			goto .pass_loop

			.err_conv:
			a0 = 0
			a1 = 0
			addr.near @a2, .m_conv
			invoke sys.diag_err
			goto .fail

			// ---- Final Emission Pass ----
			.emit_pass:
			invoke core.reset_const_caches
			t0 = 0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[stack + frame.seen_nb] = t0
			mem64[stack + frame.body] = t0
			invoke direct_lower.schedule_functions
			mem64[stack + frame.spans] = r0
			mem64[stack + frame.cursor] = r0
			p1 = 0
			p2 = mem64[state + sapphire.ST_STMT_LEN]
			p3 = mem64[state + sapphire.ST_STMTS]
			.em_loop:
			if p1 >=s p2 then
				goto .em_check_consts
			end
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.off_bef] = t0
			t0 = mem64[p3 + sapphire.SN_SRC_REG]
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			t1 = smem32[p3 + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t1
			if t0 >=s 0 then
				a0 = t0
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t0 &= 8
				if t0 ~= 0 then
					t1 = mem64[p3 + sapphire.SN_SIZE_B]
					if t1 ~= 0 then
						t0 = 1
						mem64[stack + frame.seen_nb] = t0
					end
					goto .em_nx
				end
			end
			t0 = mem64[stack + frame.seen_nb]
			if t0 ~= 0 then
				t1 = mem64[p3 + sapphire.SN_SIZE_B]
				if t1 ~= 0 then
					t0 = mem64[state + sapphire.ST_ADV_FLAGS]
					movi @t1, sapphire.ADVF_CHECK_UNEMITTED
					t0 &= t1
					if t0 == 0 then
						a0 = mem64[p3 + sapphire.SN_FILE]
						a1 = mem64[p3 + sapphire.SN_LINE]
						addr.near @a2, .m_after_nobits
						invoke sys.diag_err
						goto .em_nx
					end
				end
			end

			t0:32 = mem32[p3 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				if t0 == sapphire.STMT_FRAG then
					goto .em_frag
				end
				if t0 == 0 then
					t0 = mem64[stack + frame.cursor]
					if t0 ~= 0 then
						t1 = mem64[t0 + direct_lower.FnSpan.first]
						if t1 == p3 then
							t1 = mem64[t0 + direct_lower.FnSpan.bytes]
							mem64[stack + frame.body] = t1
							t1 = mem64[t0 + direct_lower.FnSpan.limit]
							mem64[stack + frame.body_end] = t1
							t0 += direct_lower.FnSpan.SIZE
							mem64[stack + frame.cursor] = t0
						end
					end
					goto .em_nx
				end
				if t0 == sapphire.STMT_ANCHOR then
					goto .em_nx
				end
				if t0 == sapphire.STMT_DATA then
					goto .em_data
				end
				if t0 == sapphire.STMT_FILL then
					goto .em_fill
				end
				if t0 == sapphire.STMT_ALIGN then
					goto .em_align
				end
				if t0 == sapphire.STMT_PADTO then
					goto .em_padto
				end
				if t0 == sapphire.STMT_RESERVE then
					goto .em_nx
				end
			end
			// Commit worker bytes at the original statements for exact provenance.
			a0 = mem64[stack + frame.body]
			if a0 ~= 0 then
				t0 = mem64[stack + frame.body_end]
				if p3 <u t0 then
					a1 = mem64[p3 + sapphire.SN_SIZE_B]
					t0 = a0
					t0 += a1
					mem64[stack + frame.body] = t0
					invoke sys.out_bytes
					goto .em_nx
				end
				t0 = 0
				mem64[stack + frame.body] = t0
			end
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				a0 = p3
				invoke a64_enc.encode_stmt
				goto .em_nx
			end
			a0 = p1
			a0 <<= 4
			t1 = mem64[stack + frame.x86_cache]
			a0 += t1
			a1:32 = mem8[a0 + 15]
			if a1:32 ~= 0 then
				if a1:32 <u 128 then
					invoke sys.out_bytes
					goto .em_nx
				end
			end
			a0 = p3
			a1 = 1                      // emit_mode = 1
			invoke x86_enc.encode_stmt
			goto .em_nx

			.em_frag:
			a0 = p3
			a1 = p1
			invoke _emit_fragment
			if r0 == 0 then
				goto .fail
			end
			goto .em_advance

			.em_data:
			t0 = mem64[p3 + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .em_nx // Reference-only fragment dependency.
			end
			t0 = mem64[p3 + sapphire.SN_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[p3 + sapphire.SN_SCOPE]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[state + sapphire.ST_ORG]
			t1 = mem64[state + sapphire.ST_OUT_LEN]
			t0 += t1
			mem64[state + sapphire.ST_CUR_DOLLAR] = t0

			t0 = mem64[p3 + sapphire.SN_ARG1]
			mem64[stack + frame.d_width] = t0
			t0 = mem64[p3 + sapphire.SN_ARG2]
			mem64[stack + frame.d_items] = t0
			t0 = mem64[p3 + sapphire.SN_ARG3]
			mem64[stack + frame.d_cnt] = t0
			p0 = 0
			.emd_loop:
			t0 = mem64[stack + frame.d_cnt]
			if p0 >=s t0 then
				goto .em_nx
			end
			t0 = sapphire.DI_SIZE
			p4 = p0
			p4 *= t0
			t1 = mem64[stack + frame.d_items]
			p4 += t1                    // DataItem*
			t0 = mem64[p4 + sapphire.DI_KIND]
			if t0 ~= 0 then
				a0 = mem64[p4 + sapphire.DI_PTR]
				a1 = mem64[p4 + sapphire.DI_LEN]
				invoke sys.out_bytes
				goto .emd_nx
			end
			a0 = mem64[p4 + sapphire.DI_PTR]
			invoke expr.eval
			if a3 == 0 then
				goto .emd_nx
			end
			mem64[stack + frame.d_lo] = r0
			mem64[stack + frame.d_hi] = a1
			a0 := r0
			a2 = mem64[stack + frame.d_width]
			a2 <<= 3                    // wbits = width * 8
			invoke sys.i128_fits_data_width
			if r0 == 0 then
				a0 = mem64[p3 + sapphire.SN_FILE]
				a1 = mem64[p4 + sapphire.DI_LINE]
				addr.near @a2, .m_data_ovf
				invoke sys.diag_err
				goto .emd_nx
			end
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 == sapphire.FMT_EXE then
				t0 = mem64[state + sapphire.ST_EV_RSYM]
				if t0 >=s 0 then
					a0 = mem64[state + sapphire.ST_OUT_LEN]
					a1 = mem64[stack + frame.d_width]
					a2 = p1
					a3 = p3
					invoke exe_emit.record_pic_reloc
				end
			end
			a0 = mem64[stack + frame.d_lo]
			t0 = mem64[stack + frame.d_width]
			if t0 == 1 then
				invoke sys.out_push_byte
			else
				if t0 == 2 then
					invoke sys.out_push_u16
				else
					if t0 == 4 then
						invoke sys.out_push_u32
					else
						invoke sys.out_push_u64
					end
				end
			end
			.emd_nx:
			p0 += 1
			goto .emd_loop

			.em_fill:
			a0 = mem64[p3 + sapphire.SN_ARG2]
			a1 = mem64[p3 + sapphire.SN_ARG1]
			invoke sys.out_fill
			goto .em_nx

			.em_align:
			t0 = mem64[p3 + sapphire.SN_ARG1]
			t1 = mem64[state + sapphire.ST_ORG]
			a1 = mem64[state + sapphire.ST_OUT_LEN]
			t1 += a1
			a1 = t0
			a1 -= 1
			a1 &= t1
			if a1 ~= 0 then
				t0 -= a1
				a1 = t0
				a0 = mem64[p3 + sapphire.SN_ARG2]
				if a0 == sapphire.ALIGN_FILL_NOP then
					a0 = a1
					a1:32 = mem16[p3 + sapphire.SN_BITS]
					invoke out_nop_pad
				else
					invoke sys.out_fill
				end
			end
			goto .em_nx

			.em_padto:
			t0 = mem64[p3 + sapphire.SN_ARG1]
			t1 = mem64[state + sapphire.ST_OUT_LEN]
			if t1 >u t0 then
				a0 = mem64[p3 + sapphire.SN_FILE]
				a1 = mem64[p3 + sapphire.SN_LINE]
				addr.near @a2, .m_pad_ov
				invoke sys.diag_err
				goto .em_nx
			end
			t0 -= t1
			a1 = t0
			a0 = mem64[p3 + sapphire.SN_ARG2]
			invoke sys.out_fill

			.em_nx:
			a0 = p3
			a1 = mem64[stack + frame.off_bef]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke debug_info.record_raw_stmt
			.em_advance:
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			p1 += 1
			p3 += sapphire.SN_SIZE
			goto .em_loop

			.em_check_consts:
			t0 = -1
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			// Validate unused constants for cycles/unresolved refs
			p1 = 0
			p2 = mem64[state + sapphire.ST_SYM_LEN]
			.cc_loop:
			if p1 >=s p2 then
				goto .em_done
			end
			a0 = p1
			invoke core.sym_ptr
			p3 = r0
			t0 = mem64[p3 + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_CONST then
				goto .cc_nx
			end
			t0 = mem64[p3 + sapphire.SM_EVAL_ST]
			if t0 <s 0 then
				goto .cc_nx
			end
			t1 = mem64[state + sapphire.ST_EVAL_GEN]
			t0 -= t1
			t0 -= 1
			if t0 <u 2 then
				goto .cc_nx
			end
			t0 = mem64[state + sapphire.ST_GC_PRUNED]
			if t0 ~= 0 then
				t0 = mem64[p3 + sapphire.SM_MOD]
				if t0 ~= 0 then
					a0 := t0
					invoke core.mod_ptr
					t0 = mem64[r0 + sapphire.MOD_FLAGS]
					t0 &= sapphire.MODF_UNIT
					if t0 == 0 then
						t0 = mem64[p3 + sapphire.SM_OBJ_META]
						t0 &= 1
						if t0 == 0 then
							goto .cc_nx
						end
					end
				end
			end
			a0 = mem64[p3 + sapphire.SM_REG_IDX]
			if a0 >=s 0 then
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 == 0 then
					goto .cc_nx
				end
			end
			t0 = mem64[state + sapphire.ST_EVAL_GEN]
			t0 |= 1
			mem64[p3 + sapphire.SM_EVAL_ST] = t0
			t0 = mem64[p3 + sapphire.SM_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[p3 + sapphire.SM_PARENT]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			a0 = mem64[p3 + sapphire.SM_ADDR_DEF]
			if a0 >=s 0 then
				t0 = 0
				mem64[state + sapphire.ST_DOLLAR_INV] = t0
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_OFFSET]
				t1 = mem64[state + sapphire.ST_ORG]
				t0 += t1
				mem64[state + sapphire.ST_CUR_DOLLAR] = t0
			else
				t0 = 1
				mem64[state + sapphire.ST_DOLLAR_INV] = t0
			end
			a0 = mem64[p3 + sapphire.SM_ADDR]
			invoke expr.eval
			t0 = 0
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			if a3 == 0 then
				mem64[p3 + sapphire.SM_EVAL_ST] = t0
			else
				mem64[p3 + sapphire.SM_CACHE_LO] = r0
				mem64[p3 + sapphire.SM_CACHE_HI] = a1
				mem64[p3 + sapphire.SM_CACHE_FLG] = a2
				t0 = mem64[state + sapphire.ST_EVAL_GEN]
				t0 |= 2
				mem64[p3 + sapphire.SM_EVAL_ST] = t0
			end
			.cc_nx:
			p1 += 1
			goto .cc_loop

			.em_done:
			invoke validate_match_cases
			invoke core_decl.validate_asserts
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 == 0 then
				a0 = mem64[stack + frame.spans]
				invoke _capture_all
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 == sapphire.FMT_EXE then
					invoke exe_emit.finalize_image
				end
			end
			r0 = 0
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 == 0 then
				a0 = mem64[stack + frame.spans]
				invoke _publish_all
				r0 = 1
			end
			goto .ret

			.fail:
			r0 = 0
			.ret:
		end
		ret
	end

.m_conv:         byte "layout did not converge", 0
.m_data_ovf:     byte "data value out of range for directive width", 0
.m_pad_ov:       byte "'padto' overrun: current file offset exceeds target offset", 0
.m_after_nobits: byte "cannot emit bytes after a 'nobits' region in flat-binary output", 0

.m_exe_width: byte "EXE1 requires a 64-bit target; use --emit obj for i386", 0

// ---- Relocatable function fragments ----
// SM_ADDR already includes ST_ORG. Only the patch site's file offset needs
// conversion to a virtual PC. All signed fields must round-trip before writing.
contract _patch
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_patch:
	do
		let site @ abi.arg0, kind @ abi.arg1, value @ abi.arg2, pc @ abi.arg3, bits32 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		if kind == sapphire.FIX_X64_ABS64 then
			goto .absolute
		elseif kind == sapphire.FIX_DATA_ABS64 then
			.absolute:
			mem64[site] = value
			goto .ok
		elseif kind == sapphire.FIX_X64_REL32 then
			goto .rel32
		elseif kind == sapphire.FIX_X64_RIP32 then
			.rel32:
			value -= pc
			value -= 4
			tmp = value
			tmp <<= 32
			tmp >>>= 32
			if value ~= tmp then
				goto .bad
			end
			mem32[site] = value:32
			goto .ok
		end
		bits32 = mem32[site]
		if kind == sapphire.FIX_A64_ADD_LO12 then
			value &= 4095
			value <<= 10
			movi @tmp, 0xffc003ff
			goto .merge
		elseif kind == sapphire.FIX_A64_ADRP21 then
			value >>= 12
			pc >>= 12
			goto .adr
		elseif kind == sapphire.FIX_A64_ADR21 then
			.adr:
			value -= pc
			tmp = value
			tmp <<= 43
			tmp >>>= 43
			if tmp ~= value then
				goto .bad
			end
			other = value
			other &= 3
			other <<= 29
			movi @tmp, 0x1ffffc
			value &= tmp
			value <<= 3
			value |= other
			movi @tmp, 0x9f00001f
			goto .merge
		end
		value -= pc
		tmp = value
		tmp &= 3
		if tmp ~= 0 then
			goto .bad
		end
		value >>>= 2
		tmp = value
		if kind == sapphire.FIX_A64_BL26 then
			goto .branch
		elseif kind == sapphire.FIX_A64_B26 then
			.branch:
			tmp <<= 38
			tmp >>>= 38
			if tmp ~= value then
				goto .bad
			end
			movi @tmp, 0x03ffffff
			value &= tmp
			movi @tmp, 0xfc000000
		elseif kind == sapphire.FIX_A64_COND19 then
			goto .imm19
		elseif kind == sapphire.FIX_A64_LDR19 then
			.imm19:
			tmp <<= 45
			tmp >>>= 45
			if tmp ~= value then
				goto .bad
			end
			movi @tmp, 0x7ffff
			value &= tmp
			value <<= 5
			movi @tmp, 0xff00001f
		else
			goto .bad
		end
		.merge:
		bits32 &= tmp
		bits32 |= value
		mem32[site] = bits32:32
		.ok:
		r0 = 1
		ret
		.bad:
		r0 = 0
		ret
	end

// Classify only fields whose position and width are fixed by the encoding.
// Return the kind and the byte offset within the instruction.
contract _field
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_field:
	do
		let code @ abi.arg0, size @ abi.arg1, memory @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0, mask @ abi.t1, insn @ abi.arg3, selector @ abi.arg4
		tmp = mem64[state + sapphire.ST_ARCH]
		if tmp ~= sapphire.ARCH_AARCH64 then
			if size <u 5 then
				goto .bad
			end
			tmp = mem8[code]
			if memory ~= 0 then
				if size <u 6 then
					goto .bad
				end
				tmp = code
				tmp += size
				tmp = mem8[tmp - 5]
				mask = 0xc7
				tmp &= mask
				if tmp ~= 5 then
					goto .bad
				end
				size -= 4
				r1 := size
				r0 = sapphire.FIX_X64_RIP32
				ret
			end
			if size == 5 then
				if tmp ~= 0xe8 then
					if tmp ~= 0xe9 then
						goto .bad
					end
				end
			elseif size == 6 then
				if tmp ~= 15 then
					goto .bad
				end
				tmp = mem8[code + 1]
				tmp &= 0xf0
				if tmp ~= 0x80 then
					goto .bad
				end
			elseif size == 10 then
				tmp &= 0xfe
				if tmp ~= 0x48 then
					goto .bad
				end
				tmp = mem8[code + 1]
				tmp &= 0xf8
				if tmp ~= 0xb8 then
					goto .bad
				end
				r1 = 2
				r0 = sapphire.FIX_X64_ABS64
				ret
			else
				goto .bad
			end
			size -= 4
			r1 := size
			r0 = sapphire.FIX_X64_REL32
			ret
		end
		if size ~= 4 then
			goto .bad
		end
		insn = mem32[code]
		r1 = 0
		tmp = insn
		tmp >>= 26
		if tmp == 37 then
			r0 = sapphire.FIX_A64_BL26
			ret
		elseif tmp == 5 then
			r0 = sapphire.FIX_A64_B26
			ret
		end
		tmp = insn
		tmp >>= 24
		if tmp == 0x54 then
			goto .cond
		end
		mask = tmp
		mask &= 0x7e
		if mask == 0x34 then
			.cond:
			r0 = sapphire.FIX_A64_COND19
			ret
		end
		mask = tmp
		selector = 0x9f
		mask &= selector
		if mask == 0x90 then
			r0 = sapphire.FIX_A64_ADRP21
			ret
		elseif mask == 0x10 then
			r0 = sapphire.FIX_A64_ADR21
			ret
		end
		mask = tmp
		selector = 0x3b
		mask &= selector
		if mask == 0x18 then
			r0 = sapphire.FIX_A64_LDR19
			ret
		end
		insn >>= 22
		insn &= 0x1ff
		if insn == 0x44 then
			r0 = sapphire.FIX_A64_ADD_LO12
			ret
		end
		.bad:
		r0 = 0
		r1 = 0
		ret
	end

contract _capture_expr
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_capture_expr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let frag @ abi.s0, offset @ abi.s1, width @ abi.s2, mode @ abi.s3, sym @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kind: u64, scratch: u64, original: u64), align 16
			frag = a1
			offset = a2
			width = a3
			mode = a4
			if a0 == 0 then
				goto .ok
			end
			t0 = mem32[a0 + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_INT then
				goto .ok
			elseif t0 == sapphire.EXPR_DOLLAR then
				goto .bad
			end
			invoke expr.eval
			if a3 == 0 then
				goto .bad
			end
			a0 = mem64[state + sapphire.ST_EV_RSYM]
			if a0 <s 0 then
				a2 &= sapphire.EVF_LABEL_DEP
				if a2 ~= 0 then
					goto .bad
				end
				goto .ok
			end
			invoke core.sym_ptr
			sym = r0
			t0 = mem64[sym + sapphire.SM_KIND]
			if t0 == sapphire.SYM_PRIVATE_LABEL then
				// Only internal PC-relative branches survive a change of base.
				if mode ~= 0 then
					goto .bad
				end
				t0 = mem64[sym + sapphire.SM_ADDR]
				t1 = mem64[state + sapphire.ST_ORG]
				t0 -= t1
				t1 = mem64[frag + st.LoadedFrag.code_ptr]
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				t1 -= a0
				t0 -= t1
				t1 = mem64[frag + st.LoadedFrag.code_len]
				if t0 >=u t1 then
					goto .bad
				end
				if width == 2 then
					goto .ok
				end
			elseif t0 ~= sapphire.SYM_LABEL then
				goto .bad
			end
			if mode == 2 then
				if width ~= 8 then
					goto .bad
				end
				r0 = sapphire.FIX_DATA_ABS64
			else
				a0 = mem64[frag + st.LoadedFrag.code_ptr]
				a0 += offset
				a1 = width
				a2 = mode
				invoke _field
				if r0 == 0 then
					goto .bad
				end
				offset += r1
			end
			t0 = mem64[sym + sapphire.SM_KIND]
			if t0 == sapphire.SYM_PRIVATE_LABEL then
				if r0 == sapphire.FIX_X64_REL32 then
					goto .ok
				elseif r0 == sapphire.FIX_A64_B26 then
					goto .ok
				elseif r0 == sapphire.FIX_A64_COND19 then
					goto .ok
				end
				goto .bad
			end
			// Reject accidental opcode matches and unsupported addend semantics.
			mem64[stack + frame.kind] = r0
			a1 = r0
			t0 = mem64[frag + st.LoadedFrag.code_ptr]
			t0 += offset
			a3 = t0
			t1 = mem64[state + sapphire.ST_OUT_BUF]
			a3 -= t1
			t1 = mem64[state + sapphire.ST_ORG]
			a3 += t1
			if a1 == sapphire.FIX_X64_ABS64 then
				t1 = mem64[t0]
			elseif a1 == sapphire.FIX_DATA_ABS64 then
				t1 = mem64[t0]
			else
				t1 = mem32[t0]
			end
			mem64[stack + frame.original] = t1
			mem64[stack + frame.scratch] = t1
			addr_stack @a0, frame.scratch
			a2 = mem64[sym + sapphire.SM_ADDR]
			t0 = mem64[state + sapphire.ST_EV_RADD]
			a2 += t0
			invoke _patch
			if r0 == 0 then
				goto .bad
			end
			t0 = mem64[stack + frame.scratch]
			t1 = mem64[stack + frame.original]
			if t0 ~= t1 then
				goto .bad
			end
			a0 = mem64[frag + st.LoadedFrag.fixups]
			a1 = mem64[frag + st.LoadedFrag.fixup_len]
			t0 = a1
			t0 <<= 5
			a0 += t0
			mem32[a0 + st.FragFixup.off] = offset:32
			t0 = mem64[stack + frame.kind]
			mem32[a0 + st.FragFixup.kind] = t0:32
			t0 = mem64[state + sapphire.ST_EV_RADD]
			mem64[a0 + st.FragFixup.addend] = t0
			t0 = mem64[sym + sapphire.SM_NAME]
			mem64[a0 + st.FragFixup.sym_name] = t0
			t0 = mem64[sym + sapphire.SM_MOD]
			mem64[a0 + st.FragFixup.sym_mod] = t0
			a1 += 1
			mem64[frag + st.LoadedFrag.fixup_len] = a1
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract _capture_stmt
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_capture_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let stmt @ abi.s0, frag @ abi.s1, offset @ abi.s2, op @ abi.s3, left @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(before: u64), align 16
			stmt = a0
			frag = a1
			offset = a2
			t0 = mem64[stmt + sapphire.SN_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[stmt + sapphire.SN_SCOPE]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = smem32[stmt + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			t0 = mem64[stmt + sapphire.SN_SRC_REG]
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			t0 = mem64[stmt + sapphire.SN_OFFSET]
			t1 = mem64[state + sapphire.ST_ORG]
			t0 += t1
			mem64[state + sapphire.ST_CUR_DOLLAR] = t0
			t0 = mem32[stmt + sapphire.SN_KIND]
			if t0 == sapphire.STMT_DATA then
				op = mem64[stmt + sapphire.SN_ARG2]
				left = mem64[stmt + sapphire.SN_ARG3]
				while left ~= 0 do
					t0 = mem64[op + sapphire.DI_KIND]
					if t0 == 0 then
						a0 = mem64[op + sapphire.DI_PTR]
						a1 = frag
						a2 = offset
						a3 = mem64[stmt + sapphire.SN_ARG1]
						a4 = 2
						invoke _capture_expr
						if r0 == 0 then
							goto .done
						end
						t0 = mem64[stmt + sapphire.SN_ARG1]
					else
						t0 = mem64[op + sapphire.DI_LEN]
					end
					offset += t0
					op += sapphire.DI_SIZE
					left -= 1
				end
				goto .ok
			elseif t0 ~= sapphire.STMT_INSN then
				goto .bad
			end
			t0 = mem64[frag + st.LoadedFrag.fixup_len]
			mem64[stack + frame.before] = t0
			op = mem64[stmt + sapphire.SN_ARG1]
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				left = mem64[op + a64_enc.AI_NOPS]
				op += a64_enc.AI_OPS
			else
				left = mem8[op + x86_enc.XI_NOPS]
				op += x86_enc.XI_OPS
			end
			while left ~= 0 do
				left -= 1
				a4 = 0
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					t0 = mem16[op + a64_enc.AO_KIND]
					a0 = mem64[op + a64_enc.AO_E]
					op += a64_enc.AO_SIZE
					if t0 == a64_enc.AOP_MEM then
						t0 = mem16[op + a64_enc.AO_A - a64_enc.AO_SIZE]
						if t0 >u a64_enc.AMEM_POST then
							continue
						end
						a4 = 1
					elseif t0 ~= a64_enc.AOP_IMM then
						continue
					end
				else
					t0 = mem8[op + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_IMM then
						a0 = mem64[op + x86_enc.XO_BASE_CLS]
					elseif t0 == x86_enc.XOP_MEM then
						a0 = mem64[op + x86_enc.XO_DISP]
						a4 = 1
					elseif t0 == x86_enc.XOP_FAR_PTR then
						goto .bad
					else
						op += x86_enc.XO_SIZE
						continue
					end
					op += x86_enc.XO_SIZE
				end
				if a0 == 0 then
					continue
				end
				t0 = mem32[a0 + sapphire.EX_KIND]
				if t0 == sapphire.EXPR_INT then
					continue
				end
				t0 = mem64[stack + frame.before]
				t1 = mem64[frag + st.LoadedFrag.fixup_len]
				if t0 ~= t1 then
					goto .bad
				end
				a1 = frag
				a2 = offset
				a3 = mem64[stmt + sapphire.SN_SIZE_B]
				invoke _capture_expr
				if r0 == 0 then
					goto .done
				end
			end
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract _capture_one
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_capture_one:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let span @ abi.s0, capture @ abi.s1, frag @ abi.s2, item @ abi.s3, limit @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start: u64, maps: u64), align 16
			span = a0
			capture = mem64[span + direct_lower.FnSpan.capture]
			t0 = mem64[capture + st.FragCapture.cacheable]
			if t0 == 0 then
				goto .done
			end
			item = mem64[span + direct_lower.FnSpan.first]
			limit = mem64[span + direct_lower.FnSpan.limit]
			t0 = mem64[item + sapphire.SN_OFFSET]
			mem64[stack + frame.start] = t0
			t1 = mem64[state + sapphire.ST_OUT_LEN]
			if t0 >u t1 then
				goto .bad
			end
			t1 -= t0
			t0 = mem64[span + direct_lower.FnSpan.length]
			if t0 >u t1 then
				goto .bad
			end
			t0 >>= 32
			if t0 ~= 0 then
				goto .bad
			end
			a0 = st.LoadedFrag.SIZE
			invoke sys.alloc
			frag = r0
			t0 = 0
			mem64[frag + st.LoadedFrag.fixup_len] = t0
			mem64[frag + st.LoadedFrag.smap_len] = t0
			t0 = verify.PST_EXCLUDED
			mem64[frag + st.LoadedFrag.proof_status] = t0
			t0 = mem64[stack + frame.start]
			t1 = mem64[state + sapphire.ST_OUT_BUF]
			t0 += t1
			mem64[frag + st.LoadedFrag.code_ptr] = t0
			t0 = mem64[span + direct_lower.FnSpan.length]
			mem64[frag + st.LoadedFrag.code_len] = t0
			t0 = mem64[capture + st.FragCapture.sym_name]
			mem64[frag + st.LoadedFrag.sym_name] = t0
			t0 = mem64[capture + st.FragCapture.mod_idx]
			mem64[frag + st.LoadedFrag.mod_idx] = t0
			t0 = mem64[capture + st.FragCapture.align_pow2]
			mem64[frag + st.LoadedFrag.align_pow2] = t0
			t0 = mem64[capture + st.FragCapture.align_fill]
			mem64[frag + st.LoadedFrag.align_fill] = t0
			a0 = mem64[capture + st.FragCapture.plan_idx]
			t0 = mem64[state + sapphire.ST_IR_PLAN_LEN]
			if a0 >=u t0 then
				goto .bad
			end
			t0 = ir_builder.IrPlannedCost.SIZE
			a0 *= t0
			t0 = mem64[state + sapphire.ST_IR_PLANS]
			a0 += t0
			t0 = mem64[a0 + ir_builder.IrPlannedCost.planned_stack]
			mem64[frag + st.LoadedFrag.cost_stack] = t0
			t0 = mem64[a0 + ir_builder.IrPlannedCost.planned_spills]
			mem64[frag + st.LoadedFrag.cost_spills] = t0
			t0 = mem64[a0 + ir_builder.IrPlannedCost.planned_calls]
			mem64[frag + st.LoadedFrag.cost_calls] = t0
			t0 = mem64[a0 + ir_builder.IrPlannedCost.planned_saves]
			t0 <<= 16
			t1 = mem16[a0 + ir_builder.IrPlannedCost.flags]
			t0 |= t1
			mem64[frag + st.LoadedFrag.cost_flags] = t0
			a0 = 0
			a1 = 0
			while item <u limit do
				t0 = mem32[item + sapphire.SN_KIND]
				if t0 == sapphire.STMT_DATA then
					t1 = mem64[item + sapphire.SN_ARG3]
					a0 += t1
				elseif t0 == sapphire.STMT_INSN then
					a0 += 1
				elseif t0 ~= sapphire.STMT_LABEL then
					if t0 ~= sapphire.STMT_ANCHOR then
						goto .bad
					end
				end
				a1 += 1
				item += sapphire.SN_SIZE
			end
			mem64[frag + st.LoadedFrag.stmt_count] = a1
			mem64[stack + frame.maps] = a1
			a0 <<= 5
			invoke sys.alloc
			mem64[frag + st.LoadedFrag.fixups] = r0
			a0 = mem64[stack + frame.maps]
			t0 = st.FragSrcMap.SIZE
			a0 *= t0
			invoke sys.alloc
			mem64[frag + st.LoadedFrag.smaps] = r0
			item = mem64[span + direct_lower.FnSpan.first]
			while item <u limit do
				t0 = mem64[item + sapphire.SN_SIZE_B]
				if t0 ~= 0 then
					a2 = mem64[item + sapphire.SN_OFFSET]
					t1 = mem64[stack + frame.start]
					a2 -= t1
					a0 = mem64[frag + st.LoadedFrag.smap_len]
					a1 = st.FragSrcMap.SIZE
					a1 *= a0
					a0 += 1
					mem64[frag + st.LoadedFrag.smap_len] = a0
					t1 = mem64[frag + st.LoadedFrag.smaps]
					a1 += t1
					mem32[a1 + st.FragSrcMap.rel_start] = a2:32
					t0 += a2
					mem32[a1 + st.FragSrcMap.rel_end] = t0:32
					t0 = mem64[item + sapphire.SN_FILE]
					mem64[a1 + st.FragSrcMap.file] = t0
					t0 = mem64[item + sapphire.SN_LINE]
					mem64[a1 + st.FragSrcMap.line] = t0
					a0 = item
					a1 = frag
					invoke _capture_stmt
					if r0 == 0 then
						goto .bad
					end
				end
				item += sapphire.SN_SIZE
			end
			mem64[span + direct_lower.FnSpan.fragment] = frag
			goto .done
			.bad:
			t0 = 0
			mem64[capture + st.FragCapture.cacheable] = t0
			.done:
		end
		ret
	end

contract _capture_all
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_capture_all:
	do
		let a0 @ abi.arg0, span @ abi.s0, format @ abi.s1, t0 @ abi.t0
		if a0 == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			span = a0
			// Raw evaluation drops relocation provenance. Re-evaluate symbolic
			// operands with EXE semantics only after the actual bytes are final.
			format = mem64[state + sapphire.ST_OUT_FMT]
			t0 = sapphire.FMT_EXE
			mem64[state + sapphire.ST_OUT_FMT] = t0
			.loop:
			t0 = mem64[span + direct_lower.FnSpan.first]
			if t0 ~= 0 then
				a0 = span
				invoke _capture_one
				span += direct_lower.FnSpan.SIZE
				goto .loop
			end
			mem64[state + sapphire.ST_OUT_FMT] = format
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
		end
		ret
	end

contract _publish_all
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_publish_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, span @ abi.s0, t0 @ abi.t0
		frame save abi.lr, abi.s0, align 16
			span = a0
			while span ~= 0 do
				t0 = mem64[span + direct_lower.FnSpan.first]
				if t0 == 0 then
					break
				end
				a1 = mem64[span + direct_lower.FnSpan.fragment]
				if a1 ~= 0 then
					a0 = mem64[span + direct_lower.FnSpan.capture]
					invoke frag_cache.store_frag
				end
				span += direct_lower.FnSpan.SIZE
			end
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 == 0 then
				goto .done
			end
			t0 = mem64[state + sapphire.ST_CACHE_IMG_HIT]
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_CACHE_FRAG_HITS]
				if t0 ~= 0 then
					t0 = sapphire.CSTAT_FRAG_HIT
					mem64[state + sapphire.ST_CACHE_STATUS] = t0
				end
			end
			.done:
		end
		ret
	end

_frag_error: byte "invalid, unresolved or out-of-range function fragment relocation", 0
_frag_link: byte "symbolic_fixups", 0
contract _emit_fragment
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_emit_fragment:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let stmt @ abi.s0, frag @ abi.s1, start @ abi.s2, entry @ abi.s3, left @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(index: u64), align 16
			stmt = a0
			mem64[stack + frame.index] = a1
			frag = mem64[stmt + sapphire.SN_ARG1]
			start = mem64[state + sapphire.ST_OUT_LEN]
			a0 = mem64[frag + st.LoadedFrag.code_ptr]
			a1 = mem64[frag + st.LoadedFrag.code_len]
			invoke sys.out_bytes
			entry = mem64[frag + st.LoadedFrag.fixups]
			left = mem64[frag + st.LoadedFrag.fixup_len]
			while left ~= 0 do
				a0 = mem64[entry + st.FragFixup.sym_mod]
				t0 = mem64[state + sapphire.ST_MOD_LEN]
				if a0 >=u t0 then
					goto .bad
				end
				a1 = mem64[entry + st.FragFixup.sym_name]
				invoke core.find_ordinary_sym
				if r0 <s 0 then
					goto .bad
				end
				a0 := r0
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
				if t0 == 0 then
					goto .bad
				end
				a2 = mem64[r0 + sapphire.SM_ADDR]
				t0 = mem64[entry + st.FragFixup.addend]
				a2 += t0
				a1 = mem16[entry + st.FragFixup.kind]
				t0 = mem32[entry + st.FragFixup.off]
				t1 = t0
				t1 += 4
				if a1 == sapphire.FIX_DATA_ABS64 then
					t1 += 4
				elseif a1 == sapphire.FIX_X64_ABS64 then
					t1 += 4
				end
				a3 = mem64[frag + st.LoadedFrag.code_len]
				if t1 >u a3 then
					goto .bad
				end
				t0 += start
				a3 = mem64[state + sapphire.ST_ORG]
				a3 += t0
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				a0 += t0
				invoke _patch
				if r0 == 0 then
					goto .bad
				end
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 == sapphire.FMT_EXE then
					t0 = mem16[entry + st.FragFixup.kind]
					if t0 ~= sapphire.FIX_DATA_ABS64 then
						if t0 ~= sapphire.FIX_X64_ABS64 then
							goto .next
						end
					end
					a0 = mem32[entry + st.FragFixup.off]
					a0 += start
					a1 = 8
					a2 = mem64[stack + frame.index]
					a3 = stmt
					invoke exe_emit.record_pic_reloc
				end
				.next:
				entry += st.FragFixup.SIZE
				left -= 1
			end
			t0 = mem64[frag + st.LoadedFrag.fixup_len]
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_CACHE_RELINKED_FNS]
				t0 += 1
				mem64[state + sapphire.ST_CACHE_RELINKED_FNS] = t0
				a0 = mem64[frag + st.LoadedFrag.sym_name]
				a1 = mem64[stmt + sapphire.SN_MOD]
				a2 = sapphire.CFN_ACT_RELINKED
				addr.near @a3, _frag_link
				invoke frag_cache.record_fn_event
			end
			t0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
			if t0 ~= 0 then
				entry = mem64[frag + st.LoadedFrag.smaps]
				left = mem64[frag + st.LoadedFrag.smap_len]
				while left ~= 0 do
					// Debug ranges retain the statement pointer until serialization.
					a0 = sapphire.SN_SIZE
					invoke sys.alloc
					t0 = 0
					while t0 <u sapphire.SN_SIZE do
						t1 = mem64[stmt + t0]
						mem64[r0 + t0] = t1
						t0 += 8
					end
					t0 = sapphire.STMT_INSN
					mem32[r0 + sapphire.SN_KIND] = t0:32
					t0 = 64
					mem16[r0 + sapphire.SN_BITS] = t0:32
					t0 = mem64[entry + st.FragSrcMap.file]
					mem64[r0 + sapphire.SN_FILE] = t0
					t0 = mem64[entry + st.FragSrcMap.line]
					mem64[r0 + sapphire.SN_LINE] = t0
					a1 = mem32[entry + st.FragSrcMap.rel_start]
					a2 = mem32[entry + st.FragSrcMap.rel_end]
					t0 = a2
					t0 -= a1
					mem64[r0 + sapphire.SN_SIZE_B] = t0
					a1 += start
					a2 += start
					mem64[r0 + sapphire.SN_OFFSET] = a1
					a0 := r0
					invoke debug_info.record_raw_stmt
					entry += st.FragSrcMap.SIZE
					left -= 1
				end
			end
			r0 = 1
			goto .done
			.bad:
			a0 = mem64[stmt + sapphire.SN_FILE]
			a1 = mem64[stmt + sapphire.SN_LINE]
			addr.near @a2, _frag_error
			invoke sys.diag_err
			r0 = 0
			.done:
		end
		ret
	end

// ---- Relocatable Object Layout & Emission (--emit obj) ----
align 4
// expand_address_region_emits() — expand deferred STMT_EMIT_REG inside non-imported `address=` regions;
// diagnose if a child region was already emitted elsewhere instead of silently dropping it.
expand_address_region_emits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_i @ abi.s0, s_n @ abi.s1, s_reg @ abi.s2, s_j @ abi.s3, s_cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st_p: u64, skip: u64), align 16
			s_i = 0
			s_n = mem64[state + sapphire.ST_REG_LEN]
			while s_i <s s_n do
				a0 = s_i
				invoke core.reg_ptr
				s_reg = r0
				t0 = mem64[s_reg + sapphire.RG_ATTRS]
				t0 &= sapphire.REG_ATTR_ADDRESS
				if t0 ~= 0 then
					t0 = mem64[s_reg + sapphire.RG_FROM_IMP]
					if t0 == 0 then
						// Pre-check: reject emitting a region that was already emitted elsewhere
						t0 = 0
						mem64[stack + frame.skip] = t0
						s_cnt = mem64[s_reg + sapphire.RG_STMT_LEN]
						s_j = 0
						while s_j <s s_cnt do
							t0 = sapphire.SN_SIZE
							t1 = s_j
							t1 *= t0
							t0 = mem64[s_reg + sapphire.RG_STMTS]
							t1 += t0
							t0:32 = mem32[t1 + sapphire.SN_KIND]
							if t0 == sapphire.STMT_EMIT_REG then
								mem64[stack + frame.st_p] = t1
								a0 = mem64[t1 + sapphire.SN_ARG1]
								invoke core.reg_ptr
								t0 = mem64[r0 + sapphire.RG_EMITTED]
								if t0 ~= 0 then
									t1 = mem64[stack + frame.st_p]
									a0 = mem64[t1 + sapphire.SN_FILE]
									a1 = mem64[t1 + sapphire.SN_LINE]
									addr.near @a2, .m_addr_reemit
									invoke sys.diag_err
									t0 = 1
									mem64[stack + frame.skip] = t0
								end
							end
							s_j += 1
						end
						t0 = mem64[stack + frame.skip]
						if t0 == 0 then
							a0 = s_i
							invoke core_decl.expand_region_emits
						end
					end
				end
				s_i += 1
			end
		end
		ret
	end
.m_addr_reemit: byte "region already emitted; cannot emit inside 'address=' region", 0

align 4
apply_exports:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let idx @ abi.s0
		let exp_len @ abi.s1
		let ed @ abi.s2
		let sym @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			idx = 0
			exp_len = mem64[state + sapphire.ST_EXPORT_LEN]
			.ae_lp:
			if idx >=s exp_len then
				goto .ae_done
			end
			t0 = sapphire.ED_SIZE
			ed = idx
			ed *= t0
			t1 = mem64[state + sapphire.ST_EXPORTS]
			ed += t1
			a0 = mem64[ed + sapphire.ED_MOD]
			a1 = mem64[ed + sapphire.ED_NAME]
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				a0 = mem64[ed + sapphire.ED_FILE]
				a1 = mem64[ed + sapphire.ED_LINE]
				addr.near @a2, .m_exp_undef
				invoke sys.diag_err
				goto .ae_nx
			end
			a0 := r0
			invoke core.sym_ptr
			sym = r0
			t0 = mem64[sym + sapphire.SM_KIND]
			if t0 == sapphire.SYM_EXTERN then
				a0 = mem64[ed + sapphire.ED_FILE]
				a1 = mem64[ed + sapphire.ED_LINE]
				addr.near @a2, .m_exp_ext
				invoke sys.diag_err
				goto .ae_nx
			end
			t0 = mem64[sym + sapphire.SM_OBJ_META]
			t1 = mem64[ed + sapphire.ED_META]
			a0 = t0
			a0 &= 1
			if a0 ~= 0 then
				// Repeated export: check bind(1..2), vis(3), explicit type(4..5 if both bit6)
				a1 = t0
				a1 &= 0x0e
				a2 = t1
				a2 &= 0x0e
				if a1 ~= a2 then
					goto .ae_conf
				end
				a1 = t0
				a1 &= 0x40
				if a1 ~= 0 then
					a2 = t1
					a2 &= 0x40
					if a2 ~= 0 then
						a1 = t0
						a1 &= 0x30
						a2 = t1
						a2 &= 0x30
						if a1 ~= a2 then
							goto .ae_conf
						end
					end
				end
			end
			// Preserve existing explicit type if new decl has none
			a3 = t1
			a3 |= 1                     // exported = 1
			a1 = t1
			a1 &= 0x40
			if a1 == 0 then
				a2 = t0
				a2 &= 0x40
				if a2 ~= 0 then
					a2 = t0
					a2 &= 0x70
					a3 |= a2
				end
			end
			mem64[sym + sapphire.SM_OBJ_META] = a3
			goto .ae_nx
			.ae_conf:
			a0 = mem64[ed + sapphire.ED_FILE]
			a1 = mem64[ed + sapphire.ED_LINE]
			addr.near @a2, .m_exp_conf
			invoke sys.diag_err
			.ae_nx:
			idx += 1
			goto .ae_lp
			.ae_done:
			r0 = 0
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 == 0 then
				r0 = 1
			end
		end
		ret
	end
.m_exp_undef: byte "exported symbol is not defined", 0
.m_exp_ext:   byte "cannot 'export' symbol declared as 'extern'", 0
.m_exp_conf:  byte "conflicting attributes in repeated 'export' declaration", 0

align 4
layout_and_emit_obj:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let a4 @ abi.arg4
		let a5 @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let p0 @ abi.s0
		let p1 @ abi.s1
		let p2 @ abi.s2
		let p3 @ abi.s3
		let p4 @ abi.s4

		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct r0, a3
		assert_distinct a1, a2
		assert_distinct a1, a3
		assert_distinct a2, a3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pass: u64, any_chg: u64, any_wid: u64, had_lbl_sz_dep: u64, cur_off: u64, reg_len: u64, stmt_len: u64, d_width: u64, d_items: u64, d_cnt: u64, d_idx: u64, d_item: u64, d_lo: u64, d_hi: u64, pad_n: u64, ss_j: u64, ss_next: u64, ss_st: u64, ss_sym: u64, ss_off: u64, x86_cache: u64, rel_list: u64, rel_len: u64, g_idx: u64, object_bits: u64), align 16
			invoke apply_exports
			if r0 == 0 then
				goto .lo_fail
			end

			// Mark all non-imported regions as emitted ELF sections
			p0 = 0
			p1 = mem64[state + sapphire.ST_REG_LEN]
			.lo_mrk:
			if p0 >=s p1 then
				goto .lo_exp_emits
			end
			a0 = p0
			invoke core.reg_ptr
			t0 = mem64[r0 + sapphire.RG_FROM_IMP]
			if t0 == 0 then
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 == 0 then
					t1 = 1
					mem64[r0 + sapphire.RG_EMITTED] = t1
				end
			end
			p0 += 1
			goto .lo_mrk

			// Expand any deferred STMT_EMIT_REG inside auto-emitted root sections before GC/opt/layout
			.lo_exp_emits:
			p0 = 0
			p1 = mem64[state + sapphire.ST_REG_LEN]
			while p0 <s p1 do
				a0 = p0
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 ~= 0 then
					a0 = p0
					invoke core_decl.expand_region_emits
				end
				p0 += 1
			end

			.lo_chk_syms:
			t0 = mem64[state + sapphire.ST_GC_ENABLED]
			if t0 ~= 0 then
				invoke core_gc.run_gc
			end
			invoke core_opt.run_opt
			// Validate exported labels live in emitted regions
			p0 = 0
			p1 = mem64[state + sapphire.ST_SYM_LEN]
			.lo_cs:
			if p0 >=s p1 then
				goto .lo_chk_bits
			end
			a0 = p0
			invoke core.sym_ptr
			p2 = r0
			t0 = mem64[p2 + sapphire.SM_OBJ_META]
			t0 &= 1
			if t0 == 0 then
				goto .lo_cs_nx
			end
			t0 = mem64[p2 + sapphire.SM_KIND]
			if t0 == sapphire.SYM_ALIAS then
				a0 = p0
				invoke core.resolve_alias_sym
				if r0 <s 0 then
					goto .lo_cs_err
				end
				a0 := r0
				invoke core.sym_ptr
				p2 = r0
				t0 = mem64[p2 + sapphire.SM_KIND]
				if t0 == sapphire.SYM_EXTERN then
					a0 = mem64[p2 + sapphire.SM_FILE]
					a1 = mem64[p2 + sapphire.SM_LINE]
					addr.near @a2, .m_exp_alias_ext
					invoke sys.diag_err
					goto .lo_fail
				end
			end
			if t0 ~= 0 then
				goto .lo_cs_nx          // SYM_LABEL == 0
			end
			a0 = mem64[p2 + sapphire.SM_REG_IDX]
			if a0 <s 0 then
				goto .lo_cs_err
			end
			invoke core.reg_ptr
			t0 = mem64[r0 + sapphire.RG_EMITTED]
			if t0 ~= 0 then
				goto .lo_cs_nx
			end
			.lo_cs_err:
			a0 = mem64[p2 + sapphire.SM_FILE]
			a1 = mem64[p2 + sapphire.SM_LINE]
			addr.near @a2, .m_exp_unem
			invoke sys.diag_err
			.lo_cs_nx:
			p0 += 1
			goto .lo_cs

			.lo_chk_bits:
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_WORD]
			t0 <<= 3
			mem64[stack + frame.object_bits] = t0
			p0 = 0
			t0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.reg_len] = t0
			.lo_cb_r:
			t0 = mem64[stack + frame.reg_len]
			if p0 >=s t0 then
				goto .lo_chk_err
			end
			a0 = p0
			invoke core.reg_ptr
			t0 = mem64[r0 + sapphire.RG_EMITTED]
			if t0 == 0 then
				goto .lo_cb_rnx
			end
			p1 = mem64[r0 + sapphire.RG_STMTS]
			p2 = mem64[r0 + sapphire.RG_STMT_LEN]
			p3 = 0
			.lo_cb_s:
			if p3 >=s p2 then
				goto .lo_cb_rnx
			end
			t0 = sapphire.SN_SIZE
			p4 = p3
			p4 *= t0
			p4 += p1
			t0:32 = mem32[p4 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_INSN then
				t1:32 = mem16[p4 + sapphire.SN_BITS]
				t0 = mem64[stack + frame.object_bits]
				if t1 ~= t0 then
					a0 = mem64[p4 + sapphire.SN_FILE]
					a1 = mem64[p4 + sapphire.SN_LINE]
					addr.near @a2, .m_obj_mode
					if t1 == 32 then
						addr.near @a2, .m_obj_i386
					end
					invoke sys.diag_err
					goto .lo_fail
				end
			end
			p3 += 1
			goto .lo_cb_s
			.lo_cb_rnx:
			p0 += 1
			goto .lo_cb_r

			.lo_chk_err:
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				goto .lo_fail
			end

			// ---- Multi-pass layout across emitted regions ----
			t0 = 0
			mem64[stack + frame.x86_cache] = t0
			mem64[stack + frame.rel_list] = t0
			mem64[stack + frame.rel_len] = t0
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 ~= sapphire.ARCH_AARCH64 then
				p0 = 0
				p1 = 0                  // total emitted stmts
				t0 = mem64[state + sapphire.ST_REG_LEN]
				mem64[stack + frame.reg_len] = t0
				.lo_cnt_r:
				t0 = mem64[stack + frame.reg_len]
				if p0 >=s t0 then
					goto .lo_cnt_done
				end
				a0 = p0
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 ~= 0 then
					t0 = mem64[r0 + sapphire.RG_STMT_LEN]
					p1 += t0
				end
				p0 += 1
				goto .lo_cnt_r
				.lo_cnt_done:
				if p1 >s 0 then
					a0 = p1
					a0 <<= 4            // 16 B/stmt fixed-insn cache
					invoke sys.alloc
					mem64[stack + frame.x86_cache] = r0
					a0 = p1
					a0 <<= 4            // 16 B/entry: (reg_idx, Stmt*)
					invoke sys.alloc
					mem64[stack + frame.rel_list] = r0
				end
			end
			t0 = 0
			mem64[stack + frame.pass] = t0
			.lo_pass:
			t0 = mem64[stack + frame.pass]
			if t0 >=s 64 then
				goto .lo_err_conv
			end
			invoke core.reset_const_caches
			t0 = mem64[stack + frame.pass]
			t1 = 0
			if t0 == 0 then
				t1 = 1
			end
			mem64[state + sapphire.ST_ALLOW_UNRES] = t1
			t0 = 0
			mem64[stack + frame.any_chg] = t0
			mem64[stack + frame.had_lbl_sz_dep] = t0
			mem64[stack + frame.g_idx] = t0

			p0 = 0                      // ri
			t0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.reg_len] = t0
			.lo_rlp:
			t0 = mem64[stack + frame.reg_len]
			if p0 >=s t0 then
				goto .lo_after_lay
			end
			a0 = p0
			invoke core.reg_ptr
			p1 = r0                     // RegRec*
			t0 = mem64[p1 + sapphire.RG_EMITTED]
			if t0 == 0 then
				goto .lo_rnx
			end
			mem64[state + sapphire.ST_EMIT_REG] = p0
			t0 = 0
			mem64[stack + frame.cur_off] = t0
			p2 = 0                      // i
			t0 = mem64[p1 + sapphire.RG_STMT_LEN]
			mem64[stack + frame.stmt_len] = t0
			.lo_slp:
			t0 = mem64[stack + frame.stmt_len]
			if p2 >=s t0 then
				goto .lo_rnx
			end
			t1 = sapphire.SN_SIZE
			p3 = p2
			p3 *= t1
			a1 = mem64[p1 + sapphire.RG_STMTS]
			p3 += a1                    // Stmt*
			t1 = mem64[p3 + sapphire.SN_SRC_REG]
			mem64[state + sapphire.ST_EVAL_REGION] = t1
			t1:32 = mem32[p3 + sapphire.SN_KIND]
			if t1 == 0 then
				a2 = p2
				a2 += 1
				if a2 <s t0 then
					t1 = sapphire.SN_SIZE
					a2 *= t1
					a2 += a1
					t1:32 = mem32[a2 + sapphire.SN_KIND]
					if t1 == sapphire.STMT_RESERVE then
						t1 = mem64[a2 + sapphire.SN_ARG2]
						a3 = t1
						a3 -= 1
						a4 = mem64[stack + frame.cur_off]
						a3 &= a4
						if a3 ~= 0 then
							a4 -= a3
							a4 += t1
							mem64[stack + frame.cur_off] = a4
						end
					end
				end
			end

			t0 = mem64[stack + frame.cur_off]
			t1 = mem64[p3 + sapphire.SN_OFFSET]
			if t1 ~= t0 then
				mem64[p3 + sapphire.SN_OFFSET] = t0
				t1 = 1
				mem64[stack + frame.any_chg] = t1
			end

			t1:32 = mem32[p3 + sapphire.SN_KIND]
			p4 = 0                      // sz
			if t1 == 0 then
				goto .lo_slbl
			end
			if t1 == sapphire.STMT_ANCHOR then
				goto .lo_sanc
			end
			if t1 == sapphire.STMT_DATA then
				goto .lo_sdat
			end
			if t1 == sapphire.STMT_FILL then
				goto .lo_sfil
			end
			if t1 == sapphire.STMT_ALIGN then
				goto .lo_saln
			end
			if t1 == sapphire.STMT_PADTO then
				goto .lo_spad
			end
			if t1 == sapphire.STMT_RESERVE then
				goto .lo_sreserve
			end
			// STMT_INSN
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				p4 = 4
				goto .lo_szd
			end
			t1 = mem64[stack + frame.pass]
			if t1 ~= 0 then
				a0 = mem64[stack + frame.g_idx]
				a0 <<= 4
				t1 = mem64[stack + frame.x86_cache]
				a0 += t1
				t0:32 = mem8[a0 + 15]
				if t0:32 ~= 0 then
					t0 &= 0x7f
					p4 = t0
					goto .lo_szd
				end
			end
			t1 = smem32[p3 + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t1
			a0 = p3
			a1 = 0
			invoke x86_enc.encode_stmt
			t1 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t1
			if a1 == 0 then
				goto .lo_fail_clr
			end
			p4 = r0
			t0 = mem64[stack + frame.pass]
			if t0 == 0 then
				t1 = a2
				t1 &= 2
				if t1 ~= 0 then
					a0 = mem64[stack + frame.rel_len]
					a0 <<= 4
					t1 = mem64[stack + frame.rel_list]
					a0 += t1
					mem64[a0] = p0      // reg_idx
					mem64[a0 + 8] = p3  // Stmt*
					t1 = mem64[stack + frame.rel_len]
					t1 += 1
					mem64[stack + frame.rel_len] = t1
				end
			end
			t1 = a2
			t1 &= 4
			if t1 ~= 0 then
				a0 = mem64[stack + frame.g_idx]
				a0 <<= 4
				t1 = mem64[stack + frame.x86_cache]
				a0 += t1
				a1 = mem64[state + sapphire.ST_TMP_BUF]
				t0 = mem64[a1 + X86_CACHE_TMP_OFF]
				mem64[a0] = t0
				t0 = mem64[a1 + X86_CACHE_TMP_OFF + 8]
				mem64[a0 + 8] = t0
				mem8[a0 + 15] = p4:32
			else
				t1 = a2
				t1 &= 8
				if t1 ~= 0 then
					a0 = mem64[stack + frame.g_idx]
					a0 <<= 4
					t1 = mem64[stack + frame.x86_cache]
					a0 += t1
					t0 = p4
					t0 |= 0x80
					mem8[a0 + 15] = t0:32
				else
					t1 = a2
					t1 &= 2
					if t1 == 0 then
						t0 = 1
						mem64[stack + frame.had_lbl_sz_dep] = t0
					end
				end
			end
			goto .lo_szd

			.lo_slbl:
			a1 = p2
			a1 += 1
			t0 = mem64[stack + frame.stmt_len]
			if a1 <s t0 then
				t1 = sapphire.SN_SIZE
				a1 *= t1
				a2 = mem64[p1 + sapphire.RG_STMTS]
				a1 += a2
				t1:32 = mem32[a1 + sapphire.SN_KIND]
				if t1 == sapphire.STMT_RESERVE then
					t1 = mem64[a1 + sapphire.SN_ARG2]
					a2 = t1
					a2 -= 1
					a3 = mem64[stack + frame.cur_off]
					a2 &= a3
					if a2 ~= 0 then
						a3 -= a2
						a3 += t1
						mem64[stack + frame.cur_off] = a3
						mem64[p3 + sapphire.SN_OFFSET] = a3
					end
				end
			end
			a0 = mem64[p3 + sapphire.SN_ARG1]
			invoke core.sym_ptr
			mem64[r0 + sapphire.SM_REG_IDX] = p0
			t0 = mem64[stack + frame.cur_off]
			t1 = mem64[r0 + sapphire.SM_ADDR_DEF]
			if t1 ~= 0 then
				a1 = mem64[r0 + sapphire.SM_ADDR]
				if a1 == t0 then
					goto .lo_szd
				end
			end
			mem64[r0 + sapphire.SM_ADDR] = t0
			t1 = 1
			mem64[r0 + sapphire.SM_ADDR_DEF] = t1
			mem64[stack + frame.any_chg] = t1
			goto .lo_szd

			.lo_sanc:
			a0 = mem64[p3 + sapphire.SN_ARG1]
			if a0 >=s 0 then
				invoke core.sym_ptr
				mem64[r0 + sapphire.SM_REG_IDX] = p0
			end
			goto .lo_szd

			.lo_sdat:
			a1 = mem64[p3 + sapphire.SN_ARG1]
			a2 = mem64[p3 + sapphire.SN_ARG2]
			a3 = mem64[p3 + sapphire.SN_ARG3]
			a4 = 0
			.lo_sdl:
			if a4 >=s a3 then
				goto .lo_szd
			end
			t0 = sapphire.DI_SIZE
			t1 = a4
			t1 *= t0
			t1 += a2
			t0 = mem64[t1 + sapphire.DI_KIND]
			if t0 == 0 then
				p4 += a1
			else
				t0 = mem64[t1 + sapphire.DI_LEN]
				p4 += t0
			end
			a4 += 1
			goto .lo_sdl

			.lo_sfil:
			p4 = mem64[p3 + sapphire.SN_ARG1]
			goto .lo_szd

			.lo_saln:
			t0 = mem64[p3 + sapphire.SN_ARG1]
			t1 = mem64[p1 + sapphire.RG_ALIGN]
			if t0 >u t1 then
				mem64[p1 + sapphire.RG_ALIGN] = t0
			end
			a1 = t0
			a1 -= 1
			a2 = mem64[stack + frame.cur_off]
			a1 &= a2
			if a1 ~= 0 then
				p4 = t0
				p4 -= a1
			end
			goto .lo_szd

			.lo_sreserve:
			t0 = mem64[p3 + sapphire.SN_ARG2]
			a1 = t0
			a1 -= 1
			a2 = mem64[stack + frame.cur_off]
			a1 &= a2
			if a1 ~= 0 then
				t0 -= a1
				a1 = t0
			end
			p4 = mem64[p3 + sapphire.SN_ARG1]
			p4 += a1
			goto .lo_szd

			.lo_spad:
			t0 = mem64[p3 + sapphire.SN_ARG1]
			t1 = mem64[stack + frame.cur_off]
			if t1 <=u t0 then
				p4 = t0
				p4 -= t1
			end

			.lo_szd:
			t0 = mem64[p3 + sapphire.SN_SIZE_B]
			if t0 ~= p4 then
				mem64[p3 + sapphire.SN_SIZE_B] = p4
				t0 = 1
				mem64[stack + frame.any_chg] = t0
			end
			t0 = mem64[stack + frame.cur_off]
			t0 += p4
			mem64[stack + frame.cur_off] = t0
			t0 = mem64[stack + frame.g_idx]
			t0 += 1
			mem64[stack + frame.g_idx] = t0
			p2 += 1
			goto .lo_slp

			.lo_rnx:
			p0 += 1
			goto .lo_rlp

			.lo_after_lay:
			invoke core.layout_address_regions
			if r0 == 0 then
				goto .lo_fail
			end
			t0 = -1
			mem64[state + sapphire.ST_EMIT_REG] = t0
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				goto .lo_fail
			end

			// AArch64 converges on pass 0
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				goto .lo_emit
			end

			// x86 branch relaxation across emitted regions (only collected relaxable branches)
			invoke core.reset_const_caches
			t0 = 0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			mem64[stack + frame.any_wid] = t0
			p2 = 0
			p4 = mem64[stack + frame.rel_len]
			.lo_ws:
			if p2 >=s p4 then
				goto .lo_wdone
			end
			t0 = p2
			t0 <<= 4
			t1 = mem64[stack + frame.rel_list]
			t0 += t1
			t1 = mem64[t0]              // reg_idx
			p3 = mem64[t0 + 8]          // Stmt*
			t0 = mem64[p3 + sapphire.SN_ARG2]
			if t0 ~= 0 then
				goto .lo_ws_nx
			end
			mem64[state + sapphire.ST_EMIT_REG] = t1
			t0 = smem32[p3 + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			a0 = p3
			a1 = 0
			invoke x86_enc.encode_stmt
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			if a1 == 0 then
				goto .lo_fail_clr
			end
			a2 &= 1
			if a2 ~= 0 then
				t0 = 1
				mem64[p3 + sapphire.SN_ARG2] = t0
				mem64[stack + frame.any_wid] = t0
			end
			.lo_ws_nx:
			p2 += 1
			goto .lo_ws

			.lo_wdone:
			t0 = -1
			mem64[state + sapphire.ST_EMIT_REG] = t0
			t0 = mem64[stack + frame.pass]
			if t0 ~= 0 then
				a1 = mem64[stack + frame.any_wid]
				if a1 == 0 then
					t1 = mem64[stack + frame.any_chg]
					if t1 == 0 then
						goto .lo_emit
					end
					t1 = mem64[stack + frame.had_lbl_sz_dep]
					if t1 == 0 then
						goto .lo_emit
					end
				end
			end
			t0 += 1
			mem64[stack + frame.pass] = t0
			goto .lo_pass

			.lo_err_conv:
			a0 = 0
			a1 = 0
			addr.near @a2, .m_lo_conv
			invoke sys.diag_err
			goto .lo_fail

			// ---- Final Emission Pass per Emitted Region ----
			.lo_emit:
			invoke core.reset_const_caches
			t0 = 0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			mem64[stack + frame.g_idx] = t0
			p0 = 0                      // ri
			t0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.reg_len] = t0
			.lo_er:
			t0 = mem64[stack + frame.reg_len]
			if p0 >=s t0 then
				goto .lo_after_emit
			end
			a0 = p0
			invoke core.reg_ptr
			p1 = r0                     // RegRec*
			t0 = mem64[p1 + sapphire.RG_EMITTED]
			if t0 == 0 then
				goto .lo_er_nx
			end
			mem64[state + sapphire.ST_EMIT_REG] = p0
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[p1 + sapphire.RG_RELOC_LEN] = t0
			mem64[p1 + sapphire.RG_DATA_LEN] = t0
			mem64[p1 + sapphire.RG_DATA_BUF] = t0
			p2 = 0                      // cur_off
			p3 = 0                      // i
			t0 = mem64[p1 + sapphire.RG_STMT_LEN]
			mem64[stack + frame.stmt_len] = t0
			.lo_es:
			t0 = mem64[stack + frame.stmt_len]
			if p3 >=s t0 then
				goto .lo_er_fin
			end
			t0 = sapphire.SN_SIZE
			p4 = p3
			p4 *= t0
			t1 = mem64[p1 + sapphire.RG_STMTS]
			p4 += t1                    // Stmt*
			t0 = mem64[p4 + sapphire.SN_SRC_REG]
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			mem64[state + sapphire.ST_CUR_STMT_OFF] = p2
			t0 = smem32[p4 + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			t0:32 = mem32[p4 + sapphire.SN_KIND]
			if t0 == 0 then
				goto .lo_es_nx          // STMT_LABEL == 0
			end
			if t0 == sapphire.STMT_ANCHOR then
				goto .lo_es_nx
			end
			if t0 == sapphire.STMT_DATA then
				goto .lo_edat
			end
			if t0 == sapphire.STMT_FILL then
				goto .lo_efil
			end
			if t0 == sapphire.STMT_ALIGN then
				goto .lo_ealn
			end
			if t0 == sapphire.STMT_PADTO then
				goto .lo_epad
			end
			if t0 == sapphire.STMT_RESERVE then
				goto .lo_eres
			end
			// STMT_INSN
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				a0 = p4
				invoke a64_enc.encode_stmt
				p2 += 4
				goto .lo_es_nx
			end
			a0 = mem64[stack + frame.g_idx]
			a0 <<= 4
			t1 = mem64[stack + frame.x86_cache]
			a0 += t1
			a1:32 = mem8[a0 + 15]
			if a1:32 ~= 0 then
				if a1:32 <u 128 then
					p2 += a1
					invoke sys.out_bytes
					goto .lo_es_nx
				end
			end
			a0 = p4
			a1 = 1
			invoke x86_enc.encode_stmt
			p2 += r0
			goto .lo_es_nx

			.lo_edat:
			t0 = mem64[p4 + sapphire.SN_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[p4 + sapphire.SN_SCOPE]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			mem64[state + sapphire.ST_CUR_DOLLAR] = p2
			t0 = mem64[p4 + sapphire.SN_ARG1]
			mem64[stack + frame.d_width] = t0
			t0 = mem64[p4 + sapphire.SN_ARG2]
			mem64[stack + frame.d_items] = t0
			t0 = mem64[p4 + sapphire.SN_ARG3]
			mem64[stack + frame.d_cnt] = t0
			t0 = 0
			mem64[stack + frame.d_idx] = t0
			.lo_edl:
			t0 = mem64[stack + frame.d_idx]
			t1 = mem64[stack + frame.d_cnt]
			if t0 >=s t1 then
				goto .lo_es_nx
			end
			a1 = sapphire.DI_SIZE
			t0 *= a1
			t1 = mem64[stack + frame.d_items]
			t0 += t1                    // DataItem*
			mem64[stack + frame.d_item] = t0
			t1 = mem64[t0 + sapphire.DI_KIND]
			if t1 ~= 0 then
				a0 = mem64[t0 + sapphire.DI_PTR]
				a1 = mem64[t0 + sapphire.DI_LEN]
				p2 += a1
				invoke sys.out_bytes
				goto .lo_ed_nx
			end
			a0 = mem64[t0 + sapphire.DI_PTR]
			invoke expr.eval
			if a3 == 0 then
				goto .lo_ed_nx
			end
			t0 = mem64[state + sapphire.ST_EV_ROP]
			if t0 ~= 0 then
				a0 = mem64[p4 + sapphire.SN_FILE]
				t1 = mem64[stack + frame.d_item]
				a1 = mem64[t1 + sapphire.DI_LINE]
				addr.near @a2, .m_dat_rop
				invoke sys.diag_err
				goto .lo_ed_nx
			end
			t0 = mem64[state + sapphire.ST_EV_RSYM]
			if t0 <s 0 then
				goto .lo_ed_lit
			end
			// Data relocation: require width 4 or 8
			t1 = mem64[stack + frame.d_width]
			if t1 == 4 then
				a0 = mem64[state + sapphire.ST_ARCH]
				if a0 == sapphire.ARCH_AARCH64 then
					a1 = elf64_obj.R_AARCH64_ABS32
				else
					a1 = elf64_obj.R_X86_64_32
					a0 = mem64[stack + frame.object_bits]
					if a0 == 32 then
						a1 = elf64_obj.R_386_32
					end
				end
				a0 = p2
				a2 = t0
				a3 = mem64[state + sapphire.ST_EV_RADD]
				invoke core.emit_obj_reloc
				a0 = 0
				invoke sys.out_push_u32
				p2 += 4
				goto .lo_ed_nx
			end
			a0 = mem64[stack + frame.object_bits]
			if a0 == 32 then
				a0 = mem64[p4 + sapphire.SN_FILE]
				t1 = mem64[stack + frame.d_item]
				a1 = mem64[t1 + sapphire.DI_LINE]
				addr.near @a2, .m_dat_i386
				invoke sys.diag_err
				goto .lo_ed_nx
			end
			if t1 ~= 8 then
				a0 = mem64[p4 + sapphire.SN_FILE]
				t1 = mem64[stack + frame.d_item]
				a1 = mem64[t1 + sapphire.DI_LINE]
				addr.near @a2, .m_dat_rw
				invoke sys.diag_err
				goto .lo_ed_nx
			end
			a0 = mem64[state + sapphire.ST_ARCH]
			if a0 == sapphire.ARCH_AARCH64 then
				a1 = elf64_obj.R_AARCH64_ABS64
			else
				a1 = elf64_obj.R_X86_64_64
			end
			a0 = p2
			a2 = t0
			a3 = mem64[state + sapphire.ST_EV_RADD]
			invoke core.emit_obj_reloc
			a0 = 0
			invoke sys.out_push_u64
			p2 += 8
			goto .lo_ed_nx

			.lo_ed_lit:
			mem64[stack + frame.d_lo] = r0
			mem64[stack + frame.d_hi] = a1
			a0 := r0
			a2 = mem64[stack + frame.d_width]
			a2 <<= 3
			invoke sys.i128_fits_data_width
			if r0 == 0 then
				a0 = mem64[p4 + sapphire.SN_FILE]
				t1 = mem64[stack + frame.d_item]
				a1 = mem64[t1 + sapphire.DI_LINE]
				addr.near @a2, .m_lo_ovf
				invoke sys.diag_err
				goto .lo_ed_nx
			end
			a0 = mem64[stack + frame.d_lo]
			t0 = mem64[stack + frame.d_width]
			if t0 == 1 then
				invoke sys.out_push_byte
			else
				if t0 == 2 then
					invoke sys.out_push_u16
				else
					if t0 == 4 then
						invoke sys.out_push_u32
					else
						invoke sys.out_push_u64
					end
				end
			end
			t0 = mem64[stack + frame.d_width]
			p2 += t0
			.lo_ed_nx:
			t0 = mem64[stack + frame.d_idx]
			t0 += 1
			mem64[stack + frame.d_idx] = t0
			goto .lo_edl

			.lo_efil:
			t0 = mem64[p4 + sapphire.SN_ARG1]
			mem64[stack + frame.pad_n] = t0
			t1 = mem64[p1 + sapphire.RG_ATTRS]
			t1 &= 8
			if t1 == 0 then
				a0 = mem64[p4 + sapphire.SN_ARG2]
				a1 = t0
				invoke sys.out_fill
			end
			t0 = mem64[stack + frame.pad_n]
			p2 += t0
			goto .lo_es_nx

			.lo_ealn:
			t0 = mem64[p4 + sapphire.SN_ARG1]
			t1 = t0
			t1 -= 1
			t1 &= p2
			if t1 ~= 0 then
				t0 -= t1
				mem64[stack + frame.pad_n] = t0
				t1 = mem64[p1 + sapphire.RG_ATTRS]
				t1 &= 8
				if t1 == 0 then
					a0 = mem64[p4 + sapphire.SN_ARG2]
					if a0 == sapphire.ALIGN_FILL_NOP then
						a0 = t0
						a1:32 = mem16[p4 + sapphire.SN_BITS]
						invoke out_nop_pad
					else
						a1 = t0
						invoke sys.out_fill
					end
				end
				t0 = mem64[stack + frame.pad_n]
				p2 += t0
			end
			goto .lo_es_nx

			.lo_epad:
			t0 = mem64[p4 + sapphire.SN_ARG1]
			if p2 >u t0 then
				a0 = mem64[p4 + sapphire.SN_FILE]
				a1 = mem64[p4 + sapphire.SN_LINE]
				addr.near @a2, .m_lo_pad
				invoke sys.diag_err
				goto .lo_es_nx
			end
			t0 -= p2
			mem64[stack + frame.pad_n] = t0
			t1 = mem64[p1 + sapphire.RG_ATTRS]
			t1 &= 8
			if t1 == 0 then
				a0 = mem64[p4 + sapphire.SN_ARG2]
				a1 = t0
				invoke sys.out_fill
			end
			t0 = mem64[stack + frame.pad_n]
			p2 += t0
			goto .lo_es_nx

			.lo_eres:
			t0 = mem64[p4 + sapphire.SN_OFFSET]
			if p2 <s t0 then
				p2 = t0
			end
			t0 = mem64[p4 + sapphire.SN_ARG1]
			p2 += t0

			.lo_es_nx:
			a0 = p0                     // reg_idx
			a1 = p4                     // Stmt*
			a2 = mem64[state + sapphire.ST_CUR_STMT_OFF]
			a3 = p2                     // off_after
			invoke debug_info.record_obj_stmt
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			t0 = mem64[stack + frame.g_idx]
			t0 += 1
			mem64[stack + frame.g_idx] = t0
			p3 += 1
			goto .lo_es

			.lo_er_fin:
			// Save region payload (copy ST_OUT_BUF[0..len) into arena if non-nobits, else store cur_off)
			t0 = mem64[p1 + sapphire.RG_ATTRS]
			t0 &= 8
			if t0 ~= 0 then
				mem64[p1 + sapphire.RG_DATA_LEN] = p2
			else
				t1 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[p1 + sapphire.RG_DATA_LEN] = t1
				if t1 ~= 0 then
					a0 = t1
					invoke sys.alloc
					mem64[p1 + sapphire.RG_DATA_BUF] = r0
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					a2 = mem64[p1 + sapphire.RG_DATA_LEN]
					a3 = 0
					a4 = a2
					a4 >>= 3
					a4 <<= 3
					.lo_cp8:
					if a3 >=s a4 then
						goto .lo_cp
					end
					t0 = mem64[a1 + a3]
					mem64[r0 + a3] = t0
					a3 += 8
					goto .lo_cp8
					.lo_cp:
					if a3 >=s a2 then
						goto .lo_sym_sz
					end
					t0:32 = mem8[a1 + a3]
					mem8[r0 + a3] = t0:32
					a3 += 1
					goto .lo_cp
				end
			end

			.lo_sym_sz:
			// Compute per-symbol byte size within this region
			p3 = 0
			.lo_ss_i:
			t0 = mem64[stack + frame.stmt_len]
			if p3 >=s t0 then
				goto .lo_er_nx
			end
			t0 = sapphire.SN_SIZE
			p4 = p3
			p4 *= t0
			t1 = mem64[p1 + sapphire.RG_STMTS]
			p4 += t1
			t0:32 = mem32[p4 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_LABEL then
				goto .lo_ss_inx
			end
			a0 = mem64[p4 + sapphire.SN_ARG1]
			invoke core.sym_ptr
			mem64[stack + frame.ss_sym] = r0
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= 0 then
				goto .lo_ss_inx         // SYM_LABEL == 0
			end
			t0 = mem64[p4 + sapphire.SN_OFFSET]
			mem64[stack + frame.ss_off] = t0
			mem64[stack + frame.ss_next] = p2
			t0 = p3
			t0 += 1
			mem64[stack + frame.ss_j] = t0
			.lo_ss_j:
			t0 = mem64[stack + frame.ss_j]
			t1 = mem64[stack + frame.stmt_len]
			if t0 >=s t1 then
				goto .lo_ss_set
			end
			a1 = sapphire.SN_SIZE
			t0 *= a1
			t1 = mem64[p1 + sapphire.RG_STMTS]
			t0 += t1
			t1:32 = mem32[t0 + sapphire.SN_KIND]
			if t1 ~= sapphire.STMT_LABEL then
				goto .lo_ss_jnx
			end
			mem64[stack + frame.ss_st] = t0
			a0 = mem64[t0 + sapphire.SN_ARG1]
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= 0 then
				goto .lo_ss_jnx
			end
			t0 = mem64[stack + frame.ss_st]
			t0 = mem64[t0 + sapphire.SN_OFFSET]
			t1 = mem64[stack + frame.ss_off]
			if t0 <=u t1 then
				goto .lo_ss_jnx
			end
			mem64[stack + frame.ss_next] = t0
			goto .lo_ss_set
			.lo_ss_jnx:
			t0 = mem64[stack + frame.ss_j]
			t0 += 1
			mem64[stack + frame.ss_j] = t0
			goto .lo_ss_j
			.lo_ss_set:
			t0 = mem64[stack + frame.ss_next]
			t1 = mem64[stack + frame.ss_off]
			t0 -= t1
			a1 = mem64[stack + frame.ss_sym]
			mem64[a1 + sapphire.SM_SYM_SIZE] = t0
			.lo_ss_inx:
			p3 += 1
			goto .lo_ss_i

			.lo_er_nx:
			p0 += 1
			goto .lo_er

			.lo_after_emit:
			t0 = -1
			mem64[state + sapphire.ST_EMIT_REG] = t0

			// Evaluate remaining SYM_CONST (including exported constants)
			t0 = -1
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			p0 = 0
			p1 = mem64[state + sapphire.ST_SYM_LEN]
			.lo_cc:
			if p0 >=s p1 then
				goto .lo_asrt
			end
			a0 = p0
			invoke core.sym_ptr
			p2 = r0
			t0 = mem64[p2 + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_CONST then
				goto .lo_cc_nx
			end
			t0 = mem64[p2 + sapphire.SM_EVAL_ST]
			if t0 <s 0 then
				goto .lo_cc_nx
			end
			t1 = mem64[state + sapphire.ST_EVAL_GEN]
			t0 -= t1
			t0 -= 1
			if t0 <u 2 then
				goto .lo_cc_nx
			end
			t0 = mem64[state + sapphire.ST_GC_PRUNED]
			if t0 ~= 0 then
				t0 = mem64[p2 + sapphire.SM_MOD]
				if t0 ~= 0 then
					a0 := t0
					invoke core.mod_ptr
					t0 = mem64[r0 + sapphire.MOD_FLAGS]
					t0 &= sapphire.MODF_UNIT
					if t0 == 0 then
						t0 = mem64[p2 + sapphire.SM_OBJ_META]
						t0 &= 1
						if t0 == 0 then
							goto .lo_cc_nx
						end
					end
				end
			end
			a0 = mem64[p2 + sapphire.SM_REG_IDX]
			if a0 >=s 0 then
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 == 0 then
					goto .lo_cc_nx
				end
			end
			t0 = mem64[state + sapphire.ST_EVAL_GEN]
			t0 |= 1
			mem64[p2 + sapphire.SM_EVAL_ST] = t0
			t0 = mem64[p2 + sapphire.SM_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[p2 + sapphire.SM_PARENT]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = 1
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			a0 = mem64[p2 + sapphire.SM_ADDR]
			invoke expr.eval
			t0 = 0
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			if a3 == 0 then
				mem64[p2 + sapphire.SM_EVAL_ST] = t0
			else
				mem64[p2 + sapphire.SM_CACHE_LO] = r0
				mem64[p2 + sapphire.SM_CACHE_HI] = a1
				mem64[p2 + sapphire.SM_CACHE_FLG] = a2
				t0 = mem64[state + sapphire.ST_EVAL_GEN]
				t0 |= 2
				mem64[p2 + sapphire.SM_EVAL_ST] = t0
			end
			.lo_cc_nx:
			p0 += 1
			goto .lo_cc

			.lo_asrt:
			invoke core_decl.validate_asserts
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				goto .lo_fail
			end
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_OBJECT]
			if t0 == sapphire.OBJ_MACHO then
				invoke macho64_obj.write_object
			elseif t0 == sapphire.OBJ_COFF then
				invoke coff64_obj.write_object
			else
				invoke elf64_obj.write_object
			end
			goto .lo_ret

			.lo_fail_clr:
			t0 = -1
			mem64[state + sapphire.ST_EMIT_REG] = t0
			.lo_fail:
			r0 = 0
			.lo_ret:
		end
		ret
	end
.m_exp_unem: byte "exported symbol belongs to an unemitted region", 0
.m_exp_alias_ext: byte "cannot export an alias of an undefined external symbol", 0
.m_obj_mode: byte "instruction mode does not match the object target", 0
.m_obj_i386: byte "32-bit x86 object output requires --target win32_x86 or --target sysv_x86", 0
.m_dat_i386: byte "i386 address relocation requires 'dword'", 0
.m_dat_rop:  byte "relocation operator is not supported inside a data directive", 0
.m_dat_rw:   byte "relocatable symbol in data directive requires 'dword' or 'qword'", 0
.m_lo_conv:  byte "object layout did not converge", 0
.m_lo_ovf:   byte "data value out of range for directive width", 0
.m_lo_pad:   byte "'padto' overrun in region", 0

align 4
// next_match_id() -> ret0=unique match_id (1, 2, ...)
next_match_id:
	do
		let r0 @ abi.ret0
		r0 = mem64[state + sapphire.ST_NEXT_MID]
		r0 += 1
		mem64[state + sapphire.ST_NEXT_MID] = r0
		ret
	end

align 4
// record_match_case(arg0=RmcArgs*)
record_match_case:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let args @ abi.s0
		let reg @ abi.s1
		let new_cap @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			args = a0

			// Determine target: Region* if ST_ACT_REG >= 0, else State*
			a0 = mem64[state + sapphire.ST_ACT_REG]
			if a0 <s 0 then
				goto .mc_main_sink
			end
			invoke core.reg_ptr
			reg = r0
			t0 = mem64[reg + sapphire.RG_MCASE_LEN]
			t1 = mem64[reg + sapphire.RG_MCASE_CAP]
			if t0 >=s t1 then
				if t1 == 0 then
					new_cap = 32
				else
					new_cap = t1
					new_cap <<= 1
				end
				a0 = new_cap
				a0 <<= 6
				invoke sys.alloc
				a1 = mem64[reg + sapphire.RG_MCASES]
				a2 = mem64[reg + sapphire.RG_MCASE_LEN]
				a2 <<= 6
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				mem64[reg + sapphire.RG_MCASES] = r0
				mem64[reg + sapphire.RG_MCASE_CAP] = new_cap
			end
			t0 = mem64[reg + sapphire.RG_MCASE_LEN]
			a1 = t0
			a1 <<= 6
			t1 = mem64[reg + sapphire.RG_MCASES]
			a1 += t1
			t1 = mem64[reg + sapphire.RG_STMT_LEN]
			mem64[a1 + sapphire.MC_STMT_IDX] = t1
			t0 += 1
			mem64[reg + sapphire.RG_MCASE_LEN] = t0
			goto .mc_copy_fields

			.mc_main_sink:
			t0 = mem64[state + sapphire.ST_MCASE_LEN]
			t1 = mem64[state + sapphire.ST_MCASE_CAP]
			if t0 >=s t1 then
				if t1 == 0 then
					new_cap = 32
				else
					new_cap = t1
					new_cap <<= 1
				end
				a0 = new_cap
				a0 <<= 6
				invoke sys.alloc
				a1 = mem64[state + sapphire.ST_MCASES]
				a2 = mem64[state + sapphire.ST_MCASE_LEN]
				a2 <<= 6
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				mem64[state + sapphire.ST_MCASES] = r0
				mem64[state + sapphire.ST_MCASE_CAP] = new_cap
			end
			t0 = mem64[state + sapphire.ST_MCASE_LEN]
			a1 = t0
			a1 <<= 6
			t1 = mem64[state + sapphire.ST_MCASES]
			a1 += t1
			t1 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[a1 + sapphire.MC_STMT_IDX] = t1
			t0 += 1
			mem64[state + sapphire.ST_MCASE_LEN] = t0

			.mc_copy_fields:
			t0 = mem64[args + RMC_MID]
			mem64[a1 + sapphire.MC_MID] = t0
			t0 = mem64[args + RMC_MOD]
			mem64[a1 + sapphire.MC_MOD] = t0
			t0 = mem64[args + RMC_SCOPE]
			mem64[a1 + sapphire.MC_SCOPE] = t0
			t0 = mem64[args + RMC_IS_ZERO]
			mem64[a1 + sapphire.MC_IS_ZERO] = t0
			t0 = mem64[args + RMC_EXPR]
			mem64[a1 + sapphire.MC_EXPR] = t0
			t0 = mem64[args + RMC_LINE]
			mem64[a1 + sapphire.MC_LINE] = t0
			t0 = mem64[args + RMC_FILE]
			mem64[a1 + sapphire.MC_FILE] = t0
		end
		ret
	end

align 4
// validate_match_cases(): reject relocatable/label-dependent and duplicate case constants
validate_match_cases:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let a4 @ abi.arg4
		let a5 @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let len @ abi.s0
		let mcases @ abi.s1
		let vals_arr @ abi.s2
		let idx @ abi.s3
		let mc @ abi.s4

		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct r0, a3
		assert_distinct a1, a2
		assert_distinct a1, a3
		assert_distinct a2, a3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(val_lo: u64, val_hi: u64, cur_mid: u64, head_arr: u64, max_mid: u64), align 16
			len = mem64[state + sapphire.ST_MCASE_LEN]
			if len == 0 then
				goto .vmc_ret
			end
			mcases = mem64[state + sapphire.ST_MCASES]
			a0 = len
			a0 <<= 5                    // len * 32 bytes ({lo(0), hi(8), valid(16), prev(24)})
			invoke sys.alloc
			vals_arr = r0

			t0 = 0
			mem64[stack + frame.head_arr] = t0
			a1 = mem64[state + sapphire.ST_NEXT_MID]
			mem64[stack + frame.max_mid] = a1
			if a1 >s 0 then
				a0 = a1
				a0 += 1
				a0 <<= 3                // (max_mid + 1) * 8 bytes
				invoke sys.alloc
				mem64[stack + frame.head_arr] = r0
				a1 = mem64[stack + frame.max_mid]
				a2 = 0
				t0 = -1
				.vmc_init_head:
				if a2 <=s a1 then
					mem64[r0 + a2 * 8] = t0
					a2 += 1
					goto .vmc_init_head
				end
			end

			idx = 0
			.vmc_loop:
			if idx >=s len then
				goto .vmc_ret
			end
			mc = idx
			mc <<= 6
			mc += mcases
			t0 = mem64[mc + sapphire.MC_IS_ZERO]
			if t0 ~= 0 then
				t1 = 0
				mem64[stack + frame.val_lo] = t1
				mem64[stack + frame.val_hi] = t1
				goto .vmc_chk_dup
			end

			t0 = mem64[mc + sapphire.MC_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[mc + sapphire.MC_SCOPE]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[mc + sapphire.MC_FILE]
			mem64[state + sapphire.ST_CUR_FILE] = t0
			a0 = mem64[mc + sapphire.MC_STMT_IDX]
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			if a0 <s t0 then
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_SRC_REG]
				mem64[state + sapphire.ST_EVAL_REGION] = t0
				t0 = mem64[r0 + sapphire.SN_OFFSET]
				t1 = mem64[state + sapphire.ST_ORG]
				t1 += t0
			else
				t0 = -1
				mem64[state + sapphire.ST_EVAL_REGION] = t0
				t1 = mem64[state + sapphire.ST_ORG]
			end
			mem64[state + sapphire.ST_CUR_DOLLAR] = t1
			a0 = mem64[mc + sapphire.MC_EXPR]
			invoke expr.eval
			if a3 == 0 then
				goto .vmc_nx
			end
			t0 = a2
			t0 &= sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
			if t0 ~= 0 then
				a0 = mem64[mc + sapphire.MC_FILE]
				a1 = mem64[mc + sapphire.MC_LINE]
				addr.near @a2, .m_mc_reloc
				invoke sys.diag_err
				goto .vmc_nx
			end
			mem64[stack + frame.val_lo] = r0
			mem64[stack + frame.val_hi] = a1

			.vmc_chk_dup:
			t0 = mem64[mc + sapphire.MC_MID]
			mem64[stack + frame.cur_mid] = t0
			a1 = mem64[stack + frame.head_arr]
			if a1 ~= 0 then
				if t0 >=s 0 then
					t1 = mem64[stack + frame.max_mid]
					if t0 <=s t1 then
						a0 = mem64[a1 + t0 * 8] // j = head[cur_mid]
						.vmc_chain_loop:
						if a0 <s 0 then
							goto .vmc_store
						end
						t0 = a0
						t0 <<= 5
						t0 += vals_arr
						t1 = mem64[t0]          // vals[j].lo
						a2 = mem64[stack + frame.val_lo]
						if t1 == a2 then
							t1 = mem64[t0 + 8]  // vals[j].hi
							a2 = mem64[stack + frame.val_hi]
							if t1 == a2 then
								a0 = mem64[mc + sapphire.MC_FILE]
								a1 = mem64[mc + sapphire.MC_LINE]
								addr.near @a2, .m_mc_dup
								invoke sys.diag_err
								goto .vmc_nx
							end
						end
						a0 = mem64[t0 + 24]     // j = prev[j]
						goto .vmc_chain_loop
					end
				end
			end
			a0 = 0                      // fallback j = 0..idx-1 (unit test stubs with ST_NEXT_MID==0)
			.vmc_dup_loop:
			if a0 >=s idx then
				goto .vmc_store
			end
			t0 = a0
			t0 <<= 5
			t0 += vals_arr
			t1 = mem64[t0 + 16]         // valid[j]
			if t1 == 0 then
				goto .vmc_dup_nx
			end
			a1 = a0
			a1 <<= 6
			a1 += mcases
			t1 = mem64[a1 + sapphire.MC_MID]
			a2 = mem64[stack + frame.cur_mid]
			if t1 ~= a2 then
				goto .vmc_dup_nx
			end
			t1 = mem64[t0]              // vals[j].lo
			a2 = mem64[stack + frame.val_lo]
			if t1 ~= a2 then
				goto .vmc_dup_nx
			end
			t1 = mem64[t0 + 8]          // vals[j].hi
			a2 = mem64[stack + frame.val_hi]
			if t1 ~= a2 then
				goto .vmc_dup_nx
			end
			a0 = mem64[mc + sapphire.MC_FILE]
			a1 = mem64[mc + sapphire.MC_LINE]
			addr.near @a2, .m_mc_dup
			invoke sys.diag_err
			goto .vmc_nx
			.vmc_dup_nx:
			a0 += 1
			goto .vmc_dup_loop

			.vmc_store:
			t0 = idx
			t0 <<= 5
			t0 += vals_arr
			t1 = mem64[stack + frame.val_lo]
			mem64[t0] = t1
			t1 = mem64[stack + frame.val_hi]
			mem64[t0 + 8] = t1
			t1 = 1
			mem64[t0 + 16] = t1
			a1 = mem64[stack + frame.head_arr]
			if a1 ~= 0 then
				a2 = mem64[stack + frame.cur_mid]
				if a2 >=s 0 then
					t1 = mem64[stack + frame.max_mid]
					if a2 <=s t1 then
						t1 = mem64[a1 + a2 * 8]
						mem64[t0 + 24] = t1     // prev[idx] = head[cur_mid]
						mem64[a1 + a2 * 8] = idx
					end
				end
			end
			.vmc_nx:
			idx += 1
			goto .vmc_loop

			.vmc_ret:
			t0 = -1
			mem64[state + sapphire.ST_EVAL_REGION] = t0
		end
		ret
	end

.m_mc_reloc: byte "relocatable or label-dependent expression is not allowed as a 'match' case constant", 0
.m_mc_dup:   byte "duplicate case constant in 'match' block", 0

align 4
// out_cpu_features(arg0=mask) — append "asimd" / "sse2+avx2+fma3" / "none" to ST_OUT_BUF
out_cpu_features:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0
		let mask @ abi.s0
		let emitted @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			mask = a0
			emitted = 0
			if mask == 0 then
				addr.near @a0, .s_none
				invoke sys.out_cstr
				goto .ocf_ret
			end

			t0 = mask
			t0 &= sapphire.CPU_FEAT_ASIMD
			if t0 ~= 0 then
				addr.near @a0, core_decl.kf_asimd
				invoke sys.out_cstr
				emitted = 1
			end

			t0 = mask
			t0 &= sapphire.CPU_FEAT_SSE2
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0:32 = '+'
					invoke sys.out_push_byte
				end
				addr.near @a0, core_decl.kf_sse2
				invoke sys.out_cstr
				emitted = 1
			end

			t0 = mask
			t0 &= sapphire.CPU_FEAT_SSE41
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0:32 = '+'
					invoke sys.out_push_byte
				end
				addr.near @a0, core_decl.kf_sse41
				invoke sys.out_cstr
				emitted = 1
			end

			t0 = mask
			t0 &= sapphire.CPU_FEAT_AVX
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0:32 = '+'
					invoke sys.out_push_byte
				end
				addr.near @a0, core_decl.kf_avx
				invoke sys.out_cstr
				emitted = 1
			end

			t0 = mask
			t0 &= sapphire.CPU_FEAT_AVX2
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0:32 = '+'
					invoke sys.out_push_byte
				end
				addr.near @a0, core_decl.kf_avx2
				invoke sys.out_cstr
				emitted = 1
			end

			t0 = mask
			t0 &= sapphire.CPU_FEAT_FMA3
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0:32 = '+'
					invoke sys.out_push_byte
				end
				addr.near @a0, core_decl.kf_fma3
				invoke sys.out_cstr
				emitted = 1
			end

			t0 = mask
			t0 &= sapphire.CPU_FEAT_SHANI
			if t0 ~= 0 then
				if emitted ~= 0 then
					a0:32 = '+'
					invoke sys.out_push_byte
				end
				addr.near @a0, core_decl.kf_shani
				invoke sys.out_cstr
			end
			.ocf_ret:
		end
		ret
	end
.s_none: byte "none", 0

align 4
// write_map_file(arg0=map_path) -> ret0=0 on success, -1 on error
write_map_file:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let p0 @ abi.s0
		let p1 @ abi.s1
		let p2 @ abi.s2
		let p3 @ abi.s3
		let p4 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(map_path: u64, bin_len: u64, c_code: u64, c_data: u64, c_fill: u64, c_align: u64, c_padto: u64, any_pin: u64, pin_rec: u64, pin_reg: u64, mod_idx: u64, mod_len: u64, reg_idx: u64, reg_len: u64, mbytes: u64), align 16
			mem64[stack + frame.map_path] = a0
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.bin_len] = t0
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0   // reuse ST_OUT_BUF for map text

			// Accumulate breakdown: c_code, c_data, c_fill, c_align, c_padto
			mem64[stack + frame.c_code] = t0
			mem64[stack + frame.c_data] = t0
			mem64[stack + frame.c_fill] = t0
			mem64[stack + frame.c_align] = t0
			mem64[stack + frame.c_padto] = t0
			p0 = 0
			p1 = mem64[state + sapphire.ST_STMT_LEN]
			.wm_cnt:
			if p0 >=s p1 then
				goto .wm_hdr
			end
			a0 = p0
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			t1 = mem64[r0 + sapphire.SN_SIZE_B]
			if t0 == sapphire.STMT_FRAG then
				t0 = sapphire.STMT_INSN
			end
			if t0 == sapphire.STMT_INSN then
				a1 = mem64[stack + frame.c_code]
				a1 += t1
				mem64[stack + frame.c_code] = a1
			else
				if t0 == sapphire.STMT_DATA then
					a1 = mem64[stack + frame.c_data]
					a1 += t1
					mem64[stack + frame.c_data] = a1
				else
					if t0 == sapphire.STMT_FILL then
						a1 = mem64[stack + frame.c_fill]
						a1 += t1
						mem64[stack + frame.c_fill] = a1
					else
						if t0 == sapphire.STMT_ALIGN then
							a1 = mem64[stack + frame.c_align]
							a1 += t1
							mem64[stack + frame.c_align] = a1
						else
							if t0 == sapphire.STMT_PADTO then
								a1 = mem64[stack + frame.c_padto]
								a1 += t1
								mem64[stack + frame.c_padto] = a1
							end
						end
					end
				end
			end
			p0 += 1
			goto .wm_cnt

			.wm_hdr:
			addr.near @a0, .wm_s_hdr
			invoke sys.out_cstr
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				addr.near @a0, .wm_s_a64
			else
				addr.near @a0, .wm_s_x86
			end
			invoke sys.out_cstr
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 ~= 0 then
				addr.near @a0, .wm_s_abi
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_ABI_NAME]
				invoke sys.out_cstr
				a0:32 = '\n'
				invoke sys.out_push_byte
				// Emit active pins line if any pin is bound for ST_ABI
				p0 = mem64[state + sapphire.ST_PIN_LEN]
				if p0 ~= 0 then
					t0 = 0
					mem64[stack + frame.any_pin] = t0
					p1 = 0
					.wm_pin_lp:
					if p1 >=s p0 then
						goto .wm_pin_end
					end
					a0 = core_abi.PIN_SIZE
					a0 *= p1
					t0 = mem64[state + sapphire.ST_PINS]
					a0 += t0
					mem64[stack + frame.pin_rec] = a0
					invoke core_abi.pin_active_reg
					if r0 >=s 0 then
						mem64[stack + frame.pin_reg] = r0
						t0 = mem64[stack + frame.any_pin]
						if t0 == 0 then
							addr.near @a0, .wm_s_pins
						else
							addr.near @a0, .wm_s_cmsp
						end
						invoke sys.out_cstr
						t0 = mem64[stack + frame.pin_rec]
						a0 = mem64[t0 + core_abi.PIN_NAME]
						invoke sys.out_cstr
						a0:32 = '='
						invoke sys.out_push_byte
						a0 = mem64[state + sapphire.ST_ABI]
						a1 = mem64[stack + frame.pin_reg]
						invoke core_abi.abi_phys_reg_name
						a0 := r0
						invoke sys.out_cstr
						t0 = 1
						mem64[stack + frame.any_pin] = t0
					end
					p1 += 1
					goto .wm_pin_lp
					.wm_pin_end:
					t0 = mem64[stack + frame.any_pin]
					if t0 ~= 0 then
						a0:32 = '\n'
						invoke sys.out_push_byte
					end
				end
			end
			t0 = mem64[state + sapphire.ST_GPU]
			if t0 ~= 0 then
				addr.near @a0, .wm_s_gpu
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_GPU_NAME]
				invoke sys.out_cstr
				a0:32 = '\n'
				invoke sys.out_push_byte
			end
			addr.near @a0, .wm_s_org
			invoke sys.out_cstr
			a0 = mem64[state + sapphire.ST_ORG]
			a1 = 16
			invoke sys.out_hex_pad
			addr.near @a0, .wm_s_req
			invoke sys.out_cstr

			// Aggregate requires across all emitted regions
			p0 = 0
			p1 = 0                      // emitted_feats
			p2 = mem64[state + sapphire.ST_REG_LEN]
			.wm_rf_lp:
			if p0 >=s p2 then
				goto .wm_rf_done
			end
			a0 = p0
			invoke core.reg_ptr
			t0 = mem64[r0 + sapphire.RG_EMITTED]
			if t0 ~= 0 then
				t1 = mem64[r0 + sapphire.RG_REQS]
				p1 |= t1
			end
			p0 += 1
			goto .wm_rf_lp
			.wm_rf_done:
			a0 = p1
			invoke out_cpu_features

			addr.near @a0, .wm_s_tot
			invoke sys.out_cstr
			a0 = mem64[stack + frame.bin_len]
			invoke sys.out_dec
			addr.near @a0, .wm_s_acc
			invoke sys.out_cstr
			a0 = mem64[stack + frame.c_code]
			t0 = mem64[stack + frame.c_data]
			a0 += t0
			t0 = mem64[stack + frame.c_fill]
			a0 += t0
			t0 = mem64[stack + frame.c_align]
			a0 += t0
			t0 = mem64[stack + frame.c_padto]
			a0 += t0
			invoke sys.out_dec
			addr.near @a0, .wm_s_bk1
			invoke sys.out_cstr
			a0 = mem64[stack + frame.c_code]
			invoke sys.out_dec
			addr.near @a0, .wm_s_bk2
			invoke sys.out_cstr
			a0 = mem64[stack + frame.c_data]
			invoke sys.out_dec
			addr.near @a0, .wm_s_bk3
			invoke sys.out_cstr
			a0 = mem64[stack + frame.c_fill]
			invoke sys.out_dec
			addr.near @a0, .wm_s_bk4
			invoke sys.out_cstr
			a0 = mem64[stack + frame.c_align]
			invoke sys.out_dec
			addr.near @a0, .wm_s_bk5
			invoke sys.out_cstr
			a0 = mem64[stack + frame.c_padto]
			invoke sys.out_dec

			t0 = mem64[state + sapphire.ST_GC_ENABLED]
			if t0 ~= 1 then
				t0 = mem64[state + sapphire.ST_GC_KEPT]
				t1 = mem64[state + sapphire.ST_GC_PRUNED]
				t0 |= t1
			end
			if t0 ~= 0 then
				addr.near @a0, .wm_s_gc1
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_GC_KEPT]
				invoke sys.out_dec
				a0:32 = '/'
				invoke sys.out_push_byte
				a0 = mem64[state + sapphire.ST_GC_KEPT]
				t0 = mem64[state + sapphire.ST_GC_PRUNED]
				a0 += t0
				invoke sys.out_dec
				addr.near @a0, .wm_s_gc2
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_GC_PRUNED]
				invoke sys.out_dec
				addr.near @a0, .wm_s_gc3
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_GC_STMTS_RM]
				invoke sys.out_dec
				addr.near @a0, .wm_s_gc4
				invoke sys.out_cstr
			end

			// ## Modules & Regions
			addr.near @a0, .wm_s_mods
			invoke sys.out_cstr
			t0 = 0
			mem64[stack + frame.mod_idx] = t0
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			mem64[stack + frame.mod_len] = t0
			.wm_mod_lp:
			p0 = mem64[stack + frame.mod_idx]
			t0 = mem64[stack + frame.mod_len]
			if p0 >=s t0 then
				goto .wm_syms
			end
			// Sum bytes for mod p0
			p1 = 0                      // mbytes
			p2 = 0
			p3 = mem64[state + sapphire.ST_STMT_LEN]
			.wm_mb_lp:
			if p2 >=s p3 then
				goto .wm_mb_done
			end
			a0 = p2
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_MOD]
			if t0 == p0 then
				t1 = mem64[r0 + sapphire.SN_SIZE_B]
				p1 += t1
			end
			p2 += 1
			goto .wm_mb_lp
			.wm_mb_done:
			mem64[stack + frame.mbytes] = p1
			addr.near @a0, .wm_s_mod
			invoke sys.out_cstr
			a0 = p0
			invoke core.mod_ptr
			p4 = r0
			a0 = mem64[p4 + sapphire.MOD_NAME]
			invoke sys.out_cstr
			addr.near @a0, .wm_s_sp2
			invoke sys.out_cstr
			a0 = mem64[stack + frame.mbytes]
			invoke sys.out_dec
			addr.near @a0, .wm_s_bop
			invoke sys.out_cstr
			a0 = mem64[p4 + sapphire.MOD_PATH]
			invoke debug_info.map_path
			a0 := r0
			invoke sys.out_cstr
			addr.near @a0, .wm_s_cln
			invoke sys.out_cstr

			// Regions belonging to mod p0
			t0 = 0
			mem64[stack + frame.reg_idx] = t0
			t0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.reg_len] = t0
			.wm_reg_lp:
			p1 = mem64[stack + frame.reg_idx]
			t0 = mem64[stack + frame.reg_len]
			if p1 >=s t0 then
				goto .wm_mod_nx
			end
			a0 = p1
			invoke core.reg_ptr
			p4 = r0
			t0 = mem64[p4 + sapphire.RG_MOD]
			if t0 ~= p0 then
				goto .wm_reg_nx
			end
			// Sum bytes for region p1 (address-only regions use their reservation cursor).
			t0 = mem64[p4 + sapphire.RG_ATTRS]
			t0 &= sapphire.REG_ATTR_ADDRESS
			if t0 ~= 0 then
				p2 = mem64[p4 + sapphire.RG_DATA_LEN]
			else
				p2 = 0
				p3 = 0
				.wm_rb_lp:
				t0 = mem64[state + sapphire.ST_STMT_LEN]
				if p3 >=s t0 then
					goto .wm_rb_done
				end
				a0 = p3
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_SRC_REG]
				if t0 == p1 then
					t1 = mem64[r0 + sapphire.SN_SIZE_B]
					p2 += t1
				end
				p3 += 1
				goto .wm_rb_lp
			end
			.wm_rb_done:
			mem64[stack + frame.mbytes] = p2
			addr.near @a0, .wm_s_reg
			invoke sys.out_cstr
			a0 = mem64[p4 + sapphire.RG_NAME]
			invoke sys.out_cstr
			addr.near @a0, .wm_s_sp2
			invoke sys.out_cstr
			a0 = mem64[stack + frame.mbytes]
			invoke sys.out_dec
			t0 = mem64[p4 + sapphire.RG_ATTRS]
			t0 &= sapphire.REG_ATTR_ADDRESS
			if t0 ~= 0 then
				addr.near @a0, .wm_s_address
			else
				t1 = mem64[p4 + sapphire.RG_EMITTED]
				if t1 ~= 0 then
					addr.near @a0, .wm_s_em
				else
					addr.near @a0, .wm_s_unem
				end
			end
			invoke sys.out_cstr
			p3 = mem64[p4 + sapphire.RG_REQS]
			if p3 ~= 0 then
				addr.near @a0, .wm_s_rreq
				invoke sys.out_cstr
				a0 = p3
				invoke out_cpu_features
			end
			a0:32 = '\n'
			invoke sys.out_push_byte
			.wm_reg_nx:
			p1 += 1
			mem64[stack + frame.reg_idx] = p1
			goto .wm_reg_lp
			.wm_mod_nx:
			p0 += 1
			mem64[stack + frame.mod_idx] = p0
			goto .wm_mod_lp

			.wm_syms:
			addr.near @a0, .wm_s_syms
			invoke sys.out_cstr
			p0 = 0
			p1 = mem64[state + sapphire.ST_SYM_LEN]
			.wm_sym_lp:
			if p0 >=s p1 then
				goto .wm_write
			end
			a0 = p0
			invoke core.sym_ptr
			p2 = r0
			t0 = mem64[p2 + sapphire.SM_KIND]
			if t0 == sapphire.SYM_ALIAS then
				a0 = p0
				invoke core.resolve_alias_sym
				if r0 <s 0 then
					goto .wm_sym_nx
				end
				a0 := r0
				invoke core.sym_ptr
				p3 = r0
				t0 = mem64[p3 + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_LABEL then
					goto .wm_sym_nx
				end
			else
				if t0 ~= sapphire.SYM_LABEL then
					goto .wm_sym_nx
				end
				p3 = p2
			end
			t0 = mem64[p3 + sapphire.SM_ADDR_DEF]
			if t0 == 0 then
				goto .wm_sym_nx
			end
			addr.near @a0, .wm_s_0x
			invoke sys.out_cstr
			a0 = mem64[p3 + sapphire.SM_ADDR]
			a1 = 16
			invoke sys.out_hex_pad
			addr.near @a0, .wm_s_sp2
			invoke sys.out_cstr
			a0 = mem64[p2 + sapphire.SM_MOD]
			invoke core.mod_ptr
			a0 = mem64[r0 + sapphire.MOD_NAME]
			invoke sys.out_cstr
			a0:32 = '.'
			invoke sys.out_push_byte
			a0 = mem64[p2 + sapphire.SM_NAME]
			invoke sys.out_cstr
			a0:32 = '\n'
			invoke sys.out_push_byte
			.wm_sym_nx:
			p0 += 1
			goto .wm_sym_lp

			.wm_write:
			a0 = mem64[stack + frame.map_path]
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_file
		end
		ret
	end

.wm_s_hdr:     byte "# Sapphire Binary Map\narch:       ", 0
.wm_s_a64:     byte "aarch64\n", 0
.wm_s_x86:     byte "x86\n", 0
.wm_s_abi:     byte "abi:        ", 0
.wm_s_pins:    byte "pins:       ", 0
.wm_s_cmsp:    byte ", ", 0
.wm_s_gpu:     byte "gpu:        ", 0
.wm_s_org:     byte "org:        0x", 0
.wm_s_req:     byte "\nrequires:   ", 0
.wm_s_tot:     byte "\ntotal:      ", 0
.wm_s_acc:     byte " bytes (accounted: ", 0
.wm_s_bk1:     byte " bytes)\nbreakdown:  code=", 0
.wm_s_bk2:     byte "  data=", 0
.wm_s_bk3:     byte "  fill=", 0
.wm_s_bk4:     byte "  align-pad=", 0
.wm_s_bk5:     byte "  padto-pad=", 0
.wm_s_gc1:     byte "\ngc:         kept ", 0
.wm_s_gc2:     byte " imported routines, pruned ", 0
.wm_s_gc3:     byte " (", 0
.wm_s_gc4:     byte " stmts)", 0
.wm_s_mods:    byte "\n\n## Modules & Regions\n", 0
.wm_s_mod:     byte "module ", 0
.wm_s_sp2:     byte "  ", 0
.wm_s_bop:     byte " bytes  (", 0
.wm_s_cln:     byte ")\n", 0
.wm_s_reg:     byte "  region ", 0
.wm_s_em:      byte " bytes  [emitted]", 0
.wm_s_unem:    byte " bytes  [unemitted]", 0
.wm_s_address: byte " bytes  [address-only]", 0
.wm_s_rreq:    byte "  requires=", 0
.wm_s_syms:    byte "\n## Symbols\n", 0
.wm_s_0x:      byte "0x", 0

align 4
// ---- Makefile Dependency File (`--depfile <file>`) ----
// out_dep_escaped(arg0=cstr) — emits path with Make-special characters escaped
out_dep_escaped:
	do
		let a0 @ abi.arg0
		let ptr @ abi.s0
		let cur_c @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			ptr = a0
			.ode_lp:
			cur_c:32 = mem8[ptr]
			if cur_c:32 == 0 then
				goto .ode_ret
			end
			ptr += 1
			if cur_c:32 == ' ' then
				a0:32 = '\\'
				invoke sys.out_push_byte
				a0:32 = cur_c:32
				invoke sys.out_push_byte
				goto .ode_lp
			end
			if cur_c:32 == '#' then
				a0:32 = '\\'
				invoke sys.out_push_byte
				a0:32 = cur_c:32
				invoke sys.out_push_byte
				goto .ode_lp
			end
			if cur_c:32 == '$' then
				a0:32 = '$'
				invoke sys.out_push_byte
				a0:32 = '$'
				invoke sys.out_push_byte
				goto .ode_lp
			end
			a0:32 = cur_c:32
			invoke sys.out_push_byte
			goto .ode_lp
			.ode_ret:
		end
		ret
	end

align 4
// write_depfile(arg0=dep_path, arg1=out_path) -> ret0=0 on success, -1 on error
write_depfile:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let t0 @ abi.t0
		let dep_path @ abi.s0
		let dep_list @ abi.s1
		let dep_len @ abi.s2
		let idx @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dep_path = a0
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0   // reuse ST_OUT_BUF for depfile text

			// Emit "<out_path>:"
			a0 = a1
			invoke out_dep_escaped
			a0:32 = ':'
			invoke sys.out_push_byte

			// Emit " <dep>" for each recorded input file
			dep_list = mem64[state + sapphire.ST_DEP_LIST]
			dep_len = mem64[state + sapphire.ST_DEP_LEN]
			idx = 0
			.wd_lp1:
			if idx >=s dep_len then
				goto .wd_nl1
			end
			a0:32 = ' '
			invoke sys.out_push_byte
			a0 = mem64[dep_list + idx * 8]
			invoke out_dep_escaped
			idx += 1
			goto .wd_lp1
			.wd_nl1:
			a0:32 = '\n'
			invoke sys.out_push_byte

			// Emit empty phony rules "<dep>:\n" (like gcc -MP) so deleted/renamed deps don't break make
			idx = 0
			.wd_lp2:
			if idx >=s dep_len then
				goto .wd_write
			end
			a0 = mem64[dep_list + idx * 8]
			invoke out_dep_escaped
			a0:32 = ':'
			invoke sys.out_push_byte
			a0:32 = '\n'
			invoke sys.out_push_byte
			idx += 1
			goto .wd_lp2

			.wd_write:
			a0 = dep_path
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_file
		end
		ret
	end

align 4
// ---- Expanded Assembly Listing (`--list <file>`) ----
// out_origin(arg0=mod_idx, arg1=reg_idx) — emits "<mod>" or "<mod>.<reg>"
out_origin:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let r0 @ abi.ret0
		let reg_idx @ abi.s0

		frame save abi.lr, abi.s0, align 16
			reg_idx = a1
			invoke core.mod_ptr
			a0 = mem64[r0 + sapphire.MOD_NAME]
			invoke sys.out_cstr
			if reg_idx >=s 0 then
				a0:32 = '.'
				invoke sys.out_push_byte
				a0 = reg_idx
				invoke core.reg_ptr
				a0 = mem64[r0 + sapphire.RG_NAME]
				invoke sys.out_cstr
			end
		end
		ret
	end

align 4
// out_src_line(arg0=mod_idx, arg1=line_num, arg2=file_path, arg3=cache_ptr_or_null)
// Emits "; <file>:<line> | <src>\n" if found.
// Optional 24-byte cache {src_base, line_num, byte_ptr} avoids O(lines^2) rescans.
out_src_line:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let line_num @ abi.s0
		let file_path @ abi.s1
		let src_ptr @ abi.s2
		let line_len @ abi.s3
		let cache_ptr @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			line_num = a1
			file_path = a2
			cache_ptr = a3
			if line_num <=s 0 then
				goto .osl_ret
			end
			if a0 <s 0 then
				goto .osl_ret
			end
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if a0 >=s t0 then
				goto .osl_ret
			end
			invoke core.mod_ptr
			line_len = mem64[r0 + sapphire.MOD_SRC] // holds src_base until .osl_found
			if line_len == 0 then
				goto .osl_ret
			end
			// Resume from cached (src_base, line, ptr) when scanning forward in same buffer
			src_ptr = line_len
			t0 = 1
			if cache_ptr ~= 0 then
				t1 = mem64[cache_ptr]
				if t1 == line_len then
					t1 = mem64[cache_ptr + 8]
					if t1 >s 0 then
						if t1 <=s line_num then
							t0 = t1
							src_ptr = mem64[cache_ptr + 16]
						end
					end
				end
			end
			.osl_find:
			if t0 == line_num then
				goto .osl_found
			end
			t1:32 = mem8[src_ptr]
			if t1:32 == 0 then
				goto .osl_ret
			end
			src_ptr += 1
			if t1:32 == '\n' then
				t0 += 1
			end
			goto .osl_find
			.osl_found:
			if cache_ptr ~= 0 then
				mem64[cache_ptr] = line_len
				mem64[cache_ptr + 8] = line_num
				mem64[cache_ptr + 16] = src_ptr
			end
			// Measure line length up to \r, \n, or NUL (cap 255)
			line_len = 0
			.osl_len:
			if line_len >=s 255 then
				goto .osl_emit
			end
			t1:32 = mem8[src_ptr + line_len]
			if t1:32 == 0 then
				goto .osl_emit
			end
			if t1:32 == '\n' then
				goto .osl_emit
			end
			if t1:32 == '\r' then
				goto .osl_emit
			end
			line_len += 1
			goto .osl_len
			.osl_emit:
			addr.near @a0, .osl_pfx
			invoke sys.out_cstr
			a0 = file_path
			invoke debug_info.map_path
			a0 := r0
			invoke sys.out_cstr
			a0:32 = ':'
			invoke sys.out_push_byte
			a0 = line_num
			invoke sys.out_dec
			addr.near @a0, .osl_bar
			invoke sys.out_cstr
			a0 = src_ptr
			a1 = line_len
			invoke sys.out_bytes
			a0:32 = '\n'
			invoke sys.out_push_byte
			.osl_ret:
		end
		ret
	end
.osl_pfx: byte "; ", 0
.osl_bar: byte " | ", 0
s_fcov_file: byte "<fuzz-cov>", 0
s_fcov_prev: byte "__fuzz_cov_prev", 0
s_fcov_map:  byte "__fuzz_cov_map", 0
s_fcov_prev_raw:
	byte "align 8", 10
	byte "__fuzz_cov_prev:", 10
	byte "qword 0", 10
s_fcov_prev_raw_end:
assert s_fcov_prev_raw_end - s_fcov_prev_raw == 33
s_fcov_map_raw:
	byte "align 8", 10
	byte "__fuzz_cov_map:", 10
	byte "fill 65536, 0", 10
s_fcov_map_raw_end:
assert s_fcov_map_raw_end - s_fcov_map_raw == 38
s_fcov_prev_reg:
	byte "region __fuzz_cov_prev_sec, align=8, nobits", 10
	byte "__fuzz_cov_prev:", 10
	byte "reserve u64", 10
	byte "end", 10
s_fcov_prev_reg_end:
assert s_fcov_prev_reg_end - s_fcov_prev_reg == 77
s_fcov_map_reg:
	byte "region __fuzz_cov_map_sec, align=8, nobits", 10
	byte "__fuzz_cov_map:", 10
	byte "reserve u8[65536]", 10
	byte "end", 10
s_fcov_map_reg_end:
assert s_fcov_map_reg_end - s_fcov_map_reg == 81

align 4
// out_pad_to(arg0=col_start_out_len, arg1=target_width)
out_pad_to:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let t0 @ abi.t0

		frame save abi.lr, align 16
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			t0 -= a0
			if t0 <s a1 then
				a1 -= t0
				a0:32 = ' '
				invoke sys.out_fill
			end
		end
		ret
	end

align 4
// out_nop_pad(arg0=n_bytes, arg1=bits) — emit canonical multi-byte NOPs (x86 32/64-bit), 0x90 (x86 16-bit), or 4-byte `nop` words (AArch64)
out_nop_pad:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let rem @ abi.s0, chunk @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			rem = a0
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				// Pad to 4-byte alignment first if needed, then emit aligned 4-byte `nop` words
				t1 = rem
				t1 &= 3
				if t1 ~= 0 then
					a0 = 0
					a1 = t1
					invoke sys.out_fill
					rem -= t1
				end
				while rem >=u 4 do
					movi @a0, 0xd503201f
					invoke sys.out_push_u32
					rem -= 4
				end
				goto .ret
			end
			// x86 16-bit mode: SIB-based 0F 1F NOPs are invalid in 16-bit addressing; use 0x90
			if a1 == 16 then
				a0 = 0x90
				a1 = rem
				invoke sys.out_fill
				goto .ret
			end
			// x86 32/64-bit: emit 9-byte NOPs while rem >= 9, then exact 1..8-byte NOP
			while rem ~= 0 do
				chunk = rem
				if chunk >u 9 then
					chunk = 9
				end
				addr.near @t0, .x64_nop_offs
				t1 = mem8[t0 + chunk]
				addr.near @a0, .x64_nop_bytes
				a0 += t1
				a1 = chunk
				invoke sys.out_bytes
				rem -= chunk
			end
			.ret:
		end
		ret
	end
// Canonical Intel/AMD x86-64 1..9-byte NOP table: len k at offset k*(k-1)/2
.x64_nop_bytes:
	byte 0x90
	byte 0x66, 0x90
	byte 0x0f, 0x1f, 0x00
	byte 0x0f, 0x1f, 0x40, 0x00
	byte 0x0f, 0x1f, 0x44, 0x00, 0x00
	byte 0x66, 0x0f, 0x1f, 0x44, 0x00, 0x00
	byte 0x0f, 0x1f, 0x80, 0x00, 0x00, 0x00, 0x00
	byte 0x0f, 0x1f, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x66, 0x0f, 0x1f, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00
align 8
.x64_nop_offs:
	byte 0, 0, 1, 3, 6, 10, 15, 21, 28, 36

align 4
// emit_stmt(arg0=Stmt*, arg1=data_buf, arg2=data_len, arg3=base_org)
emit_stmt:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let stmt @ abi.s0
		let data_buf @ abi.s1
		let off @ abi.s2
		let sz @ abi.s3
		let col_start @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(data_len: u64, base_org: u64), align 16
			stmt = a0
			data_buf = a1
			mem64[stack + frame.data_len] = a2
			mem64[stack + frame.base_org] = a3

			t0:32 = mem16[stmt + sapphire.SN_SUGAR]
			if t0 == 0 then
				goto .weo_ret
			end
			t0:32 = mem32[stmt + sapphire.SN_KIND]
			if t0 == 0 then
				addr.near @a0, .we_lpfx
				invoke sys.out_cstr
				a0 = mem64[stmt + sapphire.SN_ARG1]
				invoke sys.out_dec
				addr.near @a0, .we_lsfx
				invoke sys.out_cstr
				goto .weo_ret
			end
			if t0 ~= sapphire.STMT_INSN then
				goto .weo_ret
			end
			sz = mem64[stmt + sapphire.SN_SIZE_B]
			if sz == 0 then
				goto .weo_ret
			end
			if data_buf == 0 then
				goto .weo_ret
			end
			off = mem64[stmt + sapphire.SN_OFFSET]
			t0 = off
			t0 += sz
			t1 = mem64[stack + frame.data_len]
			if t0 >u t1 then
				goto .weo_ret
			end
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				if sz ~= 4 then
					goto .weo_ret
				end
			end

			a0:32 = '\t'
			invoke sys.out_push_byte
			col_start = mem64[state + sapphire.ST_OUT_LEN]
			t0 = mem64[stack + frame.base_org]
			t0 += off                   // addr
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				a0:32 = mem32[data_buf + off]
				a1 = t0
				invoke a64_dis.disasm_one
			else
				a0 = data_buf
				a0 += off
				a1 = sz
				a2 = t0
				a3:32 = mem16[stmt + sapphire.SN_BITS]
				invoke x86_dis.disasm_one
			end

			a0 = col_start
			a1 = 28
			invoke out_pad_to
			addr.near @a0, .we_cmt
			invoke sys.out_cstr
			a0 = mem64[stmt + sapphire.SN_FILE]
			if a0 == 0 then
				addr.near @a0, .we_mem
			else
				invoke debug_info.map_path
				a0 := r0
			end
			invoke sys.out_cstr
			a0:32 = ':'
			invoke sys.out_push_byte
			a0 = mem64[stmt + sapphire.SN_LINE]
			invoke sys.out_dec
			a0:32 = '\n'
			invoke sys.out_push_byte
			.weo_ret:
		end
		ret
	end
.we_cmt:  byte " // ", 0
.we_mem:  byte "<mem>", 0
.we_lpfx: byte ".L", 0
.we_lsfx: byte ":\n", 0

align 4
// write_expand_stdout()
// Prints all sugar/mechanical expanded labels & concrete instructions to stdout.
write_expand_stdout:
	do
		let a0 @ abi.arg0
		a0 = 0
		tail_invoke write_expand_to
	end

align 4
// write_expand_to(arg0=out_path_or_0) -> ret0=0 on success, non-zero on write error
// Prints all sugar/mechanical expanded labels & concrete instructions to out_path (or stdout if 0 or "-").
// Supports both flat binary (`bin`) and relocatable object (`obj`) modes.
// Preserves ST_OUT_BUF bytes & ST_OUT_LEN.
write_expand_to:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let p0 @ abi.s0
		let p1 @ abi.s1
		let p2 @ abi.s2
		let p3 @ abi.s3
		let p4 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bin_copy: u64, bin_len: u64, reg_rec: u64, reg_stmts: u64, reg_slen: u64, out_path: u64, ret_val: u64), align 16
			mem64[stack + frame.out_path] = a0
			p0 = mem64[state + sapphire.ST_OUT_BUF]
			p1 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.bin_len] = p1

			// Snapshot binary bytes into arena before reusing ST_OUT_BUF for stdout text
			a0 = p1
			invoke sys.alloc
			mem64[stack + frame.bin_copy] = r0
			a1 = p0
			a2 = p1
			a3 = r0
			while a2 >=u 8 do
				t0 = mem64[a1]
				mem64[a3] = t0
				a1 += 8
				a3 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0:32 = mem8[a1]
				mem8[a3] = t0:32
				a1 += 1
				a3 += 1
				a2 -= 1
			end
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 == sapphire.FMT_OBJECT then
				goto .we_obj
			end

			// Flat binary mode: walk ST_STMTS[0..ST_STMT_LEN)
			p2 = 0
			p3 = mem64[state + sapphire.ST_STMT_LEN]
			.we_lp:
			if p2 >=s p3 then
				goto .we_flush
			end
			a0 = p2
			invoke core.stmt_ptr
			a0 := r0
			a1 = mem64[stack + frame.bin_copy]
			a2 = mem64[stack + frame.bin_len]
			a3 = mem64[state + sapphire.ST_ORG]
			invoke emit_stmt
			p2 += 1
			goto .we_lp

			// ELF64 object mode: walk each emitted region's RG_STMTS[0..RG_STMT_LEN)
			.we_obj:
			p2 = 0
			p3 = mem64[state + sapphire.ST_REG_LEN]
			.we_rlp:
			if p2 >=s p3 then
				goto .we_flush
			end
			a0 = p2
			invoke core.reg_ptr
			mem64[stack + frame.reg_rec] = r0
			t0 = mem64[r0 + sapphire.RG_EMITTED]
			if t0 == 0 then
				goto .we_rnx
			end
			t0 = mem64[r0 + sapphire.RG_STMTS]
			mem64[stack + frame.reg_stmts] = t0
			t0 = mem64[r0 + sapphire.RG_STMT_LEN]
			mem64[stack + frame.reg_slen] = t0
			p4 = 0
			.we_rslp:
			t0 = mem64[stack + frame.reg_slen]
			if p4 >=s t0 then
				goto .we_rnx
			end
			t1 = sapphire.SN_SIZE
			a0 = p4
			a0 *= t1
			t1 = mem64[stack + frame.reg_stmts]
			a0 += t1
			t1 = mem64[stack + frame.reg_rec]
			a1 = mem64[t1 + sapphire.RG_DATA_BUF]
			a2 = mem64[t1 + sapphire.RG_DATA_LEN]
			a3 = 0
			invoke emit_stmt
			p4 += 1
			goto .we_rslp
			.we_rnx:
			p2 += 1
			goto .we_rlp

			.we_flush:
			t0 = 0
			mem64[stack + frame.ret_val] = t0
			a0 = mem64[stack + frame.out_path]
			t1 = 0
			if a0 ~= 0 then
				t0:32 = mem8[a0]
				if t0:32 == '-' then
					t0:32 = mem8[a0 + 1]
					if t0:32 == 0 then
						t1 = 1
					end
				end
			else
				t1 = 1
			end
			if t1 ~= 0 then
				a0 = 1                      // stdout
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					invoke sys.write_fd
				end
			else
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_file
				mem64[stack + frame.ret_val] = r0
			end
			// Restore original binary bytes into ST_OUT_BUF & ST_OUT_LEN
			a1 = mem64[stack + frame.bin_copy]
			a2 = mem64[stack + frame.bin_len]
			a3 = mem64[state + sapphire.ST_OUT_BUF]
			mem64[state + sapphire.ST_OUT_LEN] = a2
			while a2 >=u 8 do
				t0 = mem64[a1]
				mem64[a3] = t0
				a1 += 8
				a3 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0:32 = mem8[a1]
				mem8[a3] = t0:32
				a1 += 1
				a3 += 1
				a2 -= 1
			end
			r0 = mem64[stack + frame.ret_val]
		end
		ret
	end

align 4
// write_list_file(arg0=list_path) -> ret0=0 on success, -1 on error
// Preserves ST_OUT_LEN = bin_len on return so subsequent --map sees exact binary size.
write_list_file:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let p0 @ abi.s0
		let p1 @ abi.s1
		let p2 @ abi.s2
		let p3 @ abi.s3
		let p4 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(list_path: u64, bin_copy: u64, bin_len: u64, last_reg: u64, last_file: u64, last_line: u64, last_mod: u64, col_start: u64, hex_show: u64, hex_j: u64, addr: u64, st_off: u64, st_sz: u64, src_cache: u64[3]), align 16
			mem64[stack + frame.list_path] = a0
			p0 = mem64[state + sapphire.ST_OUT_BUF]
			p1 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.bin_len] = p1

			// Copy binary bytes into arena before reusing ST_OUT_BUF
			a0 = p1
			invoke sys.alloc
			mem64[stack + frame.bin_copy] = r0
			a1 = p0
			a2 = p1
			a3 = r0
			while a2 >=u 8 do
				t0 = mem64[a1]
				mem64[a3] = t0
				a1 += 8
				a3 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0:32 = mem8[a1]
				mem8[a3] = t0:32
				a1 += 1
				a3 += 1
				a2 -= 1
			end
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			// Header
			addr.near @a0, .wl_hdr1
			invoke sys.out_cstr
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				addr.near @a0, .wl_a64
			else
				addr.near @a0, .wl_x86
			end
			invoke sys.out_cstr
			addr.near @a0, .wl_hdr2
			invoke sys.out_cstr
			a0 = mem64[state + sapphire.ST_ORG]
			invoke sys.out_hex_raw
			addr.near @a0, .wl_hdr3
			invoke sys.out_cstr
			a0 = mem64[stack + frame.bin_len]
			invoke sys.out_dec
			addr.near @a0, .wl_hdr4
			invoke sys.out_cstr

			t0 = -2
			mem64[stack + frame.last_reg] = t0
			t0 = 0
			mem64[stack + frame.last_file] = t0
			mem64[stack + frame.src_cache] = t0
			mem64[stack + frame.src_cache + 8] = t0
			mem64[stack + frame.src_cache + 16] = t0
			t0 = -1
			mem64[stack + frame.last_line] = t0
			mem64[stack + frame.last_mod] = t0

			p0 = 0                      // i = 0
			p1 = mem64[state + sapphire.ST_STMT_LEN]
			.wl_lp:
			if p0 >=s p1 then
				goto .wl_finish
			end
			a0 = p0
			invoke core.stmt_ptr
			p2 = r0                     // Stmt* st
			p3:32 = mem32[p2 + sapphire.SN_KIND]
			if p3 == sapphire.STMT_ANCHOR then
				goto .wl_nx
			end

			// Check region transition
			p4 = mem64[p2 + sapphire.SN_SRC_REG]
			t0 = mem64[stack + frame.last_reg]
			if p4 ~= t0 then
				if p4 >=s 0 then
					addr.near @a0, .wl_remit
					invoke sys.out_cstr
					a0 = mem64[p2 + sapphire.SN_MOD]
					a1 = p4
					invoke out_origin
					addr.near @a0, .wl_sp_lp
					invoke sys.out_cstr
					a0 = mem64[p2 + sapphire.SN_MOD]
					invoke core.mod_ptr
					a0 = mem64[r0 + sapphire.MOD_PATH]
					invoke debug_info.map_path
					a0 := r0
					invoke sys.out_cstr
					addr.near @a0, .wl_rend2
					invoke sys.out_cstr
				else
					if t0 >=s 0 then
						addr.near @a0, .wl_regend
						invoke sys.out_cstr
					end
				end
				mem64[stack + frame.last_reg] = p4
				t0 = -1
				mem64[stack + frame.last_line] = t0
			end

			// Check source line change
			a2 = mem64[p2 + sapphire.SN_FILE]
			if a2 ~= 0 then
				a1 = mem64[p2 + sapphire.SN_LINE]
				a0 = mem64[p2 + sapphire.SN_MOD]
				t0 = mem64[stack + frame.last_file]
				if a2 == t0 then
					t0 = mem64[stack + frame.last_line]
					if a1 == t0 then
						t0 = mem64[stack + frame.last_mod]
						if a0 == t0 then
							goto .wl_stmt
						end
					end
				end
				mem64[stack + frame.last_file] = a2
				mem64[stack + frame.last_line] = a1
				mem64[stack + frame.last_mod] = a0
				addr_stack @a3, frame.src_cache
				invoke out_src_line
			end

			.wl_stmt:
			t0 = mem64[state + sapphire.ST_ORG]
			t1 = mem64[p2 + sapphire.SN_OFFSET]
			mem64[stack + frame.st_off] = t1
			t0 += t1                    // addr = org + st->offset
			mem64[stack + frame.addr] = t0

			if p3 == sapphire.STMT_LABEL then
				goto .wl_label
			end
			if p3 == sapphire.STMT_INSN then
				goto .wl_insn
			end
			if p3 == sapphire.STMT_DATA then
				goto .wl_data
			end

			// STMT_FILL / STMT_ALIGN / STMT_PADTO
			a0 = t0
			a1 = 16
			invoke sys.out_hex_pad
			a0:32 = ' '
			a1 = 28
			invoke sys.out_fill
			if p3 == sapphire.STMT_FILL then
				addr.near @a0, .wl_s_fill
			else
				if p3 == sapphire.STMT_ALIGN then
					addr.near @a0, .wl_s_align
				else
					addr.near @a0, .wl_s_padto
				end
			end
			invoke sys.out_cstr
			a0 = mem64[p2 + sapphire.SN_SIZE_B]
			invoke sys.out_dec
			t0 = mem64[p2 + sapphire.SN_ARG2]
			if t0 == sapphire.ALIGN_FILL_NOP then
				addr.near @a0, .wl_s_bnop
				invoke sys.out_cstr
			else
				addr.near @a0, .wl_s_bhex
				invoke sys.out_cstr
				a0 = mem64[p2 + sapphire.SN_ARG2]
				a0 &= 0xff
				a1 = 2
				invoke sys.out_hex_pad
				addr.near @a0, .wl_s_padt
				invoke sys.out_cstr
			end
			goto .wl_trail_loc

			.wl_label:
			a0 = t0
			a1 = 16
			invoke sys.out_hex_pad
			a0:32 = ' '
			a1 = 28
			invoke sys.out_fill
			a0 = mem64[p2 + sapphire.SN_ARG1]
			invoke core.sym_ptr
			p4 = r0
			t0 = mem64[p4 + sapphire.SM_KIND]
			if t0 == sapphire.SYM_PRIVATE_LABEL then
				addr.near @a0, .wl_s_dotL
				invoke sys.out_cstr
				a0 = mem64[p2 + sapphire.SN_ARG1]
				invoke sys.out_dec
				addr.near @a0, .wl_s_lext
				invoke sys.out_cstr
			else
				a0 = mem64[p4 + sapphire.SM_NAME]
				invoke sys.out_cstr
				addr.near @a0, .wl_s_lcol
				invoke sys.out_cstr
			end
			a0 = mem64[p2 + sapphire.SN_MOD]
			a1 = mem64[p2 + sapphire.SN_SRC_REG]
			invoke out_origin
			a0:32 = '\n'
			invoke sys.out_push_byte
			goto .wl_nx

			.wl_insn:
			a0 = t0
			a1 = 16
			invoke sys.out_hex_pad
			addr.near @a0, .wl_sp2
			invoke sys.out_cstr
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.col_start] = t0
			p4 = mem64[p2 + sapphire.SN_SIZE_B]
			mem64[stack + frame.st_sz] = p4
			t0 = 10
			if p4 <=s t0 then
				t0 = p4
			end
			mem64[stack + frame.hex_show] = t0
			t0 = 0
			mem64[stack + frame.hex_j] = t0
			.wl_ih_lp:
			t0 = mem64[stack + frame.hex_j]
			t1 = mem64[stack + frame.hex_show]
			if t0 >=s t1 then
				goto .wl_ih_dot
			end
			a1 = mem64[stack + frame.st_off]
			a1 += t0
			a2 = mem64[stack + frame.bin_len]
			if a1 >=s a2 then
				goto .wl_ih_dot
			end
			a2 = mem64[stack + frame.bin_copy]
			a0:32 = mem8[a2 + a1]
			a1 = 2
			invoke sys.out_hex_pad
			a0:32 = ' '
			invoke sys.out_push_byte
			t0 = mem64[stack + frame.hex_j]
			t0 += 1
			mem64[stack + frame.hex_j] = t0
			goto .wl_ih_lp
			.wl_ih_dot:
			if p4 >s 10 then
				addr.near @a0, .wl_dots
				invoke sys.out_cstr
			end
			a0 = mem64[stack + frame.col_start]
			a1 = 26
			invoke out_pad_to
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.col_start] = t0
			t0 = mem64[stack + frame.st_off]
			t1 = t0
			t1 += p4
			a1 = mem64[stack + frame.bin_len]
			if t1 >u a1 then
				goto .wl_dis_inv
			end
			a2 = mem64[stack + frame.bin_copy]
			a1 = mem64[state + sapphire.ST_ARCH]
			if a1 == sapphire.ARCH_AARCH64 then
				if p4 ~= 4 then
					goto .wl_dis_inv
				end
				a0:32 = mem32[a2 + t0]
				a1 = mem64[stack + frame.addr]
				invoke a64_dis.disasm_one
			else
				a0 = a2
				a0 += t0
				a1 = p4
				a2 = mem64[stack + frame.addr]
				a3:32 = mem16[p2 + sapphire.SN_BITS]
				invoke x86_dis.disasm_one
			end
			goto .wl_dis_pad
			.wl_dis_inv:
			addr.near @a0, .wl_inv
			invoke sys.out_cstr
			.wl_dis_pad:
			a0 = mem64[stack + frame.col_start]
			a1 = 33
			invoke out_pad_to
			t0:32 = mem16[p2 + sapphire.SN_SUGAR]
			if t0 == 0 then
				addr.near @a0, .wl_s_raw
			else
				addr.near @a0, .wl_s_ext
			end
			invoke sys.out_cstr
			goto .wl_trail_loc

			.wl_data:
			a0 = t0
			a1 = 16
			invoke sys.out_hex_pad
			addr.near @a0, .wl_sp2
			invoke sys.out_cstr
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.col_start] = t0
			p4 = mem64[p2 + sapphire.SN_SIZE_B]
			t0 = 8
			if p4 <=s t0 then
				t0 = p4
			end
			mem64[stack + frame.hex_show] = t0
			t0 = 0
			mem64[stack + frame.hex_j] = t0
			.wl_dh_lp:
			t0 = mem64[stack + frame.hex_j]
			t1 = mem64[stack + frame.hex_show]
			if t0 >=s t1 then
				goto .wl_dh_dot
			end
			a1 = mem64[stack + frame.st_off]
			a1 += t0
			a2 = mem64[stack + frame.bin_len]
			if a1 >=s a2 then
				goto .wl_dh_dot
			end
			a2 = mem64[stack + frame.bin_copy]
			a0:32 = mem8[a2 + a1]
			a1 = 2
			invoke sys.out_hex_pad
			a0:32 = ' '
			invoke sys.out_push_byte
			t0 = mem64[stack + frame.hex_j]
			t0 += 1
			mem64[stack + frame.hex_j] = t0
			goto .wl_dh_lp
			.wl_dh_dot:
			if p4 >s 8 then
				addr.near @a0, .wl_dots
				invoke sys.out_cstr
			end
			a0 = mem64[stack + frame.col_start]
			a1 = 26
			invoke out_pad_to
			t0 = mem64[p2 + sapphire.SN_ARG1]
			if t0 == 1 then
				addr.near @a0, .wl_s_byte
			else
				if t0 == 2 then
					addr.near @a0, .wl_s_word
				else
					if t0 == 4 then
						addr.near @a0, .wl_s_dword
					else
						addr.near @a0, .wl_s_qword
					end
				end
			end
			invoke sys.out_cstr
			a0 = p4
			invoke sys.out_dec
			addr.near @a0, .wl_s_dat
			invoke sys.out_cstr

			.wl_trail_loc:
			a0 = mem64[p2 + sapphire.SN_MOD]
			a1 = mem64[p2 + sapphire.SN_SRC_REG]
			invoke out_origin
			addr.near @a0, .wl_sp_lp
			invoke sys.out_cstr
			a0 = mem64[p2 + sapphire.SN_FILE]
			if a0 == 0 then
				addr.near @a0, .wl_s_mem
			else
				invoke debug_info.map_path
				a0 := r0
			end
			invoke sys.out_cstr
			a0:32 = ':'
			invoke sys.out_push_byte
			a0 = mem64[p2 + sapphire.SN_LINE]
			invoke sys.out_dec
			addr.near @a0, .wl_s_rpn
			invoke sys.out_cstr

			.wl_nx:
			p0 += 1
			goto .wl_lp

			.wl_finish:
			a0 = mem64[stack + frame.list_path]
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_file
			// Restore ST_OUT_LEN = bin_len so --map sees exact binary byte count
			t0 = mem64[stack + frame.bin_len]
			mem64[state + sapphire.ST_OUT_LEN] = t0
		end
		ret
	end

.wl_hdr1:    byte "; Sapphire Expanded Assembly Listing (arch=", 0
.wl_a64:     byte "aarch64", 0
.wl_x86:     byte "x86", 0
.wl_hdr2:    byte ", org=0x", 0
.wl_hdr3:    byte ", size=", 0
.wl_hdr4:    byte " bytes)\n", 0
.wl_remit:   byte "\n; === emit ", 0
.wl_sp_lp:   byte " (", 0
.wl_rend2:   byte ") ===\n", 0
.wl_regend:  byte "; === end region ===\n", 0
.wl_sp2:     byte "  ", 0
.wl_dots:    byte "...", 0
.wl_inv:     byte "<invalid>", 0
.wl_s_lcol:  byte ":  ; ", 0
.wl_s_dotL:  byte ".L", 0
.wl_s_lext:  byte ":  ; [ext] ", 0
.wl_s_raw:   byte "; [raw] ", 0
.wl_s_ext:   byte "; [ext] ", 0
.wl_s_byte:  byte "byte     (", 0
.wl_s_word:  byte "word     (", 0
.wl_s_dword: byte "dword    (", 0
.wl_s_qword: byte "qword    (", 0
.wl_s_dat:   byte " bytes)  ; [data] ", 0
.wl_s_fill:  byte "fill       ", 0
.wl_s_align: byte "align      ", 0
.wl_s_padto: byte "padto      ", 0
.wl_s_bhex:  byte " bytes (0x", 0
.wl_s_bnop:  byte " bytes (nop)  ; [pad] ", 0
.wl_s_padt:  byte ")  ; [pad] ", 0
.wl_s_mem:   byte "<mem>", 0
.wl_s_rpn:   byte ")\n", 0
