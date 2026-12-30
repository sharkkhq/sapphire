// ============================================================================
// Basic-Block Constant/Copy Propagation, Zero-Store Rewriting, 4-Op Dest Folding,
// and Dead Pure-Def Elimination (--opt max, gated by OPTSKIP_CFG_FOLD)
// ============================================================================

contract _bb_is_a64_pure_mnem
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _bb_is_a64_fold4_mnem
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _bb_is_x64_pure_mnem
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract opt_max_bb_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _bb_is_a64_pure_mnem(arg0=mnem_cstr) -> ret0=1 iff pure non-flag-setting non-faulting A64 ALU/mov
_bb_is_a64_pure_mnem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s = a0
			addr.near @a1, _bb_s_mov
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_movz
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_movk
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_movn
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_add
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_sub
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_and
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_orr
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_eor
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_lsl
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_lsr
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_asr
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_mul
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_madd
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_msub
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_ubfx
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_neg
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_mvn
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_uxtb
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_uxth
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			r0 = 0
			goto .ret
			.yes:
			r0 = 1
			.ret:
		end
		ret
	end
_bb_s_mov:  byte "mov", 0
_bb_s_movz: byte "movz", 0
_bb_s_movk: byte "movk", 0
_bb_s_movn: byte "movn", 0
_bb_s_add:  byte "add", 0
_bb_s_sub:  byte "sub", 0
_bb_s_and:  byte "and", 0
_bb_s_orr:  byte "orr", 0
_bb_s_eor:  byte "eor", 0
_bb_s_lsl:  byte "lsl", 0
_bb_s_lsr:  byte "lsr", 0
_bb_s_asr:  byte "asr", 0
_bb_s_mul:  byte "mul", 0
_bb_s_madd: byte "madd", 0
_bb_s_msub: byte "msub", 0
_bb_s_ubfx: byte "ubfx", 0
_bb_s_neg:  byte "neg", 0
_bb_s_mvn:  byte "mvn", 0
_bb_s_uxtb: byte "uxtb", 0
_bb_s_uxth: byte "uxth", 0
_bb_s_str:  byte "str", 0
_bb_s_stp:  byte "stp", 0

align 4
// _bb_is_a64_fold4_mnem(arg0=mnem_cstr) -> ret0=1 iff 4-op A64 ALU/madd/msub safe for dst-folding
_bb_is_a64_fold4_mnem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s = a0
			addr.near @a1, _bb_s_add
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_sub
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_and
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_orr
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_eor
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_madd
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_s_msub
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			r0 = 0
			goto .ret
			.yes:
			r0 = 1
			.ret:
		end
		ret
	end

align 4
// _bb_is_x64_pure_mnem(arg0=mnem_cstr) -> ret0=1 iff pure non-faulting x64 reg-to-reg ALU/mov/lea
_bb_is_x64_pure_mnem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s = a0
			addr.near @a1, _bb_x_mov
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_x_lea
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_add
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_sub
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_and
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_or
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, _bb_x_xor
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_imul
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_movzx
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_movsx
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_movsxd
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_neg
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = s
			addr.near @a1, .x_not
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			r0 = 0
			goto .ret
			.yes:
			r0 = 1
			.ret:
		end
		ret
	end
.x_add:    byte "add", 0
.x_sub:    byte "sub", 0
.x_and:    byte "and", 0
.x_or:     byte "or", 0
.x_shl:    byte "shl", 0
.x_shr:    byte "shr", 0
.x_sar:    byte "sar", 0
.x_imul:   byte "imul", 0
.x_movzx:  byte "movzx", 0
.x_movsx:  byte "movsx", 0
.x_movsxd: byte "movsxd", 0
.x_neg:    byte "neg", 0
.x_not:    byte "not", 0
_bb_x_mov: byte "mov", 0
_bb_x_lea: byte "lea", 0
_bb_x_xor: byte "xor", 0

