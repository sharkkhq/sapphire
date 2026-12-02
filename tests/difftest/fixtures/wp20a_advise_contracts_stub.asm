// Minimal advise_contracts contracted stub for WP20a standalone verification
contract check_contracts
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

align 4
check_contracts:
    do portable
        ret
    end

xm_ptest: byte "ptest", 0
