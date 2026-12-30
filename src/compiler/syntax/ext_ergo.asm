// Portable Assembly Ergonomics (select, smulh, umul128, addc, subb, atomics, fence)
// Included by src/ext.asm as `ext_ergo`.
// Every form lowers 1:1 to explicit, deterministic x86-64 / AArch64 instructions.

contract _resolve_gp
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _pick_scratch
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end

contract _emit_x86_0
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_x86_mem_reg
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_x86_reg_mem
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_a64_mem
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_a64_stxr
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_a64_sp_adj
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_a64_stp_ldp_sp
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_select_rhs
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_smulh_rhs
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_pair_assign
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_fence
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_atomic_store
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract parse_atomic_rhs
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// ---- Helpers ----

// _resolve_gp(a0=ctx, a1=line) -> (r0=phys_reg or -1, r1=name_cstr or 0)
// Resolves current IDENT token as a 64-bit GP register, calls al_read, advances 1 token.
align 4
_resolve_gp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, line @ abi.s1, name @ abi.s2, reg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			line = a1
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .rg_fail
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .rg_fail
			end
			name = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = name
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				a0 = ctx
				a1 = name
				a2 = line
				invoke ext_alias.check_unmapped_pin
				if r0 ~= 0 then
					goto .rg_fail
				end
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					a0 = name
					invoke ext_native.is_any_arch_reg
					if r0 ~= 0 then
						a0 = ctx
						a1 = line
						addr.near @a2, ext.ext_m_port_phys
						invoke ext_helpers.err
						goto .rg_fail
					end
				end
				goto .rg_fail
			end
			reg = r0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COLON then
					goto .rg_fail
				end
			end
			a0 = ctx
			a1 = name
			a2 = line
			invoke ext_alias.al_read
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			r0 = reg
			r1 = name
			goto .rg_ret
			.rg_fail:
			r0 = -1
			r1 = 0
			.rg_ret:
		end
		ret
	end

// _pick_scratch(a0=avoid_mask) -> r0 = lowest reg in {9..15} / {0..8} not in avoid_mask
align 4
_pick_scratch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		a1 := a0
		r0 = 9
		.ps_loop:
		t0 = 1
		t0 <<= r0
		t1 = a1
		t1 &= t0
		if t1 == 0 then
			ret
		end
		r0 += 1
		if r0 <u 16 then
			goto .ps_loop
		end
		r0 = 0
		.ps_loop2:
		t0 = 1
		t0 <<= r0
		t1 = a1
		t1 &= t0
		if t1 == 0 then
			ret
		end
		r0 += 1
		goto .ps_loop2
	end

// _emit_x86_0(a0=ctx, a1=mnem, a2=line)
align 4
_emit_x86_0:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = a0
			line = a2
			a2 = 0
			a3 = line
			invoke ext_emit.alloc_x86
			a1 := r0
			a0 = ctx
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_x86_mem_reg(a0=ctx, a1=mnem, a2=base_reg, a3=src_reg, a4=width(4|8), a5=flags(bit0=lock) | (line<<8))
align 4
_emit_x86_mem_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, base @ abi.s1, sreg @ abi.s2, width @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, is_lock: u64, ma: ext.ExtMemArgs), align 16
			ctx = a0
			base = a2
			sreg = a3
			width = a4
			t0 = a5
			t0 &= 1
			mem64[stack + frame.is_lock] = t0
			t0 = a5
			t0 >>= 8
			mem64[stack + frame.line] = t0
			a2 = 2
			a3 = t0
			invoke ext_emit.alloc_x86
			insn = r0
			t0 = mem64[stack + frame.is_lock]
			if t0 ~= 0 then
				t0 = 1
				mem8[insn + x86_enc.XI_LOCK] = t0:32
			end
			// Zero ExtMemArgs and populate [base]
			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_CTX] = ctx
			mem64[a0 + ext.EMA_WIDTH] = width
			t0 = 1
			mem64[a0 + ext.EMA_SCALE_SIGN] = t0
			mem64[a0 + ext.EMA_BASE] = base
			t0 = -1
			mem64[a0 + ext.EMA_IDX_REG] = t0
			t0 = 0
			mem64[a0 + ext.EMA_OFF_EXPR] = t0
			t0 = mem64[stack + frame.line]
			mem64[a0 + ext.EMA_LINE] = t0
			a1 = a0
			a0 = insn
			a0 += x86_enc.XI_OPS
			invoke ext_emit.xop_mem
			a0 = insn
			a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
			if width == 4 then
				a1 = x86_enc.XR_GP32
			else
				a1 = x86_enc.XR_GP64
			end
			a2 = sreg
			a3 = mem64[stack + frame.line]
			invoke ext_emit.xop_reg
			a0 = ctx
			a1 = insn
			a2 = mem64[stack + frame.line]
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_x86_reg_mem(a0=ctx, a1=mnem, a2=dst_reg, a3=base_reg, a4=width(4|8), a5=line)
align 4
_emit_x86_reg_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dreg @ abi.s1, base @ abi.s2, width @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, ma: ext.ExtMemArgs), align 16
			ctx = a0
			dreg = a2
			base = a3
			width = a4
			mem64[stack + frame.line] = a5
			a2 = 2
			a3 = a5
			invoke ext_emit.alloc_x86
			insn = r0
			a0 = insn
			a0 += x86_enc.XI_OPS
			if width == 4 then
				a1 = x86_enc.XR_GP32
			else
				a1 = x86_enc.XR_GP64
			end
			a2 = dreg
			a3 = mem64[stack + frame.line]
			invoke ext_emit.xop_reg
			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_CTX] = ctx
			mem64[a0 + ext.EMA_WIDTH] = width
			t0 = 1
			mem64[a0 + ext.EMA_SCALE_SIGN] = t0
			mem64[a0 + ext.EMA_BASE] = base
			t0 = -1
			mem64[a0 + ext.EMA_IDX_REG] = t0
			t0 = 0
			mem64[a0 + ext.EMA_OFF_EXPR] = t0
			t0 = mem64[stack + frame.line]
			mem64[a0 + ext.EMA_LINE] = t0
			a1 = a0
			a0 = insn
			a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
			invoke ext_emit.xop_mem
			a0 = ctx
			a1 = insn
			a2 = mem64[stack + frame.line]
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_a64_mem(a0=ctx, a1=mnem, a2=(rcls<<8)|reg, a3=base_reg, a4=line)
// Emits `<mnem> reg, [base]` on AArch64 (ldr/str/ldar/stlr/ldxr/ldaxr).
align 4
_emit_a64_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, preg @ abi.s1, base @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ma: ext.ExtMemArgs), align 16
			ctx = a0
			preg = a2
			base = a3
			line = a4
			a2 = 2
			a3 = line
			invoke ext_emit.alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = preg
			a1 >>= 8
			a2 = preg
			a2 &= 0xff
			a3 = line
			invoke ext_emit.aop_reg
			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_CTX] = ctx
			t0 = 8
			mem64[a0 + ext.EMA_WIDTH] = t0
			t0 = 1
			mem64[a0 + ext.EMA_SCALE_SIGN] = t0
			mem64[a0 + ext.EMA_BASE] = base
			t0 = -1
			mem64[a0 + ext.EMA_IDX_REG] = t0
			t0 = 0
			mem64[a0 + ext.EMA_OFF_EXPR] = t0
			mem64[a0 + ext.EMA_LINE] = line
			a1 = a0
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			invoke ext_emit.aop_mem
			a0 = ctx
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_a64_stxr(a0=ctx, a1=mnem, a2=status_wreg, a3=(rcls<<8)|val_reg, a4=base_reg, a5=line)
// Emits `<mnem> w<status>, <rcls><val>, [x<base>]` on AArch64 (stxr/stlxr).
align 4
_emit_a64_stxr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, st @ abi.s1, pval @ abi.s2, base @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, ma: ext.ExtMemArgs), align 16
			ctx = a0
			st = a2
			pval = a3
			base = a4
			mem64[stack + frame.line] = a5
			a2 = 3
			a3 = a5
			invoke ext_emit.alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = a64_enc.RCLS_W
			a2 = st
			a3 = mem64[stack + frame.line]
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = pval
			a1 >>= 8
			a2 = pval
			a2 &= 0xff
			a3 = mem64[stack + frame.line]
			invoke ext_emit.aop_reg
			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_CTX] = ctx
			t0 = 8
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
			a1 = a0
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
			invoke ext_emit.aop_mem
			a0 = ctx
			a1 = insn
			a2 = mem64[stack + frame.line]
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_a64_sp_adj(a0=ctx, a1=is_sub(1=sub,0=add), a2=imm, a3=line)
// Emits `sub sp, sp, #imm` or `add sp, sp, #imm` on AArch64.
align 4
_emit_a64_sp_adj:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, imm @ abi.s1, line @ abi.s2, insn @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			imm = a2
			line = a3
			if a1 ~= 0 then
				addr.near @a1, ext.ext_mn_sub
			else
				addr.near @a1, ext.ext_mn_add
			end
			a2 = 3
			a3 = line
			invoke ext_emit.alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = a64_enc.RCLS_SP
			a2 = 31
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = a64_enc.RCLS_SP
			a2 = 31
			a3 = line
			invoke ext_emit.aop_reg
			a0 = imm
			a1 = 0
			a2 = line
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_int
			a1 := r0
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
			a2 = line
			invoke ext_emit.aop_imm
			a0 = ctx
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

