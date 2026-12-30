// Portable contracts

contract parse_guard
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_let
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 800
	stack_net 0
end
contract parse_mem_access
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_store
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_binop_rhs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_umulh_rhs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end
contract record_expand_note
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract emit_one_note
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract flush_notes_at
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract write_expand_with_notes_to
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract write_expand_with_notes
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_elide_copy
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract parse_compound
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_assign
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_label_target
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract parse_invoke
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract parse_goto
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// ---- Guard Parser ----
// parse_guard(a0=ctx, a1=guard_ptr, a2=stop_kw_or_0, a3=line) -> r0=ok
parse_guard:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, g @ abi.s1, stop_kw @ abi.s2, line @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op_or_base: u64, rhs_w32: u64, adv_n: u64, pca: ext.PortCheckArgs), align 16
			ctx = a0
			g = a1
			stop_kw = a2
			line = a3

			t0 = 0
			mem64[g + ext.EG_KIND] = t0
			mem64[g + ext.EG_REG] = t0
			mem64[g + ext.EG_RHS_REG] = t0
			mem64[g + ext.EG_RHS_VAL] = t0

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_guard
			end
			t0 = mem64[r0 + sapphire.TK_KIND]

			// Negated flag guard: ~flags.{z,c,n,v}
			if t0 == sapphire.TOK_TILDE then
				t1 = mem64[ctx + ext.EC_PORTABLE]
				if t1 ~= 0 then
					goto .err_port_flag
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 == 0 then
					goto .err_flag
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .err_flag
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, ext.ext_kw_flags
				invoke sys.streq
				if r0 == 0 then
					goto .err_flag
				end
				a0 = ctx
				a1 = 2
				invoke ext_helpers.peek_tok
				if r0 == 0 then
					goto .err_flag
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_DOT then
					goto .err_flag
				end
				a0 = ctx
				a1 = 3
				invoke ext_helpers.peek_tok
				if r0 == 0 then
					goto .err_flag
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .err_flag
				end
				cur = mem64[r0 + sapphire.TK_TEXT]
				a0 = ctx
				a1 = 4
				invoke ext_helpers.adv
				t0 = ext.GK_NFZ
				mem64[stack + frame.op_or_base] = t0
				goto .match_flag_bit
			end

			if t0 ~= sapphire.TOK_IDENT then
				goto .err_guard
			end
			cur = mem64[r0 + sapphire.TK_TEXT]

			// Positive flag guard: flags.{z,c,n,v}
			a0 = cur
			addr.near @a1, ext.ext_kw_flags
			invoke sys.streq
			if r0 ~= 0 then
				t1 = mem64[ctx + ext.EC_PORTABLE]
				if t1 ~= 0 then
					goto .err_port_flag
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 == 0 then
					goto .err_flag
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_DOT then
					goto .err_flag
				end
				a0 = ctx
				a1 = 2
				invoke ext_helpers.peek_tok
				if r0 == 0 then
					goto .err_flag
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .err_flag
				end
				cur = mem64[r0 + sapphire.TK_TEXT]
				a0 = ctx
				a1 = 3
				invoke ext_helpers.adv
				t0 = ext.GK_FZ
				mem64[stack + frame.op_or_base] = t0

				.match_flag_bit:
				a0 = cur
				addr.near @a1, ext.ext_kw_fz
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.op_or_base]
					mem64[g + ext.EG_KIND] = t0
					goto .chk_stop
				end
				a0 = cur
				addr.near @a1, ext.ext_kw_fc
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.op_or_base]
					t0 += 1
					mem64[g + ext.EG_KIND] = t0
					goto .chk_stop
				end
				a0 = cur
				addr.near @a1, ext.ext_kw_fn
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.op_or_base]
					t0 += 2
					mem64[g + ext.EG_KIND] = t0
					goto .chk_stop
				end
				a0 = cur
				addr.near @a1, ext.ext_kw_fv
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.op_or_base]
					t0 += 3
					mem64[g + ext.EG_KIND] = t0
					goto .chk_stop
				end
				goto .err_flag
			end

			// Register / comparison guard
			a0 = ctx
			a1 = cur
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				goto .try_reg_miss
			end
			mem64[stack + frame.op_or_base] = r0
			a0 = ctx
			a1 = cur
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = 1
			invoke ext_native.check_w32
			if r0 <s 0 then
				goto .err_guard
			end
			if r0 ~= 0 then
				t0 = mem64[stack + frame.op_or_base]
				t0 |= 0x100
				mem64[g + ext.EG_REG] = t0
				a0 = ctx
				a1 = 3
				invoke ext_helpers.adv
			else
				t0 = mem64[stack + frame.op_or_base]
				mem64[g + ext.EG_REG] = t0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
			end

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_guard
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			mem64[stack + frame.op_or_base] = t0

			if t0 == sapphire.TOK_EQEQ then
				goto .op_eq_ne
			end
			if t0 == sapphire.TOK_NEQ then
				goto .op_eq_ne
			end
			if t0 == sapphire.TOK_LT then
				goto .op_ord
			end
			if t0 == sapphire.TOK_LE then
				goto .op_ord
			end
			if t0 == sapphire.TOK_GT then
				goto .op_ord
			end
			if t0 == sapphire.TOK_GE then
				goto .op_ord
			end
			goto .err_guard

			.op_eq_ne:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_guard
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_INT then
				t0 = mem64[r0 + sapphire.TK_LO]
				t1 = mem64[r0 + sapphire.TK_HI]
				t0 |= t1
				if t0 == 0 then
					a0 = ctx
					a1 = 1
					invoke ext_alias.is_guard_term
					if r0 ~= 0 then
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						t0 = mem64[stack + frame.op_or_base]
						if t0 == sapphire.TOK_EQEQ then
							t1 = ext.GK_Z
						else
							t1 = ext.GK_NZ
						end
						mem64[g + ext.EG_KIND] = t1
						goto .chk_stop
					end
				end
			end
			t0 = mem64[stack + frame.op_or_base]
			if t0 == sapphire.TOK_EQEQ then
				t1 = ext.GK_CMP_EQ
			else
				t1 = ext.GK_CMP_NE
			end
			mem64[g + ext.EG_KIND] = t1
			goto .parse_rhs

			.op_ord:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_sign
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_sign
			end
			cur = mem64[r0 + sapphire.TK_TEXT]
			a0 = cur
			addr.near @a1, ext.ext_kw_u
			invoke sys.streq
			if r0 ~= 0 then
				cur = ext.GK_CMP_ULT
			else
				a0 = cur
				addr.near @a1, ext.ext_kw_s
				invoke sys.streq
				if r0 == 0 then
					goto .err_sign
				end
				cur = ext.GK_CMP_SLT
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			t0 = mem64[stack + frame.op_or_base]
			if t0 == sapphire.TOK_LE then
				cur += 1
			elseif t0 == sapphire.TOK_GT then
				cur += 2
			elseif t0 == sapphire.TOK_GE then
				cur += 3
			end
			mem64[g + ext.EG_KIND] = cur

			.parse_rhs:
			a0 = ctx
			a1 = 0
			invoke ext_alias.is_guard_term
			if r0 ~= 0 then
				goto .err_guard
			end
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_guard
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_IDENT then
				cur = mem64[r0 + sapphire.TK_TEXT]
				a0 = ctx
				a1 = cur
				invoke ext_alias.resolve_reg
				if r0 >=s 0 then
					mem64[stack + frame.op_or_base] = r0
					a0 = ctx
					a1 = cur
					a2 = line
					invoke ext_alias.al_read
					r0 = mem64[stack + frame.op_or_base]
					cur = r0
					a0 = ctx
					a1 = 1
					invoke ext_native.check_w32
					if r0 <s 0 then
						goto .err_guard
					end
					mem64[stack + frame.rhs_w32] = r0
					if r0 ~= 0 then
						a1 = 3
					else
						a1 = 1
					end
					mem64[stack + frame.adv_n] = a1
					a0 = ctx
					invoke ext_alias.is_guard_term
					if r0 ~= 0 then
						t0 = mem64[g + ext.EG_REG]
						t0 >>= 8
						t0 &= 1
						t1 = mem64[stack + frame.rhs_w32]
						if t0 ~= t1 then
							goto .err_guard
						end
						a0 = ctx
						a1 = mem64[stack + frame.adv_n]
						invoke ext_helpers.adv
						t0 = 1
						mem64[g + ext.EG_RHS_REG] = t0
						mem64[g + ext.EG_RHS_VAL] = cur
						goto .chk_stop
					end
					t1 = mem64[stack + frame.rhs_w32]
					if t1 ~= 0 then
						goto .err_guard
					end
				else
					a0 = ctx
					a1 = cur
					a2 = line
					invoke ext_alias.check_unmapped_pin
					if r0 ~= 0 then
						goto .fail
					end
					t0 = mem64[ctx + ext.EC_PORTABLE]
					if t0 ~= 0 then
						a0 = cur
						invoke ext_native.is_any_arch_reg
						if r0 ~= 0 then
							goto .err_port_phys
						end
					end
				end
			end

			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .fail
			end
			cur = r0
			// Named-0 constant folding: `r == ZERO` / `r ~= (TWO - 2)` -> GK_Z / GK_NZ
			t0 = mem64[g + ext.EG_KIND]
			if t0 == ext.GK_CMP_EQ then
				goto .pg_fold_z
			elseif t0 == ext.GK_CMP_NE then
				.pg_fold_z:
				a0 = ctx
				a1 = cur
				invoke ext_helpers.try_eval_port_int_quiet
				if a2 ~= 0 then
					r0 |= a1
					if r0 == 0 then
						t0 = mem64[g + ext.EG_KIND]
						if t0 == ext.GK_CMP_EQ then
							t1 = ext.GK_Z
						else
							t1 = ext.GK_NZ
						end
						mem64[g + ext.EG_KIND] = t1
						t0 = 0
						mem64[g + ext.EG_RHS_REG] = t0
						mem64[g + ext.EG_RHS_VAL] = t0
						goto .chk_stop
					end
				end
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				addr_stack @a0, frame.pca
				mem64[a0 + ext.PCA_CTX] = ctx
				t0 = ext.PCHK_K_ALU
				mem64[a0 + ext.PCA_KIND] = t0
				mem64[a0 + ext.PCA_EXPR] = cur
				t0 = 0
				mem64[a0 + ext.PCA_SLOT] = t0
				mem64[a0 + ext.PCA_AUX1] = t0
				mem64[a0 + ext.PCA_AUX2] = t0
				mem64[a0 + ext.PCA_LINE] = line
				invoke ext_native.record_port_check
			end
			t0 = 0
			mem64[g + ext.EG_RHS_REG] = t0
			mem64[g + ext.EG_RHS_VAL] = cur

			.chk_stop:
			if stop_kw ~= 0 then
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .err_stop
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .err_stop
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				a1 = stop_kw
				invoke sys.streq
				if r0 == 0 then
					goto .err_stop
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
			end
			a0 = ctx
			invoke ext_helpers.expect_eol
			r0 = 1
			goto .ret

			.try_reg_miss:
			a0 = ctx
			a1 = cur
			a2 = line
			invoke ext_alias.check_unmapped_pin
			if r0 ~= 0 then
				goto .fail
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = cur
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					goto .err_port_phys
				end
			end
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_unk_alias
			invoke ext_helpers.err
			goto .fail
			.err_port_flag:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_flag
			invoke ext_helpers.err
			goto .fail
			.err_port_phys:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .fail
			.err_flag:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_flag
			invoke ext_helpers.err
			goto .fail
			.err_sign:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_cmp_sign
			invoke ext_helpers.err
			goto .fail
			.err_stop:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_guard_kw
			invoke ext_helpers.err
			goto .fail
			.err_guard:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_guard
			invoke ext_helpers.err
			.fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			r0 = 0
			.ret:
		end
		ret
	end

