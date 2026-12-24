// Sapphire Advisor — Intent & Loop Optimization Rules (--intent, portable assembly)

AO_SIZE2 = 2 * a64_enc.AO_SIZE

// ---- Loop Membership / Cold-Arm Transient Structs ----
struct LoopMarks
	ids: u64
	loops: u64
	count: u64
	stmt_len: u64
end
assert LoopMarks.SIZE == 32
LM_IDS = LoopMarks.ids
LM_LOOPS = LoopMarks.loops
LM_COUNT = LoopMarks.count
LM_STMT_LEN = LoopMarks.stmt_len

struct LoopInfo
	head: u64
	tail: u64
	fn_start: u64
	fn_end: u64
end
assert LoopInfo.SIZE == 32
LI_HEAD = LoopInfo.head
LI_TAIL = LoopInfo.tail
LI_FN_START = LoopInfo.fn_start
LI_FN_END = LoopInfo.fn_end
LI_SIZE = LoopInfo.SIZE

struct ArmStats
	pressure: u64
	has_call: u64
	has_spill: u64
	line: u64
end
assert ArmStats.SIZE == 32
AS_PRESSURE = ArmStats.pressure
AS_HAS_CALL = ArmStats.has_call
AS_HAS_SPILL = ArmStats.has_spill
AS_LINE = ArmStats.line

// ============================================================================
// Portable Contracts (5 self-contained routines; check_paired_memory,
// a64_extract_base_bump, check_indexed_memory, check_leaf_frame, and
// check_vectorization call uncontracted advise.eval_pure_* and are proven
// standalone against contracted stubs on both ABIs)
// ============================================================================

contract a64_is_basic_mem_mnem
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract check_tail_call
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract is_simple_loop_region
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract check_loop_backedge
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_accumulator_chain
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_paired_memory
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end
contract a64_extract_base_bump
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract check_indexed_memory
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end
contract check_leaf_frame
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end
contract check_vectorization
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract bb_next_insn
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract streq_tbl
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract emit_intent_finding
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract is_pow2_expr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract match_sp_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract classify_fp_gpr_move
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract check_fp_gpr_bounce
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract check_stack_scratch_reload
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract check_unfused_setcc_branch
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract check_div_in_loop
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract check_pow2_imul
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract is_in_callfree_loop
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract check_perf_antipatterns
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract stmt_public_label_sym
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract popcount32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract is_stack_traffic_insn
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract mark_loop_stmts
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract scan_arm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract emit_intent_finding_msg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract emit_large_stack_finding
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_cold_arm_pressure
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract check_hot_loop_tiny_callee
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract check_large_stack_frame
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

// ============================================================================
// Batch 2 Intent Rules: paired-memory, indexed-memory, tail-call, leaf-frame
// ============================================================================

// check_paired_memory(arg0=AdviseCtx*) — AArch64 --intent
align 4
check_paired_memory:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt2 @ abi.s3, ins2 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_ldr: u64, stmt1: u64, ins1: u64, r_cls: u64, r_1: u64, r_2: u64, base_r: u64, off1: u64, sbp: u64, ok: u64, fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				t0 &= sapphire.ADVF_INTENT
				if t0 ~= 0 then
					addr.near @a0, d_r_pmem
					invoke advise.is_rule_hidden
					if r0 == 0 then
						stmt_len = mem64[state + sapphire.ST_STMT_LEN]
						idx = 0
						while idx <s stmt_len do
							a0 = idx
							invoke core.stmt_ptr
							stmt2 = r0
							t0:32 = mem32[stmt2 + sapphire.SN_KIND]
							if t0 == sapphire.STMT_INSN then
								t0:32 = mem16[stmt2 + sapphire.SN_SUGAR]
								if t0 == 0 then
									ins2 = mem64[stmt2 + sapphire.SN_ARG1]
									if ins2 ~= 0 then
										t0 = mem64[ins2 + a64_enc.AI_NOPS]
										if t0 == 2 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											a0 = mem64[ins2 + a64_enc.AI_MNEM]
											addr.near @a1, advise.m_ldr
											invoke sys.streq
											if r0 ~= 0 then
												t0 = 1
												mem64[stack + frame.is_ldr] = t0
												mem64[stack + frame.ok] = t0
											else
												a0 = mem64[ins2 + a64_enc.AI_MNEM]
												addr.near @a1, advise.m_str
												invoke sys.streq
												if r0 ~= 0 then
													t0 = 0
													mem64[stack + frame.is_ldr] = t0
													t0 = 1
													mem64[stack + frame.ok] = t0
												end
											end
											t0 = mem64[stack + frame.ok]
											if t0 ~= 0 then
												t0 = ins2
												t0 += a64_enc.AI_OPS
												t1:32 = mem16[t0 + a64_enc.AO_KIND]
												if t1 == a64_enc.AOP_REG then
													t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
													if t1 == a64_enc.AOP_MEM then
														t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
														if t1 == 0 then
															a0 = ctx
															a1 = idx
															invoke advise.find_single_entry_prev_insn
															if r0 >=s 0 then
																a0 := r0
																invoke core.stmt_ptr
																mem64[stack + frame.stmt1] = r0
																t0:32 = mem16[r0 + sapphire.SN_SUGAR]
																if t0 == 0 then
																	t0 = mem64[r0 + sapphire.SN_ARG1]
																	if t0 ~= 0 then
																		mem64[stack + frame.ins1] = t0
																		t1 = mem64[t0 + a64_enc.AI_NOPS]
																		if t1 == 2 then
																			a0 = mem64[t0 + a64_enc.AI_MNEM]
																			a1 = mem64[ins2 + a64_enc.AI_MNEM]
																			invoke sys.streq
																			if r0 ~= 0 then
																				t0 = mem64[stack + frame.ins1]
																				t0 += a64_enc.AI_OPS
																				t1 = ins2
																				t1 += a64_enc.AI_OPS
																				u0 = 0
																				a0:32 = mem16[t0 + a64_enc.AO_KIND]
																				if a0 == a64_enc.AOP_REG then
																					a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
																					if a0 == a64_enc.AOP_MEM then
																						a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
																						if a0 == 0 then
																							a0:32 = mem16[t0 + a64_enc.AO_A]
																							a1:32 = mem16[t1 + a64_enc.AO_A]
																							if a0 == a1 then
																								if a0 == a64_enc.RCLS_X then
																									u0 = 1
																								else
																									if a0 == a64_enc.RCLS_W then
																										u0 = 1
																									end
																								end
																								if u0 ~= 0 then
																									u0 = 0
																									mem64[stack + frame.r_cls] = a0
																									a0 = mem64[t0 + a64_enc.AO_B]
																									a1 = mem64[t1 + a64_enc.AO_B]
																									if a0 <=u 30 then
																										if a1 <=u 30 then
																											mem64[stack + frame.r_1] = a0
																											mem64[stack + frame.r_2] = a1
																											a2 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
																											t1 = mem64[t1 + a64_enc.AO_SIZE + a64_enc.AO_B]
																											if a2 == t1 then
																												mem64[stack + frame.base_r] = a2
																												u0 = 1
																												t1 = mem64[stack + frame.is_ldr]
																												if t1 ~= 0 then
																													if a0 == a1 then
																														u0 = 0
																													else
																														if a2 ~= 31 then
																															if a0 == a2 then
																																u0 = 0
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
																				if u0 ~= 0 then
																					// Evaluate off1, off2
																					a1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_E]
																					if a1 ~= 0 then
																						a0 = mem64[stack + frame.stmt1]
																						invoke advise.eval_pure_i64
																						mem64[stack + frame.ok] = r1
																						mem64[stack + frame.off1] = r0
																					else
																						t0 = 1
																						mem64[stack + frame.ok] = t0
																						t0 = 0
																						mem64[stack + frame.off1] = t0
																					end
																					t0 = mem64[stack + frame.ok]
																					if t0 ~= 0 then
																						t1 = ins2
																						t1 += a64_enc.AI_OPS
																						a1 = mem64[t1 + a64_enc.AO_SIZE + a64_enc.AO_E]
																						if a1 ~= 0 then
																							a0 = stmt2
																							invoke advise.eval_pure_i64
																							mem64[stack + frame.ok] = r1
																						else
																							r0 = 0
																							t0 = 1
																							mem64[stack + frame.ok] = t0
																						end
																						t0 = mem64[stack + frame.ok]
																						if t0 ~= 0 then
																							t1 = mem64[stack + frame.off1]
																							t0 = mem64[stack + frame.r_cls]
																							if t0 == a64_enc.RCLS_X then
																								a1 = 8
																							else
																								a1 = 4
																							end
																							a2 = t1
																							a2 += a1
																							if r0 == a2 then
																								a2 = a1
																								a2 -= 1
																								a2 &= t1
																								if a2 == 0 then
																									if a1 == 8 then
																										t1 >>>= 3
																									else
																										t1 >>>= 2
																									end
																									a0 = -64
																									if t1 >=s a0 then
																										if t1 <=s 63 then
																											t0 = mem64[stack + frame.stmt1]
																											a0 = mem64[t0 + sapphire.SN_FILE]
																											a1 = mem64[t0 + sapphire.SN_LINE]
																											addr.near @a2, d_r_pmem
																											invoke advise.is_suppressed_at
																											if r0 == 0 then
																												invoke advise.sb_begin
																												mem64[stack + frame.sbp] = r0
																												addr.near @a0, d_s_pm_m1
																												invoke advise.sb_cstr
																												t0 = mem64[stack + frame.is_ldr]
																												if t0 ~= 0 then
																													addr.near @a0, advise.m_ldp
																												else
																													addr.near @a0, advise.m_stp
																												end
																												invoke advise.sb_cstr
																												a0 = ' '
																												invoke advise.sb_ch
																												a0 = mem64[stack + frame.r_cls]
																												a1 = mem64[stack + frame.r_1]
																												invoke advise.sb_a64_reg
																												addr.near @a0, advise.s_cma
																												invoke advise.sb_cstr
																												a0 = mem64[stack + frame.r_cls]
																												a1 = mem64[stack + frame.r_2]
																												invoke advise.sb_a64_reg
																												addr.near @a0, d_s_pm_m2
																												invoke advise.sb_cstr
																												a0 = mem64[stack + frame.sbp]
																												invoke advise.sb_end
																												addr_stack @a1, frame.fd
																												addr.near @t0, d_r_pmem
																												mem64[a1 + advise.FD_RULE] = t0
																												t1 = mem64[stack + frame.stmt1]
																												t0 = mem64[t1 + sapphire.SN_FILE]
																												mem64[a1 + advise.FD_FILE] = t0
																												t0 = mem64[t1 + sapphire.SN_LINE]
																												mem64[a1 + advise.FD_LINE] = t0
																												mem64[a1 + advise.FD_MSG] = r0
																												addr.near @t0, d_s_pm_act
																												mem64[a1 + advise.FD_ACT] = t0
																												addr.near @t0, d_s_pm_can
																												mem64[a1 + advise.FD_CAN] = t0
																												addr.near @t0, d_s_pm_evs
																												mem64[a1 + advise.FD_EVS] = t0
																												addr.near @t0, d_s_pm_cs
																												mem64[a1 + advise.FD_CS] = t0
																												a0 = ctx
																												invoke advise.push_finding_rec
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
							idx += 1
						end
					end
				end
			end
		end
		ret
	end
d_r_pmem:   byte "paired-memory", 0
d_s_pm_m1:  byte "Adjacent accesses can be written `", 0
d_s_pm_m2:  byte ", ...` to save 1 instruction (4 bytes here) if normal (non-MMIO) memory; performance is CPU-dependent.", 0
d_s_pm_act: byte "adjacent ldr/str pair (8 bytes)", 0
d_s_pm_can: byte "ldp/stp pair (4 bytes, code-size choice)", 0
d_s_pm_evs: byte "single-entry adjacent accesses on same base within imm7 range; merging changes fault granularity", 0
d_s_pm_cs:  byte "intent question: -1 instruction, -4 bytes (8 -> 4)", 0

// a64_is_basic_mem_mnem(arg0=mnem) -> ret0=1/0
align 4
a64_is_basic_mem_mnem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0, tbl @ abi.s1, found @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s = a0
			found = 0
			if s ~= 0 then
				addr.near @tbl, d_bmem_tbl
				a1 = mem64[tbl]
				while a1 ~= 0 do
					addr.near @a0, d_bmem_tbl
					a1 += a0
					a0 = s
					invoke sys.streq
					if r0 ~= 0 then
						found = 1
						break
					end
					tbl += 8
					a1 = mem64[tbl]
				end
			end
			r0 = found
		end
		ret
	end
align 8
d_bmem_tbl:
	qword advise.m_ldr - d_bmem_tbl, advise.m_str - d_bmem_tbl, advise.m_ldrb - d_bmem_tbl, advise.m_strb - d_bmem_tbl, advise.m_ldrh - d_bmem_tbl, advise.m_strh - d_bmem_tbl, 0

// a64_extract_base_bump(arg0=st, arg1=A64Insn*) -> (ret0=ok, arg1=base_num, arg2=delta)
align 4
a64_extract_base_bump:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ins @ abi.s1, is_sub @ abi.s2, bnum @ abi.s3, ok @ abi.s4
		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct a1, a2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(delta: u64), align 16
			st = a0
			ins = a1
			ok = 0
			bnum = 0
			t0 = 0
			mem64[stack + frame.delta] = t0
			t0 = mem64[ins + a64_enc.AI_NOPS]
			if t0 == 3 then
				is_sub = -1
				a0 = mem64[ins + a64_enc.AI_MNEM]
				addr.near @a1, advise.m_add
				invoke sys.streq
				if r0 ~= 0 then
					is_sub = 0
				else
					a0 = mem64[ins + a64_enc.AI_MNEM]
					addr.near @a1, advise.m_sub
					invoke sys.streq
					if r0 ~= 0 then
						is_sub = 1
					end
				end
				if is_sub >=s 0 then
					t0 = ins
					t0 += a64_enc.AI_OPS
					t1:32 = mem16[t0 + a64_enc.AO_KIND]
					if t1 == a64_enc.AOP_REG then
						t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							t1:32 = mem16[t0 + AO_SIZE2 + a64_enc.AO_KIND]
							if t1 == a64_enc.AOP_IMM then
								a0:32 = mem16[t0 + a64_enc.AO_A]
								a1 = mem64[t0 + a64_enc.AO_B]
								t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
								if a0 == t1 then
									t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
									if a1 == t1 then
										t1 = 0
										if a0 == a64_enc.RCLS_SP then
											bnum = 31
											t1 = 1
										else
											if a0 == a64_enc.RCLS_X then
												if a1 <=u 30 then
													bnum = a1
													t1 = 1
												end
											end
										end
										if t1 ~= 0 then
											a0 = st
											a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
											invoke advise.eval_pure_i64
											if r1 ~= 0 then
												if is_sub ~= 0 then
													r0 = -r0
												end
												if r0 ~= 0 then
													t0 = -256
													if r0 >=s t0 then
														if r0 <=s 255 then
															mem64[stack + frame.delta] = r0
															ok = 1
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
			if ok ~= 0 then
				r0 = 1
				a1 = bnum
				a2 = mem64[stack + frame.delta]
			else
				r0 = 0
				a1 = 0
				a2 = 0
			end
		end
		ret
	end

// check_indexed_memory(arg0=AdviseCtx*) — AArch64 --intent
align 4
check_indexed_memory:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt2 @ abi.s3, stmt1 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ins1: u64, ins2: u64, bnum: u64, mem_st: u64, mem_ins: u64, ok: u64, sbp: u64, fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				t0 &= sapphire.ADVF_INTENT
				if t0 ~= 0 then
					addr.near @a0, d_r_imem
					invoke advise.is_rule_hidden
					if r0 == 0 then
						stmt_len = mem64[state + sapphire.ST_STMT_LEN]
						idx = 0
						while idx <s stmt_len do
							a0 = idx
							invoke core.stmt_ptr
							stmt2 = r0
							t0:32 = mem32[stmt2 + sapphire.SN_KIND]
							if t0 == sapphire.STMT_INSN then
								t0:32 = mem16[stmt2 + sapphire.SN_SUGAR]
								if t0 == 0 then
									a0 = ctx
									a1 = idx
									invoke advise.find_single_entry_prev_insn
									if r0 >=s 0 then
										a0 := r0
										invoke core.stmt_ptr
										stmt1 = r0
										t0:32 = mem16[stmt1 + sapphire.SN_SUGAR]
										if t0 == 0 then
											t0 = mem64[stmt1 + sapphire.SN_ARG1]
											t1 = mem64[stmt2 + sapphire.SN_ARG1]
											if t0 ~= 0 then
												if t1 ~= 0 then
													mem64[stack + frame.ins1] = t0
													mem64[stack + frame.ins2] = t1
													t0 = 0
													mem64[stack + frame.ok] = t0

													// Case 1 (post-index): ins1 = mem, ins2 = base bump
													t0 = mem64[stack + frame.ins1]
													a0 = mem64[t0 + a64_enc.AI_MNEM]
													invoke a64_is_basic_mem_mnem
													if r0 ~= 0 then
														t0 = mem64[stack + frame.ins1]
														t1 = mem64[t0 + a64_enc.AI_NOPS]
														if t1 == 2 then
															a0 = stmt2
															a1 = mem64[stack + frame.ins2]
															invoke a64_extract_base_bump
															if r0 ~= 0 then
																mem64[stack + frame.bnum] = a1
																mem64[stack + frame.mem_st] = stmt1
																t0 = mem64[stack + frame.ins1]
																mem64[stack + frame.mem_ins] = t0
																t0 = 1
																mem64[stack + frame.ok] = t0
															end
														end
													end

													// Case 2 (pre-index): ins1 = base bump, ins2 = mem
													t0 = mem64[stack + frame.ok]
													if t0 == 0 then
														t0 = mem64[stack + frame.ins2]
														a0 = mem64[t0 + a64_enc.AI_MNEM]
														invoke a64_is_basic_mem_mnem
														if r0 ~= 0 then
															t0 = mem64[stack + frame.ins2]
															t1 = mem64[t0 + a64_enc.AI_NOPS]
															if t1 == 2 then
																a0 = stmt1
																a1 = mem64[stack + frame.ins1]
																invoke a64_extract_base_bump
																if r0 ~= 0 then
																	mem64[stack + frame.bnum] = a1
																	mem64[stack + frame.mem_st] = stmt2
																	t0 = mem64[stack + frame.ins2]
																	mem64[stack + frame.mem_ins] = t0
																	t0 = 1
																	mem64[stack + frame.ok] = t0
																end
															end
														end
													end

													t0 = mem64[stack + frame.ok]
													if t0 ~= 0 then
														t0 = 0
														mem64[stack + frame.ok] = t0
														t0 = mem64[stack + frame.mem_ins]
														t0 += a64_enc.AI_OPS
														t1:32 = mem16[t0 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_REG then
															t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
															if t1 == a64_enc.AOP_MEM then
																t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
																if t1 == 0 then
																	t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
																	a0 = mem64[stack + frame.bnum]
																	if t1 == a0 then
																		t1 = 1
																		if a0 ~= 31 then
																			a1:32 = mem16[t0 + a64_enc.AO_A]
																			if a1 == a64_enc.RCLS_X then
																				a2 = mem64[t0 + a64_enc.AO_B]
																				if a2 == a0 then
																					t1 = 0
																				end
																			else
																				if a1 == a64_enc.RCLS_W then
																					a2 = mem64[t0 + a64_enc.AO_B]
																					if a2 == a0 then
																						t1 = 0
																					end
																				end
																			end
																		end
																		if t1 ~= 0 then
																			a1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_E]
																			if a1 == 0 then
																				t0 = 1
																				mem64[stack + frame.ok] = t0
																			else
																				a0 = mem64[stack + frame.mem_st]
																				invoke advise.eval_pure_i64
																				if r1 ~= 0 then
																					if r0 == 0 then
																						t0 = 1
																						mem64[stack + frame.ok] = t0
																					end
																				end
																			end
																		end
																	end
																end
															end
														end
													end

													t0 = mem64[stack + frame.ok]
													if t0 ~= 0 then
														a0 = mem64[stmt1 + sapphire.SN_FILE]
														a1 = mem64[stmt1 + sapphire.SN_LINE]
														addr.near @a2, d_r_imem
														invoke advise.is_suppressed_at
														if r0 == 0 then
															invoke advise.sb_begin
															mem64[stack + frame.sbp] = r0
															addr.near @a0, d_s_im_m1
															invoke advise.sb_cstr
															t0 = mem64[stack + frame.mem_ins]
															a0 = mem64[t0 + a64_enc.AI_MNEM]
															invoke advise.sb_cstr
															addr.near @a0, d_s_im_m2
															invoke advise.sb_cstr
															a0 = mem64[stack + frame.sbp]
															invoke advise.sb_end
															addr_stack @a1, frame.fd
															addr.near @t0, d_r_imem
															mem64[a1 + advise.FD_RULE] = t0
															t0 = mem64[stmt1 + sapphire.SN_FILE]
															mem64[a1 + advise.FD_FILE] = t0
															t0 = mem64[stmt1 + sapphire.SN_LINE]
															mem64[a1 + advise.FD_LINE] = t0
															mem64[a1 + advise.FD_MSG] = r0
															addr.near @t0, d_s_im_act
															mem64[a1 + advise.FD_ACT] = t0
															addr.near @t0, d_s_im_can
															mem64[a1 + advise.FD_CAN] = t0
															addr.near @t0, d_s_im_evs
															mem64[a1 + advise.FD_EVS] = t0
															addr.near @t0, d_s_pm_cs
															mem64[a1 + advise.FD_CS] = t0
															a0 = ctx
															invoke advise.push_finding_rec
														end
													end
												end
											end
										end
									end
								end
							end
							idx += 1
						end
					end
				end
			end
		end
		ret
	end
d_r_imem:   byte "indexed-memory", 0
d_s_im_m1:  byte "Pointer update and `", 0
d_s_im_m2:  byte "` can be folded into pre/post-indexed addressing to save 1 instruction (4 bytes here) if fault-time base state is not relied on.", 0
d_s_im_act: byte "ldr/str + add/sub base (8 bytes)", 0
d_s_im_can: byte "pre/post-indexed ldr/str (4 bytes, code-size choice)", 0
d_s_im_evs: byte "single-entry base update + zero-offset access within imm9 [-256, 255]", 0

// check_tail_call(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_tail_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, pidx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pst: u64, tgt: u64, found: u64, sbp: u64, fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 ~= 0 then
				addr.near @a0, d_r_tcall
				invoke advise.is_rule_hidden
				if r0 == 0 then
					stmt_len = mem64[state + sapphire.ST_STMT_LEN]
					cfg = mem64[ctx + advise.AC_CFG]
					idx = 1
					while idx <s stmt_len do
						a0 = idx
						invoke core.stmt_ptr
						t0:32 = mem32[r0 + sapphire.SN_KIND]
						if t0 == sapphire.STMT_INSN then
							t0:32 = mem16[r0 + sapphire.SN_SUGAR]
							if t0 == 0 then
								t0 = idx
								t1 = advise.CF_SIZE
								t0 *= t1
								t0 += cfg
								t1 = mem64[t0 + advise.CF_META]
								t1 &= advise.CFM_RET
								if t1 ~= 0 then
									t1 = mem64[t0 + advise.CF_INBR]
									if t1 == 0 then
										// Walk backward across anchors/private labels to find immediately preceding insn
										pidx = idx
										t0 = 0
										mem64[stack + frame.found] = t0
										while pidx ~= 0 do
											pidx -= 1
											a0 = pidx
											invoke core.stmt_ptr
											mem64[stack + frame.pst] = r0
											t0:32 = mem32[r0 + sapphire.SN_KIND]
											if t0 == sapphire.STMT_INSN then
												t0 = 1
												mem64[stack + frame.found] = t0
												break
											end
											if t0 ~= sapphire.STMT_ANCHOR then
												if t0 ~= 0 then
													break
												end
												a0 = mem64[r0 + sapphire.SN_ARG1]
												if a0 <s 0 then
													break
												end
												invoke core.sym_ptr
												t0 = mem64[r0 + sapphire.SM_KIND]
												if t0 ~= sapphire.SYM_PRIVATE_LABEL then
													break
												end
												t0 = pidx
												t1 = advise.CF_SIZE
												t0 *= t1
												t0 += cfg
												t1 = mem64[t0 + advise.CF_INBR]
												if t1 ~= 0 then
													break
												end
											end
										end
										t0 = mem64[stack + frame.found]
										if t0 ~= 0 then
											t0 = mem64[stack + frame.pst]
											t1:32 = mem16[t0 + sapphire.SN_SUGAR]
											if t1 == 0 then
												t0 = pidx
												t1 = advise.CF_SIZE
												t0 *= t1
												t0 += cfg
												t1 = mem64[t0 + advise.CF_META]
												t1 &= advise.CFM_CALL
												if t1 ~= 0 then
													t1 = mem64[t0 + advise.CF_BRTGT]
													if t1 ~= 0 then
														mem64[stack + frame.tgt] = t1
														t0 = mem64[stack + frame.pst]
														a0 = mem64[t0 + sapphire.SN_FILE]
														a1 = mem64[t0 + sapphire.SN_LINE]
														addr.near @a2, d_r_tcall
														invoke advise.is_suppressed_at
														if r0 == 0 then
															invoke advise.sb_begin
															mem64[stack + frame.sbp] = r0
															t0 = mem64[state + sapphire.ST_ARCH]
															if t0 == sapphire.ARCH_X86 then
																addr.near @a0, d_s_tc_x1
																invoke advise.sb_cstr
																a0 = mem64[stack + frame.tgt]
																invoke advise.sb_target_expr
																addr.near @a0, d_s_tc_x2
																invoke advise.sb_cstr
																a0 = mem64[stack + frame.tgt]
																invoke advise.sb_target_expr
																addr.near @a0, d_s_tc_x3
																invoke advise.sb_cstr
															else
																addr.near @a0, d_s_tc_a1
																invoke advise.sb_cstr
																a0 = mem64[stack + frame.tgt]
																invoke advise.sb_target_expr
																addr.near @a0, d_s_tc_a2
																invoke advise.sb_cstr
																a0 = mem64[stack + frame.tgt]
																invoke advise.sb_target_expr
																addr.near @a0, d_s_tc_a3
																invoke advise.sb_cstr
															end
															a0 = mem64[stack + frame.sbp]
															invoke advise.sb_end
															addr_stack @a1, frame.fd
															addr.near @t0, d_r_tcall
															mem64[a1 + advise.FD_RULE] = t0
															t1 = mem64[stack + frame.pst]
															t0 = mem64[t1 + sapphire.SN_FILE]
															mem64[a1 + advise.FD_FILE] = t0
															t0 = mem64[t1 + sapphire.SN_LINE]
															mem64[a1 + advise.FD_LINE] = t0
															mem64[a1 + advise.FD_MSG] = r0
															addr.near @t0, d_s_tc_act
															mem64[a1 + advise.FD_ACT] = t0
															addr.near @t0, d_s_tc_can
															mem64[a1 + advise.FD_CAN] = t0
															addr.near @t0, d_s_tc_evs
															mem64[a1 + advise.FD_EVS] = t0
															addr.near @t0, d_s_tc_cs
															mem64[a1 + advise.FD_CS] = t0
															a0 = ctx
															invoke advise.push_finding_rec
														end
													end
												end
											end
										end
									end
								end
							end
						end
						idx += 1
					end
				end
			end
		end
		ret
	end
d_r_tcall:  byte "tail-call", 0
d_s_tc_a1:  byte "`bl ", 0
d_s_tc_a2:  byte "` is immediately followed by `ret`. If `x30` holds the caller return address and ABI matches, `b ", 0
d_s_tc_a3:  byte "` saves 1 instruction (4 bytes here).", 0
d_s_tc_x1:  byte "`call ", 0
d_s_tc_x2:  byte "` is immediately followed by `ret`. If ABI and stack alignment match, `jmp ", 0
d_s_tc_x3:  byte "` avoids the return hop and saves `ret`.", 0
d_s_tc_act: byte "direct call + ret", 0
d_s_tc_can: byte "direct tail jump (requires compatible ABI)", 0
d_s_tc_evs: byte "direct call immediately precedes `ret` with no intervening label", 0
d_s_tc_cs:  byte "intent question: removes `ret` and return hop if ABI permits", 0

