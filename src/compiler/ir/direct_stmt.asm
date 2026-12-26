// src/compiler/ir/direct_stmt.asm — Direct Hydro Function & Statement -> Sapphire Machine Statement Lowering
// Lowers typed Hydro functions directly into STMT_LABEL, STMT_INSN, ST_FRAMES_BUF,
// and structured ST_PROVE_ANNOTS without generating assembly text.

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
					elseif other ~= 0 then
						if other >=u defs.INTR_VEC_DOT then
							if other <=u defs.INTR_VEC_CLAMP then
								extra = 32
								goto .pair
							end
						end
						if other >=u defs.INTR_ATOMIC_CAS_U32 then
							if other <=u defs.INTR_ATOMIC_FETCH_ADD_U64 then
								extra = 24
								goto .pair
							end
						end
						if other >=u defs.INTR_MUL_WIDE_U64 then
							if other <=u defs.INTR_DIVMOD_I64 then
								extra = 16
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
									invoke direct_expr.home
									if r0 <u direct_expr.STACK_HOME then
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
								tmp = mem64[r0 + defs.AstNode.val]
								if tmp <=u 4095 then
									tmp = mem32[item + defs.AstNode.op]
									if tmp <=u defs.TK_MINUS_EQ then
										extra = 0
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
								goto .both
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
					if other == defs.OP_NEG then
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
				when defs.NK_ASM_BIND, defs.NK_CAST, defs.NK_BLOCK, defs.NK_EXPR_STMT, defs.NK_DEFER, defs.NK_RECORD_FIELD then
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(args: u64, regno: u64, fn: u64, offset: u64), align 16
			f = a0
			mem64[stack + frame.fn] = a1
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
			end
			other = mem64[f + direct_expr.Function.parameters]
			if other >u tmp then
				mem64[f + direct_expr.Function.stack_params] = other
			end
			mem64[stack + frame.args] = tmp
			mem64[f + direct_expr.Function.arguments] = tmp
			tmp = mem64[f + direct_expr.Function.calls]
			if tmp ~= 0 then
				tmp = mem64[r0 + sapphire.AP_SHADOW]
			end
			mem64[stack + frame.offset] = tmp
			roles = mem64[r0 + sapphire.AP_ROLES]
			roles += r0
			mem64[f + direct_expr.Function.roles] = roles
			tmp = mem8[roles + sapphire.AR_TEMPORARIES]
			mem64[f + direct_expr.Function.first] = tmp
			tmp = mem8[roles + sapphire.AR_TEMPORARIES + 1]
			mem64[f + direct_expr.Function.second] = tmp
			slot = mem64[f + direct_expr.Function.slots]
			index = 0
			.next:
			tmp = mem64[f + direct_expr.Function.count]
			if index >=u tmp then
				goto .layout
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
					goto .bad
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
			mem32[slot + codegen.SlotInfo.reg] = tmp
			.advance:
			index += 1
			slot += codegen.SlotInfo.SIZE
			goto .next
			.layout:
			a0 = f
			a1 = mem64[stack + frame.fn]
			a1 = mem32[a1 + defs.AstNode.c]
			a2 = 0
			invoke _need
			tmp = mem64[stack + frame.offset]
			mem64[f + direct_expr.Function.scratch] = tmp
			mem64[f + direct_expr.Function.top] = tmp
			tmp += r0
			mem64[f + direct_expr.Function.limit] = tmp
			other = mem64[f + direct_expr.Function.deferred]
			if other ~= 0 then
				tmp += 16
			end
			mem64[f + direct_expr.Function.locals_size] = tmp
			other = 0
			mem64[f + direct_expr.Function.deferred] = other
			mem64[f + direct_expr.Function.loop_base] = other
			other = mem64[f + direct_expr.Function.calls]
			if other ~= 0 then
				tmp += 8
				other = mem64[state + sapphire.ST_ARCH]
				if other ~= sapphire.ARCH_AARCH64 then
					tmp &= -16
					tmp += 8
					goto .sized
				end
			end
			tmp += 15
			tmp &= -16
			.sized:
			mem64[f + direct_expr.Function.frame_size] = tmp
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
			a1 = mem32[item + defs.AstNode.op]
			a1 -= defs.TK_PLUS_EQ
			a1 += defs.OP_ADD
			a2 = mem64[f + direct_expr.Function.second]
			a3 = mem64[f + direct_expr.Function.first]
			a4 = mem32[item + defs.AstNode.line]
			invoke direct_expr.arithmetic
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
			dest = mem8[tmp + sapphire.AR_RETURNS]
			counter = mem8[tmp + 1]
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
			tmp += 16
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
				tmp = mem64[f + direct_expr.Function.roles]
				field = mem8[tmp + sapphire.AR_RETURNS]
				a0 = f
				a1 = top
				a1 += direct_expr.STACK_HOME + 8
				a2 = field
				a3 = 1
				invoke direct_expr.transfer
				a0 = f
				a1 = field
				a2 = 0
				a3 = mem64[stack + frame.line]
				invoke direct_expr.immediate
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
				mem64[a0 + ext.EMA_REG] = field
				tmp = mem64[stack + frame.line]
				mem64[a0 + ext.EMA_LINE] = tmp
				tmp = 1
				mem64[a0 + ext.EMA_WIDTH] = tmp
				mem64[a0 + ext.EMA_SCALE_SIGN] = tmp
				tmp = 0
				mem64[a0 + ext.EMA_OFF_EXPR] = tmp
				tmp = -1
				mem64[a0 + ext.EMA_IDX_REG] = tmp
				invoke ext_emit.emit_store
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
				a0 = f
				a1 = top
				a1 += direct_expr.STACK_HOME + 8
				a2 = field
				a3 = 0
				invoke direct_expr.transfer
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
			if op == defs.TK_SLASH_EQ then
				a1 = item
				a2 = mem64[f + direct_expr.Function.second]
				a3 = mem64[f + direct_expr.Function.first]
				invoke direct_expr.divide
				goto .updated
			end
			a1 = op
			a1 -= defs.TK_PLUS_EQ
			a1 += defs.OP_ADD
			a2 = mem64[f + direct_expr.Function.second]
			a3 = mem64[f + direct_expr.Function.first]
			a4 = mem32[item + defs.AstNode.line]
			invoke direct_expr.arithmetic
			.updated:
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = mem32[lhs + defs.AstNode.type_id]
			invoke direct_expr.representation
			a1 = r0
			a0 = f
			a2 = mem64[f + direct_expr.Function.second]
			a3 = mem32[item + defs.AstNode.line]
			invoke direct_expr.normalize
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
			if tmp == defs.NK_FIELD then
				if op == defs.TK_EQ then
					a0 = f
					a1 = mem32[lhs + defs.AstNode.a]
					invoke direct_expr.node
					tmp = mem32[r0 + defs.AstNode.kind]
					if tmp == defs.NK_IDENT then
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
end