align 4
// opt_max_bb_pass(arg0=AdviseCtx*) -> ret0=changes
// Single linear O(N) pass over basic blocks using converged CFG liveness.
opt_max_bb_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, idx @ abi.s2, st @ abi.s3, chg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, is_a64: u64, cf_p: u64, ins: u64, cmask: u64, cvals: u64[32], copy_of: u8[32], wregs: u64, live_r: u64, live_f: u64, kflags: u64, reg_d: u64, reg_s: u64, imm_v: u64, prev_st: u64, prev_ins: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.slen] = t0
			t0 = mem64[state + sapphire.ST_ARCH]
			t1 = 0
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = 1
			end
			mem64[stack + frame.is_a64] = t1
			chg = 0
			t0 = 0
			mem64[stack + frame.cmask] = t0
			addr_stack @a0, frame.copy_of
			t0 = 0
			t1 = -1
			while t0 <u 32 do
				mem8[a0 + t0] = t1:32
				t0 += 1
			end

			idx = 0
			.lp:
			t0 = mem64[stack + frame.slen]
			if idx >=s t0 then
				goto .done
			end
			a0 = idx
			invoke core.stmt_ptr
			st = r0

			// Compute CfgNode*
			t0 = idx
			t1 = advise.CF_SIZE
			t0 *= t1
			t0 += cfg
			mem64[stack + frame.cf_p] = t0

			// Reset block state at incoming branches or labels
			t1 = mem64[t0 + advise.CF_INBR]
			if t1 ~= 0 then
				goto .reset_then_check
			end
			t1:32 = mem32[st + sapphire.SN_KIND]
			if t1 == sapphire.STMT_ANCHOR then
				goto .nx
			end
			if t1 ~= sapphire.STMT_INSN then
				goto .reset_nx
			end
			goto .after_inbr

			.reset_then_check:
			t0 = 0
			mem64[stack + frame.cmask] = t0
			addr_stack @a0, frame.copy_of
			t0 = 0
			t1 = -1
			while t0 <u 32 do
				mem8[a0 + t0] = t1:32
				t0 += 1
			end
			t1:32 = mem32[st + sapphire.SN_KIND]
			if t1 ~= sapphire.STMT_INSN then
				goto .nx
			end

			.after_inbr:
			a0 = st
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .reset_nx
			end

			t0 = mem64[stack + frame.cf_p]
			t1 = mem64[t0 + advise.CF_META]
			t1 &= advise.CFM_ESCAPES | advise.CFM_UNCOND | advise.CFM_COND | advise.CFM_CALL | advise.CFM_RET
			if t1 ~= 0 then
				goto .reset_nx
			end

			t1 = mem64[st + sapphire.SN_ARG1]
			if t1 == 0 then
				goto .reset_nx
			end
			mem64[stack + frame.ins] = t1

			// Snapshot CFG liveness & effects
			t1 = mem64[t0 + advise.CF_WREGS]
			mem64[stack + frame.wregs] = t1
			t1 = mem64[t0 + advise.CF_KFLAGS]
			mem64[stack + frame.kflags] = t1
			t1 = mem64[t0 + advise.CF_LIVE_R]
			t1 >>= 32
			mem64[stack + frame.live_r] = t1
			t1 = mem64[t0 + advise.CF_LIVE_F]
			t1 >>= 32
			mem64[stack + frame.live_f] = t1

			t0 = mem64[stack + frame.is_a64]
			if t0 ~= 0 then
				goto .a64_stmt
			end

			// ================================================================
			// x86-64 Basic-Block Rules
			// ================================================================
			// Rule BB1 (x64): Dead pure-def elimination
			t0 = mem64[stack + frame.wregs]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.live_r]
				t0 &= t1
				if t0 == 0 then
					t0 = mem64[stack + frame.kflags]
					t1 = mem64[stack + frame.live_f]
					t0 &= t1
					if t0 == 0 then
						t0 = mem64[stack + frame.ins]
						t1:32 = mem8[t0 + x86_enc.XI_NOPS]
						if t1 >=u 1 then
							a1 = t0
							a1 += x86_enc.XI_OPS
							t0:32 = mem8[a1 + x86_enc.XO_KIND]
							if t0 == x86_enc.XOP_REG then
								t0:32 = mem8[a1 + x86_enc.XO_RNUM]
								if t0 ~= 4 then
									// Forbid memory source unless mnem is lea
									a0 = mem64[stack + frame.ins]
									a0 = mem64[a0 + x86_enc.XI_MNEM]
									addr.near @a1, _bb_x_lea
									invoke sys.streq
									if r0 ~= 0 then
										a0 = st
										invoke core_opt.mark_deleted
										chg += 1
										goto .nx
									end
									// Check no memory operand in ops[1..nops-1]
									t0 = mem64[stack + frame.ins]
									a2:32 = mem8[t0 + x86_enc.XI_NOPS]
									a1 = 1
									while a1 <u a2 do
										t1 = a1
										t0 = x86_enc.XO_SIZE
										t1 *= t0
										t0 = mem64[stack + frame.ins]
										t1 += t0
										t1 += x86_enc.XI_OPS
										t0:32 = mem8[t1 + x86_enc.XO_KIND]
										if t0 == x86_enc.XOP_MEM then
											goto .x64_not_dead
										end
										a1 += 1
									end
									a0 = mem64[stack + frame.ins]
									a0 = mem64[a0 + x86_enc.XI_MNEM]
									invoke _bb_is_x64_pure_mnem
									if r0 ~= 0 then
										a0 = st
										invoke core_opt.mark_deleted
										chg += 1
										goto .nx
									end
								end
							end
						end
					end
				end
			end
			.x64_not_dead:

			// Rule BB3/BB4 (x64): Track/eliminate redundant `mov r64, imm`, `xor r32, r32`, `mov r64, r64`
			t0 = mem64[stack + frame.ins]
			t1:32 = mem8[t0 + x86_enc.XI_NOPS]
			if t1 == 2 then
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, _bb_x_mov
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.ins]
					a0 = t0
					a0 += x86_enc.XI_OPS
					a1 = a0
					a1 += x86_enc.XO_SIZE
					t0:32 = mem8[a0 + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						t0 = smem8[a0 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP64 then
							t0:32 = mem8[a0 + x86_enc.XO_RNUM]
							if t0 ~= 4 then
								mem64[stack + frame.reg_d] = t0
								t1:32 = mem8[a1 + x86_enc.XO_KIND]
								if t1 == x86_enc.XOP_IMM then
									a2 = mem64[a1 + x86_enc.XO_BASE_CLS]
									if a2 ~= 0 then
										t1:32 = mem32[a2 + sapphire.EX_KIND]
										if t1 == sapphire.EXPR_INT then
											t0 = mem64[a2 + sapphire.EX_HI]
											t1 = mem64[a2 + sapphire.EX_LO]
											if t0 == 0 then
												mem64[stack + frame.imm_v] = t1
												goto .handle_const_def
											else
												t0 += 1
												if t0 == 0 then
													if t1 <s 0 then
														mem64[stack + frame.imm_v] = t1
														goto .handle_const_def
													end
												end
											end
										end
									end
								elseif t1 == x86_enc.XOP_REG then
									t1 = smem8[a1 + x86_enc.XO_RCLS]
									if t1 == x86_enc.XR_GP64 then
										t1:32 = mem8[a1 + x86_enc.XO_RNUM]
										if t1 ~= 4 then
											mem64[stack + frame.reg_s] = t1
											goto .handle_copy_def
										end
									end
								end
							end
						end
					end
					goto .kill_wregs
				end

				t0 = mem64[stack + frame.ins]
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, _bb_x_xor
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.kflags]
					t1 = mem64[stack + frame.live_f]
					t0 &= t1
					if t0 == 0 then
						t0 = mem64[stack + frame.ins]
						a0 = t0
						a0 += x86_enc.XI_OPS
						a1 = a0
						a1 += x86_enc.XO_SIZE
						t0:32 = mem8[a0 + x86_enc.XO_KIND]
						t1:32 = mem8[a1 + x86_enc.XO_KIND]
						if t0 == x86_enc.XOP_REG then
							if t1 == x86_enc.XOP_REG then
								t0 = smem8[a0 + x86_enc.XO_RCLS]
								t1 = smem8[a1 + x86_enc.XO_RCLS]
								if t0 == x86_enc.XR_GP32 then
									if t1 == x86_enc.XR_GP32 then
										t0:32 = mem8[a0 + x86_enc.XO_RNUM]
										t1:32 = mem8[a1 + x86_enc.XO_RNUM]
										if t0 == t1 then
											if t0 ~= 4 then
												mem64[stack + frame.reg_d] = t0
												t1 = 0
												mem64[stack + frame.imm_v] = t1
												goto .handle_const_def
											end
										end
									end
								end
							end
						end
					end
				end
			end
			goto .kill_wregs

			// ================================================================
			// AArch64 Basic-Block Rules
			// ================================================================
			.a64_stmt:
			// Rule BB1 (A64): Dead pure-def elimination
			t0 = mem64[stack + frame.wregs]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.live_r]
				t0 &= t1
				if t0 == 0 then
					t0 = mem64[stack + frame.kflags]
					t1 = mem64[stack + frame.live_f]
					t0 &= t1
					if t0 == 0 then
						t0 = mem64[stack + frame.ins]
						t1 = mem64[t0 + a64_enc.AI_NOPS]
						if t1 >=u 1 then
							a1 = t0
							a1 += a64_enc.AI_OPS
							t0:32 = mem16[a1 + a64_enc.AO_KIND]
							if t0 == a64_enc.AOP_REG then
								t0 = mem64[a1 + a64_enc.AO_B]
								if t0 <u 31 then
									a0 = mem64[stack + frame.ins]
									a0 = mem64[a0 + a64_enc.AI_MNEM]
									invoke _bb_is_a64_pure_mnem
									if r0 ~= 0 then
										a0 = st
										invoke core_opt.mark_deleted
										chg += 1
										goto .nx
									end
								end
							end
						end
					end
				end
			end

			// Rule BB2 (A64): Non-adjacent zero-register rewriting on `str Xr, [mem]` / `stp Xr1, Xr2, [mem]`
			t0 = mem64[stack + frame.cmask]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.ins]
				t1 = mem64[t0 + a64_enc.AI_NOPS]
				if t1 == 2 then
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, _bb_s_str
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.ins]
						a0 = t0
						a0 += a64_enc.AI_OPS
						t1:32 = mem16[a0 + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							t1:32 = mem16[a0 + a64_enc.AO_A]
							if t1 == a64_enc.RCLS_X then
								a1 = mem64[a0 + a64_enc.AO_B]
								if a1 <u 31 then
									addr.near @t1, advise.d_bit32_tbl
									t1:32 = mem32[t1 + a1 * 4]
									t0 = mem64[stack + frame.cmask]
									t0 &= t1
									if t0 ~= 0 then
										addr_stack @t0, frame.cvals
										t0 = mem64[t0 + a1 * 8]
										if t0 == 0 then
											t1 = 31
											mem64[a0 + a64_enc.AO_B] = t1
											chg += 1
										end
									end
								end
							end
						end
						goto .kill_wregs
					end
				elseif t1 == 3 then
					a0 = mem64[t0 + a64_enc.AI_MNEM]
					addr.near @a1, _bb_s_stp
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.ins]
						a0 = t0
						a0 += a64_enc.AI_OPS
						t1:32 = mem16[a0 + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							t1:32 = mem16[a0 + a64_enc.AO_A]
							if t1 == a64_enc.RCLS_X then
								a1 = mem64[a0 + a64_enc.AO_B]
								if a1 <u 31 then
									addr.near @t1, advise.d_bit32_tbl
									t1:32 = mem32[t1 + a1 * 4]
									t0 = mem64[stack + frame.cmask]
									t0 &= t1
									if t0 ~= 0 then
										addr_stack @t0, frame.cvals
										t0 = mem64[t0 + a1 * 8]
										if t0 == 0 then
											t1 = 31
											mem64[a0 + a64_enc.AO_B] = t1
											chg += 1
										end
									end
								end
							end
						end
						t0 = mem64[stack + frame.ins]
						a0 = t0
						a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
						t1:32 = mem16[a0 + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							t1:32 = mem16[a0 + a64_enc.AO_A]
							if t1 == a64_enc.RCLS_X then
								a1 = mem64[a0 + a64_enc.AO_B]
								if a1 <u 31 then
									addr.near @t1, advise.d_bit32_tbl
									t1:32 = mem32[t1 + a1 * 4]
									t0 = mem64[stack + frame.cmask]
									t0 &= t1
									if t0 ~= 0 then
										addr_stack @t0, frame.cvals
										t0 = mem64[t0 + a1 * 8]
										if t0 == 0 then
											t1 = 31
											mem64[a0 + a64_enc.AO_B] = t1
											chg += 1
										end
									end
								end
							end
						end
						goto .kill_wregs
					end
				end
			end

			// Rule BB3/BB4/BB5 (A64): `mov Xd, #imm` and `mov Xd, Xs`
			t0 = mem64[stack + frame.ins]
			t1 = mem64[t0 + a64_enc.AI_NOPS]
			if t1 == 2 then
				a0 = mem64[t0 + a64_enc.AI_MNEM]
				addr.near @a1, _bb_s_mov
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.ins]
					a0 = t0
					a0 += a64_enc.AI_OPS
					a1 = a0
					a1 += a64_enc.AO_SIZE
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0:32 = mem16[a0 + a64_enc.AO_A]
						if t0 == a64_enc.RCLS_X then
							t0 = mem64[a0 + a64_enc.AO_B]
							if t0 <u 31 then
								mem64[stack + frame.reg_d] = t0
								t1:32 = mem16[a1 + a64_enc.AO_KIND]
								if t1 == a64_enc.AOP_IMM then
									a2 = mem64[a1 + a64_enc.AO_E]
									if a2 ~= 0 then
										t1:32 = mem32[a2 + sapphire.EX_KIND]
										if t1 == sapphire.EXPR_INT then
											t0 = mem64[a2 + sapphire.EX_HI]
											t1 = mem64[a2 + sapphire.EX_LO]
											if t0 == 0 then
												mem64[stack + frame.imm_v] = t1
												goto .handle_const_def
											else
												t0 += 1
												if t0 == 0 then
													if t1 <s 0 then
														mem64[stack + frame.imm_v] = t1
														goto .handle_const_def
													end
												end
											end
										end
									end
								elseif t1 == a64_enc.AOP_REG then
									t1:32 = mem16[a1 + a64_enc.AO_A]
									if t1 == a64_enc.RCLS_X then
										t1 = mem64[a1 + a64_enc.AO_B]
										if t1 <u 31 then
											mem64[stack + frame.reg_s] = t1
											// Rule BB5: `<4-op ALU/madd/msub> Xt, ...; mov Xd, Xt` (Xt dead) -> `<4-op> Xd, ...`
											t0 = mem64[stack + frame.reg_d]
											if t0 ~= t1 then
												addr.near @a2, advise.d_bit32_tbl
												a2:32 = mem32[a2 + t1 * 4]
												t0 = mem64[stack + frame.live_r]
												t0 &= a2
												if t0 == 0 then
													a0 = ctx
													a1 = idx
													invoke core_opt.find_prev_opt_sugar
													if r0 >=s 0 then
														mem64[stack + frame.prev_st] = r1
														t0 = mem64[r1 + sapphire.SN_ARG1]
														if t0 ~= 0 then
															mem64[stack + frame.prev_ins] = t0
															t1 = mem64[t0 + a64_enc.AI_NOPS]
															if t1 == 4 then
																// Check prev has CF_KFLAGS == 0 and prev.o0 == RCLS_X reg_s
																a2 = r0
																t1 = advise.CF_SIZE
																a2 *= t1
																a2 += cfg
																t1 = mem64[a2 + advise.CF_KFLAGS]
																if t1 == 0 then
																	a0 = mem64[t0 + a64_enc.AI_MNEM]
																	invoke _bb_is_a64_fold4_mnem
																	if r0 ~= 0 then
																		t0 = mem64[stack + frame.prev_ins]
																		t0 += a64_enc.AI_OPS
																		t1:32 = mem16[t0 + a64_enc.AO_KIND]
																		if t1 == a64_enc.AOP_REG then
																			t1:32 = mem16[t0 + a64_enc.AO_A]
																			if t1 == a64_enc.RCLS_X then
																				t1 = mem64[t0 + a64_enc.AO_B]
																				a2 = mem64[stack + frame.reg_s]
																				if t1 == a2 then
																					a2 = mem64[stack + frame.reg_d]
																					mem64[t0 + a64_enc.AO_B] = a2
																					a0 = st
																					invoke core_opt.mark_deleted
																					chg += 1
																					goto .kill_wregs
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
											goto .handle_copy_def
										end
									end
								end
							end
						end
					end
				end
			end
			goto .kill_wregs

			// ================================================================
			// Shared Constant & Copy State Handlers
			// ================================================================
			.handle_const_def:
			a0 = mem64[stack + frame.reg_d]
			addr.near @t1, advise.d_bit32_tbl
			t1:32 = mem32[t1 + a0 * 4]
			t0 = mem64[stack + frame.cmask]
			t0 &= t1
			if t0 ~= 0 then
				addr_stack @t0, frame.cvals
				t0 = mem64[t0 + a0 * 8]
				a1 = mem64[stack + frame.imm_v]
				if t0 == a1 then
					a0 = st
					invoke core_opt.mark_deleted
					chg += 1
					goto .nx
				end
			end
			// Record const_val[d] = imm_v and invalidate copies referencing d
			t0 = mem64[stack + frame.cmask]
			t0 |= t1
			mem64[stack + frame.cmask] = t0
			addr_stack @t0, frame.cvals
			a1 = mem64[stack + frame.imm_v]
			mem64[t0 + a0 * 8] = a1
			addr_stack @a1, frame.copy_of
			t1 = -1
			mem8[a1 + a0] = t1:32
			t0 = 0
			while t0 <u 32 do
				a2 = smem8[a1 + t0]
				if a2 == a0 then
					mem8[a1 + t0] = t1:32
				end
				t0 += 1
			end
			goto .nx

			.handle_copy_def:
			a0 = mem64[stack + frame.reg_d]
			a1 = mem64[stack + frame.reg_s]
			if a0 == a1 then
				a0 = st
				invoke core_opt.mark_deleted
				chg += 1
				goto .nx
			end
			addr_stack @a2, frame.copy_of
			t0 = smem8[a2 + a0]
			if t0 == a1 then
				a0 = st
				invoke core_opt.mark_deleted
				chg += 1
				goto .nx
			end
			t0 = smem8[a2 + a1]
			if t0 == a0 then
				a0 = st
				invoke core_opt.mark_deleted
				chg += 1
				goto .nx
			end
			// Also check if both d and s hold the same known constant
			addr.near @t0, advise.d_bit32_tbl
			t1:32 = mem32[t0 + a0 * 4]
			t0:32 = mem32[t0 + a1 * 4]
			t1 |= t0
			t0 = mem64[stack + frame.cmask]
			t0 &= t1
			if t0 == t1 then
				addr_stack @t0, frame.cvals
				t1 = mem64[t0 + a0 * 8]
				t0 = mem64[t0 + a1 * 8]
				if t1 == t0 then
					a0 = st
					invoke core_opt.mark_deleted
					chg += 1
					goto .nx
				end
			end
			// Update copy_of[d] = s, invalidate copies of d, propagate const if s is known
			t0 = 0
			while t0 <u 32 do
				a2 = mem64[stack + frame.reg_d]
				addr_stack @a1, frame.copy_of
				t1 = smem8[a1 + t0]
				if t1 == a2 then
					t1 = -1
					mem8[a1 + t0] = t1:32
				end
				t0 += 1
			end
			a0 = mem64[stack + frame.reg_d]
			a1 = mem64[stack + frame.reg_s]
			addr_stack @a2, frame.copy_of
			mem8[a2 + a0] = a1:32

			addr.near @t0, advise.d_bit32_tbl
			t1:32 = mem32[t0 + a1 * 4]
			a2 = mem64[stack + frame.cmask]
			a2 &= t1
			if a2 ~= 0 then
				t1:32 = mem32[t0 + a0 * 4]
				a2 = mem64[stack + frame.cmask]
				a2 |= t1
				mem64[stack + frame.cmask] = a2
				addr_stack @t0, frame.cvals
				t1 = mem64[t0 + a1 * 8]
				mem64[t0 + a0 * 8] = t1
			else
				t1:32 = mem32[t0 + a0 * 4]
				t1 = ~t1
				a2 = mem64[stack + frame.cmask]
				a2 &= t1
				mem64[stack + frame.cmask] = a2
			end
			goto .nx

			.kill_wregs:
			a0 = mem64[stack + frame.wregs]
			if a0 ~= 0 then
				t0 = a0
				t0 = ~t0
				t1 = mem64[stack + frame.cmask]
				t1 &= t0
				mem64[stack + frame.cmask] = t1
				t0 = 0
				while t0 <u 32 do
					addr.near @a2, advise.d_bit32_tbl
					t1:32 = mem32[a2 + t0 * 4]
					a0 = mem64[stack + frame.wregs]
					t1 &= a0
					addr_stack @a1, frame.copy_of
					if t1 ~= 0 then
						t1 = -1
						mem8[a1 + t0] = t1:32
					else
						t1 = smem8[a1 + t0]
						if t1 >=s 0 then
							t1:32 = mem32[a2 + t1 * 4]
							t1 &= a0
							if t1 ~= 0 then
								t1 = -1
								mem8[a1 + t0] = t1:32
							end
						end
					end
					t0 += 1
				end
			end
			goto .nx

			.reset_nx:
			t0 = 0
			mem64[stack + frame.cmask] = t0
			addr_stack @a0, frame.copy_of
			t0 = 0
			t1 = -1
			while t0 <u 32 do
				mem8[a0 + t0] = t1:32
				t0 += 1
			end

			.nx:
			idx += 1
			goto .lp

			.done:
			r0 = chg
		end
		ret
	end
