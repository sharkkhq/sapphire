// Portable contracts

contract buf_app
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract parse_any_gp_reg
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end
contract fmt_phys_reg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract snapshot_aliases
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract record_match_arm
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract parse_assert_distinct
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end
contract parse_if
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_while
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_repeat
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_match
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_block
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_do_block
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ---- Structured Control Flow ----

// parse_if(a0=ctx, a1=line)
// if g then A [elseif g_i then A_i]* [else E] end
parse_if:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, exit_lbl @ abi.s2, had_multi @ abi.s3, next_lbl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(grd: ext.ExtGuard, stop_r: u64, al_entry: u64, al_exit: u64, al_wr_entry: u64, al_wr_exit: u64, p_pos: u64, q_pos: u64, after_end: u64, bkw: u64, is_brk: u64), align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv

			a0 = mem64[ctx + ext.EC_AL_MASK]
			mem64[stack + frame.al_entry] = a0
			a0 = 64
			mem64[stack + frame.al_exit] = a0
			a0 = 0
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a1 = mem64[ctx + ext.EC_LOOP_LEN]
				if a1 >s 0 then
					a1 -= 1
					a1 <<= 7
					t0 = mem64[ctx + ext.EC_AL_LOOPS]
					t0 += a1
					a0 = mem64[t0 + ext.ALF_WRITTEN]
				end
			end
			mem64[stack + frame.al_wr_entry] = a0
			a0 = 63
			mem64[stack + frame.al_wr_exit] = a0

			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			exit_lbl = r0
			had_multi = 0

			.arm_guard:
			a0 = mem64[stack + frame.al_entry]
			mem64[ctx + ext.EC_AL_MASK] = a0
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a1 = mem64[ctx + ext.EC_LOOP_LEN]
				if a1 >s 0 then
					a1 -= 1
					a1 <<= 7
					t0 = mem64[ctx + ext.EC_AL_LOOPS]
					t0 += a1
					a0 = mem64[stack + frame.al_wr_entry]
					mem64[t0 + ext.ALF_WRITTEN] = a0
				end
			end
			t0 = 0
			mem64[ctx + ext.EC_ALIAS_REFS] = t0
			mem64[ctx + ext.EC_ALIAS_FIRST] = t0
			a0 = ctx
			addr_stack @a1, frame.grd
			addr.near @a2, ext.ext_kw_then
			a3 = line
			invoke ext_stmt.parse_guard
			if r0 == 0 then
				goto .ret
			end

			// Direct-branch optimization: `if <guard> then break|continue|goto <lbl> end`
			if had_multi == 0 then
				t0 = mem64[ctx + ext.EC_POS_PTR]
				t0 = mem64[t0]
				mem64[stack + frame.p_pos] = t0
				t1 = mem64[ctx + ext.EC_NTOKS]
				while t0 <s t1 do
					a0 = mem64[ctx + ext.EC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t1 = mem64[r0 + sapphire.TK_KIND]
					if t1 ~= sapphire.TOK_NEWLINE then
						break
					end
					t0 = mem64[stack + frame.p_pos]
					t0 += 1
					mem64[stack + frame.p_pos] = t0
					t1 = mem64[ctx + ext.EC_NTOKS]
				end
				t0 = mem64[stack + frame.p_pos]
				t1 = mem64[ctx + ext.EC_NTOKS]
				if t0 <s t1 then
					a0 = mem64[ctx + ext.EC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t1 = mem64[r0 + sapphire.TK_KIND]
					if t1 == sapphire.TOK_IDENT then
						a0 = mem64[r0 + sapphire.TK_TEXT]
						mem64[stack + frame.bkw] = a0
						addr.near @a1, ext.ext_kw_break
						invoke sys.streq
						if r0 ~= 0 then
							t0 = 1
							mem64[stack + frame.is_brk] = t0
							goto .if_try_brk_cnt
						end
						a0 = mem64[stack + frame.bkw]
						addr.near @a1, ext.ext_kw_continue
						invoke sys.streq
						if r0 ~= 0 then
							t0 = 0
							mem64[stack + frame.is_brk] = t0
							.if_try_brk_cnt:
							t0 = mem64[ctx + ext.EC_LOOP_LEN]
							if t0 == 0 then
								goto .if_no_direct
							end
							t0 = mem64[stack + frame.p_pos]
							t0 += 1
							mem64[stack + frame.q_pos] = t0
							t1 = mem64[ctx + ext.EC_NTOKS]
							if t0 <s t1 then
								a0 = mem64[ctx + ext.EC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t1 = mem64[r0 + sapphire.TK_KIND]
								if t1 ~= sapphire.TOK_NEWLINE then
									if t1 ~= sapphire.TOK_EOF then
										goto .if_no_direct
									end
								end
							end
							t0 = mem64[stack + frame.q_pos]
							t1 = mem64[ctx + ext.EC_NTOKS]
							while t0 <s t1 do
								a0 = mem64[ctx + ext.EC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t1 = mem64[r0 + sapphire.TK_KIND]
								if t1 ~= sapphire.TOK_NEWLINE then
									break
								end
								t0 = mem64[stack + frame.q_pos]
								t0 += 1
								mem64[stack + frame.q_pos] = t0
								t1 = mem64[ctx + ext.EC_NTOKS]
							end
							t0 = mem64[stack + frame.q_pos]
							t1 = mem64[ctx + ext.EC_NTOKS]
							if t0 >=s t1 then
								goto .if_no_direct
							end
							a0 = mem64[ctx + ext.EC_TOKS]
							a1 = t0
							invoke lexer.tok_ptr
							t1 = mem64[r0 + sapphire.TK_KIND]
							if t1 ~= sapphire.TOK_IDENT then
								goto .if_no_direct
							end
							a0 = mem64[r0 + sapphire.TK_TEXT]
							addr.near @a1, ext.ext_kw_end
							invoke sys.streq
							if r0 == 0 then
								goto .if_no_direct
							end
							t0 = mem64[stack + frame.q_pos]
							t0 += 1
							mem64[stack + frame.after_end] = t0
							t1 = mem64[ctx + ext.EC_NTOKS]
							if t0 <s t1 then
								a0 = mem64[ctx + ext.EC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t1 = mem64[r0 + sapphire.TK_KIND]
								if t1 == sapphire.TOK_NEWLINE then
									t0 = mem64[stack + frame.after_end]
									t0 += 1
									mem64[stack + frame.after_end] = t0
								elseif t1 ~= sapphire.TOK_EOF then
									goto .if_no_direct
								end
							end
							t0 = mem64[ctx + ext.EC_LOOP_LEN]
							t0 -= 1
							t0 <<= 4
							t1 = mem64[ctx + ext.EC_LOOPS]
							t1 += t0
							t0 = mem64[stack + frame.is_brk]
							if t0 ~= 0 then
								a0 = mem64[t1]
							else
								a0 = mem64[t1 + 8]
							end
							a1 = line
							a2 = mem64[ctx + ext.EC_FILE]
							invoke expr.make_priv_sym
							a2 = r0
							a0 = ctx
							addr_stack @a1, frame.grd
							a3 = line
							invoke ext_emit.emit_true_branch
							t0 = mem64[ctx + ext.EC_AL_WNAME]
							if t0 ~= 0 then
								t0 = mem64[ctx + ext.EC_LOOP_LEN]
								t0 -= 1
								t0 <<= 7
								t1 = mem64[ctx + ext.EC_AL_LOOPS]
								t1 += t0
								a2 = mem64[stack + frame.is_brk]
								if a2 ~= 0 then
									a0 = mem64[t1 + ext.ALF_BRK]
								else
									a0 = mem64[t1 + ext.ALF_CONT]
								end
								a1 = mem64[stack + frame.al_entry]
								invoke ext_alias.al_join
								t0 = mem64[ctx + ext.EC_LOOP_LEN]
								t0 -= 1
								t0 <<= 7
								t1 = mem64[ctx + ext.EC_AL_LOOPS]
								t1 += t0
								a2 = mem64[stack + frame.is_brk]
								if a2 ~= 0 then
									mem64[t1 + ext.ALF_BRK] = r0
								else
									mem64[t1 + ext.ALF_CONT] = r0
								end
								a0 = mem64[stack + frame.al_entry]
								mem64[ctx + ext.EC_AL_MASK] = a0
							end
							t0 = mem64[ctx + ext.EC_POS_PTR]
							t1 = mem64[stack + frame.after_end]
							mem64[t0] = t1
							t0 = 0
							mem64[ctx + ext.EC_LAST_TERM] = t0
							goto .ret
						end

						a0 = mem64[stack + frame.bkw]
						addr.near @a1, ext.ext_kw_goto
						invoke sys.streq
						if r0 ~= 0 then
							t0 = mem64[stack + frame.p_pos]
							t0 += 1
							t1 = mem64[ctx + ext.EC_NTOKS]
							if t0 >=s t1 then
								goto .if_no_direct
							end
							a0 = mem64[ctx + ext.EC_TOKS]
							a1 = t0
							invoke lexer.tok_ptr
							t1 = mem64[r0 + sapphire.TK_KIND]
							if t1 == sapphire.TOK_IDENT then
								t0 = mem64[ctx + ext.EC_PORTABLE]
								if t0 ~= 0 then
									a0 = mem64[r0 + sapphire.TK_TEXT]
									invoke ext_native.is_any_arch_reg
									if r0 ~= 0 then
										goto .if_no_direct
									end
								end
							elseif t1 ~= sapphire.TOK_DOT_IDENT then
								goto .if_no_direct
							end
							t0 = mem64[stack + frame.p_pos]
							t0 += 2
							mem64[stack + frame.q_pos] = t0
							t1 = mem64[ctx + ext.EC_NTOKS]
							if t0 <s t1 then
								a0 = mem64[ctx + ext.EC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t1 = mem64[r0 + sapphire.TK_KIND]
								if t1 ~= sapphire.TOK_NEWLINE then
									if t1 ~= sapphire.TOK_EOF then
										goto .if_no_direct
									end
								end
							end
							t0 = mem64[stack + frame.q_pos]
							t1 = mem64[ctx + ext.EC_NTOKS]
							while t0 <s t1 do
								a0 = mem64[ctx + ext.EC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t1 = mem64[r0 + sapphire.TK_KIND]
								if t1 ~= sapphire.TOK_NEWLINE then
									break
								end
								t0 = mem64[stack + frame.q_pos]
								t0 += 1
								mem64[stack + frame.q_pos] = t0
								t1 = mem64[ctx + ext.EC_NTOKS]
							end
							t0 = mem64[stack + frame.q_pos]
							t1 = mem64[ctx + ext.EC_NTOKS]
							if t0 >=s t1 then
								goto .if_no_direct
							end
							a0 = mem64[ctx + ext.EC_TOKS]
							a1 = t0
							invoke lexer.tok_ptr
							t1 = mem64[r0 + sapphire.TK_KIND]
							if t1 ~= sapphire.TOK_IDENT then
								goto .if_no_direct
							end
							a0 = mem64[r0 + sapphire.TK_TEXT]
							addr.near @a1, ext.ext_kw_end
							invoke sys.streq
							if r0 == 0 then
								goto .if_no_direct
							end
							t0 = mem64[stack + frame.q_pos]
							t0 += 1
							mem64[stack + frame.after_end] = t0
							t1 = mem64[ctx + ext.EC_NTOKS]
							if t0 <s t1 then
								a0 = mem64[ctx + ext.EC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t1 = mem64[r0 + sapphire.TK_KIND]
								if t1 == sapphire.TOK_NEWLINE then
									t0 = mem64[stack + frame.after_end]
									t0 += 1
									mem64[stack + frame.after_end] = t0
								elseif t1 ~= sapphire.TOK_EOF then
									goto .if_no_direct
								end
							end
							t0 = mem64[stack + frame.p_pos]
							t0 += 1
							mem64[stack + frame.q_pos] = t0
							a0 = mem64[ctx + ext.EC_TOKS]
							a1 = mem64[ctx + ext.EC_NTOKS]
							addr_stack @a2, frame.q_pos
							a3 = mem64[ctx + ext.EC_FILE]
							invoke expr.parse
							if r0 == 0 then
								goto .if_no_direct
							end
							t0 = mem64[stack + frame.p_pos]
							t0 += 2
							t1 = mem64[stack + frame.q_pos]
							if t1 ~= t0 then
								goto .if_no_direct
							end
							t0:32 = mem32[r0 + sapphire.EX_KIND]
							if t0 ~= sapphire.EXPR_SYM then
								if t0 ~= sapphire.EXPR_LOCAL then
									goto .if_no_direct
								end
							end
							mem64[stack + frame.bkw] = r0
							a2 = r0
							a0 = ctx
							addr_stack @a1, frame.grd
							a3 = line
							invoke ext_emit.emit_true_branch
							a0 = ctx
							a1 = mem64[stack + frame.bkw]
							a2 = mem64[stack + frame.al_entry]
							invoke ext_alias.al_goto_label
							a0 = mem64[stack + frame.al_entry]
							mem64[ctx + ext.EC_AL_MASK] = a0
							t0 = mem64[ctx + ext.EC_POS_PTR]
							t1 = mem64[stack + frame.after_end]
							mem64[t0] = t1
							t0 = 0
							mem64[ctx + ext.EC_LAST_TERM] = t0
							goto .ret
						end
					end
				end
				.if_no_direct:
			end

			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			next_lbl = r0
			a0 = ctx
			addr_stack @a1, frame.grd
			a2 = next_lbl
			a3 = line
			invoke ext_emit.emit_false_branch
			t0 = 0
			mem64[ctx + ext.EC_LAST_TERM] = t0

			a0 = ctx
			invoke ext_helpers.push_scope
			a0 = ctx
			a1 = line
			invoke ext_emit.emit_fuzz_edge
			a0 = ctx
			a1 = ext.STOP_END | ext.STOP_ELSEIF | ext.STOP_ELSE
			invoke parse_block
			mem64[stack + frame.stop_r] = r0
			a0 = ctx
			invoke ext_helpers.pop_scope

			a0 = mem64[stack + frame.al_exit]
			a1 = mem64[ctx + ext.EC_AL_MASK]
			invoke ext_alias.al_join
			mem64[stack + frame.al_exit] = r0

			// Track must-written slots across live arms for enclosing loop frame
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a0 = mem64[ctx + ext.EC_AL_MASK]
				a0 &= 64
				if a0 == 0 then
					a1 = mem64[ctx + ext.EC_LOOP_LEN]
					if a1 >s 0 then
						a1 -= 1
						a1 <<= 7
						t0 = mem64[ctx + ext.EC_AL_LOOPS]
						t0 += a1
						a0 = mem64[t0 + ext.ALF_WRITTEN]
						t1 = mem64[stack + frame.al_wr_exit]
						t1 &= a0
						mem64[stack + frame.al_wr_exit] = t1
					end
				end
			end

			a0 = mem64[stack + frame.stop_r]
			if a0 == ext.STOP_END then
				a0 = ctx
				a1 = next_lbl
				a2 = line
				invoke ext_emit.place_priv
				if had_multi ~= 0 then
					a0 = ctx
					a1 = exit_lbl
					a2 = line
					invoke ext_emit.place_priv
				end
				// No `else` branch -> join fallthrough entry state & restore entry must-written
				a0 = mem64[stack + frame.al_exit]
				a1 = mem64[stack + frame.al_entry]
				invoke ext_alias.al_join
				mem64[ctx + ext.EC_AL_MASK] = r0
				a1 = mem64[ctx + ext.EC_AL_WNAME]
				if a1 ~= 0 then
					a1 = mem64[ctx + ext.EC_LOOP_LEN]
					if a1 >s 0 then
						a1 -= 1
						a1 <<= 7
						t0 = mem64[ctx + ext.EC_AL_LOOPS]
						t0 += a1
						a0 = mem64[stack + frame.al_wr_entry]
						mem64[t0 + ext.ALF_WRITTEN] = a0
					end
				end
			elseif a0 == ext.STOP_ELSEIF then
				had_multi = 1
				t0 = mem64[ctx + ext.EC_LAST_TERM]
				if t0 == 0 then
					a0 = ctx
					a1 = exit_lbl
					a2 = line
					invoke ext_emit.emit_jump_priv
				end
				a0 = ctx
				a1 = next_lbl
				a2 = line
				invoke ext_emit.place_priv
				goto .arm_guard
			elseif a0 == ext.STOP_ELSE then
				had_multi = 1
				t0 = mem64[ctx + ext.EC_LAST_TERM]
				if t0 == 0 then
					a0 = ctx
					a1 = exit_lbl
					a2 = line
					invoke ext_emit.emit_jump_priv
				end
				a0 = ctx
				a1 = next_lbl
				a2 = line
				invoke ext_emit.place_priv
				a0 = mem64[stack + frame.al_entry]
				mem64[ctx + ext.EC_AL_MASK] = a0
				a1 = mem64[ctx + ext.EC_AL_WNAME]
				if a1 ~= 0 then
					a1 = mem64[ctx + ext.EC_LOOP_LEN]
					if a1 >s 0 then
						a1 -= 1
						a1 <<= 7
						t0 = mem64[ctx + ext.EC_AL_LOOPS]
						t0 += a1
						a0 = mem64[stack + frame.al_wr_entry]
						mem64[t0 + ext.ALF_WRITTEN] = a0
					end
				end
				a0 = ctx
				invoke ext_helpers.push_scope
				a0 = ctx
				a1 = line
				invoke ext_emit.emit_fuzz_edge
				a0 = ctx
				a1 = ext.STOP_END
				invoke parse_block
				a0 = ctx
				invoke ext_helpers.pop_scope
				a1 = mem64[ctx + ext.EC_AL_WNAME]
				if a1 ~= 0 then
					a1 = mem64[ctx + ext.EC_LOOP_LEN]
					if a1 >s 0 then
						a1 -= 1
						a1 <<= 7
						t0 = mem64[ctx + ext.EC_AL_LOOPS]
						t0 += a1
						a0 = mem64[ctx + ext.EC_AL_MASK]
						a0 &= 64
						if a0 == 0 then
							a0 = mem64[t0 + ext.ALF_WRITTEN]
							t1 = mem64[stack + frame.al_wr_exit]
							t1 &= a0
							mem64[stack + frame.al_wr_exit] = t1
						end
						a0 = mem64[stack + frame.al_wr_exit]
						mem64[t0 + ext.ALF_WRITTEN] = a0
					end
				end
				a0 = mem64[stack + frame.al_exit]
				a1 = mem64[ctx + ext.EC_AL_MASK]
				invoke ext_alias.al_join
				mem64[ctx + ext.EC_AL_MASK] = r0
				a0 = ctx
				a1 = exit_lbl
				a2 = line
				invoke ext_emit.place_priv
			end
			.ret:
			t0 = 0
			mem64[ctx + ext.EC_LAST_TERM] = t0
		end
		ret
	end

// parse_while(a0=ctx, a1=line)
// while g do A end
// Under --opt max (portable blocks), rotates loop to `jmp .cond; .body: A; .cond: T(g, .body); .exit:`
// (0 code bloat, cuts dynamic branches per loop iteration from 2 -> 1).
parse_while:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, top_lbl @ abi.s2, exit_lbl @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(grd: ext.ExtGuard, al_entry: u64, al_back: u64, body_lbl: u64, do_rot: u64, grd_refs: u64, grd_first: u64), align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv

			a0 = mem64[ctx + ext.EC_AL_MASK]
			mem64[stack + frame.al_entry] = a0

			// Enable loop rotation under --opt max inside portable blocks (guard compact difftest stubs)
			a0 = 0
			a1 = mem64[ctx + ext.EC_PORTABLE]
			if a1 ~= 0 then
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				if a1 ~= 0 then
					a1 = mem64[state + sapphire.ST_OPT_LEVEL]
					if a1 >=u sapphire.OPT_LVL_MAX then
						a0 = sapphire.OPTSKIP_LOOP_ROT
						invoke core_opt.pass_enabled
						a0 := r0
					end
				end
			end
			mem64[stack + frame.do_rot] = a0

			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			top_lbl = r0
			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			exit_lbl = r0
			a0 = mem64[stack + frame.do_rot]
			if a0 ~= 0 then
				a0 = ctx
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.body_lbl] = r0
			end

			a0 = mem64[stack + frame.do_rot]
			if a0 == 0 then
				a0 = ctx
				a1 = top_lbl
				a2 = line
				invoke ext_emit.place_priv
			end

			a0 = ctx
			a1 = exit_lbl
			a2 = top_lbl
			invoke ext_helpers.push_loop
			a0 = ctx
			invoke ext_alias.al_loop_push

			t0 = 0
			mem64[ctx + ext.EC_ALIAS_REFS] = t0
			mem64[ctx + ext.EC_ALIAS_FIRST] = t0
			a0 = ctx
			addr_stack @a1, frame.grd
			addr.near @a2, ext.ext_kw_do
			a3 = line
			invoke ext_stmt.parse_guard
			if r0 == 0 then
				a0 = ctx
				invoke ext_helpers.pop_loop
				goto .ret
			end
			t0 = mem64[ctx + ext.EC_ALIAS_REFS]
			mem64[stack + frame.grd_refs] = t0
			t0 = mem64[ctx + ext.EC_ALIAS_FIRST]
			mem64[stack + frame.grd_first] = t0

			a0 = mem64[stack + frame.do_rot]
			if a0 ~= 0 then
				a0 = sapphire.OS_LOOP_ROT
				a1 = 1
				invoke core_opt.stats_add
				a0 = ctx
				a1 = top_lbl
				a2 = line
				invoke ext_emit.emit_jump_priv
				// Align rotated loop body to a 16B fetch window on x86-64 only (sits after unconditional jmp
				// so 0 NOPs execute in the loop body). On AArch64 (no DSB op-cache, 64B L1I lines),
				// per-while NOP padding bloats .text & shifts hot loops off 64B boundaries (#247).
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 ~= sapphire.ARCH_AARCH64 then
					a0 = sapphire.OPTSKIP_LOOP_ALIGN
					invoke core_opt.pass_enabled
					if r0 ~= 0 then
						a0 = sapphire.OS_LOOP_ALIGN
						a1 = 1
						invoke core_opt.stats_add
						invoke core.mark_org_blocked
						a0 = sapphire.STMT_ALIGN
						a1 = mem64[ctx + ext.EC_FILE]
						a2 = line
						a3 = mem64[ctx + ext.EC_MOD]
						a4 = mem64[ctx + ext.EC_SCOPE_PTR]
						a4 = mem64[a4]
						a5 = mem64[ctx + ext.EC_BITS]
						invoke core.add_stmt
						t0 = 16
						mem64[r0 + sapphire.SN_ARG1] = t0
						t0 = sapphire.ALIGN_FILL_NOP
						mem64[r0 + sapphire.SN_ARG2] = t0
					end
				end
				a0 = ctx
				a1 = mem64[stack + frame.body_lbl]
				a2 = line
				invoke ext_emit.place_priv
			else
				a0 = ctx
				addr_stack @a1, frame.grd
				a2 = exit_lbl
				a3 = line
				invoke ext_emit.emit_false_branch
			end

			a0 = ctx
			invoke ext_helpers.push_scope
			a0 = ctx
			a1 = line
			invoke ext_emit.emit_fuzz_edge
			a0 = ctx
			a1 = ext.STOP_END
			invoke parse_block
			a0 = ctx
			invoke ext_helpers.pop_scope

			a0 = mem64[ctx + ext.EC_AL_WNAME]
			if a0 ~= 0 then
				a2 = mem64[ctx + ext.EC_LOOP_LEN]
				a2 -= 1
				a2 <<= 7
				a3 = mem64[ctx + ext.EC_AL_LOOPS]
				a3 += a2
				a0 = mem64[ctx + ext.EC_AL_MASK]
				a1 = mem64[a3 + ext.ALF_CONT]
				invoke ext_alias.al_join
				mem64[stack + frame.al_back] = r0
				a1 = r0
				a0 = ctx
				invoke ext_alias.al_loop_check_back
				a2 = mem64[ctx + ext.EC_LOOP_LEN]
				a2 -= 1
				a2 <<= 7
				a3 = mem64[ctx + ext.EC_AL_LOOPS]
				a3 += a2
				a0 = mem64[stack + frame.al_back]
				a1 = mem64[a3 + ext.ALF_BRK]
				invoke ext_alias.al_join
				a1 = r0
				a0 = mem64[stack + frame.al_entry]
				invoke ext_alias.al_join
				mem64[ctx + ext.EC_AL_MASK] = r0
			end
			a0 = ctx
			invoke ext_helpers.pop_loop

			a0 = mem64[stack + frame.do_rot]
			if a0 ~= 0 then
				a0 = ctx
				a1 = top_lbl
				a2 = line
				invoke ext_emit.place_priv
				a0 = mem64[stack + frame.body_lbl]
				a1 = line
				a2 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_priv_sym
				a2 := r0
				t0 = mem64[stack + frame.grd_refs]
				mem64[ctx + ext.EC_ALIAS_REFS] = t0
				t0 = mem64[stack + frame.grd_first]
				mem64[ctx + ext.EC_ALIAS_FIRST] = t0
				a0 = ctx
				addr_stack @a1, frame.grd
				a3 = line
				invoke ext_emit.emit_true_branch
			else
				a0 = ctx
				a1 = top_lbl
				a2 = line
				invoke ext_emit.emit_jump_priv
			end
			a0 = ctx
			a1 = exit_lbl
			a2 = line
			invoke ext_emit.place_priv
			.ret:
		end
		ret
	end

// parse_repeat(a0=ctx, a1=line)
// repeat A until g
// Body aliases remain visible through `until g`!
// `continue` targets a private test label immediately before `until g`!
parse_repeat:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, line @ abi.s1, top_lbl @ abi.s2, test_lbl @ abi.s3, exit_lbl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(grd: ext.ExtGuard, stop_r: u64, stop_ln: u64, pre_cnt: u64, post_cnt: u64, idx: u64), align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			top_lbl = r0
			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			test_lbl = r0
			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			exit_lbl = r0

			a0 = ctx
			a1 = top_lbl
			a2 = line
			invoke ext_emit.place_priv

			a0 = ctx
			a1 = exit_lbl
			a2 = test_lbl
			invoke ext_helpers.push_loop
			a0 = ctx
			invoke ext_alias.al_loop_push
			a0 = ctx
			invoke ext_helpers.push_scope
			a0 = ctx
			a1 = line
			invoke ext_emit.emit_fuzz_edge
			a0 = ctx
			a1 = ext.STOP_UNTIL
			invoke parse_block
			mem64[stack + frame.stop_r] = r0
			mem64[stack + frame.stop_ln] = r1

			t0 = mem64[stack + frame.stop_r]
			if t0 ~= ext.STOP_UNTIL then
				a0 = ctx
				invoke ext_helpers.pop_loop
				goto .pop_and_ret
			end
			line = mem64[stack + frame.stop_ln]

			// Join body exit with `continue` paths before testing `until g` and checking loop backedge
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 ~= 0 then
				t0 = mem64[ctx + ext.EC_LOOP_LEN]
				t0 -= 1
				t0 <<= 7
				a2 = mem64[ctx + ext.EC_AL_LOOPS]
				a2 += t0
				a0 = mem64[ctx + ext.EC_AL_MASK]
				a1 = mem64[a2 + ext.ALF_CONT]
				invoke ext_alias.al_join
				mem64[ctx + ext.EC_AL_MASK] = r0
			end

			a0 = ctx
			a1 = test_lbl
			a2 = line
			invoke ext_emit.place_priv

			t0 = 0
			mem64[ctx + ext.EC_ALIAS_REFS] = t0
			mem64[ctx + ext.EC_ALIAS_FIRST] = t0
			a0 = ctx
			addr_stack @a1, frame.grd
			a2 = 0
			a3 = line
			invoke ext_stmt.parse_guard
			if r0 == 0 then
				a0 = ctx
				invoke ext_helpers.pop_loop
				goto .pop_and_ret
			end

			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 ~= 0 then
				a0 = ctx
				a1 = mem64[ctx + ext.EC_AL_MASK]
				invoke ext_alias.al_loop_check_back
				t0 = mem64[ctx + ext.EC_LOOP_LEN]
				t0 -= 1
				t0 <<= 7
				a2 = mem64[ctx + ext.EC_AL_LOOPS]
				a2 += t0
				a0 = mem64[ctx + ext.EC_AL_MASK]
				a1 = mem64[a2 + ext.ALF_BRK]
				invoke ext_alias.al_join
				mem64[ctx + ext.EC_AL_MASK] = r0
				// If `repeat` had no `break` (ALF_BRK == 64), its body executed >= 1 time on
				// every path to normal exit, so its must-written slots shield an enclosing loop.
				t0 = mem64[ctx + ext.EC_LOOP_LEN]
				if t0 >=s 2 then
					t1 = mem64[a2 + ext.ALF_BRK]
					if t1 == 64 then
						t1 = mem64[a2 + ext.ALF_WRITTEN]
						t0 = a2
						t0 -= 128
						a0 = mem64[t0 + ext.ALF_WRITTEN]
						a0 |= t1
						mem64[t0 + ext.ALF_WRITTEN] = a0
					end
				end
			end
			a0 = ctx
			invoke ext_helpers.pop_loop

			// Save pre-guard stmt count, emit F(g, top_lbl), and tag emitted `until` insns SN_SUGAR = 2
			invoke core.cur_stmt_count
			mem64[stack + frame.pre_cnt] = r0
			a0 = ctx
			addr_stack @a1, frame.grd
			a2 = top_lbl
			a3 = line
			invoke ext_emit.emit_false_branch
			// Tag `until` insns SN_SUGAR = 2 ONLY in `do native` blocks (in portable `do ... end`,
			// `flags.*` guards are illegal, so [repeat-zero-test] must not suggest `until flags.z`!).
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 == 0 then
				invoke core.cur_stmt_count
				mem64[stack + frame.post_cnt] = r0
				t0 = mem64[stack + frame.pre_cnt]
				mem64[stack + frame.idx] = t0
				while t0 <s r0 do
					a0 = t0
					invoke core.cur_stmt_ptr
					a1 = 2
					mem16[r0 + sapphire.SN_SUGAR] = a1:32
					t0 = mem64[stack + frame.idx]
					t0 += 1
					mem64[stack + frame.idx] = t0
					r0 = mem64[stack + frame.post_cnt]
				end
			end

			// If collecting advise metadata, snapshot active register aliases onto the branch stmt's SN_ARG3
			t0 = mem64[state + sapphire.ST_COLLECT_ADV]
			if t0 ~= 0 then
				invoke core.cur_stmt_count
				t0 = mem64[stack + frame.pre_cnt]
				if r0 >s t0 then
					mem64[stack + frame.post_cnt] = r0
					a0 = ctx
					invoke snapshot_aliases
					mem64[stack + frame.idx] = r0
					a0 = mem64[stack + frame.post_cnt]
					a0 -= 1
					invoke core.cur_stmt_ptr
					t0 = mem64[stack + frame.idx]
					mem64[r0 + sapphire.SN_ARG3] = t0
				end
			end

			a0 = ctx
			a1 = exit_lbl
			a2 = line
			invoke ext_emit.place_priv

			.pop_and_ret:
			a0 = ctx
			invoke ext_helpers.pop_scope
		end
		ret
	end

// snapshot_aliases(a0=ExtCtx*) -> r0=char*[32] allocated in arena (reg_num -> alias cstr)
snapshot_aliases:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0
		frame save abi.lr, abi.s0, align 16
			ctx = a0
			a0 = 32 * 8
			invoke sys.alloc
			a1 = mem64[ctx + ext.EC_ALIASES]
			a2 = mem64[ctx + ext.EC_ALIAS_LEN]
			a3 = 0
			while a3 <s a2 do
				t0 = a3
				t0 <<= 5
				a4 = a1
				a4 += t0
				a5 = mem64[a4]
				t0 = mem64[a4 + 8]
				if t0 <u 32 then
					mem64[r0 + t0 * 8] = a5
				end
				a3 += 1
			end
		end
		ret
	end

// record_match_arm(a0=RecordMatchArmArgs*)
// Records into active region's RG_MARMS when ST_ACT_REG >= 0, else top-level ST_MARMS.
record_match_arm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let args @ abi.s0, reg_p @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			t0 = mem64[state + sapphire.ST_COLLECT_ADV]
			if t0 == 0 then
				goto .erma_ret
			end
			args = a0
			a0 = mem64[state + sapphire.ST_ACT_REG]
			if a0 >=s 0 then
				invoke core.reg_ptr
				reg_p = r0
				a1 = mem64[reg_p + sapphire.RG_MARMS]
				if a1 == 0 then
					movi @a0, 1024 * sapphire.MAM_SIZE
					invoke sys.alloc
					mem64[reg_p + sapphire.RG_MARMS] = r0
					a1 = r0
				end
				t0 = mem64[reg_p + sapphire.RG_MARM_LEN]
				if t0 >=s 1024 then
					goto .erma_ret
				end
				t1 = t0
				t1 += 1
				mem64[reg_p + sapphire.RG_MARM_LEN] = t1
			else
				a1 = mem64[state + sapphire.ST_MARMS]
				if a1 == 0 then
					movi @a0, 1024 * sapphire.MAM_SIZE
					invoke sys.alloc
					mem64[state + sapphire.ST_MARMS] = r0
					a1 = r0
				end
				t0 = mem64[state + sapphire.ST_MARM_LEN]
				if t0 >=s 1024 then
					goto .erma_ret
				end
				t1 = t0
				t1 += 1
				mem64[state + sapphire.ST_MARM_LEN] = t1
			end
			t0 <<= 6
			a1 += t0
			a2 = mem64[args + ext.RMAA_CTX]
			t0 = mem64[a2 + ext.EC_FILE]
			mem64[a1 + sapphire.MAM_FILE] = t0
			t0 = mem64[a2 + ext.EC_MOD]
			mem64[a1 + sapphire.MAM_MOD] = t0
			t0 = mem64[args + ext.RMAA_LINE]
			mem64[a1 + sapphire.MAM_LINE] = t0
			t0 = mem64[args + ext.RMAA_CMP_START]
			mem64[a1 + sapphire.MAM_CMP_START] = t0
			t0 = mem64[args + ext.RMAA_BODY_START]
			mem64[a1 + sapphire.MAM_BODY_START] = t0
			t0 = mem64[args + ext.RMAA_BODY_END]
			mem64[a1 + sapphire.MAM_BODY_END] = t0
			t0 = mem64[args + ext.RMAA_HAS_EXIT]
			mem64[a1 + sapphire.MAM_HAS_EXIT] = t0
			t0 = mem64[args + ext.RMAA_EXIT_IDX]
			mem64[a1 + sapphire.MAM_EXIT_IDX] = t0
			.erma_ret:
		end
		ret
	end

// parse_match(a0=ctx, a1=line)
// match <reg>
//   when <k1> (, <k2>)* goto <label>
//   when <k1> (, <k2>)* then <body_1>
//   ...
//   [else goto <label> | else <default_body>]
// end
parse_match:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, line @ abi.s1, mreg @ abi.s2, exit_lbl @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nvals: u64, vi: u64, had_multi: u64, body_lbl: u64, next_lbl: u64, match_id: u64, cmp_start: u64, body_start: u64, body_end: u64, when_line: u64, next_wline: u64, al_entry: u64, al_exit: u64, al_wr_entry: u64, al_wr_exit: u64, grd: ext.ExtGuard, rmc: u64[7], rmaa: ext.RecordMatchArmArgs, pca: ext.PortCheckArgs, vals_buf: u8[1024]), align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_match
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_match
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
				if r0 == 0 then
					goto .err_alias
				end
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .ret
			end
			mreg = r0
			a0 = ctx
			a1 = cur
			a2 = line
			invoke ext_alias.al_read
			t0 = mem64[ctx + ext.EC_AL_MASK]
			mem64[stack + frame.al_entry] = t0
			t0 = 64
			mem64[stack + frame.al_exit] = t0
			a0 = 0
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a1 = mem64[ctx + ext.EC_LOOP_LEN]
				if a1 >s 0 then
					a1 -= 1
					a1 <<= 7
					t0 = mem64[ctx + ext.EC_AL_LOOPS]
					t0 += a1
					a0 = mem64[t0 + ext.ALF_WRITTEN]
				end
			end
			mem64[stack + frame.al_wr_entry] = a0
			a0 = 63
			mem64[stack + frame.al_wr_exit] = a0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			exit_lbl = r0
			invoke core_emit.next_match_id
			mem64[stack + frame.match_id] = r0
			t0 = 0
			mem64[stack + frame.had_multi] = t0

			// Skip blank lines and require first 'when'
			.skip_nl:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_no_when
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .skip_nl
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_no_when
			end
			line = mem64[r0 + sapphire.TK_LINE]
			a0 = mem64[r0 + sapphire.TK_TEXT]
			addr.near @a1, ext.ext_kw_when
			invoke sys.streq
			if r0 == 0 then
				goto .err_no_when
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			.when_arm:
			t0 = 0
			mem64[stack + frame.nvals] = t0
			.val_loop:
			t0 = mem64[stack + frame.nvals]
			if t0 >=s 64 then
				goto .err_when
			end
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_when
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				goto .err_when
			end
			if t0 == sapphire.TOK_EOF then
				goto .err_when
			end

			// Check literal 0 fast-path if followed by ',', 'then', or 'goto'
			if t0 == sapphire.TOK_INT then
				t0 = mem64[r0 + sapphire.TK_LO]
				t1 = mem64[r0 + sapphire.TK_HI]
				t0 |= t1
				if t0 == 0 then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.peek_tok
					if r0 ~= 0 then
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_COMMA then
							goto .val_is_zero
						end
						if t0 == sapphire.TOK_IDENT then
							cur = mem64[r0 + sapphire.TK_TEXT]
							a0 = cur
							addr.near @a1, ext.ext_kw_then
							invoke sys.streq
							if r0 ~= 0 then
								goto .val_is_zero
							end
							a0 = cur
							addr.near @a1, ext.ext_kw_goto
							invoke sys.streq
							if r0 ~= 0 then
								goto .val_is_zero
							end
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
			t0 = mem64[stack + frame.nvals]
			t0 <<= 4
			addr_stack @t1, frame.vals_buf
			t1 += t0
			t0 = 0
			mem64[t1] = t0
			mem64[t1 + 8] = r0
			goto .val_next

			.val_is_zero:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			t0 = mem64[stack + frame.nvals]
			t0 <<= 4
			addr_stack @t1, frame.vals_buf
			t1 += t0
			t0 = 1
			mem64[t1] = t0
			t0 = 0
			mem64[t1 + 8] = t0

			.val_next:
			t0 = mem64[stack + frame.nvals]
			t0 += 1
			mem64[stack + frame.nvals] = t0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_when
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_COMMA then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .val_loop
			end

			if t0 ~= sapphire.TOK_IDENT then
				goto .err_when
			end
			cur = mem64[r0 + sapphire.TK_TEXT]
			a0 = cur
			addr.near @a1, ext.ext_kw_goto
			invoke sys.streq
			if r0 ~= 0 then
				goto .when_is_goto
			end
			a0 = cur
			addr.near @a1, ext.ext_kw_then
			invoke sys.streq
			if r0 == 0 then
				goto .err_when
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol
			goto .emit_then_arm

			.when_is_goto:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke ext_stmt.parse_label_target
			if r0 == 0 then
				goto .skip_ret
			end
			cur = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = cur
			a2 = mem64[stack + frame.al_entry]
			invoke ext_alias.al_goto_label

			t0 = 0
			mem64[stack + frame.vi] = t0
			.em_gloop:
			t0 = mem64[stack + frame.vi]
			t1 = mem64[stack + frame.nvals]
			if t0 >=s t1 then
				goto .after_goto_arm
			end
			t0 <<= 4
			addr_stack @a1, frame.vals_buf
			a1 += t0
			addr_stack @a0, frame.rmc
			t0 = mem64[stack + frame.match_id]
			mem64[a0 + core_emit.RMC_MID] = t0
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + core_emit.RMC_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[a0 + core_emit.RMC_SCOPE] = t0
			t0 = mem64[a1]
			mem64[a0 + core_emit.RMC_IS_ZERO] = t0
			t0 = mem64[a1 + 8]
			mem64[a0 + core_emit.RMC_EXPR] = t0
			mem64[a0 + core_emit.RMC_LINE] = line
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + core_emit.RMC_FILE] = t0
			invoke core_emit.record_match_case

			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.vi]
				t0 <<= 4
				addr_stack @t1, frame.vals_buf
				t1 += t0
				t0 = mem64[t1]
				if t0 == 0 then
					t1 = mem64[t1 + 8]
					if t1 ~= 0 then
						addr_stack @a0, frame.pca
						mem64[a0 + ext.PCA_CTX] = ctx
						a1 = ext.PCHK_K_ALU
						mem64[a0 + ext.PCA_KIND] = a1
						mem64[a0 + ext.PCA_EXPR] = t1
						a1 = 0
						mem64[a0 + ext.PCA_SLOT] = a1
						mem64[a0 + ext.PCA_AUX1] = a1
						mem64[a0 + ext.PCA_AUX2] = a1
						mem64[a0 + ext.PCA_LINE] = line
						invoke ext_native.record_port_check
					end
				end
			end

			t0 = mem64[stack + frame.vi]
			t0 <<= 4
			addr_stack @t1, frame.vals_buf
			t1 += t0
			a0 = ctx
			a1 = mreg
			a2 = mem64[t1]
			a3 = mem64[t1 + 8]
			a4 = cur
			a5 = line
			invoke ext_emit.emit_direct_match_br
			t0 = mem64[stack + frame.vi]
			t0 += 1
			mem64[stack + frame.vi] = t0
			goto .em_gloop

			.after_goto_arm:
			.ag_nl:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_after_goto
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .ag_nl
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_after_goto
			end
			cur = mem64[r0 + sapphire.TK_TEXT]
			a0 = cur
			addr.near @a1, ext.ext_kw_when
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				invoke ext_helpers.cur_tok
				line = mem64[r0 + sapphire.TK_LINE]
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .when_arm
			end
			a0 = cur
			addr.near @a1, ext.ext_kw_else
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .m_else_body
			end
			a0 = cur
			addr.near @a1, ext.ext_kw_end
			invoke sys.streq
			if r0 == 0 then
				goto .err_after_goto
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = mem64[stack + frame.al_exit]
			a1 = mem64[stack + frame.al_entry]
			invoke ext_alias.al_join
			mem64[ctx + ext.EC_AL_MASK] = r0
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a1 = mem64[ctx + ext.EC_LOOP_LEN]
				if a1 >s 0 then
					a1 -= 1
					a1 <<= 7
					t0 = mem64[ctx + ext.EC_AL_LOOPS]
					t0 += a1
					a0 = mem64[stack + frame.al_wr_entry]
					mem64[t0 + ext.ALF_WRITTEN] = a0
				end
			end
			t0 = mem64[stack + frame.had_multi]
			if t0 ~= 0 then
				a0 = ctx
				a1 = exit_lbl
				a2 = line
				invoke ext_emit.place_priv
			end
			goto .ret

			.emit_then_arm:
			invoke core.cur_stmt_count
			mem64[stack + frame.cmp_start] = r0
			mem64[stack + frame.when_line] = line
			a0 = ctx
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.next_lbl] = r0
			t0 = -1
			mem64[stack + frame.body_lbl] = t0
			t0 = mem64[stack + frame.nvals]
			if t0 >s 1 then
				a0 = ctx
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.body_lbl] = r0
			end

			t0 = 0
			mem64[stack + frame.vi] = t0
			.em_vloop:
			t0 = mem64[stack + frame.vi]
			t1 = mem64[stack + frame.nvals]
			if t0 >=s t1 then
				goto .after_vals
			end
			t0 <<= 4
			addr_stack @a1, frame.vals_buf
			a1 += t0
			addr_stack @a0, frame.rmc
			t0 = mem64[stack + frame.match_id]
			mem64[a0 + core_emit.RMC_MID] = t0
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + core_emit.RMC_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[a0 + core_emit.RMC_SCOPE] = t0
			t0 = mem64[a1]
			mem64[a0 + core_emit.RMC_IS_ZERO] = t0
			t0 = mem64[a1 + 8]
			mem64[a0 + core_emit.RMC_EXPR] = t0
			mem64[a0 + core_emit.RMC_LINE] = line
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + core_emit.RMC_FILE] = t0
			invoke core_emit.record_match_case

			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.vi]
				t0 <<= 4
				addr_stack @t1, frame.vals_buf
				t1 += t0
				t0 = mem64[t1]
				if t0 == 0 then
					t1 = mem64[t1 + 8]
					if t1 ~= 0 then
						addr_stack @a0, frame.pca
						mem64[a0 + ext.PCA_CTX] = ctx
						a1 = ext.PCHK_K_ALU
						mem64[a0 + ext.PCA_KIND] = a1
						mem64[a0 + ext.PCA_EXPR] = t1
						a1 = 0
						mem64[a0 + ext.PCA_SLOT] = a1
						mem64[a0 + ext.PCA_AUX1] = a1
						mem64[a0 + ext.PCA_AUX2] = a1
						mem64[a0 + ext.PCA_LINE] = line
						invoke ext_native.record_port_check
					end
				end
			end

			t0 = mem64[stack + frame.vi]
			a2 = t0
			a2 += 1
			a3 = mem64[stack + frame.nvals]
			t0 <<= 4
			addr_stack @t1, frame.vals_buf
			t1 += t0
			a4 = mem64[t1]
			a5 = mem64[t1 + 8]

			addr_stack @a1, frame.grd
			mem64[a1 + ext.EG_REG] = mreg
			t0 = 0
			mem64[a1 + ext.EG_RHS_REG] = t0
			mem64[a1 + ext.EG_RHS_VAL] = a5
			if a4 ~= 0 then
				if a2 == a3 then
					t0 = ext.GK_Z
				else
					t0 = ext.GK_NZ
				end
			else
				if a2 == a3 then
					t0 = ext.GK_CMP_EQ
				else
					t0 = ext.GK_CMP_NE
				end
			end
			mem64[a1 + ext.EG_KIND] = t0
			if a2 == a3 then
				a2 = mem64[stack + frame.next_lbl]
			else
				a2 = mem64[stack + frame.body_lbl]
			end
			a0 = ctx
			a3 = line
			invoke ext_emit.emit_false_branch
			t0 = mem64[stack + frame.vi]
			t0 += 1
			mem64[stack + frame.vi] = t0
			goto .em_vloop

			.after_vals:
			a1 = mem64[stack + frame.body_lbl]
			if a1 >=s 0 then
				a0 = ctx
				a2 = line
				invoke ext_emit.place_priv
			end

			invoke core.cur_stmt_count
			mem64[stack + frame.body_start] = r0
			t0 = mem64[stack + frame.al_entry]
			mem64[ctx + ext.EC_AL_MASK] = t0
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a1 = mem64[ctx + ext.EC_LOOP_LEN]
				if a1 >s 0 then
					a1 -= 1
					a1 <<= 7
					t0 = mem64[ctx + ext.EC_AL_LOOPS]
					t0 += a1
					a0 = mem64[stack + frame.al_wr_entry]
					mem64[t0 + ext.ALF_WRITTEN] = a0
				end
			end
			a0 = ctx
			invoke ext_helpers.push_scope
			a0 = ctx
			a1 = line
			invoke ext_emit.emit_fuzz_edge
			t0 = 0
			mem64[ctx + ext.EC_LAST_TERM] = t0
			a0 = ctx
			a1 = ext.STOP_END | ext.STOP_WHEN | ext.STOP_ELSE
			invoke parse_block
			cur = r0
			mem64[stack + frame.next_wline] = r1
			a0 = ctx
			invoke ext_helpers.pop_scope
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a0 = mem64[ctx + ext.EC_AL_MASK]
				a0 &= 64
				if a0 == 0 then
					a1 = mem64[ctx + ext.EC_LOOP_LEN]
					if a1 >s 0 then
						a1 -= 1
						a1 <<= 7
						t0 = mem64[ctx + ext.EC_AL_LOOPS]
						t0 += a1
						a0 = mem64[t0 + ext.ALF_WRITTEN]
						t1 = mem64[stack + frame.al_wr_exit]
						t1 &= a0
						mem64[stack + frame.al_wr_exit] = t1
					end
				end
			end
			a0 = mem64[stack + frame.al_exit]
			a1 = mem64[ctx + ext.EC_AL_MASK]
			invoke ext_alias.al_join
			mem64[stack + frame.al_exit] = r0
			invoke core.cur_stmt_count
			mem64[stack + frame.body_end] = r0

			if cur == ext.STOP_END then
				a0 = mem64[stack + frame.al_exit]
				a1 = mem64[stack + frame.al_entry]
				invoke ext_alias.al_join
				mem64[ctx + ext.EC_AL_MASK] = r0
				a1 = mem64[ctx + ext.EC_AL_WNAME]
				if a1 ~= 0 then
					a1 = mem64[ctx + ext.EC_LOOP_LEN]
					if a1 >s 0 then
						a1 -= 1
						a1 <<= 7
						t0 = mem64[ctx + ext.EC_AL_LOOPS]
						t0 += a1
						a0 = mem64[stack + frame.al_wr_entry]
						mem64[t0 + ext.ALF_WRITTEN] = a0
					end
				end
				addr_stack @a0, frame.rmaa
				mem64[a0 + ext.RMAA_CTX] = ctx
				t0 = mem64[stack + frame.when_line]
				mem64[a0 + ext.RMAA_LINE] = t0
				t0 = mem64[stack + frame.cmp_start]
				mem64[a0 + ext.RMAA_CMP_START] = t0
				t0 = mem64[stack + frame.body_start]
				mem64[a0 + ext.RMAA_BODY_START] = t0
				t0 = mem64[stack + frame.body_end]
				mem64[a0 + ext.RMAA_BODY_END] = t0
				t0 = 0
				mem64[a0 + ext.RMAA_HAS_EXIT] = t0
				mem64[a0 + ext.RMAA_EXIT_IDX] = t0
				invoke record_match_arm
				a0 = ctx
				a1 = mem64[stack + frame.next_lbl]
				a2 = line
				invoke ext_emit.place_priv
				t0 = mem64[stack + frame.had_multi]
				if t0 ~= 0 then
					a0 = ctx
					a1 = exit_lbl
					a2 = line
					invoke ext_emit.place_priv
				end
				goto .ret
			elseif cur == ext.STOP_WHEN then
				t0 = 1
				mem64[stack + frame.had_multi] = t0
				t1 = mem64[ctx + ext.EC_LAST_TERM]
				if t1 == 0 then
					invoke core.cur_stmt_count
					a1 = r0
					a2 = 1
				else
					a1 = 0
					a2 = 0
				end
				addr_stack @a0, frame.rmaa
				mem64[a0 + ext.RMAA_CTX] = ctx
				t0 = mem64[stack + frame.when_line]
				mem64[a0 + ext.RMAA_LINE] = t0
				t0 = mem64[stack + frame.cmp_start]
				mem64[a0 + ext.RMAA_CMP_START] = t0
				t0 = mem64[stack + frame.body_start]
				mem64[a0 + ext.RMAA_BODY_START] = t0
				t0 = mem64[stack + frame.body_end]
				mem64[a0 + ext.RMAA_BODY_END] = t0
				mem64[a0 + ext.RMAA_HAS_EXIT] = a2
				mem64[a0 + ext.RMAA_EXIT_IDX] = a1
				invoke record_match_arm
				t0 = mem64[ctx + ext.EC_LAST_TERM]
				if t0 == 0 then
					a0 = ctx
					a1 = exit_lbl
					a2 = line
					invoke ext_emit.emit_jump_priv
				end
				a0 = ctx
				a1 = mem64[stack + frame.next_lbl]
				a2 = line
				invoke ext_emit.place_priv
				line = mem64[stack + frame.next_wline]
				goto .when_arm
			elseif cur ~= ext.STOP_ELSE then
				goto .ret
			end

			t0 = 1
			mem64[stack + frame.had_multi] = t0
			t1 = mem64[ctx + ext.EC_LAST_TERM]
			if t1 == 0 then
				invoke core.cur_stmt_count
				a1 = r0
				a2 = 1
			else
				a1 = 0
				a2 = 0
			end
			addr_stack @a0, frame.rmaa
			mem64[a0 + ext.RMAA_CTX] = ctx
			t0 = mem64[stack + frame.when_line]
			mem64[a0 + ext.RMAA_LINE] = t0
			t0 = mem64[stack + frame.cmp_start]
			mem64[a0 + ext.RMAA_CMP_START] = t0
			t0 = mem64[stack + frame.body_start]
			mem64[a0 + ext.RMAA_BODY_START] = t0
			t0 = mem64[stack + frame.body_end]
			mem64[a0 + ext.RMAA_BODY_END] = t0
			mem64[a0 + ext.RMAA_HAS_EXIT] = a2
			mem64[a0 + ext.RMAA_EXIT_IDX] = a1
			invoke record_match_arm
			t0 = mem64[ctx + ext.EC_LAST_TERM]
			if t0 == 0 then
				a0 = ctx
				a1 = exit_lbl
				a2 = line
				invoke ext_emit.emit_jump_priv
			end
			a0 = ctx
			a1 = mem64[stack + frame.next_lbl]
			a2 = line
			invoke ext_emit.place_priv

			.m_else_body:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, ext.ext_kw_goto
					invoke sys.streq
					if r0 ~= 0 then
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						a0 = ctx
						a1 = line
						invoke ext_stmt.parse_label_target
						if r0 == 0 then
							goto .skip_ret
						end
						cur = r0
						a0 = ctx
						invoke ext_helpers.expect_eol
						a0 = ctx
						a1 = cur
						a2 = line
						invoke ext_emit.emit_jump_expr
						a0 = ctx
						a1 = cur
						a2 = mem64[stack + frame.al_entry]
						invoke ext_alias.al_goto_label
						.eg_nl:
						a0 = ctx
						invoke ext_helpers.cur_tok
						if r0 == 0 then
							goto .err_else_end
						end
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_NEWLINE then
							a0 = ctx
							a1 = 1
							invoke ext_helpers.adv
							goto .eg_nl
						end
						if t0 ~= sapphire.TOK_IDENT then
							goto .err_else_end
						end
						a0 = mem64[r0 + sapphire.TK_TEXT]
						addr.near @a1, ext.ext_kw_end
						invoke sys.streq
						if r0 == 0 then
							goto .err_else_end
						end
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						a0 = ctx
						invoke ext_helpers.expect_eol
						t0 = mem64[stack + frame.al_exit]
						mem64[ctx + ext.EC_AL_MASK] = t0
						a1 = mem64[ctx + ext.EC_AL_WNAME]
						if a1 ~= 0 then
							a1 = mem64[ctx + ext.EC_LOOP_LEN]
							if a1 >s 0 then
								a1 -= 1
								a1 <<= 7
								t0 = mem64[ctx + ext.EC_AL_LOOPS]
								t0 += a1
								a0 = mem64[stack + frame.al_wr_exit]
								mem64[t0 + ext.ALF_WRITTEN] = a0
							end
						end
						a0 = ctx
						a1 = exit_lbl
						a2 = line
						invoke ext_emit.place_priv
						goto .ret
					end
				end
			end

			a0 = ctx
			invoke ext_helpers.expect_eol
			t0 = mem64[stack + frame.al_entry]
			mem64[ctx + ext.EC_AL_MASK] = t0
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a1 = mem64[ctx + ext.EC_LOOP_LEN]
				if a1 >s 0 then
					a1 -= 1
					a1 <<= 7
					t0 = mem64[ctx + ext.EC_AL_LOOPS]
					t0 += a1
					a0 = mem64[stack + frame.al_wr_entry]
					mem64[t0 + ext.ALF_WRITTEN] = a0
				end
			end
			a0 = ctx
			invoke ext_helpers.push_scope
			a0 = ctx
			a1 = line
			invoke ext_emit.emit_fuzz_edge
			t0 = 0
			mem64[ctx + ext.EC_LAST_TERM] = t0
			a0 = ctx
			a1 = ext.STOP_END
			invoke parse_block
			a0 = ctx
			invoke ext_helpers.pop_scope
			a1 = mem64[ctx + ext.EC_AL_WNAME]
			if a1 ~= 0 then
				a1 = mem64[ctx + ext.EC_LOOP_LEN]
				if a1 >s 0 then
					a1 -= 1
					a1 <<= 7
					t0 = mem64[ctx + ext.EC_AL_LOOPS]
					t0 += a1
					a0 = mem64[ctx + ext.EC_AL_MASK]
					a0 &= 64
					if a0 == 0 then
						a0 = mem64[t0 + ext.ALF_WRITTEN]
						t1 = mem64[stack + frame.al_wr_exit]
						t1 &= a0
						mem64[stack + frame.al_wr_exit] = t1
					end
					a0 = mem64[stack + frame.al_wr_exit]
					mem64[t0 + ext.ALF_WRITTEN] = a0
				end
			end
			a0 = mem64[stack + frame.al_exit]
			a1 = mem64[ctx + ext.EC_AL_MASK]
			invoke ext_alias.al_join
			mem64[ctx + ext.EC_AL_MASK] = r0
			a0 = ctx
			a1 = exit_lbl
			a2 = line
			invoke ext_emit.place_priv
			goto .ret

			.err_alias:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_unk_alias
			invoke ext_helpers.err
			goto .skip_ret
			.err_match:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_match
			invoke ext_helpers.err
			goto .skip_ret
			.err_no_when:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_no_when
			invoke ext_helpers.err
			goto .skip_ret
			.err_when:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_when
			invoke ext_helpers.err
			goto .skip_ret
			.err_after_goto:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_after_goto
			invoke ext_helpers.err
			goto .skip_ret
			.err_else_end:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_else_end
			invoke ext_helpers.err
			.skip_ret:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
			t0 = 0
			mem64[ctx + ext.EC_LAST_TERM] = t0
		end
		ret
	end

