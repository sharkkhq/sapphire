// Portable contracts

contract cc_enqueue_merge
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract cc_apply_call_effects
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract cc_check_i386_stack_reads
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract cc_check_i386_preserve
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract cc_do_ret
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 352
	stack_net 0
end

contract cc_propagate
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// ============================================================================
// check_contracts Modular Helpers (operating on ContractCheckCtx* in arg0)
// ============================================================================
align 4
// cc_enqueue_merge(arg0=ContractCheckCtx*, arg1=target_stmt_idx)
cc_enqueue_merge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, tgt @ abi.s1, first_v @ abi.s2, chg @ abi.s3, slot @ abi.s4
		assert_distinct t0, r1
		assert_distinct t1, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ccc = a0
			tgt = a1
			// Look up target's generation-indexed pool slot: pool_map[tgt] = (slot << 32) | gen
			a2 = mem64[ccc + advise_contracts.CCC_POOL_MAP]
			t0 = mem64[ccc + advise_contracts.CCC_EDGES]
			t0 += 1
			mem64[ccc + advise_contracts.CCC_EDGES] = t0
			a3 = mem64[a2 + tgt * 8]
			t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_VISITED]
			t1:32 = a3:32
			if t1:32 ~= t0:32 then
				// First visit to tgt in this contract: allocate next pool slot
				slot = mem64[ccc + advise_contracts.CCC_POOL_LEN]
				a4 = mem64[ccc + advise_contracts.CCC_POOL_CAP]
				if slot >=s a4 then
					// Grow pool_states & pool_clob by 2x
					a4 <<= 1
					mem64[ccc + advise_contracts.CCC_POOL_CAP] = a4
					t0 = advise.CS_SIZE
					a0 = a4
					a0 *= t0
					invoke sys.alloc
					a1 = mem64[ccc + advise_contracts.CCC_STATES]
					mem64[ccc + advise_contracts.CCC_STATES] = r0
					a2 = slot
					t0 = advise.CS_SIZE
					a2 *= t0
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						t0 = mem64[a1 + 8]
						mem64[a3 + 8] = t0
						t0 = mem64[a1 + 16]
						mem64[a3 + 16] = t0
						t0 = mem64[a1 + 24]
						mem64[a3 + 24] = t0
						a1 += 32
						a3 += 32
						a2 -= 32
					end
					a0 = mem64[ccc + advise_contracts.CCC_POOL_CAP]
					a0 <<= 9
					invoke sys.alloc
					a1 = mem64[ccc + advise_contracts.CCC_CLOB_STATES]
					mem64[ccc + advise_contracts.CCC_CLOB_STATES] = r0
					a2 = slot
					a2 <<= 9
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						t0 = mem64[a1 + 8]
						mem64[a3 + 8] = t0
						t0 = mem64[a1 + 16]
						mem64[a3 + 16] = t0
						t0 = mem64[a1 + 24]
						mem64[a3 + 24] = t0
						a1 += 32
						a3 += 32
						a2 -= 32
					end
				end
				t1 = slot
				t1 += 1
				mem64[ccc + advise_contracts.CCC_POOL_LEN] = t1
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_VISITED]
				t1 = slot
				t1 <<= 32
				t1 |= t0
				a2 = mem64[ccc + advise_contracts.CCC_POOL_MAP]
				mem64[a2 + tgt * 8] = t1
				first_v = 1
				t0 = advise.CS_SIZE
				a0 = slot
				a0 *= t0
				t1 = mem64[ccc + advise_contracts.CCC_STATES]
				a0 += t1
				a1 = ccc
				a1 += advise_contracts.CCC_CUR
				invoke advise_contracts.cstate_copy
				chg = 1
			else
				slot = a3
				slot >>= 32
				first_v = 0
				t0 = advise.CS_SIZE
				a0 = slot
				a0 *= t0
				t1 = mem64[ccc + advise_contracts.CCC_STATES]
				a0 += t1
				a1 = ccc
				a1 += advise_contracts.CCC_CUR
				invoke advise_contracts.cstate_merge
				chg = r0
				if r1 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
					if t0 == 0 then
						t0 = 1
						mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
						mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = tgt
						addr.near @t0, advise_contracts.d_s_ct_sconf
						mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
					end
					goto .cem_done
				end
			end
			// Merge CCC_CUR_CLOB (masked by CCC_CUR.CS_UNSP_GP) into CCC_CLOB_STATES[slot]
			a2 = slot
			a2 <<= 9
			t0 = mem64[ccc + advise_contracts.CCC_CLOB_STATES]
			a2 += t0
			a4 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_UNSP_GP]
			t0 = mem32[ccc + advise_contracts.CCC_CUR + advise.CS_TEMP_UNSP]
			a4 |= t0
			if first_v ~= 0 then
				if a4 == 0 then
					// Fast-zero 512 bytes (16 * 32)
					a5 = 512
					t0 = 0
					while a5 ~= 0 do
						mem64[a2] = t0
						mem64[a2 + 8] = t0
						mem64[a2 + 16] = t0
						mem64[a2 + 24] = t0
						a2 += 32
						a5 -= 32
					end
				else
					a3 = mem64[ccc + advise_contracts.CCC_CUR_CLOB]
					a5 = 32
					while a5 ~= 0 do
						t0 = a4
						t0 &= 1
						if t0 ~= 0 then
							a0 = mem64[a3]
							a1 = mem64[a3 + 8]
						else
							a0 = 0
							a1 = 0
						end
						mem64[a2] = a0
						mem64[a2 + 8] = a1
						a2 += 16
						a3 += 16
						a4 >>= 1
						a5 -= 1
					end
				end
			else
				if a4 ~= 0 then
					a3 = mem64[ccc + advise_contracts.CCC_CUR_CLOB]
					a5 = 32
					while a4 ~= 0 do
						if a5 == 0 then
							break
						end
						t0 = a4
						t0 &= 1
						if t0 ~= 0 then
							a0 = mem64[a3]
							if a0 ~= 0 then
								a1 = mem64[a3 + 8]
								t0 = mem64[a2]
								if t0 == 0 then
									mem64[a2] = a0
									mem64[a2 + 8] = a1
									chg = 1
								elseif t0 ~= 1 then
									if t0 ~= a0 then
										t0 = 1
										mem64[a2] = t0
										t0 = 0
										mem64[a2 + 8] = t0
										chg = 1
									end
								end
							end
						end
						a2 += 16
						a3 += 16
						a4 >>= 1
						a5 -= 1
					end
				end
			end
			if chg ~= 0 then
				a0 = mem64[ccc + advise_contracts.CCC_IN_WL]
				t0:32 = mem8[a0 + tgt]
				if t0:32 == 0 then
					t0 = 1
					mem8[a0 + tgt] = t0
					t0 = mem64[ccc + advise_contracts.CCC_WL]
					t1 = mem64[ccc + advise_contracts.CCC_WL_TAIL]
					mem64[t0 + t1 * 8] = tgt
					t1 += 1
					t0 = mem64[ccc + advise_contracts.CCC_WL_CAP]
					if t1 == t0 then
						t1 = 0
					end
					mem64[ccc + advise_contracts.CCC_WL_TAIL] = t1
				end
			end
			.cem_done:
		end
		ret
	end

