// WP10 has no IR functions to schedule; use the serial emission path.
struct FnSpan, layout=c
	capture: ptr
	first: ptr
	limit: ptr
	length: u64
	bytes: ptr
	fragment: ptr
end

contract schedule_functions
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
schedule_functions:
	do
		let result @ abi.ret0
		result = 0
		ret
	end
