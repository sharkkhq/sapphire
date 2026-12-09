// Minimal advise_fix stub for WP20a standalone verification

contract should_touch_mod
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
should_touch_mod:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