// ---- assert_distinct Statement ----

// buf_app(a0=cur, a1=end, a2=cstr) -> r0=new_cur (writes NUL at new_cur)
buf_app:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		while a0 <u a1 do
			a3 = mem8[a2]
			if a3 == 0 then
				goto .done
			end
			mem8[a0] = a3
			a0 += 1
			a2 += 1
		end
		.done:
		a3 = 0
		mem8[a0] = a3
		r0 := a0
		ret
	end

// parse_any_gp_reg(a0=name) -> r0=reg_num (0..15 / 0..30) or -1
// Accepts 64-bit and narrower views (w0..w30; eax..r15d, ax..r15w, al..r15b, ah..bh).
parse_any_gp_reg:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, align 16
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				invoke x86_enc.parse_reg
				if r0 == x86_enc.XR_GP64 then
					r0 = r1
					goto .ret
				end
				if r0 == x86_enc.XR_GP32 then
					r0 = r1
					goto .ret
				end
				if r0 == x86_enc.XR_GP16 then
					r0 = r1
					goto .ret
				end
				if r0 == x86_enc.XR_GP8 then
					r0 = r1
					goto .ret
				end
				if r0 == x86_enc.XR_GP8H then
					r1 -= 4
					r0 = r1
					goto .ret
				end
			else
				invoke a64_enc.parse_reg
				if r0 == a64_enc.RCLS_X then
					if r1 <s 31 then
						r0 = r1
						goto .ret
					end
				elseif r0 == a64_enc.RCLS_W then
					if r1 <s 31 then
						r0 = r1
						goto .ret
					end
				end
			end
			r0 = -1
			.ret:
		end
		ret
	end

