// Minimal WP11 linkplan stub for src/core.asm link directive parsing.
contract begin_image
	inputs state
	stack_net 0
end
contract finish_image
	inputs state
	stack_net 0
end
begin_image:
finish_image:
	do
		ret
	end
contract capture_emitted
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract find_plan
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract get_or_create_plan
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract add_plan_root
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract emit_plan_section
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end
capture_emitted:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 = 1
		r0 = t0
		ret
	end
find_plan:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end
get_or_create_plan:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 = 0
		r0 = t0
		ret
	end
add_plan_root:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 = 1
		r0 = t0
		ret
	end
emit_plan_section:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 = 0
		r0 = t0
		ret
	end
