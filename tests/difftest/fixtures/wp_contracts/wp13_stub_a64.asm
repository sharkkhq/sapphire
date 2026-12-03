// WP13 contract-proof stub for module a64_enc
AI_MNEM  = 0
AI_NOPS  = 8
AI_OPS   = 16
AI_FILE  = 256
AI_LINE  = 264
AI_SIZE  = 272
AO_KIND  = 0
AO_LINE  = 8
AO_A     = 16
AO_B     = 24
AO_C     = 32
AO_D     = 40
AO_E     = 48
AO_F     = 56
AO_G     = 64
AO_SIZE  = 72
AOP_REG  = 1
AOP_IMM  = 2
AOP_MEM  = 3
AMEM_REG = 1
AMOD_LSL = 1
RCLS_X   = 1
RCLS_W   = 2
RCLS_SP  = 3

contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract is_reg
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
contract encode_bitmask
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract parse_insn
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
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
is_reg:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
encode_bitmask:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        ret
    end
parse_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
