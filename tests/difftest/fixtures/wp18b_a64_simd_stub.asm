// Contracted portable stubs for a64_simd.* dependencies used by src/a64_enc.asm

contract parse_vlist
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_vreg_suffix
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract try_encode
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

align 4
parse_vlist:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
parse_vreg_suffix:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
try_encode:
    do portable
        let r0 @ abi.ret0, r_ok @ abi.arg1, r_word @ abi.arg2
        assert_distinct r0, r_ok
        assert_distinct r0, r_word
        assert_distinct r_ok, r_word
        r0 = 0
        r_ok = 0
        r_word = 0
        ret
    end
