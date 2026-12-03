PDOA_TOKS      = 0
PDOA_NTOKS     = 8
PDOA_POS_PTR   = 16
PDOA_MOD       = 24
PDOA_SCOPE_PTR = 32
PDOA_BITS      = 40
PDOA_FILE      = 48
PDOA_SIZE      = 56

contract parse_do_block
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
parse_do_block:
    do portable
        ret
    end
