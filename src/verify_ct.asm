// Sapphire Formal Verification — Machine-Code Constant-Time Non-Interference Verifier (`--check-ct`)
// Operates directly on decoded x86-64 (`XInsn`) and AArch64 (`AInsn`) instructions over the routine CFG.
// Monotone fixed-point taint analysis (guaranteed finite termination on arbitrary loops, zero unrolling).
// Fail-closed on secret-dependent branches, memory addresses, divisions, indirect control flow,
// unverified calls with secret arguments, and unmodeled instructions.

CT_OK       = 0
CT_VIOLATED = 1
CT_UNPROVEN = 2

struct CtState
	gp_taint:         u64     // bit r = GP register r holds secret-dependent value
	ptr_secret:       u64     // bit r = GP register r holds a pointer derived from secret_mem
	stack_taint:      u64[4]  // 256 slots (eff_off in [-2048, 0), or mod-64 in [0] fallback)
	stack_ptr_secret: u64[4]  // 256 slots for spilled secret_mem ptrs
	ptr_stack:        u64     // bit r = GP register r holds a pointer derived from sp/rsp
	sp_off:           i64     // tracked stack offset relative to routine entry
	reg_sp_valid:     u64     // bit r = GP register r holds exact (entry_sp + reg_sp_off[r])
	reg_sp_off:       i16[32] // exact stack offset relative to entry_sp for GP reg r
	flags_taint:      u8      // 1 = CPU condition flags are secret-dependent
	mem_tainted:      u8      // 1 = secret value stored to non-stack memory (conservative soundness)
	mem_has_ptr_secret: u8    // 1 = secret_mem pointer stored to non-stack memory (conservative soundness)
	visited:          u8      // 1 = CFG node reached at least once
	stack_aliased:    u8      // 1 = stack access outside [-2048, 0) or sp_off diverged (disable strong update)
	pad:              u8[3]
end
assert CtState.SIZE == 176

// ============================================================================
// Contracts (100% dual-ABI verified on sysv_x64, aapcs64, darwin_a64)
// ============================================================================

contract _ct_bit_mask
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _ct_bit_test
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _ct_stack_get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end
contract _ct_stack_set
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

contract _ct_parse_reg_list
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _ct_gather_secrets
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _ct_eval_disp
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _ct_join_state
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _ct_handle_direct_call
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _ct_x86_check_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _ct_x86_read_op
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _ct_x86_write_op
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _ct_step_x86
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract _ct_a64_read_reg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _ct_a64_write_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _ct_a64_check_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _ct_step_a64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract verify_ct_routine
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// ============================================================================
// Bitmask Helpers (6-ABI portable)
// ============================================================================

align 4
// _ct_bit_mask(arg0=bit_idx) -> ret0 = 1 << (bit_idx & 63)
_ct_bit_mask:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		if_arch aarch64
			mov @t0, #1
			lsl @r0, @t0, @a0
		elseif_arch x86
			mov rcx, @a0
			mov rax, 1
			shl rax, cl
		end
		ret
	end

align 4
// _ct_bit_test(arg0=mask, arg1=bit_idx) -> ret0 = (mask >> (bit_idx & 63)) & 1
_ct_bit_test:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if_arch aarch64
			lsr @r0, @a0, @a1
			and @r0, @r0, #1
		elseif_arch x86
			mov rax, @a0
			mov rcx, @a1
			shr rax, cl
			and rax, 1
		end
		ret
	end

// ============================================================================
// Helper: Parse comma/space-separated register list for // prove: secret[_mem]
// ============================================================================

align 4
// _ct_parse_reg_list(arg0=cstr, arg1=u64* out_mask) -> ret0=1(ok)/0(err)
_ct_parse_reg_list:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cur @ abi.s0, outp @ abi.s1, tok @ abi.s2, tlen @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tbuf: u8[64]), align 16
			cur = a0
			outp = a1
			cnt = 0

			.prl_lp:
			// Skip whitespace and commas
			.prl_skip:
			t0:32 = mem8[cur]
			if t0:32 == ' ' then
				cur += 1
				goto .prl_skip
			elseif t0:32 == 9 then
				cur += 1
				goto .prl_skip
			elseif t0:32 == ',' then
				cur += 1
				goto .prl_skip
			elseif t0:32 == 13 then
				cur += 1
				goto .prl_skip
			end
			if t0:32 == 0 then
				if cnt == 0 then
					r0 = 0
				else
					r0 = 1
				end
				goto .prl_ret
			end

			// Collect identifier token (alnum, '_', '.')
			addr_stack @tok, frame.tbuf
			tlen = 0
			while tlen <u 63 do
				t0:32 = mem8[cur]
				if t0:32 == 0 then
					break
				end
				if t0:32 == ' ' then
					break
				end
				if t0:32 == 9 then
					break
				end
				if t0:32 == ',' then
					break
				end
				if t0:32 == 13 then
					break
				end
				mem8[tok + tlen] = t0
				cur += 1
				tlen += 1
			end
			t0 = 0
			mem8[tok + tlen] = t0
			if tlen == 0 then
				r0 = 0
				goto .prl_ret
			end

			// Check for `abi.<role>`
			if tlen >u 4 then
				t0:32 = mem8[tok]
				if t0:32 == 'a' then
					t0:32 = mem8[tok + 1]
					if t0:32 == 'b' then
						t0:32 = mem8[tok + 2]
						if t0:32 == 'i' then
							t0:32 = mem8[tok + 3]
							if t0:32 == '.' then
								a0 = tok
								a0 += 4
								invoke core_abi.abi_resolve_role
								if r0 ~= 1 then
									r0 = 0
									goto .prl_ret
								end
								a0 := a1
								invoke _ct_bit_mask
								t1 = mem64[outp]
								t1 |= r0
								mem64[outp] = t1
								cnt += 1
								goto .prl_lp
							end
						end
					end
				end
			end

			// Otherwise physical GP register via core_abi.parse_contract_reg_num
			a0 = tok
			invoke core_abi.parse_contract_reg_num
			if r0 == 0 then
				r0 = 0
				goto .prl_ret
			end
			if a2 ~= 0 then
				// Must be GP register (not vector/flags)
				r0 = 0
				goto .prl_ret
			end
			a0 := a1
			invoke _ct_bit_mask
			t1 = mem64[outp]
			t1 |= r0
			mem64[outp] = t1
			cnt += 1
			goto .prl_lp

			.prl_ret:
		end
		ret
	end

