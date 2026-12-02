// Portable fixture importing pin from another module
import "pin_defs.asm" as defs

contract read_state_field
    inputs state
    outputs abi.ret0
    clobbers flags
    stack_max 0
    stack_net 0
end

read_state_field:
    do portable
        let res @ abi.ret0
        res = mem64[state + defs.STATE_OFF]
        if_arch aarch64
            add @res, @res, @state
        elseif_arch x86
            add @res, @state
        end
        ret
    end
