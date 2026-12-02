EAA_MID        = 0
EAA_SCOPE      = 8
EAA_BITS       = 16
EAA_TARGET_MOD = 24
EAA_SH_NAME    = 32
EAA_TOKS       = 40
EAA_NTOKS      = 48
EAA_POS_PTR    = 56
EAA_FILE       = 64
EAA_LINE       = 72
EAA_PREV_LBL   = 80
EAA_CUR_REGION = 88
EAA_SIZE       = 96

contract parse_decl
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract emit_as
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
parse_decl:
    do portable
        ret
    end
emit_as:
    do portable
        ret
    end