align 4
// cc_apply_call_effects(arg0=ContractCheckCtx*, arg1=callee_ct, arg2=mode)
//   mode 0 = A64 bl / annotated blr
//   mode 1 = x86 call / annotated indirect call (+8 smax)
//   mode 2 = mech call/tail without +8 (skips CLOB_FLAGS & sdepth<0 check)
//   mode 3 = x86 mech call (+8 smax, skips CLOB_FLAGS & sdepth<0 check)
//   mode 4 = direct tail call (validates empty frame and caller stack_args footprint)
//   mode 5 = mechanical tail call (mode 2 smax/clobber semantics + tail footprint checks)
cc_apply_call_effects:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, ct @ abi.s1, mode @ abi.s2, flg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(caller_args: u64), align 16
			ccc = a0
			ct = a1
			mode = a2
			// Direct (mode 4) and mechanical (mode 5) tail calls reuse the
			// caller's incoming stack frame. Reject nonempty frames and
			// callee args/cleanup that exceed the caller's declared stack_args.
			if mode == 4 then
				goto .cace_tail_chk
			end
			if mode ~= 5 then
				goto .cace_after_tail
			end
			.cace_tail_chk:
			t0 = mem64[ccc + advise_contracts.CCC_CD]
			t0 = mem64[t0 + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 == 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				if t0 ~= 0 then
					t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
					if t1 == 0 then
						t1 = 11
						mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
					end
				end
				t0 = 0
				mem64[stack + frame.caller_args] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CD]
					t0 = mem64[t0 + sapphire.CT_STACK_ARGS]
					mem64[stack + frame.caller_args] = t0
				end
				t0 = mem64[ct + sapphire.CT_FLAGS]
				flg = t0
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					t0 = mem64[ct + sapphire.CT_STACK_ARGS]
					t1 = mem64[stack + frame.caller_args]
					if t0 >u t1 then
						t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 12
							mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
						end
					end
				end
				t0 = flg
				t0 &= sapphire.CT_FLG_HAS_SNET
				if t0 ~= 0 then
					t0 = mem64[ct + sapphire.CT_STACK_NET]
					if t0 <s 0 then
						t0 = -t0
						t1 = mem64[stack + frame.caller_args]
						if t0 >u t1 then
							t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
							if t1 == 0 then
								t1 = 12
								mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
							end
						end
					end
				end
			end
			.cace_after_tail:
			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			a1 = ct
			invoke advise_contracts.apply_callee_state
			r0 |= r1
			if r0 ~= 0 then
				t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
				if t1 == 0 then
					t0 = 2
					if mode == 4 then
						t0 = 1
					end
					if mode == 5 then
						t0 = 1
					end
					mem64[ccc + advise_contracts.CCC_VAL_ERR] = t0
				end
			end
			// Update CCC_CUR_CLOB for callee clobbers (st, callee_name) and outputs (0, 0)
			a0 = mem64[ct + sapphire.CT_CLOB_MASK]
			a1 = mem64[ct + sapphire.CT_OUT_MASK]
			t0 = a1
			t0 = ~t0
			a0 &= t0
			a2 = mem64[ccc + advise_contracts.CCC_CUR_CLOB]
			a3 = mem64[ccc + advise_contracts.CCC_ST]
			a4 = mem64[ct + sapphire.CT_NAME]
			a5 = 32
			while a5 ~= 0 do
				t0 = a0
				t0 &= 1
				if t0 ~= 0 then
					mem64[a2] = a3
					mem64[a2 + 8] = a4
				else
					t1 = a1
					t1 &= 1
					if t1 ~= 0 then
						t0 = 0
						mem64[a2] = t0
						mem64[a2 + 8] = t0
					end
				end
				a2 += 16
				a0 >>= 1
				a1 >>= 1
				a5 -= 1
			end
			t0 = mem64[ct + sapphire.CT_OUT_MASK]
			t1 = mem64[ct + sapphire.CT_CLOB_MASK]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
			t1 |= t0
			mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS] = t1

			t0 = mem64[ct + sapphire.CT_OUT_VEC]
			t1 = mem64[ct + sapphire.CT_CLOB_VEC]
			t0 |= t1
			t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
			t1 |= t0
			mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS] = t1

			flg = mem64[ct + sapphire.CT_FLAGS]
			// CLOB_FLAGS checked for modes 0, 1, 4 (not mech modes 2, 3, 5)
			if mode ~= 2 then
				if mode ~= 3 then
					if mode ~= 5 then
						t0 = flg
						t0 &= sapphire.CT_FLG_CLOB_FLAGS
						if t0 ~= 0 then
							t1 = 1
							mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS] = t1
						end
					end
				end
			end
			// HAS_SMAX. The modeled call-site depth includes the machine return word.
			t0 = flg
			t0 &= sapphire.CT_FLG_HAS_SMAX
			if t0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				// Modes 0, 1, 4 reject/skip smax on negative depth (raw_entry clamps to 0); mech modes 2,3,5 keep it
				if mode ~= 2 then
					if mode ~= 3 then
						if mode ~= 5 then
							if t0 <s 0 then
								t1 = mem64[ccc + advise_contracts.CCC_CD]
								t1 = mem64[t1 + sapphire.CT_FLAGS]
								t1 &= sapphire.CT_FLG_RAW_ENTRY
								if t1 == 0 then
									goto .cace_snet
								end
								t0 = 0
							end
						end
					end
				end
				t1 = mem64[ct + sapphire.CT_STACK_MAX]
				t0 += t1
				if mode == 1 then
					t1 = mem64[ccc + advise_contracts.CCC_ST]
					t1:32 = mem16[t1 + sapphire.SN_BITS]
					t1 >>= 3
					t0 += t1
				elseif mode == 3 then
					t1 = mem64[ccc + advise_contracts.CCC_ST]
					t1:32 = mem16[t1 + sapphire.SN_BITS]
					t1 >>= 3
					t0 += t1
				end
				t1 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
				if t0 >u t1 then
					mem64[ccc + advise_contracts.CCC_PEAK_STACK] = t0
				end
			end
			.cace_snet:
			// Per-ABI call-site safety checks (skip tail-jumps modes 4/5 and naked/raw_entry callers)
			if mode ~= 4 then
				if mode == 5 then
					goto .cace_after_abi_checks
				end
				t0 = flg
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					t0 = mem64[ct + sapphire.CT_STACK_ARGS]
					a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
					if a1 <s t0 then
						t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 6
							mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
						end
					elseif t0 ~= 0 then
						// C callees own their argument words for the duration of the call.
						a0 = ccc
						a0 += advise_contracts.CCC_CUR
						a2 = t0
						invoke advise_contracts.cstate_invalidate_range
					end
				end
				t0 = mem64[ccc + advise_contracts.CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 == 0 then
					// 1. Win64 external/callback 32-byte shadow space check & slot invalidation
					a2 = mem64[ccc + advise_contracts.CCC_PROFILE]
					a2 = mem64[a2 + sapphire.AP_SHADOW]
					if a2 ~= 0 then
						t0 = flg
						t0 &= sapphire.CT_FLG_CALLBACK
						if t0 ~= 0 then
							a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
							if a1 <s a2 then
								t0 = mem64[ccc + advise_contracts.CCC_NOSHADOW_ST]
								if t0 == 0 then
									t0 = mem64[ccc + advise_contracts.CCC_ST]
									mem64[ccc + advise_contracts.CCC_NOSHADOW_ST] = t0
								end
							end
							a0 = ccc
							a0 += advise_contracts.CCC_CUR
							invoke advise_contracts.cstate_invalidate_range
						end
					end
					// 2. ABI-specific call-site stack alignment check (under --intent; exempt __chkstk)
					t0 = mem64[ccc + advise_contracts.CCC_UNALIGNED_ST]
					if t0 == 0 then
						t0 = mem64[state + sapphire.ST_ADV_FLAGS]
						t0 &= sapphire.ADVF_INTENT
						if t0 ~= 0 then
							a0 = mem64[ccc + advise_contracts.CCC_PROFILE]
							a2 = mem64[a0 + sapphire.AP_STACK_ALIGN]
							a5 = mem64[a0 + sapphire.AP_WORD]
							a0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
							if mode == 1 then
								a0 += a5
							elseif mode == 3 then
								a0 += a5
							end
							t1 = a2
							t1 -= 1
							a0 &= t1
							t1 = 0
							if a0 ~= 0 then
								t1 = 1
							end
							if t1 ~= 0 then
								a0 = mem64[ct + sapphire.CT_NAME]
								addr.near @a1, advise_contracts.d_s_chkstk
								invoke sys.streq
								if r0 == 0 then
									a0 = mem64[ct + sapphire.CT_NAME]
									addr.near @a1, advise_contracts.d_s_chkstk_ms
									invoke sys.streq
								end
								if r0 == 0 then
									t0 = mem64[ccc + advise_contracts.CCC_ST]
									mem64[ccc + advise_contracts.CCC_UNALIGNED_ST] = t0
								end
							end
						end
					end
				end
			end
			.cace_after_abi_checks:
			// A 32-bit call's declared stack_net is applied to the modeled caller depth.
			// The 64-bit return word is already included in smax only; it is balanced by ret.
			// S4: call may clobber any saved slot below current SP
			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
			invoke advise_contracts.cstate_invalidate_below_sp
			// HAS_SNET (all modes, including tail mode 4)
			t0 = flg
			t0 &= sapphire.CT_FLG_HAS_SNET
			if t0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
				t1 = mem64[ct + sapphire.CT_STACK_NET]
				a1 = t0
				a1 += t1
				if a1 <s 0 then
					if mode ~= 4 then
						if mode ~= 5 then
							t1 = mem64[ccc + advise_contracts.CCC_CD]
							t1 = mem64[t1 + sapphire.CT_FLAGS]
							t1 &= sapphire.CT_FLG_RAW_ENTRY
							if t1 == 0 then
								t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
								if t1 == 0 then
									t1 = 10
									mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
								end
							end
						end
					end
				end
				mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH] = a1
				if a1 <s t0 then
					a0 = ccc
					a0 += advise_contracts.CCC_CUR
					invoke advise_contracts.cstate_invalidate_below_sp
				end
			elseif mode == 4 then
				t0 = flg
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 == 0 then
					t0 = mem64[ccc + advise_contracts.CCC_CD]
					t0 = mem64[t0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_HAS_SNET
					if t0 ~= 0 then
						t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
						if t0 == 0 then
							t0 = 1
							mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
							t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
							mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
							addr.near @t0, advise_contracts.d_s_ct_tail_snet
							mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
						end
					end
				end
			end
		end
		ret
	end

align 4
// Check the complete operand interval in bytes relative to entry ESP. The
// return address occupies [0, 4); locals are below it and arguments above.
cc_check_i386_stack_reads:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, op @ abi.s2, idx @ abi.s3, offset @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ccc = a0
			st = mem64[ccc + advise_contracts.CCC_ST]
			op = mem64[ccc + advise_contracts.CCC_OPS]
			idx = 0
			.ccis_loop:
			t0 = mem64[ccc + advise_contracts.CCC_NOPS]
			if idx >=u t0 then
				goto .ccis_done
			end
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_MEM then
				goto .ccis_next
			end
			t0 = mem64[op + x86_enc.XO_BASE_CLS]
			if t0 ~= x86_enc.XR_GP32 then
				goto .ccis_next
			end
			t0 = mem64[op + x86_enc.XO_BASE_NUM]
			if t0 ~= 4 then
				goto .ccis_next
			end
			a0 = mem64[ccc + advise_contracts.CCC_MNEM]
			addr.near @a1, advise.xm_lea
			invoke sys.streq
			if r0 ~= 0 then
				goto .ccis_next
			end
			t0:32 = mem8[op + x86_enc.XO_IDX_CLS]
			if t0 ~= 0 then
				goto .ccis_bad
			end
			offset = 0
			a1 = mem64[op + x86_enc.XO_DISP]
			if a1 ~= 0 then
				a0 = st
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .ccis_bad
				end
				offset = sext32(r0)
			end
			t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
			offset -= t0
			// For POP r/m the CPU advances ESP before evaluating the address.
			if idx == 0 then
				a0 = mem64[ccc + advise_contracts.CCC_MNEM]
				addr.near @a1, advise.xm_pop
				invoke sys.streq
				if r0 ~= 0 then
					t0:32 = mem8[op + x86_enc.XO_SZHINT]
					if t0 == 2 then
						offset += 2
					else
						offset += 4
					end
				end
			end
			t1:32 = mem8[op + x86_enc.XO_SZHINT]
			if t1 == 0 then
				// Unqualified scalar MOV uses its register operand's width.
				t1 = 4
				t0 = mem64[ccc + advise_contracts.CCC_NOPS]
				if t0 >=u 2 then
					t0 = mem64[ccc + advise_contracts.CCC_OPS]
					if idx == 0 then
						t0 += x86_enc.XO_SIZE
					end
					a0:32 = mem8[t0 + x86_enc.XO_KIND]
					if a0 == x86_enc.XOP_REG then
						a0 = smem8[t0 + x86_enc.XO_RCLS]
						match a0
							when x86_enc.XR_GP8, x86_enc.XR_GP8H then
								t1 = 1
							when x86_enc.XR_GP16 then
								t1 = 2
							when x86_enc.XR_GP32 then
								t1 = 4
							else
								goto .ccis_bad
						end
					end
				end
			end
			t1 += offset
			if t1 <=s 0 then
				goto .ccis_next
			end
			t0 = mem64[ccc + advise_contracts.CCC_CD]
			t0 = mem64[t0 + sapphire.CT_STACK_ARGS]
			t0 += 4
			if t1 >s t0 then
				goto .ccis_bad
			end
			if idx == 0 then
				a0 = mem64[ccc + advise_contracts.CCC_MNEM]
				addr.near @a1, advise.m_cmp
				invoke sys.streq
				if r0 ~= 0 then
					goto .ccis_next
				end
				a0 = mem64[ccc + advise_contracts.CCC_MNEM]
				addr.near @a1, advise.xm_test
				invoke sys.streq
				if r0 ~= 0 then
					goto .ccis_next
				end
				a0 = mem64[ccc + advise_contracts.CCC_MNEM]
				addr.near @a1, advise.xm_push
				invoke sys.streq
				if r0 == 0 then
					goto .ccis_bad
				end
			end
			.ccis_next:
			op += x86_enc.XO_SIZE
			idx += 1
			goto .ccis_loop
			.ccis_bad:
			t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
				addr.near @t0, advise_contracts.d_s_ct_stack_args
				mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
			end
			.ccis_done:
		end
		ret
	end

align 4
// cc_check_i386_preserve(arg0=ContractCheckCtx*)
cc_check_i386_preserve:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(ccc_ptr: u64, cd_ptr: u64, has_args: u64), align 16
			mem64[stack + frame.ccc_ptr] = a0
			t0 = mem64[a0 + advise_contracts.CCC_CD]
			mem64[stack + frame.cd_ptr] = t0
			t0 = mem64[a0 + advise_contracts.CCC_PROFILE]
			t0 = mem64[t0 + sapphire.AP_WORD]
			if t0 == 4 then
				t0 = mem64[stack + frame.cd_ptr]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t1 = t0
				t0 &= sapphire.CT_FLG_HAS_ARGS
				t1 &= sapphire.CT_FLG_INTERNAL
				if t1 ~= 0 then
					t0 = 0
				end
				mem64[stack + frame.has_args] = t0
				t0 = mem64[stack + frame.cd_ptr]
				a0 = mem64[t0 + sapphire.CT_MOD]
				a1 = mem64[t0 + sapphire.CT_NAME]
				invoke advise_lint.is_exported_sym
				t1 = mem64[stack + frame.has_args]
				t1 |= r0
				if t1 ~= 0 then
					a0 = mem64[stack + frame.ccc_ptr]
					t0 = mem64[a0 + advise_contracts.CCC_PROFILE]
					t1 = mem64[a0 + advise_contracts.CCC_EXP_NET]
					if t1 ~= 0 then
						a1 = mem64[t0 + sapphire.AP_SRET_POP]
						t1 += a1
						if t1 ~= 0 then
							goto .bad_cleanup
						end
						t1 = mem64[a0 + advise_contracts.CCC_CD]
						t1 = mem64[t1 + sapphire.CT_STACK_ARGS]
						if t1 <u a1 then
							.bad_cleanup:
							t1 = 7
							mem64[a0 + advise_contracts.CCC_VAL_ERR] = t1
						end
					end
					t0 = mem64[t0 + sapphire.AP_SAVED_GP]
					t1 = mem64[a0 + advise_contracts.CCC_CUR + advise.CS_PRES_GP]
					t1 = ~t1
					t0 &= t1
					if t0 ~= 0 then
						t1 = mem64[a0 + advise_contracts.CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 5
							mem64[a0 + advise_contracts.CCC_VAL_ERR] = t1
						end
					end
				end
			end
		end
		ret
	end

align 4
// cc_do_ret(arg0=ContractCheckCtx*)
cc_do_ret:
	do
		let ccc @ abi.arg0, cd @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let a2 @ abi.arg2, a3 @ abi.arg3
		cd = mem64[ccc + advise_contracts.CCC_CD]
		t0 = mem64[cd + sapphire.CT_OUT_MASK]
		t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_VAL_GP]
		t1 = ~t1
		t0 &= t1
		a2 = mem64[cd + sapphire.CT_OUT_VEC]
		a3 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_VAL_VEC]
		a3 = ~a3
		a2 &= a3
		t0 |= a2
		if t0 ~= 0 then
			t1 = mem64[ccc + advise_contracts.CCC_VAL_ERR]
			if t1 == 0 then
				t1 = 3
				mem64[ccc + advise_contracts.CCC_VAL_ERR] = t1
			end
		end
		t0 = 1
		mem64[ccc + advise_contracts.CCC_SAW_RET] = t0
		t0 = mem64[ccc + advise_contracts.CCC_ACT_REGS]
		t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
		t0 |= t1
		mem64[ccc + advise_contracts.CCC_ACT_REGS] = t0
		t0 = mem64[ccc + advise_contracts.CCC_ACT_VECS]
		t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
		t0 |= t1
		mem64[ccc + advise_contracts.CCC_ACT_VECS] = t0
		t0 = mem64[ccc + advise_contracts.CCC_ACT_FLAGS]
		t1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MFLAGS]
		t0 |= t1
		mem64[ccc + advise_contracts.CCC_ACT_FLAGS] = t0

		t0 = mem64[cd + sapphire.CT_FLAGS]
		t0 &= sapphire.CT_FLG_NORETURN
		if t0 ~= 0 then
			t1 = 1
			mem64[ccc + advise_contracts.CCC_RET_IN_NR] = t1
		end
		t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
		t1 = mem64[ccc + advise_contracts.CCC_EXP_NET]
		if t0 ~= t1 then
			a2 = 1
			mem64[ccc + advise_contracts.CCC_NET_MISMATCH] = a2
			mem64[ccc + advise_contracts.CCC_ACT_NET] = t0
		else
			a2 = mem64[ccc + advise_contracts.CCC_NET_MISMATCH]
			if a2 == 0 then
				mem64[ccc + advise_contracts.CCC_ACT_NET] = t0
			end
		end
		t0 = 0
		mem64[ccc + advise_contracts.CCC_FALLS_THRU] = t0
		tail_invoke cc_check_i386_preserve
	end

