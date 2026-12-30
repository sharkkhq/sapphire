// src/compiler/ir/direct_expr.asm — Direct Hydro Expression -> Sapphire Machine Statement Lowering
// Populates STMT_INSN directly via ext_emit without generating assembly text.

// Target register numbers, never host registers. Slots live only during lower_func.
struct Function, layout=c
	hydro: u64
	machine: u64
	roles: u64
	slots: u64
	count: u64
	first: u64
	second: u64
	exit_label: u64
	break_label: u64
	continue_label: u64
	line: u64
	context: u64
	arguments: u64
	parameters: u64
	pair: u64
	stack_params: u64
	assembly: u64
	calls: u64
	emitted_call: u64
	spills: u64
	frame_size: u64
	locals_size: u64
	scratch: u64
	top: u64
	limit: u64
	deferred: u64
	loop_base: u64
	loop_line: u64
	fn: u64
	proof_slots: u64
	pin_mask: u64
	ir: u64
	plan: u64
	block: u64
	outgoing: u64
	spill_index: u64
	blocked_gp: u64
	clobbers: u64 // contract GP clobbers; all ones without a contract
	allocated: u64
	spill_flags: u64
	spill_file: ptr
	spill_line: u64
	last_store_stmt: u64
	last_store_off: u64
	last_store_reg: u64
	last_store_width: u64
end

// Slot homes below 32 are physical GP numbers; larger homes encode SP offsets.
STACK_HOME = 32
INCOMING_WORD = 0xfffffffe

// Read the pointer-stable Hydro pages without changing the Sapphire pin.
contract node
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.ret0, flags
	stack_max 0
	stack_net 0
end
align 4
node:
	do
		let f @ abi.arg0, id @ abi.arg1, page @ abi.t0, result @ abi.ret0
		page = id
		page >>= defs.NODE_PAGE_SHIFT
		page <<= 3
		f = mem64[f + Function.hydro]
		f = mem64[f + defs.State.nodes]
		f = mem64[f + page]
		id &= defs.NODE_PAGE_MASK
		id <<= 6
		f += id
		result := f
		ret
	end

contract symbol
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.ret0, flags
	stack_max 0
	stack_net 0
end
align 4
symbol:
	do
		let f @ abi.arg0, id @ abi.arg1, page @ abi.t0, result @ abi.ret0
		page = id
		page >>= defs.SYM_PAGE_SHIFT
		page <<= 3
		f = mem64[f + Function.hydro]
		f = mem64[f + defs.State.syms]
		f = mem64[f + page]
		id &= defs.SYM_PAGE_MASK
		id <<= 6
		f += id
		result := f
		ret
	end

contract representation
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, abi.ret0, flags
	stack_max 0
	stack_net 0
end
align 4
representation:
	do
		let f @ abi.arg0, id @ abi.arg1, page @ abi.t0, entry @ abi.t1, result @ abi.ret0
		f = mem64[f + Function.hydro]
		f = mem64[f + defs.State.types]
		.again:
		page = id
		page >>= defs.TYPE_PAGE_SHIFT
		page <<= 3
		entry = mem64[f + page]
		id &= defs.TYPE_PAGE_MASK
		id <<= 5
		entry += id
		page = mem32[entry + defs.TypeDesc.kind]
		if page == defs.TY_DISTINCT then
			id = mem32[entry + defs.TypeDesc.elem]
			goto .again
		elseif page == defs.TY_ENUM then
			id = mem32[entry + defs.TypeDesc.count]
			goto .again
		end
		result = entry
		ret
	end

contract is_span
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
is_span:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, f @ abi.s0
		frame save abi.lr, abi.s0, align 16
			f = a0
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			tmp -= defs.TY_SPAN
			r0 = 0
			if tmp <=u 1 then
				r0 = 1
			end
		end
		ret
	end

contract home
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
home:
	do
		let a0 @ abi.arg0, id @ abi.arg1, r0 @ abi.ret0, f @ abi.s0, tmp @ abi.t0, other @ abi.t1
		frame save abi.lr, abi.s0, align 16
			f = a0
			if id == 0 then
				goto .bad
			end
			invoke symbol
			tmp = mem32[r0 + defs.Sym.kind]
			if tmp == defs.SYMK_PIN then
				id = mem64[r0 + defs.Sym.name_len]
				a0 = mem64[r0 + defs.Sym.name_ptr]
				invoke sys.strndup
				a0 := r0
				invoke core_abi.pin_find
				if r0 == 0 then
					goto .bad
				end
				a0 := r0
				invoke core_abi.pin_active_reg
				if r0 >=u 32 then
					goto .bad
				end
				tmp = 1
				tmp <<= r0
				other = mem64[f + Function.pin_mask]
				other |= tmp
				mem64[f + Function.pin_mask] = other
				goto .done
			end
			if tmp <u defs.SYMK_PARAM then
				goto .bad
			end
			if tmp >u defs.SYMK_LOCAL then
				goto .bad
			end
			tmp = mem32[r0 + defs.Sym.slot]
			other = mem64[f + Function.count]
			if tmp >=u other then
				goto .bad
			end
			id = tmp
			tmp <<= 5
			other = mem64[f + Function.slots]
			tmp += other
			r0 = mem32[tmp + codegen.SlotInfo.reg]
			movi @other, INCOMING_WORD
			if r0 == other then
				// Win64: entry SP + return PC + index * 8 (includes four shadow words).
				id <<= 3
				r0 = mem64[f + Function.frame_size]
				r0 += id
				r0 += STACK_HOME + 8
			end
			goto .done
			.bad:
			r0 = -1
			.done:
		end
		ret
	end

// transfer(f, home, register, mode): bit 0 stores; vector lanes use 32-bit frame accesses.
LANE = 2
contract transfer
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
transfer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let machine @ abi.s0, line @ abi.s1, writing @ abi.s2, func @ abi.s3, off @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(access: u64[8], reg: u64, width: u64), align 16
			func = a0
			machine = mem64[a0 + Function.machine]
			line = mem64[a0 + Function.line]
			writing = a3
			if a1 <u STACK_HOME then
				if a1 == a2 then
					goto .ok
				end
				if writing == 0 then
					tmp = a1
					a1 = a2
					a2 = tmp
				end
				a0 = machine
				a3 = line
				invoke ext_emit.emit_copy
				goto .ok
			end
			a1 -= STACK_HOME
			off = a1
			mem64[stack + frame.reg] = a2
			other = 8
			if writing >=u LANE then
				other = 4
				writing &= 1
			elseif writing ~= 0 then
				// Count actual temporary saves, not writes to locals or the saved LR.
				tmp = mem64[a0 + Function.scratch]
				if a1 >=u tmp then
					tmp = mem64[a0 + Function.limit]
					if a1 <u tmp then
						tmp = mem64[a0 + Function.allocated]
						if tmp == 0 then
							tmp = mem64[a0 + Function.spills]
							tmp += 1
							mem64[a0 + Function.spills] = tmp
						end
					end
				end
			end
			mem64[stack + frame.width] = other
			tmp = mem64[a0 + Function.frame_size]
			mem64[stack + frame.access + ext.EMA_WIDTH] = other
			if a1 >=u tmp then
				// Only the declared incoming stack words are addressable above the frame.
				other = mem64[state + sapphire.ST_ARCH]
				if other == sapphire.ARCH_AARCH64 then
					goto .bad
				end
				tmp += 8
				other = mem64[a0 + Function.arguments]
				if other == 4 then
					tmp += 32
				else
					other = mem64[a0 + Function.fn]
					other = mem32[other + defs.AstNode.flags]
					other &= defs.NFLG_EXPORT_C
					if other == 0 then
						goto .bad
					end
				end
				if a1 <u tmp then
					goto .bad
				end
				other = mem64[a0 + Function.parameters]
				a0 = mem64[a0 + Function.arguments]
				if other <=u a0 then
					goto .bad
				end
				other -= a0
				other <<= 3
				tmp += other
				if a1 >=u tmp then
					goto .bad
				end
				other = 8
			end
			tmp -= a1
			if tmp <u other then
				.bad:
				r0 = 0
				goto .done
			end
			// Elide immediate back-to-back [sp+off] store->reload with no intervening statement.
			if writing == 0 then
				if other == 8 then
					tmp = mem64[func + Function.last_store_stmt]
					if tmp ~= 0 then
						invoke _cur_stmt_count
						tmp = mem64[func + Function.last_store_stmt]
						if tmp == r0 then
							tmp = mem64[func + Function.last_store_off]
							if tmp == off then
								tmp = mem64[func + Function.last_store_width]
								if tmp == 8 then
									a2 = mem64[func + Function.last_store_reg]
									a1 = mem64[stack + frame.reg]
									if a1 == a2 then
										goto .ok
									end
									a0 = machine
									a3 = line
									invoke ext_emit.emit_copy
									goto .ok
								end
							end
						end
					end
				end
			end
			mem64[stack + frame.access + ext.EMA_CTX] = machine
			mem64[stack + frame.access + ext.EMA_LINE] = line
			a2 = mem64[stack + frame.reg]
			mem64[stack + frame.access + ext.EMA_REG] = a2
			tmp = mem64[state + sapphire.ST_ARCH]
			other = 4
			if tmp == sapphire.ARCH_AARCH64 then
				other = 31
			end
			mem64[stack + frame.access + ext.EMA_BASE] = other
			tmp = -1
			mem64[stack + frame.access + ext.EMA_IDX_REG] = tmp
			tmp = 1
			mem64[stack + frame.access + ext.EMA_SCALE_SIGN] = tmp
			a0 = off
			a1 = 0
			a2 = line
			a3 = mem64[machine + ext.EC_FILE]
			invoke expr.make_int
			mem64[stack + frame.access + ext.EMA_OFF_EXPR] = r0
			addr_stack @a0, frame.access
			if writing == 0 then
				invoke ext_emit.emit_load
			else
				invoke ext_emit.emit_store
				invoke _cur_stmt_count
				mem64[func + Function.last_store_stmt] = r0
				mem64[func + Function.last_store_off] = off
				tmp = mem64[stack + frame.reg]
				mem64[func + Function.last_store_reg] = tmp
				tmp = mem64[stack + frame.width]
				mem64[func + Function.last_store_width] = tmp
			end
			.ok:
			r0 = 1
			.done:
		end
		ret
	end

// Return the active statement count (region stmt_len when inside a region, else ST_STMT_LEN).
contract _cur_stmt_count
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_cur_stmt_count:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = mem64[state + sapphire.ST_ACT_REG]
			if a0 >=s 0 then
				invoke core.reg_ptr
				r0 = mem64[r0 + sapphire.RG_STMT_LEN]
			else
				r0 = mem64[state + sapphire.ST_STMT_LEN]
			end
		end
		ret
	end

contract immediate
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
immediate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let machine @ abi.s0, dst @ abi.s1, line @ abi.s2, bits_left @ abi.s3, shift @ abi.s4, tmp @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
			machine = mem64[a0 + Function.machine]
			dst = a1
			line = a3
			bits_left = a2
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				a0 = bits_left
				a1 = 1
				invoke frames.a64_fits_single_mov
				if r0 == 0 then
					a0 = bits_left
					a0 &= 0xffff
					bits_left >>= 16
					goto .first
				end
			end
			a0 = bits_left
			bits_left = 0
			.first:
			a1 = 0
			a2 = line
			a3 = mem64[machine + ext.EC_FILE]
			invoke expr.make_int
			a2 = r0
			a0 = machine
			a1 = dst
			a3 = line
			invoke ext_emit.emit_mov_imm
			shift = 16
			while bits_left ~= 0 do
				tmp = bits_left
				tmp &= 0xffff
				if tmp ~= 0 then
					a0 = machine
					addr.near @a1, a64_enc._k_movk
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = dst
					a3 = line
					invoke ext_emit.aop_reg
					a0 = bits_left
					a0 &= 0xffff
					a1 = 0
					a2 = line
					a3 = mem64[machine + ext.EC_FILE]
					invoke expr.make_int
					a1 = r0
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a2 = line
					invoke ext_emit.aop_imm
					a0 = shift
					a1 = 0
					a2 = line
					a3 = mem64[machine + ext.EC_FILE]
					invoke expr.make_int
					a1 = mem64[stack + frame.insn]
					a2 = a1
					a2 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
					tmp = a64_enc.AOP_MOD
					mem16[a2 + a64_enc.AO_KIND] = tmp:32
					tmp = a64_enc.AMOD_LSL
					mem16[a2 + a64_enc.AO_A] = tmp:32
					mem64[a2 + a64_enc.AO_B] = r0
					mem64[a2 + a64_enc.AO_LINE] = line
					a0 = machine
					a2 = line
					invoke ext_emit.emit_stmt
				end
				bits_left >>= 16
				shift += 16
			end
		end
		ret
	end

// memory(Function*, typed lvalue*, address register, data register, store)
contract memory
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
memory:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let tmp @ abi.t0, other @ abi.t1, writing @ abi.s0
		frame save abi.lr, abi.s0, locals(access: u64[8]), align 16
			writing = a4
			tmp = mem64[a0 + Function.machine]
			mem64[stack + frame.access + ext.EMA_CTX] = tmp
			mem64[stack + frame.access + ext.EMA_BASE] = a2
			mem64[stack + frame.access + ext.EMA_REG] = a3
			tmp = mem32[a1 + defs.AstNode.line]
			mem64[stack + frame.access + ext.EMA_LINE] = tmp
			tmp = 0
			mem64[stack + frame.access + ext.EMA_OFF_EXPR] = tmp
			tmp = -1
			mem64[stack + frame.access + ext.EMA_IDX_REG] = tmp
			a1 = mem32[a1 + defs.AstNode.type_id]
			invoke representation
			tmp = mem32[r0 + defs.TypeDesc.size]
			other = mem32[r0 + defs.TypeDesc.kind]
			if other >u defs.TY_CONST_PTR then
				if other ~= defs.TY_FN then
					goto .bad
				end
			end
			if tmp == 0 then
				goto .bad
			end
			mem64[stack + frame.access + ext.EMA_WIDTH] = tmp
			a1 = 1
			if other == defs.TY_INT then
				if tmp <u 8 then
					a1 = 257
				end
			end
			mem64[stack + frame.access + ext.EMA_SCALE_SIGN] = a1
			addr_stack @a0, frame.access
			if writing == 0 then
				invoke ext_emit.emit_load
			else
				invoke ext_emit.emit_store
			end
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract add_offset
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
add_offset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let machine @ abi.s0, dst @ abi.s1, offset @ abi.s2, line @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			machine = mem64[a0 + Function.machine]
			dst = a1
			offset = a2
			line = a3
			while offset ~= 0 do
				a0 = machine
				a1 = sapphire.TOK_PLUS
				a2 = dst
				a3 = offset
				if a3 >u 4095 then
					a3 = 4095
				end
				offset -= a3
				a4 = line
				invoke ext_emit.emit_alu_ri
			end
		end
		ret
	end

contract stack_address
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
stack_address:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, dst @ abi.s1, offset @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			dst = a1
			offset = a2
			line = a3
			offset -= STACK_HOME
			tmp = mem64[f + Function.frame_size]
			if offset >=u tmp then
				r0 = 0
				goto .done
			end
			a0 = mem64[f + Function.machine]
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_mov
				a2 = 2
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_SP
				a2 = 31
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[f + Function.machine]
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				a2 = 4
				invoke ext_emit.emit_copy
			end
			a0 = f
			a1 = dst
			a2 = offset
			a3 = line
			invoke add_offset
			r0 = 1
			.done:
		end
		ret
	end

contract const_int
	inputs abi.arg0, abi.arg1
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// Returns (ret0=1, ret1=val) if nid is an integer literal, SYMK_CONST ident,
// integer cast of a constant, or +/- binary combination of two integer constants.
const_int:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, lhs @ abi.s2, op @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			invoke node
			item = r0
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_CAST then
				a0 = f
				a1 = mem32[item + defs.AstNode.type_id]
				invoke representation
				lhs = r0
				tmp = mem32[lhs + defs.TypeDesc.kind]
				if tmp == defs.TY_INT then
					goto .cast_ok
				elseif tmp == defs.TY_UINT then
					.cast_ok:
					op = mem32[lhs + defs.TypeDesc.size]
					lhs = tmp
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke const_int
					if r0 == 0 then
						goto .no
					end
					if op == 1 then
						if lhs == defs.TY_INT then
							r1 = sext8(r1)
						else
							r1 &= 255
						end
					elseif op == 2 then
						if lhs == defs.TY_INT then
							r1 = sext16(r1)
						else
							r1 &= 65535
						end
					elseif op == 4 then
						if lhs == defs.TY_INT then
							r1 = sext32(r1)
						else
							r1 <<= 32
							r1 >>= 32
						end
					end
					r0 = 1
					goto .done
				end
				goto .no
			elseif tmp == defs.NK_INT_LIT then
				r1 = mem64[item + defs.AstNode.val]
				r0 = 1
				goto .done
			elseif tmp == defs.NK_IDENT then
				a0 = f
				a1 = mem32[item + defs.AstNode.d]
				invoke symbol
				tmp = mem32[r0 + defs.Sym.kind]
				if tmp == defs.SYMK_CONST then
					r1 = mem64[r0 + defs.Sym.val]
					r0 = 1
					goto .done
				end
			elseif tmp == defs.NK_BINARY then
				op = mem32[item + defs.AstNode.op]
				if op == defs.OP_ADD then
					goto .bin
				elseif op == defs.OP_SUB then
					.bin:
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke const_int
					if r0 == 0 then
						goto .no
					end
					lhs = r1
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke const_int
					if r0 == 0 then
						goto .no
					end
					if op == defs.OP_ADD then
						lhs += r1
					else
						lhs -= r1
					end
					r1 := lhs
					r0 = 1
					goto .done
				end
			end
			.no:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

contract expr_has_call
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// Returns 1 if expression subtree may perform a call/intrinsic or side effect, 0 if pure.
expr_has_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a1 == 0 then
				r0 = 0
				goto .done
			end
			f = a0
			invoke node
			item = r0
			tmp = mem32[item + defs.AstNode.kind]
			match tmp
				when defs.NK_INT_LIT, defs.NK_FLOAT_LIT, defs.NK_BOOL_LIT, defs.NK_STR_LIT, defs.NK_NIL_LIT, defs.NK_IDENT, defs.NK_SIZEOF, defs.NK_ALIGNOF, defs.NK_OFFSETOF, defs.NK_ENUM_DOT then
					r0 = 0
					goto .done
				when defs.NK_FIELD, defs.NK_UNARY, defs.NK_CAST then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke expr_has_call
					goto .done
				when defs.NK_BINARY, defs.NK_INDEX then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke expr_has_call
					if r0 ~= 0 then
						goto .done
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke expr_has_call
					goto .done
				else
					r0 = 1
			end
			.done:
		end
		ret
	end

contract _arg_reg_mask
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// Returns (ret0=1, ret1=gp_reg_mask) if expr is safe for direct arg-reg loading
// (no calls, no div/mod, no variable shift), else (0, 0).
_arg_reg_mask:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, msk @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a1 == 0 then
				r0 = 1
				r1 = 0
				goto .done
			end
			f = a0
			invoke node
			item = r0
			tmp = mem32[item + defs.AstNode.kind]
			match tmp
				when defs.NK_INT_LIT, defs.NK_FLOAT_LIT, defs.NK_BOOL_LIT, defs.NK_STR_LIT, defs.NK_NIL_LIT, defs.NK_SIZEOF, defs.NK_ALIGNOF, defs.NK_OFFSETOF, defs.NK_ENUM_DOT then
					r0 = 1
					r1 = 0
					goto .done
				when defs.NK_IDENT then
					a0 = f
					a1 = mem32[item + defs.AstNode.d]
					invoke symbol
					tmp = mem32[r0 + defs.Sym.kind]
					if tmp == defs.SYMK_FUNC then
						r0 = 1
						r1 = 0
						goto .done
					elseif tmp == defs.SYMK_IMPORT_FUNC then
						r0 = 1
						r1 = 0
						goto .done
					elseif tmp == defs.SYMK_CONST then
						r0 = 1
						r1 = 0
						goto .done
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.d]
					invoke home
					if r0 <u STACK_HOME then
						r1 = 1
						r1 <<= r0
					else
						r1 = 0
					end
					r0 = 1
					goto .done
				when defs.NK_FIELD, defs.NK_UNARY, defs.NK_CAST then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke _arg_reg_mask
					goto .done
				when defs.NK_INDEX then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke _arg_reg_mask
					if r0 == 0 then
						goto .no
					end
					msk = r1
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke _arg_reg_mask
					if r0 == 0 then
						goto .no
					end
					r1 |= msk
					r0 = 1
					goto .done
				when defs.NK_BINARY then
					tmp = mem32[item + defs.AstNode.op]
					if tmp == defs.OP_DIV then
						goto .no
					elseif tmp == defs.OP_MOD then
						goto .no
					elseif tmp == defs.OP_SHL then
						a0 = f
						a1 = mem32[item + defs.AstNode.b]
						invoke const_int
						if r0 == 0 then
							goto .no
						end
					elseif tmp == defs.OP_SHR then
						a0 = f
						a1 = mem32[item + defs.AstNode.b]
						invoke const_int
						if r0 == 0 then
							goto .no
						end
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke _arg_reg_mask
					if r0 == 0 then
						goto .no
					end
					msk = r1
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke _arg_reg_mask
					if r0 == 0 then
						goto .no
					end
					r1 |= msk
					r0 = 1
					goto .done
				else
					goto .no
			end
			.no:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// address(Function*, lvalue*, dst, spare). Never alter a promoted base in place.