// _emit_a64_stp_ldp_sp(a0=ctx, a1=is_stp(1=stp,0=ldp), a2=r1, a3=r2, a4=line)
// Emits `stp x<r1>, x<r2>, [sp]` or `ldp x<r1>, x<r2>, [sp]` on AArch64.
align 4
_emit_a64_stp_ldp_sp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, r1 @ abi.s1, r2 @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ma: ext.ExtMemArgs), align 16
			ctx = a0
			r1 = a2
			r2 = a3
			line = a4
			if a1 ~= 0 then
				addr.near @a1, _mn_stp
			else
				addr.near @a1, _mn_ldp
			end
			a2 = 3
			a3 = line
			invoke ext_emit.alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = a64_enc.RCLS_X
			a2 = r1
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = a64_enc.RCLS_X
			a2 = r2
			a3 = line
			invoke ext_emit.aop_reg
			addr_stack @a0, frame.ma
			mem64[a0 + ext.EMA_CTX] = ctx
			t0 = 8
			mem64[a0 + ext.EMA_WIDTH] = t0
			t0 = 1
			mem64[a0 + ext.EMA_SCALE_SIGN] = t0
			t0 = 31
			mem64[a0 + ext.EMA_BASE] = t0
			t0 = -1
			mem64[a0 + ext.EMA_IDX_REG] = t0
			t0 = 0
			mem64[a0 + ext.EMA_OFF_EXPR] = t0
			mem64[a0 + ext.EMA_LINE] = line
			a1 = a0
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
			invoke ext_emit.aop_mem
			a0 = ctx
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

// ---- 1. Explicit Branchless `select` ----
// parse_select_rhs(a0=ctx, a1=dname, a2=dreg, a3=line)
// Forms:
//   d = select(cond, a, b)             -> cmp cond, 0; cmovne / csel ne
//   d = select(x <cmp> y, a, b)        -> cmp x, y; cmov<cc> / csel <cc>
align 4
parse_select_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, dname @ abi.s1, dreg @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lhs: u64, rhs: u64, has_rhs: u64, cc: u64, ra: u64, rb: u64, op_tk: u64), align 16
			ctx = a0
			dname = a1
			dreg = a2
			line = a3
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .sel_err
			end
			// Advance past `select` and `(`
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			// Parse first reg (cond or lhs)
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .sel_err
			end
			mem64[stack + frame.lhs] = r0
			t0 = 0
			mem64[stack + frame.has_rhs] = t0
			t0 = 1
			mem64[stack + frame.cc] = t0

			// Check if next token is `,` (Form A) or a comparison op (Form B)
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .sel_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_COMMA then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .sel_parse_ab
			end

			// Form B: comparison operator
			mem64[stack + frame.op_tk] = t0
			if t0 == sapphire.TOK_EQEQ then
				t1 = 0
				mem64[stack + frame.cc] = t1
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
			elseif t0 == sapphire.TOK_NEQ then
				t1 = 1
				mem64[stack + frame.cc] = t1
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
			elseif t0 == sapphire.TOK_LT then
				goto .sel_ord
			elseif t0 == sapphire.TOK_LE then
				goto .sel_ord
			elseif t0 == sapphire.TOK_GT then
				goto .sel_ord
			elseif t0 == sapphire.TOK_GE then
				goto .sel_ord
			else
				goto .sel_err
			end
			goto .sel_rhs

			.sel_ord:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .sel_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .sel_err
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			addr.near @a1, ext.ext_kw_u
			invoke sys.streq
			if r0 ~= 0 then
				t1 = 2
			else
				a0 = ctx
				invoke ext_helpers.cur_tok
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, ext.ext_kw_s
				invoke sys.streq
				if r0 == 0 then
					goto .sel_err
				end
				t1 = 6
			end
			t0 = mem64[stack + frame.op_tk]
			if t0 == sapphire.TOK_LE then
				t1 += 1
			elseif t0 == sapphire.TOK_GT then
				t1 += 2
			elseif t0 == sapphire.TOK_GE then
				t1 += 3
			end
			mem64[stack + frame.cc] = t1
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			.sel_rhs:
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .sel_err
			end
			mem64[stack + frame.rhs] = r0
			t0 = 1
			mem64[stack + frame.has_rhs] = t0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .sel_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .sel_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv

			.sel_parse_ab:
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .sel_err
			end
			mem64[stack + frame.ra] = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .sel_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .sel_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .sel_err
			end
			mem64[stack + frame.rb] = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .sel_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .sel_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			// Emit branchless compare + select
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = mem64[stack + frame.has_rhs]
				if t1 ~= 0 then
					// cmp x<lhs>, x<rhs>
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = mem64[stack + frame.lhs]
					a2 |= a64_enc.RCLS_X << 8
					a3 = mem64[stack + frame.rhs]
					a3 |= a64_enc.RCLS_X << 8
					a4 = line
					invoke ext_emit._emit_a64_2r
				else
					// cmp x<lhs>, #0
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					insn = r0
					a0 = insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = mem64[stack + frame.lhs]
					a3 = line
					invoke ext_emit.aop_reg
					a0 = 0
					a1 = 0
					a2 = line
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					a1 := r0
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a2 = line
					invoke ext_emit.aop_imm
					a0 = ctx
					a1 = insn
					a2 = line
					invoke ext_emit.emit_stmt
				end
				// csel x<dreg>, x<ra>, x<rb>, <cond>
				a0 = ctx
				addr.near @a1, _mn_csel
				a2 = 4
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dreg
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = mem64[stack + frame.ra]
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a1 = a64_enc.RCLS_X
				a2 = mem64[stack + frame.rb]
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 3
				t0 = ext.EXT_A64_AOP_COND
				mem16[a0 + a64_enc.AO_KIND] = t0:32
				t0 = mem64[stack + frame.cc]
				addr.near @t1, _a64_cc_tbl
				t0 = mem8[t1 + t0]
				mem16[a0 + a64_enc.AO_A] = t0:32
				mem64[a0 + a64_enc.AO_LINE] = line
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				// x86-64: emit cmp FIRST so mov dst, b (which preserves flags) never clobbers cmp inputs!
				t1 = mem64[stack + frame.has_rhs]
				if t1 ~= 0 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = mem64[stack + frame.lhs]
					a2 += x86_enc.XR_GP64 << 8
					a3 = mem64[stack + frame.rhs]
					a3 += x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
				else
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = mem64[stack + frame.lhs]
					a2 += x86_enc.XR_GP64 << 8
					a3 = 0
					a4 = line
					invoke ext_emit._emit_x86_r_imm
				end
				t0 = mem64[stack + frame.ra]
				t1 = mem64[stack + frame.rb]
				if dreg == t0 then
					// dst == a: cmov<inv_cc> dst, b
					t0 = mem64[stack + frame.cc]
					addr.near @a1, _x64_cmov_inv_tbl
					t0 <<= 3
					t0 = mem64[a1 + t0]
					a1 += t0
					a0 = ctx
					a2 = dreg
					a2 += x86_enc.XR_GP64 << 8
					a3 = t1
					a3 += x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
				else
					if dreg ~= t1 then
						// mov dst, b (preserves flags!)
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dreg
						a2 += x86_enc.XR_GP64 << 8
						a3 = t1
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
					// cmov<cc> dst, a
					t0 = mem64[stack + frame.cc]
					addr.near @a1, _x64_cmov_tbl
					t0 <<= 3
					t0 = mem64[a1 + t0]
					a1 += t0
					a0 = ctx
					a2 = dreg
					a2 += x86_enc.XR_GP64 << 8
					a3 = mem64[stack + frame.ra]
					a3 += x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
				end
			end

			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .sel_ret

			.sel_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_select
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.sel_ret:
		end
		ret
	end

