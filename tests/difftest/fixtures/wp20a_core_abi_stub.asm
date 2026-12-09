// Minimal core_abi stub for WP20a standalone verification

contract pin_active_reg
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, flags
	stack_max 0
	stack_net 0
end
align 4
pin_active_reg:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end
