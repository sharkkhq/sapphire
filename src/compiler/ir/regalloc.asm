// src/compiler/ir/regalloc.asm — Liveness, deterministic allocation and frame planning.

contract _set
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_net 0
end
contract _edge
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _touch_live
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _summarize
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _set_counted
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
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
contract allocate_verified
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
// _set(bitmap,id,mode): 0 clear, 1 set. Negative operands are absent.
_set:
	do
		let bitmap @ abi.arg0, id @ abi.arg1, mode @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		if id <s 0 then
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
		t1 = mem64[bitmap]
		if mode == 0 then
			t0 = ~t0
			t1 &= t0
		else
			t1 |= t0
		end
		mem64[bitmap] = t1
		ret
	end

align 4
// _edge(fn, pred, succ, out): copy successor live-in, substituting explicit block arguments.
_edge:
	do
		let fn @ abi.s0, pred @ abi.s1, succ @ abi.s2, out @ abi.s3, inp @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		if a2 <s 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(id: u64), align 16
			fn = a0
			pred = a1
			succ = a2
			out = a3
			inp = mem64[fn + ir_builder.IrFunc.alloc_plan]
			t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
			t0 += 63
			t0 >>= 6
			t0 <<= 3
			t1 = t0
			t1 *= succ
			inp += t1
			t1 = 0
			while t1 <u t0 do
				a0 = mem64[inp + t1]
				a1 = mem64[out + t1]
				a0 |= a1
				mem64[out + t1] = a0
				t1 += 8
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
					invoke regalloc_policy.touch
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
// _set_counted(fn, bitmap, id, mode, counts): update pressure only for a bit that changes.
_set_counted:
	do
		let fn @ abi.arg0, bitmap @ abi.arg1, id @ abi.arg2, mode @ abi.arg3, counts @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		if id <s 0 then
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
		t1 = ir_builder.IrVal.SIZE
		t1 *= id
		id = t1
		t1 = mem64[bitmap]
		fn = mem64[fn + ir_builder.IrFunc.vals]
		fn += id
		id = t1
		id &= t0
		if mode == 0 then
			if id == 0 then
				ret
			end
			t0 = ~t0
			t1 &= t0
		else
			if id ~= 0 then
				ret
			end
			t1 |= t0
		end
		mem64[bitmap] = t1
		t0:32 = mem8[fn + ir_builder.IrVal.reg_class]
		if t0 == ir_builder.IrRegClass.GP then
			fn = counts
		elseif t0 == ir_builder.IrRegClass.FP then
			fn = counts
			fn += 8
		elseif t0 == ir_builder.IrRegClass.VEC then
			fn = counts
			fn += 16
		else
			ret
		end
		t0 = mem64[fn]
		if mode == 0 then
			t0 -= 1
		else
			t0 += 1
		end
		mem64[fn] = t0
		ret
	end

