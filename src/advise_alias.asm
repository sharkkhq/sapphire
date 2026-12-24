// Track reads of portable aliases after physical x86 register writes. The
// frontend identifies @operands; the shared CFG supplies machine effects.
// One forward may-analysis covers both abi-div-clobber and abi-reg-clobber.
struct Flow
	incoming: u32
	generate: u32
	clear: u32
	reads: u32
	scope: u64
	saved: u64
end
assert Flow.SIZE == 32
REACHED = 1 << 16
DIV_RDX = 1 << 17
SYSV_READ = 1 << 18

contract _outputs
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end
contract _classify
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _report
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract check_aliases
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

align 4
_outputs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			a1 = mem64[a1 + advise.CF_BRTGT]
			if a1 ~= 0 then
				invoke advise.resolve_expr_to_label_sym
				if r0 >=s 0 then
					a0 := r0
					invoke core.sym_ptr
					t0 = r0
					a0 = mem64[t0 + sapphire.SM_MOD]
					a1 = mem64[t0 + sapphire.SM_NAME]
					invoke advise_contracts.find_contract_for_sym
					if r0 ~= 0 then
						r0 = mem64[r0 + sapphire.CT_OUT_MASK]
						goto .done
					end
				end
			end
			r0 = 0
		.done:
		end
		ret
	end