// ---- 2. Signed High-Half Multiply `d = smulh(a, b)` ----
align 4
parse_smulh_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dname @ abi.s1, dreg @ abi.s2, line @ abi.s3, r2 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r1: u64), align 16
			ctx = a0
			dname = a1
			dreg = a2
			line = a3
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .sm_err
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .sm_err
			end
			mem64[stack + frame.r1] = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .sm_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .sm_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .sm_err
			end
			r2 = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .sm_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .sm_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				a0 = ctx
				addr.near @a1, _mn_smulh
				a2 = dreg
				a2 |= a64_enc.RCLS_X << 8
				a3 = mem64[stack + frame.r1]
				a3 |= a64_enc.RCLS_X << 8
				a4 = r2
				a4 |= a64_enc.RCLS_X << 8
				a5 = line
				invoke ext_emit._emit_a64_3r
			else
				if dreg ~= ext.EXT_X86_RAX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_push
					a2 = x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
				if dreg ~= ext.EXT_X86_RDX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_push
					a2 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
				t0 = mem64[stack + frame.r1]
				if r2 == ext.EXT_X86_RAX then
					r2 = t0
				elseif t0 ~= ext.EXT_X86_RAX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = x86_enc.XR_GP64 << 8
					a3 = t0
					a3 += x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
				end
				a0 = ctx
				addr.near @a1, ext.ext_mn_imul
				a2 = r2
				a2 += x86_enc.XR_GP64 << 8
				a3 = line
				invoke ext_emit._emit_x86_1r
				t0 = 0
				mem64[ctx + ext.EC_ALIAS_REFS] = t0
				if dreg ~= ext.EXT_X86_RDX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = dreg
					a2 += x86_enc.XR_GP64 << 8
					a3 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
					a4 = line
					invoke ext_emit._emit_x86_2r
					a0 = ctx
					addr.near @a1, ext.ext_mn_pop
					a2 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
				if dreg ~= ext.EXT_X86_RAX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_pop
					a2 = x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
			end

			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .sm_ret

			.sm_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_smulh
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.sm_ret:
		end
		ret
	end

