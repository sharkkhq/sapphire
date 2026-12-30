// src/compiler/ir/direct_stmt.asm — Direct Hydro Function & Statement -> Sapphire Machine Statement Lowering
// Lowers typed Hydro functions directly into STMT_LABEL, STMT_INSN, ST_FRAMES_BUF,
// and structured ST_PROVE_ANNOTS without generating assembly text.

// SemIR wire IDs not re-exported by ir_builder. This unit is included
// inside the EXE text region, where module imports are not legal.
enum IrOp
	CONST = 1
	MOV = 2
	ADD = 3
	SUB = 4
	MUL = 5
	UDIV = 6
	SDIV = 7
	UREM = 8
	SREM = 9
	NEG = 10
	AND = 11
	OR = 12
	XOR = 13
	NOT = 14
	SHL = 15
	SHR = 16
	SAR = 17
	EQ = 23
	NE = 24
	ULT = 25
	ULE = 26
	SLT = 27
	SLE = 28
	LOAD = 30
	STORE = 31
	ADDR_STACK = 32
	CALL = 34
	CBR = 37
	RET = 38
	ARG = 42
	BARRIER = 44
	UNKNOWN = 47
end
enum CfKind
	JCC = 2
	RET = 6
end
enum RegRole
	ARG0 = 1
	RET0 = 7
	RET1 = 8
	T0 = 19
end

// IrFunc arrays share the pointer/u32 length/u32 capacity prefix. Keep IDs,
// never element addresses, across appends to the same array.
assert ir_builder.IrBlock.SIZE == 48
assert ir_builder.IrOrigin.SIZE == 32
assert ir_builder.IrVal.SIZE == 64
assert ir_builder.IrInst.SIZE == 64
contract _append
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_append:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0
		let array @ abi.s0, stride @ abi.s1, index @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			array = a0
			stride = a1
			index = mem32[array + 8]
			tmp = mem32[array + 12]
			if index == tmp then
				a0 = mem64[array]
				a1 = index
				a2 = stride
				a3 = index
				a3 += 1
				invoke direct_lower._grow_arena_array
				mem64[array] = r0
				mem32[array + 12] = r1
			end
			tmp = index
			tmp += 1
			mem32[array + 8] = tmp
			index *= stride
			r0 = mem64[array]
			r0 += index
			tmp = 0
			a2 = r0
			repeat
				mem64[a2] = tmp
				mem64[a2 + 8] = tmp
				a2 += 16
				stride -= 16
			until stride == 0
		end
		ret
	end

contract _block
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, graph @ abi.s0, bits_set @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			graph = mem64[a0 + direct_expr.Function.ir]
			bits_set = a1
			a0 = graph
			a0 += ir_builder.IrFunc.blocks
			a1 = ir_builder.IrBlock.SIZE
			invoke _append
			mem32[r0 + ir_builder.IrBlock.flags] = bits_set
			tmp = -1
			mem64[r0 + ir_builder.IrBlock.succ0] = tmp
			mem64[r0 + ir_builder.IrBlock.label_sym] = tmp
			tmp = mem32[graph + ir_builder.IrFunc.block_len]
			tmp -= 1
			mem32[r0 + ir_builder.IrBlock.id] = tmp
			r0 = tmp
		end
		ret
	end

contract _edge
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
_edge:
	do
		let f @ abi.arg0, target @ abi.arg1, offset @ abi.arg2, source @ abi.arg3, tmp @ abi.t0, stride @ abi.t1
		source = mem64[f + direct_expr.Function.block]
		if source >=s 0 then
			f = mem64[f + direct_expr.Function.ir]
			f = mem64[f + ir_builder.IrFunc.blocks]
			stride = ir_builder.IrBlock.SIZE
			source *= stride
			source += f
			mem32[source + offset] = target
			target *= stride
			target += f
			tmp = mem32[target + ir_builder.IrBlock.pred_count]
			tmp += 1
			mem32[target + ir_builder.IrBlock.pred_count] = tmp
		end
		ret
	end

contract _origin
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_origin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, f @ abi.s0, line @ abi.s1, graph @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			f = a0
			line = mem32[a1 + defs.AstNode.line]
			if line == 0 then
				line = mem64[f + direct_expr.Function.line]
			end
			graph = mem64[f + direct_expr.Function.ir]
			a0 = graph
			a0 += ir_builder.IrFunc.origins
			a1 = ir_builder.IrOrigin.SIZE
			invoke _append
			mem64[r0 + ir_builder.IrOrigin.line] = line
			tmp = mem64[f + direct_expr.Function.machine]
			tmp = mem64[tmp + ext.EC_FILE]
			mem64[r0 + ir_builder.IrOrigin.file] = tmp
			tmp = mem64[graph + ir_builder.IrFunc.mod_idx]
			mem32[r0 + ir_builder.IrOrigin.mod_idx] = tmp
			r0 = mem32[graph + ir_builder.IrFunc.origin_len]
			r0 -= 1
		end
		ret
	end

contract _typed_value
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_typed_value:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, graph @ abi.s1, tid @ abi.s2, result @ abi.s3, origin @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			tid = a1
			origin = a2
			graph = mem64[f + direct_expr.Function.ir]
			a0 = graph
			a0 += ir_builder.IrFunc.vals
			a1 = ir_builder.IrVal.SIZE
			invoke _append
			result = r0
			tmp = mem32[graph + ir_builder.IrFunc.val_len]
			tmp -= 1
			mem32[result + ir_builder.IrVal.id] = tmp
			mem32[result + ir_builder.IrVal.type_id] = tid
			mem32[result + ir_builder.IrVal.origin_idx] = origin
			tmp = -1
			mem32[result + ir_builder.IrVal.home_reg] = tmp
			mem64[result + ir_builder.IrVal.spill_slot] = tmp
			mem64[result + ir_builder.IrVal.def_inst] = tmp
			mem32[result + ir_builder.IrVal.last_use] = tmp
			a0 = f
			a1 = tid
			invoke direct_expr.representation
			tmp = mem32[r0 + defs.TypeDesc.size]
			other = mem32[r0 + defs.TypeDesc.kind]
			a1 = ir_builder.IrRegClass.GP
			a2 = 0
			match other
				when defs.TY_INT then
					a2 = ir_builder.IRVF_SIGNED
				when defs.TY_FLOAT then
					a1 = ir_builder.IrRegClass.FP
					a2 = ir_builder.IRVF_FLOAT
				when defs.TY_VEC then
					a1 = ir_builder.IrRegClass.VEC
					a2 = ir_builder.IRVF_VEC
					other = mem32[graph + ir_builder.IrFunc.flags]
					other |= ir_builder.IRFF_HAS_VECS
					mem32[graph + ir_builder.IrFunc.flags] = other
					if tmp == 12 then
						tmp = 16
					end
				when defs.TY_STRUCT, defs.TY_ARRAY then
					tmp = 8
					a2 = ir_builder.IRVF_ADDR_TAKEN
			end
			if tmp == 0 then
				tmp = 8
			end
			tmp <<= 3
			mem16[result + ir_builder.IrVal.width] = tmp:32
			mem8[result + ir_builder.IrVal.reg_class] = a1:32
			mem32[result + ir_builder.IrVal.flags] = a2
			r0 = result
		end
		ret
	end

// dst=-2 creates a typed expression result. Slots use stable virtual IDs;
// assignments to a mutable slot update its live range rather than its declaration.
contract _inst
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_inst:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, graph @ abi.s1, item @ abi.s2, dest @ abi.s3, origin @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(opcode: u64, left: u64, right: u64), align 16
			f = a0
			graph = mem64[f + direct_expr.Function.ir]
			item = a1
			dest = a3
			mem64[stack + frame.opcode] = a2
			mem64[stack + frame.left] = a4
			mem64[stack + frame.right] = a5
			invoke _origin
			origin = r0
			tmp = -2
			if dest == tmp then
				a0 = f
				a1 = mem32[item + defs.AstNode.type_id]
				a2 = origin
				invoke _typed_value
				dest = mem32[r0 + ir_builder.IrVal.id]
			end
			a0 = graph
			a0 += ir_builder.IrFunc.insts
			a1 = ir_builder.IrInst.SIZE
			invoke _append
			mem32[r0 + ir_builder.IrInst.origin_idx] = origin
			tmp = mem64[stack + frame.opcode]
			mem16[r0 + ir_builder.IrInst.op] = tmp:32
			other = mem64[item + defs.AstNode.val]
			mem64[r0 + ir_builder.IrInst.imm] = other
			other = -1
			mem32[r0 + ir_builder.IrInst.target_sym] = other
			mem32[r0 + ir_builder.IrInst.src2] = other
			mem32[r0 + ir_builder.IrInst.dst] = dest
			other = mem64[stack + frame.left]
			mem32[r0 + ir_builder.IrInst.src0] = other
			other = mem64[stack + frame.right]
			mem32[r0 + ir_builder.IrInst.src1] = other
			a1 = mem64[f + direct_expr.Function.block]
			mem32[r0 + ir_builder.IrInst.block_id] = a1
			a2 = ir_builder.IrBlock.SIZE
			a2 *= a1
			other = mem64[graph + ir_builder.IrFunc.blocks]
			a2 += other
			a3 = mem32[graph + ir_builder.IrFunc.inst_len]
			a3 -= 1
			other = mem32[a2 + ir_builder.IrBlock.inst_count]
			if other == 0 then
				mem32[a2 + ir_builder.IrBlock.first_inst] = a3
			end
			other += 1
			mem32[a2 + ir_builder.IrBlock.inst_count] = other
			a4 = mem64[graph + ir_builder.IrFunc.vals]
			other = 64
			mem16[r0 + ir_builder.IrInst.width] = other:32
			if dest >=s 0 then
				dest <<= 6
				dest += a4
				other = mem16[dest + ir_builder.IrVal.width]
				mem16[r0 + ir_builder.IrInst.width] = other:32
				other = mem32[dest + ir_builder.IrVal.flags]
				other &= ir_builder.IRVF_SIGNED
				mem16[r0 + ir_builder.IrInst.flags] = other:32
				other = mem32[dest + ir_builder.IrVal.flags]
				other &= ir_builder.IRVF_PARAM
				if other == 0 then
					other = mem32[dest + ir_builder.IrVal.def_inst]
					other = sext32(other)
					if other <s 0 then
						mem32[dest + ir_builder.IrVal.def_block] = a1
						mem32[dest + ir_builder.IrVal.def_inst] = a3
					end
				end
			end
			a5 = ir_builder.IrInst.src0
			while a5 <=u ir_builder.IrInst.src1 do
				other = mem32[r0 + a5]
				a5 += 4
				other = sext32(other)
				if other <s 0 then
					continue
				end
				other <<= 6
				other += a4
				a1 = mem32[other + ir_builder.IrVal.first_use]
				if a1 >u a3 then
					mem32[other + ir_builder.IrVal.first_use] = a3
				end
				mem32[other + ir_builder.IrVal.last_use] = a3
			end
			match tmp
				when IrOp.LOAD, IrOp.STORE then
					other = ir_builder.IR_MEM_READ
					if tmp == IrOp.STORE then
						other = ir_builder.IR_MEM_WRITE
					end
					mem8[r0 + ir_builder.IrInst.mem_flags] = other:32
					other = mem16[r0 + ir_builder.IrInst.flags]
					other |= ir_builder.IRIF_ALIAS_MAY
					mem16[r0 + ir_builder.IrInst.flags] = other:32
				when IrOp.BARRIER then
					other = ir_builder.IRIF_EXACT_BARR
					mem16[r0 + ir_builder.IrInst.flags] = other:32
					other = mem32[graph + ir_builder.IrFunc.flags]
					other |= ir_builder.IRFF_HAS_EXACT
					mem32[graph + ir_builder.IrFunc.flags] = other
					other = mem32[graph + ir_builder.IrFunc.call_effects]
					other |= ir_builder.IRCE_EXACT_BARRIER
					mem32[graph + ir_builder.IrFunc.call_effects] = other
				when IrOp.CALL then
					other = ir_builder.IR_CF_CALL
					mem8[r0 + ir_builder.IrInst.cf_kind] = other:32
					other = mem32[item + defs.AstNode.c]
					mem32[r0 + ir_builder.IrInst.aux] = other
					other = mem32[item + defs.AstNode.d]
					mem32[r0 + ir_builder.IrInst.target_sym] = other
					other = mem32[graph + ir_builder.IrFunc.flags]
					other &= ~ir_builder.IRFF_LEAF
					other |= ir_builder.IRFF_HAS_CALLS
					mem32[graph + ir_builder.IrFunc.flags] = other
					other = mem32[graph + ir_builder.IrFunc.call_effects]
					other |= ir_builder.IRCE_READS | ir_builder.IRCE_WRITES
					mem32[graph + ir_builder.IrFunc.call_effects] = other
				when IrOp.RET then
					other = CfKind.RET
					mem8[r0 + ir_builder.IrInst.cf_kind] = other:32
					other = mem32[a2 + ir_builder.IrBlock.flags]
					other |= ir_builder.IRBF_EXIT
					mem32[a2 + ir_builder.IrBlock.flags] = other
					other = -1
					mem64[f + direct_expr.Function.block] = other
				when IrOp.CBR then
					other = CfKind.JCC
					mem8[r0 + ir_builder.IrInst.cf_kind] = other:32
					other = mem32[a2 + ir_builder.IrBlock.succ0]
					mem32[r0 + ir_builder.IrInst.target_sym] = other
					other = mem32[a2 + ir_builder.IrBlock.succ1]
					mem32[r0 + ir_builder.IrInst.aux] = other
			end
		end
		ret
	end

contract _slot_id
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_slot_id:
	do
		let a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0
		frame save abi.lr, align 16
			if a1 ~= 0 then
				invoke direct_expr.symbol
				tmp = mem32[r0 + defs.Sym.kind]
				if tmp == defs.SYMK_PARAM then
					goto .slot
				elseif tmp == defs.SYMK_LOCAL then
					.slot:
					r0 = mem32[r0 + defs.Sym.slot]
					goto .done
				end
			end
			r0 = -1
			.done:
		end
		ret
	end

_binary_ops: byte IrOp.ADD, IrOp.SUB, IrOp.MUL, IrOp.AND, IrOp.OR, IrOp.XOR, IrOp.SHL, IrOp.SHR, IrOp.EQ, IrOp.NE, IrOp.ULT, IrOp.ULE, IrOp.ULT, IrOp.ULE, IrOp.AND, IrOp.OR, IrOp.UDIV, IrOp.UREM

contract _ir_expr
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_ir_expr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, left @ abi.s2, right @ abi.s3, op @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cur: u64, words: u64), align 16
			f = a0
			left = -1
			right = -1
			if a1 == 0 then
				r0 = -1
				goto .done
			end
			invoke direct_expr.node
			item = r0
			tmp = mem32[item + defs.AstNode.kind]
			op = IrOp.CONST
			match tmp
				when defs.NK_IDENT then
					a0 = f
					a1 = mem32[item + defs.AstNode.d]
					invoke _slot_id
					if r0 >=s 0 then
						goto .done
					end
				when defs.NK_CALL, defs.NK_METHOD_CALL, defs.NK_RECORD_LIT then
					op = IrOp.UNKNOWN
					if tmp == defs.NK_RECORD_LIT then
						a1 = mem32[item + defs.AstNode.a]
						goto .args
					elseif tmp == defs.NK_METHOD_CALL then
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						invoke _ir_expr
						left = r0
					end
					tmp = mem32[item + defs.AstNode.op]
					if tmp == defs.INTR_NONE then
						op = IrOp.CALL
						tmp = mem32[item + defs.AstNode.flags]
						movi @other, defs.NFLG_INDIRECT_CALL
						tmp &= other
						if tmp ~= 0 then
							a0 = f
							a1 = mem32[item + defs.AstNode.a]
							invoke _ir_expr
							left = r0
						end
						a0 = f
						a1 = item
						invoke direct_expr.inline_result
						if r0 ~= 0 then
							a1 = r0
							a0 = f
							invoke _ir_expr
							goto .done
						end
					end
					a1 = mem32[item + defs.AstNode.b]
					.args:
					tmp = 0
					mem64[stack + frame.words] = tmp
					while a1 ~= 0 do
						mem64[stack + frame.cur] = a1
						a0 = f
						invoke direct_expr.is_span
						tmp = mem64[stack + frame.words]
						tmp += r0
						tmp += 1
						mem64[stack + frame.words] = tmp
						a1 = mem64[stack + frame.cur]
						a0 = f
						invoke _ir_expr
						a4 = r0
						a0 = f
						a1 = item
						a2 = IrOp.ARG
						a3 = -1
						a5 = -1
						invoke _inst
						a0 = f
						a1 = mem64[stack + frame.cur]
						invoke direct_expr.node
						a1 = mem32[r0 + defs.AstNode.next]
					end
					if op == IrOp.CALL then
						tmp = mem64[f + direct_expr.Function.arguments]
						if tmp == 4 then
							tmp = mem64[stack + frame.words]
							other = mem32[item + defs.AstNode.kind]
							if other == defs.NK_METHOD_CALL then
								tmp += 1
							end
							tmp <<= 3
						else
							tmp = mem32[item + defs.AstNode.flags]
							tmp &= defs.NFLG_NATIVE_SEVEN
							if tmp ~= 0 then
								tmp = mem64[state + sapphire.ST_ARCH]
								if tmp == sapphire.ARCH_AARCH64 then
									tmp = 0
								else
									tmp = 8
								end
							end
						end
						if tmp ~= 0 then
							other = mem64[f + direct_expr.Function.outgoing]
							if tmp >u other then
								mem64[f + direct_expr.Function.outgoing] = tmp
							end
						end
					end
				when defs.NK_BINARY, defs.NK_INDEX, defs.NK_SPAN_CTOR, defs.NK_SUBSPAN then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke _ir_expr
					left = r0
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke _ir_expr
					right = r0
					op = IrOp.UNKNOWN
					tmp = mem32[item + defs.AstNode.kind]
					if tmp == defs.NK_BINARY then
						tmp = mem32[item + defs.AstNode.op]
						tmp -= defs.OP_ADD
						addr.near @other, _binary_ops
						op = mem8[other + tmp]
						if left >=s 0 then
							tmp = mem64[f + direct_expr.Function.ir]
							tmp = mem64[tmp + ir_builder.IrFunc.vals]
							other = left
							other <<= 6
							tmp += other
							tmp = mem32[tmp + ir_builder.IrVal.flags]
							tmp &= ir_builder.IRVF_SIGNED
							if tmp ~= 0 then
								match op
									when IrOp.UDIV, IrOp.UREM, IrOp.SHR then
										op += 1
									when IrOp.ULT, IrOp.ULE then
										op += 2
								end
							end
						end
					elseif tmp == defs.NK_INDEX then
						op = IrOp.LOAD
					end
				when defs.NK_FIELD then
					op = IrOp.LOAD
					goto .first
				when defs.NK_UNARY then
					tmp = mem32[item + defs.AstNode.op]
					op = IrOp.NOT
					match tmp
						when defs.OP_NEG then
							op = IrOp.NEG
						when defs.OP_ADDR then
							op = IrOp.ADDR_STACK
						when defs.OP_DEREF then
							op = IrOp.LOAD
					end
					goto .first
				when defs.NK_CAST, defs.NK_RECORD_FIELD then
					op = IrOp.MOV
					.first:
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke _ir_expr
					left = r0
			end
			a0 = f
			a1 = item
			a2 = op
			a3 = -2
			tmp = mem32[item + defs.AstNode.type_id]
			if tmp == defs.TY_ID_VOID then
				a3 = -1
			end
			a4 = left
			a5 = right
			invoke _inst
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_BINARY then
				tmp = mem32[item + defs.AstNode.op]
				if tmp == defs.OP_GT then
					goto .reverse
				elseif tmp == defs.OP_GE then
					.reverse:
					mem32[r0 + ir_builder.IrInst.src0] = right
					mem32[r0 + ir_builder.IrInst.src1] = left
				end
			end
			r0 = mem32[r0 + ir_builder.IrInst.dst]
			r0 = sext32(r0)
			.done:
		end
		ret
	end

contract _ir_return
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_ir_return:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, id @ abi.s1, role @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			f = a0
			id = a1
			role = a2
			if a3 <s 0 then
				r0 = -1
				goto .done
			end
			a4 = a3
			a0 = f
			a1 = id
			invoke direct_expr.node
			a1 = r0
			a0 = f
			a2 = IrOp.MOV
			a3 = -2
			a5 = -1
			invoke _inst
			mem8[r0 + ir_builder.IrInst.fixed_dst] = role:32
			tmp = ir_builder.IRIF_PARALLEL_CPY | ir_builder.IRIF_FIXED_REG
			mem16[r0 + ir_builder.IrInst.flags] = tmp:32
			id = mem32[r0 + ir_builder.IrInst.dst]
			tmp = mem64[f + direct_expr.Function.ir]
			r0 = mem64[tmp + ir_builder.IrFunc.vals]
			tmp = id
			tmp <<= 6
			r0 += tmp
			// The copy has the constraint, not the source lifetime: arg0/arg1
			// may still be needed when the other half of a pair is staged.
			tmp = mem32[r0 + ir_builder.IrVal.flags]
			tmp |= ir_builder.IRVF_RET
			mem32[r0 + ir_builder.IrVal.flags] = tmp
			r0 = id
			.done:
		end
		ret
	end

contract _ir_binding
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_ir_binding:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, binding @ abi.s1, role @ abi.s2, direction @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			invoke direct_expr.node
			binding = r0
			role = mem64[binding + defs.AstNode.val]
			if role >=u defs.ASM_ROLE_T0 then
				role += RegRole.T0 - defs.ASM_ROLE_T0
			else
				role += RegRole.ARG0
			end
			direction = mem32[binding + defs.AstNode.op]
			a0 = f
			a1 = mem32[binding + defs.AstNode.a]
			if direction == 1 then
				invoke _ir_expr
				a4 = r0
				a3 = -1
			else
				invoke direct_expr.node
				a1 = mem32[r0 + defs.AstNode.d]
				a0 = f
				invoke _slot_id
				a3 = r0
				a4 = -1
			end
			a0 = f
			a1 = binding
			a2 = IrOp.MOV
			a5 = -1
			invoke _inst
			tmp = ir_builder.IRIF_FIXED_REG | ir_builder.IRIF_PARALLEL_CPY
			mem16[r0 + ir_builder.IrInst.flags] = tmp:32
			if direction == 1 then
				mem8[r0 + ir_builder.IrInst.fixed_dst] = role:32
			else
				mem8[r0 + ir_builder.IrInst.fixed_src0] = role:32
			end
			r0 = mem32[binding + defs.AstNode.next]
		end
		ret
	end

