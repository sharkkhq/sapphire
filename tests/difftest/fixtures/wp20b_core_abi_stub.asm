// Minimal core_abi stub for WP20b specs & contract proofs (ct_ht_lookup only)
contract ct_ht_lookup
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
ct_ht_lookup:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