// ---- 3. Two-Destination Carry/128-bit Ops: `lo, hi = umul128(a, b)` / `sum, cout = addc(a, b, cin)` / `diff, bout = subb(a, b, bin)` ----
align 4
parse_pair_assign:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, dst1 @ abi.s1, dst2 @ abi.s2, line @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n1: u64, n2: u64, ra: u64, rb: u64, rc: u64, scr: u64, insn: u64), align 16
			ctx = a0
			mem64[stack + frame.n1] = a1
			line = a2
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .pa_err
			end
			// Resolve dst1
			a0 = ctx
			a1 = mem64[stack + frame.n1]
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				goto .pa_err
			end
			dst1 = r0
			// Advance past dst1 and `,`
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			// Resolve dst2
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pa_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pa_err
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.n2] = t0
			a0 = ctx
			a1 = t0
			invoke ext_alias.resolve_reg
			if r0 <s 0 then
				goto .pa_err
			end
			dst2 = r0
			if dst1 == dst2 then
				a0 = ctx
				a1 = line
				addr.near @a2, _m_pair_alias
				invoke ext_helpers.err
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .pa_ret
			end
			// Advance past dst2 and `=`
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			// Identify RHS op: umul128 (0), addc (1), subb (2)
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pa_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pa_err
			end
			t1 = mem64[r0 + sapphire.TK_TEXT]
			a0 = t1
			addr.near @a1, _kw_umul128
			invoke sys.streq
			if r0 ~= 0 then
				kind = 0
			else
				a0 = t1
				addr.near @a1, _kw_addc
				invoke sys.streq
				if r0 ~= 0 then
					kind = 1
				else
					a0 = t1
					addr.near @a1, _kw_subb
					invoke sys.streq
					if r0 == 0 then
						goto .pa_err
					end
					kind = 2
				end
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .pa_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LPAREN then
				goto .pa_err
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			// Parse arg a, arg b [, arg c]
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .pa_err
			end
			mem64[stack + frame.ra] = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pa_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pa_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .pa_err
			end
			mem64[stack + frame.rb] = r0

			if kind ~= 0 then
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .pa_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pa_err
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				a1 = line
				invoke _resolve_gp
				if r0 <s 0 then
					goto .pa_err
				end
				mem64[stack + frame.rc] = r0
			end

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .pa_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pa_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			t0 = mem64[state + sapphire.ST_ARCH]
			if kind == 0 then
				// ---- umul128(a, b) -> dst1=lo, dst2=hi ----
				if t0 == sapphire.ARCH_AARCH64 then
					t0 = mem64[stack + frame.ra]
					t1 = mem64[stack + frame.rb]
					if dst1 ~= t0 then
						if dst1 ~= t1 then
							// mul dst1, a, b ; umulh dst2, a, b
							a0 = ctx
							addr.near @a1, ext.ext_mn_mul
							a2 = dst1
							a2 |= a64_enc.RCLS_X << 8
							a3 = t0
							a3 |= a64_enc.RCLS_X << 8
							a4 = t1
							a4 |= a64_enc.RCLS_X << 8
							a5 = line
							invoke ext_emit._emit_a64_3r
							a0 = ctx
							addr.near @a1, ext.ext_kw_umulh
							a2 = dst2
							a2 |= a64_enc.RCLS_X << 8
							a3 = mem64[stack + frame.ra]
							a3 |= a64_enc.RCLS_X << 8
							a4 = mem64[stack + frame.rb]
							a4 |= a64_enc.RCLS_X << 8
							a5 = line
							invoke ext_emit._emit_a64_3r
							goto .pa_done
						end
					end
					if dst2 ~= t0 then
						if dst2 ~= t1 then
							// umulh dst2, a, b ; mul dst1, a, b
							a0 = ctx
							addr.near @a1, ext.ext_kw_umulh
							a2 = dst2
							a2 |= a64_enc.RCLS_X << 8
							a3 = t0
							a3 |= a64_enc.RCLS_X << 8
							a4 = t1
							a4 |= a64_enc.RCLS_X << 8
							a5 = line
							invoke ext_emit._emit_a64_3r
							a0 = ctx
							addr.near @a1, ext.ext_mn_mul
							a2 = dst1
							a2 |= a64_enc.RCLS_X << 8
							a3 = mem64[stack + frame.ra]
							a3 |= a64_enc.RCLS_X << 8
							a4 = mem64[stack + frame.rb]
							a4 |= a64_enc.RCLS_X << 8
							a5 = line
							invoke ext_emit._emit_a64_3r
							goto .pa_done
						end
					end
					// Both dst1, dst2 overlap {a, b}: save scratch reg on stack
					a0 = 1
					a0 <<= dst1
					t0 = 1
					t0 <<= dst2
					a0 |= t0
					invoke _pick_scratch
					mem64[stack + frame.scr] = r0
					a0 = ctx
					a1 = 1
					a2 = 16
					a3 = line
					invoke _emit_a64_sp_adj
					a0 = ctx
					addr.near @a1, ext.ext_mn_str
					a2 = mem64[stack + frame.scr]
					a2 |= a64_enc.RCLS_X << 8
					a3 = 31
					a4 = line
					invoke _emit_a64_mem
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = mem64[stack + frame.scr]
					a2 |= a64_enc.RCLS_X << 8
					a3 = mem64[stack + frame.ra]
					a3 |= a64_enc.RCLS_X << 8
					a4 = line
					invoke ext_emit._emit_a64_2r
					a0 = ctx
					addr.near @a1, ext.ext_mn_mul
					a2 = dst1
					a2 |= a64_enc.RCLS_X << 8
					a3 = mem64[stack + frame.scr]
					a3 |= a64_enc.RCLS_X << 8
					a4 = mem64[stack + frame.rb]
					a4 |= a64_enc.RCLS_X << 8
					a5 = line
					invoke ext_emit._emit_a64_3r
					a0 = ctx
					addr.near @a1, ext.ext_kw_umulh
					a2 = dst2
					a2 |= a64_enc.RCLS_X << 8
					a3 = mem64[stack + frame.scr]
					a3 |= a64_enc.RCLS_X << 8
					a4 = mem64[stack + frame.rb]
					a4 |= a64_enc.RCLS_X << 8
					a5 = line
					invoke ext_emit._emit_a64_3r
					a0 = ctx
					addr.near @a1, ext.ext_mn_ldr
					a2 = mem64[stack + frame.scr]
					a2 |= a64_enc.RCLS_X << 8
					a3 = 31
					a4 = line
					invoke _emit_a64_mem
					a0 = ctx
					a1 = 0
					a2 = 16
					a3 = line
					invoke _emit_a64_sp_adj
					goto .pa_done
				end
				// x86-64 umul128(a, b) -> dst1=lo, dst2=hi
				if dst1 ~= ext.EXT_X86_RAX then
					if dst2 ~= ext.EXT_X86_RAX then
						a0 = ctx
						addr.near @a1, ext.ext_mn_push
						a2 = x86_enc.XR_GP64 << 8
						a3 = line
						invoke ext_emit._emit_x86_1r
					end
				end
				if dst1 ~= ext.EXT_X86_RDX then
					if dst2 ~= ext.EXT_X86_RDX then
						a0 = ctx
						addr.near @a1, ext.ext_mn_push
						a2 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
						a3 = line
						invoke ext_emit._emit_x86_1r
					end
				end
				t0 = mem64[stack + frame.ra]
				t1 = mem64[stack + frame.rb]
				if t1 == ext.EXT_X86_RAX then
					mem64[stack + frame.scr] = t0
				else
					mem64[stack + frame.scr] = t1
					if t0 ~= ext.EXT_X86_RAX then
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = x86_enc.XR_GP64 << 8
						a3 = t0
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
				end
				a0 = ctx
				addr.near @a1, ext.ext_mn_mul
				a2 = mem64[stack + frame.scr]
				a2 += x86_enc.XR_GP64 << 8
				a3 = line
				invoke ext_emit._emit_x86_1r
				t0 = 0
				mem64[ctx + ext.EC_ALIAS_REFS] = t0
				if dst1 == ext.EXT_X86_RDX then
					if dst2 == ext.EXT_X86_RAX then
						a0 = ctx
						addr.near @a1, _mn_xchg
						a2 = x86_enc.XR_GP64 << 8
						a3 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
						a4 = line
						invoke ext_emit._emit_x86_2r
					else
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dst2
						a2 += x86_enc.XR_GP64 << 8
						a3 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
						a4 = line
						invoke ext_emit._emit_x86_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
				else
					if dst1 ~= ext.EXT_X86_RAX then
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
					if dst2 ~= ext.EXT_X86_RDX then
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dst2
						a2 += x86_enc.XR_GP64 << 8
						a3 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
				end
				if dst1 ~= ext.EXT_X86_RDX then
					if dst2 ~= ext.EXT_X86_RDX then
						a0 = ctx
						addr.near @a1, ext.ext_mn_pop
						a2 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RDX
						a3 = line
						invoke ext_emit._emit_x86_1r
					end
				end
				if dst1 ~= ext.EXT_X86_RAX then
					if dst2 ~= ext.EXT_X86_RAX then
						a0 = ctx
						addr.near @a1, ext.ext_mn_pop
						a2 = x86_enc.XR_GP64 << 8
						a3 = line
						invoke ext_emit._emit_x86_1r
					end
				end
				goto .pa_done
			end

			// ---- addc (kind==1) / subb (kind==2) ----
			if t0 == sapphire.ARCH_AARCH64 then
				if kind == 1 then
					// cmp x<cin>, #1 -> C=1 iff cin != 0
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = mem64[stack + frame.rc]
					a3 = line
					invoke ext_emit.aop_reg
					a0 = 1
					a1 = 0
					a2 = line
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					a1 := r0
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a2 = line
					invoke ext_emit.aop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
					// adcs x<dst1>, x<a>, x<b>
					a0 = ctx
					addr.near @a1, _mn_adcs
					a2 = dst1
					a2 |= a64_enc.RCLS_X << 8
					a3 = mem64[stack + frame.ra]
					a3 |= a64_enc.RCLS_X << 8
					a4 = mem64[stack + frame.rb]
					a4 |= a64_enc.RCLS_X << 8
					a5 = line
					invoke ext_emit._emit_a64_3r
					// cset x<dst2>, cs (cond=2)
					t1 = 2
				else
					// cmp xzr, x<bin> -> C=1 iff bin == 0, C=0 iff bin != 0
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = (a64_enc.RCLS_X << 8) | 31
					a3 = mem64[stack + frame.rc]
					a3 |= a64_enc.RCLS_X << 8
					a4 = line
					invoke ext_emit._emit_a64_2r
					// sbcs x<dst1>, x<a>, x<b>
					a0 = ctx
					addr.near @a1, _mn_sbcs
					a2 = dst1
					a2 |= a64_enc.RCLS_X << 8
					a3 = mem64[stack + frame.ra]
					a3 |= a64_enc.RCLS_X << 8
					a4 = mem64[stack + frame.rb]
					a4 |= a64_enc.RCLS_X << 8
					a5 = line
					invoke ext_emit._emit_a64_3r
					// cset x<dst2>, cc (cond=3)
					t1 = 3
				end
				mem64[stack + frame.scr] = t1
				a0 = ctx
				addr.near @a1, ext.ext_mn_cset
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst2
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				t0 = ext.EXT_A64_AOP_COND
				mem16[a0 + a64_enc.AO_KIND] = t0:32
				t0 = mem64[stack + frame.scr]
				mem16[a0 + a64_enc.AO_A] = t0:32
				mem64[a0 + a64_enc.AO_LINE] = line
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
			else
				// x86-64: cmp rc, 1 ; cmc -> CF = (rc != 0)
				a0 = ctx
				addr.near @a1, ext.ext_mn_cmp
				a2 = mem64[stack + frame.rc]
				a2 += x86_enc.XR_GP64 << 8
				a3 = 1
				a4 = line
				invoke ext_emit._emit_x86_r_imm
				a0 = ctx
				addr.near @a1, _mn_cmc
				a2 = line
				invoke _emit_x86_0

				t0 = mem64[stack + frame.ra]
				t1 = mem64[stack + frame.rb]
				if kind == 1 then
					if dst1 == t0 then
						a0 = ctx
						addr.near @a1, _mn_adc
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = t1
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					elseif dst1 == t1 then
						a0 = ctx
						addr.near @a1, _mn_adc
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = t0
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					else
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = t0
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
						a0 = ctx
						addr.near @a1, _mn_adc
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = mem64[stack + frame.rb]
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
				else
					// subb: dst1 = a - b - CF
					if dst1 == t0 then
						a0 = ctx
						addr.near @a1, _mn_sbb
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = t1
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					elseif dst1 == t1 then
						// push b ; mov dst1, a ; sbb dst1, qword [rsp] ; lea rsp, [rsp + 8] (all preserve CF!)
						a0 = ctx
						addr.near @a1, ext.ext_mn_push
						a2 = t1
						a2 += x86_enc.XR_GP64 << 8
						a3 = line
						invoke ext_emit._emit_x86_1r
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = mem64[stack + frame.ra]
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
						a0 = ctx
						addr.near @a1, _mn_sbb
						a2 = dst1
						a3 = 4
						a4 = 8
						a5 = line
						invoke _emit_x86_reg_mem
						// pop into a scratch or lea rsp, [rsp+8]: use lea rsp, [rsp+8] so CF is preserved!
						a0 = ctx
						addr.near @a1, ext.ext_mn_lea
						a2 = 2
						a3 = line
						invoke ext_emit.alloc_x86
						mem64[stack + frame.insn] = r0
						a0 := r0
						a0 += x86_enc.XI_OPS
						a1 = x86_enc.XR_GP64
						a2 = 4
						a3 = line
						invoke ext_emit.xop_reg
						a0 = 8
						a1 = 0
						a2 = line
						a3 = mem64[ctx + ext.EC_FILE]
						invoke expr.make_int
						mem64[stack + frame.scr] = r0
						a0 = mem64[stack + frame.insn]
						a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
						t0 = x86_enc.XOP_MEM
						mem8[a0 + x86_enc.XO_KIND] = t0:32
						mem64[a0 + x86_enc.XO_LINE] = line
						t0 = 0
						mem8[a0 + x86_enc.XO_SZHINT] = t0:32
						t0 = -1
						mem8[a0 + x86_enc.XO_RCLS] = t0:32
						t0 = x86_enc.XR_GP64
						mem64[a0 + x86_enc.XO_BASE_CLS] = t0
						t0 = 4
						mem64[a0 + x86_enc.XO_BASE_NUM] = t0
						t0 = 1
						mem8[a0 + x86_enc.XO_SCALE] = t0:32
						t0 = mem64[stack + frame.scr]
						mem64[a0 + x86_enc.XO_DISP] = t0
						a0 = ctx
						a1 = mem64[stack + frame.insn]
						a2 = line
						invoke ext_emit.emit_stmt
					else
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = t0
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
						a0 = ctx
						addr.near @a1, _mn_sbb
						a2 = dst1
						a2 += x86_enc.XR_GP64 << 8
						a3 = mem64[stack + frame.rb]
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
				end
				// mov dst2, 0 ; adc dst2, 0  (mov preserves CF!)
				a0 = ctx
				addr.near @a1, ext.ext_mn_mov
				a2 = dst2
				a2 += x86_enc.XR_GP64 << 8
				a3 = 0
				a4 = line
				invoke ext_emit._emit_x86_r_imm
				a0 = ctx
				addr.near @a1, _mn_adc
				a2 = dst2
				a2 += x86_enc.XR_GP64 << 8
				a3 = 0
				a4 = line
				invoke ext_emit._emit_x86_r_imm
			end

			.pa_done:
			a0 = ctx
			a1 = mem64[stack + frame.n1]
			a2 = line
			invoke ext_alias.al_write
			a0 = ctx
			a1 = mem64[stack + frame.n2]
			a2 = line
			invoke ext_alias.al_write
			goto .pa_ret

			.pa_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_pair
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.pa_ret:
		end
		ret
	end

