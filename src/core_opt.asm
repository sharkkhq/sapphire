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

contract pass_enabled
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract stats_add
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _print_opt_stats
	inputs    state
	clobbers  abi.volatile_gp, flags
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

contract _opt_flag_returns
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _opt_reg_returns
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _prepare_opt_liveness
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _refine_opt_liveness
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _refresh_opt_cfg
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

include once "compiler/machine/opt_facts.asm" as opt_facts
include once "compiler/machine/opt_x64.asm" as opt_x64
alias opt_x64_pass = opt_x64.opt_x64_pass

include once "compiler/machine/opt_a64.asm" as opt_a64
alias opt_a64_pass = opt_a64.opt_a64_pass

include once "compiler/machine/opt_phase2.asm" as opt_phase2
alias opt_thread_jumps = opt_phase2.opt_thread_jumps
alias opt_invert_branch_over_jmp = opt_phase2.opt_invert_branch_over_jmp
alias opt_x64_max_pass = opt_phase2.opt_x64_max_pass
alias opt_a64_max_pass = opt_phase2.opt_a64_max_pass

// ============================================================================
// Fixed-Point Driver
// ============================================================================

align 4
// Mark returns reachable from flag-preserving contracts.
_opt_flag_returns:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let u0 @ abi.arg1, u1 @ abi.arg2, u2 @ abi.arg3, u3 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, slen @ abi.s2, idx @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fpres: u64, qbuf: u64, qhead: u64, qtail: u64), align 16
			ctx = a0
			mem64[stack + frame.qbuf] = a1
			cfg = mem64[ctx + advise.AC_CFG]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			// Allocate fpres[slen] (u8, zeroed by sys.alloc) and reuse the caller's queue
			a0 = slen
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.fpres] = r0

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
			r0 = mem64[stack + frame.fpres]
		end
		ret
	end

align 4
// Union the required return masks of all enclosing routines, including shared tails.
_opt_reg_returns:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let u0 @ abi.arg1, u1 @ abi.arg2, u2 @ abi.arg3, u3 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, slen @ abi.s2, idx @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(all_r: u64, base_ret: u64, rret: u64, qbuf: u64, qhead: u64, qtail: u64, seed_m: u64), align 16
			ctx = a0
			mem64[stack + frame.qbuf] = a1
			cfg = mem64[ctx + advise.AC_CFG]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if t0 == 0 then
				r0 = 0
				goto .ret
			end

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				movi @t1, advise.AREG_ALL
				mem64[stack + frame.all_r] = t1
				movi @t1, 0xFFFC0000                // x18..x30, sp
				mem64[stack + frame.base_ret] = t1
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

			// Allocate rret[slen] (u32, zeroed)
			a0 = slen
			a0 += 1
			a0 <<= 2
			invoke sys.alloc
			mem64[stack + frame.rret] = r0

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
			r0 = mem64[stack + frame.rret]
			.ret:
		end
		ret
	end

