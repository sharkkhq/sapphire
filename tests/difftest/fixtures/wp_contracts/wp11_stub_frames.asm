FR_ACTIVE = 0
FR_CDEPTH = 8
FR_LINE   = 16
FR_SIZE   = 184

POA_MOD        = 0
POA_SCOPE      = 8
POA_BITS       = 16
POA_TOKS       = 24
POA_NTOKS      = 32
POA_POS_PTR    = 40
POA_FILE       = 48
POA_KW_LINE    = 56
POA_COND_DEPTH = 64
POA_OUT_FR     = 72
POA_PORTABLE   = 80
POA_SIZE       = 88

MA_TOKS    = 0
MA_NTOKS   = 8
MA_POS_PTR = 16
MA_FILE    = 24
MA_MOD     = 32
MA_SCOPE   = 40
MA_BITS    = 48
MA_SIZE    = 56

contract lookup_const
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract emit_epilogue
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract try_expand_mech_insn
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_open
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
lookup_const:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
emit_epilogue:
    do portable
        ret
    end
try_expand_mech_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
parse_open:
    do portable
        let r0 @ abi.ret0
        r0 = 1
        ret
    end
