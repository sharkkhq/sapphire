// Portable contracts

contract emit_fuzz_edge
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end
contract xop_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.arg4, flags
	stack_max 0
	stack_net 0
end
contract xop_mem
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract xop_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg4, flags
	stack_max 0
	stack_net 0
end
contract aop_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.arg4, flags
	stack_max 0
	stack_net 0
end
contract aop_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg4, flags
	stack_max 0
	stack_net 0
end
contract emit_stmt
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract alloc_x86
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract alloc_a64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract aop_mem
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract emit_mov_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract emit_copy
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_alu_rr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_alu_re
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_alu_ri
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract emit_shift_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract emit_unary
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_extend
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_bitop
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract emit_rot
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract emit_umulh
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract _emit_x86_1r
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract _emit_x86_2r
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract _emit_x86_r_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract _emit_x86_jcc_priv
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract _emit_a64_2r
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract _emit_a64_3r
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract emit_fpop
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract emit_load
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_store
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_jump_expr
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract emit_jump_priv
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract emit_false_branch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract emit_true_branch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract emit_direct_match_br
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract new_priv
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract place_priv
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// emit_stmt_helper(a0=ctx, a1=insn_ptr, a2=line) -> r0=Stmt*
emit_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		mem64[a0 + ext.EC_LAST_TERM] = t0
		t1 = mem64[a0 + ext.EC_ALIAS_REFS]
		t1 <<= sapphire.SNF_ALIAS_REFS_SHIFT
		t0 = mem64[a0 + ext.EC_ALIAS_FIRST]
		t0 <<= sapphire.SNF_ALIAS_FIRST_SHIFT
		t1 |= t0
		a5 = a2
		a4 = mem64[a0 + ext.EC_FILE]
		a3 = mem64[a0 + ext.EC_BITS]
		a2 = mem64[a0 + ext.EC_SCOPE_PTR]
		a2 = mem64[a2]
		t0 = mem64[a0 + ext.EC_MOD]
		a0 = a1
		a1 = t0
		if t1 == 0 then
			tail_invoke core.emit_insn_stmt
		end
		frame save abi.lr, locals(operands: u64), align 16
			mem64[stack + frame.operands] = t1
			invoke core.emit_insn_stmt
			t0 = mem64[r0 + sapphire.SN_FLAGS]
			t1 = mem64[stack + frame.operands]
			t0 |= t1
			mem64[r0 + sapphire.SN_FLAGS] = t0
		end
		ret
	end

// alloc_x86(a0=ctx, a1=mnem, a2=nops, a3=line) -> r0=X86Insn*
alloc_x86:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, mnem @ abi.s1, nops @ abi.s2, line @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			mnem = a1
			nops = a2
			line = a3
			a0 = x86_enc.XO_SIZE
			a0 *= nops
			a0 += x86_enc.XI_OPS
			invoke sys.alloc
			mem64[r0 + x86_enc.XI_MNEM] = mnem
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[r0 + x86_enc.XI_FILE] = t0
			mem64[r0 + x86_enc.XI_LINE] = line
			mem8[r0 + x86_enc.XI_NOPS] = nops:32
		end
		ret
	end

// alloc_a64(a0=ctx, a1=mnem, a2=nops, a3=line) -> r0=A64Insn*
alloc_a64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, mnem @ abi.s1, nops @ abi.s2, line @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			mnem = a1
			nops = a2
			line = a3
			a0 = a64_enc.AO_SIZE
			a0 *= nops
			a0 += a64_enc.AI_OPS
			invoke sys.alloc
			mem64[r0 + a64_enc.AI_MNEM] = mnem
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[r0 + a64_enc.AI_FILE] = t0
			mem64[r0 + a64_enc.AI_LINE] = line
			mem64[r0 + a64_enc.AI_NOPS] = nops
		end
		ret
	end

// Set X86Op at a0 to GP reg: a1=cls, a2=num, a3=line
xop_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4
		a4 = x86_enc.XOP_REG
		mem8[a0 + x86_enc.XO_KIND] = a4:32
		mem64[a0 + x86_enc.XO_LINE] = a3
		mem8[a0 + x86_enc.XO_RCLS] = a1:32
		mem8[a0 + x86_enc.XO_RNUM] = a2:32
		ret
	end

// Set X86Op at a0 to [base64 + idx*scale + disp] mem from a1=ExtMemArgs*
xop_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = x86_enc.XOP_MEM
		mem8[a0 + x86_enc.XO_KIND] = t0:32
		t0 = mem64[a1 + ext.EMA_LINE]
		mem64[a0 + x86_enc.XO_LINE] = t0
		t0 = mem64[a1 + ext.EMA_WIDTH]
		mem8[a0 + x86_enc.XO_SZHINT] = t0:32
		t0 = -1
		mem8[a0 + x86_enc.XO_RCLS] = t0:32
		t0 = 0
		mem8[a0 + x86_enc.XO_RNUM] = t0:32
		t0 = x86_enc.XR_GP64
		mem64[a0 + x86_enc.XO_BASE_CLS] = t0
		t1 = mem64[a1 + ext.EMA_BASE]
		mem64[a0 + x86_enc.XO_BASE_NUM] = t1
		a2 = mem64[a1 + ext.EMA_IDX_REG]
		a3 = mem64[a1 + ext.EMA_OFF_EXPR]
		if a2 >=s 0 then
			mem8[a0 + x86_enc.XO_IDX_CLS] = t0:32
			mem8[a0 + x86_enc.XO_IDX_NUM] = a2:32
			t1 = mem64[a1 + ext.EMA_SCALE_SIGN]
			t1 &= 0xFF
			mem8[a0 + x86_enc.XO_SCALE] = t1:32
			mem64[a0 + x86_enc.XO_DISP] = a3
		else
			t1 = 1
			mem8[a0 + x86_enc.XO_SCALE] = t1:32
			mem64[a0 + x86_enc.XO_DISP] = a3
		end
		ret
	end

// Set X86Op at a0 to imm: a1=Expr*, a2=line
xop_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a4 @ abi.arg4
		a4 = x86_enc.XOP_IMM
		mem8[a0 + x86_enc.XO_KIND] = a4:32
		mem64[a0 + x86_enc.XO_LINE] = a2
		mem64[a0 + x86_enc.XO_BASE_CLS] = a1
		ret
	end

// Set A64Op at a0 to reg: a1=cls, a2=num, a3=line
aop_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4
		a4 = a64_enc.AOP_REG
		mem16[a0 + a64_enc.AO_KIND] = a4:32
		mem64[a0 + a64_enc.AO_LINE] = a3
		mem16[a0 + a64_enc.AO_A] = a1:32
		mem64[a0 + a64_enc.AO_B] = a2
		ret
	end

// Set A64Op at a0 to [base, #off] or [base, idx, lsl #log2(scale)] from a1=ExtMemArgs*
aop_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, r0 @ abi.ret0
		let op @ abi.s0
		frame save abi.lr, abi.s0, align 16
			op = a0
			t0 = a64_enc.AOP_MEM
			mem16[op + a64_enc.AO_KIND] = t0:32
			a2 = mem64[a1 + ext.EMA_LINE]
			mem64[op + a64_enc.AO_LINE] = a2
			t0 = 0
			mem16[op + a64_enc.AO_A] = t0:32
			t0 = mem64[a1 + ext.EMA_BASE]
			mem64[op + a64_enc.AO_B] = t0
			a4 = mem64[a1 + ext.EMA_IDX_REG]
			if a4 >=s 0 then
				t0 = a64_enc.AMEM_REG
				mem16[op + a64_enc.AO_A] = t0:32
				t0 = a64_enc.RCLS_X
				mem16[op + a64_enc.AO_C] = t0:32
				mem8[op + a64_enc.AO_D] = a4:32
				a5 = mem64[a1 + ext.EMA_SCALE_SIGN]
				a5 &= 0xFF
				if a5 >s 1 then
					t0 = a64_enc.AMOD_LSL
					mem8[op + a64_enc.AO_F] = t0:32
					a0 = 1
					if a5 == 4 then
						a0 = 2
					elseif a5 == 8 then
						a0 = 3
					end
					a3 = mem64[a1 + ext.EMA_CTX]
					a3 = mem64[a3 + ext.EC_FILE]
					a1 = 0
					invoke expr.make_int
					mem64[op + a64_enc.AO_G] = r0
				end
			else
				t0 = mem64[a1 + ext.EMA_OFF_EXPR]
				mem64[op + a64_enc.AO_E] = t0
			end
		end
		ret
	end

// Set A64Op at a0 to imm: a1=Expr*, a2=line
aop_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a4 @ abi.arg4
		a4 = a64_enc.AOP_IMM
		mem16[a0 + a64_enc.AO_KIND] = a4:32
		mem64[a0 + a64_enc.AO_LINE] = a2
		mem64[a0 + a64_enc.AO_E] = a1
		ret
	end

// ---- Semantic Instruction Emitters (arch-dispatched) ----

// emit_mov_imm(a0=ctx, a1=dst, a2=expr_ptr, a3=line) -> r0=x86_insn_or_0 (non-zero when x86-64 64-bit mov may narrow via PCHK_K_MOV)
emit_mov_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dst @ abi.s1, expr_p @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(use_r32: u64), align 16
			ctx = a0
			dst = a1
			expr_p = a2
			line = a3
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				t0 = mem64[ctx + ext.EC_W32]
				mem64[stack + frame.use_r32] = t0
				if t0 == 0 then
					a0 = ctx
					a1 = expr_p
					invoke ext_helpers.try_eval_port_int_quiet
					if a2 ~= 0 then
						if a1 == 0 then
							t0 = r0
							t0 >>= 32
							if t0 == 0 then
								t0 = 1
								mem64[stack + frame.use_r32] = t0
							end
						end
					end
				end
				a0 = ctx
				addr.near @a1, ext.ext_mn_mov
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				t0 = mem64[stack + frame.use_r32]
				if t0 ~= 0 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = dst
				a3 = line
				invoke xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = expr_p
				a2 = line
				invoke xop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
				t0 = mem64[ctx + ext.EC_W32]
				if t0 == 0 then
					r0 = insn
				else
					r0 = 0
				end
			else
				addr.near @a1, ext.ext_mn_mov
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = expr_p
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
				r0 = 0
			end
		end
		ret
	end

// emit_copy(a0=ctx, a1=dst, a2=src, a3=line)
emit_copy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dst @ abi.s1, src @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			dst = a1
			src = a2
			line = a3
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_mov
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = dst
				a3 = line
				invoke xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = src
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
			else
				addr.near @a1, ext.ext_mn_mov
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = src
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
			end
		end
		ret
	end

// emit_alu_rr(a0=ctx, a1=op_tok_kind, a2=dst, a3=src, a4=line)
// op_tok_kind: PLUS, MINUS, STAR, AMP, PIPE, TILDE(xor)
emit_alu_rr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, src @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
			ctx = a0
			op = a1
			dst = a2
			src = a3
			line = a4
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				match op
					when sapphire.TOK_PLUS then
						addr.near @a1, ext.ext_mn_add
					when sapphire.TOK_MINUS then
						addr.near @a1, ext.ext_mn_sub
					when sapphire.TOK_STAR then
						addr.near @a1, ext.ext_mn_imul
					when sapphire.TOK_AMP then
						addr.near @a1, ext.ext_mn_and
					when sapphire.TOK_PIPE then
						addr.near @a1, ext.ext_mn_or
					else
						addr.near @a1, ext.ext_mn_xor
				end
				a0 = ctx
				a2 = 2
				a3 = line
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = dst
				a3 = line
				invoke xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = src
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			else
				match op
					when sapphire.TOK_PLUS then
						addr.near @a1, ext.ext_mn_add
					when sapphire.TOK_MINUS then
						addr.near @a1, ext.ext_mn_sub
					when sapphire.TOK_STAR then
						addr.near @a1, ext.ext_mn_mul
					when sapphire.TOK_AMP then
						addr.near @a1, ext.ext_mn_and
					when sapphire.TOK_PIPE then
						addr.near @a1, ext.ext_mn_orr
					else
						addr.near @a1, ext.ext_mn_eor
				end
				a0 = ctx
				a2 = 3
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = src
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			end
		end
		ret
	end