contract address
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
address:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, spare @ abi.s3, line @ abi.s4, tmp @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stride: u64), align 16
			f = a0
			item = a1
			dst = a2
			spare = a3
			line = mem32[item + defs.AstNode.line]
			tmp = mem32[item + defs.AstNode.flags]
			tmp &= defs.NFLG_STATIC_ARRAY
			if tmp ~= 0 then
				invoke _target
				a1 = r0
				a0 = f
				a2 = dst
				a3 = line
				invoke symbol_address
				goto .done
			end
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_IDENT then
				a1 = mem32[item + defs.AstNode.d]
				invoke home
				a2 = r0
				a0 = f
				a1 = dst
				a3 = line
				invoke stack_address
				goto .done
			elseif tmp == defs.NK_UNARY then
				tmp = mem32[item + defs.AstNode.op]
				if tmp ~= defs.OP_DEREF then
					goto .bad
				end
			elseif tmp ~= defs.NK_FIELD then
				if tmp ~= defs.NK_INDEX then
					goto .bad
				end
				if spare <s 0 then
					// Constant index needs no spare temporary (uses add_offset directly).
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke const_int
					if r0 == 0 then
						// An indexed base under a field or address-of still needs both temporaries.
						spare = mem64[f + Function.first]
						if spare == dst then
							spare = mem64[f + Function.second]
						end
						line = mem64[f + Function.top]
						tmp = mem64[f + Function.limit]
						if line >=u tmp then
							goto .bad
						end
						tmp = line
						tmp += 8
						mem64[f + Function.top] = tmp
						a0 = f
						a1 = line
						a1 += STACK_HOME
						a2 = spare
						a3 = 1
						invoke transfer
						a0 = f
						a1 = item
						a2 = dst
						a3 = spare
						invoke address
						mem64[f + Function.top] = line
						if r0 == 0 then
							goto .done
						end
						a0 = f
						a1 = line
						a1 += STACK_HOME
						a2 = spare
						a3 = 0
						invoke transfer
						goto .done
					end
				end
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			if tmp == defs.TY_SPAN then
				goto .span
			elseif tmp == defs.TY_CONST_SPAN then
				.span:
				tmp = mem32[item + defs.AstNode.kind]
				if tmp ~= defs.NK_INDEX then
					goto .bad
				end
			elseif tmp == defs.TY_ARRAY then
				goto .aggregate
			elseif tmp == defs.TY_STRUCT then
				.aggregate:
				a0 = f
				a1 = mem32[item + defs.AstNode.a]
				invoke node
				a1 = r0
				a0 = f
				a2 = dst
				a3 = spare
				invoke address
				goto .base
			elseif tmp ~= defs.TY_PTR then
				if tmp ~= defs.TY_CONST_PTR then
					goto .bad
				end
			end
			// Index-first fast path for `ptr[complex_idx]` when base is a simple NK_IDENT (not in dst):
			// avoids spilling `dst` to stack in `.preserve` while evaluating `complex_idx`.
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_INDEX then
				if spare >=s 0 then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke node
					tmp = mem32[r0 + defs.AstNode.kind]
					if tmp == defs.NK_IDENT then
						a1 = mem32[r0 + defs.AstNode.d]
						a0 = f
						invoke home
						if r0 ~= dst then
							if r0 ~= spare then
								a0 = f
								a1 = mem32[item + defs.AstNode.b]
								invoke node
								tmp = mem32[r0 + defs.AstNode.kind]
								if tmp ~= defs.NK_IDENT then
									if tmp ~= defs.NK_INT_LIT then
										a0 = f
										a1 = mem32[item + defs.AstNode.b]
										invoke const_int
										if r0 == 0 then
											a0 = f
											a1 = mem32[item + defs.AstNode.b]
											invoke expr_has_call
											if r0 == 0 then
												a0 = f
												a1 = mem32[item + defs.AstNode.b]
												a2 = spare
												a3 = dst
												invoke value
												if r0 == 0 then
													goto .done
												end
												a0 = f
												a1 = mem32[item + defs.AstNode.a]
												a2 = dst
												a3 = -1
												invoke value
												if r0 == 0 then
													goto .done
												end
												goto .idx_scale
											end
										end
									end
								end
							end
						end
					end
				end
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			a2 = dst
			a3 = spare
			invoke value
			.base:
			if r0 == 0 then
				goto .done
			end
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_FIELD then
				a0 = f
				a1 = dst
				a2 = mem64[item + defs.AstNode.val]
				a3 = line
				invoke add_offset
			elseif tmp == defs.NK_INDEX then
				// Fast path: constant integer index uses add_offset directly (zero spare needed).
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				invoke const_int
				if r0 ~= 0 then
					mem64[stack + frame.stride] = r1
					a0 = f
					a1 = mem32[item + defs.AstNode.type_id]
					invoke representation
					a2 = mem32[r0 + defs.TypeDesc.size]
					tmp = mem64[stack + frame.stride]
					a2 *= tmp
					if a2 ~= 0 then
						a0 = f
						a1 = dst
						a3 = line
						invoke add_offset
					end
					goto .ok
				end
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				a2 = spare
				a3 = -1
				tmp = mem64[f + Function.first]
				if dst ~= tmp then
					if spare == tmp then
						tmp = mem64[f + Function.second]
						if dst ~= tmp then
							a3 = tmp
						end
					end
				end
				if a3 <s 0 then
					tmp = mem64[f + Function.second]
					if dst ~= tmp then
						if spare == tmp then
							tmp = mem64[f + Function.first]
							if dst ~= tmp then
								a3 = tmp
							end
						end
					end
				end
				invoke value
				if r0 == 0 then
					goto .done
				end
				.idx_scale:
				a0 = f
				a1 = mem32[item + defs.AstNode.type_id]
				invoke representation
				a3 = mem32[r0 + defs.TypeDesc.size]
				if a3 >u 1 then
					tmp = a3
					tmp -= 1
					tmp &= a3
					if tmp == 0 then
						a0 = mem64[f + Function.machine]
						a1 = sapphire.TOK_SHL
						a3 = ctz64(a3)
						a2 = spare
						a4 = line
						invoke ext_emit.emit_alu_ri
					else
						tmp = mem64[state + sapphire.ST_ARCH]
						if tmp ~= sapphire.ARCH_AARCH64 then
							movi @tmp, 0x7fffffff
							if a3 <=u tmp then
								a0 = mem64[f + Function.machine]
								a1 = sapphire.TOK_STAR
								a2 = spare
								a4 = line
								invoke ext_emit.emit_alu_ri
								goto .scaled
							end
						end
						mem64[stack + frame.stride] = a3
						a0 = f
						a1 = mem64[f + Function.top]
						a1 += STACK_HOME
						a2 = dst
						a3 = 1
						invoke transfer
						if r0 == 0 then
							goto .done
						end
						a0 = f
						a1 = dst
						a2 = mem64[stack + frame.stride]
						a3 = line
						invoke immediate
						a0 = f
						a1 = defs.OP_MUL
						a2 = spare
						a3 = dst
						a4 = line
						invoke arithmetic
						a0 = f
						a1 = mem64[f + Function.top]
						a1 += STACK_HOME
						a2 = dst
						a3 = 0
						invoke transfer
					end
				end
				.scaled:
				a0 = mem64[f + Function.machine]
				a1 = sapphire.TOK_PLUS
				a2 = dst
				a3 = spare
				a4 = line
				invoke ext_emit.emit_alu_rr
			end
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract normalize
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
normalize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let machine @ abi.s0, size @ abi.t0, kind @ abi.t1
		frame save abi.lr, abi.s0, align 16
			machine = mem64[a0 + Function.machine]
			size = mem32[a1 + defs.TypeDesc.size]
			if size >=u 8 then
				goto .done
			end
			if size == 0 then
				goto .done
			end
			kind = mem32[a1 + defs.TypeDesc.kind]
			a0 = machine
			a1 = a2
			a4 = 0
			if kind == defs.TY_INT then
				a4 = 1
			elseif size == 4 then
				// Both ISAs zero the upper half on a 32-bit destination write.
				kind = 1
				mem64[machine + ext.EC_W32] = kind
				invoke ext_emit.emit_copy
				kind = 0
				mem64[machine + ext.EC_W32] = kind
				goto .done
			end
			a5 = a3
			a3 = size
			a3 <<= 3
			invoke ext_emit.emit_extend
			.done:
		end
		ret
	end

// Hydro division never traps. Test zero before division and use negation
// for signed / -1, including INT_MIN. Slot assignment reserves the x86 dividend pair.
contract divide
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
divide:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, machine @ abi.s1, dst @ abi.s2, rhs @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], zero: u64, join: u64, normal: u64, signed: u64, op: u64, slot: u64), align 16
			f = a0
			machine = mem64[f + Function.machine]
			dst = a2
			rhs = a3
			line = mem32[a1 + defs.AstNode.line]
			tmp = mem32[a1 + defs.AstNode.op]
			if tmp == defs.TK_SLASH_EQ then
				a1 = mem32[a1 + defs.AstNode.a]
				invoke node
				a1 = r0
				tmp = defs.OP_DIV
			end
			mem64[stack + frame.op] = tmp
			a1 = mem32[a1 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			mem64[stack + frame.signed] = tmp
			tmp = mem64[f + Function.top]
			tmp += 16
			other = mem64[f + Function.limit]
			if tmp >u other then
				r0 = 0
				goto .done
			end
			tmp += STACK_HOME - 16
			mem64[stack + frame.slot] = tmp
			tmp = mem64[stack + frame.op]
			if tmp == defs.INTR_MUL_WIDE_U64 then
				goto .multiply
			elseif tmp == defs.INTR_MUL_WIDE_I64 then
				.multiply:
				other = mem64[state + sapphire.ST_ARCH]
				if other ~= sapphire.ARCH_AARCH64 then
					goto .x_pair
				end
				a0 = f
				a1 = mem64[stack + frame.slot]
				a2 = dst
				a3 = 1
				invoke transfer
				a0 = machine
				addr.near @a1, ext.ext_kw_umulh
				tmp = mem64[stack + frame.op]
				if tmp == defs.INTR_MUL_WIDE_I64 then
					addr.near @a1, _smulh
				end
				a2 = dst
				a2 |= a64_enc.RCLS_X << 8
				a3 = a2
				a4 = rhs
				a4 |= a64_enc.RCLS_X << 8
				a5 = line
				invoke ext_emit._emit_a64_3r
				a0 = f
				a1 = mem64[stack + frame.slot]
				a1 += 8
				a2 = dst
				a3 = 1
				invoke transfer
				a0 = f
				a1 = mem64[stack + frame.slot]
				a2 = dst
				a3 = 0
				invoke transfer
				a0 = machine
				a1 = sapphire.TOK_STAR
				a2 = dst
				a3 = rhs
				a4 = line
				invoke ext_emit.emit_alu_rr
				a0 = f
				a1 = mem64[stack + frame.slot]
				a1 += 8
				a2 = rhs
				a3 = 0
				invoke transfer
				goto .done
			end
			a0 = machine
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.join] = r0
			a0 = machine
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.zero] = r0
			a2 = r0
			a0 = machine
			addr_stack @a1, frame.test
			tmp = ext.GK_NZ
			mem64[a1 + ext.EG_KIND] = tmp
			mem64[a1 + ext.EG_REG] = rhs
			a3 = line
			invoke ext_emit.emit_false_branch
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				tmp = mem64[stack + frame.op]
				if tmp ~= defs.OP_DIV then
					a0 = f
					a1 = mem64[stack + frame.slot]
					a2 = dst
					a3 = 1
					invoke transfer
				end
				a0 = machine
				addr.near @a1, _udiv
				tmp = mem64[stack + frame.signed]
				if tmp == defs.TY_INT then
					addr.near @a1, _sdiv
				end
				a2 = dst
				a2 |= a64_enc.RCLS_X << 8
				a3 = a2
				a4 = rhs
				a4 |= a64_enc.RCLS_X << 8
				a5 = line
				invoke ext_emit._emit_a64_3r
				tmp = mem64[stack + frame.op]
				if tmp ~= defs.OP_DIV then
					a0 = f
					a1 = mem64[stack + frame.slot]
					a1 += 8
					a2 = dst
					a3 = 1
					invoke transfer
					a0 = machine
					a1 = sapphire.TOK_STAR
					a2 = dst
					a3 = rhs
					a4 = line
					invoke ext_emit.emit_alu_rr
					a0 = f
					a1 = mem64[stack + frame.slot]
					a2 = rhs
					a3 = 0
					invoke transfer
					a0 = machine
					a1 = sapphire.TOK_MINUS
					a2 = rhs
					a3 = dst
					a4 = line
					invoke ext_emit.emit_alu_rr
					a0 = f
					a1 = mem64[stack + frame.slot]
					a1 += 8
					tmp = mem64[stack + frame.op]
					if tmp == defs.OP_MOD then
						a1 = rhs
					end
					a2 = dst
					a3 = 0
					invoke transfer
				end
				goto .finish
			end
			tmp = mem64[stack + frame.signed]
			if tmp == defs.TY_INT then
				a0 = machine
				a1 = sapphire.TOK_PLUS
				a2 = rhs
				a3 = 1
				a4 = line
				invoke ext_emit.emit_alu_ri
				a0 = machine
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.normal] = r0
				a2 = r0
				a0 = machine
				addr_stack @a1, frame.test
				tmp = ext.GK_Z
				mem64[a1 + ext.EG_KIND] = tmp
				a3 = line
				invoke ext_emit.emit_false_branch
				a0 = machine
				a1 = sapphire.TOK_MINUS
				a2 = dst
				a3 = line
				invoke ext_emit.emit_unary
				a0 = machine
				a1 = mem64[stack + frame.join]
				tmp = mem64[stack + frame.op]
				if tmp == defs.OP_MOD then
					a1 = mem64[stack + frame.zero]
				end
				a2 = line
				invoke ext_emit.emit_jump_priv
				a0 = machine
				a1 = mem64[stack + frame.normal]
				a2 = line
				invoke ext_emit.place_priv
				a0 = machine
				a1 = sapphire.TOK_MINUS
				a2 = rhs
				a3 = 1
				a4 = line
				invoke ext_emit.emit_alu_ri
			end
			.x_pair:
			a0 = machine
			a1 = 0
			a2 = dst
			a3 = line
			invoke ext_emit.emit_copy
			tmp = mem64[stack + frame.op]
			if tmp == defs.INTR_MUL_WIDE_I64 then
				addr.near @a1, ext.ext_mn_imul
				goto .x_op
			elseif tmp == defs.INTR_MUL_WIDE_U64 then
				addr.near @a1, ext.ext_mn_mul
				goto .x_op
			end
			tmp = mem64[stack + frame.signed]
			if tmp == defs.TY_INT then
				a0 = machine
				addr.near @a1, _cqo
				a2 = 0
				a3 = line
				invoke ext_emit.alloc_x86
				a1 = r0
				a0 = machine
				a2 = line
				invoke ext_emit.emit_stmt
				addr.near @a1, _idiv
			else
				a0 = f
				a1 = 2
				a2 = 0
				a3 = line
				invoke immediate
				addr.near @a1, _div
			end
			.x_op:
			a0 = machine
			a2 = rhs
			a2 += x86_enc.XR_GP64 << 8
			a3 = line
			invoke ext_emit._emit_x86_1r
			a0 = machine
			a1 = dst
			a2 = 0
			tmp = mem64[stack + frame.op]
			if tmp == defs.OP_MOD then
				a2 = 2
			end
			a3 = line
			invoke ext_emit.emit_copy
			tmp = mem64[stack + frame.op]
			if tmp >=u defs.INTR_MUL_WIDE_U64 then
				a0 = machine
				a1 = rhs
				a2 = 2
				a3 = line
				invoke ext_emit.emit_copy
			end
			tmp = mem64[stack + frame.op]
			if tmp == defs.INTR_MUL_WIDE_U64 then
				goto .ok
			elseif tmp == defs.INTR_MUL_WIDE_I64 then
				goto .ok
			end
			.finish:
			a0 = machine
			a1 = mem64[stack + frame.join]
			a2 = line
			invoke ext_emit.emit_jump_priv
			a0 = machine
			a1 = mem64[stack + frame.zero]
			a2 = line
			invoke ext_emit.place_priv
			a0 = f
			a1 = dst
			a2 = 0
			a3 = line
			invoke immediate
			a0 = machine
			a1 = mem64[stack + frame.join]
			a2 = line
			invoke ext_emit.place_priv
			.ok:
			r0 = 1
			.done:
		end
		ret
	end
_smulh: byte "smulh", 0
_idiv: byte "idiv", 0
_div: byte "div", 0
_cqo: byte "cqo", 0
_sdiv: byte "sdiv", 0
_udiv: byte "udiv", 0

contract arithmetic
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
arithmetic:
	do
		let f @ abi.arg0, op @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			match op
				when defs.OP_ADD then
					op = sapphire.TOK_PLUS
				when defs.OP_SUB then
					op = sapphire.TOK_MINUS
				when defs.OP_MUL then
					op = sapphire.TOK_STAR
				when defs.OP_BITAND then
					op = sapphire.TOK_AMP
				when defs.OP_BITOR then
					op = sapphire.TOK_PIPE
				when defs.OP_BITXOR then
					op = sapphire.TOK_TILDE
				when defs.OP_SHL, defs.OP_SHR then
					if op == defs.OP_SHL then
						op = sapphire.TOK_SHL
					else
						op = sapphire.TOK_SHR
					end
					f = mem64[f + Function.machine]
					invoke ext_emit.emit_shift_reg
					r0 = 1
					goto .done
				else
					r0 = 0
					goto .done
			end
			f = mem64[f + Function.machine]
			invoke ext_emit.emit_alu_rr
			r0 = 1
			.done:
		end
		ret
	end

// An unaliased local cannot be changed by evaluating a comparison's RHS.
// Reload it afterwards if it lives on the stack, keeping both temporaries free.
contract stable_slot
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
stable_slot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, f @ abi.s0
		frame save abi.lr, abi.s0, align 16
			f = a0
			invoke symbol
			tmp = mem32[r0 + defs.Sym.kind]
			tmp -= defs.SYMK_PARAM
			if tmp >u 1 then
				goto .bad
			end
			tmp = mem32[r0 + defs.Sym.slot]
			a1 = mem64[f + Function.count]
			if tmp >=u a1 then
				goto .bad
			end
			tmp <<= 5
			a1 = mem64[f + Function.slots]
			tmp += a1
			tmp = mem32[tmp + codegen.SlotInfo.flags]
			tmp &= codegen.SLOT_FLG_ADDR | codegen.SLOT_FLG_NONSCALAR
			if tmp ~= 0 then
				.bad:
				r0 = 0
			else
				r0 = 1
			end
		end
		ret
	end

// condition(Function*, expression id, destination label, branch if true).
contract condition
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
condition:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, target @ abi.s2, sense @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], join: u64, id: u64), align 16
			f = a0
			target = a2
			sense = a3
			mem64[stack + frame.id] = a1
			invoke node
			item = r0
			line = mem32[item + defs.AstNode.line]
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_BOOL_LIT then
				other = mem64[item + defs.AstNode.val]
				if other == sense then
					a0 = mem64[f + Function.machine]
					a1 = target
					a2 = line
					invoke ext_emit.emit_jump_priv
				end
				r0 = 1
				goto .done
			end
			other = mem32[item + defs.AstNode.op]
			if tmp == defs.NK_UNARY then
				if other == defs.OP_NOT then
					sense ^= 1
					goto .left
				end
			end
			if tmp ~= defs.NK_BINARY then
				goto .truth
			end
			if other <u defs.OP_EQ then
				goto .truth
			end
			if other >u defs.OP_OR then
				goto .truth
			end
			if other >=u defs.OP_AND then
				other -= defs.OP_AND
				tmp = -1
				mem64[stack + frame.join] = tmp
				a2 = target
				if other ~= sense then
					a0 = mem64[f + Function.machine]
					a1 = line
					invoke ext_emit.new_priv
					mem64[stack + frame.join] = r0
					a2 = r0
				end
				a0 = f
				a1 = mem32[item + defs.AstNode.a]
				a3 = mem32[item + defs.AstNode.op]
				a3 -= defs.OP_AND
				invoke condition
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				a2 = target
				a3 = sense
				invoke condition
				if r0 == 0 then
					goto .done
				end
				a1 = mem64[stack + frame.join]
				if a1 >=s 0 then
					a0 = mem64[f + Function.machine]
					a2 = line
					invoke ext_emit.place_priv
				end
				goto .ok
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			invoke vector_words
			if r0 ~= 0 then
				a0 = f
				a1 = item
				a2 = target
				a3 = sense
				invoke _vector_condition
				goto .done
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			invoke node
			tmp = mem32[r0 + defs.AstNode.kind]
			if tmp == defs.NK_IDENT then
				a1 = mem32[r0 + defs.AstNode.d]
				a0 = f
				invoke home
				if r0 <u 32 then
					mem64[stack + frame.test + ext.EG_REG] = r0
					a3 = mem64[f + Function.first]
					goto .right
				end
				mem64[stack + frame.id] = r0
				a0 = f
				a1 = mem32[item + defs.AstNode.a]
				invoke node
				a1 = mem32[r0 + defs.AstNode.d]
				a0 = f
				invoke stable_slot
				if r0 ~= 0 then
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					a2 = mem64[f + Function.second]
					mem64[stack + frame.test + ext.EG_RHS_VAL] = a2
					a3 = mem64[f + Function.first]
					invoke value
					if r0 == 0 then
						goto .done
					end
					a0 = f
					a1 = mem64[stack + frame.id]
					a2 = mem64[f + Function.first]
					mem64[stack + frame.test + ext.EG_REG] = a2
					a3 = 0
					invoke transfer
					goto .compare
				end
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			a2 = mem64[f + Function.first]
			mem64[stack + frame.test + ext.EG_REG] = a2
			a3 = mem64[f + Function.second]
			invoke value
			if r0 == 0 then
				goto .done
			end
			a3 = -1
			.right:
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			a2 = mem64[f + Function.second]
			mem64[stack + frame.test + ext.EG_RHS_VAL] = a2
			invoke value
			.compare:
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			tmp = mem32[item + defs.AstNode.op]
			tmp -= defs.OP_EQ
			tmp += ext.GK_CMP_EQ
			other = mem32[r0 + defs.TypeDesc.kind]
			if other == defs.TY_FLOAT then
				a2 = mem64[stack + frame.test + ext.EG_REG]
				a3 = mem64[stack + frame.test + ext.EG_RHS_VAL]
				a4 = ext.FPOP_F32_CMP_EQ
				other = mem32[r0 + defs.TypeDesc.size]
				if other == 8 then
					a4 = ext.FPOP_F64_CMP_EQ
				end
				if tmp == ext.GK_CMP_NE then
					sense ^= 1
				elseif tmp >=u ext.GK_CMP_ULT then
					if tmp >=u ext.GK_CMP_UGT then
						other = a2
						a2 = a3
						a3 = other
						tmp -= 2
					end
					tmp -= ext.GK_CMP_ULT
					tmp += 1
					a4 += tmp
				end
				a0 = mem64[f + Function.machine]
				a1 = mem64[f + Function.first]
				mem64[stack + frame.test + ext.EG_REG] = a1
				a5 = line
				invoke ext_emit.emit_fpop
				tmp = ext.GK_NZ
				mem64[stack + frame.test + ext.EG_KIND] = tmp
				goto .branch
			elseif other == defs.TY_INT then
				if tmp >=u ext.GK_CMP_ULT then
					tmp += 4
				end
			end
			mem64[stack + frame.test + ext.EG_KIND] = tmp
			tmp = 1
			mem64[stack + frame.test + ext.EG_RHS_REG] = tmp
			goto .branch
			.left:
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			a2 = target
			a3 = sense
			invoke condition
			goto .done
			.truth:
			a0 = f
			a1 = mem64[stack + frame.id]
			a2 = mem64[f + Function.first]
			a3 = mem64[f + Function.second]
			mem64[stack + frame.test + ext.EG_REG] = a2
			invoke value
			if r0 == 0 then
				goto .done
			end
			tmp = ext.GK_NZ
			mem64[stack + frame.test + ext.EG_KIND] = tmp
			.branch:
			if sense == 0 then
				a0 = mem64[f + Function.machine]
				addr_stack @a1, frame.test
				a2 = target
				a3 = line
				invoke ext_emit.emit_false_branch
			else
				a0 = target
				a1 = line
				a2 = mem64[f + Function.machine]
				a2 = mem64[a2 + ext.EC_FILE]
				invoke expr.make_priv_sym
				a2 = r0
				a0 = mem64[f + Function.machine]
				addr_stack @a1, frame.test
				a3 = line
				invoke ext_emit.emit_true_branch
			end
			.ok:
			r0 = 1
			.done:
		end
		ret
	end

// The named branch operand owns its strings: Hydro pages are released before layout.
contract function_name
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
function_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, sym @ abi.s1, name @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			f = a0
			sym = a1
			a0 = mem64[sym + defs.Sym.name_ptr]
			a1 = mem64[sym + defs.Sym.name_len]
			invoke sys.strndup
			tmp = mem32[sym + defs.Sym.kind]
			if tmp == defs.SYMK_METHOD then
				name = r0
				a0 = f
				a1 = mem32[sym + defs.Sym.slot]
				invoke symbol
				a1 = mem64[r0 + defs.Sym.name_len]
				a0 = mem64[r0 + defs.Sym.name_ptr]
				invoke sys.strndup
				a0 := r0
				a1 = name
				a2 = 1
				invoke direct_lower.layout_name
			end
		end
		ret
	end

