include once "src/compiler/machine/opt_facts_core.hydro" as opt_facts_core
emit opt_facts_core.text

contract analyze_stream_facts
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
analyze_stream_facts:
	do
		let statements @ abi.arg0, first @ abi.arg1, limit @ abi.arg2, arch @ abi.arg3
		statements = mem64[state + sapphire.ST_STMTS]
		first = 0
		limit = mem64[state + sapphire.ST_STMT_LEN]
		arch = mem64[state + sapphire.ST_ARCH]
		tail_invoke opt_facts_core.analyze_stream_facts_for_arch
	end
