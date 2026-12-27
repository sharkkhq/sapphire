// src/compiler/ir/regalloc.asm — Liveness, deterministic allocation and frame planning.

contract _set
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
contract _edge
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _touch
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_net 0
end
contract _touch_live
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _summarize
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _role
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.ret0, abi.t0, flags
	stack_net 0
end
contract _register
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _op_name
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, flags
	stack_net 0
end
contract _spill
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract resolve_parallel_copies
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract allocate_func
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
// _set(bitmap,id,mode): 0 clear, 1 set, 2 test, 3 add (return 1 when changed).
_set:
	do
		let bitmap @ abi.arg0, id @ abi.arg1, mode @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if id <s 0 then
			r0 = 0
			ret
		end
		t0 = id
		t0 >>= 6
		t0 <<= 3
		bitmap += t0
		t1 = id
		t1 &= 63
		t0 = 1
		t0 <<= t1
		id = bitmap
		if mode == 0 then
			t1 = mem64[id]
			t0 = ~t0
			t1 &= t0
			mem64[id] = t1
			r0 = 0
			ret
		end
		t1 = mem64[id]
		if mode == 2 then
			t1 &= t0
			if t1 == 0 then
				r0 = 0
			else
				r0 = 1
			end
			ret
		end
		if mode == 3 then
			r0 = t1
			r0 &= t0
			if r0 ~= 0 then
				r0 = 0
				ret
			end
			r0 = 1
		end
		t1 |= t0
		mem64[id] = t1
		r0 = 1
		ret
	end

align 4
// _edge(fn, pred, succ, out): copy successor live-in, substituting explicit block arguments.
_edge:
	do
		let fn @ abi.s0, pred @ abi.s1, succ @ abi.s2, out @ abi.s3, inp @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(words: u64, id: u64, arg: u64, mask: u64), align 16
			fn = a0
			pred = a1
			succ = a2
			out = a3
			if succ <s 0 then
				goto .done
			end
			// The caller places the input set after the output set in the same arena slab.
			inp = mem64[fn + ir_builder.IrFunc.alloc_plan]
			t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
			t0 += 63
			t0 >>= 6
			mem64[stack + frame.words] = t0
			t0 <<= 3
			t0 *= succ
			inp += t0
			t0 = 0
			mem64[stack + frame.id] = t0
			while inp ~= 0 do
				t0 = mem64[stack + frame.id]
				t1 = mem64[stack + frame.words]
				if t0 >=u t1 then
					break
				end
				t1 = t0
				t1 <<= 3
				t1 += inp
				t1 = mem64[t1]
				mem64[stack + frame.mask] = t1
				if t1 ~= 0 then
					t1 = out
					t0 <<= 3
					t1 += t0
					a0 = mem64[t1]
					a1 = mem64[stack + frame.mask]
					a0 |= a1
					mem64[t1] = a0
				end
				t0 = mem64[stack + frame.id]
				t0 += 1
				mem64[stack + frame.id] = t0
			end
			// Remove target parameters only when this edge supplies a value.
			t0 = 0
			mem64[stack + frame.id] = t0
			while inp ~= 0 do
				t0 = mem64[stack + frame.id]
				t1:32 = mem32[fn + ir_builder.IrFunc.barg_len]
				if t0 >=u t1 then
					break
				end
				t1 = ir_builder.IrBlockArg.SIZE
				t1 *= t0
				a0 = mem64[fn + ir_builder.IrFunc.block_args]
				a0 += t1
				t0:32 = mem32[a0 + ir_builder.IrBlockArg.block_id]
				if t0 == succ then
					t1:32 = mem32[a0 + ir_builder.IrBlockArg.pred_block]
					if t1 == pred then
						t1:32 = mem32[a0 + ir_builder.IrBlockArg.param_val]
						a1 = t1
						a0 = out
						a2 = 0
						invoke _set
						t0 = mem64[stack + frame.id]
						t1 = ir_builder.IrBlockArg.SIZE
						t1 *= t0
						a0 = mem64[fn + ir_builder.IrFunc.block_args]
						a0 += t1
						t1:32 = mem32[a0 + ir_builder.IrBlockArg.arg_val]
						a1 = t1
						a0 = out
						a2 = 1
						invoke _set
					end
				end
				t0 = mem64[stack + frame.id]
				t0 += 1
				mem64[stack + frame.id] = t0
			end
			.done:
		end
		ret
	end

align 4
// Include an instruction or edge endpoint in the value's interval.
_touch:
	do
		let fn @ abi.arg0, id @ abi.arg1, index @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		t0 = ir_builder.IrVal.SIZE
		t0 *= id
		fn = mem64[fn + ir_builder.IrFunc.vals]
		fn += t0
		t0:32 = mem32[fn + ir_builder.IrVal.first_use]
		if index <u t0 then
			mem32[fn + ir_builder.IrVal.first_use] = index:32
		end
		t1:32 = mem32[fn + ir_builder.IrVal.last_use]
		t1 = sext32(t1)
		if index >s t1 then
			mem32[fn + ir_builder.IrVal.last_use] = index:32
		end
		ret
	end

align 4
// Include a block boundary in the intervals of just the values live there.
_touch_live:
	do
		let fn @ abi.s0, bitmap @ abi.s1, position @ abi.s2, base @ abi.s3, bits_left @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, tmp @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			fn = a0
			bitmap = a1
			position = a2
			base = 0
			tmp:32 = mem32[fn + ir_builder.IrFunc.val_len]
			while base <u tmp do
				bits_left = mem64[bitmap]
				while bits_left ~= 0 do
					a1 = ctz64(bits_left)
					a1 += base
					a0 = fn
					a2 = position
					invoke _touch
					tmp = bits_left
					tmp -= 1
					bits_left &= tmp
				end
				bitmap += 8
				base += 64
				tmp:32 = mem32[fn + ir_builder.IrFunc.val_len]
			end
		end
		ret
	end

align 4
// _summarize(fn, bitmap, plan, kind): 0 ordinary, 1 call, 2 exact.
_summarize:
	do
		let fn @ abi.s0, bitmap @ abi.s1, plan @ abi.s2, kind @ abi.s3, id @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gp: u64, fp: u64, vec: u64), align 16
			fn = a0
			bitmap = a1
			plan = a2
			kind = a3
			t0 = 0
			mem64[stack + frame.gp] = t0
			mem64[stack + frame.fp] = t0
			mem64[stack + frame.vec] = t0
			id = 0
			while id == id do
				t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
				if id >=u t0 then
					break
				end
				a0 = bitmap
				a1 = id
				a2 = 2
				invoke _set
				if r0 ~= 0 then
					t0 = ir_builder.IrVal.SIZE
					t0 *= id
					a0 = mem64[fn + ir_builder.IrFunc.vals]
					a0 += t0
					t0:32 = mem8[a0 + ir_builder.IrVal.reg_class]
					if t0 == ir_builder.IrRegClass.GP then
						t1 = mem64[stack + frame.gp]
						t1 += 1
						mem64[stack + frame.gp] = t1
					elseif t0 == ir_builder.IrRegClass.FP then
						t1 = mem64[stack + frame.fp]
						t1 += 1
						mem64[stack + frame.fp] = t1
					elseif t0 == ir_builder.IrRegClass.VEC then
						t1 = mem64[stack + frame.vec]
						t1 += 1
						mem64[stack + frame.vec] = t1
					end
					if kind == 1 then
						t0:32 = mem32[a0 + ir_builder.IrVal.flags]
						t0 |= ir_builder.IRVF_CROSSES_CALL
						mem32[a0 + ir_builder.IrVal.flags] = t0:32
					elseif kind == 2 then
						t0:32 = mem32[a0 + ir_builder.IrVal.flags]
						t0 |= ir_builder.IRVF_CROSSES_EXACT
						mem32[a0 + ir_builder.IrVal.flags] = t0:32
					end
				end
				id += 1
			end
			t0 = mem64[stack + frame.gp]
			t1:32 = mem32[plan + ir_builder.IrRegPlan.max_live_gp]
			if t0 >u t1 then
				mem32[plan + ir_builder.IrRegPlan.max_live_gp] = t0:32
			end
			t0 = mem64[stack + frame.fp]
			t1:32 = mem32[plan + ir_builder.IrRegPlan.max_live_fp]
			if t0 >u t1 then
				mem32[plan + ir_builder.IrRegPlan.max_live_fp] = t0:32
			end
			t0 = mem64[stack + frame.vec]
			t1:32 = mem32[plan + ir_builder.IrRegPlan.max_live_vec]
			if t0 >u t1 then
				mem32[plan + ir_builder.IrRegPlan.max_live_vec] = t0:32
			end
		end
		ret
	end

