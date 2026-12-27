// WP11 supplies assembly inputs only, with no Hydro companions.
contract ends_with_hydro
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
ends_with_hydro:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

contract check_hydro_companion_conflict
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract check_hydro_vs_asm_conflict
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
check_hydro_companion_conflict:
check_hydro_vs_asm_conflict:
	do
		let result @ abi.ret0
		result = 1
		ret
	end

contract compile_hydro_source
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract synthesize_hydro_root
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
compile_hydro_source:
synthesize_hydro_root:
	do
		let source @ abi.ret0, length @ abi.ret1
		source = 0
		length = 0
		ret
	end
