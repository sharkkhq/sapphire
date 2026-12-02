contract check_unsp_x86_reads
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract verify_data_item_against_cb
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

if_arch aarch64
    contract cc_push_finding
        inputs    abi.arg0
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 128
        stack_net 0
    end
elseif_arch x86
    contract cc_push_finding
        inputs    abi.arg0
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 128
        stack_net 0
    end
end

if_arch aarch64
    contract check_callback_vtables
        inputs    abi.arg0, state
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 1536
        stack_net 0
    end
elseif_arch x86
    contract check_callback_vtables
        inputs    abi.arg0, state
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 1536
        stack_net 0
    end
end

contract cc_step_a64_ctrl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

contract cc_step_a64_mem
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end

contract cc_step_a64_gen
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract cc_step_x86_ctrl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

contract cc_step_x86_mem
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end

contract cc_step_x86_gen
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract cc_try_jumptable
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

if_arch aarch64
    contract cc_eval_and_report
        inputs    abi.arg0, state
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 640
        stack_net 0
    end
    contract check_contracts
        inputs    abi.arg0, state
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 3584
        stack_net 0
    end
elseif_arch x86
    contract cc_eval_and_report
        inputs    abi.arg0, state
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 640
        stack_net 0
    end
    contract check_contracts
        inputs    abi.arg0, state
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 3584
        stack_net 0
    end
end
