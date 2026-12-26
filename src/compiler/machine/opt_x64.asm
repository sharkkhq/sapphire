// ============================================================================
// x86-64 Proven Peephole Pass
// ============================================================================

contract opt_x64_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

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
							invoke core_opt.is_branch_to_next
							if r0 ~= 0 then
								a0 = st
								invoke core_opt.mark_deleted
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
									invoke core_opt.mark_deleted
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
																	addr.near @a1, core_opt.opt_x64_zext32_32b_tbl
																	invoke a64_enc.lookup_tbl
																	if r0 ~= 0 then
																		a0 = st
																		invoke core_opt.mark_deleted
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
																				invoke core_opt.mark_deleted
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
																				invoke core_opt.mark_deleted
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
																					invoke core_opt.mark_deleted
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
																	// Case C: 64-bit ALU/imul/shl(<32) + `mov d32, d32` (when RFLAGS dead) -> 32-bit op
																	t0 = mem64[stack + frame.live_f]
																	if t0 == 0 then
																		a0 = mem64[stack + frame.pmn]
																		addr.near @a1, core_opt.opt_x64_zext32_alu_tbl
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
																								invoke core_opt.mark_deleted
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
																						invoke core_opt.mark_deleted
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
																						invoke core_opt.mark_deleted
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
																							invoke core_opt.imm_fits_store_sz
																							if r0 ~= 0 then
																								t0 = mem64[stack + frame.prev_ins]
																								t0 += x86_enc.XI_OPS
																								t1 = x86_enc.XR_GP32
																								mem8[t0 + x86_enc.XO_RCLS] = t1:32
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
						invoke core_opt.imm_fits_store_sz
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
						invoke core_opt.mark_deleted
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
						invoke core_opt.mark_deleted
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
						invoke core_opt.mark_deleted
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
					addr.near @a1, core_opt.opt_s_shl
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
				invoke core_opt.mark_deleted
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
				invoke core_opt.mark_deleted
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
