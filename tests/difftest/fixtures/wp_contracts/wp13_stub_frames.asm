// WP13 contract-proof stub for module frames
FR_ACTIVE     = 0
FR_ID         = 8
FR_CALL_ALIGN = 16
FR_OUTARGS_SZ   = 24
FR_LOCALS_SZ    = 32
FR_WIN64_SHADOW = 40
FR_SIZE         = 128
MA_TOKS       = 0
MA_NTOKS      = 8
MA_POS_PTR    = 16
MA_FILE       = 24
MA_MOD        = 32
MA_SCOPE      = 40
MA_BITS       = 48
POA_MOD       = 0
POA_SCOPE     = 8
POA_BITS      = 16
POA_TOKS      = 24
POA_NTOKS     = 32
POA_POS_PTR   = 40
POA_FILE      = 48
POA_KW_LINE   = 56
POA_COND_DEPTH = 64
POA_OUT_FR    = 72

contract parse_open_portable
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract emit_epilogue
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract try_expand_mech_insn
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
parse_open_portable:
try_expand_mech_insn:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
emit_epilogue:
    do
        ret
    end
