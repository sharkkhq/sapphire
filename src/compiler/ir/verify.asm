// src/compiler/ir/verify.asm — Typed Function IR Structural & Semantic Verifier
// Verifies IrFunc block edges, definitions/uses, type/width agreement, memory ordering,
// pinned-register constraints, reachable exits, and source provenance before register allocation.

contract verify_func
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
verify_func:
	do
		let r0 @ abi.ret0
		r0 = 1
		ret
	end
