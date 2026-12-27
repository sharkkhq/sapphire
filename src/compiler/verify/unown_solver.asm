// src/compiler/verify/unown_solver.asm — Embedded Unown Freestanding QF_ABV Solver Interface
// Frozen Milestone 4 interface stub (replaced by Workstream A with full embedded Unown L1 core).
// Supports -D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1 for non-circular offline bootstrap.

US_UNSAT   = 0
US_SAT     = 1
US_UNKNOWN = 2
US_TIMEOUT = 3

UNOWN_DEFAULT_CONFLICT_BUDGET = 250000

contract is_available
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
is_available:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract identity
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
identity:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract session_create
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
session_create:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract session_destroy
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
session_destroy:
	do
		ret
	end

contract session_reset
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
session_reset:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract sort_bool
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
sort_bool:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract sort_bv
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
sort_bv:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract sort_array
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
sort_array:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_const
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_const:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_bool
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_bool:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_bv_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_bv_u64:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_not
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_not:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_and2
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_and2:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_or2
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_or2:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_xor
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_xor:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_implies
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_implies:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_eq:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_ite
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_ite:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_bv_op
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_bv_op:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_arr_select
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_arr_select:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract mk_arr_store
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
mk_arr_store:
	do
		let r0 @ abi.ret0
		movi @r0, 0xffffffff
		ret
	end

contract assert_term
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
assert_term:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract scope_push
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
scope_push:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract scope_pop
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
scope_pop:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

contract check_sat
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
check_sat:
	do
		let r0 @ abi.ret0
		r0 = US_UNKNOWN
		ret
	end

contract eval_bv64
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
eval_bv64:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
		ret
	end

contract eval_bool
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
eval_bool:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
		ret
	end

contract eval_const_bv64
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
eval_const_bv64:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
		ret
	end

contract solve_qf_abv_script
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
solve_qf_abv_script:
	do
		let r0 @ abi.ret0
		r0 = US_UNKNOWN
		ret
	end
