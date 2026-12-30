// ============================================================================
// Phase 2 (`--opt max`) Helpers & Microarchitectural Passes
// ============================================================================

contract a64_cond19_range_ok
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract x64_copy_op
	inputs    abi.arg0, abi.arg1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract x64_mems_equal
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract opt_thread_jumps
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract opt_invert_branch_over_jmp
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract opt_x64_max_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract opt_a64_max_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// a64_cond19_range_ok(arg0=AdviseCtx*, arg1=idx, arg2=tgt_expr) -> ret0=1 iff guaranteed inside +-1 MiB (19-bit condbr)
a64_cond19_range_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, lo @ abi.s1, hi @ abi.s2, tgt @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(icnt: u64), align 16
			ctx = a0
			lo = a1
			tgt = a2
			a0 = lo
			invoke core.stmt_ptr
			a0 := r0
			a1 = tgt
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				r0 = 0
				goto .ret
			end
			t0 = mem64[ctx + advise.AC_SYM2STMT]
			hi = mem64[t0 + r0 * 8]
			if hi <s 0 then
				r0 = 0
				goto .ret
			end
			if hi <s lo then
				t0 = lo
				lo = hi
				hi = t0
			end
			t0 = 0
			mem64[stack + frame.icnt] = t0
			cur = lo
			while cur <=s hi do
				a0 = cur
				invoke core.stmt_ptr
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 == sapphire.STMT_INSN then
					t1 = mem64[stack + frame.icnt]
					t1 += 1
					mem64[stack + frame.icnt] = t1
					movi @t0, core_opt.OPT_A64_COND19_MAX_INSNS
					if t1 >=s t0 then
						r0 = 0
						goto .ret
					end
				elseif t0 ~= 0 then
					if t0 ~= sapphire.STMT_ANCHOR then
						r0 = 0
						goto .ret
					end
				end
				cur += 1
			end
			r0 = 1
			.ret:
		end
		ret
	end

align 4
// x64_copy_op(arg0=dst_X86Op*, arg1=src_X86Op*)
x64_copy_op:
	do
		let dst @ abi.arg0, src @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		while t0 <u x86_enc.XO_SIZE do
			t1 = mem64[src + t0]
			mem64[dst + t0] = t1
			t0 += 8
		end
		ret
	end