// ---- Statement Parsers Inside `do ... end` ----

// parse_let(a0=ctx, a1=line)   // let name @ reg (, name @ reg)*
parse_let:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, aname @ abi.s2, rname @ abi.s3, rnum @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_o: u64, oabi: u64, profs: u64[sapphire.ABI_COUNT], live: u64, pi: u64, pv: u64), align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv

			.pair:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_syn
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_syn
			end
			aname = mem64[r0 + sapphire.TK_TEXT]

			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .err_syn
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_AT then
				goto .err_syn
			end

			a0 = ctx
			a1 = 2
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .err_syn
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_syn
			end
			rname = mem64[r0 + sapphire.TK_TEXT]

			// Check `let name @ abi.<role>`
			a0 = rname
			addr.near @a1, ext.ext_kw_abi
			invoke sys.streq
			if r0 == 0 then
				goto .let_phys
			end
			a0 = ctx
			a1 = 3
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .let_phys
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_DOT then
				goto .let_phys
			end
			a0 = ctx
			a1 = 4
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .err_reg
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_reg
			end
			rname = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = 5
			invoke ext_helpers.adv
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = rname
				invoke ext_native.is_portable_role
				if r0 == 0 then
					goto .err_port_role
				end
			end
			a0 = rname
			invoke core_abi.abi_resolve_role
			if r0 ~= 1 then
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					goto .err_port_role
				end
				goto .err_reg
			end
			rnum = a1
			t0 = -1
			mem64[stack + frame.reg_o] = t0
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = mem64[state + sapphire.ST_ABI]
				a1 = rnum
				invoke core_abi.pin_find_by_reg
				if r0 ~= 0 then
					a4 = mem64[r0 + core_abi.PIN_NAME]
					a0 = mem64[ctx + ext.EC_FILE]
					a1 = line
					a2 = rnum
					a3 = rname
					invoke core_abi.err_pin_reserved
					a0 = ctx
					invoke ext_helpers.skip_eol
					goto .ret
				end
				// Cross-arch invariant: resolve counterpart portable profile reg and check pins across all portable ABIs
				addr_stack @a0, frame.profs
				invoke ext_helpers.fill_all_port_abis
				mem64[stack + frame.live] = r0
				t0 = 1
				mem64[stack + frame.pi] = t0
				t1 = mem64[stack + frame.live]
				while t0 <s t1 do
					addr_stack @t1, frame.profs
					t0 <<= 3
					t1 += t0
					a0 = mem64[t1]
					mem64[stack + frame.oabi] = a0
					a1 = rname
					invoke core_abi.abi_resolve_role_for
					if r0 == 1 then
						mem64[stack + frame.pv] = a1
						t0 = mem64[stack + frame.pi]
						if t0 == 1 then
							mem64[stack + frame.reg_o] = a1
						end
						a0 = mem64[stack + frame.oabi]
						invoke core_abi.pin_find_by_reg
						if r0 ~= 0 then
							a4 = mem64[r0 + core_abi.PIN_NAME]
							a0 = mem64[ctx + ext.EC_FILE]
							a1 = line
							a2 = mem64[stack + frame.pv]
							a3 = rname
							a5 = mem64[stack + frame.oabi]
							invoke core_abi.err_pin_reserved_for
							a0 = ctx
							invoke ext_helpers.skip_eol
							goto .ret
						end
					end
					t0 = mem64[stack + frame.pi]
					t0 += 1
					mem64[stack + frame.pi] = t0
					t1 = mem64[stack + frame.live]
				end
			end
			a2 = rnum
			a4 = mem64[stack + frame.reg_o]
			a5 = rname
			goto .let_do_bind

			.let_phys:
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = rname
				invoke core_abi.pin_find
				if r0 == 0 then
					goto .err_port_phys
				end
				a0 := r0
				invoke core_abi.pin_active_reg
				if r0 <s 0 then
					a0 = mem64[ctx + ext.EC_FILE]
					a1 = line
					a2 = rname
					invoke core_abi.err_pin_unmapped
					a0 = ctx
					invoke ext_helpers.skip_eol
					goto .ret
				end
				a2 = r0
				a0 = mem64[ctx + ext.EC_FILE]
				a1 = line
				a3 = 0
				a4 = rname
				invoke core_abi.err_pin_reserved
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .ret
			end
			a0 = ctx
			a1 = 3
			invoke ext_helpers.adv
			a0 = rname
			invoke ext_helpers.parse_elig_reg
			if r0 <s 0 then
				goto .err_reg
			end
			a2 = r0
			a4 = -1
			a5 = 0

			.let_do_bind:
			a0 = ctx
			a1 = aname
			a3 = line
			invoke ext_alias.bind_alias

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COMMA then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.adv
					goto .pair
				end
			end
			a0 = ctx
			invoke ext_helpers.expect_eol
			goto .ret

			.err_port_role:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_role
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			goto .ret
			.err_port_phys:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			goto .ret
			.err_reg:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_reg
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			goto .ret
			.err_syn:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_let
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
		end
		ret
	end

