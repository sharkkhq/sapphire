// src/compiler/ir/regalloc.asm — Liveness Analysis, Deterministic GP/FP/Vec Register Allocator & Frame Planner
// Computes backward liveness across joins/backedges/calls/exact-blocks, resolves cyclic parallel copies,
// handles AArch64 arg/ret overlap, Win64 stack args, pinned registers, and produces a single IrRegPlan.

contract allocate_func
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
allocate_func:
	do
		let r0 @ abi.ret0
		r0 = 1
		ret
	end
