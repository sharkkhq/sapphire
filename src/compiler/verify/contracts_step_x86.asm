// Portable contracts

contract cc_step_x86_ctrl
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract cc_step_x86_mem
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract cc_step_x86_gen
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

cc_step_x86_ctrl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, mc @ abi.s3
		// 0-stack fast first-char rejection before frame save: only ret/iret*/sysret*/syscall/call/jmp/j*/loop* can match
		t1 = mem64[a0 + advise_contracts.CCC_MNEM]
		t0:32 = mem8[t1]
		match t0
			when 'r', 'i', 's', 'c', 'j', 'l' then
			else
				r0 = advise_contracts.CC_ACT_NEXT
				ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			mnem = mem64[ccc + advise_contracts.CCC_MNEM]

			// 1. ret (including `ret imm16`)
			a0 = mnem
			addr.near @a1, advise.m_ret
			invoke sys.streq
			if r0 ~= 0 then
				// Require the entry return address at the top of stack before
				// ret imm cleanup, except for intentional raw_entry kernels.
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 == 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					if t0 ~= 0 then
						t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 9
							mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
						end
					end
				end
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 == 1 then
					t1 = mem64[ccc + advise_contracts.CCC_OPS]
					t0:32 = mem8[t1 + x86_enc.XO_KIND]
					if t0 ~= x86_enc.XOP_IMM then
						goto .cxc_ret_dynsp
					end
					a0 = st
					a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
					invoke advise.eval_pure_i64
					if r1 == 0 then
						.cxc_ret_dynsp:
						t0 = 0
						mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t0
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
						goto .cxc_done
					end
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					t0 -= r0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = t0
				end
				r0 = advise_contracts.CC_ACT_RET
				goto .cxc_done
			end

			// 1b. iretq / iret / iretd / iretw / sysretq / sysret (valid terminators in naked/raw_entry contracts)
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_iretq
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_iret
				invoke sys.streq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_iretd
				invoke sys.streq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_iretw
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 ~= 0 then
					// Hardware iret* restores RFLAGS from the interrupt frame!
					t1 = 0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t1
					r0 = advise_contracts.CC_ACT_RET
					goto .cxc_done
				end
				t1 = 0
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				t1 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t1
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxc_done
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_sysretq
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_sysret
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t1
					r0 = advise_contracts.CC_ACT_RET
					goto .cxc_done
				end
				t1 = 0
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				t1 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t1
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxc_done
			end

			// 2. syscall
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_syscall
			invoke sys.streq
			if r0 ~= 0 then
				t0 = (1 << 0) | (1 << 1) | (1 << 11)
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t1 |= t0
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1
				t0 = 1
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
				// rcx and r11 are hardware-clobbered (unspecified); rax is the defined return value
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = (1 << 1) | (1 << 11)
				a2 = 0
				invoke advise_contracts.cstate_clobber
				a0 = mem64[ccc + advise_contracts.CCC_CUR_CLOB]
				t0 = 0
				mem64[a0 + 16] = t0
				mem64[a0 + 24] = t0
				mem64[a0 + 176] = t0
				mem64[a0 + 184] = t0
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = 1
				a2 = 0
				invoke advise_contracts.cstate_define
				t1 = ccc
				t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
				t0 = 0
				mem64[t1] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxc_done
			end

			// 3. call
			a0 = mnem
			addr.near @a1, advise.xm_call
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cxc_mech_call
				end
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 1 then
					goto .cxc_call_indir
				end
				t1 = mem64[ccc + advise_contracts.CCC_OPS]
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					goto .cxc_call_indir
				end
				// Direct call to the next instruction address pushes a return
				// address and falls through; the matching pop consumes it.
				a0 = st
				a1 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
				a2 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				invoke advise.is_fallthrough_call
				if r0 ~= 0 then
					t1:32 = mem16[st + sapphire.SN_BITS]
					t1 >>= 3
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					t0 += t1
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = t0
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = t0
					a2 = t1
					invoke advise_contracts.cstate_invalidate_range
					r0 = advise_contracts.CC_ACT_PROP
					goto .cxc_done
				end
				t1 = mem64[ccc + advise_contracts.CCC_OPS]
				a0 = st
				a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
				invoke advise.resolve_call_sym
				if r0 <s 0 then
					// A direct ELF32 PLT call names a linker-bound external.
					// Only accept the exact plt(symbol) shape, never arithmetic,
					// a writable slot or a relocation to a local definition.
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 ~= sapphire.ABI_SYSV_X86 then
						goto .cxc_uncon
					end
					t1 = mem64[ccc + advise_contracts.CCC_OPS]
					a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
					if a1 == 0 then
						goto .cxc_uncon
					end
					t0:32 = mem32[a1 + sapphire.EX_KIND]
					if t0 ~= sapphire.EXPR_RELOC then
						goto .cxc_uncon
					end
					t0:32 = mem32[a1 + sapphire.EX_OP]
					if t0 ~= sapphire.RELOC_OP_PLT then
						goto .cxc_uncon
					end
					a1 = mem64[a1 + sapphire.EX_A]
					t0:32 = mem32[a1 + sapphire.EX_KIND]
					if t0 ~= sapphire.EXPR_SYM then
						goto .cxc_uncon
					end
					a1 = mem64[a1 + sapphire.EX_B]
					a0 = mem64[st + sapphire.SN_MOD]
					invoke core.find_ordinary_sym
					if r0 <s 0 then
						goto .cxc_uncon
					end
					mc = 1
				end
				a0 := r0
				invoke core.sym_ptr
				if mc ~= 0 then
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 ~= sapphire.SYM_EXTERN then
						goto .cxc_uncon
					end
				end
				a2 = mem64[r0 + sapphire.SM_NAME]
				a1 = mem64[r0 + sapphire.SM_MOD]
				a0 = ccc
				invoke advise_contracts.cc_find_contract_for_sym
				if r0 == 0 then
					goto .cxc_uncon
				end
				if mc ~= 0 then
					t0 = mem64[r0 + sapphire.CT_FLAGS]
					t1 = sapphire.CT_FLG_CALLBACK | sapphire.CT_FLG_HAS_ARGS | sapphire.CT_FLG_HAS_SNET
					t0 &= t1
					if t0 ~= t1 then
						goto .cxc_uncon
					end
				end
				goto .cxc_call_have_ct
				.cxc_call_indir:
				// Only a proven IAT reference carries implicit call effects. A
				// writable pointer with a coincidentally matching name does not.
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 ~= sapphire.ABI_WIN32_X86 then
					goto .annotated
				end
				t1 = mem64[ccc + advise_contracts.CCC_OPS]
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_MEM then
					goto .annotated
				end
				t0 = mem64[t1 + x86_enc.XO_BASE_CLS]
				a1:32 = mem8[t1 + x86_enc.XO_IDX_CLS]
				t0 |= a1
				if t0 ~= 0 then
					goto .annotated
				end
				a1 = mem64[t1 + x86_enc.XO_DISP]
				if a1 == 0 then
					goto .annotated
				end
				t0:32 = mem32[a1 + sapphire.EX_KIND]
				if t0 ~= sapphire.EXPR_SYM then
					goto .annotated
				end
				a1 = mem64[a1 + sapphire.EX_B]
				a0 = mem64[st + sapphire.SN_MOD]
				invoke core.find_ordinary_sym
				a0 := r0
				invoke core.resolve_alias_sym
				if r0 <s 0 then
					goto .annotated
				end
				a0 := r0
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_EXTERN then
					goto .annotated
				end
				a2 = mem64[r0 + sapphire.SM_NAME]
				a1 = mem64[r0 + sapphire.SM_MOD]
				a0 = ccc
				invoke advise_contracts.cc_find_contract_for_sym
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_IAT
					if t0 ~= 0 then
						goto .cxc_call_have_ct
					end
				end
				.annotated:
				a0 = st
				invoke advise_contracts.find_call_contract_at
				if r0 == 0 then
					goto .cxc_indir
				end
				.cxc_call_have_ct:
				mc = r0
				a0 = ccc
				a1 = mc
				a2 = 1          // x86 call (+ABI return-word smax)
				invoke contracts_flow.cc_apply_call_effects
				t0 = mem64[mc + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxc_done
			end

			// 4. jmp
			a0 = mnem
			addr.near @a1, advise.xm_jmp
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cxc_mech_call
				end
				t0 = 0
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t0
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 1 then
					r0 = advise_contracts.CC_ACT_JT
					goto .cxc_done
				end
				t1 = mem64[ccc + advise_contracts.CCC_OPS]
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					r0 = advise_contracts.CC_ACT_JT
					goto .cxc_done
				end
				a0 = st
				a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cxc_unres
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
							goto .cxc_done
						end
					end
				end
				t0 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
				t1 = mem64[t0 + mc * 8]
				mem64[ccc + advise_contracts.CCC_BR_TGT] = t1
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxc_done
			end

			// 5. j<cc>, jrcxz/jecxz/jcxz, loop/loope/loopz/loopne/loopnz
			t0 = mem8[mnem]
			if t0 == 'j' then
				a0 = mnem
				a0 += 1
				invoke advise.x86_cc_read_flags
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_jrcxz
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_jecxz
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_jcxz
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
			elseif t0 == 'l' then
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_loop
				invoke sys.streq
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_loope
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_loopz
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_loopne
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_loopnz
					invoke sys.streq
				end
				if r0 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
					t0 |= 1 << 1
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
					t1 = ccc
					t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
					t0 = 0
					mem64[t1 + 8] = t0
					.cxc_cbr_tgt:
					t0 = mem64[ccc + advise_contracts.CCC_NOPS]
					if t0 ~= 1 then
						goto .cxc_unres
					end
					t1 = mem64[ccc + advise_contracts.CCC_OPS]
					t0:32 = mem8[t1 + x86_enc.XO_KIND]
					if t0 ~= x86_enc.XOP_IMM then
						goto .cxc_unres
					end
					a0 = st
					a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
					invoke advise.resolve_expr_to_label_sym
					if r0 <s 0 then
						goto .cxc_unres
					end
					t0 = mem64[ccc + advise_contracts.CCC_SYM2STMT]
					t1 = mem64[t0 + r0 * 8]
					mem64[ccc + advise_contracts.CCC_BR_TGT] = t1
					r0 = advise_contracts.CC_ACT_PROP
					goto .cxc_done
				end
			end
			r0 = advise_contracts.CC_ACT_NEXT
			goto .cxc_done

			.cxc_mech_call:
			a0 = st
			a1 = mem64[mc + 8]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cxc_uncon
			end
			a0 := r0
			invoke core.sym_ptr
			a2 = mem64[r0 + sapphire.SM_NAME]
			a1 = mem64[r0 + sapphire.SM_MOD]
			a0 = ccc
			invoke advise_contracts.cc_find_contract_for_sym
			if r0 == 0 then
				goto .cxc_uncon
			end
			mnem = r0           // callee ct
			t0 = mem64[mc]      // 1=call, 2=tail
			a0 = ccc
			a1 = mnem
			if t0 == 1 then
				a2 = 3          // x86 mech call (+8 smax)
			else
				a2 = 5          // mech tail
			end
			invoke contracts_flow.cc_apply_call_effects
			t0 = mem64[mc]
			if t0 == 1 then
				t1 = 1
				mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t1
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
			goto .cxc_done

			.cxc_indir:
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
			goto .cxc_done

			.cxc_uncon:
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
			goto .cxc_done

			.cxc_unres:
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
			.cxc_done:
		end
		ret
	end

align 4
// cc_step_x86_mem(arg0=ContractCheckCtx*) -> ret0=CC_ACT_PROP or CC_ACT_NEXT
// Handles x86 push, pop, sub/add rsp, movsb/stosb/cpuid/xgetbv/div/idiv/1-op mul/xchg,
// and mov/movdqu/movdqa/movups/movaps (callback store check + rsp spill/restore).
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_x86_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3, gp @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, op1 @ abi.s4
		assert_distinct cnt, t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_xmm: u64, tmp: u64), align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			mnem = mem64[ccc + advise_contracts.CCC_MNEM]
			ops = mem64[ccc + advise_contracts.CCC_OPS]

			// Fast first-char rejection & direct jump for plain `mov` (most frequent x86 insn)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'v' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 0
							mem64[stack + frame.is_xmm] = t0
							goto .cxm_mr_go
						end
					end
				end
			else
				match t0
					when 'p', 'c', 'l', 's', 'a', 'x', 'r', 'd', 'i', 'v' then
					else
						r0 = advise_contracts.CC_ACT_NEXT
						goto .cxm_done
				end
			end

			// 1. push (ABI-word default, 2-byte for 16-bit reg/mem)
			a0 = mnem
			addr.near @a1, advise.xm_push
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 1 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				a2 = 8
				t0:32 = mem16[st + sapphire.SN_BITS]
				if t0 == 16 then
					a2 = 2
				elseif t0 == 32 then
					a2 = 4
				end
				t1:32 = mem8[ops + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP16 then
						a2 = 2
					end
				elseif t1 == x86_enc.XOP_MEM then
					t0:32 = mem8[ops + x86_enc.XO_SZHINT]
					if t0 == 2 then
						a2 = 2
					end
				end
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				t0 += a2
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = t0
				if t1 == x86_enc.XOP_REG then
					t1 = smem8[ops + x86_enc.XO_RCLS]
					gp = mem64[ccc + advise_contracts.CCC_X86_GP]
					if t1 == gp then
						t1:32 = mem8[ops + x86_enc.XO_RNUM]
						if t1 ~= 4 then
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							a1 = t0
							a2 = t1
							if gp == x86_enc.XR_GP32 then
								a2 += 32
							end
							invoke advise_contracts.cstate_save_slot
							r0 = advise_contracts.CC_ACT_PROP
							goto .cxm_done
						end
					end
				end
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = t0
				invoke advise_contracts.cstate_invalidate_range
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end

			// 2. pop (ABI-word default, 2-byte for 16-bit reg/mem)
			a0 = mnem
			addr.near @a1, advise.xm_pop
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 1 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				t1:32 = mem16[st + sapphire.SN_BITS]
				t1 >>= 3
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP16 then
						t1 = 2
					end
				elseif t0 == x86_enc.XOP_MEM then
					t0:32 = mem8[ops + x86_enc.XO_SZHINT]
					if t0 == 2 then
						t1 = 2
					end
				end
				mem64[stack + frame.is_xmm] = t1        // reuse is_xmm for pop delta
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					gp = mem64[ccc + advise_contracts.CCC_X86_GP]
					if t0 == gp then
						cnt:32 = mem8[ops + x86_enc.XO_RNUM]
						if cnt == 4 then
							goto .cxm_dynsp
						end
						mem64[stack + frame.tmp] = cnt
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
						a2 = cnt
						if gp == x86_enc.XR_GP32 then
							a2 += 32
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
						// A temporary save transports the old value, including its
						// undefined state. No register is nested in one expansion.
						t1 = mem32[ccc + advise_contracts.CCC_CUR + advise.CS_TEMP_UNSP]
						if t1 ~= 0 then
							cnt = mem64[stack + frame.tmp]
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t0 &= t1
							t1 ^= t0
							mem32[ccc + advise_contracts.CCC_CUR + advise.CS_TEMP_UNSP] = t1:32
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							a1 = t0
							a2 = 0
							invoke advise_contracts.cstate_clobber
						end
					elseif t0 == x86_enc.XR_GP16 then
						cnt:32 = mem8[ops + x86_enc.XO_RNUM]
						if cnt == 4 then
							goto .cxm_dynsp
						end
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
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				t1 = mem64[stack + frame.is_xmm]
				t0 -= t1
				if t0 <s 0 then
					t1 = mem64[ccc + advise_contracts.CCC_CD]
					t1 = mem64[t1 + sapphire.CT_FLAGS]
					t1 &= sapphire.CT_FLG_RAW_ENTRY
					if t1 == 0 then
						t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 8
							mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
						end
					end
				end
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = t0
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = t0
				invoke advise_contracts.cstate_invalidate_below_sp
				// pop [rsp + disp] writes using post-pop rsp
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_MEM then
					t0 = mem64[ops + x86_enc.XO_BASE_CLS]
					gp = mem64[ccc + advise_contracts.CCC_X86_GP]
					if t0 == gp then
						t0 = mem64[ops + x86_enc.XO_BASE_NUM]
						if t0 == 4 then
							t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
							if t0 == 0 then
								a1 = mem64[ops + x86_enc.XO_DISP]
								r0 = 0
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 == 0 then
										r0 = advise_contracts.CC_ACT_PROP
										goto .cxm_done
									end
								end
								a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
								a1 -= r0
								a2 = mem64[stack + frame.is_xmm]
								a0 = ccc
								a0 += advise_contracts.CCC_CUR
								invoke advise_contracts.cstate_invalidate_range
							end
						end
					end
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end

			// 2b. 0-operand special ops: pushf*/popf*, cqo/cdq/cwd, cbw/cwde/cdqe, leave, string ops
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 == 0 then
				op1 = 0                     // 0 = pushf*, 1 = popf* (callee-saved across sys.streq)
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_pushfq
				invoke sys.streq
				if r0 ~= 0 then
					cnt = 8
				else
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_popfq
					invoke sys.streq
					if r0 ~= 0 then
						cnt = 8
						op1 = 1
					else
						a0 = mnem
						addr.near @a1, advise_contracts.d_xm_pushf
						invoke sys.streq
						if r0 ~= 0 then
							t0:32 = mem16[st + sapphire.SN_BITS]
							if t0 == 16 then
								cnt = 2
							elseif t0 == 32 then
								cnt = 4
							else
								cnt = 8
							end
						else
							a0 = mnem
							addr.near @a1, advise_contracts.d_xm_popf
							invoke sys.streq
							if r0 ~= 0 then
								op1 = 1
								t0:32 = mem16[st + sapphire.SN_BITS]
								if t0 == 16 then
									cnt = 2
								elseif t0 == 32 then
									cnt = 4
								else
									cnt = 8
								end
							else
								a0 = mnem
								addr.near @a1, advise_contracts.d_xm_pushfw
								invoke sys.streq
								if r0 ~= 0 then
									cnt = 2
								else
									a0 = mnem
									addr.near @a1, advise_contracts.d_xm_popfw
									invoke sys.streq
									if r0 ~= 0 then
										cnt = 2
										op1 = 1
									else
										a0 = mnem
										addr.near @a1, advise_contracts.d_xm_pushfd
										invoke sys.streq
										if r0 ~= 0 then
											cnt = 4
										else
											a0 = mnem
											addr.near @a1, advise_contracts.d_xm_popfd
											invoke sys.streq
											if r0 ~= 0 then
												cnt = 4
												op1 = 1
											else
												cnt = 0
											end
										end
									end
								end
							end
						end
					end
				end
				if cnt ~= 0 then
					if op1 == 0 then
						// pushf*: sdepth += delta, invalidate overlapping slots, preserve CS_MFLAGS
						a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
						a1 += cnt
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						a2 = cnt
						invoke advise_contracts.cstate_invalidate_range
					else
						// popf*: sdepth -= delta, invalidate slots below SP, clobbers flags
						a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
						a1 -= cnt
						if a1 <s 0 then
							t0 = mem64[ccc + advise_contracts.CCC_CD]
							t0 = mem64[t0 + sapphire.CT_FLAGS]
							t0 &= sapphire.CT_FLG_RAW_ENTRY
							if t0 == 0 then
								t0 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
								if t0 == 0 then
									t0 = 8
									mem64[ccc + advise_contracts.CCC_VAL_ERR] = t0
								end
							end
						end
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
						t0 = 1
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						invoke advise_contracts.cstate_invalidate_below_sp
					end
					r0 = advise_contracts.CC_ACT_PROP
					goto .cxm_done
				end

				// cqo / cdq / cwd -> modifies rdx (1 << 2), no flags
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_cqo
				invoke sys.streq
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_cdq
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_cwd
					invoke sys.streq
				end
				if r0 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
					t0 |= 1 << 2
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
					t1 = ccc
					t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1 + 16] = a0
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = 1 << 2
					a2 = 0
					invoke advise_contracts.cstate_define
					r0 = advise_contracts.CC_ACT_PROP
					goto .cxm_done
				end

				// cbw / cwde / cdqe -> modifies rax (1 << 0), no flags
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_cbw
				invoke sys.streq
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_cwde
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, advise_contracts.d_xm_cdqe
					invoke sys.streq
				end
				if r0 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
					t0 |= 1
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
					t1 = ccc
					t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1] = a0
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = 1
					a2 = 0
					invoke advise_contracts.cstate_define
					r0 = advise_contracts.CC_ACT_PROP
					goto .cxm_done
				end

				// leave -> modifies rbp (1 << 5) and dynamically sets rsp = rbp; pop rbp
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_leave
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
					t0 |= 1 << 5
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
					t1 = ccc
					t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1 + 40] = a0
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = 1 << 5
					a2 = 0
					invoke advise_contracts.cstate_define
					goto .cxm_dynsp
				end
			end

			// 2c. String ops (0-operand or explicit-memory-operand): movs[bwdq], stos[bwdq], lods[bwdq], scas[bwdq], cmps[bwdq]
			// Guard against SSE2 `movsd`/`cmpsd` with XMM operands (explicit string operands are always XOP_MEM).
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			t1 = 1
			if t0 ~= 0 then
				a0:32 = mem8[ops + x86_enc.XO_KIND]
				if a0 ~= x86_enc.XOP_MEM then
					t1 = 0
				elseif t0 >=u 2 then
					a0:32 = mem8[ops + x86_enc.XO_SIZE + x86_enc.XO_KIND]
					if a0 ~= x86_enc.XOP_MEM then
						t1 = 0
					end
				end
			end
			if t1 ~= 0 then
				t0:32 = mem8[mnem]
				if t0:32 ~= 0 then
					t0:32 = mem8[mnem + 1]
					if t0:32 ~= 0 then
						t0:32 = mem8[mnem + 2]
						if t0:32 ~= 0 then
							t0:32 = mem8[mnem + 3]
							if t0:32 == 's' then
								t0:32 = mem8[mnem + 4]
								t1 = 0
								if t0:32 == 'b' then
									t1 = 1
								elseif t0:32 == 'w' then
									t1 = 1
								elseif t0:32 == 'd' then
									t1 = 1
								elseif t0:32 == 'q' then
									t1 = 1
								end
								if t1 ~= 0 then
									t0:32 = mem8[mnem + 5]
									if t0:32 == 0 then
										op1 = 0
										cnt = 0
										a0 = mnem
										addr.near @a1, advise_contracts.d_xm_p_movs
										invoke advise.str_has_prefix
										if r0 ~= 0 then
											op1 = (1 << 6) | (1 << 7) | (1 << 1)
											cnt = 0
										else
											a0 = mnem
											addr.near @a1, advise_contracts.d_xm_p_stos
											invoke advise.str_has_prefix
											if r0 ~= 0 then
												op1 = (1 << 7) | (1 << 1)
												cnt = 0
											else
												a0 = mnem
												addr.near @a1, advise_contracts.d_xm_p_lods
												invoke advise.str_has_prefix
												if r0 ~= 0 then
													op1 = (1 << 0) | (1 << 6) | (1 << 1)
													cnt = 0
												else
													a0 = mnem
													addr.near @a1, advise_contracts.d_xm_p_scas
													invoke advise.str_has_prefix
													if r0 ~= 0 then
														op1 = (1 << 7) | (1 << 1)
														cnt = 1
													else
														a0 = mnem
														addr.near @a1, advise_contracts.d_xm_p_cmps
														invoke advise.str_has_prefix
														if r0 ~= 0 then
															op1 = (1 << 6) | (1 << 7) | (1 << 1)
															cnt = 1
														else
															cnt = 0
														end
													end
												end
											end
										end
										if op1 ~= 0 then
											t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
											t0 |= op1
											mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
											if cnt ~= 0 then
												t0 = 1
												mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
											end
											a0 = ccc
											a0 += advise_contracts.CCC_CUR
											a1 = op1
											invoke advise_contracts.cstate_clear_reg_sym
											a0 = ccc
											a0 += advise_contracts.CCC_CUR
											a1 = op1
											a2 = 0
											invoke advise_contracts.cstate_define
											r0 = advise_contracts.CC_ACT_PROP
											goto .cxm_done
										end
									end
								end
							end
						end
					end
				end
			end

			// 3. sub/add rsp, imm
			a0 = mnem
			addr.near @a1, advise.m_sub
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_is_ra
			end
			a0 = mnem
			addr.near @a1, advise.m_add
			invoke sys.streq
			if r0 ~= 0 then
				.cxm_is_ra:
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 2 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				t0 = smem8[ops + x86_enc.XO_RCLS]
				gp = mem64[ccc + advise_contracts.CCC_X86_GP]
				if t0 ~= gp then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				t0:32 = mem8[ops + x86_enc.XO_RNUM]
				if t0 ~= 4 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				t0 = 1
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
				op1 = ops
				op1 += x86_enc.XO_SIZE
				t0:32 = mem8[op1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					goto .cxm_dynsp
				end
				a0 = st
				a1 = mem64[op1 + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .cxm_dynsp
				end
				mem64[stack + frame.tmp] = r0
				a0 = mnem
				addr.near @a1, advise.m_sub
				invoke sys.streq
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				t0 = mem64[stack + frame.tmp]
				a1 = t1
				if r0 ~= 0 then
					a1 += t0
				else
					a1 -= t0
				end
				if a1 <s 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CD]
					t0 = mem64[t0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_RAW_ENTRY
					if t0 == 0 then
						t0 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
						if t0 == 0 then
							t0 = 8
							mem64[ccc + advise_contracts.CCC_VAL_ERR] = t0
						end
					end
				end
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
				if a1 <s t1 then
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					invoke advise_contracts.cstate_invalidate_below_sp
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end

			// 4. Special instructions: cpuid, xgetbv, rdmsr/rdtsc/rdpmc/rdtscp, cmpxchg*, div/idiv/1-op mul/imul, xchg/xadd
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_cpuid
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t0 |= 15
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
				t1 = ccc
				t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				mem64[t1 + 8] = a0
				mem64[t1 + 16] = a0
				mem64[t1 + 24] = a0
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = 15
				a2 = 0
				invoke advise_contracts.cstate_define
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_xgetbv
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_ad_noflg
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_rdmsr
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_ad_noflg
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_rdtsc
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_ad_noflg
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_rdpmc
			invoke sys.streq
			if r0 ~= 0 then
				.cxm_ad_noflg:
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t0 |= 1
				t0 |= 4
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
				t1 = ccc
				t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				mem64[t1 + 16] = a0
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = 5
				a2 = 0
				invoke advise_contracts.cstate_define
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_rdtscp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t0 |= 7
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
				t1 = ccc
				t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				mem64[t1 + 8] = a0
				mem64[t1 + 16] = a0
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = 7
				a2 = 0
				invoke advise_contracts.cstate_define
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_cmpxchg
			invoke sys.streq
			if r0 ~= 0 then
				op1 = 1
				t1 = ccc
				t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 >=s 1 then
					t0:32 = mem8[ops + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						a0 = smem8[ops + x86_enc.XO_RCLS]
						a1:32 = mem8[ops + x86_enc.XO_RNUM]
						invoke advise.x86_reg_bit
						op1 |= r0
						t0:32 = mem8[ops + x86_enc.XO_RNUM]
						t1 = smem8[ops + x86_enc.XO_RCLS]
						if t1 == x86_enc.XR_GP8H then
							t0 -= 4
						end
						if t0 <u 16 then
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + t0 * 8] = a0
						end
					elseif t0 == x86_enc.XOP_MEM then
						t0 = mem64[ops + x86_enc.XO_BASE_CLS]
						gp = mem64[ccc + advise_contracts.CCC_X86_GP]
						if t0 == gp then
							t0 = mem64[ops + x86_enc.XO_BASE_NUM]
							if t0 == 4 then
								t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
								if t0 == 0 then
									a1 = mem64[ops + x86_enc.XO_DISP]
									r0 = 0
									if a1 ~= 0 then
										a0 = st
										invoke advise.eval_pure_i64
										if r1 == 0 then
											goto .cxm_cxc_fin
										end
									end
									a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
									a1 -= r0
									a2:32 = mem8[ops + x86_enc.XO_SZHINT]
									if a2 == 0 then
										a2 = 8
									end
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									invoke advise_contracts.cstate_invalidate_range
								end
							end
						end
					end
				end
				.cxm_cxc_fin:
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
				t0 |= op1
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
				t0 = 1
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = op1
				a2 = 0
				invoke advise_contracts.cstate_define
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_cmpxchg8b
			invoke sys.streq
			if r0 ~= 0 then
				a2 = 8
				goto .cxm_cxb_mem
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_cmpxchg16b
			invoke sys.streq
			if r0 ~= 0 then
				a2 = 16
				.cxm_cxb_mem:
				mem64[stack + frame.tmp] = a2
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 >=s 1 then
					t0:32 = mem8[ops + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_MEM then
						t0 = mem64[ops + x86_enc.XO_BASE_CLS]
						gp = mem64[ccc + advise_contracts.CCC_X86_GP]
						if t0 == gp then
							t0 = mem64[ops + x86_enc.XO_BASE_NUM]
							if t0 == 4 then
								t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
								if t0 == 0 then
									a1 = mem64[ops + x86_enc.XO_DISP]
									r0 = 0
									if a1 ~= 0 then
										a0 = st
										invoke advise.eval_pure_i64
										if r1 == 0 then
											goto .cxm_is_div
										end
									end
									a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
									a1 -= r0
									a2 = mem64[stack + frame.tmp]
									a0 = ccc
									a0 += advise_contracts.CCC_CUR
									invoke advise_contracts.cstate_invalidate_range
								end
							end
						end
					end
				end
				goto .cxm_is_div
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_div
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_is_div
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_idiv
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_is_div
			end
			a0 = mnem
			addr.near @a1, advise.m_mul
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, advise_contracts.d_xm_imul
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 == 1 then
					.cxm_is_div:
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
					t0 |= 1
					t0 |= 4
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
					t0 = 1
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
					t1 = ccc
					t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1] = a0
					mem64[t1 + 16] = a0
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = 5
					a2 = 0
					invoke advise_contracts.cstate_define
					r0 = advise_contracts.CC_ACT_PROP
					goto .cxm_done
				end
			end
			t0 = 0
			mem64[stack + frame.tmp] = t0
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_xchg
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_xchg_xadd
			end
			t0 = 1
			mem64[stack + frame.tmp] = t0
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_xadd
			invoke sys.streq
			if r0 ~= 0 then
				.cxm_xchg_xadd:
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 ~= 2 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				op1 = 0
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					a0 = smem8[ops + x86_enc.XO_RCLS]
					a1:32 = mem8[ops + x86_enc.XO_RNUM]
					invoke advise.x86_reg_bit
					op1 |= r0
					t0:32 = mem8[ops + x86_enc.XO_RNUM]
					t1 = smem8[ops + x86_enc.XO_RCLS]
					if t1 == x86_enc.XR_GP8H then
						t0 -= 4
					end
					if t0 <u 16 then
						t1 = ccc
						t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + t0 * 8] = a0
					end
				elseif t0 == x86_enc.XOP_MEM then
					t0 = mem64[ops + x86_enc.XO_BASE_CLS]
					gp = mem64[ccc + advise_contracts.CCC_X86_GP]
					if t0 == gp then
						t0 = mem64[ops + x86_enc.XO_BASE_NUM]
						if t0 == 4 then
							t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
							if t0 == 0 then
								a1 = mem64[ops + x86_enc.XO_DISP]
								r0 = 0
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 == 0 then
										goto .cxm_xa_op1
									end
								end
								a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
								a1 -= r0
								a2:32 = mem8[ops + x86_enc.XO_SZHINT]
								if a2 == 0 then
									a2 = 8
								end
								a0 = ccc
								a0 += advise_contracts.CCC_CUR
								invoke advise_contracts.cstate_invalidate_range
							end
						end
					end
				end
				.cxm_xa_op1:
				a2 = ops
				a2 += x86_enc.XO_SIZE
				t0:32 = mem8[a2 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					a0 = smem8[a2 + x86_enc.XO_RCLS]
					a1:32 = mem8[a2 + x86_enc.XO_RNUM]
					invoke advise.x86_reg_bit
					op1 |= r0
					a2 = ops
					a2 += x86_enc.XO_SIZE
					t0:32 = mem8[a2 + x86_enc.XO_RNUM]
					t1 = smem8[a2 + x86_enc.XO_RCLS]
					if t1 == x86_enc.XR_GP8H then
						t0 -= 4
					end
					if t0 <u 16 then
						t1 = ccc
						t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + t0 * 8] = a0
					end
				elseif t0 == x86_enc.XOP_MEM then
					t0 = mem64[a2 + x86_enc.XO_BASE_CLS]
					gp = mem64[ccc + advise_contracts.CCC_X86_GP]
					if t0 == gp then
						t0 = mem64[a2 + x86_enc.XO_BASE_NUM]
						if t0 == 4 then
							t0:32 = mem8[a2 + x86_enc.XO_IDX_CLS]
							if t0 == 0 then
								mem64[stack + frame.is_xmm] = a2
								a1 = mem64[a2 + x86_enc.XO_DISP]
								r0 = 0
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 == 0 then
										goto .cxm_xa_fin
									end
								end
								a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
								a1 -= r0
								t0 = mem64[stack + frame.is_xmm]
								a2:32 = mem8[t0 + x86_enc.XO_SZHINT]
								if a2 == 0 then
									a2 = 8
								end
								a0 = ccc
								a0 += advise_contracts.CCC_CUR
								invoke advise_contracts.cstate_invalidate_range
							end
						end
					end
				end
				.cxm_xa_fin:
				if op1 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
					t0 |= op1
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					a1 = op1
					a2 = 0
					invoke advise_contracts.cstate_define
				end
				t0 = mem64[stack + frame.tmp]
				if t0 ~= 0 then
					t0 = 1
					mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
				end
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end

			// 5. mov / [v]movdqu / [v]movdqa / [v]movups / [v]movaps (callback store check + rsp spill/restore)
			t0 = 0
			mem64[stack + frame.is_xmm] = t0
			a0 = mnem
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			t0 = 1
			mem64[stack + frame.is_xmm] = t0
			t1 = mnem
			t0 = mem8[t1]
			if t0 == 'v' then
				t1 += 1
			end
			mem64[stack + frame.tmp] = t1
			a0 = t1
			addr.near @a1, advise_contracts.d_xm_movdqu
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			a0 = mem64[stack + frame.tmp]
			addr.near @a1, advise_contracts.d_xm_movdqa
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			a0 = mem64[stack + frame.tmp]
			addr.near @a1, advise_contracts.d_xm_movups
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			a0 = mem64[stack + frame.tmp]
			addr.near @a1, advise_contracts.d_xm_movaps
			invoke sys.streq
			if r0 == 0 then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cxm_done
			end
			.cxm_mr_go:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 ~= 2 then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cxm_done
			end
			op1 = ops
			op1 += x86_enc.XO_SIZE
			t0:32 = mem8[ops + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_MEM then
				// Store to memory: check callback-typed struct field if GP mov
				t1 = mem64[stack + frame.is_xmm]
				if t1 == 0 then
					a1 = mem64[ops + x86_enc.XO_DISP]
					if a1 ~= 0 then
						a0 = st
						invoke advise_contracts.find_cb_field_for_expr
						if r0 ~= 0 then
							mem64[stack + frame.tmp] = r0       // cbf
							a1 = 0                              // default unknown
							t0:32 = mem8[op1 + x86_enc.XO_KIND]
							if t0 == x86_enc.XOP_REG then
								t0 = smem8[op1 + x86_enc.XO_RCLS]
								gp = mem64[ccc + advise_contracts.CCC_X86_GP]
								if t0 == gp then
									t1:32 = mem8[op1 + x86_enc.XO_RNUM]
									t0 = ccc
									t0 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
									a1 = mem64[t0 + t1 * 8]
								end
							elseif t0 == x86_enc.XOP_IMM then
								a0 = st
								a1 = mem64[op1 + x86_enc.XO_BASE_CLS]
								invoke advise.resolve_expr_to_label_sym
								if r0 >=s 0 then
									a1 = r0
									a1 += 2
								else
									a0 = st
									a1 = mem64[op1 + x86_enc.XO_BASE_CLS]
									invoke advise.eval_pure_i64
									if r1 ~= 0 then
										if r0 == 0 then
											a1 = 1
										else
											a1 = 0
										end
									else
										a1 = 0
									end
								end
							end
							a0 = mem64[stack + frame.tmp]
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
				end
				// Check a full-width stack spill.
				t0 = mem64[ops + x86_enc.XO_BASE_CLS]
				gp = mem64[ccc + advise_contracts.CCC_X86_GP]
				if t0 ~= gp then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				t0 = mem64[ops + x86_enc.XO_BASE_NUM]
				if t0 ~= 4 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
				if t0 ~= 0 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
				a1 = mem64[ops + x86_enc.XO_DISP]
				r0 = 0
				if a1 ~= 0 then
					a0 = st
					invoke advise.eval_pure_i64
					if r1 == 0 then
						r0 = advise_contracts.CC_ACT_PROP
						goto .cxm_done
					end
				end
				a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				a1 -= r0
				t0:32 = mem8[op1 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = mem64[stack + frame.is_xmm]
					t1 = smem8[op1 + x86_enc.XO_RCLS]
					if t0 == 0 then
						gp = mem64[ccc + advise_contracts.CCC_X86_GP]
						if t1 == gp then
							a2:32 = mem8[op1 + x86_enc.XO_RNUM]
							if gp == x86_enc.XR_GP32 then
								a2 += 32
							end
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_save_slot
							r0 = advise_contracts.CC_ACT_PROP
							goto .cxm_done
						end
					else
						match t1
							when x86_enc.XR_XMM, x86_enc.XR_YMM then
								a2:32 = mem8[op1 + x86_enc.XO_RNUM]
								if t1 == x86_enc.XR_YMM then
									a2 += 300
								else
									a2 += 200
								end
								a0 = ccc
								a0 += advise_contracts.CCC_CUR
								invoke advise_contracts.cstate_save_slot
								r0 = advise_contracts.CC_ACT_PROP
								goto .cxm_done
						end
					end
				end
				// Non-save write to [rsp + disp]: invalidate overlapping saved slots by exact write width
				t0 = mem64[stack + frame.is_xmm]
				if t0 ~= 0 then
					a2 = 16
					t0:32 = mem8[op1 + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						t0 = smem8[op1 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_ZMM then
							a2 = 64
						end
					end
				else
					a2:32 = mem8[ops + x86_enc.XO_SZHINT]
					if a2 == 0 then
						a2 = 8
						t0:32 = mem8[op1 + x86_enc.XO_KIND]
						if t0 == x86_enc.XOP_REG then
							t0 = smem8[op1 + x86_enc.XO_RCLS]
							match t0
								when x86_enc.XR_GP8, x86_enc.XR_GP8H then
									a2 = 1
								when x86_enc.XR_GP16 then
									a2 = 2
								when x86_enc.XR_GP32 then
									a2 = 4
							end
						end
					end
				end
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				invoke advise_contracts.cstate_invalidate_range
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end
			// Load from [rsp + disp]
			if t0 ~= x86_enc.XOP_REG then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cxm_done
			end
			t0 = mem64[stack + frame.is_xmm]
			t1 = smem8[ops + x86_enc.XO_RCLS]
			if t0 == 0 then
				gp = mem64[ccc + advise_contracts.CCC_X86_GP]
				if t1 ~= gp then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
			else
				if t1 ~= x86_enc.XR_XMM then
					if t1 ~= x86_enc.XR_YMM then
						r0 = advise_contracts.CC_ACT_NEXT
						goto .cxm_done
					end
				end
			end
			t0:32 = mem8[op1 + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_MEM then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cxm_done
			end
			t0 = mem64[op1 + x86_enc.XO_BASE_CLS]
			gp = mem64[ccc + advise_contracts.CCC_X86_GP]
			if t0 ~= gp then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cxm_done
			end
			t0 = mem64[op1 + x86_enc.XO_BASE_NUM]
			if t0 ~= 4 then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cxm_done
			end
			t0:32 = mem8[op1 + x86_enc.XO_IDX_CLS]
			if t0 ~= 0 then
				r0 = advise_contracts.CC_ACT_NEXT
				goto .cxm_done
			end
			t0:32 = mem8[ops + x86_enc.XO_RNUM]
			// Never treat `mov rsp, [rsp + disp]` as a saved-register restore; let cc_step_x86_gen handle rsp
			t1 = mem64[stack + frame.is_xmm]
			if t1 == 0 then
				if t0 == 4 then
					r0 = advise_contracts.CC_ACT_NEXT
					goto .cxm_done
				end
			end
			mem64[stack + frame.tmp] = t0
			a1 = mem64[op1 + x86_enc.XO_DISP]
			r0 = 0
			if a1 ~= 0 then
				a0 = st
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .cxm_mrl_fail
				end
			end
			a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
			a1 -= r0
			a2 = mem64[stack + frame.tmp]
			t0 = mem64[stack + frame.is_xmm]
			if t0 ~= 0 then
				t1 = smem8[ops + x86_enc.XO_RCLS]
				if t1 == x86_enc.XR_YMM then
					a2 += 300
				else
					a2 += 200
				end
			else
				gp = mem64[ccc + advise_contracts.CCC_X86_GP]
				if gp == x86_enc.XR_GP32 then
					a2 += 32
				end
			end
			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			invoke advise_contracts.cstate_try_restore
			if r0 ~= 0 then
				// VEX-128 load into xmmN zeroes ymmN[255:128] even when xmmN[127:0] is restored
				t0 = mem64[stack + frame.is_xmm]
				if t0 ~= 0 then
					t1 = smem8[ops + x86_enc.XO_RCLS]
					if t1 == x86_enc.XR_XMM then
						t1:32 = mem8[mnem]
						if t1:32 == 'v' then
							cnt = mem64[stack + frame.tmp]
							if cnt <u 16 then
								t0 = 1
								if_arch aarch64
									lsl @t0, @t0, @cnt
								elseif_arch x86
									shl @t0, cl
								end
								t0 <<= 32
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
				r0 = advise_contracts.CC_ACT_PROP
				goto .cxm_done
			end
			.cxm_mrl_fail:
			cnt = mem64[stack + frame.tmp]
			t0 = 1
			if_arch aarch64
				lsl @t0, @t0, @cnt
			elseif_arch x86
				shl @t0, cl
			end
			t1 = mem64[stack + frame.is_xmm]
			if t1 == 0 then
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
			else
				if cnt <u 16 then
					t1 = smem8[ops + x86_enc.XO_RCLS]
					if t1 ~= x86_enc.XR_XMM then
						t1 = t0
						t1 <<= 32
						t0 |= t1
					else
						t1:32 = mem8[mnem]
						if t1:32 == 'v' then
							t1 = t0
							t1 <<= 32
							t0 |= t1
						end
					end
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
			r0 = advise_contracts.CC_ACT_PROP
			goto .cxm_done

			.cxm_dynsp:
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
			.cxm_done:
		end
		ret
	end

align 4
// cc_step_x86_gen(arg0=ContractCheckCtx*)
// Handles general x86 SIMD and GP flags/dst/reg_sym effects.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_x86_gen:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3, gp @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, ptr @ abi.s4
		assert_distinct cnt, t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			mnem = mem64[ccc + advise_contracts.CCC_MNEM]
			ops = mem64[ccc + advise_contracts.CCC_OPS]

			// Detect SIMD (mnem[0] == 'v' or any op is XMM/YMM/ZMM)
			t0 = mem8[mnem]
			if t0 == 'v' then
				goto .cxg_simd
			end
			a0 = mem64[ccc + advise_contracts.CCC_NOPS]
			a1 = 0
			while a1 <s a0 do
				t0 = x86_enc.XO_SIZE
				t1 = a1
				t1 *= t0
				t1 += ops
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[t1 + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_XMM then
						goto .cxg_simd
					end
					if t0 == x86_enc.XR_YMM then
						goto .cxg_simd
					end
					if t0 == x86_enc.XR_ZMM then
						goto .cxg_simd
					end
				end
				a1 += 1
			end
			goto .cxg_gp

			.cxg_simd:
			ptr = mnem
			t0 = mem8[mnem]
			if t0 == 'v' then
				ptr += 1
			end
			// Check simd_flags: ucomiss, ucomisd, comiss, comisd, ptest
			a0 = ptr
			addr.near @a1, advise_contracts.d_xm_ucomiss
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, advise_contracts.d_xm_ucomisd
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, advise_contracts.d_xm_comiss
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, advise_contracts.d_xm_comisd
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, advise_contracts.xm_ptest
			invoke sys.streq
			if r0 ~= 0 then
				.cxg_sflg:
				t0 = 1
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
				goto .cxg_done
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_vzeroall
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_X86_GP]
				if t0 == x86_enc.XR_GP32 then
					movi @t0, 0x000000FF000000FF
				else
					movi @t0, 0x0000FFFF0000FFFF
				end
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
				t1 |= t0
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = 0
				a2 = t0
				invoke advise_contracts.cstate_define
				goto .cxg_done
			end
			a0 = mnem
			addr.near @a1, advise_contracts.d_xm_vzeroupper
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_X86_GP]
				if t0 == x86_enc.XR_GP32 then
					movi @t0, 0x000000FF00000000
				else
					movi @t0, 0x0000FFFF00000000
				end
				t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
				t1 |= t0
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1
				a0 = ccc
				a0 += advise_contracts.CCC_CUR
				a1 = 0
				a2 = t0
				invoke advise_contracts.cstate_define
				goto .cxg_done
			end
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 == 0 then
				goto .cxg_done
			end
			t0:32 = mem8[ops + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_MEM then
				// SIMD store to [sp + disp]: invalidate overlapping saved stack slots
				t0 = mem64[ops + x86_enc.XO_BASE_CLS]
				gp = mem64[ccc + advise_contracts.CCC_X86_GP]
				if t0 == gp then
					t0 = mem64[ops + x86_enc.XO_BASE_NUM]
					if t0 == 4 then
						t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
						if t0 == 0 then
							a1 = mem64[ops + x86_enc.XO_DISP]
							r0 = 0
							if a1 ~= 0 then
								a0 = st
								invoke advise.eval_pure_i64
								if r1 == 0 then
									goto .cxg_done
								end
							end
							a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
							a1 -= r0
							a2:32 = mem8[ops + x86_enc.XO_SZHINT]
							if a2 == 0 then
								a2 = 16
								t0 = mem64[ccc + advise_contracts.CCC_NOPS]
								if t0 >=s 2 then
									ptr = ops
									ptr += x86_enc.XO_SIZE
									t0:32 = mem8[ptr + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_REG then
										t0 = smem8[ptr + x86_enc.XO_RCLS]
										match t0
											when x86_enc.XR_ZMM then
												a2 = 64
											when x86_enc.XR_YMM then
												a2 = 32
											when x86_enc.XR_XMM then
												a2 = 16
												// Scalar / 64-bit SSE/AVX stores: movsd/movq/movlps/movhps/movlpd/movhpd (8B), movss/movd (4B)
												ptr = mnem
												t0:32 = mem8[ptr]
												if t0:32 == 'v' then
													ptr += 1
												end
												t0:32 = mem8[ptr]
												if t0:32 == 'm' then
													t0:32 = mem8[ptr + 1]
													if t0:32 == 'o' then
														t0:32 = mem8[ptr + 2]
														if t0:32 == 'v' then
															t0:32 = mem8[ptr + 3]
															t1:32 = mem8[ptr + 4]
															if t0:32 == 'q' then
																if t1:32 == 0 then
																	a2 = 8
																end
															elseif t0:32 == 'd' then
																if t1:32 == 0 then
																	a2 = 4
																end
															elseif t0:32 == 's' then
																a0:32 = mem8[ptr + 5]
																if a0:32 == 0 then
																	if t1:32 == 'd' then
																		a2 = 8
																	elseif t1:32 == 's' then
																		a2 = 4
																	end
																end
															elseif t0:32 == 'l' then
																if t1:32 == 'p' then
																	a0:32 = mem8[ptr + 6]
																	if a0:32 == 0 then
																		a2 = 8
																	end
																end
															elseif t0:32 == 'h' then
																if t1:32 == 'p' then
																	a0:32 = mem8[ptr + 6]
																	if a0:32 == 0 then
																		a2 = 8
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
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_invalidate_range
						end
					end
				end
				goto .cxg_done
			end
			if t0 ~= x86_enc.XOP_REG then
				goto .cxg_done
			end
			a0 = smem8[ops + x86_enc.XO_RCLS]
			a1:32 = mem8[ops + x86_enc.XO_RNUM]
			if a0 == x86_enc.XR_XMM then
				goto .cxg_s_mv
			end
			if a0 == x86_enc.XR_YMM then
				goto .cxg_s_mv
			end
			if a0 == x86_enc.XR_ZMM then
				.cxg_s_mv:
				if a1 <u 32 then
					cnt = a1
					t0 = 1
					if_arch aarch64
						lsl @t0, @t0, @cnt
					elseif_arch x86
						shl @t0, cl
					end
					if a1 <u 16 then
						if a0 ~= x86_enc.XR_XMM then
							t1 = t0
							t1 <<= 32
							t0 |= t1
						else
							t1:32 = mem8[mnem]
							if t1:32 == 'v' then
								t1 = t0
								t1 <<= 32
								t0 |= t1
							end
						end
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
				goto .cxg_done
			end
			invoke advise.x86_reg_bit
			t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
			t0 |= r0
			mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
			ptr = r0
			a1 = ptr
			a2 = 0
			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			invoke advise_contracts.cstate_define
			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			a1 = ptr
			invoke advise_contracts.cstate_clear_reg_sym
			goto .cxg_done

			.cxg_gp:
			// Ultra-hot inline fast-path for ~90% of x86 GP ops (mov/lea/add/sub/cmp/test/xor/and/or/shl/shr)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'v' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cxg_do_dst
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
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				elseif t1:32 == 'n' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'd' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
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
							goto .cxg_done
						end
					end
				end
			elseif t0:32 == 't' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'e' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 's' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 't' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								t0 = 1
								mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
								goto .cxg_done
							end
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
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				elseif t1:32 == 'h' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'l' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					elseif t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'x' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'l' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'e' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'a' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'o' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'r' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 0 then
						t0 = 1
						mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
						goto .cxg_do_dst
					end
				end
			end
			// writes_flags unless mov/movzx/movsx/movsxd/lea/nop/bswap/cmov*/set*
			if t0:32 == 'c' then
				a0 = mnem
				addr.near @a1, advise.xm_cmov
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					goto .cxg_gp_dst
				end
			elseif t0:32 == 's' then
				a0 = mnem
				addr.near @a1, advise.xm_set
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					goto .cxg_gp_dst
				end
			end
			addr.near @ptr, advise_contracts.d_cx_noflg_tbl
			.wlp_11:
			a1 = mem64[ptr]
			if a1 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t0
				goto .cxg_gp_dst
			end
			addr.near @t0, advise_contracts.d_cx_noflg_tbl
			a1 += t0
			ptr += 8
			t0:32 = mem8[mnem]
			t1:32 = mem8[a1]
			if t0:32 == t1:32 then
				a0 = mnem
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxg_gp_dst
				end
			end
			goto .wlp_11

			.cxg_gp_dst:
			addr.near @ptr, advise_contracts.d_cx_nodst_tbl
			.wlp_12:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cxg_do_dst
			end
			addr.near @t0, advise_contracts.d_cx_nodst_tbl
			a1 += t0
			ptr += 8
			t0:32 = mem8[mnem]
			t1:32 = mem8[a1]
			if t0:32 == t1:32 then
				a0 = mnem
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxg_done
				end
			end
			goto .wlp_12

			.cxg_do_dst:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 == 0 then
				goto .cxg_done
			end
			t0:32 = mem8[ops + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_MEM then
				// RMW / store to [rsp + disp]: invalidate overlapping saved stack slots
				t0 = mem64[ops + x86_enc.XO_BASE_CLS]
				gp = mem64[ccc + advise_contracts.CCC_X86_GP]
				if t0 == gp then
					t0 = mem64[ops + x86_enc.XO_BASE_NUM]
					if t0 == 4 then
						t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
						if t0 == 0 then
							a1 = mem64[ops + x86_enc.XO_DISP]
							r0 = 0
							if a1 ~= 0 then
								a0 = st
								invoke advise.eval_pure_i64
								if r1 == 0 then
									goto .cxg_done
								end
							end
							a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
							a1 -= r0
							a2:32 = mem8[ops + x86_enc.XO_SZHINT]
							if a2 == 0 then
								a2 = 8
								t0 = mem64[ccc + advise_contracts.CCC_NOPS]
								if t0 >=s 2 then
									ptr = ops
									ptr += x86_enc.XO_SIZE
									t0:32 = mem8[ptr + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_REG then
										t0 = smem8[ptr + x86_enc.XO_RCLS]
										match t0
											when x86_enc.XR_GP8, x86_enc.XR_GP8H then
												a2 = 1
											when x86_enc.XR_GP16 then
												a2 = 2
											when x86_enc.XR_GP32 then
												a2 = 4
										end
									end
								end
							end
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_invalidate_range
						end
					end
				end
				goto .cxg_done
			end
			if t0 ~= x86_enc.XOP_REG then
				goto .cxg_done
			end
			a0 = smem8[ops + x86_enc.XO_RCLS]
			a1:32 = mem8[ops + x86_enc.XO_RNUM]
			invoke advise.x86_reg_bit
			if r0 == 1 << 4 then
				// Allow `mov rsp, r64(!=rsp)/m64` and `lea rsp, [non-rsp]` with `// advise:stack-reset [N]`
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 == 2 then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					gp = mem64[ccc + advise_contracts.CCC_X86_GP]
					if t0 == gp then
						ptr = ops
						ptr += x86_enc.XO_SIZE
						a0 = mnem
						addr.near @a1, advise.m_mov
						invoke sys.streq
						if r0 ~= 0 then
							t0:32 = mem8[ptr + x86_enc.XO_KIND]
							t1 = 0
							if t0 == x86_enc.XOP_MEM then
								t1 = 1
							elseif t0 == x86_enc.XOP_REG then
								t0 = smem8[ptr + x86_enc.XO_RCLS]
								gp = mem64[ccc + advise_contracts.CCC_X86_GP]
								if t0 == gp then
									t0:32 = mem8[ptr + x86_enc.XO_RNUM]
									if t0 ~= 4 then
										t1 = 1
									end
								end
							end
							if t1 ~= 0 then
								a0 = ccc
								invoke advise_contracts.try_apply_stack_reset
								if r0 ~= 0 then
									goto .cxg_done
								end
							end
						else
							a0 = mnem
							addr.near @a1, advise.xm_lea
							invoke sys.streq
							if r0 ~= 0 then
								t0:32 = mem8[ptr + x86_enc.XO_KIND]
								if t0 == x86_enc.XOP_MEM then
									t1 = 1
									t0 = mem64[ptr + x86_enc.XO_BASE_CLS]
									if t0 == x86_enc.XR_GP64 then
										t0 = mem64[ptr + x86_enc.XO_BASE_NUM]
										if t0 == 4 then
											t1 = 0
										end
									end
									t0:32 = mem8[ptr + x86_enc.XO_IDX_CLS]
									if t0 == x86_enc.XR_GP64 then
										t0:32 = mem8[ptr + x86_enc.XO_IDX_NUM]
										if t0 == 4 then
											t1 = 0
										end
									end
									if t1 ~= 0 then
										a0 = ccc
										invoke advise_contracts.try_apply_stack_reset
										if r0 ~= 0 then
											goto .cxg_done
										end
									end
								end
							end
						end
					end
				end
				t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
					t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
					mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
					addr.near @t0, advise_contracts.d_s_ct_dynsp
					mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
				end
				goto .cxg_done
			end
			t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
			t0 |= r0
			mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t0
			a1 = r0
			a2 = 0
			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			invoke advise_contracts.cstate_define

			// Update CS_REG_SYM[dst] for lea r,[sym], mov r,sym/0/r2, xor r,r; else clear
			t0:32 = mem8[ops + x86_enc.XO_RNUM]
			t1 = smem8[ops + x86_enc.XO_RCLS]
			if t1 == x86_enc.XR_GP8H then
				t0 -= 4
			end
			if t0 <u 16 then
				t1 = ccc
				t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1 + t0 * 8] = a0
			end
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if t0 ~= 2 then
				goto .cxg_done
			end
			ptr = ops
			ptr += x86_enc.XO_SIZE

			a0 = mnem
			addr.near @a1, advise.xm_lea
			invoke sys.streq
			if r0 ~= 0 then
				t0:32 = mem8[ptr + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_MEM then
					t0 = mem64[ptr + x86_enc.XO_BASE_CLS]
					if t0 == 0 then
						t0:32 = mem8[ptr + x86_enc.XO_IDX_CLS]
						if t0 == 0 then
							a0 = st
							a1 = mem64[ptr + x86_enc.XO_DISP]
							invoke advise.resolve_expr_to_label_sym
							if r0 >=s 0 then
								r0 += 2
								t0:32 = mem8[ops + x86_enc.XO_RNUM]
								t1 = ccc
								t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
								mem64[t1 + t0 * 8] = r0
							end
						end
					end
				end
				goto .cxg_done
			end

			a0 = mnem
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 ~= 0 then
				t0:32 = mem8[ptr + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ptr + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP64 then
						t0:32 = mem8[ptr + x86_enc.XO_RNUM]
						t1 = ccc
						t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
						a0 = mem64[t1 + t0 * 8]
						t0:32 = mem8[ops + x86_enc.XO_RNUM]
						mem64[t1 + t0 * 8] = a0
					end
				elseif t0 == x86_enc.XOP_IMM then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP64 then
						goto .cxg_mov_i
					end
					if t0 == x86_enc.XR_GP32 then
						.cxg_mov_i:
						a0 = st
						a1 = mem64[ptr + x86_enc.XO_BASE_CLS]
						invoke advise.resolve_expr_to_label_sym
						if r0 >=s 0 then
							r0 += 2
							t0:32 = mem8[ops + x86_enc.XO_RNUM]
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							mem64[t1 + t0 * 8] = r0
						else
							a0 = st
							a1 = mem64[ptr + x86_enc.XO_BASE_CLS]
							invoke advise.eval_pure_i64
							if r1 ~= 0 then
								if r0 == 0 then
									t0:32 = mem8[ops + x86_enc.XO_RNUM]
									t1 = ccc
									t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
									a0 = 1
									mem64[t1 + t0 * 8] = a0
								end
							end
						end
					end
				end
				goto .cxg_done
			end

			a0 = mnem
			addr.near @a1, advise.d_xm_xor
			invoke sys.streq
			if r0 ~= 0 then
				t0:32 = mem8[ptr + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP64 then
						goto .cxg_xor_z
					end
					if t0 == x86_enc.XR_GP32 then
						.cxg_xor_z:
						t0:32 = mem8[ops + x86_enc.XO_RNUM]
						t1:32 = mem8[ptr + x86_enc.XO_RNUM]
						if t0 == t1 then
							t1 = ccc
							t1 += advise_contracts.CCC_CUR + advise.CS_REG_SYM
							a0 = 1
							mem64[t1 + t0 * 8] = a0
						end
					end
				end
			end
			.cxg_done:
		end
		ret
	end

align 4
// cc_try_jumptable(arg0=ContractCheckCtx*)
// Handles indirect jump-table annotation (`// advise:jumptable [mod.]tbl`).
// Deferred contract in src/ (calls uncontracted advise.resolve_expr_to_label_sym).