// emit_alu_re(a0=ctx, a1=op_tok_kind, a2=dst, a3=imm_expr, a4=line) -> r0=imm_slot_ptr
emit_alu_re:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, imm_e @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64, slot: u64), align 16
			ctx = a0
			op = a1
			dst = a2
			imm_e = a3
			line = a4
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if op == sapphire.TOK_STAR then
					a0 = ctx
					addr.near @a1, ext.ext_mn_imul
					a2 = 3
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					t0 = mem64[ctx + ext.EC_W32]
					if t0 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = dst
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					t0 = mem64[ctx + ext.EC_W32]
					if t0 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = dst
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + (2 * x86_enc.XO_SIZE)
					a1 = imm_e
					a2 = line
					invoke xop_imm
					t0 = mem64[stack + frame.insn]
					t0 += x86_enc.XI_OPS + (2 * x86_enc.XO_SIZE) + x86_enc.XO_BASE_CLS
					mem64[stack + frame.slot] = t0
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
					r0 = mem64[stack + frame.slot]
					goto .done
				end
				match op
					when sapphire.TOK_PLUS then
						addr.near @a1, ext.ext_mn_add
					when sapphire.TOK_MINUS then
						addr.near @a1, ext.ext_mn_sub
					when sapphire.TOK_AMP then
						addr.near @a1, ext.ext_mn_and
					when sapphire.TOK_PIPE then
						addr.near @a1, ext.ext_mn_or
					when sapphire.TOK_TILDE then
						addr.near @a1, ext.ext_mn_xor
					when sapphire.TOK_SHL then
						addr.near @a1, ext.ext_mn_shl
					when sapphire.TOK_SHR then
						addr.near @a1, ext.ext_mn_shr
					else
						addr.near @a1, ext.ext_mn_sar
				end
				a0 = ctx
				a2 = 2
				a3 = line
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = dst
				a3 = line
				invoke xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = imm_e
				a2 = line
				invoke xop_imm
				t0 = mem64[stack + frame.insn]
				t0 += x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS
				mem64[stack + frame.slot] = t0
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
				r0 = mem64[stack + frame.slot]
			else
				match op
					when sapphire.TOK_PLUS then
						addr.near @a1, ext.ext_mn_add
					when sapphire.TOK_MINUS then
						addr.near @a1, ext.ext_mn_sub
					when sapphire.TOK_AMP then
						addr.near @a1, ext.ext_mn_and
					when sapphire.TOK_PIPE then
						addr.near @a1, ext.ext_mn_orr
					when sapphire.TOK_TILDE then
						addr.near @a1, ext.ext_mn_eor
					when sapphire.TOK_SHL then
						addr.near @a1, ext.ext_mn_lsl
					when sapphire.TOK_SHR then
						addr.near @a1, ext.ext_mn_lsr
					else
						addr.near @a1, ext.ext_mn_asr
				end
				a0 = ctx
				a2 = 3
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = imm_e
				a2 = line
				invoke aop_imm
				t0 = mem64[stack + frame.insn]
				t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE + a64_enc.AO_E
				mem64[stack + frame.slot] = t0
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
				r0 = mem64[stack + frame.slot]
			end
			.done:
		end
		ret
	end

// emit_alu_ri(a0=ctx, a1=op_tok_kind, a2=dst, a3=imm_u64, a4=line) -> r0=imm_slot_ptr
emit_alu_ri:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, imm @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			op = a1
			dst = a2
			imm = a3
			line = a4
			a0 = imm
			a1 = 0
			a2 = line
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_int
			a3 = r0
			a0 = ctx
			a1 = op
			a2 = dst
			a4 = line
			invoke emit_alu_re
		end
		ret
	end

// emit_shift_reg(a0=ctx, a1=op_tok_kind, a2=dst, a3=count_reg, a4=line)
// Variable shift by low width bits of count_reg. Preserves all registers except dst
// and (on x86-64) flags.
emit_shift_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let a5 @ abi.arg5
		let t0 @ abi.t0
		let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, cnt @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(shmnem: u64, shift_cls: u64), align 16
			ctx = a0
			op = a1
			dst = a2
			cnt = a3
			line = a4
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				match op
					when sapphire.TOK_SHL then
						addr.near @a1, ext.ext_mn_lsl
					when sapphire.TOK_SHR then
						addr.near @a1, ext.ext_mn_lsr
					else
						addr.near @a1, ext.ext_mn_asr
				end
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					t0 = a64_enc.RCLS_W
				else
					t0 = a64_enc.RCLS_X
				end
				t0 <<= 8
				a0 = ctx
				a2 = dst
				a2 |= t0
				a3 = dst
				a3 |= t0
				a4 = cnt
				a4 |= t0
				a5 = line
				invoke _emit_a64_3r
				goto .esr_ret
			end
			match op
				when sapphire.TOK_SHL then
					addr.near @t0, ext.ext_mn_shl
				when sapphire.TOK_SHR then
					addr.near @t0, ext.ext_mn_shr
				else
					addr.near @t0, ext.ext_mn_sar
			end
			mem64[stack + frame.shmnem] = t0
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				t0 = x86_enc.XR_GP32
			else
				t0 = x86_enc.XR_GP64
			end
			mem64[stack + frame.shift_cls] = t0
			// CL already holds the count, or a single slot preserves whichever
			// register must temporarily give way to CL. Keep a full-width save
			// even for :32 shifts so the count register's high half survives.
			op = dst
			if cnt ~= ext.EXT_X86_RCX then
				a0 = ctx
				addr.near @a1, ext.ext_mn_push
				a2 = x86_enc.XR_GP64 << 8
				if dst == ext.EXT_X86_RCX then
					a2 |= cnt
					op = cnt
				else
					a2 |= ext.EXT_X86_RCX
				end
				a3 = line
				invoke _emit_x86_1r
				a0 = ctx
				if dst == ext.EXT_X86_RCX then
					addr.near @a1, ext.ext_mn_xchg
				else
					addr.near @a1, ext.ext_mn_mov
				end
				a2 = (x86_enc.XR_GP64 << 8) | ext.EXT_X86_RCX
				a3 = x86_enc.XR_GP64 << 8
				a3 |= cnt
				a4 = line
				invoke _emit_x86_2r
			end
			a0 = ctx
			a1 = mem64[stack + frame.shmnem]
			a2 = mem64[stack + frame.shift_cls]
			a2 <<= 8
			a2 |= op
			a3 = (x86_enc.XR_GP8 << 8) | ext.EXT_X86_CL
			a4 = line
			invoke _emit_x86_2r
			if cnt ~= ext.EXT_X86_RCX then
				if dst == ext.EXT_X86_RCX then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = mem64[stack + frame.shift_cls]
					a2 <<= 8
					a3 = a2
					a2 |= ext.EXT_X86_RCX
					a3 |= cnt
					a4 = line
					invoke _emit_x86_2r
				else
					cnt = ext.EXT_X86_RCX
				end
				a0 = ctx
				addr.near @a1, ext.ext_mn_pop
				a2 = x86_enc.XR_GP64 << 8
				a2 |= cnt
				a3 = line
				invoke _emit_x86_1r
			end
			.esr_ret:
		end
		ret
	end

// emit_unary(a0=ctx, a1=op_tok(MINUS|TILDE), a2=dst, a3=line)
emit_unary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			op = a1
			dst = a2
			line = a3
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if op == sapphire.TOK_MINUS then
					addr.near @a1, ext.ext_mn_neg
				else
					addr.near @a1, ext.ext_mn_not
				end
				a0 = ctx
				a2 = 1
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = dst
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
			else
				if op == sapphire.TOK_MINUS then
					addr.near @a1, ext.ext_mn_neg
				else
					addr.near @a1, ext.ext_mn_mvn
				end
				a0 = ctx
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				t0 = mem64[ctx + ext.EC_W32]
				if t0 ~= 0 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
			end
		end
		ret
	end

// emit_extend(a0=ctx, a1=dst, a2=src, a3=width(8/16/32), a4=is_signed(0/1), a5=line)
emit_extend:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dst @ abi.s1, src @ abi.s2, width @ abi.s3, is_sgn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, insn: u64), align 16
			ctx = a0
			dst = a1
			src = a2
			width = a3
			is_sgn = a4
			mem64[stack + frame.line] = a5

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if is_sgn == 0 then
					addr.near @a1, ext.ext_mn_movzx
				elseif width == 32 then
					addr.near @a1, ext.ext_mn_movsxd
				else
					addr.near @a1, ext.ext_mn_movsx
				end
				a0 = ctx
				a2 = 2
				a3 = mem64[stack + frame.line]
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a1 = x86_enc.XR_GP32
				if is_sgn ~= 0 then
					t0 = mem64[ctx + ext.EC_W32]
					if t0 == 0 then
						a1 = x86_enc.XR_GP64
					end
				end
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke xop_reg
				if width == 8 then
					a1 = x86_enc.XR_GP8
				elseif width == 16 then
					a1 = x86_enc.XR_GP16
				else
					a1 = x86_enc.XR_GP32
				end
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a2 = src
				a3 = mem64[stack + frame.line]
				invoke xop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = mem64[stack + frame.line]
				invoke emit_stmt
			else
				if is_sgn == 0 then
					if width == 8 then
						addr.near @a1, ext.ext_mn_uxtb
					else
						addr.near @a1, ext.ext_mn_uxth
					end
				elseif width == 8 then
					addr.near @a1, ext.ext_mn_sxtb
				elseif width == 16 then
					addr.near @a1, ext.ext_mn_sxth
				else
					addr.near @a1, ext.ext_mn_sxtw
				end
				a0 = ctx
				a2 = 2
				a3 = mem64[stack + frame.line]
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a1 = a64_enc.RCLS_W
				if is_sgn ~= 0 then
					t0 = mem64[ctx + ext.EC_W32]
					if t0 == 0 then
						a1 = a64_enc.RCLS_X
					end
				end
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_W
				a2 = src
				a3 = mem64[stack + frame.line]
				invoke aop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = mem64[stack + frame.line]
				invoke emit_stmt
			end
		end
		ret
	end

