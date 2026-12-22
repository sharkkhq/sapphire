// WP10 stub for module core_abi
PIN_NAME = 0
PIN_REGS = 8
PIN_LINE = PIN_REGS + 8 * sapphire.ABI_COUNT
PIN_SIZE = PIN_LINE + 8

contract pin_active_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
pin_active_reg:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 = mem64[a0 + 8]
        ret
    end

contract abi_phys_reg_name
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
abi_phys_reg_name:
    do
        let a1 @ abi.arg1, r0 @ abi.ret0
        if a1 == 28 then
            addr.near @r0, .s_x28
        else
            addr.near @r0, .s_r15
        end
        ret
    end
.s_x28: byte "x28", 0
.s_r15: byte "r15", 0

contract inject_cli_pins
    inputs    state
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
align 4
inject_cli_pins:
    do
        ret
    end