// check_leaf_frame(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_leaf_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, scan_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fn_name: u64, f0_idx: u64, f0: u64, f0_ins: u64, fsz: u64, finsns: u64, slim: u64, sk: u64, sk_ins: u64, nx: u64, ok: u64, sbp: u64, fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 ~= 0 then
				addr.near @a0, d_r_lfr
				invoke advise.is_rule_hidden
				if r0 == 0 then
					stmt_len = mem64[state + sapphire.ST_STMT_LEN]
					cfg = mem64[ctx + advise.AC_CFG]
					idx = 0
					while idx <s stmt_len do
						a0 = idx
						invoke core.stmt_ptr
						t0:32 = mem32[r0 + sapphire.SN_KIND]
						if t0 == 0 then
							a0 = mem64[r0 + sapphire.SN_ARG1]
							if a0 >=s 0 then
								invoke core.sym_ptr
								t0 = mem64[r0 + sapphire.SM_KIND]
								if t0 == sapphire.SYM_LABEL then
									t0 = mem64[r0 + sapphire.SM_NAME]
									mem64[stack + frame.fn_name] = t0
									a0 = idx
									a0 += 1
									invoke advise_rules.next_insn_idx
									if r0 >=s 0 then
										mem64[stack + frame.f0_idx] = r0
										a0 := r0
										invoke core.stmt_ptr
										mem64[stack + frame.f0] = r0
										t0:32 = mem16[r0 + sapphire.SN_BITS]
										if t0 == 64 then
											t0:32 = mem16[r0 + sapphire.SN_SUGAR]
											if t0 == 0 then
												t0 = mem64[r0 + sapphire.SN_ARG1]
												if t0 ~= 0 then
													mem64[stack + frame.f0_ins] = t0
													t1 = mem64[state + sapphire.ST_ARCH]
													if t1 == sapphire.ARCH_AARCH64 then
														// ---- AArch64: stp x29, x30, [sp, #-N]! ... ldp x29, x30, [sp], #N; ret ----
														a0 = mem64[t0 + a64_enc.AI_MNEM]
														addr.near @a1, advise.m_stp
														invoke sys.streq
														if r0 ~= 0 then
															t0 = mem64[stack + frame.f0_ins]
															t1 = mem64[t0 + a64_enc.AI_NOPS]
															if t1 == 3 then
																t0 += a64_enc.AI_OPS
																t1 = 0
																a0:32 = mem16[t0 + a64_enc.AO_KIND]
																if a0 == a64_enc.AOP_REG then
																	a0:32 = mem16[t0 + a64_enc.AO_A]
																	if a0 == a64_enc.RCLS_X then
																		a0 = mem64[t0 + a64_enc.AO_B]
																		if a0 == 29 then
																			a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
																			if a0 == a64_enc.AOP_REG then
																				a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
																				if a0 == a64_enc.RCLS_X then
																					a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
																					if a0 == 30 then
																						a0:32 = mem16[t0 + AO_SIZE2 + a64_enc.AO_KIND]
																						if a0 == a64_enc.AOP_MEM then
																							a0:32 = mem16[t0 + AO_SIZE2 + a64_enc.AO_A]
																							if a0 == a64_enc.AMEM_PRE then
																								a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_B]
																								if a0 == 31 then
																									t1 = 1
																								end
																							end
																						end
																					end
																				end
																			end
																		end
																	end
																end
																if t1 ~= 0 then
																	a0 = mem64[stack + frame.f0]
																	a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
																	invoke advise.eval_pure_i64
																	if r1 ~= 0 then
																		r0 = -r0
																		if r0 >s 0 then
																			mem64[stack + frame.fsz] = r0
																			scan_i = mem64[stack + frame.f0_idx]
																			scan_i += 1
																			t0 = 2
																			mem64[stack + frame.finsns] = t0
																			// Optional `mov x29, sp`
																			a0 = scan_i
																			invoke advise_rules.next_insn_idx
																			if r0 >=s 0 then
																				mem64[stack + frame.nx] = r0
																				a1 = r0
																				a0 = ctx
																				invoke advise.find_single_entry_prev_insn
																				t0 = mem64[stack + frame.f0_idx]
																				if r0 == t0 then
																					a0 = mem64[stack + frame.nx]
																					invoke core.stmt_ptr
																					t0 = mem64[r0 + sapphire.SN_ARG1]
																					if t0 ~= 0 then
																						mem64[stack + frame.sk_ins] = t0
																						a0 = mem64[t0 + a64_enc.AI_MNEM]
																						addr.near @a1, advise.m_mov
																						invoke sys.streq
																						if r0 ~= 0 then
																							t0 = mem64[stack + frame.sk_ins]
																							t1 = mem64[t0 + a64_enc.AI_NOPS]
																							if t1 == 2 then
																								t0 += a64_enc.AI_OPS
																								t1:32 = mem16[t0 + a64_enc.AO_KIND]
																								if t1 == a64_enc.AOP_REG then
																									t1:32 = mem16[t0 + a64_enc.AO_A]
																									if t1 == a64_enc.RCLS_X then
																										t1 = mem64[t0 + a64_enc.AO_B]
																										if t1 == 29 then
																											t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
																											if t1 == a64_enc.AOP_REG then
																												t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
																												if t1 == a64_enc.RCLS_SP then
																													scan_i = mem64[stack + frame.nx]
																													scan_i += 1
																													t0 = 3
																													mem64[stack + frame.finsns] = t0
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

																			mem64[stack + frame.slim] = stmt_len
																			t0 = 0
																			mem64[stack + frame.ok] = t0
																			t1 = mem64[stack + frame.slim]
																			while scan_i <s t1 do
																				a0 = scan_i
																				invoke core.stmt_ptr
																				mem64[stack + frame.sk] = r0
																				t0:32 = mem32[r0 + sapphire.SN_KIND]
																				if t0 == sapphire.STMT_ANCHOR then
																					// skip
																				else
																					if t0 == 0 then
																						a0 = mem64[r0 + sapphire.SN_ARG1]
																						if a0 <s 0 then
																							break
																						end
																						invoke core.sym_ptr
																						t0 = mem64[r0 + sapphire.SM_KIND]
																						if t0 == 0 then
																							break
																						end
																					else
																						if t0 ~= sapphire.STMT_INSN then
																							break
																						end
																						t0 = mem64[r0 + sapphire.SN_ARG1]
																						if t0 == 0 then
																							break
																						end
																						mem64[stack + frame.sk_ins] = t0
																						a0 = mem64[t0 + a64_enc.AI_MNEM]
																						addr.near @a1, advise.m_ldp
																						invoke sys.streq
																						t1 = 0
																						if r0 ~= 0 then
																							t0 = mem64[stack + frame.sk_ins]
																							a0 = mem64[t0 + a64_enc.AI_NOPS]
																							if a0 == 3 then
																								t0 += a64_enc.AI_OPS
																								a0:32 = mem16[t0 + a64_enc.AO_KIND]
																								if a0 == a64_enc.AOP_REG then
																									a0:32 = mem16[t0 + a64_enc.AO_A]
																									if a0 == a64_enc.RCLS_X then
																										a0 = mem64[t0 + a64_enc.AO_B]
																										if a0 == 29 then
																											a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
																											if a0 == a64_enc.AOP_REG then
																												a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
																												if a0 == a64_enc.RCLS_X then
																													a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
																													if a0 == 30 then
																														a0:32 = mem16[t0 + AO_SIZE2 + a64_enc.AO_KIND]
																														if a0 == a64_enc.AOP_MEM then
																															a0:32 = mem16[t0 + AO_SIZE2 + a64_enc.AO_A]
																															if a0 == a64_enc.AMEM_POST then
																																a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_B]
																																if a0 == 31 then
																																	t1 = 1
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
																						if t1 ~= 0 then
																							a0 = mem64[stack + frame.sk]
																							a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
																							invoke advise.eval_pure_i64
																							if r1 ~= 0 then
																								t0 = mem64[stack + frame.fsz]
																								if r0 == t0 then
																									a0 = scan_i
																									a0 += 1
																									invoke advise_rules.next_insn_idx
																									if r0 >=s 0 then
																										t0 = r0
																										t1 = advise.CF_SIZE
																										t0 *= t1
																										t0 += cfg
																										t1 = mem64[t0 + advise.CF_META]
																										t1 &= advise.CFM_RET
																										if t1 ~= 0 then
																											a1 = r0
																											a0 = ctx
																											invoke advise.find_single_entry_prev_insn
																											if r0 == scan_i then
																												t0 = 1
																												mem64[stack + frame.ok] = t0
																											end
																										end
																									end
																								end
																							end
																							break
																						end
																						// body instruction check
																						t0 = scan_i
																						t1 = advise.CF_SIZE
																						t0 *= t1
																						t0 += cfg
																						t1 = mem64[t0 + advise.CF_META]
																						a0 = advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
																						t1 &= a0
																						if t1 ~= 0 then
																							break
																						end
																						t1 = mem64[t0 + advise.CF_RREGS]
																						a0 = mem64[t0 + advise.CF_WREGS]
																						t1 |= a0
																						movi @a0, (1 << 29) | (1 << 30) | (1 << 31)
																						t1 &= a0
																						if t1 ~= 0 then
																							break
																						end
																					end
																				end
																				scan_i += 1
																				t1 = mem64[stack + frame.slim]
																			end
																			t0 = mem64[stack + frame.ok]
																			if t0 ~= 0 then
																				t1 = mem64[stack + frame.f0]
																				a0 = mem64[t1 + sapphire.SN_FILE]
																				a1 = mem64[t1 + sapphire.SN_LINE]
																				addr.near @a2, d_r_lfr
																				invoke advise.is_suppressed_at
																				if r0 == 0 then
																					invoke advise.sb_begin
																					mem64[stack + frame.sbp] = r0
																					addr.near @a0, d_s_lf_m1
																					invoke advise.sb_cstr
																					a0 = mem64[stack + frame.fn_name]
																					invoke advise.sb_cstr
																					addr.near @a0, d_s_lf_a2
																					invoke advise.sb_cstr
																					a0 = mem64[stack + frame.finsns]
																					invoke advise.sb_u64
																					addr.near @a0, d_s_lf_a3
																					invoke advise.sb_cstr
																					a0 = mem64[stack + frame.sbp]
																					invoke advise.sb_end
																					addr_stack @a1, frame.fd
																					addr.near @t0, d_r_lfr
																					mem64[a1 + advise.FD_RULE] = t0
																					t1 = mem64[stack + frame.f0]
																					t0 = mem64[t1 + sapphire.SN_FILE]
																					mem64[a1 + advise.FD_FILE] = t0
																					t0 = mem64[t1 + sapphire.SN_LINE]
																					mem64[a1 + advise.FD_LINE] = t0
																					mem64[a1 + advise.FD_MSG] = r0
																					addr.near @t0, d_s_lf_act
																					mem64[a1 + advise.FD_ACT] = t0
																					addr.near @t0, d_s_lf_can
																					mem64[a1 + advise.FD_CAN] = t0
																					addr.near @t0, d_s_lf_evs
																					mem64[a1 + advise.FD_EVS] = t0
																					addr.near @t0, d_s_lf_cs
																					mem64[a1 + advise.FD_CS] = t0
																					a0 = ctx
																					invoke advise.push_finding_rec
																				end
																			end
																		end
																	end
																end
															end
														end
													else
														// ---- x86-64: push rbp; mov rbp, rsp ... pop rbp; ret ----
														a0 = mem64[t0 + x86_enc.XI_MNEM]
														addr.near @a1, advise.xm_push
														invoke sys.streq
														if r0 ~= 0 then
															t0 = mem64[stack + frame.f0_ins]
															t1:32 = mem8[t0 + x86_enc.XI_NOPS]
															if t1 == 1 then
																t0 += x86_enc.XI_OPS
																t1:32 = mem8[t0 + x86_enc.XO_KIND]
																if t1 == x86_enc.XOP_REG then
																	t1 = smem8[t0 + x86_enc.XO_RCLS]
																	if t1 == x86_enc.XR_GP64 then
																		t1:32 = mem8[t0 + x86_enc.XO_RNUM]
																		if t1 == 5 then
																			a0 = mem64[stack + frame.f0_idx]
																			a0 += 1
																			invoke advise_rules.next_insn_idx
																			if r0 >=s 0 then
																				scan_i = r0
																				a1 = r0
																				a0 = ctx
																				invoke advise.find_single_entry_prev_insn
																				t0 = mem64[stack + frame.f0_idx]
																				if r0 == t0 then
																					a0 = scan_i
																					invoke core.stmt_ptr
																					t0:32 = mem16[r0 + sapphire.SN_SUGAR]
																					if t0 == 0 then
																						t0 = mem64[r0 + sapphire.SN_ARG1]
																						if t0 ~= 0 then
																							mem64[stack + frame.sk_ins] = t0
																							a0 = mem64[t0 + x86_enc.XI_MNEM]
																							addr.near @a1, advise.m_mov
																							invoke sys.streq
																							if r0 ~= 0 then
																								t0 = mem64[stack + frame.sk_ins]
																								t1:32 = mem8[t0 + x86_enc.XI_NOPS]
																								if t1 == 2 then
																									t0 += x86_enc.XI_OPS
																									t1 = 0
																									a0:32 = mem8[t0 + x86_enc.XO_KIND]
																									if a0 == x86_enc.XOP_REG then
																										a0 = smem8[t0 + x86_enc.XO_RCLS]
																										if a0 == x86_enc.XR_GP64 then
																											a0:32 = mem8[t0 + x86_enc.XO_RNUM]
																											if a0 == 5 then
																												a0:32 = mem8[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
																												if a0 == x86_enc.XOP_REG then
																													a0 = smem8[t0 + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
																													if a0 == x86_enc.XR_GP64 then
																														a0:32 = mem8[t0 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
																														if a0 == 4 then
																															t1 = 1
																														end
																													end
																												end
																											end
																										end
																									end
																									if t1 ~= 0 then
																										scan_i += 1
																										mem64[stack + frame.slim] = stmt_len
																										t0 = 0
																										mem64[stack + frame.ok] = t0
																										t1 = mem64[stack + frame.slim]
																										while scan_i <s t1 do
																											a0 = scan_i
																											invoke core.stmt_ptr
																											mem64[stack + frame.sk] = r0
																											t0:32 = mem32[r0 + sapphire.SN_KIND]
																											if t0 == sapphire.STMT_ANCHOR then
																												// skip
																											else
																												if t0 == 0 then
																													a0 = mem64[r0 + sapphire.SN_ARG1]
																													if a0 <s 0 then
																														break
																													end
																													invoke core.sym_ptr
																													t0 = mem64[r0 + sapphire.SM_KIND]
																													if t0 == 0 then
																														break
																													end
																												else
																													if t0 ~= sapphire.STMT_INSN then
																														break
																													end
																													t0 = mem64[r0 + sapphire.SN_ARG1]
																													if t0 == 0 then
																														break
																													end
																													mem64[stack + frame.sk_ins] = t0
																													a0 = mem64[t0 + x86_enc.XI_MNEM]
																													addr.near @a1, advise.xm_pop
																													invoke sys.streq
																													t1 = 0
																													if r0 ~= 0 then
																														t0 = mem64[stack + frame.sk_ins]
																														a0:32 = mem8[t0 + x86_enc.XI_NOPS]
																														if a0 == 1 then
																															t0 += x86_enc.XI_OPS
																															a0:32 = mem8[t0 + x86_enc.XO_KIND]
																															if a0 == x86_enc.XOP_REG then
																																a0 = smem8[t0 + x86_enc.XO_RCLS]
																																if a0 == x86_enc.XR_GP64 then
																																	a0:32 = mem8[t0 + x86_enc.XO_RNUM]
																																	if a0 == 5 then
																																		t1 = 1
																																	end
																																end
																															end
																														end
																													end
																													if t1 ~= 0 then
																														a0 = scan_i
																														a0 += 1
																														invoke advise_rules.next_insn_idx
																														if r0 >=s 0 then
																															t0 = r0
																															t1 = advise.CF_SIZE
																															t0 *= t1
																															t0 += cfg
																															t1 = mem64[t0 + advise.CF_META]
																															t1 &= advise.CFM_RET
																															if t1 ~= 0 then
																																a1 = r0
																																a0 = ctx
																																invoke advise.find_single_entry_prev_insn
																																if r0 == scan_i then
																																	t0 = 1
																																	mem64[stack + frame.ok] = t0
																																end
																															end
																														end
																														break
																													end
																													t0 = scan_i
																													t1 = advise.CF_SIZE
																													t0 *= t1
																													t0 += cfg
																													t1 = mem64[t0 + advise.CF_META]
																													a0 = advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
																													t1 &= a0
																													if t1 ~= 0 then
																														break
																													end
																													t1 = mem64[t0 + advise.CF_RREGS]
																													a0 = mem64[t0 + advise.CF_WREGS]
																													t1 |= a0
																													t1 &= (1 << 4) | (1 << 5)
																													if t1 ~= 0 then
																														break
																													end
																												end
																											end
																											scan_i += 1
																											t1 = mem64[stack + frame.slim]
																										end
																										t0 = mem64[stack + frame.ok]
																										if t0 ~= 0 then
																											t1 = mem64[stack + frame.f0]
																											a0 = mem64[t1 + sapphire.SN_FILE]
																											a1 = mem64[t1 + sapphire.SN_LINE]
																											addr.near @a2, d_r_lfr
																											invoke advise.is_suppressed_at
																											if r0 == 0 then
																												invoke advise.sb_begin
																												mem64[stack + frame.sbp] = r0
																												addr.near @a0, d_s_lf_m1
																												invoke advise.sb_cstr
																												a0 = mem64[stack + frame.fn_name]
																												invoke advise.sb_cstr
																												addr.near @a0, d_s_lf_x2
																												invoke advise.sb_cstr
																												a0 = mem64[stack + frame.sbp]
																												invoke advise.sb_end
																												addr_stack @a1, frame.fd
																												addr.near @t0, d_r_lfr
																												mem64[a1 + advise.FD_RULE] = t0
																												t1 = mem64[stack + frame.f0]
																												t0 = mem64[t1 + sapphire.SN_FILE]
																												mem64[a1 + advise.FD_FILE] = t0
																												t0 = mem64[t1 + sapphire.SN_LINE]
																												mem64[a1 + advise.FD_LINE] = t0
																												mem64[a1 + advise.FD_MSG] = r0
																												addr.near @t0, d_s_lf_act
																												mem64[a1 + advise.FD_ACT] = t0
																												addr.near @t0, d_s_lf_can
																												mem64[a1 + advise.FD_CAN] = t0
																												addr.near @t0, d_s_lf_evs
																												mem64[a1 + advise.FD_EVS] = t0
																												addr.near @t0, d_s_lf_cs
																												mem64[a1 + advise.FD_CS] = t0
																												a0 = ctx
																												invoke advise.push_finding_rec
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
						idx += 1
					end
				end
			end
		end
		ret
	end
d_r_lfr:    byte "leaf-frame", 0
d_s_lf_m1:  byte "Leaf function `", 0
d_s_lf_a2:  byte "` saves `x29`/`x30` without making calls or using the stack frame. Omitting it saves ", 0
d_s_lf_a3:  byte " instructions if unwinding is not required.", 0
d_s_lf_x2:  byte "` sets up `rbp` without making calls or touching the stack frame. Omitting prologue/epilogue saves 3 instructions if unwinding is not required.", 0
d_s_lf_act: byte "leaf function frame prologue/epilogue", 0
d_s_lf_can: byte "omit leaf frame setup/teardown if ABI/unwinding allows", 0
d_s_lf_evs: byte "bounded scan found no calls, syscalls, or frame/stack register uses", 0
d_s_lf_cs:  byte "intent question: removes leaf frame instructions if unwinding allows", 0

// ============================================================================
// Batch 3 Intent Loop Rules: loop-backedge, accumulator-chain, vectorization
// ============================================================================

// is_simple_loop_region(arg0=AdviseCtx*, arg1=head, arg2=backedge, arg3=max_insns, arg4=allow_internal_br) -> ret0=1/0
align 4
is_simple_loop_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, k @ abi.s1, backedge @ abi.s2, max_ins @ abi.s3, icnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(head: u64, allow_br: u64, ok: u64), align 16
			t0 = 0
			mem64[stack + frame.ok] = t0
			if a1 <u a2 then
				cfg = mem64[a0 + advise.AC_CFG]
				k = a1
				mem64[stack + frame.head] = a1
				backedge = a2
				max_ins = a3
				mem64[stack + frame.allow_br] = a4
				icnt = 0
				t0 = 1
				mem64[stack + frame.ok] = t0
				while k <=u backedge do
					a0 = k
					invoke core.stmt_ptr
					t0:32 = mem32[r0 + sapphire.SN_KIND]
					if t0 ~= 0 then
						if t0 ~= sapphire.STMT_ANCHOR then
							if t0 ~= sapphire.STMT_INSN then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							icnt += 1
							if max_ins >s 0 then
								if icnt >s max_ins then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
							end
							t0 = k
							t1 = advise.CF_SIZE
							t0 *= t1
							t0 += cfg
							t0 = mem64[t0 + advise.CF_META]
							t1 = advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
							t1 &= t0
							if t1 ~= 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							if k <u backedge then
								t1 = mem64[stack + frame.allow_br]
								if t1 == 0 then
									t1 = t0
									t1 &= advise.CFM_UNCOND | advise.CFM_COND
									if t1 ~= 0 then
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
								elseif t1 == 2 then
									// Allow loop-exit branches (target outside [head, backedge]), reject internal diamond/continue branches
									a1 = mem64[stack + frame.head]
									t1 = t0
									t1 &= advise.CFM_COND
									if t1 ~= 0 then
										t1 = k
										a0 = advise.CF_SIZE
										t1 *= a0
										t1 += cfg
										a0 = mem64[t1 + advise.CF_SUCC1]
										if a0 >=s a1 then
											if a0 <=s backedge then
												t0 = 0
												mem64[stack + frame.ok] = t0
												break
											end
										end
									end
									t1 = t0
									t1 &= advise.CFM_UNCOND
									if t1 ~= 0 then
										t1 = k
										a0 = advise.CF_SIZE
										t1 *= a0
										t1 += cfg
										a0 = mem64[t1 + advise.CF_SUCC0]
										if a0 >=s a1 then
											if a0 <=s backedge then
												t0 = 0
												mem64[stack + frame.ok] = t0
												break
											end
										end
									end
								end
							end
						end
					end
					k += 1
				end
				t0 = mem64[stack + frame.ok]
				if t0 ~= 0 then
					if icnt <s 2 then
						t0 = 0
						mem64[stack + frame.ok] = t0
					end
				end
			end
			r0 = mem64[stack + frame.ok]
		end
		ret
	end

// check_loop_backedge(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_loop_backedge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, st @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h0: u64, br: u64, sbp: u64, fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 ~= 0 then
				addr.near @a0, d_r_lbe
				invoke advise.is_rule_hidden
				if r0 == 0 then
					stmt_len = mem64[state + sapphire.ST_STMT_LEN]
					cfg = mem64[ctx + advise.AC_CFG]
					idx = 0
					while idx <s stmt_len do
						a0 = idx
						invoke core.stmt_ptr
						st = r0
						t0:32 = mem32[st + sapphire.SN_KIND]
						if t0 == sapphire.STMT_INSN then
							t0 = idx
							t1 = advise.CF_SIZE
							t0 *= t1
							t0 += cfg
							t1 = mem64[t0 + advise.CF_META]
							t1 &= advise.CFM_UNCOND
							if t1 ~= 0 then
								a0 = mem64[t0 + advise.CF_SUCC0]
								if a0 >=s 0 then
									if a0 <s idx then
										invoke advise_rules.next_insn_idx
										if r0 >=s 0 then
											if r0 <s idx then
												mem64[stack + frame.h0] = r0
												mem64[stack + frame.br] = r0
												t0 = r0
												t1 = advise.CF_SIZE
												t0 *= t1
												t0 += cfg
												t1 = mem64[t0 + advise.CF_META]
												t1 &= advise.CFM_COND
												if t1 == 0 then
													a0 := r0
													a0 += 1
													invoke advise_rules.next_insn_idx
													t1 = 0
													if r0 >=s 0 then
														if r0 <s idx then
															mem64[stack + frame.br] = r0
															t0 = r0
															t1 = advise.CF_SIZE
															t0 *= t1
															t0 += cfg
															t1 = mem64[t0 + advise.CF_META]
															t1 &= advise.CFM_COND
														end
													end
												end
												if t1 ~= 0 then
													t0 = mem64[stack + frame.br]
													t1 = advise.CF_SIZE
													t0 *= t1
													t0 += cfg
													t0 = mem64[t0 + advise.CF_SUCC1]
													if t0 >s idx then
														a0 = mem64[st + sapphire.SN_FILE]
														a1 = mem64[st + sapphire.SN_LINE]
														addr.near @a2, d_r_lbe
														invoke advise.is_suppressed_at
														if r0 == 0 then
															a0 = mem64[stack + frame.h0]
															invoke core.stmt_ptr
															t0 = mem64[r0 + sapphire.SN_LINE]
															mem64[stack + frame.br] = t0
															invoke advise.sb_begin
															mem64[stack + frame.sbp] = r0
															addr.near @a0, d_s_lb_m1
															invoke advise.sb_cstr
															a0 = mem64[stack + frame.br]
															invoke advise.sb_u64
															addr.near @a0, d_s_lb_m2
															invoke advise.sb_cstr
															a0 = mem64[stack + frame.sbp]
															invoke advise.sb_end
															addr_stack @a1, frame.fd
															addr.near @t0, d_r_lbe
															mem64[a1 + advise.FD_RULE] = t0
															t0 = mem64[st + sapphire.SN_FILE]
															mem64[a1 + advise.FD_FILE] = t0
															t0 = mem64[st + sapphire.SN_LINE]
															mem64[a1 + advise.FD_LINE] = t0
															mem64[a1 + advise.FD_MSG] = r0
															addr.near @t0, d_s_lb_act
															mem64[a1 + advise.FD_ACT] = t0
															addr.near @t0, d_s_lb_can
															mem64[a1 + advise.FD_CAN] = t0
															addr.near @t0, d_s_lb_evs
															mem64[a1 + advise.FD_EVS] = t0
															addr.near @t0, d_s_lb_cs
															mem64[a1 + advise.FD_CS] = t0
															a0 = ctx
															invoke advise.push_finding_rec
														end
													end
												end
											end
										end
									end
								end
							end
						end
						idx += 1
					end
				end
			end
		end
		ret
	end
d_r_lbe:    byte "loop-backedge", 0
d_s_lb_m1:  byte "Loop backedge jumps unconditionally back to the header test at line ", 0
d_s_lb_m2:  byte " (2 branches per iteration). Guarding entry and using a bottom-tested `repeat ... until` executes 1 branch per iteration.", 0
d_s_lb_act: byte "top-tested loop: header exit branch + unconditional backedge", 0
d_s_lb_can: byte "guarded bottom-tested loop (`if ... then repeat ... until ... end`)", 0
d_s_lb_evs: byte "unconditional backward branch targets a loop header whose exit test branches past this jump", 0
d_s_lb_cs:  byte "intent question: trades duplicated entry guard for 1 fewer branch per iteration", 0

// check_accumulator_chain(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_accumulator_chain:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, k @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt_b: u64, op_b: u64, fst_b: u64, clob_m: u64, head: u64, ins: u64, mnem: u64, reg: u64, ok: u64, fs: u64, rcnt: u64, max_r: u64, sbp: u64, fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 ~= 0 then
				addr.near @a0, d_r_acc
				invoke advise.is_rule_hidden
				if r0 == 0 then
					a0 = 768
					invoke sys.alloc
					mem64[stack + frame.cnt_b] = r0
					t0 = r0
					t0 += 256
					mem64[stack + frame.op_b] = t0
					t0 += 256
					mem64[stack + frame.fst_b] = t0

					stmt_len = mem64[state + sapphire.ST_STMT_LEN]
					cfg = mem64[ctx + advise.AC_CFG]
					idx = 0
					while idx <s stmt_len do
						a0 = idx
						invoke core.stmt_ptr
						t0:32 = mem32[r0 + sapphire.SN_KIND]
						if t0 == sapphire.STMT_INSN then
							t0 = idx
							t1 = advise.CF_SIZE
							t0 *= t1
							t0 += cfg
							a0 = mem64[t0 + advise.CF_META]
							t1 = -1
							a1 = a0
							a1 &= advise.CFM_COND
							if a1 ~= 0 then
								a1 = mem64[t0 + advise.CF_SUCC1]
								if a1 >=s 0 then
									if a1 <s idx then
										t1 = a1
									end
								end
							end
							if t1 <s 0 then
								a1 = a0
								a1 &= advise.CFM_UNCOND
								if a1 ~= 0 then
									a1 = mem64[t0 + advise.CF_SUCC0]
									if a1 >=s 0 then
										if a1 <s idx then
											t1 = a1
										end
									end
								end
							end
							if t1 >=s 0 then
								mem64[stack + frame.head] = t1
								a0 = ctx
								a1 = t1
								a2 = idx
								a3 = 0
								a4 = 2
								invoke is_simple_loop_region
								if r0 ~= 0 then
									// Zero per-loop tracking arrays (96 qwords)
									t0 = mem64[stack + frame.cnt_b]
									t1 = 0
									a0 = 0
									while t1 <s 96 do
										mem64[t0 + t1 * 8] = a0
										t1 += 1
									end
									mem64[stack + frame.clob_m] = a0

									k = mem64[stack + frame.head]
									while k <s idx do
										a0 = k
										invoke core.stmt_ptr
										t0:32 = mem32[r0 + sapphire.SN_KIND]
										if t0 == sapphire.STMT_INSN then
											t0 = mem64[r0 + sapphire.SN_ARG1]
											if t0 ~= 0 then
												mem64[stack + frame.ins] = t0
												t1 = 0
												mem64[stack + frame.ok] = t1
												t1 = mem64[state + sapphire.ST_ARCH]
												if t1 == sapphire.ARCH_X86 then
													a0 = mem64[t0 + x86_enc.XI_MNEM]
													mem64[stack + frame.mnem] = a0
													addr.near @a1, advise.m_add
													invoke sys.streq
													if r0 == 0 then
														a0 = mem64[stack + frame.mnem]
														addr.near @a1, advise.d_xm_xor
														invoke sys.streq
													end
													if r0 == 0 then
														a0 = mem64[stack + frame.mnem]
														addr.near @a1, advise.d_xm_or
														invoke sys.streq
													end
													if r0 == 0 then
														a0 = mem64[stack + frame.mnem]
														addr.near @a1, advise.m_and
														invoke sys.streq
													end
													if r0 ~= 0 then
														t0 = mem64[stack + frame.ins]
														t1:32 = mem8[t0 + x86_enc.XI_NOPS]
														if t1 == 2 then
															t1:32 = mem8[t0 + x86_enc.XI_LOCK]
															a0:32 = mem8[t0 + x86_enc.XI_REP]
															t1 |= a0
															a0:32 = mem8[t0 + x86_enc.XI_OSZ]
															t1 |= a0
															a0:32 = mem8[t0 + x86_enc.XI_ASZ]
															t1 |= a0
															if t1 == 0 then
																t0 += x86_enc.XI_OPS
																t1:32 = mem8[t0 + x86_enc.XO_KIND]
																if t1 == x86_enc.XOP_REG then
																	t1 = smem8[t0 + x86_enc.XO_RCLS]
																	if t1 == x86_enc.XR_GP64 then
																		t1:32 = mem8[t0 + x86_enc.XO_RNUM]
																		if t1 ~= 4 then
																			a0:32 = mem8[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
																			if a0 == x86_enc.XOP_REG then
																				mem64[stack + frame.reg] = t1
																				t0 = 1
																				mem64[stack + frame.ok] = t0
																			else
																				if a0 == x86_enc.XOP_MEM then
																					mem64[stack + frame.reg] = t1
																					t0 = 1
																					mem64[stack + frame.ok] = t0
																				end
																			end
																		end
																	end
																end
															end
														end
													end
												else
													// AArch64: add/eor/orr/and xR, xR, xSrc (3 ops)
													a0 = mem64[t0 + a64_enc.AI_MNEM]
													mem64[stack + frame.mnem] = a0
													addr.near @a1, advise.m_add
													invoke sys.streq
													if r0 == 0 then
														a0 = mem64[stack + frame.mnem]
														addr.near @a1, advise.d_m_eor
														invoke sys.streq
													end
													if r0 == 0 then
														a0 = mem64[stack + frame.mnem]
														addr.near @a1, advise.d_m_orr
														invoke sys.streq
													end
													if r0 == 0 then
														a0 = mem64[stack + frame.mnem]
														addr.near @a1, advise.m_and
														invoke sys.streq
													end
													if r0 ~= 0 then
														t0 = mem64[stack + frame.ins]
														t1 = mem64[t0 + a64_enc.AI_NOPS]
														if t1 == 3 then
															t0 += a64_enc.AI_OPS
															t1:32 = mem16[t0 + a64_enc.AO_KIND]
															if t1 == a64_enc.AOP_REG then
																t1:32 = mem16[t0 + a64_enc.AO_A]
																if t1 == a64_enc.RCLS_X then
																	t1 = mem64[t0 + a64_enc.AO_B]
																	if t1 <=u 30 then
																		a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
																		if a0 == a64_enc.AOP_REG then
																			a0:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
																			if a0 == a64_enc.RCLS_X then
																				a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
																				if a0 == t1 then
																					a0:32 = mem16[t0 + AO_SIZE2 + a64_enc.AO_KIND]
																					if a0 == a64_enc.AOP_REG then
																						mem64[stack + frame.reg] = t1
																						t0 = 1
																						mem64[stack + frame.ok] = t0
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

												t0 = mem64[stack + frame.ok]
												if t0 ~= 0 then
													// Record associative op mnem on reg
													t0 = mem64[stack + frame.reg]
													t1 = mem64[stack + frame.op_b]
													a0 = mem64[t1 + t0 * 8]
													if a0 == 0 then
														a1 = mem64[stack + frame.mnem]
														mem64[t1 + t0 * 8] = a1
														t1 = mem64[stack + frame.fst_b]
														mem64[t1 + t0 * 8] = k
														t1 = mem64[stack + frame.cnt_b]
														a0 = mem64[t1 + t0 * 8]
														a0 += 1
														mem64[t1 + t0 * 8] = a0
													else
														a1 = mem64[stack + frame.mnem]
														invoke sys.streq
														t0 = mem64[stack + frame.reg]
														if r0 ~= 0 then
															t1 = mem64[stack + frame.cnt_b]
															a0 = mem64[t1 + t0 * 8]
															a0 += 1
															mem64[t1 + t0 * 8] = a0
														else
															addr.near @t1, advise.d_bit32_tbl
															a0 = mem32[t1 + t0 * 4]
															t1 = mem64[stack + frame.clob_m]
															t1 |= a0
															mem64[stack + frame.clob_m] = t1
														end
													end
												else
													// Clobber check
													t0 = k
													t1 = advise.CF_SIZE
													t0 *= t1
													t0 += cfg
													t0 = mem64[t0 + advise.CF_WREGS]
													t1 = mem64[stack + frame.clob_m]
													t1 |= t0
													mem64[stack + frame.clob_m] = t1
													t0 = mem64[state + sapphire.ST_ARCH]
													if t0 == 0 then
														t0 = mem64[stack + frame.ins]
														t1:32 = mem8[t0 + x86_enc.XI_NOPS]
														if t1 ~= 0 then
															t0 += x86_enc.XI_OPS
															t1:32 = mem8[t0 + x86_enc.XO_KIND]
															if t1 == x86_enc.XOP_REG then
																t1 = smem8[t0 + x86_enc.XO_RCLS]
																a0 = 0
																if t1 == x86_enc.XR_GP64 then
																	a0 = 1
																else
																	if t1 == x86_enc.XR_GP32 then
																		a0 = 1
																	else
																		if t1 == x86_enc.XR_GP16 then
																			a0 = 1
																		else
																			if t1 == x86_enc.XR_GP8 then
																				a0 = 1
																			end
																		end
																	end
																end
																if a0 ~= 0 then
																	a0 = mem64[stack + frame.mnem]
																	addr.near @a1, advise.m_cmp
																	invoke sys.streq
																	if r0 == 0 then
																		a0 = mem64[stack + frame.mnem]
																		addr.near @a1, advise.xm_test
																		invoke sys.streq
																	end
																	if r0 == 0 then
																		a0 = mem64[stack + frame.mnem]
																		addr.near @a1, advise.xm_push
																		invoke sys.streq
																	end
																	if r0 == 0 then
																		t0 = mem64[stack + frame.ins]
																		t0 += x86_enc.XI_OPS
																		t1:32 = mem8[t0 + x86_enc.XO_RNUM]
																		if t1 <u 16 then
																			addr.near @a0, advise.d_bit32_tbl
																			t0 = mem32[a0 + t1 * 4]
																			t1 = mem64[stack + frame.clob_m]
																			t1 |= t0
																			mem64[stack + frame.clob_m] = t1
																		end
																	end
																end
															end
														end
													else
														t0 = mem64[stack + frame.ins]
														t1 = mem64[t0 + a64_enc.AI_NOPS]
														if t1 ~= 0 then
															t0 += a64_enc.AI_OPS
															t1:32 = mem16[t0 + a64_enc.AO_KIND]
															if t1 == a64_enc.AOP_REG then
																t1:32 = mem16[t0 + a64_enc.AO_A]
																a0 = 0
																if t1 == a64_enc.RCLS_X then
																	a0 = 1
																else
																	if t1 == a64_enc.RCLS_W then
																		a0 = 1
																	end
																end
																if a0 ~= 0 then
																	a0 = mem64[stack + frame.mnem]
																	addr.near @a1, advise.d_m_movk
																	invoke sys.streq
																	if r0 ~= 0 then
																		t0 = mem64[stack + frame.ins]
																		t0 += a64_enc.AI_OPS
																		t1 = mem64[t0 + a64_enc.AO_B]
																		if t1 <u 31 then
																			addr.near @a0, advise.d_bit32_tbl
																			t0 = mem32[a0 + t1 * 4]
																			t1 = mem64[stack + frame.clob_m]
																			t1 |= t0
																			mem64[stack + frame.clob_m] = t1
																		end
																	end
																end
															end
														end
													end
												end
											end
										end
										k += 1
									end

									// Scan registers for primary accumulator chain
									t0 = mem64[state + sapphire.ST_ARCH]
									if t0 == sapphire.ARCH_X86 then
										t0 = 16
									else
										t0 = 31
									end
									mem64[stack + frame.max_r] = t0
									k = 0
									while k <s t0 do
										t1 = mem64[stack + frame.cnt_b]
										a0 = mem64[t1 + k * 8]
										if a0 >=s 2 then
											mem64[stack + frame.rcnt] = a0
											addr.near @t1, advise.d_bit32_tbl
											a0 = mem32[t1 + k * 4]
											t1 = mem64[stack + frame.clob_m]
											t1 &= a0
											if t1 == 0 then
												t1 = mem64[stack + frame.fst_b]
												a0 = mem64[t1 + k * 8]
												invoke core.stmt_ptr
												mem64[stack + frame.fs] = r0
												a1 = mem64[r0 + sapphire.SN_LINE]
												a0 = mem64[r0 + sapphire.SN_FILE]
												addr.near @a2, d_r_acc
												invoke advise.is_suppressed_at
												if r0 == 0 then
													invoke advise.sb_begin
													mem64[stack + frame.sbp] = r0
													addr.near @a0, d_s_ac_m1
													invoke advise.sb_cstr
													t0 = mem64[state + sapphire.ST_ARCH]
													if t0 == sapphire.ARCH_X86 then
														a0 = k
														invoke advise.x64_reg64_name
														a0 := r0
														invoke advise.sb_cstr
													else
														a0 = 'x'
														invoke advise.sb_ch
														a0 = k
														invoke advise.sb_u64
													end
													addr.near @a0, d_s_ac_m2
													invoke advise.sb_cstr
													a0 = mem64[stack + frame.rcnt]
													invoke advise.sb_u64
													addr.near @a0, d_s_ac_m3
													invoke advise.sb_cstr
													t1 = mem64[stack + frame.op_b]
													a0 = mem64[t1 + k * 8]
													invoke advise.sb_cstr
													addr.near @a0, d_s_ac_m4
													invoke advise.sb_cstr
													a0 = mem64[stack + frame.sbp]
													invoke advise.sb_end
													addr_stack @a1, frame.fd
													addr.near @t0, d_r_acc
													mem64[a1 + advise.FD_RULE] = t0
													t1 = mem64[stack + frame.fs]
													t0 = mem64[t1 + sapphire.SN_FILE]
													mem64[a1 + advise.FD_FILE] = t0
													t0 = mem64[t1 + sapphire.SN_LINE]
													mem64[a1 + advise.FD_LINE] = t0
													mem64[a1 + advise.FD_MSG] = r0
													addr.near @t0, d_s_ac_act
													mem64[a1 + advise.FD_ACT] = t0
													addr.near @t0, d_s_ac_can
													mem64[a1 + advise.FD_CAN] = t0
													addr.near @t0, d_s_ac_evs
													mem64[a1 + advise.FD_EVS] = t0
													addr.near @t0, d_s_ac_cs
													mem64[a1 + advise.FD_CS] = t0
													a0 = ctx
													invoke advise.push_finding_rec
													break
												end
											end
										end
										k += 1
										t0 = mem64[stack + frame.max_r]
									end
								end
							end
						end
						idx += 1
					end
				end
			end
		end
		ret
	end
d_r_acc:    byte "accumulator-chain", 0
d_s_ac_m1:  byte "Register `", 0
d_s_ac_m2:  byte "` carries a ", 0
d_s_ac_m3:  byte "-step serial `", 0
d_s_ac_m4:  byte "` dependency chain in this loop. Splitting across independent accumulators can expose ILP if spare registers are available.", 0
d_s_ac_act: byte "serial associative accumulator chain per iteration", 0
d_s_ac_can: byte "accumulate into 2+ independent registers and combine after the loop", 0
d_s_ac_evs: byte "call-free backward loop carries 2+ associative updates on one register without resetting it", 0
d_s_ac_cs:  byte "intent question: microarchitectural ILP vs. register pressure and code size", 0

// check_vectorization(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_vectorization:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, k @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(head: u64, has_mem: u64, has_pb: u64, has_cd: u64, mbases: u64, sk: u64, ins: u64, rnum: u64, immv: u64, fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 ~= 0 then
				addr.near @a0, d_r_vec
				invoke advise.is_rule_hidden
				if r0 == 0 then
					stmt_len = mem64[state + sapphire.ST_STMT_LEN]
					cfg = mem64[ctx + advise.AC_CFG]
					idx = 0
					while idx <s stmt_len do
						a0 = idx
						invoke core.stmt_ptr
						t0:32 = mem32[r0 + sapphire.SN_KIND]
						if t0 == sapphire.STMT_INSN then
							t0 = idx
							t1 = advise.CF_SIZE
							t0 *= t1
							t0 += cfg
							t1 = mem64[t0 + advise.CF_META]
							t1 &= advise.CFM_COND
							if t1 ~= 0 then
								a1 = mem64[t0 + advise.CF_SUCC1]
								if a1 >=s 0 then
									if a1 <s idx then
										mem64[stack + frame.head] = a1
										a0 = ctx
										a2 = idx
										a3 = 0
										a4 = 0
										invoke is_simple_loop_region
										if r0 ~= 0 then
											t0 = 0
											mem64[stack + frame.has_mem] = t0
											mem64[stack + frame.has_pb] = t0
											mem64[stack + frame.has_cd] = t0
											mem64[stack + frame.mbases] = t0

											// Pass 1: collect memory base regs & detect mem ops
											k = mem64[stack + frame.head]
											while k <s idx do
												a0 = k
												invoke core.stmt_ptr
												t0:32 = mem32[r0 + sapphire.SN_KIND]
												if t0 == sapphire.STMT_INSN then
													t0 = mem64[r0 + sapphire.SN_ARG1]
													if t0 ~= 0 then
														t1 = mem64[state + sapphire.ST_ARCH]
														if t1 == 0 then
															a0:32 = mem8[t0 + x86_enc.XI_NOPS]
															a1 = t0
															a1 += x86_enc.XI_OPS
															a2 = 0
															while a2 <s a0 do
																t1:32 = mem8[a1 + x86_enc.XO_KIND]
																if t1 == x86_enc.XOP_MEM then
																	t1 = 1
																	mem64[stack + frame.has_mem] = t1
																	t1 = mem64[a1 + x86_enc.XO_BASE_CLS]
																	if t1 ~= 0 then
																		t1 = mem64[a1 + x86_enc.XO_BASE_NUM]
																		if t1 <u 16 then
																			addr.near @a3, advise.d_bit32_tbl
																			t1 = mem32[a3 + t1 * 4]
																			a4 = mem64[stack + frame.mbases]
																			a4 |= t1
																			mem64[stack + frame.mbases] = a4
																		end
																	end
																end
																a1 += x86_enc.XO_SIZE
																a2 += 1
															end
														else
															a0 = mem64[t0 + a64_enc.AI_NOPS]
															a1 = t0
															a1 += a64_enc.AI_OPS
															a2 = 0
															while a2 <s a0 do
																t1:32 = mem16[a1 + a64_enc.AO_KIND]
																if t1 == a64_enc.AOP_VLIST then
																	// Already vectorized NEON ld1/st1 loop
																	t1 = 0
																	mem64[stack + frame.has_mem] = t1
																	goto .vec_p1_skip
																end
																if t1 == a64_enc.AOP_REG then
																	t1:32 = mem16[a1 + a64_enc.AO_A]
																	if t1 == a64_enc.RCLS_Q then
																		t1 = 0
																		mem64[stack + frame.has_mem] = t1
																		goto .vec_p1_skip
																	end
																	if t1 == a64_enc.RCLS_V then
																		t1 = 0
																		mem64[stack + frame.has_mem] = t1
																		goto .vec_p1_skip
																	end
																elseif t1 == a64_enc.AOP_MEM then
																	t1 = 1
																	mem64[stack + frame.has_mem] = t1
																	t1 = mem64[a1 + a64_enc.AO_B]
																	if t1 <u 31 then
																		addr.near @a3, advise.d_bit32_tbl
																		t1 = mem32[a3 + t1 * 4]
																		a4 = mem64[stack + frame.mbases]
																		a4 |= t1
																		mem64[stack + frame.mbases] = a4
																		t1:32 = mem16[a1 + a64_enc.AO_A]
																		if t1 ~= 0 then
																			t1 = 1
																			mem64[stack + frame.has_pb] = t1
																		end
																	end
																end
																a1 += a64_enc.AO_SIZE
																a2 += 1
															end
														end
													end
												end
												k += 1
											end
											.vec_p1_skip:

											// Pass 2: detect pointer bump (add base, 1..16) and counter decrement
											t0 = mem64[stack + frame.has_mem]
											if t0 ~= 0 then
												k = mem64[stack + frame.head]
												while k <s idx do
													a0 = k
													invoke core.stmt_ptr
													mem64[stack + frame.sk] = r0
													t0:32 = mem32[r0 + sapphire.SN_KIND]
													if t0 == sapphire.STMT_INSN then
														t0 = mem64[r0 + sapphire.SN_ARG1]
														if t0 ~= 0 then
															mem64[stack + frame.ins] = t0
															t1 = mem64[state + sapphire.ST_ARCH]
															if t1 == sapphire.ARCH_X86 then
																a0 = mem64[t0 + x86_enc.XI_MNEM]
																addr.near @a1, advise.d_xm_dec
																invoke sys.streq
																if r0 ~= 0 then
																	t0 = mem64[stack + frame.ins]
																	t1:32 = mem8[t0 + x86_enc.XI_NOPS]
																	if t1 == 1 then
																		t0 += x86_enc.XI_OPS
																		t1:32 = mem8[t0 + x86_enc.XO_KIND]
																		if t1 == x86_enc.XOP_REG then
																			t1:32 = mem8[t0 + x86_enc.XO_RNUM]
																			if t1 <u 16 then
																				addr.near @a0, advise.d_bit32_tbl
																				t1 = mem32[a0 + t1 * 4]
																				a0 = mem64[stack + frame.mbases]
																				a0 &= t1
																				if a0 == 0 then
																					t0 = 1
																					mem64[stack + frame.has_cd] = t0
																				end
																			end
																		end
																	end
																else
																	t0 = mem64[stack + frame.ins]
																	t1:32 = mem8[t0 + x86_enc.XI_NOPS]
																	if t1 == 2 then
																		t0 += x86_enc.XI_OPS
																		t1:32 = mem8[t0 + x86_enc.XO_KIND]
																		if t1 == x86_enc.XOP_REG then
																			t1:32 = mem8[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
																			if t1 == x86_enc.XOP_IMM then
																				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
																				mem64[stack + frame.rnum] = t1
																				a0 = mem64[stack + frame.sk]
																				a1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
																				invoke advise.eval_pure_u32
																				if r1 ~= 0 then
																					mem64[stack + frame.immv] = r0
																					t1 = mem64[stack + frame.rnum]
																					if t1 <u 16 then
																						addr.near @a0, advise.d_bit32_tbl
																						t1 = mem32[a0 + t1 * 4]
																					else
																						t1 = 0
																					end
																					a0 = mem64[stack + frame.mbases]
																					a0 &= t1
																					if a0 ~= 0 then
																						t0 = mem64[stack + frame.ins]
																						a0 = mem64[t0 + x86_enc.XI_MNEM]
																						addr.near @a1, advise.m_add
																						invoke sys.streq
																						if r0 ~= 0 then
																							t0 = mem64[stack + frame.immv]
																							if t0 >=u 1 then
																								if t0 <=u 16 then
																									t0 = 1
																									mem64[stack + frame.has_pb] = t0
																								end
																							end
																						end
																					else
																						t0 = mem64[stack + frame.immv]
																						if t0 == 1 then
																							t0 = mem64[stack + frame.ins]
																							a0 = mem64[t0 + x86_enc.XI_MNEM]
																							addr.near @a1, advise.m_sub
																							invoke sys.streq
																							if r0 ~= 0 then
																								t0 = 1
																								mem64[stack + frame.has_cd] = t0
																							end
																						end
																					end
																				end
																			end
																		end
																	end
																end
															else
																// AArch64: add/sub/subs r, r, imm
																t1 = mem64[t0 + a64_enc.AI_NOPS]
																if t1 == 3 then
																	t0 += a64_enc.AI_OPS
																	t1:32 = mem16[t0 + a64_enc.AO_KIND]
																	if t1 == a64_enc.AOP_REG then
																		t1:32 = mem16[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
																		if t1 == a64_enc.AOP_REG then
																			t1:32 = mem16[t0 + AO_SIZE2 + a64_enc.AO_KIND]
																			if t1 == a64_enc.AOP_IMM then
																				t1 = mem64[t0 + a64_enc.AO_B]
																				a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
																				if t1 == a0 then
																					if t1 <u 31 then
																						mem64[stack + frame.rnum] = t1
																						a0 = mem64[stack + frame.sk]
																						a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
																						invoke advise.eval_pure_u32
																						if r1 ~= 0 then
																							mem64[stack + frame.immv] = r0
																							t1 = mem64[stack + frame.rnum]
																							addr.near @a0, advise.d_bit32_tbl
																							t1 = mem32[a0 + t1 * 4]
																							a0 = mem64[stack + frame.mbases]
																							a0 &= t1
																							if a0 ~= 0 then
																								t0 = mem64[stack + frame.ins]
																								a0 = mem64[t0 + a64_enc.AI_MNEM]
																								addr.near @a1, advise.m_add
																								invoke sys.streq
																								if r0 ~= 0 then
																									t0 = mem64[stack + frame.immv]
																									if t0 >=u 1 then
																										if t0 <=u 16 then
																											t0 = 1
																											mem64[stack + frame.has_pb] = t0
																										end
																									end
																								end
																							else
																								t0 = mem64[stack + frame.immv]
																								if t0 == 1 then
																									t0 = mem64[stack + frame.ins]
																									a0 = mem64[t0 + a64_enc.AI_MNEM]
																									addr.near @a1, advise.m_sub
																									invoke sys.streq
																									if r0 == 0 then
																										t0 = mem64[stack + frame.ins]
																										a0 = mem64[t0 + a64_enc.AI_MNEM]
																										addr.near @a1, advise.m_subs
																										invoke sys.streq
																									end
																									if r0 ~= 0 then
																										t0 = 1
																										mem64[stack + frame.has_cd] = t0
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
													k += 1
												end

												t0 = mem64[stack + frame.has_pb]
												if t0 ~= 0 then
													t0 = mem64[stack + frame.has_cd]
													if t0 ~= 0 then
														a0 = mem64[stack + frame.head]
														invoke advise_rules.next_insn_idx
														if r0 >=s 0 then
															a0 := r0
															invoke core.stmt_ptr
															a1 := r0
															a0 = ctx
															addr.near @a2, d_dt_vec
															invoke emit_intent_finding
														end
													end
												end
											end
										end
									end
								end
							end
						end
						idx += 1
					end
				end
			end
		end
		ret
	end
d_r_vec:    byte "vectorization", 0
d_s_vc_msg: byte "Straight-line unit-stride scalar memory loop may benefit from SIMD vectorization (NEON/SSE/AVX) if inputs do not alias and trip counts are large.", 0
d_s_vc_act: byte "scalar unit-stride memory loop", 0
d_s_vc_can: byte "vectorized SIMD loop + scalar tail (requires non-aliasing buffers and sufficient trip count)", 0
d_s_vc_evs: byte "call-free straight-line bottom-tested loop with unit-stride pointer increment and countdown", 0
d_s_vc_cs:  byte "intent question: SIMD throughput vs. tail-loop overhead and aliasing contract", 0

// ============================================================================
// Batch 4 Intent Rules (#157): fp-gpr-bounce, stack-scratch-reload,
// unfused-setcc-branch, div-in-loop, pow2-imul
// ============================================================================

// streq_tbl(arg0=cstr, arg1=tbl_of_rel_offsets_term_0) -> ret0=1/0
align 4
streq_tbl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0, tbl @ abi.s1, cur @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s = a0
			tbl = a1
			cur = a1
			if s == 0 then
				r0 = 0
				goto .st_done
			end
			.st_lp:
			a1 = mem64[cur]
			if a1 == 0 then
				r0 = 0
				goto .st_done
			end
			a1 += tbl
			a0 = s
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 1
				goto .st_done
			end
			cur += 8
			goto .st_lp
			.st_done:
		end
		ret
	end

// emit_intent_finding(arg0=AdviseCtx*, arg1=Stmt*, arg2=desc_tbl[6 rel qwords])
align 4
emit_intent_finding:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, st @ abi.s1, dt @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fd: u8[64]), align 16
			ctx = a0
			st = a1
			dt = a2
			a0 = mem64[st + sapphire.SN_FILE]
			a1 = mem64[st + sapphire.SN_LINE]
			a2 = mem64[dt]
			a2 += dt
			invoke advise.is_suppressed_at
			if r0 == 0 then
				addr_stack @a1, frame.fd
				t0 = mem64[dt]
				t0 += dt
				mem64[a1 + advise.FD_RULE] = t0
				t0 = mem64[st + sapphire.SN_FILE]
				mem64[a1 + advise.FD_FILE] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[a1 + advise.FD_LINE] = t0
				t0 = mem64[dt + 8]
				t0 += dt
				mem64[a1 + advise.FD_MSG] = t0
				t0 = mem64[dt + 16]
				t0 += dt
				mem64[a1 + advise.FD_ACT] = t0
				t0 = mem64[dt + 24]
				t0 += dt
				mem64[a1 + advise.FD_CAN] = t0
				t0 = mem64[dt + 32]
				t0 += dt
				mem64[a1 + advise.FD_EVS] = t0
				t0 = mem64[dt + 40]
				t0 += dt
				mem64[a1 + advise.FD_CS] = t0
				a0 = ctx
				invoke advise.push_finding_rec
			end
		end
		ret
	end

// is_pow2_expr(arg0=Stmt*, arg1=Expr*) -> ret0=1 if pure const power-of-2 > 1
align 4
is_pow2_expr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		frame save abi.lr, align 16
			invoke advise.eval_pure_i64
			if r1 == 0 then
				r0 = 0
				goto .ip2_done
			end
			if r0 <=s 1 then
				r0 = 0
				goto .ip2_done
			end
			t0 = r0
			t0 -= 1
			t0 &= r0
			if t0 == 0 then
				r0 = 1
			else
				r0 = 0
			end
			.ip2_done:
		end
		ret
	end

// bb_next_insn(arg0=AdviseCtx*, arg1=stmt_idx) -> ret0=next STMT_INSN idx in same basic block or -1
align 4
bb_next_insn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, j @ abi.s1, stmt_len @ abi.s2, cfg @ abi.s3, orig_reg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			j = a1
			cfg = mem64[ctx + advise.AC_CFG]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			if j <s 0 then
				r0 = -1
				goto .bn_done
			end
			if j >=s stmt_len then
				r0 = -1
				goto .bn_done
			end
			t0 = j
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			t1 = mem64[t0 + advise.CF_META]
			t1 &= advise.CFM_UNCOND | advise.CFM_COND | advise.CFM_CALL | advise.CFM_RET
			if t1 ~= 0 then
				r0 = -1
				goto .bn_done
			end
			a0 = j
			invoke core.stmt_ptr
			orig_reg = mem64[r0 + sapphire.SN_SRC_REG]
			j += 1
			while j <s stmt_len do
				a0 = j
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_SRC_REG]
				if t0 ~= orig_reg then
					r0 = -1
					goto .bn_done
				end
				t0 = j
				t1 = advise.CF_SIZE
				t0 *= t1
				t0 += cfg
				t1 = mem64[t0 + advise.CF_INBR]
				if t1 ~= 0 then
					r0 = -1
					goto .bn_done
				end
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 == sapphire.STMT_INSN then
					r0 = j
					goto .bn_done
				elseif t0 == sapphire.STMT_LABEL then
					a0 = mem64[r0 + sapphire.SN_ARG1]
					if a0 <s 0 then
						r0 = -1
						goto .bn_done
					end
					invoke core.sym_ptr
					t1 = mem64[r0 + sapphire.SM_KIND]
					if t1 == sapphire.SYM_LABEL then
						r0 = -1
						goto .bn_done
					end
				elseif t0 ~= sapphire.STMT_ANCHOR then
					if t0 ~= sapphire.STMT_ALIGN then
						r0 = -1
						goto .bn_done
					end
				end
				j += 1
			end
			r0 = -1
			.bn_done:
		end
		ret
	end

// classify_fp_gpr_move(arg0=arch, arg1=ins*) -> ret0=dir(0=none,1=fp->gp,2=gp->fp), ret1=gpr_num
align 4
classify_fp_gpr_move:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let arch @ abi.s0, ins @ abi.s1, ops @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			arch = a0
			ins = a1
			if ins == 0 then
				goto .cfg_no
			end
			if arch == sapphire.ARCH_AARCH64 then
				t0 = mem64[ins + a64_enc.AI_NOPS]
				if t0 ~= 2 then
					goto .cfg_no
				end
				a0 = mem64[ins + a64_enc.AI_MNEM]
				if a0 == 0 then
					goto .cfg_no
				end
				addr.near @a1, d_m_fmov
				invoke sys.streq
				if r0 == 0 then
					goto .cfg_no
				end
				ops = ins
				ops += a64_enc.AI_OPS
				t0:32 = mem16[ops + a64_enc.AO_KIND]
				t1:32 = mem16[ops + a64_enc.AO_SIZE + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_REG then
					goto .cfg_no
				end
				if t1 ~= a64_enc.AOP_REG then
					goto .cfg_no
				end
				t0:32 = mem16[ops + a64_enc.AO_A]
				t1:32 = mem16[ops + a64_enc.AO_SIZE + a64_enc.AO_A]
				if t0 >=s a64_enc.RCLS_X then
					if t0 <=s a64_enc.RCLS_W then
						if t1 >=s a64_enc.RCLS_S then
							if t1 <=s a64_enc.RCLS_D then
								r1 = mem64[ops + a64_enc.AO_B]
								r0 = 1
								goto .cfg_done
							end
						end
					end
				end
				if t0 >=s a64_enc.RCLS_S then
					if t0 <=s a64_enc.RCLS_D then
						if t1 >=s a64_enc.RCLS_X then
							if t1 <=s a64_enc.RCLS_W then
								r1 = mem64[ops + a64_enc.AO_SIZE + a64_enc.AO_B]
								r0 = 2
								goto .cfg_done
							end
						end
					end
				end
				goto .cfg_no
			end
			t0:32 = mem8[ins + x86_enc.XI_NOPS]
			if t0 ~= 2 then
				goto .cfg_no
			end
			a0 = mem64[ins + x86_enc.XI_MNEM]
			addr.near @a1, d_tbl_x_fpmov
			invoke streq_tbl
			if r0 == 0 then
				goto .cfg_no
			end
			ops = ins
			ops += x86_enc.XI_OPS
			t0:32 = mem8[ops + x86_enc.XO_KIND]
			t1:32 = mem8[ops + x86_enc.XO_SIZE + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_REG then
				goto .cfg_no
			end
			if t1 ~= x86_enc.XOP_REG then
				goto .cfg_no
			end
			t0 = smem8[ops + x86_enc.XO_RCLS]
			t1 = smem8[ops + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
			if t1 == x86_enc.XR_XMM then
				if t0 >=s x86_enc.XR_GP32 then
					if t0 <=s x86_enc.XR_GP64 then
						r1:32 = mem8[ops + x86_enc.XO_RNUM]
						r0 = 1
						goto .cfg_done
					end
				end
			elseif t0 == x86_enc.XR_XMM then
				if t1 >=s x86_enc.XR_GP32 then
					if t1 <=s x86_enc.XR_GP64 then
						r1:32 = mem8[ops + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
						r0 = 2
						goto .cfg_done
					end
				end
			end
			.cfg_no:
			r0 = 0
			r1 = 0
			.cfg_done:
		end
		ret
	end

// match_sp_mem(arg0=arch, arg1=stmt, arg2=ins, arg3=want_load) -> ret0=ok, ret1=off, arg2=width_cls
align 4
match_sp_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let arch @ abi.s0, st @ abi.s1, ins @ abi.s2, wload @ abi.s3, wcls @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			arch = a0
			st = a1
			ins = a2
			wload = a3
			if ins == 0 then
				goto .msm_no
			end
			if arch == sapphire.ARCH_AARCH64 then
				t0 = mem64[ins + a64_enc.AI_NOPS]
				if t0 ~= 2 then
					goto .msm_no
				end
				a0 = mem64[ins + a64_enc.AI_MNEM]
				if a0 == 0 then
					goto .msm_no
				end
				if wload ~= 0 then
					addr.near @a1, d_m_ldr
				else
					addr.near @a1, d_m_str
				end
				invoke sys.streq
				if r0 == 0 then
					goto .msm_no
				end
				a2 = ins
				a2 += a64_enc.AI_OPS
				t0:32 = mem16[a2 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_REG then
					goto .msm_no
				end
				wcls:32 = mem16[a2 + a64_enc.AO_A]
				// Allow GP (X/W) and FP/SIMD (S/D/Q) stack scratch spills/reloads
				t0 = 0
				if wcls == a64_enc.RCLS_X then
					t0 = 1
				elseif wcls == a64_enc.RCLS_W then
					t0 = 1
				elseif wcls == a64_enc.RCLS_S then
					t0 = 1
				elseif wcls == a64_enc.RCLS_D then
					t0 = 1
				elseif wcls == a64_enc.RCLS_Q then
					t0 = 1
				end
				if t0 == 0 then
					goto .msm_no
				end
				a2 += a64_enc.AO_SIZE
				t0:32 = mem16[a2 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					goto .msm_no
				end
				t0:32 = mem16[a2 + a64_enc.AO_A]
				if t0 ~= a64_enc.AMEM_OFF then
					goto .msm_no
				end
				t0 = mem64[a2 + a64_enc.AO_B]
				if t0 ~= 31 then
					goto .msm_no
				end
				a1 = mem64[a2 + a64_enc.AO_E]
			else
				t0:32 = mem8[ins + x86_enc.XI_NOPS]
				if t0 ~= 2 then
					goto .msm_no
				end
				a0 = mem64[ins + x86_enc.XI_MNEM]
				if a0 == 0 then
					goto .msm_no
				end
				t0 = mem8[a0]
				if t0 == 'v' then
					a0 += 1
				end
				addr.near @a1, d_tbl_x_spmem
				invoke streq_tbl
				if r0 == 0 then
					goto .msm_no
				end
				a2 = ins
				a2 += x86_enc.XI_OPS
				a3 = a2
				a3 += x86_enc.XO_SIZE
				if wload ~= 0 then
					t0 = a2
					a2 = a3
					a3 = t0
				end
				// a2 = mem op, a3 = reg op
				t0:32 = mem8[a3 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .msm_no
				end
				wcls = smem8[a3 + x86_enc.XO_RCLS]
				t0 = 0
				if wcls == x86_enc.XR_GP32 then
					t0 = 1
				elseif wcls == x86_enc.XR_GP64 then
					t0 = 1
				elseif wcls == x86_enc.XR_XMM then
					t0 = 1
				elseif wcls == x86_enc.XR_YMM then
					t0 = 1
				end
				if t0 == 0 then
					goto .msm_no
				end
				t0:32 = mem8[a2 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_MEM then
					goto .msm_no
				end
				t0 = mem64[a2 + x86_enc.XO_BASE_CLS]
				if t0 ~= x86_enc.XR_GP64 then
					goto .msm_no
				end
				t0 = mem64[a2 + x86_enc.XO_BASE_NUM]
				if t0 ~= 4 then
					goto .msm_no
				end
				t0:32 = mem8[a2 + x86_enc.XO_IDX_CLS]
				if t0 ~= 0 then
					goto .msm_no
				end
				a1 = mem64[a2 + x86_enc.XO_DISP]
			end
			if a1 ~= 0 then
				a0 = st
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .msm_no
				end
				r1 := r0
			else
				r1 = 0
			end
			r0 = wcls
			goto .msm_done
			.msm_no:
			r0 = 0
			r1 = 0
			.msm_done:
		end
		ret
	end

// check_fp_gpr_bounce(arg0=AdviseCtx*) — --intent
align 4
check_fp_gpr_bounce:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt1 @ abi.s3, arch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gpr: u64, j: u64, steps: u64, cfg: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .fb_done
			end
			addr.near @a0, d_r_fp_bounce
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .fb_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[ctx + advise.AC_CFG]
			mem64[stack + frame.cfg] = t0
			idx = 0
			while idx <s stmt_len do
				a0 = idx
				invoke core.stmt_ptr
				stmt1 = r0
				t0:32 = mem32[stmt1 + sapphire.SN_KIND]
				if t0 == sapphire.STMT_INSN then
					a0 = arch
					a1 = mem64[stmt1 + sapphire.SN_ARG1]
					invoke classify_fp_gpr_move
					if r0 == 1 then
						mem64[stack + frame.gpr] = r1
						a0 = ctx
						a1 = idx
						invoke bb_next_insn
						mem64[stack + frame.j] = r0
						t0 = 0
						mem64[stack + frame.steps] = t0
						.fb_win:
						t0 = mem64[stack + frame.steps]
						if t0 >=s 4 then
							goto .fb_next
						end
						a0 = mem64[stack + frame.j]
						if a0 <s 0 then
							goto .fb_next
						end
						invoke core.stmt_ptr
						a1 = mem64[r0 + sapphire.SN_ARG1]
						a0 = arch
						invoke classify_fp_gpr_move
						if r0 == 2 then
							t0 = mem64[stack + frame.gpr]
							if r1 == t0 then
								a0 = ctx
								a1 = stmt1
								addr.near @a2, d_dt_fb
								invoke emit_intent_finding
								goto .fb_next
							end
						elseif r0 == 1 then
							t0 = mem64[stack + frame.gpr]
							if r1 == t0 then
								goto .fb_next
							end
						else
							a0 = mem64[stack + frame.j]
							t1 = advise.CF_SIZE
							a0 *= t1
							t1 = mem64[stack + frame.cfg]
							a0 += t1
							t0 = mem64[a0 + advise.CF_RREGS]
							t1 = mem64[a0 + advise.CF_WREGS]
							t0 |= t1
															a1 = mem64[stack + frame.gpr]
															if a1 <u 32 then
																addr.near @a0, advise.d_bit32_tbl
																t1 = mem32[a0 + a1 * 4]
																t0 &= t1
																if t0 ~= 0 then
																	goto .fb_next
																end
															end
						end
						t0 = mem64[stack + frame.steps]
						t0 += 1
						mem64[stack + frame.steps] = t0
						a0 = ctx
						a1 = mem64[stack + frame.j]
						invoke bb_next_insn
						mem64[stack + frame.j] = r0
						goto .fb_win
					end
				end
				.fb_next:
				idx += 1
			end
			.fb_done:
		end
		ret
	end

// check_stack_scratch_reload(arg0=AdviseCtx*) — --intent
align 4
check_stack_scratch_reload:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt2 @ abi.s3, arch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off1: u64, w1: u64, j: u64, steps: u64, cfg: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .sr_done
			end
			addr.near @a0, d_r_stk_rel
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .sr_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[ctx + advise.AC_CFG]
			mem64[stack + frame.cfg] = t0
			idx = 0
			while idx <s stmt_len do
				a0 = idx
				invoke core.stmt_ptr
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 ~= sapphire.STMT_INSN then
					goto .sr_next
				end
				a1 := r0
				a2 = mem64[a1 + sapphire.SN_ARG1]
				a0 = arch
				a3 = 0
				invoke match_sp_mem
				if r0 == 0 then
					goto .sr_next
				end
				mem64[stack + frame.w1] = r0
				mem64[stack + frame.off1] = r1

				a0 = ctx
				a1 = idx
				invoke bb_next_insn
				mem64[stack + frame.j] = r0
				t0 = 0
				mem64[stack + frame.steps] = t0
				.sr_win:
				t0 = mem64[stack + frame.steps]
				if t0 >=s 6 then
					goto .sr_next
				end
				a0 = mem64[stack + frame.j]
				if a0 <s 0 then
					goto .sr_next
				end
				t1 = advise.CF_SIZE
				a0 *= t1
				t1 = mem64[stack + frame.cfg]
				a0 += t1
				t0 = mem64[a0 + advise.CF_WREGS]
				if arch == sapphire.ARCH_AARCH64 then
					movi @t1, 0x80000000
				else
					t1 = 16
				end
				t0 &= t1
				if t0 ~= 0 then
					goto .sr_next
				end
				a0 = mem64[stack + frame.j]
				invoke core.stmt_ptr
				stmt2 = r0
				a2 = mem64[stmt2 + sapphire.SN_ARG1]
				if a2 == 0 then
					goto .sr_next
				end
				// Stop on any intervening memory store
				if arch == sapphire.ARCH_AARCH64 then
					a0 = mem64[a2 + a64_enc.AI_MNEM]
					if a0 == 0 then
						goto .sr_next
					end
					t0 = mem8[a0]
					if t0 == 's' then
						t1 = mem8[a0 + 1]
						if t1 == 't' then
							goto .sr_next
						end
					end
				else
					t0:32 = mem8[a2 + x86_enc.XI_NOPS]
					if t0 >=s 1 then
						t1:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_KIND]
						if t1 == x86_enc.XOP_MEM then
							goto .sr_next
						end
					end
				end
				a0 = arch
				a1 = stmt2
				a3 = 1
				invoke match_sp_mem
				if r0 ~= 0 then
					// Match same [rsp/sp + off] slot regardless of width (catches mismatched-width STLF stalls too!)
					t0 = mem64[stack + frame.off1]
					if r1 == t0 then
						a0 = ctx
						a1 = stmt2
						addr.near @a2, d_dt_sr
						invoke emit_intent_finding
						goto .sr_next
					end
				end
				t0 = mem64[stack + frame.steps]
				t0 += 1
				mem64[stack + frame.steps] = t0
				a0 = ctx
				a1 = mem64[stack + frame.j]
				invoke bb_next_insn
				mem64[stack + frame.j] = r0
				goto .sr_win
				.sr_next:
				idx += 1
			end
			.sr_done:
		end
		ret
	end

// check_unfused_setcc_branch(arg0=AdviseCtx*) — --intent
align 4
check_unfused_setcc_branch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt1 @ abi.s3, arch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg: u64, j: u64, k: u64, ins2: u64, st2: u64, cfg: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .sb_done
			end
			addr.near @a0, d_r_setcc_br
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .sb_done
			end
			t0 = mem64[ctx + advise.AC_CFG_CONV]
			if t0 == 0 then
				goto .sb_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[ctx + advise.AC_CFG]
			mem64[stack + frame.cfg] = t0
			idx = 0
			while idx <s stmt_len do
				a0 = idx
				invoke core.stmt_ptr
				stmt1 = r0
				t0:32 = mem32[stmt1 + sapphire.SN_KIND]
				if t0 ~= sapphire.STMT_INSN then
					goto .sb_next
				end
				a1 = mem64[stmt1 + sapphire.SN_ARG1]
				if a1 == 0 then
					goto .sb_next
				end
				if arch == sapphire.ARCH_AARCH64 then
					t0 = mem64[a1 + a64_enc.AI_NOPS]
					if t0 ~= 2 then
						goto .sb_next
					end
					a0 = mem64[a1 + a64_enc.AI_MNEM]
					if a0 == 0 then
						goto .sb_next
					end
					mem64[stack + frame.ins2] = a1
					addr.near @a1, d_m_cset
					invoke sys.streq
					if r0 == 0 then
						goto .sb_next
					end
					a1 = mem64[stack + frame.ins2]
					a1 += a64_enc.AI_OPS
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .sb_next
					end
					t0 = mem64[a1 + a64_enc.AO_B]
					mem64[stack + frame.reg] = t0
					a0 = ctx
					a1 = idx
					invoke bb_next_insn
					if r0 <s 0 then
						goto .sb_next
					end
					mem64[stack + frame.j] = r0
					a0 := r0
					invoke core.stmt_ptr
					mem64[stack + frame.st2] = r0
					a1 = mem64[r0 + sapphire.SN_ARG1]
					if a1 == 0 then
						goto .sb_next
					end
					mem64[stack + frame.ins2] = a1
					t0 = mem64[a1 + a64_enc.AI_NOPS]
					if t0 ~= 2 then
						goto .sb_next
					end
					a0 = mem64[a1 + a64_enc.AI_MNEM]
					addr.near @a1, d_tbl_a_cbz
					invoke streq_tbl
					if r0 ~= 0 then
						a1 = mem64[stack + frame.ins2]
						a1 += a64_enc.AI_OPS
						t0:32 = mem16[a1 + a64_enc.AO_KIND]
						if t0 ~= a64_enc.AOP_REG then
							goto .sb_next
						end
						t0 = mem64[a1 + a64_enc.AO_B]
						t1 = mem64[stack + frame.reg]
						if t0 ~= t1 then
							goto .sb_next
						end
						t0 = mem64[stack + frame.j]
						mem64[stack + frame.k] = t0
						goto .sb_live
					end
					a0 = mem64[stack + frame.ins2]
					a0 = mem64[a0 + a64_enc.AI_MNEM]
					if a0 == 0 then
						goto .sb_next
					end
					addr.near @a1, advise.m_cmp
					invoke sys.streq
					if r0 == 0 then
						goto .sb_next
					end
					a1 = mem64[stack + frame.ins2]
					a1 += a64_enc.AI_OPS
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .sb_next
					end
					t0 = mem64[a1 + a64_enc.AO_B]
					t1 = mem64[stack + frame.reg]
					if t0 ~= t1 then
						goto .sb_next
					end
					a1 += a64_enc.AO_SIZE
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_IMM then
						goto .sb_next
					end
					a0 = mem64[stack + frame.st2]
					a1 = mem64[a1 + a64_enc.AO_E]
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .sb_next
					end
					if r0 ~= 0 then
						goto .sb_next
					end
					a0 = ctx
					a1 = mem64[stack + frame.j]
					invoke bb_next_insn
					if r0 <s 0 then
						goto .sb_next
					end
					mem64[stack + frame.k] = r0
					a0 := r0
					invoke core.stmt_ptr
					a1 = mem64[r0 + sapphire.SN_ARG1]
					if a1 == 0 then
						goto .sb_next
					end
					a0 = mem64[a1 + a64_enc.AI_MNEM]
					addr.near @a1, d_tbl_a_beq
					invoke streq_tbl
					if r0 == 0 then
						goto .sb_next
					end
					goto .sb_live
				end

				// x86-64: set<cc> r -> [movzx r, r] -> (test r, r | cmp r, 0) -> je/jz/jne/jnz
				t0:32 = mem8[a1 + x86_enc.XI_NOPS]
				if t0 ~= 1 then
					goto .sb_next
				end
				a0 = mem64[a1 + x86_enc.XI_MNEM]
				if a0 == 0 then
					goto .sb_next
				end
				t0 = mem8[a0]
				if t0 ~= 's' then
					goto .sb_next
				end
				t0 = mem8[a0 + 1]
				if t0 ~= 'e' then
					goto .sb_next
				end
				t0 = mem8[a0 + 2]
				if t0 ~= 't' then
					goto .sb_next
				end
				t0 = mem8[a0 + 3]
				if t0 == 0 then
					goto .sb_next
				end
				t0:32 = mem8[a1 + x86_enc.XI_OPS + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .sb_next
				end
				t0:32 = mem8[a1 + x86_enc.XI_OPS + x86_enc.XO_RNUM]
				mem64[stack + frame.reg] = t0

				// Skip x86 float ==/~= after [v]ucomiss/[v]ucomisd/[v]comiss/[v]comisd (NaN-sensitive)
				a0 = ctx
				a1 = idx
				invoke advise.find_single_entry_prev_insn
				if r0 >=s 0 then
					a0 := r0
					invoke core.stmt_ptr
					t0:32 = mem32[r0 + sapphire.SN_KIND]
					if t0 == sapphire.STMT_INSN then
						a1 = mem64[r0 + sapphire.SN_ARG1]
						if a1 ~= 0 then
							a0 = mem64[a1 + x86_enc.XI_MNEM]
							addr.near @a1, d_tbl_x_ucomi
							invoke streq_tbl
							if r0 ~= 0 then
								a1 = mem64[stmt1 + sapphire.SN_ARG1]
								a0 = mem64[a1 + x86_enc.XI_MNEM]
								t0 = mem8[a0 + 3]
								match t0
									when 'e', 'z', 'n', 'p' goto .sb_next
								end
							end
						end
					end
				end

				a0 = ctx
				a1 = idx
				invoke bb_next_insn
				if r0 <s 0 then
					goto .sb_next
				end
				mem64[stack + frame.j] = r0
				a0 := r0
				invoke core.stmt_ptr
				mem64[stack + frame.st2] = r0
				a1 = mem64[r0 + sapphire.SN_ARG1]
				if a1 == 0 then
					goto .sb_next
				end
				mem64[stack + frame.ins2] = a1

				// Optional movzx r, r8
				t0:32 = mem8[a1 + x86_enc.XI_NOPS]
				if t0 == 2 then
					a0 = mem64[a1 + x86_enc.XI_MNEM]
					if a0 ~= 0 then
						addr.near @a1, d_m_movzx
						invoke sys.streq
						if r0 ~= 0 then
							a1 = mem64[stack + frame.ins2]
							a1 += x86_enc.XI_OPS
							t1 = mem64[stack + frame.reg]
							t0:32 = mem8[a1 + x86_enc.XO_KIND]
							if t0 == x86_enc.XOP_REG then
								t0:32 = mem8[a1 + x86_enc.XO_RNUM]
								if t0 == t1 then
									a1 += x86_enc.XO_SIZE
									t0:32 = mem8[a1 + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_REG then
										t0:32 = mem8[a1 + x86_enc.XO_RNUM]
										if t0 == t1 then
											a0 = ctx
											a1 = mem64[stack + frame.j]
											invoke bb_next_insn
											if r0 <s 0 then
												goto .sb_next
											end
											mem64[stack + frame.j] = r0
											a0 := r0
											invoke core.stmt_ptr
											mem64[stack + frame.st2] = r0
											a1 = mem64[r0 + sapphire.SN_ARG1]
											if a1 == 0 then
												goto .sb_next
											end
											mem64[stack + frame.ins2] = a1
										end
									end
								end
							end
						end
					end
				end

				// Expect test r, r OR cmp r, 0
				a1 = mem64[stack + frame.ins2]
				t0:32 = mem8[a1 + x86_enc.XI_NOPS]
				if t0 ~= 2 then
					goto .sb_next
				end
				t0:32 = mem8[a1 + x86_enc.XI_OPS + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .sb_next
				end
				t0:32 = mem8[a1 + x86_enc.XI_OPS + x86_enc.XO_RNUM]
				t1 = mem64[stack + frame.reg]
				if t0 ~= t1 then
					goto .sb_next
				end
				a0 = mem64[a1 + x86_enc.XI_MNEM]
				if a0 == 0 then
					goto .sb_next
				end
				addr.near @a1, d_m_test
				invoke sys.streq
				if r0 ~= 0 then
					a1 = mem64[stack + frame.ins2]
					a1 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					t0:32 = mem8[a1 + x86_enc.XO_KIND]
					if t0 ~= x86_enc.XOP_REG then
						goto .sb_next
					end
					t0:32 = mem8[a1 + x86_enc.XO_RNUM]
					t1 = mem64[stack + frame.reg]
					if t0 ~= t1 then
						goto .sb_next
					end
				else
					a0 = mem64[stack + frame.ins2]
					a0 = mem64[a0 + x86_enc.XI_MNEM]
					addr.near @a1, advise.m_cmp
					invoke sys.streq
					if r0 == 0 then
						goto .sb_next
					end
					a1 = mem64[stack + frame.ins2]
					a1 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					t0:32 = mem8[a1 + x86_enc.XO_KIND]
					if t0 ~= x86_enc.XOP_IMM then
						goto .sb_next
					end
					a0 = mem64[stack + frame.st2]
					a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .sb_next
					end
					if r0 ~= 0 then
						goto .sb_next
					end
				end

				a0 = ctx
				a1 = mem64[stack + frame.j]
				invoke bb_next_insn
				if r0 <s 0 then
					goto .sb_next
				end
				mem64[stack + frame.k] = r0
				a0 := r0
				invoke core.stmt_ptr
				a1 = mem64[r0 + sapphire.SN_ARG1]
				if a1 == 0 then
					goto .sb_next
				end
				a0 = mem64[a1 + x86_enc.XI_MNEM]
				addr.near @a1, d_tbl_x_jcc
				invoke streq_tbl
				if r0 == 0 then
					goto .sb_next
				end

				.sb_live:
				a0 = mem64[stack + frame.k]
				t1 = advise.CF_SIZE
				a0 *= t1
				t1 = mem64[stack + frame.cfg]
				a0 += t1
				t0 = mem64[a0 + advise.CF_LIVE_R]
				t0 >>= 32
				a1 = mem64[stack + frame.reg]
				if a1 <u 32 then
					addr.near @a0, advise.d_bit32_tbl
					t1 = mem32[a0 + a1 * 4]
					t0 &= t1
					if t0 ~= 0 then
						goto .sb_next
					end
				end
				a0 = ctx
				a1 = stmt1
				addr.near @a2, d_dt_sb
				invoke emit_intent_finding
				.sb_next:
				idx += 1
			end
			.sb_done:
		end
		ret
	end

// check_div_in_loop(arg0=AdviseCtx*) — --intent
align 4
check_div_in_loop:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt1 @ abi.s3, arch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_reg: u64, back: u64, lim: u64, head: u64, cfg: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .dl_done
			end
			addr.near @a0, d_r_div_loop
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .dl_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[ctx + advise.AC_CFG]
			mem64[stack + frame.cfg] = t0
			idx = 0
			while idx <s stmt_len do
				a0 = idx
				invoke core.stmt_ptr
				stmt1 = r0
				t0:32 = mem32[stmt1 + sapphire.SN_KIND]
				if t0 ~= sapphire.STMT_INSN then
					goto .dl_next
				end
				a1 = mem64[stmt1 + sapphire.SN_ARG1]
				if a1 == 0 then
					goto .dl_next
				end
				if arch == sapphire.ARCH_AARCH64 then
					a0 = mem64[a1 + a64_enc.AI_MNEM]
					addr.near @a1, d_tbl_a_div
				else
					a0 = mem64[a1 + x86_enc.XI_MNEM]
					addr.near @a1, d_tbl_x_div
				end
				invoke streq_tbl
				if r0 == 0 then
					goto .dl_next
				end

				t0 = mem64[stmt1 + sapphire.SN_SRC_REG]
				mem64[stack + frame.orig_reg] = t0
				mem64[stack + frame.lim] = stmt_len
				t0 = idx
				t0 += 1
				mem64[stack + frame.back] = t0
				.dl_scan:
				a0 = mem64[stack + frame.back]
				t0 = mem64[stack + frame.lim]
				if a0 >=s t0 then
					goto .dl_next
				end
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_SRC_REG]
				t1 = mem64[stack + frame.orig_reg]
				if t0 ~= t1 then
					goto .dl_next
				end
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 == sapphire.STMT_LABEL then
					a0 = mem64[r0 + sapphire.SN_ARG1]
					if a0 <s 0 then
						goto .dl_next
					end
					invoke core.sym_ptr
					t1 = mem64[r0 + sapphire.SM_KIND]
					if t1 == sapphire.SYM_LABEL then
						goto .dl_next
					end
				elseif t0 == sapphire.STMT_INSN then
					a0 = mem64[stack + frame.back]
					t1 = advise.CF_SIZE
					a0 *= t1
					t1 = mem64[stack + frame.cfg]
					a0 += t1
					t0 = mem64[a0 + advise.CF_META]
					t1 = t0
					t1 &= advise.CFM_COND
					a1 = -1
					if t1 ~= 0 then
						a1 = mem64[a0 + advise.CF_SUCC1]
					else
						t1 = t0
						t1 &= advise.CFM_UNCOND
						if t1 ~= 0 then
							a1 = mem64[a0 + advise.CF_SUCC0]
						end
					end
					if a1 >=s 0 then
						if a1 <=s idx then
							mem64[stack + frame.head] = a1
							.dl_vfy:
							a0 = mem64[stack + frame.head]
							if a0 >=s idx then
								a0 = ctx
								a1 = stmt1
								addr.near @a2, d_dt_dl
								invoke emit_intent_finding
								goto .dl_next
							end
							invoke core.stmt_ptr
							t0 = mem64[r0 + sapphire.SN_SRC_REG]
							t1 = mem64[stack + frame.orig_reg]
							if t0 ~= t1 then
								goto .dl_snext
							end
							t0:32 = mem32[r0 + sapphire.SN_KIND]
							if t0 == sapphire.STMT_LABEL then
								a0 = mem64[r0 + sapphire.SN_ARG1]
								if a0 <s 0 then
									goto .dl_snext
								end
								invoke core.sym_ptr
								t1 = mem64[r0 + sapphire.SM_KIND]
								if t1 == sapphire.SYM_LABEL then
									goto .dl_snext
								end
							elseif t0 ~= sapphire.STMT_INSN then
								if t0 ~= sapphire.STMT_ANCHOR then
									if t0 ~= sapphire.STMT_ALIGN then
										goto .dl_snext
									end
								end
							end
							t0 = mem64[stack + frame.head]
							t0 += 1
							mem64[stack + frame.head] = t0
							goto .dl_vfy
						end
					end
				elseif t0 ~= sapphire.STMT_ANCHOR then
					if t0 ~= sapphire.STMT_ALIGN then
						goto .dl_next
					end
				end
				.dl_snext:
				t0 = mem64[stack + frame.back]
				t0 += 1
				mem64[stack + frame.back] = t0
				goto .dl_scan
				.dl_next:
				idx += 1
			end
			.dl_done:
		end
		ret
	end

// check_pow2_imul(arg0=AdviseCtx*) — --intent
align 4
check_pow2_imul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt1 @ abi.s3, arch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ins1: u64, treg: u64, st_rep: u64, ins2: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .pm_done
			end
			addr.near @a0, d_r_pow2_imul
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .pm_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			idx = 0
			while idx <s stmt_len do
				a0 = idx
				invoke core.stmt_ptr
				stmt1 = r0
				t0:32 = mem32[stmt1 + sapphire.SN_KIND]
				if t0 ~= sapphire.STMT_INSN then
					goto .pm_next
				end
				a1 = mem64[stmt1 + sapphire.SN_ARG1]
				if a1 == 0 then
					goto .pm_next
				end
				mem64[stack + frame.ins1] = a1

				if arch == sapphire.ARCH_AARCH64 then
					t0 = mem64[a1 + a64_enc.AI_NOPS]
					if t0 ~= 2 then
						goto .pm_next
					end
					a0 = mem64[a1 + a64_enc.AI_MNEM]
					addr.near @a1, d_tbl_a_mov
					invoke streq_tbl
					if r0 == 0 then
						goto .pm_next
					end
					a1 = mem64[stack + frame.ins1]
					a1 += a64_enc.AI_OPS
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_REG then
						goto .pm_next
					end
					t0 = mem64[a1 + a64_enc.AO_B]
					mem64[stack + frame.treg] = t0
					a1 += a64_enc.AO_SIZE
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 ~= a64_enc.AOP_IMM then
						goto .pm_next
					end
					a0 = stmt1
					a1 = mem64[a1 + a64_enc.AO_E]
					invoke is_pow2_expr
					if r0 == 0 then
						goto .pm_next
					end
					a0 = ctx
					a1 = idx
					invoke bb_next_insn
					if r0 <s 0 then
						goto .pm_next
					end
					a0 := r0
					invoke core.stmt_ptr
					mem64[stack + frame.st_rep] = r0
					a1 = mem64[r0 + sapphire.SN_ARG1]
					if a1 == 0 then
						goto .pm_next
					end
					mem64[stack + frame.ins2] = a1
					t0 = mem64[a1 + a64_enc.AI_NOPS]
					if t0 ~= 3 then
						goto .pm_next
					end
					a0 = mem64[a1 + a64_enc.AI_MNEM]
					if a0 == 0 then
						goto .pm_next
					end
					addr.near @a1, advise.m_mul
					invoke sys.streq
					if r0 == 0 then
						goto .pm_next
					end
					a1 = mem64[stack + frame.ins2]
					a1 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					t1 = mem64[stack + frame.treg]
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0 = mem64[a1 + a64_enc.AO_B]
						if t0 == t1 then
							goto .pm_emit
						end
					end
					a1 += a64_enc.AO_SIZE
					t0:32 = mem16[a1 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0 = mem64[a1 + a64_enc.AO_B]
						if t0 == t1 then
							goto .pm_emit
						end
					end
					goto .pm_next
				end

				// x86-64 Form A: imul r, imm_pow2 / imul r1, r2, imm_pow2
				a0 = mem64[a1 + x86_enc.XI_MNEM]
				if a0 == 0 then
					goto .pm_next
				end
				addr.near @a1, d_m_imul
				invoke sys.streq
				if r0 ~= 0 then
					a1 = mem64[stack + frame.ins1]
					t0:32 = mem8[a1 + x86_enc.XI_NOPS]
					if t0 == 2 then
						a1 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					elseif t0 == 3 then
						a1 += x86_enc.XI_OPS + 2 * x86_enc.XO_SIZE
					else
						goto .pm_next
					end
					t0:32 = mem8[a1 + x86_enc.XO_KIND]
					if t0 ~= x86_enc.XOP_IMM then
						goto .pm_next
					end
					a0 = stmt1
					a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
					invoke is_pow2_expr
					if r0 == 0 then
						goto .pm_next
					end
					mem64[stack + frame.st_rep] = stmt1
					goto .pm_emit
				end

				// x86-64 Form B: mov r_tmp, imm_pow2 -> imul r, r_tmp
				a1 = mem64[stack + frame.ins1]
				t0:32 = mem8[a1 + x86_enc.XI_NOPS]
				if t0 ~= 2 then
					goto .pm_next
				end
				a0 = mem64[a1 + x86_enc.XI_MNEM]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 == 0 then
					goto .pm_next
				end
				a1 = mem64[stack + frame.ins1]
				a1 += x86_enc.XI_OPS
				t0:32 = mem8[a1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .pm_next
				end
				t0:32 = mem8[a1 + x86_enc.XO_RNUM]
				mem64[stack + frame.treg] = t0
				a1 += x86_enc.XO_SIZE
				t0:32 = mem8[a1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					goto .pm_next
				end
				a0 = stmt1
				a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
				invoke is_pow2_expr
				if r0 == 0 then
					goto .pm_next
				end
				a0 = ctx
				a1 = idx
				invoke bb_next_insn
				if r0 <s 0 then
					goto .pm_next
				end
				a0 := r0
				invoke core.stmt_ptr
				mem64[stack + frame.st_rep] = r0
				a1 = mem64[r0 + sapphire.SN_ARG1]
				if a1 == 0 then
					goto .pm_next
				end
				mem64[stack + frame.ins2] = a1
				t0:32 = mem8[a1 + x86_enc.XI_NOPS]
				if t0 ~= 2 then
					goto .pm_next
				end
				a0 = mem64[a1 + x86_enc.XI_MNEM]
				if a0 == 0 then
					goto .pm_next
				end
				addr.near @a1, d_m_imul
				invoke sys.streq
				if r0 == 0 then
					goto .pm_next
				end
				a1 = mem64[stack + frame.ins2]
				a1 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				t0:32 = mem8[a1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .pm_next
				end
				t0:32 = mem8[a1 + x86_enc.XO_RNUM]
				t1 = mem64[stack + frame.treg]
				if t0 ~= t1 then
					goto .pm_next
				end

				.pm_emit:
				a0 = ctx
				a1 = mem64[stack + frame.st_rep]
				addr.near @a2, d_dt_p2m
				invoke emit_intent_finding
				.pm_next:
				idx += 1
			end
			.pm_done:
		end
		ret
	end

// is_in_callfree_loop(arg0=AdviseCtx*, arg1=idx, arg2=require_callfree) -> ret0=1 if idx is enclosed in a backward-branch loop
// Scans within the enclosing function (stops on next global SYM_LABEL or different SN_SRC_REG; no artificial cap).
align 4
is_in_callfree_loop:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, idx @ abi.s1, back @ abi.s2, stmt_len @ abi.s3, cfg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(req_cf: u64, orig_reg: u64, head: u64, k: u64), align 16
			ctx = a0
			idx = a1
			mem64[stack + frame.req_cf] = a2
			cfg = mem64[ctx + advise.AC_CFG]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			a0 = idx
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_SRC_REG]
			mem64[stack + frame.orig_reg] = t0

			back = idx
			back += 1
			while back <s stmt_len do
				a0 = back
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_SRC_REG]
				t1 = mem64[stack + frame.orig_reg]
				if t0 ~= t1 then
					break
				end
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 == sapphire.STMT_LABEL then
					a0 = mem64[r0 + sapphire.SN_ARG1]
					if a0 <s 0 then
						break
					end
					invoke core.sym_ptr
					t1 = mem64[r0 + sapphire.SM_KIND]
					if t1 == sapphire.SYM_LABEL then
						break
					end
				elseif t0 == sapphire.STMT_INSN then
					t0 = back
					t1 = advise.CF_SIZE
					t0 *= t1
					t0 += cfg
					a0 = mem64[t0 + advise.CF_META]
					a1 = -1
					t1 = a0
					t1 &= advise.CFM_COND
					if t1 ~= 0 then
						a2 = mem64[t0 + advise.CF_SUCC1]
						if a2 >=s 0 then
							if a2 <=s idx then
								a1 = a2
							end
						end
					end
					if a1 <s 0 then
						t1 = a0
						t1 &= advise.CFM_UNCOND
						if t1 ~= 0 then
							a2 = mem64[t0 + advise.CF_SUCC0]
							if a2 >=s 0 then
								if a2 <=s idx then
									a1 = a2
								end
							end
						end
					end
					if a1 >=s 0 then
						// Reject out-of-line cold tails jumping back across a `ret` (e.g. cold handler -> .epilogue)
						mem64[stack + frame.head] = a1
						t1 = 1
						a2 = idx
						while a2 <=s back do
							t0 = a2
							a0 = advise.CF_SIZE
							t0 *= a0
							t0 += cfg
							t0 = mem64[t0 + advise.CF_META]
							t0 &= advise.CFM_RET
							if t0 ~= 0 then
								t1 = 0
								break
							end
							a2 += 1
						end
						if t1 == 0 then
							back += 1
							continue
						end
						t0 = mem64[stack + frame.req_cf]
						if t0 == 0 then
							r0 = 1
							goto .icl_ret
						end
						// Verify no CFM_CALL in [head, back]
						a1 = mem64[stack + frame.head]
						t1 = 1
						while a1 <=s back do
							t0 = a1
							a0 = advise.CF_SIZE
							t0 *= a0
							t0 += cfg
							t0 = mem64[t0 + advise.CF_META]
							t0 &= advise.CFM_CALL
							if t0 ~= 0 then
								t1 = 0
								break
							end
							a1 += 1
						end
						if t1 ~= 0 then
							r0 = 1
							goto .icl_ret
						end
					end
				end
				back += 1
			end
			r0 = 0
			.icl_ret:
		end
		ret
	end

// check_perf_antipatterns(arg0=AdviseCtx*) — --intent Batch 5:
//   1. avx-sse-transition     (x86-64: legacy SSE while YMM/ZMM dirty without vzeroupper; VEX-128 & internal AVX helpers safe)
//   2. false-dependency       (x86-64: lzcnt/tzcnt/popcnt/bsf/bsr dst!=src; legacy 2-op cvtsi2s*/sqrts* without dep-break xor)
//   3. branchless-select      (Both arches: inside loop, cond skip over 1 pure reg-only mov/add/sub -> cmov/csel)
//   4. stack-push-pop-in-loop (Both arches: push/pop or SP pre/post-indexed mem op inside a call-free loop)
align 4
check_perf_antipatterns:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, st @ abi.s3, ins @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arch: u64, cfg: u64, h_avx: u64, h_fdep: u64, h_bsel: u64, h_pp: u64, ymm_dirty: u64, fn_exp: u64, mnem: u64, ops: u64, nops: u64, k: u64, dst_reg: u64, tgt: u64, s1: u64, s1_st: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .cpa_done
			end
			t0 = mem64[state + sapphire.ST_ARCH]
			mem64[stack + frame.arch] = t0
			t0 = mem64[ctx + advise.AC_CFG]
			mem64[stack + frame.cfg] = t0
			addr.near @a0, d_r_avx_sse
			invoke advise.is_rule_hidden
			mem64[stack + frame.h_avx] = r0
			addr.near @a0, d_r_fdep
			invoke advise.is_rule_hidden
			mem64[stack + frame.h_fdep] = r0
			addr.near @a0, d_r_bsel
			invoke advise.is_rule_hidden
			mem64[stack + frame.h_bsel] = r0
			addr.near @a0, d_r_pp_loop
			invoke advise.is_rule_hidden
			mem64[stack + frame.h_pp] = r0

			t0 = 0
			mem64[stack + frame.ymm_dirty] = t0
			mem64[stack + frame.fn_exp] = t0
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			idx = 0
			while idx <s stmt_len do
				a0 = idx
				invoke core.stmt_ptr
				st = r0
				t0:32 = mem32[st + sapphire.SN_KIND]
				if t0 == sapphire.STMT_LABEL then
					a0 = mem64[st + sapphire.SN_ARG1]
					if a0 >=s 0 then
						invoke core.sym_ptr
						t0 = mem64[r0 + sapphire.SM_KIND]
						if t0 == sapphire.SYM_LABEL then
							t1 = 0
							mem64[stack + frame.ymm_dirty] = t1
							t1 = mem64[r0 + sapphire.SM_OBJ_META]
							mem64[stack + frame.fn_exp] = t1
						end
					end
					goto .cpa_next
				end
				if t0 ~= sapphire.STMT_INSN then
					goto .cpa_next
				end
				ins = mem64[st + sapphire.SN_ARG1]
				if ins == 0 then
					goto .cpa_next
				end

				t0 = mem64[stack + frame.arch]
				if t0 == sapphire.ARCH_X86 then
					t0 = mem64[ins + x86_enc.XI_MNEM]
					if t0 == 0 then
						goto .cpa_next
					end
					mem64[stack + frame.mnem] = t0
					t1:32 = mem8[ins + x86_enc.XI_NOPS]
					mem64[stack + frame.nops] = t1
					t1 = ins
					t1 += x86_enc.XI_OPS
					mem64[stack + frame.ops] = t1

					// ---- 1. avx-sse-transition (x86-64) ----
					t0 = mem64[stack + frame.h_avx]
					if t0 == 0 then
						a0 = mem64[stack + frame.mnem]
						addr.near @a1, d_tbl_x_vzero
						invoke streq_tbl
						if r0 ~= 0 then
							t0 = 0
							mem64[stack + frame.ymm_dirty] = t0
						else
							// Scan all operands for XR_YMM/XR_ZMM (dirties upper vector) or XR_XMM
							t0 = 0
							mem64[stack + frame.k] = t0
							a1 = 0
							a2 = 0
							t1 = mem64[stack + frame.nops]
							while t0 <s t1 do
								a0 = t0
								t1 = x86_enc.XO_SIZE
								a0 *= t1
								t1 = mem64[stack + frame.ops]
								a0 += t1
								t1:32 = mem8[a0 + x86_enc.XO_KIND]
								if t1 == x86_enc.XOP_REG then
									t1 = smem8[a0 + x86_enc.XO_RCLS]
									if t1 == x86_enc.XR_YMM then
										a1 = 1
									elseif t1 == x86_enc.XR_ZMM then
										a1 = 1
									elseif t1 == x86_enc.XR_XMM then
										a2 = 1
									end
								end
								t0 += 1
								t1 = mem64[stack + frame.nops]
							end
							if a1 ~= 0 then
								t0 = 1
								mem64[stack + frame.ymm_dirty] = t0
							else
								t0 = mem64[stack + frame.ymm_dirty]
								if t0 ~= 0 then
									if a2 ~= 0 then
										// Legacy non-VEX SSE instruction while YMM/ZMM dirty!
										a0 = mem64[stack + frame.mnem]
										t1 = mem8[a0]
										if t1 ~= 'v' then
											a0 = ctx
											a1 = st
											addr.near @a2, d_dt_avx
											invoke emit_intent_finding
											t0 = 0
											mem64[stack + frame.ymm_dirty] = t0
										end
									else
										// Exported function returning with dirty YMM/ZMM without vzeroupper
										a0 = mem64[stack + frame.mnem]
										addr.near @a1, advise.m_ret
										invoke sys.streq
										if r0 ~= 0 then
											t0 = mem64[stack + frame.fn_exp]
											if t0 ~= 0 then
												a0 = ctx
												a1 = st
												addr.near @a2, d_dt_avx
												invoke emit_intent_finding
											end
											t0 = 0
											mem64[stack + frame.ymm_dirty] = t0
										end
									end
								end
							end
						end
					end

					// ---- 2. false-dependency (x86-64) ----
					t0 = mem64[stack + frame.h_fdep]
					if t0 == 0 then
						t0 = mem64[stack + frame.nops]
						if t0 == 2 then
							// (a) lzcnt/tzcnt/popcnt/bsf/bsr with dst!=src and no preceding zero-idiom
							a0 = mem64[stack + frame.mnem]
							addr.near @a1, d_tbl_x_fdep_gp
							invoke streq_tbl
							if r0 ~= 0 then
								a2 = mem64[stack + frame.ops]
								t0:32 = mem8[a2 + x86_enc.XO_KIND]
								if t0 == x86_enc.XOP_REG then
									t0 = smem8[a2 + x86_enc.XO_RCLS]
									t1 = 0
									if t0 == x86_enc.XR_GP32 then
										t1 = 1
									elseif t0 == x86_enc.XR_GP64 then
										t1 = 1
									end
									if t1 ~= 0 then
										t0:32 = mem8[a2 + x86_enc.XO_RNUM]
										mem64[stack + frame.dst_reg] = t0
										t1 = 1
										a0:32 = mem8[a2 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
										if a0 == x86_enc.XOP_REG then
											a0:32 = mem8[a2 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
											if a0 == t0 then
												t1 = 0
											end
										end
										if t1 ~= 0 then
											// Check if single-entry prev insn breaks dep (xor/sub dst32/64, dst32/64 or mov dst32/64, imm)
											a0 = ctx
											a1 = idx
											invoke advise.find_single_entry_prev_insn
											if r0 <s 0 then
												t1 = 1
											else
												a0 := r0
												invoke core.stmt_ptr
												a2 = mem64[r0 + sapphire.SN_ARG1]
												t1 = 1
												if a2 ~= 0 then
													t0:32 = mem8[a2 + x86_enc.XI_NOPS]
													if t0 == 2 then
														t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_KIND]
														if t0 == x86_enc.XOP_REG then
															t0 = smem8[a2 + x86_enc.XI_OPS + x86_enc.XO_RCLS]
															a0 = 0
															if t0 == x86_enc.XR_GP32 then
																a0 = 1
															elseif t0 == x86_enc.XR_GP64 then
																a0 = 1
															end
															if a0 ~= 0 then
																t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_RNUM]
																a0 = mem64[stack + frame.dst_reg]
																if t0 == a0 then
																	mem64[stack + frame.s1_st] = a2
																	a0 = mem64[a2 + x86_enc.XI_MNEM]
																	addr.near @a1, advise.d_xm_xor
																	invoke sys.streq
																	if r0 == 0 then
																		a2 = mem64[stack + frame.s1_st]
																		a0 = mem64[a2 + x86_enc.XI_MNEM]
																		addr.near @a1, advise.m_sub
																		invoke sys.streq
																	end
																	if r0 ~= 0 then
																		a2 = mem64[stack + frame.s1_st]
																		t1 = 1
																		t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_KIND]
																		if t0 == x86_enc.XOP_REG then
																			t0 = smem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
																			a0 = smem8[a2 + x86_enc.XI_OPS + x86_enc.XO_RCLS]
																			if t0 == a0 then
																				t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
																				a0 = mem64[stack + frame.dst_reg]
																				if t0 == a0 then
																					t1 = 0
																				end
																			end
																		end
																	else
																		a2 = mem64[stack + frame.s1_st]
																		a0 = mem64[a2 + x86_enc.XI_MNEM]
																		addr.near @a1, advise.m_mov
																		invoke sys.streq
																		t1 = 1
																		if r0 ~= 0 then
																			// Only `mov dst32/64, imm` breaks dependency (NOT `mov dst, [mem]` or `mov dst, reg`!)
																			a2 = mem64[stack + frame.s1_st]
																			t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_KIND]
																			if t0 == x86_enc.XOP_IMM then
																				t1 = 0
																			end
																		end
																	end
																end
															end
														end
													end
												end
											end
											if t1 ~= 0 then
												a0 = ctx
												a1 = st
												addr.near @a2, d_dt_fdep
												invoke emit_intent_finding
											end
										end
									end
								end
							else
								// (b) Legacy 2-op cvtsi2ss/cvtsi2sd/sqrtss/sqrtsd into xmm without dep-breaking xorps/xorpd/pxor
								a0 = mem64[stack + frame.mnem]
								addr.near @a1, d_tbl_x_fdep_fp
								invoke streq_tbl
								if r0 ~= 0 then
									a2 = mem64[stack + frame.ops]
									t0:32 = mem8[a2 + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_REG then
										t0 = smem8[a2 + x86_enc.XO_RCLS]
										if t0 == x86_enc.XR_XMM then
											t0:32 = mem8[a2 + x86_enc.XO_RNUM]
											mem64[stack + frame.dst_reg] = t0
											t1 = 1
											a0:32 = mem8[a2 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
											if a0 == x86_enc.XOP_REG then
												a0 = smem8[a2 + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
												if a0 == x86_enc.XR_XMM then
													a0:32 = mem8[a2 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
													if a0 == t0 then
														t1 = 0
													end
												end
											end
											if t1 ~= 0 then
												a0 = ctx
												a1 = idx
												invoke advise.find_single_entry_prev_insn
												if r0 <s 0 then
													t1 = 1
												else
													a0 := r0
													invoke core.stmt_ptr
													a2 = mem64[r0 + sapphire.SN_ARG1]
													t1 = 1
													if a2 ~= 0 then
														t0:32 = mem8[a2 + x86_enc.XI_NOPS]
														if t0 >=s 2 then
															t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_KIND]
															if t0 == x86_enc.XOP_REG then
																t0 = smem8[a2 + x86_enc.XI_OPS + x86_enc.XO_RCLS]
																if t0 == x86_enc.XR_XMM then
																	t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_RNUM]
																	a0 = mem64[stack + frame.dst_reg]
																	if t0 == a0 then
																		mem64[stack + frame.s1_st] = a2
																		a0 = mem64[a2 + x86_enc.XI_MNEM]
																		addr.near @a1, d_tbl_x_xmm_clr
																		invoke streq_tbl
																		t1 = 1
																		if r0 ~= 0 then
																			// Verify self-xor zero idiom: 2-op `xorps xmm, xmm` (op1==op0) or 3-op `vxorps xmm, a, a` (op1==op2)
																			a2 = mem64[stack + frame.s1_st]
																			t0:32 = mem8[a2 + x86_enc.XI_NOPS]
																			if t0 == 2 then
																				a0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_KIND]
																				if a0 == x86_enc.XOP_REG then
																					a0 = smem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
																					if a0 == x86_enc.XR_XMM then
																						a0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
																						t0 = mem64[stack + frame.dst_reg]
																						if a0 == t0 then
																							t1 = 0
																						end
																					end
																				end
																			elseif t0 == 3 then
																				a0 = a2
																				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
																				a1 = a0
																				a1 += x86_enc.XO_SIZE
																				t0:32 = mem8[a0 + x86_enc.XO_KIND]
																				if t0 == x86_enc.XOP_REG then
																					t0:32 = mem8[a1 + x86_enc.XO_KIND]
																					if t0 == x86_enc.XOP_REG then
																						t0:32 = mem8[a0 + x86_enc.XO_RNUM]
																						a0:32 = mem8[a1 + x86_enc.XO_RNUM]
																						if t0 == a0 then
																							t1 = 0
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
												if t1 ~= 0 then
													a0 = ctx
													a1 = st
													addr.near @a2, d_dt_fdep
													invoke emit_intent_finding
												end
											end
										end
									end
								end
							end
						end
					end

					// ---- 4. stack-push-pop-in-loop (x86-64: push/pop inside call-free loop) ----
					t0 = mem64[stack + frame.h_pp]
					if t0 == 0 then
						a0 = mem64[stack + frame.mnem]
						addr.near @a1, d_tbl_x_pushpop
						invoke streq_tbl
						if r0 ~= 0 then
							a0 = ctx
							a1 = idx
							a2 = 1
							invoke is_in_callfree_loop
							if r0 ~= 0 then
								a0 = ctx
								a1 = st
								addr.near @a2, d_dt_pploop
								invoke emit_intent_finding
							end
						end
					end
				else
					// ---- 4. stack-push-pop-in-loop (AArch64: SP pre/post-indexed mem op in call-free loop) ----
					t0 = mem64[stack + frame.h_pp]
					if t0 == 0 then
						t1 = mem64[ins + a64_enc.AI_NOPS]
						a2 = ins
						a2 += a64_enc.AI_OPS
						t0 = 0
						while t0 <s t1 do
							a0:32 = mem16[a2 + a64_enc.AO_KIND]
							if a0 == a64_enc.AOP_MEM then
								a0 = mem64[a2 + a64_enc.AO_B]
								if a0 == 31 then
									a0:32 = mem16[a2 + a64_enc.AO_A]
									if a0 == a64_enc.AMEM_PRE then
										goto .cpa_a64_pp
									elseif a0 == a64_enc.AMEM_POST then
										.cpa_a64_pp:
										a0 = ctx
										a1 = idx
										a2 = 1
										invoke is_in_callfree_loop
										if r0 ~= 0 then
											a0 = ctx
											a1 = st
											addr.near @a2, d_dt_pploop
											invoke emit_intent_finding
										end
										break
									end
								end
							end
							a2 += a64_enc.AO_SIZE
							t0 += 1
						end
					end
				end

				// ---- 3. branchless-select (Both arches: inside loop, cond skip over 1 pure reg-only mov/add/sub) ----
				t0 = mem64[stack + frame.h_bsel]
				if t0 == 0 then
					t0 = idx
					t1 = advise.CF_SIZE
					t0 *= t1
					t1 = mem64[stack + frame.cfg]
					t0 += t1
					t1 = mem64[t0 + advise.CF_META]
					t1 &= advise.CFM_COND
					if t1 ~= 0 then
						t1 = mem64[t0 + advise.CF_SUCC1]
						if t1 >s idx then
							mem64[stack + frame.tgt] = t1
							// Require single incoming branch at target (clean skip diamond)
							a0 = t1
							a1 = advise.CF_SIZE
							a0 *= a1
							a1 = mem64[stack + frame.cfg]
							a0 += a1
							a0 = mem64[a0 + advise.CF_INBR]
							if a0 == 1 then
								a0 = idx
								a0 += 1
								invoke advise_rules.next_insn_idx
								if r0 >s idx then
									t0 = mem64[stack + frame.tgt]
									if r0 <s t0 then
										mem64[stack + frame.s1] = r0
										// Check no other insn between s1 and tgt
										a0 := r0
										a0 += 1
										invoke advise_rules.next_insn_idx
										mem64[stack + frame.k] = r0
										a0 = mem64[stack + frame.tgt]
										invoke advise_rules.next_insn_idx
										t0 = mem64[stack + frame.k]
										if t0 == r0 then
											// Verify s1 is a pure 64-bit GP reg-to-reg `mov` (never 8-bit, never 32-bit zero-ext, never NEON, never mem load!)
											a0 = mem64[stack + frame.s1]
											invoke core.stmt_ptr
											mem64[stack + frame.s1_st] = r0
											a2 = mem64[r0 + sapphire.SN_ARG1]
											if a2 ~= 0 then
												t0 = mem64[stack + frame.arch]
												if t0 == sapphire.ARCH_X86 then
													t0:32 = mem8[a2 + x86_enc.XI_NOPS]
													if t0 == 2 then
														a0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_KIND]
														t1:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_KIND]
														if a0 == x86_enc.XOP_REG then
															if t1 == x86_enc.XOP_REG then
																a0 = smem8[a2 + x86_enc.XI_OPS + x86_enc.XO_RCLS]
																t1 = smem8[a2 + x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
																if a0 == x86_enc.XR_GP64 then
																	if t1 == x86_enc.XR_GP64 then
																		t0:32 = mem8[a2 + x86_enc.XI_OPS + x86_enc.XO_RNUM]
																		if t0 ~= 4 then
																			a0 = mem64[a2 + x86_enc.XI_MNEM]
																			addr.near @a1, advise.m_mov
																			invoke sys.streq
																			if r0 ~= 0 then
																				a0 = ctx
																				a1 = idx
																				a2 = 0
																				invoke is_in_callfree_loop
																				if r0 ~= 0 then
																					a0 = ctx
																					a1 = st
																					addr.near @a2, d_dt_bsel
																					invoke emit_intent_finding
																				end
																			end
																		end
																	end
																end
															end
														end
													end
												else
													// AArch64: branch must be `b.<cc>` (NZCV already set for csel; exclude cbz/tbz!) and s1 must be `mov xD, xS`
													a0 = mem64[ins + a64_enc.AI_MNEM]
													t0 = mem8[a0]
													t1 = mem8[a0 + 1]
													if t0 == 'b' then
														if t1 == '.' then
															t0 = mem64[a2 + a64_enc.AI_NOPS]
															if t0 == 2 then
																a0:32 = mem16[a2 + a64_enc.AI_OPS + a64_enc.AO_KIND]
																t1:32 = mem16[a2 + a64_enc.AI_OPS + a64_enc.AO_SIZE + a64_enc.AO_KIND]
																if a0 == a64_enc.AOP_REG then
																	if t1 == a64_enc.AOP_REG then
																		a0:32 = mem16[a2 + a64_enc.AI_OPS + a64_enc.AO_A]
																		t1:32 = mem16[a2 + a64_enc.AI_OPS + a64_enc.AO_SIZE + a64_enc.AO_A]
																		if a0 == a64_enc.RCLS_X then
																			if t1 == a64_enc.RCLS_X then
																				a0 = mem64[a2 + a64_enc.AI_OPS + a64_enc.AO_B]
																				if a0 <u 31 then
																					a0 = mem64[a2 + a64_enc.AI_MNEM]
																					addr.near @a1, advise.m_mov
																					invoke sys.streq
																					if r0 ~= 0 then
																						a0 = ctx
																						a1 = idx
																						a2 = 0
																						invoke is_in_callfree_loop
																						if r0 ~= 0 then
																							a0 = ctx
																							a1 = st
																							addr.near @a2, d_dt_bsel
																							invoke emit_intent_finding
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

				.cpa_next:
				idx += 1
			end
			.cpa_done:
		end
		ret
	end

// ============================================================================
// Issue #266 Intent Rules: cold-arm-pressure, hot-loop-tiny-callee,
// large-stack-frame (all gated on --intent / ADVF_INTENT)
// ============================================================================

// stmt_public_label_sym(arg0=stmt_idx) -> ret0=sym_idx if public SYM_LABEL else -1
align 4
stmt_public_label_sym:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sid @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sid = -1
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_LABEL then
				t0 = mem64[r0 + sapphire.SN_ARG1]
				if t0 >=s 0 then
					t1 = mem64[state + sapphire.ST_SYM_LEN]
					if t0 <s t1 then
						sid = t0
						a0 = t0
						invoke core.sym_ptr
						t1 = mem64[r0 + sapphire.SM_KIND]
						if t1 ~= sapphire.SYM_LABEL then
							sid = -1
						end
					end
				end
			end
			r0 = sid
		end
		ret
	end

// popcount32(arg0=u64 masked to low 32 bits) -> ret0=popcount
align 4
popcount32:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = a0
		t0 <<= 32
		t0 >>= 32
		r0 = 0
		while t0 ~= 0 do
			t1 = t0
			t1 &= 1
			r0 += t1
			t0 >>= 1
		end
		ret
	end

// is_stack_traffic_insn(arg0=arch, arg1=insn*) -> ret0=1 if stack memory traffic
align 4
is_stack_traffic_insn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let arch @ abi.s0, ins @ abi.s1, res @ abi.s2, mnem @ abi.s3, nops @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ops: u64, k: u64, op: u64), align 16
			arch = a0
			ins = a1
			res = 0
			if ins == 0 then
				goto .ist_done
			end
			if arch == sapphire.ARCH_AARCH64 then
				mnem = mem64[ins + a64_enc.AI_MNEM]
				if mnem == 0 then
					goto .ist_done
				end
				a0 = mnem
				addr.near @a1, d_tbl_a_spmem
				invoke streq_tbl
				if r0 == 0 then
					goto .ist_done
				end
				nops = mem64[ins + a64_enc.AI_NOPS]
				t0 = ins
				t0 += a64_enc.AI_OPS
				mem64[stack + frame.ops] = t0
				t0 = 0
				mem64[stack + frame.k] = t0
				.ist_a_lp:
				t0 = mem64[stack + frame.k]
				if t0 >=s nops then
					goto .ist_done
				end
				t1 = a64_enc.AO_SIZE
				t0 *= t1
				t1 = mem64[stack + frame.ops]
				t0 += t1
				mem64[stack + frame.op] = t0
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_MEM then
					t1 = mem64[t0 + a64_enc.AO_B]
					if t1 == 31 then
						res = 1
						goto .ist_done
					elseif t1 == 29 then
						res = 1
						goto .ist_done
					end
				end
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
				goto .ist_a_lp
			else
				mnem = mem64[ins + x86_enc.XI_MNEM]
				if mnem == 0 then
					goto .ist_done
				end
				a0 = mnem
				addr.near @a1, advise.xm_lea
				invoke sys.streq
				if r0 ~= 0 then
					goto .ist_done
				end
				a0 = mnem
				addr.near @a1, d_tbl_x_pushpop
				invoke streq_tbl
				if r0 ~= 0 then
					res = 1
					goto .ist_done
				end
				nops:32 = mem8[ins + x86_enc.XI_NOPS]
				t0 = ins
				t0 += x86_enc.XI_OPS
				mem64[stack + frame.ops] = t0
				t0 = 0
				mem64[stack + frame.k] = t0
				.ist_x_lp:
				t0 = mem64[stack + frame.k]
				if t0 >=s nops then
					goto .ist_done
				end
				t1 = x86_enc.XO_SIZE
				t0 *= t1
				t1 = mem64[stack + frame.ops]
				t0 += t1
				mem64[stack + frame.op] = t0
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_MEM then
					t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
					if t1 == x86_enc.XR_GP64 then
						t1 = mem64[t0 + x86_enc.XO_BASE_NUM]
						if t1 == 4 then
							res = 1
							goto .ist_done
						elseif t1 == 5 then
							res = 1
							goto .ist_done
						end
					end
				end
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
				goto .ist_x_lp
			end
			.ist_done:
			r0 = res
		end
		ret
	end

// emit_intent_finding_msg(arg0=AdviseCtx*, arg1=Stmt*, arg2=desc_tbl, arg3=dynamic_msg)
align 4
emit_intent_finding_msg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, st @ abi.s1, dt @ abi.s2, msg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fd: u8[64]), align 16
			ctx = a0
			st = a1
			dt = a2
			msg = a3
			a0 = mem64[st + sapphire.SN_FILE]
			a1 = mem64[st + sapphire.SN_LINE]
			a2 = mem64[dt]
			a2 += dt
			invoke advise.is_suppressed_at
			if r0 == 0 then
				addr_stack @a1, frame.fd
				t0 = mem64[dt]
				t0 += dt
				mem64[a1 + advise.FD_RULE] = t0
				t0 = mem64[st + sapphire.SN_FILE]
				mem64[a1 + advise.FD_FILE] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[a1 + advise.FD_LINE] = t0
				mem64[a1 + advise.FD_MSG] = msg
				t0 = mem64[dt + 16]
				t0 += dt
				mem64[a1 + advise.FD_ACT] = t0
				t0 = mem64[dt + 24]
				t0 += dt
				mem64[a1 + advise.FD_CAN] = t0
				t0 = mem64[dt + 32]
				t0 += dt
				mem64[a1 + advise.FD_EVS] = t0
				t0 = mem64[dt + 40]
				t0 += dt
				mem64[a1 + advise.FD_CS] = t0
				a0 = ctx
				invoke advise.push_finding_rec
			end
		end
		ret
	end

// emit_large_stack_finding(arg0=ctx, arg1=label_stmt, arg2=sym_idx, arg3=frame_size)
align 4
emit_large_stack_finding:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, st @ abi.s1, sid @ abi.s2, size @ abi.s3, suffix @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sbp: u64, msg: u64, modname: u64, symname: u64, mod_idx: u64), align 16
			ctx = a0
			st = a1
			sid = a2
			size = a3
			movi @t0, 4096
			if size >=s t0 then
				addr.near @suffix, d_s_lfrm_m3b
			else
				addr.near @suffix, d_s_lfrm_m3a
			end
			t0 = 0
			mem64[stack + frame.modname] = t0
			mem64[stack + frame.symname] = t0
			a0 = sid
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_MOD]
			mem64[stack + frame.mod_idx] = t0
			t1 = mem64[r0 + sapphire.SM_NAME]
			mem64[stack + frame.symname] = t1
			if t0 >=s 0 then
				a0 = t0
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_NAME]
				mem64[stack + frame.modname] = t0
			end
			invoke advise.sb_begin
			mem64[stack + frame.sbp] = r0
			addr.near @a0, d_s_lfrm_m1
			invoke advise.sb_cstr
			t0 = mem64[stack + frame.modname]
			if t0 ~= 0 then
				a0 = t0
				invoke advise.sb_cstr
				a0 = '.'
				invoke advise.sb_ch
			end
			t0 = mem64[stack + frame.symname]
			if t0 ~= 0 then
				a0 = t0
				invoke advise.sb_cstr
			end
			addr.near @a0, d_s_lfrm_m2
			invoke advise.sb_cstr
			a0 = size
			invoke advise.sb_u64
			a0 = suffix
			invoke advise.sb_cstr
			t0 = mem64[stack + frame.sbp]
			a0 = t0
			invoke advise.sb_end
			mem64[stack + frame.msg] = r0
			a0 = ctx
			a1 = st
			addr.near @a2, d_dt_frame
			t0 = mem64[stack + frame.msg]
			a3 = t0
			invoke emit_intent_finding_msg
		end
		ret
	end

// mark_loop_stmts(arg0=AdviseCtx*, arg1=LoopMarks*) -> transient loop ids + LoopInfo table
align 4
mark_loop_stmts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, out @ abi.s1, stmt_len @ abi.s2, cfg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ids: u64, loops: u64, cap: u64, count: u64, fn_start: u64, fn_end: u64, search: u64, p: u64, idx: u64, tgt: u64, lid: u64, li: u64, rec: u64, meta: u64, k: u64, new_cap: u64, new_loops: u64, src: u64, dst: u64, rem: u64), align 16
			ctx = a0
			out = a1
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			cfg = mem64[ctx + advise.AC_CFG]

			t0 = stmt_len
			t0 += 1
			t0 <<= 2
			a0 = t0
			invoke sys.alloc
			mem64[stack + frame.ids] = r0
			t0 = 0
			.mls_init_ids:
			if t0 >=s stmt_len then
				goto .mls_init_ids_done
			end
			t1 = t0
			t1 <<= 2
			a0 = mem64[stack + frame.ids]
			t1 += a0
			a0 = -1
			mem32[t1] = a0:32
			t0 += 1
			goto .mls_init_ids
			.mls_init_ids_done:

			t0 = 512
			a0 = t0
			invoke sys.alloc
			mem64[stack + frame.loops] = r0
			t0 = 16
			mem64[stack + frame.cap] = t0
			t0 = 0
			mem64[stack + frame.count] = t0
			mem64[stack + frame.search] = t0

			.mls_fn_loop:
			t0 = mem64[stack + frame.search]
			if t0 >=s stmt_len then
				goto .mls_finish
			end
			a0 = -1
			mem64[stack + frame.fn_start] = a0
			t0 = mem64[stack + frame.search]
			mem64[stack + frame.p] = t0
			.mls_find_start:
			t0 = mem64[stack + frame.p]
			if t0 >=s stmt_len then
				goto .mls_start_done
			end
			a0 = t0
			invoke stmt_public_label_sym
			if r0 >=s 0 then
				t0 = mem64[stack + frame.p]
				mem64[stack + frame.fn_start] = t0
				goto .mls_start_done
			end
			t0 = mem64[stack + frame.p]
			t0 += 1
			mem64[stack + frame.p] = t0
			goto .mls_find_start
			.mls_start_done:
			t0 = mem64[stack + frame.fn_start]
			if t0 <s 0 then
				goto .mls_finish
			end
			mem64[stack + frame.fn_end] = stmt_len
			t0 = mem64[stack + frame.fn_start]
			t0 += 1
			mem64[stack + frame.p] = t0
			.mls_find_end:
			t0 = mem64[stack + frame.p]
			if t0 >=s stmt_len then
				goto .mls_end_done
			end
			a0 = t0
			invoke stmt_public_label_sym
			if r0 >=s 0 then
				t0 = mem64[stack + frame.p]
				mem64[stack + frame.fn_end] = t0
				goto .mls_end_done
			end
			t0 = mem64[stack + frame.p]
			t0 += 1
			mem64[stack + frame.p] = t0
			goto .mls_find_end
			.mls_end_done:

			t0 = mem64[stack + frame.fn_start]
			mem64[stack + frame.idx] = t0
			.mls_idx_loop:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.fn_end]
			if t0 >=s t1 then
				goto .mls_fn_done
			end
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			mem64[stack + frame.rec] = t0
			t1 = mem64[t0 + advise.CF_META]
			mem64[stack + frame.meta] = t1
			t1 &= advise.CFM_COND | advise.CFM_UNCOND
			if t1 == 0 then
				goto .mls_idx_next
			end
			t0 = 0
			mem64[stack + frame.k] = t0
			.mls_k_loop:
			t0 = mem64[stack + frame.k]
			if t0 >=s 2 then
				goto .mls_idx_next
			end
			t1 = mem64[stack + frame.rec]
			if t0 == 0 then
				t1 = mem64[t1 + advise.CF_SUCC0]
			else
				t1 = mem64[t1 + advise.CF_SUCC1]
			end
			mem64[stack + frame.tgt] = t1
			t0 = mem64[stack + frame.fn_start]
			if t1 <s t0 then
				goto .mls_k_next
			end
			t0 = mem64[stack + frame.idx]
			if t1 >=s t0 then
				goto .mls_k_next
			end
			// Deduplicate by head_idx via ids[head]
			t0 = mem64[stack + frame.tgt]
			t0 <<= 2
			t1 = mem64[stack + frame.ids]
			t0 += t1
			t1 = mem32[t0]
			t1 = sext32(t1)
			mem64[stack + frame.lid] = t1
			if t1 >=s 0 then
				t0 = mem64[stack + frame.lid]
				t0 <<= 5
				t1 = mem64[stack + frame.loops]
				t0 += t1
				t1 = mem64[stack + frame.idx]
				t0 = mem64[t0 + LI_TAIL]
				if t1 >s t0 then
					t0 = mem64[stack + frame.lid]
					t0 <<= 5
					t1 = mem64[stack + frame.loops]
					t0 += t1
					t1 = mem64[stack + frame.idx]
					mem64[t0 + LI_TAIL] = t1
				end
			else
				t0 = mem64[stack + frame.count]
				t1 = mem64[stack + frame.cap]
				if t0 >=s t1 then
					t1 = mem64[stack + frame.cap]
					t1 <<= 1
					mem64[stack + frame.new_cap] = t1
					t0 = t1
					t0 <<= 5
					a0 = t0
					invoke sys.alloc
					mem64[stack + frame.new_loops] = r0
					t0 = mem64[stack + frame.loops]
					mem64[stack + frame.src] = t0
					mem64[stack + frame.dst] = r0
					t0 = mem64[stack + frame.count]
					t0 <<= 2
					mem64[stack + frame.rem] = t0
					.mls_copy_lp:
					t0 = mem64[stack + frame.rem]
					if t0 == 0 then
						goto .mls_copy_done
					end
					t0 = mem64[stack + frame.src]
					t1 = mem64[t0]
					t0 = mem64[stack + frame.dst]
					mem64[t0] = t1
					t0 = mem64[stack + frame.src]
					t0 += 8
					mem64[stack + frame.src] = t0
					t0 = mem64[stack + frame.dst]
					t0 += 8
					mem64[stack + frame.dst] = t0
					t0 = mem64[stack + frame.rem]
					t0 -= 1
					mem64[stack + frame.rem] = t0
					goto .mls_copy_lp
					.mls_copy_done:
					t0 = mem64[stack + frame.new_loops]
					mem64[stack + frame.loops] = t0
					t0 = mem64[stack + frame.new_cap]
					mem64[stack + frame.cap] = t0
				end
				t0 = mem64[stack + frame.count]
				t1 = t0
				t1 <<= 5
				t0 = mem64[stack + frame.loops]
				t1 += t0
				mem64[stack + frame.li] = t1
				t1 = mem64[stack + frame.tgt]
				t0 = mem64[stack + frame.li]
				mem64[t0 + LI_HEAD] = t1
				t1 = mem64[stack + frame.idx]
				mem64[t0 + LI_TAIL] = t1
				t1 = mem64[stack + frame.fn_start]
				mem64[t0 + LI_FN_START] = t1
				t1 = mem64[stack + frame.fn_end]
				mem64[t0 + LI_FN_END] = t1
				t1 = mem64[stack + frame.count]
				mem64[stack + frame.lid] = t1
				t0 = t1
				t0 += 1
				mem64[stack + frame.count] = t0
				t0 = mem64[stack + frame.tgt]
				t0 <<= 2
				t1 = mem64[stack + frame.ids]
				t0 += t1
				t1 = mem64[stack + frame.lid]
				mem32[t0] = t1:32
			end
			.mls_k_next:
			t0 = mem64[stack + frame.k]
			t0 += 1
			mem64[stack + frame.k] = t0
			goto .mls_k_loop
			.mls_idx_next:
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .mls_idx_loop
			.mls_fn_done:
			t0 = mem64[stack + frame.fn_end]
			mem64[stack + frame.search] = t0
			goto .mls_fn_loop

			.mls_finish:
			t0 = 0
			.mls_clear_lp:
			if t0 >=s stmt_len then
				goto .mls_clear_done
			end
			t1 = t0
			t1 <<= 2
			a0 = mem64[stack + frame.ids]
			t1 += a0
			a0 = -1
			mem32[t1] = a0:32
			t0 += 1
			goto .mls_clear_lp
			.mls_clear_done:
			t0 = 0
			mem64[stack + frame.lid] = t0
			.mls_fill_lp:
			t0 = mem64[stack + frame.lid]
			t1 = mem64[stack + frame.count]
			if t0 >=s t1 then
				goto .mls_fill_done
			end
			t0 <<= 5
			t1 = mem64[stack + frame.loops]
			t0 += t1
			mem64[stack + frame.li] = t0
			t0 = mem64[t0 + LI_HEAD]
			mem64[stack + frame.p] = t0
			t0 = mem64[stack + frame.li]
			t0 = mem64[t0 + LI_TAIL]
			mem64[stack + frame.rem] = t0
			.mls_fill_inner:
			t0 = mem64[stack + frame.p]
			t1 = mem64[stack + frame.rem]
			if t0 >s t1 then
				goto .mls_fill_next
			end
			if t0 >=s stmt_len then
				goto .mls_fill_next
			end
			t0 <<= 2
			t1 = mem64[stack + frame.ids]
			t0 += t1
			t1 = mem64[stack + frame.lid]
			mem32[t0] = t1:32
			t0 = mem64[stack + frame.p]
			t0 += 1
			mem64[stack + frame.p] = t0
			goto .mls_fill_inner
			.mls_fill_next:
			t0 = mem64[stack + frame.lid]
			t0 += 1
			mem64[stack + frame.lid] = t0
			goto .mls_fill_lp
			.mls_fill_done:
			t0 = mem64[stack + frame.ids]
			mem64[out + LM_IDS] = t0
			t0 = mem64[stack + frame.loops]
			mem64[out + LM_LOOPS] = t0
			t0 = mem64[stack + frame.count]
			mem64[out + LM_COUNT] = t0
			mem64[out + LM_STMT_LEN] = stmt_len
		end
		ret
	end

// scan_arm(arg0=ctx, arg1=start, arg2=stop_excl(-1 none), arg3=step_cap, arg4=ArmStats*)
align 4
scan_arm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, arch @ abi.s3, out @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start: u64, stop: u64, cap: u64, p: u64, steps: u64, best: u64, has_call: u64, has_spill: u64, line: u64, rec: u64, meta: u64, st: u64, ins: u64, pressure: u64), align 16
			ctx = a0
			mem64[stack + frame.start] = a1
			mem64[stack + frame.stop] = a2
			mem64[stack + frame.cap] = a3
			out = a4
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			cfg = mem64[ctx + advise.AC_CFG]
			arch = mem64[state + sapphire.ST_ARCH]
			t0 = 0
			mem64[stack + frame.best] = t0
			mem64[stack + frame.has_call] = t0
			mem64[stack + frame.has_spill] = t0
			mem64[stack + frame.line] = t0
			t0 = mem64[stack + frame.start]
			if t0 >=s 0 then
				if t0 <s stmt_len then
					a0 = t0
					invoke core.stmt_ptr
					t0 = mem64[r0 + sapphire.SN_LINE]
					mem64[stack + frame.line] = t0
				end
			end
			t0 = mem64[stack + frame.start]
			mem64[stack + frame.p] = t0
			t0 = 0
			mem64[stack + frame.steps] = t0
			.sa_loop:
			t0 = mem64[stack + frame.p]
			if t0 <s 0 then
				goto .sa_done
			end
			if t0 >=s stmt_len then
				goto .sa_done
			end
			t1 = mem64[stack + frame.stop]
			if t1 >=s 0 then
				if t0 >=s t1 then
					goto .sa_done
				end
			end
			t0 = mem64[stack + frame.steps]
			t1 = mem64[stack + frame.cap]
			if t0 >=s t1 then
				goto .sa_done
			end
			t0 = mem64[stack + frame.p]
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			mem64[stack + frame.rec] = t0
			t0 = mem64[t0 + advise.CF_META]
			mem64[stack + frame.meta] = t0
			t1 = t0
			t1 &= advise.CFM_RET
			if t1 ~= 0 then
				goto .sa_done
			end
			t0 = mem64[stack + frame.rec]
			t1 = mem32[t0 + advise.CF_LIVE_R]
			a0 = t1
			invoke popcount32
			mem64[stack + frame.pressure] = r0
			t0 = mem64[stack + frame.pressure]
			t1 = mem64[stack + frame.best]
			if t0 >s t1 then
				mem64[stack + frame.best] = t0
			end
			t0 = mem64[stack + frame.meta]
			t1 = t0
			t1 &= advise.CFM_CALL
			if t1 ~= 0 then
				t1 = 1
				mem64[stack + frame.has_call] = t1
			end
			a0 = mem64[stack + frame.p]
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_INSN then
				t0 = mem64[r0 + sapphire.SN_ARG1]
				mem64[stack + frame.ins] = t0
				if t0 ~= 0 then
					a0 = arch
					a1 = t0
					invoke is_stack_traffic_insn
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.has_spill] = t0
					end
				end
			end
			t0 = mem64[stack + frame.meta]
			t0 &= advise.CFM_COND | advise.CFM_UNCOND
			if t0 ~= 0 then
				goto .sa_done
			end
			t0 = mem64[stack + frame.p]
			t0 += 1
			mem64[stack + frame.p] = t0
			t0 = mem64[stack + frame.steps]
			t0 += 1
			mem64[stack + frame.steps] = t0
			goto .sa_loop
			.sa_done:
			t0 = mem64[stack + frame.best]
			mem64[out + AS_PRESSURE] = t0
			t0 = mem64[stack + frame.has_call]
			mem64[out + AS_HAS_CALL] = t0
			t0 = mem64[stack + frame.has_spill]
			mem64[out + AS_HAS_SPILL] = t0
			t0 = mem64[stack + frame.line]
			mem64[out + AS_LINE] = t0
		end
		ret
	end

// check_cold_arm_pressure(arg0=AdviseCtx*) — --intent
align 4
check_cold_arm_pressure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, arch @ abi.s1, stmt_len @ abi.s2, cfg @ abi.s3, loops_tbl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lm: LoopMarks, as0: ArmStats, as1: ArmStats, ids: u64, loop_cnt: u64, lid: u64, li: u64, head: u64, tail: u64, fn_start: u64, fn_end: u64, spill_cnt: u64, idx: u64, st: u64, ins: u64, rec: u64, meta: u64, succ0: u64, succ1: u64, join: u64, p: u64, steps: u64, cap: u64, pm: u64, tg: u64, q0: u64, q1: u64, p0: u64, p1: u64, c0: u64, c1: u64, thresh: u64, pick: u64, chosen_p: u64, chosen_c: u64, chosen_line: u64, best_found: u64, best_line: u64, best_live: u64, best_has_call: u64, head_st: u64, sbp: u64, msg: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .ca_done
			end
			addr.near @a0, d_r_cold_arm
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .ca_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			cfg = mem64[ctx + advise.AC_CFG]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			if stmt_len <=s 0 then
				goto .ca_done
			end
			a0 = ctx
			addr_stack @a1, frame.lm
			invoke mark_loop_stmts
			t0 = mem64[stack + frame.lm + LM_IDS]
			mem64[stack + frame.ids] = t0
			t0 = mem64[stack + frame.lm + LM_LOOPS]
			loops_tbl = t0
			t0 = mem64[stack + frame.lm + LM_COUNT]
			mem64[stack + frame.loop_cnt] = t0
			if t0 == 0 then
				goto .ca_done
			end
			t0 = 0
			mem64[stack + frame.lid] = t0
			.ca_loop:
			t0 = mem64[stack + frame.lid]
			t1 = mem64[stack + frame.loop_cnt]
			if t0 >=s t1 then
				goto .ca_done
			end
			t0 <<= 5
			t0 += loops_tbl
			mem64[stack + frame.li] = t0
			t1 = mem64[t0 + LI_HEAD]
			mem64[stack + frame.head] = t1
			t1 = mem64[t0 + LI_TAIL]
			mem64[stack + frame.tail] = t1
			t1 = mem64[t0 + LI_FN_START]
			mem64[stack + frame.fn_start] = t1
			t1 = mem64[t0 + LI_FN_END]
			mem64[stack + frame.fn_end] = t1

			// Count stack-traffic instructions in loop body
			t0 = 0
			mem64[stack + frame.spill_cnt] = t0
			t0 = mem64[stack + frame.head]
			mem64[stack + frame.idx] = t0
			.ca_spill_loop:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.tail]
			if t0 >s t1 then
				goto .ca_spill_done
			end
			if t0 >=s stmt_len then
				goto .ca_spill_done
			end
			a0 = t0
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_INSN then
				t0 = mem64[r0 + sapphire.SN_ARG1]
				mem64[stack + frame.ins] = t0
				if t0 ~= 0 then
					a0 = arch
					a1 = t0
					invoke is_stack_traffic_insn
					if r0 ~= 0 then
						t0 = mem64[stack + frame.spill_cnt]
						t0 += 1
						mem64[stack + frame.spill_cnt] = t0
					end
				end
			end
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ca_spill_loop
			.ca_spill_done:
			t0 = mem64[stack + frame.spill_cnt]
			if t0 <s 6 then
				goto .ca_next_loop
			end
			t0 = mem64[stack + frame.tail]
			t1 = mem64[stack + frame.head]
			t0 -= t1
			t0 += 1
			mem64[stack + frame.cap] = t0
			t0 = 0
			mem64[stack + frame.best_found] = t0
			mem64[stack + frame.best_line] = t0
			mem64[stack + frame.best_live] = t0
			mem64[stack + frame.best_has_call] = t0

			t0 = mem64[stack + frame.head]
			mem64[stack + frame.idx] = t0
			.ca_br_loop:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.tail]
			if t0 >=s t1 then
				goto .ca_br_done
			end
			if t0 >=s stmt_len then
				goto .ca_br_done
			end
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			mem64[stack + frame.rec] = t0
			t1 = mem64[t0 + advise.CF_META]
			mem64[stack + frame.meta] = t1
			t0 = t1
			t0 &= advise.CFM_COND
			if t0 == 0 then
				goto .ca_br_next
			end
			t0 = mem64[stack + frame.rec]
			t1 = mem64[t0 + advise.CF_SUCC0]
			mem64[stack + frame.succ0] = t1
			t1 = mem64[t0 + advise.CF_SUCC1]
			mem64[stack + frame.succ1] = t1
			// Reject back-edges and successors outside the loop body
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.succ0]
			if t1 <=s t0 then
				goto .ca_br_next
			end
			t1 = mem64[stack + frame.succ1]
			if t1 <=s t0 then
				goto .ca_br_next
			end
			t0 = mem64[stack + frame.head]
			t1 = mem64[stack + frame.succ0]
			if t1 <s t0 then
				goto .ca_br_next
			end
			t0 = mem64[stack + frame.tail]
			t1 = mem64[stack + frame.succ0]
			if t1 >s t0 then
				goto .ca_br_next
			end
			t0 = mem64[stack + frame.head]
			t1 = mem64[stack + frame.succ1]
			if t1 <s t0 then
				goto .ca_br_next
			end
			t0 = mem64[stack + frame.tail]
			t1 = mem64[stack + frame.succ1]
			if t1 >s t0 then
				goto .ca_br_next
			end
			// Find reconvergence label
			t0 = -1
			mem64[stack + frame.join] = t0
			t0 = mem64[stack + frame.succ0]
			mem64[stack + frame.p] = t0
			t0 = 0
			mem64[stack + frame.steps] = t0
			.ca_jlp:
			t0 = mem64[stack + frame.p]
			t1 = mem64[stack + frame.fn_start]
			if t0 <s t1 then
				goto .ca_jdone
			end
			t1 = mem64[stack + frame.fn_end]
			if t0 >=s t1 then
				goto .ca_jdone
			end
			if t0 >=s stmt_len then
				goto .ca_jdone
			end
			t1 = mem64[stack + frame.steps]
			t0 = mem64[stack + frame.cap]
			if t1 >=s t0 then
				goto .ca_jdone
			end
			t0 = mem64[stack + frame.succ1]
			t1 = mem64[stack + frame.idx]
			if t0 >s t1 then
				t1 = mem64[stack + frame.p]
				if t1 == t0 then
					mem64[stack + frame.join] = t0
					goto .ca_jdone
				end
			end
			t0 = mem64[stack + frame.p]
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			mem64[stack + frame.rec] = t0
			t1 = mem64[t0 + advise.CF_META]
			mem64[stack + frame.pm] = t1
			t0 = t1
			t0 &= advise.CFM_UNCOND
			if t0 ~= 0 then
				t0 = mem64[stack + frame.rec]
				t1 = mem64[t0 + advise.CF_SUCC0]
				mem64[stack + frame.tg] = t1
				t0 = mem64[stack + frame.idx]
				if t1 >s t0 then
					t0 = mem64[stack + frame.fn_start]
					if t1 >=s t0 then
						t0 = mem64[stack + frame.fn_end]
						if t1 <s t0 then
							mem64[stack + frame.join] = t1
						end
					end
				end
				goto .ca_jdone
			end
			t0 = mem64[stack + frame.pm]
			t0 &= advise.CFM_COND
			if t0 ~= 0 then
				goto .ca_jdone
			end
			t0 = mem64[stack + frame.pm]
			t0 &= advise.CFM_RET
			if t0 ~= 0 then
				goto .ca_jdone
			end
			t0 = mem64[stack + frame.p]
			t0 += 1
			mem64[stack + frame.p] = t0
			t0 = mem64[stack + frame.steps]
			t0 += 1
			mem64[stack + frame.steps] = t0
			goto .ca_jlp
			.ca_jdone:
			// Clamp arm scan stop to loop end (tail + 1)
			t0 = mem64[stack + frame.join]
			t1 = mem64[stack + frame.tail]
			t1 += 1
			if t0 <s 0 then
				t0 = t1
			end
			if t0 >s t1 then
				t0 = t1
			end
			mem64[stack + frame.tg] = t0
			// Scan both arms
			a0 = ctx
			a1 = mem64[stack + frame.succ0]
			a2 = mem64[stack + frame.tg]
			a3 = mem64[stack + frame.cap]
			addr_stack @a4, frame.as0
			invoke scan_arm
			a0 = ctx
			a1 = mem64[stack + frame.succ1]
			a2 = mem64[stack + frame.tg]
			a3 = mem64[stack + frame.cap]
			addr_stack @a4, frame.as1
			invoke scan_arm
			t0 = mem64[stack + frame.as0 + AS_PRESSURE]
			mem64[stack + frame.p0] = t0
			t0 = mem64[stack + frame.as1 + AS_PRESSURE]
			mem64[stack + frame.p1] = t0
			t0 = mem64[stack + frame.as0 + AS_HAS_CALL]
			mem64[stack + frame.c0] = t0
			t0 = mem64[stack + frame.as1 + AS_HAS_CALL]
			mem64[stack + frame.c1] = t0
			t0 = 8
			if arch == sapphire.ARCH_AARCH64 then
				t0 = 12
			end
			mem64[stack + frame.thresh] = t0
			t0 = 0
			mem64[stack + frame.q0] = t0
			mem64[stack + frame.q1] = t0
			// q0
			t0 = mem64[stack + frame.p1]
			t0 += 2
			t1 = mem64[stack + frame.p0]
			if t1 >=s t0 then
				t0 = 1
				mem64[stack + frame.q0] = t0
			end
			t0 = mem64[stack + frame.thresh]
			t1 = mem64[stack + frame.p0]
			if t1 >=s t0 then
				t0 = 1
				mem64[stack + frame.q0] = t0
			end
			t0 = mem64[stack + frame.c0]
			if t0 ~= 0 then
				t0 = 1
				mem64[stack + frame.q0] = t0
			end
			// q1
			t0 = mem64[stack + frame.p0]
			t0 += 2
			t1 = mem64[stack + frame.p1]
			if t1 >=s t0 then
				t0 = 1
				mem64[stack + frame.q1] = t0
			end
			t0 = mem64[stack + frame.thresh]
			t1 = mem64[stack + frame.p1]
			if t1 >=s t0 then
				t0 = 1
				mem64[stack + frame.q1] = t0
			end
			t0 = mem64[stack + frame.c1]
			if t0 ~= 0 then
				t0 = 1
				mem64[stack + frame.q1] = t0
			end
			t0 = -1
			mem64[stack + frame.pick] = t0
			t0 = mem64[stack + frame.q0]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.q1]
				if t1 ~= 0 then
					t0 = mem64[stack + frame.p0]
					t1 = mem64[stack + frame.p1]
					if t0 >=s t1 then
						t0 = 0
						mem64[stack + frame.pick] = t0
					else
						t0 = 1
						mem64[stack + frame.pick] = t0
					end
				else
					t0 = 0
					mem64[stack + frame.pick] = t0
				end
			else
				t1 = mem64[stack + frame.q1]
				if t1 ~= 0 then
					t0 = 1
					mem64[stack + frame.pick] = t0
				end
			end
			t0 = mem64[stack + frame.pick]
			if t0 == 0 then
				t1 = mem64[stack + frame.p0]
				mem64[stack + frame.chosen_p] = t1
				t1 = mem64[stack + frame.c0]
				mem64[stack + frame.chosen_c] = t1
				t1 = mem64[stack + frame.as0 + AS_LINE]
				mem64[stack + frame.chosen_line] = t1
			elseif t0 == 1 then
				t1 = mem64[stack + frame.p1]
				mem64[stack + frame.chosen_p] = t1
				t1 = mem64[stack + frame.c1]
				mem64[stack + frame.chosen_c] = t1
				t1 = mem64[stack + frame.as1 + AS_LINE]
				mem64[stack + frame.chosen_line] = t1
			end
			t0 = mem64[stack + frame.pick]
			if t0 >=s 0 then
				t1 = mem64[stack + frame.best_found]
				if t1 == 0 then
					t1 = 1
					mem64[stack + frame.best_found] = t1
					t1 = mem64[stack + frame.chosen_line]
					mem64[stack + frame.best_line] = t1
					t1 = mem64[stack + frame.chosen_p]
					mem64[stack + frame.best_live] = t1
					t1 = mem64[stack + frame.chosen_c]
					mem64[stack + frame.best_has_call] = t1
				else
					t0 = mem64[stack + frame.chosen_p]
					t1 = mem64[stack + frame.best_live]
					if t0 >s t1 then
						t1 = mem64[stack + frame.chosen_line]
						mem64[stack + frame.best_line] = t1
						t1 = mem64[stack + frame.chosen_p]
						mem64[stack + frame.best_live] = t1
						t1 = mem64[stack + frame.chosen_c]
						mem64[stack + frame.best_has_call] = t1
					elseif t0 == t1 then
						t0 = mem64[stack + frame.chosen_c]
						if t0 ~= 0 then
							t1 = mem64[stack + frame.best_has_call]
							if t1 == 0 then
								t1 = mem64[stack + frame.chosen_line]
								mem64[stack + frame.best_line] = t1
								t1 = mem64[stack + frame.chosen_p]
								mem64[stack + frame.best_live] = t1
								t1 = mem64[stack + frame.chosen_c]
								mem64[stack + frame.best_has_call] = t1
							end
						end
					end
				end
			end
			.ca_br_next:
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ca_br_loop
			.ca_br_done:
			t0 = mem64[stack + frame.best_found]
			if t0 == 0 then
				goto .ca_next_loop
			end
			a0 = mem64[stack + frame.head]
			invoke core.stmt_ptr
			mem64[stack + frame.head_st] = r0
			invoke advise.sb_begin
			mem64[stack + frame.sbp] = r0
			addr.near @a0, d_s_cold_m1
			invoke advise.sb_cstr
			a0 = mem64[stack + frame.spill_cnt]
			invoke advise.sb_u64
			addr.near @a0, d_s_cold_m2
			invoke advise.sb_cstr
			t0 = mem64[stack + frame.best_found]
			if t0 ~= 0 then
				addr.near @a0, d_s_cold_m3
				invoke advise.sb_cstr
				a0 = mem64[stack + frame.best_line]
				invoke advise.sb_u64
				addr.near @a0, d_s_cold_m4
				invoke advise.sb_cstr
				a0 = mem64[stack + frame.best_live]
				invoke advise.sb_u64
				addr.near @a0, d_s_cold_m5
				invoke advise.sb_cstr
			else
				addr.near @a0, d_s_cold_m6
				invoke advise.sb_cstr
			end
			a0 = mem64[stack + frame.sbp]
			invoke advise.sb_end
			mem64[stack + frame.msg] = r0
			a0 = ctx
			a1 = mem64[stack + frame.head_st]
			addr.near @a2, d_dt_cold
			a3 = mem64[stack + frame.msg]
			invoke emit_intent_finding_msg
			.ca_next_loop:
			t0 = mem64[stack + frame.lid]
			t0 += 1
			mem64[stack + frame.lid] = t0
			goto .ca_loop
			.ca_done:
		end
		ret
	end

