// src/compiler/ir/direct_stmt.asm — Direct Hydro Function & Statement -> Sapphire Machine Statement Lowering
// Lowers typed Hydro functions directly into STMT_LABEL, STMT_INSN, ST_FRAMES_BUF,
// and structured ST_PROVE_ANNOTS without generating assembly text.

contract lower_func
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// lower_func(arg0=DirectCtx*, arg1=fn_node_id) -> ret0=1(ok)/0(err)
lower_func:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