contract _target
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, sym @ abi.s2, module_name @ abi.s3, name @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			item = a1
			module_name = 0
			a1 = mem32[item + defs.AstNode.d]
			if a1 == 0 then
				goto .bad
			end
			invoke symbol
			sym = r0
			tmp = mem32[sym + defs.Sym.kind]
			if tmp == defs.SYMK_CONST then
				tmp = mem32[sym + defs.Sym.slot]
				if tmp == 0 then
					goto .leaf
				end
				goto .qualified
			elseif tmp == defs.SYMK_IMPORT_FUNC then
			.qualified:
				a0 = f
				a1 = mem32[sym + defs.Sym.slot]
				invoke symbol
				a1 = mem64[r0 + defs.Sym.name_len]
				a0 = mem64[r0 + defs.Sym.name_ptr]
				invoke sys.strndup
				module_name = r0
			elseif tmp == defs.SYMK_METHOD then
				a0 = f
				a1 = mem32[sym + defs.Sym.slot]
				invoke symbol
				name = r0
				a1 = mem32[name + defs.Sym.slot]
				if a1 ~= 0 then
					a0 = f
					invoke symbol
					a1 = mem64[r0 + defs.Sym.name_len]
					a0 = mem64[r0 + defs.Sym.name_ptr]
					invoke sys.strndup
					module_name = r0
				end
				a0 = f
				a1 = sym
				invoke function_name
				goto .named
			elseif tmp ~= defs.SYMK_FUNC then
				goto .bad
			end
		.leaf:
			a0 = mem64[sym + defs.Sym.name_ptr]
			a1 = mem64[sym + defs.Sym.name_len]
			invoke sys.strndup
			.named:
			name = r0
			a0 = sapphire.EXPR_SYM
			if module_name ~= 0 then
				a0 = sapphire.EXPR_QUAL
			end
			a1 = mem32[item + defs.AstNode.line]
			a2 = mem64[f + Function.machine]
			a2 = mem64[a2 + ext.EC_FILE]
			invoke expr.make_node
			mem64[r0 + sapphire.EX_A] = module_name
			mem64[r0 + sapphire.EX_B] = name
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract _string
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_string:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, data @ abi.s2, index @ abi.s3, length @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64), align 16
			f = a0
			item = a1
			a0 = mem64[item + defs.AstNode.len]
			a0 += 1
			invoke sys.alloc
			data = r0
			index = 0
			length = 0
			.next:
			a1 = mem64[item + defs.AstNode.len]
			if index <u a1 then
				a0 = mem64[item + defs.AstNode.ptr]
				tmp = mem8[a0 + index]
				index += 1
				if tmp == 92 then
					tmp = mem64[f + Function.hydro]
					if_arch aarch64
						str x28, [sp, frame.saved]
						mov x28, @tmp // advise:ignore pin-clobber
					elseif_arch x86
						mov [rsp + frame.saved], r15
						mov r15, @tmp // advise:ignore pin-clobber
					end
					a2 = index
					a3 = mem32[item + defs.AstNode.line]
					invoke hlex.parse_escape
					if_arch aarch64
						ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
					elseif_arch x86
						mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
					end
					if r0 <s 0 then
						r0 = 0
						goto .done
					end
					tmp = r0
					index = r1
				end
				mem8[data + length] = tmp:32
				length += 1
				goto .next
			end
			tmp = 0
			mem8[data + length] = tmp:32
			length += 1
			a0 = mem64[f + Function.context]
			a1 = data
			a2 = length
			invoke direct_lower.intern_str_lit
			if r0 == 0 then
				goto .done
			end
			data = r0
			a0 = sapphire.EXPR_SYM
			a1 = mem32[item + defs.AstNode.line]
			a2 = mem64[f + Function.machine]
			a2 = mem64[a2 + ext.EC_FILE]
			invoke expr.make_node
			mem64[r0 + sapphire.EX_B] = data
			.done:
		end
		ret
	end

contract symbol_address
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
symbol_address:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let machine @ abi.s0, target @ abi.s1, dst @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			machine = mem64[a0 + Function.machine]
			target = a1
			dst = a2
			line = a3
			if target == 0 then
				r0 = 0
				goto .done
			end
			a0 = machine
			a2 = 2
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_adrp
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = target
				a2 = line
				invoke ext_emit.aop_imm
				a0 = machine
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
				// Match portable `addr`: relocate the low 12 bits in objects, mask in flat images.
				tmp = mem64[state + sapphire.ST_OUT_FMT]
				if tmp == sapphire.FMT_OBJECT then
					a0 = sapphire.EXPR_RELOC
					a1 = line
					a2 = mem64[machine + ext.EC_FILE]
					invoke expr.make_node
					tmp = mem32[target + sapphire.EX_KIND]
					if tmp == sapphire.EXPR_RELOC then
						tmp = sapphire.RELOC_OP_GOT_LO12
						mem32[r0 + sapphire.EX_OP] = tmp:32
						target = mem64[target + sapphire.EX_A]
						mem64[r0 + sapphire.EX_A] = target
						target = r0
						a0 = machine
						addr.near @a1, ext.ext_mn_ldr
						a2 = 2
						a3 = line
						invoke ext_emit.alloc_a64
						insn = r0
						a0 = insn
						a0 += a64_enc.AI_OPS
						a1 = a64_enc.RCLS_X
						a2 = dst
						a3 = line
						invoke ext_emit.aop_reg
						a0 = insn
						a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
						tmp = a64_enc.AOP_MEM
						mem16[a0 + a64_enc.AO_KIND] = tmp:32
						mem64[a0 + a64_enc.AO_LINE] = line
						mem64[a0 + a64_enc.AO_B] = dst
						mem64[a0 + a64_enc.AO_E] = target
						goto .emit_address
					end
					tmp = sapphire.RELOC_OP_LO12
				else
					a0 = 0xfff
					a1 = 0
					a2 = line
					a3 = mem64[machine + ext.EC_FILE]
					invoke expr.make_int
					insn = r0
					a0 = sapphire.EXPR_BINARY
					a1 = line
					a2 = mem64[machine + ext.EC_FILE]
					invoke expr.make_node
					mem64[r0 + sapphire.EX_B] = insn
					tmp = sapphire.TOK_AMP
				end
				mem32[r0 + sapphire.EX_OP] = tmp:32
				mem64[r0 + sapphire.EX_A] = target
				a3 = r0
				a0 = machine
				a1 = sapphire.TOK_PLUS
				a2 = dst
				a4 = line
				invoke ext_emit.emit_alu_re
				goto .ok
			else
				addr.near @a1, ext.ext_mn_lea
				tmp = mem32[target + sapphire.EX_KIND]
				if tmp == sapphire.EXPR_RELOC then
					addr.near @a1, ext.ext_mn_mov
				end
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = dst
				a3 = line
				invoke ext_emit.xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				tmp = x86_enc.XOP_MEM
				mem8[a0 + x86_enc.XO_KIND] = tmp:32
				mem64[a0 + x86_enc.XO_LINE] = line
				tmp = -1
				mem8[a0 + x86_enc.XO_RCLS] = tmp:32
				tmp = x86_enc.XAM_REL
				mem8[a0 + x86_enc.XO_RNUM] = tmp:32
				tmp = 1
				mem8[a0 + x86_enc.XO_SCALE] = tmp:32
				mem64[a0 + x86_enc.XO_DISP] = target
			end
			.emit_address:
			a0 = machine
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
			.ok:
			r0 = 1
			.done:
		end
		ret
	end

contract _invoke
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_invoke:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, target @ abi.s1, line @ abi.s2, insn @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			f = a0
			target = a1
			line = a2
			a0 = mem64[f + Function.machine]
			a2 = 1
			a3 = line
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_bl
				if target == 0 then
					addr.near @a1, ext.ext_mn_blr
				end
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				if target == 0 then
					a1 = a64_enc.RCLS_X
					a2 = mem64[f + Function.first]
					a3 = line
					invoke ext_emit.aop_reg
				else
					a1 = target
					a2 = line
					invoke ext_emit.aop_imm
				end
			else
				addr.near @a1, ext.ext_mn_call
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				if target == 0 then
					a1 = x86_enc.XR_GP64
					a2 = mem64[f + Function.first]
					a3 = line
					invoke ext_emit.xop_reg
				else
					a1 = target
					a2 = line
					invoke ext_emit.xop_imm
				end
			end
			a0 = mem64[f + Function.machine]
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

contract _barrier
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_barrier:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let machine @ abi.s0, kind @ abi.s1, line @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			machine = a0
			kind = a1
			line = a2
			a3 = line
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_dmb
				if kind == defs.INTR_FENCE_IO then
					addr.near @a1, ext.ext_mn_dsb
				end
				a2 = 1
				invoke ext_emit.alloc_a64
				a1 = r0
				a2 = a1
				a2 += a64_enc.AI_OPS
				tmp = a64_enc.AOP_BARRIER
				mem16[a2 + a64_enc.AO_KIND] = tmp:32
				mem64[a2 + a64_enc.AO_LINE] = line
				if kind == defs.INTR_FENCE_R then
					addr.near @tmp, ext.ext_s_ishld
				elseif kind == defs.INTR_FENCE_W then
					addr.near @tmp, ext.ext_s_ishst
				elseif kind == defs.INTR_FENCE_RW then
					addr.near @tmp, ext.ext_s_ish
				else
					addr.near @tmp, ext.ext_s_sy
				end
				mem64[a2 + a64_enc.AO_B] = tmp
			else
				if kind == defs.INTR_FENCE_R then
					addr.near @a1, ext.ext_mn_lfence
				elseif kind == defs.INTR_FENCE_W then
					addr.near @a1, ext.ext_mn_sfence
				else
					addr.near @a1, ext.ext_mn_mfence
				end
				a2 = 0
				invoke ext_emit.alloc_x86
				a1 = r0
			end
			a0 = machine
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

// Keep the exclusive sequence free of stack accesses. x11..x13 are
// volatile on every A64 profile and outside the promotable argument set.
contract _exclusive
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_exclusive:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let machine @ abi.s0, access @ abi.s1, dst @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], retry: u64, finish: u64, cas: u64, cls: u64), align 16
			machine = a0
			access = a1
			dst = a2
			mem64[stack + frame.cas] = a3
			line = mem64[access + ext.EMA_LINE]
			tmp = mem64[access + ext.EMA_WIDTH]
			a1 = a64_enc.RCLS_X
			if tmp == 4 then
				a1 = a64_enc.RCLS_W
			end
			mem64[stack + frame.cls] = a1
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.retry] = r0
			a1 = r0
			a0 = machine
			a2 = line
			invoke ext_emit.place_priv
			a0 = machine
			addr.near @a1, _ldaxr
			a2 = 2
			a3 = line
			invoke ext_emit.alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = mem64[stack + frame.cls]
			a2 = dst
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = access
			invoke ext_emit.aop_mem
			a0 = machine
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
			tmp = mem64[stack + frame.cas]
			if tmp ~= 0 then
				a0 = machine
				a1 = line
				invoke ext_emit.new_priv
				mem64[stack + frame.finish] = r0
				a2 = r0
				a0 = machine
				addr_stack @a1, frame.test
				tmp = ext.GK_CMP_EQ
				mem64[a1 + ext.EG_KIND] = tmp
				mem64[a1 + ext.EG_REG] = dst
				tmp = 1
				mem64[a1 + ext.EG_RHS_REG] = tmp
				tmp = 12
				mem64[a1 + ext.EG_RHS_VAL] = tmp
				a3 = line
				invoke ext_emit.emit_false_branch
			else
				a0 = machine
				addr.near @a1, ext.ext_mn_add
				tmp = mem64[stack + frame.cls]
				tmp <<= 8
				a2 = tmp
				a2 += 12
				a3 = tmp
				a3 += dst
				a4 = mem64[access + ext.EMA_REG]
				a4 += tmp
				a5 = line
				invoke ext_emit._emit_a64_3r
			end
			a0 = machine
			addr.near @a1, _stlxr
			a2 = 3
			a3 = line
			invoke ext_emit.alloc_a64
			insn = r0
			a0 = insn
			a0 += a64_enc.AI_OPS
			a1 = a64_enc.RCLS_W
			a2 = 13
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
			a1 = mem64[stack + frame.cls]
			a2 = 12
			tmp = mem64[stack + frame.cas]
			if tmp ~= 0 then
				a2 = mem64[access + ext.EMA_REG]
			end
			a3 = line
			invoke ext_emit.aop_reg
			a0 = insn
			a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
			a1 = access
			invoke ext_emit.aop_mem
			a0 = machine
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
			a0 = machine
			addr_stack @a1, frame.test
			tmp = ext.GK_Z
			mem64[a1 + ext.EG_KIND] = tmp
			tmp = 13
			mem64[a1 + ext.EG_REG] = tmp
			a2 = mem64[stack + frame.retry]
			a3 = line
			invoke ext_emit.emit_false_branch
			tmp = mem64[stack + frame.cas]
			if tmp ~= 0 then
				a0 = machine
				a1 = mem64[stack + frame.finish]
				a2 = line
				invoke ext_emit.place_priv
				a0 = machine
				addr.near @a1, _clrex
				a2 = 0
				a3 = line
				invoke ext_emit.alloc_a64
				a1 = r0
				a0 = machine
				a2 = line
				invoke ext_emit.emit_stmt
			end
		end
		ret
	end
_ldaxr: byte "ldaxr", 0
_stlxr: byte "stlxr", 0
_clrex: byte "clrex", 0
_cmpxchg: byte "cmpxchg", 0
_xadd: byte "xadd", 0

contract _atomic
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_atomic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, spare @ abi.s3, base @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(access: u64[8], cas: u64, insn: u64), align 16
			f = a0
			item = a1
			dst = a2
			spare = a3
			base = mem64[f + Function.top]
			tmp = base
			tmp += 24
			other = mem64[f + Function.limit]
			if tmp >u other then
				goto .bad
			end
			mem64[f + Function.top] = tmp
			addr_stack @a0, frame.access
			tmp = mem64[f + Function.machine]
			mem64[a0 + ext.EMA_CTX] = tmp
			tmp = mem32[item + defs.AstNode.line]
			mem64[a0 + ext.EMA_LINE] = tmp
			mem64[a0 + ext.EMA_REG] = spare
			tmp = mem32[item + defs.AstNode.op]
			other = 0
			if tmp <=u defs.INTR_ATOMIC_CAS_U64 then
				other = 1
			end
			mem64[stack + frame.cas] = other
			tmp &= 1
			other = 4
			other <<= tmp
			mem64[a0 + ext.EMA_WIDTH] = other
			tmp = 0
			mem64[a0 + ext.EMA_OFF_EXPR] = tmp
			tmp = -1
			mem64[a0 + ext.EMA_IDX_REG] = tmp
			tmp = 1
			mem64[a0 + ext.EMA_SCALE_SIGN] = tmp
			a0 = f
			a1 = base
			a1 += STACK_HOME
			a2 = dst
			a3 = 1
			invoke transfer
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			invoke node
			item = mem32[r0 + defs.AstNode.next]
			tmp = mem64[stack + frame.cas]
			if tmp ~= 0 then
				a0 = f
				a1 = item
				a2 = dst
				a3 = spare
				invoke value
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = base
				a1 += STACK_HOME + 8
				a2 = dst
				a3 = 1
				invoke transfer
				a0 = f
				a1 = item
				invoke node
				item = mem32[r0 + defs.AstNode.next]
			end
			a0 = f
			a1 = item
			a2 = spare
			a3 = dst
			invoke value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME
			a2 = dst
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				a2 = 11
			end
			mem64[stack + frame.access + ext.EMA_BASE] = a2
			a3 = 0
			invoke transfer
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				tmp = mem64[stack + frame.cas]
				if tmp ~= 0 then
					a0 = f
					a1 = base
					a1 += STACK_HOME + 8
					a2 = 12
					a3 = 0
					invoke transfer
				end
				a0 = mem64[f + Function.machine]
				addr_stack @a1, frame.access
				a2 = dst
				a3 = mem64[stack + frame.cas]
				invoke _exclusive
				goto .ok
			end
			tmp = mem64[stack + frame.cas]
			if tmp ~= 0 then
				a0 = f
				a1 = base
				a1 += STACK_HOME + 8
				a2 = 0
				a3 = 0
				invoke transfer
				addr.near @a1, _cmpxchg
			else
				addr.near @a1, _xadd
			end
			item = mem64[stack + frame.access + ext.EMA_LINE]
			a0 = mem64[f + Function.machine]
			a2 = 2
			a3 = item
			invoke ext_emit.alloc_x86
			mem64[stack + frame.insn] = r0
			tmp = 1
			mem8[r0 + x86_enc.XI_LOCK] = tmp:32
			a0 := r0
			a0 += x86_enc.XI_OPS
			addr_stack @a1, frame.access
			invoke ext_emit.xop_mem
			a0 = mem64[stack + frame.insn]
			a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
			a1 = x86_enc.XR_GP64
			tmp = mem64[stack + frame.access + ext.EMA_WIDTH]
			if tmp == 4 then
				a1 = x86_enc.XR_GP32
			end
			a2 = spare
			a3 = item
			invoke ext_emit.xop_reg
			a0 = mem64[f + Function.machine]
			a1 = mem64[stack + frame.insn]
			a2 = item
			invoke ext_emit.emit_stmt
			a0 = mem64[f + Function.machine]
			a1 = dst
			a2 = spare
			tmp = mem64[stack + frame.cas]
			if tmp ~= 0 then
				a2 = 0
			end
			a3 = item
			invoke ext_emit.emit_copy
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
			mem64[f + Function.top] = base
		end
		ret
	end

_select_x86: byte "cmovne", 0
_select_a64: byte "csel", 0

contract _select
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_select:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, spare @ abi.s3, base @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arg: u64, machine: u64, line: u64, insn: u64), align 16
			f = a0
			item = a1
			dst = a2
			spare = a3
			base = mem64[f + Function.top]
			tmp = base
			tmp += 16
			other = mem64[f + Function.limit]
			if tmp >u other then
				goto .bad
			end
			mem64[f + Function.top] = tmp
			other = mem64[f + Function.machine]
			mem64[stack + frame.machine] = other
			other = mem32[item + defs.AstNode.line]
			mem64[stack + frame.line] = other
			other = mem32[item + defs.AstNode.b]
			mem64[stack + frame.arg] = other
			a0 = f
			a1 = mem64[stack + frame.arg]
			a2 = dst
			a3 = spare
			invoke value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME
			a2 = dst
			a3 = 1
			invoke transfer
			a0 = f
			a1 = mem64[stack + frame.arg]
			invoke node
			tmp = mem32[r0 + defs.AstNode.next]
			mem64[stack + frame.arg] = tmp
			a0 = f
			a1 = tmp
			a2 = dst
			a3 = spare
			invoke value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME + 8
			a2 = dst
			a3 = 1
			invoke transfer
			a0 = f
			a1 = mem64[stack + frame.arg]
			invoke node
			a1 = mem32[r0 + defs.AstNode.next]
			a0 = f
			a2 = dst
			a3 = spare
			invoke value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME
			a2 = spare
			a3 = 0
			invoke transfer
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				a0 = mem64[stack + frame.machine]
				addr.near @a1, ext.ext_mn_cmp
				a2 = a64_enc.RCLS_X << 8
				a2 |= spare
				a3 = (a64_enc.RCLS_X << 8) | 31
				a4 = mem64[stack + frame.line]
				invoke ext_emit._emit_a64_2r
			else
				a0 = mem64[stack + frame.machine]
				addr.near @a1, ext.ext_mn_cmp
				a2 = x86_enc.XR_GP64 << 8
				a2 |= spare
				a3 = 0
				a4 = mem64[stack + frame.line]
				invoke ext_emit._emit_x86_r_imm
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME + 8
			a2 = spare
			a3 = 0
			invoke transfer
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				a0 = mem64[stack + frame.machine]
				addr.near @a1, _select_a64
				a2 = 4
				a3 = mem64[stack + frame.line]
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = spare
				a3 = mem64[stack + frame.line]
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + (2 * a64_enc.AO_SIZE)
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + (3 * a64_enc.AO_SIZE)
				tmp = ext.EXT_A64_AOP_COND
				mem16[a0 + a64_enc.AO_KIND] = tmp:32
				tmp = 1
				mem16[a0 + a64_enc.AO_A] = tmp:32
				tmp = mem64[stack + frame.line]
				mem64[a0 + a64_enc.AO_LINE] = tmp
			else
				a0 = mem64[stack + frame.machine]
				addr.near @a1, _select_x86
				a2 = x86_enc.XR_GP64 << 8
				a2 |= dst
				a3 = x86_enc.XR_GP64 << 8
				a3 |= spare
				a4 = mem64[stack + frame.line]
				invoke ext_emit._emit_x86_2r
				goto .ok
			end
			a0 = mem64[stack + frame.machine]
			a1 = mem64[stack + frame.insn]
			a2 = mem64[stack + frame.line]
			invoke ext_emit.emit_stmt
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
			mem64[f + Function.top] = base
		end
		ret
	end

