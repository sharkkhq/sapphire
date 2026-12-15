// Minimal advise_fix stub for WP20b standalone contract verification
FE_FILE      = 0
FE_START_OFF = 8
FE_END_OFF   = 16
FE_REP_PTR   = 24
FE_REP_LEN   = 32
FE_TIER      = 40
FE_SIZE      = 48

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

contract push_edit
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
push_edit:
	do
		ret
	end