// emit_bitop(a0=ctx, a1=dst, a2=src, a3=kind(BOP_BSWAP16..BOP_POPCNT64), a4=line)
emit_bitop:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dst @ abi.s1, src @ abi.s2, kind @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64, rcls: u64), align 16
			ctx = a0
			dst = a1
			src = a2
			kind = a3
			line = a4

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if kind == ext.BOP_BSWAP16 then
					// movzx dst32, src16 ; rol dst16, 8
					a0 = ctx
					addr.near @a1, ext.ext_mn_movzx
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = x86_enc.XR_GP32
					a2 = dst
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = x86_enc.XR_GP16
					a2 = src
					a3 = line
					invoke xop_reg
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt

					a0 = 8
					a1 = 0
					a2 = line
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					mem64[stack + frame.rcls] = r0
					a0 = ctx
					addr.near @a1, ext.ext_mn_rol
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = x86_enc.XR_GP16
					a2 = dst
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = mem64[stack + frame.rcls]
					a2 = line
					invoke xop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
					goto .ret
				end
				if kind == ext.BOP_BSWAP32 then
					t0 = x86_enc.XR_GP32
					goto .x_bswap
				end
				if kind == ext.BOP_BSWAP64 then
					t0 = x86_enc.XR_GP64
					.x_bswap:
					mem64[stack + frame.rcls] = t0
					if dst ~= src then
						a0 = ctx
						addr.near @a1, ext.ext_mn_mov
						a2 = 2
						a3 = line
						invoke alloc_x86
						mem64[stack + frame.insn] = r0
						a0 := r0
						a0 += x86_enc.XI_OPS
						a1 = mem64[stack + frame.rcls]
						a2 = dst
						a3 = line
						invoke xop_reg
						a0 = mem64[stack + frame.insn]
						a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
						a1 = mem64[stack + frame.rcls]
						a2 = src
						a3 = line
						invoke xop_reg
						a0 = ctx
						a1 = mem64[stack + frame.insn]
						a2 = line
						invoke emit_stmt
					end
					a0 = ctx
					addr.near @a1, ext.ext_mn_bswap
					a2 = 1
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = mem64[stack + frame.rcls]
					a2 = dst
					a3 = line
					invoke xop_reg
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
					goto .ret
				end
				// clz/ctz/popcnt 32/64 on x86-64: 2-op lzcnt/tzcnt/popcnt dst, src
				match kind
					when ext.BOP_CLZ32 then
						t0 = x86_enc.XR_GP32
						addr.near @a1, ext.ext_mn_lzcnt
					when ext.BOP_CLZ64 then
						t0 = x86_enc.XR_GP64
						addr.near @a1, ext.ext_mn_lzcnt
					when ext.BOP_CTZ32 then
						t0 = x86_enc.XR_GP32
						addr.near @a1, ext.ext_mn_tzcnt
					when ext.BOP_CTZ64 then
						t0 = x86_enc.XR_GP64
						addr.near @a1, ext.ext_mn_tzcnt
					when ext.BOP_POPCNT32 then
						t0 = x86_enc.XR_GP32
						addr.near @a1, ext.ext_mn_popcnt
					else
						t0 = x86_enc.XR_GP64
						addr.near @a1, ext.ext_mn_popcnt
				end
				mem64[stack + frame.rcls] = t0
				a0 = ctx
				a2 = 2
				a3 = line
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = mem64[stack + frame.rcls]
				a2 = dst
				a3 = line
				invoke xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = mem64[stack + frame.rcls]
				a2 = src
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
				goto .ret
			end

			// AArch64 lowering
			if kind == ext.BOP_BSWAP16 then
				// rev16 Wd, Ws ; uxth Wd, Wd
				a0 = ctx
				addr.near @a1, ext.ext_mn_rev16
				a2 = 2
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_W
				a2 = src
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_uxth
				a2 = 2
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_W
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
				goto .ret
			end

			if kind == ext.BOP_POPCNT32 then
				goto .a64_popcnt
			end
			if kind == ext.BOP_POPCNT64 then
				.a64_popcnt:
				// fmov s16/d16, Ws/Xs ; cnt v16.8b, v16.8b ; addv b16, v16.8b ; umov Wd, v16.b[0]
				a0 = ctx
				addr.near @a1, ext.ext_mn_fmov
				a2 = 2
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				if kind == ext.BOP_POPCNT32 then
					a1 = ext.EXT_A64_RCLS_S
				else
					a1 = ext.EXT_A64_RCLS_D
				end
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				if kind == ext.BOP_POPCNT32 then
					a1 = a64_enc.RCLS_W
				else
					a1 = a64_enc.RCLS_X
				end
				a2 = src
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_cnt
				a2 = 2
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = ext.EXT_A64_RCLS_V
				a2 = 16
				a3 = line
				invoke aop_reg
				t0 = ext.EXT_A64_ARR_8B
				mem16[a0 + a64_enc.AO_C] = t0:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = ext.EXT_A64_RCLS_V
				a2 = 16
				a3 = line
				invoke aop_reg
				t0 = ext.EXT_A64_ARR_8B
				mem16[a0 + a64_enc.AO_C] = t0:32
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_addv
				a2 = 2
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = ext.EXT_A64_RCLS_B
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = ext.EXT_A64_RCLS_V
				a2 = 16
				a3 = line
				invoke aop_reg
				t0 = ext.EXT_A64_ARR_8B
				mem16[a0 + a64_enc.AO_C] = t0:32
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_umov
				a2 = 2
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = ext.EXT_A64_RCLS_V
				a2 = 16
				a3 = line
				invoke aop_reg
				t0 = 1
				mem8[a0 + a64_enc.AO_D] = t0:32
				t0 = 0
				mem64[a0 + a64_enc.AO_E] = t0
				mem8[a0 + a64_enc.AO_F] = t0:32
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
				goto .ret
			end

			// bswap32/64, clz32/64, ctz32/64 on AArch64
			if kind == ext.BOP_BSWAP32 then
				t0 = a64_enc.RCLS_W
				addr.near @a1, ext.ext_mn_rev
			elseif kind == ext.BOP_BSWAP64 then
				t0 = a64_enc.RCLS_X
				addr.near @a1, ext.ext_mn_rev
			elseif kind == ext.BOP_CLZ32 then
				t0 = a64_enc.RCLS_W
				addr.near @a1, ext.ext_mn_clz
			elseif kind == ext.BOP_CLZ64 then
				t0 = a64_enc.RCLS_X
				addr.near @a1, ext.ext_mn_clz
			elseif kind == ext.BOP_CTZ32 then
				t0 = a64_enc.RCLS_W
				addr.near @a1, ext.ext_mn_rbit
			else
				t0 = a64_enc.RCLS_X
				addr.near @a1, ext.ext_mn_rbit
			end
			mem64[stack + frame.rcls] = t0
			a0 = ctx
			a2 = 2
			a3 = line
			invoke alloc_a64
			mem64[stack + frame.insn] = r0
			a0 := r0
			a0 += a64_enc.AI_OPS
			a1 = mem64[stack + frame.rcls]
			a2 = dst
			a3 = line
			invoke aop_reg
			a0 = mem64[stack + frame.insn]
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = mem64[stack + frame.rcls]
			a2 = src
			a3 = line
			invoke aop_reg
			a0 = ctx
			a1 = mem64[stack + frame.insn]
			a2 = line
			invoke emit_stmt

			if kind == ext.BOP_CTZ32 then
				goto .a64_ctz_clz
			end
			if kind == ext.BOP_CTZ64 then
				.a64_ctz_clz:
				a0 = ctx
				addr.near @a1, ext.ext_mn_clz
				a2 = 2
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = mem64[stack + frame.rcls]
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = mem64[stack + frame.rcls]
				a2 = dst
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			end
			.ret:
		end
		ret
	end

// emit_rot(a0=ctx, a1=dst, a2=src, a3=kind(BOP_ROL32..BOP_ROR64), a4=expr_p, a5=line)
emit_rot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, dst @ abi.s1, src @ abi.s2, kind @ abi.s3, expr_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, insn: u64, rcls: u64, tmp_a: u64, tmp_b: u64), align 16
			ctx = a0
			dst = a1
			src = a2
			kind = a3
			expr_p = a4
			mem64[stack + frame.line] = a5

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if kind == ext.BOP_ROL32 then
					t0 = x86_enc.XR_GP32
				elseif kind == ext.BOP_ROR32 then
					t0 = x86_enc.XR_GP32
				else
					t0 = x86_enc.XR_GP64
				end
				mem64[stack + frame.rcls] = t0
				if dst ~= src then
					a0 = ctx
					addr.near @a1, ext.ext_mn_mov
					a2 = 2
					a3 = mem64[stack + frame.line]
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = mem64[stack + frame.rcls]
					a2 = dst
					a3 = mem64[stack + frame.line]
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = mem64[stack + frame.rcls]
					a2 = src
					a3 = mem64[stack + frame.line]
					invoke xop_reg
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = mem64[stack + frame.line]
					invoke emit_stmt
				end
				if kind == ext.BOP_ROL32 then
					addr.near @a1, ext.ext_mn_rol
				elseif kind == ext.BOP_ROL64 then
					addr.near @a1, ext.ext_mn_rol
				else
					addr.near @a1, ext.ext_mn_ror
				end
				a0 = ctx
				a2 = 2
				a3 = mem64[stack + frame.line]
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = mem64[stack + frame.rcls]
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = expr_p
				a2 = mem64[stack + frame.line]
				invoke xop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = mem64[stack + frame.line]
				invoke emit_stmt
			else
				if kind == ext.BOP_ROL32 then
					t0 = a64_enc.RCLS_W
				elseif kind == ext.BOP_ROR32 then
					t0 = a64_enc.RCLS_W
				else
					t0 = a64_enc.RCLS_X
				end
				mem64[stack + frame.rcls] = t0
				if kind == ext.BOP_ROL32 then
					goto .a64_rol
				end
				if kind == ext.BOP_ROL64 then
					.a64_rol:
					// Construct AST: ((width - expr_p) & (width - 1))
					if kind == ext.BOP_ROL32 then
						a0 = 32
					else
						a0 = 64
					end
					a1 = 0
					a2 = mem64[stack + frame.line]
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					mem64[stack + frame.tmp_a] = r0
					a0 = sapphire.EXPR_BINARY
					a1 = mem64[stack + frame.line]
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_node
					t0 = sapphire.TOK_MINUS
					mem32[r0 + sapphire.EX_OP] = t0:32
					t0 = mem64[stack + frame.tmp_a]
					mem64[r0 + sapphire.EX_A] = t0
					mem64[r0 + sapphire.EX_B] = expr_p
					mem64[stack + frame.tmp_a] = r0
					if kind == ext.BOP_ROL32 then
						a0 = 31
					else
						a0 = 63
					end
					a1 = 0
					a2 = mem64[stack + frame.line]
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					mem64[stack + frame.tmp_b] = r0
					a0 = sapphire.EXPR_BINARY
					a1 = mem64[stack + frame.line]
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_node
					t0 = sapphire.TOK_AMP
					mem32[r0 + sapphire.EX_OP] = t0:32
					t0 = mem64[stack + frame.tmp_a]
					mem64[r0 + sapphire.EX_A] = t0
					t0 = mem64[stack + frame.tmp_b]
					mem64[r0 + sapphire.EX_B] = t0
					expr_p = r0
				end
				a0 = ctx
				addr.near @a1, ext.ext_mn_ror
				a2 = 3
				a3 = mem64[stack + frame.line]
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = mem64[stack + frame.rcls]
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = mem64[stack + frame.rcls]
				a2 = src
				a3 = mem64[stack + frame.line]
				invoke aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a1 = expr_p
				a2 = mem64[stack + frame.line]
				invoke aop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = mem64[stack + frame.line]
				invoke emit_stmt
			end
		end
		ret
	end

// _emit_x86_1r(a0=ctx, a1=mnem, a2=(cls0<<8)|reg0, a3=line)
_emit_x86_1r:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let ctx @ abi.s0, p0 @ abi.s1, line @ abi.s2, insn @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			p0 = a2
			line = a3
			a2 = 1
			a3 = line
			invoke alloc_x86
			insn = r0
			a0 = insn
			a0 += x86_enc.XI_OPS
			a1 = p0
			a1 >>= 8
			a2 = p0
			a2 &= 0xff
			a3 = line
			invoke xop_reg
			a0 = ctx
			a1 = insn
			a2 = line
			invoke emit_stmt
		end
		ret
	end

// _emit_x86_2r(a0=ctx, a1=mnem, a2=(cls0<<8)|reg0, a3=(cls1<<8)|reg1, a4=line)
_emit_x86_2r:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let ctx @ abi.s0, p0 @ abi.s1, p1 @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			p0 = a2
			p1 = a3
			line = a4
			a2 = 2
			a3 = line
			invoke alloc_x86
			insn = r0
			a0 = insn
			a0 += x86_enc.XI_OPS
			a1 = p0
			a1 >>= 8
			a2 = p0
			a2 &= 0xff
			a3 = line
			invoke xop_reg
			a0 = insn
			a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
			a1 = p1
			a1 >>= 8
			a2 = p1
			a2 &= 0xff
			a3 = line
			invoke xop_reg
			a0 = ctx
			a1 = insn
			a2 = line
			invoke emit_stmt
		end
		ret
	end