// check_hot_loop_tiny_callee(arg0=AdviseCtx*) — --intent
align 4
check_hot_loop_tiny_callee:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, arch @ abi.s1, stmt_len @ abi.s2, sym_len @ abi.s3, tiny @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lm: LoopMarks, idx: u64, st: u64, kind: u64, sid: u64, ins: u64, mnem: u64, nops: u64, op: u64, expr: u64, cur_sym: u64, insn_cnt: u64, is_leaf: u64, has_ret: u64, flag: u64, ptr: u64, sym_idx: u64, callee: u64, sm_mod: u64, loop_ids: u64, loop_cnt: u64, lid: u64, modname: u64, symname: u64, sbp: u64, msg: u64, rec: u64, meta: u64, tsym: u64, bsym: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .ht_done
			end
			addr.near @a0, d_r_tiny_callee
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .ht_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			sym_len = mem64[state + sapphire.ST_SYM_LEN]
			if stmt_len <=s 0 then
				goto .ht_done
			end
			// Allocate SymTinyInfo[sym_len + 1] (16 bytes/symbol) and zero it
			t0 = sym_len
			t0 += 1
			t0 <<= 4
			a0 = t0
			invoke sys.alloc
			tiny = r0
			t0 = 0
			mem64[stack + frame.idx] = t0
			t1 = sym_len
			t1 += 1
			t1 <<= 1
			mem64[stack + frame.nops] = t1
			.ht_zero_lp:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.nops]
			if t0 >=s t1 then
				goto .ht_zero_done
			end
			t1 = t0
			t1 <<= 3
			t1 += tiny
			a0 = 0
			mem64[t1] = a0
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ht_zero_lp
			.ht_zero_done:

			// Classify public functions as tiny leaves
			a0 = -1
			mem64[stack + frame.cur_sym] = a0
			t0 = 0
			mem64[stack + frame.insn_cnt] = t0
			a0 = 1
			mem64[stack + frame.is_leaf] = a0
			a0 = 0
			mem64[stack + frame.has_ret] = a0
			mem64[stack + frame.idx] = a0
			.ht_cls_loop:
			t0 = mem64[stack + frame.idx]
			if t0 >=s stmt_len then
				goto .ht_cls_done
			end
			a0 = t0
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			mem64[stack + frame.kind] = t0
			if t0 == sapphire.STMT_LABEL then
				t0 = mem64[r0 + sapphire.SN_ARG1]
				mem64[stack + frame.sid] = t0
				if t0 >=s 0 then
					if t0 <s sym_len then
						a0 = t0
						invoke core.sym_ptr
						t1 = mem64[r0 + sapphire.SM_KIND]
						if t1 == sapphire.SYM_LABEL then
							t0 = mem64[stack + frame.cur_sym]
							if t0 >=s 0 then
								t1 = 0
								mem64[stack + frame.flag] = t1
								t0 = mem64[stack + frame.is_leaf]
								if t0 ~= 0 then
									t0 = mem64[stack + frame.has_ret]
									if t0 ~= 0 then
										t1 = 1
										mem64[stack + frame.flag] = t1
									end
								end
								t0 = mem64[stack + frame.cur_sym]
								t0 <<= 4
								t0 += tiny
								mem64[stack + frame.ptr] = t0
								t1 = mem64[stack + frame.insn_cnt]
								mem64[t0] = t1
								t1 = mem64[stack + frame.flag]
								mem64[t0 + 8] = t1
							end
							t0 = mem64[stack + frame.sid]
							mem64[stack + frame.cur_sym] = t0
							t0 = 0
							mem64[stack + frame.insn_cnt] = t0
							t0 = 1
							mem64[stack + frame.is_leaf] = t0
							t0 = 0
							mem64[stack + frame.has_ret] = t0
						end
					end
				end
			elseif t0 == sapphire.STMT_INSN then
				t0 = mem64[stack + frame.cur_sym]
				if t0 >=s 0 then
					t0 = mem64[stack + frame.st]
					t0 = mem64[t0 + sapphire.SN_ARG1]
					mem64[stack + frame.ins] = t0
					if t0 ~= 0 then
						if arch == sapphire.ARCH_AARCH64 then
							t0 = mem64[t0 + a64_enc.AI_MNEM]
						else
							t0 = mem64[t0 + x86_enc.XI_MNEM]
						end
						mem64[stack + frame.mnem] = t0
						if t0 ~= 0 then
							a0 = t0
							addr.near @a1, d_m_nop
							invoke sys.streq
							if r0 == 0 then
								t0 = mem64[stack + frame.insn_cnt]
								t0 += 1
								mem64[stack + frame.insn_cnt] = t0
								t0 = mem64[stack + frame.st]
								t0 = mem64[t0 + sapphire.SN_MECH_CALL]
								if t0 ~= 0 then
									t0 = 0
									mem64[stack + frame.is_leaf] = t0
								end
								if arch == sapphire.ARCH_AARCH64 then
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, advise.m_bl
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.is_leaf] = t0
									end
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, d_m_blr
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.is_leaf] = t0
									end
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, d_m_svc
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.is_leaf] = t0
									end
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, d_m_br
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.is_leaf] = t0
									end
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, advise.m_ret
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 1
										mem64[stack + frame.has_ret] = t0
									end
								else
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, advise.xm_call
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.is_leaf] = t0
									end
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, d_m_syscall
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.is_leaf] = t0
									end
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, advise.xm_jmp
									invoke sys.streq
									if r0 ~= 0 then
										t0 = mem64[stack + frame.ins]
										t1:32 = mem8[t0 + x86_enc.XI_NOPS]
										if t1 ~= 1 then
											t1 = 0
											mem64[stack + frame.is_leaf] = t1
										else
											t0:32 = mem8[t0 + x86_enc.XI_OPS + x86_enc.XO_KIND]
											if t0 ~= x86_enc.XOP_IMM then
												t0 = 0
												mem64[stack + frame.is_leaf] = t0
											end
										end
									end
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, advise.m_ret
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 1
										mem64[stack + frame.has_ret] = t0
									end
								end
								// Reject jumps targeting outside the current function
								t0 = mem64[stack + frame.idx]
								t1 = advise.CF_SIZE
								t0 *= t1
								t1 = mem64[ctx + advise.AC_CFG]
								t0 += t1
								mem64[stack + frame.rec] = t0
								t0 = mem64[t0 + advise.CF_META]
								mem64[stack + frame.meta] = t0
								t1 = t0
								t1 &= advise.CFM_COND | advise.CFM_UNCOND
								if t1 ~= 0 then
									t1 = t0
									t1 &= advise.CFM_ESCAPES
									if t1 ~= 0 then
										t1 = 0
										mem64[stack + frame.is_leaf] = t1
									else
										t0 = mem64[stack + frame.rec]
										t1 = mem64[t0 + advise.CF_BRTGT]
										mem64[stack + frame.tsym] = t1
										if t1 ~= 0 then
											a0 = mem64[stack + frame.st]
											a1 = t1
											invoke advise.resolve_expr_to_label_sym
											mem64[stack + frame.bsym] = r0
											if r0 <s 0 then
												t0 = 0
												mem64[stack + frame.is_leaf] = t0
											else
												a0 := r0
												invoke core.sym_ptr
												t0 = mem64[r0 + sapphire.SM_KIND]
												if t0 == sapphire.SYM_LABEL then
													t0 = mem64[stack + frame.bsym]
													t1 = mem64[stack + frame.cur_sym]
													if t0 ~= t1 then
														t0 = 0
														mem64[stack + frame.is_leaf] = t0
													end
												end
											end
										else
											t0 = 0
											mem64[stack + frame.is_leaf] = t0
										end
									end
								elseif arch == sapphire.ARCH_AARCH64 then
									a0 = mem64[stack + frame.mnem]
									addr.near @a1, d_m_b
									invoke sys.streq
									if r0 ~= 0 then
										t0 = mem64[stack + frame.meta]
										t0 &= advise.CFM_ESCAPES
										if t0 ~= 0 then
											t0 = 0
											mem64[stack + frame.is_leaf] = t0
										end
									end
								end
							end
						end
					end
				end
			end
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ht_cls_loop
			.ht_cls_done:
			t0 = mem64[stack + frame.cur_sym]
			if t0 >=s 0 then
				t1 = 0
				mem64[stack + frame.flag] = t1
				t0 = mem64[stack + frame.is_leaf]
				if t0 ~= 0 then
					t0 = mem64[stack + frame.has_ret]
					if t0 ~= 0 then
						t1 = 1
						mem64[stack + frame.flag] = t1
					end
				end
				t0 = mem64[stack + frame.cur_sym]
				t0 <<= 4
				t0 += tiny
				mem64[stack + frame.ptr] = t0
				t1 = mem64[stack + frame.insn_cnt]
				mem64[t0] = t1
				t1 = mem64[stack + frame.flag]
				mem64[t0 + 8] = t1
			end

			// Loop membership
			a0 = ctx
			addr_stack @a1, frame.lm
			invoke mark_loop_stmts
			t0 = mem64[stack + frame.lm + LM_IDS]
			mem64[stack + frame.loop_ids] = t0
			t0 = mem64[stack + frame.lm + LM_COUNT]
			mem64[stack + frame.loop_cnt] = t0
			if t0 == 0 then
				goto .ht_done
			end
			t0 = 0
			mem64[stack + frame.idx] = t0
			.ht_scan_loop:
			t0 = mem64[stack + frame.idx]
			if t0 >=s stmt_len then
				goto .ht_done
			end
			t0 <<= 2
			t1 = mem64[stack + frame.loop_ids]
			t0 += t1
			t1 = mem32[t0]
			t1 = sext32(t1)
			mem64[stack + frame.lid] = t1
			if t1 <s 0 then
				goto .ht_next
			end
			a0 = mem64[stack + frame.idx]
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				goto .ht_next
			end
			t0 = mem64[r0 + sapphire.SN_ARG1]
			mem64[stack + frame.ins] = t0
			if t0 == 0 then
				goto .ht_next
			end
			if arch == sapphire.ARCH_AARCH64 then
				t1 = mem64[t0 + a64_enc.AI_MNEM]
				mem64[stack + frame.mnem] = t1
				if t1 == 0 then
					goto .ht_next
				end
				a0 = t1
				addr.near @a1, advise.m_bl
				invoke sys.streq
				if r0 == 0 then
					goto .ht_next
				end
				t0 = mem64[stack + frame.ins]
				t1 = mem64[t0 + a64_enc.AI_NOPS]
				if t1 <s 1 then
					goto .ht_next
				end
				t0 += a64_enc.AI_OPS
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_IMM then
					goto .ht_next
				end
				t1 = mem64[t0 + a64_enc.AO_E]
				mem64[stack + frame.expr] = t1
			else
				t1 = mem64[t0 + x86_enc.XI_MNEM]
				mem64[stack + frame.mnem] = t1
				if t1 == 0 then
					goto .ht_next
				end
				a0 = t1
				addr.near @a1, advise.xm_call
				invoke sys.streq
				if r0 == 0 then
					goto .ht_next
				end
				t0 = mem64[stack + frame.ins]
				t1:32 = mem8[t0 + x86_enc.XI_NOPS]
				if t1 <s 1 then
					goto .ht_next
				end
				t0 += x86_enc.XI_OPS
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .ht_next
				end
				t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
				mem64[stack + frame.expr] = t1
			end
			a0 = mem64[stack + frame.st]
			a1 = mem64[stack + frame.expr]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .ht_next
			end
			mem64[stack + frame.sym_idx] = r0
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .ht_next
			end
			mem64[stack + frame.callee] = r0
			if r0 >=s sym_len then
				goto .ht_next
			end
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_MOD]
			mem64[stack + frame.sm_mod] = t0
			t1 = mem64[stack + frame.st]
			t1 = mem64[t1 + sapphire.SN_MOD]
			if t0 == t1 then
				goto .ht_next
			end
			t0 = mem64[stack + frame.callee]
			t0 <<= 4
			t0 += tiny
			mem64[stack + frame.ptr] = t0
			t1 = mem64[t0 + 8]
			if t1 == 0 then
				goto .ht_next
			end
			t1 = mem64[t0]
			if t1 <s 1 then
				goto .ht_next
			end
			if t1 >s 8 then
				goto .ht_next
			end
			mem64[stack + frame.nops] = t1
			// Resolve callee names
			a0 = mem64[stack + frame.callee]
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_NAME]
			mem64[stack + frame.symname] = t0
			t0 = 0
			mem64[stack + frame.modname] = t0
			t1 = mem64[stack + frame.sm_mod]
			if t1 >=s 0 then
				a0 = t1
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_NAME]
				mem64[stack + frame.modname] = t0
			end
			invoke advise.sb_begin
			mem64[stack + frame.sbp] = r0
			addr.near @a0, d_s_tiny_m1
			invoke advise.sb_cstr
			t0 = mem64[stack + frame.modname]
			if t0 ~= 0 then
				a0 = t0
				invoke advise.sb_cstr
				a0 = '.'
				invoke advise.sb_ch
			end
			t0 = mem64[stack + frame.symname]
			if t0 ~= 0 then
				a0 = t0
				invoke advise.sb_cstr
			end
			addr.near @a0, d_s_tiny_m2
			invoke advise.sb_cstr
			a0 = mem64[stack + frame.nops]
			invoke advise.sb_u64
			addr.near @a0, d_s_tiny_m3
			invoke advise.sb_cstr
			a0 = mem64[stack + frame.sbp]
			invoke advise.sb_end
			mem64[stack + frame.msg] = r0
			a0 = ctx
			a1 = mem64[stack + frame.st]
			addr.near @a2, d_dt_tiny
			a3 = mem64[stack + frame.msg]
			invoke emit_intent_finding_msg
			.ht_next:
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ht_scan_loop
			.ht_done:
		end
		ret
	end