contract _ir_stmt
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_ir_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, cur @ abi.s2, target @ abi.s3, join @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(outer_break: u64, outer_continue: u64, header: u64, body_id: u64, arm_id: u64, source: u64), align 16
			f = a0
			if a1 == 0 then
				goto .done
			end
			invoke direct_expr.node
			item = r0
			tmp = mem32[item + defs.AstNode.kind]
			match tmp
				when defs.NK_BLOCK, defs.NK_CONST_FOR then
					cur = mem32[item + defs.AstNode.a]
					if tmp == defs.NK_CONST_FOR then
						cur = mem32[item + defs.AstNode.d]
					end
					while cur ~= 0 do
						a0 = f
						a1 = cur
						invoke _ir_stmt
						tmp = mem64[f + direct_expr.Function.block]
						if tmp <s 0 then
							goto .done
						end
						a0 = f
						a1 = cur
						invoke direct_expr.node
						cur = mem32[r0 + defs.AstNode.next]
					end
				when defs.NK_CONST_IF, defs.NK_DEFER then
					a1 = mem32[item + defs.AstNode.a]
					if tmp == defs.NK_CONST_IF then
						tmp = mem64[item + defs.AstNode.val]
						if tmp == 0 then
							goto .done
						elseif tmp == 1 then
							a1 = mem32[item + defs.AstNode.b]
						else
							a1 = mem32[item + defs.AstNode.c]
						end
					end
					a0 = f
					invoke _ir_stmt
				when defs.NK_LOCAL, defs.NK_LOCAL2, defs.NK_ASSIGN then
					target = item
					if tmp == defs.NK_ASSIGN then
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						invoke direct_expr.node
						target = r0
						tmp = mem32[target + defs.AstNode.kind]
						if tmp ~= defs.NK_IDENT then
							a0 = f
							a1 = mem32[target + defs.AstNode.a]
							invoke _ir_expr
							cur = r0
							tmp = mem32[target + defs.AstNode.kind]
							if tmp == defs.NK_INDEX then
								a0 = f
								a1 = mem32[target + defs.AstNode.b]
								invoke _ir_expr
								a5 = r0
								a0 = f
								a1 = target
								a2 = IrOp.ADD
								a3 = -2
								a4 = cur
								invoke _inst
								cur = mem32[r0 + ir_builder.IrInst.dst]
							end
							a0 = f
							a1 = mem32[item + defs.AstNode.b]
							invoke _ir_expr
							a5 = r0
							a4 = cur
							a1 = target
							a2 = IrOp.STORE
							a3 = -1
							a0 = f
							invoke _inst
							cur = r0
							a0 = f
							a1 = mem32[target + defs.AstNode.type_id]
							invoke direct_expr.representation
							tmp = mem32[r0 + defs.TypeDesc.size]
							match tmp
								when 1, 2, 4, 8, 16, 32 then
									tmp <<= 3
									mem16[cur + ir_builder.IrInst.width] = tmp:32
							end
							goto .done
						end
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke _ir_expr
					cur = r0
					.bind:
					a0 = f
					a1 = mem32[target + defs.AstNode.d]
					invoke _slot_id
					if r0 >=s 0 then
						a3 = r0
						a4 = cur
						a5 = -1
						a2 = IrOp.MOV
						if cur <s 0 then
							a2 = IrOp.UNKNOWN
						end
						tmp = mem32[item + defs.AstNode.kind]
						if tmp == defs.NK_ASSIGN then
							tmp = mem32[item + defs.AstNode.op]
							if tmp ~= defs.TK_EQ then
								a4 = a3
								a5 = cur
								a2 = IrOp.UDIV
								if tmp ~= defs.TK_SLASH_EQ then
									tmp -= defs.TK_PLUS_EQ
									addr.near @other, _binary_ops
									a2 = mem8[other + tmp]
								end
								other = mem32[target + defs.AstNode.type_id]
								if other ~= 0 then
									mem64[stack + frame.source] = a2
									a0 = f
									a1 = other
									invoke direct_expr.representation
									other = mem32[r0 + defs.TypeDesc.kind]
									a2 = mem64[stack + frame.source]
									if other == defs.TY_INT then
										if a2 == IrOp.UDIV then
											a2 = IrOp.SDIV
										elseif a2 == IrOp.SHR then
											a2 = IrOp.SAR
										end
									end
								end
							end
						end
						a0 = f
						a1 = target
						invoke _inst
						tmp = mem32[item + defs.AstNode.kind]
						if tmp == defs.NK_LOCAL2 then
							tmp = RegRole.RET0
							if target ~= item then
								tmp = RegRole.RET1
							end
							mem8[r0 + ir_builder.IrInst.fixed_src0] = tmp:32
							tmp = ir_builder.IRIF_FIXED_REG | ir_builder.IRIF_PARALLEL_CPY
							mem16[r0 + ir_builder.IrInst.flags] = tmp:32
						end
					end
					if target == item then
						tmp = mem32[item + defs.AstNode.kind]
						if tmp == defs.NK_LOCAL2 then
							a0 = f
							a1 = mem32[item + defs.AstNode.c]
							invoke direct_expr.node
							target = r0
							cur = -1
							goto .bind
						end
					end
				when defs.NK_EXPR_STMT then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke _ir_expr
				when defs.NK_RETURN then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke _ir_expr
					cur = r0
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke _ir_expr
					target = r0
					// Both sources are evaluated before the fixed ABI destinations.
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					a2 = RegRole.RET0
					a3 = cur
					invoke _ir_return
					cur = r0
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					a2 = RegRole.RET1
					a3 = target
					invoke _ir_return
					a5 = r0
					a4 = cur
					a3 = -1
					a2 = IrOp.RET
					a1 = item
					goto .emit
				when defs.NK_BREAK, defs.NK_CONTINUE then
					a1 = mem64[f + direct_expr.Function.break_label]
					if tmp == defs.NK_CONTINUE then
						a1 = mem64[f + direct_expr.Function.continue_label]
					end
					a0 = f
					a2 = ir_builder.IrBlock.succ0
					invoke _edge
					tmp = -1
					mem64[f + direct_expr.Function.block] = tmp
				when defs.NK_ASM_PORTABLE, defs.NK_ASM_TARGET, defs.NK_RAW_ASM then
					a0 = item
					invoke _active_assembly
					if r0 == 0 then
						goto .done
					end
					a0 = item
					invoke _is_comment_only_raw_asm
					if r0 ~= 0 then
						goto .done
					end
					cur = mem32[item + defs.AstNode.a]
					while cur ~= 0 do
						a0 = f
						a1 = cur
						invoke _ir_binding
						cur = r0
					end
					a0 = f
					a1 = ir_builder.IRBF_EXACT_ASM
					invoke _block
					target = r0
					a0 = f
					a1 = target
					a2 = ir_builder.IrBlock.succ0
					invoke _edge
					mem64[f + direct_expr.Function.block] = target
					a0 = f
					a1 = item
					a2 = IrOp.BARRIER
					a3 = -1
					a4 = -1
					a5 = -1
					invoke _inst
					cur = mem32[item + defs.AstNode.b]
					while cur ~= 0 do
						a0 = f
						a1 = cur
						invoke _ir_binding
						cur = r0
					end
					a0 = f
					a1 = 0
					invoke _block
					join = r0
					goto .join
				when defs.NK_IF, defs.NK_WHILE, defs.NK_FOR_RANGE, defs.NK_MATCH then
					other = -1
					mem64[stack + frame.header] = other
					if tmp == defs.NK_FOR_RANGE then
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						invoke _ir_expr
						cur = r0
						a0 = f
						a1 = mem32[item + defs.AstNode.d]
						invoke _slot_id
						a3 = r0
						a0 = f
						a1 = item
						a2 = IrOp.MOV
						a4 = cur
						a5 = -1
						invoke _inst
						goto .loop
					elseif tmp == defs.NK_WHILE then
						.loop:
						tmp = mem64[f + direct_expr.Function.break_label]
						mem64[stack + frame.outer_break] = tmp
						tmp = mem64[f + direct_expr.Function.continue_label]
						mem64[stack + frame.outer_continue] = tmp
						a0 = f
						a1 = ir_builder.IRBF_LOOP_HEADER
						invoke _block
						mem64[stack + frame.header] = r0
						mem64[f + direct_expr.Function.continue_label] = r0
						a1 = r0
						a0 = f
						a2 = ir_builder.IrBlock.succ0
						invoke _edge
						tmp = mem64[stack + frame.header]
						mem64[f + direct_expr.Function.block] = tmp
					end
					a0 = f
					a1 = 0
					invoke _block
					join = r0
					a1 = mem32[item + defs.AstNode.a]
					cur = mem32[item + defs.AstNode.b]
					tmp = mem32[item + defs.AstNode.kind]
					if tmp == defs.NK_FOR_RANGE then
						a1 = cur
						cur = mem32[item + defs.AstNode.c]
					end
					a0 = f
					invoke _ir_expr
					mem64[stack + frame.source] = r0
					.arm:
					target = join
					tmp = mem64[stack + frame.header]
					if tmp >=s 0 then
						mem64[f + direct_expr.Function.break_label] = join
					else
						tmp = mem32[item + defs.AstNode.c]
						other = mem32[item + defs.AstNode.kind]
						if other == defs.NK_MATCH then
							a0 = f
							a1 = cur
							invoke direct_expr.node
							tmp = mem32[r0 + defs.AstNode.next]
							mem64[stack + frame.arm_id] = tmp
							cur = mem32[r0 + defs.AstNode.b]
							tmp = 1
						end
						if tmp ~= 0 then
							a0 = f
							a1 = 0
							invoke _block
							target = r0
						end
					end
					a0 = f
					a1 = 0
					invoke _block
					mem64[stack + frame.body_id] = r0
					a1 = r0
					a0 = f
					a2 = ir_builder.IrBlock.succ0
					invoke _edge
					a0 = f
					a1 = target
					a2 = ir_builder.IrBlock.succ1
					invoke _edge
					a5 = -1
					tmp = mem32[item + defs.AstNode.kind]
					if tmp == defs.NK_FOR_RANGE then
						// The back edge needs the counter even if the body never names it.
						a0 = f
						a1 = mem32[item + defs.AstNode.d]
						invoke _slot_id
						a5 = r0
					end
					a0 = f
					a1 = item
					a2 = IrOp.CBR
					a3 = -1
					a4 = mem64[stack + frame.source]
					invoke _inst
					tmp = mem64[stack + frame.body_id]
					mem64[f + direct_expr.Function.block] = tmp
					a0 = f
					a1 = cur
					invoke _ir_stmt
					a1 = mem64[stack + frame.header]
					if a1 >=s 0 then
						a0 = f
						a2 = ir_builder.IrBlock.succ0
						invoke _edge
						tmp = mem64[stack + frame.outer_break]
						mem64[f + direct_expr.Function.break_label] = tmp
						tmp = mem64[stack + frame.outer_continue]
						mem64[f + direct_expr.Function.continue_label] = tmp
						goto .resume
					end
					if target ~= join then
						a0 = f
						a1 = join
						a2 = ir_builder.IrBlock.succ0
						invoke _edge
						mem64[f + direct_expr.Function.block] = target
						tmp = mem32[item + defs.AstNode.kind]
						if tmp == defs.NK_MATCH then
							cur = mem64[stack + frame.arm_id]
							if cur ~= 0 then
								goto .arm
							end
						end
						a0 = f
						a1 = mem32[item + defs.AstNode.c]
						invoke _ir_stmt
					end
					.join:
					a0 = f
					a1 = join
					a2 = ir_builder.IrBlock.succ0
					invoke _edge
					.resume:
					tmp = mem64[f + direct_expr.Function.ir]
					a0 = mem64[tmp + ir_builder.IrFunc.blocks]
					tmp = join
					other = ir_builder.IrBlock.SIZE
					tmp *= other
					a0 += tmp
					tmp = mem32[a0 + ir_builder.IrBlock.pred_count]
					if tmp == 0 then
						tmp = mem32[a0 + ir_builder.IrBlock.flags]
						tmp |= ir_builder.IRBF_TRAP_EXIT
						mem32[a0 + ir_builder.IrBlock.flags] = tmp
						join = -1
					end
					mem64[f + direct_expr.Function.block] = join
			end
			goto .done
			.emit:
			a0 = f
			invoke _inst
			.done:
		end
		ret
	end

// Only slot analysis runs with Hydro pinned. Register numbers in this table
// are physical target registers, not the renderer's GP selector indices.
contract _analyze
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_analyze:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let f @ abi.s0, fn @ abi.s1, slots @ abi.s2, count @ abi.s3, cur @ abi.s4, tmp @ abi.t0, other @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, ticks: codegen.SlotCtx), align 16
			f = a0
			fn = a1
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			tmp = mem64[f + direct_expr.Function.hydro]
			if_arch aarch64
				mov x28, @tmp // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @tmp // advise:ignore pin-clobber
			end
			a0 = mem32[fn + defs.AstNode.d]
			invoke sema.sym_ptr
			count = mem64[r0 + defs.Sym.aux]
			mem64[f + direct_expr.Function.count] = count
			cur = mem64[r0 + defs.Sym.val]
			a0 = mem32[r0 + defs.Sym.type_id]
			invoke emit_slots.repr_type
			tmp = mem32[r0 + defs.TypeDesc.size]
			r0 = 0
			if tmp >u 8 then
				r0 = 1
			end
			tmp = mem32[fn + defs.AstNode.op]
			tmp |= r0
			mem64[f + direct_expr.Function.pair] = tmp
			a0 = fn
			invoke emit_slots.param_words
			mem64[f + direct_expr.Function.parameters] = r0
			cur -= r0
			mem64[f + direct_expr.Function.stack_params] = cur
			a0 = mem32[fn + defs.AstNode.c]
			invoke emit_expr.assembly_mode
			mem64[f + direct_expr.Function.assembly] = r0
			slots = mem64[state + defs.State.slot_scratch]
			tmp = mem64[state + defs.State.slot_scratch_cap]
			if count >u tmp then
				a0 = count
				a0 <<= 5
				invoke hsys.mmap_anon
				if r0 == 0 then
					goto .restore
				end
				cur = r0
				if slots ~= 0 then
					a0 = slots
					a1 = mem64[state + defs.State.slot_scratch_cap]
					a1 <<= 5
					invoke hsys.munmap_anon
				end
				slots = cur
				mem64[state + defs.State.slot_scratch] = slots
				mem64[state + defs.State.slot_scratch_cap] = count
			end
			mem64[f + direct_expr.Function.slots] = slots
			cur = slots
			a0 = count
			a0 <<= 5
			a0 += slots
			tmp = 0
			other = -1
			while cur <u a0 do
				mem64[cur] = tmp
				mem64[cur + 8] = tmp
				mem32[cur + codegen.SlotInfo.score] = tmp
				mem32[cur + codegen.SlotInfo.reg] = other
				mem32[cur + codegen.SlotInfo.first_pos] = other
				mem32[cur + codegen.SlotInfo.last_pos] = tmp
				cur += codegen.SlotInfo.SIZE
			end
			cur = mem32[fn + defs.AstNode.a]
			while cur ~= 0 do
				a0 = cur
				invoke parser.node_ptr
				cur = mem32[r0 + defs.AstNode.next]
				a0 = mem32[r0 + defs.AstNode.d]
				a1 = slots
				a2 = count
				a3 = 1
				invoke emit_slots.record_slot_decl
				if r0 == 0 then
					goto .restore
				end
				tmp = 0
				mem32[r0 + codegen.SlotInfo.first_pos] = tmp
			end
			addr_stack @a4, frame.ticks
			tmp = 0
			mem64[a4 + codegen.SlotCtx.tick] = tmp
			mem64[a4 + codegen.SlotCtx.in_defer] = tmp
			a0 = mem32[fn + defs.AstNode.c]
			a1 = slots
			a2 = count
			a3 = 1
			invoke emit_slots.analyze_slots
			invoke codegen.compute_pin_s_mask
			a2 = r0
			a0 = slots
			a1 = count
			invoke emit_slots.reserve_reg_locals
			if r0 <s 0 then
				a0 = mem32[fn + defs.AstNode.line]
				addr.near @a1, _reg_budget
				invoke hsys.diag_err
				r0 = 0
				goto .restore
			end
			r0 = 1
			.restore:
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
		end
		ret
	end

// Return the high-water mark of nested expression saves. Siblings share
// storage. Only the right operand has to preserve a live temporary.
X86_DIVIDEND_MASK = (1 << 0) | (1 << 2)
A64_ATOMIC_MASK   = (1 << 11) | (1 << 12) | (1 << 13)

contract _need
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_need:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, live @ abi.s2, extra @ abi.s3, high @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(children: u64[3], position: u64, restricted: u64), align 16
			f = a0
			live = a2
			extra = 0
			high = 0
			mem64[stack + frame.children] = high
			mem64[stack + frame.children + 8] = high
			mem64[stack + frame.children + 16] = high
			mem64[stack + frame.restricted] = high
			if a1 == 0 then
				goto .done
			end
			invoke direct_expr.node
			item = r0
			tmp = mem32[item + defs.AstNode.kind]
			match tmp
				when defs.NK_LOCAL, defs.NK_ASSIGN, defs.NK_RECORD_FIELD then
					a1 = mem32[item + defs.AstNode.b]
					if tmp == defs.NK_RECORD_FIELD then
						a1 = mem32[item + defs.AstNode.a]
					end
					if a1 ~= 0 then
						a0 = f
						invoke _object_size
						if r0 ~= 0 then
							extra = 24
						end
						tmp = mem32[item + defs.AstNode.kind]
					end
			end
			if tmp == defs.NK_BINARY then
				a0 = f
				a1 = mem32[item + defs.AstNode.type_id]
				invoke direct_expr.representation
				tmp = mem32[r0 + defs.TypeDesc.kind]
				if tmp == defs.TY_VEC then
					tmp = mem32[r0 + defs.TypeDesc.elem]
					if tmp == defs.TY_ID_U8 then
						goto .byte_need
					end
					extra = 32
					goto .pair
				end
				tmp = defs.NK_BINARY
			end
			match tmp
				when defs.NK_ASM_PORTABLE, defs.NK_ASM_TARGET then
					a1 = mem32[item + defs.AstNode.a]
					while a1 ~= 0 do
						extra += 8
						a0 = f
						invoke direct_expr.node
						a1 = mem32[r0 + defs.AstNode.next]
					end
					goto .both
				when defs.NK_CALL, defs.NK_METHOD_CALL then
					extra = 0
					if tmp == defs.NK_METHOD_CALL then
						extra += 1
					else
						other = mem32[item + defs.AstNode.op]
						if other == defs.INTR_NONE then
							a0 = f
							a1 = item
							invoke direct_expr.inline_result
							if r0 ~= 0 then
								mem64[stack + frame.children] = r0
								goto .children
							end
						end
					end
					other = mem32[item + defs.AstNode.op]
					if other == defs.INTR_VEC_CTOR then
						extra = 16
						goto .pair
					elseif other == defs.INTR_MOVEMASK then
						a0 = f
						a1 = mem32[item + defs.AstNode.b]
						invoke _object_size
						extra = r0
						extra += 24
						goto .pair
					elseif other == defs.INTR_VEC_MIN then
						goto .minmax_need
					elseif other == defs.INTR_VEC_MAX then
						.minmax_need:
						tmp = mem32[item + defs.AstNode.type_id]
						if tmp == defs.TY_ID_U8X16 then
							goto .byte_need
						end
						extra = 32
						goto .pair
					elseif other == defs.INTR_SHUFFLE then
						goto .byte_need
					elseif other == defs.INTR_CMPEQ then
						goto .byte_need
					elseif other == defs.INTR_TBL then
						.byte_need:
						a0 = f
						a1 = mem32[item + defs.AstNode.type_id]
						invoke direct_expr.representation
						// Destination, two operands, aggregate copy, and register result.
						extra = mem32[r0 + defs.TypeDesc.size]
						extra <<= 1
						extra += 16 + 24 + 16
						goto .pair
					elseif other ~= 0 then
						if other >=u defs.INTR_VEC_DOT then
							if other <=u defs.INTR_VEC_CLAMP then
								extra = 32
								goto .pair
							end
						end
						if other >=u defs.INTR_ATOMIC_CAS_U32 then
							if other <=u defs.INTR_ATOMIC_FETCH_ADD_U64 then
								tmp = mem64[state + sapphire.ST_ARCH]
								if tmp == sapphire.ARCH_AARCH64 then
									other = mem64[f + direct_expr.Function.blocked_gp]
									other |= A64_ATOMIC_MASK
									mem64[f + direct_expr.Function.blocked_gp] = other
								elseif other <=u defs.INTR_ATOMIC_CAS_U64 then
									other = mem64[f + direct_expr.Function.blocked_gp]
									other |= 1
									mem64[f + direct_expr.Function.blocked_gp] = other
								end
								extra = 24
								goto .pair
							end
						end
						if other >=u defs.INTR_MUL_WIDE_U64 then
							if other <=u defs.INTR_DIVMOD_I64 then
								extra = 16
								other = mem64[f + direct_expr.Function.blocked_gp]
								tmp = X86_DIVIDEND_MASK
								other |= tmp
								mem64[f + direct_expr.Function.blocked_gp] = other
							end
						end
						goto .limited
					else
						a1 = mem32[item + defs.AstNode.b]
						while a1 ~= 0 do
							mem64[stack + frame.position] = a1
							a0 = f
							invoke direct_expr.is_span
							extra += 1
							extra += r0
							a0 = f
							a1 = mem64[stack + frame.position]
							invoke direct_expr.vector_words
							if r0 >u 2 then
								extra += 2
							end
							a0 = f
							a1 = mem64[stack + frame.position]
							invoke direct_expr.node
							a1 = mem32[r0 + defs.AstNode.next]
						end
					end
					extra <<= 3
					goto .pair
				when defs.NK_BINARY, defs.NK_INDEX, defs.NK_SPAN_CTOR then
					if tmp == defs.NK_INDEX then
						a0 = f
						a1 = mem32[item + defs.AstNode.type_id]
						invoke direct_expr.representation
						tmp = mem32[r0 + defs.TypeDesc.size]
						match tmp
							when 1, 2, 4, 8, 16 goto .limited
						end
						extra = 8
					elseif tmp == defs.NK_BINARY then
						other = mem32[item + defs.AstNode.op]
						if other == defs.OP_AND then
							goto .pair
						elseif other == defs.OP_OR then
							goto .pair
						elseif other >=u defs.OP_DIV then
							extra = 16
							other = mem64[f + direct_expr.Function.blocked_gp]
							tmp = X86_DIVIDEND_MASK
							other |= tmp
							mem64[f + direct_expr.Function.blocked_gp] = other
						elseif other >=u defs.OP_EQ then
							if other <=u defs.OP_GE then
								a0 = f
								a1 = mem32[item + defs.AstNode.a]
								invoke direct_expr.vector_words
								if r0 ~= 0 then
									extra = 32
									goto .pair
								end
								a0 = f
								a1 = mem32[item + defs.AstNode.a]
								invoke direct_expr.node
								tmp = mem32[r0 + defs.AstNode.kind]
								if tmp == defs.NK_IDENT then
									a1 = mem32[r0 + defs.AstNode.d]
									a0 = f
									invoke direct_expr.stable_slot
									if r0 ~= 0 then
										goto .pair
									end
								end
							end
						end
					end
					.limited:
					other = 1
					mem64[stack + frame.restricted] = other
					.pair:
					if live ~= 0 then
						extra += 8
						live = 0
					end
					goto .both
				when defs.NK_LOCAL, defs.NK_LOCAL2 goto .second
				when defs.NK_ASSIGN then
					tmp = mem32[item + defs.AstNode.op]
					if tmp == defs.TK_SLASH_EQ then
						extra = 16
						other = mem64[f + direct_expr.Function.blocked_gp]
						tmp = X86_DIVIDEND_MASK
						other |= tmp
						mem64[f + direct_expr.Function.blocked_gp] = other
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke direct_expr.node
					tmp = mem32[r0 + defs.AstNode.kind]
					if tmp ~= defs.NK_IDENT then
						other = mem32[item + defs.AstNode.op]
						if other ~= defs.TK_EQ then
							a0 = f
							a1 = mem32[item + defs.AstNode.b]
							invoke direct_expr.node
							tmp = mem32[r0 + defs.AstNode.kind]
							extra = 16
							if tmp == defs.NK_INT_LIT then
								a0 = f
								a1 = mem32[item + defs.AstNode.a]
								invoke direct_expr.node
								a1 = mem32[r0 + defs.AstNode.type_id]
								a0 = f
								invoke direct_expr.representation
								tmp = mem32[r0 + defs.TypeDesc.kind]
								if tmp ~= defs.TY_FLOAT then
									a0 = f
									a1 = mem32[item + defs.AstNode.b]
									invoke direct_expr.node
									tmp = mem64[r0 + defs.AstNode.val]
									if tmp <=u 4095 then
										tmp = mem32[item + defs.AstNode.op]
										if tmp <=u defs.TK_MINUS_EQ then
											extra = 0
										end
									end
								end
							end
							goto .both
						end
						if tmp == defs.NK_FIELD then
							a1 = mem32[r0 + defs.AstNode.a]
							a0 = f
							invoke direct_expr.node
							tmp = mem32[r0 + defs.AstNode.kind]
							if tmp == defs.NK_IDENT then
								a0 = f
								a1 = mem32[item + defs.AstNode.b]
								invoke direct_expr.expr_has_call
								if r0 == 0 then
									goto .both
								end
							end
						end
						other = 1
						mem64[stack + frame.restricted] = other
					end
					goto .both
				when defs.NK_RETURN then
					other = 1
					mem64[stack + frame.restricted] = other
					goto .both
				when defs.NK_FOR_RANGE then
					extra = 8
					goto .three
				when defs.NK_SUBSPAN then
					extra = 24
					goto .three
				when defs.NK_IF, defs.NK_MATCH, defs.NK_CONST_IF then
					.three:
					tmp = mem32[item + defs.AstNode.c]
					mem64[stack + frame.children + 16] = tmp
					goto .both
				when defs.NK_WHEN_ARM, defs.NK_WHILE then
					.both:
					tmp = mem32[item + defs.AstNode.a]
					mem64[stack + frame.children] = tmp
					.second:
					tmp = mem32[item + defs.AstNode.b]
					mem64[stack + frame.children + 8] = tmp
				when defs.NK_CONST_FOR then
					tmp = mem32[item + defs.AstNode.d]
					mem64[stack + frame.children] = tmp
				when defs.NK_RECORD_LIT then
					extra = 16
					goto .first
				when defs.NK_FIELD then
					tmp = mem32[item + defs.AstNode.op]
					if tmp == 1 then
						if live ~= 0 then
							extra = 8
							live = 0
						end
					end
					goto .first
				when defs.NK_UNARY then
					other = mem32[item + defs.AstNode.op]
					if other == defs.OP_BITNOT then
						tmp = mem32[item + defs.AstNode.type_id]
						if tmp == defs.TY_ID_U8X16 then
							goto .byte_need
						elseif tmp == defs.TY_ID_U8X32 then
							goto .byte_need
						end
						goto .first
					elseif other == defs.OP_NEG then
						a0 = f
						a1 = mem32[item + defs.AstNode.type_id]
						invoke direct_expr.representation
						other = mem32[r0 + defs.TypeDesc.kind]
						if other ~= defs.TY_FLOAT then
							goto .first
						end
					elseif other ~= defs.OP_NOT then
						goto .first
					end
					goto .pair
				when defs.NK_CAST then
					if live ~= 0 then
						a0 = f
						a1 = item
						invoke direct_expr.cast_needs_pair
						if r0 ~= 0 then
							extra = 8
							live = 0
						end
					end
					goto .first
				when defs.NK_ASM_BIND, defs.NK_BLOCK, defs.NK_EXPR_STMT, defs.NK_DEFER, defs.NK_RECORD_FIELD then
					.first:
					tmp = mem32[item + defs.AstNode.a]
					mem64[stack + frame.children] = tmp
				else
					goto .done
			end
			.children:
			tmp = 0
			while tmp <u 24 do
				mem64[stack + frame.position] = tmp
				addr_stack @other, frame.children
				item = mem64[other + tmp]
				while item ~= 0 do
					a0 = f
					a1 = item
					invoke direct_expr.node
					a1 = item
					item = mem32[r0 + defs.AstNode.next]
					a0 = f
					a2 = live
					tmp = mem64[stack + frame.position]
					if tmp == 8 then
						tmp = mem64[stack + frame.restricted]
						a2 |= tmp
					end
					invoke _need
					if r0 >u high then
						high = r0
					end
				end
				tmp = mem64[stack + frame.position]
				tmp += 8
			end
			.done:
			r0 = high
			r0 += extra
		end
		ret
	end