// A jump table needs private-symbol relocations, not integer label IDs.
// Keep the entries as expressions all the way through region placement.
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, test: u64[4]), align 16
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
			tmp = mem64[state + sapphire.ST_ACT_REG]
			mem64[stack + frame.saved] = tmp
			a0 = mem64[machine + ext.EC_MOD]
			addr.near @a1, _rodata
			invoke core_decl.find_or_create_region
			mem64[state + sapphire.ST_ACT_REG] = r0
			a0 = machine
			a1 = line
			invoke ext_emit.new_priv
			label_id = r0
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
			tmp = 8
			mem64[r0 + sapphire.SN_ARG1] = tmp
			tmp = mem64[table + Dispatch.entries]
			mem64[r0 + sapphire.SN_ARG2] = tmp
			tmp = mem64[table + Dispatch.count]
			mem64[r0 + sapphire.SN_ARG3] = tmp
			tmp = mem64[stack + frame.saved]
			mem64[state + sapphire.ST_ACT_REG] = tmp
			a0 = label_id
			a1 = line
			a2 = mem64[machine + ext.EC_FILE]
			invoke expr.make_priv_sym
			a1 = r0
			a0 = f
			a2 = mem64[f + direct_expr.Function.second]
			a3 = line
			invoke direct_expr.symbol_address
			a0 = machine
			a1 = sapphire.TOK_SHL
			a2 = mem64[f + direct_expr.Function.first]
			a3 = 3
			a4 = line
			invoke ext_emit.emit_alu_ri
			a0 = machine
			a1 = sapphire.TOK_PLUS
			a2 = mem64[f + direct_expr.Function.first]
			a3 = mem64[f + direct_expr.Function.second]
			a4 = line
			invoke ext_emit.emit_alu_rr
			a0 = f
			a1 = mem64[f + direct_expr.Function.first]
			a2 = a1
			a3 = 8
			a4 = 0
			invoke direct_expr.word_access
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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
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
			mem64[table + Dispatch.fallback] = r0
			a0 := r0
			a1 = mem64[stack + frame.line]
			a2 = mem64[f + direct_expr.Function.machine]
			a2 = mem64[a2 + ext.EC_FILE]
			invoke expr.make_priv_sym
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, table: u64, count: u64, errors: u64), align 16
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
					.scan:
					other = mem64[f + direct_expr.Function.arguments]
					if a3 >=u other then
						a3 = -1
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
			a0 = mem32[item + defs.AstNode.a]
			a1 = mem64[f + direct_expr.Function.fn]
			a2 = 1
			invoke codegen.emit_spec_expr
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			tmp = mem64[stack + frame.table]
			mem64[hydro + defs.State.slot_reg_tbl] = tmp
			tmp = mem64[stack + frame.count]
			mem64[hydro + defs.State.slot_cap] = tmp
			a1 = mem64[hydro + defs.State.out_len]
			mem64[hydro + defs.State.out_len] = start
			tmp = mem64[stack + frame.errors]
			other = mem64[hydro + defs.State.err_cnt]
			if tmp ~= other then
				r0 = 0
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(position: u64), align 16
			machine = a0
			item = a1
			errors = mem64[state + sapphire.ST_ERR_COUNT]
			origin = mem64[state + sapphire.ST_CUR_SRC_ORIGIN]
			tmp = sapphire.SRC_ORIGIN_HANDWRITTEN
			mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = tmp
			tmp = mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES]
			tmp += 1
			mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES] = tmp
			a0 = mem64[machine + ext.EC_FILE]
			a1 = mem64[item + defs.AstNode.ptr]
			a2 = mem64[item + defs.AstNode.len]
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
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_ASM_TARGET then
				tmp = mem32[item + defs.AstNode.op]
				if tmp == defs.ASM_TGT_X86_64 then
					other = mem64[state + sapphire.ST_ARCH]
					if other ~= sapphire.ARCH_X86 then
						goto .skip
					end
				elseif tmp == defs.ASM_TGT_AARCH64 then
					other = mem64[state + sapphire.ST_ARCH]
					if other ~= sapphire.ARCH_AARCH64 then
						goto .skip
					end
				else
					addr.near @other, _targets
					a0 = mem64[state + sapphire.ST_ABI]
					other = mem8[other + a0]
					if tmp ~= other then
						goto .skip
					end
				end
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
					tmp = 1
					mem64[machine + ext.EC_PORTABLE] = tmp
				end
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
					a0 = f
					a1 = mem32[item + defs.AstNode.c]
					invoke direct_expr.node
					a1 = mem32[r0 + defs.AstNode.d]
					if a1 ~= 0 then
						a0 = f
						invoke direct_expr.home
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
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_adjust:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, op @ abi.s1, remaining @ abi.s2, amount @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			op = a1
			remaining = mem64[f + direct_expr.Function.frame_size]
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
							goto .probe
						elseif tmp == sapphire.ABI_WIN64_A64 then
							.probe:
							a0 = f
							a1 = direct_expr.STACK_HOME
							a2 = mem64[f + direct_expr.Function.first]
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(record: u64[24], span_param: u64, slot: u64, lanes: u64, ptr_reg: u64), align 16
			f = a0
			fn = a1
			entering = a2
			tmp = mem64[f + direct_expr.Function.frame_size]
			if tmp == 0 then
				goto .ok
			end
			if entering ~= 0 then
				a1 = sapphire.TOK_MINUS
				invoke _adjust
			end
			current = 0
			tmp = mem64[f + direct_expr.Function.calls]
			if tmp ~= 0 then
				tmp = mem64[state + sapphire.ST_ARCH]
				if tmp == sapphire.ARCH_AARCH64 then
					a0 = f
					a1 = mem64[f + direct_expr.Function.locals_size]
					a1 += direct_expr.STACK_HOME
					a2 = 30
					a3 = entering
					invoke direct_expr.transfer
					current = 1
				end
			end
			if entering == 0 then
				a0 = f
				a1 = sapphire.TOK_PLUS
				invoke _adjust
				goto .ok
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
			tmp = 30
			mem8[a0 + frames.FR_SAVED] = tmp:32
			tmp = 0
			mem64[a0 + frames.FR_NSAVED_D] = tmp
			tmp = mem64[f + direct_expr.Function.machine]
			a1 = mem64[tmp + ext.EC_MOD]
			a2 = mem64[tmp + ext.EC_SCOPE_PTR]
			a2 = mem64[a2]
			a3 = mem64[tmp + ext.EC_FILE]
			a4 = mem64[f + direct_expr.Function.line]
			invoke debug_info.record_frame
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
				a1 = mem32[r0 + defs.AstNode.d]
				a0 = f
				invoke direct_expr.home
				mem64[stack + frame.slot] = r0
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
				other = mem64[f + direct_expr.Function.parameters]
				if other >u tmp then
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
				other = mem64[f + direct_expr.Function.roles]
				a2 = mem8[other + index]
				.copy_param:
				a0 = f
				a3 = 1
				invoke direct_expr.transfer
				if r0 == 0 then
					goto .done
				end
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
			tmp &= defs.SFLG_WIDE_CLOBBERS
			other = mem64[f + direct_expr.Function.calls]
			tmp |= other
			if tmp == 0 then
				tmp = mem64[state + sapphire.ST_ARCH]
				if tmp == sapphire.ARCH_AARCH64 then
					// Leaf allocation uses x0..x5 and the two ABI temporaries.
					other = 0x63f
					mem64[ct + sapphire.CT_CLOB_MASK] = other
				end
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(body: direct_expr.Function, label_args: u64[7], errors: u64), align 16
			context = a0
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
			mem64[f + direct_expr.Function.spills] = tmp
			mem64[f + direct_expr.Function.pin_mask] = tmp
			mem64[f + direct_expr.Function.loop_line] = tmp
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
			a0 = f
			a1 = fn
			invoke _assign_slots
			if r0 == 0 then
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
			a0 = machine
			a1 = line
			invoke ext_native.emit_ret
			a0 = f
			a1 = fn
			invoke _signature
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
			tmp = mem64[state + sapphire.ST_ERR_COUNT]
			other = mem64[stack + frame.errors]
			if tmp ~= other then
				goto .bad
			end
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