// check_large_stack_frame(arg0=AdviseCtx*) — --intent
align 4
check_large_stack_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, arch @ abi.s1, stmt_len @ abi.s2, cfg @ abi.s3, sym_len @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64, st: u64, kind: u64, sid: u64, cur_sym: u64, cur_st: u64, cur_start: u64, cur_alloc: u64, max_alloc: u64, stopped: u64, ins: u64, mnem: u64, nops: u64, ops: u64, k: u64, op: u64, op1: u64, op2: u64, expr: u64, val: u64, rec: u64, meta: u64, succ: u64, mode: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_INTENT
			if t0 == 0 then
				goto .ls_done
			end
			addr.near @a0, d_r_large_frame
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .ls_done
			end
			arch = mem64[state + sapphire.ST_ARCH]
			cfg = mem64[ctx + advise.AC_CFG]
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			sym_len = mem64[state + sapphire.ST_SYM_LEN]
			a0 = -1
			mem64[stack + frame.cur_sym] = a0
			a0 = 0
			mem64[stack + frame.cur_alloc] = a0
			mem64[stack + frame.max_alloc] = a0
			mem64[stack + frame.stopped] = a0
			mem64[stack + frame.idx] = a0
			.ls_loop:
			t0 = mem64[stack + frame.idx]
			if t0 >=s stmt_len then
				goto .ls_finish
			end
			a0 = t0
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			mem64[stack + frame.kind] = t0
			if t0 == sapphire.STMT_LABEL then
				t0 = mem64[r0 + sapphire.SN_ARG1]
				mem64[stack + frame.sid] = t0
				if t0 >=s 0 then
					if t0 <s sym_len then
						a0 = t0
						invoke core.sym_ptr
						t1 = mem64[r0 + sapphire.SM_KIND]
						if t1 == sapphire.SYM_LABEL then
							t0 = mem64[stack + frame.cur_sym]
							if t0 >=s 0 then
								t1 = mem64[stack + frame.max_alloc]
								movi @t0, 3584
								if t1 >=s t0 then
									a0 = ctx
									a1 = mem64[stack + frame.cur_st]
									a2 = mem64[stack + frame.cur_sym]
									a3 = t1
									invoke emit_large_stack_finding
								end
							end
							t0 = mem64[stack + frame.sid]
							mem64[stack + frame.cur_sym] = t0
							t0 = mem64[stack + frame.st]
							mem64[stack + frame.cur_st] = t0
							t0 = mem64[stack + frame.idx]
							mem64[stack + frame.cur_start] = t0
							t0 = 0
							mem64[stack + frame.cur_alloc] = t0
							mem64[stack + frame.max_alloc] = t0
							mem64[stack + frame.stopped] = t0
						end
					end
				end
				goto .ls_next
			end
			if t0 ~= sapphire.STMT_INSN then
				goto .ls_next
			end
			t0 = mem64[stack + frame.cur_sym]
			if t0 <s 0 then
				goto .ls_next
			end
			t0 = mem64[stack + frame.stopped]
			if t0 ~= 0 then
				goto .ls_next
			end
			// Stop accumulating on a backward branch inside this function
			t0 = mem64[stack + frame.idx]
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			mem64[stack + frame.rec] = t0
			t1 = mem64[t0 + advise.CF_META]
			mem64[stack + frame.meta] = t1
			t0 = t1
			t0 &= advise.CFM_COND | advise.CFM_UNCOND
			if t0 ~= 0 then
				t0 = mem64[stack + frame.rec]
				t1 = mem64[t0 + advise.CF_SUCC0]
				t0 = mem64[stack + frame.cur_start]
				if t1 >=s t0 then
					t1 = mem64[stack + frame.idx]
					if t0 <s t1 then
						t0 = mem64[stack + frame.rec]
						t0 = mem64[t0 + advise.CF_SUCC0]
						if t0 <s t1 then
							t1 = 1
							mem64[stack + frame.stopped] = t1
						end
					end
				end
				t0 = mem64[stack + frame.rec]
				t1 = mem64[t0 + advise.CF_SUCC1]
				t0 = mem64[stack + frame.cur_start]
				if t1 >=s t0 then
					t1 = mem64[stack + frame.idx]
					if t0 <s t1 then
						t0 = mem64[stack + frame.rec]
						t0 = mem64[t0 + advise.CF_SUCC1]
						if t0 <s t1 then
							t1 = 1
							mem64[stack + frame.stopped] = t1
						end
					end
				end
				t0 = mem64[stack + frame.stopped]
				if t0 ~= 0 then
					goto .ls_next
				end
			end
			// Unconditional forward jump to a shared epilogue/merge ends this path's frame delta
			t0 = mem64[stack + frame.meta]
			t0 &= advise.CFM_UNCOND
			if t0 ~= 0 then
				t0 = mem64[stack + frame.rec]
				t1 = mem64[t0 + advise.CF_SUCC0]
				t0 = mem64[stack + frame.idx]
				if t1 >s t0 then
					t0 += 1
					if t1 >s t0 then
						t0 = 0
						mem64[stack + frame.cur_alloc] = t0
					end
				end
			end
			t0 = mem64[stack + frame.st]
			t0 = mem64[t0 + sapphire.SN_ARG1]
			mem64[stack + frame.ins] = t0
			if t0 == 0 then
				goto .ls_next
			end
			if arch == sapphire.ARCH_AARCH64 then
				t0 = mem64[t0 + a64_enc.AI_MNEM]
				mem64[stack + frame.mnem] = t0
				if t0 == 0 then
					goto .ls_next
				end
				a0 = t0
				addr.near @a1, d_tbl_a_spadj
				invoke streq_tbl
				if r0 ~= 0 then
					t0 = mem64[stack + frame.ins]
					t0 = mem64[t0 + a64_enc.AI_NOPS]
					mem64[stack + frame.nops] = t0
					if t0 >=s 3 then
						t0 = mem64[stack + frame.ins]
						t0 += a64_enc.AI_OPS
						mem64[stack + frame.ops] = t0
						t1:32 = mem16[t0 + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							t1 = mem64[t0 + a64_enc.AO_B]
							if t1 == 31 then
								t0 += a64_enc.AO_SIZE
								mem64[stack + frame.op1] = t0
								t1:32 = mem16[t0 + a64_enc.AO_KIND]
								if t1 == a64_enc.AOP_REG then
									t1 = mem64[t0 + a64_enc.AO_B]
									if t1 == 31 then
										t0 += a64_enc.AO_SIZE
										mem64[stack + frame.op2] = t0
										t1:32 = mem16[t0 + a64_enc.AO_KIND]
										if t1 == a64_enc.AOP_IMM then
											t1 = mem64[t0 + a64_enc.AO_E]
											mem64[stack + frame.expr] = t1
											a0 = mem64[stack + frame.st]
											a1 = t1
											invoke advise.eval_pure_i64
											mem64[stack + frame.val] = r0
											if r1 ~= 0 then
												a0 = mem64[stack + frame.mnem]
												addr.near @a1, d_m_sub
												invoke sys.streq
												t0 = mem64[stack + frame.cur_alloc]
												t1 = mem64[stack + frame.val]
												if r0 ~= 0 then
													t0 += t1
												else
													t0 -= t1
												end
												if t0 <s 0 then
													t0 = 0
												end
												mem64[stack + frame.cur_alloc] = t0
												t1 = mem64[stack + frame.max_alloc]
												if t0 >s t1 then
													mem64[stack + frame.max_alloc] = t0
												end
											end
										end
									end
								end
							end
						end
					end
				end
				// Pre/post-indexed SP memory adjustment
				t0 = mem64[stack + frame.ins]
				t1 = mem64[t0 + a64_enc.AI_NOPS]
				mem64[stack + frame.nops] = t1
				t0 += a64_enc.AI_OPS
				mem64[stack + frame.ops] = t0
				t1 = 0
				mem64[stack + frame.k] = t1
				.ls_a64_mem:
				t0 = mem64[stack + frame.k]
				t1 = mem64[stack + frame.nops]
				if t0 >=s t1 then
					goto .ls_a64_mem_done
				end
				t1 = a64_enc.AO_SIZE
				t0 *= t1
				t1 = mem64[stack + frame.ops]
				t0 += t1
				mem64[stack + frame.op] = t0
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_MEM then
					goto .ls_a64_mem_next
				end
				t1 = mem64[t0 + a64_enc.AO_B]
				if t1 ~= 31 then
					goto .ls_a64_mem_next
				end
				t1:32 = mem16[t0 + a64_enc.AO_A]
				mem64[stack + frame.mode] = t1
				if t1 ~= a64_enc.AMEM_PRE then
					if t1 ~= a64_enc.AMEM_POST then
						goto .ls_a64_mem_next
					end
				end
				t1 = mem64[t0 + a64_enc.AO_E]
				mem64[stack + frame.expr] = t1
				a0 = mem64[stack + frame.st]
				a1 = t1
				invoke advise.eval_pure_i64
				mem64[stack + frame.val] = r0
				if r1 ~= 0 then
					t0 = mem64[stack + frame.cur_alloc]
					t1 = mem64[stack + frame.val]
					t0 -= t1
					if t0 <s 0 then
						t0 = 0
					end
					mem64[stack + frame.cur_alloc] = t0
					t1 = mem64[stack + frame.max_alloc]
					if t0 >s t1 then
						mem64[stack + frame.max_alloc] = t0
					end
				end
				.ls_a64_mem_next:
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
				goto .ls_a64_mem
				.ls_a64_mem_done:
				a0 = mem64[stack + frame.mnem]
				addr.near @a1, advise.m_ret
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 0
					mem64[stack + frame.cur_alloc] = t0
				end
			else
				t0 = mem64[t0 + x86_enc.XI_MNEM]
				mem64[stack + frame.mnem] = t0
				if t0 == 0 then
					goto .ls_next
				end
				a0 = t0
				addr.near @a1, advise.xm_push
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.cur_alloc]
					t0 += 8
					mem64[stack + frame.cur_alloc] = t0
					t1 = mem64[stack + frame.max_alloc]
					if t0 >s t1 then
						mem64[stack + frame.max_alloc] = t0
					end
				else
					a0 = mem64[stack + frame.mnem]
					addr.near @a1, advise.xm_pop
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.cur_alloc]
						t0 -= 8
						if t0 <s 0 then
							t0 = 0
						end
						mem64[stack + frame.cur_alloc] = t0
					else
						a0 = mem64[stack + frame.mnem]
						addr.near @a1, d_tbl_x_spadj
						invoke streq_tbl
						if r0 ~= 0 then
							t0 = mem64[stack + frame.ins]
							t0:32 = mem8[t0 + x86_enc.XI_NOPS]
							mem64[stack + frame.nops] = t0
							if t0 >=s 2 then
								t0 = mem64[stack + frame.ins]
								t0 += x86_enc.XI_OPS
								mem64[stack + frame.ops] = t0
								t1:32 = mem8[t0 + x86_enc.XO_KIND]
								if t1 == x86_enc.XOP_REG then
									t1 = smem8[t0 + x86_enc.XO_RCLS]
									a0 = 0
									if t1 == x86_enc.XR_GP64 then
										a0 = 1
									elseif t1 == x86_enc.XR_GP32 then
										a0 = 1
									end
									if a0 ~= 0 then
										t1:32 = mem8[t0 + x86_enc.XO_RNUM]
										if t1 == 4 then
											t0 += x86_enc.XO_SIZE
											mem64[stack + frame.op1] = t0
											t1:32 = mem8[t0 + x86_enc.XO_KIND]
											if t1 == x86_enc.XOP_IMM then
												t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
												mem64[stack + frame.expr] = t1
												a0 = mem64[stack + frame.st]
												a1 = t1
												invoke advise.eval_pure_i64
												mem64[stack + frame.val] = r0
												if r1 ~= 0 then
													a0 = mem64[stack + frame.mnem]
													addr.near @a1, d_m_sub
													invoke sys.streq
													t0 = mem64[stack + frame.cur_alloc]
													t1 = mem64[stack + frame.val]
													if r0 ~= 0 then
														t0 += t1
													else
														t0 -= t1
													end
													if t0 <s 0 then
														t0 = 0
													end
													mem64[stack + frame.cur_alloc] = t0
													t1 = mem64[stack + frame.max_alloc]
													if t0 >s t1 then
														mem64[stack + frame.max_alloc] = t0
													end
												end
											end
										end
									end
								end
							end
						else
							a0 = mem64[stack + frame.mnem]
							addr.near @a1, advise.m_ret
							invoke sys.streq
							if r0 ~= 0 then
								t0 = 0
								mem64[stack + frame.cur_alloc] = t0
							end
						end
					end
				end
			end
			.ls_next:
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ls_loop
			.ls_finish:
			t0 = mem64[stack + frame.cur_sym]
			if t0 >=s 0 then
				t1 = mem64[stack + frame.max_alloc]
				movi @t0, 3584
				if t1 >=s t0 then
					a0 = ctx
					a1 = mem64[stack + frame.cur_st]
					a2 = mem64[stack + frame.cur_sym]
					a3 = t1
					invoke emit_large_stack_finding
				end
			end
			.ls_done:
		end
		ret
	end

