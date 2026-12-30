// Sapphire Advisor Backend (portable assembly)
// Implements:
//   - Machine-checkable routine contracts (AArch64 & x86-64: GP, FP/SIMD, flags, stack_max, stack_net, noreturn)
//   - Explicit CPU feature tier verification (direct + transitive cross-region)
//   - Core proven optimization rules (zero-branch, branch-to-next, redundant-move,
//     zero-idiom, smaller-immediate, test-immediate-zero, multiply-add, address-arithmetic)
//   - Comment suppression (`// advise:ignore <rule>`) and CLI `--hide <rule>` / `--contracts` / `--explain`

AO_SIZE2 = 2 * a64_enc.AO_SIZE

// ---- Flag Bitmasks ----
XF_CF  = 1
XF_PF  = 2
XF_AF  = 4
XF_ZF  = 8
XF_SF  = 16
XF_OF  = 32
XF_ALL = 63

AF_N   = 1
AF_Z   = 2
AF_C   = 4
AF_V   = 8
AF_ALL = 15

XREG_ALL = 0xFFFF
AREG_ALL = 0xFFFFFFFF

// ---- Per-Statement CFG Record (88 bytes) ----
CF_SUCC0     = 0
CF_SUCC1     = 8
CF_INBR      = 16
CF_RFLAGS    = 24
CF_KFLAGS    = 32
CF_RREGS     = 40
CF_WREGS     = 48
CF_META      = 56   // bit0=escapes, bit1=uncond_br, bit2=cond_br, bit3=call, bit4=ret, bit5=passthru
CF_BRTGT     = 64   // branch target Expr*
CF_LIVE_F    = 72   // lo32=live_in_f, hi32=live_out_f
CF_LIVE_R    = 80   // lo32=reg_live_in, hi32=reg_live_out
CF_SIZE      = 88

CFM_ESCAPES  = 1
CFM_UNCOND   = 2
CFM_COND     = 4
CFM_CALL     = 8
CFM_RET      = 16
CFM_PASSTHRU = 32

// ---- ContractState Layout (864 bytes) ----
CS_VISITED = 0
CS_SDEPTH  = 8
CS_MREGS   = 16
CS_MVECS   = 24
CS_MFLAGS  = 32
CS_NSLOTS  = 40     // u32
CS_TEMP_UNSP = 44   // u32: unspecified GP registers saved by a portable x64 expansion
CS_SLOTS   = 48     // 32 slots * 16B (off, reg_num)
CS_VAL_GP  = 560
CS_PRES_GP = 568
CS_UNSP_GP = 576
CS_VAL_VEC = 584
CS_PRES_VEC = 592
CS_UNSP_VEC = 600
CS_REG_SYM = 608     // 32 slots * 8B: 0=unknown, 1=null(0), >=2=(sym_idx+2)
CS_SIZE    = 864

// ---- AdviseFinding Layout (64 bytes) ----
FD_RULE = 0
FD_FILE = 8
FD_LINE = 16
FD_MSG  = 24
FD_ACT  = 32
FD_CAN  = 40
FD_EVS  = 48
FD_CS   = 56
FD_SIZE = 64

// ---- AdviseCtx Layout (144 bytes) ----
AC_ORIG_BIN   = 0
AC_SYM2STMT   = 8
AC_CFG        = 16
AC_CFG_CONV   = 24
AC_FINDINGS   = 32
AC_FIND_LEN   = 40
AC_CT_HDR     = 48  // 1 if "# Sapphire Contract Verification\n" already emitted
AC_CT_PROVEN  = 56
AC_CT_VIOL    = 64
AC_CT_UNPROV  = 72
AC_EDITS      = 80
AC_EDIT_LEN   = 88
AC_EDIT_CAP   = 96
AC_FIND_CAP   = 104
AC_TRIM_LINES = 112 // LineSpan* cached trimmed lines for active file in run_lint
AC_CT_ITEMS   = 120 // CtItem* dynamically grown array for --json output
AC_CT_LEN     = 128
AC_CT_CAP     = 136
AC_SIZE       = 144

// ---- CtItem Layout (128 bytes, stride 1<<7) ----
CTI_STATUS     = 0      // 0=proven, 1=violated, 2=unproven
CTI_MOD        = 8
CTI_SYM        = 16
CTI_FILE       = 24
CTI_LINE       = 32
CTI_DETAIL     = 40
CTI_CAUSE_FILE = 48
CTI_CAUSE_LINE = 56
CTI_CAUSE_SYM  = 64
CTI_ACT_CLOB   = 72
CTI_PEAK_STACK = 80
CTI_STACK_NET  = 88
CTI_HAS_STATS  = 96
CTI_REPAIR     = 104
CTI_SIZE       = 128

// ============================================================================
// Portable Contracts (39 self-contained routines; eval_pure_i64, eval_pure_u32
// and run_advise call uncontracted expr.eval / advise_contracts.check_contracts
// and are proven standalone against contracted stubs on both ABIs)
// ============================================================================

contract sb_begin
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract sb_ch
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

contract sb_cstr
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

contract sb_u64
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract sb_i64
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 144
	stack_net 0
end

contract sb_end
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

contract str_has_prefix
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

contract str_in_tbl
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract is_rule_hidden
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract comment_ignores_rule
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract is_suppressed_at
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract x64_reg64_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract x64_reg32_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract x64_reg16_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract x64_reg8_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract x64_reg_name
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

contract sb_a64_reg
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end

contract sb_reg_mask
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

contract sb_target_expr
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end

contract resolve_expr_to_label_sym
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract is_fallthrough_call
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract grow_findings
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 96
	stack_net 0
end

contract push_finding_rec
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 96
	stack_net 0
end

contract x86_reg_bit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

contract x86_op_read_regs
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, flags
	stack_max 64
	stack_net 0
end

contract x86_cc_read_flags
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract a64_reg_bit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

contract a64_op_read_regs
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 64
	stack_net 0
end

contract a64_cond_read_flags
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract analyze_a64_cfg_entry
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract analyze_x86_cfg_entry
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract build_cfg
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract find_single_entry_prev_insn
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract x86_insn_req_features
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract expand_cpu_features
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract first_missing_feat_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end

contract stmt_direct_target_sym
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract check_region_features
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract cmp_cstr_lex
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

contract sort_findings
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract eval_pure_i64
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract eval_pure_u32
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract check_alias_clobber
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract flatten_obj_stmts_for_advise
	inputs    state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract run_advise
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Arena String Builder Helpers (build null-terminated strings directly in arena)
// ============================================================================

align 4
// sb_begin() -> ret0 = start_ptr (ensures >= 16384 bytes of arena headroom before building string)
sb_begin:
	do
		let a0 @ abi.arg0, res @ abi.ret0, cur @ abi.t0, lim @ abi.t1
		frame save abi.lr, align 16
			cur = mem64[state + sapphire.ST_ARENA_CUR]
			lim = mem64[state + sapphire.ST_ARENA_END]
			lim -= cur
			movi @a0, 16384
			if lim <s a0 then
				invoke sys.alloc
				mem64[state + sapphire.ST_ARENA_CUR] = res
			else
				res = cur
			end
		end
		ret
	end

// sb_ch(arg0=byte)
sb_ch:
	do
		let chr @ abi.arg0, cur @ abi.arg1, lim @ abi.arg2
		cur = mem64[state + sapphire.ST_ARENA_CUR]
		lim = mem64[state + sapphire.ST_ARENA_END]
		if cur <s lim then
			mem8[cur] = chr
			cur += 1
			mem64[state + sapphire.ST_ARENA_CUR] = cur
		end
		ret
	end

// sb_cstr(arg0=str)
sb_cstr:
	do
		let s @ abi.arg0, cur @ abi.arg1, lim @ abi.arg2, chr @ abi.arg3
		if s ~= 0 then
			cur = mem64[state + sapphire.ST_ARENA_CUR]
			lim = mem64[state + sapphire.ST_ARENA_END]
			chr = mem8[s]
			while chr ~= 0 do
				if cur >=s lim then
					break
				end
				mem8[cur] = chr
				cur += 1
				s += 1
				chr = mem8[s]
			end
			mem64[state + sapphire.ST_ARENA_CUR] = cur
		end
		ret
	end

// sb_u64(arg0=val)
sb_u64:
	do
		let val @ abi.arg0, a0 @ abi.arg0
		let ten @ abi.arg3
		let q @ abi.t0, r @ abi.t1
		let ptr @ abi.s0, cnt @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[32]), align 16
			if val == 0 then
				a0 = '0'
				invoke sb_ch
			else
				addr_stack @ptr, frame.buf
				ptr += 32
				cnt = 0
				ten = 10
				while val ~= 0 do
					if_arch aarch64
						udiv @q, @val, @ten
						msub @r, @q, @ten, @val
					elseif_arch x86
						mov rax, @val
						xor edx, edx
						div @ten
						mov @q, rax
						mov @r, rdx
					end
					r += '0'
					ptr -= 1
					mem8[ptr] = r
					cnt += 1
					val = q
				end
				while cnt ~= 0 do
					a0 = mem8[ptr]
					ptr += 1
					invoke sb_ch
					cnt -= 1
				end
			end
		end
		ret
	end

// sb_i64(arg0=signed val)
sb_i64:
	do
		let a0 @ abi.arg0
		let v @ abi.s0
		frame save abi.lr, abi.s0, align 16
			v = a0
			if v <s 0 then
				a0 = '-'
				invoke sb_ch
				v = -v
			end
			a0 = v
			invoke sb_u64
		end
		ret
	end

// sb_end(arg0=start_ptr) -> ret0=start_ptr (terminates with 0 and 8-aligns arena_cur)
sb_end:
	do
		let start @ abi.arg0, res @ abi.ret0
		let cur @ abi.arg1, lim @ abi.arg2, z @ abi.arg3
		cur = mem64[state + sapphire.ST_ARENA_CUR]
		lim = mem64[state + sapphire.ST_ARENA_END]
		if cur <s lim then
			z = 0
			mem8[cur] = z
			cur += 1
		elseif start <s lim then
			z = 0
			lim -= 1
			mem8[lim] = z
		end
		cur += 7
		cur &= -8
		mem64[state + sapphire.ST_ARENA_CUR] = cur
		res := start
		ret
	end

// ============================================================================
// String & Prefix Utilities
// ============================================================================

align 4
// str_has_prefix(arg0=str, arg1=prefix) -> ret0=1/0
str_has_prefix:
	do
		let s @ abi.arg0, pfx @ abi.arg1
		let c1 @ abi.arg2, c2 @ abi.arg3, res @ abi.ret0
		c1 = mem8[pfx]
		while c1 ~= 0 do
			c2 = mem8[s]
			if c1 ~= c2 then
				res = 0
				ret
			end
			pfx += 1
			s += 1
			c1 = mem8[pfx]
		end
		res = 1
		ret
	end

align 4
// str_in_tbl(arg0=str, arg1=rel_offset_qword_tbl) -> ret0=1/0
str_in_tbl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0, tbl @ abi.s1, p @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s = a0
			tbl = a1
			p = tbl
			r0 = 0
			if s ~= 0 then
				a1 = mem64[p]
				while a1 ~= 0 do
					a1 += tbl
					a0 = s
					invoke sys.streq
					if r0 ~= 0 then
						break
					end
					p += 8
					a1 = mem64[p]
				end
			end
		end
		ret
	end

// ============================================================================
// Hiding & Comment Suppression
// ============================================================================

align 4
// is_rule_hidden(arg0=rule_id) -> ret0=1/0
is_rule_hidden:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let rule @ abi.s0, arr @ abi.s1, cnt @ abi.s2, idx @ abi.s3, found @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			rule = a0
			found = 0
			arr = mem64[state + sapphire.ST_ADV_HIDES]
			cnt = mem64[state + sapphire.ST_ADV_HIDE_LEN]
			if arr ~= 0 then
				idx = 0
				while idx <s cnt do
					a0 = mem64[arr + idx * 8]
					a1 = rule
					invoke sys.streq
					if r0 ~= 0 then
						found = 1
						break
					end
					idx += 1
				end
			end
			r0 = found
		end
		ret
	end

align 4
// comment_ignores_rule(arg0=comment_text, arg1=rule_id) -> ret0=1/0
comment_ignores_rule:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let chr @ abi.arg2, k @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
		let p @ abi.s0, rule @ abi.s1, rlen @ abi.s2, tok @ abi.s3, found @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p = a0
			rule = a1
			found = 0
			if p ~= 0 then
				if rule ~= 0 then
					chr = mem8[p]
					while chr ~= 0 do
						if chr == ' ' then
							p += 1
						else
							if chr == 9 then
								p += 1
							else
								if chr == 13 then
									p += 1
								else
									break
								end
							end
						end
						chr = mem8[p]
					end
					a0 = p
					addr.near @a1, d_s_adv_ign
					invoke str_has_prefix
					if r0 ~= 0 then
						p += 13
						chr = mem8[p]
						if chr == ' ' then
							k = 1
						else
							if chr == 9 then
								k = 1
							else
								k = 0
							end
						end
						if k ~= 0 then
							a0 = rule
							invoke sys.strlen
							rlen = r0
							chr = mem8[p]
							while chr ~= 0 do
								if chr == 10 then
									break
								end
								if chr == ' ' then
									p += 1
								else
									if chr == 9 then
										p += 1
									else
										if chr == ',' then
											p += 1
										else
											if chr == 13 then
												p += 1
											else
												tok = p
												while chr ~= 0 do
													if chr == ' ' then
														break
													end
													if chr == 9 then
														break
													end
													if chr == ',' then
														break
													end
													if chr == 13 then
														break
													end
													if chr == 10 then
														break
													end
													p += 1
													chr = mem8[p]
												end
												k = p
												k -= tok
												if k == rlen then
													k = 0
													while k <s rlen do
														c1 = mem8[tok + k]
														c2 = mem8[rule + k]
														if c1 ~= c2 then
															break
														end
														k += 1
													end
													if k == rlen then
														found = 1
														break
													end
												end
											end
										end
									end
								end
								chr = mem8[p]
							end
						end
					end
				end
			end
			r0 = found
		end
		ret
	end
d_s_adv_ign: byte "advise:ignore", 0

align 4
// is_suppressed_at(arg0=file, arg1=line, arg2=rule_id) -> ret0=1/0
is_suppressed_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let ent @ abi.arg3, t0 @ abi.t0
		let file @ abi.s0, line @ abi.s1, rule @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		t0 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
		if t0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arr: u64, ent_sp: u64, found: u64), align 16
			file = a0
			line = a1
			rule = a2
			t0 = 0
			mem64[stack + frame.found] = t0
			if file ~= 0 then
				t0 = mem64[state + sapphire.ST_ADV_IGNORES]
				cnt = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
				if t0 ~= 0 then
					mem64[stack + frame.arr] = t0
					idx = 0
					while idx <s cnt do
						ent = idx
						t0 = sapphire.AI_IGN_SIZE
						ent *= t0
						t0 = mem64[stack + frame.arr]
						ent += t0
						t0 = mem64[ent + sapphire.AI_IGN_LINE]
						if t0 == line then
							mem64[stack + frame.ent_sp] = ent
							a0 = mem64[ent + sapphire.AI_IGN_FILE]
							a1 = file
							invoke sys.streq
							if r0 ~= 0 then
								ent = mem64[stack + frame.ent_sp]
								a0 = mem64[ent + sapphire.AI_IGN_TEXT]
								a1 = rule
								invoke comment_ignores_rule
								if r0 ~= 0 then
									t0 = 1
									mem64[stack + frame.found] = t0
									break
								end
							end
						end
						idx += 1
					end
				end
			end
			r0 = mem64[stack + frame.found]
		end
		ret
	end

// ============================================================================
// Register Naming & Formatting Helpers
// ============================================================================

align 4
// x64_reg64_name(arg0=rnum) -> ret0=cstr
x64_reg64_name:
	do
		let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		if rnum >=u 16 then
			addr.near @res, s_qmark
			ret
		end
		addr.near @tbl, x64_r64_tbl
		res = mem64[tbl + rnum * 8]
		res += tbl
		ret
	end

// x64_reg32_name(arg0=rnum) -> ret0=cstr
x64_reg32_name:
	do
		let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		if rnum >=u 16 then
			addr.near @res, s_qmark
			ret
		end
		addr.near @tbl, x64_r32_tbl
		res = mem64[tbl + rnum * 8]
		res += tbl
		ret
	end

// x64_reg16_name(arg0=rnum) -> ret0=cstr
x64_reg16_name:
	do
		let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		if rnum >=u 16 then
			addr.near @res, s_qmark
			ret
		end
		addr.near @tbl, x64_r16_tbl
		res = mem64[tbl + rnum * 8]
		res += tbl
		ret
	end

// x64_reg8_name(arg0=rnum) -> ret0=cstr
x64_reg8_name:
	do
		let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		if rnum >=u 16 then
			addr.near @res, s_qmark
			ret
		end
		addr.near @tbl, x64_r8_tbl
		res = mem64[tbl + rnum * 8]
		res += tbl
		ret
	end

// x64_reg_name(arg0=cls, arg1=num) -> ret0=cstr
x64_reg_name:
	do
		let cls @ abi.arg0, num @ abi.arg1, tbl @ abi.arg2, res @ abi.ret0
		if cls == x86_enc.XR_GP64 then
			cls = num
			tail_invoke x64_reg64_name
		end
		if cls == x86_enc.XR_GP32 then
			cls = num
			tail_invoke x64_reg32_name
		end
		if cls == x86_enc.XR_GP16 then
			cls = num
			tail_invoke x64_reg16_name
		end
		if cls == x86_enc.XR_GP8 then
			cls = num
			tail_invoke x64_reg8_name
		end
		if cls == x86_enc.XR_GP8H then
			num -= 4
			if num <u 4 then
				addr.near @tbl, x64_r8h_tbl
				res = mem64[tbl + num * 8]
				res += tbl
				ret
			end
		end
		addr.near @res, s_qmark
		ret
	end

align 8
x64_r64_tbl:
	qword d_xn_rax - x64_r64_tbl, d_xn_rcx - x64_r64_tbl, d_xn_rdx - x64_r64_tbl, d_xn_rbx - x64_r64_tbl, d_xn_rsp - x64_r64_tbl, d_xn_rbp - x64_r64_tbl, d_xn_rsi - x64_r64_tbl, d_xn_rdi - x64_r64_tbl
	qword d_xn_r8 - x64_r64_tbl, d_xn_r9 - x64_r64_tbl, d_xn_r10 - x64_r64_tbl, d_xn_r11 - x64_r64_tbl, d_xn_r12 - x64_r64_tbl, d_xn_r13 - x64_r64_tbl, d_xn_r14 - x64_r64_tbl, d_xn_r15 - x64_r64_tbl
x64_r32_tbl:
	qword d_xn_eax - x64_r32_tbl, d_xn_ecx - x64_r32_tbl, d_xn_edx - x64_r32_tbl, d_xn_ebx - x64_r32_tbl, d_xn_esp - x64_r32_tbl, d_xn_ebp - x64_r32_tbl, d_xn_esi - x64_r32_tbl, d_xn_edi - x64_r32_tbl
	qword d_xn_r8d - x64_r32_tbl, d_xn_r9d - x64_r32_tbl, d_xn_r10d - x64_r32_tbl, d_xn_r11d - x64_r32_tbl, d_xn_r12d - x64_r32_tbl, d_xn_r13d - x64_r32_tbl, d_xn_r14d - x64_r32_tbl, d_xn_r15d - x64_r32_tbl
x64_r16_tbl:
	qword d_xn_ax - x64_r16_tbl, d_xn_cx - x64_r16_tbl, d_xn_dx - x64_r16_tbl, d_xn_bx - x64_r16_tbl, d_xn_sp - x64_r16_tbl, d_xn_bp - x64_r16_tbl, d_xn_si - x64_r16_tbl, d_xn_di - x64_r16_tbl
	qword d_xn_r8w - x64_r16_tbl, d_xn_r9w - x64_r16_tbl, d_xn_r10w - x64_r16_tbl, d_xn_r11w - x64_r16_tbl, d_xn_r12w - x64_r16_tbl, d_xn_r13w - x64_r16_tbl, d_xn_r14w - x64_r16_tbl, d_xn_r15w - x64_r16_tbl
x64_r8_tbl:
	qword d_xn_al - x64_r8_tbl, d_xn_cl - x64_r8_tbl, d_xn_dl - x64_r8_tbl, d_xn_bl - x64_r8_tbl, d_xn_spl - x64_r8_tbl, d_xn_bpl - x64_r8_tbl, d_xn_sil - x64_r8_tbl, d_xn_dil - x64_r8_tbl
	qword d_xn_r8b - x64_r8_tbl, d_xn_r9b - x64_r8_tbl, d_xn_r10b - x64_r8_tbl, d_xn_r11b - x64_r8_tbl, d_xn_r12b - x64_r8_tbl, d_xn_r13b - x64_r8_tbl, d_xn_r14b - x64_r8_tbl, d_xn_r15b - x64_r8_tbl
x64_r8h_tbl:
	qword d_xn_ah - x64_r8h_tbl, d_xn_ch - x64_r8h_tbl, d_xn_dh - x64_r8h_tbl, d_xn_bh - x64_r8h_tbl

d_xn_rax: byte "rax",0
d_xn_rcx: byte "rcx",0
d_xn_rdx: byte "rdx",0
d_xn_rbx: byte "rbx",0
d_xn_rsp: byte "rsp",0
d_xn_rbp: byte "rbp",0
d_xn_rsi: byte "rsi",0
d_xn_rdi: byte "rdi",0
d_xn_r8:  byte "r8",0
d_xn_r9:  byte "r9",0
d_xn_r10: byte "r10",0
d_xn_r11: byte "r11",0
d_xn_r12: byte "r12",0
d_xn_r13: byte "r13",0
d_xn_r14: byte "r14",0
d_xn_r15: byte "r15",0
d_xn_eax: byte "eax",0
d_xn_ecx: byte "ecx",0
d_xn_edx: byte "edx",0
d_xn_ebx: byte "ebx",0
d_xn_esp: byte "esp",0
d_xn_ebp: byte "ebp",0
d_xn_esi: byte "esi",0
d_xn_edi: byte "edi",0
d_xn_r8d: byte "r8d",0
d_xn_r9d: byte "r9d",0
d_xn_r10d: byte "r10d",0
d_xn_r11d: byte "r11d",0
d_xn_r12d: byte "r12d",0
d_xn_r13d: byte "r13d",0
d_xn_r14d: byte "r14d",0
d_xn_r15d: byte "r15d",0
d_xn_ax:  byte "ax",0
d_xn_cx:  byte "cx",0
d_xn_dx:  byte "dx",0
d_xn_bx:  byte "bx",0
d_xn_sp:  byte "sp",0
d_xn_bp:  byte "bp",0
d_xn_si:  byte "si",0
d_xn_di:  byte "di",0
d_xn_r8w: byte "r8w",0
d_xn_r9w: byte "r9w",0
d_xn_r10w: byte "r10w",0
d_xn_r11w: byte "r11w",0
d_xn_r12w: byte "r12w",0
d_xn_r13w: byte "r13w",0
d_xn_r14w: byte "r14w",0
d_xn_r15w: byte "r15w",0
d_xn_al:  byte "al",0
d_xn_cl:  byte "cl",0
d_xn_dl:  byte "dl",0
d_xn_bl:  byte "bl",0
d_xn_spl: byte "spl",0
d_xn_bpl: byte "bpl",0
d_xn_sil: byte "sil",0
d_xn_dil: byte "dil",0
d_xn_r8b: byte "r8b",0
d_xn_r9b: byte "r9b",0
d_xn_r10b: byte "r10b",0
d_xn_r11b: byte "r11b",0
d_xn_r12b: byte "r12b",0
d_xn_r13b: byte "r13b",0
d_xn_r14b: byte "r14b",0
d_xn_r15b: byte "r15b",0
d_xn_ah:  byte "ah",0
d_xn_ch:  byte "ch",0
d_xn_dh:  byte "dh",0
d_xn_bh:  byte "bh",0
s_qmark: byte "?", 0

align 4
// sb_a64_reg(arg0=cls, arg1=num) — appends AArch64 register name to arena sb
sb_a64_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let cls @ abi.s0, num @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cls = a0
			num = a1
			if cls == a64_enc.RCLS_SP then
				addr.near @a0, d_s_sp
				invoke sb_cstr
			else
				if cls == a64_enc.RCLS_WSP then
					addr.near @a0, d_s_wsp
					invoke sb_cstr
				else
					if cls == a64_enc.RCLS_X then
						if num == 31 then
							addr.near @a0, d_s_xzr
							invoke sb_cstr
						else
							a0 = 'x'
							invoke sb_ch
							a0 = num
							invoke sb_u64
						end
					else
						if cls == a64_enc.RCLS_W then
							if num == 31 then
								addr.near @a0, d_s_wzr
								invoke sb_cstr
							else
								a0 = 'w'
								invoke sb_ch
								a0 = num
								invoke sb_u64
							end
						else
							a0 = '?'
							invoke sb_ch
						end
					end
				end
			end
		end
		ret
	end
d_s_sp:  byte "sp", 0
d_s_wsp: byte "wsp", 0
d_s_xzr: byte "xzr", 0
d_s_wzr: byte "wzr", 0

align 4
// sb_reg_mask(arg0=gp_mask, arg1=vec_mask, arg2=flags_bool) — appends comma-separated register list or "none"
sb_reg_mask:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let tmp @ abi.t0, hi @ abi.t1
		let mask @ abi.s0, first @ abi.s1, arch @ abi.s2, r @ abi.s3, max_r @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vec_m: u64, flg: u64), align 16
			mask = a0
			mem64[stack + frame.vec_m] = a1
			mem64[stack + frame.flg] = a2
			first = 1
			arch = mem64[state + sapphire.ST_ARCH]
			if arch == sapphire.ARCH_AARCH64 then
				max_r = 31
			else
				max_r = 16
			end
			r = 0
			while r <s max_r do
				tmp = mask
				tmp &= 1
				if tmp ~= 0 then
					if first == 0 then
						addr.near @a0, s_cma
						invoke sb_cstr
					end
					first = 0
					if arch == sapphire.ARCH_AARCH64 then
						a0 = 'x'
						invoke sb_ch
						a0 = r
						invoke sb_u64
					else
						a0 = mem64[state + sapphire.ST_ABI]
						invoke sapphire.abi_profile
						tmp = mem64[r0 + sapphire.AP_WORD]
						a0 = r
						if tmp == 4 then
							invoke x64_reg32_name
						else
							invoke x64_reg64_name
						end
						a0 := r0
						invoke sb_cstr
					end
				end
				mask >>= 1
				r += 1
			end
			mask = mem64[stack + frame.vec_m]
			max_r = 32
			r = 0
			while r <s max_r do
				tmp = mask
				tmp &= 1
				if arch == sapphire.ARCH_AARCH64 then
					if tmp ~= 0 then
						if first == 0 then
							addr.near @a0, s_cma
							invoke sb_cstr
						end
						first = 0
						a0 = 'v'
						invoke sb_ch
						a0 = r
						invoke sb_u64
					end
				else
					hi = 0
					if r <s 16 then
						hi = mask
						hi >>= 32
						hi &= 1
					end
					if tmp ~= 0 then
						if first == 0 then
							addr.near @a0, s_cma
							invoke sb_cstr
						end
						first = 0
						if r >=s 16 then
							addr.near @a0, d_s_zmm
						else
							hi = mask
							hi >>= 32
							hi &= 1
							if hi ~= 0 then
								addr.near @a0, d_s_ymm
							else
								addr.near @a0, d_s_xmm
							end
						end
						invoke sb_cstr
						a0 = r
						invoke sb_u64
					elseif hi ~= 0 then
						if first == 0 then
							addr.near @a0, s_cma
							invoke sb_cstr
						end
						first = 0
						addr.near @a0, d_s_ymm
						invoke sb_cstr
						a0 = r
						invoke sb_u64
						addr.near @a0, d_s_hi
						invoke sb_cstr
					end
				end
				mask >>= 1
				r += 1
			end
			tmp = mem64[stack + frame.flg]
			if tmp ~= 0 then
				if first == 0 then
					addr.near @a0, s_cma
					invoke sb_cstr
				end
				first = 0
				addr.near @a0, d_s_flags
				invoke sb_cstr
			end
			if first ~= 0 then
				addr.near @a0, d_s_none
				invoke sb_cstr
			end
		end
		ret
	end
s_cma:   byte ", ", 0
d_s_xmm:   byte "xmm", 0
d_s_ymm:   byte "ymm", 0
d_s_zmm:   byte "zmm", 0
d_s_hi:    byte ".hi", 0
d_s_flags: byte "flags", 0
d_s_none:  byte "none", 0

align 4
// sb_target_expr(arg0=Expr*) — appends human-readable branch target name
sb_target_expr:
	do
		let a0 @ abi.arg0, kind @ abi.arg1
		let ex @ abi.s0
		frame save abi.lr, abi.s0, align 16
			ex = a0
			if ex == 0 then
				addr.near @a0, d_s_tgt
				invoke sb_cstr
			else
				kind:32 = mem32[ex + sapphire.EX_KIND]
				if kind == sapphire.EXPR_SYM then
					a0 = mem64[ex + sapphire.EX_B]
					invoke sb_cstr
				else
					if kind == sapphire.EXPR_LOCAL then
						a0 = mem64[ex + sapphire.EX_B]
						invoke sb_cstr
					else
						if kind == sapphire.EXPR_QUAL then
							a0 = mem64[ex + sapphire.EX_A]
							invoke sb_cstr
							a0 = '.'
							invoke sb_ch
							a0 = mem64[ex + sapphire.EX_B]
							invoke sb_cstr
						else
							if kind == sapphire.EXPR_PRIV_SYM then
								addr.near @a0, d_s_dotL
								invoke sb_cstr
								a0 = mem64[ex + sapphire.EX_LO]
								invoke sb_u64
							else
								addr.near @a0, d_s_tgt
								invoke sb_cstr
							end
						end
					end
				end
			end
		end
		ret
	end
d_s_tgt:  byte "<target>", 0
d_s_dotL: byte ".L", 0

// ============================================================================
// Symbol Resolution & Pure Constant Evaluation Helpers
// ============================================================================

align 4
// resolve_expr_to_label_sym(arg0=Stmt*, arg1=Expr*) -> ret0=sym_idx or -1
resolve_expr_to_label_sym:
	do
		let external @ abi.arg2
		external = 0
		tail_invoke _resolve_target
	end

// External functions are direct call targets, never local CFG edges.
contract resolve_call_sym
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
resolve_call_sym:
	do
		let external @ abi.arg2
		external = 1
		tail_invoke _resolve_target
	end