// ---- 4. Memory Ordering Parser Helper ----
// _parse_ord(a0=ctx) -> r0 = 0(relaxed), 1(acquire), 2(release), 3(acq_rel), 4(seq_cst), -1(err)
contract _parse_ord
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_parse_ord:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, txt @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = a0
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				r0 = -1
				goto .po_ret
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				r0 = -1
				goto .po_ret
			end
			txt = mem64[r0 + sapphire.TK_TEXT]
			a0 = txt
			addr.near @a1, _kw_relaxed
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = 0
				goto .po_ret
			end
			a0 = txt
			addr.near @a1, _kw_acquire
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = 1
				goto .po_ret
			end
			a0 = txt
			addr.near @a1, _kw_release
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = 2
				goto .po_ret
			end
			a0 = txt
			addr.near @a1, _kw_acq_rel
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = 3
				goto .po_ret
			end
			a0 = txt
			addr.near @a1, _kw_seq_cst
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				r0 = 4
				goto .po_ret
			end
			r0 = -1
			.po_ret:
		end
		ret
	end

// ---- 5. Portable `fence acquire|release|seq_cst` ----
align 4
parse_fence:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, ord @ abi.s2, insn @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			line = a1
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke _parse_ord
			if r0 <=s 0 then
				goto .fn_err
			end
			ord = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				a0 = ctx
				addr.near @a1, ext.ext_mn_dmb
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				t0 = ext.EXT_A64_AOP_BARRIER
				mem16[a0 + a64_enc.AO_KIND] = t0:32
				mem64[a0 + a64_enc.AO_LINE] = line
				if ord == 1 then
					addr.near @t0, ext.ext_s_ishld
				else
					addr.near @t0, ext.ext_s_ish
				end
				mem64[a0 + a64_enc.AO_B] = t0
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				if ord == 4 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mfence
					a2 = line
					invoke _emit_x86_0
				end
			end
			goto .fn_ret
			.fn_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_fence
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.fn_ret:
		end
		ret
	end

// ---- 6. Portable `atomic.store32(addr, val, ord)` / `atomic.store64(addr, val, ord)` ----
align 4
parse_atomic_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, width @ abi.s2, raddr @ abi.s3, rval @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ord: u64), align 16
			ctx = a0
			line = a1
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .as_err
			end
			// Advance past `atomic` and `.`
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .as_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .as_err
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			addr.near @a1, _kw_store32
			invoke sys.streq
			if r0 ~= 0 then
				width = 4
			else
				a0 = ctx
				invoke ext_helpers.cur_tok
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, _kw_store64
				invoke sys.streq
				if r0 == 0 then
					goto .as_err
				end
				width = 8
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .as_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LPAREN then
				goto .as_err
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .as_err
			end
			raddr = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .as_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .as_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .as_err
			end
			rval = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .as_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .as_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke _parse_ord
			if r0 <s 0 then
				goto .as_err
			end
			if r0 == 1 then
				goto .as_err
			end
			if r0 == 3 then
				goto .as_err
			end
			mem64[stack + frame.ord] = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .as_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .as_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0 = mem64[stack + frame.ord]
				if t0 == 0 then
					addr.near @a1, ext.ext_mn_str
				else
					addr.near @a1, _mn_stlr
				end
				a0 = ctx
				if width == 4 then
					a2 = a64_enc.RCLS_W << 8
				else
					a2 = a64_enc.RCLS_X << 8
				end
				a2 |= rval
				a3 = raddr
				a4 = line
				invoke _emit_a64_mem
			else
				a0 = ctx
				addr.near @a1, ext.ext_mn_mov
				a2 = raddr
				a3 = rval
				a4 = width
				a5 = line
				a5 <<= 8
				invoke _emit_x86_mem_reg
				t0 = mem64[stack + frame.ord]
				if t0 == 4 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mfence
					a2 = line
					invoke _emit_x86_0
				end
			end
			goto .as_ret

			.as_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_atomic
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.as_ret:
		end
		ret
	end