d_r_fp_bounce: byte "fp-gpr-bounce", 0
d_r_stk_rel:   byte "stack-scratch-reload", 0
d_r_setcc_br:  byte "unfused-setcc-branch", 0
d_r_div_loop:  byte "div-in-loop", 0
d_r_pow2_imul: byte "pow2-imul", 0
d_r_avx_sse:   byte "avx-sse-transition", 0
d_r_fdep:      byte "false-dependency", 0
d_r_bsel:      byte "branchless-select", 0
d_r_pp_loop:   byte "stack-push-pop-in-loop", 0

d_m_fmov:    byte "fmov", 0
d_m_movd:    byte "movd", 0
d_m_movq:    byte "movq", 0
d_m_vmovd:   byte "vmovd", 0
d_m_vmovq:   byte "vmovq", 0
d_m_str:     byte "str", 0
d_m_ldr:     byte "ldr", 0
d_m_cset:    byte "cset", 0
d_m_cbz:     byte "cbz", 0
d_m_cbnz:    byte "cbnz", 0
d_m_beq:     byte "b.eq", 0
d_m_bne:     byte "b.ne", 0
d_m_movzx:   byte "movzx", 0
d_m_test:    byte "test", 0
d_m_je:      byte "je", 0
d_m_jz:      byte "jz", 0
d_m_jne:     byte "jne", 0
d_m_jnz:     byte "jnz", 0
d_m_ucomiss:  byte "ucomiss", 0
d_m_ucomisd:  byte "ucomisd", 0
d_m_comiss:   byte "comiss", 0
d_m_comisd:   byte "comisd", 0
d_m_vucomiss: byte "vucomiss", 0
d_m_vucomisd: byte "vucomisd", 0
d_m_vcomiss:  byte "vcomiss", 0
d_m_vcomisd:  byte "vcomisd", 0
d_m_div:     byte "div", 0
d_m_idiv:    byte "idiv", 0
d_m_udiv:    byte "udiv", 0
d_m_sdiv:    byte "sdiv", 0
d_m_imul:    byte "imul", 0
d_m_movz:    byte "movz", 0
d_m_mov_a:   byte "mov", 0

