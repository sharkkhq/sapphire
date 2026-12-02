// Minimal contracted expr stub for standalone WP9 contract verification
contract parse
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract make_int
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract eval
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

align 4
parse:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
make_int:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
eval:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        ret
    end