align 4
// _role(abi, role) -> physical GP register, -1 if unsupported, -2 for a Win64 stack arg.
_role:
	do
		let abi_id @ abi.arg0, role @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		if role == semir.RegRole.ARG0 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 0
			elseif abi_id == semir.AbiId.WIN64_X64 then
				r0 = 1
			else
				r0 = 7
			end
			ret
		elseif role == semir.RegRole.ARG1 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 1
			elseif abi_id == semir.AbiId.WIN64_X64 then
				r0 = 2
			else
				r0 = 6
			end
			ret
		elseif role == semir.RegRole.ARG2 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 2
			elseif abi_id == semir.AbiId.WIN64_X64 then
				r0 = 8
			else
				r0 = 2
			end
			ret
		elseif role == semir.RegRole.ARG3 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 3
			elseif abi_id == semir.AbiId.WIN64_X64 then
				r0 = 9
			else
				r0 = 1
			end
			ret
		elseif role == semir.RegRole.ARG4 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 4
			elseif abi_id == semir.AbiId.WIN64_X64 then
				r0 = -2
			else
				r0 = 8
			end
			ret
		elseif role == semir.RegRole.ARG5 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 5
			elseif abi_id == semir.AbiId.WIN64_X64 then
				r0 = -2
			else
				r0 = 9
			end
			ret
		elseif role == semir.RegRole.RET0 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 0
			else
				r0 = 0
			end
			ret
		elseif role == semir.RegRole.RET1 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 1
			else
				r0 = 2
			end
			ret
		elseif role == semir.RegRole.S0 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 19
			elseif abi_id == semir.AbiId.WIN64_X64 then
				r0 = 12
			else
				r0 = 12
			end
			ret
		elseif role == semir.RegRole.S1 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 20
			else
				r0 = 13
			end
			ret
		elseif role == semir.RegRole.S2 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 21
			else
				r0 = 14
			end
			ret
		elseif role == semir.RegRole.S3 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 22
			else
				r0 = 3
			end
			ret
		elseif role == semir.RegRole.S4 then
			if abi_id >=u semir.AbiId.AAPCS64 then
				r0 = 23
			else
				r0 = -1
			end
			ret
		end
		r0 = -1
		ret
	end

align 4
// _register(fn,id,plan,physical) -> 1 if this physical register is free for the value interval.
_register:
	do
		let fn @ abi.arg0, id @ abi.arg1, plan @ abi.arg2, physical @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cursor @ abi.s0, val @ abi.s1, start @ abi.s2, stop @ abi.s3, cls @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if physical <s 0 then
				r0 = 0
				goto .done
			end
			val = mem64[fn + ir_builder.IrFunc.vals]
			t0 = ir_builder.IrVal.SIZE
			t0 *= id
			val += t0
			t0:32 = mem8[val + ir_builder.IrVal.reg_class]
			cls = t0
			if cls == ir_builder.IrRegClass.GP then
				t0 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
				t1 = 1
				t1 <<= physical
				t0 &= t1
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
			end
			start = mem32[val + ir_builder.IrVal.first_use]
			start = sext32(start)
			stop = mem32[val + ir_builder.IrVal.last_use]
			stop = sext32(stop)
			if start <s 0 then
				r0 = 1
				goto .done
			end
			cursor = 0
			while cursor == cursor do
				t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
				if cursor >=u t0 then
					break
				end
				if cursor ~= id then
					t0 = ir_builder.IrVal.SIZE
					t0 *= cursor
					t1 = mem64[fn + ir_builder.IrFunc.vals]
					t1 += t0
					t0:32 = mem8[t1 + ir_builder.IrVal.reg_class]
					if t0 == cls then
						goto .same_class
					end
					if cls >=u ir_builder.IrRegClass.FP then
						if t0 >=u ir_builder.IrRegClass.FP then
							goto .same_class
						end
					end
					goto .next
					.same_class:
						t0 = mem32[t1 + ir_builder.IrVal.home_reg]
						t0 = sext32(t0)
						if t0 == physical then
							t0 = mem32[t1 + ir_builder.IrVal.first_use]
							t0 = sext32(t0)
							if t0 >=s 0 then
								t1 = mem32[t1 + ir_builder.IrVal.last_use]
								t1 = sext32(t1)
								if start == stop then
									if t0 <=u start then
										if t1 >=u start then
											r0 = 0
											goto .done
										end
									end
								elseif t0 == t1 then
									if start <=u t0 then
										if stop >=u t0 then
											r0 = 0
											goto .done
										end
									end
								else
									if t0 <u stop then
										if t1 >u start then
											r0 = 0
											goto .done
										end
									end
								end
							end
						end
				end
				.next:
				cursor += 1
			end
			r0 = 1
			.done:
		end
		ret
	end

align 4
_op_name:
	do
		let op @ abi.arg0, r0 @ abi.ret0
		if op == semir.IrOp.MOV then
			addr.near @r0, _o_mov
		elseif op == semir.IrOp.LOAD then
			addr.near @r0, _o_load
		elseif op == semir.IrOp.STORE then
			addr.near @r0, _o_store
		elseif op == semir.IrOp.CALL then
			addr.near @r0, _o_call
		elseif op == semir.IrOp.CALL_IND then
			addr.near @r0, _o_call
		elseif op == semir.IrOp.RET then
			addr.near @r0, _o_ret
		else
			addr.near @r0, _o_value
		end
		ret
	end