align 4
// Resolve each portable call once per CFG. Reuse the BFS queue as a call table:
// 0 = conservative escape, -1 = portable without contract, otherwise ContractDecl*.
// Other escapes have constant live-in and live-out, including shared returns.
_prepare_opt_liveness:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, rec @ abi.s1, idx @ abi.s2, calls @ abi.s3, slen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fpres: u64, rret: u64, stmt: u64), align 16
			ctx = a0
			rec = mem64[ctx + advise.AC_CFG]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			a0 = slen
			a0 <<= 3
			invoke sys.alloc
			calls = r0
			a0 = ctx
			a1 = calls
			invoke _opt_flag_returns
			mem64[stack + frame.fpres] = r0
			a0 = ctx
			a1 = calls
			invoke _opt_reg_returns
			mem64[stack + frame.rret] = r0
			idx = 0
			while idx <s slen do
				t0 = mem64[rec + advise.CF_META]
				t0 &= advise.CFM_CALL | advise.CFM_RET
				if t0 == 0 then
					goto .next
				end
				t0 = 0
				mem64[calls + idx * 8] = t0
				a0 = idx
				invoke core.stmt_ptr
				mem64[stack + frame.stmt] = r0
				a0 := r0
				invoke is_opt_sugar
				if r0 == 0 then
					goto .next
				end
				t0 = mem64[rec + advise.CF_META]
				t0 &= advise.CFM_RET
				if t0 ~= 0 then
					t0 = mem64[stack + frame.fpres]
					t1:32 = mem8[t0 + idx]
					if t1 == 0 then
						mem64[rec + advise.CF_LIVE_F] = t1
					end
					t0 = mem64[stack + frame.rret]
					if t0 ~= 0 then
						t1:32 = mem32[t0 + idx * 4]
						if t1 ~= 0 then
							mem32[rec + advise.CF_LIVE_R] = t1:32
							mem32[rec + advise.CF_LIVE_R + 4] = t1:32
						end
					end
					goto .next
				end
				t0 = -1
				mem64[calls + idx * 8] = t0
				a1 = mem64[rec + advise.CF_BRTGT]
				if a1 == 0 then
					goto .next
				end
				t0 = mem64[state + sapphire.ST_CT_HT]
				if t0 == 0 then
					goto .next
				end
				a0 = mem64[stack + frame.stmt]
				invoke advise.resolve_expr_to_label_sym
				if r0 >=s 0 then
					a0 := r0
					invoke core.sym_ptr
					a1 = mem64[r0 + sapphire.SM_NAME]
					a0 = mem64[r0 + sapphire.SM_MOD]
					invoke core_abi.ct_ht_lookup
					if r0 ~= 0 then
						mem64[calls + idx * 8] = r0
					end
				end
				.next:
				rec += advise.CF_SIZE
				idx += 1
			end
			r0 = calls
		end
		ret
	end

align 4
// Solve flags and registers together from bottom. Only branch targets can
// propagate a changed input to an already visited predecessor in reverse order.
_refine_opt_liveness:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, out_f @ abi.arg2, out_r @ abi.arg3
		let in_f @ abi.arg4, in_r @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, rec @ abi.s1, idx @ abi.s2, calls @ abi.s3, slen @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(all_f: u64, all_r: u64, sp_bit: u64, changed: u64), align 16
			cfg = mem64[a0 + advise.AC_CFG]
			calls = a1
			slen = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0 = advise.AF_ALL
				movi @t1, advise.AREG_ALL
				movi @a0, 0x80000000
			else
				t0 = advise.XF_ALL
				t1 = advise.XREG_ALL
				a0 = 16
			end
			mem64[stack + frame.all_f] = t0
			mem64[stack + frame.all_r] = t1
			mem64[stack + frame.sp_bit] = a0
			// Only target labels can be read before their first reverse visit.
			// Keep the prepared escape masks; fallthrough inputs are overwritten.
			rec = cfg
			idx = 0
			while idx <s slen do
				t0 = mem64[rec + advise.CF_INBR]
				if t0 ~= 0 then
					t0 = 0
					mem64[rec + advise.CF_LIVE_F] = t0
					mem64[rec + advise.CF_LIVE_R] = t0
				end
				rec += advise.CF_SIZE
				idx += 1
			end
			.again:
			t0 = 0
			mem64[stack + frame.changed] = t0
			rec = advise.CF_SIZE
			rec *= slen
			rec += cfg
			idx = slen
			while idx ~= 0 do
				idx -= 1
				rec -= advise.CF_SIZE
				a0 = mem64[rec + advise.CF_META]
				t0 = a0
				t0 &= advise.CFM_ESCAPES
				if t0 ~= 0 then
					a0 &= advise.CFM_CALL
					if a0 == 0 then
						goto .next
					end
					a1 = mem64[calls + idx * 8]
					if a1 == 0 then
						goto .next
					end
					t0 = idx
					t0 += 1
					if t0 <s slen then
						out_f:32 = mem32[rec + advise.CF_SIZE + advise.CF_LIVE_F]
						out_r:32 = mem32[rec + advise.CF_SIZE + advise.CF_LIVE_R]
					else
						out_f = mem64[stack + frame.all_f]
						out_r = mem64[stack + frame.all_r]
					end
					if a1 <s 0 then
						out_r = mem64[stack + frame.all_r]
						in_r = out_r
					else
						t0 = mem64[a1 + sapphire.CT_FLAGS]
						t0 &= sapphire.CT_FLG_CLOB_FLAGS
						if t0 ~= 0 then
							out_f = 0
						end
						in_r = mem64[a1 + sapphire.CT_OUT_MASK]
						in_r = ~in_r
						in_r &= out_r
						t0 = mem64[a1 + sapphire.CT_IN_MASK]
						in_r |= t0
						t0 = mem64[stack + frame.sp_bit]
						in_r |= t0
					end
					in_f = out_f
					goto .store
				end
				t0 = mem64[rec + advise.CF_SUCC0]
				if t0 >=s 0 then
					t1 = advise.CF_SIZE
					t0 *= t1
					t0 += cfg
					out_f:32 = mem32[t0 + advise.CF_LIVE_F]
					out_r:32 = mem32[t0 + advise.CF_LIVE_R]
				else
					out_f = mem64[stack + frame.all_f]
					out_r = mem64[stack + frame.all_r]
				end
				t0 = mem64[rec + advise.CF_SUCC1]
				if t0 >=s 0 then
					t1 = advise.CF_SIZE
					t0 *= t1
					t0 += cfg
					t1:32 = mem32[t0 + advise.CF_LIVE_F]
					out_f |= t1
					t1:32 = mem32[t0 + advise.CF_LIVE_R]
					out_r |= t1
				end
				a0 &= advise.CFM_PASSTHRU
				if a0 ~= 0 then
					in_f = out_f
					in_r = out_r
				else
					in_f = mem64[rec + advise.CF_KFLAGS]
					in_f = ~in_f
					in_f &= out_f
					t0 = mem64[rec + advise.CF_RFLAGS]
					in_f |= t0
					in_r = mem64[rec + advise.CF_WREGS]
					in_r = ~in_r
					in_r &= out_r
					t0 = mem64[rec + advise.CF_RREGS]
					in_r |= t0
				end
				.store:
				t0 = mem64[rec + advise.CF_INBR]
				if t0 ~= 0 then
					t0:32 = mem32[rec + advise.CF_LIVE_F]
					t1:32 = mem32[rec + advise.CF_LIVE_R]
					t0 ^= in_f
					t1 ^= in_r
					t0 |= t1
					if t0:32 ~= 0 then
						t0 = 1
						mem64[stack + frame.changed] = t0
					end
				end
				mem32[rec + advise.CF_LIVE_F] = in_f:32
				mem32[rec + advise.CF_LIVE_F + 4] = out_f:32
				mem32[rec + advise.CF_LIVE_R] = in_r:32
				mem32[rec + advise.CF_LIVE_R + 4] = out_r:32
				.next:
			end
			t0 = mem64[stack + frame.changed]
			if t0 ~= 0 then
				goto .again
			end
		end
		ret
	end

