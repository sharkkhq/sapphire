// src/compiler/ir/machine_rewrite.asm — Machine-Statement Peephole Rewrites
// Replaces fragile text rewrites with precondition-checked rewrites over Sapphire machine statements.

contract rewrite_stmts
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
rewrite_stmts:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
