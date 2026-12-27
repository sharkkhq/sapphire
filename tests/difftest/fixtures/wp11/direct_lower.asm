contract lower_hydro_module
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract lower_hydro_root
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
lower_hydro_module:
lower_hydro_root:
	do
		let ok @ abi.ret0, module_index @ abi.ret1
		ok = 0
		module_index = -1
		ret
	end