_abis: byte 0, 1, 2, 4, 5, 6, 3, 7, 8
_verify_stage: byte "ir-verify: ", 0
_alloc_error: byte "ir-regalloc: could not allocate function", 0
_reg_budget: byte "reg local exceeds available callee-saved register budget", 0

contract _prepare
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_prepare:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, graph @ abi.s1, slot @ abi.s2, index @ abi.s3, sym @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(err: ir_builder.IrVerifyError, arg_index: u64, result: u64), align 16
			f = a0
			tmp = mem64[f + direct_expr.Function.context]
			graph = mem64[tmp + direct_lower.DirectCtx.ir_scratch]
			if graph == 0 then
				a0 = ir_builder.IrFunc.SIZE + ir_builder.IrRegPlan.SIZE
				invoke sys.alloc
				graph = r0
				tmp = mem64[f + direct_expr.Function.context]
				mem64[tmp + direct_lower.DirectCtx.ir_scratch] = graph
			else
				// Retain only the backing arrays and their capacities. The allocator
				// initializes the plan, and _append clears each reused record.
				tmp = 0
				mem32[graph + ir_builder.IrFunc.block_len] = tmp
				mem32[graph + ir_builder.IrFunc.inst_len] = tmp
				mem32[graph + ir_builder.IrFunc.origin_len] = tmp
				mem32[graph + ir_builder.IrFunc.val_len] = tmp
				mem32[graph + ir_builder.IrFunc.barg_len] = tmp
				mem32[graph + ir_builder.IrFunc.frame_req_bytes] = tmp
				mem32[graph + ir_builder.IrFunc.call_effects] = tmp
				mem64[graph + ir_builder.IrFunc.alloc_plan] = tmp
			end
			mem64[f + direct_expr.Function.ir] = graph
			tmp = graph
			tmp += ir_builder.IrFunc.SIZE
			mem64[f + direct_expr.Function.plan] = tmp
			tmp = mem64[state + sapphire.ST_SYM_LEN]
			mem64[graph + ir_builder.IrFunc.sym_idx] = tmp
			tmp = mem64[f + direct_expr.Function.machine]
			tmp = mem64[tmp + ext.EC_MOD]
			mem64[graph + ir_builder.IrFunc.mod_idx] = tmp
			tmp = mem64[state + sapphire.ST_ARCH]
			tmp += 1
			mem32[graph + ir_builder.IrFunc.arch] = tmp
			tmp = mem64[state + sapphire.ST_ABI]
			addr.near @other, _abis
			tmp = mem8[other + tmp]
			mem32[graph + ir_builder.IrFunc.abi_id] = tmp
			tmp = ir_builder.IRFF_LEAF
			other = mem64[f + direct_expr.Function.pair]
			if other ~= 0 then
				tmp |= ir_builder.IRFF_HAS_PAIR
			end
			mem32[graph + ir_builder.IrFunc.flags] = tmp
			a0 = f
			a1 = ir_builder.IRBF_ENTRY
			invoke _block
			mem64[f + direct_expr.Function.block] = r0
			index = 0
			mem64[stack + frame.arg_index] = index
			slot = mem64[f + direct_expr.Function.slots]
			.next:
			tmp = mem64[f + direct_expr.Function.count]
			if index >=u tmp then
				goto .body
			end
			a1 = mem32[slot + codegen.SlotInfo.sym_id]
			if a1 == 0 then
				a0 = f
				a1 = mem64[f + direct_expr.Function.fn]
				invoke _origin
				a2 = r0
				a0 = f
				a1 = defs.TY_ID_U64
				invoke _typed_value
				tmp = ir_builder.IRVF_DEAD
				mem32[r0 + ir_builder.IrVal.flags] = tmp
				goto .advance
			end
			a0 = f
			invoke direct_expr.symbol
			sym = r0
			a0 = f
			a1 = mem32[sym + defs.Sym.node_id]
			invoke direct_expr.node
			a1 = r0
			a0 = f
			invoke _origin
			a2 = r0
			a0 = f
			a1 = mem32[sym + defs.Sym.type_id]
			invoke _typed_value
			mem64[stack + frame.result] = r0
			other = mem32[slot + codegen.SlotInfo.flags]
			other &= codegen.SLOT_FLG_REG
			if other ~= 0 then
				other = mem32[slot + codegen.SlotInfo.reg]
				a1 = mem64[f + direct_expr.Function.roles]
				a1 += sapphire.AR_SAVED
				other = mem8[a1 + other]
				mem32[r0 + ir_builder.IrVal.home_reg] = other
				other = ir_builder.IrRegClass.GP
				mem8[r0 + ir_builder.IrVal.reg_class] = other:32
				other = mem32[r0 + ir_builder.IrVal.flags]
				other &= ~ir_builder.IRVF_FLOAT
				mem32[r0 + ir_builder.IrVal.flags] = other
			end
			a0 = mem64[sym + defs.Sym.name_ptr]
			a1 = mem64[sym + defs.Sym.name_len]
			invoke sys.strndup
			a2 = mem64[stack + frame.result]
			mem64[a2 + ir_builder.IrVal.name_ptr] = r0
			tmp = mem32[a2 + ir_builder.IrVal.flags]
			tmp |= ir_builder.IRVF_MUTABLE
			// Cleanup runs at scope exit, not where the defer appears in the IR.
			other = mem32[slot + codegen.SlotInfo.last_pos]
			movi @a1, 0xffffffff
			if other == a1 then
				tmp |= ir_builder.IRVF_ADDR_TAKEN
			end
			other = mem32[slot + codegen.SlotInfo.flags]
			other &= codegen.SLOT_FLG_ADDR
			if other ~= 0 then
				tmp |= ir_builder.IRVF_ADDR_TAKEN
			end
			other = mem32[sym + defs.Sym.kind]
			if other == defs.SYMK_PARAM then
				tmp |= ir_builder.IRVF_PARAM
				other = mem64[stack + frame.arg_index]
				a1 = mem64[f + direct_expr.Function.arguments]
				if other >=u a1 then
					tmp |= ir_builder.IRVF_STACK_ARG
				end
				if other <u 6 then
					a1 = other
					a1 += RegRole.ARG0
					mem8[a2 + ir_builder.IrVal.fixed_role] = a1:32
				end
				other += 1
				a1 = mem32[sym + defs.Sym.type_id]
				a0 = f
				mem32[a2 + ir_builder.IrVal.flags] = tmp
				mem64[stack + frame.arg_index] = other
				invoke direct_expr.representation
				tmp = mem32[r0 + defs.TypeDesc.kind]
				tmp -= defs.TY_SPAN
				if tmp <=u 1 then
					other = mem64[stack + frame.arg_index]
					other += 1
					mem64[stack + frame.arg_index] = other
				end
				a0 = f
				a1 = mem64[f + direct_expr.Function.fn]
				a2 = IrOp.ARG
				a3 = -1
				a4 = index
				a5 = -1
				invoke _inst
				goto .advance
			end
			mem32[a2 + ir_builder.IrVal.flags] = tmp
			.advance:
			index += 1
			slot += codegen.SlotInfo.SIZE
			goto .next
			.body:
			a0 = f
			a1 = mem64[f + direct_expr.Function.fn]
			a1 = mem32[a1 + defs.AstNode.c]
			invoke _ir_stmt
			tmp = mem64[f + direct_expr.Function.block]
			if tmp >=s 0 then
				a0 = f
				a1 = mem64[f + direct_expr.Function.fn]
				a2 = IrOp.RET
				a3 = -1
				a4 = -1
				a5 = -1
				invoke _inst
			end
			a0 = graph
			addr_stack @a1, frame.err
			invoke ir_verify.verify_func
			if r0 == 0 then
				sym = mem64[stack + frame.err + ir_builder.IrVerifyError.msg]
				a0 = sym
				invoke sys.strlen
				index = r0
				a0 = index
				a0 += 12
				invoke sys.alloc
				a2 = r0
				addr.near @a1, _verify_stage
				tmp = 0
				while tmp <u 11 do
					other = mem8[a1 + tmp]
					mem8[a2 + tmp] = other:32
					tmp += 1
				end
				a1 = a2
				a1 += 11
				tmp = 0
				while tmp <=u index do
					other = mem8[sym + tmp]
					mem8[a1 + tmp] = other:32
					tmp += 1
				end
				a0 = mem64[stack + frame.err + ir_builder.IrVerifyError.file]
				a1 = mem32[stack + frame.err + ir_builder.IrVerifyError.line]
				goto .error
			end
			// The emitter owns the outgoing area, nested evaluation scratch and
			// deferred return pair. Both allocators place slot homes above them.
			a0 = f
			a1 = mem64[f + direct_expr.Function.fn]
			a1 = mem32[a1 + defs.AstNode.c]
			a2 = 0
			invoke _need
			tmp = mem64[f + direct_expr.Function.outgoing]
			mem64[f + direct_expr.Function.scratch] = tmp
			mem64[f + direct_expr.Function.top] = tmp
			tmp += r0
			mem64[f + direct_expr.Function.limit] = tmp
			other = mem64[f + direct_expr.Function.deferred]
			if other ~= 0 then
				tmp += 16
			end
			mem32[graph + ir_builder.IrFunc.frame_req_bytes] = tmp
			other = 0
			mem64[f + direct_expr.Function.deferred] = other
			mem64[f + direct_expr.Function.loop_base] = other
			a0 = graph
			a1 = mem64[f + direct_expr.Function.plan]
			index = mem64[a1 + ir_builder.IrRegPlan.pin_mask]
			tmp = mem64[f + direct_expr.Function.blocked_gp]
			tmp |= index
			mem64[a1 + ir_builder.IrRegPlan.pin_mask] = tmp
			invoke ir_regalloc.allocate_verified
			a1 = mem64[f + direct_expr.Function.plan]
			mem64[a1 + ir_builder.IrRegPlan.pin_mask] = index
			if r0 == 0 then
				a0 = mem64[f + direct_expr.Function.machine]
				a0 = mem64[a0 + ext.EC_FILE]
				a1 = mem64[f + direct_expr.Function.line]
				addr.near @a2, _alloc_error
				.error:
				invoke sys.diag_err
				r0 = 0
			end
		end
		ret
	end

contract _assign_slots
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_assign_slots:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let f @ abi.s0, roles @ abi.s1, slot @ abi.s2, index @ abi.s3, candidate @ abi.s4, tmp @ abi.t0, other @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(args: u64, regno: u64, offset: u64, allocated: u64), align 16
			f = a0
			tmp = mem32[a1 + defs.AstNode.flags]
			movi @other, defs.NFLG_HAS_DEFER
			other &= tmp
			mem64[f + direct_expr.Function.deferred] = other
			tmp &= defs.NFLG_HAS_CALLS
			mem64[f + direct_expr.Function.calls] = tmp
			invoke _analyze
			if r0 == 0 then
				goto .bad
			end
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			tmp = mem64[r0 + sapphire.AP_INT_ARGS]
			if tmp >u 6 then
				tmp = 6
				other = mem64[f + direct_expr.Function.fn]
				other = mem32[other + defs.AstNode.flags]
				other &= defs.NFLG_EXPORT_C
				if other ~= 0 then
					other = mem64[f + direct_expr.Function.parameters]
					if other == 7 then
						tmp = 7
					end
				end
			end
			other = mem64[f + direct_expr.Function.parameters]
			if other >u tmp then
				if tmp ~= 4 then
					mem64[f + direct_expr.Function.stack_params] = other
				end
			end
			mem64[stack + frame.args] = tmp
			mem64[f + direct_expr.Function.arguments] = tmp
			tmp = mem64[f + direct_expr.Function.calls]
			other = mem64[f + direct_expr.Function.assembly]
			tmp |= other
			if tmp ~= 0 then
				tmp = mem64[r0 + sapphire.AP_SHADOW]
			end
			mem64[f + direct_expr.Function.outgoing] = tmp
			roles = mem64[r0 + sapphire.AP_ROLES]
			roles += r0
			mem64[f + direct_expr.Function.roles] = roles
			tmp = mem8[roles + sapphire.AR_TEMPORARIES]
			mem64[f + direct_expr.Function.first] = tmp
			tmp = mem8[roles + sapphire.AR_TEMPORARIES + 1]
			mem64[f + direct_expr.Function.second] = tmp
			tmp = -1
			mem64[f + direct_expr.Function.spill_index] = tmp
			a0 = f
			invoke _prepare
			if r0 == 0 then
				goto .bad
			end
			// On x86 _need reserves RDX:RAX rather than saving undefined homes.
			// On A64 exclude volatile registers outside the declared scalar ABI.
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				a0 = mem64[state + sapphire.ST_ABI]
				invoke sapphire.abi_profile
				a1 = mem64[r0 + sapphire.AP_VOLATILE_GP]
				tmp = mem64[f + direct_expr.Function.clobbers]
				tmp &= a1
				a1 ^= tmp
				tmp = mem64[f + direct_expr.Function.blocked_gp]
				a1 |= tmp
				mem64[f + direct_expr.Function.blocked_gp] = a1
			end
			tmp = mem64[f + direct_expr.Function.ir]
			other = mem32[tmp + ir_builder.IrFunc.flags]
			other &= ir_builder.IRFF_ALLOCATED
			mem64[stack + frame.allocated] = other
			tmp = mem32[tmp + ir_builder.IrFunc.frame_req_bytes]
			if other ~= 0 then
				other = mem64[f + direct_expr.Function.plan]
				tmp = mem32[other + ir_builder.IrRegPlan.locals_bytes]
				a1 = mem32[other + ir_builder.IrRegPlan.spill_bytes]
				tmp += a1
				a1 = mem32[other + ir_builder.IrRegPlan.spill_count]
				mem64[f + direct_expr.Function.spills] = a1
			end
			mem64[stack + frame.offset] = tmp
			slot = mem64[f + direct_expr.Function.slots]
			index = 0
			.next:
			tmp = mem64[f + direct_expr.Function.count]
			if index >=u tmp then
				goto .layout
			end
			other = mem32[slot + codegen.SlotInfo.flags]
			other &= codegen.SLOT_FLG_REG
			if other ~= 0 then
				tmp = mem32[slot + codegen.SlotInfo.reg]
				if tmp >=u codegen.GP_CALLEE_CNT then
					goto .bad
				end
				other = mem64[f + direct_expr.Function.roles]
				other += sapphire.AR_SAVED
				tmp = mem8[other + tmp]
				mem32[slot + codegen.SlotInfo.reg] = tmp
				goto .advance
			end
			other = mem64[stack + frame.allocated]
			if other ~= 0 then
				tmp = mem32[slot + codegen.SlotInfo.sym_id]
				if tmp == 0 then
					goto .advance
				end
				tmp = mem64[f + direct_expr.Function.ir]
				other = mem64[tmp + ir_builder.IrFunc.vals]
				tmp = index
				tmp <<= 6
				other += tmp
				a1 = mem32[other + ir_builder.IrVal.flags]
				tmp = mem32[other + ir_builder.IrVal.spill_slot]
				tmp = sext32(tmp)
				if tmp >=s 0 then
					a2 = mem16[other + ir_builder.IrVal.width]
					a2 >>= 3
					a3 = mem32[slot + codegen.SlotInfo.size]
					if a3 >u a2 then
						tmp = mem32[slot + codegen.SlotInfo.flags]
						tmp &= codegen.SLOT_FLG_NONSCALAR | codegen.SLOT_FLG_ADDR
						if tmp == 0 then
							tmp = mem64[f + direct_expr.Function.spills]
							if tmp ~= 0 then
								tmp -= 1
								mem64[f + direct_expr.Function.spills] = tmp
							end
						end
						goto .spill
					end
					mem32[slot + codegen.SlotInfo.frame_off] = tmp
					tmp += direct_expr.STACK_HOME
					goto .assign
				end
				// The direct emitter stages scalar operations in two dedicated GP
				// temporaries; aggregates and packed lanes require addressable homes.
				tmp = mem32[slot + codegen.SlotInfo.flags]
				tmp &= codegen.SLOT_FLG_NONSCALAR | codegen.SLOT_FLG_ADDR | codegen.SLOT_FLG_FLOAT
				if tmp ~= 0 then
					goto .spill
				end
				tmp = a1
				tmp &= ir_builder.IRVF_PARAM
				if tmp ~= 0 then
					tmp = mem64[f + direct_expr.Function.stack_params]
					if tmp ~= 0 then
						goto .spill
					end
					tmp = a1
					tmp &= ir_builder.IRVF_STACK_ARG
					if tmp ~= 0 then
						movi @tmp, direct_expr.INCOMING_WORD
						goto .assign
					end
					tmp = mem64[f + direct_expr.Function.calls]
					a2 = mem64[f + direct_expr.Function.assembly]
					tmp |= a2
					if tmp ~= 0 then
						// Keep parameters that regalloc already placed in a callee-saved GP register.
						tmp = mem64[f + direct_expr.Function.ir]
						a0 = mem8[tmp + ir_builder.IrFunc.abi_id]
						a1 = ir_builder.IrRegClass.GP
						a2 = mem32[other + ir_builder.IrVal.home_reg]
						invoke regalloc_policy.is_callee_saved_reg
						if r0 == 0 then
							goto .spill
						end
						tmp = mem64[f + direct_expr.Function.ir]
						other = mem64[tmp + ir_builder.IrFunc.vals]
						tmp = index
						tmp <<= 6
						other += tmp
					end
				end
				tmp = mem32[other + ir_builder.IrVal.home_reg]
				a1 = mem64[f + direct_expr.Function.first]
				a2 = mem64[f + direct_expr.Function.second]
				if tmp == a1 then
					goto .spill
				elseif tmp == a2 then
					goto .spill
				elseif tmp >=u direct_expr.STACK_HOME then
					goto .bad
				end
				a1 = mem64[state + sapphire.ST_ABI]
				if a1 == sapphire.ABI_WIN64_X64 then
					if tmp == 6 then
						goto .spill
					elseif tmp == 7 then
						goto .spill
					end
				end
				goto .assign
			end
			tmp = mem32[slot + codegen.SlotInfo.flags]
			tmp &= codegen.SLOT_FLG_NONSCALAR | codegen.SLOT_FLG_ADDR
			other = mem64[f + direct_expr.Function.assembly]
			tmp |= other
			if tmp ~= 0 then
				goto .spill
			end
			a1 = mem32[slot + codegen.SlotInfo.sym_id]
			if a1 == 0 then
				goto .advance
			end
			a0 = f
			invoke direct_expr.symbol
			tmp = mem32[r0 + defs.Sym.kind]
			other = mem64[f + direct_expr.Function.calls]
			if other ~= 0 then
				goto .spill
			end
			if tmp == defs.SYMK_PARAM then
				other = mem64[f + direct_expr.Function.stack_params]
				if other ~= 0 then
					goto .spill
				end
				tmp = mem64[stack + frame.args]
				if index >=u tmp then
					movi @tmp, direct_expr.INCOMING_WORD
					goto .assign
				end
				tmp = mem8[roles + index]
				goto .assign
			end
			candidate = 0
			.try:
			other = mem64[stack + frame.args]
			if candidate <u other then
				a0 = mem8[roles + candidate]
			elseif candidate == other then
				a0 = mem8[roles + sapphire.AR_RETURNS]
			else
				.spill:
				tmp = mem64[f + direct_expr.Function.spill_index]
				if tmp <s 0 then
					mem64[f + direct_expr.Function.spill_index] = index
				end
				tmp = mem32[slot + codegen.SlotInfo.flags]
				tmp &= codegen.SLOT_FLG_NONSCALAR | codegen.SLOT_FLG_ADDR
				if tmp == 0 then
					tmp = mem64[f + direct_expr.Function.spills]
					tmp += 1
					mem64[f + direct_expr.Function.spills] = tmp
				end
				tmp = mem64[stack + frame.offset]
				mem32[slot + codegen.SlotInfo.frame_off] = tmp
				other = mem32[slot + codegen.SlotInfo.size]
				other += 7
				other &= -8
				other += tmp
				mem64[stack + frame.offset] = other
				tmp += direct_expr.STACK_HOME
				goto .assign
			end
			mem64[stack + frame.regno] = a0
			a1 = mem32[slot + codegen.SlotInfo.first_pos]
			a2 = mem32[slot + codegen.SlotInfo.last_pos]
			a3 = mem64[f + direct_expr.Function.slots]
			a4 = index
			invoke emit_slots.color_reg_conflicts
			if r0 ~= 0 then
				candidate += 1
				goto .try
			end
			tmp = mem64[stack + frame.regno]
			.assign:
			if tmp <u direct_expr.STACK_HOME then
				other = mem64[f + direct_expr.Function.blocked_gp]
				other >>= tmp
				other &= 1
				if other ~= 0 then
					goto .spill
				end
			end
			mem32[slot + codegen.SlotInfo.reg] = tmp
			.advance:
			index += 1
			slot += codegen.SlotInfo.SIZE
			goto .next
			.layout:
			tmp = mem64[stack + frame.offset]
			mem64[f + direct_expr.Function.locals_size] = tmp
			candidate = mem64[f + direct_expr.Function.plan]
			other = mem32[candidate + ir_builder.IrRegPlan.locals_bytes]
			a1 = tmp
			a1 -= other
			mem32[candidate + ir_builder.IrRegPlan.spill_bytes] = a1
			a1 = mem64[f + direct_expr.Function.spills]
			mem32[candidate + ir_builder.IrRegPlan.spill_count] = a1
			// Recompute saved_gp_mask from the actual physical registers assigned to slots[0..count-1]
			// so unused expression temps never force phantom callee saves.
			other = 0
			index = 0
			slot = mem64[f + direct_expr.Function.slots]
			a3 = mem64[state + sapphire.ST_ABI]
			a4 = mem64[f + direct_expr.Function.count]
			while index <u a4 do
				a2 = mem32[slot + codegen.SlotInfo.reg]
				a2 = sext32(a2)
				if a2 >=s 0 then
					if a2 <u direct_expr.STACK_HOME then
						a1 = mem64[state + sapphire.ST_ARCH]
						if a1 == sapphire.ARCH_AARCH64 then
							if a2 >=u 19 then
								if a2 <=u 27 then
									a1 = 1
									a1 <<= a2
									other |= a1
								end
							end
						else
							if a2 == 3 then
								other |= 8
							elseif a2 == 5 then
								other |= 32
							elseif a2 >=u 12 then
								if a2 <=u 14 then
									a1 = 1
									a1 <<= a2
									other |= a1
								end
							elseif a3 == sapphire.ABI_WIN64_X64 then
								if a2 == 6 then
									other |= 64
								elseif a2 == 7 then
									other |= 128
								end
							end
						end
					end
				end
				index += 1
				slot += codegen.SlotInfo.SIZE
			end
			a1 = mem64[f + direct_expr.Function.calls]
			if a1 ~= 0 then
				a2 = mem64[state + sapphire.ST_ARCH]
				if a2 == sapphire.ARCH_AARCH64 then
					a2 = 1
					a2 <<= 30
					other |= a2
					a1 = 0
				end
			end
			mem64[candidate + ir_builder.IrRegPlan.saved_gp_mask] = other
			while other ~= 0 do
				a2 = other
				a2 -= 1
				other &= a2
				tmp += 8
			end
			if a1 ~= 0 then
				// x64 enters with a return address already on the stack.
				tmp += 8
				tmp &= -16
				tmp += 8
			else
				tmp += 15
				tmp &= -16
			end
			mem32[candidate + ir_builder.IrRegPlan.frame_bytes] = tmp
			mem64[f + direct_expr.Function.frame_size] = tmp
			a0 = f
			invoke direct_lower.summarize_plan
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract _update_memory
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _compound_op
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_compound_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, lhs @ abi.s2, ty @ abi.s3, op @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			item = a1
			lhs = a2
			op = mem32[item + defs.AstNode.op]
			a0 = f
			a1 = mem32[lhs + defs.AstNode.type_id]
			invoke direct_expr.representation
			ty = r0
			tmp = mem32[ty + defs.TypeDesc.kind]
			if tmp == defs.TY_FLOAT then
				a4 = ext.FPOP_F32_ADD
				tmp = mem32[ty + defs.TypeDesc.size]
				if tmp == 8 then
					a4 = ext.FPOP_F64_ADD
				end
				if op == defs.TK_SLASH_EQ then
					a4 += 3
				elseif op >=u defs.TK_PLUS_EQ then
					if op <=u defs.TK_STAR_EQ then
						tmp = op
						tmp -= defs.TK_PLUS_EQ
						a4 += tmp
					else
						goto .bad
					end
				else
					goto .bad
				end
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = mem64[f + direct_expr.Function.second]
				a2 = a1
				a3 = mem64[f + direct_expr.Function.first]
				a5 = mem32[item + defs.AstNode.line]
				invoke ext_emit.emit_fpop
				goto .norm
			elseif op == defs.TK_SLASH_EQ then
				a0 = f
				a1 = item
				a2 = mem64[f + direct_expr.Function.second]
				a3 = mem64[f + direct_expr.Function.first]
				invoke direct_expr.divide
				if r0 == 0 then
					goto .done
				end
				goto .norm
			elseif op == defs.TK_SHR_EQ then
				if tmp == defs.TY_INT then
					a0 = mem64[f + direct_expr.Function.machine]
					a1 = sapphire.TOK_ASHREQ
					a2 = mem64[f + direct_expr.Function.second]
					a3 = mem64[f + direct_expr.Function.first]
					a4 = mem32[item + defs.AstNode.line]
					invoke ext_emit.emit_shift_reg
					goto .norm
				end
			end
			a0 = f
			a1 = op
			a1 -= defs.TK_PLUS_EQ
			a1 += defs.OP_ADD
			a2 = mem64[f + direct_expr.Function.second]
			a3 = mem64[f + direct_expr.Function.first]
			a4 = mem32[item + defs.AstNode.line]
			invoke direct_expr.arithmetic
			if r0 == 0 then
				goto .done
			end
			.norm:
			a0 = f
			a1 = ty
			a2 = mem64[f + direct_expr.Function.second]
			a3 = mem32[item + defs.AstNode.line]
			invoke direct_expr.normalize
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

