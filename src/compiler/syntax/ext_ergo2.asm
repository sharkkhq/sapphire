// Portable Assembly Ergonomics Part 2:
//   - Typed struct-field loads/stores: `d = field[base + Struct.member]` / `field[base + Struct.member] = v`
//   - Checked call-site argument binding: `invoke target(a, b, ...)` / `tail_invoke target(a, b, ...)`
//   - Portable 128-bit vector sugar: `vload128`, `vstore128`, `vsplat8`, `vsplat32`,
//     `vadd32`, `vsub32`, `vand128`, `vor128`, `vxor128`, `vcmpeq8`, `d = vmovemask8(vs)`
// Included by src/ext.asm as `ext_ergo2`.

contract _parse_field_ref
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_field_load
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_field_store
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _find_target_contract
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_invoke_args
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _resolve_vreg
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_a64_v3
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_a64_v2_imm
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_x86_xmm2
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_x86_xmm_mem
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_vec_stmt
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_vmovemask_rhs
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// =========================================================================
// 1. Typed Struct-Field Loads & Stores: `field[base + Struct.member]`
// =========================================================================

// _parse_field_ref(a0=ctx, a1=ExtMemArgs*, a2=line) -> r0 = 1 ok, 0 err
// Parses `[base + Struct.member]` or `[base + mod.Struct.member]` (current token is `field`).
// Fills EMA_CTX, EMA_BASE, EMA_IDX_REG=-1, EMA_WIDTH, EMA_SCALE_SIGN=(signed<<8)|1, EMA_OFF_EXPR, EMA_LINE.
align 4
_parse_field_ref:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, ma @ abi.s1, line @ abi.s2, mod_i @ abi.s3, sym @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(base_r: u64, p1: u64, p2: u64, p3: u64, meta: u64), align 16
			ctx = a0
			ma = a1
			line = a2
			// Advance past `field`
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LBRACKET then
				goto .pfr_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			// Parse base register
			a0 = ctx
			a1 = line
			invoke ext_ergo._resolve_gp
			if r0 <s 0 then
				goto .pfr_err
			end
			mem64[stack + frame.base_r] = r0

			// Expect `+`
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_PLUS then
				goto .pfr_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			// Parse `Struct.member` or `mod.Struct.member`
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.p1] = t0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_DOT then
				goto .pfr_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.p2] = t0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			// Check for optional third segment (`.member` when first was `mod`)
			mod_i = mem64[ctx + ext.EC_MOD]
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_DOT then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .pfr_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pfr_err
				end
				t0 = mem64[r0 + sapphire.TK_TEXT]
				mem64[stack + frame.p3] = t0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				// Resolve module alias p1
				a0 = mod_i
				a1 = mem64[stack + frame.p1]
				invoke core.find_mod_in_scope
				if r0 <s 0 then
					goto .pfr_err_sym
				end
				mod_i = r0
				a0 = mem64[stack + frame.p2]
				a1 = mem64[stack + frame.p3]
				invoke sys.str_join_dot
			else
				a0 = mem64[stack + frame.p1]
				a1 = mem64[stack + frame.p2]
				invoke sys.str_join_dot
			end
			a1 := r0
			a0 = mod_i
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				goto .pfr_err_sym
			end
			a0 := r0
			invoke core.sym_ptr
			sym = r0
			t0 = mem64[sym + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_CONST then
				goto .pfr_err_sym
			end
			t0 = mem64[sym + sapphire.SM_SYM_SIZE]
			if t0 == 0 then
				goto .pfr_err_sym
			end
			mem64[stack + frame.meta] = t0

			// Expect `]`
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfr_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RBRACKET then
				goto .pfr_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			// Populate ExtMemArgs
			mem64[ma + ext.EMA_CTX] = ctx
			t0 = mem64[stack + frame.meta]
			t1 = t0
			t1 &= 0xff
			mem64[ma + ext.EMA_WIDTH] = t1
			t0 &= 0x100
			t0 |= 1
			mem64[ma + ext.EMA_SCALE_SIGN] = t0
			t0 = mem64[stack + frame.base_r]
			mem64[ma + ext.EMA_BASE] = t0
			t0 = -1
			mem64[ma + ext.EMA_IDX_REG] = t0
			t0 = mem64[sym + sapphire.SM_ADDR]
			mem64[ma + ext.EMA_OFF_EXPR] = t0
			mem64[ma + ext.EMA_LINE] = line
			r0 = 1
			goto .pfr_ret

			.pfr_err_sym:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_field_sym
			invoke ext_helpers.err
			r0 = 0
			goto .pfr_ret

			.pfr_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_field
			invoke ext_helpers.err
			r0 = 0
			.pfr_ret:
		end
		ret
	end

// parse_field_load(a0=ctx, a1=dname, a2=dreg, a3=line)
align 4
parse_field_load:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dname @ abi.s1, dreg @ abi.s2, line @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ma: ext.ExtMemArgs), align 16
			ctx = a0
			dname = a1
			dreg = a2
			line = a3
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, _m_bad_field
				invoke ext_helpers.err
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .pfl_ret
			end
			a0 = ctx
			addr_stack @a1, frame.ma
			a2 = line
			invoke _parse_field_ref
			if r0 == 0 then
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .pfl_ret
			end
			a0 = ctx
			invoke ext_helpers.expect_eol
			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_REG] = dreg
			invoke ext_emit.emit_load
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			.pfl_ret:
		end
		ret
	end

