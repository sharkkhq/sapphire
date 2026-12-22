// Minimal contracted portable stubs for WP20a standalone cross-ABI verification
// (core, core_decl, a64_enc, x86_enc, advise_contracts)

// ---- core.* contracted stubs ----
contract stmt_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract mod_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract find_mod_by_name
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract find_mod_in_scope
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract find_ordinary_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract find_local_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract resolve_alias_sym
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract add_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

align 4
stmt_ptr:
    do
        let idx @ abi.arg0, res @ abi.ret0, base @ abi.arg1, stride @ abi.arg2
        base = mem64[state + sapphire.ST_STMTS]
        stride = sapphire.SN_SIZE
        res := idx
        res *= stride
        res += base
        ret
    end
sym_ptr:
    do
        let idx @ abi.arg0, res @ abi.ret0, base @ abi.arg1, stride @ abi.arg2
        base = mem64[state + sapphire.ST_SYMS]
        stride = sapphire.SM_SIZE
        res := idx
        res *= stride
        res += base
        ret
    end
reg_ptr:
    do
        let idx @ abi.arg0, res @ abi.ret0, base @ abi.arg1, stride @ abi.arg2
        base = mem64[state + sapphire.ST_REGIONS]
        stride = sapphire.RG_SIZE
        res := idx
        res *= stride
        res += base
        ret
    end
mod_ptr:
    do
        let idx @ abi.arg0, res @ abi.ret0, base @ abi.arg1, stride @ abi.arg2
        base = mem64[state + sapphire.ST_MODS]
        stride = sapphire.MOD_SIZE
        res := idx
        res *= stride
        res += base
        ret
    end
find_mod_by_name:
find_mod_in_scope:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
find_ordinary_sym:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
find_local_sym:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
resolve_alias_sym:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 := a0
        ret
    end
add_stmt:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
