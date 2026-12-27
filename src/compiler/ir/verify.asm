// src/compiler/ir/verify.asm — Typed Function IR Structural & Semantic Verifier
// Verifies CFGs, typed values, memory, pinning and provenance before allocation.

contract verify_err_msg
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, flags
	stack_net 0
end

contract stage_name
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, flags
	stack_net 0
end

contract _error
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _width
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, flags
	stack_net 0
end

contract _value
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract verify_func
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
verify_err_msg:
	do
		let code @ abi.arg0, result @ abi.ret0
		if code == ir_builder.IrVerifyErrCode.OK then
			addr.near @result, _m_ok
		elseif code == ir_builder.IrVerifyErrCode.NO_ENTRY then
			addr.near @result, _m_entry
		elseif code == ir_builder.IrVerifyErrCode.BAD_SUCC then
			addr.near @result, _m_succ
		elseif code == ir_builder.IrVerifyErrCode.BAD_PRED then
			addr.near @result, _m_pred
		elseif code == ir_builder.IrVerifyErrCode.UNDEF_VAL then
			addr.near @result, _m_undef
		elseif code == ir_builder.IrVerifyErrCode.BAD_DEF then
			addr.near @result, _m_def
		elseif code == ir_builder.IrVerifyErrCode.TYPE_MISMATCH then
			addr.near @result, _m_type
		elseif code == ir_builder.IrVerifyErrCode.BAD_WIDTH then
			addr.near @result, _m_width
		elseif code == ir_builder.IrVerifyErrCode.NO_EXIT then
			addr.near @result, _m_exit
		elseif code == ir_builder.IrVerifyErrCode.BAD_ORIGIN then
			addr.near @result, _m_origin
		elseif code == ir_builder.IrVerifyErrCode.PIN_CLOBBER then
			addr.near @result, _m_pin
		elseif code == ir_builder.IrVerifyErrCode.BAD_BLOCK_ARG then
			addr.near @result, _m_arg
		elseif code == ir_builder.IrVerifyErrCode.BAD_MEM_ORDER then
			addr.near @result, _m_order
		elseif code == ir_builder.IrVerifyErrCode.EMPTY_FUNC then
			addr.near @result, _m_empty
		else
			addr.near @result, _m_unknown
		end
		ret
	end

align 4
stage_name:
	do
		let stage @ abi.arg0, result @ abi.ret0
		if stage == 1 then
			addr.near @result, _s_verify
		elseif stage == 2 then
			addr.near @result, _s_alloc
		else
			result = 0
		end
		ret
	end

align 4
_width:
	do
		let width @ abi.arg0, result @ abi.ret0
		if width == 8 then
			goto .yes
		elseif width == 16 then
			goto .yes
		elseif width == 32 then
			goto .yes
		elseif width == 64 then
			goto .yes
		elseif width == 128 then
			goto .yes
		elseif width == 256 then
			goto .yes
		end
		result = 0
		ret
		.yes:
		result = 1
		ret
	end

align 4
// _error(err, func, code, origin_idx); block/inst/val are already in err.
_error:
	do
		let err @ abi.s0, fn @ abi.s1, code @ abi.s2, origin @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			err = a0
			fn = a1
			code = a2
			origin = a3
			if err ~= 0 then
				mem32[err + ir_builder.IrVerifyError.code] = code:32
				t0 = 1
				mem32[err + ir_builder.IrVerifyError.stage] = t0:32
				if fn ~= 0 then
					if origin >=s 0 then
						t0:32 = mem32[fn + ir_builder.IrFunc.origin_len]
						if origin <u t0 then
							t1 = mem64[fn + ir_builder.IrFunc.origins]
							if t1 ~= 0 then
								t0 = ir_builder.IrOrigin.SIZE
								t0 *= origin
								t1 += t0
								t0 = mem64[t1 + ir_builder.IrOrigin.file]
								mem64[err + ir_builder.IrVerifyError.file] = t0
								t0 = mem64[t1 + ir_builder.IrOrigin.line]
								mem32[err + ir_builder.IrVerifyError.line] = t0:32
							end
						end
					end
				end
				a0 = code
				invoke verify_err_msg
				mem64[err + ir_builder.IrVerifyError.msg] = r0
			end
			r0 = 0
		end
		ret
	end