// fmt_phys_reg(a0=reg_num, a1=buf8) -> r0=cstr
fmt_phys_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		a2 = mem64[state + sapphire.ST_ARCH]
		if a2 ~= sapphire.ARCH_AARCH64 then
			addr.near @a2, ext.ext_x64_reg_tbl
			a0 <<= 2
			a2 += a0
			r0 = a2
			ret
		end
		a2 = 'x'
		mem8[a1] = a2
		if a0 <s 10 then
			a0 += '0'
			mem8[a1 + 1] = a0
			a2 = 0
			mem8[a1 + 2] = a2
			r0 = a1
			ret
		end
		a3 = '0'
		while a0 >=s 10 do
			a3 += 1
			a0 -= 10
		end
		a0 += '0'
		mem8[a1 + 1] = a3
		mem8[a1 + 2] = a0
		a2 = 0
		mem8[a1 + 3] = a2
		r0 = a1
		ret
	end

// parse_assert_distinct(a0=ctx, a1=line)   // assert_distinct a, b[, c ...] (0 bytes)
AD_ENTRY_SIZE = 8 * (1 + sapphire.ABI_COUNT)
parse_assert_distinct:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, line @ abi.s1, entries @ abi.s2, cnt @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(disp: u64, rnum: u64, col_abi: u64, msg_s: u64, msg_e: u64, fmt_buf: u64, idx_i: u64, idx_j: u64, msg_p: u64, pi: u64, profs: u64[sapphire.ABI_COUNT], live: u64, cur_regs: u64[sapphire.ABI_COUNT]), align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv

			movi @a0, AD_ENTRY_SIZE * 64
			invoke sys.alloc
			entries = r0
			cnt = 0

			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				addr_stack @a0, frame.profs
				invoke ext_helpers.fill_all_port_abis
				mem64[stack + frame.live] = r0
			end

			.ad_op:
			if cnt >=s 64 then
				goto .err_syn
			end
			t0 = 0
			t1 = -1
			addr_stack @a0, frame.cur_regs
			while t0 <u sapphire.ABI_COUNT do
				mem64[a0] = t1
				a0 += 8
				t0 += 1
			end
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_syn
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_syn
			end
			cur = mem64[r0 + sapphire.TK_TEXT]

			// Check abi.<role>
			a0 = cur
			addr.near @a1, ext.ext_kw_abi
			invoke sys.streq
			if r0 == 0 then
				goto .ad_ident
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .ad_ident
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_DOT then
				goto .ad_ident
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
			cur = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = 3
			invoke ext_helpers.adv

			a0 = 64
			invoke sys.alloc
			mem64[stack + frame.disp] = r0
			a1 = r0
			a1 += 63
			mem64[stack + frame.msg_e] = a1
			a0 := r0
			addr.near @a2, ext.ext_s_ad_abidot
			invoke buf_app
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			a2 = cur
			invoke buf_app
			mem64[stack + frame.msg_p] = r0

			// Optional :32 suffix
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COLON then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.peek_tok
					if r0 == 0 then
						goto .err_syn
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_INT then
						goto .err_syn
					end
					t0 = mem64[r0 + sapphire.TK_HI]
					if t0 ~= 0 then
						goto .err_syn
					end
					t0 = mem64[r0 + sapphire.TK_LO]
					if t0 ~= 32 then
						goto .err_syn
					end
					a0 = ctx
					a1 = 2
					invoke ext_helpers.adv
					a0 = mem64[stack + frame.msg_p]
					a1 = mem64[stack + frame.msg_e]
					addr.near @a2, ext.ext_s_ad_col32
					invoke buf_app
				end
			end

			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = cur
				invoke ext_native.is_portable_role
				if r0 == 0 then
					goto .err_ad_role
				end
			end
			a0 = cur
			invoke core_abi.abi_resolve_role
			if r0 ~= 1 then
				goto .err_unk
			end
			mem64[stack + frame.cur_regs + 0] = a1
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = 1
				mem64[stack + frame.pi] = t0
				t1 = mem64[stack + frame.live]
				while t0 <s t1 do
					addr_stack @t1, frame.profs
					t0 <<= 3
					t1 += t0
					a0 = mem64[t1]
					a1 = cur
					invoke core_abi.abi_resolve_role_for
					if r0 == 1 then
						t0 = mem64[stack + frame.pi]
						addr_stack @t1, frame.cur_regs
						t0 <<= 3
						t1 += t0
						mem64[t1] = a1
					end
					t0 = mem64[stack + frame.pi]
					t0 += 1
					mem64[stack + frame.pi] = t0
					t1 = mem64[stack + frame.live]
				end
			end
			goto .ad_store

			.ad_ident:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			mem64[stack + frame.disp] = cur

			// Optional :32 suffix
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COLON then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.peek_tok
					if r0 == 0 then
						goto .err_syn
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_INT then
						goto .err_syn
					end
					t0 = mem64[r0 + sapphire.TK_HI]
					if t0 ~= 0 then
						goto .err_syn
					end
					t0 = mem64[r0 + sapphire.TK_LO]
					if t0 ~= 32 then
						goto .err_syn
					end
					a0 = ctx
					a1 = 2
					invoke ext_helpers.adv
					a0 = 64
					invoke sys.alloc
					mem64[stack + frame.disp] = r0
					a1 = r0
					a1 += 63
					mem64[stack + frame.msg_e] = a1
					a0 := r0
					a2 = cur
					invoke buf_app
					a0 := r0
					a1 = mem64[stack + frame.msg_e]
					addr.near @a2, ext.ext_s_ad_col32
					invoke buf_app
				end
			end

			a0 = ctx
			a1 = cur
			invoke ext_helpers.find_alias
			if r0 <s 0 then
				a0 = ctx
				a1 = cur
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .ad_fail
				end
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = cur
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						goto .err_ad_phys
					end
					goto .err_unk
				end
				a0 = cur
				invoke parse_any_gp_reg
				if r0 <s 0 then
					goto .err_unk
				end
				mem64[stack + frame.cur_regs + 0] = r0
			else
				mem64[stack + frame.cur_regs + 0] = r0
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					t0 = 1
					mem64[stack + frame.pi] = t0
					t1 = mem64[stack + frame.live]
					while t0 <s t1 do
						addr_stack @t1, frame.profs
						t0 <<= 3
						t1 += t0
						a2 = mem64[t1]
						a0 = ctx
						a1 = cur
						invoke ext_helpers.find_alias_for_abi
						if r0 >=s 0 then
							t0 = mem64[stack + frame.pi]
							addr_stack @t1, frame.cur_regs
							t0 <<= 3
							t1 += t0
							mem64[t1] = r0
						end
						t0 = mem64[stack + frame.pi]
						t0 += 1
						mem64[stack + frame.pi] = t0
						t1 = mem64[stack + frame.live]
					end
				end
			end

			.ad_store:
			t0 = AD_ENTRY_SIZE
			t0 *= cnt
			t0 += entries
			t1 = mem64[stack + frame.disp]
			mem64[t0] = t1
			t0 += 8
			addr_stack @a0, frame.cur_regs
			a1 = 0
			while a1 <u sapphire.ABI_COUNT do
				t1 = mem64[a0 + a1 * 8]
				mem64[t0 + a1 * 8] = t1
				a1 += 1
			end
			cnt += 1

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COMMA then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.adv
					goto .ad_op
				end
			end

			if cnt <s 2 then
				goto .err_syn
			end
			a0 = ctx
			invoke ext_helpers.expect_eol

			// Pairwise distinctness check: active target first, then the remaining portable targets
			t0 = 0
			mem64[stack + frame.col_abi] = t0
			mem64[stack + frame.idx_i] = t0
			while t0 <s cnt do
				t1 = t0
				t1 += 1
				mem64[stack + frame.idx_j] = t1
				while t1 <s cnt do
					a0 = AD_ENTRY_SIZE
					a0 *= t0
					a0 += entries
					a1 = AD_ENTRY_SIZE
					a1 *= t1
					a1 += entries
					a2 = mem64[a0 + 8]
					r0 = mem64[a1 + 8]
					if a2 == r0 then
						mem64[stack + frame.rnum] = a2
						goto .err_collide
					end
					t1 += 1
					mem64[stack + frame.idx_j] = t1
				end
				t0 += 1
				mem64[stack + frame.idx_i] = t0
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				t0 = 1
				mem64[stack + frame.pi] = t0
				t1 = mem64[stack + frame.live]
				while t0 <s t1 do
					addr_stack @t1, frame.profs
					t0 <<= 3
					t1 += t0
					r0 = mem64[t1]
					mem64[stack + frame.col_abi] = r0
					a2 = t0
					a2 += 8
					t0 = 0
					mem64[stack + frame.idx_i] = t0
					while t0 <s cnt do
						t1 = t0
						t1 += 1
						mem64[stack + frame.idx_j] = t1
						while t1 <s cnt do
							a0 = AD_ENTRY_SIZE
							a0 *= t0
							a0 += entries
							a0 += a2
							a1 = AD_ENTRY_SIZE
							a1 *= t1
							a1 += entries
							a1 += a2
							a0 = mem64[a0]
							if a0 >=s 0 then
								a1 = mem64[a1]
								if a0 == a1 then
									mem64[stack + frame.rnum] = a0
									goto .err_collide
								end
							end
							t1 += 1
							mem64[stack + frame.idx_j] = t1
						end
						t0 += 1
						mem64[stack + frame.idx_i] = t0
					end
					t0 = mem64[stack + frame.pi]
					t0 += 1
					mem64[stack + frame.pi] = t0
					t1 = mem64[stack + frame.live]
				end
			end
			goto .ret

			.err_collide:
			a0 = 512
			invoke sys.alloc
			mem64[stack + frame.msg_s] = r0
			a1 = r0
			a1 += 511
			mem64[stack + frame.msg_e] = a1
			a0 := r0
			addr.near @a2, ext.ext_s_ad_p1
			invoke buf_app
			t0 = mem64[stack + frame.idx_i]
			t1 = AD_ENTRY_SIZE
			t0 *= t1
			t0 += entries
			a2 = mem64[t0]
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			invoke buf_app
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			addr.near @a2, ext.ext_s_ad_p2
			invoke buf_app
			t0 = mem64[stack + frame.idx_j]
			t1 = AD_ENTRY_SIZE
			t0 *= t1
			t0 += entries
			a2 = mem64[t0]
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			invoke buf_app
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			addr.near @a2, ext.ext_s_ad_p3
			invoke buf_app
			mem64[stack + frame.msg_p] = r0
			t0 = mem64[stack + frame.col_abi]
			if t0 ~= 0 then
				a0 = t0
				a1 = mem64[stack + frame.rnum]
				invoke core_abi.abi_phys_reg_name
				a2 = r0
			else
				a0 = mem64[stack + frame.rnum]
				addr_stack @a1, frame.fmt_buf
				invoke fmt_phys_reg
				a2 = r0
			end
			a0 = mem64[stack + frame.msg_p]
			a1 = mem64[stack + frame.msg_e]
			invoke buf_app
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			addr.near @a2, ext.ext_s_ad_p4
			invoke buf_app
			mem64[stack + frame.msg_p] = r0
			t0 = mem64[stack + frame.col_abi]
			if t0 ~= 0 then
				a0 = t0
				invoke core_abi.abi_canon_name
				a2 = r0
			else
				a2 = mem64[state + sapphire.ST_ABI_NAME]
				if a2 == 0 then
					t0 = mem64[state + sapphire.ST_ARCH]
					if t0 == sapphire.ARCH_AARCH64 then
						addr.near @a2, ext.ext_s_ad_a64
					else
						addr.near @a2, ext.ext_s_ad_x64
					end
				end
			end
			a0 = mem64[stack + frame.msg_p]
			a1 = mem64[stack + frame.msg_e]
			invoke buf_app
			a0 = ctx
			a1 = line
			a2 = mem64[stack + frame.msg_s]
			invoke ext_helpers.err
			goto .ret

			.err_unk:
			a0 = 256
			invoke sys.alloc
			mem64[stack + frame.msg_s] = r0
			a1 = r0
			a1 += 255
			mem64[stack + frame.msg_e] = a1
			a0 := r0
			addr.near @a2, ext.ext_s_ad_unk1
			invoke buf_app
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			a2 = mem64[stack + frame.disp]
			invoke buf_app
			a0 := r0
			a1 = mem64[stack + frame.msg_e]
			addr.near @a2, ext.ext_s_ad_unk2
			invoke buf_app
			a0 = ctx
			a1 = line
			a2 = mem64[stack + frame.msg_s]
			invoke ext_helpers.err
			goto .ad_fail
			.err_ad_role:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_role
			invoke ext_helpers.err
			goto .ad_fail
			.err_ad_phys:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			goto .ad_fail
			.err_syn:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_ad
			invoke ext_helpers.err
			.ad_fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
		end
		ret
	end