align 4
// _summarize(fn, bitmap, plan, kind, counts): 0 ordinary, 1 call, 2 exact, 3 initialize counts.
_summarize:
	do
		let fn @ abi.s0, bitmap @ abi.s1, plan @ abi.s2, kind @ abi.s3, id @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, counts @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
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
			a3:32 = mem32[fn + ir_builder.IrFunc.val_len]
			while id <u a3 do
				a1 = mem64[bitmap]
				while a1 ~= 0 do
					a2 = ctz64(a1)
					a2 += id
					t0 = ir_builder.IrVal.SIZE
					t0 *= a2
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
					t0 = a1
					t0 -= 1
					a1 &= t0
				end
				bitmap += 8
				id += 64
			end
			t0 = mem64[stack + frame.gp]
			if kind == 3 then
				mem64[counts] = t0
				t0 = mem64[stack + frame.fp]
				mem64[counts + 8] = t0
				t0 = mem64[stack + frame.vec]
				mem64[counts + 16] = t0
				goto .done
			end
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
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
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
			a0:32 = mem32[plan + ir_builder.IrRegPlan.locals_bytes]
			a1:32 = mem32[plan + ir_builder.IrRegPlan.spill_bytes]
			a2:32 = mem16[val + ir_builder.IrVal.width]
			invoke regalloc_policy.spill_slot_offset
			mem32[val + ir_builder.IrVal.spill_slot] = r0:32
			mem32[plan + ir_builder.IrRegPlan.spill_bytes] = r1:32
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
// _prepare verifies the graph before computing the frame request. Only that
// byte count changes between verification and allocation.
allocate_verified:
	do
		let fn @ abi.s0, plan @ abi.s1, index @ abi.s2, ptr @ abi.s3, words @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(live: u64, out: u64, nblocks: u64, nvals: u64, head: u64, tail: u64, field: u64, changed: u64, reg: u64, flags: u64, abi_id: u64, volatile_gp: u64, saved_gp: u64, volatile_vec: u64, saved_vec: u64, saved_full_vec: u64, mask: u64, role: u64, inst: u64, previous: u64, updates: u64, first_pass: u64, counts: u64[3]), align 16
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
			t0:32 = mem32[fn + ir_builder.IrFunc.flags]
			t0 &= ir_builder.IRFF_VERIFIED
			if t0 == 0 then
				r0 = 0
				goto .done
			end
			t0 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
			mem64[stack + frame.mask] = t0
			t0 = 0
			while t0 <u ir_builder.IrRegPlan.SIZE do
				movi @a2, 0
				mem64[plan + t0] = a2
				t0 += 8
			end
			t0 = -1
			mem32[plan + ir_builder.IrRegPlan.spill_val_id] = t0:32
			t0:32 = mem32[fn + ir_builder.IrFunc.frame_req_bytes]
			mem32[plan + ir_builder.IrRegPlan.locals_bytes] = t0:32
			t0:32 = mem32[fn + ir_builder.IrFunc.abi_id]
			mem64[stack + frame.abi_id] = t0
			a0 = t0
			invoke regalloc_policy.pin_mask_for_abi
			t0 = mem64[stack + frame.mask]
			r0 |= t0
			mem64[plan + ir_builder.IrRegPlan.pin_mask] = r0
			t0:32 = mem32[fn + ir_builder.IrFunc.call_effects]
			mem32[plan + ir_builder.IrRegPlan.call_effects] = t0:32
			t0:32 = mem32[fn + ir_builder.IrFunc.block_len]
			mem64[stack + frame.nblocks] = t0
			t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
			mem64[stack + frame.nvals] = t0
			a0 = t0
			invoke regalloc_policy.bitmap_word_count
			words = r0
			t0 = words
			t0 <<= 3
			mem64[stack + frame.mask] = t0
			t0 = mem64[stack + frame.nblocks]
			t0 *= words
			t0 <<= 4
			t1 = words
			t1 <<= 3
			t0 += t1
			t1 = mem64[stack + frame.nblocks]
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
			t1 = mem64[stack + frame.mask]
			t0 += t1
			mem64[stack + frame.updates] = t0
			t0 = 1
			mem64[stack + frame.first_pass] = t0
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
					// Between consecutive visits each successor runs exactly once.
					// Its last live-in change is the only input that can affect us.
					t0 = mem64[stack + frame.first_pass]
					if t0 == 0 then
						a2 = mem64[stack + frame.updates]
						t1 = mem32[ptr + ir_builder.IrBlock.succ0]
						t1 = sext32(t1)
						if t1 >=s 0 then
							t0 = mem8[a2 + t1]
						end
						t1 = mem32[ptr + ir_builder.IrBlock.succ1]
						t1 = sext32(t1)
						if t1 >=s 0 then
							t1 = mem8[a2 + t1]
							t0 |= t1
						end
						if t0 == 0 then
							mem8[a2 + index] = t0:32
							continue
						end
					end
					t0 = mem64[stack + frame.out]
					t1 = mem64[stack + frame.mask]
					t1 *= index
					t0 += t1
					mem64[stack + frame.tail] = t0
					a2 = 0
					a3 = 0
					while a2 <u words do
						mem64[t0 + a2 * 8] = a3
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
					t1 = mem64[stack + frame.previous]
					a3 = mem64[stack + frame.tail]
					while a2 <u words do
						a0 = mem64[t0 + a2 * 8]
						mem64[t1 + a2 * 8] = a0
						a0 = mem64[a3 + a2 * 8]
						mem64[t0 + a2 * 8] = a0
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
						a2 = 1
						invoke _set
						t0 = mem64[stack + frame.field]
						a0 = mem64[stack + frame.head]
						a1 = mem32[t0 + ir_builder.IrInst.src1]
						a1 = sext32(a1)
						a2 = 1
						invoke _set
						t0 = mem64[stack + frame.field]
						a0 = mem64[stack + frame.head]
						a1 = mem32[t0 + ir_builder.IrInst.src2]
						a1 = sext32(a1)
						a2 = 1
						invoke _set
					end
					a2 = 0
					a3 = 0
					t0 = mem64[stack + frame.head]
					t1 = mem64[stack + frame.previous]
					while a2 <u words do
						a0 = mem64[t0 + a2 * 8]
						a1 = mem64[t1 + a2 * 8]
						if a0 ~= a1 then
							a3 = 1
							mem64[stack + frame.changed] = a3
							break
						end
						a2 += 1
					end
					t0 = mem64[stack + frame.updates]
					mem8[t0 + index] = a3:32
				end
				t0 = 0
				mem64[stack + frame.first_pass] = t0
				t0 = mem64[stack + frame.changed]
				if t0 == 0 then
					break
				end
			end
			// Scan instructions once more for interval endpoints, call/exact effects and peak pressure.
			// Count live-out once per block, then update pressure only when operand bits change.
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
					a4 = 0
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
					a1 = mem64[stack + frame.tail]
					a2 = plan
					a3 = 3
					addr_stack @a4, frame.counts
					invoke _summarize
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
						a4 = 0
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
						a4 = 0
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
								a0 = fn
								a1 = mem64[stack + frame.tail]
								mem64[stack + frame.role] = t1
								a2 = t1
								t0 = mem64[stack + frame.head]
								if t0 == ir_builder.IrInst.dst then
									a3 = 0
								else
									a3 = 1
								end
								addr_stack @a4, frame.counts
								invoke _set_counted
								a0 = fn
								a1 = mem64[stack + frame.role]
								a2 = mem64[stack + frame.inst]
								invoke regalloc_policy.touch
							end
						end
						t0 = mem64[stack + frame.head]
						t0 += 4
						mem64[stack + frame.head] = t0
					end
					// Ordinary pressure is observed after all operands; barriers above observe the prior bitmap.
					a0 = mem64[stack + frame.counts]
					a1:32 = mem32[plan + ir_builder.IrRegPlan.max_live_gp]
					if a0 >u a1 then
						mem32[plan + ir_builder.IrRegPlan.max_live_gp] = a0:32
					end
					a0 = mem64[stack + frame.counts + 8]
					a1:32 = mem32[plan + ir_builder.IrRegPlan.max_live_fp]
					if a0 >u a1 then
						mem32[plan + ir_builder.IrRegPlan.max_live_fp] = a0:32
					end
					a0 = mem64[stack + frame.counts + 16]
					a1:32 = mem32[plan + ir_builder.IrRegPlan.max_live_vec]
					if a0 >u a1 then
						mem32[plan + ir_builder.IrRegPlan.max_live_vec] = a0:32
					end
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
				invoke regalloc_policy.touch
				t0:32 = mem32[ptr + ir_builder.IrBlockArg.block_id]
				t1 = ir_builder.IrBlock.SIZE
				t1 *= t0
				t0 = mem64[fn + ir_builder.IrFunc.blocks]
				t0 += t1
				a0 = fn
				a1:32 = mem32[ptr + ir_builder.IrBlockArg.param_val]
				a2:32 = mem32[t0 + ir_builder.IrBlock.first_inst]
				invoke regalloc_policy.touch
				index += 1
			end
			// Zeroed suffix minima + order + weight scratch: (4*nvals + 1) * 4 bytes.
			a0 = mem64[stack + frame.nvals]
			a0 <<= 4
			a0 += 4
			invoke sys.alloc
			if r0 == 0 then
				goto .done
			end
			mem64[stack + frame.live] = r0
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
					invoke regalloc_policy.role_to_gp_reg
					mem64[stack + frame.reg] = r0
					movi @a2, regalloc_policy.ROLE_STACK_ARG
					if r0 == a2 then
						t0:32 = mem32[ptr + ir_builder.IrVal.flags]
						t0 |= ir_builder.IRVF_STACK_ARG
						mem32[ptr + ir_builder.IrVal.flags] = t0:32
					elseif r0 >=s 0 then
						// Volatile roles cannot survive calls or exact instruction clobbers.
						t0 = mem64[stack + frame.role]
						if t0 <=u semir.RegRole.RET1 then
							t0:32 = mem32[ptr + ir_builder.IrVal.flags]
							t0 &= ir_builder.IRVF_CROSSES_CALL | ir_builder.IRVF_CROSSES_EXACT
							if t0 ~= 0 then
								goto .fixed_next
							end
						end
						t0:32 = mem8[ptr + ir_builder.IrVal.reg_class]
						if t0 >=u ir_builder.IrRegClass.FP then
							a0 = mem64[stack + frame.role]
							invoke regalloc_policy.role_to_fp_reg
							if r0 >=s 0 then
								mem64[stack + frame.reg] = r0
							end
						end
						t0 = mem64[stack + frame.reg]
						a2 = 1
						a2 <<= t0
						a3 = 0
						a0 = fn
						a1 = index
						a4 = mem64[stack + frame.live]
						invoke regalloc_policy.pick_register
						if r0 >=s 0 then
							mem32[ptr + ir_builder.IrVal.home_reg] = r0:32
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
			a0 = fn
			a1 = mem64[stack + frame.live]
			invoke regalloc_policy.compute_alloc_order
			// FP and vector values share one register file. Build each pool once.
			a0 = mem64[stack + frame.abi_id]
			a1 = ir_builder.IrRegClass.GP
			a2 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
			a3 = regalloc_policy.POOL_VOLATILE
			invoke regalloc_policy.allocatable_pool_mask
			mem64[stack + frame.volatile_gp] = r0
			a0 = mem64[stack + frame.abi_id]
			a1 = ir_builder.IrRegClass.GP
			a2 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
			a3 = regalloc_policy.POOL_CALLEE_SAVED
			invoke regalloc_policy.allocatable_pool_mask
			mem64[stack + frame.saved_gp] = r0
			a0 = mem64[stack + frame.abi_id]
			a1 = ir_builder.IrRegClass.FP
			a2 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
			a3 = regalloc_policy.POOL_VOLATILE
			invoke regalloc_policy.allocatable_pool_mask
			mem64[stack + frame.volatile_vec] = r0
			a0 = mem64[stack + frame.abi_id]
			a1 = ir_builder.IrRegClass.FP
			a2 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
			a3 = regalloc_policy.POOL_CALLEE_SAVED
			invoke regalloc_policy.allocatable_pool_mask
			mem64[stack + frame.saved_vec] = r0
			// Writing a vector may require saving its low half even when the full value cannot survive a call.
			a0 = mem64[stack + frame.abi_id]
			a1 = ir_builder.IrRegClass.VEC
			a2 = mem64[plan + ir_builder.IrRegPlan.pin_mask]
			a3 = regalloc_policy.POOL_CALLEE_SAVED
			invoke regalloc_policy.allocatable_pool_mask
			mem64[stack + frame.saved_full_vec] = r0
			index = 0
			while index == index do
				t0 = mem64[stack + frame.nvals]
				if index >=u t0 then
					break
				end
				// Look up loop-priority value id: scan[2*nvals + 1 + index]
				t1 = t0
				t1 <<= 1
				t1 += 1
				t1 += index
				t1 <<= 2
				a0 = mem64[stack + frame.live]
				a0 += t1
				t1:32 = mem32[a0]
				mem64[stack + frame.role] = t1
				t0 = ir_builder.IrVal.SIZE
				t0 *= t1
				ptr = mem64[fn + ir_builder.IrFunc.vals]
				ptr += t0
				t0 = mem32[ptr + ir_builder.IrVal.home_reg]
				t0 = sext32(t0)
				if t0 <s 0 then
					t0 = mem32[ptr + ir_builder.IrVal.spill_slot]
					t0 = sext32(t0)
					if t0 <s 0 then
						t0:32 = mem32[ptr + ir_builder.IrVal.flags]
						mem64[stack + frame.flags] = t0
						t0 &= ir_builder.IRVF_ADDR_TAKEN
						if t0 ~= 0 then
							a3 = ir_builder.IrSpillReason.ADDRESS_TAKEN
							goto .alloc_spill
						end
						t0:32 = mem8[ptr + ir_builder.IrVal.fixed_role]
						if t0 ~= semir.RegRole.NONE then
							if t0 == semir.RegRole.S5 then
								a3 = ir_builder.IrSpillReason.FIXED_REG_CONFLICT
								goto .alloc_spill
							end
							t0 = mem64[stack + frame.flags]
							t0 &= ir_builder.IRVF_STACK_ARG
							if t0 ~= 0 then
								goto .alloc_next
							end
						end
						t0:32 = mem8[ptr + ir_builder.IrVal.reg_class]
						if t0 == ir_builder.IrRegClass.GP then
							a2 = mem64[stack + frame.volatile_gp]
							a3 = mem64[stack + frame.saved_gp]
						elseif t0 >=u ir_builder.IrRegClass.FP then
							a2 = mem64[stack + frame.volatile_vec]
							a3 = mem64[stack + frame.saved_vec]
						else
							goto .pressure
						end
						t0 = mem64[stack + frame.flags]
						t0 &= ir_builder.IRVF_CROSSES_CALL | ir_builder.IRVF_CROSSES_EXACT
						if t0 ~= 0 then
							a2 = 0
							t0:32 = mem8[ptr + ir_builder.IrVal.reg_class]
							if t0 == ir_builder.IrRegClass.VEC then
								a3 = mem64[stack + frame.saved_full_vec]
							end
						end
						a0 = fn
						a1 = mem64[stack + frame.role]
						a4 = mem64[stack + frame.live]
						invoke regalloc_policy.pick_register
						if r0 >=s 0 then
							mem32[ptr + ir_builder.IrVal.home_reg] = r0:32
							goto .alloc_next
						end
					.pressure:
						a0 = mem64[stack + frame.flags]
						invoke regalloc_policy.classify_spill_reason
						a3 = r0
					.alloc_spill:
						a0 = fn
						a1 = plan
						a2 = mem64[stack + frame.role]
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
					t1 = 1
					t1 <<= t0
					t0:32 = mem8[ptr + ir_builder.IrVal.reg_class]
					if t0 == ir_builder.IrRegClass.GP then
						t0 = mem64[stack + frame.saved_gp]
						t1 &= t0
						t0 = mem64[plan + ir_builder.IrRegPlan.saved_gp_mask]
						t0 |= t1
						mem64[plan + ir_builder.IrRegPlan.saved_gp_mask] = t0
					else
						t0 = mem64[stack + frame.saved_vec]
						t1 &= t0
						t0 = mem64[plan + ir_builder.IrRegPlan.saved_vec_mask]
						t0 |= t1
						mem64[plan + ir_builder.IrRegPlan.saved_vec_mask] = t0
					end
				end
				index += 1
			end
			a0 = mem64[stack + frame.abi_id]
			a1 = mem64[plan + ir_builder.IrRegPlan.saved_gp_mask]
			a2 = mem64[plan + ir_builder.IrRegPlan.saved_vec_mask]
			a3:32 = mem32[plan + ir_builder.IrRegPlan.locals_bytes]
			a4:32 = mem32[plan + ir_builder.IrRegPlan.spill_bytes]
			invoke regalloc_policy.compute_frame_bytes
			mem32[plan + ir_builder.IrRegPlan.frame_bytes] = r0:32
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