// parse_field_store(a0=ctx, a1=line)
align 4
parse_field_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ma: ext.ExtMemArgs), align 16
			ctx = a0
			line = a1
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .pfs_err
			end
			a0 = ctx
			addr_stack @a1, frame.ma
			a2 = line
			invoke _parse_field_ref
			if r0 == 0 then
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .pfs_ret
			end
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pfs_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_EQ then
				goto .pfs_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke ext_ergo._resolve_gp
			if r0 <s 0 then
				goto .pfs_err
			end
			mem64[stack + frame.ma + ext.EMA_REG] = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			addr_stack @a0, frame.ma
			invoke ext_emit.emit_store
			goto .pfs_ret

			.pfs_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_field
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.pfs_ret:
		end
		ret
	end

// =========================================================================
// 2. Checked Call-Site Argument Binding: `invoke target(a, b, ...)`
// =========================================================================

// _find_target_contract(a0=mod_idx, a1=sym_name) -> r0 = ContractDecl* or 0
align 4
_find_target_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mod_i @ abi.s0, sname @ abi.s1, arr @ abi.s2, idx @ abi.s3, len @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			mod_i = a0
			sname = a1
			arr = mem64[state + sapphire.ST_CONTRACTS]
			len = mem64[state + sapphire.ST_CONTRACT_LEN]
			idx = 0
			while idx <u len do
				t0 = idx
				t1 = sapphire.CT_SIZE
				t0 *= t1
				t0 += arr
				t1 = mem64[t0 + sapphire.CT_MOD]
				if t1 == mod_i then
					a0 = mem64[t0 + sapphire.CT_NAME]
					a1 = sname
					invoke sys.streq
					if r0 ~= 0 then
						r0 = idx
						t1 = sapphire.CT_SIZE
						r0 *= t1
						r0 += arr
						goto .ftc_ret
					end
				end
				idx += 1
			end
			r0 = 0
			.ftc_ret:
		end
		ret
	end