align 8
d_tbl_x_fpmov: qword d_m_movd - d_tbl_x_fpmov, d_m_movq - d_tbl_x_fpmov, d_m_vmovd - d_tbl_x_fpmov, d_m_vmovq - d_tbl_x_fpmov, 0
d_tbl_a_cbz:   qword d_m_cbz - d_tbl_a_cbz, d_m_cbnz - d_tbl_a_cbz, 0
d_tbl_a_beq:   qword d_m_beq - d_tbl_a_beq, d_m_bne - d_tbl_a_beq, 0
d_tbl_x_ucomi: qword d_m_ucomiss - d_tbl_x_ucomi, d_m_ucomisd - d_tbl_x_ucomi, d_m_comiss - d_tbl_x_ucomi, d_m_comisd - d_tbl_x_ucomi, d_m_vucomiss - d_tbl_x_ucomi, d_m_vucomisd - d_tbl_x_ucomi, d_m_vcomiss - d_tbl_x_ucomi, d_m_vcomisd - d_tbl_x_ucomi, 0
d_tbl_x_jcc:   qword d_m_je - d_tbl_x_jcc, d_m_jz - d_tbl_x_jcc, d_m_jne - d_tbl_x_jcc, d_m_jnz - d_tbl_x_jcc, 0
d_tbl_a_div:   qword d_m_udiv - d_tbl_a_div, d_m_sdiv - d_tbl_a_div, 0
d_tbl_x_div:   qword d_m_div - d_tbl_x_div, d_m_idiv - d_tbl_x_div, 0
d_tbl_a_mov:   qword d_m_mov_a - d_tbl_a_mov, d_m_movz - d_tbl_a_mov, 0
d_tbl_x_spmem: qword advise.m_mov - d_tbl_x_spmem, advise.d_xm_movss - d_tbl_x_spmem, advise.d_xm_movsd - d_tbl_x_spmem, advise.d_xm_movaps - d_tbl_x_spmem, advise.d_xm_movups - d_tbl_x_spmem, advise.d_xm_movdqa - d_tbl_x_spmem, advise.d_xm_movdqu - d_tbl_x_spmem, 0
d_tbl_x_vzero: qword advise.d_xm_vzeroupper - d_tbl_x_vzero, advise.d_xm_vzeroall - d_tbl_x_vzero, 0
d_tbl_x_fdep_gp: qword advise.d_xm_lzcnt - d_tbl_x_fdep_gp, advise.d_xm_tzcnt - d_tbl_x_fdep_gp, advise.d_xm_popcnt - d_tbl_x_fdep_gp, advise.d_xm_bsf - d_tbl_x_fdep_gp, advise.d_xm_bsr - d_tbl_x_fdep_gp, 0
d_tbl_x_fdep_fp: qword advise.d_xm_cvtsi2ss - d_tbl_x_fdep_fp, advise.d_xm_cvtsi2sd - d_tbl_x_fdep_fp, advise.d_xm_sqrtss - d_tbl_x_fdep_fp, advise.d_xm_sqrtsd - d_tbl_x_fdep_fp, 0
d_tbl_x_xmm_clr: qword advise.d_xm_xorps - d_tbl_x_xmm_clr, advise.d_xm_xorpd - d_tbl_x_xmm_clr, advise.d_xm_pxor - d_tbl_x_xmm_clr, advise.d_xm_vxorps - d_tbl_x_xmm_clr, advise.d_xm_vxorpd - d_tbl_x_xmm_clr, advise.d_xm_vpxor - d_tbl_x_xmm_clr, 0
d_tbl_x_pushpop: qword advise.xm_push - d_tbl_x_pushpop, advise.xm_pop - d_tbl_x_pushpop, 0
d_tbl_bsel_mnem: qword advise.m_mov - d_tbl_bsel_mnem, advise.m_add - d_tbl_bsel_mnem, advise.m_sub - d_tbl_bsel_mnem, 0