// ---- 7. Portable `d = atomic.{load,xadd,xchg,cas}{32,64}(...)` ----
// parse_atomic_rhs(a0=ctx, a1=dname, a2=dreg, a3=line)
align 4
parse_atomic_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, dname @ abi.s1, dreg @ abi.s2, line @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(width: u64, raddr: u64, rarg1: u64, rarg2: u64, ord: u64, s1: u64, s2: u64, lbl_lp: u64, lbl_dn: u64, insn: u64), align 16
			ctx = a0
			dname = a1
			dreg = a2
			line = a3
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				goto .at_err
			end
			// Advance past `atomic` and `.`
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .at_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .at_err
			end
			t1 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.insn] = t1
			// kind: 0=load, 1=xadd, 2=xchg, 3=cas; width: 4 or 8
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_load32
			invoke sys.streq
			if r0 ~= 0 then
				kind = 0
				t0 = 4
				goto .at_op_ok
			end
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_load64
			invoke sys.streq
			if r0 ~= 0 then
				kind = 0
				t0 = 8
				goto .at_op_ok
			end
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_xadd32
			invoke sys.streq
			if r0 ~= 0 then
				kind = 1
				t0 = 4
				goto .at_op_ok
			end
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_xadd64
			invoke sys.streq
			if r0 ~= 0 then
				kind = 1
				t0 = 8
				goto .at_op_ok
			end
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_xchg32
			invoke sys.streq
			if r0 ~= 0 then
				kind = 2
				t0 = 4
				goto .at_op_ok
			end
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_xchg64
			invoke sys.streq
			if r0 ~= 0 then
				kind = 2
				t0 = 8
				goto .at_op_ok
			end
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_cas32
			invoke sys.streq
			if r0 ~= 0 then
				kind = 3
				t0 = 4
				goto .at_op_ok
			end
			a0 = mem64[stack + frame.insn]
			addr.near @a1, _kw_cas64
			invoke sys.streq
			if r0 ~= 0 then
				kind = 3
				t0 = 8
				goto .at_op_ok
			end
			goto .at_err

			.at_op_ok:
			mem64[stack + frame.width] = t0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .at_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LPAREN then
				goto .at_err
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv

			// Parse addr
			a0 = ctx
			a1 = line
			invoke _resolve_gp
			if r0 <s 0 then
				goto .at_err
			end
			mem64[stack + frame.raddr] = r0

			// If kind >= 1, parse `, arg1` (val or expected)
			if kind >=u 1 then
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .at_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .at_err
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				a1 = line
				invoke _resolve_gp
				if r0 <s 0 then
					goto .at_err
				end
				mem64[stack + frame.rarg1] = r0
			end

			// If kind == 3 (cas), parse `, desired`
			if kind == 3 then
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .at_err
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .at_err
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				a1 = line
				invoke _resolve_gp
				if r0 <s 0 then
					goto .at_err
				end
				mem64[stack + frame.rarg2] = r0
			end

			// Parse `, ord`
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .at_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .at_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke _parse_ord
			if r0 <s 0 then
				goto .at_err
			end
			if kind == 0 then
				if r0 == 2 then
					goto .at_err
				end
				if r0 == 3 then
					goto .at_err
				end
			end
			mem64[stack + frame.ord] = r0

			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .at_err
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .at_err
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			// ---- Emit ----
			t0 = mem64[state + sapphire.ST_ARCH]
			if kind == 0 then
				// atomic.load32/64
				if t0 == sapphire.ARCH_AARCH64 then
					t0 = mem64[stack + frame.ord]
					if t0 == 0 then
						addr.near @a1, ext.ext_mn_ldr
					else
						addr.near @a1, _mn_ldar
					end
					a0 = ctx
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						a2 = a64_enc.RCLS_W << 8
					else
						a2 = a64_enc.RCLS_X << 8
					end
					a2 |= dreg
					a3 = mem64[stack + frame.raddr]
					a4 = line
					invoke _emit_a64_mem
				else
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = dreg
					a3 = mem64[stack + frame.raddr]
					a4 = mem64[stack + frame.width]
					a5 = line
					invoke _emit_x86_reg_mem
				end
				goto .at_done
			end

			if t0 == sapphire.ARCH_AARCH64 then
				// AArch64 LL/SC for xadd (1), xchg (2), cas (3)
				// Pick 2 scratch regs s1, s2 distinct from {dreg, raddr, rarg1, rarg2}
				a0 = 1
				a0 <<= dreg
				t0 = 1
				t1 = mem64[stack + frame.raddr]
				t0 <<= t1
				a0 |= t0
				t0 = 1
				t1 = mem64[stack + frame.rarg1]
				t0 <<= t1
				a0 |= t0
				if kind == 3 then
					t0 = 1
					t1 = mem64[stack + frame.rarg2]
					t0 <<= t1
					a0 |= t0
				end
				mem64[stack + frame.insn] = a0
				invoke _pick_scratch
				mem64[stack + frame.s1] = r0
				t1 = r0
				t0 = 1
				t0 <<= t1
				a0 = mem64[stack + frame.insn]
				a0 |= t0
				invoke _pick_scratch
				mem64[stack + frame.s2] = r0

				// Save s1, s2 on stack
				a0 = ctx
				a1 = 1
				a2 = 16
				a3 = line
				invoke _emit_a64_sp_adj
				a0 = ctx
				a1 = 1
				a2 = mem64[stack + frame.s1]
				a3 = mem64[stack + frame.s2]
				a4 = line
				invoke _emit_a64_stp_ldp_sp

				a0 = ctx
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.lbl_lp] = r0
				a0 = ctx
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.lbl_dn] = r0

				// .lp:
				a0 = ctx
				a1 = mem64[stack + frame.lbl_lp]
				a2 = line
				invoke ext_emit.place_priv

				// ld[a]xr s1, [raddr]  (s1 holds old value so dreg==raddr/rarg1/rarg2 is safe!)
				t0 = mem64[stack + frame.ord]
				if t0 == 1 then
					addr.near @a1, _mn_ldaxr
				elseif t0 >=u 3 then
					addr.near @a1, _mn_ldaxr
				else
					addr.near @a1, _mn_ldxr
				end
				a0 = ctx
				t0 = mem64[stack + frame.width]
				if t0 == 4 then
					a2 = a64_enc.RCLS_W << 8
				else
					a2 = a64_enc.RCLS_X << 8
				end
				t0 = mem64[stack + frame.s1]
				a2 |= t0
				a3 = mem64[stack + frame.raddr]
				a4 = line
				invoke _emit_a64_mem

				if kind == 1 then
					// xadd: add s2, s1, rarg1 ; st[l]xr w<s2>, s2, [raddr] -> wait, status != val!
					// Use s2 as new_val, and we need status reg! Wait: after stxr, status is written.
					// Actually on AArch64, stxr wStatus, xNew, [xAddr] requires Status != New AND Status != Addr!
					// Let's check: we can pick s1=old, s2=new_val, OR for xadd: add s2, s1, rarg1; wait we need a 3rd reg?
					// NO! For xchg: new_val IS rarg1, so s1=old, s2=status!
					// For cas: new_val IS rarg2, so s1=old, s2=status!
					// For xadd: if we do `add s2, s1, rarg1`, we can't reuse s1 as status (we need old value in s1!).
					// So for xadd, if dreg != raddr && dreg != rarg1 we could put old in dreg and use s1=new, s2=status!
					// Even cleaner: store old in s1, compute new in s2, and wait — what if dreg == raddr?
					// Solution: for xadd, save old to dreg only at the end; we can temporarily compute new in s2 and use `dreg`? No, if dreg==raddr we can't clobber raddr inside the loop!
					// Easy: just pick 2 regs (s1=old, s2=status) and for xadd put `add s1, s1, rarg1` (s1 = new), then after loop `sub dreg, s1, rarg1`!
					// WAIT A SECOND! `add s1, s1, rarg1` -> `st[l]xr w<s2>, s1, [raddr]` -> `cbnz w<s2>, .lp` -> `sub dreg, s1, rarg1`!
					// Verify: modular 32/64-bit arithmetic: `(old + val) - val == old` ALWAYS (even on overflow!) and uses only 2 scratch regs s1, s2!
					a0 = ctx
					addr.near @a1, ext.ext_mn_add
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						t1 = a64_enc.RCLS_W << 8
					else
						t1 = a64_enc.RCLS_X << 8
					end
					a2 = mem64[stack + frame.s1]
					a2 |= t1
					a3 = a2
					a4 = mem64[stack + frame.rarg1]
					a4 |= t1
					a5 = line
					invoke ext_emit._emit_a64_3r
					// st[l]xr w<s2>, s1, [raddr]
					t0 = mem64[stack + frame.ord]
					if t0 >=u 2 then
						addr.near @a1, _mn_stlxr
					else
						addr.near @a1, _mn_stxr
					end
					a0 = ctx
					a2 = mem64[stack + frame.s2]
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						a3 = a64_enc.RCLS_W << 8
					else
						a3 = a64_enc.RCLS_X << 8
					end
					t0 = mem64[stack + frame.s1]
					a3 |= t0
					a4 = mem64[stack + frame.raddr]
					a5 = line
					invoke _emit_a64_stxr
				elseif kind == 2 then
					// xchg: st[l]xr w<s2>, rarg1, [raddr]
					t0 = mem64[stack + frame.ord]
					if t0 >=u 2 then
						addr.near @a1, _mn_stlxr
					else
						addr.near @a1, _mn_stxr
					end
					a0 = ctx
					a2 = mem64[stack + frame.s2]
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						a3 = a64_enc.RCLS_W << 8
					else
						a3 = a64_enc.RCLS_X << 8
					end
					t0 = mem64[stack + frame.rarg1]
					a3 |= t0
					a4 = mem64[stack + frame.raddr]
					a5 = line
					invoke _emit_a64_stxr
				else
					// cas: cmp s1, rarg1 ; b.ne .dn_fail ; st[l]xr w<s2>, rarg2, [raddr]
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						t1 = a64_enc.RCLS_W << 8
					else
						t1 = a64_enc.RCLS_X << 8
					end
					a2 = mem64[stack + frame.s1]
					a2 |= t1
					a3 = mem64[stack + frame.rarg1]
					a3 |= t1
					a4 = line
					invoke ext_emit._emit_a64_2r
					// b.ne .lbl_dn
					a0 = ctx
					addr.near @a1, ext.ext_mn_bne
					a2 = 1
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 = mem64[stack + frame.lbl_dn]
					a1 = line
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_priv_sym
					a1 := r0
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS
					a2 = line
					invoke ext_emit.aop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
					// st[l]xr w<s2>, rarg2, [raddr]
					t0 = mem64[stack + frame.ord]
					if t0 >=u 2 then
						addr.near @a1, _mn_stlxr
					else
						addr.near @a1, _mn_stxr
					end
					a0 = ctx
					a2 = mem64[stack + frame.s2]
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						a3 = a64_enc.RCLS_W << 8
					else
						a3 = a64_enc.RCLS_X << 8
					end
					t0 = mem64[stack + frame.rarg2]
					a3 |= t0
					a4 = mem64[stack + frame.raddr]
					a5 = line
					invoke _emit_a64_stxr
				end

				// cbnz w<s2>, .lp
				a0 = ctx
				addr.near @a1, _mn_cbnz
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = mem64[stack + frame.s2]
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.lbl_lp]
				a1 = line
				a2 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_priv_sym
				a1 := r0
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a2 = line
				invoke ext_emit.aop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt

				// .dn: (for cas mismatch, clrex)
				a0 = ctx
				a1 = mem64[stack + frame.lbl_dn]
				a2 = line
				invoke ext_emit.place_priv
				if kind == 3 then
					a0 = ctx
					addr.near @a1, _mn_clrex
					a2 = 0
					a3 = line
					invoke ext_emit.alloc_a64
					a1 := r0
					a0 = ctx
					a2 = line
					invoke ext_emit.emit_stmt
				end

				// Move result into dreg
				if kind == 1 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_sub
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						t1 = a64_enc.RCLS_W << 8
					else
						t1 = a64_enc.RCLS_X << 8
					end
					a2 = dreg
					a2 |= t1
					a3 = mem64[stack + frame.s1]
					a3 |= t1
					a4 = mem64[stack + frame.rarg1]
					a4 |= t1
					a5 = line
					invoke ext_emit._emit_a64_3r
				else
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					t0 = mem64[stack + frame.width]
					if t0 == 4 then
						t1 = a64_enc.RCLS_W << 8
					else
						t1 = a64_enc.RCLS_X << 8
					end
					a2 = dreg
					a2 |= t1
					a3 = mem64[stack + frame.s1]
					a3 |= t1
					a4 = line
					invoke ext_emit._emit_a64_2r
				end

				// Restore s1, s2 from stack
				a0 = ctx
				a1 = 0
				a2 = mem64[stack + frame.s1]
				a3 = mem64[stack + frame.s2]
				a4 = line
				invoke _emit_a64_stp_ldp_sp
				a0 = ctx
				a1 = 0
				a2 = 16
				a3 = line
				invoke _emit_a64_sp_adj
				goto .at_done
			end

			// ---- x86-64 RMW: xadd (1), xchg (2), cas (3) ----
			if kind <=u 2 then
				// xadd / xchg: if dreg != raddr, mov dreg, rarg1; [lock] xadd/xchg [raddr], dreg
				// else pick scratch s1 distinct from {dreg, raddr, rarg1}
				t0 = mem64[stack + frame.raddr]
				if dreg ~= t0 then
					t1 = mem64[stack + frame.rarg1]
					if dreg ~= t1 then
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = dreg
						a2 += x86_enc.XR_GP64 << 8
						a3 = t1
						a3 += x86_enc.XR_GP64 << 8
						a4 = line
						invoke ext_emit._emit_x86_2r
					end
					a0 = ctx
					if kind == 1 then
						addr.near @a1, _mn_xadd
						a5 = line
						a5 <<= 8
						a5 |= 1
					else
						addr.near @a1, _mn_xchg
						a5 = line
						a5 <<= 8
					end
					a2 = mem64[stack + frame.raddr]
					a3 = dreg
					a4 = mem64[stack + frame.width]
					invoke _emit_x86_mem_reg
				else
					a0 = 1
					a0 <<= dreg
					t0 = 1
					t1 = mem64[stack + frame.rarg1]
					t0 <<= t1
					a0 |= t0
					// avoid rsp(4)
					a0 |= 16
					invoke _pick_scratch
					mem64[stack + frame.s1] = r0
					a0 = ctx
					addr.near @a1, ext.ext_mn_push
					a2 = mem64[stack + frame.s1]
					a2 += x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = mem64[stack + frame.s1]
					a2 += x86_enc.XR_GP64 << 8
					a3 = mem64[stack + frame.rarg1]
					a3 += x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
					a0 = ctx
					if kind == 1 then
						addr.near @a1, _mn_xadd
						a5 = line
						a5 <<= 8
						a5 |= 1
					else
						addr.near @a1, _mn_xchg
						a5 = line
						a5 <<= 8
					end
					a2 = mem64[stack + frame.raddr]
					a3 = mem64[stack + frame.s1]
					a4 = mem64[stack + frame.width]
					invoke _emit_x86_mem_reg
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = dreg
					a2 += x86_enc.XR_GP64 << 8
					a3 = mem64[stack + frame.s1]
					a3 += x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
					a0 = ctx
					addr.near @a1, ext.ext_mn_pop
					a2 = mem64[stack + frame.s1]
					a2 += x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
			else
				// x86-64 cas: lock cmpxchg [raddr], rarg2  (rax = expected -> old)
				// If raddr == rax or rarg2 == rax, relocate into a saved scratch reg s1
				t0 = 0
				mem64[stack + frame.s1] = t0
				mem64[stack + frame.s2] = t0
				if dreg ~= ext.EXT_X86_RAX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_push
					a2 = x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
				// Avoid rax(0), rsp(4), dreg, raddr, rarg1, rarg2
				a0 = 17
				t0 = 1
				t0 <<= dreg
				a0 |= t0
				t0 = 1
				t1 = mem64[stack + frame.raddr]
				t0 <<= t1
				a0 |= t0
				t0 = 1
				t1 = mem64[stack + frame.rarg1]
				t0 <<= t1
				a0 |= t0
				t0 = 1
				t1 = mem64[stack + frame.rarg2]
				t0 <<= t1
				a0 |= t0
				mem64[stack + frame.insn] = a0

				t0 = mem64[stack + frame.raddr]
				if t0 == ext.EXT_X86_RAX then
					a0 = mem64[stack + frame.insn]
					invoke _pick_scratch
					mem64[stack + frame.s1] = r0
					t1 = 1
					t1 <<= r0
					t0 = mem64[stack + frame.insn]
					t0 |= t1
					mem64[stack + frame.insn] = t0
					a0 = ctx
					addr.near @a1, ext.ext_mn_push
					a2 = mem64[stack + frame.s1]
					a2 += x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = mem64[stack + frame.s1]
					a2 += x86_enc.XR_GP64 << 8
					a3 = x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
					t0 = mem64[stack + frame.s1]
					mem64[stack + frame.raddr] = t0
				end
				t0 = mem64[stack + frame.rarg2]
				if t0 == ext.EXT_X86_RAX then
					a0 = mem64[stack + frame.insn]
					invoke _pick_scratch
					mem64[stack + frame.s2] = r0
					a0 = ctx
					addr.near @a1, ext.ext_mn_push
					a2 = mem64[stack + frame.s2]
					a2 += x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = mem64[stack + frame.s2]
					a2 += x86_enc.XR_GP64 << 8
					a3 = x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
					t0 = mem64[stack + frame.s2]
					mem64[stack + frame.rarg2] = t0
				end
				t0 = mem64[stack + frame.rarg1]
				if t0 ~= ext.EXT_X86_RAX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = x86_enc.XR_GP64 << 8
					a3 = t0
					a3 += x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
				end
				a0 = ctx
				addr.near @a1, _mn_cmpxchg
				a2 = mem64[stack + frame.raddr]
				a3 = mem64[stack + frame.rarg2]
				a4 = mem64[stack + frame.width]
				a5 = line
				a5 <<= 8
				a5 |= 1
				invoke _emit_x86_mem_reg
				t0 = 0
				mem64[ctx + ext.EC_ALIAS_REFS] = t0
				if dreg ~= ext.EXT_X86_RAX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = dreg
					a2 += x86_enc.XR_GP64 << 8
					a3 = x86_enc.XR_GP64 << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
				end
				t0 = mem64[stack + frame.s2]
				if t0 ~= 0 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_pop
					a2 = t0
					a2 += x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
				t0 = mem64[stack + frame.s1]
				if t0 ~= 0 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_pop
					a2 = t0
					a2 += x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
				if dreg ~= ext.EXT_X86_RAX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_pop
					a2 = x86_enc.XR_GP64 << 8
					a3 = line
					invoke ext_emit._emit_x86_1r
				end
			end

			.at_done:
			a0 = ctx
			a1 = dname
			a2 = line
			invoke ext_alias.al_write
			goto .at_ret

			.at_err:
			a0 = ctx
			a1 = line
			addr.near @a2, _m_bad_atomic
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.at_ret:
		end
		ret
	end

