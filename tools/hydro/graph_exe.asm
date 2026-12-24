// EXE1 has neither process creation nor atomic filesystem publication.
contract configure
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
configure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		frame save abi.lr, align 16
			a0 = 2
			addr.near @a1, .message
			invoke sys.write_cstr
			result = 0
		end
		ret
	end
.message: byte "hydro: graph compilation requires the native compiler\n", 0

contract run
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract record_import
	inputs state, abi.arg0, abi.arg1
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
contract emit_path
	inputs state, abi.arg0, abi.arg1
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
record_import:
emit_path:
run:
	do
		let result @ abi.ret0
		result = 1
		ret
	end