contract _intrinsic
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_intrinsic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, other @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			item = a1
			dst = a2
			kind = mem32[item + defs.AstNode.op]
			if kind >=u defs.INTR_FENCE_R then
				if kind <=u defs.INTR_FENCE_IO then
					a0 = mem64[f + Function.machine]
					a1 = kind
					a2 = mem32[item + defs.AstNode.line]
					invoke _barrier
					goto .ok
				end
			end
			other = mem64[f + Function.second]
			if other == dst then
				other = mem64[f + Function.first]
			end
			if kind == defs.INTR_MOVEMASK then
				a0 = f
				a1 = item
				a2 = dst
				a3 = other
				invoke _movemask
				goto .done
			end
			a1 = mem32[item + defs.AstNode.b]
			if a1 == 0 then
				goto .bad
			end
			// RHS-first fast path for mul_wide/divmod(ident, complex_arg1): avoids .preserve spill of arg0.
			if kind >=u defs.INTR_MUL_WIDE_U64 then
				if kind <=u defs.INTR_DIVMOD_I64 then
					a0 = f
					invoke node
					tmp = mem32[r0 + defs.AstNode.kind]
					if tmp == defs.NK_IDENT then
						a1 = mem32[r0 + defs.AstNode.d]
						a0 = f
						invoke home
						if r0 ~= dst then
							if r0 ~= other then
								a0 = f
								a1 = mem32[item + defs.AstNode.b]
								invoke node
								a1 = mem32[r0 + defs.AstNode.next]
								a0 = f
								invoke expr_has_call
								if r0 == 0 then
									a0 = f
									a1 = mem32[item + defs.AstNode.b]
									invoke node
									a1 = mem32[r0 + defs.AstNode.next]
									a0 = f
									a2 = other
									a3 = dst
									invoke value
									if r0 == 0 then
										goto .done
									end
									a0 = f
									a1 = mem32[item + defs.AstNode.b]
									a2 = dst
									a3 = -1
									invoke value
									if r0 == 0 then
										goto .done
									end
									a0 = f
									a1 = item
									a2 = dst
									a3 = other
									invoke divide
									goto .done
								end
							end
						end
					end
				end
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			a2 = dst
			a3 = other
			invoke value
			if r0 == 0 then
				goto .done
			end
			if kind <=u defs.INTR_POPCNT64 then
				a0 = mem64[f + Function.machine]
				a1 = dst
				a2 = dst
				a3 = kind
				a4 = mem32[item + defs.AstNode.line]
				invoke ext_emit.emit_bitop
			elseif kind <=u defs.INTR_ATOMIC_STORE_REL_U64 then
				if kind >=u defs.INTR_ATOMIC_STORE_REL_U32 then
					goto .second
				elseif kind <=u defs.INTR_MMIO_WRITE64 then
					if kind >=u defs.INTR_MMIO_WRITE8 then
						.second:
						a0 = f
						a1 = mem32[item + defs.AstNode.b]
						invoke node
						a1 = mem32[r0 + defs.AstNode.next]
						a0 = f
						a2 = other
						a3 = -1
						invoke value
						if r0 == 0 then
							goto .done
						end
					end
				end
				a0 = f
				a1 = dst
				a2 = dst
				a4 = 2
				if kind >=u defs.INTR_ATOMIC_LOAD_ACQ_U32 then
					tmp = kind
					tmp -= defs.INTR_ATOMIC_LOAD_ACQ_U32
					tmp &= 1
					a3 = 4
					a3 <<= tmp
					a4 = 4
					if kind >=u defs.INTR_ATOMIC_STORE_REL_U32 then
						a4 += 1
						a2 = other
					end
				else
					tmp = kind
					tmp -= defs.INTR_MMIO_READ8
					tmp &= 3
					a3 = 1
					a3 <<= tmp
					if kind >=u defs.INTR_MMIO_WRITE8 then
						a4 += 1
						a2 = other
					end
				end
				invoke word_access
			elseif kind <=u defs.INTR_ATOMIC_FETCH_ADD_U64 then
				a0 = f
				a1 = item
				a2 = dst
				a3 = other
				invoke _atomic
				goto .done
			elseif kind >=u defs.INTR_MUL_WIDE_U64 then
				if kind <=u defs.INTR_DIVMOD_I64 then
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke node
					a1 = mem32[r0 + defs.AstNode.next]
					a0 = f
					a2 = other
					a3 = -1
					invoke value
					if r0 == 0 then
						goto .done
					end
					a0 = f
					a1 = item
					a2 = dst
					a3 = other
					invoke divide
					goto .done
				end
				if kind == defs.INTR_CLEAR_LOWEST_BIT32 then
					goto .clear
				elseif kind ~= defs.INTR_CLEAR_LOWEST_BIT64 then
					goto .bad
				end
				.clear:
				a0 = mem64[f + Function.machine]
				a1 = other
				a2 = dst
				a3 = mem32[item + defs.AstNode.line]
				invoke ext_emit.emit_copy
				a0 = mem64[f + Function.machine]
				a1 = sapphire.TOK_MINUS
				a2 = other
				a3 = 1
				a4 = mem32[item + defs.AstNode.line]
				invoke ext_emit.emit_alu_ri
				a0 = mem64[f + Function.machine]
				a1 = sapphire.TOK_AMP
				a2 = dst
				a3 = other
				a4 = mem32[item + defs.AstNode.line]
				invoke ext_emit.emit_alu_rr
			elseif kind >=u defs.INTR_ROL32 then
				if kind >u defs.INTR_ROR64 then
					goto .bad
				end
				a0 = mem64[item + defs.AstNode.val]
				if a0 == 0 then
					goto .ok
				end
				a1 = 0
				a2 = mem32[item + defs.AstNode.line]
				a3 = mem64[f + Function.machine]
				a3 = mem64[a3 + ext.EC_FILE]
				invoke expr.make_int
				a4 = r0
				a0 = mem64[f + Function.machine]
				a1 = dst
				a2 = dst
				match kind
					when defs.INTR_ROL32 then
						a3 = ext.BOP_ROL32
					when defs.INTR_ROL64 then
						a3 = ext.BOP_ROL64
					when defs.INTR_ROR32 then
						a3 = ext.BOP_ROR32
					else
						a3 = ext.BOP_ROR64
				end
				a5 = mem32[item + defs.AstNode.line]
				invoke ext_emit.emit_rot
			else
				goto .bad
			end
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

// Planning and emission expand the same zero-argument leaf. Any call
// (including a recursive edge) disqualifies the callee before traversal.
contract inline_result
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
inline_result:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1, f @ abi.s0
		frame save abi.lr, abi.s0, align 16
			f = a0
			tmp = mem32[a1 + defs.AstNode.b]
			if tmp ~= 0 then
				goto .ordinary
			end
			a1 = mem32[a1 + defs.AstNode.d]
			if a1 == 0 then
				goto .ordinary
			end
			invoke symbol
			tmp = mem32[r0 + defs.Sym.flags]
			tmp &= defs.SFLG_INLINE
			if tmp == 0 then
				goto .ordinary
			end
			a1 = mem32[r0 + defs.Sym.node_id]
			if a1 == 0 then
				goto .ordinary
			end
			a0 = f
			invoke node
			tmp = mem32[r0 + defs.AstNode.kind]
			if tmp ~= defs.NK_FUNC_DECL then
				goto .ordinary
			end
			tmp = mem32[r0 + defs.AstNode.flags]
			tmp &= defs.NFLG_HAS_CALLS
			other = mem32[r0 + defs.AstNode.a]
			tmp |= other
			a1 = mem32[r0 + defs.AstNode.c]
			if tmp ~= 0 then
				goto .ordinary
			end
			if a1 == 0 then
				goto .ordinary
			end
			a0 = f
			invoke node
			a1 = mem32[r0 + defs.AstNode.a]
			if a1 == 0 then
				goto .ordinary
			end
			a0 = f
			invoke node
			tmp = mem32[r0 + defs.AstNode.kind]
			if tmp ~= defs.NK_RETURN then
				goto .ordinary
			end
			tmp = mem32[r0 + defs.AstNode.next]
			other = mem32[r0 + defs.AstNode.b]
			tmp |= other
			if tmp ~= 0 then
				goto .ordinary
			end
			r0 = mem32[r0 + defs.AstNode.a]
			goto .done
			.ordinary:
			r0 = 0
			.done:
		end
		ret
	end

// Stage arguments left-to-right so nested invocations cannot overwrite them.
// Supply the same ABI evidence as an exported callback annotation, without text.
contract _callback_contract
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_callback_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let roles @ abi.s0, call_node @ abi.s1, words @ abi.s2, ct @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(function_ptr: ptr), align 16
			mem64[stack + frame.function_ptr] = a0
			call_node = a1
			t0 = mem32[call_node + defs.AstNode.flags]
			movi @t1, defs.NFLG_INDIRECT_CALL
			t0 &= t1
			if t0 == 0 then
				goto .done
			end
			roles = mem64[a0 + Function.roles]
			words = a2
			t0 = mem64[a0 + Function.arguments]
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				t1 = mem32[call_node + defs.AstNode.flags]
				t1 &= defs.NFLG_NATIVE_SEVEN
				if t1 ~= 0 then
					t0 = defs.FN_PARAMS
				end
			end
			if words >u t0 then
				words = t0
			end
			a1 = mem32[call_node + defs.AstNode.a]
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = mem64[stack + frame.function_ptr]
			invoke representation
			call_node = r0
			t0 = mem32[call_node + defs.TypeDesc.kind]
			if t0 ~= defs.TY_FN then
				goto .done
			end
			a0 = sapphire.CT_SIZE
			invoke sys.alloc
			ct = r0
			t0 = 0
			t1 = 0
			while t0 <u sapphire.CT_SIZE do
				mem64[ct + t0] = t1
				t0 += 8
			end
			addr.near @t0, _callback_name
			mem64[ct + sapphire.CT_NAME] = t0
			t0 = sapphire.CT_FLG_CALLBACK | sapphire.CT_FLG_HAS_SNET | sapphire.CT_FLG_CLOB_FLAGS
			mem64[ct + sapphire.CT_FLAGS] = t0
			a0 = ct
			a1 = mem32[call_node + defs.TypeDesc.count]
			invoke direct_lower.c_stack_args
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_VOLATILE_GP]
			mem64[ct + sapphire.CT_CLOB_MASK] = t0
			t0 = mem64[r0 + sapphire.AP_VOLATILE_VEC]
			t1 = mem64[r0 + sapphire.AP_ARCH]
			if t1 == sapphire.ARCH_X86 then
				t1 = mem64[r0 + sapphire.AP_WORD]
				if t1 == 4 then
					movi @t1, 0x000000FF00000000
				else
					movi @t1, 0x0000FFFF00000000
				end
				t0 |= t1
			end
			mem64[ct + sapphire.CT_CLOB_VEC] = t0
			a1 = 0
			while words ~= 0 do
				words -= 1
				t0 = mem8[roles + words]
				t1 = 1
				t1 <<= t0
				a1 |= t1
			end
			mem64[ct + sapphire.CT_IN_MASK] = a1
			t0 = mem32[call_node + defs.TypeDesc.elem]
			if t0 ~= defs.TY_ID_VOID then
				t0 = mem8[roles + sapphire.AR_RETURNS]
				a1 = 1
				a1 <<= t0
				t0 = mem64[call_node + defs.TypeDesc.name_ptr]
				t0 = mem32[t0 + defs.FN_RET2]
				if t0 ~= 0 then
					t0 = mem8[roles + sapphire.AR_RETURNS + 1]
					t1 = 1
					t1 <<= t0
					a1 |= t1
				end
				mem64[ct + sapphire.CT_OUT_MASK] = a1
			end
			invoke core.cur_stmt_count
			a0 := r0
			a0 -= 1
			invoke core.cur_stmt_ptr
			mem64[r0 + sapphire.SN_ARG3] = ct
			t0 = mem64[r0 + sapphire.SN_FLAGS]
			t0 |= sapphire.SNF_TYPED_CALL
			mem64[r0 + sapphire.SN_FLAGS] = t0
			.done:
		end
		ret
	end
_callback_name: byte "Hydro callback", 0

contract _call
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, cur @ abi.s3, base @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(receiver: u64, target: u64, stage: u64, vector_slot: u64, arg: u64, written_mask: u64, cur_mask: u64), align 16
			f = a0
			item = a1
			dst = a2
			base = mem64[f + Function.top]
			cur = mem32[item + defs.AstNode.b]
			tmp = mem32[item + defs.AstNode.op]
			if tmp ~= 0 then
				invoke _intrinsic
				goto .done
			end
			if tmp == defs.INTR_NONE then
				tmp = mem64[item + defs.AstNode.val]
				if tmp == defs.INTR_SELECT then
					a0 = f
					a1 = item
					a2 = dst
					a3 = mem64[f + Function.first]
					if a3 == dst then
						a3 = mem64[f + Function.second]
					end
					invoke _select
					goto .done
				end
			end
			tmp = mem64[f + Function.calls]
			if tmp == 0 then
				goto .bad
			end
			tmp = mem32[item + defs.AstNode.kind]
			other = 0
			if tmp == defs.NK_METHOD_CALL then
				other = 1
				cur = mem32[item + defs.AstNode.a]
			end
			mem64[stack + frame.receiver] = other
			mem64[stack + frame.vector_slot] = base
			// Fast path: direct call with call-free, collision-free register arguments -> load directly into arg regs.
			a0 = f
			a1 = item
			invoke _target
			mem64[stack + frame.target] = r0
			if r0 ~= 0 then
				tmp = 0
				mem64[stack + frame.stage] = tmp
				mem64[stack + frame.written_mask] = tmp
				tmp = mem64[stack + frame.receiver]
				mem64[stack + frame.arg] = tmp
				while cur ~= 0 do
					a0 = f
					a1 = cur
					invoke vector_words
					if r0 >u 2 then
						goto .stage_fallback
					end
					a0 = f
					a1 = cur
					invoke is_span
					other = r0
					other += 1
					tmp = mem64[stack + frame.stage]
					a2 = tmp
					a2 += other
					a3 = mem64[f + Function.arguments]
					if a2 >u a3 then
						goto .stage_fallback
					end
					a3 = mem64[f + Function.roles]
					a3 += tmp
					a1 = mem8[a3]
					a0 = 1
					a0 <<= a1
					if other == 2 then
						a1 = mem8[a3 + 1]
						a4 = 1
						a4 <<= a1
						a0 |= a4
					end
					// If cur is not a bare NK_IDENT, it cannot safely evaluate directly into a register it also reads
					// (e.g. `(w << 8) | (w >> 24)` when `w` lives in `rdi` = roles[0]).
					mem64[stack + frame.cur_mask] = a0
					a0 = f
					a1 = cur
					invoke _arg_reg_mask
					if r0 == 0 then
						goto .stage_fallback
					end
					tmp = mem64[stack + frame.written_mask]
					tmp &= r1
					if tmp ~= 0 then
						goto .stage_fallback
					end
					tmp = mem64[stack + frame.cur_mask]
					tmp &= r1
					if tmp ~= 0 then
						a0 = f
						a1 = cur
						invoke node
						tmp = mem32[r0 + defs.AstNode.kind]
						if tmp ~= defs.NK_IDENT then
							goto .stage_fallback
						end
					end
					a0 = mem64[stack + frame.cur_mask]
					a1 = mem64[stack + frame.written_mask]
					a1 |= a0
					mem64[stack + frame.written_mask] = a1
					a0 = f
					a1 = cur
					invoke is_span
					tmp = mem64[stack + frame.stage]
					tmp += r0
					tmp += 1
					mem64[stack + frame.stage] = tmp
					tmp = mem64[stack + frame.arg]
					if tmp ~= 0 then
						tmp = 0
						mem64[stack + frame.arg] = tmp
						cur = mem32[item + defs.AstNode.b]
					else
						a0 = f
						a1 = cur
						invoke node
						cur = mem32[r0 + defs.AstNode.next]
					end
				end
				// All arguments verified safe: evaluate directly into ABI arg registers!
				tmp = 0
				mem64[stack + frame.stage] = tmp
				tmp = mem64[stack + frame.receiver]
				mem64[stack + frame.arg] = tmp
				if tmp ~= 0 then
					cur = mem32[item + defs.AstNode.a]
				else
					cur = mem32[item + defs.AstNode.b]
				end
				while cur ~= 0 do
					a0 = f
					a1 = cur
					invoke is_span
					tmp = mem64[stack + frame.stage]
					other = mem64[f + Function.roles]
					other += tmp
					a2 = mem8[other]
					if r0 ~= 0 then
						a3 = mem8[other + 1]
						tmp += 2
					else
						a3 = mem64[f + Function.first]
						tmp += 1
					end
					mem64[stack + frame.stage] = tmp
					a0 = f
					a1 = cur
					invoke value
					if r0 == 0 then
						goto .bad
					end
					tmp = mem64[stack + frame.arg]
					if tmp ~= 0 then
						tmp = 0
						mem64[stack + frame.arg] = tmp
						cur = mem32[item + defs.AstNode.b]
					else
						a0 = f
						a1 = cur
						invoke node
						cur = mem32[r0 + defs.AstNode.next]
					end
				end
				goto .dispatch
			end
			.stage_fallback:
			tmp = mem64[stack + frame.receiver]
			if tmp ~= 0 then
				cur = mem32[item + defs.AstNode.a]
			else
				cur = mem32[item + defs.AstNode.b]
			end
			a1 = mem32[item + defs.AstNode.b]
			while a1 ~= 0 do
				mem64[stack + frame.arg] = a1
				a0 = f
				invoke vector_words
				if r0 >u 2 then
					tmp = mem64[f + Function.top]
					tmp += 16
					mem64[f + Function.top] = tmp
				end
				a0 = f
				a1 = mem64[stack + frame.arg]
				invoke node
				a1 = mem32[r0 + defs.AstNode.next]
			end
			tmp = mem64[f + Function.top]
			mem64[stack + frame.stage] = tmp
			while cur ~= 0 do
				a0 = f
				a1 = cur
				a2 = mem64[f + Function.first]
				a3 = mem64[f + Function.second]
				invoke value
				if r0 == 0 then
					goto .bad
				end
				a0 = f
				a1 = cur
				invoke vector_words
				if r0 >u 2 then
					a0 = f
					a1 = mem64[stack + frame.vector_slot]
					a1 += STACK_HOME
					a2 = mem64[f + Function.first]
					a3 = 1
					invoke transfer
					a0 = f
					a1 = mem64[stack + frame.vector_slot]
					a1 += STACK_HOME + 8
					a2 = mem64[f + Function.second]
					a3 = 1
					invoke transfer
					a0 = f
					a1 = mem64[f + Function.first]
					a2 = mem64[stack + frame.vector_slot]
					tmp = a2
					tmp += 16
					mem64[stack + frame.vector_slot] = tmp
					a2 += STACK_HOME
					a3 = mem32[item + defs.AstNode.line]
					invoke stack_address
				end
				a0 = f
				a1 = mem64[f + Function.top]
				tmp = mem64[f + Function.limit]
				if a1 >=u tmp then
					goto .bad
				end
				tmp = a1
				tmp += 8
				mem64[f + Function.top] = tmp
				a1 += STACK_HOME
				a2 = mem64[f + Function.first]
				a3 = 1
				invoke transfer
				a0 = f
				a1 = cur
				invoke is_span
				if r0 ~= 0 then
					a0 = f
					a1 = mem64[f + Function.top]
					tmp = mem64[f + Function.limit]
					if a1 >=u tmp then
						goto .bad
					end
					tmp = a1
					tmp += 8
					mem64[f + Function.top] = tmp
					a1 += STACK_HOME
					a2 = mem64[f + Function.second]
					a3 = 1
					invoke transfer
				end
				tmp = mem64[stack + frame.receiver]
				if tmp ~= 0 then
					tmp = 0
					mem64[stack + frame.receiver] = tmp
					cur = mem32[item + defs.AstNode.b]
				else
					a0 = f
					a1 = cur
					invoke node
					cur = mem32[r0 + defs.AstNode.next]
				end
			end
			a0 = f
			a1 = item
			invoke _target
			mem64[stack + frame.target] = r0
			if r0 == 0 then
				a0 = f
				a1 = mem32[item + defs.AstNode.a]
				a2 = mem64[f + Function.first]
				a3 = mem64[f + Function.second]
				invoke value
				if r0 == 0 then
					goto .bad
				end
			end
			cur = 0
			.words:
			a1 = cur
			a1 <<= 3
			tmp = mem64[stack + frame.stage]
			a1 += tmp
			tmp = mem64[f + Function.top]
			if a1 <u tmp then
				tmp = mem64[f + Function.arguments]
				if tmp ~= 4 then
					other = mem32[item + defs.AstNode.flags]
					other &= defs.NFLG_NATIVE_SEVEN
					if other == 0 then
						goto .private_args
					end
					other = mem64[state + sapphire.ST_ARCH]
					if other == sapphire.ARCH_AARCH64 then
						goto .register
					end
				end
				if cur >=u tmp then
					a0 = f
					a1 += STACK_HOME
					a2 = mem64[f + Function.second]
					a3 = 0
					invoke transfer
					if r0 == 0 then
						goto .bad
					end
					a0 = f
					a1 = cur
					tmp = mem64[f + Function.arguments]
					if tmp == 6 then
						a1 -= 6
					end
					a1 <<= 3
					a1 += STACK_HOME
					a2 = mem64[f + Function.second]
					a3 = 1
					invoke transfer
					if r0 == 0 then
						goto .bad
					end
					cur += 1
					goto .words
				end
				goto .register
				.private_args:
				tmp = 5
				if cur == tmp then
					other = mem64[f + Function.top]
					other -= a1
					if other >u 8 then
						// The last GP argument points at the contiguous extra words.
						a2 = a1
						a2 += STACK_HOME
						a0 = f
						tmp = mem64[f + Function.roles]
						a1 = mem8[tmp + cur]
						a3 = mem32[item + defs.AstNode.line]
						invoke stack_address
						goto .dispatch
					end
				end
				.register:
				a0 = f
				a1 += STACK_HOME
				tmp = mem64[f + Function.roles]
				a2 = mem8[tmp + cur]
				a3 = 0
				invoke transfer
				cur += 1
				goto .words
			end
			.dispatch:
			tmp = mem64[f + Function.emitted_call]
			tmp += 1
			mem64[f + Function.emitted_call] = tmp
			a0 = f
			a1 = mem64[stack + frame.target]
			a2 = mem32[item + defs.AstNode.line]
			invoke _invoke
			tmp = mem64[stack + frame.target]
			if tmp == 0 then
				a0 = f
				a1 = item
				a2 = mem64[f + Function.top]
				tmp = mem64[stack + frame.stage]
				a2 -= tmp
				a2 >>= 3
				invoke _callback_contract
			end
			tmp = mem32[item + defs.AstNode.type_id]
			if tmp == defs.TY_ID_VOID then
				goto .ok
			end
			a0 = mem64[f + Function.machine]
			a1 = dst
			tmp = mem64[f + Function.roles]
			a2 = mem8[tmp + sapphire.AR_RETURNS]
			a3 = mem32[item + defs.AstNode.line]
			invoke ext_emit.emit_copy
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
			mem64[f + Function.top] = base
		end
		ret
	end

// The scalar ABI carries up to two vector words. Packed ALU operations
// use v0/v1 or xmm0/xmm1 and never read past a three-lane source object.
contract vector_words
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
vector_words:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0, f @ abi.s0
		frame save abi.lr, abi.s0, align 16
			f = a0
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			if tmp == defs.TY_VEC then
				tmp = mem32[r0 + defs.TypeDesc.size]
				if tmp <=u 16 then
					r0 = tmp
					r0 >>= 2
				else
					r0 = 0
				end
			else
				r0 = 0
			end
		end
		ret
	end

// Mode bit 0: store, bit 1: MMIO, bit 2: acquire/release.
contract word_access
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
word_access:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, tmp @ abi.t0, r0 @ abi.ret0
		let insn @ abi.s0
		frame save abi.lr, abi.s0, locals(access: u64[8]), align 16
			tmp = mem64[a0 + Function.machine]
			mem64[stack + frame.access + ext.EMA_CTX] = tmp
			tmp = mem64[a0 + Function.line]
			mem64[stack + frame.access + ext.EMA_LINE] = tmp
			mem64[stack + frame.access + ext.EMA_BASE] = a1
			mem64[stack + frame.access + ext.EMA_REG] = a2
			mem64[stack + frame.access + ext.EMA_WIDTH] = a3
			tmp = a4
			tmp &= 2
			tmp <<= 8
			tmp += 1
			mem64[stack + frame.access + ext.EMA_SCALE_SIGN] = tmp
			tmp = 0
			mem64[stack + frame.access + ext.EMA_OFF_EXPR] = tmp
			tmp = -1
			mem64[stack + frame.access + ext.EMA_IDX_REG] = tmp
			if a4 >=u 4 then
				tmp = mem64[state + sapphire.ST_ARCH]
				if tmp == sapphire.ARCH_AARCH64 then
					a0 = mem64[stack + frame.access + ext.EMA_CTX]
					addr.near @a1, _ldar
					if a4 == 5 then
						addr.near @a1, _stlr
					end
					a2 = 2
					a3 = mem64[stack + frame.access + ext.EMA_LINE]
					invoke ext_emit.alloc_a64
					insn = r0
					a0 = insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					tmp = mem64[stack + frame.access + ext.EMA_WIDTH]
					if tmp == 4 then
						a1 = a64_enc.RCLS_W
					end
					a2 = mem64[stack + frame.access + ext.EMA_REG]
					a3 = mem64[stack + frame.access + ext.EMA_LINE]
					invoke ext_emit.aop_reg
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					addr_stack @a1, frame.access
					invoke ext_emit.aop_mem
					a0 = mem64[stack + frame.access + ext.EMA_CTX]
					a1 = insn
					a2 = mem64[stack + frame.access + ext.EMA_LINE]
					invoke ext_emit.emit_stmt
					goto .done
				end
			end
			addr_stack @a0, frame.access
			a4 &= 1
			if a4 == 0 then
				invoke ext_emit.emit_load
			else
				invoke ext_emit.emit_store
			end
			.done:
		end
		ret
	end
_ldar: byte "ldar", 0
_stlr: byte "stlr", 0