include once "compiler/machine/opt_lowreg.asm" as opt_lowreg
alias opt_x64_lowreg_pass = opt_lowreg.opt_x64_lowreg_pass

include once "compiler/machine/opt_inline.asm" as opt_inline
include once "compiler/machine/opt_max_bb.asm" as opt_max_bb
alias inline_tiny_callees = opt_inline.inline_tiny_callees

align 4
// Reuse edges only if the rewritten instructions have the same control flow.
// Deletions preserve indices; a deleted branch still requires a fresh graph.
_refresh_opt_cfg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, rec @ abi.s1, st @ abi.s2, idx @ abi.s3, slen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(meta: u64, target: u64, pending_call: u64), align 16
			ctx = a0
			t0 = 0
			mem64[stack + frame.pending_call] = t0
			rec = mem64[ctx + advise.AC_CFG]
			st = mem64[state + sapphire.ST_STMTS]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			idx = 0
			while idx <s slen do
				t0:32 = mem32[st + sapphire.SN_KIND]
				if t0 == sapphire.STMT_ANCHOR then
					t0 = mem64[rec + advise.CF_META]
					if t0 == advise.CFM_PASSTHRU then
						goto .next
					end
					if t0 ~= 0 then
						goto .rebuild
					end
					mem64[rec + advise.CF_RFLAGS] = t0
					mem64[rec + advise.CF_KFLAGS] = t0
					mem64[rec + advise.CF_RREGS] = t0
					mem64[rec + advise.CF_WREGS] = t0
					t0 = advise.CFM_PASSTHRU
					mem64[rec + advise.CF_META] = t0
					// Only a deletion after a call can expose a new x86 call-to-next-PC.
					a0 = mem64[stack + frame.pending_call]
					if a0 ~= 0 then
						a2 = a0
						a2 -= 1
						a0 = sapphire.SN_SIZE
						a0 *= a2
						t0 = mem64[state + sapphire.ST_STMTS]
						a0 += t0
						a1 = mem64[ctx + advise.AC_SYM2STMT]
						t0 = 0
						mem64[stack + frame.pending_call] = t0
						invoke advise.is_fallthrough_call
						if r0 ~= 0 then
							goto .rebuild
						end
					end
					goto .next
				end
				if t0 ~= sapphire.STMT_INSN then
					goto .next
				end
				t0 = 0
				mem64[stack + frame.pending_call] = t0
				t0 = mem64[rec + advise.CF_META]
				t1 = t0
				t1 &= advise.CFM_CALL
				if t1 ~= 0 then
					t1 = mem64[state + sapphire.ST_ARCH]
					if t1 == sapphire.ARCH_X86 then
						t1 = idx
						t1 += 1
						mem64[stack + frame.pending_call] = t1
					end
					goto .next
				end
				t1 = t0
				t1 &= advise.CFM_PASSTHRU | advise.CFM_RET
				if t1 ~= 0 then
					goto .next
				end
				mem64[stack + frame.meta] = t0
				a0 = st
				invoke is_opt_sugar
				if r0 == 0 then
					goto .next
				end
				t0 = mem64[rec + advise.CF_BRTGT]
				mem64[stack + frame.target] = t0
				t0 = 0
				mem64[rec + advise.CF_RFLAGS] = t0
				mem64[rec + advise.CF_KFLAGS] = t0
				mem64[rec + advise.CF_RREGS] = t0
				mem64[rec + advise.CF_WREGS] = t0
				mem64[rec + advise.CF_META] = t0
				mem64[rec + advise.CF_BRTGT] = t0
				a0 = mem64[st + sapphire.SN_ARG1]
				a1 = rec
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					invoke advise.analyze_a64_cfg_entry
				else
					invoke advise.analyze_x86_cfg_entry
				end
				t0 = mem64[rec + advise.CF_META]
				t1 = mem64[stack + frame.meta]
				if t0 ~= t1 then
					goto .rebuild
				end
				t0 = mem64[rec + advise.CF_BRTGT]
				t1 = mem64[stack + frame.target]
				if t0 ~= t1 then
					goto .rebuild
				end
				.next:
				rec += advise.CF_SIZE
				st += sapphire.SN_SIZE
				idx += 1
			end
			r0 = 1
			goto .ret
			.rebuild:
			r0 = 0
			.ret:
		end
		ret
	end

