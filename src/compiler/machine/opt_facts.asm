// Scan the active stream, including native operands and potential inline bodies.
COMMON_FACTS = sapphire.OPTF_HAS_SUGAR | sapphire.OPTF_HAS_CALLS | sapphire.OPTF_HAS_BRANCHES | sapphire.OPTF_HAS_LOOPS | sapphire.OPTF_HAS_STACK_MEM

contract analyze_stream_facts
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
analyze_stream_facts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, ins @ abi.arg2, op @ abi.arg3, left @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, remaining @ abi.s1, facts @ abi.s2, arch @ abi.s3, seen_label @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = mem64[state + sapphire.ST_STMTS]
			remaining = mem64[state + sapphire.ST_STMT_LEN]
			arch = mem64[state + sapphire.ST_ARCH]
			facts = 0
			seen_label = 0
			while remaining >s 0 do
				t0:32 = mem32[st + sapphire.SN_KIND]
				if t0 == sapphire.STMT_LABEL then
					seen_label = sapphire.OPTF_HAS_LOOPS
				end
				if t0 ~= sapphire.STMT_INSN then
					goto .next
				end
				t0 = facts
				t0 &= sapphire.OPTF_HAS_SUGAR
				if t0 == 0 then
					a0 = st
					invoke core_opt.is_opt_sugar
					if r0 ~= 0 then
						facts |= sapphire.OPTF_HAS_SUGAR
					end
				end
				ins = mem64[st + sapphire.SN_ARG1]
				if ins == 0 then
					goto .next
				end
				if arch == sapphire.ARCH_AARCH64 then
					t0 = facts
					t0 &= sapphire.OPTF_HAS_STACK_MEM
					if t0 == 0 then
						left = mem64[ins + a64_enc.AI_NOPS]
						op = ins
						op += a64_enc.AI_OPS
						while left ~= 0 do
							t0:32 = mem16[op + a64_enc.AO_KIND]
							if t0 == a64_enc.AOP_MEM then
								t1 = mem64[op + a64_enc.AO_B]
								if t1 == 31 then
									facts |= sapphire.OPTF_HAS_STACK_MEM
									break
								elseif t1 == 29 then
									facts |= sapphire.OPTF_HAS_STACK_MEM
									break
								end
							end
							op += a64_enc.AO_SIZE
							left -= 1
						end
					end
					a0 = mem64[ins + a64_enc.AI_MNEM]
					t0 = mem8[a0]
					t0 |= 32
					if t0 == 'b' then
						t1 = mem8[a0 + 1]
						if t1 == 0 then
							goto .branch
						end
						if t1 == '.' then
							goto .branch
						end
						t1 |= 32
						if t1 == 'l' then
							facts |= sapphire.OPTF_HAS_CALLS
						end
					elseif t0 == 'c' then
						goto .test_branch
					elseif t0 == 't' then
						.test_branch:
						t1 = mem8[a0 + 1]
						t1 |= 32
						if t1 == 'b' then
							goto .branch
						end
					end
					goto .saturated
				end
				t0 = facts
				t1 = sapphire.OPTF_HAS_HIGH_REGS | sapphire.OPTF_HAS_STACK_MEM
				t0 &= t1
				if t0 ~= t1 then
					left = mem8[ins + x86_enc.XI_NOPS]
					op = ins
					op += x86_enc.XI_OPS
					while left ~= 0 do
						t0 = mem8[op + x86_enc.XO_KIND]
						if t0 == x86_enc.XOP_REG then
							t1 = mem8[op + x86_enc.XO_RNUM]
						elseif t0 == x86_enc.XOP_MEM then
							t1 = mem64[op + x86_enc.XO_BASE_NUM]
							t0 = mem64[op + x86_enc.XO_BASE_CLS]
							if t0 == x86_enc.XR_GP64 then
								if t1 == 4 then
									facts |= sapphire.OPTF_HAS_STACK_MEM
								elseif t1 == 5 then
									facts |= sapphire.OPTF_HAS_STACK_MEM
								end
							end
							t0 = mem8[op + x86_enc.XO_IDX_NUM]
							t1 |= t0
						else
							goto .advance
						end
						if t1 >=u 8 then
							facts |= sapphire.OPTF_HAS_HIGH_REGS
						end
						.advance:
						op += x86_enc.XO_SIZE
						left -= 1
					end
				end
				a0 = mem64[ins + x86_enc.XI_MNEM]
				t0 = mem8[a0]
				t0 |= 32
				if t0 == 'c' then
					addr.near @a1, advise.xm_call
					invoke sys.strcaseeq
					if r0 ~= 0 then
						facts |= sapphire.OPTF_HAS_CALLS
					end
				elseif t0 == 'j' then
					goto .branch
				elseif t0 == 'l' then
					// Include loop/loopcc, which the CFG also classifies as conditional.
					t1 = mem8[a0 + 1]
					t1 |= 32
					if t1 == 'o' then
						goto .branch
					end
				end
				goto .saturated
				.branch:
				facts |= sapphire.OPTF_HAS_BRANCHES
				// Before symbol resolution any preceding label is a possible back edge.
				facts |= seen_label
				.saturated:
				if facts == COMMON_FACTS | sapphire.OPTF_HAS_HIGH_REGS then
					break
				end
				if arch == sapphire.ARCH_AARCH64 then
					if facts == COMMON_FACTS then
						break
					end
				end
				.next:
				st += sapphire.SN_SIZE
				remaining -= 1
			end
			mem64[state + sapphire.ST_OPT_FACTS] = facts
			r0 = facts
		end
		ret
	end