contract _resolve_target
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
_resolve_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let st @ abi.s0, ex @ abi.s1, kind @ abi.s2, sid @ abi.s3, res @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(external: u64), align 16
			mem64[stack + frame.external] = a2
			st = a0
			ex = a1
			res = -1
			if ex ~= 0 then
				kind:32 = mem32[ex + sapphire.EX_KIND]
				if kind == sapphire.EXPR_PRIV_SYM then
					sid = mem64[ex + sapphire.EX_LO]
					t0 = mem64[state + sapphire.ST_SYM_LEN]
					if sid >=s 0 then
						if sid <s t0 then
							a0 = sid
							invoke core.sym_ptr
							t0 = mem64[r0 + sapphire.SM_KIND]
							if t0 == sapphire.SYM_PRIVATE_LABEL then
								res = sid
							end
						end
					end
				elseif kind == sapphire.EXPR_LOCAL then
					a0 = mem64[st + sapphire.SN_SCOPE]
					a1 = mem64[ex + sapphire.EX_B]
					invoke core.find_local_sym
					if r0 >=s 0 then
						sid = r0
						a0 := r0
						invoke core.sym_ptr
						t0 = mem64[r0 + sapphire.SM_KIND]
						if t0 == sapphire.SYM_LOCAL_LABEL then
							res = sid
						end
					end
				else
					a0 = mem64[st + sapphire.SN_MOD]
					if kind == sapphire.EXPR_QUAL then
						a1 = mem64[ex + sapphire.EX_A]
						invoke core.find_mod_in_scope
						if r0 <s 0 then
							goto .done
						end
						a0 := r0
					elseif kind ~= sapphire.EXPR_SYM then
						goto .done
					end
					a1 = mem64[ex + sapphire.EX_B]
					invoke core.find_ordinary_sym
					if r0 <s 0 then
						goto .done
					end
					a0 := r0
					invoke core.resolve_alias_sym
					if r0 <s 0 then
						goto .done
					end
					sid = r0
					a0 := r0
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 == sapphire.SYM_LABEL then
						res = sid
					elseif t0 == sapphire.SYM_EXTERN then
						t0 = mem64[stack + frame.external]
						if t0 ~= 0 then
							t0 = mem64[r0 + sapphire.SM_OBJ_META]
							t0 &= 0x70
							if t0 == (sapphire.SYM_TYPE_FUNC << 4) | 64 then
								res = sid
							end
						end
					end
				end
			end
		.done:
			r0 = res
		end
		ret
	end

