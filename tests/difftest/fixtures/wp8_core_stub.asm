// Portable core stubs for WP8 difftest & cross-ABI contract verification
import "tests/difftest/fixtures/wp8_sapphire_env.asm" as sapphire

contract mod_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

align 4
mod_ptr:
    do
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + sapphire.ST_MODS]
        sz = sapphire.MOD_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end

reg_ptr:
    do
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + sapphire.ST_REGS]
        sz = sapphire.RG_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end

sym_ptr:
    do
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + sapphire.ST_SYMS]
        sz = sapphire.SM_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end