contract _packed_access
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_packed_access:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, regno @ abi.s1, writing @ abi.s2, insn @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(access: u64[8]), align 16
			f = a0
			regno = a2
			writing = a3
			line = mem64[f + Function.line]
			a2 = a1
			a1 = mem64[f + Function.first]
			mem64[stack + frame.access + ext.EMA_BASE] = a1
			// A negative home uses the caller's unaligned address in first.
			if a2 >=s 0 then
				a2 += STACK_HOME
				a3 = line
				invoke stack_address
			end
			tmp = 0
			mem64[stack + frame.access + ext.EMA_OFF_EXPR] = tmp
			tmp = -1
			mem64[stack + frame.access + ext.EMA_IDX_REG] = tmp
			tmp = 16
			mem64[stack + frame.access + ext.EMA_WIDTH] = tmp
			mem64[stack + frame.access + ext.EMA_LINE] = line
			a0 = mem64[f + Function.machine]
			a2 = 2
			a3 = line
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_mn_ldr
				if writing ~= 0 then
					addr.near @a1, ext.ext_mn_str
				end
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_Q
				a2 = regno
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.aop_mem
			else
				addr.near @a1, _movups
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				if writing ~= 0 then
					a0 += x86_enc.XO_SIZE
				end
				a1 = ext.EXT_X86_XR_XMM
				a2 = regno
				a3 = line
				invoke ext_emit.xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS
				if writing == 0 then
					a0 += x86_enc.XO_SIZE
				end
				addr_stack @a1, frame.access
				invoke ext_emit.xop_mem
			end
			a0 = mem64[f + Function.machine]
			a1 = insn
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end
_movups: byte "movups", 0
_pmovmskb: byte "pmovmskb", 0
_vmovdqu: byte "vmovdqu", 0
_vpmovmskb: byte "vpmovmskb", 0
_pshufb: byte "pshufb", 0
_vpshufb: byte "vpshufb", 0
_addps: byte "addps", 0
_subps: byte "subps", 0
_mulps: byte "mulps", 0
_divps: byte "divps", 0
_paddd: byte "paddd", 0
_psubd: byte "psubd", 0
_pand: byte "pand", 0
_por: byte "por", 0
_pxor: byte "pxor", 0

contract _packed_op
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_packed_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let machine @ abi.s0, insn @ abi.s1, line @ abi.s2, arrangement @ abi.s3, index @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			machine = mem64[a0 + Function.machine]
			line = mem32[a1 + defs.AstNode.line]
			tmp = a3
			other = mem32[a2 + defs.TypeDesc.elem]
			// SSE2 fixups: 1 biases unsigned halfwords, 2 joins dword comparisons.
			index = 0
			arrangement = a64_enc.ARR_4S
			match tmp
				when defs.OP_BITAND, defs.OP_BITOR, defs.OP_BITXOR goto .integer
			end
			match other
				when defs.TY_ID_F64 then
					arrangement = a64_enc.ARR_2D
					match tmp
						when defs.OP_ADD then
							addr @a1, ext.ext_mn_fadd
							addr @a2, x86_simd.s_addpd
						when defs.OP_SUB then
							addr @a1, ext.ext_mn_fsub
							addr @a2, x86_simd.s_subpd
						when defs.OP_MUL then
							addr @a1, ext.ext_mn_fmul
							addr @a2, x86_simd.s_mulpd
						when defs.OP_DIV then
							addr @a1, ext.ext_mn_fdiv
							addr @a2, x86_simd.s_divpd
						when defs.INTR_VEC_MIN then
							addr @a1, a64_simd.m_fminnm
							addr @a2, x86_simd.s_minpd
						when defs.INTR_VEC_MAX then
							addr @a1, a64_simd.m_fmaxnm
							addr @a2, x86_simd.s_maxpd
						else goto .bad
					end
					goto .emit
				when defs.TY_ID_I64 then
					arrangement = a64_enc.ARR_2D
					match tmp
						when defs.OP_ADD then
							addr @a1, ext.ext_mn_add
							addr @a2, x86_simd.s_paddq
						when defs.OP_SUB then
							addr @a1, ext.ext_mn_sub
							addr @a2, x86_simd.s_psubq
						when defs.OP_EQ then
							addr @a1, a64_simd.m_cmeq
							addr @a2, x86_simd.s_pcmpeqd
							index = 2
						else goto .bad
					end
					goto .emit
				when defs.TY_ID_I16, defs.TY_ID_U16 then
					arrangement = a64_enc.ARR_8H
					match tmp
						when defs.OP_ADD then
							addr @a1, ext.ext_mn_add
							addr @a2, x86_simd.s_paddw
						when defs.OP_SUB then
							addr @a1, ext.ext_mn_sub
							addr @a2, x86_simd.s_psubw
						when defs.OP_MUL then
							addr @a1, ext.ext_mn_mul
							addr @a2, x86_simd.s_pmullw
						when defs.OP_EQ then
							addr @a1, a64_simd.m_cmeq
							addr @a2, x86_simd.s_pcmpeqw
						when defs.INTR_VEC_MIN then
							addr @a1, a64_simd.m_smin
							addr @a2, x86_simd.s_pminsw
							if other == defs.TY_ID_U16 then
								addr @a1, a64_simd.m_umin
								index = 1
							end
						when defs.INTR_VEC_MAX then
							addr @a1, a64_simd.m_smax
							addr @a2, x86_simd.s_pmaxsw
							if other == defs.TY_ID_U16 then
								addr @a1, a64_simd.m_umax
								index = 1
							end
						else goto .bad
					end
					goto .emit
				when defs.TY_ID_U8 then
					arrangement = a64_enc.ARR_16B
					match tmp
						when defs.OP_ADD then
							addr @a1, ext.ext_mn_add
							addr @a2, x86_simd.s_paddb
						when defs.OP_SUB then
							addr @a1, ext.ext_mn_sub
							addr @a2, x86_simd.s_psubb
						when defs.INTR_VEC_MIN then
							addr @a1, a64_simd.m_umin
							addr @a2, x86_simd.s_pminub
						when defs.INTR_VEC_MAX then
							addr @a1, a64_simd.m_umax
							addr @a2, x86_simd.s_pmaxub
						when defs.INTR_CMPEQ then
							addr @a1, a64_simd.m_cmeq
							addr @a2, x86_simd.s_pcmpeqb
						else goto .bad
					end
					goto .emit
			end
			if other == defs.TY_ID_F32 then
				match tmp
					when defs.OP_ADD then
						addr.near @a1, ext.ext_mn_fadd
						addr.near @a2, _addps
					when defs.OP_SUB then
						addr.near @a1, ext.ext_mn_fsub
						addr.near @a2, _subps
					when defs.OP_MUL then
						addr.near @a1, ext.ext_mn_fmul
						addr.near @a2, _mulps
					when defs.INTR_VEC_MIN then
						addr @a1, a64_simd.m_fmin
						addr @a2, x86_simd.s_minps
					when defs.INTR_VEC_MAX then
						addr @a1, a64_simd.m_fmax
						addr @a2, x86_simd.s_maxps
					when defs.OP_DIV then
						addr @a1, ext.ext_mn_fdiv
						addr.near @a2, _divps
					else
						goto .bad
				end
			else
				.integer:
				match tmp
					when defs.OP_ADD then
						addr @a1, ext.ext_mn_add
						addr.near @a2, _paddd
					when defs.OP_SUB then
						addr @a1, ext.ext_mn_sub
						addr.near @a2, _psubd
					when defs.OP_MUL then
						addr @a1, ext.ext_mn_mul
						addr @a2, x86_simd.s_pmulld
					when defs.INTR_VEC_MIN then
						addr @a1, a64_simd.m_umin
						addr @a2, x86_simd.s_pminud
						if other == defs.TY_ID_I32 then
							addr @a1, a64_simd.m_smin
							addr @a2, x86_simd.s_pminsd
						end
					when defs.INTR_VEC_MAX then
						addr @a1, a64_simd.m_umax
						addr @a2, x86_simd.s_pmaxud
						if other == defs.TY_ID_I32 then
							addr @a1, a64_simd.m_smax
							addr @a2, x86_simd.s_pmaxsd
						end
					when defs.OP_EQ then
						addr @a1, a64_simd.m_cmeq
						addr @a2, x86_simd.s_pcmpeqd
					when defs.OP_BITAND then
						arrangement = a64_enc.ARR_16B
						addr @a1, ext.ext_mn_and
						addr.near @a2, _pand
					when defs.OP_BITOR then
						arrangement = a64_enc.ARR_16B
						addr.near @a1, ext.ext_mn_orr
						addr.near @a2, _por
					when defs.OP_BITXOR then
						arrangement = a64_enc.ARR_16B
						addr.near @a1, ext.ext_mn_eor
						addr.near @a2, _pxor
					else
						goto .bad
				end
			end
			.emit:
			a0 = machine
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				index = 0
				while index <u 3 do
					a0 = a64_enc.AO_SIZE
					a0 *= index
					a0 += insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_V
					a2 = index
					a2 >>= 1
					a3 = line
					invoke ext_emit.aop_reg
					mem16[a0 + a64_enc.AO_C] = arrangement:32
					index += 1
				end
				a0 = machine
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				if index == 1 then
					insn = a2
					addr @a1, x86_simd.s_pcmpeqd
					a2 = (x86_enc.XR_XMM << 8) | 2
					a3 = a2
					a4 = line
					invoke ext_emit._emit_x86_2r
					a0 = machine
					addr @a1, x86_simd.s_psllw
					a2 = (x86_enc.XR_XMM << 8) | 2
					a3 = 15
					a4 = line
					invoke ext_emit._emit_x86_r_imm
					arrangement = 0
					while arrangement <u 2 do
						a0 = machine
						addr.near @a1, _pxor
						a2 = x86_enc.XR_XMM << 8
						a2 += arrangement
						a3 = (x86_enc.XR_XMM << 8) | 2
						a4 = line
						invoke ext_emit._emit_x86_2r
						arrangement += 1
					end
					a0 = machine
					a2 = insn
				end
				a1 = a2
				a2 = ext.EXT_X86_XR_XMM << 8
				a3 = (ext.EXT_X86_XR_XMM << 8) | 1
				a4 = line
				invoke ext_emit._emit_x86_2r
				if index == 1 then
					addr.near @a1, _pxor
					a3 = (x86_enc.XR_XMM << 8) | 2
					goto .finish_sse
				elseif index == 2 then
					a0 = machine
					addr @a1, x86_simd.s_pshufd
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_x86
					insn = r0
					a0 = insn
					a0 += x86_enc.XI_OPS
					a1 = x86_enc.XR_XMM
					a2 = 1
					a3 = line
					invoke ext_emit.xop_reg
					a0 = insn
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = x86_enc.XR_XMM
					a2 = 0
					a3 = line
					invoke ext_emit.xop_reg
					a0 = 0xb1
					a1 = 0
					a2 = line
					a3 = mem64[machine + ext.EC_FILE]
					invoke expr.make_int
					a1 = r0
					a0 = insn
					a0 += x86_enc.XI_OPS + 2 * x86_enc.XO_SIZE
					a2 = line
					invoke ext_emit.xop_imm
					a0 = machine
					a1 = insn
					a2 = line
					invoke ext_emit.emit_stmt
					addr.near @a1, _pand
					a3 = (x86_enc.XR_XMM << 8) | 1
					.finish_sse:
					a0 = machine
					a2 = x86_enc.XR_XMM << 8
					a4 = line
					invoke ext_emit._emit_x86_2r
				end
			end
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

// Write a full scratch vector, zeroing unused lanes before packed reads.
contract _stage_vector
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_stage_vector:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, base @ abi.s1, count @ abi.s2, cur @ abi.s3, index @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(splat: u64, element: u64), align 16
			f = a0
			cur = a1
			base = a2
			count = a3
			index = 0
			mem64[stack + frame.element] = index
			invoke node
			tmp = mem32[r0 + defs.AstNode.kind]
			if tmp == defs.NK_CALL then
				tmp = mem32[r0 + defs.AstNode.op]
				if tmp == defs.INTR_VEC_CTOR then
					tmp = mem32[r0 + defs.AstNode.type_id]
					mem64[stack + frame.element] = tmp
					cur = mem32[r0 + defs.AstNode.b]
					tmp = mem32[r0 + defs.AstNode.c]
					if tmp == 1 then
						goto .operand
					end
					// Compare constructor width in words, not logical lanes.
					a0 = mem64[stack + frame.element]
					match a0
						when defs.TY_ID_I64X2, defs.TY_ID_F64X2 then
							tmp <<= 1
					end
					if tmp ~= count then
						goto .bad
					end
					tmp = 0
					mem64[stack + frame.splat] = tmp
					goto .lanes
				end
			end
			.operand:
			a0 = f
			a1 = cur
			invoke vector_words
			if r0 == 0 then
				tmp = 1
				mem64[stack + frame.splat] = tmp
				goto .lanes
			end
			a0 = f
			a1 = cur
			a2 = mem64[f + Function.first]
			a3 = mem64[f + Function.second]
			invoke value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME
			a2 = mem64[f + Function.first]
			a3 = 1
			invoke transfer
			if count == 2 then
				a0 = f
				a1 = mem64[f + Function.second]
				a2 = 0
				a3 = mem64[f + Function.line]
				invoke immediate
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME + 8
			a2 = mem64[f + Function.second]
			a3 = 1
			invoke transfer
			goto .done
			.lanes:
			// The individual lane writes materialize a single vector temporary.
			tmp = mem64[f + Function.spills]
			tmp += 1
			mem64[f + Function.spills] = tmp
			while index <u 4 do
				if index >=u count then
					a0 = f
					a1 = mem64[f + Function.second]
					a2 = 0
					a3 = mem64[f + Function.line]
					invoke immediate
				else
					tmp = mem64[stack + frame.splat]
					if tmp ~= 0 then
						if index ~= 0 then
							goto .store
						end
					end
					if cur == 0 then
						goto .bad
					end
					a0 = f
					a1 = cur
					a2 = mem64[f + Function.second]
					a3 = mem64[f + Function.first]
					invoke value
					if r0 == 0 then
						goto .done
					end
					a0 = f
					a1 = cur
					invoke node
					cur = mem32[r0 + defs.AstNode.next]
					tmp = mem64[stack + frame.element]
					match tmp
						when defs.TY_ID_I16X8, defs.TY_ID_U16X8 then
							// Form one repeated word without propagating sign bits.
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_AMP
							a2 = mem64[f + Function.second]
							a3 = 65535
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_ri
							a0 = mem64[f + Function.machine]
							a1 = mem64[f + Function.first]
							a2 = mem64[f + Function.second]
							a3 = mem64[f + Function.line]
							invoke ext_emit.emit_copy
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_SHL
							a2 = mem64[f + Function.first]
							a3 = 16
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_ri
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_PIPE
							a2 = mem64[f + Function.second]
							a3 = mem64[f + Function.first]
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_rr
					end
				end
				.store:
				a0 = f
				a1 = index
				a1 <<= 2
				a3 = LANE | 1
				tmp = mem64[stack + frame.element]
				match tmp
					when defs.TY_ID_I64X2, defs.TY_ID_F64X2 then
						a3 = 1
						index += 1
				end
				a1 += base
				a1 += STACK_HOME
				a2 = mem64[f + Function.second]
				invoke transfer
				if r0 == 0 then
					goto .done
				end
				index += 1
			end
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

// Evaluate both vectors once. A mismatch in any declared lane ends the test.
contract _vector_condition
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_vector_condition:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, base @ abi.s2, lanes @ abi.s3, mismatch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], target: u64, equal: u64, element: u64), align 16
			f = a0
			item = a1
			mismatch = a2
			mem64[stack + frame.target] = a2
			tmp = mem32[item + defs.AstNode.op]
			if tmp == defs.OP_NEQ then
				a3 ^= 1
			end
			mem64[stack + frame.equal] = a3
			base = mem64[f + Function.top]
			tmp = base
			tmp += 32
			other = mem64[f + Function.limit]
			if tmp >u other then
				goto .bad
			end
			mem64[f + Function.top] = tmp
			a1 = mem32[item + defs.AstNode.a]
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			lanes = mem32[r0 + defs.TypeDesc.count]
			if lanes >u 4 then
				goto .bad
			end
			tmp = mem32[r0 + defs.TypeDesc.elem]
			mem64[stack + frame.element] = tmp
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			a2 = base
			a3 = lanes
			invoke _stage_vector
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			a2 = base
			a2 += 16
			a3 = lanes
			invoke _stage_vector
			if r0 == 0 then
				goto .done
			end
			tmp = mem64[stack + frame.equal]
			if tmp ~= 0 then
				a0 = mem64[f + Function.machine]
				a1 = mem32[item + defs.AstNode.line]
				invoke ext_emit.new_priv
				mismatch = r0
			end
			item = base
			item += STACK_HOME
			while lanes ~= 0 do
				a0 = f
				a1 = item
				a2 = mem64[f + Function.first]
				a3 = LANE
				invoke transfer
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = item
				a1 += 16
				a2 = mem64[f + Function.second]
				a3 = LANE
				invoke transfer
				if r0 == 0 then
					goto .done
				end
				tmp = mem64[stack + frame.element]
				if tmp == defs.TY_ID_F32 then
					a0 = mem64[f + Function.machine]
					a1 = mem64[f + Function.first]
					a2 = a1
					a3 = mem64[f + Function.second]
					a4 = ext.FPOP_F32_CMP_EQ
					a5 = mem64[f + Function.line]
					invoke ext_emit.emit_fpop
					tmp = ext.GK_NZ
				else
					tmp = mem64[f + Function.second]
					mem64[stack + frame.test + ext.EG_RHS_VAL] = tmp
					tmp = 1
					mem64[stack + frame.test + ext.EG_RHS_REG] = tmp
					tmp = ext.GK_CMP_EQ
				end
				addr_stack @a1, frame.test
				mem64[a1 + ext.EG_KIND] = tmp
				tmp = mem64[f + Function.first]
				mem64[a1 + ext.EG_REG] = tmp
				a0 = mem64[f + Function.machine]
				a2 = mismatch
				a3 = mem64[f + Function.line]
				invoke ext_emit.emit_false_branch
				item += 4
				lanes -= 1
			end
			tmp = mem64[stack + frame.equal]
			if tmp ~= 0 then
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.target]
				a2 = mem64[f + Function.line]
				invoke ext_emit.emit_jump_priv
				a0 = mem64[f + Function.machine]
				a1 = mismatch
				a2 = mem64[f + Function.line]
				invoke ext_emit.place_priv
			end
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
			mem64[f + Function.top] = base
		end
		ret
	end

// Sum only the declared lanes, in source order, after packed multiplication.
contract _dot_sum
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_dot_sum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, offset @ abi.s1, dst @ abi.s2, spare @ abi.s3, remaining @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(element: u64), align 16
			f = a0
			offset = a1
			dst = a2
			remaining = mem32[a3 + defs.TypeDesc.count]
			a1 = mem32[a3 + defs.TypeDesc.elem]
			invoke representation
			mem64[stack + frame.element] = r0
			spare = mem64[f + Function.first]
			if spare == dst then
				spare = mem64[f + Function.second]
			end
			a0 = f
			a1 = offset
			a1 += STACK_HOME
			a2 = dst
			a3 = LANE
			invoke transfer
			if r0 == 0 then
				goto .done
			end
			while remaining >u 1 do
				offset += 4
				a0 = f
				a1 = offset
				a1 += STACK_HOME
				a2 = spare
				a3 = LANE
				invoke transfer
				if r0 == 0 then
					goto .done
				end
				tmp = mem64[stack + frame.element]
				tmp = mem32[tmp + defs.TypeDesc.kind]
				a0 = mem64[f + Function.machine]
				if tmp == defs.TY_FLOAT then
					a1 = dst
					a2 = dst
					a3 = spare
					a4 = ext.FPOP_F32_ADD
					a5 = mem64[f + Function.line]
					invoke ext_emit.emit_fpop
				else
					a1 = sapphire.TOK_PLUS
					a2 = dst
					a3 = spare
					a4 = mem64[f + Function.line]
					invoke ext_emit.emit_alu_rr
				end
				remaining -= 1
			end
			a0 = f
			a1 = mem64[stack + frame.element]
			a2 = dst
			a3 = mem64[f + Function.line]
			invoke normalize
			r0 = 1
			.done:
		end
		ret
	end

// Materialize a non-addressable vector for movemask or the two-word ABI.
contract _byte_result
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_byte_result:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, id @ abi.s1, size @ abi.s2, dst @ abi.s3, base @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			id = a1
			size = a2
			dst = a3
			base = mem64[f + Function.top]
			tmp = base
			tmp += size
			a1 = mem64[f + Function.limit]
			if tmp >u a1 then
				r0 = 0
				goto .done
			end
			mem64[f + Function.top] = tmp
			a1 = mem64[f + Function.first]
			a2 = base
			a2 += STACK_HOME
			a3 = mem64[f + Function.line]
			invoke stack_address
			a0 = f
			a1 = id
			invoke direct_stmt._object_store
			mem64[f + Function.top] = base
			if r0 ~= 0 then
				if dst >=s 0 then
					a0 = f
					a1 = dst
					a2 = base
					a2 += STACK_HOME
					a3 = mem64[f + Function.line]
					invoke stack_address
				end
			end
			.done:
		end
		ret
	end

// Transform xmm0/v0. Pack a word mask into bytes to remove cross-lane bits.
contract _byte_unary
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_byte_unary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0
		let machine @ abi.s0, op @ abi.s1, amount @ abi.s2, line @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			machine = mem64[a0 + Function.machine]
			op = mem32[a1 + defs.AstNode.op]
			amount = mem64[a1 + defs.AstNode.val]
			line = mem32[a1 + defs.AstNode.line]
			tmp = mem64[state + sapphire.ST_ARCH]
			a0 = machine
			if tmp == sapphire.ARCH_AARCH64 then
				a2 = 3
				if op == defs.OP_BITNOT then
					addr @a1, a64_simd.m_not
					a2 = 2
				elseif op == defs.OP_SHL then
					addr @a1, a64_simd.m_shl
				else
					addr @a1, a64_simd.m_ushr
				end
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = 0
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_V
				a2 = 0
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				if op ~= defs.OP_BITNOT then
					a0 = amount
					a1 = 0
					a2 = line
					a3 = mem64[machine + ext.EC_FILE]
					invoke expr.make_int
					a1 = r0
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
					a2 = line
					invoke ext_emit.aop_imm
				end
				a0 = machine
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				addr @a1, x86_simd.s_pcmpeqd
				a2 = (x86_enc.XR_XMM << 8) | 1
				a3 = a2
				a4 = line
				invoke ext_emit._emit_x86_2r
				if op == defs.OP_BITNOT then
					addr.near @a1, _pxor
				else
					addr @insn, x86_simd.s_psrlw
					if op == defs.OP_SHL then
						addr @insn, x86_simd.s_psllw
					end
					a0 = machine
					a1 = insn
					a2 = x86_enc.XR_XMM << 8
					a3 = amount
					a4 = line
					invoke ext_emit._emit_x86_r_imm
					a0 = machine
					a1 = insn
					a2 = (x86_enc.XR_XMM << 8) | 1
					a3 = amount
					a3 += 8
					a4 = line
					invoke ext_emit._emit_x86_r_imm
					if op == defs.OP_SHL then
						a0 = machine
						addr @a1, x86_simd.s_psrlw
						a2 = (x86_enc.XR_XMM << 8) | 1
						a3 = 8
						a4 = line
						invoke ext_emit._emit_x86_r_imm
					end
					a0 = machine
					addr @a1, x86_simd.s_packuswb
					a2 = (x86_enc.XR_XMM << 8) | 1
					a3 = a2
					a4 = line
					invoke ext_emit._emit_x86_2r
					addr.near @a1, _pand
				end
				a0 = machine
				a2 = x86_enc.XR_XMM << 8
				a3 = (x86_enc.XR_XMM << 8) | 1
				a4 = line
				invoke ext_emit._emit_x86_2r
			end
		end
		ret
	end

