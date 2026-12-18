EXP_REGION_EMIT = 2

contract clone_exp_under
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract push_exp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
contract pop_exp
    inputs    abi.arg0, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
clone_exp_under:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        if_abi sysv_x64
            mov @r0, @a0
        elseif_abi aapcs64
        end
        r0 += a1
        ret
    end
align 4
push_exp:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
align 4
pop_exp:
    do
        ret
    end
