contract gp_name
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
gp_name:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
