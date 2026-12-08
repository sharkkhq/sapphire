// WP13 contract-proof stub for module core_emit
RMC_MID     = 0
RMC_MOD     = 8
RMC_SCOPE   = 16
RMC_IS_ZERO = 24
RMC_EXPR    = 32
RMC_LINE    = 40
RMC_FILE    = 48

contract next_match_id
    inputs    state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract record_match_case
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract we_emit_one_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract emit_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
align 4
next_match_id:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
record_match_case:
we_emit_one_stmt:
emit_stmt:
    do
        ret
    end