d_dt_vec:    qword d_r_vec - d_dt_vec,       d_s_vc_msg - d_dt_vec,    d_s_vc_act - d_dt_vec,    d_s_vc_can - d_dt_vec,    d_s_vc_evs - d_dt_vec,    d_s_vc_cs - d_dt_vec
d_dt_fb:     qword d_r_fp_bounce - d_dt_fb,  d_s_fb_msg - d_dt_fb,     d_s_fb_act - d_dt_fb,     d_s_fb_can - d_dt_fb,     d_s_fb_evs - d_dt_fb,     d_s_fb_cs - d_dt_fb
d_dt_sr:     qword d_r_stk_rel - d_dt_sr,    d_s_sr_msg - d_dt_sr,     d_s_sr_act - d_dt_sr,     d_s_sr_can - d_dt_sr,     d_s_sr_evs - d_dt_sr,     d_s_sr_cs - d_dt_sr
d_dt_sb:     qword d_r_setcc_br - d_dt_sb,   d_s_sb_msg - d_dt_sb,     d_s_sb_act - d_dt_sb,     d_s_sb_can - d_dt_sb,     d_s_sb_evs - d_dt_sb,     d_s_sb_cs - d_dt_sb
d_dt_dl:     qword d_r_div_loop - d_dt_dl,   d_s_dl_msg - d_dt_dl,     d_s_dl_act - d_dt_dl,     d_s_dl_can - d_dt_dl,     d_s_dl_evs - d_dt_dl,     d_s_dl_cs - d_dt_dl
d_dt_p2m:    qword d_r_pow2_imul - d_dt_p2m, d_s_p2m_msg - d_dt_p2m,   d_s_p2m_act - d_dt_p2m,   d_s_p2m_can - d_dt_p2m,   d_s_p2m_evs - d_dt_p2m,   d_s_p2m_cs - d_dt_p2m
d_dt_avx:    qword d_r_avx_sse - d_dt_avx,   d_s_avx_msg - d_dt_avx,   d_s_avx_act - d_dt_avx,   d_s_avx_can - d_dt_avx,   d_s_avx_evs - d_dt_avx,   d_s_avx_cs - d_dt_avx
d_dt_fdep:   qword d_r_fdep - d_dt_fdep,     d_s_fdep_msg - d_dt_fdep, d_s_fdep_act - d_dt_fdep, d_s_fdep_can - d_dt_fdep, d_s_fdep_evs - d_dt_fdep, d_s_fdep_cs - d_dt_fdep
d_dt_bsel:   qword d_r_bsel - d_dt_bsel,     d_s_bsel_msg - d_dt_bsel, d_s_bsel_act - d_dt_bsel, d_s_bsel_can - d_dt_bsel, d_s_bsel_evs - d_dt_bsel, d_s_bsel_cs - d_dt_bsel
d_dt_pploop: qword d_r_pp_loop - d_dt_pploop, d_s_pp_msg - d_dt_pploop, d_s_pp_act - d_dt_pploop, d_s_pp_can - d_dt_pploop, d_s_pp_evs - d_dt_pploop, d_s_pp_cs - d_dt_pploop

