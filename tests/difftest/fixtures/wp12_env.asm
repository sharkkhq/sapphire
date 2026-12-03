// Difftest kyogre overlay for WP12/WP13: minimal lookup_abi_tag stub; all constants come from src/kyogre.asm via gen_env.py
contract lookup_abi_tag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end
align 4
lookup_abi_tag:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