// parse_mem_access(a0=ctx, a1=line, a2=ExtMemArgs*) -> r0=ok
// Fills out->width, out->base, out->off_expr, out->idx_reg(-1 if none), out->scale_sign((is_signed<<8)|scale).
// Expects current token to be mem8/mem16/mem32/mem64 or smem8/smem16/smem32.
parse_mem_access:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, line @ abi.s1, out @ abi.s2, width @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_stack: u64, scale: u64, is_mmio: u64, pca: ext.PortCheckArgs), align 16
			ctx = a0
			line = a1
			out = a2

			t0 = 0
			mem64[stack + frame.is_stack] = t0
			mem64[stack + frame.is_mmio] = t0
			mem64[out + ext.EMA_WIDTH] = t0
			mem64[out + ext.EMA_BASE] = t0
			mem64[out + ext.EMA_OFF_EXPR] = t0
			mem64[out + ext.EMA_SCALE_SIGN] = t0
			t0 = -1
			mem64[out + ext.EMA_IDX_REG] = t0

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .fail
			end
			cur = mem64[r0 + sapphire.TK_TEXT]
			a0 = cur
			invoke ext_alias.mem_width
			if r0 == 0 then
				a0 = cur
				invoke ext_alias.mmio_width
				if r0 == 0 then
					goto .fail
				end
				t0 = 1
				mem64[stack + frame.is_mmio] = t0
				r1 = 0
			end
			width = r0
			mem64[out + ext.EMA_WIDTH] = width
			t0 = r1
			t0 <<= 8
			t1 = mem64[stack + frame.is_mmio]
			if t1 ~= 0 then
				t0 |= 0x200
			end
			mem64[out + ext.EMA_SCALE_SIGN] = t0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .fail
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LBRACKET then
				goto .fail
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .fail
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .fail
			end
			cur = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.is_mmio]
				if t1 == 0 then
					a0 = cur
					addr.near @a1, ext.ext_kw_stack
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[ctx + ext.EC_FRAME]
						if t0 == 0 then
							goto .fail_no_frame
						end
						t0 = mem64[state + sapphire.ST_ARCH]
						if t0 == sapphire.ARCH_AARCH64 then
							t1 = 31
						else
							t1 = 4
						end
						mem64[out + ext.EMA_BASE] = t1
						t0 = 1
						mem64[stack + frame.is_stack] = t0
						goto .base_adv
					end
				end
			end
			a0 = ctx
			a1 = cur
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				goto .fail_base_reg
			end
			mem64[out + ext.EMA_BASE] = r0
			a0 = ctx
			a1 = cur
			a2 = line
			invoke ext_alias.al_read
			.base_adv:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .fail
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_PLUS then
				t1 = mem64[stack + frame.is_stack]
				if t1 ~= 0 then
					goto .off_plus
				end
				// Check if `+ idx_reg [* scale]` (where idx_reg is a reg/alias and NOT followed by '.')
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 == 0 then
					goto .off_plus
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .off_plus
				end
				cur = mem64[r0 + sapphire.TK_TEXT]
				a0 = ctx
				a1 = 2
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_DOT then
						goto .off_plus
					end
				end
				a0 = ctx
				a1 = cur
				invoke ext_alias.resolve_reg
				if r0 <s 0 then
					t0 = mem64[ctx + ext.EC_PORTABLE]
					if t0 == 0 then
						goto .off_plus
					end
					a0 = ctx
					a1 = cur
					a2 = line
					invoke ext_alias.check_unmapped_pin
					if r0 ~= 0 then
						goto .fail_nodup
					end
					a0 = cur
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						goto .fail_idx_phys
					end
					a0 = cur
					addr.near @a1, ext.ext_kw_stack
					invoke sys.streq
					if r0 ~= 0 then
						goto .fail
					end
					goto .off_plus
				end
				t0 = mem64[stack + frame.is_mmio]
				if t0 ~= 0 then
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_mmio_idx
					invoke ext_helpers.err
					goto .fail_nodup
				end
				mem64[out + ext.EMA_IDX_REG] = r0
				a0 = ctx
				a1 = cur
				a2 = line
				invoke ext_alias.al_read
				a0 = ctx
				a1 = 2
				invoke ext_helpers.adv
				t0 = 1
				mem64[stack + frame.scale] = t0
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_STAR then
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						a0 = ctx
						invoke ext_helpers.cur_tok
						if r0 == 0 then
							goto .fail
						end
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_INT then
							goto .fail
						end
						t0 = mem64[r0 + sapphire.TK_HI]
						if t0 ~= 0 then
							goto .fail
						end
						t0 = mem64[r0 + sapphire.TK_LO]
						if t0 ~= 1 then
							if t0 ~= 2 then
								if t0 ~= 4 then
									if t0 ~= 8 then
										goto .fail
									end
								end
							end
						end
						mem64[stack + frame.scale] = t0
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
					end
				end
				t0 = mem64[stack + frame.scale]
				t1 = mem64[ctx + ext.EC_PORTABLE]
				if t1 == 0 then
					t1 = mem64[state + sapphire.ST_ARCH]
					if t1 ~= sapphire.ARCH_AARCH64 then
						goto .idx_store_sc
					end
				end
				if t0 ~= 1 then
					if t0 ~= width then
						goto .fail
					end
				end
				.idx_store_sc:
				t1 = mem64[out + ext.EMA_SCALE_SIGN]
				t1 |= t0
				mem64[out + ext.EMA_SCALE_SIGN] = t1
				goto .expect_rbr
			elseif t0 == sapphire.TOK_MINUS then
				goto .parse_off
			else
				goto .expect_rbr
			end

			.off_plus:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			.parse_off:
			// Keep a leading minus in the expression: -A + B is (-A) + B.
			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .fail_nodup
			end
			mem64[out + ext.EMA_OFF_EXPR] = r0

			.expect_rbr:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .fail
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RBRACKET then
				goto .fail
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			t0 = mem64[stack + frame.is_stack]
			if t0 ~= 0 then
				t0 = mem64[ctx + ext.EC_FRAME]
				t1 = mem64[t0 + frames.FR_OUTARGS_SZ]
				t0 = mem64[t0 + frames.FR_LOCALS_SZ]
				t1 += t0
				t0 = mem64[out + ext.EMA_OFF_EXPR]
				if t0 == 0 then
					if width >u t1 then
						goto .fail_stack_oob
					end
				else
					addr_stack @a0, frame.pca
					mem64[a0 + ext.PCA_CTX] = ctx
					a1 = ext.PCHK_K_SMEM
					mem64[a0 + ext.PCA_KIND] = a1
					mem64[a0 + ext.PCA_EXPR] = t0
					a1 = 0
					mem64[a0 + ext.PCA_SLOT] = a1
					mem64[a0 + ext.PCA_AUX1] = width
					mem64[a0 + ext.PCA_AUX2] = t1
					mem64[a0 + ext.PCA_LINE] = line
					invoke ext_native.record_port_check
				end
			else
				t0 = mem64[ctx + ext.EC_PORTABLE]
				t1 = mem64[stack + frame.is_mmio]
				t0 |= t1
				if t0 ~= 0 then
					t0 = mem64[out + ext.EMA_OFF_EXPR]
					if t0 ~= 0 then
						addr_stack @a0, frame.pca
						mem64[a0 + ext.PCA_CTX] = ctx
						a1 = ext.PCHK_K_MDISP
						mem64[a0 + ext.PCA_KIND] = a1
						mem64[a0 + ext.PCA_EXPR] = t0
						a1 = 0
						mem64[a0 + ext.PCA_SLOT] = a1
						mem64[a0 + ext.PCA_AUX1] = width
						mem64[a0 + ext.PCA_AUX2] = a1
						mem64[a0 + ext.PCA_LINE] = line
						invoke ext_native.record_port_check
					end
				end
			end
			r0 = 1
			goto .ret

			.fail_no_frame:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_stack
			invoke ext_helpers.err
			goto .fail_nodup
			.fail_stack_oob:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_spill
			invoke ext_helpers.err
			goto .fail_nodup
			.fail_idx_phys:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .fail_nodup
			.fail_base_reg:
			a0 = ctx
			a1 = cur
			a2 = line
			invoke ext_alias.check_unmapped_pin
			if r0 ~= 0 then
				goto .fail_nodup
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = cur
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_port_phys
					invoke ext_helpers.err
					goto .fail_nodup
				end
			end
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_unk_alias
			invoke ext_helpers.err
			goto .fail_nodup
			.fail:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_mem
			invoke ext_helpers.err
			.fail_nodup:
			t0 = 0
			mem64[out + ext.EMA_WIDTH] = t0
			mem64[out + ext.EMA_BASE] = t0
			mem64[out + ext.EMA_OFF_EXPR] = t0
			mem64[out + ext.EMA_SCALE_SIGN] = t0
			t0 = -1
			mem64[out + ext.EMA_IDX_REG] = t0
			r0 = 0
			.ret:
		end
		ret
	end

// parse_store(a0=ctx, a1=width, a2=line)   // memW[p {+- off | + idx [* S]}] = s
parse_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, sname @ abi.s2, sreg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ma: ext.ExtMemArgs), align 16
			ctx = a0
			line = a2

			a0 = ctx
			a1 = line
			addr_stack @a2, frame.ma
			invoke parse_mem_access
			if r0 == 0 then
				goto .skip_ret
			end
			addr_stack @a0, frame.ma
			t0 = mem64[a0 + ext.EMA_SCALE_SIGN]
			t0 &= 0x100
			if t0 ~= 0 then
				goto .err_syn
			end

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_syn
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_EQ then
				goto .err_syn
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_syn
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_syn
			end
			sname = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = sname
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = sname
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .skip_ret
				end
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = sname
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						a0 = ctx
						a1 = line
						addr.near @a2, ext.ext_m_port_phys
						invoke ext_helpers.err
						goto .skip_ret
					end
				end
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_unk_alias
				invoke ext_helpers.err
				goto .skip_ret
			end
			sreg = r0
			a0 = ctx
			a1 = sname
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = 1
			invoke ext_native.check_w32
			if r0 <s 0 then
				goto .err_syn
			end
			if r0 ~= 0 then
				addr_stack @a0, frame.ma
				t0 = mem64[a0 + ext.EMA_WIDTH]
				if t0 == 8 then
					goto .err_syn
				end
				a0 = ctx
				a1 = 3
				invoke ext_helpers.adv
			else
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
			end
			a0 = ctx
			invoke ext_helpers.expect_eol

			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_CTX] = ctx
			mem64[a0 + ext.EMA_REG] = sreg
			mem64[a0 + ext.EMA_LINE] = line
			invoke ext_emit.emit_store
			goto .ret

			.err_syn:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_store
			invoke ext_helpers.err
			.skip_ret:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
		end
		ret
	end

