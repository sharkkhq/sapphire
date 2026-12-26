// Portable contracts

contract cc_step_a64_ctrl
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract cc_step_a64_mem
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract cc_step_a64_gen
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

cc_step_a64_ctrl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, mc @ abi.s3
		// 0-stack fast first-char rejection before frame save: only ret/eret*/svc/br/blr/bl/b*/cb*/tb* can match
		t1 = mem64[a0 + advise_contracts.CCC_MNEM]
		t0:32 = mem8[t1]
		match t0
			when 'r', 'e', 's', 'b', 'c', 't' then
			else
				r0 = advise_contracts.CC_ACT_NEXT
				ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			mnem = mem64[ccc + advise_contracts.CCC_MNEM]

			// 1. ret
			a0 = mnem
			addr.near @a1, advise.m_ret
			invoke sys.streq
			if r0 ~= 0 then
				r0 = advise_contracts.CC_ACT_RET
				goto .cac_done
			end

			// 1b. eret / eretaa / eretab (valid terminator in naked/raw_entry contracts; no-fallthrough otherwise)
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_eret
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_cm_eretaa
				invoke sys.streq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_cm_eretab
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 ~= 0 then
					// Hardware eret restores PSTATE/NZCV from SPSR_ELx!
					t1 = 0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t1
					r0 = advise_contracts.CC_ACT_RET
					goto .cac_done
				end
				t1 = 0
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				t1 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t1
				r0 = advise_contracts.CC_ACT_PROP
				goto .cac_done
			end

			// 2. svc
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_svc
			invoke sys.streq
			if r0 ~= 0 then
				a1 = 1
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t0 |= a1
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 == sapphire.ABI_DARWIN_A64 then
					t0 = 1
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
				end
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				invoke advise_contracts.cstate_clear_reg_sym
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cac_done
			end

			// 3. br
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_br
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cac_mech
				end
				r0 = advise_contracts.CC_ACT_JT
				goto .cac_done
			end

			// 4. blr
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_blr
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cac_mech
				end
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				a2 = mem64[st + sapphire.SN_MOD]
				invoke advise_contracts.find_call_contract_at
				if r0 == 0 then
					goto .cac_indir
				end
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t0 |= 1 << 30
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
				goto .cac_bl_have_ct
			end

			// 5. bl
			a0 = mnem
			addr.near @a1, advise.m_bl
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t0 |= 1 << 30
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 1 then
					goto .cac_uncon
				end
				t1 = mem64[ccc + advise_contracts.CCC_OPS]
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_IMM then
					goto .cac_uncon
				end
				a0 = st
				a1 = mem64[t1 + a64_enc.AO_E]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cac_uncon
				end
				a0 := r0
				invoke core.sym_ptr
				a2 = mem64[r0 + sapphire.SM_NAME]
				a1 = mem64[r0 + sapphire.SM_MOD]
				a0 = ccc
				invoke advise_contracts.cc_find_contract_for_sym
				if r0 == 0 then
					goto .cac_uncon
				end
				.cac_bl_have_ct:
				mc = r0
				a0 = ccc
				a1 = mc
				a2 = 0
				invoke contracts_flow.cc_apply_call_effects
				t0 = mem64[mc + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cac_done
			end

			// 6. b
			a0 = mnem
			addr.near @a1, advise.m_b
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 0
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t0
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 1 then
					goto .cac_unres
				end
				t1 = mem64[ccc + advise_contracts.CCC_OPS]
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_IMM then
					goto .cac_unres
				end
				a0 = st
				a1 = mem64[t1 + a64_enc.AO_E]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cac_unres
				end
				mc = r0         // tsid
				t0 = mem64[ccc + advise_contracts.CCC_SYM_IDX]
				if mc ~= t0 then
					a0 = mc
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 == 0 then
						a2 = mem64[r0 + sapphire.SM_NAME]
						a1 = mem64[r0 + sapphire.SM_MOD]
						a0 = ccc
						invoke advise_contracts.cc_find_contract_for_sym
						if r0 ~= 0 then
							mem64[ccc + advise_contracts.CCC_TAIL_CALLEE] = r0
							r0 = advise_contracts.CC_ACT_TAIL
							goto .cac_done
						end
					end
				end
				t0 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
				t1 = mem64[t0 + mc * 8]
				mem64[ccc + advise_contracts.CCC_BR_TGT] = t1
				r0 = advise_contracts.CC_ACT_PROP
				goto .cac_done
			end

			// 7. Conditional branches (b.*, cbz, cbnz, tbz, tbnz)
			t0 = mem8[mnem]
			if t0 == 'b' then
				t1 = mem8[mnem + 1]
				if t1 == '.' then
					goto .cac_cbr
				end
			end
			a0 = mnem
			addr.near @a1, advise.m_cbz
			invoke sys.streq
			if r0 ~= 0 then
				goto .cac_cbr
			end
			a0 = mnem
			addr.near @a1, advise.m_cbnz
			invoke sys.streq
			if r0 ~= 0 then
				goto .cac_cbr
			end
			a0 = mnem
			addr.near @a1, advise.m_tbz
			invoke sys.streq
			if r0 ~= 0 then
				goto .cac_cbr
			end
			a0 = mnem
			addr.near @a1, advise.m_tbnz
			invoke sys.streq
			if r0 == 0 then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cac_done
			end
			.cac_cbr:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 == 0 then
				goto .cac_unres
			end
			t0 -= 1
			t1 = a64_enc.AO_SIZE
			t0 *= t1
			t1 = mem64[ccc + advise_contracts.CCC_OPS]
			t0 += t1
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_IMM then
				goto .cac_unres
			end
			a0 = st
			a1 = mem64[t0 + a64_enc.AO_E]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cac_unres
			end
			t0 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
			t1 = mem64[t0 + r0 * 8]
			mem64[ccc + advise_contracts.CCC_BR_TGT] = t1
			r0 = advise_contracts.CC_ACT_PROP
			goto .cac_done

			.cac_mech:
			a0 = st
			a1 = mem64[mc + 8]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cac_uncon
			end
			a0 := r0
			invoke core.sym_ptr
			a2 = mem64[r0 + sapphire.SM_NAME]
			a1 = mem64[r0 + sapphire.SM_MOD]
			a0 = ccc
			invoke advise_contracts.cc_find_contract_for_sym
			if r0 == 0 then
				goto .cac_uncon
			end
			mnem = r0           // reuse mnem for callee ct
			t0 = mem64[mc]      // 1=call, 2=tail
			a0 = ccc
			a1 = mnem
			if t0 == 1 then
				a2 = 2
			else
				a2 = 5
			end
			invoke contracts_flow.cc_apply_call_effects
			t0 = mem64[mc]      // 1=call, 2=tail
			if t0 == 1 then
				t1 = 1
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t1 |= 1 << 30
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
				r0 = advise_contracts.CC_ACT_PROP
			else
				t1 = 0
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				t0 = mem64[mnem + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					r0 = advise_contracts.CC_ACT_PROP
				else
					r0 = advise_contracts.CC_ACT_RET
				end
			end
			goto .cac_done

			.cac_indir:
			t0 = 0
			mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t0
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
				addr.near @t0, advise_contracts.d_s_ct_indir
				mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
			end
			r0 = advise_contracts.CC_ACT_PROP
			goto .cac_done

			.cac_uncon:
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
				addr.near @t0, advise_contracts.d_s_ct_uncon
				mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
			end
			r0 = advise_contracts.CC_ACT_PROP
			goto .cac_done

			.cac_unres:
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
				addr.near @t0, advise_contracts.d_s_ct_unres
				mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
			end
			r0 = advise_contracts.CC_ACT_PROP
			.cac_done:
		end
		ret
	end

align 4
// cc_step_a64_mem(arg0=ContractCheckCtx*) -> ret0=CC_ACT_PROP or CC_ACT_NEXT
// Handles AArch64 stp, ldp, str/strb/strh/stur, ldr/ldrb/ldrh/ldrsw/ldur, ld1/st1, add/sub sp.
// Deferred contract in src/ (calls uncontracted advise.eval_pure_i64).
cc_step_a64_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, reg_k @ abi.s4
		assert_distinct cnt, t0
		// 0-stack fast first-char rejection: only st*/sub/ld*/add can match
		t1 = mem64[a0 + advise_contracts.CCC_MNEM]
		t0:32 = mem8[t1]
		match t0
			when 's', 'l', 'a' then
			else
				r0 = advise_contracts.CC_ACT_NEXT
				ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off: u64, mmode: u64, s0_off: u64, s1_off: u64, r0v: u64, r1v: u64, step: u64, rcls: u64, rest: u64, tmp: u64), align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			mnem = mem64[ccc + advise_contracts.CCC_MNEM]
			ops = mem64[ccc + advise_contracts.CCC_OPS]

			t0:32 = mem8[mnem]
			if t0:32 == 'a' then
				goto .cam_addsub
			end
			if t0:32 == 'l' then
				goto .cam_ldp
			end

			// 1. stp / stnp
			a0 = mnem
			addr.near @a1, advise.m_stp
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_cm_stnp
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 3 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				t1 = ops
				t1 += advise_contracts.AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				t0 = mem64[t1 + a64_enc.AO_B]
				if t0 ~= 31 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				a1 = mem64[t1 + a64_enc.AO_E]
				r0 = 0
				if a1 ~= 0 then
					a0 = st
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .cam_ncsp
					end
				end
				mem64[stack + frame.off] = r0
				t1 = ops
				t1 += advise_contracts.AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_A]
				mem64[stack + frame.mmode] = t0
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				if t0 == a64_enc.AMEM_PRE then
					a1 = t1
					a1 -= r0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						invoke advise_contracts.cstate_invalidate_below_sp
					end
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					r0 = 0
				end
				t1 -= r0        // slot0_off = eff_depth - off
				mem64[stack + frame.s0_off] = t1
				// Decode r0v, r1v, step (4, 8, or 16)
				t0 = -1
				mem64[stack + frame.r0v] = t0
				mem64[stack + frame.r1v] = t0
				t0 = 8
				mem64[stack + frame.step] = t0
				t0:32 = mem16[ops + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ops + a64_enc.AO_A]
					t1 = mem64[ops + a64_enc.AO_B]
					match t0
						when a64_enc.RCLS_X then
							if t1 <s 31 then
								mem64[stack + frame.r0v] = t1
							end
						when a64_enc.RCLS_W, a64_enc.RCLS_S then
							t0 = 4
							mem64[stack + frame.step] = t0
						when a64_enc.RCLS_D then
							t1 += 100
							mem64[stack + frame.r0v] = t1
						when a64_enc.RCLS_Q then
							t1 += 200
							mem64[stack + frame.r0v] = t1
							t0 = 16
							mem64[stack + frame.step] = t0
					end
				end
				reg_k = ops
				reg_k += a64_enc.AO_SIZE
				t0:32 = mem16[reg_k + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[reg_k + a64_enc.AO_A]
					t1 = mem64[reg_k + a64_enc.AO_B]
					match t0
						when a64_enc.RCLS_X then
							if t1 <s 31 then
								mem64[stack + frame.r1v] = t1
							end
						when a64_enc.RCLS_D then
							t1 += 100
							mem64[stack + frame.r1v] = t1
						when a64_enc.RCLS_Q then
							t1 += 200
							mem64[stack + frame.r1v] = t1
							t0 = 16
							mem64[stack + frame.step] = t0
					end
				end
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = mem64[stack + frame.s0_off]
				a2 = mem64[stack + frame.step]
				a2 <<= 1
				invoke advise_contracts.cstate_invalidate_range
				a2 = mem64[stack + frame.r0v]
				if a2 >=s 0 then
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = mem64[stack + frame.s0_off]
					invoke advise_contracts.cstate_save_slot
				end
				a2 = mem64[stack + frame.r1v]
				if a2 >=s 0 then
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = mem64[stack + frame.s0_off]
					t0 = mem64[stack + frame.step]
					a1 -= t0
					invoke advise_contracts.cstate_save_slot
				end
				t0 = mem64[stack + frame.mmode]
				if t0 == a64_enc.AMEM_POST then
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					t0 = mem64[stack + frame.off]
					a1 = t1
					a1 -= t0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						invoke advise_contracts.cstate_invalidate_below_sp
					end
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cam_done
			end

			.cam_ldp:
			// 2. ldp
			a0 = mnem
			addr.near @a1, advise.m_ldp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 3 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				t1 = ops
				t1 += advise_contracts.AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				t0 = mem64[t1 + a64_enc.AO_B]
				if t0 ~= 31 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				a1 = mem64[t1 + a64_enc.AO_E]
				r0 = 0
				if a1 ~= 0 then
					a0 = st
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .cam_ncsp
					end
				end
				mem64[stack + frame.off] = r0
				t1 = ops
				t1 += advise_contracts.AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_A]
				mem64[stack + frame.mmode] = t0
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				if t0 == a64_enc.AMEM_PRE then
					a1 = t1
					a1 -= r0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						invoke advise_contracts.cstate_invalidate_below_sp
					end
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					r0 = 0
				elseif t0 == a64_enc.AMEM_POST then
					r0 = 0
				end
				t1 -= r0        // base_slot_off
				mem64[stack + frame.s0_off] = t1
				t0 = 8
				t1:32 = mem16[ops + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_REG then
					t1:32 = mem16[ops + a64_enc.AO_A]
					if t1 == a64_enc.RCLS_Q then
						t0 = 16
					end
				end
				mem64[stack + frame.step] = t0
				reg_k = 0
				while reg_k <s 2 do
					t0 = a64_enc.AO_SIZE
					t1 = reg_k
					t1 *= t0
					t1 += ops
					t0:32 = mem16[t1 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0:32 = mem16[t1 + a64_enc.AO_A]
						cnt = mem64[t1 + a64_enc.AO_B]
						mem64[stack + frame.rcls] = t0
						mem64[stack + frame.tmp] = cnt
						a1 = mem64[stack + frame.step]
						a1 *= reg_k
						t1 = mem64[stack + frame.s0_off]
						t1 -= a1
						mem64[stack + frame.s1_off] = t1
						match t0
							when a64_enc.RCLS_X then
								if cnt <s 31 then
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									a1 = t1
									a2 = cnt
									invoke advise_contracts.cstate_try_restore
									if r0 == 0 then
										cnt = mem64[stack + frame.tmp]
										goto .cam_ldp_w
									end
								end
							when a64_enc.RCLS_W then
								.cam_ldp_w:
								if cnt <s 31 then
									t0 = 1
									if_arch aarch64
										lsl @t0, @t0, @cnt
									elseif_arch x86
										shl @t0, cl
									end
									t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
									t1 |= t0
									mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
									t1 = ccc
									t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
									a0 = 0
									mem64[t1 + cnt * 8] = a0
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									a1 = t0
									a2 = 0
									invoke advise_contracts.cstate_define
								end
							when a64_enc.RCLS_D, a64_enc.RCLS_Q then
								a0 = ccc
								a0 += advise_contracts.CCC_CUR
								a1 = mem64[stack + frame.s1_off]
								a2 = cnt
								t1 = mem64[stack + frame.rcls]
								if t1 == a64_enc.RCLS_Q then
									a2 += 200
								else
									a2 += 100
								end
								invoke advise_contracts.cstate_try_restore
								if r0 == 0 then
									cnt = mem64[stack + frame.tmp]
									t0 = 1
									if_arch aarch64
										lsl @t0, @t0, @cnt
									elseif_arch x86
										shl @t0, cl
									end
									t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
									t1 |= t0
									mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									a1 = 0
									a2 = t0
									invoke advise_contracts.cstate_define
								end
							when a64_enc.RCLS_S then
								t0 = 1
								if_arch aarch64
									lsl @t0, @t0, @cnt
								elseif_arch x86
									shl @t0, cl
								end
								t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
								t1 |= t0
								mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1
						end
					end
					reg_k += 1
				end
				t0 = mem64[stack + frame.mmode]
				if t0 == a64_enc.AMEM_POST then
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					t0 = mem64[stack + frame.off]
					a1 = t1
					a1 -= t0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						invoke advise_contracts.cstate_invalidate_below_sp
					end
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cam_done
			end

			// 3. str / strb / strh / stur / sturb / sturh / stlr / stlrb / stlrh
			t0 = 0
			mem64[stack + frame.step] = t0          // 0=derive from op0 RCLS, 1=byte, 2=half
			a0 = mnem
			addr.near @a1, advise.m_str
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, advise.m_stur
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_stlr
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			t0 = 1
			mem64[stack + frame.step] = t0
			a0 = mnem
			addr.near @a1, advise.m_strb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_sturb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_stlrb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			t0 = 2
			mem64[stack + frame.step] = t0
			a0 = mnem
			addr.near @a1, advise.m_strh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_sturh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_stlrh
			invoke sys.streq
			if r0 ~= 0 then
				.cam_is_str:
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 2 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				reg_k = ops
				reg_k += a64_enc.AO_SIZE
				t0:32 = mem16[reg_k + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				t0 = mem64[reg_k + a64_enc.AO_B]
				if t0 == 31 then
					t0:32 = mem16[reg_k + a64_enc.AO_A]
					mem64[stack + frame.mmode] = t0
					if t0 == a64_enc.AMEM_REG then
						t0 = 0
						mem32[ccc + advise_contracts.CCC_CUR + advise.CS_NSLOTS] = t0:32
						r0 = advise_contracts.CC_ACT_PROP
						goto .cam_done
					end
					if t0 == a64_enc.AMEM_POST_REG then
						t0 = 0
						mem32[ccc + advise_contracts.CCC_CUR + advise.CS_NSLOTS] = t0:32
						goto .cam_ncsp
					end
					a1 = mem64[reg_k + a64_enc.AO_E]
					r0 = 0
					if a1 ~= 0 then
						a0 = st
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .cam_ncsp
						end
					end
					mem64[stack + frame.off] = r0
					t0 = mem64[stack + frame.mmode]
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					if t0 == a64_enc.AMEM_PRE then
						a1 = t1
						a1 -= r0
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_invalidate_below_sp
						end
						t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
						r0 = 0
					end
					t1 -= r0
					mem64[stack + frame.s0_off] = t1
					a0 = mnem
					addr.near @a1, advise.m_str
					invoke sys.streq
					if r0 == 0 then
						a0 = mnem
						addr.near @a1, advise.m_stur
						invoke sys.streq
					end
					if r0 ~= 0 then
						t0:32 = mem16[ops + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[ops + a64_enc.AO_A]
							t1 = mem64[ops + a64_enc.AO_B]
							match t0
								when a64_enc.RCLS_X then
									if t1 <s 31 then
										a0 = ccc
										a0 += advise_contracts.CCC_CUR
										a1 = mem64[stack + frame.s0_off]
										a2 = t1
										invoke advise_contracts.cstate_save_slot
										goto .cam_str_post
									end
								when a64_enc.RCLS_D then
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t1
									a2 += 100
									invoke advise_contracts.cstate_save_slot
									goto .cam_str_post
								when a64_enc.RCLS_Q then
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t1
									a2 += 200
									invoke advise_contracts.cstate_save_slot
									goto .cam_str_post
							end
						end
					end
					a2 = mem64[stack + frame.step]
					if a2 == 0 then
						a2 = 8
						t0:32 = mem16[ops + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[ops + a64_enc.AO_A]
							match t0
								when a64_enc.RCLS_Q then
									a2 = 16
								when a64_enc.RCLS_W, a64_enc.RCLS_S then
									a2 = 4
								when a64_enc.RCLS_H then
									a2 = 2
								when a64_enc.RCLS_B then
									a2 = 1
							end
						end
					end
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = mem64[stack + frame.s0_off]
					invoke advise_contracts.cstate_invalidate_range
					.cam_str_post:
					t0 = mem64[stack + frame.mmode]
					if t0 == a64_enc.AMEM_POST then
						t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
						t0 = mem64[stack + frame.off]
						a1 = t1
						a1 -= t0
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_invalidate_below_sp
						end
					end
					r0 = advise_contracts.CC_ACT_PROP
					goto .cam_done
				end
				// Non-SP store: check callback-typed struct field
				a1 = mem64[reg_k + a64_enc.AO_E]
				if a1 ~= 0 then
					a0 = st
					invoke advise_contracts.find_cb_field_for_expr
					if r0 ~= 0 then
						a0 := r0
						a1 = 0
						t0:32 = mem16[ops + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[ops + a64_enc.AO_A]
							if t0 == a64_enc.RCLS_X then
								t1 = mem64[ops + a64_enc.AO_B]
								if t1 == 31 then
									a1 = 1
								else
									t0 = ccc
									t0 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
									a1 = mem64[t0 + t1 * 8]
								end
							end
						end
						invoke advise_contracts.verify_cb_store
						if r0 == 1 then
							t0 = 4
							mem64[ccc + advise_contracts.CCC_VAL_ERR] = t0
						elseif r0 ~= 0 then
							t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
							if t0 == 0 then
								t0 = 1
								mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
								t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
								mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
								addr.near @t0, advise_contracts.d_s_ct_cb_unp
								mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
							end
						end
					end
				end
				t0:32 = mem16[reg_k + a64_enc.AO_A]
				if t0 == a64_enc.AMEM_PRE then
					goto .cam_str_wb
				end
				if t0 == a64_enc.AMEM_POST then
					.cam_str_wb:
					cnt = mem64[reg_k + a64_enc.AO_B]
					t0 = 1
					if_arch aarch64
						lsl @t0, @t0, @cnt
					elseif_arch x86
						shl @t0, cl
					end
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
					t1 |= t0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
					t1 = ccc
					t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1 + cnt * 8] = a0
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cam_done
			end

			// 4. ldr / ldrb / ldrh / ldrsb / ldrsh / ldrsw / ldur
			a0 = mnem
			addr.near @a1, advise.m_ldr
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldrb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldrh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_ldrsb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_cm_ldrsh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldrsw
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldur
			invoke sys.streq
			if r0 ~= 0 then
				.cam_is_ldr:
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 2 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				reg_k = ops
				reg_k += a64_enc.AO_SIZE
				t0:32 = mem16[reg_k + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cam_done
				end
				t0 = -1
				mem64[stack + frame.r0v] = t0       // rn
				mem64[stack + frame.r1v] = t0       // vn
				t0 = 0
				mem64[stack + frame.rcls] = t0
				mem64[stack + frame.rest] = t0
				t0:32 = mem16[ops + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ops + a64_enc.AO_A]
					t1 = mem64[ops + a64_enc.AO_B]
					mem64[stack + frame.rcls] = t0
					match t0
						when a64_enc.RCLS_X, a64_enc.RCLS_W then
							if t1 <s 31 then
								mem64[stack + frame.r0v] = t1
							end
						else
							if t0 >=s a64_enc.RCLS_B then
								if t0 <=s a64_enc.RCLS_Q then
									mem64[stack + frame.r1v] = t1
								end
							end
					end
				end
				t0 = mem64[reg_k + a64_enc.AO_B]
				if t0 == 31 then
					t0:32 = mem16[reg_k + a64_enc.AO_A]
					mem64[stack + frame.mmode] = t0
					if t0 == a64_enc.AMEM_REG then
						goto .cam_ldr_def
					end
					if t0 == a64_enc.AMEM_POST_REG then
						goto .cam_ldr_def
					end
					a1 = mem64[reg_k + a64_enc.AO_E]
					r0 = 0
					if a1 ~= 0 then
						a0 = st
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .cam_ncsp
						end
					end
					mem64[stack + frame.off] = r0
					t0 = mem64[stack + frame.mmode]
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					if t0 == a64_enc.AMEM_PRE then
						a1 = t1
						a1 -= r0
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_invalidate_below_sp
						end
						t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
						r0 = 0
					elseif t0 == a64_enc.AMEM_POST then
						r0 = 0
					end
					t1 -= r0
					mem64[stack + frame.s0_off] = t1
					a0 = mnem
					addr.near @a1, advise.m_ldr
					invoke sys.streq
					if r0 == 0 then
						a0 = mnem
						addr.near @a1, advise.m_ldur
						invoke sys.streq
					end
					if r0 ~= 0 then
						t0 = mem64[stack + frame.r0v]
						t1 = mem64[stack + frame.rcls]
						if t0 >=s 0 then
							if t1 == a64_enc.RCLS_X then
								a0 = ccc
								a0 += advise_contracts.CCC_CUR
								a1 = mem64[stack + frame.s0_off]
								a2 = t0
								invoke advise_contracts.cstate_try_restore
								mem64[stack + frame.rest] = r0
							end
						else
							t0 = mem64[stack + frame.r1v]
							if t0 >=s 0 then
								if t1 == a64_enc.RCLS_D then
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t0
									a2 += 100
									invoke advise_contracts.cstate_try_restore
									mem64[stack + frame.rest] = r0
								elseif t1 == a64_enc.RCLS_Q then
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t0
									a2 += 200
									invoke advise_contracts.cstate_try_restore
									mem64[stack + frame.rest] = r0
								end
							end
						end
					end
					t0 = mem64[stack + frame.mmode]
					if t0 == a64_enc.AMEM_POST then
						t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
						t0 = mem64[stack + frame.off]
						a1 = t1
						a1 -= t0
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_invalidate_below_sp
						end
					end
				else
					t1:32 = mem16[reg_k + a64_enc.AO_A]
					if t1 == a64_enc.AMEM_PRE then
						goto .cam_ldr_wb
					end
					if t1 == a64_enc.AMEM_POST then
						.cam_ldr_wb:
						cnt = t0
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
						t1 |= t0
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
						t1 = ccc
						t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + cnt * 8] = a0
					end
				end
				.cam_ldr_def:
				t0 = mem64[stack + frame.rest]
				if t0 == 0 then
					cnt = mem64[stack + frame.r0v]
					if cnt >=s 0 then
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
						t1 |= t0
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
						t1 = ccc
						t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + cnt * 8] = a0
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						a1 = t0
						a2 = 0
						invoke advise_contracts.cstate_define
					end
					cnt = mem64[stack + frame.r1v]
					if cnt >=s 0 then
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
						t1 |= t0
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						a1 = 0
						a2 = t0
						invoke advise_contracts.cstate_define
					end
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cam_done
			end

			// 5. ld1..4 / ld1r..4r / st1..4
			a0 = 0
			t0:32 = mem8[mnem]
			t1:32 = mem8[mnem + 1]
			if t0:32 == 'l' then
				if t1:32 == 'd' then
					a0 = 1
				end
			elseif t0:32 == 's' then
				if t1:32 == 't' then
					a0 = 2
				end
			end
			if a0 ~= 0 then
				t0:32 = mem8[mnem + 2]
				if t0:32 >=u '1' then
					if t0:32 <=u '4' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cam_ldst1
						end
						if a0 == 1 then
							if t1:32 == 'r' then
								t1:32 = mem8[mnem + 4]
								if t1:32 == 0 then
									.cam_ldst1:
									t0 = mem64[ccc + advise_contracts.CCC_NOPS]
									if t0 ~= 2 then
										r0 = advise_contracts.CC_ACT_NEXT
										goto .cam_done
									end
									t0:32 = mem16[ops + a64_enc.AO_KIND]
									if t0 ~= a64_enc.AOP_VLIST then
										r0 = advise_contracts.CC_ACT_NEXT
										goto .cam_done
									end
									t0:32 = mem8[mnem]
									if t0:32 == 'l' then
										a1:32 = mem16[ops + a64_enc.AO_A]      // first
										a2 = mem64[ops + a64_enc.AO_B]      // count
										reg_k = 0                           // acc mask
										while a2 ~= 0 do
											cnt = a1
											cnt &= 31
											t0 = 1
											if_arch aarch64
												lsl @t0, @t0, @cnt
											elseif_arch x86
												shl @t0, cl
											end
											reg_k |= t0
											a1 += 1
											a2 -= 1
										end
										t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
										t0 |= reg_k
										mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t0
										a0 = ccc
										a0 += advise_contracts.CCC_CUR
										a1 = 0
										a2 = reg_k
										invoke advise_contracts.cstate_define
									end
									reg_k = ops
									reg_k += a64_enc.AO_SIZE
									t0:32 = mem16[reg_k + a64_enc.AO_KIND]
									if t0 == a64_enc.AOP_MEM then
										t0:32 = mem16[reg_k + a64_enc.AO_A]
										if t0 == a64_enc.AMEM_POST then
											goto .cam_ld1_wb
										end
										if t0 == a64_enc.AMEM_POST_REG then
											.cam_ld1_wb:
											cnt = mem64[reg_k + a64_enc.AO_B]
											if cnt <s 31 then
												t0 = 1
												if_arch aarch64
													lsl @t0, @t0, @cnt
												elseif_arch x86
													shl @t0, cl
												end
												t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
												t1 |= t0
												mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
											end
										end
									end
									r0 = advise_contracts.CC_ACT_PROP
									goto .cam_done
								end
							end
						end
					end
				end
			end

			.cam_addsub:
			// 6. add/sub sp, sp, #imm
			a0 = mnem
			addr.near @a1, advise.m_add
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_spadj
			end
			a0 = mnem
			addr.near @a1, advise.m_sub
			invoke sys.streq
			if r0 == 0 then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cam_done
			end
			.cam_spadj:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 ~= 3 then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cam_done
			end
			t0:32 = mem16[ops + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cam_done
			end
			t0:32 = mem16[ops + a64_enc.AO_A]
			if t0 ~= a64_enc.RCLS_SP then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cam_done
			end
			t1 = ops
			t1 += a64_enc.AO_SIZE
			t0:32 = mem16[t1 + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				goto .cam_dynsp
			end
			t0:32 = mem16[t1 + a64_enc.AO_A]
			if t0 ~= a64_enc.RCLS_SP then
				// Allow `add/sub sp, x0..x30, #imm` with explicit `// advise:stack-reset [N]` in raw_entry/naked
				if t0 == a64_enc.RCLS_X then
					t0 = mem64[t1 + a64_enc.AO_B]
					if t0 <s 31 then
						t1 = ops
						t1 += advise_contracts.AO_SIZE_2
						t0:32 = mem16[t1 + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_IMM then
							a0 = st
							a1 = mem64[t1 + a64_enc.AO_E]
							invoke advise.eval_pure_i64
							if r1 ~= 0 then
								a0 = ccc
								invoke advise_contracts.try_apply_stack_reset
								if r0 ~= 0 then
									r0 = advise_contracts.CC_ACT_PROP
									goto .cam_done
								end
							end
						end
					end
				end
				goto .cam_dynsp
			end
			t1 = ops
			t1 += advise_contracts.AO_SIZE_2
			t0:32 = mem16[t1 + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_IMM then
				goto .cam_dynsp
			end
			a0 = st
			a1 = mem64[t1 + a64_enc.AO_E]
			invoke advise.eval_pure_i64
			if r1 == 0 then
				goto .cam_dynsp
			end
			mem64[stack + frame.off] = r0
			a0 = mnem
			addr.near @a1, advise.m_sub
			invoke sys.streq
			t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
			t0 = mem64[stack + frame.off]
			a1 = t1
			if r0 ~= 0 then
				a1 += t0
			else
				a1 -= t0
			end
			mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
			if a1 <s t1 then
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				invoke advise_contracts.cstate_invalidate_below_sp
			end
			r0 = advise_contracts.CC_ACT_PROP
			goto .cam_done

			.cam_dynsp:
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
				addr.near @t0, advise_contracts.d_s_ct_dynsp
				mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
			end
			r0 = advise_contracts.CC_ACT_PROP
			goto .cam_done

			.cam_ncsp:
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
				addr.near @t0, advise_contracts.d_s_ct_ncsp
				mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
			end
			r0 = advise_contracts.CC_ACT_PROP
			.cam_done:
		end
		ret
	end

align 4
// cc_step_a64_gen(arg0=ContractCheckCtx*)
// Handles general AArch64 flag/dst/adr/mov/pair_chk effects.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_a64_gen:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, ptr @ abi.s4
		assert_distinct cnt, t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_reg: u64, tmp_sym: u64), align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			mnem = mem64[ccc + advise_contracts.CCC_MNEM]
			ops = mem64[ccc + advise_contracts.CCC_OPS]

			// Ultra-hot inline fast-path for ~90% of AArch64 GP ops (bypasses 17+37+19=73 table scans!)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'v' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						elseif t1:32 == 'z' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						elseif t1:32 == 'k' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						end
					end
				end
			elseif t0:32 == 'a' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'd' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'd' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				elseif t1:32 == 'n' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'd' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 's' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'u' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'b' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 'l' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'd' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						elseif t1:32 == 'b' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						elseif t1:32 == 'h' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						end
					end
				elseif t1:32 == 's' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'l' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					elseif t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 'c' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'm' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'p' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cag_done
						end
					end
				end
			elseif t0:32 == 'o' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'r' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 'e' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			end

			// Flag-setting AArch64 instructions (first-char gate: only c/t/a/s/n/b/f can set NZCV)
			match t0
				when 'c', 't', 'a', 's', 'n', 'b', 'f' then
					addr.near @ptr, advise_contracts.d_ca_flg_tbl
					.wlp_9:
					a1 = mem64[ptr]
					if a1 == 0 then
						goto .cag_nodst
					end
					addr.near @t0, advise_contracts.d_ca_flg_tbl
					a1 += t0
					ptr += 8
					t0:32 = mem8[mnem]
					t1:32 = mem8[a1]
					if t0:32 == t1:32 then
						a0 = mnem
						invoke sys.streq
						if r0 ~= 0 then
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cag_nodst
						end
					end
					goto .wlp_9
				else
			end

			.cag_nodst:
			// msr nzcv, Xn modifies NZCV condition flags (and writes no GP reg)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t0:32 = mem8[mnem + 1]
				if t0:32 == 's' then
					a0 = mnem
					addr.near @a1, advise_contracts.d_cm_msr
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[ccc + advise_contracts.CCC_NOPS]
						if t0 >=s 1 then
							t0:32 = mem16[ops + a64_enc.AO_KIND]
							if t0 == a64_enc.AOP_REG then
								t0:32 = mem16[ops + a64_enc.AO_A]
								if t0 == a64_enc.RCLS_SYS then
									t0 = mem64[ops + a64_enc.AO_B]
									movi @t1, 0x5a10
									if t0 == t1 then
										t0 = 1
										mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
									end
								end
							end
						end
						goto .cag_done
					end
				end
			end
			addr.near @ptr, advise_contracts.d_ca_nodst_tbl
			.wlp_10:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cag_lse
			end
			addr.near @t0, advise_contracts.d_ca_nodst_tbl
			a1 += t0
			ptr += 8
			t0:32 = mem8[mnem]
			t1:32 = mem8[a1]
			if t0:32 == t1:32 then
				a0 = mnem
				invoke sys.streq
				if r0 ~= 0 then
					goto .cag_pair
				end
			end
			goto .wlp_10

			.cag_lse:
			// LSE atomics: st<op>* (no dst), ld<op>*/swp* (dst=o1), casp* (dst=o0,o1), cas* (dst=o0)
			// Fast first-char gate: only c/s/l can match LSE atomics
			t0:32 = mem8[mnem]
			match t0
				when 'c', 's', 'l' then
				else
					goto .cag_do_dst
			end
			addr.near @ptr, advise_contracts.d_ca_lse_tbl
			.cag_lse_lp:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cag_do_dst
			end
			addr.near @t0, advise_contracts.d_ca_lse_tbl
			a1 += t0
			a0 = mnem
			repeat
				t0:32 = mem8[a1]
				if t0:32 == 0 then
					goto .cag_lse_pfx
				end
				t1:32 = mem8[a0]
				if t0:32 ~= t1:32 then
					break
				end
				a1 += 1
				a0 += 1
			until t0:32 == 0
			ptr += 16
			goto .cag_lse_lp

			.cag_lse_pfx:
			a2 = mem64[ptr + 8]         // kind: 1=cas, 2=casp, 3=ldop/swp, 4=stop
			if a2 ~= 4 then
				t0:32 = mem8[a0]
				if t0:32 == 'a' then
					a0 += 1
				end
			end
			t0:32 = mem8[a0]
			if t0:32 == 'l' then
				a0 += 1
			end
			if a2 ~= 2 then
				t0:32 = mem8[a0]
				if t0:32 == 'b' then
					a0 += 1
				elseif t0:32 == 'h' then
					a0 += 1
				end
			end
			t0:32 = mem8[a0]
			if t0:32 ~= 0 then
				goto .cag_do_dst
			end
			if a2 == 4 then
				// st<op>*: Rs is read-only, no GP register written
				goto .cag_done
			end
			if a2 == 1 then
				// cas*: o0 (Rs) written -> handled by .cag_do_dst
				goto .cag_do_dst
			end
			// kind 2 (casp*) or kind 3 (ld<op>*/swp*): mark o1 written
			mem64[stack + frame.dst_reg] = a2
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 >=s 2 then
				ptr = ops
				ptr += a64_enc.AO_SIZE
				t0:32 = mem16[ptr + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ptr + a64_enc.AO_A]
					cnt = mem64[ptr + a64_enc.AO_B]
					if t0 == a64_enc.RCLS_X then
						goto .cag_lse_o1
					end
					if t0 == a64_enc.RCLS_W then
						.cag_lse_o1:
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
							t1 |= t0
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + cnt * 8] = a0
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							a1 = t0
							a2 = 0
							invoke advise_contracts.cstate_define
						end
					end
				end
			end
			t0 = mem64[stack + frame.dst_reg]
			if t0 == 3 then
				// ld<op>*/swp*: o0 (Rs) is read-only; done
				goto .cag_done
			end
			// casp*: fall through to .cag_do_dst to also mark o0 (Rs) written

			.cag_do_dst:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 == 0 then
				goto .cag_pair
			end
			t0:32 = mem16[ops + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				goto .cag_pair
			end
			t0:32 = mem16[ops + a64_enc.AO_A]
			cnt = mem64[ops + a64_enc.AO_B]
			if t0 == a64_enc.RCLS_SP then
				// Allow `mov sp, x0..x30` with explicit `// advise:stack-reset [N]` in raw_entry/naked
				t1 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t1 == 2 then
					a0 = mnem
					addr.near @a1, advise.m_mov
					invoke sys.streq
					if r0 ~= 0 then
						t1 = ops
						t1 += a64_enc.AO_SIZE
						t0:32 = mem16[t1 + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[t1 + a64_enc.AO_A]
							if t0 == a64_enc.RCLS_X then
								t0 = mem64[t1 + a64_enc.AO_B]
								if t0 <s 31 then
									a0 = ccc
									invoke advise_contracts.try_apply_stack_reset
									if r0 ~= 0 then
										goto .cag_done
									end
								end
							end
						end
					end
				end
				goto .cag_dynsp
			end
			if t0 == a64_enc.RCLS_WSP then
				.cag_dynsp:
				t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
					t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
					mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
					addr.near @t0, advise_contracts.d_s_ct_dynsp
					mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
				end
				goto .cag_done
			end
			if t0 == a64_enc.RCLS_X then
				goto .cag_dst_gp
			end
			if t0 == a64_enc.RCLS_W then
				.cag_dst_gp:
				if cnt >=s 31 then
					goto .cag_pair
				end
				mem64[stack + frame.dst_reg] = cnt
				t0 = 1
				if_arch aarch64
					lsl @t0, @t0, @cnt
				elseif_arch x86
					shl @t0, cl
				end
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t1 |= t0
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = t0
				a2 = 0
				invoke advise_contracts.cstate_define
				// Update CS_REG_SYM[dst] for adr/adrp/add-lo12/mov, otherwise clear
				t0 = mem64[stack + frame.dst_reg]
				t1 = ccc
				t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
				a2 = mem64[t1 + t0 * 8]                 // save previous CS_REG_SYM[dst]
				a0 = 0
				mem64[t1 + t0 * 8] = a0
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 == 3 then
					// Preserve CS_REG_SYM[dst] across `add Xd, Xd, lo12(sym) | ((sym) & 0xfff)` after `adrp Xd, sym`
					if a2 >=u 2 then
						mem64[stack + frame.tmp_sym] = a2
						a0 = mnem
						addr.near @a1, advise.m_add
						invoke sys.streq
						if r0 ~= 0 then
							ptr = ops
							ptr += a64_enc.AO_SIZE
							t0:32 = mem16[ptr + a64_enc.AO_KIND]
							if t0 == a64_enc.AOP_REG then
								t0:32 = mem16[ptr + a64_enc.AO_A]
								if t0 == a64_enc.RCLS_X then
									t0 = mem64[ptr + a64_enc.AO_B]
									t1 = mem64[stack + frame.dst_reg]
									if t0 == t1 then
										ptr += a64_enc.AO_SIZE
										t0:32 = mem16[ptr + a64_enc.AO_KIND]
										if t0 == a64_enc.AOP_IMM then
											a1 = mem64[ptr + a64_enc.AO_E]
											t0:32 = mem32[a1 + sapphire.EX_KIND]
											if t0 == sapphire.EXPR_RELOC then
												t1:32 = mem32[a1 + sapphire.EX_OP]
												if t1 == sapphire.RELOC_OP_LO12 then
													a1 = mem64[a1 + sapphire.EX_A]
													a0 = st
													invoke advise.resolve_expr_to_label_sym
													if r0 >=s 0 then
														r0 += 2
														t1 = mem64[stack + frame.tmp_sym]
														if r0 == t1 then
															t0 = mem64[stack + frame.dst_reg]
															t1 = ccc
															t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
															mem64[t1 + t0 * 8] = r0
														end
													end
												end
											elseif t0 == sapphire.EXPR_BINARY then
												t1:32 = mem32[a1 + sapphire.EX_OP]
												if t1 == sapphire.TOK_AMP then
													a1 = mem64[a1 + sapphire.EX_A]
													a0 = st
													invoke advise.resolve_expr_to_label_sym
													if r0 >=s 0 then
														r0 += 2
														t1 = mem64[stack + frame.tmp_sym]
														if r0 == t1 then
															t0 = mem64[stack + frame.dst_reg]
															t1 = ccc
															t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
															mem64[t1 + t0 * 8] = r0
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
					goto .cag_pair
				end
				if t0 ~= 2 then
					goto .cag_pair
				end
				a0 = mnem
				addr.near @a1, advise_contracts.d_cm_adr
				invoke sys.streq
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_cm_adrp
					invoke sys.streq
				end
				if r0 ~= 0 then
					ptr = ops
					ptr += a64_enc.AO_SIZE
					t0:32 = mem16[ptr + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_IMM then
						a0 = st
						a1 = mem64[ptr + a64_enc.AO_E]
						invoke advise.resolve_expr_to_label_sym
						if r0 >=s 0 then
							r0 += 2
							t0 = mem64[stack + frame.dst_reg]
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							mem64[t1 + t0 * 8] = r0
						end
					end
					goto .cag_pair
				end
				a0 = mnem
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 ~= 0 then
					ptr = ops
					ptr += a64_enc.AO_SIZE
					t0:32 = mem16[ptr + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0:32 = mem16[ptr + a64_enc.AO_A]
						if t0 == a64_enc.RCLS_X then
							t0 = mem64[ptr + a64_enc.AO_B]
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							if t0 == 31 then
								a0 = 1
							else
								a0 = mem64[t1 + t0 * 8]
							end
							t0 = mem64[stack + frame.dst_reg]
							mem64[t1 + t0 * 8] = a0
						end
					elseif t0 == a64_enc.AOP_IMM then
						a0 = st
						a1 = mem64[ptr + a64_enc.AO_E]
						invoke advise.eval_pure_i64
						if r1 ~= 0 then
							if r0 == 0 then
								t0 = mem64[stack + frame.dst_reg]
								t1 = ccc
								t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
								a0 = 1
								mem64[t1 + t0 * 8] = a0
							end
						end
					end
				end
				goto .cag_pair
			end
			if t0 >=s a64_enc.RCLS_B then
				if t0 <=s a64_enc.RCLS_V then
					t0 = 1
					if_arch aarch64
						lsl @t0, @t0, @cnt
					elseif_arch x86
						shl @t0, cl
					end
					t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
					t1 |= t0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = 0
					a2 = t0
					invoke advise_contracts.cstate_define
				end
			end

			.cag_pair:
			// Non-SP stp/ldp/ldnp/ldxp/ldaxp/ldpsw pre/post base update & 2nd loaded reg
			a0 = mnem
			addr.near @a1, advise.m_stp
			invoke sys.streq
			if r0 ~= 0 then
				goto .cag_pc_wb
			end
			addr.near @ptr, advise_contracts.d_ca_pair_ld_tbl
			.wlp_pair_ld:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cag_done
			end
			addr.near @t0, advise_contracts.d_ca_pair_ld_tbl
			a1 += t0
			ptr += 8
			a0 = mnem
			invoke sys.streq
			if r0 ~= 0 then
				goto .cag_pc_ld
			end
			goto .wlp_pair_ld
			.cag_pc_ld:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 >=s 2 then
				ptr = ops
				ptr += a64_enc.AO_SIZE
				t0:32 = mem16[ptr + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ptr + a64_enc.AO_A]
					cnt = mem64[ptr + a64_enc.AO_B]
					if t0 == a64_enc.RCLS_X then
						goto .cag_pc_lgp
					end
					if t0 == a64_enc.RCLS_W then
						.cag_pc_lgp:
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
							t1 |= t0
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + cnt * 8] = a0
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							a1 = t0
							a2 = 0
							invoke advise_contracts.cstate_define
						end
					elseif t0 >=s a64_enc.RCLS_S then
						if t0 <=s a64_enc.RCLS_Q then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
							t1 |= t0
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							a1 = 0
							a2 = t0
							invoke advise_contracts.cstate_define
						end
					end
				end
			end
			.cag_pc_wb:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 == 3 then
				ptr = ops
				ptr += advise_contracts.AO_SIZE_2
				t0:32 = mem16[ptr + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_MEM then
					t0:32 = mem16[ptr + a64_enc.AO_A]
					if t0 == a64_enc.AMEM_PRE then
						goto .cag_pc_wb2
					end
					if t0 == a64_enc.AMEM_POST then
						.cag_pc_wb2:
						cnt = mem64[ptr + a64_enc.AO_B]
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
							t1 |= t0
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + cnt * 8] = a0
						elseif cnt == 31 then
							a1 = mem64[ptr + a64_enc.AO_E]
							r0 = 0
							if a1 ~= 0 then
								a0 = st
								invoke advise.eval_pure_i64
								if r1 == 0 then
									goto .cag_dynsp
								end
							end
							t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
							a1 = t1
							a1 -= r0
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
							if a1 <s t1 then
								a0 = ccc
								a0 += advise_contracts.CCC_CUR
								invoke advise_contracts.cstate_invalidate_below_sp
							end
						end
					end
				end
			end
			.cag_done:
		end
		ret
	end

align 4
// cc_step_x86_ctrl(arg0=ContractCheckCtx*) -> ret0=CC_ACT_*
// Handles x86 ret, syscall, call, mech_call, jmp, jcc.
// Deferred contract in src/ (calls uncontracted advise.*).