align 4
// _ct_gather_secrets(arg0=ProveCtx*, arg1=u64* sec_gp, arg2=u64* sec_mem) -> ret0=1(ok)/0(err)
_ct_gather_secrets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, sgp @ abi.s1, smem @ abi.s2, ai @ abi.s3, an @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r_file: u64, min_ln: u64, max_ln: u64, ct_file: u64, ct_ln: u64, ni: u64, st_ln: u64, found_any: u64, matched: u64, si: u64), align 16
			pctx = a0
			sgp = a1
			smem = a2
			t0 = 0
			mem64[sgp] = t0
			mem64[smem] = t0
			mem64[stack + frame.found_any] = t0

			a0 = mem64[pctx + verify.ProveCtx.cd]
			t0 = mem64[a0 + sapphire.CT_FILE]
			mem64[stack + frame.ct_file] = t0
			t0 = mem64[a0 + sapphire.CT_LINE]
			mem64[stack + frame.ct_ln] = t0

			// Compute routine file & [min_ln, max_ln] from reachable CFG nodes
			t0 = mem64[pctx + verify.ProveCtx.node_len]
			if t0 == 0 then
				r0 = 1
				goto .gs_ret
			end
			a0 = mem64[pctx + verify.ProveCtx.nodes]
			a0 = mem64[a0 + verify.CfgNode.stmt_idx]
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_FILE]
			mem64[stack + frame.r_file] = t0
			t0 = mem64[r0 + sapphire.SN_LINE]
			mem64[stack + frame.min_ln] = t0
			mem64[stack + frame.max_ln] = t0

			t0 = 1
			mem64[stack + frame.ni] = t0
			.gs_span_lp:
			t0 = mem64[stack + frame.ni]
			t1 = mem64[pctx + verify.ProveCtx.node_len]
			if t0 >=u t1 then
				goto .gs_span_dn
			end
			a0 = verify.CfgNode.SIZE
			a0 *= t0
			a1 = mem64[pctx + verify.ProveCtx.nodes]
			a0 += a1
			a0 = mem64[a0 + verify.CfgNode.stmt_idx]
			invoke core.stmt_ptr
			t1 = mem64[r0 + sapphire.SN_LINE]
			mem64[stack + frame.st_ln] = t1
			a0 = mem64[r0 + sapphire.SN_FILE]
			a1 = mem64[stack + frame.r_file]
			invoke sys.streq
			if r0 ~= 0 then
				t1 = mem64[stack + frame.st_ln]
				t0 = mem64[stack + frame.min_ln]
				if t1 <u t0 then
					mem64[stack + frame.min_ln] = t1
				end
				t0 = mem64[stack + frame.max_ln]
				if t1 >u t0 then
					mem64[stack + frame.max_ln] = t1
				end
			end
			t0 = mem64[stack + frame.ni]
			t0 += 1
			mem64[stack + frame.ni] = t0
			goto .gs_span_lp
			.gs_span_dn:

			// Scan ST_PROVE_ANNOTS for PA_SECRET and PA_SECRET_MEM belonging to this routine
			ai = 0
			.gs_an_lp:
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			if ai >=u t0 then
				goto .gs_an_dn
			end
			an = sapphire.PAN_SIZE
			an *= ai
			t0 = mem64[state + sapphire.ST_PROVE_ANNOTS]
			an += t0
			t0 = mem64[an + sapphire.PAN_KIND]
			if t0 ~= sapphire.PA_SECRET then
				if t0 ~= sapphire.PA_SECRET_MEM then
					ai += 1
					goto .gs_an_lp
				end
			end

			t0 = 0
			mem64[stack + frame.matched] = t0

			// Anchor 1: within routine body [min_ln, max_ln] or above min_ln with no intervening stmt or other contract
			a0 = mem64[an + sapphire.PAN_FILE]
			a1 = mem64[stack + frame.r_file]
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[an + sapphire.PAN_LINE]
				t1 = mem64[stack + frame.min_ln]
				a2 = mem64[stack + frame.max_ln]
				if t0 >=u t1 then
					if t0 <=u a2 then
						t0 = 1
						mem64[stack + frame.matched] = t0
					end
				else
					// t0 < min_ln: match if no STMT_INSN/STMT_LABEL and no other contract in (t0, min_ln)
					t0 = 1
					mem64[stack + frame.matched] = t0
					t1 = 0
					mem64[stack + frame.si] = t1
					.gs_chk_st1:
					t1 = mem64[stack + frame.si]
					a2 = mem64[state + sapphire.ST_STMT_LEN]
					if t1 >=u a2 then
						goto .gs_chk_st1_dn
					end
					a0 = t1
					invoke core.stmt_ptr
					t0:32 = mem32[r0 + sapphire.SN_KIND]
					if t0 == sapphire.STMT_INSN then
						goto .gs_chk_st1_f
					elseif t0 == sapphire.STMT_LABEL then
						goto .gs_chk_st1_f
					end
					goto .gs_chk_st1_nx
					.gs_chk_st1_f:
					t0 = mem64[r0 + sapphire.SN_LINE]
					t1 = mem64[an + sapphire.PAN_LINE]
					if t0 >u t1 then
						a2 = mem64[stack + frame.min_ln]
						if t0 <u a2 then
							a0 = mem64[r0 + sapphire.SN_FILE]
							a1 = mem64[stack + frame.r_file]
							invoke sys.streq
							if r0 ~= 0 then
								t0 = 0
								mem64[stack + frame.matched] = t0
								goto .gs_chk_st1_dn
							end
						end
					end
					.gs_chk_st1_nx:
					t1 = mem64[stack + frame.si]
					t1 += 1
					mem64[stack + frame.si] = t1
					goto .gs_chk_st1
					.gs_chk_st1_dn:
					// Also ensure no OTHER contract header lies in (an.line, min_ln)
					t0 = mem64[stack + frame.matched]
					if t0 ~= 0 then
						t1 = 0
						mem64[stack + frame.si] = t1
						.gs_chk_ct1:
						t1 = mem64[stack + frame.si]
						a2 = mem64[state + sapphire.ST_CONTRACT_LEN]
						if t1 >=u a2 then
							goto .gs_chk_ct1_dn
						end
						a3 = sapphire.CT_SIZE
						a3 *= t1
						a0 = mem64[state + sapphire.ST_CONTRACTS]
						a3 += a0
						a0 = mem64[pctx + verify.ProveCtx.cd]
						if a3 == a0 then
							goto .gs_chk_ct1_nx
						end
						t0 = mem64[a3 + sapphire.CT_LINE]
						a2 = mem64[an + sapphire.PAN_LINE]
						if t0 >u a2 then
							a2 = mem64[stack + frame.min_ln]
							if t0 <u a2 then
								a0 = mem64[a3 + sapphire.CT_FILE]
								a1 = mem64[stack + frame.r_file]
								invoke sys.streq
								if r0 ~= 0 then
									t0 = 0
									mem64[stack + frame.matched] = t0
									goto .gs_chk_ct1_dn
								end
							end
						end
						.gs_chk_ct1_nx:
						t1 = mem64[stack + frame.si]
						t1 += 1
						mem64[stack + frame.si] = t1
						goto .gs_chk_ct1
						.gs_chk_ct1_dn:
					end
				end
			end

			// Anchor 2: attached to contract header (above or inside contract ... end, no line-count cap)
			t0 = mem64[stack + frame.matched]
			if t0 == 0 then
				a0 = mem64[an + sapphire.PAN_FILE]
				a1 = mem64[stack + frame.ct_file]
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[an + sapphire.PAN_LINE]
					t1 = mem64[stack + frame.ct_ln]
					if t0 <=u t1 then
						a3 = t1
						a3 -= t0
						if a3 <=u 8 then
							t0 = 1
							mem64[stack + frame.matched] = t0
							// Ensure no other contract has ct_line in [an.line, ct_ln)
							t1 = 0
							mem64[stack + frame.si] = t1
							.gs_chk_ct:
							t1 = mem64[stack + frame.si]
							a2 = mem64[state + sapphire.ST_CONTRACT_LEN]
							if t1 >=u a2 then
								goto .gs_chk_ct_dn
							end
							a3 = sapphire.CT_SIZE
							a3 *= t1
							a0 = mem64[state + sapphire.ST_CONTRACTS]
							a3 += a0
							t0 = mem64[a3 + sapphire.CT_LINE]
							a2 = mem64[an + sapphire.PAN_LINE]
							if t0 >=u a2 then
								a2 = mem64[stack + frame.ct_ln]
								if t0 <u a2 then
									a0 = mem64[a3 + sapphire.CT_FILE]
									a1 = mem64[stack + frame.ct_file]
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.matched] = t0
										goto .gs_chk_ct_dn
									end
								end
							end
							t1 = mem64[stack + frame.si]
							t1 += 1
							mem64[stack + frame.si] = t1
							goto .gs_chk_ct
							.gs_chk_ct_dn:
							// Also ensure no STMT_INSN/STMT_LABEL in (an.line, ct_ln)
							t0 = mem64[stack + frame.matched]
							if t0 ~= 0 then
								t1 = 0
								mem64[stack + frame.si] = t1
								.gs_chk_st_a2:
								t1 = mem64[stack + frame.si]
								a2 = mem64[state + sapphire.ST_STMT_LEN]
								if t1 >=u a2 then
									goto .gs_chk_st_a2_dn
								end
								a0 = t1
								invoke core.stmt_ptr
								t0:32 = mem32[r0 + sapphire.SN_KIND]
								if t0 ~= sapphire.STMT_INSN then
									if t0 ~= sapphire.STMT_LABEL then
										goto .gs_chk_st_a2_nx
									end
								end
								t0 = mem64[r0 + sapphire.SN_LINE]
								a2 = mem64[an + sapphire.PAN_LINE]
								if t0 >u a2 then
									a2 = mem64[stack + frame.ct_ln]
									if t0 <u a2 then
										a0 = mem64[r0 + sapphire.SN_FILE]
										a1 = mem64[stack + frame.ct_file]
										invoke sys.streq
										if r0 ~= 0 then
											t0 = 0
											mem64[stack + frame.matched] = t0
											goto .gs_chk_st_a2_dn
										end
									end
								end
								.gs_chk_st_a2_nx:
								t1 = mem64[stack + frame.si]
								t1 += 1
								mem64[stack + frame.si] = t1
								goto .gs_chk_st_a2
								.gs_chk_st_a2_dn:
							end
						end
					elseif t0 >u t1 then
						// Anchor 2b: anywhere between contract header and next contract or stmt (no line cap)
						t0 = 1
						mem64[stack + frame.matched] = t0
						// Ensure no other contract in (ct_ln, an.line + 4] (so annotations above the next contract aren't stolen)
						t1 = 0
						mem64[stack + frame.si] = t1
						.gs_chk_ct2:
						t1 = mem64[stack + frame.si]
						a2 = mem64[state + sapphire.ST_CONTRACT_LEN]
						if t1 >=u a2 then
							goto .gs_chk_ct2_dn
						end
						a3 = sapphire.CT_SIZE
						a3 *= t1
						a0 = mem64[state + sapphire.ST_CONTRACTS]
						a3 += a0
						t0 = mem64[a3 + sapphire.CT_LINE]
						a2 = mem64[stack + frame.ct_ln]
						if t0 >u a2 then
							a2 = mem64[an + sapphire.PAN_LINE]
							a2 += 4
							if t0 <=u a2 then
								a0 = mem64[a3 + sapphire.CT_FILE]
								a1 = mem64[stack + frame.ct_file]
								invoke sys.streq
								if r0 ~= 0 then
									t0 = 0
									mem64[stack + frame.matched] = t0
									goto .gs_chk_ct2_dn
								end
							end
						end
						t1 = mem64[stack + frame.si]
						t1 += 1
						mem64[stack + frame.si] = t1
						goto .gs_chk_ct2
						.gs_chk_ct2_dn:
						// Ensure no STMT_LABEL/STMT_INSN between ct_ln and an.line + 2
						t0 = mem64[stack + frame.matched]
						if t0 ~= 0 then
							t1 = 0
							mem64[stack + frame.si] = t1
							.gs_chk_st2:
							t1 = mem64[stack + frame.si]
							a2 = mem64[state + sapphire.ST_STMT_LEN]
							if t1 >=u a2 then
								goto .gs_chk_st2_dn
							end
							a0 = t1
							invoke core.stmt_ptr
							t0:32 = mem32[r0 + sapphire.SN_KIND]
							if t0 ~= sapphire.STMT_INSN then
								if t0 ~= sapphire.STMT_LABEL then
									goto .gs_chk_st2_nx
								end
							end
							t0 = mem64[r0 + sapphire.SN_LINE]
							a2 = mem64[stack + frame.ct_ln]
							if t0 >u a2 then
								a2 = mem64[an + sapphire.PAN_LINE]
								if t0 <u a2 then
									a0 = mem64[r0 + sapphire.SN_FILE]
									a1 = mem64[stack + frame.ct_file]
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 0
										mem64[stack + frame.matched] = t0
										goto .gs_chk_st2_dn
									end
								end
							end
							.gs_chk_st2_nx:
							t1 = mem64[stack + frame.si]
							t1 += 1
							mem64[stack + frame.si] = t1
							goto .gs_chk_st2
							.gs_chk_st2_dn:
						end
					end
				end
			end

			t0 = mem64[stack + frame.matched]
			if t0 ~= 0 then
				t1 = 1
				mem64[stack + frame.found_any] = t1
				t0 = mem64[an + sapphire.PAN_KIND]
				a0 = mem64[an + sapphire.PAN_TEXT]
				if t0 == sapphire.PA_SECRET then
					a1 = sgp
				else
					a1 = smem
				end
				invoke _ct_parse_reg_list
				if r0 == 0 then
					addr.near @t0, m_ct_badreg
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[an + sapphire.PAN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = 0
					goto .gs_ret
				end
			end

			ai += 1
			goto .gs_an_lp
			.gs_an_dn:

			// Default: if no explicit // prove: secret or secret_mem annotation, treat all declared contract GP inputs as secret!
			t0 = mem64[stack + frame.found_any]
			if t0 == 0 then
				a0 = mem64[pctx + verify.ProveCtx.sp_reg]
				invoke _ct_bit_mask
				t1 = r0
				t1 = ~t1
				a0 = mem64[pctx + verify.ProveCtx.cd]
				t0 = mem64[a0 + sapphire.CT_IN_MASK]
				t0 &= t1
				mem64[sgp] = t0
			end
			r0 = 1
			.gs_ret:
		end
		ret
	end

align 4
// _ct_eval_disp(arg0=Stmt*, arg1=Expr*) -> ret0=val, ret1=ok(1/0)
_ct_eval_disp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let st @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a1 == 0 then
				r0 = 0
				r1 = 1
				goto .ed_ret
			end
			st = a0
			a0 = a1
			a1 = mem64[st + sapphire.SN_MOD]
			a2 = mem64[st + sapphire.SN_SCOPE]
			invoke core.eval_layout_int
			r1 := a2
			.ed_ret:
		end
		ret
	end

align 4
// _ct_stack_get(arg0=CtState*, arg1=eff_off) -> ret0=vt(0/1), ret1=pt(0/1)
_ct_stack_get:
	do
		let ct @ abi.arg0, eff @ abi.arg1, msk @ abi.arg2, tmp @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		t0 = eff
		t0 += 2048
		if t0 <u 2048 then
			t0 >>= 3
			t1 = t0
			t1 >>= 6
			t1 <<= 3
			t0 &= 63
			msk = 1
			msk <<= t0
			t0 = ct
			t0 += t1
			t1 = mem64[t0 + CtState.stack_taint]
			tmp = mem64[t0 + CtState.stack_ptr_secret]
		else
			t0 = eff
			t0 >>= 3
			t0 &= 63
			msk = 1
			msk <<= t0
			t1 = mem64[ct + CtState.stack_taint]
			tmp = mem64[ct + CtState.stack_ptr_secret]
		end
		t1 &= msk
		if t1 ~= 0 then
			t1 = 1
		end
		tmp &= msk
		if tmp ~= 0 then
			tmp = 1
		end
		r0 := t1
		r1 := tmp
		ret
	end

align 4
// _ct_stack_set(arg0=CtState*, arg1=eff_off, arg2=vt, arg3=pt, arg4=full_qword)
// Sound strong update on 64-bit aligned direct stack stores in [-2048, 0) when !stack_aliased.
_ct_stack_set:
	do
		let ct @ abi.arg0, eff @ abi.arg1, vt @ abi.arg2, pt @ abi.arg3, fq @ abi.arg4
		let msk @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		t1:32 = mem8[ct + CtState.stack_aliased]
		if t1:32 ~= 0 then
			.taint_all:
			t1 = -1
			if vt ~= 0 then
				mem64[ct + CtState.stack_taint + 0] = t1
				mem64[ct + CtState.stack_taint + 8] = t1
				mem64[ct + CtState.stack_taint + 16] = t1
				mem64[ct + CtState.stack_taint + 24] = t1
			end
			t0 = pt
			t0 &= 1
			if t0 ~= 0 then
				mem64[ct + CtState.stack_ptr_secret + 0] = t1
				mem64[ct + CtState.stack_ptr_secret + 8] = t1
				mem64[ct + CtState.stack_ptr_secret + 16] = t1
				mem64[ct + CtState.stack_ptr_secret + 24] = t1
			end
			ret
		end
		t0 = eff
		t0 += 2048
		if t0 <u 2048 then
			eff := t0
			t1 = eff
			t1 &= 7
			if t1 ~= 0 then
				fq = 0
			end
			t0 = eff
			t0 >>= 3
			t1 = t0
			t1 >>= 6
			t1 <<= 3
			t0 &= 63
			msk = 1
			msk <<= t0
			t0 = ct
			t0 += t1
			t1 = mem64[t0 + CtState.stack_taint]
			if vt ~= 0 then
				t1 |= msk
				mem64[t0 + CtState.stack_taint] = t1
			elseif fq ~= 0 then
				t0 = msk
				t0 = ~t0
				t1 &= t0
				t0 = eff
				t0 >>= 3
				t0 >>= 6
				t0 <<= 3
				t0 += ct
				mem64[t0 + CtState.stack_taint] = t1
			end
			t0 = eff
			t0 >>= 3
			t0 >>= 6
			t0 <<= 3
			t0 += ct
			t1 = mem64[t0 + CtState.stack_ptr_secret]
			t0 = pt
			t0 &= 1
			if t0 ~= 0 then
				t1 |= msk
				t0 = eff
				t0 >>= 3
				t0 >>= 6
				t0 <<= 3
				t0 += ct
				mem64[t0 + CtState.stack_ptr_secret] = t1
			elseif fq ~= 0 then
				t0 = msk
				t0 = ~t0
				t1 &= t0
				t0 = eff
				t0 >>= 3
				t0 >>= 6
				t0 <<= 3
				t0 += ct
				mem64[t0 + CtState.stack_ptr_secret] = t1
			end
			// Unaligned store straddles slot and slot + 1
			t1 = eff
			t1 &= 7
			if t1 ~= 0 then
				t0 = pt
				t0 &= 1
				t0 |= vt
				if t0 ~= 0 then
					t0 = eff
					t0 >>= 3
					t0 += 1
					if t0 <u 256 then
						t1 = t0
						t1 >>= 6
						t1 <<= 3
						t0 &= 63
						msk = 1
						msk <<= t0
						t0 = ct
						t0 += t1
						if vt ~= 0 then
							t1 = mem64[t0 + CtState.stack_taint]
							t1 |= msk
							mem64[t0 + CtState.stack_taint] = t1
						end
						t1 = pt
						t1 &= 1
						if t1 ~= 0 then
							t1 = mem64[t0 + CtState.stack_ptr_secret]
							t1 |= msk
							mem64[t0 + CtState.stack_ptr_secret] = t1
						end
					else
						t1 = 1
						mem8[ct + CtState.stack_aliased] = t1
						if vt ~= 0 then
							mem8[ct + CtState.mem_tainted] = t1
						end
						t0 = pt
						t0 &= 1
						if t0 ~= 0 then
							mem8[ct + CtState.mem_has_ptr_secret] = t1
						end
						goto .taint_all
					end
				end
			end
			ret
		end
		t1 = 1
		mem8[ct + CtState.stack_aliased] = t1
		if vt ~= 0 then
			mem8[ct + CtState.mem_tainted] = t1
		end
		t0 = pt
		t0 &= 1
		if t0 ~= 0 then
			mem8[ct + CtState.mem_has_ptr_secret] = t1
		end
		goto .taint_all
	end

align 4
// _ct_join_state(arg0=CtState* dst, arg1=CtState* src) -> ret0=1 if dst changed, else 0
_ct_join_state:
	do
		let dst @ abi.arg0, src @ abi.arg1, chg @ abi.arg2, nv @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0:32 = mem8[dst + CtState.visited]
		if t0:32 == 0 then
			t0 = 0
			while t0 <u CtState.SIZE do
				t1 = mem64[src + t0]
				mem64[dst + t0] = t1
				t0 += 8
			end
			t0 = 1
			mem8[dst + CtState.visited] = t0
			r0 = 1
			ret
		end
		chg = 0
		t0 = mem64[dst + CtState.gp_taint]
		t1 = mem64[src + CtState.gp_taint]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.gp_taint] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.ptr_secret]
		t1 = mem64[src + CtState.ptr_secret]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.ptr_secret] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_taint + 0]
		t1 = mem64[src + CtState.stack_taint + 0]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_taint + 0] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_taint + 8]
		t1 = mem64[src + CtState.stack_taint + 8]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_taint + 8] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_taint + 16]
		t1 = mem64[src + CtState.stack_taint + 16]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_taint + 16] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_taint + 24]
		t1 = mem64[src + CtState.stack_taint + 24]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_taint + 24] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_ptr_secret + 0]
		t1 = mem64[src + CtState.stack_ptr_secret + 0]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_ptr_secret + 0] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_ptr_secret + 8]
		t1 = mem64[src + CtState.stack_ptr_secret + 8]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_ptr_secret + 8] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_ptr_secret + 16]
		t1 = mem64[src + CtState.stack_ptr_secret + 16]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_ptr_secret + 16] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.stack_ptr_secret + 24]
		t1 = mem64[src + CtState.stack_ptr_secret + 24]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.stack_ptr_secret + 24] = nv
			chg = 1
		end
		t0 = mem64[dst + CtState.ptr_stack]
		t1 = mem64[src + CtState.ptr_stack]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem64[dst + CtState.ptr_stack] = nv
			chg = 1
		end
		t0:32 = mem8[dst + CtState.flags_taint]
		t1:32 = mem8[src + CtState.flags_taint]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem8[dst + CtState.flags_taint] = nv
			chg = 1
		end
		t0:32 = mem8[dst + CtState.mem_tainted]
		t1:32 = mem8[src + CtState.mem_tainted]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem8[dst + CtState.mem_tainted] = nv
			chg = 1
		end
		t0:32 = mem8[dst + CtState.mem_has_ptr_secret]
		t1:32 = mem8[src + CtState.mem_has_ptr_secret]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem8[dst + CtState.mem_has_ptr_secret] = nv
			chg = 1
		end
		t0:32 = mem8[dst + CtState.stack_aliased]
		t1:32 = mem8[src + CtState.stack_aliased]
		nv = t0
		nv |= t1
		if nv ~= t0 then
			mem8[dst + CtState.stack_aliased] = nv
			chg = 1
		end
		// Intersect reg_sp_valid (exact sp-relative offsets must agree on both paths)
		t0 = mem64[dst + CtState.reg_sp_valid]
		t1 = mem64[src + CtState.reg_sp_valid]
		nv = t0
		nv &= t1
		if nv ~= 0 then
			let idx @ abi.arg4, bit @ abi.arg5
			idx = 0
			bit = 1
			while idx <u 64 do
				t1 = nv
				t1 &= bit
				if t1 ~= 0 then
					t1 = dst
					t1 += idx
					t1:32 = mem16[t1 + CtState.reg_sp_off]
					t0 = src
					t0 += idx
					t0:32 = mem16[t0 + CtState.reg_sp_off]
					if t1 ~= t0 then
						t1 = bit
						t1 = ~t1
						nv &= t1
					end
				end
				bit <<= 1
				idx += 2
			end
		end
		t0 = mem64[dst + CtState.reg_sp_valid]
		if nv ~= t0 then
			mem64[dst + CtState.reg_sp_valid] = nv
			chg = 1
		end
		// Reconcile sp_off divergence: collapse non-zero stack taint/ptr_secret to all-1s and mark aliased
		t0 = mem64[dst + CtState.sp_off]
		t1 = mem64[src + CtState.sp_off]
		if t0 ~= t1 then
			t0:32 = mem8[dst + CtState.stack_aliased]
			if t0:32 == 0 then
				t0 = 1
				mem8[dst + CtState.stack_aliased] = t0
				chg = 1
			end
			t0 = mem64[dst + CtState.stack_taint + 0]
			t1 = mem64[dst + CtState.stack_taint + 8]
			t0 |= t1
			t1 = mem64[dst + CtState.stack_taint + 16]
			t0 |= t1
			t1 = mem64[dst + CtState.stack_taint + 24]
			t0 |= t1
			if t0 ~= 0 then
				nv = -1
				t0 = mem64[dst + CtState.stack_taint + 0]
				if t0 ~= nv then
					mem64[dst + CtState.stack_taint + 0] = nv
					chg = 1
				end
				t0 = mem64[dst + CtState.stack_taint + 8]
				if t0 ~= nv then
					mem64[dst + CtState.stack_taint + 8] = nv
					chg = 1
				end
				t0 = mem64[dst + CtState.stack_taint + 16]
				if t0 ~= nv then
					mem64[dst + CtState.stack_taint + 16] = nv
					chg = 1
				end
				t0 = mem64[dst + CtState.stack_taint + 24]
				if t0 ~= nv then
					mem64[dst + CtState.stack_taint + 24] = nv
					chg = 1
				end
			end
			t0 = mem64[dst + CtState.stack_ptr_secret + 0]
			t1 = mem64[dst + CtState.stack_ptr_secret + 8]
			t0 |= t1
			t1 = mem64[dst + CtState.stack_ptr_secret + 16]
			t0 |= t1
			t1 = mem64[dst + CtState.stack_ptr_secret + 24]
			t0 |= t1
			if t0 ~= 0 then
				nv = -1
				t0 = mem64[dst + CtState.stack_ptr_secret + 0]
				if t0 ~= nv then
					mem64[dst + CtState.stack_ptr_secret + 0] = nv
					chg = 1
				end
				t0 = mem64[dst + CtState.stack_ptr_secret + 8]
				if t0 ~= nv then
					mem64[dst + CtState.stack_ptr_secret + 8] = nv
					chg = 1
				end
				t0 = mem64[dst + CtState.stack_ptr_secret + 16]
				if t0 ~= nv then
					mem64[dst + CtState.stack_ptr_secret + 16] = nv
					chg = 1
				end
				t0 = mem64[dst + CtState.stack_ptr_secret + 24]
				if t0 ~= nv then
					mem64[dst + CtState.stack_ptr_secret + 24] = nv
					chg = 1
				end
			end
		end
		r0 := chg
		ret
	end