// parse_binop_rhs(a0=ctx, a1=dst_reg, a2=op_tok_kind, a3=line)
// Current token is the RHS operand. Consumes operand + expects EOL and emits instruction.
parse_binop_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, dst @ abi.s1, op @ abi.s2, line @ abi.s3, tok @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rhs_w32: u64, expr_p: u64, pca: ext.PortCheckArgs), align 16
			ctx = a0
			dst = a1
			op = a2
			line = a3
			t0 = 0
			mem64[stack + frame.rhs_w32] = t0

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_rhs
			end
			tok = r0
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				goto .err_rhs
			end
			if t0 == sapphire.TOK_EOF then
				goto .err_rhs
			end

			if op == sapphire.TOK_PLUS then
				goto .chk_addsub_const
			end
			if op == sapphire.TOK_MINUS then
				goto .chk_addsub_const
			end
			if op == sapphire.TOK_AMP then
				goto .chk_log_const
			end
			if op == sapphire.TOK_PIPE then
				goto .chk_log_const
			end
			if op == sapphire.TOK_TILDE then
				goto .chk_log_const
			end
			if op == sapphire.TOK_SHL then
				goto .chk_shift_const
			end
			if op == sapphire.TOK_SHR then
				goto .chk_shift_const
			end
			if op ~= sapphire.TOK_ASHREQ then
				goto .adv_single
			end

			.chk_shift_const:
			t1 = mem64[ctx + ext.EC_PORTABLE]
			if t1 == 0 then
				goto .adv_single
			end
			if t0 == sapphire.TOK_INT then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				a0 := r0
				invoke ext_helpers.is_eol
				if r0 ~= 0 then
					goto .adv_single
				end
				goto .sh_const_expr
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .sh_const_expr
			end
			a0 = ctx
			a1 = 1
			invoke ext_native.check_w32
			if r0 <s 0 then
				goto .err_shift_width
			end
			mem64[stack + frame.rhs_w32] = r0
			if r0 ~= 0 then
				a1 = 3
			else
				a1 = 1
			end
			a0 = ctx
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .sh_const_expr
			end
			a0 := r0
			invoke ext_helpers.is_eol
			if r0 == 0 then
				goto .sh_const_expr
			end
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_TEXT]
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = mem64[tok + sapphire.TK_TEXT]
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .skip_ret
				end
				a0 = mem64[tok + sapphire.TK_TEXT]
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					goto .err_sh_skip
				end
				goto .sh_const_expr
			end
			t0 = mem64[ctx + ext.EC_W32]
			t1 = mem64[stack + frame.rhs_w32]
			if t0 ~= t1 then
				goto .err_shift_width
			end
			mem64[stack + frame.expr_p] = r0
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_TEXT]
			a2 = line
			invoke ext_alias.al_read
			t1 = mem64[stack + frame.rhs_w32]
			if t1 ~= 0 then
				a0 = ctx
				a1 = 3
			else
				a0 = ctx
				a1 = 1
			end
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = op
			a2 = dst
			a3 = mem64[stack + frame.expr_p]
			a4 = line
			invoke ext_emit.emit_shift_reg
			goto .ret

			.sh_const_expr:
			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .skip_ret
			end
			mem64[stack + frame.expr_p] = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = op
			a2 = dst
			a3 = mem64[stack + frame.expr_p]
			a4 = line
			invoke ext_emit.emit_alu_re
			addr_stack @a0, frame.pca
			mem64[a0 + ext.PCA_CTX] = ctx
			t0 = ext.PCHK_K_SHIFT
			mem64[a0 + ext.PCA_KIND] = t0
			t0 = mem64[stack + frame.expr_p]
			mem64[a0 + ext.PCA_EXPR] = t0
			t0 = 0
			mem64[a0 + ext.PCA_SLOT] = t0
			t0 = mem64[ctx + ext.EC_W32]
			mem64[a0 + ext.PCA_AUX1] = t0
			t0 = 0
			mem64[a0 + ext.PCA_AUX2] = t0
			mem64[a0 + ext.PCA_LINE] = line
			invoke ext_native.record_port_check
			goto .ret

			.err_shift_width:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_shift_width
			invoke ext_helpers.err
			goto .skip_ret

			.err_sh_skip:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_sh
			invoke ext_helpers.err
			goto .skip_ret

			.chk_log_const:
			if t0 == sapphire.TOK_IDENT then
				a0 = ctx
				a1 = 1
				invoke ext_native.check_w32
				if r0 == 1 then
					goto .adv_single
				end
				if r0 <s 0 then
					goto .err_rhs
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				a0 := r0
				invoke ext_helpers.is_eol
				if r0 ~= 0 then
					a0 = ctx
					a1 = mem64[tok + sapphire.TK_TEXT]
					invoke ext_alias.resolve_reg
					if r0 >=s 0 then
						goto .adv_single
					end
					t1 = mem64[ctx + ext.EC_PORTABLE]
					if t1 ~= 0 then
						a0 = ctx
						a1 = mem64[tok + sapphire.TK_TEXT]
						a2 = line
						invoke ext_alias.check_unmapped_pin
						if r0 ~= 0 then
							goto .skip_ret
						end
						a0 = mem64[tok + sapphire.TK_TEXT]
						invoke ext_native.is_any_arch_reg
						if r0 ~= 0 then
							goto .err_phys_skip
						end
					end
				end
			end
			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .skip_ret
			end
			mem64[stack + frame.expr_p] = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = op
			a2 = dst
			a3 = mem64[stack + frame.expr_p]
			a4 = line
			invoke ext_emit.emit_alu_re
			t1 = mem64[ctx + ext.EC_PORTABLE]
			if t1 ~= 0 then
				a1 = r0
				addr_stack @a0, frame.pca
				mem64[a0 + ext.PCA_CTX] = ctx
				t0 = ext.PCHK_K_LOG
				mem64[a0 + ext.PCA_KIND] = t0
				t0 = mem64[stack + frame.expr_p]
				mem64[a0 + ext.PCA_EXPR] = t0
				mem64[a0 + ext.PCA_SLOT] = a1
				t0 = mem64[ctx + ext.EC_W32]
				mem64[a0 + ext.PCA_AUX1] = t0
				t0 = 0
				mem64[a0 + ext.PCA_AUX2] = t0
				mem64[a0 + ext.PCA_LINE] = line
				invoke ext_native.record_port_check
			end
			goto .ret

			.chk_addsub_const:
			if t0 == sapphire.TOK_INT then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				a0 := r0
				invoke ext_helpers.is_eol
				if r0 ~= 0 then
					goto .adv_single
				end
				goto .addsub_parse_ce
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .addsub_parse_ce
			end
			a0 = ctx
			a1 = 1
			invoke ext_native.check_w32
			if r0 == 1 then
				goto .adv_single
			end
			if r0 <s 0 then
				goto .err_rhs
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			a0 := r0
			invoke ext_helpers.is_eol
			if r0 ~= 0 then
				a0 = ctx
				a1 = mem64[tok + sapphire.TK_TEXT]
				invoke ext_alias.resolve_reg
				if r0 >=s 0 then
					goto .adv_single
				end
				t1 = mem64[ctx + ext.EC_PORTABLE]
				if t1 ~= 0 then
					a0 = ctx
					a1 = mem64[tok + sapphire.TK_TEXT]
					a2 = line
					invoke ext_alias.check_unmapped_pin
					if r0 ~= 0 then
						goto .skip_ret
					end
					a0 = mem64[tok + sapphire.TK_TEXT]
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						goto .err_phys_skip
					end
				end
			end
			.addsub_parse_ce:
			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .skip_ret
			end
			mem64[stack + frame.expr_p] = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = op
			a2 = dst
			a3 = mem64[stack + frame.expr_p]
			a4 = line
			invoke ext_emit.emit_alu_re
			t1 = mem64[ctx + ext.EC_PORTABLE]
			if t1 ~= 0 then
				addr_stack @a0, frame.pca
				mem64[a0 + ext.PCA_CTX] = ctx
				t0 = ext.PCHK_K_ALU
				mem64[a0 + ext.PCA_KIND] = t0
				t0 = mem64[stack + frame.expr_p]
				mem64[a0 + ext.PCA_EXPR] = t0
				t0 = 0
				mem64[a0 + ext.PCA_SLOT] = t0
				mem64[a0 + ext.PCA_AUX1] = t0
				mem64[a0 + ext.PCA_AUX2] = t0
				mem64[a0 + ext.PCA_LINE] = line
				invoke ext_native.record_port_check
			end
			goto .ret

			.skip_ret:
			a0 = ctx
			invoke ext_helpers.skip_eol
			goto .ret

			.adv_single:
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_IDENT then
				a0 = ctx
				a1 = 1
				invoke ext_native.check_w32
				if r0 <s 0 then
					goto .err_rhs
				end
				mem64[stack + frame.rhs_w32] = r0
				if r0 ~= 0 then
					a0 = ctx
					a1 = 3
					invoke ext_helpers.adv
					goto .adv_eol
				end
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			.adv_eol:
			a0 = ctx
			invoke ext_helpers.expect_eol

			if op == sapphire.TOK_PLUS then
				goto .op_addsub
			end
			if op == sapphire.TOK_MINUS then
				goto .op_addsub
			end
			if op == sapphire.TOK_STAR then
				goto .op_bit
			end
			if op == sapphire.TOK_AMP then
				goto .op_bit
			end
			if op == sapphire.TOK_PIPE then
				goto .op_bit
			end
			if op == sapphire.TOK_TILDE then
				goto .op_bit
			end
			goto .op_shift

			.op_addsub:
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_IDENT then
				goto .op_reg
			end
			if t0 ~= sapphire.TOK_INT then
				goto .err_imm
			end
			t0 = mem64[tok + sapphire.TK_HI]
			if t0 ~= 0 then
				goto .err_imm_rng
			end
			a3 = mem64[tok + sapphire.TK_LO]
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				if a3 >u 4095 then
					goto .err_imm_rng
				end
			else
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					if a3 >u 4095 then
						t1 = a3
						t1 &= 0xfff
						if t1 ~= 0 then
							goto .err_imm_rng
						end
						t1 = a3
						t1 >>= 12
						if t1 >u 4095 then
							goto .err_imm_rng
						end
					end
				else
					movi @t0, 0x7fffffff
					if a3 >u t0 then
						goto .err_imm_rng
					end
				end
			end
			a0 = ctx
			a1 = op
			a2 = dst
			a4 = line
			invoke ext_emit.emit_alu_ri
			goto .ret

			.op_bit:
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_rhs_noskip
			end
			.op_reg:
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_TEXT]
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = mem64[tok + sapphire.TK_TEXT]
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .ret
				end
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = mem64[tok + sapphire.TK_TEXT]
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						goto .err_phys_noskip
					end
				end
				goto .err_unk_alias
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = mem64[ctx + ext.EC_W32]
				t1 = mem64[stack + frame.rhs_w32]
				if t0 ~= t1 then
					goto .err_rhs_noskip
				end
			end
			a3 = r0
			mem64[stack + frame.expr_p] = a3
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_TEXT]
			a2 = line
			invoke ext_alias.al_read
			a3 = mem64[stack + frame.expr_p]
			a0 = ctx
			a1 = op
			a2 = dst
			a4 = line
			invoke ext_emit.emit_alu_rr
			goto .ret

			.op_shift:
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_INT then
				goto .err_sh
			end
			t0 = mem64[tok + sapphire.TK_HI]
			if t0 ~= 0 then
				goto .err_sh
			end
			a3 = mem64[tok + sapphire.TK_LO]
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				if a3 == 0 then
					goto .err_sh
				end
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					t1 = 31
				else
					t1 = 63
				end
				if a3 >u t1 then
					goto .err_sh
				end
			else
				if a3 >u 63 then
					goto .err_sh
				end
			end
			a0 = ctx
			a1 = op
			a2 = dst
			a4 = line
			invoke ext_emit.emit_alu_ri
			goto .ret

			.err_phys_skip:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .skip_ret
			.err_phys_noskip:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .ret
			.err_unk_alias:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_unk_alias
			invoke ext_helpers.err
			goto .ret
			.err_imm:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_imm
			invoke ext_helpers.err
			goto .ret
			.err_imm_rng:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_imm_rng
			invoke ext_helpers.err
			goto .ret
			.err_sh:
			a0 = ctx
			a1 = line
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				addr.near @a2, ext.ext_m_port_sh
			else
				addr.near @a2, ext.ext_m_bad_sh
			end
			invoke ext_helpers.err
			goto .ret
			.err_rhs_noskip:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_rhs
			invoke ext_helpers.err
			goto .ret
			.err_rhs:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_rhs
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
		end
		ret
	end

