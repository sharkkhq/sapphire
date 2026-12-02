// Contracted portable stubs for core.* dependencies used by src/advise_contracts.asm

contract find_mod_in_scope
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract find_ordinary_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract resolve_alias_sym
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract mod_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract stmt_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

align 4
// Returns 1 if first char of name is 'm', else -1 (deterministic for difftest)
find_mod_in_scope:
    do portable
        let a1 @ abi.arg1, r0 @ abi.ret0
        r0 = mem8[a1]
        if r0 == 'm' then
            r0 = 1
        else
            r0 = -1
        end
        ret
    end

align 4
find_ordinary_sym:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

align 4
resolve_alias_sym:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 := a0
        ret
    end

align 4
mod_ptr:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = kyogre.MOD_SIZE
        r0 := a0
        r0 *= t0
        t0 = mem64[state + kyogre.ST_MODS]
        r0 += t0
        ret
    end

align 4
sym_ptr:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = kyogre.SM_SIZE
        r0 := a0
        r0 *= t0
        t0 = mem64[state + kyogre.ST_SYMS]
        r0 += t0
        ret
    end

align 4
stmt_ptr:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = kyogre.SN_SIZE
        r0 := a0
        r0 *= t0
        t0 = mem64[state + kyogre.ST_STMTS]
        r0 += t0
        ret
    end

align 4
reg_ptr:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = kyogre.RG_SIZE
        r0 := a0
        r0 *= t0
        t0 = mem64[state + kyogre.ST_REGIONS]
        r0 += t0
        ret
    end