// ============================================================================
// Direct Call Handling (Fail-Closed on Secret Args)
// ============================================================================

align 4
// _ct_handle_direct_call(arg0=ProveCtx*, arg1=Stmt*, arg2=CtState*, arg3=Expr* tgt) -> ret0=CT_*
_ct_handle_direct_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, st @ abi.s1, ct @ abi.s2, in_mask @ abi.s3, clob_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pctx = a0
			st = a1
			ct = a2

			// Try to resolve callee contract
			a0 = st
			a1 = a3
			invoke advise.resolve_expr_to_label_sym
			in_mask = 0
			clob_mask = 0
			if r0 >=s 0 then
				a0 := r0
				invoke core.sym_ptr
				a1 = mem64[r0 + sapphire.SM_NAME]
				a0 = mem64[r0 + sapphire.SM_MOD]
				invoke advise_contracts.find_contract_for_sym
				if r0 ~= 0 then
					in_mask = mem64[r0 + sapphire.CT_IN_MASK]
					clob_mask = mem64[r0 + sapphire.CT_CLOB_MASK]
					t0 = mem64[r0 + sapphire.CT_OUT_MASK]
					clob_mask |= t0
				end
			end

			// If no callee contract found, conservatively assume all ABI arg/volatile regs
			if in_mask == 0 then
				if clob_mask == 0 then
					t0 = mem64[pctx + verify.ProveCtx.arch]
					if t0 == sapphire.ARCH_AARCH64 then
						movi @in_mask, 0xFF
						movi @clob_mask, 0x7FFFF
					else
						movi @in_mask, 0xFFEF
						movi @clob_mask, 0xFFEF
					end
				end
			end

			// Fail closed if any callee input is secret-tainted or secret_mem, or if stack/non-stack memory has secrets
			t0 = mem64[ct + CtState.gp_taint]
			t1 = mem64[ct + CtState.ptr_secret]
			t0 |= t1
			t0 &= in_mask
			t1 = mem64[ct + CtState.stack_taint + 0]
			t0 |= t1
			t1 = mem64[ct + CtState.stack_taint + 8]
			t0 |= t1
			t1 = mem64[ct + CtState.stack_taint + 16]
			t0 |= t1
			t1 = mem64[ct + CtState.stack_taint + 24]
			t0 |= t1
			t1 = mem64[ct + CtState.stack_ptr_secret + 0]
			t0 |= t1
			t1 = mem64[ct + CtState.stack_ptr_secret + 8]
			t0 |= t1
			t1 = mem64[ct + CtState.stack_ptr_secret + 16]
			t0 |= t1
			t1 = mem64[ct + CtState.stack_ptr_secret + 24]
			t0 |= t1
			t1:32 = mem8[ct + CtState.mem_tainted]
			t0 |= t1
			t1:32 = mem8[ct + CtState.mem_has_ptr_secret]
			t0 |= t1
			if t0 ~= 0 then
				addr.near @t0, m_ct_call
				mem64[pctx + verify.ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + verify.ProveCtx.fail_line] = t0
				r0 = CT_UNPROVEN
				goto .hdc_ret
			end

			// Untainted direct call: preserve callee-saved taint, clear clobbered volatile regs & flags
			t1 = clob_mask
			t1 = ~t1
			t0 = mem64[ct + CtState.gp_taint]
			t0 &= t1
			mem64[ct + CtState.gp_taint] = t0
			t0 = mem64[ct + CtState.ptr_secret]
			t0 &= t1
			mem64[ct + CtState.ptr_secret] = t0
			t0 = mem64[ct + CtState.ptr_stack]
			t0 &= t1
			mem64[ct + CtState.ptr_stack] = t0
			t0 = mem64[ct + CtState.reg_sp_valid]
			t0 &= t1
			mem64[ct + CtState.reg_sp_valid] = t0
			t0 = 0
			mem8[ct + CtState.flags_taint] = t0
			r0 = CT_OK
			.hdc_ret:
		end
		ret
	end

// ============================================================================
// x86-64 Constant-Time Transfer Function
// ============================================================================

align 4
// _ct_x86_check_mem(arg0=ProveCtx*, arg1=Stmt*, arg2=XOp*, arg3=CtState*)
// -> ret0=CT_*, ret1=is_stk(1/0), arg2=slot(0..63), arg3=mem_flags(bit0=is_sec_val, bit1=is_sec_ptr, bit2=touches_stack)
_ct_x86_check_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, st @ abi.s1, op @ abi.s2, ct @ abi.s3, mflg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_stk: u64, slot: u64), align 16
			pctx = a0
			st = a1
			op = a2
			ct = a3
			mflg = 0
			t0 = 0
			mem64[stack + frame.is_stk] = t0
			mem64[stack + frame.slot] = t0

			// Check base register taint
			t0 = mem64[op + x86_enc.XO_BASE_CLS]
			if t0 == x86_enc.XR_GP64 then
				goto .xcm_breg
			elseif t0 == x86_enc.XR_GP32 then
				goto .xcm_breg
			elseif t0 == x86_enc.XR_GP16 then
				goto .xcm_breg
			end
			goto .xcm_chk_idx
			.xcm_breg:
			a0 = mem64[op + x86_enc.XO_BASE_NUM]
			invoke _ct_bit_mask
			a1 = mem64[ct + CtState.gp_taint]
			a1 &= r0
			if a1 ~= 0 then
				addr.near @t0, m_ct_memaddr
				mem64[pctx + verify.ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + verify.ProveCtx.fail_line] = t0
				r0 = CT_VIOLATED
				r1 = 0
				a2 = 0
				a3 = 0
				goto .xcm_ret
			end
			a1 = mem64[ct + CtState.ptr_secret]
			a1 &= r0
			if a1 ~= 0 then
				mflg |= 1
			end
			a1 = mem64[ct + CtState.ptr_stack]
			a1 &= r0
			if a1 ~= 0 then
				mflg |= 4
			end
			// Stack-relative if unindexed [rsp + const_disp] or [reg_sp_valid + const_disp]
			t1 = mem64[op + x86_enc.XO_BASE_NUM]
			if t1 == 4 then
				mflg |= 4
				a1:32 = mem8[op + x86_enc.XO_IDX_CLS]
				if a1 == x86_enc.XR_NONE then
					a0 = st
					a1 = mem64[op + x86_enc.XO_DISP]
					invoke _ct_eval_disp
					if r1 ~= 0 then
						t0 = mem64[ct + CtState.sp_off]
						t0 += r0
						mem64[stack + frame.slot] = t0
						t0 = 1
						mem64[stack + frame.is_stk] = t0
					end
				end
			else
				a1 = mem64[ct + CtState.reg_sp_valid]
				a1 &= r0
				if a1 ~= 0 then
					a1:32 = mem8[op + x86_enc.XO_IDX_CLS]
					if a1 == x86_enc.XR_NONE then
						a0 = st
						a1 = mem64[op + x86_enc.XO_DISP]
						invoke _ct_eval_disp
						if r1 ~= 0 then
							t1 = mem64[op + x86_enc.XO_BASE_NUM]
							t1 <<= 1
							t1 += ct
							t0:32 = mem16[t1 + CtState.reg_sp_off]
							t0 = sext16(t0)
							t0 += r0
							mem64[stack + frame.slot] = t0
							t0 = 1
							mem64[stack + frame.is_stk] = t0
						end
					end
				end
			end

			.xcm_chk_idx:
			t0:32 = mem8[op + x86_enc.XO_IDX_CLS]
			if t0 == x86_enc.XR_GP64 then
				goto .xcm_ireg
			elseif t0 == x86_enc.XR_GP32 then
				goto .xcm_ireg
			elseif t0 == x86_enc.XR_GP16 then
				goto .xcm_ireg
			end
			goto .xcm_done
			.xcm_ireg:
			a0:32 = mem8[op + x86_enc.XO_IDX_NUM]
			invoke _ct_bit_mask
			a1 = mem64[ct + CtState.gp_taint]
			a1 &= r0
			if a1 ~= 0 then
				addr.near @t0, m_ct_memaddr
				mem64[pctx + verify.ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + verify.ProveCtx.fail_line] = t0
				r0 = CT_VIOLATED
				r1 = 0
				a2 = 0
				a3 = 0
				goto .xcm_ret
			end
			a1 = mem64[ct + CtState.ptr_secret]
			a1 &= r0
			if a1 ~= 0 then
				mflg |= 1
			end
			a1 = mem64[ct + CtState.ptr_stack]
			a1 &= r0
			if a1 ~= 0 then
				mflg |= 4
			end

			.xcm_done:
			t0 = mem64[stack + frame.is_stk]
			if t0 == 0 then
				t0:32 = mem8[ct + CtState.mem_tainted]
				if t0:32 ~= 0 then
					mflg |= 1
				end
				t0:32 = mem8[ct + CtState.mem_has_ptr_secret]
				if t0:32 ~= 0 then
					mflg |= 2
				end
				t0 = mflg
				t0 &= 4
				if t0 ~= 0 then
					t1 = mem64[ct + CtState.stack_taint + 0]
					t0 = mem64[ct + CtState.stack_taint + 8]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_taint + 16]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_taint + 24]
					t1 |= t0
					if t1 ~= 0 then
						mflg |= 1
					end
					t1 = mem64[ct + CtState.stack_ptr_secret + 0]
					t0 = mem64[ct + CtState.stack_ptr_secret + 8]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_ptr_secret + 16]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_ptr_secret + 24]
					t1 |= t0
					if t1 ~= 0 then
						mflg |= 2
					end
				end
			end
			r0 = CT_OK
			r1 = mem64[stack + frame.is_stk]
			a2 = mem64[stack + frame.slot]
			a3 = mflg
			.xcm_ret:
		end
		ret
	end

align 4
// _ct_x86_read_op(arg0=ProveCtx*, arg1=Stmt*, arg2=XOp*, arg3=CtState*)
// -> ret0=CT_*, ret1=val_taint(0/1), arg3=flags_p(bit0=ptr_secret, bit1=ptr_stack)
_ct_x86_read_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ct @ abi.s0, op @ abi.s1, tmp @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			op = a2
			ct = a3
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_IMM then
				r0 = CT_OK
				r1 = 0
				a3 = 0
				goto .xro_ret
			elseif t0 == x86_enc.XOP_REG then
				t1 = smem8[op + x86_enc.XO_RCLS]
				if t1 == x86_enc.XR_GP64 then
					goto .xro_gp
				elseif t1 == x86_enc.XR_GP32 then
					goto .xro_gp
				elseif t1 == x86_enc.XR_GP16 then
					goto .xro_gp
				elseif t1 == x86_enc.XR_GP8 then
					goto .xro_gp
				elseif t1 == x86_enc.XR_GP8H then
					t0:32 = mem8[op + x86_enc.XO_RNUM]
					t0 -= 4
					goto .xro_gp_num
				end
				r0 = CT_OK
				r1 = 0
				a3 = 0
				goto .xro_ret
				.xro_gp:
				t0:32 = mem8[op + x86_enc.XO_RNUM]
				.xro_gp_num:
				a0 := t0
				invoke _ct_bit_mask
				t0 = mem64[ct + CtState.gp_taint]
				t0 &= r0
				if t0 ~= 0 then
					t0 = 1
				end
				t1 = mem64[ct + CtState.ptr_secret]
				t1 &= r0
				if t1 ~= 0 then
					t1 = 1
				end
				a1 = mem64[ct + CtState.ptr_stack]
				a1 &= r0
				if a1 ~= 0 then
					t1 |= 2
				end
				r1 := t0
				a3 := t1
				r0 = CT_OK
				goto .xro_ret
			elseif t0 == x86_enc.XOP_MEM then
				invoke _ct_x86_check_mem
				if r0 ~= CT_OK then
					r1 = 0
					a3 = 0
					goto .xro_ret
				end
				if r1 ~= 0 then
					// Direct stack load: read eff_off (in a2) from stack_taint / stack_ptr_secret
					a0 = ct
					a1 := a2
					invoke _ct_stack_get
					a3 := r1
					r1 := r0
					r0 = CT_OK
				else
					// Non-stack load: vt = mem_flags & 1, pt = (mem_flags >> 1) & 1
					t0 = a3
					t0 &= 1
					t1 = a3
					t1 >>= 1
					t1 &= 1
					r1 := t0
					a3 := t1
					r0 = CT_OK
				end
				goto .xro_ret
			end
			r0 = CT_OK
			r1 = 0
			a3 = 0
			.xro_ret:
		end
		ret
	end

