contract emit_insn_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract find_mod_in_scope
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract find_ordinary_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_layout_int
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract expect_eol
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract skip_eol
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract reset_const_caches
    inputs    state
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract resolve_sym
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
emit_insn_stmt:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
find_mod_in_scope:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
find_ordinary_sym:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
sym_ptr:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
eval_layout_int:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2
        r0 = 0
        a1 = 0
        a2 = 1
        ret
    end
expect_eol:
    do portable
        ret
    end
skip_eol:
    do portable
        ret
    end
reset_const_caches:
    do portable
        ret
    end
resolve_sym:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 1
        ret
    end