align 4
_update_memory:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, top @ abi.s2, start @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			item = a1
			top = mem64[f + direct_expr.Function.top]
			start = top
			start += direct_expr.STACK_HOME
			tmp = top
			tmp += 16
			a1 = mem64[f + direct_expr.Function.limit]
			if tmp >u a1 then
				r0 = 0
				goto .done
			end
			mem64[f + direct_expr.Function.top] = tmp
			a1 = start
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 1
			invoke direct_expr.transfer
			a0 = f
			a1 = start
			a1 += 8
			a2 = mem64[f + direct_expr.Function.second]
			a3 = 1
			invoke direct_expr.transfer
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			invoke direct_expr.value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = start
			a1 += 8
			a2 = mem64[f + direct_expr.Function.second]
			a3 = 0
			invoke direct_expr.transfer
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			invoke direct_expr.node
			a2 = r0
			a0 = f
			a1 = item
			invoke _compound_op
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = start
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 0
			invoke direct_expr.transfer
			.done:
			mem64[f + direct_expr.Function.top] = top
		end
		ret
	end

contract _object_size
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_object_size:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, f @ abi.s0
		frame save abi.lr, abi.s0, align 16
			f = a0
			invoke direct_expr.node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke direct_expr.representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			match tmp
				when defs.TY_STRUCT, defs.TY_ARRAY, defs.TY_VEC then
					r0 = mem32[r0 + defs.TypeDesc.size]
				else
					r0 = 0
			end
		end
		ret
	end

// first holds the destination. Save it before evaluating the source, then
// borrow two preserved GP homes for the destination and loop counter.
contract _object_store
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_object_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, cur @ abi.s1, base @ abi.s2, dest @ abi.s3, counter @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], width: u64, lanes: u64, loop_id: u64), align 16
			f = a0
			cur = a1
			invoke direct_expr.node
			tmp = mem32[r0 + defs.AstNode.kind]
			if tmp == defs.NK_RECORD_LIT then
				a1 = r0
				a0 = f
				invoke _record
				goto .done
			end
			if tmp == defs.NK_BINARY then
				goto .byte_operator
			elseif tmp == defs.NK_UNARY then
				other = mem32[r0 + defs.AstNode.op]
				if other == defs.OP_BITNOT then
					.byte_operator:
					other = mem32[r0 + defs.AstNode.type_id]
					if other == defs.TY_ID_U8X16 then
						goto .byte_operation
					elseif other == defs.TY_ID_U8X32 then
						goto .byte_operation
					end
				end
			end
			if tmp == defs.NK_CALL then
				other = mem32[r0 + defs.AstNode.op]
				if other == defs.INTR_VEC_CTOR then
					other = mem32[r0 + defs.AstNode.c]
					if other == 1 then
						dest = r0
						a0 = f
						a1 = mem32[dest + defs.AstNode.type_id]
						invoke direct_expr.representation
						tmp = mem32[r0 + defs.TypeDesc.kind]
						if tmp == defs.TY_VEC then
							tmp = mem32[r0 + defs.TypeDesc.elem]
							if tmp == defs.TY_ID_U8 then
								counter = mem32[r0 + defs.TypeDesc.size]
								base = mem64[f + direct_expr.Function.top]
								tmp = base
								tmp += 8
								other = mem64[f + direct_expr.Function.limit]
								if tmp >u other then
									r0 = 0
									goto .done
								end
								mem64[f + direct_expr.Function.top] = tmp
								a0 = f
								a1 = base
								a1 += direct_expr.STACK_HOME
								a2 = mem64[f + direct_expr.Function.first]
								a3 = 1
								invoke direct_expr.transfer
								a0 = f
								a1 = mem32[dest + defs.AstNode.b]
								a2 = mem64[f + direct_expr.Function.first]
								a3 = mem64[f + direct_expr.Function.second]
								invoke direct_expr.value
								if r0 == 0 then
									goto .restore
								end
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = sapphire.TOK_AMP
								a2 = mem64[f + direct_expr.Function.first]
								a3 = 255
								a4 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_alu_ri
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = mem64[f + direct_expr.Function.second]
								a2 = mem64[f + direct_expr.Function.first]
								a3 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_copy
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = sapphire.TOK_SHL
								a2 = mem64[f + direct_expr.Function.second]
								a3 = 8
								a4 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_alu_ri
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = sapphire.TOK_PIPE
								a2 = mem64[f + direct_expr.Function.first]
								a3 = mem64[f + direct_expr.Function.second]
								a4 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_alu_rr
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = mem64[f + direct_expr.Function.second]
								a2 = mem64[f + direct_expr.Function.first]
								a3 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_copy
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = sapphire.TOK_SHL
								a2 = mem64[f + direct_expr.Function.second]
								a3 = 16
								a4 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_alu_ri
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = sapphire.TOK_PIPE
								a2 = mem64[f + direct_expr.Function.first]
								a3 = mem64[f + direct_expr.Function.second]
								a4 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_alu_rr
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = mem64[f + direct_expr.Function.second]
								a2 = mem64[f + direct_expr.Function.first]
								a3 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_copy
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = sapphire.TOK_SHL
								a2 = mem64[f + direct_expr.Function.second]
								a3 = 32
								a4 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_alu_ri
								a0 = mem64[f + direct_expr.Function.machine]
								a1 = sapphire.TOK_PIPE
								a2 = mem64[f + direct_expr.Function.first]
								a3 = mem64[f + direct_expr.Function.second]
								a4 = mem64[f + direct_expr.Function.line]
								invoke ext_emit.emit_alu_rr
								a0 = f
								a1 = base
								a1 += direct_expr.STACK_HOME
								a2 = mem64[f + direct_expr.Function.second]
								a3 = 0
								invoke direct_expr.transfer
								while counter >=u 8 do
									a0 = f
									a1 = mem64[f + direct_expr.Function.second]
									a2 = mem64[f + direct_expr.Function.first]
									a3 = 8
									a4 = 1
									invoke direct_expr.word_access
									counter -= 8
									if counter >=u 8 then
										a0 = f
										a1 = mem64[f + direct_expr.Function.second]
										a2 = 8
										a3 = mem64[f + direct_expr.Function.line]
										invoke direct_expr.add_offset
									end
								end
								r0 = 1
								goto .restore
							end
						end
					elseif other == 2 then
						dest = r0
						a0 = f
						a1 = mem32[dest + defs.AstNode.type_id]
						invoke direct_expr.representation
						tmp = mem32[r0 + defs.TypeDesc.kind]
						if tmp == defs.TY_VEC then
							tmp = mem32[r0 + defs.TypeDesc.elem]
							if tmp == defs.TY_ID_U8 then
								counter = mem32[r0 + defs.TypeDesc.size]
								if counter == 32 then
									base = mem64[f + direct_expr.Function.top]
									tmp = base
									tmp += 16
									other = mem64[f + direct_expr.Function.limit]
									if tmp >u other then
										r0 = 0
										goto .done
									end
									mem64[f + direct_expr.Function.top] = tmp
									a0 = f
									a1 = base
									a1 += direct_expr.STACK_HOME
									a2 = mem64[f + direct_expr.Function.first]
									a3 = 1
									invoke direct_expr.transfer
									tmp = mem64[f + direct_expr.Function.roles]
									counter = mem8[tmp + sapphire.AR_RETURNS]
									a0 = f
									a1 = base
									a1 += direct_expr.STACK_HOME + 8
									a2 = counter
									a3 = 1
									invoke direct_expr.transfer
									// Store arg0 (u8x16) at [dest + 0..15]
									a0 = f
									a1 = mem32[dest + defs.AstNode.b]
									a2 = mem64[f + direct_expr.Function.first]
									a3 = mem64[f + direct_expr.Function.second]
									invoke direct_expr.value
									if r0 == 0 then
										goto .cat_restore
									end
									a0 = f
									a1 = base
									a1 += direct_expr.STACK_HOME
									a2 = counter
									a3 = 0
									invoke direct_expr.transfer
									a0 = f
									a1 = counter
									a2 = mem64[f + direct_expr.Function.first]
									a3 = 8
									a4 = 1
									invoke direct_expr.word_access
									a0 = f
									a1 = counter
									a2 = 8
									a3 = mem64[f + direct_expr.Function.line]
									invoke direct_expr.add_offset
									a0 = f
									a1 = counter
									a2 = mem64[f + direct_expr.Function.second]
									a3 = 8
									a4 = 1
									invoke direct_expr.word_access
									// Store arg1 (u8x16) at [dest + 16..31]
									a0 = f
									a1 = mem32[dest + defs.AstNode.b]
									invoke direct_expr.node
									a1 = mem32[r0 + defs.AstNode.next]
									a0 = f
									a2 = mem64[f + direct_expr.Function.first]
									a3 = mem64[f + direct_expr.Function.second]
									invoke direct_expr.value
									if r0 == 0 then
										goto .cat_restore
									end
									a0 = f
									a1 = base
									a1 += direct_expr.STACK_HOME
									a2 = counter
									a3 = 0
									invoke direct_expr.transfer
									a0 = f
									a1 = counter
									a2 = 16
									a3 = mem64[f + direct_expr.Function.line]
									invoke direct_expr.add_offset
									a0 = f
									a1 = counter
									a2 = mem64[f + direct_expr.Function.first]
									a3 = 8
									a4 = 1
									invoke direct_expr.word_access
									a0 = f
									a1 = counter
									a2 = 8
									a3 = mem64[f + direct_expr.Function.line]
									invoke direct_expr.add_offset
									a0 = f
									a1 = counter
									a2 = mem64[f + direct_expr.Function.second]
									a3 = 8
									a4 = 1
									invoke direct_expr.word_access
									r0 = 1
									.cat_restore:
									a0 = f
									a1 = base
									a1 += direct_expr.STACK_HOME + 8
									a2 = counter
									a3 = 0
									invoke direct_expr.transfer
									goto .restore
								end
							end
						end
					end
				elseif other == defs.INTR_VEC_MIN then
					goto .minmax_store
				elseif other == defs.INTR_VEC_MAX then
					.minmax_store:
					tmp = mem32[r0 + defs.AstNode.type_id]
					if tmp == defs.TY_ID_U8X16 then
						goto .byte_operation
					end
				elseif other == defs.INTR_SHUFFLE then
					goto .byte_operation
				elseif other == defs.INTR_CMPEQ then
					goto .byte_operation
				elseif other == defs.INTR_TBL then
					.byte_operation:
					dest = r0
					a0 = f
					a1 = mem32[dest + defs.AstNode.type_id]
					invoke direct_expr.representation
					counter = mem32[r0 + defs.TypeDesc.size]
					base = mem64[f + direct_expr.Function.top]
					tmp = base
					tmp += 16
					tmp += counter
					tmp += counter
					other = mem64[f + direct_expr.Function.limit]
					if tmp >u other then
						r0 = 0
						goto .done
					end
					mem64[f + direct_expr.Function.top] = tmp
					// Save destination pointer at base
					a0 = f
					a1 = base
					a1 += direct_expr.STACK_HOME
					a2 = mem64[f + direct_expr.Function.first]
					a3 = 1
					invoke direct_expr.transfer
					tmp = mem32[dest + defs.AstNode.kind]
					if tmp == defs.NK_CALL then
						cur = mem32[dest + defs.AstNode.b]
						a0 = f
						a1 = cur
						invoke direct_expr.node
						other = mem32[r0 + defs.AstNode.next]
					else
						cur = mem32[dest + defs.AstNode.a]
						other = mem32[dest + defs.AstNode.b]
						tmp = mem32[dest + defs.AstNode.op]
						if tmp >=u defs.OP_SHL then
							other = 0
						end
					end
					mem64[stack + frame.width] = other
					a0 = f
					a1 = mem64[f + direct_expr.Function.first]
					a2 = base
					a2 += direct_expr.STACK_HOME + 16
					a3 = mem64[f + direct_expr.Function.line]
					invoke direct_expr.stack_address
					a0 = f
					a1 = cur
					invoke _object_store
					if r0 == 0 then
						goto .restore
					end
					cur = mem64[stack + frame.width]
					if cur ~= 0 then
						a0 = f
						a1 = mem64[f + direct_expr.Function.first]
						a2 = base
						a2 += direct_expr.STACK_HOME + 16
						a2 += counter
						a3 = mem64[f + direct_expr.Function.line]
						invoke direct_expr.stack_address
						a0 = f
						a1 = cur
						invoke _object_store
						if r0 == 0 then
							goto .restore
						end
					end
					tmp = mem32[dest + defs.AstNode.op]
					if tmp == defs.INTR_SHUFFLE then
						goto .shuffle
					elseif tmp ~= defs.INTR_TBL then
						a0 = f
						a1 = dest
						a2 = base
						a3 = counter
						invoke direct_expr.byte_alu
						goto .restore
					end
					.shuffle:
					a0 = f
					a1 = mem64[f + direct_expr.Function.first]
					a2 = base
					a2 += direct_expr.STACK_HOME + 16
					a2 += counter
					a3 = mem64[f + direct_expr.Function.line]
					invoke direct_expr.stack_address
					a0 = f
					a1 = base
					a1 += 16
					a2 = mem64[f + direct_expr.Function.first]
					a3 = base
					a4 = counter
					invoke direct_expr.byte_shuffle
					goto .restore
				end
			end
			base = mem64[f + direct_expr.Function.top]
			tmp = base
			tmp += 24
			other = mem64[f + direct_expr.Function.limit]
			if tmp >u other then
				r0 = 0
				goto .done
			end
			mem64[f + direct_expr.Function.top] = tmp
			a0 = f
			a1 = base
			a1 += direct_expr.STACK_HOME
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 1
			invoke direct_expr.transfer
			// Read the entire unaligned value before writing any overlapping bytes.
			a0 = f
			a1 = cur
			invoke direct_expr.node
			tmp = mem32[r0 + defs.AstNode.type_id]
			if tmp == defs.TY_ID_U8X16 then
				goto .byte_source
			elseif tmp == defs.TY_ID_U8X32 then
				.byte_source:
				other = mem32[r0 + defs.AstNode.kind]
				if other ~= defs.NK_CALL then
					dest = tmp
					a1 = r0
					a0 = f
					a2 = mem64[f + direct_expr.Function.first]
					a3 = mem64[f + direct_expr.Function.second]
					invoke direct_expr.address
					if r0 == 0 then
						goto .restore
					end
					counter = 0
					.byte_copy:
					a0 = f
					a1 = -1
					a2 = 0
					a3 = counter
					invoke direct_expr._packed_access
					if dest == defs.TY_ID_U8X32 then
						a0 = f
						a1 = mem64[f + direct_expr.Function.first]
						a2 = 16
						a3 = mem64[f + direct_expr.Function.line]
						invoke direct_expr.add_offset
						a0 = f
						a1 = -1
						a2 = 1
						a3 = counter
						invoke direct_expr._packed_access
					end
					if counter == 0 then
						a0 = f
						a1 = base
						a1 += direct_expr.STACK_HOME
						a2 = mem64[f + direct_expr.Function.first]
						a3 = 0
						invoke direct_expr.transfer
						counter = 1
						goto .byte_copy
					end
					r0 = 1
					goto .restore
				end
			end
			a0 = f
			a1 = cur
			invoke direct_expr.vector_words
			mem64[stack + frame.lanes] = r0
			if r0 == 0 then
				a0 = f
				a1 = cur
				invoke direct_expr.node
				a1 = r0
				a0 = f
				a2 = mem64[f + direct_expr.Function.first]
				a3 = mem64[f + direct_expr.Function.second]
				invoke direct_expr.address
			else
				a0 = f
				a1 = cur
				a2 = mem64[f + direct_expr.Function.first]
				a3 = mem64[f + direct_expr.Function.second]
				invoke direct_expr.value
			end
			if r0 == 0 then
				goto .restore
			end
			tmp = mem64[f + direct_expr.Function.roles]
			dest = mem8[tmp + sapphire.AR_SAVED]
			counter = mem8[tmp + sapphire.AR_SAVED + 1]
			a0 = f
			a1 = base
			a1 += direct_expr.STACK_HOME + 8
			a2 = dest
			a3 = 1
			invoke direct_expr.transfer
			a0 = f
			a1 = base
			a1 += direct_expr.STACK_HOME
			a2 = dest
			a3 = 0
			invoke direct_expr.transfer
			tmp = mem64[stack + frame.lanes]
			if tmp ~= 0 then
				a0 = f
				a1 = dest
				a2 = mem64[f + direct_expr.Function.first]
				a3 = 8
				a4 = 1
				invoke direct_expr.word_access
				tmp = mem64[stack + frame.lanes]
				if tmp >u 2 then
					a0 = f
					a1 = dest
					a2 = 8
					a3 = mem64[f + direct_expr.Function.line]
					invoke direct_expr.add_offset
					a0 = f
					a1 = dest
					a2 = mem64[f + direct_expr.Function.second]
					a3 = mem64[stack + frame.lanes]
					a3 -= 2
					a3 <<= 2
					a4 = 1
					invoke direct_expr.word_access
				end
				goto .finish
			end
			a0 = f
			a1 = base
			a1 += direct_expr.STACK_HOME + 16
			a2 = counter
			a3 = 1
			invoke direct_expr.transfer
			a0 = f
			a1 = cur
			invoke _object_size
			a2 = r0
			tmp = 1
			while tmp <u 8 do
				other = a2
				other &= tmp
				if other ~= 0 then
					break
				end
				tmp <<= 1
			end
			mem64[stack + frame.width] = tmp
			a0 = f
			a1 = counter
			a3 = mem64[f + direct_expr.Function.line]
			invoke direct_expr.immediate
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = mem64[f + direct_expr.Function.line]
			invoke ext_emit.new_priv
			mem64[stack + frame.loop_id] = r0
			a1 = r0
			a0 = mem64[f + direct_expr.Function.machine]
			a2 = mem64[f + direct_expr.Function.line]
			invoke ext_emit.place_priv
			a0 = f
			a1 = mem64[f + direct_expr.Function.first]
			a2 = mem64[f + direct_expr.Function.second]
			a3 = mem64[stack + frame.width]
			a4 = 0
			invoke direct_expr.word_access
			a0 = f
			a1 = dest
			a2 = mem64[f + direct_expr.Function.second]
			a3 = mem64[stack + frame.width]
			a4 = 1
			invoke direct_expr.word_access
			a0 = f
			a1 = dest
			a2 = mem64[stack + frame.width]
			a3 = mem64[f + direct_expr.Function.line]
			invoke direct_expr.add_offset
			a0 = f
			a1 = mem64[f + direct_expr.Function.first]
			a2 = mem64[stack + frame.width]
			a3 = mem64[f + direct_expr.Function.line]
			invoke direct_expr.add_offset
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = sapphire.TOK_MINUS
			a2 = counter
			a3 = mem64[stack + frame.width]
			a4 = mem64[f + direct_expr.Function.line]
			invoke ext_emit.emit_alu_ri
			a0 = mem64[f + direct_expr.Function.machine]
			addr_stack @a1, frame.test
			tmp = ext.GK_Z
			mem64[a1 + ext.EG_KIND] = tmp
			mem64[a1 + ext.EG_REG] = counter
			a2 = mem64[stack + frame.loop_id]
			a3 = mem64[f + direct_expr.Function.line]
			invoke ext_emit.emit_false_branch
			a0 = f
			a1 = base
			a1 += direct_expr.STACK_HOME + 16
			a2 = counter
			a3 = 0
			invoke direct_expr.transfer
			.finish:
			a0 = f
			a1 = base
			a1 += direct_expr.STACK_HOME + 8
			a2 = dest
			a3 = 0
			invoke direct_expr.transfer
			.restore:
			mem64[f + direct_expr.Function.top] = base
			.done:
		end
		ret
	end