// parse_invoke_args(a0=ctx, a1=tgt_expr, a2=is_tail, a3=line) -> r0 = 1 ok, 0 err
// Current token is `(`. Parses `(arg0, ...)`, validates ABI limit & contract arity,
// emits cycle-safe register moves + immediate loads into abi.arg0..N-1.
// Caller then emits the call/bl or jmp/b instruction.
align 4
parse_invoke_args:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, tgt @ abi.s1, line @ abi.s2, argc @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_tail: u64, max_args: u64, kind: u64[8], val: u64[8], done: u64[8], dst: u64[8], phys_t0: u64, phys_t1: u64, neg: u64, progress: u64, j: u64), align 16
			ctx = a0
			tgt = a1
			mem64[stack + frame.is_tail] = a2
			line = a3
			argc = 0

			// Advance past `(`
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			// Query active ABI profile for max GP args and physical arg/temp registers
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_INT_ARGS]
			if t0 >u 8 then
				t0 = 8
			end
			mem64[stack + frame.max_args] = t0
			// Fill dst[0..max_args-1] with physical arg reg numbers
			idx = 0
			while idx <u 8 do
				a0 = idx
				addr.near @a1, _arg_role_tbl
				t0 = idx
				t0 <<= 3
				t1 = mem64[a1 + t0]
				a0 = a1
				a0 += t1
				invoke core_abi.abi_resolve_role
				if r0 == 1 then
					t0 = idx
					t0 <<= 3
					addr_stack @t1, frame.dst
					mem64[t1 + t0] = a1
				end
				idx += 1
			end
			addr.near @a0, _role_t0
			invoke core_abi.abi_resolve_role
			mem64[stack + frame.phys_t0] = a1
			addr.near @a0, _role_t1
			invoke core_abi.abi_resolve_role
			mem64[stack + frame.phys_t1] = a1

			// Check for empty `()`
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pia_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_RPAREN then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .pia_check
			end

			.pia_arg_lp:
			if argc >=u 8 then
				goto .pia_err_abi
			end
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pia_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_MINUS then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .pia_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_INT then
					goto .pia_err
				end
				t1 = mem64[r0 + sapphire.TK_LO]
				t0 = 0
				t0 -= t1
				t1 = argc
				t1 <<= 3
				addr_stack @a0, frame.kind
				if t0 == 0 then
					a1 = 2
				else
					a1 = 3
				end
				mem64[a0 + t1] = a1
				addr_stack @a0, frame.val
				mem64[a0 + t1] = t0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
			elseif t0 == sapphire.TOK_INT then
				t0 = mem64[r0 + sapphire.TK_LO]
				t1 = argc
				t1 <<= 3
				addr_stack @a0, frame.kind
				a1 = 2
				mem64[a0 + t1] = a1
				addr_stack @a0, frame.val
				mem64[a0 + t1] = t0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
			else
				a0 = ctx
				a1 = line
				invoke ext_ergo._resolve_gp
				if r0 <s 0 then
					goto .pia_err
				end
				t0 = r0
				t1 = argc
				t1 <<= 3
				addr_stack @a0, frame.kind
				a1 = 1
				mem64[a0 + t1] = a1
				addr_stack @a0, frame.val
				mem64[a0 + t1] = t0
			end
			t1 = argc
			t1 <<= 3
			addr_stack @a0, frame.done
			t0 = 0
			mem64[a0 + t1] = t0
			argc += 1

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pia_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_COMMA then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .pia_arg_lp
			end
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pia_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			.pia_check:
			// 1. ABI GP argument limit check
			t0 = mem64[stack + frame.max_args]
			if argc >u t0 then
				goto .pia_err_abi
			end

			// 2. Contract arity check (if target is EXPR_SYM or EXPR_QUAL with a declared contract)
			t0:32 = mem32[tgt + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_SYM then
				a0 = mem64[ctx + ext.EC_MOD]
				a1 = mem64[tgt + sapphire.EX_B]
				invoke _find_target_contract
			elseif t0 == sapphire.EXPR_QUAL then
				a0 = mem64[ctx + ext.EC_MOD]
				a1 = mem64[tgt + sapphire.EX_A]
				invoke core.find_mod_in_scope
				if r0 >=s 0 then
					a0 := r0
					a1 = mem64[tgt + sapphire.EX_B]
					invoke _find_target_contract
				else
					r0 = 0
				end
			else
				r0 = 0
			end
			if r0 ~= 0 then
				// Verify exact GP argument register mask matches dst[0..argc-1]
				t0 = mem64[r0 + sapphire.CT_IN_MASK]
				mem64[stack + frame.neg] = t0
				t1 = 0
				a3 = 0
				idx = 0
				a4 = mem64[stack + frame.max_args]
				while idx <u a4 do
					a0 = idx
					a0 <<= 3
					addr_stack @a1, frame.dst
					a2 = mem64[a1 + a0]
					a0 = 1
					a0 <<= a2
					t1 |= a0
					if idx <u argc then
						a3 |= a0
					end
					idx += 1
				end
				t0 = mem64[stack + frame.neg]
				t0 &= t1
				if t0 ~= a3 then
					a0 = ctx
					a1 = line
					addr.near @a2, _m_inv_arity
					invoke ext_helpers.err
					r0 = 0
					goto .pia_ret
				end
			end

			// 3. Parallel-move scheduling for register arguments (kind == 1)
			// Mark already-in-place moves (val[i] == dst[i]) and immediate args (kind == 2) as done
			idx = 0
			while idx <u argc do
				t0 = idx
				t0 <<= 3
				addr_stack @a0, frame.kind
				t1 = mem64[a0 + t0]
				if t1 >=u 2 then
					addr_stack @a0, frame.done
					a1 = 1
					mem64[a0 + t0] = a1
				else
					addr_stack @a0, frame.val
					a1 = mem64[a0 + t0]
					addr_stack @a0, frame.dst
					a2 = mem64[a0 + t0]
					if a1 == a2 then
						addr_stack @a0, frame.done
						a1 = 1
						mem64[a0 + t0] = a1
					end
				end
				idx += 1
			end

			.pia_sched:
			t0 = 0
			mem64[stack + frame.progress] = t0
			idx = 0
			while idx <u argc do
				t0 = idx
				t0 <<= 3
				addr_stack @a0, frame.done
				t1 = mem64[a0 + t0]
				if t1 == 0 then
					// Check if dst[idx] is needed as val[j] of any other pending j
					addr_stack @a0, frame.dst
					a2 = mem64[a0 + t0]
					t1 = 0
					mem64[stack + frame.j] = t1
					a3 = 0
					while t1 <u argc do
						if t1 ~= idx then
							a4 = t1
							a4 <<= 3
							addr_stack @a0, frame.done
							a1 = mem64[a0 + a4]
							if a1 == 0 then
								addr_stack @a0, frame.val
								a1 = mem64[a0 + a4]
								if a1 == a2 then
									a3 = 1
								end
							end
						end
						t1 += 1
					end
					if a3 == 0 then
						// Safe to emit dst[idx] = val[idx]
						t0 = idx
						t0 <<= 3
						addr_stack @a0, frame.dst
						a1 = mem64[a0 + t0]
						addr_stack @a0, frame.val
						a2 = mem64[a0 + t0]
						a0 = ctx
						a3 = line
						invoke ext_emit.emit_copy
						t0 = idx
						t0 <<= 3
						addr_stack @a0, frame.done
						t1 = 1
						mem64[a0 + t0] = t1
						mem64[stack + frame.progress] = t1
					end
				end
				idx += 1
			end
			t0 = mem64[stack + frame.progress]
			if t0 ~= 0 then
				goto .pia_sched
			end

			// Check if any register moves remain (a cycle!)
			idx = 0
			while idx <u argc do
				t0 = idx
				t0 <<= 3
				addr_stack @a0, frame.done
				t1 = mem64[a0 + t0]
				if t1 == 0 then
					// Try breaking cycle with phys_t0, else phys_t1
					a2 = mem64[stack + frame.phys_t0]
					t1 = 0
					a3 = 0
					while t1 <u argc do
						a4 = t1
						a4 <<= 3
						addr_stack @a0, frame.done
						a1 = mem64[a0 + a4]
						if a1 == 0 then
							addr_stack @a0, frame.val
							a1 = mem64[a0 + a4]
							if a1 == a2 then
								a3 = 1
							end
						end
						t1 += 1
					end
					if a3 ~= 0 then
						a2 = mem64[stack + frame.phys_t1]
						t1 = 0
						a3 = 0
						while t1 <u argc do
							a4 = t1
							a4 <<= 3
							addr_stack @a0, frame.done
							a1 = mem64[a0 + a4]
							if a1 == 0 then
								addr_stack @a0, frame.val
								a1 = mem64[a0 + a4]
								if a1 == a2 then
									a3 = 1
								end
							end
							t1 += 1
						end
						if a3 ~= 0 then
							a0 = ctx
							a1 = line
							addr.near @a2, _m_inv_cycle
							invoke ext_helpers.err
							r0 = 0
							goto .pia_ret
						end
					end
					// Break cycle: mov tmp, val[idx] ; val[idx] = tmp ; re-run scheduler!
					mem64[stack + frame.neg] = a2
					t0 = idx
					t0 <<= 3
					addr_stack @a0, frame.val
					a3 = mem64[a0 + t0]
					a0 = ctx
					a1 = a2
					a2 = a3
					a3 = line
					invoke ext_emit.emit_copy
					t0 = idx
					t0 <<= 3
					addr_stack @a0, frame.val
					t1 = mem64[stack + frame.neg]
					mem64[a0 + t0] = t1
					goto .pia_sched
				end
				idx += 1
			end

			// 4. Emit immediate loads (kind == 2 positive, kind == 3 negative)
			idx = 0
			while idx <u argc do
				t0 = idx
				t0 <<= 3
				addr_stack @a0, frame.kind
				t1 = mem64[a0 + t0]
				if t1 >=u 2 then
					if t1 == 3 then
						a1 = -1
					else
						a1 = 0
					end
					addr_stack @a0, frame.val
					a0 = mem64[a0 + t0]
					a2 = line
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					a2 := r0
					t0 = idx
					t0 <<= 3
					addr_stack @a0, frame.dst
					a1 = mem64[a0 + t0]
					a0 = ctx
					a3 = line
					invoke ext_emit.emit_mov_imm
				end
				idx += 1
			end

			r0 = 1
			goto .pia_ret

			.pia_err_abi:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_inv_abi
			invoke ext_helpers.err
			r0 = 0
			goto .pia_ret

			.pia_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_inv_args
			invoke ext_helpers.err
			r0 = 0
			.pia_ret:
		end
		ret
	end

// =========================================================================
// 3. Portable 128-bit Vector Sugar (vr0..vr7 / abi.farg0..abi.farg7)
// =========================================================================

// _resolve_vreg(a0=ctx, a1=line) -> r0 = 0..7 or -1 (advances past vrN or abi.fargN)
align 4
_resolve_vreg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, txt @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx = a0
			line = a1
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .rv_fail
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .rv_fail
			end
			txt = mem64[r0 + sapphire.TK_TEXT]
			// Accept `vr0`..`vr7`
			t0 = mem8[txt]
			if t0 == 'v' then
				t0 = mem8[txt + 1]
				if t0 == 'r' then
					t0 = mem8[txt + 2]
					t0 -= '0'
					if t0 <=u 7 then
						t1 = mem8[txt + 3]
						if t1 == 0 then
							a0 = ctx
							a1 = 1
							invoke ext_helpers.adv
							r0 = mem8[txt + 2]
							r0 -= '0'
							goto .rv_ret
						end
					end
				end
			end
			// Accept `abi.farg0`..`abi.farg7`
			a0 = txt
			addr.near @a1, _kw_abi
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.peek_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_DOT then
						a0 = ctx
						a1 = 2
						invoke ext_helpers.peek_tok
						if r0 ~= 0 then
							t0 = mem64[r0 + sapphire.TK_KIND]
							if t0 == sapphire.TOK_IDENT then
								txt = mem64[r0 + sapphire.TK_TEXT]
								a0 = txt
								invoke core_abi.abi_resolve_role
								if r0 == 2 then
									if a1 <=u 7 then
										line = a1
										a0 = ctx
										a1 = 3
										invoke ext_helpers.adv
										r0 = line
										goto .rv_ret
									end
								end
							end
						end
					end
				end
			end
			.rv_fail:
			r0 = -1
			.rv_ret:
		end
		ret
	end

// _emit_a64_v3(a0=ctx, a1=mnem, a2=arr, a3=(vd<<16)|(va<<8)|vb, a4=line, a5=unused)
align 4
_emit_a64_v3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, arr @ abi.s1, packed @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			arr = a2
			packed = a3
			line = a4
			a2 = 3
			a3 = line
			invoke ext_emit.alloc_a64
			insn = r0
			// op0 = vd
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = a64_enc.RCLS_V
			a2 = packed
			a2 >>= 16
			a2 &= 0xff
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS
			mem16[a0 + a64_enc.AO_C] = arr:32
			// op1 = va
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = a64_enc.RCLS_V
			a2 = packed
			a2 >>= 8
			a2 &= 0xff
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			mem16[a0 + a64_enc.AO_C] = arr:32
			// op2 = vb
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
			a1 = a64_enc.RCLS_V
			a2 = packed
			a2 &= 0xff
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
			mem16[a0 + a64_enc.AO_C] = arr:32
			a0 = ctx
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_a64_v2_imm(a0=ctx, a1=mnem, a2=arr, a3=(vd<<8)|vs, a4=imm, a5=line)
align 4
_emit_a64_v2_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let ctx @ abi.s0, arr @ abi.s1, packed @ abi.s2, imm @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64), align 16
			ctx = a0
			arr = a2
			packed = a3
			imm = a4
			mem64[stack + frame.line] = a5
			a2 = 3
			a3 = a5
			invoke ext_emit.alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = a64_enc.RCLS_V
			a2 = packed
			a2 >>= 8
			a2 &= 0xff
			a3 = mem64[stack + frame.line]
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS
			mem16[a0 + a64_enc.AO_C] = arr:32
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = a64_enc.RCLS_V
			a2 = packed
			a2 &= 0xff
			a3 = mem64[stack + frame.line]
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			mem16[a0 + a64_enc.AO_C] = arr:32
			a0 = imm
			a1 = 0
			a2 = mem64[stack + frame.line]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_int
			a1 := r0
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
			a2 = mem64[stack + frame.line]
			invoke ext_emit.aop_imm
			a0 = ctx
			a1 = insn
			a2 = mem64[stack + frame.line]
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_x86_xmm2(a0=ctx, a1=mnem, a2=xd, a3=xs, a4=line)
align 4
_emit_x86_xmm2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		a2 += ext.EXT_X86_XR_XMM << 8
		a3 += ext.EXT_X86_XR_XMM << 8
		tail_invoke ext_emit._emit_x86_2r
	end

