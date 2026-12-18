// WP13 contract-proof stub for module core
DULA_IS_LOCAL  = 0
DULA_NAME      = 8
DULA_MOD       = 16
DULA_SCOPE_PTR = 24
DULA_BITS      = 32
DULA_FILE      = 40
DULA_LINE      = 48
DULA_SIZE      = 56

contract skip_eol
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end
contract expect_eol
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract is_directive
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end
contract is_reserved
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract create_priv_label
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract place_priv_label
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 272
    stack_net 0
end
contract emit_insn_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 272
    stack_net 0
end
contract define_user_label
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract cur_stmt_count
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract cur_stmt_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract stmt_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract mark_org_blocked
    inputs    state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
contract add_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end
contract reset_const_caches
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract resolve_sym
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
resolve_sym:
    do
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        ret
    end
skip_eol:
expect_eol:
place_priv_label:
define_user_label:
mark_org_blocked:
reset_const_caches:
    do
        ret
    end
add_stmt:
    do
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
is_directive:
is_reserved:
create_priv_label:
emit_insn_stmt:
cur_stmt_count:
cur_stmt_ptr:
stmt_ptr:
reg_ptr:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
