// Portable contracts

contract cc_try_jumptable
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract cc_eval_and_report
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract sym_matches_only
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract lift_gp_mask_portable
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract try_build_contract_repair
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract cc_capture_query_state
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract cc_check_redzone
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

cc_try_jumptable:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, cur_si @ abi.s2, items @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf1: u8[128], buf2: u8[128], tbl_si: u64, entry_reg: u64, tbl_reg: u64, total: u64, dst: u64, icnt: u64, regp: u64, expr_p: u64), align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			t0 = 0
			mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t0
			t0 = mem64[st + sapphire.SN_FLAGS]
			t0 &= sapphire.SNF_JUMP_TABLE
			if t0 ~= 0 then
				r0 = mem64[st + sapphire.SN_ARG3]
				t0 = mem64[state + sapphire.ST_SYM_LEN]
				if r0 >=u t0 then
					goto .cjt_bad
				end
				goto .cjt_table
			end
			a0 = mem64[st + sapphire.SN_FILE]
			a1 = mem64[st + sapphire.SN_LINE]
			addr.near @a2, advise_contracts.d_s_adv_jt_kw
			a3 = 16
			invoke advise_contracts.find_adv_annot_at
			if r0 == 0 then
				// No jumptable annotation -> indirect control transfer unproven
				t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
					t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
					mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
					addr.near @t0, advise_contracts.d_s_ct_indir
					mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
				end
				goto .cjt_done
			end
			a0 := r0
			a1 = mem64[st + sapphire.SN_MOD]
			addr_stack @a2, frame.buf1
			addr_stack @a3, frame.buf2
			invoke advise_contracts.parse_mod_sym_from_text
			if r0 <s 0 then
				goto .cjt_bad
			end
			a0 := r0
			a1 := r1
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				goto .cjt_bad
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .cjt_bad
			end
			.cjt_table:
			cur_si = r0         // tbl_sym
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_LABEL then
				if t0 ~= sapphire.SYM_PRIVATE_LABEL then
					goto .cjt_bad
				end
			end
			t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
			if t0 == 0 then
				goto .cjt_bad
			end
			t0 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
			t1 = mem64[t0 + cur_si * 8]         // tbl_stmt_idx
			if t1 <s 0 then
				goto .cjt_bad
			end
			mem64[stack + frame.tbl_si] = t1
			// Verify table region is not writable
			a0 = t1
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_SRC_REG]
			mem64[stack + frame.tbl_reg] = t0
			if t0 >=s 0 then
				a0 = t0
				invoke core.reg_ptr
				mem64[stack + frame.regp] = r0
				t0 = mem64[r0 + sapphire.RG_HAS_ATTRS]
				if t0 ~= 0 then
					t1 = mem64[r0 + sapphire.RG_ATTRS]
					t1 &= sapphire.REG_ATTR_WRITE
					if t1 ~= 0 then
						goto .cjt_bad
					end
				end
				t0 = mem64[stack + frame.regp]
				a0 = mem64[t0 + sapphire.RG_NAME]
				addr.near @a1, advise_contracts.d_s_reg_data
				invoke sys.streq
				if r0 ~= 0 then
					goto .cjt_bad
				end
				t0 = mem64[stack + frame.regp]
				a0 = mem64[t0 + sapphire.RG_NAME]
				addr.near @a1, advise_contracts.d_s_reg_bss
				invoke sys.streq
				if r0 ~= 0 then
					goto .cjt_bad
				end
			end
			// Entry region
			a0 = mem64[ccc + advise_contracts.CCC_ENTRY_IDX]
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_SRC_REG]
			mem64[stack + frame.entry_reg] = t0

			// Pass 1: validate every DataItem
			cur_si = mem64[stack + frame.tbl_si]
			cur_si += 1
			t0 = 0
			mem64[stack + frame.total] = t0
			.wlp_13:
			t0 = mem64[ccc + advise_contracts.CCC_STMT_LEN]
			if cur_si >=s t0 then
				goto .cjt_v_done
			end
			a0 = cur_si
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_DATA then
				goto .cjt_v_done
			end
			mem64[stack + frame.dst] = r0
			items = mem64[r0 + sapphire.SN_ARG2]
			t0 = mem64[r0 + sapphire.SN_ARG3]
			mem64[stack + frame.icnt] = t0
			idx = 0
			.wlp_14:
			t0 = mem64[stack + frame.icnt]
			if idx >=s t0 then
				goto .cjt_v_dnx
			end
			t0 = sapphire.DI_SIZE
			t1 = idx
			t1 *= t0
			t1 += items
			t0 = mem64[t1 + sapphire.DI_KIND]
			if t0 ~= 0 then
				goto .cjt_bad
			end
			a1 = mem64[t1 + sapphire.DI_PTR]
			if a1 == 0 then
				goto .cjt_bad
			end
			mem64[stack + frame.expr_p] = a1
			t0:32 = mem32[a1 + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_BINARY then
				t0:32 = mem32[a1 + sapphire.EX_OP]
				if t0 ~= sapphire.TOK_MINUS then
					goto .cjt_bad
				end
				// PIC-safe relative entry (target_lbl - base_lbl): validate base_lbl in table's read-only region
				a0 = mem64[stack + frame.dst]
				a1 = mem64[a1 + sapphire.EX_B]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cjt_bad
				end
				mem64[stack + frame.regp] = r0      // reuse regp for base_sym
				a0 := r0
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
				if t0 == 0 then
					goto .cjt_bad
				end
				t0 = mem64[stack + frame.regp]
				t1 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
				a0 = mem64[t1 + t0 * 8]             // base_stmt_idx
				if a0 <s 0 then
					goto .cjt_bad
				end
				t1 = mem64[ccc + advise_contracts.CCC_STMT_LEN]
				if a0 >=s t1 then
					goto .cjt_bad
				end
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_SRC_REG]
				t1 = mem64[stack + frame.tbl_reg]
				if t0 ~= t1 then
					goto .cjt_bad
				end
				t0 = mem64[stack + frame.expr_p]
				a1 = mem64[t0 + sapphire.EX_A]
			end
			a0 = mem64[stack + frame.dst]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cjt_bad
			end
			mem64[stack + frame.regp] = r0      // reuse regp for tgt_sym
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_LABEL then
				if t0 ~= sapphire.SYM_PRIVATE_LABEL then
					goto .cjt_bad
				end
			end
			t0 = mem64[r0 + sapphire.SM_MOD]
			t1 = mem64[ccc + advise_contracts.CCC_CD]
			t1 = mem64[t1 + sapphire.CT_MOD]
			if t0 ~= t1 then
				goto .cjt_bad
			end
			t0 = mem64[stack + frame.regp]
			t1 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
			a0 = mem64[t1 + t0 * 8]             // tgt_stmt_idx
			if a0 <s 0 then
				goto .cjt_bad
			end
			t1 = mem64[ccc + advise_contracts.CCC_STMT_LEN]
			if a0 >=s t1 then
				goto .cjt_bad
			end
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_SRC_REG]
			t1 = mem64[stack + frame.entry_reg]
			if t0 ~= t1 then
				goto .cjt_bad
			end
			t0 = mem64[stack + frame.total]
			t0 += 1
			mem64[stack + frame.total] = t0
			idx += 1
			goto .wlp_14
			.cjt_v_dnx:
			cur_si += 1
			goto .wlp_13

			.cjt_v_done:
			t0 = mem64[stack + frame.total]
			if t0 == 0 then
				goto .cjt_bad
			end
			// Pass 2: propagate current state to every validated target and enqueue
			cur_si = mem64[stack + frame.tbl_si]
			cur_si += 1
			.wlp_15:
			t0 = mem64[ccc + advise_contracts.CCC_STMT_LEN]
			if cur_si >=s t0 then
				goto .cjt_done
			end
			a0 = cur_si
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_DATA then
				goto .cjt_done
			end
			mem64[stack + frame.dst] = r0
			items = mem64[r0 + sapphire.SN_ARG2]
			t0 = mem64[r0 + sapphire.SN_ARG3]
			mem64[stack + frame.icnt] = t0
			idx = 0
			.wlp_16:
			t0 = mem64[stack + frame.icnt]
			if idx >=s t0 then
				goto .cjt_p_dnx
			end
			t0 = sapphire.DI_SIZE
			t1 = idx
			t1 *= t0
			t1 += items
			a0 = mem64[stack + frame.dst]
			a1 = mem64[t1 + sapphire.DI_PTR]
			t0:32 = mem32[a1 + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_BINARY then
				a1 = mem64[a1 + sapphire.EX_A]
			end
			invoke advise.resolve_expr_to_label_sym
			t0 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
			a1 = mem64[t0 + r0 * 8]
			a0 = ccc
			invoke contracts_flow.cc_enqueue_merge
			idx += 1
			goto .wlp_16
			.cjt_p_dnx:
			cur_si += 1
			goto .wlp_15

			.cjt_bad:
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
				addr.near @t0, advise_contracts.d_s_ct_jt_bad
				mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
			end
			.cjt_done:
		end
		ret
	end

align 4
// cc_eval_and_report(arg0=ContractCheckCtx*)
// Evaluates contract result after worklist completion and emits line + finding.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_eval_and_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, cd @ abi.s1, sb @ abi.s2, det @ abi.s3, mod_nm @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(perm_r: u64, perm_v: u64, bad_r: u64, bad_v: u64, bad_f: u64, bad_sm: u64, msg: u64, act: u64, can: u64, pcla: u8[120], pfa: u8[72]), align 16
			ccc = a0
			cd = mem64[ccc + advise_contracts.CCC_CD]
			t0 = 0
			mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_FILE] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_LINE] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_SYM] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_ACT_CLOB] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_PEAK_STACK] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_STACK_NET] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_HAS_STATS] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_REPAIR] = t0

			// Step limit check
			t0 = mem64[ccc + advise_contracts.CCC_STEPS]
			t1 = mem64[ccc + advise_contracts.CCC_STEP_LIMIT]
			if t0 >=s t1 then
				t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
					addr.near @t0, advise_contracts.d_s_ct_steps
					mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
				end
			end

			// Accumulate visited states for noreturn routines that never hit ret
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_NORETURN
			if t0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_SAW_RET]
				if t0 == 0 then
					a0 = mem64[ccc + advise_contracts.CCC_STATES]
					a1 = mem64[ccc + advise_contracts.CCC_POOL_LEN]
					a2 = 0
					sb = mem64[ccc + advise_contracts.CCC_ACT_REGS]
					det = mem64[ccc + advise_contracts.CCC_ACT_VECS]
					mod_nm = mem64[ccc + advise_contracts.CCC_ACT_FLAGS]
					while a2 <s a1 do
						t0 = advise.CS_SIZE
						t1 = a2
						t1 *= t0
						t1 += a0
						t0 = mem64[t1 + advise.CS_MREGS]
						sb |= t0
						t0 = mem64[t1 + advise.CS_MVECS]
						det |= t0
						t0 = mem64[t1 + advise.CS_MFLAGS]
						mod_nm |= t0
						a2 += 1
					end
					mem64[ccc + advise_contracts.CCC_ACT_REGS] = sb
					mem64[ccc + advise_contracts.CCC_ACT_VECS] = det
					mem64[ccc + advise_contracts.CCC_ACT_FLAGS] = mod_nm
				end
			end

			// Compute permitted masks & violations
			t0 = mem64[cd + sapphire.CT_OUT_MASK]
			t1 = mem64[cd + sapphire.CT_CLOB_MASK]
			t0 |= t1
			mem64[stack + frame.perm_r] = t0
			t0 = ~t0
			t1 = mem64[ccc + advise_contracts.CCC_ACT_REGS]
			t1 &= t0
			mem64[stack + frame.bad_r] = t1

			t0 = mem64[cd + sapphire.CT_OUT_VEC]
			t1 = mem64[cd + sapphire.CT_CLOB_VEC]
			t0 |= t1
			mem64[stack + frame.perm_v] = t0
			t0 = ~t0
			t1 = mem64[ccc + advise_contracts.CCC_ACT_VECS]
			t1 &= t0
			mem64[stack + frame.bad_v] = t1

			a0 = mem64[cd + sapphire.CT_FLAGS]
			t0 = a0
			t0 &= sapphire.CT_FLG_CLOB_FLAGS
			if t0 ~= 0 then
				t1 = 0
			else
				t1 = mem64[ccc + advise_contracts.CCC_ACT_FLAGS]
			end
			mem64[stack + frame.bad_f] = t1

			t1 = 0
			t0 = a0
			t0 &= sapphire.CT_FLG_HAS_SMAX
			if t0 ~= 0 then
				a1 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
				a2 = mem64[cd + sapphire.CT_STACK_MAX]
				if a1 >u a2 then
					t1 = 1
				end
			end
			mem64[stack + frame.bad_sm] = t1

			t0 = mem64[stack + frame.bad_r]
			t1 = mem64[stack + frame.bad_v]
			t0 |= t1
			t1 = mem64[stack + frame.bad_f]
			t0 |= t1
			t1 = mem64[stack + frame.bad_sm]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_NET_MISMATCH]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_RET_IN_NR]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t1 == 0 then
				t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
				t0 |= t1
			else
				t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
				if t1 == 13 then
					t0 |= t1
				end
			end
			if t0 ~= 0 then
				goto .cer_violated
			end

			// Check UNPROVEN
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 ~= 0 then
				goto .cer_unproven
			end
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_NORETURN
			if t0 == 0 then
				t0 = mem64[ccc + advise_contracts.CCC_SAW_RET]
				if t0 == 0 then
					goto .cer_unproven
				end
			end

			// PROVEN
			invoke advise.sb_begin
			sb = r0
			a0 = mem64[ccc + advise_contracts.CCC_ACT_REGS]
			a1 = mem64[ccc + advise_contracts.CCC_ACT_VECS]
			a2 = mem64[ccc + advise_contracts.CCC_ACT_FLAGS]
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.pcla + advise_contracts.PCLA_ACT_CLOB] = r0
			t0 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
			mem64[stack + frame.pcla + advise_contracts.PCLA_PEAK_STACK] = t0
			t0 = mem64[ccc + advise_contracts.CCC_ACT_NET]
			mem64[stack + frame.pcla + advise_contracts.PCLA_STACK_NET] = t0
			t0 = 1
			mem64[stack + frame.pcla + advise_contracts.PCLA_HAS_STATS] = t0

			invoke advise.sb_begin
			sb = r0
			addr.near @a0, advise_contracts.d_s_ct_p1
			invoke advise.sb_cstr
			a0 = mem64[stack + frame.pcla + advise_contracts.PCLA_ACT_CLOB]
			invoke advise.sb_cstr
			addr.near @a0, advise_contracts.d_s_ct_p2
			invoke advise.sb_cstr
			a0 = mem64[stack + frame.perm_r]
			a1 = mem64[stack + frame.perm_v]
			a2 = mem64[cd + sapphire.CT_FLAGS]
			a2 &= sapphire.CT_FLG_CLOB_FLAGS
			invoke advise.sb_reg_mask
			addr.near @a0, advise_contracts.d_s_ct_p3
			invoke advise.sb_cstr
			a0 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
			invoke advise.sb_u64
			addr.near @a0, advise_contracts.d_s_ct_p4
			invoke advise.sb_cstr
			a0 = mem64[ccc + advise_contracts.CCC_ACT_NET]
			invoke advise.sb_i64
			a0 = sb
			invoke advise.sb_end
			det = r0
			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			mod_nm = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[ccc + advise_contracts.CCC_CTX]
			mem64[stack + frame.pcla + advise_contracts.PCLA_CTX] = t0
			addr.near @t0, advise_contracts.s_st_prov
			mem64[stack + frame.pcla + advise_contracts.PCLA_STATUS] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_MOD] = mod_nm
			t0 = mem64[cd + sapphire.CT_NAME]
			mem64[stack + frame.pcla + advise_contracts.PCLA_SYM] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pcla + advise_contracts.PCLA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pcla + advise_contracts.PCLA_LINE] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_DETAIL] = det
			addr_stack @a0, frame.pcla
			invoke advise_contracts.print_contract_line

			// Win64 guard-page probe check for own-frame stack allocation >= 4096
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_WIN64_X64 then
				goto .cer_w64_chk
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				.cer_w64_chk:
				t0 = mem64[ccc + advise_contracts.CCC_OWN_PEAK]
				movi @t1, 4096
				if t0 >=u t1 then
					t0 = mem64[ccc + advise_contracts.CCC_SAW_PROBE]
					if t0 == 0 then
						addr.near @a0, advise_contracts.d_r_w64_probe
						invoke advise.is_rule_hidden
						if r0 ~= 0 then
							goto .cer_done
						end
						a0 = mem64[cd + sapphire.CT_FILE]
						a1 = mem64[cd + sapphire.CT_LINE]
						addr.near @a2, advise_contracts.d_r_w64_probe
						invoke advise.is_suppressed_at
						if r0 ~= 0 then
							goto .cer_done
						end
						invoke advise.sb_begin
						sb = r0
						addr.near @a0, advise_contracts.d_s_w64p_1
						invoke advise.sb_cstr
						a0 = mod_nm
						invoke advise.sb_cstr
						a0 = '.'
						invoke advise.sb_ch
						a0 = mem64[cd + sapphire.CT_NAME]
						invoke advise.sb_cstr
						addr.near @a0, advise_contracts.d_s_w64p_2
						invoke advise.sb_cstr
						a0 = mem64[ccc + advise_contracts.CCC_OWN_PEAK]
						invoke advise.sb_u64
						addr.near @a0, advise_contracts.d_s_w64p_3
						invoke advise.sb_cstr
						a0 = sb
						invoke advise.sb_end
						mem64[stack + frame.msg] = r0

						t0 = mem64[ccc + advise_contracts.CCC_CTX]
						mem64[stack + frame.pfa + advise_contracts.PFA_CTX] = t0
						addr.near @t0, advise_contracts.d_r_w64_probe
						mem64[stack + frame.pfa + advise_contracts.PFA_RULE] = t0
						t0 = mem64[cd + sapphire.CT_FILE]
						mem64[stack + frame.pfa + advise_contracts.PFA_FILE] = t0
						t0 = mem64[cd + sapphire.CT_LINE]
						mem64[stack + frame.pfa + advise_contracts.PFA_LINE] = t0
						t0 = mem64[stack + frame.msg]
						mem64[stack + frame.pfa + advise_contracts.PFA_MSG] = t0
						addr.near @t0, advise_contracts.d_s_w64p_act
						mem64[stack + frame.pfa + advise_contracts.PFA_ACT] = t0
						addr.near @t0, advise_contracts.d_s_w64p_can
						mem64[stack + frame.pfa + advise_contracts.PFA_CAN] = t0
						addr.near @t0, advise_contracts.d_s_w64p_evs
						mem64[stack + frame.pfa + advise_contracts.PFA_EVS] = t0
						addr.near @t0, advise_contracts.d_s_w64p_cs
						mem64[stack + frame.pfa + advise_contracts.PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke advise_contracts.cc_push_finding
					end
				end
			end

			// Additional 6-ABI safety checks (skip naked/raw_entry kernel stubs)
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 ~= 0 then
				goto .cer_done
			end

			// 3. Win64 external/callback missing 32-byte shadow space
			t1 = mem64[ccc + advise_contracts.CCC_NOSHADOW_ST]
			if t1 ~= 0 then
				addr.near @a0, advise_contracts.d_r_w64_noshadow
				invoke advise.is_rule_hidden
				if r0 == 0 then
					t1 = mem64[ccc + advise_contracts.CCC_NOSHADOW_ST]
					a0 = mem64[t1 + sapphire.SN_FILE]
					a1 = mem64[t1 + sapphire.SN_LINE]
					mem64[stack + frame.pfa + advise_contracts.PFA_FILE] = a0
					mem64[stack + frame.pfa + advise_contracts.PFA_LINE] = a1
					addr.near @a2, advise_contracts.d_r_w64_noshadow
					invoke advise.is_suppressed_at
					if r0 == 0 then
						t0 = mem64[ccc + advise_contracts.CCC_CTX]
						mem64[stack + frame.pfa + advise_contracts.PFA_CTX] = t0
						addr.near @t0, advise_contracts.d_r_w64_noshadow
						mem64[stack + frame.pfa + advise_contracts.PFA_RULE] = t0
						addr.near @t0, advise_contracts.d_s_ns_msg
						mem64[stack + frame.pfa + advise_contracts.PFA_MSG] = t0
						addr.near @t0, advise_contracts.d_s_ns_act
						mem64[stack + frame.pfa + advise_contracts.PFA_ACT] = t0
						addr.near @t0, advise_contracts.d_s_ns_can
						mem64[stack + frame.pfa + advise_contracts.PFA_CAN] = t0
						addr.near @t0, advise_contracts.d_s_ns_evs
						mem64[stack + frame.pfa + advise_contracts.PFA_EVS] = t0
						addr.near @t0, advise_contracts.d_s_ns_cs
						mem64[stack + frame.pfa + advise_contracts.PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke advise_contracts.cc_push_finding
					end
				end
			end

			// 4. Call-site 16-byte stack alignment check
			t1 = mem64[ccc + advise_contracts.CCC_UNALIGNED_ST]
			if t1 ~= 0 then
				addr.near @a0, advise_contracts.d_r_call_align
				invoke advise.is_rule_hidden
				if r0 == 0 then
					t1 = mem64[ccc + advise_contracts.CCC_UNALIGNED_ST]
					a0 = mem64[t1 + sapphire.SN_FILE]
					a1 = mem64[t1 + sapphire.SN_LINE]
					mem64[stack + frame.pfa + advise_contracts.PFA_FILE] = a0
					mem64[stack + frame.pfa + advise_contracts.PFA_LINE] = a1
					addr.near @a2, advise_contracts.d_r_call_align
					invoke advise.is_suppressed_at
					if r0 == 0 then
						t0 = mem64[ccc + advise_contracts.CCC_CTX]
						mem64[stack + frame.pfa + advise_contracts.PFA_CTX] = t0
						addr.near @t0, advise_contracts.d_r_call_align
						mem64[stack + frame.pfa + advise_contracts.PFA_RULE] = t0
						addr.near @t0, advise_contracts.d_s_ca_msg
						mem64[stack + frame.pfa + advise_contracts.PFA_MSG] = t0
						addr.near @t0, advise_contracts.d_s_ca_act
						mem64[stack + frame.pfa + advise_contracts.PFA_ACT] = t0
						addr.near @t0, advise_contracts.d_s_ca_can
						mem64[stack + frame.pfa + advise_contracts.PFA_CAN] = t0
						addr.near @t0, advise_contracts.d_s_ca_evs
						mem64[stack + frame.pfa + advise_contracts.PFA_EVS] = t0
						addr.near @t0, advise_contracts.d_s_ca_cs
						mem64[stack + frame.pfa + advise_contracts.PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke advise_contracts.cc_push_finding
					end
				end
			end
			goto .cer_always_abi

			.cer_violated:
			invoke advise.sb_begin
			sb = r0
			det = 0             // reuse det as has_part
			t0 = mem64[stack + frame.bad_r]
			t1 = mem64[stack + frame.bad_v]
			t0 |= t1
			if t0 ~= 0 then
				addr.near @a0, advise_contracts.d_s_ct_vreg1
				invoke advise.sb_cstr
				a0 = mem64[stack + frame.bad_r]
				a1 = mem64[stack + frame.bad_v]
				a2 = 0
				invoke advise.sb_reg_mask
				a0 = ')'
				invoke advise.sb_ch
				det = 1
			end
			t0 = mem64[stack + frame.bad_f]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, advise_contracts.d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, advise_contracts.d_s_ct_vflg
				invoke advise.sb_cstr
				det = 1
			end
			t0 = mem64[stack + frame.bad_sm]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, advise_contracts.d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, advise_contracts.d_s_ct_vsm1
				invoke advise.sb_cstr
				a0 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
				invoke advise.sb_u64
				addr.near @a0, advise_contracts.d_s_ct_vsm2
				invoke advise.sb_cstr
				a0 = mem64[cd + sapphire.CT_STACK_MAX]
				invoke advise.sb_u64
				det = 1
			end
			t0 = mem64[ccc + advise_contracts.CCC_NET_MISMATCH]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, advise_contracts.d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, advise_contracts.d_s_ct_vsn1
				invoke advise.sb_cstr
				a0 = mem64[ccc + advise_contracts.CCC_ACT_NET]
				invoke advise.sb_i64
				addr.near @a0, advise_contracts.d_s_ct_vsn2
				invoke advise.sb_cstr
				a0 = mem64[ccc + advise_contracts.CCC_EXP_NET]
				invoke advise.sb_i64
				det = 1
			end
			t0 = mem64[ccc + advise_contracts.CCC_RET_IN_NR]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, advise_contracts.d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, advise_contracts.d_s_ct_vnr
				invoke advise.sb_cstr
			end
			t0 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, advise_contracts.d_s_semi
					invoke advise.sb_cstr
				end
				t0 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
				match t0
					when 1 then
						addr.near @a0, advise_contracts.d_s_ct_read_unspec
						invoke advise.sb_cstr
						t0 = mem64[ccc + advise_contracts.CCC_READ_VIOL_MASK]
						if t0 ~= 0 then
							a0 = ' '
							invoke advise.sb_ch
							a0 = mem64[ccc + advise_contracts.CCC_READ_VIOL_MASK]
							a1 = 0
							a2 = 0
							invoke advise.sb_reg_mask
						end
						det = mem64[ccc + advise_contracts.CCC_READ_VIOL_ST]
						if det ~= 0 then
							t0 = mem64[det + sapphire.SN_FILE]
							mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_FILE] = t0
							t0 = mem64[det + sapphire.SN_LINE]
							mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_LINE] = t0
							addr.near @a0, advise_contracts.d_s_ct_at
							invoke advise.sb_cstr
							a0 = mem64[det + sapphire.SN_FILE]
							if a0 ~= 0 then
								invoke advise.sb_cstr
							end
							a0 = ':'
							invoke advise.sb_ch
							a0 = mem64[det + sapphire.SN_LINE]
							invoke advise.sb_u64
							// Check if all violating registers share a single unambiguous clobbering callee
							a0 = mem64[ccc + advise_contracts.CCC_READ_VIOL_MASK]
							a1 = mem64[ccc + advise_contracts.CCC_VIOL_CLOB]
							det = 0
							mod_nm = 0
							a2 = 1
							a3 = 32
							while a3 ~= 0 do
								t0 = a0
								t0 &= 1
								if t0 ~= 0 then
									t0 = mem64[a1]
									if t0 <=u 1 then
										a2 = 0
										goto .cer_clob_done
									end
									if det == 0 then
										det = t0
										mod_nm = mem64[a1 + 8]
									elseif det ~= t0 then
										a2 = 0
										goto .cer_clob_done
									end
								end
								a0 >>= 1
								a1 += 16
								a3 -= 1
							end
							.cer_clob_done:
							if a2 ~= 0 then
								if det ~= 0 then
									if mod_nm ~= 0 then
										t0:32 = mem8[mod_nm]
										if t0 ~= 0 then
											t0 = mem64[det + sapphire.SN_FILE]
											if t0 ~= 0 then
												mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_FILE] = t0
											end
											t0 = mem64[det + sapphire.SN_LINE]
											mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_LINE] = t0
											mem64[stack + frame.pcla + advise_contracts.PCLA_CAUSE_SYM] = mod_nm
											addr.near @a0, advise_contracts.d_s_ct_clob1
											invoke advise.sb_cstr
											a0 = mod_nm
											invoke advise.sb_cstr
											addr.near @a0, advise_contracts.d_s_ct_clob2
											invoke advise.sb_cstr
											a0 = mem64[det + sapphire.SN_LINE]
											invoke advise.sb_u64
											a0 = ')'
											invoke advise.sb_ch
										end
									end
								end
							end
						end
					when 2 then
						addr.near @a0, advise_contracts.d_s_ct_call_input
						invoke advise.sb_cstr
					when 3 then
						addr.near @a0, advise_contracts.d_s_ct_output_missing
						invoke advise.sb_cstr
					when 7 then
						addr.near @a0, advise_contracts.d_s_ct_cleanup
						invoke advise.sb_cstr
					when 6 then
						addr.near @a0, advise_contracts.d_s_ct_missing_args
						invoke advise.sb_cstr
					when 5 then
						addr.near @a0, advise_contracts.d_s_ct_preserve
						invoke advise.sb_cstr
					when 8 then
						addr.near @a0, advise_contracts.d_s_ct_underflow
						invoke advise.sb_cstr
					when 9 then
						addr.near @a0, advise_contracts.d_s_ct_ret_stack
						invoke advise.sb_cstr
					when 10 then
						addr.near @a0, advise_contracts.d_s_ct_call_underflow
						invoke advise.sb_cstr
					when 11 then
						addr.near @a0, advise_contracts.d_s_ct_tail_frame
						invoke advise.sb_cstr
					when 12 then
						addr.near @a0, advise_contracts.d_s_ct_tail_footprint
						invoke advise.sb_cstr
					when 13 then
						addr.near @a0, advise_contracts.d_s_artifact
						invoke advise.sb_cstr
						t0 = mem64[ccc + advise_contracts.CCC_ARTIFACT_BAD]
						t0 &= 1
						if t0 ~= 0 then
							addr.near @a0, advise_contracts.d_s_art_calls
							invoke advise.sb_cstr
						end
						t0 = mem64[ccc + advise_contracts.CCC_ARTIFACT_BAD]
						t0 &= 2
						if t0 ~= 0 then
							addr.near @a0, advise_contracts.d_s_art_syscalls
							invoke advise.sb_cstr
						end
						t0 = mem64[ccc + advise_contracts.CCC_ARTIFACT_BAD]
						t0 &= 4
						if t0 ~= 0 then
							addr.near @a0, advise_contracts.d_s_art_allocs
							invoke advise.sb_cstr
						end
						t0 = mem64[ccc + advise_contracts.CCC_ARTIFACT_BAD]
						t0 &= 8
						if t0 ~= 0 then
							addr.near @a0, advise_contracts.d_s_art_spills
							invoke advise.sb_cstr
						end
					else
						addr.near @a0, advise_contracts.d_s_ct_cb_viol
						invoke advise.sb_cstr
				end
			end
			a0 = sb
			invoke advise.sb_end
			det = r0

			// Format actual clobber mask + stack stats for structured JSON output
			invoke advise.sb_begin
			sb = r0
			a0 = mem64[ccc + advise_contracts.CCC_ACT_REGS]
			a1 = mem64[ccc + advise_contracts.CCC_ACT_VECS]
			a2 = mem64[ccc + advise_contracts.CCC_ACT_FLAGS]
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.pcla + advise_contracts.PCLA_ACT_CLOB] = r0
			t0 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
			mem64[stack + frame.pcla + advise_contracts.PCLA_PEAK_STACK] = t0
			t0 = mem64[ccc + advise_contracts.CCC_ACT_NET]
			mem64[stack + frame.pcla + advise_contracts.PCLA_STACK_NET] = t0
			t0 = 1
			mem64[stack + frame.pcla + advise_contracts.PCLA_HAS_STATS] = t0

			// Compute safe portable repair suggestion (and FixEdits when --fix-contracts is set)
			a0 = ccc
			a1 = mem64[stack + frame.bad_r]
			a2 = mem64[stack + frame.bad_v]
			a3 = mem64[stack + frame.bad_f]
			a4 = mem64[stack + frame.bad_sm]
			invoke try_build_contract_repair
			mem64[stack + frame.pcla + advise_contracts.PCLA_REPAIR] = r0

			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			mod_nm = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[ccc + advise_contracts.CCC_CTX]
			mem64[stack + frame.pcla + advise_contracts.PCLA_CTX] = t0
			addr.near @t0, advise_contracts.s_st_viol
			mem64[stack + frame.pcla + advise_contracts.PCLA_STATUS] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_MOD] = mod_nm
			t0 = mem64[cd + sapphire.CT_NAME]
			mem64[stack + frame.pcla + advise_contracts.PCLA_SYM] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pcla + advise_contracts.PCLA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pcla + advise_contracts.PCLA_LINE] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_DETAIL] = det
			addr_stack @a0, frame.pcla
			invoke advise_contracts.print_contract_line

			addr.near @a0, advise_contracts.d_r_cviol
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .cer_always_abi
			end
			a0 = mem64[cd + sapphire.CT_FILE]
			a1 = mem64[cd + sapphire.CT_LINE]
			addr.near @a2, advise_contracts.d_r_cviol
			invoke advise.is_suppressed_at
			if r0 ~= 0 then
				goto .cer_always_abi
			end

			invoke advise.sb_begin
			sb = r0
			addr.near @a0, advise_contracts.d_s_cv_m1
			invoke advise.sb_cstr
			a0 = mod_nm
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = mem64[cd + sapphire.CT_NAME]
			invoke advise.sb_cstr
			addr.near @a0, advise_contracts.d_s_cv_m2
			invoke advise.sb_cstr
			a0 = det
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.msg] = r0

			invoke advise.sb_begin
			sb = r0
			a0 = mem64[ccc + advise_contracts.CCC_ACT_REGS]
			a1 = mem64[ccc + advise_contracts.CCC_ACT_VECS]
			a2 = mem64[ccc + advise_contracts.CCC_ACT_FLAGS]
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.act] = r0

			invoke advise.sb_begin
			sb = r0
			a0 = mem64[stack + frame.perm_r]
			a1 = mem64[stack + frame.perm_v]
			a2 = mem64[cd + sapphire.CT_FLAGS]
			a2 &= sapphire.CT_FLG_CLOB_FLAGS
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.can] = r0

			t0 = mem64[ccc + advise_contracts.CCC_CTX]
			mem64[stack + frame.pfa + advise_contracts.PFA_CTX] = t0
			addr.near @t0, advise_contracts.d_r_cviol
			mem64[stack + frame.pfa + advise_contracts.PFA_RULE] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pfa + advise_contracts.PFA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pfa + advise_contracts.PFA_LINE] = t0
			t0 = mem64[stack + frame.msg]
			mem64[stack + frame.pfa + advise_contracts.PFA_MSG] = t0
			t0 = mem64[stack + frame.act]
			mem64[stack + frame.pfa + advise_contracts.PFA_ACT] = t0
			t0 = mem64[stack + frame.can]
			mem64[stack + frame.pfa + advise_contracts.PFA_CAN] = t0
			mem64[stack + frame.pfa + advise_contracts.PFA_EVS] = det
			addr.near @t0, advise_contracts.d_s_cv_cs
			mem64[stack + frame.pfa + advise_contracts.PFA_CS] = t0
			addr_stack @a0, frame.pfa
			invoke advise_contracts.cc_push_finding
			goto .cer_always_abi

			.cer_unproven:
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 ~= 0 then
				det = mem64[ccc + advise_contracts.CCC_UNPROV_RSN]
				addr.near @t0, advise_contracts.d_s_ct_steps
				if det == t0 then
					invoke advise.sb_begin
					sb = r0
					a0 = det
					invoke advise.sb_cstr
					addr.near @a0, advise_contracts.d_s_ct_s1
					invoke advise.sb_cstr
					a0 = mem64[ccc + advise_contracts.CCC_STEPS]
					invoke advise.sb_u64
					addr.near @a0, advise_contracts.d_s_ct_s2
					invoke advise.sb_cstr
					a0 = mem64[ccc + advise_contracts.CCC_POOL_LEN]
					invoke advise.sb_u64
					addr.near @a0, advise_contracts.d_s_ct_s3
					invoke advise.sb_cstr
					a0 = mem64[ccc + advise_contracts.CCC_EDGES]
					invoke advise.sb_u64
					addr.near @a0, advise_contracts.d_s_ct_slim
					invoke advise.sb_cstr
					a0 = mem64[ccc + advise_contracts.CCC_STEP_LIMIT]
					invoke advise.sb_u64
					addr.near @a0, advise_contracts.d_s_ct_shint
					invoke advise.sb_cstr
					a0 = sb
					invoke advise.sb_end
					det = r0
				end
			else
				addr.near @det, advise_contracts.d_s_ct_noret
			end
			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			mod_nm = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[ccc + advise_contracts.CCC_CTX]
			mem64[stack + frame.pcla + advise_contracts.PCLA_CTX] = t0
			addr.near @t0, advise_contracts.s_st_unpr
			mem64[stack + frame.pcla + advise_contracts.PCLA_STATUS] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_MOD] = mod_nm
			t0 = mem64[cd + sapphire.CT_NAME]
			mem64[stack + frame.pcla + advise_contracts.PCLA_SYM] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pcla + advise_contracts.PCLA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pcla + advise_contracts.PCLA_LINE] = t0
			mem64[stack + frame.pcla + advise_contracts.PCLA_DETAIL] = det
			addr_stack @a0, frame.pcla
			invoke advise_contracts.print_contract_line

			addr.near @a0, advise_contracts.d_r_cunpr
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .cer_always_abi
			end
			a0 = mem64[cd + sapphire.CT_FILE]
			a1 = mem64[cd + sapphire.CT_LINE]
			addr.near @a2, advise_contracts.d_r_cunpr
			invoke advise.is_suppressed_at
			if r0 ~= 0 then
				goto .cer_always_abi
			end

			invoke advise.sb_begin
			sb = r0
			addr.near @a0, advise_contracts.d_s_cu_m1
			invoke advise.sb_cstr
			a0 = mod_nm
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = mem64[cd + sapphire.CT_NAME]
			invoke advise.sb_cstr
			addr.near @a0, advise_contracts.d_s_cv_m2
			invoke advise.sb_cstr
			a0 = det
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.msg] = r0

			t0 = mem64[ccc + advise_contracts.CCC_CTX]
			mem64[stack + frame.pfa + advise_contracts.PFA_CTX] = t0
			addr.near @t0, advise_contracts.d_r_cunpr
			mem64[stack + frame.pfa + advise_contracts.PFA_RULE] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pfa + advise_contracts.PFA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pfa + advise_contracts.PFA_LINE] = t0
			t0 = mem64[stack + frame.msg]
			mem64[stack + frame.pfa + advise_contracts.PFA_MSG] = t0
			mem64[stack + frame.pfa + advise_contracts.PFA_ACT] = det
			addr.near @t0, advise_contracts.d_s_cu_can
			mem64[stack + frame.pfa + advise_contracts.PFA_CAN] = t0
			mem64[stack + frame.pfa + advise_contracts.PFA_EVS] = det
			addr.near @t0, advise_contracts.d_s_cu_cs
			mem64[stack + frame.pfa + advise_contracts.PFA_CS] = t0
			addr_stack @a0, frame.pfa
			invoke advise_contracts.cc_push_finding

			// Always emit fatal ABI safety findings (x18 write & red-zone violation) even if contract was VIOLATED or UNPROVEN
			.cer_always_abi:
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 ~= 0 then
				goto .cer_done
			end

			// 1. Platform register x18 write / clobber declaration on darwin_a64 & win64_a64
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_DARWIN_A64 then
				goto .cer_x18_chk
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				.cer_x18_chk:
				t1 = mem64[ccc + advise_contracts.CCC_WROTE_X18_ST]
				a0 = mem64[stack + frame.perm_r]
				movi @a1, 1 << 18
				a0 &= a1
				t0 = t1
				t0 |= a0
				if t0 ~= 0 then
					addr.near @a0, advise_contracts.d_r_x18
					invoke advise.is_rule_hidden
					if r0 == 0 then
						t1 = mem64[ccc + advise_contracts.CCC_WROTE_X18_ST]
						if t1 ~= 0 then
							a0 = mem64[t1 + sapphire.SN_FILE]
							a1 = mem64[t1 + sapphire.SN_LINE]
						else
							a0 = mem64[cd + sapphire.CT_FILE]
							a1 = mem64[cd + sapphire.CT_LINE]
						end
						mem64[stack + frame.pfa + advise_contracts.PFA_FILE] = a0
						mem64[stack + frame.pfa + advise_contracts.PFA_LINE] = a1
						addr.near @a2, advise_contracts.d_r_x18
						invoke advise.is_suppressed_at
						if r0 == 0 then
							t0 = mem64[ccc + advise_contracts.CCC_CTX]
							mem64[stack + frame.pfa + advise_contracts.PFA_CTX] = t0
							addr.near @t0, advise_contracts.d_r_x18
							mem64[stack + frame.pfa + advise_contracts.PFA_RULE] = t0
							addr.near @t0, advise_contracts.d_s_x18_msg
							mem64[stack + frame.pfa + advise_contracts.PFA_MSG] = t0
							addr.near @t0, advise_contracts.d_s_x18_act
							mem64[stack + frame.pfa + advise_contracts.PFA_ACT] = t0
							addr.near @t0, advise_contracts.d_s_x18_can
							mem64[stack + frame.pfa + advise_contracts.PFA_CAN] = t0
							addr.near @t0, advise_contracts.d_s_x18_evs
							mem64[stack + frame.pfa + advise_contracts.PFA_EVS] = t0
							addr.near @t0, advise_contracts.d_s_x18_cs
							mem64[stack + frame.pfa + advise_contracts.PFA_CS] = t0
							addr_stack @a0, frame.pfa
							invoke advise_contracts.cc_push_finding
						end
					end
				end
			end

			// 2. Red-zone violation (access below sp/rsp outside ABI red zone)
			t1 = mem64[ccc + advise_contracts.CCC_REDZONE_ST]
			if t1 ~= 0 then
				addr.near @a0, advise_contracts.d_r_redzone
				invoke advise.is_rule_hidden
				if r0 == 0 then
					t1 = mem64[ccc + advise_contracts.CCC_REDZONE_ST]
					a0 = mem64[t1 + sapphire.SN_FILE]
					a1 = mem64[t1 + sapphire.SN_LINE]
					mem64[stack + frame.pfa + advise_contracts.PFA_FILE] = a0
					mem64[stack + frame.pfa + advise_contracts.PFA_LINE] = a1
					addr.near @a2, advise_contracts.d_r_redzone
					invoke advise.is_suppressed_at
					if r0 == 0 then
						t0 = mem64[ccc + advise_contracts.CCC_CTX]
						mem64[stack + frame.pfa + advise_contracts.PFA_CTX] = t0
						addr.near @t0, advise_contracts.d_r_redzone
						mem64[stack + frame.pfa + advise_contracts.PFA_RULE] = t0
						addr.near @t0, advise_contracts.d_s_rz_msg
						mem64[stack + frame.pfa + advise_contracts.PFA_MSG] = t0
						addr.near @t0, advise_contracts.d_s_rz_act
						mem64[stack + frame.pfa + advise_contracts.PFA_ACT] = t0
						addr.near @t0, advise_contracts.d_s_rz_can
						mem64[stack + frame.pfa + advise_contracts.PFA_CAN] = t0
						addr.near @t0, advise_contracts.d_s_rz_evs
						mem64[stack + frame.pfa + advise_contracts.PFA_EVS] = t0
						addr.near @t0, advise_contracts.d_s_rz_cs
						mem64[stack + frame.pfa + advise_contracts.PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke advise_contracts.cc_push_finding
					end
				end
			end

			.cer_done:
		end
		ret
	end

// cc_check_redzone(arg0=ContractCheckCtx*) — detects memory accesses below ABI red zone
align 4
cc_check_redzone:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, ops @ abi.s2, i @ abi.s3, rz_lim @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ccc = a0
			t0 = mem64[ccc + advise_contracts.CCC_REDZONE_ST]
			if t0 ~= 0 then
				goto .ccrz_done
			end
			t0 = mem64[ccc + advise_contracts.CCC_CD]
			t0 = mem64[t0 + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 ~= 0 then
				goto .ccrz_done
			end
			t0 = mem64[ccc + advise_contracts.CCC_PROFILE]
			rz_lim = mem64[t0 + sapphire.AP_RED_ZONE]
			rz_lim = -rz_lim
			st = mem64[ccc + advise_contracts.CCC_ST]
			ops = mem64[ccc + advise_contracts.CCC_OPS]
			t0 = mem64[ccc + advise_contracts.CCC_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				i = 0
				t1 = mem64[ccc + advise_contracts.CCC_NOPS]
				while i <s t1 do
					t0 = i
					a0 = a64_enc.AO_SIZE
					t0 *= a0
					t0 += ops
					a0:32 = mem16[t0 + a64_enc.AO_KIND]
					if a0 == a64_enc.AOP_MEM then
						a0 = mem64[t0 + a64_enc.AO_B]
						if a0 == 31 then
							// Only AMEM_OFF accesses [sp + off] without pre-decrementing sp
							a0:32 = mem16[t0 + a64_enc.AO_A]
							if a0 == a64_enc.AMEM_OFF then
								a1 = mem64[t0 + a64_enc.AO_E]
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 ~= 0 then
										if r0 <s rz_lim then
											mem64[ccc + advise_contracts.CCC_REDZONE_ST] = st
											goto .ccrz_done
										end
									end
								end
							end
						end
					end
					i += 1
					t1 = mem64[ccc + advise_contracts.CCC_NOPS]
				end
			else
				// x86-64: skip ONLY lea (address calculation, not a memory access); check all real XOP_MEM operands (incl. push/pop/call [rsp-off]!)
				a0 = mem64[ccc + advise_contracts.CCC_MNEM]
				addr.near @a1, advise_contracts.d_xm_lea
				invoke sys.streq
				if r0 ~= 0 then
					goto .ccrz_done
				end
				// For `pop [rsp + disp]`, hardware increments rsp by 8 BEFORE computing EA -> effective disp = disp + 8
				a0 = mem64[ccc + advise_contracts.CCC_MNEM]
				addr.near @a1, advise.xm_pop
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_PROFILE]
				t0 = mem64[t0 + sapphire.AP_WORD]
				rz_lim -= t0
				end
				i = 0
				t1 = mem64[ccc + advise_contracts.CCC_NOPS]
				while i <s t1 do
					t0 = i
					a0 = x86_enc.XO_SIZE
					t0 *= a0
					t0 += ops
					a0:32 = mem8[t0 + x86_enc.XO_KIND]
					if a0 == x86_enc.XOP_MEM then
						a0 = mem64[t0 + x86_enc.XO_BASE_CLS]
						t1 = mem64[ccc + advise_contracts.CCC_X86_GP]
						if a0 == t1 then
							a0 = mem64[t0 + x86_enc.XO_BASE_NUM]
							if a0 == 4 then
								a0:32 = mem8[t0 + x86_enc.XO_IDX_CLS]
								if a0 == 0 then
									a1 = mem64[t0 + x86_enc.XO_DISP]
									if a1 ~= 0 then
										a0 = st
										invoke advise.eval_pure_i64
										if r1 ~= 0 then
											if r0 <s rz_lim then
												mem64[ccc + advise_contracts.CCC_REDZONE_ST] = st
												goto .ccrz_done
											end
										end
									end
								end
							end
						end
					end
					i += 1
					t1 = mem64[ccc + advise_contracts.CCC_NOPS]
				end
			end
			.ccrz_done:
		end
		ret
	end

align 4
align 4
// sym_matches_only(arg0=mod_name_cstr, arg1=sym_name_cstr) -> ret0=1 if matches any --only entry
sym_matches_only:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let mod_nm @ abi.s0, sym_nm @ abi.s1, idx @ abi.s2, cnt @ abi.s3, pat @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			mod_nm = a0
			sym_nm = a1
			cnt = mem64[state + sapphire.ST_ONLY_LEN]
			idx = 0
			while idx <u cnt do
				t0 = mem64[state + sapphire.ST_ONLY_SYMS]
				pat = mem64[t0 + idx * 8]
				// 1. Direct match against sym_name
				a0 = pat
				a1 = sym_nm
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .smo_ret
				end
				// 2. Qualified match against mod_name.sym_name
				if mod_nm ~= 0 then
					a0 = pat
					a1 = mod_nm
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						a0 = mod_nm
						invoke sys.strlen
						t0 = pat
						t0 += r0
						t1:32 = mem8[t0]
						if t1:32 == '.' then
							a0 = t0
							a0 += 1
							a1 = sym_nm
							invoke sys.streq
							if r0 ~= 0 then
								r0 = 1
								goto .smo_ret
							end
						end
					end
				end
				idx += 1
			end
			r0 = 0
			.smo_ret:
		end
		ret
	end

align 4
// lift_gp_mask_portable(arg0=gp_mask, arg1=flags_bit) -> ret0=cstr (or 0 if non-volatile/non-portable reg present)
lift_gp_mask_portable:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let mask @ abi.s0, flg @ abi.s1, sb @ abi.s2, tbl @ abi.s3, any @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vol_m: u64, roles: u64, extra_m: u64), align 16
			mask = a0
			flg = a1
			any = 0

			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == 0 then
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					t0 = sapphire.ABI_AAPCS64
				else
					t0 = sapphire.ABI_SYSV_X64
				end
			end
			a0 = t0
			invoke sapphire.abi_profile
			t1 = mem64[r0 + sapphire.AP_VOLATILE_GP]
			mem64[stack + frame.vol_m] = t1
			t0 = mem64[r0 + sapphire.AP_ROLES]
			t0 += r0
			mem64[stack + frame.roles] = t0

			// Hard safety check: reject any non-volatile / callee-saved / platform-reserved register
			t0 = mem64[stack + frame.vol_m]
			t0 = ~t0
			t0 &= mask
			if t0 ~= 0 then
				r0 = 0
				goto .lmp_ret
			end

			// Determine which physical registers have a portable spelling by
			// walking the same role map used by the assembler and ABI inspector.
			addr.near @tbl, advise_contracts.tbl_lift
			t0 = 0
			.lmp_named:
			t1 = mem64[tbl + 8]
			if t1 ~= 0 then
				t1 = mem64[tbl]
				a0 = mem64[stack + frame.roles]
				t1:32 = mem8[a0 + t1]
				if t1 <u 32 then
					addr.near @a0, advise.d_bit32_tbl
					t1:32 = mem32[a0 + t1 * 4]
					t0 |= t1
				end
				tbl += 16
				goto .lmp_named
			end
			t0 = ~t0
			mem64[stack + frame.extra_m] = t0
			addr.near @tbl, advise_contracts.tbl_lift

			if mask == 0 then
				if flg == 0 then
					addr.near @r0, advise_contracts.d_s_ct_none
					goto .lmp_ret
				end
			end

			invoke advise.sb_begin
			sb = r0

			if mask ~= 0 then
				// Collapse to abi.volatile_gp if full volatile mask or any extra AArch64 volatile reg is used
				t0 = mem64[stack + frame.vol_m]
				t1 = mem64[stack + frame.extra_m]
				t1 &= mask
				if mask == t0 then
					addr.near @a0, advise_contracts.d_s_ct_volgp
					invoke advise.sb_cstr
					any = 1
				elseif t1 ~= 0 then
					addr.near @a0, advise_contracts.d_s_ct_volgp
					invoke advise.sb_cstr
					any = 1
				else
					// Popcount: if >= 7 volatile GP bits, prefer canonical abi.volatile_gp
					t0 = mask
					t1 = 0
					while t0 ~= 0 do
						a0 = t0
						a0 &= 1
						t1 += a0
						t0 >>= 1
					end
					if t1 >=u 7 then
						addr.near @a0, advise_contracts.d_s_ct_volgp
						invoke advise.sb_cstr
						any = 1
					else
						// Argument names take precedence over aliased return registers.
						.lmp_tbl_lp:
						t0 = mem64[tbl + 8]
						if t0 == 0 then
							goto .lmp_tbl_done
						end
						t0 = mem64[tbl]
						t1 = mem64[stack + frame.roles]
						t0:32 = mem8[t1 + t0]
						if t0 >=u 32 then
							goto .lmp_next
						end
						addr.near @t1, advise.d_bit32_tbl
						t0:32 = mem32[t1 + t0 * 4]
						t1 = mask
						t1 &= t0
						if t1 ~= 0 then
							t1 = t0
							t1 = ~t1
							mask &= t1
							if any ~= 0 then
								addr.near @a0, advise_contracts.d_s_ct_comma
								invoke advise.sb_cstr
							end
							a0 = mem64[tbl + 8]
							a0 += tbl
							invoke advise.sb_cstr
							any = 1
						end
						.lmp_next:
						tbl += 16
						goto .lmp_tbl_lp
						.lmp_tbl_done:
					end
				end
			end

			if flg ~= 0 then
				if any ~= 0 then
					addr.near @a0, advise_contracts.d_s_ct_comma
					invoke advise.sb_cstr
				end
				addr.near @a0, advise_contracts.d_s_ct_flags
				invoke advise.sb_cstr
			end

			a0 = sb
			invoke advise.sb_end
			.lmp_ret:
		end
		ret
	end

align 4
// try_build_contract_repair(arg0=ccc, arg1=bad_r, arg2=bad_v, arg3=bad_f, arg4=bad_sm) -> ret0=repair_cstr_or_0
try_build_contract_repair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, cd @ abi.s1, lifted @ abi.s2, rep_s @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bad_r: u64, bad_f: u64, bad_sm: u64, need_clob: u64, src: u64, slen: u64, pos: u64, lnum: u64, lstart: u64, lend: u64, cstart: u64, found_clob: u64, found_sm: u64, end_line_off: u64, fe: u8[48]), align 16
			ccc = a0
			mem64[stack + frame.bad_r] = a1
			mem64[stack + frame.bad_f] = a3
			mem64[stack + frame.bad_sm] = a4
			cd = mem64[ccc + advise_contracts.CCC_CD]

			// Hard safety preconditions: reject any body/ABI/vector/stack_net bug
			if a2 ~= 0 then
				r0 = 0
				goto .tbcr_ret
			end
			t0 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
			t1 = mem64[ccc + advise_contracts.CCC_NET_MISMATCH]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_RET_IN_NR]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_WROTE_X18_ST]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_REDZONE_ST]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_NOSHADOW_ST]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_UNALIGNED_ST]
			t0 |= t1
			if t0 ~= 0 then
				r0 = 0
				goto .tbcr_ret
			end

			t0 = mem64[stack + frame.bad_r]
			t1 = mem64[stack + frame.bad_f]
			t0 |= t1
			mem64[stack + frame.need_clob] = t0
			t1 = mem64[stack + frame.bad_sm]
			t0 |= t1
			if t0 == 0 then
				r0 = 0
				goto .tbcr_ret
			end

			lifted = 0
			t0 = mem64[stack + frame.need_clob]
			if t0 ~= 0 then
				t1 = mem64[cd + sapphire.CT_CLOB_VEC]
				if t1 ~= 0 then
					r0 = 0
					goto .tbcr_ret
				end
				a0 = mem64[cd + sapphire.CT_CLOB_MASK]
				t1 = mem64[stack + frame.bad_r]
				a0 |= t1
				t1 = mem64[cd + sapphire.CT_OUT_MASK]
				t1 = ~t1
				a0 &= t1
				a1 = mem64[cd + sapphire.CT_FLAGS]
				a1 &= sapphire.CT_FLG_CLOB_FLAGS
				t1 = mem64[stack + frame.bad_f]
				a1 |= t1
				invoke lift_gp_mask_portable
				if r0 == 0 then
					goto .tbcr_ret
				end
				lifted = r0
			end

			// Build compact structured repair suggestion string
			invoke advise.sb_begin
			sb = r0
			if lifted ~= 0 then
				addr.near @a0, advise_contracts.d_s_rep_clob
				invoke advise.sb_cstr
				a0 = lifted
				invoke advise.sb_cstr
			end
			t0 = mem64[stack + frame.bad_sm]
			if t0 ~= 0 then
				if lifted ~= 0 then
					addr.near @a0, advise_contracts.d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, advise_contracts.d_s_rep_smax
				invoke advise.sb_cstr
				a0 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
				invoke advise.sb_u64
			end
			a0 = sb
			invoke advise.sb_end
			rep_s = r0

			// If --fix-contracts is enabled, push safe Tier-1 FixEdit(s) onto AdviseCtx
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			movi @t1, sapphire.ADVF_FIX_CONTRACTS
			t0 &= t1
			if t0 == 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			a0 = mem64[cd + sapphire.CT_MOD]
			a1 = mem64[state + sapphire.ST_ADV_FLAGS]
			invoke advise_fix.should_touch_mod
			if r0 == 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			// Refuse weakening contract-repair edits on exported or callback symbols
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_CALLBACK
			if t0 ~= 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			a0 = mem64[cd + sapphire.CT_MOD]
			a1 = mem64[cd + sapphire.CT_NAME]
			invoke advise_lint.is_exported_sym
			if r0 ~= 0 then
				r0 = rep_s
				goto .tbcr_ret
			end

			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_SRC]
			if t0 == 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			mem64[stack + frame.src] = t0
			a0 = t0
			invoke sys.strlen
			mem64[stack + frame.slen] = r0

			// Advance to contract declaration line (1-based)
			t0 = 0
			mem64[stack + frame.pos] = t0
			mem64[stack + frame.found_clob] = t0
			mem64[stack + frame.found_sm] = t0
			mem64[stack + frame.end_line_off] = t0
			t0 = 1
			mem64[stack + frame.lnum] = t0

			.tbcr_line_lp:
			a0 = mem64[stack + frame.pos]
			a1 = mem64[stack + frame.slen]
			if a0 >=u a1 then
				goto .tbcr_scan_done
			end
			mem64[stack + frame.lstart] = a0
			t0 = mem64[stack + frame.src]
			while a0 <u a1 do
				t1:32 = mem8[t0 + a0]
				if t1:32 == 10 then
					break
				end
				a0 += 1
			end
			mem64[stack + frame.lend] = a0
			if a0 <u a1 then
				a0 += 1
			end
			mem64[stack + frame.pos] = a0

			t0 = mem64[stack + frame.lnum]
			t1 = mem64[cd + sapphire.CT_LINE]
			if t0 <=u t1 then
				t0 += 1
				mem64[stack + frame.lnum] = t0
				goto .tbcr_line_lp
			end

			// Skip leading whitespace on this line inside contract block
			a0 = mem64[stack + frame.lstart]
			a1 = mem64[stack + frame.lend]
			t0 = mem64[stack + frame.src]
			while a0 <u a1 do
				t1:32 = mem8[t0 + a0]
				if t1:32 == ' ' then
					a0 += 1
				elseif t1:32 == 9 then
					a0 += 1
				else
					break
				end
			end
			mem64[stack + frame.cstart] = a0

			// Check for `end`
			a2 = t0
			a2 += a0
			a3 = a1
			a3 -= a0
			if a3 >=u 3 then
				t1:32 = mem8[a2]
				if t1:32 == 'e' then
					t1:32 = mem8[a2 + 1]
					if t1:32 == 'n' then
						t1:32 = mem8[a2 + 2]
						if t1:32 == 'd' then
							if a3 == 3 then
								t1 = mem64[stack + frame.lstart]
								mem64[stack + frame.end_line_off] = t1
								goto .tbcr_scan_done
							end
							t1:32 = mem8[a2 + 3]
							if t1:32 <=u 32 then
								t1 = mem64[stack + frame.lstart]
								mem64[stack + frame.end_line_off] = t1
								goto .tbcr_scan_done
							end
						end
					end
				end
			end

			// Check for `clobbers` line when lifted != 0
			if lifted ~= 0 then
				t0 = mem64[stack + frame.found_clob]
				if t0 == 0 then
					a0 = mem64[stack + frame.src]
					t0 = mem64[stack + frame.cstart]
					a0 += t0
					addr.near @a1, advise_contracts.d_s_kw_clob
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						t0 = mem64[stack + frame.cstart]
						t0 += 8
						a1 = mem64[stack + frame.lend]
						if t0 <u a1 then
							a2 = mem64[stack + frame.src]
							t1:32 = mem8[a2 + t0]
							if t1:32 <=u 32 then
								// Compute code end before trailing `//` comment or CR
								a0 = mem64[stack + frame.cstart]
								while a0 <u a1 do
									t1:32 = mem8[a2 + a0]
									if t1:32 == 13 then
										break
									end
									if t1:32 == '/' then
										t0 = a0
										t0 += 1
										if t0 <u a1 then
											t1:32 = mem8[a2 + t0]
											if t1:32 == '/' then
												break
											end
										end
									end
									a0 += 1
								end
								a3 = mem64[stack + frame.cstart]
								while a0 >u a3 do
									t0 = a0
									t0 -= 1
									t1:32 = mem8[a2 + t0]
									if t1:32 == ' ' then
										a0 = t0
									elseif t1:32 == 9 then
										a0 = t0
									else
										break
									end
								end
								mem64[stack + frame.fe + advise_fix.FE_END_OFF] = a0
								invoke advise.sb_begin
								sb = r0
								addr.near @a0, advise_contracts.d_s_rep_clob2
								invoke advise.sb_cstr
								a0 = lifted
								invoke advise.sb_cstr
								a0 = sb
								invoke advise.sb_end
								mem64[stack + frame.fe + advise_fix.FE_REP_PTR] = r0
								a0 := r0
								invoke sys.strlen
								mem64[stack + frame.fe + advise_fix.FE_REP_LEN] = r0
								t0 = mem64[cd + sapphire.CT_FILE]
								mem64[stack + frame.fe + advise_fix.FE_FILE] = t0
								t0 = mem64[stack + frame.cstart]
								mem64[stack + frame.fe + advise_fix.FE_START_OFF] = t0
								t0 = 1
								mem64[stack + frame.fe + advise_fix.FE_TIER] = t0
								mem64[stack + frame.found_clob] = t0
								a0 = mem64[ccc + advise_contracts.CCC_CTX]
								addr_stack @a1, frame.fe
								invoke advise_fix.push_edit
							end
						end
					end
				end
			end

			// Check for `stack_max` line when bad_sm != 0
			t0 = mem64[stack + frame.bad_sm]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.found_sm]
				if t0 == 0 then
					a0 = mem64[stack + frame.src]
					t0 = mem64[stack + frame.cstart]
					a0 += t0
					addr.near @a1, advise_contracts.d_s_kw_smax
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						t0 = mem64[stack + frame.cstart]
						t0 += 9
						a1 = mem64[stack + frame.lend]
						if t0 <u a1 then
							a2 = mem64[stack + frame.src]
							t1:32 = mem8[a2 + t0]
							if t1:32 <=u 32 then
								a0 = mem64[stack + frame.cstart]
								while a0 <u a1 do
									t1:32 = mem8[a2 + a0]
									if t1:32 == 13 then
										break
									end
									if t1:32 == '/' then
										t0 = a0
										t0 += 1
										if t0 <u a1 then
											t1:32 = mem8[a2 + t0]
											if t1:32 == '/' then
												break
											end
										end
									end
									a0 += 1
								end
								a3 = mem64[stack + frame.cstart]
								while a0 >u a3 do
									t0 = a0
									t0 -= 1
									t1:32 = mem8[a2 + t0]
									if t1:32 == ' ' then
										a0 = t0
									elseif t1:32 == 9 then
										a0 = t0
									else
										break
									end
								end
								mem64[stack + frame.fe + advise_fix.FE_END_OFF] = a0
								invoke advise.sb_begin
								sb = r0
								addr.near @a0, advise_contracts.d_s_rep_smax
								invoke advise.sb_cstr
								a0 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
								invoke advise.sb_u64
								a0 = sb
								invoke advise.sb_end
								mem64[stack + frame.fe + advise_fix.FE_REP_PTR] = r0
								a0 := r0
								invoke sys.strlen
								mem64[stack + frame.fe + advise_fix.FE_REP_LEN] = r0
								t0 = mem64[cd + sapphire.CT_FILE]
								mem64[stack + frame.fe + advise_fix.FE_FILE] = t0
								t0 = mem64[stack + frame.cstart]
								mem64[stack + frame.fe + advise_fix.FE_START_OFF] = t0
								t0 = 1
								mem64[stack + frame.fe + advise_fix.FE_TIER] = t0
								mem64[stack + frame.found_sm] = t0
								a0 = mem64[ccc + advise_contracts.CCC_CTX]
								addr_stack @a1, frame.fe
								invoke advise_fix.push_edit
							end
						end
					end
				end
			end

			t0 = mem64[stack + frame.lnum]
			t0 += 1
			mem64[stack + frame.lnum] = t0
			goto .tbcr_line_lp

			.tbcr_scan_done:
			// If contract omitted `clobbers` clause completely, insert before `end`
			if lifted ~= 0 then
				t0 = mem64[stack + frame.found_clob]
				if t0 == 0 then
					t1 = mem64[stack + frame.end_line_off]
					if t1 ~= 0 then
						invoke advise.sb_begin
						sb = r0
						a0 = 9
						invoke advise.sb_ch
						addr.near @a0, advise_contracts.d_s_rep_clob2
						invoke advise.sb_cstr
						a0 = lifted
						invoke advise.sb_cstr
						a0 = 10
						invoke advise.sb_ch
						a0 = sb
						invoke advise.sb_end
						mem64[stack + frame.fe + advise_fix.FE_REP_PTR] = r0
						a0 := r0
						invoke sys.strlen
						mem64[stack + frame.fe + advise_fix.FE_REP_LEN] = r0
						t0 = mem64[cd + sapphire.CT_FILE]
						mem64[stack + frame.fe + advise_fix.FE_FILE] = t0
						t0 = mem64[stack + frame.end_line_off]
						mem64[stack + frame.fe + advise_fix.FE_START_OFF] = t0
						mem64[stack + frame.fe + advise_fix.FE_END_OFF] = t0
						t0 = 1
						mem64[stack + frame.fe + advise_fix.FE_TIER] = t0
						a0 = mem64[ccc + advise_contracts.CCC_CTX]
						addr_stack @a1, frame.fe
						invoke advise_fix.push_edit
					end
				end
			end

			r0 = rep_s
			.tbcr_ret:
		end
		ret
	end