align 4
// _ct_x86_write_op(arg0=ProveCtx*, arg1=Stmt*, arg2=XOp*, arg3=CtState*, arg4=vt(0/1), arg5=flags_p) -> ret0=CT_*
_ct_x86_write_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ct @ abi.s0, op @ abi.s1, vt @ abi.s2, pt @ abi.s3, is_full @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			op = a2
			ct = a3
			vt = a4
			pt = a5
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t1 = smem8[op + x86_enc.XO_RCLS]
				if t1 == x86_enc.XR_GP64 then
					is_full = 1
					goto .xwo_gp
				elseif t1 == x86_enc.XR_GP32 then
					is_full = 1
					goto .xwo_gp
				elseif t1 == x86_enc.XR_GP16 then
					is_full = 0
					goto .xwo_gp
				elseif t1 == x86_enc.XR_GP8 then
					is_full = 0
					goto .xwo_gp
				elseif t1 == x86_enc.XR_GP8H then
					is_full = 0
					t0:32 = mem8[op + x86_enc.XO_RNUM]
					t0 -= 4
					goto .xwo_gp_num
				end
				r0 = CT_OK
				goto .xwo_ret
				.xwo_gp:
				t0:32 = mem8[op + x86_enc.XO_RNUM]
				.xwo_gp_num:
				a0 := t0
				invoke _ct_bit_mask
				t1 := r0
				// Invalidate reg_sp_valid for any GP write (re-set by lea/mov if exact)
				a0 = t1
				a0 = ~a0
				a1 = mem64[ct + CtState.reg_sp_valid]
				a1 &= a0
				mem64[ct + CtState.reg_sp_valid] = a1
				if is_full ~= 0 then
					// Full 32/64-bit write: overwrite bit in gp_taint, ptr_secret, ptr_stack
					a0 = t1
					a0 = ~a0
					a1 = mem64[ct + CtState.gp_taint]
					a1 &= a0
					if vt ~= 0 then
						a1 |= t1
					end
					mem64[ct + CtState.gp_taint] = a1
					a1 = mem64[ct + CtState.ptr_secret]
					a1 &= a0
					t0 = pt
					t0 &= 1
					if t0 ~= 0 then
						a1 |= t1
					end
					mem64[ct + CtState.ptr_secret] = a1
					a1 = mem64[ct + CtState.ptr_stack]
					a1 &= a0
					t0 = pt
					t0 &= 2
					if t0 ~= 0 then
						a1 |= t1
					end
					mem64[ct + CtState.ptr_stack] = a1
				else
					// Partial 8/16-bit write: NEVER clear 64-bit gp_taint, ptr_secret, or ptr_stack!
					if vt ~= 0 then
						a1 = mem64[ct + CtState.gp_taint]
						a1 |= t1
						mem64[ct + CtState.gp_taint] = a1
					end
					t0 = pt
					t0 &= 1
					if t0 ~= 0 then
						a1 = mem64[ct + CtState.ptr_secret]
						a1 |= t1
						mem64[ct + CtState.ptr_secret] = a1
					end
					t0 = pt
					t0 &= 2
					if t0 ~= 0 then
						a1 = mem64[ct + CtState.ptr_stack]
						a1 |= t1
						mem64[ct + CtState.ptr_stack] = a1
					end
				end
				r0 = CT_OK
				goto .xwo_ret
			elseif t0 == x86_enc.XOP_MEM then
				invoke _ct_x86_check_mem
				if r0 ~= CT_OK then
					goto .xwo_ret
				end
				if r1 ~= 0 then
					// Direct stack store at eff_off (in a2); bit 2 of pt = full_qword
					a0 = ct
					a1 := a2
					a2 = vt
					a3 = pt
					a4 = pt
					a4 >>= 2
					a4 &= 1
					invoke _ct_stack_set
				else
					// Non-stack store (or indirect/indexed stack store)
					// a3 = mflg from _ct_x86_check_mem (bit 2 = touches_stack)
					t1 = a3
					t1 &= 4
					if vt ~= 0 then
						t0 = 1
						mem8[ct + CtState.mem_tainted] = t0
						if t1 ~= 0 then
							mem8[ct + CtState.stack_aliased] = t0
							t0 = -1
							mem64[ct + CtState.stack_taint + 0] = t0
							mem64[ct + CtState.stack_taint + 8] = t0
							mem64[ct + CtState.stack_taint + 16] = t0
							mem64[ct + CtState.stack_taint + 24] = t0
						end
					end
					t0 = pt
					t0 &= 1
					if t0 ~= 0 then
						t0 = 1
						mem8[ct + CtState.mem_has_ptr_secret] = t0
						if t1 ~= 0 then
							mem8[ct + CtState.stack_aliased] = t0
							t0 = -1
							mem64[ct + CtState.stack_ptr_secret + 0] = t0
							mem64[ct + CtState.stack_ptr_secret + 8] = t0
							mem64[ct + CtState.stack_ptr_secret + 16] = t0
							mem64[ct + CtState.stack_ptr_secret + 24] = t0
						end
					end
				end
				r0 = CT_OK
				goto .xwo_ret
			end
			r0 = CT_OK
			.xwo_ret:
		end
		ret
	end

