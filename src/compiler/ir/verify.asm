// Three u64 arrays indexed by block: counts/ranks, BFS queue, immediate dominators.
include once "src/compiler/ir/verify_core.hydro" as verify_core
emit verify_core.rodata
align 4
emit verify_core.text

contract verify_err_msg
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract stage_name
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _width
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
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
		tail_invoke verify_core.verify_err_msg
	end

align 4
stage_name:
	do
		tail_invoke verify_core.stage_name
	end

align 4
_width:
	do
		tail_invoke verify_core.type_width
	end

align 4
_value:
	do
		tail_invoke verify_core.value_lookup
	end

align 4
verify_func:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0
		let fn @ abi.s0, err @ abi.s1, scratch @ abi.s2, bytes @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(local_graph: u64[192]), align 16
			fn = a0
			err = a1
			scratch = 0
			bytes = 0
			if fn ~= 0 then
				bytes:32 = mem32[fn + ir_builder.IrFunc.block_len]
				a0 = 24
				bytes *= a0
				// Three words per block. Larger graphs still get exact-sized storage.
				if bytes <=u 1536 then
					addr_stack @scratch, frame.local_graph
					bytes = 0
				else
					a0 = bytes
					invoke sys.mmap_anon
					scratch = result
				end
			end
			a0 = fn
			a1 = scratch
			a2 = err
			invoke verify_core.verify_func
			if bytes ~= 0 then
				if scratch == 0 then
					goto .done
				end
				fn = result
				a0 = scratch
				a1 = bytes
				invoke sys.munmap_anon
				result = fn
			end
			.done:
		end
		ret
	end