align 4
// is_fallthrough_call(arg0=Stmt*, arg1=sym2stmt*, arg2=stmt_idx) -> ret0=1/0
// True when an unprefixed x86 direct call targets a label at the very next
// instruction address (only zero-byte labels/anchors/aligns may intervene).
// Such a call pushes a return address and falls through; it is not an
// interprocedural call and must not consume a callee return.
is_fallthrough_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, s2s @ abi.s1, cur_idx @ abi.s2, ins @ abi.s3, mnem @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(target_idx: u64, j: u64, src_reg: u64), align 16
			st = a0
			s2s = a1
			cur_idx = a2
			r0 = 0
			if st == 0 then
				goto .ifc_fail
			end
			t0:32 = mem32[st + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				goto .ifc_fail
			end
			t0:32 = mem16[st + sapphire.SN_BITS]
			if t0 ~= 16 then
				if t0 ~= 32 then
					if t0 ~= 64 then
						goto .ifc_fail
					end
				end
			end
			ins = mem64[st + sapphire.SN_ARG1]
			if ins == 0 then
				goto .ifc_fail
			end
			// Reject prefixed forms: operand size can change the return-address width.
			t0:32 = mem8[ins + x86_enc.XI_LOCK]
			t1:32 = mem8[ins + x86_enc.XI_REP]
			t0 |= t1
			t1:32 = mem8[ins + x86_enc.XI_ASZ]
			t0 |= t1
			t1:32 = mem8[ins + x86_enc.XI_OSZ]
			t0 |= t1
			if t0 ~= 0 then
				goto .ifc_fail
			end
			t0:32 = mem8[ins + x86_enc.XI_NOPS]
			if t0 ~= 1 then
				goto .ifc_fail
			end
			t0:32 = mem8[ins + x86_enc.XI_OPS + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_IMM then
				goto .ifc_fail
			end
			mnem = mem64[ins + x86_enc.XI_MNEM]
			if mnem == 0 then
				goto .ifc_fail
			end
			a0 = mnem
			addr.near @a1, xm_call
			invoke sys.streq
			if r0 == 0 then
				goto .ifc_fail
			end
			a0 = st
			a1 = mem64[ins + x86_enc.XI_OPS + x86_enc.XO_BASE_CLS]
			invoke resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .ifc_fail
			end
			t0 = mem64[s2s + r0 * 8]
			mem64[stack + frame.target_idx] = t0
			if t0 <=s cur_idx then
				goto .ifc_fail
			end
			t1 = mem64[state + sapphire.ST_STMT_LEN]
			if t0 >=s t1 then
				goto .ifc_fail
			end
			t0 = mem64[st + sapphire.SN_SRC_REG]
			mem64[stack + frame.src_reg] = t0
			t0 = cur_idx
			t0 += 1
			mem64[stack + frame.j] = t0
			.ifc_scan:
			t0 = mem64[stack + frame.j]
			t1 = mem64[stack + frame.target_idx]
			if t0 >s t1 then
				goto .ifc_ok
			end
			a0 = t0
			invoke core.stmt_ptr
			t1 = mem64[r0 + sapphire.SN_SRC_REG]
			t0 = mem64[stack + frame.src_reg]
			if t1 ~= t0 then
				goto .ifc_fail
			end
			t1 = mem64[r0 + sapphire.SN_SIZE_B]
			if t1 ~= 0 then
				goto .ifc_fail
			end
			t1:32 = mem32[r0 + sapphire.SN_KIND]
			if t1 == sapphire.STMT_LABEL then
				goto .ifc_next
			end
			if t1 == sapphire.STMT_ANCHOR then
				goto .ifc_next
			end
			if t1 ~= sapphire.STMT_ALIGN then
				goto .ifc_fail
			end
			.ifc_next:
			t0 = mem64[stack + frame.j]
			t0 += 1
			mem64[stack + frame.j] = t0
			goto .ifc_scan
			.ifc_ok:
			r0 = 1
			goto .ifc_done
			.ifc_fail:
			r0 = 0
			.ifc_done:
		end
		ret
	end

align 4
// eval_pure_i64(arg0=Stmt*, arg1=Expr*) -> ret0=i64_val, ret1=ok(1/0)
eval_pure_i64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let ev_lo @ abi.ret0, ev_hi @ abi.arg1, ev_fl @ abi.arg2, ev_ok @ abi.arg3
		let res_val @ abi.ret0, res_ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ex @ abi.s1, saved_err @ abi.s2, sv_allow @ abi.s3, sv_had @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = a0
			ex = a1
			if ex == 0 then
				res_val = 0
				res_ok = 0
			else
				t0 = mem64[st + sapphire.SN_MOD]
				mem64[state + sapphire.ST_CUR_MOD] = t0
				t0 = mem64[st + sapphire.SN_SCOPE]
				mem64[state + sapphire.ST_CUR_SCOPE] = t0
				t0 = mem64[st + sapphire.SN_OFFSET]
				t1 = mem64[state + sapphire.ST_ORG]
				t0 += t1
				mem64[state + sapphire.ST_CUR_DOLLAR] = t0
				t0 = smem32[st + sapphire.SN_FRAME_ID]
				mem64[state + sapphire.ST_EVAL_FRAME] = t0
				sv_allow = mem64[state + sapphire.ST_ALLOW_UNRES]
				sv_had = mem64[state + sapphire.ST_HAD_UNRES]
				t0 = 1
				mem64[state + sapphire.ST_ALLOW_UNRES] = t0
				t0 = 0
				mem64[state + sapphire.ST_HAD_UNRES] = t0
				saved_err = mem64[state + sapphire.ST_ERR_COUNT]
				a0 = ex
				invoke expr.eval
				// Restore global evaluator flags (advisor/opt probes must not pollute global state)
				mem64[state + sapphire.ST_ERR_COUNT] = saved_err
				t1 = mem64[state + sapphire.ST_HAD_UNRES]
				mem64[state + sapphire.ST_ALLOW_UNRES] = sv_allow
				mem64[state + sapphire.ST_HAD_UNRES] = sv_had
				if ev_ok == 0 then
					res_val = 0
					res_ok = 0
				else
					t0 = ev_fl
					t0 &= sapphire.EVF_UNRES | sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
					if t0 ~= 0 then
						res_val = 0
						res_ok = 0
					elseif t1 ~= 0 then
						res_val = 0
						res_ok = 0
					else
						t0 = ev_lo
						t0 >>>= 63
						if ev_hi ~= t0 then
							res_val = 0
							res_ok = 0
						else
							res_ok = 1
						end
					end
				end
			end
		end
		ret
	end

// eval_pure_u32(arg0=Stmt*, arg1=Expr*) -> ret0=u64_val, ret1=ok(1/0) (fits unsigned 32-bit, nonneg)
eval_pure_u32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let ev_lo @ abi.ret0, ev_hi @ abi.arg1, ev_fl @ abi.arg2, ev_ok @ abi.arg3
		let res_val @ abi.ret0, res_ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ex @ abi.s1, saved_err @ abi.s2, sv_allow @ abi.s3, sv_had @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = a0
			ex = a1
			if ex == 0 then
				res_val = 0
				res_ok = 0
			else
				t0 = mem64[st + sapphire.SN_MOD]
				mem64[state + sapphire.ST_CUR_MOD] = t0
				t0 = mem64[st + sapphire.SN_SCOPE]
				mem64[state + sapphire.ST_CUR_SCOPE] = t0
				t0 = mem64[st + sapphire.SN_OFFSET]
				t1 = mem64[state + sapphire.ST_ORG]
				t0 += t1
				mem64[state + sapphire.ST_CUR_DOLLAR] = t0
				t0 = smem32[st + sapphire.SN_FRAME_ID]
				mem64[state + sapphire.ST_EVAL_FRAME] = t0
				sv_allow = mem64[state + sapphire.ST_ALLOW_UNRES]
				sv_had = mem64[state + sapphire.ST_HAD_UNRES]
				t0 = 1
				mem64[state + sapphire.ST_ALLOW_UNRES] = t0
				t0 = 0
				mem64[state + sapphire.ST_HAD_UNRES] = t0
				saved_err = mem64[state + sapphire.ST_ERR_COUNT]
				a0 = ex
				invoke expr.eval
				mem64[state + sapphire.ST_ERR_COUNT] = saved_err
				t1 = mem64[state + sapphire.ST_HAD_UNRES]
				mem64[state + sapphire.ST_ALLOW_UNRES] = sv_allow
				mem64[state + sapphire.ST_HAD_UNRES] = sv_had
				if ev_ok == 0 then
					res_val = 0
					res_ok = 0
				else
					t0 = ev_fl
					t0 &= sapphire.EVF_UNRES | sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
					if t0 ~= 0 then
						res_val = 0
						res_ok = 0
					elseif t1 ~= 0 then
						res_val = 0
						res_ok = 0
					else
						if ev_hi ~= 0 then
							res_val = 0
							res_ok = 0
						else
							t0 = ev_lo
							t0 >>= 32
							if t0 ~= 0 then
								res_val = 0
								res_ok = 0
							else
								res_ok = 1
							end
						end
					end
				end
			end
		end
		ret
	end

// ============================================================================
// Finding Push Helpers
// ============================================================================

align 4
// grow_findings(arg0=AdviseCtx*, arg1=AdviseFinding*) — slow path: doubles findings buffer & pushes
grow_findings:
	do
		let ac_in @ abi.arg0, rec_in @ abi.arg1
		let a0 @ abi.arg0, r0 @ abi.ret0
		let src @ abi.arg1, dst @ abi.arg2, rem @ abi.arg3, val @ abi.arg4
		let ac @ abi.s0, rec @ abi.s1, len @ abi.s2, new_cap @ abi.s3
		assert_distinct r0, src
		assert_distinct r0, dst
		assert_distinct r0, rem
		assert_distinct r0, val
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ac = ac_in
			rec = rec_in
			len = mem64[ac + AC_FIND_LEN]
			new_cap = mem64[ac + AC_FIND_CAP]
			if new_cap == 0 then
				new_cap = 1024
			end
			while new_cap <=s len do
				new_cap <<= 1
			end
			a0 = new_cap
			a0 <<= 6
			invoke sys.alloc
			src = mem64[ac + AC_FINDINGS]
			dst = r0
			rem = len
			rem <<= 3
			while rem ~= 0 do
				val = mem64[src]
				mem64[dst] = val
				src += 8
				dst += 8
				rem -= 1
			end
			mem64[ac + AC_FINDINGS] = r0
			mem64[ac + AC_FIND_CAP] = new_cap
			dst = len
			dst <<= 6
			dst += r0
			val = mem64[rec + FD_RULE]
			mem64[dst + FD_RULE] = val
			val = mem64[rec + FD_FILE]
			mem64[dst + FD_FILE] = val
			val = mem64[rec + FD_LINE]
			mem64[dst + FD_LINE] = val
			val = mem64[rec + FD_MSG]
			mem64[dst + FD_MSG] = val
			val = mem64[rec + FD_ACT]
			mem64[dst + FD_ACT] = val
			val = mem64[rec + FD_CAN]
			mem64[dst + FD_CAN] = val
			val = mem64[rec + FD_EVS]
			mem64[dst + FD_EVS] = val
			val = mem64[rec + FD_CS]
			mem64[dst + FD_CS] = val
			len += 1
			mem64[ac + AC_FIND_LEN] = len
		end
		ret
	end

align 4
// push_finding_rec(arg0=AdviseCtx*, arg1=AdviseFinding*) — portable 2-arg record push
push_finding_rec:
	do
		let ac @ abi.arg0, rec @ abi.arg1
		let len @ abi.arg2, dst @ abi.arg3, val @ abi.arg4
		len = mem64[ac + AC_FIND_LEN]
		dst = mem64[ac + AC_FIND_CAP]
		// A fresh context has no backing array. grow_findings owns both the
		// initial allocation and subsequent growth.
		if len >=s dst then
			tail_invoke grow_findings
		end
		dst = len
		dst <<= 6
		val = mem64[ac + AC_FINDINGS]
		dst += val
		val = mem64[rec + FD_RULE]
		mem64[dst + FD_RULE] = val
		val = mem64[rec + FD_FILE]
		mem64[dst + FD_FILE] = val
		val = mem64[rec + FD_LINE]
		mem64[dst + FD_LINE] = val
		val = mem64[rec + FD_MSG]
		mem64[dst + FD_MSG] = val
		val = mem64[rec + FD_ACT]
		mem64[dst + FD_ACT] = val
		val = mem64[rec + FD_CAN]
		mem64[dst + FD_CAN] = val
		val = mem64[rec + FD_EVS]
		mem64[dst + FD_EVS] = val
		val = mem64[rec + FD_CS]
		mem64[dst + FD_CS] = val
		len += 1
		mem64[ac + AC_FIND_LEN] = len
		ret
	end

// ============================================================================
// x86 & AArch64 Register Bit & Condition Helpers
// ============================================================================

align 4
d_bit32_tbl:
	dword 1<<0,  1<<1,  1<<2,  1<<3,  1<<4,  1<<5,  1<<6,  1<<7
	dword 1<<8,  1<<9,  1<<10, 1<<11, 1<<12, 1<<13, 1<<14, 1<<15
	dword 1<<16, 1<<17, 1<<18, 1<<19, 1<<20, 1<<21, 1<<22, 1<<23
	dword 1<<24, 1<<25, 1<<26, 1<<27, 1<<28, 1<<29, 1<<30, 1<<31

align 4
// x86_reg_bit(arg0=cls, arg1=num) -> ret0=bitmask
x86_reg_bit:
	do
		let cls @ abi.arg0, num @ abi.arg1, tbl @ abi.arg2, res @ abi.ret0
		if cls == x86_enc.XR_GP8H then
			num -= 4
			if num <u 4 then
				addr.near @tbl, d_bit32_tbl
				res = mem32[tbl + num * 4]
				ret
			end
			res = 0
			ret
		end
		if cls == x86_enc.XR_GP64 then
			if num <u 16 then
				addr.near @tbl, d_bit32_tbl
				res = mem32[tbl + num * 4]
				ret
			end
			res = 0
			ret
		end
		if cls == x86_enc.XR_GP32 then
			if num <u 16 then
				addr.near @tbl, d_bit32_tbl
				res = mem32[tbl + num * 4]
				ret
			end
			res = 0
			ret
		end
		if cls == x86_enc.XR_GP16 then
			if num <u 16 then
				addr.near @tbl, d_bit32_tbl
				res = mem32[tbl + num * 4]
				ret
			end
			res = 0
			ret
		end
		if cls == x86_enc.XR_GP8 then
			if num <u 16 then
				addr.near @tbl, d_bit32_tbl
				res = mem32[tbl + num * 4]
				ret
			end
		end
		res = 0
		ret
	end

// x86_op_read_regs(arg0=X86Op*) -> ret0=mask
x86_op_read_regs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, kind @ abi.arg2, r0 @ abi.ret0
		let op @ abi.s0, m @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			op = a0
			kind:32 = mem8[op + x86_enc.XO_KIND]
			if kind == x86_enc.XOP_REG then
				a0 = smem8[op + x86_enc.XO_RCLS]
				a1:32 = mem8[op + x86_enc.XO_RNUM]
				invoke x86_reg_bit
			else
				if kind == x86_enc.XOP_MEM then
					a0 = mem64[op + x86_enc.XO_BASE_CLS]
					a1 = mem64[op + x86_enc.XO_BASE_NUM]
					invoke x86_reg_bit
					m = r0
					a0:32 = mem8[op + x86_enc.XO_IDX_CLS]
					a1:32 = mem8[op + x86_enc.XO_IDX_NUM]
					invoke x86_reg_bit
					r0 |= m
				else
					r0 = 0
				end
			end
		end
		ret
	end

// x86_cc_read_flags(arg0=cc_str) -> ret0=XF_* mask (0 if not cc)
x86_cc_read_flags:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0, tbl @ abi.s1, res @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s = a0
			res = 0
			addr.near @tbl, d_xcc_tbl
			a1 = mem64[tbl]
			while a1 ~= 0 do
				addr.near @a0, d_xcc_tbl
				a1 += a0
				a0 = s
				invoke sys.streq
				if r0 ~= 0 then
					res = mem64[tbl + 8]
					break
				end
				tbl += 16
				a1 = mem64[tbl]
			end
			r0 = res
		end
		ret
	end

align 8
d_xcc_tbl:
	qword d_cc_z - d_xcc_tbl,   XF_ZF
	qword d_cc_e - d_xcc_tbl,   XF_ZF
	qword d_cc_nz - d_xcc_tbl,  XF_ZF
	qword d_cc_ne - d_xcc_tbl,  XF_ZF
	qword d_cc_c - d_xcc_tbl,   XF_CF
	qword d_cc_b - d_xcc_tbl,   XF_CF
	qword d_cc_nae - d_xcc_tbl, XF_CF
	qword d_cc_nc - d_xcc_tbl,  XF_CF
	qword d_cc_ae - d_xcc_tbl,  XF_CF
	qword d_cc_nb - d_xcc_tbl,  XF_CF
	qword d_cc_s - d_xcc_tbl,   XF_SF
	qword d_cc_ns - d_xcc_tbl,  XF_SF
	qword d_cc_o - d_xcc_tbl,   XF_OF
	qword d_cc_no - d_xcc_tbl,  XF_OF
	qword d_cc_p - d_xcc_tbl,   XF_PF
	qword d_cc_pe - d_xcc_tbl,  XF_PF
	qword d_cc_np - d_xcc_tbl,  XF_PF
	qword d_cc_po - d_xcc_tbl,  XF_PF
	qword d_cc_be - d_xcc_tbl,  XF_CF | XF_ZF
	qword d_cc_na - d_xcc_tbl,  XF_CF | XF_ZF
	qword d_cc_a - d_xcc_tbl,   XF_CF | XF_ZF
	qword d_cc_nbe - d_xcc_tbl, XF_CF | XF_ZF
	qword d_cc_l - d_xcc_tbl,   XF_SF | XF_OF
	qword d_cc_nge - d_xcc_tbl, XF_SF | XF_OF
	qword d_cc_ge - d_xcc_tbl,  XF_SF | XF_OF
	qword d_cc_nl - d_xcc_tbl,  XF_SF | XF_OF
	qword d_cc_le - d_xcc_tbl,  XF_ZF | XF_SF | XF_OF
	qword d_cc_ng - d_xcc_tbl,  XF_ZF | XF_SF | XF_OF
	qword d_cc_g - d_xcc_tbl,   XF_ZF | XF_SF | XF_OF
	qword d_cc_nle - d_xcc_tbl, XF_ZF | XF_SF | XF_OF
	qword 0, 0

d_cc_z:   byte "z",0
d_cc_e:   byte "e",0
d_cc_nz:  byte "nz",0
d_cc_ne:  byte "ne",0
d_cc_c:   byte "c",0
d_cc_b:   byte "b",0
d_cc_nae: byte "nae",0
d_cc_nc:  byte "nc",0
d_cc_ae:  byte "ae",0
d_cc_nb:  byte "nb",0
d_cc_s:   byte "s",0
d_cc_ns:  byte "ns",0
d_cc_o:   byte "o",0
d_cc_no:  byte "no",0
d_cc_p:   byte "p",0
d_cc_pe:  byte "pe",0
d_cc_np:  byte "np",0
d_cc_po:  byte "po",0
d_cc_be:  byte "be",0
d_cc_na:  byte "na",0
d_cc_a:   byte "a",0
d_cc_nbe: byte "nbe",0
d_cc_l:   byte "l",0
d_cc_nge: byte "nge",0
d_cc_ge:  byte "ge",0
d_cc_nl:  byte "nl",0
d_cc_le:  byte "le",0
d_cc_ng:  byte "ng",0
d_cc_g:   byte "g",0
d_cc_nle: byte "nle",0

align 4
// a64_reg_bit(arg0=cls, arg1=num) -> ret0=bitmask
a64_reg_bit:
	do
		let cls @ abi.arg0, num @ abi.arg1, tbl @ abi.arg2, res @ abi.ret0
		if cls == a64_enc.RCLS_SP then
			movi @res, 1 << 31
			ret
		end
		if cls == a64_enc.RCLS_WSP then
			movi @res, 1 << 31
			ret
		end
		if cls == a64_enc.RCLS_X then
			if num <u 31 then
				addr.near @tbl, d_bit32_tbl
				res = mem32[tbl + num * 4]
				ret
			end
			res = 0
			ret
		end
		if cls == a64_enc.RCLS_W then
			if num <u 31 then
				addr.near @tbl, d_bit32_tbl
				res = mem32[tbl + num * 4]
				ret
			end
		end
		res = 0
		ret
	end

// a64_op_read_regs(arg0=A64Op*) -> ret0=mask
a64_op_read_regs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, kind @ abi.arg2, tbl @ abi.arg3, r0 @ abi.ret0
		let op @ abi.s0, m @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			op = a0
			kind:32 = mem16[op + a64_enc.AO_KIND]
			if kind == a64_enc.AOP_REG then
				a0:32 = mem16[op + a64_enc.AO_A]
				a1 = mem64[op + a64_enc.AO_B]
				invoke a64_reg_bit
			else
				if kind == a64_enc.AOP_MEM then
					a1 = mem64[op + a64_enc.AO_B]
					if a1 == 31 then
						movi @m, 1 << 31
					else
						if a1 <u 31 then
							addr.near @tbl, d_bit32_tbl
							m = mem32[tbl + a1 * 4]
						else
							m = 0
						end
					end
					kind:32 = mem16[op + a64_enc.AO_A]
					if kind == a64_enc.AMEM_REG then
						a1:32 = mem8[op + a64_enc.AO_D]
						if a1 <u 31 then
							addr.near @tbl, d_bit32_tbl
							kind = mem32[tbl + a1 * 4]
							m |= kind
						end
					elseif kind == a64_enc.AMEM_POST_REG then
						a1 = mem64[op + a64_enc.AO_E]
						if a1 <u 31 then
							addr.near @tbl, d_bit32_tbl
							kind = mem32[tbl + a1 * 4]
							m |= kind
						end
					end
					r0 = m
				else
					r0 = 0
				end
			end
		end
		ret
	end

// a64_cond_read_flags(arg0=cond 0..15) -> ret0=AF_*
a64_cond_read_flags:
	do
		let cond @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		if cond >=u 16 then
			res = AF_ALL
			ret
		end
		addr.near @tbl, d_acrf_tbl
		res = mem8[tbl + cond]
		ret
	end
d_acrf_tbl:
	byte AF_Z, AF_Z, AF_C, AF_C, AF_N, AF_N, AF_V, AF_V
	byte AF_C | AF_Z, AF_C | AF_Z, AF_N | AF_V, AF_N | AF_V
	byte AF_Z | AF_N | AF_V, AF_Z | AF_N | AF_V, 0, 0

// ============================================================================
// CFG Builder & Backward Flag/GPR Liveness
// ============================================================================

align 4
// analyze_a64_cfg_entry(arg0=A64Insn*, arg1=CfgRec*)
analyze_a64_cfg_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg2, u1 @ abi.arg3
		let rec @ abi.s0, mnem @ abi.s1, nops @ abi.s2, ops @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: u64, mode: u64), align 16
			rec = a1
			nops = 0
			ops = 0
			// mode: 0=done, 1=esc, 2=set_esc_rf, 3=store_all, 4=rd_op0_rest
			t0 = 0
			mem64[stack + frame.mode] = t0
			if a0 == 0 then
				t0 = 1
				mem64[stack + frame.mode] = t0
			else
				mnem = mem64[a0 + a64_enc.AI_MNEM]
				if mnem == 0 then
					t0 = 1
					mem64[stack + frame.mode] = t0
				else
					nops = mem64[a0 + a64_enc.AI_NOPS]
					ops = a0
					ops += a64_enc.AI_OPS

					// ret
					a0 = mnem
					addr.near @a1, m_ret
					invoke sys.streq
					if r0 ~= 0 then
						t0 = CFM_ESCAPES | CFM_RET
						mem64[rec + CF_META] = t0
						t0 = 2
						mem64[stack + frame.mode] = t0
					else
						// bl
						a0 = mnem
						addr.near @a1, m_bl
						invoke sys.streq
						if r0 ~= 0 then
							t0 = CFM_ESCAPES | CFM_CALL
							mem64[rec + CF_META] = t0
							if nops == 1 then
								t0:32 = mem16[ops + a64_enc.AO_KIND]
								if t0 == a64_enc.AOP_IMM then
									t0 = mem64[ops + a64_enc.AO_E]
									mem64[rec + CF_BRTGT] = t0
								end
							end
							t0 = 2
							mem64[stack + frame.mode] = t0
						else
							// b
							a0 = mnem
							addr.near @a1, m_b
							invoke sys.streq
							if r0 ~= 0 then
								if nops == 1 then
									t0:32 = mem16[ops + a64_enc.AO_KIND]
									if t0 == a64_enc.AOP_IMM then
										t0 = CFM_UNCOND
										mem64[rec + CF_META] = t0
										t0 = mem64[ops + a64_enc.AO_E]
										mem64[rec + CF_BRTGT] = t0
									else
										t0 = 1
										mem64[stack + frame.mode] = t0
									end
								else
									t0 = 1
									mem64[stack + frame.mode] = t0
								end
							else
								// b.<cc>
								u0 = mem8[mnem]
								u1 = mem8[mnem + 1]
								if u0 == 'b' then
									if u1 == '.' then
										t0 = 1
									else
										t0 = 0
									end
								else
									t0 = 0
								end
								if t0 ~= 0 then
									if nops == 1 then
										t0:32 = mem16[ops + a64_enc.AO_KIND]
										if t0 == a64_enc.AOP_IMM then
											a0 = mnem
											a0 += 2
											invoke a64_enc.parse_cond
											if r0 >=s 0 then
												a0 := r0
												invoke a64_cond_read_flags
												mem64[rec + CF_RFLAGS] = r0
												t0 = CFM_COND
												mem64[rec + CF_META] = t0
												t0 = mem64[ops + a64_enc.AO_E]
												mem64[rec + CF_BRTGT] = t0
											else
												t0 = 1
												mem64[stack + frame.mode] = t0
											end
										else
											t0 = 1
											mem64[stack + frame.mode] = t0
										end
									else
										t0 = 1
										mem64[stack + frame.mode] = t0
									end
								else
									// cbz / cbnz
									a0 = mnem
									addr.near @a1, m_cbz
									invoke sys.streq
									if r0 == 0 then
										a0 = mnem
										addr.near @a1, m_cbnz
										invoke sys.streq
									end
									if r0 ~= 0 then
										if nops == 2 then
											t0 = ops
											t0 += a64_enc.AO_SIZE
											t1:32 = mem16[t0 + a64_enc.AO_KIND]
											if t1 == a64_enc.AOP_IMM then
												t1 = mem64[t0 + a64_enc.AO_E]
												mem64[rec + CF_BRTGT] = t1
												a0 = ops
												invoke a64_op_read_regs
												mem64[rec + CF_RREGS] = r0
												t0 = CFM_COND
												mem64[rec + CF_META] = t0
											else
												t0 = 1
												mem64[stack + frame.mode] = t0
											end
										else
											t0 = 1
											mem64[stack + frame.mode] = t0
										end
									else
										// tbz / tbnz
										a0 = mnem
										addr.near @a1, m_tbz
										invoke sys.streq
										if r0 == 0 then
											a0 = mnem
											addr.near @a1, m_tbnz
											invoke sys.streq
										end
										if r0 ~= 0 then
											if nops == 3 then
												t0 = ops
												t0 += AO_SIZE2
												t1:32 = mem16[t0 + a64_enc.AO_KIND]
												if t1 == a64_enc.AOP_IMM then
													t1 = mem64[t0 + a64_enc.AO_E]
													mem64[rec + CF_BRTGT] = t1
													a0 = ops
													invoke a64_op_read_regs
													mem64[rec + CF_RREGS] = r0
													t0 = CFM_COND
													mem64[rec + CF_META] = t0
												else
													t0 = 1
													mem64[stack + frame.mode] = t0
												end
											else
												t0 = 1
												mem64[stack + frame.mode] = t0
											end
										else
											// cmp / cmn / tst
											a0 = mnem
											addr.near @a1, m_cmp
											invoke sys.streq
											if r0 == 0 then
												a0 = mnem
												addr.near @a1, m_cmn
												invoke sys.streq
											end
											if r0 == 0 then
												a0 = mnem
												addr.near @a1, m_tst
												invoke sys.streq
											end
											if r0 ~= 0 then
												t0 = AF_ALL
												mem64[rec + CF_KFLAGS] = t0
												t0 = 3
												mem64[stack + frame.mode] = t0
											else
												// fcmp / fcmpe
												a0 = mnem
												addr.near @a1, d_aa_fcmp_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													t0 = AF_ALL
													mem64[rec + CF_KFLAGS] = t0
													t0 = 3
													mem64[stack + frame.mode] = t0
													goto .aa_dispatch
												end

												// ccmp / ccmn / fccmp / fccmpe (op3 is AOP_COND)
												a0 = mnem
												addr.near @a1, d_aa_ccmp_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													if nops == 4 then
														t0 = ops
														t0 += a64_enc.AO_SIZE
														t0 += AO_SIZE2
														t1:32 = mem16[t0 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_COND then
															a0:32 = mem16[t0 + a64_enc.AO_A]
															invoke a64_cond_read_flags
															mem64[rec + CF_RFLAGS] = r0
															t0 = AF_ALL
															mem64[rec + CF_KFLAGS] = t0
															t0 = 3
															mem64[stack + frame.mode] = t0
															goto .aa_dispatch
														end
													end
													t0 = 1
													mem64[stack + frame.mode] = t0
													goto .aa_dispatch
												end

												// adcs / sbcs / ngcs (read C, write NZCV)
												a0 = mnem
												addr.near @a1, d_aa_fcarry_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													t0 = AF_C
													mem64[rec + CF_RFLAGS] = t0
													t0 = AF_ALL
													mem64[rec + CF_KFLAGS] = t0
													t0 = 4
													mem64[stack + frame.mode] = t0
													goto .aa_dispatch
												end

												// adc / sbc / ngc (read C, preserve NZCV)
												a0 = mnem
												addr.near @a1, d_aa_carry_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													t0 = AF_C
													mem64[rec + CF_RFLAGS] = t0
													t0 = 4
													mem64[stack + frame.mode] = t0
													goto .aa_dispatch
												end

												// adds / subs / ands / bics / negs
												a0 = mnem
												addr.near @a1, d_aa_falu_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													t0 = AF_ALL
													mem64[rec + CF_KFLAGS] = t0
													t0 = 4
													mem64[stack + frame.mode] = t0
													goto .aa_dispatch
												end

												// csel / csinc / ... / fcsel
												a0 = mnem
												addr.near @a1, d_aa_csel_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													if nops == 0 then
														t0 = 1
														mem64[stack + frame.mode] = t0
													else
														t0 = nops
														t0 -= 1
														t1 = a64_enc.AO_SIZE
														t0 *= t1
														t0 += ops
														t1:32 = mem16[t0 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_COND then
															a0:32 = mem16[t0 + a64_enc.AO_A]
															invoke a64_cond_read_flags
															mem64[rec + CF_RFLAGS] = r0
															t0 = 4
															mem64[stack + frame.mode] = t0
														else
															t0 = 1
															mem64[stack + frame.mode] = t0
														end
													end
													goto .aa_dispatch
												end

												// Partial-dest write: movk / bfi / bfxil (read & write op0, read ops[1..])
												a0 = mnem
												addr.near @a1, d_aa_rmw_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													if nops ~= 0 then
														a0 = ops
														invoke a64_op_read_regs
														mem64[rec + CF_WREGS] = r0
													end
													t0 = 3
													mem64[stack + frame.mode] = t0
													goto .aa_dispatch
												end

												// 2-dest loads: ldp / ldnp / ldpsw
												a0 = mnem
												addr.near @a1, d_aa_ldp_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													if nops >=s 3 then
														a0 = ops
														invoke a64_op_read_regs
														idx = r0
														a0 = ops
														a0 += a64_enc.AO_SIZE
														invoke a64_op_read_regs
														idx |= r0
														a0 = ops
														a0 += AO_SIZE2
														t0:32 = mem16[a0 + a64_enc.AO_KIND]
														if t0 == a64_enc.AOP_MEM then
															t0:32 = mem16[a0 + a64_enc.AO_A]
															if t0 == a64_enc.AMEM_PRE then
																goto .aa_ldp_wb
															elseif t0 == a64_enc.AMEM_POST then
																.aa_ldp_wb:
																t1 = mem64[a0 + a64_enc.AO_B]
																if t1 == 31 then
																	movi @t0, 1 << 31
																	idx |= t0
																elseif t1 <u 31 then
																	addr.near @t0, d_bit32_tbl
																	t0 = mem32[t0 + t1 * 4]
																	idx |= t0
																end
															end
														end
														mem64[rec + CF_WREGS] = idx
														a0 = ops
														a0 += AO_SIZE2
														invoke a64_op_read_regs
														mem64[rec + CF_RREGS] = r0
													end
													goto .aa_dispatch
												end

												// Stores & prefetch (read all ops + base writeback)
												a0 = mnem
												addr.near @a1, d_aa_store_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													t0 = 3
													mem64[stack + frame.mode] = t0
													goto .aa_dispatch
												end

												// nop
												a0 = mnem
												addr.near @a1, m_nop
												invoke sys.streq
												if r0 ~= 0 then
													goto .aa_dispatch
												end

												// pure flag-preserving ALU / loads / scalar FP / NEON
												a0 = mnem
												addr.near @a1, d_aa_pure_tbl
												invoke str_in_tbl
												if r0 ~= 0 then
													t0 = 4
													mem64[stack + frame.mode] = t0
												else
													t0 = 1
													mem64[stack + frame.mode] = t0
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

			.aa_dispatch:
			t0 = mem64[stack + frame.mode]
			if t0 == 3 then
				// store_all / cmp / rmw: read all ops + base writeback
				t0 = 0
				mem64[stack + frame.acc] = t0
				idx = 0
				while idx <s nops do
					a0 = idx
					t1 = a64_enc.AO_SIZE
					a0 *= t1
					a0 += ops
					t0:32 = mem16[a0 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_MEM then
						t0:32 = mem16[a0 + a64_enc.AO_A]
						if t0 == a64_enc.AMEM_PRE then
							goto .aa_m3_wb
						elseif t0 == a64_enc.AMEM_POST then
							goto .aa_m3_wb
						elseif t0 == a64_enc.AMEM_POST_REG then
							.aa_m3_wb:
							t1 = mem64[a0 + a64_enc.AO_B]
							if t1 == 31 then
								movi @t0, 1 << 31
							elseif t1 <u 31 then
								addr.near @t0, d_bit32_tbl
								t0 = mem32[t0 + t1 * 4]
							else
								t0 = 0
							end
							t1 = mem64[rec + CF_WREGS]
							t1 |= t0
							mem64[rec + CF_WREGS] = t1
						end
					end
					invoke a64_op_read_regs
					t0 = mem64[stack + frame.acc]
					t0 |= r0
					mem64[stack + frame.acc] = t0
					idx += 1
				end
				t0 = mem64[stack + frame.acc]
				mem64[rec + CF_RREGS] = t0
			else
				if t0 == 4 then
					// rd_op0_rest: write op0, read ops[1..nops-1] + base writeback
					if nops ~= 0 then
						a0 = ops
						invoke a64_op_read_regs
						mem64[rec + CF_WREGS] = r0
						t0 = 0
						mem64[stack + frame.acc] = t0
						idx = 1
						while idx <s nops do
							a0 = idx
							t1 = a64_enc.AO_SIZE
							a0 *= t1
							a0 += ops
							t0:32 = mem16[a0 + a64_enc.AO_KIND]
							if t0 == a64_enc.AOP_MEM then
								t0:32 = mem16[a0 + a64_enc.AO_A]
								if t0 == a64_enc.AMEM_PRE then
									goto .aa_m4_wb
								elseif t0 == a64_enc.AMEM_POST then
									goto .aa_m4_wb
								elseif t0 == a64_enc.AMEM_POST_REG then
									.aa_m4_wb:
									t1 = mem64[a0 + a64_enc.AO_B]
									if t1 == 31 then
										movi @t0, 1 << 31
									elseif t1 <u 31 then
										addr.near @t0, d_bit32_tbl
										t0 = mem32[t0 + t1 * 4]
									else
										t0 = 0
									end
									t1 = mem64[rec + CF_WREGS]
									t1 |= t0
									mem64[rec + CF_WREGS] = t1
								end
							end
							invoke a64_op_read_regs
							t0 = mem64[stack + frame.acc]
							t0 |= r0
							mem64[stack + frame.acc] = t0
							idx += 1
						end
						t0 = mem64[stack + frame.acc]
						mem64[rec + CF_RREGS] = t0
					end
				else
					if t0 == 1 then
						t1 = CFM_ESCAPES
						mem64[rec + CF_META] = t1
					end
					if t0 ~= 0 then
						// mode 1 or 2: set_esc_rf
						t1 = AF_ALL
						mem64[rec + CF_RFLAGS] = t1
						movi @t1, AREG_ALL
						mem64[rec + CF_RREGS] = t1
					end
				end
			end
		end
		ret
	end

align 8
d_aa_fcmp_tbl:
	qword d_m_fcmp - d_aa_fcmp_tbl, d_m_fcmpe - d_aa_fcmp_tbl, 0
d_aa_ccmp_tbl:
	qword d_m_ccmp - d_aa_ccmp_tbl, d_m_ccmn - d_aa_ccmp_tbl, d_m_fccmp - d_aa_ccmp_tbl, d_m_fccmpe - d_aa_ccmp_tbl, 0
d_aa_carry_tbl:
	qword d_m_adc - d_aa_carry_tbl, d_m_sbc - d_aa_carry_tbl, d_m_ngc - d_aa_carry_tbl, 0
d_aa_fcarry_tbl:
	qword d_m_adcs - d_aa_fcarry_tbl, d_m_sbcs - d_aa_fcarry_tbl, d_m_ngcs - d_aa_fcarry_tbl, 0
d_aa_falu_tbl:
	qword m_adds - d_aa_falu_tbl, m_subs - d_aa_falu_tbl, m_ands - d_aa_falu_tbl, m_bics - d_aa_falu_tbl, m_negs - d_aa_falu_tbl, 0
d_aa_csel_tbl:
	qword d_m_csel - d_aa_csel_tbl, d_m_csinc - d_aa_csel_tbl, d_m_csinv - d_aa_csel_tbl, d_m_csneg - d_aa_csel_tbl, d_m_cset - d_aa_csel_tbl, d_m_csetm - d_aa_csel_tbl
	qword d_m_cinc - d_aa_csel_tbl, d_m_cinv - d_aa_csel_tbl, d_m_cneg - d_aa_csel_tbl, d_m_fcsel - d_aa_csel_tbl, 0
d_aa_rmw_tbl:
	qword d_m_movk - d_aa_rmw_tbl, d_m_bfi - d_aa_rmw_tbl, d_m_bfxil - d_aa_rmw_tbl, 0
d_aa_ldp_tbl:
	qword m_ldp - d_aa_ldp_tbl, d_m_ldnp - d_aa_ldp_tbl, d_m_ldpsw - d_aa_ldp_tbl, 0
d_aa_store_tbl:
	qword m_stp - d_aa_store_tbl, m_str - d_aa_store_tbl, m_strb - d_aa_store_tbl, m_strh - d_aa_store_tbl, m_stur - d_aa_store_tbl
	qword d_m_sturb - d_aa_store_tbl, d_m_sturh - d_aa_store_tbl, d_m_stnp - d_aa_store_tbl
	qword d_m_stlr - d_aa_store_tbl, d_m_stlrb - d_aa_store_tbl, d_m_stlrh - d_aa_store_tbl
	qword d_m_st1 - d_aa_store_tbl, d_m_st2 - d_aa_store_tbl, d_m_st3 - d_aa_store_tbl, d_m_st4 - d_aa_store_tbl, d_m_prfm - d_aa_store_tbl, 0
d_aa_pure_tbl:
	qword m_add - d_aa_pure_tbl, m_sub - d_aa_pure_tbl, m_and - d_aa_pure_tbl, d_m_orr - d_aa_pure_tbl, d_m_eor - d_aa_pure_tbl, d_m_bic - d_aa_pure_tbl, d_m_orn - d_aa_pure_tbl, d_m_eon - d_aa_pure_tbl
	qword d_m_mvn - d_aa_pure_tbl, d_m_neg - d_aa_pure_tbl, m_mov - d_aa_pure_tbl, d_m_movz - d_aa_pure_tbl, d_m_movn - d_aa_pure_tbl, d_m_adr - d_aa_pure_tbl, d_m_adrp - d_aa_pure_tbl
	qword d_m_lsl - d_aa_pure_tbl, d_m_lsr - d_aa_pure_tbl, d_m_asr - d_aa_pure_tbl, d_m_ror - d_aa_pure_tbl, m_mul - d_aa_pure_tbl, d_m_mneg - d_aa_pure_tbl, d_m_madd - d_aa_pure_tbl, d_m_msub - d_aa_pure_tbl
	qword d_m_umull - d_aa_pure_tbl, d_m_smull - d_aa_pure_tbl, d_m_umaddl - d_aa_pure_tbl, d_m_smaddl - d_aa_pure_tbl, d_m_umsubl - d_aa_pure_tbl, d_m_smsubl - d_aa_pure_tbl, d_m_umulh - d_aa_pure_tbl, d_m_smulh - d_aa_pure_tbl
	qword d_m_udiv - d_aa_pure_tbl, d_m_sdiv - d_aa_pure_tbl, d_m_rbit - d_aa_pure_tbl, d_m_rev - d_aa_pure_tbl, d_m_rev16 - d_aa_pure_tbl, d_m_rev32 - d_aa_pure_tbl, d_m_clz - d_aa_pure_tbl, d_m_cls - d_aa_pure_tbl
	qword d_m_sxtb - d_aa_pure_tbl, d_m_sxth - d_aa_pure_tbl, d_m_sxtw - d_aa_pure_tbl, d_m_uxtb - d_aa_pure_tbl, d_m_uxth - d_aa_pure_tbl, d_m_uxtw - d_aa_pure_tbl
	qword d_m_ubfx - d_aa_pure_tbl, d_m_sbfx - d_aa_pure_tbl, d_m_ubfiz - d_aa_pure_tbl, d_m_sbfiz - d_aa_pure_tbl, d_m_extr - d_aa_pure_tbl
	qword m_ldr - d_aa_pure_tbl, m_ldrb - d_aa_pure_tbl, m_ldrh - d_aa_pure_tbl, d_m_ldrsb - d_aa_pure_tbl, d_m_ldrsh - d_aa_pure_tbl, m_ldrsw - d_aa_pure_tbl, m_ldur - d_aa_pure_tbl
	qword d_m_ldurb - d_aa_pure_tbl, d_m_ldurh - d_aa_pure_tbl, d_m_ldursb - d_aa_pure_tbl, d_m_ldursh - d_aa_pure_tbl, d_m_ldursw - d_aa_pure_tbl
	qword d_m_ldar - d_aa_pure_tbl, d_m_ldarb - d_aa_pure_tbl, d_m_ldarh - d_aa_pure_tbl, d_m_ld1 - d_aa_pure_tbl, d_m_ld2 - d_aa_pure_tbl, d_m_ld3 - d_aa_pure_tbl, d_m_ld4 - d_aa_pure_tbl
	qword d_m_fmov - d_aa_pure_tbl, d_m_fadd - d_aa_pure_tbl, d_m_fsub - d_aa_pure_tbl, d_m_fmul - d_aa_pure_tbl, d_m_fdiv - d_aa_pure_tbl
	qword d_m_fmadd - d_aa_pure_tbl, d_m_fmsub - d_aa_pure_tbl, d_m_fnmadd - d_aa_pure_tbl, d_m_fnmsub - d_aa_pure_tbl
	qword d_m_fneg - d_aa_pure_tbl, d_m_fabs - d_aa_pure_tbl, d_m_fsqrt - d_aa_pure_tbl, d_m_fmin - d_aa_pure_tbl, d_m_fmax - d_aa_pure_tbl, d_m_fminnm - d_aa_pure_tbl, d_m_fmaxnm - d_aa_pure_tbl
	qword d_m_fcvt - d_aa_pure_tbl, d_m_fcvtzs - d_aa_pure_tbl, d_m_fcvtzu - d_aa_pure_tbl, d_m_fcvtns - d_aa_pure_tbl, d_m_fcvtnu - d_aa_pure_tbl
	qword d_m_fcvtms - d_aa_pure_tbl, d_m_fcvtmu - d_aa_pure_tbl, d_m_fcvtps - d_aa_pure_tbl, d_m_fcvtpu - d_aa_pure_tbl
	qword d_m_frintn - d_aa_pure_tbl, d_m_frintp - d_aa_pure_tbl, d_m_frintm - d_aa_pure_tbl, d_m_frintz - d_aa_pure_tbl, d_m_frinta - d_aa_pure_tbl
	qword d_m_scvtf - d_aa_pure_tbl, d_m_ucvtf - d_aa_pure_tbl
	qword d_m_dup - d_aa_pure_tbl, d_m_ins - d_aa_pure_tbl, d_m_umov - d_aa_pure_tbl, d_m_smov - d_aa_pure_tbl
	qword d_m_addp - d_aa_pure_tbl, d_m_cnt - d_aa_pure_tbl, d_m_ext - d_aa_pure_tbl, d_m_rev64 - d_aa_pure_tbl, d_m_shl - d_aa_pure_tbl, d_m_ushr - d_aa_pure_tbl, d_m_sshr - d_aa_pure_tbl
	qword d_m_zip1 - d_aa_pure_tbl, d_m_zip2 - d_aa_pure_tbl, d_m_uzp1 - d_aa_pure_tbl, d_m_uzp2 - d_aa_pure_tbl, d_m_trn1 - d_aa_pure_tbl, d_m_trn2 - d_aa_pure_tbl
	qword d_m_tbl - d_aa_pure_tbl, d_m_bsl - d_aa_pure_tbl, d_m_bit - d_aa_pure_tbl, d_m_bif - d_aa_pure_tbl
	qword d_m_cmeq - d_aa_pure_tbl, d_m_cmgt - d_aa_pure_tbl, d_m_cmge - d_aa_pure_tbl, d_m_cmhi - d_aa_pure_tbl, d_m_cmhs - d_aa_pure_tbl
	qword d_m_eor3 - d_aa_pure_tbl, d_m_xar - d_aa_pure_tbl, d_m_sha256h - d_aa_pure_tbl, d_m_sha256h2 - d_aa_pure_tbl, d_m_sha256su0 - d_aa_pure_tbl, d_m_sha256su1 - d_aa_pure_tbl
	qword d_m_aese - d_aa_pure_tbl, d_m_aesd - d_aa_pure_tbl, d_m_aesmc - d_aa_pure_tbl, d_m_aesimc - d_aa_pure_tbl, d_m_pmull - d_aa_pure_tbl, d_m_pmull2 - d_aa_pure_tbl
	qword 0

d_m_fcmp:     byte "fcmp",0
d_m_fcmpe:    byte "fcmpe",0
d_m_ccmp:     byte "ccmp",0
d_m_ccmn:     byte "ccmn",0
d_m_fccmp:    byte "fccmp",0
d_m_fccmpe:   byte "fccmpe",0
d_m_adc:      byte "adc",0
d_m_sbc:      byte "sbc",0
d_m_ngc:      byte "ngc",0
d_m_adcs:     byte "adcs",0
d_m_sbcs:     byte "sbcs",0
d_m_ngcs:     byte "ngcs",0
d_m_fcsel:    byte "fcsel",0
d_m_bfi:      byte "bfi",0
d_m_bfxil:    byte "bfxil",0
d_m_ldnp:     byte "ldnp",0
d_m_ldpsw:    byte "ldpsw",0
d_m_sturb:    byte "sturb",0
d_m_sturh:    byte "sturh",0
d_m_stnp:     byte "stnp",0
d_m_stlr:     byte "stlr",0
d_m_stlrb:    byte "stlrb",0
d_m_stlrh:    byte "stlrh",0
d_m_st1:      byte "st1",0
d_m_st2:      byte "st2",0
d_m_st3:      byte "st3",0
d_m_st4:      byte "st4",0
d_m_prfm:     byte "prfm",0
d_m_umull:    byte "umull",0
d_m_smull:    byte "smull",0
d_m_umaddl:   byte "umaddl",0
d_m_smaddl:   byte "smaddl",0
d_m_umsubl:   byte "umsubl",0
d_m_smsubl:   byte "smsubl",0
d_m_umulh:    byte "umulh",0
d_m_smulh:    byte "smulh",0
d_m_uxtw:     byte "uxtw",0
d_m_ubfx:     byte "ubfx",0
d_m_sbfx:     byte "sbfx",0
d_m_ubfiz:    byte "ubfiz",0
d_m_sbfiz:    byte "sbfiz",0
d_m_extr:     byte "extr",0
d_m_ldurb:    byte "ldurb",0
d_m_ldurh:    byte "ldurh",0
d_m_ldursb:   byte "ldursb",0
d_m_ldursh:   byte "ldursh",0
d_m_ldursw:   byte "ldursw",0
d_m_ldar:     byte "ldar",0
d_m_ldarb:    byte "ldarb",0
d_m_ldarh:    byte "ldarh",0
d_m_ld1:      byte "ld1",0
d_m_ld2:      byte "ld2",0
d_m_ld3:      byte "ld3",0
d_m_ld4:      byte "ld4",0
d_m_fmov:     byte "fmov",0
d_m_fadd:     byte "fadd",0
d_m_fsub:     byte "fsub",0
d_m_fmul:     byte "fmul",0
d_m_fdiv:     byte "fdiv",0
d_m_fmadd:    byte "fmadd",0
d_m_fmsub:    byte "fmsub",0
d_m_fnmadd:   byte "fnmadd",0
d_m_fnmsub:   byte "fnmsub",0
d_m_fneg:     byte "fneg",0
d_m_fabs:     byte "fabs",0
d_m_fsqrt:    byte "fsqrt",0
d_m_fmin:     byte "fmin",0
d_m_fmax:     byte "fmax",0
d_m_fminnm:   byte "fminnm",0
d_m_fmaxnm:   byte "fmaxnm",0
d_m_fcvt:     byte "fcvt",0
d_m_fcvtzs:   byte "fcvtzs",0
d_m_fcvtzu:   byte "fcvtzu",0
d_m_fcvtns:   byte "fcvtns",0
d_m_fcvtnu:   byte "fcvtnu",0
d_m_fcvtms:   byte "fcvtms",0
d_m_fcvtmu:   byte "fcvtmu",0
d_m_fcvtps:   byte "fcvtps",0
d_m_fcvtpu:   byte "fcvtpu",0
d_m_frintn:   byte "frintn",0
d_m_frintp:   byte "frintp",0
d_m_frintm:   byte "frintm",0
d_m_frintz:   byte "frintz",0
d_m_frinta:   byte "frinta",0
d_m_scvtf:    byte "scvtf",0
d_m_ucvtf:    byte "ucvtf",0
d_m_dup:      byte "dup",0
d_m_ins:      byte "ins",0
d_m_umov:     byte "umov",0
d_m_smov:     byte "smov",0
d_m_addp:     byte "addp",0
d_m_cnt:      byte "cnt",0
d_m_ext:      byte "ext",0
d_m_rev64:    byte "rev64",0
d_m_shl:      byte "shl",0
d_m_ushr:     byte "ushr",0
d_m_sshr:     byte "sshr",0
d_m_zip1:     byte "zip1",0
d_m_zip2:     byte "zip2",0
d_m_uzp1:     byte "uzp1",0
d_m_uzp2:     byte "uzp2",0
d_m_trn1:     byte "trn1",0
d_m_trn2:     byte "trn2",0
d_m_tbl:      byte "tbl",0
d_m_bsl:      byte "bsl",0
d_m_bit:      byte "bit",0
d_m_bif:      byte "bif",0
d_m_cmeq:     byte "cmeq",0
d_m_cmgt:     byte "cmgt",0
d_m_cmge:     byte "cmge",0
d_m_cmhi:     byte "cmhi",0
d_m_cmhs:     byte "cmhs",0
d_m_eor3:     byte "eor3",0
d_m_xar:      byte "xar",0
d_m_sha256h:  byte "sha256h",0
d_m_sha256h2: byte "sha256h2",0
d_m_sha256su0: byte "sha256su0",0
d_m_sha256su1: byte "sha256su1",0
d_m_aese:     byte "aese",0
d_m_aesd:     byte "aesd",0
d_m_aesmc:    byte "aesmc",0
d_m_aesimc:   byte "aesimc",0
d_m_pmull:    byte "pmull",0
d_m_pmull2:   byte "pmull2",0

m_ret:   byte "ret",0
m_bl:    byte "bl",0
m_b:     byte "b",0
m_cbz:   byte "cbz",0
m_cbnz:  byte "cbnz",0
m_tbz:   byte "tbz",0
m_tbnz:  byte "tbnz",0
m_cmp:   byte "cmp",0
m_cmn:   byte "cmn",0
m_tst:   byte "tst",0
m_adds:  byte "adds",0
m_subs:  byte "subs",0
m_ands:  byte "ands",0
m_bics:  byte "bics",0
m_negs:  byte "negs",0
d_m_csel:  byte "csel",0
d_m_csinc: byte "csinc",0
d_m_csinv: byte "csinv",0
d_m_csneg: byte "csneg",0
d_m_cset:  byte "cset",0
d_m_csetm: byte "csetm",0
d_m_cinc:  byte "cinc",0
d_m_cinv:  byte "cinv",0
d_m_cneg:  byte "cneg",0
d_m_movk:  byte "movk",0
m_ldp:   byte "ldp",0
m_stp:   byte "stp",0
m_str:   byte "str",0
m_strb:  byte "strb",0
m_strh:  byte "strh",0
m_stur:  byte "stur",0
m_nop:   byte "nop",0
m_add:   byte "add",0
m_sub:   byte "sub",0
m_and:   byte "and",0
d_m_orr:   byte "orr",0
d_m_eor:   byte "eor",0
d_m_bic:   byte "bic",0
d_m_orn:   byte "orn",0
d_m_eon:   byte "eon",0
d_m_mvn:   byte "mvn",0
d_m_neg:   byte "neg",0
m_mov:   byte "mov",0
d_m_movz:  byte "movz",0
d_m_movn:  byte "movn",0
d_m_adr:   byte "adr",0
d_m_adrp:  byte "adrp",0
d_m_lsl:   byte "lsl",0
d_m_lsr:   byte "lsr",0
d_m_asr:   byte "asr",0
d_m_ror:   byte "ror",0
m_mul:   byte "mul",0
d_m_mneg:  byte "mneg",0
d_m_madd:  byte "madd",0
d_m_msub:  byte "msub",0
d_m_udiv:  byte "udiv",0
d_m_sdiv:  byte "sdiv",0
d_m_rbit:  byte "rbit",0
d_m_rev:   byte "rev",0
d_m_rev16: byte "rev16",0
d_m_rev32: byte "rev32",0
d_m_clz:   byte "clz",0
d_m_cls:   byte "cls",0
d_m_sxtb:  byte "sxtb",0
d_m_sxth:  byte "sxth",0
d_m_sxtw:  byte "sxtw",0
d_m_uxtb:  byte "uxtb",0
d_m_uxth:  byte "uxth",0
m_ldr:   byte "ldr",0
m_ldrb:  byte "ldrb",0
m_ldrh:  byte "ldrh",0
d_m_ldrsb: byte "ldrsb",0
d_m_ldrsh: byte "ldrsh",0
m_ldrsw: byte "ldrsw",0
m_ldur:  byte "ldur",0

align 4
// analyze_x86_cfg_entry(arg0=X86Insn*, arg1=CfgRec*)
analyze_x86_cfg_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg2, u1 @ abi.arg3
		let rec @ abi.s0, mnem @ abi.s1, nops @ abi.s2, ops @ abi.s3, aux @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mode: u64, idx: u64), align 16
			rec = a1
			nops = 0
			ops = 0
			// mode: 0=done, 1=esc, 2=set_esc_rf, 3=kill_all_read_2
			t0 = 0
			mem64[stack + frame.mode] = t0
			if a0 == 0 then
				t0 = 1
				mem64[stack + frame.mode] = t0
			else
				mnem = mem64[a0 + x86_enc.XI_MNEM]
				if mnem == 0 then
					t0 = 1
					mem64[stack + frame.mode] = t0
				else
					nops:32 = mem8[a0 + x86_enc.XI_NOPS]
					ops = a0
					ops += x86_enc.XI_OPS

					// REP string instructions have implicit address and count
					// operands. Record them for liveness and alias checking.
					t0:32 = mem8[a0 + x86_enc.XI_REP]
					if t0 ~= 0 then
						a0 = mnem
						addr.near @a1, d_rep_moves
						invoke str_has_prefix
						if r0 ~= 0 then
							t0 = 194 // rcx, rsi, rdi
							mem64[rec + CF_WREGS] = t0
							mem64[rec + CF_RREGS] = t0
							goto .x86_done
						end
						a0 = mnem
						addr.near @a1, d_rep_stores
						invoke str_has_prefix
						if r0 ~= 0 then
							t0 = 130 // rcx, rdi
							mem64[rec + CF_WREGS] = t0
							t0 |= 1
							mem64[rec + CF_RREGS] = t0
							goto .x86_done
						end
						a0 = mnem
						addr.near @a1, d_rep_loads
						invoke str_has_prefix
						if r0 ~= 0 then
							t0 = 67 // rax, rcx, rsi (a zero count preserves rax)
							mem64[rec + CF_WREGS] = t0
							mem64[rec + CF_RREGS] = t0
							goto .x86_done
						end
						a0 = mnem
						addr.near @a1, d_rep_compares
						invoke str_has_prefix
						if r0 ~= 0 then
							t0 = 194
							mem64[rec + CF_WREGS] = t0
							mem64[rec + CF_RREGS] = t0
							goto .x86_done
						end
						a0 = mnem
						addr.near @a1, d_rep_scans
						invoke str_has_prefix
						if r0 ~= 0 then
							t0 = 130
							mem64[rec + CF_WREGS] = t0
							t0 |= 1
							mem64[rec + CF_RREGS] = t0
							goto .x86_done
						end
					end
					// ret
					a0 = mnem
					addr.near @a1, m_ret
					invoke sys.streq
					if r0 ~= 0 then
						t0 = CFM_ESCAPES | CFM_RET
						mem64[rec + CF_META] = t0
						t0 = 2
						mem64[stack + frame.mode] = t0
					else
						// call
						a0 = mnem
						addr.near @a1, xm_call
						invoke sys.streq
						if r0 ~= 0 then
							t0 = CFM_ESCAPES | CFM_CALL
							mem64[rec + CF_META] = t0
							if nops == 1 then
								t0:32 = mem8[ops + x86_enc.XO_KIND]
								if t0 == x86_enc.XOP_IMM then
									t0 = mem64[ops + x86_enc.XO_BASE_CLS]
									mem64[rec + CF_BRTGT] = t0
								end
							end
							t0 = 2
							mem64[stack + frame.mode] = t0
						else
							// jmp
							a0 = mnem
							addr.near @a1, xm_jmp
							invoke sys.streq
							if r0 ~= 0 then
								if nops == 1 then
									t0:32 = mem8[ops + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_IMM then
										t0 = CFM_UNCOND
										mem64[rec + CF_META] = t0
										t0 = mem64[ops + x86_enc.XO_BASE_CLS]
										mem64[rec + CF_BRTGT] = t0
									else
										t0 = 1
										mem64[stack + frame.mode] = t0
									end
								else
									t0 = 1
									mem64[stack + frame.mode] = t0
								end
							else
								// j<cc> / jrcxz / jecxz / jcxz
								aux = 0
								u0 = mem8[mnem]
								if u0 == 'j' then
									if nops == 1 then
										t0:32 = mem8[ops + x86_enc.XO_KIND]
										if t0 == x86_enc.XOP_IMM then
											a0 = mnem
											a0 += 1
											invoke x86_cc_read_flags
											if r0 ~= 0 then
												mem64[rec + CF_RFLAGS] = r0
												t0 = CFM_COND
												mem64[rec + CF_META] = t0
												t0 = mem64[ops + x86_enc.XO_BASE_CLS]
												mem64[rec + CF_BRTGT] = t0
												aux = 1
											else
												addr.near @aux, d_ax_jcxz_tbl
												t0 = 0
												a1 = mem64[aux]
												while a1 ~= 0 do
													addr.near @a0, d_ax_jcxz_tbl
													a1 += a0
													a0 = mnem
													invoke sys.streq
													if r0 ~= 0 then
														t0 = 1
														break
													end
													aux += 8
													a1 = mem64[aux]
												end
												if t0 ~= 0 then
													t0 = 1 << 1
													mem64[rec + CF_RREGS] = t0
													t0 = CFM_COND
													mem64[rec + CF_META] = t0
													t0 = mem64[ops + x86_enc.XO_BASE_CLS]
													mem64[rec + CF_BRTGT] = t0
													aux = 1
												else
													aux = 0
												end
											end
										end
									end
								end
								if aux == 0 then
									// loop / loope / loopz / loopne / loopnz
									u0 = mem8[mnem]
									if u0 == 'l' then
										if nops == 1 then
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_IMM then
												a0 = mnem
												addr.near @a1, d_xm_loop
												invoke sys.streq
												if r0 ~= 0 then
													t0 = 1 << 1
													mem64[rec + CF_RREGS] = t0
													mem64[rec + CF_WREGS] = t0
													t0 = CFM_COND
													mem64[rec + CF_META] = t0
													t0 = mem64[ops + x86_enc.XO_BASE_CLS]
													mem64[rec + CF_BRTGT] = t0
													aux = 1
												else
													addr.near @aux, d_ax_loopcc_tbl
													t0 = 0
													a1 = mem64[aux]
													while a1 ~= 0 do
														addr.near @a0, d_ax_loopcc_tbl
														a1 += a0
														a0 = mnem
														invoke sys.streq
														if r0 ~= 0 then
															t0 = 1
															break
														end
														aux += 8
														a1 = mem64[aux]
													end
													if t0 ~= 0 then
														t0 = XF_ZF
														mem64[rec + CF_RFLAGS] = t0
														t0 = 1 << 1
														mem64[rec + CF_RREGS] = t0
														mem64[rec + CF_WREGS] = t0
														t0 = CFM_COND
														mem64[rec + CF_META] = t0
														t0 = mem64[ops + x86_enc.XO_BASE_CLS]
														mem64[rec + CF_BRTGT] = t0
														aux = 1
													else
														aux = 0
													end
												end
											end
										end
									end
								end
								if aux == 0 then
									// set<cc>
									a0 = mnem
									addr.near @a1, xm_set
									invoke str_has_prefix
									if r0 ~= 0 then
										a0 = mnem
										a0 += 3
										invoke x86_cc_read_flags
										if r0 ~= 0 then
											mem64[rec + CF_RFLAGS] = r0
											if nops ~= 0 then
												a0 = ops
												invoke x86_op_read_regs
												mem64[rec + CF_RREGS] = r0
												t0:32 = mem8[ops + x86_enc.XO_KIND]
												if t0 == x86_enc.XOP_REG then
													a0 = smem8[ops + x86_enc.XO_RCLS]
													a1:32 = mem8[ops + x86_enc.XO_RNUM]
													invoke x86_reg_bit
													mem64[rec + CF_WREGS] = r0
													// 8-bit partial write preserves upper 56 bits -> also reads reg
													t0 = mem64[rec + CF_RREGS]
													t0 |= r0
													mem64[rec + CF_RREGS] = t0
												end
											end
											aux = 1
										end
									end
								end
								if aux == 0 then
									// cmov<cc>
									a0 = mnem
									addr.near @a1, xm_cmov
									invoke str_has_prefix
									if r0 ~= 0 then
										a0 = mnem
										a0 += 4
										invoke x86_cc_read_flags
										if r0 ~= 0 then
											mem64[rec + CF_RFLAGS] = r0
											if nops == 2 then
												a0 = ops
												invoke x86_op_read_regs
												aux = r0
												a0 = ops
												a0 += x86_enc.XO_SIZE
												invoke x86_op_read_regs
												r0 |= aux
												mem64[rec + CF_RREGS] = r0
												t0:32 = mem8[ops + x86_enc.XO_KIND]
												if t0 == x86_enc.XOP_REG then
													a0 = smem8[ops + x86_enc.XO_RCLS]
													a1:32 = mem8[ops + x86_enc.XO_RNUM]
													invoke x86_reg_bit
													mem64[rec + CF_WREGS] = r0
												end
											end
											aux = 1
										end
									end
								end
								if aux == 0 then
									// mov / movzx / movsx / movsxd / lea
									a0 = mnem
									addr.near @a1, d_ax_mov_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										if nops == 2 then
											a0 = ops
											a0 += x86_enc.XO_SIZE
											invoke x86_op_read_regs
											aux = r0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												if a0 == x86_enc.XR_GP64 then
													invoke x86_reg_bit
													mem64[rec + CF_WREGS] = r0
													mem64[rec + CF_RREGS] = aux
												elseif a0 == x86_enc.XR_GP32 then
													invoke x86_reg_bit
													mem64[rec + CF_WREGS] = r0
													mem64[rec + CF_RREGS] = aux
												else
													invoke x86_reg_bit
													mem64[rec + CF_WREGS] = r0
													aux |= r0
													mem64[rec + CF_RREGS] = aux
												end
											else
												a0 = ops
												invoke x86_op_read_regs
												aux |= r0
												mem64[rec + CF_RREGS] = aux
											end
										end
										aux = 1
									end
								end
								if aux == 0 then
									// push
									a0 = mnem
									addr.near @a1, xm_push
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 1 << 4
										mem64[rec + CF_WREGS] = t0
										aux = t0
										if nops ~= 0 then
											a0 = ops
											invoke x86_op_read_regs
											aux |= r0
										end
										mem64[rec + CF_RREGS] = aux
										aux = 1
									end
								end
								if aux == 0 then
									// pop
									a0 = mnem
									addr.near @a1, xm_pop
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 1 << 4
										mem64[rec + CF_RREGS] = t0
										mem64[rec + CF_WREGS] = t0
										if nops ~= 0 then
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												mem64[stack + frame.idx] = a0
												invoke x86_reg_bit
												t0 = mem64[rec + CF_WREGS]
												t0 |= r0
												mem64[rec + CF_WREGS] = t0
												u0 = mem64[stack + frame.idx]
												if u0 ~= x86_enc.XR_GP64 then
													if u0 ~= x86_enc.XR_GP32 then
														t0 = mem64[rec + CF_RREGS]
														t0 |= r0
														mem64[rec + CF_RREGS] = t0
													end
												end
											else
												a0 = ops
												invoke x86_op_read_regs
												t0 = mem64[rec + CF_RREGS]
												t0 |= r0
												mem64[rec + CF_RREGS] = t0
											end
										end
										aux = 1
									end
								end
								if aux == 0 then
									// nop
									a0 = mnem
									addr.near @a1, m_nop
									invoke sys.streq
									if r0 ~= 0 then
										aux = 1
									end
								end
								if aux == 0 then
									// cmp / test (no dest write)
									a0 = mnem
									addr.near @a1, d_ax_cmp_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = 3
										mem64[stack + frame.mode] = t0
										aux = 1
									end
								end
								if aux == 0 then
									// add / sub / and / or (RMW op0, kills all flags)
									a0 = mnem
									addr.near @a1, d_ax_rmw_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = 4
										mem64[stack + frame.mode] = t0
										aux = 1
									end
								end
								if aux == 0 then
									// adc / sbb (reads CF, RMW op0, kills all flags)
									a0 = mnem
									addr.near @a1, d_ax_carry_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = XF_CF
										mem64[rec + CF_RFLAGS] = t0
										t0 = 4
										mem64[stack + frame.mode] = t0
										aux = 1
									end
								end
								if aux == 0 then
									// xor (with self-xor zero-idiom)
									a0 = mnem
									addr.near @a1, d_xm_xor
									invoke sys.streq
									if r0 ~= 0 then
										t0 = 4
										if nops == 2 then
											u0:32 = mem8[ops + x86_enc.XO_KIND]
											if u0 == x86_enc.XOP_REG then
												t1 = ops
												t1 += x86_enc.XO_SIZE
												u0:32 = mem8[t1 + x86_enc.XO_KIND]
												if u0 == x86_enc.XOP_REG then
													u0 = smem8[ops + x86_enc.XO_RCLS]
													u1 = smem8[t1 + x86_enc.XO_RCLS]
													if u0 == u1 then
														a0:32 = mem8[ops + x86_enc.XO_RNUM]
														a1:32 = mem8[t1 + x86_enc.XO_RNUM]
														if a0 == a1 then
															if u0 == x86_enc.XR_GP32 then
																t0 = 0
															elseif u0 == x86_enc.XR_GP64 then
																t0 = 0
															end
														end
													end
												end
											end
										end
										if t0 == 0 then
											t1 = XF_ALL
											mem64[rec + CF_KFLAGS] = t1
											a0 = smem8[ops + x86_enc.XO_RCLS]
											a1:32 = mem8[ops + x86_enc.XO_RNUM]
											invoke x86_reg_bit
											mem64[rec + CF_WREGS] = r0
										else
											mem64[stack + frame.mode] = t0
										end
										aux = 1
									end
								end
								if aux == 0 then
									// inc / dec
									a0 = mnem
									addr.near @a1, d_xm_inc
									invoke sys.streq
									if r0 == 0 then
										a0 = mnem
										addr.near @a1, d_xm_dec
										invoke sys.streq
									end
									if r0 ~= 0 then
										t0 = XF_PF | XF_AF | XF_ZF | XF_SF | XF_OF
										mem64[rec + CF_KFLAGS] = t0
										if nops ~= 0 then
											a0 = ops
											invoke x86_op_read_regs
											mem64[rec + CF_RREGS] = r0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												invoke x86_reg_bit
												mem64[rec + CF_WREGS] = r0
											end
										end
										aux = 1
									end
								end
								if aux == 0 then
									// neg (1-op RMW, kills all flags) / not, bswap (1-op RMW, preserves all flags)
									a0 = mnem
									addr.near @a1, d_m_neg
									invoke sys.streq
									if r0 ~= 0 then
										t0 = XF_ALL
										mem64[rec + CF_KFLAGS] = t0
										aux = 1
									else
										a0 = mnem
										addr.near @a1, d_ax_un_keep_tbl
										invoke str_in_tbl
										if r0 ~= 0 then
											aux = 1
										end
									end
									if aux ~= 0 then
										if nops ~= 0 then
											a0 = ops
											invoke x86_op_read_regs
											mem64[rec + CF_RREGS] = r0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												invoke x86_reg_bit
												mem64[rec + CF_WREGS] = r0
											end
										end
									end
								end
								if aux == 0 then
									// shl / sal / shr / sar: variable cl or imm&mask==0 preserves ALL flags (kflags=0)!
									a0 = mnem
									addr.near @a1, d_ax_sh_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										if nops == 2 then
											a0 = ops
											invoke x86_op_read_regs
											aux = r0
											a0 = ops
											a0 += x86_enc.XO_SIZE
											invoke x86_op_read_regs
											r0 |= aux
											mem64[rec + CF_RREGS] = r0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											u1 = 0x1F
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												if a0 == x86_enc.XR_GP64 then
													u1 = 0x3F
												end
												invoke x86_reg_bit
												mem64[rec + CF_WREGS] = r0
											elseif t0 == x86_enc.XOP_MEM then
												t1:32 = mem8[ops + x86_enc.XO_SZHINT]
												if t1 == 8 then
													u1 = 0x3F
												end
											end
											t1 = ops
											t1 += x86_enc.XO_SIZE
											t0:32 = mem8[t1 + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_IMM then
												a0 = mem64[t1 + x86_enc.XO_BASE_CLS]
												if a0 ~= 0 then
													t0:32 = mem32[a0 + sapphire.EX_KIND]
													if t0 == sapphire.EXPR_INT then
														t0 = mem64[a0 + sapphire.EX_LO]
														t0 &= u1
														if t0 ~= 0 then
															t1 = XF_ALL
															mem64[rec + CF_KFLAGS] = t1
														end
													end
												end
											end
										end
										aux = 1
									end
								end
								if aux == 0 then
									// rol / ror / rcl / rcr (conservatively kflags=0; rcl/rcr read CF)
									a0 = mnem
									addr.near @a1, d_ax_rot_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = mem8[mnem + 1]
										if t0 == 'c' then
											t1 = XF_CF
											mem64[rec + CF_RFLAGS] = t1
										end
										if nops == 2 then
											a0 = ops
											invoke x86_op_read_regs
											aux = r0
											a0 = ops
											a0 += x86_enc.XO_SIZE
											invoke x86_op_read_regs
											r0 |= aux
											mem64[rec + CF_RREGS] = r0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												invoke x86_reg_bit
												mem64[rec + CF_WREGS] = r0
											end
										end
										aux = 1
									end
								end
								if aux == 0 then
									// mul / imul (1-op width-aware rax/rdx; 2-op RMW op0; 3-op write op0, read op1)
									a0 = mnem
									addr.near @a1, d_xm_imul
									invoke sys.streq
									if r0 == 0 then
										a0 = mnem
										addr.near @a1, m_mul
										invoke sys.streq
									end
									if r0 ~= 0 then
										t0 = XF_ALL
										mem64[rec + CF_KFLAGS] = t0
										if nops == 1 then
											a0 = ops
											invoke x86_op_read_regs
											t0 = 1
											r0 |= t0
											t1 = 5
											u0:32 = mem8[ops + x86_enc.XO_KIND]
											if u0 == x86_enc.XOP_REG then
												u1 = smem8[ops + x86_enc.XO_RCLS]
												if u1 == x86_enc.XR_GP8 then
													t1 = 1
												elseif u1 == x86_enc.XR_GP8H then
													t1 = 1
												elseif u1 == x86_enc.XR_GP16 then
													r0 |= t1
												end
											elseif u0 == x86_enc.XOP_MEM then
												u1:32 = mem8[ops + x86_enc.XO_SZHINT]
												if u1 == 1 then
													t1 = 1
												elseif u1 == 2 then
													r0 |= t1
												end
											end
											mem64[rec + CF_RREGS] = r0
											mem64[rec + CF_WREGS] = t1
										elseif nops == 2 then
											t0 = 4
											mem64[stack + frame.mode] = t0
										elseif nops == 3 then
											a0 = ops
											a0 += x86_enc.XO_SIZE
											invoke x86_op_read_regs
											aux = r0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												mem64[stack + frame.idx] = a0
												invoke x86_reg_bit
												mem64[rec + CF_WREGS] = r0
												u0 = mem64[stack + frame.idx]
												if u0 ~= x86_enc.XR_GP64 then
													if u0 ~= x86_enc.XR_GP32 then
														aux |= r0
													end
												end
											end
											mem64[rec + CF_RREGS] = aux
										end
										aux = 1
									end
								end
								if aux == 0 then
									// cbw/cwde/cdqe (R=rax,W=rax), cdq/cqo (R=rax,W=rdx), cwd (R=rax|rdx,W=rdx)
									a0 = mnem
									addr.near @a1, d_ax_sext_a_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = 1
										mem64[rec + CF_RREGS] = t0
										mem64[rec + CF_WREGS] = t0
										aux = 1
									else
										a0 = mnem
										addr.near @a1, d_ax_sext_d_tbl
										invoke str_in_tbl
										if r0 ~= 0 then
											t0 = 1
											mem64[rec + CF_RREGS] = t0
											t0 = 4
											mem64[rec + CF_WREGS] = t0
											aux = 1
										else
											a0 = mnem
											addr.near @a1, d_xm_cwd
											invoke sys.streq
											if r0 ~= 0 then
												t0 = 5
												mem64[rec + CF_RREGS] = t0
												t0 = 4
												mem64[rec + CF_WREGS] = t0
												aux = 1
											end
										end
									end
								end
								if aux == 0 then
									// xchg / xadd (read & write both ops; xadd kills all flags, xchg preserves flags)
									a0 = mnem
									addr.near @a1, d_xm_xchg
									invoke sys.streq
									t1 = 0
									if r0 == 0 then
										a0 = mnem
										addr.near @a1, d_xm_xadd
										invoke sys.streq
										t1 = XF_ALL
									end
									if r0 ~= 0 then
										mem64[rec + CF_KFLAGS] = t1
										if nops == 2 then
											a0 = ops
											invoke x86_op_read_regs
											aux = r0
											a0 = ops
											a0 += x86_enc.XO_SIZE
											invoke x86_op_read_regs
											r0 |= aux
											mem64[rec + CF_RREGS] = r0
											t0 = 0
											mem64[stack + frame.idx] = t0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												invoke x86_reg_bit
												mem64[stack + frame.idx] = r0
											end
											t1 = ops
											t1 += x86_enc.XO_SIZE
											t0:32 = mem8[t1 + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[t1 + x86_enc.XO_RCLS]
												a1:32 = mem8[t1 + x86_enc.XO_RNUM]
												invoke x86_reg_bit
												t0 = mem64[stack + frame.idx]
												t0 |= r0
												mem64[stack + frame.idx] = t0
											end
											t0 = mem64[stack + frame.idx]
											mem64[rec + CF_WREGS] = t0
										end
										aux = 1
									end
								end
								if aux == 0 then
									// bt / bts / btr / btc (preserves ZF! kflags = XF_ALL & ~XF_ZF)
									a0 = mnem
									addr.near @a1, d_ax_bt_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = XF_CF | XF_OF | XF_SF | XF_AF | XF_PF
										mem64[rec + CF_KFLAGS] = t0
										if nops == 2 then
											a0 = ops
											invoke x86_op_read_regs
											aux = r0
											a0 = ops
											a0 += x86_enc.XO_SIZE
											invoke x86_op_read_regs
											r0 |= aux
											mem64[rec + CF_RREGS] = r0
											t0 = mem8[mnem + 2]
											if t0 ~= 0 then
												t0:32 = mem8[ops + x86_enc.XO_KIND]
												if t0 == x86_enc.XOP_REG then
													a0 = smem8[ops + x86_enc.XO_RCLS]
													a1:32 = mem8[ops + x86_enc.XO_RNUM]
													invoke x86_reg_bit
													mem64[rec + CF_WREGS] = r0
												end
											end
										end
										aux = 1
									end
								end
								if aux == 0 then
									// bsf / bsr (keep op0 in RREGS since dst unchanged when src==0!)
									a0 = mnem
									addr.near @a1, d_ax_bs_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = 4
										mem64[stack + frame.mode] = t0
										aux = 1
									end
								end
								if aux == 0 then
									// lzcnt / tzcnt / popcnt (write op0, read op1, kill all flags)
									a0 = mnem
									addr.near @a1, d_ax_bitcnt_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = XF_ALL
										mem64[rec + CF_KFLAGS] = t0
										t0 = 5
										mem64[stack + frame.mode] = t0
										aux = 1
									end
								end
								if aux == 0 then
									// BMI2 flag-preserving 3-op: sarx/shlx/shrx/rorx/pdep/pext/mulx
									a0 = mnem
									addr.near @a1, d_xm_mulx
									invoke sys.streq
									if r0 ~= 0 then
										if nops == 3 then
											a0 = ops
											a0 += x86_enc.XO_SIZE
											a0 += x86_enc.XO_SIZE
											invoke x86_op_read_regs
											t0 = 4              // implicit rdx read
											r0 |= t0
											mem64[rec + CF_RREGS] = r0
											t0 = 0
											mem64[stack + frame.idx] = t0
											t0:32 = mem8[ops + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[ops + x86_enc.XO_RCLS]
												a1:32 = mem8[ops + x86_enc.XO_RNUM]
												invoke x86_reg_bit
												mem64[stack + frame.idx] = r0
											end
											t1 = ops
											t1 += x86_enc.XO_SIZE
											t0:32 = mem8[t1 + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												a0 = smem8[t1 + x86_enc.XO_RCLS]
												a1:32 = mem8[t1 + x86_enc.XO_RNUM]
												invoke x86_reg_bit
												t0 = mem64[stack + frame.idx]
												t0 |= r0
												mem64[stack + frame.idx] = t0
											end
											t0 = mem64[stack + frame.idx]
											mem64[rec + CF_WREGS] = t0
										end
										aux = 1
									else
										a0 = mnem
										addr.near @a1, d_ax_bmi_keep_tbl
										invoke str_in_tbl
										if r0 ~= 0 then
											t0 = 5
											mem64[stack + frame.mode] = t0
											aux = 1
										end
									end
								end
								if aux == 0 then
									// SSE/AVX flag-setting compares: [v][u]comis[sd], [v]ptest
									a0 = mnem
									addr.near @a1, d_ax_fpcmp_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = 3
										mem64[stack + frame.mode] = t0
										aux = 1
									end
								end
								if aux == 0 then
									// SSE/AVX flag-preserving FP/SIMD (Mode 5: GP write op0 if GP reg, read all mem/GP src ops)
									a0 = mnem
									addr.near @a1, d_ax_simd_tbl
									invoke str_in_tbl
									if r0 ~= 0 then
										t0 = 5
										mem64[stack + frame.mode] = t0
										aux = 1
									end
								end
								if aux == 0 then
									// div / idiv
									a0 = mnem
									addr.near @a1, d_xm_div
									invoke sys.streq
									if r0 == 0 then
										a0 = mnem
										addr.near @a1, d_xm_idiv
										invoke sys.streq
									end
									if r0 ~= 0 then
										t0 = XF_ALL
										mem64[rec + CF_KFLAGS] = t0
										t0 = 5              // rax (bit 0) | rdx (bit 2)
										mem64[rec + CF_WREGS] = t0
										if nops ~= 0 then
											a0 = ops
											invoke x86_op_read_regs
											t0 = 5
											r0 |= t0
											mem64[rec + CF_RREGS] = r0
										else
											mem64[rec + CF_RREGS] = t0
										end
									else
										t0 = 1
										mem64[stack + frame.mode] = t0
									end
								end
							end
						end
					end
				end
			end

			t0 = mem64[stack + frame.mode]
			if t0 == 3 then
				// cmp / test / [v][u]comis* / [v]ptest: kill flags, read all ops, no GP dest write
				t1 = XF_ALL
				mem64[rec + CF_KFLAGS] = t1
				aux = 0
				t0 = 0
				mem64[stack + frame.idx] = t0
				while t0 <s nops do
					a0 = t0
					t1 = x86_enc.XO_SIZE
					a0 *= t1
					a0 += ops
					invoke x86_op_read_regs
					aux |= r0
					t0 = mem64[stack + frame.idx]
					t0 += 1
					mem64[stack + frame.idx] = t0
				end
				mem64[rec + CF_RREGS] = aux
			elseif t0 == 4 then
				// RMW 2-op ALU (add/sub/and/or/xor/adc/sbb/imul2/bsf/bsr): kill flags, read op0|op1, write op0 if GP reg
				t1 = XF_ALL
				mem64[rec + CF_KFLAGS] = t1
				if nops == 2 then
					a0 = ops
					invoke x86_op_read_regs
					aux = r0
					a0 = ops
					a0 += x86_enc.XO_SIZE
					invoke x86_op_read_regs
					r0 |= aux
					mem64[rec + CF_RREGS] = r0
					t0:32 = mem8[ops + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						a0 = smem8[ops + x86_enc.XO_RCLS]
						a1:32 = mem8[ops + x86_enc.XO_RNUM]
						invoke x86_reg_bit
						mem64[rec + CF_WREGS] = r0
					end
				end
			elseif t0 == 5 then
				// Write op0 (if GP reg; partial 8/16-bit also reads op0), read op0 if mem + read ops[1..nops-1]
				aux = 0
				if nops ~= 0 then
					t0:32 = mem8[ops + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						a0 = smem8[ops + x86_enc.XO_RCLS]
						a1:32 = mem8[ops + x86_enc.XO_RNUM]
						mem64[stack + frame.idx] = a0
						invoke x86_reg_bit
						mem64[rec + CF_WREGS] = r0
						if r0 ~= 0 then
							u1 = mem64[stack + frame.idx]
							if u1 ~= x86_enc.XR_GP64 then
								if u1 ~= x86_enc.XR_GP32 then
									aux |= r0
								end
							end
						end
					else
						a0 = ops
						invoke x86_op_read_regs
						aux |= r0
					end
					t0 = 1
					mem64[stack + frame.idx] = t0
					while t0 <s nops do
						a0 = t0
						t1 = x86_enc.XO_SIZE
						a0 *= t1
						a0 += ops
						invoke x86_op_read_regs
						aux |= r0
						t0 = mem64[stack + frame.idx]
						t0 += 1
						mem64[stack + frame.idx] = t0
					end
				end
				mem64[rec + CF_RREGS] = aux
			else
				if t0 == 1 then
					t1 = CFM_ESCAPES
					mem64[rec + CF_META] = t1
				end
				if t0 ~= 0 then
					t1 = XF_ALL
					mem64[rec + CF_RFLAGS] = t1
					t1 = XREG_ALL
					mem64[rec + CF_RREGS] = t1
				end
			end
		.x86_done:
		end
		ret
	end

d_rep_moves: byte "movs", 0
d_rep_stores: byte "stos", 0
d_rep_loads: byte "lods", 0
d_rep_compares: byte "cmps", 0
d_rep_scans: byte "scas", 0

align 8
d_ax_mov_tbl:
	qword m_mov - d_ax_mov_tbl, xm_movzx - d_ax_mov_tbl, xm_movsx - d_ax_mov_tbl, xm_movsxd - d_ax_mov_tbl, xm_lea - d_ax_mov_tbl, 0
d_ax_cmp_tbl:
	qword m_cmp - d_ax_cmp_tbl, xm_test - d_ax_cmp_tbl, 0
d_ax_rmw_tbl:
	qword m_add - d_ax_rmw_tbl, m_sub - d_ax_rmw_tbl, m_and - d_ax_rmw_tbl, d_xm_or - d_ax_rmw_tbl, 0
d_ax_carry_tbl:
	qword d_m_adc - d_ax_carry_tbl, d_xm_sbb - d_ax_carry_tbl, 0
d_ax_un_keep_tbl:
	qword d_xm_not - d_ax_un_keep_tbl, d_xm_bswap - d_ax_un_keep_tbl, 0
d_ax_sh_tbl:
	qword d_m_shl - d_ax_sh_tbl, d_xm_sal - d_ax_sh_tbl, d_xm_shr - d_ax_sh_tbl, d_xm_sar - d_ax_sh_tbl, 0
d_ax_rot_tbl:
	qword d_xm_rol - d_ax_rot_tbl, d_m_ror - d_ax_rot_tbl, d_xm_rcl - d_ax_rot_tbl, d_xm_rcr - d_ax_rot_tbl, 0
d_ax_sext_a_tbl:
	qword d_xm_cbw - d_ax_sext_a_tbl, d_xm_cwde - d_ax_sext_a_tbl, d_xm_cdqe - d_ax_sext_a_tbl, 0
d_ax_sext_d_tbl:
	qword d_xm_cdq - d_ax_sext_d_tbl, d_xm_cqo - d_ax_sext_d_tbl, 0
d_ax_bt_tbl:
	qword d_xm_bt - d_ax_bt_tbl, d_xm_bts - d_ax_bt_tbl, d_xm_btr - d_ax_bt_tbl, d_xm_btc - d_ax_bt_tbl, 0
d_ax_bs_tbl:
	qword d_xm_bsf - d_ax_bs_tbl, d_xm_bsr - d_ax_bs_tbl, 0
d_ax_bitcnt_tbl:
	qword d_xm_lzcnt - d_ax_bitcnt_tbl, d_xm_tzcnt - d_ax_bitcnt_tbl, d_xm_popcnt - d_ax_bitcnt_tbl, 0
d_ax_bmi_keep_tbl:
	qword d_xm_sarx - d_ax_bmi_keep_tbl, d_xm_shlx - d_ax_bmi_keep_tbl, d_xm_shrx - d_ax_bmi_keep_tbl, d_xm_rorx - d_ax_bmi_keep_tbl, d_xm_pdep - d_ax_bmi_keep_tbl, d_xm_pext - d_ax_bmi_keep_tbl, 0
d_ax_fpcmp_tbl:
	qword d_xm_ucomiss - d_ax_fpcmp_tbl, d_xm_ucomisd - d_ax_fpcmp_tbl, d_xm_comiss - d_ax_fpcmp_tbl, d_xm_comisd - d_ax_fpcmp_tbl
	qword d_xm_vucomiss - d_ax_fpcmp_tbl, d_xm_vucomisd - d_ax_fpcmp_tbl, d_xm_vcomiss - d_ax_fpcmp_tbl, d_xm_vcomisd - d_ax_fpcmp_tbl
	qword d_xm_ptest - d_ax_fpcmp_tbl, d_xm_vptest - d_ax_fpcmp_tbl, 0
d_ax_simd_tbl:
	qword d_xm_movd - d_ax_simd_tbl, d_xm_movq - d_ax_simd_tbl, d_xm_vmovd - d_ax_simd_tbl, d_xm_vmovq - d_ax_simd_tbl
	qword d_xm_movss - d_ax_simd_tbl, d_xm_movsd - d_ax_simd_tbl, d_xm_vmovss - d_ax_simd_tbl, d_xm_vmovsd - d_ax_simd_tbl
	qword d_xm_movaps - d_ax_simd_tbl, d_xm_movups - d_ax_simd_tbl, d_xm_movapd - d_ax_simd_tbl, d_xm_movupd - d_ax_simd_tbl
	qword d_xm_movdqa - d_ax_simd_tbl, d_xm_movdqu - d_ax_simd_tbl, d_xm_vmovaps - d_ax_simd_tbl, d_xm_vmovups - d_ax_simd_tbl
	qword d_xm_vmovapd - d_ax_simd_tbl, d_xm_vmovupd - d_ax_simd_tbl, d_xm_vmovdqa - d_ax_simd_tbl, d_xm_vmovdqu - d_ax_simd_tbl
	qword d_xm_addss - d_ax_simd_tbl, d_xm_subss - d_ax_simd_tbl, d_xm_mulss - d_ax_simd_tbl, d_xm_divss - d_ax_simd_tbl, d_xm_sqrtss - d_ax_simd_tbl
	qword d_xm_addsd - d_ax_simd_tbl, d_xm_subsd - d_ax_simd_tbl, d_xm_mulsd - d_ax_simd_tbl, d_xm_divsd - d_ax_simd_tbl, d_xm_sqrtsd - d_ax_simd_tbl
	qword d_xm_minss - d_ax_simd_tbl, d_xm_maxss - d_ax_simd_tbl, d_xm_minsd - d_ax_simd_tbl, d_xm_maxsd - d_ax_simd_tbl
	qword d_xm_addps - d_ax_simd_tbl, d_xm_subps - d_ax_simd_tbl, d_xm_mulps - d_ax_simd_tbl, d_xm_divps - d_ax_simd_tbl, d_xm_sqrtps - d_ax_simd_tbl
	qword d_xm_addpd - d_ax_simd_tbl, d_xm_subpd - d_ax_simd_tbl, d_xm_mulpd - d_ax_simd_tbl, d_xm_divpd - d_ax_simd_tbl, d_xm_sqrtpd - d_ax_simd_tbl
	qword d_xm_vaddss - d_ax_simd_tbl, d_xm_vsubss - d_ax_simd_tbl, d_xm_vmulss - d_ax_simd_tbl, d_xm_vdivss - d_ax_simd_tbl, d_xm_vsqrtss - d_ax_simd_tbl
	qword d_xm_vaddsd - d_ax_simd_tbl, d_xm_vsubsd - d_ax_simd_tbl, d_xm_vmulsd - d_ax_simd_tbl, d_xm_vdivsd - d_ax_simd_tbl, d_xm_vsqrtsd - d_ax_simd_tbl
	qword d_xm_vaddps - d_ax_simd_tbl, d_xm_vsubps - d_ax_simd_tbl, d_xm_vmulps - d_ax_simd_tbl, d_xm_vdivps - d_ax_simd_tbl
	qword d_xm_vaddpd - d_ax_simd_tbl, d_xm_vsubpd - d_ax_simd_tbl, d_xm_vmulpd - d_ax_simd_tbl, d_xm_vdivpd - d_ax_simd_tbl
	qword d_xm_xorps - d_ax_simd_tbl, d_xm_xorpd - d_ax_simd_tbl, d_xm_andps - d_ax_simd_tbl, d_xm_andpd - d_ax_simd_tbl, d_xm_orps - d_ax_simd_tbl, d_xm_orpd - d_ax_simd_tbl, d_xm_andnps - d_ax_simd_tbl, d_xm_andnpd - d_ax_simd_tbl
	qword d_xm_vxorps - d_ax_simd_tbl, d_xm_vxorpd - d_ax_simd_tbl, d_xm_vandps - d_ax_simd_tbl, d_xm_vandpd - d_ax_simd_tbl, d_xm_vorps - d_ax_simd_tbl, d_xm_vorpd - d_ax_simd_tbl
	qword d_xm_pxor - d_ax_simd_tbl, d_xm_por - d_ax_simd_tbl, d_xm_pand - d_ax_simd_tbl, d_xm_pandn - d_ax_simd_tbl
	qword d_xm_vpxor - d_ax_simd_tbl, d_xm_vpor - d_ax_simd_tbl, d_xm_vpand - d_ax_simd_tbl, d_xm_vpandn - d_ax_simd_tbl
	qword d_xm_paddb - d_ax_simd_tbl, d_xm_paddw - d_ax_simd_tbl, d_xm_paddd - d_ax_simd_tbl, d_xm_paddq - d_ax_simd_tbl
	qword d_xm_psubb - d_ax_simd_tbl, d_xm_psubw - d_ax_simd_tbl, d_xm_psubd - d_ax_simd_tbl, d_xm_psubq - d_ax_simd_tbl
	qword d_xm_vpaddb - d_ax_simd_tbl, d_xm_vpaddw - d_ax_simd_tbl, d_xm_vpaddd - d_ax_simd_tbl, d_xm_vpaddq - d_ax_simd_tbl
	qword d_xm_vpsubb - d_ax_simd_tbl, d_xm_vpsubw - d_ax_simd_tbl, d_xm_vpsubd - d_ax_simd_tbl, d_xm_vpsubq - d_ax_simd_tbl
	qword d_xm_pslld - d_ax_simd_tbl, d_xm_psrld - d_ax_simd_tbl, d_xm_psrad - d_ax_simd_tbl, d_xm_psllq - d_ax_simd_tbl, d_xm_psrlq - d_ax_simd_tbl
	qword d_xm_vpslld - d_ax_simd_tbl, d_xm_vpsrld - d_ax_simd_tbl, d_xm_vpsrad - d_ax_simd_tbl, d_xm_vpsllq - d_ax_simd_tbl, d_xm_vpsrlq - d_ax_simd_tbl
	qword d_xm_pshufd - d_ax_simd_tbl, d_xm_pshufb - d_ax_simd_tbl, d_xm_vpshufd - d_ax_simd_tbl, d_xm_vpshufb - d_ax_simd_tbl
	qword d_xm_pcmpeqb - d_ax_simd_tbl, d_xm_pcmpeqd - d_ax_simd_tbl, d_xm_vpcmpeqb - d_ax_simd_tbl, d_xm_vpcmpeqd - d_ax_simd_tbl
	qword d_xm_pmovmskb - d_ax_simd_tbl, d_xm_vpmovmskb - d_ax_simd_tbl, d_xm_movmskps - d_ax_simd_tbl, d_xm_movmskpd - d_ax_simd_tbl
	qword d_xm_cvtsi2ss - d_ax_simd_tbl, d_xm_cvtsi2sd - d_ax_simd_tbl, d_xm_vcvtsi2ss - d_ax_simd_tbl, d_xm_vcvtsi2sd - d_ax_simd_tbl
	qword d_xm_cvttss2si - d_ax_simd_tbl, d_xm_cvttsd2si - d_ax_simd_tbl, d_xm_cvtss2si - d_ax_simd_tbl, d_xm_cvtsd2si - d_ax_simd_tbl
	qword d_xm_vcvttss2si - d_ax_simd_tbl, d_xm_vcvttsd2si - d_ax_simd_tbl, d_xm_cvtss2sd - d_ax_simd_tbl, d_xm_cvtsd2ss - d_ax_simd_tbl
	qword d_xm_vcvtss2sd - d_ax_simd_tbl, d_xm_vcvtsd2ss - d_ax_simd_tbl, d_xm_roundss - d_ax_simd_tbl, d_xm_roundsd - d_ax_simd_tbl
	qword d_xm_pextrb - d_ax_simd_tbl, d_xm_pextrw - d_ax_simd_tbl, d_xm_pextrd - d_ax_simd_tbl, d_xm_pextrq - d_ax_simd_tbl
	qword d_xm_pinsrb - d_ax_simd_tbl, d_xm_pinsrw - d_ax_simd_tbl, d_xm_pinsrd - d_ax_simd_tbl, d_xm_pinsrq - d_ax_simd_tbl
	qword d_xm_vzeroupper - d_ax_simd_tbl, d_xm_vzeroall - d_ax_simd_tbl
	qword 0
d_ax_jcxz_tbl:
	qword d_xm_jrcxz - d_ax_jcxz_tbl, d_xm_jecxz - d_ax_jcxz_tbl, d_xm_jcxz - d_ax_jcxz_tbl, 0
d_ax_loopcc_tbl:
	qword d_xm_loope - d_ax_loopcc_tbl, d_xm_loopz - d_ax_loopcc_tbl, d_xm_loopne - d_ax_loopcc_tbl, d_xm_loopnz - d_ax_loopcc_tbl, 0

d_xm_sbb:       byte "sbb",0
d_xm_not:       byte "not",0
d_xm_bswap:     byte "bswap",0
d_xm_sal:       byte "sal",0
d_xm_shr:       byte "shr",0
d_xm_sar:       byte "sar",0
d_xm_rol:       byte "rol",0
d_xm_rcl:       byte "rcl",0
d_xm_rcr:       byte "rcr",0
d_xm_imul:      byte "imul",0
d_xm_cbw:       byte "cbw",0
d_xm_cwde:      byte "cwde",0
d_xm_cdqe:      byte "cdqe",0
d_xm_cwd:       byte "cwd",0
d_xm_cdq:       byte "cdq",0
d_xm_cqo:       byte "cqo",0
d_xm_xchg:      byte "xchg",0
d_xm_xadd:      byte "xadd",0
d_xm_bt:        byte "bt",0
d_xm_bts:       byte "bts",0
d_xm_btr:       byte "btr",0
d_xm_btc:       byte "btc",0
d_xm_bsf:       byte "bsf",0
d_xm_bsr:       byte "bsr",0
d_xm_lzcnt:     byte "lzcnt",0
d_xm_tzcnt:     byte "tzcnt",0
d_xm_popcnt:    byte "popcnt",0
d_xm_mulx:      byte "mulx",0
d_xm_sarx:      byte "sarx",0
d_xm_shlx:      byte "shlx",0
d_xm_shrx:      byte "shrx",0
d_xm_rorx:      byte "rorx",0
d_xm_pdep:      byte "pdep",0
d_xm_pext:      byte "pext",0
d_xm_ucomiss:   byte "ucomiss",0
d_xm_ucomisd:   byte "ucomisd",0
d_xm_comiss:    byte "comiss",0
d_xm_comisd:    byte "comisd",0
d_xm_vucomiss:  byte "vucomiss",0
d_xm_vucomisd:  byte "vucomisd",0
d_xm_vcomiss:   byte "vcomiss",0
d_xm_vcomisd:   byte "vcomisd",0
d_xm_ptest:     byte "ptest",0
d_xm_vptest:    byte "vptest",0
d_xm_movd:      byte "movd",0
d_xm_movq:      byte "movq",0
d_xm_vmovd:     byte "vmovd",0
d_xm_vmovq:     byte "vmovq",0
d_xm_movss:     byte "movss",0
d_xm_movsd:     byte "movsd",0
d_xm_vmovss:    byte "vmovss",0
d_xm_vmovsd:    byte "vmovsd",0
d_xm_movaps:    byte "movaps",0
d_xm_movups:    byte "movups",0
d_xm_movapd:    byte "movapd",0
d_xm_movupd:    byte "movupd",0
d_xm_movdqa:    byte "movdqa",0
d_xm_movdqu:    byte "movdqu",0
d_xm_vmovaps:   byte "vmovaps",0
d_xm_vmovups:   byte "vmovups",0
d_xm_vmovapd:   byte "vmovapd",0
d_xm_vmovupd:   byte "vmovupd",0
d_xm_vmovdqa:   byte "vmovdqa",0
d_xm_vmovdqu:   byte "vmovdqu",0
d_xm_addss:     byte "addss",0
d_xm_subss:     byte "subss",0
d_xm_mulss:     byte "mulss",0
d_xm_divss:     byte "divss",0
d_xm_sqrtss:    byte "sqrtss",0
d_xm_addsd:     byte "addsd",0
d_xm_subsd:     byte "subsd",0
d_xm_mulsd:     byte "mulsd",0
d_xm_divsd:     byte "divsd",0
d_xm_sqrtsd:    byte "sqrtsd",0
d_xm_minss:     byte "minss",0
d_xm_maxss:     byte "maxss",0
d_xm_minsd:     byte "minsd",0
d_xm_maxsd:     byte "maxsd",0
d_xm_addps:     byte "addps",0
d_xm_subps:     byte "subps",0
d_xm_mulps:     byte "mulps",0
d_xm_divps:     byte "divps",0
d_xm_sqrtps:    byte "sqrtps",0
d_xm_addpd:     byte "addpd",0
d_xm_subpd:     byte "subpd",0
d_xm_mulpd:     byte "mulpd",0
d_xm_divpd:     byte "divpd",0
d_xm_sqrtpd:    byte "sqrtpd",0
d_xm_vaddss:    byte "vaddss",0
d_xm_vsubss:    byte "vsubss",0
d_xm_vmulss:    byte "vmulss",0
d_xm_vdivss:    byte "vdivss",0
d_xm_vsqrtss:   byte "vsqrtss",0
d_xm_vaddsd:    byte "vaddsd",0
d_xm_vsubsd:    byte "vsubsd",0
d_xm_vmulsd:    byte "vmulsd",0
d_xm_vdivsd:    byte "vdivsd",0
d_xm_vsqrtsd:   byte "vsqrtsd",0
d_xm_vaddps:    byte "vaddps",0
d_xm_vsubps:    byte "vsubps",0
d_xm_vmulps:    byte "vmulps",0
d_xm_vdivps:    byte "vdivps",0
d_xm_vaddpd:    byte "vaddpd",0
d_xm_vsubpd:    byte "vsubpd",0
d_xm_vmulpd:    byte "vmulpd",0
d_xm_vdivpd:    byte "vdivpd",0
d_xm_xorps:     byte "xorps",0
d_xm_xorpd:     byte "xorpd",0
d_xm_andps:     byte "andps",0
d_xm_andpd:     byte "andpd",0
d_xm_orps:      byte "orps",0
d_xm_orpd:      byte "orpd",0
d_xm_andnps:    byte "andnps",0
d_xm_andnpd:    byte "andnpd",0
d_xm_vxorps:    byte "vxorps",0
d_xm_vxorpd:    byte "vxorpd",0
d_xm_vandps:    byte "vandps",0
d_xm_vandpd:    byte "vandpd",0
d_xm_vorps:     byte "vorps",0
d_xm_vorpd:     byte "vorpd",0
d_xm_pxor:      byte "pxor",0
d_xm_por:       byte "por",0
d_xm_pand:      byte "pand",0
d_xm_pandn:     byte "pandn",0
d_xm_vpxor:     byte "vpxor",0
d_xm_vpor:      byte "vpor",0
d_xm_vpand:     byte "vpand",0
d_xm_vpandn:    byte "vpandn",0
d_xm_paddb:     byte "paddb",0
d_xm_paddw:     byte "paddw",0
d_xm_paddd:     byte "paddd",0
d_xm_paddq:     byte "paddq",0
d_xm_psubb:     byte "psubb",0
d_xm_psubw:     byte "psubw",0
d_xm_psubd:     byte "psubd",0
d_xm_psubq:     byte "psubq",0
d_xm_vpaddb:    byte "vpaddb",0
d_xm_vpaddw:    byte "vpaddw",0
d_xm_vpaddd:    byte "vpaddd",0
d_xm_vpaddq:    byte "vpaddq",0
d_xm_vpsubb:    byte "vpsubb",0
d_xm_vpsubw:    byte "vpsubw",0
d_xm_vpsubd:    byte "vpsubd",0
d_xm_vpsubq:    byte "vpsubq",0
d_xm_pslld:     byte "pslld",0
d_xm_psrld:     byte "psrld",0
d_xm_psrad:     byte "psrad",0
d_xm_psllq:     byte "psllq",0
d_xm_psrlq:     byte "psrlq",0
d_xm_vpslld:    byte "vpslld",0
d_xm_vpsrld:    byte "vpsrld",0
d_xm_vpsrad:    byte "vpsrad",0
d_xm_vpsllq:    byte "vpsllq",0
d_xm_vpsrlq:    byte "vpsrlq",0
d_xm_pshufd:    byte "pshufd",0
d_xm_pshufb:    byte "pshufb",0
d_xm_vpshufd:   byte "vpshufd",0
d_xm_vpshufb:   byte "vpshufb",0
d_xm_pcmpeqb:   byte "pcmpeqb",0
d_xm_pcmpeqd:   byte "pcmpeqd",0
d_xm_vpcmpeqb:  byte "vpcmpeqb",0
d_xm_vpcmpeqd:  byte "vpcmpeqd",0
d_xm_pmovmskb:  byte "pmovmskb",0
d_xm_vpmovmskb: byte "vpmovmskb",0
d_xm_movmskps:  byte "movmskps",0
d_xm_movmskpd:  byte "movmskpd",0
d_xm_cvtsi2ss:  byte "cvtsi2ss",0
d_xm_cvtsi2sd:  byte "cvtsi2sd",0
d_xm_vcvtsi2ss: byte "vcvtsi2ss",0
d_xm_vcvtsi2sd: byte "vcvtsi2sd",0
d_xm_cvttss2si: byte "cvttss2si",0
d_xm_cvttsd2si: byte "cvttsd2si",0
d_xm_cvtss2si:  byte "cvtss2si",0
d_xm_cvtsd2si:  byte "cvtsd2si",0
d_xm_vcvttss2si: byte "vcvttss2si",0
d_xm_vcvttsd2si: byte "vcvttsd2si",0
d_xm_cvtss2sd:  byte "cvtss2sd",0
d_xm_cvtsd2ss:  byte "cvtsd2ss",0
d_xm_vcvtss2sd: byte "vcvtss2sd",0
d_xm_vcvtsd2ss: byte "vcvtsd2ss",0
d_xm_roundss:   byte "roundss",0
d_xm_roundsd:   byte "roundsd",0
d_xm_pextrb:    byte "pextrb",0
d_xm_pextrw:    byte "pextrw",0
d_xm_pextrd:    byte "pextrd",0
d_xm_pextrq:    byte "pextrq",0
d_xm_pinsrb:    byte "pinsrb",0
d_xm_pinsrw:    byte "pinsrw",0
d_xm_pinsrd:    byte "pinsrd",0
d_xm_pinsrq:    byte "pinsrq",0
d_xm_vzeroupper: byte "vzeroupper",0
d_xm_vzeroall:  byte "vzeroall",0

xm_call:     byte "call",0
xm_jmp:      byte "jmp",0
xm_set:      byte "set",0
xm_cmov:     byte "cmov",0
xm_movzx:    byte "movzx",0
xm_movsx:    byte "movsx",0
xm_movsxd:   byte "movsxd",0
xm_lea:      byte "lea",0
xm_push:     byte "push",0
xm_pop:      byte "pop",0
xm_test:     byte "test",0
d_xm_or:     byte "or",0
d_xm_xor:    byte "xor",0
d_xm_inc:    byte "inc",0
d_xm_dec:    byte "dec",0
d_xm_div:    byte "div",0
d_xm_idiv:   byte "idiv",0
d_xm_jrcxz:  byte "jrcxz",0
d_xm_jecxz:  byte "jecxz",0
d_xm_jcxz:   byte "jcxz",0
d_xm_loop:   byte "loop",0
d_xm_loope:  byte "loope",0
d_xm_loopz:  byte "loopz",0
d_xm_loopne: byte "loopne",0
d_xm_loopnz: byte "loopnz",0

align 4
// build_cfg(arg0=AdviseCtx*)
build_cfg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let u0 @ abi.arg2, u1 @ abi.arg3, u2 @ abi.arg4, u3 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, aux @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym_len: u64, s2s: u64, arch: u64, all_f: u64, all_r: u64, rec_sp: u64, st_sp: u64, iter: u64, out_f: u64, out_r: u64), align 16
			ctx = a0
			stmt_len = mem64[state + sapphire.ST_STMT_LEN]
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			mem64[stack + frame.sym_len] = t0

			// Allocate sym_to_stmt[sym_len + 1]
			a0 = t0
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			aux = r0
			mem64[stack + frame.s2s] = aux
			mem64[ctx + AC_SYM2STMT] = aux
			t0 = mem64[stack + frame.sym_len]
			t1 = -1
			idx = 0
			while idx <s t0 do
				mem64[aux + idx * 8] = t1
				idx += 1
			end

			idx = 0
			while idx <s stmt_len do
				a0 = idx
				invoke core.stmt_ptr
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 == 0 then
					t0 = mem64[r0 + sapphire.SN_ARG1]
					t1 = mem64[stack + frame.sym_len]
					if t0 >=s 0 then
						if t0 <s t1 then
							mem64[aux + t0 * 8] = idx
						end
					end
				end
				idx += 1
			end

			// Allocate cfg[stmt_len + 1]
			a0 = stmt_len
			a0 += 1
			t0 = CF_SIZE
			a0 *= t0
			invoke sys.alloc
			cfg = r0
			mem64[ctx + AC_CFG] = cfg

			t0 = mem64[state + sapphire.ST_ARCH]
			mem64[stack + frame.arch] = t0
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = AF_ALL
				mem64[stack + frame.all_f] = t1
				movi @t1, AREG_ALL
				mem64[stack + frame.all_r] = t1
			else
				t1 = XF_ALL
				mem64[stack + frame.all_f] = t1
				t1 = XREG_ALL
				mem64[stack + frame.all_r] = t1
			end

			// Pass 1: initialize CFG entries & edges
			idx = 0
			while idx <s stmt_len do
				t0 = idx
				t1 = CF_SIZE
				t0 *= t1
				t0 += cfg
				mem64[stack + frame.rec_sp] = t0
				t1 = -1
				mem64[t0 + CF_SUCC0] = t1
				mem64[t0 + CF_SUCC1] = t1

				a0 = idx
				invoke core.stmt_ptr
				mem64[stack + frame.st_sp] = r0
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 == 0 then
					// STMT_LABEL -> fallthrough (passthru)
					t0 = mem64[stack + frame.rec_sp]
					t1 = CFM_PASSTHRU
					mem64[t0 + CF_META] = t1
					u0 = 1
				else
					if t0 == sapphire.STMT_ANCHOR then
						t0 = mem64[stack + frame.rec_sp]
						t1 = CFM_PASSTHRU
						mem64[t0 + CF_META] = t1
						u0 = 1
					else
						if t0 == sapphire.STMT_INSN then
							a0 = mem64[r0 + sapphire.SN_ARG1]
							a1 = mem64[stack + frame.rec_sp]
							t1 = mem64[stack + frame.arch]
							if t1 == sapphire.ARCH_AARCH64 then
								invoke analyze_a64_cfg_entry
							else
								invoke analyze_x86_cfg_entry
							end
							// A direct x86 call to the next instruction address pushes a
							// return address and falls through; it is not a call edge.
							t0 = mem64[stack + frame.arch]
							if t0 == sapphire.ARCH_X86 then
								t0 = mem64[stack + frame.rec_sp]
								t1 = mem64[t0 + CF_META]
								t1 &= CFM_CALL
								if t1 ~= 0 then
									a0 = mem64[stack + frame.st_sp]
									a1 = mem64[stack + frame.s2s]
									u0 = idx
									invoke is_fallthrough_call
									if r0 ~= 0 then
										t0 = mem64[stack + frame.rec_sp]
										t1 = CFM_PASSTHRU
										mem64[t0 + CF_META] = t1
										t1 = 0
										mem64[t0 + CF_RFLAGS] = t1
										mem64[t0 + CF_RREGS] = t1
									end
								end
							end
							t0 = mem64[stack + frame.rec_sp]
							t1 = mem64[t0 + CF_META]
							u1 = t1
							u1 &= CFM_ESCAPES
							if u1 ~= 0 then
								u0 = 0
							else
								u1 = t1
								u1 &= CFM_UNCOND
								if u1 ~= 0 then
									u0 = 2
								else
									u1 = t1
									u1 &= CFM_COND
									if u1 ~= 0 then
										u0 = 3
									else
										u0 = 1
									end
								end
							end
						else
							// STMT_ALIGN is safe pass-through ONLY if 0 bytes emitted, explicit NOP fill, or x86 0x90 fill
							if t0 == sapphire.STMT_ALIGN then
								t1 = mem64[stack + frame.st_sp]
								u2 = mem64[t1 + sapphire.SN_ARG2]
								if u2 == sapphire.ALIGN_FILL_NOP then
									goto .bcfg_align_ok
								end
								u1 = mem64[t1 + sapphire.SN_SIZE_B]
								if u1 == 0 then
									goto .bcfg_align_ok
								end
								u2 = mem64[state + sapphire.ST_ARCH]
								if u2 == sapphire.ARCH_X86 then
									u2 = mem64[t1 + sapphire.SN_ARG2]
									if u2 == 0x90 then
										.bcfg_align_ok:
										t0 = mem64[stack + frame.rec_sp]
										t1 = CFM_PASSTHRU
										mem64[t0 + CF_META] = t1
										u0 = 1
										goto .bcfg_non_insn_done
									end
								end
							end
							// non-insn -> escapes
							t0 = mem64[stack + frame.rec_sp]
							t1 = CFM_ESCAPES
							mem64[t0 + CF_META] = t1
							t1 = mem64[stack + frame.all_f]
							mem64[t0 + CF_RFLAGS] = t1
							t1 = mem64[stack + frame.all_r]
							mem64[t0 + CF_RREGS] = t1
							u0 = 0
							.bcfg_non_insn_done:
						end
					end
				end

				if u0 == 1 then
					// fallthrough
					t1 = idx
					t1 += 1
					if t1 <s stmt_len then
						t0 = mem64[stack + frame.rec_sp]
						mem64[t0 + CF_SUCC0] = t1
					end
				else
					if u0 == 2 then
						// uncond branch
						a0 = mem64[stack + frame.st_sp]
						t0 = mem64[stack + frame.rec_sp]
						a1 = mem64[t0 + CF_BRTGT]
						invoke resolve_expr_to_label_sym
						u1 = 1
						if r0 >=s 0 then
							t1 = mem64[aux + r0 * 8]
							if t1 >=s 0 then
								t0 = mem64[stack + frame.rec_sp]
								mem64[t0 + CF_SUCC0] = t1
								u2 = t1
								u3 = CF_SIZE
								u2 *= u3
								u2 += cfg
								u3 = mem64[u2 + CF_INBR]
								u3 += 1
								mem64[u2 + CF_INBR] = u3
								u1 = 0
							end
						end
						if u1 ~= 0 then
							t0 = mem64[stack + frame.rec_sp]
							t1 = CFM_ESCAPES
							mem64[t0 + CF_META] = t1
							t1 = mem64[stack + frame.all_f]
							mem64[t0 + CF_RFLAGS] = t1
							t1 = mem64[stack + frame.all_r]
							mem64[t0 + CF_RREGS] = t1
						end
					else
						if u0 == 3 then
							// cond branch
							t1 = idx
							t1 += 1
							if t1 <s stmt_len then
								t0 = mem64[stack + frame.rec_sp]
								mem64[t0 + CF_SUCC0] = t1
							end
							a0 = mem64[stack + frame.st_sp]
							t0 = mem64[stack + frame.rec_sp]
							a1 = mem64[t0 + CF_BRTGT]
							invoke resolve_expr_to_label_sym
							u1 = 1
							if r0 >=s 0 then
								t1 = mem64[aux + r0 * 8]
								if t1 >=s 0 then
									t0 = mem64[stack + frame.rec_sp]
									mem64[t0 + CF_SUCC1] = t1
									u2 = t1
									u3 = CF_SIZE
									u2 *= u3
									u2 += cfg
									u3 = mem64[u2 + CF_INBR]
									u3 += 1
									mem64[u2 + CF_INBR] = u3
									u1 = 0
								end
							end
							if u1 ~= 0 then
								t0 = mem64[stack + frame.rec_sp]
								t1 = CFM_ESCAPES
								mem64[t0 + CF_META] = t1
								t1 = mem64[stack + frame.all_f]
								mem64[t0 + CF_RFLAGS] = t1
								t1 = mem64[stack + frame.all_r]
								mem64[t0 + CF_RREGS] = t1
							end
						end
					end
				end
				idx += 1
			end

			// Pass 2: backward flag/GPR liveness fixed point (scales with CFG size; monotonic bitsets converge)
			t0 = 0
			mem64[stack + frame.iter] = t0
			aux = 1
			while aux ~= 0 do
				t0 = mem64[stack + frame.iter]
				t1 = stmt_len
				t1 += 128
				if t0 >=s t1 then
					break
				end
				t0 += 1
				mem64[stack + frame.iter] = t0
				aux = 0
				idx = stmt_len
				while idx ~= 0 do
					idx -= 1
					t0 = idx
					t1 = CF_SIZE
					t0 *= t1
					t0 += cfg
					u1 = mem64[t0 + CF_META]
					u2 = u1
					u2 &= CFM_PASSTHRU
					if u2 ~= 0 then
						u0 = 1
					else
						u2 = u1
						u2 &= CFM_ESCAPES
						if u2 ~= 0 then
							u0 = 2
						else
							u0 = 0
						end
					end

					if u0 == 0 then
						// normal insn
						u2 = mem64[t0 + CF_SUCC0]
						if u2 >=s 0 then
							u3 = CF_SIZE
							u2 *= u3
							u2 += cfg
							u3 = mem32[u2 + CF_LIVE_F]
							mem64[stack + frame.out_f] = u3
							u3 = mem32[u2 + CF_LIVE_R]
							mem64[stack + frame.out_r] = u3
						else
							u3 = mem64[stack + frame.all_f]
							mem64[stack + frame.out_f] = u3
							u3 = mem64[stack + frame.all_r]
							mem64[stack + frame.out_r] = u3
						end
						u2 = mem64[t0 + CF_META]
						u2 &= CFM_COND
						if u2 ~= 0 then
							u2 = mem64[t0 + CF_SUCC1]
							if u2 >=s 0 then
								u3 = CF_SIZE
								u2 *= u3
								u2 += cfg
								u3 = mem32[u2 + CF_LIVE_F]
								t1 = mem64[stack + frame.out_f]
								t1 |= u3
								mem64[stack + frame.out_f] = t1
								u3 = mem32[u2 + CF_LIVE_R]
								t1 = mem64[stack + frame.out_r]
								t1 |= u3
								mem64[stack + frame.out_r] = t1
							else
								u3 = mem64[stack + frame.all_f]
								t1 = mem64[stack + frame.out_f]
								t1 |= u3
								mem64[stack + frame.out_f] = t1
								u3 = mem64[stack + frame.all_r]
								t1 = mem64[stack + frame.out_r]
								t1 |= u3
								mem64[stack + frame.out_r] = t1
							end
						end
						// in_f = rflags | (out_f & ~kflags)
						u2 = mem64[t0 + CF_KFLAGS]
						u2 = ~u2
						u3 = mem64[stack + frame.out_f]
						u2 &= u3
						u3 = mem64[t0 + CF_RFLAGS]
						u2 |= u3
						// in_r = rregs | (out_r & ~wregs)
						u3 = mem64[t0 + CF_WREGS]
						u3 = ~u3
						t1 = mem64[stack + frame.out_r]
						u3 &= t1
						t1 = mem64[t0 + CF_RREGS]
						u3 |= t1
					else
						if u0 == 1 then
							// passthru label / anchor
							u2 = mem64[t0 + CF_SUCC0]
							if u2 >=s 0 then
								u3 = CF_SIZE
								u2 *= u3
								u2 += cfg
								u3 = mem32[u2 + CF_LIVE_F]
								mem64[stack + frame.out_f] = u3
								u2 = mem32[u2 + CF_LIVE_R]
								mem64[stack + frame.out_r] = u2
								u2 = u3
								u3 = mem64[stack + frame.out_r]
							else
								u2 = mem64[stack + frame.all_f]
								mem64[stack + frame.out_f] = u2
								u3 = mem64[stack + frame.all_r]
								mem64[stack + frame.out_r] = u3
							end
						else
							// escapes
							u2 = mem64[stack + frame.all_f]
							mem64[stack + frame.out_f] = u2
							u3 = mem64[stack + frame.all_r]
							mem64[stack + frame.out_r] = u3
						end
					end

					// Pack: live_f = in_f | (out_f << 32), live_r = in_r | (out_r << 32)
					t1 = mem64[stack + frame.out_f]
					t1 <<= 32
					u2 |= t1
					t1 = mem64[stack + frame.out_r]
					t1 <<= 32
					u3 |= t1
					t1 = mem64[t0 + CF_LIVE_F]
					if t1 ~= u2 then
						mem64[t0 + CF_LIVE_F] = u2
						mem64[t0 + CF_LIVE_R] = u3
						aux = 1
					else
						t1 = mem64[t0 + CF_LIVE_R]
						if t1 ~= u3 then
							mem64[t0 + CF_LIVE_F] = u2
							mem64[t0 + CF_LIVE_R] = u3
							aux = 1
						end
					end
				end
			end

			if aux == 0 then
				t0 = 1
			else
				t0 = 0
			end
			mem64[ctx + AC_CFG_CONV] = t0
		end
		ret
	end

align 4
// find_single_entry_prev_insn(arg0=ctx, arg1=idx) -> ret0=prev_idx or -1
find_single_entry_prev_insn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, idx @ abi.s1, cfg @ abi.s2, st @ abi.s3, res @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			idx = a1
			res = -1
			if idx ~= 0 then
				cfg = mem64[ctx + AC_CFG]
				t0 = idx
				t1 = CF_SIZE
				t0 *= t1
				t0 += cfg
				t1 = mem64[t0 + CF_INBR]
				if t1 == 0 then
					while idx ~= 0 do
						idx -= 1
						a0 = idx
						invoke core.stmt_ptr
						st = r0
						t0:32 = mem32[st + sapphire.SN_KIND]
						if t0 == sapphire.STMT_ANCHOR then
							t0 = idx
							t1 = CF_SIZE
							t0 *= t1
							t0 += cfg
							t1 = mem64[t0 + CF_INBR]
							if t1 ~= 0 then
								break
							end
						elseif t0 == sapphire.STMT_ALIGN then
							t0 = idx
							t1 = CF_SIZE
							t0 *= t1
							t0 += cfg
							t1 = mem64[t0 + CF_META]
							t1 &= CFM_PASSTHRU
							if t1 == 0 then
								break
							end
							t1 = mem64[t0 + CF_INBR]
							if t1 ~= 0 then
								break
							end
						else
							if t0 == 0 then
								a0 = mem64[st + sapphire.SN_ARG1]
								if a0 <s 0 then
									break
								end
								invoke core.sym_ptr
								t0 = mem64[r0 + sapphire.SM_KIND]
								if t0 ~= sapphire.SYM_PRIVATE_LABEL then
									break
								end
								t0 = idx
								t1 = CF_SIZE
								t0 *= t1
								t0 += cfg
								t1 = mem64[t0 + CF_INBR]
								if t1 ~= 0 then
									break
								end
							else
								if t0 == sapphire.STMT_INSN then
									t0 = idx
									t1 = CF_SIZE
									t0 *= t1
									t0 += cfg
									t1 = mem64[t0 + CF_META]
									t1 &= CFM_UNCOND | CFM_ESCAPES
									if t1 == 0 then
										res = idx
									end
								end
								break
							end
						end
					end
				end
			end
			r0 = res
		end
		ret
	end

// ============================================================================
// Region CPU Feature Verification (Direct + Transitive)
// ============================================================================

align 4
// x86_insn_req_features(arg0=X86Insn*) -> ret0=CPU_FEAT_* mask
x86_insn_req_features:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let u0 @ abi.arg2, u1 @ abi.arg3, u2 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let mnem @ abi.s0, has_ymm @ abi.s1, tbl @ abi.s2, res @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			res = 0
			mnem = mem64[a0 + x86_enc.XI_MNEM]
			if mnem ~= 0 then
				has_ymm = 0
				u0:32 = mem8[a0 + x86_enc.XI_NOPS]
				u1 = a0
				u1 += x86_enc.XI_OPS
				u2 = 0
				while u2 <s u0 do
					t0 = u2
					t1 = x86_enc.XO_SIZE
					t0 *= t1
					t0 += u1
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_REG then
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						if t1 == x86_enc.XR_YMM then
							has_ymm = 1
							break
						end
					end
					u2 += 1
				end

				// FMA3
				addr.near @tbl, d_fma_pfx_tbl
				a1 = mem64[tbl]
				while a1 ~= 0 do
					addr.near @a0, d_fma_pfx_tbl
					a1 += a0
					a0 = mnem
					invoke str_has_prefix
					if r0 ~= 0 then
						res = sapphire.CPU_FEAT_FMA3 | sapphire.CPU_FEAT_AVX
						break
					end
					tbl += 8
					a1 = mem64[tbl]
				end

				// AVX2
				if res == 0 then
					a0 = mnem
					addr.near @a1, d_fp_vpbc
					invoke str_has_prefix
					if r0 ~= 0 then
						res = sapphire.CPU_FEAT_AVX2
					end
				end
				if res == 0 then
					addr.near @tbl, d_avx2_tbl
					a1 = mem64[tbl]
					while a1 ~= 0 do
						addr.near @a0, d_avx2_tbl
						a1 += a0
						a0 = mnem
						invoke sys.streq
						if r0 ~= 0 then
							res = sapphire.CPU_FEAT_AVX2
							break
						end
						tbl += 8
						a1 = mem64[tbl]
					end
				end
				if res == 0 then
					if has_ymm ~= 0 then
						a0 = mnem
						addr.near @a1, d_fp_vp
						invoke str_has_prefix
						if r0 ~= 0 then
							res = sapphire.CPU_FEAT_AVX2
						end
					end
				end

				// AVX
				if res == 0 then
					t0 = mem8[mnem]
					if t0 == 'v' then
						res = sapphire.CPU_FEAT_AVX
					end
				end

				// SHA-NI
				if res == 0 then
					a0 = mnem
					addr.near @a1, d_fp_sha256
					invoke str_has_prefix
					if r0 ~= 0 then
						res = sapphire.CPU_FEAT_SHANI
					end
				end

				// SSE4.1
				if res == 0 then
					addr.near @tbl, d_s41_pfx_tbl
					a1 = mem64[tbl]
					while a1 ~= 0 do
						addr.near @a0, d_s41_pfx_tbl
						a1 += a0
						a0 = mnem
						invoke str_has_prefix
						if r0 ~= 0 then
							res = sapphire.CPU_FEAT_SSE41
							break
						end
						tbl += 8
						a1 = mem64[tbl]
					end
				end
				if res == 0 then
					addr.near @tbl, d_s41_tbl
					a1 = mem64[tbl]
					while a1 ~= 0 do
						addr.near @a0, d_s41_tbl
						a1 += a0
						a0 = mnem
						invoke sys.streq
						if r0 ~= 0 then
							res = sapphire.CPU_FEAT_SSE41
							break
						end
						tbl += 8
						a1 = mem64[tbl]
					end
				end
			end
			r0 = res
		end
		ret
	end

align 8
d_fma_pfx_tbl:
	qword d_fp_vfmadd - d_fma_pfx_tbl, d_fp_vfmsub - d_fma_pfx_tbl, d_fp_vfnmadd - d_fma_pfx_tbl, d_fp_vfnmsub - d_fma_pfx_tbl, 0
d_s41_pfx_tbl:
	qword d_fp_pblend - d_s41_pfx_tbl, d_fp_blend - d_s41_pfx_tbl, d_fp_round - d_s41_pfx_tbl, 0
d_avx2_tbl:
	qword d_f_vpermq - d_avx2_tbl, d_f_vpermd - d_avx2_tbl, d_f_vperm2i128 - d_avx2_tbl, d_f_vinserti128 - d_avx2_tbl, d_f_vextracti128 - d_avx2_tbl, 0
d_s41_tbl:
	qword d_f_pmulld - d_s41_tbl, d_f_pcmpeqq - d_s41_tbl, d_f_pcmpgtq - d_s41_tbl, d_f_ptest - d_s41_tbl, d_f_packusdw - d_s41_tbl
	qword d_f_dpps - d_s41_tbl, d_f_dppd - d_s41_tbl, d_f_pminsb - d_s41_tbl, d_f_pminsd - d_s41_tbl, d_f_pminuw - d_s41_tbl, d_f_pminud - d_s41_tbl
	qword d_f_pmaxsb - d_s41_tbl, d_f_pmaxsd - d_s41_tbl, d_f_pmaxuw - d_s41_tbl, d_f_pmaxud - d_s41_tbl, 0

d_fp_vfmadd:     byte "vfmadd",0
d_fp_vfmsub:     byte "vfmsub",0
d_fp_vfnmadd:    byte "vfnmadd",0
d_fp_vfnmsub:    byte "vfnmsub",0
d_fp_sha256:     byte "sha256",0
d_fp_vpbc:       byte "vpbroadcast",0
d_fp_vp:         byte "vp",0
d_fp_pblend:     byte "pblend",0
d_fp_blend:      byte "blend",0
d_fp_round:      byte "round",0
d_f_vpermq:      byte "vpermq",0
d_f_vpermd:      byte "vpermd",0
d_f_vperm2i128:  byte "vperm2i128",0
d_f_vinserti128: byte "vinserti128",0
d_f_vextracti128: byte "vextracti128",0
d_f_pmulld:      byte "pmulld",0
d_f_pcmpeqq:     byte "pcmpeqq",0
d_f_pcmpgtq:     byte "pcmpgtq",0
d_f_ptest:       byte "ptest",0
d_f_packusdw:    byte "packusdw",0
d_f_dpps:        byte "dpps",0
d_f_dppd:        byte "dppd",0
d_f_pminsb:      byte "pminsb",0
d_f_pminsd:      byte "pminsd",0
d_f_pminuw:      byte "pminuw",0
d_f_pminud:      byte "pminud",0
d_f_pmaxsb:      byte "pmaxsb",0
d_f_pmaxsd:      byte "pmaxsd",0
d_f_pmaxuw:      byte "pmaxuw",0
d_f_pmaxud:      byte "pmaxud",0

align 4
// expand_cpu_features(arg0=mask) -> ret0=expanded
expand_cpu_features:
	do
		let m @ abi.arg0, t @ abi.arg1, res @ abi.ret0
		t = m
		t &= sapphire.CPU_FEAT_AVX2
		if t ~= 0 then
			m |= sapphire.CPU_FEAT_AVX | sapphire.CPU_FEAT_SSE41 | sapphire.CPU_FEAT_SSE2
		end
		t = m
		t &= sapphire.CPU_FEAT_AVX
		if t ~= 0 then
			m |= sapphire.CPU_FEAT_SSE41 | sapphire.CPU_FEAT_SSE2
		end
		t = m
		t &= sapphire.CPU_FEAT_SSE41
		if t ~= 0 then
			m |= sapphire.CPU_FEAT_SSE2
		end
		res := m
		ret
	end

// first_missing_feat_name(arg0=missing_mask) -> ret0=cstr
first_missing_feat_name:
	do
		let m @ abi.arg0, t @ abi.arg1, res @ abi.ret0
		t = m
		t &= sapphire.CPU_FEAT_SHANI
		if t ~= 0 then
			addr @res, core_decl.kf_shani
			ret
		end
		t = m
		t &= sapphire.CPU_FEAT_FMA3
		if t ~= 0 then
			addr @res, core_decl.kf_fma3
			ret
		end
		t = m
		t &= sapphire.CPU_FEAT_AVX2
		if t ~= 0 then
			addr @res, core_decl.kf_avx2
			ret
		end
		t = m
		t &= sapphire.CPU_FEAT_AVX
		if t ~= 0 then
			addr @res, core_decl.kf_avx
			ret
		end
		t = m
		t &= sapphire.CPU_FEAT_SSE41
		if t ~= 0 then
			addr @res, core_decl.kf_sse41
			ret
		end
		t = m
		t &= sapphire.CPU_FEAT_SSE2
		if t ~= 0 then
			addr @res, core_decl.kf_sse2
			ret
		end
		t = m
		t &= sapphire.CPU_FEAT_ASIMD
		if t ~= 0 then
			addr @res, core_decl.kf_asimd
			ret
		end
		addr.near @res, d_s_unk_f
		ret
	end
d_s_unk_f: byte "unknown", 0

align 4
// stmt_direct_target_sym(arg0=Stmt*) -> ret0=sym_idx or -1
stmt_direct_target_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, ins @ abi.s1, mnem @ abi.s2, res @ abi.s3, op_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = a0
			res = -1
			t0:32 = mem32[st + sapphire.SN_KIND]
			if t0 == sapphire.STMT_INSN then
				ins = mem64[st + sapphire.SN_ARG1]
				if ins ~= 0 then
					t0 = mem64[state + sapphire.ST_ARCH]
					if t0 == sapphire.ARCH_AARCH64 then
						mnem = mem64[ins + a64_enc.AI_MNEM]
						if mnem ~= 0 then
							op_idx = -1
							a0 = mnem
							addr.near @a1, m_bl
							invoke sys.streq
							if r0 ~= 0 then
								op_idx = 0
							end
							if op_idx <s 0 then
								a0 = mnem
								addr.near @a1, m_b
								invoke sys.streq
								if r0 ~= 0 then
									op_idx = 0
								end
							end
							if op_idx <s 0 then
								t0 = mem8[mnem]
								if t0 == 'b' then
									t1 = mem8[mnem + 1]
									if t1 == '.' then
										op_idx = 0
									end
								end
							end
							if op_idx <s 0 then
								a0 = mnem
								addr.near @a1, m_cbz
								invoke sys.streq
								if r0 ~= 0 then
									op_idx = 1
								end
							end
							if op_idx <s 0 then
								a0 = mnem
								addr.near @a1, m_cbnz
								invoke sys.streq
								if r0 ~= 0 then
									op_idx = 1
								end
							end
							if op_idx <s 0 then
								a0 = mnem
								addr.near @a1, m_tbz
								invoke sys.streq
								if r0 ~= 0 then
									op_idx = 2
								end
							end
							if op_idx <s 0 then
								a0 = mnem
								addr.near @a1, m_tbnz
								invoke sys.streq
								if r0 ~= 0 then
									op_idx = 2
								end
							end
							if op_idx >=s 0 then
								t0 = mem64[ins + a64_enc.AI_NOPS]
								if op_idx <s t0 then
									t0 = op_idx
									t1 = a64_enc.AO_SIZE
									t0 *= t1
									t0 += ins
									t0 += a64_enc.AI_OPS
									t1:32 = mem16[t0 + a64_enc.AO_KIND]
									if t1 == a64_enc.AOP_IMM then
										a0 = st
										a1 = mem64[t0 + a64_enc.AO_E]
										invoke resolve_expr_to_label_sym
										res = r0
									end
								end
							end
						end
					else
						// x86
						mnem = mem64[ins + x86_enc.XI_MNEM]
						if mnem ~= 0 then
							t0:32 = mem8[ins + x86_enc.XI_NOPS]
							if t0 == 1 then
								t0 = ins
								t0 += x86_enc.XI_OPS
								t1:32 = mem8[t0 + x86_enc.XO_KIND]
								if t1 == x86_enc.XOP_IMM then
									t0 = mem8[mnem]
									if t0 == 'j' then
										op_idx = 1
									else
										a0 = mnem
										addr.near @a1, xm_call
										invoke sys.streq
										op_idx = r0
									end
									if op_idx ~= 0 then
										t0 = ins
										t0 += x86_enc.XI_OPS
										a0 = st
										a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
										invoke resolve_expr_to_label_sym
										res = r0
									end
								end
							end
						end
					end
				end
			end
			r0 = res
		end
		ret
	end

align 4
// check_region_features(arg0=AdviseCtx*)
check_region_features:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
		let ctx @ abi.s0, reg_len @ abi.s1, stmt_len @ abi.s2, eff_req @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arch: u64, chg: u64, ridx: u64, st_sp: u64, reg_sp: u64, avail: u64, miss: u64, aux: u64, aux2: u64, sbp: u64, emitted: u64, fd: u8[64]), align 16
			ctx = a0
			addr.near @a0, d_r_cpuf
			invoke is_rule_hidden
			if r0 == 0 then
				reg_len = mem64[state + sapphire.ST_REG_LEN]
				if reg_len ~= 0 then
					stmt_len = mem64[state + sapphire.ST_STMT_LEN]
					t0 = mem64[state + sapphire.ST_ARCH]
					mem64[stack + frame.arch] = t0

					// Fast path: skip region-feature analysis when no region has REG_ATTR_HAS_REQUIRES
					t1 = 0
					idx = 0
					while idx <s reg_len do
						a0 = idx
						invoke core.reg_ptr
						t0 = mem64[r0 + sapphire.RG_ATTRS]
						t0 &= sapphire.REG_ATTR_HAS_REQUIRES
						if t0 ~= 0 then
							t1 = 1
							break
						end
						idx += 1
					end
					if t1 ~= 0 then
						// Allocate eff_req[reg_len]
						a0 = reg_len
						a0 <<= 3
						invoke sys.alloc
						eff_req = r0
						t0 = 0
						mem64[stack + frame.chg] = t0
						idx = 0
						while idx <s reg_len do
							a0 = idx
							invoke core.reg_ptr
							t0 = mem64[r0 + sapphire.RG_REQS]
							mem64[eff_req + idx * 8] = t0
							if t0 ~= 0 then
								t1 = 1
								mem64[stack + frame.chg] = t1
							end
							idx += 1
						end

						// Direct x86 instruction features per region
						t0 = mem64[stack + frame.arch]
						if t0 == 0 then
							idx = 0
							while idx <s stmt_len do
								a0 = idx
								invoke core.stmt_ptr
								t0:32 = mem32[r0 + sapphire.SN_KIND]
								if t0 == sapphire.STMT_INSN then
									t0 = mem64[r0 + sapphire.SN_SRC_REG]
									if t0 >=s 0 then
										if t0 <s reg_len then
											mem64[stack + frame.ridx] = t0
											a0 = mem64[r0 + sapphire.SN_ARG1]
											if a0 ~= 0 then
												invoke x86_insn_req_features
												if r0 ~= 0 then
													t0 = mem64[stack + frame.ridx]
													t1 = mem64[eff_req + t0 * 8]
													t1 |= r0
													mem64[eff_req + t0 * 8] = t1
													t1 = 1
													mem64[stack + frame.chg] = t1
												end
											end
										end
									end
								end
								idx += 1
							end
						end

						// Transitive closure over direct calls/branches across regions (skipped when all eff_req == 0)
						t0 = mem64[stack + frame.chg]
						while t0 ~= 0 do
							t0 = 0
							mem64[stack + frame.chg] = t0
							idx = 0
							while idx <s stmt_len do
								a0 = idx
								invoke core.stmt_ptr
								t0 = mem64[r0 + sapphire.SN_SRC_REG]
								if t0 >=s 0 then
									if t0 <s reg_len then
										mem64[stack + frame.ridx] = t0
										a0 := r0
										invoke stmt_direct_target_sym
										if r0 >=s 0 then
											a0 := r0
											invoke core.sym_ptr
											t1 = mem64[r0 + sapphire.SM_REG_IDX]
											if t1 >=s 0 then
												if t1 <s reg_len then
													t0 = mem64[stack + frame.ridx]
													u0 = mem64[eff_req + t0 * 8]
													t1 = mem64[eff_req + t1 * 8]
													t1 |= u0
													if t1 ~= u0 then
														mem64[eff_req + t0 * 8] = t1
														t1 = 1
														mem64[stack + frame.chg] = t1
													end
												end
											end
										end
									end
								end
								idx += 1
							end
							t0 = mem64[stack + frame.chg]
						end

						// Scan statements in regions with REG_ATTR_HAS_REQUIRES
						idx = 0
						while idx <s stmt_len do
						a0 = idx
						invoke core.stmt_ptr
						mem64[stack + frame.st_sp] = r0
						t0:32 = mem32[r0 + sapphire.SN_KIND]
						if t0 == sapphire.STMT_INSN then
							t0 = mem64[r0 + sapphire.SN_SRC_REG]
							if t0 >=s 0 then
								if t0 <s reg_len then
									mem64[stack + frame.ridx] = t0
									a0 = t0
									invoke core.reg_ptr
									mem64[stack + frame.reg_sp] = r0
									t0 = mem64[r0 + sapphire.RG_ATTRS]
									t0 &= sapphire.REG_ATTR_HAS_REQUIRES
									if t0 ~= 0 then
										t1 = mem64[stack + frame.st_sp]
										a0 = mem64[t1 + sapphire.SN_FILE]
										a1 = mem64[t1 + sapphire.SN_LINE]
										addr.near @a2, d_r_cpuf
										invoke is_suppressed_at
										if r0 == 0 then
											t0 = mem64[stack + frame.reg_sp]
											a0 = mem64[t0 + sapphire.RG_REQS]
											invoke expand_cpu_features
											mem64[stack + frame.avail] = r0

											// 1. Direct x86 instruction check
											t0 = 0
											mem64[stack + frame.emitted] = t0
											t0 = mem64[stack + frame.arch]
											if t0 == 0 then
												t1 = mem64[stack + frame.st_sp]
												a0 = mem64[t1 + sapphire.SN_ARG1]
												if a0 ~= 0 then
													invoke x86_insn_req_features
													t0 = mem64[stack + frame.avail]
													t0 = ~t0
													r0 &= t0
													if r0 ~= 0 then
														a0 := r0
														invoke first_missing_feat_name
														mem64[stack + frame.miss] = r0
														t1 = mem64[stack + frame.st_sp]
														t0 = mem64[t1 + sapphire.SN_ARG1]
														t0 = mem64[t0 + x86_enc.XI_MNEM]
														mem64[stack + frame.aux] = t0
														invoke sb_begin
														mem64[stack + frame.sbp] = r0
														addr.near @a0, d_s_cf_d1
														invoke sb_cstr
														a0 = mem64[stack + frame.aux]
														invoke sb_cstr
														addr.near @a0, d_s_cf_d2
														invoke sb_cstr
														a0 = mem64[stack + frame.miss]
														invoke sb_cstr
														addr.near @a0, d_s_cf_d3
														invoke sb_cstr
														t0 = mem64[stack + frame.reg_sp]
														a0 = mem64[t0 + sapphire.RG_NAME]
														invoke sb_cstr
														a0 = '\''
														invoke sb_ch
														a0 = mem64[stack + frame.sbp]
														invoke sb_end
														addr_stack @a1, frame.fd
														addr.near @t0, d_r_cpuf
														mem64[a1 + FD_RULE] = t0
														t1 = mem64[stack + frame.st_sp]
														t0 = mem64[t1 + sapphire.SN_FILE]
														mem64[a1 + FD_FILE] = t0
														t0 = mem64[t1 + sapphire.SN_LINE]
														mem64[a1 + FD_LINE] = t0
														mem64[a1 + FD_MSG] = r0
														t0 = mem64[stack + frame.aux]
														mem64[a1 + FD_ACT] = t0
														addr.near @t0, d_s_cf_dcan
														mem64[a1 + FD_CAN] = t0
														addr.near @t0, d_s_cf_devs
														mem64[a1 + FD_EVS] = t0
														addr.near @t0, d_s_cf_dcs
														mem64[a1 + FD_CS] = t0
														a0 = ctx
														invoke push_finding_rec
														t0 = 1
														mem64[stack + frame.emitted] = t0
													end
												end
											end

											// 2. Transitive direct call/branch check
											t0 = mem64[stack + frame.emitted]
											if t0 == 0 then
												a0 = mem64[stack + frame.st_sp]
												invoke stmt_direct_target_sym
												if r0 >=s 0 then
													a0 := r0
													invoke core.sym_ptr
													mem64[stack + frame.aux] = r0
													t0 = mem64[r0 + sapphire.SM_REG_IDX]
													if t0 >=s 0 then
														if t0 <s reg_len then
															t1 = mem64[stack + frame.ridx]
															if t0 ~= t1 then
																mem64[stack + frame.aux2] = t0
																t1 = mem64[eff_req + t0 * 8]
																u0 = mem64[stack + frame.avail]
																u0 = ~u0
																t1 &= u0
																if t1 ~= 0 then
																	a0 = t1
																	invoke first_missing_feat_name
																	mem64[stack + frame.miss] = r0
																	a0 = mem64[stack + frame.aux2]
																	invoke core.reg_ptr
																	mem64[stack + frame.aux2] = r0
																	t0 = mem64[stack + frame.aux]
																	t0 = mem64[t0 + sapphire.SM_NAME]
																	mem64[stack + frame.aux] = t0
																	invoke sb_begin
																	mem64[stack + frame.sbp] = r0
																	addr.near @a0, d_s_cf_t1
																	invoke sb_cstr
																	a0 = mem64[stack + frame.aux]
																	invoke sb_cstr
																	addr.near @a0, d_s_cf_t2
																	invoke sb_cstr
																	t0 = mem64[stack + frame.aux2]
																	a0 = mem64[t0 + sapphire.RG_NAME]
																	invoke sb_cstr
																	addr.near @a0, d_s_cf_t3
																	invoke sb_cstr
																	a0 = mem64[stack + frame.miss]
																	invoke sb_cstr
																	addr.near @a0, d_s_cf_d3
																	invoke sb_cstr
																	t0 = mem64[stack + frame.reg_sp]
																	a0 = mem64[t0 + sapphire.RG_NAME]
																	invoke sb_cstr
																	a0 = '\''
																	invoke sb_ch
																	a0 = mem64[stack + frame.sbp]
																	invoke sb_end
																	addr_stack @a1, frame.fd
																	addr.near @t0, d_r_cpuf
																	mem64[a1 + FD_RULE] = t0
																	t1 = mem64[stack + frame.st_sp]
																	t0 = mem64[t1 + sapphire.SN_FILE]
																	mem64[a1 + FD_FILE] = t0
																	t0 = mem64[t1 + sapphire.SN_LINE]
																	mem64[a1 + FD_LINE] = t0
																	mem64[a1 + FD_MSG] = r0
																	t0 = mem64[stack + frame.aux]
																	mem64[a1 + FD_ACT] = t0
																	addr.near @t0, d_s_cf_tcan
																	mem64[a1 + FD_CAN] = t0
																	addr.near @t0, d_s_cf_tevs
																	mem64[a1 + FD_EVS] = t0
																	addr.near @t0, d_s_cf_tcs
																	mem64[a1 + FD_CS] = t0
																	a0 = ctx
																	invoke push_finding_rec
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

			// ---- 3b. --no-simd verification (#34) ----
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_NO_SIMD
			if t0 ~= 0 then
				stmt_len = mem64[state + sapphire.ST_STMT_LEN]
				reg_len = mem64[state + sapphire.ST_REG_LEN]
				t0 = mem64[state + sapphire.ST_ARCH]
				mem64[stack + frame.arch] = t0
				idx = 0
				while idx <s stmt_len do
					a0 = idx
					invoke core.stmt_ptr
					mem64[stack + frame.st_sp] = r0
					t0:32 = mem32[r0 + sapphire.SN_KIND]
					if t0 == sapphire.STMT_INSN then
						// Check region `allow_simd` opt-in
						t1 = 0
						t0 = mem64[r0 + sapphire.SN_SRC_REG]
						if t0 >=s 0 then
							if t0 <s reg_len then
								a0 = t0
								invoke core.reg_ptr
								t0 = mem64[r0 + sapphire.RG_ATTRS]
								t0 &= sapphire.REG_ATTR_ALLOW_SIMD
								if t0 ~= 0 then
									t1 = 1
								end
							end
						end
						if t1 == 0 then
							t0 = 0
							mem64[stack + frame.emitted] = t0       // hit flag
							t1 = mem64[stack + frame.st_sp]
							t0 = mem64[stack + frame.arch]
							if t0 == 0 then
								// x86-64: check vector/FP/x87/MMX/k operands + implicit FP/SIMD-state mnemonics
								eff_req = mem64[t1 + sapphire.SN_ARG1]
								if eff_req ~= 0 then
									t0 = mem64[eff_req + x86_enc.XI_MNEM]
									mem64[stack + frame.aux] = t0
									a1:32 = mem8[eff_req + x86_enc.XI_NOPS]
									a2 = 0
									while a2 <s a1 do
										t0 = a2
										movi @t1, x86_enc.XO_SIZE
										t0 *= t1
										t0 += eff_req
										t0 += x86_enc.XI_OPS
										t1:32 = mem8[t0 + x86_enc.XO_KIND]
										if t1 == x86_enc.XOP_REG then
											t1 = smem8[t0 + x86_enc.XO_RCLS]
											if t1 == x86_enc.XR_XMM then
												t0 = 1
												mem64[stack + frame.emitted] = t0
												break
											end
											if t1 >=u x86_enc.XR_YMM then
												t0 = 1
												mem64[stack + frame.emitted] = t0
												break
											end
										end
										a2 += 1
									end
									t0 = mem64[stack + frame.emitted]
									if t0 == 0 then
										addr.near @eff_req, d_ns_x86_tbl
										a1 = mem64[eff_req]
										while a1 ~= 0 do
											addr.near @a0, d_ns_x86_tbl
											a1 += a0
											a0 = mem64[stack + frame.aux]
											invoke sys.streq
											if r0 ~= 0 then
												t0 = 1
												mem64[stack + frame.emitted] = t0
												break
											end
											eff_req += 8
											a1 = mem64[eff_req]
										end
									end
								end
							else
								// AArch64: check B/H/S/D/Q/V regs, AOP_VLIST, AOP_FIMM, and FPCR/FPSR sysregs
								eff_req = mem64[t1 + sapphire.SN_ARG1]
								if eff_req ~= 0 then
									t0 = mem64[eff_req + a64_enc.AI_MNEM]
									mem64[stack + frame.aux] = t0
									a1 = mem64[eff_req + a64_enc.AI_NOPS]
									a2 = 0
									while a2 <s a1 do
										t0 = a2
										movi @t1, a64_enc.AO_SIZE
										t0 *= t1
										t0 += eff_req
										t0 += a64_enc.AI_OPS
										t1:32 = mem16[t0 + a64_enc.AO_KIND]
										if t1 == a64_enc.AOP_FIMM then
											t0 = 1
											mem64[stack + frame.emitted] = t0
											break
										end
										if t1 == a64_enc.AOP_VLIST then
											t0 = 1
											mem64[stack + frame.emitted] = t0
											break
										end
										if t1 == a64_enc.AOP_REG then
											t1:32 = mem16[t0 + a64_enc.AO_A]
											if t1 >=u a64_enc.RCLS_B then
												t0 = 1
												mem64[stack + frame.emitted] = t0
												break
											end
											if t1 == a64_enc.RCLS_SYS then
												t1 = mem64[t0 + a64_enc.AO_B]
												movi @u0, 0x5a20            // FPCR
												if t1 == u0 then
													t0 = 1
													mem64[stack + frame.emitted] = t0
													break
												end
												movi @u0, 0x5a21            // FPSR
												if t1 == u0 then
													t0 = 1
													mem64[stack + frame.emitted] = t0
													break
												end
											end
										end
										a2 += 1
									end
								end
							end
							t0 = mem64[stack + frame.emitted]
							if t0 ~= 0 then
								t1 = mem64[stack + frame.st_sp]
								a0 = mem64[t1 + sapphire.SN_FILE]
								a1 = mem64[t1 + sapphire.SN_LINE]
								addr.near @a2, d_r_nosimd
								invoke is_suppressed_at
								if r0 == 0 then
									invoke sb_begin
									mem64[stack + frame.sbp] = r0
									addr.near @a0, d_s_ns_m1
									invoke sb_cstr
									a0 = mem64[stack + frame.aux]
									invoke sb_cstr
									addr.near @a0, d_s_ns_m2
									invoke sb_cstr
									a0 = mem64[stack + frame.sbp]
									invoke sb_end
									addr_stack @a1, frame.fd
									addr.near @t0, d_r_nosimd
									mem64[a1 + FD_RULE] = t0
									t1 = mem64[stack + frame.st_sp]
									t0 = mem64[t1 + sapphire.SN_FILE]
									mem64[a1 + FD_FILE] = t0
									t0 = mem64[t1 + sapphire.SN_LINE]
									mem64[a1 + FD_LINE] = t0
									mem64[a1 + FD_MSG] = r0
									t0 = mem64[stack + frame.aux]
									mem64[a1 + FD_ACT] = t0
									addr.near @t0, d_s_ns_can
									mem64[a1 + FD_CAN] = t0
									addr.near @t0, d_s_ns_evs
									mem64[a1 + FD_EVS] = t0
									addr.near @t0, d_s_ns_cs
									mem64[a1 + FD_CS] = t0
									a0 = ctx
									invoke push_finding_rec
								end
							end
						end
					end
					idx += 1
				end
			end

			// ---- 3c. Whole-image / native-arm pin register enforcement (#34) ----
			addr.near @a0, d_r_pinclob
			invoke is_rule_hidden
			if r0 == 0 then
				t0 = mem64[state + sapphire.ST_ABI]
				t1 = mem64[state + sapphire.ST_PIN_LEN]
				if t0 ~= 0 then
					if t1 ~= 0 then
						// Build bitmask of active pinned physical GP registers in frame.avail
						a0 = 0
						mem64[stack + frame.avail] = a0
						eff_req = mem64[state + sapphire.ST_PINS]
						idx = 0
						while idx <s t1 do
							a0 = core_abi.PIN_SIZE
							a0 *= idx
							a0 += eff_req
							invoke core_abi.pin_active_reg
							if r0 >=s 0 then
								if r0 <s 32 then
									addr.near @a2, d_bit32_tbl
									a1 = mem32[a2 + r0 * 4]
									a0 = mem64[stack + frame.avail]
									a0 |= a1
									mem64[stack + frame.avail] = a0
								end
							end
							idx += 1
							t1 = mem64[state + sapphire.ST_PIN_LEN]
						end
						t0 = mem64[stack + frame.avail]
						if t0 ~= 0 then
							stmt_len = mem64[state + sapphire.ST_STMT_LEN]
							t0 = mem64[state + sapphire.ST_ARCH]
							mem64[stack + frame.arch] = t0
							idx = 0
							while idx <s stmt_len do
								a0 = idx
								invoke core.stmt_ptr
								mem64[stack + frame.st_sp] = r0
								t0:32 = mem32[r0 + sapphire.SN_KIND]
								if t0 == sapphire.STMT_INSN then
									// Check raw instructions (SN_SUGAR == 0) AND portable native-arm instructions (SN_SUGAR == 3)
									t1:32 = mem16[r0 + sapphire.SN_SUGAR]
									a0 = 0
									if t1 == 0 then
										a0 = 1
									elseif t1 == 3 then
										a0 = 1
									end
									if a0 ~= 0 then
										t0 = 0
										mem64[stack + frame.emitted] = t0   // wmask
										t1 = mem64[stack + frame.st_sp]
										t0 = mem64[stack + frame.arch]
										if t0 == 0 then
											// x86-64 written GP mask
											eff_req = mem64[t1 + sapphire.SN_ARG1]
											if eff_req ~= 0 then
												a0 = mem64[eff_req + x86_enc.XI_MNEM]
												mem64[stack + frame.aux] = a0
												// Skip j* branches and no-dst mnemonics
												t0 = mem8[a0]
												if t0 ~= 'j' then
													addr.near @reg_len, d_pc_x86_nodst
													a1 = mem64[reg_len]
													t1 = 0
													while a1 ~= 0 do
														addr.near @a0, d_pc_x86_nodst
														a1 += a0
														a0 = mem64[stack + frame.aux]
														invoke sys.streq
														if r0 ~= 0 then
															t1 = 1
															break
														end
														reg_len += 8
														a1 = mem64[reg_len]
													end
													if t1 == 0 then
														t0:32 = mem8[eff_req + x86_enc.XI_NOPS]
														if t0 >=s 1 then
															a2 = eff_req
															a2 += x86_enc.XI_OPS
															t1:32 = mem8[a2 + x86_enc.XO_KIND]
															if t1 == x86_enc.XOP_REG then
																a0 = smem8[a2 + x86_enc.XO_RCLS]
																a1:32 = mem8[a2 + x86_enc.XO_RNUM]
																invoke x86_reg_bit
																t1 = mem64[stack + frame.emitted]
																t1 |= r0
																mem64[stack + frame.emitted] = t1
															end
														end
														// xchg / xadd also write op1!
														t0:32 = mem8[eff_req + x86_enc.XI_NOPS]
														if t0 == 0 then
															// Implicit GP writes for 0-op instructions: cpuid (eax/ecx/edx/rbx), leave (rsp/rbp)
															a0 = mem64[stack + frame.aux]
															addr.near @a1, d_pc_cpuid
															invoke sys.streq
															if r0 ~= 0 then
																t1 = mem64[stack + frame.emitted]
																t1 |= 0x0F
																mem64[stack + frame.emitted] = t1
															else
																a0 = mem64[stack + frame.aux]
																addr.near @a1, d_pc_leave
																invoke sys.streq
																if r0 ~= 0 then
																	t1 = mem64[stack + frame.emitted]
																	t1 |= 0x30
																	mem64[stack + frame.emitted] = t1
																end
															end
														elseif t0 >=s 2 then
															a0 = mem64[stack + frame.aux]
															addr.near @a1, d_pc_xchg
															invoke sys.streq
															if r0 == 0 then
																a0 = mem64[stack + frame.aux]
																addr.near @a1, d_pc_xadd
																invoke sys.streq
															end
															if r0 ~= 0 then
																a2 = eff_req
																a2 += x86_enc.XI_OPS + x86_enc.XO_SIZE
																t1:32 = mem8[a2 + x86_enc.XO_KIND]
																if t1 == x86_enc.XOP_REG then
																	a0 = smem8[a2 + x86_enc.XO_RCLS]
																	a1:32 = mem8[a2 + x86_enc.XO_RNUM]
																	invoke x86_reg_bit
																	t1 = mem64[stack + frame.emitted]
																	t1 |= r0
																	mem64[stack + frame.emitted] = t1
																end
															end
														end
													end
												end
											end
										else
											// AArch64 written GP mask (including pre/post-index address writeback & ldp op1!)
											eff_req = mem64[t1 + sapphire.SN_ARG1]
											if eff_req ~= 0 then
												a0 = mem64[eff_req + a64_enc.AI_MNEM]
												mem64[stack + frame.aux] = a0
												// 1. Check ALL operands for AMEM_PRE / AMEM_POST / AMEM_POST_REG writeback on base reg!
												a1 = mem64[eff_req + a64_enc.AI_NOPS]
												a2 = 0
												while a2 <s a1 do
													t0 = a2
													movi @t1, a64_enc.AO_SIZE
													t0 *= t1
													t0 += eff_req
													t0 += a64_enc.AI_OPS
													t1:32 = mem16[t0 + a64_enc.AO_KIND]
													if t1 == a64_enc.AOP_MEM then
														t1:32 = mem16[t0 + a64_enc.AO_A]
														if t1 == a64_enc.AMEM_PRE then
															goto .pc_a64_wb
														elseif t1 == a64_enc.AMEM_POST then
															goto .pc_a64_wb
														elseif t1 == a64_enc.AMEM_POST_REG then
															.pc_a64_wb:
															t1 = mem64[t0 + a64_enc.AO_B]
															if t1 <u 31 then
																addr.near @u0, d_bit32_tbl
																t0 = mem32[u0 + t1 * 4]
																t1 = mem64[stack + frame.emitted]
																t1 |= t0
																mem64[stack + frame.emitted] = t1
															end
														end
													end
													a2 += 1
												end
												// 2. Skip b.* and no-dst mnemonics
												a0 = mem64[stack + frame.aux]
												t0 = mem8[a0]
												t1 = 0
												if t0 == 'b' then
													t0 = mem8[a0 + 1]
													if t0 == '.' then
														t1 = 1
													end
												end
												if t1 == 0 then
													addr.near @reg_len, d_pc_a64_nodst
													a1 = mem64[reg_len]
													while a1 ~= 0 do
														addr.near @a0, d_pc_a64_nodst
														a1 += a0
														a0 = mem64[stack + frame.aux]
														invoke sys.streq
														if r0 ~= 0 then
															t1 = 1
															break
														end
														reg_len += 8
														a1 = mem64[reg_len]
													end
												end
												if t1 == 0 then
													t0 = mem64[eff_req + a64_enc.AI_NOPS]
													if t0 >=s 1 then
														a2 = eff_req
														a2 += a64_enc.AI_OPS
														t1:32 = mem16[a2 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_REG then
															t1:32 = mem16[a2 + a64_enc.AO_A]
															if t1 == a64_enc.RCLS_X then
																goto .pc_a64_o0
															elseif t1 == a64_enc.RCLS_W then
																.pc_a64_o0:
																t1 = mem64[a2 + a64_enc.AO_B]
																if t1 <u 31 then
																	addr.near @u0, d_bit32_tbl
																	t0 = mem32[u0 + t1 * 4]
																	t1 = mem64[stack + frame.emitted]
																	t1 |= t0
																	mem64[stack + frame.emitted] = t1
																end
															end
														end
													end
													// ldp/ldnp/ldpsw/ldxp/ldaxp & LSE atomics (swp*, ldadd*, ..., casp*) also write op1!
													t0 = mem64[eff_req + a64_enc.AI_NOPS]
													if t0 >=s 2 then
														a2 = eff_req
														a2 += a64_enc.AI_OPS + a64_enc.AO_SIZE
														t1:32 = mem16[a2 + a64_enc.AO_KIND]
														if t1 == a64_enc.AOP_REG then
															t1:32 = mem16[a2 + a64_enc.AO_A]
															if t1 == a64_enc.RCLS_X then
																goto .pc_a64_o1_chk
															elseif t1 == a64_enc.RCLS_W then
																.pc_a64_o1_chk:
																t1 = mem64[a2 + a64_enc.AO_B]
																if t1 <u 31 then
																	addr.near @u0, d_bit32_tbl
																	t0 = mem32[u0 + t1 * 4]
																	t1 = mem64[stack + frame.avail]
																	t1 &= t0
																	if t1 ~= 0 then
																		mem64[stack + frame.miss] = t0
																		addr.near @reg_len, d_pc_a64_dst2
																		a1 = mem64[reg_len]
																		while a1 ~= 0 do
																			addr.near @a0, d_pc_a64_dst2
																			a1 += a0
																			a0 = mem64[stack + frame.aux]
																			invoke str_has_prefix
																			if r0 ~= 0 then
																				t0 = mem64[stack + frame.miss]
																				t1 = mem64[stack + frame.emitted]
																				t1 |= t0
																				mem64[stack + frame.emitted] = t1
																				break
																			end
																			reg_len += 8
																			a1 = mem64[reg_len]
																		end
																	end
																end
															end
														end
													end
												end
											end
										end
										t0 = mem64[stack + frame.emitted]
										t1 = mem64[stack + frame.avail]
										t0 &= t1
										if t0 ~= 0 then
											t1 = mem64[stack + frame.st_sp]
											a0 = mem64[t1 + sapphire.SN_FILE]
											a1 = mem64[t1 + sapphire.SN_LINE]
											addr.near @a2, d_r_pinclob
											invoke is_suppressed_at
											if r0 == 0 then
												invoke sb_begin
												mem64[stack + frame.sbp] = r0
												addr.near @a0, d_s_pc_m1
												invoke sb_cstr
												a0 = mem64[stack + frame.aux]
												invoke sb_cstr
												addr.near @a0, d_s_pc_m2
												invoke sb_cstr
												a0 = mem64[stack + frame.sbp]
												invoke sb_end
												addr_stack @a1, frame.fd
												addr.near @t0, d_r_pinclob
												mem64[a1 + FD_RULE] = t0
												t1 = mem64[stack + frame.st_sp]
												t0 = mem64[t1 + sapphire.SN_FILE]
												mem64[a1 + FD_FILE] = t0
												t0 = mem64[t1 + sapphire.SN_LINE]
												mem64[a1 + FD_LINE] = t0
												mem64[a1 + FD_MSG] = r0
												t0 = mem64[stack + frame.aux]
												mem64[a1 + FD_ACT] = t0
												addr.near @t0, d_s_pc_can
												mem64[a1 + FD_CAN] = t0
												addr.near @t0, d_s_pc_evs
												mem64[a1 + FD_EVS] = t0
												addr.near @t0, d_s_pc_cs
												mem64[a1 + FD_CS] = t0
												a0 = ctx
												invoke push_finding_rec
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
		end
		ret
	end

d_r_pinclob: byte "pin-clobber", 0
d_s_pc_m1:   byte "instruction '", 0
d_s_pc_m2:   byte "' writes to a pinned physical register (use `// advise:ignore pin-clobber` if intentional)", 0
d_s_pc_can:  byte "use a different scratch register or annotate intentional initialization with `// advise:ignore pin-clobber`", 0
d_s_pc_evs:  byte "unannotated write to register reserved by a `pin` declaration for the active ABI", 0
d_s_pc_cs:   byte "correctness (prevents silent corruption of global/per-CPU pinned register)", 0

align 4
// check_alias_clobber(arg0=AdviseCtx*)
// Emits [alias-clobber] findings recorded by ext.asm for cross-target `let` alias collisions.
check_alias_clobber:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, arr @ abi.s1, cnt @ abi.s2, idx @ abi.s3, rec @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fd: u64[8], sbp: u64), align 16
			ctx = a0
			addr.near @a0, d_r_alclob
			invoke is_rule_hidden
			if r0 ~= 0 then
				goto .cac_done
			end
			arr = mem64[state + sapphire.ST_AL_CLOBS]
			cnt = mem64[state + sapphire.ST_AL_CLOB_LEN]
			if arr == 0 then
				goto .cac_done
			end
			idx = 0
			while idx <s cnt do
				rec = sapphire.ALC_SIZE
				rec *= idx
				rec += arr
				a0 = mem64[rec + sapphire.ALC_FILE]
				a1 = mem64[rec + sapphire.ALC_LINE]
				addr.near @a2, d_r_alclob
				invoke is_suppressed_at
				if r0 == 0 then
					invoke sb_begin
					mem64[stack + frame.sbp] = r0
					addr.near @a0, d_s_ac_m1
					invoke sb_cstr
					a0 = mem64[rec + sapphire.ALC_RD]
					invoke sb_cstr
					addr.near @a0, d_s_ac_m2
					invoke sb_cstr
					t0 = mem64[rec + sapphire.ALC_SLOT]
					if t0 == 0 then
						addr.near @a0, d_s_ac_s0
					elseif t0 == 1 then
						addr.near @a0, d_s_ac_s1
					else
						addr.near @a0, d_s_ac_s2
					end
					invoke sb_cstr
					addr.near @a0, d_s_ac_m3
					invoke sb_cstr
					a0 = mem64[rec + sapphire.ALC_WR]
					invoke sb_cstr
					addr.near @a0, d_s_ac_m4
					invoke sb_cstr
					a0 = mem64[rec + sapphire.ALC_WLINE]
					invoke sb_u64
					addr.near @a0, d_s_ac_m5
					invoke sb_cstr
					a0 = mem64[stack + frame.sbp]
					invoke sb_end
					addr_stack @a1, frame.fd
					addr.near @t0, d_r_alclob
					mem64[a1 + FD_RULE] = t0
					t0 = mem64[rec + sapphire.ALC_FILE]
					mem64[a1 + FD_FILE] = t0
					t0 = mem64[rec + sapphire.ALC_LINE]
					mem64[a1 + FD_LINE] = t0
					mem64[a1 + FD_MSG] = r0
					t0 = mem64[rec + sapphire.ALC_RD]
					mem64[a1 + FD_ACT] = t0
					addr.near @t0, d_s_ac_can
					mem64[a1 + FD_CAN] = t0
					addr.near @t0, d_s_ac_evs
					mem64[a1 + FD_EVS] = t0
					addr.near @t0, d_s_ac_cs
					mem64[a1 + FD_CS] = t0
					a0 = ctx
					invoke push_finding_rec
				end
				idx += 1
			end
			.cac_done:
		end
		ret
	end

d_r_alclob: byte "alias-clobber", 0
d_s_ac_m1:  byte "read of portable `let` alias '", 0
d_s_ac_m2:  byte "' may read a value overwritten on ", 0
d_s_ac_s0:  byte "aapcs64 (x0)", 0
d_s_ac_s1:  byte "aapcs64 (x1)", 0
d_s_ac_s2:  byte "sysv_x64 (rdx)", 0
d_s_ac_m3:  byte " via cross-target alias '", 0
d_s_ac_m4:  byte "' (line ", 0
d_s_ac_m5:  byte ")", 0
d_s_ac_can: byte "use a non-aliasing scratch/temp register or save the value before writing the conflicting alias", 0
d_s_ac_evs: byte "distinct `let` aliases map to the same physical register on the active ABI but different registers on the counterpart portable ABI", 0
d_s_ac_cs:  byte "correctness (prevents silent cross-architecture register corruption)", 0
d_pc_xchg:   byte "xchg", 0
d_pc_xadd:   byte "xadd", 0
d_pc_cpuid:  byte "cpuid", 0
d_pc_leave:  byte "leave", 0
align 8
d_pc_x86_nodst:
	qword .px_cmp - d_pc_x86_nodst, .px_test - d_pc_x86_nodst, .px_push - d_pc_x86_nodst, .px_call - d_pc_x86_nodst, .px_ret - d_pc_x86_nodst, .px_iret - d_pc_x86_nodst, .px_iretq - d_pc_x86_nodst, .px_iretd - d_pc_x86_nodst, .px_iretw - d_pc_x86_nodst
	qword .px_sysret - d_pc_x86_nodst, .px_sysretq - d_pc_x86_nodst, .px_syscall - d_pc_x86_nodst, .px_hlt - d_pc_x86_nodst, .px_ud2 - d_pc_x86_nodst, .px_out - d_pc_x86_nodst, .px_bt - d_pc_x86_nodst, .px_nop - d_pc_x86_nodst
	qword .px_pause - d_pc_x86_nodst, .px_lfence - d_pc_x86_nodst, .px_mfence - d_pc_x86_nodst, .px_sfence - d_pc_x86_nodst, .px_clflush - d_pc_x86_nodst, .px_int - d_pc_x86_nodst, .px_int3 - d_pc_x86_nodst, 0
.px_cmp:     byte "cmp", 0
.px_test:    byte "test", 0
.px_push:    byte "push", 0
.px_call:    byte "call", 0
.px_ret:     byte "ret", 0
.px_iret:    byte "iret", 0
.px_iretq:   byte "iretq", 0
.px_iretd:   byte "iretd", 0
.px_iretw:   byte "iretw", 0
.px_sysret:  byte "sysret", 0
.px_sysretq: byte "sysretq", 0
.px_syscall: byte "syscall", 0
.px_hlt:     byte "hlt", 0
.px_ud2:     byte "ud2", 0
.px_out:     byte "out", 0
.px_bt:      byte "bt", 0
.px_nop:     byte "nop", 0
.px_pause:   byte "pause", 0
.px_lfence:  byte "lfence", 0
.px_mfence:  byte "mfence", 0
.px_sfence:  byte "sfence", 0
.px_clflush: byte "clflush", 0
.px_int:     byte "int", 0
.px_int3:    byte "int3", 0
align 8
d_pc_a64_nodst:
	qword .pa_cmp - d_pc_a64_nodst, .pa_cmn - d_pc_a64_nodst, .pa_tst - d_pc_a64_nodst, .pa_ccmp - d_pc_a64_nodst, .pa_ccmn - d_pc_a64_nodst
	qword .pa_str - d_pc_a64_nodst, .pa_strb - d_pc_a64_nodst, .pa_strh - d_pc_a64_nodst, .pa_stur - d_pc_a64_nodst, .pa_sturb - d_pc_a64_nodst, .pa_sturh - d_pc_a64_nodst
	qword .pa_stp - d_pc_a64_nodst, .pa_stnp - d_pc_a64_nodst, .pa_stlr - d_pc_a64_nodst, .pa_stlrb - d_pc_a64_nodst, .pa_stlrh - d_pc_a64_nodst, .pa_prfm - d_pc_a64_nodst
	qword .pa_cbz - d_pc_a64_nodst, .pa_cbnz - d_pc_a64_nodst, .pa_tbz - d_pc_a64_nodst, .pa_tbnz - d_pc_a64_nodst, .pa_b - d_pc_a64_nodst, .pa_bl - d_pc_a64_nodst, .pa_br - d_pc_a64_nodst, .pa_blr - d_pc_a64_nodst
	qword .pa_ret - d_pc_a64_nodst, .pa_svc - d_pc_a64_nodst, .pa_hvc - d_pc_a64_nodst, .pa_smc - d_pc_a64_nodst, .pa_eret - d_pc_a64_nodst, .pa_eretaa - d_pc_a64_nodst, .pa_eretab - d_pc_a64_nodst
	qword .pa_hlt - d_pc_a64_nodst, .pa_brk - d_pc_a64_nodst, .pa_nop - d_pc_a64_nodst, .pa_dmb - d_pc_a64_nodst, .pa_dsb - d_pc_a64_nodst, .pa_isb - d_pc_a64_nodst, .pa_msr - d_pc_a64_nodst
	qword .pa_ic - d_pc_a64_nodst, .pa_dc - d_pc_a64_nodst, .pa_tlbi - d_pc_a64_nodst, .pa_at - d_pc_a64_nodst, 0
.pa_cmp:    byte "cmp", 0
.pa_cmn:    byte "cmn", 0
.pa_tst:    byte "tst", 0
.pa_ccmp:   byte "ccmp", 0
.pa_ccmn:   byte "ccmn", 0
.pa_str:    byte "str", 0
.pa_strb:   byte "strb", 0
.pa_strh:   byte "strh", 0
.pa_stur:   byte "stur", 0
.pa_sturb:  byte "sturb", 0
.pa_sturh:  byte "sturh", 0
.pa_stp:    byte "stp", 0
.pa_stnp:   byte "stnp", 0
.pa_stlr:   byte "stlr", 0
.pa_stlrb:  byte "stlrb", 0
.pa_stlrh:  byte "stlrh", 0
.pa_prfm:   byte "prfm", 0
.pa_cbz:    byte "cbz", 0
.pa_cbnz:   byte "cbnz", 0
.pa_tbz:    byte "tbz", 0
.pa_tbnz:   byte "tbnz", 0
.pa_b:      byte "b", 0
.pa_bl:     byte "bl", 0
.pa_br:     byte "br", 0
.pa_blr:    byte "blr", 0
.pa_ret:    byte "ret", 0
.pa_svc:    byte "svc", 0
.pa_hvc:    byte "hvc", 0
.pa_smc:    byte "smc", 0
.pa_eret:   byte "eret", 0
.pa_eretaa: byte "eretaa", 0
.pa_eretab: byte "eretab", 0
.pa_hlt:    byte "hlt", 0
.pa_brk:    byte "brk", 0
.pa_nop:    byte "nop", 0
.pa_dmb:    byte "dmb", 0
.pa_dsb:    byte "dsb", 0
.pa_isb:    byte "isb", 0
.pa_msr:    byte "msr", 0
.pa_ic:     byte "ic", 0
.pa_dc:     byte "dc", 0
.pa_tlbi:   byte "tlbi", 0
.pa_at:     byte "at", 0
align 8
d_pc_a64_dst2:
	qword .pd_ldp - d_pc_a64_dst2, .pd_ldnp - d_pc_a64_dst2, .pd_ldxp - d_pc_a64_dst2, .pd_ldaxp - d_pc_a64_dst2
	qword .pd_swp - d_pc_a64_dst2, .pd_ldadd - d_pc_a64_dst2, .pd_ldclr - d_pc_a64_dst2, .pd_ldeor - d_pc_a64_dst2
	qword .pd_ldset - d_pc_a64_dst2, .pd_ldsmax - d_pc_a64_dst2, .pd_ldsmin - d_pc_a64_dst2, .pd_ldumax - d_pc_a64_dst2
	qword .pd_ldumin - d_pc_a64_dst2, .pd_casp - d_pc_a64_dst2, 0
.pd_ldp:    byte "ldp", 0
.pd_ldnp:   byte "ldnp", 0
.pd_ldxp:   byte "ldxp", 0
.pd_ldaxp:  byte "ldaxp", 0
.pd_swp:    byte "swp", 0
.pd_ldadd:  byte "ldadd", 0
.pd_ldclr:  byte "ldclr", 0
.pd_ldeor:  byte "ldeor", 0
.pd_ldset:  byte "ldset", 0
.pd_ldsmax: byte "ldsmax", 0
.pd_ldsmin: byte "ldsmin", 0
.pd_ldumax: byte "ldumax", 0
.pd_ldumin: byte "ldumin", 0
.pd_casp:   byte "casp", 0

d_r_nosimd: byte "no-simd", 0
d_s_ns_m1:  byte "FP/SIMD instruction '", 0
d_s_ns_m2:  byte "' is forbidden under --no-simd (annotate with `// advise:ignore no-simd` or place in a `region ..., allow_simd`)", 0
d_s_ns_can: byte "remove FP/SIMD usage or move to an explicit `region ..., allow_simd` context-switch block", 0
d_s_ns_evs: byte "instruction accesses FP/SIMD/x87/vector state while --no-simd is active", 0
d_s_ns_cs:  byte "kernel/freestanding safety (prevents #NM/#UD and corrupting caller FPU state)", 0
align 8
d_ns_x86_tbl:
	qword .ns_emms - d_ns_x86_tbl, .ns_femms - d_ns_x86_tbl, .ns_vzu - d_ns_x86_tbl, .ns_vza - d_ns_x86_tbl, .ns_ldmx - d_ns_x86_tbl, .ns_stmx - d_ns_x86_tbl, .ns_vldmx - d_ns_x86_tbl, .ns_vstmx - d_ns_x86_tbl
	qword .ns_fxs - d_ns_x86_tbl, .ns_fxs64 - d_ns_x86_tbl, .ns_fxr - d_ns_x86_tbl, .ns_fxr64 - d_ns_x86_tbl, .ns_xs - d_ns_x86_tbl, .ns_xs64 - d_ns_x86_tbl, .ns_xso - d_ns_x86_tbl, .ns_xso64 - d_ns_x86_tbl
	qword .ns_xsc - d_ns_x86_tbl, .ns_xsc64 - d_ns_x86_tbl, .ns_xss - d_ns_x86_tbl, .ns_xss64 - d_ns_x86_tbl, .ns_xr - d_ns_x86_tbl, .ns_xr64 - d_ns_x86_tbl, .ns_xrs - d_ns_x86_tbl, .ns_xrs64 - d_ns_x86_tbl
	qword .ns_fninit - d_ns_x86_tbl, .ns_finit - d_ns_x86_tbl, .ns_fnclex - d_ns_x86_tbl, .ns_fclex - d_ns_x86_tbl, .ns_fwait - d_ns_x86_tbl, .ns_wait - d_ns_x86_tbl
	qword .ns_fldcw - d_ns_x86_tbl, .ns_fstcw - d_ns_x86_tbl, .ns_fnstcw - d_ns_x86_tbl, .ns_fstsw - d_ns_x86_tbl, .ns_fnstsw - d_ns_x86_tbl
	qword .ns_fldenv - d_ns_x86_tbl, .ns_fstenv - d_ns_x86_tbl, .ns_fnstenv - d_ns_x86_tbl, .ns_fsave - d_ns_x86_tbl, .ns_fnsave - d_ns_x86_tbl, .ns_frstor - d_ns_x86_tbl
	qword .ns_fld - d_ns_x86_tbl, .ns_fst - d_ns_x86_tbl, .ns_fstp - d_ns_x86_tbl, .ns_fild - d_ns_x86_tbl, .ns_fist - d_ns_x86_tbl, .ns_fistp - d_ns_x86_tbl, .ns_fisttp - d_ns_x86_tbl, 0
.ns_emms:    byte "emms", 0
.ns_femms:   byte "femms", 0
.ns_vzu:     byte "vzeroupper", 0
.ns_vza:     byte "vzeroall", 0
.ns_ldmx:    byte "ldmxcsr", 0
.ns_stmx:    byte "stmxcsr", 0
.ns_vldmx:   byte "vldmxcsr", 0
.ns_vstmx:   byte "vstmxcsr", 0
.ns_fxs:     byte "fxsave", 0
.ns_fxs64:   byte "fxsave64", 0
.ns_fxr:     byte "fxrstor", 0
.ns_fxr64:   byte "fxrstor64", 0
.ns_xs:      byte "xsave", 0
.ns_xs64:    byte "xsave64", 0
.ns_xso:     byte "xsaveopt", 0
.ns_xso64:   byte "xsaveopt64", 0
.ns_xsc:     byte "xsavec", 0
.ns_xsc64:   byte "xsavec64", 0
.ns_xss:     byte "xsaves", 0
.ns_xss64:   byte "xsaves64", 0
.ns_xr:      byte "xrstor", 0
.ns_xr64:    byte "xrstor64", 0
.ns_xrs:     byte "xrstors", 0
.ns_xrs64:   byte "xrstors64", 0
.ns_fninit:  byte "fninit", 0
.ns_finit:   byte "finit", 0
.ns_fnclex:  byte "fnclex", 0
.ns_fclex:   byte "fclex", 0
.ns_fwait:   byte "fwait", 0
.ns_wait:    byte "wait", 0
.ns_fldcw:   byte "fldcw", 0
.ns_fstcw:   byte "fstcw", 0
.ns_fnstcw:  byte "fnstcw", 0
.ns_fstsw:   byte "fstsw", 0
.ns_fnstsw:  byte "fnstsw", 0
.ns_fldenv:  byte "fldenv", 0
.ns_fstenv:  byte "fstenv", 0
.ns_fnstenv: byte "fnstenv", 0
.ns_fsave:   byte "fsave", 0
.ns_fnsave:  byte "fnsave", 0
.ns_frstor:  byte "frstor", 0
.ns_fld:     byte "fld", 0
.ns_fst:     byte "fst", 0
.ns_fstp:    byte "fstp", 0
.ns_fild:    byte "fild", 0
.ns_fist:    byte "fist", 0
.ns_fistp:   byte "fistp", 0
.ns_fisttp:  byte "fisttp", 0

d_r_cpuf:    byte "cpu-feature-mismatch", 0
d_s_cf_d1:   byte "instruction '", 0
d_s_cf_d2:   byte "' requires CPU feature '", 0
d_s_cf_d3:   byte "', which is not declared in region '", 0
d_s_cf_dcan: byte "move instruction to a region declaring the required feature or add it to `requires=`", 0
d_s_cf_devs: byte "enclosing region has explicit `requires=` without the required CPU extension", 0
d_s_cf_dcs:  byte "correctness (prevents #UD on CPUs without the extension)", 0
d_s_cf_t1:   byte "call/branch to '", 0
d_s_cf_t2:   byte "' (region '", 0
d_s_cf_t3:   byte "') transitively requires CPU feature '", 0
d_s_cf_tcan: byte "guard dispatch outside `requires=` baseline regions, add the feature to `requires=`, or annotate with `// advise:ignore cpu-feature-mismatch`", 0
d_s_cf_tevs: byte "callee region transitively requires a CPU extension absent from caller region's `requires=`", 0
d_s_cf_tcs:  byte "correctness (prevents #UD via unguarded cross-tier call)", 0

align 4
cmp_cstr_lex:
	do
		let a @ abi.arg0, b @ abi.arg1, c1 @ abi.arg2, c2 @ abi.arg3, res @ abi.ret0
		if a == 0 then
			if b == 0 then
				res = 0
			else
				res = -1
			end
			ret
		end
		if b == 0 then
			res = 1
			ret
		end
		repeat
			c1 = mem8[a]
			a += 1
			c2 = mem8[b]
			b += 1
			if c1 ~= c2 then
				c1 -= c2
				res := c1
				ret
			end
		until c1 == 0
		res = 0
		ret
	end

// sort_findings(arg0=AdviseCtx*) — deterministic insertion sort by (file, line, rule_id)
align 4
sort_findings:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg2, u1 @ abi.arg3
		let arr @ abi.s0, flen @ abi.s1, i @ abi.s2, j @ abi.s3, prev_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: u8[64]), align 16
			arr = mem64[a0 + AC_FINDINGS]
			flen = mem64[a0 + AC_FIND_LEN]
			if flen >=s 2 then
				i = 1
				while i <s flen do
					// Copy findings[i] into tmp
					t0 = i
					t0 <<= 6
					t0 += arr
					addr_stack @t1, frame.tmp
					u0 = 0
					while u0 <s 8 do
						u1 = mem64[t0 + u0 * 8]
						mem64[t1 + u0 * 8] = u1
						u0 += 1
					end
					j = i
					while j ~= 0 do
						t0 = j
						t0 -= 1
						t0 <<= 6
						prev_p = arr
						prev_p += t0
						addr_stack @a1, frame.tmp
						a0 = mem64[prev_p + FD_FILE]
						a1 = mem64[a1 + FD_FILE]
						invoke cmp_cstr_lex
						if r0 <s 0 then
							break
						end
						if r0 == 0 then
							addr_stack @t1, frame.tmp
							u0 = mem64[prev_p + FD_LINE]
							u1 = mem64[t1 + FD_LINE]
							if u0 <s u1 then
								break
							end
							if u0 == u1 then
								a0 = mem64[prev_p + FD_RULE]
								a1 = mem64[t1 + FD_RULE]
								invoke cmp_cstr_lex
								if r0 <=s 0 then
									break
								end
							end
						end
						// Shift findings[j-1] -> findings[j]
						t0 = j
						t0 <<= 6
						t0 += arr
						u0 = 0
						while u0 <s 8 do
							u1 = mem64[prev_p + u0 * 8]
							mem64[t0 + u0 * 8] = u1
							u0 += 1
						end
						j -= 1
					end
					// Insert tmp at findings[j]
					t0 = j
					t0 <<= 6
					t0 += arr
					addr_stack @t1, frame.tmp
					u0 = 0
					while u0 <s 8 do
						u1 = mem64[t1 + u0 * 8]
						mem64[t0 + u0 * 8] = u1
						u0 += 1
					end
					i += 1
				end
			end
		end
		ret
	end

// ============================================================================
// Top-Level Entry: run_advise()
// ============================================================================

align 4
// flatten_obj_stmts_for_advise() — copy emitted --emit obj region statements into flat ST_STMTS
// with STMT_FILL section barriers so CFG, contracts, --no-simd, and lint analyze object files identically.
flatten_obj_stmts_for_advise:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ri @ abi.s0, rlen @ abi.s1, reg @ abi.s2, sidx @ abi.s3, slen @ abi.s4
		t0 = mem64[state + sapphire.ST_OUT_FMT]
		if t0 ~= sapphire.FMT_OBJECT then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, sv_act: u64, last_file: u64, last_line: u64), align 16
			t0 = mem64[state + sapphire.ST_ACT_REG]
			mem64[stack + frame.sv_act] = t0
			t0 = -1
			mem64[state + sapphire.ST_ACT_REG] = t0
			// Reset flat ST_STMTS (which in --emit obj only holds top-level STMT_ANCHORs) before flattening
			t0 = 0
			mem64[state + sapphire.ST_STMT_LEN] = t0
			ri = 0
			rlen = mem64[state + sapphire.ST_REG_LEN]
			while ri <s rlen do
				a0 = ri
				invoke core.reg_ptr
				reg = r0
				t0 = mem64[reg + sapphire.RG_EMITTED]
				if t0 ~= 0 then
					slen = mem64[reg + sapphire.RG_STMT_LEN]
					if slen >s 0 then
						t0 = 0
						mem64[stack + frame.last_file] = t0
						mem64[stack + frame.last_line] = t0
						sidx = 0
						while sidx <s slen do
							t0 = sapphire.SN_SIZE
							t1 = sidx
							t1 *= t0
							t0 = mem64[reg + sapphire.RG_STMTS]
							t1 += t0
							mem64[stack + frame.src_p] = t1
							t0 = mem64[t1 + sapphire.SN_FILE]
							if t0 ~= 0 then
								mem64[stack + frame.last_file] = t0
								t0 = mem64[t1 + sapphire.SN_LINE]
								mem64[stack + frame.last_line] = t0
							end
							a0 = 0
							a1 = 0
							a2 = 0
							a3 = 0
							a4 = -1
							a5 = 64
							invoke core.add_stmt
							// Copy all 128 bytes (SN_SIZE) verbatim from region stmt to flat stmt
							a1 = mem64[stack + frame.src_p]
							a2 = 0
							while a2 <u sapphire.SN_SIZE do
								t0 = mem64[a1 + a2]
								mem64[r0 + a2] = t0
								a2 += 8
							end
							t0 = mem64[r0 + sapphire.SN_SRC_REG]
							if t0 <s 0 then
								mem64[r0 + sapphire.SN_SRC_REG] = ri
							end
							sidx += 1
						end
						// Insert a 0-byte STMT_FILL section barrier so CFG cannot fall through across regions
						a0 = sapphire.STMT_FILL
						a1 = mem64[stack + frame.last_file]
						a2 = mem64[stack + frame.last_line]
						a3 = 0
						a4 = -1
						a5 = 64
						invoke core.add_stmt
						t0 = 0
						mem64[r0 + sapphire.SN_ARG1] = t0
						mem64[r0 + sapphire.SN_ARG2] = t0
						t0 = -1
						mem64[r0 + sapphire.SN_SRC_REG] = t0
					end
				end
				ri += 1
			end
			t0 = mem64[stack + frame.sv_act]
			mem64[state + sapphire.ST_ACT_REG] = t0
		end
		ret
	end

align 4
run_advise:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg1
		let ctx @ abi.s0, arr @ abi.s1, flen @ abi.s2, idx @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(adv_flags: u64, fname: u64, run_proven: u64, run_lint: u64, run_fmt: u64, pin_only: u64), align 16
			// Allocate AdviseCtx on arena and Finding[1024]
			a0 = AC_SIZE
			invoke sys.alloc
			ctx = r0
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[ctx + AC_ORIG_BIN] = t0
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			movi @a0, 1024 * FD_SIZE
			invoke sys.alloc
			mem64[ctx + AC_FINDINGS] = r0
			movi @t0, 1024
			mem64[ctx + AC_FIND_CAP] = t0

			invoke flatten_obj_stmts_for_advise

			// Compute mode flags: run_proven, run_lint, run_fmt, pin_only
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			mem64[stack + frame.adv_flags] = t0
			t1 = 0
			mem64[stack + frame.run_proven] = t1
			mem64[stack + frame.run_lint] = t1
			mem64[stack + frame.run_fmt] = t1
			mem64[stack + frame.pin_only] = t1

			t1 = t0
			t1 &= sapphire.ADVF_STRICT
			if t1 ~= 0 then
				// `sapphire check`: proven + contracts always; lint only if --lint (or --pin-safe -> pin_only); fmt only if --fmt
				t1 = 1
				mem64[stack + frame.run_proven] = t1
				t1 = t0
				t1 &= sapphire.ADVF_LINT
				if t1 ~= 0 then
					t1 = 1
					mem64[stack + frame.run_lint] = t1
				else
					t1 = t0
					t1 &= sapphire.ADVF_PIN_SAFE
					if t1 ~= 0 then
						t1 = 1
						mem64[stack + frame.run_lint] = t1
						mem64[stack + frame.pin_only] = t1
					end
				end
				t1 = t0
				t1 &= sapphire.ADVF_FMT
				if t1 ~= 0 then
					t1 = 1
					mem64[stack + frame.run_fmt] = t1
				end
			else
				// `sapphire advise`:
				// - neither --lint nor --fmt: proven + lint + fmt
				// - --fmt alone: only fmt
				// - --lint alone: only lint
				// - both --lint and --fmt: lint + fmt
				movi @u0, sapphire.ADVF_LINT | sapphire.ADVF_FMT
				t1 = t0
				t1 &= u0
				if t1 == 0 then
					t1 = 1
					mem64[stack + frame.run_proven] = t1
					mem64[stack + frame.run_lint] = t1
					mem64[stack + frame.run_fmt] = t1
				else
					t1 = t0
					t1 &= sapphire.ADVF_LINT
					if t1 ~= 0 then
						t1 = 1
						mem64[stack + frame.run_lint] = t1
					end
					t1 = t0
					t1 &= sapphire.ADVF_FMT
					if t1 ~= 0 then
						t1 = 1
						mem64[stack + frame.run_fmt] = t1
					end
				end
			end

			// Respect --no-lint and --no-fmt overrides
			t1 = t0
			t1 &= sapphire.ADVF_NO_LINT
			if t1 ~= 0 then
				t1 = 0
				mem64[stack + frame.run_lint] = t1
			end
			t1 = t0
			t1 &= sapphire.ADVF_NO_FMT
			if t1 ~= 0 then
				t1 = 0
				mem64[stack + frame.run_fmt] = t1
			end

			// 1-4. CFG, contracts, CPU features, alias clobbers, proven & intent rules
			t0 = mem64[stack + frame.run_proven]
			t1 = mem64[stack + frame.adv_flags]
			t1 &= sapphire.ADVF_CONTRACTS
			t0 |= t1
			if t0 ~= 0 then
				a0 = ctx
				invoke build_cfg

				a0 = ctx
				invoke advise_contracts.check_contracts
			end

			// When --only <sym> is active, restrict analysis to the targeted contract(s)
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			if t0 ~= 0 then
				t0 = mem64[ctx + AC_CT_PROVEN]
				t1 = mem64[ctx + AC_CT_VIOL]
				t0 += t1
				t1 = mem64[ctx + AC_CT_UNPROV]
				t0 += t1
				if t0 == 0 then
					a0 = ctx
					invoke push_only_no_match
				end
				goto .ra_after_sweeps
			end

			// Cross-target alias clobbers run under `check`, default `advise`, and `advise --lint` (not `--pin-safe` or `--fmt` alone)
			t0 = mem64[stack + frame.run_proven]
			if t0 == 0 then
				t1 = mem64[stack + frame.pin_only]
				if t1 == 0 then
					t0 = mem64[stack + frame.run_lint]
				end
			end
			if t0 ~= 0 then
				a0 = ctx
				invoke check_alias_clobber
			end

			t0 = mem64[stack + frame.run_proven]
			if t0 ~= 0 then
				a0 = ctx
				invoke check_region_features

				a0 = ctx
				invoke advise_rules.check_repeat_zero_test
				a0 = ctx
				invoke advise_rules.check_zero_branch
				a0 = ctx
				invoke advise_rules.check_branch_to_next
				a0 = ctx
				invoke advise_rules.check_redundant_move
				a0 = ctx
				invoke advise_rules.check_multiply_add
				a0 = ctx
				invoke advise_rules.check_address_arithmetic
				a0 = ctx
				invoke advise_rules.check_constant_materialization
				a0 = ctx
				invoke advise_rules.check_direct_match_dispatch
				a0 = ctx
				invoke advise_rules.check_x86_proven_rules
				a0 = ctx
				invoke advise_rules.check_proven_cleanup

				a0 = ctx
				invoke advise_rules.check_flag_source
				a0 = ctx
				invoke advise_rules.check_store_reload_pair
				a0 = ctx
				invoke advise_intent.check_paired_memory
				a0 = ctx
				invoke advise_intent.check_indexed_memory
				a0 = ctx
				invoke advise_intent.check_tail_call
				a0 = ctx
				invoke advise_intent.check_leaf_frame
				a0 = ctx
				invoke advise_intent.check_loop_backedge
				a0 = ctx
				invoke advise_intent.check_accumulator_chain
				a0 = ctx
				invoke advise_intent.check_vectorization
				a0 = ctx
				invoke advise_intent.check_fp_gpr_bounce
				a0 = ctx
				invoke advise_intent.check_stack_scratch_reload
				a0 = ctx
				invoke advise_intent.check_unfused_setcc_branch
				a0 = ctx
				invoke advise_intent.check_div_in_loop
				a0 = ctx
				invoke advise_intent.check_pow2_imul
				a0 = ctx
				invoke advise_intent.check_perf_antipatterns
				a0 = ctx
				invoke advise_intent.check_cold_arm_pressure
				a0 = ctx
				invoke advise_intent.check_hot_loop_tiny_callee
				a0 = ctx
				invoke advise_intent.check_large_stack_frame
			end

			// 4b1. Style & idiom linter (--lint / default advise / --pin-safe)
			t0 = mem64[stack + frame.run_lint]
			if t0 ~= 0 then
				a0 = ctx
				u0 = mem64[stack + frame.pin_only]
				invoke advise_lint.run_lint
			end

			// 4b2. Formatting check & composed actuation (edits -> optional format -> actuate ONCE)
			.ra_after_sweeps:
			a0 = ctx
			u0 = mem64[stack + frame.run_fmt]
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			if t0 ~= 0 then
				u0 = 0
			end
			invoke advise_fmt.check_and_format

			// 4c. Deterministic ordering by (file, line, rule_id)
			a0 = ctx
			invoke sort_findings

			// 5. Format findings into ST_OUT_BUF
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			movi @t1, sapphire.ADVF_JSON
			t0 &= t1
			if t0 ~= 0 then
				r0 = 0
				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				t0 &= sapphire.ADVF_STRICT
				if t0 ~= 0 then
					t0 = mem64[ctx + AC_CT_VIOL]
					t1 = mem64[ctx + AC_CT_UNPROV]
					t0 |= t1
					u0 = mem64[ctx + AC_FIND_LEN]
					t0 |= u0
					if t0 ~= 0 then
						r0 = 1
					end
				end
				mem64[stack + frame.adv_flags] = r0
				u0 := r0
				a0 = ctx
				invoke emit_json_report
				r0 = mem64[stack + frame.adv_flags]
				goto .ra_done
			end

			arr = mem64[ctx + AC_FINDINGS]
			flen = mem64[ctx + AC_FIND_LEN]
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			mem64[stack + frame.adv_flags] = t0
			idx = 0
			while idx <s flen do
				if idx ~= 0 then
					a0 = 10
					invoke sys.out_push_byte
				end
				cur = idx
				cur <<= 6
				cur += arr
				t0 = mem64[cur + FD_FILE]
				if t0 == 0 then
					addr.near @t0, d_s_in_def
				end
				mem64[stack + frame.fname] = t0
				a0 = t0
				invoke sys.out_cstr
				a0 = ':'
				invoke sys.out_push_byte
				a0 = mem64[cur + FD_LINE]
				invoke sys.out_dec
				addr.near @a0, d_s_c1_lb
				invoke sys.out_cstr
				a0 = mem64[cur + FD_RULE]
				invoke sys.out_cstr
				addr.near @a0, d_s_rb_nl
				invoke sys.out_cstr
				a0 = mem64[cur + FD_MSG]
				invoke sys.out_cstr
				a0 = 10
				invoke sys.out_push_byte

				t0 = mem64[stack + frame.adv_flags]
				t0 &= sapphire.ADVF_EXPLAIN
				if t0 ~= 0 then
					addr.near @a0, d_s_ex_span
					invoke sys.out_cstr
					a0 = mem64[stack + frame.fname]
					invoke sys.out_cstr
					a0 = ':'
					invoke sys.out_push_byte
					a0 = mem64[cur + FD_LINE]
					invoke sys.out_dec
					addr.near @a0, d_s_ex_c1nl
					invoke sys.out_cstr
					addr.near @a0, d_s_ex_act
					invoke sys.out_cstr
					a0 = mem64[cur + FD_ACT]
					invoke sys.out_cstr
					a0 = 10
					invoke sys.out_push_byte
					addr.near @a0, d_s_ex_can
					invoke sys.out_cstr
					a0 = mem64[cur + FD_CAN]
					invoke sys.out_cstr
					a0 = 10
					invoke sys.out_push_byte
					addr.near @a0, d_s_ex_evs
					invoke sys.out_cstr
					a0 = mem64[cur + FD_EVS]
					invoke sys.out_cstr
					a0 = 10
					invoke sys.out_push_byte
					addr.near @a0, d_s_ex_cs
					invoke sys.out_cstr
					a0 = mem64[cur + FD_CS]
					invoke sys.out_cstr
					a0 = 10
					invoke sys.out_push_byte
				end
				idx += 1
			end

			r0 = 0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_STRICT
			if t0 ~= 0 then
				addr.near @a0, d_s_sum_pre
				invoke sys.out_cstr
				a0 = mem64[ctx + AC_CT_PROVEN]
				invoke sys.out_dec
				addr.near @a0, d_s_sum_prov
				invoke sys.out_cstr
				a0 = mem64[ctx + AC_CT_VIOL]
				invoke sys.out_dec
				addr.near @a0, d_s_sum_viol
				invoke sys.out_cstr
				a0 = mem64[ctx + AC_CT_UNPROV]
				invoke sys.out_dec
				addr.near @a0, d_s_sum_unpr
				invoke sys.out_cstr
				a0 = mem64[ctx + AC_FIND_LEN]
				invoke sys.out_dec
				addr.near @a0, d_s_sum_find
				invoke sys.out_cstr
				t0 = mem64[ctx + AC_CT_VIOL]
				t1 = mem64[ctx + AC_CT_UNPROV]
				t0 |= t1
				u0 = mem64[ctx + AC_FIND_LEN]
				t0 |= u0
				if t0 ~= 0 then
					r0 = 1
				else
					r0 = 0
				end
			end
			.ra_done:
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_ADV_CTX_OUT] = ctx
			end
		end
		ret
	end

contract emit_json_report
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract push_only_no_match
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// push_only_no_match(arg0=AdviseCtx*) — records finding when --only matched zero contracts
push_only_no_match:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, fpath @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(fd: u8[64]), align 16
			ctx = a0
			fpath = 0
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if t0 ~= 0 then
				a0 = 0
				invoke core.mod_ptr
				fpath = mem64[r0 + sapphire.MOD_PATH]
			end
			addr.near @t0, d_r_only_nm
			mem64[stack + frame.fd + FD_RULE] = t0
			mem64[stack + frame.fd + FD_FILE] = fpath
			t0 = 1
			mem64[stack + frame.fd + FD_LINE] = t0
			addr.near @t0, d_s_only_nm_msg
			mem64[stack + frame.fd + FD_MSG] = t0
			addr.near @t0, d_s_only_nm_act
			mem64[stack + frame.fd + FD_ACT] = t0
			addr.near @t0, d_s_only_nm_can
			mem64[stack + frame.fd + FD_CAN] = t0
			addr.near @t0, d_s_only_nm_evs
			mem64[stack + frame.fd + FD_EVS] = t0
			addr.near @t0, d_s_only_nm_cs
			mem64[stack + frame.fd + FD_CS] = t0
			a0 = ctx
			addr_stack @a1, frame.fd
			invoke push_finding_rec
		end
		ret
	end

align 4
// emit_json_report(arg0=AdviseCtx*, arg1=rc) — emits structured JSON object into ST_OUT_BUF (no trailing newline)
emit_json_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, rc @ abi.s1, idx @ abi.s2, cnt @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			rc = a1
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			addr.near @a0, j_s_open_tgt
			invoke sys.out_cstr
			a0 = mem64[state + sapphire.ST_ABI_NAME]
			if a0 == 0 then
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					addr.near @a0, j_s_a64
				else
					addr.near @a0, j_s_x86
				end
			end
			invoke sys.out_json_cstr

			addr.near @a0, j_s_ok
			invoke sys.out_cstr
			if rc == 0 then
				addr.near @a0, j_s_true
			else
				addr.near @a0, j_s_false
			end
			invoke sys.out_cstr

			addr.near @a0, j_s_sum_p
			invoke sys.out_cstr
			a0 = mem64[ctx + AC_CT_PROVEN]
			invoke sys.out_dec
			addr.near @a0, j_s_sum_v
			invoke sys.out_cstr
			a0 = mem64[ctx + AC_CT_VIOL]
			invoke sys.out_dec
			addr.near @a0, j_s_sum_u
			invoke sys.out_cstr
			a0 = mem64[ctx + AC_CT_UNPROV]
			invoke sys.out_dec
			addr.near @a0, j_s_sum_f
			invoke sys.out_cstr
			a0 = mem64[ctx + AC_FIND_LEN]
			invoke sys.out_dec

			addr.near @a0, j_s_cts
			invoke sys.out_cstr
			cnt = mem64[ctx + AC_CT_LEN]
			idx = 0
			while idx <u cnt do
				if idx ~= 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				cur = idx
				cur <<= 7
				t0 = mem64[ctx + AC_CT_ITEMS]
				cur += t0
				addr.near @a0, j_s_ct_st
				invoke sys.out_cstr
				t0 = mem64[cur + CTI_STATUS]
				if t0 == 0 then
					addr.near @a0, j_s_st_prov
				elseif t0 == 1 then
					addr.near @a0, j_s_st_viol
				else
					addr.near @a0, j_s_st_unpr
				end
				invoke sys.out_cstr
				addr.near @a0, j_s_ct_mod
				invoke sys.out_cstr
				a0 = mem64[cur + CTI_MOD]
				invoke sys.out_json_cstr
				addr.near @a0, j_s_ct_sym
				invoke sys.out_cstr
				a0 = mem64[cur + CTI_SYM]
				invoke sys.out_json_cstr
				addr.near @a0, j_s_ct_file
				invoke sys.out_cstr
				a0 = mem64[cur + CTI_FILE]
				invoke sys.out_json_cstr
				addr.near @a0, j_s_ct_line
				invoke sys.out_cstr
				a0 = mem64[cur + CTI_LINE]
				invoke sys.out_dec
				addr.near @a0, j_s_ct_det
				invoke sys.out_cstr
				a0 = mem64[cur + CTI_DETAIL]
				invoke sys.out_json_cstr
				t0 = mem64[cur + CTI_HAS_STATS]
				if t0 ~= 0 then
					t1 = mem64[cur + CTI_ACT_CLOB]
					if t1 ~= 0 then
						addr.near @a0, j_s_ct_aclob
						invoke sys.out_cstr
						a0 = t1
						invoke sys.out_json_cstr
					end
					addr.near @a0, j_s_ct_speak
					invoke sys.out_cstr
					a0 = mem64[cur + CTI_PEAK_STACK]
					invoke sys.out_dec
					addr.near @a0, j_s_ct_snet
					invoke sys.out_cstr
					t0 = mem64[cur + CTI_STACK_NET]
					if t0 <s 0 then
						a0 = '-'
						invoke sys.out_push_byte
						t0 = mem64[cur + CTI_STACK_NET]
						a0 = 0
						a0 -= t0
					else
						a0 = t0
					end
					invoke sys.out_dec
				end
				t0 = mem64[cur + CTI_CAUSE_LINE]
				if t0 ~= 0 then
					t1 = mem64[cur + CTI_CAUSE_FILE]
					if t1 ~= 0 then
						addr.near @a0, j_s_ct_cfile
						invoke sys.out_cstr
						a0 = t1
						invoke sys.out_json_cstr
					end
					addr.near @a0, j_s_ct_cline
					invoke sys.out_cstr
					a0 = mem64[cur + CTI_CAUSE_LINE]
					invoke sys.out_dec
					t1 = mem64[cur + CTI_CAUSE_SYM]
					if t1 ~= 0 then
						addr.near @a0, j_s_ct_csym
						invoke sys.out_cstr
						a0 = t1
						invoke sys.out_json_cstr
					end
				end
				t0 = mem64[cur + CTI_REPAIR]
				if t0 ~= 0 then
					addr.near @a0, j_s_ct_rep
					invoke sys.out_cstr
					a0 = t0
					invoke sys.out_json_cstr
				end
				a0 = '}'
				invoke sys.out_push_byte
				idx += 1
			end

			addr.near @a0, j_s_finds
			invoke sys.out_cstr
			cnt = mem64[ctx + AC_FIND_LEN]
			idx = 0
			while idx <u cnt do
				if idx ~= 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				cur = idx
				cur <<= 6
				t0 = mem64[ctx + AC_FINDINGS]
				cur += t0
				addr.near @a0, j_s_fd_file
				invoke sys.out_cstr
				a0 = mem64[cur + FD_FILE]
				if a0 == 0 then
					addr.near @a0, d_s_in_def
				end
				invoke sys.out_json_cstr
				addr.near @a0, j_s_ct_line
				invoke sys.out_cstr
				a0 = mem64[cur + FD_LINE]
				invoke sys.out_dec
				addr.near @a0, j_s_fd_rule
				invoke sys.out_cstr
				a0 = mem64[cur + FD_RULE]
				invoke sys.out_json_cstr
				addr.near @a0, j_s_fd_msg
				invoke sys.out_cstr
				a0 = mem64[cur + FD_MSG]
				invoke sys.out_json_cstr

				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				t0 &= sapphire.ADVF_EXPLAIN
				if t0 ~= 0 then
					addr.near @a0, j_s_fd_act
					invoke sys.out_cstr
					a0 = mem64[cur + FD_ACT]
					invoke sys.out_json_cstr
					addr.near @a0, j_s_fd_can
					invoke sys.out_cstr
					a0 = mem64[cur + FD_CAN]
					invoke sys.out_json_cstr
					addr.near @a0, j_s_fd_evs
					invoke sys.out_cstr
					a0 = mem64[cur + FD_EVS]
					invoke sys.out_json_cstr
					addr.near @a0, j_s_fd_cs
					invoke sys.out_cstr
					a0 = mem64[cur + FD_CS]
					invoke sys.out_json_cstr
				end
				a0 = '}'
				invoke sys.out_push_byte
				idx += 1
			end
			addr.near @a0, j_s_close
			invoke sys.out_cstr
		end
		ret
	end

j_s_open_tgt: byte "{\"target\":", 0
j_s_x86:      byte "x86", 0
j_s_a64:      byte "aarch64", 0
j_s_ok:       byte ",\"ok\":", 0
j_s_true:     byte "true", 0
j_s_false:    byte "false", 0
j_s_sum_p:    byte ",\"summary\":{\"proven\":", 0
j_s_sum_v:    byte ",\"violated\":", 0
j_s_sum_u:    byte ",\"unproven\":", 0
j_s_sum_f:    byte ",\"findings\":", 0
j_s_cts:      byte "},\"contracts\":[", 0
j_s_ct_st:    byte "{\"status\":", 0
j_s_st_prov:  byte "\"proven\"", 0
j_s_st_viol:  byte "\"violated\"", 0
j_s_st_unpr:  byte "\"unproven\"", 0
j_s_ct_mod:   byte ",\"module\":", 0
j_s_ct_sym:   byte ",\"symbol\":", 0
j_s_ct_file:  byte ",\"file\":", 0
j_s_ct_line:  byte ",\"line\":", 0
j_s_ct_det:   byte ",\"detail\":", 0
j_s_ct_aclob: byte ",\"actual_clobbers\":", 0
j_s_ct_speak: byte ",\"peak_stack\":", 0
j_s_ct_snet:  byte ",\"stack_net\":", 0
j_s_ct_cfile: byte ",\"cause_file\":", 0
j_s_ct_cline: byte ",\"cause_line\":", 0
j_s_ct_csym:  byte ",\"cause_symbol\":", 0
j_s_ct_rep:   byte ",\"repair\":", 0
j_s_finds:    byte "],\"findings\":[", 0
j_s_fd_file:  byte "{\"file\":", 0
j_s_fd_rule:  byte ",\"rule\":", 0
j_s_fd_msg:   byte ",\"message\":", 0
j_s_fd_act:   byte ",\"actual\":", 0
j_s_fd_can:   byte ",\"candidate\":", 0
j_s_fd_evs:   byte ",\"evidence\":", 0
j_s_fd_cs:    byte ",\"cost_scope\":", 0
j_s_close:    byte "]}", 0

d_s_in_def:   byte "<input>", 0
d_s_c1_lb:    byte ":1 [", 0
d_s_rb_nl:    byte "]\n", 0
d_s_ex_span:  byte "  span: ", 0
d_s_ex_c1nl:  byte ":1\n", 0
d_s_ex_act:   byte "  actual: ", 0
d_s_ex_can:   byte "  candidate: ", 0
d_s_ex_evs:   byte "  evidence: ", 0
d_s_ex_cs:    byte "  cost scope: ", 0
d_s_sum_pre:  byte "# check summary: ", 0
d_s_sum_prov: byte " proven, ", 0
d_s_sum_viol: byte " violated, ", 0
d_s_sum_unpr: byte " unproven, ", 0
d_s_sum_find: byte " findings\n", 0
d_r_only_nm:     byte "only-no-match", 0
d_s_only_nm_msg: byte "No contract matched --only filter (check symbol name or add --check-unemitted).", 0
d_s_only_nm_act: byte "0 contracts matched --only filter", 0
d_s_only_nm_can: byte "pass an exact contract name or module.symbol name to --only", 0
d_s_only_nm_evs: byte "prevents silent false-pass when a --only filter has a typo or targets an unemitted region", 0
d_s_only_nm_cs:  byte "verification soundness", 0