align 4
// _spill(fn,plan,id,reason)
_spill:
	do
		let fn @ abi.s0, plan @ abi.s1, id @ abi.s2, reason @ abi.s3, val @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(align: u64, size: u64), align 16
			fn = a0
			plan = a1
			id = a2
			reason = a3
			val = mem64[fn + ir_builder.IrFunc.vals]
			t0 = ir_builder.IrVal.SIZE
			t0 *= id
			val += t0
			t0 = mem32[val + ir_builder.IrVal.spill_slot]
			t0 = sext32(t0)
			if t0 >=s 0 then
				goto .done
			end
			t0:32 = mem16[val + ir_builder.IrVal.width]
			if t0 == 256 then
				t0 = 32
			elseif t0 == 128 then
				t0 = 16
			else
				t0 = 8
			end
			mem64[stack + frame.align] = t0
			mem64[stack + frame.size] = t0
			t0:32 = mem32[plan + ir_builder.IrRegPlan.locals_bytes]
			t1:32 = mem32[plan + ir_builder.IrRegPlan.spill_bytes]
			t0 += t1
			t1 = mem64[stack + frame.align]
			t1 -= 1
			t0 += t1
			t1 = ~t1
			t0 &= t1
			mem32[val + ir_builder.IrVal.spill_slot] = t0:32
			t1 = mem64[stack + frame.size]
			t0 += t1
			t1:32 = mem32[plan + ir_builder.IrRegPlan.locals_bytes]
			t0 -= t1
			mem32[plan + ir_builder.IrRegPlan.spill_bytes] = t0:32
			t0:32 = mem32[plan + ir_builder.IrRegPlan.spill_count]
			t0 += 1
			mem32[plan + ir_builder.IrRegPlan.spill_count] = t0:32
			t0 = -1
			mem32[val + ir_builder.IrVal.home_reg] = t0:32
			t0:32 = mem32[plan + ir_builder.IrRegPlan.spill_reason]
			if t0 == ir_builder.IrSpillReason.NONE then
				mem32[plan + ir_builder.IrRegPlan.spill_reason] = reason:32
				mem32[plan + ir_builder.IrRegPlan.spill_val_id] = id:32
				t0:32 = mem32[val + ir_builder.IrVal.origin_idx]
				mem32[plan + ir_builder.IrRegPlan.spill_origin_idx] = t0:32
				t0 = mem64[val + ir_builder.IrVal.name_ptr]
				mem64[plan + ir_builder.IrRegPlan.spill_name] = t0
				t0 = -1
				t1 = mem32[val + ir_builder.IrVal.def_inst]
				t1 = sext32(t1)
				if t1 >=s 0 then
					a0:32 = mem32[fn + ir_builder.IrFunc.inst_len]
					if t1 <u a0 then
						a0 = ir_builder.IrInst.SIZE
						a0 *= t1
						t0 = mem64[fn + ir_builder.IrFunc.insts]
						t0 += a0
						t0:32 = mem16[t0 + ir_builder.IrInst.op]
					end
				end
				a0 = t0
				invoke _op_name
				mem64[plan + ir_builder.IrRegPlan.spill_op] = r0
			end
			.done:
		end
		ret
	end

