// Deferred contracts for the 4 core.asm routines awaiting WP13/WP20
if_arch aarch64
    contract parse_include
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
    contract parse_include_ex
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
    contract pft_dir_inc_imp
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
    contract parse_file_tokens
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract parse_include
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_include_ex
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_inc_imp
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_file_tokens
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end
