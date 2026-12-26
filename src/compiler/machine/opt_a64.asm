// ============================================================================
// AArch64 Proven Peephole Pass
// ============================================================================

contract opt_a64_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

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
						invoke core_opt.is_branch_to_next
						if r0 ~= 0 then
							a0 = st
							invoke core_opt.mark_deleted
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
				addr.near @a1, core_opt.opt_s_blt
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 1                          // tbnz
					goto .a_cs_chk
				end
				a0 = mem64[stack + frame.mn]
				addr.near @a1, core_opt.opt_s_bge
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
					invoke core_opt.a64_tbz_range_ok
					if r0 == 0 then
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
					invoke core_opt.grow_a64_insn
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
					invoke core_opt.mark_deleted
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
											invoke core_opt.mark_deleted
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
											invoke core_opt.find_prev_opt_sugar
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
																	addr.near @a1, core_opt.opt_a64_zext32_w_tbl
																	invoke a64_enc.lookup_tbl
																	if r0 ~= 0 then
																		a0 = st
																		invoke core_opt.mark_deleted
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
																						invoke core_opt.mark_deleted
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
																						invoke core_opt.mark_deleted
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
																		// Case 3: 3-op `add/sub/and/orr/eor/mul/lsl Xd, Xn, rhs` -> narrow to W
																		a0 = mem64[stack + frame.pmn]
																		addr.near @a1, core_opt.opt_a64_zext32_3op_tbl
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
											invoke core_opt.find_prev_opt_sugar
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
														else
															// `ldr|ldrb|ldrh t, [mem]; mov d, t` -> `ldr|ldrb|ldrh d, [mem]` (non-writeback, d not in mem? Actually ARMv8 allows Rd == Rn on non-writeback ldr!)
															a0 = mem64[stack + frame.pmn]
															addr.near @a1, core_opt.opt_a64_ld_only_tbl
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
																					invoke core_opt.mark_deleted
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
					invoke core_opt.a64_tbz_range_ok
					if r0 == 0 then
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
													invoke core_opt.mark_deleted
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
					invoke core_opt.grow_a64_insn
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
					invoke core_opt.mark_deleted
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
					invoke core_opt.find_prev_opt_sugar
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
							invoke core_opt.a64_mem_uses_reg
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
																	invoke core_opt.mark_deleted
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
																invoke core_opt.a64_mem_uses_reg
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
																	invoke core_opt.find_prev_opt_sugar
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
																invoke core_opt.mark_deleted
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
								invoke core_opt.mark_deleted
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
					invoke core_opt.grow_a64_insn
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
					invoke core_opt.mark_deleted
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
													invoke core_opt.find_prev_opt_sugar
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
																							invoke core_opt.mark_deleted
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
																addr.near @a1, core_opt.opt_a64_sh_tbl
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
																											invoke core_opt.grow_a64_insn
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
																											invoke core_opt.mark_deleted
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
				addr.near @a1, core_opt.opt_a64_un_tbl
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
					invoke core_opt.mark_deleted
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
											invoke core_opt.find_prev_opt_sugar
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
																				invoke core_opt.mark_deleted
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
			addr.near @a1, core_opt.opt_a64_3op_tbl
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
																					invoke core_opt.grow_a64_insn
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
															invoke core_opt.mark_deleted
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
																invoke core_opt.grow_a64_insn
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
											invoke core_opt.mark_deleted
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
								invoke core_opt.grow_a64_insn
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

			// Rule 7 (3-op): `lsl|lsr|asr d, s, #k` + `add|sub|and|orr|eor dst, lhs, rhs` -> shifted reg
			t0 = mem64[stack + frame.v0]
			t0 &= 2                                 // shifted_reg_ok
			if t0 == 0 then
				goto .nx
			end
			a0 = mem64[stack + frame.pmn]
			addr.near @a1, core_opt.opt_a64_sh_tbl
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
			invoke core_opt.grow_a64_insn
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
