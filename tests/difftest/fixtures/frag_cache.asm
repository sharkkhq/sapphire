contract record_neg_probe
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
record_neg_probe:
	do
		ret
	end

contract store_frag
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
store_frag:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

contract record_fn_event
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
record_fn_event:
	do
		ret
	end