// _emit_x86_xmm_mem(a0=ctx, a1=mnem, a2=xmm_reg, a3=base_gp, a4=is_store(0=load,1=store), a5=line)
align 4
_emit_x86_xmm_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, xreg @ abi.s1, base @ abi.s2, is_st @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, ma: ext.ExtMemArgs), align 16
			ctx = a0
			xreg = a2
			base = a3
			is_st = a4
			mem64[stack + frame.line] = a5
			a2 = 2
			a3 = a5
			invoke ext_emit.alloc_x86
			insn = r0
			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_CTX] = ctx
			t0 = 16
			mem64[a0 + ext.EMA_WIDTH] = t0
			t0 = 1
			mem64[a0 + ext.EMA_SCALE_SIGN] = t0
			mem64[a0 + ext.EMA_BASE] = base
			t0 = -1
			mem64[a0 + ext.EMA_IDX_REG] = t0
			t0 = 0
			mem64[a0 + ext.EMA_OFF_EXPR] = t0
			t0 = mem64[stack + frame.line]
			mem64[a0 + ext.EMA_LINE] = t0
			if is_st == 0 then
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = ext.EXT_X86_XR_XMM
				a2 = xreg
				a3 = mem64[stack + frame.line]
				invoke ext_emit.xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				addr_stack @a1, frame.ma
				invoke ext_emit.xop_mem
			else
				a0 = insn
				a0 += x86_enc.XI_OPS
				addr_stack @a1, frame.ma
				invoke ext_emit.xop_mem
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = ext.EXT_X86_XR_XMM
				a2 = xreg
				a3 = mem64[stack + frame.line]
				invoke ext_emit.xop_reg
			end
			a0 = ctx
			a1 = insn
			a2 = mem64[stack + frame.line]
			invoke ext_emit.emit_stmt
		end
		ret
	end