align 4
_classify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, rec @ abi.s1, item @ abi.s2, ins @ abi.s3, mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(first: u64, refs: u64, raw: u64, operand: u64, left: u64, roles: u64), align 16
			mem64[stack + frame.roles] = a3
			st = a0
			rec = a1
			item = a2
			t0:32 = mem32[st + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				goto .done
			end
			ins = mem64[st + sapphire.SN_ARG1]
			t0 = mem64[st + sapphire.SN_FLAGS]
			t1 = t0
			t1 >>= sapphire.SNF_ALIAS_FIRST_SHIFT
			mem64[stack + frame.first] = t1
			t0 >>= sapphire.SNF_ALIAS_REFS_SHIFT
			a3 = 0xffff
			t0 &= a3
			mem64[stack + frame.refs] = t0
			t0 = mem64[rec + advise.CF_META]
			t0 &= advise.CFM_CALL
			if t0 ~= 0 then
				invoke _outputs
				mask = r0
				goto .clear
			end
			mask = mem64[rec + advise.CF_WREGS]
			t0:32 = mem16[st + sapphire.SN_SUGAR]
			if t0 == 3 then
				// An @alias in the first operand may be a source, a pure
				// destination, or both. Use instruction effects for RMW.
				t0 = mem64[stack + frame.first]
				if t0 ~= 0 then
					a0 = mem64[ins + x86_enc.XI_MNEM]
					addr.near @a1, advise_contracts.d_cx_wo0_tbl
					invoke advise.str_in_tbl
					if r0 == 0 then
						t0 = mem64[stack + frame.refs]
						t1 = mem64[stack + frame.first]
						t0 |= t1
						mem64[stack + frame.refs] = t0
					end
				end
				t0 = mem64[stack + frame.first]
				t0 = ~t0
				t0 &= mask
				// The profile supplies the incoming argument locations. Scratch
				// and preserved registers have different liveness contracts.
				a3 = mem64[stack + frame.roles]
				t0 &= a3
				mem64[stack + frame.raw] = t0
				// A 64-bit self-copy is inert even when its operands use
				// different spellings. A 32-bit copy still clears high bits.
				a0 = mem64[ins + x86_enc.XI_MNEM]
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 ~= 0 then
					t0 = ins
					t0 += x86_enc.XI_OPS
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_REG then
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						if t1 == x86_enc.XR_GP64 then
							t1:32 = mem8[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
							if t1 == x86_enc.XOP_REG then
								a0:32 = mem8[t0 + x86_enc.XO_RNUM]
								a1:32 = mem8[t0 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
								if a0 == a1 then
									t0 = 0
									mem64[stack + frame.raw] = t0
								end
							end
						end
					end
				end
				// A one-operand multiply/divide writes both result registers
				// implicitly, even if the explicit *source* is @arg1 (RDX).
				t1 = mask
				t1 &= 4
				if t1 ~= 0 then
					a0 = mem64[ins + x86_enc.XI_MNEM]
					addr.near @a1, advise_lint.tbl_div_op
					invoke advise.str_in_tbl
					if r0 ~= 0 then
						goto .div
					end
					t0:32 = mem8[ins + x86_enc.XI_NOPS]
					if t0 == 1 then
						a0 = mem64[ins + x86_enc.XI_MNEM]
						addr.near @a1, advise_lint.kw_mul
						invoke sys.streq
						if r0 == 0 then
							a0 = mem64[ins + x86_enc.XI_MNEM]
							addr.near @a1, advise_lint.kw_imul
							invoke sys.streq
						end
						if r0 ~= 0 then
						.div:
							t0 = mem64[stack + frame.raw]
							// The implicit low result defines ret0.
							t0 &= ~1
							t0 |= 4
							t0 |= DIV_RDX
							mem64[stack + frame.raw] = t0
						end
					end
				end
				t0 = mem64[stack + frame.raw]
				mem32[item + Flow.generate] = t0:32
				t1 = mem64[ins + x86_enc.XI_NOPS]
				if t1 == 0 then
					goto .reads
				end
				// A memory exchange returns the old value in its register
				// operand. A raw RAX result is the low return value.
				if t0 == 1 then
					t1:32 = mem8[ins + x86_enc.XI_OPS + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_MEM then
						a0 = mem64[ins + x86_enc.XI_MNEM]
						addr.near @a1, advise.d_xm_xadd
						invoke sys.streq
						if r0 == 0 then
							a0 = mem64[ins + x86_enc.XI_MNEM]
							addr.near @a1, advise.d_xm_xchg
							invoke sys.streq
						end
						if r0 ~= 0 then
							t0 = 0
							mem32[item + Flow.generate] = t0:32
							goto .clear
						end
					end
				end
				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				t0 &= sapphire.ADVF_INTENT
				if t0 == 0 then
					goto .reads
				end
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 ~= sapphire.ABI_WIN64_X64 then
					goto .reads
				end
				t0 = mem64[st + sapphire.SN_FLAGS]
				t0 &= sapphire.SNF_ABI_GUARDED
				if t0 == 0 then
					t0:32 = mem8[ins + x86_enc.XI_NOPS]
					mem64[stack + frame.left] = t0
					t1 = ins
					t1 += x86_enc.XI_OPS
					mem64[stack + frame.operand] = t1
					while t0 ~= 0 do
						a0 = mem64[stack + frame.operand]
						invoke advise.x86_op_read_regs
						t0 = mem64[stack + frame.refs]
						t0 = ~t0
						t0 &= r0
						t1 = mem64[rec + advise.CF_RREGS]
						t0 &= t1
						t0 &= 192
						if t0 ~= 0 then
							movi @t0, SYSV_READ
							mem32[item + Flow.reads] = t0:32
							break
						end
						t1 = mem64[stack + frame.operand]
						t1 += x86_enc.XO_SIZE
						mem64[stack + frame.operand] = t1
						t0 = mem64[stack + frame.left]
						t0 -= 1
						mem64[stack + frame.left] = t0
					end
				end
			end
		.reads:
			t0 = mem64[rec + advise.CF_RREGS]
			t1 = mem64[stack + frame.refs]
			t1 &= t0
			a3 = mem32[item + Flow.reads]
			t1 |= a3
			mem32[item + Flow.reads] = t1:32
			t0 = ~t0
			mask &= t0
			t0 = mem32[item + Flow.generate]
			t0 &= DIV_RDX
			if t0 ~= 0 then
				mask |= 1
			end
			// Zero-operand instructions end at XI_OPS; only implicit effects apply.
			t0:32 = mem8[ins + x86_enc.XI_NOPS]
			if t0 == 0 then
				goto .clear
			end
			t0:32 = mem8[ins + x86_enc.XI_OPS + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t0 = smem8[ins + x86_enc.XI_OPS + x86_enc.XO_RCLS]
				if t0 == x86_enc.XR_GP32 then
					t0 = mem64[rec + advise.CF_WREGS]
					mask |= t0
				end
			end
			t0 = mem64[stack + frame.first]
			t1 = mem64[rec + advise.CF_WREGS]
			t0 &= t1
			mask |= t0
		.clear:
			t0 = 0xffff
			mask &= t0
			t0 = mask
			t0 &= 4
			if t0 ~= 0 then
				mask |= DIV_RDX
			end
			mem32[item + Flow.clear] = mask:32
		.done:
		end
		ret
	end

align 4
_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, st @ abi.s1, rule @ abi.s2, msg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			st = a1
			rule = a2
			msg = a3
			a0 = mem64[st + sapphire.SN_MOD]
			a1 = mem64[state + sapphire.ST_ADV_FLAGS]
			invoke advise_fix.should_touch_mod
			if r0 ~= 0 then
				a0 = rule
				a1 = mem64[st + sapphire.SN_FILE]
				a2 = mem64[st + sapphire.SN_LINE]
				invoke advise_lint.rule_active
				if r0 ~= 0 then
					a0 = ctx
					a1 = rule
					a2 = mem64[st + sapphire.SN_FILE]
					a3 = mem64[st + sapphire.SN_LINE]
					a4 = msg
					a5 = 0
					invoke advise_lint.emit_finding
				end
			end
		end
		ret
	end

align 4
check_aliases:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, total @ abi.s1, rec @ abi.s2, i @ abi.s3, item @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(items: u64, previous: u64, top: u64, changed: u64, last_file: u64, last_line: u64, last_bits: u64, source: u64, roles: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_X86 then
				goto .done
			end
			total = mem64[state + sapphire.ST_STMT_LEN]
			if total == 0 then
				goto .done
			end
			rec = mem64[ctx + advise.AC_CFG]
			if rec == 0 then
				invoke advise.build_cfg
				rec = mem64[ctx + advise.AC_CFG]
			end
			if rec == 0 then
				goto .done
			end
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_ROLES]
			t0 += r0
			i = 0
			a1 = 1 // RAX is the low return register for every x64 profile.
			while i <u 8 do
				t1 = mem8[t0 + i]
				if t1 <u 16 then
					t1 <<= 2
					addr.near @a0, advise.d_bit32_tbl
					t1 = mem32[a0 + t1]
					a1 |= t1
				end
				i += 1
			end
			mem64[stack + frame.roles] = a1
			a0 = total
			a0 <<= 5
			invoke sys.alloc
			mem64[stack + frame.items] = r0
			item = r0
			i = 0
			mem64[stack + frame.top] = i
			mem64[stack + frame.previous] = i
			while i <s total do
				a0 = i
				invoke core.stmt_ptr
				t0 = 0
				mem64[item] = t0
				mem64[item + 8] = t0
				mem64[item + Flow.saved] = t0
				mem64[item + Flow.scope] = t0
				t1 = mem64[r0 + sapphire.SN_FLAGS]
				t1 &= sapphire.SNF_RDX_SCOPE
				if t1 == 0 then
					mem64[stack + frame.previous] = t0
					goto .next
				end
				t0 = mem64[r0 + sapphire.SN_SCOPE]
				t0 += 2
				mem64[item + Flow.scope] = t0
				t1 = mem64[stack + frame.previous]
				if t0 ~= t1 then
					movi @t1, REACHED
					mem32[item + Flow.incoming] = t1:32
					t1 = 0
					mem64[stack + frame.top] = t1
				end
				mem64[stack + frame.previous] = t0
				mem64[stack + frame.source] = r0
				a0 := r0
				a1 = rec
				a2 = item
				a3 = mem64[stack + frame.roles]
				invoke _classify
				// Only match full-width register saves along a straight-line
				// path. Any join, call or other RSP write invalidates the chain.
				t0 = mem64[rec + advise.CF_INBR]
				t1 = mem64[rec + advise.CF_META]
				t1 &= advise.CFM_CALL | advise.CFM_UNCOND | advise.CFM_COND
				t0 |= t1
				if t0 ~= 0 then
					goto .forget
				end
				t0 = mem64[rec + advise.CF_WREGS]
				t0 &= 16
				if t0 == 0 then
					goto .next
				end
				t0 = mem64[stack + frame.source]
				t0 = mem64[t0 + sapphire.SN_ARG1]
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, advise.xm_push
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.top]
					mem64[item + Flow.saved] = t0
					mem64[stack + frame.top] = item
					goto .next
				end
				t0 = mem64[stack + frame.source]
				t0 = mem64[t0 + sapphire.SN_ARG1]
				a0 = mem64[t0 + x86_enc.XI_MNEM]
				addr.near @a1, advise.xm_pop
				invoke sys.streq
				if r0 == 0 then
					goto .forget
				end
				t0 = mem64[stack + frame.top]
				if t0 == 0 then
					goto .next
				end
				mem64[stack + frame.source] = t0
				t1 = mem64[t0 + Flow.saved]
				mem64[stack + frame.top] = t1
				t1 = 0
				mem64[t0 + Flow.saved] = t1
				a0 = t0
				a1 = mem64[stack + frame.items]
				a0 -= a1
				a0 >>= 5
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_ARG1]
				mem64[item + Flow.saved] = t0
				a0 = i
				invoke core.stmt_ptr
				t1 = mem64[r0 + sapphire.SN_ARG1]
				t0 = mem64[item + Flow.saved]
				a0 = 0
				mem64[item + Flow.saved] = a0
				a0:32 = mem8[t0 + x86_enc.XI_OPS + x86_enc.XO_KIND]
				if a0 ~= x86_enc.XOP_REG then
					goto .forget
				end
				a0 = smem8[t0 + x86_enc.XI_OPS + x86_enc.XO_RCLS]
				a1 = smem8[t1 + x86_enc.XI_OPS + x86_enc.XO_RCLS]
				if a0 ~= x86_enc.XR_GP64 then
					goto .forget
				end
				if a0 ~= a1 then
					goto .forget
				end
				a0:32 = mem8[t0 + x86_enc.XI_OPS + x86_enc.XO_RNUM]
				a1:32 = mem8[t1 + x86_enc.XI_OPS + x86_enc.XO_RNUM]
				if a0 == a1 then
					t1 = 0
					mem32[item + Flow.generate] = t1:32
					t0 = mem64[stack + frame.source]
					mem64[item + Flow.saved] = t0
				end
				goto .next
			.forget:
				t0 = 0
				mem64[stack + frame.top] = t0
			.next:
				item += Flow.SIZE
				rec += advise.CF_SIZE
				i += 1
			end

			// Propagate only reachable states. Join by union: a read is unsafe
			// if any incoming path still carries a raw definition.
		.loop:
			i = 0
			mem64[stack + frame.changed] = i
			item = mem64[stack + frame.items]
			rec = mem64[ctx + advise.AC_CFG]
			while i <s total do
				a2 = mem32[item + Flow.incoming]
				if a2 ~= 0 then
					t0 = mem32[item + Flow.clear]
					t0 = ~t0
					a2 &= t0
					t0 = mem32[item + Flow.generate]
					a2 |= t0
					t0 = mem64[item + Flow.saved]
					if t0 ~= 0 then
						t0 = mem32[t0 + Flow.incoming]
						t1 = mem32[item + Flow.clear]
						t0 &= t1
						a2 |= t0
					end
					a3 = 0
					while a3 <u 2 do
						t0 = mem64[rec + a3 * 8]
						if t0 <s 0 then
							if a3 ~= 0 then
								break
							end
							t1 = mem64[rec + advise.CF_META]
							t1 &= advise.CFM_CALL
							if t1 == 0 then
								break
							end
							t0 = i
							t0 += 1
						end
						if t0 <u total then
							t0 <<= 5
							t1 = mem64[stack + frame.items]
							t0 += t1
							a0 = mem64[t0 + Flow.scope]
							a1 = mem64[item + Flow.scope]
							if a0 == a1 then
								a0 = mem32[t0 + Flow.incoming]
								a1 = a0
								a1 |= a2
								if a0 ~= a1 then
									mem32[t0 + Flow.incoming] = a1:32
									t1 = 1
									mem64[stack + frame.changed] = t1
								end
							end
						end
						a3 += 1
					end
				end
				item += Flow.SIZE
				rec += advise.CF_SIZE
				i += 1
			end
			t0 = mem64[stack + frame.changed]
			if t0 ~= 0 then
				goto .loop
			end
			i = 0
			mem64[stack + frame.last_file] = i
			mem64[stack + frame.last_line] = i
			item = mem64[stack + frame.items]
			while i <s total do
				t0 = mem32[item + Flow.incoming]
				if t0 == 0 then
					goto .advance
				end
				t1 = mem32[item + Flow.reads]
				t0 |= SYSV_READ
				t0 &= t1
				if t0 == 0 then
					goto .advance
				end
				rec = t0
				a0 = i
				invoke core.stmt_ptr
				mem64[stack + frame.source] = r0
				t0 = mem64[r0 + sapphire.SN_FILE]
				t1 = mem64[stack + frame.last_file]
				if t0 == t1 then
					t0 = mem64[r0 + sapphire.SN_LINE]
					t1 = mem64[stack + frame.last_line]
					if t0 == t1 then
						t0 = mem64[stack + frame.last_bits]
						t0 = ~t0
						rec &= t0
					end
				end
				t0 = mem64[r0 + sapphire.SN_FILE]
				mem64[stack + frame.last_file] = t0
				t0 = mem64[r0 + sapphire.SN_LINE]
				mem64[stack + frame.last_line] = t0
				mem64[stack + frame.last_bits] = rec
				t0 = rec
				t0 &= SYSV_READ
				if t0 ~= 0 then
					rec ^= t0
					a0 = ctx
					a1 = mem64[stack + frame.source]
					addr.near @a2, advise_lint.r_abi_unguarded_sysv
					addr.near @a3, advise_lint.msg_abi_unguarded_sysv
					invoke _report
				end
				if rec ~= 0 then
					a0 = ctx
					a1 = mem64[stack + frame.source]
					addr.near @a2, advise_lint.r_abi_reg_clob
					addr.near @a3, advise_lint.msg_abi_reg_clob
					t0 = rec
					t0 &= 4
					if t0 ~= 0 then
						addr.near @a3, advise_lint.msg_abi_reg_rdx
						t0 = mem32[item + Flow.incoming]
						t0 &= DIV_RDX
						if t0 ~= 0 then
							addr.near @a2, advise_lint.r_abi_div_clob
							addr.near @a3, advise_lint.msg_abi_div_clob
						end
					elseif rec == 2 then
						addr.near @a3, advise_lint.msg_abi_reg_rcx
					elseif rec == 1 then
						addr.near @a3, advise_lint.msg_abi_reg_rax
					end
					invoke _report
				end
			.advance:
				item += Flow.SIZE
				i += 1
			end
		.done:
		end
		ret
	end
