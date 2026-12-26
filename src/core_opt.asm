// Sapphire CFG-Liveness-Proven Peephole Optimizer (`--opt safe`) — portable assembly
// Runs deterministic, strictly semantics-preserving rewrites over compiler-lowered
// portable `do` statements (`SN_SUGAR == 1` or `2`; never mutates raw `SN_SUGAR == 0`
// or user-authored `if_arch`/`if_abi` native arms `SN_SUGAR == 3`).
// Every rewrite is gated on converged `advise.build_cfg` register & flag liveness and
// single-entry basic-block adjacency, and verified post-pass by `advise_contracts`.

// ARMv8 `tbz`/`tbnz` signed 14-bit word offset ISA limit: +-8191 instructions (+-32764 B < +-32 KiB)
OPT_A64_TBZ_MAX_INSNS    = 8191
// ARMv8 `b.cc`/`cbz`/`cbnz` signed 19-bit word offset ISA limit: +-262143 instructions (+-1 MiB)
OPT_A64_COND19_MAX_INSNS = 262143
// Maximum payload instructions (excluding terminating `ret`) for `--opt max` leaf inlining
OPT_TINY_INLINE_MAX_INSNS = 8

// ============================================================================
// Portable Contracts (all routines proven on both sysv_x64 and aapcs64)
// ============================================================================

contract mark_deleted
	inputs    abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract is_opt_sugar
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract find_prev_opt_sugar
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract is_branch_to_next
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract a64_tbz_range_ok
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract x64_mem_uses_reg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract a64_mem_uses_reg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract imm_fits_store_sz
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(old(abi.arg1) == 8, if(sext32(old(abi.arg0)) == old(abi.arg0), 1, 0), if(old(abi.arg1) == 4, if((old(abi.arg0) >> 32) == 0 || sext32(old(abi.arg0)) == old(abi.arg0), 1, 0), if(old(abi.arg1) == 2, if((old(abi.arg0) >> 16) == 0 || sext16(old(abi.arg0)) == old(abi.arg0), 1, 0), if(old(abi.arg1) == 1, if((old(abi.arg0) >> 8) == 0 || sext8(old(abi.arg0)) == old(abi.arg0), 1, 0), 0))))
end

contract grow_a64_insn
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract opt_x64_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract opt_a64_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract refine_opt_flag_liveness
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract refine_opt_reg_liveness
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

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

contract _x64_insn_chk_lowreg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _x64_insn_rename_reg
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract opt_x64_lowreg_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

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

contract run_opt_stream
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_opt
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Core Helpers
// ============================================================================

align 4
// mark_deleted(arg0=Stmt*) — turn statement into 0-byte STMT_ANCHOR preserving indices
mark_deleted:
	do
		let st @ abi.arg0, t0 @ abi.t0
		t0 = sapphire.STMT_ANCHOR
		mem32[st + sapphire.SN_KIND] = t0:32
		t0 = -1
		mem64[st + sapphire.SN_ARG1] = t0
		t0 = 0
		mem64[st + sapphire.SN_ARG2] = t0
		mem64[st + sapphire.SN_SIZE_B] = t0
		ret
	end

align 4
// is_opt_sugar(arg0=Stmt*) -> ret0=1 iff 64-bit compiler-lowered portable STMT_INSN
is_opt_sugar:
	do
		let st @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0:32 = mem32[st + sapphire.SN_KIND]
		if t0 ~= sapphire.STMT_INSN then
			r0 = 0
			ret
		end
		t0:32 = mem16[st + sapphire.SN_BITS]
		if t0 ~= 64 then
			r0 = 0
			ret
		end
		t0:32 = mem16[st + sapphire.SN_SUGAR]
		if t0 == 1 then
			r0 = 1
			ret
		end
		if t0 == 2 then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

align 4
// find_prev_opt_sugar(arg0=AdviseCtx*, arg1=idx) -> ret0=prev_idx(-1 if none), ret1=prev_stmt(0 if none)
find_prev_opt_sugar:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let prev_i @ abi.s0, prev_st @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			invoke advise.find_single_entry_prev_insn
			if r0 <s 0 then
				r0 = -1
				r1 = 0
				goto .ret
			end
			prev_i = r0
			a0 := r0
			invoke core.stmt_ptr
			prev_st = r0
			a0 := r0
			invoke is_opt_sugar
			if r0 == 0 then
				r0 = -1
				r1 = 0
				goto .ret
			end
			r0 = prev_i
			r1 = prev_st
			.ret:
		end
		ret
	end

align 4
// is_branch_to_next(arg0=AdviseCtx*, arg1=idx, arg2=tgt_expr) -> ret0=1 iff tgt resolves to immediate next insn
is_branch_to_next:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, idx @ abi.s1, tgt @ abi.s2, t_idx @ abi.s3, gap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			idx = a1
			tgt = a2
			a0 = idx
			invoke core.stmt_ptr
			a0 := r0
			a1 = tgt
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				r0 = 0
				goto .ret
			end
			t0 = mem64[ctx + advise.AC_SYM2STMT]
			t_idx = mem64[t0 + r0 * 8]
			if t_idx <=s idx then
				r0 = 0
				goto .ret
			end
			gap = idx
			gap += 1
			while gap <s t_idx do
				a0 = gap
				invoke core.stmt_ptr
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 ~= 0 then
					if t0 ~= sapphire.STMT_ANCHOR then
						r0 = 0
						goto .ret
					end
				end
				gap += 1
			end
			r0 = 1
			.ret:
		end
		ret
	end

align 4
// a64_tbz_range_ok(arg0=AdviseCtx*, arg1=idx, arg2=tgt_expr) -> ret0=1 iff guaranteed strictly inside +-32 KiB ISA limit
a64_tbz_range_ok:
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
					movi @t0, OPT_A64_TBZ_MAX_INSNS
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
// x64_mem_uses_reg(arg0=X86Op*, arg1=rnum) -> ret0=1 if mem op uses rnum as base or index
x64_mem_uses_reg:
	do
		let op @ abi.arg0, rnum @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[op + x86_enc.XO_BASE_CLS]
		if t0 ~= 0 then
			t1 = mem64[op + x86_enc.XO_BASE_NUM]
			if t1 == rnum then
				r0 = 1
				ret
			end
		end
		t0:32 = mem8[op + x86_enc.XO_IDX_CLS]
		if t0 ~= 0 then
			t1:32 = mem8[op + x86_enc.XO_IDX_NUM]
			if t1 == rnum then
				r0 = 1
				ret
			end
		end
		r0 = 0
		ret
	end

align 4
// a64_mem_uses_reg(arg0=A64Op*, arg1=rnum) -> ret0=1 if mem op uses rnum as base or index
a64_mem_uses_reg:
	do
		let op @ abi.arg0, rnum @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[op + a64_enc.AO_B]
		if t0 == rnum then
			r0 = 1
			ret
		end
		t0:32 = mem16[op + a64_enc.AO_A]
		if t0 == a64_enc.AMEM_REG then
			t1:32 = mem8[op + a64_enc.AO_D]
			if t1 == rnum then
				r0 = 1
				ret
			end
		elseif t0 == a64_enc.AMEM_POST_REG then
			t1:32 = mem8[op + a64_enc.AO_D]
			if t1 == rnum then
				r0 = 1
				ret
			end
		end
		r0 = 0
		ret
	end

align 4
// imm_fits_store_sz(arg0=val_i64, arg1=sz_bytes(1|2|4|8)) -> ret0=1|0
imm_fits_store_sz:
	do
		let val @ abi.arg0, sz @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if sz == 8 then
			// x86-64 `mov qword [mem], imm32` sign-extends imm32
			t0 = sext32(val)
			if t0 == val then
				r0 = 1
			else
				r0 = 0
			end
			ret
		end
		if sz == 4 then
			t0 = val
			t0 >>= 32
			if t0 == 0 then
				r0 = 1
				ret
			end
			t0 = sext32(val)
			if t0 == val then
				r0 = 1
			else
				r0 = 0
			end
			ret
		end
		if sz == 2 then
			t0 = val
			t0 >>= 16
			if t0 == 0 then
				r0 = 1
				ret
			end
			t0 = sext16(val)
			if t0 == val then
				r0 = 1
			else
				r0 = 0
			end
			ret
		end
		if sz == 1 then
			t0 = val
			t0 >>= 8
			if t0 == 0 then
				r0 = 1
				ret
			end
			t0 = sext8(val)
			if t0 == val then
				r0 = 1
			else
				r0 = 0
			end
			ret
		end
		r0 = 0
		ret
	end

align 4
// grow_a64_insn(arg0=Stmt*, arg1=old_A64Insn*, arg2=new_nops) -> ret0=new_A64Insn*
// Allocates a fresh A64Insn sized for new_nops, copies existing header+ops, updates st->SN_ARG1.
grow_a64_insn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, old @ abi.s1, nnops @ abi.s2, cpy_b @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st = a0
			old = a1
			nnops = a2
			t0 = mem64[old + a64_enc.AI_NOPS]
			t1 = a64_enc.AO_SIZE
			cpy_b = t0
			cpy_b *= t1
			cpy_b += a64_enc.AI_OPS
			a0 = nnops
			a0 *= t1
			a0 += a64_enc.AI_OPS
			invoke sys.alloc
			t0 = 0
			while t0 <u cpy_b do
				t1 = mem64[old + t0]
				mem64[r0 + t0] = t1
				t0 += 8
			end
			mem64[r0 + a64_enc.AI_NOPS] = nnops
			mem64[st + sapphire.SN_ARG1] = r0
		end
		ret
	end

// ============================================================================
// x86-64 Proven Peephole Pass
// ============================================================================

