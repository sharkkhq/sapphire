EXP_INCLUDE      = 1
EXP_REGION_EMIT  = 2
EXP_REGION_PARAM = 3

contract push_exp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract pop_exp
    inputs    abi.arg0, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
contract pop_frame_exp
    inputs    state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
push_exp:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
pop_exp:
pop_frame_exp:
    do portable
        ret
    end
