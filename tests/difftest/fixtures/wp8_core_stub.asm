// Portable core stubs for WP8 difftest & cross-ABI contract verification
import "tests/difftest/fixtures/wp8_kyogre_env.asm" as kyogre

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
    do portable
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + kyogre.ST_MODS]
        sz = kyogre.MOD_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end

reg_ptr:
    do portable
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + kyogre.ST_REGS]
        sz = kyogre.RG_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end

sym_ptr:
    do portable
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + kyogre.ST_SYMS]
        sz = kyogre.SM_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end