align 4
// x64_mems_equal(arg0=st1, arg1=op1, arg2=st2, arg3=op2) -> ret0=1 iff structurally & displacement-identical XOP_MEM
x64_mems_equal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let stm1 @ abi.s0, op1 @ abi.s1, stm2 @ abi.s2, op2 @ abi.s3, disp1 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			stm1 = a0
			op1 = a1
			stm2 = a2
			op2 = a3
			t0:32 = mem8[op1 + x86_enc.XO_SZHINT]
			t1:32 = mem8[op2 + x86_enc.XO_SZHINT]
			if t0 ~= t1 then
				goto .no
			end
			t0 = smem8[op1 + x86_enc.XO_RCLS]
			t1 = smem8[op2 + x86_enc.XO_RCLS]
			if t0 ~= t1 then
				goto .no
			end
			t0:32 = mem8[op1 + x86_enc.XO_RNUM]
			t1:32 = mem8[op2 + x86_enc.XO_RNUM]
			if t0 ~= t1 then
				goto .no
			end
			if t0 == x86_enc.XAM_REL then
				goto .no                            // skip RIP-relative displacements
			end
			t0 = mem64[op1 + x86_enc.XO_BASE_CLS]
			t1 = mem64[op2 + x86_enc.XO_BASE_CLS]
			if t0 ~= t1 then
				goto .no
			end
			if t0 == x86_enc.XR_RIP then
				goto .no                            // skip explicit [rip + disp]
			end
			t0 = mem64[op1 + x86_enc.XO_BASE_NUM]
			t1 = mem64[op2 + x86_enc.XO_BASE_NUM]
			if t0 ~= t1 then
				goto .no
			end
			t0:32 = mem8[op1 + x86_enc.XO_IDX_CLS]
			t1:32 = mem8[op2 + x86_enc.XO_IDX_CLS]
			if t0 ~= t1 then
				goto .no
			end
			t0:32 = mem8[op1 + x86_enc.XO_IDX_NUM]
			t1:32 = mem8[op2 + x86_enc.XO_IDX_NUM]
			if t0 ~= t1 then
				goto .no
			end
			t0:32 = mem8[op1 + x86_enc.XO_SCALE]
			t1:32 = mem8[op2 + x86_enc.XO_SCALE]
			if t0 ~= t1 then
				goto .no
			end
			t0 = mem64[op1 + x86_enc.XO_DISP]
			if t0 == 0 then
				disp1 = 0
			else
				a0 = stm1
				a1 = t0
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .no
				end
				disp1 = r0
			end
			t0 = mem64[op2 + x86_enc.XO_DISP]
			if t0 == 0 then
				r0 = 0
			else
				a0 = stm2
				a1 = t0
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .no
				end
			end
			if disp1 ~= r0 then
				goto .no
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
// opt_thread_jumps(arg0=AdviseCtx*) -> ret0=changes
// Threads direct branches targeting a label whose first instruction is an unconditional jump
// directly to the final target (eliminates label->jmp trampolines; scope/cycle/range safe).
opt_thread_jumps:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, idx @ abi.s2, st @ abi.s3, chg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, t1_idx: u64, p_idx: u64, p_st: u64, tgt2_ex: u64, sym2: u64, new_ex: u64, br_op: u64, hop: u64, cur_t: u64, seen: u64[17]), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.slen] = t0
			chg = 0
			idx = 0

			.lp:
			t0 = mem64[stack + frame.slen]
			if idx >=s t0 then
				goto .done
			end
			a0 = idx
			invoke core.stmt_ptr
			st = r0
			a0 := r0
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .nx
			end
			t0 = idx
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_META]
			t1 &= advise.CFM_UNCOND | advise.CFM_COND
			if t1 == 0 then
				goto .nx
			end
			a1 = mem64[t0 + advise.CF_BRTGT]
			if a1 == 0 then
				goto .nx
			end
			a0 = st
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .nx
			end
			t0 = mem64[ctx + advise.AC_SYM2STMT]
			t0 = mem64[t0 + r0 * 8]
			if t0 <s 0 then
				goto .nx
			end
			mem64[stack + frame.t1_idx] = t0
			mem64[stack + frame.cur_t] = t0
			t0 = 1
			mem64[stack + frame.hop] = t0

			// Follow up to 16 jumps; the first trampoline plus 16 targets can include a terminal stmt.
			.walk:
			t0 = mem64[stack + frame.hop]
			if t0 >s 17 then
				goto .nx
			end
			t0 = mem64[stack + frame.cur_t]
			t1 = mem64[stack + frame.slen]
			while t0 <s t1 do
				a0 = t0
				invoke core.stmt_ptr
				a1:32 = mem32[r0 + sapphire.SN_KIND]
				if a1 ~= 0 then
					if a1 ~= sapphire.STMT_ANCHOR then
						mem64[stack + frame.p_idx] = t0
						mem64[stack + frame.p_st] = r0
						goto .found_p
					end
				end
				t0 += 1
				t1 = mem64[stack + frame.slen]
			end
			goto .terminal

			.found_p:
			t0 = mem64[stack + frame.p_idx]
			if t0 == idx then
				goto .nx
			end
			a0 = mem64[stack + frame.p_st]
			t1:32 = mem32[a0 + sapphire.SN_KIND]
			if t1 ~= sapphire.STMT_INSN then
				goto .terminal
			end
			t1 = mem64[stack + frame.hop]
			if t1 == 1 then
				t1:32 = mem16[a0 + sapphire.SN_BITS]
				if t1 ~= 64 then
					goto .nx
				end
			end
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_META]
			t1 &= advise.CFM_UNCOND
			if t1 == 0 then
				goto .terminal
			end

			// Track real trampoline statements, so aliases for the same instruction also detect cycles.
			addr_stack @t0, frame.seen
			a1 = 0
			t1 = mem64[stack + frame.hop]
			t1 -= 1
			a2 = mem64[stack + frame.p_idx]
			while a1 <s t1 do
				a0 = mem64[t0 + a1 * 8]
				if a0 == a2 then
					goto .nx
				end
				a1 += 1
			end
			mem64[t0 + t1 * 8] = a2

			// Read the live operand: earlier statements in this pass may already have been retargeted.
			a0 = mem64[stack + frame.p_st]
			t0 = mem64[a0 + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .nx
			end
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				t1 = mem64[t0 + a64_enc.AI_NOPS]
				if t1 ~= 1 then
					goto .nx
				end
				t0 += a64_enc.AI_OPS
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_IMM then
					goto .nx
				end
				a1 = mem64[t0 + a64_enc.AO_E]
			else
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 ~= 1 then
					goto .nx
				end
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .nx
				end
				a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
			end
			if a1 == 0 then
				goto .nx
			end
			mem64[stack + frame.tgt2_ex] = a1
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .nx
			end
			mem64[stack + frame.sym2] = r0
			t0 = mem64[ctx + advise.AC_SYM2STMT]
			t0 = mem64[t0 + r0 * 8]
			if t0 <s 0 then
				goto .nx
			end
			t1 = mem64[stack + frame.t1_idx]
			if t0 == t1 then
				goto .nx
			end
			if t0 == idx then
				goto .nx
			end
			t1 = mem64[stack + frame.p_idx]
			if t0 == t1 then
				goto .nx
			end
			mem64[stack + frame.cur_t] = t0
			a0 = mem64[stack + frame.sym2]
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_PRIVATE_LABEL then
				a0 = mem64[stack + frame.p_st]
				t0 = mem64[a0 + sapphire.SN_MOD]
				t1 = mem64[st + sapphire.SN_MOD]
				if t0 ~= t1 then
					goto .nx
				end
				t0 = mem64[a0 + sapphire.SN_SCOPE]
				t1 = mem64[st + sapphire.SN_SCOPE]
				if t0 ~= t1 then
					goto .nx
				end
			end
			t0 = mem64[stack + frame.hop]
			t0 += 1
			mem64[stack + frame.hop] = t0
			goto .walk

			.terminal:
			t0 = mem64[stack + frame.hop]
			if t0 == 1 then
				goto .nx
			end

			// Build the final replacement Expr*: private labels need the branch's line/file.
			a0 = mem64[stack + frame.sym2]
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 == sapphire.SYM_PRIVATE_LABEL then
				a0 = mem64[stack + frame.sym2]
				a1 = mem64[st + sapphire.SN_LINE]
				a2 = mem64[st + sapphire.SN_FILE]
				invoke expr.make_priv_sym
				mem64[stack + frame.new_ex] = r0
			else
				t0 = mem64[stack + frame.tgt2_ex]
				mem64[stack + frame.new_ex] = t0
			end

			// Patch target operand (with ISA branch range checks on AArch64)
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				t0 = mem64[st + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 ~= 1 then
					goto .nx
				end
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XO_BRHINT]
				if t1 ~= 0 then
					goto .nx
				end
				t1 = mem64[stack + frame.new_ex]
				mem64[t0 + x86_enc.XO_BASE_CLS] = t1
				chg += 1
				goto .nx
			end

			// AArch64: 1-op (`b`/`b.cc` -> o0), 2-op (`cbz`/`cbnz` -> o1), 3-op (`tbz`/`tbnz` -> o2)
			t0 = mem64[st + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .nx
			end
			t1 = mem64[t0 + a64_enc.AI_NOPS]
			if t1 == 1 then
				// Check b (uncond, +-128 MiB) vs b.cc (19-bit, +-1 MiB)
				t0 += a64_enc.AI_OPS
				mem64[stack + frame.br_op] = t0
				a0 = idx
				a1 = advise.CF_SIZE
				a0 *= a1
				a0 += cfg
				a1 = mem64[a0 + advise.CF_META]
				a1 &= advise.CFM_COND
				if a1 ~= 0 then
					a0 = ctx
					a1 = idx
					a2 = mem64[stack + frame.new_ex]
					invoke a64_cond19_range_ok
					if r0 == 0 then
						goto .nx
					end
				else
					// Unconditional b: +-128 MiB (+-33,554,431 insns) conservative statement-distance check
					t0 = mem64[stack + frame.cur_t]
					t0 -= idx
					if t0 <s 0 then
						t0 = -t0
					end
					movi @t1, 33554431
					if t0 >s t1 then
						goto .nx
					end
				end
			elseif t1 == 2 then
				t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				mem64[stack + frame.br_op] = t0
				a0 = ctx
				a1 = idx
				a2 = mem64[stack + frame.new_ex]
				invoke a64_cond19_range_ok
				if r0 == 0 then
					goto .nx
				end
			elseif t1 == 3 then
				t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				mem64[stack + frame.br_op] = t0
				a0 = ctx
				a1 = idx
				a2 = mem64[stack + frame.new_ex]
				invoke core_opt.a64_tbz_range_ok
				if r0 == 0 then
					goto .nx
				end
			else
				goto .nx
			end
			t0 = mem64[stack + frame.br_op]
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_IMM then
				goto .nx
			end
			t1 = mem64[stack + frame.new_ex]
			mem64[t0 + a64_enc.AO_E] = t1
			chg += 1

			.nx:
			idx += 1
			goto .lp

			.done:
			r0 = chg
		end
		ret
	end

align 4
// opt_invert_branch_over_jmp(arg0=AdviseCtx*) -> ret0=changes
// Inverts `jcc/b.cc/cbz/tbz .skip ; jmp/b .tgt ; .skip:` into `j!cc/b.!cc/cbnz/tbnz .tgt`
// whenever `.jmp` has no incoming branch edges (CF_INBR == 0) and range/scope checks pass.
opt_invert_branch_over_jmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, idx @ abi.s2, st @ abi.s3, chg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, jmp_idx: u64, jmp_st: u64, skip_idx: u64, after_idx: u64, tgt_ex: u64, tgt_sym: u64, new_ex: u64, inv_mn: u64, br_op: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.slen] = t0
			chg = 0
			idx = 0

			.lp:
			t0 = mem64[stack + frame.slen]
			if idx >=s t0 then
				goto .done
			end
			a0 = idx
			invoke core.stmt_ptr
			st = r0
			a0 := r0
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .nx
			end
			t0 = idx
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_META]
			t1 &= advise.CFM_COND
			if t1 == 0 then
				goto .nx
			end
			a1 = mem64[t0 + advise.CF_BRTGT]
			if a1 == 0 then
				goto .nx
			end
			// Resolve conditional branch's skip label
			a0 = st
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .nx
			end
			t0 = mem64[ctx + advise.AC_SYM2STMT]
			t0 = mem64[t0 + r0 * 8]
			if t0 <s 0 then
				goto .nx
			end
			mem64[stack + frame.skip_idx] = t0

			// Find immediately next non-anchor stmt after idx (mark_deleted sets STMT_ANCHOR)
			t0 = idx
			t0 += 1
			t1 = mem64[stack + frame.slen]
			while t0 <s t1 do
				a0 = t0
				invoke core.stmt_ptr
				a1:32 = mem32[r0 + sapphire.SN_KIND]
				if a1 ~= sapphire.STMT_ANCHOR then
					mem64[stack + frame.jmp_idx] = t0
					mem64[stack + frame.jmp_st] = r0
					goto .got_jmp
				end
				t0 += 1
				t1 = mem64[stack + frame.slen]
			end
			goto .nx

			.got_jmp:
			a0 = mem64[stack + frame.jmp_st]
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .nx
			end
			t0 = mem64[stack + frame.jmp_idx]
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_META]
			t1 &= advise.CFM_UNCOND
			if t1 == 0 then
				goto .nx
			end
			t1 = mem64[t0 + advise.CF_INBR]
			if t1 ~= 0 then
				goto .nx
			end
			a1 = mem64[t0 + advise.CF_BRTGT]
			if a1 == 0 then
				goto .nx
			end
			mem64[stack + frame.tgt_ex] = a1

			// Verify skip_idx > jmp_idx and lands on the first non-label/non-anchor stmt after jmp_idx!
			t0 = mem64[stack + frame.skip_idx]
			t1 = mem64[stack + frame.jmp_idx]
			if t0 <=s t1 then
				goto .nx
			end
			t0 = t1
			t0 += 1
			t1 = mem64[stack + frame.slen]
			while t0 <s t1 do
				a0 = t0
				invoke core.stmt_ptr
				a1:32 = mem32[r0 + sapphire.SN_KIND]
				if a1 ~= 0 then
					if a1 ~= sapphire.STMT_ANCHOR then
						goto .got_after
					end
				end
				t0 += 1
				t1 = mem64[stack + frame.slen]
			end
			goto .nx
			.got_after:
			mem64[stack + frame.after_idx] = t0

			// Advance skip_idx past labels/anchors and require == after_idx
			t0 = mem64[stack + frame.skip_idx]
			t1 = mem64[stack + frame.slen]
			while t0 <s t1 do
				a0 = t0
				invoke core.stmt_ptr
				a1:32 = mem32[r0 + sapphire.SN_KIND]
				if a1 ~= 0 then
					if a1 ~= sapphire.STMT_ANCHOR then
						goto .chk_skip
					end
				end
				t0 += 1
				t1 = mem64[stack + frame.slen]
			end
			goto .nx
			.chk_skip:
			t1 = mem64[stack + frame.after_idx]
			if t0 ~= t1 then
				goto .nx
			end

			// Resolve jmp target symbol & build safe replacement Expr*
			a0 = mem64[stack + frame.jmp_st]
			a1 = mem64[stack + frame.tgt_ex]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .nx
			end
			mem64[stack + frame.tgt_sym] = r0
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 == sapphire.SYM_PRIVATE_LABEL then
				a0 = mem64[stack + frame.tgt_sym]
				a1 = mem64[st + sapphire.SN_LINE]
				a2 = mem64[st + sapphire.SN_FILE]
				invoke expr.make_priv_sym
				mem64[stack + frame.new_ex] = r0
			else
				a0 = mem64[stack + frame.jmp_st]
				t0 = mem64[a0 + sapphire.SN_MOD]
				t1 = mem64[st + sapphire.SN_MOD]
				if t0 ~= t1 then
					goto .nx
				end
				t0 = mem64[a0 + sapphire.SN_SCOPE]
				t1 = mem64[st + sapphire.SN_SCOPE]
				if t0 ~= t1 then
					goto .nx
				end
				t0 = mem64[stack + frame.tgt_ex]
				mem64[stack + frame.new_ex] = t0
			end

			// Lookup inverted conditional mnemonic & patch target
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				t0 = mem64[st + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 ~= 1 then
					goto .nx
				end
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, core_opt.opt_x64_jcc_flip_tbl
				invoke a64_enc.lookup_tbl
				if r0 == 0 then
					goto .nx
				end
				addr.near @t1, core_opt.opt_x64_jcc_flip_tbl
				r1 += t1
				mem64[stack + frame.inv_mn] = r1
				t0 = mem64[st + sapphire.SN_ARG1]
				t1 = t0
				t1 += x86_enc.XI_OPS
				a0:32 = mem8[t1 + x86_enc.XO_KIND]
				if a0 ~= x86_enc.XOP_IMM then
					goto .nx
				end
				a0:32 = mem8[t1 + x86_enc.XO_BRHINT]
				if a0 ~= 0 then
					goto .nx
				end
				a0 = mem64[stack + frame.inv_mn]
				mem64[t0 + x86_enc.XI_MNEM] = a0
				a0 = mem64[stack + frame.new_ex]
				mem64[t1 + x86_enc.XO_BASE_CLS] = a0
				a0 = mem64[stack + frame.jmp_st]
				invoke core_opt.mark_deleted
				chg += 1
				goto .nx
			end

			// AArch64: b.<cc> (1-op), cbz/cbnz (2-op), tbz/tbnz (3-op)
			t0 = mem64[st + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .nx
			end
			a0 = mem64[t0 + a64_enc.AI_MNEM]
			addr.near @a1, core_opt.opt_a64_br_flip_tbl
			invoke a64_enc.lookup_tbl
			if r0 == 0 then
				goto .nx
			end
			addr.near @t1, core_opt.opt_a64_br_flip_tbl
			r1 += t1
			mem64[stack + frame.inv_mn] = r1
			t0 = mem64[st + sapphire.SN_ARG1]
			t1 = mem64[t0 + a64_enc.AI_NOPS]
			if t1 == 1 then
				t0 += a64_enc.AI_OPS
				mem64[stack + frame.br_op] = t0
				a0 = ctx
				a1 = idx
				a2 = mem64[stack + frame.new_ex]
				invoke a64_cond19_range_ok
				if r0 == 0 then
					goto .nx
				end
			elseif t1 == 2 then
				t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				mem64[stack + frame.br_op] = t0
				a0 = ctx
				a1 = idx
				a2 = mem64[stack + frame.new_ex]
				invoke a64_cond19_range_ok
				if r0 == 0 then
					goto .nx
				end
			elseif t1 == 3 then
				t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				mem64[stack + frame.br_op] = t0
				a0 = ctx
				a1 = idx
				a2 = mem64[stack + frame.new_ex]
				invoke core_opt.a64_tbz_range_ok
				if r0 == 0 then
					goto .nx
				end
			else
				goto .nx
			end
			t0 = mem64[stack + frame.br_op]
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_IMM then
				goto .nx
			end
			t1 = mem64[stack + frame.new_ex]
			mem64[t0 + a64_enc.AO_E] = t1
			t0 = mem64[st + sapphire.SN_ARG1]
			t1 = mem64[stack + frame.inv_mn]
			mem64[t0 + a64_enc.AI_MNEM] = t1
			a0 = mem64[stack + frame.jmp_st]
			invoke core_opt.mark_deleted
			chg += 1

			.nx:
			idx += 1
			goto .lp

			.done:
			r0 = chg
		end
		ret
	end

align 4
// opt_x64_max_pass(arg0=AdviseCtx*) -> ret0=changes
// x86-64 CISC folding (M1 load-cmp, M2 load-alu, M3 rmw, S9 load-test->cmp0, S10 mov-imm-alu, S11 shl+add->lea, S13-S17)
// and (`--opt max` only) M4 single-arm cmov
opt_x64_max_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, idx @ abi.s2, st @ abi.s3, ins @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, chg: u64, live_r: u64, live_f: u64, o0: u64, o1: u64, prev_st: u64, prev_ins: u64, prev_idx: u64, prev2_st: u64, prev2_ins: u64, mn: u64, rcls: u64, rnum: u64, sz: u64, dst_r: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.slen] = t0
			t0 = 0
			mem64[stack + frame.chg] = t0
			idx = 0

			.lp:
			t0 = mem64[stack + frame.slen]
			if idx >=s t0 then
				goto .done
			end
			a0 = idx
			invoke core.stmt_ptr
			st = r0
			a0 := r0
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .nx
			end
			ins = mem64[st + sapphire.SN_ARG1]
			if ins == 0 then
				goto .nx
			end
			t0:32 = mem8[ins + x86_enc.XI_LOCK]
			t1:32 = mem8[ins + x86_enc.XI_REP]
			t0 |= t1
			if t0 ~= 0 then
				goto .nx
			end
			t0:32 = mem8[ins + x86_enc.XI_NOPS]
			if t0 ~= 2 then
				goto .nx
			end

			t0 = idx
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_LIVE_F]
			t1 >>= 32
			mem64[stack + frame.live_f] = t1
			t1 = mem64[t0 + advise.CF_LIVE_R]
			t1 >>= 32
			mem64[stack + frame.live_r] = t1

			t0 = mem64[ins + x86_enc.XI_MNEM]
			mem64[stack + frame.mn] = t0
			t0 = ins
			t0 += x86_enc.XI_OPS
			mem64[stack + frame.o0] = t0
			t0 += x86_enc.XO_SIZE
			mem64[stack + frame.o1] = t0

			// ---- Rule S16: x64-lea-mem-fold (`lea t, [addr]; op ..., [t]` -> `op ..., [addr]`) ----
			a0 = mem64[stack + frame.o0]
			a1 = mem64[stack + frame.o1]
			t0:32 = mem8[a0 + x86_enc.XO_KIND]
			t1:32 = mem8[a1 + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_MEM then
				a2 = a0
				a3 = a1
				goto .s16_chk
			elseif t1 == x86_enc.XOP_MEM then
				a2 = a1
				a3 = a0
				.s16_chk:
				// Simple `[t]` only: base=GP64 (!= rsp), no index, disp==0, no seg override
				t0 = mem64[a2 + x86_enc.XO_BASE_CLS]
				if t0 == x86_enc.XR_GP64 then
					t0:32 = mem8[a2 + x86_enc.XO_IDX_CLS]
					t1 = mem64[a2 + x86_enc.XO_DISP]
					t0 |= t1
					if t0 == 0 then
						t0 = smem8[a2 + x86_enc.XO_RCLS]
						if t0 <s 0 then
							t0 = mem64[a2 + x86_enc.XO_BASE_NUM]
							if t0 <u 16 then
								if t0 ~= 4 then
									mem64[stack + frame.rnum] = t0          // t
									mem64[stack + frame.dst_r] = a2         // mem_op ptr
									mem64[stack + frame.rcls] = a3          // other_op ptr
									a0 = mem64[stack + frame.mn]
									addr.near @a1, core_opt.opt_x64_lea_fold_tbl
									invoke a64_enc.lookup_tbl
									if r0 ~= 0 then
										mem64[stack + frame.sz] = r1        // 2=pure load, 1=other
										a2 = mem64[stack + frame.dst_r]
										a3 = mem64[stack + frame.rcls]
										t0 = 0                              // pure_overwrite_t = 0
										t1 = mem64[stack + frame.sz]
										if t1 == 2 then
											t1 = mem64[stack + frame.o1]
											if a2 == t1 then
												t1:32 = mem8[a3 + x86_enc.XO_KIND]
												if t1 == x86_enc.XOP_REG then
													t1:32 = mem8[a3 + x86_enc.XO_RNUM]
													a0 = mem64[stack + frame.rnum]
													if t1 == a0 then
														t1 = smem8[a3 + x86_enc.XO_RCLS]
														if t1 == x86_enc.XR_GP64 then
															t0 = 1
														elseif t1 == x86_enc.XR_GP32 then
															t0 = 1
														end
													end
												end
											end
										end
										if t0 == 0 then
											t1 = mem64[stack + frame.rnum]
											addr.near @a0, advise.d_bit32_tbl
											a0:32 = mem32[a0 + t1 * 4]
											a1 = mem64[stack + frame.live_r]
											a1 &= a0
											if a1 ~= 0 then
												goto .s16_done
											end
											t0:32 = mem8[a3 + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0:32 = mem8[a3 + x86_enc.XO_RNUM]
												if a0 == t1 then
													goto .s16_done
												end
											elseif t0 == x86_enc.XOP_MEM then
												goto .s16_done
											end
										end
										a0 = ctx
										a1 = idx
										invoke core_opt.find_prev_opt_sugar
										if r0 >=s 0 then
											mem64[stack + frame.prev_st] = r1
											t0 = mem64[r1 + sapphire.SN_ARG1]
											if t0 ~= 0 then
												mem64[stack + frame.prev_ins] = t0
												t1:32 = mem8[t0 + x86_enc.XI_LOCK]
												a2:32 = mem8[t0 + x86_enc.XI_REP]
												t1 |= a2
												if t1 == 0 then
													t1:32 = mem8[t0 + x86_enc.XI_NOPS]
													if t1 == 2 then
														a0 = mem64[t0 + x86_enc.XI_MNEM]
														addr.near @a1, advise.xm_lea
														invoke sys.streq
														if r0 ~= 0 then
															t0 = mem64[stack + frame.prev_ins]
															t0 += x86_enc.XI_OPS
															t1:32 = mem8[t0 + x86_enc.XO_KIND]
															if t1 == x86_enc.XOP_REG then
																t1 = smem8[t0 + x86_enc.XO_RCLS]
																if t1 == x86_enc.XR_GP64 then
																	t1:32 = mem8[t0 + x86_enc.XO_RNUM]
																	a2 = mem64[stack + frame.rnum]
																	if t1 == a2 then
																		t0 += x86_enc.XO_SIZE   // prev.o1 = [addr]
																		t1:32 = mem8[t0 + x86_enc.XO_KIND]
																		if t1 == x86_enc.XOP_MEM then
																			t1 = smem8[t0 + x86_enc.XO_RCLS]
																			if t1 <s 0 then
																				t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
																				if t1 == x86_enc.XR_GP64 then
																					goto .s16_scope
																				elseif t1 == x86_enc.XR_RIP then
																					.s16_scope:
																					a2 = mem64[t0 + x86_enc.XO_DISP]
																					if a2 ~= 0 then
																						a3 = mem64[stack + frame.prev_st]
																						t1 = mem64[a3 + sapphire.SN_MOD]
																						a2 = mem64[st + sapphire.SN_MOD]
																						if t1 ~= a2 then
																							goto .s16_done
																						end
																						t1 = mem64[a3 + sapphire.SN_SCOPE]
																						a2 = mem64[st + sapphire.SN_SCOPE]
																						if t1 ~= a2 then
																							goto .s16_done
																						end
																					end
																					a0 = mem64[stack + frame.dst_r]
																					a2:32 = mem8[a0 + x86_enc.XO_SZHINT]
																					mem64[stack + frame.sz] = a2
																					a1 = t0
																					invoke x64_copy_op
																					a0 = mem64[stack + frame.dst_r]
																					a2 = mem64[stack + frame.sz]
																					mem8[a0 + x86_enc.XO_SZHINT] = a2:32
																					a0 = mem64[stack + frame.prev_st]
																					invoke core_opt.mark_deleted
																					t0 = mem64[stack + frame.chg]
																					t0 += 1
																					mem64[stack + frame.chg] = t0
																					goto .nx
																				end
																			end
																		end
																	end
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
			.s16_done:

			// ---- Rule M1 / S13 / S17c on cmp ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_cmp
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .try_imm_fold
				end
				t0 = smem8[a0 + x86_enc.XO_RCLS]
				if t0 == x86_enc.XR_GP64 then
					t1 = 8
				elseif t0 == x86_enc.XR_GP32 then
					t1 = 4
				else
					goto .try_imm_fold
				end
				mem64[stack + frame.rcls] = t0
				mem64[stack + frame.sz] = t1
				t0:32 = mem8[a0 + x86_enc.XO_RNUM]
				if t0 >=u 16 then
					goto .try_imm_fold
				end
				mem64[stack + frame.rnum] = t0
				// Rule S13b (even when r is LIVE!): `movzx r32, byte/word [mem]; cmp r64, imm31` -> `cmp r32, imm31`
				t1 = mem64[stack + frame.rcls]
				if t1 == x86_enc.XR_GP64 then
					t1:32 = mem8[a1 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_IMM then
						a0 = st
						a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
						invoke advise.eval_pure_i64
						if r1 ~= 0 then
							t1 = r0
							t1 >>= 31
							if t1 == 0 then
								a0 = ctx
								a1 = idx
								invoke core_opt.find_prev_opt_sugar
								if r0 >=s 0 then
									t0 = mem64[r1 + sapphire.SN_ARG1]
									if t0 ~= 0 then
										mem64[stack + frame.prev_st] = r1
										mem64[stack + frame.prev_ins] = t0
										t1:32 = mem8[t0 + x86_enc.XI_LOCK]
										a2:32 = mem8[t0 + x86_enc.XI_REP]
										t1 |= a2
										if t1 == 0 then
											t1:32 = mem8[t0 + x86_enc.XI_NOPS]
											if t1 == 2 then
												a0 = mem64[t0 + x86_enc.XI_MNEM]
												addr.near @a1, advise.xm_movzx
												invoke sys.streq
												if r0 ~= 0 then
													t0 = mem64[stack + frame.prev_ins]
													t0 += x86_enc.XI_OPS
													t1:32 = mem8[t0 + x86_enc.XO_KIND]
													if t1 == x86_enc.XOP_REG then
														t1 = smem8[t0 + x86_enc.XO_RCLS]
														if t1 == x86_enc.XR_GP32 then
															t1:32 = mem8[t0 + x86_enc.XO_RNUM]
															a2 = mem64[stack + frame.rnum]
															if t1 == a2 then
																t0 += x86_enc.XO_SIZE
																t1:32 = mem8[t0 + x86_enc.XO_KIND]
																if t1 == x86_enc.XOP_MEM then
																	t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
																	if t1 == 1 then
																		goto .s13b_ok
																	elseif t1 == 2 then
																		.s13b_ok:
																		a0 = mem64[stack + frame.o0]
																		t1 = x86_enc.XR_GP32
																		mem8[a0 + x86_enc.XO_RCLS] = t1:32
																		t0 = mem64[stack + frame.chg]
																		t0 += 1
																		mem64[stack + frame.chg] = t0
																		goto .nx
																	end
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
				// Reload o0, o1, rnum after S13b check
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				t0 = mem64[stack + frame.rnum]
				// r must be dead after cmp for M1 / S13a / S17c
				addr.near @t1, advise.d_bit32_tbl
				t1:32 = mem32[t1 + t0 * 4]
				a2 = mem64[stack + frame.live_r]
				a2 &= t1
				if a2 ~= 0 then
					goto .try_imm_fold
				end
				// Validate rhs: REG of same class (!= r) OR pure IMM fitting signed imm32
				t0:32 = mem8[a1 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t1 = smem8[a1 + x86_enc.XO_RCLS]
					a2 = mem64[stack + frame.rcls]
					if t1 ~= a2 then
						goto .try_imm_fold
					end
					t1:32 = mem8[a1 + x86_enc.XO_RNUM]
					a2 = mem64[stack + frame.rnum]
					if t1 == a2 then
						goto .try_imm_fold
					end
				elseif t0 == x86_enc.XOP_IMM then
					a0 = st
					a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .nx
					end
					mem64[stack + frame.dst_r] = r0
					a0 := r0
					a1 = mem64[stack + frame.sz]
					invoke core_opt.imm_fits_store_sz
					if r0 == 0 then
						goto .nx
					end
				else
					goto .nx
				end
				a0 = ctx
				a1 = idx
				invoke core_opt.find_prev_opt_sugar
				if r0 <s 0 then
					goto .nx
				end
				mem64[stack + frame.prev_st] = r1
				t0 = mem64[r1 + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .nx
				end
				mem64[stack + frame.prev_ins] = t0
				t1:32 = mem8[t0 + x86_enc.XI_LOCK]
				a2:32 = mem8[t0 + x86_enc.XI_REP]
				t1 |= a2
				if t1 ~= 0 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 ~= 2 then
					goto .nx
				end
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 == 0 then
					// Rule S13a: `movzx r32, byte/word [mem]; cmp r32/r64, imm` -> `cmp byte/word [mem], imm`
					// Sound iff only ZF/CF are live (SF/OF/PF/AF differ on signed >=0x80 bytes/words!)
					a1 = mem64[stack + frame.o1]
					t1:32 = mem8[a1 + x86_enc.XO_KIND]
					if t1 ~= x86_enc.XOP_IMM then
						goto .try_imm_fold
					end
					t1 = mem64[stack + frame.live_f]
					movi @a0, advise.XF_SF | advise.XF_OF | advise.XF_PF | advise.XF_AF
					t1 &= a0
					if t1 ~= 0 then
						goto .try_imm_fold
					end
					t0 = mem64[stack + frame.prev_ins]
					a0 = mem64[t0 + x86_enc.XI_MNEM]
					addr.near @a1, advise.xm_movzx
					invoke sys.streq
					if r0 == 0 then
						goto .try_imm_fold
					end
					t0 = mem64[stack + frame.prev_ins]
					t0 += x86_enc.XI_OPS
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 ~= x86_enc.XOP_REG then
						goto .try_imm_fold
					end
					t1 = smem8[t0 + x86_enc.XO_RCLS]
					if t1 ~= x86_enc.XR_GP32 then
						goto .try_imm_fold
					end
					t1:32 = mem8[t0 + x86_enc.XO_RNUM]
					a2 = mem64[stack + frame.rnum]
					if t1 ~= a2 then
						goto .try_imm_fold
					end
					t0 += x86_enc.XO_SIZE               // prev.o1 = byte/word [mem]
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 ~= x86_enc.XOP_MEM then
						goto .try_imm_fold
					end
					t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
					a2 = mem64[stack + frame.dst_r]     // pure imm value
					if t1 == 1 then
						if a2 >u 255 then
							goto .try_imm_fold
						end
					elseif t1 == 2 then
						movi @a0, 65535
						if a2 >u a0 then
							goto .try_imm_fold
						end
					else
						goto .try_imm_fold
					end
					a0 = mem64[stack + frame.o0]
					a1 = t0
					invoke x64_copy_op
					a0 = mem64[stack + frame.prev_st]
					invoke core_opt.mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
					goto .nx
				end
				t0 = mem64[stack + frame.prev_ins]
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .try_imm_fold
				end
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				a2 = mem64[stack + frame.rcls]
				if t1 ~= a2 then
					goto .try_imm_fold
				end
				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
				a2 = mem64[stack + frame.rnum]
				if t1 ~= a2 then
					goto .try_imm_fold
				end
				t0 += x86_enc.XO_SIZE               // prev.o1 = [mem] or reg s
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					// Rule S17c: `mov r, s; cmp r, rhs` (r dead, same class) -> `cmp s, rhs`
					t1 = smem8[t0 + x86_enc.XO_RCLS]
					a2 = mem64[stack + frame.rcls]
					if t1 ~= a2 then
						goto .try_imm_fold
					end
					t1:32 = mem8[t0 + x86_enc.XO_RNUM]
					if t1 == 4 then
						goto .try_imm_fold
					end
					a0 = mem64[stack + frame.o0]
					mem8[a0 + x86_enc.XO_RNUM] = t1:32
					a0 = mem64[stack + frame.prev_st]
					invoke core_opt.mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
					goto .nx
				end
				if t1 ~= x86_enc.XOP_MEM then
					goto .try_imm_fold
				end
				t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
				a2 = mem64[stack + frame.sz]
				if t1 ~= a2 then
					goto .try_imm_fold
				end
				a0 = mem64[stack + frame.o0]
				a1 = t0
				invoke x64_copy_op
				a0 = mem64[stack + frame.prev_st]
				invoke core_opt.mark_deleted
				t0 = mem64[stack + frame.chg]
				t0 += 1
				mem64[stack + frame.chg] = t0
				goto .nx
			end

			// ---- Rule S9 / S17d on test (`mov r, [mem]|s; test r, r`) ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.xm_test
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .nx
				end
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t0 = smem8[a0 + x86_enc.XO_RCLS]
				t1 = smem8[a1 + x86_enc.XO_RCLS]
				if t0 ~= t1 then
					goto .nx
				end
				if t0 == x86_enc.XR_GP64 then
					t1 = 8
				elseif t0 == x86_enc.XR_GP32 then
					t1 = 4
				else
					goto .nx
				end
				mem64[stack + frame.rcls] = t0
				mem64[stack + frame.sz] = t1
				t0:32 = mem8[a0 + x86_enc.XO_RNUM]
				t1:32 = mem8[a1 + x86_enc.XO_RNUM]
				if t0 ~= t1 then
					goto .nx
				end
				if t0 >=u 16 then
					goto .nx
				end
				if t0 == 4 then
					goto .nx
				end
				mem64[stack + frame.rnum] = t0
				// r must be dead after test
				addr.near @t1, advise.d_bit32_tbl
				t1:32 = mem32[t1 + t0 * 4]
				a2 = mem64[stack + frame.live_r]
				a2 &= t1
				if a2 ~= 0 then
					goto .nx
				end
				a0 = ctx
				a1 = idx
				invoke core_opt.find_prev_opt_sugar
				if r0 <s 0 then
					goto .nx
				end
				mem64[stack + frame.prev_st] = r1
				t0 = mem64[r1 + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .nx
				end
				mem64[stack + frame.prev_ins] = t0
				t1:32 = mem8[t0 + x86_enc.XI_LOCK]
				a2:32 = mem8[t0 + x86_enc.XI_REP]
				t1 |= a2
				if t1 ~= 0 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 ~= 2 then
					goto .nx
				end
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 == 0 then
					goto .nx
				end
				t0 = mem64[stack + frame.prev_ins]
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				a2 = mem64[stack + frame.rcls]
				if t1 ~= a2 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
				a2 = mem64[stack + frame.rnum]
				if t1 ~= a2 then
					goto .nx
				end
				t0 += x86_enc.XO_SIZE               // prev.o1 = [mem] or reg s
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					// Rule S17d: `mov r, s; test r, r` (r dead, same class) -> `test s, s`
					t1 = smem8[t0 + x86_enc.XO_RCLS]
					a2 = mem64[stack + frame.rcls]
					if t1 ~= a2 then
						goto .nx
					end
					t1:32 = mem8[t0 + x86_enc.XO_RNUM]
					if t1 == 4 then
						goto .nx
					end
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					mem8[a0 + x86_enc.XO_RNUM] = t1:32
					mem8[a1 + x86_enc.XO_RNUM] = t1:32
					a0 = mem64[stack + frame.prev_st]
					invoke core_opt.mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
					goto .nx
				end
				if t1 ~= x86_enc.XOP_MEM then
					goto .nx
				end
				// Rule S9 requires AF dead!
				t1 = mem64[stack + frame.live_f]
				t1 &= advise.XF_AF
				if t1 ~= 0 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
				a2 = mem64[stack + frame.sz]
				if t1 ~= a2 then
					goto .nx
				end
				a0 = mem64[stack + frame.o0]
				a1 = t0
				invoke x64_copy_op
				a0 = 0
				a1 = 0
				a2 = mem64[st + sapphire.SN_LINE]
				a3 = mem64[st + sapphire.SN_FILE]
				invoke expr.make_int
				addr.near @t0, advise.m_cmp
				mem64[ins + x86_enc.XI_MNEM] = t0
				a1 = mem64[stack + frame.o1]
				t0 = x86_enc.XOP_IMM
				mem8[a1 + x86_enc.XO_KIND] = t0:32
				t0 = 0
				mem8[a1 + x86_enc.XO_RCLS] = t0:32
				mem8[a1 + x86_enc.XO_RNUM] = t0:32
				mem64[a1 + x86_enc.XO_BASE_CLS] = r0
				a0 = mem64[stack + frame.prev_st]
				invoke core_opt.mark_deleted
				t0 = mem64[stack + frame.chg]
				t0 += 1
				mem64[stack + frame.chg] = t0
				goto .nx
			end

			// ---- Rules M3 & M4: `mov ...` (RMW fold & single-arm cmov) ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]

				// Rule M4 (--opt max only): x64-cmov-single (`jcc .skip; mov d64, s64; .skip:` -> `cmov<!cc> d64, s64`)
				// Rule S17a/b (all opt levels): `mov t, s|[mem]; mov dst, t` (t dead) -> `mov dst, s|[mem]`
				if t0 == x86_enc.XOP_REG then
					if t1 == x86_enc.XOP_REG then
						t0 = mem64[state + sapphire.ST_OPT_LEVEL]
						if t0 <u sapphire.OPT_LVL_MAX then
							goto .s17_mov_rr
						end
						a0 = sapphire.OPTSKIP_CMOV
						invoke core_opt.pass_enabled
						if r0 == 0 then
							goto .s17_mov_rr
						end
						a0 = mem64[stack + frame.o0]
						a1 = mem64[stack + frame.o1]
						t0 = smem8[a0 + x86_enc.XO_RCLS]
						if t0 ~= x86_enc.XR_GP64 then
							goto .s17_mov_rr
						end
						t0 = smem8[a1 + x86_enc.XO_RCLS]
						if t0 ~= x86_enc.XR_GP64 then
							goto .s17_mov_rr
						end
						t0:32 = mem8[a0 + x86_enc.XO_RNUM]
						t1:32 = mem8[a1 + x86_enc.XO_RNUM]
						if t0 == t1 then
							goto .nx
						end
						a0 = ctx
						a1 = idx
						invoke core_opt.find_prev_opt_sugar
						if r0 <s 0 then
							goto .nx
						end
						mem64[stack + frame.prev_st] = r1
						t0 = mem64[r1 + sapphire.SN_ARG1]
						if t0 == 0 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XI_NOPS]
						if t1 ~= 1 then
							goto .s17_mov_rr
						end
						mem64[stack + frame.prev_ins] = t0
						a0 = mem64[t0 + x86_enc.XI_MNEM]
						addr.near @a1, core_opt.opt_x64_jcc_inv_tbl
						invoke a64_enc.lookup_tbl
						if r0 == 0 then
							goto .s17_mov_rr
						end
						mem64[stack + frame.rcls] = r1  // offset from opt_x64_jcc_inv_tbl to cmov<!cc> cstr
						t0 = mem64[stack + frame.prev_ins]
						t0 += x86_enc.XI_OPS
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 ~= x86_enc.XOP_IMM then
							goto .s17_mov_rr
						end
						t1:32 = mem8[t0 + x86_enc.XO_BRHINT]
						if t1 ~= 0 then
							goto .s17_mov_rr
						end
						a0 = ctx
						a1 = idx
						a2 = mem64[t0 + x86_enc.XO_BASE_CLS]
						invoke core_opt.is_branch_to_next
						if r0 == 0 then
							goto .s17_mov_rr
						end
						addr.near @t0, core_opt.opt_x64_jcc_inv_tbl
						t1 = mem64[stack + frame.rcls]
						t0 += t1
						mem64[ins + x86_enc.XI_MNEM] = t0
						a0 = mem64[stack + frame.prev_st]
						invoke core_opt.mark_deleted
						a0 = sapphire.OS_CMOV
						a1 = 1
						invoke core_opt.stats_add
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
						goto .nx

						.s17_mov_rr:
						// Rule S17a/b: `mov t, s|[mem]; mov d, t` (t dead, d != t, same GP64/GP32 class) -> `mov d, s|[mem]`
						a0 = mem64[stack + frame.o0]
						a1 = mem64[stack + frame.o1]
						t0 = smem8[a0 + x86_enc.XO_RCLS]
						t1 = smem8[a1 + x86_enc.XO_RCLS]
						if t0 ~= t1 then
							goto .nx
						end
						if t0 == x86_enc.XR_GP64 then
							t1 = 8
						elseif t0 == x86_enc.XR_GP32 then
							t1 = 4
						else
							goto .nx
						end
						mem64[stack + frame.rcls] = t0
						mem64[stack + frame.sz] = t1
						t0:32 = mem8[a0 + x86_enc.XO_RNUM]
						t1:32 = mem8[a1 + x86_enc.XO_RNUM]
						if t0 == t1 then
							goto .nx
						end
						if t1 >=u 16 then
							goto .nx
						end
						if t1 == 4 then
							goto .nx
						end
						mem64[stack + frame.dst_r] = t0
						mem64[stack + frame.rnum] = t1
						addr.near @a2, advise.d_bit32_tbl
						a2:32 = mem32[a2 + t1 * 4]
						a3 = mem64[stack + frame.live_r]
						a3 &= a2
						if a3 ~= 0 then
							goto .nx
						end
						a0 = ctx
						a1 = idx
						invoke core_opt.find_prev_opt_sugar
						if r0 <s 0 then
							goto .nx
						end
						mem64[stack + frame.prev_st] = r1
						t0 = mem64[r1 + sapphire.SN_ARG1]
						if t0 == 0 then
							goto .nx
						end
						mem64[stack + frame.prev_ins] = t0
						t1:32 = mem8[t0 + x86_enc.XI_LOCK]
						a2:32 = mem8[t0 + x86_enc.XI_REP]
						t1 |= a2
						if t1 ~= 0 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XI_NOPS]
						if t1 ~= 2 then
							goto .nx
						end
						a0 = mem64[t0 + x86_enc.XI_MNEM]
						addr.near @a1, advise.m_mov
						invoke sys.streq
						if r0 == 0 then
							goto .nx
						end
						t0 = mem64[stack + frame.prev_ins]
						t0 += x86_enc.XI_OPS
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 ~= x86_enc.XOP_REG then
							goto .nx
						end
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						a2 = mem64[stack + frame.rcls]
						if t1 ~= a2 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XO_RNUM]
						a2 = mem64[stack + frame.rnum]
						if t1 ~= a2 then
							goto .nx
						end
						t0 += x86_enc.XO_SIZE               // prev.o1 = s or [mem]
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 == x86_enc.XOP_REG then
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							a2 = mem64[stack + frame.rcls]
							if t1 ~= a2 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							if t1 == 4 then
								goto .nx
							end
							a0 = mem64[stack + frame.o1]
							mem8[a0 + x86_enc.XO_RNUM] = t1:32
							a0 = mem64[stack + frame.prev_st]
							invoke core_opt.mark_deleted
							t0 = mem64[stack + frame.chg]
							t0 += 1
							mem64[stack + frame.chg] = t0
						elseif t1 == x86_enc.XOP_MEM then
							t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
							a2 = mem64[stack + frame.sz]
							if t1 ~= a2 then
								goto .nx
							end
							a2 = mem64[t0 + x86_enc.XO_DISP]
							if a2 ~= 0 then
								a3 = mem64[stack + frame.prev_st]
								t1 = mem64[a3 + sapphire.SN_MOD]
								a2 = mem64[st + sapphire.SN_MOD]
								if t1 ~= a2 then
									goto .nx
								end
								t1 = mem64[a3 + sapphire.SN_SCOPE]
								a2 = mem64[st + sapphire.SN_SCOPE]
								if t1 ~= a2 then
									goto .nx
								end
							end
							a0 = mem64[stack + frame.o1]
							a1 = t0
							invoke x64_copy_op
							a0 = mem64[stack + frame.prev_st]
							invoke core_opt.mark_deleted
							t0 = mem64[stack + frame.chg]
							t0 += 1
							mem64[stack + frame.chg] = t0
						end
					elseif t1 == x86_enc.XOP_MEM then
						// Rule S-SLF (#246): adjacent `mov [rsp+disp], Rt; mov Rd, [rsp+disp]` -> delete (64b, Rd==Rt) or `mov Rd, Rt`
						t0 = smem8[a0 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP64 then
							t1 = 8
						elseif t0 == x86_enc.XR_GP32 then
							t1 = 4
						else
							goto .nx
						end
						mem64[stack + frame.rcls] = t0
						mem64[stack + frame.sz] = t1
						t0:32 = mem8[a1 + x86_enc.XO_SZHINT]
						if t0 ~= t1 then
							goto .nx
						end
						t0 = smem8[a1 + x86_enc.XO_RCLS]
						if t0 >=s 0 then
							goto .nx                // no segment override (seg_override == -1)
						end
						t0 = mem64[a1 + x86_enc.XO_BASE_CLS]
						if t0 ~= x86_enc.XR_GP64 then
							goto .nx
						end
						t0 = mem64[a1 + x86_enc.XO_BASE_NUM]
						if t0 ~= 4 then
							goto .nx                // private stack [rsp+disp] only
						end
						t0:32 = mem8[a1 + x86_enc.XO_IDX_CLS]
						if t0 ~= 0 then
							goto .nx                // no index register
						end
						t0:32 = mem8[a0 + x86_enc.XO_RNUM]
						if t0 >=u 16 then
							goto .nx
						end
						mem64[stack + frame.rnum] = t0 // Rd
						a0 = ctx
						a1 = idx
						invoke core_opt.find_prev_opt_sugar
						if r0 <s 0 then
							goto .nx
						end
						mem64[stack + frame.prev_st] = r1
						t0 = mem64[r1 + sapphire.SN_ARG1]
						if t0 == 0 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XI_NOPS]
						if t1 ~= 2 then
							goto .nx
						end
						mem64[stack + frame.prev_ins] = t0
						a0 = mem64[t0 + x86_enc.XI_MNEM]
						addr.near @a1, advise.m_mov
						invoke sys.streq
						if r0 == 0 then
							goto .nx
						end
						t0 = mem64[stack + frame.prev_ins]
						t0 += x86_enc.XI_OPS        // prev.o0 = [mem]
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 ~= x86_enc.XOP_MEM then
							goto .nx
						end
						a1 = t0
						a1 += x86_enc.XO_SIZE       // prev.o1 = Rt
						t1:32 = mem8[a1 + x86_enc.XO_KIND]
						if t1 ~= x86_enc.XOP_REG then
							goto .nx
						end
						t1 = smem8[a1 + x86_enc.XO_RCLS]
						a2 = mem64[stack + frame.rcls]
						if t1 ~= a2 then
							goto .nx
						end
						t1:32 = mem8[a1 + x86_enc.XO_RNUM]
						if t1 >=u 16 then
							goto .nx
						end
						a0 = mem64[stack + frame.prev_st]
						a1 = t0                     // prev.o0
						a2 = st
						a3 = mem64[stack + frame.o1] // cur.o1
						invoke x64_mems_equal
						if r0 == 0 then
							goto .nx
						end
						t0 = mem64[stack + frame.prev_ins]
						t0 += x86_enc.XI_OPS + x86_enc.XO_SIZE // prev.o1 = Rt
						t1:32 = mem8[t0 + x86_enc.XO_RNUM]       // Rt
						a2 = mem64[stack + frame.rnum]         // Rd
						a3 = mem64[stack + frame.rcls]
						if a3 == x86_enc.XR_GP64 then
							if t1 == a2 then
								a0 = st
								invoke core_opt.mark_deleted
								t0 = mem64[stack + frame.chg]
								t0 += 1
								mem64[stack + frame.chg] = t0
								goto .nx
							end
						end
						a0 = mem64[stack + frame.o1]
						a1 = t0
						invoke x64_copy_op
						t0 = mem64[stack + frame.o1]
						t1 = mem64[st + sapphire.SN_LINE]
						mem64[t0 + x86_enc.XO_LINE] = t1
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
					goto .nx
				end

				// Rule M3: x64-rmw-fold (`mov r, [mem]; <alu> r, rhs; mov [mem], r` -> `<alu> [mem], rhs`)
				// Rule S-dead-zext-store: `movzx r32, s8/s16` (+ optional non-interfering `mov`) + `mov byte/word [mem], r8/r16` (r dead) -> delete movzx
				if t0 == x86_enc.XOP_MEM then
					if t1 == x86_enc.XOP_REG then
						t0:32 = mem8[a0 + x86_enc.XO_SZHINT]
						if t0 == 8 then
							t1 = x86_enc.XR_GP64
						elseif t0 == 4 then
							t1 = x86_enc.XR_GP32
						elseif t0 == 1 then
							t1 = x86_enc.XR_GP8
							goto .s_zst_go
						elseif t0 == 2 then
							t1 = x86_enc.XR_GP16
							.s_zst_go:
							mem64[stack + frame.sz] = t0
							mem64[stack + frame.rcls] = t1
							t0 = smem8[a1 + x86_enc.XO_RCLS]
							if t0 ~= t1 then
								goto .nx
							end
							t0:32 = mem8[a1 + x86_enc.XO_RNUM]
							if t0 >=u 16 then
								goto .nx
							end
							if t0 == 4 then
								goto .nx
							end
							mem64[stack + frame.rnum] = t0
							addr.near @t1, advise.d_bit32_tbl
							t1:32 = mem32[t1 + t0 * 4]
							a2 = mem64[stack + frame.live_r]
							a2 &= t1
							if a2 ~= 0 then
								goto .nx
							end
							a1 = t0
							invoke core_opt.x64_mem_uses_reg
							if r0 ~= 0 then
								goto .nx
							end
							a0 = ctx
							a1 = idx
							invoke core_opt.find_prev_opt_sugar
							if r0 <s 0 then
								goto .nx
							end
							mem64[stack + frame.prev_idx] = r0
							mem64[stack + frame.prev_st] = r1
							t0 = mem64[r1 + sapphire.SN_ARG1]
							if t0 == 0 then
								goto .nx
							end
							mem64[stack + frame.prev_ins] = t0
							t1:32 = mem8[t0 + x86_enc.XI_LOCK]
							a2:32 = mem8[t0 + x86_enc.XI_REP]
							t1 |= a2
							if t1 ~= 0 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XI_NOPS]
							if t1 ~= 2 then
								goto .nx
							end
							a0 = mem64[t0 + x86_enc.XI_MNEM]
							addr.near @a1, advise.xm_movzx
							invoke sys.streq
							if r0 ~= 0 then
								t0 = mem64[stack + frame.prev_ins]
								t0 += x86_enc.XI_OPS
								t1:32 = mem8[t0 + x86_enc.XO_KIND]
								if t1 == x86_enc.XOP_REG then
									t1 = smem8[t0 + x86_enc.XO_RCLS]
									if t1 == x86_enc.XR_GP32 then
										t1:32 = mem8[t0 + x86_enc.XO_RNUM]
										a2 = mem64[stack + frame.rnum]
										if t1 == a2 then
											t0 += x86_enc.XO_SIZE
											t1:32 = mem8[t0 + x86_enc.XO_KIND]
											if t1 == x86_enc.XOP_REG then
												t1 = smem8[t0 + x86_enc.XO_RCLS]
												a2 = mem64[stack + frame.rcls]
												if t1 == a2 then
													t1:32 = mem8[t0 + x86_enc.XO_RNUM]
													if t1 <u 16 then
														if t1 ~= 4 then
															a0 = mem64[stack + frame.o1]
															mem8[a0 + x86_enc.XO_RNUM] = t1:32
															a0 = mem64[stack + frame.prev_st]
															invoke core_opt.mark_deleted
															t0 = mem64[stack + frame.chg]
															t0 += 1
															mem64[stack + frame.chg] = t0
															goto .nx
														end
													end
												end
											end
										end
									end
								end
								goto .nx
							end
							// Also allow 1 intervening non-interfering `mov r2, <src>` between `movzx r32, r8/r16` and store
							t0 = mem64[stack + frame.prev_ins]
							a0 = mem64[t0 + x86_enc.XI_MNEM]
							addr.near @a1, advise.m_mov
							invoke sys.streq
							if r0 == 0 then
								goto .nx
							end
							t0 = mem64[stack + frame.prev_ins]
							t0 += x86_enc.XI_OPS
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 ~= x86_enc.XOP_REG then
								goto .nx
							end
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							if t1 ~= x86_enc.XR_GP64 then
								if t1 ~= x86_enc.XR_GP32 then
									goto .nx
								end
							end
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							a2 = mem64[stack + frame.rnum]
							if t1 == a2 then
								goto .nx
							end
							t0 += x86_enc.XO_SIZE
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 == x86_enc.XOP_REG then
								t1:32 = mem8[t0 + x86_enc.XO_RNUM]
								if t1 == a2 then
									goto .nx
								end
							elseif t1 == x86_enc.XOP_MEM then
								a0 = t0
								a1 = a2
								invoke core_opt.x64_mem_uses_reg
								if r0 ~= 0 then
									goto .nx
								end
							elseif t1 ~= x86_enc.XOP_IMM then
								goto .nx
							end
							a0 = ctx
							a1 = mem64[stack + frame.prev_idx]
							invoke core_opt.find_prev_opt_sugar
							if r0 <s 0 then
								goto .nx
							end
							mem64[stack + frame.prev2_st] = r1
							t0 = mem64[r1 + sapphire.SN_ARG1]
							if t0 == 0 then
								goto .nx
							end
							mem64[stack + frame.prev2_ins] = t0
							t1:32 = mem8[t0 + x86_enc.XI_LOCK]
							a2:32 = mem8[t0 + x86_enc.XI_REP]
							t1 |= a2
							if t1 ~= 0 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XI_NOPS]
							if t1 ~= 2 then
								goto .nx
							end
							a0 = mem64[t0 + x86_enc.XI_MNEM]
							addr.near @a1, advise.xm_movzx
							invoke sys.streq
							if r0 == 0 then
								goto .nx
							end
							t0 = mem64[stack + frame.prev2_ins]
							t0 += x86_enc.XI_OPS
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 ~= x86_enc.XOP_REG then
								goto .nx
							end
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							if t1 ~= x86_enc.XR_GP32 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							a2 = mem64[stack + frame.rnum]
							if t1 ~= a2 then
								goto .nx
							end
							t0 += x86_enc.XO_SIZE
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 ~= x86_enc.XOP_REG then
								goto .nx
							end
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							a3 = mem64[stack + frame.rcls]
							if t1 ~= a3 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							if t1 ~= a2 then
								goto .nx
							end
							a0 = mem64[stack + frame.prev2_st]
							invoke core_opt.mark_deleted
							t0 = mem64[stack + frame.chg]
							t0 += 1
							mem64[stack + frame.chg] = t0
							goto .nx
						else
							goto .nx
						end
						mem64[stack + frame.sz] = t0
						mem64[stack + frame.rcls] = t1
						t0 = smem8[a1 + x86_enc.XO_RCLS]
						if t0 ~= t1 then
							goto .nx
						end
						t0:32 = mem8[a1 + x86_enc.XO_RNUM]
						if t0 >=u 16 then
							goto .nx
						end
						mem64[stack + frame.rnum] = t0
						// r must be dead after store and not used in [mem]
						addr.near @t1, advise.d_bit32_tbl
						t1:32 = mem32[t1 + t0 * 4]
						a2 = mem64[stack + frame.live_r]
						a2 &= t1
						if a2 ~= 0 then
							goto .nx
						end
						a1 = t0
						invoke core_opt.x64_mem_uses_reg
						if r0 ~= 0 then
							goto .nx
						end
						// Find prev1 = `<alu> r, rhs`
						a0 = ctx
						a1 = idx
						invoke core_opt.find_prev_opt_sugar
						if r0 <s 0 then
							goto .nx
						end
						mem64[stack + frame.prev_idx] = r0
						mem64[stack + frame.prev_st] = r1
						t0 = mem64[r1 + sapphire.SN_ARG1]
						if t0 == 0 then
							goto .nx
						end
						mem64[stack + frame.prev_ins] = t0
						t1:32 = mem8[t0 + x86_enc.XI_LOCK]
						a2:32 = mem8[t0 + x86_enc.XI_REP]
						t1 |= a2
						if t1 ~= 0 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XI_NOPS]
						if t1 ~= 2 then
							goto .nx
						end
						a0 = mem64[t0 + x86_enc.XI_MNEM]
						addr.near @a1, core_opt.opt_x64_alu_tbl
						invoke a64_enc.lookup_tbl
						if r0 == 0 then
							// Rule S17a-mem: `mov r, s; mov [mem], r` (r dead, not in [mem], same class) -> `mov [mem], s`
							t0 = mem64[stack + frame.prev_ins]
							a0 = mem64[t0 + x86_enc.XI_MNEM]
							addr.near @a1, advise.m_mov
							invoke sys.streq
							if r0 == 0 then
								goto .nx
							end
							t0 = mem64[stack + frame.prev_ins]
							t0 += x86_enc.XI_OPS
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 ~= x86_enc.XOP_REG then
								goto .nx
							end
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							a2 = mem64[stack + frame.rcls]
							if t1 ~= a2 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							a2 = mem64[stack + frame.rnum]
							if t1 ~= a2 then
								goto .nx
							end
							t0 += x86_enc.XO_SIZE
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 ~= x86_enc.XOP_REG then
								goto .nx
							end
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							a2 = mem64[stack + frame.rcls]
							if t1 ~= a2 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							if t1 == 4 then
								goto .nx
							end
							a0 = mem64[stack + frame.o1]
							mem8[a0 + x86_enc.XO_RNUM] = t1:32
							a0 = mem64[stack + frame.prev_st]
							invoke core_opt.mark_deleted
							t0 = mem64[stack + frame.chg]
							t0 += 1
							mem64[stack + frame.chg] = t0
							goto .nx
						end
						t0 = mem64[stack + frame.prev_ins]
						t0 += x86_enc.XI_OPS
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 ~= x86_enc.XOP_REG then
							goto .nx
						end
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						a2 = mem64[stack + frame.rcls]
						if t1 ~= a2 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XO_RNUM]
						a2 = mem64[stack + frame.rnum]
						if t1 ~= a2 then
							goto .nx
						end
						// Validate prev1.o1 (rhs): REG of same class (!= r) OR pure IMM fitting sz
						t0 += x86_enc.XO_SIZE
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 == x86_enc.XOP_REG then
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							a2 = mem64[stack + frame.rcls]
							if t1 ~= a2 then
								goto .nx
							end
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							a2 = mem64[stack + frame.rnum]
							if t1 == a2 then
								goto .nx
							end
						elseif t1 == x86_enc.XOP_IMM then
							a0 = mem64[stack + frame.prev_st]
							a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
							invoke advise.eval_pure_i64
							if r1 == 0 then
								goto .nx
							end
							a0 := r0
							a1 = mem64[stack + frame.sz]
							invoke core_opt.imm_fits_store_sz
							if r0 == 0 then
								goto .nx
							end
						else
							goto .nx
						end
						// Find prev2 = `mov r, [mem]`
						a0 = ctx
						a1 = mem64[stack + frame.prev_idx]
						invoke core_opt.find_prev_opt_sugar
						if r0 <s 0 then
							goto .nx
						end
						mem64[stack + frame.prev2_st] = r1
						t0 = mem64[r1 + sapphire.SN_ARG1]
						if t0 == 0 then
							goto .nx
						end
						mem64[stack + frame.prev2_ins] = t0
						t1:32 = mem8[t0 + x86_enc.XI_LOCK]
						a2:32 = mem8[t0 + x86_enc.XI_REP]
						t1 |= a2
						if t1 ~= 0 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XI_NOPS]
						if t1 ~= 2 then
							goto .nx
						end
						a0 = mem64[t0 + x86_enc.XI_MNEM]
						addr.near @a1, advise.m_mov
						invoke sys.streq
						if r0 == 0 then
							goto .nx
						end
						t0 = mem64[stack + frame.prev2_ins]
						t0 += x86_enc.XI_OPS
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 ~= x86_enc.XOP_REG then
							goto .nx
						end
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						a2 = mem64[stack + frame.rcls]
						if t1 ~= a2 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XO_RNUM]
						a2 = mem64[stack + frame.rnum]
						if t1 ~= a2 then
							goto .nx
						end
						t0 += x86_enc.XO_SIZE       // prev2.o1 = [mem2]
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 ~= x86_enc.XOP_MEM then
							goto .nx
						end
						a0 = mem64[stack + frame.prev2_st]
						a1 = t0
						a2 = st
						a3 = mem64[stack + frame.o0]
						invoke x64_mems_equal
						if r0 == 0 then
							goto .nx
						end
						// Rewrite curr: `<alu> [mem], rhs` and delete prev1 & prev2!
						t0 = mem64[stack + frame.prev_ins]
						t1 = mem64[t0 + x86_enc.XI_MNEM]
						mem64[ins + x86_enc.XI_MNEM] = t1
						a0 = mem64[stack + frame.o1]
						a1 = t0
						a1 += x86_enc.XI_OPS + x86_enc.XO_SIZE
						invoke x64_copy_op
						a0 = mem64[stack + frame.prev_st]
						invoke core_opt.mark_deleted
						a0 = mem64[stack + frame.prev2_st]
						invoke core_opt.mark_deleted
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
				end
				goto .nx
			end

			// ---- Rule M2 / S11 / S10 on ALU (`add/sub/and/or/xor`) ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, core_opt.opt_x64_alu_tbl
			invoke a64_enc.lookup_tbl
			if r0 ~= 0 then
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_IMM then
					// Rule S15: x64-and-imm-to-test (`and r, imm` with r dead -> `test r8, imm8` or `test r32, imm32`)
					// Macro-fuses with jcc into 1 uOp & strictly <= size (never widens imm8 to 7B imm32!).
					if t0 ~= x86_enc.XOP_REG then
						goto .nx
					end
					a0 = mem64[stack + frame.mn]
					addr.near @a1, advise.m_and
					invoke sys.streq
					if r0 == 0 then
						goto .nx
					end
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0 = smem8[a0 + x86_enc.XO_RCLS]
					if t0 ~= x86_enc.XR_GP64 then
						if t0 ~= x86_enc.XR_GP32 then
							goto .nx
						end
					end
					mem64[stack + frame.rcls] = t0
					t1:32 = mem8[a0 + x86_enc.XO_RNUM]
					if t1 >=u 16 then
						goto .nx
					end
					if t1 == 4 then
						goto .nx
					end
					mem64[stack + frame.rnum] = t1
					// Rule S-and-all1: `and r64, -1` (RFLAGS dead) -> delete; `and r32, -1` (RFLAGS dead) -> `mov r32, r32`
					t0 = mem64[stack + frame.live_f]
					if t0 == 0 then
						a0 = st
						a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
						invoke advise.eval_pure_i64
						if r1 ~= 0 then
							t0 = mem64[stack + frame.rcls]
							if t0 == x86_enc.XR_GP64 then
								t1 = -1
								if r0 == t1 then
									a0 = st
									invoke core_opt.mark_deleted
									t0 = mem64[stack + frame.chg]
									t0 += 1
									mem64[stack + frame.chg] = t0
									goto .nx
								end
							else
								r0:32 := r0:32
								movi @t1, 0xffffffff
								if r0 == t1 then
									addr.near @t0, advise.m_mov
									mem64[ins + x86_enc.XI_MNEM] = t0
									a1 = mem64[stack + frame.o1]
									t0 = x86_enc.XOP_REG
									mem8[a1 + x86_enc.XO_KIND] = t0:32
									t0 = x86_enc.XR_GP32
									mem8[a1 + x86_enc.XO_RCLS] = t0:32
									t0 = mem64[stack + frame.rnum]
									mem8[a1 + x86_enc.XO_RNUM] = t0:32
									t0 = mem64[stack + frame.chg]
									t0 += 1
									mem64[stack + frame.chg] = t0
									goto .nx
								end
							end
						end
					end
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t1 = mem64[stack + frame.rnum]
					// r must be dead after `and`
					addr.near @a2, advise.d_bit32_tbl
					a2:32 = mem32[a2 + t1 * 4]
					a3 = mem64[stack + frame.live_r]
					a3 &= a2
					if a3 ~= 0 then
						goto .nx
					end
					a0 = st
					a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .nx
					end
					if r0 <=u 255 then
						// Subcase S15a: `test r8, imm8` (2..4B, sound iff only ZF may be live)
						t0 = mem64[stack + frame.live_f]
						movi @a0, ~advise.XF_ZF
						t0 &= a0
						if t0 ~= 0 then
							goto .nx
						end
						addr.near @t0, advise.xm_test
						mem64[ins + x86_enc.XI_MNEM] = t0
						a0 = mem64[stack + frame.o0]
						t0 = x86_enc.XR_GP8
						mem8[a0 + x86_enc.XO_RCLS] = t0:32
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
						goto .nx
					end
					t0 = r0
					t0 >>= 31
					if t0 == 0 then
						// Subcase S15b: `128..0x7fffffff` -> `test r32, imm32` (5..6B vs 7B, sound iff AF dead)
						t0 = mem64[stack + frame.live_f]
						t0 &= advise.XF_AF
						if t0 ~= 0 then
							goto .nx
						end
						addr.near @t0, advise.xm_test
						mem64[ins + x86_enc.XI_MNEM] = t0
						a0 = mem64[stack + frame.o0]
						t0 = x86_enc.XR_GP32
						mem8[a0 + x86_enc.XO_RCLS] = t0:32
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
					goto .nx
				end
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				if t0 ~= x86_enc.XOP_REG then
					goto .try_imm_fold
				end
				t0 = smem8[a0 + x86_enc.XO_RCLS]
				t1 = smem8[a1 + x86_enc.XO_RCLS]
				if t0 ~= t1 then
					goto .nx
				end
				if t0 == x86_enc.XR_GP64 then
					t1 = 8
				elseif t0 == x86_enc.XR_GP32 then
					t1 = 4
				else
					goto .nx
				end
				mem64[stack + frame.rcls] = t0
				mem64[stack + frame.sz] = t1
				t0:32 = mem8[a0 + x86_enc.XO_RNUM]
				t1:32 = mem8[a1 + x86_enc.XO_RNUM]
				if t0 == t1 then
					goto .nx
				end
				if t1 >=u 16 then
					goto .nx
				end
				mem64[stack + frame.dst_r] = t0
				mem64[stack + frame.rnum] = t1
				// Rule S16-lea-add: `lea dst64, [base64 + disp]; add dst64, idx64` (RFLAGS dead, idx!=dst, idx!=rsp) -> `lea dst64, [base64 + idx64*1 + disp]`
				t0 = mem64[stack + frame.rcls]
				if t0 == x86_enc.XR_GP64 then
					t0 = mem64[stack + frame.live_f]
					if t0 == 0 then
						t0 = mem64[stack + frame.dst_r]
						if t0 ~= 4 then
							t1 = mem64[stack + frame.rnum]
							if t1 ~= 4 then
								a0 = mem64[stack + frame.mn]
								addr.near @a1, advise.m_add
								invoke sys.streq
								if r0 ~= 0 then
									a0 = ctx
									a1 = idx
									invoke core_opt.find_prev_opt_sugar
									if r0 >=s 0 then
										t0 = mem64[r1 + sapphire.SN_ARG1]
										if t0 ~= 0 then
											mem64[stack + frame.prev_st] = r1
											mem64[stack + frame.prev_ins] = t0
											t1:32 = mem8[t0 + x86_enc.XI_LOCK]
											a2:32 = mem8[t0 + x86_enc.XI_REP]
											t1 |= a2
											if t1 == 0 then
												t1:32 = mem8[t0 + x86_enc.XI_NOPS]
												if t1 == 2 then
													a0 = mem64[t0 + x86_enc.XI_MNEM]
													addr.near @a1, advise.xm_lea
													invoke sys.streq
													if r0 ~= 0 then
														t0 = mem64[stack + frame.prev_ins]
														t0 += x86_enc.XI_OPS
														t1:32 = mem8[t0 + x86_enc.XO_KIND]
														if t1 == x86_enc.XOP_REG then
															t1 = smem8[t0 + x86_enc.XO_RCLS]
															if t1 == x86_enc.XR_GP64 then
																t1:32 = mem8[t0 + x86_enc.XO_RNUM]
																a2 = mem64[stack + frame.dst_r]
																if t1 == a2 then
																	t0 += x86_enc.XO_SIZE
																	t1:32 = mem8[t0 + x86_enc.XO_KIND]
																	if t1 == x86_enc.XOP_MEM then
																		t1 = smem8[t0 + x86_enc.XO_RCLS]
																		if t1 <s 0 then
																			t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
																			if t1 == x86_enc.XR_GP64 then
																				t1 = mem64[t0 + x86_enc.XO_BASE_NUM]
																				if t1 <u 16 then
																					t1:32 = mem8[t0 + x86_enc.XO_IDX_CLS]
																					if t1 == 0 then
																						t1 = x86_enc.XR_GP64
																						mem8[t0 + x86_enc.XO_IDX_CLS] = t1:32
																						t1 = mem64[stack + frame.rnum]
																						mem8[t0 + x86_enc.XO_IDX_NUM] = t1:32
																						t1 = 1
																						mem8[t0 + x86_enc.XO_SCALE] = t1:32
																						a0 = st
																						invoke core_opt.mark_deleted
																						t0 = mem64[stack + frame.chg]
																						t0 += 1
																						mem64[stack + frame.chg] = t0
																						goto .nx
																					end
																				end
																			end
																		end
																	end
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
				t1 = mem64[stack + frame.rnum]
				// r (op1) must be dead after alu
				addr.near @t0, advise.d_bit32_tbl
				t0:32 = mem32[t0 + t1 * 4]
				a2 = mem64[stack + frame.live_r]
				a2 &= t0
				if a2 ~= 0 then
					goto .nx
				end
				a0 = ctx
				a1 = idx
				invoke core_opt.find_prev_opt_sugar
				if r0 <s 0 then
					goto .nx
				end
				mem64[stack + frame.prev_st] = r1
				t0 = mem64[r1 + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .nx
				end
				mem64[stack + frame.prev_ins] = t0
				t1:32 = mem8[t0 + x86_enc.XI_LOCK]
				a2:32 = mem8[t0 + x86_enc.XI_REP]
				t1 |= a2
				if t1 ~= 0 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 ~= 2 then
					goto .nx
				end

				// Rule S11: x64-shl-add-to-lea (`shl r64, 1|2|3; add dst64, r64` -> `lea dst64, [dst64 + r64*(2|4|8)]`)
				t0 = mem64[stack + frame.rcls]
				if t0 == x86_enc.XR_GP64 then
					t0 = mem64[stack + frame.live_f]
					if t0 == 0 then
						t0 = mem64[stack + frame.dst_r]
						if t0 ~= 4 then
							t1 = mem64[stack + frame.rnum]
							if t1 ~= 4 then
								a0 = mem64[stack + frame.mn]
								addr.near @a1, advise.m_add
								invoke sys.streq
								if r0 ~= 0 then
									t0 = mem64[stack + frame.prev_ins]
									a0 = mem64[t0 + x86_enc.XI_MNEM]
									addr.near @a1, core_opt.opt_s_shl
									invoke sys.streq
									if r0 ~= 0 then
										t0 = mem64[stack + frame.prev_ins]
										t0 += x86_enc.XI_OPS
										t1:32 = mem8[t0 + x86_enc.XO_KIND]
										if t1 == x86_enc.XOP_REG then
											t1 = smem8[t0 + x86_enc.XO_RCLS]
											if t1 == x86_enc.XR_GP64 then
												t1:32 = mem8[t0 + x86_enc.XO_RNUM]
												a2 = mem64[stack + frame.rnum]
												if t1 == a2 then
													t0 += x86_enc.XO_SIZE
													t1:32 = mem8[t0 + x86_enc.XO_KIND]
													if t1 == x86_enc.XOP_IMM then
														a0 = mem64[stack + frame.prev_st]
														a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
														invoke advise.eval_pure_i64
														if r1 ~= 0 then
															if r0 >=u 1 then
																if r0 <=u 3 then
																	t1 = 2
																	if r0 == 2 then
																		t1 = 4
																	elseif r0 == 3 then
																		t1 = 8
																	end
																	addr.near @t0, advise.xm_lea
																	mem64[ins + x86_enc.XI_MNEM] = t0
																	a1 = mem64[stack + frame.o1]
																	t0 = x86_enc.XOP_MEM
																	mem8[a1 + x86_enc.XO_KIND] = t0:32
																	t0 = 0
																	mem8[a1 + x86_enc.XO_SZHINT] = t0:32
																	mem8[a1 + x86_enc.XO_RNUM] = t0:32
																	mem64[a1 + x86_enc.XO_DISP] = t0
																	t0 = -1
																	mem8[a1 + x86_enc.XO_RCLS] = t0:32
																	t0 = x86_enc.XR_GP64
																	mem64[a1 + x86_enc.XO_BASE_CLS] = t0
																	mem8[a1 + x86_enc.XO_IDX_CLS] = t0:32
																	t0 = mem64[stack + frame.dst_r]
																	mem64[a1 + x86_enc.XO_BASE_NUM] = t0
																	t0 = mem64[stack + frame.rnum]
																	mem8[a1 + x86_enc.XO_IDX_NUM] = t0:32
																	mem8[a1 + x86_enc.XO_SCALE] = t1:32
																	a0 = mem64[stack + frame.prev_st]
																	invoke core_opt.mark_deleted
																	t0 = mem64[stack + frame.chg]
																	t0 += 1
																	mem64[stack + frame.chg] = t0
																	goto .nx
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end

				// Rule M2: x64-load-alu-fold (`mov r, [mem]; <alu> dst, r` -> `<alu> dst, [mem]`)
				t0 = mem64[stack + frame.prev_ins]
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 == 0 then
					goto .try_imm_fold
				end
				t0 = mem64[stack + frame.prev_ins]
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .try_imm_fold
				end
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				a2 = mem64[stack + frame.rcls]
				if t1 ~= a2 then
					goto .try_imm_fold
				end
				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
				a2 = mem64[stack + frame.rnum]
				if t1 ~= a2 then
					goto .try_imm_fold
				end
				t0 += x86_enc.XO_SIZE               // prev.o1 = [mem]
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_MEM then
					goto .try_imm_fold
				end
				t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
				a2 = mem64[stack + frame.sz]
				if t1 ~= a2 then
					goto .try_imm_fold
				end
				a0 = mem64[stack + frame.o1]
				a1 = t0
				invoke x64_copy_op
				a0 = mem64[stack + frame.prev_st]
				invoke core_opt.mark_deleted
				t0 = mem64[stack + frame.chg]
				t0 += 1
				mem64[stack + frame.chg] = t0
				goto .nx
			end

			// ---- Rule S14: x64-mov-imm-imul-fold (`mov t, imm; imul dst, t` -> `shl dst, k` or `imul dst, dst, simm32`) ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.d_xm_imul
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .nx
				end
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t0 = smem8[a0 + x86_enc.XO_RCLS]
				t1 = smem8[a1 + x86_enc.XO_RCLS]
				if t0 ~= t1 then
					goto .nx
				end
				if t0 == x86_enc.XR_GP64 then
					t1 = 8
				elseif t0 == x86_enc.XR_GP32 then
					t1 = 4
				else
					goto .nx
				end
				mem64[stack + frame.rcls] = t0
				mem64[stack + frame.sz] = t1
				t0:32 = mem8[a0 + x86_enc.XO_RNUM]
				t1:32 = mem8[a1 + x86_enc.XO_RNUM]
				if t0 == t1 then
					goto .nx
				end
				if t0 == 4 then
					goto .nx
				end
				if t1 == 4 then
					goto .nx
				end
				if t1 >=u 16 then
					goto .nx
				end
				mem64[stack + frame.dst_r] = t0
				mem64[stack + frame.rnum] = t1
				// t must be dead after imul
				addr.near @a2, advise.d_bit32_tbl
				a2:32 = mem32[a2 + t1 * 4]
				a3 = mem64[stack + frame.live_r]
				a3 &= a2
				if a3 ~= 0 then
					goto .nx
				end
				a0 = ctx
				a1 = idx
				invoke core_opt.find_prev_opt_sugar
				if r0 <s 0 then
					goto .nx
				end
				mem64[stack + frame.prev_st] = r1
				t0 = mem64[r1 + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .nx
				end
				mem64[stack + frame.prev_ins] = t0
				t1:32 = mem8[t0 + x86_enc.XI_LOCK]
				a2:32 = mem8[t0 + x86_enc.XI_REP]
				t1 |= a2
				if t1 ~= 0 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 ~= 2 then
					goto .nx
				end
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 == 0 then
					goto .nx
				end
				t0 = mem64[stack + frame.prev_ins]
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
				a2 = mem64[stack + frame.rnum]
				if t1 ~= a2 then
					goto .nx
				end
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				a2 = mem64[stack + frame.rcls]
				mem64[stack + frame.prev_idx] = t1  // save prev_rcls
				if t1 ~= a2 then
					if a2 ~= x86_enc.XR_GP64 then
						goto .nx
					end
					if t1 ~= x86_enc.XR_GP32 then
						goto .nx
					end
				end
				t0 += x86_enc.XO_SIZE
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					// Rule S17e (imul): `mov t, s; imul dst, t` (t dead, same class, s != rsp) -> `imul dst, s`
					t1 = mem64[stack + frame.prev_idx]
					a2 = mem64[stack + frame.rcls]
					if t1 == a2 then
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						if t1 == a2 then
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							if t1 <u 16 then
								if t1 ~= 4 then
									a0 = mem64[stack + frame.o1]
									mem8[a0 + x86_enc.XO_RNUM] = t1:32
									a0 = mem64[stack + frame.prev_st]
									invoke core_opt.mark_deleted
									t0 = mem64[stack + frame.chg]
									t0 += 1
									mem64[stack + frame.chg] = t0
									goto .nx
								end
							end
						end
					end
					goto .nx
				end
				if t1 ~= x86_enc.XOP_IMM then
					goto .nx
				end
				a0 = mem64[stack + frame.prev_st]
				a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .nx
				end
				t0 = mem64[stack + frame.rcls]
				t1 = mem64[stack + frame.prev_idx]
				if t0 == x86_enc.XR_GP64 then
					if t1 == x86_enc.XR_GP32 then
						r0:32 := r0:32
					end
				end
				mem64[stack + frame.prev_idx] = r0  // save val
				// Subcase S14a: pow2 (val > 1, (val & (val-1)) == 0) & ALL flags dead -> `shl dst, k`
				t0 = mem64[stack + frame.live_f]
				if t0 == 0 then
					if r0 >u 1 then
						t0 = r0
						t0 -= 1
						t0 &= r0
						if t0 == 0 then
							// Compute k = ctz(val)
							t1 = 0
							t0 = r0
							while t0 >u 1 do
								t0 >>= 1
								t1 += 1
							end
							a2 = mem64[stack + frame.sz]
							a2 <<= 3                // 64 or 32
							if t1 <u a2 then
								a0 = t1
								a1 = 0
								a2 = mem64[st + sapphire.SN_LINE]
								a3 = mem64[st + sapphire.SN_FILE]
								invoke expr.make_int
								addr.near @t0, core_opt.opt_s_shl
								mem64[ins + x86_enc.XI_MNEM] = t0
								a1 = mem64[stack + frame.o1]
								t0 = x86_enc.XOP_IMM
								mem8[a1 + x86_enc.XO_KIND] = t0:32
								t0 = 0
								mem8[a1 + x86_enc.XO_RCLS] = t0:32
								mem8[a1 + x86_enc.XO_RNUM] = t0:32
								mem64[a1 + x86_enc.XO_BASE_CLS] = r0
								a0 = mem64[stack + frame.prev_st]
								invoke core_opt.mark_deleted
								t0 = mem64[stack + frame.chg]
								t0 += 1
								mem64[stack + frame.chg] = t0
								goto .nx
							end
						end
					end
				end
				// Subcase S14b: signed imm32 -> 3-op `imul dst, dst, simm32`
				t0 = mem64[stack + frame.live_f]
				movi @a0, advise.XF_SF | advise.XF_ZF | advise.XF_AF | advise.XF_PF
				t0 &= a0
				if t0 ~= 0 then
					goto .nx
				end
				r0 = mem64[stack + frame.prev_idx]
				t1 = sext32(r0)
				if t1 ~= r0 then
					goto .nx
				end
				// Allocate fresh 3-op X86Insn (alloc_x86 allocates exact nops slots!)
				a0 := r0
				a1 = a0
				a1 >>>= 63
				a2 = mem64[st + sapphire.SN_LINE]
				a3 = mem64[st + sapphire.SN_FILE]
				invoke expr.make_int
				mem64[stack + frame.prev_idx] = r0  // save imm Expr*
				a0 = x86_enc.XI_OPS + 3 * x86_enc.XO_SIZE
				invoke sys.alloc
				// Copy header (MNEM, FILE, LINE; LOCK/REP/ASZ/OSZ already 0 from sys.alloc)
				t0 = mem64[ins + x86_enc.XI_MNEM]
				mem64[r0 + x86_enc.XI_MNEM] = t0
				t0 = mem64[ins + x86_enc.XI_FILE]
				mem64[r0 + x86_enc.XI_FILE] = t0
				t0 = mem64[ins + x86_enc.XI_LINE]
				mem64[r0 + x86_enc.XI_LINE] = t0
				t0 = 3
				mem8[r0 + x86_enc.XI_NOPS] = t0:32
				ins = r0
				mem64[st + sapphire.SN_ARG1] = ins
				// Fill o0 = dst, o1 = dst, o2 = simm32
				a0 = ins
				a0 += x86_enc.XI_OPS
				a1 = mem64[stack + frame.o0]
				invoke x64_copy_op
				a0 = ins
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = mem64[stack + frame.o0]
				invoke x64_copy_op
				a1 = ins
				a1 += x86_enc.XI_OPS + 2 * x86_enc.XO_SIZE
				t0 = x86_enc.XOP_IMM
				mem8[a1 + x86_enc.XO_KIND] = t0:32
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[a1 + x86_enc.XO_LINE] = t0
				t0 = mem64[stack + frame.prev_idx]
				mem64[a1 + x86_enc.XO_BASE_CLS] = t0
				a0 = mem64[stack + frame.prev_st]
				invoke core_opt.mark_deleted
				t0 = mem64[stack + frame.chg]
				t0 += 1
				mem64[stack + frame.chg] = t0
			end
			goto .nx

			// ---- Rule S10: x64-mov-imm-alu-fold (`mov r, imm` / `xor r32, r32` + `<alu|cmp> dst, r` -> `<alu|cmp> dst, imm`) ----
			.try_imm_fold:
			a0 = mem64[stack + frame.o0]
			a1 = mem64[stack + frame.o1]
			t1:32 = mem8[a1 + x86_enc.XO_KIND]
			if t1 ~= x86_enc.XOP_REG then
				goto .nx
			end
			t0 = smem8[a1 + x86_enc.XO_RCLS]
			if t0 == x86_enc.XR_GP64 then
				t1 = 8
			elseif t0 == x86_enc.XR_GP32 then
				t1 = 4
			else
				goto .nx
			end
			mem64[stack + frame.rcls] = t0
			mem64[stack + frame.sz] = t1
			t1:32 = mem8[a1 + x86_enc.XO_RNUM]
			if t1 >=u 16 then
				goto .nx
			end
			if t1 == 4 then
				goto .nx
			end
			mem64[stack + frame.rnum] = t1
			// r must be dead after <op>
			addr.near @t0, advise.d_bit32_tbl
			t0:32 = mem32[t0 + t1 * 4]
			a2 = mem64[stack + frame.live_r]
			a2 &= t0
			if a2 ~= 0 then
				goto .nx
			end
			// Validate dst: REG of same class (!= r, != rsp) OR MEM of matching sz not referencing r
			t0:32 = mem8[a0 + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t1 = smem8[a0 + x86_enc.XO_RCLS]
				a2 = mem64[stack + frame.rcls]
				if t1 ~= a2 then
					goto .nx
				end
				t1:32 = mem8[a0 + x86_enc.XO_RNUM]
				a2 = mem64[stack + frame.rnum]
				if t1 == a2 then
					goto .nx
				end
				if t1 == 4 then
					goto .nx
				end
			elseif t0 == x86_enc.XOP_MEM then
				t1:32 = mem8[a0 + x86_enc.XO_SZHINT]
				a2 = mem64[stack + frame.sz]
				if t1 ~= a2 then
					goto .nx
				end
				a1 = mem64[stack + frame.rnum]
				invoke core_opt.x64_mem_uses_reg
				if r0 ~= 0 then
					goto .nx
				end
			else
				goto .nx
			end
			a0 = ctx
			a1 = idx
			invoke core_opt.find_prev_opt_sugar
			if r0 <s 0 then
				goto .nx
			end
			mem64[stack + frame.prev_st] = r1
			t0 = mem64[r1 + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .nx
			end
			mem64[stack + frame.prev_ins] = t0
			t1:32 = mem8[t0 + x86_enc.XI_LOCK]
			a2:32 = mem8[t0 + x86_enc.XI_REP]
			t1 |= a2
			if t1 ~= 0 then
				goto .nx
			end
			t1:32 = mem8[t0 + x86_enc.XI_NOPS]
			if t1 ~= 2 then
				goto .nx
			end
			// Case A: `xor r32, r32` -> imm = 0
			a0 = mem64[t0 + x86_enc.XI_MNEM]
			addr.near @a1, advise.d_xm_xor
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.prev_ins]
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				if t1 ~= x86_enc.XR_GP32 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
				a2 = mem64[stack + frame.rnum]
				if t1 ~= a2 then
					goto .nx
				end
				t0 += x86_enc.XO_SIZE
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				if t1 ~= x86_enc.XR_GP32 then
					goto .nx
				end
				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
				if t1 ~= a2 then
					goto .nx
				end
				r0 = 0
				goto .s10_apply
			end
			// Case B: `mov r, pure_imm`
			t0 = mem64[stack + frame.prev_ins]
			a0 = mem64[t0 + x86_enc.XI_MNEM]
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 == 0 then
				goto .nx
			end
			t0 = mem64[stack + frame.prev_ins]
			t0 += x86_enc.XI_OPS
			t1:32 = mem8[t0 + x86_enc.XO_KIND]
			if t1 ~= x86_enc.XOP_REG then
				goto .nx
			end
			t1:32 = mem8[t0 + x86_enc.XO_RNUM]
			a2 = mem64[stack + frame.rnum]
			if t1 ~= a2 then
				goto .nx
			end
			t1 = smem8[t0 + x86_enc.XO_RCLS]
			a2 = mem64[stack + frame.rcls]
			mem64[stack + frame.dst_r] = t1         // save prev_rcls
			if t1 ~= a2 then
				if a2 ~= x86_enc.XR_GP64 then
					goto .nx
				end
				if t1 ~= x86_enc.XR_GP32 then
					goto .nx
				end
			end
			t0 += x86_enc.XO_SIZE
			t1:32 = mem8[t0 + x86_enc.XO_KIND]
			if t1 == x86_enc.XOP_REG then
				// Rule S17e (alu/cmp): `mov r, s; <alu|cmp> dst, r` (r dead, same class, s != rsp) -> `<alu|cmp> dst, s`
				t1 = mem64[stack + frame.dst_r]
				a2 = mem64[stack + frame.rcls]
				if t1 == a2 then
					t1 = smem8[t0 + x86_enc.XO_RCLS]
					if t1 == a2 then
						t1:32 = mem8[t0 + x86_enc.XO_RNUM]
						if t1 <u 16 then
							if t1 ~= 4 then
								a0 = mem64[stack + frame.o1]
								mem8[a0 + x86_enc.XO_RNUM] = t1:32
								a0 = mem64[stack + frame.prev_st]
								invoke core_opt.mark_deleted
								t0 = mem64[stack + frame.chg]
								t0 += 1
								mem64[stack + frame.chg] = t0
								goto .nx
							end
						end
					end
				end
				goto .nx
			end
			if t1 ~= x86_enc.XOP_IMM then
				goto .nx
			end
			a0 = mem64[stack + frame.prev_st]
			a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
			invoke advise.eval_pure_i64
			if r1 == 0 then
				goto .nx
			end
			t0 = mem64[stack + frame.rcls]
			t1 = mem64[stack + frame.dst_r]
			if t0 == x86_enc.XR_GP64 then
				if t1 == x86_enc.XR_GP32 then
					r0:32 := r0:32                  // mov r32, imm zero-extends to 64-bit
				end
			end
			mem64[stack + frame.dst_r] = r0         // save val
			a0 := r0
			a1 = mem64[stack + frame.sz]
			invoke core_opt.imm_fits_store_sz
			if r0 == 0 then
				goto .nx
			end
			r0 = mem64[stack + frame.dst_r]
			.s10_apply:
			a0 := r0
			a1 = a0
			a1 >>>= 63
			a2 = mem64[st + sapphire.SN_LINE]
			a3 = mem64[st + sapphire.SN_FILE]
			invoke expr.make_int
			a1 = mem64[stack + frame.o1]
			t0 = x86_enc.XOP_IMM
			mem8[a1 + x86_enc.XO_KIND] = t0:32
			t0 = 0
			mem8[a1 + x86_enc.XO_RCLS] = t0:32
			mem8[a1 + x86_enc.XO_RNUM] = t0:32
			mem64[a1 + x86_enc.XO_BASE_CLS] = r0
			a0 = mem64[stack + frame.prev_st]
			invoke core_opt.mark_deleted
			t0 = mem64[stack + frame.chg]
			t0 += 1
			mem64[stack + frame.chg] = t0

			.nx:
			idx += 1
			goto .lp

			.done:
			r0 = mem64[stack + frame.chg]
		end
		ret
	end

align 4
// opt_a64_max_pass(arg0=AdviseCtx*) -> ret0=changes
// AArch64 address folding, pre/post-index pointer stepping (`--opt safe` & `--opt max`),
// and (`--opt max` only) A3 single-arm branchless `csel`
opt_a64_max_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, idx @ abi.s2, st @ abi.s3, ins @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, chg: u64, live_r: u64, o0: u64, o1: u64, o2: u64, prev_st: u64, prev_ins: u64, mn: u64, v0: u64, v1: u64, v2: u64, v3: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.slen] = t0
			t0 = 0
			mem64[stack + frame.chg] = t0
			idx = 0

			.lp:
			t0 = mem64[stack + frame.slen]
			if idx >=s t0 then
				goto .done
			end
			a0 = idx
			invoke core.stmt_ptr
			st = r0
			a0 := r0
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .nx
			end
			ins = mem64[st + sapphire.SN_ARG1]
			if ins == 0 then
				goto .nx
			end

			t0 = idx
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_LIVE_R]
			t1 >>= 32
			mem64[stack + frame.live_r] = t1

			t0 = mem64[ins + a64_enc.AI_MNEM]
			mem64[stack + frame.mn] = t0
			t0 = ins
			t0 += a64_enc.AI_OPS
			mem64[stack + frame.o0] = t0
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.o1] = t0
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.o2] = t0

			t0 = mem64[ins + a64_enc.AI_NOPS]

			// ---- 2-op rules: A3 (csel, --opt max only), A-addr-fold, & A1 (pre-index ld/st) ----
			if t0 == 2 then
				// Rule A3 (--opt max only): a64-csel-single (`b.<cc> .skip; mov Xd, Xs; .skip:` -> `csel Xd, Xd, Xs, <cc>`)
				// Strictly 64-bit RCLS_X only (32-bit csel Wd, Wd, Ws always clears upper 32 bits even when skipped!)
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[state + sapphire.ST_OPT_LEVEL]
					if t0 <u sapphire.OPT_LVL_MAX then
						goto .nx
					end
					a0 = sapphire.OPTSKIP_CMOV
					invoke core_opt.pass_enabled
					if r0 == 0 then
						goto .nx
					end
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					t1:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .nx
					end
					if t1 ~= a64_enc.AOP_REG then
						goto .nx
					end
					t0:32 = mem16[a0 + a64_enc.AO_A]
					t1:32 = mem16[a1 + a64_enc.AO_A]
					if t0 ~= a64_enc.RCLS_X then
						goto .nx
					end
					if t1 ~= a64_enc.RCLS_X then
						goto .nx
					end
					t0 = mem64[a0 + a64_enc.AO_B]
					t1 = mem64[a1 + a64_enc.AO_B]
					if t0 >=u 31 then
						goto .nx
					end
					if t1 >=u 31 then
						goto .nx
					end
					if t0 == t1 then
						goto .nx
					end
					mem64[stack + frame.v0] = t0    // d
					mem64[stack + frame.v1] = t1    // s
					a0 = ctx
					a1 = idx
					invoke core_opt.find_prev_opt_sugar
					if r0 <s 0 then
						goto .nx
					end
					mem64[stack + frame.prev_st] = r1
					t0 = mem64[r1 + sapphire.SN_ARG1]
					if t0 == 0 then
						goto .nx
					end
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 ~= 1 then
						goto .nx
					end
					mem64[stack + frame.prev_ins] = t0
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					t1:32 = mem8[a0]
					if t1:32 ~= 'b' then
						goto .nx
					end
					t1:32 = mem8[a0 + 1]
					if t1:32 ~= '.' then
						goto .nx
					end
					a0 += 2
					invoke a64_enc.parse_cond
					if r0 <s 0 then
						goto .nx
					end
					if r0 >=s 14 then
						goto .nx
					end
					mem64[stack + frame.v2] = r0    // cond (0..13)
					t0 = mem64[stack + frame.prev_ins]
					t0 += a64_enc.AI_OPS
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_IMM then
						goto .nx
					end
					a0 = ctx
					a1 = idx
					a2 = mem64[t0 + a64_enc.AO_E]
					invoke core_opt.is_branch_to_next
					if r0 == 0 then
						goto .nx
					end
					// Grow ins to 4 ops: `csel Xd, Xd, Xs, cond`
					a0 = st
					a1 = ins
					a2 = 4
					invoke core_opt.grow_a64_insn
					ins = r0
					addr.near @t0, advise.d_m_csel
					mem64[ins + a64_enc.AI_MNEM] = t0
					t1 = mem64[st + sapphire.SN_LINE]
					a0 = ins
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					t0 = a64_enc.AOP_REG
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					mem64[a0 + a64_enc.AO_LINE] = t1
					t0 = a64_enc.RCLS_X
					mem16[a0 + a64_enc.AO_A] = t0:32
					t0 = mem64[stack + frame.v0]    // Rn = Xd (when cc true)
					mem64[a0 + a64_enc.AO_B] = t0
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_REG
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					mem64[a0 + a64_enc.AO_LINE] = t1
					t0 = a64_enc.RCLS_X
					mem16[a0 + a64_enc.AO_A] = t0:32
					t0 = mem64[stack + frame.v1]    // Rm = Xs (when cc false)
					mem64[a0 + a64_enc.AO_B] = t0
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_COND
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					mem64[a0 + a64_enc.AO_LINE] = t1
					t0 = mem64[stack + frame.v2]    // cond
					mem16[a0 + a64_enc.AO_A] = t0:32
					a0 = mem64[stack + frame.prev_st]
					invoke core_opt.mark_deleted
					a0 = sapphire.OS_CMOV
					a1 = 1
					invoke core_opt.stats_add
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
					goto .nx
				end

				// Rule A-addr-fold & Rule A1: `add t, base, idx|#imm; ldr|str r, [t]` -> `ldr|str r, [base, idx|#imm]`
				// and `add|sub base, base, #imm; ldr|str r, [base]` -> `ldr|str r, [base, #imm]!`
				a0 = mem64[stack + frame.mn]
				addr.near @a1, core_opt.opt_a64_ldst_tbl
				invoke a64_enc.lookup_tbl
				if r0 ~= 0 then
					mem64[stack + frame.v3] = r1    // bit4=is_load, low4=access_sz (0=>4 if W else 8)
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					t1:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .nx
					end
					t0:32 = mem16[a0 + a64_enc.AO_A]
					if t0 ~= a64_enc.RCLS_X then
						if t0 ~= a64_enc.RCLS_W then
							goto .nx
						end
					end
					if t1 ~= a64_enc.AOP_MEM then
						goto .nx
					end
					t0:32 = mem16[a1 + a64_enc.AO_A]
					if t0 ~= a64_enc.AMEM_OFF then
						goto .nx
					end
					t0 = mem64[a1 + a64_enc.AO_B]   // base (t)
					if t0 >=u 31 then
						goto .nx                    // exclude sp (handled by frame rule)
					end
					mem64[stack + frame.v0] = t0    // base / t
					t1 = mem64[a0 + a64_enc.AO_B]   // rt
					mem64[stack + frame.v2] = t1    // rt
					// Offset must be 0
					t1 = mem64[a1 + a64_enc.AO_E]
					if t1 ~= 0 then
						a0 = st
						a1 = t1
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .nx
						end
						if r0 ~= 0 then
							goto .nx
						end
					end
					a0 = ctx
					a1 = idx
					invoke core_opt.find_prev_opt_sugar
					if r0 <s 0 then
						goto .nx
					end
					mem64[stack + frame.prev_st] = r1
					t0 = mem64[r1 + sapphire.SN_ARG1]
					if t0 == 0 then
						goto .nx
					end
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 ~= 3 then
						goto .nx
					end
					mem64[stack + frame.prev_ins] = t0
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_add
					invoke sys.streq
					if r0 ~= 0 then
						// First try Rule A-addr-fold: `add t, base, idx|#imm; ldr|str rt, [t]`
						// Sound iff (is_load && rt == t) OR (rt != t && t dead after curr)!
						t0 = mem64[stack + frame.v0]            // t
						t1 = mem64[stack + frame.v2]            // rt
						a2 = mem64[stack + frame.v3]            // tbl flags
						a3 = 0                                  // can_fold = 0
						if t0 == t1 then
							a2 &= 16                            // is_load
							if a2 ~= 0 then
								a3 = 1
							end
						else
							addr.near @a0, advise.d_bit32_tbl
							a0:32 = mem32[a0 + t0 * 4]
							a1 = mem64[stack + frame.live_r]
							a1 &= a0
							if a1 == 0 then
								a3 = 1
							end
						end
						if a3 ~= 0 then
							t0 = mem64[stack + frame.prev_ins]
							t0 += a64_enc.AI_OPS
							t1:32 = mem16[t0 + a64_enc.AO_KIND]
							if t1 == a64_enc.AOP_REG then
								t1:32 = mem16[t0 + a64_enc.AO_A]
								if t1 == a64_enc.RCLS_X then
									t1 = mem64[t0 + a64_enc.AO_B]
									a2 = mem64[stack + frame.v0]
									if t1 == a2 then
										// prev.o1 = base (RCLS_X < 31 or RCLS_SP == 31)
										t0 += a64_enc.AO_SIZE
										t1:32 = mem16[t0 + a64_enc.AO_KIND]
										if t1 == a64_enc.AOP_REG then
											t1:32 = mem16[t0 + a64_enc.AO_A]
											a2 = mem64[t0 + a64_enc.AO_B]
											if t1 == a64_enc.RCLS_X then
												if a2 >=u 31 then
													goto .a_af_skip
												end
											elseif t1 == a64_enc.RCLS_SP then
												a2 = 31
											else
												goto .a_af_skip
											end
											mem64[stack + frame.v1] = a2    // new_base
											// prev.o2 = idx (RCLS_X < 31) or imm
											t0 += a64_enc.AO_SIZE
											t1:32 = mem16[t0 + a64_enc.AO_KIND]
											if t1 == a64_enc.AOP_REG then
												t1:32 = mem16[t0 + a64_enc.AO_A]
												if t1 == a64_enc.RCLS_X then
													a3 = mem64[t0 + a64_enc.AO_B]
													if a3 <u 31 then
														// Rewrite curr.o1 -> AMEM_REG `[new_base, idx]`!
														a1 = mem64[stack + frame.o1]
														t0 = a64_enc.AMEM_REG
														mem16[a1 + a64_enc.AO_A] = t0:32
														t0 = mem64[stack + frame.v1]
														mem64[a1 + a64_enc.AO_B] = t0
														t0 = a64_enc.RCLS_X
														mem16[a1 + a64_enc.AO_C] = t0:32
														mem8[a1 + a64_enc.AO_D] = a3:32
														t0 = 0
														mem64[a1 + a64_enc.AO_E] = t0
														mem8[a1 + a64_enc.AO_F] = t0:32
														mem64[a1 + a64_enc.AO_G] = t0
														a0 = mem64[stack + frame.prev_st]
														invoke core_opt.mark_deleted
														t0 = mem64[stack + frame.chg]
														t0 += 1
														mem64[stack + frame.chg] = t0
														goto .nx
													end
												end
											elseif t1 == a64_enc.AOP_IMM then
												a0 = mem64[stack + frame.prev_st]
												a1 = mem64[t0 + a64_enc.AO_E]
												invoke advise.eval_pure_i64
												if r1 ~= 0 then
													if r0 >=s 0 then
														// Compute access_sz: tbl & 15, or 4 (W) / 8 (X) if 0
														a2 = mem64[stack + frame.v3]
														a2 &= 15
														if a2 == 0 then
															a3 = mem64[stack + frame.o0]
															t0:32 = mem16[a3 + a64_enc.AO_A]
															if t0 == a64_enc.RCLS_W then
																a2 = 4
															elseif t0 == a64_enc.RCLS_X then
																a2 = 8
															else
																goto .a_af_skip
															end
														end
														// Check aligned to access_sz and scaled <= 4095
														t0 = a2
														t0 -= 1
														t0 &= r0
														if t0 == 0 then
															t1 = 4095
															t1 *= a2
															if r0 <=u t1 then
																a0 := r0
																a1 = 0
																a2 = mem64[st + sapphire.SN_LINE]
																a3 = mem64[st + sapphire.SN_FILE]
																invoke expr.make_int
																a1 = mem64[stack + frame.o1]
																t0 = mem64[stack + frame.v1]
																mem64[a1 + a64_enc.AO_B] = t0
																mem64[a1 + a64_enc.AO_E] = r0
																a0 = mem64[stack + frame.prev_st]
																invoke core_opt.mark_deleted
																t0 = mem64[stack + frame.chg]
																t0 += 1
																mem64[stack + frame.chg] = t0
																goto .nx
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
						.a_af_skip:
						// Fall through to Rule A1 pre-index writeback (requires base != rt!)
						t0 = mem64[stack + frame.v0]
						t1 = mem64[stack + frame.v2]
						if t0 == t1 then
							goto .nx
						end
						t0 = 0                      // is_sub = 0
						goto .a1_chk_addsub
					end
					t0 = mem64[stack + frame.v0]
					t1 = mem64[stack + frame.v2]
					if t0 == t1 then
						goto .nx
					end
					t0 = mem64[stack + frame.prev_ins]
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_sub
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 1                      // is_sub = 1
						.a1_chk_addsub:
						mem64[stack + frame.v1] = t0
						t0 = mem64[stack + frame.prev_ins]
						t0 += a64_enc.AI_OPS
						t1:32 = mem16[t0 + a64_enc.AO_KIND]
						if t1 ~= a64_enc.AOP_REG then
							goto .nx
						end
						t1:32 = mem16[t0 + a64_enc.AO_A]
						if t1 ~= a64_enc.RCLS_X then
							goto .nx
						end
						t1 = mem64[t0 + a64_enc.AO_B]
						a2 = mem64[stack + frame.v0]
						if t1 ~= a2 then
							goto .nx
						end
						t0 += a64_enc.AO_SIZE
						t1:32 = mem16[t0 + a64_enc.AO_KIND]
						if t1 ~= a64_enc.AOP_REG then
							goto .nx
						end
						t1:32 = mem16[t0 + a64_enc.AO_A]
						if t1 ~= a64_enc.RCLS_X then
							goto .nx
						end
						t1 = mem64[t0 + a64_enc.AO_B]
						if t1 ~= a2 then
							goto .nx
						end
						t0 += a64_enc.AO_SIZE
						t1:32 = mem16[t0 + a64_enc.AO_KIND]
						if t1 ~= a64_enc.AOP_IMM then
							goto .nx
						end
						a0 = mem64[stack + frame.prev_st]
						a1 = mem64[t0 + a64_enc.AO_E]
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .nx
						end
						t0 = mem64[stack + frame.v1]
						if t0 ~= 0 then
							r0 = -r0
						end
						if r0 == 0 then
							goto .nx
						end
						t0 = -256
						if r0 <s t0 then
							goto .nx
						end
						if r0 >s 255 then
							goto .nx
						end
						a0 := r0
						a1 = a0
						a1 >>>= 63
						a2 = mem64[st + sapphire.SN_LINE]
						a3 = mem64[st + sapphire.SN_FILE]
						invoke expr.make_int
						a1 = mem64[stack + frame.o1]
						t0 = a64_enc.AMEM_PRE
						mem16[a1 + a64_enc.AO_A] = t0:32
						mem64[a1 + a64_enc.AO_E] = r0
						a0 = mem64[stack + frame.prev_st]
						invoke core_opt.mark_deleted
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
				end
				goto .nx
			end

			// ---- Rule A2: a64-postidx-ldst (`ldr|str r, [base]; add|sub base, base, #imm` -> `ldr|str r, [base], #imm`) ----
			if t0 ~= 3 then
				goto .nx
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_add
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 0
				goto .a2_chk
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_sub
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 1
				.a2_chk:
				mem64[stack + frame.v1] = t0        // is_sub
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				a2 = mem64[stack + frame.o2]
				t0:32 = mem16[a0 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_REG then
					goto .nx
				end
				t0:32 = mem16[a1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_REG then
					goto .nx
				end
				t0:32 = mem16[a2 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_IMM then
					goto .nx
				end
				t0:32 = mem16[a0 + a64_enc.AO_A]
				if t0 ~= a64_enc.RCLS_X then
					goto .nx
				end
				t0:32 = mem16[a1 + a64_enc.AO_A]
				if t0 ~= a64_enc.RCLS_X then
					goto .nx
				end
				t0 = mem64[a0 + a64_enc.AO_B]
				t1 = mem64[a1 + a64_enc.AO_B]
				if t0 ~= t1 then
					goto .nx
				end
				if t0 >=u 31 then
					goto .nx
				end
				mem64[stack + frame.v0] = t0        // base
				a0 = st
				a1 = mem64[a2 + a64_enc.AO_E]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .nx
				end
				t0 = mem64[stack + frame.v1]
				if t0 ~= 0 then
					r0 = -r0
				end
				if r0 == 0 then
					goto .nx
				end
				t0 = -256
				if r0 <s t0 then
					goto .nx
				end
				if r0 >s 255 then
					goto .nx
				end
				mem64[stack + frame.v2] = r0        // signed_imm
				a0 = ctx
				a1 = idx
				invoke core_opt.find_prev_opt_sugar
				if r0 <s 0 then
					goto .nx
				end
				mem64[stack + frame.prev_st] = r1
				t0 = mem64[r1 + sapphire.SN_ARG1]
				if t0 == 0 then
					goto .nx
				end
				t1 = mem64[t0 + a64_enc.AI_NOPS]
				if t1 ~= 2 then
					goto .nx
				end
				mem64[stack + frame.prev_ins] = t0
				a0 = mem64[t0 + a64_enc.AI_MNEM]
				addr.near @a1, core_opt.opt_a64_ldst_tbl
				invoke a64_enc.lookup_tbl
				if r0 == 0 then
					goto .nx
				end
				t0 = mem64[stack + frame.prev_ins]
				t0 += a64_enc.AI_OPS
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_REG then
					goto .nx
				end
				t1 = mem64[t0 + a64_enc.AO_B]       // rt
				a2 = mem64[stack + frame.v0]        // base
				if t1 == a2 then
					goto .nx                        // ARMv8 writeback UNPREDICTABLE if Rt == Rn!
				end
				t0 += a64_enc.AO_SIZE               // prev.o1 = [mem]
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_MEM then
					goto .nx
				end
				t1:32 = mem16[t0 + a64_enc.AO_A]
				if t1 ~= a64_enc.AMEM_OFF then
					goto .nx
				end
				t1 = mem64[t0 + a64_enc.AO_B]
				if t1 ~= a2 then
					goto .nx
				end
				t1 = mem64[t0 + a64_enc.AO_E]
				if t1 ~= 0 then
					a0 = mem64[stack + frame.prev_st]
					a1 = t1
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .nx
					end
					if r0 ~= 0 then
						goto .nx
					end
				end
				a0 = mem64[stack + frame.v2]
				a1 = a0
				a1 >>>= 63
				a2 = mem64[st + sapphire.SN_LINE]
				a3 = mem64[st + sapphire.SN_FILE]
				invoke expr.make_int
				t0 = mem64[stack + frame.prev_ins]
				t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				t1 = a64_enc.AMEM_POST
				mem16[t0 + a64_enc.AO_A] = t1:32
				mem64[t0 + a64_enc.AO_E] = r0
				a0 = st
				invoke core_opt.mark_deleted
				t0 = mem64[stack + frame.chg]
				t0 += 1
				mem64[stack + frame.chg] = t0
			end

			.nx:
			idx += 1
			goto .lp

			.done:
			r0 = mem64[stack + frame.chg]
		end
		ret
	end