// Keep the destination stable while evaluating named initializers. A record
// can be nested, packed, or a union, so use the semantic offsets verbatim.
contract _record
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_record:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, top @ abi.s2, cur @ abi.s3, field @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], access: u64[8], line: u64), align 16
			f = a0
			item = a1
			top = mem64[f + direct_expr.Function.top]
			tmp = top
			tmp += 8
			other = mem64[f + direct_expr.Function.limit]
			if tmp >u other then
				r0 = 0
				goto .done
			end
			mem64[f + direct_expr.Function.top] = tmp
			a1 = top
			a1 += direct_expr.STACK_HOME
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 1
			invoke direct_expr.transfer
			tmp = mem32[item + defs.AstNode.line]
			mem64[stack + frame.line] = tmp
			tmp = mem32[item + defs.AstNode.flags]
			tmp &= defs.NFLG_ZERO_REST
			if tmp ~= 0 then
				a0 = f
				a1 = mem32[item + defs.AstNode.type_id]
				invoke direct_expr.representation
				cur = mem32[r0 + defs.TypeDesc.size]
				if cur == 0 then
					goto .fields
				end
				a0 = f
				a1 = mem64[f + direct_expr.Function.second]
				a2 = cur
				a3 = mem64[stack + frame.line]
				invoke direct_expr.immediate
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = mem64[stack + frame.line]
				invoke ext_emit.new_priv
				cur = r0
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = cur
				a2 = mem64[stack + frame.line]
				invoke ext_emit.place_priv
				addr_stack @a0, frame.access
				tmp = mem64[f + direct_expr.Function.machine]
				mem64[a0 + ext.EMA_CTX] = tmp
				tmp = mem64[f + direct_expr.Function.first]
				mem64[a0 + ext.EMA_BASE] = tmp
				tmp = 31
				mem64[a0 + ext.EMA_REG] = tmp
				tmp = mem64[stack + frame.line]
				mem64[a0 + ext.EMA_LINE] = tmp
				tmp = 1
				mem64[a0 + ext.EMA_WIDTH] = tmp
				mem64[a0 + ext.EMA_SCALE_SIGN] = tmp
				tmp = 0
				mem64[a0 + ext.EMA_OFF_EXPR] = tmp
				tmp = -1
				mem64[a0 + ext.EMA_IDX_REG] = tmp
				tmp = mem64[state + sapphire.ST_ARCH]
				if tmp == sapphire.ARCH_AARCH64 then
					invoke ext_emit.emit_store
				else
					a0 = mem64[f + direct_expr.Function.machine]
					addr.near @a1, ext.ext_mn_mov
					a2 = 2
					a3 = mem64[stack + frame.line]
					invoke ext_emit.alloc_x86
					field = r0
					a0 = field
					a0 += x86_enc.XI_OPS
					addr_stack @a1, frame.access
					invoke ext_emit.xop_mem
					a0 = 0
					a1 = 0
					a2 = mem64[stack + frame.line]
					a3 = mem64[f + direct_expr.Function.machine]
					a3 = mem64[a3 + ext.EC_FILE]
					invoke expr.make_int
					a1 = r0
					a0 = field
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a2 = mem64[stack + frame.line]
					invoke ext_emit.xop_imm
					a0 = mem64[f + direct_expr.Function.machine]
					a1 = field
					a2 = mem64[stack + frame.line]
					invoke ext_emit.emit_stmt
				end
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = sapphire.TOK_PLUS
				a2 = mem64[f + direct_expr.Function.first]
				a3 = 1
				a4 = mem64[stack + frame.line]
				invoke ext_emit.emit_alu_ri
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = sapphire.TOK_MINUS
				a2 = mem64[f + direct_expr.Function.second]
				a3 = 1
				a4 = mem64[stack + frame.line]
				invoke ext_emit.emit_alu_ri
				a0 = mem64[f + direct_expr.Function.machine]
				addr_stack @a1, frame.test
				tmp = ext.GK_Z
				mem64[a1 + ext.EG_KIND] = tmp
				tmp = mem64[f + direct_expr.Function.second]
				mem64[a1 + ext.EG_REG] = tmp
				a2 = cur
				a3 = mem64[stack + frame.line]
				invoke ext_emit.emit_false_branch
			end
			.fields:
			cur = mem32[item + defs.AstNode.a]
			while cur ~= 0 do
				a0 = f
				a1 = cur
				invoke direct_expr.node
				cur = r0
				a1 = mem32[cur + defs.AstNode.a]
				a0 = f
				invoke direct_expr.node
				a0 = f
				a1 = mem32[cur + defs.AstNode.a]
				invoke _object_size
				field = r0
				if field == 0 then
					a0 = f
					a1 = mem32[cur + defs.AstNode.a]
					a2 = mem64[f + direct_expr.Function.second]
					a3 = mem64[f + direct_expr.Function.first]
					invoke direct_expr.value
					if r0 == 0 then
						goto .done
					end
				end
				a0 = f
				a1 = top
				a1 += direct_expr.STACK_HOME
				a2 = mem64[f + direct_expr.Function.first]
				a3 = 0
				invoke direct_expr.transfer
				a0 = f
				a1 = mem64[f + direct_expr.Function.first]
				a2 = mem64[cur + defs.AstNode.val]
				a3 = mem32[cur + defs.AstNode.line]
				invoke direct_expr.add_offset
				a0 = f
				if field ~= 0 then
					a1 = mem32[cur + defs.AstNode.a]
					invoke _object_store
				else
					a1 = cur
					a2 = mem64[f + direct_expr.Function.first]
					a3 = mem64[f + direct_expr.Function.second]
					a4 = 1
					invoke direct_expr.memory
				end
				if r0 == 0 then
					goto .done
				end
				cur = mem32[cur + defs.AstNode.next]
			end
			r0 = 1
			.done:
			mem64[f + direct_expr.Function.top] = top
		end
		ret
	end

contract _assign
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_assign:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, lhs @ abi.s2, dest @ abi.s3, op @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			item = a1
			op = defs.TK_EQ
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_LOCAL then
				tmp = mem32[item + defs.AstNode.b]
				if tmp == 0 then
					goto .ok
				end
				lhs = item
			else
				op = mem32[item + defs.AstNode.op]
				a1 = mem32[item + defs.AstNode.a]
				invoke direct_expr.node
				lhs = r0
				tmp = mem32[lhs + defs.AstNode.kind]
				if tmp ~= defs.NK_IDENT then
					goto .store
				end
			end
			a0 = f
			a1 = mem32[lhs + defs.AstNode.d]
			invoke direct_expr.home
			dest = r0
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			invoke _object_size
			if r0 ~= 0 then
				a0 = f
				a1 = mem64[f + direct_expr.Function.first]
				a2 = dest
				a3 = mem32[item + defs.AstNode.line]
				invoke direct_expr.stack_address
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				invoke _object_store
				goto .done
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			invoke direct_expr.value
			if r0 == 0 then
				goto .done
			end
			tmp = mem32[lhs + defs.AstNode.d]
			if tmp == 0 then
				goto .ok
			end
			if op == defs.TK_EQ then
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				invoke direct_expr.is_span
				if r0 ~= 0 then
					a0 = f
					a1 = dest
					a1 += 8
					a2 = mem64[f + direct_expr.Function.second]
					a3 = 1
					invoke direct_expr.transfer
					if r0 == 0 then
						goto .done
					end
				end
				a2 = mem64[f + direct_expr.Function.first]
				goto .set
			end
			a0 = f
			a1 = dest
			a2 = mem64[f + direct_expr.Function.second]
			a3 = 0
			invoke direct_expr.transfer
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = item
			a2 = lhs
			invoke _compound_op
			if r0 == 0 then
				goto .done
			end
			a2 = mem64[f + direct_expr.Function.second]
			.set:
			a0 = f
			a1 = dest
			a3 = 1
			invoke direct_expr.transfer
			goto .done
			.store:
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			invoke _object_size
			if r0 ~= 0 then
				a0 = f
				a1 = lhs
				a2 = mem64[f + direct_expr.Function.first]
				a3 = mem64[f + direct_expr.Function.second]
				invoke direct_expr.address
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				invoke _object_store
				goto .done
			end
			tmp = mem32[lhs + defs.AstNode.kind]
			if op == defs.TK_EQ then
				if tmp == defs.NK_FIELD then
					a0 = f
					a1 = mem32[lhs + defs.AstNode.a]
					invoke direct_expr.node
					tmp = mem32[r0 + defs.AstNode.kind]
					if tmp == defs.NK_IDENT then
						a1 = mem32[r0 + defs.AstNode.type_id]
						a0 = f
						invoke direct_expr.representation
						tmp = mem32[r0 + defs.TypeDesc.kind]
						if tmp == defs.TY_STRUCT then
							goto .rhs_first_store
						end
						a0 = f
						a1 = mem32[item + defs.AstNode.b]
						invoke direct_expr.expr_has_call
						if r0 == 0 then
							goto .rhs_first_store
						end
					end
				elseif tmp == defs.NK_INDEX then
					a0 = f
					a1 = mem32[lhs + defs.AstNode.b]
					invoke direct_expr.const_int
					if r0 ~= 0 then
						a0 = f
						a1 = mem32[lhs + defs.AstNode.a]
						invoke direct_expr.node
						tmp = mem32[r0 + defs.AstNode.kind]
						if tmp == defs.NK_IDENT then
							a1 = mem32[r0 + defs.AstNode.type_id]
							a0 = f
							invoke direct_expr.representation
							tmp = mem32[r0 + defs.TypeDesc.kind]
							if tmp == defs.TY_ARRAY then
								goto .rhs_first_store
							end
							a0 = f
							a1 = mem32[item + defs.AstNode.b]
							invoke direct_expr.expr_has_call
							if r0 == 0 then
								goto .rhs_first_store
							end
						elseif tmp == defs.NK_FIELD then
							a1 = mem32[r0 + defs.AstNode.type_id]
							a0 = f
							invoke direct_expr.representation
							tmp = mem32[r0 + defs.TypeDesc.kind]
							if tmp == defs.TY_ARRAY then
								a0 = f
								a1 = mem32[lhs + defs.AstNode.a]
								invoke direct_expr.node
								a1 = mem32[r0 + defs.AstNode.a]
								a0 = f
								invoke direct_expr.node
								tmp = mem32[r0 + defs.AstNode.kind]
								if tmp == defs.NK_IDENT then
									a1 = mem32[r0 + defs.AstNode.type_id]
									a0 = f
									invoke direct_expr.representation
									tmp = mem32[r0 + defs.TypeDesc.kind]
									if tmp == defs.TY_STRUCT then
										goto .rhs_first_store
									end
									a0 = f
									a1 = mem32[item + defs.AstNode.b]
									invoke direct_expr.expr_has_call
									if r0 == 0 then
										goto .rhs_first_store
									end
								end
							else
								a0 = f
								a1 = mem32[lhs + defs.AstNode.a]
								invoke direct_expr.node
								a1 = mem32[r0 + defs.AstNode.a]
								a0 = f
								invoke direct_expr.node
								tmp = mem32[r0 + defs.AstNode.kind]
								if tmp == defs.NK_IDENT then
									a0 = f
									a1 = mem32[item + defs.AstNode.b]
									invoke direct_expr.expr_has_call
									if r0 == 0 then
										.rhs_first_store:
										a0 = f
										a1 = mem32[item + defs.AstNode.b]
										a2 = mem64[f + direct_expr.Function.second]
										a3 = mem64[f + direct_expr.Function.first]
										invoke direct_expr.value
										if r0 == 0 then
											goto .done
										end
										a0 = f
										a1 = lhs
										a2 = mem64[f + direct_expr.Function.first]
										a3 = -1
										invoke direct_expr.address
										if r0 == 0 then
											goto .done
										end
										goto .write
									end
								end
							end
						end
					end
				end
			end
			a0 = f
			a1 = lhs
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			invoke direct_expr.address
			if r0 == 0 then
				goto .done
			end
			if op == defs.TK_EQ then
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				a2 = mem64[f + direct_expr.Function.second]
				a3 = -1
				invoke direct_expr.value
				if r0 == 0 then
					goto .done
				end
			else
				a0 = f
				a1 = lhs
				a2 = mem64[f + direct_expr.Function.first]
				a3 = mem64[f + direct_expr.Function.second]
				a4 = 0
				invoke direct_expr.memory
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = mem32[lhs + defs.AstNode.type_id]
				invoke direct_expr.representation
				tmp = mem32[r0 + defs.TypeDesc.kind]
				if tmp == defs.TY_FLOAT then
					goto .update
				end
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				invoke direct_expr.node
				tmp = mem32[r0 + defs.AstNode.kind]
				if tmp ~= defs.NK_INT_LIT then
					.update:
					a0 = f
					a1 = item
					invoke _update_memory
					if r0 == 0 then
						goto .done
					end
					goto .write
				end
				a3 = mem64[r0 + defs.AstNode.val]
				if a3 >u 4095 then
					goto .update
				end
				if op == defs.TK_PLUS_EQ then
					a1 = sapphire.TOK_PLUS
				elseif op == defs.TK_MINUS_EQ then
					a1 = sapphire.TOK_MINUS
				else
					goto .update
				end
				a0 = mem64[f + direct_expr.Function.machine]
				a2 = mem64[f + direct_expr.Function.second]
				a4 = mem32[item + defs.AstNode.line]
				invoke ext_emit.emit_alu_ri
			end
			.write:
			a0 = f
			a1 = lhs
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			a4 = 1
			invoke direct_expr.memory
			goto .done
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

// Walk only the scopes crossed by this edge. Emitting a return or a loop
// edge must not consume the lexical chain used to compile its siblings.
contract _unwind
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_unwind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let f @ abi.s0, stop @ abi.s1, entry @ abi.s2, saved @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			stop = a1
			saved = mem64[f + direct_expr.Function.deferred]
			entry = saved
			while entry ~= stop do
				a0 = f
				a1 = mem64[entry + 8]
				entry = mem64[entry]
				mem64[f + direct_expr.Function.deferred] = entry
				invoke _statement
				if r0 == 0 then
					goto .done
				end
			end
			r0 = 1
			.done:
			mem64[f + direct_expr.Function.deferred] = saved
		end
		ret
	end

contract _return_cleanup
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_return_cleanup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, count @ abi.s1, writing @ abi.s2, index @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			count = a1
			writing = 1
			.pass:
			index = 0
			while index <u count do
				a0 = f
				a1 = mem64[f + direct_expr.Function.limit]
				a1 += direct_expr.STACK_HOME
				a2 = mem64[f + direct_expr.Function.first]
				if index ~= 0 then
					a1 += 8
					a2 = mem64[f + direct_expr.Function.second]
				end
				a3 = writing
				invoke direct_expr.transfer
				if r0 == 0 then
					goto .done
				end
				index += 1
			end
			if writing ~= 0 then
				a0 = f
				a1 = 0
				invoke _unwind
				if r0 == 0 then
					goto .done
				end
				writing = 0
				goto .pass
			end
			r0 = 1
			.done:
		end
		ret
	end

// Range bounds are evaluated once, including when the body mutates the
// upper-bound expression. Continue targets the increment, not the test.
contract _range
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_range:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, dest @ abi.s2, top @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], head: u64), align 16
			f = a0
			item = a1
			top = mem64[f + direct_expr.Function.top]
			line = mem32[item + defs.AstNode.line]
			a1 = mem32[item + defs.AstNode.d]
			invoke direct_expr.home
			dest = r0
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			invoke direct_expr.value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = dest
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 1
			invoke direct_expr.transfer
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			invoke direct_expr.value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = top
			a1 += direct_expr.STACK_HOME
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 1
			invoke direct_expr.transfer
			if r0 == 0 then
				goto .done
			end
			tmp = top
			tmp += 8
			mem64[f + direct_expr.Function.top] = tmp
			a0 = f
			a1 = mem32[item + defs.AstNode.d]
			invoke direct_expr.symbol
			a1 = mem32[r0 + defs.Sym.type_id]
			a0 = f
			invoke direct_expr.representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			a1 = ext.GK_CMP_ULT
			if tmp == defs.TY_INT then
				a1 = ext.GK_CMP_SLT
			end
			mem64[stack + frame.test + ext.EG_KIND] = a1
			tmp = 1
			mem64[stack + frame.test + ext.EG_RHS_REG] = tmp
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.head] = r0
			a1 = r0
			a0 = mem64[f + direct_expr.Function.machine]
			a2 = line
			invoke ext_emit.place_priv
			a0 = f
			a1 = dest
			a2 = mem64[f + direct_expr.Function.first]
			mem64[stack + frame.test + ext.EG_REG] = a2
			a3 = 0
			invoke direct_expr.transfer
			a0 = f
			a1 = top
			a1 += direct_expr.STACK_HOME
			a2 = mem64[f + direct_expr.Function.second]
			mem64[stack + frame.test + ext.EG_RHS_VAL] = a2
			a3 = 0
			invoke direct_expr.transfer
			a0 = mem64[f + direct_expr.Function.machine]
			addr_stack @a1, frame.test
			a2 = mem64[f + direct_expr.Function.break_label]
			a3 = line
			invoke ext_emit.emit_false_branch
			a0 = f
			a1 = mem32[item + defs.AstNode.c]
			invoke _statement
			if r0 == 0 then
				goto .done
			end
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = mem64[f + direct_expr.Function.continue_label]
			a2 = line
			invoke ext_emit.place_priv
			a0 = f
			a1 = dest
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 0
			invoke direct_expr.transfer
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = sapphire.TOK_PLUS
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 1
			a4 = line
			invoke ext_emit.emit_alu_ri
			a0 = f
			a1 = dest
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 1
			invoke direct_expr.transfer
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = mem64[stack + frame.head]
			a2 = line
			invoke ext_emit.emit_jump_priv
			r0 = 1
			.done:
			mem64[f + direct_expr.Function.top] = top
		end
		ret
	end

struct Dispatch, layout=c
	low: u64
	count: u64
	entries: u64
	fallback: u64
	table_label: u64
	table_expr: u64
end

contract _rel_target
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_rel_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let lhs @ abi.s0, rhs @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			lhs = a0
			rhs = a1
			a0 = sapphire.EXPR_BINARY
			a1 = a2
			a2 = a3
			invoke expr.make_node
			tmp = sapphire.TOK_MINUS
			mem32[r0 + sapphire.EX_OP] = tmp:32
			mem64[r0 + sapphire.EX_A] = lhs
			mem64[r0 + sapphire.EX_B] = rhs
		end
		ret
	end

// Position-independent jump table: 32-bit signed offsets relative to table_base.
// Same-region symbol differences fold to constants with zero runtime relocations.
contract _jump_table
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_jump_table:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, table @ abi.s1, line @ abi.s2, machine @ abi.s3, label_id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(access: u64[8], test: u64[4]), align 16
			f = a0
			table = a1
			line = a2
			machine = mem64[f + direct_expr.Function.machine]
			a2 = mem64[table + Dispatch.low]
			if a2 ~= 0 then
				a1 = mem64[f + direct_expr.Function.second]
				a3 = line
				invoke direct_expr.immediate
				a0 = machine
				a1 = sapphire.TOK_MINUS
				a2 = mem64[f + direct_expr.Function.first]
				a3 = mem64[f + direct_expr.Function.second]
				a4 = line
				invoke ext_emit.emit_alu_rr
			end
			a0 = f
			a1 = mem64[f + direct_expr.Function.second]
			a2 = mem64[table + Dispatch.count]
			a3 = line
			invoke direct_expr.immediate
			a0 = machine
			addr_stack @a1, frame.test
			tmp = ext.GK_CMP_ULT
			mem64[a1 + ext.EG_KIND] = tmp
			tmp = mem64[f + direct_expr.Function.first]
			mem64[a1 + ext.EG_REG] = tmp
			tmp = 1
			mem64[a1 + ext.EG_RHS_REG] = tmp
			tmp = mem64[f + direct_expr.Function.second]
			mem64[a1 + ext.EG_RHS_VAL] = tmp
			a2 = mem64[table + Dispatch.fallback]
			a3 = line
			invoke ext_emit.emit_false_branch
			// Retain the public empty rodata region for callers that emit it explicitly.
			a0 = mem64[machine + ext.EC_MOD]
			addr.near @a1, _rodata
			invoke core_decl.find_or_create_region
			a0 = f
			a1 = mem64[table + Dispatch.table_expr]
			a2 = mem64[f + direct_expr.Function.second]
			a3 = line
			invoke direct_expr.symbol_address
			a0 = machine
			a1 = sapphire.TOK_SHL
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 2
			a4 = line
			invoke ext_emit.emit_alu_ri
			a0 = machine
			a1 = sapphire.TOK_PLUS
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			a4 = line
			invoke ext_emit.emit_alu_rr
			addr_stack @a0, frame.access
			mem64[a0 + ext.EMA_CTX] = machine
			tmp = mem64[f + direct_expr.Function.first]
			mem64[a0 + ext.EMA_BASE] = tmp
			mem64[a0 + ext.EMA_REG] = tmp
			mem64[a0 + ext.EMA_LINE] = line
			tmp = 4
			mem64[a0 + ext.EMA_WIDTH] = tmp
			tmp = 0x101
			mem64[a0 + ext.EMA_SCALE_SIGN] = tmp
			tmp = 0
			mem64[a0 + ext.EMA_OFF_EXPR] = tmp
			tmp = -1
			mem64[a0 + ext.EMA_IDX_REG] = tmp
			invoke ext_emit.emit_load
			a0 = machine
			a1 = sapphire.TOK_PLUS
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			a4 = line
			invoke ext_emit.emit_alu_rr
			a0 = machine
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_br
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_a64
				label_id = r0
				a0 = label_id
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = mem64[f + direct_expr.Function.first]
				a3 = line
				invoke ext_emit.aop_reg
				a0 = machine
				a1 = label_id
				a2 = line
				invoke ext_emit.emit_stmt
			else
				addr.near @a1, ext.ext_mn_jmp
				a2 = mem64[f + direct_expr.Function.first]
				a2 += x86_enc.XR_GP64 << 8
				a3 = line
				invoke ext_emit._emit_x86_1r
			end
			// Keep the dispatch edge and its private table together in the owning region.
			invoke core.cur_stmt_count
			a0 := r0
			a0 -= 1
			invoke core.cur_stmt_ptr
			label_id = mem64[table + Dispatch.table_label]
			mem64[r0 + sapphire.SN_ARG3] = label_id
			tmp = mem64[r0 + sapphire.SN_FLAGS]
			tmp |= sapphire.SNF_JUMP_TABLE
			mem64[r0 + sapphire.SN_FLAGS] = tmp
			a0 = sapphire.STMT_ALIGN
			a1 = mem64[machine + ext.EC_FILE]
			a2 = line
			a3 = mem64[machine + ext.EC_MOD]
			a4 = -1
			a5 = 64
			invoke core.add_stmt
			tmp = 4
			mem64[r0 + sapphire.SN_ARG1] = tmp
			a0 = machine
			a1 = label_id
			a2 = line
			invoke ext_emit.place_priv
			a0 = sapphire.STMT_DATA
			a1 = mem64[machine + ext.EC_FILE]
			a2 = line
			a3 = mem64[machine + ext.EC_MOD]
			a4 = label_id
			a5 = 64
			invoke core.add_stmt
			tmp = 4
			mem64[r0 + sapphire.SN_ARG1] = tmp
			tmp = mem64[table + Dispatch.entries]
			mem64[r0 + sapphire.SN_ARG2] = tmp
			tmp = mem64[table + Dispatch.count]
			mem64[r0 + sapphire.SN_ARG3] = tmp
		end
		ret
	end