d_s_avx_msg:  byte "Legacy SSE instruction or exported return while upper YMM/ZMM state is dirty without `vzeroupper` (~70-cycle AVX-SSE transition stall).", 0
d_s_avx_act:  byte "dirty YMM/ZMM state reaching legacy non-VEX SSE or exported return", 0
d_s_avx_can:  byte "emit `vzeroupper` before legacy SSE/return or use VEX-encoded `v*` instructions", 0
d_s_avx_evs:  byte "prior YMM/ZMM instruction dirtied upper vector state without intervening `vzeroupper`/`vzeroall`", 0
d_s_avx_cs:   byte "microarchitectural latency: avoids ~70-cycle AVX/SSE transition penalty", 0
d_s_fdep_msg: byte "Instruction has a false output dependency on its destination register (`lzcnt`/`tzcnt`/`popcnt`/`bsf`/`bsr` or legacy 2-op `cvtsi2s*`/`sqrts*`); zero destination first or use VEX.", 0
d_s_fdep_act: byte "false destination dependency without preceding zero-idiom", 0
d_s_fdep_can: byte "break dependency with `xor dst32, dst32` / `xorps xmm, xmm` or use 3-op VEX form", 0
d_s_fdep_evs: byte "hardware stalls on prior writes to dst even though output is independent", 0
d_s_fdep_cs:  byte "microarchitectural latency: breaks false loop-carried dependency chain", 0
d_s_bsel_msg: byte "Conditional branch inside a loop skips a single pure register operation; consider branchless `cmovcc`/`csel` if unpredictable.", 0
d_s_bsel_act: byte "conditional skip over 1 pure register mov/add/sub inside a loop", 0
d_s_bsel_can: byte "branchless `cmovcc` (x86-64) or `csel` (AArch64) when branch is data-dependent", 0
d_s_bsel_evs: byte "single-entry diamond inside a loop with no memory operands (safe to evaluate unconditionally)", 0
d_s_bsel_cs:  byte "microarchitectural latency: eliminates ~15-cycle branch mispredictions", 0
d_s_pp_msg:   byte "Stack `push`/`pop` or SP pre/post-indexed load/store inside a call-free loop creates a serial SP dependency chain; allocate locals once outside the loop.", 0
d_s_pp_act:   byte "dynamic stack push/pop inside a call-free loop", 0
d_s_pp_can:   byte "hoist stack allocation to prologue (`frame locals(...)`) or keep value in a register", 0
d_s_pp_evs:   byte "enclosed in a backward-branch loop with no calls", 0
d_s_pp_cs:    byte "microarchitectural throughput: removes serial SP chain and memory traffic", 0

d_s_fb_msg:  byte "Back-to-back FP-to-GPR-to-FP register bounce; keep intermediate float values in XMM/S/D registers.", 0
d_s_fb_act:  byte "FP -> GPR -> FP domain crossing on the same register", 0
d_s_fb_can:  byte "keep value in FP register across chained float operations", 0
d_s_fb_evs:  byte "same-block movd/movq/fmov roundtrip without intervening integer use", 0
d_s_fb_cs:   byte "microarchitectural latency: avoids INT<->FP domain crossing stalls", 0
d_s_sr_msg:  byte "Immediate stack scratch reload from the same [rsp/sp + off] slot (store-to-load forwarding hazard); keep the value in a register.", 0
d_s_sr_act:  byte "stack store followed within 6 instructions by reload of the same slot", 0
d_s_sr_can:  byte "hold temporary in a volatile register or use indexed addressing", 0
d_s_sr_evs:  byte "same-block store/load to identical [rsp/sp + const] slot with no intervening store or SP change", 0
d_s_sr_cs:   byte "microarchitectural latency: avoids STLF stall and redundant stack traffic", 0
d_s_sb_msg:  byte "Materialized boolean from setcc/cset is tested and branched on immediately while dead after the branch; branch directly on condition flags.", 0
d_s_sb_act:  byte "setcc/cset + zero-test + branch", 0
d_s_sb_can:  byte "direct conditional branch (jcc / b.cc) on prior comparison flags", 0
d_s_sb_evs:  byte "boolean register is dead after the branch and condition flags can branch directly", 0
d_s_sb_cs:   byte "code size & latency: eliminates 2-3 instructions per branch", 0
d_s_dl_msg:  byte "Hardware integer division inside a backward-branch loop; consider hoisting, fixed-point DDA, or reciprocal multiply if divisor is constant/invariant.", 0
d_s_dl_act:  byte "div/idiv/udiv/sdiv inside loop body", 0
d_s_dl_can:  byte "reciprocal multiply-shift, shift for power-of-two, or hoist loop-invariant division", 0
d_s_dl_evs:  byte "integer division enclosed by intra-function backward branch", 0
d_s_dl_cs:   byte "loop throughput: integer division has 10-40 cycle latency and low throughput", 0
d_s_p2m_msg: byte "Integer multiply by a power-of-two constant; replace with a left shift (shl / lsl).", 0
d_s_p2m_act: byte "imul/mul by power-of-two constant > 1", 0
d_s_p2m_can: byte "left shift (<<= log2(k))", 0
d_s_p2m_evs: byte "pure constant multiplier is a power of two > 1", 0
d_s_p2m_cs:  byte "latency & code size: 1-cycle shift vs. 3-cycle multiply + constant load", 0


// ---- Issue #266 Rule Metadata ----
d_r_cold_arm:    byte "cold-arm-pressure", 0
d_r_tiny_callee: byte "hot-loop-tiny-callee", 0
d_r_large_frame: byte "large-stack-frame", 0

d_s_cold_m1: byte "Loop has ", 0
d_s_cold_m2: byte " stack-traffic ops", 0
d_s_cold_m3: byte "; cold branch arm at line ", 0
d_s_cold_m4: byte " holds ", 0
d_s_cold_m5: byte " live registers (high spill pressure).", 0
d_s_cold_m6: byte " (high register/spill pressure).", 0
d_s_cold_act: byte "loop with >=6 stack-traffic instructions and high-pressure branch arm", 0
d_s_cold_can: byte "Outline the cold branch arm into a separate helper (@cold / noinline) to cut loop spill traffic.", 0
d_s_cold_evs: byte "loop spans >=6 stack memory operations; branch arm peaks above sibling pressure or holds a call", 0
d_s_cold_cs:  byte "intent question: outlining cold arm shrinks hot loop and reduces spill traffic", 0

d_s_tiny_m1: byte "Cross-module call in loop to tiny leaf '", 0
d_s_tiny_m2: byte "' (", 0
d_s_tiny_m3: byte " insns).", 0
d_s_tiny_act: byte "cross-module direct call inside loop to <=8-instruction leaf helper", 0
d_s_tiny_can: byte "Inline this tiny leaf helper (or build with --opt max) to eliminate loop call overhead.", 0
d_s_tiny_evs: byte "direct call inside backward-branch loop targets a different-module leaf function with 1..8 non-nop insns and ret", 0
d_s_tiny_cs:  byte "intent question: removes call/return overhead on every loop iteration", 0

d_s_lfrm_m1:  byte "Function '", 0
d_s_lfrm_m2:  byte "' allocates ", 0
d_s_lfrm_m3a: byte "B stack frame (approaches 4095B portable single-instruction limit).", 0
d_s_lfrm_m3b: byte "B stack frame (exceeds 4095B portable single-instruction limit).", 0
d_s_lfrm_act: byte "function stack frame >= 3584B", 0
d_s_lfrm_can: byte "Consider shrinking local stack buffers, outlining large scratch storage, or moving cold buffers out of hot frames.", 0
d_s_lfrm_evs: byte "sum of function prologue push/sub rsp or sub sp/stp pre-index stack adjustments reaches threshold", 0
d_s_lfrm_cs:  byte "intent question: keeps frames within single-instruction immediate / low stack footprint", 0

d_m_nop:     byte "nop", 0
d_m_blr:     byte "blr", 0
d_m_svc:     byte "svc", 0
d_m_br:      byte "br", 0
d_m_syscall: byte "syscall", 0
d_m_sub:     byte "sub", 0
d_m_b:       byte "b", 0
d_m_add:     byte "add", 0
d_m_stp:     byte "stp", 0
d_m_ldp:     byte "ldp", 0
d_m_stur:    byte "stur", 0
d_m_ldur:    byte "ldur", 0
d_m_strb:    byte "strb", 0
d_m_ldrb:    byte "ldrb", 0
d_m_strh:    byte "strh", 0
d_m_ldrh:    byte "ldrh", 0
d_m_ldrsw:   byte "ldrsw", 0

align 8
d_tbl_a_spmem: qword d_m_ldr - d_tbl_a_spmem, d_m_str - d_tbl_a_spmem, d_m_stp - d_tbl_a_spmem, d_m_ldp - d_tbl_a_spmem, d_m_stur - d_tbl_a_spmem, d_m_ldur - d_tbl_a_spmem, d_m_strb - d_tbl_a_spmem, d_m_ldrb - d_tbl_a_spmem, d_m_strh - d_tbl_a_spmem, d_m_ldrh - d_tbl_a_spmem, d_m_ldrsw - d_tbl_a_spmem, 0
d_tbl_a_spadj: qword d_m_sub - d_tbl_a_spadj, d_m_add - d_tbl_a_spadj, 0
d_tbl_x_spadj: qword d_m_sub - d_tbl_x_spadj, d_m_add - d_tbl_x_spadj, 0

d_dt_cold: qword d_r_cold_arm - d_dt_cold, d_s_cold_m1 - d_dt_cold, d_s_cold_act - d_dt_cold, d_s_cold_can - d_dt_cold, d_s_cold_evs - d_dt_cold, d_s_cold_cs - d_dt_cold
d_dt_tiny: qword d_r_tiny_callee - d_dt_tiny, d_s_tiny_m1 - d_dt_tiny, d_s_tiny_act - d_dt_tiny, d_s_tiny_can - d_dt_tiny, d_s_tiny_evs - d_dt_tiny, d_s_tiny_cs - d_dt_tiny
d_dt_frame: qword d_r_large_frame - d_dt_frame, d_s_lfrm_m1 - d_dt_frame, d_s_lfrm_act - d_dt_frame, d_s_lfrm_can - d_dt_frame, d_s_lfrm_evs - d_dt_frame, d_s_lfrm_cs - d_dt_frame
