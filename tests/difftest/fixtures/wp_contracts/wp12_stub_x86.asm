XR_GP64 = 4
XR_XMM  = 7
contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_insn
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
parse_reg:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
