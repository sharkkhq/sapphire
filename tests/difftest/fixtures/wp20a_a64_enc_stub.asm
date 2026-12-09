// Minimal a64_enc constants + contracted stubs for WP20a standalone verification
RCLS_NONE = 0
RCLS_X    = 1
RCLS_W    = 2
RCLS_SP   = 3
RCLS_WSP  = 4
RCLS_SYS  = 5
RCLS_B    = 6
RCLS_H    = 7
RCLS_S    = 8
RCLS_D    = 9
RCLS_Q    = 10
RCLS_V    = 11

AOP_NONE    = 0
AOP_REG     = 1
AOP_IMM     = 2
AOP_MEM     = 3
AOP_MOD     = 4
AOP_COND    = 5
AOP_BARRIER = 6
AOP_FIMM    = 7
AOP_VLIST   = 8

AMEM_OFF      = 0
AMEM_PRE      = 1
AMEM_POST     = 2
AMEM_REG      = 3
AMEM_POST_REG = 4

AO_KIND   = 0
AO_A      = 8
AO_B      = 16
AO_C      = 24
AO_D      = 32
AO_E      = 40
AO_SIZE   = 48

AI_MNEM   = 0
AI_FILE   = 8
AI_LINE   = 16
AI_NOPS   = 24
AI_OPS    = 32
AI_SIZE   = 224

contract parse_cond
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract encode_bitmask
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

align 4
parse_cond:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
encode_bitmask:
    do
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        ret
    end