align 4
// run_opt_stream() — run monotone fixed-point proven peephole loop over active ST_STMTS[0..ST_STMT_LEN)
run_opt_stream:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, total @ abi.s1, sv_quiet @ abi.s2, calls @ abi.s3, skip @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ac: u8[advise.AC_SIZE], did_inline: u64), align 16
			invoke opt_facts.analyze_stream_facts
			t0 = mem64[state + sapphire.ST_OPT_FACTS]
			t0 |= r0
			mem64[state + sapphire.ST_OPT_FACTS] = t0
			skip = 0
			t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
			t0 &= sapphire.CACHEF_FORCE_ALL_PASSES
			if t0 == 0 then
				t0 = r0
				t0 &= sapphire.OPTF_HAS_SUGAR
				if t0 == 0 then
					t0 = sapphire.OPTSKIP_CFG | sapphire.OPTSKIP_PEEPHOLE | sapphire.OPTSKIP_INLINE | sapphire.OPTSKIP_BRANCH_INV | sapphire.OPTSKIP_JUMP_THREAD | sapphire.OPTSKIP_LOWREG | sapphire.OPTSKIP_MACHINE_REWRITE
					mem64[state + sapphire.ST_OPT_SKIPPED] = t0
					goto .ret
				end
				t1 = mem64[state + sapphire.ST_OPT_LEVEL]
				movi @t0, sapphire.OPTF_HAS_STACK_MEM | sapphire.OPTF_HAS_SUGAR
				t0 &= r0
				if t0 == 0 then
					skip |= sapphire.OPTSKIP_MACHINE_REWRITE
				elseif t1 <u sapphire.OPT_LVL_SAFE then
					skip |= sapphire.OPTSKIP_MACHINE_REWRITE
				end
				t0 = r0
				t0 &= sapphire.OPTF_HAS_CALLS
				if t0 == 0 then
					if t1 >=u sapphire.OPT_LVL_MAX then
						skip |= sapphire.OPTSKIP_INLINE
					end
				end
				t0 = r0
				t0 &= sapphire.OPTF_HAS_BRANCHES
				if t0 == 0 then
					skip |= sapphire.OPTSKIP_BRANCH_INV
					if t1 >=u sapphire.OPT_LVL_MAX then
						skip |= sapphire.OPTSKIP_JUMP_THREAD
					end
				end
				t0 = r0
				t0 &= sapphire.OPTF_HAS_HIGH_REGS
				if t0 == 0 then
					t1 = mem64[state + sapphire.ST_ARCH]
					if t1 ~= sapphire.ARCH_AARCH64 then
						skip |= sapphire.OPTSKIP_LOWREG
					end
				end
				t0 = mem64[state + sapphire.ST_OPT_SKIPPED]
				t0 |= skip
				mem64[state + sapphire.ST_OPT_SKIPPED] = t0
			end
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			if t0 <=s 0 then
				goto .ret
			end
			// Apply user --opt-disable / --opt-only pass isolation masks
			t0 = mem64[state + sapphire.ST_OPT_DISABLE_MASK]
			skip |= t0
			t0 = mem64[state + sapphire.ST_OPT_ONLY_MASK]
			if t0 ~= 0 then
				t1 = t0
				t1 = ~t1
				skip |= t1
			end
			t0 = mem64[state + sapphire.ST_OPT_SKIPPED]
			t0 |= skip
			mem64[state + sapphire.ST_OPT_SKIPPED] = t0
			a0 = sapphire.OS_STREAMS
			a1 = 1
			invoke stats_add
			sv_quiet = mem64[state + sapphire.ST_DIAG_QUIET]
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			addr_stack @ctx, frame.ac
			total = 0
			t0 = skip
			t0 &= sapphire.OPTSKIP_MACHINE_REWRITE
			if t0 == 0 then
				invoke ir_rewrite.rewrite_stmts
				if r0 ~= 0 then
					total += r0
					a1 = r0
					a0 = sapphire.OS_REWRITE
					invoke stats_add
				end
			end
			t0 = skip
			t0 &= sapphire.OPTSKIP_INLINE
			mem64[stack + frame.did_inline] = t0
			.pass_lp:
			a0 = sapphire.OS_CFG_REBUILDS
			a1 = 1
			invoke stats_add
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
						a1 = r0
						a0 = sapphire.OS_INLINE
						invoke stats_add
						// Recompute stream facts after inlining so newly introduced branches/high-regs are not skipped.
						invoke opt_facts.analyze_stream_facts
						t0 = mem64[state + sapphire.ST_OPT_FACTS]
						t0 |= r0
						mem64[state + sapphire.ST_OPT_FACTS] = t0
						t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t0 &= sapphire.CACHEF_FORCE_ALL_PASSES
						if t0 == 0 then
							skip = 0
							t1 = mem64[state + sapphire.ST_OPT_LEVEL]
							movi @t0, sapphire.OPTF_HAS_STACK_MEM | sapphire.OPTF_HAS_SUGAR
							t0 &= r0
							if t0 == 0 then
								skip |= sapphire.OPTSKIP_MACHINE_REWRITE
							elseif t1 <u sapphire.OPT_LVL_SAFE then
								skip |= sapphire.OPTSKIP_MACHINE_REWRITE
							end
							t0 = r0
							t0 &= sapphire.OPTF_HAS_BRANCHES
							if t0 == 0 then
								skip |= sapphire.OPTSKIP_BRANCH_INV
								if t1 >=u sapphire.OPT_LVL_MAX then
									skip |= sapphire.OPTSKIP_JUMP_THREAD
								end
							end
							t0 = r0
							t0 &= sapphire.OPTF_HAS_HIGH_REGS
							if t0 == 0 then
								t1 = mem64[state + sapphire.ST_ARCH]
								if t1 ~= sapphire.ARCH_AARCH64 then
									skip |= sapphire.OPTSKIP_LOWREG
								end
							end
							t0 = mem64[state + sapphire.ST_OPT_DISABLE_MASK]
							skip |= t0
							t0 = mem64[state + sapphire.ST_OPT_ONLY_MASK]
							if t0 ~= 0 then
								t1 = t0
								t1 = ~t1
								skip |= t1
							end
							t0 = mem64[state + sapphire.ST_OPT_SKIPPED]
							t0 |= skip
							mem64[state + sapphire.ST_OPT_SKIPPED] = t0
						end
						goto .pass_lp
					end
				end
			end
			a0 = ctx
			invoke _prepare_opt_liveness
			calls = r0
			.refine:
			a0 = sapphire.OS_ITERS
			a1 = 1
			invoke stats_add
			a0 = ctx
			a1 = calls
			invoke _refine_opt_liveness
			t0 = skip
			t0 &= sapphire.OPTSKIP_PEEPHOLE
			if t0 ~= 0 then
				goto .cfg_fold_pass
			end
			a0 = ctx
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				invoke opt_a64_pass
			else
				invoke opt_x64_pass
			end
			if r0 ~= 0 then
				goto .refresh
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
				.refresh:
				total += r0
				a1 = r0
				a0 = sapphire.OS_PEEPHOLE
				invoke stats_add
				a0 = ctx
				invoke _refresh_opt_cfg
				if r0 ~= 0 then
					goto .refine
				end
				goto .pass_lp
			end
			.cfg_fold_pass:
			// Under --opt max, run basic-block const/copy/zero-store/4-op-fold/dead-def pass (gated by OPTSKIP_CFG_FOLD)
			t0 = skip
			t0 &= sapphire.OPTSKIP_CFG_FOLD
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_OPT_LEVEL]
				if t0 >=u sapphire.OPT_LVL_MAX then
					a0 = ctx
					invoke opt_max_bb.opt_max_bb_pass
					if r0 ~= 0 then
						total += r0
						a1 = r0
						a0 = sapphire.OS_CFG_FOLD
						invoke stats_add
						a0 = ctx
						invoke _refresh_opt_cfg
						if r0 ~= 0 then
							goto .refine
						end
						goto .pass_lp
					end
				end
			end
			.branch_passes:
			// Invert branch-over-jmp (`jcc/b.cc .skip; jmp/b .tgt; .skip:` -> `j!cc/b.!cc .tgt`) under --opt safe & --opt max
			t0 = skip
			t0 &= sapphire.OPTSKIP_BRANCH_INV
			if t0 == 0 then
				a0 = ctx
				invoke opt_invert_branch_over_jmp
				if r0 ~= 0 then
					total += r0
					a1 = r0
					a0 = sapphire.OS_BRANCH_INV
					invoke stats_add
					goto .pass_lp
				end
			end
			// Under --opt max, also run jump threading (gated independently by OPTSKIP_JUMP_THREAD)
			t0 = skip
			t0 &= sapphire.OPTSKIP_JUMP_THREAD
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_OPT_LEVEL]
				if t0 >=u sapphire.OPT_LVL_MAX then
					a0 = ctx
					invoke opt_thread_jumps
					if r0 ~= 0 then
						total += r0
						a1 = r0
						a0 = sapphire.OS_JUMP_THREAD
						invoke stats_add
						goto .pass_lp
					end
				end
			end
			.lowreg:
			t0 = skip
			t0 &= sapphire.OPTSKIP_LOWREG
			if t0 ~= 0 then
				goto .done
			end
			// Final O(N) contract-preserving x86-64 REX-trimming pass (r10/r11 -> dead low volatile reg)
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				a0 = ctx
				invoke opt_x64_lowreg_pass
				if r0 ~= 0 then
					total += r0
					a1 = r0
					a0 = sapphire.OS_LOWREG
					invoke stats_add
				end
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
			t0 = 0
			mem64[state + sapphire.ST_OPT_SKIPPED] = t0
			mem64[state + sapphire.ST_OPT_FACTS] = t0
			t0 = mem64[state + sapphire.ST_OPT_LEVEL]
			if t0 == 0 then
				goto .ret
			end
			t0 = 0
			mem64[state + sapphire.ST_OPT_APPLIED] = t0

			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 ~= sapphire.FMT_OBJECT then
				invoke run_opt_stream
				goto .done_stats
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
			.done_stats:
			t0 = mem64[state + sapphire.ST_OPT_STATS_FLAGS]
			if t0 ~= 0 then
				invoke _print_opt_stats
			end
			.ret:
		end
		ret
	end