align 4
// _ct_step_x86(arg0=ProveCtx*, arg1=Stmt*, arg2=XInsn*, arg3=CtState*) -> ret0=CT_*
_ct_step_x86:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, st @ abi.s1, mnem @ abi.s2, ct @ abi.s3, nops @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op0: u64, op1: u64, op2: u64, vt0: u64, pt0: u64, vt1: u64, pt1: u64, flag_tag: u64), align 16
			pctx = a0
			st = a1
			ct = a3
			mnem = mem64[a2 + x86_enc.XI_MNEM]
			nops:32 = mem8[a2 + x86_enc.XI_NOPS]
			t0 = a2
			t0 += x86_enc.XI_OPS
			mem64[stack + frame.op0] = t0
			t0 += x86_enc.XO_SIZE
			mem64[stack + frame.op1] = t0
			t0 += x86_enc.XO_SIZE
			mem64[stack + frame.op2] = t0

			// NOP / fence / ret
			a0 = mnem
			addr.near @a1, xm_nop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_endbr64
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_lfence
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_mfence
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_sfence
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_pause
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_ret
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_clc
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_stc
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_cmc
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end

			// jmp (direct or indirect)
			a0 = mnem
			addr.near @a1, xm_jmp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = mem64[stack + frame.op0]
				t0:32 = mem8[a2 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_IMM then
					r0 = CT_OK
					goto .sx_ret
				end
				a0 = pctx
				a1 = st
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				if r1 ~= 0 then
					addr.near @t0, m_ct_indir
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sx_ret
				end
				addr.near @t0, m_ct_indir_unp
				mem64[pctx + verify.ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + verify.ProveCtx.fail_line] = t0
				r0 = CT_UNPROVEN
				goto .sx_ret
			end

			// call (direct or indirect)
			a0 = mnem
			addr.near @a1, xm_call
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = mem64[stack + frame.op0]
				t0:32 = mem8[a2 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_IMM then
					a0 = pctx
					a1 = st
					a3 = mem64[a2 + x86_enc.XO_BASE_CLS]
					a2 = ct
					invoke _ct_handle_direct_call
					goto .sx_ret
				end
				a0 = pctx
				a1 = st
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				if r1 ~= 0 then
					addr.near @t0, m_ct_indir
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sx_ret
				end
				addr.near @t0, m_ct_indir_unp
				mem64[pctx + verify.ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + verify.ProveCtx.fail_line] = t0
				r0 = CT_UNPROVEN
				goto .sx_ret
			end

			// jecxz / jrcxz
			a0 = mnem
			addr.near @a1, xm_jecxz
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_jrcxz
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				t0 = mem64[ct + CtState.gp_taint]
				t0 &= 2
				if t0 ~= 0 then
					addr.near @t0, m_ct_branch
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sx_ret
				end
				r0 = CT_OK
				goto .sx_ret
			end

			// Conditional jumps j<cc>
			t0:32 = mem8[mnem]
			if t0:32 == 'j' then
				goto .sx_chk_jcc
			elseif t0:32 == 'J' then
				goto .sx_chk_jcc
			end
			goto .sx_not_jcc
			.sx_chk_jcc:
			a0 = mnem
			a0 += 1
			invoke verify_isa._x64_cond_code
			if r0 >=s 0 then
				t0:32 = mem8[ct + CtState.flags_taint]
				if t0:32 ~= 0 then
					addr.near @t0, m_ct_branch
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sx_ret
				end
				r0 = CT_OK
				goto .sx_ret
			end
			.sx_not_jcc:

			// cmov<cc> (constant-time!)
			a0 = mnem
			addr.near @a1, xm_cmov
			invoke advise.str_has_prefix
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				mem64[stack + frame.pt0] = a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 = mem64[stack + frame.vt0]
				a4 |= r1
				t0:32 = mem8[ct + CtState.flags_taint]
				a4 |= t0
				a5 = mem64[stack + frame.pt0]
				a5 |= a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// set<cc> (constant-time!)
			a0 = mnem
			addr.near @a1, xm_set
			invoke advise.str_has_prefix
			if r0 ~= 0 then
				a0 = mnem
				a0 += 3
				invoke verify_isa._x64_cond_code
				if r0 >=s 0 then
					a4:32 = mem8[ct + CtState.flags_taint]
					a5 = 0
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op0]
					a3 = ct
					invoke _ct_x86_write_op
					goto .sx_ret
				end
			end

			// mov / movzx / movsx / movsxd
			a0 = mnem
			addr.near @a1, xm_mov
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 := r1
				a5 := a3
				// Mark full_qword (bit 2 of a5) when storing a 64-bit value to memory
				t0 = mem64[stack + frame.op0]
				t1:32 = mem8[t0 + x86_enc.XO_SZHINT]
				if t1 == 8 then
					a5 |= 4
				else
					t0 = mem64[stack + frame.op1]
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_REG then
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						if t1 == x86_enc.XR_GP64 then
							a5 |= 4
						end
					end
				end
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				if r0 == CT_OK then
					// Propagate exact sp-relative offset on 64-bit reg-to-reg mov
					t0 = mem64[stack + frame.op0]
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_REG then
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						if t1 == x86_enc.XR_GP64 then
							a2 = mem64[stack + frame.op1]
							t1:32 = mem8[a2 + x86_enc.XO_KIND]
							if t1 == x86_enc.XOP_REG then
								t1 = smem8[a2 + x86_enc.XO_RCLS]
								if t1 == x86_enc.XR_GP64 then
									a0:32 = mem8[a2 + x86_enc.XO_RNUM]
									if a0 == 4 then
										t0 = mem64[ct + CtState.sp_off]
										a1 = sext16(t0)
										if a1 == t0 then
											t0 = mem64[stack + frame.op0]
											t0:32 = mem8[t0 + x86_enc.XO_RNUM]
											a0 := t0
											t0 <<= 1
											t0 += ct
											mem16[t0 + CtState.reg_sp_off] = a1:32
											invoke _ct_bit_mask
											t1 = mem64[ct + CtState.reg_sp_valid]
											t1 |= r0
											mem64[ct + CtState.reg_sp_valid] = t1
										end
									else
										invoke _ct_bit_mask
										t1 = mem64[ct + CtState.reg_sp_valid]
										t1 &= r0
										if t1 ~= 0 then
											a2 = mem64[stack + frame.op1]
											t0:32 = mem8[a2 + x86_enc.XO_RNUM]
											t0 <<= 1
											t0 += ct
											a1:32 = mem16[t0 + CtState.reg_sp_off]
											t0 = mem64[stack + frame.op0]
											t0:32 = mem8[t0 + x86_enc.XO_RNUM]
											a0 := t0
											t0 <<= 1
											t0 += ct
											mem16[t0 + CtState.reg_sp_off] = a1:32
											invoke _ct_bit_mask
											t1 = mem64[ct + CtState.reg_sp_valid]
											t1 |= r0
											mem64[ct + CtState.reg_sp_valid] = t1
										end
									end
								end
							end
						end
					end
					r0 = CT_OK
				end
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_movzx
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_movsx
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_movsxd
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 := r1
				a5 := a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// lea (does NOT dereference memory; propagates ptr_secret and ptr_stack!)
			a0 = mnem
			addr.near @a1, xm_lea
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 0
				mem64[stack + frame.vt0] = t0
				mem64[stack + frame.pt0] = t0
				a2 = mem64[stack + frame.op1]
				t0 = mem64[a2 + x86_enc.XO_BASE_CLS]
				if t0 == x86_enc.XR_GP64 then
					goto .sx_lea_b
				elseif t0 == x86_enc.XR_GP32 then
					goto .sx_lea_b
				end
				goto .sx_lea_i
				.sx_lea_b:
				a0 = mem64[a2 + x86_enc.XO_BASE_NUM]
				invoke _ct_bit_mask
				t0 = mem64[ct + CtState.gp_taint]
				t0 &= r0
				if t0 ~= 0 then
					t1 = 1
					mem64[stack + frame.vt0] = t1
				end
				t0 = mem64[ct + CtState.ptr_secret]
				t0 &= r0
				if t0 ~= 0 then
					t1 = mem64[stack + frame.pt0]
					t1 |= 1
					mem64[stack + frame.pt0] = t1
				end
				t0 = mem64[ct + CtState.ptr_stack]
				t0 &= r0
				if t0 ~= 0 then
					t1 = mem64[stack + frame.pt0]
					t1 |= 2
					mem64[stack + frame.pt0] = t1
				end
				.sx_lea_i:
				a2 = mem64[stack + frame.op1]
				t0:32 = mem8[a2 + x86_enc.XO_IDX_CLS]
				if t0 == x86_enc.XR_GP64 then
					goto .sx_lea_ir
				elseif t0 == x86_enc.XR_GP32 then
					goto .sx_lea_ir
				end
				goto .sx_lea_wr
				.sx_lea_ir:
				a0:32 = mem8[a2 + x86_enc.XO_IDX_NUM]
				invoke _ct_bit_mask
				t0 = mem64[ct + CtState.gp_taint]
				t0 &= r0
				if t0 ~= 0 then
					t1 = 1
					mem64[stack + frame.vt0] = t1
				end
				t0 = mem64[ct + CtState.ptr_secret]
				t0 &= r0
				if t0 ~= 0 then
					t1 = mem64[stack + frame.pt0]
					t1 |= 1
					mem64[stack + frame.pt0] = t1
				end
				t0 = mem64[ct + CtState.ptr_stack]
				t0 &= r0
				if t0 ~= 0 then
					t1 = mem64[stack + frame.pt0]
					t1 |= 2
					mem64[stack + frame.pt0] = t1
				end
				.sx_lea_wr:
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				a4 = mem64[stack + frame.vt0]
				a5 = mem64[stack + frame.pt0]
				invoke _ct_x86_write_op
				if r0 == CT_OK then
					// Track exact sp-relative offset for `lea r64, [rsp/reg_sp_valid + const_disp]`
					a2 = mem64[stack + frame.op1]
					t0:32 = mem8[a2 + x86_enc.XO_IDX_CLS]
					if t0 == x86_enc.XR_NONE then
						t0 = mem64[a2 + x86_enc.XO_BASE_CLS]
						if t0 == x86_enc.XR_GP64 then
							t0 = mem64[stack + frame.op0]
							t1:32 = mem8[t0 + x86_enc.XO_KIND]
							if t1 == x86_enc.XOP_REG then
								t1 = smem8[t0 + x86_enc.XO_RCLS]
								if t1 == x86_enc.XR_GP64 then
									t1 = mem64[a2 + x86_enc.XO_BASE_NUM]
									if t1 == 4 then
										a0 = st
										a1 = mem64[a2 + x86_enc.XO_DISP]
										invoke _ct_eval_disp
										if r1 ~= 0 then
											t0 = mem64[ct + CtState.sp_off]
											t0 += r0
											goto .sx_lea_set_sp
										end
									else
										a0 := t1
										invoke _ct_bit_mask
										t1 = mem64[ct + CtState.reg_sp_valid]
										t1 &= r0
										if t1 ~= 0 then
											a2 = mem64[stack + frame.op1]
											a0 = st
											a1 = mem64[a2 + x86_enc.XO_DISP]
											invoke _ct_eval_disp
											if r1 ~= 0 then
												a2 = mem64[stack + frame.op1]
												t1 = mem64[a2 + x86_enc.XO_BASE_NUM]
												t1 <<= 1
												t1 += ct
												t0:32 = mem16[t1 + CtState.reg_sp_off]
												t0 = sext16(t0)
												t0 += r0
												.sx_lea_set_sp:
												a1 = sext16(t0)
												if a1 == t0 then
													t0 = mem64[stack + frame.op0]
													t0:32 = mem8[t0 + x86_enc.XO_RNUM]
													a0 := t0
													t0 <<= 1
													t0 += ct
													mem16[t0 + CtState.reg_sp_off] = a1:32
													invoke _ct_bit_mask
													t1 = mem64[ct + CtState.reg_sp_valid]
													t1 |= r0
													mem64[ct + CtState.reg_sp_valid] = t1
												end
											end
										end
									end
								end
							end
						end
					end
					r0 = CT_OK
				end
				goto .sx_ret
			end

			// push / pop (monotonic stack_taint & stack_ptr_secret)
			a0 = mnem
			addr.near @a1, xm_push
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				mem64[stack + frame.pt0] = a3
				t0 = mem64[ct + CtState.sp_off]
				t0 -= 8
				mem64[ct + CtState.sp_off] = t0
				a0 = ct
				a1 := t0
				a2 = mem64[stack + frame.vt0]
				a3 = mem64[stack + frame.pt0]
				a4 = 1
				invoke _ct_stack_set
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_pop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[ct + CtState.sp_off]
				t1 = t0
				t0 += 8
				mem64[ct + CtState.sp_off] = t0
				a0 = ct
				a1 := t1
				invoke _ct_stack_get
				a4 := r0
				a5 := r1
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// xchg
			a0 = mnem
			addr.near @a1, xm_xchg
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				mem64[stack + frame.pt0] = a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt1] = r1
				mem64[stack + frame.pt1] = a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				a4 = mem64[stack + frame.vt1]
				a5 = mem64[stack + frame.pt1]
				invoke _ct_x86_write_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				a4 = mem64[stack + frame.vt0]
				a5 = mem64[stack + frame.pt0]
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// cdq / cqo / cbw / cwde / cdqe
			a0 = mnem
			addr.near @a1, xm_cdq
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_cqo
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				// rdx (2) gets taint of rax (0)
				t0 = mem64[ct + CtState.gp_taint]
				t1 = t0
				t1 &= 1
				t0 &= ~4
				if t1 ~= 0 then
					t0 |= 4
				end
				mem64[ct + CtState.gp_taint] = t0
				t0 = mem64[ct + CtState.ptr_secret]
				t0 &= ~4
				mem64[ct + CtState.ptr_secret] = t0
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_cbw
			invoke sys.strcaseeq
			if r0 ~= 0 then
				// 16-bit partial write to ax: preserve gp_taint & ptr_secret on rax
				r0 = CT_OK
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_cwde
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_cdqe
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sx_ret
			end

			// div / idiv (VARIABLE-LATENCY DIVISION -> VIOLATED if any operand or rax/rdx tainted!)
			a0 = mnem
			addr.near @a1, xm_div
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_idiv
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a0 = 5
				t0 = mem64[ct + CtState.gp_taint]
				t0 &= a0
				t0 |= r1
				if t0 ~= 0 then
					addr.near @t0, m_ct_div
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sx_ret
				end
				a0 = -6
				t0 = mem64[ct + CtState.gp_taint]
				t0 &= a0
				mem64[ct + CtState.gp_taint] = t0
				t0 = mem64[ct + CtState.ptr_secret]
				t0 &= a0
				mem64[ct + CtState.ptr_secret] = t0
				t0 = 0
				mem8[ct + CtState.flags_taint] = t0
				r0 = CT_OK
				goto .sx_ret
			end

			// cmp / test / bt
			a0 = mnem
			addr.near @a1, xm_cmp
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_test
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_bt
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				t0 = mem64[stack + frame.vt0]
				t0 |= r1
				mem8[ct + CtState.flags_taint] = t0
				r0 = CT_OK
				goto .sx_ret
			end

			// xor / sub (check self-clearing `xor r, r` / `sub r, r`!)
			a0 = mnem
			addr.near @a1, xm_xor
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 0
				mem64[stack + frame.flag_tag] = t0
				goto .sx_self_clr
			end
			a0 = mnem
			addr.near @a1, xm_sub
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.flag_tag] = t0
				goto .sx_self_clr
			end
			goto .sx_not_self_clr
			.sx_self_clr:
			a0 = mem64[stack + frame.op0]
			a1 = mem64[stack + frame.op1]
			t0:32 = mem8[a0 + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					// ONLY treat as self-clearing when XO_RCLS == XR_GP32 || XR_GP64!
					t0 = smem8[a0 + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP64 then
						goto .sx_sc_cls_ok
					elseif t0 == x86_enc.XR_GP32 then
						goto .sx_sc_cls_ok
					end
					goto .sx_sc_not
					.sx_sc_cls_ok:
					t1 = smem8[a1 + x86_enc.XO_RCLS]
					if t0 == t1 then
						t0:32 = mem8[a0 + x86_enc.XO_RNUM]
						t1:32 = mem8[a1 + x86_enc.XO_RNUM]
						if t0 == t1 then
							// Self-clearing! Clear gp_taint, ptr_secret, ptr_stack, and flags_taint!
							a0 = pctx
							a1 = st
							a2 = mem64[stack + frame.op0]
							a3 = ct
							a4 = 0
							a5 = 0
							invoke _ct_x86_write_op
							t0 = 0
							mem8[ct + CtState.flags_taint] = t0
							goto .sx_ret
						end
					end
					.sx_sc_not:
				end
			end
			// Track `sub rsp, imm`
			t0 = mem64[stack + frame.flag_tag]
			if t0 == 1 then
				a0 = mem64[stack + frame.op0]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t1:32 = mem8[a0 + x86_enc.XO_RNUM]
					if t1 == 4 then
						a1 = mem64[stack + frame.op1]
						t0:32 = mem8[a1 + x86_enc.XO_KIND]
						if t0 == x86_enc.XOP_IMM then
							a0 = st
							a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
							invoke _ct_eval_disp
							if r1 ~= 0 then
								t0 = mem64[ct + CtState.sp_off]
								t0 -= r0
								mem64[ct + CtState.sp_off] = t0
							end
						end
					end
				end
			end
			// Non-self-clearing xor / sub: propagate ptr_secret & ptr_stack unconditionally!
			a0 = pctx
			a1 = st
			a2 = mem64[stack + frame.op0]
			a3 = ct
			invoke _ct_x86_read_op
			if r0 ~= CT_OK then
				goto .sx_ret
			end
			mem64[stack + frame.vt0] = r1
			mem64[stack + frame.pt0] = a3
			a0 = pctx
			a1 = st
			a2 = mem64[stack + frame.op1]
			a3 = ct
			invoke _ct_x86_read_op
			if r0 ~= CT_OK then
				goto .sx_ret
			end
			a4 = mem64[stack + frame.vt0]
			a4 |= r1
			a5 = mem64[stack + frame.pt0]
			a5 |= a3
			mem8[ct + CtState.flags_taint] = a4
			a0 = pctx
			a1 = st
			a2 = mem64[stack + frame.op0]
			a3 = ct
			invoke _ct_x86_write_op
			goto .sx_ret
			.sx_not_self_clr:

			// add (tracks `add rsp, imm` & `add r64, imm` for reg_sp_valid & propagates ptr_secret / ptr_stack!)
			a0 = mnem
			addr.near @a1, xm_add
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 0
				mem64[stack + frame.flag_tag] = t0
				a0 = mem64[stack + frame.op0]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t1:32 = mem8[a0 + x86_enc.XO_RNUM]
					if t1 == 4 then
						a1 = mem64[stack + frame.op1]
						t0:32 = mem8[a1 + x86_enc.XO_KIND]
						if t0 == x86_enc.XOP_IMM then
							a0 = st
							a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
							invoke _ct_eval_disp
							if r1 ~= 0 then
								t0 = mem64[ct + CtState.sp_off]
								t0 += r0
								mem64[ct + CtState.sp_off] = t0
							end
						end
					else
						t0 = smem8[a0 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP64 then
							a0 := t1
							invoke _ct_bit_mask
							t0 = mem64[ct + CtState.reg_sp_valid]
							t0 &= r0
							if t0 ~= 0 then
								a1 = mem64[stack + frame.op1]
								t0:32 = mem8[a1 + x86_enc.XO_KIND]
								if t0 == x86_enc.XOP_IMM then
									a0 = st
									a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
									invoke _ct_eval_disp
									if r1 ~= 0 then
										a1 := r0
										t0 = mem64[stack + frame.op0]
										t1:32 = mem8[t0 + x86_enc.XO_RNUM]
										t1 <<= 1
										t1 += ct
										t0:32 = mem16[t1 + CtState.reg_sp_off]
										t0 = sext16(t0)
										t0 += a1
										a1 = sext16(t0)
										if a1 == t0 then
											mem64[stack + frame.vt1] = t0
											t0 = 1
											mem64[stack + frame.flag_tag] = t0
										end
									end
								end
							end
						end
					end
				end
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				mem64[stack + frame.pt0] = a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 = mem64[stack + frame.vt0]
				a4 |= r1
				a5 = mem64[stack + frame.pt0]
				a5 |= a3
				mem8[ct + CtState.flags_taint] = a4
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				if r0 == CT_OK then
					t0 = mem64[stack + frame.flag_tag]
					if t0 ~= 0 then
						a1 = mem64[stack + frame.vt1]
						t0 = mem64[stack + frame.op0]
						t0:32 = mem8[t0 + x86_enc.XO_RNUM]
						a0 := t0
						t0 <<= 1
						t0 += ct
						mem16[t0 + CtState.reg_sp_off] = a1:32
						invoke _ct_bit_mask
						t1 = mem64[ct + CtState.reg_sp_valid]
						t1 |= r0
						mem64[ct + CtState.reg_sp_valid] = t1
					end
					r0 = CT_OK
				end
				goto .sx_ret
			end

			// adc / sbb (constant-time carry arithmetic; reads flags_taint!)
			a0 = mnem
			addr.near @a1, xm_adc
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_sbb
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				mem64[stack + frame.pt0] = a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 = mem64[stack + frame.vt0]
				a4 |= r1
				t0:32 = mem8[ct + CtState.flags_taint]
				a4 |= t0
				mem8[ct + CtState.flags_taint] = a4
				a5 = mem64[stack + frame.pt0]
				a5 |= a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// Binary flag-setting ALU: and, or, shl, sal, shr, sar, rol, ror, bts, btr, btc
			a0 = mnem
			addr.near @a1, xm_and
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_or
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_shl
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_sal
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_shr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_sar
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_rol
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_ror
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_bts
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_btr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_btc
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				mem64[stack + frame.pt0] = a3
				if nops >=u 2 then
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op1]
					a3 = ct
					invoke _ct_x86_read_op
					if r0 ~= CT_OK then
						goto .sx_ret
					end
					a4 = mem64[stack + frame.vt0]
					a4 |= r1
					a5 = mem64[stack + frame.pt0]
					a5 |= a3
				else
					a4 = mem64[stack + frame.vt0]
					a5 = mem64[stack + frame.pt0]
				end
				mem8[ct + CtState.flags_taint] = a4
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// shld / shrd (3 operands)
			a0 = mnem
			addr.near @a1, xm_shld
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_shrd
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				mem64[stack + frame.vt0] = r1
				mem64[stack + frame.pt0] = a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				t0 = mem64[stack + frame.vt0]
				t0 |= r1
				mem64[stack + frame.vt0] = t0
				t0 = mem64[stack + frame.pt0]
				t0 |= a3
				mem64[stack + frame.pt0] = t0
				if nops >=u 3 then
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op2]
					a3 = ct
					invoke _ct_x86_read_op
					if r0 ~= CT_OK then
						goto .sx_ret
					end
					t0 = mem64[stack + frame.vt0]
					t0 |= r1
					mem64[stack + frame.vt0] = t0
					t0 = mem64[stack + frame.pt0]
					t0 |= a3
					mem64[stack + frame.pt0] = t0
				end
				a4 = mem64[stack + frame.vt0]
				mem8[ct + CtState.flags_taint] = a4
				a5 = mem64[stack + frame.pt0]
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// imul (1, 2, or 3 operands)
			a0 = mnem
			addr.near @a1, xm_imul
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if nops == 1 then
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op0]
					a3 = ct
					invoke _ct_x86_read_op
					if r0 ~= CT_OK then
						goto .sx_ret
					end
					t1 = mem64[ct + CtState.gp_taint]
					t0 = t1
					t0 &= 1
					t0 |= r1
					a0 = -6
					a1 = 5
					t1 &= a0
					if t0 ~= 0 then
						t1 |= a1
					end
					mem64[ct + CtState.gp_taint] = t1
					t1 = mem64[ct + CtState.ptr_secret]
					t1 &= a0
					mem64[ct + CtState.ptr_secret] = t1
					mem8[ct + CtState.flags_taint] = t0
					r0 = CT_OK
					goto .sx_ret
				elseif nops == 2 then
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op0]
					a3 = ct
					invoke _ct_x86_read_op
					if r0 ~= CT_OK then
						goto .sx_ret
					end
					mem64[stack + frame.vt0] = r1
					mem64[stack + frame.pt0] = a3
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op1]
					a3 = ct
					invoke _ct_x86_read_op
					if r0 ~= CT_OK then
						goto .sx_ret
					end
					a4 = mem64[stack + frame.vt0]
					a4 |= r1
					mem8[ct + CtState.flags_taint] = a4
					a5 = mem64[stack + frame.pt0]
					a5 |= a3
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op0]
					a3 = ct
					invoke _ct_x86_write_op
					goto .sx_ret
				else
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op1]
					a3 = ct
					invoke _ct_x86_read_op
					if r0 ~= CT_OK then
						goto .sx_ret
					end
					a4 := r1
					mem8[ct + CtState.flags_taint] = a4
					a5 := a3
					a0 = pctx
					a1 = st
					a2 = mem64[stack + frame.op0]
					a3 = ct
					invoke _ct_x86_write_op
					goto .sx_ret
				end
			end

			// mul (1-op unsigned multiply: rdx:rax = rax * op0)
			a0 = mnem
			addr.near @a1, xm_mul
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				t1 = mem64[ct + CtState.gp_taint]
				t0 = t1
				t0 &= 1
				t0 |= r1
				a0 = -6
				a1 = 5
				t1 &= a0
				if t0 ~= 0 then
					t1 |= a1
				end
				mem64[ct + CtState.gp_taint] = t1
				t1 = mem64[ct + CtState.ptr_secret]
				t1 &= a0
				mem64[ct + CtState.ptr_secret] = t1
				mem8[ct + CtState.flags_taint] = t0
				r0 = CT_OK
				goto .sx_ret
			end

			// Unary flag-setting: inc/dec preserve CF (OR into flags_taint); neg overwrites all flags
			a0 = mnem
			addr.near @a1, xm_inc
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_dec
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 := r1
				t0 = mem8[ct + CtState.flags_taint]
				t0 |= a4
				mem8[ct + CtState.flags_taint] = t0
				a5 := a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, xm_neg
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 := r1
				mem8[ct + CtState.flags_taint] = a4
				a5 := a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// Unary flag-preserving: not, bswap
			a0 = mnem
			addr.near @a1, xm_not
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_bswap
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 := r1
				a5 := a3
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// Bit-scan / bit-count: bsf, bsr, lzcnt, tzcnt, popcnt
			a0 = mnem
			addr.near @a1, xm_bsf
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_bsr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_lzcnt
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_tzcnt
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, xm_popcnt
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_x86_read_op
				if r0 ~= CT_OK then
					goto .sx_ret
				end
				a4 := r1
				mem8[ct + CtState.flags_taint] = a4
				a5 = 0
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op0]
				a3 = ct
				invoke _ct_x86_write_op
				goto .sx_ret
			end

			// Fail closed on unmodeled x86-64 instruction
			addr.near @t0, m_ct_unmod
			mem64[pctx + verify.ProveCtx.detail] = t0
			t0 = mem64[st + sapphire.SN_LINE]
			mem64[pctx + verify.ProveCtx.fail_line] = t0
			r0 = CT_UNPROVEN
			.sx_ret:
		end
		ret
	end

// ============================================================================
// AArch64 Constant-Time Transfer Function
// ============================================================================