// ---- Tables & Strings ----
_a64_cc_tbl:
	byte 0, 1, 3, 9, 8, 2, 11, 13, 12, 10
align 8
_x64_cmov_tbl:
	qword _mn_cmove - _x64_cmov_tbl, _mn_cmovne - _x64_cmov_tbl
	qword _mn_cmovb - _x64_cmov_tbl, _mn_cmovbe - _x64_cmov_tbl
	qword _mn_cmova - _x64_cmov_tbl, _mn_cmovae - _x64_cmov_tbl
	qword _mn_cmovl - _x64_cmov_tbl, _mn_cmovle - _x64_cmov_tbl
	qword _mn_cmovg - _x64_cmov_tbl, _mn_cmovge - _x64_cmov_tbl
_x64_cmov_inv_tbl:
	qword _mn_cmovne - _x64_cmov_inv_tbl, _mn_cmove - _x64_cmov_inv_tbl
	qword _mn_cmovae - _x64_cmov_inv_tbl, _mn_cmova - _x64_cmov_inv_tbl
	qword _mn_cmovbe - _x64_cmov_inv_tbl, _mn_cmovb - _x64_cmov_inv_tbl
	qword _mn_cmovge - _x64_cmov_inv_tbl, _mn_cmovg - _x64_cmov_inv_tbl
	qword _mn_cmovle - _x64_cmov_inv_tbl, _mn_cmovl - _x64_cmov_inv_tbl

