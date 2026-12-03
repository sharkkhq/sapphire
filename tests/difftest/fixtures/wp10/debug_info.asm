// WP10 stub for module debug_info
contract map_path
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0
    stack_max 0
    stack_net 0
end
align 4
map_path:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        if_abi sysv_x64
            mov @r0, @a0
        elseif_abi aapcs64
        end
        ret
    end

contract record_raw_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
record_raw_stmt:
    do portable
        ret
    end

contract record_obj_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
record_obj_stmt:
    do portable
        ret
    end