align 4
// _value(fn, value_id, block, inst_idx, visited) -> 1 if defined and in range, 0 otherwise.
_value:
	do
		let fn @ abi.arg0, id @ abi.arg1, block @ abi.arg2, index @ abi.arg3, visited @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if id <s 0 then
			r0 = 0
			ret
		end
		t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
		if id >=u t0 then
			r0 = 0
			ret
		end
		t0 = mem64[fn + ir_builder.IrFunc.vals]
		if t0 == 0 then
			r0 = 0
			ret
		end
		t1 = ir_builder.IrVal.SIZE
		t1 *= id
		t0 += t1
		t1:32 = mem32[t0 + ir_builder.IrVal.def_block]
		id = -1
		t1 = sext32(t1)
		if t1 == id then
			t1:32 = mem32[t0 + ir_builder.IrVal.flags]
			t1 &= ir_builder.IRVF_PARAM
			if t1 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
			ret
		end
		if t1 <s 0 then
			r0 = 0
			ret
		end
		id = mem32[fn + ir_builder.IrFunc.block_len]
		if t1 >=u id then
			r0 = 0
			ret
		end
		id = t1
		id <<= 3
		visited = mem64[visited + id]
		if visited == 0 then
			goto .invalid
		end
		id:32 = mem32[t0 + ir_builder.IrVal.def_inst]
		id = sext32(id)
		if t1 == block then
			if id >u index then
				visited:32 = mem32[t0 + ir_builder.IrVal.flags]
				visited &= ir_builder.IRVF_MUTABLE
				if visited == 0 then
					goto .invalid
				end
			end
		end
		t0 = ir_builder.IrBlock.SIZE
		t0 *= t1
		t1 = mem64[fn + ir_builder.IrFunc.blocks]
		t1 += t0
		t0:32 = mem32[t1 + ir_builder.IrBlock.first_inst]
		id -= t0
		t0:32 = mem32[t1 + ir_builder.IrBlock.inst_count]
		if id >=u t0 then
			goto .invalid
		end
		r0 = 1
		ret
		.invalid:
		r0 = 0
		ret
	end