align 4
// _ct_a64_read_reg(arg0=A64Op*, arg1=CtState*) -> ret0=vt(0/1), ret1=flags_p(bit0=ptr_secret, bit1=ptr_stack)
_ct_a64_read_reg:
	do
		let op @ abi.arg0, ct @ abi.arg1, num @ abi.arg2, ps @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		t0:32 = mem16[op + a64_enc.AO_KIND]
		if t0 ~= a64_enc.AOP_REG then
			r0 = 0
			r1 = 0
			ret
		end
		t1:32 = mem16[op + a64_enc.AO_A]
		if t1 == a64_enc.RCLS_SP then
			r0 = 0
			r1 = 2
			ret
		end
		if t1 == a64_enc.RCLS_X then
			goto .arr_gp
		elseif t1 == a64_enc.RCLS_W then
			goto .arr_gp
		end
		r0 = 0
		r1 = 0
		ret
		.arr_gp:
		num = mem64[op + a64_enc.AO_B]
		if num >=u 31 then
			// xzr / wzr -> always untainted
			r0 = 0
			r1 = 0
			ret
		end
		t0 = mem64[ct + CtState.gp_taint]
		t1 = mem64[ct + CtState.ptr_secret]
		ps = mem64[ct + CtState.ptr_stack]
		if_arch aarch64
			lsr @t0, @t0, @num
			lsr @t1, @t1, @num
			lsr @ps, @ps, @num
		elseif_arch x86
			mov rcx, @num
			shr @t0, cl
			shr @t1, cl
			shr @ps, cl
		end
		t0 &= 1
		t1 &= 1
		ps &= 1
		ps <<= 1
		t1 |= ps
		r0 := t0
		r1 := t1
		ret
	end

align 4
// _ct_a64_write_reg(arg0=A64Op*, arg1=CtState*, arg2=vt(0/1), arg3=flags_p)
_ct_a64_write_reg:
	do
		let op @ abi.arg0, ct @ abi.arg1, vt @ abi.arg2, pt @ abi.arg3, bit @ abi.arg4, fp_s @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		fp_s := pt
		t0:32 = mem16[op + a64_enc.AO_KIND]
		if t0 ~= a64_enc.AOP_REG then
			ret
		end
		t1:32 = mem16[op + a64_enc.AO_A]
		if t1 ~= a64_enc.RCLS_X then
			if t1 ~= a64_enc.RCLS_W then
				ret
			end
		end
		t0 = mem64[op + a64_enc.AO_B]
		if t0 >=u 31 then
			ret
		end
		bit = 1
		if_arch aarch64
			lsl @bit, @bit, @t0
		elseif_arch x86
			mov rcx, @t0
			shl @bit, cl
		end
		t1 = bit
		t1 = ~t1
		t0 = mem64[ct + CtState.gp_taint]
		t0 &= t1
		if vt ~= 0 then
			t0 |= bit
		end
		mem64[ct + CtState.gp_taint] = t0
		t0 = mem64[ct + CtState.ptr_secret]
		t0 &= t1
		op = fp_s
		op &= 1
		if op ~= 0 then
			t0 |= bit
		end
		mem64[ct + CtState.ptr_secret] = t0
		t0 = mem64[ct + CtState.ptr_stack]
		t0 &= t1
		op = fp_s
		op &= 2
		if op ~= 0 then
			t0 |= bit
		end
		mem64[ct + CtState.ptr_stack] = t0
		t0 = mem64[ct + CtState.reg_sp_valid]
		t0 &= t1
		mem64[ct + CtState.reg_sp_valid] = t0
		ret
	end

align 4
// _ct_a64_check_mem(arg0=ProveCtx*, arg1=Stmt*, arg2=A64Op*, arg3=CtState*)
// -> ret0=CT_*, ret1=is_stk(1/0), arg2=eff_sp_off, arg3=mem_flags(bit0=is_sec_val, bit1=is_sec_ptr, bit2=touches_stack)
_ct_a64_check_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, st @ abi.s1, op @ abi.s2, ct @ abi.s3, mflg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_stk: u64, eff_off: u64, mode: u64, bnum: u64), align 16
			pctx = a0
			st = a1
			op = a2
			ct = a3
			mflg = 0
			t0 = 0
			mem64[stack + frame.is_stk] = t0
			mem64[stack + frame.eff_off] = t0

			t0:32 = mem16[op + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_MEM then
				// PC-relative literal load (AOP_IMM)
				t0:32 = mem8[ct + CtState.mem_tainted]
				if t0:32 ~= 0 then
					mflg |= 1
				end
				t0:32 = mem8[ct + CtState.mem_has_ptr_secret]
				if t0:32 ~= 0 then
					mflg |= 2
				end
				r0 = CT_OK
				r1 = 0
				a2 = 0
				a3 = mflg
				goto .acm_ret
			end

			t0:32 = mem16[op + a64_enc.AO_A]
			mem64[stack + frame.mode] = t0
			t1 = mem64[op + a64_enc.AO_B]
			mem64[stack + frame.bnum] = t1

			// Check base register taint
			if t1 <u 31 then
				a0 := t1
				invoke _ct_bit_mask
				a1 = mem64[ct + CtState.gp_taint]
				a1 &= r0
				if a1 ~= 0 then
					addr.near @t0, m_ct_memaddr
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					r1 = 0
					a2 = 0
					a3 = 0
					goto .acm_ret
				end
				a1 = mem64[ct + CtState.ptr_secret]
				a1 &= r0
				if a1 ~= 0 then
					mflg |= 1
				end
				a1 = mem64[ct + CtState.ptr_stack]
				a1 &= r0
				if a1 ~= 0 then
					mflg |= 4
				end
			else
				// bnum == 31 -> sp
				mflg |= 4
			end

			// Check index register taint (AMEM_REG / AMEM_POST_REG)
			t0 = mem64[stack + frame.mode]
			if t0 == a64_enc.AMEM_REG then
				goto .acm_idx
			elseif t0 == a64_enc.AMEM_POST_REG then
				goto .acm_idx
			end
			goto .acm_stk
			.acm_idx:
			t1:32 = mem8[op + a64_enc.AO_D]
			if t1 <u 31 then
				a0 := t1
				invoke _ct_bit_mask
				a1 = mem64[ct + CtState.gp_taint]
				a1 &= r0
				if a1 ~= 0 then
					addr.near @t0, m_ct_memaddr
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					r1 = 0
					a2 = 0
					a3 = 0
					goto .acm_ret
				end
				a1 = mem64[ct + CtState.ptr_secret]
				a1 &= r0
				if a1 ~= 0 then
					mflg |= 1
				end
				a1 = mem64[ct + CtState.ptr_stack]
				a1 &= r0
				if a1 ~= 0 then
					mflg |= 4
				end
			end
			goto .acm_done

			.acm_stk:
			t1 = mem64[stack + frame.bnum]
			if t1 == 31 then
				a0 = st
				a1 = mem64[op + a64_enc.AO_E]
				invoke _ct_eval_disp
				if r1 ~= 0 then
					t0 = mem64[stack + frame.mode]
					t1 = mem64[ct + CtState.sp_off]
					if t0 == a64_enc.AMEM_PRE then
						t1 += r0
						mem64[ct + CtState.sp_off] = t1
						mem64[stack + frame.eff_off] = t1
					elseif t0 == a64_enc.AMEM_POST then
						mem64[stack + frame.eff_off] = t1
						t1 += r0
						mem64[ct + CtState.sp_off] = t1
					else
						t1 += r0
						mem64[stack + frame.eff_off] = t1
					end
					t0 = 1
					mem64[stack + frame.is_stk] = t0
				end
			else
				a0 := t1
				invoke _ct_bit_mask
				t0 = mem64[ct + CtState.reg_sp_valid]
				t0 &= r0
				if t0 ~= 0 then
					t0 = mem64[stack + frame.mode]
					if t0 ~= a64_enc.AMEM_PRE then
						if t0 ~= a64_enc.AMEM_POST then
							a0 = st
							a1 = mem64[op + a64_enc.AO_E]
							invoke _ct_eval_disp
							if r1 ~= 0 then
								t1 = mem64[stack + frame.bnum]
								t1 <<= 1
								t1 += ct
								t0:32 = mem16[t1 + CtState.reg_sp_off]
								t0 = sext16(t0)
								t0 += r0
								mem64[stack + frame.eff_off] = t0
								t0 = 1
								mem64[stack + frame.is_stk] = t0
							end
						end
					end
				end
			end

			.acm_done:
			t0 = mem64[stack + frame.is_stk]
			if t0 == 0 then
				t0:32 = mem8[ct + CtState.mem_tainted]
				if t0:32 ~= 0 then
					mflg |= 1
				end
				t0:32 = mem8[ct + CtState.mem_has_ptr_secret]
				if t0:32 ~= 0 then
					mflg |= 2
				end
				t0 = mflg
				t0 &= 4
				if t0 ~= 0 then
					t1 = mem64[ct + CtState.stack_taint + 0]
					t0 = mem64[ct + CtState.stack_taint + 8]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_taint + 16]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_taint + 24]
					t1 |= t0
					if t1 ~= 0 then
						mflg |= 1
					end
					t1 = mem64[ct + CtState.stack_ptr_secret + 0]
					t0 = mem64[ct + CtState.stack_ptr_secret + 8]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_ptr_secret + 16]
					t1 |= t0
					t0 = mem64[ct + CtState.stack_ptr_secret + 24]
					t1 |= t0
					if t1 ~= 0 then
						mflg |= 2
					end
				end
			end
			r0 = CT_OK
			r1 = mem64[stack + frame.is_stk]
			a2 = mem64[stack + frame.eff_off]
			a3 = mflg
			.acm_ret:
		end
		ret
	end