// Both operands are staged before the first store, including for overlapping slices.
contract byte_alu
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
byte_alu:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, item @ abi.s1, base @ abi.s2, size @ abi.s3, offset @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			item = a1
			base = a2
			size = a3
			offset = 0
			while offset <u size do
				a0 = f
				a1 = base
				a1 += 16
				a1 += offset
				a2 = 0
				a3 = 0
				invoke _packed_access
				tmp = mem32[item + defs.AstNode.op]
				match tmp
					when defs.OP_BITNOT, defs.OP_SHL, defs.OP_SHR then
						a0 = f
						a1 = item
						invoke _byte_unary
					else
						a0 = f
						a1 = base
						a1 += 16
						a1 += size
						a1 += offset
						a2 = 1
						a3 = 0
						invoke _packed_access
						a0 = f
						a1 = mem32[item + defs.AstNode.type_id]
						invoke representation
						a2 = r0
						a0 = f
						a1 = item
						a3 = mem32[item + defs.AstNode.op]
						invoke _packed_op
						if r0 == 0 then
							goto .done
						end
				end
				a0 = f
				a1 = base
				a1 += STACK_HOME
				a2 = mem64[f + Function.first]
				a3 = 0
				invoke transfer
				if offset ~= 0 then
					a0 = f
					a1 = mem64[f + Function.first]
					a2 = offset
					a3 = mem64[f + Function.line]
					invoke add_offset
				end
				a0 = f
				a1 = -1
				a2 = 0
				a3 = 1
				invoke _packed_access
				offset += 16
			end
			r0 = 1
			.done:
		end
		ret
	end

// byte_shuffle(f, table_off, idx_reg, dest_off, size): shuffle 16 or 32 bytes from [table] by [idx] into [dest].
contract byte_shuffle
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
byte_shuffle:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, size @ abi.s1, idx_reg @ abi.s2, line @ abi.s3, tbl_reg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(access: u64[8], insn: u64, table_off: u64, dest_off: u64), align 16
			f = a0
			mem64[stack + frame.table_off] = a1
			idx_reg = a2
			mem64[stack + frame.dest_off] = a3
			size = a4
			line = mem64[f + Function.line]
			if size ~= 16 then
				if size ~= 32 then
					r0 = 0
					goto .done
				end
			end
			tbl_reg = mem64[f + Function.second]
			if tbl_reg == idx_reg then
				tbl_reg = mem64[f + Function.first]
			end
			a0 = f
			a1 = tbl_reg
			a2 = mem64[stack + frame.table_off]
			a2 += STACK_HOME
			a3 = line
			invoke stack_address
			tmp = 0
			mem64[stack + frame.access + ext.EMA_OFF_EXPR] = tmp
			tmp = -1
			mem64[stack + frame.access + ext.EMA_IDX_REG] = tmp
			mem64[stack + frame.access + ext.EMA_WIDTH] = size
			mem64[stack + frame.access + ext.EMA_LINE] = line
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				tmp = 16
				mem64[stack + frame.access + ext.EMA_WIDTH] = tmp
				// ldr q0, [tbl_reg] (+ ldr q1, [tbl_reg + 16] for 32)
				mem64[stack + frame.access + ext.EMA_BASE] = tbl_reg
				a0 = mem64[f + Function.machine]
				addr.near @a1, ext.ext_mn_ldr
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_Q
				a2 = 0
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.aop_mem
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				if size == 32 then
					a0 = f
					a1 = tbl_reg
					a2 = 16
					a3 = line
					invoke add_offset
					a0 = mem64[f + Function.machine]
					addr.near @a1, ext.ext_mn_ldr
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_Q
					a2 = 1
					a3 = line
					invoke ext_emit.aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					addr_stack @a1, frame.access
					invoke ext_emit.aop_mem
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
				end
				// ldr q1 (or q2, q3 for 32), [idx_reg]
				mem64[stack + frame.access + ext.EMA_BASE] = idx_reg
				a0 = mem64[f + Function.machine]
				addr.near @a1, ext.ext_mn_ldr
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_Q
				a2 = 1
				if size == 32 then
					a2 = 2
				end
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.aop_mem
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				if size == 32 then
					a0 = f
					a1 = idx_reg
					a2 = 16
					a3 = line
					invoke add_offset
					a0 = mem64[f + Function.machine]
					addr.near @a1, ext.ext_mn_ldr
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_Q
					a2 = 3
					a3 = line
					invoke ext_emit.aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					addr_stack @a1, frame.access
					invoke ext_emit.aop_mem
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
				end
				// movi v4.16b, 143
				a0 = mem64[f + Function.machine]
				addr @a1, a64_simd.m_movi
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = 4
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = 143
				a1 = 0
				a2 = line
				a3 = mem64[f + Function.machine]
				a3 = mem64[a3 + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a2 = line
				invoke ext_emit.aop_imm
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				// Mask idx regs with v4 & emit tbl
				// For 16: and v1, v1, v4; tbl v0, {v0}, v1
				// For 32: and v2, v2, v4; and v3, v3, v4; tbl v0, {v0}, v2; tbl v1, {v1}, v3
				a0 = mem64[f + Function.machine]
				addr.near @a1, ext.ext_mn_and
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = 1
				if size == 32 then
					a2 = 2
				end
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_V
				a2 = 1
				if size == 32 then
					a2 = 2
				end
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a1 = a64_enc.RCLS_V
				a2 = 4
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				// tbl v0.16b, {v0.16b}, v1/v2.16b
				a0 = mem64[f + Function.machine]
				addr @a1, a64_simd.m_tbl
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = 0
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				tmp = a64_enc.AOP_VLIST
				mem16[a0 + a64_enc.AO_KIND] = tmp:32
				tmp = 0
				mem16[a0 + a64_enc.AO_A] = tmp:32
				tmp = 1
				mem64[a0 + a64_enc.AO_B] = tmp
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				tmp = 0
				mem8[a0 + a64_enc.AO_D] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a1 = a64_enc.RCLS_V
				a2 = 1
				if size == 32 then
					a2 = 2
				end
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				if size == 32 then
					// and v3, v3, v4
					a0 = mem64[f + Function.machine]
					addr.near @a1, ext.ext_mn_and
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_V
					a2 = 3
					a3 = line
					invoke ext_emit.aop_reg
					tmp = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = tmp:32
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = a64_enc.RCLS_V
					a2 = 3
					a3 = line
					invoke ext_emit.aop_reg
					tmp = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = tmp:32
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
					a1 = a64_enc.RCLS_V
					a2 = 4
					a3 = line
					invoke ext_emit.aop_reg
					tmp = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = tmp:32
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
					// tbl v1.16b, {v1.16b}, v3.16b
					a0 = mem64[f + Function.machine]
					addr @a1, a64_simd.m_tbl
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_V
					a2 = 1
					a3 = line
					invoke ext_emit.aop_reg
					tmp = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = tmp:32
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					tmp = a64_enc.AOP_VLIST
					mem16[a0 + a64_enc.AO_KIND] = tmp:32
					tmp = 1
					mem16[a0 + a64_enc.AO_A] = tmp:32
					mem64[a0 + a64_enc.AO_B] = tmp
					tmp = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = tmp:32
					tmp = 0
					mem8[a0 + a64_enc.AO_D] = tmp:32
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
					a1 = a64_enc.RCLS_V
					a2 = 3
					a3 = line
					invoke ext_emit.aop_reg
					tmp = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = tmp:32
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
				end
				// Reload dest pointer into tbl_reg & store q0 (+ q1)
				a0 = f
				a1 = mem64[stack + frame.dest_off]
				a1 += STACK_HOME
				a2 = tbl_reg
				a3 = 0
				invoke transfer
				mem64[stack + frame.access + ext.EMA_BASE] = tbl_reg
				a0 = mem64[f + Function.machine]
				addr.near @a1, ext.ext_mn_str
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_Q
				a2 = 0
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.aop_mem
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				if size == 32 then
					a0 = f
					a1 = tbl_reg
					a2 = 16
					a3 = line
					invoke add_offset
					a0 = mem64[f + Function.machine]
					addr.near @a1, ext.ext_mn_str
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_Q
					a2 = 1
					a3 = line
					invoke ext_emit.aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					addr_stack @a1, frame.access
					invoke ext_emit.aop_mem
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
				end
			else
				// x86-64: movups/vmovdqu reg0, [tbl_reg]; reg1, [idx_reg]; pshufb/vpshufb; store to [dest]
				mem64[stack + frame.access + ext.EMA_BASE] = tbl_reg
				a0 = mem64[f + Function.machine]
				addr.near @a1, _movups
				if size == 32 then
					addr.near @a1, _vmovdqu
				end
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_XMM
				if size == 32 then
					a1 = x86_enc.XR_YMM
				end
				a2 = 0
				a3 = line
				invoke ext_emit.xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.xop_mem
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				mem64[stack + frame.access + ext.EMA_BASE] = idx_reg
				a0 = mem64[f + Function.machine]
				addr.near @a1, _movups
				if size == 32 then
					addr.near @a1, _vmovdqu
				end
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_XMM
				if size == 32 then
					a1 = x86_enc.XR_YMM
				end
				a2 = 1
				a3 = line
				invoke ext_emit.xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.xop_mem
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				if size == 16 then
					a0 = mem64[f + Function.machine]
					addr.near @a1, _pshufb
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = x86_enc.XR_XMM
					a2 = 0
					a3 = line
					invoke ext_emit.xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = x86_enc.XR_XMM
					a2 = 1
					a3 = line
					invoke ext_emit.xop_reg
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
				else
					a0 = mem64[f + Function.machine]
					addr.near @a1, _vpshufb
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_x86
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += x86_enc.XI_OPS
					a1 = x86_enc.XR_YMM
					a2 = 0
					a3 = line
					invoke ext_emit.xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
					a1 = x86_enc.XR_YMM
					a2 = 0
					a3 = line
					invoke ext_emit.xop_reg
					a0 = mem64[stack + frame.insn]
					a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE * 2
					a1 = x86_enc.XR_YMM
					a2 = 1
					a3 = line
					invoke ext_emit.xop_reg
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
				end
				// Reload dest pointer into tbl_reg & store xmm0/ymm0
				a0 = f
				a1 = mem64[stack + frame.dest_off]
				a1 += STACK_HOME
				a2 = tbl_reg
				a3 = 0
				invoke transfer
				mem64[stack + frame.access + ext.EMA_BASE] = tbl_reg
				a0 = mem64[f + Function.machine]
				addr.near @a1, _movups
				if size == 32 then
					addr.near @a1, _vmovdqu
				end
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				addr_stack @a1, frame.access
				invoke ext_emit.xop_mem
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = x86_enc.XR_XMM
				if size == 32 then
					a1 = x86_enc.XR_YMM
				end
				a2 = 0
				a3 = line
				invoke ext_emit.xop_reg
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
			end
			r0 = 1
			.done:
		end
		ret
	end

contract _movemask
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_movemask:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, count @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(access: u64[8], insn: u64, spare: u64, vec_idx: u64, id: u64), align 16
			f = a0
			item = a1
			dst = a2
			mem64[stack + frame.spare] = a3
			line = mem32[item + defs.AstNode.line]
			a1 = mem32[item + defs.AstNode.b]
			if a1 == 0 then
				goto .bad
			end
			mem64[stack + frame.id] = a1
			invoke node
			item = r0
			a0 = f
			a1 = mem32[item + defs.AstNode.type_id]
			invoke representation
			count = mem32[r0 + defs.TypeDesc.count]
			if count ~= 16 then
				if count ~= 32 then
					goto .bad
				end
			end
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_CALL then
				goto .materialize
			elseif tmp == defs.NK_BINARY then
				goto .materialize
			elseif tmp == defs.NK_UNARY then
				tmp = mem32[item + defs.AstNode.op]
				if tmp == defs.OP_BITNOT then
					.materialize:
					a0 = f
					a1 = mem64[stack + frame.id]
					a2 = count
					a3 = dst
					invoke _byte_result
					goto .addressed
				end
			end
			a0 = f
			a1 = item
			a2 = dst
			a3 = mem64[stack + frame.spare]
			invoke address
			.addressed:
			if r0 == 0 then
				goto .bad
			end
			mem64[stack + frame.access + ext.EMA_BASE] = dst
			tmp = 0
			mem64[stack + frame.access + ext.EMA_OFF_EXPR] = tmp
			tmp = -1
			mem64[stack + frame.access + ext.EMA_IDX_REG] = tmp
			tmp = count
			mem64[stack + frame.access + ext.EMA_WIDTH] = tmp
			mem64[stack + frame.access + ext.EMA_LINE] = line
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				tmp = 16
				mem64[stack + frame.access + ext.EMA_WIDTH] = tmp
				// ldr q0, [dst] (and ldr q1, [dst + 16] for u8x32)
				a0 = mem64[f + Function.machine]
				addr.near @a1, ext.ext_mn_ldr
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_Q
				a2 = 0
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.aop_mem
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				if count == 32 then
					a0 = f
					a1 = dst
					a2 = 16
					a3 = line
					invoke add_offset
					a0 = mem64[f + Function.machine]
					addr.near @a1, ext.ext_mn_ldr
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_Q
					a2 = 1
					a3 = line
					invoke ext_emit.aop_reg
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					addr_stack @a1, frame.access
					invoke ext_emit.aop_mem
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
				end
				// Emit ushr/usra cascade on v0 (and v1 for count == 32)
				tmp = 0
				mem64[stack + frame.vec_idx] = tmp
				.a64_lane:
				// ushr vN.16b, vN.16b, 7
				a0 = mem64[f + Function.machine]
				addr @a1, a64_simd.m_ushr
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_16B
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = 7
				a1 = 0
				a2 = line
				a3 = mem64[f + Function.machine]
				a3 = mem64[a3 + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a2 = line
				invoke ext_emit.aop_imm
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				// usra vN.8h, vN.8h, 7
				a0 = mem64[f + Function.machine]
				addr @a1, a64_simd.m_usra
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_8H
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_8H
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = 7
				a1 = 0
				a2 = line
				a3 = mem64[f + Function.machine]
				a3 = mem64[a3 + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a2 = line
				invoke ext_emit.aop_imm
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				// usra vN.4s, vN.4s, 14
				a0 = mem64[f + Function.machine]
				addr @a1, a64_simd.m_usra
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_4S
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_4S
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = 14
				a1 = 0
				a2 = line
				a3 = mem64[f + Function.machine]
				a3 = mem64[a3 + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a2 = line
				invoke ext_emit.aop_imm
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				// usra vN.2d, vN.2d, 28
				a0 = mem64[f + Function.machine]
				addr @a1, a64_simd.m_usra
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_2D
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_V
				a2 = mem64[stack + frame.vec_idx]
				a3 = line
				invoke ext_emit.aop_reg
				tmp = a64_enc.ARR_2D
				mem16[a0 + a64_enc.AO_C] = tmp:32
				a0 = 28
				a1 = 0
				a2 = line
				a3 = mem64[f + Function.machine]
				a3 = mem64[a3 + ext.EC_FILE]
				invoke expr.make_int
				a1 = r0
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
				a2 = line
				invoke ext_emit.aop_imm
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				tmp = mem64[stack + frame.vec_idx]
				if count == 32 then
					if tmp == 0 then
						tmp = 1
						mem64[stack + frame.vec_idx] = tmp
						goto .a64_lane
					end
				end
				// 3x uzp1 v0.16b, v0.16b, vK.16b (first uses v1 if count == 32)
				tmp = 0
				mem64[stack + frame.vec_idx] = tmp
				while tmp <u 3 do
					a0 = mem64[f + Function.machine]
					addr @a1, a64_simd.m_uzp1
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_a64
					mem64[stack + frame.insn] = r0
					a0 := r0
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_V
					a2 = 0
					a3 = line
					invoke ext_emit.aop_reg
					other = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = other:32
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = a64_enc.RCLS_V
					a2 = 0
					a3 = line
					invoke ext_emit.aop_reg
					other = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = other:32
					a0 = mem64[stack + frame.insn]
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
					a1 = a64_enc.RCLS_V
					a2 = 0
					tmp = mem64[stack + frame.vec_idx]
					if tmp == 0 then
						if count == 32 then
							a2 = 1
						end
					end
					a3 = line
					invoke ext_emit.aop_reg
					other = a64_enc.ARR_16B
					mem16[a0 + a64_enc.AO_C] = other:32
					a0 = mem64[f + Function.machine]
					a1 = mem64[stack + frame.insn]
					a2 = line
					invoke ext_emit.emit_stmt
					tmp = mem64[stack + frame.vec_idx]
					tmp += 1
					mem64[stack + frame.vec_idx] = tmp
				end
				// umov dst:32, v0.h[0] (16) or v0.s[0] (32)
				a0 = mem64[f + Function.machine]
				addr.near @a1, ext.ext_mn_umov
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_V
				a2 = 0
				a3 = line
				invoke ext_emit.aop_reg
				tmp = 1
				mem8[a0 + a64_enc.AO_D] = tmp:32
				if count == 32 then
					tmp = 2
				end
				mem64[a0 + a64_enc.AO_E] = tmp
				tmp = 0
				mem8[a0 + a64_enc.AO_F] = tmp:32
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
			else
				// x86-64: movups xmm0, [dst] + pmovmskb dst:32, xmm0 (or vmovdqu/vpmovmskb ymm0)
				a0 = mem64[f + Function.machine]
				addr.near @a1, _movups
				if count == 32 then
					addr.near @a1, _vmovdqu
				end
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_XMM
				if count == 32 then
					a1 = x86_enc.XR_YMM
				end
				a2 = 0
				a3 = line
				invoke ext_emit.xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				addr_stack @a1, frame.access
				invoke ext_emit.xop_mem
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
				a0 = mem64[f + Function.machine]
				addr.near @a1, _pmovmskb
				if count == 32 then
					addr.near @a1, _vpmovmskb
				end
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP32
				a2 = dst
				a3 = line
				invoke ext_emit.xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = x86_enc.XR_XMM
				if count == 32 then
					a1 = x86_enc.XR_YMM
				end
				a2 = 0
				a3 = line
				invoke ext_emit.xop_reg
				a0 = mem64[f + Function.machine]
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
			end
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract _vector
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_vector:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, base @ abi.s2, count @ abi.s3, dest @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(second: u64, type_info: u64, id: u64, rhs: u64, operation: u64), align 16
			f = a0
			mem64[stack + frame.id] = a1
			dest = a2
			mem64[stack + frame.second] = a3
			base = mem64[f + Function.top]
			invoke node
			item = r0
			tmp = mem32[item + defs.AstNode.op]
			mem64[stack + frame.operation] = tmp
			if tmp == defs.INTR_VEC_DOT then
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				invoke node
			end
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			mem64[stack + frame.type_info] = r0
			count = mem32[r0 + defs.TypeDesc.size]
			count >>= 2
			if count >u 4 then
				goto .bad
			end
			tmp = mem32[item + defs.AstNode.kind]
			other = mem32[r0 + defs.TypeDesc.elem]
			if other == defs.TY_ID_U8 then
				other = mem32[item + defs.AstNode.op]
				if tmp == defs.NK_BINARY then
					goto .byte_value
				elseif tmp == defs.NK_UNARY then
					if other == defs.OP_BITNOT then
						goto .byte_value
					end
				elseif tmp == defs.NK_CALL then
					if other == defs.INTR_VEC_MIN then
						goto .byte_value
					elseif other == defs.INTR_VEC_MAX then
						goto .byte_value
					elseif other >=u defs.INTR_SHUFFLE then
						.byte_value:
						a0 = f
						a1 = mem64[stack + frame.id]
						a2 = 16
						a3 = -1
						invoke _byte_result
						if r0 == 0 then
							goto .done
						end
						a1 = base
						a1 += STACK_HOME
						goto .read
					end
				end
			end
			if tmp == defs.NK_CALL then
				other = mem32[item + defs.AstNode.op]
				if other == defs.INTR_VEC_CTOR then
					other = mem32[r0 + defs.TypeDesc.elem]
					if other == defs.TY_ID_U8 then
						other = mem32[item + defs.AstNode.c]
						if other == 1 then
							a0 = f
							a1 = mem32[item + defs.AstNode.b]
							invoke node
							tmp = mem32[r0 + defs.AstNode.type_id]
							other = mem32[item + defs.AstNode.type_id]
							if tmp == other then
								a0 = f
								a1 = mem32[item + defs.AstNode.b]
								a2 = dest
								a3 = mem64[stack + frame.second]
								invoke value
								goto .done
							end
							a0 = f
							a1 = mem32[item + defs.AstNode.b]
							a2 = dest
							a3 = mem64[stack + frame.second]
							invoke value
							if r0 == 0 then
								goto .done
							end
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_AMP
							a2 = dest
							a3 = 255
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_ri
							a0 = mem64[f + Function.machine]
							a1 = mem64[stack + frame.second]
							a2 = dest
							a3 = mem64[f + Function.line]
							invoke ext_emit.emit_copy
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_SHL
							a2 = mem64[stack + frame.second]
							a3 = 8
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_ri
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_PIPE
							a2 = dest
							a3 = mem64[stack + frame.second]
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_rr
							a0 = mem64[f + Function.machine]
							a1 = mem64[stack + frame.second]
							a2 = dest
							a3 = mem64[f + Function.line]
							invoke ext_emit.emit_copy
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_SHL
							a2 = mem64[stack + frame.second]
							a3 = 16
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_ri
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_PIPE
							a2 = dest
							a3 = mem64[stack + frame.second]
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_rr
							a0 = mem64[f + Function.machine]
							a1 = mem64[stack + frame.second]
							a2 = dest
							a3 = mem64[f + Function.line]
							invoke ext_emit.emit_copy
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_SHL
							a2 = mem64[stack + frame.second]
							a3 = 32
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_ri
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_PIPE
							a2 = dest
							a3 = mem64[stack + frame.second]
							a4 = mem64[f + Function.line]
							invoke ext_emit.emit_alu_rr
							a0 = mem64[f + Function.machine]
							a1 = mem64[stack + frame.second]
							a2 = dest
							a3 = mem64[f + Function.line]
							invoke ext_emit.emit_copy
							r0 = 1
							goto .done
						end
					end
				end
			end
			if tmp == defs.NK_IDENT then
				a0 = f
				a1 = mem32[item + defs.AstNode.d]
				invoke home
				a1 = r0
				goto .read
			elseif tmp == defs.NK_INDEX then
				.load:
				a0 = f
				a1 = item
				a2 = mem64[stack + frame.second]
				a3 = dest
				invoke address
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = mem64[stack + frame.second]
				a2 = dest
				a3 = 8
				a4 = 0
				invoke word_access
				if count >u 2 then
					a0 = f
					a1 = mem64[stack + frame.second]
					a2 = 8
					a3 = mem64[f + Function.line]
					invoke add_offset
					a0 = f
					a1 = mem64[stack + frame.second]
					a2 = a1
					a3 = count
					a3 -= 2
					a3 <<= 2
					a4 = 0
					invoke word_access
				end
				r0 = 1
				goto .done
			elseif tmp == defs.NK_FIELD then
				other = mem32[item + defs.AstNode.op]
				if other == 0 then
					goto .load
				end
				goto .bad
			elseif tmp == defs.NK_UNARY then
				goto .load
			elseif tmp == defs.NK_CALL then
				other = mem32[item + defs.AstNode.op]
				if other == defs.INTR_NONE then
					a0 = f
					a1 = item
					a2 = dest
					invoke _call
					if r0 == 0 then
						goto .done
					end
					if count == 2 then
						goto .done
					end
					tmp = mem64[f + Function.roles]
					a1 = mem8[tmp + sapphire.AR_RETURNS + 1]
					goto .second
				elseif other == defs.INTR_VEC_CTOR then
					a1 = mem64[stack + frame.id]
					tmp = 0
				elseif other >=u defs.INTR_VEC_DOT then
					if other >u defs.INTR_VEC_CLAMP then
						goto .bad
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.b]
					invoke node
					tmp = mem32[r0 + defs.AstNode.next]
					a1 = mem32[item + defs.AstNode.b]
				else
					goto .bad
				end
			elseif tmp == defs.NK_BINARY then
				a1 = mem32[item + defs.AstNode.a]
				tmp = mem32[item + defs.AstNode.b]
			else
				goto .bad
			end
			mem64[stack + frame.rhs] = tmp
			other = base
			other += 16
			if tmp ~= 0 then
				other += 16
			end
			tmp = mem64[f + Function.limit]
			if other >u tmp then
				goto .bad
			end
			mem64[f + Function.top] = other
			a0 = f
			a2 = base
			a3 = count
			invoke _stage_vector
			if r0 == 0 then
				goto .done
			end
			.next_operand:
			a1 = mem64[stack + frame.rhs]
			if a1 ~= 0 then
				a0 = f
				a2 = base
				a2 += 16
				a3 = count
				invoke _stage_vector
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = base
				a2 = 0
				a3 = 0
				invoke _packed_access
				a0 = f
				a1 = base
				a1 += 16
				a2 = 1
				a3 = 0
				invoke _packed_access
				a0 = f
				a1 = item
				a2 = mem64[stack + frame.type_info]
				a3 = mem64[stack + frame.operation]
				if a3 == defs.INTR_VEC_DOT then
					a3 = defs.OP_MUL
				elseif a3 == defs.INTR_VEC_CLAMP then
					a3 = defs.INTR_VEC_MAX
				end
				invoke _packed_op
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = base
				a2 = 0
				a3 = 1
				invoke _packed_access
				tmp = mem64[stack + frame.operation]
				if tmp == defs.INTR_VEC_DOT then
					a0 = f
					a1 = base
					a2 = dest
					a3 = mem64[stack + frame.type_info]
					invoke _dot_sum
					goto .done
				elseif tmp == defs.INTR_VEC_CLAMP then
					a0 = f
					a1 = mem64[stack + frame.rhs]
					invoke node
					tmp = mem32[r0 + defs.AstNode.next]
					mem64[stack + frame.rhs] = tmp
					tmp = defs.INTR_VEC_MIN
					mem64[stack + frame.operation] = tmp
					goto .next_operand
				end
			end
			a1 = base
			a1 += STACK_HOME
			.read:
			item = a1
			a0 = f
			a2 = dest
			a3 = 0
			invoke transfer
			if r0 == 0 then
				goto .done
			end
			if count == 2 then
				goto .done
			end
			a1 = item
			a1 += 8
			.second:
			a0 = f
			a2 = mem64[stack + frame.second]
			a3 = 0
			invoke transfer
			goto .done
			.bad:
			r0 = 0
			.done:
			mem64[f + Function.top] = base
		end
		ret
	end

contract _clamp
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_clamp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
		let machine @ abi.s0, line @ abi.s1, join @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(test: u64[4]), align 16
			machine = mem64[a0 + Function.machine]
			line = a3
			mem64[stack + frame.test + ext.EG_REG] = a1
			mem64[stack + frame.test + ext.EG_RHS_VAL] = a2
			tmp = 1
			mem64[stack + frame.test + ext.EG_RHS_REG] = tmp
			tmp = ext.GK_CMP_UGT
			mem64[stack + frame.test + ext.EG_KIND] = tmp
			a0 = machine
			a1 = line
			invoke ext_emit.new_priv
			join = r0
			a0 = machine
			addr_stack @a1, frame.test
			a2 = join
			a3 = line
			invoke ext_emit.emit_false_branch
			a0 = machine
			a1 = mem64[stack + frame.test + ext.EG_REG]
			a2 = mem64[stack + frame.test + ext.EG_RHS_VAL]
			a3 = line
			invoke ext_emit.emit_copy
			a0 = machine
			a1 = join
			a2 = line
			invoke ext_emit.place_priv
		end
		ret
	end

// A span travels as two successive GP words. Subspans clamp hi to the
// parent's length and lo to hi before computing either result word.
contract _span
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_span:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, length @ abi.s3, base @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, parent: u64), align 16
			f = a0
			item = a1
			dst = a2
			length = a3
			base = mem64[f + Function.top]
			tmp = mem32[item + defs.AstNode.line]
			mem64[stack + frame.line] = tmp
			if length >=u 32 then
				goto .bad
			end
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_IDENT then
				a1 = mem32[item + defs.AstNode.d]
				invoke home
				item = r0
				a0 = f
				a1 = item
				a2 = dst
				a3 = 0
				invoke transfer
				if r0 == 0 then
					goto .done
				end
				a0 = f
				a1 = item
				a1 += 8
				a2 = length
				a3 = 0
				invoke transfer
				goto .done
			elseif tmp == defs.NK_NIL_LIT then
				a1 = dst
				a2 = 0
				a3 = mem64[stack + frame.line]
				invoke immediate
				a0 = f
				a1 = length
				a2 = 0
				a3 = mem64[stack + frame.line]
				invoke immediate
				goto .ok
			elseif tmp == defs.NK_CALL then
				invoke _call
				if r0 == 0 then
					goto .done
				end
				a0 = mem64[f + Function.machine]
				a1 = length
				tmp = mem64[f + Function.roles]
				a2 = mem8[tmp + sapphire.AR_RETURNS + 1]
				a3 = mem64[stack + frame.line]
				invoke ext_emit.emit_copy
				goto .ok
			elseif tmp ~= defs.NK_SPAN_CTOR then
				if tmp ~= defs.NK_SUBSPAN then
					goto .bad
				end
			end
			a1 = mem32[item + defs.AstNode.a]
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			mem64[stack + frame.parent] = tmp
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			a2 = dst
			a3 = length
			if tmp == defs.TY_ARRAY then
				invoke node
				a1 = r0
				a0 = f
				a2 = dst
				a3 = length
				invoke address
			else
				invoke value
			end
			if r0 == 0 then
				goto .done
			end
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_SPAN_CTOR then
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				a2 = length
				a3 = -1
				invoke value
				goto .done
			end
			tmp = base
			tmp += 24
			other = mem64[f + Function.limit]
			if tmp >u other then
				goto .bad
			end
			mem64[f + Function.top] = tmp
			a0 = f
			a1 = base
			a1 += STACK_HOME
			a2 = dst
			a3 = 1
			invoke transfer
			tmp = mem64[stack + frame.parent]
			tmp -= defs.TY_SPAN
			if tmp <=u 1 then
				a0 = f
				a1 = base
				a1 += STACK_HOME + 8
				a2 = length
				a3 = 1
				invoke transfer
			end
			a0 = f
			a1 = mem32[item + defs.AstNode.b]
			a2 = dst
			a3 = length
			invoke value
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME + 16
			a2 = dst
			a3 = 1
			invoke transfer
			a0 = f
			a1 = mem32[item + defs.AstNode.c]
			a2 = length
			a3 = dst
			invoke value
			if r0 == 0 then
				goto .done
			end
			tmp = mem64[stack + frame.parent]
			tmp -= defs.TY_SPAN
			if tmp <=u 1 then
				a0 = f
				a1 = base
				a1 += STACK_HOME + 8
				a2 = dst
				a3 = 0
				invoke transfer
				a0 = f
				a1 = length
				a2 = dst
				a3 = mem64[stack + frame.line]
				invoke _clamp
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME + 16
			a2 = dst
			a3 = 0
			invoke transfer
			a0 = f
			a1 = dst
			a2 = length
			a3 = mem64[stack + frame.line]
			invoke _clamp
			a0 = f
			a1 = defs.OP_SUB
			a2 = length
			a3 = dst
			a4 = mem64[stack + frame.line]
			invoke arithmetic
			a0 = f
			a1 = base
			a1 += STACK_HOME + 16
			a2 = length
			a3 = 1
			invoke transfer
			a0 = f
			a1 = mem32[item + defs.AstNode.type_id]
			invoke representation
			a1 = mem32[r0 + defs.TypeDesc.elem]
			a0 = f
			invoke representation
			a2 = mem32[r0 + defs.TypeDesc.size]
			if a2 ~= 1 then
				a0 = f
				a1 = length
				a3 = mem64[stack + frame.line]
				invoke immediate
				a0 = f
				a1 = defs.OP_MUL
				a2 = dst
				a3 = length
				a4 = mem64[stack + frame.line]
				invoke arithmetic
			end
			a0 = f
			a1 = base
			a1 += STACK_HOME
			a2 = length
			a3 = 0
			invoke transfer
			a0 = f
			a1 = defs.OP_ADD
			a2 = dst
			a3 = length
			a4 = mem64[stack + frame.line]
			invoke arithmetic
			a0 = f
			a1 = base
			a1 += STACK_HOME + 16
			a2 = length
			a3 = 0
			invoke transfer
			goto .done
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
			mem64[f + Function.top] = base
		end
		ret
	end

contract cast_needs_pair
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
cast_needs_pair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let f @ abi.s0, item @ abi.s1, dest @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			f = a0
			item = a1
			a1 = mem32[item + defs.AstNode.type_id]
			invoke representation
			dest = r0
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			invoke node
			a1 = mem32[r0 + defs.AstNode.type_id]
			a0 = f
			invoke representation
			t0 = mem32[dest + defs.TypeDesc.kind]
			if t0 == defs.TY_FLOAT then
				dest = r0
			else
				t0 = mem32[r0 + defs.TypeDesc.kind]
				if t0 ~= defs.TY_FLOAT then
					goto .no
				end
			end
			t0 = mem32[dest + defs.TypeDesc.kind]
			if t0 == defs.TY_UINT then
				t0 = mem32[dest + defs.TypeDesc.size]
				if t0 == 8 then
					r0 = 1
					goto .done
				end
			end
			.no:
			r0 = 0
			.done:
		end
		ret
	end

// Use the signed conversion for the low half and bias the upper half by 2^63.
contract _unsigned_cast
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_unsigned_cast:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let f @ abi.s0, dst @ abi.s1, spare @ abi.s2, line @ abi.s3, op @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(test: u64[4], low: u64, join: u64), align 16
			f = a0
			dst = a1
			spare = a2
			line = a3
			op = a4
			a0 = mem64[f + Function.machine]
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.low] = r0
			a0 = mem64[f + Function.machine]
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.join] = r0
			if op >=u ext.FPOP_F32_TO_I64 then
				// Clamp negative values and NaNs to zero before comparing positive IEEE bits.
				a0 = f
				a1 = spare
				a2 = 0
				a3 = line
				invoke immediate
				a0 = mem64[f + Function.machine]
				a1 = dst
				a2 = dst
				a3 = spare
				a4 = ext.FPOP_F32_MAX
				if op == ext.FPOP_F64_TO_I64 then
					a4 = ext.FPOP_F64_MAX
				end
				a5 = line
				invoke ext_emit.emit_fpop
				a0 = f
				a1 = spare
				movi @a2, 0x5f000000
				if op == ext.FPOP_F64_TO_I64 then
					movi @a2, 0x43e0000000000000
				end
				a3 = line
				invoke immediate
				tmp = ext.GK_CMP_UGE
				mem64[stack + frame.test + ext.EG_KIND] = tmp
				tmp = 1
				mem64[stack + frame.test + ext.EG_RHS_REG] = tmp
				mem64[stack + frame.test + ext.EG_RHS_VAL] = spare
			else
				a0 = f
				a1 = spare
				a2 = 0
				a3 = line
				invoke immediate
				tmp = ext.GK_CMP_SLT
				mem64[stack + frame.test + ext.EG_KIND] = tmp
				tmp = 1
				mem64[stack + frame.test + ext.EG_RHS_REG] = tmp
				mem64[stack + frame.test + ext.EG_RHS_VAL] = spare
			end
			mem64[stack + frame.test + ext.EG_REG] = dst
			a0 = mem64[f + Function.machine]
			addr_stack @a1, frame.test
			a2 = mem64[stack + frame.low]
			a3 = line
			invoke ext_emit.emit_false_branch
			if op >=u ext.FPOP_F32_TO_I64 then
				a0 = mem64[f + Function.machine]
				a1 = dst
				a2 = dst
				a3 = spare
				a4 = ext.FPOP_F32_SUB
				if op == ext.FPOP_F64_TO_I64 then
					a4 = ext.FPOP_F64_SUB
				end
				a5 = line
				invoke ext_emit.emit_fpop
			else
				// Sticky low bit avoids double rounding when the high bit is set.
				a0 = mem64[f + Function.machine]
				a1 = spare
				a2 = dst
				a3 = line
				invoke ext_emit.emit_copy
				a0 = mem64[f + Function.machine]
				a1 = sapphire.TOK_AMP
				a2 = spare
				a3 = 1
				a4 = line
				invoke ext_emit.emit_alu_ri
				a0 = mem64[f + Function.machine]
				a1 = sapphire.TOK_SHR
				a2 = dst
				a3 = 1
				a4 = line
				invoke ext_emit.emit_alu_ri
				a0 = mem64[f + Function.machine]
				a1 = sapphire.TOK_PIPE
				a2 = dst
				a3 = spare
				a4 = line
				invoke ext_emit.emit_alu_rr
			end
			a0 = mem64[f + Function.machine]
			a1 = dst
			a2 = dst
			a3 = spare
			a4 = op
			a5 = line
			invoke ext_emit.emit_fpop
			if op >=u ext.FPOP_F32_TO_I64 then
				a0 = f
				a1 = spare
				movi @a2, 0x8000000000000000
				a3 = line
				invoke immediate
				a0 = mem64[f + Function.machine]
				a1 = sapphire.TOK_PIPE
				a2 = dst
				a3 = spare
				a4 = line
				invoke ext_emit.emit_alu_rr
			else
				a0 = mem64[f + Function.machine]
				a1 = dst
				a2 = dst
				a3 = dst
				a4 = ext.FPOP_F32_ADD
				if op == ext.FPOP_I64_TO_F64 then
					a4 = ext.FPOP_F64_ADD
				end
				a5 = line
				invoke ext_emit.emit_fpop
			end
			a0 = mem64[f + Function.machine]
			a1 = mem64[stack + frame.join]
			a2 = line
			invoke ext_emit.emit_jump_priv
			a0 = mem64[f + Function.machine]
			a1 = mem64[stack + frame.low]
			a2 = line
			invoke ext_emit.place_priv
			a0 = mem64[f + Function.machine]
			a1 = dst
			a2 = dst
			a3 = spare
			a4 = op
			a5 = line
			invoke ext_emit.emit_fpop
			a0 = mem64[f + Function.machine]
			a1 = mem64[stack + frame.join]
			a2 = line
			invoke ext_emit.place_priv
		end
		ret
	end