// ---- Block Statement Loop ----
// parse_block(a0=ctx, a1=stop_mask) -> r0=stop_reason (0 on EOF/error), r1=stop_line (for STOP_UNTIL/STOP_WHEN)
parse_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, smask @ abi.s1, tok @ abi.s2, kw @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dula: u64[7], ma: u64[7], exp_id: u64, raw_insn: u64), align 16
			ctx = a0
			smask = a1

			.stmt_loop:
			t0 = 0
			mem64[ctx + ext.EC_ALIAS_REFS] = t0
			mem64[ctx + ext.EC_ALIAS_FIRST] = t0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_eof
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .err_eof
			end
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .stmt_loop
			end

			.chk_labels:
			a0 = ctx
			invoke ext_helpers.cur_tok
			tok = r0
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				if t0 ~= sapphire.TOK_DOT_IDENT then
					goto .after_labels
				end
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .after_labels
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COLON then
				goto .after_labels
			end
			// `alias:32 = ...` / `alias:32 := ...` / `alias:32 += ...` is a 32-bit view statement, not a label
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_IDENT then
				t1 = mem64[ctx + ext.EC_PORTABLE]
				if t1 ~= 0 then
					a0 = ctx
					a1 = 1
					invoke ext_native.check_w32
					if r0 == 1 then
						a0 = ctx
						a1 = 3
						invoke ext_helpers.peek_tok
						if r0 ~= 0 then
							t0 = mem64[r0 + sapphire.TK_KIND]
							if t0 == sapphire.TOK_EQ then
								goto .after_labels
							end
							if t0 == sapphire.TOK_COLONEQ then
								goto .after_labels
							end
							a0 = t0
							invoke ext_alias.compound_to_binop
							if r0 ~= 0 then
								goto .after_labels
							end
						end
					end
				else
					a0 = ctx
					a1 = 2
					invoke ext_helpers.peek_tok
					if r0 ~= 0 then
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_INT then
							t0 = mem64[r0 + sapphire.TK_HI]
							if t0 == 0 then
								t0 = mem64[r0 + sapphire.TK_LO]
								if t0 == 32 then
									a0 = ctx
									a1 = 3
									invoke ext_helpers.peek_tok
									if r0 ~= 0 then
										t0 = mem64[r0 + sapphire.TK_KIND]
										if t0 == sapphire.TOK_COLONEQ then
											goto .after_labels
										end
									end
								end
							end
						end
					end
				end
			end

			// Consume label + ':' and define user label (preserves normal scoping!)
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			addr_stack @a0, frame.dula
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_DOT_IDENT then
				t1 = 1
			else
				t1 = 0
			end
			mem64[a0 + core.DULA_IS_LOCAL] = t1
			t0 = mem64[tok + sapphire.TK_TEXT]
			mem64[a0 + core.DULA_NAME] = t0
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + core.DULA_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			mem64[a0 + core.DULA_SCOPE_PTR] = t0
			t0 = mem64[ctx + ext.EC_BITS]
			mem64[a0 + core.DULA_BITS] = t0
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + core.DULA_FILE] = t0
			t0 = mem64[tok + sapphire.TK_LINE]
			mem64[a0 + core.DULA_LINE] = t0
			invoke core.define_user_label
			t0 = 0
			mem64[ctx + ext.EC_LAST_TERM] = t0
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_TEXT]
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_DOT_IDENT then
				a2 = 1
			else
				a2 = 0
			end
			invoke ext_alias.al_define_label
			goto .chk_labels

			.after_labels:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_eof
			end
			tok = r0
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .err_eof
			end
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .stmt_loop
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_bad_st
			end
			kw = mem64[tok + sapphire.TK_TEXT]
			line = mem64[tok + sapphire.TK_LINE]

			// Fast-path assignment/store/w32 peek BEFORE the 33-keyword streq ladder
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				match t0
					when sapphire.TOK_EQ then
						a0 = ctx
						a1 = kw
						a2 = line
						invoke ext_stmt.parse_assign
						goto .stmt_loop
					when sapphire.TOK_COLONEQ then
						a0 = ctx
						a1 = kw
						a2 = line
						invoke ext_stmt.parse_elide_copy
						goto .stmt_loop
					when sapphire.TOK_LBRACKET then
						a0 = kw
						addr.near @a1, ext_ergo2.kw_field
						invoke sys.streq
						if r0 ~= 0 then
							a0 = ctx
							a1 = line
							invoke ext_ergo2.parse_field_store
							goto .stmt_loop
						end
						a0 = kw
						invoke ext_alias.mem_width
						if r0 == 0 then
							a0 = kw
							invoke ext_alias.mmio_width
							r1 = 0
						end
						if r0 ~= 0 then
							if r1 == 0 then
								a1 = r0
								a0 = ctx
								a2 = line
								invoke ext_stmt.parse_store
								goto .stmt_loop
							end
						end
					when sapphire.TOK_COMMA then
						a0 = ctx
						a1 = 2
						invoke ext_helpers.peek_tok
						if r0 ~= 0 then
							t0 = mem64[r0 + sapphire.TK_KIND]
							if t0 == sapphire.TOK_IDENT then
								a0 = ctx
								a1 = 3
								invoke ext_helpers.peek_tok
								if r0 ~= 0 then
									t0 = mem64[r0 + sapphire.TK_KIND]
									if t0 == sapphire.TOK_EQ then
										a0 = ctx
										a1 = kw
										a2 = line
										invoke ext_ergo.parse_pair_assign
										goto .stmt_loop
									end
								end
							end
						end
					when sapphire.TOK_COLON goto .chk_colon_w32
					when sapphire.TOK_PLUSEQ, sapphire.TOK_MINUSEQ, sapphire.TOK_STAREQ, sapphire.TOK_AMPEQ, sapphire.TOK_PIPEEQ, sapphire.TOK_NEQ, sapphire.TOK_CARETEQ, sapphire.TOK_SHLEQ, sapphire.TOK_SHREQ, sapphire.TOK_ASHREQ then
						a0 = t0
						invoke ext_alias.compound_to_binop
						a2 = r0
						a0 = ctx
						a1 = kw
						a3 = line
						invoke ext_stmt.parse_compound
						goto .stmt_loop
				end
			end

			// Check terminators: end, else, elseif, until, when
			a0 = kw
			addr.near @a1, ext.ext_kw_end
			invoke sys.streq
			if r0 ~= 0 then
				t0 = smask
				t0 &= ext.STOP_END
				if t0 == 0 then
					goto .err_unexp_kw
				end
				mem64[ctx + ext.EC_END_LINE] = line
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.expect_eol
				r0 = ext.STOP_END
				r1 = line
				goto .ret
			end

			a0 = kw
			addr.near @a1, ext.ext_kw_else
			invoke sys.streq
			if r0 ~= 0 then
				t0 = smask
				t0 &= ext.STOP_ELSE
				if t0 == 0 then
					goto .err_unexp_kw
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				t0 = smask
				t0 &= ext.STOP_WHEN
				if t0 == 0 then
					a0 = ctx
					invoke ext_helpers.expect_eol
				end
				r0 = ext.STOP_ELSE
				r1 = line
				goto .ret
			end

			a0 = kw
			addr.near @a1, ext.ext_kw_elseif
			invoke sys.streq
			if r0 ~= 0 then
				t0 = smask
				t0 &= ext.STOP_ELSEIF
				if t0 == 0 then
					goto .err_unexp_kw
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = ext.STOP_ELSEIF
				r1 = line
				goto .ret
			end

			a0 = kw
			addr.near @a1, ext.ext_kw_until
			invoke sys.streq
			if r0 ~= 0 then
				t0 = smask
				t0 &= ext.STOP_UNTIL
				if t0 == 0 then
					goto .err_unexp_kw
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = ext.STOP_UNTIL
				r1 = line
				goto .ret
			end

			a0 = kw
			addr.near @a1, ext.ext_kw_when
			invoke sys.streq
			if r0 ~= 0 then
				t0 = smask
				t0 &= ext.STOP_WHEN
				if t0 == 0 then
					goto .err_unexp_kw
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = ext.STOP_WHEN
				r1 = line
				goto .ret
			end

			// Nested `do`
			a0 = kw
			addr.near @a1, ext.ext_kw_do
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.expect_eol
				a0 = debug_info.EXP_SCOPED_DO
				a1 = mem64[ctx + ext.EC_FILE]
				a2 = line
				addr.near @a3, ext.ext_kw_do
				a4 = 0
				invoke debug_info.push_exp
				mem64[stack + frame.exp_id] = r0
				a0 = ctx
				invoke ext_helpers.push_scope
				t0 = 0
				mem64[ctx + ext.EC_LAST_TERM] = t0
				a0 = ctx
				a1 = ext.STOP_END
				invoke parse_block
				a0 = ctx
				invoke ext_helpers.pop_scope
				t0 = 0
				mem64[ctx + ext.EC_LAST_TERM] = t0
				a0 = mem64[stack + frame.exp_id]
				invoke debug_info.pop_exp
				goto .stmt_loop
			end

			// `let`
			a0 = kw
			addr.near @a1, ext.ext_kw_let
			invoke sys.streq
			if r0 ~= 0 then
				a0 = debug_info.EXP_SCOPED_LET
				a1 = mem64[ctx + ext.EC_FILE]
				a2 = line
				addr.near @a3, ext.ext_kw_let
				a4 = 0
				invoke debug_info.push_exp
				mem64[stack + frame.exp_id] = r0
				a0 = ctx
				a1 = line
				invoke ext_stmt.parse_let
				a0 = mem64[stack + frame.exp_id]
				invoke debug_info.pop_exp
				goto .stmt_loop
			end

			// `if`
			a0 = kw
			addr.near @a1, ext.ext_kw_if
			invoke sys.streq
			if r0 ~= 0 then
				a0 = debug_info.EXP_SCOPED_IF
				a1 = mem64[ctx + ext.EC_FILE]
				a2 = line
				addr.near @a3, ext.ext_kw_if
				a4 = 0
				invoke debug_info.push_exp
				mem64[stack + frame.exp_id] = r0
				a0 = ctx
				a1 = line
				invoke parse_if
				a0 = mem64[stack + frame.exp_id]
				invoke debug_info.pop_exp
				goto .stmt_loop
			end

			// `while`
			a0 = kw
			addr.near @a1, ext.ext_kw_while
			invoke sys.streq
			if r0 ~= 0 then
				a0 = debug_info.EXP_SCOPED_WHILE
				a1 = mem64[ctx + ext.EC_FILE]
				a2 = line
				addr.near @a3, ext.ext_kw_while
				a4 = 0
				invoke debug_info.push_exp
				mem64[stack + frame.exp_id] = r0
				a0 = ctx
				a1 = line
				invoke parse_while
				a0 = mem64[stack + frame.exp_id]
				invoke debug_info.pop_exp
				goto .stmt_loop
			end

			// `repeat`
			a0 = kw
			addr.near @a1, ext.ext_kw_repeat
			invoke sys.streq
			if r0 ~= 0 then
				a0 = debug_info.EXP_SCOPED_REPEAT
				a1 = mem64[ctx + ext.EC_FILE]
				a2 = line
				addr.near @a3, ext.ext_kw_repeat
				a4 = 0
				invoke debug_info.push_exp
				mem64[stack + frame.exp_id] = r0
				a0 = ctx
				a1 = line
				invoke parse_repeat
				a0 = mem64[stack + frame.exp_id]
				invoke debug_info.pop_exp
				goto .stmt_loop
			end

			// `match`
			a0 = kw
			addr.near @a1, ext.ext_kw_match
			invoke sys.streq
			if r0 ~= 0 then
				a0 = debug_info.EXP_SCOPED_MATCH
				a1 = mem64[ctx + ext.EC_FILE]
				a2 = line
				addr.near @a3, ext.ext_kw_match
				a4 = 0
				invoke debug_info.push_exp
				mem64[stack + frame.exp_id] = r0
				a0 = ctx
				a1 = line
				invoke parse_match
				a0 = mem64[stack + frame.exp_id]
				invoke debug_info.pop_exp
				goto .stmt_loop
			end

			// `break`
			a0 = kw
			addr.near @a1, ext.ext_kw_break
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.expect_eol
				t0 = mem64[ctx + ext.EC_LOOP_LEN]
				if t0 == 0 then
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_brk
					invoke ext_helpers.err
					goto .stmt_loop
				end
				t0 -= 1
				t0 <<= 4
				t1 = mem64[ctx + ext.EC_LOOPS]
				t1 += t0
				a1 = mem64[t1]
				a0 = ctx
				a2 = line
				invoke ext_emit.emit_jump_priv
				t0 = 1
				mem64[ctx + ext.EC_LAST_TERM] = t0
				// Merge current alias state into top loop's brk_mask, then mark DEAD
				t0 = mem64[ctx + ext.EC_AL_WNAME]
				if t0 ~= 0 then
					t0 = mem64[ctx + ext.EC_LOOP_LEN]
					t0 -= 1
					t0 <<= 7
					t1 = mem64[ctx + ext.EC_AL_LOOPS]
					t1 += t0
					a0 = mem64[t1 + ext.ALF_BRK]
					a1 = mem64[ctx + ext.EC_AL_MASK]
					invoke ext_alias.al_join
					t0 = mem64[ctx + ext.EC_LOOP_LEN]
					t0 -= 1
					t0 <<= 7
					t1 = mem64[ctx + ext.EC_AL_LOOPS]
					t1 += t0
					mem64[t1 + ext.ALF_BRK] = r0
					t0 = 64
					mem64[ctx + ext.EC_AL_MASK] = t0
				end
				goto .stmt_loop
			end

			// `continue`
			a0 = kw
			addr.near @a1, ext.ext_kw_continue
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.expect_eol
				t0 = mem64[ctx + ext.EC_LOOP_LEN]
				if t0 == 0 then
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_cnt
					invoke ext_helpers.err
					goto .stmt_loop
				end
				t0 -= 1
				t0 <<= 4
				t1 = mem64[ctx + ext.EC_LOOPS]
				t1 += t0
				a1 = mem64[t1 + 8]
				a0 = ctx
				a2 = line
				invoke ext_emit.emit_jump_priv
				t0 = 1
				mem64[ctx + ext.EC_LAST_TERM] = t0
				// Merge current alias state into top loop's cont_mask, then mark DEAD
				t0 = mem64[ctx + ext.EC_AL_WNAME]
				if t0 ~= 0 then
					t0 = mem64[ctx + ext.EC_LOOP_LEN]
					t0 -= 1
					t0 <<= 7
					t1 = mem64[ctx + ext.EC_AL_LOOPS]
					t1 += t0
					a0 = mem64[t1 + ext.ALF_CONT]
					a1 = mem64[ctx + ext.EC_AL_MASK]
					invoke ext_alias.al_join
					t0 = mem64[ctx + ext.EC_LOOP_LEN]
					t0 -= 1
					t0 <<= 7
					t1 = mem64[ctx + ext.EC_AL_LOOPS]
					t1 += t0
					mem64[t1 + ext.ALF_CONT] = r0
					t0 = 64
					mem64[ctx + ext.EC_AL_MASK] = t0
				end
				goto .stmt_loop
			end

			// `goto`
			a0 = kw
			addr.near @a1, ext.ext_kw_goto
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = line
				invoke ext_stmt.parse_goto
				goto .stmt_loop
			end

			// `invoke`
			a0 = kw
			addr.near @a1, ext.ext_kw_invoke
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = line
				invoke ext_stmt.parse_invoke
				goto .stmt_loop
			end

			// `assert_distinct`
			a0 = kw
			addr.near @a1, ext.ext_kw_assert_distinct
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = line
				invoke parse_assert_distinct
				goto .stmt_loop
			end

			// Portable-only statement keywords
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = kw
				addr.near @a1, ext.ext_kw_if_arch
				invoke sys.strcaseeq
				if r0 ~= 0 then
					invoke ext_helpers.active_port_mask
					a3 = r0
					a0 = ctx
					a1 = 0
					a2 = line
					invoke ext_native.parse_native_arm
					t0 = 0
					mem64[ctx + ext.EC_LAST_TERM] = t0
					a0 = ctx
					invoke ext_alias.al_clear
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_if_abi
				invoke sys.strcaseeq
				if r0 ~= 0 then
					invoke ext_helpers.active_port_mask
					a3 = r0
					a0 = ctx
					a1 = 1
					a2 = line
					invoke ext_native.parse_native_arm
					t0 = 0
					mem64[ctx + ext.EC_LAST_TERM] = t0
					a0 = ctx
					invoke ext_alias.al_clear
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_ret
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.adv
					a0 = ctx
					invoke ext_helpers.expect_eol
					a0 = ctx
					a1 = line
					invoke ext_alias.al_check_ret
					a0 = ctx
					a1 = line
					invoke ext_native.emit_ret
					t0 = 1
					mem64[ctx + ext.EC_LAST_TERM] = t0
					t0 = 64
					mem64[ctx + ext.EC_AL_MASK] = t0
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_movi
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.peek_tok
					if r0 == 0 then
						goto .err_port_raw
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_AT then
						goto .err_port_raw
					end
					a0 = ctx
					a1 = line
					invoke ext_native.parse_port_movi
					t0 = 0
					mem64[ctx + ext.EC_LAST_TERM] = t0
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_frame
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = line
					invoke ext_native.parse_port_frame
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_addr
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.peek_tok
					if r0 == 0 then
						goto .err_port_raw
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_AT then
						// `addr @dst, sym` (±4 GiB PC-relative on A64, ±2 GiB on x86-64)
						a0 = ctx
						a1 = line
						a2 = 1
						invoke ext_native.parse_port_addr_near
						goto .stmt_loop
					end
					if t0 ~= sapphire.TOK_DOT then
						goto .err_port_raw
					end
					a0 = ctx
					a1 = 2
					invoke ext_helpers.peek_tok
					if r0 == 0 then
						goto .err_port_raw
					end
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_IDENT then
						goto .err_port_raw
					end
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, ext.ext_kw_near
					invoke sys.streq
					if r0 ~= 0 then
						a0 = ctx
						a1 = line
						a2 = 0
						invoke ext_native.parse_port_addr_near
						goto .stmt_loop
					end
					a0 = ctx
					a1 = 2
					invoke ext_helpers.peek_tok
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, ext.ext_kw_page
					invoke sys.streq
					if r0 ~= 0 then
						a0 = ctx
						a1 = line
						a2 = 2
						invoke ext_native.parse_port_addr_near
						goto .stmt_loop
					end
					a0 = ctx
					a1 = 2
					invoke ext_helpers.peek_tok
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, ext.ext_kw_far
					invoke sys.streq
					if r0 == 0 then
						goto .err_port_raw
					end
					a0 = ctx
					a1 = line
					a2 = 2
					invoke ext_native.parse_port_addr_near
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_addr_stack
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = line
					invoke ext_native.parse_port_addr_stack
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_tail_invoke
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = line
					invoke ext_native.parse_port_tail_invoke
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_invoke_ind
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = 0
					a2 = line
					invoke ext_native.parse_port_invoke_ind
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_tail_invoke_ind
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = 1
					a2 = line
					invoke ext_native.parse_port_invoke_ind
					goto .stmt_loop
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_barrier
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.peek_tok
					if r0 ~= 0 then
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_DOT then
							a0 = ctx
							a1 = line
							invoke ext_native.parse_port_barrier
							goto .stmt_loop
						end
					end
				end
				a0 = kw
				addr.near @a1, ext.ext_kw_cache
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = 1
					invoke ext_helpers.peek_tok
					if r0 ~= 0 then
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_DOT then
							a0 = ctx
							a1 = line
							invoke ext_native.parse_port_cache
							goto .stmt_loop
						end
					end
				end
				a0 = kw
				addr.near @a1, ext_ergo.kw_fence
				invoke sys.streq
				if r0 ~= 0 then
					a0 = ctx
					a1 = line
					invoke ext_ergo.parse_fence
					goto .stmt_loop
				end
				a0 = kw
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
							a1 = line
							invoke ext_ergo.parse_atomic_store
							goto .stmt_loop
						end
					end
				end
				a0 = ctx
				a1 = kw
				a2 = line
				invoke ext_ergo2.parse_vec_stmt
				if r0 ~= 0 then
					goto .stmt_loop
				end
			end

			// Memory store fallback (for malformed `memW ...` / `mmioW ...` without `[`)
			a0 = kw
			invoke ext_alias.mem_width
			if r0 == 0 then
				a0 = kw
				invoke ext_alias.mmio_width
				r1 = 0
			end
			if r0 ~= 0 then
				if r1 == 0 then
					a1 = r0
					a0 = ctx
					a2 = line
					invoke ext_stmt.parse_store
					goto .stmt_loop
				end
			end
			goto .after_assign

			// Check `d:32 = ...` / `d:32 := ...` / `d:32 <op>= ...`
			.chk_colon_w32:
			t1 = mem64[ctx + ext.EC_PORTABLE]
			if t1 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_native.check_w32
				if r0 == 1 then
					a0 = ctx
					a1 = 3
					invoke ext_helpers.peek_tok
					if r0 ~= 0 then
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_COLONEQ then
							t1 = 1
							mem64[ctx + ext.EC_W32] = t1
							a0 = ctx
							a1 = kw
							a2 = line
							invoke ext_stmt.parse_elide_copy
							goto .stmt_loop
						end
						if t0 == sapphire.TOK_EQ then
							t1 = 1
							mem64[ctx + ext.EC_W32] = t1
							a0 = ctx
							a1 = kw
							a2 = line
							invoke ext_stmt.parse_assign
							goto .stmt_loop
						end
						a0 = t0
						invoke ext_alias.compound_to_binop
						if r0 ~= 0 then
							t1 = 1
							mem64[ctx + ext.EC_W32] = t1
							a2 = r0
							a0 = ctx
							a1 = kw
							a3 = line
							invoke ext_stmt.parse_compound
							goto .stmt_loop
						end
					end
				end
			else
				a0 = ctx
				a1 = 2
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_INT then
						t0 = mem64[r0 + sapphire.TK_HI]
						if t0 == 0 then
							t0 = mem64[r0 + sapphire.TK_LO]
							if t0 == 32 then
								a0 = ctx
								a1 = 3
								invoke ext_helpers.peek_tok
								if r0 ~= 0 then
									t0 = mem64[r0 + sapphire.TK_KIND]
									if t0 == sapphire.TOK_COLONEQ then
										t1 = 1
										mem64[ctx + ext.EC_W32] = t1
										a0 = ctx
										a1 = kw
										a2 = line
										invoke ext_stmt.parse_elide_copy
										goto .stmt_loop
									end
								end
							end
						end
					end
				end
			end

			.after_assign:
			// Reject directives inside do ... end
			a0 = kw
			invoke core.is_directive
			if r0 ~= 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_dir
				invoke ext_helpers.err
				goto .skip_next
			end

			// In portable blocks outside native arms, raw instructions are rejected
			// (except target-agnostic `sys_trap <expr>`, which expands via frames.try_expand_mech_insn)
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = kw
				addr.near @a1, ext.ext_kw_sys_trap
				invoke sys.strcaseeq
				if r0 == 0 then
					goto .err_port_raw
				end
			end

			// Mechanical instruction expansions (addr, ldsym, movi) inside do ... end
			addr_stack @a0, frame.ma
			t0 = mem64[ctx + ext.EC_TOKS]
			mem64[a0 + frames.MA_TOKS] = t0
			t0 = mem64[ctx + ext.EC_NTOKS]
			mem64[a0 + frames.MA_NTOKS] = t0
			t0 = mem64[ctx + ext.EC_POS_PTR]
			mem64[a0 + frames.MA_POS_PTR] = t0
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + frames.MA_FILE] = t0
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + frames.MA_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[a0 + frames.MA_SCOPE] = t0
			t0 = mem64[ctx + ext.EC_BITS]
			mem64[a0 + frames.MA_BITS] = t0
			invoke frames.try_expand_mech_insn
			if r0 ~= 0 then
				t0 = 0
				mem64[ctx + ext.EC_LAST_TERM] = t0
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = ctx
					invoke ext_alias.al_clear
				end
				goto .stmt_loop
			end

			// Raw assembly instruction inside do ... end
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				a0 = mem64[ctx + ext.EC_TOKS]
				a1 = mem64[ctx + ext.EC_NTOKS]
				a2 = mem64[ctx + ext.EC_POS_PTR]
				a3 = mem64[ctx + ext.EC_FILE]
				a4 = mem64[ctx + ext.EC_BITS]
				invoke x86_enc.parse_insn
			else
				a0 = mem64[ctx + ext.EC_TOKS]
				a1 = mem64[ctx + ext.EC_NTOKS]
				a2 = mem64[ctx + ext.EC_POS_PTR]
				a3 = mem64[ctx + ext.EC_FILE]
				invoke a64_enc.parse_insn
			end
			if r0 == 0 then
				goto .skip_next
			end
			mem64[stack + frame.raw_insn] = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = mem64[stack + frame.raw_insn]
			a2 = line
			invoke ext_emit.emit_stmt
			// Raw user-authored instruction inside do...end is NOT sugar (SN_SUGAR = 0)
			invoke core.cur_stmt_count
			if r0 ~= 0 then
				a0 := r0
				a0 -= 1
				invoke core.cur_stmt_ptr
				t0 = 0
				mem16[r0 + sapphire.SN_SUGAR] = t0:32
			end
			goto .stmt_loop

			.err_port_raw:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_raw
			invoke ext_helpers.err
			goto .skip_next
			.err_unexp_kw:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_unexp_kw
			invoke ext_helpers.err
			goto .skip_next
			.err_bad_st:
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_LINE]
			addr.near @a2, ext.ext_m_bad_st
			invoke ext_helpers.err
			.skip_next:
			a0 = ctx
			invoke ext_helpers.skip_eol
			goto .stmt_loop
			.err_eof:
			a0 = ctx
			a1 = 0
			addr.near @a2, ext.ext_m_eof
			invoke ext_helpers.err
			r0 = 0
			r1 = 0
			.ret:
		end
		ret
	end