// parse_vec_stmt(a0=ctx, a1=kw, a2=line) -> r0 = 1 handled, 0 not a vec stmt
// Handles:
//   vload128(vd, ptr) | vstore128(ptr, vs) | vsplat8(vd, gp) | vsplat32(vd, gp)
//   vadd32(vd, va, vb) | vsub32(vd, va, vb) | vand128(vd, va, vb) | vor128(vd, va, vb)
//   vxor128(vd, va, vb) | vcmpeq8(vd, va, vb)
align 4
parse_vec_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, kw @ abi.s1, line @ abi.s2, kind @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vd: u64, va: u64, vb: u64, gp: u64), align 16
			ctx = a0
			kw = a1
			line = a2
			// Fast first-char reject
			t0 = mem8[kw]
			if t0 ~= 'v' then
				r0 = 0
				goto .pvs_ret
			end
			// Match kind: 1=vload128, 2=vstore128, 3=vsplat8, 4=vsplat32,
			// 5=vadd32, 6=vsub32, 7=vand128, 8=vor128, 9=vxor128, 10=vcmpeq8
			kind = 0
			a0 = kw
			addr.near @a1, _kw_vload128
			invoke sys.streq
			if r0 ~= 0 then
				kind = 1
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vstore128
			invoke sys.streq
			if r0 ~= 0 then
				kind = 2
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vsplat8
			invoke sys.streq
			if r0 ~= 0 then
				kind = 3
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vsplat32
			invoke sys.streq
			if r0 ~= 0 then
				kind = 4
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vadd32
			invoke sys.streq
			if r0 ~= 0 then
				kind = 5
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vsub32
			invoke sys.streq
			if r0 ~= 0 then
				kind = 6
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vand128
			invoke sys.streq
			if r0 ~= 0 then
				kind = 7
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vor128
			invoke sys.streq
			if r0 ~= 0 then
				kind = 8
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vxor128
			invoke sys.streq
			if r0 ~= 0 then
				kind = 9
				goto .pvs_match
			end
			a0 = kw
			addr.near @a1, _kw_vcmpeq8
			invoke sys.streq
			if r0 ~= 0 then
				kind = 10
				goto .pvs_match
			end
			r0 = 0
			goto .pvs_ret

			.pvs_match:
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .pvs_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .pvs_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LPAREN then
				goto .pvs_err
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			if kind == 2 then
				// vstore128(ptr, vs)
				a0 = ctx
				a1 = line
				invoke ext_ergo._resolve_gp
				if r0 <s 0 then
					goto .pvs_err
				end
				mem64[stack + frame.gp] = r0
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .pvs_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pvs_err
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				a1 = line
				invoke _resolve_vreg
				if r0 <s 0 then
					goto .pvs_err
				end
				mem64[stack + frame.vd] = r0
			elseif kind <=u 4 then
				// vload128(vd, ptr) | vsplat8(vd, gp) | vsplat32(vd, gp)
				a0 = ctx
				a1 = line
				invoke _resolve_vreg
				if r0 <s 0 then
					goto .pvs_err
				end
				mem64[stack + frame.vd] = r0
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .pvs_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pvs_err
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				a1 = line
				invoke ext_ergo._resolve_gp
				if r0 <s 0 then
					goto .pvs_err
				end
				mem64[stack + frame.gp] = r0
			else
				// 3-vreg op: op(vd, va, vb)
				a0 = ctx
				a1 = line
				invoke _resolve_vreg
				if r0 <s 0 then
					goto .pvs_err
				end
				mem64[stack + frame.vd] = r0
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .pvs_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pvs_err
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				a1 = line
				invoke _resolve_vreg
				if r0 <s 0 then
					goto .pvs_err
				end
				mem64[stack + frame.va] = r0
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .pvs_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pvs_err
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				a1 = line
				invoke _resolve_vreg
				if r0 <s 0 then
					goto .pvs_err
				end
				mem64[stack + frame.vb] = r0
			end

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pvs_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pvs_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			// ---- Emit ----
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				if kind == 1 then
					// ldr q<vd>, [x<gp>]
					a0 = ctx
					addr.near @a1, ext.ext_mn_ldr
					a2 = a64_enc.RCLS_Q << 8
					t0 = mem64[stack + frame.vd]
					a2 |= t0
					a3 = mem64[stack + frame.gp]
					a4 = line
					invoke ext_ergo._emit_a64_mem
				elseif kind == 2 then
					// str q<vd>, [x<gp>]
					a0 = ctx
					addr.near @a1, ext.ext_mn_str
					a2 = a64_enc.RCLS_Q << 8
					t0 = mem64[stack + frame.vd]
					a2 |= t0
					a3 = mem64[stack + frame.gp]
					a4 = line
					invoke ext_ergo._emit_a64_mem
				elseif kind <=u 4 then
					// dup v<vd>.16b|4s, w<gp>
					a0 = ctx
					addr.near @a1, _mn_dup
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					insn = r0
					a0 = insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_V
					a2 = mem64[stack + frame.vd]
					a3 = line
					invoke ext_emit.aop_reg
					a0 = insn
					a0 += a64_enc.AI_OPS
					if kind == 3 then
						t0 = a64_enc.ARR_16B
					else
						t0 = a64_enc.ARR_4S
					end
					mem16[a0 + a64_enc.AO_C] = t0:32
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = a64_enc.RCLS_W
					a2 = mem64[stack + frame.gp]
					a3 = line
					invoke ext_emit.aop_reg
					a0 = ctx
					a1 = insn
					a2 = line
					invoke ext_emit.emit_stmt
				else
					// 3-vreg op
					a3 = mem64[stack + frame.vd]
					a3 <<= 8
					t0 = mem64[stack + frame.va]
					a3 |= t0
					a3 <<= 8
					t0 = mem64[stack + frame.vb]
					a3 |= t0
					a0 = ctx
					if kind == 5 then
						addr.near @a1, ext.ext_mn_add
						a2 = a64_enc.ARR_4S
					elseif kind == 6 then
						addr.near @a1, ext.ext_mn_sub
						a2 = a64_enc.ARR_4S
					elseif kind == 7 then
						addr.near @a1, ext.ext_mn_and
						a2 = a64_enc.ARR_16B
					elseif kind == 8 then
						addr.near @a1, ext.ext_mn_orr
						a2 = a64_enc.ARR_16B
					elseif kind == 9 then
						addr.near @a1, ext.ext_mn_eor
						a2 = a64_enc.ARR_16B
					else
						addr.near @a1, _mn_cmeq
						a2 = a64_enc.ARR_16B
					end
					a4 = line
					a5 = 0
					invoke _emit_a64_v3
				end
			else
				// x86-64 SSE2
				if kind == 1 then
					a0 = ctx
					addr.near @a1, _mn_movdqu
					a2 = mem64[stack + frame.vd]
					a3 = mem64[stack + frame.gp]
					a4 = 0
					a5 = line
					invoke _emit_x86_xmm_mem
				elseif kind == 2 then
					a0 = ctx
					addr.near @a1, _mn_movdqu
					a2 = mem64[stack + frame.vd]
					a3 = mem64[stack + frame.gp]
					a4 = 1
					a5 = line
					invoke _emit_x86_xmm_mem
				elseif kind <=u 4 then
					// movd xmm<vd>, r32<gp>
					a0 = ctx
					addr.near @a1, _mn_movd
					a2 = mem64[stack + frame.vd]
					a2 += ext.EXT_X86_XR_XMM << 8
					a3 = mem64[stack + frame.gp]
					a3 += x86_enc.XR_GP32 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
					if kind == 3 then
						// punpcklbw vd, vd ; punpcklwd vd, vd
						a0 = ctx
						addr.near @a1, _mn_punpcklbw
						a2 = mem64[stack + frame.vd]
						a3 = a2
						a4 = line
						invoke _emit_x86_xmm2
						a0 = ctx
						addr.near @a1, _mn_punpcklwd
						a2 = mem64[stack + frame.vd]
						a3 = a2
						a4 = line
						invoke _emit_x86_xmm2
					end
					// pshufd xmm<vd>, xmm<vd>, 0
					a0 = ctx
					addr.near @a1, _mn_pshufd
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_x86
					insn = r0
					a0 = insn
					a0 += x86_enc.XI_OPS
					a1 = ext.EXT_X86_XR_XMM
					a2 = mem64[stack + frame.vd]
					a3 = line
					invoke ext_emit.xop_reg
					a0 = insn
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = ext.EXT_X86_XR_XMM
					a2 = mem64[stack + frame.vd]
					a3 = line
					invoke ext_emit.xop_reg
					a0 = 0
					a1 = 0
					a2 = line
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					a1 := r0
					a0 = insn
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE * 2
					a2 = line
					invoke ext_emit.xop_imm
					a0 = ctx
					a1 = insn
					a2 = line
					invoke ext_emit.emit_stmt
				else
					// 3-vreg op on 2-op SSE2: handle vd == vb (for non-commutative vsub32, use xmm15 temp!)
					t0 = mem64[stack + frame.vd]
					t1 = mem64[stack + frame.va]
					a4 = mem64[stack + frame.vb]
					if t0 == a4 then
						if t0 ~= t1 then
							if kind == 6 then
								// vsub32(vd, va, vd): save/restore xmm15 on [rsp] so win64_x64 callee-saved xmm15 is preserved!
								a0 = ctx
								addr.near @a1, ext.ext_mn_sub
								a2 = (x86_enc.XR_GP64 << 8) | 4
								a3 = 16
								a4 = line
								invoke ext_emit._emit_x86_r_imm
								a0 = ctx
								addr.near @a1, _mn_movdqu
								a2 = 15
								a3 = 4
								a4 = 1
								a5 = line
								invoke _emit_x86_xmm_mem
								a0 = ctx
								addr.near @a1, _mn_movdqa
								a2 = 15
								a3 = mem64[stack + frame.vd]
								a4 = line
								invoke _emit_x86_xmm2
								a0 = ctx
								addr.near @a1, _mn_movdqa
								a2 = mem64[stack + frame.vd]
								a3 = mem64[stack + frame.va]
								a4 = line
								invoke _emit_x86_xmm2
								a0 = ctx
								addr.near @a1, _mn_psubd
								a2 = mem64[stack + frame.vd]
								a3 = 15
								a4 = line
								invoke _emit_x86_xmm2
								a0 = ctx
								addr.near @a1, _mn_movdqu
								a2 = 15
								a3 = 4
								a4 = 0
								a5 = line
								invoke _emit_x86_xmm_mem
								a0 = ctx
								addr.near @a1, ext.ext_mn_add
								a2 = (x86_enc.XR_GP64 << 8) | 4
								a3 = 16
								a4 = line
								invoke ext_emit._emit_x86_r_imm
								r0 = 1
								goto .pvs_ret
							else
								// Commutative (add/and/or/xor/cmpeq): swap va/vb so vd == va!
								mem64[stack + frame.vb] = t1
								mem64[stack + frame.va] = t0
							end
						end
					else
						if t0 ~= t1 then
							a0 = ctx
							addr.near @a1, _mn_movdqa
							a2 = t0
							a3 = t1
							a4 = line
							invoke _emit_x86_xmm2
						end
					end
					a0 = ctx
					if kind == 5 then
						addr.near @a1, _mn_paddd
					elseif kind == 6 then
						addr.near @a1, _mn_psubd
					elseif kind == 7 then
						addr.near @a1, _mn_pand
					elseif kind == 8 then
						addr.near @a1, _mn_por
					elseif kind == 9 then
						addr.near @a1, _mn_pxor
					else
						addr.near @a1, _mn_pcmpeqb
					end
					a2 = mem64[stack + frame.vd]
					a3 = mem64[stack + frame.vb]
					a4 = line
					invoke _emit_x86_xmm2
				end
			end
			r0 = 1
			goto .pvs_ret

			.pvs_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_vec
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			r0 = 1
			.pvs_ret:
		end
		ret
	end