// value(Function*, expression id, dst, spare or -1). A missing spare means
// that the other temporary holds a live operand of the enclosing expression.
contract value
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
value:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, item @ abi.s1, dst @ abi.s2, spare @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(id: u64, no: u64, join: u64, result_type: u64), align 16
			f = a0
			dst = a2
			spare = a3
			if dst >=u 32 then
				goto .bad
			end
			mem64[stack + frame.id] = a1
			invoke node
			item = r0
			line = mem32[item + defs.AstNode.line]
			a0 = f
			a1 = mem32[item + defs.AstNode.type_id]
			invoke representation
			tmp = mem32[r0 + defs.TypeDesc.kind]
			mem64[stack + frame.result_type] = r0
			other = mem32[item + defs.AstNode.kind]
			if other == defs.NK_CALL then
				other = mem32[item + defs.AstNode.op]
				if other == defs.INTR_VEC_DOT then
					goto .vector
				elseif other == defs.INTR_NONE then
					a0 = f
					a1 = item
					invoke inline_result
					if r0 ~= 0 then
						a1 = r0
						a0 = f
						a2 = dst
						a3 = spare
						invoke value
						goto .done
					end
					tmp = mem64[stack + frame.result_type]
					tmp = mem32[tmp + defs.TypeDesc.kind]
				end
			end
			if tmp == defs.TY_VEC then
				.vector:
				if spare <s 0 then
					goto .preserve
				end
				a0 = f
				a1 = mem64[stack + frame.id]
				a2 = dst
				a3 = spare
				invoke _vector
				goto .done
			elseif tmp == defs.TY_SPAN then
				goto .span
			elseif tmp == defs.TY_CONST_SPAN then
				.span:
				a0 = f
				a1 = item
				a2 = dst
				a3 = spare
				invoke _span
				goto .done
			elseif tmp >u defs.TY_NIL then
				if tmp ~= defs.TY_FN then
					goto .bad
				end
			end
			tmp = mem32[item + defs.AstNode.kind]
			if spare <s 0 then
				match tmp
					when defs.NK_BINARY then
						other = mem64[stack + frame.result_type]
						other = mem32[other + defs.TypeDesc.kind]
						if other == defs.TY_UINT then
							goto .chk_bin_imm_p
						elseif other == defs.TY_INT then
							.chk_bin_imm_p:
							other = mem32[item + defs.AstNode.op]
							if other == defs.OP_SHL then
								goto .chk_bin_rhs_p
							elseif other == defs.OP_SHR then
								goto .chk_bin_rhs_p
							elseif other == defs.OP_ADD then
								goto .chk_bin_rhs_p
							elseif other == defs.OP_SUB then
								goto .chk_bin_rhs_p
							elseif other == defs.OP_BITAND then
								goto .chk_bin_rhs_p
							elseif other == defs.OP_BITOR then
								goto .chk_bin_rhs_p
							elseif other == defs.OP_BITXOR then
								.chk_bin_rhs_p:
								a0 = f
								a1 = mem32[item + defs.AstNode.b]
								invoke const_int
								if r0 ~= 0 then
									a1 := r1
									other = mem32[item + defs.AstNode.op]
									if other == defs.OP_SHL then
										if a1 <u 64 then
											tmp = defs.NK_BINARY
											goto .no_preserve
										end
									elseif other == defs.OP_SHR then
										if a1 <u 64 then
											tmp = defs.NK_BINARY
											goto .no_preserve
										end
									elseif other == defs.OP_ADD then
										if a1 <=u 4095 then
											tmp = defs.NK_BINARY
											goto .no_preserve
										end
									elseif other == defs.OP_SUB then
										if a1 <=u 4095 then
											tmp = defs.NK_BINARY
											goto .no_preserve
										end
									else
										// Bitwise logical immediate: contiguous 1-bit run in (0, 4095]
										if a1 ~= 0 then
											if a1 <=u 4095 then
												tmp = a1
												tmp -= 1
												tmp |= a1
												a1 = tmp
												a1 += 1
												a1 &= tmp
												if a1 == 0 then
													tmp = defs.NK_BINARY
													goto .no_preserve
												end
											end
										end
									end
								end
							end
						end
						goto .preserve
					when defs.NK_INDEX then
						a0 = f
						a1 = mem32[item + defs.AstNode.b]
						invoke const_int
						if r0 ~= 0 then
							tmp = defs.NK_INDEX
							goto .no_preserve
						end
						goto .preserve
					when defs.NK_CALL, defs.NK_METHOD_CALL goto .preserve
					when defs.NK_CAST then
						a0 = f
						a1 = item
						invoke cast_needs_pair
						if r0 ~= 0 then
							goto .preserve
						end
						tmp = defs.NK_CAST
					when defs.NK_UNARY then
						other = mem32[item + defs.AstNode.op]
						if other == defs.OP_NOT then
							goto .preserve
						elseif other == defs.OP_NEG then
							other = mem64[stack + frame.result_type]
							other = mem32[other + defs.TypeDesc.kind]
							if other == defs.TY_FLOAT then
								goto .preserve
							end
						end
				end
				.no_preserve:
			end
			match tmp
				when defs.NK_CALL, defs.NK_METHOD_CALL then
					a0 = f
					a1 = item
					a2 = dst
					invoke _call
					goto .done
				when defs.NK_STR_LIT then
					a0 = f
					a1 = item
					invoke _string
					goto .symbol_address
				when defs.NK_FLOAT_LIT then
					tmp = mem64[stack + frame.result_type]
					tmp = mem32[tmp + defs.TypeDesc.size]
					if tmp == 4 then
						a2 = mem32[item + defs.AstNode.a]
						goto .constant
					end
					goto .literal
				when defs.NK_INT_LIT, defs.NK_BOOL_LIT, defs.NK_NIL_LIT, defs.NK_SIZEOF, defs.NK_ALIGNOF, defs.NK_OFFSETOF, defs.NK_ENUM_DOT goto .literal
				when defs.NK_IDENT then
					a0 = f
					a1 = mem32[item + defs.AstNode.d]
					invoke symbol
					tmp = mem32[r0 + defs.Sym.kind]
					if tmp == defs.SYMK_FUNC then
						goto .function_address
					elseif tmp == defs.SYMK_IMPORT_FUNC then
						goto .function_address
					elseif tmp == defs.SYMK_CONST then
						a2 = mem64[r0 + defs.Sym.val]
						goto .constant
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.d]
					invoke home
					a1 = r0
					a0 = f
					a2 = dst
					a3 = 0
					invoke transfer
					if r0 == 0 then
						goto .done
					end
					// External callers may leave the upper bits of narrow arguments unspecified.
					a1 = mem64[stack + frame.result_type]
					tmp = mem32[a1 + defs.TypeDesc.kind]
					if tmp == defs.TY_INT then
						goto .normalize
					elseif tmp == defs.TY_UINT then
						goto .normalize
					end
					goto .done
				when defs.NK_FIELD then
					tmp = mem32[item + defs.AstNode.op]
					if tmp == 1 then
						if spare <s 0 then
							goto .preserve
						end
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						a2 = dst
						a3 = spare
						invoke value
						if r0 == 0 then
							goto .done
						end
						tmp = mem64[item + defs.AstNode.val]
						tmp >>= 4
						tmp &= 15
						if tmp >u 3 then
							goto .bad
						end
						if tmp >=u 2 then
							a0 = mem64[f + Function.machine]
							a1 = dst
							a2 = spare
							a3 = line
							invoke ext_emit.emit_copy
						end
						tmp = mem64[item + defs.AstNode.val]
						tmp &= 16
						if tmp ~= 0 then
							a0 = mem64[f + Function.machine]
							a1 = sapphire.TOK_SHR
							a2 = dst
							a3 = 32
							a4 = line
							invoke ext_emit.emit_alu_ri
						end
						goto .normalize
					end
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					invoke is_span
					if r0 ~= 0 then
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						invoke node
						tmp = mem32[r0 + defs.AstNode.kind]
						if tmp == defs.NK_IDENT then
							a1 = mem32[r0 + defs.AstNode.d]
							a0 = f
							invoke home
							a1 = mem64[item + defs.AstNode.val]
							a1 += r0
							a0 = f
							a2 = dst
							a3 = 0
							invoke transfer
							goto .done
						end
						if spare <s 0 then
							goto .preserve
						end
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						a2 = dst
						a3 = spare
						invoke value
						if r0 == 0 then
							goto .done
						end
						tmp = mem64[item + defs.AstNode.val]
						if tmp == 0 then
							goto .ok
						end
						a0 = mem64[f + Function.machine]
						a1 = dst
						a2 = spare
						a3 = line
						invoke ext_emit.emit_copy
						goto .ok
					end
					a1 = mem32[item + defs.AstNode.d]
					if a1 ~= 0 then
						a0 = f
						invoke symbol
						tmp = mem32[r0 + defs.Sym.kind]
						if tmp == defs.SYMK_CONST then
							goto .literal
						elseif tmp == defs.SYMK_ENUM_VAR then
							goto .literal
						elseif tmp == defs.SYMK_FUNC then
							goto .function_address
						elseif tmp == defs.SYMK_IMPORT_FUNC then
							goto .function_address
						elseif tmp == defs.SYMK_SH_EMIT then
							// Build "<base>.<field>\0" and look up in current Sapphire module
							mem64[stack + frame.result_type] = r0
							a0 = mem64[r0 + defs.Sym.name_len]
							tmp = mem64[item + defs.AstNode.len]
							a0 += tmp
							a0 += 2
							invoke sys.alloc
							a2 = r0 // out_buf
							a3 = mem64[stack + frame.result_type]
							a0 = mem64[a3 + defs.Sym.name_ptr]
							a1 = mem64[a3 + defs.Sym.name_len]
							tmp = 0
							while tmp <u a1 do
								other:32 = mem8[a0 + tmp]
								mem8[a2 + tmp] = other:32
								tmp += 1
							end
							other = '.'
							mem8[a2 + tmp] = other:32
							tmp += 1
							a0 = mem64[item + defs.AstNode.ptr]
							a1 = mem64[item + defs.AstNode.len]
							a3 = 0
							while a3 <u a1 do
								other:32 = mem8[a0 + a3]
								mem8[a2 + tmp] = other:32
								tmp += 1
								a3 += 1
							end
							other = 0
							mem8[a2 + tmp] = other:32
							a1 := a2
							a0 = mem64[f + Function.machine]
							a0 = mem64[a0 + ext.EC_MOD]
							invoke core.find_ordinary_sym
							if r0 >=s 0 then
								a0 := r0
								invoke core.sym_ptr
								a2 = mem64[r0 + sapphire.SM_ADDR]
								if a2 ~= 0 then
									a2 = mem64[a2 + sapphire.EX_LO]
									goto .constant
								end
							end
						end
					end
					goto .load
				when defs.NK_INDEX goto .load
				when defs.NK_UNARY then
					tmp = mem32[item + defs.AstNode.op]
					if tmp == defs.OP_DEREF then
						goto .load
					elseif tmp == defs.OP_NOT then
						goto .boolean
					elseif tmp == defs.OP_ADDR then
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						invoke node
						a1 = r0
						a0 = f
						a2 = dst
						a3 = spare
						invoke address
						goto .done
					end
				when defs.NK_BINARY then
					tmp = mem32[item + defs.AstNode.op]
					if tmp >=u defs.OP_EQ then
						if tmp <=u defs.OP_OR then
							goto .boolean
						end
					end
					if spare >=s 0 then
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						invoke node
						tmp = mem32[r0 + defs.AstNode.kind]
						if tmp == defs.NK_IDENT then
							a1 = mem32[r0 + defs.AstNode.d]
							a0 = f
							invoke symbol
							tmp = mem32[r0 + defs.Sym.kind]
							if tmp ~= defs.SYMK_FUNC then
								if tmp ~= defs.SYMK_IMPORT_FUNC then
									if tmp ~= defs.SYMK_CONST then
										a0 = f
										a1 = mem32[item + defs.AstNode.a]
										invoke node
										a1 = mem32[r0 + defs.AstNode.d]
										a0 = f
										invoke home
										if r0 == dst then
											goto .operand
										end
										if r0 == spare then
											goto .operand
										end
									end
								end
							end
							goto .try_rhs_first
						elseif tmp == defs.NK_INT_LIT then
							.try_rhs_first:
							a0 = f
							a1 = mem32[item + defs.AstNode.b]
							invoke node
							tmp = mem32[r0 + defs.AstNode.kind]
							if tmp ~= defs.NK_IDENT then
								if tmp ~= defs.NK_INT_LIT then
									a0 = f
									a1 = mem32[item + defs.AstNode.b]
									invoke const_int
									if r0 == 0 then
										a0 = f
										a1 = mem32[item + defs.AstNode.b]
										invoke expr_has_call
										if r0 == 0 then
											a0 = f
											a1 = mem32[item + defs.AstNode.b]
											a2 = spare
											a3 = dst
											invoke value
											if r0 == 0 then
												goto .done
											end
											a0 = f
											a1 = mem32[item + defs.AstNode.a]
											a2 = dst
											a3 = -1
											invoke value
											if r0 == 0 then
												goto .done
											end
											goto .bin_apply
										end
									end
								end
							end
						end
					end
				when defs.NK_CAST goto .operand
				else
					goto .bad
			end
			.operand:
			a0 = f
			a1 = mem32[item + defs.AstNode.a]
			a2 = dst
			a3 = spare
			invoke value
			if r0 == 0 then
				goto .done
			end
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_BINARY then
				// Fast immediate path for constant shifts (0..63) and small add/sub (0..4095):
				// avoids scratch-register spills and x86-64 push/pop rcx on constant shifts.
				other = mem64[stack + frame.result_type]
				tmp = mem32[other + defs.TypeDesc.kind]
				if tmp == defs.TY_UINT then
					goto .try_imm_bin
				elseif tmp == defs.TY_INT then
					.try_imm_bin:
					a1 = mem32[item + defs.AstNode.op]
					if a1 == defs.OP_SHL then
						goto .chk_imm_rhs
					elseif a1 == defs.OP_SHR then
						goto .chk_imm_rhs
					elseif a1 == defs.OP_ADD then
						goto .chk_imm_rhs
					elseif a1 == defs.OP_SUB then
						goto .chk_imm_rhs
					elseif a1 == defs.OP_BITAND then
						goto .chk_imm_rhs
					elseif a1 == defs.OP_BITOR then
						goto .chk_imm_rhs
					elseif a1 == defs.OP_BITXOR then
						.chk_imm_rhs:
						a0 = f
						a1 = mem32[item + defs.AstNode.b]
						invoke const_int
						if r0 ~= 0 then
							a3 := r1
							a1 = mem32[item + defs.AstNode.op]
							if a1 == defs.OP_SHL then
								if a3 <u 64 then
									if a3 == 0 then
										goto .normalize
									end
									a0 = mem64[f + Function.machine]
									a1 = sapphire.TOK_SHL
									a2 = dst
									a4 = line
									invoke ext_emit.emit_alu_ri
									goto .normalize
								end
							elseif a1 == defs.OP_SHR then
								if a3 <u 64 then
									if a3 == 0 then
										goto .normalize
									end
									a1 = sapphire.TOK_SHR
									other = mem64[stack + frame.result_type]
									tmp = mem32[other + defs.TypeDesc.kind]
									if tmp == defs.TY_INT then
										a1 = sapphire.TOK_ASHREQ
									end
									a0 = mem64[f + Function.machine]
									a2 = dst
									a4 = line
									invoke ext_emit.emit_alu_ri
									goto .normalize
								end
							elseif a1 == defs.OP_ADD then
								if a3 <=u 4095 then
									if a3 == 0 then
										goto .normalize
									end
									a0 = mem64[f + Function.machine]
									a1 = sapphire.TOK_PLUS
									a2 = dst
									a4 = line
									invoke ext_emit.emit_alu_ri
									goto .normalize
								end
							elseif a1 == defs.OP_SUB then
								if a3 <=u 4095 then
									if a3 == 0 then
										goto .normalize
									end
									a0 = mem64[f + Function.machine]
									a1 = sapphire.TOK_MINUS
									a2 = dst
									a4 = line
									invoke ext_emit.emit_alu_ri
									goto .normalize
								end
							else
								// Bitwise logical immediate: contiguous 1-bit run in (0, 4095]
								if a3 ~= 0 then
									if a3 <=u 4095 then
										tmp = a3
										tmp -= 1
										tmp |= a3
										other = tmp
										other += 1
										other &= tmp
										if other == 0 then
											if a1 == defs.OP_BITAND then
												a1 = sapphire.TOK_AMP
											elseif a1 == defs.OP_BITOR then
												a1 = sapphire.TOK_PIPE
											else
												a1 = sapphire.TOK_TILDE
											end
											a0 = mem64[f + Function.machine]
											a2 = dst
											a4 = line
											invoke ext_emit.emit_alu_ri
											goto .normalize
										end
									end
								end
							end
						end
					end
				end
				a0 = f
				a1 = mem32[item + defs.AstNode.b]
				a2 = spare
				a3 = -1
				tmp = mem64[f + Function.first]
				other = mem64[f + Function.second]
				if dst ~= tmp then
					if dst ~= other then
						if spare == tmp then
							a3 = other
						elseif spare == other then
							a3 = tmp
						end
					end
				end
				invoke value
				if r0 == 0 then
					goto .done
				end
				.bin_apply:
				other = mem64[stack + frame.result_type]
				tmp = mem32[other + defs.TypeDesc.kind]
				a1 = mem32[item + defs.AstNode.op]
				if tmp == defs.TY_FLOAT then
					a4 = ext.FPOP_F32_ADD
					tmp = mem32[other + defs.TypeDesc.size]
					if tmp == 8 then
						a4 = ext.FPOP_F64_ADD
					end
					if a1 == defs.OP_DIV then
						a4 += 3
					elseif a1 <=u defs.OP_MUL then
						a1 -= defs.OP_ADD
						a4 += a1
					else
						goto .bad
					end
					goto .float_op
				elseif a1 >=u defs.OP_DIV then
					a0 = f
					a1 = item
					a2 = dst
					a3 = spare
					invoke divide
					if r0 == 0 then
						goto .done
					end
					goto .normalize
				elseif a1 == defs.OP_SHR then
					if tmp == defs.TY_INT then
						a0 = mem64[f + Function.machine]
						a1 = sapphire.TOK_ASHREQ
						a2 = dst
						a3 = spare
						a4 = line
						invoke ext_emit.emit_shift_reg
						goto .normalize
					end
				end
				a0 = f
				a2 = dst
				a3 = spare
				a4 = line
				invoke arithmetic
				if r0 == 0 then
					goto .done
				end
			elseif tmp == defs.NK_CAST then
				a0 = f
				a1 = mem32[item + defs.AstNode.a]
				invoke node
				a1 = mem32[r0 + defs.AstNode.type_id]
				a0 = f
				invoke representation
				tmp = mem32[r0 + defs.TypeDesc.kind]
				other = mem64[stack + frame.result_type]
				a1 = mem32[other + defs.TypeDesc.kind]
				if tmp == defs.TY_FLOAT then
					tmp = mem32[r0 + defs.TypeDesc.size]
					if a1 == defs.TY_FLOAT then
						other = mem32[other + defs.TypeDesc.size]
						if tmp == other then
							goto .ok
						end
						a4 = ext.FPOP_F32_TO_F64
						if tmp == 8 then
							a4 = ext.FPOP_F64_TO_F32
						end
						goto .float_op
					end
					a4 = ext.FPOP_F32_TO_I64
					if tmp == 8 then
						a4 = ext.FPOP_F64_TO_I64
					end
					if a1 == defs.TY_UINT then
						tmp = mem32[other + defs.TypeDesc.size]
						if tmp == 8 then
							goto .unsigned_cast
						end
					end
					goto .float_op
				elseif a1 == defs.TY_FLOAT then
					a4 = ext.FPOP_I64_TO_F32
					a1 = tmp
					tmp = mem32[other + defs.TypeDesc.size]
					if tmp == 8 then
						a4 = ext.FPOP_I64_TO_F64
					end
					if a1 == defs.TY_UINT then
						tmp = mem32[r0 + defs.TypeDesc.size]
						if tmp == 8 then
							goto .unsigned_cast
						end
					end
					goto .float_op
				end
			elseif tmp == defs.NK_UNARY then
				other = mem64[stack + frame.result_type]
				tmp = mem32[other + defs.TypeDesc.kind]
				if tmp == defs.TY_FLOAT then
					if spare >=u 32 then
						goto .bad
					end
					tmp = mem32[other + defs.TypeDesc.size]
					movi @a2, 0x80000000
					if tmp == 8 then
						a2 <<= 32
					end
					a0 = f
					a1 = spare
					a3 = line
					invoke immediate
					a0 = f
					a1 = defs.OP_BITXOR
					a2 = dst
					a3 = spare
					a4 = line
					invoke arithmetic
					goto .done
				end
				a0 = mem64[f + Function.machine]
				tmp = mem32[item + defs.AstNode.op]
				a1 = sapphire.TOK_MINUS
				if tmp == defs.OP_BITNOT then
					a1 = sapphire.TOK_TILDE
				end
				a2 = dst
				a3 = line
				invoke ext_emit.emit_unary
			end
			goto .normalize
			.unsigned_cast:
			a0 = f
			a1 = dst
			a2 = spare
			a3 = line
			invoke _unsigned_cast
			goto .ok
			.float_op:
			a0 = mem64[f + Function.machine]
			a1 = dst
			a2 = dst
			a3 = spare
			a5 = line
			invoke ext_emit.emit_fpop
			.normalize:
			a0 = f
			a1 = mem64[stack + frame.result_type]
			a2 = dst
			a3 = line
			invoke normalize
			goto .ok
			.load:
			a0 = f
			a1 = item
			a2 = dst
			a3 = spare
			invoke address
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = item
			a2 = dst
			a3 = dst
			a4 = 0
			invoke memory
			goto .done
			.boolean:
			if spare >=u 32 then
				goto .bad
			end
			// Branchless integer comparison-to-value: cmp + setcc + movzx (x86-64) / cmp + cset (AArch64).
			tmp = mem32[item + defs.AstNode.kind]
			if tmp == defs.NK_BINARY then
				tmp = mem32[item + defs.AstNode.op]
				if tmp >=u defs.OP_EQ then
					if tmp <=u defs.OP_GE then
						a0 = f
						a1 = mem32[item + defs.AstNode.a]
						invoke node
						a1 = mem32[r0 + defs.AstNode.type_id]
						a0 = f
						invoke representation
						other = mem32[r0 + defs.TypeDesc.kind]
						if other ~= defs.TY_FLOAT then
							if other ~= defs.TY_VEC then
								mem64[stack + frame.no] = other
								a0 = f
								a1 = mem32[item + defs.AstNode.a]
								invoke node
								tmp = mem32[r0 + defs.AstNode.kind]
								if tmp == defs.NK_IDENT then
									a1 = mem32[r0 + defs.AstNode.d]
									a0 = f
									invoke stable_slot
									if r0 ~= 0 then
										a0 = f
										a1 = mem32[item + defs.AstNode.a]
										invoke node
										a1 = mem32[r0 + defs.AstNode.d]
										a0 = f
										invoke home
										if r0 ~= dst then
											if r0 ~= spare then
												a0 = f
												a1 = mem32[item + defs.AstNode.b]
												a2 = spare
												a3 = dst
												invoke value
												if r0 == 0 then
													goto .done
												end
												a0 = f
												a1 = mem32[item + defs.AstNode.a]
												a2 = dst
												a3 = -1
												invoke value
												if r0 == 0 then
													goto .done
												end
												goto .bool_cmp
											end
										end
									end
								end
								a0 = f
								a1 = mem32[item + defs.AstNode.a]
								a2 = dst
								a3 = spare
								invoke value
								if r0 == 0 then
									goto .done
								end
								a0 = f
								a1 = mem32[item + defs.AstNode.b]
								a2 = spare
								a3 = -1
								invoke value
								if r0 == 0 then
									goto .done
								end
								.bool_cmp:
								a0 = f
								a1 = dst
								a2 = spare
								a3 = mem32[item + defs.AstNode.op]
								a3 -= defs.OP_EQ
								other = mem64[stack + frame.no]
								if other == defs.TY_INT then
									if a3 >=u 2 then
										a3 += 4
									end
								end
								invoke _emit_cmp_set
								goto .ok
							end
						end
					end
				end
			elseif tmp == defs.NK_UNARY then
				tmp = mem32[item + defs.AstNode.op]
				if tmp == defs.OP_NOT then
					a0 = f
					a1 = mem32[item + defs.AstNode.a]
					a2 = dst
					a3 = spare
					invoke value
					if r0 == 0 then
						goto .done
					end
					a0 = f
					a1 = spare
					a2 = 0
					a3 = line
					invoke immediate
					a0 = f
					a1 = dst
					a2 = spare
					a3 = 0 // EQ (dst == 0)
					invoke _emit_cmp_set
					goto .ok
				end
			end
			a0 = mem64[f + Function.machine]
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.no] = r0
			a0 = mem64[f + Function.machine]
			a1 = line
			invoke ext_emit.new_priv
			mem64[stack + frame.join] = r0
			a0 = f
			a1 = mem64[stack + frame.id]
			a2 = mem64[stack + frame.no]
			a3 = 0
			invoke condition
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = dst
			a2 = 1
			a3 = line
			invoke immediate
			a0 = mem64[f + Function.machine]
			a1 = mem64[stack + frame.join]
			a2 = line
			invoke ext_emit.emit_jump_priv
			a0 = mem64[f + Function.machine]
			a1 = mem64[stack + frame.no]
			a2 = line
			invoke ext_emit.place_priv
			a0 = f
			a1 = dst
			a2 = 0
			a3 = line
			invoke immediate
			a0 = mem64[f + Function.machine]
			a1 = mem64[stack + frame.join]
			a2 = line
			invoke ext_emit.place_priv
			goto .ok
			.function_address:
			a0 = f
			a1 = item
			invoke _target
			mem64[stack + frame.join] = r0
			a0 = f
			a1 = mem32[item + defs.AstNode.d]
			invoke symbol
			// Both undefined and interposable C definitions need a GOT load in shared objects.
			tmp = mem32[r0 + defs.Sym.flags]
			other = mem32[r0 + defs.Sym.kind]
			if other == defs.SYMK_FUNC then
				other = mem64[f + Function.context]
				other = mem64[other + direct_lower.DirectCtx.object_root]
				if other ~= 0 then
					tmp &= defs.SFLG_EXTERN_C | defs.SFLG_EXPORT_C
					goto .address_kind
				end
			end
			tmp &= defs.SFLG_EXTERN_C
		.address_kind:
			r0 = mem64[stack + frame.join]
			if tmp ~= 0 then
				tmp = mem64[state + sapphire.ST_ABI]
				if tmp == sapphire.ABI_WIN64_X64 then
					goto .symbol_address
				elseif tmp == sapphire.ABI_WIN64_A64 then
					goto .symbol_address
				end
				a0 = sapphire.EXPR_RELOC
				a1 = line
				a2 = mem64[f + Function.machine]
				a2 = mem64[a2 + ext.EC_FILE]
				invoke expr.make_node
				tmp = mem64[stack + frame.join]
				mem64[r0 + sapphire.EX_A] = tmp
				tmp = mem64[state + sapphire.ST_ARCH]
				if tmp == sapphire.ARCH_AARCH64 then
					tmp = sapphire.RELOC_OP_GOT
				else
					tmp = sapphire.RELOC_OP_GOTPCREL
				end
				mem32[r0 + sapphire.EX_OP] = tmp:32
			end
			.symbol_address:
			a1 = r0
			a0 = f
			a2 = dst
			a3 = line
			invoke symbol_address
			goto .done
			.preserve:
			spare = mem64[f + Function.first]
			if spare == dst then
				spare = mem64[f + Function.second]
			end
			line = mem64[f + Function.top]
			tmp = mem64[f + Function.limit]
			if line >=u tmp then
				goto .bad
			end
			tmp = line
			tmp += 8
			mem64[f + Function.top] = tmp
			a0 = f
			a1 = line
			a1 += STACK_HOME
			a2 = spare
			a3 = 1
			invoke transfer
			a0 = f
			a1 = mem64[stack + frame.id]
			a2 = dst
			a3 = spare
			invoke value
			mem64[f + Function.top] = line
			if r0 == 0 then
				goto .done
			end
			a0 = f
			a1 = line
			a1 += STACK_HOME
			a2 = spare
			a3 = 0
			invoke transfer
			goto .done
			.literal:
			a2 = mem64[item + defs.AstNode.val]
			.constant:
			a0 = f
			a1 = dst
			a3 = line
			invoke immediate
			.ok:
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

