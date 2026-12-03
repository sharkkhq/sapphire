// WP13 contract-proof stub for module x86_enc
XI_MNEM     = 0
XI_NOPS     = 8
XI_OPS      = 16
XI_FILE     = 256
XI_LINE     = 264
XI_SIZE     = 272
XO_KIND     = 0
XO_LINE     = 8
XO_SZHINT   = 16
XO_RCLS     = 24
XO_RNUM     = 32
XO_BASE_CLS = 40
XO_BASE_NUM = 48
XO_IDX_CLS  = 56
XO_IDX_NUM  = 64
XO_SCALE    = 72
XO_DISP     = 80
XO_SIZE     = 88
XOP_REG     = 1
XOP_IMM     = 2
XOP_MEM     = 3
XAM_REL     = 1
XR_GP8      = 1
XR_GP8H     = 2
XR_GP16     = 3
XR_GP32     = 4
XR_GP64     = 5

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
    stack_max 96
    stack_net 0
end
contract parse_insn
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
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
parse_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
