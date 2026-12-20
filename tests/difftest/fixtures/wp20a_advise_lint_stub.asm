// Minimal advise_lint stub for WP20a standalone verification

contract is_word_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
align 4
is_word_start:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract sb_bytes
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
sb_bytes:
	do
		ret
	end

contract tok_ieq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
tok_ieq:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract span_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
span_eq:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract trim_code_span
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
trim_code_span:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
		ret
	end

contract next_tok_span
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
next_tok_span:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1, a3 @ abi.arg3
		r0 = 0
		r1 = 0
		a3 = 0
		ret
	end

contract emit_edit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
emit_edit:
	do
		ret
	end

contract run_lint
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
run_lint:
	do
		ret
	end

contract is_exported_sym
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
align 4
is_exported_sym:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