align 4
// cc_capture_query_state(arg0=ContractCheckCtx*) — snapshots converged state for `query state` or `scaffold contract`
cc_capture_query_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, qline @ abi.s1, qout @ abi.s2, best_slot @ abi.s3, best_line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gen: u64, st_idx: u64, st_len: u64, best_fid: u64), align 16
			ccc = a0
			qline = mem64[state + sapphire.ST_QUERY_LINE]
			qout = mem64[state + sapphire.ST_QUERY_OUT]
			if qout == 0 then
				goto .ccqs_ret
			end
			// Mode -1: contract inference summary snapshot
			t0 = -1
			if qline == t0 then
				t0 = 1
				mem64[qout + advise_contracts.QSO_FOUND] = t0
				a0 = mem64[ccc + advise_contracts.CCC_CD]
				a0 = mem64[a0 + sapphire.CT_MOD]
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_NAME]
				mem64[qout + advise_contracts.QSO_MOD] = t0
				a0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[a0 + sapphire.CT_NAME]
				mem64[qout + advise_contracts.QSO_SYM] = t0
				t0 = mem64[ccc + advise_contracts.CCC_ACT_REGS]
				mem64[qout + advise_contracts.QSO_ACT_REGS] = t0
				t0 = mem64[ccc + advise_contracts.CCC_ACT_VECS]
				mem64[qout + advise_contracts.QSO_ACT_VECS] = t0
				t0 = mem64[ccc + advise_contracts.CCC_ACT_FLAGS]
				mem64[qout + advise_contracts.QSO_ACT_FLAGS] = t0
				t0 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
				mem64[qout + advise_contracts.QSO_PEAK_STACK] = t0
				t0 = mem64[ccc + advise_contracts.CCC_ACT_NET]
				mem64[qout + advise_contracts.QSO_ACT_NET] = t0
				t0 = mem64[ccc + advise_contracts.CCC_SAW_RET]
				mem64[qout + advise_contracts.QSO_SAW_RET] = t0
				t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
				mem64[qout + advise_contracts.QSO_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_UNPROV_RSN]
				mem64[qout + advise_contracts.QSO_UNPROV_RSN] = t0
				goto .ccqs_ret
			end

			// Mode > 0: capture live CCC_CUR + CCC_CUR_CLOB at current statement `st` when root-file line <= qline
			a0 = mem64[ccc + advise_contracts.CCC_ST]
			if a0 == 0 then
				goto .ccqs_ret
			end
			t0 = mem64[a0 + sapphire.SN_MOD]
			if t0 ~= 0 then
				goto .ccqs_ret
			end
			best_line = mem64[a0 + sapphire.SN_LINE]
			if best_line == 0 then
				goto .ccqs_ret
			end
			if best_line >u qline then
				goto .ccqs_ret
			end
			t1 = mem64[qout + advise_contracts.QSO_LINE]
			if best_line <u t1 then
				goto .ccqs_ret
			end
			// If we already captured this exact line, keep the first (pre-expansion entry) state unless overwritten by a later fixed-point pass on the same stmt_idx
			if best_line == t1 then
				t0 = mem64[qout + advise_contracts.QSO_FRAME_ID]
				t1 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				if t0 ~= t1 then
					goto .ccqs_ret
				end
			end

			t0 = 1
			mem64[qout + advise_contracts.QSO_FOUND] = t0
			mem64[qout + advise_contracts.QSO_LINE] = best_line
			t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
			mem64[qout + advise_contracts.QSO_FRAME_ID] = t0
			a0 = mem64[ccc + advise_contracts.CCC_CD]
			a0 = mem64[a0 + sapphire.CT_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_NAME]
			mem64[qout + advise_contracts.QSO_MOD] = t0
			a0 = mem64[ccc + advise_contracts.CCC_CD]
			t0 = mem64[a0 + sapphire.CT_NAME]
			mem64[qout + advise_contracts.QSO_SYM] = t0

			// Copy CCC_CUR (864 bytes)
			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			a1 = qout
			a1 += advise_contracts.QSO_CSTATE
			a2 = advise.CS_SIZE
			while a2 ~= 0 do
				t0 = mem64[a0]
				mem64[a1] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end

			// Copy CCC_CUR_CLOB (512 bytes)
			a0 = mem64[ccc + advise_contracts.CCC_CUR_CLOB]
			a1 = qout
			a1 += advise_contracts.QSO_CLOBS
			a2 = 512
			while a2 ~= 0 do
				t0 = mem64[a0]
				mem64[a1] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end
			.ccqs_ret:
		end
		ret
	end

// check_contracts(arg0=AdviseCtx*)
// Deferred contract in src/ (calls uncontracted advise.*).