// record_expand_note(x0=file, x1=line, x2=phys_reg)
// Records an elided `:=` note for `--expand` (only when ST_SHOW_EXPAND != 0).
// record_expand_note(a0=file, a1=line, a2=phys_reg)
// Records an elided `:=` note for `--expand` (only when ST_SHOW_EXPAND != 0).
record_expand_note:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let file @ abi.s0, line @ abi.s1, preg @ abi.s2, reg_or_cap @ abi.s3, stmt_or_buf @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			t0 = mem64[state + sapphire.ST_SHOW_EXPAND]
			if t0 == 0 then
				goto .ern_ret
			end
			file = a0
			line = a1
			preg = a2

			t0 = mem64[state + sapphire.ST_EXPAND_NOTE_LEN]
			t1 = mem64[state + sapphire.ST_EXPAND_NOTE_CAP]
			if t0 >=s t1 then
				if t1 == 0 then
					reg_or_cap = 64
				else
					reg_or_cap = t1
					reg_or_cap <<= 1
				end
				a0 = reg_or_cap
				t0 = ext.EN_SIZE
				a0 *= t0
				invoke sys.alloc
				stmt_or_buf = r0
				t0 = mem64[state + sapphire.ST_EXPAND_NOTE_LEN]
				if t0 ~= 0 then
					a1 = mem64[state + sapphire.ST_EXPAND_NOTES]
					a2 = t0
					t1 = ext.EN_SIZE
					a2 *= t1
					a3 = 0
					while a3 <s a2 do
						a4 = mem64[a1 + a3]
						mem64[stmt_or_buf + a3] = a4
						a3 += 8
					end
				end
				mem64[state + sapphire.ST_EXPAND_NOTES] = stmt_or_buf
				mem64[state + sapphire.ST_EXPAND_NOTE_CAP] = reg_or_cap
			end

			reg_or_cap = mem64[state + sapphire.ST_ACT_REG]
			if reg_or_cap >=s 0 then
				a0 = reg_or_cap
				invoke core.reg_ptr
				stmt_or_buf = mem64[r0 + sapphire.RG_STMT_LEN]
			else
				stmt_or_buf = mem64[state + sapphire.ST_STMT_LEN]
			end

			t0 = mem64[state + sapphire.ST_EXPAND_NOTE_LEN]
			a1 = mem64[state + sapphire.ST_EXPAND_NOTES]
			t1 = t0
			a2 = ext.EN_SIZE
			t1 *= a2
			a1 += t1
			t0 += 1
			mem64[state + sapphire.ST_EXPAND_NOTE_LEN] = t0
			mem64[a1 + ext.EN_REG_IDX] = reg_or_cap
			mem64[a1 + ext.EN_STMT_IDX] = stmt_or_buf
			mem64[a1 + ext.EN_FILE] = file
			mem64[a1 + ext.EN_LINE] = line
			mem64[a1 + ext.EN_REG] = preg
			.ern_ret:
		end
		ret
	end

// emit_one_note(a0=ExpandNote*)
emit_one_note:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let note @ abi.s0, col_start @ abi.s1, rname @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			note = a0
			a0 = '\t'
			invoke sys.out_push_byte
			col_start = mem64[state + sapphire.ST_OUT_LEN]
			addr.near @a0, ext.ext_s_eon_pfx
			invoke sys.out_cstr
			a0 = mem64[note + ext.EN_REG]
			a1 = 0
			invoke ext_native.phys_reg_name
			rname = r0
			a0 := r0
			invoke sys.out_cstr
			addr.near @a0, ext.ext_s_eon_eq
			invoke sys.out_cstr
			a0 = rname
			invoke sys.out_cstr
			// Pad to 28 bytes from col_start
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			a2 -= col_start
			a1 = 28
			if a2 <s a1 then
				a1 -= a2
				a0 = ' '
				invoke sys.out_fill
			end
			addr.near @a0, ext.ext_s_eon_cmt
			invoke sys.out_cstr
			a0 = mem64[note + ext.EN_FILE]
			if a0 ~= 0 then
				invoke debug_info.map_path
				a0 := r0
			else
				addr.near @a0, ext.ext_s_eon_mem
			end
			invoke sys.out_cstr
			a0 = ':'
			invoke sys.out_push_byte
			a0 = mem64[note + ext.EN_LINE]
			invoke sys.out_dec
			a0 = '\n'
			invoke sys.out_push_byte
		end
		ret
	end

// flush_notes_at(a0=reg_idx, a1=stmt_idx, a2=printed_flags)
flush_notes_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let ridx @ abi.s0, sidx @ abi.s1, flags_p @ abi.s2, i @ abi.s3, nlen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ridx = a0
			sidx = a1
			flags_p = a2
			i = 0
			nlen = mem64[state + sapphire.ST_EXPAND_NOTE_LEN]
			while i <s nlen do
				t0 = mem8[flags_p + i]
				if t0 == 0 then
					a0 = mem64[state + sapphire.ST_EXPAND_NOTES]
					t0 = i
					t1 = ext.EN_SIZE
					t0 *= t1
					a0 += t0
					t0 = mem64[a0 + ext.EN_REG_IDX]
					if t0 == ridx then
						t0 = mem64[a0 + ext.EN_STMT_IDX]
						if t0 == sidx then
							t0 = 1
							mem8[flags_p + i] = t0
							invoke emit_one_note
						end
					end
				end
				i += 1
			end
		end
		ret
	end

// write_expand_with_notes()
// Wrapper: calls write_expand_with_notes_to(0) to print to stdout.
write_expand_with_notes:
	do
		let a0 @ abi.arg0
		a0 = 0
		tail_invoke write_expand_with_notes_to
	end

align 4
// write_expand_with_notes_to(arg0=out_path_or_0) -> ret0=0 on success, non-zero on write error
// Interleaves elided `:=` notes with `core_emit.emit_stmt` for `expand`.
write_expand_with_notes_to:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let i @ abi.s0, nlen @ abi.s1, reg_p @ abi.s2, j @ abi.s3, slen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bin_copy: u64, bin_len: u64, printed: u64, stmts_p: u64, out_path: u64, ret_val: u64), align 16
			mem64[stack + frame.out_path] = a0
			i = mem64[state + sapphire.ST_OUT_BUF]
			nlen = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.bin_len] = nlen

			// Snapshot binary bytes into arena before reusing ST_OUT_BUF for stdout text
			a0 = nlen
			invoke sys.alloc
			mem64[stack + frame.bin_copy] = r0
			a1 = i
			a2 = nlen
			a3 = r0
			while a2 >=u 8 do
				t0 = mem64[a1]
				mem64[a3] = t0
				a1 += 8
				a3 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0 = mem8[a1]
				mem8[a3] = t0
				a1 += 1
				a3 += 1
				a2 -= 1
			end
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			// Allocate zeroed printed_flags[ST_EXPAND_NOTE_LEN]
			a0 = mem64[state + sapphire.ST_EXPAND_NOTE_LEN]
			invoke sys.alloc
			mem64[stack + frame.printed] = r0
			a1 = 0
			a2 = mem64[state + sapphire.ST_EXPAND_NOTE_LEN]
			t0 = 0
			while a1 <s a2 do
				mem8[r0 + a1] = t0
				a1 += 1
			end

			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 ~= sapphire.FMT_OBJECT then
				// Flat binary mode: walk i = 0 .. ST_STMT_LEN (inclusive for trailing notes)
				i = 0
				nlen = mem64[state + sapphire.ST_STMT_LEN]
				while i <=s nlen do
					a0 = -1
					a1 = i
					a2 = mem64[stack + frame.printed]
					invoke flush_notes_at
					if i <s nlen then
						a0 = i
						invoke core.stmt_ptr
						a0 := r0
						a1 = mem64[stack + frame.bin_copy]
						a2 = mem64[stack + frame.bin_len]
						a3 = mem64[state + sapphire.ST_ORG]
						invoke core_emit.emit_stmt
					end
					i += 1
				end
				// Flush any remaining unprinted notes (e.g., from region+emit in raw mode)
				i = 0
				nlen = mem64[state + sapphire.ST_EXPAND_NOTE_LEN]
				reg_p = mem64[stack + frame.printed]
				while i <s nlen do
					t0 = mem8[reg_p + i]
					if t0 == 0 then
						a0 = mem64[state + sapphire.ST_EXPAND_NOTES]
						t0 = i
						t1 = ext.EN_SIZE
						t0 *= t1
						a0 += t0
						invoke emit_one_note
					end
					i += 1
				end
			else
				// ELF64 object mode: walk each emitted region's RG_STMTS[0..RG_STMT_LEN]
				i = 0
				nlen = mem64[state + sapphire.ST_REG_LEN]
				while i <s nlen do
					a0 = i
					invoke core.reg_ptr
					reg_p = r0
					t0 = mem64[reg_p + sapphire.RG_EMITTED]
					if t0 ~= 0 then
						t0 = mem64[reg_p + sapphire.RG_STMTS]
						mem64[stack + frame.stmts_p] = t0
						slen = mem64[reg_p + sapphire.RG_STMT_LEN]
						j = 0
						while j <=s slen do
							a0 = i
							a1 = j
							a2 = mem64[stack + frame.printed]
							invoke flush_notes_at
							if j <s slen then
								a0 = j
								t0 = sapphire.SN_SIZE
								a0 *= t0
								t0 = mem64[stack + frame.stmts_p]
								a0 += t0
								a1 = mem64[reg_p + sapphire.RG_DATA_BUF]
								a2 = mem64[reg_p + sapphire.RG_DATA_LEN]
								a3 = 0
								invoke core_emit.emit_stmt
							end
							j += 1
						end
					end
					i += 1
				end
			end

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
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			else
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_file
				mem64[stack + frame.ret_val] = r0
			end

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
				t0 = mem8[a1]
				mem8[a3] = t0
				a1 += 1
				a3 += 1
				a2 -= 1
			end
			r0 = mem64[stack + frame.ret_val]
		end
		ret
	end