align 4
// The output is also temporary scratch: each copy records its scheduling order in its high word.
resolve_parallel_copies:
	do
		let src @ abi.s0, dst @ abi.s1, count @ abi.s2, scratch @ abi.s3, out @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i: u64, j: u64, next: u64, order: u64, extra: u64, found: u64, pos: u64, total: u64, old: u64, best: u64), align 16
			src = a0
			dst = a1
			count = a2
			scratch = a3
			out = a4
			r0 = 0
			if count == 0 then
				goto .done
			end
			if src == 0 then
				goto .done
			end
			if dst == 0 then
				goto .done
			end
			if out == 0 then
				goto .done
			end
			t0 = 0
			mem64[stack + frame.i] = t0
			mem64[stack + frame.extra] = t0
			mem64[stack + frame.order] = t0
			while count ~= 0 do
				t0 = mem64[stack + frame.i]
				if t0 >=u count then
					break
				end
				t0 <<= 3
				t0 += out
				movi @a2, 0
				mem64[t0] = a2
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
			end
			// A scratch register that is itself a source is not safe to use.
			if scratch >=s 0 then
				t0 = 0
				mem64[stack + frame.i] = t0
				while count ~= 0 do
					t0 = mem64[stack + frame.i]
					if t0 >=u count then
						break
					end
					t0 <<= 1
					t0 += src
					t1:32 = mem16[t0]
					if t1 == scratch then
						scratch = -1
						break
					end
					t0 = mem64[stack + frame.i]
					t0 += 1
					mem64[stack + frame.i] = t0
				end
			end
			// Repeatedly emit copies whose destination is not a still-live source.
			while count ~= 0 do
				t0 = 0
				mem64[stack + frame.found] = t0
				mem64[stack + frame.i] = t0
				while count ~= 0 do
					t0 = mem64[stack + frame.i]
					if t0 >=u count then
						break
					end
					t0 <<= 3
					t0 += out
					t1:32 = mem32[t0 + 4]
					if t1 == 0 then
						t0 = mem64[stack + frame.i]
						t0 <<= 1
						t1 = src
						t1 += t0
						t1:32 = mem16[t1]
						a0 = dst
						a0 += t0
						a0:32 = mem16[a0]
						if t1 == a0 then
							t0 = mem64[stack + frame.i]
							t0 <<= 3
							t0 += out
							movi @a1, 0xffffffff
							mem32[t0 + 4] = a1:32
							movi @a2, 1
							mem64[stack + frame.found] = a2
						else
							movi @a2, 0
							mem64[stack + frame.j] = a2
							movi @a2, 0
							mem64[stack + frame.next] = a2
							while count ~= 0 do
								t0 = mem64[stack + frame.j]
								if t0 >=u count then
									break
								end
								t0 <<= 3
								t0 += out
								t0:32 = mem32[t0 + 4]
								if t0 == 0 then
									t0 = mem64[stack + frame.j]
									t0 <<= 1
									t0 += src
									t0:32 = mem16[t0]
									if t0 == a0 then
										movi @a2, 1
										mem64[stack + frame.next] = a2
										break
									end
								end
								t0 = mem64[stack + frame.j]
								t0 += 1
								mem64[stack + frame.j] = t0
							end
							t0 = mem64[stack + frame.next]
							if t0 == 0 then
								t0 = mem64[stack + frame.order]
								t0 += 1
								mem64[stack + frame.order] = t0
								a1 = mem64[stack + frame.i]
								a1 <<= 3
								a1 += out
								mem16[a1] = t1:32
								mem16[a1 + 2] = a0:32
								mem32[a1 + 4] = t0:32
								movi @a2, 1
								mem64[stack + frame.found] = a2
							end
						end
					end
					t0 = mem64[stack + frame.i]
					t0 += 1
					mem64[stack + frame.i] = t0
				end
				t0 = mem64[stack + frame.found]
				if t0 == 0 then
					break
				end
			end
			// The remaining graph consists of cycles (and duplicate destinations, handled conservatively).
			movi @a2, 0
			mem64[stack + frame.i] = a2
			while count ~= 0 do
				t0 = mem64[stack + frame.i]
				if t0 >=u count then
					break
				end
				t0 <<= 3
				t0 += out
				t1:32 = mem32[t0 + 4]
				if t1 == 0 then
					t0 = mem64[stack + frame.i]
					mem64[stack + frame.j] = t0
					if scratch >=s 0 then
						t0 = mem64[stack + frame.i]
						t0 <<= 1
						t0 += dst
						t1:32 = mem16[t0]
						t0 = mem64[stack + frame.order]
						t0 += 1
						mem64[stack + frame.order] = t0
						a0 = mem64[stack + frame.extra]
						a0 += count
						a0 <<= 3
						a0 += out
						mem16[a0] = t1:32
						mem16[a0 + 2] = scratch:32
						mem32[a0 + 4] = t0:32
						t0 = mem64[stack + frame.extra]
						t0 += 1
						mem64[stack + frame.extra] = t0
					end
					while count ~= 0 do
						t0 = mem64[stack + frame.j]
						t0 <<= 3
						t0 += out
						t1:32 = mem32[t0 + 4]
						if t1 ~= 0 then
							break
						end
						t0 = mem64[stack + frame.j]
						t0 <<= 1
						t1 = src
						t1 += t0
						t1:32 = mem16[t1]
						a0 = dst
						a0 += t0
						a0:32 = mem16[a0]
						movi @a2, -1
						mem64[stack + frame.next] = a2
						movi @a2, 0
						mem64[stack + frame.pos] = a2
						while count ~= 0 do
							t0 = mem64[stack + frame.pos]
							if t0 >=u count then
								break
							end
							t0 <<= 3
							t0 += out
							t0:32 = mem32[t0 + 4]
							if t0 == 0 then
								t0 = mem64[stack + frame.pos]
								t0 <<= 1
								t0 += dst
								t0:32 = mem16[t0]
								if t0 == t1 then
									t0 = mem64[stack + frame.pos]
									mem64[stack + frame.next] = t0
									break
								end
							end
							t0 = mem64[stack + frame.pos]
							t0 += 1
							mem64[stack + frame.pos] = t0
						end
						a1 = mem64[stack + frame.j]
						a1 <<= 3
						a1 += out
						a3 = mem64[stack + frame.next]
						if a3 <s 0 then
							if scratch <s 0 then
								// The preceding swaps already carried the first destination here.
								movi @a2, 0xffffffff
								mem32[a1 + 4] = a2:32
								break
							end
							t1 = scratch
						end
						t0 = mem64[stack + frame.order]
						t0 += 1
						mem64[stack + frame.order] = t0
						if scratch <s 0 then
							movi @a2, 0x80000000
							t0 |= a2
						end
						mem16[a1] = t1:32
						mem16[a1 + 2] = a0:32
						mem32[a1 + 4] = t0:32
						if a3 <s 0 then
							break
						end
						mem64[stack + frame.j] = a3
					end
				end
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
			end
			// Sort scheduled records by order, then compact; the sentinel marks self/implicit copies.
			t0 = count
			t1 = mem64[stack + frame.extra]
			t0 += t1
			mem64[stack + frame.total] = t0
			movi @a2, 0
			mem64[stack + frame.i] = a2
			while count ~= 0 do
				t0 = mem64[stack + frame.i]
				t1 = mem64[stack + frame.total]
				if t0 >=u t1 then
					break
				end
				mem64[stack + frame.best] = t0
				mem64[stack + frame.j] = t0
				while count ~= 0 do
					t0 = mem64[stack + frame.j]
					t1 = mem64[stack + frame.total]
					if t0 >=u t1 then
						break
					end
					t0 <<= 3
					t0 += out
					t0:32 = mem32[t0 + 4]
					movi @a0, 0x7fffffff
					t0 &= a0
					if t0 == 0 then
						movi @t0, 0x7fffffff
					end
					t1 = mem64[stack + frame.best]
					t1 <<= 3
					t1 += out
					t1:32 = mem32[t1 + 4]
					t1 &= a0
					if t1 == 0 then
						movi @t1, 0x7fffffff
					end
					if t0 <u t1 then
						t0 = mem64[stack + frame.j]
						mem64[stack + frame.best] = t0
					end
					t0 = mem64[stack + frame.j]
					t0 += 1
					mem64[stack + frame.j] = t0
				end
				t0 = mem64[stack + frame.i]
				t0 <<= 3
				t0 += out
				t1 = mem64[stack + frame.best]
				t1 <<= 3
				t1 += out
				a0 = mem64[t0]
				a1 = mem64[t1]
				mem64[t0] = a1
				mem64[t1] = a0
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
			end
			movi @a2, 0
			mem64[stack + frame.i] = a2
			movi @a2, 0
			mem64[stack + frame.pos] = a2
			while count ~= 0 do
				t0 = mem64[stack + frame.i]
				t1 = mem64[stack + frame.total]
				if t0 >=u t1 then
					break
				end
				t0 <<= 3
				t0 += out
				t1:32 = mem32[t0 + 4]
				movi @a0, 0xffffffff
				if t1 ~= a0 then
					if t1 ~= 0 then
						movi @a0, 0x80000000
						a1 = t1
						a1 &= a0
						if a1 == 0 then
							a1 = 0
						else
							a1 = 1
						end
						mem16[t0 + 4] = a1:32
						movi @a2, 0
						mem16[t0 + 6] = a2:32
						a0 = mem64[stack + frame.pos]
						a0 <<= 3
						a0 += out
						a1 = mem64[t0]
						mem64[a0] = a1
						a0 = mem64[stack + frame.pos]
						a0 += 1
						mem64[stack + frame.pos] = a0
					end
				end
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
			end
			r0 = mem64[stack + frame.pos]
			.done:
		end
		ret
	end

