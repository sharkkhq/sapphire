DBA_MOD     = 0
DBA_SCOPE   = 8
DBA_BITS    = 16
DBA_TOKS    = 24
DBA_NTOKS   = 32
DBA_POS_PTR = 40
DBA_FILE    = 48
DBA_KW_LINE = 56
DBA_SIZE    = 64

RAA_MOD       = 0
RAA_SCOPE     = 8
RAA_LHS       = 16
RAA_OP        = 24
RAA_RHS       = 32
RAA_LINE      = 40
RAA_FILE      = 48
RAA_NO_DOLLAR = 56
RAA_SIZE      = 64

BRPA_TOKS    = 0
BRPA_NTOKS   = 8
BRPA_POS_PTR = 16
BRPA_FILE    = 24
BRPA_RID     = 32
BRPA_MOD     = 40
BRPA_SCOPE   = 48
BRPA_SIZE    = 56

contract find_cli_define
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract is_end_closed_opener
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_arch_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_abi_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_gpu_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_const_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract resolve_inc_path
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract parse_reserve_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract parse_region_params
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract parse_region_attrs
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract find_or_create_region
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract find_region
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract bind_region_params
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract emit_region_into_current
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract is_cmp_op
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract record_assert
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract parse_struct_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract parse_enum_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract parse_bitfield_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end

find_cli_define:
    do
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2
        r0 = 0
        a1 = 0
        a2 = 0
        ret
    end
is_end_closed_opener:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
eval_arch_cond:
eval_abi_cond:
eval_gpu_cond:
eval_const_cond:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
resolve_inc_path:
    do
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_reserve_type:
    do
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2
        r0 = 0
        a1 = 0
        a2 = 0
        ret
    end
parse_region_params:
    do
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_region_attrs:
    do
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        a4 = 0
        a5 = 0
        ret
    end
find_or_create_region:
find_region:
bind_region_params:
is_cmp_op:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
emit_region_into_current:
record_assert:
parse_struct_decl:
parse_enum_decl:
parse_bitfield_decl:
    do
        ret
    end