// parse_vmovemask_rhs(a0=ctx, a1=dname, a2=dreg, a3=line)
// Parses `d = vmovemask8(vs)` -> 16-bit mask of high bits of 16 bytes in vs.
align 4
parse_vmovemask_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dname @ abi.s1, dreg @ abi.s2, line @ abi.s3, vs @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
			ctx = a0
			dname = a1
			dreg = a2
			line = a3
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .vm_err
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke _resolve_vreg
			if r0 <s 0 then
				goto .vm_err
			end
			vs = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .vm_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .vm_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				// ushr v16.16b, v<vs>.16b, 7
				a0 = ctx
				addr.near @a1, _mn_ushr
				a2 = a64_enc.ARR_16B
				a3 = 16 << 8
				a3 |= vs
				a4 = 7
				a5 = line
				invoke _emit_a64_v2_imm
				// usra v16.8h, v16.8h, 7
				a0 = ctx
				addr.near @a1, _mn_usra
				a2 = a64_enc.ARR_8H
				a3 = (16 << 8) | 16
				a4 = 7
				a5 = line
				invoke _emit_a64_v2_imm
				// usra v16.4s, v16.4s, 14
				a0 = ctx
				addr.near @a1, _mn_usra
				a2 = a64_enc.ARR_4S
				a3 = (16 << 8) | 16
				a4 = 14
				a5 = line
				invoke _emit_a64_v2_imm
				// usra v16.2d, v16.2d, 28
				a0 = ctx
				addr.near @a1, _mn_usra
				a2 = a64_enc.ARR_2D
				a3 = (16 << 8) | 16
				a4 = 28
				a5 = line
				invoke _emit_a64_v2_imm
				// 3x uzp1 v16.16b, v16.16b, v16.16b
				a0 = ctx
				addr.near @a1, _mn_uzp1
				a2 = a64_enc.ARR_16B
				movi @a3, (16 << 16) | (16 << 8) | 16
				a4 = line
				a5 = 0
				invoke _emit_a64_v3
				a0 = ctx
				addr.near @a1, _mn_uzp1
				a2 = a64_enc.ARR_16B
				movi @a3, (16 << 16) | (16 << 8) | 16
				a4 = line
				a5 = 0
				invoke _emit_a64_v3
				a0 = ctx
				addr.near @a1, _mn_uzp1
				a2 = a64_enc.ARR_16B
				movi @a3, (16 << 16) | (16 << 8) | 16
				a4 = line
				a5 = 0
				invoke _emit_a64_v3
				// fmov w<dreg>, s16 ; and w<dreg>, w<dreg>, #0xffff
				a0 = ctx
				addr.near @a1, ext.ext_mn_fmov
				a2 = dreg
				a2 |= a64_enc.RCLS_W << 8
				a3 = (ext.EXT_A64_RCLS_S << 8) | 16
				a4 = line
				invoke ext_emit._emit_a64_2r
				a0 = ctx
				addr.near @a1, ext.ext_mn_and
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = dreg
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_W
				a2 = dreg
				a3 = line
				invoke ext_emit.aop_reg
				a0 = 0xffff
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 := r0
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a2 = line
				invoke ext_emit.aop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
			else
				// pmovmskb r32<dreg>, xmm<vs>
				a0 = ctx
				addr.near @a1, _mn_pmovmskb
				a2 = dreg
				a2 += x86_enc.XR_GP32 << 8
				a3 = vs
				a3 += ext.EXT_X86_XR_XMM << 8
				a4 = line
				invoke ext_emit._emit_x86_2r
			end

			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .vm_ret

			.vm_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_vec
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.vm_ret:
		end
		ret
	end