align 4
// opt_x64_pass(arg0=AdviseCtx*) -> ret0=changes_count
opt_x64_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, idx @ abi.s2, st @ abi.s3, ins @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, chg: u64, live_f: u64, live_r: u64, o0: u64, o1: u64, prev_st: u64, prev_ins: u64, mn: u64, pmn: u64, dst_r: u64, src_r: u64, imm_v: u64, kind: u64), align 16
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
			invoke is_opt_sugar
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

			// Fetch live_out_f (hi32 of CF_LIVE_F) and live_out_r (hi32 of CF_LIVE_R)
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

			// ---- Rule 4: x64-jmp-to-next (`jmp target` -> delete) ----
			t0:32 = mem8[ins + x86_enc.XI_NOPS]
			if t0 == 1 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.xm_jmp
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.o0]
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_IMM then
						t1:32 = mem8[t0 + x86_enc.XO_BRHINT]
						if t1 == 0 then
							a0 = ctx
							a1 = idx
							a2 = mem64[t0 + x86_enc.XO_BASE_CLS]
							invoke is_branch_to_next
							if r0 ~= 0 then
								a0 = st
								invoke mark_deleted
								t0 = mem64[stack + frame.chg]
								t0 += 1
								mem64[stack + frame.chg] = t0
							end
						end
					end
				end
				goto .nx
			end

			if t0 ~= 2 then
				goto .nx
			end

			// ---- `mov ...` rules: zero-idiom, self-mov64, mov-imm-store ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]

				// Rule 1: x64-zero-idiom (`mov r32/r64, 0` -> `xor r32, r32` when RFLAGS dead)
				if t0 == x86_enc.XOP_REG then
					if t1 == x86_enc.XOP_IMM then
						t0 = mem64[stack + frame.live_f]
						if t0 == 0 then
							t0 = smem8[a0 + x86_enc.XO_RCLS]
							if t0 == x86_enc.XR_GP32 then
								goto .x_zi_chk
							end
							if t0 == x86_enc.XR_GP64 then
								.x_zi_chk:
								t1:32 = mem8[a0 + x86_enc.XO_RNUM]
								if t1 <u 16 then
									mem64[stack + frame.dst_r] = t1
									a0 = st
									a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
									invoke advise.eval_pure_i64
									if r1 ~= 0 then
										if r0 == 0 then
											addr.near @t0, advise.d_xm_xor
											mem64[ins + x86_enc.XI_MNEM] = t0
											a0 = mem64[stack + frame.o0]
											t0 = x86_enc.XR_GP32
											mem8[a0 + x86_enc.XO_RCLS] = t0:32
											a1 = mem64[stack + frame.o1]
											t1 = x86_enc.XOP_REG
											mem8[a1 + x86_enc.XO_KIND] = t1:32
											mem8[a1 + x86_enc.XO_RCLS] = t0:32
											t1 = mem64[stack + frame.dst_r]
											mem8[a1 + x86_enc.XO_RNUM] = t1:32
											t0 = 0
											mem64[a1 + x86_enc.XO_BASE_CLS] = t0
											t0 = mem64[stack + frame.chg]
											t0 += 1
											mem64[stack + frame.chg] = t0
										end
									end
								end
							end
						end
						goto .nx
					end

					// Rule 2: x64-self-mov64 (`mov r64, r64` -> delete)
					// Rule 2b: x64-zext32-fold (`<op> r32/r64, ...; mov r32, r32` -> delete or narrow to 32-bit)
					if t1 == x86_enc.XOP_REG then
						t0 = smem8[a0 + x86_enc.XO_RCLS]
						t1 = smem8[a1 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP64 then
							if t1 == x86_enc.XR_GP64 then
								t0:32 = mem8[a0 + x86_enc.XO_RNUM]
								t1:32 = mem8[a1 + x86_enc.XO_RNUM]
								if t0 == t1 then
									a0 = st
									invoke mark_deleted
									t0 = mem64[stack + frame.chg]
									t0 += 1
									mem64[stack + frame.chg] = t0
								end
							end
						elseif t0 == x86_enc.XR_GP32 then
							if t1 == x86_enc.XR_GP32 then
								t0:32 = mem8[a0 + x86_enc.XO_RNUM]
								t1:32 = mem8[a1 + x86_enc.XO_RNUM]
								if t0 == t1 then
									if t0 ~= 4 then
										mem64[stack + frame.dst_r] = t0
										a0 = ctx
										a1 = idx
										invoke find_prev_opt_sugar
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
														mem64[stack + frame.pmn] = a0
														t0 += x86_enc.XI_OPS
														t1:32 = mem8[t0 + x86_enc.XO_KIND]
														if t1 == x86_enc.XOP_REG then
															t1:32 = mem8[t0 + x86_enc.XO_RNUM]
															a2 = mem64[stack + frame.dst_r]
															if t1 == a2 then
																t1 = smem8[t0 + x86_enc.XO_RCLS]
																if t1 == x86_enc.XR_GP32 then
																	// Already 32-bit zero-extended by prev!
																	a0 = mem64[stack + frame.pmn]
																	addr.near @a1, opt_x64_zext32_32b_tbl
																	invoke a64_enc.lookup_tbl
																	if r0 ~= 0 then
																		a0 = st
																		invoke mark_deleted
																		t0 = mem64[stack + frame.chg]
																		t0 += 1
																		mem64[stack + frame.chg] = t0
																		goto .nx
																	end
																elseif t1 == x86_enc.XR_GP64 then
																	// Case A: `mov d64, s64|[mem64]` + `mov d32, d32` -> 32-bit mov (flags untouched)
																	a0 = mem64[stack + frame.pmn]
																	addr.near @a1, advise.m_mov
																	invoke sys.streq
																	if r0 ~= 0 then
																		t0 = mem64[stack + frame.prev_ins]
																		t0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
																		t1:32 = mem8[t0 + x86_enc.XO_KIND]
																		if t1 == x86_enc.XOP_REG then
																			t1 = smem8[t0 + x86_enc.XO_RCLS]
																			if t1 == x86_enc.XR_GP64 then
																				t1 = x86_enc.XR_GP32
																				mem8[t0 + x86_enc.XO_RCLS] = t1:32
																				t0 = mem64[stack + frame.prev_ins]
																				t0 += x86_enc.XI_OPS
																				mem8[t0 + x86_enc.XO_RCLS] = t1:32
																				a0 = st
																				invoke mark_deleted
																				t0 = mem64[stack + frame.chg]
																				t0 += 1
																				mem64[stack + frame.chg] = t0
																				goto .nx
																			end
																		elseif t1 == x86_enc.XOP_MEM then
																			t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
																			if t1 == 8 then
																				t1 = 4
																				mem8[t0 + x86_enc.XO_SZHINT] = t1:32
																				t0 = mem64[stack + frame.prev_ins]
																				t0 += x86_enc.XI_OPS
																				t1 = x86_enc.XR_GP32
																				mem8[t0 + x86_enc.XO_RCLS] = t1:32
																				a0 = st
																				invoke mark_deleted
																				t0 = mem64[stack + frame.chg]
																				t0 += 1
																				mem64[stack + frame.chg] = t0
																				goto .nx
																			end
																		end
																	end
																	// Case B: `and d64, imm31` + `mov d32, d32` -> delete zext32 (upper 33 bits already 0!)
																	a0 = mem64[stack + frame.pmn]
																	addr.near @a1, advise.m_and
																	invoke sys.streq
																	if r0 ~= 0 then
																		t0 = mem64[stack + frame.prev_ins]
																		t0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
																		t1:32 = mem8[t0 + x86_enc.XO_KIND]
																		if t1 == x86_enc.XOP_IMM then
																			a0 = mem64[stack + frame.prev_st]
																			a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
																			invoke advise.eval_pure_i64
																			if r1 ~= 0 then
																				t0 = r0
																				t0 >>= 31
																				if t0 == 0 then
																					a0 = st
																					invoke mark_deleted
																					t0 = mem64[stack + frame.chg]
																					t0 += 1
																					mem64[stack + frame.chg] = t0
																					goto .nx
																				end
																			end
																		end
																	end
																	// Case B2: `shr d64, imm` (32..63) + `mov d32, d32` -> delete zext32 (upper 32 bits already 0!)
																	a0 = mem64[stack + frame.pmn]
																	addr.near @a1, advise.d_xm_shr
																	invoke sys.streq
																	if r0 ~= 0 then
																		t0 = mem64[stack + frame.prev_ins]
																		t0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
																		t1:32 = mem8[t0 + x86_enc.XO_KIND]
																		if t1 == x86_enc.XOP_IMM then
																			a0 = mem64[stack + frame.prev_st]
																			a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
																			invoke advise.eval_pure_i64
																			if r1 ~= 0 then
																				if r0 >=u 32 then
																					if r0 <u 64 then
																						a0 = st
																						invoke mark_deleted
																						t0 = mem64[stack + frame.chg]
																						t0 += 1
																						mem64[stack + frame.chg] = t0
																						goto .nx
																					end
																				end
																			end
																		end
																	end
																	// Case C: 64-bit ALU/imul/shl(<32) + `mov d32, d32` (when RFLAGS dead) -> 32-bit op
																	t0 = mem64[stack + frame.live_f]
																	if t0 == 0 then
																		a0 = mem64[stack + frame.pmn]
																		addr.near @a1, opt_x64_zext32_alu_tbl
																		invoke a64_enc.lookup_tbl
																		if r0 ~= 0 then
																			mem64[stack + frame.kind] = r1    // 1=alu, 2=imul, 3=shl
																			t0 = mem64[stack + frame.prev_ins]
																			t0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
																			t1:32 = mem8[t0 + x86_enc.XO_KIND]
																			if r1 == 3 then
																				// shl d64, imm (0..31) -> shl d32, imm
																				if t1 == x86_enc.XOP_IMM then
																					a0 = mem64[stack + frame.prev_st]
																					a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
																					invoke advise.eval_pure_i64
																					if r1 ~= 0 then
																						if r0 >=u 1 then
																							if r0 <u 32 then
																								t0 = mem64[stack + frame.prev_ins]
																								t0 += x86_enc.XI_OPS
																								t1 = x86_enc.XR_GP32
																								mem8[t0 + x86_enc.XO_RCLS] = t1:32
																								a0 = st
																								invoke mark_deleted
																								t0 = mem64[stack + frame.chg]
																								t0 += 1
																								mem64[stack + frame.chg] = t0
																								goto .nx
																							end
																						end
																					end
																				end
																			else
																				if t1 == x86_enc.XOP_REG then
																					t1 = smem8[t0 + x86_enc.XO_RCLS]
																					if t1 == x86_enc.XR_GP64 then
																						t1 = x86_enc.XR_GP32
																						mem8[t0 + x86_enc.XO_RCLS] = t1:32
																						t0 = mem64[stack + frame.prev_ins]
																						t0 += x86_enc.XI_OPS
																						mem8[t0 + x86_enc.XO_RCLS] = t1:32
																						a0 = st
																						invoke mark_deleted
																						t0 = mem64[stack + frame.chg]
																						t0 += 1
																						mem64[stack + frame.chg] = t0
																						goto .nx
																					end
																				elseif t1 == x86_enc.XOP_MEM then
																					t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
																					if t1 == 8 then
																						t1 = 4
																						mem8[t0 + x86_enc.XO_SZHINT] = t1:32
																						t0 = mem64[stack + frame.prev_ins]
																						t0 += x86_enc.XI_OPS
																						t1 = x86_enc.XR_GP32
																						mem8[t0 + x86_enc.XO_RCLS] = t1:32
																						a0 = st
																						invoke mark_deleted
																						t0 = mem64[stack + frame.chg]
																						t0 += 1
																						mem64[stack + frame.chg] = t0
																						goto .nx
																					end
																				elseif t1 == x86_enc.XOP_IMM then
																					if r1 == 1 then
																						a0 = mem64[stack + frame.prev_st]
																						a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
																						invoke advise.eval_pure_i64
																						if r1 ~= 0 then
																							a0 := r0
																							a1 = 4
																							invoke imm_fits_store_sz
																							if r0 ~= 0 then
																								t0 = mem64[stack + frame.prev_ins]
																								t0 += x86_enc.XI_OPS
																								t1 = x86_enc.XR_GP32
																								mem8[t0 + x86_enc.XO_RCLS] = t1:32
																								a0 = st
																								invoke mark_deleted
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
					end
					goto .nx
				end

				// Rule 6: x64-mov-imm-store (`mov r, imm` or `xor r32, r32` + `mov [mem], r` -> `mov [mem], imm`)
				if t0 == x86_enc.XOP_MEM then
					if t1 == x86_enc.XOP_REG then
						t0:32 = mem8[a0 + x86_enc.XO_SZHINT]
						if t0 == 0 then
							goto .nx
						end
						mem64[stack + frame.kind] = t0      // store size (1,2,4,8)
						t0 = smem8[a1 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP8H then
							goto .nx
						end
						if t0 <u x86_enc.XR_GP8 then
							goto .nx
						end
						if t0 >u x86_enc.XR_GP64 then
							goto .nx
						end
						t1:32 = mem8[a1 + x86_enc.XO_RNUM]
						if t1 >=u 16 then
							goto .nx
						end
						mem64[stack + frame.dst_r] = t1
						// Check r is dead after store
						addr.near @t0, advise.d_bit32_tbl
						t0:32 = mem32[t0 + t1 * 4]
						a2 = mem64[stack + frame.live_r]
						a2 &= t0
						if a2 ~= 0 then
							goto .nx
						end
						// Check mem does not use r as base/idx
						a1 = t1
						invoke x64_mem_uses_reg
						if r0 ~= 0 then
							goto .nx
						end
						a0 = ctx
						a1 = idx
						invoke find_prev_opt_sugar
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
						mem64[stack + frame.pmn] = a0
						addr.near @a1, advise.m_mov
						invoke sys.streq
						if r0 ~= 0 then
							// prev is `mov r, imm`
							t0 = mem64[stack + frame.prev_ins]
							t0 += x86_enc.XI_OPS
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 ~= x86_enc.XOP_REG then
								goto .nx
							end
							t1 = smem8[t0 + x86_enc.XO_RCLS]
							if t1 ~= x86_enc.XR_GP32 then
								if t1 ~= x86_enc.XR_GP64 then
									goto .nx
								end
							end
							mem64[stack + frame.src_r] = t1
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							a2 = mem64[stack + frame.dst_r]
							if t1 ~= a2 then
								goto .nx
							end
							t0 += x86_enc.XO_SIZE
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 ~= x86_enc.XOP_IMM then
								goto .nx
							end
							a0 = mem64[stack + frame.prev_st]
							a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
							invoke advise.eval_pure_i64
							if r1 == 0 then
								goto .nx
							end
							t0 = mem64[stack + frame.src_r]
							if t0 == x86_enc.XR_GP32 then
								r0:32 = r0:32
							end
							mem64[stack + frame.imm_v] = r0
							goto .x_mis_apply
						end
						// Also catch `xor r32, r32` (produced by Rule 1!) when RFLAGS dead
						t0 = mem64[stack + frame.live_f]
						if t0 ~= 0 then
							goto .nx
						end
						a0 = mem64[stack + frame.pmn]
						addr.near @a1, advise.d_xm_xor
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
						if t1 ~= x86_enc.XR_GP32 then
							goto .nx
						end
						t1:32 = mem8[t0 + x86_enc.XO_RNUM]
						a2 = mem64[stack + frame.dst_r]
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
						t0 = 0
						mem64[stack + frame.imm_v] = t0

						.x_mis_apply:
						a0 = mem64[stack + frame.imm_v]
						a1 = mem64[stack + frame.kind]
						invoke imm_fits_store_sz
						if r0 == 0 then
							goto .nx
						end
						a0 = mem64[stack + frame.imm_v]
						a1 = a0
						a1 >>>= 63
						a2 = mem64[st + sapphire.SN_LINE]
						a3 = mem64[st + sapphire.SN_FILE]
						invoke expr.make_int
						a1 = mem64[stack + frame.o1]
						t0 = x86_enc.XOP_IMM
						mem8[a1 + x86_enc.XO_KIND] = t0:32
						mem64[a1 + x86_enc.XO_BASE_CLS] = r0
						t0 = 0
						mem8[a1 + x86_enc.XO_RCLS] = t0:32
						mem8[a1 + x86_enc.XO_RNUM] = t0:32
						a0 = mem64[stack + frame.prev_st]
						invoke mark_deleted
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
				end
				goto .nx
			end

			// ---- Rule 3: x64-cmp-zero-to-test (`cmp r, 0` -> `test r, r` when AF dead) ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_cmp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.live_f]
				t0 &= advise.XF_AF
				if t0 == 0 then
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem8[a0 + x86_enc.XO_KIND]
					t1:32 = mem8[a1 + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						if t1 == x86_enc.XOP_IMM then
							t0 = smem8[a0 + x86_enc.XO_RCLS]
							if t0 == x86_enc.XR_GP32 then
								goto .x_cz_ok
							end
							if t0 == x86_enc.XR_GP64 then
								.x_cz_ok:
								mem64[stack + frame.kind] = t0
								t1:32 = mem8[a0 + x86_enc.XO_RNUM]
								mem64[stack + frame.dst_r] = t1
								a0 = st
								a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
								invoke advise.eval_pure_i64
								if r1 ~= 0 then
									if r0 == 0 then
										addr.near @t0, advise.xm_test
										mem64[ins + x86_enc.XI_MNEM] = t0
										a1 = mem64[stack + frame.o1]
										t0 = x86_enc.XOP_REG
										mem8[a1 + x86_enc.XO_KIND] = t0:32
										t0 = mem64[stack + frame.kind]
										mem8[a1 + x86_enc.XO_RCLS] = t0:32
										t0 = mem64[stack + frame.dst_r]
										mem8[a1 + x86_enc.XO_RNUM] = t0:32
										t0 = 0
										mem64[a1 + x86_enc.XO_BASE_CLS] = t0
										t0 = mem64[stack + frame.chg]
										t0 += 1
										mem64[stack + frame.chg] = t0
									end
								end
							end
						end
					end
				end
				goto .nx
			end

			// ---- Rule 5: x64-alu-redundant-test (`and|or|xor|add|sub r, rhs` + `test r, r` -> delete test) ----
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
				if t0 ~= x86_enc.XR_GP32 then
					if t0 ~= x86_enc.XR_GP64 then
						goto .nx
					end
				end
				mem64[stack + frame.kind] = t0
				t0:32 = mem8[a0 + x86_enc.XO_RNUM]
				t1:32 = mem8[a1 + x86_enc.XO_RNUM]
				if t0 ~= t1 then
					goto .nx
				end
				mem64[stack + frame.dst_r] = t0
				a0 = ctx
				a1 = idx
				invoke find_prev_opt_sugar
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
				// Check prev.op0 matches reg & width
				t1 = t0
				t1 += x86_enc.XI_OPS
				a2:32 = mem8[t1 + x86_enc.XO_KIND]
				if a2 ~= x86_enc.XOP_REG then
					goto .nx
				end
				a2 = smem8[t1 + x86_enc.XO_RCLS]
				a3 = mem64[stack + frame.kind]
				if a2 ~= a3 then
					goto .nx
				end
				a2:32 = mem8[t1 + x86_enc.XO_RNUM]
				a3 = mem64[stack + frame.dst_r]
				if a2 ~= a3 then
					goto .nx
				end
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				mem64[stack + frame.pmn] = a0
				// Logical ops: and/or/xor set CF=0, OF=0, SF, ZF, PF identically to `test r, r` (only AF differs)
				addr.near @a1, advise.m_and
				invoke sys.streq
				if r0 ~= 0 then
					goto .x_rt_log
				end
				a0 = mem64[stack + frame.pmn]
				addr.near @a1, advise.d_xm_or
				invoke sys.streq
				if r0 ~= 0 then
					goto .x_rt_log
				end
				a0 = mem64[stack + frame.pmn]
				addr.near @a1, advise.d_xm_xor
				invoke sys.streq
				if r0 ~= 0 then
					.x_rt_log:
					t0 = mem64[stack + frame.live_f]
					t0 &= advise.XF_AF
					if t0 == 0 then
						a0 = st
						invoke mark_deleted
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
					goto .nx
				end
				// Arithmetic ops: add/sub agree on ZF/SF/PF; require CF, OF, AF dead
				a0 = mem64[stack + frame.pmn]
				addr.near @a1, advise.m_add
				invoke sys.streq
				if r0 ~= 0 then
					goto .x_rt_arith
				end
				a0 = mem64[stack + frame.pmn]
				addr.near @a1, advise.m_sub
				invoke sys.streq
				if r0 ~= 0 then
					.x_rt_arith:
					t0 = mem64[stack + frame.live_f]
					t1 = advise.XF_CF | advise.XF_OF | advise.XF_AF
					t0 &= t1
					if t0 == 0 then
						a0 = st
						invoke mark_deleted
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
				end
				goto .nx
			end

			// ---- Rule 7 & 8: x64-mov-addsub/shl1-to-lea ----
			// `mov d64, s64` + `add|sub d64, imm32` / `add d64, r64` / `shl d64, 1` -> `lea` (when RFLAGS dead)
			t0 = mem64[stack + frame.live_f]
			if t0 ~= 0 then
				goto .nx
			end
			a0 = mem64[stack + frame.o0]
			t0:32 = mem8[a0 + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_REG then
				goto .nx
			end
			t0 = smem8[a0 + x86_enc.XO_RCLS]
			if t0 ~= x86_enc.XR_GP64 then
				goto .nx
			end
			t0:32 = mem8[a0 + x86_enc.XO_RNUM]
			if t0 == 4 then
				goto .nx                            // never rewrite rsp arithmetic
			end
			mem64[stack + frame.dst_r] = t0

			// Match add (kind=1), sub (kind=2), shl (kind=3)
			t0 = 0
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_add
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 1
			else
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_sub
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 2
				else
					a0 = mem64[stack + frame.mn]
					addr.near @a1, opt_s_shl
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 3
					end
				end
			end
			if t0 == 0 then
				goto .nx
			end
			mem64[stack + frame.kind] = t0

			// Find single-entry prev `mov d64, s64` (d != s)
			a0 = ctx
			a1 = idx
			invoke find_prev_opt_sugar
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
			if t1 == x86_enc.XR_GP32 then
				// Rule 7b (commutative): `mov d32, imm; add d64, s64` -> `lea d64, [s64 + imm]`
				a2 = mem64[stack + frame.kind]
				if a2 ~= 1 then
					goto .nx
				end
				a2 = mem64[stack + frame.dst_r]
				a3:32 = mem8[t0 + x86_enc.XO_RNUM]
				if a3 ~= a2 then
					goto .nx
				end
				t0 += x86_enc.XO_SIZE
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .nx
				end
				a1 = mem64[stack + frame.o1]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t1 = smem8[a1 + x86_enc.XO_RCLS]
				if t1 ~= x86_enc.XR_GP64 then
					goto .nx
				end
				a3:32 = mem8[a1 + x86_enc.XO_RNUM]
				if a3 == a2 then
					goto .nx
				end
				mem64[stack + frame.src_r] = a3
				a0 = mem64[stack + frame.prev_st]
				a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .nx
				end
				r0:32 := r0:32
				t1 = sext32(r0)
				if t1 ~= r0 then
					goto .nx
				end
				goto .r7_emit_lea_imm
			end
			if t1 ~= x86_enc.XR_GP64 then
				goto .nx
			end
			t1:32 = mem8[t0 + x86_enc.XO_RNUM]
			a2 = mem64[stack + frame.dst_r]
			if t1 ~= a2 then
				goto .nx
			end
			t0 += x86_enc.XO_SIZE
			t1:32 = mem8[t0 + x86_enc.XO_KIND]
			if t1 == x86_enc.XOP_IMM then
				// Rule 7b (commutative 64-bit): `mov d64, simm32; add d64, s64` -> `lea d64, [s64 + imm]`
				a2 = mem64[stack + frame.kind]
				if a2 ~= 1 then
					goto .nx
				end
				a1 = mem64[stack + frame.o1]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .nx
				end
				t1 = smem8[a1 + x86_enc.XO_RCLS]
				if t1 ~= x86_enc.XR_GP64 then
					goto .nx
				end
				a3:32 = mem8[a1 + x86_enc.XO_RNUM]
				a2 = mem64[stack + frame.dst_r]
				if a3 == a2 then
					goto .nx
				end
				mem64[stack + frame.src_r] = a3
				a0 = mem64[stack + frame.prev_st]
				a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .nx
				end
				t1 = sext32(r0)
				if t1 ~= r0 then
					goto .nx
				end
				goto .r7_emit_lea_imm
			end
			if t1 ~= x86_enc.XOP_REG then
				goto .nx
			end
			t1 = smem8[t0 + x86_enc.XO_RCLS]
			if t1 ~= x86_enc.XR_GP64 then
				goto .nx
			end
			t1:32 = mem8[t0 + x86_enc.XO_RNUM]
			if t1 == a2 then
				goto .nx
			end
			mem64[stack + frame.src_r] = t1

			a1 = mem64[stack + frame.o1]
			t0 = mem64[stack + frame.kind]
			if t0 == 3 then
				// shl d, 1 -> lea d, [s + s] (s != rsp)
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .nx
				end
				t1 = mem64[stack + frame.src_r]
				if t1 == 4 then
					goto .nx
				end
				a0 = st
				a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .nx
				end
				if r0 ~= 1 then
					goto .nx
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
				t1 = mem64[stack + frame.src_r]
				mem64[a1 + x86_enc.XO_BASE_NUM] = t1
				mem8[a1 + x86_enc.XO_IDX_NUM] = t1:32
				t0 = 1
				mem8[a1 + x86_enc.XO_SCALE] = t0:32
				a0 = mem64[stack + frame.prev_st]
				invoke mark_deleted
				t0 = mem64[stack + frame.chg]
				t0 += 1
				mem64[stack + frame.chg] = t0
				goto .nx
			end

			t1:32 = mem8[a1 + x86_enc.XO_KIND]
			if t1 == x86_enc.XOP_IMM then
				// add/sub d, pure_imm -> lea d, [s +/- imm]
				a0 = st
				a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .nx
				end
				t0 = mem64[stack + frame.kind]
				if t0 == 2 then
					r0 = -r0
				end
				// Must fit signed 32-bit displacement
				t1 = sext32(r0)
				if t1 ~= r0 then
					goto .nx
				end
				.r7_emit_lea_imm:
				mem64[stack + frame.imm_v] = r0
				a0 := r0
				a1 = a0
				a1 >>>= 63
				a2 = mem64[st + sapphire.SN_LINE]
				a3 = mem64[st + sapphire.SN_FILE]
				invoke expr.make_int
				addr.near @t0, advise.xm_lea
				mem64[ins + x86_enc.XI_MNEM] = t0
				a1 = mem64[stack + frame.o1]
				t0 = x86_enc.XOP_MEM
				mem8[a1 + x86_enc.XO_KIND] = t0:32
				t0 = 0
				mem8[a1 + x86_enc.XO_SZHINT] = t0:32
				mem8[a1 + x86_enc.XO_RNUM] = t0:32
				mem8[a1 + x86_enc.XO_IDX_CLS] = t0:32
				mem8[a1 + x86_enc.XO_IDX_NUM] = t0:32
				t0 = -1
				mem8[a1 + x86_enc.XO_RCLS] = t0:32
				t0 = x86_enc.XR_GP64
				mem64[a1 + x86_enc.XO_BASE_CLS] = t0
				t1 = mem64[stack + frame.src_r]
				mem64[a1 + x86_enc.XO_BASE_NUM] = t1
				t0 = 1
				mem8[a1 + x86_enc.XO_SCALE] = t0:32
				mem64[a1 + x86_enc.XO_DISP] = r0
				a0 = mem64[stack + frame.prev_st]
				invoke mark_deleted
				t0 = mem64[stack + frame.chg]
				t0 += 1
				mem64[stack + frame.chg] = t0
				goto .nx
			end

			if t1 == x86_enc.XOP_REG then
				t0 = mem64[stack + frame.kind]
				if t0 ~= 1 then
					goto .nx                        // only `add` folds to `[base + idx]`
				end
				t0 = smem8[a1 + x86_enc.XO_RCLS]
				if t0 ~= x86_enc.XR_GP64 then
					goto .nx
				end
				t0:32 = mem8[a1 + x86_enc.XO_RNUM]    // r_add
				t1 = mem64[stack + frame.dst_r]
				if t0 == t1 then
					t0 = mem64[stack + frame.src_r] // `d = s; d += d` -> `[s + s]`
				end
				// x86 SIB cannot encode rsp (4) as index; swap if base != 4
				a2 = mem64[stack + frame.src_r]     // base
				if t0 == 4 then
					if a2 == 4 then
						goto .nx
					end
					t1 = a2
					a2 = 4
					t0 = t1
				end
				addr.near @t1, advise.xm_lea
				mem64[ins + x86_enc.XI_MNEM] = t1
				t1 = x86_enc.XOP_MEM
				mem8[a1 + x86_enc.XO_KIND] = t1:32
				t1 = 0
				mem8[a1 + x86_enc.XO_SZHINT] = t1:32
				mem8[a1 + x86_enc.XO_RNUM] = t1:32
				mem64[a1 + x86_enc.XO_DISP] = t1
				t1 = -1
				mem8[a1 + x86_enc.XO_RCLS] = t1:32
				t1 = x86_enc.XR_GP64
				mem64[a1 + x86_enc.XO_BASE_CLS] = t1
				mem64[a1 + x86_enc.XO_BASE_NUM] = a2
				mem8[a1 + x86_enc.XO_IDX_CLS] = t1:32
				mem8[a1 + x86_enc.XO_IDX_NUM] = t0:32
				t1 = 1
				mem8[a1 + x86_enc.XO_SCALE] = t1:32
				a0 = mem64[stack + frame.prev_st]
				invoke mark_deleted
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

// ============================================================================
// AArch64 Proven Peephole Pass
// ============================================================================

align 4
// opt_a64_pass(arg0=AdviseCtx*) -> ret0=changes_count
opt_a64_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, idx @ abi.s2, st @ abi.s3, ins @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, chg: u64, live_f: u64, live_r: u64, o0: u64, o1: u64, o2: u64, o3: u64, prev_st: u64, prev_ins: u64, mn: u64, pmn: u64, v0: u64, v1: u64, v2: u64, v3: u64, v4: u64, v5: u64), align 16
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
			invoke is_opt_sugar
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
			t1 = mem64[t0 + advise.CF_LIVE_F]
			t1 >>= 32
			mem64[stack + frame.live_f] = t1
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
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.o3] = t0

			t0 = mem64[ins + a64_enc.AI_NOPS]

			// ---- 1-op rules: b-to-next, cmp0-sign-to-tbz (`b.lt`/`b.ge`) ----
			if t0 == 1 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_b
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.o0]
					t1:32 = mem16[a0 + a64_enc.AO_KIND]
					if t1 == a64_enc.AOP_IMM then
						a2 = mem64[a0 + a64_enc.AO_E]
						a0 = ctx
						a1 = idx
						invoke is_branch_to_next
						if r0 ~= 0 then
							a0 = st
							invoke mark_deleted
							t0 = mem64[stack + frame.chg]
							t0 += 1
							mem64[stack + frame.chg] = t0
						end
					end
					goto .nx
				end

				// Rule 6: a64-cmp0-sign-to-tbz (`cmp r, #0` + `b.lt|b.ge tgt` -> `tbnz|tbz r, #63|#31, tgt`)
				t0 = mem64[stack + frame.live_f]
				if t0 ~= 0 then
					goto .nx
				end
				a0 = mem64[stack + frame.mn]
				addr.near @a1, opt_s_blt
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 1                          // tbnz
					goto .a_cs_chk
				end
				a0 = mem64[stack + frame.mn]
				addr.near @a1, opt_s_bge
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 0                          // tbz
					.a_cs_chk:
					mem64[stack + frame.v0] = t0    // is_tbnz
					a0 = mem64[stack + frame.o0]
					t1:32 = mem16[a0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_IMM then
						goto .nx
					end
					a2 = mem64[a0 + a64_enc.AO_E]
					mem64[stack + frame.v1] = a2    // tgt_expr
					a0 = ctx
					a1 = idx
					invoke a64_tbz_range_ok
					if r0 == 0 then
						goto .nx
					end
					a0 = ctx
					a1 = idx
					invoke find_prev_opt_sugar
					if r0 <s 0 then
						goto .nx
					end
					mem64[stack + frame.prev_st] = r1
					t0 = mem64[r1 + sapphire.SN_ARG1]
					if t0 == 0 then
						goto .nx
					end
					mem64[stack + frame.prev_ins] = t0
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 ~= 2 then
						goto .nx
					end
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_cmp
					invoke sys.streq
					if r0 == 0 then
						goto .nx
					end
					t0 = mem64[stack + frame.prev_ins]
					t0 += a64_enc.AI_OPS
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_REG then
						goto .nx
					end
					a2:32 = mem16[t0 + a64_enc.AO_A]
					if a2 ~= a64_enc.RCLS_X then
						if a2 ~= a64_enc.RCLS_W then
							goto .nx
						end
					end
					a3 = mem64[t0 + a64_enc.AO_B]
					if a3 >=u 31 then
						goto .nx
					end
					mem64[stack + frame.v2] = a2    // rcls
					mem64[stack + frame.v3] = a3    // rnum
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
					if r0 ~= 0 then
						goto .nx
					end
					// Build bit-index expr (63 for X, 31 for W)
					t0 = mem64[stack + frame.v2]
					if t0 == a64_enc.RCLS_X then
						a0 = 63
					else
						a0 = 31
					end
					a1 = 0
					a2 = mem64[st + sapphire.SN_LINE]
					a3 = mem64[st + sapphire.SN_FILE]
					invoke expr.make_int
					mem64[stack + frame.v4] = r0
					a0 = st
					a1 = ins
					a2 = 3
					invoke grow_a64_insn
					ins = r0
					t0 = mem64[stack + frame.v0]
					if t0 ~= 0 then
						addr.near @t1, advise.m_tbnz
					else
						addr.near @t1, advise.m_tbz
					end
					mem64[ins + a64_enc.AI_MNEM] = t1
					a0 = ins
					a0 += a64_enc.AI_OPS
					t0 = a64_enc.AOP_REG
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					t0 = mem64[stack + frame.v2]
					mem16[a0 + a64_enc.AO_A] = t0:32
					t0 = mem64[stack + frame.v3]
					mem64[a0 + a64_enc.AO_B] = t0
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_IMM
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					t0 = mem64[stack + frame.v4]
					mem64[a0 + a64_enc.AO_E] = t0
					t1 = mem64[st + sapphire.SN_LINE]
					mem64[a0 + a64_enc.AO_LINE] = t1
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_IMM
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					t0 = mem64[stack + frame.v1]
					mem64[a0 + a64_enc.AO_E] = t0
					mem64[a0 + a64_enc.AO_LINE] = t1
					a0 = mem64[stack + frame.prev_st]
					invoke mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
				end
				goto .nx
			end

			// ---- 2-op rules ----
			if t0 == 2 then
				// Rule 1: a64-self-mov (`mov Xr, Xr` -> delete)
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 ~= 0 then
					// Rule 1: a64-self-mov (`mov Xr, Xr` -> delete)
					// Rule A-zext32: `mov Wr, Wr` after 32-bit write / `and imm32` / narrowable 64-bit op -> delete/narrow
					// Rule A-copy-prop: `mov t, s` / `ldr[b|h] t, [mem]` + `mov d, t` (t dead) -> `mov d, s` / `ldr[b|h] d, [mem]`
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					t1:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						if t1 == a64_enc.AOP_REG then
							t0:32 = mem16[a0 + a64_enc.AO_A]
							t1:32 = mem16[a1 + a64_enc.AO_A]
							if t0 == t1 then
								if t0 == a64_enc.RCLS_X then
									a2 = mem64[a0 + a64_enc.AO_B]
									a3 = mem64[a1 + a64_enc.AO_B]
									if a2 == a3 then
										if a2 <u 31 then
											a0 = st
											invoke mark_deleted
											t0 = mem64[stack + frame.chg]
											t0 += 1
											mem64[stack + frame.chg] = t0
										end
										goto .nx
									end
								elseif t0 == a64_enc.RCLS_W then
									a2 = mem64[a0 + a64_enc.AO_B]
									a3 = mem64[a1 + a64_enc.AO_B]
									if a2 == a3 then
										if a2 <u 31 then
											mem64[stack + frame.v2] = a2        // d
											a0 = ctx
											a1 = idx
											invoke find_prev_opt_sugar
											if r0 >=s 0 then
												mem64[stack + frame.prev_st] = r1
												t0 = mem64[r1 + sapphire.SN_ARG1]
												if t0 ~= 0 then
													mem64[stack + frame.prev_ins] = t0
													a0 = mem64[t0 + a64_enc.AI_MNEM]
													mem64[stack + frame.pmn] = a0
													t1 = mem64[t0 + a64_enc.AI_NOPS]
													if t1 >=s 2 then
														t0 += a64_enc.AI_OPS
														a1:32 = mem16[t0 + a64_enc.AO_KIND]
														if a1 == a64_enc.AOP_REG then
															a1 = mem64[t0 + a64_enc.AO_B]
															a2 = mem64[stack + frame.v2]
															if a1 == a2 then
																a1:32 = mem16[t0 + a64_enc.AO_A]
																if a1 == a64_enc.RCLS_W then
																	// Already 32-bit zero-extended!
																	a0 = mem64[stack + frame.pmn]
																	addr.near @a1, opt_a64_zext32_w_tbl
																	invoke a64_enc.lookup_tbl
																	if r0 ~= 0 then
																		a0 = st
																		invoke mark_deleted
																		t0 = mem64[stack + frame.chg]
																		t0 += 1
																		mem64[stack + frame.chg] = t0
																		goto .nx
																	end
																elseif a1 == a64_enc.RCLS_X then
																	// Case 1: `mov Xd, Xs` -> `mov Wd, Ws`
																	t0 = mem64[stack + frame.prev_ins]
																	t1 = mem64[t0 + a64_enc.AI_NOPS]
																	if t1 == 2 then
																		a0 = mem64[stack + frame.pmn]
																		addr.near @a1, advise.m_mov
																		invoke sys.streq
																		if r0 ~= 0 then
																			t0 = mem64[stack + frame.prev_ins]
																			t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
																			t1:32 = mem16[t0 + a64_enc.AO_KIND]
																			if t1 == a64_enc.AOP_REG then
																				t1:32 = mem16[t0 + a64_enc.AO_A]
																				if t1 == a64_enc.RCLS_X then
																					t1 = mem64[t0 + a64_enc.AO_B]
																					if t1 <u 31 then
																						t1 = a64_enc.RCLS_W
																						mem16[t0 + a64_enc.AO_A] = t1:32
																						t0 = mem64[stack + frame.prev_ins]
																						t0 += a64_enc.AI_OPS
																						mem16[t0 + a64_enc.AO_A] = t1:32
																						a0 = st
																						invoke mark_deleted
																						t0 = mem64[stack + frame.chg]
																						t0 += 1
																						mem64[stack + frame.chg] = t0
																						goto .nx
																					end
																				end
																			end
																		end
																	elseif t1 == 3 then
																		// Case 2: `and Xd, Xn, #imm32` -> upper 32 bits already 0, delete `mov Wd, Wd`
																		a0 = mem64[stack + frame.pmn]
																		addr.near @a1, advise.m_and
																		invoke sys.streq
																		if r0 ~= 0 then
																			t0 = mem64[stack + frame.prev_ins]
																			t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
																			t1:32 = mem16[t0 + a64_enc.AO_KIND]
																			if t1 == a64_enc.AOP_IMM then
																				a0 = mem64[stack + frame.prev_st]
																				a1 = mem64[t0 + a64_enc.AO_E]
																				invoke advise.eval_pure_i64
																				if r1 ~= 0 then
																					t0 = r0
																					t0 >>= 32
																					if t0 == 0 then
																						a0 = st
																						invoke mark_deleted
																						t0 = mem64[stack + frame.chg]
																						t0 += 1
																						mem64[stack + frame.chg] = t0
																						goto .nx
																					end
																				end
																			end
																		end
																		// Case 2b: `lsr Xd, Xn, #k` (32..63) -> upper 32 bits already 0, delete `mov Wd, Wd`
																		a0 = mem64[stack + frame.pmn]
																		addr.near @a1, advise.d_m_lsr
																		invoke sys.streq
																		if r0 ~= 0 then
																			t0 = mem64[stack + frame.prev_ins]
																			t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
																			t1:32 = mem16[t0 + a64_enc.AO_KIND]
																			if t1 == a64_enc.AOP_IMM then
																				a0 = mem64[stack + frame.prev_st]
																				a1 = mem64[t0 + a64_enc.AO_E]
																				invoke advise.eval_pure_i64
																				if r1 ~= 0 then
																					if r0 >=u 32 then
																						if r0 <u 64 then
																							a0 = st
																							invoke mark_deleted
																							t0 = mem64[stack + frame.chg]
																							t0 += 1
																							mem64[stack + frame.chg] = t0
																							goto .nx
																						end
																					end
																				end
																			end
																		end
																		// Case 3: 3-op `add/sub/and/orr/eor/mul/lsl Xd, Xn, rhs` -> narrow to W
																		a0 = mem64[stack + frame.pmn]
																		addr.near @a1, opt_a64_zext32_3op_tbl
																		invoke a64_enc.lookup_tbl
																		if r0 ~= 0 then
																			mem64[stack + frame.v0] = r1    // 1=add/sub, 2=log, 3=mul, 4=lsl
																			t0 = mem64[stack + frame.prev_ins]
																			t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE  // o1
																			t1:32 = mem16[t0 + a64_enc.AO_KIND]
																			if t1 == a64_enc.AOP_REG then
																				t1:32 = mem16[t0 + a64_enc.AO_A]
																				if t1 == a64_enc.RCLS_X then
																					t1 = mem64[t0 + a64_enc.AO_B]
																					if t1 <u 31 then
																						t0 += a64_enc.AO_SIZE       // o2
																						t1:32 = mem16[t0 + a64_enc.AO_KIND]
																						a2 = mem64[stack + frame.v0]
																						if a2 == 4 then
																							// lsl Xd, Xn, #k (1..31) -> lsl Wd, Wn, #k
																							if t1 == a64_enc.AOP_IMM then
																								a0 = mem64[stack + frame.prev_st]
																								a1 = mem64[t0 + a64_enc.AO_E]
																								invoke advise.eval_pure_i64
																								if r1 ~= 0 then
																									if r0 >=u 1 then
																										if r0 <u 32 then
																											goto .a_z32_narrow2
																										end
																									end
																								end
																							end
																						elseif t1 == a64_enc.AOP_REG then
																							t1:32 = mem16[t0 + a64_enc.AO_A]
																							if t1 == a64_enc.RCLS_X then
																								t1 = mem64[t0 + a64_enc.AO_B]
																								if t1 <u 31 then
																									t1 = a64_enc.RCLS_W
																									mem16[t0 + a64_enc.AO_A] = t1:32
																									goto .a_z32_narrow2
																								end
																							end
																						elseif t1 == a64_enc.AOP_IMM then
																							if a2 == 1 then
																								// add/sub Xd, Xn, #imm12 -> Wd, Wn, #imm12
																								goto .a_z32_narrow2
																							elseif a2 == 2 then
																								// and/orr/eor Xd, Xn, #imm -> check 32-bit bitmask encodable
																								a0 = mem64[stack + frame.prev_st]
																								a1 = mem64[t0 + a64_enc.AO_E]
																								invoke advise.eval_pure_i64
																								if r1 ~= 0 then
																									a0 := r0
																									a0:32 := a0:32
																									mem64[stack + frame.v3] = a0    // save truncated u32 imm
																									a1 = 32
																									invoke a64_enc.encode_bitmask
																									if r0 ~= 0 then
																										a0 = mem64[stack + frame.v3]
																										a1 = 0
																										t0 = mem64[stack + frame.prev_st]
																										a2 = mem64[t0 + sapphire.SN_LINE]
																										a3 = mem64[t0 + sapphire.SN_FILE]
																										invoke expr.make_int
																										t0 = mem64[stack + frame.prev_ins]
																										t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
																										mem64[t0 + a64_enc.AO_E] = r0
																										.a_z32_narrow2:
																										t1 = a64_enc.RCLS_W
																										t0 = mem64[stack + frame.prev_ins]
																										t0 += a64_enc.AI_OPS
																										mem16[t0 + a64_enc.AO_A] = t1:32
																										t0 += a64_enc.AO_SIZE
																										mem16[t0 + a64_enc.AO_A] = t1:32
																										a0 = st
																										invoke mark_deleted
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
										goto .nx
									end
								else
									goto .nx
								end

								// Rule A-copy-prop on `mov d, t` (`d != t`, t dead, same RCLS_X/W, d<31, t<31)
								a0 = mem64[stack + frame.o0]
								a1 = mem64[stack + frame.o1]
								t0:32 = mem16[a0 + a64_enc.AO_A]
								mem64[stack + frame.v1] = t0        // rcls
								a2 = mem64[a0 + a64_enc.AO_B]       // d
								a3 = mem64[a1 + a64_enc.AO_B]       // t
								if a2 <u 31 then
									if a3 <u 31 then
										mem64[stack + frame.v2] = a2
										mem64[stack + frame.v3] = a3
										addr.near @t1, advise.d_bit32_tbl
										t1:32 = mem32[t1 + a3 * 4]
										a0 = mem64[stack + frame.live_r]
										a0 &= t1
										if a0 == 0 then
											a0 = ctx
											a1 = idx
											invoke find_prev_opt_sugar
											if r0 >=s 0 then
												mem64[stack + frame.prev_st] = r1
												t0 = mem64[r1 + sapphire.SN_ARG1]
												if t0 ~= 0 then
													mem64[stack + frame.prev_ins] = t0
													t1 = mem64[t0 + a64_enc.AI_NOPS]
													if t1 == 2 then
														a0 = mem64[t0 + a64_enc.AI_MNEM]
														mem64[stack + frame.pmn] = a0
														addr.near @a1, advise.m_mov
														invoke sys.streq
														if r0 ~= 0 then
															// `mov t, s; mov d, t` -> `mov d, s`
															t0 = mem64[stack + frame.prev_ins]
															t0 += a64_enc.AI_OPS
															t1:32 = mem16[t0 + a64_enc.AO_KIND]
															if t1 == a64_enc.AOP_REG then
																t1:32 = mem16[t0 + a64_enc.AO_A]
																a2 = mem64[stack + frame.v1]
																if t1 == a2 then
																	t1 = mem64[t0 + a64_enc.AO_B]
																	a2 = mem64[stack + frame.v3]
																	if t1 == a2 then
																		t0 += a64_enc.AO_SIZE
																		t1:32 = mem16[t0 + a64_enc.AO_KIND]
																		if t1 == a64_enc.AOP_REG then
																			t1:32 = mem16[t0 + a64_enc.AO_A]
																			a2 = mem64[stack + frame.v1]
																			if t1 == a2 then
																				t1 = mem64[t0 + a64_enc.AO_B]
																				if t1 <u 31 then
																					a1 = mem64[stack + frame.o1]
																					mem64[a1 + a64_enc.AO_B] = t1
																					a0 = mem64[stack + frame.prev_st]
																					invoke mark_deleted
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
														else
															// `ldr|ldrb|ldrh t, [mem]; mov d, t` -> `ldr|ldrb|ldrh d, [mem]` (non-writeback, d not in mem? Actually ARMv8 allows Rd == Rn on non-writeback ldr!)
															a0 = mem64[stack + frame.pmn]
															addr.near @a1, opt_a64_ld_only_tbl
															invoke a64_enc.lookup_tbl
															if r0 ~= 0 then
																t0 = mem64[stack + frame.prev_ins]
																t0 += a64_enc.AI_OPS
																t1:32 = mem16[t0 + a64_enc.AO_KIND]
																if t1 == a64_enc.AOP_REG then
																	t1:32 = mem16[t0 + a64_enc.AO_A]
																	a2 = mem64[stack + frame.v1]
																	if t1 == a2 then
																		t1 = mem64[t0 + a64_enc.AO_B]
																		a2 = mem64[stack + frame.v3]
																		if t1 == a2 then
																			t0 += a64_enc.AO_SIZE
																			t1:32 = mem16[t0 + a64_enc.AO_KIND]
																			if t1 == a64_enc.AOP_MEM then
																				t1:32 = mem16[t0 + a64_enc.AO_A]
																				if t1 == a64_enc.AMEM_OFF then
																					goto .a_ld_cp_ok
																				elseif t1 == a64_enc.AMEM_REG then
																					.a_ld_cp_ok:
																					// Rewrite prev's dst reg to d and delete curr `mov d, t`!
																					t0 = mem64[stack + frame.prev_ins]
																					t0 += a64_enc.AI_OPS
																					a2 = mem64[stack + frame.v2]
																					mem64[t0 + a64_enc.AO_B] = a2
																					a0 = st
																					invoke mark_deleted
																					t0 = mem64[stack + frame.chg]
																					t0 += 1
																					mem64[stack + frame.chg] = t0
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
					goto .nx
				end

				// Rule 5: a64-and-pow2-cbz-to-tbz (`and d, s, #(1<<k)` + `cbz|cbnz d, tgt` -> `tbz|tbnz s, #k, tgt`)
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_cbz
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 0
					goto .a_cbz_go
				end
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_cbnz
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 1
					.a_cbz_go:
					mem64[stack + frame.v0] = t0    // is_tbnz
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .nx
					end
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_IMM then
						goto .nx
					end
					t0:32 = mem16[a0 + a64_enc.AO_A]
					t1 = mem64[a0 + a64_enc.AO_B]
					if t1 >=u 31 then
						goto .nx
					end
					mem64[stack + frame.v1] = t0    // rcls
					mem64[stack + frame.v2] = t1    // d_reg
					// d must be dead after cbz/cbnz
					addr.near @a2, advise.d_bit32_tbl
					a2:32 = mem32[a2 + t1 * 4]
					a3 = mem64[stack + frame.live_r]
					a3 &= a2
					if a3 ~= 0 then
						goto .nx
					end
					a2 = mem64[a1 + a64_enc.AO_E]
					mem64[stack + frame.v3] = a2    // tgt_expr
					a0 = ctx
					a1 = idx
					invoke a64_tbz_range_ok
					if r0 == 0 then
						goto .nx
					end
					a0 = ctx
					a1 = idx
					invoke find_prev_opt_sugar
					if r0 <s 0 then
						goto .nx
					end
					mem64[stack + frame.prev_st] = r1
					t0 = mem64[r1 + sapphire.SN_ARG1]
					if t0 == 0 then
						goto .nx
					end
					mem64[stack + frame.prev_ins] = t0
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 == 2 then
						// Rule A-copy-prop: `mov t, s; cbz|cbnz t, lbl` (t dead, same class) -> `cbz|cbnz s, lbl`
						a0 = mem64[t0 + a64_enc.AI_MNEM]
						addr.near @a1, advise.m_mov
						invoke sys.streq
						if r0 ~= 0 then
							t0 = mem64[stack + frame.prev_ins]
							t0 += a64_enc.AI_OPS
							t1:32 = mem16[t0 + a64_enc.AO_KIND]
							if t1 == a64_enc.AOP_REG then
								t1:32 = mem16[t0 + a64_enc.AO_A]
								a2 = mem64[stack + frame.v1]
								if t1 == a2 then
									t1 = mem64[t0 + a64_enc.AO_B]
									a2 = mem64[stack + frame.v2]
									if t1 == a2 then
										t0 += a64_enc.AO_SIZE
										t1:32 = mem16[t0 + a64_enc.AO_KIND]
										if t1 == a64_enc.AOP_REG then
											t1:32 = mem16[t0 + a64_enc.AO_A]
											a2 = mem64[stack + frame.v1]
											if t1 == a2 then
												t1 = mem64[t0 + a64_enc.AO_B]
												if t1 <u 31 then
													a0 = mem64[stack + frame.o0]
													mem64[a0 + a64_enc.AO_B] = t1
													a0 = mem64[stack + frame.prev_st]
													invoke mark_deleted
													t0 = mem64[stack + frame.chg]
													t0 += 1
													mem64[stack + frame.chg] = t0
												end
											end
										end
									end
								end
							end
						end
						goto .nx
					end
					if t1 ~= 3 then
						goto .nx
					end
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_and
					invoke sys.streq
					if r0 == 0 then
						goto .nx
					end
					t0 = mem64[stack + frame.prev_ins]
					t0 += a64_enc.AI_OPS
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_REG then
						goto .nx
					end
					t1:32 = mem16[t0 + a64_enc.AO_A]
					a2 = mem64[stack + frame.v1]
					if t1 ~= a2 then
						goto .nx
					end
					t1 = mem64[t0 + a64_enc.AO_B]
					a2 = mem64[stack + frame.v2]
					if t1 ~= a2 then
						goto .nx
					end
					t0 += a64_enc.AO_SIZE           // prev.o1 = src
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_REG then
						goto .nx
					end
					t1:32 = mem16[t0 + a64_enc.AO_A]
					a2 = mem64[stack + frame.v1]
					if t1 ~= a2 then
						goto .nx
					end
					t1 = mem64[t0 + a64_enc.AO_B]
					if t1 >=u 31 then
						goto .nx
					end
					mem64[stack + frame.v4] = t1    // s_reg
					t0 += a64_enc.AO_SIZE           // prev.o2 = imm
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
					// Check exact power of 2
					if r0 == 0 then
						goto .nx
					end
					t0 = r0
					t0 -= 1
					t0 &= r0
					if t0 ~= 0 then
						goto .nx
					end
					t1 = 0
					t0 = r0
					t0 &= 1
					while t0 == 0 do
						r0 >>= 1
						t1 += 1
						t0 = r0
						t0 &= 1
					end
					t0 = mem64[stack + frame.v1]
					if t0 == a64_enc.RCLS_W then
						if t1 >=u 32 then
							goto .nx
						end
					end
					a0 = t1
					a1 = 0
					a2 = mem64[st + sapphire.SN_LINE]
					a3 = mem64[st + sapphire.SN_FILE]
					invoke expr.make_int
					mem64[stack + frame.v5] = r0
					a0 = st
					a1 = ins
					a2 = 3
					invoke grow_a64_insn
					ins = r0
					t0 = mem64[stack + frame.v0]
					if t0 ~= 0 then
						addr.near @t1, advise.m_tbnz
					else
						addr.near @t1, advise.m_tbz
					end
					mem64[ins + a64_enc.AI_MNEM] = t1
					a0 = ins
					a0 += a64_enc.AI_OPS
					t0 = mem64[stack + frame.v4]
					mem64[a0 + a64_enc.AO_B] = t0
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_IMM
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					t0 = mem64[stack + frame.v5]
					mem64[a0 + a64_enc.AO_E] = t0
					t1 = mem64[st + sapphire.SN_LINE]
					mem64[a0 + a64_enc.AO_LINE] = t1
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_IMM
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					t0 = mem64[stack + frame.v3]
					mem64[a0 + a64_enc.AO_E] = t0
					mem64[a0 + a64_enc.AO_LINE] = t1
					a0 = mem64[stack + frame.prev_st]
					invoke mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
					goto .nx
				end

				// Rule 4, 9 (str), 10a (frame sub+str): `str`/`strb`/`strh`
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_str
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 1                          // str (64/32)
					goto .a_str_go
				end
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_strb
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 2                          // strb
					goto .a_str_go
				end
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_strh
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 3                          // strh
					.a_str_go:
					mem64[stack + frame.v0] = t0    // 1=str, 2=strb, 3=strh
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .nx
					end
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_MEM then
						goto .nx
					end
					t0:32 = mem16[a0 + a64_enc.AO_A]
					t1 = mem64[a0 + a64_enc.AO_B]
					mem64[stack + frame.v1] = t0    // rcls
					mem64[stack + frame.v2] = t1    // rnum

					a0 = ctx
					a1 = idx
					invoke find_prev_opt_sugar
					if r0 <s 0 then
						goto .nx
					end
					mem64[stack + frame.v3] = r0    // prev_idx
					mem64[stack + frame.prev_st] = r1
					t0 = mem64[r1 + sapphire.SN_ARG1]
					if t0 == 0 then
						goto .nx
					end
					mem64[stack + frame.prev_ins] = t0
					t1 = mem64[t0 + a64_enc.AI_MNEM]
					mem64[stack + frame.pmn] = t1

					// Subrule 4: `mov r, #0` + `str[b|h] r, [mem]` -> `str[b|h] xzr/wzr, [mem]`
					// Rule A-dead-zext-store: `uxtb/uxth Wr, Ws` (+ optional non-interfering `ldr/mov`) + `strb/strh Wr, [mem]` (r dead) -> delete uxtb/uxth
					t1 = mem64[stack + frame.v2]
					if t1 <u 31 then
						// Check r dead after str
						addr.near @a2, advise.d_bit32_tbl
						a2:32 = mem32[a2 + t1 * 4]
						a3 = mem64[stack + frame.live_r]
						a3 &= a2
						if a3 == 0 then
							a0 = mem64[stack + frame.o1]
							a1 = t1
							invoke a64_mem_uses_reg
							if r0 == 0 then
								t0 = mem64[stack + frame.prev_ins]
								t1 = mem64[t0 + a64_enc.AI_NOPS]
								if t1 == 2 then
									// Check Rule A-dead-zext-store directly on prev (`uxtb/uxth Wr, Ws`)
									a2 = mem64[stack + frame.v0]
									if a2 >=u 2 then
										a0 = mem64[stack + frame.pmn]
										if a2 == 2 then
											addr.near @a1, advise.d_m_uxtb
										else
											addr.near @a1, advise.d_m_uxth
										end
										invoke sys.streq
										if r0 ~= 0 then
											t0 = mem64[stack + frame.prev_ins]
											t0 += a64_enc.AI_OPS
											t1:32 = mem16[t0 + a64_enc.AO_KIND]
											if t1 == a64_enc.AOP_REG then
												t1:32 = mem16[t0 + a64_enc.AO_A]
												if t1 == a64_enc.RCLS_W then
													t1 = mem64[t0 + a64_enc.AO_B]
													a2 = mem64[stack + frame.v2]
													if t1 == a2 then
														t0 += a64_enc.AO_SIZE
														t1:32 = mem16[t0 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_REG then
															t1:32 = mem16[t0 + a64_enc.AO_A]
															if t1 == a64_enc.RCLS_W then
																t1 = mem64[t0 + a64_enc.AO_B]
																if t1 <u 31 then
																	a2 = mem64[stack + frame.v2]
																	if t1 ~= a2 then
																		a0 = mem64[stack + frame.o1]
																		a3:32 = mem16[a0 + a64_enc.AO_A]
																		if a3 ~= a64_enc.AMEM_OFF then
																			if a3 ~= a64_enc.AMEM_REG then
																				goto .a_zst_prev1_skip
																			end
																		end
																	end
																	a0 = mem64[stack + frame.o0]
																	mem64[a0 + a64_enc.AO_B] = t1
																	a0 = mem64[stack + frame.prev_st]
																	invoke mark_deleted
																	t0 = mem64[stack + frame.chg]
																	t0 += 1
																	mem64[stack + frame.chg] = t0
																	goto .nx
																end
															.a_zst_prev1_skip:
															end
														end
													end
												end
											end
										end
										// Also check 1 intervening non-interfering `ldr`/`mov` between `uxtb/uxth Wr, Wr` and `strb/strh Wr, [mem]`
										t0 = mem64[stack + frame.prev_ins]
										t0 += a64_enc.AI_OPS
										t1:32 = mem16[t0 + a64_enc.AO_KIND]
										if t1 == a64_enc.AOP_REG then
											t1 = mem64[t0 + a64_enc.AO_B]
											a2 = mem64[stack + frame.v2]
											if t1 <u 31 then
												if t1 ~= a2 then
													a0 = mem64[stack + frame.pmn]
													addr.near @a1, advise.m_ldr
													invoke sys.streq
													if r0 ~= 0 then
														t0 = mem64[stack + frame.prev_ins]
														t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
														t1:32 = mem16[t0 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_MEM then
															t1:32 = mem16[t0 + a64_enc.AO_A]
															if t1 == a64_enc.AMEM_OFF then
																goto .a_zst_chk_mem
															elseif t1 == a64_enc.AMEM_REG then
																.a_zst_chk_mem:
																a0 = t0
																a1 = mem64[stack + frame.v2]
																invoke a64_mem_uses_reg
																if r0 == 0 then
																	goto .a_zst_prev2
																end
															end
														end
													else
														a0 = mem64[stack + frame.pmn]
														addr.near @a1, advise.m_mov
														invoke sys.streq
														if r0 ~= 0 then
															t0 = mem64[stack + frame.prev_ins]
															t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
															t1:32 = mem16[t0 + a64_enc.AO_KIND]
															if t1 == a64_enc.AOP_IMM then
																goto .a_zst_prev2
															elseif t1 == a64_enc.AOP_REG then
																t1 = mem64[t0 + a64_enc.AO_B]
																a2 = mem64[stack + frame.v2]
																if t1 ~= a2 then
																	.a_zst_prev2:
																	a0 = ctx
																	a1 = mem64[stack + frame.v3]
																	invoke find_prev_opt_sugar
																	if r0 >=s 0 then
																		mem64[stack + frame.v4] = r1
																		t0 = mem64[r1 + sapphire.SN_ARG1]
																		if t0 ~= 0 then
																			mem64[stack + frame.v5] = t0
																			t1 = mem64[t0 + a64_enc.AI_NOPS]
																			if t1 == 2 then
																				a0 = mem64[t0 + a64_enc.AI_MNEM]
																				a2 = mem64[stack + frame.v0]
																				if a2 == 2 then
																					addr.near @a1, advise.d_m_uxtb
																				else
																					addr.near @a1, advise.d_m_uxth
																				end
																				invoke sys.streq
																				if r0 ~= 0 then
																					t0 = mem64[stack + frame.v5]
																					t0 += a64_enc.AI_OPS
																					t1:32 = mem16[t0 + a64_enc.AO_KIND]
																					if t1 == a64_enc.AOP_REG then
																						t1:32 = mem16[t0 + a64_enc.AO_A]
																						if t1 == a64_enc.RCLS_W then
																							t1 = mem64[t0 + a64_enc.AO_B]
																							a2 = mem64[stack + frame.v2]
																							if t1 == a2 then
																								t0 += a64_enc.AO_SIZE
																								t1:32 = mem16[t0 + a64_enc.AO_KIND]
																								if t1 == a64_enc.AOP_REG then
																									t1:32 = mem16[t0 + a64_enc.AO_A]
																									if t1 == a64_enc.RCLS_W then
																										t1 = mem64[t0 + a64_enc.AO_B]
																										if t1 == a2 then
																											a0 = mem64[stack + frame.v4]
																											invoke mark_deleted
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
									a0 = mem64[stack + frame.pmn]
									addr.near @a1, advise.m_mov
									invoke sys.streq
									if r0 ~= 0 then
										t0 = mem64[stack + frame.prev_ins]
										t0 += a64_enc.AI_OPS
										t1:32 = mem16[t0 + a64_enc.AO_KIND]
										if t1 == a64_enc.AOP_REG then
											t1 = mem64[t0 + a64_enc.AO_B]
											a2 = mem64[stack + frame.v2]
											if t1 == a2 then
												t0 += a64_enc.AO_SIZE
												t1:32 = mem16[t0 + a64_enc.AO_KIND]
												if t1 == a64_enc.AOP_REG then
													// Rule A-copy-prop: `mov t, s; str[b|h] t, [mem]` (t dead, non-writeback mem) -> `str[b|h] s, [mem]`
													a0 = mem64[stack + frame.o1]
													a2:32 = mem16[a0 + a64_enc.AO_A]
													if a2 ~= a64_enc.AMEM_OFF then
														if a2 ~= a64_enc.AMEM_REG then
															goto .nx
														end
													end
													t1:32 = mem16[t0 + a64_enc.AO_A]
													a2 = mem64[stack + frame.v1]
													if t1 == a2 then
														t1:32 = mem16[t0 - a64_enc.AO_SIZE + a64_enc.AO_A]
														if t1 == a2 then
															t1 = mem64[t0 + a64_enc.AO_B]
															if t1 <u 31 then
																a0 = mem64[stack + frame.o0]
																mem64[a0 + a64_enc.AO_B] = t1
																a0 = mem64[stack + frame.prev_st]
																invoke mark_deleted
																t0 = mem64[stack + frame.chg]
																t0 += 1
																mem64[stack + frame.chg] = t0
																goto .nx
															end
														end
													end
												elseif t1 == a64_enc.AOP_IMM then
													a0 = mem64[stack + frame.prev_st]
													a1 = mem64[t0 + a64_enc.AO_E]
													invoke advise.eval_pure_i64
													if r1 ~= 0 then
														if r0 == 0 then
															a0 = mem64[stack + frame.o0]
															t0 = 31
															mem64[a0 + a64_enc.AO_B] = t0
															a0 = mem64[stack + frame.prev_st]
															invoke mark_deleted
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

					// Only 64-bit `str Xr, [base, off]` for pair & frame-preidx rules
					t0 = mem64[stack + frame.v0]
					if t0 ~= 1 then
						goto .nx
					end
					t0 = mem64[stack + frame.v1]
					if t0 ~= a64_enc.RCLS_X then
						goto .nx
					end
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a1 + a64_enc.AO_A]
					if t0 ~= a64_enc.AMEM_OFF then
						goto .nx
					end

					// Subrule 10a: `sub sp, sp, #imm` + `str Xr, [sp]` -> `str Xr, [sp, #-imm]!`
					t0 = mem64[stack + frame.v2]
					if t0 <u 31 then
						t0 = mem64[a1 + a64_enc.AO_B]
						if t0 == 31 then
							t1 = mem64[a1 + a64_enc.AO_E]
							if t1 ~= 0 then
								a0 = st
								a1 = t1
								invoke advise.eval_pure_i64
								if r1 == 0 then
									goto .a_s10a_skip
								end
								if r0 ~= 0 then
									goto .a_s10a_skip
								end
							end
							t0 = mem64[stack + frame.prev_ins]
							t1 = mem64[t0 + a64_enc.AI_NOPS]
							if t1 == 3 then
								a0 = mem64[stack + frame.pmn]
								addr.near @a1, advise.m_sub
								invoke sys.streq
								if r0 ~= 0 then
									t0 = mem64[stack + frame.prev_ins]
									t0 += a64_enc.AI_OPS
									t1:32 = mem16[t0 + a64_enc.AO_A]
									if t1 == a64_enc.RCLS_SP then
										t0 += a64_enc.AO_SIZE
										t1:32 = mem16[t0 + a64_enc.AO_A]
										if t1 == a64_enc.RCLS_SP then
											t0 += a64_enc.AO_SIZE
											t1:32 = mem16[t0 + a64_enc.AO_KIND]
											if t1 == a64_enc.AOP_IMM then
												a0 = mem64[stack + frame.prev_st]
												a1 = mem64[t0 + a64_enc.AO_E]
												invoke advise.eval_pure_i64
												if r1 ~= 0 then
													if r0 >=s 16 then
														if r0 <=s 255 then
															t0 = r0
															t0 &= 15
															if t0 == 0 then
																a0 := r0
																a0 = -a0
																a1 = -1
																a2 = mem64[st + sapphire.SN_LINE]
																a3 = mem64[st + sapphire.SN_FILE]
																invoke expr.make_int
																a1 = mem64[stack + frame.o1]
																t0 = a64_enc.AMEM_PRE
																mem16[a1 + a64_enc.AO_A] = t0:32
																mem64[a1 + a64_enc.AO_E] = r0
																a0 = mem64[stack + frame.prev_st]
																invoke mark_deleted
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
					.a_s10a_skip:

					// Subrule 9a: adjacent `str Xr1, [b, o1]` + `str Xr2, [b, o2]` -> `stp`
					t0 = mem64[stack + frame.prev_ins]
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 ~= 2 then
						goto .nx
					end
					a0 = mem64[stack + frame.pmn]
					addr.near @a1, advise.m_str
					invoke sys.streq
					if r0 == 0 then
						goto .nx
					end
					t0 = 0                          // is_load = 0
					goto .a_pair_try
				end

				// Rule A-SLF (#246): adjacent `str Rt, [sp, #off]; ldr Rd, [sp, #off]` -> delete (X, Rd==Rt) or `mov Rd, Rt`
				// Rule 9b: adjacent `ldr Xr1, [b, o1]` + `ldr Xr2, [b, o2]` -> `ldp`
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_ldr
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .nx
					end
					t0:32 = mem16[a0 + a64_enc.AO_A]
					if t0 ~= a64_enc.RCLS_X then
						if t0 ~= a64_enc.RCLS_W then
							goto .nx
						end
					end
					mem64[stack + frame.v0] = t0    // dst_cls (RCLS_X or RCLS_W)
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_MEM then
						goto .nx
					end
					t0:32 = mem16[a1 + a64_enc.AO_A]
					if t0 ~= a64_enc.AMEM_OFF then
						goto .nx
					end
					t1 = mem64[a0 + a64_enc.AO_B]
					mem64[stack + frame.v2] = t1    // r2 (Rd)
					a0 = ctx
					a1 = idx
					invoke find_prev_opt_sugar
					if r0 <s 0 then
						goto .nx
					end
					mem64[stack + frame.prev_st] = r1
					t0 = mem64[r1 + sapphire.SN_ARG1]
					if t0 == 0 then
						goto .nx
					end
					mem64[stack + frame.prev_ins] = t0
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 ~= 2 then
						goto .nx
					end
					// Check Rule A-SLF first: prev == `str Rt, [sp, #off]` with same width & offset
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_str
					invoke sys.streq
					if r0 ~= 0 then
						a1 = mem64[stack + frame.o1]
						t0 = mem64[a1 + a64_enc.AO_B]
						if t0 ~= 31 then
							goto .nx                // private stack [sp, #off] only (never MMIO)
						end
						t0 = mem64[stack + frame.v2]
						if t0 >=u 31 then
							goto .nx                // skip ldr xzr/wzr
						end
						t0 = mem64[stack + frame.prev_ins]
						t0 += a64_enc.AI_OPS
						t1:32 = mem16[t0 + a64_enc.AO_KIND]
						if t1 ~= a64_enc.AOP_REG then
							goto .nx
						end
						t1:32 = mem16[t0 + a64_enc.AO_A]
						a2 = mem64[stack + frame.v0]
						if t1 ~= a2 then
							goto .nx                // exact same register width (X or W)
						end
						t1 = mem64[t0 + a64_enc.AO_B]
						mem64[stack + frame.v1] = t1 // Rt (0..31, incl. xzr/wzr)
						t0 += a64_enc.AO_SIZE       // prev.o1 = mem1
						t1:32 = mem16[t0 + a64_enc.AO_KIND]
						if t1 ~= a64_enc.AOP_MEM then
							goto .nx
						end
						t1:32 = mem16[t0 + a64_enc.AO_A]
						if t1 ~= a64_enc.AMEM_OFF then
							goto .nx
						end
						t1 = mem64[t0 + a64_enc.AO_B]
						if t1 ~= 31 then
							goto .nx
						end
						// Eval off1
						t1 = mem64[t0 + a64_enc.AO_E]
						if t1 == 0 then
							r0 = 0
						else
							a0 = mem64[stack + frame.prev_st]
							a1 = t1
							invoke advise.eval_pure_i64
							if r1 == 0 then
								goto .nx
							end
						end
						mem64[stack + frame.v4] = r0 // off1
						// Eval off2
						a1 = mem64[stack + frame.o1]
						t1 = mem64[a1 + a64_enc.AO_E]
						if t1 == 0 then
							r0 = 0
						else
							a0 = st
							a1 = t1
							invoke advise.eval_pure_i64
							if r1 == 0 then
								goto .nx
							end
						end
						t0 = mem64[stack + frame.v4]
						if r0 ~= t0 then
							goto .nx
						end
						// Exact match! If 64-bit RCLS_X and Rd == Rt, drop the redundant ldr;
						// otherwise (Rd != Rt or 32-bit RCLS_W preserving zero-ext) emit `mov Rd, Rt`.
						t0 = mem64[stack + frame.v0]
						t1 = mem64[stack + frame.v1] // Rt
						a2 = mem64[stack + frame.v2] // Rd
						if t0 == a64_enc.RCLS_X then
							if t1 == a2 then
								a0 = st
								invoke mark_deleted
								t0 = mem64[stack + frame.chg]
								t0 += 1
								mem64[stack + frame.chg] = t0
								goto .nx
							end
						end
						addr.near @a0, advise.m_mov
						mem64[ins + a64_enc.AI_MNEM] = a0
						a1 = mem64[stack + frame.o1]
						a0 = a64_enc.AOP_REG
						mem16[a1 + a64_enc.AO_KIND] = a0:32
						mem16[a1 + a64_enc.AO_A] = t0:32
						mem64[a1 + a64_enc.AO_B] = t1
						a0 = 0
						mem16[a1 + a64_enc.AO_C] = a0:32
						mem8[a1 + a64_enc.AO_D] = a0:32
						mem64[a1 + a64_enc.AO_E] = a0
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
						goto .nx
					end
					// Otherwise try Rule 9b (ldp): requires RCLS_X and prev == ldr
					t0 = mem64[stack + frame.v0]
					if t0 ~= a64_enc.RCLS_X then
						goto .nx
					end
					t0 = mem64[stack + frame.prev_ins]
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_ldr
					invoke sys.streq
					if r0 == 0 then
						goto .nx
					end
					t0 = 1                          // is_load = 1

					.a_pair_try:
					mem64[stack + frame.v0] = t0    // is_load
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
					mem64[stack + frame.v1] = t1    // r1
					t0 += a64_enc.AO_SIZE           // prev.o1 = mem1
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_MEM then
						goto .nx
					end
					t1:32 = mem16[t0 + a64_enc.AO_A]
					if t1 ~= a64_enc.AMEM_OFF then
						goto .nx
					end
					a1 = mem64[stack + frame.o1]
					t1 = mem64[t0 + a64_enc.AO_B]
					a2 = mem64[a1 + a64_enc.AO_B]
					if t1 ~= a2 then
						goto .nx
					end
					mem64[stack + frame.v3] = t1    // base
					// For ldp: r1 < 31, r2 < 31, r1 != r2, r1 != base
					t1 = mem64[stack + frame.v0]
					if t1 ~= 0 then
						a2 = mem64[stack + frame.v1]
						a3 = mem64[stack + frame.v2]
						if a2 >=u 31 then
							goto .nx
						end
						if a3 >=u 31 then
							goto .nx
						end
						if a2 == a3 then
							goto .nx
						end
						t1 = mem64[stack + frame.v3]
						if a2 == t1 then
							goto .nx
						end
					end
					// Eval off1
					t1 = mem64[t0 + a64_enc.AO_E]
					if t1 == 0 then
						r0 = 0
					else
						a0 = mem64[stack + frame.prev_st]
						a1 = t1
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .nx
						end
					end
					mem64[stack + frame.v4] = r0    // off1
					// Eval off2
					a1 = mem64[stack + frame.o1]
					t1 = mem64[a1 + a64_enc.AO_E]
					if t1 == 0 then
						r0 = 0
					else
						a0 = st
						a1 = t1
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .nx
						end
					end
					mem64[stack + frame.v5] = r0    // off2
					t0 = mem64[stack + frame.v4]    // off1
					t1 = t0
					t1 &= 7
					if t1 ~= 0 then
						goto .nx
					end
					t1 = r0
					t1 &= 7
					if t1 ~= 0 then
						goto .nx
					end
					// Check adjacency: off2 == off1 + 8 OR off1 == off2 + 8
					a2 = t0
					a2 += 8
					if r0 == a2 then
						// min_off = off1, r_lo = r1, r_hi = r2
						a2 = t0
					else
						a2 = r0
						a2 += 8
						if t0 ~= a2 then
							goto .nx
						end
						// min_off = off2, swap r1/r2
						a2 = r0
						t0 = mem64[stack + frame.v1]
						t1 = mem64[stack + frame.v2]
						mem64[stack + frame.v1] = t1
						mem64[stack + frame.v2] = t0
					end
					t0 = -512
					if a2 <s t0 then
						goto .nx
					end
					if a2 >s 504 then
						goto .nx
					end
					// Issue #245: require 16-byte aligned pair offset (min_off & 15 == 0) so 16B stp/ldp
					// never splits across 16B L1D banks / 64B cachelines or triggers STLF stalls on ARMv8/Oryon.
					t0 = a2
					t0 &= 15
					if t0 ~= 0 then
						goto .nx
					end
					mem64[stack + frame.v4] = a2    // min_off
					a0 = a2
					a1 = a0
					a1 >>>= 63
					a2 = mem64[st + sapphire.SN_LINE]
					a3 = mem64[st + sapphire.SN_FILE]
					invoke expr.make_int
					mem64[stack + frame.v5] = r0
					a0 = st
					a1 = ins
					a2 = 3
					invoke grow_a64_insn
					ins = r0
					t0 = mem64[stack + frame.v0]
					if t0 ~= 0 then
						addr.near @t1, advise.m_ldp
					else
						addr.near @t1, advise.m_stp
					end
					mem64[ins + a64_enc.AI_MNEM] = t1
					t1 = mem64[st + sapphire.SN_LINE]
					a0 = ins
					a0 += a64_enc.AI_OPS
					t0 = a64_enc.AOP_REG
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					mem64[a0 + a64_enc.AO_LINE] = t1
					t0 = a64_enc.RCLS_X
					mem16[a0 + a64_enc.AO_A] = t0:32
					t0 = mem64[stack + frame.v1]
					mem64[a0 + a64_enc.AO_B] = t0
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_REG
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					mem64[a0 + a64_enc.AO_LINE] = t1
					t0 = a64_enc.RCLS_X
					mem16[a0 + a64_enc.AO_A] = t0:32
					t0 = mem64[stack + frame.v2]
					mem64[a0 + a64_enc.AO_B] = t0
					a0 += a64_enc.AO_SIZE
					t0 = a64_enc.AOP_MEM
					mem16[a0 + a64_enc.AO_KIND] = t0:32
					mem64[a0 + a64_enc.AO_LINE] = t1
					t0 = a64_enc.AMEM_OFF
					mem16[a0 + a64_enc.AO_A] = t0:32
					t0 = mem64[stack + frame.v3]
					mem64[a0 + a64_enc.AO_B] = t0
					t0 = mem64[stack + frame.v5]
					mem64[a0 + a64_enc.AO_E] = t0
					a0 = mem64[stack + frame.prev_st]
					invoke mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
					goto .nx
				end

				// Rule 7 (2-op cmp): `lsl|lsr|asr d, s, #k` + `cmp lhs, d` -> `cmp lhs, s, <mod> #k`
				a0 = mem64[stack + frame.mn]
				addr.near @a1, advise.m_cmp
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.o0]
					a1 = mem64[stack + frame.o1]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					t1:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						if t1 == a64_enc.AOP_REG then
							t0:32 = mem16[a0 + a64_enc.AO_A]
							t1:32 = mem16[a1 + a64_enc.AO_A]
							if t0 == t1 then
								if t0 == a64_enc.RCLS_X then
									goto .a_cmp_sh_ok
								end
								if t0 == a64_enc.RCLS_W then
									.a_cmp_sh_ok:
									mem64[stack + frame.v0] = t0    // rcls
									t0 = mem64[a0 + a64_enc.AO_B]   // lhs
									t1 = mem64[a1 + a64_enc.AO_B]   // rhs = d
									if t0 <u 31 then
										if t1 <u 31 then
											if t0 ~= t1 then
												mem64[stack + frame.v1] = t1
												// d must be dead after cmp
												addr.near @a2, advise.d_bit32_tbl
												a2:32 = mem32[a2 + t1 * 4]
												a3 = mem64[stack + frame.live_r]
												a3 &= a2
												if a3 == 0 then
													a0 = ctx
													a1 = idx
													invoke find_prev_opt_sugar
													if r0 >=s 0 then
														mem64[stack + frame.prev_st] = r1
														t0 = mem64[r1 + sapphire.SN_ARG1]
														if t0 ~= 0 then
															mem64[stack + frame.prev_ins] = t0
															t1 = mem64[t0 + a64_enc.AI_NOPS]
															if t1 == 2 then
																// Rule A-copy-prop-cmp: `mov d, s` + `cmp lhs, d` (d dead, same class, s<31) -> `cmp lhs, s`
																a0 = mem64[t0 + a64_enc.AI_MNEM]
																addr.near @a1, advise.m_mov
																invoke sys.streq
																if r0 ~= 0 then
																	t0 = mem64[stack + frame.prev_ins]
																	t0 += a64_enc.AI_OPS
																	t1:32 = mem16[t0 + a64_enc.AO_KIND]
																	if t1 == a64_enc.AOP_REG then
																		a2:32 = mem16[t0 + a64_enc.AO_A]
																		a3 = mem64[stack + frame.v0]
																		if a2 == a3 then
																			a2 = mem64[t0 + a64_enc.AO_B]
																			a3 = mem64[stack + frame.v1]
																			if a2 == a3 then
																				t0 += a64_enc.AO_SIZE
																				t1:32 = mem16[t0 + a64_enc.AO_KIND]
																				if t1 == a64_enc.AOP_REG then
																					a2:32 = mem16[t0 + a64_enc.AO_A]
																					a3 = mem64[stack + frame.v0]
																					if a2 == a3 then
																						a2 = mem64[t0 + a64_enc.AO_B]
																						if a2 <u 31 then
																							a0 = mem64[stack + frame.o1]
																							mem64[a0 + a64_enc.AO_B] = a2
																							a0 = mem64[stack + frame.prev_st]
																							invoke mark_deleted
																							t0 = mem64[stack + frame.chg]
																							t0 += 1
																							mem64[stack + frame.chg] = t0
																						end
																					end
																				end
																			end
																		end
																	end
																end
															elseif t1 == 3 then
																a0 = mem64[t0 + a64_enc.AI_MNEM]
																addr.near @a1, opt_a64_sh_tbl
																invoke a64_enc.lookup_tbl
																if r0 ~= 0 then
																	mem64[stack + frame.v2] = r1 // AMOD_*
																	t0 = mem64[stack + frame.prev_ins]
																	t0 += a64_enc.AI_OPS
																	t1:32 = mem16[t0 + a64_enc.AO_KIND]
																	if t1 == a64_enc.AOP_REG then
																		a2:32 = mem16[t0 + a64_enc.AO_A]
																		a3 = mem64[stack + frame.v0]
																		if a2 == a3 then
																			a2 = mem64[t0 + a64_enc.AO_B]
																			a3 = mem64[stack + frame.v1]
																			if a2 == a3 then
																				t0 += a64_enc.AO_SIZE
																				t1:32 = mem16[t0 + a64_enc.AO_KIND]
																				if t1 == a64_enc.AOP_REG then
																					a2:32 = mem16[t0 + a64_enc.AO_A]
																					a3 = mem64[stack + frame.v0]
																					if a2 == a3 then
																						a2 = mem64[t0 + a64_enc.AO_B]
																						if a2 <u 31 then
																							mem64[stack + frame.v3] = a2 // s
																							t0 += a64_enc.AO_SIZE
																							t1:32 = mem16[t0 + a64_enc.AO_KIND]
																							if t1 == a64_enc.AOP_IMM then
																								a1 = mem64[t0 + a64_enc.AO_E]
																								mem64[stack + frame.v4] = a1
																								a0 = mem64[stack + frame.prev_st]
																								invoke advise.eval_pure_i64
																								if r1 ~= 0 then
																									t0 = mem64[stack + frame.v0]
																									if t0 == a64_enc.RCLS_X then
																										t1 = 64
																									else
																										t1 = 32
																									end
																									if r0 >=s 1 then
																										if r0 <s t1 then
																											a0 = st
																											a1 = ins
																											a2 = 3
																											invoke grow_a64_insn
																											ins = r0
																											a0 = ins
																											a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
																											t0 = mem64[stack + frame.v3]
																											mem64[a0 + a64_enc.AO_B] = t0
																											a0 += a64_enc.AO_SIZE
																											t0 = a64_enc.AOP_MOD
																											mem16[a0 + a64_enc.AO_KIND] = t0:32
																											t0 = mem64[st + sapphire.SN_LINE]
																											mem64[a0 + a64_enc.AO_LINE] = t0
																											t0 = mem64[stack + frame.v2]
																											mem16[a0 + a64_enc.AO_A] = t0:32
																											t0 = mem64[stack + frame.v4]
																											mem64[a0 + a64_enc.AO_B] = t0
																											a0 = mem64[stack + frame.prev_st]
																											invoke mark_deleted
																											t0 = mem64[stack + frame.chg]
																											t0 += 1
																											mem64[stack + frame.chg] = t0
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
								end
							end
						end
					end
					goto .nx
				end

				// Rule 3b/3c: `mov d, s` + 2-op unary `neg|mvn|rev|rev16|clz|rbit|uxtb|uxth|sxtb|sxth|sxtw d, d`
				a0 = mem64[stack + frame.mn]
				addr.near @a1, opt_a64_un_tbl
				invoke a64_enc.lookup_tbl
				if r0 ~= 0 then
					mem64[stack + frame.v0] = r1    // 1=same-cls, 2=sxt (src is W)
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
					t0 = mem64[a0 + a64_enc.AO_B]
					t1 = mem64[a1 + a64_enc.AO_B]
					if t0 ~= t1 then
						goto .nx
					end
					if t0 >=u 31 then
						goto .nx
					end
					mem64[stack + frame.v1] = t0    // d
					t0:32 = mem16[a1 + a64_enc.AO_A]
					mem64[stack + frame.v2] = t0    // src_cls
					a0 = ctx
					a1 = idx
					invoke find_prev_opt_sugar
					if r0 <s 0 then
						goto .nx
					end
					mem64[stack + frame.prev_st] = r1
					t0 = mem64[r1 + sapphire.SN_ARG1]
					if t0 == 0 then
						goto .nx
					end
					mem64[stack + frame.prev_ins] = t0
					t1 = mem64[t0 + a64_enc.AI_NOPS]
					if t1 ~= 2 then
						goto .nx
					end
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_mov
					invoke sys.streq
					if r0 == 0 then
						goto .nx
					end
					t0 = mem64[stack + frame.prev_ins]
					t0 += a64_enc.AI_OPS
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_REG then
						goto .nx
					end
					a2:32 = mem16[t0 + a64_enc.AO_A]
					a3 = mem64[t0 + a64_enc.AO_B]
					t1 = mem64[stack + frame.v1]
					if a3 ~= t1 then
						goto .nx
					end
					t0 += a64_enc.AO_SIZE
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 ~= a64_enc.AOP_REG then
						goto .nx
					end
					a3:32 = mem16[t0 + a64_enc.AO_A]
					if a2 ~= a3 then
						goto .nx
					end
					a3 = mem64[t0 + a64_enc.AO_B]
					if a3 >=u 31 then
						goto .nx
					end
					t1 = mem64[stack + frame.v0]
					if t1 == 1 then
						t1 = mem64[stack + frame.v2]
						if a2 ~= t1 then
							goto .nx
						end
					end
					a1 = mem64[stack + frame.o1]
					mem64[a1 + a64_enc.AO_B] = a3
					a0 = mem64[stack + frame.prev_st]
					invoke mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
				end
				goto .nx
			end

			// ---- 3-op rules ----
			if t0 ~= 3 then
				goto .nx
			end

			// Rule 10b: `ldr Xr, [sp]` + `add sp, sp, #imm` -> `ldr Xr, [sp], #imm`
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_add
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.o0]
				a1 = mem64[stack + frame.o1]
				a2 = mem64[stack + frame.o2]
				t0:32 = mem16[a0 + a64_enc.AO_A]
				if t0 == a64_enc.RCLS_SP then
					t0:32 = mem16[a1 + a64_enc.AO_A]
					if t0 == a64_enc.RCLS_SP then
						t0:32 = mem16[a2 + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_IMM then
							a0 = st
							a1 = mem64[a2 + a64_enc.AO_E]
							invoke advise.eval_pure_i64
							if r1 ~= 0 then
								if r0 >=s 16 then
									if r0 <=s 255 then
										t0 = r0
										t0 &= 15
										if t0 == 0 then
											mem64[stack + frame.v0] = r0
											a0 = ctx
											a1 = idx
											invoke find_prev_opt_sugar
											if r0 >=s 0 then
												mem64[stack + frame.prev_st] = r1
												t0 = mem64[r1 + sapphire.SN_ARG1]
												if t0 ~= 0 then
													mem64[stack + frame.prev_ins] = t0
													t1 = mem64[t0 + a64_enc.AI_NOPS]
													if t1 == 2 then
														a0 = mem64[t0 + a64_enc.AI_MNEM]
														addr.near @a1, advise.m_ldr
														invoke sys.streq
														if r0 ~= 0 then
															t0 = mem64[stack + frame.prev_ins]
															t0 += a64_enc.AI_OPS
															t1:32 = mem16[t0 + a64_enc.AO_A]
															if t1 == a64_enc.RCLS_X then
																t1 = mem64[t0 + a64_enc.AO_B]
																if t1 <u 31 then
																	t0 += a64_enc.AO_SIZE
																	t1:32 = mem16[t0 + a64_enc.AO_KIND]
																	if t1 == a64_enc.AOP_MEM then
																		t1:32 = mem16[t0 + a64_enc.AO_A]
																		if t1 == a64_enc.AMEM_OFF then
																			t1 = mem64[t0 + a64_enc.AO_B]
																			if t1 == 31 then
																				t1 = mem64[t0 + a64_enc.AO_E]
																				if t1 ~= 0 then
																					a0 = mem64[stack + frame.prev_st]
																					a1 = t1
																					invoke advise.eval_pure_i64
																					if r1 == 0 then
																						goto .a_s10b_skip
																					end
																					if r0 ~= 0 then
																						goto .a_s10b_skip
																					end
																				end
																				a0 = mem64[stack + frame.v0]
																				a1 = 0
																				a2 = mem64[st + sapphire.SN_LINE]
																				a3 = mem64[st + sapphire.SN_FILE]
																				invoke expr.make_int
																				t0 = mem64[stack + frame.prev_ins]
																				t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
																				t1 = a64_enc.AMEM_POST
																				mem16[t0 + a64_enc.AO_A] = t1:32
																				mem64[t0 + a64_enc.AO_E] = r0
																				a0 = st
																				invoke mark_deleted
																				t0 = mem64[stack + frame.chg]
																				t0 += 1
																				mem64[stack + frame.chg] = t0
																				goto .nx
																			end
																			.a_s10b_skip:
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
					goto .nx
				end
			end

			// Lookup 3-op ALU/shift/mul class:
			// bit0=3addr_mov_ok, bit1=shifted_reg_ok, bit2=commutative, bit3=is_add_for_madd, bit4=is_sub_for_msub
			a0 = mem64[stack + frame.mn]
			addr.near @a1, opt_a64_3op_tbl
			invoke a64_enc.lookup_tbl
			if r0 == 0 then
				goto .nx
			end
			mem64[stack + frame.v0] = r1            // flags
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
			t0:32 = mem16[a0 + a64_enc.AO_A]
			t1:32 = mem16[a1 + a64_enc.AO_A]
			if t0 ~= t1 then
				goto .nx
			end
			if t0 ~= a64_enc.RCLS_X then
				if t0 ~= a64_enc.RCLS_W then
					goto .nx
				end
			end
			mem64[stack + frame.v1] = t0            // rcls
			t0 = mem64[a0 + a64_enc.AO_B]
			t1 = mem64[a1 + a64_enc.AO_B]
			if t0 >=u 31 then
				goto .nx
			end
			if t1 >=u 31 then
				goto .nx
			end
			mem64[stack + frame.v2] = t0            // dst
			mem64[stack + frame.v3] = t1            // lhs

			a0 = ctx
			a1 = idx
			invoke find_prev_opt_sugar
			if r0 <s 0 then
				goto .nx
			end
			mem64[stack + frame.prev_st] = r1
			t0 = mem64[r1 + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .nx
			end
			mem64[stack + frame.prev_ins] = t0
			t1 = mem64[t0 + a64_enc.AI_MNEM]
			mem64[stack + frame.pmn] = t1

			// Rule A-ubfx: `lsr t, s, #k; and dst, t, #((1<<w)-1)` -> `ubfx dst, s, #k, #min(w, bits-k)`
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_and
			invoke sys.streq
			if r0 ~= 0 then
				a2 = mem64[stack + frame.o2]
				t0:32 = mem16[a2 + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_IMM then
					a0 = st
					a1 = mem64[a2 + a64_enc.AO_E]
					invoke advise.eval_pure_i64
					if r1 ~= 0 then
						if r0 >=u 1 then
							// Check r0 == (1 << w) - 1, i.e. (r0 & (r0 + 1)) == 0
							t0 = r0
							t0 += 1
							if t0 ~= 0 then
								t1 = t0
								t1 &= r0
								if t1 == 0 then
									// Compute w = ctz(r0 + 1)
									t1 = 0
									while t0 >u 1 do
										t0 >>= 1
										t1 += 1
									end
									mem64[stack + frame.v4] = t1    // w
									// Check t (v3=lhs) == dst (v2) OR t dead in live_out_r
									a2 = mem64[stack + frame.v3]
									a3 = mem64[stack + frame.v2]
									if a2 ~= a3 then
										addr.near @t0, advise.d_bit32_tbl
										t0:32 = mem32[t0 + a2 * 4]
										a3 = mem64[stack + frame.live_r]
										a3 &= t0
										if a3 ~= 0 then
											goto .a_ubfx_done
										end
									end
									// Verify prev is 3-op `lsr t, s, #k` of same rcls
									t0 = mem64[stack + frame.prev_ins]
									t1 = mem64[t0 + a64_enc.AI_NOPS]
									if t1 == 3 then
										a0 = mem64[stack + frame.pmn]
										addr.near @a1, advise.d_m_lsr
										invoke sys.streq
										if r0 ~= 0 then
											t0 = mem64[stack + frame.prev_ins]
											t0 += a64_enc.AI_OPS
											t1:32 = mem16[t0 + a64_enc.AO_KIND]
											if t1 == a64_enc.AOP_REG then
												a2:32 = mem16[t0 + a64_enc.AO_A]
												a3 = mem64[stack + frame.v1]
												if a2 == a3 then
													a2 = mem64[t0 + a64_enc.AO_B]
													a3 = mem64[stack + frame.v3]
													if a2 == a3 then
														t0 += a64_enc.AO_SIZE
														t1:32 = mem16[t0 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_REG then
															a2:32 = mem16[t0 + a64_enc.AO_A]
															a3 = mem64[stack + frame.v1]
															if a2 == a3 then
																a2 = mem64[t0 + a64_enc.AO_B]
																if a2 <u 31 then
																	mem64[stack + frame.v5] = a2    // s
																	t0 += a64_enc.AO_SIZE
																	t1:32 = mem16[t0 + a64_enc.AO_KIND]
																	if t1 == a64_enc.AOP_IMM then
																		a0 = mem64[stack + frame.prev_st]
																		a1 = mem64[t0 + a64_enc.AO_E]
																		invoke advise.eval_pure_i64
																		if r1 ~= 0 then
																			a2 = 64
																			t0 = mem64[stack + frame.v1]
																			if t0 == a64_enc.RCLS_W then
																				a2 = 32
																			end
																			if r0 >=u 1 then
																				if r0 <u a2 then
																					// Clamp w = min(w, bits - k)
																					mem64[stack + frame.v3] = r0    // k
																					t0 = a2
																					t0 -= r0                        // bits - k
																					t1 = mem64[stack + frame.v4]    // w
																					if t1 >u t0 then
																						t1 = t0
																						mem64[stack + frame.v4] = t1
																					end
																					// Grow to 4-op `ubfx dst, s, #k, #w`
																					a0 = st
																					a1 = ins
																					a2 = 4
																					invoke grow_a64_insn
																					ins = r0
																					addr.near @t0, advise.d_m_ubfx
																					mem64[ins + a64_enc.AI_MNEM] = t0
																					// o1 = s
																					t0 = ins
																					t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
																					t1 = mem64[stack + frame.v5]
																					mem64[t0 + a64_enc.AO_B] = t1
																					// o2 = #k
																					a0 = mem64[stack + frame.v3]
																					a1 = 0
																					a2 = mem64[st + sapphire.SN_LINE]
																					a3 = mem64[st + sapphire.SN_FILE]
																					invoke expr.make_int
																					t0 = ins
																					t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
																					t1 = a64_enc.AOP_IMM
																					mem16[t0 + a64_enc.AO_KIND] = t1:32
																					t1 = mem64[st + sapphire.SN_LINE]
																					mem64[t0 + a64_enc.AO_LINE] = t1
																					mem64[t0 + a64_enc.AO_E] = r0
																					// o3 = #w
																					a0 = mem64[stack + frame.v4]
																					a1 = 0
																					a2 = mem64[st + sapphire.SN_LINE]
																					a3 = mem64[st + sapphire.SN_FILE]
																					invoke expr.make_int
																					t0 = ins
																					t0 += a64_enc.AI_OPS + 3 * a64_enc.AO_SIZE
																					t1 = a64_enc.AOP_IMM
																					mem16[t0 + a64_enc.AO_KIND] = t1:32
																					t1 = mem64[st + sapphire.SN_LINE]
																					mem64[t0 + a64_enc.AO_LINE] = t1
																					mem64[t0 + a64_enc.AO_E] = r0
																					a0 = mem64[stack + frame.prev_st]
																					invoke mark_deleted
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
			.a_ubfx_done:

			// Rule A-mul-const: `mov t, #imm; mul dst, a, b` -> `lsl dst, x, #k` (pow2) or `add dst, x, x, lsl #k` (1+2^k)
			a0 = mem64[stack + frame.mn]
			addr.near @a1, advise.m_mul
			invoke sys.streq
			if r0 ~= 0 then
				a2 = mem64[stack + frame.o2]
				t0:32 = mem16[a2 + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[a2 + a64_enc.AO_A]
					t1 = mem64[stack + frame.v1]
					if t0 == t1 then
						t0 = mem64[a2 + a64_enc.AO_B]
						if t0 <u 31 then
							mem64[stack + frame.v4] = t0    // rhs
							t0 = mem64[stack + frame.prev_ins]
							t1 = mem64[t0 + a64_enc.AI_NOPS]
							if t1 == 2 then
								a0 = mem64[stack + frame.pmn]
								addr.near @a1, advise.m_mov
								invoke sys.streq
								if r0 ~= 0 then
									t0 = mem64[stack + frame.prev_ins]
									t0 += a64_enc.AI_OPS
									t1:32 = mem16[t0 + a64_enc.AO_KIND]
									if t1 == a64_enc.AOP_REG then
										a2:32 = mem16[t0 + a64_enc.AO_A]
										a3 = mem64[stack + frame.v1]
										mem64[stack + frame.v5] = a2        // prev_rcls
										if a2 ~= a3 then
											if a3 ~= a64_enc.RCLS_X then
												goto .a_mulc_done
											end
											if a2 ~= a64_enc.RCLS_W then
												goto .a_mulc_done
											end
										end
										a2 = mem64[t0 + a64_enc.AO_B]       // t
										// Match t against rhs (v4) or lhs (v3); require other != t
										a3 = mem64[stack + frame.v4]
										t1 = mem64[stack + frame.v3]
										if a2 == a3 then
											if t1 == a2 then
												goto .a_mulc_done
											end
											// x = lhs (t1)
										elseif a2 == t1 then
											t1 = a3                         // x = rhs
										else
											goto .a_mulc_done
										end
										// Require t == dst OR t dead in live_out_r
										a3 = mem64[stack + frame.v2]
										if a2 ~= a3 then
											addr.near @a0, advise.d_bit32_tbl
											a0:32 = mem32[a0 + a2 * 4]
											a3 = mem64[stack + frame.live_r]
											a3 &= a0
											if a3 ~= 0 then
												goto .a_mulc_done
											end
										end
										mem64[stack + frame.v4] = t1        // x (preserve frame.v3 = lhs for Rule 3a!)
										t0 += a64_enc.AO_SIZE               // prev.o1 = imm
										t1:32 = mem16[t0 + a64_enc.AO_KIND]
										if t1 == a64_enc.AOP_IMM then
											a0 = mem64[stack + frame.prev_st]
											a1 = mem64[t0 + a64_enc.AO_E]
											invoke advise.eval_pure_i64
											if r1 ~= 0 then
												t0 = mem64[stack + frame.v1]
												t1 = mem64[stack + frame.v5]
												if t0 == a64_enc.RCLS_X then
													if t1 == a64_enc.RCLS_W then
														r0:32 := r0:32
													end
												end
												a2 = 64
												if t0 == a64_enc.RCLS_W then
													a2 = 32
												end
												// Subcase 1: exact power of 2 -> `lsl dst, x, #k`
												if r0 >u 1 then
													t0 = r0
													t0 -= 1
													t0 &= r0
													if t0 == 0 then
														t1 = 0
														t0 = r0
														while t0 >u 1 do
															t0 >>= 1
															t1 += 1
														end
														if t1 <u a2 then
															a0 = t1
															a1 = 0
															a2 = mem64[st + sapphire.SN_LINE]
															a3 = mem64[st + sapphire.SN_FILE]
															invoke expr.make_int
															addr.near @t0, advise.d_m_lsl
															mem64[ins + a64_enc.AI_MNEM] = t0
															a1 = mem64[stack + frame.o1]
															t1 = mem64[stack + frame.v4]
															mem64[a1 + a64_enc.AO_B] = t1
															a1 = mem64[stack + frame.o2]
															t0 = a64_enc.AOP_IMM
															mem16[a1 + a64_enc.AO_KIND] = t0:32
															t0 = 0
															mem16[a1 + a64_enc.AO_A] = t0:32
															mem64[a1 + a64_enc.AO_B] = t0
															mem64[a1 + a64_enc.AO_E] = r0
															a0 = mem64[stack + frame.prev_st]
															invoke mark_deleted
															t0 = mem64[stack + frame.chg]
															t0 += 1
															mem64[stack + frame.chg] = t0
															goto .nx
														end
													end
													// Subcase 2: `1 + 2^k` (3, 5, 9, 17, ...) -> `add dst, x, x, lsl #k`
													if r0 >u 2 then
														t0 = r0
														t0 -= 1             // 2^k
														t1 = t0
														t1 -= 1
														t1 &= t0
														if t1 == 0 then
															t1 = 0
															while t0 >u 1 do
																t0 >>= 1
																t1 += 1
															end
															if t1 <u a2 then
																mem64[stack + frame.v5] = t1    // k
																a0 = st
																a1 = ins
																a2 = 4
																invoke grow_a64_insn
																ins = r0
																addr.near @t0, advise.m_add
																mem64[ins + a64_enc.AI_MNEM] = t0
																t0 = ins
																t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
																t1 = mem64[stack + frame.v4]
																mem64[t0 + a64_enc.AO_B] = t1
																t0 += a64_enc.AO_SIZE
																mem64[t0 + a64_enc.AO_B] = t1
																a0 = mem64[stack + frame.v5]
																a1 = 0
																a2 = mem64[st + sapphire.SN_LINE]
																a3 = mem64[st + sapphire.SN_FILE]
																invoke expr.make_int
																t0 = ins
																t0 += a64_enc.AI_OPS + 3 * a64_enc.AO_SIZE
																t1 = a64_enc.AOP_MOD
																mem16[t0 + a64_enc.AO_KIND] = t1:32
																t1 = mem64[st + sapphire.SN_LINE]
																mem64[t0 + a64_enc.AO_LINE] = t1
																t1 = a64_enc.AMOD_LSL
																mem16[t0 + a64_enc.AO_A] = t1:32
																mem64[t0 + a64_enc.AO_B] = r0
																a0 = mem64[stack + frame.prev_st]
																invoke mark_deleted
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
			.a_mulc_done:

			// Rule 3a: a64-mov-to-3addr (`mov d, s` + `op d, d, rhs` -> `op d, s, rhs`)
			t0 = mem64[stack + frame.v2]
			t1 = mem64[stack + frame.v3]
			if t0 == t1 then
				t0 = mem64[stack + frame.prev_ins]
				t1 = mem64[t0 + a64_enc.AI_NOPS]
				if t1 == 2 then
					a0 = mem64[stack + frame.pmn]
					addr.near @a1, advise.m_mov
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.prev_ins]
						t0 += a64_enc.AI_OPS
						t1:32 = mem16[t0 + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							a2:32 = mem16[t0 + a64_enc.AO_A]
							a3 = mem64[stack + frame.v1]
							if a2 == a3 then
								a2 = mem64[t0 + a64_enc.AO_B]
								a3 = mem64[stack + frame.v2]
								if a2 == a3 then
									t0 += a64_enc.AO_SIZE
									t1:32 = mem16[t0 + a64_enc.AO_KIND]
									if t1 == a64_enc.AOP_REG then
										a2:32 = mem16[t0 + a64_enc.AO_A]
										a3 = mem64[stack + frame.v1]
										if a2 == a3 then
											a2 = mem64[t0 + a64_enc.AO_B]
											if a2 <u 31 then
												// Substitute d -> s in op1 (and op2 if reg == d)
												a1 = mem64[stack + frame.o1]
												mem64[a1 + a64_enc.AO_B] = a2
												a1 = mem64[stack + frame.o2]
												t1:32 = mem16[a1 + a64_enc.AO_KIND]
												if t1 == a64_enc.AOP_REG then
													t1 = mem64[a1 + a64_enc.AO_B]
													a3 = mem64[stack + frame.v2]
													if t1 == a3 then
														mem64[a1 + a64_enc.AO_B] = a2
													end
												end
												a0 = mem64[stack + frame.prev_st]
												invoke mark_deleted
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

			// Remaining 3-op fusions require op2 == AOP_REG with matching rcls and < 31
			a2 = mem64[stack + frame.o2]
			t0:32 = mem16[a2 + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				goto .nx
			end
			t0:32 = mem16[a2 + a64_enc.AO_A]
			t1 = mem64[stack + frame.v1]
			if t0 ~= t1 then
				goto .nx
			end
			t0 = mem64[a2 + a64_enc.AO_B]
			if t0 >=u 31 then
				goto .nx
			end
			mem64[stack + frame.v4] = t0            // rhs

			t0 = mem64[stack + frame.prev_ins]
			t1 = mem64[t0 + a64_enc.AI_NOPS]
			if t1 == 2 then
				// Rule 3d (A-copy-prop-3op): `mov rhs, s` + `op d, lhs, rhs` (rhs dead or d==rhs, same class, s<31) -> `op d, lhs, s`
				// Rule A-and-all1: `mov rhs, #0xffffffff` + `and Wd, Wn, Wrhs` (rhs dead or d==rhs) -> `mov Wd, Wn`
				a0 = mem64[stack + frame.pmn]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 ~= 0 then
					// Check rhs dead in live_r OR d == rhs
					t0 = mem64[stack + frame.v4]
					t1 = mem64[stack + frame.v2]
					if t0 ~= t1 then
						addr.near @a2, advise.d_bit32_tbl
						a2:32 = mem32[a2 + t0 * 4]
						a3 = mem64[stack + frame.live_r]
						a3 &= a2
						if a3 ~= 0 then
							goto .nx
						end
					end
					t0 = mem64[stack + frame.prev_ins]
					t0 += a64_enc.AI_OPS
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 == a64_enc.AOP_REG then
						a2 = mem64[t0 + a64_enc.AO_B]
						a3 = mem64[stack + frame.v4]
						if a2 == a3 then
							a2:32 = mem16[t0 + a64_enc.AO_A]
							t0 += a64_enc.AO_SIZE
							t1:32 = mem16[t0 + a64_enc.AO_KIND]
							if t1 == a64_enc.AOP_REG then
								a3 = mem64[stack + frame.v1]
								if a2 == a3 then
									a2:32 = mem16[t0 + a64_enc.AO_A]
									if a2 == a3 then
										a2 = mem64[t0 + a64_enc.AO_B]
										if a2 <u 31 then
											a1 = mem64[stack + frame.o2]
											mem64[a1 + a64_enc.AO_B] = a2
											// Also substitute lhs if lhs == rhs
											t1 = mem64[stack + frame.v3]
											a3 = mem64[stack + frame.v4]
											if t1 == a3 then
												a1 = mem64[stack + frame.o1]
												mem64[a1 + a64_enc.AO_B] = a2
											end
											a0 = mem64[stack + frame.prev_st]
											invoke mark_deleted
											t0 = mem64[stack + frame.chg]
											t0 += 1
											mem64[stack + frame.chg] = t0
											goto .nx
										end
									end
								end
							elseif t1 == a64_enc.AOP_IMM then
								// Rule A-and-all1: `mov Xrhs/Wrhs, #0xffffffff` + `and Wd, Wn, Wrhs` -> `mov Wd, Wn`
								a3 = mem64[stack + frame.v1]
								if a3 == a64_enc.RCLS_W then
									a3 = mem64[stack + frame.v3]
									a2 = mem64[stack + frame.v4]
									if a3 ~= a2 then
										a0 = mem64[stack + frame.mn]
										addr.near @a1, advise.m_and
										invoke sys.streq
										if r0 ~= 0 then
											t0 = mem64[stack + frame.prev_ins]
											t0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
											a0 = mem64[stack + frame.prev_st]
											a1 = mem64[t0 + a64_enc.AO_E]
											invoke advise.eval_pure_i64
											if r1 ~= 0 then
												r0:32 := r0:32
												movi @t1, 0xffffffff
												if r0 == t1 then
													addr.near @t0, advise.m_mov
													mem64[ins + a64_enc.AI_MNEM] = t0
													t0 = 2
													mem64[ins + a64_enc.AI_NOPS] = t0
													a0 = mem64[stack + frame.prev_st]
													invoke mark_deleted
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
				goto .nx
			end
			if t1 ~= 3 then
				goto .nx
			end

			// Rule 8: a64-mul-addsub-to-madd (`mul t, a, b` + `add|sub dst, acc, t` -> `madd|msub dst, a, b, acc`)
			t0 = mem64[stack + frame.v0]
			t0 &= 24                                // bit3=add, bit4=sub
			if t0 ~= 0 then
				a0 = mem64[stack + frame.pmn]
				addr.near @a1, advise.m_mul
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.prev_ins]
					t0 += a64_enc.AI_OPS
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 == a64_enc.AOP_REG then
						a2:32 = mem16[t0 + a64_enc.AO_A]
						a3 = mem64[stack + frame.v1]
						if a2 == a3 then
							a2 = mem64[t0 + a64_enc.AO_B]   // mul_dst = t
							if a2 <u 31 then
								// Check t == dst OR t dead in live_out_r
								a3 = mem64[stack + frame.v2]
								if a2 ~= a3 then
									addr.near @t1, advise.d_bit32_tbl
									t1:32 = mem32[t1 + a2 * 4]
									a3 = mem64[stack + frame.live_r]
									a3 &= t1
									if a3 ~= 0 then
										goto .nx
									end
								end
								// Determine acc: rhs == t -> acc = lhs; else if add && lhs == t -> acc = rhs
								a3 = mem64[stack + frame.v3] // lhs
								t1 = mem64[stack + frame.v4] // rhs
								if t1 == a2 then
									if a3 == a2 then
										goto .nx
									end
									mem64[stack + frame.v5] = a3
								else
									t1 = mem64[stack + frame.v0]
									t1 &= 8                 // add only
									if t1 == 0 then
										goto .nx
									end
									if a3 ~= a2 then
										goto .nx
									end
									t1 = mem64[stack + frame.v4]
									if t1 == a2 then
										goto .nx
									end
									mem64[stack + frame.v5] = t1
								end
								// Verify mul op1 (a) & op2 (b) are regs < 31 with matching rcls
								t0 += a64_enc.AO_SIZE
								a2 = mem64[t0 + a64_enc.AO_B]
								if a2 >=u 31 then
									goto .nx
								end
								t0 += a64_enc.AO_SIZE
								a3 = mem64[t0 + a64_enc.AO_B]
								if a3 >=u 31 then
									goto .nx
								end
								mem64[stack + frame.v2] = a2
								mem64[stack + frame.v3] = a3
								a0 = st
								a1 = ins
								a2 = 4
								invoke grow_a64_insn
								ins = r0
								t0 = mem64[stack + frame.v0]
								t0 &= 8
								if t0 ~= 0 then
									addr.near @t1, advise.d_m_madd
								else
									addr.near @t1, advise.d_m_msub
								end
								mem64[ins + a64_enc.AI_MNEM] = t1
								t1 = mem64[st + sapphire.SN_LINE]
								a0 = ins
								a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
								t0 = mem64[stack + frame.v2]
								mem64[a0 + a64_enc.AO_B] = t0
								a0 += a64_enc.AO_SIZE
								t0 = mem64[stack + frame.v3]
								mem64[a0 + a64_enc.AO_B] = t0
								a0 += a64_enc.AO_SIZE
								t0 = a64_enc.AOP_REG
								mem16[a0 + a64_enc.AO_KIND] = t0:32
								mem64[a0 + a64_enc.AO_LINE] = t1
								t0 = mem64[stack + frame.v1]
								mem16[a0 + a64_enc.AO_A] = t0:32
								t0 = mem64[stack + frame.v5]
								mem64[a0 + a64_enc.AO_B] = t0
								a0 = mem64[stack + frame.prev_st]
								invoke mark_deleted
								t0 = mem64[stack + frame.chg]
								t0 += 1
								mem64[stack + frame.chg] = t0
								goto .nx
							end
						end
					end
				end
			end

			// Rule 7 (3-op): `lsl|lsr|asr d, s, #k` + `add|sub|and|orr|eor dst, lhs, rhs` -> shifted reg
			t0 = mem64[stack + frame.v0]
			t0 &= 2                                 // shifted_reg_ok
			if t0 == 0 then
				goto .nx
			end
			a0 = mem64[stack + frame.pmn]
			addr.near @a1, opt_a64_sh_tbl
			invoke a64_enc.lookup_tbl
			if r0 == 0 then
				goto .nx
			end
			mem64[stack + frame.v5] = r1            // AMOD_*
			t0 = mem64[stack + frame.prev_ins]
			t0 += a64_enc.AI_OPS
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_REG then
				goto .nx
			end
			a2:32 = mem16[t0 + a64_enc.AO_A]
			a3 = mem64[stack + frame.v1]
			if a2 ~= a3 then
				goto .nx
			end
			a2 = mem64[t0 + a64_enc.AO_B]           // shift dst = d
			if a2 >=u 31 then
				goto .nx
			end
			// Check d == dst OR d dead in live_out_r
			a3 = mem64[stack + frame.v2]
			if a2 ~= a3 then
				addr.near @t1, advise.d_bit32_tbl
				t1:32 = mem32[t1 + a2 * 4]
				a3 = mem64[stack + frame.live_r]
				a3 &= t1
				if a3 ~= 0 then
					goto .nx
				end
			end
			// Determine unshifted operand: rhs == d -> keep lhs; else if commutative && lhs == d -> swap
			a3 = mem64[stack + frame.v3]            // lhs
			t1 = mem64[stack + frame.v4]            // rhs
			if t1 == a2 then
				if a3 == a2 then
					goto .nx
				end
				// unshifted = lhs (already in v3)
			else
				t1 = mem64[stack + frame.v0]
				t1 &= 4                             // commutative
				if t1 == 0 then
					goto .nx
				end
				if a3 ~= a2 then
					goto .nx
				end
				t1 = mem64[stack + frame.v4]
				if t1 == a2 then
					goto .nx
				end
				mem64[stack + frame.v3] = t1        // unshifted = old rhs
			end
			t0 += a64_enc.AO_SIZE                   // prev.o1 = s
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_REG then
				goto .nx
			end
			a2:32 = mem16[t0 + a64_enc.AO_A]
			a3 = mem64[stack + frame.v1]
			if a2 ~= a3 then
				goto .nx
			end
			a2 = mem64[t0 + a64_enc.AO_B]           // s
			if a2 >=u 31 then
				goto .nx
			end
			mem64[stack + frame.v4] = a2            // save s
			t0 += a64_enc.AO_SIZE                   // prev.o2 = #k
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_IMM then
				goto .nx
			end
			a1 = mem64[t0 + a64_enc.AO_E]
			mem64[stack + frame.v2] = a1            // expr_k
			a0 = mem64[stack + frame.prev_st]
			invoke advise.eval_pure_i64
			if r1 == 0 then
				goto .nx
			end
			t0 = mem64[stack + frame.v1]
			if t0 == a64_enc.RCLS_X then
				t1 = 64
			else
				t1 = 32
			end
			if r0 <s 1 then
				goto .nx
			end
			if r0 >=s t1 then
				goto .nx
			end
			a0 = st
			a1 = ins
			a2 = 4
			invoke grow_a64_insn
			ins = r0
			a0 = ins
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			t0 = mem64[stack + frame.v3]            // unshifted lhs
			mem64[a0 + a64_enc.AO_B] = t0
			a0 += a64_enc.AO_SIZE
			t0 = mem64[stack + frame.v4]            // s
			mem64[a0 + a64_enc.AO_B] = t0
			a0 += a64_enc.AO_SIZE
			t0 = a64_enc.AOP_MOD
			mem16[a0 + a64_enc.AO_KIND] = t0:32
			t0 = mem64[st + sapphire.SN_LINE]
			mem64[a0 + a64_enc.AO_LINE] = t0
			t0 = mem64[stack + frame.v5]            // AMOD_*
			mem16[a0 + a64_enc.AO_A] = t0:32
			t0 = mem64[stack + frame.v2]            // expr_k
			mem64[a0 + a64_enc.AO_B] = t0
			a0 = mem64[stack + frame.prev_st]
			invoke mark_deleted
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

// ============================================================================
// Phase 2 (`--opt max`) Helpers & Microarchitectural Passes
// ============================================================================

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
					movi @t0, OPT_A64_COND19_MAX_INSNS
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, t1_idx: u64, p_idx: u64, p_st: u64, tgt2_ex: u64, sym2: u64, t2_idx: u64, new_ex: u64, br_op: u64), align 16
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
			invoke is_opt_sugar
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

			// Advance past STMT_LABEL / STMT_ANCHOR at t1_idx to find first real stmt p_idx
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
			goto .nx

			.found_p:
			t0 = mem64[stack + frame.p_idx]
			if t0 == idx then
				goto .nx
			end
			a0 = mem64[stack + frame.p_st]
			t1:32 = mem32[a0 + sapphire.SN_KIND]
			if t1 ~= sapphire.STMT_INSN then
				goto .nx
			end
			t1:32 = mem16[a0 + sapphire.SN_BITS]
			if t1 ~= 64 then
				goto .nx
			end
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_META]
			t1 &= advise.CFM_UNCOND
			if t1 == 0 then
				goto .nx
			end
			a1 = mem64[t0 + advise.CF_BRTGT]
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
				goto .nx                            // self-loop trampoline
			end
			if t0 == idx then
				goto .nx                            // direct 2-cycle with idx
			end
			mem64[stack + frame.t2_idx] = t0

			// Guard 2-step trampoline cycle: skip if first insn at t2_idx jumps back to t1_idx
			t1 = mem64[stack + frame.slen]
			while t0 <s t1 do
				a0 = t0
				invoke core.stmt_ptr
				a1:32 = mem32[r0 + sapphire.SN_KIND]
				if a1 ~= 0 then
					if a1 ~= sapphire.STMT_ANCHOR then
						if a1 == sapphire.STMT_INSN then
							a1 = advise.CF_SIZE
							t0 *= a1
							t0 += cfg
							a1 = mem64[t0 + advise.CF_SUCC0]
							t1 = mem64[stack + frame.t1_idx]
							if a1 == t1 then
								a1 = mem64[t0 + advise.CF_META]
								a1 &= advise.CFM_UNCOND
								if a1 ~= 0 then
									goto .nx
								end
							end
						end
						break
					end
				end
				t0 += 1
				t1 = mem64[stack + frame.slen]
			end

			// Build safe replacement Expr*: SYM_PRIVATE_LABEL -> make_priv_sym; else require same mod+scope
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
				invoke a64_tbz_range_ok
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
			invoke is_opt_sugar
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
			invoke is_opt_sugar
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
				addr.near @a1, opt_x64_jcc_flip_tbl
				invoke a64_enc.lookup_tbl
				if r0 == 0 then
					goto .nx
				end
				addr.near @t1, opt_x64_jcc_flip_tbl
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
				invoke mark_deleted
				chg += 1
				goto .nx
			end

			// AArch64: b.<cc> (1-op), cbz/cbnz (2-op), tbz/tbnz (3-op)
			t0 = mem64[st + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .nx
			end
			a0 = mem64[t0 + a64_enc.AI_MNEM]
			addr.near @a1, opt_a64_br_flip_tbl
			invoke a64_enc.lookup_tbl
			if r0 == 0 then
				goto .nx
			end
			addr.near @t1, opt_a64_br_flip_tbl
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
				invoke a64_tbz_range_ok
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
			invoke mark_deleted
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
			invoke is_opt_sugar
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
									addr.near @a1, opt_x64_lea_fold_tbl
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
										invoke find_prev_opt_sugar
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
																					invoke mark_deleted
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
								invoke find_prev_opt_sugar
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
					invoke imm_fits_store_sz
					if r0 == 0 then
						goto .nx
					end
				else
					goto .nx
				end
				a0 = ctx
				a1 = idx
				invoke find_prev_opt_sugar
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
					invoke mark_deleted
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
					invoke mark_deleted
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
				invoke mark_deleted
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
				invoke find_prev_opt_sugar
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
					invoke mark_deleted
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
				invoke mark_deleted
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
						invoke find_prev_opt_sugar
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
						addr.near @a1, opt_x64_jcc_inv_tbl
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
						invoke is_branch_to_next
						if r0 == 0 then
							goto .s17_mov_rr
						end
						addr.near @t0, opt_x64_jcc_inv_tbl
						t1 = mem64[stack + frame.rcls]
						t0 += t1
						mem64[ins + x86_enc.XI_MNEM] = t0
						a0 = mem64[stack + frame.prev_st]
						invoke mark_deleted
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
						invoke find_prev_opt_sugar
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
							invoke mark_deleted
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
							invoke mark_deleted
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
						invoke find_prev_opt_sugar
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
								invoke mark_deleted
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
							invoke x64_mem_uses_reg
							if r0 ~= 0 then
								goto .nx
							end
							a0 = ctx
							a1 = idx
							invoke find_prev_opt_sugar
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
															invoke mark_deleted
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
								invoke x64_mem_uses_reg
								if r0 ~= 0 then
									goto .nx
								end
							elseif t1 ~= x86_enc.XOP_IMM then
								goto .nx
							end
							a0 = ctx
							a1 = mem64[stack + frame.prev_idx]
							invoke find_prev_opt_sugar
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
							invoke mark_deleted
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
						invoke x64_mem_uses_reg
						if r0 ~= 0 then
							goto .nx
						end
						// Find prev1 = `<alu> r, rhs`
						a0 = ctx
						a1 = idx
						invoke find_prev_opt_sugar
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
						addr.near @a1, opt_x64_alu_tbl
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
							invoke mark_deleted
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
							invoke imm_fits_store_sz
							if r0 == 0 then
								goto .nx
							end
						else
							goto .nx
						end
						// Find prev2 = `mov r, [mem]`
						a0 = ctx
						a1 = mem64[stack + frame.prev_idx]
						invoke find_prev_opt_sugar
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
						invoke mark_deleted
						a0 = mem64[stack + frame.prev2_st]
						invoke mark_deleted
						t0 = mem64[stack + frame.chg]
						t0 += 1
						mem64[stack + frame.chg] = t0
					end
				end
				goto .nx
			end

			// ---- Rule M2 / S11 / S10 on ALU (`add/sub/and/or/xor`) ----
			a0 = mem64[stack + frame.mn]
			addr.near @a1, opt_x64_alu_tbl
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
									invoke mark_deleted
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
									invoke find_prev_opt_sugar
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
																						invoke mark_deleted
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
				invoke find_prev_opt_sugar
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
									addr.near @a1, opt_s_shl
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
																	invoke mark_deleted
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
				invoke mark_deleted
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
				invoke find_prev_opt_sugar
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
									invoke mark_deleted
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
								addr.near @t0, opt_s_shl
								mem64[ins + x86_enc.XI_MNEM] = t0
								a1 = mem64[stack + frame.o1]
								t0 = x86_enc.XOP_IMM
								mem8[a1 + x86_enc.XO_KIND] = t0:32
								t0 = 0
								mem8[a1 + x86_enc.XO_RCLS] = t0:32
								mem8[a1 + x86_enc.XO_RNUM] = t0:32
								mem64[a1 + x86_enc.XO_BASE_CLS] = r0
								a0 = mem64[stack + frame.prev_st]
								invoke mark_deleted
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
				invoke mark_deleted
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
				invoke x64_mem_uses_reg
				if r0 ~= 0 then
					goto .nx
				end
			else
				goto .nx
			end
			a0 = ctx
			a1 = idx
			invoke find_prev_opt_sugar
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
								invoke mark_deleted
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
			invoke imm_fits_store_sz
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
			invoke mark_deleted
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
			invoke is_opt_sugar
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
					invoke find_prev_opt_sugar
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
					invoke is_branch_to_next
					if r0 == 0 then
						goto .nx
					end
					// Grow ins to 4 ops: `csel Xd, Xd, Xs, cond`
					a0 = st
					a1 = ins
					a2 = 4
					invoke grow_a64_insn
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
					invoke mark_deleted
					t0 = mem64[stack + frame.chg]
					t0 += 1
					mem64[stack + frame.chg] = t0
					goto .nx
				end

				// Rule A-addr-fold & Rule A1: `add t, base, idx|#imm; ldr|str r, [t]` -> `ldr|str r, [base, idx|#imm]`
				// and `add|sub base, base, #imm; ldr|str r, [base]` -> `ldr|str r, [base, #imm]!`
				a0 = mem64[stack + frame.mn]
				addr.near @a1, opt_a64_ldst_tbl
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
					invoke find_prev_opt_sugar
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
														invoke mark_deleted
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
																invoke mark_deleted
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
						invoke mark_deleted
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
				invoke find_prev_opt_sugar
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
				addr.near @a1, opt_a64_ldst_tbl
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
				invoke mark_deleted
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

// ============================================================================
// Fixed-Point Driver
// ============================================================================

align 4
// refine_opt_flag_liveness(arg0=AdviseCtx*) -> ret0=converged(1/0)
// Soundly refines CF_LIVE_F for portable `ret` and `call`:
// 1. Forward CFG BFS marks every statement reachable from ANY flag-preserving contract
//    (`(CT_FLAGS & CT_FLG_CLOB_FLAGS) == 0`), handling inner labels & cross-routine gotos.
// 2. Portable `ret` has in_f=0 ONLY when NOT reachable from any flag-preserving contract.
// 3. Portable `call` propagates out_f from fallthrough `idx+1` unless direct callee's contract
//    explicitly declares `CT_FLG_CLOB_FLAGS` (preserving live flags across flag-preserving calls!).
// 4. Returns 0 if the monotone fixed-point did not converge (never under-approximates!).
refine_opt_flag_liveness:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let u0 @ abi.arg1, u1 @ abi.arg2, u2 @ abi.arg3, u3 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, slen @ abi.s2, idx @ abi.s3, chg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(all_f: u64, iter: u64, out_f: u64, fpres: u64, qbuf: u64, qhead: u64, qtail: u64, st_p: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = advise.AF_ALL
			else
				t1 = advise.XF_ALL
			end
			mem64[stack + frame.all_f] = t1

			// Allocate fpres[slen] (u8, zeroed by sys.alloc) and BFS queue qbuf[slen] (u32)
			a0 = slen
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.fpres] = r0
			a0 = slen
			a0 += 1
			a0 <<= 2
			invoke sys.alloc
			mem64[stack + frame.qbuf] = r0
			t0 = 0
			mem64[stack + frame.qhead] = t0
			mem64[stack + frame.qtail] = t0

			// Seed BFS with every contract omitting CT_FLG_CLOB_FLAGS
			u2 = mem64[state + sapphire.ST_CONTRACT_LEN]
			u3 = mem64[state + sapphire.ST_CONTRACTS]
			idx = 0
			while idx <s u2 do
				t0 = idx
				t1 = sapphire.CT_SIZE
				t0 *= t1
				t0 += u3
				t1 = mem64[t0 + sapphire.CT_FLAGS]
				t1 &= sapphire.CT_FLG_CLOB_FLAGS
				if t1 == 0 then
					a1 = mem64[t0 + sapphire.CT_NAME]
					a0 = mem64[t0 + sapphire.CT_MOD]
					invoke core.find_ordinary_sym
					if r0 >=s 0 then
						t0 = mem64[ctx + advise.AC_SYM2STMT]
						t0 = mem64[t0 + r0 * 8]
						if t0 >=s 0 then
							if t0 <s slen then
								t1 = mem64[stack + frame.fpres]
								a0:32 = mem8[t1 + t0]
								if a0:32 == 0 then
									a0 = 1
									mem8[t1 + t0] = a0:32
									t1 = mem64[stack + frame.qbuf]
									a0 = mem64[stack + frame.qtail]
									mem32[t1 + a0 * 4] = t0:32
									a0 += 1
									mem64[stack + frame.qtail] = a0
								end
							end
						end
					end
					u2 = mem64[state + sapphire.ST_CONTRACT_LEN]
					u3 = mem64[state + sapphire.ST_CONTRACTS]
				end
				idx += 1
			end

			// Forward CFG BFS: mark every statement reachable from a flag-preserving contract
			t0 = mem64[stack + frame.qhead]
			t1 = mem64[stack + frame.qtail]
			while t0 <s t1 do
				a0 = mem64[stack + frame.qbuf]
				idx:32 = mem32[a0 + t0 * 4]
				t0 += 1
				mem64[stack + frame.qhead] = t0
				a1 = idx
				t0 = advise.CF_SIZE
				a1 *= t0
				a1 += cfg
				// Enqueue CF_SUCC0
				u1 = mem64[a1 + advise.CF_SUCC0]
				if u1 >=s 0 then
					if u1 <s slen then
						u2 = mem64[stack + frame.fpres]
						u3:32 = mem8[u2 + u1]
						if u3:32 == 0 then
							u3 = 1
							mem8[u2 + u1] = u3:32
							u2 = mem64[stack + frame.qbuf]
							u3 = mem64[stack + frame.qtail]
							mem32[u2 + u3 * 4] = u1:32
							u3 += 1
							mem64[stack + frame.qtail] = u3
						end
					end
				end
				// Enqueue CF_SUCC1
				u1 = mem64[a1 + advise.CF_SUCC1]
				if u1 >=s 0 then
					if u1 <s slen then
						u2 = mem64[stack + frame.fpres]
						u3:32 = mem8[u2 + u1]
						if u3:32 == 0 then
							u3 = 1
							mem8[u2 + u1] = u3:32
							u2 = mem64[stack + frame.qbuf]
							u3 = mem64[stack + frame.qtail]
							mem32[u2 + u3 * 4] = u1:32
							u3 += 1
							mem64[stack + frame.qtail] = u3
						end
					end
				end
				// Across CFM_CALL, also continue to fallthrough idx + 1
				u1 = mem64[a1 + advise.CF_META]
				u1 &= advise.CFM_CALL
				if u1 ~= 0 then
					u1 = idx
					u1 += 1
					if u1 <s slen then
						u2 = mem64[stack + frame.fpres]
						u3:32 = mem8[u2 + u1]
						if u3:32 == 0 then
							u3 = 1
							mem8[u2 + u1] = u3:32
							u2 = mem64[stack + frame.qbuf]
							u3 = mem64[stack + frame.qtail]
							mem32[u2 + u3 * 4] = u1:32
							u3 += 1
							mem64[stack + frame.qtail] = u3
						end
					end
				end
				t0 = mem64[stack + frame.qhead]
				t1 = mem64[stack + frame.qtail]
			end

			// Reset CF_LIVE_F to 0 before monotone fixed-point recomputation
			idx = 0
			while idx <s slen do
				t0 = idx
				t1 = advise.CF_SIZE
				t0 *= t1
				t0 += cfg
				t1 = 0
				mem64[t0 + advise.CF_LIVE_F] = t1
				idx += 1
			end

			// Monotone backward flag-liveness fixed point (converges in <= slen * 6 iterations;
			// returns 0 without optimizing if somehow not converged).
			t0 = 0
			mem64[stack + frame.iter] = t0
			chg = 1
			while chg ~= 0 do
				t0 = mem64[stack + frame.iter]
				t1 = slen
				t1 <<= 3
				t1 += 128
				if t0 >=s t1 then
					break
				end
				t0 += 1
				mem64[stack + frame.iter] = t0
				chg = 0
				idx = slen
				while idx ~= 0 do
					idx -= 1
					t0 = idx
					t1 = advise.CF_SIZE
					t0 *= t1
					t0 += cfg
					u1 = mem64[t0 + advise.CF_META]
					u2 = u1
					u2 &= advise.CFM_PASSTHRU
					if u2 ~= 0 then
						u2 = mem64[t0 + advise.CF_SUCC0]
						if u2 >=s 0 then
							u3 = advise.CF_SIZE
							u2 *= u3
							u2 += cfg
							u2:32 = mem32[u2 + advise.CF_LIVE_F]
						else
							u2 = mem64[stack + frame.all_f]
						end
						mem64[stack + frame.out_f] = u2
					else
						u2 = u1
						u2 &= advise.CFM_ESCAPES
						if u2 ~= 0 then
							// Portable `ret`: flags dead on entry iff NOT reachable from a flag-preserving contract
							u3 = u1
							u3 &= advise.CFM_RET
							if u3 ~= 0 then
								u2 = mem64[stack + frame.fpres]
								u2:32 = mem8[u2 + idx]
								if u2:32 == 0 then
									a0 = idx
									invoke core.stmt_ptr
									a0 := r0
									invoke is_opt_sugar
									t0 = idx
									t1 = advise.CF_SIZE
									t0 *= t1
									t0 += cfg
									if r0 ~= 0 then
										u2 = 0
										mem64[stack + frame.out_f] = u2
										goto .rf_pack
									end
								end
								u2 = mem64[stack + frame.all_f]
								mem64[stack + frame.out_f] = u2
								goto .rf_pack
							end
							// Portable `call`: propagate live_in_f from fallthrough idx+1 unless direct callee clobbers flags
							u3 = u1
							u3 &= advise.CFM_CALL
							if u3 ~= 0 then
								a0 = idx
								invoke core.stmt_ptr
								mem64[stack + frame.st_p] = r0
								a0 := r0
								invoke is_opt_sugar
								t0 = idx
								t1 = advise.CF_SIZE
								t0 *= t1
								t0 += cfg
								if r0 ~= 0 then
									// Compute out_f from fallthrough idx + 1
									u2 = idx
									u2 += 1
									if u2 <s slen then
										u3 = advise.CF_SIZE
										u2 *= u3
										u2 += cfg
										u2:32 = mem32[u2 + advise.CF_LIVE_F]
									else
										u2 = mem64[stack + frame.all_f]
									end
									mem64[stack + frame.out_f] = u2
									// If out_f != 0, check if direct callee contract kills flags (CT_FLG_CLOB_FLAGS)
									if u2 ~= 0 then
										a1 = mem64[t0 + advise.CF_BRTGT]
										if a1 ~= 0 then
											t1 = mem64[state + sapphire.ST_CT_HT]
											if t1 ~= 0 then
												a0 = mem64[stack + frame.st_p]
												invoke advise.resolve_expr_to_label_sym
												if r0 >=s 0 then
													a0 := r0
													invoke core.sym_ptr
													a1 = mem64[r0 + sapphire.SM_NAME]
													a0 = mem64[r0 + sapphire.SM_MOD]
													invoke core_abi.ct_ht_lookup
													if r0 ~= 0 then
														t1 = mem64[r0 + sapphire.CT_FLAGS]
														t1 &= sapphire.CT_FLG_CLOB_FLAGS
														if t1 ~= 0 then
															u2 = 0
														else
															u2 = mem64[stack + frame.out_f]
														end
													else
														u2 = mem64[stack + frame.out_f]
													end
												else
													u2 = mem64[stack + frame.out_f]
												end
											end
										end
										t0 = idx
										t1 = advise.CF_SIZE
										t0 *= t1
										t0 += cfg
									end
									goto .rf_pack
								end
							end
							u2 = mem64[stack + frame.all_f]
							mem64[stack + frame.out_f] = u2
						else
							// normal insn
							u2 = mem64[t0 + advise.CF_SUCC0]
							if u2 >=s 0 then
								u3 = advise.CF_SIZE
								u2 *= u3
								u2 += cfg
								u3:32 = mem32[u2 + advise.CF_LIVE_F]
								mem64[stack + frame.out_f] = u3
							else
								u3 = mem64[stack + frame.all_f]
								mem64[stack + frame.out_f] = u3
							end
							u2 = u1
							u2 &= advise.CFM_COND
							if u2 ~= 0 then
								u2 = mem64[t0 + advise.CF_SUCC1]
								if u2 >=s 0 then
									u3 = advise.CF_SIZE
									u2 *= u3
									u2 += cfg
									u3:32 = mem32[u2 + advise.CF_LIVE_F]
								else
									u3 = mem64[stack + frame.all_f]
								end
								t1 = mem64[stack + frame.out_f]
								t1 |= u3
								mem64[stack + frame.out_f] = t1
							end
							// in_f = rflags | (out_f & ~kflags)
							u2 = mem64[t0 + advise.CF_KFLAGS]
							u2 = ~u2
							u3 = mem64[stack + frame.out_f]
							u2 &= u3
							u3 = mem64[t0 + advise.CF_RFLAGS]
							u2 |= u3
						end
					end
					.rf_pack:
					t1 = mem64[stack + frame.out_f]
					t1 <<= 32
					u2 |= t1
					t1 = mem64[t0 + advise.CF_LIVE_F]
					if t1 ~= u2 then
						mem64[t0 + advise.CF_LIVE_F] = u2
						chg = 1
					end
				end
			end
			if chg == 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

align 4
// refine_opt_reg_liveness(arg0=AdviseCtx*) -> ret0=converged(1/0)
// Soundly refines CF_LIVE_R for portable `ret` and direct contracted `call`:
// 1. Forward CFG BFS from every contracted routine unions `CT_OUT_MASK | base_ret_mask`
//    into `rret[s]`; forward BFS from every uncontracted top-level label sets `rret[s] = all_r`.
// 2. Portable `ret` has `in_r = rret[idx]` (100% sound across shared rets & uncontracted code).
// 3. Portable direct `call foo` (contracted) has `in_r = foo.CT_IN_MASK | sp_bit | (out_r(idx+1) & ~foo.CT_OUT_MASK)`.
// 4. Returns 0 if monotone fixed-point did not converge (never under-approximates!).
refine_opt_reg_liveness:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let u0 @ abi.arg1, u1 @ abi.arg2, u2 @ abi.arg3, u3 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, slen @ abi.s2, idx @ abi.s3, chg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(all_r: u64, base_ret: u64, sp_bit: u64, rret: u64, qbuf: u64, qhead: u64, qtail: u64, iter: u64, out_r: u64, st_p: u64, seed_m: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if t0 == 0 then
				r0 = 1
				goto .ret                           // no contracts: keep build_cfg conservative CF_LIVE_R
			end

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				movi @t1, advise.AREG_ALL
				mem64[stack + frame.all_r] = t1
				movi @t1, 0xFFFC0000                // x18..x30, sp
				mem64[stack + frame.base_ret] = t1
				movi @t1, 0x80000000                // bit 31 = sp
				mem64[stack + frame.sp_bit] = t1
			else
				t1 = advise.XREG_ALL
				mem64[stack + frame.all_r] = t1
				a0 = mem64[state + sapphire.ST_ABI]
				if a0 == 0 then
					a0 = sapphire.ABI_SYSV_X64
				end
				invoke sapphire.abi_profile
				t1 = mem64[r0 + sapphire.AP_SAVED_GP]
				t1 |= 16                            // include the stack pointer
				mem64[stack + frame.base_ret] = t1
				t1 = 16                             // bit 4 = rsp
				mem64[stack + frame.sp_bit] = t1
			end

			// Also union any active ST_PINS physical register bits into base_ret
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 ~= 0 then
				a0 = mem64[state + sapphire.ST_PIN_LEN]
				a1 = mem64[state + sapphire.ST_PINS]
				if a1 ~= 0 then
					t0 -= 1
					t0 <<= 3                        // (abi - 1) * 8
					t0 += core_abi.PIN_REGS
					idx = 0
					while idx <s a0 do
						u1 = core_abi.PIN_SIZE
						u1 *= idx
						u1 += a1
						u1 = mem64[u1 + t0]
						if u1 >=s 0 then
							if u1 <u 32 then
								addr.near @u2, advise.d_bit32_tbl
								u2:32 = mem32[u2 + u1 * 4]
								u3 = mem64[stack + frame.base_ret]
								u3 |= u2
								mem64[stack + frame.base_ret] = u3
							end
						end
						idx += 1
					end
				end
			end

			// Allocate rret[slen] (u32, zeroed) & BFS queue qbuf[slen] (u32)
			a0 = slen
			a0 += 1
			a0 <<= 2
			invoke sys.alloc
			mem64[stack + frame.rret] = r0
			a0 = slen
			a0 += 1
			a0 <<= 2
			invoke sys.alloc
			mem64[stack + frame.qbuf] = r0

			// Phase A: For every top-level SYM_LABEL, seed its reachable CFG with:
			//   contracted -> base_ret | ct.CT_OUT_MASK ; uncontracted -> all_r
			idx = 0
			while idx <s slen do
				a0 = idx
				invoke core.stmt_ptr
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 == 0 then
					a0 = mem64[r0 + sapphire.SN_ARG1]
					if a0 >=s 0 then
						invoke core.sym_ptr
						t0 = mem64[r0 + sapphire.SM_KIND]
						if t0 == 0 then
							// Top-level SYM_LABEL
							t0 = mem64[state + sapphire.ST_CT_HT]
							if t0 ~= 0 then
								a1 = mem64[r0 + sapphire.SM_NAME]
								a0 = mem64[r0 + sapphire.SM_MOD]
								invoke core_abi.ct_ht_lookup
							else
								r0 = 0
							end
							if r0 ~= 0 then
								t0 = mem64[r0 + sapphire.CT_OUT_MASK]
								t1 = mem64[stack + frame.base_ret]
								t0 |= t1
							else
								t0 = mem64[stack + frame.all_r]
							end
							mem64[stack + frame.seed_m] = t0
							// Check if rret[idx] already contains seed_m
							t1 = mem64[stack + frame.rret]
							a0:32 = mem32[t1 + idx * 4]
							a1 = a0
							a1 |= t0
							if a1 ~= a0 then
								mem32[t1 + idx * 4] = a1:32
								t0 = 0
								mem64[stack + frame.qhead] = t0
								t1 = mem64[stack + frame.qbuf]
								mem32[t1] = idx:32
								t0 = 1
								mem64[stack + frame.qtail] = t0
								// BFS propagate seed_m forward across CFG
								t0 = mem64[stack + frame.qhead]
								t1 = mem64[stack + frame.qtail]
								while t0 <s t1 do
									a0 = mem64[stack + frame.qbuf]
									u0:32 = mem32[a0 + t0 * 4]
									t0 += 1
									mem64[stack + frame.qhead] = t0
									a0 = u0
									t0 = advise.CF_SIZE
									a0 *= t0
									a0 += cfg
									// Enqueue CF_SUCC0
									u1 = mem64[a0 + advise.CF_SUCC0]
									if u1 >=s 0 then
										if u1 <s slen then
											u2 = mem64[stack + frame.rret]
											u3:32 = mem32[u2 + u1 * 4]
											t1 = mem64[stack + frame.seed_m]
											t1 |= u3
											if t1 ~= u3 then
												mem32[u2 + u1 * 4] = t1:32
												u2 = mem64[stack + frame.qbuf]
												u3 = mem64[stack + frame.qtail]
												mem32[u2 + u3 * 4] = u1:32
												u3 += 1
												mem64[stack + frame.qtail] = u3
											end
										end
									end
									// Enqueue CF_SUCC1
									u1 = mem64[a0 + advise.CF_SUCC1]
									if u1 >=s 0 then
										if u1 <s slen then
											u2 = mem64[stack + frame.rret]
											u3:32 = mem32[u2 + u1 * 4]
											t1 = mem64[stack + frame.seed_m]
											t1 |= u3
											if t1 ~= u3 then
												mem32[u2 + u1 * 4] = t1:32
												u2 = mem64[stack + frame.qbuf]
												u3 = mem64[stack + frame.qtail]
												mem32[u2 + u3 * 4] = u1:32
												u3 += 1
												mem64[stack + frame.qtail] = u3
											end
										end
									end
									// Across CFM_CALL, continue to fallthrough u0 + 1
									u1 = mem64[a0 + advise.CF_META]
									u1 &= advise.CFM_CALL
									if u1 ~= 0 then
										u1 = u0
										u1 += 1
										if u1 <s slen then
											u2 = mem64[stack + frame.rret]
											u3:32 = mem32[u2 + u1 * 4]
											t1 = mem64[stack + frame.seed_m]
											t1 |= u3
											if t1 ~= u3 then
												mem32[u2 + u1 * 4] = t1:32
												u2 = mem64[stack + frame.qbuf]
												u3 = mem64[stack + frame.qtail]
												mem32[u2 + u3 * 4] = u1:32
												u3 += 1
												mem64[stack + frame.qtail] = u3
											end
										end
									end
									t0 = mem64[stack + frame.qhead]
									t1 = mem64[stack + frame.qtail]
								end
							end
						end
					end
				end
				idx += 1
			end

			// Reset CF_LIVE_R to 0 before monotone backward fixed-point
			idx = 0
			while idx <s slen do
				t0 = idx
				t1 = advise.CF_SIZE
				t0 *= t1
				t0 += cfg
				t1 = 0
				mem64[t0 + advise.CF_LIVE_R] = t1
				idx += 1
			end

			// Phase B: Monotone backward GP register liveness fixed-point
			t0 = 0
			mem64[stack + frame.iter] = t0
			chg = 1
			while chg ~= 0 do
				t0 = mem64[stack + frame.iter]
				t1 = slen
				t1 <<= 4
				t1 += 128
				if t0 >=s t1 then
					break
				end
				t0 += 1
				mem64[stack + frame.iter] = t0
				chg = 0
				idx = slen
				while idx ~= 0 do
					idx -= 1
					t0 = idx
					t1 = advise.CF_SIZE
					t0 *= t1
					t0 += cfg
					u1 = mem64[t0 + advise.CF_META]
					u2 = u1
					u2 &= advise.CFM_PASSTHRU
					if u2 ~= 0 then
						u2 = mem64[t0 + advise.CF_SUCC0]
						if u2 >=s 0 then
							u3 = advise.CF_SIZE
							u2 *= u3
							u2 += cfg
							u2:32 = mem32[u2 + advise.CF_LIVE_R]
						else
							u2 = mem64[stack + frame.all_r]
						end
						mem64[stack + frame.out_r] = u2
					else
						u2 = u1
						u2 &= advise.CFM_ESCAPES
						if u2 ~= 0 then
							// Portable `ret`: exact union of enclosing contracts' CT_OUT_MASK | base_ret
							u3 = u1
							u3 &= advise.CFM_RET
							if u3 ~= 0 then
								a0 = idx
								invoke core.stmt_ptr
								a0 := r0
								invoke is_opt_sugar
								t0 = idx
								t1 = advise.CF_SIZE
								t0 *= t1
								t0 += cfg
								if r0 ~= 0 then
									u2 = mem64[stack + frame.rret]
									u2:32 = mem32[u2 + idx * 4]
									if u2:32 == 0 then
										u2 = mem64[stack + frame.all_r]
									end
									mem64[stack + frame.out_r] = u2
									goto .rr_pack
								end
								u2 = mem64[stack + frame.all_r]
								mem64[stack + frame.out_r] = u2
								goto .rr_pack
							end
							// Portable direct `call foo` (contracted): in_r = in_mask | sp | (out_r(idx+1) & ~out_mask)
							u3 = u1
							u3 &= advise.CFM_CALL
							if u3 ~= 0 then
								a0 = idx
								invoke core.stmt_ptr
								mem64[stack + frame.st_p] = r0
								a0 := r0
								invoke is_opt_sugar
								t0 = idx
								t1 = advise.CF_SIZE
								t0 *= t1
								t0 += cfg
								if r0 ~= 0 then
									a1 = mem64[t0 + advise.CF_BRTGT]
									if a1 ~= 0 then
										t1 = mem64[state + sapphire.ST_CT_HT]
										if t1 ~= 0 then
											a0 = mem64[stack + frame.st_p]
											invoke advise.resolve_expr_to_label_sym
											if r0 >=s 0 then
												a0 := r0
												invoke core.sym_ptr
												a1 = mem64[r0 + sapphire.SM_NAME]
												a0 = mem64[r0 + sapphire.SM_MOD]
												invoke core_abi.ct_ht_lookup
												if r0 ~= 0 then
													mem64[stack + frame.seed_m] = r0 // ContractDecl*
													// Compute out_r from fallthrough idx + 1
													u2 = idx
													u2 += 1
													if u2 <s slen then
														u3 = advise.CF_SIZE
														u2 *= u3
														u2 += cfg
														u2:32 = mem32[u2 + advise.CF_LIVE_R]
													else
														u2 = mem64[stack + frame.all_r]
													end
													mem64[stack + frame.out_r] = u2
													a0 = mem64[stack + frame.seed_m]
													t1 = mem64[a0 + sapphire.CT_OUT_MASK]
													t1 = ~t1
													u2 &= t1
													t1 = mem64[a0 + sapphire.CT_IN_MASK]
													u2 |= t1
													t1 = mem64[stack + frame.sp_bit]
													u2 |= t1
													t0 = idx
													t1 = advise.CF_SIZE
													t0 *= t1
													t0 += cfg
													goto .rr_pack
												end
											end
										end
									end
									t0 = idx
									t1 = advise.CF_SIZE
									t0 *= t1
									t0 += cfg
								end
							end
							u2 = mem64[stack + frame.all_r]
							mem64[stack + frame.out_r] = u2
						else
							// normal insn
							u2 = mem64[t0 + advise.CF_SUCC0]
							if u2 >=s 0 then
								u3 = advise.CF_SIZE
								u2 *= u3
								u2 += cfg
								u3:32 = mem32[u2 + advise.CF_LIVE_R]
								mem64[stack + frame.out_r] = u3
							else
								u3 = mem64[stack + frame.all_r]
								mem64[stack + frame.out_r] = u3
							end
							u2 = u1
							u2 &= advise.CFM_COND
							if u2 ~= 0 then
								u2 = mem64[t0 + advise.CF_SUCC1]
								if u2 >=s 0 then
									u3 = advise.CF_SIZE
									u2 *= u3
									u2 += cfg
									u3:32 = mem32[u2 + advise.CF_LIVE_R]
								else
									u3 = mem64[stack + frame.all_r]
								end
								t1 = mem64[stack + frame.out_r]
								t1 |= u3
								mem64[stack + frame.out_r] = t1
							end
							// in_r = rregs | (out_r & ~wregs)
							u2 = mem64[t0 + advise.CF_WREGS]
							u2 = ~u2
							u3 = mem64[stack + frame.out_r]
							u2 &= u3
							u3 = mem64[t0 + advise.CF_RREGS]
							u2 |= u3
						end
					end
					.rr_pack:
					t1 = mem64[stack + frame.out_r]
					t1 <<= 32
					u2 |= t1
					t1 = mem64[t0 + advise.CF_LIVE_R]
					if t1 ~= u2 then
						mem64[t0 + advise.CF_LIVE_R] = u2
						chg = 1
					end
				end
			end
			if chg == 0 then
				r0 = 1
			else
				r0 = 0
			end
			.ret:
		end
		ret
	end

align 4
// _x64_insn_chk_lowreg(arg0=X86Insn*, arg1=src_r[10|11]) -> ret0=flags (bit0=safe, bit1=saves_rex, bit2=uses_gp8)
_x64_insn_chk_lowreg:
	do
		let ins @ abi.arg0, src_r @ abi.arg1
		let nops @ abi.arg2, op @ abi.arg3, flg @ abi.arg4, tmp @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		// flg bits: bit0=touches_src, bit1=has_64, bit2=has_other_hi, bit3=uses_gp8
		flg = 0
		nops:32 = mem8[ins + x86_enc.XI_NOPS]
		op = ins
		op += x86_enc.XI_OPS
		while nops >s 0 do
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t1 = smem8[op + x86_enc.XO_RCLS]
				if t1 == x86_enc.XR_GP8H then
					r0 = 0
					ret
				end
				tmp:32 = mem8[op + x86_enc.XO_RNUM]
				if t1 == x86_enc.XR_GP64 then
					flg |= 2
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 == x86_enc.XR_GP32 then
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 == x86_enc.XR_GP16 then
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 == x86_enc.XR_GP8 then
					if tmp == src_r then
						flg |= 1                // touches_src
						flg |= 8                // uses_gp8
					elseif tmp >=u 8 then
						flg |= 4
					elseif tmp >=u 4 then
						flg |= 4                // spl/bpl/sil/dil require REX anyway
					end
				else
					// Non-GP reg (XMM/YMM/ZMM/etc.)
					if tmp >=u 8 then
						flg |= 4
					end
				end
			elseif t0 == x86_enc.XOP_MEM then
				t1 = mem64[op + x86_enc.XO_BASE_CLS]
				if t1 ~= 0 then
					if t1 ~= x86_enc.XR_RIP then
						tmp = mem64[op + x86_enc.XO_BASE_NUM]
						if tmp == src_r then
							flg |= 1
						elseif tmp >=u 8 then
							flg |= 4
						end
					end
				end
				t1:32 = mem8[op + x86_enc.XO_IDX_CLS]
				if t1 == x86_enc.XR_GP64 then
					goto .chk_idx_gp
				elseif t1 == x86_enc.XR_GP32 then
					.chk_idx_gp:
					tmp:32 = mem8[op + x86_enc.XO_IDX_NUM]
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 ~= 0 then
					// VSIB vector index (xmm/ymm/zmm): never treat as GP, mark hi if >= 8
					tmp:32 = mem8[op + x86_enc.XO_IDX_NUM]
					if tmp >=u 8 then
						flg |= 4
					end
				end
			end
			op += x86_enc.XO_SIZE
			nops -= 1
		end
		r0 = 1                                  // safe
		t0 = flg
		t0 &= 7                                 // touches_src(1) & !has_64(2) & !has_other_hi(4)
		if t0 == 1 then
			r0 |= 2                             // saves_rex
		end
		t0 = flg
		t0 &= 8
		if t0 ~= 0 then
			r0 |= 4                             // uses_gp8
		end
		ret
	end

align 4
// _x64_insn_rename_reg(arg0=X86Insn*, arg1=src_r, arg2=dst_r)
_x64_insn_rename_reg:
	do
		let ins @ abi.arg0, src_r @ abi.arg1, dst_r @ abi.arg2
		let nops @ abi.arg3, op @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		nops:32 = mem8[ins + x86_enc.XI_NOPS]
		op = ins
		op += x86_enc.XI_OPS
		while nops >s 0 do
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t1 = smem8[op + x86_enc.XO_RCLS]
				if t1 >=u x86_enc.XR_GP8 then
					if t1 <=u x86_enc.XR_GP64 then
						if t1 ~= x86_enc.XR_GP8H then
							t0:32 = mem8[op + x86_enc.XO_RNUM]
							if t0 == src_r then
								mem8[op + x86_enc.XO_RNUM] = dst_r:32
							end
						end
					end
				end
			elseif t0 == x86_enc.XOP_MEM then
				t1 = mem64[op + x86_enc.XO_BASE_CLS]
				if t1 ~= 0 then
					if t1 ~= x86_enc.XR_RIP then
						t0 = mem64[op + x86_enc.XO_BASE_NUM]
						if t0 == src_r then
							mem64[op + x86_enc.XO_BASE_NUM] = dst_r
						end
					end
				end
				t1:32 = mem8[op + x86_enc.XO_IDX_CLS]
				if t1 == x86_enc.XR_GP64 then
					goto .rn_idx_gp
				elseif t1 == x86_enc.XR_GP32 then
					.rn_idx_gp:
					t0:32 = mem8[op + x86_enc.XO_IDX_NUM]
					if t0 == src_r then
						mem8[op + x86_enc.XO_IDX_NUM] = dst_r:32
					end
				end
			end
			op += x86_enc.XO_SIZE
			nops -= 1
		end
		ret
	end

align 4
// opt_x64_lowreg_pass(arg0=AdviseCtx*) -> ret0=changes
// Contract-preserving intra-block renaming of short-lived r10/r11 -> low volatile regs (eax/ecx/edx[/esi/edi])
// whenever >= 1 instruction strictly drops a pure r8..r15 REX prefix (0x41..0x47).
opt_x64_lowreg_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, slen @ abi.s2, idx @ abi.s3, k @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(abi_vol: u64, allow_arr: u64, seen_arr: u64, qbuf: u64, qh: u64, qt: u64, ct_allow: u64, chg: u64, src_r: u64, src_bit: u64, cand_r: u64, cand_bit: u64, used_m: u64, win_allow: u64, win_flg: u64, bb_end: u64, bb_wr: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			t0 = 0
			mem64[stack + frame.chg] = t0
			if slen <=s 0 then
				goto .done
			end

			// Only the low eight encodings are candidates for this pass.
			a0 = mem64[state + sapphire.ST_ABI]
			if a0 == 0 then
				t1 = 7
			else
				invoke sapphire.abi_profile
				t1 = mem64[r0 + sapphire.AP_VOLATILE_GP]
				t1 &= 255
			end
			mem64[stack + frame.abi_vol] = t1

			// Allocate allow_arr[slen] (init 0xFF), seen_arr[slen] (init 0), qbuf[slen]
			a0 = slen
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.allow_arr] = r0
			idx = 0
			t1 = 0xFF
			while idx <s slen do
				mem8[r0 + idx] = t1:32
				idx += 1
			end
			a0 = slen
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.seen_arr] = r0
			a0 = slen
			a0 += 1
			a0 <<= 2
			invoke sys.alloc
			mem64[stack + frame.qbuf] = r0

			// Phase 1: Intersect (CT_CLOB_MASK | CT_OUT_MASK) & abi_vol across every reaching contract via forward BFS
			idx = 0
			.ct_lp:
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if idx >=s t0 then
				goto .ct_done
			end
			t0 = idx
			t1 = sapphire.CT_SIZE
			t0 *= t1
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			t1 = mem64[t0 + sapphire.CT_CLOB_MASK]
			a2 = mem64[t0 + sapphire.CT_OUT_MASK]
			t1 |= a2
			a2 = mem64[stack + frame.abi_vol]
			t1 &= a2
			mem64[stack + frame.ct_allow] = t1
			a1 = mem64[t0 + sapphire.CT_NAME]
			a0 = mem64[t0 + sapphire.CT_MOD]
			invoke core.find_ordinary_sym
			if r0 >=s 0 then
				t0 = mem64[ctx + advise.AC_SYM2STMT]
				t0 = mem64[t0 + r0 * 8]
				if t0 >=s 0 then
					if t0 <s slen then
						a0 = mem64[stack + frame.allow_arr]
						a1 = mem64[stack + frame.seen_arr]
						t1:32 = mem8[a0 + t0]
						a2 = mem64[stack + frame.ct_allow]
						a3 = t1
						a3 &= a2
						a2:32 = mem8[a1 + t0]
						if a2:32 == 0 then
							goto .ct_seed
						end
						if a3 ~= t1 then
							.ct_seed:
							mem8[a0 + t0] = a3:32
							t1 = 1
							mem8[a1 + t0] = t1:32
							a2 = mem64[stack + frame.qbuf]
							mem32[a2] = t0:32
							t0 = 0
							mem64[stack + frame.qh] = t0
							t0 = 1
							mem64[stack + frame.qt] = t0
							.bfs_lp:
							t0 = mem64[stack + frame.qh]
							t1 = mem64[stack + frame.qt]
							if t0 >=s t1 then
								goto .ct_nx
							end
							a2 = mem64[stack + frame.qbuf]
							k:32 = mem32[a2 + t0 * 4]
							t0 += 1
							mem64[stack + frame.qh] = t0
							a0 = k
							t0 = advise.CF_SIZE
							a0 *= t0
							a0 += cfg
							// Enqueue SUCC0 and SUCC1
							t0 = mem64[a0 + advise.CF_SUCC0]
							if t0 >=s 0 then
								if t0 <s slen then
									a1 = mem64[stack + frame.allow_arr]
									a2 = mem64[stack + frame.seen_arr]
									t1:32 = mem8[a1 + t0]
									a3 = mem64[stack + frame.ct_allow]
									a3 &= t1
									r0:32 = mem8[a2 + t0]
									if r0:32 == 0 then
										goto .enq0
									end
									if a3 ~= t1 then
										.enq0:
										mem8[a1 + t0] = a3:32
										t1 = 1
										mem8[a2 + t0] = t1:32
										a1 = mem64[stack + frame.qbuf]
										a2 = mem64[stack + frame.qt]
										mem32[a1 + a2 * 4] = t0:32
										a2 += 1
										mem64[stack + frame.qt] = a2
									end
								end
							end
							a0 = k
							t0 = advise.CF_SIZE
							a0 *= t0
							a0 += cfg
							t0 = mem64[a0 + advise.CF_SUCC1]
							if t0 >=s 0 then
								if t0 <s slen then
									a1 = mem64[stack + frame.allow_arr]
									a2 = mem64[stack + frame.seen_arr]
									t1:32 = mem8[a1 + t0]
									a3 = mem64[stack + frame.ct_allow]
									a3 &= t1
									r0:32 = mem8[a2 + t0]
									if r0:32 == 0 then
										goto .enq1
									end
									if a3 ~= t1 then
										.enq1:
										mem8[a1 + t0] = a3:32
										t1 = 1
										mem8[a2 + t0] = t1:32
										a1 = mem64[stack + frame.qbuf]
										a2 = mem64[stack + frame.qt]
										mem32[a1 + a2 * 4] = t0:32
										a2 += 1
										mem64[stack + frame.qt] = a2
									end
								end
							end
							// Also follow fallthrough across CFM_CALL and non-RET escapes (build_cfg sets SUCC0=-1 on calls)
							a0 = k
							t0 = advise.CF_SIZE
							a0 *= t0
							a0 += cfg
							t1 = mem64[a0 + advise.CF_META]
							t0 = t1
							t0 &= advise.CFM_CALL
							if t0 ~= 0 then
								goto .enq_fall
							end
							t0 = t1
							t0 &= advise.CFM_ESCAPES
							if t0 ~= 0 then
								t0 = t1
								t0 &= advise.CFM_RET
								if t0 == 0 then
									.enq_fall:
									t0 = k
									t0 += 1
									if t0 <s slen then
										a1 = mem64[stack + frame.allow_arr]
										a2 = mem64[stack + frame.seen_arr]
										t1:32 = mem8[a1 + t0]
										a3 = mem64[stack + frame.ct_allow]
										a3 &= t1
										r0:32 = mem8[a2 + t0]
										if r0:32 == 0 then
											goto .enq2
										end
										if a3 ~= t1 then
											.enq2:
											mem8[a1 + t0] = a3:32
											t1 = 1
											mem8[a2 + t0] = t1:32
											a1 = mem64[stack + frame.qbuf]
											a2 = mem64[stack + frame.qt]
											mem32[a1 + a2 * 4] = t0:32
											a2 += 1
											mem64[stack + frame.qt] = a2
										end
									end
								end
							end
							goto .bfs_lp
						end
					end
				end
			end
			.ct_nx:
			idx += 1
			goto .ct_lp
			.ct_done:

			// Phase 2: Disallow renaming in uncontracted statements (seen_arr == 0) so we NEVER invent clobbers
			a2 = mem64[stack + frame.seen_arr]
			a3 = mem64[stack + frame.allow_arr]
			idx = 0
			t0 = 0
			while idx <s slen do
				t1:32 = mem8[a2 + idx]
				if t1:32 == 0 then
					mem8[a3 + idx] = t0:32
				end
				idx += 1
			end

			// Phase 3: Scan for intra-block r10/r11 def->last-use windows where renaming to a dead low reg drops >= 1 REX byte
			idx = 0
			.scan_lp:
			if idx >=s slen then
				goto .done
			end
			a0 = idx
			invoke core.stmt_ptr
			a0 := r0
			invoke is_opt_sugar
			if r0 == 0 then
				goto .scan_nx
			end
			a0 = idx
			t0 = advise.CF_SIZE
			a0 *= t0
			a0 += cfg
			t0 = mem64[a0 + advise.CF_META]
			t0 &= advise.CFM_ESCAPES | advise.CFM_UNCOND | advise.CFM_COND | advise.CFM_CALL | advise.CFM_RET
			if t0 ~= 0 then
				goto .scan_nx
			end
			t0 = mem64[a0 + advise.CF_WREGS]
			t1 = mem64[a0 + advise.CF_RREGS]
			// Check pure def of r10 (0x400), r11 (0x800), r8 (0x100), or r9 (0x200) without reading it
			t1 = ~t1
			a1 = t0
			a1 &= t1
			t0 = a1
			t0 &= 0x400
			if t0 ~= 0 then
				t0 = 10
				t1 = 0x400
			else
				t0 = a1
				t0 &= 0x800
				if t0 ~= 0 then
					t0 = 11
					t1 = 0x800
				else
					t0 = a1
					t0 &= 0x100
					if t0 ~= 0 then
						t0 = 8
						t1 = 0x100
					else
						t0 = a1
						t0 &= 0x200
						if t0 == 0 then
							goto .scan_nx
						end
						t0 = 9
						t1 = 0x200
					end
				end
			end
			mem64[stack + frame.src_r] = t0
			mem64[stack + frame.src_bit] = t1

			// Scan window [idx .. k] until src_r dies in live_out(k)
			t0 = 0
			mem64[stack + frame.used_m] = t0
			mem64[stack + frame.win_flg] = t0
			t0 = 0xFF
			mem64[stack + frame.win_allow] = t0
			k = idx
			.win_lp:
			if k >=s slen then
				goto .scan_nx
			end
			t0 = k
			t0 -= idx
			if t0 >s 32 then
				goto .scan_nx
			end
			if k >s idx then
				a0 = k
				t0 = advise.CF_SIZE
				a0 *= t0
				a0 += cfg
				t0 = mem64[a0 + advise.CF_INBR]
				if t0 ~= 0 then
					goto .scan_nx
				end
			end
			a0 = k
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_ANCHOR then
				k += 1
				goto .win_lp
			end
			a0 := r0
			invoke is_opt_sugar
			if r0 == 0 then
				goto .scan_nx
			end
			a0 = k
			t0 = advise.CF_SIZE
			a0 *= t0
			a0 += cfg
			t0 = mem64[a0 + advise.CF_META]
			t0 &= advise.CFM_ESCAPES | advise.CFM_UNCOND | advise.CFM_COND | advise.CFM_CALL | advise.CFM_RET
			if t0 ~= 0 then
				goto .scan_nx
			end
			// Intersect allowed mask at k
			a1 = mem64[stack + frame.allow_arr]
			t0:32 = mem8[a1 + k]
			t1 = mem64[stack + frame.win_allow]
			t1 &= t0
			mem64[stack + frame.win_allow] = t1
			if t1 == 0 then
				goto .scan_nx
			end
			// Accumulate read|write regs in window (including implicit uses like rcx/rax/rdx)
			t0 = mem64[a0 + advise.CF_RREGS]
			t1 = mem64[a0 + advise.CF_WREGS]
			t0 |= t1
			t1 = mem64[stack + frame.used_m]
			t1 |= t0
			mem64[stack + frame.used_m] = t1

			// Inspect X86Insn for safety, REX savings, and GP8 usage
			a0 = k
			invoke core.stmt_ptr
			a0 = mem64[r0 + sapphire.SN_ARG1]
			if a0 == 0 then
				goto .scan_nx
			end
			t0:32 = mem8[a0 + x86_enc.XI_LOCK]
			t1:32 = mem8[a0 + x86_enc.XI_REP]
			t0 |= t1
			if t0 ~= 0 then
				goto .scan_nx
			end
			a1 = mem64[stack + frame.src_r]
			invoke _x64_insn_chk_lowreg
			if r0 == 0 then
				goto .scan_nx
			end
			// Never start a window at a partial 8-bit write (belt-and-suspenders guard)
			if k == idx then
				t0 = r0
				t0 &= 4
				if t0 ~= 0 then
					goto .scan_nx
				end
			end
			t0 = mem64[stack + frame.win_flg]
			t0 |= r0
			mem64[stack + frame.win_flg] = t0

			// Check if src_r is dead after k
			a0 = k
			t0 = advise.CF_SIZE
			a0 *= t0
			a0 += cfg
			t0 = mem64[a0 + advise.CF_LIVE_R]
			t0 >>= 32
			t1 = mem64[stack + frame.src_bit]
			t0 &= t1
			if t0 ~= 0 then
				k += 1
				goto .win_lp
			end

			// End of live range [idx .. k]: require >= 1 REX-saving instruction
			t0 = mem64[stack + frame.win_flg]
			t1 = t0
			t1 &= 2
			if t1 == 0 then
				goto .scan_nx
			end
			// Compute available candidate low regs: win_allow & ~live_in(idx) & ~used_m & ~live_out(k)
			a0 = idx
			t1 = advise.CF_SIZE
			a0 *= t1
			a0 += cfg
			a1 = mem64[a0 + advise.CF_LIVE_R]
			a1 &= 0xFFFF                        // live_in(idx)
			a0 = k
			a0 *= t1
			a0 += cfg
			a2 = mem64[a0 + advise.CF_LIVE_R]
			a2 >>= 32                           // live_out(k)
			a1 |= a2
			a2 = mem64[stack + frame.used_m]
			a1 |= a2
			a1 = ~a1
			a3 = mem64[stack + frame.win_allow]
			a3 &= a1
			// If any instruction uses src_r as GP8, disallow rsi(6)/rdi(7) (sil/dil still need REX!)
			t0 &= 4
			if t0 ~= 0 then
				a3 &= 0x07
			end
			if a3 == 0 then
				goto .scan_nx
			end
			// Pick first available candidate in priority order: rax(0), rcx(1), rdx(2), rsi(6), rdi(7)
			t0 = a3
			t0 &= 1
			if t0 ~= 0 then
				t0 = 0
				t1 = 1
			else
				t0 = a3
				t0 &= 2
				if t0 ~= 0 then
					t0 = 1
					t1 = 2
				else
					t0 = a3
					t0 &= 4
					if t0 ~= 0 then
						t0 = 2
						t1 = 4
					else
						t0 = a3
						t0 &= 64
						if t0 ~= 0 then
							t0 = 6
							t1 = 64
						else
							t0 = 7
							t1 = 128
						end
					end
				end
			end
			mem64[stack + frame.cand_r] = t0
			mem64[stack + frame.cand_bit] = t1

			// Rewrite every instruction in [idx .. k] and update CFG reg masks so overlapping r10/r11 windows stay exact!
			mem64[stack + frame.bb_end] = idx
			.rw_lp:
			a3 = mem64[stack + frame.bb_end]
			if a3 >s k then
				goto .rw_done
			end
			a0 = a3
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_INSN then
				a0 = mem64[r0 + sapphire.SN_ARG1]
				a1 = mem64[stack + frame.src_r]
				a2 = mem64[stack + frame.cand_r]
				invoke _x64_insn_rename_reg
				// Update CF_RREGS, CF_WREGS, CF_LIVE_R for statement bb_end
				a0 = mem64[stack + frame.bb_end]
				t0 = advise.CF_SIZE
				a0 *= t0
				a0 += cfg
				a1 = mem64[stack + frame.src_bit]
				a2 = mem64[stack + frame.cand_bit]
				t0 = mem64[a0 + advise.CF_RREGS]
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
					mem64[a0 + advise.CF_RREGS] = t0
				end
				t0 = mem64[a0 + advise.CF_WREGS]
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
					mem64[a0 + advise.CF_WREGS] = t0
				end
				// Update lo32 (live_in) and hi32 (live_out) of CF_LIVE_R
				t0 = mem64[a0 + advise.CF_LIVE_R]
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
				end
				a1 <<= 32
				a2 <<= 32
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
				end
				mem64[a0 + advise.CF_LIVE_R] = t0
			end
			t0 = mem64[stack + frame.bb_end]
			t0 += 1
			mem64[stack + frame.bb_end] = t0
			goto .rw_lp
			.rw_done:
			t0 = mem64[stack + frame.chg]
			t0 += 1
			mem64[stack + frame.chg] = t0

			.scan_nx:
			idx += 1
			goto .scan_lp

			.done:
			r0 = mem64[stack + frame.chg]
		end
		ret
	end

// ============================================================================
// Cross-Module Tiny Leaf Function Inlining (<= OPT_TINY_INLINE_MAX_INSNS, --opt max)
// ============================================================================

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
			t0 = mem64[st + sapphire.SN_FRAME_ID]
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
			addr.near @a1, opt_tiny_x64_ban_tbl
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
			addr.near @a1, opt_s_loop
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_push
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_pop
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_sys
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_int
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_iret
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_ud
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
			addr.near @a1, opt_tiny_a64_ban_tbl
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
			addr.near @a1, opt_s_dcps
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_eret
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_pac
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_aut
			invoke _opt_str_starts
			if r0 ~= 0 then
				goto .no
			end
			a0 = mn
			addr.near @a1, opt_s_xpac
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
					addr.near @a1, opt_tiny_a64_lit_tbl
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
			invoke is_opt_sugar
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
				t0 = mem64[st + sapphire.SN_FRAME_ID]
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

				if cnt >=s OPT_TINY_INLINE_MAX_INSNS then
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
// O(N) two-pass rebuild of ST_STMTS (or active object-mode RG_STMTS) with metadata remapping.
inline_tiny_callees:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, old_stmts @ abi.s1, old_len @ abi.s2, idx @ abi.s3, dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2n: u64, call_lbl: u64, new_buf: u64, new_len: u64, new_capacity: u64, inlined: u64, reg_ptr: u64, src_st: u64, dst_st: u64, call_st: u64, j: u64, cnt: u64, emitted: u64, ins_old: u64, cpy_b: u64), align 16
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

			// Pass 1: identify eligible call sites & compute old_to_new mapping
			dst = 0
			t0 = 0
			mem64[stack + frame.inlined] = t0
			idx = 0
			while idx <s old_len do
				t0 = mem64[stack + frame.o2n]
				mem64[t0 + idx * 8] = dst
				t0 = mem64[stack + frame.call_lbl]
				t1 = -1
				mem64[t0 + idx * 8] = t1

				t0 = sapphire.SN_SIZE
				a0 = idx
				a0 *= t0
				a0 += old_stmts
				invoke _tiny_call_target_sym
				if r0 >=s 0 then
					a1 = r0
					a0 = ctx
					invoke _tiny_callee_body
					if r0 >s 0 then
						t0 = mem64[stack + frame.call_lbl]
						mem64[t0 + idx * 8] = r1
						dst += r0
						t0 = mem64[stack + frame.inlined]
						t0 += 1
						mem64[stack + frame.inlined] = t0
						goto .p1_nx
					end
				end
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
						t0 = mem64[a1 + sapphire.SN_FRAME_ID]
						mem64[a0 + sapphire.SN_FRAME_ID] = t0
						t0 = mem64[a1 + sapphire.SN_EXP_ID]
						mem64[a0 + sapphire.SN_EXP_ID] = t0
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
				a3 = a2
				a4 = old_stmts
				a5 = old_len
				invoke core_gc.remap_asserts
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
				a3 = a2
				a4 = old_stmts
				a5 = old_len
				invoke core_gc.remap_asserts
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

align 4
// run_opt_stream() — run monotone fixed-point proven peephole loop over active ST_STMTS[0..ST_STMT_LEN)
run_opt_stream:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, total @ abi.s1, sv_quiet @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ac: u8[advise.AC_SIZE], did_inline: u64), align 16
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			if t0 <=s 0 then
				goto .ret
			end
			sv_quiet = mem64[state + sapphire.ST_DIAG_QUIET]
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			addr_stack @ctx, frame.ac
			total = 0
			t0 = 0
			mem64[stack + frame.did_inline] = t0
			.pass_lp:
			// Zero AdviseCtx
			t0 = 0
			t1 = 0
			while t0 <u advise.AC_SIZE do
				mem64[ctx + t0] = t1
				t0 += 8
			end
			a0 = ctx
			invoke advise.build_cfg
			t0 = mem64[ctx + advise.AC_CFG_CONV]
			if t0 == 0 then
				goto .done
			end
			a0 = ctx
			invoke refine_opt_flag_liveness
			if r0 == 0 then
				goto .done
			end
			a0 = ctx
			invoke refine_opt_reg_liveness
			if r0 == 0 then
				goto .done
			end
			// Once per stream under --opt max, inline tiny straight-line leaf callees (<= 8 insns)
			// and rebuild CFG/liveness so all peepholes fold moves around the inlined body.
			t0 = mem64[stack + frame.did_inline]
			if t0 == 0 then
				t1 = mem64[state + sapphire.ST_OPT_LEVEL]
				if t1 >=u sapphire.OPT_LVL_MAX then
					t0 = 1
					mem64[stack + frame.did_inline] = t0
					a0 = ctx
					invoke inline_tiny_callees
					if r0 ~= 0 then
						total += r0
						goto .pass_lp
					end
				end
			end
			a0 = ctx
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				invoke opt_a64_pass
			else
				invoke opt_x64_pass
			end
			if r0 ~= 0 then
				total += r0
				goto .pass_lp
			end
			// Run x86-64 CISC folding (M1-M3, S9-S11, S13-S17) & AArch64 addr/pre/post-index folding (A1, A2, A-addr-fold)
			// under --opt safe & --opt max (M4 cmov & A3 csel remain gated on --opt max inside each pass)
			a0 = ctx
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				invoke opt_a64_max_pass
			else
				invoke opt_x64_max_pass
			end
			if r0 ~= 0 then
				total += r0
				goto .pass_lp
			end
			// Invert branch-over-jmp (`jcc/b.cc .skip; jmp/b .tgt; .skip:` -> `j!cc/b.!cc .tgt`) under --opt safe & --opt max
			a0 = ctx
			invoke opt_invert_branch_over_jmp
			if r0 ~= 0 then
				total += r0
				goto .pass_lp
			end
			// Under --opt max, also run jump threading
			t0 = mem64[state + sapphire.ST_OPT_LEVEL]
			if t0 >=u sapphire.OPT_LVL_MAX then
				a0 = ctx
				invoke opt_thread_jumps
				if r0 ~= 0 then
					total += r0
					goto .pass_lp
				end
			end
			// Final O(N) contract-preserving x86-64 REX-trimming pass (r10/r11 -> dead low volatile reg)
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				a0 = ctx
				invoke opt_x64_lowreg_pass
				total += r0
			end
			.done:
			mem64[state + sapphire.ST_DIAG_QUIET] = sv_quiet
			t0 = mem64[state + sapphire.ST_OPT_APPLIED]
			t0 += total
			mem64[state + sapphire.ST_OPT_APPLIED] = t0
			.ret:
		end
		ret
	end

align 4
// run_opt() — entry point called before layout/relaxation when ST_OPT_LEVEL != 0
run_opt:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, nreg @ abi.s1, rp @ abi.s2, sv_st @ abi.s3, sv_len @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 == 0 then
				goto .ret
			end
			t0 = mem64[state + sapphire.ST_OPT_LEVEL]
			if t0 == 0 then
				goto .ret
			end
			t0 = 0
			mem64[state + sapphire.ST_OPT_APPLIED] = t0

			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 ~= sapphire.FMT_OBJECT then
				invoke run_opt_stream
				goto .ret
			end

			// Object mode: optimize each emitted region's RG_STMTS stream
			sv_st = mem64[state + sapphire.ST_STMTS]
			sv_len = mem64[state + sapphire.ST_STMT_LEN]
			nreg = mem64[state + sapphire.ST_REG_LEN]
			idx = 0
			while idx <s nreg do
				a0 = idx
				invoke core.reg_ptr
				rp = r0
				t0 = mem64[rp + sapphire.RG_EMITTED]
				if t0 ~= 0 then
					t0 = mem64[rp + sapphire.RG_STMT_LEN]
					if t0 >s 0 then
						t1 = mem64[rp + sapphire.RG_STMTS]
						mem64[state + sapphire.ST_STMTS] = t1
						mem64[state + sapphire.ST_STMT_LEN] = t0
						invoke run_opt_stream
					end
				end
				idx += 1
			end
			mem64[state + sapphire.ST_STMTS] = sv_st
			mem64[state + sapphire.ST_STMT_LEN] = sv_len
			.ret:
		end
		ret
	end

// ============================================================================
// Tables & String Literals
// ============================================================================

opt_s_shl: byte "shl", 0
opt_s_blt: byte "b.lt", 0
opt_s_bge: byte "b.ge", 0

align 8
// AArch64 shift mnemonics -> AMOD_*
opt_a64_sh_tbl:
	qword advise.d_m_lsl - opt_a64_sh_tbl, a64_enc.AMOD_LSL
	qword advise.d_m_lsr - opt_a64_sh_tbl, a64_enc.AMOD_LSR
	qword advise.d_m_asr - opt_a64_sh_tbl, a64_enc.AMOD_ASR
	qword 0, 0

align 8
// AArch64 2-op unary mnemonics eligible for `mov d, s; op d, d -> op d, s`
// val: 1=same-class X/W, 2=sxt (src is W)
opt_a64_un_tbl:
	qword advise.d_m_neg - opt_a64_un_tbl,   1
	qword advise.d_m_mvn - opt_a64_un_tbl,   1
	qword advise.d_m_rev - opt_a64_un_tbl,   1
	qword advise.d_m_rev16 - opt_a64_un_tbl, 1
	qword advise.d_m_clz - opt_a64_un_tbl,   1
	qword advise.d_m_rbit - opt_a64_un_tbl,  1
	qword advise.d_m_uxtb - opt_a64_un_tbl,  1
	qword advise.d_m_uxth - opt_a64_un_tbl,  1
	qword advise.d_m_sxtb - opt_a64_un_tbl,  2
	qword advise.d_m_sxth - opt_a64_un_tbl,  2
	qword advise.d_m_sxtw - opt_a64_un_tbl,  2
	qword 0, 0

align 8
// AArch64 3-op ALU/shift/mul table:
// bit0=3addr_mov_ok, bit1=shifted_reg_ok, bit2=commutative, bit3=add(madd), bit4=sub(msub)
opt_a64_3op_tbl:
	qword advise.m_add - opt_a64_3op_tbl,   15
	qword advise.m_sub - opt_a64_3op_tbl,   19
	qword advise.m_and - opt_a64_3op_tbl,   7
	qword advise.d_m_orr - opt_a64_3op_tbl, 7
	qword advise.d_m_eor - opt_a64_3op_tbl, 7
	qword advise.d_m_lsl - opt_a64_3op_tbl, 1
	qword advise.d_m_lsr - opt_a64_3op_tbl, 1
	qword advise.d_m_asr - opt_a64_3op_tbl, 1
	qword advise.m_mul - opt_a64_3op_tbl,   1
	qword 0, 0

align 8
// x86-64 ALU mnemonics eligible for load-alu and RMW memory-operand folding
opt_x64_alu_tbl:
	qword advise.m_add - opt_x64_alu_tbl,    1
	qword advise.m_sub - opt_x64_alu_tbl,    1
	qword advise.m_and - opt_x64_alu_tbl,    1
	qword advise.d_xm_or - opt_x64_alu_tbl,  1
	qword advise.d_xm_xor - opt_x64_alu_tbl, 1
	qword 0, 0

// x86-64 jcc -> inverted cmov<!cc> mnemonic strings & lookup table
opt_s_je:      byte "je", 0
opt_s_jz:      byte "jz", 0
opt_s_jne:     byte "jne", 0
opt_s_jnz:     byte "jnz", 0
opt_s_jl:      byte "jl", 0
opt_s_jge:     byte "jge", 0
opt_s_jle:     byte "jle", 0
opt_s_jg:      byte "jg", 0
opt_s_jb:      byte "jb", 0
opt_s_jae:     byte "jae", 0
opt_s_jbe:     byte "jbe", 0
opt_s_ja:      byte "ja", 0
opt_s_js:      byte "js", 0
opt_s_jns:     byte "jns", 0
opt_s_cmove:   byte "cmove", 0
opt_s_cmovne:  byte "cmovne", 0
opt_s_cmovl:   byte "cmovl", 0
opt_s_cmovge:  byte "cmovge", 0
opt_s_cmovle:  byte "cmovle", 0
opt_s_cmovg:   byte "cmovg", 0
opt_s_cmovb:   byte "cmovb", 0
opt_s_cmovae:  byte "cmovae", 0
opt_s_cmovbe:  byte "cmovbe", 0
opt_s_cmova:   byte "cmova", 0
opt_s_cmovs:   byte "cmovs", 0
opt_s_cmovns:  byte "cmovns", 0

align 8
opt_x64_jcc_inv_tbl:
	qword opt_s_je - opt_x64_jcc_inv_tbl,  opt_s_cmovne - opt_x64_jcc_inv_tbl
	qword opt_s_jz - opt_x64_jcc_inv_tbl,  opt_s_cmovne - opt_x64_jcc_inv_tbl
	qword opt_s_jne - opt_x64_jcc_inv_tbl, opt_s_cmove - opt_x64_jcc_inv_tbl
	qword opt_s_jnz - opt_x64_jcc_inv_tbl, opt_s_cmove - opt_x64_jcc_inv_tbl
	qword opt_s_jl - opt_x64_jcc_inv_tbl,  opt_s_cmovge - opt_x64_jcc_inv_tbl
	qword opt_s_jge - opt_x64_jcc_inv_tbl, opt_s_cmovl - opt_x64_jcc_inv_tbl
	qword opt_s_jle - opt_x64_jcc_inv_tbl, opt_s_cmovg - opt_x64_jcc_inv_tbl
	qword opt_s_jg - opt_x64_jcc_inv_tbl,  opt_s_cmovle - opt_x64_jcc_inv_tbl
	qword opt_s_jb - opt_x64_jcc_inv_tbl,  opt_s_cmovae - opt_x64_jcc_inv_tbl
	qword opt_s_jae - opt_x64_jcc_inv_tbl, opt_s_cmovb - opt_x64_jcc_inv_tbl
	qword opt_s_jbe - opt_x64_jcc_inv_tbl, opt_s_cmova - opt_x64_jcc_inv_tbl
	qword opt_s_ja - opt_x64_jcc_inv_tbl,  opt_s_cmovbe - opt_x64_jcc_inv_tbl
	qword opt_s_js - opt_x64_jcc_inv_tbl,  opt_s_cmovns - opt_x64_jcc_inv_tbl
	qword opt_s_jns - opt_x64_jcc_inv_tbl, opt_s_cmovs - opt_x64_jcc_inv_tbl
	qword 0, 0

opt_s_ldrsw:   byte "ldrsw", 0
align 8
// AArch64 single-register load/store mnemonics eligible for addr-fold & pre/post-index writeback
// value: bit4=is_load (16), low4=fixed access_sz (0=>4 for W, 8 for X)
opt_a64_ldst_tbl:
	qword advise.m_ldr - opt_a64_ldst_tbl,     16 | 0
	qword advise.m_ldrb - opt_a64_ldst_tbl,    16 | 1
	qword advise.m_ldrh - opt_a64_ldst_tbl,    16 | 2
	qword advise.d_m_ldrsb - opt_a64_ldst_tbl, 16 | 1
	qword advise.d_m_ldrsh - opt_a64_ldst_tbl, 16 | 2
	qword opt_s_ldrsw - opt_a64_ldst_tbl,      16 | 4
	qword advise.m_str - opt_a64_ldst_tbl,     0
	qword advise.m_strb - opt_a64_ldst_tbl,    1
	qword advise.m_strh - opt_a64_ldst_tbl,    2
	qword 0, 0

align 8
// AArch64 2-op loads eligible for `ldr[b|h] t, [mem]; mov d, t` copy-prop
opt_a64_ld_only_tbl:
	qword advise.m_ldr - opt_a64_ld_only_tbl,  1
	qword advise.m_ldrb - opt_a64_ld_only_tbl, 1
	qword advise.m_ldrh - opt_a64_ld_only_tbl, 1
	qword 0, 0

align 8
// AArch64 mnemonics whose 32-bit W destination write implicitly zero-extends bits 63..32
opt_a64_zext32_w_tbl:
	qword advise.m_mov - opt_a64_zext32_w_tbl,     1
	qword advise.m_ldr - opt_a64_zext32_w_tbl,     1
	qword advise.m_ldrb - opt_a64_zext32_w_tbl,    1
	qword advise.m_ldrh - opt_a64_zext32_w_tbl,    1
	qword advise.m_add - opt_a64_zext32_w_tbl,     1
	qword advise.m_sub - opt_a64_zext32_w_tbl,     1
	qword advise.m_and - opt_a64_zext32_w_tbl,     1
	qword advise.d_m_orr - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_eor - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_lsl - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_lsr - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_asr - opt_a64_zext32_w_tbl,   1
	qword advise.m_mul - opt_a64_zext32_w_tbl,     1
	qword advise.d_m_madd - opt_a64_zext32_w_tbl,  1
	qword advise.d_m_msub - opt_a64_zext32_w_tbl,  1
	qword advise.d_m_neg - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_mvn - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_uxtb - opt_a64_zext32_w_tbl,  1
	qword advise.d_m_uxth - opt_a64_zext32_w_tbl,  1
	qword advise.d_m_ubfx - opt_a64_zext32_w_tbl,  1
	qword advise.d_m_clz - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_rbit - opt_a64_zext32_w_tbl,  1
	qword advise.d_m_rev - opt_a64_zext32_w_tbl,   1
	qword advise.d_m_rev16 - opt_a64_zext32_w_tbl, 1
	qword 0, 0

align 8
// AArch64 3-op X ops narrowable to W before `mov Wd, Wd` (1=add/sub, 2=log, 3=mul, 4=lsl)
opt_a64_zext32_3op_tbl:
	qword advise.m_add - opt_a64_zext32_3op_tbl,   1
	qword advise.m_sub - opt_a64_zext32_3op_tbl,   1
	qword advise.m_and - opt_a64_zext32_3op_tbl,   2
	qword advise.d_m_orr - opt_a64_zext32_3op_tbl, 2
	qword advise.d_m_eor - opt_a64_zext32_3op_tbl, 2
	qword advise.m_mul - opt_a64_zext32_3op_tbl,   3
	qword advise.d_m_lsl - opt_a64_zext32_3op_tbl, 4
	qword 0, 0

align 8
// x86-64 2-op mnemonics whose 32-bit GP destination write implicitly zero-extends bits 63..32
opt_x64_zext32_32b_tbl:
	qword advise.m_mov - opt_x64_zext32_32b_tbl,     1
	qword advise.xm_movzx - opt_x64_zext32_32b_tbl,  1
	qword advise.m_add - opt_x64_zext32_32b_tbl,     1
	qword advise.m_sub - opt_x64_zext32_32b_tbl,     1
	qword advise.m_and - opt_x64_zext32_32b_tbl,     1
	qword advise.d_xm_or - opt_x64_zext32_32b_tbl,   1
	qword advise.d_xm_xor - opt_x64_zext32_32b_tbl,  1
	qword opt_s_shl - opt_x64_zext32_32b_tbl,        1
	qword advise.d_xm_shr - opt_x64_zext32_32b_tbl,  1
	qword advise.d_xm_sar - opt_x64_zext32_32b_tbl,  1
	qword advise.d_xm_imul - opt_x64_zext32_32b_tbl, 1
	qword advise.xm_lea - opt_x64_zext32_32b_tbl,    1
	qword 0, 0

align 8
// x86-64 64-bit ops narrowable to 32-bit before `mov r32, r32` (1=alu, 2=imul, 3=shl)
opt_x64_zext32_alu_tbl:
	qword advise.m_add - opt_x64_zext32_alu_tbl,     1
	qword advise.m_sub - opt_x64_zext32_alu_tbl,     1
	qword advise.m_and - opt_x64_zext32_alu_tbl,     1
	qword advise.d_xm_or - opt_x64_zext32_alu_tbl,   1
	qword advise.d_xm_xor - opt_x64_zext32_alu_tbl,  1
	qword advise.d_xm_imul - opt_x64_zext32_alu_tbl, 2
	qword opt_s_shl - opt_x64_zext32_alu_tbl,        3
	qword 0, 0

align 8
// x86-64 2-op mnemonics eligible for `lea t, [addr]; op ..., [t]` folding (2=pure load, 1=other)
opt_x64_lea_fold_tbl:
	qword advise.m_mov - opt_x64_lea_fold_tbl,      2
	qword advise.xm_movzx - opt_x64_lea_fold_tbl,   2
	qword advise.xm_movsx - opt_x64_lea_fold_tbl,   2
	qword advise.xm_movsxd - opt_x64_lea_fold_tbl,  2
	qword advise.m_cmp - opt_x64_lea_fold_tbl,      1
	qword advise.m_add - opt_x64_lea_fold_tbl,      1
	qword advise.m_sub - opt_x64_lea_fold_tbl,      1
	qword advise.m_and - opt_x64_lea_fold_tbl,      1
	qword advise.d_xm_or - opt_x64_lea_fold_tbl,    1
	qword advise.d_xm_xor - opt_x64_lea_fold_tbl,   1
	qword 0, 0

align 8
// x86-64 jcc -> inverted j<!cc> mnemonic lookup table
opt_x64_jcc_flip_tbl:
	qword opt_s_je - opt_x64_jcc_flip_tbl,  opt_s_jne - opt_x64_jcc_flip_tbl
	qword opt_s_jz - opt_x64_jcc_flip_tbl,  opt_s_jne - opt_x64_jcc_flip_tbl
	qword opt_s_jne - opt_x64_jcc_flip_tbl, opt_s_je - opt_x64_jcc_flip_tbl
	qword opt_s_jnz - opt_x64_jcc_flip_tbl, opt_s_je - opt_x64_jcc_flip_tbl
	qword opt_s_jl - opt_x64_jcc_flip_tbl,  opt_s_jge - opt_x64_jcc_flip_tbl
	qword opt_s_jge - opt_x64_jcc_flip_tbl, opt_s_jl - opt_x64_jcc_flip_tbl
	qword opt_s_jle - opt_x64_jcc_flip_tbl, opt_s_jg - opt_x64_jcc_flip_tbl
	qword opt_s_jg - opt_x64_jcc_flip_tbl,  opt_s_jle - opt_x64_jcc_flip_tbl
	qword opt_s_jb - opt_x64_jcc_flip_tbl,  opt_s_jae - opt_x64_jcc_flip_tbl
	qword opt_s_jae - opt_x64_jcc_flip_tbl, opt_s_jb - opt_x64_jcc_flip_tbl
	qword opt_s_jbe - opt_x64_jcc_flip_tbl, opt_s_ja - opt_x64_jcc_flip_tbl
	qword opt_s_ja - opt_x64_jcc_flip_tbl,  opt_s_jbe - opt_x64_jcc_flip_tbl
	qword opt_s_js - opt_x64_jcc_flip_tbl,  opt_s_jns - opt_x64_jcc_flip_tbl
	qword opt_s_jns - opt_x64_jcc_flip_tbl, opt_s_js - opt_x64_jcc_flip_tbl
	qword 0, 0

opt_s_beq: byte "b.eq", 0
opt_s_bne: byte "b.ne", 0
opt_s_ble: byte "b.le", 0
opt_s_bgt: byte "b.gt", 0
opt_s_blo: byte "b.lo", 0
opt_s_bhs: byte "b.hs", 0
opt_s_bls: byte "b.ls", 0
opt_s_bhi: byte "b.hi", 0

align 8
// AArch64 conditional branch -> inverted branch mnemonic lookup table
opt_a64_br_flip_tbl:
	qword opt_s_beq - opt_a64_br_flip_tbl,     opt_s_bne - opt_a64_br_flip_tbl
	qword opt_s_bne - opt_a64_br_flip_tbl,     opt_s_beq - opt_a64_br_flip_tbl
	qword opt_s_blt - opt_a64_br_flip_tbl,     opt_s_bge - opt_a64_br_flip_tbl
	qword opt_s_bge - opt_a64_br_flip_tbl,     opt_s_blt - opt_a64_br_flip_tbl
	qword opt_s_ble - opt_a64_br_flip_tbl,     opt_s_bgt - opt_a64_br_flip_tbl
	qword opt_s_bgt - opt_a64_br_flip_tbl,     opt_s_ble - opt_a64_br_flip_tbl
	qword opt_s_blo - opt_a64_br_flip_tbl,     opt_s_bhs - opt_a64_br_flip_tbl
	qword opt_s_bhs - opt_a64_br_flip_tbl,     opt_s_blo - opt_a64_br_flip_tbl
	qword opt_s_bls - opt_a64_br_flip_tbl,     opt_s_bhi - opt_a64_br_flip_tbl
	qword opt_s_bhi - opt_a64_br_flip_tbl,     opt_s_bls - opt_a64_br_flip_tbl
	qword advise.m_cbz - opt_a64_br_flip_tbl,  advise.m_cbnz - opt_a64_br_flip_tbl
	qword advise.m_cbnz - opt_a64_br_flip_tbl, advise.m_cbz - opt_a64_br_flip_tbl
	qword advise.m_tbz - opt_a64_br_flip_tbl,  advise.m_tbnz - opt_a64_br_flip_tbl
	qword advise.m_tbnz - opt_a64_br_flip_tbl, advise.m_tbz - opt_a64_br_flip_tbl
	qword 0, 0

opt_s_loop:   byte "loop", 0
opt_s_push:   byte "push", 0
opt_s_pop:    byte "pop", 0
opt_s_sys:    byte "sys", 0
opt_s_int:    byte "int", 0
opt_s_iret:   byte "iret", 0
opt_s_ud:     byte "ud", 0
opt_s_enter:  byte "enter", 0
opt_s_leave:  byte "leave", 0
opt_s_hlt:    byte "hlt", 0
opt_s_xbegin: byte "xbegin", 0
opt_s_xend:   byte "xend", 0
opt_s_xabort: byte "xabort", 0
opt_s_lcall:  byte "lcall", 0
opt_s_ljmp:   byte "ljmp", 0
opt_s_bound:  byte "bound", 0
opt_s_dcps:   byte "dcps", 0
opt_s_svc:    byte "svc", 0
opt_s_hvc:    byte "hvc", 0
opt_s_smc:    byte "smc", 0
opt_s_brk:    byte "brk", 0
opt_s_eret:   byte "eret", 0
opt_s_pac:    byte "pac", 0
opt_s_aut:    byte "aut", 0
opt_s_xpac:   byte "xpac", 0
opt_s_hint:   byte "hint", 0
opt_s_drps:   byte "drps", 0
opt_s_udf:    byte "udf", 0
opt_s_prfum:  byte "prfum", 0

align 8
// x86-64 exact forbidden mnemonics for tiny leaf inlining
opt_tiny_x64_ban_tbl:
	qword advise.xm_call - opt_tiny_x64_ban_tbl, 1
	qword opt_s_enter - opt_tiny_x64_ban_tbl,    1
	qword opt_s_leave - opt_tiny_x64_ban_tbl,    1
	qword opt_s_hlt - opt_tiny_x64_ban_tbl,      1
	qword opt_s_xbegin - opt_tiny_x64_ban_tbl,   1
	qword opt_s_xend - opt_tiny_x64_ban_tbl,     1
	qword opt_s_xabort - opt_tiny_x64_ban_tbl,   1
	qword opt_s_lcall - opt_tiny_x64_ban_tbl,    1
	qword opt_s_ljmp - opt_tiny_x64_ban_tbl,     1
	qword opt_s_bound - opt_tiny_x64_ban_tbl,    1
	qword 0, 0

align 8
// AArch64 exact forbidden mnemonics for tiny leaf inlining
opt_tiny_a64_ban_tbl:
	qword advise.m_cbz - opt_tiny_a64_ban_tbl,    1
	qword advise.m_cbnz - opt_tiny_a64_ban_tbl,   1
	qword advise.m_tbz - opt_tiny_a64_ban_tbl,    1
	qword advise.m_tbnz - opt_tiny_a64_ban_tbl,   1
	qword advise.d_m_adr - opt_tiny_a64_ban_tbl,  1
	qword advise.d_m_adrp - opt_tiny_a64_ban_tbl, 1
	qword opt_s_svc - opt_tiny_a64_ban_tbl,       1
	qword opt_s_hvc - opt_tiny_a64_ban_tbl,       1
	qword opt_s_smc - opt_tiny_a64_ban_tbl,       1
	qword opt_s_brk - opt_tiny_a64_ban_tbl,       1
	qword opt_s_hlt - opt_tiny_a64_ban_tbl,       1
	qword opt_s_hint - opt_tiny_a64_ban_tbl,      1
	qword opt_s_drps - opt_tiny_a64_ban_tbl,      1
	qword opt_s_udf - opt_tiny_a64_ban_tbl,       1
	qword 0, 0

align 8
// AArch64 literal-load/prefetch mnemonics rejected when op1 is AOP_IMM
opt_tiny_a64_lit_tbl:
	qword advise.m_ldr - opt_tiny_a64_lit_tbl,    1
	qword advise.m_ldrsw - opt_tiny_a64_lit_tbl,  1
	qword advise.d_m_prfm - opt_tiny_a64_lit_tbl, 1
	qword opt_s_prfum - opt_tiny_a64_lit_tbl,     1
	qword 0, 0