align 4
// cc_propagate(arg0=ContractCheckCtx*)
cc_propagate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0
		frame save abi.lr, abi.s0, align 16
			ccc = a0
			// Any newly modified register is defined unless a callee marked it unspecified.
			a1 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MREGS]
			t0 = mem64[ccc + advise_contracts.CCC_PRIOR_MREGS]
			t0 = ~t0
			a1 &= t0
			t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_UNSP_GP]
			t0 = ~t0
			a1 &= t0

			a2 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_MVECS]
			t0 = mem64[ccc + advise_contracts.CCC_PRIOR_MVECS]
			t0 = ~t0
			a2 &= t0
			t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_UNSP_VEC]
			t0 = ~t0
			a2 &= t0

			a0 = ccc
			a0 += advise_contracts.CCC_CUR
			invoke advise_contracts.cstate_define

			t0 = mem64[ccc + advise_contracts.CCC_CUR + advise.CS_SDEPTH]
			if t0 >=s 0 then
				t1 = mem64[ccc + advise_contracts.CCC_PEAK_STACK]
				if t0 >u t1 then
					mem64[ccc + advise_contracts.CCC_PEAK_STACK] = t0
				end
				t1 = mem64[ccc + advise_contracts.CCC_OWN_PEAK]
				if t0 >u t1 then
					mem64[ccc + advise_contracts.CCC_OWN_PEAK] = t0
				end
			end

			t0 = mem64[ccc + advise_contracts.CCC_BR_TGT]
			if t0 >=s 0 then
				t1 = mem64[ccc + advise_contracts.CCC_STMT_LEN]
				if t0 <s t1 then
					a0 = ccc
					a1 = t0
					invoke cc_enqueue_merge
				end
			end

			t0 = mem64[ccc + advise_contracts.CCC_FALLS_THRU]
			if t0 ~= 0 then
				t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
				t0 += 1
				t1 = mem64[ccc + advise_contracts.CCC_STMT_LEN]
				if t0 <s t1 then
					a0 = ccc
					a1 = t0
					invoke cc_enqueue_merge
				else
					t0 = mem64[ccc + advise_contracts.CCC_ANY_UNPROV]
					if t0 == 0 then
						t0 = 1
						mem64[ccc + advise_contracts.CCC_ANY_UNPROV] = t0
						t0 = mem64[ccc + advise_contracts.CCC_CUR_IDX]
						mem64[ccc + advise_contracts.CCC_UNPROV_STMT] = t0
						addr.near @t0, advise_contracts.d_s_ct_eof
						mem64[ccc + advise_contracts.CCC_UNPROV_RSN] = t0
					end
				end
			end
		end
		ret
	end

align 4
// cc_step_a64_ctrl(arg0=ContractCheckCtx*) -> ret0=CC_ACT_*
// Handles AArch64 ret, svc, br, blr, bl, b, conditional branches.
// Deferred contract in src/ (calls uncontracted advise.*).