// parse_elide_copy(a0=ctx, a1=dst_name, a2=line)
// Parses `d := s` and `d:32 := s:32` (static-binding-elided copy).
parse_elide_copy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dname @ abi.s1, line @ abi.s2, dreg @ abi.s3, rname_or_sreg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			dname = a1
			line = a2

			// Restricted to `do portable` blocks
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 == 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_coloneq_np
				invoke ext_helpers.err
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .ec_ret
			end
			a0 = ctx
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				a1 = 4
			else
				a1 = 2
			end
			invoke ext_helpers.adv

			a0 = ctx
			a1 = dname
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = dname
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .ec_skip
				end
				a0 = dname
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					goto .ec_err_phys
				end
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_bad_dst
				invoke ext_helpers.err
				goto .ec_skip
			end
			dreg = r0

			// RHS must be IDENT (not qualified mod.CONST)
			a0 = ctx
			a1 = 0
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .ec_err_rhs
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .ec_err_rhs
			end
			rname_or_sreg = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_DOT then
					goto .ec_err_rhs
				end
			end
			a0 = ctx
			a1 = rname_or_sreg
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = rname_or_sreg
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .ec_skip
				end
				a0 = rname_or_sreg
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					goto .ec_err_phys
				end
				goto .ec_err_rhs
			end
			a3 = rname_or_sreg
			rname_or_sreg = r0
			a0 = ctx
			a1 = dname
			a2 = a3
			a3 = line
			invoke ext_alias.al_copy

			// Check matching :32 width
			a0 = ctx
			a1 = 1
			invoke ext_native.check_w32
			if r0 <s 0 then
				goto .ec_err_rhs
			end
			t0 = mem64[ctx + ext.EC_W32]
			if r0 ~= t0 then
				goto .ec_err_rhs
			end
			if r0 ~= 0 then
				a1 = 3
			else
				a1 = 1
			end
			a0 = ctx
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			// Track 64-bit handoff / 32-bit copy for alias-clobber check
			// (rname_or_sreg holds sreg now; peek previous token or save sname)
			t0 = mem64[ctx + ext.EC_W32]
			if t0 == 0 then
				if dreg == rname_or_sreg then
					a0 = mem64[ctx + ext.EC_FILE]
					a1 = line
					a2 = dreg
					invoke record_expand_note
					goto .ec_ret
				end
			end
			a0 = ctx
			a1 = dreg
			a2 = rname_or_sreg
			a3 = line
			invoke ext_emit.emit_copy
			goto .ec_ret

			.ec_err_phys:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .ec_skip
			.ec_err_rhs:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_rhs
			invoke ext_helpers.err
			.ec_skip:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ec_ret:
			t0 = 0
			mem64[ctx + ext.EC_W32] = t0
		end
		ret
	end

// parse_umulh_rhs(a0=ctx, a1=dname, a2=dreg, a3=line)
// Parses `d = umulh(a, b)` after `=`; emits unsigned 64x64 high-half multiply.
parse_umulh_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dname @ abi.s1, dreg @ abi.s2, line @ abi.s3, name @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r1: u64, r2: u64), align 16
			ctx = a0
			dname = a1
			dreg = a2
			line = a3
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .pum_err_32
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pum_err_shape
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pum_err_shape
			end
			name = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = name
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = name
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .pum_skip
				end
				a0 = name
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					goto .pum_err_phys
				end
				goto .pum_err_shape
			end
			mem64[stack + frame.r1] = r0
			a0 = ctx
			a1 = name
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .pum_err_shape
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_COLON then
				goto .pum_err_32
			end
			if t0 ~= sapphire.TOK_COMMA then
				goto .pum_err_shape
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pum_err_shape
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pum_err_shape
			end
			name = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = name
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = name
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .pum_skip
				end
				a0 = name
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					goto .pum_err_phys
				end
				goto .pum_err_shape
			end
			mem64[stack + frame.r2] = r0
			a0 = ctx
			a1 = name
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .pum_err_shape
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_COLON then
				goto .pum_err_32
			end
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pum_err_shape
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = dreg
			a2 = mem64[stack + frame.r1]
			a3 = mem64[stack + frame.r2]
			a4 = line
			invoke ext_emit.emit_umulh
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .pum_ret
			.pum_err_32:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_umulh_32
			invoke ext_helpers.err
			goto .pum_skip
			.pum_err_phys:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .pum_skip
			.pum_err_shape:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_umulh_shape
			invoke ext_helpers.err
			.pum_skip:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.pum_ret:
		end
		ret
	end

// parse_compound(a0=ctx, a1=dst_name, a2=binop_tok, a3=line)
// Already checked: tok[0]=IDENT(dst_name), [':', 32], compound_op
parse_compound:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dname @ abi.s1, binop @ abi.s2, line @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			dname = a1
			binop = a2
			line = a3

			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				a1 = 4
			else
				a1 = 2
			end
			invoke ext_helpers.adv

			a0 = ctx
			a1 = dname
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = dname
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 == 0 then
					t0 = mem64[ctx + ext.EC_PORTABLE]
					if t0 ~= 0 then
						a0 = dname
						invoke ext_native.is_any_arch_reg
						if r0 ~= 0 then
							a0 = ctx
							a1 = line
							addr.near @a2, ext.ext_m_port_phys
							invoke ext_helpers.err
							goto .cmp_skip
						end
					end
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_bad_dst
					invoke ext_helpers.err
				end
				.cmp_skip:
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .ret
			end

			a1 = r0
			a0 = ctx
			a2 = binop
			a3 = line
			// Compound op reads dname (and rhs inside parse_binop_rhs) then writes dname
			mem64[ctx + ext.EC_LAST_AT] = a1
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = mem64[ctx + ext.EC_LAST_AT]
			a2 = binop
			a3 = line
			invoke parse_binop_rhs
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			.ret:
			t0 = 0
			mem64[ctx + ext.EC_W32] = t0
		end
		ret
	end