align 4
// _ct_step_a64(arg0=ProveCtx*, arg1=Stmt*, arg2=A64Insn*, arg3=CtState*) -> ret0=CT_*
_ct_step_a64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, st @ abi.s1, mnem @ abi.s2, ct @ abi.s3, nops @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op0: u64, op1: u64, op2: u64, op3: u64, vt1: u64, pt1: u64, vt2: u64, pt2: u64, sets_f: u64, is_sub: u64, eff_off: u64), align 16
			pctx = a0
			st = a1
			ct = a3
			mnem = mem64[a2 + a64_enc.AI_MNEM]
			nops = mem64[a2 + a64_enc.AI_NOPS]
			t0 = a2
			t0 += a64_enc.AI_OPS
			mem64[stack + frame.op0] = t0
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.op1] = t0
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.op2] = t0
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.op3] = t0

			// NOP / barrier / ret / direct b
			a0 = mnem
			addr.near @a1, am_nop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_ret
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_b
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_dmb
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_dsb
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_isb
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_yield
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				r0 = CT_OK
				goto .sa_ret
			end

			// br / blr (indirect control flow)
			a0 = mnem
			addr.near @a1, am_br
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_blr
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				if r0 ~= 0 then
					addr.near @t0, m_ct_indir
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sa_ret
				end
				addr.near @t0, m_ct_indir_unp
				mem64[pctx + verify.ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + verify.ProveCtx.fail_line] = t0
				r0 = CT_UNPROVEN
				goto .sa_ret
			end

			// bl (direct call)
			a0 = mnem
			addr.near @a1, am_bl
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = mem64[stack + frame.op0]
				a3 = mem64[a2 + a64_enc.AO_E]
				a0 = pctx
				a1 = st
				a2 = ct
				invoke _ct_handle_direct_call
				goto .sa_ret
			end

			// b.<cc>
			a0 = mnem
			addr.near @a1, am_bdot
			invoke advise.str_has_prefix
			if r0 ~= 0 then
				t0:32 = mem8[ct + CtState.flags_taint]
				if t0:32 ~= 0 then
					addr.near @t0, m_ct_branch
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sa_ret
				end
				r0 = CT_OK
				goto .sa_ret
			end

			// cbz / cbnz / tbz / tbnz
			a0 = mnem
			addr.near @a1, am_cbz
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_cbnz
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_tbz
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_tbnz
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				if r0 ~= 0 then
					addr.near @t0, m_ct_branch
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sa_ret
				end
				r0 = CT_OK
				goto .sa_ret
			end

			// Single-register loads: ldr, ldrb, ldrh, ldrsb, ldrsh, ldrsw, ldur*, ldar*, ldxr, ldaxr
			a0 = mnem
			addr.near @a1, am_ldr
			invoke advise.str_has_prefix
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ldur
				invoke advise.str_has_prefix
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ldar
				invoke advise.str_has_prefix
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ldxr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ldaxr
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_a64_check_mem
				if r0 ~= CT_OK then
					goto .sa_ret
				end
				if r1 ~= 0 then
					a0 = ct
					a1 := a2
					invoke _ct_stack_get
					a3 := r1
					a2 := r0
				else
					t0 = a3
					t0 &= 1
					t1 = a3
					t1 >>= 1
					t1 &= 1
					a2 := t0
					a3 := t1
				end
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// Pair loads: ldp, ldpsw
			a0 = mnem
			addr.near @a1, am_ldp
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ldpsw
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op2]
				a3 = ct
				invoke _ct_a64_check_mem
				if r0 ~= CT_OK then
					goto .sa_ret
				end
				if r1 ~= 0 then
					mem64[stack + frame.eff_off] = a2
					a0 = ct
					a1 := a2
					invoke _ct_stack_get
					mem64[stack + frame.vt1] = r0
					mem64[stack + frame.pt1] = r1
					a0 = ct
					a1 = mem64[stack + frame.eff_off]
					a1 += 8
					invoke _ct_stack_get
					mem64[stack + frame.vt2] = r0
					mem64[stack + frame.pt2] = r1
				else
					t0 = a3
					t0 &= 1
					t1 = a3
					t1 >>= 1
					t1 &= 1
					mem64[stack + frame.vt1] = t0
					mem64[stack + frame.vt2] = t0
					mem64[stack + frame.pt1] = t1
					mem64[stack + frame.pt2] = t1
				end
				a0 = mem64[stack + frame.op0]
				a1 = ct
				a2 = mem64[stack + frame.vt1]
				a3 = mem64[stack + frame.pt1]
				invoke _ct_a64_write_reg
				a0 = mem64[stack + frame.op1]
				a1 = ct
				a2 = mem64[stack + frame.vt2]
				a3 = mem64[stack + frame.pt2]
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// Single-register stores: str, strb, strh, stur*, stlr* (MONOTONIC stack_taint & stack_ptr_secret!)
			a0 = mnem
			addr.near @a1, am_str
			invoke advise.str_has_prefix
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_stur
				invoke advise.str_has_prefix
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_stlr
				invoke advise.str_has_prefix
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				t0 = r1
				t0 &= 1
				mem64[stack + frame.pt1] = t0
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op1]
				a3 = ct
				invoke _ct_a64_check_mem
				if r0 ~= CT_OK then
					goto .sa_ret
				end
				if r1 ~= 0 then
					mem64[stack + frame.eff_off] = a2
					// Full 64-bit store only for exact str/stur/stlr with X register
					a0 = mnem
					addr.near @a1, am_str
					invoke sys.strcaseeq
					if r0 == 0 then
						a0 = mnem
						addr.near @a1, am_stur
						invoke sys.strcaseeq
					end
					if r0 == 0 then
						a0 = mnem
						addr.near @a1, am_stlr
						invoke sys.strcaseeq
					end
					a4 = 0
					if r0 ~= 0 then
						t0 = mem64[stack + frame.op0]
						t1:32 = mem16[t0 + a64_enc.AO_A]
						if t1 == a64_enc.RCLS_X then
							a4 = 1
						end
					end
					a0 = ct
					a1 = mem64[stack + frame.eff_off]
					a2 = mem64[stack + frame.vt1]
					a3 = mem64[stack + frame.pt1]
					invoke _ct_stack_set
				else
					// a3 = mflg from _ct_a64_check_mem (bit 2 = touches_stack)
					t1 = a3
					t1 &= 4
					t0 = mem64[stack + frame.vt1]
					if t0 ~= 0 then
						a0 = 1
						mem8[ct + CtState.mem_tainted] = a0
						if t1 ~= 0 then
							mem8[ct + CtState.stack_aliased] = a0
							a0 = -1
							mem64[ct + CtState.stack_taint + 0] = a0
							mem64[ct + CtState.stack_taint + 8] = a0
							mem64[ct + CtState.stack_taint + 16] = a0
							mem64[ct + CtState.stack_taint + 24] = a0
						end
					end
					t0 = mem64[stack + frame.pt1]
					if t0 ~= 0 then
						a0 = 1
						mem8[ct + CtState.mem_has_ptr_secret] = a0
						if t1 ~= 0 then
							mem8[ct + CtState.stack_aliased] = a0
							a0 = -1
							mem64[ct + CtState.stack_ptr_secret + 0] = a0
							mem64[ct + CtState.stack_ptr_secret + 8] = a0
							mem64[ct + CtState.stack_ptr_secret + 16] = a0
							mem64[ct + CtState.stack_ptr_secret + 24] = a0
						end
					end
				end
				r0 = CT_OK
				goto .sa_ret
			end

			// Pair store: stp (MONOTONIC stack_taint & stack_ptr_secret!)
			a0 = mnem
			addr.near @a1, am_stp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				t0 = r1
				t0 &= 1
				mem64[stack + frame.pt1] = t0
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt2] = r0
				t0 = r1
				t0 &= 1
				mem64[stack + frame.pt2] = t0
				a0 = pctx
				a1 = st
				a2 = mem64[stack + frame.op2]
				a3 = ct
				invoke _ct_a64_check_mem
				if r0 ~= CT_OK then
					goto .sa_ret
				end
				if r1 ~= 0 then
					mem64[stack + frame.eff_off] = a2
					t0 = mem64[stack + frame.op0]
					t1:32 = mem16[t0 + a64_enc.AO_A]
					a4 = 0
					if t1 == a64_enc.RCLS_X then
						a4 = 1
					end
					a0 = ct
					a1 = mem64[stack + frame.eff_off]
					a2 = mem64[stack + frame.vt1]
					a3 = mem64[stack + frame.pt1]
					invoke _ct_stack_set
					t0 = mem64[stack + frame.op0]
					t1:32 = mem16[t0 + a64_enc.AO_A]
					a4 = 0
					if t1 == a64_enc.RCLS_X then
						a4 = 1
					end
					a0 = ct
					a1 = mem64[stack + frame.eff_off]
					a1 += 8
					a2 = mem64[stack + frame.vt2]
					a3 = mem64[stack + frame.pt2]
					invoke _ct_stack_set
				else
					// a3 = mflg from _ct_a64_check_mem (bit 2 = touches_stack)
					t1 = a3
					t1 &= 4
					t0 = mem64[stack + frame.vt1]
					a0 = mem64[stack + frame.vt2]
					t0 |= a0
					if t0 ~= 0 then
						a0 = 1
						mem8[ct + CtState.mem_tainted] = a0
						if t1 ~= 0 then
							mem8[ct + CtState.stack_aliased] = a0
							a0 = -1
							mem64[ct + CtState.stack_taint + 0] = a0
							mem64[ct + CtState.stack_taint + 8] = a0
							mem64[ct + CtState.stack_taint + 16] = a0
							mem64[ct + CtState.stack_taint + 24] = a0
						end
					end
					t0 = mem64[stack + frame.pt1]
					a0 = mem64[stack + frame.pt2]
					t0 |= a0
					if t0 ~= 0 then
						a0 = 1
						mem8[ct + CtState.mem_has_ptr_secret] = a0
						if t1 ~= 0 then
							mem8[ct + CtState.stack_aliased] = a0
							a0 = -1
							mem64[ct + CtState.stack_ptr_secret + 0] = a0
							mem64[ct + CtState.stack_ptr_secret + 8] = a0
							mem64[ct + CtState.stack_ptr_secret + 16] = a0
							mem64[ct + CtState.stack_ptr_secret + 24] = a0
						end
					end
				end
				r0 = CT_OK
				goto .sa_ret
			end

			// mov / movz / movn / adr / adrp / movk
			a0 = mnem
			addr.near @a1, am_mov
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 := r1
				a2 := r0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				// Propagate exact sp-relative offset on `mov xD, xS` or `mov xD, sp`
				t0 = mem64[stack + frame.op0]
				t1:32 = mem16[t0 + a64_enc.AO_A]
				if t1 == a64_enc.RCLS_X then
					a2 = mem64[stack + frame.op1]
					t1:32 = mem16[a2 + a64_enc.AO_A]
					if t1 == a64_enc.RCLS_SP then
						t0 = mem64[ct + CtState.sp_off]
						goto .sa_mov_set_sp
					elseif t1 == a64_enc.RCLS_X then
						a0 = mem64[a2 + a64_enc.AO_B]
						if a0 <u 31 then
							invoke _ct_bit_mask
							t1 = mem64[ct + CtState.reg_sp_valid]
							t1 &= r0
							if t1 ~= 0 then
								a2 = mem64[stack + frame.op1]
								t1 = mem64[a2 + a64_enc.AO_B]
								t1 <<= 1
								t1 += ct
								t0:32 = mem16[t1 + CtState.reg_sp_off]
								t0 = sext16(t0)
								.sa_mov_set_sp:
								a1 = sext16(t0)
								if a1 == t0 then
									t0 = mem64[stack + frame.op0]
									t0 = mem64[t0 + a64_enc.AO_B]
									if t0 <u 31 then
										a0 := t0
										t0 <<= 1
										t0 += ct
										mem16[t0 + CtState.reg_sp_off] = a1:32
										invoke _ct_bit_mask
										t1 = mem64[ct + CtState.reg_sp_valid]
										t1 |= r0
										mem64[ct + CtState.reg_sp_valid] = t1
									end
								end
							end
						end
					end
				end
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_movz
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_movn
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_adr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_adrp
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				a2 = 0
				a3 = 0
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_movk
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 := r1
				a2 := r0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// udiv / sdiv (VARIABLE-LATENCY DIVISION -> VIOLATED if either operand tainted!)
			a0 = mnem
			addr.near @a1, am_udiv
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sdiv
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				a0 = mem64[stack + frame.op2]
				a1 = ct
				invoke _ct_a64_read_reg
				t0 = mem64[stack + frame.vt1]
				t0 |= r0
				if t0 ~= 0 then
					addr.near @t0, m_ct_div
					mem64[pctx + verify.ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + verify.ProveCtx.fail_line] = t0
					r0 = CT_VIOLATED
					goto .sa_ret
				end
				a0 = mem64[stack + frame.op0]
				a1 = ct
				a2 = 0
				a3 = 0
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// cmp / cmn / tst
			a0 = mnem
			addr.near @a1, am_cmp
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_cmn
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_tst
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				t0 = mem64[stack + frame.vt1]
				t0 |= r0
				mem8[ct + CtState.flags_taint] = t0
				r0 = CT_OK
				goto .sa_ret
			end

			// ccmp / ccmn
			a0 = mnem
			addr.near @a1, am_ccmp
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ccmn
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				t0 = mem64[stack + frame.vt1]
				t0 |= r0
				t1:32 = mem8[ct + CtState.flags_taint]
				t0 |= t1
				mem8[ct + CtState.flags_taint] = t0
				r0 = CT_OK
				goto .sa_ret
			end

			// Conditional select (constant-time!): csel, csinc, csinv, csneg
			a0 = mnem
			addr.near @a1, am_csel
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_csinc
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_csinv
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_csneg
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				mem64[stack + frame.pt1] = r1
				a0 = mem64[stack + frame.op2]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 = mem64[stack + frame.pt1]
				a3 |= r1
				a2 = mem64[stack + frame.vt1]
				a2 |= r0
				t0:32 = mem8[ct + CtState.flags_taint]
				a2 |= t0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// cinc / cinv / cneg (2 regs + cond)
			a0 = mnem
			addr.near @a1, am_cinc
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_cinv
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_cneg
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 := r1
				a2 := r0
				t0:32 = mem8[ct + CtState.flags_taint]
				a2 |= t0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// cset / csetm (1 reg + cond)
			a0 = mnem
			addr.near @a1, am_cset
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_csetm
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a2:32 = mem8[ct + CtState.flags_taint]
				a0 = mem64[stack + frame.op0]
				a1 = ct
				a3 = 0
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// add / adds / sub / subs (tracks sp_off, self-clearing sub/subs, ptr_secret propagation!)
			t0 = 0
			mem64[stack + frame.sets_f] = t0
			mem64[stack + frame.is_sub] = t0
			a0 = mnem
			addr.near @a1, am_add
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .sa_addsub
			end
			a0 = mnem
			addr.near @a1, am_adds
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.sets_f] = t0
				goto .sa_addsub
			end
			a0 = mnem
			addr.near @a1, am_sub
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.is_sub] = t0
				goto .sa_addsub
			end
			a0 = mnem
			addr.near @a1, am_subs
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.sets_f] = t0
				mem64[stack + frame.is_sub] = t0
				goto .sa_addsub
			end
			goto .sa_not_addsub

			.sa_addsub:
			// Track `add/sub sp, sp, #imm`
			a0 = mem64[stack + frame.op0]
			t0:32 = mem16[a0 + a64_enc.AO_A]
			if t0 == a64_enc.RCLS_SP then
				a1 = mem64[stack + frame.op1]
				t1:32 = mem16[a1 + a64_enc.AO_A]
				if t1 == a64_enc.RCLS_SP then
					a2 = mem64[stack + frame.op2]
					t0:32 = mem16[a2 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_IMM then
						a0 = st
						a1 = mem64[a2 + a64_enc.AO_E]
						invoke _ct_eval_disp
						if r1 ~= 0 then
							t0 = mem64[ct + CtState.sp_off]
							t1 = mem64[stack + frame.is_sub]
							if t1 ~= 0 then
								t0 -= r0
							else
								t0 += r0
							end
							mem64[ct + CtState.sp_off] = t0
						end
					end
				end
			end
			// Self-clearing `sub/subs rd, rn, rn` (no shift)
			t0 = mem64[stack + frame.is_sub]
			if t0 ~= 0 then
				if nops == 3 then
					a0 = mem64[stack + frame.op1]
					a1 = mem64[stack + frame.op2]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t1:32 = mem16[a1 + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							t0 = mem64[a0 + a64_enc.AO_B]
							t1 = mem64[a1 + a64_enc.AO_B]
							if t0 == t1 then
								a0 = mem64[stack + frame.op0]
								a1 = ct
								a2 = 0
								a3 = 0
								invoke _ct_a64_write_reg
								t0 = mem64[stack + frame.sets_f]
								if t0 ~= 0 then
									t1 = 0
									mem8[ct + CtState.flags_taint] = t1
								end
								r0 = CT_OK
								goto .sa_ret
							end
						end
					end
				end
			end
			// Compute exact sp-relative offset BEFORE _ct_a64_write_reg clears reg_sp_valid[op0] (handles op0 == op1!)
			t0 = 0
			mem64[stack + frame.vt2] = t0
			t0 = mem64[stack + frame.op0]
			t1:32 = mem16[t0 + a64_enc.AO_A]
			if t1 == a64_enc.RCLS_X then
				a2 = mem64[stack + frame.op2]
				t1:32 = mem16[a2 + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_IMM then
					a0 = st
					a1 = mem64[a2 + a64_enc.AO_E]
					invoke _ct_eval_disp
					if r1 ~= 0 then
						t1 = mem64[stack + frame.is_sub]
						if t1 ~= 0 then
							t1 = 0
							t1 -= r0
							r0 := t1
						end
						mem64[stack + frame.eff_off] = r0
						a2 = mem64[stack + frame.op1]
						t1:32 = mem16[a2 + a64_enc.AO_A]
						if t1 == a64_enc.RCLS_SP then
							t0 = mem64[ct + CtState.sp_off]
							t1 = mem64[stack + frame.eff_off]
							t0 += t1
							goto .sa_add_chk_sp
						elseif t1 == a64_enc.RCLS_X then
							a0 = mem64[a2 + a64_enc.AO_B]
							if a0 <u 31 then
								invoke _ct_bit_mask
								t1 = mem64[ct + CtState.reg_sp_valid]
								t1 &= r0
								if t1 ~= 0 then
									a2 = mem64[stack + frame.op1]
									t1 = mem64[a2 + a64_enc.AO_B]
									t1 <<= 1
									t1 += ct
									t0:32 = mem16[t1 + CtState.reg_sp_off]
									t0 = sext16(t0)
									t1 = mem64[stack + frame.eff_off]
									t0 += t1
									.sa_add_chk_sp:
									a1 = sext16(t0)
									if a1 == t0 then
										mem64[stack + frame.eff_off] = t0
										t0 = 1
										mem64[stack + frame.vt2] = t0
									end
								end
							end
						end
					end
				end
			end
			a0 = mem64[stack + frame.op1]
			a1 = ct
			invoke _ct_a64_read_reg
			mem64[stack + frame.vt1] = r0
			mem64[stack + frame.pt1] = r1
			a0 = mem64[stack + frame.op2]
			a1 = ct
			invoke _ct_a64_read_reg
			a3 = mem64[stack + frame.pt1]
			a3 |= r1
			a2 = mem64[stack + frame.vt1]
			a2 |= r0
			t0 = mem64[stack + frame.sets_f]
			if t0 ~= 0 then
				mem8[ct + CtState.flags_taint] = a2
			end
			a0 = mem64[stack + frame.op0]
			a1 = ct
			invoke _ct_a64_write_reg
			t0 = mem64[stack + frame.vt2]
			if t0 ~= 0 then
				a1 = mem64[stack + frame.eff_off]
				t0 = mem64[stack + frame.op0]
				t0 = mem64[t0 + a64_enc.AO_B]
				if t0 <u 31 then
					a0 := t0
					t0 <<= 1
					t0 += ct
					mem16[t0 + CtState.reg_sp_off] = a1:32
					invoke _ct_bit_mask
					t1 = mem64[ct + CtState.reg_sp_valid]
					t1 |= r0
					mem64[ct + CtState.reg_sp_valid] = t1
				end
			end
			r0 = CT_OK
			goto .sa_ret
			.sa_not_addsub:

			// eor (self-clearing `eor rd, rn, rn`!)
			a0 = mnem
			addr.near @a1, am_eor
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if nops == 3 then
					a0 = mem64[stack + frame.op1]
					a1 = mem64[stack + frame.op2]
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t1:32 = mem16[a1 + a64_enc.AO_KIND]
						if t1 == a64_enc.AOP_REG then
							t0 = mem64[a0 + a64_enc.AO_B]
							t1 = mem64[a1 + a64_enc.AO_B]
							if t0 == t1 then
								a0 = mem64[stack + frame.op0]
								a1 = ct
								a2 = 0
								a3 = 0
								invoke _ct_a64_write_reg
								r0 = CT_OK
								goto .sa_ret
							end
						end
					end
				end
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				mem64[stack + frame.pt1] = r1
				a0 = mem64[stack + frame.op2]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 = mem64[stack + frame.pt1]
				a3 |= r1
				a2 = mem64[stack + frame.vt1]
				a2 |= r0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// adc / adcs / sbc / sbcs (constant-time carry arithmetic!)
			t0 = 0
			mem64[stack + frame.sets_f] = t0
			a0 = mnem
			addr.near @a1, am_adc
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sbc
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_adcs
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.sets_f] = t0
				end
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sbcs
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.sets_f] = t0
				end
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				mem64[stack + frame.pt1] = r1
				a0 = mem64[stack + frame.op2]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 = mem64[stack + frame.pt1]
				a3 |= r1
				a2 = mem64[stack + frame.vt1]
				a2 |= r0
				t1:32 = mem8[ct + CtState.flags_taint]
				a2 |= t1
				t0 = mem64[stack + frame.sets_f]
				if t0 ~= 0 then
					mem8[ct + CtState.flags_taint] = a2
				end
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// Flag-setting logic: ands, bics
			a0 = mnem
			addr.near @a1, am_ands
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_bics
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				mem64[stack + frame.pt1] = r1
				a0 = mem64[stack + frame.op2]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 = mem64[stack + frame.pt1]
				a3 |= r1
				a2 = mem64[stack + frame.vt1]
				a2 |= r0
				mem8[ct + CtState.flags_taint] = a2
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// 3-op pure dataflow: and, orr, orn, eon, bic, lsl, lsr, asr, ror, lslv, lsrv, asrv, rorv,
			// mul, smull, umull, smulh, umulh, extr, ubfm, sbfm, bfm, ubfx, sbfx
			a0 = mnem
			addr.near @a1, am_and
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_orr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_orn
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_eon
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_bic
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_lsl
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_lsr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_asr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ror
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_lslv
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_lsrv
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_asrv
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_rorv
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_mul
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_smull
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_umull
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_smulh
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_umulh
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_extr
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ubfm
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sbfm
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_bfm
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ubfx
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sbfx
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				mem64[stack + frame.pt1] = r1
				a0 = mem64[stack + frame.op2]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 = mem64[stack + frame.pt1]
				a3 |= r1
				a2 = mem64[stack + frame.vt1]
				a2 |= r0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// 4-op multiply-accumulate: madd, msub, smaddl, umaddl, smsubl, umsubl
			a0 = mnem
			addr.near @a1, am_madd
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_msub
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_smaddl
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_umaddl
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_smsubl
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_umsubl
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				mem64[stack + frame.pt1] = r1
				a0 = mem64[stack + frame.op2]
				a1 = ct
				invoke _ct_a64_read_reg
				t0 = mem64[stack + frame.vt1]
				t0 |= r0
				mem64[stack + frame.vt1] = t0
				t0 = mem64[stack + frame.pt1]
				t0 |= r1
				mem64[stack + frame.pt1] = t0
				a0 = mem64[stack + frame.op3]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 = mem64[stack + frame.pt1]
				a3 |= r1
				a2 = mem64[stack + frame.vt1]
				a2 |= r0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// 2-op unary: mvn, neg, negs, mneg, ngc, ngcs, rbit, rev, rev16, rev32, clz, cls, sxt*, uxt*, bfi, bfxil
			a0 = mnem
			addr.near @a1, am_negs
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 := r1
				a2 := r0
				mem8[ct + CtState.flags_taint] = a2
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_ngc
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_ngcs
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.sets_f] = t0
				end
			else
				t0 = 0
				mem64[stack + frame.sets_f] = t0
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 := r1
				a2 := r0
				t1:32 = mem8[ct + CtState.flags_taint]
				a2 |= t1
				t0 = mem64[stack + frame.sets_f]
				if t0 ~= 0 then
					mem8[ct + CtState.flags_taint] = a2
				end
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_mvn
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_neg
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_mneg
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_rbit
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_rev
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_rev16
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_rev32
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_clz
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_cls
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sxtb
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sxth
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_sxtw
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_uxtb
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_uxth
				invoke sys.strcaseeq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_uxtw
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 := r1
				a2 := r0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, am_bfi
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, am_bfxil
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_read_reg
				mem64[stack + frame.vt1] = r0
				mem64[stack + frame.pt1] = r1
				a0 = mem64[stack + frame.op1]
				a1 = ct
				invoke _ct_a64_read_reg
				a3 = mem64[stack + frame.pt1]
				a3 |= r1
				a2 = mem64[stack + frame.vt1]
				a2 |= r0
				a0 = mem64[stack + frame.op0]
				a1 = ct
				invoke _ct_a64_write_reg
				r0 = CT_OK
				goto .sa_ret
			end

			// Fail closed on unmodeled AArch64 instruction
			addr.near @t0, m_ct_unmod
			mem64[pctx + verify.ProveCtx.detail] = t0
			t0 = mem64[st + sapphire.SN_LINE]
			mem64[pctx + verify.ProveCtx.fail_line] = t0
			r0 = CT_UNPROVEN
			.sa_ret:
		end
		ret
	end

