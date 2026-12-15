// WP10 stub for module lexer (used only when ST_FUZZ_COV != 0 in assemble_file)
contract lex_source
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
lex_source:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
		ret
	end