// Branchless integer comparison-to-value:
// _emit_cmp_set(a0=Function*, a1=dst_lhs, a2=rhs, a3=cond_idx(0..9))
// cond_idx: 0=EQ, 1=NE, 2=ULT, 3=ULE, 4=UGT, 5=UGE, 6=SLT, 7=SLE, 8=SGT, 9=SGE
contract _emit_cmp_set
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_emit_cmp_set:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, tmp @ abi.t0
		let machine @ abi.s0, dst @ abi.s1, rhs @ abi.s2, cond @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
			machine = mem64[a0 + Function.machine]
			line = mem64[a0 + Function.line]
			dst = a1
			rhs = a2
			cond = a3
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp ~= sapphire.ARCH_AARCH64 then
				// x86-64: cmp dst64, rhs64 ; setcc dst8 ; movzx dst32, dst8
				a0 = machine
				addr.near @a1, ext.ext_mn_cmp
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = dst
				a3 = line
				invoke ext_emit.xop_reg
				a0 = mem64[stack + frame.insn]
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				a1 = x86_enc.XR_GP64
				a2 = rhs
				a3 = line
				invoke ext_emit.xop_reg
				a0 = machine
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt

				match cond
					when 0 then
						addr.near @a1, _mn_sete
					when 1 then
						addr.near @a1, _mn_setne
					when 2 then
						addr.near @a1, _mn_setb
					when 3 then
						addr.near @a1, _mn_setbe
					when 4 then
						addr.near @a1, _mn_seta
					when 5 then
						addr.near @a1, _mn_setae
					when 6 then
						addr.near @a1, _mn_setl
					when 7 then
						addr.near @a1, _mn_setle
					when 8 then
						addr.near @a1, _mn_setg
					else
						addr.near @a1, _mn_setge
				end
				a0 = machine
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_x86
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP8
				a2 = dst
				a3 = line
				invoke ext_emit.xop_reg
				a0 = machine
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt

				a0 = machine
				a1 = dst
				a2 = dst
				a3 = 8
				a4 = 0
				a5 = line
				invoke ext_emit.emit_extend
			else
				// AArch64: cmp x<dst>, x<rhs> ; cset w<dst>, <cond>
				a0 = machine
				addr.near @a1, ext.ext_mn_cmp
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = rhs
				a3 = line
				invoke ext_emit.aop_reg
				a0 = machine
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt

				a0 = machine
				addr.near @a1, ext.ext_mn_cset
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				mem64[stack + frame.insn] = r0
				a0 := r0
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_W
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = mem64[stack + frame.insn]
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				tmp = ext.EXT_A64_AOP_COND
				mem16[a0 + a64_enc.AO_KIND] = tmp:32
				addr.near @a1, _a64_cond_map
				tmp = mem8[a1 + cond]
				mem16[a0 + a64_enc.AO_A] = tmp:32
				mem64[a0 + a64_enc.AO_LINE] = line
				a0 = machine
				a1 = mem64[stack + frame.insn]
				a2 = line
				invoke ext_emit.emit_stmt
			end
		end
		ret
	end
_mn_sete:  byte "sete", 0
_mn_setne: byte "setne", 0
_mn_setb:  byte "setb", 0
_mn_setbe: byte "setbe", 0
_mn_seta:  byte "seta", 0
_mn_setae: byte "setae", 0
_mn_setl:  byte "setl", 0
_mn_setle: byte "setle", 0
_mn_setg:  byte "setg", 0
_mn_setge: byte "setge", 0
// EQ(0), NE(1), ULT(3=lo), ULE(9=ls), UGT(8=hi), UGE(2=hs), SLT(11=lt), SLE(13=le), SGT(12=gt), SGE(10=ge)
_a64_cond_map: byte 0, 1, 3, 9, 8, 2, 11, 13, 12, 10
