contract lookup_prim_type
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
lookup_prim_type:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