// parse_assign(a0=ctx, a1=dst_name, a2=line)
// Already checked: tok[0]=IDENT(dst_name), [':', 32], TOK_EQ
parse_assign:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, dname @ abi.s1, line @ abi.s2, dreg @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(uop: u64, aux1: u64, aux2: u64, dother: u64, rother: u64, ma: ext.ExtMemArgs, pca: ext.PortCheckArgs), align 16
			ctx = a0
			dname = a1
			line = a2

			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				a1 = 4
			else
				a1 = 2
			end
			invoke ext_helpers.adv

			a0 = ctx
			a1 = dname
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = dname
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .skip_ret
				end
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = dname
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						goto .err_phys
					end
				end
				goto .err_dst
			end
			dreg = r0
			mem64[stack + frame.dother] = r1

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_rhs
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				goto .err_rhs
			end
			if t0 == sapphire.TOK_EOF then
				goto .err_rhs
			end

			// Case 1c: Unary in-place `d = -d` / `d = ~d` (and `:32` views)
			if t0 == sapphire.TOK_MINUS then
				goto .try_unary
			end
			if t0 == sapphire.TOK_TILDE then
				goto .try_unary
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .rhs_imm
			end
			cur = mem64[r0 + sapphire.TK_TEXT]
			goto .chk_load

			.try_unary:
			mem64[stack + frame.uop] = t0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .rhs_imm
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .rhs_imm
			end
			cur = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = 2
			invoke ext_helpers.peek_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_DOT then
					goto .rhs_imm
				end
			end
			a0 = ctx
			a1 = cur
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = cur
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						goto .err_phys
					end
				end
				goto .rhs_imm
			end
			mem64[stack + frame.aux1] = r0
			mem64[stack + frame.rother] = r1
			a0 = ctx
			a1 = 2
			invoke ext_native.check_w32
			if r0 <s 0 then
				goto .err_rhs
			end
			mem64[stack + frame.aux2] = r0
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t1 = mem64[ctx + ext.EC_W32]
				if t1 ~= r0 then
					goto .err_rhs
				end
			end
			t0 = mem64[stack + frame.aux1]
			if t0 ~= dreg then
				goto .err_unary_inplace
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.rother]
				t1 = mem64[stack + frame.dother]
				if t0 ~= t1 then
					goto .err_unary_inplace
				end
			end
			t0 = mem64[stack + frame.aux2]
			if t0 ~= 0 then
				a1 = 4
			else
				a1 = 2
			end
			a0 = ctx
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = mem64[stack + frame.uop]
			a2 = dreg
			a3 = line
			invoke ext_emit.emit_unary
			a0 = ctx
			a1 = cur
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .ret

			.chk_load:
			// Case 1: Load `d = [s]memW[p {+- off | + idx [* S]}]` or `d = mmioW[p {+- off}]`
			a0 = cur
			invoke ext_alias.mem_width
			if r0 == 0 then
				a0 = cur
				invoke ext_alias.mmio_width
				r1 = 0
			end
			if r0 ~= 0 then
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					if r0 == 8 then
						goto .err_rhs
					end
					if r1 ~= 0 then
						goto .err_rhs
					end
				end
				a0 = ctx
				a1 = line
				addr_stack @a2, frame.ma
				invoke parse_mem_access
				if r0 == 0 then
					goto .skip_ret
				end
				a0 = ctx
				invoke ext_helpers.expect_eol
				addr_stack @a0, frame.ma
				mem64[a0 + ext.EMA_CTX] = ctx
				mem64[a0 + ext.EMA_REG] = dreg
				mem64[a0 + ext.EMA_LINE] = line
				invoke ext_emit.emit_load
				a0 = ctx
				a1 = dname
				a2 = line
				invoke ext_alias.al_write
				goto .ret
			end

			// Case 1b: `d = sext8/16/32(s)` / `d = zext8/16(s)`
			a0 = cur
			invoke ext_alias.extend_kind
			if r0 ~= 0 then
				mem64[stack + frame.aux1] = r0
				mem64[stack + frame.aux2] = r1
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					if r1 ~= 0 then
						if r0 == 32 then
							goto .err_rhs
						end
					end
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .err_rhs
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LPAREN then
					goto .err_rhs
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .err_rhs
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .err_rhs
				end
				cur = mem64[r0 + sapphire.TK_TEXT]
				a0 = ctx
				a1 = cur
				invoke ext_alias.resolve_reg
				if r0 <s 0 then
					t0 = mem64[ctx + ext.EC_PORTABLE]
					if t0 ~= 0 then
						a0 = cur
						invoke ext_native.is_any_arch_reg
						if r0 ~= 0 then
							goto .err_phys
						end
					end
					goto .err_rhs
				end
				mem64[stack + frame.uop] = r0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .err_rhs
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RPAREN then
					goto .err_rhs
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.expect_eol
				a0 = ctx
				a1 = dreg
				a2 = mem64[stack + frame.uop]
				a3 = mem64[stack + frame.aux1]
				a4 = mem64[stack + frame.aux2]
				a5 = line
				invoke ext_emit.emit_extend
				a0 = ctx
				a1 = cur
				a2 = line
				invoke ext_alias.al_read
				a0 = ctx
				a1 = dname
				a2 = line
				invoke ext_alias.al_write
				goto .ret
			end

			// Case 1b2: `d = bswap{16,32,64}(s)` / `clz{32,64}(s)` / `ctz{32,64}(s)` / `popcnt{32,64}(s)` / `rol{32,64}(s, k)` / `ror{32,64}(s, k)`
			a0 = cur
			invoke ext_alias.bitop_kind
			if r0 ~= 0 then
				mem64[stack + frame.aux1] = r0
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					match r0
						when ext.BOP_BSWAP64, ext.BOP_CLZ64, ext.BOP_CTZ64, ext.BOP_POPCNT64, ext.BOP_ROL64, ext.BOP_ROR64 goto .err_rhs
					end
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .err_rhs
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LPAREN then
					goto .err_rhs
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .err_rhs
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .err_rhs
				end
				cur = mem64[r0 + sapphire.TK_TEXT]
				a0 = ctx
				a1 = cur
				invoke ext_alias.resolve_reg
				if r0 <s 0 then
					t0 = mem64[ctx + ext.EC_PORTABLE]
					if t0 ~= 0 then
						a0 = cur
						invoke ext_native.is_any_arch_reg
						if r0 ~= 0 then
							goto .err_phys
						end
					end
					goto .err_rhs
				end
				mem64[stack + frame.uop] = r0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				t0 = mem64[stack + frame.aux1]
				if t0 >=s ext.BOP_ROL32 then
					// 2-argument rotate: op(src, k)
					a0 = ctx
					invoke ext_helpers.cur_tok
					if r0 == 0 then
						goto .err_rhs
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_COMMA then
						goto .err_rhs
					end
					a0 = ctx
					a1 = 1
					invoke ext_helpers.adv
					a0 = mem64[ctx + ext.EC_TOKS]
					a1 = mem64[ctx + ext.EC_NTOKS]
					a2 = mem64[ctx + ext.EC_POS_PTR]
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.parse
					if r0 == 0 then
						goto .skip_ret
					end
					mem64[stack + frame.aux2] = r0
					a0 = ctx
					invoke ext_helpers.cur_tok
					if r0 == 0 then
						goto .err_rhs
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_RPAREN then
						goto .err_rhs
					end
					a0 = ctx
					a1 = 1
					invoke ext_helpers.adv
					a0 = ctx
					invoke ext_helpers.expect_eol
					a0 = ctx
					a1 = dreg
					a2 = mem64[stack + frame.uop]
					a3 = mem64[stack + frame.aux1]
					a4 = mem64[stack + frame.aux2]
					a5 = line
					invoke ext_emit.emit_rot
					addr_stack @a0, frame.pca
					mem64[a0 + ext.PCA_CTX] = ctx
					t0 = ext.PCHK_K_ROT
					mem64[a0 + ext.PCA_KIND] = t0
					t0 = mem64[stack + frame.aux2]
					mem64[a0 + ext.PCA_EXPR] = t0
					t0 = 0
					mem64[a0 + ext.PCA_SLOT] = t0
					t1 = mem64[stack + frame.aux1]
					if t1 == ext.BOP_ROL32 then
						t0 = 1
					elseif t1 == ext.BOP_ROR32 then
						t0 = 1
					end
					mem64[a0 + ext.PCA_AUX1] = t0
					t0 = 0
					mem64[a0 + ext.PCA_AUX2] = t0
					mem64[a0 + ext.PCA_LINE] = line
					invoke ext_native.record_port_check
				else
					a0 = ctx
					invoke ext_helpers.cur_tok
					if r0 == 0 then
						goto .err_rhs
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_RPAREN then
						goto .err_rhs
					end
					a0 = ctx
					a1 = 1
					invoke ext_helpers.adv
					a0 = ctx
					invoke ext_helpers.expect_eol
					a0 = ctx
					a1 = dreg
					a2 = mem64[stack + frame.uop]
					a3 = mem64[stack + frame.aux1]
					a4 = line
					invoke ext_emit.emit_bitop
				end
				a0 = ctx
				a1 = cur
				a2 = line
				invoke ext_alias.al_read
				a0 = ctx
				a1 = dname
				a2 = line
				invoke ext_alias.al_write
				goto .ret
			end

			// Case 1b2c: Portable unsigned high-half multiply: `d = umulh(a, b)`
			a0 = cur
			addr.near @a1, ext.ext_kw_umulh
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_LPAREN then
						a0 = ctx
						a1 = dname
						a2 = dreg
						a3 = line
						invoke parse_umulh_rhs
						goto .ret
					end
				end
			end

			// Case 1b2d: Portable signed high-half multiply: `d = smulh(a, b)`
			a0 = cur
			addr.near @a1, ext_ergo.kw_smulh
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_LPAREN then
						a0 = ctx
						a1 = dname
						a2 = dreg
						a3 = line
						invoke ext_ergo.parse_smulh_rhs
						goto .ret
					end
				end
			end

			// Case 1b2e: Explicit branchless select: `d = select(cond, a, b)`
			a0 = cur
			addr.near @a1, ext_ergo.kw_select
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_LPAREN then
						a0 = ctx
						a1 = dname
						a2 = dreg
						a3 = line
						invoke ext_ergo.parse_select_rhs
						goto .ret
					end
				end
			end

			// Case 1b2f: Portable atomic load/RMW: `d = atomic.{load,xadd,xchg,cas}{32,64}(...)`
			a0 = cur
			addr.near @a1, ext_ergo.kw_atomic
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_DOT then
						a0 = ctx
						a1 = dname
						a2 = dreg
						a3 = line
						invoke ext_ergo.parse_atomic_rhs
						goto .ret
					end
				end
			end

			// Case 1b2g: Typed struct-field load: `d = field[base + Struct.member]`
			a0 = cur
			addr.near @a1, ext_ergo2.kw_field
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_LBRACKET then
						a0 = ctx
						a1 = dname
						a2 = dreg
						a3 = line
						invoke ext_ergo2.parse_field_load
						goto .ret
					end
				end
			end

			// Case 1b2h: Portable vector movemask: `d = vmovemask8(vr)`
			a0 = cur
			addr.near @a1, ext_ergo2.kw_vmovemask8
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_LPAREN then
						a0 = ctx
						a1 = dname
						a2 = dreg
						a3 = line
						invoke ext_ergo2.parse_vmovemask_rhs
						goto .ret
					end
				end
			end

			// Case 1b3: Portable scalar FP intrinsics: `d = f32_sqrt(s)` / `d = f64_add(a, b)` / `d = f64_cmp_lt(a, b)`
			a0 = cur
			invoke ext_alias.fpop_kind
			if r0 ~= 0 then
				mem64[stack + frame.aux1] = r0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_LPAREN then
						t0 = mem64[ctx + ext.EC_W32]
						if t0 ~= 0 then
							t1 = mem64[stack + frame.aux1]
							match t1
								when ext.FPOP_F64_SQRT, ext.FPOP_F32_TO_F64, ext.FPOP_I64_TO_F64, ext.FPOP_F32_TO_I64, ext.FPOP_F64_TO_I64, ext.FPOP_F64_ADD, ext.FPOP_F64_SUB, ext.FPOP_F64_MUL, ext.FPOP_F64_DIV, ext.FPOP_F64_MIN, ext.FPOP_F64_MAX goto .err_rhs
							end
						end
						a0 = ctx
						a1 = 2
						invoke ext_helpers.adv
						a0 = ctx
						invoke ext_helpers.cur_tok
						if r0 == 0 then
							goto .err_rhs
						end
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_IDENT then
							goto .err_rhs
						end
						cur = mem64[r0 + sapphire.TK_TEXT]
						a0 = ctx
						a1 = cur
						invoke ext_alias.resolve_reg
						if r0 <s 0 then
							a0 = ctx
							a1 = cur
							a2 = line
							invoke ext_alias.check_unmapped_pin
							if r0 ~= 0 then
								goto .skip_ret
							end
							t0 = mem64[ctx + ext.EC_PORTABLE]
							if t0 ~= 0 then
								a0 = cur
								invoke ext_native.is_any_arch_reg
								if r0 ~= 0 then
									goto .err_phys
								end
							end
							goto .err_rhs
						end
						mem64[stack + frame.uop] = r0
						mem64[stack + frame.rother] = cur
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						t0 = mem64[stack + frame.aux1]
						if t0 >=s ext.FPOP_F32_ADD then
							a0 = ctx
							invoke ext_helpers.cur_tok
							if r0 == 0 then
								goto .err_rhs
							end
							t0 = mem64[r0 + sapphire.TK_KIND]
							if t0 ~= sapphire.TOK_COMMA then
								goto .err_rhs
							end
							a0 = ctx
							a1 = 1
							invoke ext_helpers.adv
							a0 = ctx
							invoke ext_helpers.cur_tok
							if r0 == 0 then
								goto .err_rhs
							end
							t0 = mem64[r0 + sapphire.TK_KIND]
							if t0 ~= sapphire.TOK_IDENT then
								goto .err_rhs
							end
							cur = mem64[r0 + sapphire.TK_TEXT]
							a0 = ctx
							a1 = cur
							invoke ext_alias.resolve_reg
							if r0 <s 0 then
								a0 = ctx
								a1 = cur
								a2 = line
								invoke ext_alias.check_unmapped_pin
								if r0 ~= 0 then
									goto .skip_ret
								end
								t0 = mem64[ctx + ext.EC_PORTABLE]
								if t0 ~= 0 then
									a0 = cur
									invoke ext_native.is_any_arch_reg
									if r0 ~= 0 then
										goto .err_phys
									end
								end
								goto .err_rhs
							end
							mem64[stack + frame.aux2] = r0
							a0 = ctx
							a1 = 1
							invoke ext_helpers.adv
						else
							t0 = 0
							mem64[stack + frame.aux2] = t0
						end
						a0 = ctx
						invoke ext_helpers.cur_tok
						if r0 == 0 then
							goto .err_rhs
						end
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_RPAREN then
							goto .err_rhs
						end
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						a0 = ctx
						invoke ext_helpers.expect_eol
						a0 = ctx
						a1 = dreg
						a2 = mem64[stack + frame.uop]
						a3 = mem64[stack + frame.aux2]
						a4 = mem64[stack + frame.aux1]
						a5 = line
						invoke ext_emit.emit_fpop
						a0 = ctx
						a1 = mem64[stack + frame.rother]
						a2 = line
						invoke ext_alias.al_read
						t0 = mem64[stack + frame.aux1]
						if t0 >=s ext.FPOP_F32_ADD then
							a0 = ctx
							a1 = cur
							a2 = line
							invoke ext_alias.al_read
						end
						a0 = ctx
						a1 = dname
						a2 = line
						invoke ext_alias.al_write
						goto .ret
					end
				end
			end

			// If next token is '.', this is a qualified constant (mod.CONST) -> Case 4 imm load
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_DOT then
					goto .rhs_imm
				end
			end

			a0 = ctx
			a1 = cur
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = cur
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .skip_ret
				end
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = cur
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						goto .err_phys
					end
				end
				goto .rhs_imm
			end
			mem64[stack + frame.aux1] = r0
			mem64[stack + frame.rother] = r1

			a0 = ctx
			a1 = 1
			invoke ext_native.check_w32
			if r0 <s 0 then
				goto .err_rhs
			end
			mem64[stack + frame.aux2] = r0
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t1 = mem64[ctx + ext.EC_W32]
				if t1 ~= r0 then
					goto .err_rhs
				end
			end
			if r0 ~= 0 then
				a1 = 3
			else
				a1 = 1
			end
			a0 = ctx
			invoke ext_helpers.peek_tok
			mem64[stack + frame.uop] = r0
			a0 := r0
			invoke ext_helpers.is_eol
			if r0 ~= 0 then
				// Case 2: Copy `d = s` (emits move even if d == s)
				t0 = mem64[stack + frame.aux2]
				if t0 ~= 0 then
					a1 = 3
				else
					a1 = 1
				end
				a0 = ctx
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.expect_eol
				a0 = ctx
				a1 = dreg
				a2 = mem64[stack + frame.aux1]
				a3 = line
				invoke ext_emit.emit_copy
				a0 = ctx
				a1 = dname
				a2 = cur
				a3 = line
				invoke ext_alias.al_copy
				goto .ret
			end

			// Case 3: Two-address binary op `d = d op rhs`
			t0 = mem64[stack + frame.aux1]
			if t0 ~= dreg then
				goto .err_twoaddr
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.rother]
				t1 = mem64[stack + frame.dother]
				if t0 ~= t1 then
					goto .err_twoaddr
				end
			end
			t0 = mem64[stack + frame.uop]
			t0 = mem64[t0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_CARET then
				t0 = sapphire.TOK_TILDE
			end
			mem64[stack + frame.uop] = t0
			if t0 ~= sapphire.TOK_PLUS then
				if t0 ~= sapphire.TOK_MINUS then
					if t0 ~= sapphire.TOK_STAR then
						if t0 ~= sapphire.TOK_AMP then
							if t0 ~= sapphire.TOK_PIPE then
								if t0 ~= sapphire.TOK_TILDE then
									if t0 ~= sapphire.TOK_SHL then
										if t0 ~= sapphire.TOK_SHR then
											goto .err_rhs
										end
									end
								end
							end
						end
					end
				end
			end
			t0 = mem64[stack + frame.aux2]
			if t0 ~= 0 then
				a1 = 4
			else
				a1 = 2
			end
			a0 = ctx
			invoke ext_helpers.adv
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = dreg
			a2 = mem64[stack + frame.uop]
			a3 = line
			invoke parse_binop_rhs
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .ret

			.rhs_imm:
			// Case 4: Immediate / named constant load `d = k` -> single native `mov`
			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .skip_ret
			end
			cur = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = dreg
			a2 = cur
			a3 = line
			invoke ext_emit.emit_mov_imm
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a1 = r0
				addr_stack @a0, frame.pca
				mem64[a0 + ext.PCA_CTX] = ctx
				t0 = ext.PCHK_K_MOV
				mem64[a0 + ext.PCA_KIND] = t0
				mem64[a0 + ext.PCA_EXPR] = cur
				mem64[a0 + ext.PCA_SLOT] = a1
				t0 = 0
				mem64[a0 + ext.PCA_AUX1] = t0
				mem64[a0 + ext.PCA_AUX2] = t0
				mem64[a0 + ext.PCA_LINE] = line
				invoke ext_native.record_port_check
			end
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .ret

			.err_phys:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .skip_ret
			.err_dst:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_dst
			invoke ext_helpers.err
			goto .skip_ret
			.err_twoaddr:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_twoaddr
			invoke ext_helpers.err
			goto .skip_ret
			.err_unary_inplace:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_unary_inplace
			invoke ext_helpers.err
			goto .skip_ret
			.err_rhs:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_rhs
			invoke ext_helpers.err
			.skip_ret:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
			t0 = 0
			mem64[ctx + ext.EC_W32] = t0
		end
		ret
	end

// parse_label_target(a0=ctx, a1=line) -> r0=Expr* (or 0 on error; does NOT consume EOL)
parse_label_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, tok @ abi.s2, sym @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			line = a1

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_tgt
			end
			tok = r0
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_DOT_IDENT then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = sapphire.EXPR_LOCAL
				a1 = line
				a2 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_node
				t0 = mem64[tok + sapphire.TK_TEXT]
				mem64[r0 + sapphire.EX_B] = t0
				goto .ret
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_tgt
			end

			// Check mod.name
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_DOT then
					a0 = ctx
					a1 = 2
					invoke ext_helpers.peek_tok
					if r0 == 0 then
						goto .err_tgt
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_IDENT then
						goto .err_tgt
					end
					sym = mem64[r0 + sapphire.TK_TEXT]
					a0 = ctx
					a1 = 3
					invoke ext_helpers.adv
					a0 = sapphire.EXPR_QUAL
					a1 = line
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_node
					t0 = mem64[tok + sapphire.TK_TEXT]
					mem64[r0 + sapphire.EX_A] = t0
					mem64[r0 + sapphire.EX_B] = sym
					goto .ret
				end
			end

			sym = mem64[tok + sapphire.TK_TEXT]
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = sym
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_port_phys
					invoke ext_helpers.err
					r0 = 0
					goto .ret
				end
			end
			a0 = sym
			invoke core.is_reserved
			if r0 ~= 0 then
				goto .err_tgt
			end
			a0 = sym
			invoke ext_helpers.is_syntax_word
			if r0 ~= 0 then
				goto .err_tgt
			end
			a0 = ctx
			a1 = sym
			invoke ext_helpers.find_alias
			if r0 >=s 0 then
				goto .err_tgt
			end

			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = sapphire.EXPR_SYM
			a1 = line
			a2 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_node
			mem64[r0 + sapphire.EX_B] = sym
			goto .ret

			.err_tgt:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_goto
			invoke ext_helpers.err
			r0 = 0
			.ret:
		end
		ret
	end

// parse_invoke(a0=ctx, a1=line) -> emits native `call <target>` (x86-64) or `bl <target>` (AArch64)
parse_invoke:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, tgt @ abi.s2, insn @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			line = a1
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = mem64[ctx + ext.EC_FRAME]
				if t0 ~= 0 then
					t0 = mem64[t0 + frames.FR_CALL_ALIGN]
					if t0 == 0 then
						a0 = ctx
						a1 = line
						addr.near @a2, ext.ext_m_port_align
						invoke ext_helpers.err
						goto .inv_fail
					end
				end
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke parse_label_target
			if r0 == 0 then
				goto .inv_fail
			end
			tgt = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_LPAREN then
					a0 = ctx
					a1 = tgt
					a2 = 0
					a3 = line
					invoke ext_ergo2.parse_invoke_args
					if r0 == 0 then
						goto .inv_fail
					end
				end
			end
			a0 = ctx
			invoke ext_helpers.expect_eol
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				a0 = ctx
				addr.near @a1, ext.ext_mn_call
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = tgt
				a2 = line
				invoke ext_emit.xop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				a0 = ctx
				addr.near @a1, ext.ext_mn_bl
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = tgt
				a2 = line
				invoke ext_emit.aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			end
			a0 = ctx
			a1 = tgt
			a2 = line
			a3 = 0
			invoke ext_alias.al_check_invoke
			goto .inv_ret
			.inv_fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.inv_ret:
		end
		ret
	end

// parse_goto(a0=ctx, a1=line)
parse_goto:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, tgt @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke parse_label_target
			if r0 == 0 then
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .ret
			end
			tgt = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = tgt
			a2 = line
			invoke ext_emit.emit_jump_expr
			a0 = 1
			mem64[ctx + ext.EC_LAST_TERM] = a0
			a0 = ctx
			a1 = tgt
			a2 = mem64[ctx + ext.EC_AL_MASK]
			invoke ext_alias.al_goto_label
			a0 = 64
			mem64[ctx + ext.EC_AL_MASK] = a0
			.ret:
		end
		ret
	end