// ---- Top-Level Entry Point ----
// parse_do_block(a0=ParseDoArgs*)
parse_do_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let args @ abi.s0, do_line @ abi.s1, is_port @ abi.s2, ctx @ abi.s3, exp_id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf_sz: u64, do_start: u64), align 16
			args = a0

			// Consume `do` and EOL
			a1 = mem64[args + ext.PDOA_POS_PTR]
			a1 = mem64[a1]
			a0 = mem64[args + ext.PDOA_TOKS]
			invoke lexer.tok_ptr
			do_line = mem64[r0 + sapphire.TK_LINE]

			// Must be in 64-bit mode
			t0 = mem64[args + ext.PDOA_BITS]
			if t0 ~= 64 then
				a0 = mem64[args + ext.PDOA_FILE]
				a1 = do_line
				addr.near @a2, ext.ext_m_mode64
				invoke sys.diag_err
				a0 = mem64[args + ext.PDOA_TOKS]
				a1 = mem64[args + ext.PDOA_NTOKS]
				a2 = mem64[args + ext.PDOA_POS_PTR]
				invoke core.skip_eol
				goto .ret
			end

			t1 = mem64[args + ext.PDOA_POS_PTR]
			t0 = mem64[t1]
			t0 += 1
			mem64[t1] = t0

			// Portable by default; `do native` selects arch-specific scoped mode
			is_port = 1
			a2 = mem64[args + ext.PDOA_NTOKS]
			if t0 <s a2 then
				a0 = mem64[args + ext.PDOA_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, ext.ext_kw_native
					invoke sys.streq
					if r0 ~= 0 then
						t1 = mem64[args + ext.PDOA_POS_PTR]
						t0 = mem64[t1]
						t0 += 1
						mem64[t1] = t0
						is_port = 0
					end
				end
			end
			if is_port ~= 0 then
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 <s 1 then
					goto .bad_port_abi
				end
				a0 = t0
				invoke sapphire.abi_profile
				t0 = mem64[r0 + sapphire.AP_WORD]
				if t0 ~= 8 then
					.bad_port_abi:
					a0 = mem64[args + ext.PDOA_FILE]
					a1 = do_line
					addr.near @a2, ext.ext_m_port_abi
					invoke sys.diag_err
					a0 = mem64[args + ext.PDOA_TOKS]
					a1 = mem64[args + ext.PDOA_NTOKS]
					a2 = mem64[args + ext.PDOA_POS_PTR]
					invoke core.skip_eol
					goto .ret
				end
			end

			a0 = mem64[args + ext.PDOA_TOKS]
			a1 = mem64[args + ext.PDOA_NTOKS]
			a2 = mem64[args + ext.PDOA_POS_PTR]
			a3 = mem64[args + ext.PDOA_FILE]
			invoke core.expect_eol

			// Reuse cached scratch mmap for ExtCtx and stacks (eliminates per-do mmap/munmap)
			movi @a0, ext.EXT_DO_BUF_BASE
			if is_port ~= 0 then
				t0 = mem64[state + sapphire.ST_COLLECT_ADV]
				if t0 ~= 0 then
					movi @a0, ext.EXT_DO_BUF_ADV
				end
			end
			ctx = mem64[state + sapphire.ST_DO_SCRATCH]
			if ctx ~= 0 then
				t1 = mem64[state + sapphire.ST_DO_SCRATCH_CAP]
				if t1 >=u a0 then
					t0 = 0
					mem64[state + sapphire.ST_DO_SCRATCH] = t0
					mem64[state + sapphire.ST_DO_SCRATCH_CAP] = t0
					mem64[stack + frame.buf_sz] = t1
					a1 = ctx
					a2 = ctx
					a2 += ext.EC_SIZE
					while a1 <u a2 do
						mem64[a1] = t0
						a1 += 8
					end
					if is_port ~= 0 then
						t1 = mem64[state + sapphire.ST_COLLECT_ADV]
						if t1 ~= 0 then
							movi @a1, ext.EXT_DO_OFF_WNAME
							a1 += ctx
							movi @a2, ext.EXT_DO_OFF_ALLOOPS
							a2 += ctx
							while a1 <u a2 do
								mem64[a1] = t0
								a1 += 8
							end
						end
					end
					goto .pdo_buf_ready
				end
				mem64[stack + frame.buf_sz] = a0
				t0 = 0
				mem64[state + sapphire.ST_DO_SCRATCH] = t0
				mem64[state + sapphire.ST_DO_SCRATCH_CAP] = t0
				a0 = ctx
				a1 = t1
				invoke sys.munmap_anon
				a0 = mem64[stack + frame.buf_sz]
			else
				mem64[stack + frame.buf_sz] = a0
			end
			invoke sys.mmap_anon
			ctx = r0
			.pdo_buf_ready:
			t0 = mem64[args + ext.PDOA_TOKS]
			mem64[ctx + ext.EC_TOKS] = t0
			t0 = mem64[args + ext.PDOA_NTOKS]
			mem64[ctx + ext.EC_NTOKS] = t0
			t0 = mem64[args + ext.PDOA_POS_PTR]
			mem64[ctx + ext.EC_POS_PTR] = t0
			t0 = mem64[args + ext.PDOA_MOD]
			mem64[ctx + ext.EC_MOD] = t0
			t0 = mem64[args + ext.PDOA_SCOPE_PTR]
			mem64[ctx + ext.EC_SCOPE_PTR] = t0
			t0 = mem64[args + ext.PDOA_BITS]
			mem64[ctx + ext.EC_BITS] = t0
			t0 = mem64[args + ext.PDOA_FILE]
			mem64[ctx + ext.EC_FILE] = t0
			mem64[ctx + ext.EC_PORTABLE] = is_port

			t0 = ctx
			t0 += ext.EXT_DO_OFF_ALIASES
			mem64[ctx + ext.EC_ALIASES] = t0
			movi @t0, ext.EXT_DO_OFF_MARKS
			t0 += ctx
			mem64[ctx + ext.EC_MARKS] = t0
			movi @t0, ext.EXT_DO_OFF_LOOPS
			t0 += ctx
			mem64[ctx + ext.EC_LOOPS] = t0

			// Enable cross-target `let` alias clobber tracking when collecting advise in portable `do`
			if is_port ~= 0 then
				t0 = mem64[state + sapphire.ST_COLLECT_ADV]
				if t0 ~= 0 then
					movi @t0, ext.EXT_DO_OFF_WNAME
					t0 += ctx
					mem64[ctx + ext.EC_AL_WNAME] = t0
					movi @t0, ext.EXT_DO_OFF_WLINE
					t0 += ctx
					mem64[ctx + ext.EC_AL_WLINE] = t0
					movi @t0, ext.EXT_DO_OFF_ALLOOPS
					t0 += ctx
					mem64[ctx + ext.EC_AL_LOOPS] = t0
					movi @t0, ext.EXT_DO_OFF_ALLBLS
					t0 += ctx
					mem64[ctx + ext.EC_AL_LBLS] = t0
				end
			end

			a0 = debug_info.EXP_SCOPED_DO
			a1 = mem64[args + ext.PDOA_FILE]
			a2 = do_line
			addr.near @a3, ext.ext_kw_do
			a4 = 0
			invoke debug_info.push_exp
			exp_id = r0
			invoke core.cur_stmt_count
			mem64[stack + frame.do_start] = r0
			a0 = ctx
			invoke ext_helpers.push_scope
			a0 = ctx
			a1 = ext.STOP_END
			invoke parse_block
			a0 = ctx
			invoke ext_helpers.pop_scope
			// Stamp SNF_RDX_SCOPE on every statement emitted inside a portable `do ... end` on x86-64
			if is_port ~= 0 then
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_X86 then
					invoke core.cur_stmt_count
					do_line := r0
					args = mem64[stack + frame.do_start]
					while args <s do_line do
						a0 = args
						invoke core.cur_stmt_ptr
						t0 = mem64[r0 + sapphire.SN_FLAGS]
						t0 |= sapphire.SNF_RDX_SCOPE
						mem64[r0 + sapphire.SN_FLAGS] = t0
						args += 1
					end
				end
			end
			// Check if raw `ret` immediately follows `do ... end` (outside `do` block)
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 ~= 0 then
				do_line = 0
				.pdo_pk_ret:
				a0 = ctx
				a1 = do_line
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_NEWLINE then
						do_line += 1
						goto .pdo_pk_ret
					end
					if t0 == sapphire.TOK_IDENT then
						is_port = mem64[r0 + sapphire.TK_LINE]
						a0 = mem64[r0 + sapphire.TK_TEXT]
						addr.near @a1, ext.ext_kw_ret
						invoke sys.strcaseeq
						if r0 ~= 0 then
							a0 = ctx
							a1 = is_port
							invoke ext_alias.al_check_ret
						end
					end
				end
			end
			a0 = exp_id
			invoke debug_info.pop_exp
			t0 = mem64[state + sapphire.ST_DO_SCRATCH]
			if t0 == 0 then
				t1 = mem64[stack + frame.buf_sz]
				mem64[state + sapphire.ST_DO_SCRATCH] = ctx
				mem64[state + sapphire.ST_DO_SCRATCH_CAP] = t1
			else
				a0 = ctx
				a1 = mem64[stack + frame.buf_sz]
				invoke sys.munmap_anon
			end
			.ret:
		end
		ret
	end

