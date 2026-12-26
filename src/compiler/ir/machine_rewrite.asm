// src/compiler/ir/machine_rewrite.asm — Machine-Statement Peephole Rewrites
// Replaces fragile text rewrites with precondition-checked rewrites over Sapphire machine statements.
// Only mutates compiler-lowered 64-bit portable instructions (`core_opt.is_opt_sugar != 0`);
// never touches raw handwritten assembly or exact/native blocks.

contract _x64_is_rsp_slot
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _a64_is_sp_slot
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _classify_x64
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _classify_a64
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract rewrite_stmts
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// _x64_is_rsp_slot(arg0=Stmt*, arg1=X86Op*) -> ret0=1 if [rsp+const] 64-bit slot, ret1=const_disp
align 4
_x64_is_rsp_slot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0:32 = mem8[a1 + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_MEM then
				goto .no
			end
			t0 = smem8[a1 + x86_enc.XO_RCLS]
			t1 = -1
			if t0 ~= t1 then
				goto .no
			end
			t0 = mem64[a1 + x86_enc.XO_BASE_CLS]
			if t0 ~= x86_enc.XR_GP64 then
				goto .no
			end
			t0 = mem64[a1 + x86_enc.XO_BASE_NUM]
			if t0 ~= 4 then
				goto .no
			end
			t0:32 = mem8[a1 + x86_enc.XO_IDX_CLS]
			if t0 ~= 0 then
				goto .no
			end
			t0:32 = mem8[a1 + x86_enc.XO_SZHINT]
			if t0 ~= 0 then
				if t0 ~= 8 then
					goto .no
				end
			end
			t1 = mem64[a1 + x86_enc.XO_DISP]
			if t1 == 0 then
				r0 = 1
				r1 = 0
				goto .done
			end
			a1 = t1
			invoke advise.eval_pure_i64
			if r1 == 0 then
				goto .no
			end
			r1 := r0
			r0 = 1
			goto .done
			.no:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// _a64_is_sp_slot(arg0=Stmt*, arg1=A64Op*) -> ret0=1 if [sp, #const] slot, ret1=const_disp
align 4
_a64_is_sp_slot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0:32 = mem16[a1 + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_MEM then
				goto .no
			end
			t0:32 = mem16[a1 + a64_enc.AO_A]
			if t0 ~= a64_enc.AMEM_OFF then
				goto .no
			end
			t0 = mem64[a1 + a64_enc.AO_B]
			if t0 ~= 31 then
				goto .no
			end
			t1 = mem64[a1 + a64_enc.AO_E]
			if t1 == 0 then
				r0 = 1
				r1 = 0
				goto .done
			end
			a1 = t1
			invoke advise.eval_pure_i64
			if r1 == 0 then
				goto .no
			end
			r1 := r0
			r0 = 1
			goto .done
			.no:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// _classify_x64(arg0=Stmt*, arg1=disp_out_ptr) -> ret0=0(other)|1(store64)|2(load64)|3(self_mov64), ret1=rnum
align 4
_classify_x64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, dout @ abi.s1, op0 @ abi.s2, op1 @ abi.s3, rnum @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = a0
			dout = a1
			t0 = mem64[st + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .other
			end
			t1:32 = mem8[t0 + x86_enc.XI_LOCK]
			if t1 ~= 0 then
				goto .other
			end
			t1:32 = mem8[t0 + x86_enc.XI_REP]
			if t1 ~= 0 then
				goto .other
			end
			t1:32 = mem8[t0 + x86_enc.XI_NOPS]
			if t1 ~= 2 then
				goto .other
			end
			op0 = t0
			op0 += x86_enc.XI_OPS
			op1 = op0
			op1 += x86_enc.XO_SIZE
			a0 = mem64[t0 + x86_enc.XI_MNEM]
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 == 0 then
				goto .other
			end
			t0:32 = mem8[op0 + x86_enc.XO_KIND]
			t1:32 = mem8[op1 + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				if t1 == x86_enc.XOP_REG then
					// Preserve 32-bit `mov r32, r32` zero-extension; only eliminate 64-bit self-moves.
					t0 = smem8[op0 + x86_enc.XO_RCLS]
					if t0 ~= x86_enc.XR_GP64 then
						goto .other
					end
					t0 = smem8[op1 + x86_enc.XO_RCLS]
					if t0 ~= x86_enc.XR_GP64 then
						goto .other
					end
					t0:32 = mem8[op0 + x86_enc.XO_RNUM]
					t1:32 = mem8[op1 + x86_enc.XO_RNUM]
					if t0 == t1 then
						r0 = 3
						r1 = t0
						goto .done
					end
					goto .other
				end
				if t1 == x86_enc.XOP_MEM then
					t0 = smem8[op0 + x86_enc.XO_RCLS]
					if t0 ~= x86_enc.XR_GP64 then
						goto .other
					end
					rnum:32 = mem8[op0 + x86_enc.XO_RNUM]
					if rnum == 4 then
						goto .other
					end
					a0 = st
					a1 = op1
					invoke _x64_is_rsp_slot
					if r0 ~= 0 then
						mem64[dout] = r1
						r0 = 2
						r1 = rnum
						goto .done
					end
				end
				goto .other
			end
			if t0 == x86_enc.XOP_MEM then
				if t1 == x86_enc.XOP_REG then
					t0 = smem8[op1 + x86_enc.XO_RCLS]
					if t0 ~= x86_enc.XR_GP64 then
						goto .other
					end
					rnum:32 = mem8[op1 + x86_enc.XO_RNUM]
					if rnum == 4 then
						goto .other
					end
					a0 = st
					a1 = op0
					invoke _x64_is_rsp_slot
					if r0 ~= 0 then
						mem64[dout] = r1
						r0 = 1
						r1 = rnum
						goto .done
					end
				end
			end
			.other:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// _classify_a64(arg0=Stmt*, arg1=disp_out_ptr) -> ret0=0(other)|1(store64)|2(load64)|3(self_mov64), ret1=rnum
align 4
_classify_a64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, dout @ abi.s1, op0 @ abi.s2, op1 @ abi.s3, mn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rnum: u64), align 16
			st = a0
			dout = a1
			t0 = mem64[st + sapphire.SN_ARG1]
			if t0 == 0 then
				goto .other
			end
			t1 = mem64[t0 + a64_enc.AI_NOPS]
			if t1 ~= 2 then
				goto .other
			end
			mn = mem64[t0 + a64_enc.AI_MNEM]
			op0 = t0
			op0 += a64_enc.AI_OPS
			op1 = op0
			op1 += a64_enc.AO_SIZE
			t0:32 = mem16[op0 + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				goto .other
			end
			t0:32 = mem16[op0 + a64_enc.AO_A]
			if t0 ~= a64_enc.RCLS_X then
				goto .other
			end
			t0 = mem64[op0 + a64_enc.AO_B]
			if t0 >=u 31 then
				goto .other
			end
			mem64[stack + frame.rnum] = t0
			a0 = mn
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 ~= 0 then
				t0:32 = mem16[op1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_REG then
					goto .other
				end
				t0:32 = mem16[op1 + a64_enc.AO_A]
				if t0 ~= a64_enc.RCLS_X then
					goto .other
				end
				t0 = mem64[op1 + a64_enc.AO_B]
				t1 = mem64[stack + frame.rnum]
				if t0 == t1 then
					r0 = 3
					r1 = t1
					goto .done
				end
				goto .other
			end
			a0 = mn
			addr.near @a1, advise.m_str
			invoke sys.streq
			if r0 ~= 0 then
				a0 = st
				a1 = op1
				invoke _a64_is_sp_slot
				if r0 ~= 0 then
					mem64[dout] = r1
					r0 = 1
					r1 = mem64[stack + frame.rnum]
					goto .done
				end
				goto .other
			end
			a0 = mn
			addr.near @a1, advise.m_ldr
			invoke sys.streq
			if r0 ~= 0 then
				a0 = st
				a1 = op1
				invoke _a64_is_sp_slot
				if r0 ~= 0 then
					mem64[dout] = r1
					r0 = 2
					r1 = mem64[stack + frame.rnum]
					goto .done
				end
			end
			.other:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// rewrite_stmts() -> ret0=number of machine statements eliminated
align 4
rewrite_stmts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, slen @ abi.s1, arch @ abi.s2, chg @ abi.s3, st @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prev_st: u64, prev_kind: u64, prev_reg: u64, prev_disp: u64, cur_disp: u64), align 16
			slen = mem64[state + sapphire.ST_STMT_LEN]
			arch = mem64[state + sapphire.ST_ARCH]
			chg = 0
			t0 = 0
			mem64[stack + frame.prev_st] = t0
			mem64[stack + frame.prev_kind] = t0
			mem64[stack + frame.prev_reg] = t0
			mem64[stack + frame.prev_disp] = t0
			idx = 0
			while idx <s slen do
				a0 = idx
				invoke core.stmt_ptr
				st = r0
				t0:32 = mem32[st + sapphire.SN_KIND]
				if t0 == sapphire.STMT_ANCHOR then
					idx += 1
					continue
				end
				if t0 ~= sapphire.STMT_INSN then
					t0 = 0
					mem64[stack + frame.prev_st] = t0
					mem64[stack + frame.prev_kind] = t0
					idx += 1
					continue
				end
				a0 = st
				invoke core_opt.is_opt_sugar
				if r0 == 0 then
					t0 = 0
					mem64[stack + frame.prev_st] = t0
					mem64[stack + frame.prev_kind] = t0
					idx += 1
					continue
				end
				a0 = st
				addr_stack @a1, frame.cur_disp
				if arch == sapphire.ARCH_AARCH64 then
					invoke _classify_a64
				else
					invoke _classify_x64
				end
				// Rule 1: Redundant 64-bit self-move elimination
				if r0 == 3 then
					a0 = st
					invoke core_opt.mark_deleted
					chg += 1
					idx += 1
					continue
				end
				// Rule 2: Redundant stack store-then-load forwarding (same slot & reg, adjacent)
				if r0 == 2 then
					t0 = mem64[stack + frame.prev_kind]
					if t0 == 1 then
						t0 = mem64[stack + frame.prev_reg]
						if t0 == r1 then
							t0 = mem64[stack + frame.prev_disp]
							t1 = mem64[stack + frame.cur_disp]
							if t0 == t1 then
								a0 = st
								invoke core_opt.mark_deleted
								chg += 1
								idx += 1
								continue
							end
						end
					end
					t0 = 0
					mem64[stack + frame.prev_st] = t0
					mem64[stack + frame.prev_kind] = t0
					idx += 1
					continue
				end
				// Rule 3: Dead consecutive identical-slot stack store (delete earlier store)
				if r0 == 1 then
					t0 = mem64[stack + frame.prev_kind]
					if t0 == 1 then
						t0 = mem64[stack + frame.prev_disp]
						t1 = mem64[stack + frame.cur_disp]
						if t0 == t1 then
							a0 = mem64[stack + frame.prev_st]
							if a0 ~= 0 then
								invoke core_opt.mark_deleted
								chg += 1
							end
						end
					end
					mem64[stack + frame.prev_st] = st
					t0 = 1
					mem64[stack + frame.prev_kind] = t0
					mem64[stack + frame.prev_reg] = r1
					t0 = mem64[stack + frame.cur_disp]
					mem64[stack + frame.prev_disp] = t0
					idx += 1
					continue
				end
				t0 = 0
				mem64[stack + frame.prev_st] = t0
				mem64[stack + frame.prev_kind] = t0
				idx += 1
			end
			r0 = chg
		end
		ret
	end