_mn_csel:    byte "csel", 0
_mn_smulh:   byte "smulh", 0
_mn_adcs:    byte "adcs", 0
_mn_sbcs:    byte "sbcs", 0
_mn_stp:     byte "stp", 0
_mn_ldp:     byte "ldp", 0
_mn_ldar:    byte "ldar", 0
_mn_stlr:    byte "stlr", 0
_mn_ldxr:    byte "ldxr", 0
_mn_ldaxr:   byte "ldaxr", 0
_mn_stxr:    byte "stxr", 0
_mn_stlxr:   byte "stlxr", 0
_mn_cbnz:    byte "cbnz", 0
_mn_clrex:   byte "clrex", 0
_mn_cmc:     byte "cmc", 0
_mn_adc:     byte "adc", 0
_mn_sbb:     byte "sbb", 0
_mn_xadd:    byte "xadd", 0
_mn_xchg:    byte "xchg", 0
_mn_cmpxchg: byte "cmpxchg", 0
_mn_cmove:   byte "cmove", 0
_mn_cmovne:  byte "cmovne", 0
_mn_cmovb:   byte "cmovb", 0
_mn_cmovbe:  byte "cmovbe", 0
_mn_cmova:   byte "cmova", 0
_mn_cmovae:  byte "cmovae", 0
_mn_cmovl:   byte "cmovl", 0
_mn_cmovle:  byte "cmovle", 0
_mn_cmovg:   byte "cmovg", 0
_mn_cmovge:  byte "cmovge", 0

kw_select:   byte "select", 0
kw_smulh:    byte "smulh", 0
kw_fence:    byte "fence", 0
kw_atomic:   byte "atomic", 0
_kw_umul128: byte "umul128", 0
_kw_addc:    byte "addc", 0
_kw_subb:    byte "subb", 0
_kw_relaxed: byte "relaxed", 0
_kw_acquire: byte "acquire", 0
_kw_release: byte "release", 0
_kw_acq_rel: byte "acq_rel", 0
_kw_seq_cst: byte "seq_cst", 0
_kw_load32:  byte "load32", 0
_kw_load64:  byte "load64", 0
_kw_store32: byte "store32", 0
_kw_store64: byte "store64", 0
_kw_xadd32:  byte "xadd32", 0
_kw_xadd64:  byte "xadd64", 0
_kw_xchg32:  byte "xchg32", 0
_kw_xchg64:  byte "xchg64", 0
_kw_cas32:   byte "cas32", 0
_kw_cas64:   byte "cas64", 0

_m_bad_select: byte "invalid select(...) syntax; expected select(cond, a, b) or select(x <cmp> y, a, b)", 0
_m_bad_smulh:  byte "invalid smulh(a, b) syntax; expected 64-bit GP registers", 0
_m_bad_pair:   byte "invalid pair assignment; expected lo, hi = umul128(a, b) | addc(a, b, cin) | subb(a, b, bin)", 0
_m_pair_alias: byte "pair assignment destinations must be distinct physical registers", 0
_m_bad_fence:  byte "invalid fence ordering; expected acquire, release, or seq_cst", 0
_m_bad_atomic: byte "invalid atomic operation syntax or memory ordering", 0
align 4