align 4
verify_func:
	do
		let fn @ abi.s0, err @ abi.s1, blocks @ abi.s2, index @ abi.s3, ptr @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(counts: u64, queue: u64, nblocks: u64, ninsts: u64, nvals: u64, head: u64, tail: u64, code: u64, origin: u64, field: u64, other: u64, found: u64, saved: u64), align 16
			fn = a0
			err = a1
			t0 = -1
			mem64[stack + frame.origin] = t0
			movi @a2, 0
			mem64[stack + frame.counts] = a2
			mem64[stack + frame.code] = a2
			if err ~= 0 then
				a2 = 0
				t1 = 0
				while a2 <u ir_builder.IrVerifyError.SIZE do
					mem64[err + a2] = t1
					a2 += 8
				end
				mem32[err + ir_builder.IrVerifyError.block_id] = t0:32
				mem32[err + ir_builder.IrVerifyError.inst_idx] = t0:32
				mem32[err + ir_builder.IrVerifyError.val_id] = t0:32
			end
			if fn == 0 then
				t0 = ir_builder.IrVerifyErrCode.EMPTY_FUNC
				goto .bad
			end
			t0:32 = mem32[fn + ir_builder.IrFunc.block_len]
			mem64[stack + frame.nblocks] = t0
			if t0 == 0 then
				t0 = ir_builder.IrVerifyErrCode.EMPTY_FUNC
				goto .bad
			end
			blocks = mem64[fn + ir_builder.IrFunc.blocks]
			if blocks == 0 then
				t0 = ir_builder.IrVerifyErrCode.NO_ENTRY
				goto .bad
			end
			t0:32 = mem32[fn + ir_builder.IrFunc.inst_len]
			mem64[stack + frame.ninsts] = t0
			if t0 ~= 0 then
				t1 = mem64[fn + ir_builder.IrFunc.insts]
				if t1 == 0 then
					t0 = ir_builder.IrVerifyErrCode.BAD_DEF
					goto .bad
				end
			end
			t0:32 = mem32[fn + ir_builder.IrFunc.val_len]
			mem64[stack + frame.nvals] = t0
			if t0 ~= 0 then
				t1 = mem64[fn + ir_builder.IrFunc.vals]
				if t1 == 0 then
					t0 = ir_builder.IrVerifyErrCode.UNDEF_VAL
					goto .bad
				end
			end
			t0:32 = mem32[fn + ir_builder.IrFunc.barg_len]
			if t0 ~= 0 then
				t1 = mem64[fn + ir_builder.IrFunc.block_args]
				if t1 == 0 then
					t0 = ir_builder.IrVerifyErrCode.BAD_BLOCK_ARG
					goto .bad
				end
			end
			t0:32 = mem32[fn + ir_builder.IrFunc.origin_len]
			if t0 ~= 0 then
				t1 = mem64[fn + ir_builder.IrFunc.origins]
				if t1 == 0 then
					t0 = ir_builder.IrVerifyErrCode.BAD_ORIGIN
					goto .bad
				end
			end
			t0:32 = mem32[blocks + ir_builder.IrBlock.flags]
			t0 &= ir_builder.IRBF_ENTRY
			if t0 == 0 then
				t0 = ir_builder.IrVerifyErrCode.NO_ENTRY
				goto .bad
			end
			t0 = mem64[stack + frame.nblocks]
			t0 <<= 4
			mem64[stack + frame.saved] = t0
			a0 = t0
			invoke sys.mmap_anon
			if r0 == 0 then
				t0 = ir_builder.IrVerifyErrCode.EMPTY_FUNC
				goto .bad
			end
			mem64[stack + frame.counts] = r0
			t0 = mem64[stack + frame.nblocks]
			t0 <<= 3
			t0 += r0
			mem64[stack + frame.queue] = t0
			index = 0
			while index == index do
				a2 = mem64[stack + frame.nblocks]
				if index >=u a2 then
					break
				end
				t0 = ir_builder.IrBlock.SIZE
				t0 *= index
				ptr = blocks
				ptr += t0
				if err ~= 0 then
					mem32[err + ir_builder.IrVerifyError.block_id] = index:32
				end
				t0:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
				t1:32 = mem32[ptr + ir_builder.IrBlock.inst_count]
				t0 += t1
				a2 = mem64[stack + frame.ninsts]
				if t0 >u a2 then
					t0 = ir_builder.IrVerifyErrCode.BAD_DEF
					goto .bad
				end
				t0:32 = mem32[ptr + ir_builder.IrBlock.succ0]
				a2 = -1
				t0 = sext32(t0)
				if t0 ~= a2 then
					a2 = mem64[stack + frame.nblocks]
					if t0 >=u a2 then
						t0 = ir_builder.IrVerifyErrCode.BAD_SUCC
						goto .bad
					end
					t1 = mem64[stack + frame.counts]
					a3 = t0
					a3 <<= 3
					t1 += a3
					a2 = mem64[t1]
					a2 += 1
					mem64[t1] = a2
				end
				t0:32 = mem32[ptr + ir_builder.IrBlock.succ1]
				a2 = -1
				t0 = sext32(t0)
				if t0 ~= a2 then
					a2 = mem64[stack + frame.nblocks]
					if t0 >=u a2 then
						t0 = ir_builder.IrVerifyErrCode.BAD_SUCC
						goto .bad
					end
					t1:32 = mem32[ptr + ir_builder.IrBlock.succ0]
					if t0 ~= t1 then
						t1 = mem64[stack + frame.counts]
						a3 = t0
						a3 <<= 3
						t1 += a3
						a2 = mem64[t1]
					a2 += 1
					mem64[t1] = a2
					end
				end
				index += 1
			end
			index = 0
			while index == index do
				a2 = mem64[stack + frame.nblocks]
				if index >=u a2 then
					break
				end
				t0 = ir_builder.IrBlock.SIZE
				t0 *= index
				ptr = blocks
				ptr += t0
				t0 = mem64[stack + frame.counts]
				a3 = index
				a3 <<= 3
				t0 += a3
				t1 = mem64[t0]
				t0:32 = mem32[ptr + ir_builder.IrBlock.pred_count]
				if t0 ~= t1 then
					if err ~= 0 then
						mem32[err + ir_builder.IrVerifyError.block_id] = index:32
					end
					t0 = ir_builder.IrVerifyErrCode.BAD_PRED
					goto .bad
				end
				index += 1
			end
			// The same counts scratch doubles as a visited bitmap after predecessor checks.
			index = 0
			while index == index do
				a2 = mem64[stack + frame.nblocks]
				if index >=u a2 then
					break
				end
				t0 = mem64[stack + frame.counts]
				a3 = index
				a3 <<= 3
				t0 += a3
				movi @a2, 0
				mem64[t0] = a2
				index += 1
			end
			t0 = mem64[stack + frame.counts]
			movi @a2, 1
			mem64[t0] = a2
			t0 = mem64[stack + frame.queue]
			movi @a2, 0
			mem64[t0] = a2
			t0 = 0
			mem64[stack + frame.head] = t0
			t0 = 1
			mem64[stack + frame.tail] = t0
			t0 = 0
			mem64[stack + frame.found] = t0
			while index == index do
				t0 = mem64[stack + frame.head]
				a2 = mem64[stack + frame.tail]
				if t0 >=u a2 then
					break
				end
				t0 = mem64[stack + frame.head]
				t1 = mem64[stack + frame.queue]
				a3 = t0
				a3 <<= 3
				t1 += a3
				index = mem64[t1]
				t0 += 1
				mem64[stack + frame.head] = t0
				t0 = ir_builder.IrBlock.SIZE
				t0 *= index
				ptr = blocks
				ptr += t0
				t0:32 = mem32[ptr + ir_builder.IrBlock.flags]
				movi @a2, ir_builder.IRBF_EXIT | ir_builder.IRBF_TRAP_EXIT
				t0 &= a2
				if t0 ~= 0 then
					movi @a2, 1
					mem64[stack + frame.found] = a2
				end
				t0 = ir_builder.IrBlock.succ0
				mem64[stack + frame.field] = t0
				while index == index do
					t0 = mem64[stack + frame.field]
					if t0 >u ir_builder.IrBlock.succ1 then
						break
					end
					t0 = mem64[stack + frame.field]
					t1:32 = mem32[ptr + t0]
					a2 = -1
					t1 = sext32(t1)
					if t1 ~= a2 then
						t0:32 = mem32[ptr + ir_builder.IrBlock.flags]
						t0 &= ir_builder.IRBF_LOOP_HEADER
						if t0 ~= 0 then
							mem64[stack + frame.found] = t0
						end
						t0 = mem64[stack + frame.counts]
						a3 = t1
						a3 <<= 3
						t0 += a3
						a3 = mem64[t0]
						if a3 == 0 then
							movi @a2, 1
							mem64[t0] = a2
							t0 = mem64[stack + frame.tail]
							a2 = mem64[stack + frame.queue]
							a3 = t0
							a3 <<= 3
							a2 += a3
							mem64[a2] = t1
							t0 += 1
							mem64[stack + frame.tail] = t0
						end
					end
					t0 = mem64[stack + frame.field]
					t0 += 4
					mem64[stack + frame.field] = t0
				end
			end
			t0 = mem64[stack + frame.found]
			if t0 == 0 then
				t0 = ir_builder.IrVerifyErrCode.NO_EXIT
				goto .bad
			end
			index = 0
			while index == index do
				a2 = mem64[stack + frame.nblocks]
				if index >=u a2 then
					break
				end
				t0 = ir_builder.IrBlock.SIZE
				t0 *= index
				ptr = blocks
				ptr += t0
				if err ~= 0 then
					mem32[err + ir_builder.IrVerifyError.block_id] = index:32
				end
				t0:32 = mem32[ptr + ir_builder.IrBlock.succ0]
				t1:32 = mem32[ptr + ir_builder.IrBlock.succ1]
				a2 = -1
				t0 = sext32(t0)
				if t0 == a2 then
					a2 = -1
					t1 = sext32(t1)
					if t1 == a2 then
						t0:32 = mem32[ptr + ir_builder.IrBlock.flags]
						movi @a2, ir_builder.IRBF_EXIT | ir_builder.IRBF_TRAP_EXIT
						t0 &= a2
						if t0 == 0 then
							movi @a2, 0
							mem64[stack + frame.found] = a2
							t0:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
							mem64[stack + frame.head] = t0
							t1:32 = mem32[ptr + ir_builder.IrBlock.inst_count]
							t0 += t1
							mem64[stack + frame.tail] = t0
							while index == index do
								t0 = mem64[stack + frame.head]
								a2 = mem64[stack + frame.tail]
								if t0 >=u a2 then
									break
								end
								t0 = mem64[stack + frame.head]
								t1 = ir_builder.IrInst.SIZE
								t1 *= t0
								t0 = mem64[fn + ir_builder.IrFunc.insts]
								t0 += t1
								t1:32 = mem8[t0 + ir_builder.IrInst.cf_kind]
								if t1:32 == semir.CfKind.RET then
									movi @a2, 1
									mem64[stack + frame.found] = a2
								elseif t1:32 == semir.CfKind.TRAP then
									movi @a2, 1
									mem64[stack + frame.found] = a2
								end
								t0 = mem64[stack + frame.head]
								t0 += 1
								mem64[stack + frame.head] = t0
							end
							t0 = mem64[stack + frame.found]
							if t0 == 0 then
								t0 = ir_builder.IrVerifyErrCode.NO_EXIT
								goto .bad
							end
						end
					end
				end
				index += 1
			end
			index = 0
			while index == index do
				a2 = mem64[stack + frame.nvals]
				if index >=u a2 then
					break
				end
				t0 = ir_builder.IrVal.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.vals]
				ptr += t0
				if err ~= 0 then
					mem32[err + ir_builder.IrVerifyError.val_id] = index:32
				end
				t0:32 = mem32[ptr + ir_builder.IrVal.origin_idx]
				mem64[stack + frame.origin] = t0
				t1:32 = mem32[fn + ir_builder.IrFunc.origin_len]
				if t1 ~= 0 then
					if t0 >=u t1 then
						t0 = ir_builder.IrVerifyErrCode.BAD_ORIGIN
						goto .bad
					end
				end
				t0:32 = mem16[ptr + ir_builder.IrVal.width]
				a0 = t0
				invoke _width
				if r0 == 0 then
					t0 = ir_builder.IrVerifyErrCode.BAD_WIDTH
					goto .bad
				end
				t0:32 = mem8[ptr + ir_builder.IrVal.fixed_role]
				if t0 == semir.RegRole.S5 then
					t0:32 = mem32[ptr + ir_builder.IrVal.flags]
					t0 &= ir_builder.IRVF_PINNED
					if t0 == 0 then
						t0 = ir_builder.IrVerifyErrCode.PIN_CLOBBER
						goto .bad
					end
				end
				t0:32 = mem32[ptr + ir_builder.IrVal.def_block]
				a2 = -1
				t0 = sext32(t0)
				if t0 ~= a2 then
					a2 = mem64[stack + frame.nblocks]
					if t0 >=u a2 then
						t0 = ir_builder.IrVerifyErrCode.BAD_DEF
						goto .bad
					end
				end
				index += 1
			end
			if err ~= 0 then
				movi @a2, -1
				mem32[err + ir_builder.IrVerifyError.val_id] = a2:32
			end
			index = 0
			while index == index do
				a2 = mem64[stack + frame.nblocks]
				if index >=u a2 then
					break
				end
				t0 = ir_builder.IrBlock.SIZE
				t0 *= index
				ptr = blocks
				ptr += t0
				t0:32 = mem32[ptr + ir_builder.IrBlock.first_inst]
				mem64[stack + frame.head] = t0
				t1:32 = mem32[ptr + ir_builder.IrBlock.inst_count]
				t0 += t1
				mem64[stack + frame.tail] = t0
				if err ~= 0 then
					mem32[err + ir_builder.IrVerifyError.block_id] = index:32
				end
				while index == index do
					t0 = mem64[stack + frame.head]
					a2 = mem64[stack + frame.tail]
					if t0 >=u a2 then
						break
					end
					t0 = mem64[stack + frame.head]
					if err ~= 0 then
						mem32[err + ir_builder.IrVerifyError.inst_idx] = t0:32
					end
					t1 = ir_builder.IrInst.SIZE
					t1 *= t0
					ptr = mem64[fn + ir_builder.IrFunc.insts]
					ptr += t1
					t0:32 = mem32[ptr + ir_builder.IrInst.origin_idx]
					mem64[stack + frame.origin] = t0
					t1:32 = mem32[fn + ir_builder.IrFunc.origin_len]
					if t1 ~= 0 then
						if t0 >=u t1 then
							t0 = ir_builder.IrVerifyErrCode.BAD_ORIGIN
							goto .bad
						end
					end
					t0:32 = mem16[ptr + ir_builder.IrInst.width]
					if t0 ~= 0 then
						a0 = t0
						invoke _width
						if r0 == 0 then
							t0 = ir_builder.IrVerifyErrCode.BAD_WIDTH
							goto .bad
						end
					end
					t0:32 = mem8[ptr + ir_builder.IrInst.mem_flags]
					t0 &= ir_builder.IR_MEM_READ | ir_builder.IR_MEM_WRITE
					if t0 ~= 0 then
						t0:32 = mem16[ptr + ir_builder.IrInst.width]
						a0 = t0
						invoke _width
						if r0 == 0 then
							t0 = ir_builder.IrVerifyErrCode.BAD_WIDTH
							goto .bad
						end
					end
					t0:32 = mem16[ptr + ir_builder.IrInst.flags]
					t0 >>= ir_builder.IRIF_MEM_ORDER_SH
					t0 &= 7
					if t0 >u ir_builder.IrMemOrder.SEQ_CST then
						t0 = ir_builder.IrVerifyErrCode.BAD_MEM_ORDER
						goto .bad
					end
					t0 = ir_builder.IrInst.dst
					mem64[stack + frame.field] = t0
					while index == index do
						t0 = mem64[stack + frame.field]
						if t0 >u ir_builder.IrInst.src2 then
							break
						end
						t1:32 = mem32[ptr + t0]
						t1 = sext32(t1)
						// Fixed roles are consecutive bytes for dst, src0 and src1 only.
						a3 = semir.RegRole.NONE
						if t0 <=u ir_builder.IrInst.src1 then
							a3 = t0
							a3 -= ir_builder.IrInst.dst
							a3 >>= 2
							a3 += ir_builder.IrInst.fixed_dst
							a3:32 = mem8[ptr + a3]
						end
						a2 = -1
						if t1 == a2 then
							if a3 == semir.RegRole.S5 then
								goto .pin_clobber
							end
						else
							a2 = mem64[stack + frame.nvals]
							if t1 >=u a2 then
								t0 = ir_builder.IrVerifyErrCode.UNDEF_VAL
								goto .bad
							end
							if err ~= 0 then
								mem32[err + ir_builder.IrVerifyError.val_id] = t1:32
							end
							a0 = mem64[fn + ir_builder.IrFunc.vals]
							a2 = ir_builder.IrVal.SIZE
							a2 *= t1
							a0 += a2
							if a3 == semir.RegRole.S5 then
								a2:32 = mem32[a0 + ir_builder.IrVal.flags]
								a2 &= ir_builder.IRVF_PINNED
								if a2 == 0 then
									.pin_clobber:
									t0 = ir_builder.IrVerifyErrCode.PIN_CLOBBER
									goto .bad
								end
							end
							if t0 == ir_builder.IrInst.dst then
								a2:32 = mem32[a0 + ir_builder.IrVal.flags]
								a2 &= ir_builder.IRVF_MUTABLE
								if a2 == 0 then
									a2:32 = mem32[a0 + ir_builder.IrVal.def_block]
									a2 = sext32(a2)
									if a2 >=s 0 then
										if a2 ~= index then
											goto .bad_def
										end
										a2:32 = mem32[a0 + ir_builder.IrVal.def_inst]
										a3 = mem64[stack + frame.head]
										if a2 ~= a3 then
											.bad_def:
											t0 = ir_builder.IrVerifyErrCode.BAD_DEF
											goto .bad
										end
									end
								end
							else
								a0 = fn
								a1 = t1
								a2 = index
								a3 = mem64[stack + frame.head]
								a4 = mem64[stack + frame.counts]
								invoke _value
								if r0 == 0 then
									t0 = ir_builder.IrVerifyErrCode.UNDEF_VAL
									goto .bad
								end
							end
						end
						if err ~= 0 then
							movi @a2, -1
							mem32[err + ir_builder.IrVerifyError.val_id] = a2:32
						end
						t0 = mem64[stack + frame.field]
						t0 += 4
						mem64[stack + frame.field] = t0
					end
					t0 = mem64[stack + frame.head]
					t0 += 1
					mem64[stack + frame.head] = t0
				end
				index += 1
			end
			if err ~= 0 then
				movi @a2, -1
				mem32[err + ir_builder.IrVerifyError.inst_idx] = a2:32
			end
			index = 0
			while index == index do
				a2 = mem32[fn + ir_builder.IrFunc.barg_len]
				if index >=u a2 then
					break
				end
				t0 = ir_builder.IrBlockArg.SIZE
				t0 *= index
				ptr = mem64[fn + ir_builder.IrFunc.block_args]
				ptr += t0
				t0:32 = mem32[ptr + ir_builder.IrBlockArg.origin_idx]
				mem64[stack + frame.origin] = t0
				t1:32 = mem32[fn + ir_builder.IrFunc.origin_len]
				if t1 ~= 0 then
					if t0 >=u t1 then
						t0 = ir_builder.IrVerifyErrCode.BAD_ORIGIN
						goto .bad
					end
				end
				t0:32 = mem32[ptr + ir_builder.IrBlockArg.block_id]
				a2 = mem64[stack + frame.nblocks]
				if t0 >=u a2 then
					t0 = ir_builder.IrVerifyErrCode.BAD_BLOCK_ARG
					goto .bad
				end
				if err ~= 0 then
					mem32[err + ir_builder.IrVerifyError.block_id] = t0:32
				end
				mem64[stack + frame.other] = t0
				t0:32 = mem32[ptr + ir_builder.IrBlockArg.pred_block]
				a2 = mem64[stack + frame.nblocks]
				if t0 >=u a2 then
					t0 = ir_builder.IrVerifyErrCode.BAD_BLOCK_ARG
					goto .bad
				end
				t1 = ir_builder.IrBlock.SIZE
				t1 *= t0
				a2 = blocks
				a2 += t1
				t0 = mem64[stack + frame.other]
				t1:32 = mem32[a2 + ir_builder.IrBlock.succ0]
				if t0 ~= t1 then
					t1:32 = mem32[a2 + ir_builder.IrBlock.succ1]
					if t0 ~= t1 then
						t0 = ir_builder.IrVerifyErrCode.BAD_BLOCK_ARG
						goto .bad
					end
				end
				a3:32 = mem32[a2 + ir_builder.IrBlock.first_inst]
				t1:32 = mem32[a2 + ir_builder.IrBlock.inst_count]
				if t1 ~= 0 then
					a3 += t1
					a3 -= 1
				end
				a0 = fn
				a1:32 = mem32[ptr + ir_builder.IrBlockArg.arg_val]
				a1 = sext32(a1)
				a2:32 = mem32[ptr + ir_builder.IrBlockArg.pred_block]
				a4 = mem64[stack + frame.counts]
				invoke _value
				if r0 == 0 then
					t0 = ir_builder.IrVerifyErrCode.BAD_BLOCK_ARG
					goto .bad
				end
				t0:32 = mem32[ptr + ir_builder.IrBlockArg.param_val]
				t0 = sext32(t0)
				a2 = mem64[stack + frame.nvals]
				if t0 >=u a2 then
					t0 = ir_builder.IrVerifyErrCode.BAD_BLOCK_ARG
					goto .bad
				end
				t1:32 = mem32[ptr + ir_builder.IrBlockArg.arg_val]
				a2 = mem64[fn + ir_builder.IrFunc.vals]
				a3 = ir_builder.IrVal.SIZE
				a3 *= t0
				a2 += a3
				a3 = mem64[fn + ir_builder.IrFunc.vals]
				t0 = ir_builder.IrVal.SIZE
				t0 *= t1
				a3 += t0
				t0:32 = mem8[a2 + ir_builder.IrVal.reg_class]
				t1:32 = mem8[a3 + ir_builder.IrVal.reg_class]
				if t0 ~= t1 then
					t0 = ir_builder.IrVerifyErrCode.TYPE_MISMATCH
					goto .bad
				end
				t0:32 = mem16[a2 + ir_builder.IrVal.width]
				t1:32 = mem16[a3 + ir_builder.IrVal.width]
				if t0 ~= t1 then
					t0 = ir_builder.IrVerifyErrCode.TYPE_MISMATCH
					goto .bad
				end
				index += 1
			end
			t0:32 = mem32[fn + ir_builder.IrFunc.flags]
			t0 |= ir_builder.IRFF_VERIFIED
			mem32[fn + ir_builder.IrFunc.flags] = t0:32
			t0 = 1
			mem64[stack + frame.code] = t0
			goto .done
			.bad:
			movi @a2, 0
			mem64[stack + frame.code] = a2
			if err ~= 0 then
				a0 = err
				a1 = fn
				a2 = t0
				a3 = mem64[stack + frame.origin]
				invoke _error
			end
			.done:
			a0 = mem64[stack + frame.counts]
			if a0 ~= 0 then
				a1 = mem64[stack + frame.saved]
				invoke sys.munmap_anon
			end
			r0 = mem64[stack + frame.code]
		end
		ret
	end

_m_ok: byte "ok", 0
_m_entry: byte "invalid entry block", 0
_m_succ: byte "invalid successor", 0
_m_pred: byte "predecessor count mismatch", 0
_m_undef: byte "undefined value", 0
_m_def: byte "invalid definition or instruction range", 0
_m_type: byte "incompatible value types", 0
_m_width: byte "invalid width", 0
_m_exit: byte "no reachable exit or dead-end block", 0
_m_origin: byte "invalid source origin", 0
_m_pin: byte "reserved pinned register", 0
_m_arg: byte "invalid block argument", 0
_m_order: byte "invalid memory ordering", 0
_m_empty: byte "empty function", 0
_m_unknown: byte "unknown verification error", 0
_s_verify: byte "ir-verify", 0
_s_alloc: byte "ir-regalloc", 0
