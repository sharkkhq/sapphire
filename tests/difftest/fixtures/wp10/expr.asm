// WP10 stub for module expr
// eval(arg0=expr_ptr) -> (ret0=lo, arg1=hi, arg2=flags, arg3=ok)
// Test Expr layout: [0]=lo, [8]=hi, [16]=flags, [24]=ok
contract eval
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
eval:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0
        t0 = a0
        r0 = mem64[t0]
        a1 = mem64[t0 + 8]
        a2 = mem64[t0 + 16]
        a3 = mem64[t0 + 24]
        ret
    end
