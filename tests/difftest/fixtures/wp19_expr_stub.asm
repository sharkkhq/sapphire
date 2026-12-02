// Contracted portable stub for expr.eval used by WP19 standalone contract proofs & unit specs
contract eval
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

align 4
eval:
    do portable
        let r_lo @ abi.ret0, r_hi @ abi.arg1, r_fl @ abi.arg2, r_ok @ abi.arg3
        assert_distinct r_lo, r_hi
        assert_distinct r_lo, r_fl
        assert_distinct r_lo, r_ok
        assert_distinct r_hi, r_fl
        assert_distinct r_hi, r_ok
        assert_distinct r_fl, r_ok
        r_lo = 0
        r_hi = 0
        r_fl = 0
        r_ok = 1
        ret
    end