_rodata: byte "rodata", 0

contract _dense
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_dense:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, table @ abi.s1, arm @ abi.s2, cur @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arms: u64, high: u64, line: u64), align 16
			f = a0
			table = a2
			count = 0
			mem64[table + Dispatch.count] = count
			mem64[stack + frame.arms] = count
			tmp = mem32[a1 + defs.AstNode.line]
			mem64[stack + frame.line] = tmp
			arm = mem32[a1 + defs.AstNode.b]
			while arm ~= 0 do
				a0 = f
				a1 = arm
				invoke direct_expr.node
				arm = mem32[r0 + defs.AstNode.next]
				cur = mem32[r0 + defs.AstNode.a]
				tmp = mem64[stack + frame.arms]
				tmp += 1
				mem64[stack + frame.arms] = tmp
				while cur ~= 0 do
					a0 = f
					a1 = cur
					invoke direct_expr.node
					cur = mem32[r0 + defs.AstNode.next]
					tmp = mem64[r0 + defs.AstNode.val]
					if count == 0 then
						mem64[table + Dispatch.low] = tmp
						mem64[stack + frame.high] = tmp
					else
						other = mem64[table + Dispatch.low]
						if tmp <s other then
							mem64[table + Dispatch.low] = tmp
						end
						other = mem64[stack + frame.high]
						if tmp >s other then
							mem64[stack + frame.high] = tmp
						end
					end
					count += 1
				end
			end
			// Match Hydro's six-arm, at least half-full dispatch policy.
			tmp = mem64[stack + frame.arms]
			if tmp <u 6 then
				goto .done
			end
			tmp = mem64[stack + frame.high]
			other = mem64[table + Dispatch.low]
			tmp -= other
			count <<= 1
			if tmp >=u count then
				goto .done
			end
			count = tmp
			count += 1
			mem64[table + Dispatch.count] = count
			a0 = sapphire.DI_SIZE
			a0 *= count
			invoke sys.alloc
			cur = r0
			mem64[table + Dispatch.entries] = cur
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = mem64[stack + frame.line]
			invoke ext_emit.new_priv
			mem64[table + Dispatch.table_label] = r0
			a0 := r0
			a1 = mem64[stack + frame.line]
			a2 = mem64[f + direct_expr.Function.machine]
			a2 = mem64[a2 + ext.EC_FILE]
			invoke expr.make_priv_sym
			mem64[table + Dispatch.table_expr] = r0
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = mem64[stack + frame.line]
			invoke ext_emit.new_priv
			mem64[table + Dispatch.fallback] = r0
			a0 := r0
			a1 = mem64[stack + frame.line]
			a2 = mem64[f + direct_expr.Function.machine]
			a2 = mem64[a2 + ext.EC_FILE]
			invoke expr.make_priv_sym
			a0 := r0
			a1 = mem64[table + Dispatch.table_expr]
			a2 = mem64[stack + frame.line]
			a3 = mem64[f + direct_expr.Function.machine]
			a3 = mem64[a3 + ext.EC_FILE]
			invoke _rel_target
			tmp = mem64[stack + frame.line]
			while count ~= 0 do
				other = 0
				mem64[cur + sapphire.DI_KIND] = other
				mem64[cur + sapphire.DI_LINE] = tmp
				mem64[cur + sapphire.DI_PTR] = r0
				cur += sapphire.DI_SIZE
				count -= 1
			end
			a0 = f
			a1 = table
			a2 = mem64[stack + frame.line]
			invoke _jump_table
			.done:
		end
		ret
	end

contract _match
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_match:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, arm @ abi.s2, current @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], body: u64, following: u64, join: u64, dispatch: Dispatch), align 16
			f = a0
			item = a1
			line = mem32[item + defs.AstNode.line]
			a1 = mem32[item + defs.AstNode.a]
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			mem64[stack + frame.test + ext.EG_REG] = a2
			mem64[stack + frame.test + ext.EG_RHS_VAL] = a3
			tmp = ext.GK_CMP_NE
			mem64[stack + frame.test + ext.EG_KIND] = tmp
			tmp = 1
			mem64[stack + frame.test + ext.EG_RHS_REG] = tmp
			invoke direct_expr.value
			if r0 == 0 then
				goto .done
			end
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.join] = r0
			a0 = f
			a1 = item
			addr_stack @a2, frame.dispatch
			invoke _dense
			arm = mem32[item + defs.AstNode.b]
			while arm ~= 0 do
				a0 = f
				a1 = arm
				invoke direct_expr.node
				arm = r0
				line = mem32[arm + defs.AstNode.line]
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.body] = r0
				tmp = mem64[stack + frame.dispatch + Dispatch.count]
				if tmp ~= 0 then
					a0 := r0
					a1 = line
					a2 = mem64[f + direct_expr.Function.machine]
					a2 = mem64[a2 + ext.EC_FILE]
					invoke expr.make_priv_sym
					a0 := r0
					a1 = mem64[stack + frame.dispatch + Dispatch.table_expr]
					a2 = line
					a3 = mem64[f + direct_expr.Function.machine]
					a3 = mem64[a3 + ext.EC_FILE]
					invoke _rel_target
					mem64[stack + frame.following] = r0
					current = mem32[arm + defs.AstNode.a]
					while current ~= 0 do
						a0 = f
						a1 = current
						invoke direct_expr.node
						current = mem32[r0 + defs.AstNode.next]
						tmp = mem64[r0 + defs.AstNode.val]
						a1 = mem64[stack + frame.dispatch + Dispatch.low]
						tmp -= a1
						a1 = sapphire.DI_SIZE
						tmp *= a1
						a1 = mem64[stack + frame.dispatch + Dispatch.entries]
						tmp += a1
						a1 = mem64[stack + frame.following]
						mem64[tmp + sapphire.DI_PTR] = a1
					end
					goto .body
				end
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.following] = r0
				current = mem32[arm + defs.AstNode.a]
				while current ~= 0 do
					a0 = f
					a1 = current
					a2 = mem64[f + direct_expr.Function.second]
					a3 = -1
					invoke direct_expr.value
					if r0 == 0 then
						goto .done
					end
					a0 = mem64[f + direct_expr.Function.machine]
					addr_stack @a1, frame.test
					a2 = mem64[stack + frame.body]
					a3 = line
					invoke ext_emit.emit_false_branch
					a0 = f
					a1 = current
					invoke direct_expr.node
					current = mem32[r0 + defs.AstNode.next]
				end
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = mem64[stack + frame.following]
				a2 = line
				invoke ext_emit.emit_jump_priv
				.body:
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = mem64[stack + frame.body]
				a2 = line
				invoke ext_emit.place_priv
				a0 = f
				a1 = mem32[arm + defs.AstNode.b]
				invoke _statement
				if r0 == 0 then
					goto .done
				end
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = mem64[stack + frame.join]
				a2 = line
				invoke ext_emit.emit_jump_priv
				tmp = mem64[stack + frame.dispatch + Dispatch.count]
				if tmp == 0 then
					a0 = mem64[f + direct_expr.Function.machine]
					a1 = mem64[stack + frame.following]
					a2 = line
					invoke ext_emit.place_priv
				end
				arm = mem32[arm + defs.AstNode.next]
			end
			tmp = mem64[stack + frame.dispatch + Dispatch.count]
			if tmp ~= 0 then
				a0 = mem64[f + direct_expr.Function.machine]
				a1 = mem64[stack + frame.dispatch + Dispatch.fallback]
				a2 = line
				invoke ext_emit.place_priv
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.c]
			invoke _statement
			if r0 == 0 then
				goto .done
			end
			a0 = mem64[f + direct_expr.Function.machine]
			a1 = mem64[stack + frame.join]
			a2 = line
			invoke ext_emit.place_priv
			r0 = 1
			.done:
		end
		ret
	end

// Only the prover expression is serialized. It uses Hydro's selector
// numbering, so keep a separate view rather than mutating physical homes.
contract _annotation
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_annotation:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, hydro @ abi.s2, view @ abi.s3, start @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, table: u64, count: u64, errors: u64, suppressed: u64, last_msg: u64, sec_next: u64), align 16
			f = a0
			item = a1
			hydro = mem64[f + direct_expr.Function.hydro]
			view = mem64[f + direct_expr.Function.proof_slots]
			if view == 0 then
				a0 = mem64[f + direct_expr.Function.count]
				a0 <<= 5
				a0 += 8
				invoke sys.alloc
				view = r0
				mem64[f + direct_expr.Function.proof_slots] = view
				a0 = mem64[f + direct_expr.Function.slots]
				a1 = mem64[f + direct_expr.Function.count]
				a2 = mem64[f + direct_expr.Function.roles]
				start = view
				while a1 ~= 0 do
					tmp = mem64[a0]
					mem64[start] = tmp
					tmp = mem64[a0 + 8]
					mem64[start + 8] = tmp
					tmp = mem32[a0 + codegen.SlotInfo.reg]
					a3 = 0
					.scan_saved:
					if a3 <u codegen.GP_VOL_BASE then
						other = a2
						other += sapphire.AR_SAVED
						other = mem8[other + a3]
						if tmp == other then
							goto .store
						end
						a3 += 1
						goto .scan_saved
					end
					a3 = 0
					.scan:
					other = mem64[f + direct_expr.Function.arguments]
					if other >u 6 then
						other = 6
					end
					if a3 >=u other then
						other = a2
						other += sapphire.AR_RETURNS
						other = mem8[other]
						if tmp == other then
							a3 = codegen.REG_SEL_RET0
						else
							other = mem64[state + sapphire.ST_ARCH]
							if other == sapphire.ARCH_AARCH64 then
								if tmp <u 28 then
									a3 = tmp
									a3 += 32
									goto .store
								end
							end
							a3 = -1
						end
						goto .store
					end
					other = mem8[a2 + a3]
					if tmp ~= other then
						a3 += 1
						goto .scan
					end
					a3 += codegen.GP_VOL_BASE
					.store:
					mem32[start + codegen.SlotInfo.reg] = a3
					start += codegen.SlotInfo.SIZE
					a0 += codegen.SlotInfo.SIZE
					a1 -= 1
				end
			end
			tmp = mem64[hydro + defs.State.slot_reg_tbl]
			mem64[stack + frame.table] = tmp
			tmp = mem64[hydro + defs.State.slot_cap]
			mem64[stack + frame.count] = tmp
			tmp = mem64[hydro + defs.State.err_cnt]
			mem64[stack + frame.errors] = tmp
			tmp = mem64[hydro + defs.State.diag_suppressed]
			mem64[stack + frame.suppressed] = tmp
			tmp = mem64[hydro + defs.State.last_err_msg]
			mem64[stack + frame.last_msg] = tmp
			tmp = 1
			mem64[hydro + defs.State.diag_suppressed] = tmp
			start = mem64[hydro + defs.State.out_len]
			mem64[hydro + defs.State.slot_reg_tbl] = view
			tmp = mem64[f + direct_expr.Function.count]
			mem64[hydro + defs.State.slot_cap] = tmp
			if_arch aarch64
				str x28, [sp, frame.saved]
				mov x28, @hydro // advise:ignore pin-clobber
			elseif_arch x86
				mov [rsp + frame.saved], r15
				mov r15, @hydro // advise:ignore pin-clobber
			end
			tmp = mem32[item + defs.AstNode.op]
			if tmp == defs.FNC_SECRET then
				goto .emit_secret_list
			elseif tmp == defs.FNC_SECRET_MEM then
			.emit_secret_list:
				tmp = mem32[item + defs.AstNode.a]
				while tmp ~= 0 do
					a0 = tmp
					invoke parser.node_ptr
					other = mem32[r0 + defs.AstNode.next]
					a1 = mem32[r0 + defs.AstNode.line]
					a0 = mem64[r0 + defs.AstNode.val]
					a2 = 0
					mem64[stack + frame.sec_next] = other
					invoke codegen.emit_spec_arg_reg
					tmp = mem64[stack + frame.sec_next]
					if tmp ~= 0 then
						addr.near @a0, codegen.s_comma_sp
						invoke hsys.out_cstr
						tmp = mem64[stack + frame.sec_next]
					end
				end
			else
				a0 = mem32[item + defs.AstNode.a]
				a1 = mem64[f + direct_expr.Function.fn]
				a2 = 1
				invoke codegen.emit_spec_expr
			end
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			tmp = mem64[stack + frame.table]
			mem64[hydro + defs.State.slot_reg_tbl] = tmp
			tmp = mem64[stack + frame.count]
			mem64[hydro + defs.State.slot_cap] = tmp
			tmp = mem64[stack + frame.suppressed]
			mem64[hydro + defs.State.diag_suppressed] = tmp
			a1 = mem64[hydro + defs.State.out_len]
			mem64[hydro + defs.State.out_len] = start
			tmp = mem64[stack + frame.errors]
			other = mem64[hydro + defs.State.err_cnt]
			if tmp ~= other then
				mem64[hydro + defs.State.err_cnt] = tmp
				tmp = mem64[stack + frame.last_msg]
				mem64[hydro + defs.State.last_err_msg] = tmp
				r0 = 1
				goto .done
			end
			a0 = mem64[hydro + defs.State.out_buf]
			a0 += start
			a1 -= start
			invoke sys.strndup
			a3 = r0
			a0 = mem64[f + direct_expr.Function.context]
			tmp = mem32[item + defs.AstNode.op]
			a2 = mem64[f + direct_expr.Function.loop_line]
			if tmp == defs.FNC_INVARIANT then
				a1 = sapphire.PA_INVARIANT
			elseif tmp == defs.FNC_DECREASES then
				a1 = sapphire.PA_DECREASES
			elseif tmp == defs.FNC_SECRET then
				a1 = sapphire.PA_SECRET
				a2 = mem32[item + defs.AstNode.line]
			elseif tmp == defs.FNC_SECRET_MEM then
				a1 = sapphire.PA_SECRET_MEM
				a2 = mem32[item + defs.AstNode.line]
			else
				a1 = sapphire.PA_ASSUME
				a2 = mem32[item + defs.AstNode.line]
			end
			invoke direct_lower.emit_prove_annot
			.done:
		end
		ret
	end

// Scoped payloads require live aliases. The file parser has no ExtCtx
// parameter, so feed the handwritten tokens to the scoped parser directly.
contract _scoped_slice
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_scoped_slice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0, other @ abi.t1
		let machine @ abi.s0, item @ abi.s1, origin @ abi.s2, line @ abi.s3, errors @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(position: u64, first_annot: u64, first_prove: u64), align 16
			machine = a0
			item = a1
			errors = mem64[state + sapphire.ST_ERR_COUNT]
			origin = mem64[state + sapphire.ST_CUR_SRC_ORIGIN]
			tmp = sapphire.SRC_ORIGIN_HANDWRITTEN
			mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = tmp
			tmp = mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES]
			tmp += 1
			mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES] = tmp
			a1 = mem64[item + defs.AstNode.ptr]
			a2 = mem64[item + defs.AstNode.len]
			if a2 ~= 0 then
				tmp = a2
				tmp -= 1
				tmp = mem8[a1 + tmp]
				if tmp ~= 10 then
					a0 = a2
					a0 += 1
					invoke sys.alloc
					tmp = 0
					other = mem64[item + defs.AstNode.len]
					a1 = mem64[item + defs.AstNode.ptr]
					while tmp <u other do
						a2 = mem8[a1 + tmp]
						mem8[r0 + tmp] = a2
						tmp += 1
					end
					a2 = 10
					mem8[r0 + other] = a2
					a1 = r0
					a2 = other
					a2 += 1
				end
			end
			tmp = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
			mem64[stack + frame.first_annot] = tmp
			tmp = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			mem64[stack + frame.first_prove] = tmp
			a0 = mem64[machine + ext.EC_FILE]
			invoke lexer.lex_source
			if r0 == 0 then
				goto .bad
			end
			mem64[machine + ext.EC_TOKS] = r0
			mem64[machine + ext.EC_NTOKS] = r1
			line = mem32[item + defs.AstNode.line]
			line -= 1
			while r1 ~= 0 do
				tmp = mem64[r0 + sapphire.TK_LINE]
				tmp += line
				mem64[r0 + sapphire.TK_LINE] = tmp
				tmp = mem64[r0 + sapphire.TK_KIND]
				if tmp == sapphire.TOK_EOF then
					// A slice boundary closes the implicit scope without a text wrapper.
					tmp = sapphire.TOK_IDENT
					mem64[r0 + sapphire.TK_KIND] = tmp
					addr.near @tmp, ext.ext_kw_end
					mem64[r0 + sapphire.TK_TEXT] = tmp
					break
				end
				r0 += sapphire.TK_SIZE
				r1 -= 1
			end
			if line ~= 0 then
				a0 = mem64[stack + frame.first_annot]
				a2 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
				while a0 <u a2 do
					a1 = sapphire.AI_IGN_SIZE
					a1 *= a0
					tmp = mem64[state + sapphire.ST_ADV_IGNORES]
					a1 += tmp
					tmp = mem64[a1 + sapphire.AI_IGN_LINE]
					tmp += line
					mem64[a1 + sapphire.AI_IGN_LINE] = tmp
					a0 += 1
				end
				a0 = mem64[stack + frame.first_prove]
				a2 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
				while a0 <u a2 do
					a1 = sapphire.PAN_SIZE
					a1 *= a0
					tmp = mem64[state + sapphire.ST_PROVE_ANNOTS]
					a1 += tmp
					tmp = mem64[a1 + sapphire.PAN_LINE]
					tmp += line
					mem64[a1 + sapphire.PAN_LINE] = tmp
					a0 += 1
				end
			end
			tmp = 0
			mem64[stack + frame.position] = tmp
			addr_stack @tmp, frame.position
			mem64[machine + ext.EC_POS_PTR] = tmp
			a0 = machine
			a1 = ext.STOP_END
			invoke ext.parse_block
			tmp = mem64[state + sapphire.ST_ERR_COUNT]
			if tmp ~= errors then
				goto .bad
			end
			tmp = mem64[stack + frame.position]
			other = mem64[machine + ext.EC_NTOKS]
			if tmp ~= other then
				goto .bad
			end
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
			mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = origin
		end
		ret
	end

contract _is_comment_only_raw_asm
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
_is_comment_only_raw_asm:
	do
		let item @ abi.arg0, ptr @ abi.arg1, len @ abi.arg2, idx @ abi.arg3
		let r0 @ abi.ret0, cval @ abi.t0, next_idx @ abi.t1
		cval = mem32[item + defs.AstNode.kind]
		if cval ~= defs.NK_RAW_ASM then
			r0 = 0
			ret
		end
		ptr = mem64[item + defs.AstNode.ptr]
		len = mem64[item + defs.AstNode.len]
		idx = 0
		while idx <u len do
			cval:32 = mem8[ptr + idx]
			if cval == 32 then
				idx += 1
			elseif cval == 9 then
				idx += 1
			elseif cval == 10 then
				idx += 1
			elseif cval == 13 then
				idx += 1
			elseif cval == 47 then
				next_idx = idx
				next_idx += 1
				if next_idx >=u len then
					r0 = 0
					ret
				end
				cval:32 = mem8[ptr + next_idx]
				if cval ~= 47 then
					r0 = 0
					ret
				end
				idx += 2
				while idx <u len do
					cval:32 = mem8[ptr + idx]
					idx += 1
					if cval == 10 then
						break
					end
				end
			else
				r0 = 0
				ret
			end
		end
		r0 = 1
		ret
	end

contract _active_assembly
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
_active_assembly:
	do
		let item @ abi.arg0, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		tmp = mem32[item + defs.AstNode.kind]
		if tmp == defs.NK_ASM_TARGET then
			tmp = mem32[item + defs.AstNode.op]
			if tmp <=u defs.ASM_TGT_AARCH64 then
				other = mem64[state + sapphire.ST_ARCH]
				other += defs.ASM_TGT_X86_64
			else
				addr.near @other, _targets
				item = mem64[state + sapphire.ST_ABI]
				other = mem8[other + item]
			end
			if tmp ~= other then
				r0 = 0
				ret
			end
		end
		r0 = 1
		ret
	end