align 4
// pass_enabled(arg0=pass_bit) -> ret0=1 if enabled by --opt-disable / --opt-only, else 0
pass_enabled:
	do
		let bit @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[state + sapphire.ST_OPT_DISABLE_MASK]
		t0 &= bit
		if t0 ~= 0 then
			r0 = 0
			ret
		end
		t0 = mem64[state + sapphire.ST_OPT_ONLY_MASK]
		if t0 ~= 0 then
			t0 &= bit
			if t0 == 0 then
				r0 = 0
				ret
			end
		end
		r0 = 1
		ret
	end

align 4
// stats_add(arg0=OS_* field offset, arg1=delta) — no-op unless --opt-stats is active
stats_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let off @ abi.s0, delta @ abi.s1
		t0 = mem64[state + sapphire.ST_OPT_STATS_FLAGS]
		if t0 == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			off = a0
			delta = a1
			t0 = mem64[state + sapphire.ST_OPT_STATS_PTR]
			if t0 == 0 then
				a0 = sapphire.OS_SIZE
				invoke sys.alloc
				t0 = r0
				t1 = 0
				a1 = 0
				while a1 <u sapphire.OS_SIZE do
					mem64[t0 + a1] = t1
					a1 += 8
				end
				mem64[state + sapphire.ST_OPT_STATS_PTR] = t0
			end
			t1 = mem64[t0 + off]
			t1 += delta
			mem64[t0 + off] = t1
		end
		ret
	end

