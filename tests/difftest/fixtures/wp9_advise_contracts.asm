contract find_adv_annot_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	stack_max 0
	stack_net 0
end
align 4
find_adv_annot_at:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

contract maybe_record_cb_field
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
maybe_record_cb_field:
    do
        let t0 @ abi.t0
        t0 = mem64[state + sapphire.ST_CB_CALLS]
        t0 += 1
        mem64[state + sapphire.ST_CB_CALLS] = t0
        ret
    end