align 4
allocate_func:
	do
		let fn @ abi.s0, plan @ abi.s1, index @ abi.s2, ptr @ abi.s3, words @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(live: u64, out: u64, nblocks: u64, nvals: u64, head: u64, tail: u64, field: u64, changed: u64, reg: u64, cls: u64, flags: u64, abi_id: u64, saved: u64, mask: u64, reason: u64, role: u64, spill: u64, inst: u64, previous: u64), align 16
			fn = a0
			plan = a1
			if fn == 0 then
				r0 = 0
				goto .done
			end
			if plan == 0 then
				r0 = 0
				goto .done
			end
			t0 = 0
			while t0 <u ir_builder.IrRegPlan.SIZE do
				movi @a2, 0
				mem64[plan + t0] = a2
				t0 += 8
			end
			t0 = -1
			mem32[plan + ir_builder.IrRegPlan.spill_val_id] = t0:32
			a0 = fn
			a1 = 0
			invoke ir_verify.verify_func
			if r0 == 0 then
				goto .done
			end
			t0:32 = mem32[fn + ir_builder.IrFunc.frame_req_bytes]
			mem32[plan + ir_builder.IrRegPlan.locals_bytes] = t0:32
			t0:32 = mem32[fn + ir_builder.IrFunc.abi_id]
			mem64[stack + frame.abi_id] = t0
			if t0 >=u semir.AbiId.AAPCS64 then
				t1 = t0
				t0 = 1
				t0 <<= 28
				if t1 == semir.AbiId.DARWIN_A64 then
					goto .reserve_platform
				elseif t1 == semir.AbiId.WIN64_A64 then
					.reserve_platform:
					t1 = 1
					t1 <<= 18
					t0 |= t1
				end
			else
				t0 = 1
				t0 <<= 15
			end
			mem64[plan + ir_builder.IrRegPlan.pin_mask] = t0
			t0:32 = mem32[fn + ir_builder.IrFunc.call_effects]
			mem32[plan + ir_builder.IrRegPlan.call_effects] = t0:32
			t0:32 = mem32[fn + ir_builder.IrFunc.block_len]
			mem64[stack + frame.nblocks] = t0
			t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
			mem64[stack + frame.nvals] = t0
			if t0 == 0 then
				words = 1
			else
				words = t0
				words += 63
				words >>= 6
			end
			t0 = words
			t0 <<= 3
			mem64[stack + frame.mask] = t0
			t0 = mem64[stack + frame.nblocks]
			t0 *= words
			t0 <<= 4
			t1 = words
			t1 <<= 3
			t0 += t1
			a0 = t0
			invoke sys.alloc
			if r0 == 0 then
				goto .done
			end
			mem64[stack + frame.live] = r0
			t0 = mem64[stack + frame.nblocks]
			t0 *= words
			t0 <<= 3
			t0 += r0
			mem64[stack + frame.out] = t0
			t1 = mem64[stack + frame.nblocks]
			t1 *= words
			t1 <<= 3
			t0 += t1
			mem64[stack + frame.previous] = t0
			index = 0
			while index == index do
				t0 = mem64[stack + frame.nvals]
				if index >=u t0 then
					break
				end
				t0 = ir_builder.IrVal.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.vals]
				ptr += t0
				t0 = -1
				mem32[ptr + ir_builder.IrVal.home_reg] = t0:32
				mem32[ptr + ir_builder.IrVal.spill_slot] = t0:32
				mem32[ptr + ir_builder.IrVal.first_use] = t0:32
				mem32[ptr + ir_builder.IrVal.last_use] = t0:32
				t0:32 = mem32[ptr + ir_builder.IrVal.flags]
				movi @a2, ir_builder.IRVF_CROSSES_CALL | ir_builder.IRVF_CROSSES_EXACT | ir_builder.IRVF_DEAD
				a2 = ~a2
				t0 &= a2
				mem32[ptr + ir_builder.IrVal.flags] = t0:32
				index += 1
			end
			// Iterative backward dataflow, with separate live-in and live-out bitsets per block.
			while index == index do
				movi @a2, 0
				mem64[stack + frame.changed] = a2
				index = mem64[stack + frame.nblocks]
				while index ~= 0 do
					index -= 1
					t0 = ir_builder.IrBlock.SIZE
					t0 *= index
					ptr = mem64[fn + ir_builder.IrFunc.blocks]
					ptr += t0
					t0 = mem64[stack + frame.out]
					t1 = mem64[stack + frame.mask]
					t1 *= index
					t0 += t1
					mem64[stack + frame.tail] = t0
					a2 = 0
					while a2 <u words do
						t1 = a2
						t1 <<= 3
						t0 = mem64[stack + frame.tail]
						t0 += t1
						movi @a3, 0
						mem64[t0] = a3
						a2 += 1
					end
					t0 = mem64[stack + frame.live]
					mem64[fn + ir_builder.IrFunc.alloc_plan] = t0
					a0 = fn
					a1 = index
					a2 = mem32[ptr + ir_builder.IrBlock.succ0]
					a2 = sext32(a2)
					a3 = mem64[stack + frame.tail]
					invoke _edge
					a0 = fn
					a1 = index
					a2 = mem32[ptr + ir_builder.IrBlock.succ1]
					a2 = sext32(a2)
					a3 = mem64[stack + frame.tail]
					invoke _edge
					t0 = mem64[stack + frame.live]
					t1 = mem64[stack + frame.mask]
					t1 *= index
					t0 += t1
					mem64[stack + frame.head] = t0
					a2 = 0
					while a2 <u words do
						t1 = a2
						t1 <<= 3
						t0 = mem64[stack + frame.head]
						t0 += t1
						a0 = mem64[t0]
						t0 = mem64[stack + frame.previous]
						t0 += t1
						mem64[t0] = a0
						t0 = mem64[stack + frame.tail]
						t0 += t1
						a0 = mem64[t0]
						t0 = mem64[stack + frame.head]
						t0 += t1
						mem64[t0] = a0
						a2 += 1
					end
					t0:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
					t1:32 = mem32[ptr + ir_builder.IrBlock.inst_count]
					t0 += t1
					mem64[stack + frame.inst] = t0
					while index == index do
						t0 = mem64[stack + frame.inst]
						t1:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
						if t0 <=u t1 then
							break
						end
						t0 -= 1
						mem64[stack + frame.inst] = t0
						t1 = ir_builder.IrInst.SIZE
						t1 *= t0
						t0 = mem64[fn + ir_builder.IrFunc.insts]
						t0 += t1
						mem64[stack + frame.field] = t0
						a0 = mem64[stack + frame.head]
						a1 = mem32[t0 + ir_builder.IrInst.dst]
						a1 = sext32(a1)
						a2 = 0
						invoke _set
						t0 = mem64[stack + frame.field]
						a0 = mem64[stack + frame.head]
						a1 = mem32[t0 + ir_builder.IrInst.src0]
						a1 = sext32(a1)
						a2 = 3
						invoke _set
												t0 = mem64[stack + frame.field]
						a0 = mem64[stack + frame.head]
						a1 = mem32[t0 + ir_builder.IrInst.src1]
						a1 = sext32(a1)
						a2 = 3
						invoke _set
												t0 = mem64[stack + frame.field]
						a0 = mem64[stack + frame.head]
						a1 = mem32[t0 + ir_builder.IrInst.src2]
						a1 = sext32(a1)
						a2 = 3
						invoke _set
											end
					a2 = 0
					while a2 <u words do
						t1 = a2
						t1 <<= 3
						t0 = mem64[stack + frame.head]
						t0 += t1
						a0 = mem64[t0]
						t0 = mem64[stack + frame.previous]
						t0 += t1
						t1 = mem64[t0]
						if a0 ~= t1 then
							movi @a3, 1
							mem64[stack + frame.changed] = a3
						end
						a2 += 1
					end
				end
				t0 = mem64[stack + frame.changed]
				if t0 == 0 then
					break
				end
			end
			// Scan instructions once more for interval endpoints, call/exact effects and peak pressure.
			index = 0
			while index == index do
				t0 = mem64[stack + frame.nblocks]
				if index >=u t0 then
					break
				end
				t0 = ir_builder.IrBlock.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.blocks]
				ptr += t0
				t0 = mem64[stack + frame.out]
				t1 = mem64[stack + frame.mask]
				t1 *= index
				t0 += t1
				mem64[stack + frame.tail] = t0
				t0:32 = mem32[ptr + ir_builder.IrBlock.flags]
				t0 &= ir_builder.IRBF_EXACT_ASM
				if t0 ~= 0 then
					a0 = fn
					a1 = mem64[stack + frame.tail]
					a2 = plan
					a3 = 2
					invoke _summarize
				end
				t0:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
				t1:32 = mem32[ptr + ir_builder.IrBlock.inst_count]
				t0 += t1
				mem64[stack + frame.inst] = t0
				// Empty joins propagate liveness but have no instruction position.
				// Live-out extends past the final write, even on a back-edge.
				if t1 ~= 0 then
					a0 = fn
					a1 = mem64[stack + frame.live]
					t0 = mem64[stack + frame.mask]
					t0 *= index
					a1 += t0
					a2:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
					invoke _touch_live
					a0 = fn
					a1 = mem64[stack + frame.tail]
					a2 = mem64[stack + frame.inst]
					invoke _touch_live
				end
				while index == index do
					t0 = mem64[stack + frame.inst]
					t1:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
					if t0 <=u t1 then
						break
					end
					t0 -= 1
					mem64[stack + frame.inst] = t0
					t1 = ir_builder.IrInst.SIZE
					t1 *= t0
					t0 = mem64[fn + ir_builder.IrFunc.insts]
					t0 += t1
					mem64[stack + frame.field] = t0
					t1:32 = mem8[t0 + ir_builder.IrInst.cf_kind]
					if t1 == semir.CfKind.SYSCALL then
						t0:32 = mem32[plan + ir_builder.IrRegPlan.call_effects]
						t0 |= ir_builder.IRCE_SYSCALL
						mem32[plan + ir_builder.IrRegPlan.call_effects] = t0:32
						goto .call_barrier
					elseif t1 == semir.CfKind.CALL then
						goto .call
					elseif t1 == semir.CfKind.CALL_IND then
						.call:
						t0:32 = mem32[plan + ir_builder.IrRegPlan.call_effects]
						movi @a2, ir_builder.IRCE_READS | ir_builder.IRCE_WRITES
						t0 |= a2
						mem32[plan + ir_builder.IrRegPlan.call_effects] = t0:32
						.call_barrier:
						a0 = fn
						a1 = mem64[stack + frame.tail]
						a2 = plan
						a3 = 1
						invoke _summarize
					elseif t1 == semir.CfKind.TRAP then
						t0:32 = mem32[plan + ir_builder.IrRegPlan.call_effects]
						t0 |= ir_builder.IRCE_TRAPS
						mem32[plan + ir_builder.IrRegPlan.call_effects] = t0:32
					end
					t0 = mem64[stack + frame.field]
					t1:32 = mem16[t0 + ir_builder.IrInst.flags]
					t1 &= ir_builder.IRIF_EXACT_BARR
					if t1 ~= 0 then
						a0 = fn
						a1 = mem64[stack + frame.tail]
						a2 = plan
						a3 = 2
						invoke _summarize
						t0:32 = mem32[plan + ir_builder.IrRegPlan.call_effects]
						t0 |= ir_builder.IRCE_EXACT_BARRIER
						mem32[plan + ir_builder.IrRegPlan.call_effects] = t0:32
					end
					t0 = mem64[stack + frame.field]
					t1:32 = mem16[t0 + ir_builder.IrInst.flags]
					t1 &= ir_builder.IRIF_TRAP
					if t1 ~= 0 then
						t0:32 = mem32[plan + ir_builder.IrRegPlan.call_effects]
						t0 |= ir_builder.IRCE_TRAPS
						mem32[plan + ir_builder.IrRegPlan.call_effects] = t0:32
					end
					t0 = ir_builder.IrInst.dst
					mem64[stack + frame.head] = t0
					while index == index do
						t0 = mem64[stack + frame.head]
						if t0 >u ir_builder.IrInst.src2 then
							break
						end
						t1 = mem64[stack + frame.field]
						t1 = mem32[t1 + t0]
						t1 = sext32(t1)
						if t1 >=s 0 then
							t0 = mem64[stack + frame.nvals]
							if t1 <u t0 then
								t0 = mem64[stack + frame.head]
								if t0 == ir_builder.IrInst.dst then
									a0 = mem64[stack + frame.tail]
									mem64[stack + frame.role] = t1
									a1 = t1
									a2 = 0
									invoke _set
								else
									a0 = mem64[stack + frame.tail]
									mem64[stack + frame.role] = t1
									a1 = t1
									a2 = 1
									invoke _set
								end
								a0 = fn
								a1 = mem64[stack + frame.role]
								a2 = mem64[stack + frame.inst]
								invoke _touch
							end
						end
						t0 = mem64[stack + frame.head]
						t0 += 4
						mem64[stack + frame.head] = t0
					end
					a0 = fn
					a1 = mem64[stack + frame.tail]
					a2 = plan
					a3 = 0
					invoke _summarize
				end
				index += 1
			end
			// Edge copies read at the predecessor's last instruction and define at target entry.
			index = 0
			while index == index do
				t0:32 = mem32[fn + ir_builder.IrFunc.barg_len]
				if index >=u t0 then
					break
				end
				t0 = ir_builder.IrBlockArg.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.block_args]
				ptr += t0
				t0:32 = mem32[ptr + ir_builder.IrBlockArg.pred_block]
				t1 = ir_builder.IrBlock.SIZE
				t1 *= t0
				t0 = mem64[fn + ir_builder.IrFunc.blocks]
				t0 += t1
				a2:32 = mem32[t0 + ir_builder.IrBlock.first_inst]
				t1:32 = mem32[t0 + ir_builder.IrBlock.inst_count]
				if t1 ~= 0 then
					a2 += t1
					a2 -= 1
				end
				a0 = fn
				a1:32 = mem32[ptr + ir_builder.IrBlockArg.arg_val]
				invoke _touch
				t0:32 = mem32[ptr + ir_builder.IrBlockArg.block_id]
				t1 = ir_builder.IrBlock.SIZE
				t1 *= t0
				t0 = mem64[fn + ir_builder.IrFunc.blocks]
				t0 += t1
				a0 = fn
				a1:32 = mem32[ptr + ir_builder.IrBlockArg.param_val]
				a2:32 = mem32[t0 + ir_builder.IrBlock.first_inst]
				invoke _touch
				index += 1
			end
			// Preassign ABI roles before general values; overlap is resolved by live interval.
			index = 0
			while index == index do
				t0 = mem64[stack + frame.nvals]
				if index >=u t0 then
					break
				end
				t0 = ir_builder.IrVal.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.vals]
				ptr += t0
				t0:32 = mem32[ptr + ir_builder.IrVal.last_use]
				t0 = sext32(t0)
				if t0 >=s 0 then
					t0:32 = mem32[ptr + ir_builder.IrVal.flags]
					t0 &= ir_builder.IRVF_PARAM
					if t0 ~= 0 then
						goto .live_at_entry
					end
					t0:32 = mem32[ptr + ir_builder.IrVal.def_block]
					t1:32 = mem32[ptr + ir_builder.IrVal.def_inst]
					t0 &= t1
					t0 = sext32(t0)
					t1 = -1
					if t0 == t1 then
						.live_at_entry:
						t0 = 0
						mem32[ptr + ir_builder.IrVal.first_use] = t0:32
					end
				end
				t0:32 = mem32[ptr + ir_builder.IrVal.flags]
				t0 &= ir_builder.IRVF_ADDR_TAKEN
				if t0 ~= 0 then
					goto .fixed_next
				end
				t0:32 = mem8[ptr + ir_builder.IrVal.fixed_role]
				if t0 ~= semir.RegRole.NONE then
					mem64[stack + frame.role] = t0
					a0 = mem64[stack + frame.abi_id]
					a1 = t0
					invoke _role
					mem64[stack + frame.reg] = r0
					t0:32 = mem8[ptr + ir_builder.IrVal.reg_class]
					if t0 >=u ir_builder.IrRegClass.FP then
						t0 = mem64[stack + frame.role]
						if t0 <=u semir.RegRole.ARG5 then
							t0 -= 1
							mem64[stack + frame.reg] = t0
						elseif t0 <=u semir.RegRole.RET1 then
							t0 -= semir.RegRole.RET0
							mem64[stack + frame.reg] = t0
						end
					end
					a2 = -2
					if r0 == a2 then
						t0:32 = mem32[ptr + ir_builder.IrVal.flags]
						t0 |= ir_builder.IRVF_STACK_ARG
						mem32[ptr + ir_builder.IrVal.flags] = t0:32
					elseif r0 >=s 0 then
						// Volatile argument and return roles cannot be homes across a call.
						t0 = mem64[stack + frame.role]
						if t0 <=u semir.RegRole.RET1 then
							t0:32 = mem32[ptr + ir_builder.IrVal.flags]
							t0 &= ir_builder.IRVF_CROSSES_CALL
							if t0 ~= 0 then
								goto .fixed_next
							end
						end
						a0 = fn
						a1 = index
						a2 = plan
						a3 = mem64[stack + frame.reg]
						invoke _register
						if r0 ~= 0 then
							t0 = mem64[stack + frame.reg]
							mem32[ptr + ir_builder.IrVal.home_reg] = t0:32
						else
							a0 = fn
							a1 = plan
							a2 = index
							a3 = ir_builder.IrSpillReason.FIXED_REG_CONFLICT
							invoke _spill
						end
					end
				end
				.fixed_next:
				index += 1
			end
			// General allocation: volatile first, saved for call/exact crossings, then spills.
			index = 0
			while index == index do
				t0 = mem64[stack + frame.nvals]
				if index >=u t0 then
					break
				end
				t0 = ir_builder.IrVal.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.vals]
				ptr += t0
				t0 = mem32[ptr + ir_builder.IrVal.home_reg]
				t0 = sext32(t0)
				if t0 <s 0 then
					t0 = mem32[ptr + ir_builder.IrVal.spill_slot]
				t0 = sext32(t0)
					if t0 <s 0 then
						t0:32 = mem8[ptr + ir_builder.IrVal.reg_class]
						mem64[stack + frame.cls] = t0
						t0:32 = mem32[ptr + ir_builder.IrVal.flags]
						mem64[stack + frame.flags] = t0
						t0 &= ir_builder.IRVF_ADDR_TAKEN
						if t0 ~= 0 then
							t0 = ir_builder.IrSpillReason.ADDRESS_TAKEN
							mem64[stack + frame.reason] = t0
							goto .alloc_spill
						end
						t0:32 = mem8[ptr + ir_builder.IrVal.fixed_role]
						if t0 ~= semir.RegRole.NONE then
							if t0 == semir.RegRole.S5 then
								t0 = ir_builder.IrSpillReason.FIXED_REG_CONFLICT
								mem64[stack + frame.reason] = t0
								goto .alloc_spill
							end
							t0 = mem64[stack + frame.flags]
							t0 &= ir_builder.IRVF_STACK_ARG
							if t0 ~= 0 then
								goto .alloc_next
							end
						end
						movi @a2, 0
						mem64[stack + frame.reg] = a2
						movi @a2, 0
						mem64[stack + frame.saved] = a2
						mem64[stack + frame.spill] = a2
						while index == index do
							t0 = mem64[stack + frame.reg]
							if t0 >=u 32 then
									goto .reg_exhausted
							end
							t0 = mem64[stack + frame.cls]
							if t0 == ir_builder.IrRegClass.GP then
								t0 = mem64[stack + frame.abi_id]
								if t0 >=u semir.AbiId.AAPCS64 then
									a2 = mem64[stack + frame.reg]
									if a2 >=u 28 then
										goto .reg_exhausted
									elseif a2 == 18 then
										t0 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
										t0 >>= 18
										t0 &= 1
										if t0 ~= 0 then
											goto .reg_next
										end
									end
								else
									a2 = mem64[stack + frame.reg]
									if a2 >=u 16 then
										goto .reg_exhausted
									end
								end
							elseif t0 == ir_builder.IrRegClass.FP then
								a2 = mem64[stack + frame.reg]
								if a2 >=u 16 then
										goto .reg_exhausted
								end
							elseif t0 == ir_builder.IrRegClass.VEC then
								a2 = mem64[stack + frame.reg]
								if a2 >=u 16 then
										goto .reg_exhausted
								end
							else
								break
							end
							t0 = mem64[stack + frame.reg]
							if t0 == 4 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 <u semir.AbiId.AAPCS64 then
										goto .reg_next
									end
								end
							end
							if t0 == 5 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 <u semir.AbiId.AAPCS64 then
										goto .reg_next
									end
								end
							end
							if t0 == 15 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 <u semir.AbiId.AAPCS64 then
										goto .reg_next
									end
								end
							end
							if t0 == 10 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									goto .reg_next
								end
							end
							if t0 == 11 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 <u semir.AbiId.AAPCS64 then
										goto .reg_next
									end
								end
							end
							if t0 == 9 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 >=u semir.AbiId.AAPCS64 then
										goto .reg_next
									end
								end
							end
							t0 = mem64[stack + frame.reg]
							if t0 >=u 19 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 >=u semir.AbiId.AAPCS64 then
										movi @a2, 1
										mem64[stack + frame.saved] = a2
									end
								end
							end
							if t0 == 3 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 <u semir.AbiId.AAPCS64 then
										movi @a2, 1
										mem64[stack + frame.saved] = a2
									end
								end
							end
							if t0 == 6 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 == semir.AbiId.WIN64_X64 then
										movi @a2, 1
										mem64[stack + frame.saved] = a2
									end
								end
							end
							if t0 == 7 then
								a2 = mem64[stack + frame.cls]
								if a2 == ir_builder.IrRegClass.GP then
									a2 = mem64[stack + frame.abi_id]
									if a2 == semir.AbiId.WIN64_X64 then
										movi @a2, 1
										mem64[stack + frame.saved] = a2
									end
								end
							end
							if t0 >=u 12 then
								if t0 <=u 14 then
									a2 = mem64[stack + frame.cls]
									if a2 == ir_builder.IrRegClass.GP then
										a2 = mem64[stack + frame.abi_id]
										if a2 <u semir.AbiId.AAPCS64 then
											movi @a2, 1
											mem64[stack + frame.saved] = a2
										end
									end
								end
							end
							if t0 >=u 8 then
								if t0 <=u 15 then
									a2 = mem64[stack + frame.abi_id]
									if a2 >=u semir.AbiId.AAPCS64 then
										a2 = mem64[stack + frame.cls]
										if a2 ~= ir_builder.IrRegClass.GP then
											movi @a2, 1
											mem64[stack + frame.saved] = a2
										end
									end
								end
							end
							if t0 >=u 6 then
								if t0 <=u 15 then
									a2 = mem64[stack + frame.abi_id]
									if a2 == semir.AbiId.WIN64_X64 then
										a2 = mem64[stack + frame.cls]
										if a2 ~= ir_builder.IrRegClass.GP then
											movi @a2, 1
											mem64[stack + frame.saved] = a2
										end
									end
								end
							end
							t0 = mem64[stack + frame.flags]
							movi @a2, ir_builder.IRVF_CROSSES_CALL | ir_builder.IRVF_CROSSES_EXACT
							t0 &= a2
							if t0 ~= 0 then
								t0 = mem64[stack + frame.saved]
								if t0 == 0 then
									goto .reg_next
								end
							else
								t0 = mem64[stack + frame.saved]
								if t0 ~= 0 then
									a2 = mem64[stack + frame.spill]
									if a2 == 0 then
										goto .reg_next
									end
								end
							end
							a0 = fn
							a1 = index
							a2 = plan
							a3 = mem64[stack + frame.reg]
							invoke _register
							if r0 ~= 0 then
								t0 = mem64[stack + frame.reg]
								mem32[ptr + ir_builder.IrVal.home_reg] = t0:32
								goto .alloc_next
							end
							goto .reg_next
							.reg_exhausted:
							t0 = mem64[stack + frame.flags]
							movi @a2, ir_builder.IRVF_CROSSES_CALL | ir_builder.IRVF_CROSSES_EXACT
							t0 &= a2
							if t0 == 0 then
								t0 = mem64[stack + frame.spill]
								if t0 == 0 then
									movi @a2, 1
									mem64[stack + frame.spill] = a2
									movi @a2, 0
									mem64[stack + frame.reg] = a2
									continue
								end
							end
							break
							.reg_next:
							t0 = mem64[stack + frame.reg]
							t0 += 1
							mem64[stack + frame.reg] = t0
							movi @a2, 0
							mem64[stack + frame.saved] = a2
						end
						t0 = ir_builder.IrSpillReason.LIVE_PRESSURE
						mem64[stack + frame.reason] = t0
						t0 = mem64[stack + frame.flags]
						t0 &= ir_builder.IRVF_CROSSES_EXACT
						if t0 ~= 0 then
							t0 = ir_builder.IrSpillReason.EXACT_BARRIER
							mem64[stack + frame.reason] = t0
						else
							t0 = mem64[stack + frame.flags]
							t0 &= ir_builder.IRVF_CROSSES_CALL
							if t0 ~= 0 then
								t0 = ir_builder.IrSpillReason.CALL_CLOBBER
								mem64[stack + frame.reason] = t0
							end
						end
						.alloc_spill:
						a0 = fn
						a1 = plan
						a2 = index
						a3 = mem64[stack + frame.reason]
						invoke _spill
					end
				end
				.alloc_next:
				index += 1
			end
			// Mark callee saves from allocated physical registers and finalize frame exactly once.
			index = 0
			while index == index do
				t0 = mem64[stack + frame.nvals]
				if index >=u t0 then
					break
				end
				t0 = ir_builder.IrVal.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.vals]
				ptr += t0
				t0 = mem32[ptr + ir_builder.IrVal.home_reg]
				t0 = sext32(t0)
				if t0 >=s 0 then
					t1:32 = mem8[ptr + ir_builder.IrVal.reg_class]
					if t1 == ir_builder.IrRegClass.GP then
						a0 = mem64[stack + frame.abi_id]
						if a0 >=u semir.AbiId.AAPCS64 then
							if t0 >=u 19 then
								if t0 <=u 27 then
									goto .save_gp
								end
							end
						else
							if t0 == 3 then
								goto .save_gp
							end
							if t0 >=u 12 then
								if t0 <=u 14 then
									goto .save_gp
								end
							end
							if a0 == semir.AbiId.WIN64_X64 then
								if t0 == 6 then
									goto .save_gp
								elseif t0 == 7 then
									goto .save_gp
								end
							end
						end
						goto .save_next
						.save_gp:
						t1 = 1
						t1 <<= t0
						a0 = mem64[plan + ir_builder.IrRegPlan.saved_gp_mask]
						a0 |= t1
						mem64[plan + ir_builder.IrRegPlan.saved_gp_mask] = a0
					else
						a0 = mem64[stack + frame.abi_id]
						if a0 == semir.AbiId.WIN64_X64 then
							if t0 >=u 6 then
								if t0 <=u 15 then
									goto .save_vec
								end
							end
						elseif a0 >=u semir.AbiId.AAPCS64 then
							if t0 >=u 8 then
								if t0 <=u 15 then
									goto .save_vec
								end
							end
						end
						goto .save_next
						.save_vec:
						t1 = 1
						t1 <<= t0
						a0 = mem64[plan + ir_builder.IrRegPlan.saved_vec_mask]
						a0 |= t1
						mem64[plan + ir_builder.IrRegPlan.saved_vec_mask] = a0
					end
				end
				.save_next:
				index += 1
			end
			t0 = mem64[plan + ir_builder.IrRegPlan.saved_gp_mask]
			t1 = 0
			while t0 ~= 0 do
				t1 += 8
				a0 = t0
				a0 -= 1
				t0 &= a0
			end
			mem64[stack + frame.saved] = t1
			t0 = mem64[plan + ir_builder.IrRegPlan.saved_vec_mask]
			t1 = 0
			while t0 ~= 0 do
				t1 += 8
				a0 = mem64[stack + frame.abi_id]
				if a0 == semir.AbiId.WIN64_X64 then
					t1 += 8
				end
				a0 = t0
				a0 -= 1
				t0 &= a0
			end
			a0 = mem64[stack + frame.saved]
			t0 = a0
			t0 += t1
			t1:32 = mem32[plan + ir_builder.IrRegPlan.locals_bytes]
			t0 += t1
			t1:32 = mem32[plan + ir_builder.IrRegPlan.spill_bytes]
			t0 += t1
			if t0 ~= 0 then
				t0 += 15
				t0 &= ~15
			end
			mem32[plan + ir_builder.IrRegPlan.frame_bytes] = t0:32
			t0:32 = mem32[plan + ir_builder.IrRegPlan.spill_reason]
			if t0 == ir_builder.IrSpillReason.NONE then
				t0 = mem64[plan + ir_builder.IrRegPlan.saved_gp_mask]
				t1 = mem64[plan + ir_builder.IrRegPlan.saved_vec_mask]
				t0 |= t1
				if t0 ~= 0 then
					t0 = ir_builder.IrSpillReason.CALLEE_SAVES
					mem32[plan + ir_builder.IrRegPlan.spill_reason] = t0:32
				end
			end
			t0:32 = mem32[plan + ir_builder.IrRegPlan.max_live_gp]
			if t0 ~= 0 then
				t0 = 2
				mem64[plan + ir_builder.IrRegPlan.live_summary_mask] = t0
			end
			t0:32 = mem32[plan + ir_builder.IrRegPlan.max_live_fp]
			if t0 ~= 0 then
				t0 = mem64[plan + ir_builder.IrRegPlan.live_summary_mask]
				t0 |= 4
				mem64[plan + ir_builder.IrRegPlan.live_summary_mask] = t0
			end
			t0:32 = mem32[plan + ir_builder.IrRegPlan.max_live_vec]
			if t0 ~= 0 then
				t0 = mem64[plan + ir_builder.IrRegPlan.live_summary_mask]
				t0 |= 8
				mem64[plan + ir_builder.IrRegPlan.live_summary_mask] = t0
			end
			t0:32 = mem32[plan + ir_builder.IrRegPlan.call_effects]
			mem32[fn + ir_builder.IrFunc.call_effects] = t0:32
			mem64[fn + ir_builder.IrFunc.alloc_plan] = plan
			t0:32 = mem32[fn + ir_builder.IrFunc.flags]
			t0 |= ir_builder.IRFF_ALLOCATED
			mem32[fn + ir_builder.IrFunc.flags] = t0:32
			r0 = 1
			.done:
		end
		ret
	end

_o_mov: byte "mov", 0
_o_load: byte "load", 0
_o_store: byte "store", 0
_o_call: byte "call", 0
_o_ret: byte "ret", 0
_o_value: byte "value", 0