align 4
// _print_opt_stats() — emit concise deterministic pass summary to stderr
_print_opt_stats:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let sp_ptr @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sp_ptr = mem64[state + sapphire.ST_OPT_STATS_PTR]
			a0 = 2
			addr.near @a1, .s_hdr
			invoke sys.write_cstr
			a0 = 2
			a1 = mem64[state + sapphire.ST_OPT_LEVEL]
			invoke sys.write_dec

			a0 = 2
			addr.near @a1, .s_tot
			invoke sys.write_cstr
			a0 = 2
			a1 = mem64[state + sapphire.ST_OPT_APPLIED]
			invoke sys.write_dec

			if sp_ptr ~= 0 then
				a0 = 2
				addr.near @a1, .s_str
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_STREAMS]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_cfg
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_CFG_REBUILDS]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_it
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_ITERS]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_rw
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_REWRITE]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_in
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_INLINE]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_irj
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_INLINE_REJ_SIZE]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_pp
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_PEEPHOLE]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_bi
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_BRANCH_INV]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_jt
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_JUMP_THREAD]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_lr
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_LOWREG]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_cm
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_CMOV]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_rot
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_LOOP_ROT]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_aln
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_LOOP_ALIGN]
				invoke sys.write_dec

				a0 = 2
				addr.near @a1, .s_cf
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_ptr + sapphire.OS_CFG_FOLD]
				invoke sys.write_dec
			end
			a0 = 2
			addr.near @a1, .s_nl
			invoke sys.write_cstr
		end
		ret
	end
.s_hdr: byte "opt-stats: lvl=", 0
.s_tot: byte " total=", 0
.s_str: byte " streams=", 0
.s_cfg: byte " cfg=", 0
.s_it:  byte " iters=", 0
.s_rw:  byte " rewrite=", 0
.s_in:  byte " inline=", 0
.s_irj: byte " inline_rej=", 0
.s_pp:  byte " peep=", 0
.s_bi:  byte " br_inv=", 0
.s_jt:  byte " jthread=", 0
.s_lr:  byte " lowreg=", 0
.s_cm:  byte " cmov=", 0
.s_rot: byte " loop_rot=", 0
.s_aln: byte " loop_align=", 0
.s_cf:  byte " cfg_fold=", 0
.s_nl:  byte 10, 0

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
