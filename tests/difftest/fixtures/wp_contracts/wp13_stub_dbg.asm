// WP13 contract-proof stub for module debug_info
EXP_SCOPED_DO     = 1
EXP_SCOPED_LET    = 2
EXP_SCOPED_IF     = 3
EXP_SCOPED_WHILE  = 4
EXP_SCOPED_REPEAT = 5
EXP_SCOPED_MATCH  = 6

contract push_exp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract pop_exp
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract pop_frame_exp
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract map_path
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 128
    stack_net 0
end
align 4
push_exp:
map_path:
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