// ---- Tables & Strings ----
align 8
_arg_role_tbl:
	qword _role_a0 - _arg_role_tbl, _role_a1 - _arg_role_tbl
	qword _role_a2 - _arg_role_tbl, _role_a3 - _arg_role_tbl
	qword _role_a4 - _arg_role_tbl, _role_a5 - _arg_role_tbl
	qword _role_a6 - _arg_role_tbl, _role_a7 - _arg_role_tbl
_role_a0: byte "arg0", 0
_role_a1: byte "arg1", 0
_role_a2: byte "arg2", 0
_role_a3: byte "arg3", 0
_role_a4: byte "arg4", 0
_role_a5: byte "arg5", 0
_role_a6: byte "arg6", 0
_role_a7: byte "arg7", 0
_role_t0: byte "t0", 0
_role_t1: byte "t1", 0

kw_field:      byte "field", 0
kw_vmovemask8: byte "vmovemask8", 0
_kw_abi:       byte "abi", 0
_kw_vload128:  byte "vload128", 0
_kw_vstore128: byte "vstore128", 0
_kw_vsplat8:   byte "vsplat8", 0
_kw_vsplat32:  byte "vsplat32", 0
_kw_vadd32:    byte "vadd32", 0
_kw_vsub32:    byte "vsub32", 0
_kw_vand128:   byte "vand128", 0
_kw_vor128:    byte "vor128", 0
_kw_vxor128:   byte "vxor128", 0
_kw_vcmpeq8:   byte "vcmpeq8", 0

