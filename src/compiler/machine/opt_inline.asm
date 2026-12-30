// ============================================================================
// Cross-Module Tiny Leaf Function Inlining (<= OPT_TINY_INLINE_MAX_INSNS, --opt max)
// ============================================================================

contract _opt_str_starts
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _tiny_eval_const
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract tiny_x64_insn_ok
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract tiny_a64_insn_ok
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _tiny_call_target_sym
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _tiny_callee_body
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _inline_remap_asserts
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _inline_remap_marms
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _tiny_materialize_exprs
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract inline_tiny_callees
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _opt_str_starts(arg0=s, arg1=pfx) -> ret0=1 iff s starts with NUL-terminated pfx
_opt_str_starts:
	do
		let s @ abi.arg0, pfx @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		.lp:
		t1 = mem8[pfx]
		if t1 == 0 then
			r0 = 1
			ret
		end
		t0 = mem8[s]
		if t0 ~= t1 then
			r0 = 0
			ret
		end
		s += 1
		pfx += 1
		goto .lp
	end

align 4
// _tiny_eval_const(arg0=Stmt*, arg1=Expr*, arg2=out_hi_ptr_or_0) -> ret0=lo, ret1=ok(1/0)
// Evaluates a pure, address/label/dollar-free 64-bit integer constant in st's module/scope.
// Accepts both signed i64 (hi == -1 && lo <s 0) and unsigned u64 (hi == 0, including >= 2^63).
_tiny_eval_const:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let ev_lo @ abi.ret0, ev_hi @ abi.arg1, ev_fl @ abi.arg2, ev_ok @ abi.arg3
		let res_lo @ abi.ret0, res_ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ex @ abi.s1, out_hi @ abi.s2, sv_err @ abi.s3, sv_allow @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_had: u64, sv_dinv: u64, sv_quiet: u64, had_u: u64, sv_mod: u64, sv_scope: u64, sv_eframe: u64), align 16
			st = a0
			ex = a1
			out_hi = a2
			if ex == 0 then
				res_lo = 0
				res_ok = 0
				goto .ret
			end
			t0 = mem64[state + sapphire.ST_CUR_MOD]
			mem64[stack + frame.sv_mod] = t0
			t0 = mem64[state + sapphire.ST_CUR_SCOPE]
			mem64[stack + frame.sv_scope] = t0
			t0 = mem64[state + sapphire.ST_EVAL_FRAME]
			mem64[stack + frame.sv_eframe] = t0
			t0 = mem64[st + sapphire.SN_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[st + sapphire.SN_SCOPE]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = smem32[st + sapphire.SN_FRAME_ID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0

			sv_err = mem64[state + sapphire.ST_ERR_COUNT]
			sv_allow = mem64[state + sapphire.ST_ALLOW_UNRES]
			t0 = mem64[state + sapphire.ST_HAD_UNRES]
			mem64[stack + frame.sv_had] = t0
			t0 = mem64[state + sapphire.ST_DOLLAR_INV]
			mem64[stack + frame.sv_dinv] = t0
			t0 = mem64[state + sapphire.ST_DIAG_QUIET]
			mem64[stack + frame.sv_quiet] = t0

			t0 = 1
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			t0 = 0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			mem64[state + sapphire.ST_HAD_UNRES] = t0

			a0 = ex
			invoke expr.eval

			t1 = mem64[state + sapphire.ST_HAD_UNRES]
			mem64[stack + frame.had_u] = t1
			mem64[state + sapphire.ST_ERR_COUNT] = sv_err
			mem64[state + sapphire.ST_ALLOW_UNRES] = sv_allow
			t0 = mem64[stack + frame.sv_had]
			mem64[state + sapphire.ST_HAD_UNRES] = t0
			t0 = mem64[stack + frame.sv_dinv]
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			t0 = mem64[stack + frame.sv_quiet]
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			t0 = mem64[stack + frame.sv_mod]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[stack + frame.sv_scope]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[stack + frame.sv_eframe]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0

			if ev_ok == 0 then
				goto .no
			end
			t0 = ev_fl
			t0 &= sapphire.EVF_UNRES | sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem64[stack + frame.had_u]
			if t0 ~= 0 then
				goto .no
			end
			// Accept unsigned u64 (ev_hi == 0) or signed negative i64 (ev_hi == -1 && ev_lo <s 0)
			if ev_hi == 0 then
				goto .ok
			end
			t0 = -1
			if ev_hi == t0 then
				if ev_lo <s 0 then
					goto .ok
				end
			end
			.no:
			res_lo = 0
			res_ok = 0
			goto .ret
			.ok:
			if out_hi ~= 0 then
				mem64[out_hi] = ev_hi
			end
			res_ok = 1
			.ret:
		end
		ret
	end

align 4
// tiny_x64_insn_ok(arg0=Stmt*, arg1=X86Insn*) -> ret0=1 iff straight-line reloc/stack-free x86-64 leaf op
tiny_x64_insn_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ins @ abi.s1, mn @ abi.s2, k @ abi.s3, nops @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64), align 16
			st = a0
			ins = a1
			t0:32 = mem8[ins + x86_enc.XI_LOCK]
			if t0 ~= 0 then
				goto .no
			end
			t0:32 = mem8[ins + x86_enc.XI_REP]
			if t0 ~= 0 then
				goto .no
			end
			nops:32 = mem8[ins + x86_enc.XI_NOPS]
			if nops >u 4 then
				goto .no
			end
			mn = mem64[ins + x86_enc.XI_MNEM]
			if mn == 0 then
				goto .no
			end
			t0 = mem8[mn]
			if t0 == 'j' then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_tiny_x64_ban_tbl
			invoke a64_enc.lookup_tbl
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, advise.m_ret
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_loop
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_push
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_pop
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_sys
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_int
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_iret
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_ud
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end

			k = 0
			while k <u nops do
				t0 = k
				t1 = x86_enc.XO_SIZE
				t0 *= t1
				t0 += x86_enc.XI_OPS
				t0 += ins
				mem64[stack + frame.op] = t0
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					t1 = smem8[t0 + x86_enc.XO_RCLS]
					if t1 == x86_enc.XR_RIP then
						goto .no
					end
					if t1 >=u x86_enc.XR_GP8 then
						if t1 <=u x86_enc.XR_GP64 then
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							if t1 == 4 then
								goto .no
							end
						end
					end
				elseif t1 == x86_enc.XOP_MEM then
					t1 = smem8[t0 + x86_enc.XO_RCLS]
					if t1 >=s 0 then
						goto .no
					end
					t1:32 = mem8[t0 + x86_enc.XO_RNUM]
					if t1 == x86_enc.XAM_REL then
						goto .no
					end
					t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
					if t1 == x86_enc.XR_RIP then
						goto .no
					end
					if t1 >=u x86_enc.XR_GP8 then
						if t1 <=u x86_enc.XR_GP64 then
							t1 = mem64[t0 + x86_enc.XO_BASE_NUM]
							if t1 == 4 then
								goto .no
							end
						end
					end
					t1:32 = mem8[t0 + x86_enc.XO_IDX_CLS]
					if t1 == x86_enc.XR_RIP then
						goto .no
					end
					if t1 >=u x86_enc.XR_GP8 then
						if t1 <=u x86_enc.XR_GP64 then
							t1:32 = mem8[t0 + x86_enc.XO_IDX_NUM]
							if t1 == 4 then
								goto .no
							end
						end
					end
					t1 = mem64[t0 + x86_enc.XO_DISP]
					if t1 ~= 0 then
						a0 = st
						a1 = t1
						a2 = 0
						invoke _tiny_eval_const
						if r1 == 0 then
							goto .no
						end
					end
				elseif t1 == x86_enc.XOP_IMM then
					t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
					if t1 == 0 then
						goto .no
					end
					a0 = st
					a1 = t1
					a2 = 0
					invoke _tiny_eval_const
					if r1 == 0 then
						goto .no
					end
				else
					goto .no
				end
				k += 1
			end
			r0 = 1
			goto .ret
			.no:
			r0 = 0
			.ret:
		end
		ret
	end

align 4
// tiny_a64_insn_ok(arg0=Stmt*, arg1=A64Insn*) -> ret0=1 iff straight-line reloc/stack/lr-free AArch64 leaf op
tiny_a64_insn_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ins @ abi.s1, mn @ abi.s2, k @ abi.s3, nops @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = a0
			ins = a1
			nops = mem64[ins + a64_enc.AI_NOPS]
			if nops >u 5 then
				goto .no
			end
			mn = mem64[ins + a64_enc.AI_MNEM]
			if mn == 0 then
				goto .no
			end
			// Reject b-family branches (b, b.<cc>, bl, blr, br, blra*, bra*, brk) while allowing bic/bfi/bfm/bsl/bics
			t0 = mem8[mn]
			if t0 == 'b' then
				t1 = mem8[mn + 1]
				if t1 == 0 then
					goto .no
				end
				if t1 == '.' then
					goto .no
				end
				if t1 == 'l' then
					goto .no
				end
				if t1 == 'r' then
					goto .no
				end
			end
			a0 = mn
			addr.near @a1, core_opt.opt_tiny_a64_ban_tbl
			invoke a64_enc.lookup_tbl
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, advise.m_ret
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_dcps
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_eret
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_pac
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_aut
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, core_opt.opt_s_xpac
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			// Reject PC-relative literal loads/prefetches (ldr/ldrsw/prfm/prfum with op1 == AOP_IMM)
			if nops >=u 2 then
				t0 = ins
				t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_IMM then
					a0 = mn
					addr.near @a1, core_opt.opt_tiny_a64_lit_tbl
					invoke a64_enc.lookup_tbl
					if r0 ~= 0 then
						goto .no
					end
				end
			end

			k = 0
			while k <u nops do
				t0 = k
				t1 = a64_enc.AO_SIZE
				t0 *= t1
				t0 += a64_enc.AI_OPS
				t0 += ins
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_REG then
					t1:32 = mem16[t0 + a64_enc.AO_A]
					if t1 == a64_enc.RCLS_SP then
						goto .no
					end
					if t1 == a64_enc.RCLS_WSP then
						goto .no
					end
					if t1 == a64_enc.RCLS_X then
						t1 = mem64[t0 + a64_enc.AO_B]
						if t1 == 30 then
							goto .no
						end
					elseif t1 == a64_enc.RCLS_W then
						t1 = mem64[t0 + a64_enc.AO_B]
						if t1 == 30 then
							goto .no
						end
					end
				elseif t1 == a64_enc.AOP_MEM then
					t1:32 = mem16[t0 + a64_enc.AO_A]
					if t1 == a64_enc.AMEM_POST_REG then
						goto .no
					end
					// Reject base x30 (lr) and 31 (sp/xzr)
					a0 = mem64[t0 + a64_enc.AO_B]
					if a0 >=u 30 then
						goto .no
					end
					if t1 == a64_enc.AMEM_REG then
						a0:32 = mem8[t0 + a64_enc.AO_D]
						if a0 >=u 30 then
							goto .no
						end
						// Validate optional shift/extend Expr* in AO_G
						a1 = mem64[t0 + a64_enc.AO_G]
						if a1 ~= 0 then
							a0 = st
							a2 = 0
							invoke _tiny_eval_const
							if r1 == 0 then
								goto .no
							end
						end
					else
						a1 = mem64[t0 + a64_enc.AO_E]
						if a1 ~= 0 then
							a0 = st
							a2 = 0
							invoke _tiny_eval_const
							if r1 == 0 then
								goto .no
							end
						end
					end
				elseif t1 == a64_enc.AOP_IMM then
					a1 = mem64[t0 + a64_enc.AO_E]
					if a1 == 0 then
						goto .no
					end
					a0 = st
					a2 = 0
					invoke _tiny_eval_const
					if r1 == 0 then
						goto .no
					end
				elseif t1 == a64_enc.AOP_MOD then
					a1 = mem64[t0 + a64_enc.AO_B]
					if a1 ~= 0 then
						a0 = st
						a2 = 0
						invoke _tiny_eval_const
						if r1 == 0 then
							goto .no
						end
					end
				elseif t1 == a64_enc.AOP_COND then
				elseif t1 == a64_enc.AOP_FIMM then
				elseif t1 == a64_enc.AOP_BARRIER then
				elseif t1 == a64_enc.AOP_VLIST then
				else
					goto .no
				end
				k += 1
			end
			r0 = 1
			goto .ret
			.no:
			r0 = 0
			.ret:
		end
		ret
	end

align 4
// _tiny_call_target_sym(arg0=Stmt*) -> ret0=resolved SYM_LABEL sym_idx or -1
_tiny_call_target_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ins @ abi.s1, ex @ abi.s2, sid @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st = a0
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .no
			end
			t0 = mem64[st + sapphire.SN_MECH_CALL]
			if t0 ~= 0 then
				goto .no
			end
			ins = mem64[st + sapphire.SN_ARG1]
			if ins == 0 then
				goto .no
			end
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = mem64[ins + a64_enc.AI_NOPS]
				if t1 ~= 1 then
					goto .no
				end
				a0 = mem64[ins + a64_enc.AI_MNEM]
				addr.near @a1, advise.m_bl
				invoke sys.streq
				if r0 == 0 then
					goto .no
				end
				t0 = ins
				t0 += a64_enc.AI_OPS
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_IMM then
					goto .no
				end
				ex = mem64[t0 + a64_enc.AO_E]
			else
				t1:32 = mem8[ins + x86_enc.XI_LOCK]
				if t1 ~= 0 then
					goto .no
				end
				t1:32 = mem8[ins + x86_enc.XI_REP]
				if t1 ~= 0 then
					goto .no
				end
				t1:32 = mem8[ins + x86_enc.XI_NOPS]
				if t1 ~= 1 then
					goto .no
				end
				a0 = mem64[ins + x86_enc.XI_MNEM]
				addr.near @a1, advise.xm_call
				invoke sys.streq
				if r0 == 0 then
					goto .no
				end
				t0 = ins
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .no
				end
				ex = mem64[t0 + x86_enc.XO_BASE_CLS]
			end
			if ex == 0 then
				goto .no
			end
			a0 = st
			a1 = ex
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .no
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .no
			end
			sid = r0
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_LABEL then
				goto .no
			end
			r0 = sid
			goto .ret
			.no:
			r0 = -1
			.ret:
		end
		ret
	end

align 4
// _tiny_callee_body(arg0=AdviseCtx*, arg1=sym_idx) -> ret0=payload_count (0 if ineligible), ret1=label_idx
_tiny_callee_body:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, j @ abi.s1, old_len @ abi.s2, cnt @ abi.s3, st @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lbl_idx: u64, ins: u64), align 16
			ctx = a0
			t0 = mem64[ctx + advise.AC_SYM2STMT]
			if t0 == 0 then
				goto .no
			end
			j = mem64[t0 + a1 * 8]
			old_len = mem64[state + sapphire.ST_STMT_LEN]
			if j <s 0 then
				goto .no
			end
			if j >=s old_len then
				goto .no
			end
			mem64[stack + frame.lbl_idx] = j
			cnt = a1
			a0 = j
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_LABEL then
				goto .no
			end
			t0 = mem64[r0 + sapphire.SN_ARG1]
			if t0 ~= cnt then
				goto .no
			end

			cnt = 0
			j += 1
			while j <s old_len do
				a0 = j
				invoke core.stmt_ptr
				st = r0
				t0:32 = mem32[st + sapphire.SN_KIND]
				if t0 == sapphire.STMT_ANCHOR then
					goto .skip
				end
				if t0 == sapphire.STMT_ALIGN then
					t1 = mem64[st + sapphire.SN_ARG2]
					if t1 ~= sapphire.ALIGN_FILL_NOP then
						goto .no
					end
					goto .skip
				end
				if t0 == sapphire.STMT_LABEL then
					a0 = mem64[st + sapphire.SN_ARG1]
					if a0 <s 0 then
						goto .no
					end
					invoke core.sym_ptr
					t1 = mem64[r0 + sapphire.SM_KIND]
					if t1 == sapphire.SYM_LABEL then
						goto .no
					end
					goto .skip
				end
				if t0 ~= sapphire.STMT_INSN then
					goto .no
				end
				t0:32 = mem16[st + sapphire.SN_BITS]
				if t0 ~= 64 then
					goto .no
				end
				t0 = mem64[st + sapphire.SN_MECH_CALL]
				if t0 ~= 0 then
					goto .no
				end
				t0 = smem32[st + sapphire.SN_FRAME_ID]
				if t0 ~= 0 then
					goto .no
				end
				t0 = mem64[st + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .no
				end
				mem64[stack + frame.ins] = t0

				// Check for exact 0-operand `ret` terminator
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 == 0 then
						a0 = mem64[t0 + a64_enc.AI_MNEM]
						addr.near @a1, advise.m_ret
						invoke sys.streq
						if r0 ~= 0 then
							if cnt >=s 1 then
								r0 = cnt
								r1 = mem64[stack + frame.lbl_idx]
								goto .ret
							end
							goto .no
						end
					end
				else
					t1:32 = mem8[t0 + x86_enc.XI_NOPS]
					if t1 == 0 then
						t1:32 = mem8[t0 + x86_enc.XI_LOCK]
						if t1 == 0 then
							t1:32 = mem8[t0 + x86_enc.XI_REP]
							if t1 == 0 then
								a0 = mem64[t0 + x86_enc.XI_MNEM]
								addr.near @a1, advise.m_ret
								invoke sys.streq
								if r0 ~= 0 then
									if cnt >=s 1 then
										r0 = cnt
										r1 = mem64[stack + frame.lbl_idx]
										goto .ret
									end
									goto .no
								end
							end
						end
					end
				end

				if cnt >=s core_opt.OPT_TINY_INLINE_MAX_INSNS then
					goto .no
				end
				a0 = st
				a1 = mem64[stack + frame.ins]
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					invoke tiny_a64_insn_ok
				else
					invoke tiny_x64_insn_ok
				end
				if r0 == 0 then
					goto .no
				end
				cnt += 1
				.skip:
				j += 1
			end
			.no:
			r0 = 0
			r1 = -1
			.ret:
		end
		ret
	end

align 4
// _inline_remap_asserts(arg0=arr, arg1=len, arg2=old_to_new, arg3=old_len) -> ret0=len
// Remaps assertion statement boundaries across 1-to-N statement expansion (old_to_new[0..old_len]).
_inline_remap_asserts:
	do
		let arr @ abi.arg0, len @ abi.arg1, o2n @ abi.arg2, old_len @ abi.arg3
		let src_p @ abi.t0, val @ abi.t1, res @ abi.ret0
		let idx @ abi.s0
		assert_distinct res, len
		frame save abi.s0
			idx = 0
			while idx <s len do
				src_p = idx
				src_p <<= 6             // AS_SIZE == 64
				src_p += arr
				val = mem64[src_p + sapphire.AS_STMT]
				if val >=s 0 then
					if val >s old_len then
						val = old_len
					end
					val = mem64[o2n + val * 8]
					mem64[src_p + sapphire.AS_STMT] = val
				end
				idx += 1
			end
			res = len
		end
		ret
	end

align 4
// _inline_remap_marms(arg0=arr, arg1=len, arg2=old_to_new, arg3=old_len) -> ret0=new_len
// Remaps match-arm statement ranges across statement expansion (old_to_new[0..old_len]).
_inline_remap_marms:
	do
		let arr @ abi.arg0, len @ abi.arg1, o2n @ abi.arg2, old_len @ abi.arg3
		let idx @ abi.arg4, dst @ abi.arg5
		let src_p @ abi.t0, val @ abi.t1
		let res @ abi.ret0
		let dst_p @ abi.s0, off @ abi.s1
		assert_distinct res, dst
		frame save abi.s0, abi.s1
			idx = 0
			dst = 0
			while idx <s len do
				src_p = idx
				src_p <<= 6
				src_p += arr
				off = 0
				val = mem64[src_p + sapphire.MAM_CMP_START]
				if val <s old_len then
					val = mem64[o2n + val * 8]
					if val >=s 0 then
						mem64[src_p + sapphire.MAM_CMP_START] = val
						val = mem64[src_p + sapphire.MAM_BODY_START]
						if val <s old_len then
							val = mem64[o2n + val * 8]
							if val >=s 0 then
								mem64[src_p + sapphire.MAM_BODY_START] = val
								val = mem64[src_p + sapphire.MAM_BODY_END]
								if val <=s old_len then
									val = mem64[o2n + val * 8]
									if val >=s 0 then
										mem64[src_p + sapphire.MAM_BODY_END] = val
										off = 1
											val = mem64[src_p + sapphire.MAM_HAS_EXIT]
											if val ~= 0 then
												val = mem64[src_p + sapphire.MAM_EXIT_IDX]
												if val <s old_len then
													val = mem64[o2n + val * 8]
													if val >=s 0 then
														mem64[src_p + sapphire.MAM_EXIT_IDX] = val
													else
														val = 0
														mem64[src_p + sapphire.MAM_HAS_EXIT] = val
													end
											else
												val = 0
												mem64[src_p + sapphire.MAM_HAS_EXIT] = val
											end
										end
									end
								end
							end
						end
					end
				end
				if off ~= 0 then
					if dst ~= idx then
						dst_p = dst
						dst_p <<= 6
						dst_p += arr
						off = 0
						while off <s 64 do
							val = mem64[src_p + off]
							mem64[dst_p + off] = val
							off += 8
						end
					end
					dst += 1
				end
				idx += 1
			end
			res = dst
		end
		ret
	end

align 4
// _tiny_materialize_exprs(arg0=src_Stmt*, arg1=cloned_Insn*)
// Replaces non-EXPR_INT constant Expr* operands with module-independent EXPR_INT nodes
// evaluated in the callee's SN_MOD/SN_SCOPE so post-inline peepholes can fold across modules.
_tiny_materialize_exprs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ins @ abi.s1, k @ abi.s2, nops @ abi.s3, op @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ev_hi: u64), align 16
			st = a0
			ins = a1
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				nops = mem64[ins + a64_enc.AI_NOPS]
				k = 0
				while k <u nops do
					op = k
					t1 = a64_enc.AO_SIZE
					op *= t1
					op += a64_enc.AI_OPS
					op += ins
					t0:32 = mem16[op + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_IMM then
						a1 = mem64[op + a64_enc.AO_E]
						if a1 ~= 0 then
							t1:32 = mem32[a1 + sapphire.EX_KIND]
							if t1 ~= sapphire.EXPR_INT then
								a0 = st
								addr_stack @a2, frame.ev_hi
								invoke _tiny_eval_const
								if r1 ~= 0 then
									a0 := r0
									a1 = mem64[stack + frame.ev_hi]
									a2 = mem64[st + sapphire.SN_LINE]
									a3 = mem64[st + sapphire.SN_FILE]
									invoke expr.make_int
									mem64[op + a64_enc.AO_E] = r0
								end
							end
						end
					elseif t0 == a64_enc.AOP_MEM then
						t1:32 = mem16[op + a64_enc.AO_A]
						if t1 == a64_enc.AMEM_REG then
							a1 = mem64[op + a64_enc.AO_G]
							if a1 ~= 0 then
								t1:32 = mem32[a1 + sapphire.EX_KIND]
								if t1 ~= sapphire.EXPR_INT then
									a0 = st
									addr_stack @a2, frame.ev_hi
									invoke _tiny_eval_const
									if r1 ~= 0 then
										a0 := r0
										a1 = mem64[stack + frame.ev_hi]
										a2 = mem64[st + sapphire.SN_LINE]
										a3 = mem64[st + sapphire.SN_FILE]
										invoke expr.make_int
										mem64[op + a64_enc.AO_G] = r0
									end
								end
							end
						elseif t1 ~= a64_enc.AMEM_POST_REG then
							a1 = mem64[op + a64_enc.AO_E]
							if a1 ~= 0 then
								t1:32 = mem32[a1 + sapphire.EX_KIND]
								if t1 ~= sapphire.EXPR_INT then
									a0 = st
									addr_stack @a2, frame.ev_hi
									invoke _tiny_eval_const
									if r1 ~= 0 then
										a0 := r0
										a1 = mem64[stack + frame.ev_hi]
										a2 = mem64[st + sapphire.SN_LINE]
										a3 = mem64[st + sapphire.SN_FILE]
										invoke expr.make_int
										mem64[op + a64_enc.AO_E] = r0
									end
								end
							end
						end
					elseif t0 == a64_enc.AOP_MOD then
						a1 = mem64[op + a64_enc.AO_B]
						if a1 ~= 0 then
							t1:32 = mem32[a1 + sapphire.EX_KIND]
							if t1 ~= sapphire.EXPR_INT then
								a0 = st
								addr_stack @a2, frame.ev_hi
								invoke _tiny_eval_const
								if r1 ~= 0 then
									a0 := r0
									a1 = mem64[stack + frame.ev_hi]
									a2 = mem64[st + sapphire.SN_LINE]
									a3 = mem64[st + sapphire.SN_FILE]
									invoke expr.make_int
									mem64[op + a64_enc.AO_B] = r0
								end
							end
						end
					end
					k += 1
				end
			else
				nops:32 = mem8[ins + x86_enc.XI_NOPS]
				k = 0
				while k <u nops do
					op = k
					t1 = x86_enc.XO_SIZE
					op *= t1
					op += x86_enc.XI_OPS
					op += ins
					t0:32 = mem8[op + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_IMM then
						a1 = mem64[op + x86_enc.XO_BASE_CLS]
						if a1 ~= 0 then
							t1:32 = mem32[a1 + sapphire.EX_KIND]
							if t1 ~= sapphire.EXPR_INT then
								a0 = st
								addr_stack @a2, frame.ev_hi
								invoke _tiny_eval_const
								if r1 ~= 0 then
									a0 := r0
									a1 = mem64[stack + frame.ev_hi]
									a2 = mem64[st + sapphire.SN_LINE]
									a3 = mem64[st + sapphire.SN_FILE]
									invoke expr.make_int
									mem64[op + x86_enc.XO_BASE_CLS] = r0
								end
							end
						end
					elseif t0 == x86_enc.XOP_MEM then
						a1 = mem64[op + x86_enc.XO_DISP]
						if a1 ~= 0 then
							t1:32 = mem32[a1 + sapphire.EX_KIND]
							if t1 ~= sapphire.EXPR_INT then
								a0 = st
								addr_stack @a2, frame.ev_hi
								invoke _tiny_eval_const
								if r1 ~= 0 then
									a0 := r0
									a1 = mem64[stack + frame.ev_hi]
									a2 = mem64[st + sapphire.SN_LINE]
									a3 = mem64[st + sapphire.SN_FILE]
									invoke expr.make_int
									mem64[op + x86_enc.XO_DISP] = r0
								end
							end
						end
					end
					k += 1
				end
			end
		end
		ret
	end

align 4
// inline_tiny_callees(arg0=AdviseCtx*) -> ret0=number of call sites inlined
// Count direct calls, then rebuild ST_STMTS (or active object-mode RG_STMTS) with metadata remapping.
inline_tiny_callees:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, old_stmts @ abi.s1, old_len @ abi.s2, idx @ abi.s3, dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2n: u64, call_lbl: u64, call_cnt: u64, callee_cnt: u64, callee_lbl: u64, new_buf: u64, new_len: u64, new_capacity: u64, inlined: u64, reg_ptr: u64, src_st: u64, dst_st: u64, call_st: u64, j: u64, cnt: u64, emitted: u64, ins_old: u64, cpy_b: u64), align 16
			ctx = a0
			old_stmts = mem64[state + sapphire.ST_STMTS]
			old_len = mem64[state + sapphire.ST_STMT_LEN]
			if old_len <=s 0 then
				r0 = 0
				goto .ret
			end
			t0 = mem64[ctx + advise.AC_SYM2STMT]
			if t0 == 0 then
				r0 = 0
				goto .ret
			end

			// Allocate old_to_new[0..old_len] and call_lbl[0..old_len-1]
			a0 = old_len
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.o2n] = r0
			a0 = old_len
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.call_lbl] = r0

			// sys.alloc zeroes all three tables. callee_cnt: 0 unseen, -1 ineligible, >0 payload.
			dst = mem64[state + sapphire.ST_SYM_LEN]
			dst <<= 3
			a0 = dst
			invoke sys.alloc
			mem64[stack + frame.call_cnt] = r0
			a0 = dst
			invoke sys.alloc
			mem64[stack + frame.callee_cnt] = r0
			a0 = dst
			invoke sys.alloc
			mem64[stack + frame.callee_lbl] = r0

			// Keep resolved symbols in call_lbl until pass 1 replaces them with label indices.
			dst = old_stmts
			idx = 0
			while idx <s old_len do
				a0 = dst
				invoke _tiny_call_target_sym
				t0 = mem64[stack + frame.call_lbl]
				mem64[t0 + idx * 8] = r0
				if r0 >=s 0 then
					t0 = mem64[stack + frame.call_cnt]
					t1 = mem64[t0 + r0 * 8]
					t1 += 1
					mem64[t0 + r0 * 8] = t1
				end
				dst += sapphire.SN_SIZE
				idx += 1
			end

			// Pass 1: identify eligible call sites & compute old_to_new mapping
			dst = 0
			t0 = 0
			mem64[stack + frame.inlined] = t0
			idx = 0
			while idx <s old_len do
				t0 = mem64[stack + frame.o2n]
				mem64[t0 + idx * 8] = dst
				t0 = mem64[stack + frame.call_lbl]
				t1 = mem64[t0 + idx * 8]
				if t1 <s 0 then
					goto .keep
				end
				t0 = mem64[stack + frame.callee_cnt]
				r0 = mem64[t0 + t1 * 8]
				if r0 == 0 then
					a1 = t1
					a0 = ctx
					invoke _tiny_callee_body
					t0 = mem64[stack + frame.call_lbl]
					t1 = mem64[t0 + idx * 8]
					if r0 == 0 then
						r0 = -1
					end
					t0 = mem64[stack + frame.callee_cnt]
					mem64[t0 + t1 * 8] = r0
					t0 = mem64[stack + frame.callee_lbl]
					mem64[t0 + t1 * 8] = r1
				end
				if r0 <s 0 then
					goto .reject
				end
				if r0 >s 3 then
					t0 = mem64[stack + frame.call_cnt]
					t0 = mem64[t0 + t1 * 8]
					if t0 >s 6 then
						a0 = sapphire.OS_INLINE_REJ_SIZE
						a1 = 1
						invoke core_opt.stats_add
						goto .reject
					end
				end
				t0 = mem64[stack + frame.callee_lbl]
				t1 = mem64[t0 + t1 * 8]
				t0 = mem64[stack + frame.call_lbl]
				mem64[t0 + idx * 8] = t1
				dst += r0
				t0 = mem64[stack + frame.inlined]
				t0 += 1
				mem64[stack + frame.inlined] = t0
				goto .p1_nx
				.reject:
				t0 = mem64[stack + frame.call_lbl]
				t1 = -1
				mem64[t0 + idx * 8] = t1
				.keep:
				dst += 1
				.p1_nx:
				idx += 1
			end
			t0 = mem64[stack + frame.o2n]
			mem64[t0 + old_len * 8] = dst

			t0 = mem64[stack + frame.inlined]
			if t0 == 0 then
				r0 = 0
				goto .ret
			end
			mem64[stack + frame.new_len] = dst

			// Locate matching RegRec in object mode (FMT_OBJECT)
			t0 = 0
			mem64[stack + frame.reg_ptr] = t0
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 == sapphire.FMT_OBJECT then
				idx = 0
				dst = mem64[state + sapphire.ST_REG_LEN]
				while idx <s dst do
					a0 = idx
					invoke core.reg_ptr
					t0 = mem64[r0 + sapphire.RG_STMTS]
					if t0 == old_stmts then
						mem64[stack + frame.reg_ptr] = r0
						goto .rp_done
					end
					idx += 1
				end
				.rp_done:
			end

			a0 = 0
			a1 = 0
			a2 = sapphire.SN_SIZE
			a3 = mem64[stack + frame.new_len]
			invoke storage.grow_array
			mem64[stack + frame.new_buf] = r0
			mem64[stack + frame.new_capacity] = r1

			// Pass 2: materialize non-inlined statements and deep-cloned callee bodies
			dst = 0
			idx = 0
			while idx <s old_len do
				t0 = sapphire.SN_SIZE
				t1 = idx
				t1 *= t0
				t1 += old_stmts
				mem64[stack + frame.call_st] = t1

				t0 = mem64[stack + frame.call_lbl]
				t1 = mem64[t0 + idx * 8]
				if t1 <s 0 then
					// Copy statement verbatim
					t0 = sapphire.SN_SIZE
					a0 = dst
					a0 *= t0
					t1 = mem64[stack + frame.new_buf]
					a0 += t1
					mem64[stack + frame.dst_st] = a0
					a1 = mem64[stack + frame.call_st]
					t0 = 0
					while t0 <s sapphire.SN_SIZE do
						t1 = mem64[a1 + t0]
						mem64[a0 + t0] = t1
						t0 += 8
					end
					// Update STMT_ANCHOR symbol address-def index
					t0:32 = mem32[a0 + sapphire.SN_KIND]
					if t0 == sapphire.STMT_ANCHOR then
						a0 = mem64[a0 + sapphire.SN_ARG1]
						if a0 >=s 0 then
							invoke core.sym_ptr
							mem64[r0 + sapphire.SM_ADDR_DEF] = dst
						end
					end
					dst += 1
				else
					// Clone callee payload instructions starting at lbl_idx + 1
					t1 += 1
					mem64[stack + frame.j] = t1
					t0 = mem64[stack + frame.o2n]
					a0 = idx
					a0 += 1
					t1 = mem64[t0 + a0 * 8]
					a0 = mem64[t0 + idx * 8]
					t1 -= a0
					mem64[stack + frame.cnt] = t1
					t0 = 0
					mem64[stack + frame.emitted] = t0
					.clone_lp:
					t0 = mem64[stack + frame.emitted]
					t1 = mem64[stack + frame.cnt]
					if t0 >=s t1 then
						goto .clone_done
					end
					t0 = sapphire.SN_SIZE
					t1 = mem64[stack + frame.j]
					t1 *= t0
					t1 += old_stmts
					mem64[stack + frame.src_st] = t1
					t0:32 = mem32[t1 + sapphire.SN_KIND]
					if t0 == sapphire.STMT_INSN then
						t0 = sapphire.SN_SIZE
						a0 = dst
						a0 *= t0
						t1 = mem64[stack + frame.new_buf]
						a0 += t1
						mem64[stack + frame.dst_st] = a0
						a1 = mem64[stack + frame.src_st]
						t0 = 0
						while t0 <s sapphire.SN_SIZE do
							t1 = mem64[a1 + t0]
							mem64[a0 + t0] = t1
							t0 += 8
						end
						// Deep-copy X86Insn or A64Insn
						t0 = mem64[a1 + sapphire.SN_ARG1]
						mem64[stack + frame.ins_old] = t0
						t1 = mem64[state + sapphire.ST_ARCH]
						if t1 == sapphire.ARCH_AARCH64 then
							a0 = mem64[t0 + a64_enc.AI_NOPS]
							t1 = a64_enc.AO_SIZE
							a0 *= t1
							a0 += a64_enc.AI_OPS
						else
							a0:32 = mem8[t0 + x86_enc.XI_NOPS]
							t1 = x86_enc.XO_SIZE
							a0 *= t1
							a0 += x86_enc.XI_OPS
						end
						mem64[stack + frame.cpy_b] = a0
						invoke sys.alloc
						a2 = r0
						a0 = mem64[stack + frame.ins_old]
						a1 = mem64[stack + frame.cpy_b]
						t0 = 0
						while t0 <u a1 do
							t1 = mem64[a0 + t0]
							mem64[a2 + t0] = t1
							t0 += 8
						end
						a0 = mem64[stack + frame.dst_st]
						a1 = mem64[stack + frame.call_st]
						mem64[a0 + sapphire.SN_ARG1] = a2
						// Inherit caller SNF_RDX_SCOPE so --opt max inlining does not break CFG scope continuity.
						t0 = mem64[a1 + sapphire.SN_FLAGS]
						t0 &= sapphire.SNF_RDX_SCOPE
						if t0 ~= 0 then
							t1 = mem64[a0 + sapphire.SN_FLAGS]
							t1 |= t0
							mem64[a0 + sapphire.SN_FLAGS] = t1
						end
						// Preserve raw (0) and native-arm (3) SN_SUGAR verbatim so post-inline peepholes
						// never mutate user-authored raw/native instructions; promote sugar 1/2 to caller sugar.
						t0:32 = mem16[a0 + sapphire.SN_SUGAR]
						if t0 == 1 then
							t1:32 = mem16[a1 + sapphire.SN_SUGAR]
							mem16[a0 + sapphire.SN_SUGAR] = t1:32
						elseif t0 == 2 then
							t1:32 = mem16[a1 + sapphire.SN_SUGAR]
							mem16[a0 + sapphire.SN_SUGAR] = t1:32
						end
						t0 = 0
						mem64[a0 + sapphire.SN_MECH_CALL] = t0
						mem64[a0 + sapphire.SN_OFFSET] = t0
						mem64[a0 + sapphire.SN_SIZE_B] = t0
						// Materialize callee constant Expr* into module-independent EXPR_INT nodes,
						// then attribute caller frame/provenance/module/scope so post-inline peepholes
						// and .defogger EXP_FRAME unwinding stay 100% consistent.
						t0 = smem32[a1 + sapphire.SN_FRAME_ID]
						mem32[a0 + sapphire.SN_FRAME_ID] = t0:32
						t0 = mem32[a1 + sapphire.SN_EXP_ID]
						mem32[a0 + sapphire.SN_EXP_ID] = t0:32
						t0 = mem64[a1 + sapphire.SN_FILE]
						mem64[a0 + sapphire.SN_FILE] = t0
						t0 = mem64[a1 + sapphire.SN_LINE]
						mem64[a0 + sapphire.SN_LINE] = t0
						t0 = mem64[a1 + sapphire.SN_SRC_REG]
						mem64[a0 + sapphire.SN_SRC_REG] = t0
						t0 = mem64[a1 + sapphire.SN_MOD]
						mem64[a0 + sapphire.SN_MOD] = t0
						t0 = mem64[a1 + sapphire.SN_SCOPE]
						mem64[a0 + sapphire.SN_SCOPE] = t0
						a0 = mem64[stack + frame.src_st]
						a1 = a2
						invoke _tiny_materialize_exprs

						dst += 1
						t0 = mem64[stack + frame.emitted]
						t0 += 1
						mem64[stack + frame.emitted] = t0
					end
					t0 = mem64[stack + frame.j]
					t0 += 1
					mem64[stack + frame.j] = t0
					goto .clone_lp
					.clone_done:
				end
				idx += 1
			end

			// Remap asserts, match cases, and match arms, then install new stream
			t0 = mem64[stack + frame.reg_ptr]
			if t0 == 0 then
				a0 = mem64[state + sapphire.ST_ASSERTS]
				a1 = mem64[state + sapphire.ST_ASSERT_LEN]
				a2 = mem64[stack + frame.o2n]
				a3 = old_len
				invoke _inline_remap_asserts
				mem64[state + sapphire.ST_ASSERT_LEN] = r0

				a0 = mem64[state + sapphire.ST_MCASES]
				a1 = mem64[state + sapphire.ST_MCASE_LEN]
				a2 = mem64[stack + frame.o2n]
				a3 = old_len
				invoke core_gc.remap_mcases
				mem64[state + sapphire.ST_MCASE_LEN] = r0

				a0 = mem64[state + sapphire.ST_MARMS]
				a1 = mem64[state + sapphire.ST_MARM_LEN]
				a2 = mem64[stack + frame.o2n]
				a3 = old_len
				invoke _inline_remap_marms
				mem64[state + sapphire.ST_MARM_LEN] = r0

				t0 = mem64[stack + frame.new_buf]
				t1 = mem64[stack + frame.new_len]
				mem64[state + sapphire.ST_STMTS] = t0
				mem64[state + sapphire.ST_STMT_LEN] = t1
				a1 = mem64[state + sapphire.ST_STMT_CAP]
				t1 = mem64[stack + frame.new_capacity]
				mem64[state + sapphire.ST_STMT_CAP] = t1
			else
				a0 = mem64[t0 + sapphire.RG_ASSERTS]
				a1 = mem64[t0 + sapphire.RG_ASRT_LEN]
				a2 = mem64[stack + frame.o2n]
				a3 = old_len
				invoke _inline_remap_asserts
				t0 = mem64[stack + frame.reg_ptr]
				mem64[t0 + sapphire.RG_ASRT_LEN] = r0

				a0 = mem64[t0 + sapphire.RG_MCASES]
				a1 = mem64[t0 + sapphire.RG_MCASE_LEN]
				a2 = mem64[stack + frame.o2n]
				a3 = old_len
				invoke core_gc.remap_mcases
				t0 = mem64[stack + frame.reg_ptr]
				mem64[t0 + sapphire.RG_MCASE_LEN] = r0

				a0 = mem64[t0 + sapphire.RG_MARMS]
				a1 = mem64[t0 + sapphire.RG_MARM_LEN]
				a2 = mem64[stack + frame.o2n]
				a3 = old_len
				invoke _inline_remap_marms
				t0 = mem64[stack + frame.reg_ptr]
				mem64[t0 + sapphire.RG_MARM_LEN] = r0

				t1 = mem64[stack + frame.new_buf]
				a0 = mem64[stack + frame.new_len]
				mem64[t0 + sapphire.RG_STMTS] = t1
				mem64[t0 + sapphire.RG_STMT_LEN] = a0
				a1 = mem64[t0 + sapphire.RG_STMT_CAP]
				a2 = mem64[stack + frame.new_capacity]
				mem64[t0 + sapphire.RG_STMT_CAP] = a2
				mem64[state + sapphire.ST_STMTS] = t1
				mem64[state + sapphire.ST_STMT_LEN] = a0
			end
			a0 = old_stmts
			a2 = sapphire.SN_SIZE
			invoke storage.release_array
			r0 = mem64[stack + frame.inlined]
			.ret:
		end
		ret
	end