contract _assembly
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_assembly:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, cur @ abi.s2, machine @ abi.s3, phase @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(base: u64, offset: u64, regno: u64, result: u64), align 16
			f = a0
			item = a1
			a0 = item
			invoke _active_assembly
			if r0 == 0 then
				goto .skip
			end
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_RAW_ASM then
				a0 = mem64[f + direct_expr.Function.context]
				a1 = mem64[item + defs.AstNode.ptr]
				a2 = mem64[item + defs.AstNode.len]
				a3 = mem32[item + defs.AstNode.line]
				invoke direct_lower.parse_handwritten_asm_slice
				goto .done
			end
			tmp = mem64[f + direct_expr.Function.top]
			mem64[stack + frame.base] = tmp
			movi @a0, ext.EXT_DO_BUF_BASE
			invoke sys.mmap_anon
			machine = r0
			if machine == 0 then
				goto .done
			end
			tmp = mem64[f + direct_expr.Function.machine]
			other = mem64[tmp + ext.EC_FILE]
			mem64[machine + ext.EC_FILE] = other
			other = mem64[tmp + ext.EC_SCOPE_PTR]
			mem64[machine + ext.EC_SCOPE_PTR] = other
			other = mem64[tmp + ext.EC_MOD]
			mem64[machine + ext.EC_MOD] = other
			tmp = 64
			mem64[machine + ext.EC_BITS] = tmp
			tmp = machine
			tmp += ext.EXT_DO_OFF_ALIASES
			mem64[machine + ext.EC_ALIASES] = tmp
			movi @tmp, ext.EXT_DO_OFF_MARKS
			tmp += machine
			mem64[machine + ext.EC_MARKS] = tmp
			movi @tmp, ext.EXT_DO_OFF_LOOPS
			tmp += machine
			mem64[machine + ext.EC_LOOPS] = tmp
			a0 = machine
			invoke ext_helpers.push_scope
			phase = 0
			.pass:
			tmp = mem64[stack + frame.base]
			mem64[stack + frame.offset] = tmp
			cur = mem32[item + defs.AstNode.a]
			if phase >=u 2 then
				cur = mem32[item + defs.AstNode.b]
			end
			while cur ~= 0 do
				a0 = f
				a1 = cur
				invoke direct_expr.node
				cur = r0
				tmp = mem64[cur + defs.AstNode.val]
				if tmp >=u defs.ASM_ROLE_RET0 then
					tmp += sapphire.AR_RETURNS - defs.ASM_ROLE_RET0
				else
					other = mem64[f + direct_expr.Function.arguments]
					if tmp >=u other then
						goto .bad
					end
				end
				other = mem64[f + direct_expr.Function.roles]
				tmp = mem8[other + tmp]
				mem64[stack + frame.regno] = tmp
				if phase == 0 then
					a0 = f
					a1 = mem32[cur + defs.AstNode.a]
					a2 = mem64[f + direct_expr.Function.first]
					a3 = mem64[f + direct_expr.Function.second]
					invoke direct_expr.value
					if r0 == 0 then
						goto .bad
					end
					a0 = f
					a1 = mem64[f + direct_expr.Function.top]
					tmp = a1
					tmp += 8
					mem64[f + direct_expr.Function.top] = tmp
					a1 += direct_expr.STACK_HOME
					a2 = mem64[f + direct_expr.Function.first]
					a3 = 1
					invoke direct_expr.transfer
				elseif phase == 3 then
					a0 = f
					a1 = mem32[cur + defs.AstNode.a]
					invoke direct_expr.node
					a1 = mem32[r0 + defs.AstNode.d]
					a0 = f
					invoke direct_expr.home
					a1 = r0
					a0 = f
					a2 = mem64[stack + frame.regno]
					a3 = 1
					invoke direct_expr.transfer
				else
					a0 = mem64[cur + defs.AstNode.ptr]
					a1 = mem64[cur + defs.AstNode.len]
					invoke sys.strndup
					a1 = r0
					a0 = machine
					a2 = mem64[stack + frame.regno]
					a3 = mem32[cur + defs.AstNode.line]
					a4 = -1
					a5 = 0
					invoke ext.bind_alias
					if r0 == 0 then
						goto .bad
					end
					if phase == 1 then
						a0 = f
						a1 = mem64[stack + frame.offset]
						tmp = a1
						tmp += 8
						mem64[stack + frame.offset] = tmp
						a1 += direct_expr.STACK_HOME
						a2 = mem64[stack + frame.regno]
						a3 = 0
						invoke direct_expr.transfer
					end
				end
				if r0 == 0 then
					goto .bad
				end
				cur = mem32[cur + defs.AstNode.next]
			end
			phase += 1
			if phase == 3 then
				tmp = mem32[item + defs.AstNode.kind]
				if tmp == defs.NK_ASM_PORTABLE then
					// Bind standard Hydro function-header aliases (a0..a3, r0..r1, t0..t1)
					// unless shadowed by an explicit in/out binding.
					cur = 0
					while cur <u 8 do
						addr.near @a1, _asm_default_names
						tmp = cur
						tmp <<= 1
						tmp += cur
						a1 += tmp
						a0 = machine
						invoke ext_helpers.find_alias
						if r0 <s 0 then
							addr.near @a1, _asm_default_names
							tmp = cur
							tmp <<= 1
							tmp += cur
							a1 += tmp
							addr.near @other, _asm_default_roles
							tmp = mem8[other + cur]
							other = mem64[f + direct_expr.Function.roles]
							a2 = mem8[other + tmp]
							a0 = machine
							a3 = mem32[item + defs.AstNode.line]
							a4 = -1
							a5 = 0
							invoke ext.bind_alias
							if r0 == 0 then
								goto .bad
							end
						end
						cur += 1
					end
					tmp = 1
					mem64[machine + ext.EC_PORTABLE] = tmp
				end
				tmp = mem32[item + defs.AstNode.kind]
				if tmp == defs.NK_ASM_TARGET then
					a0 = mem64[f + direct_expr.Function.context]
					a1 = mem64[item + defs.AstNode.ptr]
					a2 = mem64[item + defs.AstNode.len]
					a3 = mem32[item + defs.AstNode.line]
					invoke direct_lower.parse_handwritten_asm_slice
				else
					a0 = machine
					a1 = item
					invoke _scoped_slice
				end
				if r0 == 0 then
					goto .bad
				end
			end
			if phase <u 4 then
				goto .pass
			end
			r0 = 1
			goto .release
			.bad:
			r0 = 0
			.release:
			mem64[stack + frame.result] = r0
			tmp = mem64[stack + frame.base]
			mem64[f + direct_expr.Function.top] = tmp
			a0 = machine
			movi @a1, ext.EXT_DO_BUF_BASE
			invoke sys.munmap_anon
			r0 = mem64[stack + frame.result]
			goto .done
			.skip:
			r0 = 1
			.done:
		end
		ret
	end
_targets: byte 0, defs.ASM_TGT_SYSV_X64, defs.ASM_TGT_WIN64_X64, defs.ASM_TGT_AAPCS64, defs.ASM_TGT_WIN64_A64, defs.ASM_TGT_DARWIN_A64, defs.ASM_TGT_DARWIN_X64
_asm_default_names: byte "a0", 0, "a1", 0, "a2", 0, "a3", 0, "r0", 0, "r1", 0, "t0", 0, "t1", 0
_asm_default_roles: byte sapphire.AR_ARGUMENTS, sapphire.AR_ARGUMENTS + 1, sapphire.AR_ARGUMENTS + 2, sapphire.AR_ARGUMENTS + 3, sapphire.AR_RETURNS, sapphire.AR_RETURNS + 1, sapphire.AR_TEMPORARIES, sapphire.AR_TEMPORARIES + 1

contract _statement
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_statement:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, machine @ abi.s2, line @ abi.s3, current @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(join: u64, outer_break: u64, outer_continue: u64, outer_base: u64, outer_line: u64, start: u64), align 16
			f = a0
			machine = mem64[f + direct_expr.Function.machine]
			if a1 == 0 then
				goto .ok
			end
			invoke direct_expr.node
			item = r0
			line = mem32[item + defs.AstNode.line]
			mem64[f + direct_expr.Function.line] = line
			tmp = mem32[item + defs.AstNode.kind]
			match tmp
				when defs.NK_ASM_PORTABLE, defs.NK_ASM_TARGET, defs.NK_RAW_ASM then
					a0 = f
					a1 = item
					invoke _assembly
					goto .done
				when defs.NK_CONST_ASSERT goto .ok
				when defs.NK_FN_CONTRACT then
					// Machine budgets are checked after lowering the entire body.
					tmp = mem32[item + defs.AstNode.op]
					if tmp >=u defs.FNC_INVARIANT then
						a0 = f
						a1 = item
						invoke _annotation
						goto .done
					end
					goto .ok
				when defs.NK_DEFER then
					a0 = 16
					invoke sys.alloc
					tmp = mem64[f + direct_expr.Function.deferred]
					mem64[r0] = tmp
					tmp = mem32[item + defs.AstNode.a]
					mem64[r0 + 8] = tmp
					mem64[f + direct_expr.Function.deferred] = r0
					goto .ok
				when defs.NK_BLOCK then
					current = mem32[item + defs.AstNode.a]
					goto .list
				when defs.NK_CONST_FOR then
					current = mem32[item + defs.AstNode.d]
					goto .list
				when defs.NK_CONST_IF then
					tmp = mem64[item + defs.AstNode.val]
					if tmp == 1 then
						a1 = mem32[item + defs.AstNode.b]
					elseif tmp == 2 then
						a1 = mem32[item + defs.AstNode.c]
					else
						goto .ok
					end
					a0 = f
					invoke _statement
					goto .done
				when defs.NK_LOCAL2 then
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					a2 = mem64[f + direct_expr.Function.first]
					a3 = mem64[f + direct_expr.Function.second]
					invoke direct_expr.value
					if r0 == 0 then
						goto .done
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke direct_expr.node
					current = mem32[r0 + defs.AstNode.op]
					tmp = -1
					mem64[stack + frame.start] = tmp
					a0 = f
					a1 = mem32[item + defs.AstNode.c]
					invoke direct_expr.node
					a1 = mem32[r0 + defs.AstNode.d]
					if a1 ~= 0 then
						a0 = f
						invoke direct_expr.home
						mem64[stack + frame.start] = r0
						a1 = r0
						a0 = f
						a2 = mem64[f + direct_expr.Function.second]
						if current == defs.INTR_NONE then
							tmp = mem64[f + direct_expr.Function.roles]
							a2 = mem8[tmp + sapphire.AR_RETURNS + 1]
						end
						a3 = 1
						invoke direct_expr.transfer
						if r0 == 0 then
							goto .done
						end
					end
					a1 = mem32[item + defs.AstNode.d]
					if a1 == 0 then
						goto .ok
					end
					a0 = f
					invoke direct_expr.home
					// IR binds the second result last. A shared home means the first is dead.
					tmp = mem64[stack + frame.start]
					if r0 == tmp then
						goto .ok
					end
					a1 = r0
					a0 = f
					a2 = mem64[f + direct_expr.Function.first]
					a3 = 1
					invoke direct_expr.transfer
					goto .done
				when defs.NK_LOCAL, defs.NK_ASSIGN then
					a0 = f
					a1 = item
					invoke _assign
					goto .done
				when defs.NK_EXPR_STMT then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					a2 = mem64[f + direct_expr.Function.first]
					a3 = mem64[f + direct_expr.Function.second]
					invoke direct_expr.value
					goto .done
				when defs.NK_IF then
					a0 = machine
					a1 = line
					invoke ext_emit.new_priv
					current = r0
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					a2 = current
					a3 = 0
					invoke direct_expr.condition
					if r0 == 0 then
						goto .done
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke _statement
					if r0 == 0 then
						goto .done
					end
					tmp = mem32[item + defs.AstNode.c]
					if tmp ~= 0 then
						a0 = machine
						a1 = line
						invoke ext_emit.new_priv
						mem64[stack + frame.join] = r0
						a1 = r0
						a0 = machine
						a2 = line
						invoke ext_emit.emit_jump_priv
						a0 = machine
						a1 = current
						a2 = line
						invoke ext_emit.place_priv
						a0 = f
						a1 = mem32[item + defs.AstNode.c]
						invoke _statement
						if r0 == 0 then
							goto .done
						end
						current = mem64[stack + frame.join]
					end
					goto .place
				when defs.NK_MATCH then
					a0 = f
					a1 = item
					invoke _match
					goto .done
				when defs.NK_WHILE, defs.NK_FOR_RANGE then
					tmp = mem64[f + direct_expr.Function.loop_line]
					mem64[stack + frame.outer_line] = tmp
					mem64[f + direct_expr.Function.loop_line] = line
					tmp = mem64[f + direct_expr.Function.loop_base]
					mem64[stack + frame.outer_base] = tmp
					tmp = mem64[f + direct_expr.Function.deferred]
					mem64[f + direct_expr.Function.loop_base] = tmp
					tmp = mem64[f + direct_expr.Function.break_label]
					mem64[stack + frame.outer_break] = tmp
					tmp = mem64[f + direct_expr.Function.continue_label]
					mem64[stack + frame.outer_continue] = tmp
					a0 = machine
					a1 = line
					invoke ext_emit.new_priv
					current = r0
					mem64[f + direct_expr.Function.break_label] = current
					a0 = machine
					a1 = line
					invoke ext_emit.new_priv
					mem64[f + direct_expr.Function.continue_label] = r0
					tmp = mem32[item + defs.AstNode.kind]
					if tmp == defs.NK_FOR_RANGE then
						a0 = f
						a1 = item
						invoke _range
						if r0 == 0 then
							goto .done
						end
						goto .end_loop
					end
					a1 = r0
					a0 = machine
					a2 = line
					invoke ext_emit.place_priv
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					a2 = current
					a3 = 0
					invoke direct_expr.condition
					if r0 == 0 then
						goto .done
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke _statement
					if r0 == 0 then
						goto .done
					end
					a0 = machine
					a1 = mem64[f + direct_expr.Function.continue_label]
					a2 = line
					invoke ext_emit.emit_jump_priv
					.end_loop:
					tmp = mem64[stack + frame.outer_line]
					mem64[f + direct_expr.Function.loop_line] = tmp
					tmp = mem64[stack + frame.outer_base]
					mem64[f + direct_expr.Function.loop_base] = tmp
					tmp = mem64[stack + frame.outer_break]
					mem64[f + direct_expr.Function.break_label] = tmp
					tmp = mem64[stack + frame.outer_continue]
					mem64[f + direct_expr.Function.continue_label] = tmp
					goto .place
				when defs.NK_BREAK, defs.NK_CONTINUE then
					a0 = f
					a1 = mem64[f + direct_expr.Function.loop_base]
					invoke _unwind
					if r0 == 0 then
						goto .done
					end
					tmp = mem32[item + defs.AstNode.kind]
					a1 = mem64[f + direct_expr.Function.continue_label]
					if tmp == defs.NK_BREAK then
						a1 = mem64[f + direct_expr.Function.break_label]
					end
					goto .jump
				when defs.NK_RETURN then
					a1 = mem32[item + defs.AstNode.a]
					if a1 ~= 0 then
						a0 = f
						a2 = mem64[f + direct_expr.Function.first]
						a3 = mem64[f + direct_expr.Function.second]
						invoke direct_expr.value
						if r0 == 0 then
							goto .done
						end
						current = mem64[f + direct_expr.Function.roles]
						a1 = mem32[item + defs.AstNode.b]
						if a1 ~= 0 then
							a0 = f
							a2 = mem64[f + direct_expr.Function.second]
							a3 = -1
							invoke direct_expr.value
							if r0 == 0 then
								goto .done
							end
						end
						tmp = mem64[f + direct_expr.Function.deferred]
						if tmp ~= 0 then
							a0 = f
							a1 = 1
							tmp = mem64[f + direct_expr.Function.pair]
							if tmp ~= 0 then
								a1 = 2
							end
							invoke _return_cleanup
							if r0 == 0 then
								goto .done
							end
						end
						tmp = mem64[f + direct_expr.Function.pair]
						if tmp ~= 0 then
							a0 = machine
							a1 = mem8[current + sapphire.AR_RETURNS + 1]
							a2 = mem64[f + direct_expr.Function.second]
							a3 = line
							invoke ext_emit.emit_copy
						end
						a0 = machine
						a1 = mem8[current + sapphire.AR_RETURNS]
						a2 = mem64[f + direct_expr.Function.first]
						a3 = line
						invoke ext_emit.emit_copy
					else
						a0 = f
						a1 = 0
						invoke _unwind
						if r0 == 0 then
							goto .done
						end
					end
					a1 = mem64[f + direct_expr.Function.exit_label]
					goto .jump
				else
					goto .bad
			end
			.list:
			tmp = mem64[f + direct_expr.Function.deferred]
			mem64[stack + frame.start] = tmp
			while current ~= 0 do
				a0 = f
				a1 = current
				invoke _statement
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = current
				invoke direct_expr.node
				current = mem32[r0 + defs.AstNode.next]
			end
			a0 = f
			a1 = mem64[stack + frame.start]
			invoke _unwind
			tmp = mem64[stack + frame.start]
			mem64[f + direct_expr.Function.deferred] = tmp
			goto .done
			.jump:
			if a1 <s 0 then
				goto .bad
			end
			a0 = machine
			a2 = line
			invoke ext_emit.emit_jump_priv
			goto .ok
			.place:
			a0 = machine
			a1 = current
			a2 = line
			invoke ext_emit.place_priv
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

// Keep each A64 subtraction encodable and probe every guard page on Windows.
contract _adjust
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_adjust:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, op @ abi.s1, remaining @ abi.s2, amount @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(access: u64[8]), align 16
			f = a0
			op = a1
			remaining = a2
			while remaining ~= 0 do
				amount = remaining
				if amount >u 4080 then
					amount = 4080
				end
				a0 = mem64[f + direct_expr.Function.machine]
				tmp = mem64[state + sapphire.ST_ARCH]
				if tmp ~= sapphire.ARCH_AARCH64 then
					a1 = op
					a2 = 4
					a3 = amount
					a4 = mem64[f + direct_expr.Function.line]
					invoke ext_emit.emit_alu_ri
				else
					addr.near @a1, ext.ext_mn_sub
					if op == sapphire.TOK_PLUS then
						addr.near @a1, ext.ext_mn_add
					end
					a2 = 3
					a3 = mem64[f + direct_expr.Function.line]
					invoke ext_emit.alloc_a64
					insn = r0
					a0 = insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_SP
					a2 = 31
					a3 = mem64[f + direct_expr.Function.line]
					invoke ext_emit.aop_reg
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = a64_enc.RCLS_SP
					a2 = 31
					a3 = mem64[f + direct_expr.Function.line]
					invoke ext_emit.aop_reg
					a0 = amount
					a1 = 0
					a2 = mem64[f + direct_expr.Function.line]
					a3 = mem64[f + direct_expr.Function.machine]
					a3 = mem64[a3 + ext.EC_FILE]
					invoke expr.make_int
					a1 = r0
					a0 = insn
					a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
					a2 = mem64[f + direct_expr.Function.line]
					invoke ext_emit.aop_imm
					a0 = mem64[f + direct_expr.Function.machine]
					a1 = insn
					a2 = mem64[f + direct_expr.Function.line]
					invoke ext_emit.emit_stmt
				end
				remaining -= amount
				if op == sapphire.TOK_MINUS then
					tmp = mem64[f + direct_expr.Function.frame_size]
					if tmp >u 4080 then
						tmp = mem64[state + sapphire.ST_ABI]
						if tmp == sapphire.ABI_WIN64_X64 then
							// Use the same test dword [rsp], 0 probe as an assembly frame.
							a0 = mem64[f + direct_expr.Function.machine]
							addr.near @a1, ext.ext_mn_test
							a2 = 2
							a3 = mem64[f + direct_expr.Function.line]
							mem64[stack + frame.access + ext.EMA_LINE] = a3
							invoke ext_emit.alloc_x86
							insn = r0
							tmp = 4
							mem64[stack + frame.access + ext.EMA_WIDTH] = tmp
							mem64[stack + frame.access + ext.EMA_BASE] = tmp
							tmp = -1
							mem64[stack + frame.access + ext.EMA_IDX_REG] = tmp
							tmp = 0
							mem64[stack + frame.access + ext.EMA_OFF_EXPR] = tmp
							a0 = insn
							a0 += x86_enc.XI_OPS
							addr_stack @a1, frame.access
							invoke ext_emit.xop_mem
							a0 = 0
							a1 = 0
							a2 = mem64[f + direct_expr.Function.line]
							a3 = mem64[f + direct_expr.Function.machine]
							a3 = mem64[a3 + ext.EC_FILE]
							invoke expr.make_int
							a1 = r0
							a0 = insn
							a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
							a2 = mem64[f + direct_expr.Function.line]
							invoke ext_emit.xop_imm
							a0 = mem64[f + direct_expr.Function.machine]
							a1 = insn
							a2 = mem64[f + direct_expr.Function.line]
							invoke ext_emit.emit_stmt
						elseif tmp == sapphire.ABI_WIN64_A64 then
							a0 = f
							a1 = direct_expr.STACK_HOME
							a2 = 31
							a3 = 0
							invoke direct_expr.transfer
						end
					end
				end
			end
		end
		ret
	end