_mn_dup:       byte "dup", 0
_mn_cmeq:      byte "cmeq", 0
_mn_ushr:      byte "ushr", 0
_mn_usra:      byte "usra", 0
_mn_uzp1:      byte "uzp1", 0
_mn_movdqu:    byte "movdqu", 0
_mn_movdqa:    byte "movdqa", 0
_mn_movd:      byte "movd", 0
_mn_punpcklbw: byte "punpcklbw", 0
_mn_punpcklwd: byte "punpcklwd", 0
_mn_pshufd:    byte "pshufd", 0
_mn_paddd:     byte "paddd", 0
_mn_psubd:     byte "psubd", 0
_mn_pand:      byte "pand", 0
_mn_por:       byte "por", 0
_mn_pxor:      byte "pxor", 0
_mn_pcmpeqb:   byte "pcmpeqb", 0
_mn_pmovmskb:  byte "pmovmskb", 0

_m_bad_field:     byte "invalid field[...] syntax; expected field[base + Struct.member]", 0
_m_bad_field_sym: byte "field[...] target must be a scalar primitive struct field", 0
_m_inv_args:      byte "invalid invoke(...) argument list; expected GP registers or integer literals", 0
_m_inv_abi:       byte "invoke(...) argument count exceeds target ABI GP argument register limit", 0
_m_inv_arity:     byte "invoke(...) argument count does not match callee contract inputs", 0
_m_inv_cycle:     byte "register cycle in invoke(...) arguments has no free scratch register; assign arguments explicitly", 0
_m_bad_vec:       byte "invalid portable vector operation syntax; expected vr0..vr7 or abi.farg0..7", 0
align 4
