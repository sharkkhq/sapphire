// src/compiler/ir/direct_expr.asm — Direct Hydro Expression -> Sapphire Machine Statement Lowering
// Populates STMT_INSN directly via ext_emit without generating assembly text.

contract lower_expr_stub
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end

align 4
lower_expr_stub:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