// ============================================================================
// CFG Monotone Fixed-Point Driver
// ============================================================================

align 4
// verify_ct_routine(arg0=ProveCtx*) -> ret0=verify.PST_*
verify_ct_routine:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, states @ abi.s1, nlen @ abi.s2, ti @ abi.s3, changed @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sec_gp: u64, sec_mem: u64, cur_st: u8[CtState.SIZE], nid: u64, nd: u64, st: u64, tlen: u64), align 16
			pctx = a0
			nlen = mem64[pctx + verify.ProveCtx.node_len]
			if nlen == 0 then
				r0 = verify.PST_PROVEN
				goto .vct_ret
			end

			// Gather // prove: secret and // prove: secret_mem (or default to contract inputs)
			a0 = pctx
			addr_stack @a1, frame.sec_gp
			addr_stack @a2, frame.sec_mem
			invoke _ct_gather_secrets
			if r0 == 0 then
				r0 = verify.PST_VIOLATED
				goto .vct_ret
			end

			// Allocate zeroed CtState[node_len]
			a0 = CtState.SIZE
			a0 *= nlen
			invoke sys.alloc
			states = r0
			t0 = 0
			a1 = CtState.SIZE
			a1 *= nlen
			t1 = 0
			while t0 <u a1 do
				mem64[states + t0] = t1
				t0 += 8
			end

			// Seed entry node 0 with initial secret taint state & sp_reg in ptr_stack
			t0 = mem64[stack + frame.sec_gp]
			mem64[states + CtState.gp_taint] = t0
			t0 = mem64[stack + frame.sec_mem]
			mem64[states + CtState.ptr_secret] = t0
			a0 = mem64[pctx + verify.ProveCtx.sp_reg]
			invoke _ct_bit_mask
			mem64[states + CtState.ptr_stack] = r0
			t0 = 1
			mem8[states + CtState.visited] = t0

			t0 = mem64[pctx + verify.ProveCtx.topo_len]
			mem64[stack + frame.tlen] = t0

			// Monotone fixed-point iteration in topological order
			changed = 1
			.vct_fp_lp:
			if changed == 0 then
				r0 = verify.PST_PROVEN
				goto .vct_ret
			end
			changed = 0
			ti = 0
			.vct_nd_lp:
			t0 = mem64[stack + frame.tlen]
			if ti >=u t0 then
				goto .vct_fp_lp
			end
			a0 = mem64[pctx + verify.ProveCtx.topo]
			a0 = mem64[a0 + ti * 8]
			mem64[stack + frame.nid] = a0

			// Skip unvisited nodes
			a1 = CtState.SIZE
			a1 *= a0
			a1 += states
			t0:32 = mem8[a1 + CtState.visited]
			if t0:32 == 0 then
				ti += 1
				goto .vct_nd_lp
			end

			// Copy states[nid] -> cur_st (CtState.SIZE bytes)
			addr_stack @a2, frame.cur_st
			t1 = 0
			while t1 <u CtState.SIZE do
				t0 = mem64[a1 + t1]
				mem64[a2 + t1] = t0
				t1 += 8
			end

			// Look up CfgNode and Stmt*
			a0 = verify.CfgNode.SIZE
			t0 = mem64[stack + frame.nid]
			a0 *= t0
			t1 = mem64[pctx + verify.ProveCtx.nodes]
			a0 += t1
			mem64[stack + frame.nd] = a0
			a0 = mem64[a0 + verify.CfgNode.stmt_idx]
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0

			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_INSN then
				a2 = mem64[r0 + sapphire.SN_ARG1]
				if a2 ~= 0 then
					a1 := r0
					a0 = pctx
					addr_stack @a3, frame.cur_st
					t1 = mem64[pctx + verify.ProveCtx.arch]
					if t1 == sapphire.ARCH_AARCH64 then
						invoke _ct_step_a64
					else
						invoke _ct_step_x86
					end
					if r0 == CT_VIOLATED then
						r0 = verify.PST_VIOLATED
						goto .vct_ret
					elseif r0 == CT_UNPROVEN then
						r0 = verify.PST_UNPROVEN
						goto .vct_ret
					end
				end
			end

			// Propagate cur_st into succ0 and succ1 via monotone join
			a3 = mem64[stack + frame.nd]
			t0 = mem64[a3 + verify.CfgNode.succ0]
			if t0 >=s 0 then
				a0 = CtState.SIZE
				a0 *= t0
				a0 += states
				addr_stack @a1, frame.cur_st
				invoke _ct_join_state
				changed |= r0
			end
			a3 = mem64[stack + frame.nd]
			t0 = mem64[a3 + verify.CfgNode.succ1]
			if t0 >=s 0 then
				a0 = CtState.SIZE
				a0 *= t0
				a0 += states
				addr_stack @a1, frame.cur_st
				invoke _ct_join_state
				changed |= r0
			end

			ti += 1
			goto .vct_nd_lp

			.vct_ret:
		end
		ret
	end

// ============================================================================
// Diagnostic & Mnemonic Tables
// ============================================================================

m_ct_branch:    byte "constant-time violation: secret-dependent branch", 0
m_ct_memaddr:   byte "constant-time violation: secret-dependent memory address", 0
m_ct_div:       byte "constant-time violation: secret-dependent division", 0
m_ct_indir:     byte "constant-time violation: secret-dependent indirect control flow", 0
m_ct_indir_unp: byte "indirect control flow target cannot be statically resolved", 0
m_ct_call:      byte "call to unverified callee with secret input", 0
m_ct_unmod:     byte "unmodeled instruction for constant-time verification", 0
m_ct_badreg:    byte "invalid register in // prove: secret annotation", 0

// x86-64 mnemonics
xm_nop:     byte "nop", 0
xm_endbr64: byte "endbr64", 0
xm_lfence:  byte "lfence", 0
xm_mfence:  byte "mfence", 0
xm_sfence:  byte "sfence", 0
xm_pause:   byte "pause", 0
xm_ret:     byte "ret", 0
xm_clc:     byte "clc", 0
xm_stc:     byte "stc", 0
xm_cmc:     byte "cmc", 0
xm_jmp:     byte "jmp", 0
xm_call:    byte "call", 0
xm_jecxz:   byte "jecxz", 0
xm_jrcxz:   byte "jrcxz", 0
xm_cmov:    byte "cmov", 0
xm_set:     byte "set", 0
xm_mov:     byte "mov", 0
xm_movzx:   byte "movzx", 0
xm_movsx:   byte "movsx", 0
xm_movsxd:  byte "movsxd", 0
xm_lea:     byte "lea", 0
xm_push:    byte "push", 0
xm_pop:     byte "pop", 0
xm_xchg:    byte "xchg", 0
xm_cdq:     byte "cdq", 0
xm_cqo:     byte "cqo", 0
xm_cbw:     byte "cbw", 0
xm_cwde:    byte "cwde", 0
xm_cdqe:    byte "cdqe", 0
xm_div:     byte "div", 0
xm_idiv:    byte "idiv", 0
xm_cmp:     byte "cmp", 0
xm_test:    byte "test", 0
xm_bt:      byte "bt", 0
xm_xor:     byte "xor", 0
xm_sub:     byte "sub", 0
xm_add:     byte "add", 0
xm_adc:     byte "adc", 0
xm_sbb:     byte "sbb", 0
xm_and:     byte "and", 0
xm_or:      byte "or", 0
xm_shl:     byte "shl", 0
xm_sal:     byte "sal", 0
xm_shr:     byte "shr", 0
xm_sar:     byte "sar", 0
xm_rol:     byte "rol", 0
xm_ror:     byte "ror", 0
xm_bts:     byte "bts", 0
xm_btr:     byte "btr", 0
xm_btc:     byte "btc", 0
xm_shld:    byte "shld", 0
xm_shrd:    byte "shrd", 0
xm_imul:    byte "imul", 0
xm_mul:     byte "mul", 0
xm_inc:     byte "inc", 0
xm_dec:     byte "dec", 0
xm_neg:     byte "neg", 0
xm_not:     byte "not", 0
xm_bswap:   byte "bswap", 0
xm_bsf:     byte "bsf", 0
xm_bsr:     byte "bsr", 0
xm_lzcnt:   byte "lzcnt", 0
xm_tzcnt:   byte "tzcnt", 0
xm_popcnt:  byte "popcnt", 0

// AArch64 mnemonics
am_nop:    byte "nop", 0
am_ret:    byte "ret", 0
am_b:      byte "b", 0
am_dmb:    byte "dmb", 0
am_dsb:    byte "dsb", 0
am_isb:    byte "isb", 0
am_yield:  byte "yield", 0
am_br:     byte "br", 0
am_blr:    byte "blr", 0
am_bl:     byte "bl", 0
am_bdot:   byte "b.", 0
am_cbz:    byte "cbz", 0
am_cbnz:   byte "cbnz", 0
am_tbz:    byte "tbz", 0
am_tbnz:   byte "tbnz", 0
am_ldr:    byte "ldr", 0
am_ldur:   byte "ldur", 0
am_ldar:   byte "ldar", 0
am_ldxr:   byte "ldxr", 0
am_ldaxr:  byte "ldaxr", 0
am_ldp:    byte "ldp", 0
am_ldpsw:  byte "ldpsw", 0
am_str:    byte "str", 0
am_stur:   byte "stur", 0
am_stlr:   byte "stlr", 0
am_stp:    byte "stp", 0
am_mov:    byte "mov", 0
am_movz:   byte "movz", 0
am_movn:   byte "movn", 0
am_adr:    byte "adr", 0
am_adrp:   byte "adrp", 0
am_movk:   byte "movk", 0
am_udiv:   byte "udiv", 0
am_sdiv:   byte "sdiv", 0
am_cmp:    byte "cmp", 0
am_cmn:    byte "cmn", 0
am_tst:    byte "tst", 0
am_ccmp:   byte "ccmp", 0
am_ccmn:   byte "ccmn", 0
am_csel:   byte "csel", 0
am_csinc:  byte "csinc", 0
am_csinv:  byte "csinv", 0
am_csneg:  byte "csneg", 0
am_cinc:   byte "cinc", 0
am_cinv:   byte "cinv", 0
am_cneg:   byte "cneg", 0
am_cset:   byte "cset", 0
am_csetm:  byte "csetm", 0
am_add:    byte "add", 0
am_adds:   byte "adds", 0
am_sub:    byte "sub", 0
am_subs:   byte "subs", 0
am_eor:    byte "eor", 0
am_adc:    byte "adc", 0
am_sbc:    byte "sbc", 0
am_adcs:   byte "adcs", 0
am_sbcs:   byte "sbcs", 0
am_ands:   byte "ands", 0
am_bics:   byte "bics", 0
am_and:    byte "and", 0
am_orr:    byte "orr", 0
am_orn:    byte "orn", 0
am_eon:    byte "eon", 0
am_bic:    byte "bic", 0
am_lsl:    byte "lsl", 0
am_lsr:    byte "lsr", 0
am_asr:    byte "asr", 0
am_ror:    byte "ror", 0
am_lslv:   byte "lslv", 0
am_lsrv:   byte "lsrv", 0
am_asrv:   byte "asrv", 0
am_rorv:   byte "rorv", 0
am_mul:    byte "mul", 0
am_smull:  byte "smull", 0
am_umull:  byte "umull", 0
am_smulh:  byte "smulh", 0
am_umulh:  byte "umulh", 0
am_extr:   byte "extr", 0
am_ubfm:   byte "ubfm", 0
am_sbfm:   byte "sbfm", 0
am_bfm:    byte "bfm", 0
am_ubfx:   byte "ubfx", 0
am_sbfx:   byte "sbfx", 0
am_madd:   byte "madd", 0
am_msub:   byte "msub", 0
am_smaddl: byte "smaddl", 0
am_umaddl: byte "umaddl", 0
am_smsubl: byte "smsubl", 0
am_umsubl: byte "umsubl", 0
am_negs:   byte "negs", 0
am_ngc:    byte "ngc", 0
am_ngcs:   byte "ngcs", 0
am_mvn:    byte "mvn", 0
am_neg:    byte "neg", 0
am_mneg:   byte "mneg", 0
am_rbit:   byte "rbit", 0
am_rev:    byte "rev", 0
am_rev16:  byte "rev16", 0
am_rev32:  byte "rev32", 0
am_clz:    byte "clz", 0
am_cls:    byte "cls", 0
am_sxtb:   byte "sxtb", 0
am_sxth:   byte "sxth", 0
am_sxtw:   byte "sxtw", 0
am_uxtb:   byte "uxtb", 0
am_uxth:   byte "uxth", 0
am_uxtw:   byte "uxtw", 0
am_bfi:    byte "bfi", 0
am_bfxil:  byte "bfxil", 0