// _emit_x86_r_imm(a0=ctx, a1=mnem, a2=(cls0<<8)|reg0, a3=imm_u64, a4=line)
_emit_x86_r_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let ctx @ abi.s0, p0 @ abi.s1, imm @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			p0 = a2
			imm = a3
			line = a4
			a2 = 2
			a3 = line
			invoke alloc_x86
			insn = r0
			a0 = insn
			a0 += x86_enc.XI_OPS
			a1 = p0
			a1 >>= 8
			a2 = p0
			a2 &= 0xff
			a3 = line
			invoke xop_reg
			a0 = imm
			a1 = 0
			a2 = line
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_int
			a1 = r0
			a0 = insn
			a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
			a2 = line
			invoke xop_imm
			a0 = ctx
			a1 = insn
			a2 = line
			invoke emit_stmt
		end
		ret
	end

// _emit_x86_jcc_priv(a0=ctx, a1=mnem, a2=priv_sym_idx, a3=line)
_emit_x86_jcc_priv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let ctx @ abi.s0, sym @ abi.s1, line @ abi.s2, insn @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			sym = a2
			line = a3
			a2 = 1
			a3 = line
			invoke alloc_x86
			insn = r0
			a0 = sym
			a1 = line
			a2 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_priv_sym
			a1 = r0
			a0 = insn
			a0 += x86_enc.XI_OPS
			a2 = line
			invoke xop_imm
			a0 = ctx
			a1 = insn
			a2 = line
			invoke emit_stmt
		end
		ret
	end

// _emit_a64_2r(a0=ctx, a1=mnem, a2=(cls0<<8)|reg0, a3=(cls1<<8)|reg1, a4=line)
_emit_a64_2r:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let ctx @ abi.s0, p0 @ abi.s1, p1 @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			p0 = a2
			p1 = a3
			line = a4
			a2 = 2
			a3 = line
			invoke alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = p0
			a1 >>= 8
			a2 = p0
			a2 &= 0xff
			a3 = line
			invoke aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = p1
			a1 >>= 8
			a2 = p1
			a2 &= 0xff
			a3 = line
			invoke aop_reg
			a0 = ctx
			a1 = insn
			a2 = line
			invoke emit_stmt
		end
		ret
	end

// emit_umulh(a0=ctx, a1=dst, a2=src1, a3=src2, a4=line)
// Unsigned 64x64->128 high-half multiply. Preserves all registers except dst
// (and flags on x86-64); x86 uses up to 16 bytes of balanced stack.
emit_umulh:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0
		let ctx @ abi.s0, dst @ abi.s1, src1 @ abi.s2, src2 @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			dst = a1
			src1 = a2
			src2 = a3
			line = a4
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_kw_umulh
				t0 = a64_enc.RCLS_X
				t0 <<= 8
				a0 = ctx
				a2 = dst
				a2 |= t0
				a3 = src1
				a3 |= t0
				a4 = src2
				a4 |= t0
				a5 = line
				invoke _emit_a64_3r
				goto .eu_ret
			end
			if dst ~= ext.EXT_X86_RAX then
				a0 = ctx
				addr.near @a1, ext.ext_mn_push
				t0 = x86_enc.XR_GP64
				t0 <<= 8
				a2 = t0
				a3 = line
				invoke _emit_x86_1r
			end
			if dst ~= ext.EXT_X86_RDX then
				a0 = ctx
				addr.near @a1, ext.ext_mn_push
				t0 = x86_enc.XR_GP64
				t0 <<= 8
				a2 = t0
				a2 |= ext.EXT_X86_RDX
				a3 = line
				invoke _emit_x86_1r
			end
			// MUL reads both operands before writing RDX:RAX. Select the
			// factor already in RAX when possible, including squaring RAX.
			if src2 == ext.EXT_X86_RAX then
				src2 = src1
			elseif src1 ~= ext.EXT_X86_RAX then
				a0 = ctx
				addr.near @a1, ext.ext_mn_mov
				a2 = x86_enc.XR_GP64 << 8
				a3 = a2
				a3 |= src1
				a4 = line
				invoke _emit_x86_2r
			end
			a0 = ctx
			addr.near @a1, ext.ext_mn_mul
			a2 = x86_enc.XR_GP64 << 8
			a2 |= src2
			a3 = line
			invoke _emit_x86_1r
			// The internal result move reads the freshly computed rdx, not a user alias.
			t0 = 0
			mem64[ctx + ext.EC_ALIAS_REFS] = t0
			if dst ~= ext.EXT_X86_RDX then
				a0 = ctx
				addr.near @a1, ext.ext_mn_mov
				t0 = x86_enc.XR_GP64
				t0 <<= 8
				a2 = t0
				a2 |= dst
				a3 = t0
				a3 |= ext.EXT_X86_RDX
				a4 = line
				invoke _emit_x86_2r
			end
			if dst ~= ext.EXT_X86_RDX then
				a0 = ctx
				addr.near @a1, ext.ext_mn_pop
				t0 = x86_enc.XR_GP64
				t0 <<= 8
				a2 = t0
				a2 |= ext.EXT_X86_RDX
				a3 = line
				invoke _emit_x86_1r
			end
			if dst ~= ext.EXT_X86_RAX then
				a0 = ctx
				addr.near @a1, ext.ext_mn_pop
				t0 = x86_enc.XR_GP64
				t0 <<= 8
				a2 = t0
				a3 = line
				invoke _emit_x86_1r
			end
			.eu_ret:
		end
		ret
	end

// _emit_a64_3r(a0=ctx, a1=mnem, a2=(cls0<<8)|reg0, a3=(cls1<<8)|reg1, a4=(cls2<<8)|reg2, a5=line)
_emit_a64_3r:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let ctx @ abi.s0, p0 @ abi.s1, p1 @ abi.s2, p2 @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64), align 16
			ctx = a0
			p0 = a2
			p1 = a3
			p2 = a4
			mem64[stack + frame.line] = a5
			a2 = 3
			a3 = a5
			invoke alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = p0
			a1 >>= 8
			a2 = p0
			a2 &= 0xff
			a3 = mem64[stack + frame.line]
			invoke aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = p1
			a1 >>= 8
			a2 = p1
			a2 &= 0xff
			a3 = mem64[stack + frame.line]
			invoke aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
			a1 = p2
			a1 >>= 8
			a2 = p2
			a2 &= 0xff
			a3 = mem64[stack + frame.line]
			invoke aop_reg
			a0 = ctx
			a1 = insn
			a2 = mem64[stack + frame.line]
			invoke emit_stmt
		end
		ret
	end