contract _frame
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, fn @ abi.s1, entering @ abi.s2, current @ abi.s3, index @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(record: u64[24], span_param: u64, slot: u64, lanes: u64, ptr_reg: u64, split: u64, param_type: u64), align 16
			f = a0
			fn = a1
			entering = a2
			tmp = mem64[f + direct_expr.Function.frame_size]
			if tmp == 0 then
				if entering ~= 0 then
					goto .enter_params
				end
				goto .ok
			end
			// A64 scaled save offsets span 4096 doublewords. Allocate large
			// locals below the save area only after saving the caller's registers.
			a2 = tmp
			other = mem64[state + sapphire.ST_ARCH]
			tmp = 0
			if other == sapphire.ARCH_AARCH64 then
				movi @other, 32768
				if a2 >u other then
					tmp = mem64[f + direct_expr.Function.locals_size]
					tmp &= -16
				end
			end
			mem64[stack + frame.split] = tmp
			if entering ~= 0 then
				a1 = sapphire.TOK_MINUS
				a2 -= tmp
				invoke _adjust
			elseif tmp ~= 0 then
				a1 = sapphire.TOK_PLUS
				a2 = tmp
				invoke _adjust
			end
			current = 0
			index = 0
			tmp = mem64[f + direct_expr.Function.plan]
			tmp = mem64[tmp + ir_builder.IrRegPlan.saved_gp_mask]
			while tmp ~= 0 do
				other = tmp
				other &= 1
				tmp >>= 1
				if other ~= 0 then
					mem64[stack + frame.slot] = tmp
					addr_stack @other, frame.record
					other += frames.FR_SAVED
					mem8[other + current] = index:32
					a0 = f
					a1 = mem64[f + direct_expr.Function.locals_size]
					other = mem64[stack + frame.split]
					a1 -= other
					a1 += direct_expr.STACK_HOME
					other = current
					other <<= 3
					a1 += other
					a2 = index
					a3 = entering
					invoke direct_expr.transfer
					if r0 == 0 then
						goto .done
					end
					current += 1
					tmp = mem64[stack + frame.slot]
				end
				index += 1
			end
			tmp = mem64[stack + frame.split]
			if entering == 0 then
				a0 = f
				a1 = sapphire.TOK_PLUS
				a2 = mem64[f + direct_expr.Function.frame_size]
				a2 -= tmp
				invoke _adjust
				goto .ok
			elseif tmp ~= 0 then
				a0 = f
				a1 = sapphire.TOK_MINUS
				a2 = tmp
				invoke _adjust
			end
			addr_stack @a0, frame.record
			tmp = mem64[state + sapphire.ST_NEXT_FRAME]
			tmp += 1
			mem64[state + sapphire.ST_NEXT_FRAME] = tmp
			mem64[a0 + frames.FR_ID] = tmp
			tmp = mem64[f + direct_expr.Function.frame_size]
			mem64[a0 + frames.FR_FRAME_SZ] = tmp
			tmp = mem64[f + direct_expr.Function.locals_size]
			mem64[a0 + frames.FR_LOCALS_SZ] = tmp
			mem64[a0 + frames.FR_SAVE_BASE] = tmp
			mem64[a0 + frames.FR_NSAVED] = current
			current <<= 3
			mem64[a0 + frames.FR_SAVE_AREA] = current
			tmp = 0
			mem64[a0 + frames.FR_NSAVED_D] = tmp
			tmp = mem64[f + direct_expr.Function.machine]
			a1 = mem64[tmp + ext.EC_MOD]
			a2 = mem64[tmp + ext.EC_SCOPE_PTR]
			a2 = mem64[a2]
			a3 = mem64[tmp + ext.EC_FILE]
			a4 = mem64[f + direct_expr.Function.line]
			invoke debug_info.record_frame
			.enter_params:
			index = 0
			current = mem32[fn + defs.AstNode.a]
			while current ~= 0 do
				a0 = f
				a1 = current
				invoke direct_expr.is_span
				mem64[stack + frame.span_param] = r0
				a0 = f
				a1 = current
				invoke direct_expr.vector_words
				mem64[stack + frame.lanes] = r0
				a0 = f
				a1 = current
				invoke direct_expr.node
				current = mem32[r0 + defs.AstNode.next]
				tmp = mem32[r0 + defs.AstNode.type_id]
				mem64[stack + frame.param_type] = tmp
				a1 = mem32[r0 + defs.AstNode.d]
				a0 = f
				invoke direct_expr.home
				mem64[stack + frame.slot] = r0
				tmp = mem64[stack + frame.span_param]
				other = mem64[stack + frame.lanes]
				if tmp == 0 then
					if other == 0 then
						a0 = f
						a1 = mem64[stack + frame.param_type]
						invoke direct_expr.representation
						tmp = mem32[r0 + defs.TypeDesc.kind]
						other = mem32[r0 + defs.TypeDesc.size]
						if other >u 0 then
							if other <u 8 then
								if tmp == defs.TY_INT then
									mem64[stack + frame.param_type] = r0
									goto .param_type_done
								elseif tmp == defs.TY_UINT then
									mem64[stack + frame.param_type] = r0
									goto .param_type_done
								elseif tmp == defs.TY_BOOL then
									mem64[stack + frame.param_type] = r0
									goto .param_type_done
								end
							end
						end
					end
				end
				tmp = 0
				mem64[stack + frame.param_type] = tmp
				.param_type_done:
				r0 = mem64[stack + frame.slot]
				tmp = mem64[stack + frame.lanes]
				if tmp >u 2 then
					if tmp >u 4 then
						r0 = 0
						goto .done
					end
					tmp = mem64[f + direct_expr.Function.roles]
					a1 = mem8[tmp + index]
					mem64[stack + frame.ptr_reg] = a1
					a0 = f
					a2 = mem64[f + direct_expr.Function.first]
					a3 = 8
					a4 = 0
					invoke direct_expr.word_access
					a0 = f
					a1 = mem64[stack + frame.slot]
					a2 = mem64[f + direct_expr.Function.first]
					a3 = 1
					invoke direct_expr.transfer
					a0 = mem64[f + direct_expr.Function.machine]
					a1 = mem64[f + direct_expr.Function.first]
					a2 = mem64[stack + frame.ptr_reg]
					a3 = mem64[f + direct_expr.Function.line]
					invoke ext_emit.emit_copy
					a0 = f
					a1 = mem64[f + direct_expr.Function.first]
					a2 = 8
					a3 = mem64[f + direct_expr.Function.line]
					invoke direct_expr.add_offset
					a0 = f
					a1 = mem64[f + direct_expr.Function.first]
					a2 = a1
					a3 = mem64[stack + frame.lanes]
					a3 -= 2
					a3 <<= 2
					a4 = 0
					invoke direct_expr.word_access
					a0 = f
					a1 = mem64[stack + frame.slot]
					a1 += 8
					a2 = mem64[f + direct_expr.Function.first]
					a3 = 1
					invoke direct_expr.transfer
					index += 1
					continue
				end
				a1 = r0
				.param_word:
				tmp = mem64[f + direct_expr.Function.arguments]
				if tmp == 4 then
					goto .stack_param
				end
				other = mem64[f + direct_expr.Function.parameters]
				if other <=u tmp then
					goto .register_param
				end
				other = mem32[fn + defs.AstNode.flags]
				other &= defs.NFLG_EXPORT_C
				if other ~= 0 then
				.stack_param:
					if index <u tmp then
						goto .register_param
					end
					mem64[stack + frame.slot] = a1
					a1 = index
					if tmp == 6 then
						a1 -= 6
					end
					a1 <<= 3
					a1 += direct_expr.STACK_HOME + 8
					tmp = mem64[f + direct_expr.Function.frame_size]
					a1 += tmp
					other = mem64[stack + frame.slot]
					if a1 == other then
						tmp = mem64[stack + frame.param_type]
						if tmp == 0 then
							goto .next_word
						end
					end
					a0 = f
					a2 = mem64[f + direct_expr.Function.first]
					a3 = 0
					invoke direct_expr.transfer
					if r0 == 0 then
						goto .done
					end
					a1 = mem64[stack + frame.slot]
					a2 = mem64[f + direct_expr.Function.first]
					goto .copy_param
				else
					tmp -= 1
					if index >=u tmp then
						mem64[stack + frame.slot] = a1
						other = mem64[f + direct_expr.Function.roles]
						a2 = mem8[other + tmp]
						a0 = mem64[f + direct_expr.Function.machine]
						a1 = mem64[f + direct_expr.Function.first]
						a3 = mem64[f + direct_expr.Function.line]
						invoke ext_emit.emit_copy
						a0 = f
						a1 = mem64[f + direct_expr.Function.first]
						a2 = index
						a2 += 1
						tmp = mem64[f + direct_expr.Function.arguments]
						a2 -= tmp
						a2 <<= 3
						a3 = mem64[f + direct_expr.Function.line]
						invoke direct_expr.add_offset
						a0 = f
						a1 = mem64[f + direct_expr.Function.first]
						a2 = a1
						a3 = 8
						a4 = 0
						invoke direct_expr.word_access
						a1 = mem64[stack + frame.slot]
						a2 = mem64[f + direct_expr.Function.first]
						goto .copy_param
					end
				end
				.register_param:
				other = mem64[f + direct_expr.Function.roles]
				a2 = mem8[other + index]
				.copy_param:
				mem64[stack + frame.slot] = a1
				tmp = mem64[stack + frame.param_type]
				if tmp ~= 0 then
					if a1 >=u direct_expr.STACK_HOME then
						mem64[stack + frame.ptr_reg] = a2
						a0 = f
						a1 = tmp
						a3 = mem64[f + direct_expr.Function.line]
						invoke direct_expr.normalize
						a1 = mem64[stack + frame.slot]
						a2 = mem64[stack + frame.ptr_reg]
					end
				end
				a0 = f
				a3 = 1
				invoke direct_expr.transfer
				if r0 == 0 then
					goto .done
				end
				tmp = mem64[stack + frame.param_type]
				if tmp ~= 0 then
					a2 = mem64[stack + frame.slot]
					if a2 <u direct_expr.STACK_HOME then
						a0 = f
						a1 = tmp
						a3 = mem64[f + direct_expr.Function.line]
						invoke direct_expr.normalize
					end
				end
				.next_word:
				index += 1
				tmp = mem64[stack + frame.span_param]
				if tmp ~= 0 then
					tmp = 0
					mem64[stack + frame.span_param] = tmp
					a1 = mem64[stack + frame.slot]
					a1 += 8
					goto .param_word
				end
			end
			.ok:
			r0 = 1
			.done:
		end
		ret
	end

// Complete the declaration's machine signature after selecting target roles.
contract _signature
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_signature:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, fn @ abi.s1, ct @ abi.s2, roles @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			fn = a1
			roles = mem64[f + direct_expr.Function.roles]
			tmp = mem64[f + direct_expr.Function.context]
			ct = mem64[tmp + direct_lower.DirectCtx.cur_ct_idx]
			tmp = mem64[state + sapphire.ST_CONTRACT_LEN]
			if ct >=u tmp then
				goto .done
			end
			tmp = sapphire.CT_SIZE
			ct *= tmp
			tmp = mem64[state + sapphire.ST_CONTRACTS]
			ct += tmp
			a0 = f
			a1 = mem32[fn + defs.AstNode.d]
			invoke direct_expr.symbol
			tmp = mem32[r0 + defs.Sym.flags]
			fn = tmp
			other = tmp
			other &= defs.SFLG_FP_CLOBBERS
			if other == 0 then
				mem64[ct + sapphire.CT_CLOB_VEC] = other
			end
			a1 = mem64[f + direct_expr.Function.parameters]
			tmp = mem64[f + direct_expr.Function.arguments]
			if a1 >u tmp then
				a1 = tmp
			end
			a0 = 0
			while a1 ~= 0 do
				a1 -= 1
				other = mem8[roles + a1]
				tmp = 1
				tmp <<= other
				a0 |= tmp
			end
			other = mem64[f + direct_expr.Function.pin_mask]
			tmp = fn
			tmp &= defs.SFLG_PIN_READ
			if tmp ~= 0 then
				a0 |= other
			end
			movi @tmp, defs.SFLG_PIN_WRITE
			tmp &= fn
			if tmp ~= 0 then
				tmp = mem64[ct + sapphire.CT_OUT_MASK]
				tmp |= other
				mem64[ct + sapphire.CT_OUT_MASK] = tmp
			end
			mem64[ct + sapphire.CT_IN_MASK] = a0
			tmp = mem64[f + direct_expr.Function.pair]
			if tmp ~= 0 then
				other = mem8[roles + sapphire.AR_RETURNS + 1]
				tmp = 1
				tmp <<= other
				a2 = mem64[ct + sapphire.CT_OUT_MASK]
				a2 |= tmp
				mem64[ct + sapphire.CT_OUT_MASK] = a2
			end
			.done:
		end
		ret
	end

// Only the allocation summary, slots and optional spill name cross the pipe.
struct PlanHeader, layout=c
	node: u64
	abi: u64
	body: direct_expr.Function
	registers: ir_builder.IrRegPlan
end
assert (PlanHeader.SIZE & 7) == 0
PLAN_EXT_SIZE = 232
assert ext.EC_SIZE == PLAN_EXT_SIZE

contract _copy
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end
align 4
_copy:
	do
		let target @ abi.arg0, source @ abi.arg1, left @ abi.arg2, value @ abi.t0
		while left >=u 8 do
			value = mem64[source]
			mem64[target] = value
			target += 8
			source += 8
			left -= 8
		end
		while left ~= 0 do
			value = mem8[source]
			mem8[target] = value
			target += 1
			source += 1
			left -= 1
		end
		ret
	end

contract _write_plan
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_write_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let f @ abi.s0, name @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			f = a0
			a0 = a1
			invoke sys.out_push_u64
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sys.out_push_u64
			a0 = f
			a1 = direct_expr.Function.SIZE
			invoke sys.out_bytes
			a0 = mem64[f + direct_expr.Function.plan]
			name = mem64[a0 + ir_builder.IrRegPlan.spill_name]
			a1 = ir_builder.IrRegPlan.SIZE
			invoke sys.out_bytes
			a0 = mem64[f + direct_expr.Function.slots]
			a1 = mem64[f + direct_expr.Function.count]
			a1 <<= 5
			invoke sys.out_bytes
			if name ~= 0 then
				a0 = name
				invoke sys.strlen
				a1 = r0
				a1 += 1
				a0 = name
				invoke sys.out_bytes
			end
			r0 = 0
		end
		ret
	end

contract plan_job
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// plan_job(arg0=job index, arg1=direct_lower.Plans*) -> ret0=0(blob written)/nonzero
// Runs in a forked worker: every write below lands in the worker's copy.
plan_job:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let context @ abi.s0, f @ abi.s1, fn @ abi.s2, machine @ abi.s3, node @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(body: direct_expr.Function, ext: u8[PLAN_EXT_SIZE]), align 16
			tmp = mem64[a1 + direct_lower.Plans.nodes]
			node = mem64[tmp + a0 * 8]
			context = mem64[a1 + direct_lower.Plans.context]
			tmp = 0
			mem64[state + sapphire.ST_ERR_COUNT] = tmp
			mem64[state + sapphire.ST_LAST_ERR_MSG] = tmp
			addr_stack @f, frame.body
			other = 0
			while other <u direct_expr.Function.SIZE do
				mem64[f + other] = tmp
				other += 8
			end
			addr_stack @machine, frame.ext
			other = 0
			while other <u PLAN_EXT_SIZE do
				mem64[machine + other] = tmp
				other += 8
			end
			tmp = mem64[context + direct_lower.DirectCtx.mod_idx]
			mem64[machine + ext.EC_MOD] = tmp
			tmp = mem64[context + direct_lower.DirectCtx.src_path]
			mem64[machine + ext.EC_FILE] = tmp
			mem64[f + direct_expr.Function.machine] = machine
			mem64[f + direct_expr.Function.context] = context
			tmp = mem64[context + direct_lower.DirectCtx.hydro_state]
			mem64[f + direct_expr.Function.hydro] = tmp
			tmp = -1
			mem64[f + direct_expr.Function.break_label] = tmp
			mem64[f + direct_expr.Function.continue_label] = tmp
			a0 = f
			a1 = node
			invoke direct_expr.node
			fn = r0
			mem64[f + direct_expr.Function.fn] = fn
			tmp = mem32[fn + defs.AstNode.line]
			mem64[f + direct_expr.Function.line] = tmp
			tmp = mem32[fn + defs.AstNode.d]
			mem64[context + direct_lower.DirectCtx.cur_fn_sym] = tmp
			a0 = context
			a1 = fn
			invoke direct_lower.contract_clobbers
			mem64[f + direct_expr.Function.clobbers] = r0
			a0 = f
			a1 = fn
			invoke _assign_slots
			if r0 == 0 then
				goto .failed
			end
			tmp = mem64[state + sapphire.ST_ERR_COUNT]
			if tmp ~= 0 then
				goto .failed
			end
			a0 = f
			a1 = node
			invoke _write_plan
			goto .done
			.failed:
			r0 = 1
			.done:
		end
		ret
	end

contract _replay_plan
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// Validate before committing. The result is arena-owned; pin the slots and
// register plan there, never in the worker or reusable graph scratch.
_replay_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, blob @ abi.s1, machine @ abi.s2, plan @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			blob = a1
			if a2 <u PlanHeader.SIZE then
				goto .bad
			end
			tmp = mem64[blob + PlanHeader.node]
			if tmp ~= a3 then
				goto .bad
			end
			tmp = mem64[blob + PlanHeader.abi]
			other = mem64[state + sapphire.ST_ABI]
			if tmp ~= other then
				goto .bad
			end
			tmp = mem64[blob + PlanHeader.body + direct_expr.Function.clobbers]
			other = mem64[f + direct_expr.Function.clobbers]
			if tmp ~= other then
				goto .bad
			end
			tmp = mem64[blob + PlanHeader.body + direct_expr.Function.count]
			other = tmp
			other >>= 32
			if other ~= 0 then
				goto .bad
			end
			tmp <<= 5
			tmp += PlanHeader.SIZE
			plan = blob
			plan += PlanHeader.registers
			other = mem64[plan + ir_builder.IrRegPlan.spill_name]
			if other ~= 0 then
				if tmp >=u a2 then
					goto .bad
				end
				a2 -= 1
				other = mem8[blob + a2]
				if other ~= 0 then
					goto .bad
				end
				tmp += blob
				mem64[plan + ir_builder.IrRegPlan.spill_name] = tmp
			elseif tmp ~= a2 then
				goto .bad
			end
			// The context, AST, file and ABI tables predate fork. Only machine,
			// graph, slots and plan belonged to the child.
			machine = mem64[f + direct_expr.Function.machine]
			a0 = f
			a1 = blob
			a1 += PlanHeader.body
			a2 = direct_expr.Function.SIZE
			invoke _copy
			mem64[f + direct_expr.Function.machine] = machine
			tmp = 0
			mem64[f + direct_expr.Function.ir] = tmp
			mem64[f + direct_expr.Function.plan] = plan
			blob += PlanHeader.SIZE
			mem64[f + direct_expr.Function.slots] = blob
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract _plan_slots
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// _plan_slots(arg0=Function*, arg1=function AstNode*, arg2=node) -> ret0=1(ok)/0
// Replays this body's worker plan when one exists, else plans it here.
_plan_slots:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, fn @ abi.s1, node @ abi.s2, plans @ abi.s3, index @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			fn = a1
			node = a2
			tmp = mem64[f + direct_expr.Function.context]
			plans = mem64[tmp + direct_lower.DirectCtx.plans]
			if plans == 0 then
				goto .assign
			end
			index = mem64[plans + direct_lower.Plans.cursor]
			other = mem64[plans + direct_lower.Plans.count]
			tmp = mem64[plans + direct_lower.Plans.nodes]
			while index <u other do
				a0 = mem64[tmp + index * 8]
				if a0 == node then
					break
				end
				index += 1
			end
			if index == other then
				goto .assign
			end
			tmp = index
			tmp += 1
			mem64[plans + direct_lower.Plans.cursor] = tmp
			tmp = mem64[plans + direct_lower.Plans.codes]
			tmp = mem64[tmp + index * 8]
			if tmp ~= 0 then
				goto .assign
			end
			a0 = f
			tmp = mem64[plans + direct_lower.Plans.buffers]
			a1 = mem64[tmp + index * 8]
			tmp = mem64[plans + direct_lower.Plans.lengths]
			a2 = mem64[tmp + index * 8]
			a3 = node
			invoke _replay_plan
			if r0 ~= 0 then
				tmp = mem64[state + sapphire.ST_PARALLEL_LOWERED_FNS]
				tmp += 1
				mem64[state + sapphire.ST_PARALLEL_LOWERED_FNS] = tmp
				goto .done
			end
			.assign:
			a0 = f
			a1 = fn
			invoke _assign_slots
			.done:
		end
		ret
	end

contract lower_func
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// lower_func(arg0=DirectCtx*, arg1=fn_node_id) -> ret0=1(ok)/0(err)
lower_func:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let context @ abi.s0, f @ abi.s1, fn @ abi.s2, machine @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(body: direct_expr.Function, label_args: u64[7], errors: u64, node: u64), align 16
			context = a0
			mem64[stack + frame.node] = a1
			addr_stack @f, frame.body
			mem64[f + direct_expr.Function.context] = context
			tmp = mem64[state + sapphire.ST_ERR_COUNT]
			mem64[stack + frame.errors] = tmp
			tmp = mem64[context + direct_lower.DirectCtx.hydro_state]
			mem64[f + direct_expr.Function.hydro] = tmp
			machine = mem64[context + direct_lower.DirectCtx.ext_ctx]
			mem64[f + direct_expr.Function.machine] = machine
			tmp = 0
			mem64[machine + ext.EC_W32] = tmp
			mem64[machine + ext.EC_ALIAS_REFS] = tmp
			mem64[machine + ext.EC_ALIAS_FIRST] = tmp
			mem64[f + direct_expr.Function.proof_slots] = tmp
			mem64[f + direct_expr.Function.emitted_call] = tmp
			mem64[f + direct_expr.Function.blocked_gp] = tmp
			mem64[f + direct_expr.Function.spills] = tmp
			mem64[f + direct_expr.Function.pin_mask] = tmp
			mem64[f + direct_expr.Function.loop_line] = tmp
			mem64[f + direct_expr.Function.last_store_stmt] = tmp
			mem64[f + direct_expr.Function.last_store_off] = tmp
			mem64[f + direct_expr.Function.last_store_reg] = tmp
			mem64[f + direct_expr.Function.last_store_width] = tmp
			tmp = -1
			mem64[f + direct_expr.Function.break_label] = tmp
			mem64[f + direct_expr.Function.continue_label] = tmp
			a0 = f
			invoke direct_expr.node
			fn = r0
			mem64[f + direct_expr.Function.fn] = fn
			line = mem32[fn + defs.AstNode.line]
			mem64[f + direct_expr.Function.line] = line
			tmp = mem32[fn + defs.AstNode.d]
			mem64[context + direct_lower.DirectCtx.cur_fn_sym] = tmp
			tmp = -1
			other = mem64[context + direct_lower.DirectCtx.cur_ct_idx]
			a0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if other <u a0 then
				tmp = sapphire.CT_SIZE
				other *= tmp
				tmp = mem64[state + sapphire.ST_CONTRACTS]
				other += tmp
				tmp = mem64[other + sapphire.CT_CLOB_MASK]
			end
			mem64[f + direct_expr.Function.clobbers] = tmp
			a0 = f
			a1 = fn
			a2 = mem64[stack + frame.node]
			invoke _plan_slots
			if r0 == 0 then
				tmp = mem64[state + sapphire.ST_ERR_COUNT]
				other = mem64[stack + frame.errors]
				if tmp ~= other then
					goto .bad
				end
				goto .unsupported
			end
			a0 = f
			a1 = mem32[fn + defs.AstNode.d]
			invoke direct_expr.symbol
			a1 = r0
			a0 = f
			invoke direct_expr.function_name
			mem64[stack + frame.label_args + core.DULA_NAME] = r0
			addr_stack @a0, frame.label_args
			tmp = 0
			mem64[a0 + core.DULA_IS_LOCAL] = tmp
			tmp = mem64[machine + ext.EC_MOD]
			mem64[a0 + core.DULA_MOD] = tmp
			tmp = mem64[machine + ext.EC_SCOPE_PTR]
			mem64[a0 + core.DULA_SCOPE_PTR] = tmp
			tmp = mem64[machine + ext.EC_BITS]
			mem64[a0 + core.DULA_BITS] = tmp
			tmp = mem64[machine + ext.EC_FILE]
			mem64[a0 + core.DULA_FILE] = tmp
			mem64[a0 + core.DULA_LINE] = line
			invoke core.define_user_label
			tmp = mem64[state + sapphire.ST_ERR_COUNT]
			other = mem64[stack + frame.errors]
			if tmp ~= other then
				goto .bad
			end
			tmp = mem64[machine + ext.EC_SCOPE_PTR]
			tmp = mem64[tmp]
			mem64[context + direct_lower.DirectCtx.scope_id] = tmp
			a0 = f
			a1 = fn
			a2 = 1
			invoke _frame
			if r0 == 0 then
				goto .unsupported
			end
			a0 = machine
			a1 = line
			invoke ext_emit.new_priv
			mem64[f + direct_expr.Function.exit_label] = r0
			a0 = f
			a1 = mem32[fn + defs.AstNode.c]
			invoke _statement
			if r0 == 0 then
				goto .unsupported
			end
			a0 = machine
			a1 = mem64[f + direct_expr.Function.exit_label]
			a2 = line
			invoke ext_emit.place_priv
			mem64[f + direct_expr.Function.line] = line
			a0 = f
			a1 = fn
			a2 = 0
			invoke _frame
			if r0 == 0 then
				goto .unsupported
			end
			a0 = machine
			a1 = line
			invoke ext_native.emit_ret
			a0 = f
			a1 = fn
			invoke _signature
			// Contract analysis and cost queries need the final instructions even
			// on a budget miss. Plain builds still enforce budgets here.
			tmp = mem64[state + sapphire.ST_COLLECT_ADV]
			if tmp ~= 0 then
				other = mem64[state + sapphire.ST_ADV_FLAGS]
				movi @tmp, ~sapphire.ADVF_JSON
				other &= tmp
				if other == 0 then
					goto .finish
				end
				other &= sapphire.ADVF_CONTRACTS
				if other ~= 0 then
					goto .finish
				end
			end
			a0 = f
			a1 = mem32[fn + defs.AstNode.c]
			invoke direct_expr.node
			a1 = mem32[r0 + defs.AstNode.a]
			while a1 ~= 0 do
				a0 = f
				invoke direct_expr.node
				tmp = mem32[r0 + defs.AstNode.kind]
				if tmp ~= defs.NK_FN_CONTRACT then
					break
				end
				tmp = mem32[r0 + defs.AstNode.op]
				other = mem64[r0 + defs.AstNode.val]
				match tmp
					when defs.FNC_CALLS_NONE then
						tmp = mem64[f + direct_expr.Function.emitted_call]
						addr.near @a2, codegen.s_limit_calls
						other = 0
					when defs.FNC_STACK_MAX then
						tmp = mem64[f + direct_expr.Function.frame_size]
						addr.near @a2, codegen.s_limit_stack
					when defs.FNC_SPILLS then
						tmp = mem64[f + direct_expr.Function.spills]
						addr.near @a2, codegen.s_limit_spills
					else
						goto .next_contract
				end
				if tmp >u other then
					a1 = mem32[r0 + defs.AstNode.line]
					a0 = mem64[machine + ext.EC_FILE]
					invoke sys.diag_err
					goto .bad
				end
				.next_contract:
				a1 = mem32[r0 + defs.AstNode.next]
			end
			.finish:
			tmp = mem64[state + sapphire.ST_ERR_COUNT]
			other = mem64[stack + frame.errors]
			if tmp ~= other then
				goto .bad
			end
			a0 = f
			a1 = mem64[stack + frame.label_args + core.DULA_NAME]
			invoke direct_lower.record_plan
			r0 = 1
			goto .done
			.unsupported:
			a0 = mem64[machine + ext.EC_FILE]
			a1 = mem64[f + direct_expr.Function.line]
			addr.near @a2, _unsupported
			invoke sys.diag_err
			.bad:
			r0 = 0
			.done:
		end
		ret
	end
_unsupported: byte "unsupported Hydro function body in direct lowering", 0