// emit_fpop(a0=ctx, a1=dst, a2=src1, a3=src2, a4=kind(FPOP_*), a5=line)
emit_fpop:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, dst @ abi.s1, src1 @ abi.s2, src2 @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, insn: u64, aux: u64, is_f64: u64, lbl0: u64, lbl1: u64), align 16
			ctx = a0
			dst = a1
			src1 = a2
			src2 = a3
			kind = a4
			mem64[stack + frame.line] = a5

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				// ---- x86-64 lowering (volatile xmm0, xmm1 only) ----
				if kind <=s ext.FPOP_F64_TO_I64 then
					// Step 1: load or convert src1 into xmm0
					match kind
						when ext.FPOP_F32_SQRT, ext.FPOP_F32_TO_F64, ext.FPOP_F32_TO_I64 then
							a0 = ctx
							addr.near @a1, ext.ext_mn_movd
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = src1
							a3 |= x86_enc.XR_GP32 << 8
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						when ext.FPOP_F64_SQRT, ext.FPOP_F64_TO_F32, ext.FPOP_F64_TO_I64 then
							a0 = ctx
							addr.near @a1, ext.ext_mn_movq
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = src1
							a3 += x86_enc.XR_GP64 << 8
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						else
							// i64_to_f32 / i64_to_f64: dep-break xmm0 then cvtsi2s{s,d} xmm0, src1_64
							a0 = ctx
							addr.near @a1, ext.ext_mn_xorps
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							if kind == ext.FPOP_I64_TO_F32 then
								addr.near @a1, ext.ext_mn_cvtsi2ss
							else
								addr.near @a1, ext.ext_mn_cvtsi2sd
							end
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = src1
							a3 += x86_enc.XR_GP64 << 8
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
					end
					// Step 2: compute (if needed) and move result to dst
					match kind
						when ext.FPOP_F32_SQRT then
							a0 = ctx
							addr.near @a1, ext.ext_mn_sqrtss
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							addr.near @a1, ext.ext_mn_movd
							a2 = dst
							a2 |= x86_enc.XR_GP32 << 8
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						when ext.FPOP_F64_SQRT then
							a0 = ctx
							addr.near @a1, ext.ext_mn_sqrtsd
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							addr.near @a1, ext.ext_mn_movq
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						when ext.FPOP_F32_TO_F64 then
							a0 = ctx
							addr.near @a1, ext.ext_mn_cvtss2sd
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							addr.near @a1, ext.ext_mn_movq
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						when ext.FPOP_F64_TO_F32 then
							a0 = ctx
							addr.near @a1, ext.ext_mn_cvtsd2ss
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							addr.near @a1, ext.ext_mn_movd
							a2 = dst
							a2 |= x86_enc.XR_GP32 << 8
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						when ext.FPOP_I64_TO_F32 then
							a0 = ctx
							addr.near @a1, ext.ext_mn_movd
							a2 = dst
							a2 |= x86_enc.XR_GP32 << 8
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						when ext.FPOP_I64_TO_F64 then
							a0 = ctx
							addr.near @a1, ext.ext_mn_movq
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
						when ext.FPOP_F32_TO_I64, ext.FPOP_F64_TO_I64 then
							// Saturating float->i64 matching AArch64 fcvtzs bit-for-bit:
							// NaN -> 0, x >= +2^63 (+Inf) -> INT64_MAX, x <= -2^63 (-Inf) -> INT64_MIN.
							// Uses only xmm0, dst, and flags (no extra GP/XMM clobbers).
							a0 = ctx
							if kind == ext.FPOP_F32_TO_I64 then
								addr.near @a1, ext.ext_mn_cvttss2si
							else
								addr.near @a1, ext.ext_mn_cvttsd2si
							end
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							a1 = mem64[stack + frame.line]
							invoke new_priv
							mem64[stack + frame.lbl0] = r0
							a0 = ctx
							a1 = mem64[stack + frame.line]
							invoke new_priv
							mem64[stack + frame.lbl1] = r0
							// Fast path: check dst == INT64_MIN (0x8000000000000000) via rol/cmp/ror (ror preserves ZF)
							a0 = ctx
							addr.near @a1, ext.ext_mn_rol
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = 1
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_r_imm
							a0 = ctx
							addr.near @a1, ext.ext_mn_cmp
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = 1
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_r_imm
							a0 = ctx
							addr.near @a1, ext.ext_mn_ror
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = 1
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_r_imm
							a0 = ctx
							addr.near @a1, ext.ext_mn_jnz
							a2 = mem64[stack + frame.lbl0]
							a3 = mem64[stack + frame.line]
							invoke _emit_x86_jcc_priv
							// Slow path: NaN -> 0; negative -> INT64_MIN; positive -> INT64_MAX
							a0 = ctx
							if kind == ext.FPOP_F32_TO_I64 then
								addr.near @a1, ext.ext_mn_ucomiss
							else
								addr.near @a1, ext.ext_mn_ucomisd
							end
							a2 = (ext.EXT_X86_XR_XMM << 8) | 0
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							addr.near @a1, ext.ext_mn_jp
							a2 = mem64[stack + frame.lbl1]
							a3 = mem64[stack + frame.line]
							invoke _emit_x86_jcc_priv
							a0 = ctx
							if kind == ext.FPOP_F32_TO_I64 then
								addr.near @a1, ext.ext_mn_movd
								a2 = dst
								a2 |= x86_enc.XR_GP32 << 8
							else
								addr.near @a1, ext.ext_mn_movq
								a2 = dst
								a2 += x86_enc.XR_GP64 << 8
							end
							a3 = (ext.EXT_X86_XR_XMM << 8) | 0
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							addr.near @a1, ext.ext_mn_test
							if kind == ext.FPOP_F32_TO_I64 then
								a2 = dst
								a2 |= x86_enc.XR_GP32 << 8
							else
								a2 = dst
								a2 += x86_enc.XR_GP64 << 8
							end
							a3 = a2
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							addr.near @a1, ext.ext_mn_mov
							a2 = dst
							a2 |= x86_enc.XR_GP32 << 8
							a3 = 1
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_r_imm
							a0 = ctx
							addr.near @a1, ext.ext_mn_ror
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = 1
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_r_imm
							a0 = ctx
							addr.near @a1, ext.ext_mn_js
							a2 = mem64[stack + frame.lbl0]
							a3 = mem64[stack + frame.line]
							invoke _emit_x86_jcc_priv
							a0 = ctx
							addr.near @a1, ext.ext_mn_sub
							a2 = dst
							a2 += x86_enc.XR_GP64 << 8
							a3 = 1
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_r_imm
							a0 = ctx
							a1 = mem64[stack + frame.lbl0]
							a2 = mem64[stack + frame.line]
							invoke emit_jump_priv
							a0 = ctx
							a1 = mem64[stack + frame.lbl1]
							a2 = mem64[stack + frame.line]
							invoke place_priv
							a0 = ctx
							addr.near @a1, ext.ext_mn_xor
							a2 = dst
							a2 |= x86_enc.XR_GP32 << 8
							a3 = a2
							a4 = mem64[stack + frame.line]
							invoke _emit_x86_2r
							a0 = ctx
							a1 = mem64[stack + frame.lbl0]
							a2 = mem64[stack + frame.line]
							invoke place_priv
					end
					goto .ret
				end

				// Binary x86-64: determine f64 vs f32
				t0 = 0
				if kind >=s ext.FPOP_F64_ADD then
					if kind <=s ext.FPOP_F64_MAX then
						t0 = 1
					end
				end
				if kind >=s ext.FPOP_F64_CMP_EQ then
					t0 = 1
				end
				mem64[stack + frame.is_f64] = t0

				// Load src1 -> xmm0, src2 -> xmm1
				if t0 ~= 0 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_movq
					a2 = (ext.EXT_X86_XR_XMM << 8) | 0
					a3 = src1
					a3 += x86_enc.XR_GP64 << 8
					a4 = mem64[stack + frame.line]
					invoke _emit_x86_2r
					a0 = ctx
					addr.near @a1, ext.ext_mn_movq
					a2 = (ext.EXT_X86_XR_XMM << 8) | 1
					a3 = src2
					a3 += x86_enc.XR_GP64 << 8
					a4 = mem64[stack + frame.line]
					invoke _emit_x86_2r
				else
					a0 = ctx
					addr.near @a1, ext.ext_mn_movd
					a2 = (ext.EXT_X86_XR_XMM << 8) | 0
					a3 = src1
					a3 |= x86_enc.XR_GP32 << 8
					a4 = mem64[stack + frame.line]
					invoke _emit_x86_2r
					a0 = ctx
					addr.near @a1, ext.ext_mn_movd
					a2 = (ext.EXT_X86_XR_XMM << 8) | 1
					a3 = src2
					a3 |= x86_enc.XR_GP32 << 8
					a4 = mem64[stack + frame.line]
					invoke _emit_x86_2r
				end

				if kind <s ext.FPOP_F32_CMP_EQ then
					// IEEE-754 minNum/maxNum matching AArch64 fminnm/fmaxnm bit-for-bit (NaN & +-0.0)
					t0 = 0
					if kind == ext.FPOP_F32_MIN then
						t0 = 1
					elseif kind == ext.FPOP_F64_MIN then
						t0 = 1
					elseif kind == ext.FPOP_F32_MAX then
						t0 = 2
					elseif kind == ext.FPOP_F64_MAX then
						t0 = 2
					end
					if t0 ~= 0 then
						mem64[stack + frame.aux] = t0
						a0 = ctx
						a1 = mem64[stack + frame.line]
						invoke new_priv
						mem64[stack + frame.lbl0] = r0
						a0 = ctx
						a1 = mem64[stack + frame.line]
						invoke new_priv
						mem64[stack + frame.lbl1] = r0
						// If b is NaN -> return a
						a0 = ctx
						t1 = mem64[stack + frame.is_f64]
						if t1 ~= 0 then
							addr.near @a1, ext.ext_mn_ucomisd
						else
							addr.near @a1, ext.ext_mn_ucomiss
						end
						a2 = (ext.EXT_X86_XR_XMM << 8) | 1
						a3 = (ext.EXT_X86_XR_XMM << 8) | 1
						a4 = mem64[stack + frame.line]
						invoke _emit_x86_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_jp
						a2 = mem64[stack + frame.lbl0]
						a3 = mem64[stack + frame.line]
						invoke _emit_x86_jcc_priv
						// If a is NaN (and b is not NaN) -> return b
						a0 = ctx
						t1 = mem64[stack + frame.is_f64]
						if t1 ~= 0 then
							addr.near @a1, ext.ext_mn_ucomisd
						else
							addr.near @a1, ext.ext_mn_ucomiss
						end
						a2 = (ext.EXT_X86_XR_XMM << 8) | 0
						a3 = (ext.EXT_X86_XR_XMM << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_x86_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_jp
						a2 = mem64[stack + frame.lbl1]
						a3 = mem64[stack + frame.line]
						invoke _emit_x86_jcc_priv
						// Ordered compare: ucomis{s,d} xmm0, xmm1
						a0 = ctx
						t1 = mem64[stack + frame.is_f64]
						if t1 ~= 0 then
							addr.near @a1, ext.ext_mn_ucomisd
						else
							addr.near @a1, ext.ext_mn_ucomiss
						end
						a2 = (ext.EXT_X86_XR_XMM << 8) | 0
						a3 = (ext.EXT_X86_XR_XMM << 8) | 1
						a4 = mem64[stack + frame.line]
						invoke _emit_x86_2r
						t0 = mem64[stack + frame.aux]
						a0 = ctx
						if t0 == 1 then
							addr.near @a1, ext.ext_mn_jb
						else
							addr.near @a1, ext.ext_mn_ja
						end
						a2 = mem64[stack + frame.lbl0]
						a3 = mem64[stack + frame.line]
						invoke _emit_x86_jcc_priv
						t0 = mem64[stack + frame.aux]
						a0 = ctx
						if t0 == 1 then
							addr.near @a1, ext.ext_mn_ja
						else
							addr.near @a1, ext.ext_mn_jb
						end
						a2 = mem64[stack + frame.lbl1]
						a3 = mem64[stack + frame.line]
						invoke _emit_x86_jcc_priv
						// Equal values (incl. -0.0 vs +0.0): orp{s,d} for min (-0.0), andp{s,d} for max (+0.0)
						t0 = mem64[stack + frame.aux]
						t1 = mem64[stack + frame.is_f64]
						a0 = ctx
						if t0 == 1 then
							if t1 ~= 0 then
								addr.near @a1, ext.ext_mn_orpd
							else
								addr.near @a1, ext.ext_mn_orps
							end
						else
							if t1 ~= 0 then
								addr.near @a1, ext.ext_mn_andpd
							else
								addr.near @a1, ext.ext_mn_andps
							end
						end
						a2 = (ext.EXT_X86_XR_XMM << 8) | 0
						a3 = (ext.EXT_X86_XR_XMM << 8) | 1
						a4 = mem64[stack + frame.line]
						invoke _emit_x86_2r
						a0 = ctx
						a1 = mem64[stack + frame.lbl0]
						a2 = mem64[stack + frame.line]
						invoke emit_jump_priv
						a0 = ctx
						a1 = mem64[stack + frame.lbl1]
						a2 = mem64[stack + frame.line]
						invoke place_priv
						a0 = ctx
						t1 = mem64[stack + frame.is_f64]
						if t1 ~= 0 then
							addr.near @a1, ext.ext_mn_movsd
						else
							addr.near @a1, ext.ext_mn_movss
						end
						a2 = (ext.EXT_X86_XR_XMM << 8) | 0
						a3 = (ext.EXT_X86_XR_XMM << 8) | 1
						a4 = mem64[stack + frame.line]
						invoke _emit_x86_2r
						a0 = ctx
						a1 = mem64[stack + frame.lbl0]
						a2 = mem64[stack + frame.line]
						invoke place_priv
					else
						// Binary arithmetic: <op> xmm0, xmm1 ; mov{d,q} dst, xmm0
						match kind
							when ext.FPOP_F32_ADD then
								addr.near @a1, ext.ext_mn_addss
							when ext.FPOP_F32_SUB then
								addr.near @a1, ext.ext_mn_subss
							when ext.FPOP_F32_MUL then
								addr.near @a1, ext.ext_mn_mulss
							when ext.FPOP_F32_DIV then
								addr.near @a1, ext.ext_mn_divss
							when ext.FPOP_F64_ADD then
								addr.near @a1, ext.ext_mn_addsd
							when ext.FPOP_F64_SUB then
								addr.near @a1, ext.ext_mn_subsd
							when ext.FPOP_F64_MUL then
								addr.near @a1, ext.ext_mn_mulsd
							else
								addr.near @a1, ext.ext_mn_divsd
						end
						a0 = ctx
						a2 = (ext.EXT_X86_XR_XMM << 8) | 0
						a3 = (ext.EXT_X86_XR_XMM << 8) | 1
						a4 = mem64[stack + frame.line]
						invoke _emit_x86_2r
					end
					t0 = mem64[stack + frame.is_f64]
					a0 = ctx
					if t0 ~= 0 then
						addr.near @a1, ext.ext_mn_movq
						a2 = dst
						a2 += x86_enc.XR_GP64 << 8
					else
						addr.near @a1, ext.ext_mn_movd
						a2 = dst
						a2 |= x86_enc.XR_GP32 << 8
					end
					a3 = (ext.EXT_X86_XR_XMM << 8) | 0
					a4 = mem64[stack + frame.line]
					invoke _emit_x86_2r
					goto .ret
				end

				// Binary comparison: cmp{ss,sd} xmm0, xmm1, imm8(0=EQ,1=LT,2=LE) ; movd dst32, xmm0 ; and dst32, 1
				t0 = mem64[stack + frame.is_f64]
				if t0 ~= 0 then
					a0 = kind
					a0 -= ext.FPOP_F64_CMP_EQ
				else
					a0 = kind
					a0 -= ext.FPOP_F32_CMP_EQ
				end
				a1 = 0
				a2 = mem64[stack + frame.line]
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				mem64[stack + frame.aux] = r0
				a0 = ctx
				t0 = mem64[stack + frame.is_f64]
				if t0 ~= 0 then
					addr.near @a1, ext.ext_mn_cmpsd
				else
					addr.near @a1, ext.ext_mn_cmpss
				end
				a2 = 3
				a3 = mem64[stack + frame.line]
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = ext.EXT_X86_XR_XMM
				a2 = 0
				a3 = mem64[stack + frame.line]
				invoke xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = ext.EXT_X86_XR_XMM
				a2 = 1
				a3 = mem64[stack + frame.line]
				invoke xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE * 2
				a1 = mem64[stack + frame.aux]
				a2 = mem64[stack + frame.line]
				invoke xop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = mem64[stack + frame.line]
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_movd
				a2 = dst
				a2 |= x86_enc.XR_GP32 << 8
				a3 = (ext.EXT_X86_XR_XMM << 8) | 0
				a4 = mem64[stack + frame.line]
				invoke _emit_x86_2r

				a0 = 1
				a1 = 0
				a2 = mem64[stack + frame.line]
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				mem64[stack + frame.aux] = r0
				a0 = ctx
				addr.near @a1, ext.ext_mn_and
				a2 = 2
				a3 = mem64[stack + frame.line]
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP32
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = mem64[stack + frame.aux]
				a2 = mem64[stack + frame.line]
				invoke xop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = mem64[stack + frame.line]
				invoke emit_stmt
				goto .ret
			end

			// ---- AArch64 lowering (volatile s0/s1/d0/d1 only) ----
			if kind <=s ext.FPOP_F64_TO_I64 then
				match kind
					when ext.FPOP_F32_SQRT then
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = (ext.EXT_A64_RCLS_S << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_W << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fsqrt
						a2 = (ext.EXT_A64_RCLS_S << 8) | 0
						a3 = (ext.EXT_A64_RCLS_S << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = dst
						a2 |= a64_enc.RCLS_W << 8
						a3 = (ext.EXT_A64_RCLS_S << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
					when ext.FPOP_F64_SQRT then
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = (ext.EXT_A64_RCLS_D << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_X << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fsqrt
						a2 = (ext.EXT_A64_RCLS_D << 8) | 0
						a3 = (ext.EXT_A64_RCLS_D << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = dst
						a2 |= a64_enc.RCLS_X << 8
						a3 = (ext.EXT_A64_RCLS_D << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
					when ext.FPOP_F32_TO_F64 then
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = (ext.EXT_A64_RCLS_S << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_W << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fcvt
						a2 = (ext.EXT_A64_RCLS_D << 8) | 0
						a3 = (ext.EXT_A64_RCLS_S << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = dst
						a2 |= a64_enc.RCLS_X << 8
						a3 = (ext.EXT_A64_RCLS_D << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
					when ext.FPOP_F64_TO_F32 then
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = (ext.EXT_A64_RCLS_D << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_X << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fcvt
						a2 = (ext.EXT_A64_RCLS_S << 8) | 0
						a3 = (ext.EXT_A64_RCLS_D << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = dst
						a2 |= a64_enc.RCLS_W << 8
						a3 = (ext.EXT_A64_RCLS_S << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
					when ext.FPOP_I64_TO_F32 then
						a0 = ctx
						addr.near @a1, ext.ext_mn_scvtf
						a2 = (ext.EXT_A64_RCLS_S << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_X << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = dst
						a2 |= a64_enc.RCLS_W << 8
						a3 = (ext.EXT_A64_RCLS_S << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
					when ext.FPOP_I64_TO_F64 then
						a0 = ctx
						addr.near @a1, ext.ext_mn_scvtf
						a2 = (ext.EXT_A64_RCLS_D << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_X << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = dst
						a2 |= a64_enc.RCLS_X << 8
						a3 = (ext.EXT_A64_RCLS_D << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
					when ext.FPOP_F32_TO_I64 then
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = (ext.EXT_A64_RCLS_S << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_W << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fcvtzs
						a2 = dst
						a2 |= a64_enc.RCLS_X << 8
						a3 = (ext.EXT_A64_RCLS_S << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
					else
						a0 = ctx
						addr.near @a1, ext.ext_mn_fmov
						a2 = (ext.EXT_A64_RCLS_D << 8) | 0
						a3 = src1
						a3 |= a64_enc.RCLS_X << 8
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
						a0 = ctx
						addr.near @a1, ext.ext_mn_fcvtzs
						a2 = dst
						a2 |= a64_enc.RCLS_X << 8
						a3 = (ext.EXT_A64_RCLS_D << 8) | 0
						a4 = mem64[stack + frame.line]
						invoke _emit_a64_2r
				end
				goto .ret
			end

			// Binary AArch64: determine f64 vs f32
			t0 = 0
			if kind >=s ext.FPOP_F64_ADD then
				if kind <=s ext.FPOP_F64_MAX then
					t0 = 1
				end
			end
			if kind >=s ext.FPOP_F64_CMP_EQ then
				t0 = 1
			end
			mem64[stack + frame.is_f64] = t0

			// fmov f0, g<src1> ; fmov f1, g<src2>
			if t0 ~= 0 then
				a0 = ctx
				addr.near @a1, ext.ext_mn_fmov
				a2 = (ext.EXT_A64_RCLS_D << 8) | 0
				a3 = src1
				a3 |= a64_enc.RCLS_X << 8
				a4 = mem64[stack + frame.line]
				invoke _emit_a64_2r
				a0 = ctx
				addr.near @a1, ext.ext_mn_fmov
				a2 = (ext.EXT_A64_RCLS_D << 8) | 1
				a3 = src2
				a3 |= a64_enc.RCLS_X << 8
				a4 = mem64[stack + frame.line]
				invoke _emit_a64_2r
			else
				a0 = ctx
				addr.near @a1, ext.ext_mn_fmov
				a2 = (ext.EXT_A64_RCLS_S << 8) | 0
				a3 = src1
				a3 |= a64_enc.RCLS_W << 8
				a4 = mem64[stack + frame.line]
				invoke _emit_a64_2r
				a0 = ctx
				addr.near @a1, ext.ext_mn_fmov
				a2 = (ext.EXT_A64_RCLS_S << 8) | 1
				a3 = src2
				a3 |= a64_enc.RCLS_W << 8
				a4 = mem64[stack + frame.line]
				invoke _emit_a64_2r
			end

			if kind <s ext.FPOP_F32_CMP_EQ then
				// Binary arithmetic: <op> f0, f0, f1 ; fmov g<dst>, f0
				match kind
					when ext.FPOP_F32_ADD, ext.FPOP_F64_ADD then
						addr.near @a1, ext.ext_mn_fadd
					when ext.FPOP_F32_SUB, ext.FPOP_F64_SUB then
						addr.near @a1, ext.ext_mn_fsub
					when ext.FPOP_F32_MUL, ext.FPOP_F64_MUL then
						addr.near @a1, ext.ext_mn_fmul
					when ext.FPOP_F32_DIV, ext.FPOP_F64_DIV then
						addr.near @a1, ext.ext_mn_fdiv
					when ext.FPOP_F32_MIN, ext.FPOP_F64_MIN then
						addr.near @a1, ext.ext_mn_fminnm
					else
						addr.near @a1, ext.ext_mn_fmaxnm
				end
				t0 = mem64[stack + frame.is_f64]
				a0 = ctx
				if t0 ~= 0 then
					a2 = (ext.EXT_A64_RCLS_D << 8) | 0
					a3 = (ext.EXT_A64_RCLS_D << 8) | 0
					a4 = (ext.EXT_A64_RCLS_D << 8) | 1
				else
					a2 = (ext.EXT_A64_RCLS_S << 8) | 0
					a3 = (ext.EXT_A64_RCLS_S << 8) | 0
					a4 = (ext.EXT_A64_RCLS_S << 8) | 1
				end
				a5 = mem64[stack + frame.line]
				invoke _emit_a64_3r
				t0 = mem64[stack + frame.is_f64]
				a0 = ctx
				addr.near @a1, ext.ext_mn_fmov
				if t0 ~= 0 then
					a2 = dst
					a2 |= a64_enc.RCLS_X << 8
					a3 = (ext.EXT_A64_RCLS_D << 8) | 0
				else
					a2 = dst
					a2 |= a64_enc.RCLS_W << 8
					a3 = (ext.EXT_A64_RCLS_S << 8) | 0
				end
				a4 = mem64[stack + frame.line]
				invoke _emit_a64_2r
				goto .ret
			end

			// Binary comparison: fcmp f0, f1 ; cset w<dst>, eq(0)|mi(4)|ls(9) (all 0 on NaN!)
			t0 = mem64[stack + frame.is_f64]
			a0 = ctx
			addr.near @a1, ext.ext_mn_fcmp
			if t0 ~= 0 then
				a2 = (ext.EXT_A64_RCLS_D << 8) | 0
				a3 = (ext.EXT_A64_RCLS_D << 8) | 1
			else
				a2 = (ext.EXT_A64_RCLS_S << 8) | 0
				a3 = (ext.EXT_A64_RCLS_S << 8) | 1
			end
			a4 = mem64[stack + frame.line]
			invoke _emit_a64_2r

			a0 = ctx
			addr.near @a1, ext.ext_mn_cset
			a2 = 2
			a3 = mem64[stack + frame.line]
			invoke alloc_a64
			mem64[stack + frame.insn] = r0
			a0 := r0
			a0 += a64_enc.AI_OPS
			a1 = a64_enc.RCLS_W
			a2 = dst
			a3 = mem64[stack + frame.line]
			invoke aop_reg
			a0 = mem64[stack + frame.insn]
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			t0 = ext.EXT_A64_AOP_COND
			mem16[a0 + a64_enc.AO_KIND] = t0:32
			match kind
				when ext.FPOP_F32_CMP_EQ, ext.FPOP_F64_CMP_EQ then
					t0 = 0
				when ext.FPOP_F32_CMP_LT, ext.FPOP_F64_CMP_LT then
					t0 = 4
				else
					t0 = 9
			end
			mem16[a0 + a64_enc.AO_A] = t0:32
			t0 = mem64[stack + frame.line]
			mem64[a0 + a64_enc.AO_LINE] = t0
			a0 = ctx
			a1 = mem64[stack + frame.insn]
			a2 = mem64[stack + frame.line]
			invoke emit_stmt
			.ret:
		end
		ret
	end
emit_load:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ma @ abi.s0, ctx @ abi.s1, insn @ abi.s2, width @ abi.s3, sc_sgn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ma = a0
			ctx = mem64[ma + ext.EMA_CTX]
			width = mem64[ma + ext.EMA_WIDTH]
			sc_sgn = mem64[ma + ext.EMA_SCALE_SIGN]
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				// x86-64: signed: w=1,2->movsx d64, w=4->movsxd d64; unsigned: w=1,2->movzx d32, w=4->mov d32, w=8->mov d64
				t1 = sc_sgn
				t1 &= 0x100
				if t1 ~= 0 then
					if width == 4 then
						addr.near @a1, ext.ext_mn_movsxd
					else
						addr.near @a1, ext.ext_mn_movsx
					end
				elseif width <s 4 then
					addr.near @a1, ext.ext_mn_movzx
				else
					addr.near @a1, ext.ext_mn_mov
				end
				a0 = ctx
				a2 = 2
				a3 = mem64[ma + ext.EMA_LINE]
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				t1 = sc_sgn
				t1 &= 0x100
				if t1 ~= 0 then
					a1 = x86_enc.XR_GP64
				elseif width == 8 then
					a1 = x86_enc.XR_GP64
				else
					a1 = x86_enc.XR_GP32
				end
				a2 = mem64[ma + ext.EMA_REG]
				a3 = mem64[ma + ext.EMA_LINE]
				invoke xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = ma
				invoke xop_mem
				a0 = ctx
				a1 = insn
				a2 = mem64[ma + ext.EMA_LINE]
				invoke emit_stmt
				t1 = sc_sgn
				t1 &= 0x200
				if t1 ~= 0 then
					t0 = 4
					mem16[r0 + sapphire.SN_SUGAR] = t0:32
				end
			else
				t1 = sc_sgn
				t1 &= 0x100
				if t1 ~= 0 then
					if width == 1 then
						addr.near @a1, ext.ext_mn_ldrsb
					elseif width == 2 then
						addr.near @a1, ext.ext_mn_ldrsh
					else
						addr.near @a1, ext.ext_mn_ldrsw
					end
				elseif width == 1 then
					addr.near @a1, ext.ext_mn_ldrb
				elseif width == 2 then
					addr.near @a1, ext.ext_mn_ldrh
				else
					addr.near @a1, ext.ext_mn_ldr
				end
				a0 = ctx
				a2 = 2
				a3 = mem64[ma + ext.EMA_LINE]
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				t1 = sc_sgn
				t1 &= 0x100
				if t1 ~= 0 then
					a1 = a64_enc.RCLS_X
				elseif width == 8 then
					a1 = a64_enc.RCLS_X
				else
					a1 = a64_enc.RCLS_W
				end
				a2 = mem64[ma + ext.EMA_REG]
				a3 = mem64[ma + ext.EMA_LINE]
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = ma
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = mem64[ma + ext.EMA_LINE]
				invoke emit_stmt
				t1 = sc_sgn
				t1 &= 0x200
				if t1 ~= 0 then
					t0 = 4
					mem16[r0 + sapphire.SN_SUGAR] = t0:32
				end
			end
		end
		ret
	end

// emit_store(a0=ExtMemArgs*)
emit_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ma @ abi.s0, ctx @ abi.s1, insn @ abi.s2, width @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ma = a0
			ctx = mem64[ma + ext.EMA_CTX]
			width = mem64[ma + ext.EMA_WIDTH]
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				a0 = ctx
				addr.near @a1, ext.ext_mn_mov
				a2 = 2
				a3 = mem64[ma + ext.EMA_LINE]
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = ma
				invoke xop_mem
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				if width == 1 then
					a1 = x86_enc.XR_GP8
				elseif width == 2 then
					a1 = x86_enc.XR_GP16
				elseif width == 4 then
					a1 = x86_enc.XR_GP32
				else
					a1 = x86_enc.XR_GP64
				end
				a2 = mem64[ma + ext.EMA_REG]
				a3 = mem64[ma + ext.EMA_LINE]
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = mem64[ma + ext.EMA_LINE]
				invoke emit_stmt
				t0 = mem64[ma + ext.EMA_SCALE_SIGN]
				t0 &= 0x200
				if t0 ~= 0 then
					t0 = 4
					mem16[r0 + sapphire.SN_SUGAR] = t0:32
				end
			else
				if width == 1 then
					addr.near @a1, ext.ext_mn_strb
				elseif width == 2 then
					addr.near @a1, ext.ext_mn_strh
				else
					addr.near @a1, ext.ext_mn_str
				end
				a0 = ctx
				a2 = 2
				a3 = mem64[ma + ext.EMA_LINE]
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				if width == 8 then
					a1 = a64_enc.RCLS_X
				else
					a1 = a64_enc.RCLS_W
				end
				a2 = mem64[ma + ext.EMA_REG]
				a3 = mem64[ma + ext.EMA_LINE]
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = ma
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = mem64[ma + ext.EMA_LINE]
				invoke emit_stmt
				t0 = mem64[ma + ext.EMA_SCALE_SIGN]
				t0 &= 0x200
				if t0 ~= 0 then
					t0 = 4
					mem16[r0 + sapphire.SN_SUGAR] = t0:32
				end
			end
		end
		ret
	end

// emit_jump_expr(a0=ctx, a1=Expr*, a2=line)
emit_jump_expr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, expr_p @ abi.s1, line @ abi.s2, insn @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			expr_p = a1
			line = a2
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_jmp
				a2 = 1
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = expr_p
				a2 = line
				invoke xop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
			else
				addr.near @a1, ext.ext_mn_b
				a2 = 1
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = expr_p
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
			end
		end
		ret
	end

// emit_jump_priv(a0=ctx, a1=sym_idx, a2=line)
// emit_fuzz_edge(a0=ctx, a1=line)
// When --fuzz-cov is enabled, emits a register- and flag-preserving AFL-style
// 64 KiB edge-coverage hit into __fuzz_cov_map[(cur_loc ^ __fuzz_cov_prev) & 0xFFFF].
emit_fuzz_edge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, cur_loc @ abi.s2, insn @ abi.s3, sym_e @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ema: ext.ExtMemArgs, map_e: u64, tmp_e: u64), align 16
			t0 = mem64[state + sapphire.ST_FUZZ_COV]
			if t0 == 0 then
				goto .fe_ret
			end
			t0 = mem64[a0 + ext.EC_PORTABLE]
			if t0 == 0 then
				goto .fe_ret
			end
			ctx = a0
			line = a1

			// Deterministic 16-bit edge ID: ((++id) * 40503 ^ line) & 0xFFFF
			t0 = mem64[state + sapphire.ST_FUZZ_COV_ID]
			t0 += 1
			mem64[state + sapphire.ST_FUZZ_COV_ID] = t0
			movi @t1, 40503
			t0 *= t1
			t0 ^= line
			movi @t1, 0xFFFF
			t0 &= t1
			cur_loc = t0

			// Symbol Expr* for __fuzz_cov_prev and __fuzz_cov_map
			a0 = sapphire.EXPR_SYM
			a1 = line
			a2 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_node
			addr.near @t0, ext.ext_s_fcov_prev
			mem64[r0 + sapphire.EX_B] = t0
			sym_e = r0

			a0 = sapphire.EXPR_SYM
			a1 = line
			a2 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_node
			addr.near @t0, ext.ext_s_fcov_map
			mem64[r0 + sapphire.EX_B] = t0
			mem64[stack + frame.map_e] = r0

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				// x86-64: pushfq; push rax; push rcx
				a0 = ctx
				addr.near @a1, ext.ext_mn_pushfq
				a2 = 0
				a3 = line
				invoke alloc_x86
				a1 = r0
				a0 = ctx
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_push
				a2 = 1
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = 0
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_push
				a2 = 1
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = 1
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// lea rcx, [rel __fuzz_cov_prev]
				a0 = ctx
				addr.near @a1, ext.ext_mn_lea
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = 1
				a3 = line
				invoke xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				t0 = x86_enc.XOP_MEM
				mem8[a0 + x86_enc.XO_KIND] = t0:32
				mem64[a0 + x86_enc.XO_LINE] = line
				t0 = -1
				mem8[a0 + x86_enc.XO_RCLS] = t0:32
				t0 = x86_enc.XAM_REL
				mem8[a0 + x86_enc.XO_RNUM] = t0:32
				t0 = 1
				mem8[a0 + x86_enc.XO_SCALE] = t0:32
				mem64[a0 + x86_enc.XO_DISP] = sym_e
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// movzx eax, word [rcx]  (strict 16-bit mask -> guaranteed in 0..65535)
				a0 = ctx
				addr.near @a1, ext.ext_mn_movzx
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP32
				a2 = 0
				a3 = line
				invoke xop_reg
				addr_stack @a1, frame.ema
				mem64[a1 + ext.EMA_CTX] = ctx
				t0 = 2
				mem64[a1 + ext.EMA_WIDTH] = t0
				t0 = 1
				mem64[a1 + ext.EMA_BASE] = t0
				t0 = -1
				mem64[a1 + ext.EMA_IDX_REG] = t0
				t0 = 0
				mem64[a1 + ext.EMA_OFF_EXPR] = t0
				mem64[a1 + ext.EMA_LINE] = line
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				invoke xop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// mov dword [rcx], (cur_loc >> 1)
				a0 = ctx
				addr.near @a1, ext.ext_mn_mov
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				addr_stack @a1, frame.ema
				t0 = 4
				mem64[a1 + ext.EMA_WIDTH] = t0
				a0 = insn
				a0 += x86_enc.XI_OPS
				invoke xop_mem
				a0 = cur_loc
				a0 >>= 1
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a2 = line
				invoke xop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// xor eax, cur_loc
				a0 = ctx
				addr.near @a1, ext.ext_mn_xor
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP32
				a2 = 0
				a3 = line
				invoke xop_reg
				a0 = cur_loc
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a2 = line
				invoke xop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// lea rcx, [rel __fuzz_cov_map]
				a0 = ctx
				addr.near @a1, ext.ext_mn_lea
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = 1
				a3 = line
				invoke xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				t0 = x86_enc.XOP_MEM
				mem8[a0 + x86_enc.XO_KIND] = t0:32
				mem64[a0 + x86_enc.XO_LINE] = line
				t0 = -1
				mem8[a0 + x86_enc.XO_RCLS] = t0:32
				t0 = x86_enc.XAM_REL
				mem8[a0 + x86_enc.XO_RNUM] = t0:32
				t0 = 1
				mem8[a0 + x86_enc.XO_SCALE] = t0:32
				t0 = mem64[stack + frame.map_e]
				mem64[a0 + x86_enc.XO_DISP] = t0
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// add rcx, rax
				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 2
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = 1
				a3 = line
				invoke xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = x86_enc.XR_GP64
				a2 = 0
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// inc byte [rcx]
				a0 = ctx
				addr.near @a1, ext.ext_mn_inc
				a2 = 1
				a3 = line
				invoke alloc_x86
				insn = r0
				addr_stack @a1, frame.ema
				t0 = 1
				mem64[a1 + ext.EMA_WIDTH] = t0
				a0 = insn
				a0 += x86_enc.XI_OPS
				invoke xop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// pop rcx; pop rax; popfq
				a0 = ctx
				addr.near @a1, ext.ext_mn_pop
				a2 = 1
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = 1
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_pop
				a2 = 1
				a3 = line
				invoke alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = 0
				a3 = line
				invoke xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_popfq
				a2 = 0
				a3 = line
				invoke alloc_x86
				a1 = r0
				a0 = ctx
				a2 = line
				invoke emit_stmt
			else
				// AArch64 (100% NZCV-preserving, preserves x15/x16/x17 & sp):
				// sub sp, sp, #32
				a0 = ctx
				addr.near @a1, ext.ext_mn_sub
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_SP
				a2 = 31
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_SP
				a2 = 31
				a3 = line
				invoke aop_reg
				a0 = 32
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// stp x16, x17, [sp, #0]
				a0 = ctx
				addr.near @a1, ext.ext_mn_stp
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = 17
				a3 = line
				invoke aop_reg
				addr_stack @a1, frame.ema
				mem64[a1 + ext.EMA_CTX] = ctx
				t0 = 31
				mem64[a1 + ext.EMA_BASE] = t0
				t0 = -1
				mem64[a1 + ext.EMA_IDX_REG] = t0
				t0 = 0
				mem64[a1 + ext.EMA_OFF_EXPR] = t0
				mem64[a1 + ext.EMA_LINE] = line
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// str x15, [sp, #16]
				a0 = ctx
				addr.near @a1, ext.ext_mn_str
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 15
				a3 = line
				invoke aop_reg
				a0 = 16
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				addr_stack @a1, frame.ema
				mem64[a1 + ext.EMA_OFF_EXPR] = r0
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// adrp x16, __fuzz_cov_prev + add x16, x16, (__fuzz_cov_prev & 0xfff)
				a0 = ctx
				addr.near @a1, ext.ext_mn_adrp
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = sym_e
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 == sapphire.FMT_OBJECT then
					a0 = sapphire.EXPR_RELOC
					a1 = line
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_node
					t0 = sapphire.RELOC_OP_LO12
					mem32[r0 + sapphire.EX_OP] = t0:32
					mem64[r0 + sapphire.EX_A] = sym_e
					mem64[stack + frame.tmp_e] = r0
				else
					a0 = 0xfff
					a1 = 0
					a2 = line
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					mem64[stack + frame.tmp_e] = r0
					a0 = sapphire.EXPR_BINARY
					a1 = line
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_node
					t0 = sapphire.TOK_AMP
					mem32[r0 + sapphire.EX_OP] = t0:32
					mem64[r0 + sapphire.EX_A] = sym_e
					t0 = mem64[stack + frame.tmp_e]
					mem64[r0 + sapphire.EX_B] = t0
					mem64[stack + frame.tmp_e] = r0
				end

				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = mem64[stack + frame.tmp_e]
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// ldrh w17, [x16]  (strict 16-bit mask -> guaranteed in 0..65535)
				a0 = ctx
				addr.near @a1, ext.ext_mn_ldrh
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 17
				a3 = line
				invoke aop_reg
				addr_stack @a1, frame.ema
				t0 = 16
				mem64[a1 + ext.EMA_BASE] = t0
				t0 = 0
				mem64[a1 + ext.EMA_OFF_EXPR] = t0
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// movz w15, #cur_loc
				a0 = ctx
				addr.near @a1, ext.ext_mn_movz
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				a0 = cur_loc
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// eor w17, w17, w15
				a0 = ctx
				addr.near @a1, ext.ext_mn_eor
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 17
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_W
				a2 = 17
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// movz w15, #(cur_loc >> 1); str w15, [x16]
				a0 = ctx
				addr.near @a1, ext.ext_mn_movz
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				a0 = cur_loc
				a0 >>= 1
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_str
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				addr_stack @a1, frame.ema
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// adrp x16, __fuzz_cov_map + add x16, x16, (__fuzz_cov_map & 0xfff)
				sym_e = mem64[stack + frame.map_e]
				a0 = ctx
				addr.near @a1, ext.ext_mn_adrp
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = sym_e
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 == sapphire.FMT_OBJECT then
					a0 = sapphire.EXPR_RELOC
					a1 = line
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_node
					t0 = sapphire.RELOC_OP_LO12
					mem32[r0 + sapphire.EX_OP] = t0:32
					mem64[r0 + sapphire.EX_A] = sym_e
					mem64[stack + frame.tmp_e] = r0
				else
					a0 = 0xfff
					a1 = 0
					a2 = line
					a3 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_int
					mem64[stack + frame.tmp_e] = r0
					a0 = sapphire.EXPR_BINARY
					a1 = line
					a2 = mem64[ctx + ext.EC_FILE]
					invoke expr.make_node
					t0 = sapphire.TOK_AMP
					mem32[r0 + sapphire.EX_OP] = t0:32
					mem64[r0 + sapphire.EX_A] = sym_e
					t0 = mem64[stack + frame.tmp_e]
					mem64[r0 + sapphire.EX_B] = t0
					mem64[stack + frame.tmp_e] = r0
				end

				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = mem64[stack + frame.tmp_e]
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// add x16, x16, x17
				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = 17
				a3 = line
				invoke aop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// ldrb w15, [x16]; add w15, w15, #1; strb w15, [x16]
				a0 = ctx
				addr.near @a1, ext.ext_mn_ldrb
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				addr_stack @a1, frame.ema
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				a0 = 1
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_strb
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = 15
				a3 = line
				invoke aop_reg
				addr_stack @a1, frame.ema
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				// ldr x15, [sp, #16]; ldp x16, x17, [sp, #0]; add sp, sp, #32
				a0 = ctx
				addr.near @a1, ext.ext_mn_ldr
				a2 = 2
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 15
				a3 = line
				invoke aop_reg
				a0 = 16
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				addr_stack @a1, frame.ema
				t0 = 31
				mem64[a1 + ext.EMA_BASE] = t0
				mem64[a1 + ext.EMA_OFF_EXPR] = r0
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_ldp
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = 16
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = 17
				a3 = line
				invoke aop_reg
				addr_stack @a1, frame.ema
				t0 = 0
				mem64[a1 + ext.EMA_OFF_EXPR] = t0
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				invoke aop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_SP
				a2 = 31
				a3 = line
				invoke aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_SP
				a2 = 31
				a3 = line
				invoke aop_reg
				a0 = 32
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke emit_stmt
			end
			.fe_ret:
		end
		ret
	end

emit_jump_priv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = a0
			line = a2
			a0 = a1
			a1 = line
			a2 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_priv_sym
			a1 = r0
			a0 = ctx
			a2 = line
			invoke emit_jump_expr
		end
		ret
	end

// emit_false_branch(a0=ctx, a1=guard_ptr, a2=target_sym, a3=line)
emit_false_branch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, g @ abi.s1, line @ abi.s2, kind @ abi.s3, tgt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
			ctx = a0
			g = a1
			line = a3
			kind = mem64[g + ext.EG_KIND]

			a0 = a2
			a1 = line
			a2 = mem64[ctx + ext.EC_FILE]
			invoke expr.make_priv_sym
			tgt = r0

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				// x86-64:
				// GK_NZ / GK_Z -> test reg, reg + jz/jnz
				// GK_CMP_*     -> cmp reg, rhs  + inverted jcc
				// GK_F* / NF*  -> single jcc
				if kind <=s ext.GK_Z then
					a0 = ctx
					addr.near @a1, ext.ext_mn_test
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke xop_reg
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				elseif kind >=s ext.GK_CMP_EQ then
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					t0 = mem64[g + ext.EG_RHS_REG]
					if t0 ~= 0 then
						t0 = mem64[g + ext.EG_REG]
						t1 = t0
						t1 &= 0x100
						if t1 ~= 0 then
							a1 = x86_enc.XR_GP32
						else
							a1 = x86_enc.XR_GP64
						end
						a2 = mem64[g + ext.EG_RHS_VAL]
						a3 = line
						invoke xop_reg
					else
						a1 = mem64[g + ext.EG_RHS_VAL]
						a2 = line
						invoke xop_imm
					end
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				end

				addr.near @t0, ext.ext_x86_jcc_tbl
				a1 = mem64[t0 + kind * 8]
				a1 += t0
				a0 = ctx
				a2 = 1
				a3 = line
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = tgt
				a2 = line
				invoke xop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			else
				if kind == ext.GK_NZ then
					addr.near @a1, ext.ext_mn_cbz
					goto .a_cb_go
				end
				if kind == ext.GK_Z then
					addr.near @a1, ext.ext_mn_cbnz
					.a_cb_go:
					a0 = ctx
					a2 = 2
					a3 = line
					invoke alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = a64_enc.RCLS_W
					else
						a1 = a64_enc.RCLS_X
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = tgt
					a2 = line
					invoke aop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
					goto .ret
				end

				if kind >=s ext.GK_CMP_EQ then
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = a64_enc.RCLS_W
					else
						a1 = a64_enc.RCLS_X
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					t0 = mem64[g + ext.EG_RHS_REG]
					if t0 ~= 0 then
						t0 = mem64[g + ext.EG_REG]
						t1 = t0
						t1 &= 0x100
						if t1 ~= 0 then
							a1 = a64_enc.RCLS_W
						else
							a1 = a64_enc.RCLS_X
						end
						a2 = mem64[g + ext.EG_RHS_VAL]
						a3 = line
						invoke aop_reg
					else
						a1 = mem64[g + ext.EG_RHS_VAL]
						a2 = line
						invoke aop_imm
					end
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				end

				addr.near @t0, ext.ext_a64_bcc_tbl
				t1 = kind
				t1 -= 2
				a1 = mem64[t0 + t1 * 8]
				a1 += t0
				a0 = ctx
				a2 = 1
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = tgt
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			end
			.ret:
		end
		ret
	end

// emit_true_branch(a0=ctx, a1=guard_ptr, a2=target_expr, a3=line)
// Emits a direct branch to target_expr when guard is TRUE (for `if <guard> then break|continue|goto end`).
emit_true_branch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, g @ abi.s1, line @ abi.s2, kind @ abi.s3, tgt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
			ctx = a0
			g = a1
			tgt = a2
			line = a3
			kind = mem64[g + ext.EG_KIND]

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if kind <=s ext.GK_Z then
					a0 = ctx
					addr.near @a1, ext.ext_mn_test
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke xop_reg
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				elseif kind >=s ext.GK_CMP_EQ then
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = x86_enc.XR_GP32
					else
						a1 = x86_enc.XR_GP64
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					t0 = mem64[g + ext.EG_RHS_REG]
					if t0 ~= 0 then
						t0 = mem64[g + ext.EG_REG]
						t1 = t0
						t1 &= 0x100
						if t1 ~= 0 then
							a1 = x86_enc.XR_GP32
						else
							a1 = x86_enc.XR_GP64
						end
						a2 = mem64[g + ext.EG_RHS_VAL]
						a3 = line
						invoke xop_reg
					else
						a1 = mem64[g + ext.EG_RHS_VAL]
						a2 = line
						invoke xop_imm
					end
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				end

				addr.near @t0, ext.ext_x86_tjcc_tbl
				a1 = mem64[t0 + kind * 8]
				a1 += t0
				a0 = ctx
				a2 = 1
				a3 = line
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = tgt
				a2 = line
				invoke xop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			else
				if kind == ext.GK_NZ then
					addr.near @a1, ext.ext_mn_cbnz
					goto .etb_a_cb_go
				end
				if kind == ext.GK_Z then
					addr.near @a1, ext.ext_mn_cbz
					.etb_a_cb_go:
					a0 = ctx
					a2 = 2
					a3 = line
					invoke alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = a64_enc.RCLS_W
					else
						a1 = a64_enc.RCLS_X
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = tgt
					a2 = line
					invoke aop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
					goto .etb_ret
				end

				if kind >=s ext.GK_CMP_EQ then
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					t0 = mem64[g + ext.EG_REG]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						a1 = a64_enc.RCLS_W
					else
						a1 = a64_enc.RCLS_X
					end
					a2 = t0
					a2 &= 0xFF
					a3 = line
					invoke aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					t0 = mem64[g + ext.EG_RHS_REG]
					if t0 ~= 0 then
						t0 = mem64[g + ext.EG_REG]
						t1 = t0
						t1 &= 0x100
						if t1 ~= 0 then
							a1 = a64_enc.RCLS_W
						else
							a1 = a64_enc.RCLS_X
						end
						a2 = mem64[g + ext.EG_RHS_VAL]
						a3 = line
						invoke aop_reg
					else
						a1 = mem64[g + ext.EG_RHS_VAL]
						a2 = line
						invoke aop_imm
					end
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				end

				addr.near @t0, ext.ext_a64_tbcc_tbl
				t1 = kind
				t1 -= 2
				a1 = mem64[t0 + t1 * 8]
				a1 += t0
				a0 = ctx
				a2 = 1
				a3 = line
				invoke alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = tgt
				a2 = line
				invoke aop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			end
			.etb_ret:
		end
		ret
	end

// emit_direct_match_br(a0=ctx, a1=reg, a2=is_zero, a3=case_expr, a4=target_expr, a5=line)
// Direct dispatch: branches directly to explicit target_expr when reg == case_val (0 skip/exit jumps)
emit_direct_match_br:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, reg @ abi.s1, case_e @ abi.s2, tgt_e @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_zero: u64, insn: u64), align 16
			ctx = a0
			reg = a1
			mem64[stack + frame.is_zero] = a2
			case_e = a3
			tgt_e = a4
			line = a5

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				// x86-64: test r, r (if zero) or cmp r, case_expr; then jz target_expr
				t0 = mem64[stack + frame.is_zero]
				if t0 ~= 0 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_test
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = x86_enc.XR_GP64
					a2 = reg
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = x86_enc.XR_GP64
					a2 = reg
					a3 = line
					invoke xop_reg
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				else
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = x86_enc.XR_GP64
					a2 = reg
					a3 = line
					invoke xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = case_e
					a2 = line
					invoke xop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				end
				a0 = ctx
				addr.near @a1, ext.ext_mn_jz
				a2 = 1
				a3 = line
				invoke alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = tgt_e
				a2 = line
				invoke xop_imm
				a0 = ctx
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke emit_stmt
			else
				t0 = mem64[stack + frame.is_zero]
				if t0 ~= 0 then
					a0 = ctx
					addr.near @a1, ext.ext_mn_cbz
					a2 = 2
					a3 = line
					invoke alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = reg
					a3 = line
					invoke aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = tgt_e
					a2 = line
					invoke aop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				else
					a0 = ctx
					addr.near @a1, ext.ext_mn_cmp
					a2 = 2
					a3 = line
					invoke alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = reg
					a3 = line
					invoke aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = case_e
					a2 = line
					invoke aop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
					a0 = ctx
					addr.near @a1, ext.ext_mn_beq
					a2 = 1
					a3 = line
					invoke alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = tgt_e
					a2 = line
					invoke aop_imm
					a0 = ctx
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke emit_stmt
				end
			end
		end
		ret
	end

// ---- Private Label Helpers ----

// new_priv(a0=ctx, a1=line) -> r0=sym_idx
new_priv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = mem64[a0 + ext.EC_FILE]
		a0 = mem64[a0 + ext.EC_MOD]
		tail_invoke core.create_priv_label
	end

// place_priv(a0=ctx, a1=sym_idx, a2=line)
place_priv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0
		t0 = 0
		mem64[a0 + ext.EC_LAST_TERM] = t0
		a5 = a2
		a4 = mem64[a0 + ext.EC_FILE]
		a3 = mem64[a0 + ext.EC_BITS]
		a2 = mem64[a0 + ext.EC_SCOPE_PTR]
		a2 = mem64[a2]
		t0 = mem64[a0 + ext.EC_MOD]
		a0 = a1
		a1 = t0
		tail_invoke core.place_priv_label
	end

